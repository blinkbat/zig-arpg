const arena = @import("arena.zig");
const calc = @import("calc.zig");
const std = @import("std");
const rl = @import("raylib");
const paper = @import("paper.zig");
const melee = @import("melee.zig");
const motion = @import("hero_motion.zig");
const foes = @import("foe.zig");
const tick = @import("sim_time.zig").tick;
const torso_y = @import("combat.zig").torso_y;
const wardrobe = @import("wardrobe.zig");
const Part = wardrobe.Part;
const V = rl.Vector3;
const v = V.init;
const vm = rl.math;
const tau = std.math.tau;
const along = paper.along;
const Rotation = calc.Rotation;

const hip_x: f32 = 0.25;
const stance_x: f32 = 0.29;
const thigh: f32 = 0.45;
const shin: f32 = 0.43;
const leg_length = thigh + shin;
const ankle_y: f32 = 0.14;
const hip_y = ankle_y + 0.95 * leg_length;
const upper_arm: f32 = 0.44;
const forearm: f32 = 0.42;
const pillar_socket = v(-0.74, 1.8, 0);
const arm_socket = v(0.62, 1.5, 0.04);
const rest_hand = v(0.98, 0.86, 0.18);
const rest_swing: f32 = -0.3;
const rest_rise: f32 = -1.27;
const rest_length: f32 = 1.36;
pub const scale: f32 = 1.34;
pub const wave_rate: f32 = 3.4;
const knuckle: f32 = 0.40;
pub const fist_radius = knuckle * scale;
pub const drip_drop = fist_radius * 0.65;
pub const slam_stain = fist_radius * 1.6;
pub const height = 2.4 * scale;
pub const marks = paper.Marks{ .bar = 2.75 * scale, .lock = 1.55 * scale };

const mud = Part.mud.pigment();
const mud_dark = 0x5d4a39;
const mud_light = 0x8c7560;
const drip = Part.drips.pigment();
const sclera = 0xf1ebdd;
const pupil = 0x1b1512;
const ink = 0x2a201a;
const maw = 0x24130f;
const tooth = 0xe6dcc4;
const mouth_rest: f32 = 0.05;
const mouth_bared: f32 = 0.08;
const mouth_agape: f32 = 0.22;
const fang_share: f32 = 0.6;
const tell_glow = paper.tell_glow;
const crumble_time: f32 = 0.9;
const heap_time: f32 = 1.0;
pub const crumble_hold = crumble_time + heap_time;
const shard_fall: f32 = 0.6;
const slump: f32 = 0.45;
const heap_core: f32 = 0.4;
const melt_flatten: f32 = 0.8;
const melt_spread: f32 = 0.25;
const start_jitter: f32 = 0.15;
const max_veer: f32 = 0.5;
const fly_jitter: f32 = 0.4;
const tip_jitter: f32 = 0.15;

fn planted(phase: f32) bool {
    return motion.stride(phase + 0.001, 0).hip < motion.stride(phase, 0).hip;
}

fn reachAhead(phase: f32) f32 {
    const a = motion.stride(phase, 0);
    return thigh * @sin(a.hip) + shin * @sin(a.hip - a.knee);
}

const stance: struct { start: f32, span: f32 } = blk: {
    @setEvalBranchQuota(400_000);
    const samples = 480;
    var first: ?f32 = null;
    var span: f32 = 0;
    for (0..samples) |k| {
        const phase = @as(f32, @floatFromInt(k)) / samples;
        if (!planted(phase)) {
            if (first != null) break;
            continue;
        }
        if (first == null) first = phase;
        span = phase - first.?;
    }
    break :blk .{ .start = first.?, .span = span };
};

// Stance backswing sets travel per cycle.
const cycle_length = (reachAhead(stance.start) - reachAhead(stance.start + stance.span)) / stance.span;

fn plantedAhead(phase: f32) f32 {
    const into = @mod(phase - stance.start, 1);
    return reachAhead(stance.start) - cycle_length * into;
}

const step_clearance: f32 = 0.14;

fn swingLift(phase: f32) f32 {
    const into = @mod(phase - stance.start, 1);
    if (into <= stance.span) return 0;
    return step_clearance * calc.arch(calc.ramp(into, stance.span, 1));
}

const weak_side: f32 = 1;
const hobble: f32 = 0.4;
const hobble_dip: f32 = 0.07;
const hobble_lean: f32 = 0.1;
const weak_stance_mid = stance.start + stance.span / 2 + (if (weak_side > 0) 0 else 0.5);

fn hobbled(cycle: f32) f32 {
    return cycle + hobble / tau * @sin(tau * (cycle - weak_stance_mid));
}

// Stride radians per second at `speed`.
pub fn cadence(speed: f32) f32 {
    return tau * speed / (cycle_length * scale);
}

pub const Pose = struct {
    pos: V,
    face: V = v(0, 0, 1),
    stride: f32 = 0,
    pace: f32 = 0,
    pivot: f32 = 0,
    twist: f32 = 0,
    roll: f32 = 0,
    hop: f32 = 0,
    tilt: f32 = 0,
    drop: f32 = 0,
    brace: f32 = 0,
    // Pillar arm yaw right, rise above level and length from shoulder.
    swing: f32 = rest_swing,
    rise: f32 = rest_rise,
    length: f32 = rest_length,
    // The short arm's hand, in torso space.
    hand: V = rest_hand,
    wave: f32 = 0,
    // At 1, bare teeth during a blow or drop the jaw and shut the eye on impact.
    grit: f32 = 0,
    wince: f32 = 0,
    look_yaw: f32 = 0,
    look_roll: f32 = 0,
    // 0 standing, 1 slumped into heaps of mud.
    crumble: f32 = 0,
    // 0 heaped, 1 sunk into flat puddles as the body fades.
    melt: f32 = 0,
    scatter: std.EnumArray(Shard, Break) = breaks,
    fitting: wardrobe.Fitting = .{},

    fn gape(p: Pose) f32 {
        return std.math.lerp(std.math.lerp(mouth_rest, mouth_bared, p.grit), mouth_agape, p.wince);
    }

    fn cycle(p: Pose) f32 {
        return p.stride / tau;
    }

    fn gait(p: Pose) f32 {
        return hobbled(p.cycle());
    }

    // Offset the torso to keep planted feet still as the gait quickens.
    fn surge(p: Pose) f32 {
        return p.pace * cycle_length * (p.gait() - p.cycle());
    }

    fn favor(p: Pose) f32 {
        return p.pace * @max(0, @cos(tau * (p.gait() - weak_stance_mid)));
    }

    fn bob(p: Pose) f32 {
        return -0.035 * @cos(2 * tau * p.gait()) * p.pace - hobble_dip * p.favor() - p.drop;
    }

    fn torso(p: Pose, a: V) V {
        return Map.init(&p).torso(a);
    }

    fn shoulder(p: Pose) V {
        return p.torso(pillar_socket);
    }

    fn armFrame(p: Pose) calc.Frame {
        return calc.frame(p.swing - p.pivot, p.rise);
    }

    fn reach(p: Pose) V {
        return vm.vector3Scale(p.armFrame().forward, p.length);
    }

    pub fn fist(p: Pose) V {
        return vm.vector3Add(p.shoulder(), p.reach());
    }

    pub fn worldFist(p: Pose) V {
        return p.world(p.fist());
    }

    fn aim(p: *Pose, target: V) void {
        const r = vm.vector3Subtract(target, p.shoulder());
        p.length = vm.vector3Length(r);
        const angles = calc.yawPitch(r);
        p.swing = p.pivot + angles.yaw;
        p.rise = angles.pitch;
    }

    fn world(p: Pose, a: V) V {
        return Map.init(&p).world(a);
    }

    fn fallApart(p: *Pose, seconds: f32, fate: u32, gone: f32) void {
        var prng = std.Random.DefaultPrng.init(fate);
        const r = prng.random();
        for (std.enums.values(Shard)) |s| {
            var b = breaks.get(s);
            b.start = std.math.clamp(b.start + calc.between(r, -start_jitter, start_jitter), 0, 1 - shard_fall);
            const veer = Rotation.of(calc.between(r, -max_veer, max_veer));
            b.fly = vm.vector3Scale(veer.yaw(b.fly), calc.between(r, 1 - fly_jitter, 1 + fly_jitter));
            if (b.topple) |*t| {
                t.toward = veer.yaw(t.toward);
                t.tip *= calc.between(r, 1 - tip_jitter, 1);
            }
            p.scatter.set(s, b);
        }
        p.crumble = calc.ramp(seconds, 0, crumble_time);
        p.wave += wave_rate * (crumble_time * (p.crumble - p.crumble * p.crumble / 2) - seconds);
        p.melt = calc.ease(seconds, crumble_time, gone);
        p.hop *= 1 - p.crumble;
        p.wince = 1;
    }

    fn shardBase(p: Pose, s: Shard) V {
        return switch (s) {
            .left_leg => v(-stance_x, 0, 0),
            .right_leg => v(stance_x, 0, 0),
            .torso => p.torso(v(0, hip_y, 0)),
            .head => p.torso(v(head_center.x, head_center.y - head_radii.y, head_center.z)),
            .short_arm => p.torso(arm_socket),
            .pillar => p.shoulder(),
        };
    }

    fn shardEnd(p: Pose, s: Shard) V {
        return switch (s) {
            .short_arm => p.torso(p.hand),
            .pillar => p.fist(),
            .left_leg, .right_leg, .torso, .head => p.shardBase(s),
        };
    }

    pub fn bounds(p: Pose) paper.Bounds {
        const core = v(0, std.math.lerp(1.25, heap_core, p.crumble), 0);
        const landed = if (Crumble.of(&p, .pillar)) |c| c.apply(p.fist()) else p.fist();
        return .{ .center = p.world(core), .radius = scale * @max(1.85, vm.vector3Distance(core, landed) + knuckle + 0.15) };
    }
};

const PoseField = std.meta.FieldEnum(Pose);

fn mix(a: Pose, b: Pose, u: f32) Pose {
    var out = a;
    inline for (comptime std.enums.values(PoseField)) |field| {
        const name = @tagName(field);
        switch (field) {
            .pivot, .twist, .tilt, .roll, .drop, .brace, .swing, .rise, .length => @field(out, name) = std.math.lerp(@field(a, name), @field(b, name), u),
            .hand => out.hand = vm.vector3Lerp(a.hand, b.hand, u),
            .pos, .face, .stride, .pace, .hop, .wave, .grit, .wince, .look_yaw, .look_roll, .crumble, .melt, .scatter, .fitting => {},
        }
    }
    return out;
}

const Blow = foes.GolemBlow;

const contact = fist_radius + arena.actor_radius;

fn fistReach(reach: f32) f32 {
    return reach - contact;
}

const sweep_radius = fistReach(foes.golem_blows.get(.sweep).reach);
// The fist turns short of the wedge's edge by the angle its contact spans there.
pub const sweep_edge = std.math.acos(@as(f32, foes.golem_blows.get(.sweep).zone.sweep)) - std.math.asin(contact / sweep_radius);
const sweep_trail: f32 = 0.1;

fn sweepTarget(p: Pose, angle: f32) V {
    const ahead = vm.vector3Scale(calc.frame(angle, 0).forward, sweep_radius / scale);
    const body = Rotation.of(-p.pivot).yaw(v(ahead.x, torso_y / scale, ahead.z));
    return v(body.x, body.y - p.hop, body.z - p.surge());
}

fn sweepAngle(reverse: bool, u: f32) f32 {
    const from = if (reverse) sweep_edge else -sweep_edge;
    return std.math.lerp(from, -from, u);
}

fn cocked(base: Pose, blow: Blow) Pose {
    var p = base;
    switch (blow) {
        .whack => {
            p.hand = v(0.95, 1.85, -0.36);
            p.twist = 0.42;
            p.roll = -0.24;
            p.tilt = -0.16;
            p.brace = 0.5;
        },
        .punch => {
            p.hand = v(0.86, 1.28, -0.22);
            p.twist = 0.24;
            p.tilt = 0.28;
            p.drop = 0.14;
            p.brace = 0.78;
            p.rise = -0.85;
        },
        .sweep => {
            p.twist = -0.5;
            p.roll = 0.32;
            p.tilt = -0.13;
            p.drop = 0.06;
            p.brace = 0.85;
            p.aim(sweepTarget(p, sweepAngle(false, 0)));
        },
        .slam => {
            p.hand = v(0.9, 1.34, 0.66);
            p.swing = 0.12;
            p.rise = 1.85;
            p.length = 2.05;
            p.twist = 0.16;
            p.roll = -0.27;
            p.tilt = -0.27;
            p.drop = 0.04;
            p.brace = 0.65;
        },
    }
    return p;
}

pub fn slamLanding() V {
    return v(0, knuckle, fistReach(foes.golem_blows.get(.slam).reach) / scale);
}

fn struck(base: Pose, blow: Blow) Pose {
    var p = base;
    switch (blow) {
        .whack => {
            p.hand = v(0.18, 1.05, 1.08);
            p.twist = -0.36;
            p.roll = 0.20;
            p.rise = -0.79;
            p.tilt = 0.31;
            p.drop = 0.05;
            p.brace = 0.5;
        },
        .punch => {
            p.hand = v(0.75, 1.12, 1.8);
            p.twist = -0.64;
            p.tilt = 0.43;
            p.drop = 0.12;
            p.brace = 0.88;
            p.rise = -0.79;
        },
        .sweep => {
            p.pivot = sweep_edge - sweep_trail;
            p.twist = 0.55;
            p.roll = -0.33;
            p.tilt = 0.22;
            p.drop = 0.06;
            p.brace = 0.85;
            p.aim(sweepTarget(p, sweepAngle(false, 1)));
        },
        .slam => {
            p.hand = v(0.94, 1.18, -0.52);
            p.twist = -0.1;
            p.roll = 0.32;
            p.tilt = 0.48;
            p.drop = 0.13;
            p.brace = 0.65;
            p.aim(slamLanding());
        },
    }
    return p;
}

fn slamWindup(set: Pose, end: Pose, t: f32, flight: f32) Pose {
    const drive = calc.ease(flight, 0, 1);
    const swing = flight * flight * (1.5 - 0.5 * flight);
    var p = mix(set, end, drive);
    p.rise = std.math.lerp(set.rise, end.rise, swing);
    p.length = std.math.lerp(set.length, end.length, calc.plunge(flight, 0.3));
    const load = calc.ease(t, 0.62, 0.81) * (1 - calc.ease(flight, 0, 0.32));
    p.drop += 0.19 * load;
    return p;
}

fn slamRecovery(end: Pose, base: Pose, u: f32) Pose {
    const settle = calc.ease(u, 0.3, 1);
    const compress = calc.window(u, 0, 0.065, 0.065, 0.25);
    var p = mix(end, base, settle);
    p.drop += 0.12 * compress;
    p.tilt += 0.09 * compress;
    const heave = calc.window(u, 0.16, 0.39, 0.42, 0.67);
    p.roll -= 0.21 * heave;
    p.hand = p.hand.add(v(0.32, 0.47, -0.24).scale(heave));
    p.look_roll += 0.22 * calc.window(u, 0.33, 0.52, 0.54, 0.79);
    const pull = calc.ease(u, 0.4, 1);
    const counter = calc.window(u, 0.44, 0.65, 0.68, 0.96);
    p.twist += 0.27 * counter;
    p.hand = p.hand.add(v(-0.22, 0.21, 0.50).scale(counter));
    p.look_yaw -= 0.34 * counter;
    var fist = vm.vector3Lerp(slamLanding(), base.fist(), pull);
    const lift = calc.parabola(pull);
    fist.x -= 0.38 * lift;
    fist.y += 0.27 * lift;
    p.aim(fist);
    p.grit = 1 - settle;
    return p;
}

pub fn of(foe: foes.Foe, time: f32) Pose {
    var base = Pose{ .pos = foe.pos, .face = foe.face, .stride = foe.stride, .pace = foe.pace, .wave = time * wave_rate, .fitting = foe.fitting };
    const swing = @cos(tau * base.gait()) * foe.pace;
    base.rise += 0.14 * swing;
    base.hand.z -= 0.16 * swing;
    base.twist = 0.05 * @sin(tau * base.gait()) * foe.pace;
    const blow = foe.golemBlow().?;
    const end = if (foe.return_sweep) cocked(base, blow) else struck(base, blow);
    var pose = switch (foe.state) {
        .crouch, .dash => blk: {
            const ready = calc.ease(foe.attackProgress(), 0, 1);
            var p = mix(base, cocked(base, blow), ready);
            p.grit = ready;
            break :blk p;
        },
        .windup => blk: {
            const t = foe.attackProgress();
            const hold = foes.golemCommit(blow);
            const cock: f32 = if (foe.return_sweep or blow == .punch) 1 else calc.ease(t, 0, hold - 0.1);
            const set = if (foe.return_sweep) struck(base, blow) else mix(base, cocked(base, blow), cock);
            const strike = calc.plunge(t, hold);
            const flight = foes.golemFlight(blow, t);
            var impact = if (blow == .slam) slamWindup(set, end, t, flight) else mix(set, end, strike);
            impact.hop = blow.move().hop * calc.parabola(flight);
            if (blow == .sweep and cock == 1) impact.aim(sweepTarget(impact, sweepAngle(foe.return_sweep, strike)));
            impact.grit = cock;
            break :blk impact;
        },
        .recover => blk: {
            if (foe.dash_recovery) {
                const settle = calc.ease(1 - foe.recoverLeft() / foe.tune().dash.?.skid_time, 0, 1);
                var p = mix(cocked(base, blow), base, settle);
                p.grit = 1 - settle;
                break :blk p;
            }
            const u = foe.recoverProgress();
            if (blow == .slam) break :blk slamRecovery(end, base, u);
            const settle = calc.ease(u, 0.15, 1);
            var p = mix(end, base, settle);
            p.grit = 1 - settle;
            break :blk p;
        },
        .stagger => blk: {
            const hit = foe.recoil();
            var p = base;
            p.tilt += 0.055 * hit.rebound - 0.18 * hit.kick;
            p.twist += 0.12 * hit.kick;
            p.rise += 0.14 * hit.follow;
            p.hand = base.hand.lerp(v(0.95, 1.12, 0.02), hit.follow);
            break :blk p;
        },
        .stunned => blk: {
            const sway = foe.stunSway();
            var p = base;
            p.tilt = 0.3;
            p.roll = 0.14 * sway;
            p.twist = 0.08 * sway;
            p.drop = 0.1;
            p.rise = -0.9;
            p = mix(base, p, foe.stunWeight());
            p.hand = base.hand.lerp(v(0.9, 0.62, 0.12), foe.stunDrag());
            break :blk p;
        },
        .idle, .chase, .fleeing, .returning, .fallen => base,
    };
    pose.wince = foe.wince();
    const flinch = foe.recoil();
    pose.look_roll -= 0.18 * flinch.follow;
    pose.look_yaw += 0.14 * flinch.kick - 0.27 * flinch.side;
    if (foe.state != .recover) pose.roll += 0.095 * flinch.side;
    const idle = foe.idleBlend() * (1 - foe.pace) * (1 - calc.ease(foe.slain orelse 0, 0, 0.4));
    if (idle > 0) {
        const clock = foe.idleClock(time);
        const phase = @mod(clock, 7.5);
        const double_take = calc.window(phase, 3.7, 4.15, 4.37, 5.1);
        pose.look_yaw += idle * (0.62 * @sin(clock * 0.91) - 0.30 * double_take);
        pose.look_roll += idle * (0.12 * @cos(clock * 0.91) + 0.18 * double_take);
        pose.roll += idle * 0.10 * @sin(clock * 0.91 - 0.5);
        pose.hand.y += idle * 0.15 * double_take;
        pose.wince = @max(pose.wince, idle * calc.window(phase, 4.42, 4.53, 4.57, 4.76));
    }
    const lowest_fist = knuckle + 0.035;
    if (pose.fist().y < lowest_fist and blow != .slam and (foe.state == .windup or foe.state == .recover))
        pose.rise = std.math.asin(std.math.clamp((lowest_fist - pose.shoulder().y) / pose.length, -1, 1));
    if (foe.slain) |seconds| pose.fallApart(seconds, foe.fate, foe.corpseLife());
    return pose;
}

const Space = enum { body, torso, head };

const Shard = enum { left_leg, right_leg, torso, head, short_arm, pillar };

const Topple = struct { toward: V, tip: f32 };

const Break = struct { start: f32, fly: V, rest: f32, topple: ?Topple = null };

const breaks = std.EnumArray(Shard, Break).init(.{
    .left_leg = .{ .start = 0.3, .fly = v(-0.25, 0, 0), .rest = 0.12, .topple = .{ .toward = v(-1, 0, 0.2), .tip = 1.35 } },
    .right_leg = .{ .start = 0.35, .fly = v(0.25, 0, 0), .rest = 0.1, .topple = .{ .toward = v(1, 0, -0.15), .tip = 1.35 } },
    .torso = .{ .start = 0.15, .fly = v(0, 0, -0.35), .rest = 0.3, .topple = .{ .toward = v(0.1, 0, -1), .tip = 1.25 } },
    .head = .{ .start = 0, .fly = v(0.25, 0, 0.55), .rest = 0.2, .topple = .{ .toward = v(0.35, 0, 1), .tip = 1.1 } },
    .short_arm = .{ .start = 0.05, .fly = v(0.1, 0, 0.1), .rest = 0.15 },
    .pillar = .{ .start = 0.1, .fly = v(-0.2, 0, 0.1), .rest = 0.3 },
});

comptime {
    for (breaks.values) |b| if (b.start + shard_fall > 1) @compileError("every golem piece must land by the end of the crumble");
}

const Hinge = struct { axis: V, angle: f32 };

fn toppling(t: Topple) Hinge {
    return .{ .axis = vm.vector3Normalize(vm.vector3CrossProduct(v(0, 1, 0), t.toward)), .angle = t.tip };
}

fn laying(root: V, end: V) Hinge {
    const along_arm = vm.vector3Normalize(vm.vector3Subtract(end, root));
    const heading = v(along_arm.x, 0, along_arm.z);
    const level = if (vm.vector3Length(heading) > 0.05) vm.vector3Normalize(heading) else v(std.math.sign(root.x), 0, 0);
    return .{ .axis = vm.vector3Normalize(vm.vector3CrossProduct(along_arm, level)), .angle = std.math.acos(std.math.clamp(vm.vector3DotProduct(along_arm, level), -1, 1)) };
}

const Crumble = struct {
    base: V,
    turn: rl.Quaternion,
    shift: V,
    squash: f32,
    spread: f32,

    fn of(p: *const Pose, s: Shard) ?Crumble {
        const b = p.scatter.getPtrConst(s);
        const u = calc.ramp(p.crumble, b.start, b.start + shard_fall);
        if (u == 0) return null;
        const fallen = u * u;
        const base = p.shardBase(s);
        const hinge = if (b.topple) |t| toppling(t) else laying(base, p.shardEnd(s));
        return .{
            .base = base,
            .turn = vm.quaternionFromAxisAngle(hinge.axis, hinge.angle * fallen),
            .shift = v(b.fly.x * fallen, (b.rest - base.y) * fallen, b.fly.z * fallen),
            .squash = (1 - slump * fallen) * (1 - melt_flatten * p.melt),
            .spread = 1 + melt_spread * p.melt,
        };
    }

    fn apply(c: Crumble, a: V) V {
        const landing = vm.vector3Add(c.base, c.shift);
        const q = vm.vector3Add(landing, vm.vector3RotateByQuaternion(vm.vector3Subtract(a, c.base), c.turn));
        return v(landing.x + (q.x - landing.x) * c.spread, @max(0, q.y * c.squash), landing.z + (q.z - landing.z) * c.spread);
    }
};

const Map = struct {
    pose: *const Pose,
    space: Space = .torso,
    shard: ?Crumble = null,
    pivot: Rotation,
    twist: Rotation,
    tilt: Rotation,
    roll: Rotation,
    look_yaw: Rotation,
    look_roll: Rotation,
    surge: f32,
    bob: f32,

    pub const rod_sides = 6;

    fn init(p: *const Pose) Map {
        return .{
            .pose = p,
            .pivot = .of(p.pivot),
            .twist = .of(p.twist),
            .tilt = .of(p.tilt),
            .roll = .of(p.roll - weak_side * hobble_lean * p.favor()),
            .surge = p.surge(),
            .bob = p.bob(),
            .look_yaw = .of(p.look_yaw),
            .look_roll = .of(p.look_roll),
        };
    }

    fn torso(m: Map, a: V) V {
        const p = m.pose;
        const band = a.y - hip_y;
        const weight = calc.ramp(band, 0, 0.95);
        const phase = p.wave - band * 3.4;
        const ripple = @sin(phase);
        const swell = 1 + 0.055 * ripple * weight;
        var soft = v(a.x * swell + 0.048 * ripple * weight, a.y, a.z / swell);
        soft.y += 0.038 * @cos(phase) * weight;
        var q = m.roll.rollAbout(m.tilt.pitchAbout(m.twist.yaw(soft), hip_y), hip_y);
        q.x += p.roll * 0.42;
        q.z += p.tilt * 0.48;
        q.y += m.bob;
        return q;
    }

    fn world(m: Map, a: V) V {
        const p = m.pose;
        return melee.bodyPoint(p.pos, p.face, 0, 0, vm.vector3Scale(m.pivot.yaw(v(a.x, a.y + p.hop, a.z + m.surge)), scale));
    }

    pub fn point(m: Map, a: V) V {
        const q = switch (m.space) {
            .body => a,
            .torso => m.torso(a),
            .head => m.torso(head_center.add(m.look_roll.rollAbout(m.look_yaw.yaw(a.subtract(head_center)), 0))),
        };
        return m.world(if (m.shard) |c| c.apply(q) else q);
    }
};

const Paper = paper.Figure(Map);

fn in(p: Paper, space: Space) Paper {
    var q = p;
    q.map.space = space;
    return q;
}

fn broken(p: Paper, s: Shard) Paper {
    var q = p;
    q.map.shard = Crumble.of(q.map.pose, s);
    return q;
}

fn lump(d: V, seed: f32) f32 {
    return 1 + 0.075 * @sin(5.1 * d.x + seed) * @cos(4.3 * d.y - 1.7 * seed) + 0.055 * @sin(6.7 * d.z + 2.3 * seed);
}

const Frame = paper.Frame;

fn frameAlong(axis: V) Frame {
    return frameAround(axis, v(1, 0, 0));
}

fn frameAround(axis: V, side: V) Frame {
    const z = vm.vector3Normalize(axis);
    const x = paper.orthogonal(side, z);
    return .{ .x = x, .y = vm.vector3CrossProduct(z, x), .z = z };
}

const level_frame = Frame{ .x = v(1, 0, 0), .y = v(0, 1, 0), .z = v(0, 0, 1) };

fn blob(p: Paper, center: V, f: Frame, radii: V, seed: f32, color: u24, shade: u24) void {
    const sides = 7;
    const bands = 4;
    var previous: [sides]V = undefined;
    const bottom = along(center, f.y, -radii.y * lump(vm.vector3Negate(f.y), seed));
    for (1..bands) |row| {
        const phi = @as(f32, @floatFromInt(row)) * std.math.pi / bands;
        var ring: [sides]V = undefined;
        for (&ring, 0..) |*point, i| {
            const a = (@as(f32, @floatFromInt(i)) + 0.5 * @as(f32, @floatFromInt(row % 2))) * tau / sides;
            const d = v(@sin(phi) * @cos(a), -@cos(phi), @sin(phi) * @sin(a));
            const k = lump(d, seed);
            point.* = f.at(center).point(vm.vector3Scale(vm.vector3Multiply(radii, d), k));
        }
        if (row == 1) p.fan(bottom, &ring, shade) else p.join(&previous, &ring, if (row == 2) shade else color);
        previous = ring;
    }
    p.fan(along(center, f.y, radii.y * lump(f.y, seed)), &previous, color);
}

fn onBlob(center: V, f: Frame, radii: V, seed: f32, d: V) V {
    const n = vm.vector3Normalize(d);
    const k = 1.07 * lump(n, seed);
    return f.at(center).point(vm.vector3Scale(vm.vector3Multiply(radii, n), k));
}

const LimbDrip = struct { station: usize, vertex: usize, length: f32, width: f32 };

fn limb(p: Paper, points: []const V, radii: []const f32, seed: f32, color: u24, drop: LimbDrip) void {
    const sides = 7;
    var previous: [sides]V = undefined;
    for (points, radii, 0..) |center, radius, j| {
        const ahead = points[@min(j + 1, points.len - 1)];
        const behind = points[if (j == 0) 0 else j - 1];
        const f = frameAlong(vm.vector3Subtract(ahead, behind));
        var ring: [sides]V = undefined;
        for (&ring, 0..) |*point, i| {
            const a = @as(f32, @floatFromInt(i)) * tau / sides;
            const k = radius * lump(v(@cos(a), @sin(a), @as(f32, @floatFromInt(j)) * 0.7), seed);
            point.* = along(along(center, f.x, k * @cos(a)), f.y, k * @sin(a));
        }
        if (j == drop.station) dribble(p, vm.vector3Lerp(ring[drop.vertex], center, 0.12), drop.length, drop.width);
        if (j == 0) p.fan(center, &ring, color) else p.join(&previous, &ring, color);
        previous = ring;
    }
    p.fan(points[points.len - 1], &previous, color);
}

fn dribble(p: Paper, root: V, length: f32, width: f32) void {
    const at = if (p.map.space == .torso) p.map.pose.torso(root) else root;
    const wet = in(p, .body).painted(.drips);
    const pulse = @sin(p.map.pose.wave + at.y * 3 + at.x * 4);
    const hang = length * (1.65 + 0.16 * pulse);
    const neck = paper.ring(5, v(at.x, at.y - hang * 0.53, at.z), width * 0.64, width * 0.72);
    const end = v(at.x + width * 0.32, at.y - hang * 0.84, at.z + width * 0.2);
    const bead = paper.ring(5, end, width * 1.24, width * 1.2);
    wet.join(&paper.ring(5, at, width * 1.65, width * 1.5), &neck, drip);
    wet.join(&neck, &bead, drip);
    wet.fan(v(end.x, at.y - hang, end.z), &bead, drip);
}

fn stroke(p: Paper, points: []const V, width: f32) void {
    const pen = p.plain();
    for (points[0 .. points.len - 1], points[1..]) |a, b| {
        const d = vm.vector3Normalize(v(b.y - a.y, a.x - b.x, 0));
        pen.quad(along(a, d, width), along(b, d, width), along(b, d, -width), along(a, d, -width), ink);
    }
}

const Leg = struct {
    hip: V,
    knee: V,
    ankle: V,
    pitch: f32,

    fn stations(l: Leg) [5]V {
        return .{ l.hip, vm.vector3Lerp(l.hip, l.knee, 0.5), l.knee, vm.vector3Lerp(l.knee, l.ankle, 0.5), l.ankle };
    }
};

fn leg(p: Pose, side: f32) Leg {
    const phase = p.gait() + (if (side > 0) @as(f32, 0) else 0.5);
    const a = motion.stride(phase, 0);
    const set = p.brace * (if (side > 0) @as(f32, 0.42) else -0.3);
    const flex = p.pace * a.hip + set;
    const hip = p.torso(v(side * hip_x, hip_y, 0));
    const bend = flex - p.pace * a.knee;
    var ankle = along(along(hip, v(0, -@cos(flex), @sin(flex)), thigh), v(0, -@cos(bend), @sin(bend)), shin);
    ankle.x = side * stance_x;
    ankle.z -= hip.z;
    if (planted(phase)) {
        ankle.y = ankle_y;
        ankle.z += p.pace * (plantedAhead(phase) - reachAhead(phase));
    } else ankle.y = std.math.lerp(ankle_y, @max(ankle_y + swingLift(phase), ankle.y), p.pace);
    const solved = paper.twoBone(hip, ankle, thigh, shin, v(0, 0, 1));
    return .{ .hip = hip, .knee = solved.middle, .ankle = solved.end, .pitch = p.pace * (a.foot + 0.18 * bend) };
}

const Build = struct { radii: [5]f32, foot: V };
const strong_leg = Build{ .radii = .{ 0.22, 0.21, 0.18, 0.175, 0.165 }, .foot = v(0.19, 0.1, 0.26) };
const scrawny_leg = Build{ .radii = .{ 0.13, 0.085, 0.112, 0.072, 0.08 }, .foot = v(0.11, 0.075, 0.2) };

fn legs(p: Paper) void {
    const body = in(p, .body);
    for ([_]f32{ -1, 1 }) |side| {
        const l = leg(p.map.pose.*, side);
        const frame = if (side == weak_side) scrawny_leg else strong_leg;
        const skin = broken(body, if (side < 0) .left_leg else .right_leg).painted(.mud);
        limb(skin, &l.stations(), &frame.radii, 3 + side, mud, .{ .station = 2, .vertex = if (side < 0) 3 else 0, .length = 0.11, .width = 0.029 });
        const turn = Rotation.of(-l.pitch);
        const foot = Frame{ .x = v(1, 0, 0), .y = turn.pitchAbout(v(0, 1, 0), 0), .z = turn.pitchAbout(v(0, 0, 1), 0) };
        blob(skin, along(along(l.ankle, foot.y, -0.033), foot.z, 0.08), foot, frame.foot, 5 + side, mud, mud_dark);
    }
}

const torso_levels = [_][5]f32{
    .{ 0.9, 0.36, 0.3, 0, -0.01 },
    .{ 1.1, 0.46, 0.36, 0.02, 0.01 },
    .{ 1.32, 0.53, 0.4, 0.03, 0.03 },
    .{ 1.52, 0.6, 0.42, 0, 0.03 },
    .{ 1.7, 0.56, 0.4, -0.04, 0.02 },
    .{ 1.86, 0.42, 0.32, -0.06, 0 },
};

const head_center = v(0.33, 2.01, 0.06);
const head_radii = v(0.40, 0.44, 0.36);
const head_seed: f32 = 1.3;
const mound_center = v(-0.58, 1.86, -0.02);

fn trunk(whole: Paper) void {
    const p = broken(whole, .torso);
    const skin = p.painted(.mud);
    const sides = 9;
    var previous: [sides]V = undefined;
    for (torso_levels, 0..) |level, j| {
        var ring: [sides]V = undefined;
        for (&ring, 0..) |*point, i| {
            const a = (@as(f32, @floatFromInt(i)) + 0.5 * @as(f32, @floatFromInt(j % 2))) * tau / sides;
            const k = lump(v(@cos(a), level[0], @sin(a)), 0.4);
            point.* = v(level[3] + level[1] * k * @cos(a), level[0], level[4] + level[2] * k * @sin(a));
        }
        if (j == 0) skin.fan(v(0, 0.84, 0), &ring, mud_dark) else skin.join(&previous, &ring, if (j == 1) mud_dark else mud);
        previous = ring;
    }
    skin.fan(v(-0.05, 1.92, 0), &previous, mud);
    blob(in(broken(whole, .head), .head).painted(.mud), head_center, level_frame, head_radii, head_seed, mud_light, mud);
    const shelf = paper.ring(7, v(-0.67, 2.18, -0.05), 0.32, 0.27);
    const ledge = paper.ring(7, v(-0.64, 2.06, -0.04), 0.42, 0.36);
    const under = paper.ring(7, v(-0.57, 1.72, -0.02), 0.38, 0.34);
    skin.fan(v(-0.73, 2.20, -0.04), &shelf, mud_light);
    skin.join(&shelf, &ledge, mud_light);
    skin.join(&ledge, &under, mud);
    skin.fan(mound_center, &under, mud_dark);
    blob(skin, v(0.58, 1.56, 0.03), level_frame, v(0.22, 0.2, 0.22), 4.1, mud, mud_dark);
    dribble(p, vm.vector3Lerp(under[2], mound_center, 0.12), 0.13, 0.036);
    dribble(p, vm.vector3Lerp(under[5], mound_center, 0.12), 0.09, 0.028);
}

const eye_sides = 10;
const eye_width: f32 = 0.105;
const eye_depth: f32 = 0.099;

const Eye = struct {
    center: V,
    normal: V,
    frame: paper.Basis,
    iris: V,

    fn of() Eye {
        const look = vm.vector3Normalize(v(0.15, 0.12, 1));
        const center = onBlob(head_center, level_frame, head_radii, head_seed, look);
        const normal = vm.vector3Normalize(v(look.x / head_radii.x, look.y / head_radii.y, look.z / head_radii.z));
        const frame = paper.basis(normal, v(0, 1, 0), null);
        return .{ .center = center, .normal = normal, .frame = frame, .iris = along(along(center, normal, -0.005), frame.x, -0.01) };
    }

    fn rim(e: Eye) [iris_sides]V {
        return paper.section(iris_sides, e.iris, e.frame.x, e.frame.y, 0.055, 0.065);
    }
};

const iris_sides = 8;

pub const IrisGlow = struct {
    center: V,
    rim: [iris_sides]V,
    opacity: f32,

    pub fn append(glow: IrisGlow, mesh: *paper.Mesh) void {
        const Ink = paper.Figure(paper.Fixture);
        const pen = Ink{ .mesh = mesh, .map = .{ .foot = glow.center, .turn = .{} }, .alpha = calc.toByte(glow.opacity) };
        var rim = glow.rim;
        for (&rim) |*point| point.* = point.subtract(glow.center);
        pen.banded(wardrobe.eye_glow_band).fan(v(0, 0, 0), &rim, tell_glow);
    }
};

pub fn distantIris(pose: Pose, observer: V, opacity: f32) ?IrisGlow {
    const eye = Eye.of();
    var map = Map.init(&pose);
    map.space = .head;
    const center = map.point(along(eye.iris, eye.normal, 0.006));
    const outward = map.point(along(eye.iris, eye.normal, 1)).subtract(center);
    const facing = vm.vector3DotProduct(vm.vector3Normalize(outward), vm.vector3Normalize(observer.subtract(center)));
    const shown = opacity * calc.ease(facing, 0.08, 0.48) * (1 - calc.ease(pose.wince, 0.1, 0.6));
    if (shown <= 0) return null;
    var rim = eye.rim();
    for (&rim) |*point| point.* = map.point(point.*);
    return .{ .center = center, .rim = rim, .opacity = shown };
}

fn face(p: Paper, glare: bool) void {
    const eye = Eye.of();
    const center = eye.center;
    const normal = eye.normal;
    const across = eye.frame.x;
    const up = eye.frame.y;
    const flat = p.plain();
    const outer = paper.section(10, along(center, normal, -0.095), across, up, 0.23, 0.205);
    const brow = paper.section(10, along(center, normal, 0.017), across, up, 0.154, 0.147);
    const white = paper.section(eye_sides, along(center, normal, -0.023), across, up, eye_width, eye_depth);
    p.painted(.mud).join(&outer, &brow, mud);
    flat.join(&brow, &white, mud_dark);
    flat.fan(along(center, normal, -0.008), &white, sclera);
    const iris = eye.iris;
    const ring = eye.rim();
    flat.banded(wardrobe.eye_glow_band).fan(along(iris, normal, 0.006), &ring, if (glare) tell_glow else pupil);
    const lid = paper.lid(eye_sides, along(center, normal, 0.016), across, up, eye_width, eye_depth, p.map.pose.wince);
    flat.fan(lid.center, &lid.edge, mud_light);
}

const frown = [_][2]f32{ .{ 0.0, 1.71 }, .{ 0.02, 1.75 }, .{ 0.08, 1.78 }, .{ 0.15, 1.785 }, .{ 0.23, 1.74 }, .{ 0.3, 1.66 }, .{ 0.33, 1.58 } };

fn sag(i: f32) f32 {
    return calc.arch(i / (frown.len - 1));
}

const tooth_lift: f32 = 0.006;
const lip_lift: f32 = 0.012;

fn onTorso(a: V, lift: f32) V {
    return v(a.x, a.y, torsoFront(a.x, a.y) + lift);
}

const Mouth = struct { upper: [frown.len]V, lower: [frown.len]V };

fn mouthOf(pose: Pose) Mouth {
    var m: Mouth = undefined;
    for (&m.upper, &m.lower, frown, 0..) |*top, *bottom, xy, i| {
        top.* = v(xy[0], xy[1], 0);
        bottom.* = v(xy[0], xy[1] - pose.gape() * sag(@floatFromInt(i)), 0);
    }
    return m;
}

fn mouth(p: Paper) void {
    const flat = p.plain();
    const teeth = flat.banded(wardrobe.golem_tooth_band);
    const m = mouthOf(p.map.pose.*);
    const bite = fang_share * p.map.pose.gape() * p.map.pose.grit;
    for (0..frown.len - 1) |i| {
        flat.quad(onTorso(m.lower[i], 0), onTorso(m.lower[i + 1], 0), onTorso(m.upper[i + 1], 0), onTorso(m.upper[i], 0), maw);
        const mid = vm.vector3Lerp(m.upper[i], m.upper[i + 1], 0.5);
        const fang = v(mid.x, mid.y - bite * sag(@as(f32, @floatFromInt(i)) + 0.5), 0);
        teeth.tri(onTorso(m.upper[i], tooth_lift), onTorso(fang, tooth_lift), onTorso(m.upper[i + 1], tooth_lift), tooth);
    }
    for (1..frown.len - 1) |i| {
        const left = vm.vector3Lerp(m.lower[i - 1], m.lower[i], 0.5);
        const right = vm.vector3Lerp(m.lower[i], m.lower[i + 1], 0.5);
        const fang = v(m.lower[i].x, m.lower[i].y + bite * sag(@floatFromInt(i)), 0);
        teeth.tri(onTorso(left, tooth_lift), onTorso(right, tooth_lift), onTorso(fang, tooth_lift), tooth);
    }
    var upper: [frown.len]V = undefined;
    var lower: [frown.len]V = undefined;
    for (&upper, &lower, m.upper, m.lower) |*top, *bottom, a, b| {
        top.* = onTorso(a, lip_lift);
        bottom.* = onTorso(b, lip_lift);
    }
    stroke(p, &upper, 0.017);
    stroke(p, &lower, 0.017);
}

fn torsoFront(x: f32, y: f32) f32 {
    var i: usize = 0;
    while (i + 2 < torso_levels.len and torso_levels[i + 1][0] < y) i += 1;
    const a = torso_levels[i];
    const b = torso_levels[i + 1];
    const t = calc.ramp(y, a[0], b[0]);
    const rx = std.math.lerp(a[1], b[1], t);
    const rz = std.math.lerp(a[2], b[2], t);
    const cx = std.math.lerp(a[3], b[3], t);
    const cz = std.math.lerp(a[4], b[4], t);
    const u = std.math.clamp((x - cx) / rx, -0.95, 0.95);
    return cz + 1.12 * rz * @sqrt(1 - u * u);
}

const hand_radii = v(0.15, 0.15, 0.17);

fn shortArmBones(pose: Pose) paper.TwoBone {
    return paper.twoBone(pose.torso(arm_socket), pose.torso(pose.hand), upper_arm, forearm, v(0.6, -0.3, -0.75));
}

pub fn swingPoints(pose: Pose, blow: Blow, fractions: [2]f32) [2]V {
    const root, const end, const past = if (blow == .whack or blow == .punch) arm: {
        const bones = shortArmBones(pose);
        break :arm .{ bones.middle, bones.end, hand_radii.z };
    } else .{ pose.shoulder(), pose.fist(), knuckle };
    const outer = along(end, vm.vector3Normalize(vm.vector3Subtract(end, root)), past);
    const map = Map.init(&pose);
    var points: [2]V = undefined;
    for (&points, fractions) |*point, fraction| point.* = map.world(vm.vector3Lerp(root, outer, fraction));
    return points;
}

test "paired golem swing points match separate limb samples" {
    const fractions = [2]f32{ 0.82, 1 };
    for (std.enums.values(Blow)) |blow| {
        var foe = golemAt(.windup, blow, 0.9);
        foe.pos = v(3, 2, -4);
        foe.face = v(0.8, 0, 0.6);
        const pose = of(foe, 1.5);
        for (swingPoints(pose, blow, fractions), fractions) |point, fraction| {
            try std.testing.expectEqual(swingPoints(pose, blow, .{ fraction, 0 })[0], point);
        }
    }
}

test "the dash punch reaches the hero's torso at its trigger and outer edge" {
    const punch = foes.golem_blows.get(.punch);
    const pose = of(golemAt(.windup, .punch, 1), 0);
    const tip = swingPoints(pose, .punch, .{ 0, 1 })[1];
    for ([_]f32{ punch.trigger, punch.reach }) |distance| {
        try std.testing.expect(vm.vector3Distance(tip, v(0, torso_y, distance)) <= arena.actor_radius);
    }
}

fn shortArm(p: Paper) void {
    const pose = p.map.pose;
    const body = in(p, .body);
    const skin = body.painted(.mud);
    const shoulder = pose.torso(arm_socket);
    const solved = shortArmBones(pose.*);
    const hand = solved.end;
    const elbow = solved.middle;
    const wrist = along(elbow, vm.vector3Normalize(vm.vector3Subtract(hand, elbow)), forearm - 0.08);
    limb(skin, &.{ shoulder, elbow, wrist }, &.{ 0.15, 0.13, 0.11 }, 6.2, mud, .{ .station = 1, .vertex = 4, .length = 0.08, .width = 0.026 });
    const grip = frameAlong(vm.vector3Subtract(hand, elbow));
    blob(skin, hand, grip, hand_radii, 7.4, mud, mud_dark);
    blob(skin, along(along(hand, grip.y, 0.1), grip.x, -0.08), grip, v(0.06, 0.06, 0.07), 8.1, mud, mud);
}

const pillar_stations = [_]f32{ 0, 0.19, 0.36, 0.45, 0.55, 0.73, 0.88, 1 };
const pillar_widths = [pillar_stations.len]f32{ 0.34, 0.32, 0.26, 0.235, 0.255, 0.32, 0.335, 0.30 };

const Pillar = struct {
    points: [pillar_stations.len]V,
    radii: [pillar_stations.len]f32,
    palm: V,
    frame: Frame,
};

fn pillarShape(pose: Pose) Pillar {
    const root = pose.shoulder();
    const fist = pose.fist();
    const arm = vm.vector3Subtract(fist, root);
    const f = frameAround(arm, pose.armFrame().right);
    const stretch = calc.ramp(pose.length - rest_length, 0, 2);
    const elbow = v(-0.42 + 0.047 * @sin(pose.wave - 2.5), 0.08 + 0.52 * stretch, -0.36);
    const palm = along(fist, f.x, 0.045);
    const wrist = along(palm, f.z, -0.19);
    var points: [pillar_stations.len]V = undefined;
    var radii: [pillar_stations.len]f32 = undefined;
    for (&points, &radii, pillar_stations, pillar_widths) |*point, *radius, t, w| {
        const fold = if (t <= 0.47) t / 0.47 else (1 - t) / 0.53;
        point.* = along(vm.vector3Lerp(root, wrist, t), elbow, fold);
        radius.* = w * (1 - 0.27 * stretch * fold);
    }
    return .{ .points = points, .radii = radii, .palm = palm, .frame = f };
}

const slam_margin: f32 = 0.12;

fn segmentRadius(arm: *const Pillar, i: usize) f32 {
    return scale * @max(arm.radii[i - 1], arm.radii[i]) * 1.1;
}

fn armTouches(pose: Pose, arm: Pillar, target: V, target_radius: f32, margin: f32) bool {
    var previous = pose.world(arm.points[0]);
    for (arm.points[1..], 1..) |point, i| {
        const at = pose.world(point);
        const radius = target_radius + margin + segmentRadius(&arm, i);
        if (calc.segmentReachesXZ(previous, at, target, radius)) return true;
        previous = at;
    }
    return calc.distXZ(pose.worldFist(), target) <= fist_radius + target_radius + margin;
}

pub const SlamImpact = struct {
    pose: Pose,
    arm: Pillar,

    pub fn reachFrom(impact: *const SlamImpact, origin: V) f32 {
        var reach = calc.distXZ(origin, impact.pose.worldFist()) + fist_radius;
        var previous = calc.distXZ(origin, impact.pose.world(impact.arm.points[0]));
        for (impact.arm.points[1..], 1..) |point, i| {
            const distance = calc.distXZ(origin, impact.pose.world(point));
            reach = @max(reach, @max(previous, distance) + segmentRadius(&impact.arm, i));
            previous = distance;
        }
        return reach + slam_margin;
    }

    pub fn touches(impact: *const SlamImpact, target: V, radius: f32) bool {
        return armTouches(impact.pose, impact.arm, target, radius, slam_margin);
    }
};

pub fn slamImpact(foe: foes.Foe, time: f32, effects: *@import("fx.zig").Effects, area: *arena.Arena) SlamImpact {
    const pose = of(foe, time);
    const arm = pillarShape(pose);
    for (arm.points[1..], 1..) |point, i| {
        const side: f32 = if (i % 2 == 0) 1 else -1;
        const outward = rl.math.vector3Scale(calc.leftXZ(foe.face), -side);
        const at = pose.world(point);
        const foot = area.walkingPoint(v(at.x, foe.pos.y, at.z));
        if (!@import("fx.zig").splashAt(effects, foot, area, 6, 1.2)) effects.burstScaled(.dust, foot, outward, 11, 1.2, 2.4);
    }
    const fist = pose.worldFist();
    const ground = area.walkingPoint(fist);
    if (!@import("fx.zig").splashAt(effects, ground, area, 32, 2.1)) {
        effects.burstScaled(.dust, ground, v(0, 0, 0), 48, 1.8, 3.2);
        const fluid = foe.tune().fluid;
        effects.burst(@import("fx.zig").fluidKind(fluid), ground, foe.face, 18, 1.25);
        effects.slamStain(ground, foe.face, slam_stain, fluid, area);
    }
    return .{ .pose = pose, .arm = arm };
}

pub fn sweepContact(foe: foes.Foe, from: f32, time: f32, target: V) bool {
    const hold = foes.golemCommit(.sweep);
    const to = foe.attackProgress();
    const lo = @max(from, hold);
    if (to <= lo) return false;
    const travel = 2 * sweep_edge * sweep_radius * (calc.plunge(to, hold) - calc.plunge(lo, hold));
    const steps = @max(1, @ceil(travel / fist_radius));
    var first: V = undefined;
    var last: V = undefined;
    var k: f32 = 0;
    var at = foe;
    while (k <= steps) : (k += 1) {
        at.setWindupProgress(std.math.lerp(lo, to, k / steps));
        const pose = of(at, time);
        if (armTouches(pose, pillarShape(pose), target, arena.actor_radius, 0)) return true;
        if (k == 0) first = pose.worldFist();
        last = pose.worldFist();
    }
    return arcTouches(foe.pos, first, last, target);
}

fn arcTouches(center: V, a: V, b: V, target: V) bool {
    const from = vm.vector3Subtract(a, center);
    const to = vm.vector3Subtract(b, center);
    const at = vm.vector3Subtract(target, center);
    const turn = calc.crossXZ(from, to);
    if (turn == 0) return calc.distSquaredXZ(a, target) <= contact * contact or calc.distSquaredXZ(b, target) <= contact * contact;
    const between = calc.crossXZ(from, at) * turn >= 0 and calc.crossXZ(at, to) * turn >= 0;
    return between and @abs(calc.lengthXZ(at) - calc.lengthXZ(from)) <= contact;
}

test "a stationary sweep arc only touches near the fist" {
    const center = v(0, 0, 0);
    const fist = v(0, 0, 3);
    try std.testing.expect(arcTouches(center, fist, fist, fist));
    try std.testing.expect(!arcTouches(center, fist, fist, v(3, 0, 0)));
}

fn pillar(p: Paper) void {
    const body = in(p, .body);
    const skin = body.painted(.mud);
    const arm = pillarShape(p.map.pose.*);
    const f = arm.frame;
    const palm = arm.palm;
    limb(skin, &arm.points, &arm.radii, 9.3, mud, .{ .station = 4, .vertex = 0, .length = 0.16, .width = 0.042 });
    const cuff = paper.section(7, along(palm, f.z, -0.27), f.x, f.y, 0.32, 0.27);
    const knuckles = paper.section(7, along(palm, f.z, 0.12), f.x, f.y, knuckle * 1.07, knuckle * 0.88);
    const end = paper.section(7, along(along(palm, f.z, 0.32), f.x, -0.05), f.x, f.y, knuckle * 0.83, knuckle * 0.67);
    skin.join(&cuff, &knuckles, mud);
    skin.join(&knuckles, &end, mud_light);
    skin.fan(along(palm, f.z, 0.37), &end, mud_dark);
}

fn emit(p: Paper, glare: bool) void {
    legs(p);
    trunk(p);
    face(in(broken(p, .head), .head), glare);
    mouth(broken(p, .torso));
    shortArm(broken(p, .short_arm));
    pillar(broken(p, .pillar));
}

const rest_pose = Pose{ .pos = v(0, 0, 0) };

pub fn dress(pose: Pose, look: paper.FoeLook, mesh: *paper.Mesh) void {
    const Dress = struct {
        pose: *const Pose,
        look: paper.FoeLook,
        fn on(d: @This(), out: *paper.Mesh, rest: bool) void {
            emit(.{ .map = .init(if (rest) &rest_pose else d.pose), .flash = d.look.flash, .mesh = out, .fitting = d.pose.fitting }, d.look.tell);
        }
    };
    mesh.dress(.{ .shape = .golem, .flash = look.flash, .fitting = pose.fitting }, Dress{ .pose = &pose, .look = look }, Dress.on);
}

fn vertices(pose: Pose, mesh: *paper.Mesh) []const paper.Vertex {
    dress(pose, .{}, mesh);
    return mesh.vertices.items;
}

test "rest UV reuse matches fresh emission across motion, cuts and flash" {
    var reused = paper.Mesh{};
    defer reused.deinit();
    var pose = rest_pose;
    for (0..6) |i| {
        pose.wave += 0.4;
        if (i == 2) pose.fitting.cuts[0] = 3;
        const look = paper.FoeLook{ .flash = i == 3, .tell = i % 2 == 1 };
        var fresh = paper.Mesh{};
        defer fresh.deinit();
        dress(pose, look, &fresh);
        const scratch = paper.restLayout();
        dress(pose, look, &reused);
        try std.testing.expectEqual(i == 1 or i == 5, scratch.vertices.items.len == 0);
        try std.testing.expectEqualSlices(paper.Vertex, fresh.vertices.items, reused.vertices.items);
    }
}

fn golemAt(state: foes.FoeState, blow: Blow, progress: f32) foes.Foe {
    var foe = foes.Foe.spawn(.golem, v(0, 0, 0));
    foe.state = state;
    foe.blow = blow.index();
    if (state == .windup) foe.setWindupProgress(progress) else foe.setRecoverProgress(progress);
    return foe;
}

test "a planted foot holds still while the golem walks at its speed" {
    const t = foes.tuning(.golem);
    var foe = foes.Foe.spawn(.golem, v(0, 0, 0));
    foe.pace = 1;
    var slip: f32 = 0;
    var travel: f32 = 0;
    var last: [2]?V = .{ null, null };
    for (0..240) |_| {
        foe.stride += tick * t.cadence;
        foe.pos.z += t.speed * tick;
        const pose = of(foe, 0);
        for ([_]f32{ -1, 1 }, &last) |side, *previous| {
            const l = leg(pose, side);
            try std.testing.expectApproxEqAbs(thigh, vm.vector3Distance(l.hip, l.knee), 0.0005);
            try std.testing.expectApproxEqAbs(shin, vm.vector3Distance(l.knee, l.ankle), 0.0005);
            const foot = pose.world(l.ankle);
            const down = l.ankle.y <= ankle_y + 0.0001;
            if (down) if (previous.*) |before| {
                slip += vm.vector3Distance(before, foot);
                travel += t.speed * tick;
            };
            previous.* = if (down) foot else null;
        }
    }
    try std.testing.expect(travel > t.speed);
    try std.testing.expect(slip < 0.02 * travel);
}

test "texture rides with the golem's limbs instead of sliding over them" {
    var still = paper.Mesh{};
    defer still.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    var foe = golemAt(.windup, .sweep, 0.7);
    foe.stride = 2.1;
    foe.pace = 1;
    try paper.expectPaintedOn(vertices(rest_pose, &still), vertices(of(foe, 1.3), &moving));
}

test "the golem hobbles, hurrying off its scrawny leg and sinking onto it" {
    const t = foes.tuning(.golem);
    var foe = foes.Foe.spawn(.golem, v(0, 0, 0));
    foe.pace = 1;
    var planted_ticks: [2]f32 = .{ 0, 0 };
    var sink: [2]f32 = .{ 0, 0 };
    for (0..600) |_| {
        foe.stride += tick * t.cadence;
        foe.pos.z += t.speed * tick;
        const pose = of(foe, 0);
        for ([_]f32{ -1, 1 }, 0..) |side, i| {
            if (leg(pose, side).ankle.y > ankle_y + 0.0001 or leg(pose, -side).ankle.y <= ankle_y + 0.0001) continue;
            planted_ticks[i] += 1;
            sink[i] += pose.bob();
        }
    }
    const weak: usize = if (weak_side > 0) 1 else 0;
    try std.testing.expect(planted_ticks[weak] < 0.8 * planted_ticks[1 - weak]);
    try std.testing.expect(sink[weak] / planted_ticks[weak] < sink[1 - weak] / planted_ticks[1 - weak] - 0.5 * hobble_dip);
}

test "every vertex stays inside the bounds and above the ground through each blow" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (std.enums.values(Blow)) |blow| for ([_]foes.FoeState{ .windup, .recover }) |state| {
        for (0..41) |i| {
            const pose = of(golemAt(state, blow, @as(f32, @floatFromInt(i)) / 40), @as(f32, @floatFromInt(i)) * 0.41);
            const box = pose.bounds();
            for (vertices(pose, &mesh)) |vertex| {
                try std.testing.expect(box.contains(vertex.p));
                if (vertex.p.y <= -0.02) {
                    std.debug.print("buried {s} {s} {d} at {any}\n", .{ @tagName(blow), @tagName(state), i, vertex.p });
                    return error.BuriedVertex;
                }
            }
        }
    };
}

const heap_limit = 0.45 * height;

test "a slain golem falls apart into low heaps of mud inside its bounds" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]foes.FoeState{ .idle, .windup, .recover, .stagger }) |state| for (std.enums.values(Blow)) |blow| {
        var foe = golemAt(state, blow, 0.7);
        var highest: f32 = 0;
        for (0..9) |i| {
            foe.slain = crumble_hold * @as(f32, @floatFromInt(i)) / 8;
            const pose = of(foe, 1.3);
            const box = pose.bounds();
            highest = 0;
            for (vertices(pose, &mesh)) |vertex| {
                try std.testing.expect(box.contains(vertex.p) and vertex.p.y >= foe.pos.y);
                highest = @max(highest, vertex.p.y - foe.pos.y);
            }
        }
        std.debug.print("{s} {s} golem heaps reach {d:.3}\n", .{ @tagName(state), @tagName(blow), highest });
        try std.testing.expect(highest < heap_limit);
        const pose = of(foe, 1.3);
        const head = Crumble.of(&pose, .head).?.apply(pose.shardBase(.head));
        const torso = Crumble.of(&pose, .torso).?.apply(pose.shardBase(.torso));
        try std.testing.expect(calc.distXZ(head, torso) > 0.5);
    };
}

test "a dissolving golem's heaps lie still and sink into flat puddles as it fades" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var foe = golemAt(.idle, .whack, 0);
    const killed: f32 = 5;
    var tops: [2]f32 = .{ 0, 0 };
    var waves: [2]f32 = undefined;
    for ([_]f32{ crumble_time, foe.corpseLife() }, &tops, &waves) |seconds, *top, *wave| {
        foe.slain = seconds;
        const pose = of(foe, killed + seconds);
        wave.* = pose.wave;
        const box = pose.bounds();
        for (vertices(pose, &mesh)) |vertex| {
            try std.testing.expect(box.contains(vertex.p) and vertex.p.y >= foe.pos.y);
            top.* = @max(top.*, vertex.p.y - foe.pos.y);
        }
    }
    try std.testing.expectApproxEqAbs(waves[0], waves[1], 1e-4);
    try std.testing.expect(tops[1] < (1 - 0.5 * melt_flatten) * tops[0]);
}

test "each fate breaks the golem apart in its own order, every heap low and inside its bounds" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var firsts = std.EnumSet(Shard){};
    for (0..16) |fate| {
        var foe = golemAt(.recover, .sweep, 0.5);
        foe.fate = @intCast(fate);
        var first: ?Shard = null;
        for (0..12) |i| {
            foe.slain = foe.corpseLife() * @as(f32, @floatFromInt(i)) / 11;
            const pose = of(foe, 1.3);
            const box = pose.bounds();
            for (vertices(pose, &mesh)) |vertex| try std.testing.expect(box.contains(vertex.p) and vertex.p.y >= foe.pos.y);
            if (first == null) for (std.enums.values(Shard)) |s| {
                if (Crumble.of(&pose, s) != null and (first == null or pose.scatter.getPtrConst(s).start < pose.scatter.getPtrConst(first.?).start)) first = s;
            };
            if (foe.slain.? >= crumble_time) {
                var highest: f32 = 0;
                for (mesh.vertices.items) |vertex| highest = @max(highest, vertex.p.y - foe.pos.y);
                try std.testing.expect(highest < heap_limit);
            }
        }
        firsts.insert(first.?);
    }
    try std.testing.expect(firsts.count() > 1);
}

test "the golem drives the slam forward during the leap and down through contact" {
    const slam = foes.golem_blows.get(.slam);
    const commit = foes.golemCommit(.slam);
    const loaded = of(golemAt(.windup, .slam, commit - 0.1), 0);
    try std.testing.expect(loaded.drop > 0.18 and loaded.hop == 0);
    for ([_]f32{ -1, 1 }) |side| try std.testing.expectApproxEqAbs(ankle_y, leg(loaded, side).ankle.y, 0.001);

    for ([_]f32{ 0, 0.5, 1, 1.5 }) |start| {
        var previous = of(golemAt(.windup, .slam, commit), start + slam.tell * commit).worldFist();
        try std.testing.expect(previous.z > 0 and previous.y > height);
        var elapsed = slam.tell * commit;
        while (elapsed < slam.tell) {
            elapsed = @min(elapsed + tick, slam.tell);
            const pose = of(golemAt(.windup, .slam, elapsed / slam.tell), start + elapsed);
            const fist = pose.worldFist();
            try std.testing.expect(fist.z >= previous.z - 0.001 and fist.y <= previous.y + 0.001);
            try std.testing.expect(fist.distance(previous) < 1.15 * fist_radius);
            previous = fist;
        }
    }
}

test "the golem absorbs the slam on planted feet and lifts the fist clear on recovery" {
    const hit = of(golemAt(.recover, .slam, 0), 0);
    const low = of(golemAt(.recover, .slam, 0.065), 0.09);
    try std.testing.expect(low.shoulder().y < hit.shoulder().y - 0.1);
    for ([_]f32{ -1, 1 }) |side| try std.testing.expect(leg(low, side).ankle.distance(leg(hit, side).ankle) < 0.001);
    for (0..41) |i| {
        const u = calc.number(i) / 100;
        const p = of(golemAt(.recover, .slam, u), u * foes.golem_blows.get(.slam).recover);
        try std.testing.expect(p.worldFist().distance(hit.worldFist()) < 0.001);
    }
    const pull = of(golemAt(.recover, .slam, 0.7), 1);
    try std.testing.expect(pull.fist().y > knuckle + 0.2 and pull.fist().x < -stance_x);
}

test "the slam's fist comes down on the ground at the far end of its lane" {
    const slam = foes.golem_blows.get(.slam);
    const pose = of(golemAt(.windup, .slam, 1), 0);
    const fist = pose.world(pose.fist());
    const airborne = of(golemAt(.windup, .slam, foes.golemCommit(.slam)), 0);
    try std.testing.expect(airborne.hop * scale > 0.23 and pose.hop < 0.001);
    try std.testing.expectApproxEqAbs(fist_radius, fist.y, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 0), fist.x, 0.001);
    try std.testing.expectApproxEqAbs(fistReach(slam.reach), fist.z, 0.001);
    const raised = of(golemAt(.windup, .slam, 0.8), 0);
    try std.testing.expect(raised.world(raised.fist()).y > 4);
    const dragged = of(golemAt(.recover, .slam, 0.3), 0);
    try std.testing.expectApproxEqAbs(fist.z, dragged.world(dragged.fist()).z, 0.001);
}

test "the slam hits along the posed arm and kicks up dust even on a miss" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = golemAt(.recover, .slam, 0);
    foe.pos = v(2, 0, -1);
    for ([_]V{ v(0, 0, 1), v(1, 0, 0) }) |facing| {
        foe.face = facing;
        const pose = of(foe, 1.2);
        const arm = pillarShape(pose);
        var fx = @import("fx.zig").Effects{};
        const impact = slamImpact(foe, 1.2, &fx, area);
        for (arm.points) |point| try std.testing.expect(impact.touches(pose.world(point), arena.actor_radius));
        try std.testing.expect(impact.touches(pose.world(pose.fist()), arena.actor_radius));
        try std.testing.expect(!impact.touches(along(foe.pos, facing, -2), arena.actor_radius));
        const large_radius = foe.tune().girth;
        const fringe = along(pose.worldFist(), facing, fist_radius + slam_margin + (large_radius + arena.actor_radius) / 2);
        try std.testing.expect(!impact.touches(fringe, arena.actor_radius));
        try std.testing.expect(impact.touches(fringe, large_radius));
        try std.testing.expectEqual(@as(usize, 1), fx.next_stain);
        try std.testing.expectEqual(.slam, fx.stains[0].mark);
        var dust: usize = 0;
        var splash: usize = 0;
        for (fx.particles[0..fx.next_particle]) |piece| {
            try std.testing.expect(piece.life > 0);
            dust += @intFromBool(piece.kind == .dust);
            splash += @intFromBool(piece.kind == .mud);
        }
        try std.testing.expect(dust >= 120 and splash > 0 and dust + splash == fx.next_particle);
    }
}

test "slam samples the dry bank and the submerged fist on a shore" {
    var yard = @import("world.zig").World{};
    defer yard.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    var foe = golemAt(.recover, .slam, 0);
    foe.face = v(0, 0, 1);
    const fist = of(foe, 0).worldFist();
    for (std.enums.values(arena.terrain.WaterKind)) |kind| {
        var cells = arena.terrain.Window.around(fist.x, fist.z, 1, 1).cells();
        while (cells.next()) |cell| yard.terrain.water.put(cell, kind.storeShallow());
        try area.load(&yard);
        var effects = @import("fx.zig").Effects{};
        const impact = slamImpact(foe, 0, &effects, area);
        try std.testing.expectEqual(fist, impact.pose.worldFist());
        try std.testing.expectEqual(@as(usize, 0), effects.next_stain);
        var dry = false;
        var wet = false;
        for (effects.particles[0..effects.next_particle]) |piece| {
            if (piece.kind == .dust) {
                dry = true;
            } else {
                if (kind == .clear) {
                    try std.testing.expectEqual(.splash, piece.kind);
                } else try std.testing.expectEqual(kind, @import("fx.zig").Effects.dyedLiquid(piece.kind).?);
                if (calc.distXZ(fist, piece.source) < 0.01) wet = true;
            }
        }
        try std.testing.expect(dry and wet);
    }
}

test "a slam on a landed bridge raises its dust from the deck" {
    const area = try @import("game_fixture.zig").landedBridge();
    defer area.destroy();
    const span = &area.loaded_layout.bridges.slice()[0];
    span.half_width = 3;
    var foe = golemAt(.recover, .slam, 0);
    foe.pos = span.deck(0, 0.3);
    const along_span = span.tip.subtract(span.root);
    foe.face = calc.directionOrFacing(along_span, along_span);
    var fx = @import("fx.zig").Effects{};
    _ = slamImpact(foe, 1.2, &fx, area);
    for (fx.particles[0..fx.next_particle]) |piece| {
        if (piece.kind == .dust) try std.testing.expect(piece.pos.y > foe.pos.y - arena.terrain.climb);
    }
}

test "the sweep carries the fist along its reach's circle at torso height from one edge to the other" {
    const hold = foes.golemCommit(.sweep);
    for ([_]bool{ false, true }) |reverse| {
        for (0..41) |i| {
            const t = std.math.lerp(hold - 0.1, 1, @as(f32, @floatFromInt(i)) / 40);
            var foe = golemAt(.windup, .sweep, t);
            foe.return_sweep = reverse;
            const fist = of(foe, 0).worldFist();
            try std.testing.expectApproxEqAbs(sweep_radius, calc.lengthXZ(fist), 0.001);
            try std.testing.expectApproxEqAbs(torso_y, fist.y, 0.001);
            try std.testing.expectApproxEqAbs(sweepAngle(reverse, calc.plunge(t, hold)), -calc.yawOf(fist), 0.001);
        }
        var foe = golemAt(.recover, .sweep, 0);
        foe.return_sweep = reverse;
        try std.testing.expectApproxEqAbs(sweepAngle(reverse, 1), -calc.yawOf(of(foe, 0).worldFist()), 0.001);
    }
}

test "the swinging arm strikes out to the reach across its wedge, only where it has passed" {
    const b = foes.golem_blows.get(.sweep);
    const hold = foes.golemCommit(.sweep);
    try std.testing.expectApproxEqAbs(contact, sweep_radius * @sin(std.math.acos(b.zone.sweep) - sweep_edge), 0.0001);
    for ([_]bool{ false, true }) |reverse| {
        var foe = golemAt(.windup, .sweep, 1);
        foe.return_sweep = reverse;
        var a: f32 = -sweep_edge;
        while (a <= sweep_edge) : (a += 0.05) {
            const out = calc.frame(-a, 0).forward;
            try std.testing.expect(sweepContact(foe, 0, 0, vm.vector3Scale(out, b.reach - 0.01)));
            try std.testing.expect(!sweepContact(foe, 0, 0, vm.vector3Scale(out, b.reach + 0.01)));
        }
        var halfway = golemAt(.windup, .sweep, std.math.lerp(hold, 1, @sqrt(0.5)));
        halfway.return_sweep = reverse;
        for ([_]f32{ 0, 1 }, [_]bool{ true, false }) |end, passed| {
            const at = vm.vector3Scale(calc.frame(-sweepAngle(reverse, end), 0).forward, b.reach - 0.01);
            try std.testing.expectEqual(passed, sweepContact(halfway, 0, 0, at));
        }
    }
}

test "the sweeping forearm clears the torso through both passes" {
    for ([_]bool{ false, true }) |reverse| {
        for (0..41) |i| {
            const t = std.math.lerp(foes.golemCommit(.sweep), 1, @as(f32, @floatFromInt(i)) / 40);
            var foe = golemAt(.windup, .sweep, t);
            foe.return_sweep = reverse;
            const pose = of(foe, t * foe.attack().tell);
            const arm = pillarShape(pose);
            for (arm.points[3..], arm.radii[3..]) |point, radius| {
                const center = pose.torso(v(0, point.y, 0));
                try std.testing.expect(calc.distXZ(point, center) > 0.6 + radius);
            }
        }
    }
}

test "the pillar's palm moves smoothly as the arm rises past vertical" {
    const below = Pose{ .pos = v(0, 0, 0), .swing = 0.4, .rise = std.math.pi / 2.0 - 0.001 };
    var above = below;
    above.rise = std.math.pi / 2.0 + 0.001;
    try std.testing.expect(vm.vector3Distance(pillarShape(below).palm, pillarShape(above).palm) < 0.01);
}

test "the golem's jaw hangs open, grits through a blow and drops agape with the eye shut when hit" {
    const rest = of(foes.Foe.spawn(.golem, v(0, 0, 0)), 0);
    try std.testing.expect(rest.grit == 0 and rest.wince == 0 and rest.gape() > 0);
    for (std.enums.values(Blow)) |blow| {
        try std.testing.expectEqual(@as(f32, 1), of(golemAt(.windup, blow, foes.golemCommit(blow)), 0).grit);
        try std.testing.expectEqual(@as(f32, 1), of(golemAt(.recover, blow, 0), 0).grit);
        try std.testing.expectEqual(@as(f32, 0), of(golemAt(.recover, blow, 1), 0).grit);
    }
    var foe = foes.Foe.spawn(.golem, calc.zero);
    foe.state = .chase;
    foe.staggerFromHit(foe.max_hp);
    try std.testing.expectEqual(0, of(foe, 0).wince);
    foe.timer -= 4 * @import("sim_time.zig").tick;
    const hit = of(foe, 0);
    foe.timer = 0;
    try std.testing.expectEqual(0, of(foe, 0).wince);
    try std.testing.expectEqual(@as(f32, 1), hit.wince);
    const open = mouthOf(rest);
    const agape = mouthOf(hit);
    try std.testing.expect(agape.lower[3].y < open.lower[3].y - 0.1);
    try std.testing.expectEqual(open.upper, agape.upper);
    try std.testing.expect(2 * fang_share > 1);
    const shut = paper.lid(eye_sides, v(0, 0, 0), v(1, 0, 0), v(0, 1, 0), eye_width, eye_depth, 1);
    try std.testing.expectEqual(paper.section(eye_sides, v(0, 0, 0), v(1, 0, 0), v(0, 1, 0), eye_width, eye_depth), shut.edge);
    for (paper.lid(eye_sides, v(0, 0, 0), v(1, 0, 0), v(0, 1, 0), eye_width, eye_depth, 0).edge) |point| try std.testing.expectEqual(eye_depth, point.y);
}
