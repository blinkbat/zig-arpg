const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const calc = @import("calc.zig");
const tint = @import("paper.zig").tint;
const wardrobe = @import("wardrobe.zig");
const Part = wardrobe.Part;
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
    hue: f32 = 0,
    peak: [2]f32 = .{ 0, 0 },

    fn point(s: Shape, x: f32, y: f32, z: f32) V {
        const p = s.root.add(s.axis.scale(y)).add(v(x * s.width, x * s.slope, z * s.depth));
        return if (s.part == .wall_shard) v(p.x, wall_height - p.z, p.y) else p;
    }
};

const Ring = struct { y: f32, radius: f32 };

fn turned(color: rl.Color, degrees: f32) rl.Color {
    if (degrees == 0) return color;
    const hsv = rl.colorToHSV(color);
    return rl.colorFromHSV(@mod(hsv.x + degrees, 360), hsv.y, hsv.z);
}

fn column(sink: anytype, r: std.Random, comptime sides: usize, rings: []const Ring, s: Shape) void {
    var rim: [sides]V = undefined;
    var directions: [sides]V = undefined;
    for (&directions, 0..) |*dir, i| {
        const angle = s.phase + (tau / @as(f32, @floatFromInt(sides))) * @as(f32, @floatFromInt(i));
        const radius = 1 + between(r, -s.rough, s.rough);
        dir.* = v(@cos(angle) * radius, 0, @sin(angle) * radius);
    }
    const color = turned(tint(s.part.color(), s.tone), s.hue);
    const base = s.point(0, rings[0].y, 0);
    const peak = s.point(s.peak[0], 1, s.peak[1]);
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

pub const Basalt = enum { basalt_columns, basalt_column, basalt_trio, basalt_row, basalt_stubs };

pub fn basaltOf(kind: Kind) ?Basalt {
    return placement.sameTag(Basalt, kind);
}

// Every basalt piece is cut from one hexagonal grid, so pieces at matching turns and scales lock together.
const hex_pitch: f32 = 0.585;
const hex_radius: f32 = 0.35;
const hex_rise: f32 = @sqrt(3.0) / 2.0;

fn hexCells(piece: Basalt) []const [2]f32 {
    return switch (piece) {
        .basalt_columns, .basalt_stubs => &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 0, 1 }, .{ -1, 1 }, .{ -1, 0 }, .{ 0, -1 }, .{ 1, -1 } },
        .basalt_column => &.{.{ 0, 0 }},
        .basalt_trio => &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 0, 1 } },
        .basalt_row => &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 2, 0 }, .{ 3, 0 } },
    };
}

fn hexPoint(cell: [2]f32) V {
    return v(hex_pitch * (cell[0] + 0.5 * cell[1]), 0, hex_pitch * hex_rise * cell[1]);
}

const Relief = struct { mid: f32, crest: f32 = 0, swell: f32 = 0, noise: f32 };

fn reliefOf(piece: Basalt) Relief {
    return switch (piece) {
        .basalt_columns => .{ .mid = 1.18, .crest = 0.79, .swell = 0.45, .noise = 0.12 },
        .basalt_column => .{ .mid = 1.5, .noise = 0.3 },
        .basalt_trio => .{ .mid = 1.3, .swell = 0.5, .noise = 0.15 },
        .basalt_row => .{ .mid = 1.35, .swell = 0.2, .noise = 0.25 },
        .basalt_stubs => .{ .mid = 0.42, .swell = 0.1, .noise = 0.14 },
    };
}

fn basaltPiece(sink: anytype, r: std.Random, part: Part, piece: Basalt, phase: f32) void {
    const cells = hexCells(piece);
    const relief = reliefOf(piece);
    var middle = v(0, 0, 0);
    for (cells) |cell| middle = middle.add(hexPoint(cell).scale(1 / @as(f32, @floatFromInt(cells.len))));
    for (cells, 0..) |cell, i| {
        const at = hexPoint(cell).subtract(middle);
        const swell = relief.swell * (at.x * @cos(phase) + at.z * @sin(phase)) / hex_pitch;
        const crest = if (i == 0) relief.crest else 0;
        column(sink, r, 6, &basalt, .{
            .part = part,
            .root = v(at.x, -0.08, at.z),
            .axis = v(0, relief.mid + crest + swell + between(r, -relief.noise, relief.noise), 0),
            .width = hex_radius,
            .depth = hex_radius,
            .phase = tau / 12.0,
            .slope = between(r, -0.07, 0.07),
            .tone = between(r, 0.82, 1.14),
        });
    }
}

pub const Crystal = enum { crystal_spire, crystal_crown, crystal_cluster, crystal_ridge };

pub fn crystalOf(kind: Kind) ?Crystal {
    return placement.sameTag(Crystal, kind);
}

fn spar(sink: anytype, r: std.Random, part: Part, root: V, axis: V, radius: f32) void {
    const point = @min(0.45, radius * between(r, 1.2, 2.3) / axis.length());
    column(sink, r, 6, &.{ .{ .y = 0, .radius = 1 }, .{ .y = 1 - point, .radius = between(r, 0.84, 0.98) } }, .{
        .part = part,
        .root = root,
        .axis = axis,
        .width = radius,
        .depth = radius * between(r, 0.74, 1),
        .phase = r.float(f32) * tau,
        .tone = between(r, 0.74, 1.12),
        .hue = between(r, -13, 13),
        .peak = .{ between(r, -0.42, 0.42), between(r, -0.42, 0.42) },
    });
}

fn outward(a: f32, distance: f32, y: f32) V {
    return v(distance * @cos(a), y, distance * @sin(a));
}

const crystal_root: f32 = -0.12;

fn crystalPiece(sink: anytype, r: std.Random, part: Part, piece: Crystal, phase: f32) void {
    switch (piece) {
        .crystal_spire => {
            const lean = between(r, 0.08, 0.34);
            spar(sink, r, part, v(0, crystal_root, 0), outward(phase, lean, between(r, 2.55, 3.15)), between(r, 0.29, 0.37));
            const partners = r.intRangeAtMost(usize, 0, 2);
            for (0..partners) |i| {
                const a = calc.goldenTurn(phase + between(r, 1.6, 2.6), i);
                spar(sink, r, part, outward(a, between(r, 0.2, 0.3), crystal_root), outward(a, between(r, 0.12, 0.42), between(r, 1.1, 2.1)), between(r, 0.17, 0.26));
            }
            for (0..r.intRangeAtMost(usize, 4, 7)) |i| {
                const a = calc.goldenTurn(phase + 0.7, i);
                spar(sink, r, part, outward(a, between(r, 0.27, 0.41), crystal_root), outward(a, between(r, 0.1, 0.34), between(r, 0.36, 0.92)), between(r, 0.08, 0.15));
            }
        },
        .crystal_crown => {
            const count = r.intRangeAtMost(usize, 5, 8);
            for (0..count) |i| {
                const a = calc.goldenTurn(phase, i);
                const spread = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(count - 1));
                spar(sink, r, part, outward(a, 0.12 + 0.4 * spread, crystal_root), outward(a, between(r, 0.12, 0.3) + 0.5 * spread, between(r, 1.75, 2.15) - 0.85 * spread), between(r, 0.23, 0.33) - 0.07 * spread);
            }
            for (0..r.intRangeAtMost(usize, 5, 9)) |i| {
                const a = calc.goldenTurn(phase + 1.1, i);
                spar(sink, r, part, outward(a, between(r, 0.52, 0.73), crystal_root), outward(a, between(r, 0.08, 0.3), between(r, 0.32, 0.7)), between(r, 0.08, 0.15));
            }
        },
        .crystal_cluster => {
            const count = r.intRangeAtMost(usize, 6, 10);
            for (0..count) |i| {
                const a = calc.goldenTurn(phase, i);
                const spread = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(count - 1));
                const lopsided = 1 + 0.28 * spread * @cos(a - phase);
                spar(sink, r, part, outward(a, 0.4 * spread, crystal_root), outward(a, 0.06 + between(r, 0.1, 0.3) * spread, (between(r, 0.95, 1.25) - 0.62 * spread) * lopsided), between(r, 0.15, 0.21) - 0.07 * spread);
            }
        },
        .crystal_ridge => {
            const count = r.intRangeAtMost(usize, 8, 12);
            const summit = between(r, -0.7, 0.7);
            const bow = between(r, -0.16, 0.16);
            for (0..count) |i| {
                const along = 2 * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(count - 1)) - 1;
                const fall = @abs(along - summit) / (1 + @abs(summit));
                const side: f32 = if (i % 2 == 0) 1 else -1;
                const z = bow * (1 - 2 * along * along) + side * between(r, 0.03, 0.14);
                spar(sink, r, part, v(1.12 * along, crystal_root, z), v(between(r, 0.05, 0.4) * (along - summit), std.math.lerp(1.62, 0.55, fall) * between(r, 0.8, 1.1), side * between(r, 0.02, 0.24)), std.math.lerp(0.26, 0.13, fall) * between(r, 0.86, 1.14));
            }
        },
    }
}

pub fn build(kind: Kind, r: std.Random, sink: anytype) void {
    const phase = r.float(f32) * tau;
    const part = wardrobe.Model.mainPart(kind);
    if (basaltOf(kind)) |piece| return basaltPiece(sink, r, part, piece, phase);
    if (crystalOf(kind)) |piece| return crystalPiece(sink, r, part, piece, phase);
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
                    .part = part,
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
                    .part = part,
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
        .crystal_growth => {
            for (0..9) |i| {
                const a = calc.goldenTurn(phase, i);
                const spread = @as(f32, @floatFromInt(i)) / 8;
                const radius = between(r, 0.14, 0.19) - 0.076 * spread;
                const reach = 0.1 + 0.18 * spread;
                column(sink, r, 6, &prism, .{
                    .part = part,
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
                    .part = part,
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

const Recorder = struct {
    points: std.BoundedArray(V, 4096) = .{},
    colors: std.BoundedArray(rl.Color, 4096) = .{},

    pub fn face(s: *Recorder, _: Part, a: V, b: V, c: V, color: rl.Color) void {
        s.points.appendSliceAssumeCapacity(&.{ a, b, c });
        s.colors.appendAssumeCapacity(color);
    }

    fn of(kind: Kind, seed: u64) Recorder {
        var out = Recorder{};
        @import("scenery.zig").build(kind, seed, false, .{}, &out);
        return out;
    }
};

test "every basalt piece keeps its plan on the shared hexagonal grid whatever its seed" {
    try std.testing.expect(hex_radius * hex_rise >= hex_pitch / 2);
    for (std.enums.values(Basalt)) |piece| {
        const kind = placement.sameTag(Kind, piece).?;
        const first = Recorder.of(kind, 0);
        const foot = first.points.get(0);
        for (hexCells(piece), 0..) |cell, i| {
            const base = first.points.get(i * first.points.len / hexCells(piece).len);
            const step = hexPoint(cell).subtract(hexPoint(hexCells(piece)[0]));
            try std.testing.expectApproxEqAbs(step.x, base.x - foot.x, 0.0001);
            try std.testing.expectApproxEqAbs(step.z, base.z - foot.z, 0.0001);
        }
        for (1..16) |seed| {
            const other = Recorder.of(kind, seed);
            try std.testing.expectEqual(first.points.len, other.points.len);
            for (first.points.constSlice(), other.points.constSlice()) |a, b| {
                try std.testing.expectApproxEqAbs(a.x, b.x, 0.0001);
                try std.testing.expectApproxEqAbs(a.z, b.z, 0.0001);
            }
        }
    }
}

test "crystal props block the way and change layout, height and hue with the seed" {
    for (std.enums.values(Crystal)) |piece| {
        const kind = placement.sameTag(Kind, piece).?;
        try std.testing.expect(kind.prop());
        var counts = std.AutoHashMap(usize, void).init(std.testing.allocator);
        defer counts.deinit();
        var low = std.math.inf(f32);
        var high: f32 = 0;
        for (0..32) |seed| {
            const crystal = Recorder.of(kind, seed);
            try counts.put(crystal.points.len, {});
            var top: f32 = 0;
            for (crystal.points.constSlice()) |p| top = @max(top, p.y);
            low = @min(low, top);
            high = @max(high, top);
            var cool: f32 = 360;
            var warm: f32 = 0;
            for (crystal.colors.constSlice()) |c| {
                const hue = rl.colorToHSV(c).x;
                cool = @min(cool, hue);
                warm = @max(warm, hue);
            }
            try std.testing.expect(warm - cool > 8);
        }
        try std.testing.expect(counts.count() > 2);
        try std.testing.expect(high > 1.08 * low);
    }
}
