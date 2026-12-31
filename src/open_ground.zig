const std = @import("std");
const terrain = @import("terrain.zig");
const terrain_grid = @import("terrain_grid.zig");
const Layout = @import("arena_layout.zig").Layout;

const reach = terrain.actor_radius + terrain.touch_eps;
// One step moves a body at most half its radius.
const step = terrain.actor_radius / 2;

pub const OpenGround = struct {
    const Entry = packed struct(u64) {
        cell: u24 = 0,
        // 0 marks an entry never written.
        epoch: u8 = 0,
        // Infinite when the cell is not open.
        height: f32 = 0,
    };
    const bits = 14;
    const size = 1 << bits;
    comptime {
        std.debug.assert(terrain_grid.count - 1 <= std.math.maxInt(u24));
    }

    entries: [size]Entry = @splat(.{}),
    epoch: u8 = 1,
    shape: u64 = 0,
    layout: u64 = 0,

    pub fn heightAt(o: *OpenGround, x: f32, z: f32, ground: *const terrain.Ground, c: *const Layout, layout_serial: u64) ?f32 {
        if (o.shape != ground.shape_serial or o.layout != layout_serial) {
            o.shape = ground.shape_serial;
            o.layout = layout_serial;
            o.epoch +%= 1;
            if (o.epoch == 0) {
                @memset(&o.entries, .{});
                o.epoch = 1;
            }
        }
        const cell = terrain_grid.floorCell(x, z, ground.hx, ground.hz) orelse return null;
        const entry = &o.entries[(@as(u32, @intCast(cell)) *% 2654435769) >> (32 - bits)];
        if (entry.cell != cell or entry.epoch != o.epoch) {
            entry.* = .{ .cell = @intCast(cell), .epoch = o.epoch, .height = openHeight(cell, ground, c) orelse std.math.inf(f32) };
        }
        return if (std.math.isInf(entry.height)) null else entry.height;
    }
};

fn openHeight(cell: usize, ground: *const terrain.Ground, c: *const Layout) ?f32 {
    const x, const z = terrain_grid.center(cell);
    const half = terrain_grid.cell / 2;
    const body = terrain.Rect.around(x, z, half + reach, half + reach);
    if (!c.floor.contains(body.x0, body.z0) or !c.floor.contains(body.x1, body.z1)) return null;
    const height = ground.cells.at(cell).y;
    if (!ground.flat) {
        var beside = terrain.Window.around(x, z, half + reach, half + reach).cells();
        while (beside.next()) |i| {
            const k = ground.cells.ref(i);
            if (k.y != height or k.sloped() or k.wet or ground.corners.at(i) != 0) return null;
        }
    }
    if (c.touchesBody(body.padded(step, step))) return null;
    return if (ground.flat) 0 else height;
}

test "a step over open ground lands where the whole collision answer does" {
    const map_bundle = @import("map_bundle.zig");
    const arena = @import("arena.zig");
    const nearSomething = @import("arena_test.zig").nearSomething;
    const V = @import("raylib").Vector3;
    for ([_][]const u8{ map_bundle.fixture_map, map_bundle.cliffs_fixture, map_bundle.terrain_fixture, map_bundle.plank_bridges_fixture, map_bundle.barrel_fixture }) |name| {
        var map = try map_bundle.loadBundled(name);
        defer map.deinit();
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var prng = std.Random.DefaultPrng.init(17);
        const random = prng.random();
        var open: usize = 0;
        for (0..6000) |_| {
            const from = nearSomething(random, area);
            const angle = random.float(f32) * std.math.tau;
            const length = random.float(f32) * step * 0.999;
            const next = V.init(from.x + @cos(angle) * length, from.y, from.z + @sin(angle) * length);
            const whole = @import("arena_motion.zig").moveStep(area.loaded_layout, area.groundMap(), from, next, terrain.actor_radius);
            try std.testing.expectEqual(whole, area.moveWithRadius(from, next, terrain.actor_radius));
            const height = area.openHeight(next) orelse continue;
            open += 1;
            try std.testing.expectEqual(area.walkingHeight(next), height);
            try std.testing.expectEqual(null, area.wadingAt(next));
        }
        try std.testing.expect(open > 100);
    }
}
