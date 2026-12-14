const std = @import("std");
const allocator = std.heap.page_allocator;
const wire_options: std.json.StringifyOptions = .{ .emit_null_optional_fields = false };

pub const Id = u32;
pub const max_lines = 96;
pub const max_triggers = 48;
pub const max_flags = 32;

pub fn List(comptime T: type, comptime capacity: usize) type {
    return struct {
        pub const max = capacity;
        values: std.BoundedArray(T, capacity) = .{ .buffer = @splat(std.mem.zeroes(T)) },

        const Self = @This();
        const Wire = if (T == u8) []const u8 else []const T;

        pub fn items(self: *const Self) Wire {
            return self.values.constSlice();
        }

        fn sameScriptList(a: *const Self, b: *const Self) bool {
            return Script.sameRows(a.items(), b.items());
        }

        pub fn fromSlice(data: Wire) !Self {
            var list = Self{};
            list.values.appendSlice(data) catch return error.LengthMismatch;
            return list;
        }

        pub fn jsonStringify(self: *const Self, writer: anytype) !void {
            try writer.write(self.items());
        }

        pub fn jsonParse(gpa: std.mem.Allocator, scanner: anytype, options: std.json.ParseOptions) !Self {
            const data = try std.json.innerParse(Wire, gpa, scanner, options);
            return fromSlice(data);
        }
    };
}

pub const Label = List(u8, 64);
pub const LocationName = List(u8, @import("map_files.zig").max_name);
pub const Prose = List(u8, 512);
pub const Caption = List(u8, 112);
pub const max_text = @max(Label.max, Prose.max, Caption.max);
pub const Portrait = enum { none, hero, pib, golem, bloat, slime, regal_slime, spine_spitter, bird, rat };

pub const PortraitStyle = struct {
    background_top: u24 = 0x647971,
    background_bottom: u24 = 0x131822,
    key_angle: i16 = -40,
    key: u8 = 105,
    fill: u8 = 42,
    rim: u8 = 95,

    pub const min_key_angle = -180;
    pub const max_key_angle = 180;
    pub const max_intensity = 150;
};

pub const Choice = struct {
    text: Caption = .{},
    next: Id = 0,
    set_flag: Id = 0,
};
pub const Choices = List(Choice, 4);

pub const Line = struct {
    id: Id = 0,
    dialog: Id = 0,
    name: Label = .{},
    speaker: Label = .{},
    portrait: Portrait = .none,
    portrait_style: ?PortraitStyle = null,
    text: Prose = .{},
    next: Id = 0,
    choices: Choices = .{},

    pub fn root(line: *const Line) Id {
        return if (line.dialog == 0) line.id else line.dialog;
    }

    pub fn style(line: *const Line) PortraitStyle {
        return line.portrait_style orelse .{};
    }

    pub fn setStyle(line: *Line, settings: PortraitStyle) void {
        line.portrait_style = if (std.meta.eql(settings, PortraitStyle{})) null else settings;
    }
};

fn thought(text: []const u8) Line {
    return .{ .speaker = label("Wanderer"), .portrait = .hero, .text = Prose.fromSlice(text) catch unreachable };
}

pub const bridge_thought = thought("I bet I could fell this tree with a weapon...");
pub const vines_thought = thought("Dense vines block the way. Hmm...");
pub const gate_thought = thought("This won't open from this side.");

pub const Event = enum {
    new_game,
    first_movement,
    map_start,
    enter_location,
    interact,
    conditions_match,
    boulders_landed,
    chest_opened,

    pub fn usesLocation(event: Event) bool {
        return switch (event) {
            .enter_location, .interact, .boulders_landed, .chest_opened => true,
            .new_game, .first_movement, .map_start, .conditions_match => false,
        };
    }

    pub fn oneShot(event: Event) bool {
        return switch (event) {
            .new_game, .first_movement, .map_start => true,
            .enter_location, .interact, .conditions_match, .boulders_landed, .chest_opened => false,
        };
    }
};
pub const TargetKind = enum { flag, dialog, none };
pub const ConditionKind = enum {
    flag_on,
    flag_off,
    finished_dialog,

    pub fn targetKind(kind: ConditionKind) TargetKind {
        return switch (kind) {
            .flag_on, .flag_off => .flag,
            .finished_dialog => .dialog,
        };
    }
};
pub const Condition = struct { kind: ConditionKind = .flag_on, target: Id = 0 };
pub const ActionKind = enum {
    open_dialog,
    set_flag,
    clear_flag,
    wait,
    clear_equipment,
    collapse_boulders,
    face_boulders,
    collect_chest_item,
    wake_hero,
    show_title,

    pub const Parameter = enum { dialog, flag, delay, boulder_location, title, none };

    pub fn parameter(kind: ActionKind) Parameter {
        return switch (kind) {
            .open_dialog => .dialog,
            .set_flag, .clear_flag => .flag,
            .wait => .delay,
            .collapse_boulders, .face_boulders => .boulder_location,
            .show_title => .title,
            .clear_equipment, .collect_chest_item, .wake_hero => .none,
        };
    }

    pub fn targetKind(kind: ActionKind) TargetKind {
        return switch (kind.parameter()) {
            .dialog => .dialog,
            .flag => .flag,
            .delay, .boulder_location, .title, .none => .none,
        };
    }

    pub fn usesBoulders(kind: ActionKind) bool {
        return kind.parameter() == .boulder_location;
    }
};
pub const Action = struct {
    kind: ActionKind = .open_dialog,
    target: Id = 0,
    seconds: u8 = 1,
    text: Label = .{},
    location: LocationName = .{},
    use_trigger_location: ?bool = null,

    fn isConfigured(action: *const Action, s: *const Script, event: Event, boulder_location: ?u32) bool {
        return switch (action.kind) {
            .wait => action.seconds > 0,
            .open_dialog => s.isDialog(action.target),
            .set_flag, .clear_flag => Script.index(s.flags.items, action.target) != null,
            .collapse_boulders, .face_boulders => boulder_location != null,
            .show_title => action.text.items().len != 0,
            .collect_chest_item => event == .chest_opened,
            .clear_equipment, .wake_hero => true,
        };
    }

    pub fn boulderLocation(action: *const Action, rule: *const Trigger) []const u8 {
        if (action.location.items().len != 0) return action.location.items();
        return if ((action.use_trigger_location orelse true) and rule.event.usesLocation()) rule.location.items() else "";
    }
};
pub const Trigger = struct {
    id: Id = 0,
    name: Label = .{},
    event: Event = .enter_location,
    location: LocationName = .{},
    enabled: bool = true,
    repeat: bool = false,
    priority: i8 = 0,
    hold_for_boulders: bool = false,
    conditions: List(Condition, 6) = .{},
    actions: List(Action, 8) = .{},

    fn eventLocation(rule: *const Trigger, w: *const World) ?*const @import("world.zig").Placement {
        return if (rule.event.usesLocation()) w.namedLocation(rule.location.items()) else null;
    }

    fn canSchedule(rule: *const Trigger, has_location: bool) bool {
        return rule.enabled and (!rule.event.usesLocation() or has_location) and
            (rule.event != .conditions_match or rule.conditions.items().len != 0);
    }

    pub fn linkedTo(rule: *const Trigger, name: []const u8) bool {
        if (name.len == 0) return false;
        if (sameLabel(rule.location.items(), name)) return true;
        for (rule.actions.items()) |*a| {
            if (a.kind.usesBoulders() and sameLabel(a.location.items(), name)) return true;
        }
        return false;
    }

    pub fn renameLocation(rule: *Trigger, old: []const u8, name: LocationName) void {
        if (old.len == 0) return;
        if (sameLabel(rule.location.items(), old)) rule.location = name;
        for (rule.actions.values.slice()) |*a| {
            if (a.kind.usesBoulders() and sameLabel(a.location.items(), old)) {
                a.location = name;
                a.use_trigger_location = if (name.items().len == 0) false else null;
            }
        }
    }
};

pub const Flag = struct { id: Id = 0, name: Label = .{} };
pub const Record = enum {
    dialog_line,
    trigger,
    script_flag,
    script_ids,

    fn storage(comptime kind: Record) struct { field: []const u8, limit: usize } {
        return switch (kind) {
            .dialog_line => .{ .field = "lines", .limit = max_lines },
            .trigger => .{ .field = "triggers", .limit = max_triggers },
            .script_flag => .{ .field = "flags", .limit = max_flags },
            .script_ids => @compileError("Script ID history does not store rows"),
        };
    }
};

const IdHistory = struct {
    dialog_line: Id = 0,
    trigger: Id = 0,
    script_flag: Id = 0,

    fn merge(history: *IdHistory, other: IdHistory) void {
        inline for (comptime std.meta.fieldNames(IdHistory)) |field| {
            @field(history, field) = @max(@field(history, field), @field(other, field));
        }
    }
};

pub const Script = struct {
    lines: std.ArrayListUnmanaged(Line) = .{},
    triggers: std.ArrayListUnmanaged(Trigger) = .{},
    flags: std.ArrayListUnmanaged(Flag) = .{},
    id_history: IdHistory = .{},

    pub fn deinit(s: *Script) void {
        s.lines.deinit(allocator);
        s.triggers.deinit(allocator);
        s.flags.deinit(allocator);
        s.* = .{};
    }

    pub fn clone(s: *const Script) !Script {
        var out = Script{ .id_history = s.id_history };
        errdefer out.deinit();
        out.lines = try s.lines.clone(allocator);
        out.triggers = try s.triggers.clone(allocator);
        out.flags = try s.flags.clone(allocator);
        return out;
    }

    pub fn sameRecords(a: *const Script, b: *const Script) bool {
        return sameRows(a.lines.items, b.lines.items) and sameRows(a.triggers.items, b.triggers.items) and sameRows(a.flags.items, b.flags.items);
    }

    fn sameRows(a: anytype, b: @TypeOf(a)) bool {
        if (std.meta.Elem(@TypeOf(a)) == u8) return std.mem.eql(u8, a, b);
        if (a.len != b.len) return false;
        for (a, b) |*left, *right| if (!sameValue(left, right)) return false;
        return true;
    }

    fn sameValue(a: anytype, b: @TypeOf(a)) bool {
        const T = @TypeOf(a.*);
        if (@typeInfo(T) != .@"struct") return std.meta.eql(a.*, b.*);
        if (@hasDecl(T, "sameScriptList")) return a.sameScriptList(b);
        inline for (std.meta.fields(T)) |field| {
            if (!sameValue(&@field(a.*, field.name), &@field(b.*, field.name))) return false;
        }
        return true;
    }

    pub fn mergeIdHistory(s: *Script, other: *const Script) void {
        s.id_history.merge(other.id_history);
    }

    pub fn index(records: anytype, id: Id) ?usize {
        if (id == 0) return null;
        for (records, 0..) |*record, i| if (record.id == id) return i;
        return null;
    }

    pub fn line(s: *const Script, id: Id) ?*const Line {
        return &s.lines.items[index(s.lines.items, id) orelse return null];
    }

    fn highestId(records: anytype) Id {
        var last: Id = 0;
        for (records) |*record| last = @max(last, record.id);
        return last;
    }

    pub fn addLine(s: *Script, dialog: Id) !Id {
        return s.issue(.dialog_line, Line{ .dialog = dialog, .name = label(if (dialog == 0) "New conversation" else "New line") });
    }

    pub fn addTrigger(s: *Script) !Id {
        return s.issue(.trigger, Trigger{ .name = label("New trigger") });
    }

    pub fn addFlag(s: *Script) !Id {
        return s.issue(.script_flag, Flag{ .name = label("New flag") });
    }

    fn issue(s: *Script, comptime kind: Record, record: anytype) !Id {
        const spec = comptime kind.storage();
        const records = &@field(s, spec.field);
        const last = &@field(s.id_history, @tagName(kind));
        var next = record;
        next.id = std.math.add(Id, @max(last.*, highestId(records.items)), 1) catch return error.ScriptLimit;
        try append(records, spec.limit, next);
        last.* = next.id;
        return next.id;
    }

    fn append(records: anytype, limit: usize, record: anytype) !void {
        if (records.items.len >= limit) return error.ScriptLimit;
        if (record.id == 0 or index(records.items, record.id) != null) return error.InvalidScript;
        try records.append(allocator, record);
    }

    pub fn parse(s: *Script, record: Record, raw: []const u8) !void {
        switch (record) {
            .script_ids => {
                const parsed = try parseJson(IdHistory, raw);
                defer parsed.deinit();
                s.id_history.merge(parsed.value);
            },
            inline else => |kind| try s.parseRecord(kind, raw),
        }
    }

    fn parseJson(comptime T: type, raw: []const u8) !std.json.Parsed(T) {
        return std.json.parseFromSlice(T, allocator, raw, .{}) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return error.InvalidScript,
        };
    }

    fn parseRecord(s: *Script, comptime kind: Record, raw: []const u8) !void {
        const spec = comptime kind.storage();
        const rows = &@field(s, spec.field);
        const parsed = try parseJson(@TypeOf(rows.items[0]), raw);
        defer parsed.deinit();
        try append(rows, spec.limit, parsed.value);
        const last = &@field(s.id_history, @tagName(kind));
        last.* = @max(last.*, parsed.value.id);
    }

    pub fn write(s: *const Script, out: anytype) !void {
        var history = s.id_history;
        inline for (comptime std.enums.values(Record)) |kind| {
            if (kind == .script_ids) continue;
            const spec = comptime kind.storage();
            const rows = @field(s, spec.field).items;
            try writeRecords(kind, rows, out);
            const last = &@field(history, @tagName(kind));
            if (last.* <= highestId(rows)) last.* = 0;
        }
        if (!std.meta.eql(history, IdHistory{})) try writeRecords(.script_ids, &[_]IdHistory{history}, out);
    }

    fn writeRecords(comptime record: Record, rows: anytype, out: anytype) !void {
        for (rows) |*row| {
            try out.writeAll(@tagName(record) ++ ": ");
            try std.json.stringify(row.*, wire_options, out);
            try out.writeByte('\n');
        }
    }

    pub fn removeLine(s: *Script, id: Id) void {
        const at = index(s.lines.items, id) orelse return;
        const whole = s.lines.items[at].dialog == 0;
        var i = s.lines.items.len;
        while (i > 0) {
            i -= 1;
            const row = &s.lines.items[i];
            if (row.id == id or (whole and row.dialog == id)) {
                _ = s.lines.orderedRemove(i);
                continue;
            }
            if (row.next == id) row.next = 0;
            for (row.choices.values.slice()) |*choice| if (choice.next == id) {
                choice.next = 0;
            };
        }
        if (whole) s.clearTarget(.dialog, id);
    }

    pub fn removeFlag(s: *Script, id: Id) void {
        _ = s.flags.orderedRemove(index(s.flags.items, id) orelse return);
        for (s.lines.items) |*row| for (row.choices.values.slice()) |*choice| if (choice.set_flag == id) {
            choice.set_flag = 0;
        };
        s.clearTarget(.flag, id);
    }

    fn clearTarget(s: *Script, kind: TargetKind, id: Id) void {
        for (s.triggers.items) |*rule| {
            for (rule.actions.values.slice()) |*a| if (a.kind.targetKind() == kind and a.target == id) {
                a.target = 0;
            };
            for (rule.conditions.values.slice()) |*c| if (c.kind.targetKind() == kind and c.target == id) {
                c.target = 0;
            };
        }
    }

    pub fn validate(s: *const Script) !void {
        for (s.lines.items) |*row| {
            if (row.portrait_style) |settings| {
                if (settings.key_angle < PortraitStyle.min_key_angle or settings.key_angle > PortraitStyle.max_key_angle or
                    @max(settings.key, settings.fill, settings.rim) > PortraitStyle.max_intensity) return error.InvalidScript;
            }
            if (row.dialog != 0 and !s.isDialog(row.dialog)) return error.InvalidScript;
            if (!s.canGo(row.root(), row.next)) return error.InvalidScript;
            for (row.choices.items()) |*choice| {
                if (!s.canGo(row.root(), choice.next) or !s.validTarget(.flag, choice.set_flag)) return error.InvalidScript;
            }
        }
        for (s.triggers.items) |*rule| {
            for (rule.conditions.items()) |c| {
                if (!s.validTarget(c.kind.targetKind(), c.target)) return error.InvalidScript;
            }
            for (rule.actions.items()) |a| {
                if (!s.validTarget(a.kind.targetKind(), a.target)) return error.InvalidScript;
            }
        }
    }

    fn validTarget(s: *const Script, kind: TargetKind, id: Id) bool {
        if (id == 0) return true;
        return switch (kind) {
            .dialog => s.isDialog(id),
            .flag => index(s.flags.items, id) != null,
            .none => false,
        };
    }

    pub fn isDialog(s: *const Script, id: Id) bool {
        return (s.line(id) orelse return false).dialog == 0;
    }

    fn canGo(s: *const Script, dialog: Id, id: Id) bool {
        if (id == 0) return true;
        return (s.line(id) orelse return false).root() == dialog;
    }
};

pub fn label(value: []const u8) Label {
    return Label.fromSlice(value) catch unreachable;
}

const World = @import("world.zig").World;
const sameLabel = @import("world.zig").sameLabel;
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
            if (rule.canSchedule(rule.eventLocation(w) != null) and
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

    const fade_in: f32 = 0.85;
    const fade_out_start: f32 = 3;
    const fade_out_end: f32 = 4.25;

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

const Run = struct {
    was_ready: bool = false,
    fired: bool = false,
    action: ?usize = null,
    delay: f32 = 0,
    turn: ?struct { from: V, angle: f32, elapsed: f32 = 0 } = null,
    chest: ?usize = null,

    fn start(run: *Run, chest: ?usize) void {
        run.action = 0;
        run.fired = true;
        run.chest = chest;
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

        fn contains(entry: *const Entry, x: f32, z: f32) bool {
            const location = entry.location orelse return false;
            return location.region.contains(x, z);
        }
    };

    const Location = struct { id: u32, region: @import("world.zig").Region };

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
            const placement = rule.eventLocation(w);
            const location: ?Location = if (placement) |p| .{ .id = p.id, .region = p.region() } else null;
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
    runs: [max_triggers]Run = @splat(.{}),
    flags: std.StaticBitSet(max_flags) = .initEmpty(),
    finished: std.StaticBitSet(max_lines) = .initEmpty(),
    started: bool = false,
    shown: Id = 0,
    standalone: ?*const Line = null,
    active: bool = false,
    cursor: usize = 0,
    fade: f32 = 0,
    scroll: usize = 0,
    prompt_ready: bool = false,
    first_movement_pending: bool = false,
    wake: ?@import("hero_motion.zig").Wake = null,
    title: ?Title = null,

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
        first_movement_pending: bool = false,

        const Step = struct {
            trigger: Id,
            action: usize,
            delay: f32,
            chest: ?ArenaChest.Anchor,
            signature: ?u64 = null,
        };

        const ArenaChest = @import("arena.zig").Chest;
        const Chest = @import("game.zig").Chest;

        fn signature(rule: *const Trigger) u64 {
            const Hasher = std.hash.Wyhash;
            const Writer = std.io.Writer(*Hasher, error{}, struct {
                fn write(hash: *Hasher, bytes: []const u8) error{}!usize {
                    hash.update(bytes);
                    return bytes.len;
                }
            }.write);
            var hash = Hasher.init(0);
            std.json.stringify(.{ .event = rule.event, .location = rule.location, .actions = rule.actions }, wire_options, Writer{ .context = &hash }) catch unreachable;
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
                for (&state.steps) |step| {
                    const saved = step orelse continue;
                    if (rule.id != saved.trigger or !rule.enabled or saved.action > rule.actions.items().len) continue;
                    if (!std.math.isFinite(saved.delay) or saved.delay < 0) continue;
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
        rt.active = true;
        rt.cursor = 0;
        rt.scroll = 0;
    }

    pub fn openStandalone(rt: *Runtime, comptime line: *const Line) void {
        rt.open(0);
        rt.standalone = line;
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
        const options = line.choices.items();
        if (options.len > 0 and choice >= options.len) return;
        const next = if (options.len > 0) options[choice].next else line.next;
        if (options.len > 0) rt.set(s, options[choice].set_flag, true);
        if (next != 0) return rt.open(next);
        rt.finished.set(Script.index(s.lines.items, line.root()).?);
        rt.active = false;
    }

    fn set(rt: *Runtime, s: *const Script, flag: Id, value: bool) void {
        if (Script.index(s.flags.items, flag)) |i| rt.flags.setValue(i, value);
    }

    fn holds(rt: *const Runtime, entry: *const Schedule.Entry) bool {
        const needed = entry.conditions orelse return false;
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

    pub fn canInteract(rt: *Runtime, w: *const World, x: f32, z: f32) bool {
        for (rt.scheduleFor(w)) |*entry| {
            const rule = &w.script.triggers.items[entry.index];
            if (rule.event == .interact and available(rule, entry, &rt.runs[entry.index]) and entry.contains(x, z) and rt.holds(entry)) return true;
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
                if (rule.event != .boulders_landed or !available(rule, entry, run) or !rt.holds(entry)) continue;
                const location = entry.location orelse continue;
                if (!entry.contains(hero.x, hero.z)) continue;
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
    }

    const OpenedChest = struct { index: usize, at: @import("arena.zig").Chest };

    fn fire(rt: *Runtime, w: *const World, event: Event, chest: ?OpenedChest, scene: ?Scene) void {
        for (rt.scheduleFor(w)) |*entry| {
            const rule = &w.script.triggers.items[entry.index];
            const run = &rt.runs[entry.index];
            if (rule.event != event or !available(rule, entry, run) or !rt.holds(entry)) continue;
            if (chest) |opened| if (!entry.contains(opened.at.x, opened.at.z)) continue;
            run.start(if (chest) |opened| opened.index else null);
            rt.advance(&w.script, run, rule, entry, 0, scene);
        }
    }

    pub fn chestOpened(rt: *Runtime, w: *const World, chest: usize, scene: Scene) void {
        rt.fire(w, .chest_opened, .{ .index = chest, .at = scene.hero.chests.constSlice()[chest].at }, scene);
    }

    pub fn tick(rt: *Runtime, w: *const World, x: f32, z: f32, interact: bool, dt: f32, scene: ?Scene) void {
        rt.startMap(w, scene);
        if (rt.active or rt.wake != null) return;
        const s = &w.script;
        var pressed = interact;
        for (rt.scheduleFor(w)) |*entry| {
            const rule = &s.triggers.items[entry.index];
            const run = &rt.runs[entry.index];
            const event = switch (rule.event) {
                .new_game, .first_movement, .map_start, .chest_opened => false,
                .enter_location, .interact => entry.contains(x, z),
                .conditions_match => rule.conditions.items().len > 0 and rt.holds(entry),
                .boulders_landed => if (scene) |sweep| if (entry.location) |loc| sweep.area.boulderState(loc.id) == .landed else false else false,
            };
            const start = event and (if (rule.event == .interact) pressed else !run.was_ready);
            run.was_ready = event;
            if (start and available(rule, entry, run) and (rule.event == .conditions_match or rt.holds(entry))) {
                run.start(null);
                if (rule.event == .interact) pressed = false;
            }
            rt.advance(s, run, rule, entry, dt, scene);
        }
    }

    fn advance(rt: *Runtime, s: *const Script, run: *Run, rule: *const Trigger, entry: *const Schedule.Entry, dt: f32, scene: ?Scene) void {
        if (rt.active or rt.wake != null) return;
        var i = run.action orelse return;
        run.delay = @max(0, run.delay - dt);
        if (run.delay > 0) return;
        const actions = rule.actions.items();
        while (i < actions.len) : (i += 1) {
            run.action = i + 1;
            if (!entry.actions.isSet(i)) continue;
            const action = &actions[i];
            switch (action.kind) {
                .wake_hero => if (scene) |play| {
                    play.hero.holdForScript();
                    play.hero.motion = .{};
                    play.hero.climb = null;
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

test "script records survive a map round trip with UTF-8, paragraph breaks and links" {
    const world = @import("world.zig");
    var source = try world.loadBundled(world.fixtureName("dialogue"));
    defer source.deinit();
    const encoded = try source.text();
    defer world.gpa.free(encoded);
    var result = try world.parse(encoded);
    defer result.deinit();
    const line = result.script.line(1).?;
    try std.testing.expectEqualStrings(source.script.line(1).?.text.items(), line.text.items());
    try std.testing.expectEqualStrings("I’m looking for the old road.", line.choices.items()[0].text.items());
    try std.testing.expectEqual(Portrait.golem, line.portrait);
    try std.testing.expectEqual(@as(Id, 2), line.choices.items()[0].next);
    try std.testing.expectEqualStrings("crossing", result.script.triggers.items[0].location.items());
    try std.testing.expectError(error.InvalidScript, world.parse("version: 5\ndialog_line: {\"id\":1,\"next\":2}\n"));
}

test "script IDs above the old limit survive save and reload without reusing deleted IDs" {
    const world = @import("world.zig");
    var map = try world.parse("version: 5\ndialog_line: {\"id\":65535}\ndialog_line: {\"id\":1}\n");
    defer map.deinit();
    map.script.removeLine(1);
    const id = try map.script.addLine(0);
    try std.testing.expectEqual(@as(Id, 65536), id);
    map.script.removeLine(id);
    const encoded = try map.text();
    defer world.gpa.free(encoded);
    var reopened = try world.parse(encoded);
    defer reopened.deinit();
    try std.testing.expectEqual(@as(Id, 65537), try reopened.script.addLine(0));
}

test "deleted script IDs remain reserved after a map round trip" {
    const world = @import("world.zig");
    var map = try world.parse(
        \\version: 5
        \\dialog_line: {"id":4}
        \\trigger: {"id":7,"event":"map_start","actions":[{"kind":"set_flag","target":12}]}
        \\script_flag: {"id":12}
    );
    defer map.deinit();
    var runtime = Runtime{};
    runtime.startMap(&map, null);
    runtime.open(4);
    runtime.choose(&map.script, 0);
    const checkpoint = Runtime.Checkpoint.capture(&runtime, &map.script, &.{});
    try std.testing.expect(checkpoint.flags[0] == 12 and checkpoint.conversations[0] == 4 and checkpoint.triggers[0] == 7);

    const before = try map.text();
    defer world.gpa.free(before);
    try std.testing.expect(std.mem.indexOf(u8, before, "script_ids:") == null);
    map.script.removeLine(4);
    map.script.removeFlag(12);
    _ = map.script.triggers.orderedRemove(0);
    const encoded = try map.text();
    defer world.gpa.free(encoded);
    try std.testing.expect(std.mem.indexOf(u8, encoded, "script_ids:") != null);
    var reopened = try world.parse(encoded);
    defer reopened.deinit();
    try std.testing.expectEqual(@as(Id, 5), try reopened.script.addLine(0));
    try std.testing.expectEqual(@as(Id, 8), try reopened.script.addTrigger());
    try std.testing.expectEqual(@as(Id, 13), try reopened.script.addFlag());

    var restored = Runtime{};
    checkpoint.restore(&restored, &reopened.script, &.{});
    try std.testing.expect(!restored.flags.isSet(0));
    try std.testing.expect(!restored.finished.isSet(0));
    try std.testing.expect(!restored.runs[0].fired);
}

test "clearing an explicit boulder location does not fall back to the trigger location" {
    var rule = Trigger{ .location = try LocationName.fromSlice("approach") };
    try rule.actions.values.append(.{ .kind = .collapse_boulders, .location = try LocationName.fromSlice("collapse") });
    try std.testing.expectEqualStrings("collapse", rule.actions.items()[0].boulderLocation(&rule));
    rule.renameLocation("collapse", .{});
    try std.testing.expectEqualStrings("", rule.actions.items()[0].boulderLocation(&rule));
    try rule.actions.values.append(.{ .kind = .collapse_boulders });
    try std.testing.expectEqualStrings("approach", rule.actions.items()[1].boulderLocation(&rule));
}

test "a boulder settle rule leaves its prerequisite group free to fall" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .location_name = @import("world.zig").boundedName("approach") });
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.event = .boulders_landed;
    rule.location = try LocationName.fromSlice("approach");
    try rule.actions.values.append(.{ .kind = .collapse_boulders });
    try rule.actions.values.append(.{ .kind = .collapse_boulders, .location = try LocationName.fromSlice("exit") });
    try std.testing.expect(!controlsBoulders(&map, "approach"));
    try std.testing.expect(controlsBoulders(&map, "exit"));
    try rule.conditions.values.append(.{ .kind = .flag_on, .target = 0 });
    try std.testing.expect(!controlsBoulders(&map, "exit"));
    rule.conditions.values.len = 0;
    rule.renameLocation("approach", .{});
    try std.testing.expect(!controlsBoulders(&map, "exit"));
    rule.event = .conditions_match;
    try std.testing.expect(!controlsBoulders(&map, "exit"));
}

test "interact requires an action that can run for the trigger" {
    const world = @import("world.zig");
    var map = World{};
    defer map.deinit();
    const name = "approach";
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = world.boundedName(name) });
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.event = .interact;
    rule.location = try LocationName.fromSlice(name);
    try rule.actions.values.append(.{ .kind = .show_title });
    try rule.actions.values.append(.{ .kind = .collect_chest_item });
    try rule.actions.values.append(.{ .kind = .collapse_boulders });
    var rt = Runtime{};
    try std.testing.expect(!rt.canInteract(&map, 0, 0));

    rule.actions.values.slice()[0].text = label("Coast");
    rt = .{};
    try std.testing.expect(rt.canInteract(&map, 0, 0));

    rule.actions.values.slice()[0].text = .{};
    _ = try map.add(.{ .kind = .boulder, .x = 3, .z = 0, .location_name = world.boundedName(name) });
    rt = .{};
    try std.testing.expect(rt.canInteract(&map, 0, 0));
}

test "interaction opens a branch and ordered actions resume after dialogue and wait" {
    const world = @import("world.zig");
    var map = try world.loadBundled(world.fixtureName("dialogue"));
    defer map.deinit();
    const data = &map.script;
    var rt = Runtime{};
    rt.tick(&map, 5, 0, true, 0, null);
    try std.testing.expect(!rt.active);
    try std.testing.expect(rt.canInteract(&map, 0, 0));
    rt.tick(&map, 0, 0, true, 0, null);
    try std.testing.expectEqual(@as(Id, 1), rt.shown);
    rt.choose(data, 0);
    try std.testing.expectEqual(@as(Id, 2), rt.shown);
    try std.testing.expect(rt.flags.isSet(0));
    try std.testing.expect(!rt.finished.isSet(0));
    rt.choose(data, 0);
    try std.testing.expect(!rt.active);
    try std.testing.expect(!rt.canInteract(&map, 0, 0));
    rt.tick(&map, 0, 0, false, 0, null);
    rt.tick(&map, 0, 0, false, 0.5, null);
    try std.testing.expect(!rt.active);
    rt.tick(&map, 0, 0, false, 0.5, null);
    try std.testing.expectEqual(@as(Id, 3), rt.shown);
    rt.choose(data, 0);
    rt.tick(&map, 0, 0, false, 10, null);
    try std.testing.expect(!rt.active);
}

test "chest rules resume in priority order after a wake action" {
    const world = @import("world.zig");
    var map = World{};
    defer map.deinit();
    const name = world.boundedName("chest");
    _ = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    _ = try map.add(.{ .kind = .chest, .x = 4, .z = 0 });
    const flag = try map.script.addFlag();
    _ = try map.script.addTrigger();
    _ = try map.script.addTrigger();
    const rules = map.script.triggers.items;
    for (rules) |*rule| {
        rule.event = .chest_opened;
        rule.location = try LocationName.fromSlice(name.constSlice());
    }
    rules[0].actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = flag });
    rules[1].priority = 1;
    rules[1].actions.values.appendAssumeCapacity(.{ .kind = .wake_hero });
    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    var g = Game.fresh(area);
    g.start(.heavy);
    g.motion.guard = 1;
    const scene = Scene{ .hero = &g, .area = area };
    g.script.chestOpened(&map, 0, scene);
    try std.testing.expect(g.script.wake != null and !g.script.flags.isSet(0));
    try std.testing.expect(g.action == .idle and g.motion.guard == 0);
    g.script.wake = null;
    g.script.tick(&map, g.pos.x, g.pos.z, false, 0, scene);
    try std.testing.expect(g.script.flags.isSet(0));
}

test "a held wait runs without another action" {
    var map = World{};
    defer map.deinit();
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.event = .map_start;
    rule.hold_for_boulders = true;
    rule.actions.values.appendAssumeCapacity(.{ .kind = .wait, .seconds = 1 });
    const area = try Arena.create();
    defer area.destroy();
    var rt = Runtime{};
    const pos = V{ .x = 0, .y = 0, .z = 0 };
    rt.startMap(&map, null);
    try std.testing.expectEqual(.hold, rt.travelerHold(&map, pos, null, area));
    rt.tick(&map, 0, 0, false, 1, null);
    try std.testing.expectEqual(.none, rt.travelerHold(&map, pos, null, area));
}

test "a checkpoint resumes the next action of a one-shot script after its remaining wait" {
    var map = World{};
    defer map.deinit();
    const flag = try map.script.addFlag();
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.event = .map_start;
    rule.actions.values.appendAssumeCapacity(.{ .kind = .wait, .seconds = 2 });
    rule.actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = flag });
    var original = Runtime{};
    original.startMap(&map, null);
    original.tick(&map, 0, 0, false, 0.5, null);
    const saved = Runtime.Checkpoint.capture(&original, &map.script, &.{});
    var resumed = Runtime{};
    saved.restore(&resumed, &map.script, &.{});
    resumed.tick(&map, 0, 0, false, 1, null);
    try std.testing.expect(!resumed.flags.isSet(0));
    resumed.tick(&map, 0, 0, false, 0.5, null);
    try std.testing.expect(resumed.flags.isSet(0));

    try rule.actions.values.insert(0, .{ .kind = .wait });
    var revised = Runtime{};
    saved.restore(&revised, &map.script, &.{});
    revised.tick(&map, 0, 0, false, 10, null);
    try std.testing.expect(!revised.flags.isSet(0));
    try std.testing.expect(revised.runs[0].action == null);
}

test "equal priority triggers run in file order and observe earlier actions" {
    const world = @import("world.zig");
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = world.boundedName("gate") });
    const flag = try map.script.addFlag();
    const line = try map.script.addLine(0);
    _ = try map.script.addTrigger();
    _ = try map.script.addTrigger();
    const rules = map.script.triggers.items;
    rules[0].event = .interact;
    rules[0].location = try LocationName.fromSlice("GATE");
    rules[0].actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = flag });
    rules[1].event = .conditions_match;
    rules[1].conditions.values.appendAssumeCapacity(.{ .target = flag });
    rules[1].actions.values.appendAssumeCapacity(.{ .target = line });

    var rt = Runtime{};
    try std.testing.expect(rt.canInteract(&map, 0, 0));
    rt.tick(&map, 0, 0, true, 0, null);
    try std.testing.expect(rt.flags.isSet(0));
    try std.testing.expectEqual(line, rt.shown);
}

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

test "higher-priority entry runs first and a repeat needs a fresh entry" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = @import("world.zig").boundedName("gate") });
    const first = try map.script.addLine(0);
    const second = try map.script.addLine(0);
    _ = try map.script.addTrigger();
    _ = try map.script.addTrigger();
    for (map.script.triggers.items, [_]Id{ first, second }, 0..) |*rule, id, i| {
        rule.location = try LocationName.fromSlice("Gate");
        rule.repeat = true;
        rule.priority = @intCast(i);
        rule.actions.values.appendAssumeCapacity(.{ .target = id });
    }
    var rt = Runtime{};
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expectEqual(second, rt.shown);
    rt.choose(&map.script, 0);
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expectEqual(first, rt.shown);
    rt.choose(&map.script, 0);
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expect(!rt.active);
    rt.tick(&map, 5, 0, false, 0, null);
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expectEqual(second, rt.shown);
}
