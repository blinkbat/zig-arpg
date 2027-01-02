const std = @import("std");
const world = @import("world.zig");
const map_names = @import("map_names.zig");
const map_records = @import("map_records.zig");
const map_script = @import("map_script.zig");
const LocationPoint = @import("areas.zig").Point;
const Id = map_script.Id;
const max_lines = map_script.max_lines;
const max_triggers = map_script.max_triggers;
const max_flags = map_script.max_flags;
const Label = map_script.Label;
const Line = map_script.Line;
const Event = map_script.Event;
const Condition = map_script.Condition;
const Trigger = map_script.Trigger;
const Script = map_script.Script;
const World = world.World;
const sameLabel = map_names.sameLabel;
const Arena = @import("arena.zig").Arena;
const Game = @import("game.zig").Game;
const calc = @import("calc.zig");
const V = @import("raylib").Vector3;

pub fn controlsBoulders(w: *const World, location: []const u8) bool {
    if (location.len == 0) return false;
    for (w.script.triggers.items) |*rule| {
        if (!rule.enabled) continue;
        if (rule.event == .boulders_landed and sameLabel(rule.location.items(), location)) continue;
        for (rule.actions.items()) |*a| {
            if (a.kind != .collapse_boulders or !sameLabel(a.boulderLocation(rule), location)) continue;
            if (rule.canSchedule(w.eventLocation(rule) != null) and
                Schedule.Requirements.resolve(&w.script, rule.conditions.items()) != null) return true;
            break;
        }
    }
    return false;
}

pub const Scene = struct { hero: *Game, area: *Arena };
const turn_time: f32 = 0.32;

pub const Title = struct {
    text: Label,
    age: f32 = 0,
    area: bool = false,

    const fade_in: f32 = 0.85;
    const fade_out_start: f32 = 3;
    pub const fade_out_end: f32 = 4.25;

    pub fn reveal(title: Title) f32 {
        return calc.ramp(title.age, 0, fade_in);
    }

    pub fn opacity(title: Title) f32 {
        return calc.window(title.age, 0, fade_in, fade_out_start, fade_out_end);
    }

    pub fn dissolve(title: Title) f32 {
        return calc.ramp(title.age, fade_out_start, fade_out_end);
    }
};

const Offered = std.StaticBitSet(map_script.Choices.max);
pub const Options = std.BoundedArray(*const map_script.Choice, map_script.Choices.max);

const Run = struct {
    const Boundary = struct {
        inside: bool,
        pending: ?struct { matches: bool, remaining: f32 } = null,
    };

    was_ready: bool = false,
    fired: bool = false,
    action: ?usize = null,
    delay: f32 = 0,
    turn: ?struct { from: V, angle: f32, elapsed: f32 = 0 } = null,
    chest: ?usize = null,
    boundary: ?Boundary = null,

    fn start(run: *Run, chest: ?usize) void {
        run.action = 0;
        run.fired = true;
        run.chest = chest;
    }

    fn crossedBoundary(run: *Run, rule: *const Trigger, location: Schedule.Location, w: *const World, area: ?usize, previous: ?LocationPoint, pos: LocationPoint, dt: f32) bool {
        const inside = location.contains(pos, area);
        if (run.boundary == null) {
            run.boundary = .{ .inside = inside };
            return false;
        }
        const state = &run.boundary.?;
        if (inside == state.inside) {
            state.pending = null;
            return false;
        }

        if (state.pending) |*change| {
            change.remaining -= dt;
        } else {
            const from = previous orelse return false;
            var matches = inside == (rule.event == .enter_location);
            if (matches) if (rule.edge) |edge| {
                matches = edge == location.crossing(w, if (inside) from else pos, if (inside) pos else from);
            };
            state.pending = .{
                .matches = matches,
                .remaining = rule.settleSeconds(),
            };
        }
        const change = state.pending.?;
        if (change.remaining > 0) return false;
        state.inside = inside;
        state.pending = null;
        return change.matches;
    }
};

const Schedule = struct {
    const Requirements = struct {
        on: std.StaticBitSet(max_flags) = .initEmpty(),
        off: std.StaticBitSet(max_flags) = .initEmpty(),
        finished: std.StaticBitSet(max_lines) = .initEmpty(),

        fn resolve(s: *const Script, conditions: []const Condition) ?Requirements {
            var needed = Requirements{};
            for (conditions) |condition| switch (condition.kind) {
                .flag_on => needed.on.set(Script.index(s.flags.items, condition.target) orelse return null),
                .flag_off => needed.off.set(Script.index(s.flags.items, condition.target) orelse return null),
                .finished_dialog => needed.finished.set(Script.index(s.lines.items, condition.target) orelse return null),
            };
            if (needed.on.intersectWith(needed.off).count() != 0) return null;
            return needed;
        }
    };

    const Entry = struct {
        index: usize,
        location: ?Location,
        actions: std.StaticBitSet(@FieldType(Trigger, "actions").max),
        boulders: [@FieldType(Trigger, "actions").max]?u32,
        actionable: bool,
        conditions: ?Requirements,

        fn contains(entry: *const Entry, pos: LocationPoint, area: ?usize) bool {
            const location = entry.location orelse return false;
            return location.contains(pos, area);
        }

        fn placement(entry: *const Entry) ?Location.Placed {
            return switch (entry.location orelse return null) {
                .placement => |rect| rect,
                .area => null,
            };
        }
    };

    const Location = world.Location;

    map: *const World,
    entries: std.BoundedArray(Entry, max_triggers) = .{},

    fn boulderLocationId(w: *const World, name: []const u8) ?u32 {
        const spot = w.namedLocation(name) orelse return null;
        for (w.placements.items) |*p| {
            if (p.isDropBoulder() and sameLabel(p.location_name.constSlice(), name)) return spot.id;
        }
        return null;
    }

    fn init(w: *const World) Schedule {
        var schedule = Schedule{ .map = w };
        const rules = w.script.triggers.items;
        for (rules, 0..) |*rule, i| {
            const location = w.eventLocation(rule);
            var boulders: @FieldType(Entry, "boulders") = @splat(null);
            var actions = @FieldType(Entry, "actions").initEmpty();
            for (rule.actions.items(), 0..) |*action, action_index| {
                if (action.kind.usesBoulders()) {
                    boulders[action_index] = boulderLocationId(w, action.boulderLocation(rule));
                }
                actions.setValue(action_index, action.isConfigured(&w.script, rule.event, boulders[action_index]));
            }
            var at = i;
            const entries = &schedule.entries.buffer;
            while (at > 0 and rules[entries[at - 1].index].priority < rule.priority) : (at -= 1) entries[at] = entries[at - 1];
            entries[at] = .{
                .index = i,
                .location = location,
                .actions = actions,
                .boulders = boulders,
                .actionable = actions.count() != 0 and rule.canSchedule(location != null),
                .conditions = Requirements.resolve(&w.script, rule.conditions.items()),
            };
        }
        schedule.entries.len = rules.len;
        return schedule;
    }
};

pub const Runtime = struct {
    schedule: ?Schedule = null,
    grounded_position: ?LocationPoint = null,
    runs: [max_triggers]Run = @splat(.{}),
    flags: std.StaticBitSet(max_flags) = .initEmpty(),
    finished: std.StaticBitSet(max_lines) = .initEmpty(),
    started: bool = false,
    shown: Id = 0,
    standalone: ?*const Line = null,
    shop: ?map_script.Shop = null,
    offered: Offered = .initEmpty(),
    line_entered: bool = false,
    line_serial: u32 = 0,
    active: bool = false,
    cursor: usize = 0,
    fade: f32 = 0,
    scroll: usize = 0,
    prompt_ready: bool = false,
    first_movement_pending: bool = false,
    wake: ?@import("hero_motion.zig").Wake = null,
    title: ?Title = null,
    current_area: ?usize = null,
    area_crossing: ?struct { index: usize, remaining: f32 } = null,

    pub const area_settle_seconds: f32 = 1.5;

    pub fn resetLocationTracking(rt: *Runtime) void {
        rt.grounded_position = null;
        rt.current_area = null;
        rt.area_crossing = null;
        if (rt.title) |title| if (title.area) {
            rt.title = null;
        };
        for (&rt.runs) |*run| run.boundary = null;
    }

    fn showArea(rt: *Runtime, w: *const World, index: usize) void {
        rt.title = .{ .text = Label.holding(w.areas.faces.items[index].title), .area = true };
    }

    fn trackArea(rt: *Runtime, w: *const World, area: ?usize, dt: f32) void {
        const index = area orelse {
            rt.area_crossing = null;
            return;
        };
        const current = rt.current_area orelse {
            rt.current_area = index;
            return;
        };
        if (index == current) {
            rt.area_crossing = null;
            return;
        }
        if (rt.area_crossing == null or rt.area_crossing.?.index != index) {
            rt.area_crossing = .{ .index = index, .remaining = area_settle_seconds };
            return;
        }
        rt.area_crossing.?.remaining -= dt;
        if (rt.area_crossing.?.remaining > 0 or rt.title != null) return;
        rt.current_area = index;
        rt.area_crossing = null;
        rt.showArea(w, index);
    }

    pub fn advanceTitle(rt: *Runtime, dt: f32) void {
        if (rt.title) |*title| {
            title.age += dt;
            if (title.age >= Title.fade_out_end) rt.title = null;
        }
    }

    pub const Checkpoint = struct {
        flags: [max_flags]Id = @splat(0),
        conversations: [max_lines]Id = @splat(0),
        triggers: [max_triggers]Id = @splat(0),
        ready: [max_triggers]Id = @splat(0),
        steps: [max_triggers]?Step = @splat(null),
        crossings: [max_triggers]?Crossing = @splat(null),
        first_movement_pending: bool = false,

        const Crossing = struct {
            trigger: Id,
            signature: u64,
            boundary: Run.Boundary,
        };

        const Step = struct {
            trigger: Id,
            action: usize,
            delay: f32,
            chest: ?ArenaChest.Anchor,
            signature: ?u64 = null,
        };

        const ArenaChest = @import("arena.zig").Chest;
        const Chest = @import("loot.zig").Chest;

        fn signature(rule: *const Trigger) u64 {
            const Hasher = std.hash.Wyhash;
            const Writer = std.io.Writer(*Hasher, error{}, struct {
                fn write(hash: *Hasher, bytes: []const u8) error{}!usize {
                    hash.update(bytes);
                    return bytes.len;
                }
            }.write);
            var hash = Hasher.init(0);
            std.json.stringify(.{
                .event = rule.event,
                .location = rule.location,
                .actions = rule.actions,
                .edge = rule.edge,
                .settle_ms = rule.settle_ms,
                .line = rule.line,
            }, map_records.record_options, Writer{ .context = &hash }) catch unreachable;
            return hash.final();
        }

        pub fn capture(rt: *const Runtime, s: *const Script, chests: []const Chest) Checkpoint {
            var state = Checkpoint{ .first_movement_pending = rt.first_movement_pending };
            for (s.flags.items, 0..) |flag, i| if (rt.flags.isSet(i)) {
                state.flags[i] = flag.id;
            };
            for (s.lines.items, 0..) |*line, i| if (rt.finished.isSet(i)) {
                state.conversations[i] = line.id;
            };
            for (s.triggers.items, 0..) |*rule, i| {
                const run = &rt.runs[i];
                if (run.fired) state.triggers[i] = rule.id;
                if (run.was_ready) state.ready[i] = rule.id;
                if (run.boundary) |boundary| {
                    if (boundary.pending != null) state.crossings[i] = .{ .trigger = rule.id, .signature = signature(rule), .boundary = boundary };
                }
                if (run.action) |action| {
                    const chest: ?ArenaChest.Anchor = if (run.chest) |index| at: {
                        if (index >= chests.len) break :at null;
                        break :at chests[index].checkpointAnchor(chests);
                    } else null;
                    state.steps[i] = .{ .trigger = rule.id, .action = action, .delay = run.delay, .chest = chest, .signature = signature(rule) };
                }
            }
            return state;
        }

        pub fn restore(state: *const Checkpoint, rt: *Runtime, s: *const Script, chests: []const Chest) void {
            rt.schedule = null;
            rt.resetLocationTracking();
            rt.started = true;
            rt.first_movement_pending = state.first_movement_pending;
            for (s.flags.items, 0..) |flag, i| rt.flags.setValue(i, std.mem.indexOfScalar(Id, &state.flags, flag.id) != null);
            for (s.lines.items, 0..) |*line, i| rt.finished.setValue(i, std.mem.indexOfScalar(Id, &state.conversations, line.id) != null);
            for (s.triggers.items, 0..) |*rule, i| {
                const run = &rt.runs[i];
                run.* = .{
                    .fired = std.mem.indexOfScalar(Id, &state.triggers, rule.id) != null,
                    .was_ready = std.mem.indexOfScalar(Id, &state.ready, rule.id) != null,
                };
                if (rule.enabled and rule.event.hasLocationBoundary()) {
                    for (&state.crossings) |crossing| {
                        const saved = crossing orelse continue;
                        if (rule.id != saved.trigger or signature(rule) != saved.signature) continue;
                        const pending = saved.boundary.pending orelse continue;
                        if (!std.math.isFinite(pending.remaining) or pending.remaining <= 0 or pending.remaining > rule.settleSeconds()) continue;
                        const direction = saved.boundary.inside == (rule.event == .exit_location);
                        if (pending.matches and !direction) continue;
                        if (!pending.matches and direction and rule.edge == null) continue;
                        run.boundary = saved.boundary;
                        break;
                    }
                }
                for (&state.steps) |step| {
                    const saved = step orelse continue;
                    if (rule.id != saved.trigger or !rule.enabled or saved.action > rule.actions.items().len) continue;
                    if (!std.math.isFinite(saved.delay) or saved.delay < 0) continue;
                    if (saved.delay > 0) {
                        if (saved.action == 0) continue;
                        const previous = rule.actions.items()[saved.action - 1];
                        if (previous.kind != .wait or saved.delay > @as(f32, @floatFromInt(previous.seconds))) continue;
                    }
                    if (saved.signature) |expected| if (signature(rule) != expected) continue;
                    run.action = saved.action;
                    run.delay = saved.delay;
                    if (saved.chest) |anchor| {
                        for (chests, 0..) |*chest, index| {
                            if (!anchor.matches(chest.at)) continue;
                            run.chest = index;
                            break;
                        }
                    }
                    break;
                }
            }
        }
    };

    pub fn open(rt: *Runtime, id: Id) void {
        rt.shown = id;
        rt.standalone = null;
        rt.shop = null;
        rt.line_entered = true;
        rt.line_serial +%= 1;
        rt.active = true;
        rt.cursor = 0;
        rt.scroll = 0;
    }

    pub fn openStandalone(rt: *Runtime, comptime line: *const Line) void {
        rt.open(0);
        rt.standalone = line;
    }

    pub fn openShop(rt: *Runtime, shop: map_script.Shop) void {
        rt.open(0);
        rt.shop = shop;
        @import("sound_bank.zig").emit(.open_shop);
    }

    pub fn options(rt: *const Runtime, s: *const Script) Options {
        var offered = Options{};
        const line = rt.currentLine(s) orelse return offered;
        const shown = if (rt.active) rt.offers(s, line) else rt.offered;
        for (line.choices.items(), 0..) |*choice, i| {
            if (shown.isSet(i)) offered.appendAssumeCapacity(choice);
        }
        return offered;
    }

    fn offers(rt: *const Runtime, s: *const Script, line: *const Line) Offered {
        var offered = Offered.initEmpty();
        for (line.choices.items(), 0..) |*choice, i| {
            offered.setValue(i, rt.meets(Schedule.Requirements.resolve(s, choice.conditions.items())));
        }
        return offered;
    }

    pub fn close(rt: *Runtime, s: *const Script) void {
        if (rt.currentLine(s)) |line| rt.offered = rt.offers(s, line);
        rt.active = false;
    }

    fn keepHighlight(rt: *Runtime, s: *const Script, highlighted: ?*const map_script.Choice) void {
        const offered = rt.options(s);
        for (offered.constSlice(), 0..) |choice, i| if (choice == highlighted) {
            rt.cursor = i;
            return;
        };
        rt.cursor = @min(rt.cursor, offered.len -| 1);
    }

    pub fn currentLine(rt: *const Runtime, s: *const Script) ?*const Line {
        return rt.standalone orelse s.line(rt.shown);
    }

    pub fn choose(rt: *Runtime, s: *const Script, choice: usize) void {
        if (!rt.active) return;
        if (rt.standalone != null) {
            rt.active = false;
            return;
        }
        const line = s.line(rt.shown) orelse return;
        const offered = rt.options(s);
        if (offered.len > 0 and choice >= offered.len) return;
        const shown = rt.offers(s, line);
        const picked: ?*const map_script.Choice = if (offered.len > 0) offered.buffer[choice] else null;
        const next = if (picked) |response| response.next else line.next;
        if (picked) |response| rt.set(s, response.set_flag, true);
        if (next != 0) return rt.open(next);
        rt.finished.set(Script.index(s.lines.items, line.root()).?);
        rt.offered = shown;
        rt.active = false;
    }

    fn set(rt: *Runtime, s: *const Script, flag: Id, value: bool) void {
        if (Script.index(s.flags.items, flag)) |i| rt.flags.setValue(i, value);
    }

    pub fn engaged(rt: *const Runtime) bool {
        return rt.active or rt.wake != null;
    }

    fn holds(rt: *const Runtime, entry: *const Schedule.Entry) bool {
        return rt.meets(entry.conditions);
    }

    fn meets(rt: *const Runtime, conditions: ?Schedule.Requirements) bool {
        const needed = conditions orelse return false;
        return needed.on.subsetOf(rt.flags) and needed.off.intersectWith(rt.flags).count() == 0 and
            needed.finished.subsetOf(rt.finished);
    }

    fn scheduleFor(rt: *Runtime, w: *const World) []const Schedule.Entry {
        if (rt.schedule == null or rt.schedule.?.map != w) rt.schedule = Schedule.init(w);
        return rt.schedule.?.entries.constSlice();
    }

    fn available(rule: *const Trigger, entry: *const Schedule.Entry, run: *const Run) bool {
        return rule.enabled and entry.actionable and run.action == null and (!run.fired or (rule.repeat and !rule.event.oneShot()));
    }

    fn startable(rt: *const Runtime, rule: *const Trigger, entry: *const Schedule.Entry, run: *const Run) bool {
        return available(rule, entry, run) and rt.holds(entry);
    }

    pub fn canInteract(rt: *Runtime, w: *const World, x: f32, z: f32) bool {
        const point = LocationPoint{ x, z };
        var area: ?struct { index: ?usize } = null;
        for (rt.scheduleFor(w)) |*entry| {
            const rule = &w.script.triggers.items[entry.index];
            if (rule.event != .interact or !rt.startable(rule, entry, &rt.runs[entry.index])) continue;
            const location = entry.location orelse continue;
            if (location == .area and area == null) area = .{ .index = w.areas.containing(point) };
            if (location.contains(point, if (area) |found| found.index else null)) return true;
        }
        return false;
    }

    pub fn travelerHold(rt: *Runtime, w: *const World, hero: V, climb: ?@import("arena.zig").Climb, area: *const Arena) Arena.BoulderHold {
        var result: Arena.BoulderHold = .none;
        for (rt.scheduleFor(w)) |*entry| {
            const rule = &w.script.triggers.items[entry.index];
            const run = &rt.runs[entry.index];
            if (!rule.hold_for_boulders) continue;
            const hold: Arena.BoulderHold = if (run.action) |i| running: {
                const actions = rule.actions.items();
                if (i < actions.len and actions[i].kind == .collapse_boulders) {
                    if (entry.boulders[i]) |id| {
                        if (area.boulderHold(id, hero, climb) == .escape) break :running .escape;
                    }
                }
                break :running .hold;
            } else waiting: {
                if (rule.event != .boulders_landed or !rt.startable(rule, entry, run)) continue;
                const location = entry.placement() orelse continue;
                if (!location.region.contains(hero.x, hero.z)) continue;
                break :waiting area.boulderHold(location.id, hero, climb);
            };
            if (hold == .escape) return .escape;
            if (hold == .hold) result = .hold;
        }
        return result;
    }

    pub fn startMap(rt: *Runtime, w: *const World, scene: ?Scene) void {
        if (rt.started) return;
        rt.started = true;
        rt.fire(w, .map_start, null, scene);
    }

    pub fn newGame(rt: *Runtime, w: *const World, scene: Scene) void {
        rt.first_movement_pending = true;
        rt.fire(w, .new_game, null, scene);
    }

    pub fn firstMovement(rt: *Runtime, w: *const World, scene: Scene) void {
        if (!rt.first_movement_pending) return;
        rt.first_movement_pending = false;
        rt.fire(w, .first_movement, null, scene);
        if (rt.title == null) {
            if (rt.current_area orelse w.areas.containing(.{ scene.hero.pos.x, scene.hero.pos.z })) |index| {
                rt.current_area = index;
                rt.showArea(w, index);
            }
        }
    }

    const OpenedChest = struct { index: usize, at: @import("arena.zig").Chest };

    fn fire(rt: *Runtime, w: *const World, event: Event, chest: ?OpenedChest, scene: ?Scene) void {
        const chest_area = if (chest) |opened| w.areas.containing(.{ opened.at.x, opened.at.z }) else null;
        for (rt.scheduleFor(w)) |*entry| {
            const rule = &w.script.triggers.items[entry.index];
            const run = &rt.runs[entry.index];
            if (rule.event != event or !rt.startable(rule, entry, run)) continue;
            if (chest) |opened| if (!entry.contains(.{ opened.at.x, opened.at.z }, chest_area)) continue;
            run.start(if (chest) |opened| opened.index else null);
            rt.advance(&w.script, run, rule, entry, 0, scene);
        }
    }

    pub fn tickDialogue(rt: *Runtime, w: *const World, dt: f32, scene: ?Scene) void {
        const entered = rt.line_entered;
        rt.line_entered = false;
        const before = rt.options(&w.script);
        const highlighted = if (rt.cursor < before.len) before.buffer[rt.cursor] else null;
        defer rt.keepHighlight(&w.script, highlighted);
        for (rt.scheduleFor(w)) |*entry| {
            const rule = &w.script.triggers.items[entry.index];
            if (rule.event != .line_shown) continue;
            const run = &rt.runs[entry.index];
            rt.advance(&w.script, run, rule, entry, dt, scene);
            if (!entered or rule.line != rt.shown or !rt.startable(rule, entry, run)) continue;
            run.start(null);
            rt.advance(&w.script, run, rule, entry, 0, scene);
        }
    }

    pub fn chestOpened(rt: *Runtime, w: *const World, chest: usize, scene: Scene) void {
        rt.fire(w, .chest_opened, .{ .index = chest, .at = scene.hero.chests.constSlice()[chest].at }, scene);
    }

    pub fn tick(rt: *Runtime, w: *const World, x: f32, z: f32, interact: bool, dt: f32, scene: ?Scene) void {
        rt.startMap(w, scene);
        if (rt.engaged()) return;
        const s = &w.script;
        const grounded = if (scene) |play| play.hero.climb == null and play.hero.pull() == null and play.hero.fall == 0 else true;
        const previous = rt.grounded_position;
        const pos = LocationPoint{ x, z };
        const area = w.areas.containing(pos);
        if (scene) |play| play.hero.local_weather.advanceBasin(dt, w.areas.atmosphere(area) == .murkwater);
        if (grounded) {
            rt.grounded_position = pos;
            rt.trackArea(w, area, dt);
        }
        var pressed = interact;
        for (rt.scheduleFor(w)) |*entry| {
            const rule = &s.triggers.items[entry.index];
            const run = &rt.runs[entry.index];
            const area_boundary = rule.event.hasLocationBoundary() and entry.location != null and entry.location.? == .area;
            const boundary = area_boundary or rule.tracksBoundary();
            const event = switch (rule.event) {
                .new_game, .first_movement, .map_start, .chest_opened, .line_shown => false,
                .enter_location, .exit_location => if (boundary) gate: {
                    const location = entry.location orelse break :gate false;
                    break :gate grounded and run.crossedBoundary(rule, location, w, area, previous, pos, dt);
                } else entry.contains(pos, area),
                .interact => entry.contains(pos, area),
                .conditions_match => rule.conditions.items().len > 0 and rt.holds(entry),
                .boulders_landed => if (scene) |sweep| if (entry.placement()) |loc| sweep.area.boulderState(loc.id) == .landed else false else false,
            };
            const start = event and (if (rule.event == .interact) pressed else boundary or !run.was_ready);
            run.was_ready = event and !boundary;
            if (start and available(rule, entry, run) and (rule.event == .conditions_match or rt.holds(entry))) {
                run.start(null);
                if (rule.event == .interact) pressed = false;
            }
            rt.advance(s, run, rule, entry, dt, scene);
        }
    }

    fn advance(rt: *Runtime, s: *const Script, run: *Run, rule: *const Trigger, entry: *const Schedule.Entry, dt: f32, scene: ?Scene) void {
        if (rt.wake != null or (rt.active and rule.event != .line_shown)) return;
        var i = run.action orelse return;
        run.delay = @max(0, run.delay - dt);
        if (run.delay > 0) return;
        const actions = rule.actions.items();
        while (i < actions.len) : (i += 1) {
            run.action = i + 1;
            if (!entry.actions.isSet(i)) continue;
            const action = &actions[i];
            if (rt.active and !action.kind.runsInDialogue()) {
                run.action = i;
                return;
            }
            switch (action.kind) {
                .wake_hero => if (scene) |play| {
                    play.hero.holdForScript();
                    play.hero.motion = .{};
                    play.hero.climb = null;
                    play.hero.hook = null;
                    play.hero.fall = 0;
                    play.hero.pos.y = play.area.walkingHeight(play.hero.pos);
                    rt.wake = .{};
                    return;
                },
                .show_title => if (scene != null) {
                    rt.title = .{ .text = action.text };
                },
                .set_flag, .clear_flag => rt.set(s, action.target, action.kind == .set_flag),
                .clear_equipment => if (scene) |play| play.hero.clearEquipment(),
                .collect_chest_item => if (scene) |play| {
                    if (run.chest) |chest| if (chest < play.hero.chests.len) play.hero.collectChestLoot(chest);
                },
                .collapse_boulders => if (scene) |play| {
                    const location = entry.boulders[i].?;
                    if (play.area.boulderState(location) == .pending) {
                        if (play.area.startBoulders(location)) {
                            const center = play.area.boulderCenter(location).?;
                            play.hero.caveTremor(center);
                            if (rule.hold_for_boulders) play.hero.frameCaveIn(center);
                        }
                        run.action = i;
                        return;
                    }
                },
                .face_boulders => if (scene) |play| {
                    const location = entry.boulders[i].?;
                    const center = play.area.boulderCenter(location) orelse continue;
                    if (run.turn == null) {
                        const from = play.hero.face;
                        const towards = calc.directionOrFacing(center.subtract(play.hero.pos), from);
                        run.turn = .{ .from = from, .angle = calc.angleXZ(from, towards) };
                        play.hero.turn_goal = null;
                    }
                    const turn = &run.turn.?;
                    turn.elapsed += dt;
                    const progress = calc.ease(turn.elapsed, 0, turn_time);
                    play.hero.face = calc.Rotation.of(-turn.angle * progress).yaw(turn.from);
                    play.hero.startled = calc.ease(turn.elapsed, 0, turn_time * 0.70);
                    if (turn.elapsed < turn_time) {
                        run.action = i;
                        return;
                    }
                    run.turn = null;
                },
                .open_dialog => {
                    rt.open(action.target);
                    return;
                },
                .open_shop => {
                    rt.openShop(action.shop.?);
                    return;
                },
                .wait => {
                    run.delay = @floatFromInt(action.seconds);
                    return;
                },
            }
        }
        run.action = null;
        run.chest = null;
    }
};

test "scheduled conditions use current flags and dialogue progress" {
    var map = World{};
    defer map.deinit();
    const on = try map.script.addFlag();
    const off = try map.script.addFlag();
    const result = try map.script.addFlag();
    var line: Id = 0;
    for (0..max_lines) |_| line = try map.script.addLine(0);
    for (0..2) |_| _ = try map.script.addTrigger();
    const matches = &map.script.triggers.items[0];
    const incomplete = &map.script.triggers.items[1];
    for ([_]*Trigger{ matches, incomplete }) |rule| {
        rule.event = .conditions_match;
        rule.actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = result });
    }
    try matches.conditions.values.appendSlice(&.{
        .{ .kind = .flag_on, .target = on },
        .{ .kind = .flag_off, .target = off },
        .{ .kind = .finished_dialog, .target = line },
    });
    incomplete.conditions.values.appendAssumeCapacity(.{ .kind = .flag_off });

    var rt = Runtime{};
    rt.set(&map.script, on, true);
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expect(!rt.flags.isSet(2));
    rt.open(line);
    rt.choose(&map.script, 0);
    rt.set(&map.script, off, true);
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expect(!rt.flags.isSet(2));
    rt.set(&map.script, off, false);
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expect(rt.flags.isSet(2) and !rt.runs[1].fired);
}
