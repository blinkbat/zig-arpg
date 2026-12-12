const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const masonry = @import("masonry.zig");
const V = rl.Vector3;
const v = V.init;
const vm = rl.math;
const tau = std.math.tau;

pub const size: f32 = 2.25;
pub const cluster_half: f32 = 0.42 * size;
pub const cluster_height: f32 = 0.7 * size;

const gem_sides = 6;
const gem_waist: f32 = 0.22 * size;
const gem_crown: f32 = 0.56 * size;
const gem_keel: f32 = 0.40 * size;
const hover: f32 = 0.15 * size;
const bob_height: f32 = 0.05 * size;
const bob_rate: f32 = 2.0;
const spin_rate: f32 = 0.42;
const growth_count = 9;
const growth_sides = 5;
const growth_shoulder: f32 = 0.7;
const growth_sink: f32 = 0.03 * size;
const ring_radius = [2]f32{ 0.14 * size, 0.2 * size };
const ring_lean = [2]f32{ 0.5, 0.8 };
const ring_length = [2]f32{ 0.12 * size, 0.22 * size };
const ring_width = [2]f32{ 0.03 * size, 0.05 * size };
const ring_stagger: f32 = 0.3;
const ring_skew: f32 = 0.3;

pub const height = cluster_height + hover + 1.1 * (gem_keel + gem_crown) + bob_height;
// The resting hero's clearance from the cluster's corner.
const seat_clearance: f32 = 0.42;
pub const seat_gap: f32 = cluster_half * std.math.sqrt2 + seat_clearance;
pub const reach: f32 = seat_gap + 0.55;
// How brightly an unattended crystal glows and lights its surroundings, as a share of its kindled glow.
pub const idle_light: f32 = 0.28;
pub const light_reach: f32 = 4.5 * size;
pub const light_power: f32 = 24;
pub const light_color = [3]f32{ 0.22, 0.55, 1.2 };

const dim_body = rl.Color.init(0x2c, 0x55, 0x96, 255);
const lit_body = rl.Color.init(0x86, 0xd6, 0xff, 255);
const dim_core = rl.Color.init(0x3f, 0x6e, 0xb4, 255);
const lit_core = rl.Color.init(0xb4, 0xe8, 0xff, 255);
pub const glow_tint = rl.Color.init(0x7c, 0xc8, 0xff, 255);
const key_light = v(-0.41, 0.80, 0.44);

const Finish = struct {
    // How much the reflected sky lifts a facet, from looking at the ground to looking at the sky.
    ground: f32 = 0.4,
    sky: f32 = 1.3,
    shininess: f32 = 36,
    highlight: f32 = 1.3,
    rim: f32 = 0.45,
    // Opacity of the near faces, from face-on to grazing, and of the far faces seen through them.
    clear: f32 = 0.6,
    grazing: f32 = 0.95,
    inside: f32 = 0.5,
    inside_shade: f32 = 0.4,
};

const finish = Finish{};

const Growth = struct { angle: f32, heading: f32, out: f32, lean: f32, length: f32, width: f32, turn: f32 };

pub const Shape = struct {
    waist: [gem_sides]f32,
    crown: f32,
    keel: f32,
    phase: f32,
    growths: [growth_count]Growth,

    pub fn of(seed: u64) Shape {
        var prng = std.Random.DefaultPrng.init(seed ^ 0x6372797374616c);
        const r = prng.random();
        var s: Shape = undefined;
        for (&s.waist) |*w| w.* = gem_waist * calc.between(r, 0.86, 1.12);
        s.crown = gem_crown * calc.between(r, 0.9, 1.1);
        s.keel = gem_keel * calc.between(r, 0.9, 1.1);
        s.phase = r.float(f32) * tau;
        const start = r.float(f32) * tau;
        for (&s.growths, 0..) |*growth, i| {
            const angle = start + (@as(f32, @floatFromInt(i)) + calc.between(r, -ring_stagger, ring_stagger)) * tau / growth_count;
            growth.* = .{
                .angle = angle,
                .heading = angle + calc.between(r, -ring_skew, ring_skew),
                .out = calc.between(r, ring_radius[0], ring_radius[1]),
                .lean = calc.between(r, ring_lean[0], ring_lean[1]),
                .length = calc.between(r, ring_length[0], ring_length[1]),
                .width = calc.between(r, ring_width[0], ring_width[1]),
                .turn = r.float(f32) * tau,
            };
        }
        return s;
    }
};

pub const Site = struct {
    foot: V,
    turn: masonry.Turn = .{},
    seed: u64 = 0,

    pub fn pose(s: Site, time: f32) Pose {
        const shape = Shape.of(s.seed);
        const lift = cluster_height + hover + shape.keel + bob_height * @sin(time * bob_rate + shape.phase);
        return .{ .site = s, .shape = shape, .center = v(s.foot.x, s.foot.y + lift, s.foot.z), .spin = shape.phase + time * spin_rate };
    }

    fn point(s: Site, a: V) V {
        return (paper.Fixture{ .foot = s.foot, .turn = s.turn }).point(a);
    }
};

pub const Pose = struct { site: Site, shape: Shape, center: V, spin: f32 };

pub const Tri = [3]V;

fn gemPoints(shape: Shape, center: V, spin: f32) struct { waist: [gem_sides]V, crown: V, keel: V } {
    var waist: [gem_sides]V = undefined;
    for (&waist, shape.waist, 0..) |*w, r, i| {
        const a = spin + tau * @as(f32, @floatFromInt(i)) / gem_sides;
        w.* = v(center.x + r * @cos(a), center.y, center.z + r * @sin(a));
    }
    return .{ .waist = waist, .crown = v(center.x, center.y + shape.crown, center.z), .keel = v(center.x, center.y - shape.keel, center.z) };
}

// Each facet wound counter-clockwise from outside, so back-face culling keeps the near side.
pub fn gemFacets(shape: Shape, center: V, spin: f32) [2 * gem_sides]Tri {
    const g = gemPoints(shape, center, spin);
    var out: [2 * gem_sides]Tri = undefined;
    for (0..gem_sides) |i| {
        const j = (i + 1) % gem_sides;
        out[2 * i] = .{ g.waist[j], g.waist[i], g.crown };
        out[2 * i + 1] = .{ g.waist[i], g.waist[j], g.keel };
    }
    return out;
}

fn outward(tri: Tri, inside: V) Tri {
    return if (facesAway(tri, inside) >= 0) tri else .{ tri[0], tri[2], tri[1] };
}

const growth_facets = 3 * growth_sides;

// A pointed prism rising from a level footing just under the ground, squared to its own axis above it.
fn growthFacets(s: Site, growth: Growth) [growth_facets]Tri {
    const base = v(growth.out * @cos(growth.angle), -growth_sink, growth.out * @sin(growth.angle));
    const along = v(@sin(growth.lean) * @cos(growth.heading), @cos(growth.lean), @sin(growth.lean) * @sin(growth.heading));
    const low = paper.ringFrom(growth_sides, base, growth.width, growth.width, growth.turn);
    const shoulder = paper.along(base, along, growth.length * growth_shoulder);
    var high: [growth_sides]V = undefined;
    for (&high, low) |*h, l| {
        const level = vm.vector3Subtract(l, base);
        const square = vm.vector3Normalize(vm.vector3Subtract(level, vm.vector3Scale(along, vm.vector3DotProduct(level, along))));
        h.* = paper.along(shoulder, square, 0.9 * growth.width);
    }
    const tip = s.point(paper.along(base, along, growth.length));
    const inside = s.point(paper.along(base, along, 0.5 * growth.length));
    var out: [growth_facets]Tri = undefined;
    for (0..growth_sides) |i| {
        const j = (i + 1) % growth_sides;
        const a = s.point(low[i]);
        const b = s.point(low[j]);
        const c = s.point(high[j]);
        const d = s.point(high[i]);
        out[3 * i] = outward(.{ a, b, c }, inside);
        out[3 * i + 1] = outward(.{ a, c, d }, inside);
        out[3 * i + 2] = outward(.{ d, c, tip }, inside);
    }
    return out;
}

fn facetNormal(tri: Tri) V {
    return vm.vector3Normalize(vm.vector3CrossProduct(vm.vector3Subtract(tri[1], tri[0]), vm.vector3Subtract(tri[2], tri[0])));
}

fn middle(tri: Tri) V {
    return vm.vector3Scale(vm.vector3Add(vm.vector3Add(tri[0], tri[1]), tri[2]), 1.0 / 3.0);
}

const Side = enum { near, far };

// A mirror-like facet: the sky or ground it reflects toward `eye`, a hard highlight off the key light and a bright rim.
fn facetColor(tri: Tri, dim: rl.Color, lit: rl.Color, glow: f32, opacity: f32, eye: V, side: Side) rl.Color {
    const n = facetNormal(tri);
    const view = vm.vector3Normalize(vm.vector3Subtract(eye, middle(tri)));
    const facing = vm.vector3DotProduct(view, n);
    const mirrored = vm.vector3Subtract(vm.vector3Scale(n, 2 * facing), view);
    const sky = std.math.lerp(finish.ground, finish.sky, calc.ease(mirrored.y, -0.3, 0.5));
    const highlight = finish.highlight * std.math.pow(f32, @max(0, vm.vector3DotProduct(mirrored, vm.vector3Normalize(key_light))), finish.shininess);
    const rim = finish.rim * std.math.pow(f32, 1 - @abs(facing), 3);
    const shade = if (side == .near) sky else finish.inside_shade * sky;
    const sheen = if (side == .near) highlight + rim else 0;
    const alpha = if (side == .near) std.math.lerp(finish.clear, finish.grazing, 1 - @abs(facing)) else finish.inside;
    var c = rl.Color.init(0, 0, 0, calc.toByte(opacity * alpha));
    inline for (.{ "r", "g", "b" }) |ch| {
        const tone = std.math.lerp(calc.fromByte(@field(dim, ch)), calc.fromByte(@field(lit, ch)), glow);
        @field(c, ch) = calc.toByte(@min(1, tone * shade + sheen));
    }
    return c;
}

fn triangles(tris: []const Tri, dim: rl.Color, lit: rl.Color, glow: f32, opacity: f32, eye: V, side: Side) void {
    for (tris) |t| {
        const color = facetColor(t, dim, lit, glow, opacity, eye, side);
        if (color.a != 0) rl.drawTriangle3D(t[0], t[1], t[2], color);
    }
}

// Self-lit see-through facets, far sides first: drawn without the scene's shading, faded by sight and brightened by `glow`.
pub fn drawGem(pose: *const Pose, glow: f32, opacity: f32, eye: V) void {
    if (opacity <= 0) return;
    const gem = gemFacets(pose.shape, pose.center, pose.spin);
    var growth: [growth_count][growth_facets]Tri = undefined;
    for (pose.shape.growths, &growth) |shape, *faces| faces.* = growthFacets(pose.site, shape);
    const lit = shine(glow);
    rl.gl.rlDrawRenderBatchActive();
    rl.gl.rlEnableBackfaceCulling();
    for ([_]Side{ .far, .near }) |side| {
        const cull: rl.gl.rlCullMode = if (side == .far) .rl_cull_face_front else .rl_cull_face_back;
        rl.gl.rlSetCullFace(@intCast(@intFromEnum(cull)));
        triangles(&gem, dim_body, lit_body, lit, opacity, eye, side);
        for (&growth) |*faces| triangles(faces, dim_core, lit_core, lit, opacity, eye, side);
        rl.gl.rlDrawRenderBatchActive();
    }
    rl.gl.rlDisableBackfaceCulling();
}

const mote_count = 9;

pub fn drawHalo(pose: *const Pose, time: f32, glow: f32, opacity: f32) void {
    if (opacity <= 0) return;
    const strength = lightPower(glow, opacity);
    paper.glowShells(pose.center, &.{ 0.42 * size, 0.62 * size, 0.9 * size }, &.{ 0.16, 0.07, 0.03 }, std.math.lerp(0.8, 1.15, shine(glow)), glow_tint, strength);
    const motes = opacity * glow;
    if (motes <= 0) return;
    const phase = pose.shape.phase;
    rising_motes.draw(pose.center, pose.site.foot.y + cluster_height, time * 0.35 + phase, phase + time * 0.8, motes);
}

const rising_motes = paper.Motes{ .count = mote_count, .base_radius = 0.3 * size, .spread = 0.25 * size, .rise = 1.7 * size, .drop = 0.18 * size, .curl = 2.4, .width = 0.022 * size, .shrink = 0.5, .tip = 0.004 * size, .fade_in = 0.15, .color = lit_core };

fn shine(glow: f32) f32 {
    return std.math.lerp(idle_light, 1, glow);
}

pub fn lightPower(glow: f32, opacity: f32) f32 {
    return opacity * shine(glow);
}

fn facesAway(tri: Tri, from: V) f32 {
    return vm.vector3DotProduct(vm.vector3CrossProduct(vm.vector3Subtract(tri[1], tri[0]), vm.vector3Subtract(tri[2], tri[0])), vm.vector3Subtract(middle(tri), from));
}

test "every gem and growth facet winds outward, so culling keeps the near side" {
    for ([_]u64{ 0, 7, 991, 0xdeadbeef }) |seed| for ([_]f32{ 0, 1.3, 47.9 }) |time| {
        const site = Site{ .foot = v(3, 0.5, -2), .turn = .of(37), .seed = seed };
        const pose = site.pose(time);
        for (gemFacets(pose.shape, pose.center, pose.spin)) |tri| try std.testing.expect(facesAway(tri, pose.center) > 0);
        for (pose.shape.growths) |growth| {
            const sides = growthFacets(site, growth);
            var mid = v(0, 0, 0);
            for (sides) |tri| mid = vm.vector3Add(mid, vm.vector3Scale(middle(tri), 1.0 / @as(f32, growth_facets)));
            for (sides) |tri| try std.testing.expect(facesAway(tri, mid) > 0);
        }
    };
}

test "the gem hovers clear of the growth and under the crystal's height at every bob" {
    for ([_]u64{ 0, 3, 12345 }) |seed| {
        const site = Site{ .foot = v(0, 0, 0), .seed = seed };
        for (0..64) |i| {
            const time = @as(f32, @floatFromInt(i)) * 0.11;
            const pose = site.pose(time);
            const g = gemPoints(pose.shape, pose.center, pose.spin);
            try std.testing.expect(g.keel.y > cluster_height + hover / 2);
            try std.testing.expect(g.crown.y < height);
        }
    }
}

test "the growth stays inside the cluster's turned footprint and height" {
    for ([_]u64{ 0, 5, 77, 4242, 0xfeed }) |seed| {
        const site = Site{ .foot = v(2, 1, -3), .turn = .of(30), .seed = seed };
        for (Shape.of(site.seed).growths) |growth| for (growthFacets(site, growth)) |tri| for (tri) |p| {
            const l = site.turn.undo(p.x - site.foot.x, p.z - site.foot.z);
            try std.testing.expect(@abs(l.x) <= cluster_half and @abs(l.y) <= cluster_half);
            try std.testing.expect(p.y >= site.foot.y - growth_sink - 1e-4 and p.y <= site.foot.y + cluster_height);
        };
    }
}
