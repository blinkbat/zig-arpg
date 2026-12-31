const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const calc = @import("calc.zig");
const camp = @import("camp.zig");
const gen = @import("generation.zig");
const paper = @import("paper.zig");
const scenery = @import("scenery.zig");
const Figure = @import("creature_figure.zig").Figure;
const lerp = std.math.lerp;
const tau = std.math.tau;

pub const solid = scenery.Solid{ .half = 0.13, .height = 0.95 };
pub const extents = scenery.Extents{ .height = 1.7, .reach = 0.85 };
const points = 7;
const Ring = [points]V;

pub fn build(seed: u64, recipe: gen.SmallSnag, sink: anytype) void {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    dress(.{ .map = .{ .frame = paper.Frame.turned(calc.zero, 0, 0, 0), .seed = camp.saltOf(seed, recipe) }, .mesh = mesh.start(), .shadow_opacity = 1 }, recipe);
    mesh.feed(sink);
}

const Trunk = struct {
    centers: [heights.len]V,

    const heights = [_]f32{ -0.05, 0.1, 0.38, 0.7, 1.0, 1.2 };
    const girths = [heights.len]f32{ 0.2, 0.15, 0.125, 0.115, 0.095, 0.08 };

    fn of(p: Figure, r: gen.SmallSnag) Trunk {
        const way = tau * p.map.noise(1);
        const sway: f32 = switch (r.trunk) {
            .twisted => 0.085,
            .straight => 0.015,
            .leaning => 0.03,
        };
        const slant: f32 = if (r.trunk == .leaning) 0.3 else 0.03;
        var t: Trunk = undefined;
        for (heights, &t.centers, 0..) |y, *at, i| {
            const rise = @max(0, y) / heights[heights.len - 1];
            const bend = way + 1.9 * calc.number(i);
            at.* = v(sway * rise * @cos(bend) + slant * rise * @cos(way), y, sway * rise * @sin(bend) + slant * rise * @sin(way));
        }
        return t;
    }

    fn slice(t: Trunk, y: f32) struct { center: V, radius: f32 } {
        for (0..heights.len - 1) |i| if (y <= heights[i + 1]) {
            const u = (y - heights[i]) / (heights[i + 1] - heights[i]);
            return .{ .center = t.centers[i].lerp(t.centers[i + 1], u), .radius = lerp(girths[i], girths[i + 1], u) };
        };
        unreachable;
    }

    fn ring(t: Trunk, p: Figure, i: usize) Ring {
        var out = paper.ringFrom(points, t.centers[i], girths[i], girths[i], 0.22 * calc.number(i));
        for (&out, 0..) |*point, k| point.* = t.centers[i].lerp(point.*, p.map.worn(10 + points * i + k, 0.34));
        return out;
    }
};

fn dress(p: Figure, r: gen.SmallSnag) void {
    const wood = camp.ink(p, .small_snag_wood);
    const trunk = Trunk.of(p, r);
    var last = trunk.ring(p, 0);
    for (1..Trunk.heights.len) |i| {
        const next = trunk.ring(p, i);
        for (0..points) |k| {
            const j = (k + 1) % points;
            wood.quad(last[k], last[j], next[j], next[k], (if (i == 1) @as(f32, 0.86) else 1) * p.map.worn(60 + points * i + k, 0.3));
        }
        last = next;
    }
    crown(p, r, last, trunk.centers[Trunk.heights.len - 1]);
    roots(p, r);
    const count: usize = switch (r.limbs) {
        .jagged => 3,
        .reaching => 4,
        .drooping => 3,
    };
    for (0..count) |i| limb(p, r, trunk, i);
}

fn crown(p: Figure, r: gen.SmallSnag, rim: Ring, center: V) void {
    const wood = camp.ink(p, .small_snag_wood);
    const pale = camp.ink(p, .small_snag_heartwood);
    var peaks: Ring = undefined;
    for (rim, &peaks, 0..) |from, *to, i| {
        const rise: f32 = switch (r.crown) {
            .split => if (i % 4 < 2) 0.2 + 0.13 * p.map.noise(120 + i) else 0.02,
            .splintered => if (i % 2 == 0) 0.12 + 0.1 * p.map.noise(120 + i) else 0.03,
            .single_spike => if (i < 2) 0.36 - 0.1 * calc.number(i) else 0.03 + 0.05 * p.map.noise(120 + i),
        };
        to.* = from.lerp(center, 0.16).add(v(0, rise, 0));
    }
    const heart = center.add(v(0, -0.02, 0));
    for (0..points) |i| {
        const j = (i + 1) % points;
        wood.quad(rim[i], rim[j], peaks[j], peaks[i], p.map.worn(130 + i, 0.26));
        pale.tri(peaks[i], peaks[j], heart, p.map.worn(140 + i, 0.24));
    }
}

fn roots(p: Figure, r: gen.SmallSnag) void {
    const wood = camp.ink(p, .small_snag_wood);
    const count: usize = 5;
    const reach: f32, const rise: f32 = switch (r.roots) {
        .natural => .{ 0.4, 0.16 },
        .buttressed => .{ 0.34, 0.32 },
        .shallow => .{ 0.5, 0.09 },
    };
    for (0..count) |i| {
        const a = tau * (calc.number(i) + 0.6 * p.map.noise(150 + i)) / calc.number(count);
        const out = v(@cos(a), 0, @sin(a));
        const side = v(-out.z, 0, out.x);
        const long = reach * (0.8 + 0.45 * p.map.noise(160 + i));
        const ridge = out.scale(0.09).add(v(0, rise, 0));
        const knuckle = out.scale(0.55 * long).add(v(0, 0.4 * rise, 0)).add(side.scale(0.05 * (p.map.noise(170 + i) - 0.5)));
        const tip = out.scale(long).add(side.scale(0.12 * (p.map.noise(175 + i) - 0.5))).add(v(0, -0.03, 0));
        for ([_]f32{ -1, 1 }) |s| {
            const heel = out.scale(0.06).add(side.scale(0.1 * s)).add(v(0, -0.03, 0));
            const flank = out.scale(0.5 * long).add(side.scale(0.062 * s)).add(v(0, -0.03, 0));
            const shade = (if (s > 0) @as(f32, 1) else 0.84) * p.map.worn(180 + i, 0.24);
            wood.quad(heel, flank, knuckle, ridge, shade);
            wood.tri(flank, tip, knuckle, 1.06 * shade);
        }
    }
}

fn limb(p: Figure, r: gen.SmallSnag, trunk: Trunk, i: usize) void {
    const wood = camp.ink(p, .small_snag_wood);
    const pale = camp.ink(p, .small_snag_heartwood);
    const root = trunk.slice(0.5 + 0.17 * calc.number(i) + 0.08 * p.map.noise(190 + i));
    const a = calc.goldenTurn(tau * p.map.noise(200), i);
    const out = v(@cos(a), 0, @sin(a));
    const lift: [2]f32, const long: f32 = switch (r.limbs) {
        .jagged => .{ .{ 0.35, 0.95 }, 0.42 },
        .reaching => .{ .{ 0.6, 0.45 }, 0.55 },
        .drooping => .{ .{ 0.25, -0.5 }, 0.5 },
    };
    const span = long * (0.7 + 0.4 * p.map.noise(210 + i));
    const from = root.center.add(out.scale(0.5 * root.radius));
    const elbow = from.add(out.scale(0.5 * span)).add(v(0, 0.5 * span * lift[0], 0));
    const veer = calc.leftXZ(out).scale(0.32 * span * (p.map.noise(220 + i) - 0.5));
    const tip = elbow.add(out.scale(0.42 * span)).add(veer).add(v(0, 0.5 * span * lift[1], 0));
    wood.tube(5, from, elbow, 0.052, 0.038, p.map.worn(230 + i, 0.24));
    wood.tube(5, elbow, tip, 0.038, 0.024, p.map.worn(240 + i, 0.24));
    pale.spike(5, tip, tip.add(tip.subtract(elbow).normalize().scale(0.06)), 0.024, 1);
}

test "a small snag stands on the ground inside its extents and holds its solid box" {
    for (gen.rows(.small_snag), 0..) |_, field| {
        var recipes = gen.Recipes{};
        for (0..12) |seed| {
            var bounds = scenery.Bounds{};
            build(seed, recipes.small_snag, &bounds);
            try std.testing.expect(bounds.faces <= 320);
            try std.testing.expect(bounds.lo.y >= -0.06 and bounds.lo.y <= 0);
            try std.testing.expect(bounds.hi.y >= solid.height and bounds.hi.y <= extents.height and bounds.reach <= extents.reach);
            recipes.step(.small_snag, field, true);
        }
    }
}
