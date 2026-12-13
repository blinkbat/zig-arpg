const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const V = rl.Vector3;
const v = V.init;

pub const marks: paper.Marks = .{ .bar = 0.94, .lock = 0.44 };
pub const girth: f32 = 0.32;
pub const settle_time: f32 = 0.48;
pub const corpse_hold: f32 = 1.5;
pub const snap_start: f32 = 0.74;
pub const spacing: f32 = 0.39;
pub const joint_count = 9;
pub const middle = joint_count / 2;
pub const Body = [joint_count]V;
const up = v(0, 1, 0);

pub const End = enum {
    front,
    back,

    pub fn other(end: End) End {
        return if (end == .front) .back else .front;
    }

    pub fn index(end: End, distance: usize) usize {
        return if (end == .front) distance else joint_count - 1 - distance;
    }

    pub fn frame(end: End, body: *const Body) Head {
        const pos = body[end.index(0)];
        return .{ .pos = pos, .face = calc.dirXZ(body[end.index(1)], pos) };
    }
};

pub fn restingBody(pos: V, face: V) Body {
    const bends = [joint_count - 1]f32{ 0, 0.85, 1.02, 0.80, 0.80, 1.02, 0.85, 0 };
    var body: Body = undefined;
    body[0] = v(0, 0, 0);
    for (bends, 0..) |bend, i| {
        const along = face.scale(@cos(bend)).add(calc.leftXZ(face).scale(@sin(bend)));
        body[i + 1] = body[i].subtract(along.scale(spacing));
    }
    const offset = pos.subtract(body[middle]);
    for (&body) |*joint| joint.* = joint.add(offset);
    return body;
}

pub const Arc = struct {
    origin: V,
    face: V,
    turn: f32,
    short: f32,
    end: f32,
    angle: f32 = 0,

    const aspect: f32 = 1.42;
    pub const min_short: f32 = 1.30;
    pub const minimum_radius = min_short / aspect;

    fn tangent(arc: Arc, angle: f32) V {
        return arc.face.scale(aspect * @cos(angle)).add(calc.leftXZ(arc.face).scale(arc.turn * @sin(angle)));
    }

    pub fn heading(arc: Arc) V {
        return rl.math.vector3Normalize(arc.tangent(arc.angle));
    }

    pub fn advance(arc: *Arc, distance: f32) V {
        const angular_speed = distance / (arc.short * calc.lengthXZ(arc.tangent(arc.angle)));
        const midpoint = arc.angle + angular_speed * 0.5;
        arc.angle = @min(arc.end, arc.angle + distance / (arc.short * calc.lengthXZ(arc.tangent(midpoint))));
        return arc.origin.add(arc.face.scale(arc.short * aspect * @sin(arc.angle)))
            .add(calc.leftXZ(arc.face).scale(arc.turn * arc.short * (1 - @cos(arc.angle))));
    }
};

pub const Head = struct {
    pos: V,
    face: V,
    pub const rod_sides = 4;

    pub fn point(head: Head, local: V) V {
        return head.pos.add(calc.leftXZ(head.face).negate().scale(local.x)).add(up.scale(local.y)).add(head.face.scale(local.z));
    }
};

pub const Jaw = [3]V;

fn jaw(side: f32, opening: f32, lift: f32) Jaw {
    return .{
        v(0.22 * side, 0.32 + lift, 0.23),
        v((0.34 + 0.21 * opening) * side, 0.30 + lift, 0.50 - 0.08 * opening),
        v((0.067 + 0.38 * opening) * side, 0.27 + lift, 0.69 - 0.14 * opening),
    };
}

pub const Pose = struct {
    pos: V,
    face: V,
    body: ?Body = null,
    lead: End = .front,
    stride: f32 = 0,
    pace: f32 = 0,
    snap: union(enum) { idle, windup: f32, recover: f32 } = .idle,
    slain: f32 = 0,
    fate: u32 = 0,
    fitting: wardrobe.Fitting = .{},

    fn joints(p: Pose) Body {
        return p.body orelse restingBody(p.pos, p.face);
    }

    fn collapse(p: Pose) f32 {
        return calc.ease(p.slain, 0, settle_time);
    }

    fn opening(p: Pose, end: End) f32 {
        const rest = 0.23 + 0.08 * p.pace * @sin(p.stride * 0.7 + @as(f32, if (end == .front) 0 else 2.4));
        const amount = if (end != p.lead) rest else switch (p.snap) {
            .idle => rest,
            .windup => |t| std.math.lerp(rest, 1, calc.ease(t, 0, 0.49)) * (1 - calc.ease(t, snap_start, 1)),
            .recover => |t| rest * calc.ease(t, 0.16, 1),
        };
        return std.math.lerp(amount, 0.45, p.collapse());
    }

    fn headLift(p: Pose, end: End) f32 {
        const raise = if (end != p.lead) 0 else switch (p.snap) {
            .idle => 0,
            .windup => |t| 0.12 * calc.ease(t, 0, 0.55) - 0.18 * calc.ease(t, snap_start, 1),
            .recover => |t| -0.06 * (1 - calc.ease(t, 0, 0.7)),
        };
        return std.math.lerp(raise, -0.14, p.collapse());
    }

    pub fn pincers(p: Pose, head: Head, end: End) [2]Jaw {
        var jaws: [2]Jaw = undefined;
        for (&jaws, [_]f32{ -1, 1 }) |*points, side| {
            points.* = jaw(side, p.opening(end), p.headLift(end));
            for (points) |*point| point.* = head.point(point.*);
        }
        return jaws;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        const body = p.joints();
        const center = body[middle].add(v(0, 0.36, 0));
        var radius: f32 = 0;
        for (body) |joint| radius = @max(radius, rl.math.vector3Distance(joint, center));
        return .{ .center = center, .radius = radius + 0.93 };
    }
};

const Figure = paper.Figure(Head);
const shell = wardrobe.Part.centipede_shell.pigment();
const legs = wardrobe.Part.centipede_legs.pigment();
const pincer_color = wardrobe.Part.centipede_pincers.pigment();

fn plate(p: Figure, lift: f32, width: f32, length: f32, height: f32, color: u24) void {
    const bottom = @max(0.01, lift + 0.10);
    const foot = paper.ring(8, v(0, bottom, 0), width * 0.80, length * 0.81);
    const rim = paper.ring(8, v(0, lift + 0.26, 0), width, length);
    const crown = paper.ring(8, v(0, lift + height, -0.035), width * 0.80, length * 0.76);
    p.join(&foot, &rim, paper.tintHex(color, 0.70));
    p.join(&rim, &crown, color);
    p.fan(v(0, lift + height + 0.055, 0), &crown, paper.tintHex(color, 1.12));
    p.fan(v(0, bottom - 0.01, 0), &foot, paper.tintHex(color, 0.54));
}

fn appendHead(p: Figure, pose: Pose, end: End, tell: bool) void {
    const lift = pose.headLift(end);
    plate(p.painted(.centipede_shell), lift, 0.39, 0.34, 0.49, paper.tintHex(shell, 1.16));
    for ([_]f32{ -1, 1 }) |side| {
        const points = jaw(side, pose.opening(end), lift);
        const claw = p.painted(.centipede_pincers);
        claw.rod(points[0], points[1], 0.12, 0.105, pincer_color);
        claw.rod(points[1], points[2], 0.10, 0.024, paper.tintHex(pincer_color, 1.32));
        p.plain().rod(v(side * 0.218, 0.438 + lift, 0.17), v(side * 0.258, 0.465 + lift, 0.20), 0.071, 0.042,
            if (tell and end == pose.lead) paper.tell_glow else 0xe4b369);
    }
}

pub fn dress(pose: Pose, flash: bool, tell: bool, mesh: *paper.Mesh) void {
    _ = mesh.start();
    const body = pose.joints();
    const joints = pose.collapse();
    const pace = pose.pace * (1 - joints);
    const fall_side: f32 = if (pose.fate & 1 == 0) 1 else -1;
    for (body[1 .. joint_count - 1], 1..) |pos, i| {
        const face = calc.dirXZ(body[i + 1], body[i - 1]);
        const p = Figure{ .map = .{ .pos = pos, .face = face }, .mesh = mesh, .flash = flash, .fitting = pose.fitting };
        const n: f32 = @floatFromInt(i);
        const phase = pose.stride - n * 1.34;
        const lift = 0.035 * pace * @sin(phase) - 0.09 * joints;
        const width = 0.255 + 0.054 * @sin(n * std.math.pi / (joint_count - 1));
        plate(p.painted(.centipede_shell), lift, width, 0.295, 0.36, paper.tintHex(shell, 0.91 + 0.07 * @cos(n * 2.6)));
        const leg = p.painted(.centipede_legs);
        for ([_]f32{ -1, 1 }) |side| {
            const cycle = phase + (if (side < 0) @as(f32, std.math.pi) else 0);
            const step = @cos(cycle) * 0.20 * pace;
            const hip = v(side * (width - 0.06), 0.20 + lift, 0.035);
            const knee = v(side * (width + 0.20 - 0.05 * joints), 0.23 - 0.14 * joints, -0.06 + step * 0.65);
            const toe = v(side * (width + 0.34 - 0.17 * joints), 0.015 + @max(0, @sin(cycle)) * 0.13 * pace, -0.19 + step + joints * fall_side * side * 0.14);
            leg.rod(hip, knee, 0.049, 0.034, legs);
            leg.rod(knee, toe, 0.038, 0.012, paper.tintHex(legs, 0.78));
        }
    }
    for ([_]End{ .front, .back }) |end| {
        const p = Figure{ .map = end.frame(&body), .mesh = mesh, .flash = flash, .fitting = pose.fitting };
        appendHead(p, pose, end, tell);
    }
}

test "twinned centipede ellipse has a bounded radius and joins its reverse curve tangentially" {
    const start = v(2, 0, -3);
    const face = v(0, 0, 1);
    var arc = Arc{ .origin = start, .face = face, .turn = 1, .short = Arc.min_short, .end = 2.1 };
    var previous_face = face;
    var previous_pos = start;
    while (arc.angle < arc.end) {
        const pos = arc.advance(0.025);
        const heading = arc.heading();
        const angle = @abs(calc.angleXZ(previous_face, heading));
        try std.testing.expect(angle <= calc.distXZ(previous_pos, pos) / Arc.minimum_radius + 0.0001);
        try std.testing.expect(calc.dotXZ(calc.dirXZ(previous_pos, pos), previous_face) > 0.998);
        previous_pos = pos;
        previous_face = heading;
    }
    var other = Arc{ .origin = previous_pos, .face = previous_face, .turn = -arc.turn, .short = 1.7, .end = 1.3 };
    const next = other.advance(0.10);
    try std.testing.expect(calc.dotXZ(previous_face, calc.dirXZ(previous_pos, next)) > 0.998);
    try std.testing.expect(calc.dotXZ(calc.leftXZ(previous_face), next.subtract(previous_pos)) < 0);
}

test "twinned centipede bounds cover both sets of pincers, legs and the settled body" {
    const pos = v(6, 2, -4);
    const test_face = v(0.6, 0, 0.8);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]End{ .front, .back }) |end| {
        var pose = Pose{ .pos = pos, .face = test_face, .lead = end, .pace = 1, .snap = .{ .windup = 0.70 } };
        const body = pose.joints();
        const head = end.frame(&body);
        const open = pose.pincers(head, end);
        pose.snap = .{ .windup = 1 };
        const closed = pose.pincers(head, end);
        try std.testing.expect(calc.distXZ(open[0][2], open[1][2]) > 0.8);
        try std.testing.expect(calc.distXZ(closed[0][2], closed[1][2]) < 0.15);
        for ([_]f32{ 0, 0.2, settle_time }) |age| {
            pose.slain = age;
            pose.fate = @intFromEnum(end);
            dress(pose, false, true, &mesh);
            try std.testing.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |vertex| {
                try std.testing.expect(pose.bounds().contains(vertex.p));
                try std.testing.expect(vertex.p.y >= pos.y - 0.015);
            }
        }
    }
}
