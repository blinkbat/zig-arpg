const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const V = rl.Vector3;
const v = V.init;

pub const marks: paper.Marks = .{ .bar = 0.94, .lock = 0.44 };
pub const girth: f32 = 0.32;
pub const writhe_time: f32 = 1.2;
pub const curl_time: f32 = 0.9;
pub const corpse_hold: f32 = writhe_time + curl_time + 0.5;
pub const fade_time: f32 = 0.9;
const curl_turn: f32 = 1.15;
const tuck_share: f32 = 0.5;
const roll_delay: f32 = 0.25;
const roll_axis: f32 = 0.22;
const head_lay: f32 = 0.46;
pub const snap_hit_progress: f32 = 0.34;
pub const charge_launch_progress: f32 = 0.45;
const rear_peak: f32 = 0.52;
pub const spacing: f32 = 0.39;
pub const cadence: f32 = 6.7;
pub const joint_count = 9;
pub const middle = joint_count / 2;
pub const Body = [joint_count]V;
pub const dive_time: f32 = 0.7;
pub const rise_time: f32 = 0.85;
const buried_depth: f32 = 0.66;
const fold_lean: f32 = 0.42;
const emerge_split: f32 = 0.38;

pub const Burrow = enum {
    surface,
    diving,
    under,
    breaching,
    rising,

    // 0 above ground, 1 out of sight below it.
    pub fn sink(burrow: Burrow, time: f32) f32 {
        return switch (burrow) {
            .surface => 0,
            .diving => calc.ease(time, 0, dive_time),
            .under, .breaching => 1,
            .rising => 1 - calc.ease(time, 0, rise_time),
        };
    }
};

pub fn snapStart(charging: bool) f32 {
    return if (charging) 0.53 else 0.83;
}

pub fn snapProgress(progress: f32, charging: bool) f32 {
    return calc.ramp(progress, snapStart(charging), if (charging) 0.75 else 1);
}

pub fn chargeTravel(progress: f32) f32 {
    return calc.ease(progress, charge_launch_progress, 1);
}

fn chargeDip(progress: f32) f32 {
    return calc.window(progress, charge_launch_progress, 0.63, 0.83, 1);
}

pub const End = enum {
    front,
    back,

    pub fn other(end: End) End {
        return if (end == .front) .back else .front;
    }

    pub fn index(end: End, distance: usize) usize {
        return if (end == .front) distance else joint_count - 1 - distance;
    }

    pub fn strideOver(end: End, travel: f32) f32 {
        return (if (end == .front) travel else -travel) * cadence;
    }

    pub fn frame(end: End, body: *const Body) Head {
        const head = body[end.index(0)];
        for (1..joint_count) |i| {
            const frame_ = Head.between(body[end.index(i)], head);
            if (frame_.face.x != 0 or frame_.face.z != 0) return frame_;
        }
        return .{ .pos = head, .face = v(0, 0, if (end == .front) 1 else -1) };
    }

    pub fn half(end: End) usize {
        return if (end == .front) middle + 1 else joint_count - middle - 1;
    }
};

fn coil(body: *Body, end: End, amount: f32, turn: f32) void {
    const straight = body.*;
    var first: ?f32 = null;
    for (1..end.half()) |step| {
        const i = end.index(end.half() - 1 - step);
        const behind = end.index(end.half() - step);
        const link = straight[i].subtract(straight[behind]);
        const heading = std.math.atan2(link.z, link.x);
        const base = first orelse heading;
        first = base;
        const off = base + turn * @as(f32, @floatFromInt(step - 1)) - heading;
        const angle = heading + amount * calc.wrapAngle(off);
        const reach = calc.lengthXZ(link);
        body[i] = body[behind].add(v(@cos(angle) * reach, link.y, @sin(angle) * reach));
    }
}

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
    pub const min_short: f32 = 0.82;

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
    // Raises the front above level.
    pitch: f32 = 0,
    roll: f32 = 0,
    lay: f32 = 0,
    emission: f32 = 1,
    pub const rod_sides = 4;

    pub fn point(head: Head, local: V) V {
        const rc = @cos(head.roll);
        const rs = @sin(head.roll);
        const rise = local.y - roll_axis;
        const rolled = v(local.x * rc - rise * rs, local.x * rs + rise * rc + head.lay * @abs(rs) + roll_axis * @abs(rc), local.z);
        const c = @cos(head.pitch);
        const s = @sin(head.pitch);
        const tilted = v(rolled.x, rolled.y * c + rolled.z * s, rolled.z * c - rolled.y * s);
        return @import("melee.zig").worldPoint(head.pos, head.face, 0, tilted);
    }

    fn between(behind: V, ahead: V) Head {
        return .{ .pos = ahead, .face = calc.dirXZ(behind, ahead), .pitch = calc.yawPitch(ahead.subtract(behind)).pitch };
    }

    pub fn uv(head: Head, band: wardrobe.Band, local: V) rl.Vector2 {
        return paper.glowUv(band, local, head.emission);
    }
};

pub const Jaw = [3]V;
pub const Pincers = [2]Jaw;

fn jaw(side: f32, opening: f32, lift: f32) Jaw {
    const angle = 1.28 * opening;
    const c = @cos(angle);
    const s = @sin(angle);
    return .{
        v(0.22 * side, 0.32 + lift, 0.23),
        v((0.22 + 0.12 * c + 0.27 * s) * side, 0.30 + lift, 0.23 + 0.27 * c - 0.12 * s),
        v((0.22 - 0.153 * c + 0.50 * s) * side, 0.27 + lift, 0.23 + 0.50 * c + 0.153 * s),
    };
}

fn plateWidth(n: f32) f32 {
    return 0.255 + 0.054 * @sin(n * std.math.pi / (joint_count - 1));
}

pub const Dig = struct {
    const rate = 8.0;
    phase: f32,
    strength: f32,

    pub fn stroke(time: f32, n: f32, side: f32) Dig {
        return .{
            .phase = @mod(time * rate - n * 0.21 + side * 0.25, 1),
            .strength = calc.window(time, 0, 0.06, 0.32, 0.50),
        };
    }

    fn rake(d: Dig, side: f32, sink: f32) V {
        const wave = d.phase * std.math.tau;
        const sweep = @sin(wave);
        const lift = @max(0, -@cos(wave));
        return v(side * 0.115 * sweep, @min(0.18, sink * buried_depth) + 0.10 * lift, -0.135 * sweep).scale(d.strength);
    }

    pub fn scatter(d: Dig, body: *const Body, i: usize, side: f32, dt: f32) ?struct { at: V, out: V } {
        if (d.strength < 0.5 or d.phase >= dt * rate) return null;
        var frame = Head.between(body[i + 1], body[i - 1]);
        frame.pos = body[i];
        const toe = v(side * (plateWidth(@floatFromInt(i)) + 0.34), 0, -0.19);
        const out = calc.rightXZ(frame.face).scale(side * 0.8).subtract(frame.face.scale(0.6));
        return .{ .at = frame.point(toe), .out = out };
    }
};

pub const Pose = struct {
    pos: V,
    face: V,
    body: ?Body = null,
    lead: End = .front,
    recoil: @import("foe.zig").Recoil = .{},
    slack: f32 = 0,
    stride: f32 = 0,
    leg_stride: [2]f32 = .{ 0, 0 },
    pace: f32 = 0,
    snap: paper.Strike = .idle,
    charging: bool = false,
    slain: f32 = 0,
    fate: u32 = 0,
    fitting: wardrobe.Fitting = .{},
    sink: f32 = 0,
    dig_time: f32 = 0,
    split: bool = false,
    // Emergence (0 to 1) unfolds both raised heads from the buried middle.
    emerge: ?f32 = null,

    fn legPhase(p: Pose, i: usize) f32 {
        return p.leg_stride[@intFromBool(i > middle)] - calc.number(i) * 1.34;
    }

    fn joints(p: Pose) Body {
        var body = p.body orelse restingBody(p.pos, p.face);
        for (&body) |*joint| joint.y -= p.sink * buried_depth;
        const coiled = p.curl();
        if (coiled > 0) for ([_]End{ .front, .back }) |end| coil(&body, end, coiled, curl_turn * p.curlSide(end));
        const scrunching = p.scrunch();
        if (scrunching > 0) {
            const center = body[middle];
            for (&body, 0..) |*joint, i| {
                const along = @as(f32, @floatFromInt(i)) / (joint_count - 1);
                joint.* = calc.offsetXZ(joint.*, center.subtract(joint.*), 0.34 * scrunching);
                joint.y += p.scrunchLift(along);
            }
        }
        const r = p.emerge orelse return body;
        const pivot = body[middle];
        const unfold = calc.ease(r, emerge_split, 1);
        const pivot_lift = -(@as(f32, middle) * spacing * @cos(fold_lean) + 0.25) * (1 - calc.ease(r, 0, emerge_split));
        for (&body, 0..) |*joint, i| {
            const reach = @abs(@as(f32, @floatFromInt(i)) - middle) * spacing;
            const out = if (i == middle) v(0, 0, 0) else calc.dirXZ(pivot, joint.*);
            const folded = pivot.add(out.scale(reach * @sin(fold_lean))).add(v(0, reach * @cos(fold_lean) + pivot_lift, 0));
            joint.* = rl.math.vector3Lerp(folded, joint.*, unfold);
        }
        return body;
    }

    pub fn eyeGlow(p: Pose) f32 {
        return if (p.split) 1 - calc.ease(p.slain, 0, writhe_time) else 1;
    }

    fn curl(p: Pose) f32 {
        return if (p.split) calc.ease(p.slain, writhe_time, writhe_time + curl_time) else 0;
    }

    fn collapse(p: Pose) f32 {
        return if (p.split) calc.ease(p.slain, writhe_time, writhe_time + curl_time * tuck_share) else 0;
    }

    fn curlSide(p: Pose, end: End) f32 {
        const body = p.body orelse restingBody(p.pos, p.face);
        const stump = body[end.index(end.half() - 1)];
        const along = calc.dirXZ(stump, body[end.index(end.half() - 2)]);
        return if (calc.dotXZ(calc.leftXZ(along), body[end.other().index(0)].subtract(stump)) > 0) -1 else 1;
    }

    fn roll(p: Pose, end: End, travel: f32) f32 {
        const rolled = calc.ease(p.slain, writhe_time + curl_time * roll_delay, writhe_time + curl_time);
        return if (p.split) -travel * p.curlSide(end) * rolled * std.math.pi / 2 else 0;
    }

    fn headFrame(p: Pose, body: *const Body, end: End) Head {
        var head = end.frame(body);
        head.roll = p.roll(end, 1);
        head.lay = head_lay;
        return p.attackHead(head, end);
    }

    fn attackHead(p: Pose, base: Head, end: End) Head {
        var head = base;
        const flinch = (if (end == p.lead) p.recoil.kick else 0.6 * p.recoil.follow) * (1 - p.collapse());
        head.pos = calc.offsetXZ(head.pos, head.face, -0.09 * flinch);
        if (end == p.lead) head.face = calc.Rotation.of(0.25 * p.recoil.side * (1 - p.collapse())).yaw(head.face);
        head.pitch += 0.19 * flinch;
        head.roll += (if (end == p.lead) @as(f32, 0.23) else -0.17) * (p.recoil.follow - p.recoil.rebound) * (1 - p.collapse());
        if (end == p.lead) {
            head.pos = calc.offsetXZ(head.pos, head.face, p.biteReach());
            const tilt: f32 = switch (p.snap) {
                .idle => 0,
                .windup => |t| if (p.charging)
                    -0.19 * chargeDip(t)
                else
                    0.26 * calc.ease(t, 0.05, rear_peak) - 0.45 * p.closure(t),
                .recover => |t| if (p.charging) 0 else -0.19 * (1 - calc.ease(t, 0, 0.66)) + 0.12 * calc.window(t, 0.24, 0.61, 0.63, 1),
            };
            head.pitch += tilt * p.strikeLeft();
        }
        return head;
    }

    fn biteReach(p: Pose) f32 {
        if (p.charging or p.split or p.emerge != null) return 0;
        return switch (p.snap) {
            .idle => 0,
            .windup => |t| std.math.lerp(-0.14 * calc.ease(t, 0, 0.50), 0.34, calc.ease(snapProgress(t, false), 0, 0.8)),
            .recover => |t| 0.34 * (1 - calc.ease(t, 0, 0.72)) - 0.08 * calc.window(t, 0.20, 0.51, 0.54, 0.95),
        };
    }

    fn braceWave(p: Pose, i: usize) f32 {
        const biting = switch (p.snap) {
            .recover => |t| p.strikeLeft() * calc.window(t - 0.075 * calc.number(p.lead.index(i) - 1), 0, 0.16, 0.19, 0.54),
            .idle, .windup => 0,
        };
        if (!p.split) return biting;
        const from_break = if (i <= middle) middle - i else i - middle - 1;
        const t = p.slain - 0.09 * calc.number(from_break);
        return @max(biting, calc.window(t, 0, 0.11, 0.13, 0.37));
    }

    fn scrunch(p: Pose) f32 {
        if (!p.charging) return 0;
        const crouch = switch (p.snap) {
            .windup => |progress| calc.window(progress, 0.04, 0.35, charge_launch_progress, snapStart(true)),
            else => 0,
        };
        return crouch * p.strikeLeft();
    }

    fn strikeLeft(p: Pose) f32 {
        return if (p.split) 1 - calc.ease(p.slain, 0, 0.2) else 1;
    }

    fn scrunchLift(p: Pose, along: f32) f32 {
        const arch = calc.arch(along);
        return 0.51 * p.scrunch() * arch * arch;
    }

    fn closure(p: Pose, progress: f32) f32 {
        return calc.ease(snapProgress(progress, p.charging), 0, 1);
    }

    fn opening(p: Pose, end: End) f32 {
        const rest = 0.23 + 0.08 * p.pace * @sin(p.stride * 0.7 + @as(f32, if (end == .front) 0 else 2.4));
        const brace = if (p.snap == .recover) calc.window(p.snap.recover, 0.26, 0.61, 0.68, 1) * p.strikeLeft() else 0;
        const amount = if (end != p.lead) rest + 0.39 * brace else switch (p.snap) {
            .idle => rest,
            .windup => |t| windup: {
                const width: f32 = if (p.charging) 0.72 else 1;
                const open_at = if (p.charging) charge_launch_progress else rear_peak;
                break :windup std.math.lerp(rest, width, calc.ease(t, 0.03, open_at)) * (1 - p.closure(t));
            },
            .recover => |t| rest * calc.ease(t, 0.16, 1),
        };
        if (!p.split) return amount;
        const age = p.slain - (if (end == p.lead) @as(f32, 0.12) else 0.36);
        const spasm = calc.window(age, 0, 0.12, 0.16, 0.33) + 0.46 * calc.window(age, 0.38, 0.47, 0.49, 0.67);
        const slack = std.math.lerp(amount, 0.04, calc.ease(p.slain, 0, 0.26));
        return (slack + 0.52 * spasm) * (1 - p.collapse());
    }

    fn headLift(p: Pose, end: End) f32 {
        const raise = if (end != p.lead) 0 else switch (p.snap) {
            .idle => 0,
            .windup => |t| if (p.charging)
                -0.08 * chargeDip(t)
            else
                0.13 * calc.ease(t, 0.03, rear_peak) - 0.12 * p.closure(t),
            .recover => |t| if (p.charging) 0 else 0.01 * (1 - calc.ease(t, 0, 0.7)),
        };
        return std.math.lerp(raise - 0.07 * p.scrunch() - 0.10 * p.slack, -0.14, p.collapse());
    }

    pub fn pincers(p: Pose, base: Head, end: End) Pincers {
        return p.posedPincers(p.attackHead(base, end), end);
    }

    fn posedPincers(p: Pose, head: Head, end: End) Pincers {
        var jaws: Pincers = undefined;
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
        return .{ .center = center, .radius = radius + 0.93 + @max(0, p.biteReach()) };
    }
};

const Figure = paper.Figure(Head);
const shell = wardrobe.Part.centipede_shell.pigment();
const legs = wardrobe.Part.centipede_legs.pigment();
const pincer_color = wardrobe.Part.centipede_pincers.pigment();
const wound: u24 = 0xb4d896;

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

const jaw_sides = 6;
const jaw_segments = 4;
const eye_color: u24 = 0xffc24a;
const dull_eye: u24 = 0x8a6d45;

fn mandible(points: Jaw, t: f32) V {
    const base = points[0].scale(2 * t * t - 3 * t + 1);
    const knuckle = points[1].scale(4 * t - 4 * t * t);
    return base.add(knuckle).add(points[2].scale(2 * t * t - t));
}

fn mandibleRadius(t: f32) f32 {
    return if (t < 0.5) std.math.lerp(0.12, 0.105, 2 * t) else std.math.lerp(0.10, 0.024, 2 * t - 1);
}

fn eyeCenter(side: f32, lift: f32) V {
    return v(side * 0.238, 0.452 + lift, 0.185);
}

fn appendHead(p: Figure, pose: Pose, end: End, tell: bool) void {
    const lift = pose.headLift(end);
    plate(p.painted(.centipede_shell), lift, 0.39, 0.34, 0.49, paper.tintHex(shell, 1.16));
    const glow = pose.eyeGlow();
    var iris = p.banded(wardrobe.eye_glow_band);
    iris.map.emission = glow;
    const iris_color = if (tell and end == pose.lead) paper.tell_glow else wardrobe.blendHex(dull_eye, eye_color, glow);
    for ([_]f32{ -1, 1 }) |side| {
        const points = jaw(side, pose.opening(end), lift);
        const claw = p.painted(.centipede_pincers);
        for (0..jaw_segments) |k| {
            const a: f32 = @as(f32, @floatFromInt(k)) / jaw_segments;
            const b: f32 = @as(f32, @floatFromInt(k + 1)) / jaw_segments;
            const color = if (a < 0.5) pincer_color else paper.tintHex(pincer_color, 1.32);
            paper.rod(claw, jaw_sides, mandible(points, a), mandible(points, b), mandibleRadius(a), mandibleRadius(b), color);
        }
        const eye = eyeCenter(side, lift);
        iris.rod(eye.add(v(-side * 0.02, -0.014, -0.015)), eye.add(v(side * 0.02, 0.013, 0.015)), 0.071, 0.042, iris_color);
    }
}

pub fn eyes(pose: Pose) [4]V {
    const body = pose.joints();
    var points: [4]V = undefined;
    for ([_]End{ .front, .back }, 0..) |end, e| {
        const head = pose.headFrame(&body, end);
        for ([_]f32{ -1, 1 }, 0..) |side, s| points[2 * e + s] = head.point(eyeCenter(side, pose.headLift(end)));
    }
    return points;
}

pub fn dress(pose: Pose, look: paper.FoeLook, mesh: *paper.Mesh) void {
    _ = mesh.start();
    const body = pose.joints();
    const joints = pose.collapse();
    const scrunch = pose.scrunch();
    const tuck = @max(joints, 0.86 * scrunch, 0.59 * pose.slack);
    const pace = pose.pace * (1 - @max(joints, scrunch));
    const neck_shift = pose.lead.frame(&body).face.scale(0.28 * pose.biteReach());
    const fall_side: f32 = if (pose.fate & 1 == 0) 1 else -1;
    for (body[1 .. joint_count - 1], 1..) |pos, i| {
        const broken_ahead = pose.split and i == middle + 1;
        const broken_behind = pose.split and i == middle;
        var map = Head.between(body[if (broken_behind) i else i + 1], body[if (broken_ahead) i else i - 1]);
        const n: f32 = @floatFromInt(i);
        const width = plateWidth(n);
        map.pos = if (i == pose.lead.index(1)) pos.add(neck_shift) else pos;
        map.roll = if (i <= middle) pose.roll(.front, 1) else pose.roll(.back, -1);
        map.lay = width;
        const p = Figure{ .map = map, .mesh = mesh, .flash = look.flash, .fitting = pose.fitting };
        const phase = pose.legPhase(i);
        const brace = pose.braceWave(i);
        const lift = 0.035 * pace * @sin(phase) - 0.09 * joints - 0.07 * scrunch + 0.13 * brace;
        plate(p.painted(.centipede_shell), lift, width, 0.295, 0.36, paper.tintHex(shell, 0.91 + 0.07 * @cos(n * 2.6)));
        if (broken_ahead or broken_behind) {
            const toward: f32 = if (broken_ahead) 1 else -1;
            p.plain().rod(v(0, 0.19 + lift, 0.11 * toward), v(0, 0.19 + lift, 0.19 * toward), 0.16, 0.12, wound);
        }
        const leg = p.painted(.centipede_legs);
        for ([_]f32{ -1, 1 }) |side| {
            const cycle = phase + (if (side < 0) @as(f32, std.math.pi) else 0);
            const dig = Dig.stroke(pose.dig_time, n, side);
            const walk = pace * (1 - dig.strength);
            const step = @import("creature_figure.zig").step(cycle, std.math.tau / cadence);
            const ahead = step.ahead * walk;
            const reach = step.lift * walk;
            const rake = if (dig.strength > 0) dig.rake(side, pose.sink) else v(0, 0, 0);
            const hip = v(side * (width - 0.06), 0.20 + lift, 0.035);
            const knee = v(side * (width + 0.20 - 0.24 * tuck + 0.15 * brace + 0.045 * reach), 0.23 - 0.19 * tuck + 0.20 * brace + 0.072 * reach, -0.06 + ahead * 0.65).add(rake.scale(0.58));
            const foot_drop = 0.65 * pose.scrunchLift(n / (joint_count - 1));
            const toe = v(side * (width + 0.34 - 0.46 * tuck + 0.078 * reach), 0.015 - foot_drop + 0.13 * reach, -0.19 + ahead + joints * fall_side * side * 0.14).add(rake);
            leg.rod(hip, knee, 0.049, 0.034, legs);
            leg.rod(knee, toe, 0.038, 0.012, paper.tintHex(legs, 0.78));
        }
    }
    for ([_]End{ .front, .back }) |end| {
        const p = Figure{ .map = pose.headFrame(&body, end), .mesh = mesh, .flash = look.flash, .fitting = pose.fitting };
        appendHead(p, pose, end, look.tell);
    }
}

test "centipede feet stay planted across a change of lead" {
    const area = try @import("game_fixture.zig").arenaWith(&.{});
    defer area.destroy();
    var foe = @import("foe.zig").Foe.spawn(.twinned_centipede, calc.zero);
    foe.initMotion(area);
    const c = &foe.centipede_motion.?;
    c.enter(.surface);
    for (&c.body, 0..) |*q, i| q.* = v(0, 0, (middle - calc.number(i)) * spacing);
    const joint = 2;
    c.leg_stride = @splat(1.34 * joint + 0.5);
    var initial: ?f32 = null;
    for (0..20) |i| {
        if (i == 10) c.reverse(&foe);
        const head = c.lead.frame(&c.body);
        try std.testing.expect(c.move(head.pos.add(head.face.scale(0.025)), area));
        const phase = foe.centipedePose().legPhase(joint);
        const step = @import("creature_figure.zig").step(phase, std.math.tau / cadence);
        const toe = c.body[joint].z + step.ahead;
        try std.testing.expectEqual(@as(f32, 0), step.lift);
        try std.testing.expectApproxEqAbs(initial orelse toe, toe, 0.0001);
        initial = toe;
    }
}

test "centipede knees brace from either lead and both severed ends" {
    var p = Pose{ .pos = calc.zero, .face = v(0, 0, 1), .snap = .{ .recover = 0.17 } };
    for ([_]End{ .front, .back }) |lead| {
        p.lead = lead;
        try std.testing.expect(p.braceWave(lead.index(1)) > 0.9 and p.braceWave(lead.index(6)) == 0);
    }
    p.split = true;
    const struck = p.braceWave(p.lead.index(1));
    try std.testing.expect(struck > 0.9);
    p.slain = 0.12;
    try std.testing.expect(p.braceWave(p.lead.index(1)) < struck);
    p.snap = .idle;
    try std.testing.expect(p.braceWave(middle) == 1 and p.braceWave(middle + 1) == 1);
    try std.testing.expect(p.braceWave(1) == 0 and p.braceWave(joint_count - 2) == 0);
    p.slain = writhe_time;
    for (1..joint_count - 1) |i| try std.testing.expectEqual(@as(f32, 0), p.braceWave(i));
}

test "twinned centipede pincer contacts pitch with either drawn head on a slope" {
    var body = restingBody(v(0, 0, 0), v(0, 0, 1));
    body[End.front.index(0)].y += 0.2;
    body[End.back.index(0)].y -= 0.2;
    const pose = Pose{ .pos = body[middle], .face = v(0, 0, 1), .body = body };
    for ([_]End{ .front, .back }, [_]f32{ 1, -1 }) |end, sign| {
        const head = end.frame(&body);
        try std.testing.expect(head.pitch * sign > 0);
        const jaws = pose.pincers(head, end);
        const rendered = pose.posedPincers(pose.headFrame(&body, end), end);
        try std.testing.expectEqual(rendered, jaws);
    }
}

test "a twinned centipede charge arches and compresses before its jaws close" {
    var charge = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .charging = true };
    const flat = charge.joints();
    charge.snap = .{ .windup = charge_launch_progress };
    const folded = charge.joints();
    try std.testing.expectEqual(@as(f32, 1), charge.scrunch());
    try std.testing.expect(folded[middle].y > flat[middle].y + 0.5);
    try std.testing.expect(calc.distXZ(folded[0], folded[joint_count - 1]) < 0.7 * calc.distXZ(flat[0], flat[joint_count - 1]));
    try std.testing.expect(charge.opening(.front) > 0.7);
    var slain = charge;
    slain.split = true;
    try std.testing.expectEqual(charge.scrunch(), slain.scrunch());
    slain.slain = 0.1;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), slain.scrunch(), 0.0001);
    slain.slain = 0.2;
    try std.testing.expectEqual(@as(f32, 0), slain.scrunch());
    charge.snap = .{ .windup = snapStart(true) };
    try std.testing.expectEqual(@as(f32, 0), charge.scrunch());
    try std.testing.expectEqual(flat, charge.joints());
    try std.testing.expect(charge.opening(.front) > 0.7);
    charge.snap = .{ .windup = 1 };
    try std.testing.expectEqual(@as(f32, 0), charge.opening(.front));
}

test "a twinned centipede bite opens wide, thrusts closed and retracts" {
    var pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1) };
    const body = pose.joints();
    for ([_]End{ .front, .back }) |end| {
        pose.lead = end;
        pose.snap = .idle;
        const head = end.frame(&body);
        const rest = pose.pincers(head, end);
        pose.snap = .{ .windup = 0.68 };
        const open = pose.pincers(head, end);
        try std.testing.expect(calc.distXZ(open[0][2], open[1][2]) > 1.5 * calc.distXZ(rest[0][2], rest[1][2]));
        try std.testing.expect(open[0][2].y > rest[0][2].y + 0.2);
        pose.snap = .{ .windup = 1 };
        const closed = pose.pincers(head, end);
        try std.testing.expect(calc.distXZ(closed[0][2], closed[1][2]) < 0.16);
        try std.testing.expect(calc.dotXZ(closed[0][2].subtract(rest[0][2]), head.face) > 0.3);
        try std.testing.expectEqual(closed, pose.posedPincers(pose.headFrame(&body, end), end));
        pose.snap = .{ .recover = 0 };
        for (closed, pose.pincers(head, end)) |before, after| {
            for (before, after) |a, b| try std.testing.expect(a.subtract(b).length() < 0.0001);
        }
        pose.snap = .{ .recover = 1 };
        try std.testing.expectEqual(rest, pose.pincers(head, end));
    }
}

test "twinned centipede ellipse has a bounded radius and joins its reverse curve tangentially" {
    const start = v(2, 0, -3);
    const face = v(0, 0, 1);
    var arc = Arc{ .origin = start, .face = face, .turn = 1, .short = Arc.min_short, .end = 2.1 };
    const minimum_radius = Arc.min_short / Arc.aspect;
    var previous_face = face;
    var previous_pos = start;
    while (arc.angle < arc.end) {
        const pos = arc.advance(0.025);
        const heading = arc.heading();
        const angle = @abs(calc.angleXZ(previous_face, heading));
        try std.testing.expect(angle <= calc.distXZ(previous_pos, pos) / minimum_radius + 0.0001);
        try std.testing.expect(calc.dotXZ(calc.dirXZ(previous_pos, pos), previous_face) > 0.998);
        previous_pos = pos;
        previous_face = heading;
    }
    var other = Arc{ .origin = previous_pos, .face = previous_face, .turn = -arc.turn, .short = 1.7, .end = 1.3 };
    const next = other.advance(0.10);
    try std.testing.expect(calc.dotXZ(previous_face, calc.dirXZ(previous_pos, next)) > 0.998);
    try std.testing.expect(calc.dotXZ(calc.leftXZ(previous_face), next.subtract(previous_pos)) < 0);
}

test "twinned centipede erupts folded with both heads up, then unfolds flat" {
    const pos = v(1, 0.5, 2);
    const flat = Pose{ .pos = pos, .face = v(0, 0, 1) };
    const resting = flat.joints();
    var pose = flat;
    pose.emerge = 0;
    for (pose.joints()) |joint| try std.testing.expect(joint.y < pos.y);
    pose.emerge = emerge_split;
    const folded = pose.joints();
    for ([_]End{ .front, .back }) |end| try std.testing.expect(folded[end.index(0)].y > pos.y + 1);
    try std.testing.expect(folded[middle].y <= pos.y + 0.0001);
    try std.testing.expect(calc.distXZ(folded[0], folded[joint_count - 1]) < calc.distXZ(resting[0], resting[joint_count - 1]) / 2);
    pose.emerge = 1;
    for (pose.joints(), resting) |joint, rest| try std.testing.expect(rl.math.vector3Distance(joint, rest) < 0.0001);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ 0.2, emerge_split, 0.7 }) |r| {
        pose.emerge = r;
        dress(pose, .{}, &mesh);
        for (mesh.vertices.items) |vertex| try std.testing.expect(pose.bounds().contains(vertex.p));
    }
}

test "both severed centipede heads twitch in turn and close before the roll" {
    const Study = @import("mesh_study.zig").Study("severed", 352);
    var frames = try Study.open("REVERIE_FINISH_FRAMES", calc.zero);
    defer if (frames) |*s| s.deinit();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]End{ .front, .back }) |lead| {
        var p = Pose{ .pos = calc.zero, .face = v(0, 0, 1), .lead = lead, .split = true };
        for ([_]f32{ 0, 0.26, 0.5, 0.60, 0.84, writhe_time }, 0..) |age, i| {
            p.slain = age;
            if (i == 1) try std.testing.expect(p.opening(lead) > 0.5 and p.opening(lead.other()) < 0.1);
            if (i == 2) try std.testing.expect(p.opening(lead.other()) > 0.5 and p.opening(lead) < 0.1);
            if (i == 5) try std.testing.expect(p.opening(.front) < 0.05 and p.opening(.back) < 0.05);
            dress(p, .{}, &mesh);
            for (mesh.vertices.items) |vertex| try std.testing.expect(p.bounds().contains(vertex.p));
            if (frames) |*s| try s.add(&.{&mesh}, lead == .back and i == 5);
        }
    }
}

test "slain twinned centipede iris emission and color fade together" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .split = true };
    var previous_emission: f32 = 2;
    var previous_red: u16 = 256;
    for ([_]f32{ 0, 0.49, 0.51, 1 }) |fraction| {
        pose.slain = fraction * writhe_time;
        dress(pose, .{}, &mesh);
        const expected = pose.eyeGlow();
        for (mesh.vertices.items) |vertex| {
            if (wardrobe.bandAt(vertex.uv.x) != wardrobe.eye_glow_band) continue;
            try std.testing.expectEqual(expected, vertex.uv.y);
            try std.testing.expect(vertex.uv.y < previous_emission and vertex.c.r < previous_red);
            previous_emission = vertex.uv.y;
            previous_red = vertex.c.r;
            break;
        } else return error.MissingCentipedeEye;
    }
}

test "slain twinned centipede halves curl up on their sides, bellies inward and away from each other" {
    const bent = restingBody(v(3, 1, -2), v(0.6, 0, 0.8));
    var crossed = bent;
    for (crossed[middle + 1 ..]) |*joint| joint.* = joint.add(v(0, 0, 1.4));
    for ([_]Body{ bent, crossed, restingBody(v(-1, 0, 4), v(-1, 0, 0)) }) |body| {
        var pose = Pose{ .pos = body[middle], .face = v(0, 0, 1), .body = body, .split = true, .slain = writhe_time };
        const straight = pose.joints();
        pose.slain = corpse_hold;
        const curled = pose.joints();
        for ([_]End{ .front, .back }) |end| {
            const stump = end.index(end.half() - 1);
            try std.testing.expect(calc.distXZ(curled[end.index(0)], curled[stump]) < 0.8 * calc.distXZ(straight[end.index(0)], straight[stump]));
            const far = end.other();
            const left = calc.leftXZ(calc.dirXZ(straight[stump], straight[end.index(end.half() - 2)]));
            const toward_other = calc.dotXZ(left, straight[far.index(0)].subtract(straight[stump]));
            try std.testing.expect(toward_other * calc.dotXZ(left, curled[end.index(0)].subtract(curled[stump])) < 0);
            var center = v(0, 0, 0);
            for (0..end.half()) |d| center = center.add(curled[end.index(d)].scale(1 / @as(f32, @floatFromInt(end.half()))));
            const head = pose.headFrame(&curled, end);
            const belly = head.point(v(0, 0, 0.1)).subtract(head.point(v(0, 0.4, 0.1)));
            try std.testing.expect(@abs(belly.y) < 0.001);
            try std.testing.expect(calc.dotXZ(belly, center.subtract(head.pos)) > 0);
        }
    }
}

test "digging feet rake outward in alternating waves and lift on the return" {
    const body = restingBody(v(0, 0, 0), v(0, 0, 1));
    const dt = @import("sim_time.zig").tick;
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var rakes: usize = 0;
    for (1..@import("sim_time.zig").ticksOf(dive_time)) |i| {
        const age = @as(f32, @floatFromInt(i)) * dt;
        const sink = Burrow.diving.sink(age);
        const a = Dig.stroke(age, 3, 1);
        const b = Dig.stroke(age, 3, -1);
        if (a.scatter(&body, 3, 1, dt)) |stroke| {
            const prev = Dig.stroke(age - dt, 3, 1).rake(1, sink);
            const toe = a.rake(1, sink);
            try std.testing.expect(toe.x > prev.x and toe.z < prev.z);
            try std.testing.expect(b.rake(-1, sink).y > toe.y + 0.04);
            try std.testing.expect(calc.dotXZ(stroke.at.subtract(body[3]), stroke.out) > 0);
            try std.testing.expect(Dig.stroke(age, 4, 1).scatter(&body, 4, 1, dt) == null);
            rakes += 1;
        }
        const pose = Pose{ .pos = body[middle], .face = v(0, 0, 1), .dig_time = age, .sink = sink };
        dress(pose, .{}, &mesh);
        const bounds = pose.bounds();
        for (mesh.vertices.items) |vertex| try std.testing.expect(bounds.contains(vertex.p));
    }
    try std.testing.expect(rakes >= 3);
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
        for ([_]f32{ 0, 0.2, writhe_time, writhe_time + curl_time * 0.3, writhe_time + curl_time * 0.6, corpse_hold }) |age| {
            pose.slain = age;
            pose.split = age > 0;
            pose.fate = @as(u32, @intFromEnum(end)) * 13;
            dress(pose, .{ .tell = true }, &mesh);
            try std.testing.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |vertex| {
                try std.testing.expect(pose.bounds().contains(vertex.p));
                try std.testing.expect(vertex.p.y >= pos.y - 0.015);
            }
        }
    }
}
