const std = @import("std");
const rl = @import("raylib");
const bridge = @import("bridge.zig");
const calc = @import("calc.zig");
const masonry = @import("masonry.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const Part = wardrobe.Part;
const V = rl.Vector3;
const v = V.init;
const sides = [_]f32{ -1, 1 };

pub fn timber(ink: anytype, a: V, end: V, right: V, high: V, size: [3]f32) void {
    const width, const depth, const length = size;
    const corners = [_]V{ right.add(high), high.subtract(right), right.add(high).scale(-1), right.subtract(high) };
    ink.shade(1);
    for (corners, 0..) |c, i| {
        const d = corners[(i + 1) % corners.len];
        const edge = if (i % 2 == 0) width else depth;
        ink.vertex(a.add(c), 0, 0);
        ink.vertex(a.add(d), edge, 0);
        ink.vertex(end.add(c), 0, length);
        ink.vertex(end.add(c), 0, length);
        ink.vertex(a.add(d), edge, 0);
        ink.vertex(end.add(d), edge, length);
    }
    ink.shade(0.87);
    const cap = [_]rl.Vector2{ .init(0, 0), .init(width, 0), .init(width, depth), .init(0, depth) };
    for ([_]usize{ 0, 2 }) |i| {
        const opposite = (i + 2) % corners.len;
        for ([_]usize{ i, opposite, i + 1 }) |j| ink.vertex(a.add(corners[j]), cap[j].x, cap[j].y);
        for ([_]usize{ i, i + 1, opposite }) |j| ink.vertex(end.add(corners[j]), cap[j].x, cap[j].y);
    }
}

const Builder = struct {
    pose: *const bridge.Pose,
    mesh: *paper.Mesh,

    fn point(b: Builder, x: f32, y: f32, z: f32) V {
        const s = &b.pose.span;
        const t = z / s.run;
        const motion = s.form.planks.flex * s.form.planks.bow(t);
        const sway = motion * (0.75 + y);
        return v(x + sway, s.height(t) + y - motion * 0.26 * x / s.half_width, z);
    }

    fn vertex(b: Builder, uv: rl.Vector2, a: V, u: f32, w: f32) void {
        const s = &b.pose.span;
        const offset = s.turn.apply(a.x, a.z);
        const at = v(s.root.x + offset.x, masonry.floor_y + a.y, s.root.z + offset.y);
        const f = calc.ramp(a.z, 0, s.run) * bridge.sections;
        const i: usize = @min(bridge.sections - 1, @as(usize, @intFromFloat(f)));
        const alpha = b.pose.opacity;
        const fade = std.math.lerp(calc.fromByte(alpha[i]), calc.fromByte(alpha[i + 1]), f - @as(f32, @floatFromInt(i)));
        b.mesh.patternedVertex(uv, at, .init(u, w), calc.toByte(fade));
    }

    fn beam(b: Builder, a: V, end: V, width: f32, depth: f32, part: Part, tone: f32) void {
        const offset = end.subtract(a);
        const length = offset.length();
        const axis = offset.scale(1 / length);
        const across = if (@abs(axis.x) > 0.8) dir: {
            const z = (a.z + end.z) / 2;
            const half = width / 2;
            const s = &b.pose.span;
            break :dir v(0, s.height((z + half) / s.run) - s.height((z - half) / s.run), width);
        } else v(1, 0, 0);
        const up = axis.crossProduct(across).normalize();
        const right = up.crossProduct(axis).scale(width * 0.5);
        const high = up.scale(depth * 0.5);
        const s = &b.pose.span;
        const Ink = struct {
            b: Builder,
            part: Part,
            uv: rl.Vector2,
            tone: f32,

            pub fn shade(ink: @This(), factor: f32) void {
                ink.b.mesh.pen = paper.tint(ink.part.color(), ink.tone * factor);
            }

            pub fn vertex(ink: @This(), at: V, u: f32, w: f32) void {
                ink.b.vertex(ink.uv, at, u, w);
            }
        };
        timber(Ink{ .b = b, .part = part, .uv = s.fitting.sampledUV(part, s.sample), .tone = tone }, a, end, right, high, .{ width, depth, length });
    }

    fn boards(b: Builder, random: std.Random) void {
        const s = &b.pose.span;
        const p = s.form.planks;
        const count = @round(s.run / (if (p.rope) @as(f32, 0.32) else 0.39));
        const pitch = s.run / count;
        const part: Part = if (p.rope) .rope_planks else .wood_planks;
        for (0..@as(usize, @intFromFloat(count))) |i| {
            const z = (@as(f32, @floatFromInt(i)) + 0.5) * pitch;
            const y = -0.5 * bridge.plank_depth + p.wear * calc.between(random, -0.021, 0.021);
            const skew = p.wear * calc.between(random, -0.024, 0.024);
            const tilt = p.wear * calc.between(random, -0.042, 0.042);
            const left = s.half_width + 0.08 + p.wear * calc.between(random, -0.13, 0.17);
            const right = s.half_width + 0.08 + p.wear * calc.between(random, -0.13, 0.17);
            const gap = (if (p.rope) @as(f32, 0.026) else 0.012) + p.wear * calc.between(random, 0.025, 0.088);
            const slope = (s.height((z + pitch / 2) / s.run) - s.height((z - pitch / 2) / s.run)) / pitch;
            const scale = @sqrt(1 + slope * slope);
            const tone = calc.between(random, 0.94 - p.wear * 0.25, 1.08);
            b.beam(b.point(-left, y - tilt, z - skew), b.point(right, y + tilt, z + skew), (pitch - gap) * scale, bridge.plank_depth, part, tone);
        }
    }

    fn ropeSide(b: Builder, side: f32) void {
        const s = &b.pose.span;
        const x = side * s.half_width;
        const wear = s.form.planks.wear;
        const inset: f32 = 0.135;
        const count = @max(4, @ceil((s.run - 2 * inset) / 0.49));
        var rail: V = undefined;
        var runner: V = undefined;
        for (0..@as(usize, @intFromFloat(count)) + 1) |i| {
            const t = @as(f32, @floatFromInt(i)) / count;
            const z = std.math.lerp(inset, s.run - inset, t);
            const drop = (0.18 + 0.22 * wear) * calc.arch(t);
            const top = b.point(x + side * 0.09, 1.08 - drop, z);
            const foot = b.point(x - side * 0.06, -0.129, z);
            if (i != 0) {
                b.beam(rail, top, 0.061, 0.061, .bridge_rope, 1);
                b.beam(runner, foot, 0.085, 0.085, .bridge_rope, 0.76);
            }
            if (i == 0 or t == 1) {
                const post = x + side * 0.06;
                b.beam(b.point(post, -0.27, z), b.point(post, 1.29, z), 0.19, 0.19, .rope_planks, 0.63);
                for ([_]f32{ 0.13, 1.02, 1.09 }) |h| {
                    b.beam(b.point(post, h - 0.028, z), b.point(post, h + 0.028, z), 0.24, 0.24, .bridge_rope, 0.93);
                }
            } else {
                const knot = b.point(x + side * 0.115, 0.01, z);
                b.beam(foot, knot, 0.038, 0.038, .bridge_rope, 0.85);
                b.beam(knot, top, 0.035, 0.035, .bridge_rope, 0.93);
                b.beam(top.add(v(0, 0, -0.052)), top.add(v(0, 0, 0.052)), 0.094, 0.094, .bridge_rope, 0.8);
            }
            rail = top;
            runner = foot;
        }
    }

    fn woodSide(b: Builder, side: f32, random: std.Random) void {
        const s = &b.pose.span;
        const x = side * (s.half_width + 0.03);
        const count = @ceil(s.run / 1.85);
        const wear = s.form.planks.wear;
        var rail: V = undefined;
        for (0..@as(usize, @intFromFloat(count)) + 1) |i| {
            const t = @as(f32, @floatFromInt(i)) / count;
            const z = std.math.lerp(@as(f32, 0.12), s.run - 0.12, t);
            const top = b.point(x + wear * calc.between(random, -0.04, 0.13) * side, 0.93 + wear * calc.between(random, -0.19, 0.1), z);
            const foot = b.point(x, -0.32, z);
            b.beam(foot, top, 0.16, 0.16, .bridge_frame, 1.02);
            const join = top.add(v(-0.077 * side, -0.155, 0));
            if (i != 0) b.beam(rail, join, 0.103, 0.15, .bridge_frame, calc.between(random, 1, 1.26));
            rail = join;
            const under = b.point(x - 0.21 * side, -0.18, z);
            b.beam(under, b.point(x + 0.07 * side, -0.18, z), 0.18, 0.15, .bridge_frame, 0.89);
        }
        for (0..s.pieces()) |i| {
            const a, const c = s.section(i) orelse continue;
            const support = x - side * 0.16;
            b.beam(b.point(support, -0.19, s.run * a), b.point(support, -0.19, s.run * c), 0.19, 0.22, .bridge_frame, 0.92);
        }
    }
};

pub fn append(pose: bridge.Pose, mesh: *paper.Mesh) void {
    const b = Builder{ .pose = &pose, .mesh = mesh };
    var prng = pose.span.variation();
    b.boards(prng.random());
    for (sides) |side| {
        if (pose.span.form.planks.rope) b.ropeSide(side) else b.woodSide(side, prng.random());
    }
}
