const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const terrain_grid = @import("terrain_grid.zig");
const world = @import("world.zig");
const masonry = @import("masonry.zig");
const terrain_paths = @import("terrain_paths.zig");
const terrain = @import("terrain.zig");

const WaterKind = terrain.WaterKind;
const Window = terrain.Window;
const cellAt = terrain.cellAt;
const actor_radius = terrain.actor_radius;
const Ground = terrain.Ground;
const Paths = terrain.Paths;
const paint = terrain.paint;
const Rect = terrain.Rect;
const side = terrain.side;
const Cell = terrain.Cell;
const grid_steps = terrain.grid_steps;
const Spread = terrain.Spread;
const dry = terrain.dry;
const index = terrain.index;
const facingUp = terrain.facingUp;
const max_level = terrain.max_level;
const pushOut = terrain.pushOut;
const cellEdge = terrain.cellEdge;
const coord = terrain.coord;
const climb = terrain.climb;
const step = terrain.step;
const waterlineX = terrain.waterlineX;
const March = terrain.March;
const center = terrain.center;
const water_drop = terrain.water_drop;
const floorCell = terrain.floorCell;
const level_count = terrain.level_count;
const cell = terrain.cell;
const half = terrain.half;
const Point = terrain.Point;
const stride_reach = terrain.stride_reach;
const waterRise = terrain.waterRise;
const turnOf = terrain.turnOf;
const levelOfIndex = terrain.levelOfIndex;
const floorCoord = terrain.floorCoord;
const levelRise = terrain.levelRise;

test "water storage keeps each pond level and shallow kind distinct" {
    try std.testing.expect(WaterKind.decode(dry) == .dry);
    try std.testing.expectEqual(@as(i8, 0), WaterKind.clear.store(0));
    try std.testing.expectEqual(level_count, WaterKind.murkwater.store(0));
    try std.testing.expectEqual(2 * level_count, WaterKind.lava.store(0));
    for (std.enums.values(WaterKind)) |kind| {
        const shallow = WaterKind.decode(kind.storeShallow());
        try std.testing.expect(shallow == .shallow and shallow.shallow == kind);
        for (0..level_count) |i| {
            const level = levelOfIndex(i);
            const stored = WaterKind.decode(kind.store(level));
            try std.testing.expect(stored == .pond and stored.pond.kind == kind and stored.pond.level == level);
        }
    }
}

test "clipped terrain windows on either axis can be empty" {
    const one = Window{ .i0 = 4, .i1 = 4, .j0 = 4, .j1 = 4 };
    var touches = one.clip(one).cells();
    try std.testing.expectEqual(@as(?usize, index(4, 4)), touches.next());
    try std.testing.expect(touches.next() == null);
    for ([_]Window{ .{ .i0 = 3, .i1 = 3, .j0 = 4, .j1 = 4 }, .{ .i0 = 4, .i1 = 4, .j0 = 3, .j1 = 3 } }) |other| {
        var cells = one.clip(other).cells();
        try std.testing.expect(cells.next() == null);
    }
}

test "cliff placement before a terrain rebuild accounts for the shallow bed" {
    var map = world.World{};
    defer map.deinit();
    const east = cellAt(0.75, 0.25).?;
    const north = cellAt(0.25, 0.75).?;
    map.terrain.levels.put(east, 1);
    map.terrain.levels.put(north, 1);
    map.terrain.water.put(east, WaterKind.clear.storeShallow());
    const ground = try Ground.create();
    defer ground.destroy();
    ground.buildEditorSurface(&map);
    const rebuilt = facingUp(&map, ground, 0.25, 0.25);
    try std.testing.expectEqual(masonry.Turn.yawFacing(0, 1), rebuilt.?);
    try std.testing.expectEqual(rebuilt, facingUp(&map, null, 0.25, 0.25));
}

const test_radius = actor_radius;

fn testGround(w: *const world.World) *Ground {
    const g = Ground.create() catch @panic("OOM");
    g.build(w);
    return g;
}

test "zero route budget leaves an undiscovered query off the live frontier" {
    const map = world.World{};
    const ground = testGround(&map);
    defer ground.destroy();
    const paths = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(paths);
    paths.* = .{};
    defer paths.deinit();
    const goal = cellAt(0.25, 0.25).?;
    const away = cellAt(1.25, 0.25).?;
    try paths.start(ground, goal, false);
    const first = paths.frontier.peek().?;
    var spare: usize = 0;
    try std.testing.expect(!try paths.reach(away, &spare));
    try std.testing.expectEqual(@as(?usize, null), paths.toward);
    try std.testing.expectEqual(first, paths.frontier.peek().?);
    try std.testing.expect(try paths.reach(goal, &spare));
    try std.testing.expect(paths.settled(goal));
    try std.testing.expect(try paths.reach(goal, &spare));

    paths.frontier.items[0].d += 1;
    try std.testing.expect(try paths.reach(away, &spare));
    try std.testing.expectEqual(@as(usize, 0), paths.frontier.count());
    try std.testing.expect(try paths.reach(cellAt(-1.25, 0.25).?, &spare));
}

test "editor surface skips sight bounds and keeps ramp, cliff and water data" {
    var map = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer map.deinit();
    const outside = cellAt(95.25, 95.25).?;
    map.terrain.levels.put(outside, max_level);
    map.terrain.water.put(outside, 0);
    const full = try Ground.create();
    defer full.destroy();
    full.buildSurface(&map);
    const preview = try Ground.create();
    defer preview.destroy();
    preview.buildEditorSurface(&map);
    try std.testing.expectEqual(full.flat, preview.flat);
    try std.testing.expectEqual(full.lowest, preview.lowest);
    try std.testing.expectEqual(full.highest, preview.highest);
    try std.testing.expect(full.stranded_water and preview.stranded_water);
    try std.testing.expectEqual(full.water_window, preview.water_window);
    try std.testing.expectEqualDeep(full.ladders.constSlice(), preview.ladders.constSlice());
    try std.testing.expect(full.corners.eql(&preview.corners));
    const full_rows: [side]Ground.ShapeRow = @splat(.{ .first = 0, .end = side });
    full.buildCorners(map.placements.items, &full_rows);
    try std.testing.expect(full.corners.eql(&preview.corners));
    try std.testing.expect(preview.staysBelowUntil(.{ 0, 0 }, 1, 0, 0, preview.highest) == null);
}

test "each tile's rise bound is the highest cell in it and the ring around it, or the floor past the edge" {
    var prng = std.Random.DefaultPrng.init(3);
    const random = prng.random();
    for ([_]f32{ 60.25, terrain_grid.max_floor }) |extent| {
        var w = world.World{ .floor_w = extent, .floor_d = extent };
        defer w.deinit();
        var painted = w.cells();
        while (painted.next()) |c| {
            w.terrain.levels.put(c, if (random.uintLessThan(u8, 9) == 0) random.intRangeAtMost(i8, -3, 3) else 0);
        }
        _ = try w.add(.{ .kind = .ramp, .x = 4, .z = 0, .shape = .{ .w = 1.5, .d = 1 } });
        const g = testGround(&w);
        defer g.destroy();
        const on_floor = g.floorWindow();
        const tiles = on_floor.grow(2 * terrain.rise_tile);
        for (tiles.j0 / terrain.rise_tile..tiles.j1 / terrain.rise_tile + 1) |tj| for (tiles.i0 / terrain.rise_tile..tiles.i1 / terrain.rise_tile + 1) |ti| {
            const around = Ground.riseWindow(ti, tj);
            const past_edge = around.i0 < on_floor.i0 or around.i1 > on_floor.i1 or around.j0 < on_floor.j0 or around.j1 > on_floor.j1;
            const stored = g.extent();
            if (stored.slot(index(ti * terrain.rise_tile, tj * terrain.rise_tile)) == null) {
                try std.testing.expectEqual(0, g.rise_bounds.at(ti, tj));
                continue;
            }
            var bound: f32 = if (past_edge) 0 else -std.math.inf(f32);
            for (around.j0..around.j1 + 1) |j| for (around.i0..around.i1 + 1) |i| {
                const c = index(i, j);
                bound = @max(bound, g.cells.at(c).upperBound());
            };
            try std.testing.expectEqual(bound, g.rise_bounds.at(ti, tj));
        };
    }
}

test "paint left past a shrunk floor leaves the floor flat" {
    var w = world.World{ .floor_w = 20, .floor_d = 20 };
    defer w.deinit();
    paint(&w, 14, 18, -2, 2, 3);
    paint(&w, -18, -14, -2, 2, -2);
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(g.flat);
    try std.testing.expectEqual(@as(f32, 0), g.lowest);
    try std.testing.expectEqual(@as(f32, 0), g.highest);
    paint(&w, 9.6, 10, -2, 2, 1);
    const edge = testGround(&w);
    defer edge.destroy();
    try std.testing.expect(!edge.flat and edge.highest > 0);
    try std.testing.expectEqual(@as(f32, 0), edge.rise(16, 0));
    try std.testing.expectEqual(@as(?usize, null), edge.surfaceCell(16, 0));
    try std.testing.expect(edge.rise(9.8, 0) > 0);
}

test "a body a hair outside a face is pushed straight out of it" {
    const r = Rect{ .x0 = 0, .x1 = 1, .z0 = 0, .z1 = 1 };
    var x: f32 = -5e-6;
    var z: f32 = 0.5;
    try std.testing.expect(pushOut(&x, &z, actor_radius, r));
    try std.testing.expectApproxEqAbs(-actor_radius, x, 1e-5);
    try std.testing.expectEqual(@as(f32, 0.5), z);
}

test "the corner range leaves one whole cell on each side of every intersection" {
    for ([_]f32{ terrain_grid.min_floor / 2, 15.25, std.math.nextAfter(f32, 15.5, 0), 15.5, terrain_grid.max_floor / 2 }) |extent| {
        const range = Ground.interiorCorners(extent);
        for (0..side + 1) |i| {
            try std.testing.expectEqual(@abs(cellEdge(i)) + cell <= extent, i >= range.first and i < range.end);
        }
    }
}

test "placements at each floor boundary stand on its visible terrain" {
    try std.testing.expectEqual(side - 1, coord(std.math.nextAfter(f32, half, 0)).?);
    try std.testing.expectEqual(side / 2 + 1, floorCoord(std.math.nextAfter(f32, cell, half), std.math.nextAfter(f32, cell, half)).?);
    for ([_]f32{ 8, 8.25, terrain_grid.max_floor }) |extent| {
        var w = world.World{ .floor_w = extent, .floor_d = extent };
        const h = extent / 2;
        for ([_]f32{ -h, h }) |x| for ([_]f32{ -h, h }) |z| {
            const inside = cellAt(x - std.math.sign(x) * 0.01, z - std.math.sign(z) * 0.01).?;
            w.terrain.levels.put(inside, 1);
        };
        const g = testGround(&w);
        defer g.destroy();
        for ([_]f32{ -h, h }) |x| for ([_]f32{ -h, h }) |z| {
            try std.testing.expectEqual(step, g.seat(.{ .kind = .tree, .x = x, .z = z }).lift);
        };
        try std.testing.expectEqual(@as(f32, 0), g.rise(h + cell, h + cell));
    }
}

test "a beveled pond bank and cliff agree with point queries and body clearance on either side" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, 0, 3, 0, 3, -1);
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(g.fill(&w.terrain, cellAt(1, 1).?));
    g.build(&w);
    try std.testing.expect(!g.wet(0.08, 0.08));
    try std.testing.expect(g.wet(0.2, 0.2));
    for ([_]f32{ 1, -1 }) |side_sign| {
        const above = if (side_sign > 0) climb else -step + climb;
        if (side_sign < 0) {
            try std.testing.expect(g.drain(&w.terrain, cellAt(1, 1).?));
            g.build(&w);
        }
        const face = g.bend(cellAt(0, 0).?, 0).?.points(0);
        const edge = face[1] - face[0];
        const normal = Point{ -edge[1], edge[0] } / @as(Point, @splat(@sqrt(@reduce(.Add, edge * edge))));
        const mid = (face[0] + face[1]) * @as(Point, @splat(0.5));
        const start = mid + normal * @as(Point, @splat(side_sign * 0.02));
        try std.testing.expect(g.clear(start[0], start[1], 0.01, above));
        try std.testing.expect(!g.clear(start[0], start[1], 0.05, above));
        var x = start[0];
        var z = start[1];
        _ = g.push(&x, &z, 0.05, above);
        const want = mid + normal * @as(Point, @splat(side_sign * 0.05));
        try std.testing.expectApproxEqAbs(want[0], x, 0.0001);
        try std.testing.expectApproxEqAbs(want[1], z, 0.0001);
    }
}

test "dry terrace junctions round toward the nearer level on either axis" {
    var w = world.World{};
    defer w.deinit();
    const high = cellAt(0.25, 0.25).?;
    const across_x = cellAt(-0.25, 0.25).?;
    const across_z = cellAt(0.25, -0.25).?;
    const diagonal = cellAt(-0.25, -0.25).?;
    const g = testGround(&w);
    defer g.destroy();
    w.terrain.levels.put(high, 3);
    for ([_]usize{ across_x, across_z }) |middle| {
        w.terrain.levels.put(across_x, 0);
        w.terrain.levels.put(across_z, 0);
        w.terrain.levels.put(middle, 2);
        w.terrain.levels.put(diagonal, 1);
        g.build(&w);
        const bend_ = g.bend(high, 0).?;
        try std.testing.expectEqual(middle, bend_.outside);
        try std.testing.expect(bend_.profile.knee[0] < bend_.profile.cut[0] * 0.5);
        try std.testing.expectEqual(2 * step, g.rise(0.01, 0.01));
        try std.testing.expectEqual(3 * step, g.rise(0.15, 0.15));
        try std.testing.expect(g.clear(0.01, 0.01, 0.005, 2 * step + climb));
        try std.testing.expect(!g.clear(0.15, 0.15, 0.005, 2 * step + climb));
    }
    w.terrain.levels.put(across_z, 0);
    g.build(&w);
    try std.testing.expectEqual(@as(f32, 0), g.rise(0.01, 0.01));
    try std.testing.expectEqual(@as(f32, 0), g.rise(-0.01, -0.01));

    w.terrain.levels.put(diagonal, -1);
    w.terrain.water.put(diagonal, 0);
    g.build(&w);
    try std.testing.expectEqual(@as(f32, 0), g.rise(0.01, 0.01));
    try std.testing.expect(!g.wet(0.01, 0.01) and g.wet(-0.01, -0.01));
    try std.testing.expect(!g.stranded_water);
}

test "two ponds that touch diagonally keep separate faceted banks and drain independently" {
    var w = world.World{};
    defer w.deinit();
    const a = cellAt(-0.25, -0.25).?;
    const b = cellAt(0.25, 0.25).?;
    for ([_]usize{ a, b }) |c| {
        w.terrain.levels.put(c, -1);
        w.terrain.water.put(c, 0);
    }
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(g.wet(-0.25, -0.25) and g.wet(0.25, 0.25));
    try std.testing.expect(!g.wet(-0.02, -0.02) and !g.wet(0.02, 0.02));
    try std.testing.expect(g.clear(0, 0, 0.02, climb));
    try std.testing.expect(g.drain(&w.terrain, a));
    g.build(&w);
    try std.testing.expect(!g.wet(-0.25, -0.25) and g.wet(0.25, 0.25));
}

test "the terrain sight ceiling bounds ramp samples on both sides of a cell edge" {
    const ramp = Cell{ .y = 2.2, .gx = -0.8 };
    const edge = cellAt(0, 0).?;
    for ([_]f32{ -0.0000009, 0, 0.0000009 }) |x| {
        const c = cellAt(x, 0).?;
        try std.testing.expectEqual(if (x < 0) edge - 1 else edge, c);
        try std.testing.expect(ramp.at(c, x, 0) <= ramp.upperBound());
    }
}

test "a ramp across a one-step cliff climbs from the low ground to the high ground with no seam" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -32, 32, 2, 32, 1);
    _ = try w.add(.{ .kind = .ramp, .x = 0, .z = 2, .yaw = 90, .shape = .{ .w = 1.5, .d = 1 } });
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expectEqual(@as(f32, 0), g.rise(0, 0.4));
    try std.testing.expectApproxEqAbs(@as(f32, 0), g.lowest, 0.0001);
    try std.testing.expectApproxEqAbs(step, g.highest, 0.0001);
    try std.testing.expect(g.occludableEye(g.eye(0, 3.6)) == null);
    try std.testing.expect(g.occludableEye(g.eye(0, 2)) != null);
    try std.testing.expect(!g.overlooks(.{ 0, 0.4 }, .{ 0, 3.6 }, g.eye(0, 0.4)));
    try std.testing.expectApproxEqAbs(step, g.rise(0, 3.6), 0.0001);
    try std.testing.expectApproxEqAbs(step / 2, g.rise(0, 2), 0.0001);
    var last: f32 = 0;
    var z: f32 = 0;
    while (z < 4) : (z += 0.05) {
        const h = g.rise(0, z);
        try std.testing.expect(h >= last - 0.0001 and h - last < 0.05);
        last = h;
    }
    try std.testing.expectApproxEqAbs(step, g.rise(3, 3), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), g.rise(3, 1));
}

test "a ramp emerges from water within a cell for picking, clearance and routing" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -4, 4, -3, 3, -1);
    _ = try w.add(.{ .kind = .ramp, .x = 4, .z = 0, .shape = .{ .w = 1.5, .d = 1 } });
    const g = testGround(&w);
    defer g.destroy();
    const shore = waterlineX(g, 0.25, 4, 6, 0);
    const c = cellAt(shore, 0.25).?;
    const wet_x = shore - (shore - (center(c)[0] - cell / 2)) / 4;
    const dry_x = (shore + center(c)[0] + cell / 2) / 2;
    try std.testing.expect(!g.fillAt(&w.terrain, dry_x, 0.25, .clear));
    try std.testing.expect(g.fillAt(&w.terrain, wet_x, 0.25, .clear));
    g.build(&w);
    try std.testing.expectEqual(c, cellAt(wet_x, 0.25).?);
    try std.testing.expectEqual(c, cellAt(dry_x, 0.25).?);
    try std.testing.expect(g.wet(wet_x, 0.25) and !g.wet(dry_x, 0.25));
    try std.testing.expectEqual(waterRise(0), g.top(wet_x, 0.25));
    try std.testing.expectEqual(g.rise(dry_x, 0.25), g.top(dry_x, 0.25));
    try std.testing.expect(g.clear(dry_x, 0.25, 0.02, climb));
    try std.testing.expect(!g.clear(wet_x, 0.25, 0.02, climb));
    var x: f32 = wet_x;
    var z: f32 = 0.25;
    _ = g.push(&x, &z, 0.02, climb);
    try std.testing.expectApproxEqAbs(shore + 0.02, x, 0.0001);
    const m = center(c);
    try std.testing.expect(!g.clear(m[0], m[1], test_radius, climb));
    try std.testing.expect(!Paths.open(g, c));
    try std.testing.expect(Paths.move(g, c + 1, -1, 0) == null);
}

test "a diagonal route cannot cross the low bevel between raised cells" {
    var map = world.World{};
    defer map.deinit();
    const a = cellAt(-0.25, -0.25).?;
    const b = cellAt(0.25, 0.25).?;
    map.terrain.levels.put(a, 1);
    map.terrain.levels.put(b, 1);
    const g = testGround(&map);
    defer g.destroy();
    try std.testing.expect(Paths.open(g, a) and Paths.open(g, b));
    try std.testing.expect(!g.direct(.{ -0.25, step, -0.25 }, .{ 0.25, 0.25 }));
    try std.testing.expectEqual(@as(?usize, null), Paths.move(g, a, 1, 1));
    try std.testing.expectEqual(@as(?usize, null), Paths.move(g, b, -1, -1));
}

test "direct walkers share grid indices without changing terrain or floor-edge sampling" {
    var map = world.World{ .floor_w = 16, .floor_d = 16 };
    defer map.deinit();
    paint(&map, -3, 3, -3, 3, -1);
    paint(&map, 4, 8, 4, 8, 1);
    _ = try map.add(.{ .kind = .ramp, .x = 4, .z = 6, .shape = .{ .w = 2, .d = 1 } });
    const g = testGround(&map);
    defer g.destroy();
    try std.testing.expect(g.fillAt(&map.terrain, 0, 0, .clear));
    g.build(&map);
    g.route_blocked.set(cellAt(-5, -5).?);

    const Reference = struct {
        fn direct(ground: *const Ground, from: [3]f32, to: [2]f32) bool {
            var height = from[1];
            var line = March.init(.{ from[0], from[2] }, to);
            while (line.next()) |p| {
                if (cellAt(p[0], p[1])) |c| if (ground.route_blocked.isSet(c)) return false;
                const sample = ground.sample(p[0], p[1]);
                const next = if (sample) |s| s.y else 0;
                if (next > height + stride_reach or (sample != null and sample.?.submerged())) return false;
                height = next;
            }
            return true;
        }
    };
    const points = [_][2]f32{ .{ -8, -8 }, .{ -7.2, -7.2 }, .{ -4.8, -5.5 }, .{ 0, 0 }, .{ 4, 4 }, .{ 6.5, 7.5 }, .{ 8, 8 }, .{ 8, 6 }, .{ 6, 8 }, .{ 10, 8 } };
    for (points) |a| {
        const start = [3]f32{ a[0], g.rise(a[0], a[1]), a[1] };
        for (points) |b| try std.testing.expectEqual(Reference.direct(g, start, b), g.direct(start, b));
    }
}

test "a body on the dry strip of a flooded ramp cell routes from the open cell level with it" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -4, 4, -3, 3, -1);
    _ = try w.add(.{ .kind = .ramp, .x = 4, .z = 0, .shape = .{ .w = 1.5, .d = 1 } });
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(g.fillAt(&w.terrain, 0, 0, .clear));
    g.build(&w);
    const radius = test_radius;
    const shore = waterlineX(g, 0.25, 4, 7, 0);
    const edge = center(cellAt(shore, 0.25).?)[0] + cell / 2;
    const body = [3]f32{ edge - 0.04, 0, 0.25 };
    try std.testing.expect(body[0] - shore > radius);
    const here = [3]f32{ body[0], g.rise(body[0], body[2]), body[2] };
    try std.testing.expect(g.clear(here[0], here[2], radius, climb));
    const raw = cellAt(here[0], here[2]).?;
    try std.testing.expect(!Paths.open(g, raw));
    const anchor = Paths.cellOf(g, here).?;
    try std.testing.expect(Paths.open(g, anchor));
    try std.testing.expectEqual(cellAt(edge + cell / 2, 0.25).?, anchor);
    var route = Paths{};
    defer route.deinit();
    try route.build(g, cellAt(7.75, 2.25).?, false);
    try std.testing.expect(!std.math.isInf(route.distance(anchor)));
}

test "a body is walled off by the cliff, strides up the ramp and the flow field routes over it" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -32, 32, 2, 32, 1);
    _ = try w.add(.{ .kind = .ramp, .x = 6, .z = 2, .yaw = 90, .shape = .{ .w = 1.5, .d = 1 } });
    const g = testGround(&w);
    defer g.destroy();
    var x: f32 = 0;
    var z: f32 = 1.9;
    _ = g.push(&x, &z, test_radius, climb);
    try std.testing.expectApproxEqAbs(2 - test_radius, z, 0.0001);
    try std.testing.expect(!g.direct(.{ 0, 0, 0 }, .{ 0, 5 }));
    try std.testing.expect(g.direct(.{ 6, 0, -2 }, .{ 6, 5 }));
    try std.testing.expect(g.direct(.{ 0, step, 5 }, .{ 0, 0 }));
    const paths = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(paths);
    paths.* = .{};
    defer paths.deinit();
    const goal = cellAt(0, 5).?;
    try paths.build(g, goal, false);
    var c = cellAt(0, 0).?;
    var crossed_at: ?f32 = null;
    for (0..200) |_| {
        if (c == goal) break;
        const n = paths.after(c);
        if (g.cells.at(n).y > 0.5 and crossed_at == null) crossed_at = center(n)[0];
        c = n;
    }
    try std.testing.expectEqual(goal, c);
    try std.testing.expect(@abs(crossed_at.? - 6) <= 1);
    const partial = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(partial);
    partial.* = .{};
    defer partial.deinit();
    try partial.start(g, goal, false);
    var walked = cellAt(0, 0).?;
    try std.testing.expect(try partial.reach(walked, null));
    try std.testing.expect(partial.frontier.count() > 0);
    try std.testing.expect(partial.touched.items.len < paths.touched.items.len);
    for ([_]usize{ cellAt(12, 0).?, cellAt(-9, 1).?, cellAt(0, 0).? }) |from| {
        while (true) {
            var spare: usize = 53;
            if (try partial.reach(from, &spare)) break;
            try std.testing.expectEqual(0, spare);
        }
        walked = from;
        while (walked != goal) : (walked = partial.after(walked)) {
            const next = partial.after(walked);
            try std.testing.expectApproxEqAbs(paths.distance(walked), partial.distance(walked), 0.001);
            try std.testing.expect(partial.distance(next) < partial.distance(walked));
        }
    }
}

test "a submerged path cannot cross a step between wet cells" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, 0, 1, -2, 2, 1);
    var painted = w.cells();
    while (painted.next()) |c| {
        const x, const z = center(c);
        if (@abs(x) < 2 and @abs(z) < 2) w.terrain.water.put(c, WaterKind.clear.storeShallow());
    }
    const g = testGround(&w);
    defer g.destroy();
    const low = Point{ -0.25, 0.25 };
    const high = Point{ 0.25, 0.25 };
    try std.testing.expect(g.wet(low[0], low[1]) and g.wet(high[0], high[1]));
    try std.testing.expect(!g.submergedSegment(low, high));
    try std.testing.expect(!g.submergedSegment(high, low));
    try std.testing.expect(!g.submergedSegment(low, .{ 1.25, 0.25 }));
    try std.testing.expect(g.submergedSegment(high, .{ 0.75, 0.25 }));
}

test "ponds keep their drop beside shallows and fish cannot swim up the spill" {
    for (std.enums.values(WaterKind)) |kind| {
        var w = world.World{};
        defer w.deinit();
        paint(&w, -5, -1, -2, 2, -1);
        paint(&w, 2, 6, -2, 2, -1);
        var painted = w.cells();
        while (painted.next()) |c| {
            const x, const z = center(c);
            if (w.terrain.levels.at(c) == -1) w.terrain.water.put(c, kind.store(0)) else if (x > -1 and x < 0.5 and @abs(z) < 2) w.terrain.water.put(c, kind.storeShallow());
        }
        const g = testGround(&w);
        defer g.destroy();
        const shallow = g.cells.at(cellAt(0, 0).?);
        try std.testing.expect(shallow.shallow and shallow.wet);
        try std.testing.expectEqual(waterRise(0), g.cells.at(cellAt(-3, 0).?).water);
        try std.testing.expectEqual(levelRise(0), shallow.water);
        try std.testing.expectEqual(waterRise(0), g.top(-3, 0));
        try std.testing.expectEqual(kind != .lava, g.swimmable(-3, 0));
        try std.testing.expectEqual(kind != .lava, g.submergedSegment(.{ -3, 0 }, .{ -2.75, 0.25 }));
        try std.testing.expectEqual(kind != .lava, g.submergedSegment(.{ -3, 0 }, .{ -2, 0 }));
        try std.testing.expect(!g.submergedSegment(.{ -3, 0 }, .{ 0, 0 }));
        try std.testing.expectEqual(waterRise(0), g.cells.at(cellAt(4, 0).?).water);
        w.terrain.water.put(cellAt(4, 0).?, dry);
        g.build(&w);
        try std.testing.expect(g.stranded_water and !g.wet(3, 0));
        try std.testing.expectEqual(waterRise(0), g.cells.at(cellAt(-3, 0).?).water);
    }
}

test "water blocks at any height and a ladder joins the foot of a cliff to its top for climbers only" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -32, 32, 2, 32, 1);
    paint(&w, -6, 6, -10, -4, -1);
    _ = try w.add(.{ .kind = .ladder, .x = 0.25, .z = 1.75, .yaw = 0 });
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(g.fill(&w.terrain, cellAt(0, -6).?));
    g.build(&w);
    try std.testing.expect(g.wet(0, -6));
    try std.testing.expectApproxEqAbs(-water_drop, g.cells.at(cellAt(0, -6).?).water, 0.0001);
    var x: f32 = 0;
    var z: f32 = -3.9;
    _ = g.push(&x, &z, test_radius, 100);
    try std.testing.expectApproxEqAbs(-4 + test_radius, z, 0.0001);
    const l = g.ladders.get(0);
    try std.testing.expect(l.usable and l.dz == 1 and l.z == 2);
    const paths = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(paths);
    paths.* = .{};
    defer paths.deinit();
    const goal = cellAt(0, 5).?;
    try paths.build(g, goal, false);
    try std.testing.expect(std.math.isInf(paths.distance(cellAt(0, 0).?)));
    try paths.build(g, goal, true);
    try std.testing.expectEqual(@as(?usize, 0), paths.ladderFrom(l.foot));
    try std.testing.expect(!std.math.isInf(paths.distance(cellAt(-5, 0).?)));
}

test "distant ladders do not multiply a region walk's grid budget" {
    var w = world.World{ .floor_w = 32, .floor_d = 32 };
    defer w.deinit();
    for (0..24) |i| _ = try w.add(.{ .kind = .ladder, .x = @as(f32, @floatFromInt(i)) - 12, .z = 10 });
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expectEqual(24, g.ladders.len);
    var r = terrain_paths.Regions{};
    defer r.deinit();
    const middle = cellAt(0, 0).?;
    var first: ?u32 = null;
    for ([_]bool{ false, true }) |ladders| {
        try r.begin(terrain_paths.searchArea(g, middle), ladders);
        var spare: usize = 1;
        try std.testing.expect(!try r.advance(g, &spare));
        if (first) |count| try std.testing.expectEqual(count, r.walk.?.next_rank);
        first = r.walk.?.next_rank;
        try std.testing.expect(try r.advance(g, null));
        try std.testing.expect(r.reaches(g, cellAt(-10, -10).?, middle));
    }
}

test "a pit is its own region and region links built in installments tell every reachable start without a search" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -2, 2, -2, 2, -1);
    const g = testGround(&w);
    defer g.destroy();
    const r = try std.testing.allocator.create(terrain_paths.Regions);
    defer std.testing.allocator.destroy(r);
    r.* = .{};
    defer r.deinit();
    try r.build(g, cellAt(0.25, 0.25).?, false);
    const pit = cellAt(0.25, 0.25).?;
    const rim = cellAt(4.25, 0.25).?;
    try std.testing.expect(r.regionOf(pit) != r.regionOf(rim));
    try std.testing.expectEqual(r.regionOf(rim), r.regionOf(cellAt(-6.25, 3.75).?));
    try std.testing.expect(!r.reaches(g, pit, rim) and r.reaches(g, rim, pit));
    try std.testing.expectEqual(1, r.links.items.len);
    const a = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(a);
    a.* = .{};
    defer a.deinit();

    var prng = std.Random.DefaultPrng.init(0x5ca1ab1e);
    const rand = prng.random();
    for (0..12) |_| {
        var rough = world.World{};
        defer rough.deinit();
        for (0..10) |_| {
            const x = rand.float(f32) * 24 - 12;
            const z = rand.float(f32) * 24 - 12;
            const levels = [_]i8{ -1, 0, 1, 1 };
            paint(&rough, x, x + 1 + rand.float(f32) * 6, z, z + 1 + rand.float(f32) * 6, levels[rand.uintLessThan(usize, levels.len)]);
        }
        for (0..3) |_| {
            const yaw: f32 = 90 * @as(f32, @floatFromInt(rand.uintLessThan(u8, 4)));
            _ = try rough.add(.{ .kind = .ramp, .x = rand.float(f32) * 16 - 8, .z = rand.float(f32) * 16 - 8, .yaw = yaw, .shape = .{ .w = 1.5, .d = 1 } });
        }
        _ = try rough.add(.{ .kind = .ladder, .x = rand.float(f32) * 16 - 8, .z = rand.float(f32) * 16 - 8, .yaw = 90 * @as(f32, @floatFromInt(rand.uintLessThan(u8, 4))) });
        g.build(&rough);
        for ([_]bool{ false, true }) |ladders| {
            const middle = cellAt(0, 0).?;
            try r.begin(terrain_paths.searchArea(g, middle), ladders);
            while (true) {
                var spare: usize = 97;
                if (try r.advance(g, &spare)) break;
                try std.testing.expectEqual(0, spare);
            }
            for (0..r.into_first.items.len - 1) |region| {
                const incoming = r.links.items[r.into_first.items[region]..r.into_first.items[region + 1]];
                for (incoming, 0..) |link, i| {
                    try std.testing.expectEqual(region, link >> 32);
                    try std.testing.expect(std.mem.indexOfScalar(u64, incoming[0..i], link) == null);
                }
            }
            for (0..6) |_| {
                const goal = cellAt(rand.float(f32) * 30 - 15, rand.float(f32) * 30 - 15).?;
                try a.build(g, goal, ladders);
                for (0..400) |_| {
                    const start = cellAt(rand.float(f32) * 30 - 15, rand.float(f32) * 30 - 15).?;
                    try std.testing.expectEqual(!std.math.isInf(a.distance(start)), r.reaches(g, start, goal));
                }
            }
        }
    }
}

test "a ladder keeps its cliff landing square" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, 0, 3, 0, 3, 1);
    const g = testGround(&w);
    defer g.destroy();
    const top = cellAt(0.25, 0.25).?;
    try std.testing.expect(g.bend(top, 0) != null);
    const ladder = try w.add(.{ .kind = .ladder, .x = 0.25, .z = -0.25 });
    g.build(&w);
    try std.testing.expectEqual(top, g.ladders.get(0).top);
    try std.testing.expect(g.bend(top, 0) == null);
    try std.testing.expectEqual(step, g.rise(0.01, 0.01));

    w.get(ladder).?.x = -0.25;
    g.build(&w);
    try std.testing.expect(!g.ladders.constSlice()[0].terrain_usable);
    try std.testing.expect(g.bend(top, 0) == null);
    try std.testing.expect(g.bend(cellAt(2.75, 0.25).?, turnOf(1, -1)) != null);
}

test "a ladder faces the yaw of its grid step" {
    for (grid_steps) |d| {
        const yaw = masonry.Turn.yawFacing(@floatFromInt(d[0]), @floatFromInt(d[1]));
        const f = masonry.Turn.of(yaw).forward();
        try std.testing.expectEqual(@as(f32, @floatFromInt(d[0])), f.x);
        try std.testing.expectEqual(@as(f32, @floatFromInt(d[1])), f.y);
    }
}

test "a fill rises to the highest level its rim holds and is refused where the basin opens off the floor" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -6, 6, -6, 6, 2);
    paint(&w, -4, 4, -4, 4, -1);
    paint(&w, 10, 32, -2, 2, -1);
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(g.fill(&w.terrain, cellAt(0, 0).?));
    const water = &w.terrain.water;
    try std.testing.expectEqual(@as(i8, 2), water.at(cellAt(0, 0).?));
    try std.testing.expectEqual(dry, water.at(cellAt(-5, 0).?));
    try std.testing.expectEqual(dry, water.at(cellAt(-8, 0).?));
    try std.testing.expect(!g.fill(&w.terrain, cellAt(15, 0).?));
    try std.testing.expectEqual(dry, water.at(cellAt(15, 0).?));
    g.build(&w);
    try std.testing.expect(g.wet(0, 0) and !g.wet(-5, 0));
    try std.testing.expectApproxEqAbs(waterRise(2), g.top(0, 0), 0.0001);
    w.floor_w = 8;
    g.build(&w);
    try std.testing.expect(!g.wet(0, 0));
    try std.testing.expect(!g.fill(&w.terrain, cellAt(0, 0).?));
}

test "freestanding water dries, a drain empties one body, and cutting a rim drains its pond" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -6, -2, -2, 2, -1);
    paint(&w, 2, 6, -2, 2, -1);
    w.terrain.water.put(cellAt(-15, -15).?, 1);
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(!g.wet(-15, -15));
    try std.testing.expect(g.fill(&w.terrain, cellAt(-4, 0).?) and g.fill(&w.terrain, cellAt(4, 0).?));
    g.build(&w);
    try std.testing.expect(g.wet(-4, 0) and g.wet(4, 0));
    try std.testing.expect(g.drain(&w.terrain, cellAt(4, 0).?));
    try std.testing.expect(!g.drain(&w.terrain, cellAt(10, 0).?));
    g.build(&w);
    try std.testing.expect(g.wet(-4, 0) and !g.wet(4, 0));
    paint(&w, -10, -6, -0.5, 0.5, -1);
    g.build(&w);
    try std.testing.expect(!g.wet(-4, 0) and !g.wet(-3, 1));
}

test "water does not spread across the dry crest of a partly submerged ramp" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -4, 4, -4, 4, 2);
    paint(&w, -2, 0.5, -1.5, 1.5, -1);
    _ = try w.add(.{ .kind = .ramp, .x = 1.5, .z = 0, .shape = .{ .w = 1.5, .d = 0.5 } });
    const disconnected = cellAt(3.25, -0.25).?;
    w.terrain.levels.put(disconnected, -1);
    const basin = cellAt(-0.75, -0.25).?;
    const upper_ramp = cellAt(2.75, -0.25).?;
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(g.fill(&w.terrain, basin));
    try std.testing.expectEqual(@as(i8, 2), w.terrain.water.at(upper_ramp));
    try std.testing.expectEqual(dry, w.terrain.water.at(disconnected));
    g.build(&w);
    try std.testing.expect(g.cells.at(basin).wet and g.cells.at(upper_ramp).wet);
    try std.testing.expect(!g.cells.at(disconnected).wet);
}

test "a ramp holds a pond below its dry crest at the floor rim" {
    var w = world.World{ .floor_w = 6 };
    defer w.deinit();
    paint(&w, -4, 4, -4, 4, 2);
    paint(&w, -2, 0.5, -1.5, 1.5, -1);
    _ = try w.add(.{ .kind = .ramp, .x = 1.5, .z = 0, .shape = .{ .w = 1.5, .d = 0.5 } });
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(g.fill(&w.terrain, cellAt(-0.75, -0.25).?));
    try std.testing.expectEqual(@as(i8, 2), w.terrain.water.at(cellAt(2.75, -0.25).?));
    g.build(&w);
    const shore = waterlineX(g, -0.25, 1.5, 3, 2);
    const wet_x = shore - cell / 8;
    try std.testing.expect(g.wet(wet_x, -0.25) and !g.wet(shore + cell / 8, -0.25));
    try std.testing.expect(!g.wet(3, -0.25));

    w.floor_w = 2 * wet_x;
    g.build(&w);
    try std.testing.expect(g.stranded_water and !g.wet(-0.75, -0.25));
}

test "a higher pond pours over its level rim until the lower pond catching it dries" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -2, 3, -2, 2, 2);
    const low = cellAt(0.25, 0.25).?;
    w.terrain.levels.put(low, -1);
    w.terrain.water.put(low, 0);
    for (low + 1..low + 3) |c| {
        w.terrain.levels.put(c, 0);
        w.terrain.water.put(c, 1);
    }
    const g = testGround(&w);
    defer g.destroy();
    try std.testing.expect(g.pouring() and !g.stranded_water);
    try std.testing.expect(g.falls.containsCell(low) and g.falls.cellCount() == 1);
    try std.testing.expect(g.cells.at(low).wet and g.cells.at(low + 1).pours(g.cells.at(low)));
    try std.testing.expect(!g.cells.at(low).pours(g.cells.at(low + 1)) and !g.cells.at(low + 1).pours(g.cells.at(low + 2)));
    try std.testing.expect(!g.submergedSegment(center(low + 1), center(low)));
    w.terrain.water.put(low, dry);
    g.build(&w);
    try std.testing.expect(!g.pouring() and g.stranded_water);
    try std.testing.expect(!g.cells.at(low + 1).wet and !g.cells.at(low + 2).wet);
}

test "filling a terrace above a pond pours into it and draining the pond empties every terrace above" {
    for (std.enums.values(WaterKind)) |kind| {
        var w = world.World{};
        defer w.deinit();
        paint(&w, -6, 6, -2, 2, -1);
        paint(&w, -2, 6, -2, 2, -2);
        paint(&w, 2, 6, -2, 2, -3);
        const g = testGround(&w);
        defer g.destroy();
        const terraces = [_][2]f32{ .{ 4, 0 }, .{ 0, 0 }, .{ -4, 0 } };
        for (terraces, 0..) |at, i| {
            try std.testing.expect(g.fillAt(&w.terrain, at[0], at[1], kind));
            g.build(&w);
            try std.testing.expect(!g.stranded_water);
            try std.testing.expectEqual(i > 0, g.pouring());
        }
        for (terraces, 0..) |at, i| {
            const level: i8 = @as(i8, @intCast(i)) - 2;
            try std.testing.expectEqual(waterRise(level), g.cells.at(cellAt(at[0], at[1]).?).water);
        }
        try std.testing.expect(g.drain(&w.terrain, cellAt(4, 0).?));
        g.build(&w);
        try std.testing.expect(g.stranded_water and !g.pouring());
        for (terraces) |at| try std.testing.expect(!g.wet(at[0], at[1]));
    }
}

test "a fill starting at the floor edge stops at its first cell" {
    const w = world.World{};
    const g = testGround(&w);
    defer g.destroy();
    var spread = Spread{};
    defer spread.deinit();
    spread.run(g, floorCell(w.halfX(), 0, g.hx, g.hz).?, waterRise(1), false);
    try std.testing.expect(spread.leaked);
    try std.testing.expectEqual(@as(usize, 1), spread.cells.items.len);
}
