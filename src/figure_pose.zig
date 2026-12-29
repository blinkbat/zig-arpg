const std = @import("std");
const bloat = @import("bloat.zig");
const sporeling = @import("sporeling.zig");
const mimic = @import("mimic.zig");
const scavenger = @import("quayside_scavenger.zig");
const imp = @import("fire_imp.zig");
const warrior = @import("skeleton_warrior.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const wardrobe = @import("wardrobe.zig");
const hero_model = @import("hero.zig");
const paper = @import("paper.zig");
const pib = @import("pib.zig");
const slime = @import("slime.zig");
const golem = @import("golem.zig");
const corruptor = @import("corruptor.zig");
const shambler = @import("fungal_shambler.zig");
const devourer = @import("fungal_devourer.zig");
const morel = @import("split_morel.zig");
const fungal = @import("fungal_warden.zig");
const brawler = @import("fungal_brawler.zig");
const spitter = @import("spine_spitter.zig");
const centipede = @import("twinned_centipede.zig");
const mother_lantern = @import("mother_lantern.zig");
const larva = @import("larva.zig");
const toad = @import("great_twinned_toad.zig");
const melee = @import("melee.zig");
const LampFace = @import("scene_view.zig").LampFace;
const canvas = @import("canvas.zig");
const foe_model = @import("foe.zig");
const foe_kind = @import("foe_kind.zig");
const sim_time = @import("sim_time.zig");

const Stroke = melee.Stroke;
const V = rl.Vector3;
const v = V.init;
const height = canvas.height;

const Body = struct {
    pos: V,
    face: V,
    tilt: f32 = 0,
    bob: f32 = 0,

    pub fn pt(b: Body, local: V) V {
        return melee.bodyPoint(b.pos, b.face, b.tilt, b.bob, local);
    }
};

fn rollLanding(t: f32) f32 {
    return calc.ease(t, game.roll_turn_start, game.roll_exit_end);
}

pub fn heroBody(g: *const game.Game, t: f32, stroke: Stroke) Body {
    var b: Body = .{ .pos = g.pos, .face = g.face };
    if (g.state == .dead) {
        b.tilt = 0.384 * g.slump() + 0.349 * calc.ease(g.fallProgress(), 0.5, 0.85);
        b.bob = -0.51 * g.slump();
    } else if (g.current.action == .roll) {
        const landing = rollLanding(t);
        const shoulder_contact = calc.window(t, 0.10, 0.20, 0.24, 0.34);
        b.tilt = hero_model.rollPitch(t) + landing * g.motion.runLean();
        b.bob = 0.28 * calc.arch(t) * (1 - landing) + 0.034 * shoulder_contact + landing * g.motion.bob();
    } else if (g.current.action == .stagger) {
        const grip = g.squeezed();
        const recoil = g.staggerArc();
        b.tilt = -0.21 * recoil - 0.13 * grip.hold + 0.24 * grip.pressure + grip.pitch;
        b.bob = -0.09 * recoil + grip.lift;
    } else if (g.current.action == .idle) {
        b.tilt = g.motion.runLean() + 0.10 * g.motion.guard - 0.19 * g.startled;
        b.bob = g.motion.bob() - 0.055 * g.startled;
    } else if (g.current.action == .drink) {
        b.bob = hero_model.Draught.at(t).bob();
    } else if (g.current.action.shot() == null) {
        b.tilt = stroke.tilt;
        b.bob = -stroke.dip;
    }
    b.tilt += 0.52 * g.pullWeight();
    const seat = g.seated();
    if (seat > 0) {
        b.tilt *= 1 - seat;
        b.bob = std.math.lerp(b.bob, -hero_model.Rig.Seat.drop, seat);
    }
    return b;
}

pub fn seen(b: paper.Bounds, face: LampFace) bool {
    return face.sees(b.center, b.radius);
}

pub const Pose = struct {
    body: Body,
    stroke: Stroke,
    weapon_reach: f32,

    pub fn bounds(p: Pose) paper.Bounds {
        // Center beside the pitch pivot; the radius covers the hand, hilt and blade under any pitch or roll.
        const b = p.body;
        return .{ .center = height(b.pos, b.pos.y + b.bob + 0.80), .radius = 1.02 + p.weapon_reach };
    }

    pub fn inView(p: Pose, face: LampFace) bool {
        return seen(p.bounds(), face);
    }
};

pub inline fn prepareHero(g: *const game.Game, area: *arena.Arena) struct { pose: Pose, rig: hero_model.Rig } {
    const t = g.actionProgress();
    const stroke = heroStroke(g, t);
    const body = heroBody(g, t, stroke);
    const rig = hero_model.Rig.init(g, body.tilt, body.bob, stroke, area);
    const reach = @max(stroke.reach, melee.swipeReach(rig.weapon orelse .empty, stroke.reach));
    return .{ .pose = .{ .body = body, .stroke = stroke, .weapon_reach = reach }, .rig = rig };
}

pub fn heroRig(g: *const game.Game, area: *arena.Arena) hero_model.Rig {
    return prepareHero(g, area).rig;
}

pub fn heroStroke(g: *const game.Game, t: f32) Stroke {
    const swing = g.motion.armSwing();
    const run = g.motion.run();
    var carry = melee.carry;
    carry.hand = rl.math.vector3Add(carry.grip(), v(0, 0.055 * run, (0.048 + 0.085 * run) * swing));
    carry.pitch += (0.085 + 0.16 * run) * swing + (0.36 + 0.45 * run) * g.motion.moving;
    if (g.state == .dead) return melee.blend(carry, melee.heroPose(v(0.45, 0.82, 0.16), 1.65, -0.08, 0.28), g.slump());
    if (g.current.action == .stagger) {
        const grip = g.squeezed();
        if (grip.hold > 0) {
            const straining = melee.heroPose(v(0.49, 1.24 + 0.11 * grip.struggle, 0.28), 1.27, 0.49, 0.25);
            return melee.blend(carry, melee.blend(straining, melee.heroPose(v(0.27, 0.86, 0.12), 0, -1.42, 0), grip.tuck), grip.hold);
        }
        return melee.blend(carry, melee.heroPose(v(0.57, 0.91, 0.24), 1.07, 0.32, 0.19), g.staggerArc());
    }
    if (g.current.action == .roll) {
        const sweep = calc.ease(t, 0, 0.11) * (1 - rollLanding(t));
        return melee.blend(carry, melee.heroPose(v(0.46, 0.96, 0.16), 1.92, -0.13, 0.30), sweep);
    }
    const ready = melee.blend(carry, melee.heroPose(v(0.41, 0.75, -0.10), 1.76, -0.34, 0.18), g.motion.guard);
    if (g.seated() > 0) return melee.blend(ready, hero_model.Rig.Seat.stroke, g.seated());
    const attack = switch (g.current.action) {
        .heavy, .swing => melee.attackStroke(g.current.weapon, t, g.current.action == .heavy, g.current.cut),
        .cast => return melee.blend(ready, melee.heroPose(v(0.34, 1.10, 0.42), 0.13, 0.26, 0), calc.arch(t)),
        .idle, .quick_shot, .charged_shot, .hook, .parry, .roll, .drink, .stagger => return ready,
    };
    var posed = attack;
    const entry = 1 - calc.ease(t, 0, 0.12);
    posed.hand = paper.along(attack.grip(), rl.math.vector3Subtract(ready.grip(), melee.carry.grip()), entry);
    posed.pitch += (ready.pitch - melee.carry.pitch) * entry;
    posed.yaw += (ready.yaw - melee.carry.yaw) * entry;
    posed.roll += (ready.roll - melee.carry.roll) * entry;
    const swing_weight = calc.arch(t);
    switch (g.current.weapon) {
        .mace => {
            posed.hand = posed.grip().add(v(-0.08 * swing_weight, 0.14 * swing_weight, 0));
            posed.pitch += 0.32 * swing_weight;
        },
        .poleaxe => {
            posed.hand = posed.grip().add(v(-0.11 * swing_weight, 0.04 * swing_weight, 0));
            posed.yaw *= 1 + 0.22 * swing_weight;
            posed.pitch -= 0.16 * swing_weight;
        },
        .sword, .bow, .wand, .staff, .buckler, .spear, .hookshot, .empty => {},
    }
    return posed;
}

pub fn slimePose(foe: foe_model.Foe, time: f32) slime.Pose {
    var pose = slime.Pose{
        .pos = foe.pos,
        .face = foe.face,
        .size = foe.tune().size,
        .clock = time,
        .fitting = foe.fitting,
        .regal = foe.kind == .regal_slime,
        .crown_glow = foe.heal_glow,
        .heal_motes = foe.heal_motes / slime.heal_mote_time,
        .heal_phase = foe.home.x * 1.63 + foe.home.z * 2.29,
        .coil = foe.warp.coil,
        .drain = foe.warp.depth,
    };
    const t = foe.attackProgress();
    switch (foe.state) {
        .idle, .chase, .returning => {
            const pacing = if (pose.regal or foe.state == .idle) foe.pace else 1;
            pose.hop = foe.hop() * pacing;
            pose.stretch = 1 + 0.2 * @sin(foe.stride) * pacing;
            pose.lean = 0.14 * pose.hop;
        },
        .windup => {
            const swell = calc.ease(t, 0, 0.8);
            const throw = calc.ease(t, 0.85, 1);
            pose.stretch = 1 + 0.3 * swell - 0.62 * throw;
            pose.lean = -0.2 * swell + 0.55 * throw;
            pose.reach = 1 - 0.1 * swell + 0.75 * throw;
        },
        .recover => {
            const k = 1 - foe.recoverProgress();
            const settle = k * k;
            pose.stretch = 1 - 0.32 * settle;
            pose.lean = 0.35 * settle;
            pose.reach = 1 + 0.65 * settle;
            pose.jiggle = 0.4 * k;
        },
        .stagger => {
            pose.stretch = 0.88;
            pose.jiggle = 1;
        },
        .stunned => {
            const sway = foe.stunSway();
            pose.stretch = 0.74 + 0.06 * sway * sway;
            pose.lean = 0.24 * sway;
            pose.reach = 1.2;
            pose.jiggle = 0.35;
        },
        .crouch, .dash, .fallen => {},
    }
    if (pose.regal and (foe.state == .idle or foe.state == .chase)) {
        const release = if (pose.heal_motes > 0) 1 - pose.heal_motes else 0;
        const spread = calc.ease(release, 0, 0.16);
        const recoil = calc.arch(calc.ramp(release, 0.08, 0.43));
        pose.stretch *= 1 - 0.28 * pose.crown_glow * (1 - spread) + 0.15 * recoil;
        pose.jiggle = @max(pose.jiggle, 0.46 * recoil);
    }
    const wound = pose.coil * (1 - pose.drain);
    pose.stretch *= 1 + 0.42 * wound;
    pose.jiggle = @max(pose.jiggle, 0.45 * wound);
    pose.crown_glow = @max(pose.crown_glow, 0.8 * pose.coil);
    const idle = foe.idleBlend();
    if (idle > 0) {
        const clock = foe.lifeClock(time);
        const phase = @mod(clock, 5.4);
        const blubber = calc.window(phase, 3.2, 3.38, 3.57, 4.05);
        pose.stretch *= std.math.lerp(1.0, slime.rest_stretch + 0.065 * blubber * @sin(phase * 19), idle);
        pose.jiggle = @max(pose.jiggle, idle * blubber * 0.62);
        if (pose.regal) pose.crown_glow = @max(pose.crown_glow, idle * (0.39 + 0.08 * @sin(clock * 1.6)));
    }
    pose.jiggle = @max(pose.jiggle, foe.flashLevel());
    pose.shut = foe.wince();
    if (foe.slain) |seconds| {
        pose.crown_glow *= 1 - calc.ease(seconds, 0, slime.shudder_time);
        pose.slay(seconds, foe.fate);
    }
    if (pose.jiggle == 0) pose.clock = 0;
    return pose;
}

test "a slain slime shudders before it sinks during the fade" {
    var foe = foe_model.Foe.spawn(.slime, v(0, 0, 0));
    foe.hp = 0;
    foe.slain = slime.shudder_time * 0.5;
    const active = slimePose(foe, 0);
    try std.testing.expect(active.jiggle > 0 and active.clock > 0);
    try std.testing.expectEqual(@as(f32, 1), foe.corpseShown());
    foe.slain = slime.shudder_time;
    const settled = slimePose(foe, 0);
    try std.testing.expectEqual(active.height_scale, settled.height_scale);
    foe.slain = slime.shudder_time + slime.sink_time / 2;
    const sinking = slimePose(foe, 1);
    try std.testing.expect(sinking.height_scale < settled.height_scale);
    try std.testing.expectEqual(@as(f32, 0), sinking.jiggle);
    try std.testing.expect(foe.corpseShown() > 0 and foe.corpseShown() < 1);
    foe.slain = slime.shudder_time + slime.sink_time;
    try std.testing.expect(slimePose(foe, 2).height_scale < sinking.height_scale);
    try std.testing.expectEqual(@as(f32, 0), foe.corpseShown());
}

test "a regal slime scrunches through its cast and springs back after the pulse" {
    var foe = foe_model.Foe.spawn(.regal_slime, v(0, 0, 0));
    const rest = slimePose(foe, 0);
    foe.heal_glow = 0.5;
    const charge = slimePose(foe, 0);
    foe.heal_glow = 1;
    foe.heal_motes = slime.heal_mote_time;
    const pulse = slimePose(foe, 0);
    foe.heal_motes *= 0.75;
    const spring = slimePose(foe, 0);
    try std.testing.expect(rest.stretch > charge.stretch and charge.stretch > pulse.stretch);
    try std.testing.expect(spring.stretch > rest.stretch and spring.jiggle > 0);
    try std.testing.expect(pulse.crownGlowCenter().y < charge.crownGlowCenter().y);
}

test "both slime families flatten at every size and the regal crystal glows through the idle ripple" {
    for ([_]foe_kind.Kind{ .slime, .slime_half, .slime_quarter, .regal_slime }) |kind| {
        var foe = foe_model.Foe.spawn(kind, v(0, 0, 0));
        const settled = slimePose(foe, 0.4);
        const ripple = slimePose(foe, 3.6);
        foe.state = .chase;
        const awake = slimePose(foe, 0.4);
        try std.testing.expect(settled.stretch < awake.stretch and settled.hop == 0);
        try std.testing.expect(ripple.jiggle > 0.4 and settled.jiggle == 0);
        try std.testing.expectEqual(kind == .regal_slime, settled.crown_glow > 0);
        try std.testing.expect(ripple.crown_glow < 0.5 and awake.crown_glow == 0);
    }
}

const pib_cock_start: f32 = 0.55;
pub const pib_slam_start: f32 = 0.84;
const pib_lunge = .{ .lunge = @as(f32, 1), .tilt = @as(f32, 0.38), .drop = @as(f32, 0.05) };
const pib_lunge_settle: f32 = 0.4;
const pib_shiver_roll: f32 = 0.02;
const pib_shiver_pitch: f32 = 0.01;
const pib_shiver_rate: f32 = 30;

fn pibLunge(pose: *pib.Pose, weight: f32) void {
    pose.lunge = pib_lunge.lunge * weight;
    pose.tilt = pib_lunge.tilt * weight;
    pose.drop = pib_lunge.drop * weight;
}

fn pibShiver(pose: *pib.Pose, timer: f32, weight: f32) void {
    pose.shiver = weight * pib_shiver_roll * @sin(timer * pib_shiver_rate);
    pose.tilt += weight * pib_shiver_pitch * @cos(timer * pib_shiver_rate * 1.3);
}

pub fn pibPose(foe: foe_model.Foe, time: f32, area: *arena.Arena) pib.Pose {
    var pose = pib.Pose{ .pos = foe.pos, .face = foe.face, .stride = foe.stride, .climb = arena.Climb.pose(foe.climb, area), .fitting = foe.fitting };
    const t = foe.attackProgress();
    switch (foe.state) {
        .windup => {
            const heave = calc.ease(t, 0, pib_cock_start);
            const cock = calc.ease(t, pib_cock_start, pib_slam_start);
            const slam = calc.plunge(t, pib_slam_start);
            pose.raise = (heave + 0.12 * cock) * (1 - slam);
            pose.chop = slam;
            pose.tilt = -0.2 * heave - 0.06 * cock + 0.32 * slam;
            pose.drop = 0.03 * heave * (1 - slam) + 0.08 * slam;
        },
        .recover => if (foe.dash_recovery) {
            pibLunge(&pose, calc.ease(foe.timer, 0, pib_lunge_settle));
        } else {
            const lift = calc.ease(foe.recoverProgress(), 0.35, 1);
            pose.chop = 1 - lift;
            pose.tilt = 0.06 * (1 - lift);
            pose.drop = 0.08 * (1 - lift);
        },
        .crouch => {
            const set = calc.ease(t, 0, 0.6);
            pose.lunge = set;
            pose.tilt = 0.3 * set;
            pose.drop = 0.08 * set;
            pibShiver(&pose, foe.timer, set);
        },
        .dash => {
            pibLunge(&pose, 1);
            pibShiver(&pose, foe.timer, 1);
        },
        .fallen => {
            pose.lunge = pib_lunge.lunge * calc.ease(foe.timer, 0, pib_lunge_settle);
            pose.fall = foe.fallProgress();
        },
        .stagger => {
            pose.tilt = -0.32;
            pose.raise = 0.35;
        },
        .stunned => {
            const sway = foe.stunSway();
            pose.tilt = 0.26 + 0.05 * sway * sway;
            pose.shiver = 0.16 * sway;
            pose.drop = 0.07;
        },
        .idle, .chase, .returning => {},
    }
    const resting = foe.idleBlend() * (1 - pose.climb.weight);
    pose.pace = 1 - resting;
    if (resting > 0) {
        const clock = foe.lifeClock(time);
        pose.sleep = @min(resting, foe.sleep_weight);
        const idle = resting - pose.sleep;
        const breath = @sin(clock * 1.9);
        pose.drop += pose.sleep * (0.108 - 0.016 * breath);
        pose.tilt += pose.sleep * (0.31 - 0.042 * breath);
        pose.shiver += pose.sleep * 0.13;
        const phase = @mod(clock, 8.6);
        pose.knife_check = idle * calc.window(phase, 5.25, 5.95, 6.85, 7.50);
        pose.knife_turn = 0.29 * pose.knife_check * @sin((phase - 5.9) * 6);
        pose.shiver += idle * (0.084 * @sin(clock * 1.45) + 0.027 * @sin(clock * 2.43));
        pose.drop += idle * (0.014 + 0.016 * @cos(clock * 2.9));
        pose.head_turn = idle * 0.54 * @sin(clock * 0.92) * (1 - pose.knife_check);
        pose.tilt += 0.12 * pose.knife_check;
    }
    if (foe.slain) |seconds| pose.slay(seconds, foe.fate);
    return pose;
}

test "a pib eases out of a finished lunge from the pose it landed in" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = foe_model.Foe.spawn(.pib, v(0, 0, 0));
    for ([_]f32{ foe.tune().dash.?.skid_time, foe.attack().recover }) |length| {
        foe.state = .dash;
        var previous = pibPose(foe, 0, area);
        foe.state = .recover;
        foe.dash_recovery = true;
        foe.timer = length;
        while (foe.timer > 0) : (foe.timer -= sim_time.tick) {
            const pose = pibPose(foe, 0, area);
            try std.testing.expectEqual(@as(f32, 0), pose.chop);
            try std.testing.expect(pose.lunge <= previous.lunge and previous.lunge - pose.lunge < 0.1);
            try std.testing.expect(@abs(previous.tilt - pose.tilt) < 0.05);
            previous = pose;
        }
        try std.testing.expect(previous.lunge < 0.05);
    }
}

test "a tripped pib has lowered its knife by the time it stands" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = foe_model.Foe.spawn(.pib, v(0, 0, 0));
    foe.state = .fallen;
    foe.timer = foe.tune().dash.?.finish.charge.fallen_time;
    var previous = pibPose(foe, 0, area);
    try std.testing.expectEqual(pib_lunge.lunge, previous.lunge);
    while (foe.timer > 0) : (foe.timer -= sim_time.tick) {
        const pose = pibPose(foe, 0, area);
        try std.testing.expect(pose.lunge <= previous.lunge and previous.lunge - pose.lunge < 0.1);
        previous = pose;
    }
    foe.state = .chase;
    try std.testing.expect(previous.lunge - pibPose(foe, 0, area).lunge < 0.05);
}

test "a sleeping pib lowers its knife, breathes and stays grounded" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = foe_model.Foe.spawn(.pib, v(0, 0, 0));
    const awake = pibPose(foe, 0, area);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    foe.sleep_weight = 1;
    for (0..32) |i| {
        const pose = pibPose(foe, @as(f32, @floatFromInt(i)) / 4, area);
        try std.testing.expect(pose.knife_check == 0 and pose.head_turn == 0);
        try std.testing.expect(pose.bladePoints(.{ 0, 1 })[1].y < awake.bladePoints(.{ 0, 1 })[1].y - 0.25);
        pib.dress(pose, .{}, &mesh);
        var lowest = std.math.inf(f32);
        var highest: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(pose.bounds().contains(vertex.p));
            lowest = @min(lowest, vertex.p.y);
            highest = @max(highest, vertex.p.y);
        }
        try std.testing.expect(lowest >= 0 and lowest < 0.01 and highest < foe.marks().bar);
    }
    try std.testing.expect(pibPose(foe, 0.8, area).drop + 0.02 < pibPose(foe, 2.4, area).drop);
}

test "a pib shivers through its lunge and keeps its feet planted while handling the knife" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = foe_model.Foe.spawn(.pib, v(0, 0, 0));
    foe.state = .dash;
    var low: f32 = 0;
    var high: f32 = 0;
    for (0..40) |i| {
        foe.timer = @as(f32, @floatFromInt(i)) * sim_time.tick;
        const pose = pibPose(foe, 0, area);
        low = @min(low, pose.shiver);
        high = @max(high, pose.shiver);
        try std.testing.expect(@abs(pose.tilt - pib_lunge.tilt) <= pib_shiver_pitch + 1e-6);
    }
    try std.testing.expect(high - low > 1.5 * pib_shiver_roll);
    foe.state = .idle;
    foe.stride = 1.5;
    const rest = pibPose(foe, 0, area);
    try std.testing.expectEqual(@as(f32, 0), rest.pace);
    const glance = pibPose(foe, 1.5, area);
    const check = pibPose(foe, 6.3, area);
    try std.testing.expect(@abs(glance.head_turn) > 0.35 and @abs(glance.shiver) > 0.025);
    try std.testing.expectEqual(rest.stride, check.stride);
    try std.testing.expect(check.knife_check > 0.9);
    try std.testing.expect(check.bladePoints(.{ 0, 1 })[1].y > rest.bladePoints(.{ 0, 1 })[1].y + 0.2);
}

pub fn bloatPose(foe: foe_model.Foe, time: f32) bloat.Pose {
    const idle = foe.idleBlend();
    const clock = foe.idleClock(time);
    const sway = idle * @sin(clock * 0.82);
    const drift = calc.leftXZ(foe.face).scale(0.17 * sway).add(foe.face.scale(0.10 * idle * @sin(clock * 1.08)));
    return .{
        .pos = foe.pos.add(drift),
        .face = calc.Rotation.of(0.42 * sway).yaw(foe.face),
        .phase = 2.6 * time + 0.4 * foe.stride,
        .swell = foe.attackProgress(),
        .shut = idle,
        .fitting = foe.fitting,
    };
}

pub const FoePose = union(foe_kind.Family) {
    pib: pib.Pose,
    slime: slime.Pose,
    bloat: bloat.Pose,
    golem: golem.Pose,
    spine_spitter: spitter.Pose,
    twinned_centipede: centipede.Pose,
    mother_lantern: mother_lantern.Pose,
    larva: larva.Pose,
    great_twinned_toad: toad.Pose,
    sporeling: sporeling.Pose,
    skeleton_warrior: warrior.Pose,
    fire_imp: imp.Pose,
    mimic: mimic.Pose,
    quayside_scavenger: scavenger.Pose,
    corruptor: corruptor.Pose,
    split_morel: morel.Pose,
    fungal_warden: fungal.Pose,
    fungal_oaf: brawler.Pose,
    fungal_ravager: brawler.Pose,
    fungal_shambler: shambler.Pose,
    fungal_devourer: devourer.Pose,

    pub fn wear(foe: *FoePose, looks: *const wardrobe.Looks, cuts: *const wardrobe.Cuts) void {
        switch (foe.*) {
            .mother_lantern => |*pose| pose.look = .of(looks, cuts, pose.fitting),
            .fungal_warden => |*pose| pose.wear(cuts, looks),
            .fungal_oaf, .fungal_ravager => |*pose| pose.wear(looks),
            .corruptor => |*pose| pose.bulbs = cuts.dyed(pose.fitting, .corruptor_bulbs, looks),
            .fungal_shambler => |*pose| pose.glow = cuts.dyed(pose.fitting, .shambler_spores, looks),
            .split_morel => |*pose| pose.wear(cuts, looks),
            .larva => |*pose| pose.eyes = cuts.dyed(pose.fitting, .larva_eyes, looks),
            else => {},
        }
    }

    pub fn bounds(p: FoePose) paper.Bounds {
        return switch (p) {
            inline else => |q| q.bounds(),
        };
    }

    pub fn meshLook(p: FoePose, look: paper.FoeLook) paper.FoeLook {
        return switch (p) {
            .bloat => .{},
            .fire_imp, .skeleton_warrior, .sporeling, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .spine_spitter, .mother_lantern, .larva, .great_twinned_toad => .{ .flash = look.flash },
            .pib, .golem, .slime, .twinned_centipede => look,
        };
    }

    // Touches only the two meshes, so separate slots can be dressed on separate threads.
    pub fn dress(p: FoePose, look: paper.FoeLook, body: *paper.Mesh, membrane: *paper.Mesh) void {
        _ = membrane.start();
        switch (p) {
            .bloat => |pose| bloat.dress(pose, body, membrane),
            .sporeling => |pose| sporeling.dress(pose, look.flash, body),
            .corruptor => |pose| corruptor.dress(pose, look.flash, body),
            .fungal_shambler => |pose| shambler.dress(pose, look.flash, body),
            .fungal_devourer => |pose| devourer.dress(pose, look.flash, body),
            .split_morel => |pose| morel.dress(pose, look.flash, body),
            .fungal_warden => |pose| fungal.dress(pose, look.flash, body),
            .fungal_oaf, .fungal_ravager => |pose| brawler.dress(pose, look.flash, body),
            .mimic => |pose| mimic.dress(pose, look.flash, body),
            .quayside_scavenger => |pose| scavenger.dress(pose, look.flash, body),
            .fire_imp => |pose| imp.dress(pose, look.flash, body),
            .skeleton_warrior => |pose| warrior.dress(pose, look.flash, body),
            .pib => |pose| pib.dress(pose, look, body),
            .golem => |pose| golem.dress(pose, look, body),
            .spine_spitter => |pose| spitter.dress(pose, look.flash, body),
            .twinned_centipede => |pose| centipede.dress(pose, look, body),
            .mother_lantern => |pose| mother_lantern.dress(pose, look.flash, body),
            .larva => |pose| larva.dress(pose, look.flash, body),
            .great_twinned_toad => |pose| toad.dress(pose, look.flash, body),
            .slime => |pose| slime.dress(pose, look, body, membrane),
        }
    }

    pub fn upload(body: *paper.Mesh, membrane: *paper.Mesh) !void {
        try body.upload();
        try membrane.upload();
    }

    pub fn build(p: FoePose, look: paper.FoeLook, body: *paper.Mesh, membrane: *paper.Mesh) !void {
        p.dress(look, body, membrane);
        try upload(body, membrane);
    }
};

test "a solid foe clears the membrane from a previous occupant of its mesh slot" {
    var body = paper.Mesh{};
    defer body.deinit();
    var membrane = paper.Mesh{};
    defer membrane.deinit();
    const from = FoePose{ .slime = .{ .pos = v(0, 0, 0), .face = v(0, 0, 1) } };
    from.dress(.{}, &body, &membrane);
    try std.testing.expect(membrane.vertices.items.len > 0);
    membrane.uploaded = membrane.vertices.items.len;
    const replacement = FoePose{ .pib = .{ .pos = v(0, 0, 0), .face = v(0, 0, 1) } };
    replacement.dress(.{}, &body, &membrane);
    try std.testing.expectEqual(@as(usize, 0), membrane.vertices.items.len);
    try membrane.upload();
    try std.testing.expectEqual(@as(usize, 0), membrane.uploaded);
}
