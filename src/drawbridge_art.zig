const std = @import("std");
const rl = @import("raylib");
const bridge = @import("bridge.zig");
const calc = @import("calc.zig");
const hookshot = @import("hookshot.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const timber = @import("bridge_art.zig").timber;
const Hoist = bridge.Hoist;
const Part = wardrobe.Part;
const V = rl.Vector3;
const v = V.init;
const up = v(0, 1, 0);

const gauge: f32 = 2.1;
const post_stub: f32 = 0.5;
const deck_stub: f32 = 0.66;
const part_time: f32 = 0.18;
const drop_time: f32 = 0.35;

const Ink = struct {
    mesh: *paper.Mesh,
    part: Part,
    uv: rl.Vector2,
    tone: f32 = 1,
    alpha: u8,
    solid: bool,

    pub fn shade(ink: Ink, factor: f32) void {
        ink.mesh.pen = paper.tint(ink.part.color(), ink.tone * factor);
        if (!ink.solid) ink.mesh.pen.a = ink.alpha;
    }

    pub fn vertex(ink: Ink, at: V, u: f32, w: f32) void {
        ink.mesh.patternedVertex(ink.uv, at, .init(u, w), ink.alpha);
    }

    pub fn tri(ink: Ink, a: V, b: V, c: V, _: u24) void {
        ink.shade(1);
        ink.vertex(a, 0, 0);
        ink.vertex(b, a.distance(b), 0);
        ink.vertex(c, 0, a.distance(c));
    }

    fn beam(ink: Ink, a: V, b: V, across: V, width: f32, depth: f32) void {
        const length = a.distance(b);
        const axis = b.subtract(a).scale(1 / length);
        const high = axis.crossProduct(across).normalize();
        const right = high.crossProduct(axis);
        timber(ink, a, b, right.scale(width / 2), high.scale(depth / 2), .{ width, depth, length });
    }
};

const Builder = struct {
    pose: *const bridge.Pose,
    mesh: *paper.Mesh,

    fn ink(b: Builder, part: Part, t: f32, shown: f32) Ink {
        const s = &b.pose.span;
        const slot: usize = @intFromFloat(@round(std.math.clamp(t, 0, 1) * bridge.sections));
        const alpha = calc.toByte(calc.fromByte(b.pose.opacity[slot]) * shown);
        return .{ .mesh = b.mesh, .part = part, .uv = s.fitting.sampledUV(part, s.sample), .alpha = alpha, .solid = s.landed() and shown == 1 };
    }

    fn acrossDeck(b: Builder) V {
        const side = b.pose.span.turn.apply(1, 0);
        return v(side.x, 0, side.y);
    }

    fn deck(b: Builder, random: std.Random) void {
        const p = b.pose;
        const w = p.span.half_width;
        const side = b.acrossDeck();
        const count: usize = @intFromFloat(@max(3, @round(p.length / 0.4)));
        for (0..count) |i| {
            const t = (calc.number(i) + 0.5) / calc.number(count);
            var board = b.ink(.drawbridge_planks, t, 1);
            board.tone = calc.between(random, 0.86, 1.1);
            const y = -bridge.plank_depth / 2;
            const left = w - calc.between(random, 0, 0.05);
            const right = w - calc.between(random, 0, 0.05);
            board.beam(p.point(-left, y, t), p.point(right, y, t), p.axis, p.length / calc.number(count) - 0.025, bridge.plank_depth);
        }
        for (0..bridge.sections) |i| {
            const a = calc.number(i) / bridge.sections;
            const c = calc.number(i + 1) / bridge.sections;
            const frame = b.ink(.drawbridge_frame, a, 1);
            for (Hoist.sides) |out| {
                frame.beam(p.point(out * w * 0.66, -0.19, a), p.point(out * w * 0.66, -0.19, c), side, 0.18, 0.17);
                b.ink(.drawbridge_iron, a, 1).beam(p.point(out * (w - 0.09), 0.004, a), p.point(out * (w - 0.09), 0.004, c), side, 0.12, 0.03);
            }
        }
        for ([_]f32{ 0.3, 0.64, 1 }) |t| {
            b.ink(.drawbridge_frame, t, 1).beam(p.point(-w, -0.17, t), p.point(w, -0.17, t), p.axis, 0.2, 0.14);
        }
        b.ink(.drawbridge_iron, 0, 1).beam(p.point(-w - 0.13, -0.06, 0), p.point(w + 0.13, -0.06, 0), p.axis, 0.17, 0.17);
    }

    fn ring(b: Builder, part: Ink, center: V, side: V, high: V, radius: f32, thick: f32) void {
        _ = b;
        const edge = paper.section(8, center, side, high, radius, radius);
        for (edge, 0..) |from, i| paper.rod(part, 4, from, edge[(i + 1) % edge.len], thick, thick, 0);
    }

    fn post(b: Builder, side: usize) void {
        const s = &b.pose.span;
        const box = s.posts().?[side];
        const across = b.acrossDeck();
        const ahead = across.crossProduct(up).scale(-1);
        const foot = v(box.x, box.bottom, box.z);
        const wood = b.ink(.drawbridge_posts, 0, 1);
        const iron = b.ink(.drawbridge_iron, 0, 1);
        const wide = 2 * Hoist.post_half;
        wood.beam(foot.add(v(0, -0.4, 0)), foot.add(v(0, Hoist.post_height, 0)), across, wide, wide);
        wood.beam(foot.add(v(0, 0, 0)), foot.add(v(0, 0.2, 0)), across, wide + 0.13, wide + 0.13);
        iron.beam(foot.add(v(0, Hoist.post_height - 0.02, 0)), foot.add(v(0, Hoist.post_height + 0.07, 0)), across, wide + 0.09, wide + 0.09);
        iron.beam(foot.add(v(0, Hoist.ring_height - 0.1, 0)), foot.add(v(0, Hoist.ring_height + 0.14, 0)), across, wide + 0.05, wide + 0.05);
        b.ring(iron, s.ring(side), ahead, up, 0.14, 0.036);
    }

    fn links(b: Builder, t: f32, shown: f32, from: V, to: V) void {
        const part = b.ink(.drawbridge_chains, t, shown);
        const run = hookshot.Chain{ .from = from, .to = to, .slack = 0, .gauge = gauge };
        for (0..run.links()) |i| {
            var link = part;
            link.tone = if (i % 2 == 0) 1.06 else 0.82;
            run.link(link, i);
        }
    }

    fn chain(b: Builder, side: usize) void {
        const p = b.pose;
        const s = &p.span;
        const ring_at = s.ring(side);
        const hold = p.hold(side);
        const t = @min(1, hold.distance(p.point(0, 0, 0)) / p.length);
        b.ring(b.ink(.drawbridge_iron, t, 1), hold, p.axis, p.up, 0.12, 0.032);
        const since = s.form.draw.broken[side] orelse return b.links(0, 1, ring_at, hold);
        const gone = calc.ramp(since, 0, part_time);
        if (gone < 1) b.links(0, 1 - gone, ring_at, hold);
        const taut = hold.subtract(ring_at).normalize();
        const drop = calc.ease(since, 0, drop_time);
        const down = v(0, -1, 0);
        b.links(0, 1, ring_at, ring_at.add(taut.lerp(down, drop).normalize().scale(post_stub)));
        b.links(t, 1, hold, hold.add(taut.scale(-1).lerp(down, drop).normalize().scale(deck_stub)));
    }
};

pub fn append(pose: bridge.Pose, mesh: *paper.Mesh) void {
    const b = Builder{ .pose = &pose, .mesh = mesh };
    var prng = pose.span.variation();
    b.deck(prng.random());
    for (0..Hoist.sides.len) |side| {
        b.post(side);
        b.chain(side);
    }
}
