const std = @import("std");
const arena = @import("arena.zig");
const World = @import("world.zig").World;
const Kind = @import("placement.zig").Kind;

const terrain = arena.terrain;
const Ground = terrain.Ground;
const testing = std.testing;

fn expectSame(expected: *const Ground, actual: *const Ground) !void {
    inline for (.{ "cells", "corners", "ladder_cells" }) |name| try testing.expect(@field(expected, name).eql(&@field(actual, name)));
    inline for (.{ "water_window", "shape_window", "falls", "flat", "stranded_water", "lowest", "highest", "hx", "hz" }) |name| {
        try testing.expectEqual(@field(expected, name), @field(actual, name));
    }
    try testing.expectEqualDeep(expected.relief_heights, actual.relief_heights);
    try testing.expectEqualSlices(terrain.Ladder, expected.ladders.constSlice(), actual.ladders.constSlice());
    var painted = expected.painted_cover_rows.iterator(.{});
    while (painted.next()) |j| try testing.expect(actual.painted_cover_rows.isSet(j));
}

const Scene = struct {
    map: World,
    ground: *Ground,
    copies: [2]*Ground,
    full: *Ground,
    changed: terrain.Dirty = .{},
    turn: usize = 0,

    fn init(floor: f32) !Scene {
        var s = Scene{ .map = .{ .floor_w = floor, .floor_d = floor }, .ground = try .create(), .copies = .{ try .create(), try .create() }, .full = try .create() };
        errdefer s.deinit();
        s.ground.buildEditorSurface(&s.map);
        s.ground.track(&s.map);
        return s;
    }

    fn deinit(s: *Scene) void {
        s.changed.deinit();
        s.map.deinit();
        for ([_]*Ground{ s.ground, s.full } ++ s.copies) |g| g.destroy();
    }

    fn set(s: *Scene, layer: terrain.Grid.Layer, x: f32, z: f32, value: i8) void {
        const c = terrain.cellAt(x, z).?;
        s.map.terrain.set(layer, c, value);
        const i, const j = terrain.coords(c);
        s.changed.include(i, j);
    }

    // The arena keeps two grounds and copies into the one it is not showing.
    fn check(s: *Scene) !void {
        try testing.expect(s.ground.refresh(&s.map, null, &s.changed));
        s.changed.clear();
        s.full.buildEditorSurface(&s.map);
        try expectSame(s.full, s.ground);
        const copy = s.copies[s.turn % 2];
        s.turn += 1;
        copy.copySurface(s.ground);
        try expectSame(s.full, copy);
    }
};

test "refreshing edited ground matches a full build through every kind of edit" {
    var prng = std.Random.DefaultPrng.init(7);
    const random = prng.random();
    var s = try Scene.init(100);
    defer s.deinit();
    for (0..260) |_| {
        const middle: f32 = if (random.uintLessThan(u8, 4) == 0) -46 else 0;
        const x = middle + random.float(f32) * 14 - 7;
        const z = random.float(f32) * 14 - 7;
        switch (random.uintLessThan(u8, 9)) {
            0, 1 => {
                const level = random.intRangeAtMost(i8, -2, 2);
                const reach = random.uintLessThan(u8, 5);
                for (0..reach + 1) |a| for (0..reach + 1) |b| s.set(.levels, x + 0.5 * @as(f32, @floatFromInt(a)), z + 0.5 * @as(f32, @floatFromInt(b)), level);
            },
            2 => {
                const kind = random.enumValue(terrain.WaterKind);
                s.set(.water, x, z, switch (random.uintLessThan(u8, 3)) {
                    0 => terrain.dry,
                    1 => kind.storeShallow(),
                    else => kind.store(random.intRangeAtMost(i8, -1, 1)),
                });
            },
            3 => if (s.ground.cells.at(terrain.cellAt(x, z).?).y < 0) {
                const before = s.map.terrain.clone();
                defer {
                    var old = before;
                    old.deinit();
                }
                _ = s.ground.fillAt(&s.map.terrain, x, z, random.enumValue(terrain.WaterKind));
                var cells = s.ground.extent().window().cells();
                while (cells.next()) |c| if (before.water.at(c) != s.map.terrain.water.at(c)) {
                    const i, const j = terrain.coords(c);
                    s.changed.include(i, j);
                };
            },
            4 => s.set(.relief, x, z, @intFromEnum(random.enumValue(terrain.Relief))),
            5 => {
                s.set(.cover, x, z, @intFromEnum(random.enumValue(terrain.Cover)));
                s.set(.border, x, z, @intFromEnum(random.enumValue(terrain.Border)));
            },
            6, 7 => {
                const kinds = [_]Kind{ .ramp, .ladder, .cave };
                const kind = kinds[random.uintLessThan(usize, kinds.len)];
                _ = try s.map.add(.{ .kind = kind, .x = x, .z = z, .yaw = 90 * @as(f32, @floatFromInt(random.uintLessThan(u8, 4))), .shape = .{ .w = 1 + 3 * random.float(f32), .d = 1 + 2 * random.float(f32) } });
            },
            else => if (s.map.placements.items.len != 0) {
                const n = random.uintLessThan(usize, s.map.placements.items.len);
                if (random.boolean()) {
                    _ = s.map.placements.orderedRemove(n);
                } else {
                    s.map.placements.items[n].x = x;
                    s.map.placements.items[n].z = z;
                }
            },
        }
        try s.check();
    }
}

test "brush strokes reuse the terrain's landform and ladder buffers" {
    var s = try Scene.init(100);
    defer s.deinit();
    _ = try s.map.add(.{ .kind = .ramp, .x = 4, .z = 6, .shape = .{ .w = 2, .d = 2 } });
    _ = try s.map.add(.{ .kind = .ladder, .x = -4, .z = 2 });
    try s.check();
    try s.check();
    const t = &s.ground.tiles;
    try testing.expect(t.shaped.items.len > 0 and t.old_ladders.items.len > 0);
    const shapes = t.shaped.items.ptr;
    const spare = t.next_shapes.items.ptr;
    const ladders = t.old_ladders.items.ptr;
    s.set(.levels, 0, 0, 1);
    try s.check();
    try testing.expect(t.shaped.items.ptr == spare and t.next_shapes.items.ptr == shapes);
    try testing.expect(t.old_ladders.items.ptr == ladders);
}

test "a broken bank drains the whole pond and mending it brings the water back" {
    var s = try Scene.init(200);
    defer s.deinit();
    var x: f32 = -70.25;
    while (x < 70) : (x += 0.5) for ([_]f32{ -0.75, -0.25, 0.25 }) |z| s.set(.levels, x, z, -1);
    try s.check();
    try testing.expect(s.ground.fillAt(&s.map.terrain, 0.25, 0.25, .clear));
    x = -70.25;
    while (x < 70) : (x += 0.5) for ([_]f32{ -0.75, -0.25, 0.25 }) |z| s.set(.water, x, z, s.map.terrain.water.at(terrain.cellAt(x, z).?));
    try s.check();
    try testing.expect(s.ground.wet(-65, 0) and !s.ground.stranded_water);
    const settled = s.ground.tiles.moment();
    s.set(.levels, -40.25, 0.75, 1);
    try s.check();
    var touched = s.ground.tiles.changedSince(settled.clock);
    while (touched.next()) |window| try testing.expect(window.i1 < terrain.coords(terrain.cellAt(0.25, 0).?)[0]);
    s.set(.levels, 69.75, 0.75, -1);
    s.set(.water, 69.75, 0.75, terrain.WaterKind.clear.storeShallow());
    try s.check();
    s.set(.levels, 69.75, 0.75, 0);
    s.set(.water, 69.75, 0.75, terrain.dry);
    s.set(.water, -30.25, 0.25, terrain.dry);
    try s.check();
    try testing.expect(!s.ground.wet(-65, 0) and s.ground.stranded_water);
    s.set(.water, -30.25, 0.25, s.map.terrain.water.at(terrain.cellAt(-30.25, -0.25).?));
    try s.check();
    try testing.expect(s.ground.wet(-65, 0) and !s.ground.stranded_water);
}

test "edits at the far corners of the largest floor refresh in place" {
    var s = try Scene.init(1024);
    defer s.deinit();
    for ([_][2]f32{ .{ -1, -1 }, .{ 1, -1 }, .{ -1, 1 }, .{ 1, 1 } }) |sign| {
        for (0..5) |n| for (0..5) |m| s.set(.levels, sign[0] * (511.75 - 0.5 * @as(f32, @floatFromInt(n))), sign[1] * (508.25 - 0.5 * @as(f32, @floatFromInt(m))), 1);
        _ = try s.map.add(.{ .kind = .ramp, .x = sign[0] * 508, .z = sign[1] * 507, .shape = .{ .w = 2, .d = 1 } });
    }
    try s.check();
    s.set(.levels, 511.75, 508.25, -2);
    s.map.placements.items[3].x -= 1;
    try s.check();
}

test "a resized floor asks for a full build" {
    var s = try Scene.init(100);
    defer s.deinit();
    s.map.floor_w = 140;
    try testing.expect(!s.ground.refresh(&s.map, null, &s.changed));
}
