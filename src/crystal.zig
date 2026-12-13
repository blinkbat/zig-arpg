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
const gem_bottom = ring_length[1] - growth_sink + hover;

pub const height = gem_bottom + 1.1 * (gem_keel + gem_crown) + bob_height;
// The resting hero's clearance from the cluster's corner.
const seat_clearance: f32 = 0.42;
pub const seat_gap: f32 = cluster_half * std.math.sqrt2 + seat_clearance;
pub const reach: f32 = seat_gap + 0.55;
// How brightly an unattended crystal glows and lights its surroundings, as a share of its kindled glow.
pub const idle_light: f32 = 0.28;
pub const light_reach: f32 = 4.5 * size;
pub const light_power: f32 = 22;
pub const light_color = [3]f32{ 0.22, 0.55, 1.2 };

const dim_body = rl.Color.init(0x58, 0xb4, 0xf3, 255);
const lit_body = rl.Color.init(0x80, 0xd2, 0xf5, 255);
const core_light = rl.Color.init(0xd3, 0xf7, 0xff, 255);
const core_edge = rl.Color.init(0x32, 0xa2, 0xff, 0);
const key_light = v(-0.41, 0.80, 0.44);

const Finish = struct {
    // How much the reflected sky lifts a facet, from looking at the ground to looking at the sky.
    ground: f32 = 0.90,
    sky: f32 = 1.18,
    shininess: f32 = 18,
    highlight: f32 = 1.02,
    rim: f32 = 0.58,
    // Opacity of the near faces, from face-on to grazing, and of the far faces seen through them.
    clear: f32 = 0.48,
    grazing: f32 = 0.77,
    inside: f32 = 0.44,
    inside_shade: f32 = 0.86,
};

const finish = Finish{};

const Growth = struct {
    angle: f32,
    heading: f32,
    out: f32,
    lean: f32,
    length: f32,
    width: f32,
    turn: f32,

    fn base(g: Growth) V {
        return v(g.out * @cos(g.angle), -growth_sink, g.out * @sin(g.angle));
    }

    fn axis(g: Growth) V {
        return v(@sin(g.lean) * @cos(g.heading), @cos(g.lean), @sin(g.lean) * @sin(g.heading));
    }
};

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
        const lift = gem_bottom + shape.keel + bob_height * @sin(time * bob_rate + shape.phase);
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
    const base = growth.base();
    const along = growth.axis();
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
fn facetColor(tri: Tri, glow: f32, opacity: f32, eye: V, side: Side) rl.Color {
    const n = facetNormal(tri);
    const view = vm.vector3Normalize(vm.vector3Subtract(eye, middle(tri)));
    const facing = vm.vector3DotProduct(view, n);
    const mirrored = vm.vector3Subtract(vm.vector3Scale(n, 2 * facing), view);
    const sky = std.math.lerp(finish.ground, finish.sky, calc.ease(mirrored.y, -0.3, 0.5));
    const highlight = finish.highlight * std.math.pow(f32, @max(0, vm.vector3DotProduct(mirrored, vm.vector3Normalize(key_light))), finish.shininess);
    const rim = finish.rim * std.math.pow(f32, 1 - @abs(facing), 3);
    const shade = if (side == .near) sky else finish.inside_shade;
    const sheen = if (side == .near) highlight + rim else 0;
    const alpha = if (side == .near) std.math.lerp(finish.clear, finish.grazing, 1 - @abs(facing)) else finish.inside;
    var c = rl.Color.init(0, 0, 0, calc.toByte(opacity * alpha));
    inline for (.{ "r", "g", "b" }) |ch| {
        const tone = std.math.lerp(calc.fromByte(@field(dim_body, ch)), calc.fromByte(@field(lit_body, ch)), glow);
        @field(c, ch) = calc.toByte(@min(1, tone * shade + sheen));
    }
    return c;
}

fn triangles(tris: []const Tri, glow: f32, opacity: f32, eye: V, side: Side) void {
    for (tris) |t| {
        const color = facetColor(t, glow, opacity, eye, side);
        if (color.a != 0) rl.drawTriangle3D(t[0], t[1], t[2], color);
    }
}

fn glowCore(center: V, radius: rl.Vector2, across: V, up: V, strength: f32) void {
    const gl = rl.gl;
    const sides = 12;
    const color = core_light.fade(strength);
    if (color.a == 0) return;
    gl.rlBegin(gl.rl_triangles);
    defer gl.rlEnd();
    for (0..sides) |i| {
        gl.rlColor4ub(color.r, color.g, color.b, color.a);
        gl.rlVertex3f(center.x, center.y, center.z);
        gl.rlColor4ub(core_edge.r, core_edge.g, core_edge.b, core_edge.a);
        for (i..i + 2) |j| {
            const angle = tau * @as(f32, @floatFromInt(j)) / sides;
            const edge = center.add(across.scale(radius.x * @cos(angle))).add(up.scale(radius.y * @sin(angle)));
            gl.rlVertex3f(edge.x, edge.y, edge.z);
        }
    }
}

fn drawCores(pose: *const Pose, eye: V, glow: f32, opacity: f32) void {
    const toward = vm.vector3Normalize(eye.subtract(pose.center));
    const upright = if (@abs(toward.y) > 0.98) v(0, 0, 1) else v(0, 1, 0);
    const across = vm.vector3Normalize(vm.vector3CrossProduct(upright, toward));
    const up = vm.vector3CrossProduct(toward, across);
    glowCore(pose.center, .init(0.78 * gem_waist, 0.64 * @min(pose.shape.keel, pose.shape.crown)), across, up, opacity * std.math.lerp(0.34, 0.9, glow));
    for (pose.shape.growths) |shard| {
        const mid = paper.along(shard.base(), shard.axis(), 0.40 * shard.length);
        glowCore(pose.site.point(mid), .init(0.63 * shard.width, 0.75 * shard.width), across, up, opacity * std.math.lerp(0.18, 0.63, glow));
    }
}

fn drawFacets(gem: []const Tri, growth: *const [growth_count][growth_facets]Tri, glow: f32, opacity: f32, eye: V, side: Side) void {
    triangles(gem, glow, opacity, eye, side);
    for (growth) |*faces| triangles(faces, glow, opacity, eye, side);
}

pub fn drawGem(pose: *const Pose, glow: f32, opacity: f32, eye: V) void {
    if (opacity <= 0) return;
    const gem = gemFacets(pose.shape, pose.center, pose.spin);
    var growth: [growth_count][growth_facets]Tri = undefined;
    for (pose.shape.growths, &growth) |shape, *faces| faces.* = growthFacets(pose.site, shape);
    const lit = shine(glow);
    rl.gl.rlDrawRenderBatchActive();
    rl.gl.rlEnableBackfaceCulling();
    rl.gl.rlSetCullFace(@intFromEnum(rl.gl.rlCullMode.rl_cull_face_front));
    paper.translucent(drawFacets, .{ &gem, &growth, lit, opacity, eye, .far });
    rl.gl.rlDisableBackfaceCulling();
    paper.translucent(drawCores, .{ pose, eye, glow, opacity });
    rl.gl.rlSetCullFace(@intFromEnum(rl.gl.rlCullMode.rl_cull_face_back));
    rl.gl.rlEnableBackfaceCulling();
    paper.translucent(drawFacets, .{ &gem, &growth, lit, opacity, eye, .near });
    rl.gl.rlDisableBackfaceCulling();
}

pub fn drawMotes(pose: *const Pose, time: f32, glow: f32, opacity: f32) void {
    const strength = opacity * std.math.lerp(0.13, 0.32, glow);
    if (strength <= 0) return;
    var prng = std.Random.DefaultPrng.init(pose.site.seed ^ 0x63727973746d6f74);
    const random = prng.random();
    for (0..12) |_| {
        const mote = sampleMote(pose, random, time);
        const color = rl.Color.init(0xa5, 0xce, 0xf5, 255).fade(strength * mote.opacity);
        if (color.a != 0) rl.drawSphereEx(mote.pos, mote.radius, 3, 5, color);
    }
}

fn sampleMote(pose: *const Pose, random: std.Random, time: f32) struct { pos: V, radius: f32, opacity: f32 } {
    const age = @mod(time * calc.between(random, 0.11, 0.26) + random.float(f32), 1);
    const angle = calc.between(random, 0, tau) + age * calc.between(random, -1.4, 2);
    const radius = size * (calc.between(random, 0.15, 0.42) + age * calc.between(random, -0.08, 0.22));
    const y = pose.center.y - 0.72 * pose.shape.keel + size * (calc.between(random, -0.12, 0.22) + age * calc.between(random, 0.28, 0.83));
    return .{
        .pos = v(pose.center.x + radius * @cos(angle), y, pose.center.z + radius * @sin(angle)),
        .radius = size * calc.between(random, 0.007, 0.021),
        .opacity = calc.between(random, 0.42, 1) * calc.window(age, 0, 0.18, 0.56, 1),
    };
}

fn shine(glow: f32) f32 {
    return std.math.lerp(idle_light, 1, glow);
}

pub fn lightPower(glow: f32, opacity: f32) f32 {
    return opacity * shine(glow);
}

fn facesAway(tri: Tri, from: V) f32 {
    return vm.vector3DotProduct(vm.vector3CrossProduct(vm.vector3Subtract(tri[1], tri[0]), vm.vector3Subtract(tri[2], tri[0])), vm.vector3Subtract(middle(tri), from));
}

test "seeded crystal motes drift at different heights and fade at either end of their lives" {
    const pose = (Site{ .foot = v(0, 0, 0), .seed = 12 }).pose(0);
    const seed = 47;
    var prng = std.Random.DefaultPrng.init(seed);
    const random = prng.random();
    const pace = calc.between(random, 0.11, 0.26);
    const wrap = (1 - random.float(f32)) / pace;
    prng = .init(seed);
    const end = sampleMote(&pose, random, wrap - 0.03);
    prng = .init(seed);
    const start = sampleMote(&pose, random, wrap + 0.03);
    prng = .init(seed);
    const midlife = sampleMote(&pose, random, wrap + 0.5 / pace);
    const other = sampleMote(&pose, random, wrap + 0.5 / pace);
    try std.testing.expect(start.pos.y < midlife.pos.y and midlife.pos.y < end.pos.y);
    try std.testing.expect(start.opacity < 0.01 and end.opacity < 0.01 and midlife.opacity > 0.4);
    try std.testing.expect(midlife.radius != other.radius and midlife.pos.y != other.pos.y);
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
        var shard_top = site.foot.y;
        for (Shape.of(seed).growths) |growth| for (growthFacets(site, growth)) |tri| {
            for (tri) |point| shard_top = @max(shard_top, point.y);
        };
        for (0..64) |i| {
            const time = @as(f32, @floatFromInt(i)) * 0.11;
            const pose = site.pose(time);
            const g = gemPoints(pose.shape, pose.center, pose.spin);
            try std.testing.expect(g.keel.y > shard_top + hover / 2);
            try std.testing.expect(g.keel.y < site.foot.y + cluster_height);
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
