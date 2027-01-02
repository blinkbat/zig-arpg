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
const firebomb = @import("firebomb.zig");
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
const hip_y = sole_drop + motion.Motion.leg_length - 0.006;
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
    bow_raise: f32,
    bow_draw: f32,
    nock_opacity: f32,
    ladder_grip: f32 = 0,
    spear_slide: f32 = 0,
    hook_opacity: f32 = 1,
    support: f32 = 0,
    flask: ?struct { kind: @import("consumables.zig").BeltItem, opacity: f32, off_hand: bool = false } = null,
    wax: f32 = 0,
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
        const strike = hero_action.strikeWeight(g.current.weapon, g.current.action);
        const striking = strike != null;
        const casting = g.current.action == .cast;
        const returning = g.current.action == .idle and stroke.brace > 0;
        const left_attack = g.current.left and (striking or casting or returning);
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
        const right_shield = hero_action.Weapon.isShield(main.item) and !hero_action.Weapon.isShield(off.item);
        const shield_side: f32 = if (right_shield) -1 else 1;
        const parry = if (parrying) calc.window(t, 0, hero_action.parry_open, hero_action.parry_close, 1) else 0;
        const guard = @max(m.guard, parry);
        const block = m.blockYield();
        const hook_load = g.hookLoad();
        const hook_raise = g.hookRaise();
        const punch = if (parrying) calc.window(t, 0.055, 0.21, 0.34, 0.66) else 0;
        const sweep = if (parrying) parry * (1.52 * calc.ease(t, hero_action.parry_open, hero_action.parry_close - 0.095) - 0.52 * calc.ease(t, 0, hero_action.parry_open)) * (1 - 0.79 * calc.ease(t, hero_action.parry_close, 0.80)) else 0;
        const hurt = g.staggerArc();
        const trapped = g.squeezed();
        const fall = g.slump();
        const lateral = @abs(m.lateral) * m.moving;
        const sidestep = motion.Sidestep.init(m.speed);
        const crouch = lateral * (0.10 - 0.55 * sidestep.rise(m.gait));
        const rolling = g.current.action == .roll;
        const landing_roll = rolling and t >= RollFlip.end;
        const settled: f32 = if (landing_roll) calc.ease(t, RollFlip.end, sim.roll_exit_end) else stanceShare(g, t);
        const lean = settled * m.lateral * m.moving * (1 - m.guard * 0.55) * (0.09 + 0.035 * @sin(std.math.tau * m.gait));
        const swung: struct { bend: f32 = 0, tilt: f32 = 0, twist: f32 = 0 } = if (striking or casting or returning) .{ .bend = stroke.bend, .tilt = stroke.tilt, .twist = if (left_attack) -stroke.twist else stroke.twist } else .{};
        const carried = if (casting) settled else 1;
        const carriage = carried * (std.math.lerp(0.052 * m.forward, 0.419, run) * m.moving + crouch);
        const bend = swung.bend + 0.76 * tuck + carriage + 0.148 * carried * guard + 0.093 * punch - 0.37 * block + 0.116 * hook_raise - 0.315 * hook_load.kick - 0.34 * hook_load.pull - 0.065 * g.bowRaise() - 0.22 * hurt + 0.977 * fall;
        const gait_blend = if (landing_roll) settled else if (g.state == .playing) (1 - m.guard) * settled else 0;
        const upright_tilt = if (rolling) tilt - rollPitch(t) else tilt;
        const gait_tilt = if (landing_roll) upright_tilt + 0.76 * tuck else if (g.current.action == .idle) upright_tilt - swung.tilt else stanceTilt(g);
        const lift = if (g.current.action == .heavy and !spear_thrust) calc.window(t, 0.015, 0.29, 0.42, 0.62) else 0;
        const slash = if (g.current.action == .swing and !spear_thrust) calc.window(t, 0.03, 0.26, 0.32, 0.55) else 0;
        const look_up = m.look_up * (1 - @max(tuck, lift, slash, fall, climb.weight));
        const head_pitch = 0.45 * fall - 0.39 * lift - gait_blend * @max(0, gait_tilt + carriage - 0.075) - look_up - 0.19 * g.startled;
        const bow_raise = g.bowRaise();
        const expansion = if (g.current.action.shot()) |shot| calc.window(t, shot.weight.contact * 0.36, shot.weight.contact * 0.97, shot.weight.contact + 0.078, 1) else 0;
        const twist = swung.twist - 0.28 * tuck + 0.061 * carried * m.stepSway() + shield_side * (0.51 * carried * guard - 0.43 * block - 0.62 * sweep) + 0.21 * fall + 0.35 * bow_raise + 0.41 * expansion + (if (g.current.left) @as(f32, 1) else -1) * (0.38 * hook_raise - 0.24 * hook_load.kick - 0.33 * hook_load.pull);
        const off_ready = add(ready_hand, v(0, 0.16 * run + 0.13 * hurt, -(0.08 + 0.15 * run) * swing));
        const off_block = v(-0.08 - 0.295 * sweep - 0.063 * block, 1.13 + 0.065 * block + 0.093 * punch, 0.55 - 0.22 * block + 0.15 * punch);
        const brace = if (striking or casting or returning) stroke.brace else guard * 0.50 + 0.22 * parry + 0.25 * g.hookRaise();
        const hand_offset = v(-0.07 * brace + 0.08 * tuck, -0.055 * brace + 0.13 * tuck + 0.10 * fall, -0.09 * brace + 0.11 * tuck);
        const sx = @sin(m.lamp_side.value);
        const cx = @cos(m.lamp_side.value);
        const sz = @sin(m.lamp_fore.value);
        const cz = @cos(m.lamp_fore.value);
        var r = Rig{
            .frame = shrunk(melee.bodyFrame(g.figurePosition(), f, tilt, bob), trapped.size),
            .floor = g.pos.y,
            .legs = undefined,
            .folds = m.folds(),
            .edge = undefined,
            .shield_yaw = std.math.lerp(ready_shield_yaw, -0.095, guard) - 0.78 * sweep - 0.21 * block,
            .shield_pitch = std.math.lerp(ready_shield_pitch, 0.18, guard) + 0.27 * block - 0.62 * fall,
            .lamp = .{ .origin = undefined, .x = v(cx, sx, 0), .y = v(-sx * cz, cx * cz, -sz), .z = v(-sx * sz, cx * sz, cz) },
            .lantern = g.traveler.lantern,
            .bend = .of(bend + 0.36 * trapped.pressure),
            .lean = .of(-lean + 0.085 * trapped.struggle),
            .twist = .of(twist + 0.19 * trapped.struggle),
            .head = .of(head_pitch - 0.64 * (swung.bend + swung.tilt) - 0.26 * trapped.hold + 0.49 * trapped.pressure),
            .look = .of(-0.81 * twist - 0.134 * expansion),
            .breath = m.breathLift(),
            .grip = undefined,
            .hand = add(rl.math.vector3Lerp(off_ready, off_block, if (right_shield) 0 else guard), hand_offset),
            .axis = undefined,
            .reach = stroke.reach,
            .weapon = main.item,
            .weapon_opacity = main.opacity,
            .off_weapon = off.item,
            .off_opacity = off.opacity,
            .support = climb.weight,
            .left_attack = left_attack,
            .off_axis = off_ready_axis,
            .off_edge = undefined,
            .bow_forward = rest_bow_forward,
            .bow_up = rest_bow_up,
            .bow_raise = bow_raise,
            .bow_draw = 0,
            .nock_opacity = 0,
            .wax = g.traveler.buffs.strength(.wax),
        };
        r.hold(stroke);
        if (trapped.hold > 0) {
            r.hand = r.hand.lerp(v(-0.43, 1.22 - 0.12 * trapped.struggle, 0.26).lerp(v(-0.24, 0.98, 0.22), trapped.tuck), trapped.hold);
            for (&r.folds[0]) |*fold| fold.* = fold.lerp(v(0, 0, 0.04), trapped.hold);
        }
        if (right_shield and !r.left_attack) r.grip = rl.math.vector3Lerp(r.grip, melee.inHand(add(off_block, hand_offset), true), guard);
        if (climb.weight > 0) {
            const phase = climb.travel * std.math.pi / arena.terrain.Ladder.rung_spacing;
            for (&r.folds, motion.fold_tuning) |*strip, tuning| {
                const weight = tuning.weight;
                for (strip, 0..) |*fold, i| {
                    const wave = phase + 0.48 * @as(f32, @floatFromInt(i)) - 0.8 * weight;
                    fold.x += weight * climb.weight * (0.050 * @sin(wave) + 0.014 * @sin(4 * g.time));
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
        if (striking or returning) {
            var hand = r.hand;
            hand.y += 0.075 * lift + 0.045 * slash;
            hand.x -= 0.055 * lift;
            if (returning or (g.current.action == .swing and !spear_thrust)) {
                const clear = if (returning or g.current.strike_link > 0) 1 else calc.ease(t, melee.light_start, 0.51);
                hand.z -= 0.19 * clear * brace;
            }
            r.hand = r.chest(hand);
            r.shield_yaw += stroke.twist;
            r.shield_pitch -= 0.22 * lift + 0.16 * slash;
        }
        const pelvis = calc.Rotation.of(0.36 * twist);
        const transfer = if (strike) |blow| calc.window(t, 0, blow.contact - 0.16, blow.contact - 0.1, blow.contact + 0.065) - calc.window(t, blow.contact - 0.1, blow.contact + 0.05, blow.contact + 0.11, 0.91) else 0;
        for (&r.legs, leg_sides, 0..) |*leg, side, i| {
            if (strike) |blow| {
                const step = melee.footStep(t, blow.contact, g.current.step_distance, g.current.step_plant, (side > 0) != left_attack);
                const stance = legChain(side, 0, 0, 0);
                const goal = plantedAnkle(stance.ankle.add(v(0, 0, step.fore)), sole_drop + step.lift - bob, c, s);
                leg.* = .{ .hip = pelvis.yaw(stance.hip).add(v((if (left_attack) @as(f32, 1) else -1) * 0.048 * transfer, 0, 0)), .knee = stance.knee, .ankle = goal, .pitch = tilt, .turn = 0 };
                leg.reach(goal, v(side * 0.19, 0, 1));
                continue;
            }
            const phase = m.gait + @as(f32, @floatFromInt(i)) * 0.5;
            const ph = if (m.forward >= 0) phase else -phase;
            const angles = motion.stride(ph, run);
            const hip_angle = angles.hip;
            const knee_angle = angles.knee;
            const foot_angle = angles.foot;
            const sagittal = m.moving * @abs(m.forward);
            const strafe = sidestep.foot(m.gait, side * m.lateral > 0);
            const cross = side * strafe.spread * lateral;
            const lead = if (left_attack or (parrying and right_shield)) -side else side;
            const flex = -aloft * (0.5 - side * 0.21) + sagittal * hip_angle + strafe.flex * lateral + tuck * (1.15 - side * 0.49) + brace * (0.18 - lead * 0.20) + (1.134 - side * 0.087) * fall;
            const shin = flex - (aloft * (0.62 + side * 0.26) + sagittal * knee_angle + (1.57 + side * 0.15) * tuck + brace * 0.24 + (1.833 - side * 0.087) * fall);
            const chain = legChain(side, flex, shin, cross);
            const plant_weight = if (casting or returning or parrying or (hook_raise > 0 and aloft == 0) or bow_raise > 0 or (guard > 0.001 and g.current.action == .idle)) 1 - m.moving else 0;
            const stance = legChain(side, 0, 0, 0);
            const hip = chain.hip.lerp(pelvis.yaw(stance.hip), plant_weight);
            const knee = chain.knee;
            const pivot = m.pivot.yaw[i] * plant_weight * (if (casting) brace else @max(bow_raise, guard));
            const planted = plantedAnkle(calc.Rotation.of(pivot).yaw(stance.ankle), sole_drop - bob, c, s);
            const ankle = chain.ankle.lerp(planted, plant_weight);
            const ankle_pitch = foot_angle + std.math.lerp(shin, 0.18 * shin + upright_tilt, gait_blend);
            leg.* = .{
                .hip = hip,
                .knee = knee,
                .ankle = ankle,
                .pitch = sagittal * ankle_pitch + lateral * strafe.pitch + 0.65 * tuck + tilt * plant_weight,
                .turn = side * lateral * strafe.turn + pivot,
            };
            if (g.current.action != .roll or landing_roll) {
                const pitch = leg.pitch - tilt;
                const sole = sole_drop * @cos(pitch) + @max(heel_length * @sin(pitch), -toe_length * @sin(pitch));
                const foot_plane = g.figurePosition().y;
                const walk_height = @max(sole, r.point(ankle).y - foot_plane);
                const goal = foot_plane + std.math.lerp(sole, walk_height, sagittal) + strafe.lift * lateral + m.pivot.lift(i) * plant_weight;
                const plant = if (landing_roll) gait_blend else (1 - trapped.hold) * (1 - aloft);
                const dy = (goal - r.point(ankle).y) * plant;
                leg.ankle.y += dy * c;
                leg.ankle.z -= dy * s;
                if (trapped.hold > 0) {
                    const kick = side * trapped.struggle;
                    leg.ankle = leg.ankle.lerp(v(0.17 * side, 0.24 + 0.085 * kick, -0.13 + 0.22 * kick), trapped.hold);
                    leg.pitch -= 0.36 * trapped.hold;
                }
                leg.reach(leg.ankle, v(0.19 * side * plant_weight, 0, 1));
            }
        }
        const seat = g.seated();
        if (seat > 0) r.sit(seat);
        if (r.weapon) |weapon| {
            if (weapon.isBow()) {
                r.holdBow(g, seat);
                r.support = @max(r.support, r.weapon_opacity);
            } else if (weapon == .staff) {
                r.holdStaff(g, t, seat);
            } else if (stroke.shaft and weapon.twoHanded()) {
                const hands = melee.Shaft.fit(r.torso(melee.shoulderSocket(1)), r.torso(melee.shoulderSocket(-1)), r.grip, r.axis);
                r.grip = hands.front;
                if (spear_thrust) {
                    const feed = calc.ease(hands.front.z, 0.32, 0.685);
                    r.spear_slide = feed * (hands.front.distance(hands.rear) - 0.225);
                    r.grip = along(r.grip, r.axis, -r.spear_slide);
                }
                r.support = r.weapon_opacity;
                r.hand = r.hand.lerp(hands.rear, r.support);
                r.off_axis = blendDirection(r.off_axis, r.axis, r.support);
            } else if (weapon.twoHanded()) {
                const shoulder = r.torso(melee.shoulderSocket(-1));
                const shaft = melee.Shaft.support(shoulder, r.grip, r.axis);
                const reachable = melee.fitGrip(shoulder, shaft, r.axis);
                const support = r.weapon_opacity * (1 - calc.ease(rl.math.vector3Distance(shaft, reachable), 0.02, 0.17));
                r.support = @max(r.support, support);
                r.hand = rl.math.vector3Lerp(r.hand, reachable, support);
                r.off_axis = blendDirection(r.off_axis, r.axis, support);
            }
        }
        if (r.left_attack) {
            const engage = if (returning) melee.strikeLink(g.current.chain) else if (striking and (g.current.weapon.isBlade() or g.current.weapon == .mace))
                std.math.lerp(g.current.strike_link, 1, calc.ease(t, 0, 0.14)) * (if (g.current.action == .heavy) 1 - calc.ease(t, 0.84, 1) else 1)
            else
                calc.window(t, 0, 0.14, 0.84, 1);
            r.hand = off_ready.lerp(melee.inHand(r.grip, true), engage);
            r.off_axis = blendDirection(off_ready_axis, melee.inHand(r.axis, true), engage);
            r.off_edge = melee.inHand(r.edge, true);
            r.hold(melee.carry);
        } else r.off_edge = edgeAcross(r.off_axis);
        if (casting and !stroke.shaft) {
            const counter = if (left_attack) &r.grip else &r.hand;
            const press = calc.ease(t, hero_action.cast_channel, hero_action.cast_release);
            const gather = v(-0.58 - 0.145 * calc.arch(press), 1.23 - 0.32 * press, 0.38 - 0.62 * press);
            counter.* = counter.lerp(melee.inHand(gather, left_attack), stroke.brace);
        }
        const relax = 1 - @max(seat, climb.weight, tuck, hurt, trapped.hold, fall, guard, brace);
        for ([_]f32{ 1, -1 }, [_]*V{ &r.grip, &r.hand }) |side, target| {
            const free = relax * r.freeHand(side);
            if (free == 0) continue;
            const stride = side * swing;
            const loose = v(side * 0.425, 0.605 + 0.10 * run + 0.055 * stride * stride, 0.045 + (0.20 + 0.12 * run) * stride);
            target.* = target.lerp(loose, free);
        }
        if (climb.weight > 0) r.onLadder(climb, g);
        r.aimHook(g);
        if (g.drinking) |kind| {
            switch (kind.gesture()) {
                .throw => r.throwItem(t, kind),
                .rub => r.rubWax(t, kind),
                .raise => r.raiseEcho(t, kind),
                .drink => Draught.at(t).pose(&r, kind),
            }
        }
        if (g.script.wake) |wake| r.wakeUp(wake);
        if (r.wake_hands == null) {
            r.grip = melee.fitGrip(r.torso(melee.shoulderSocket(1)), r.grip, r.mainHandAxis());
            r.hand = melee.fitGrip(r.torso(melee.shoulderSocket(-1)), r.hand, r.offHandAxis());
        }
        r.lamp.origin = r.torso(hook);
        return r;
    }

    fn throwItem(r: *Rig, t: f32, kind: @import("consumables.zig").BeltItem) void {
        const reach = calc.window(t, 0, 0.16, 0.75, 1);
        const windup = calc.ease(t, 0.14, 0.43);
        const swing = calc.ease(t, 0.43, firebomb.release);
        const follow = calc.ease(t, firebomb.release, 0.78);
        const load = windup - swing;
        const lean = swing * reach;
        r.bend = .of(r.bend.radians() - 0.14 * load + 0.29 * lean);
        r.twist = .of(r.twist.radians() + 0.46 * load - 0.42 * lean);
        const back = Draught.belt.lerp(v(0.54, 1.51, -0.37), windup);
        const cast = back.lerp(v(0.34, 1.48, 0.64), swing).add(v(0, 0.21 * calc.arch(swing), 0));
        r.grip = r.grip.lerp(cast.lerp(v(0.19, 0.92, 0.59), follow), reach);
        r.hand = r.hand.lerp(v(-0.49, 1.16, 0.43 - 0.72 * swing), windup * reach);
        r.axis = blendDirection(r.mainHandAxis(), v(0, 1, 0), reach);
        r.weapon_opacity *= 1 - calc.window(t, 0, 0.1, 0.88, 1);
        if (t > 0.09 and t < firebomb.release) r.flask = .{ .kind = kind, .opacity = calc.ease(t, 0.09, 0.21) };
    }

    fn waxedHand(r: *const Rig) ?progression.Hand {
        if (progression.Item.isMelee(r.weapon)) return .right;
        return if (progression.Item.isMelee(r.off_weapon)) .left else null;
    }

    fn waxedAt(r: *const Rig, fraction: f32) V {
        if (r.waxedHand() == .left) return melee.bladeAt(r.hand, r.off_axis, r.edgeReach(r.off_weapon), fraction);
        return melee.bladeAt(along(r.grip, r.axis, r.spear_slide), r.axis, r.edgeReach(r.weapon), fraction);
    }

    pub fn waxGlow(r: *const Rig) ?struct { at: V, strength: f32 } {
        const hand = r.waxedHand() orelse return null;
        const strength = r.wax * if (hand == .left) r.off_opacity else r.weapon_opacity;
        return if (strength > 0) .{ .at = r.point(r.waxedAt(0.62)), .strength = strength } else null;
    }

    fn rubWax(r: *Rig, t: f32, kind: @import("consumables.zig").BeltItem) void {
        const reach = calc.window(t, 0, 0.18, 0.82, 1);
        const left = r.waxedHand() == .left;
        const side: f32 = if (left) -1 else 1;
        const stroke = calc.window(t, 0.16, 0.3, 0.72, 0.84) * (0.5 + 0.5 * @sin(std.math.tau * (3 * t - 0.25)));
        const axis = rl.math.vector3Normalize(v(-0.86 * side, 0.34, 0.3));
        const held = v(0.33 * side, 0.93, 0.33);
        const lump = along(held, axis, 0.2 + 0.34 * stroke).add(v(0, 0.05, 0.03));
        const holding, const rubbing = if (left) .{ &r.hand, &r.grip } else .{ &r.grip, &r.hand };
        const holding_axis, const rubbing_axis = if (left) .{ &r.off_axis, &r.axis } else .{ &r.axis, &r.off_axis };
        holding.* = holding.lerp(held, reach);
        rubbing.* = rubbing.lerp(lump, reach);
        holding_axis.* = blendDirection(holding_axis.*, axis, reach);
        rubbing_axis.* = blendDirection(rubbing_axis.*, v(0, 1, 0), reach);
        if (left) r.weapon_opacity *= 1 - reach else r.off_opacity *= 1 - reach;
        r.bend = .of(r.bend.radians() + 0.13 * reach);
        r.head = .of(r.head.radians() + 0.2 * reach);
        r.flask = .{ .kind = kind, .opacity = calc.window(t, 0.06, 0.15, 0.78, 0.9), .off_hand = !left };
    }

    fn raiseEcho(r: *Rig, t: f32, kind: @import("consumables.zig").BeltItem) void {
        const reach = calc.window(t, 0, 0.08, hero_action.echo_release, 1);
        const lift = calc.ease(t, 0.05, 0.24);
        const tremble = 0.008 * calc.ease(t, 0.4, hero_action.echo_release) * @sin(std.math.tau * 31 * t);
        r.grip = r.grip.lerp(v(0.13, 1.08, 0.38).lerp(v(0.11 + tremble, 1.7, 0.34), lift), reach);
        r.hand = r.hand.lerp(v(-0.13, 1.04, 0.38).lerp(v(-0.1 + tremble, 1.67, 0.34), lift), reach);
        r.axis = blendDirection(r.axis, v(0, 1, 0), reach);
        r.off_axis = blendDirection(r.off_axis, v(0, 1, 0), reach);
        r.head = .of(r.head.radians() - 0.24 * lift * reach);
        r.weapon_opacity *= 1 - calc.window(t, 0, 0.05, 0.95, 1);
        r.off_opacity *= 1 - calc.window(t, 0, 0.05, 0.95, 1);
        r.flask = .{ .kind = kind, .opacity = calc.window(t, 0.03, 0.07, hero_action.echo_release - 0.03, hero_action.echo_release) };
    }

    pub fn echoCenter(r: *const Rig) V {
        return r.point(along(r.grip, r.axis, 0.21));
    }

    pub fn bombCenter(r: *const Rig) V {
        return r.point(along(r.grip, r.axis, firebomb.radius));
    }

    fn onLadder(r: *Rig, climb: arena.Climb.Pose, g: *const sim.Game) void {
        const ladder = arena.terrain.Ladder;
        const spacing = ladder.rung_spacing;
        const weight = climb.weight;
        const support = weight * calc.ease(climb.remaining, 0.37, 0.96);
        const phase = climb.rungPhase(1) / spacing;
        const sway = @sin(std.math.pi * phase);
        const reach = @cos(std.math.pi * phase);
        const shift = v(0.044 * sway, -0.04 + 0.022 * reach * reach, -0.092 + 0.024 * @abs(sway)).scale(support);
        r.frame.origin = r.frame.point(shift);
        r.bend = .of(0.095 * support + 0.37 * calc.window(climb.remaining, 0, 0.39, 0.39, 0.89));
        r.twist = .of(0.19 * reach * support);
        r.lean = .of(-0.081 * sway * support);
        r.look = .of(-0.15 * reach * support);
        r.head = .of(-0.32 * support);
        r.ladder_grip = weight;
        const stow = calc.ease(weight, 0, 0.72);
        r.weapon_opacity *= 1 - stow;
        r.off_opacity *= 1 - stow;
        const offset = localDelta(r.frame, r.frame.origin.subtract(g.pos));
        var arms = climb;
        arms.travel += 0.12;
        for (&r.legs, leg_sides, [_]*V{ &r.hand, &r.grip }) |*leg, side, hand| {
            const step = calc.ease(climb.rungPhase(side), spacing, 2 * spacing);
            const clear = calc.arch(step);
            const release = if (side > 0) calc.ease(climb.remaining, 0.67, 0.19) else calc.ease(climb.remaining, 0.37, 0.02);
            const foot = v(side * 0.136, sole_drop + climb.rungOffset(side), ladder.grip_reach - 0.215 - 0.135 * clear);
            var target = foot.subtract(offset).lerp(leg.ankle, release);
            const step_over = calc.arch(release);
            target.y += 0.19 * step_over;
            target.z += side * 0.23 * step_over;
            leg.pitch = std.math.lerp(leg.pitch, -0.32 * clear, weight * (1 - release));
            leg.reach(leg.ankle.lerp(target, weight), v(side * 0.68 * weight, 0, 1));

            const open = calc.arch(calc.ease(arms.rungPhase(-side), spacing, 2 * spacing));
            const rung = @min(arms.rung(-side, 3) + (arms.travel - climb.travel), climb.remaining + arena.floor_y + ladder.first_rung + ladder.rung_thickness / 2 - spacing);
            const grip = v(side * 0.165, rung - ladder.rung_thickness / 2, ladder.grip_reach - 0.11 * open).subtract(offset);
            const press = v(side * 0.31, 0.75, 0.29);
            hand.* = hand.lerp(press.lerp(grip, calc.ease(climb.remaining, 0.72, 1.09)), weight);
        }
    }

    fn freeHand(r: *const Rig, side: f32) f32 {
        if (side < 0) return 1 - @max(r.ladder_grip, r.support, if (r.off_weapon != null) r.off_opacity else 0);
        const grip = @max(r.ladder_grip, if (r.weapon) |item| (if (item.isBow()) r.bow_raise else 1) * r.weapon_opacity else 0);
        return 1 - @max(grip, if (r.flask) |flask| flask.opacity else 0);
    }

    fn mainHandAxis(r: *const Rig) V {
        if (r.ladder_grip > 0) return blendDirection(r.axis, v(1, 0, 0), r.ladder_grip);
        if (r.flask != null) return r.axis;
        if (r.weapon == null or (hero_action.Weapon.isBow(r.weapon) and r.bow_raise == 0)) return v(0, 0, 1);
        return if (hero_action.Weapon.isShield(r.weapon)) Shield.init(r, .right).handle else r.axis;
    }

    fn offHandAxis(r: *const Rig) V {
        if (r.ladder_grip > 0) return blendDirection(r.off_axis, v(-1, 0, 0), r.ladder_grip);
        if (r.off_weapon == null and r.support == 0) return v(0, 0, 1);
        if (hero_action.Weapon.isBow(r.weapon)) {
            return blendDirection(Shield.init(r, .left).handle, r.bow_up, r.weapon_opacity);
        }
        return if (hero_action.Weapon.isShield(r.off_weapon)) Shield.init(r, .left).handle else r.off_axis;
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

    fn plantedAnkle(target: V, height: f32, c: f32, s: f32) V {
        const dy = height - melee.pitch_pivot_y;
        return v(target.x, melee.pitch_pivot_y + c * dy + s * target.z, c * target.z - s * dy);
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
        rest.ladder_grip = 0;
        rest.spear_slide = 0;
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
        rest.bow_raise = 0;
        rest.bow_draw = 0;
        rest.weapon_opacity = 1;
        rest.off_opacity = 1;
        rest.support = if (rest.weapon != null and rest.weapon.?.twoHanded()) 1 else 0;
        if (rest.flask) |*flask| flask.opacity = 1;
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

    fn holdStaff(r: *Rig, g: *const sim.Game, t: f32, seat: f32) void {
        r.axis = localDelta(r.frame, v(0, 1, 0)).normalize();
        r.edge = edgeAcross(r.axis);
        if (g.current.action == .roll) r.weapon_opacity *= 1 - calc.window(t, 0, 0.09, 0.84, 1);
        if (g.current.action != .cast or g.current.weapon != .staff) {
            r.weapon_opacity *= 1 - seat;
            const clearance = r.point(r.grip).y - g.pos.y - staff_foot;
            r.grip = along(r.grip, r.axis, @max(0, 0.035 - clearance));
            return;
        }
        const grasp = melee.staffHold(t) * r.weapon_opacity;
        const hands = melee.Shaft.fit(r.torso(melee.shoulderSocket(1)), r.torso(melee.shoulderSocket(-1)), r.grip, r.axis);
        r.grip = r.grip.lerp(hands.front, grasp);
        r.hand = r.hand.lerp(hands.rear, grasp);
        r.support = @max(r.support, grasp);
        r.off_axis = blendDirection(v(0, 0, 1), r.axis, grasp);
    }

    fn holdBow(r: *Rig, g: *const sim.Game, seat: f32) void {
        const raise = r.bow_raise;
        const shot = g.current.action.shot();
        const t = g.actionProgress();
        const contact = if (shot) |profile| profile.weight.contact else 1;
        const drawn = if (shot) |profile| profile.pull else bow.rest_pull;
        const pull = if (shot != null) calc.ease(t, contact * 0.405, contact * 0.92) * (1 - calc.ease(t, contact, contact + 0.044)) else 0;
        const pitch_aim = v(rl.math.vector3DotProduct(g.bow_direction, r.frame.x), g.bow_direction.y, rl.math.vector3DotProduct(g.bow_direction, r.frame.z));
        r.bow_forward = blendDirection(v(0, -0.24, 1), pitch_aim, raise);
        const across = paper.basis(r.bow_forward, v(0, 1, 0), 0.96);
        const settle = if (shot != null) calc.window(t, contact, contact + 0.102, contact + 0.14, 1) else 0;
        const cant = std.math.lerp(0.41, 1.10, seat) * (1 - raise) - 0.14 * settle;
        r.bow_up = across.y.scale(@cos(cant)).add(across.x.scale(@sin(cant)));
        r.hand = r.hand.lerp(bow.hand, raise);
        r.hand.y += 0.069 * raise * (1 - pull) * (1 - calc.ease(t, 0, contact));
        r.bow_draw = std.math.lerp(bow.rest_pull, drawn, pull);
        const hand_pull = if (t >= contact) drawn else r.bow_draw;
        const string_grip = bow.nockAt(bow.shelfAt(r.hand), r.bow_forward, hand_pull).add(v(0.041, -0.012, -0.018));
        const follow = string_grip.add(v(0.095, 0.044, -0.246).scale(settle));
        r.grip = rl.math.vector3Lerp(r.grip, follow, raise);
        r.axis = blendDirection(r.axis, r.bow_forward, raise);
        if (shot != null) r.nock_opacity = calc.ease(t, contact * 0.27, contact * 0.55) * (if (g.holdsCharge()) @as(f32, 1) else 1 - calc.ease(t, contact - 0.03, contact));
    }

    fn aimHook(r: *Rig, g: *const sim.Game) void {
        if (g.hook != null) r.hook_opacity = 0;
        const raise = g.hookRaise();
        if (raise == 0) return;
        const left = if (g.hook) |*thrown| thrown.left else g.current.left;
        const load = g.hookLoad();
        const held = melee.inHand(hookshot.hand.add(v(0.084 * load.pull, 0.166 * load.kick - 0.067 * load.pull, -0.215 * load.kick - 0.182 * load.pull)), left);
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

    pub fn shieldImpact(r: *const Rig) V {
        const right = hero_action.Weapon.isShield(r.weapon) and !hero_action.Weapon.isShield(r.off_weapon);
        const shield = Shield.init(r, if (right) .right else .left);
        return r.point(along(if (right) r.grip else r.hand, shield.normal, Shield.offset + 0.05));
    }

    pub fn bowGlintPoint(r: *const Rig) V {
        return r.point(r.arrowTip());
    }

    pub fn spellFocus(r: *const Rig) V {
        const grip, const axis = if (r.left_attack) .{ r.hand, r.off_axis } else .{ r.grip, r.axis };
        return r.point(focusCrown(grip, axis, r.weapon == .staff));
    }

    pub fn bladePoint(r: *const Rig, fraction: f32) V {
        if (r.left_attack) return melee.bladeAt(r.hand, r.off_axis, r.edgeReach(r.off_weapon), fraction);
        const point_on_axis = melee.bladeAt(along(r.grip, r.axis, r.spear_slide), r.axis, r.edgeReach(r.weapon), fraction);
        return if (r.weapon == .poleaxe) along(point_on_axis, r.edge, melee.axe_depth * fraction) else point_on_axis;
    }

    fn edgeReach(r: *const Rig, item: ?hero_action.Weapon) f32 {
        return if (item) |held| melee.swipeReach(held, r.reach) else r.reach;
    }
};

pub fn stanceTilt(g: *const sim.Game) f32 {
    return g.motion.runLean() + 0.10 * g.motion.guard - 0.19 * g.startled;
}

pub fn stanceBob(g: *const sim.Game) f32 {
    return g.motion.bob() - 0.048 * g.motion.guard - 0.109 * g.motion.blockYield() - 0.055 * g.startled;
}

pub fn stanceShare(g: *const sim.Game, t: f32) f32 {
    return switch (g.current.action) {
        .roll => 1 - calc.ease(t, 0, 0.19),
        .cast => 1 - calc.window(t, 0, 0.21, 0.80, 1),
        .quick_shot, .charged_shot => 1 - g.bowRaise(),
        .idle, .swing, .heavy, .hook, .parry, .drink, .stagger => 1,
    };
}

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
        if (hero_action.Weapon.isBow(rig.weapon) and rig.bow_raise > 0 and side > 0 and rig.wake_hands == null) {
            const draw = rig.bow_raise * calc.ease(rig.hand.subtract(hand).dotProduct(rig.bow_forward), bow.rest_pull, hero_action.charged_shot.pull);
            const elbow_dir = pole(side).lerp(v(0.34, 0.18, -1), draw);
            return .{ .arm = at(shoulder, melee.wristAt(shoulder, hand, axis), elbow_dir), .palm = hand };
        }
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
    const rig = p.map.rig;
    const free = rig.freeHand(side);
    var fingers = blendDirection(lower, rl.math.vector3Normalize(hand.subtract(arm.wrist)), 0.36 * free);
    var across = paper.orthogonal(arm.hinge, fingers);
    var flat: f32 = 0;
    if (rig.wake_hands) |hands| {
        flat = hands.relax;
        const plant = if (side > 0) hands.plant else 0;
        fingers = blendDirection(fingers, hands.forward, plant);
        const ground = rl.math.vector3CrossProduct(hands.up, hands.forward);
        across = paper.orthogonal(rl.math.vector3Lerp(arm.hinge, ground, plant), fingers);
    }
    const palm_up = rl.math.vector3CrossProduct(fingers, across);
    const loose = free * (1 - flat);
    const center = hand.lerp(along(arm.wrist, fingers, melee.wrist_to_grip), loose);
    const width = 0.098 - 0.014 * loose;
    const depth = 0.096 - 0.006 * loose - 0.044 * flat;
    const inside = across.scale(-side);
    var palm = section(4, center, across, palm_up, width, depth);
    const bend_at = along(center, fingers, 0.042 + 0.022 * flat);
    const curl = fingers.scale(side);
    var knuckles = section(4, bend_at, blendDirection(across, curl, 0.30 * loose), palm_up, width * 0.9, depth * 0.92);
    const end = along(along(bend_at, fingers, 0.028 - 0.022 * loose), inside, 0.012 + 0.045 * loose);
    var tips = section(4, end, blendDirection(across, curl, 0.88 * loose), palm_up, width * 0.64, depth * 0.76);
    const base = along(along(center, fingers, -0.028), palm_up, 0.48 * depth);
    const thumb = along(along(center, fingers, 0.019), palm_up, 0.89 * depth);
    var root = section(4, base, across, palm_up, 0.039, 0.035);
    var pad = section(4, along(thumb, inside, 0.022), across, palm_up, 0.029, 0.028);
    const thumb_end = along(along(thumb, fingers, 0.027 - 0.006 * loose), inside, 0.043 + 0.013 * loose);
    var tip = section(4, thumb_end, blendDirection(across, curl, 0.65 * loose), palm_up, 0.021, 0.019);
    if (rig.wake_hands != null) {
        for ([_]*[4]V{ &wrist, &palm, &knuckles, &tips, &root, &pad, &tip }) |rim| {
            for (rim) |*point| point.* = p.map.rested(point.*);
        }
    }
    p.join(&seam, &wrist, leather);
    p.join(&wrist, &palm, leather);
    p.join(&palm, &knuckles, leather);
    p.join(&knuckles, &tips, leather);
    p.quad(tips[0], tips[1], tips[2], tips[3], 0x79634e);
    p.quad(root[3], root[2], root[1], root[0], leather);
    p.join(&root, &pad, leather);
    p.join(&pad, &tip, leather);
    p.quad(tip[0], tip[1], tip[2], tip[3], 0x79634e);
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

fn buckler(p: Paper, hand: V, frame: Shield, mirror: bool) void {
    const n = frame.normal;
    const center = along(hand, n, Shield.offset);
    const back = section(12, along(center, n, -0.032), frame.right, frame.up, 0.313, 0.327);
    const rim = section(12, center, frame.right, frame.up, Shield.rx, Shield.ry);
    const face = section(12, along(center, n, 0.011), frame.right, frame.up, 0.295, 0.308);
    p.fan(along(center, n, -0.032), &back, 0x926b48);
    p.join(&back, &rim, ink);
    p.join(&rim, &face, if (mirror) 0xd2a65d else 0x805c41);
    if (mirror) {
        p.fan(along(center, n, 0.047), &face, 0x9abecf);
    } else {
        p.fan(along(center, n, 0.031), &face, 0xbd8a57);
        const boss = section(8, along(center, n, 0.032), frame.right, frame.up, 0.061, 0.063);
        p.fan(along(center, n, 0.056), &boss, 0x897155);
    }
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
            const tint: u24 = switch (r.weapon.?) {
                .black_widow => if (i == 2) 0xa72d49 else 0x423553,
                .flame_bow => if (i % 2 == 0) 0xe49233 else 0x9a3723,
                else => if (i % 2 == 0) 0xb1834f else 0xc0965e,
            };
            p.rod(last, point, prior.width, station.width, tint);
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

const staff_top = 0.79;
const staff_radius = 0.056;
const staff_foot = 0.79;

const wand_top = 0.37;
const wand_radius = 0.029;

fn focusCrown(grip: V, axis: V, staff: bool) V {
    return along(grip, axis, if (staff) staff_top + 4.3 * staff_radius else wand_top + 4.3 * wand_radius);
}

fn handGear(p: Paper, item: hero_action.Weapon, grip: V, axis: V, offhand: bool) void {
    const r = p.map.rig;
    const wood: u24 = 0x8f603b;
    var steel = p.banded(wardrobe.steel_band);
    steel.map.offhand = offhand;
    switch (item) {
        .needlepoint => {
            const base = melee.bladeAt(grip, axis, r.reach, 0);
            const end = melee.bladeAt(grip, axis, melee.swipeReach(item, r.reach), 1);
            const cross = paper.orthogonal(v(1, 0, 0), axis);
            p.rod(along(grip, axis, -0.12), base, 0.034, 0.03, 0x702f46);
            steel.rod(along(base, cross, -0.12), along(base, cross, 0.12), 0.026, 0.026, 0xb88a59);
            steel.rod(base, along(base, axis, 0.09), 0.04, 0.06, 0x785676);
            steel.rod(along(base, axis, 0.09), end, 0.06, 0.003, 0xb2c9d2);
        },
        .sword => if (offhand) {
            const base = melee.bladeAt(grip, axis, r.reach, 0);
            const tip = melee.bladeAt(grip, axis, r.reach, 1);
            p.rod(grip.subtract(axis.scale(0.13)), base, 0.032, 0.029, wood);
            steel.rod(base, tip, 0.052, 0.004, 0xd2dbcf);
        } else blade(p),
        .bow, .flame_bow, .black_widow => longbow(p),
        .buckler, .mirror_shield => buckler(if (item == .mirror_shield) steel else p, grip, .init(r, if (offhand) .left else .right), item == .mirror_shield),
        .moth_lantern => {
            const top = along(grip, axis, 0.15);
            const base = along(grip, axis, 0.43);
            steel.rod(along(grip, axis, -0.08), top, 0.028, 0.031, 0x88704f);
            steel.rod(top, along(top, axis, 0.06), 0.06, 0.145, 0x855933);
            p.rod(along(top, axis, 0.06), base, 0.106, 0.125, 0x84d2cd);
            steel.rod(base, along(base, axis, 0.11), 0.15, 0.026, 0xb27a3e);
            const cross = paper.orthogonal(v(1, 0, 0), axis);
            for ([_]V{ cross, axis.crossProduct(cross) }) |dir| {
                for ([_]f32{ -1, 1 }) |sign| {
                    const side = dir.scale(0.116 * sign);
                    steel.rod(along(top, axis, 0.055).add(side), base.add(side), 0.016, 0.016, 0x765137);
                }
            }
        },
        .mace => {
            p.rod(grip.subtract(axis.scale(0.16)), grip.add(axis.scale(0.58)), 0.036, 0.028, wood);
            steel.rod(grip.add(axis.scale(0.40)), grip.add(axis.scale(0.50)), 0.049, 0.115, 0x7b8c90);
            steel.rod(grip.add(axis.scale(0.50)), grip.add(axis.scale(melee.mace_head_end)), 0.115, 0.056, 0xb1beb6);
        },
        .poleaxe => {
            p.rod(grip.subtract(axis.scale(0.50)), grip.add(axis.scale(1.25)), 0.039, 0.027, wood);
            const side = r.edge;
            const front = grip.add(axis.scale(melee.poleaxe_head_end));
            const heel = grip.add(axis.scale(0.91));
            const edge = front.add(side.scale(melee.axe_depth));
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
            const top = grip.add(axis.scale(if (staff) staff_top else wand_top));
            const foot = grip.subtract(axis.scale(if (staff) staff_foot else 0.07));
            const radius: f32 = if (staff) staff_radius else wand_radius;
            p.rod(foot, top, radius, radius * 0.65, wood);
            const crown = top.add(axis.scale(2.3 * radius));
            p.rod(top, crown, radius * 0.55, radius * 1.35, 0xcd9254);
            p.rod(crown, focusCrown(grip, axis, staff), radius * 1.35, 0.003, 0xf9c377);
        },
        .hookshot, .barbed_hookshot => {
            hookshot.launcher(p, steel, grip, axis);
            if (item == .barbed_hookshot) {
                const barrel = hookshot.muzzle(grip, axis);
                steel.rod(along(barrel, axis, -0.11), barrel, 0.097, 0.087, 0xa43b38);
            }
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
    if (rig.weapon) |weapon| handGear(faded(p, rig.weapon_opacity), weapon, along(grip, main_axis, rig.spear_slide), main_axis, false);
    if (rig.off_weapon) |weapon| handGear(faded(p, rig.off_opacity), weapon, hand, off_axis, true);
    if (rig.waxGlow()) |glow| {
        const film = faded(p, glow.strength);
        for ([_]f32{ 0.34, 0.5, 0.66, 0.82 }, 0..) |fraction, i| {
            const bead = rig.waxedAt(fraction).add(v(0, if (i % 2 == 0) 0.014 else -0.014, 0));
            film.rod(along(bead, v(0, 1, 0), -0.034), along(bead, v(0, 1, 0), 0.034), 0.038, 0.024, 0xe4f58c);
        }
    }
    if (rig.flask) |flask| {
        p = faded(p, flask.opacity);
        if (flask.kind.consumable()) |item| {
            const tip = along(grip, main_axis, Draught.mouth_to_grip);
            switch (item) {
                .firebomb, .poison_vial, .pitch_jar, .rancid_meat, .smokebomb => firebomb.model(p, item, along(grip, main_axis, firebomb.radius), main_axis),
                .murkberry, .brineberry => {
                    const brine = item == .brineberry;
                    p.rod(grip, along(tip, main_axis, -0.045), 0.035, 0.067, if (brine) 0xa13943 else 0x673769);
                    p.rod(along(tip, main_axis, -0.045), tip, 0.067, 0.032, if (brine) 0xde6051 else 0x995287);
                    p.rod(grip, along(grip, main_axis, -0.052), 0.041, 0.012, 0x68934f);
                },
                .cracked_fragment, .chipped_fragment, .balanced_fragment, .prismatic_fragment => p.rod(along(grip, main_axis, -0.11), tip, 0.055, 0.015, switch (item) {
                    .chipped_fragment => 0x72b5df,
                    .balanced_fragment => 0xe4b568,
                    .prismatic_fragment => 0xc394e9,
                    else => 0x86bcba,
                }),
                .glowcap_morsel, .bloodcap => {
                    p.rod(along(grip, main_axis, -0.06), along(tip, main_axis, -0.05), 0.03, 0.036, 0xd8dcb4);
                    p.rod(along(tip, main_axis, -0.055), along(tip, main_axis, -0.02), 0.105, 0.09, if (item == .bloodcap) 0x932942 else 0x5fae8a);
                    p.rod(along(tip, main_axis, -0.02), along(tip, main_axis, 0.03), 0.09, 0.03, if (item == .bloodcap) 0xe35348 else 0x9be7ae);
                },
                .duskroot => {
                    p.rod(along(grip, main_axis, -0.12), grip, 0.01, 0.036, 0x4a3350);
                    p.rod(grip, along(tip, main_axis, -0.03), 0.036, 0.062, 0x6b4668);
                    p.rod(along(tip, main_axis, -0.03), tip, 0.062, 0.03, 0x8a5b6e);
                    p.rod(tip, along(tip, main_axis, 0.07), 0.018, 0.006, 0x6f8a4f);
                },
                .firefly_wax => {
                    const palm = if (flask.off_hand) hand else grip;
                    p.rod(along(palm, v(0, 1, 0), -0.05), palm, 0.052, 0.075, 0xa88a3c);
                    p.rod(palm, along(palm, v(0, 1, 0), 0.05), 0.075, 0.046, 0xe4f58c);
                },
                .crystal_echo => {
                    const heart = along(grip, main_axis, 0.21);
                    p.rod(along(heart, main_axis, -0.19), heart, 0.014, 0.092, 0x5f9ec4);
                    p.rod(heart, along(heart, main_axis, 0.23), 0.092, 0.008, 0xa9e0f0);
                },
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
    defer g.deinit();
    const idle = @import("figure_pose.zig").heroRig(&g, area);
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
        const rig = @import("figure_pose.zig").heroRig(&g, area);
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
    const standing = @import("figure_pose.zig").heroRig(&g, area);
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
    defer g.deinit();
    g.motion.look_up = 0.5;
    const raised = Rig.init(&g, 0, 0, melee.carry, area).head.radians();
    g.start(.drink);
    g.drinking = .life;
    try std.testing.expectApproxEqAbs(raised, Rig.init(&g, 0, 0, melee.carry, area).head.radians(), 0.001);

    g.deinit();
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
    defer g.deinit();
    g.clearFoes();
    const idle = @import("figure_pose.zig").heroRig(&g, area);
    g.start(.drink);
    g.drinking = .life;
    const ticks = sim_time.ticksOf(hero_action.drink_time);
    var last: ?V = null;
    var highest: f32 = 0;
    for (0..ticks + 1) |i| {
        const t = calc.number(i) / calc.number(ticks);
        g.current.timer = g.current.duration * (1 - t);
        const r = @import("figure_pose.zig").heroRig(&g, area);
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
    const settled = @import("figure_pose.zig").heroRig(&g, area);
    try std.testing.expect(settled.flask.?.opacity == 0 and settled.weapon_opacity == idle.weapon_opacity);
    try std.testing.expect(rl.math.vector3Distance(settled.grip, idle.grip) < 0.001);
    try std.testing.expectApproxEqAbs(idle.head.radians(), settled.head.radians(), 0.001);
}

test "the bow clears the ground from standing to seated at a crystal" {
    const area = try arena.testArena();
    defer area.destroy();
    const forward = v(0, 0, 1);
    var g = sim.Game.with(.{ .pos = calc.zero, .face = forward, .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    defer g.deinit();
    g.resting = .{ .crystal = 0, .from = calc.zero, .seat = calc.zero, .face_from = forward, .face_to = forward };
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..9) |sample| {
        g.resting.?.age = @as(f32, @floatFromInt(sample)) / 8 * rest_model.sit_time;
        const rig = @import("figure_pose.zig").heroRig(&g, area);
        dress(&rig, false, &mesh);
        for (mesh.vertices.items) |vertex| try std.testing.expect(vertex.p.y >= -0.003);
    }
}

test "texture rides with the hero's legs, arms, cape and sword instead of sliding over them" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1) }, area);
    defer g.deinit();
    g.clearFoes();
    var still = paper.Mesh{};
    defer still.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    dress(&@import("figure_pose.zig").heroRig(&g, area), false, &still);
    for (0..40) |_| g.update(.{ .move = v(1, 0, 0.4), .aim = v(0, 0, 1) }, area);
    g.update(.{ .attack = true, .aim = v(0, 0, 1) }, area);
    for (0..12) |_| g.update(.{ .move = v(1, 0, 0.4) }, area);
    const pose = @import("figure_pose.zig").heroRig(&g, area);
    dress(&pose, false, &moving);
    try paper.expectPaintedOn(still.vertices.items, moving.vertices.items);
    dress(&pose, false, &still);
    try std.testing.expectEqualSlices(paper.Vertex, moving.vertices.items, still.vertices.items);
}

test "hip lantern stays suspended at fixed length as the hero moves and guards" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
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
        defer g.deinit();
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
    for ([_]V{ v(0, 0, 0.46), v(0, 0, 1), v(0, 0, -1), v(1, 0, 0), v(-0.7, 0, 0.7) }) |move| {
        var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1) }, area);
        defer g.deinit();
        g.clearFoes();
        for (0..120) |_| {
            g.update(.{ .move = move, .aim = v(0, 0, 1) }, area);
            const r = @import("figure_pose.zig").heroRig(&g, area);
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
    const forward = v(0, 0, 1);
    var g = sim.Game.with(.{ .pos = calc.zero, .face = forward, .resting = rest_model.Rest{ .crystal = 0, .from = calc.zero, .seat = calc.zero, .face_from = forward, .face_to = forward } }, area);
    defer g.deinit();
    for (0..21) |i| {
        g.resting.?.age = @as(f32, @floatFromInt(i)) / 20 * rest_model.sit_time;
        const r = @import("figure_pose.zig").heroRig(&g, area);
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
    const r = @import("figure_pose.zig").heroRig(&g, area);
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
    var g = sim.Game.fresh(area);
    defer g.deinit();
    for ([_]hero_action.Action{ .idle, .parry }) |action| {
        g.current.action = action;
        g.current.duration = 1;
        g.current.timer = 1 - hero_action.parry_open;
        g.motion.guard = if (action == .idle) 1 else 0;

        g.restoreCharacter(.{});
        const left = @import("figure_pose.zig").heroRig(&g, area);
        const left_shield = Shield.init(&left, .left);
        const left_center = along(left.hand, left_shield.normal, Shield.offset);

        g.restoreCharacter(.{ .loadout = .{ .right = .{ .buckler, .bow }, .left = .{ .sword, .wand } } });
        const right = @import("figure_pose.zig").heroRig(&g, area);
        const right_shield = Shield.init(&right, .right);
        const right_center = along(right.grip, right_shield.normal, Shield.offset);

        try std.testing.expect(right.grip.z > right.hand.z);
        try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(melee.inHand(left_center, true), right_center), 1e-5);
        try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(melee.inHand(left_shield.handle, true), right_shield.handle), 1e-5);
    }
}

test "empty hands hang evenly and swing opposite each other" {
    const area = try arena.testArena();
    defer area.destroy();
    const pose = @import("figure_pose.zig");
    var g = sim.Game.with(.{ .loadout = progression.Loadout{ .right = @splat(.empty), .left = @splat(.empty) } }, area);
    defer g.deinit();
    const idle = pose.heroRig(&g, area);
    try std.testing.expect(idle.grip.y < 0.66 and idle.grip.x > 0.4);
    try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(idle.hand, melee.inHand(idle.grip, true)), 0.001);
    for ([_]f32{ motion.walk_speed, motion.sprint_speed }) |speed| {
        for (0..24) |i| {
            g.motion = .{ .moving = 1, .speed = speed, .gait = @as(f32, @floatFromInt(i)) / 24 };
            const r = pose.heroRig(&g, area);
            const swing = g.motion.armSwing();
            if (@abs(swing) > 0.5) try std.testing.expect((r.grip.z - r.hand.z) * swing > 0.08);
            for ([_]f32{ 1, -1 }, [_]V{ r.grip, r.hand }, [_]V{ r.mainHandAxis(), r.offHandAxis() }) |side, hand, axis| {
                const arm = Arm.posed(&r, hand, axis, side).arm;
                try std.testing.expectApproxEqAbs(melee.forearm_length, rl.math.vector3Distance(arm.elbow, arm.wrist), 0.001);
            }
        }
    }
}

test "the hero's trunk carries a guard or a sprint into every action and out of a swing" {
    const area = try arena.testArena();
    defer area.destroy();
    const pose = @import("figure_pose.zig");
    const trunk = struct {
        fn of(g: *const sim.Game, a: *arena.Arena) [5]V {
            const r = pose.heroRig(g, a);
            return .{ r.frame.origin, r.frame.y, r.frame.vector(r.chest(v(0, 1, 0)).subtract(r.chest(calc.zero))), r.frame.vector(r.chest(v(1, 0, 0)).subtract(r.chest(calc.zero))), r.frame.point(r.torso(r.headLocal(v(0, 0.3, 0.3)))) };
        }
        fn expectNear(a: [5]V, b: [5]V, limit: f32) !void {
            for (a, b) |from, to| if (from.distance(to) > limit) {
                std.debug.print("trunk moved {d:.4}\n", .{from.distance(to)});
                return error.TrunkSnaps;
            };
        }
    };
    const guarding = motion.Motion{ .guard = 1 };
    const sprinting = motion.Motion{ .moving = 1, .speed = motion.sprint_speed, .gait = 0.2 };
    const strafing = motion.Motion{ .moving = 1, .speed = motion.walk_speed, .gait = 0.2, .forward = 0, .lateral = 1 };
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1) }, area);
    defer g.deinit();
    g.clearFoes();
    for ([_]motion.Motion{ guarding, sprinting, strafing }) |moving| {
        g.motion = moving;
        g.current = .{};
        const before = trunk.of(&g, area);
        for (std.enums.values(hero_action.Action)) |action| {
            if (action == .idle) continue;
            errdefer std.debug.print("starting {s} at guard {d} speed {d}\n", .{ @tagName(action), moving.guard, moving.speed });
            g.current = .{ .action = action, .duration = 1, .timer = 1 };
            try trunk.expectNear(before, trunk.of(&g, area), 0.001);
        }
        g.current = .{};
        var last = before;
        for (0..sim_time.ticksOf(hero_action.chain_window)) |i| {
            g.current.chain = @as(f32, @floatFromInt(i)) * sim_time.tick;
            const next = trunk.of(&g, area);
            errdefer std.debug.print("returning at {d:.3}\n", .{g.current.chain});
            try trunk.expectNear(last, next, 0.05);
            last = next;
        }
    }
}

test "the bow leaves the string hand free until the draw" {
    const area = try arena.testArena();
    defer area.destroy();
    const pose = @import("figure_pose.zig");
    var g = sim.Game.with(.{ .loadout = progression.Loadout{ .right = .{ .bow, .empty }, .left = @splat(.empty) } }, area);
    defer g.deinit();
    const lowered = pose.heroRig(&g, area);
    try std.testing.expect(lowered.grip.y < 0.66 and lowered.freeHand(1) == 1 and lowered.freeHand(-1) == 0);
    g.current = .{ .weapon = .bow, .action = .charged_shot, .duration = 1 };
    g.current.timer = 1 - g.current.action.shot().?.weight.contact;
    const drawn = pose.heroRig(&g, area);
    try std.testing.expect(drawn.freeHand(1) == 0 and drawn.freeHand(-1) == 0);
    g.current.timer = 0;
    const settled = pose.heroRig(&g, area);
    try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(lowered.grip, settled.grip), 0.001);
}

test "spear and poleaxe use two hands while an upright staff leaves one hand free throughout a stride" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]hero_action.Weapon{ .spear, .poleaxe, .staff }) |weapon| {
        var g = sim.Game.with(.{ .loadout = progression.Loadout{ .right = .{ weapon, .empty }, .left = @splat(.empty) } }, area);
        defer g.deinit();
        for ([_]f32{ 0, motion.walk_speed, motion.sprint_speed }) |speed| {
            for (0..16) |i| {
                g.motion = .{ .moving = if (speed > 0) 1 else 0, .speed = speed, .gait = @as(f32, @floatFromInt(i)) / 16 };
                const r = @import("figure_pose.zig").heroRig(&g, area);
                if (weapon == .staff) {
                    try std.testing.expect(r.frame.vector(r.axis).y > 0.9999);
                    try std.testing.expect(r.grip.x > 0.47 and r.hand.x < -0.32);
                    try std.testing.expect(r.freeHand(-1) > 0.999);
                    try std.testing.expect(r.point(r.grip).y - staff_foot >= g.pos.y);
                    continue;
                }
                if (weapon == .spear) {
                    try std.testing.expect(r.hand.x < -0.21 and r.axis.z > 0.93);
                } else try std.testing.expect(r.hand.z > 0.23 and r.hand.x < 0);
                try std.testing.expectApproxEqAbs(@as(f32, 0), r.freeHand(-1), 0.001);
                const offset = r.grip.subtract(r.hand);
                try std.testing.expect(rl.math.vector3Length(rl.math.vector3CrossProduct(offset, r.axis)) < 0.001);
            }
        }
    }
}

test "a sole left weapon is drawn and used in its owning hand" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .loadout = progression.Loadout{ .right = @splat(.empty), .left = .{ .sword, .buckler } } }, area);
    defer g.deinit();
    g.clearFoes();
    const idle = @import("figure_pose.zig").heroRig(&g, area);
    try std.testing.expectEqual(@as(?hero_action.Weapon, null), idle.weapon);
    try std.testing.expectEqual(@as(?hero_action.Weapon, .sword), idle.off_weapon);

    g.update(.{ .attack = true }, area);
    const swinging = @import("figure_pose.zig").heroRig(&g, area);
    try std.testing.expect(g.current.action == .swing and swinging.left_attack);
    try std.testing.expectEqual(@as(?hero_action.Weapon, .sword), swinging.off_weapon);

    g.deinit();
    g = sim.Game.with(.{ .loadout = progression.Loadout{ .right = @splat(.empty), .left = .{ .buckler, .sword } } }, area);
    for (0..24) |_| g.update(.{ .guard = true }, area);
    const guarding = @import("figure_pose.zig").heroRig(&g, area);
    try std.testing.expectEqual(@as(?hero_action.Weapon, null), guarding.weapon);
    try std.testing.expectEqual(@as(?hero_action.Weapon, .buckler), guarding.off_weapon);
    try std.testing.expect(guarding.hand.z > guarding.grip.z);
}

test "left sword swings mirror the shoulder rotation and preserve arm lengths" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1), .current = sim.CurrentAction{ .duration = 1 } }, area);
    defer g.deinit();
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
        const right = @import("figure_pose.zig").heroRig(&g, area);

        g.restoreCharacter(.{ .loadout = .{ .right = .{ .buckler, .bow }, .left = .{ .sword, .wand } } });
        g.current.left = true;
        const left = @import("figure_pose.zig").heroRig(&g, area);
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
    var g = sim.Game.with(.{
        .loadout = progression.Loadout{ .right = .{ .buckler, .bow }, .left = .{ .sword, .wand } },
        .current = sim.CurrentAction{ .duration = 1 },
    }, area);
    defer g.deinit();
    var idle_mesh = paper.Mesh{};
    defer idle_mesh.deinit();
    const idle = @import("figure_pose.zig").heroRig(&g, area);
    dress(&idle, false, &idle_mesh);

    g.current.action = .heavy;
    g.current.left = true;
    g.current.timer = 0.42;
    const active = @import("figure_pose.zig").heroRig(&g, area);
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
    const Sample = struct { action: hero_action.Action, follow: ?melee.Cut = null };
    for ([_]Sample{
        .{ .action = .idle },                   .{ .action = .swing },                  .{ .action = .heavy },                  .{ .action = .roll },
        .{ .action = .heavy, .follow = .back }, .{ .action = .heavy, .follow = .fore }, .{ .action = .swing, .follow = .back }, .{ .action = .swing, .follow = .fore },
        .{ .action = .idle, .follow = .back },  .{ .action = .idle, .follow = .fore },
    }) |sample| {
        const action = sample.action;
        var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1), .current = sim.CurrentAction{ .action = action, .duration = 1, .cut = sample.follow orelse .fore } }, area);
        defer g.deinit();
        if (sample.follow != null and action.strike() != null) g.current.strike_link = 1;
        for (0..101) |i| {
            const t = @as(f32, @floatFromInt(i)) / 100;
            g.current.timer = 1 - t;
            if (action == .idle) {
                if (sample.follow != null) g.current.chain = hero_action.chain_window * (1 - t) else g.motion.guard = t;
            }
            errdefer std.debug.print("pose sample {any}\n", .{sample});
            var actors = art.Actors.init(&g, area);
            defer actors.deinit();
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

test "ladder ascent and descent keep a boot and a glove on the rungs and step across the lip" {
    const area = try arena.testArena();
    defer area.destroy();
    try @import("game_fixture.zig").onTerrainMap(area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const l = area.groundMap().ladders.constSlice()[0];
    const ladder = arena.terrain.Ladder;
    g.pos = l.endpoint(.foot);
    g.face = v(l.dx, 0, l.dz);
    const first = arena.floor_y + l.low + ladder.first_rung;
    for ([_]bool{ true, false }) |up| {
        g.update(.{ .interact = true }, area);
        try std.testing.expect(g.climb != null);
        var previous = g.figurePosition();
        var plants = [_]usize{ 0, 0 };
        var grips = [_]usize{ 0, 0 };
        var peak_sway: f32 = 0;
        for (0..sim_time.ticksOf((l.high - l.low) / arena.terrain.climb_speed) + 2) |_| {
            if (g.climb == null) break;
            g.update(.{ .move = v(0, 0, if (up) -1 else 1) }, area);
            const rig = @import("figure_pose.zig").heroRig(&g, area);
            errdefer std.debug.print("ladder up={} feet={any} figure={any} previous={any}\n", .{ up, g.pos, g.figurePosition(), previous });
            try std.testing.expect(g.figurePosition().distance(previous) < 0.05);
            previous = g.figurePosition();
            const climb = arena.Climb.pose(g.climb, area);
            if (climb.travel < 0.36 or climb.remaining < 1.11) continue;
            try std.testing.expect(rig.weapon_opacity == 0 and rig.off_opacity == 0);
            const frame = melee.bodyFrame(g.pos, g.face, 0, 0);
            peak_sway = @max(peak_sway, @abs(rig.frame.origin.subtract(g.figurePosition()).dotProduct(frame.x)));
            for (rig.legs, [_]V{ rig.hand, rig.grip }, leg_sides, 0..) |leg, hand, side, i| {
                try std.testing.expectApproxEqAbs(motion.Motion.thigh_length, leg.hip.distance(leg.knee), 0.001);
                try std.testing.expectApproxEqAbs(motion.Motion.shin_length, leg.knee.distance(leg.ankle), 0.001);
                if (climb.rungPhase(side) <= ladder.rung_spacing) {
                    const at = rig.point(leg.ankle);
                    const rung = (at.y - sole_drop - ladder.rung_thickness / 2 - first) / ladder.rung_spacing;
                    try std.testing.expectApproxEqAbs(@round(rung), rung, 0.01);
                    plants[i] += 1;
                }
                var arms = climb;
                arms.travel += 0.12;
                if (arms.rungPhase(-side) <= ladder.rung_spacing) {
                    const at = rig.point(hand);
                    const rung = (at.y - first) / ladder.rung_spacing;
                    try std.testing.expectApproxEqAbs(@round(rung), rung, 0.01);
                    try std.testing.expectApproxEqAbs(ladder.grip_reach, at.subtract(g.pos).dotProduct(frame.z), 0.004);
                    grips[i] += 1;
                }
            }
        }
        try std.testing.expect(g.climb == null);
        try std.testing.expect(peak_sway > 0.040 and peak_sway < 0.045);
        for (plants, grips) |feet, hands| try std.testing.expect(feet > 15 and hands > 15);
        try std.testing.expectEqual(l.endpoint(if (up) .top else .foot), g.pos);
    }
}

test "spear feeds through the guide hand without a wrist reversal at the shoulder" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]hero_action.Action{ .swing, .heavy }) |action| {
        var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right = .{ .spear, .empty } } }, area);
        defer g.deinit();
        g.clearFoes();
        const pose = @import("figure_pose.zig");
        var last = pose.heroRig(&g, area);
        const weight = hero_action.strikeWeight(.spear, action).?;
        var feed: f32 = 0;
        g.start(action);
        var walking = false;
        while (g.current.action == action) {
            @import("game_attack.zig").advanceAction(&g, .{}, &walking, area);
            const r = pose.heroRig(&g, area);
            const u = g.actionProgress();
            errdefer std.debug.print("{s} at {d:.3}\n", .{ @tagName(action), u });
            try std.testing.expect(r.grip.distance(last.grip) < 0.11);
            try std.testing.expect(r.hand.distance(last.hand) < 0.11);
            try std.testing.expect(r.grip.distance(r.hand) > 0.21);
            if (u >= weight.contact - 0.17 and u < weight.contact + 0.16) {
                const tip = r.point(r.bladePoint(1));
                try std.testing.expect(@abs(tip.y - 1.02) < 0.115 and @abs(tip.x) < 0.12);
                feed = @max(feed, r.spear_slide);
            }
            last = r;
        }
        try std.testing.expect(feed > 0.09);
    }
}

test "bow string clears the fingers while the bow arm stays up" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right = .{ .bow, .empty } } }, area);
    defer g.deinit();
    g.bow_direction = g.face;
    const pose = @import("figure_pose.zig");
    for ([_]hero_action.Action{ .quick_shot, .charged_shot }) |action| {
        const contact = action.shot().?.weight.contact;
        g.current = .{ .weapon = .bow, .action = action, .duration = 1, .timer = 1 - contact };
        const drawn = pose.heroRig(&g, area);
        try std.testing.expect(drawn.grip.distance(drawn.bowNock()) < 0.061);
        g.current.timer -= 0.098;
        const loose = pose.heroRig(&g, area);
        try std.testing.expect(loose.grip.z < drawn.grip.z - 0.15);
        try std.testing.expect(loose.hand.distance(drawn.hand) < 0.01);
        try std.testing.expectApproxEqAbs(bow.rest_pull, loose.bow_draw, 0.001);
        try std.testing.expect(loose.nock_opacity == 0);
    }
}

test "spear lunge plants the front boot and takes no step into a wall" {
    for ([_]bool{ false, true }) |blocked| {
        var map = @import("world.zig").World{};
        defer map.deinit();
        if (blocked) _ = try map.add(.{ .kind = .wall, .x = 0, .z = arena.actor_radius + 0.105, .shape = .{ .w = 3, .d = 0.2, .top = 2 } });
        const area = try @import("game_fixture.zig").loadedArena(&map);
        defer area.destroy();
        var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right = .{ .spear, .empty } } }, area);
        defer g.deinit();
        const weight = hero_action.strikeWeight(.spear, .heavy).?;
        g.start(.heavy);
        var peak: f32 = 0;
        var planted: ?f32 = null;
        for (0..sim_time.ticksOf(weight.time * 0.75)) |_| {
            var walking = false;
            @import("game_attack.zig").advanceAction(&g, .{}, &walking, area);
            const rig = @import("figure_pose.zig").heroRig(&g, area);
            const foot = rig.point(rig.legs[1].ankle);
            const rear = rig.point(rig.legs[0].ankle);
            const phase = melee.advanceFraction(g.actionProgress(), weight.contact);
            if (!blocked and phase > 0 and phase < 1) {
                const support = if (phase < 0.5) rear else foot;
                errdefer std.debug.print("step {d} support {any}\n", .{ phase, support });
                try std.testing.expectApproxEqAbs(g.pos.y + sole_drop, support.y, 0.005);
                try std.testing.expectApproxEqAbs(if (phase < 0.5) -ankle_fore else weight.advance + ankle_fore, support.z, 0.005);
            }
            peak = @max(peak, foot.y - g.pos.y - sole_drop);
            if (!blocked and phase > 0.50) {
                if (planted) |z| try std.testing.expectApproxEqAbs(z, foot.z, 0.005);
                planted = foot.z;
            }
        }
        if (blocked) {
            try std.testing.expect(g.current.step_distance < 0.02 and peak < 0.04);
        } else {
            try std.testing.expectApproxEqAbs(weight.advance, g.current.step_distance, 0.001);
            try std.testing.expect(planted != null and peak > 0.08);
        }
    }
}

test "a turn at full draw pivots around one fixed boot" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right = .{ .bow, .empty } } }, area);
    defer g.deinit();
    g.current = .{ .weapon = .bow, .action = .charged_shot, .duration = 1, .timer = 1 - hero_action.charged_shot.weight.contact };
    const pose = @import("figure_pose.zig");
    var previous = pose.heroRig(&g, area);
    var lifted = [_]bool{ false, false };
    for (1..121) |i| {
        const before = g.face;
        g.face = calc.heading(calc.number(i) * std.math.tau / 120, 0);
        g.bow_direction = g.face;
        g.motion.step(calc.zero, g.face, before, .{ .pivot = true }, 0, calc.number(i) * sim_time.tick, sim_time.tick);
        const rig = pose.heroRig(&g, area);
        var fixed = false;
        for (rig.legs, previous.legs, 0..) |leg, last, k| {
            const foot = rig.point(leg.ankle);
            if (foot.y > sole_drop + 0.042) lifted[k] = true;
            if (foot.y < sole_drop + 0.01 and calc.distXZ(foot, previous.point(last.ankle)) < 0.001) fixed = true;
        }
        errdefer std.debug.print("pivot tick {}\n", .{i});
        try std.testing.expect(fixed);
        previous = rig;
    }
    try std.testing.expect(lifted[0] and lifted[1]);
}

test "stationary casts and blocks absorb weight without dragging either sole" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]hero_action.Weapon{ .wand, .staff, .buckler }) |weapon| {
        var g = sim.Game.with(.{ .loadout = progression.Loadout{ .right = .{ weapon, .empty }, .left = @splat(.empty) } }, area);
        defer g.deinit();
        const pose = @import("figure_pose.zig");
        const rest = pose.heroRig(&g, area);
        if (weapon == .buckler) {
            g.motion.guard = 1;
            g.motion.react(.block);
        } else g.current = .{ .action = .cast, .duration = 1, .weapon = weapon };
        var lowest: f32 = 0;
        for (0..101) |i| {
            const t = calc.number(i) / 100;
            g.current.timer = 1 - t;
            g.motion.reaction_age = t * motion.reaction_time;
            const rig = pose.heroRig(&g, area);
            for (rig.legs, rest.legs) |leg, standing| {
                const at = rig.point(leg.ankle);
                const start = rest.point(standing.ankle);
                lowest = @max(lowest, rest.point(standing.hip).y - rig.point(leg.hip).y);
                errdefer std.debug.print("{s} sample {} ankle {any}, rest {any}\n", .{ @tagName(weapon), i, at, start });
                try std.testing.expect(calc.distXZ(at, start) < 0.006);
                try std.testing.expect(@abs(at.y - g.pos.y - sole_drop) < 0.006);
            }
        }
        try std.testing.expect(lowest > 0.085);
    }
}

test "Firebolt leaves the actual glove and crown pose in either hand" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    for ([_]hero_action.Weapon{ .wand, .wand, .staff }, [_]bool{ false, true, false }) |weapon, left| {
        const gear = if (left) progression.Loadout{ .left = .{ .wand, .empty } } else progression.Loadout{ .right = .{ weapon, .empty } };
        var g = sim.Game.with(.{ .pos = calc.zero, .face = v(0.6, 0, 0.8), .loadout = gear, .memorized = .firebolt }, area);
        defer g.deinit();
        g.current = .{ .weapon = weapon, .action = .cast, .duration = 1, .timer = 1 - hero_action.cast_release, .left = left };
        const rig = @import("figure_pose.zig").heroRig(&g, area);
        @import("game_projectiles.zig").fireBolt(&g, area);
        var bolt = g.firebolts.constSlice()[0];
        try std.testing.expect(bolt.center().distance(rig.spellFocus()) < 0.0001);
        try std.testing.expect(bolt.center().distance(g.current.cast_origin.?) < 0.0001);
        try std.testing.expectEqual(weapon == .staff, bolt.staff);
        for (0..4) |_| _ = bolt.advance(&.{}, area);
        try std.testing.expect(bolt.opacity() > 0.8);
    }
}

test "wand and staff channel above the hat before following through" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]hero_action.Weapon{ .wand, .wand, .staff }, [_]bool{ false, true, false }) |weapon, left| {
        const loadout = if (left) progression.Loadout{ .left = .{ .wand, .empty } } else progression.Loadout{ .right = .{ weapon, .empty } };
        var g = sim.Game.with(.{ .loadout = loadout, .face = v(0, 0, 1) }, area);
        defer g.deinit();
        g.current = .{ .weapon = weapon, .action = .cast, .duration = 1, .left = left };
        var raised: V = undefined;
        for (0..101) |i| {
            g.current.timer = 1 - calc.number(i) / 100;
            const rig = @import("figure_pose.zig").heroRig(&g, area);
            const focus = rig.spellFocus();
            errdefer std.debug.print("cast {s} left={} sample={}\n", .{ @tagName(weapon), left, i });
            if (weapon == .staff) {
                try std.testing.expect(rig.frame.vector(rig.axis).y > 0.9999);
                if (i >= 21 and i <= 80) {
                    const span = rig.grip.subtract(rig.hand);
                    try std.testing.expect(span.crossProduct(rig.axis).length() < 0.002);
                    try std.testing.expect(span.y >= 0.18 and span.y <= 0.44);
                    try std.testing.expect(rig.freeHand(-1) < 0.001);
                }
                if (i == 0 or i == 100) try std.testing.expect(rig.freeHand(-1) > 0.999 and rig.grip.x > 0.47);
            }
            if (i == 36) {
                raised = focus;
                try std.testing.expect(focus.y > rig.crown().y + 0.11);
                try std.testing.expect(if (left) rig.off_axis.y > 0.88 else rig.axis.y > 0.88);
            }
            if (i >= 36 and i <= 42) try std.testing.expect(focus.distance(raised) < 0.005);
            if (i == 58 and weapon == .staff) {
                try std.testing.expect(focus.y >= raised.y and focus.y > rig.crown().y + 0.32);
                try std.testing.expect(focus.z > 0.35);
            } else if (i == 58) {
                try std.testing.expect(focus.z > raised.z + 0.35 and focus.y < raised.y - 0.38);
                try std.testing.expect(@abs(focus.y - g.pos.y - 0.95) < 0.18);
                try std.testing.expect(if (left) rig.off_axis.z > 0.92 else rig.axis.z > 0.92);
            }
        }
    }
}

test "heavy weapons stay within the reach of both arms through a swing" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]hero_action.Weapon{ .mace, .spear, .poleaxe }) |weapon| {
        var g = sim.Game.with(.{
            .loadout = progression.Loadout{ .right = .{ weapon, .empty }, .left = @splat(.empty) },
            .current = sim.CurrentAction{ .weapon = weapon },
        }, area);
        defer g.deinit();
        for ([_]hero_action.Action{ .idle, .swing, .heavy }) |action| {
            g.current.action = action;
            g.current.duration = 1;
            for (0..101) |i| {
                g.current.timer = @as(f32, @floatFromInt(i)) / 100;
                const rig = @import("figure_pose.zig").heroRig(&g, area);
                const angles = [_]V{ rig.mainHandAxis(), rig.offHandAxis() };
                const grips = [_]V{ rig.grip, rig.hand };
                errdefer std.debug.print("{s} {s} sample={}\n", .{ @tagName(weapon), @tagName(action), i });
                if (weapon.twoHanded()) try std.testing.expect(rig.hand.subtract(rig.grip).crossProduct(rig.axis).length() < 0.002);
                if (action != .idle) {
                    const t = g.actionProgress();
                    const tip = rig.point(rig.bladePoint(1));
                    try std.testing.expect(tip.y >= g.pos.y);
                    const active = melee.swing(action == .heavy);
                    if (t >= active.start and t <= active.end) {
                        const edge = melee.CuttingEdge.forAttack(g.pos, g.face, weapon, t, .{ .strong = action == .heavy, .left = false }, g.motion.breathLift()).?;
                        try std.testing.expect(edge.to.distance(tip) < 0.001);
                    }
                }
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
    for ([_]bool{ false, true }) |running| {
        var g = sim.Game.with(.{ .face = v(1, 0, 0) }, area);
        defer g.deinit();
        for (0..180) |_| {
            g.update(.{ .move = v(1, 0, 0), .run = running }, area);
            const r = @import("figure_pose.zig").heroRig(&g, area);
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
    defer g.deinit();
    for (0..201) |i| {
        g.current.timer = 1 - @as(f32, @floatFromInt(i)) / 200;
        const r = @import("figure_pose.zig").heroRig(&g, area);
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
    defer g.deinit();
    g.clearFoes();
    for (0..68) |_| g.update(.{ .guard = true, .move = v(1, 0, 0), .aim = v(0, 0, 1) }, area);
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    while (g.current.action == .roll) {
        const r = @import("figure_pose.zig").heroRig(&g, area);
        var probe = FloorProbe{ .rig = &r };
        hat(&probe, plum);
        try std.testing.expect(probe.min_y >= arena.floor_y);
        g.update(.{ .move = v(1, 0, 0), .aim = v(0, 0, 1) }, area);
    }
}
