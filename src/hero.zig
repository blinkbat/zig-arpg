const arena = @import("arena.zig");
const calc = @import("calc.zig");
const std = @import("std");
const expression = @import("expression.zig");
const rl = @import("raylib");
const hero_action = @import("hero_action.zig");
const rest_model = @import("rest.zig");
const progression = @import("progression.zig");
const sim_time = @import("sim_time.zig");
const V = rl.Vector3;
const v = V.init;

const wardrobe = @import("wardrobe.zig");
const paper = @import("paper.zig");

const ink = 0x443838;
const plum = wardrobe.Part.coat.pigment();
const lavender = wardrobe.Part.hat.pigment();
const moss = wardrobe.Part.cape.pigment();
const leaf = 0x94a378;
const leather = 0x675548;
const undershirt = 0x896449;
const skin = 0xc5a27b;

const add = rl.math.vector3Add;
const difference = rl.math.vector3Subtract;
const along = paper.along;
const ring = paper.ring;
const section = paper.section;

const sim = @import("game.zig");
const melee = @import("melee.zig");
const bow = @import("bow.zig");
const hookshot = @import("hookshot.zig");
const motion = @import("hero_motion.zig");
const Folds = motion.Folds;
const hem_row = motion.fold_rows - 1;
const Joint = struct {
    hip: V,
    knee: V,
    ankle: V,
    pitch: f32,
    turn: f32 = 0,
    foot: ?Frame = null,

    fn reach(leg: *Joint, ankle: V, pole: V) void {
        const solved = paper.twoBone(leg.hip, ankle, motion.Motion.thigh_length, motion.Motion.shin_length, pole);
        leg.knee = solved.middle;
        leg.ankle = solved.end;
    }
};
const leg_sides = [_]f32{ -1, 1 };
const toe_length: f32 = 0.27;
const heel_length: f32 = 0.144;
const sole_drop: f32 = 0.135;
const hip_y = sole_drop + motion.Motion.leg_length + 0.021;
const hip_x: f32 = 0.14;
const knee_out = motion.knee_out;
const ankle_out = motion.ankle_out;
const ankle_fore: f32 = 0.033;
const head_pivot_y: f32 = 1.25;
const hat_drop: f32 = 0.09;
const hat_apex: f32 = 1.865 - hat_drop;
const blade_half_width: f32 = 0.09;
const blade_back: f32 = -0.087;
const ridge_offset: f32 = 0.023;
const ridge_height: f32 = 0.018;
const bevel_fraction: f32 = 0.75;
const bevel_outer: f32 = 0.088;
const bevel_inner: f32 = -0.078;
const bevel_ridge_offset: f32 = 0.021;
const bevel_ridge_height: f32 = 0.016;

const Rotation = calc.Rotation;

const Frame = paper.Frame;

const bendPoint = paper.bendPoint;

fn blendDirection(from: V, to: V, u: f32) V {
    return rl.math.vector3Normalize(rl.math.vector3Lerp(from, to, u));
}

const RollFlip = struct {
    const tuck_degrees: f32 = 85;
    const spin_degrees: f32 = 158;
    const land_degrees: f32 = 360 - tuck_degrees - spin_degrees;
    const end = hero_action.roll_landing;
};

pub const Draught = struct {
    reach: f32,
    raise: f32,
    load: f32,
    tip: f32,
    gulp: f32,
    fling: f32,
    flask: f32,
    gear: f32,

    pub const sip_start: f32 = 0.40;
    pub const sip_end = hero_action.drink_effect;
    const gulps: f32 = 3;
    const belt = v(0.37, 0.86, -0.13);
    const flung = v(0.50, 0.83, 0.02);
    const flung_axis = v(-0.35, 0.90, -0.16);
    const swing_out = v(0.16, 0, 0.09);
    const balance_hand = v(-0.55, 0.94, -0.06);
    const balance: f32 = 0.6;
    const gasp: f32 = 0.6;
    const lips = v(0, 1.344, 0.252);
    const sip_axis = v(-0.26, 0.30, -0.92);
    const mouth_to_grip: f32 = 0.115;

    pub fn at(t: f32) Draught {
        const swallow = @sin(std.math.pi * gulps * calc.ramp(t, sip_start, sip_end));
        return .{
            .reach = calc.window(t, 0, 0.11, 0.88, 1),
            .raise = calc.ease(t, 0.15, 0.33),
            .load = calc.window(t, 0.02, 0.14, 0.18, 0.33),
            .tip = calc.window(t, 0.25, sip_start, sip_end, 0.80),
            .gulp = swallow * swallow,
            .fling = calc.ease(t, 0.72, 0.84),
            .flask = calc.window(t, 0.05, 0.12, 0.86, 0.94),
            .gear = 1 - calc.window(t, 0, 0.09, 0.91, 1),
        };
    }

    fn exhale(d: Draught) f32 {
        return d.fling * d.reach;
    }

    pub fn bob(d: Draught) f32 {
        return -0.032 * d.load - 0.038 * d.exhale() - 0.008 * d.gulp;
    }

    fn mouth(r: *const Rig) V {
        return r.torso(r.headLocal(lips));
    }

    fn pose(d: Draught, r: *Rig, kind: @import("consumables.zig").BeltItem) void {
        const breath_out = d.exhale();
        r.bend = .of(r.bend.radians() + 0.15 * d.load - 0.17 * d.tip - 0.016 * d.gulp + 0.19 * breath_out);
        r.twist = .of(r.twist.radians() + 0.14 * d.load - 0.16 * d.tip + 0.15 * breath_out);
        r.head = .of(r.head.radians() + 0.10 * d.load - 0.42 * d.tip - 0.048 * d.gulp + 0.08 * breath_out);

        const at_lips = Draught.mouth(r);
        const tipped = rl.math.vector3Normalize(r.torso(r.headLocal(add(lips, sip_axis))).subtract(at_lips));
        const drinking_axis = blendDirection(v(0, 1, 0), tipped, d.tip);
        const to_lips = along(rl.math.vector3Lerp(belt, along(at_lips, drinking_axis, -mouth_to_grip), d.raise), swing_out, calc.arch(d.raise));
        const flask_at = along(rl.math.vector3Lerp(to_lips, flung, d.fling), swing_out, calc.arch(d.fling));
        const flask_axis = blendDirection(drinking_axis, rl.math.vector3Normalize(flung_axis), d.fling);
        const carried = r.mainHandAxis();
        r.grip = rl.math.vector3Lerp(r.grip, flask_at, d.reach);
        r.axis = blendDirection(carried, flask_axis, d.reach);
        r.hand = rl.math.vector3Lerp(r.hand, balance_hand, balance * @max(d.tip, breath_out));
        r.mood.mouth_open = gasp * breath_out;
        r.flask = .{ .kind = kind, .opacity = d.flask };
        r.weapon_opacity *= d.gear;
    }
};

pub const Rig = struct {
    frame: Frame,
    floor: f32,
    legs: [2]Joint,
    folds: Folds,
    grip: V,
    hand: V,
    axis: V,
    reach: f32,
    edge: V,
    shield_yaw: f32,
    shield_pitch: f32,
    lamp: Frame,
    lantern: bool,
    bend: Rotation,
    lean: Rotation,
    twist: Rotation,
    head: Rotation,
    look: Rotation,
    breath: f32,
    weapon: ?hero_action.Weapon,
    weapon_opacity: f32,
    off_weapon: ?hero_action.Weapon,
    off_opacity: f32,
    left_attack: bool,
    off_axis: V,
    off_edge: V,
    bow_forward: V,
    bow_up: V,
    bow_draw: f32,
    nock_opacity: f32,
    hook_opacity: f32 = 1,
    flask: ?struct { kind: @import("consumables.zig").BeltItem, opacity: f32 } = null,
    wake_hands: ?struct { forward: V, up: V, plant: f32, relax: f32 } = null,
    mood: expression.Expression = .{},

    pub fn init(g: *const sim.Game, tilt: f32, bob: f32, stroke: melee.Stroke, area: *arena.Arena) Rig {
        const t = g.actionProgress();
        const tuck = if (g.current.action == .roll) calc.window(t, 0, 0.19, 0.43, 0.86) else 0;
        const c = @cos(tilt);
        const s = @sin(tilt);
        const f = g.face;
        const m = &g.motion;
        const climb = arena.Climb.pose(g.climb, area);
        const swing = m.armSwing();
        const run = m.run();
        const striking = g.current.action.strike() != null;
        const left_attack = g.current.left and (striking or g.current.action == .cast);
        const parrying = g.current.action == .parry;
        var main = g.held_main;
        var off = g.held_off;
        const borrowed = g.borrowed;
        if (borrowed.weight > 0) {
            main.opacity *= 1 - calc.ramp(borrowed.weight, 0, 0.5);
            off.opacity *= 1 - calc.ramp(borrowed.weight, 0, 0.5);
            if (borrowed.weight >= 0.5) main = .{ .item = borrowed.item, .hand = .right, .opacity = calc.ramp(borrowed.weight, 0.5, 1) };
        }
        const aloft = g.pullWeight();
        const spear_thrust = striking and g.current.weapon == .spear;
        const right_shield = main.item == .buckler and off.item != .buckler;
        const shield_side: f32 = if (right_shield) -1 else 1;
        const parry = if (parrying) calc.window(t, 0, hero_action.parry_open, hero_action.parry_close, 1) else 0;
        const guard = @max(m.guard, parry);
        const impact = m.reaction_age;
        const u = calc.ramp(impact, 0, motion.reaction_time);
        const w = calc.ramp(u, 0.33, 1);
        const recoil = calc.ease(u, 0, 0.33) * (1 - w) * (1 - w) * @cos(std.math.tau * 0.75 * w) * guard;
        const block = if (m.reaction == .block) recoil else 0;
        const sweep = if (parrying) (2 * calc.ease(t, hero_action.parry_open, hero_action.parry_close) - calc.ease(t, 0, hero_action.parry_open)) * parry else 0;
        const hurt = g.staggerArc();
        const trapped = g.squeezed();
        const fall = g.slump();
        const lateral = @abs(m.lateral) * m.moving;
        const sidestep = motion.Sidestep.init(m.speed);
        const crouch = lateral * (0.10 - 0.55 * sidestep.rise(m.gait));
        const lean = if (g.current.action == .idle) m.lateral * m.moving * (1 - m.guard * 0.55) * (0.09 + 0.035 * @sin(std.math.tau * m.gait)) else 0;
        const bend = if (striking) stroke.bend else 0.76 * tuck + std.math.lerp(0.052 * m.forward, 0.419, run) * m.moving + crouch + 0.07 * guard - 0.15 * block - 0.22 * hurt + 0.977 * fall;
        const landing_roll = g.current.action == .roll and t >= RollFlip.end;
        const gait_blend: f32 = if (landing_roll) calc.ease(t, RollFlip.end, sim.roll_exit_end) else if (g.current.action == .idle and g.state == .playing) 1 - m.guard else 0;
        const upright_tilt = if (landing_roll) tilt - std.math.tau else tilt;
        const lift = if (g.current.action == .heavy and !spear_thrust) calc.window(t, 0.015, 0.29, 0.42, 0.62) else 0;
        const slash = if (g.current.action == .swing and !spear_thrust) calc.window(t, 0.03, 0.26, 0.32, 0.55) else 0;
        const look_up = m.look_up * (1 - @max(tuck, lift, slash, fall, climb.weight));
        const head_pitch = 0.45 * fall - 0.39 * lift - gait_blend * @max(0, upright_tilt + bend - 0.075) - look_up - 0.19 * g.startled;
        const look = 0.98 * lift - 0.22 * slash;
        const twist: f32 = switch (g.current.action) {
            .swing, .heavy => if (left_attack) -stroke.twist else stroke.twist,
            .roll => -0.28 * tuck,
            else => 0.061 * m.stepSway() + shield_side * (0.33 * guard - 0.18 * block - 0.60 * sweep) + 0.21 * fall + 0.31 * g.bowRaise() + (if (g.current.left) @as(f32, 0.24) else -0.24) * g.hookRaise(),
        };
        const off_ready = add(ready_hand, v(0, 0.16 * run + 0.13 * hurt, -(0.08 + 0.15 * run) * swing));
        const off_block = v(-0.115 - 0.29 * sweep, 1.075 + 0.065 * block + 0.07 * parry, 0.405 - 0.12 * block + 0.075 * parry);
        const brace = if (striking) stroke.brace else guard * 0.50;
        const hand_offset = v(-0.07 * brace + 0.08 * tuck, -0.055 * brace + 0.13 * tuck + 0.10 * fall, -0.09 * brace + 0.11 * tuck);
        const sx = @sin(m.lamp_side.value);
        const cx = @cos(m.lamp_side.value);
        const sz = @sin(m.lamp_fore.value);
        const cz = @cos(m.lamp_fore.value);
        var r = Rig{
            .frame = shrunk(melee.bodyFrame(g.pos, f, tilt, bob), trapped.size),
            .floor = g.pos.y,
            .legs = undefined,
            .folds = m.folds(),
            .edge = undefined,
            .shield_yaw = std.math.lerp(ready_shield_yaw, -0.17, guard) - 0.64 * sweep,
            .shield_pitch = std.math.lerp(ready_shield_pitch, 0.18, guard) + 0.27 * block - 0.62 * fall,
            .lamp = .{ .origin = undefined, .x = v(cx, sx, 0), .y = v(-sx * cz, cx * cz, -sz), .z = v(-sx * sz, cx * sz, cz) },
            .lantern = g.traveler.lantern,
            .bend = .of(bend + 0.36 * trapped.pressure),
            .lean = .of(-lean + 0.085 * trapped.struggle),
            .twist = .of(twist + 0.19 * trapped.struggle),
            .head = .of(head_pitch - 0.26 * trapped.hold + 0.49 * trapped.pressure),
            .look = .of(look),
            .breath = m.breathLift(),
            .grip = undefined,
            .hand = add(rl.math.vector3Lerp(off_ready, off_block, if (right_shield) 0 else guard), hand_offset),
            .axis = undefined,
            .reach = stroke.reach,
            .weapon = main.item,
            .weapon_opacity = main.opacity,
            .off_weapon = off.item,
            .off_opacity = off.opacity,
            .left_attack = left_attack,
            .off_axis = off_ready_axis,
            .off_edge = undefined,
            .bow_forward = rest_bow_forward,
            .bow_up = rest_bow_up,
            .bow_draw = 0,
            .nock_opacity = 0,
        };
        r.hold(stroke);
        if (trapped.hold > 0) {
            r.hand = r.hand.lerp(v(-0.43, 1.22 - 0.12 * trapped.struggle, 0.26).lerp(v(-0.24, 0.98, 0.22), trapped.tuck), trapped.hold);
            for (&r.folds[0]) |*fold| fold.* = fold.lerp(v(0, 0, 0.04), trapped.hold);
        }
        if (right_shield and !r.left_attack) r.grip = rl.math.vector3Lerp(r.grip, melee.inHand(add(off_block, hand_offset), true), guard);
        if (climb.weight > 0) {
            const carry = melee.blend(stroke, melee.heroPose(v(0.38, 0.89 + 0.18 * climb.rungOffset(-1), 0.19), 1.52, 0.92, 0), climb.weight);
            r.hold(carry);
            r.hand = rl.math.vector3Lerp(r.hand, v(-0.25, climb.rung(1, 3), arena.terrain.Ladder.grip_reach), climb.weight);
            const phase = climb.travel * std.math.pi / arena.terrain.Ladder.rung_spacing;
            for (&r.folds, motion.fold_tuning) |*strip, tuning| {
                const weight = tuning.weight;
                for (strip, 0..) |*fold, i| {
                    const wave = phase + 0.48 * @as(f32, @floatFromInt(i)) - 0.8 * weight;
                    fold.x += weight * climb.weight * (0.055 * @sin(wave) + 0.014 * @sin(4 * g.time));
                    fold.z -= weight * climb.weight * (0.033 + 0.020 * @cos(wave));
                }
            }
        }
        if (g.current.action == .roll) {
            const bank = 0.46 * calc.window(t, 0, 0.19, 0.44, 0.79);
            const body = &r.frame;
            const old_y = body.y;
            body.y = along(rl.math.vector3Scale(old_y, @cos(bank)), body.x, -@sin(bank));
            body.x = along(rl.math.vector3Scale(body.x, @cos(bank)), old_y, @sin(bank));
            body.origin = along(body.origin, difference(old_y, body.y), melee.pitch_pivot_y);
            r.hand = add(r.hand, v(-0.05 * tuck, 0.025 * tuck, 0.13 * tuck));
            r.shield_pitch -= 0.30 * tuck;
        }
        if (striking) {
            var hand = r.hand;
            hand.y += 0.075 * lift + 0.045 * slash;
            hand.x -= 0.055 * lift;
            if (g.current.action == .swing and !spear_thrust) hand.z -= 0.19 * calc.window(t, melee.light_start, 0.51, melee.light_recover, 1);
            r.hand = r.chest(hand);
            r.shield_yaw += stroke.twist;
            r.shield_pitch -= 0.22 * lift + 0.16 * slash;
        }
        for (&r.legs, leg_sides, 0..) |*leg, side, i| {
            const phase = m.gait + @as(f32, @floatFromInt(i)) * 0.5;
            const ph = if (m.forward >= 0) phase else -phase;
            const angles = motion.stride(ph, run);
            const hip_angle = angles.hip;
            const knee_angle = angles.knee;
            const foot_angle = angles.foot;
            const sagittal = m.moving * @abs(m.forward);
            const strafe = sidestep.foot(m.gait, side * m.lateral > 0);
            const cross = side * strafe.spread * lateral;
            const flex = -aloft * (0.5 - side * 0.21) + sagittal * hip_angle + strafe.flex * lateral + tuck * (1.15 - side * 0.49) + brace * (0.18 - side * 0.20) + (1.134 - side * 0.087) * fall;
            const shin = flex - (aloft * (0.62 + side * 0.26) + sagittal * knee_angle + (1.57 + side * 0.15) * tuck + brace * 0.24 + (1.833 - side * 0.087) * fall);
            const chain = legChain(side, flex, shin, cross);
            const hip = chain.hip;
            const knee = chain.knee;
            const ankle = chain.ankle;
            const ankle_pitch = foot_angle + std.math.lerp(shin, 0.18 * shin + upright_tilt, gait_blend);
            leg.* = .{
                .hip = hip,
                .knee = knee,
                .ankle = ankle,
                .pitch = sagittal * ankle_pitch + lateral * strafe.pitch + 0.65 * tuck,
                .turn = side * lateral * strafe.turn,
            };
            if (g.current.action != .roll or landing_roll) {
                const pitch = leg.pitch - tilt;
                const sole = sole_drop * @cos(pitch) + @max(heel_length * @sin(pitch), -toe_length * @sin(pitch));
                const walk_height = @max(sole, r.point(ankle).y - g.pos.y);
                const goal = g.pos.y + std.math.lerp(sole, walk_height, sagittal) + strafe.lift * lateral;
                const plant = if (landing_roll) gait_blend else (1 - trapped.hold) * (1 - aloft);
                const dy = (goal - r.point(ankle).y) * plant;
                leg.ankle.y += dy * c;
                leg.ankle.z -= dy * s;
                leg.ankle = rl.math.vector3Lerp(leg.ankle, v(side * 0.15, sole_drop + climb.rungOffset(side), 0.12), climb.weight);
                if (trapped.hold > 0) {
                    const kick = side * trapped.struggle;
                    leg.ankle = leg.ankle.lerp(v(0.17 * side, 0.24 + 0.085 * kick, -0.13 + 0.22 * kick), trapped.hold);
                    leg.pitch -= 0.36 * trapped.hold;
                }
                leg.pitch *= 1 - climb.weight;
                leg.reach(leg.ankle, v(0, 0, 1));
            }
        }
        const seat = g.seated();
        if (seat > 0) r.sit(seat);
        if (r.weapon) |weapon| {
            if (weapon == .bow) {
                r.holdBow(g, seat);
            } else if (weapon.twoHanded()) {
                const shoulder = r.torso(melee.shoulderSocket(-1));
                const preferred = r.grip.subtract(r.axis.scale(0.31));
                const along_shaft = rl.math.vector3DotProduct(shoulder.subtract(r.grip), r.axis);
                const nearest = along(r.grip, r.axis, std.math.clamp(along_shaft, -0.48, -0.15));
                const regrip = calc.ease(rl.math.vector3Distance(shoulder, preferred), 0.47, 0.64);
                const shaft = rl.math.vector3Lerp(preferred, nearest, regrip);
                const reachable = melee.fitGrip(shoulder, shaft, r.axis);
                const support = r.weapon_opacity * (1 - calc.ease(rl.math.vector3Distance(shaft, reachable), 0.02, 0.17));
                r.hand = rl.math.vector3Lerp(r.hand, reachable, support);
                r.off_axis = blendDirection(r.off_axis, r.axis, support);
            }
        }
        if (r.left_attack) {
            r.hand = melee.inHand(r.grip, true);
            r.off_axis = melee.inHand(r.axis, true);
            r.off_edge = melee.inHand(r.edge, true);
            r.hold(melee.carry);
        } else r.off_edge = edgeAcross(r.off_axis);
        r.aimHook(g);
        if (g.drinking) |kind| Draught.at(t).pose(&r, kind);
        if (g.script.wake) |wake| r.wakeUp(wake);
        if (r.wake_hands == null) {
            r.grip = melee.fitGrip(r.torso(melee.shoulderSocket(1)), r.grip, r.mainHandAxis());
            r.hand = melee.fitGrip(r.torso(melee.shoulderSocket(-1)), r.hand, r.offHandAxis());
        }
        r.lamp.origin = r.torso(hook);
        return r;
    }

    fn mainHandAxis(r: *const Rig) V {
        if (r.flask != null) return r.axis;
        return if (r.weapon == .buckler) Shield.init(r, .right).handle else r.axis;
    }

    fn offHandAxis(r: *const Rig) V {
        if (r.weapon == .bow) {
            return blendDirection(Shield.init(r, .left).handle, r.bow_up, r.weapon_opacity);
        }
        return if (r.off_weapon == .buckler) Shield.init(r, .left).handle else r.off_axis;
    }

    fn wakeUp(r: *Rig, wake: motion.Wake) void {
        const age = wake.rise orelse 0;
        const curl = calc.ease(age, 0.03, 0.59);
        const sit_up = calc.ease(age, 0.34, 1.23);
        const load = calc.ease(age, 0.94, 1.53);
        const push = calc.ease(age, 1.47, 2.38);
        const settle = calc.ease(age, 1.93, 2.47);
        const scan = calc.window(age, 2.16, 2.46, 2.68, motion.Wake.rise_time);
        const toward_hand = calc.window(age, 0.06, 0.42, 0.80, 1.30);
        r.look = .of(r.look.radians() + 0.15 * (1 - curl) + 0.33 * toward_hand + 0.39 * scan * @cos((age - 2.40) * 7.8));
        r.head = .of(r.head.radians() + 0.37 * (curl - sit_up) - 0.34 * load * (1 - push) + 0.12 * scan);
        if (settle == 1) return;

        const standing = r.frame;
        const tilt = -1.50 * (1 - sit_up) + 0.57 * load * (1 - push);
        const load_arm = calc.window(age, 0.16, 0.47, 0.95, 1.40);
        const bank = 0.44 * toward_hand * (1 - sit_up);
        const pivot_y: f32 = 0.84;
        const pivot_height = std.math.lerp(0.34 + 0.022 * sit_up + 0.12 * bank - 0.020 * load_arm - 0.023 * load, pivot_y, push);
        const pivot = standing.point(v(0.14 * load_arm, pivot_height, (-0.13 - 0.10 * sit_up + 0.26 * load) * (1 - settle)));
        var pose = melee.bodyFrame(standing.origin, standing.z, tilt, 0);
        const across = pose.x;
        pose.x = along(across.scale(@cos(bank)), pose.z, -@sin(bank));
        pose.z = along(pose.z.scale(@cos(bank)), across, @sin(bank));
        const lean = 0.46 * load_arm * sit_up;
        const up = pose.y;
        pose.y = along(up.scale(@cos(lean)), pose.x, @sin(lean));
        pose.x = along(pose.x.scale(@cos(lean)), up, -@sin(lean));
        r.frame = pose.at(along(pivot, pose.y, -pivot_y));
        r.breath += 0.008 * @sin(wake.elapsed * 2.1) * (1 - sit_up);
        r.bend = .of(r.bend.radians() + 0.23 * (curl - sit_up) + 0.16 * load * (1 - push));
        r.twist = .of(r.twist.radians() + 0.29 * toward_hand - 0.12 * load * (1 - push));

        for (&r.legs, leg_sides) |*leg, side| {
            const first = side < 0;
            const gather = if (first) calc.ease(age, 0.34, 0.99) else calc.ease(age, 0.63, 1.30);
            const resting_ankle = if (first) v(-0.18, 0.16, 0.50) else v(0.29, 0.16, 0.23);
            const planted_ankle = v(leg.ankle.x, sole_drop + 0.006, leg.ankle.z);
            const ankle = rl.math.vector3Lerp(rl.math.vector3Lerp(resting_ankle, planted_ankle, gather), leg.ankle, settle);
            const lift = (if (first) @as(f32, 0.058) else 0.079) * calc.arch(gather);
            const target = standing.point(add(ankle, v(0, lift, 0)));
            const knee_dir = rl.math.vector3Lerp(v(side * 0.22, 1, 0.19), v(0, 0, 1), @max(load * 0.84, settle));
            const pole = localDelta(r.frame, standing.vector(knee_dir));
            leg.reach(localDelta(r.frame, target.subtract(r.frame.origin)), pole);
            const foot_yaw = Rotation.of(side * 0.40 * (1 - gather));
            const foot_pitch = Rotation.of(-0.11 * (1 - gather) + 0.20 * calc.arch(gather));
            leg.foot = .{
                .origin = leg.ankle,
                .x = localDelta(r.frame, standing.vector(foot_yaw.yaw(v(1, 0, 0)))),
                .y = localDelta(r.frame, standing.vector(foot_yaw.yaw(foot_pitch.pitchAbout(v(0, 1, 0), 0)))),
                .z = localDelta(r.frame, standing.vector(foot_yaw.yaw(foot_pitch.pitchAbout(v(0, 0, 1), 0)))),
            };
        }

        const plant = calc.window(age, 0.08, 0.35, 1.08, 1.48);
        const relax = 1 - calc.ease(age, 2.18, 2.47);
        r.wake_hands = .{
            .forward = localDelta(r.frame, standing.vector(rl.math.vector3Normalize(v(0.24, 0, 1)))),
            .up = localDelta(r.frame, standing.y),
            .plant = plant,
            .relax = relax,
        };
        const palm = localDelta(r.frame, standing.point(v(0.49, 0.038, -0.28)).subtract(r.frame.origin));
        const balance = calc.window(age, 0.24, 0.94, 1.48, 2.12);
        const right = rl.math.vector3Lerp(v(0.49, 0.75, 0.025), v(0.43 + 0.07 * balance, 0.65, 0.05 + 0.14 * balance), sit_up);
        const left = rl.math.vector3Lerp(v(-0.53, 0.77, 0.02), v(-0.41 - 0.17 * balance, 0.64 + 0.04 * balance, 0.03 + 0.24 * balance), curl);
        r.grip = rl.math.vector3Lerp(rl.math.vector3Lerp(r.grip, right, relax), palm, plant);
        r.hand = rl.math.vector3Lerp(r.hand, left, relax);
        const gear = 1 - relax;
        r.weapon_opacity *= gear;
        r.off_opacity *= gear;
        r.nock_opacity *= gear;
    }

    fn edgeAcross(axis: V) V {
        return paper.basis(axis, v(0, 1, 0), 0.85).x;
    }

    fn shrunk(frame: Frame, size: f32) Frame {
        return frame.scaled(size).at(along(frame.origin, frame.y, melee.pitch_pivot_y * (1 - size)));
    }

    fn localDelta(frame: Frame, delta: V) V {
        const dot = rl.math.vector3DotProduct;
        return v(dot(delta, frame.x), dot(delta, frame.y), dot(delta, frame.z));
    }

    pub const Seat = struct {
        pub const drop: f32 = 0.52;
        const abduction: f32 = 0.38;
        const thigh_dip: f32 = 0.35;
        const sole_clear: f32 = 0.012;
        // The front foot rests on the back shin, so its shin sweeps back less and its ankle rides higher.
        const shin_sweep = [2]f32{ 0.6, 0.21 };
        const ankle_y = [2]f32{ drop + sole_drop + sole_clear, drop + sole_drop + sole_clear + 0.05 };
        const toe_turn: f32 = 1.2;

        fn leg(hip: V, side: f32, k: usize) struct { knee: V, ankle: V } {
            const thigh = motion.Motion.thigh_length;
            const shin = motion.Motion.shin_length;
            const reach = thigh * @cos(thigh_dip);
            const knee = add(hip, v(side * reach * @sin(abduction), -thigh * @sin(thigh_dip), reach * @cos(abduction)));
            const rise = ankle_y[k] - knee.y;
            const level = @sqrt(shin * shin - rise * rise);
            return .{ .knee = knee, .ankle = add(knee, v(-side * level * @cos(shin_sweep[k]), rise, -level * @sin(shin_sweep[k]))) };
        }
        const hand = v(-0.38, 0.98, 0);
        const shield_yaw: f32 = -1.5;
        const shield_pitch: f32 = 0.1;
        const bend: f32 = 0.06;
        const head_pitch: f32 = 0.12;
        pub const stroke = melee.heroPose(v(0.30, 0.90, 0.36), -1.45, -0.08, 1.4);
    };

    fn sit(r: *Rig, u: f32) void {
        for (&r.legs, leg_sides, 0..) |*leg, side, k| {
            const seated = Seat.leg(leg.hip, side, k);
            leg.reach(rl.math.vector3Lerp(leg.ankle, seated.ankle, u), blendDirection(v(0, 0, 1), difference(seated.knee, leg.hip), u));
            leg.pitch *= 1 - u;
            leg.turn = -side * Seat.toe_turn * u;
        }
        r.hand = rl.math.vector3Lerp(r.hand, Seat.hand, u);
        r.shield_yaw = std.math.lerp(r.shield_yaw, Seat.shield_yaw, u);
        r.shield_pitch = std.math.lerp(r.shield_pitch, Seat.shield_pitch, u);
        r.bend = .of(std.math.lerp(r.bend.radians(), Seat.bend, u));
        r.head = .of(std.math.lerp(r.head.radians(), Seat.head_pitch, u));
        r.twist = .of(r.twist.radians() * (1 - u));
    }

    fn legChain(side: f32, flex: f32, shin: f32, cross: f32) struct { hip: V, knee: V, ankle: V } {
        const thigh = motion.Motion.thigh_length;
        const shin_length = motion.Motion.shin_length;
        const hip = v(side * hip_x, hip_y, 0);
        const knee = add(hip, v(side * knee_out + 0.5 * cross, -thigh * @cos(flex), thigh * @sin(flex)));
        return .{ .hip = hip, .knee = knee, .ankle = add(knee, v(side * ankle_out + 0.5 * cross, -shin_length * @cos(shin), shin_length * @sin(shin) + side * ankle_fore)) };
    }

    const ready_hand = v(-0.405, 0.855, 0.155);
    const off_ready_axis = v(-0.43, 0.03, 0.90);
    const rest_bow_forward = v(0, 0, 1);
    const rest_bow_up = v(0, 1, 0);
    const ready_shield_yaw: f32 = -0.95;
    const ready_shield_pitch: f32 = 0.08;

    fn resting(r: Rig) Rig {
        var rest = r;
        rest.wake_hands = null;
        rest.frame = melee.bodyFrame(v(0, r.floor, 0), v(0, 0, 1), 0, 0);
        for (&rest.legs, leg_sides) |*leg, side| {
            const chain = legChain(side, 0, 0, 0);
            leg.* = .{ .hip = chain.hip, .knee = chain.knee, .ankle = chain.ankle, .pitch = 0 };
        }
        rest.folds = @splat(@splat(v(0, 0, 0)));
        rest.hold(melee.carry);
        rest.reach = melee.carry.reach;
        rest.hand = ready_hand;
        rest.off_axis = off_ready_axis;
        rest.off_edge = edgeAcross(rest.off_axis);
        rest.bow_forward = rest_bow_forward;
        rest.bow_up = rest_bow_up;
        rest.bow_draw = 0;
        rest.weapon_opacity = 1;
        rest.shield_yaw = ready_shield_yaw;
        rest.shield_pitch = ready_shield_pitch;
        rest.bend = .{};
        rest.lean = .{};
        rest.twist = .{};
        rest.head = .{};
        rest.look = .{};
        rest.breath = 0;
        return rest;
    }

    fn headLocal(r: *const Rig, a: V) V {
        return r.head.pitchAbout(r.look.yaw(a), head_pivot_y);
    }

    pub fn crown(r: *const Rig) V {
        return r.point(r.torso(r.headLocal(v(0, hat_apex, 0))));
    }

    fn chest(r: *const Rig, a: V) V {
        return melee.chestPoint(a, r.bend, r.twist, r.breath);
    }

    fn torso(r: *const Rig, a: V) V {
        const posed = melee.torsoPoint(a, r.bend, r.twist, r.breath);
        return if (a.y > melee.chest_pivot.y) r.lean.rollAbout(posed, melee.chest_pivot.y) else posed;
    }

    const hook = v(0.244, 0.946, 0.222);
    const lamp_drop: f32 = 0.172;
    pub fn lampCenter(r: *const Rig) V {
        return r.point(r.lamp.point(v(0, -lamp_drop, 0)));
    }

    pub fn point(r: *const Rig, a: V) V {
        return r.frame.point(a);
    }

    fn hold(r: *Rig, s: melee.Stroke) void {
        r.grip = s.grip();
        r.axis = s.axis();
        r.edge = s.edgeDirection();
    }

    fn holdBow(r: *Rig, g: *const sim.Game, seat: f32) void {
        const raise = g.bowRaise();
        const shot = g.current.action.shot();
        const t = g.actionProgress();
        const contact = if (shot) |profile| profile.weight.contact else 1;
        const drawn = if (shot) |profile| profile.pull else bow.rest_pull;
        const pull = if (shot != null) calc.ease(t, contact * 0.15, contact * 0.92) * (1 - calc.ease(t, contact, contact + 0.085)) else 0;
        const pitch_aim = v(rl.math.vector3DotProduct(g.bow_direction, r.frame.x), g.bow_direction.y, rl.math.vector3DotProduct(g.bow_direction, r.frame.z));
        r.bow_forward = blendDirection(v(0, -0.24, 1), pitch_aim, raise);
        const across = paper.basis(r.bow_forward, v(0, 1, 0), 0.96);
        const cant = std.math.lerp(0.41, 1.10, seat) * (1 - raise);
        r.bow_up = across.y.scale(@cos(cant)).add(across.x.scale(@sin(cant)));
        r.hand = rl.math.vector3Lerp(r.hand, bow.hand, raise);
        r.bow_draw = std.math.lerp(bow.rest_pull, drawn, pull);
        const hand_pull = if (t >= contact) drawn else r.bow_draw;
        const string_grip = r.hand.add(v(0.075, bow.shelf - 0.032, -0.04)).subtract(r.bow_forward.scale(hand_pull));
        const follow = string_grip.add(v(0.29, 0.02, -0.17).scale(if (shot != null) calc.window(t, contact, contact + 0.08, contact + 0.09, 1) else 0));
        r.grip = rl.math.vector3Lerp(r.grip, follow, raise);
        r.axis = blendDirection(r.axis, r.bow_forward, raise);
        if (shot != null) r.nock_opacity = calc.ease(t, 0, contact * 0.52) * (if (g.holdsCharge()) @as(f32, 1) else 1 - calc.ease(t, contact - 0.03, contact));
    }

    fn aimHook(r: *Rig, g: *const sim.Game) void {
        if (g.hook != null) r.hook_opacity = 0;
        const raise = g.hookRaise();
        if (raise == 0) return;
        const left = if (g.hook) |*thrown| thrown.left else g.current.left;
        const held = melee.inHand(hookshot.hand, left);
        const aim = if (g.hook) |*thrown| hookshot.directionTo(r.point(held), thrown.flight.tip) else g.hook_direction;
        const grip, const axis = if (left) .{ &r.hand, &r.off_axis } else .{ &r.grip, &r.axis };
        grip.* = rl.math.vector3Lerp(grip.*, held, raise);
        axis.* = blendDirection(axis.*, localDelta(r.frame, aim), raise);
    }

    pub const HookHold = struct { grip: V, axis: V };

    pub fn hookHold(r: *const Rig, left: bool) HookHold {
        return .{ .grip = r.point(if (left) r.hand else r.grip), .axis = r.frame.vector(if (left) r.off_axis else r.axis) };
    }

    fn bowNock(r: *const Rig) V {
        return bow.nockAt(bow.shelfAt(r.hand), r.bow_forward, r.bow_draw);
    }

    fn arrowTip(r: *const Rig) V {
        return r.bowNock().add(r.bow_forward.scale(bow.arrow_length));
    }

    pub fn bowGlintPoint(r: *const Rig) V {
        return r.point(r.arrowTip());
    }

    pub fn bladePoint(r: *const Rig, fraction: f32) V {
        if (r.left_attack) return melee.bladeAt(r.hand, r.off_axis, r.edgeReach(r.off_weapon), fraction);
        return melee.bladeAt(r.grip, r.axis, r.edgeReach(r.weapon), fraction);
    }

    fn edgeReach(r: *const Rig, item: ?hero_action.Weapon) f32 {
        return if (item) |held| melee.swipeReach(held, r.reach) else r.reach;
    }
};

pub fn rollPitch(t: f32) f32 {
    return std.math.degreesToRadians(RollFlip.tuck_degrees * (1 - std.math.pow(f32, 1 - @min(1, t / 0.32), 2)) + RollFlip.spin_degrees * calc.ease(t, 0.06, 0.48) + RollFlip.land_degrees * calc.ease(t, 0.37, RollFlip.end));
}

const cloth_rest: f32 = 0.01;

const Map = struct {
    rig: *const Rig,
    upper: bool = false,
    on_head: bool = false,
    on_lamp: bool = false,
    offhand: bool = false,

    pub const rod_sides = 6;

    pub fn point(m: Map, a: V) V {
        const local = if (m.on_head) m.rig.headLocal(a) else a;
        return m.rig.point(if (m.on_lamp) m.rig.lamp.point(a) else if (m.upper) m.rig.torso(local) else a);
    }

    fn rested(m: Map, a: V) V {
        const deficit = m.rig.floor + cloth_rest - m.point(a).y;
        if (deficit <= 0) return a;
        if (m.rig.wake_hands != null) return along(a, Rig.localDelta(m.rig.frame, v(0, 1, 0)), deficit);
        const rise = m.point(add(a, v(0, 1, 0))).y - m.point(a).y;
        return if (rise > 0) add(a, v(0, deficit / rise, 0)) else a;
    }

    pub fn uv(m: Map, band: wardrobe.Band, a: V) rl.Vector2 {
        if (band != wardrobe.steel_band) return paper.uv(band, a);
        const r = m.rig;
        const local = difference(a, if (m.offhand) r.hand else r.grip);
        const across = if (m.offhand) r.off_edge else r.edge;
        const axis = if (m.offhand) r.off_axis else r.axis;
        return .init(wardrobe.bandOffset(wardrobe.steel_band) + rl.math.vector3DotProduct(local, across), rl.math.vector3DotProduct(local, axis));
    }
};

const Paper = paper.Figure(Map);

// Edge 2–3 runs across the front of the brim on the shield-hand side.
fn brimWithNotch(edge: [8]V, tip: V) [11]V {
    const a = edge[2];
    const span = difference(edge[3], a);
    return edge[0..3].* ++ [_]V{ along(a, span, 0.31), tip, along(a, span, 0.63) } ++ edge[3..].*;
}

fn hat(p: anytype, color: u24) void {
    const center = v(-0.015, 1.55 - hat_drop, 0.015);
    var outer = ring(8, center, 0.55, 0.35);
    var under = outer;
    for (&outer, &under) |*top, *bottom| {
        top.y += 0.056 * top.x - 0.10 * top.z + 0.052 * top.x * top.x;
        bottom.y = top.y - 0.026;
    }
    const foot = ring(8, v(-0.01, 1.60 - hat_drop, 0.005), 0.276, 0.234);
    const rim_mid = rl.math.vector3Lerp(outer[2], outer[3], 0.50);
    const foot_mid = rl.math.vector3Lerp(foot[2], foot[3], 0.50);
    const tip = rl.math.vector3Lerp(rim_mid, foot_mid, 0.49);
    const rim = brimWithNotch(outer, tip);
    const underside = brimWithNotch(under, v(tip.x, tip.y - 0.026, tip.z));
    const inner_edge = brimWithNotch(foot, foot_mid);
    p.fan(v(0, 1.555 - hat_drop, 0), &underside, 0x68566d);
    p.join(&underside, &rim, ink);
    p.join(&rim, &inner_edge, color);
    const band = ring(8, v(-0.006, 1.627 - hat_drop, 0.008), 0.27, 0.23);
    p.join(&foot, &band, 0x69576e);
    const shoulder = ring(8, v(0.013, 1.73 - hat_drop, -0.003), 0.233, 0.198);
    const crown = ring(8, v(0.067, 1.835 - hat_drop, -0.016), 0.15, 0.136);
    p.join(&band, &shoulder, color);
    p.join(&shoulder, &crown, color);
    p.fan(v(0.088, hat_apex, -0.015), &crown, color);
}

pub fn skull(p: anytype, color: u24, under: u24) void {
    const chin = ring(7, v(0, 1.245, 0.043), 0.143, 0.14);
    const cheeks = ring(7, v(0, 1.325, 0.034), 0.235, 0.196);
    const temple = ring(7, v(0, 1.57 - hat_drop, 0.018), 0.253, 0.217);
    p.join(&chin, &cheeks, color);
    p.join(&cheeks, &temple, color);
    p.fan(v(0, 1.232, 0.043), &chin, under);
}

fn head(p: Paper) void {
    skull(p, skin, leather);
    var hairline = ring(7, v(0, 0, 0.018), 0.254, 0.224);
    for (&hairline) |*a| a.y = 1.385 - hat_drop + 0.38 * a.z;
    const roots = ring(7, v(0, 1.56 - hat_drop, 0.018), 0.258, 0.224);
    p.join(&hairline, &roots, 0x665340);
    for (hairline, 0..) |a, i| {
        const b = hairline[(i + 1) % hairline.len];
        const tip = v(a.x * 0.34 + b.x * 0.66, (a.y + b.y) * 0.5 - 0.054, a.z * 0.34 + b.z * 0.66);
        p.tri(a, b, tip, if (i % 3 == 0) 0x493d35 else 0x705b46);
    }
    const mood = p.map.rig.mood;
    if (mood.mouthMoves()) {
        const shape = expression.Mouth{ .at = v(0, 1.344, 0.241), .reach = 0.068, .bow = 0.017, .curl = 0.026, .gape = 0.028 };
        for (shape.strips(mood)) |c| p.quad(c[0], c[1], c[2], c[3], ink);
        return;
    }
    const mouth = v(0.002, 1.35, 0.238);
    p.tri(v(-0.071, 1.338, 0.222), mouth, v(0, 1.336, 0.239), ink);
    p.tri(mouth, v(0.062, 1.339, 0.225), v(0, 1.336, 0.239), ink);
}

fn patchedCapePanel(p: Paper, panel: [4]V, color: u24) void {
    const lerp = rl.math.vector3Lerp;
    // Coordinates run across the fold and down toward the hem.
    const corners = [_][2]f32{ .{ 0.25, 0.43 }, .{ 0.68, 0.39 }, .{ 0.72, 0.66 }, .{ 0.29, 0.72 } };
    var patch: [4]V = undefined;
    var inset: [4]V = undefined;
    for (&patch, corners) |*point, uv| {
        point.* = lerp(lerp(panel[0], panel[1], uv[0]), lerp(panel[3], panel[2], uv[0]), uv[1]);
    }
    const center = lerp(lerp(patch[0], patch[2], 0.5), lerp(patch[1], patch[3], 0.5), 0.5);
    for (&inset, patch) |*point, corner| point.* = lerp(corner, center, 0.12);
    p.join(&panel, &patch, color);
    for (patch, 0..) |a, i| {
        const j = (i + 1) % patch.len;
        var outer = a;
        var inner = inset[i];
        for ([_]f32{ 0.18, 0.34, 0.65, 0.81, 1 }, 0..) |t, segment| {
            const next_outer = lerp(a, patch[j], t);
            const next_inner = lerp(inset[i], inset[j], t);
            p.quad(outer, next_outer, next_inner, inner, if (segment % 2 == 1) 0xd5c494 else 0x706e52);
            outer = next_outer;
            inner = next_inner;
        }
    }
    p.quad(inset[0], inset[1], inset[2], inset[3], 0xb2a277);
}

fn clothes(body: Paper) void {
    var p = body;
    const waist = ring(8, v(0, 0.885, 0), 0.245, 0.154);
    var hips = ring(8, v(0, 0.53, -0.009), 0.245, 0.157);
    for (&hips) |*a| {
        a.y += 0.075 * a.x - 0.13 * a.z;
        a.* = p.map.rested(a.*);
    }
    p.join(&hips, &waist, undershirt);
    p.fan(p.map.rested(v(0, 0.52, -0.009)), &hips, 0x674a39);
    const inner = ring(8, v(0, 1.09, 0), 0.26, 0.167);
    p.join(&waist, &inner, undershirt);
    var neck: [12]V = undefined;
    var upper: [12]V = undefined;
    var skirt: [12]V = undefined;
    const levels = [_]f32{ 0.925, 0.57, 0.415, 0.52, 0.52, 0.50, 0.49, 0.50, 0.52, 0.52, 0.415, 0.57 };
    for (&upper, &skirt, levels, 0..) |*a, *b, y, i| {
        const angle = @as(f32, @floatFromInt(i)) * std.math.tau / @as(f32, @floatFromInt(levels.len));
        const side = @sin(angle);
        const depth = @cos(angle);
        neck[i] = v(0.168 * side, 1.27, 0.135 * depth);
        a.* = v(0.33 * side, melee.shoulder_y, 0.20 * depth);
        const loose = p.map.rig.folds[hem_row][if (side < 0) @as(usize, 0) else motion.fold_columns - 1];
        b.* = p.map.rested(along(v(0.337 * side, y, 0.211 * depth + 0.052 * @max(0, depth)), loose, (melee.shoulder_y - y) * 0.16));
    }
    p = body.painted(.coat);
    p.join(&skirt, &upper, plum);
    p.join(&upper, &neck, plum);
    p = body.painted(.cape);
    const seam = [motion.fold_columns]V{ v(-0.315, 1.13, -0.104), v(-0.147, 1.245, -0.189), v(0.06, 1.255, -0.19), v(0.302, 1.15, -0.105) };
    var fold = [motion.fold_columns]V{ v(-0.346, 0.83, -0.216), v(-0.134, 0.85, -0.281), v(0.073, 0.87, -0.295), v(0.322, 0.78, -0.239) };
    var hem = [motion.fold_columns]V{ v(-0.358, 0.53, -0.262), v(-0.153, 0.631, -0.323), v(0.101, 0.408, -0.348), v(0.394, 0.245, -0.34) };
    for (&fold, &hem, p.map.rig.folds[0], p.map.rig.folds[hem_row]) |*a, *b, top, bottom| {
        a.* = add(a.*, top);
        b.* = p.map.rested(add(b.*, bottom));
    }
    for (0..motion.fold_columns - 1) |i| {
        const col = if (i == 0) @as(u24, 0x81926a) else moss;
        p.quad(seam[i], seam[i + 1], fold[i + 1], fold[i], col);
        if (i == 2) {
            patchedCapePanel(p, .{ fold[i], fold[i + 1], hem[i + 1], hem[i] }, col);
        } else p.quad(fold[i], fold[i + 1], hem[i + 1], hem[i], col);
    }
    p.tri(seam[0], fold[0], v(-0.19, 1.23, 0.135), moss);
    const last = motion.fold_columns - 1;
    p.tri(seam[last], v(0.19, 1.23, 0.135), fold[last], moss);
    const collar = ring(10, v(0, 1.277, 0.015), 0.204, 0.188);
    var cowl = ring(10, v(0, 1.176, 0.015), 0.358, 0.257);
    for (&cowl) |*a| a.y -= 0.42 * @max(a.z, 0);
    p.join(&cowl, &collar, leaf);
    p.fan(v(0, 1.275, 0.015), &collar, leaf);
}

fn bootRim(leg: Joint, height: f32) [5]V {
    const profile = [_][2]f32{ .{ 0.13, 0.14 }, .{ 0, toe_length }, .{ -0.13, 0.14 }, .{ -0.095, -heel_length }, .{ 0.095, -heel_length } };
    var rim: [5]V = undefined;
    const c = @cos(leg.pitch);
    const s = @sin(leg.pitch);
    const ct = @cos(leg.turn);
    const st = @sin(leg.turn);
    for (&rim, profile) |*p, xz| {
        if (leg.foot) |foot| {
            p.* = foot.point(v(xz[0], height, xz[1]));
            continue;
        }
        const fore = xz[1] * c - height * s;
        p.* = v(leg.ankle.x + xz[0] * ct + fore * st, @max(0.014, leg.ankle.y + height * c + xz[1] * s), leg.ankle.z - xz[0] * st + fore * ct);
    }
    return rim;
}

fn boots(p: Paper) void {
    for (leg_sides, p.map.rig.legs) |s, leg| {
        const sole = bootRim(leg, -sole_drop);
        const upper = bootRim(leg, -0.080);
        const foot = rl.math.vector3Lerp(sole[1], rl.math.vector3Lerp(sole[3], sole[4], 0.5), 0.5);
        const ankle = ring(5, leg.ankle, 0.105, 0.107);
        const knee = ring(5, leg.knee, 0.121, 0.12);
        const hip = ring(5, leg.hip, 0.132, 0.139);
        p.join(&sole, &upper, ink);
        p.fan(foot, &sole, ink);
        p.join(&upper, &ankle, leather);
        p.join(&ankle, &knee, 0x746455);
        p.join(&knee, &hip, leather);
        p.fan(v(s * 0.128, hip_y, -0.008), &hip, leather);
    }
}

pub const Arm = struct {
    shoulder: V,
    elbow: V,
    wrist: V,
    hinge: V,

    pub fn solve(shoulder: V, hand: V, grip_axis: V, side: f32) Arm {
        return at(shoulder, melee.wristAt(shoulder, hand, grip_axis), pole(side));
    }

    fn pole(side: f32) V {
        return v(0.58 * side, -0.80, -0.68);
    }

    fn at(shoulder: V, wrist: V, elbow_dir: V) Arm {
        const line = difference(wrist, shoulder);
        const distance = rl.math.vector3Length(line);
        const aim = rl.math.vector3Scale(line, 1 / distance);
        const out = paper.orthogonal(elbow_dir, aim);
        const elbow = bendPoint(shoulder, aim, distance, melee.upper_arm_length, melee.forearm_length, out);
        return .{ .shoulder = shoulder, .elbow = elbow, .wrist = wrist, .hinge = rl.math.vector3Normalize(rl.math.vector3CrossProduct(aim, out)) };
    }

    fn posed(rig: *const Rig, hand: V, axis: V, side: f32) struct { arm: Arm, palm: V } {
        const shoulder = rig.torso(melee.shoulderSocket(side));
        const hands = rig.wake_hands orelse return .{ .arm = solve(shoulder, hand, axis, side), .palm = hand };
        const plant = if (side > 0) hands.plant else 0;
        const across = rl.math.vector3CrossProduct(hands.up, hands.forward);
        const relaxed = along(hand, rl.math.vector3Normalize(shoulder.subtract(hand)), melee.wrist_to_grip);
        const planted = along(along(hand, hands.forward, -melee.wrist_to_grip), hands.up, 0.057);
        const wrist = rl.math.vector3Lerp(rl.math.vector3Lerp(melee.wristAt(shoulder, hand, axis), relaxed, hands.relax), planted, plant);
        const reach = wrist.subtract(shoulder);
        const distance = rl.math.vector3Length(reach);
        const span = melee.armSpan(distance);
        const actual = along(shoulder, reach, span / distance);
        const support_pole = across.add(hands.up.scale(0.46)).subtract(hands.forward.scale(0.34));
        return .{ .arm = at(shoulder, actual, rl.math.vector3Lerp(pole(side), support_pole, plant)), .palm = hand.add(actual.subtract(wrist)) };
    }
};

fn armAndGlove(p: Paper, grip: V, axis: V, side: f32) void {
    const sleeve = p.painted(.coat);
    const posed = Arm.posed(p.map.rig, grip, axis, side);
    const arm = posed.arm;
    const hand = posed.palm;
    const upper = rl.math.vector3Normalize(difference(arm.elbow, arm.shoulder));
    const lower = rl.math.vector3Normalize(difference(arm.wrist, arm.elbow));
    const bend = rl.math.vector3Normalize(add(upper, lower));
    const top = section(4, arm.shoulder, arm.hinge, rl.math.vector3CrossProduct(upper, arm.hinge), 0.115, 0.122);
    const elbow = section(4, arm.elbow, arm.hinge, rl.math.vector3CrossProduct(bend, arm.hinge), 0.086, 0.092);
    const fore = rl.math.vector3CrossProduct(lower, arm.hinge);
    const cuff = section(4, rl.math.vector3Lerp(arm.elbow, arm.wrist, 0.56), arm.hinge, fore, 0.084, 0.080);
    const seam = section(4, rl.math.vector3Lerp(arm.elbow, arm.wrist, 0.63), arm.hinge, fore, 0.079, 0.076);
    var wrist = section(4, arm.wrist, arm.hinge, fore, 0.057, 0.061);
    sleeve.fan(arm.shoulder, &top, plum);
    sleeve.join(&top, &elbow, plum);
    sleeve.join(&elbow, &cuff, plum);
    sleeve.join(&cuff, &seam, 0x76627d);
    var fingers = lower;
    var across = arm.hinge;
    var open: f32 = 0;
    if (p.map.rig.wake_hands) |hands| {
        open = hands.relax;
        const plant = if (side > 0) hands.plant else 0;
        fingers = blendDirection(lower, hands.forward, plant);
        const flat = rl.math.vector3CrossProduct(hands.up, hands.forward);
        across = paper.orthogonal(rl.math.vector3Lerp(arm.hinge, flat, plant), fingers);
    }
    const palm_up = rl.math.vector3CrossProduct(fingers, across);
    var palm = section(4, hand, across, palm_up, 0.112, std.math.lerp(0.109, 0.052, open));
    var knuckles = section(4, along(hand, fingers, std.math.lerp(0.069, 0.104, open)), across, palm_up, 0.092, std.math.lerp(0.087, 0.037, open));
    if (p.map.rig.wake_hands != null) {
        for ([_]*[4]V{ &wrist, &palm, &knuckles }) |rim| {
            for (rim) |*point| point.* = p.map.rested(point.*);
        }
    }
    p.join(&seam, &wrist, leather);
    p.join(&wrist, &palm, leather);
    p.join(&palm, &knuckles, leather);
    p.quad(knuckles[0], knuckles[1], knuckles[2], knuckles[3], 0x79634e);
}

const Shield = struct {
    normal: V,
    right: V,
    up: V,
    handle: V,
    const offset: f32 = 0.125;
    const rx: f32 = 0.315;
    const ry: f32 = 0.329;

    fn init(r: *const Rig, hand: progression.Hand) Shield {
        const side: f32 = if (hand == .right) -1 else 1;
        const f = calc.frame(r.shield_yaw * side, r.shield_pitch);
        return .{ .normal = f.forward, .right = f.right, .up = f.up, .handle = rl.math.vector3Normalize(along(f.up, f.right, 0.28 * side)) };
    }
};

fn buckler(p: Paper, hand: V, frame: Shield) void {
    const n = frame.normal;
    const center = along(hand, n, Shield.offset);
    const back = section(12, along(center, n, -0.032), frame.right, frame.up, 0.313, 0.327);
    const rim = section(12, center, frame.right, frame.up, Shield.rx, Shield.ry);
    const face = section(12, along(center, n, 0.011), frame.right, frame.up, 0.295, 0.308);
    p.fan(along(center, n, -0.032), &back, 0x926b48);
    p.join(&back, &rim, ink);
    p.join(&rim, &face, 0x805c41);
    p.fan(along(center, n, 0.031), &face, 0xbd8a57);
    const boss = section(8, along(center, n, 0.032), frame.right, frame.up, 0.061, 0.063);
    p.fan(along(center, n, 0.056), &boss, 0x897155);
    for ([_]f32{ -1, 1 }) |sign| {
        const end = along(hand, frame.handle, 0.118 * sign);
        p.rod(end, along(end, n, 0.096), 0.019, 0.019, 0x62513f);
    }
    p.rod(along(hand, frame.handle, -0.121), along(hand, frame.handle, 0.121), 0.028, 0.028, 0x594533);
}

fn blade(p: Paper) void {
    const hand = p.map.rig.grip;
    const axis = p.map.rig.axis;
    const across = p.map.rig.edge;
    const normal = rl.math.vector3CrossProduct(across, axis);
    const reach = p.map.rig.reach;
    const base = melee.bladeAt(hand, axis, reach, 0);
    const bevel = melee.bladeAt(hand, axis, reach, bevel_fraction);
    const tip = melee.bladeAt(hand, axis, reach, 1);
    const left = along(base, across, blade_back);
    const right = along(base, across, blade_half_width);
    const outer = along(bevel, across, bevel_outer);
    const inner = along(bevel, across, bevel_inner);
    const steel = p.banded(wardrobe.steel_band);
    for ([_]f32{ -1, 1 }) |side| {
        const ridge = along(along(base, across, ridge_offset), normal, side * ridge_height);
        const ridge_end = along(along(bevel, across, bevel_ridge_offset), normal, side * bevel_ridge_height);
        steel.quad(left, ridge, ridge_end, inner, 0xf0e9d6);
        steel.quad(ridge, right, outer, ridge_end, 0x91b3ac);
        steel.tri(inner, ridge_end, tip, 0xe8e8d6);
        steel.tri(ridge_end, outer, tip, 0x819e95);
    }
    const pommel = along(hand, axis, -0.112);
    p.rod(pommel, base, 0.033, 0.033, 0x624b39);
    p.rod(along(pommel, axis, -0.018), along(pommel, axis, 0.014), 0.044, 0.044, 0x88725c);
    const lip = [_]V{ along(along(base, across, -0.155), axis, -0.038), along(base, across, -0.152), along(base, across, 0.148), along(along(base, across, 0.154), axis, -0.044) };
    var front = lip;
    var back = lip;
    for (&front, &back) |*a, *b| {
        a.* = along(a.*, normal, 0.029);
        b.* = along(b.*, normal, -0.029);
    }
    p.quad(front[0], front[1], front[2], front[3], ink);
    p.quad(back[0], back[1], back[2], back[3], ink);
    p.join(&front, &back, 0x6b5749);
}

fn longbow(p: Paper) void {
    const r = p.map.rig;
    const stations = [_]struct { span: f32, sweep: f32, width: f32 }{
        .{ .span = 0, .sweep = 0, .width = 0.035 },
        .{ .span = 0.21, .sweep = -0.045, .width = 0.038 },
        .{ .span = 0.39, .sweep = -0.12, .width = 0.028 },
        .{ .span = 0.56, .sweep = -0.17, .width = 0.017 },
        .{ .span = 0.63, .sweep = -0.14, .width = 0.010 },
    };
    const nock = r.bowNock();
    for ([_]f32{ -1, 1 }) |side| {
        var last = r.hand;
        for (stations[1..], stations[0 .. stations.len - 1], 1..) |station, prior, i| {
            const point = r.hand.add(r.bow_up.scale(station.span * side)).add(r.bow_forward.scale(station.sweep - 0.48 * r.bow_draw * station.span));
            p.rod(last, point, prior.width, station.width, if (i % 2 == 0) 0xb1834f else 0xc0965e);
            last = point;
        }
        p.rod(last, nock, 0.008, 0.008, 0xd6c397);
    }
    p.rod(r.hand.subtract(r.bow_up.scale(0.099)), r.hand.add(r.bow_up.scale(0.099)), 0.047, 0.046, leather);
    bow.arrow(faded(p, r.nock_opacity * r.weapon_opacity), r.arrowTip(), r.bow_forward, bow.arrow_length);
}

fn faded(figure: Paper, opacity: f32) Paper {
    var p = figure;
    p.alpha = calc.toByte(opacity);
    p.shadow_opacity = calc.fromByte(p.alpha);
    return p;
}

fn handGear(p: Paper, item: hero_action.Weapon, grip: V, axis: V, offhand: bool) void {
    const r = p.map.rig;
    const wood: u24 = 0x8f603b;
    var steel = p.banded(wardrobe.steel_band);
    steel.map.offhand = offhand;
    switch (item) {
        .sword => if (offhand) {
            const base = melee.bladeAt(grip, axis, r.reach, 0);
            const tip = melee.bladeAt(grip, axis, r.reach, 1);
            p.rod(grip.subtract(axis.scale(0.13)), base, 0.032, 0.029, wood);
            steel.rod(base, tip, 0.052, 0.004, 0xd2dbcf);
        } else blade(p),
        .bow => longbow(p),
        .buckler => buckler(p, grip, .init(r, if (offhand) .left else .right)),
        .mace => {
            p.rod(grip.subtract(axis.scale(0.16)), grip.add(axis.scale(0.58)), 0.036, 0.028, wood);
            steel.rod(grip.add(axis.scale(0.40)), grip.add(axis.scale(0.50)), 0.049, 0.115, 0x7b8c90);
            steel.rod(grip.add(axis.scale(0.50)), grip.add(axis.scale(melee.mace_head_end)), 0.115, 0.056, 0xb1beb6);
        },
        .poleaxe => {
            p.rod(grip.subtract(axis.scale(0.50)), grip.add(axis.scale(1.25)), 0.039, 0.027, wood);
            const side = paper.basis(axis, v(0, 1, 0), 0.95).y;
            const front = grip.add(axis.scale(melee.poleaxe_head_end));
            const heel = grip.add(axis.scale(0.91));
            const edge = front.add(side.scale(0.33));
            const toe = heel.add(side.scale(0.27));
            const ridge = heel.add(axis.scale(0.15)).add(side.scale(0.13));
            steel.tri(front, heel, ridge, 0x839691);
            steel.tri(front, ridge, edge, 0xa4b5a6);
            steel.tri(edge, ridge, toe, 0xe0dfc5);
            steel.tri(toe, ridge, heel, 0x9bac9f);
        },
        .spear => {
            const socket = grip.add(axis.scale(melee.spear_head));
            const shoulder = socket.add(axis.scale(0.075));
            const tip = grip.add(axis.scale(melee.spear_tip));
            p.rod(grip.subtract(axis.scale(0.83)), socket, 0.031, 0.024, wood);
            steel.rod(socket.subtract(axis.scale(0.10)), socket, 0.039, 0.039, 0x798983);
            steel.rod(socket, shoulder, 0.034, 0.067, 0x91a29c);
            steel.rod(shoulder, tip, 0.067, 0.002, 0xcfdbcf);
        },
        .wand, .staff => {
            const staff = item == .staff;
            const top = grip.add(axis.scale(if (staff) 0.96 else 0.37));
            const foot = grip.subtract(axis.scale(if (staff) 0.49 else 0.07));
            const radius: f32 = if (staff) 0.056 else 0.029;
            p.rod(foot, top, radius, radius * 0.65, wood);
            const crown = top.add(axis.scale(2.3 * radius));
            p.rod(top, crown, radius * 0.55, radius * 1.35, 0xcd9254);
            p.rod(crown, crown.add(axis.scale(2 * radius)), radius * 1.35, 0.003, 0xf9c377);
        },
        .hookshot => {
            hookshot.launcher(p, steel, grip, axis);
            var loaded = steel;
            loaded.alpha = calc.fadeByte(p.alpha, r.hook_opacity);
            loaded.shadow_opacity = calc.fromByte(loaded.alpha);
            hookshot.head(loaded, hookshot.loadedTip(grip, axis), axis);
        },
        .empty => unreachable,
    }
}

fn beltLantern(body: Paper) void {
    var tab = body;
    tab.map.upper = true;
    const pin = Rig.hook;
    const tangent = v(0.021, 0, -0.013);
    const anchor = add(pin, v(-0.031, 0.048, -0.067));
    tab.quad(along(anchor, tangent, -1), along(anchor, tangent, 1), along(pin, tangent, 1), along(pin, tangent, -1), 0x614338);
    var p = body;
    p.map.on_lamp = true;
    p.flash = false;
    const metal: u24 = 0x4f443c;
    const brass: u24 = 0x8c704c;
    const rim = section(8, v(0, -0.029, 0), v(1, 0, 0), v(0, 1, 0), 0.032, 0.040);
    const hole = section(8, v(0, -0.029, 0.002), v(1, 0, 0), v(0, 1, 0), 0.020, 0.027);
    p.join(&rim, &hole, brass);
    const neck = ring(6, v(0, -0.077, 0), 0.026, 0.026);
    const crown = ring(6, v(0, -0.106, 0), 0.086, 0.086);
    const ledge = ring(6, v(0, -0.119, 0), 0.085, 0.085);
    const top = ring(6, v(0, -0.123, 0), 0.073, 0.073);
    const bottom = ring(6, v(0, -0.219, 0), 0.060, 0.060);
    const foot = ring(6, v(0, -0.227, 0), 0.068, 0.068);
    const base = ring(6, v(0, -0.247, 0), 0.047, 0.047);
    p.fan(v(0, -0.06, 0), &neck, brass);
    p.join(&neck, &crown, metal);
    p.join(&crown, &ledge, brass);
    p.join(&ledge, &top, metal);
    for (top, 0..) |a, i| {
        const j = (i + 1) % top.len;
        const b = top[j];
        const c = bottom[j];
        const d = bottom[i];
        const lx = rl.math.vector3Lerp(d, c, 0.13);
        const rx = rl.math.vector3Lerp(d, c, 0.87);
        const tl = rl.math.vector3Lerp(a, b, 0.13);
        const tr = rl.math.vector3Lerp(a, b, 0.87);
        const l = rl.math.vector3Lerp(lx, tl, 0.82);
        const r = rl.math.vector3Lerp(rx, tr, 0.82);
        const apex = rl.math.vector3Lerp(tl, tr, 0.50);
        p.quad(d, lx, tl, a, metal);
        p.quad(rx, c, b, tr, metal);
        p.tri(tl, apex, l, metal);
        p.tri(apex, tr, r, metal);
        p.quad(lx, rx, r, l, 0xffc46a);
        p.tri(l, r, apex, 0xf3ab4e);
    }
    p.join(&bottom, &foot, brass);
    p.join(&foot, &base, metal);
    p.fan(v(0, -0.252, 0), &base, metal);
}

pub fn loadPaper() !rl.Texture2D {
    const art = @import("hud_art.zig");
    var texture = try art.texture(@embedFile("assets/hero-paper.png"));
    art.mipmap(&texture);
    rl.setTextureWrap(texture, .repeat);
    return texture;
}

pub fn dress(rig: *const Rig, flash: bool, mesh: *paper.Mesh) void {
    const Dress = struct {
        rig: *const Rig,
        flash: bool,
        fn on(d: @This(), out: *paper.Mesh, rest: bool) void {
            if (!rest) return emit(.{ .map = .{ .rig = d.rig }, .flash = d.flash, .mesh = out });
            const resting = d.rig.resting();
            emit(.{ .map = .{ .rig = &resting }, .flash = d.flash, .mesh = out });
        }
    };
    mesh.dress(.{ .shape = .hero, .gear = .{ rig.weapon, rig.off_weapon }, .lantern = rig.lantern, .flash = flash }, Dress{ .rig = rig, .flash = flash }, Dress.on);
}

pub fn build(rig: *const Rig, flash: bool, mesh: *paper.Mesh) !void {
    dress(rig, flash, mesh);
    try mesh.upload();
}

fn emit(figure: Paper) void {
    var p = figure;
    p.shadow_opacity = 1;
    const rig = p.map.rig;
    const grip = rig.grip;
    const hand = rig.hand;
    boots(p);
    var upper = p;
    upper.map.upper = true;
    clothes(upper);
    const main_axis = rig.mainHandAxis();
    armAndGlove(p, grip, main_axis, 1);
    const off_axis = rig.offHandAxis();
    armAndGlove(p, hand, off_axis, -1);
    upper.map.on_head = true;
    head(upper);
    hat(upper.painted(.hat), lavender);
    if (figure.map.rig.lantern) beltLantern(p);
    if (rig.weapon) |weapon| handGear(faded(p, rig.weapon_opacity), weapon, grip, main_axis, false);
    if (rig.off_weapon) |weapon| handGear(faded(p, rig.off_opacity), weapon, hand, off_axis, true);
    if (rig.flask) |flask| {
        p = faded(p, flask.opacity);
        if (flask.kind.consumable()) |item| {
            const tip = along(grip, main_axis, Draught.mouth_to_grip);
            switch (item) {
                .murkberry => {
                    p.rod(grip, along(tip, main_axis, -0.045), 0.035, 0.067, 0x673769);
                    p.rod(along(tip, main_axis, -0.045), tip, 0.067, 0.032, 0x995287);
                    p.rod(grip, along(grip, main_axis, -0.052), 0.041, 0.012, 0x68934f);
                },
                .cracked_fragment => p.rod(along(grip, main_axis, -0.11), tip, 0.055, 0.015, 0x86bcba),
            }
            return;
        }
        const pigment: u24 = if (flask.kind == .life) 0xae4739 else 0x427d9f;
        const bottom = along(grip, main_axis, -0.235);
        const belly = along(grip, main_axis, -0.175);
        const shoulder = along(grip, main_axis, -0.095);
        const neck = along(grip, main_axis, -0.030);
        const lip = along(grip, main_axis, Draught.mouth_to_grip);
        p.rod(bottom, belly, 0.062, 0.102, pigment);
        p.rod(belly, shoulder, 0.102, 0.088, pigment);
        p.rod(shoulder, neck, 0.088, 0.034, pigment);
        p.rod(neck, along(lip, main_axis, -0.028), 0.034, 0.030, pigment);
        p.rod(along(lip, main_axis, -0.028), lip, 0.041, 0.041, 0xa78056);
    }
}

test "the wake-up lifts the hero from the ground and settles the head shake back to idle" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1) }, area);
    const actors = @import("art.zig").Actors;
    const idle = actors.init(&g, area).rig;
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var yaw_min: f32 = 0;
    var yaw_max: f32 = 0;
    var planted: ?[2]V = null;
    var supported: ?V = null;
    var shoulder_at_plant: ?f32 = null;
    var shoulder_at_release: f32 = 0;
    for (0..sim_time.ticksOf(motion.Wake.rise_time) + 1) |sample| {
        const age = @as(f32, @floatFromInt(sample)) * sim_time.tick;
        g.script.wake = .{ .elapsed = age, .rise = age };
        const rig = actors.init(&g, area).rig;
        if (sample == 0) {
            try std.testing.expect(@abs(rig.frame.y.y) < 0.1);
            try std.testing.expect(rig.point(v(0, head_pivot_y, 0)).y < 0.4);
            try std.testing.expect(rig.point(rig.legs[1].ankle).z + 0.2 < rig.point(rig.legs[0].ankle).z);
            try std.testing.expect(rig.point(rig.legs[1].knee).y > rig.point(rig.legs[0].knee).y + 0.08);
            try std.testing.expect(rig.hand.x < -0.4 and rig.grip.x > 0.4);
        }
        if (age >= 2.40) {
            yaw_min = @min(yaw_min, rig.look.radians());
            yaw_max = @max(yaw_max, rig.look.radians());
        }
        for (rig.legs) |leg| {
            try std.testing.expectApproxEqAbs(motion.Motion.thigh_length, rl.math.vector3Distance(leg.hip, leg.knee), 0.001);
            try std.testing.expectApproxEqAbs(motion.Motion.shin_length, rl.math.vector3Distance(leg.knee, leg.ankle), 0.001);
        }
        const right = Arm.posed(&rig, rig.grip, rig.mainHandAxis(), 1);
        const left = Arm.posed(&rig, rig.hand, rig.offHandAxis(), -1);
        for ([_]Arm{ right.arm, left.arm }) |arm| {
            try std.testing.expectApproxEqAbs(melee.upper_arm_length, rl.math.vector3Distance(arm.shoulder, arm.elbow), 0.001);
            try std.testing.expectApproxEqAbs(melee.forearm_length, rl.math.vector3Distance(arm.elbow, arm.wrist), 0.001);
        }
        if (rig.wake_hands) |hands| {
            if (hands.plant == 1) {
                const palm = rig.point(right.palm);
                std.testing.expectApproxEqAbs(@as(f32, 0.038), palm.y, 0.001) catch |err| {
                    std.debug.print("palm lost contact at {d:.3}s: {any}\n", .{ age, palm });
                    return err;
                };
                if (supported) |anchor| try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(anchor, palm), 0.001);
                supported = palm;
                shoulder_at_release = rig.point(right.arm.shoulder).y;
                if (shoulder_at_plant == null) shoulder_at_plant = shoulder_at_release;
                try std.testing.expect(rig.point(left.palm).y > palm.y + 0.10);
            }
            if (age >= 1.50 and age <= 2.18) {
                try std.testing.expect(left.palm.y < left.arm.shoulder.y - 0.35);
                try std.testing.expect(right.palm.y < right.arm.shoulder.y - 0.35);
            }
        }
        if (age >= 1.30 and age < 1.93) {
            const feet = [2]V{ rig.point(rig.legs[0].ankle), rig.point(rig.legs[1].ankle) };
            if (planted) |anchors| for (feet, anchors) |foot, anchor| {
                try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(foot, anchor), 0.001);
            };
            planted = feet;
        }
        dress(&rig, false, &mesh);
        for (mesh.vertices.items, 0..) |vertex, i| {
            if (vertex.c.a == 0) continue;
            try std.testing.expect(std.math.isFinite(vertex.p.x) and std.math.isFinite(vertex.p.y) and std.math.isFinite(vertex.p.z));
            if (vertex.p.y < -0.003) {
                std.debug.print("wake at {d:.3}s: vertex {d} at {any} (pigment {any})\n", .{ age, i, vertex.p, vertex.c });
                return error.TestUnexpectedResult;
            }
        }
    }
    try std.testing.expect(planted != null and supported != null);
    try std.testing.expect(shoulder_at_release - shoulder_at_plant.? > 0.22);
    try std.testing.expect(yaw_min < -0.15 and yaw_max > 0.15);
    const standing = actors.init(&g, area).rig;
    try std.testing.expectEqual(idle.frame, standing.frame);
    try std.testing.expectEqual(idle.legs, standing.legs);
    try std.testing.expectEqual(idle.grip, standing.grip);
    try std.testing.expectEqual(idle.hand, standing.hand);
    try std.testing.expectApproxEqAbs(idle.look.radians(), standing.look.radians(), 0.0001);
}

test "raising a flask or the guard eases the head from its current pose" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.fresh(area);
    g.motion.look_up = 0.5;
    const raised = Rig.init(&g, 0, 0, melee.carry, area).head.radians();
    g.start(.drink);
    g.drinking = .life;
    try std.testing.expectApproxEqAbs(raised, Rig.init(&g, 0, 0, melee.carry, area).head.radians(), 0.001);

    g = sim.Game.fresh(area);
    const lean = 0.5;
    const running = Rig.init(&g, lean, 0, melee.carry, area).head.radians();
    g.guard = true;
    try std.testing.expectApproxEqAbs(running, Rig.init(&g, lean, 0, melee.carry, area).head.radians(), 0.001);
    g.motion.guard = 1;
    try std.testing.expect(Rig.init(&g, lean, 0, melee.carry, area).head.radians() > running + 0.2);
}

test "a drink holds the flask to the lips through every gulp and moves without snapping" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1) }, area);
    g.clearFoes();
    const actors = @import("art.zig").Actors;
    const idle = actors.init(&g, area).rig;
    g.start(.drink);
    g.drinking = .life;
    const ticks = sim_time.ticksOf(hero_action.drink_time);
    var last: ?V = null;
    var highest: f32 = 0;
    for (0..ticks + 1) |i| {
        const t = calc.number(i) / calc.number(ticks);
        g.current.timer = g.current.duration * (1 - t);
        const r = actors.init(&g, area).rig;
        const arm = Arm.solve(r.torso(melee.shoulderSocket(1)), r.grip, r.axis, 1);
        try std.testing.expectApproxEqAbs(melee.forearm_length, rl.math.vector3Distance(arm.elbow, arm.wrist), 0.001);
        for (r.legs) |leg| try std.testing.expectApproxEqAbs(motion.Motion.shin_length, rl.math.vector3Distance(leg.knee, leg.ankle), 0.001);
        if (last) |from| try std.testing.expect(rl.math.vector3Distance(from, r.grip) < 0.13);
        last = r.grip;
        highest = @max(highest, r.grip.y);
        if (t >= Draught.sip_start and t <= Draught.sip_end) {
            const rim = along(r.grip, r.axis, Draught.mouth_to_grip);
            try std.testing.expect(rl.math.vector3Distance(rim, Draught.mouth(&r)) < 0.03);
            try std.testing.expect(r.axis.y < 0 and r.flask.?.opacity == 1 and r.weapon_opacity == 0);
        }
    }
    try std.testing.expect(highest > idle.grip.y + 0.6);
    const settled = actors.init(&g, area).rig;
    try std.testing.expect(settled.flask.?.opacity == 0 and settled.weapon_opacity == idle.weapon_opacity);
    try std.testing.expect(rl.math.vector3Distance(settled.grip, idle.grip) < 0.001);
    try std.testing.expectApproxEqAbs(idle.head.radians(), settled.head.radians(), 0.001);
}

test "the bow clears the ground from standing to seated at a crystal" {
    const area = try arena.testArena();
    defer area.destroy();
    const forward = v(0, 0, 1);
    var g = sim.Game.with(.{ .pos = calc.zero, .face = forward, .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    g.resting = .{ .crystal = 0, .from = calc.zero, .seat = calc.zero, .face_from = forward, .face_to = forward };
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..9) |sample| {
        g.resting.?.age = @as(f32, @floatFromInt(sample)) / 8 * rest_model.sit_time;
        const rig = @import("art.zig").Actors.init(&g, area).rig;
        dress(&rig, false, &mesh);
        for (mesh.vertices.items) |vertex| try std.testing.expect(vertex.p.y >= -0.003);
    }
}

test "texture rides with the hero's legs, arms, cape and sword instead of sliding over them" {
    const area = try arena.testArena();
    defer area.destroy();
    const art = @import("art.zig");
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1) }, area);
    g.clearFoes();
    var still = paper.Mesh{};
    defer still.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    dress(&art.Actors.init(&g, area).rig, false, &still);
    for (0..40) |_| g.update(.{ .move = v(1, 0, 0.4), .aim = v(0, 0, 1) }, area);
    g.update(.{ .attack = true, .aim = v(0, 0, 1) }, area);
    for (0..12) |_| g.update(.{ .move = v(1, 0, 0.4) }, area);
    const pose = art.Actors.init(&g, area).rig;
    dress(&pose, false, &moving);
    try paper.expectPaintedOn(still.vertices.items, moving.vertices.items);
    dress(&pose, false, &still);
    try std.testing.expectEqualSlices(paper.Vertex, moving.vertices.items, still.vertices.items);
}

test "hip lantern stays suspended at fixed length as the hero moves and guards" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.fresh(area);
    for (0..36) |_| g.update(.{ .guard = true, .move = v(1, 0, 0) }, area);
    const r = Rig.init(&g, 0.19, 0.03, .{ .yaw = 0.4, .pitch = 0.6, .reach = 1 }, area);
    const pin = r.point(r.torso(Rig.hook));
    try std.testing.expectApproxEqAbs(Rig.lamp_drop, rl.math.vector3Distance(pin, r.lampCenter()), 0.00001);
    var same = r;
    same.hand = v(0.22, 1.25, 0.3);
    try std.testing.expectEqual(r.lampCenter(), same.lampCenter());
}

test "sidestep pushes off the trailing boot, clears the ground and lands on the leading boot" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]f32{ -1, 1 }) |dir| for ([_]f32{ motion.guard_speed, motion.walk_speed, motion.sprint_speed }) |speed| {
        var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1) }, area);
        const guard = speed == motion.guard_speed;
        const delta = v(dir * speed * sim_time.tick, 0, 0);
        const ticks = sim_time.ticksOf(1);
        var cycles: f32 = 0;
        var last_plant: [2]?V = .{ null, null };
        var planted_ticks = [_]usize{ 0, 0 };
        var contacts: usize = 0;
        var flight: f32 = 0;
        var widest: f32 = 0;
        for (0..ticks * 2) |i| {
            const before = g.motion.gait;
            g.pos = add(g.pos, delta);
            g.motion.step(delta, g.face, g.face, .{ .walking = true, .guarding = guard }, 0, @as(f32, @floatFromInt(i)) * sim_time.tick, sim_time.tick);
            if (i < ticks) continue;
            cycles += @mod(g.motion.gait - before, 1);
            const r = @import("figure_pose.zig").heroRig(&g, area);
            try std.testing.expect(@abs(r.lean.radians()) < 0.13);
            const touch = g.motion.footfall(before);
            if (touch != null) contacts += 1;
            const gap = r.legs[1].ankle.x - r.legs[0].ankle.x;
            try std.testing.expect(gap > 0.26);
            widest = @max(widest, gap);
            var lowest = std.math.inf(f32);
            for (r.legs, &last_plant, 0..) |leg, *previous, k| {
                var clearance = std.math.inf(f32);
                for (bootRim(leg, -sole_drop)) |p| clearance = @min(clearance, r.point(p).y - g.pos.y);
                try std.testing.expect(clearance >= -0.003);
                lowest = @min(lowest, clearance);
                const foot = r.point(leg.ankle);
                const phase = if (dir * leg.hip.x < 0) 1 - g.motion.gait else g.motion.gait;
                if (touch == std.math.sign(leg.hip.x)) try std.testing.expect(phase <= motion.Sidestep.init(speed).stance);
                if (phase <= motion.Sidestep.init(speed).stance) {
                    try std.testing.expectApproxEqAbs(@as(f32, 0), clearance, 0.0001);
                    if (previous.*) |anchor| {
                        try std.testing.expectApproxEqAbs(anchor.x, foot.x, 0.002);
                        planted_ticks[k] += 1;
                    }
                    previous.* = foot;
                } else previous.* = null;
            }
            flight = @max(flight, lowest);
        }
        try std.testing.expect(cycles > 1.6 and cycles < 2.6);
        try std.testing.expect(contacts >= 3 and contacts <= 6);
        try std.testing.expect(widest > 0.62);
        try std.testing.expect(if (guard) flight > 0.035 and flight < 0.08 else flight > 0.09 and flight < 0.13);
        for (planted_ticks) |count| try std.testing.expect(count >= 6);
    };
}

test "directional gait keeps both leg segments rigid and the carried sword above ground" {
    const area = try arena.testArena();
    defer area.destroy();
    const art = @import("art.zig");
    for ([_]V{ v(0, 0, 0.46), v(0, 0, 1), v(0, 0, -1), v(1, 0, 0), v(-0.7, 0, 0.7) }) |move| {
        var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1) }, area);
        g.clearFoes();
        for (0..120) |_| {
            g.update(.{ .move = move, .aim = v(0, 0, 1) }, area);
            const r = art.Actors.init(&g, area).rig;
            for (r.legs) |leg| {
                try std.testing.expectApproxEqAbs(motion.Motion.thigh_length, rl.math.vector3Distance(leg.hip, leg.knee), 0.0001);
                try std.testing.expectApproxEqAbs(motion.Motion.shin_length, rl.math.vector3Distance(leg.knee, leg.ankle), 0.0001);
            }
            try std.testing.expect(r.point(r.bladePoint(1)).y > g.pos.y);
        }
    }
}

test "sitting cross-legged keeps bones rigid, crosses the shins and keeps boots, knees, blade and buckler off the ground" {
    const area = try arena.testArena();
    defer area.destroy();
    const art = @import("art.zig");
    const forward = v(0, 0, 1);
    var g = sim.Game.with(.{ .pos = calc.zero, .face = forward, .resting = rest_model.Rest{ .crystal = 0, .from = calc.zero, .seat = calc.zero, .face_from = forward, .face_to = forward } }, area);
    for (0..21) |i| {
        g.resting.?.age = @as(f32, @floatFromInt(i)) / 20 * rest_model.sit_time;
        const r = art.Actors.init(&g, area).rig;
        for (r.legs) |leg| {
            try std.testing.expectApproxEqAbs(motion.Motion.thigh_length, rl.math.vector3Distance(leg.hip, leg.knee), 0.0001);
            try std.testing.expectApproxEqAbs(motion.Motion.shin_length, rl.math.vector3Distance(leg.knee, leg.ankle), 0.0001);
            for (bootRim(leg, -sole_drop)) |p| try std.testing.expect(r.point(p).y >= -0.003);
            try std.testing.expect(r.point(leg.knee).y >= 0.1);
        }
        for (0..25) |j| try std.testing.expect(r.point(r.bladePoint(@as(f32, @floatFromInt(j)) / 24)).y > 0);
        const shield = Shield.init(&r, .left);
        const center = along(r.hand, shield.normal, Shield.offset);
        for (0..24) |k| {
            const a = @as(f32, @floatFromInt(k)) / 24 * std.math.tau;
            const rim = add(center, add(rl.math.vector3Scale(shield.right, Shield.rx * @cos(a)), rl.math.vector3Scale(shield.up, Shield.ry * @sin(a))));
            try std.testing.expect(r.point(rim).y > 0);
        }
        for (0..25) |j| try std.testing.expect(!inBuckler(shield, center, r.bladePoint(@as(f32, @floatFromInt(j)) / 24)));
    }
    const r = art.Actors.init(&g, area).rig;
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    dress(&r, false, &mesh);
    var lowest = std.math.inf(f32);
    for (mesh.vertices.items) |vertex| lowest = @min(lowest, vertex.p.y);
    std.debug.print("seated lowest vertex {d:.3}\n", .{lowest});
    try std.testing.expect(lowest >= -0.003);
    try std.testing.expect(r.legs[0].ankle.x > r.legs[1].ankle.x);
    for (r.legs, leg_sides) |leg, side| {
        const thigh = rl.math.vector3Normalize(difference(leg.knee, leg.hip));
        const shin = rl.math.vector3Normalize(difference(leg.ankle, leg.knee));
        const flexion = std.math.radiansToDegrees(std.math.atan2(thigh.z, -thigh.y));
        const abduction = std.math.radiansToDegrees(std.math.atan2(side * thigh.x, @sqrt(thigh.y * thigh.y + thigh.z * thigh.z)));
        const knee = std.math.radiansToDegrees(std.math.acos(rl.math.vector3DotProduct(thigh, shin)));
        std.debug.print("seated side {d}: hip flexion {d:.0} abduction {d:.0} knee flexion {d:.0} knee height {d:.3}\n", .{ side, flexion, abduction, knee, r.point(leg.knee).y });
        try std.testing.expect(flexion > 60 and abduction > 15 and knee > 110);
    }
}

fn inBuckler(shield: Shield, center: V, p: V) bool {
    const delta = difference(p, center);
    const x = rl.math.vector3DotProduct(delta, shield.right) / Shield.rx;
    const y = rl.math.vector3DotProduct(delta, shield.up) / Shield.ry;
    return @abs(rl.math.vector3DotProduct(delta, shield.normal)) <= 0.045 and x * x + y * y <= 1;
}

test "guard and parry extend the buckler in either hand" {
    const area = try arena.testArena();
    defer area.destroy();
    const art = @import("art.zig");
    var g = sim.Game.fresh(area);
    for ([_]hero_action.Action{ .idle, .parry }) |action| {
        g.current.action = action;
        g.current.duration = 1;
        g.current.timer = 1 - hero_action.parry_open;
        g.motion.guard = if (action == .idle) 1 else 0;

        g.restoreCharacter(.{});
        const left = art.Actors.init(&g, area).rig;
        const left_shield = Shield.init(&left, .left);
        const left_center = along(left.hand, left_shield.normal, Shield.offset);

        g.restoreCharacter(.{ .loadout = .{ .right = .{ .buckler, .bow }, .left = .{ .sword, .wand } } });
        const right = art.Actors.init(&g, area).rig;
        const right_shield = Shield.init(&right, .right);
        const right_center = along(right.grip, right_shield.normal, Shield.offset);

        try std.testing.expect(right.grip.z > right.hand.z);
        try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(melee.inHand(left_center, true), right_center), 1e-5);
        try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(melee.inHand(left_shield.handle, true), right_shield.handle), 1e-5);
    }
}

test "a sole left weapon is drawn and used in its owning hand" {
    const area = try arena.testArena();
    defer area.destroy();
    const actors = @import("art.zig").Actors;
    var g = sim.Game.with(.{ .loadout = progression.Loadout{ .right = @splat(.empty), .left = .{ .sword, .buckler } } }, area);
    g.clearFoes();
    const idle = actors.init(&g, area).rig;
    try std.testing.expectEqual(@as(?hero_action.Weapon, null), idle.weapon);
    try std.testing.expectEqual(@as(?hero_action.Weapon, .sword), idle.off_weapon);

    g.update(.{ .attack = true }, area);
    const swinging = actors.init(&g, area).rig;
    try std.testing.expect(g.current.action == .swing and swinging.left_attack);
    try std.testing.expectEqual(@as(?hero_action.Weapon, .sword), swinging.off_weapon);

    g = sim.Game.with(.{ .loadout = progression.Loadout{ .right = @splat(.empty), .left = .{ .buckler, .sword } } }, area);
    for (0..24) |_| g.update(.{ .guard = true }, area);
    const guarding = actors.init(&g, area).rig;
    try std.testing.expectEqual(@as(?hero_action.Weapon, null), guarding.weapon);
    try std.testing.expectEqual(@as(?hero_action.Weapon, .buckler), guarding.off_weapon);
    try std.testing.expect(guarding.hand.z > guarding.grip.z);
}

test "left sword swings mirror the shoulder rotation and preserve arm lengths" {
    const area = try arena.testArena();
    defer area.destroy();
    const art = @import("art.zig");
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1), .current = sim.CurrentAction{ .duration = 1 } }, area);
    const samples = [_]struct { action: hero_action.Action, cut: melee.Cut, progress: f32 }{
        .{ .action = .swing, .cut = .fore, .progress = 0.45 },
        .{ .action = .swing, .cut = .back, .progress = 0.63 },
        .{ .action = .heavy, .cut = .fore, .progress = 0.54 },
    };
    for (samples) |sample| {
        g.current.action = sample.action;
        g.current.cut = sample.cut;
        g.current.timer = 1 - sample.progress;
        g.restoreCharacter(.{});
        g.current.left = false;
        const right = art.Actors.init(&g, area).rig;

        g.restoreCharacter(.{ .loadout = .{ .right = .{ .buckler, .bow }, .left = .{ .sword, .wand } } });
        g.current.left = true;
        const left = art.Actors.init(&g, area).rig;
        const shoulder = left.torso(melee.shoulderSocket(-1));
        const mirrored_shoulder = melee.inHand(right.torso(melee.shoulderSocket(1)), true);
        try std.testing.expect(rl.math.vector3Distance(shoulder, mirrored_shoulder) < 1e-5);
        const arm = Arm.solve(shoulder, left.hand, left.off_axis, -1);
        try std.testing.expectApproxEqAbs(melee.upper_arm_length, rl.math.vector3Distance(arm.shoulder, arm.elbow), 0.003);
        try std.testing.expectApproxEqAbs(melee.forearm_length, rl.math.vector3Distance(arm.elbow, arm.wrist), 0.003);
    }
}

test "off-hand sword geometry follows contact and its steel keeps the rest layout" {
    const area = try arena.testArena();
    defer area.destroy();
    const art = @import("art.zig");
    var g = sim.Game.with(.{
        .loadout = progression.Loadout{ .right = .{ .buckler, .bow }, .left = .{ .sword, .wand } },
        .current = sim.CurrentAction{ .duration = 1 },
    }, area);
    var idle_mesh = paper.Mesh{};
    defer idle_mesh.deinit();
    const idle = art.Actors.init(&g, area).rig;
    dress(&idle, false, &idle_mesh);

    g.current.action = .heavy;
    g.current.left = true;
    g.current.timer = 0.42;
    const active = art.Actors.init(&g, area).rig;
    var active_mesh = paper.Mesh{};
    defer active_mesh.deinit();
    dress(&active, false, &active_mesh);
    try std.testing.expectEqual(idle_mesh.vertices.items.len, active_mesh.vertices.items.len);
    for (idle_mesh.vertices.items, active_mesh.vertices.items) |idle_vertex, active_vertex| {
        try std.testing.expectEqual(idle_vertex.uv, active_vertex.uv);
    }

    var sword = paper.Mesh{};
    defer sword.deinit();
    const map = Map{ .rig = &active, .offhand = true };
    handGear(.{ .map = map, .mesh = &sword }, .sword, active.hand, active.off_axis, true);
    for ([_]f32{ 0, 1 }) |fraction| {
        const end = active.point(active.bladePoint(fraction));
        for (sword.vertices.items) |vertex| {
            if (rl.math.vector3Distance(vertex.p, end) < 1e-5) break;
        } else return error.SwordEndpointMissing;
    }
    const probe = active.hand.add(active.off_axis.scale(0.5)).add(active.off_edge.scale(0.02));
    const uv = map.uv(wardrobe.steel_band, probe);
    try std.testing.expectApproxEqAbs(wardrobe.bandOffset(wardrobe.steel_band) + 0.02, uv.x, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), uv.y, 1e-5);
}

test "arms keep their bone lengths and the blade clears the floor and buckler during combat" {
    const area = try arena.testArena();
    defer area.destroy();
    const art = @import("art.zig");
    for ([_]hero_action.Action{ .idle, .swing, .heavy, .roll }) |action| {
        var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1), .current = sim.CurrentAction{ .action = action, .duration = 1 } }, area);
        for (0..101) |i| {
            const t = @as(f32, @floatFromInt(i)) / 100;
            g.current.timer = 1 - t;
            g.motion.guard = if (action == .idle) t else 0;
            const actors = art.Actors.init(&g, area);
            const rig = &actors.rig;
            const shield = Shield.init(rig, .left);
            for ([_]f32{ 1, -1 }, [_]V{ rig.grip, rig.hand }, [_]V{ rig.axis, shield.handle }) |side, hand, axis| {
                const arm = Arm.solve(rig.torso(melee.shoulderSocket(side)), hand, axis, side);
                try std.testing.expectApproxEqAbs(melee.upper_arm_length, rl.math.vector3Distance(arm.shoulder, arm.elbow), 0.003);
                try std.testing.expectApproxEqAbs(melee.forearm_length, rl.math.vector3Distance(arm.elbow, arm.wrist), 0.003);
            }
            try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3DotProduct(rig.axis, rig.edge), 1e-5);
            const center = along(rig.hand, shield.normal, Shield.offset);
            for (0..25) |j| {
                const fraction = @as(f32, @floatFromInt(j)) / 24;
                const spine = rig.bladePoint(fraction);
                for ([_]f32{ -1, 0, 1 }) |edge| {
                    const p = along(spine, rig.edge, edge * blade_half_width * @min(1, (1 - fraction) / (1 - bevel_fraction)));
                    if (rig.point(p).y < 0) {
                        std.debug.print("floor contact {s} t={d:.2} height={d:.3}\n", .{ @tagName(action), t, rig.point(p).y });
                        return error.SwordTouchesFloor;
                    }
                    if (inBuckler(shield, center, p)) {
                        std.debug.print("shield contact {s} t={d:.2} p={any} hand={any}\n", .{ @tagName(action), t, p, rig.hand });
                        return error.SwordTouchesShield;
                    }
                }
            }
        }
    }
}

test "heavy weapons stay within the reach of both arms through a swing" {
    const area = try arena.testArena();
    defer area.destroy();
    const actors = @import("art.zig").Actors;
    for ([_]hero_action.Weapon{ .mace, .spear, .poleaxe }) |weapon| {
        var g = sim.Game.with(.{
            .loadout = progression.Loadout{ .right = .{ weapon, .empty }, .left = @splat(.empty) },
            .current = sim.CurrentAction{ .weapon = weapon },
        }, area);
        for ([_]hero_action.Action{ .idle, .swing, .heavy }) |action| {
            g.current.action = action;
            g.current.duration = 1;
            for (0..101) |i| {
                g.current.timer = @as(f32, @floatFromInt(i)) / 100;
                const rig = actors.init(&g, area).rig;
                const angles = [_]V{ rig.mainHandAxis(), rig.offHandAxis() };
                const grips = [_]V{ rig.grip, rig.hand };
                for ([_]f32{ 1, -1 }, grips, angles) |side, grip, axis| {
                    const arm = Arm.solve(rig.torso(melee.shoulderSocket(side)), grip, axis, side);
                    try std.testing.expectApproxEqAbs(melee.upper_arm_length, rl.math.vector3Distance(arm.shoulder, arm.elbow), 0.001);
                    try std.testing.expectApproxEqAbs(melee.forearm_length, rl.math.vector3Distance(arm.elbow, arm.wrist), 0.001);
                }
            }
        }
    }
}

test "both toes point forward through walk and run" {
    const area = try arena.testArena();
    defer area.destroy();
    const art = @import("art.zig");
    for ([_]bool{ false, true }) |running| {
        var g = sim.Game.with(.{ .face = v(1, 0, 0) }, area);
        for (0..180) |_| {
            g.update(.{ .move = v(1, 0, 0), .run = running }, area);
            const r = art.Actors.init(&g, area).rig;
            for (r.legs) |leg| {
                const sole = bootRim(leg, -sole_drop);
                const heel = r.point(rl.math.vector3Lerp(sole[3], sole[4], 0.5));
                const toe = r.point(sole[1]);
                try std.testing.expect(rl.math.vector3DotProduct(calc.dirXZ(heel, toe), g.face) > 0.999);
            }
        }
    }
}

test "the heavy swing clears the hat through the lift and follow-through" {
    const area = try arena.testArena();
    defer area.destroy();
    const Probe = struct {
        rig: *const Rig,
        hit: bool = false,

        fn face(p: *@This(), a: V, b: V, c: V) void {
            const r = p.rig;
            const va = r.torso(r.headLocal(a));
            const vb = r.torso(r.headLocal(b));
            const vc = r.torso(r.headLocal(c));
            const base = r.bladePoint(0);
            const bevel = r.bladePoint(bevel_fraction);
            const tip = r.bladePoint(1);
            const normal = rl.math.vector3CrossProduct(r.edge, r.axis);
            for (
                [_]f32{ blade_back, blade_back / 2, ridge_offset, ridge_offset, blade_half_width / 2, blade_half_width },
                [_]f32{ 0, 0, -ridge_height, ridge_height, 0, 0 },
                [_]f32{ bevel_inner, bevel_inner / 2, bevel_ridge_offset, bevel_ridge_offset, bevel_outer / 2, bevel_outer },
                [_]f32{ 0, 0, -bevel_ridge_height, bevel_ridge_height, 0, 0 },
            ) |offset, ridge, bevel_offset, bevel_ridge| {
                const root = along(along(base, r.edge, offset), normal, ridge);
                const mid = along(along(bevel, r.edge, bevel_offset), normal, bevel_ridge);
                for ([_]V{ root, mid }, [_]V{ mid, tip }) |from, to| {
                    const ray = rl.Ray{ .position = from, .direction = rl.math.vector3Normalize(difference(to, from)) };
                    const hit = rl.getRayCollisionTriangle(ray, va, vb, vc);
                    if (hit.hit and hit.distance <= rl.math.vector3Distance(from, to)) p.hit = true;
                }
            }
        }
        pub fn tri(p: *@This(), a: V, b: V, c: V, _: u24) void {
            p.face(a, b, c);
        }
        const fan = paper.fan;
        const join = paper.join;
    };
    var g = sim.Game.with(.{ .current = sim.CurrentAction{ .action = .heavy, .duration = 1 } }, area);
    for (0..201) |i| {
        g.current.timer = 1 - @as(f32, @floatFromInt(i)) / 200;
        const r = @import("art.zig").Actors.init(&g, area).rig;
        var probe = Probe{ .rig = &r };
        hat(&probe, plum);
        if (probe.hit) {
            std.debug.print("hat contact at heavy phase {d:.3}\n", .{g.actionProgress()});
            return error.SwordTouchesHat;
        }
    }
}

test "the hat clears the ground during a roll out of a guarded strafe" {
    const area = try arena.testArena();
    defer area.destroy();
    const FloorProbe = struct {
        rig: *const Rig,
        min_y: f32 = std.math.inf(f32),

        fn vertices(p: *@This(), points: []const V) void {
            for (points) |point| {
                const posed = p.rig.torso(p.rig.headLocal(point));
                p.min_y = @min(p.min_y, p.rig.point(posed).y);
            }
        }
        pub fn tri(p: *@This(), a: V, b: V, c: V, _: u24) void {
            p.vertices(&.{ a, b, c });
        }
        const fan = paper.fan;
        const join = paper.join;
    };
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1) }, area);
    g.clearFoes();
    for (0..68) |_| g.update(.{ .guard = true, .move = v(1, 0, 0), .aim = v(0, 0, 1) }, area);
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    while (g.current.action == .roll) {
        const r = @import("art.zig").Actors.init(&g, area).rig;
        var probe = FloorProbe{ .rig = &r };
        hat(&probe, plum);
        try std.testing.expect(probe.min_y >= arena.floor_y);
        g.update(.{ .move = v(1, 0, 0), .aim = v(0, 0, 1) }, area);
    }
}
