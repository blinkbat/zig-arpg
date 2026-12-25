const std = @import("std");
const map_placement = @import("placement.zig");
const rl = @import("raylib");
const Kind = map_placement.Kind;
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const Part = wardrobe.Part;
const paper = @import("paper.zig");
const tint = paper.tint;
const scenery = @import("scenery.zig");
const stand = scenery.stand;
const calc = @import("calc.zig");
const between = calc.between;
const V = rl.Vector3;
const v = V.init;
const tau = std.math.tau;
pub const cluster_spread: f32 = 0.49;
pub const puffball_spread: f32 = 0.42;

pub const Cap = struct {
    stalk: f32,
    radius: f32,
    dome: f32,
    stem: f32,
    sweep: f32,
    shoulder: f32,
    color: u24,
};

pub const Species = enum { broadcap, bellcap, tablecap, mushroom_cluster, puffballs, shelf_fungus };

pub fn species(kind: Kind) ?Species {
    return switch (kind) {
        inline else => |k| if (@hasField(Species, @tagName(k))) @field(Species, @tagName(k)) else null,
    };
}

fn landmark(s: Species) ?Cap {
    return switch (s) {
        .broadcap => .{ .stalk = 1.47, .radius = 0.93, .dome = 0.40, .stem = 0.18, .sweep = 0.15, .shoulder = 0.62, .color = 0xa46046 },
        .bellcap => .{ .stalk = 2.44, .radius = 0.65, .dome = 0.69, .stem = 0.15, .sweep = 0.34, .shoulder = 0.51, .color = 0x83748d },
        .tablecap => .{ .stalk = 1.29, .radius = 1.29, .dome = 0.22, .stem = 0.25, .sweep = 0.10, .shoulder = 0.72, .color = 0xad854e },
        .mushroom_cluster, .puffballs, .shelf_fungus => null,
    };
}

pub fn grows(kind: Kind) bool {
    return species(kind) != null;
}

pub fn foot(kind: Kind) ?scenery.Solid {
    const spec = landmark(species(kind) orelse return null) orelse return null;
    return .{ .half = spec.stem * 1.1, .height = spec.stalk - spec.dome * 0.32 };
}

pub fn extents(kind: Kind) scenery.Extents {
    const s = species(kind).?;
    if (landmark(s)) |spec| return .{
        .height = spec.stalk * 1.10 + spec.dome * 1.58,
        .reach = @max(1.10 * (spec.sweep + spec.radius * 1.36), spec.radius * 1.40),
    };
    return switch (s) {
        .mushroom_cluster => .{ .height = 1.07, .reach = 0.98 },
        .puffballs => .{ .height = 0.52, .reach = 0.82 },
        .shelf_fungus => .{ .height = 0.86, .reach = 0.79 },
        .broadcap, .bellcap, .tablecap => unreachable,
    };
}

pub const Parts = struct {
    cap: Part,
    gills: ?Part,
    stalk: ?Part,

    fn of(comptime kind: Kind) Parts {
        var cap: ?Part = null;
        var gills: ?Part = null;
        var stalk: ?Part = null;
        for (wardrobe.Model.of(kind).parts()) |part| switch (part.savedPart()) {
            .fungus_cap => cap = part,
            .fungus_gills => gills = part,
            .fungus_stalk => stalk = part,
            else => @compileError("Unexpected mushroom part " ++ @tagName(part)),
        };
        if ((stalk == null) != (kind == .puffballs) or (gills == null) != (kind == .puffballs))
            @compileError("Inconsistent mushroom parts for " ++ @tagName(kind));
        return .{ .cap = cap.?, .gills = gills, .stalk = stalk };
    }
};

pub fn build(kind: Kind, seed: u64, recipes: gen.Recipes, sink: anytype) void {
    const s = species(kind).?;
    const style: gen.Mushroom, const parts: Parts = switch (s) {
        inline .broadcap, .bellcap, .tablecap, .mushroom_cluster, .shelf_fungus => |k| .{ @field(recipes, @tagName(k)), comptime Parts.of(@field(Kind, @tagName(k))) },
        .puffballs => .{ .{}, comptime Parts.of(.puffballs) },
    };
    const puffs = recipes.puffballs;
    const variation = if (kind == .puffballs) puffs.seed_variation else style.seed_variation;
    var prng = std.Random.DefaultPrng.init(seed ^ variation);
    const r = prng.random();
    const yaw = r.float(f32) * tau;
    if (landmark(s)) |spec| {
        stalked(sink, r, parts, style, v(0, 0, 0), yaw, spec, between(r, 0.91, 1.09));
        const angle = yaw + between(r, 1.8, 2.7);
        stalked(sink, r, parts, style, around(angle, spec.radius * 0.75), angle, spec, between(r, 0.26, 0.40));
        return;
    }
    switch (s) {
        .mushroom_cluster => {
            const spec = Cap{ .stalk = 0.63, .radius = 0.28, .dome = 0.19, .stem = 0.047, .sweep = 0.09, .shoulder = 0.57, .color = 0xb39463 };
            for ([_]f32{ 1.0, 0.75, 0.60, 0.37, 0.47 }, 0..) |size, i| {
                const angle = calc.goldenTurn(yaw, i) + between(r, -0.3, 0.3);
                const d = if (i == 0) 0 else between(r, 0.24, cluster_spread);
                var shape = spec;
                shape.color = if (i % 3 == 0) 0x9e7749 else spec.color;
                stalked(sink, r, parts, style, around(angle, d), angle, shape, size * between(r, 0.84, 1.12));
            }
        },
        .puffballs => {
            const spacing: f32 = switch (puffs.spacing) {
                .tight => 0.74,
                .natural => 1,
                .loose => 1.30,
            };
            const scale: f32 = switch (puffs.size) {
                .small => 0.76,
                .medium => 1,
                .large => 1.2,
            };
            const stretch: f32 = switch (puffs.shape) {
                .squat => 0.7,
                .round => 1,
                .tall => 1.30,
            };
            for ([_]f32{ 0.19, 0.15, 0.10, 0.13, 0.075, 0.086 }, 0..) |size, i| {
                const angle = calc.goldenTurn(yaw, i) + between(r, -0.3, 0.3);
                const root = around(angle, if (i == 0) 0 else between(r, 0.22, puffball_spread) * spacing);
                const radius = size * between(r, 0.88, 1.12) * scale;
                stand(sink, root);
                crown(sink, r, parts, style, root.add(v(0, radius * 0.64 * stretch, 0)), angle, radius, radius * 0.89 * stretch, 0.72, 1, if (i == 0) 0xb8a17f else 0xd1bd96);
            }
        },
        .shelf_fungus => {
            stand(sink, v(0, 0, 0));
            stem(sink, r, parts.stalk.?, style, v(0, 0, 0), v(0.04, 0.78, 0.02), yaw, 0.18, 0x634638);
            for ([_]f32{ 0.22, 0.35, 0.51, 0.65 }, 0..) |height, i| {
                const angle = yaw + @as(f32, @floatFromInt(i)) * 1.9 + between(r, -0.24, 0.24);
                const radius = between(r, 0.27, 0.34) - height * 0.10;
                const center = around(angle, radius * 0.72).add(v(0, height, 0));
                crown(sink, r, parts, style, center, angle, radius, radius * 0.32, 0.63, 1.26, if (i % 2 == 0) 0xa67548 else 0x8c573a);
            }
        },
        .broadcap, .bellcap, .tablecap => unreachable,
    }
}

fn around(angle: f32, distance: f32) V {
    return paper.circlePoint(v(0, 0, 0), distance, angle);
}

pub fn stalked(sink: anytype, r: std.Random, parts: Parts, style: gen.Mushroom, root: V, yaw: f32, spec: Cap, scale: f32) void {
    stand(sink, root);
    const head = root.add(around(yaw, spec.sweep * scale)).add(v(0, spec.stalk * scale, 0));
    const dome = spec.dome * scale * between(r, 0.88, 1.08);
    const stalk = parts.stalk.?;
    stem(sink, r, stalk, style, root, head, yaw, spec.stem * scale, stalk.pigment());
    crown(sink, r, parts, style, head, yaw, spec.radius * scale * between(r, 0.94, 1.05), dome, spec.shoulder, 1, spec.color);
}

const sides = 12;
const Ring = [sides]V;
const Sectors = [sides]V;

fn sectors(r: std.Random, yaw: f32, stretch: f32) Sectors {
    var result: Sectors = undefined;
    const forward = around(yaw, 1);
    const across = around(yaw + std.math.pi / 2.0, 1);
    for (&result, 0..) |*point, i| {
        const angle = tau * (@as(f32, @floatFromInt(i)) + between(r, -0.15, 0.15)) / sides;
        const bulge = between(r, 0.92, 1.05);
        point.* = forward.scale(@cos(angle) * bulge).add(across.scale(@sin(angle) * bulge * stretch));
        point.y = between(r, -0.12, 0.12);
    }
    return result;
}

fn ring(points: Sectors, center: V, radius: f32, ripple: f32) Ring {
    var result: Ring = undefined;
    for (&result, points) |*point, edge| point.* = center.add(v(edge.x * radius, edge.y * ripple, edge.z * radius));
    return result;
}

fn stem(sink: anytype, r: std.Random, part: Part, style: gen.Mushroom, root: V, head: V, yaw: f32, radius: f32, color: u24) void {
    const points = sectors(r, yaw, 0.96);
    const rise = head.subtract(root);
    const sole = root.add(v(0, -0.055, 0));
    const heel = ring(points, sole, radius * 1.38, 0);
    const ankle = ring(points, root.add(v(0, rise.y * 0.18, 0)), radius, radius * 0.3);
    const thickness: f32 = switch (style.stem_shape) {
        .slender => 0.51,
        .natural => 0.73,
        .stout => 1.14,
    };
    const middle = switch (style.stem_bend) {
        .straight => rise.scale(0.65),
        .natural => v(rise.x * 0.38, rise.y * 0.65, rise.z * 0.38),
        .bowed => rise.scale(0.65).add(around(yaw + std.math.pi / 2.0, rise.y * 0.095)),
    };
    const waist = ring(points, root.add(middle), radius * thickness, radius);
    const neck = ring(points, head, radius * (0.24 + thickness), 0);
    const skin = wardrobe.hexColor(color, 255);
    band(sink, r, part, tint(skin, 0.68), heel, ankle, false);
    band(sink, r, part, skin, ankle, waist, false);
    band(sink, r, part, tint(skin, 1.07), waist, neck, false);
    fan(sink, r, part, skin, neck, head, true);
    fan(sink, r, part, skin, heel, sole, false);
}

fn crown(sink: anytype, r: std.Random, parts: Parts, style: gen.Mushroom, center: V, yaw: f32, base_radius: f32, base_dome: f32, base_shoulder: f32, stretch: f32, color: u24) void {
    const points = sectors(r, yaw + 0.2, stretch);
    const width: f32 = switch (style.cap_width) {
        .narrow => 0.78,
        .medium => 1,
        .wide => 1.21,
    };
    const height: f32, const shoulder: f32 = switch (style.cap_shape) {
        .flat => .{ 0.55, 0.84 },
        .natural => .{ 1, base_shoulder },
        .domed => .{ 1.20, 0.69 },
        .pointed => .{ 1.33, 0.29 },
    };
    const radius = base_radius * width;
    const dome = base_dome * height;
    const gilled = parts.gills != null;
    const skirt: f32 = if (gilled) switch (style.gill_depth) {
        .shallow => 0.18,
        .medium => 0.36,
        .deep => 0.61,
    } else 0.92;
    const underside = center.add(v(0, -base_dome * skirt, 0));
    const inner = ring(points, underside.add(v(0, dome * 0.1, 0)), radius * (if (gilled) @as(f32, 0.24) else 0.68), dome * 0.55);
    const rim = ring(points, center, radius, dome);
    const lip = ring(points, center.add(v(0, dome * 0.23, 0)), radius * 0.98, dome);
    const slope = ring(points, center.add(around(yaw, radius * 0.08)).add(v(0, dome * 0.82, 0)), radius * shoulder, dome * 0.45);
    const peak = center.add(around(yaw, radius * 0.18)).add(v(0, dome, 0));
    const skin = wardrobe.hexColor(color, 255);
    const lining = parts.gills orelse parts.cap;
    const pale = if (gilled) lining.color() else skin;
    fan(sink, r, lining, tint(pale, 0.71), inner, underside, false);
    band(sink, r, lining, tint(pale, 0.83), inner, rim, gilled);
    band(sink, r, lining, pale, rim, lip, false);
    band(sink, r, parts.cap, tint(skin, 0.89), lip, slope, false);
    fan(sink, r, parts.cap, tint(skin, 1.07), slope, peak, true);
}

fn band(sink: anytype, r: std.Random, part: Part, color: rl.Color, low: Ring, high: Ring, gills: bool) void {
    for (0..sides) |i| {
        const j = (i + 1) % sides;
        const shade = tint(color, between(r, 0.88, 1.10));
        sink.face(part, low[i], low[j], high[j], shade);
        sink.face(part, low[i], high[j], high[i], if (gills) tint(shade, 0.72) else shade);
    }
}

fn fan(sink: anytype, r: std.Random, part: Part, color: rl.Color, edge: Ring, pivot: V, top: bool) void {
    for (0..sides) |i| {
        const a = edge[i];
        const b = edge[(i + 1) % sides];
        sink.face(part, pivot, if (top) a else b, if (top) b else a, tint(color, between(r, 0.92, 1.10)));
    }
}

test "mushroom silhouettes stay within placement bounds across seeds" {
    const Measure = struct {
        height: f32 = 0,
        reach: f32 = 0,
        min_area: f32 = 1,

        pub fn face(m: *@This(), _: Part, a: V, b: V, c: V, _: rl.Color) void {
            for ([_]V{ a, b, c }) |p| {
                m.height = @max(m.height, p.y);
                m.reach = @max(m.reach, @import("calc.zig").lengthXZ(p));
            }
            const cross = rl.math.vector3CrossProduct(b.subtract(a), c.subtract(a));
            m.min_area = @min(m.min_area, rl.math.vector3Length(cross));
        }
    };
    for (std.enums.values(Kind)) |kind| {
        if (!grows(kind)) continue;
        const limit = extents(kind);
        for (0..128) |seed| {
            var m = Measure{};
            build(kind, seed, .{}, &m);
            errdefer std.debug.print("{s} seed {d}, height {d:.4}/{d:.4}, reach {d:.4}/{d:.4}, smallest facet {d:.8}\n", .{ @tagName(kind), seed, m.height, limit.height, m.reach, limit.reach, m.min_area });
            try std.testing.expect(m.height > limit.height * (if (kind == .puffballs) @as(f32, 0.4) else 0.55) and m.height <= limit.height);
            try std.testing.expect(m.reach <= limit.reach);
            try std.testing.expect(m.min_area > 0.000005);
            const wide = gen.Mushroom{ .cap_shape = .pointed, .cap_width = .wide, .stem_shape = .stout, .stem_bend = .bowed, .gill_depth = .deep };
            var large = Measure{};
            build(kind, seed, .{
                .mushroom_cluster = wide,
                .broadcap = wide,
                .bellcap = wide,
                .tablecap = wide,
                .shelf_fungus = wide,
                .puffballs = .{ .shape = .tall, .size = .large, .spacing = .loose },
            }, &large);
            try std.testing.expect(large.height <= limit.height and large.reach <= limit.reach);
            try std.testing.expect(large.min_area > 0.000005);
        }
    }
}
