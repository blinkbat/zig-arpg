const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const Item = @import("progression.zig").Item;
const Rotation = calc.Rotation;
const along = @import("paper.zig").along;
const V = rl.Vector3;
const v = V.init;
pub const light_start: f32 = 0.28;
pub const light_end: f32 = 0.56;
pub const light_recover: f32 = 0.62;
pub const heavy_start: f32 = 0.38;
pub const heavy_active_start: f32 = 0.47;
pub const heavy_end: f32 = 0.62;

pub const Swing = struct { start: f32, end: f32 };

pub fn swing(strong: bool) Swing {
    return if (strong) .{ .start = heavy_start, .end = heavy_end } else .{ .start = light_start, .end = light_end };
}

pub const shoulder_y: f32 = 1.14;
const strike_shoulder_y: f32 = 1.1;
pub const blade_base_offset: f32 = 0.17;
pub const mace_head_end: f32 = 0.64;
pub const poleaxe_head_end: f32 = 1.27;
const poleaxe_swipe_allowance: f32 = 0.04;
pub const spear_tip: f32 = 1.58;
pub const spear_head: f32 = 1.28;
pub const upper_arm_length: f32 = 0.261;
pub const forearm_length: f32 = 0.249;
pub const wrist_to_grip: f32 = 0.082;
pub const max_arm_span = upper_arm_length + forearm_length - 0.009;
const min_arm_span: f32 = 0.095;

pub fn armSpan(distance: f32) f32 {
    return std.math.clamp(distance, min_arm_span, max_arm_span);
}
pub const chest_pivot = v(0, 0.82, 0);
pub const pitch_pivot_y: f32 = 0.79;

pub fn shoulderSocket(side: f32) V {
    return v(side * 0.282, shoulder_y, 0);
}

pub fn chestPoint(point: V, bend: Rotation, twist: Rotation, breath: f32) V {
    var posed = twist.yaw(bend.pitchAbout(point, chest_pivot.y));
    posed.y += breath;
    return posed;
}

pub fn torsoPoint(point: V, bend: Rotation, twist: Rotation, breath: f32) V {
    return rl.math.vector3Lerp(point, chestPoint(point, bend, twist, breath), calc.ramp(point.y, 0.70, 1.10));
}

pub fn wristAt(shoulder: V, hand: V, axis: V) V {
    const toward = rl.math.vector3Normalize(shoulder.subtract(hand));
    const back = rl.math.vector3Normalize(along(toward, axis, -0.8 * rl.math.vector3DotProduct(toward, axis)));
    return along(hand, back, wrist_to_grip);
}

pub fn fitGrip(shoulder: V, grip: V, axis: V) V {
    var hand = grip;
    for (0..2) |_| {
        const offset = wristAt(shoulder, hand, axis).subtract(shoulder);
        const distance = rl.math.vector3Length(offset);
        const span = armSpan(distance);
        if (span == distance) break;
        const direction = if (distance > 0.0001) offset.scale(1 / distance) else v(0, -1, 0);
        hand = along(hand, direction, span - distance);
    }
    return hand;
}

pub const Stroke = struct {
    yaw: f32,
    pitch: f32,
    reach: f32,
    hand: ?V = null,
    roll: f32 = 0,
    twist: f32 = 0,
    bend: f32 = 0,
    tilt: f32 = 0,
    dip: f32 = 0,
    brace: f32 = 0,

    pub fn axis(s: Stroke) V {
        return calc.heading(s.yaw, s.pitch);
    }
    pub fn grip(s: Stroke) V {
        if (s.hand) |hand| return hand;
        const a = s.axis();
        return v(0.40 + 0.16 * a.x, 0.88 + 0.23 * a.y, 0.14 + 0.30 * a.z);
    }
    pub fn fittedBlade(s: Stroke, left: bool, breath: f32) FittedBlade {
        const side: f32 = if (left) -1 else 1;
        const shoulder = torsoPoint(shoulderSocket(side), .of(s.bend), .of(side * s.twist), breath);
        const direction = inHand(s.axis(), left);
        return .{ .grip = fitGrip(shoulder, inHand(s.grip(), left), direction), .axis = direction, .reach = s.reach };
    }
    pub fn localEdge(s: Stroke, fraction: f32) V {
        return bladeAt(s.grip(), s.axis(), s.reach, fraction);
    }
    pub fn edgeDirection(s: Stroke) V {
        const f = calc.frame(s.yaw, s.pitch);
        return rl.math.vector3Add(rl.math.vector3Scale(f.up, -@cos(s.roll)), rl.math.vector3Scale(f.right, @sin(s.roll)));
    }
};

const FittedBlade = struct {
    grip: V,
    axis: V,
    reach: f32,

    pub fn point(blade: FittedBlade, fraction: f32) V {
        return bladeAt(blade.grip, blade.axis, blade.reach, fraction);
    }
};

pub fn bladeAt(grip: V, axis: V, reach: f32, fraction: f32) V {
    return rl.math.vector3Add(grip, rl.math.vector3Scale(axis, blade_base_offset + reach * fraction));
}

pub fn swipeReach(item: Item, sword_reach: f32) f32 {
    return switch (item) {
        .mace => mace_head_end - blade_base_offset,
        .poleaxe => poleaxe_head_end - blade_base_offset + poleaxe_swipe_allowance,
        .spear => spear_tip - blade_base_offset,
        .sword, .bow, .wand, .staff, .buckler, .empty => sword_reach,
    };
}

pub fn inHand(point: V, left: bool) V {
    return if (left) v(-point.x, point.y, point.z) else point;
}

pub fn heroPose(hand: V, yaw: f32, pitch: f32, roll: f32) Stroke {
    return .{ .hand = hand, .yaw = yaw, .pitch = pitch, .roll = roll, .reach = 1.10 };
}

pub const carry = heroPose(v(0.39, 0.72, 0.14), 0.43, -0.39, 0);

pub fn blend(a: Stroke, b: Stroke, u: f32) Stroke {
    return heroPose(rl.math.vector3Lerp(a.grip(), b.grip(), u), std.math.lerp(a.yaw, b.yaw, u), std.math.lerp(a.pitch, b.pitch, u), std.math.lerp(a.roll, b.roll, u));
}

const ease = calc.ease;

const rad = std.math.degreesToRadians;
const mul = rl.math.matrixMultiply;
const transform = rl.math.vector3Transform;
const grip_pitch = rad(@as(f32, 34));
const grip_out = rad(@as(f32, 8));
const blade_axis = v(@sin(grip_pitch) * @sin(grip_out), -@cos(grip_pitch), @sin(grip_pitch) * @cos(grip_out));
const blade_edge = v(-@cos(grip_pitch) * @sin(grip_out), -@sin(grip_pitch), -@cos(grip_pitch) * @cos(grip_out));
fn rx(deg: f32) rl.Matrix {
    return rl.math.matrixRotateX(rad(deg));
}
fn ry(deg: f32) rl.Matrix {
    return rl.math.matrixRotateY(rad(deg));
}
fn rz(deg: f32) rl.Matrix {
    return rl.math.matrixRotateZ(rad(deg));
}

fn bump(t: f32, lo: f32, hi: f32) f32 {
    const mid = (lo + hi) * 0.5;
    return calc.window(t, lo, mid, mid, hi);
}

// Soulslike's shoulder-to-wrist rotation chain, mirrored to sword-side +X at this character's arm lengths.
const SwordArm = struct {
    shoulder: rl.Matrix,
    elbow: f32,
    wrist: rl.Matrix,
    grip_turn: f32 = 0,
    twist: f32,
    bend: f32,
    tilt: f32,
    dip: f32,

    fn stroke(a: SwordArm, weight: f32) Stroke {
        const chest = mul(rx(a.bend), ry(a.twist));
        const upper = mul(a.shoulder, chest);
        const fore = mul(rx(-a.elbow), upper);
        const wrist = mul(a.wrist, fore);
        const socket = rl.math.vector3Add(chest_pivot, transform(rl.math.vector3Subtract(shoulderSocket(1), chest_pivot), chest));
        const elbow = rl.math.vector3Add(socket, transform(v(0, -upper_arm_length, 0), upper));
        const hand = rl.math.vector3Add(rl.math.vector3Add(elbow, transform(v(0, -forearm_length, 0), fore)), transform(v(0, -0.065, 0.008), wrist));
        const held = mul(rx(a.grip_turn), wrist);
        // Retarget the resting grip in wrist space so the recovery never interpolates opposing blade directions.
        const inverse_rest = mul(rz(-9), rx(6));
        const rest_axis = transform(carry.axis(), inverse_rest);
        const dir = rl.math.vector3Normalize(transform(rl.math.vector3Lerp(rest_axis, blade_axis, weight), held));
        const angles = calc.yawPitch(dir);
        var s = heroPose(rl.math.vector3Lerp(carry.grip(), hand, weight), angles.yaw, angles.pitch, 0);
        const rest_edge = transform(carry.edgeDirection(), inverse_rest);
        const across = transform(rl.math.vector3Lerp(rest_edge, blade_edge, weight), held);
        s.roll = std.math.atan2(rl.math.vector3DotProduct(across, calc.frame(angles.yaw, 0).right), rl.math.vector3DotProduct(across, s.edgeDirection()));
        s.twist = rad(a.twist);
        s.bend = rad(a.bend);
        s.tilt = rad(a.tilt);
        s.dip = a.dip;
        s.brace = weight;
        return s;
    }
};

pub const Cut = enum {
    fore,
    back,

    fn side(c: Cut) f32 {
        return if (c == .back) -1 else 1;
    }

    fn cock(c: Cut) f32 {
        return if (c == .back) 0.62 else 1;
    }
};

pub fn light(t: f32, cut: Cut) Stroke {
    const rec = 1 - ease(t, light_recover, 1);
    const wind = ease(t, 0, light_start) * rec;
    const pelvis = ease(t, light_start, 0.48) * rec;
    const chest = ease(t, 0.31, 0.51) * rec;
    const elbow = ease(t, light_start, 0.36) * rec;
    const wrist = ease(t, 0.34, 0.54) * rec;
    const over = 6 * bump(t, 0.54, 0.77);
    const side = cut.side();
    const back = 72 * cut.cock();
    const sweep = side * (back * wind - (back + 64) * ease(t, 0.31, 0.55) * rec - 0.9 * over);
    const level = ease(t, 0.05, light_start) * rec;
    const arm = SwordArm{
        .twist = side * (26 * wind - 50 * pelvis + 1.35 * (26 * wind - 50 * chest) - over),
        .bend = 5 * chest,
        .tilt = 1.5 * chest,
        .dip = 0.029 * wind + 0.027 * pelvis,
        .shoulder = mul(mul(rx(-55 * wind - 24 * ease(t, 0.22, 0.30) * rec), ry(sweep)), rz(9 + 10 * wind)),
        .elbow = 6 + 90 * wind - 88 * elbow,
        .wrist = mul(mul(ry(side * -90 * level), rx(-10 * level)), rz(side * (-18 * wind + 30 * wrist))),
        .grip_turn = 34 * level,
    };
    return arm.stroke(wind);
}

pub fn heavy(t: f32) Stroke {
    const rec = 1 - ease(t, 0.72, 1);
    const wind = ease(t, 0, 0.34) * rec;
    const pelvis = ease(t, heavy_start, 0.52) * rec;
    const chest = ease(t, 0.405, 0.545) * rec;
    const shoulder = ease(t, 0.43, 0.57) * rec;
    const elbow = ease(t, 0.455, 0.595) * rec;
    const wrist = ease(t, 0.48, heavy_end) * rec;
    const gather = ease(t, 0.29, 0.43) * (1 - shoulder) * rec;
    const recoil = bump(t, 0.57, 0.72) * rec;
    const arm = SwordArm{
        .twist = 11 * wind - 22 * pelvis,
        .bend = -10 * wind + 26 * chest,
        .tilt = 9 * pelvis,
        .dip = 0.036 * wind + 0.054 * pelvis - 0.014 * recoil,
        .shoulder = mul(rx(-158 * wind - 9 * gather + 120 * shoulder + 7 * recoil), rz(9 + 8 * wind - 58 * wind * (1 - shoulder))),
        .elbow = 6 + 86 * wind + 5 * gather - 82 * elbow,
        .wrist = rx(22 * wind - 50 * wrist + 8 * recoil),
    };
    return arm.stroke(wind);
}

pub fn thrustContact(strong: bool) f32 {
    const strikes = @import("hero_action.zig");
    return (if (strong) strikes.heavy_strike else strikes.light_strike).contact;
}

pub fn thrust(t: f32, strong: bool) Stroke {
    const release = swing(strong).start;
    const contact = thrustContact(strong);
    const draw = calc.window(t, 0, release, release, contact);
    const drive = calc.window(t, release, contact, contact + 0.045, 0.93);
    const ready = calc.window(t, 0, release, 0.72, 1);
    var stroke = blend(carry, heroPose(v(0.17, 1.06, 0.23), -0.08, 0.01, 0), ready);
    stroke.hand = stroke.grip().add(v(0.12 * draw - 0.05 * drive, -0.07 * draw, -0.30 * draw + 0.42 * drive));
    stroke.twist = 0.29 * draw - 0.23 * drive;
    stroke.bend = 0.12 * drive;
    stroke.tilt = 0.08 * drive;
    stroke.brace = @max(draw, drive);
    return stroke;
}

pub fn attackStroke(weapon: Item, t: f32, strong: bool, cut: Cut) Stroke {
    if (weapon == .spear) return thrust(t, strong);
    return if (strong) heavy(t) else light(t, cut);
}

pub fn posePoint(local: V, tilt: f32) V {
    return calc.Rotation.of(tilt).pitchAbout(local, pitch_pivot_y);
}

pub const body_span = [2]f32{ 0.04, 1.70 };
const edge_slop: f32 = 0.13;

pub const CuttingEdge = struct {
    from: V,
    to: V,
    hand: V,
    shoulder: V,

    pub fn forAttack(pos: V, facing: V, weapon: Item, t: f32, strong: bool, left: bool, breath: f32) ?CuttingEdge {
        if (weapon != .spear and !(weapon == .sword and strong)) return null;
        var s = attackStroke(weapon, t, strong, .fore);
        s.reach = swipeReach(weapon, s.reach);
        const frame = bodyFrame(pos, facing, s.tilt, -s.dip);
        const blade = s.fittedBlade(weapon != .spear and left, breath);
        return .{
            .from = frame.point(blade.point(0)),
            .to = frame.point(blade.point(1)),
            .hand = frame.point(blade.grip),
            .shoulder = v(pos.x, pos.y + strike_shoulder_y, pos.z),
        };
    }

    pub fn touches(s: CuttingEdge, target: V, girth: f32, span: ?[2]f32, area: *arena.Arena) bool {
        const dy = s.to.y - s.from.y;
        const heights = span orelse body_span;
        const low = target.y + heights[0];
        const high = target.y + heights[1];
        const to_y = if (@abs(dy) > 0.00001) s.to.y else s.from.y;
        var height = arena.Interval{};
        if (!height.slab(s.from.y, to_y, low, high)) return false;
        const edge = calc.closestPointXZ(s.from, s.to, target, height.low, height.high);
        const reach = girth + edge_slop;
        if (calc.distSquaredXZ(edge, target) > reach * reach) return false;
        return area.clearStrike(s.shoulder, s.hand) and area.clearStrike(s.hand, edge) and
            area.clearStrike(edge, v(target.x, edge.y, target.z));
    }
};

pub fn worldPoint(pos: V, face: V, bob: f32, p: V) V {
    return v(pos.x + p.x * face.z + p.z * face.x, pos.y + p.y + bob, pos.z + p.z * face.z - p.x * face.x);
}

pub fn localPoint(pos: V, face: V, at: V) V {
    const d = at.subtract(pos);
    return v(-calc.dotXZ(d, calc.leftXZ(face)), d.y, calc.dotXZ(d, face));
}

pub fn groundFrame(pos: V, face: V) @import("paper.zig").Frame {
    return .{ .origin = pos, .x = calc.rightXZ(face), .y = v(0, 1, 0), .z = face };
}

pub fn bodyFrame(pos: V, face: V, tilt: f32, bob: f32) @import("paper.zig").Frame {
    const c = @cos(tilt);
    const s = @sin(tilt);
    return .{
        .origin = worldPoint(pos, face, bob, posePoint(v(0, 0, 0), tilt)),
        .x = calc.leftXZ(face),
        .y = v(s * face.x, c, s * face.z),
        .z = v(c * face.x, -s, c * face.z),
    };
}

pub fn bodyPoint(pos: V, face: V, tilt: f32, bob: f32, local: V) V {
    return bodyFrame(pos, face, tilt, bob).point(local);
}

fn forehand(t: f32) Stroke {
    return light(t, .fore);
}

fn backhand(t: f32) Stroke {
    return light(t, .back);
}

test "sword pose crosses the overhead apex and returns to carry without flipping" {
    for ([_]*const fn (f32) Stroke{ forehand, backhand, heavy }) |sample| {
        var previous = carry;
        for (1..401) |i| {
            const t = @as(f32, @floatFromInt(i)) / 400;
            const pose = sample(t);
            try std.testing.expect(rl.math.vector3DotProduct(previous.axis(), pose.axis()) > 0.97);
            try std.testing.expect(rl.math.vector3DotProduct(previous.edgeDirection(), pose.edgeDirection()) > 0.90);
            previous = pose;
        }
        try std.testing.expect(rl.math.vector3Distance(previous.localEdge(1), carry.localEdge(1)) < 0.0001);
    }
}

test "a backhand cuts back across the way the forehand came" {
    var travel: [2]f32 = undefined;
    for ([_]Cut{ .fore, .back }, &travel) |cut, *x| {
        const from = light(light_start, cut).localEdge(1);
        const to = light(light_end, cut).localEdge(1);
        x.* = to.x - from.x;
    }
    try std.testing.expect(travel[0] * travel[1] < 0);
    try std.testing.expect(@abs(travel[1]) > 0.5 * @abs(travel[0]));
}
