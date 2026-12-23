const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const calc = @import("calc.zig");
const tint = @import("paper.zig").tint;
const Part = @import("wardrobe.zig").Part;
const Kind = placement.Kind;
const V = rl.Vector3;
const v = V.init;
const between = calc.between;
const tau: f32 = std.math.tau;

pub const wall_height: f32 = 0.95;

test "the lava cave holds a deep pool and a walkable crossing among solid and decorative formations" {
    const arena = @import("arena.zig");
    var map = try map_bundle.loadBundled(map_bundle.lava_fixture);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    const ground = area.groundMap();
    try std.testing.expect(!ground.stranded_water);
    try std.testing.expect(ground.deepWaterAt(-3, -1) and ground.waterKindAt(-3, -1) == .lava);
    try std.testing.expect(ground.shallowsAt(1.25, 0.25).?.kind == .lava);
    try std.testing.expect(!ground.deepWaterAt(1.25, 0.25));
    const scenery = @import("scenery.zig");
    for (map.placements.items) |p| switch (p.kind) {
        .stalagmite, .rock_shelf, .basalt_columns => try std.testing.expect(scenery.block(ground.seat(p)) != null),
        .crystal_growth, .wall_crystals, .floor_crystals => try std.testing.expect(scenery.block(ground.seat(p)) == null),
        else => {},
    };
}

const Shape = struct {
    part: Part,
    root: V,
    axis: V,
    width: f32,
    depth: f32,
    phase: f32,
    rough: f32 = 0,
    slope: f32 = 0,
    tone: f32 = 1,

    fn point(s: Shape, x: f32, y: f32, z: f32) V {
        const p = s.root.add(s.axis.scale(y)).add(v(x * s.width, x * s.slope, z * s.depth));
        return if (s.part == .wall_shard) v(p.x, wall_height - p.z, p.y) else p;
    }
};

const Ring = struct { y: f32, radius: f32 };

fn column(sink: anytype, r: std.Random, comptime sides: usize, rings: []const Ring, s: Shape) void {
    var rim: [sides]V = undefined;
    var directions: [sides]V = undefined;
    for (&directions, 0..) |*dir, i| {
        const angle = s.phase + (tau / @as(f32, @floatFromInt(sides))) * @as(f32, @floatFromInt(i));
        const radius = 1 + between(r, -s.rough, s.rough);
        dir.* = v(@cos(angle) * radius, 0, @sin(angle) * radius);
    }
    const color = tint(s.part.color(), s.tone);
    const base = s.point(0, rings[0].y, 0);
    const peak = s.point(0, 1, 0);
    for (rings, 0..) |ring, layer| {
        var next: [sides]V = undefined;
        for (&next, directions) |*p, dir| {
            const radius = ring.radius * (1 + between(r, -0.45, 0.45) * s.rough);
            p.* = s.point(dir.x * radius, ring.y, dir.z * radius);
        }
        for (0..sides) |i| {
            const j = (i + 1) % sides;
            const face = tint(color, between(r, 0.89, 1.08));
            if (layer == 0) {
                sink.face(s.part, base, next[j], next[i], color);
            } else {
                sink.face(s.part, rim[i], rim[j], next[j], face);
                sink.face(s.part, rim[i], next[j], next[i], face);
            }
            if (layer + 1 == rings.len) sink.face(s.part, peak, next[i], next[j], tint(color, between(r, 0.93, 1.06)));
        }
        rim = next;
    }
}

const calcite = [_]Ring{
    .{ .y = 0, .radius = 1 },      .{ .y = 0.15, .radius = 0.79 },
    .{ .y = 0.4, .radius = 0.49 }, .{ .y = 0.49, .radius = 0.52 },
    .{ .y = 0.74, .radius = 0.3 }, .{ .y = 0.94, .radius = 0.15 },
};
const ledge = [_]Ring{ .{ .y = 0, .radius = 0.96 }, .{ .y = 0.67, .radius = 1 }, .{ .y = 1, .radius = 0.85 } };
const basalt = [_]Ring{ .{ .y = 0, .radius = 1.04 }, .{ .y = 0.94, .radius = 1 }, .{ .y = 1, .radius = 0.87 } };
const prism = [_]Ring{ .{ .y = 0, .radius = 1 }, .{ .y = 0.74, .radius = 0.94 } };

pub fn build(kind: Kind, r: std.Random, sink: anytype) void {
    const phase = r.float(f32) * tau;
    switch (kind) {
        .stalagmite => {
            const count = r.intRangeAtMost(usize, 4, 6);
            for (0..count) |i| {
                const a = calc.goldenTurn(phase, i);
                const center = i == 0;
                const distance: f32 = if (center) 0 else between(r, 0.36, 0.51);
                const radius: f32 = if (center) 0.54 else between(r, 0.15, 0.235);
                const rise = if (center) between(r, 2.1, 2.4) else between(r, 0.54, 1.6);
                column(sink, r, 7, &calcite, .{
                    .part = .calcite,
                    .root = v(distance * @cos(a), -0.07, distance * @sin(a)),
                    .axis = v(0.085 * @cos(a), rise, 0.085 * @sin(a)),
                    .width = radius,
                    .depth = radius,
                    .phase = a,
                    .rough = 0.11,
                    .tone = between(r, 0.84, 1.04),
                });
            }
        },
        .rock_shelf => {
            const dip = between(r, -0.13, 0.13);
            const drift = between(r, -0.21, 0.21);
            const split = between(r, 0.26, 0.49);
            for (0..3) |i| {
                const layer: f32 = @floatFromInt(i);
                const bottom: f32 = switch (i) {
                    0 => -0.06,
                    1 => split - 0.06,
                    else => 0.61,
                };
                const top: f32 = switch (i) {
                    0 => split + 0.04,
                    1 => 0.72,
                    else => between(r, 0.94, 1.05),
                };
                column(sink, r, 7, &ledge, .{
                    .part = .ledge_stone,
                    .root = v(drift * layer, bottom, -layer * 0.11),
                    .axis = v(0.085, top - bottom, 0.03),
                    .width = 1.02 - 0.14 * layer,
                    .depth = 0.79 - 0.18 * layer,
                    .phase = phase + 0.16 * layer,
                    .rough = 0.11,
                    .slope = dip,
                    .tone = between(r, 0.78, 1.08),
                });
            }
        },
        .basalt_columns => {
            for (0..7) |i| {
                const a = phase + (tau / 6.0) * @as(f32, @floatFromInt(i));
                const distance: f32 = if (i == 0) 0 else 0.585;
                const rise = if (i == 0) between(r, 1.86, 2.08) else 1.18 + 0.45 * @sin(a) + between(r, -0.22, 0.22);
                column(sink, r, 6, &basalt, .{
                    .part = .basalt,
                    .root = v(distance * @cos(a), -0.08, distance * @sin(a)),
                    .axis = v(0.055 * rise, rise, 0),
                    .width = 0.35,
                    .depth = 0.35,
                    .phase = phase + tau / 12.0,
                    .rough = 0.035,
                    .slope = between(r, -0.07, 0.07),
                    .tone = between(r, 0.82, 1.14),
                });
            }
        },
        .crystal_growth => {
            for (0..9) |i| {
                const a = calc.goldenTurn(phase, i);
                const spread = @as(f32, @floatFromInt(i)) / 8;
                const radius = between(r, 0.14, 0.19) - 0.076 * spread;
                const reach = 0.1 + 0.18 * spread;
                column(sink, r, 6, &prism, .{
                    .part = .prism,
                    .root = v(0.29 * spread * @cos(a), -0.09, 0.29 * spread * @sin(a)),
                    .axis = v(reach * @cos(a), between(r, 0.86, 1.15) - 0.56 * spread, reach * @sin(a)),
                    .width = radius,
                    .depth = radius,
                    .phase = a,
                    .tone = between(r, 0.76, 1.13),
                });
            }
        },
        .floor_crystals, .wall_crystals => {
            const wall = kind == .wall_crystals;
            for (0..16) |i| {
                const x = if (i < 11) @as(f32, @floatFromInt(i)) * 0.128 - 0.64 else between(r, -0.34, 0.34);
                const z = 0.145 * @sin(phase + 4 * x) + between(r, -0.12, 0.12);
                const size = 1 - @abs(x);
                const radius = between(r, 0.065, 0.155) * (0.35 + size);
                const rise = between(r, 0.1, 0.34) * size;
                const lean = between(r, -0.22, 0.22) * size;
                column(sink, r, 5, &prism, .{
                    .part = if (wall) .wall_shard else .floor_shard,
                    .root = v(x, -0.12, z),
                    .axis = v(x * 0.1 + lean, 0.14 + (if (wall) rise else rise * 0.58), if (wall) -rise * 0.75 else lean),
                    .width = radius,
                    .depth = radius * 0.68,
                    .phase = calc.goldenTurn(phase, i),
                    .tone = between(r, 0.74, 1.12),
                });
            }
        },
        else => unreachable,
    }
}
