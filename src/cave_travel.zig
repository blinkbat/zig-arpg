const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const sim = @import("game.zig");
const driver = @import("driver.zig");
const lighting = @import("lighting.zig");
const wardrobe = @import("wardrobe.zig");
const hud = @import("hud.zig");
const calc = @import("calc.zig");
const allocator = std.heap.page_allocator;

const fade_seconds: f32 = 0.32;
const message_seconds: f32 = 3;

const Curtain = struct {
    phase: enum { open, closing, opening } = .open,
    progress: f32 = 0,

    fn step(c: *Curtain, dt: f32) bool {
        switch (c.phase) {
            .open => {},
            .closing => {
                if (c.progress == 1) {
                    c.phase = .opening;
                    return true;
                }
                c.progress = @min(1, c.progress + dt / fade_seconds);
            },
            .opening => {
                c.progress = @max(0, c.progress - dt / fade_seconds);
                if (c.progress == 0) c.phase = .open;
            },
        }
        return false;
    }
};

const Parked = struct {
    game: sim.Game,
    cuts: wardrobe.Cuts,
    start: sim.V,
    bridge_falls: arena.BridgeFalls,
    boulder_falls: arena.BoulderFalls,
};

const Visit = struct {
    name: world.Name,
    map: *world.World,
    parked: ?*Parked = null,
    returns: Returns = .{},
};

const DoorAnchor = struct {
    name: @import("script.zig").LocationName,
    kind: world.Kind,
    x: f32,
    z: f32,
    seed: u64,

    fn capture(map_: *const world.World, id: u32) ?DoorAnchor {
        const p = map_.at(id) orelse return null;
        return .{
            .name = @import("script.zig").LocationName.fromSlice(p.door_name.constSlice()) catch unreachable,
            .kind = p.kind,
            .x = p.x,
            .z = p.z,
            .seed = p.seed,
        };
    }

    fn resolve(anchor: DoorAnchor, map_: *const world.World) ?u32 {
        if (map_.namedDoor(anchor.name.items())) |id| return id;
        for (map_.placements.items) |*p| {
            if (anchor.kind == p.kind and anchor.x == p.x and anchor.z == p.z and anchor.seed == p.seed) return p.id;
        }
        return null;
    }
};

const BackLink = struct {
    map: world.Name,
    door: u32,
    anchor: ?DoorAnchor = null,
};

pub const Returns = struct {
    const Route = struct { arrival: u32, source: BackLink, anchor: ?DoorAnchor = null };

    doors: [sim.cave_capacity]?Route = @splat(null),
    map_start: ?BackLink = null,

    fn source(links: *const Returns, site: *const sim.cave_model.Site) ?BackLink {
        for (&links.doors) |entry| {
            const route = entry orelse break;
            if (route.arrival == site.id) return route.source;
        }
        return if (site.kind == .cave_exit) links.map_start else null;
    }

    fn remember(links: *Returns, arrival: ?u32, anchor: ?DoorAnchor, back: BackLink) void {
        const door = arrival orelse {
            links.map_start = back;
            return;
        };
        for (&links.doors) |*entry| {
            if (entry.*) |route| {
                if (route.arrival != door) continue;
            }
            entry.* = .{ .arrival = door, .source = back, .anchor = anchor };
            break;
        }
    }

    pub fn valid(links: *const Returns) bool {
        if (links.map_start) |back| if (!validBack(back)) return false;
        for (&links.doors) |entry| {
            if (entry) |route| if (route.arrival == world.unplaced_id or !validBack(route.source)) return false;
        }
        return true;
    }

    fn validBack(back: BackLink) bool {
        return back.door != world.unplaced_id and back.map.len <= back.map.capacity() and
            (back.map.len == 0 or world.validDestination(back.map.constSlice()));
    }
};

pub const Travel = struct {
    curtain: Curtain = .{},
    visits: std.ArrayListUnmanaged(*Visit) = .{},
    current: ?*Visit = null,
    root_game: ?*Parked = null,
    root_returns: Returns = .{},
    message_left: f32 = 0,

    pub fn deinit(t: *Travel) void {
        for (t.visits.items) |visit| {
            if (visit.parked) |state| allocator.destroy(state);
            visit.map.deinit();
            allocator.destroy(visit.map);
            allocator.destroy(visit);
        }
        t.visits.deinit(allocator);
        if (t.root_game) |state| allocator.destroy(state);
        t.* = .{};
    }

    pub fn map(t: *const Travel, root: *const world.World) *const world.World {
        return if (t.current) |here| here.map else root;
    }

    pub fn name(t: *const Travel, root: []const u8) []const u8 {
        return if (t.current) |here| here.name.constSlice() else root;
    }

    pub fn returnLinks(t: *const Travel) Returns {
        return if (t.current) |here| here.returns else t.root_returns;
    }

    pub fn restoreReturns(t: *Travel, g: *sim.Game, links: *const Returns, map_: *const world.World) void {
        t.root_returns = .{ .map_start = links.map_start };
        for (&links.doors) |entry| {
            const route = entry orelse break;
            const id = if (route.anchor) |anchor| anchor.resolve(map_) orelse continue else route.arrival;
            t.root_returns.remember(id, route.anchor, route.source);
        }
        showReturns(g, &t.root_returns);
    }

    fn showReturns(g: *sim.Game, links: *const Returns) void {
        for (g.caves.slice()) |*c| c.returnable = links.source(&c.at) != null;
    }

    fn busy(t: *const Travel) bool {
        return t.curtain.phase != .open;
    }

    pub fn begin(t: *Travel, g: *const sim.Game) void {
        if (g.cave_request == null) return;
        t.message_left = 0;
        t.curtain = .{ .phase = .closing };
    }

    pub fn run(t: *Travel, d: *driver.Driver, g: *sim.Game, phase: *f32, dt: f32, input: sim.Input, advance_clock: bool, root: *const world.World, area: *arena.Arena) void {
        d.run(g, phase, dt, input, advance_clock, t.map(root), area);
        t.begin(g);
    }

    pub fn step(t: *Travel, g: *sim.Game, dt: f32, phase: f32, root: *const world.World, root_name: []const u8, store: world.Store, renderer: ?*lighting.Renderer, area: *arena.Arena) bool {
        t.message_left = @max(0, t.message_left - dt);
        const blocked = t.busy();
        if (!t.curtain.step(dt)) return blocked;
        const index = g.cave_request.?;
        g.cave_request = null;
        t.cross(g, g.caves.constSlice()[index].at, phase, root, root_name, store, renderer, area) catch |err| {
            t.message_left = message_seconds + fade_seconds;
            std.log.warn("cave travel failed ({s})", .{@errorName(err)});
        };
        return true;
    }

    fn find(t: *const Travel, name_: []const u8) ?*Visit {
        for (t.visits.items) |visit| if (map_files.sameName(visit.name.constSlice(), name_)) return visit;
        return null;
    }

    fn cross(t: *Travel, g: *sim.Game, at: sim.cave_model.Site, phase: f32, root: *const world.World, root_name: []const u8, store: world.Store, renderer: ?*lighting.Renderer, area: *arena.Arena) !void {
        const here = t.current;
        const from = if (here) |visit| &visit.returns else &t.root_returns;
        const back = if (at.hasDestination()) null else from.source(&at);
        var created: ?*Visit = null;
        errdefer if (created) |visit| {
            visit.map.deinit();
            allocator.destroy(visit.map);
            allocator.destroy(visit);
        };
        const next = take: {
            const destination = if (back) |link| link.map.constSlice() else direct: {
                if (!at.travels(false)) return error.NoDestination;
                if (at.destination.len == 0 and at.target_door.len != 0) break :take here;
                break :direct if (at.destination.len != 0) at.destination.constSlice() else world.default_cave;
            };
            if (map_files.sameName(destination, root_name)) break :take null;
            if (t.find(destination)) |visit| break :take visit;
            try t.visits.ensureUnusedCapacity(allocator, 1);
            const visit = try allocator.create(Visit);
            errdefer allocator.destroy(visit);
            const target = try allocator.create(world.World);
            errdefer allocator.destroy(target);
            target.* = try store.load(destination);
            visit.* = .{ .name = world.boundedName(destination), .map = target };
            created = visit;
            break :take visit;
        };
        const next_map = if (next) |visit| @as(*const world.World, visit.map) else root;
        const door_id: ?u32 = if (back) |link|
            (if (link.anchor) |anchor| anchor.resolve(next_map) orelse return error.MissingDoor else link.door)
        else if (at.target_door.len != 0)
            next_map.namedDoor(at.target_door.constSlice()) orelse return error.MissingDoor
        else
            null;
        const local_start = if (next == here and door_id == null)
            area.playtestStart(area.heroStart()) orelse return error.BlockedStart
        else
            null;
        const door = if (next == here) local: {
            if (door_id == at.id) return error.SameDoor;
            break :local if (door_id) |id| try area.arrivalDoor(id) else null;
        } else remote: {
            const source_slot = if (here) |visit| &visit.parked else &t.root_game;
            const next_slot = if (next) |visit| &visit.parked else &t.root_game;
            std.debug.assert(source_slot.* == null);
            const state = try allocator.create(Parked);
            errdefer allocator.destroy(state);
            const next_state = next_slot.*;
            const cuts = area.cuts().*;
            const start = area.heroStart();
            const bridge_falls = area.bridgeFalls();
            const boulder_falls = area.boulderFalls();
            const landing = try lighting.Renderer.loadPlayableMap(renderer, next_map, .{
                .target = if (next_state) |saved| saved.start else null,
                .retained = if (next_state) |saved| &saved.cuts else null,
                .door = door_id,
                .bridge_falls = if (next_state) |saved| saved.bridge_falls.constSlice() else &.{},
                .boulder_falls = if (next_state) |saved| saved.boulder_falls.constSlice() else &.{},
            }, area);
            state.* = .{ .game = g.*, .cuts = cuts, .start = start, .bridge_falls = bridge_falls, .boulder_falls = boulder_falls };
            source_slot.* = state;
            if (next_state) |saved| {
                g.* = saved.game;
                next_slot.* = null;
                allocator.destroy(saved);
            } else g.reset(area);
            g.takeTraveler(&state.game);
            break :remote landing;
        };
        if (door) |site| {
            g.pos = site.landing();
            g.face = site.into.scale(-1);
        } else {
            g.pos = local_start orelse area.heroStart();
            g.face = sim.facingOf(area.heroStartYaw());
        }
        g.compact_body = false;
        g.climb = null;
        g.fall = 0;
        g.velocity = sim.zero;
        const links = if (next) |visit| &visit.returns else &t.root_returns;
        if (at.id != world.unplaced_id) links.remember(door_id, if (door_id) |id| DoorAnchor.capture(next_map, id) else null, .{
            .map = world.boundedName(t.name(root_name)),
            .door = at.id,
            .anchor = DoorAnchor.capture(t.map(root), at.id),
        });
        showReturns(g, links);
        driver.prime(g, phase, area);
        driver.startScript(g, next_map, area);
        if (created) |visit| t.visits.appendAssumeCapacity(visit);
        t.current = next;
    }

    pub fn draw(t: *const Travel, font: rl.Font) void {
        if (t.message_left > 0) {
            const view = hud.View.begin();
            defer rl.endMode2D();
            const opacity = calc.ease(t.message_left, 0, 0.25) * calc.ease(message_seconds - t.message_left, 0, 0.25);
            hud.center(font, "The passage is unavailable", view.w / 2, view.h * 0.72, 26, 1, rl.Color.ray_white.fade(opacity));
        }
        if (t.curtain.progress > 0) {
            rl.drawRectangle(0, 0, rl.getScreenWidth(), rl.getScreenHeight(), rl.Color.black.fade(calc.ease(t.curtain.progress, 0, 1)));
        }
    }
};

test "cave travel swaps at full black and opens over subsequent frames" {
    var curtain = Curtain{ .phase = .closing };
    try std.testing.expect(!curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(@as(f32, 0.5), calc.ease(curtain.progress, 0, 1));
    try std.testing.expect(!curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(@as(f32, 1), curtain.progress);
    try std.testing.expect(curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(@as(f32, 1), curtain.progress);
    try std.testing.expect(!curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(@as(f32, 0.5), calc.ease(curtain.progress, 0, 1));
    try std.testing.expect(!curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(.open, curtain.phase);
}

test "a resumed cave finds its return entrance after the source placement order changes" {
    var root = try world.loadBundled(world.cave_fixture);
    defer root.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world.Store{ .root = tmp.dir };
    try area.loadPlayable(&root, null);
    var g = driver.freshGame(0, area);
    var travel = Travel{};
    defer travel.deinit();
    const entrance = g.caves.constSlice()[1].at;
    try travel.cross(&g, entrance, 0, &root, world.cave_fixture, store, null, area);
    const links = travel.returnLinks();
    travel.deinit();
    const shuffled = root.placements.items;
    const entrance_index = root.indexOf(entrance.id).?;
    std.mem.swap(world.Placement, &shuffled[0], &shuffled[entrance_index]);
    try store.save(&root, world.cave_fixture);
    var cave = try world.loadBundled(world.default_cave);
    defer cave.deinit();
    try area.loadPlayable(&cave, null);
    g = driver.freshGame(0, area);
    travel.restoreReturns(&g, &links, &cave);
    try std.testing.expect(g.caves.constSlice()[0].returnable);
    try travel.cross(&g, g.caves.constSlice()[0].at, 0, &cave, world.default_cave, store, null, area);
    try std.testing.expectEqualStrings(world.cave_fixture, travel.name(world.default_cave));
    try std.testing.expectEqual(entrance.landing(), g.pos);
}

test "returning preserves the source entrance and revisiting preserves the cave" {
    var root = try world.loadBundled(world.cave_fixture);
    defer root.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&root, null);
    var g = driver.freshGame(0, area);
    var travel = Travel{};
    defer travel.deinit();
    const root_name = world.cave_fixture;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world.Store{ .root = tmp.dir };
    g.caves.slice()[1].hp = 0;
    var character = sim.progression.Character{ .souls = 30, .memorized = .firebolt };
    character.tree.unspent = 1;
    try std.testing.expect(character.tree.allocate(.intelligence));
    character.loadout.put(.right, 0, .wand);
    g.restoreCharacter(character);
    g.stamina = 1;
    g.rest = 0.25;
    g.sprint_exhausted = true;
    g.compact_body = true;
    const entrance = g.caves.constSlice()[1].at;
    const entered_from = entrance.landing();

    try travel.cross(&g, entrance, 0, &root, root_name, store, null, area);
    try std.testing.expect(area.underground() and g.caves.constSlice()[0].returnable);
    try std.testing.expect(travel.current.?.parked == null);
    try std.testing.expectEqual(area.heroStart(), g.pos);
    try std.testing.expectEqual(@as(u16, 30), g.souls);
    try std.testing.expectEqualDeep(character, g.character());
    try std.testing.expect(g.stamina == 1 and g.rest == 0.25 and g.sprint_exhausted and !g.compact_body);
    try std.testing.expectEqual(@as(usize, 1), g.caves.len);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?usize, 0), g.cave_request);
    const leave = g.caves.constSlice()[0].at;
    g.cave_request = null;
    g.time = 7;
    g.souls += 5;
    g.loadout.put(.right, 0, .staff);
    g.rest = 0;
    g.sprint_exhausted = false;

    try travel.cross(&g, leave, 0, &root, root_name, store, null, area);
    try std.testing.expect(!area.underground() and g.caves.constSlice()[1].returnable);
    try std.testing.expect(travel.root_game == null);
    try std.testing.expectEqual(entered_from, g.pos);
    try std.testing.expect(g.rest == 0 and !g.sprint_exhausted and !g.compact_body);
    try std.testing.expectEqual(@as(u16, 35), g.souls);
    try std.testing.expectEqual(sim.Weapon.staff, g.weapon());
    try std.testing.expect(g.passives.has(.intelligence) and g.memorized == .firebolt);
    try std.testing.expectEqual(@as(u8, 0), g.caves.constSlice()[1].hp);

    var missing = entrance;
    missing.destination = world.boundedName("test_missing_cave_destination");
    try std.testing.expectError(error.FileNotFound, travel.cross(&g, missing, 0, &root, root_name, store, null, area));
    try std.testing.expectEqual(entered_from, g.pos);
    try std.testing.expect(travel.current == null and !area.underground());

    try travel.cross(&g, entrance, 0, &root, root_name, store, null, area);
    try std.testing.expectEqual(@as(f32, 7), g.time);
    try std.testing.expectEqual(@as(usize, 1), travel.visits.items.len);
    try std.testing.expect(travel.current.?.parked == null);

    const parked_root = travel.root_game.?;
    const route = &travel.current.?.returns.doors[0].?;
    try std.testing.expectEqual(leave.id, route.arrival);
    const back = &route.source;
    const source_anchor = back.anchor;
    const source_door = back.door;
    back.anchor = null;
    back.door = std.math.maxInt(u32);
    try std.testing.expectError(error.MissingDoor, travel.cross(&g, leave, 0, &root, root_name, store, null, area));
    try std.testing.expect(travel.root_game == parked_root and travel.current.?.parked == null and area.underground());
    back.door = source_door;
    back.anchor = source_anchor;
    try travel.cross(&g, leave, 0, &root, root_name, store, null, area);
    try std.testing.expect(travel.root_game == null and g.caves.constSlice()[1].hp == 0);
}

test "the coast entrance reaches the first sword cave and returns without a new intro" {
    const phase = @import("vision.zig").noon;
    var root = try world.loadBundled("start");
    defer root.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&root, null);
    var g = driver.freshGame(phase, area);
    var saved = sim.progression.Character{ .souls = 41, .memorized = .firebolt };
    saved.loadout.put(.left, 1, .staff);
    driver.restoreStartingCharacter(&g, saved);
    driver.startScript(&g, &root, area);
    try std.testing.expectEqual(saved, g.character());
    var travel = Travel{};
    defer travel.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world.Store{ .root = tmp.dir };
    const shore = for (area.caves()) |site| {
        if (std.mem.eql(u8, world.first_cave, site.destination.constSlice())) break site;
    } else return error.MissingCoastEntrance;
    g.life_flasks -= 1;
    g.mana_flasks -= 1;
    g.selected_flask = .mana;

    try travel.cross(&g, shore, phase, &root, "start", store, null, area);
    try std.testing.expectEqualStrings(world.first_cave, travel.name("start"));
    try std.testing.expectEqual(saved, g.character());
    try std.testing.expectEqual(@as(u8, 1), g.life_flasks);
    try std.testing.expectEqual(@as(u8, 0), g.mana_flasks);
    try std.testing.expectEqual(sim.Flask.mana, g.selected_flask);
    const cave = try area.arrivalDoor(travel.map(&root).namedDoor("entrance").?);
    try std.testing.expectEqual(cave.landing(), g.pos);
    try std.testing.expect(g.script.wake == null);

    try travel.cross(&g, cave, phase, &root, "start", store, null, area);
    try std.testing.expectEqualStrings("start", travel.name("start"));
    try std.testing.expectEqual(saved, g.character());
    try std.testing.expectEqual(@as(u8, 1), g.life_flasks);
    try std.testing.expectEqual(@as(u8, 0), g.mana_flasks);
    try std.testing.expectEqual(shore.landing(), g.pos);
    try std.testing.expect(g.script.wake == null);
}

test "target doors support local travel and return without resetting map state" {
    var upper: [world.cave_fixture.len]u8 = undefined;
    var root = try world.loadBundled(world.cave_fixture);
    defer root.deinit();
    root.placements.items[0].door_name = world.boundedName("west");
    root.placements.items[1].door_name = world.boundedName("east");
    root.placements.items[0].target_door = world.boundedName("EAST");
    if (@import("builtin").os.tag == .windows) {
        root.placements.items[0].destination = world.boundedName(std.ascii.upperString(&upper, world.cave_fixture));
    }
    var travel = Travel{};
    defer travel.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&root, null);
    var g = driver.freshGame(0, area);
    const west = g.caves.constSlice()[0].at;
    const east = g.caves.constSlice()[1].at;
    const store = world.Store{ .root = null };
    g.caves.slice()[1].hp = 0;
    g.time = 9;
    try travel.cross(&g, west, 0, &root, world.cave_fixture, store, null, area);
    try std.testing.expectEqual(east.landing(), g.pos);
    try travel.cross(&g, east, 0, &root, world.cave_fixture, store, null, area);
    try std.testing.expectEqual(west.landing(), g.pos);
    try std.testing.expectEqual(@as(f32, 9), g.time);
    try std.testing.expectEqual(@as(usize, 0), travel.visits.items.len);
}

test "same-map cave travel clears a default landing covered by a cave-in" {
    var root = try world.loadBundled(world.cave_fixture);
    defer root.deinit();
    root.placements.items[0].destination = world.boundedName(world.cave_fixture);
    const trigger = sim.v(5, 0, 5);
    const location = world.boundedName("collapse");
    _ = try root.add(.{ .kind = .location, .x = trigger.x, .z = trigger.z, .shape = .{ .w = 2, .d = 2 }, .location_name = location });
    _ = try root.add(.{ .kind = .boulder, .x = root.start.x, .z = root.start.z, .location_name = location });
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&root, null);
    var g = driver.freshGame(0, area);
    var travel = Travel{};
    defer travel.deinit();
    const entrance = g.caves.constSlice()[0].at;
    const start = area.heroStart();
    g.pos = trigger;
    try std.testing.expect(area.advanceBoulders(g.pos, arena.DropBoulder.fall_time).isSet(0));
    try std.testing.expect(!area.fitsAt(start, arena.actor_radius));

    const store = world.Store{ .root = null };
    try travel.cross(&g, entrance, 0, &root, world.cave_fixture, store, null, area);
    try std.testing.expect(area.fitsAt(g.pos, arena.actor_radius));
    try std.testing.expectEqual(@as(usize, 0), travel.visits.items.len);
}

test "nested cave travel preserves the most recent return from each arrival door" {
    const middle_name = world.fixtureName("middle_cave");
    const end_name = world.fixtureName("end_cave");
    var root = try world.loadBundled(world.cave_fixture);
    defer root.deinit();
    var middle = try root.clone();
    defer middle.deinit();
    var end = try root.clone();
    defer end.deinit();
    root.placements.items[0].destination = world.boundedName(middle_name);
    root.placements.items[0].target_door = world.boundedName("middle_in");
    root.placements.items[1].destination = world.boundedName(middle_name);
    root.placements.items[1].target_door = world.boundedName("middle_in");
    middle.placements.items[0].door_name = world.boundedName("middle_in");
    middle.placements.items[1].kind = .cave;
    middle.placements.items[1].destination = world.boundedName(end_name);
    middle.placements.items[1].target_door = world.boundedName("end_in");
    end.placements.items[0].door_name = world.boundedName("end_in");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world.Store{ .root = tmp.dir };
    try store.save(&middle, middle_name);
    try store.save(&end, end_name);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&root, null);
    var g = driver.freshGame(0, area);
    var travel = Travel{};
    defer travel.deinit();
    const first = g.caves.constSlice()[0].at;
    const other = g.caves.constSlice()[1].at;
    g.caves.slice()[1].hp = 0;

    try travel.cross(&g, first, 0, &root, world.cave_fixture, store, null, area);
    const middle_in = g.caves.constSlice()[0].at;
    const middle_out = g.caves.constSlice()[1].at;
    try travel.cross(&g, middle_out, 0, &root, world.cave_fixture, store, null, area);
    try travel.cross(&g, g.caves.constSlice()[0].at, 0, &root, world.cave_fixture, store, null, area);
    try std.testing.expectEqual(middle_out.landing(), g.pos);
    g.pos = middle_in.landing();
    try std.testing.expectEqual(sim.Reach{ .cave = 0 }, g.reachable(area).?);
    try travel.cross(&g, middle_in, 0, &root, world.cave_fixture, store, null, area);
    try std.testing.expectEqual(first.landing(), g.pos);

    try travel.cross(&g, other, 0, &root, world.cave_fixture, store, null, area);
    try travel.cross(&g, middle_in, 0, &root, world.cave_fixture, store, null, area);
    try std.testing.expectEqual(other.landing(), g.pos);
}

test "named cross-map links land at each door and keep the fallen boulders on the visited map" {
    const target_name = world.fixtureName("named_door_travel");
    var root = try world.loadBundled(world.cave_fixture);
    defer root.deinit();
    var target = try root.clone();
    defer target.deinit();
    root.placements.items[0].door_name = world.boundedName("surface");
    root.placements.items[0].destination = world.boundedName(target_name);
    root.placements.items[0].target_door = world.boundedName("interior");
    target.placements.items[0].door_name = world.boundedName("interior");
    target.placements.items[0].destination = world.boundedName(world.cave_fixture);
    target.placements.items[0].target_door = world.boundedName("surface");
    target.climate = .cave;
    _ = try target.add(.{ .kind = .location, .x = 5, .z = 3, .shape = .{ .w = 2, .d = 2 }, .location_name = world.boundedName("collapse") });
    _ = try target.add(.{ .kind = .boulder, .x = 3, .z = 3, .location_name = world.boundedName("collapse") });
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world.Store{ .root = tmp.dir };
    try store.save(&target, target_name);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&root, null);
    var g = driver.freshGame(0, area);
    var travel = Travel{};
    defer travel.deinit();
    const entrance = g.caves.constSlice()[0].at;
    var broken = entrance;
    broken.target_door = world.boundedName("missing");
    try std.testing.expectError(error.MissingDoor, travel.cross(&g, broken, 0, &root, world.cave_fixture, store, null, area));
    try std.testing.expectEqual(area.heroStart(), g.pos);
    try std.testing.expectEqual(@as(usize, 0), travel.visits.items.len);

    g.pos = entrance.landing();
    g.cave_request = 0;
    travel.begin(&g);
    const elapsed = fade_seconds / 2;
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, world.cave_fixture, store, null, area));
    try std.testing.expectEqual(@as(f32, 0.5), travel.curtain.progress);
    try std.testing.expectEqual(entrance.landing(), g.pos);
    try std.testing.expect(!area.underground());
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, world.cave_fixture, store, null, area));
    try std.testing.expectEqual(@as(f32, 1), travel.curtain.progress);
    try std.testing.expect(!area.underground());
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, world.cave_fixture, store, null, area));
    try std.testing.expectEqual(@as(f32, 1), travel.curtain.progress);
    try std.testing.expect(area.underground());
    const interior = g.caves.constSlice()[0].at;
    try std.testing.expectEqual(interior.landing(), g.pos);
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, world.cave_fixture, store, null, area));
    try std.testing.expectEqual(@as(f32, 0.5), travel.curtain.progress);
    try std.testing.expectEqual(interior.landing(), g.pos);
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, world.cave_fixture, store, null, area));
    try std.testing.expect(!travel.busy());
    try std.testing.expectEqual(interior.into.scale(-1), g.face);
    try std.testing.expect(!std.meta.eql(area.heroStart(), g.pos));
    _ = area.advanceBoulders(sim.v(5, 0, 3), arena.DropBoulder.fall_time);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    g.time = 6;

    try travel.cross(&g, interior, 0, &root, world.cave_fixture, store, null, area);
    try std.testing.expectEqual(entrance.landing(), g.pos);
    try std.testing.expectEqual(@as(usize, 0), area.landedBoulderBlocks().len);
    try travel.cross(&g, entrance, 0, &root, world.cave_fixture, store, null, area);
    try std.testing.expectEqual(interior.landing(), g.pos);
    try std.testing.expectEqual(@as(f32, 6), g.time);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
}
