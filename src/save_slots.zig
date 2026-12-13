const std = @import("std");
const world = @import("world.zig");
const sim = @import("game.zig");
const arena = @import("arena.zig");
const travel = @import("cave_travel.zig");
const driver = @import("driver.zig");
const calc = @import("calc.zig");

pub const Slot = enum(usize) {
    one = 0,
    two = 1,
    three = 2,

    pub fn number(slot: Slot) usize {
        return @intFromEnum(slot) + 1;
    }

    fn path(slot: Slot) []const u8 {
        return switch (slot) {
            inline else => |which| comptime std.fmt.comptimePrint("save-{d}.json", .{which.number()}),
        };
    }
};
pub const count = std.enums.values(Slot).len;
pub const Status = union(enum) { empty, ready: world.Name, unreadable };
const version = 1;
const byte_limit = 512 * 1024;
const bridge_capacity = arena.PlacementCap.bridges.limit();

const Chest = struct {
    x: f32,
    z: f32,
    item: world.Item,
    y: ?f32 = null,
    collected: bool,

    fn anchor(c: Chest) arena.Chest.Anchor {
        return .{ .x = c.x, .z = c.z, .item = c.item, .y = c.y };
    }
};

const Boulder = struct {
    x: f32,
    z: f32,
    seed: u64,
    group: world.Name,
    age: f32,
};

const Vine = struct { x: f32, z: f32, kind: world.Kind, seed: u64 };
const Bridge = struct {
    x: f32,
    z: f32,
    yaw: f32,
    w: f32,
    d: f32,
    kind: world.Kind,
    seed: u64,
    fell_from_far: bool,
    progress: f32,

    fn matches(saved: Bridge, p: *const world.Placement) bool {
        return saved.x == p.x and saved.z == p.z and saved.yaw == p.yaw and
            saved.w == p.shape.w and saved.d == p.shape.d and saved.kind == p.kind and
            saved.seed == p.seed and saved.fell_from_far == p.fell_from_far;
    }
};

pub const Checkpoint = struct {
    version: u16 = version,
    map: world.Name,
    spawn: sim.Respawn,
    phase: f32,
    character: sim.progression.Character,
    arrows: u8,
    lantern: bool,
    links: travel.Returns = .{},
    chests: [sim.chest_capacity]?Chest = @splat(null),
    pickups: [arena.max_items]?[2]f32 = @splat(null),
    cleared_vines: [sim.cave_capacity]u32 = @splat(world.unplaced_id),
    vine_sites: [sim.cave_capacity]?Vine = @splat(null),
    boulders: [arena.max_props]?Boulder = @splat(null),
    bridges: [bridge_capacity]?Bridge = @splat(null),
    script: @import("script.zig").Runtime.Checkpoint = .{},

    pub fn capture(g: *const sim.Game, map: *const world.World, name: []const u8, phase: f32, routes: *const travel.Travel, area: *const arena.Arena) !Checkpoint {
        if (!world.validDestination(name)) return error.UnnamedCheckpointMap;
        var state = Checkpoint{
            .map = world.boundedName(name),
            .spawn = g.respawn orelse return error.NoCheckpoint,
            .phase = phase,
            .character = g.character(),
            .arrows = g.arrows,
            .lantern = g.lantern,
            .links = routes.returnLinks(),
            .script = .capture(&g.script, &map.script, g.chests.constSlice()),
        };
        for (g.chests.constSlice(), 0..) |*c, i| {
            if (c.opened == null) continue;
            state.chests[i] = .{ .x = c.at.x, .z = c.at.z, .item = c.at.item, .y = c.at.y, .collected = c.collected != null };
        }
        var n: usize = 0;
        for (g.items.constSlice()) |*item| {
            if (item.dropped or item.collected == null) continue;
            state.pickups[n] = .{ item.pos.x, item.pos.z };
            n += 1;
        }
        for (g.caves.constSlice(), 0..) |*c, i| {
            if (c.hp != 0 or !c.at.hasVines()) continue;
            const source = map.at(c.at.id) orelse continue;
            state.vine_sites[i] = .{ .x = source.x, .z = source.z, .kind = source.kind, .seed = source.seed };
        }
        for (area.dropBoulders(), 0..) |*boulder, i| {
            const age = boulder.age orelse continue;
            const source = map.at(boulder.id) orelse continue;
            state.boulders[i] = .{ .x = source.x, .z = source.z, .seed = source.seed, .group = source.location_name, .age = age };
        }
        for (area.bridges(), 0..) |*span, i| {
            const progress = span.fall orelse continue;
            const placement = map.at(span.id) orelse continue;
            state.bridges[i] = .{
                .x = placement.x,
                .z = placement.z,
                .yaw = placement.yaw,
                .w = placement.shape.w,
                .d = placement.shape.d,
                .kind = placement.kind,
                .seed = placement.seed,
                .fell_from_far = placement.fell_from_far,
                .progress = progress,
            };
        }
        return state;
    }

    pub fn bridgeFalls(state: *const Checkpoint, map: *const world.World) !arena.BridgeFalls {
        var falls: arena.BridgeFalls = .{};
        var matched = std.StaticBitSet(bridge_capacity).initEmpty();
        for (map.placements.items) |*placement| {
            if (placement.kind.group() != .bridge) continue;
            const progress: ?f32 = for (&state.bridges, 0..) |entry, i| {
                const saved = entry orelse continue;
                if (matched.isSet(i) or !saved.matches(placement)) continue;
                matched.set(i);
                break saved.progress;
            } else null;
            try falls.append(progress);
        }
        return falls;
    }

    pub fn boulderFalls(state: *const Checkpoint, map: *const world.World) !arena.BoulderFalls {
        var falls: arena.BoulderFalls = .{};
        for (map.placements.items) |*placement| {
            if (!placement.isDropBoulder()) continue;
            for (&state.boulders) |entry| {
                const saved = entry orelse continue;
                if (saved.x != placement.x or saved.z != placement.z or saved.seed != placement.seed or
                    !std.ascii.eqlIgnoreCase(saved.group.constSlice(), placement.location_name.constSlice())) continue;
                try falls.append(.{ .id = placement.id, .age = saved.age });
                break;
            }
        }
        return falls;
    }

    pub fn restore(state: *const Checkpoint, g: *sim.Game, map: *const world.World, routes: *travel.Travel, area: *arena.Arena) void {
        g.enterLoadedMap(area);
        g.restoreCharacter(state.character);
        g.face = state.spawn.face;
        g.respawn = .{ .pos = g.pos, .face = g.face };
        g.arrows = state.arrows;
        g.lantern = state.lantern;
        const past = g.time - sim.notice_time;
        var matched_chests = std.StaticBitSet(sim.chest_capacity).initEmpty();
        for (g.chests.slice()) |*c| {
            for (&state.chests, 0..) |entry, i| {
                const saved = entry orelse continue;
                if (matched_chests.isSet(i) or !saved.anchor().matches(c.at)) continue;
                c.opened = past;
                if (saved.collected) c.collected = past;
                matched_chests.set(i);
                break;
            }
        }
        var matched = std.StaticBitSet(arena.max_items).initEmpty();
        for (g.items.slice()) |*item| {
            for (&state.pickups, 0..) |entry, i| {
                const saved = entry orelse continue;
                if (matched.isSet(i) or saved[0] != item.pos.x or saved[1] != item.pos.z) continue;
                item.collected = past;
                matched.set(i);
                break;
            }
        }
        for (g.caves.slice()) |*c| {
            if (!c.at.hasVines() or c.at.id == world.unplaced_id) continue;
            if (std.mem.indexOfScalar(u32, &state.cleared_vines, c.at.id) != null) c.hp = 0;
            const placement = map.at(c.at.id) orelse continue;
            for (&state.vine_sites) |entry| {
                const saved = entry orelse continue;
                if (saved.x != placement.x or saved.z != placement.z or saved.kind != placement.kind or saved.seed != placement.seed) continue;
                c.hp = 0;
                break;
            }
        }
        state.script.restore(&g.script, &map.script, g.chests.constSlice());
        routes.restoreReturns(g, &state.links, map);
        driver.prime(g, state.phase, area);
    }
};

fn read(dir: std.fs.Dir, slot: Slot) !Checkpoint {
    const bytes = try dir.readFileAlloc(std.heap.page_allocator, slot.path(), byte_limit);
    defer std.heap.page_allocator.free(bytes);
    const parsed = try std.json.parseFromSlice(Checkpoint, std.heap.page_allocator, bytes, .{});
    defer parsed.deinit();
    const state = &parsed.value;
    if (state.version != version) return error.UnsupportedSaveVersion;
    if (!state.character.tree.valid()) return error.InvalidPassiveTree;
    if (state.map.len > state.map.capacity() or !world.validDestination(state.map.constSlice())) return error.InvalidCheckpointMap;
    if (!state.links.valid()) return error.InvalidCheckpointLinks;
    if (!std.math.isFinite(state.phase) or state.phase < 0 or state.phase >= 1) return error.InvalidCheckpointTime;
    const pos = state.spawn.pos;
    const face = state.spawn.face;
    if (!world.largest_floor.contains(pos.x, pos.z) or !std.math.isFinite(pos.y) or
        face.y != 0 or !std.math.approxEqAbs(f32, calc.lengthXZ(face), 1, 0.001)) return error.InvalidCheckpointPosition;
    for (&state.boulders) |entry| if (entry) |boulder| {
        if (!std.math.isFinite(boulder.age) or boulder.age < 0 or boulder.group.len > boulder.group.capacity()) return error.InvalidCheckpointBoulder;
    };
    for (&state.bridges) |entry| if (entry) |bridge| {
        if (!std.math.isFinite(bridge.progress) or bridge.progress < 0 or bridge.progress > 1) return error.InvalidCheckpointBridge;
    };
    return state.*;
}

pub fn load(slot: Slot) !Checkpoint {
    var dir = try world.storeDir(null, "", false);
    defer dir.close();
    return read(dir, slot);
}

fn write(dir: std.fs.Dir, slot: Slot, state: *const Checkpoint) !void {
    try world.writeJsonAtomic(dir, slot.path(), state, byte_limit);
}

pub fn save(slot: Slot, state: *const Checkpoint) !void {
    var dir = try world.storeDir(null, "", true);
    defer dir.close();
    try write(dir, slot, state);
}

pub fn scan() [count]Status {
    var result: [count]Status = undefined;
    for (std.enums.values(Slot)) |slot| {
        const status = &result[@intFromEnum(slot)];
        const state = load(slot) catch |err| {
            status.* = if (err == error.FileNotFound) .empty else .unreadable;
            continue;
        };
        status.* = .{ .ready = state.map };
    }
    return result;
}

test "crystal checkpoints round trip independently and restore collected chests and pickups" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .chest, .x = 3, .z = 3, .item = .sword });
    _ = try map.add(.{ .kind = .cracked_soul, .x = -3, .z = 3 });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    g.respawn = .{ .pos = sim.v(-2, 0, -3), .face = sim.facingOf(90) };
    g.chests.slice()[0].opened = g.time;
    g.collectChestItem(0);
    g.pos = g.items.constSlice()[0].pos;
    g.update(.{ .interact = true }, area);
    for (0..sim.ticksOf(@import("vision.zig").TerrainFade.seconds) + 1) |_| g.update(.{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.items.constSlice()[0].opacity(g.time));
    g.souls = 29;
    g.arrows = 4;
    g.lantern = false;
    var routes = travel.Travel{};
    defer routes.deinit();
    var state = try Checkpoint.capture(&g, &map, world.fixture_map, 0.4, &routes, area);
    try write(tmp.dir, .one, &state);
    state.character.souls = 77;
    try write(tmp.dir, .three, &state);
    try std.testing.expectError(error.FileNotFound, read(tmp.dir, .two));
    try std.testing.expectEqual(@as(u16, 77), (try read(tmp.dir, .three)).character.souls);
    const saved = try read(tmp.dir, .one);
    try area.loadPlayable(&map, saved.spawn.pos);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(saved.spawn.pos, g.pos);
    try std.testing.expectEqual(saved.spawn.face, g.face);
    try std.testing.expectEqual(@as(u16, 29), g.souls);
    try std.testing.expectEqual(@as(u8, 4), g.arrows);
    try std.testing.expect(g.items.constSlice()[0].collected != null);
    g.pos = g.items.constSlice()[0].pos;
    try std.testing.expect(g.reachable(area) == null);
    try std.testing.expect(!g.lantern and g.chests.constSlice()[0].collected != null and g.script.started);
    state.spawn.face = sim.zero;
    try write(tmp.dir, .two, &state);
    try std.testing.expectError(error.InvalidCheckpointPosition, read(tmp.dir, .two));
}

test "a checkpoint restores landed boulder collision before seating the hero" {
    const lighting = @import("lighting.zig");
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    const collapse = world.boundedName("collapse");
    const location = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = collapse });
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0, .location_name = collapse });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    g.respawn = .{ .pos = g.pos, .face = g.face };
    try std.testing.expect(area.startBoulders(location));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, world.fixture_map, 0.4, &routes, area);
    area.resetBoulders();

    const falls = try state.boulderFalls(&map);
    _ = try lighting.Renderer.loadPlayableMap(null, &map, .{ .target = state.spawn.pos, .boulder_falls = falls.constSlice() }, area);
    state.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expect(!std.meta.eql(state.spawn.pos, g.pos));
    try std.testing.expect(area.fitsAt(g.pos, arena.actor_radius));
}

test "a checkpoint restores the fallen bridge before seating the hero on its deck" {
    const lighting = @import("lighting.zig");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    var reversed = for (map.placements.items) |placement| {
        if (placement.kind == .trunk_bridge) break placement;
    } else unreachable;
    reversed.fell_from_far = !reversed.fell_from_far;
    _ = try map.add(reversed);
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    const bridge_index = area.bridges().len - 1;
    area.fellBridge(bridge_index);
    _ = area.advanceBridges(arena.bridge.fall_time);
    const seat = area.bridges()[bridge_index].deck(0, 0.5);
    g.respawn = .{ .pos = seat, .face = g.face };
    try std.testing.expect(area.rise(seat.x, seat.z) < seat.y);
    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, world.bridge_fixture, 0.4, &routes, area);
    try write(tmp.dir, .one, &state);
    const saved = try read(tmp.dir, .one);
    const falls = try saved.bridgeFalls(&map);
    _ = try lighting.Renderer.loadPlayableMap(null, &map, .{ .target = saved.spawn.pos, .bridge_falls = falls.constSlice() }, area);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expect(!area.bridges()[0].landed());
    try std.testing.expect(area.bridges()[bridge_index].landed());
    try std.testing.expectEqual(seat, g.pos);
}

test "a full group of triggered boulders fits in a save slot" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var state = Checkpoint{
        .map = world.boundedName("capacity"),
        .spawn = .{ .pos = sim.zero, .face = sim.facingOf(0) },
        .phase = 0.4,
        .character = .{},
        .arrows = 0,
        .lantern = false,
    };
    for (&state.boulders, 0..) |*entry, i| {
        entry.* = .{ .x = @floatFromInt(i % 16), .z = @floatFromInt(i / 16), .seed = i, .group = world.boundedName("a"), .age = 1 };
    }
    try write(tmp.dir, .one, &state);
    const saved = try read(tmp.dir, .one);
    try std.testing.expectEqualDeep(state.boulders, saved.boulders);
}
