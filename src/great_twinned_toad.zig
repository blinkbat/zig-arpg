const std = @import("std");
const calc = @import("calc.zig");
const lerp = std.math.lerp;
const ease = calc.ease;
const paper = @import("paper.zig");
const terrain = @import("terrain.zig");
const model = @import("creature_figure.zig");
const wardrobe = @import("wardrobe.zig");
const generation = @import("generation.zig");
const Recipe = generation.GreatTwinnedToad;
const Part = wardrobe.Part;
const V = @import("raylib").Vector3;
const v = V.init;
const Figure = model.Figure;
const up = v(0, 1, 0);
const forward = v(0, 0, 1);
const skin = Part.toad_skin.pigment();
const deep = 0x164f55;
const fold = 0x103c43;
const tongue_tip = 0xe36980;
const lip = Part.toad_lips.pigment();
const belly = Part.toad_belly.pigment();
const throat = Part.toad_mouth.pigment();
const pupil = Part.toad_pupils.pigment();
const pad = Part.toad_pads.pigment();
pub const scale = 0.58;
const jump_lift = 5.36 * scale;

const Motion = enum(u8) { breathe = 1, twitch, pair, single, pair_lid, single_lid, pair_drop, single_drop, held_pair_drop, held_single_drop, pair_eye, single_eye, held_eye };
const motion_kinds = 16;
const motion_phases = 16;
pub const size_steps = 32;

comptime {
    for (std.enums.values(Motion)) |kind| {
        std.debug.assert(@intFromEnum(kind) < motion_kinds);
        const name = @tagName(kind);
        if (std.mem.indexOf(u8, name, "pair") != null) std.debug.assert(@intFromEnum(kind) % 2 == 1);
        if (std.mem.indexOf(u8, name, "single") != null) std.debug.assert(@intFromEnum(kind) % 2 == 0);
    }
}

const breath_rate = 2.32;
const breath_lift = 0.042;
const nod_lift = 0.032;
const gulp_lift = 0.044;
const drop_dip = 0.12;
const head_dip = breath_lift + nod_lift;
const head_travel = head_dip + gulp_lift + 0.002;
const render_target = @import("render_target.zig");
pub const motion_glsl = render_target.glslEnum(Motion, "toad") ++
    std.fmt.comptimePrint("const int toadKinds = {d};\nconst float toadSizeSteps = {d}.0;\n", .{ motion_kinds, size_steps }) ++
    "const float toadBreathRate = " ++ render_target.glslFloat(breath_rate) ++
    ", toadBreathLift = " ++ render_target.glslFloat(breath_lift) ++
    ", toadNodLift = " ++ render_target.glslFloat(nod_lift) ++
    ", toadGulpLift = " ++ render_target.glslFloat(gulp_lift) ++
    ", toadDropDip = " ++ render_target.glslFloat(drop_dip) ++ ";\n" ++
    @embedFile("toad_motion.glsl");

const foliage = @import("foliage.zig");

pub fn scaledArm(motion: f32, size: f32) f32 {
    return @ceil(motion) - size / size_steps;
}

pub fn travel(vertex: *const paper.Vertex) f32 {
    const size = (@ceil(vertex.arm) - vertex.arm) * size_steps;
    return head_travel * size + foliage.unpackStem(vertex.stem).length();
}

fn downward(vertex: *const paper.Vertex) f32 {
    if (vertex.arm >= 0) return 0;
    const code: u32 = @intFromFloat(-vertex.arm);
    const kind: Motion = @enumFromInt(code % motion_kinds);
    const dy = @abs(vertex.stem[1]);
    const size = (@ceil(vertex.arm) - vertex.arm) * size_steps;
    return switch (kind) {
        .held_eye => 0,
        .breathe, .twitch => dy,
        .pair_drop, .single_drop, .held_pair_drop, .held_single_drop => blk: {
            const bob = if (kind == .pair_drop or kind == .single_drop) head_dip * size else 0;
            break :blk bob + dy + drop_dip * foliage.unpackStem(vertex.stem).length();
        },
        else => head_dip * size + dy,
    };
}

fn moving(vertex: *paper.Vertex, kind: Motion, seed: usize, delta: V) void {
    vertex.arm = -@as(f32, @floatFromInt(motion_kinds * (seed % motion_phases) + @intFromEnum(kind))) - 1.0 / @as(f32, size_steps);
    vertex.stem = foliage.packStem(delta);
}

pub const Build = struct {
    size: f32 = 1,
    seed: u64 = 0,
    style: ?generation.Style = null,
    lean: f32 = 0,
    direction: f32 = 0,
};

pub const Move = enum(u8) { lash, slam, slaps, topple, flies, second_slam };
pub const snap = 0.78;
pub const lash_time = 0.78;
pub const lash_hold = 0.48;
pub const wriggle_damage = 45;
pub const launch = 0.36;
pub const commit = 0.64;
pub const second_commit = 0.78;
pub const leap_speed = 19;
pub const second_leap_speed = 25;
pub const dive = 0.855;
pub const reach = 5.6;
pub const min_lash_extension = 1.8;
pub const slam_radius = 1.78;
pub const tip_back = 0.39;
pub const topple_step = 1.55;
const belly_pivot = 1.72;

pub const Thrash = struct {
    side: f32,
    peak: f32,

    pub const beats = [_]Thrash{ .{ .side = 1, .peak = 0.18 }, .{ .side = -1, .peak = 0.345 }, .{ .side = 1, .peak = 0.51 } };
    pub const damage = 35;
    pub const radius = 0.62;

    pub fn end(beat: Thrash) f32 {
        return beat.peak + 0.07;
    }

    fn paddle(t: f32) f32 {
        for (beats) |beat| {
            const raised = calc.window(t, beat.peak - 0.09, beat.peak - 0.015, beat.peak, beat.end());
            if (raised > 0) return raised * beat.side;
        }
        return 0;
    }

    fn outward(t: f32) f32 {
        for (beats) |beat| {
            const push = calc.window(t, beat.peak, beat.peak + 0.044, beat.end(), beat.end() + 0.06);
            if (push > 0) return push * beat.side;
        }
        return 0;
    }
};

pub const Slap = struct {
    side: f32,
    end: f32,

    pub const duration = 0.135;
    pub const radius = 0.235;
    pub const beats = [_]Slap{
        .{ .side = -1, .end = 0.44 },
        .{ .side = 1, .end = 0.72 },
        .{ .side = -1, .end = 1 },
    };

    pub fn at(t: f32) Slap {
        for (beats) |beat| if (t < beat.end + 0.12) return beat;
        return beats[beats.len - 1];
    }

    pub fn start(beat: Slap) f32 {
        return beat.end - duration;
    }
};

pub const Swarm = struct {
    pub const duration = 4.55;
    pub const release = 0.78 / duration;
    pub const flight_fraction = 0.12;
    pub const pulses = 28;
    pub const full_range = 8.2;
    pub const range = 11.4;
    pub const fade_start = 0.68;
    pub const turn_rate = 0.45;
    pub const vanish = 0.32;
    const fade_end = 1 - flight_fraction;

    pub const Cut = struct { t: f32, age: f32 = 0 };

    pub fn density(t: f32, distance: f32) f32 {
        const emitted = t - flight_fraction * calc.ramp(distance, 0, range);
        const flow = calc.window(emitted, release, release + 0.025, fade_start, fade_end);
        return flow * (1 - ease(distance, full_range, range));
    }

    pub fn damage(t: f32, distance: f32, full: u16) u16 {
        const strength = density(t, distance);
        if (strength <= 0.2) return 0;
        return @intFromFloat(@round(strength * @as(f32, @floatFromInt(full))));
    }

    pub fn width(distance: f32) f32 {
        return 0.69 + distance * 0.185;
    }
};

pub fn tongueLength(recipe: Recipe) f32 {
    return amount(recipe.tongues, 0.16);
}

pub fn leapHeight(t: f32) f32 {
    const rise = 1 - calc.ramp(t, launch, 0.72);
    return jump_lift * (1 - rise * rise) * (1 - calc.plunge(t, dive));
}

pub const Aim = struct {
    distance: f32,
    offsets: [2]V,

    pub fn roll(random: std.Random, distance: f32) Aim {
        const accurate = @intFromBool(random.boolean());
        var aim = Aim{ .distance = distance, .offsets = undefined };
        for (&aim.offsets, 0..) |*offset, i| {
            const radius = if (i == accurate) calc.between(random, 0.08, 0.83) else calc.between(random, 0.92, 1.66);
            offset.* = calc.randomHeading(random).scale(radius);
        }
        return aim;
    }
};

pub const hop_start = 0.19;
pub const hop_end = 0.79;

pub const Scuttle = struct {
    pub const turn_rate = 3.1;
    const step_time = 0.125;

    phase: f32 = 0,
    rate: f32 = 0,

    pub fn advance(sc: *Scuttle, rate: f32, dt: f32) void {
        const change = turn_rate * dt / 0.06;
        sc.rate = calc.approach(sc.rate, if (@abs(rate) < 0.05) 0 else rate, change, change);
        sc.phase = if (sc.rate == 0) 0 else @mod(sc.phase + dt / step_time, 2);
    }

    pub fn apply(sc: Scuttle, a: *Action) void {
        if (sc.rate == 0) return;
        const side: f32 = if (sc.phase < 1) 1 else -1;
        const t = sc.phase - @floor(sc.phase);
        a.step_yaw = side * (t - 0.5) * step_time * sc.rate;
        a.scuttle = @abs(sc.rate) / turn_rate;
        a.step_lift = side * a.scuttle * calc.window(t, 0, 0.46, 0.54, 1);
    }
};

pub const settle_time: f32 = 2.98;
pub const swipe_tint: u24 = 0xff987d;

const Loss = struct {
    buckle: f32 = 0,
    heave: f32 = 0,
    look: f32 = 0,
    fall: f32 = 0,
    twitch: f32 = 0,
    breath: f32 = 0,
    spill: f32 = 0,

    fn at(t: f32) Loss {
        return .{
            .buckle = ease(t, 0.14, 0.57),
            .heave = calc.window(t, 0.62, 1.15, 1.24, 1.83),
            .look = ease(t, 0.78, 1.42) - 0.38 * ease(t, 1.89, 2.36),
            .fall = ease(t, 1.77, 2.23),
            .twitch = calc.window(t, 2.57, 2.65, 2.67, settle_time),
            .breath = ease(t, 0, 0.24) * (1 - ease(t, 1.57, 2.07)),
            .spill = ease(t, 1.73, 2.41),
        };
    }
};

pub const Action = struct {
    scuttle: f32 = 0,
    step_yaw: f32 = 0,
    step_lift: f32 = 0,
    squat: f32 = 1,
    bounce: f32 = 0,
    pitch: f32 = 0,
    kick: f32 = 0,
    fold_up: f32 = 0,
    brace: f32 = 0,
    catch_weight: f32 = 0,
    plant: f32 = 0,
    surge: f32 = 0,
    clearance: f32 = 0,
    reach_out: f32 = 0,
    nod: f32 = 0,
    air: f32 = 0,
    lean: f32 = 0,
    gape: f32 = 0,
    stretch: f32 = 0,
    ripple: f32 = 0,
    wriggle: f32 = 0,
    blink: f32 = 0,
    brace_spit: f32 = 0,
    flare: f32 = 0,
    sleep: f32 = 0,
    idle: f32 = 0,
    slapping: ?f32 = null,
    swat_weight: f32 = 1,
    tipping: f32 = 0,
    rolling: f32 = 0,
    flail: f32 = 0,
    splay: f32 = 0,
    tuck: f32 = 0,
    paddle: f32 = 0,
    thrash: f32 = 0,
    twist: f32 = 0,
    spitting: bool = false,
    loss: Loss = .{},

    pub fn slain(held: Action, age: f32, fate: u32) Action {
        if (age <= 0) return held;
        const tipped = held.tipping > std.math.pi / 2.0;
        const delay: f32 = if (tipped) 0.39 else 0;
        const t = @min(settle_time, @max(0, age - delay) * (1 + 0.065 * calc.scatter(fate)));
        const l = Loss.at(t);
        const strain = @sin(t * 31) * l.heave;
        const thud = calc.window(t, 2.1, 2.22, 2.24, 2.48);
        const end: Action = .{
            .loss = l,
            .squat = 1 - 0.34 * l.buckle + 0.16 * l.heave + 0.019 * strain - 0.19 * l.fall - 0.06 * thud,
            .lean = 0.33 * l.buckle + 0.16 * l.fall,
            .nod = 0.21 * l.heave + 0.055 * strain,
            .brace_spit = 0.6 * l.buckle + 0.4 * l.fall,
            .tipping = if (tipped) std.math.pi else 0,
            .rolling = if (tipped) std.math.pi else 0,
        };
        const release = ease(age, 0, delay + 0.32);
        if (release == 1) return end;
        var out = end;
        inline for (@typeInfo(Action).@"struct".fields) |field| {
            if (field.type == f32) @field(out, field.name) = lerp(@field(held, field.name), @field(end, field.name), release);
        }
        out.slapping = held.slapping;
        out.swat_weight = if (held.slapping != null) 1 - release else 1;
        out.spitting = held.spitting;
        out.idle = 0;
        return out;
    }

    fn onBack(a: Action, lateral: f32, height: f32, along: f32) V {
        const level = calc.Rotation.of(-a.rolling).rollAbout(v(lateral, height, along), 0);
        return calc.Rotation.of(a.tipping).pitchAbout(level, 0).add(up.scale(belly_pivot));
    }

    fn spine(a: Action) paper.Frame {
        const pitch = calc.Rotation.of(-a.pitch);
        const y = pitch.pitchAbout(up, 0).scale(a.squat);
        const list = 0.28 * a.loss.buckle - 0.18 * a.loss.heave + 0.11 * a.loss.fall;
        const turn = if (a.twist == 0) calc.Rotation{} else calc.Rotation.of(a.twist);
        const z = pitch.pitchAbout(forward, 0).scale(1 + 0.13 * a.air);
        const x = v(1.25 - 0.25 * a.squat, 0, 0);
        return .{
            .origin = up.scale(a.squat).subtract(y).scale(1.65).add(v(0, 0.38 * a.air + 0.98 * @max(0, a.pitch), a.surge)),
            .x = if (a.twist == 0) x else turn.yaw(x),
            .y = y.add(v(list, 0, 0)),
            .z = if (a.twist == 0) z else turn.yaw(z),
        };
    }

    fn breathing(a: Action) f32 {
        const upturned = 1 - @cos(a.tipping) * @cos(a.rolling);
        const strain = @max(@abs(a.squat - 1), a.gape, a.air, upturned);
        return @max(1 - calc.ramp(strain, 0, 0.06), @min(1, a.sleep / 0.44));
    }

    fn still(recipe: Recipe) Action {
        return switch (recipe.pose) {
            .rest => .{},
            .lash => .{ .gape = 1, .stretch = 1, .lean = 0.44 },
            .jump => .attack(.slam, 0.61, 0),
            .crouch => .{ .squat = 0.71 },
            .land => .{ .squat = 0.61, .lean = 0.61 },
        };
    }

    pub fn hop(t: f32) Action {
        const u = calc.ramp(t, hop_start, hop_end);
        const arc = calc.parabola(u);
        const load = calc.window(t, 0, 0.12, 0.13, 0.26);
        const air = calc.window(t, 0.16, 0.33, 0.69, 0.88);
        const push = calc.window(t, 0.14, 0.29, 0.29, 0.47);
        const catch_hands = calc.window(t, 0.41, 0.67, 0.76, 1);
        const settle = calc.window(t, 0.69, 0.84, 0.84, 1);
        return .{
            .bounce = 0.88 * arc,
            .clearance = 0.88 * arc / scale,
            .squat = 1 - 0.24 * load + 0.06 * push - 0.22 * settle,
            .air = air,
            .pitch = 0.15 * push - 0.49 * air * ease(t, 0.28, 0.62),
            .lean = -0.19 * load + 0.22 * settle,
            .surge = 0.28 * push + 0.34 * settle,
            .kick = 0.70 * calc.window(t, 0.18, 0.37, 0.39, 0.66),
            .fold_up = calc.window(t, 0.46, 0.68, 0.75, 0.88),
            .brace = catch_hands,
            .plant = settle,
            .nod = 0.16 * @sin(std.math.tau * t),
        };
    }

    pub fn attack(move: Move, t: f32, recovery: f32) Action {
        switch (move) {
            .lash => {
                const pull = calc.window(t, 0, 0.61, snap, 0.94);
                const shoot = calc.ramp(t, snap, 1);
                const reel = ease(recovery, 0.045, 0.43);
                const bounce = calc.window(recovery, 0.42, 0.51, 0.51, 0.65);
                const drive = (1 - (1 - shoot) * (1 - shoot)) * (1 - reel);
                return .{
                    .squat = 1 - 0.19 * pull + 0.045 * drive - 0.11 * bounce,
                    .surge = -0.38 * pull + 0.69 * drive - 0.23 * bounce,
                    .plant = drive,
                    .lean = -0.32 * pull + 0.51 * drive - 0.17 * bounce,
                    .nod = 0.14 * pull - 0.13 * drive + 0.1 * bounce,
                    .reach_out = 0.36 * pull + 0.11 * bounce,
                    .gape = ease(t, 0.08, 0.62) * (1 - ease(recovery, 0.48, 0.84)),
                    .stretch = drive + 0.12 * bounce,
                    .ripple = recovery,
                    .blink = calc.window(t, 0.05, 0.13, 0.2, 0.29) + calc.window(t, 0.34, 0.43, 0.51, 0.61),
                    .wriggle = calc.ramp(t, 1, 1 + lash_hold / lash_time),
                    .flare = ease(t, 0.15, 0.64) * (1 - ease(recovery, 0, 0.27)),
                };
            },
            .slaps => {
                const time = t + recovery * 0.58;
                var twist: f32 = 0;
                var drive: f32 = 0;
                for (Slap.beats) |beat| {
                    const wind = calc.window(time, beat.start() - 0.15, beat.start(), beat.start(), beat.end - 0.045);
                    const hit = calc.window(time, beat.start(), beat.end - 0.025, beat.end, beat.end + 0.14);
                    twist += beat.side * (0.19 * wind - 0.29 * hit);
                    drive += hit;
                }
                const brace = ease(t, 0, 0.25) * (1 - ease(recovery, 0, 0.5));
                return .{
                    .slapping = time,
                    .squat = 1 - 0.08 * brace - 0.17 * drive,
                    .surge = 0.41 * drive,
                    .twist = twist,
                    .nod = -0.65 * twist,
                    .flare = 0.42 * drive,
                };
            },
            .topple => {
                const load = calc.window(t, 0, 0.26, 0.28, 0.54);
                const struggle = calc.window(recovery, 0.06, 0.13, 0.52, 0.69);
                const paddle = Thrash.paddle(recovery);
                const rock = @sin(20 * recovery) * struggle;
                const righting = ease(recovery, 0.59, 0.9);
                const fall = calc.ramp(t, tip_back, 1);
                const back = fall * fall * (1.72 - 0.72 * fall);
                const hit = ease(t, 0.91, 1) * (1 - ease(recovery, 0.012, 0.073));
                const catch_hands = calc.window(recovery, 0.81, 0.9, 0.91, 1);
                return .{
                    .squat = 1 - 0.25 * load - 0.18 * hit - 0.23 * catch_hands,
                    .tipping = lerp(2.46 * back + 0.16 * hit + 0.13 * rock, std.math.pi, righting),
                    .rolling = std.math.pi * righting + 0.29 * rock - 0.34 * calc.window(recovery, 0.49, 0.59, 0.59, 0.71),
                    .flail = ease(t, tip_back, 0.79) * (1 - ease(recovery, 0.76, 0.91)),
                    .splay = ease(t, 0.76, 1) * (1 - ease(recovery, 0.58, 0.69)),
                    .tuck = calc.window(recovery, 0.52, 0.68, 0.78, 0.88),
                    .paddle = paddle,
                    .thrash = Thrash.outward(recovery),
                    .reach_out = 0.39 * load,
                    .lean = -0.28 * load,
                    .nod = -0.22 * load + 0.17 * paddle + 0.16 * hit,
                    .flare = 0.48 * load,
                };
            },
            .flies => {
                const inhale = calc.window(t, 0, 0.11, 0.12, Swarm.release);
                const blowing = calc.window(t, 0.13, Swarm.release, Swarm.fade_start, Swarm.fade_end);
                const spent = ease(t, Swarm.fade_end, 1) * (1 - ease(recovery, 0.7, 1));
                const breath = calc.window(recovery, 0.08, 0.26, 0.26, 0.45) + calc.window(recovery, 0.46, 0.65, 0.65, 0.84);
                return .{
                    .spitting = true,
                    .squat = 1 + 0.12 * inhale - 0.29 * blowing - 0.34 * spent + 0.09 * breath,
                    .brace_spit = blowing,
                    .lean = -0.15 * inhale + 0.38 * blowing + 0.57 * spent,
                    .nod = 0.15 * inhale + 0.04 * blowing * @sin(t * 87) - 0.21 * spent + 0.13 * breath,
                    .gape = calc.window(t, 0.04, 0.16, Swarm.fade_start, Swarm.fade_end) + 0.21 * breath,
                    .plant = blowing + 0.88 * spent,
                    .sleep = 0.68 * spent * (1 - 0.48 * breath),
                    .flare = inhale,
                };
            },
            .slam, .second_slam => {
                const coil = calc.window(t, 0, 0.295, 0.3, 0.425);
                const flight = calc.window(t, 0.31, 0.47, 0.943, 1);
                const push = calc.window(t, 0.29, 0.42, 0.43, 0.65);
                const plunge = calc.window(t, 0.61, dive, 0.935, 1);
                const hands = ease(t, 0.62, 0.92) * (1 - ease(recovery, 0, 0.34));
                const impact = ease(t, 0.93, 1) * (1 - ease(recovery, 0.06, 0.62));
                const rebound = calc.window(recovery, 0, 0.15, 0.15, 0.31);
                const sag = calc.window(recovery, 0.19, 0.39, 0.43, 0.74);
                const shake = @sin(18 * recovery) * calc.window(recovery, 0.13, 0.28, 0.43, 0.96);
                return .{
                    .squat = 1 - 0.33 * coil + 0.12 * calc.window(t, 0.34, 0.425, 0.425, 0.61) - 0.41 * impact + 0.16 * rebound + 0.043 * shake,
                    .air = flight,
                    .clearance = leapHeight(t) / scale,
                    .pitch = 0.21 * push - 0.33 * flight * ease(t, 0.42, 0.63) - 0.39 * plunge,
                    .kick = 0.81 * calc.window(t, 0.35, 0.51, 0.56, 0.87),
                    .fold_up = ease(t, 0.67, 0.9) * (1 - ease(recovery, 0, 0.115)),
                    .brace = hands,
                    .catch_weight = calc.window(recovery, 0.04, 0.22, 0.26, 0.56),
                    .plant = impact,
                    .surge = -0.24 * coil + 0.48 * push + 0.4 * impact - 0.24 * rebound,
                    .reach_out = 0.26 * rebound + 0.19 * shake,
                    .nod = 0.14 * coil - 0.23 * plunge + 0.15 * rebound + 0.13 * shake - 0.32 * sag,
                    .sleep = 0.44 * sag,
                    .lean = -0.19 * coil - 0.09 * flight + 0.61 * impact,
                    .flare = ease(t, 0.39, 0.77) * (1 - ease(recovery, 0, 0.15)),
                };
            },
        }
    }
};

const Head = struct {
    frame: paper.Frame,
    pitch: f32,

    fn lips(h: Head) V {
        return h.frame.point(v(0, -0.76, 1.6));
    }
};

fn headAt(a: Action, paired: bool, recipe: Recipe) Head {
    const l = a.loss;
    var center = if (paired) v(-1.26, 2.98 + a.nod, 0.16 + a.lean + 0.49 * a.air) else v(1.22, 2.59 - 0.65 * a.nod, 0.83 + a.lean + 0.47 * a.air);
    var yaw = if (paired) lerp(@as(f32, -0.49), 0.16, a.gape) else lerp(@as(f32, 0.17), -0.12, a.gape);
    var pitch = (if (paired) @as(f32, 0.48) else 0.36) - 0.24 * a.gape - 0.19 * a.air + 0.65 * a.pitch - 0.32 * a.sleep + a.nod * (if (paired) @as(f32, 0.7) else -0.46);
    if (paired) {
        center = center.add(v(0.52 * l.look + 0.37 * l.fall, 0.22 * l.heave - 0.67 * l.fall, 0.32 * l.look + 0.55 * l.fall));
        yaw += 1.56 * l.look;
        pitch -= 0.73 * l.look + 0.19 * l.fall;
    } else {
        center = center.add(v(0.35 * l.buckle, -1.16 * l.buckle, 0.38 * l.buckle));
        pitch -= 0.62 * l.buckle;
        yaw += 0.35 * l.buckle;
    }
    const frame = model.frameOf(center, calc.heading(yaw, 0));
    return .{ .pitch = pitch, .frame = .{
        .origin = center,
        .x = frame.x.scale(amount(recipe.heads, 0.08)),
        .y = frame.vector(v(0, @cos(pitch), -@sin(pitch))),
        .z = frame.vector(v(0, @sin(pitch), @cos(pitch))),
    } };
}

pub const Tongue = struct {
    path: [15]model.Slice,
    tip_radius: f32,

    pub fn tip(t: *const Tongue) V {
        return t.path[t.path.len - 1].at;
    }
};

pub const head_order = [_]bool{ true, false };

pub const Pose = struct {
    pos: V,
    face: V,
    recipe: Recipe = .{},
    build: Build = .{},
    fitting: wardrobe.Fitting = .{},
    action: ?Action = null,
    aim: ?Aim = null,
    ground: ?*const terrain.Ground = null,
    ground_serial: u64 = 0,

    fn floorHeight(p: Pose) f32 {
        const a = p.action orelse return p.pos.y;
        return p.pos.y + (a.bounce - a.clearance * scale) * p.build.size;
    }

    pub fn onGround(p: Pose, ground: *const terrain.Ground) Pose {
        var seated = p;
        seated.pos.y += @max(0, ground.top(p.pos.x, p.pos.z) - p.floorHeight());
        if (!ground.flat) {
            seated.ground = ground;
            seated.ground_serial = ground.serial;
        }
        return seated;
    }

    fn needsFit(p: *const Pose, floor: f32) bool {
        const ground = p.ground orelse return false;
        const box = p.bounds();
        const reach_xz = box.radius + terrain.cell;
        var cells = terrain.Window.around(box.center.x, box.center.z, reach_xz, reach_xz).cells();
        while (cells.next()) |index| {
            const cell = ground.cells.ref(index);
            if (cell.upperBound() > floor or (cell.wet and cell.water > floor)) return true;
        }
        return false;
    }

    pub fn fitPoint(p: *const Pose, at: V, margin: f32) V {
        const ground = p.ground orelse return at;
        const floor = p.floorHeight();
        const sample = ground.sample(at.x, at.z) orelse return at;
        const rise = sample.top() - floor;
        if (rise <= 0) return at;
        const height = at.y - margin - floor;
        if (sample.k.sloped() or rise < terrain.step * 0.8) {
            const flex = 1.4 * p.build.size;
            return at.add(up.scale(rise * @max(0, 1 - height / (rise + flex))));
        }
        if (height >= rise) return at;
        var inside = v(p.pos.x, at.y, p.pos.z);
        var outside = at;
        for (0..8) |_| {
            const mid = inside.lerp(outside, 0.5);
            if (ground.top(mid.x, mid.z) + margin <= mid.y) inside = mid else outside = mid;
        }
        return inside;
    }

    fn rootFrame(p: Pose, a: Action) paper.Frame {
        const lean = @import("trunks.zig").Lean.degrees(if (p.action == null) p.build.lean else 0, p.build.direction);
        const s = scale * p.build.size;
        const base = model.frameOf(p.pos, p.face);
        const rise = a.bounce * p.build.size;
        const frame = paper.Frame{
            .origin = if (p.action == null and p.recipe.pose == .jump) p.pos.add(up.scale(jump_lift * p.build.size)) else p.pos.add(up.scale(rise)),
            .x = lean.apply(base.x.scale(s)),
            .y = lean.apply(base.y.scale(s)),
            .z = lean.apply(base.z.scale(s)),
        };
        if (a.tipping == 0 and a.rolling == 0) return frame;
        const pitch = calc.Rotation.of(-a.tipping);
        const roll = calc.Rotation.of(a.rolling);
        const side = paper.Frame{ .x = v(roll.c, roll.s, 0), .y = v(-roll.s, roll.c, 0), .z = forward };
        var turned = frame.nested(side).nested(.{ .x = v(1, 0, 0), .y = pitch.pitchAbout(up, 0), .z = pitch.pitchAbout(forward, 0) });
        turned.origin = frame.origin.add(frame.y.subtract(turned.y).scale(belly_pivot)).subtract(frame.x.scale(0.52 * roll.s));
        return turned;
    }

    fn body(p: Pose, a: Action) paper.Frame {
        return p.rootFrame(a).nested(a.spine());
    }

    pub fn bounds(p: Pose) paper.Bounds {
        const a = p.action orelse Action.still(p.recipe);
        if (a.tipping != 0 or a.loss.buckle > 0) return .{
            .center = p.pos.add(up.scale(2.5 * scale * p.build.size)),
            .radius = (8 + 0.8 * @abs(a.thrash)) * scale * p.build.size,
        };
        const center = p.rootFrame(a).point(v(0, 1.7, 0.5 + 3.1 * a.gape - 2 * a.kick));
        const body_radius = (6 + 2 * a.gape + 2.8 * a.kick + 1.3 * a.air) * scale;
        const lash_radius = reach * tongueLength(p.recipe) * a.stretch;
        return .{ .center = center, .radius = @max(body_radius, lash_radius) * p.build.size };
    }

    pub fn mouthPoint(p: Pose, paired: bool) V {
        const a = p.action.?;
        return p.body(a).point(headAt(a, paired, p.recipe).lips());
    }

    pub fn slapEdge(p: Pose, side: f32) [2]V {
        const a = p.action.?;
        const joints = armJoints(a, side, p.recipe);
        const frame = p.rootFrame(a);
        return .{ frame.point(joints.palm), frame.point(joints.wrist().point(fingerTip(side, fingers[1]))) };
    }

    pub fn thrashingSide(p: Pose, side: f32) [5]V {
        const a = p.action.?;
        const joints = HindLeg.pose(a, side);
        const reach_out = armJoints(a, side, p.recipe);
        const frame = p.rootFrame(a);
        return .{ frame.point(reach_out.palm), frame.point(reach_out.elbow), frame.point(joints.knee), frame.point(joints.heel), frame.point(joints.web.origin) };
    }

    pub fn tongue(p: Pose, paired: bool) Tongue {
        const a = p.action orelse Action.still(p.recipe);
        const frame = p.body(a);
        const mouth = headAt(a, paired, p.recipe);
        const side: f32 = if (paired) -1 else 1;
        const root = mouth.frame.point(v(0, -0.76, 0.95));
        const ready = mouth.frame.point(v(-side * 0.31, -0.79, 1.86));
        const length = reach * tongueLength(p.recipe);
        const stretch = a.stretch;
        const slack = 1 - stretch;
        const size = p.build.size;
        var end = v(side * 0.41, if (paired) 1.16 else 0.76, length / scale);
        if (p.aim) |aim| {
            const error_at = aim.offsets[@intFromBool(paired)];
            const min_z = (mouth.lips().z + a.surge) * scale + min_lash_extension;
            const max_x = @min(0.75 * length, @sqrt(length * length - min_z * min_z));
            const x = std.math.clamp(error_at.x / size, -max_x, max_x);
            const z = @max(min_z, @min((aim.distance + error_at.z) / size, @sqrt(length * length - x * x)));
            end.x = x / scale;
            end.z = z / scale;
        }
        end.z -= a.surge;
        const tip = ready.lerp(end, stretch);
        const snap_back = calc.window(a.ripple, 0, 0.19, 0.35, 0.55);
        const bulb = (0.295 - 0.066 * stretch + 0.072 * snap_back) * size * a.gape;
        const wag = calc.window(a.wriggle, 0, 0.15, 0.86, 1);
        var out = Tongue{ .path = undefined, .tip_radius = bulb };
        for (&out.path, 0..) |*slice, i| {
            const u = @as(f32, @floatFromInt(i)) / (out.path.len - 1);
            const arch = calc.arch(u);
            const wave = @sin(8.7 * u - 21 * a.ripple + side * 0.54);
            const whip = arch * (0.34 * calc.arch(stretch) + 0.51 * snap_back);
            var at = root.lerp(tip, u);
            at.x += side * (whip * wave - 0.26 * arch * stretch);
            at.y += 0.24 * arch * slack + whip * @cos(7 * u - 22 * a.ripple);
            if (wag > 0) {
                const angle = 9 * u - 4 * std.math.pi * a.wriggle + side;
                at.x += 0.6 * wag * u * @sin(angle);
                at.y += 0.22 * wag * u * @cos(angle);
            }
            const radius = size * a.gape * (0.211 - 0.083 * stretch * arch + 0.046 * slack + 0.042 * whip * wave);
            slice.* = .{ .at = frame.point(at), .w = radius, .h = radius * 0.86, .shade = 0.83 + 0.21 * u };
        }
        return out;
    }
};

pub fn place(recipe: Recipe, seed: u64, sink: anytype) void {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    dress(.{ .pos = v(0, 0, 0), .face = forward, .recipe = recipe, .build = .{ .seed = seed } }, false, &mesh);
    mesh.feed(sink);
}

fn amount(choice: anytype, step: f32) f32 {
    return 1 + (@as(f32, @floatFromInt(@intFromEnum(choice))) - 1) * step;
}

pub fn dress(pose: Pose, flash: bool, mesh: *paper.Mesh) void {
    const a = pose.action orelse Action.still(pose.recipe);
    var r = pose.recipe;
    if (pose.action != null) r.pose = if (a.gape > 0) .lash else if (a.air > 0) .jump else if (a.squat != 1 or a.tipping != 0) .crouch else .rest;
    const p = Figure{
        .map = .{ .frame = pose.body(a), .seed = @as(u32, @truncate(pose.build.seed)) +% r.seed_variation, .facet_contrast = 0.42, .wear = amount(r.warts, 0.4) },
        .mesh = mesh.start(),
        .flash = flash,
        .fitting = pose.fitting,
        .band = pose.fitting.band(.toad_skin),
    };
    torso(model.framed(p, .{ .origin = v(0, 0, 0), .x = v(amount(r.build, 0.12), 0, 0), .y = up, .z = forward.scale(amount(r.build, 0.12)) }), r);
    const breath = a.breathing();
    if (breath > 0) {
        for (mesh.vertices.items) |*vertex| {
            const d = vertex.p.subtract(pose.pos);
            const t = std.math.clamp(d.y / scale, 0, 1);
            if (t == 0) continue;
            moving(vertex, .breathe, p.map.seed, v(d.x * 0.037, 0.056, d.z * 0.048).scale(t * breath));
        }
    }
    var limbs = p;
    limbs.map.frame = pose.rootFrame(a);
    for ([_]f32{ -1, 1 }) |side| {
        leg(limbs, side, r, a);
        arm(limbs, side, r, a);
    }
    for (head_order) |paired| {
        const at = headAt(a, paired, r);
        head(p, at, paired, r, a);
        if (paired and a.loss.spill > 0) fallenTongue(p, at, a.loss.spill, pose.floorHeight(), pose.build.size);
        if (a.gape > 0.001 and !a.spitting) {
            var world = p.painted(.toad_tongue);
            world.map.frame = model.frameOf(v(0, 0, 0), forward);
            const tongue = pose.tongue(paired);
            const tint = wardrobe.blendHex(Part.toad_tongue.pigment(), 0xff886f, a.flare);
            loftTongue(world, &tongue.path, tint);
            model.blob(world, .{ .center = tongue.tip(), .radii = v(1, 0.93, 1.13).scale(tongue.tip_radius), .salt = 814, .rough = 0.03, .contrast = 0.09 }, wardrobe.blendHex(tongue_tip, 0xffc080, a.flare));
        }
    }
    const sample = wardrobe.variationSample(pose.build.seed);
    const toe = pose.fitting.band(.toad_pads);
    const web = pose.fitting.band(.toad_web);
    const chest = pose.fitting.band(.toad_belly);
    var lowest = std.math.inf(f32);
    for (mesh.vertices.items) |*vertex| {
        const band: wardrobe.Band = @intCast(wardrobe.bandAt(vertex.uv.x));
        vertex.uv = wardrobe.sampledBandUV(band, sample);
        if (vertex.arm < 0) vertex.arm = scaledArm(vertex.arm, @min(pose.build.size, size_steps - 1));
        lowest = @min(lowest, vertex.p.y - downward(vertex));
        if (!flash and a.flare > 0 and a.gape == 0 and (band == toe or band == web or band == chest)) {
            const glow = a.flare * (if (band == chest) @as(f32, 0.56) else 0.9);
            vertex.c = @import("raylib").colorLerp(vertex.c, .{ .r = 255, .g = 143, .b = 64, .a = vertex.c.a }, glow);
        }
    }
    const floor = pose.floorHeight();
    const lift = (1 - a.loss.buckle) * (if (a.tipping != 0) floor - lowest else @max(0, floor - lowest));
    const fit = pose.needsFit(floor);
    if (lift == 0 and !fit and lowest >= floor) return;
    for (mesh.vertices.items) |*vertex| {
        vertex.p.y = @max(floor + downward(vertex), vertex.p.y + lift);
        if (fit) vertex.p = pose.fitPoint(vertex.p, downward(vertex));
    }
}

const Level = struct {
    y: f32,
    x: f32,
    z: f32,
    depth: f32,
    color: u24,
    sag: f32 = 0,
    crease: ?f32 = null,
    part: Part = .toad_skin,
};

fn loftTongue(p: Figure, path: []const model.Slice, color: u24) void {
    model.loft(p, path, up, 10, color, 511, 0.04);
}

fn fallenTongue(p: Figure, at: Head, spill: f32, floor: f32, size: f32) void {
    const frame = p.map.frame.nested(at.frame);
    const root = frame.point(v(0, -0.49, 1.07));
    const lip_at = frame.point(v(0, -0.59, 1.57));
    const radius = 0.17 * size * spill;
    var tongue = p.painted(.toad_tongue);
    tongue.map.frame = model.frameOf(v(0, 0, 0), forward);
    var path: [12]model.Slice = undefined;
    for (&path, 0..) |*slice, i| {
        const t = @as(f32, @floatFromInt(i)) / (path.len - 1);
        const u = t * spill;
        var point = root.lerp(lip_at, @min(1, 3 * u));
        const drop = calc.ramp(u, 0.33, 1);
        point = point.add(frame.vector(v(-0.68 * drop * drop, 0, 1.55 * drop)));
        point.y = @max(floor + radius * 0.68, point.y - 1.5 * size * drop);
        slice.* = .{ .at = point, .w = radius, .h = radius * 0.7 };
    }
    loftTongue(tongue, &path, Part.toad_tongue.pigment());
    model.blob(tongue, .{ .center = path[path.len - 1].at, .radii = v(1.26, 0.76, 1.42).scale(radius), .salt = 814 }, tongue_tip);
}

const Mouth = struct { gape: f32, paired: bool, pitch: f32, pose: @FieldType(Recipe, "pose"), breath: f32, still: bool };

fn skinOf(base: Figure, levels: []const Level, lips: ?Mouth, comptime n: usize) void {
    const mouth = lips != null;
    const gape = if (lips) |m| m.gape else 0;
    var previous: [n]V = undefined;
    for (levels, 0..) |level, row| {
        const p = base.painted(level.part);
        const center = v(0, level.y, level.z);
        var ring = paper.ring(n, center, level.x, level.depth);
        for (&ring) |*a| {
            const across = a.x / level.x;
            a.y -= level.sag * across * across;
            if (mouth) {
                const front = @max(0, (a.z - level.z) / level.depth);
                a.z += 0.33 * front * across * across;
                const lip_weight = @max(0, 1 - @abs(level.y + 0.19));
                a.y += front * lip_weight * (0.085 * @sin(4.4 * across) - 0.035 * @cos(7 * across));
                if (level.y < -0.25) {
                    const puff = lips.?.breath * ease(-level.y, 0.31, 0.87);
                    a.x *= 1 + 0.25 * puff;
                    a.y -= 0.58 * puff;
                    a.z += 0.6 * front * puff;
                    const gap = 0.115 + 0.086 * @sin(4.8 * across + 1.4);
                    a.y -= front * lerp(gap * @max(0, level.y + 1.31), 1.30, gape);
                    a.z += front * lerp(@as(f32, 0.109), 0.22, gape);
                    a.x *= 1 - 0.14 * front * gape;
                }
                a.y -= level.sag * 2.4 * front * across * across * across * across;
            }
        }
        if (row == 0) p.fan(center, &ring, level.color) else {
            for (0..n) |i| {
                const j = (i + 1) % n;
                const rear = mouth and previous[i].z + previous[j].z < 1.18;
                if (level.part == .toad_mouth and rear) {
                    base.painted(.toad_heads).quad(previous[i], ring[i], ring[j], previous[j], deep);
                } else if (level.part == .toad_mouth) {
                    const inset = v(0, 0, 0.117 + 0.203 * gape);
                    const a = previous[i].lerp(ring[i], 0.5).subtract(inset);
                    const b = previous[j].lerp(ring[j], 0.5).subtract(inset);
                    p.quad(previous[i], a, b, previous[j], wardrobe.blendHex(0x682b49, 0x71304a, gape));
                    p.quad(a, ring[i], ring[j], b, 0x462044);
                } else p.quad(previous[i], ring[i], ring[j], previous[j], paper.tintHex(level.color, p.map.worn(47 * row + i, 0.10)));
            }
            if (level.part == .toad_mouth) {
                const m = lips.?;
                const corner = if (m.paired) n / 4 + 2 else n / 4 - 2;
                slime(base.painted(.toad_lips), m, ring[corner], previous[corner]);
            }
            if (level.crease) |t| {
                const front = n / 4;
                for ([_]usize{ front - 1, front + 1 }) |edge| {
                    const lift = forward.scale(0.014);
                    const a = previous[front].lerp(ring[front], t).add(lift);
                    const b = previous[edge].lerp(ring[edge], t).add(lift);
                    const tip = previous[edge].lerp(ring[edge], t + 0.21).add(lift);
                    p.tri(a.lerp(b, 0.22), a.lerp(b, 0.42).subtract(up.scale(0.045)), a.lerp(tip, 0.82), 0xa59e7c);
                }
            }
        }
        if (row + 1 == levels.len) p.fanReversed(center, &ring, level.color);
        previous = ring;
    }
}

fn warts(base: Figure, at: V, radius: f32, along: V) void {
    const p = base.painted(.toad_warts);
    const r = 1.31 * radius * p.map.wear * p.map.worn(@intFromFloat(401 * @abs(at.y + at.x)), 0.31);
    const ripe = at.x + 0.7 * at.y > 0.52;
    paper.oval(p, at, v(r, 0.93 * r, r), if (ripe) 0x9b9552 else 0x537d61);
    if (p.map.wear < 0.8) return;
    paper.oval(p, at.add(along.scale(r * 1.73)), v(r, r, r).scale(0.65), 0x68aa8d);
    paper.oval(p, at.subtract(along.scale(r * 1.49)), v(r, r, r).scale(0.41), deep);
}

fn torso(p: Figure, recipe: Recipe) void {
    skinOf(p, &.{
        .{ .y = 0, .x = 0.85, .z = 0, .depth = 0.86, .color = belly, .part = .toad_belly },
        .{ .y = 0.22, .x = 1.44, .z = 0, .depth = 1.41, .color = belly, .part = .toad_belly },
        .{ .y = 0.76, .x = 1.82, .z = -0.12, .depth = 1.81, .color = belly, .part = .toad_belly },
        .{ .y = 1.32, .x = 1.98, .z = -0.13, .depth = 1.95, .color = belly, .sag = 0.37, .crease = 0.63, .part = .toad_belly },
        .{ .y = 1.89, .x = 1.93, .z = -0.17, .depth = 1.93, .color = 0xd2d8b3, .sag = 0.58, .crease = 0.26, .part = .toad_belly },
        .{ .y = 2.13, .x = 1.91, .z = -0.21, .depth = 1.87, .color = lip, .sag = 0.48, .part = .toad_lips },
        .{ .y = 2.71, .x = 1.83, .z = -0.26, .depth = 1.55, .color = skin, .sag = 0.24, .part = .toad_skin },
        .{ .y = 3.19, .x = 1.58, .z = -0.38, .depth = 1.16, .color = skin, .part = .toad_skin },
        .{ .y = 3.58, .x = 1.05, .z = -0.38, .depth = 0.74, .color = skin, .part = .toad_skin },
        .{ .y = 3.72, .x = 0.46, .z = -0.4, .depth = 0.37, .color = skin, .part = .toad_skin },
    }, null, 18);
    for (0..3) |i| {
        const t: f32 = @floatFromInt(i);
        const h = 3.76 - t * 0.10 - t * t * 0.063;
        const z = -0.52 - t * 0.42;
        const r = (0.19 - 0.03 * t) * amount(recipe.ridges, 0.38);
        model.loft(p.painted(.toad_warts), &.{
            .{ .at = v(-1.54, h - 0.77, z + 0.12), .w = 0.11, .h = 0.11 },
            .{ .at = v(-1.16, h - 0.28, z), .w = r, .h = r },
            .{ .at = v(-0.58, h - 0.04, z), .w = r, .h = r },
            .{ .at = v(0.12, h, z), .w = r, .h = r },
            .{ .at = v(0.81, h - 0.12, z + 0.04), .w = r, .h = r },
            .{ .at = v(1.21, h - 0.37, z + 0.18), .w = r, .h = r },
            .{ .at = v(1.5, h - 0.85, z + 0.34), .w = 0.10, .h = 0.10 },
        }, forward, 7, 0x419586, i * 7, 0.07);
    }
    warts(p, v(-0.18, 1.74, 1.781), 0.126, v(0.42, -0.85, 0.11));
    warts(p, v(0.83, 0.82, 1.51), 0.077, v(0.77, 0.5, -0.18));
    warts(p, v(0.32, 2.57, -1.84), 0.14, v(0.9, -0.38, 0.03));
    warts(p, v(-0.47, 2.92, -1.615), 0.105, v(0.98, 0.14, -0.17));
}

fn head(base: Figure, at: Head, paired: bool, recipe: Recipe, a: Action) void {
    const first = base.mesh.vertices.items.len;
    const p = model.framed(base, at.frame);
    const limp = if (paired) a.loss.fall else a.loss.buckle;
    const lids = @max(a.sleep, a.blink, limp);
    const gape = a.gape + (if (paired) 0.53 * a.loss.spill else 0.19 * limp);
    skinOf(p, &.{
        .{ .y = -1.16, .x = 0.46, .z = 0.22, .depth = 0.54, .color = belly, .part = .toad_belly },
        .{ .y = -1.02, .x = 0.93, .z = 0.26, .depth = 0.84, .color = belly, .part = .toad_belly },
        .{ .y = -0.74, .x = 1.2, .z = 0.21, .depth = 1.05, .color = belly, .sag = 0.09, .part = .toad_belly },
        .{ .y = -0.41, .x = 1.32, .z = 0.19, .depth = 1.14, .color = 0xe1dcb3, .sag = 0.27, .part = .toad_belly },
        .{ .y = -0.31, .x = 1.38, .z = 0.18, .depth = 1.23, .color = 0xb4c79d, .sag = 0.3, .part = .toad_belly },
        .{ .y = -0.21, .x = 1.38, .z = 0.18, .depth = 1.24, .color = throat, .sag = 0.3, .part = .toad_mouth },
        .{ .y = -0.13, .x = 1.44, .z = 0.16, .depth = 1.32, .color = lip, .sag = 0.3, .part = .toad_lips },
        .{ .y = 0.02, .x = 1.42, .z = 0.14, .depth = 1.27, .color = lip, .sag = 0.28, .part = .toad_lips },
        .{ .y = 0.27, .x = 1.32, .z = 0.04, .depth = 1.16, .color = Part.toad_heads.pigment(), .sag = 0.18, .part = .toad_heads },
        .{ .y = 0.68, .x = 1.13, .z = -0.07, .depth = 0.99, .color = Part.toad_heads.pigment(), .part = .toad_heads },
        .{ .y = 1.04, .x = 0.8, .z = -0.16, .depth = 0.67, .color = Part.toad_heads.pigment(), .part = .toad_heads },
        .{ .y = 1.16, .x = 0.36, .z = -0.2, .depth = 0.34, .color = 0x32857b, .part = .toad_heads },
    }, .{ .paired = paired, .pitch = at.pitch, .pose = recipe.pose, .gape = gape, .breath = a.loss.breath * (1 - limp), .still = limp == 1 }, 30);
    if (paired) {
        warts(p, v(-0.19, 1.105, 0.26), 0.109, v(0.94, 0.12, -0.24));
        warts(p, v(1.235, 0.26, -0.17), 0.089, v(-0.12, 0.42, 0.84));
    } else {
        warts(p, v(-0.925, 0.36, 0.793), 0.087, v(0.39, 0.82, 0.01));
        warts(p, v(1.05, 0.43, 0.57), 0.073, v(-0.5, 0.85, 0.05));
    }
    for ([_]f32{ -1, 1 }) |s| {
        const x = s * (if (paired) @as(f32, 0.20) else 0.55);
        paper.oval(p, v(x, 0.119, 1.312 - 0.18 * x * x), v(0.094, 0.055, 0.068), fold);
        if (paired) eye(p, v(0.704 * s, 0.54 + s * 0.094, 0.736), 0.48 * amount(recipe.eyes, 0.135), 0.55 * s, recipe.pose == .rest, lids);
        jowl(p, s, gape);
    }
    if (!paired) eye(p, v(0, 0.665, 0.92), 0.65 * amount(recipe.eyes, 0.135), 0, recipe.pose == .rest, lids);
    if (recipe.pose != .rest) return;
    for (p.mesh.vertices.items[first..]) |*vertex| {
        if (vertex.arm < 0) continue;
        const d = vertex.p.subtract(p.map.frame.origin);
        const chin = std.math.clamp(-d.dotProduct(p.map.frame.y) / (scale * scale) - 0.4, 0, 0.76);
        const bulge = p.map.frame.vector(v(0, -0.22, 0.18)).scale(chin);
        moving(vertex, if (paired) .pair else .single, p.map.seed, bulge);
    }
}

fn slime(p: Figure, m: Mouth, top: V, bottom: V) void {
    const first = p.mesh.vertices.items.len;
    const anchor = top.lerp(bottom, 0.42 - 0.32 * m.gape).subtract(forward.scale(0.105 + 0.025 * m.gape));
    const edge = bottom.add(v(0, 0.034, 0.111)).lerp(top.add(v(0, -0.235, 0.02)), m.gape);
    const down = v(0, -@cos(m.pitch), -@sin(m.pitch));
    const len = lerp(if (m.paired) @as(f32, 0.8) else 0.59, 1.02, m.gape);
    const bend = edge.add(down.scale(0.13)).add(forward.scale(0.123 - 0.104 * m.gape));
    const end = bend.add(down.scale(len));
    model.loft(p, &.{
        .{ .at = anchor, .w = 0.075, .h = 0.038 },
        .{ .at = edge, .w = 0.086, .h = 0.047 },
        .{ .at = bend, .w = 0.051, .h = 0.047 },
        .{ .at = bend.lerp(end, 0.4), .w = 0.034, .h = 0.034 },
        .{ .at = bend.lerp(end, 0.73), .w = 0.024, .h = 0.024 },
        .{ .at = end.add(down.scale(-0.053)), .w = 0.068, .h = 0.065 },
        .{ .at = end, .w = 0.076, .h = 0.073 },
        .{ .at = end.add(down.scale(0.075)), .w = 0.03, .h = 0.03 },
    }, v(1, 0, 0), 7, 0x9aaa65, 681, 0.055);
    if (m.still) return;
    const kind: Motion = if (m.pose == .rest)
        (if (m.paired) .pair_drop else .single_drop)
    else if (m.paired) .held_pair_drop else .held_single_drop;
    const pivot = p.map.point(bend);
    const axis = p.map.frame.vector(down);
    for (p.mesh.vertices.items[first..]) |*vertex| {
        const t = std.math.clamp(vertex.p.subtract(pivot).dotProduct(axis) / (axis.dotProduct(axis) * len), 0, 1);
        moving(vertex, kind, p.map.seed, p.map.frame.x.scale(0.29 * len * t));
    }
}

fn jowl(p: Figure, side: f32, gape: f32) void {
    const drop = 0.54 * gape;
    const roll = p.painted(.toad_lips);
    const sag = 0.102 * side;
    model.loft(roll, &.{
        .{ .at = v(side * 0.47, -0.51 - drop * 2.35, 1.32), .w = 0.06, .h = 0.08 },
        .{ .at = v(side * 0.78, -0.59 - drop * 2.05 + sag, 1.249), .w = 0.135, .h = 0.113 },
        .{ .at = v(side * 1.0, -0.733 - drop * 1.4 + sag, 1.105), .w = 0.201, .h = 0.144 },
        .{ .at = v(side * 1.23, -0.69 - drop + sag, 0.91), .w = 0.19, .h = 0.168 },
        .{ .at = v(side * 1.32, -0.32 - drop, 0.71), .w = 0.05, .h = 0.08 },
    }, forward, 7, 0x728974, 705, 0.08);
    model.blob(roll, .{ .center = v(side * 1.156, -0.52 - drop * 0.82 + sag, 0.969), .radii = v(0.27, 0.368, 0.24), .salt = 879, .rough = 0.073 }, 0x569989);
    const cheek = p.painted(.toad_heads);
    model.blob(cheek, .{ .center = v(side * 1.06, -0.19, 0.48), .radii = v(0.42, 0.56, 0.46), .salt = 391, .rough = 0.08 }, 0x2e8076);
    model.loft(p.painted(.toad_lips), &.{
        .{ .at = v(side * 0.79, -0.19, 1.29), .w = 0.06, .h = 0.06 },
        .{ .at = v(side * 1.12, -0.37 + sag, 1.112), .w = 0.121, .h = 0.142 },
        .{ .at = v(side * 1.322, -0.54 + sag, 0.82), .w = 0.157, .h = 0.16 },
        .{ .at = v(side * 1.24, -0.69 - drop * 0.45, 0.63), .w = 0.13, .h = 0.17 },
        .{ .at = v(side * 1.03, -0.68 - drop, 0.73), .w = 0.055, .h = 0.05 },
    }, v(side, 0, 0), 7, lip, 766, 0.09);
    warts(p, v(side * 0.483, -0.758 - drop * 2.27, 1.179), 0.051, v(0.94 * side, -0.43, -0.31));
    warts(p, v(side * 1.235, 0.054, 0.622), 0.09, v(side * 0.59, -0.31, -0.64));
}

fn eye(base: Figure, center: V, radius: f32, yaw: f32, idle: bool, sleep: f32) void {
    const axes = model.frameOf(center, calc.heading(yaw, 0));
    const p = model.framed(base.painted(.toad_heads), .{ .origin = center, .x = axes.x.scale(radius), .y = up.scale(radius), .z = axes.z.scale(radius) });
    model.blob(p, .{ .center = v(0, 0.09, -0.37), .radii = v(1.27, 1.14, 1.14), .salt = 319, .rough = 0.04, .contrast = 0.11 }, skin);
    const eye_start = p.mesh.vertices.items.len;
    const n = 24;
    const iris = p.painted(.toad_eyes);
    const dark = p.painted(.toad_pupils);
    var outer = paper.section(n, v(0, 0, 0.04), v(1, 0, 0), up, 1.13, 0.99);
    const layers = [_]struct { z: f32, w: f32, h: f32, color: u24, is_pupil: bool = false }{
        .{ .z = 0.51, .w = 1.02, .h = 0.88, .color = fold },
        .{ .z = 0.66, .w = 0.88, .h = 0.77, .color = 0x482b25 },
        .{ .z = 0.79, .w = 0.719, .h = 0.652, .color = 0xb66239 },
        .{ .z = 0.88, .w = 0.60, .h = 0.52, .color = Part.toad_eyes.pigment() },
        .{ .z = 0.918, .w = 0.536, .h = 0.178, .color = 0xf49c54 },
        .{ .z = 0.97, .w = 0.295, .h = 0.117, .color = pupil, .is_pupil = true },
    };
    for (layers) |layer| {
        const inner = paper.section(n, v(0, 0, layer.z), v(1, 0, 0), up, layer.w, layer.h);
        for (0..n) |i| {
            const j = (i + 1) % n;
            const shade = if (layer.is_pupil) 1 else p.map.worn(i, 0.28);
            (if (layer.is_pupil) dark else iris).quad(outer[i], outer[j], inner[j], inner[i], paper.tintHex(layer.color, shade));
        }
        outer = inner;
    }
    dark.fan(v(0, 0, 0.997), &outer, pupil);
    const frame = p.map.frame;
    const cornea = frame.point(v(0, 0, 0.34));
    for (p.mesh.vertices.items[eye_start..]) |*vertex| {
        const radial = vertex.p.subtract(cornea);
        vertex.p = vertex.p.subtract(radial.scale(0.88 * sleep));
        moving(vertex, if (!idle or sleep > 0) .held_eye else if (yaw == 0) .single_eye else .pair_eye, p.map.seed, radial);
    }
    const lid_start = p.mesh.vertices.items.len;
    const tilt: f32 = if (yaw == 0) -0.16 else 0.29 * std.math.sign(yaw);
    const lid: f32 = if (yaw < 0) 0.332 else 0.216;
    model.loft(p, &.{
        .{ .at = v(-1.07, 0.18 - tilt, 0.36), .w = 0.123, .h = 0.157 },
        .{ .at = v(-0.74, lid + 0.16 - tilt * 0.74, 0.746), .w = 0.338, .h = 0.225 },
        .{ .at = v(-0.28, lid + 0.288 - tilt * 0.28, 0.844), .w = 0.352, .h = 0.227 },
        .{ .at = v(0.32, lid + 0.315 + tilt * 0.32, 0.819), .w = 0.35, .h = 0.224 },
        .{ .at = v(0.75, lid + 0.179 + tilt * 0.75, 0.706), .w = 0.311, .h = 0.219 },
        .{ .at = v(1.12, 0.17 + tilt, 0.26), .w = 0.09, .h = 0.14 },
    }, forward, 8, 0x266057, 184, 0.043);
    if (idle or sleep > 0) for (p.mesh.vertices.items[lid_start..]) |*vertex| {
        const d = vertex.p.subtract(frame.origin);
        const h = d.dotProduct(frame.y) / frame.y.dotProduct(frame.y);
        const x = d.dotProduct(frame.x) / frame.x.dotProduct(frame.x);
        const edge = @max(0, 1 - x * x);
        const t = std.math.clamp((0.87 - h) * 1.65, 0, 1);
        const delta = frame.vector(v(0, -(h + 0.78) * t * @sqrt(edge), 0.193 * t * edge));
        vertex.p = vertex.p.add(delta.scale(sleep));
        if (idle) moving(vertex, if (yaw == 0) .single_lid else .pair_lid, p.map.seed, delta.scale(1 - sleep));
    };
    model.loft(p, &.{
        .{ .at = v(-1.11, -0.06, 0.21), .w = 0.047, .h = 0.08 },
        .{ .at = v(-0.82, -0.493, 0.56), .w = 0.167, .h = 0.205 },
        .{ .at = v(-0.31, -0.654, 0.729), .w = 0.182, .h = 0.196 },
        .{ .at = v(0.22, -0.728, 0.685), .w = 0.221, .h = 0.228 },
        .{ .at = v(0.81, -0.534, 0.543), .w = 0.172, .h = 0.183 },
        .{ .at = v(1.12, -0.14, 0.18), .w = 0.075, .h = 0.06 },
    }, forward, 7, 0x745459, 804, 0.09);
    model.loft(p, &.{
        .{ .at = v(-1.10, -0.44, 0.13), .w = 0.04, .h = 0.05 },
        .{ .at = v(-0.74, -0.94, 0.24), .w = 0.12, .h = 0.16 },
        .{ .at = v(0.12, -1.14, 0.38), .w = 0.17, .h = 0.19 },
        .{ .at = v(0.77, -0.95, 0.2), .w = 0.12, .h = 0.14 },
        .{ .at = v(1.14, -0.37, 0.11), .w = 0.035, .h = 0.05 },
    }, forward, 6, deep, 810, 0.065);
    model.loft(p, &.{
        .{ .at = v(-1.07, -0.27, 0.19), .w = 0.11, .h = 0.09 },
        .{ .at = v(-1.03, 0.30, 0.27), .w = 0.18, .h = 0.20 },
        .{ .at = v(-0.72, 0.72, 0.43), .w = 0.42, .h = 0.418 },
        .{ .at = v(-0.23, 0.85, 0.43), .w = 0.46, .h = 0.51 },
        .{ .at = v(0.39, 0.79, 0.45), .w = 0.424, .h = 0.476 },
        .{ .at = v(0.88, 0.63, 0.28), .w = 0.24, .h = 0.24 },
        .{ .at = v(1.09, 0.08, 0.23), .w = 0.18, .h = 0.18 },
        .{ .at = v(1.04, -0.33, 0.13), .w = 0.08, .h = 0.09 },
    }, forward, 7, 0x388b81, 42, 0.09);
    model.loft(p, &.{
        .{ .at = v(-1, -0.33, 0.24), .w = 0.035, .h = 0.04 },
        .{ .at = v(-0.67, -0.77, 0.506), .w = 0.11, .h = 0.16 },
        .{ .at = v(0, -0.939, 0.57), .w = 0.176, .h = 0.174 },
        .{ .at = v(0.68, -0.76, 0.505), .w = 0.115, .h = 0.16 },
        .{ .at = v(1, -0.27, 0.22), .w = 0.05, .h = 0.04 },
    }, forward, 6, 0x497266, 201, 0.06);
}

const Arm = struct {
    shoulder: V,
    elbow: V,
    palm: V,
    curl: f32,
    turn: f32,
    spread: f32,

    fn wrist(j: Arm) paper.Frame {
        const yaw = calc.Rotation.of(j.turn);
        const pitch = calc.Rotation.of(j.curl);
        return .{
            .origin = j.palm,
            .x = yaw.yaw(v(j.spread, 0, 0)),
            .y = yaw.yaw(pitch.pitchAbout(up, 0).scale(j.spread)),
            .z = yaw.yaw(pitch.pitchAbout(forward, 0).scale(j.spread)),
        };
    }

    fn pose(a: Action, s: f32, span: f32) Arm {
        const left = s > 0;
        const shoulder = a.spine().point(v(s * 1.26, 1.86, 0.53));
        const sweep = a.air * (1 - a.brace);
        const out = a.reach_out;
        const brace = a.brace + (1 - a.brace) * a.catch_weight * (if (left) @as(f32, 0.84) else 0.12);
        const load = 1 - a.squat;
        var curl = 1.12 * sweep + 0.54 * brace * ease(a.clearance, 0.65, 2.3);
        var turn: f32 = 0;
        var raised: f32 = 0;
        var swat_elbow = v(0, 0, 0);
        var palm = if (left) v(3.41, 0.25, 1.94) else v(-3.67, 0.25, 1.16);
        palm = palm.lerp(v(2.86 * s, 0.68, 0.65), sweep);
        palm = palm.lerp(v(s * 2.19, -1.58, 3.46 + 0.18 * s), brace);
        palm = palm.add(v(s * (0.48 * a.plant + 0.44 * out), 0.52 * @abs(out), 0.69 * out));
        palm.x = s * 1.48 + (palm.x - s * 1.48) * span;
        if (!left) {
            palm.y += 0.74 * a.catch_weight;
            curl += 0.51 * a.catch_weight;
            turn += 0.46 * a.catch_weight;
        }
        if (a.scuttle > 0) {
            turn = -s * a.step_yaw;
            palm.x = lerp(palm.x, s * 4.18, a.scuttle);
            palm = calc.Rotation.of(turn).yaw(palm);
            palm.y += 0.24 * @max(0, -s * a.step_lift);
        }
        if (a.slapping) |t| for (Slap.beats) |beat| {
            if (beat.side != s) continue;
            const lift = a.swat_weight * calc.window(t, beat.start() - 0.18, beat.start(), beat.end + 0.018, beat.end + 0.155);
            if (lift == 0) continue;
            raised = lift;
            const swing = ease(t, beat.start(), beat.end);
            const arc = calc.arch(swing);
            const hand_at = v(s * (3.87 - 4.69 * swing + 0.58 * arc), 3.86 - 3.53 * swing + 0.11 * arc, 0.81 + 2.3 * swing + 1.43 * arc);
            swat_elbow = v(s * (3.29 - 2.08 * swing + 0.52 * arc), 1.94 - 0.79 * swing, 0.05 + 2.41 * swing + 0.22 * arc);
            palm = palm.lerp(hand_at, raised);
            curl = -0.34 * raised * (1 - swing);
            turn = -s * raised * (0.23 + 1.06 * swing);
        };
        if (a.flail > 0) {
            const waving = v(s * (3.57 - 0.58 * s * a.paddle), -0.12 - 0.87 * s * a.paddle, 1.51 + 0.54 * s * a.paddle);
            palm = palm.lerp(waving.lerp(v(s * 1.08, 0.24, 1.46), a.tuck), a.flail);
            turn = -s * a.flail * (0.55 + a.tuck);
            curl = a.flail * (0.57 + 0.42 * s * a.paddle);
            if (a.splay > 0) {
                const lift = @max(0, s * a.paddle);
                const fling = @max(0, s * a.thrash);
                palm = palm.lerp(a.onBack(s * (4.02 - 0.54 * lift + 1.52 * fling), -1.56 + 1.56 * lift, -1.92 + 0.52 * lift + 0.31 * fling), a.splay);
                turn = lerp(turn, s * (0.78 + 0.48 * fling - 0.47 * lift), a.splay);
                curl = lerp(curl, -0.41 + 0.37 * lift, a.splay);
            }
        } else palm.y = @max(palm.y, 0.25 + 0.08 * raised + 0.76 * @sin(curl) - a.clearance);
        const flex = 1 - brace;
        var elbow = shoulder.lerp(palm, 0.53).add(v(
            s * (0.17 + 0.52 * flex + 0.87 * load + 0.25 * a.plant),
            0.25 * s * flex + 0.23 * sweep + 0.43 * load,
            -0.26 - 0.42 * flex - 0.46 * load - 0.29 * sweep,
        )).lerp(swat_elbow, raised);
        if (a.splay > 0) elbow = elbow.lerp(a.onBack(s * (3.01 + 1.12 * @max(0, s * a.thrash)), -1.16 + 0.64 * @max(0, s * a.paddle), -0.29), a.splay);
        const slip = if (left) a.loss.buckle else a.loss.fall;
        elbow = elbow.lerp(v(s * 3.29 * span, 0.31, 0.35), slip);
        palm = palm.add(v(0.89 * s, -0.05, 0.36).scale(slip));
        turn += 0.84 * s * slip;
        return .{ .shoulder = shoulder, .elbow = elbow, .palm = palm, .curl = curl, .turn = turn, .spread = 1 + 0.3 * raised };
    }
};

fn armJoints(a: Action, side: f32, recipe: Recipe) Arm {
    return Arm.pose(a, side, amount(recipe.arms, 0.135));
}

fn arm(p: Figure, s: f32, recipe: Recipe, a: Action) void {
    const joints = armJoints(a, s, recipe);
    const root = joints.shoulder;
    const elbow = joints.elbow;
    const palm = joints.palm;
    const upper = root.lerp(elbow, 0.78);
    model.loft(p, &.{
        .{ .at = root, .w = 0.5, .h = 0.49 },
        .{ .at = root.lerp(elbow, 0.4), .w = 0.385, .h = 0.36 },
        .{ .at = upper, .w = 0.303, .h = 0.313 },
        .{ .at = elbow, .w = 0.332, .h = 0.362 },
        .{ .at = elbow.lerp(palm, 0.32), .w = 0.281, .h = 0.276 },
        .{ .at = elbow.lerp(palm, 0.78), .w = 0.225, .h = 0.211 },
        .{ .at = palm, .w = 0.211, .h = 0.175 },
    }, v(s, 0.76, 0.11), 9, skin, 94, 0.08);
    if (s > 0) {
        warts(p, upper.add(v(-0.12, 0.21, 0.17)), 0.082, v(0.61, -0.61, 0.54));
        const flick = calc.Rotation.of(0.63 * ease(1.59 - upper.y - a.clearance, 0, 0.75) + 0.59 * a.loss.twitch);
        miniArm(model.framed(p, .{ .origin = upper, .x = v(flick.c, flick.s, 0), .y = v(-flick.s, flick.c, 0), .z = forward }), v(0.146, 0.061, 0.04), recipe, a.air * (1 - a.brace));
    } else warts(p, elbow.add(v(-0.03, 0.257, 0.129)), 0.083, v(-0.62, -0.6, 0.55));
    hand(model.framed(p, joints.wrist()), s, v(0, 0, 0));
}

fn miniArm(base: Figure, root: V, recipe: Recipe, air: f32) void {
    const first = base.mesh.vertices.items.len;
    const size = amount(recipe.mini_arm, 0.17);
    const p = model.framed(base, .{
        .origin = root,
        .x = v(size * (1 - 0.23 * air), 0, 0),
        .y = up.lerp(v(0, 0.8, 0.6), air).scale(size),
        .z = forward.lerp(v(0, -0.6, 0.8), air).scale(size),
    });
    const wrist = v(1.02, -0.766, 0.26);
    model.blob(p, .{ .center = v(0.172, 0.095, 0.05), .radii = v(0.283, 0.277, 0.26), .salt = 951, .rough = 0.064 }, 0x347967);
    model.loft(p, &.{
        .{ .at = v(0.08, 0.01, 0.05), .w = 0.24, .h = 0.237 },
        .{ .at = v(0.45, -0.117, 0.06), .w = 0.175, .h = 0.168 },
        .{ .at = v(0.824, -0.219, 0.06), .w = 0.138, .h = 0.16 },
        .{ .at = v(1.062, -0.406, 0.085), .w = 0.143, .h = 0.142 },
        .{ .at = v(1.11, -0.58, 0.162), .w = 0.133, .h = 0.127 },
        .{ .at = wrist, .w = 0.089, .h = 0.1 },
    }, forward, 8, 0x398978, 1085, 0.057);
    model.blob(p, .{ .center = wrist, .radii = v(0.17, 0.145, 0.165), .salt = 731, .rough = 0.057 }, 0x548e76);
    for ([_]V{ v(0.829, -0.94, 0.44), v(1.128, -1.012, 0.398) }) |tip| {
        const joint = wrist.lerp(tip, 0.66).add(v(0.014, 0.025, 0));
        p.rod(wrist, joint, 0.093, 0.063, 0x538f79);
        p.rod(joint, tip, 0.068, 0.049, lip);
        paper.oval(p.painted(.toad_pads), tip, v(0.086, 0.079, 0.094), pad);
    }
    if (recipe.pose == .rest) {
        for (p.mesh.vertices.items[first..]) |*vertex| {
            const d = vertex.p.subtract(p.map.frame.origin);
            const lift = p.map.frame.y.scale(d.dotProduct(p.map.frame.x));
            const swing = p.map.frame.x.scale(d.dotProduct(p.map.frame.y));
            moving(vertex, .twitch, p.map.seed, lift.subtract(swing).scale(0.62));
        }
    }
}

const fingers = [_][2]f32{ .{ 0.706, 0.14 }, .{ 0.432, 0.64 }, .{ -0.13, 0.745 } };

fn fingerTip(side: f32, finger: [2]f32) V {
    return v(side * finger[0], -0.151, finger[1]);
}

fn hand(p: Figure, s: f32, palm: V) void {
    model.blob(p, .{ .center = palm, .radii = v(0.38, 0.21, 0.365), .salt = 54, .rough = 0.045 }, 0x428e80);
    for (fingers) |finger| {
        const tip = palm.add(fingerTip(s, finger));
        const joint = palm.lerp(tip, 0.63).add(v(0, 0.023, 0));
        p.rod(palm, joint, 0.17, 0.105, 0x478f81);
        p.rod(joint, tip, 0.112, 0.075, lip);
        paper.oval(p.painted(.toad_pads), tip, v(0.151, 0.099, 0.145), pad);
    }
}

const HindLeg = struct {
    hip: V,
    knee: V,
    heel: V,
    web: paper.Frame,

    fn pose(a: Action, s: f32) HindLeg {
        const hip = a.spine().point(v(s * 1.09, 1.24, -1.16));
        const kick = a.kick;
        const tuck = a.fold_up;
        const swing = calc.arch(kick);
        const coil = 1 - a.squat;
        const floor = -a.clearance;
        const knee_angle = 0.51 + 2.18 * kick + 0.32 * tuck + 0.54 * coil;
        var knee = v(
            hip.x + s * (2.04 * @sin(knee_angle) + 0.16 * kick),
            @max(0.86 + floor, hip.y - 0.22 - 0.55 * kick + 0.29 * tuck),
            hip.z + 1.98 * @cos(knee_angle),
        );
        var heel = v(
            knee.x + s * (0.12 + 0.42 * kick),
            @max(0.44 + floor, knee.y - 0.51 + 0.91 * tuck - 0.28 * swing),
            knee.z - 1.83 + 0.25 * tuck,
        );
        const tarsus = 0.32 + 2.37 * kick + 0.95 * tuck;
        const stroke = a.paddle * s;
        const fan = 2.88 * ease(kick, 0, 0.86) + 1.04 * tuck + a.flail * (0.37 - 0.51 * stroke - a.tuck);
        const flex = 0.38 * kick + 0.49 * swing - 0.23 * tuck + a.flail * (0.4 + 0.55 * stroke);
        const axis = calc.Rotation.of(s * (lerp(fan, 2.42 - 0.31 * stroke, a.splay) + a.step_yaw));
        const pitch = calc.Rotation.of(lerp(flex, 0.59 + 0.38 * stroke, a.splay));
        const direction = v(axis.s * pitch.c, -pitch.s, axis.c * pitch.c);
        const lift = @max(0.3 + floor + 1.75 * @max(0, pitch.s), 0.3 + 1.12 * tuck - 1.04 * kick - swing);
        var ankle = v(s * 1.49, lift, 1.72).lerp(v(
            heel.x + s * (-0.72 - 1.12 * swing + 1.15 * tuck),
            lift,
            heel.z + 2.38 * @cos(tarsus) + 0.62 * (1 - kick) * (1 - tuck),
        ), @max(a.air, kick, tuck));
        if (a.scuttle > 0) {
            const step = @max(0, s * a.step_lift);
            const pivot = calc.Rotation.of(s * a.step_yaw);
            knee = knee.lerp(pivot.yaw(knee), 0.35).add(v(s * 0.14, 0.19, 0).scale(step));
            heel = heel.lerp(pivot.yaw(heel), 0.72).add(up.scale(0.32 * step));
            ankle = ankle.add(v(-s * 0.16, 0, -0.34).scale(a.scuttle));
            ankle = pivot.yaw(ankle).add(up.scale(0.38 * step));
        }
        if (a.brace_spit > 0) {
            knee = knee.lerp(v(s * 3.04, 0.76, -0.21), a.brace_spit);
            heel = heel.lerp(v(s * 3.28, 0.43, -1.97), a.brace_spit);
            ankle = ankle.lerp(v(s * 2.22, 0.3, 0.7), a.brace_spit);
        }
        if (a.flail > 0) {
            knee = knee.lerp(v(s * (2.42 - 0.72 * a.tuck), 0.36 - 0.36 * stroke, -0.27), a.flail);
            heel = heel.lerp(v(s * (2.11 - 0.81 * a.tuck), -0.54 - 0.61 * stroke, -1.55), a.flail);
            ankle = ankle.lerp(v(s * (1.39 - 0.4 * a.tuck), -1.12 - 0.76 * stroke + 1.2 * a.tuck, 0.36 - 0.49 * stroke), a.flail);
            if (a.splay > 0) {
                const lift_foot = @max(0, stroke);
                const kick_out = @max(0, a.thrash * s);
                knee = knee.lerp(a.onBack(s * (3.04 - 0.58 * lift_foot + 1.08 * kick_out), -0.98 + 0.7 * lift_foot, 0.83), a.splay);
                heel = heel.lerp(a.onBack(s * (2.19 + 1.29 * kick_out), -1.45 + 1.1 * lift_foot, 2.36), a.splay);
                ankle = ankle.lerp(a.onBack(s * (3.85 - 0.79 * lift_foot + 1.68 * kick_out), -1.56 + 1.82 * lift_foot, 2.57 - 0.7 * lift_foot - 0.32 * kick_out), a.splay);
            }
        }
        return .{ .hip = hip, .knee = knee, .heel = heel, .web = .{
            .origin = ankle,
            .x = v(axis.c, 0, -axis.s),
            .y = v(axis.s * pitch.s, pitch.c, axis.c * pitch.s),
            .z = direction,
        } };
    }
};

fn leg(p: Figure, s: f32, recipe: Recipe, a: Action) void {
    const joints = HindLeg.pose(a, s);
    const hip = joints.hip;
    const knee = joints.knee;
    const heel = joints.heel;
    const ankle = joints.web.origin;
    const thigh = hip.lerp(knee, 0.56).add(v(0, 0.27, 0));
    const flank = v(s, 0, 0);
    model.loft(p, &.{
        .{ .at = hip, .w = 0.61, .h = 0.58 },
        .{ .at = hip.lerp(thigh, 0.52), .w = 0.884, .h = 0.85 },
        .{ .at = thigh, .w = 0.99, .h = 0.95 },
        .{ .at = thigh.lerp(knee, 0.67), .w = 0.84, .h = 0.78 },
        .{ .at = knee, .w = 0.644, .h = 0.607 },
    }, up, 10, skin, 328, 0.065);
    model.blob(p, .{ .center = knee, .radii = v(0.68, 0.65, 0.68), .salt = 634, .rough = 0.048 }, skin);
    model.loft(p, &.{
        .{ .at = knee, .w = 0.53, .h = 0.55 },
        .{ .at = knee.lerp(heel, 0.37).add(flank.scale(0.21 * (1 - a.kick))), .w = 0.61, .h = 0.58 },
        .{ .at = knee.lerp(heel, 0.76), .w = 0.396, .h = 0.388 },
        .{ .at = heel, .w = 0.31, .h = 0.306 },
    }, up, 9, 0x358673, 446, 0.052);
    model.blob(p, .{ .center = heel, .radii = v(0.374, 0.36, 0.38), .salt = 633, .rough = 0.044 }, skin);
    model.loft(p, &.{
        .{ .at = heel, .w = 0.314, .h = 0.303 },
        .{ .at = heel.lerp(ankle, 0.39), .w = 0.32, .h = 0.286 },
        .{ .at = heel.lerp(ankle, 0.83), .w = 0.282, .h = 0.22 },
        .{ .at = ankle, .w = 0.33, .h = 0.231 },
        .{ .at = joints.web.point(v(s * 0.09, -0.05, 0.27)), .w = 0.35, .h = 0.15 },
    }, up, 9, skin, 622, 0.047);
    warts(p, heel.add(v(s * 0.27, 0.24, -0.077)), 0.102, v(-0.77 * s, -0.49, 0.42));
    warts(p, knee.add(v(s * 0.41, 0.34, 0.36)), 0.092, v(0.72 * s, -0.59, -0.45));
    warts(p, thigh.add(v(0.37 * s, 0.809, -0.21)), 0.136, v(0.52 * s, -0.61, -0.45));
    foot(model.framed(p, joints.web), s, amount(recipe.feet, 0.2) * (1 - 0.38 * a.kick));
}

const toes = [_]V{ v(0.86, 0.105, 3.04), v(1.56, 0.105, 3.35), v(2.29, 0.105, 3.19), v(2.86, 0.105, 2.73) };

fn toeTip(pt: V, s: f32, spread: f32) V {
    return v((pt.x - 1.47) * spread * s, pt.y - 0.3, pt.z - 1.72 + (if (s < 0) @as(f32, -0.1) else 0.05));
}

fn foot(base: Figure, s: f32, spread: f32) void {
    const p = base.painted(.toad_web);
    const ankle = v(0, 0, 0);
    var previous: V = undefined;
    for (toes, 0..) |pt, i| {
        const tip = toeTip(pt, s, spread);
        const mid = ankle.lerp(tip, 0.54).add(v(0, -0.042, 0));
        model.loft(p, &.{
            .{ .at = ankle, .w = 0.19, .h = 0.15 },
            .{ .at = mid, .w = 0.125, .h = 0.112 },
            .{ .at = tip, .w = 0.092, .h = 0.074 },
        }, up, 6, lip, 63 + i, 0.03);
        paper.oval(p.painted(.toad_pads), tip, v(0.144, 0.105, 0.15), pad);
        if (i > 0) {
            const a = previous.lerp(ankle, 0.052);
            const b = tip.lerp(ankle, 0.052);
            const dip = a.lerp(b, 0.5).lerp(ankle, 0.169);
            const valley = v(dip.x, -0.258, dip.z);
            const crease = ankle.lerp(valley, 0.605).subtract(v(0, 0.066, 0));
            for ([_]V{ a, b }) |edge| {
                const peak = ankle.lerp(edge, 0.52);
                p.tri(ankle, peak, crease, 0x528f7c);
                p.quad(peak, edge, valley, crease, Part.toad_web.pigment());
            }
        }
        previous = tip;
    }
}

test "dying Toad braces on one hand, turns to the fallen twin and goes still after the small arm twitches" {
    const expect = std.testing.expect;
    const rest = Action{};
    const dropped = rest.slain(0.6, 0);
    const effort = rest.slain(1.19, 0);
    const last = rest.slain(3, 0);
    try expect(Arm.pose(dropped, 1, 1).elbow.y < Arm.pose(dropped, -1, 1).elbow.y);
    try expect(effort.squat > dropped.squat and last.squat < dropped.squat);
    try expect(headAt(effort, true, .{}).frame.z.x > 0.5);
    try expect(headAt(effort, false, .{}).frame.origin.y < 1.5);
    try expect(effort.loss.breath > 0.9 and last.loss.breath == 0 and last.loss.spill == 1);
    try expect(rest.slain(2.6, 0).loss.twitch > 0 and last.loss.twitch == 0);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]Action{ rest, .attack(.lash, 1, 0), .attack(.topple, 1, 0.21), .attack(.slaps, 0.37, 0), .attack(.flies, 0.5, 0) }, 0..) |held, i| {
        const fate: u32 = @intCast(i);
        try std.testing.expectEqual(held, held.slain(0, fate));
        try std.testing.expectEqual(held.slain(3.5, fate), held.slain(30, fate));
        for ([_]f32{ 0.21, 0.67, 1.4, 2.1, 2.66, 3.5 }) |age| {
            const pose = Pose{ .pos = v(2, 0.6, -1), .face = v(0.8, 0, 0.6), .action = held.slain(age, fate) };
            dress(pose, false, &mesh);
            const bounds = pose.bounds();
            var low: f32 = std.math.inf(f32);
            for (mesh.vertices.items) |*vertex| {
                try expect(bounds.contains(vertex.p));
                low = @min(low, vertex.p.y - downward(vertex));
                if (age == 3.5 and vertex.arm < 0) {
                    const code: u32 = @intFromFloat(-vertex.arm);
                    try expect(code % motion_kinds == @intFromEnum(Motion.held_eye));
                }
            }
            try std.testing.expectApproxEqAbs(pose.pos.y, low, 0.03);
        }
    }
}

test "Toad swats lift clear of the heads and sweep across the chest with a turning wrist" {
    for (Slap.beats) |beat| {
        const ready = Arm.pose(.attack(.slaps, beat.start(), 0), beat.side, 1);
        const hit = Arm.pose(.attack(.slaps, beat.end, 0), beat.side, 1);
        try std.testing.expect(ready.palm.x * beat.side > 3.5 and ready.palm.y > ready.elbow.y + 1);
        try std.testing.expect(hit.palm.x * beat.side < 0 and hit.palm.y < 0.4 and hit.palm.z > 3);
        try std.testing.expect(hit.wrist().z.x * beat.side < -0.9);
    }
}

test "Toad spreads his feet and drops both knees and belly to brace against the stream" {
    const blowing = Action.attack(.flies, 0.5, 0);
    try std.testing.expect(blowing.squat < 0.8);
    for ([_]f32{ -1, 1 }) |side| {
        const rest = HindLeg.pose(.{}, side);
        const braced = HindLeg.pose(blowing, side);
        try std.testing.expect(braced.knee.y < rest.knee.y and side * braced.knee.x > side * rest.knee.x);
        try std.testing.expect(side * braced.web.origin.x > side * rest.web.origin.x and braced.web.origin.y == rest.web.origin.y);
    }
}

test "Toad spreads both hands and webbed feet low and wide on his back" {
    const pose = Pose{ .pos = v(0, 0, 0), .face = forward };
    for ([_]f32{ 0, 0.05, 0.17, 0.34, 0.49 }) |recovery| {
        const a = Action.attack(.topple, 1, recovery);
        const frame = pose.rootFrame(a);
        const belly_at = frame.point(up.scale(belly_pivot));
        for ([_]f32{ -1, 1 }) |s| {
            const palm = frame.point(Arm.pose(a, s, 1).palm).subtract(belly_at);
            const ankle = frame.point(HindLeg.pose(a, s).web.origin).subtract(belly_at);
            try std.testing.expect(s * palm.x > 2 and s * ankle.x > 1.7);
            try std.testing.expect(palm.z < -0.7 and ankle.z > 1);
            if (recovery <= 0.05) try std.testing.expect(palm.y < -0.85 and ankle.y < -0.85);
        }
    }
}

test "Toad fall keeps the belly over the collision body and folds the limbs before righting" {
    const resting = Pose{ .pos = v(0, 0, 0), .face = forward };
    for (0..101) |i| {
        const t = @as(f32, @floatFromInt(i)) / 100;
        for ([_]Action{ .attack(.topple, t, 0), .attack(.topple, 1, t) }) |a| {
            const belly_at = resting.rootFrame(a).point(up.scale(belly_pivot));
            try std.testing.expect(calc.distXZ(resting.pos, belly_at) < 0.32);
        }
    }
    const kicking = Action.attack(.topple, 1, Thrash.beats[0].peak);
    const frame = resting.rootFrame(kicking);
    try std.testing.expect(frame.point(HindLeg.pose(kicking, 1).web.origin).y - frame.point(HindLeg.pose(kicking, -1).web.origin).y > 1);
    const folded = Action.attack(.topple, 1, 0.74);
    try std.testing.expect(@abs(Arm.pose(folded, 1, 1).palm.x) < 1.2);
    const upright = resting.rootFrame(.attack(.topple, 1, 1));
    try std.testing.expect(upright.y.y > 0.57 and upright.z.z < -0.57);
}

test "Toad scuttles in diagonal pairs and holds the supporting toes and palm in place" {
    for ([_]f32{ -Scuttle.turn_rate, Scuttle.turn_rate }) |rate| {
        for ([_]f32{ 1, -1 }, 0..) |side, half| {
            const toe = toeTip(toes[3], -side, 1.2);
            const stance = Action{ .scuttle = 1 };
            const anchor = HindLeg.pose(stance, -side).web.point(toe);
            const palm = Arm.pose(stance, side, 1).palm;
            for ([_]f32{ 0, 0.1, 0.5, 0.9, 1 }) |t| {
                const sc = Scuttle{ .phase = @mod(@as(f32, @floatFromInt(half)) + t, 2), .rate = rate };
                var a = Action{};
                sc.apply(&a);
                const turn = calc.Rotation.of((t - 0.5) * Scuttle.step_time * rate);
                try std.testing.expect(turn.yaw(HindLeg.pose(a, -side).web.point(toe)).distance(anchor) < 0.001);
                try std.testing.expect(turn.yaw(Arm.pose(a, side, 1).palm).distance(palm) < 0.001);
                const hand_at = Arm.pose(a, -side, 0.865).palm;
                try std.testing.expect(HindLeg.pose(a, -side).web.point(toe).distance(hand_at) > 0.53);
                if (t == 0.5) {
                    const raised = HindLeg.pose(a, side);
                    const rest = HindLeg.pose(.{}, side);
                    try std.testing.expect(raised.web.origin.y > rest.web.origin.y + 0.3);
                    try std.testing.expect(raised.heel.y > rest.heel.y + 0.25 and raised.knee.y > rest.knee.y + 0.15);
                    try std.testing.expect(Arm.pose(a, -side, 1).palm.y > palm.y + 0.2);
                }
            }
        }
    }
}

test "Great Twinned Toad keeps the hop compact, pushes further for the dive and lands hands first" {
    for ([_]f32{ -1, 1 }) |s| {
        const seated = HindLeg.pose(.{}, s);
        try std.testing.expect(seated.knee.z > seated.hip.z and seated.web.z.z > 0);
        for ([_]Action{ .hop(0.39), .attack(.slam, 0.55, 0) }, [_]f32{ 3.4, 4.45 }) |launch_pose, extension| {
            const leg_pose = HindLeg.pose(launch_pose, s);
            const foot_at = leg_pose.web.origin;
            try std.testing.expect(leg_pose.hip.z > leg_pose.knee.z and leg_pose.knee.z > leg_pose.heel.z and leg_pose.heel.z > foot_at.z);
            try std.testing.expectApproxEqAbs(extension, leg_pose.hip.z - foot_at.z, 0.24);
            try std.testing.expect(@abs(foot_at.x) < @abs(leg_pose.heel.x) and leg_pose.web.z.z < -0.65);
            try std.testing.expect(Arm.pose(launch_pose, s, 1).palm.z < 1.0);
        }
        for ([_]Action{ .hop(0.75), .attack(.slam, 1, 0) }) |landing| {
            const palm = Arm.pose(landing, s, 1).palm;
            const folded = HindLeg.pose(landing, s);
            try std.testing.expect(palm.z > 2.6 and palm.y + landing.clearance < 0.33);
            try std.testing.expect(folded.knee.z > folded.hip.z and folded.web.origin.y > palm.y + 0.95);
        }
        for ([_]Action{ .hop(0.12), .attack(.lash, 1, 0), .attack(.slam, 0.28, 0), .attack(.slam, 1, 0.13) }) |grounded| {
            try std.testing.expectEqual(seated.web.origin, HindLeg.pose(grounded, s).web.origin);
        }
    }
}

test "Great Twinned Toad plants its feet and holds both drool roots while the tips swing" {
    const grove = @import("grove.zig");
    for ([_]Recipe{ .{}, .{ .pose = .lash } }) |recipe| {
        const subject = try grove.Specimen.init(.great_twinned_toad, .{ .great_twinned_toad = recipe });
        defer subject.deinit();
        var fixed = std.EnumSet(Motion).initEmpty();
        var free = std.EnumSet(Motion).initEmpty();
        for (subject.vertices) |*vertex| {
            if (vertex.arm >= 0) continue;
            const code: u32 = @intFromFloat(-vertex.arm);
            const kind: Motion = @enumFromInt(code % motion_kinds);
            try std.testing.expect(vertex.p.y > @import("arena.zig").floor_y + 0.001);
            try std.testing.expect(travel(vertex) <= subject.bounds.sway);
            const movement = foliage.unpackStem(vertex.stem).length();
            if (movement == 0) fixed.insert(kind);
            if (movement > 0.045) free.insert(kind);
        }
        if (recipe.pose == .rest) {
            for ([_]Motion{ .breathe, .twitch, .pair_lid, .single_lid, .pair, .single }) |kind| try std.testing.expect(free.contains(kind));
        }
        const drops: [2]Motion = if (recipe.pose == .rest) .{ .pair_drop, .single_drop } else .{ .held_pair_drop, .held_single_drop };
        for (drops) |kind| try std.testing.expect(fixed.contains(kind) and free.contains(kind));
    }
}

test "Great Twinned Toad breathing eases in and out through every move" {
    const steps = 4000;
    const number = calc.number;
    var spent = false;
    for (std.enums.values(Move)) |move| {
        try std.testing.expectEqual(1, Action.attack(move, 0, 0).breathing());
        var last: f32 = 1;
        var least: f32 = 1;
        for (0..2 * steps + 1) |i| {
            const action = if (i <= steps) Action.attack(move, number(i) / steps, 0) else Action.attack(move, 1, number(i - steps) / steps);
            const now = action.breathing();
            try std.testing.expect(@abs(now - last) < 0.1);
            spent = spent or action.sleep > 0.4 and now > 0.9;
            least = @min(least, now);
            last = now;
        }
        try std.testing.expect(least == 0 and last > 0.99);
    }
    try std.testing.expect(spent and (Action{}).breathing() == 1);
}

test "Great Twinned Toad keeps short tongues past the lips within reach even with wide aim" {
    const pose = Pose{
        .pos = v(0, 0, 0),
        .face = forward,
        .build = .{ .size = 0.4 },
        .recipe = .{ .tongues = .short },
        .action = .attack(.lash, 1, 0),
        .aim = .{ .distance = 0.8, .offsets = .{ v(1.5, 0, 0), v(-1.5, 0, 0) } },
    };
    for (head_order) |paired| {
        const tip = pose.tongue(paired).tip();
        try std.testing.expectApproxEqAbs(min_lash_extension * pose.build.size, tip.z - pose.mouthPoint(paired).z, 0.001);
        try std.testing.expect(calc.distXZ(pose.pos, tip) <= reach * tongueLength(pose.recipe) * pose.build.size);
    }
}

test "Great Twinned Toad poses keep the feet above ground and lash with both tongues" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (std.enums.values(@FieldType(Recipe, "pose"))) |action| {
        const pose = Pose{ .pos = v(0, 0, 0), .face = forward, .recipe = .{ .pose = action, .eyes = .huge, .heads = .heavy, .feet = .splayed, .arms = .lanky, .mini_arm = .long, .tongues = .extended } };
        dress(pose, false, &mesh);
        var parts = std.EnumSet(Part).initEmpty();
        var extended = [_]bool{ false, false };
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(pose.bounds().contains(vertex.p));
            try std.testing.expect(vertex.p.y >= (if (action == .jump) @as(f32, 1.2) else -0.001));
            const c = vertex.c;
            try std.testing.expect(c.r > 0 or c.g > 0 or c.b > 0);
            const part = wardrobe.partAt(vertex.uv.x).?;
            parts.insert(part);
            if (part == .toad_tongue and vertex.p.z > 4.5) extended[@intFromBool(vertex.p.x > 0)] = true;
        }
        try std.testing.expectEqual(action == .lash, extended[0] and extended[1]);
        for (wardrobe.Model.great_twinned_toad.parts()) |part| {
            try std.testing.expectEqual(part != .toad_tongue or action == .lash, parts.contains(part));
        }
    }
}

test "Toad clears slopes and banks through the whole pose including idle motion and editor lean" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    terrain.paint(&map, 3, 12, -12, 12, 1);
    _ = try map.add(.{ .kind = .ramp, .x = 0, .z = 0, .shape = .{ .w = 3, .d = 5 } });
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.buildSurface(&map);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]V{ v(0, 0, 0), v(1.25, 0, 8) }) |site| {
        const base = v(site.x, ground.rise(site.x, site.z), site.z);
        for ([_]?Action{ null, .{}, .{ .sleep = 1, .squat = 0.82 }, .{ .sleep = 1, .squat = 0.36 }, .attack(.flies, 0.5, 0), .attack(.lash, 1.4, 0), .attack(.slaps, 0.43, 0), .attack(.topple, 1, 0.25), .attack(.topple, 1, 0.69) }) |action| {
            const raw = Pose{ .pos = base, .face = v(0.8, 0, 0.6), .action = action, .build = .{ .lean = 9, .direction = 135 }, .recipe = .{ .arms = .lanky, .feet = .splayed, .mini_arm = .long } };
            const pose = raw.onGround(ground);
            dress(pose, false, &mesh);
            const bounds = pose.bounds();
            for (mesh.vertices.items) |*vertex| {
                try std.testing.expect(vertex.p.y - downward(vertex) >= ground.top(vertex.p.x, vertex.p.z) - 0.0001);
                try std.testing.expect(bounds.contains(vertex.p));
            }
        }
    }
}

test "the Great Twinned Toad rests on both webbed feet within its bounds" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const pos = v(8, 2, -3);
    for ([_]V{ forward, v(-0.8, 0, 0.6) }) |face| {
        const pose = Pose{ .pos = pos, .face = face };
        dress(pose, false, &mesh);
        const frame = model.frameOf(pos, face);
        var planted = [_]bool{ false, false };
        var height: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(pose.bounds().contains(vertex.p));
            const d = vertex.p.subtract(pos);
            try std.testing.expect(d.y >= -0.001);
            height = @max(height, d.y);
            if (d.y < 0.001 and d.dotProduct(face) > 2.9 * scale) planted[@intFromBool(d.dotProduct(frame.x) > 0)] = true;
        }
        try std.testing.expect(planted[0] and planted[1]);
        try std.testing.expect(height > 2.49 and height < 2.77);
    }
}
