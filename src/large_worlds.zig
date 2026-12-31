const std = @import("std");
const builtin = @import("builtin");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const driver = @import("driver.zig");
const grove_chunks = @import("grove_chunks.zig");
const map_bundle = @import("map_bundle.zig");
const sim_time = @import("sim_time.zig");
const terrain = @import("terrain.zig");
const terrain_grid = @import("terrain_grid.zig");
const tick_watch = @import("tick_watch.zig");
const vision = @import("vision.zig");
const workers = @import("workers.zig");
const World = @import("world.zig").World;

pub const Surroundings = enum { empty, filled };

const larger_floors = [_]f32{ 512, 1024 };

pub fn floorLabel(buf: []u8, source: *const World, side: f32) ![]const u8 {
    if (side == source.floor_w and side != source.floor_d) return std.fmt.bufPrint(buf, "{d}x{d}", .{ side, source.floor_d });
    return std.fmt.bufPrint(buf, "{d}", .{side});
}

pub fn probeSizes(source: *const World) std.BoundedArray(f32, larger_floors.len + 1) {
    var sizes = std.BoundedArray(f32, larger_floors.len + 1){};
    sizes.appendAssumeCapacity(source.floor_w);
    for (larger_floors) |side| {
        if (side > @max(source.floor_w, source.floor_d) and side <= terrain_grid.max_floor) sizes.appendAssumeCapacity(side);
    }
    return sizes;
}

pub fn surround(source: *const World, side: f32, surroundings: Surroundings) !World {
    var map = try source.clone();
    errdefer map.deinit();
    map.floor_w = side;
    map.floor_d = side;
    if (surroundings == .empty) return map;
    const reach_x: i32 = @intFromFloat(@ceil((side - source.floor_w) / 2 / source.floor_w));
    const reach_z: i32 = @intFromFloat(@ceil((side - source.floor_d) / 2 / source.floor_d));
    var tz = -reach_z;
    while (tz <= reach_z) : (tz += 1) {
        var tx = -reach_x;
        while (tx <= reach_x) : (tx += 1) {
            if (tx == 0 and tz == 0) continue;
            const x = @as(f32, @floatFromInt(tx)) * source.floor_w;
            const z = @as(f32, @floatFromInt(tz)) * source.floor_d;
            repeatGround(&map, source, x, z);
            try repeatPlacements(&map, source, x, z);
        }
    }
    return map;
}

fn repeatGround(map: *World, source: *const World, x: f32, z: f32) void {
    var cells = terrain.Window.floor(source.halfX(), source.halfZ()).cells();
    while (cells.next()) |c| {
        const i, const j = terrain.coords(c);
        const to_x = terrain_grid.lattice.center(i) + x;
        const to_z = terrain_grid.lattice.center(j) + z;
        if (!map.floor().contains(to_x, to_z)) continue;
        const to = terrain.cellAt(to_x, to_z).?;
        inline for (comptime std.enums.values(terrain.Grid.Layer)) |layer| {
            @field(map.terrain, @tagName(layer)).put(to, @field(source.terrain, @tagName(layer)).at(c));
        }
    }
}

fn repeatPlacements(map: *World, source: *const World, x: f32, z: f32) !void {
    for (source.placements.items) |p| {
        if (p.kind == .location or p.destination.len != 0 or p.boss != 0 or p.raised) continue;
        if (!map.floor().contains(p.x + x, p.z + z)) continue;
        var copy = try p.detached();
        copy.x = p.x + x;
        copy.z = p.z + z;
        _ = try map.add(copy);
    }
}

const Timer = struct {
    timer: std.time.Timer,

    fn start() !Timer {
        return .{ .timer = try .start() };
    }

    fn lap(t: *Timer) f64 {
        return @as(f64, @floatFromInt(t.timer.lap())) / std.time.ns_per_ms;
    }
};

pub fn probe() !void {
    return probeWith(&.{});
}

pub fn probeWith(rows: []const []const u8) !void {
    const name = map_bundle.startingName() orelse map_bundle.fixture_map;
    var source = try map_bundle.loadBundled(name);
    defer source.deinit();
    // Their stacks would otherwise count toward the first map.
    _ = workers.shared();
    _ = workers.background();
    const sizes = probeSizes(&source);
    for (sizes.constSlice()) |side| for (std.enums.values(Surroundings)) |surroundings| {
        if (side == source.floor_w and surroundings == .filled) continue;
        var text: [32]u8 = undefined;
        var buf: [24]u8 = undefined;
        const label = try std.fmt.bufPrint(&text, "{s} {s}", .{ try floorLabel(&buf, &source, side), @tagName(surroundings) });
        for (rows) |row| {
            if (std.mem.eql(u8, row, label)) break;
        } else if (rows.len != 0) continue;
        var map = if (side == source.floor_w) try source.clone() else try surround(&source, side, surroundings);
        defer map.deinit();
        try measure(&map, label);
    };
    for (sizes.constSlice()) |side| try @import("editor_probe.zig").probe(&source, side);
}

fn measure(map: *const World, label: []const u8) !void {
    const unloaded = committed();
    var timer = try Timer.start();
    const area = try arena.Arena.loaded(map);
    defer area.destroy();
    const load = timer.lap();
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    const simulation = committed() - unloaded;
    const scenery = try grove_chunks.measure(map, area.heroStart(), area.groundMap());
    std.debug.print("{s}: {d} placed, {d} foes, simulation {d:.1} MB, load {d:.1} ms\n", .{ label, map.placements.items.len, area.spawns().len, simulation, load });
    std.debug.print("    scenery {d} of {d} chunks, {d:.1} MB, arrival {d:.1} ms, build {d:.2} ms median {d:.2} ms worst, ground copy {d:.2} ms worst, snapshot {d} KB, {d} late in a sprint\n", .{ scenery.held, scenery.chunks, scenery.megabytes, scenery.arrival_ms, scenery.median_ms, scenery.worst_ms, scenery.copy_ms, scenery.snapshot_kb, scenery.late });
    // Spawned foes all start by waiting. Let their strolls spread out.
    _ = ticksFor(&g, area, sim_time.ticksOf(20));
    ticks(&g, area).print("quiet");
    const foe = nearestSpawn(area, area.heroStart()) orelse area.heroStart();
    if (area.nearestGround(foe.add(.init(3, 0, 0)))) |spot| g.pos = spot;
    ticks(&g, area).print("fight");
    const broken = breakProps(area);
    ticksFor(&g, area, 1).print("after a break");
    const opened = openGates(area);
    const landed = landBoulders(area);
    _ = timer.lap();
    const saved = try vision.Exploration.capture(&g.vision, std.heap.page_allocator);
    const saving = timer.lap();
    saved.deinit(std.heap.page_allocator);
    std.debug.print("    broken prop {d:.4} ms, gate tick {d:.4} ms, landed boulder {d:.4} ms, exploration save {d:.3} ms\n", .{ broken, opened, landed, saving });
}

// Megabytes the process holds. Windows only.
fn committed() f64 {
    if (builtin.os.tag != .windows) return 0;
    const counters = std.os.windows.GetProcessMemoryInfo(std.os.windows.self_process_handle) catch return 0;
    return @as(f64, @floatFromInt(counters.PagefileUsage)) / (1024 * 1024);
}

const changes = 15;

fn breakProps(area: *arena.Arena) f64 {
    var times = std.BoundedArray(f64, changes){};
    for (area.loaded_layout.fragile.slice()) |*prop| {
        if (!prop.solid or prop.broken) continue;
        prop.broken = true;
        var timer = Timer.start() catch unreachable;
        area.updateBreakableCollision();
        times.append(timer.lap()) catch break;
    }
    return median(times.slice());
}

fn landBoulders(area: *arena.Arena) f64 {
    var times = std.BoundedArray(f64, changes){};
    for (area.loaded_layout.drop_boulders.slice()) |*boulder| {
        if (!boulder.solid) continue;
        boulder.drops = true;
        boulder.age = null;
        area.updateBreakableCollision();
        boulder.age = boulder.duration();
        var timer = Timer.start() catch unreachable;
        area.updateBreakableCollision();
        times.append(timer.lap()) catch break;
    }
    return median(times.slice());
}

fn openGates(area: *arena.Arena) f64 {
    for (area.gates(), 0..) |*gate, i| {
        if (!gate.iron or gate.lift != null) continue;
        area.openGate(i);
        var slowest: f64 = 0;
        while (gate.lift.? < 1) {
            var timer = Timer.start() catch unreachable;
            area.advanceGates(sim_time.tick);
            slowest = @max(slowest, timer.lap());
        }
        return slowest;
    }
    return 0;
}

fn nearestSpawn(area: *arena.Arena, to: @import("raylib").Vector3) ?@import("raylib").Vector3 {
    var nearest: ?@import("raylib").Vector3 = null;
    for (area.spawns()) |spawn| {
        if (nearest == null or calc.distSquaredXZ(spawn.pos, to) < calc.distSquaredXZ(nearest.?, to)) nearest = spawn.pos;
    }
    return nearest;
}

const Ticks = struct {
    median: f64,
    worst: f64,
    stages: std.EnumArray(tick_watch.Stage, f64),

    fn print(t: Ticks, label: []const u8) void {
        std.debug.print("    {s:<14} median {d:.3} ms, worst {d:.3} ms;", .{ label, t.median, t.worst });
        for (std.enums.values(tick_watch.Stage)) |stage| std.debug.print(" {s} {d:.3}", .{ @tagName(stage), t.stages.get(stage) });
        std.debug.print("\n", .{});
    }
};

fn ticks(g: *@import("game.zig").Game, area: *arena.Arena) Ticks {
    return ticksFor(g, area, 600);
}

fn ticksFor(g: *@import("game.zig").Game, area: *arena.Arena, comptime count: usize) Ticks {
    var watch = tick_watch.Watch{ .timer = std.time.Timer.start() catch unreachable };
    tick_watch.watch = &watch;
    defer tick_watch.watch = null;
    var times: [count]f64 = undefined;
    var stages: std.EnumArray(tick_watch.Stage, [count]f64) = .initUndefined();
    for (&times, 0..) |*time, i| {
        var timer = Timer.start() catch unreachable;
        g.traveler.hp = std.math.maxInt(u16);
        tick_watch.begin();
        g.update(.{}, area);
        g.vision.reveal(g.pos, area);
        tick_watch.lap(.reveal);
        time.* = timer.lap();
        for (std.enums.values(tick_watch.Stage)) |stage| stages.getPtr(stage)[i] = @as(f64, @floatFromInt(watch.spent.get(stage))) / std.time.ns_per_ms;
    }
    var medians: std.EnumArray(tick_watch.Stage, f64) = .initUndefined();
    for (std.enums.values(tick_watch.Stage)) |stage| medians.set(stage, median(stages.getPtr(stage)));
    const middle = median(&times);
    return .{ .median = middle, .worst = times[count - 1], .stages = medians };
}

fn median(times: []f64) f64 {
    std.mem.sort(f64, times, {}, std.sort.asc(f64));
    return if (times.len == 0) 0 else times[times.len / 2];
}

test "a wider floor keeps the middle's ground and placements, and filled surroundings repeat them" {
    var source = World{ .floor_w = 32, .floor_d = 32 };
    defer source.deinit();
    terrain.paint(&source, 3, 6, -2, 2, 2);
    const oak = try source.add(.{ .kind = .tree, .x = -9, .z = 4, .seed = 5 });
    for (std.enums.values(Surroundings)) |surroundings| {
        var wide = try surround(&source, 96, surroundings);
        defer wide.deinit();
        try std.testing.expect(wide.at(oak).?.same(source.at(oak).?));
        for ([_]f32{ -32, 0, 32 }) |x| {
            const repeats = x == 0 or surroundings == .filled;
            const level = wide.terrain.levels.at(terrain.cellAt(4 + x, 0).?);
            try std.testing.expectEqual(@as(@TypeOf(level), if (repeats) 2 else 0), level);
        }
        try std.testing.expectEqual(@as(usize, if (surroundings == .filled) 9 else 1), wide.placements.items.len);
    }
}

test "filled surroundings reach both edges of a rectangular source" {
    var source = World{ .floor_w = 64, .floor_d = 32 };
    var buf: [24]u8 = undefined;
    try std.testing.expectEqualStrings("64x32", try floorLabel(&buf, &source, 64));
    try std.testing.expectEqualStrings("192", try floorLabel(&buf, &source, 192));
    defer source.deinit();
    terrain.paint(&source, -2, 2, 3, 6, 2);
    _ = try source.add(.{ .kind = .tree, .x = 0, .z = 4, .seed = 5 });
    var wide = try surround(&source, 192, .filled);
    defer wide.deinit();
    try std.testing.expectEqual(@as(usize, 18), wide.placements.items.len);
    for ([_]f32{ -92, 68 }) |z| try std.testing.expectEqual(2, wide.terrain.levels.at(terrain.cellAt(0, z).?));
}

test "a crowd past the usual slots is held, copied and left behind for a smaller map" {
    const foe_kind = @import("foe_kind.zig");
    var map = World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const crowd = foe_kind.slots / 2 + 24;
    for (0..crowd) |i| {
        _ = try map.add(.{ .kind = if (i % 2 == 0) .pib else .spine_spitter, .x = @as(f32, @floatFromInt(i % 20)) * 4 - 38, .z = @as(f32, @floatFromInt(i / 20)) * 4 - 38 });
    }
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    try std.testing.expect(g.foes.len > foe_kind.slots and g.foes.len == g.foe_trails.len);
    for (g.foes[0..crowd], area.spawns()) |*foe, spawn| try std.testing.expect(foe.hp > 0 and foe.kind == spawn.kind);
    for (0..30) |_| g.update(.{}, area);
    var copy = try g.clone();
    defer copy.deinit();
    const last = &copy.foes[crowd - 1];
    try std.testing.expectEqual(g.foes[crowd - 1].pos, last.pos);
    last.hp = 0;
    try std.testing.expect(g.foes[crowd - 1].hp > 0);

    const small = try arena.testArena();
    defer small.destroy();
    g.reset(small);
    try std.testing.expectEqual(foe_kind.slots, g.foes.len);
    for (g.foes[small.spawns().len..]) |*foe| try std.testing.expectEqual(0, foe.hp);
}
