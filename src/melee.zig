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

pub fn advanceFraction(t: f32, contact: f32) f32 {
    return ease(t, contact - 0.218, contact + 0.17);
}

pub const plant = 0.485;

pub fn footStep(t: f32, contact: f32, traveled: f32, planted: f32, leading: bool) struct { fore: f32, lift: f32 } {
    const fraction = advanceFraction(t, contact);
    if (leading and planted > 0 and fraction >= plant) {
        const gather = ease(t, contact + 0.17, contact + 0.37);
        const shortfall = planted - traveled;
        return .{ .fore = shortfall * (1 - gather), .lift = @min(0.084, 0.42 * @abs(shortfall)) * calc.arch(gather) };
    }
    if (fraction <= 0 or fraction >= 1 or traveled <= 0) return .{ .fore = 0, .lift = 0 };
    const step = if (leading) ease(fraction, 0, plant) else ease(fraction, 1 - plant, 1);
    const stride = traveled / fraction;
    return .{ .fore = stride * step - traveled, .lift = @min(0.105, 0.19 * stride) * calc.arch(step) };
}

pub const shoulder_y: f32 = 1.14;
const strike_shoulder_y: f32 = 1.1;
pub const blade_base_offset: f32 = 0.17;
pub const mace_head_end: f32 = 0.64;
pub const poleaxe_head_end: f32 = 1.27;
pub const axe_depth: f32 = 0.33;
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

pub const Shaft = struct {
    front: V,
    rear: V,

    pub fn support(socket: V, front: V, axis: V) V {
        const spacing = std.math.clamp(front.subtract(socket).dotProduct(axis), 0.19, 0.43);
        const preferred = along(front, axis, -0.32);
        const slide = calc.ease(preferred.distance(socket), 0.48, 0.60);
        return along(front, axis, -std.math.lerp(@as(f32, 0.32), spacing, slide));
    }

    pub fn fit(front_socket: V, rear_socket: V, grip: V, axis: V) Shaft {
        var front = grip;
        for (0..5) |_| {
            front = fitGrip(front_socket, front, axis);
            const rear = support(rear_socket, front, axis);
            const delta = fitGrip(rear_socket, rear, axis).subtract(rear);
            if (delta.length() < 0.0001) return .{ .front = front, .rear = rear };
            front = front.add(delta);
        }
        return .{ .front = front, .rear = support(rear_socket, front, axis) };
    }
};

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
    shaft: bool = false,
    axe: bool = false,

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
        const grip_point = if (s.shaft)
            Shaft.fit(shoulder, torsoPoint(shoulderSocket(-1), .of(s.bend), .of(s.twist), breath), s.grip(), direction).front
        else
            fitGrip(shoulder, inHand(s.grip(), left), direction);
        return .{ .grip = grip_point, .axis = direction, .reach = s.reach, .offset = if (s.axe) s.edgeDirection().scale(axe_depth) else calc.zero };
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
    offset: V,

    pub fn point(blade: FittedBlade, fraction: f32) V {
        return along(bladeAt(blade.grip, blade.axis, blade.reach, fraction), blade.offset, fraction);
    }
};

pub fn bladeAt(grip: V, axis: V, reach: f32, fraction: f32) V {
    return rl.math.vector3Add(grip, rl.math.vector3Scale(axis, blade_base_offset + reach * fraction));
}

pub fn swipeReach(item: Item, sword_reach: f32) f32 {
    return switch (item) {
        .mace => mace_head_end - blade_base_offset,
        .poleaxe => poleaxe_head_end - blade_base_offset,
        .spear => spear_tip - blade_base_offset,
        else => sword_reach,
    };
}

pub fn inHand(point: V, left: bool) V {
    return if (left) v(-point.x, point.y, point.z) else point;
}

pub fn heroPose(hand: V, yaw: f32, pitch: f32, roll: f32) Stroke {
    return .{ .hand = hand, .yaw = yaw, .pitch = pitch, .roll = roll, .reach = 1.10 };
}

pub const carry = heroPose(v(0.39, 0.72, 0.14), 0.43, -0.39, 0);
pub const staff_carry = heroPose(v(0.56, 0.855, 0.235), 0, std.math.pi / 2.0, 0);
pub const shaft_carry = heroPose(v(0.25, 0.88, 0.38), 1.34, -0.15, 0);
pub const spear_carry = heroPose(v(-0.15, 0.97, 0.30), 0.26, 0.085, 0);

pub fn carryFor(weapon: Item) Stroke {
    return switch (weapon) {
        .spear => spear_carry,
        .staff => staff_carry,
        .poleaxe => shaft_carry,
        else => carry,
    };
}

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
};

pub fn strikeLink(chain: f32) f32 {
    const window = @import("hero_action.zig").chain_window;
    return ease(chain, window - 0.218, window);
}

pub fn joinCuts(from: Stroke, to: Stroke, u: f32) Stroke {
    var s = blend(from, to, u);
    s.yaw = from.yaw + calc.wrapAngle(to.yaw - from.yaw) * u;
    s.roll = from.roll + calc.wrapAngle(to.roll - from.roll) * u;
    s.twist = std.math.lerp(from.twist, to.twist, u);
    s.bend = std.math.lerp(from.bend, to.bend, u);
    s.tilt = std.math.lerp(from.tilt, to.tilt, u);
    s.dip = std.math.lerp(from.dip, to.dip, u);
    s.brace = std.math.lerp(from.brace, to.brace, u);
    return s;
}

const sword_finish = 0.81;

pub fn swordRest(ready: Stroke, cut: Cut, link: f32) Stroke {
    var pose = joinCuts(ready, light(sword_finish, cut), link);
    const fold = calc.arch(link);
    pose.pitch -= 0.32 * fold;
    pose.hand = pose.grip().add(v(0.064, 0.124, -0.14).scale(fold));
    return pose;
}

pub fn swordSwing(t: f32, cut: Cut, link: f32) Stroke {
    if (link > 0 and t < light_start) {
        const start = swordRest(carry, if (cut == .fore) .back else .fore, link);
        const u = ease(t, 0, light_start);
        var load = joinCuts(start, light(light_start, cut), u);
        load.hand = load.grip().add(v(0, 0.06, -0.055).scale(calc.arch(u)));
        load.pitch += 0.245 * calc.arch(u);
        return load;
    }
    return light(@min(t, light_recover) + (sword_finish - light_recover) * ease(t, light_recover, 1), cut);
}

pub fn light(t: f32, cut: Cut) Stroke {
    const side = cut.side();
    const wind = ease(t, 0, light_start);
    const turn = ease(t, 0.16, 0.52);
    const reach = ease(t, 0.21, 0.595);
    const edge = ease(t, 0.224, 0.64);
    const fold = ease(t, 0.58, sword_finish);
    const arc = calc.arch(reach);
    const load = if (cut == .fore) v(0.53, 1.25, 0.24) else v(-0.21, 1.18, 0.48);
    const finish = if (cut == .fore) v(-0.18, 0.95, 0.48) else v(0.61, 1.04, 0.27);
    const hand = load.lerp(finish, reach).add(v(0.05 * arc, 0.08 * arc + 0.11 * fold, 0.035 * arc - 0.144 * fold));
    const yaw = side * (1.32 - 2.81 * edge + 0.43 * fold);
    const pitch = 0.33 - 0.55 * edge + 0.41 * fold;
    const roll = side * (-1.39 + 1.29 * ease(t, 0.595, sword_finish));
    var stroke = blend(carry, heroPose(hand, yaw, pitch, roll), wind);
    stroke.twist = side * (0.78 * wind - 1.61 * turn + 0.30 * fold);
    stroke.bend = 0.105 * turn - 0.07 * fold;
    stroke.dip = 0.05 * wind + 0.043 * turn + 0.022 * bump(t, 0.4, 0.69) - 0.065 * fold;
    stroke.brace = wind - 0.25 * fold;
    return joinCuts(stroke, carry, ease(t, sword_finish, 1));
}

pub fn heavy(t: f32) Stroke {
    const rec = 1 - ease(t, 0.69, 1);
    const wind = ease(t, 0, 0.34) * rec;
    const pelvis = ease(t, heavy_start, 0.52) * rec;
    const chest = ease(t, 0.405, 0.545) * rec;
    const shoulder = ease(t, 0.386, 0.597) * rec;
    const elbow = ease(t, 0.412, 0.617) * rec;
    const wrist = ease(t, 0.448, 0.642) * rec;
    const gather = ease(t, 0.255, 0.385) * (1 - shoulder) * rec;
    const recoil = bump(t, 0.59, 0.755) * rec;
    const arm = SwordArm{
        .twist = 11 * wind - 22 * pelvis,
        .bend = -10 * wind + 26 * chest,
        .tilt = 9 * pelvis,
        .dip = 0.036 * wind + 0.054 * pelvis - 0.02 * recoil + 0.122 * calc.arch(advanceFraction(t, thrustContact(true))),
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
    const draw = calc.window(t, 0, release - 0.025, release, contact);
    const drive = calc.window(t, release - 0.052, contact, contact + 0.03, 0.835);
    const hips = calc.window(t, release - 0.125, contact, contact + 0.112, 0.99);
    const stance = calc.arch(advanceFraction(t, contact));
    const ready = calc.window(t, 0, release, 0.78, 1);
    const load: f32 = if (strong) 1 else 0.60;
    var stroke = blend(spear_carry, heroPose(v(-0.21, 0.95, 0.32), 0.155, 0.076, 0), ready);
    stroke.hand = stroke.grip().add(v(-0.025 * draw, -0.062 * draw + 0.152 * drive + 0.052 * stance, -0.205 * load * draw + (0.30 + 0.16 * load) * drive));
    stroke.twist = -0.51 * ready - 0.53 * drive + 0.145 * draw;
    stroke.bend = -0.076 * draw + 0.16 * load * hips;
    stroke.tilt = 0.082 * load * hips;
    stroke.pitch += stroke.tilt + 0.106 * draw + 0.027 * hips - 0.056 * drive + (if (strong) @as(f32, 0.061) else -0.057) * stance;
    stroke.dip = load * (0.122 * draw + 0.123 * hips);
    if (strong) stroke.dip += 0.164 * stance;
    stroke.brace = ready * (0.44 + 0.56 * load);
    stroke.shaft = true;
    return stroke;
}

fn weightedBlow(t: f32, strong: bool, cut: Cut, pole: bool) Stroke {
    const phase = swing(strong);
    const side: f32 = if (strong) 1 else cut.side();
    const load = calc.window(t, 0, phase.start, phase.end + 0.055, 1);
    const brake = ease(t, phase.end + 0.025, phase.end + 0.245);
    const collect = bump(t, phase.end + 0.06, 1);
    const turn = ease(t, phase.start - 0.14, phase.end - 0.065);
    const hand = ease(t, phase.start - 0.065, phase.end + 0.01);
    const head = ease(t, phase.start, phase.end + (if (pole) @as(f32, 0.036) else 0.063));
    const sink = bump(t, phase.end - 0.053, phase.end + 0.275);
    const high = if (strong)
        (if (pole) v(0.31, 1.58, 0.37) else v(0.61, 1.55, -0.09))
    else if (pole) v(0.18 * side, 1.15, 0.37) else v(0.38 * side + 0.14, 1.29, 0.24);
    const low = if (strong)
        v(0.08, 0.90, 0.56)
    else if (pole) v(-0.14 * side, 0.93, 0.42) else v(0.12 - 0.26 * side, 0.85, 0.37);
    var grip = high.lerp(low, hand);
    grip.z += (if (pole) @as(f32, 0.13) else 0.24) * 4 * hand * (1 - hand);
    grip.y -= (if (pole) @as(f32, 0.055) else 0.094) * sink;
    grip.z -= 0.15 * brake;
    if (!strong) grip.x -= side * 0.09 * sink;
    const yaw = if (strong) 0.38 - 0.64 * head else side * (1.13 - 2.61 * head);
    const apex: f32 = if (pole) 1.64 else 2.10;
    const finish: f32 = if (pole) 0.064 else -0.68;
    const pitch = if (strong) std.math.lerp(apex, finish, head) else if (pole) 0.29 - 0.49 * head else 1.09 - 1.57 * head;
    const roll = if (strong) 0 else -side * 1.34;
    var stroke = blend(if (pole) shaft_carry else carry, heroPose(grip, yaw, pitch, roll), load);
    if (!strong) {
        stroke.pitch += (if (pole) @as(f32, 0.82) else -0.34) * collect;
        stroke.yaw -= side * 0.18 * sink;
    } else {
        stroke.yaw += 0.81 * collect;
        stroke.pitch += (if (pole) @as(f32, 0.36) else 0.22) * collect;
    }
    stroke.twist = side * load * (if (strong) 0.54 - 1.12 * turn else 0.81 - 1.64 * turn) - 0.08 * side * sink;
    stroke.bend = load * (-0.16 + 0.37 * turn) + 0.085 * sink;
    stroke.tilt = load * (if (strong) 0.15 else @as(f32, 0.06)) * turn;
    stroke.dip = load * (0.072 + 0.039 * turn) + 0.065 * sink;
    if (strong) stroke.dip += (if (pole) @as(f32, 0.09) else 0.06) * calc.arch(advanceFraction(t, thrustContact(true)));
    stroke.brace = load;
    stroke.shaft = pole;
    stroke.axe = pole;
    return stroke;
}

pub fn staffHold(t: f32) f32 {
    return calc.window(t, 0.02, 0.21, 0.80, 0.99);
}

fn raiseStaff(ready: Stroke, t: f32) Stroke {
    const action = @import("hero_action.zig");
    const join = calc.window(t, 0, 0.21, 0.80, 1);
    const lift = calc.window(t, 0.18, 0.36, 0.685, 0.86);
    const impulse = calc.window(t, action.cast_channel + 0.024, action.cast_release, 0.615, 0.79);
    const drive = calc.window(t, action.cast_channel, action.cast_release - 0.028, 0.60, 0.75);
    const load = bump(t, 0, 0.33);
    const settle = bump(t, 0.59, 0.955);
    const out = calc.arch(join);
    var staff = blend(ready, heroPose(v(0.055, 1.03, 0.455), 0, std.math.pi / 2.0, 0), join);
    staff.hand = staff.grip().add(v(0.087 * out, 0.255 * lift + 0.216 * impulse - 0.082 * settle, 0.154 * out - 0.125 * lift + 0.133 * impulse));
    staff.twist = 0.29 * join - 0.18 * lift - 0.26 * drive;
    staff.bend = 0.18 * load - 0.116 * lift + 0.197 * drive + 0.156 * settle;
    staff.dip = 0.159 * load + 0.138 * lift - 0.136 * drive + 0.096 * settle;
    staff.brace = join;
    staff.shaft = true;
    return staff;
}

pub fn casting(ready: Stroke, staff: bool, t: f32) Stroke {
    if (staff) return raiseStaff(ready, t);
    const action = @import("hero_action.zig");
    const start = action.cast_channel;
    const release = action.cast_release;
    const lift = calc.window(t, 0, 0.34, release + 0.128, 1);
    const circle = bump(t, 0, 0.35);
    const turn = ease(t, start, release - 0.04);
    const push = ease(t, start + 0.009, release);
    const flick = ease(t, start + 0.041, release);
    const follow = bump(t, release, release + 0.26);
    const recoil = bump(t, release + 0.06, release + 0.34);
    const raised = v(0.60, 1.67, 0.26);
    const extended = v(0.18, 1.23, 0.70);
    const grip = raised.lerp(extended, push).add(v(0.26 * circle - 0.115 * follow, 0.126 * calc.arch(push) - 0.069 * follow, -0.145 * recoil));
    const pitch = 1.20 - 1.36 * flick - 0.32 * circle;
    const yaw = 0.37 - 0.65 * push;
    var stroke = blend(ready, heroPose(grip, yaw - 0.14 * follow, pitch - 0.33 * follow + 0.32 * recoil, 0), lift);
    stroke.twist = lift * (0.32 - 0.94 * turn) - 0.11 * follow;
    stroke.bend = lift * (-0.09 + 0.26 * turn) + 0.08 * follow;
    stroke.tilt = lift * 0.065 * push;
    stroke.dip = lift * (0.045 + 0.05 * push + 0.11 * circle) + 0.041 * follow;
    stroke.brace = lift * 0.82;
    return stroke;
}

pub fn followThrough(weapon: Item, ready: Stroke, cut: Cut, link: f32) Stroke {
    if (weapon == .sword) return swordRest(ready, cut, link);
    const finish = attackStroke(weapon, guard_time, false, cut);
    var stance = joinCuts(ready, finish, link);
    stance.shaft = finish.shaft;
    stance.axe = finish.axe;
    if (cut == .fore and weapon == .poleaxe) stance.pitch += 0.84 * calc.arch(link);
    return stance;
}

const guard_time = 0.79;

pub fn linkedStroke(weapon: Item, ready: Stroke, t: f32, strong: bool, cut: Cut, link: f32) ?Stroke {
    if (!strong and weapon == .sword and (t > light_recover or link > 0)) return swordSwing(t, cut, link);
    if (!strong and t > 0.66) {
        const u = calc.ramp(t, 0.66, 1);
        return attackStroke(weapon, 0.66 + (guard_time - 0.66) * (1 - std.math.pow(f32, 1 - u, 2.6)), false, cut);
    }
    const settle: f32 = if (strong) 0.29 else light_start;
    if (link == 0 or t >= settle) return null;
    const previous = if (strong) cut else if (cut == .back) Cut.fore else Cut.back;
    const start = followThrough(weapon, ready, previous, link);
    const next = attackStroke(weapon, settle, strong, cut);
    const u = ease(t, 0, settle);
    var stroke = joinCuts(start, next, u);
    if (strong and weapon != .spear) {
        const arc = calc.arch(u);
        stroke.hand = stroke.grip().add(v(0, 0.095, 0.12).scale(arc));
        stroke.pitch += 0.21 * arc;
    }
    stroke.shaft = next.shaft;
    stroke.axe = next.axe;
    return stroke;
}

pub fn attackStroke(weapon: Item, t: f32, strong: bool, cut: Cut) Stroke {
    if (weapon == .spear) return thrust(t, strong);
    if (weapon == .mace or weapon == .poleaxe) return weightedBlow(t, strong, cut, weapon == .poleaxe);
    return if (strong) heavy(t) else light(t, cut);
}

pub fn posePoint(local: V, tilt: f32) V {
    return calc.Rotation.of(tilt).pitchAbout(local, pitch_pivot_y);
}

pub const body_span = [2]f32{ 0.04, 1.70 };
pub const edge_slop: f32 = 0.13;

pub const CuttingEdge = struct {
    from: V,
    to: V,
    hand: V,
    shoulder: V,
    margin: f32 = edge_slop,
    inset: f32 = 0,

    pub fn forAttack(pos: V, facing: V, weapon: Item, t: f32, blow: struct { strong: bool, left: bool, cut: Cut = .fore }, breath: f32) ?CuttingEdge {
        switch (weapon) {
            .spear, .poleaxe, .mace, .sword => {},
            else => return null,
        }
        var s = attackStroke(weapon, t, blow.strong, blow.cut);
        s.reach = swipeReach(weapon, s.reach);
        const frame = bodyFrame(pos, facing, s.tilt, -s.dip);
        const blade = s.fittedBlade(!weapon.twoHanded() and blow.left, breath);
        return .{
            .from = frame.point(blade.point(0)),
            .to = frame.point(blade.point(1)),
            .hand = frame.point(blade.grip),
            .shoulder = v(pos.x, pos.y + strike_shoulder_y, pos.z),
            .margin = if (weapon == .sword and !blow.strong) 0.045 else edge_slop,
            .inset = if (weapon == .spear) 0.46 else 0,
        };
    }

    pub fn touches(s: CuttingEdge, target: V, girth: f32, span: ?[2]f32, area: *arena.Arena) bool {
        const heights = span orelse body_span;
        const bounds = [2]f32{ target.y + heights[0], target.y + heights[1] };
        const edge = @import("combat.zig").sweptContact(s.from.lerp(s.to, s.inset), s.to, target, bounds, girth + s.margin, 0.00001) orelse return false;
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

test "a checked lunge keeps the lead sole down until it gathers" {
    const contact = thrustContact(true);
    const stride: f32 = 0.88;
    for (0..101) |i| {
        const t = calc.number(i) / 100;
        const fraction = advanceFraction(t, contact);
        const traveled = @min(0.58, stride * fraction);
        const lead = footStep(t, contact, traveled, if (fraction >= plant) stride else 0, true);
        if (fraction >= plant and t <= contact + 0.17) {
            try std.testing.expectApproxEqAbs(stride, traveled + lead.fore, 0.0001);
            try std.testing.expectApproxEqAbs(0, lead.lift, 0.0001);
        }
        if (t > 0.82 and t < 0.88) try std.testing.expect(lead.lift > 0.055);
        if (t > 0.97) try std.testing.expectApproxEqAbs(0, lead.fore, 0.0001);
    }
}

test "the spear cannot score with the butt or the wood beside the guiding hand" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |strong| {
        const edge = CuttingEdge.forAttack(calc.zero, v(0, 0, 1), .spear, thrustContact(strong), .{ .strong = strong, .left = false }, 0).?;
        try std.testing.expect(!edge.touches(v(edge.from.x, 0, edge.from.z), 0.19, null, area));
        try std.testing.expect(edge.touches(v(edge.to.x, 0, edge.to.z), 0.19, null, area));
    }
}

test "sword and weighted blows pass continuously through a light to heavy link" {
    const action = @import("hero_action.zig");
    for ([_]Item{ .sword, .mace, .poleaxe }) |weapon| {
        for ([_]Cut{ .fore, .back }) |cut| {
            const strokes = action.strikeWeight(weapon, .heavy).?;
            const ticks = @import("sim_time.zig").ticksOf(strokes.time);
            const rest = carryFor(weapon);
            var previous = followThrough(weapon, rest, cut, 1);
            for (0..ticks + 1) |i| {
                const t = calc.number(i) / calc.number(ticks);
                const next = linkedStroke(weapon, rest, t, true, cut, 1) orelse attackStroke(weapon, t, true, cut);
                errdefer std.debug.print("{s} {s} tick {}\n", .{ @tagName(weapon), @tagName(cut), i });
                try std.testing.expect(previous.axis().dotProduct(next.axis()) > 0.92);
                try std.testing.expect(previous.edgeDirection().dotProduct(next.edgeDirection()) > 0.92);
                previous = next;
            }
        }
    }
}

test "spear point stays forward and drives along the entry line" {
    for ([_]bool{ false, true }) |strong| {
        const chamber = thrust(swing(strong).start, strong).fittedBlade(false, 0).point(1);
        const strike = thrust(thrustContact(strong), strong).fittedBlade(false, 0).point(1);
        try std.testing.expect(strike.z - chamber.z > 0.36);
        try std.testing.expect(@abs(strike.x - chamber.x) < 0.12);
        for (0..101) |i| try std.testing.expect(thrust(calc.number(i) / 100, strong).axis().z > 0.94);
    }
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

test "sword and poleaxe lead with the cutting edge through both passes" {
    for ([_]Item{ .sword, .poleaxe }) |weapon| {
        for ([_]Cut{ .fore, .back }) |cut| {
            var previous = attackStroke(weapon, 0.35, false, cut).fittedBlade(false, 0).point(1);
            for (36..52) |i| {
                const stroke = attackStroke(weapon, calc.number(i) / 100, false, cut);
                const tip = stroke.fittedBlade(false, 0).point(1);
                const travel = tip.subtract(previous).normalize();
                errdefer std.debug.print("{s} {s} sample {}\n", .{ @tagName(weapon), @tagName(cut), i });
                try std.testing.expect(travel.dotProduct(stroke.edgeDirection()) > 0.72);
                previous = tip;
            }
        }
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
