const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const foes = @import("foe.zig");
const hero_action = @import("hero_action.zig");
const hero_motion = @import("hero_motion.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const wardrobe = @import("wardrobe.zig");
const art = @import("bandit_art.zig");
const tick = @import("sim_time.zig").tick;

const Foe = foes.Foe;
const Frame = paper.Frame;
const Gait = hero_motion.Motion;
const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const number = calc.number;
const tau = std.math.tau;
const up = v(0, 1, 0);
const deg = std.math.degreesToRadians;

pub const Breed = enum {
    bandit_lord,
    bandit_cutthroat,
    bandit_crossbowman,

    pub fn of(tagged: anytype) ?Breed {
        return placement.sameTag(Breed, tagged);
    }

    pub fn kind(breed: Breed) foes.FoeKind {
        return placement.sameTag(foes.FoeKind, breed).?;
    }

    pub fn part(breed: Breed, comptime piece: Piece) wardrobe.Part {
        return switch (breed) {
            .bandit_lord => @field(wardrobe.Part, "nikol_" ++ @tagName(piece)),
            .bandit_cutthroat => @field(wardrobe.Part, "cutthroat_" ++ @tagName(piece)),
            .bandit_crossbowman => @field(wardrobe.Part, "crossbowman_" ++ @tagName(piece)),
        };
    }
};

pub const Piece = enum { cloak, clothes, leather, steel, eyes };

// Everything but `scale` is measured in the hero's own units.
pub const Physique = struct {
    // World units per model unit.
    scale: f32,
    jog: f32,
    sprint: f32,
    hip: f32,
    thigh: f32,
    shin: f32,
    torso: f32,
    shoulder: f32,
    upper: f32,
    lower: f32,
    width: f32,
    top: f32,

    pub fn girth(p: Physique) f32 {
        return 0.30 * p.scale;
    }

    pub fn marks(p: Physique) paper.Marks {
        return (paper.Marks{ .bar = p.top + 0.28, .lock = p.hip + 0.24 }).scaled(p.scale);
    }

    pub fn cadence(p: Physique) f32 {
        return tau * p.jog / (p.scale * hero_motion.forwardCycle(p.jog / p.scale));
    }
};

pub fn physique(breed: Breed) Physique {
    return switch (breed) {
        .bandit_lord => .{ .scale = 1.86, .jog = 3.5, .sprint = 6.1, .hip = 0.86, .thigh = 0.375, .shin = 0.37, .torso = 0.33, .shoulder = 0.225, .upper = 0.30, .lower = 0.28, .width = 0.84, .top = 1.86 },
        .bandit_cutthroat => .{ .scale = 1.19, .jog = hero_motion.walk_speed, .sprint = hero_motion.sprint_speed, .hip = 0.765, .thigh = 0.325, .shin = 0.32, .torso = 0.27, .shoulder = 0.225, .upper = 0.262, .lower = 0.25, .width = 0.88, .top = 1.56 },
        .bandit_crossbowman => .{ .scale = 1.25, .jog = 3.7, .sprint = 5.7, .hip = 0.775, .thigh = 0.33, .shin = 0.32, .torso = 0.285, .shoulder = 0.25, .upper = 0.27, .lower = 0.255, .width = 1.02, .top = 1.62 },
    };
}

pub const LordMove = enum {
    cleave,
    second_cleave,
    stride_cleave,
    sweep,
    fissure,
    earthpiercer,

    pub fn commit(m: LordMove) f32 {
        return switch (m) {
            .cleave => 0.72,
            .second_cleave => 0.66,
            .stride_cleave => 0.76,
            .sweep => 0.70,
            .fissure => 0.80,
            .earthpiercer => 0.78,
        };
    }

    pub fn next(m: LordMove, phase_two: bool) ?LordMove {
        return switch (m) {
            .cleave => .second_cleave,
            .stride_cleave => if (phase_two) .second_cleave else null,
            .second_cleave => .cleave,
            .sweep, .fissure, .earthpiercer => null,
        };
    }

    // Ground covered in body units, over the given span of the wind-up.
    pub fn drive(m: LordMove) Drive {
        return switch (m) {
            .cleave => .{ .from = 0.60, .to = 0.96, .distance = 0.69 },
            .second_cleave => .{ .from = 0.45, .to = 0.95, .distance = 0.58 },
            .stride_cleave => .{ .from = 0.42, .to = 0.95, .distance = 2.25 },
            .sweep => .{ .from = 0.55, .to = 0.92, .distance = 0.40 },
            .fissure => .{ .from = 0.70, .to = 0.95, .distance = 0.33 },
            .earthpiercer => .{ .from = 0.60, .to = 0.84, .distance = 0.28 },
        };
    }
};

pub const KnifeMove = enum {
    right,
    left,
    cross,
    dart,

    pub fn commit(m: KnifeMove) f32 {
        return switch (m) {
            .right, .left, .cross => 0.56,
            .dart => 0.64,
        };
    }

    pub fn next(m: KnifeMove) ?KnifeMove {
        return switch (m) {
            .right => .left,
            .left => .cross,
            .cross, .dart => null,
        };
    }

    // Null cuts with both.
    pub fn side(m: KnifeMove) ?usize {
        return switch (m) {
            .right => 0,
            .left => 1,
            .cross, .dart => null,
        };
    }

    pub fn drive(m: KnifeMove) Drive {
        return switch (m) {
            .right => .{ .from = 0.20, .to = 0.95, .distance = 0.77 },
            .left => .{ .from = 0.10, .to = 0.95, .distance = 0.56 },
            .cross => .{ .from = 0.35, .to = 0.95, .distance = 0.71 },
            .dart => .{ .from = 0.58, .to = 1.0, .distance = 3.06 },
        };
    }
};

pub const BowMove = enum {
    shoot,

    pub fn commit(_: BowMove) f32 {
        return 0.80;
    }
};

pub const Drive = struct {
    from: f32,
    to: f32,
    distance: f32,

    pub fn between(d: Drive, before: f32, after: f32) f32 {
        return d.distance * (calc.ease(after, d.from, d.to) - calc.ease(before, d.from, d.to));
    }
};

pub fn commitOf(f: *const Foe) f32 {
    return switch (Breed.of(f.kind).?) {
        .bandit_lord => f.currentMove(LordMove).commit(),
        .bandit_cutthroat => f.currentMove(KnifeMove).commit(),
        .bandit_crossbowman => f.currentMove(BowMove).commit(),
    };
}

pub const swipe_tint = 0xf5e9ca;
pub const sides = [_]f32{ -1, 1 };
pub const greatsword_length: f32 = 1.34;
pub const pommel: f32 = -0.225;
const blade_start: f32 = 0.20;
pub const knife_length: f32 = 0.47;
pub const bow_nose: f32 = 0.50;
pub const string_rest: f32 = 0.34;
pub const string_drawn: f32 = 0.10;
const fore_grip: f32 = 0.27;
const main_grip: f32 = 0.06;
const off_grip: f32 = -0.12;
const hip_gap: f32 = 0.085;
const foot_gap: f32 = 0.135;
const ankle: f32 = 0.105;
const toe: f32 = 0.17;
const heel: f32 = 0.075;
const waist: f32 = 0.10;
pub const settle_time: f32 = 2.2;
pub const corpse_hold: f32 = 3.2;

pub const Tool = struct {
    at: V,
    // 0 points ahead, a quarter turn points up and past that points back.
    pitch: f32,
    yaw: f32 = 0,
    // Rolls the edge from leading a fall to leading a cut toward +x.
    turn: f32 = 0,

    // z runs up the blade and y is the edge that leads.
    pub fn frame(t: Tool) Frame {
        const sy = @sin(t.yaw);
        const cy = @cos(t.yaw);
        const sp = @sin(t.pitch);
        const cp = @cos(t.pitch);
        const along = v(sy * cp, sp, cy * cp);
        const falling = v(sy * sp, -cp, cy * sp);
        const across = v(cy, 0, -sy);
        const edge = falling.scale(@cos(t.turn)).add(across.scale(@sin(t.turn)));
        return .{ .origin = t.at, .x = edge.crossProduct(along), .y = edge, .z = along };
    }
};

const planted = [2]V{ v(-foot_gap, 0, -0.05), v(foot_gap, 0, 0.06) };

pub const Rig = struct {
    drop: f32 = 0,
    shift: V = calc.zero,
    lean: f32 = 0,
    roll: f32 = 0,
    hips: f32 = 0,
    twist: f32 = 0,
    nod: f32 = 0,
    gaze: f32 = 0,
    feet: [2]V = planted,
    tools: [2]Tool,
    // Where the off hand hangs while it holds nothing.
    free: V = v(0.30, 0.76, 0.06),
    grip: f32 = 0,
    draw: f32 = 1,
    eyes: f32 = 1,
    lay: f32 = 0,

    pub fn mix(a: Rig, b: Rig, t: f32) Rig {
        return model.blendRig(a, b, t);
    }

    fn step(r: *Rig, lead: f32, rear: f32, t: f32) void {
        r.feet[1] = r.feet[1].lerp(v(foot_gap + 0.03, 0, lead), t);
        r.feet[0] = r.feet[0].lerp(v(-foot_gap - 0.05, 0, rear), t);
    }
};

const off_belt = Tool{ .at = v(0.3, 0.8, 0), .pitch = 0 };

fn rest(breed: Breed, clock: f32) Rig {
    const breath = @sin(1.6 * clock);
    var r: Rig = switch (breed) {
        .bandit_lord => .{
            .lean = -0.04,
            .nod = 0.10,
            .grip = 1,
            .feet = .{ v(-0.17, 0, -0.02), v(0.17, 0, 0.05) },
            .tools = .{ .{ .at = v(0, 0.87 * greatsword_length, 0.31), .pitch = deg(-61) }, off_belt },
        },
        .bandit_cutthroat => .{
            .drop = 0.05,
            .lean = 0.10,
            .feet = .{ v(-0.15, 0, -0.08), v(0.15, 0, 0.09) },
            .tools = .{ .{ .at = v(-0.29, 0.70, 0.12), .pitch = deg(-28), .yaw = 0.3 }, .{ .at = v(0.28, 0.74, 0.14), .pitch = deg(-20), .yaw = -0.35 } },
        },
        .bandit_crossbowman => .{
            .lean = 0.02,
            .grip = 1,
            .tools = .{ .{ .at = v(-0.12, 0.82, 0.27), .pitch = deg(-34), .yaw = 0.65 }, off_belt },
        },
    };
    r.drop += 0.006 * breath;
    r.lean += 0.012 * breath;
    r.roll = 0.018 * @sin(0.7 * clock);
    return r;
}

fn carry(breed: Breed) Rig {
    return switch (breed) {
        .bandit_lord => .{ .lean = 0.04, .tools = .{ .{ .at = v(-0.20, 1.05, 0.27), .pitch = deg(142), .yaw = 0.10 }, off_belt } },
        .bandit_cutthroat => .{ .drop = 0.04, .lean = 0.12, .tools = .{ .{ .at = v(-0.29, 0.74, 0.12), .pitch = deg(-12), .yaw = 0.25 }, .{ .at = v(0.29, 0.74, 0.12), .pitch = deg(-12), .yaw = -0.25 } } },
        .bandit_crossbowman => .{ .lean = 0.05, .grip = 1, .tools = .{ .{ .at = v(-0.12, 0.86, 0.27), .pitch = deg(-24), .yaw = 0.7 }, off_belt } },
    };
}

fn guard(breed: Breed, clock: f32) Rig {
    const sway = @sin(3.1 * clock);
    const breath = @sin(3.1 * clock + 0.65);
    return switch (breed) {
        .bandit_lord => .{
            .drop = 0.055 - 0.016 * breath,
            .lean = 0.12 - 0.035 * breath,
            .nod = 0.015 * breath,
            .hips = -0.22,
            .twist = -0.30,
            .gaze = 0.22,
            .grip = 1,
            .feet = .{ v(-0.19, 0, -0.17), v(0.16, 0, 0.20) },
            .tools = .{ .{ .at = v(-0.18, 1.10 + 0.025 * sway, 0.29), .pitch = deg(101) + 0.045 * sway, .yaw = 0.48 }, off_belt },
        },
        .bandit_cutthroat => .{
            .drop = 0.135 + 0.012 * sway,
            .lean = 0.36,
            .nod = -0.18,
            .twist = 0.18,
            .feet = .{ v(-0.20, 0, 0.12), v(0.19, 0, -0.17) },
            .tools = .{ .{ .at = v(-0.22, 0.87 + 0.015 * sway, 0.40), .pitch = deg(34), .yaw = 0.45 }, .{ .at = v(0.27, 0.98 - 0.015 * sway, 0.22), .pitch = deg(52), .yaw = -0.5 } },
        },
        .bandit_crossbowman => .{
            .drop = 0.05,
            .lean = 0.08,
            .twist = -0.12,
            .gaze = 0.10,
            .grip = 1,
            .feet = .{ v(-0.16, 0, -0.14), v(0.15, 0, 0.13) },
            .tools = .{ .{ .at = v(-0.13, 0.86 + 0.008 * sway, 0.24), .pitch = deg(-46), .yaw = 0.62 }, off_belt },
        },
    };
}

fn dashing(breed: Breed) Rig {
    var r = guard(breed, 0);
    r.hips = 0;
    r.twist = 0;
    r.gaze = 0;
    switch (breed) {
        .bandit_lord => {
            r.drop = 0.05;
            r.lean = 0.16;
            r.nod = -0.10;
            r.grip = 0;
            r.tools[0] = .{ .at = v(-0.33, 0.86, 0.02), .pitch = deg(196), .yaw = 0.30 };
            r.free = v(0.28, 0.98, 0.20);
        },
        .bandit_cutthroat => {
            r.drop = 0.10;
            r.lean = 0.34;
            r.nod = -0.26;
            r.tools = .{ .{ .at = v(-0.32, 0.80, -0.18), .pitch = deg(192), .yaw = 0.35 }, .{ .at = v(0.32, 0.80, -0.18), .pitch = deg(192), .yaw = -0.35 } };
        },
        .bandit_crossbowman => {
            r.lean = 0.12;
            r.tools[0] = .{ .at = v(-0.10, 0.90, 0.27), .pitch = deg(30), .yaw = 0.75 };
        },
    }
    return r;
}

fn arc(points: [3]V, u: f32) V {
    return points[0].lerp(points[1], u).lerp(points[1].lerp(points[2], u), u);
}

fn swept(from: Tool, through: V, to: Tool, u: f32) Tool {
    return .{
        .at = arc(.{ from.at, through, to.at }, u),
        .pitch = lerp(from.pitch, to.pitch, u),
        .yaw = lerp(from.yaw, to.yaw, u),
        .turn = lerp(from.turn, to.turn, u),
    };
}

fn toward(a: Tool, b: Tool, t: f32) Tool {
    return model.blendRig(a, b, t);
}

fn lordAttack(r: *Rig, move: LordMove, t: f32) void {
    const commit = move.commit();
    const raise = calc.ease(t, 0, 0.82 * commit);
    const tension = calc.window(t, 0.55 * commit, commit, commit, commit + 0.12);
    const drive = calc.ease(t, commit - 0.08, 0.94);
    const ribs = calc.ease(t, commit - 0.03, 1);
    const swing = calc.ramp(t, commit, 1);
    const hands = calc.ease(swing, 0, 1);
    const edge = swing * swing * (2.3 - 1.3 * swing);
    const crouch = calc.window(t, 0, 0.32 * commit, 0.35 * commit, 0.86 * commit);
    r.grip = lerp(r.grip, 1, calc.ease(t, 0, 0.2));
    r.gaze *= 1 - raise;
    if (move == .earthpiercer) {
        const turn = calc.ease(t, 0.05, 0.48);
        const high = Tool{ .at = v(-0.06, 1.64 + 0.055 * tension, 0.40), .pitch = deg(-62), .yaw = -1.06 };
        const buried = Tool{ .at = v(0, 1.14, 0.66), .pitch = deg(-84) };
        const invert = calc.window(t, 0.03, 0.27, 0.40, 0.67);
        r.tools[0] = swept(r.tools[0], v(-0.44, 1.03, 0.45), high, turn);
        r.tools[0].yaw -= 0.95 * invert;
        r.tools[0].at.y -= 0.19 * invert;
        if (swing > 0) r.tools[0] = swept(high, v(0, 1.57, 0.65), buried, edge);
        r.twist = lerp(r.twist, 0, raise) - 0.44 * crouch;
        r.hips *= 1 - raise;
        r.lean = lerp(lerp(r.lean, -0.07, raise), 0.63, ribs) + 0.12 * crouch;
        r.drop = lerp(lerp(r.drop, 0, raise), 0.25, drive) + 0.09 * crouch;
        r.nod = lerp(0.23 * raise, 0.06, ribs);
        r.roll = 0.15 * invert;
        r.shift = v(-0.08 * invert, 0, lerp(-0.045 * raise, 0.14, drive));
        r.step(0.35, -0.26, raise);
        return;
    }
    if (move == .sweep) {
        const load = Tool{ .at = v(-0.32, 0.96, 0.16), .pitch = deg(10), .yaw = -2.15 - 0.10 * tension, .turn = 0.5 * std.math.pi };
        const through = Tool{ .at = v(0.32, 0.84, 0.20), .pitch = deg(-14), .yaw = 1.95, .turn = 0.5 * std.math.pi };
        r.tools[0] = toward(r.tools[0], load, raise);
        if (swing > 0) {
            r.tools[0] = swept(load, v(0, 0.74, 0.68), through, hands);
            r.tools[0].yaw = lerp(load.yaw, through.yaw, edge);
        }
        r.twist = lerp(lerp(r.twist, -0.92, raise), 0.85, ribs);
        r.hips = lerp(lerp(r.hips, -0.45, raise), 0.42, drive);
        r.gaze = lerp(0.62 * raise, -0.45, ribs);
        r.lean = lerp(lerp(r.lean, 0.06, raise), 0.36, ribs);
        r.drop = lerp(lerp(r.drop, 0.12, raise), 0.19, drive);
        r.step(0.30, -0.24, raise);
        r.shift = v(lerp(-0.06 * raise, 0.07, drive), 0, lerp(-0.06 * raise, 0.09, drive));
        return;
    }
    const left: f32 = if (move == .second_cleave) 1 else 0;
    const side = lerp(-1, 1, left);
    const deep: f32 = if (move == .fissure) 1 else 0;
    const load = Tool{
        .at = v(lerp(-0.11, 0.14, left), lerp(1.68, 1.76, deep), 0.25 - 0.04 * tension),
        .pitch = deg(lerp(116, 108, deep)) + 0.09 * tension,
        .yaw = lerp(0.12, -0.40, left),
    };
    const through = Tool{
        .at = v(lerp(0.02, -0.10, left), lerp(0.76, 0.84, deep), lerp(0.56, 0.60, deep)),
        .pitch = deg(lerp(-35, -45, deep)),
        .yaw = lerp(-0.05, 0.22, left),
    };
    r.tools[0] = toward(r.tools[0], load, raise);
    if (swing > 0) {
        r.tools[0] = swept(load, v(0, 1.40, 0.80), through, hands);
        r.tools[0].pitch = lerp(load.pitch, through.pitch, edge);
    }
    r.twist = lerp(lerp(r.twist, 0.32 * side, raise), -0.16 * side, ribs);
    r.hips = lerp(lerp(r.hips, 0.16 * side, raise), -0.12 * side, drive);
    r.lean = lerp(lerp(r.lean, -0.15 - 0.05 * deep, raise) - 0.04 * tension, lerp(0.72, 0.84, deep), ribs) + 0.11 * crouch;
    r.nod = lerp(lerp(r.nod, 0.12, raise), -0.22, hands);
    r.drop = lerp(lerp(r.drop, 0, raise), lerp(0.20, 0.26, deep), drive) + 0.08 * crouch;
    r.shift = v(lerp(-0.04 * raise, 0.05, drive), 0, lerp(-0.07 * raise - 0.02 * tension, 0.12, drive));
    const short = move == .cleave or move == .second_cleave;
    const gather: f32 = if (short) 0.10 else -0.20;
    r.step(lerp(0.16, 0.42, calc.ease(t, commit - 0.16, 0.95)), lerp(gather, -0.32, drive), if (short) calc.ease(t, 0, 0.4) else raise);
    const wind = calc.window(t, 0.10 * commit, 0.72 * commit, 0.91 * commit, commit + 0.36 * (1 - commit));
    const sword = &r.tools[0];
    if (move == .fissure) {
        sword.at.x += 0.11 * wind;
        sword.at.y -= 0.34 * crouch;
        sword.at.z += 0.12 * wind;
        sword.pitch -= deg(26) * wind + deg(38) * crouch;
        r.twist += 0.32 * wind;
        r.roll -= 0.28 * hands;
        r.drop += 0.10 * crouch;
        r.nod += 0.22 * crouch;
    } else {
        const stride: f32 = if (move == .stride_cleave) 1 else 0;
        sword.at.x += side * 0.15 * wind;
        sword.at.z += 0.06 * wind + 0.045 * crouch;
        sword.at.y -= lerp(0.10, 0.31, stride) * wind;
        sword.pitch += deg(lerp(12, 28, stride)) * wind;
        sword.yaw -= side * 0.58 * wind;
        r.twist += side * 0.23 * wind;
        r.roll -= side * 0.13 * wind;
        r.shift.x += (side * 0.085 + 0.04) * wind;
        r.gaze -= side * 0.20 * wind;
    }
}

fn knifeAttack(r: *Rig, move: KnifeMove, t: f32) void {
    const commit = move.commit();
    const load = calc.ease(t, 0, 0.88 * commit);
    const u = calc.ramp(t, commit, 1);
    const cut = u * (2 - u);
    switch (move) {
        .right, .left => {
            const i = move.side().?;
            const s = sides[i];
            const wound = Tool{ .at = v(0.42 * s, 1.17, 0.04), .pitch = deg(24), .yaw = 2.1 * s, .turn = -0.5 * std.math.pi * s };
            const spent = Tool{ .at = v(-0.12 * s, 0.93, 0.40), .pitch = deg(-14), .yaw = -1.35 * s, .turn = -0.5 * std.math.pi * s };
            r.tools[i] = toward(r.tools[i], wound, load);
            if (u > 0) r.tools[i] = swept(wound, v(0.20 * s, 1.04, 0.72), spent, cut);
            const other = &r.tools[1 - i];
            other.* = toward(other.*, .{ .at = v(-0.26 * s, 1.02, 0.16), .pitch = deg(62), .yaw = 0.4 * s }, load);
            r.twist = lerp(lerp(r.twist, 0.62 * s, load), -0.66 * s, cut);
            r.hips = lerp(0.2 * s * load, -0.28 * s, cut);
            r.gaze = -0.5 * r.twist;
            r.lean = lerp(lerp(r.lean, 0.24, load), 0.50, cut);
            r.roll = 0.10 * s * load * (1 - cut);
            r.drop = lerp(r.drop, 0.15, cut);
            const ahead = r.feet[1 - i];
            const back = r.feet[i];
            r.feet[1 - i] = ahead.lerp(v(ahead.x, 0, -0.16), load);
            r.feet[i] = back.lerp(v(back.x, 0, 0.30), load);
        },
        .cross => {
            for (&r.tools, sides) |*tool, s| {
                const high = Tool{ .at = v(0.38 * s, 1.34, 0.16), .pitch = deg(104), .yaw = 0.8 * s };
                const spent = Tool{ .at = v(-0.12 * s, 0.84, 0.44), .pitch = deg(-30), .yaw = -0.85 * s };
                tool.* = toward(tool.*, high, load);
                if (u > 0) tool.* = swept(high, v(0.14 * s, 1.24, 0.72), spent, cut);
            }
            r.twist *= 1 - load;
            r.lean = lerp(lerp(r.lean, -0.06, load), 0.66, cut);
            r.nod = lerp(r.nod * (1 - load), -0.30, cut);
            r.drop = lerp(lerp(r.drop, 0.04, load), 0.20, cut);
            r.step(0.32, -0.20, load);
        },
        .dart => {
            for (&r.tools, sides) |*tool, s| {
                const drawn = Tool{ .at = v(0.30 * s, 0.82, -0.14), .pitch = deg(4), .yaw = -0.16 * s, .turn = -0.5 * std.math.pi * s };
                const thrust = Tool{ .at = v(0.09 * s, 0.98 + 0.04 * s, 0.68), .pitch = deg(-3), .yaw = -0.05 * s, .turn = -0.5 * std.math.pi * s };
                tool.* = toward(tool.*, drawn, load);
                if (u > 0) tool.* = toward(drawn, thrust, calc.ease(u, 0, 0.45));
            }
            r.twist *= 1 - load;
            r.lean = lerp(lerp(r.lean, 0.58, load), 0.82, u);
            r.nod = lerp(r.nod, -0.52, load);
            r.drop = lerp(lerp(r.drop, 0.27, load), 0.17, u);
            r.shift = v(0, 0, lerp(-0.08 * load, 0.08, u));
            r.step(0.30, -0.30, load);
        },
    }
}

fn aimed(r: Rig, pitch: f32, kick: f32) Rig {
    var out = r;
    out.drop = 0.06;
    out.lean = 0.05 - 0.10 * kick;
    out.twist = -0.42;
    out.hips = -0.30;
    out.gaze = 0.40;
    out.nod = 0.02;
    out.grip = 1;
    out.draw = r.draw;
    out.step(0.20, -0.22, 1);
    out.tools[0] = .{ .at = v(-0.09, 1.21 + 0.035 * kick, 0.27 - 0.09 * kick), .pitch = pitch + 0.16 * kick };
    return out;
}

// `t` is the share of the reload that has passed.
fn reloading(r: *Rig, t: f32) void {
    const bent = calc.window(t, 0.10, 0.26, 0.82, 0.98);
    const pull = calc.ease(t, 0.34, 0.68);
    r.tools[0] = toward(r.tools[0], .{ .at = v(-0.05, 0.80, 0.30), .pitch = deg(-58), .yaw = 0.12 }, bent);
    r.drop += 0.05 * bent;
    r.lean += (0.16 - 0.14 * calc.window(t, 0.34, 0.6, 0.66, 0.8)) * bent;
    r.nod += 0.26 * bent;
    r.gaze *= 1 - bent;
    r.draw = pull;
    const cord = r.tools[0].frame().point(v(0.02, 0.05, lerp(string_rest, string_drawn, pull)));
    r.free = cord.lerp(v(0.30, 0.78, 0.10), calc.window(t, 0.70, 0.76, 0.80, 0.90));
    r.grip = 1 - calc.window(t, 0.14, 0.30, 0.84, 0.97);
}

fn slumped(breed: Breed, sway: f32) Rig {
    var r = Rig{
        .drop = 0.13,
        .lean = 0.42,
        .roll = 0.13 * sway,
        .nod = 0.42,
        .feet = .{ v(-0.19, 0, -0.08), v(0.19, 0, 0.12) },
        .tools = .{ .{ .at = v(-0.27 + 0.04 * sway, 0.60, 0.30), .pitch = deg(-52), .yaw = 0.2 }, .{ .at = v(0.28 + 0.04 * sway, 0.62, 0.26), .pitch = deg(-55), .yaw = -0.2 } },
        .free = v(0.30 + 0.05 * sway, 0.66, 0.24),
    };
    if (breed == .bandit_lord) r.tools[0] = .{ .at = v(-0.20 + 0.05 * sway, 0.90, 0.46), .pitch = deg(-43), .yaw = -0.1 };
    return r;
}

fn reeling(breed: Breed) Rig {
    return switch (breed) {
        .bandit_lord => .{
            .lean = -0.26,
            .drop = 0.05,
            .twist = -0.34,
            .nod = -0.10,
            .feet = .{ v(-0.18, 0, -0.26), v(0.16, 0, 0.12) },
            .tools = .{ .{ .at = v(-0.38, 1.02, 0.18), .pitch = deg(66), .yaw = -0.7 }, off_belt },
            .free = v(0.42, 1.12, 0.12),
        },
        .bandit_cutthroat, .bandit_crossbowman => .{
            .lean = -0.34,
            .drop = 0.06,
            .twist = 0.38,
            .nod = -0.16,
            .feet = .{ v(-0.17, 0, -0.24), v(0.17, 0, 0.10) },
            .tools = .{ .{ .at = v(-0.40, 1.02, 0.14), .pitch = deg(50), .yaw = -0.9 }, .{ .at = v(0.40, 1.10, 0.10), .pitch = deg(58), .yaw = 0.9 } },
            .free = v(0.42, 1.10, 0.10),
        },
    };
}

fn tucked(breed: Breed) Rig {
    var r = Rig{
        .drop = 0.40,
        .lean = 1.28,
        .nod = 0.55,
        .feet = .{ v(-0.10, 0.10, 0.10), v(0.10, 0.10, 0.10) },
        .tools = .{ .{ .at = v(-0.24, 0.46, 0.30), .pitch = 0, .yaw = -1.35 }, .{ .at = v(0.24, 0.46, 0.30), .pitch = 0, .yaw = 1.35 } },
        .free = v(0.20, 0.42, 0.30),
    };
    if (breed == .bandit_crossbowman) r.tools[0] = .{ .at = v(-0.06, 0.56, 0.30), .pitch = 0, .yaw = 1.35 };
    return r;
}

fn fallen(breed: Breed, age: f32, fate: u32) Rig {
    const lord = breed == .bandit_lord;
    const loose = calc.scatter(fate % 509) - 0.5;
    const knees_at: f32 = if (lord) 0.55 else 0.26;
    const falls: [2]f32 = if (lord) .{ 1.25, 1.80 } else .{ 0.24, 0.72 };
    const down = calc.plunge(calc.ramp(age, falls[0], falls[1]), 0);
    const bounce = calc.window(age, falls[1], falls[1] + 0.07, falls[1] + 0.08, falls[1] + 0.26);
    const kneeling = Rig{
        .drop = 0.44,
        .lean = 0.34,
        .nod = 0.48,
        .feet = .{ v(-0.13, 0.03, -0.42), v(0.15, 0, 0.10) },
        .grip = if (lord) 1 else 0,
        .tools = if (lord)
            .{ .{ .at = v(0, 1.02, 0.50), .pitch = deg(-100) }, off_belt }
        else
            .{ .{ .at = v(-0.30, 0.46, 0.30), .pitch = deg(-40), .yaw = -0.5 }, .{ .at = v(0.30, 0.46, 0.30), .pitch = deg(-40), .yaw = 0.5 } },
        .free = v(0.24, 0.52, 0.28),
    };
    const reach = physiqueLeg(breed);
    const prone = Rig{
        .drop = physique(breed).hip - 0.125 - 0.04 * bounce,
        .shift = v(0, 0, -0.10),
        .lean = 1.50,
        .roll = 0.05 * loose,
        .hips = 0.10 * loose,
        .twist = 0.22 * loose,
        .nod = -0.06,
        .gaze = 0.5 * loose,
        .feet = .{ v(-0.15 - 0.05 * loose, 0.02, -0.10 - 0.93 * reach), v(0.17 - 0.05 * loose, 0.02, -0.10 - 0.86 * reach) },
        .tools = .{ .{ .at = v(-0.42, 0.06, 0.66 + 0.1 * loose), .pitch = deg(0), .yaw = -0.55 + 0.5 * loose, .turn = 1.45 }, .{ .at = v(0.42, 0.06, 0.52 - 0.1 * loose), .pitch = 0, .yaw = 0.8 + 0.4 * loose, .turn = 1.45 } },
        .free = v(0.36, 0.06, 0.62),
        .lay = 1,
    };
    var r = reeling(breed).mix(kneeling, calc.ease(age, 0.06, knees_at)).mix(prone, down);
    r.lay = down;
    r.eyes = 1 - calc.ease(age, falls[1] - 0.12, falls[1] + 0.5);
    return r;
}

fn physiqueLeg(breed: Breed) f32 {
    const p = physique(breed);
    return p.thigh + p.shin;
}

const Beat = enum { calm, ready, windup, recover, stagger, stunned, slain };

const Key = struct {
    beat: Beat = .calm,
    move: u8 = 0,

    fn of(f: *const Foe) Key {
        if (f.slain != null) return .{ .beat = .slain };
        return switch (f.state) {
            .windup => .{ .beat = .windup, .move = f.blow },
            .recover => .{ .beat = .recover, .move = f.blow },
            .stagger, .fallen => .{ .beat = .stagger },
            .stunned => .{ .beat = .stunned },
            .idle, .returning => .{},
            .chase, .fleeing, .crouch, .dash => .{ .beat = .ready },
        };
    }

    fn blendFrom(to: Key, from: Key) f32 {
        return switch (to.beat) {
            .windup => 0.17,
            .recover => if (from.beat == .windup and from.move == to.move) 0 else 0.12,
            .stagger, .slain => 0.10,
            .stunned => 0.18,
            .calm, .ready => if (from.beat == .recover) 0.10 else 0.26,
        };
    }
};

// In world space, with `at.y` measured above the ground under him.
const Sole = struct {
    at: V,
    yaw: f32,
    pitch: f32 = 0,
    from: V = calc.zero,
    from_yaw: f32 = 0,
    from_pitch: f32 = 0,
    age: ?f32 = null,
};

pub const Tumble = struct {
    dir: V,
    age: f32 = 0,

    pub fn progress(t: Tumble) f32 {
        return t.age / hero_action.roll_time;
    }
};

pub const Motion = struct {
    gait: Gait = .{},
    last: V,
    last_face: V,
    soles: [2]Sole,
    shown: Rig,
    from: Rig,
    since: f32 = 0,
    blend: f32 = 0,
    key: Key = .{},
    clock: f32,
    roll: ?Tumble = null,
    roll_wait: f32 = 0,
    sprint_wait: f32 = 0,
    alarm: f32 = 0,
    circle: f32 = 1,
    circle_time: f32 = 0,
    pause: f32 = 0,
    follow_up: ?LordMove = null,
    links: u8 = 0,
    fleeing: bool = false,
    aim_pitch: f32 = 0,

    const step_time: f32 = 0.17;
    const step_gap: f32 = 0.12;
    const step_turn: f32 = 0.42;

    pub fn init(f: *const Foe) Motion {
        const breed = Breed.of(f.kind).?;
        const clock = f.idleClock(0);
        const rig = rest(breed, clock);
        var soles: [2]Sole = undefined;
        const outer = ground(f);
        for (&soles, rig.feet, sides) |*sole, at, s| sole.* = .{ .at = outer.point(at), .yaw = calc.yawOf(f.face) + toeOut(s) };
        for (&soles) |*sole| sole.at.y = 0;
        return .{ .gait = .{ .size = physique(breed).scale }, .last = f.pos, .last_face = f.face, .soles = soles, .shown = rig, .from = rig, .clock = clock, .circle = if (calc.scatter(@intFromFloat(@abs(97 * clock))) < 0.5) -1 else 1 };
    }

    pub fn evading(m: *const Motion, f: *const Foe) bool {
        const roll = m.roll orelse return false;
        return !struckDown(f) and roll.progress() < hero_action.roll_recovery_start;
    }

    fn struckDown(f: *const Foe) bool {
        return f.hp == 0 or f.state.disrupted();
    }

    fn mixed(m: *const Motion, goal: Rig) Rig {
        return m.from.mix(goal, if (m.blend == 0) 1 else calc.ease(m.since, 0, m.blend));
    }

    // A shove slides him without turning into steps.
    pub fn carried(m: *Motion, f: *const Foe, drift: V) void {
        m.last = m.last.add(drift);
        m.follow(f);
    }

    pub fn follow(m: *Motion, f: *const Foe) void {
        const scale = physique(Breed.of(f.kind).?).scale;
        const delta = f.pos.subtract(m.last).scale(1 / scale);
        m.clock += if (f.slain == null) tick else 0;
        if (m.roll) |*roll| if (struckDown(f)) {
            roll.age += tick;
            if (roll.progress() >= 1) m.roll = null;
        };
        const progress: f32 = if (m.roll) |roll| roll.progress() else 1;
        const rolling = progress < hero_action.roll_landing;
        const traveling = calc.lengthXZ(delta) > 0.5 * tick;
        const braced = f.kind == .bandit_lord and f.state == .windup and !f.using(LordMove, .stride_cleave);
        const walking = traveling and !braced and !rolling and f.hp > 0 and !f.state.disrupted();
        m.gait.step(delta, f.face, m.last_face, .{ .walking = walking }, if (rolling) calc.arch(progress) else 0, m.clock, tick);
        const key = Key.of(f);
        if (std.meta.eql(key, m.key)) {
            m.since += tick;
        } else {
            m.blend = if (f.kind == .bandit_lord and key.beat == .windup and m.key.beat == .recover) 0.32 else key.blendFrom(m.key);
            m.from = m.shown;
            m.since = 0;
            m.key = key;
        }
        m.shown = m.mixed(target(f, m, m.clock));
        for (0..2) |i| if (rolling) m.carrySole(f, i) else m.moveSole(f, i, walking, delta);
        m.last = f.pos;
        m.last_face = f.face;
    }

    fn carrySole(m: *Motion, f: *const Foe, i: usize) void {
        const at = ground(f).point(planted[i]);
        m.soles[i] = .{ .at = v(at.x, 0, at.z), .yaw = calc.yawOf(f.face) + toeOut(sides[i]) };
    }

    fn moveSole(m: *Motion, f: *const Foe, i: usize, walking: bool, delta: V) void {
        const sole = &m.soles[i];
        const outer = ground(f);
        const scale = physique(Breed.of(f.kind).?).scale;
        const facing = calc.yawOf(f.face) + toeOut(sides[i]);
        const cleaving = f.kind == .bandit_lord and f.state == .windup and switch (f.currentMove(LordMove)) {
            .cleave, .second_cleave, .stride_cleave => true,
            else => false,
        };
        const plant: f32 = if (i == 1) 0.12 else -0.02;
        const landing = cleaving and f.timer <= step_time + plant;
        if (walking and !landing) {
            const path = strideSole(&m.gait, i);
            const at = outer.point(path.at);
            sole.at = sole.at.lerp(v(at.x, path.at.y, at.z), m.gait.moving);
            sole.pitch = lerp(sole.pitch, path.pitch, m.gait.moving);
            sole.yaw += calc.wrapAngle(facing - sole.yaw) * m.gait.moving;
            sole.age = null;
            return;
        }
        const want = m.shown.feet[i];
        if (cleaving and !landing and f.timer < 0.40 and sole.age == null and sole.at.y < 0.004) return;
        const lead_time = if (cleaving) @min(0.05, @max(0, f.timer - 0.06)) else 0.4 * step_time;
        const travel = if (f.state == .windup) delta.scale(scale * lead_time / tick) else calc.zero;
        const lead = outer.point(want).add(travel);
        const goal = v(lead.x, want.y, lead.z);
        if (sole.age == null) {
            const gap = calc.distXZ(sole.at, goal) / scale;
            const airborne = @abs(sole.at.y - want.y) > 0.004;
            const busy = m.soles[1 - i].age != null;
            const turn = @abs(calc.wrapAngle(facing - sole.yaw));
            if (!airborne and (gap < step_gap and turn < step_turn or busy and gap < 3 * step_gap and !landing)) {
                sole.pitch = 0;
                return;
            }
            sole.age = 0;
            sole.from = sole.at;
            sole.from_yaw = sole.yaw;
            sole.from_pitch = sole.pitch;
        }
        sole.age.? += tick;
        const t = calc.ease(sole.age.?, 0, step_time);
        sole.at = sole.from.lerp(goal, t);
        sole.at.y += 0.075 * calc.arch(t);
        sole.yaw = sole.from_yaw + calc.wrapAngle(facing - sole.from_yaw) * t;
        sole.pitch = sole.from_pitch * (1 - t);
        if (t == 1) sole.age = null;
    }
};

fn toeOut(side: f32) f32 {
    return 0.20 * side;
}

pub fn ground(f: *const Foe) Frame {
    return model.frameOf(f.pos, f.face).scaled(physique(Breed.of(f.kind).?).scale);
}

const Boot = struct { at: V, yaw: f32 = 0, pitch: f32 = 0 };

// A boot on the ground slides back exactly as fast as the body moves on.
pub fn strideSole(g: *const Gait, i: usize) Boot {
    const speed = @max(0.4, g.speed);
    const cycle = g.cycle(speed);
    const half = lerp(0.34, 0.16, @abs(g.lateral));
    const stance = @min(0.60, 2 * half / cycle);
    const reach = 0.5 * stance * cycle;
    const phase = @mod(g.gait + 0.5 * number(i), 1);
    const run = g.run();
    const swing = calc.ramp(phase, stance, 1);
    const ahead = if (phase < stance) reach - phase * cycle else swung: {
        const u = swing;
        const slope = -0.55 * cycle * (1 - stance);
        const rising = u * u * (3 - 2 * u);
        break :swung lerp(-reach, reach, rising) + slope * (u * (1 - u) * (1 - u) - u * u * (1 - u));
    };
    const heading = v(-g.lateral, 0, g.forward);
    const length = @max(0.2, calc.lengthXZ(heading));
    const forward = g.forward / length;
    const push = calc.ease(phase, 0.55 * stance, stance);
    const pitch = if (phase < stance) -0.58 * push else lerp(-0.58, 0.20, calc.ease(swing, 0.25, 0.92)) * (1 - calc.ease(swing, 0.92, 1));
    return .{
        .at = v(sides[i] * lerp(foot_gap, 0.085, run) + heading.x / length * ahead, (0.085 + 0.16 * run) * calc.arch(swing), heading.z / length * ahead),
        .yaw = toeOut(sides[i]),
        .pitch = pitch * forward,
    };
}

fn target(f: *const Foe, m: ?*const Motion, clock: f32) Rig {
    const breed = Breed.of(f.kind).?;
    if (f.slain) |age| return fallen(breed, @min(age, settle_time), f.fate);
    const gait: Gait = if (m) |own| own.gait else .{};
    const alert = 1 - f.calmBlend();
    var r = rest(breed, clock);
    if (gait.moving != 0) r = r.mix(carry(breed), gait.moving);
    fidget(&r, breed, f.fidgetWeight(), clock);
    if (alert != 0) {
        r = r.mix(guard(breed, clock), alert);
        const dash = alert * gait.run() * gait.moving;
        if (dash != 0) r = r.mix(dashing(breed), dash);
    }
    if (breed == .bandit_crossbowman) {
        const left = f.wait(BowMove, .shoot).*;
        if (left > 0) reloading(&r, 1 - left / f.blowFor(BowMove, .shoot).cooldown);
        if (f.state == .recover) r.draw = 0;
    }
    switch (f.state) {
        .windup => attack(&r, f, m, f.attackProgress()),
        .recover => {
            const settled = r;
            attack(&r, f, m, 1);
            recovering(&r, f, settled);
        },
        .stagger, .fallen => r = r.mix(reeling(breed), f.recoil().kick),
        .stunned => r = r.mix(slumped(breed, f.stunSway()), f.stunWeight()),
        .idle, .chase, .fleeing, .returning, .crouch, .dash => {},
    }
    return r;
}

fn attack(r: *Rig, f: *const Foe, m: ?*const Motion, t: f32) void {
    switch (Breed.of(f.kind).?) {
        .bandit_lord => lordAttack(r, f.currentMove(LordMove), t),
        .bandit_cutthroat => knifeAttack(r, f.currentMove(KnifeMove), t),
        .bandit_crossbowman => {
            r.draw = 1;
            const steady = calc.window(t, 0.12, 0.42, 1.1, 1.2);
            r.* = r.mix(aimed(r.*, if (m) |own| own.aim_pitch else 0, 0), steady);
        },
    }
}

fn recovering(r: *Rig, f: *const Foe, settled: Rig) void {
    const t = f.recoverProgress();
    const spent = r.*;
    switch (Breed.of(f.kind).?) {
        .bandit_lord => switch (f.currentMove(LordMove)) {
            .cleave, .second_cleave, .stride_cleave => {
                const catch_weight = calc.window(t, 0, 0.10, 0.13, 0.38);
                const rebound = calc.window(t, 0.12, 0.28, 0.29, 0.47);
                r.* = spent.mix(settled, calc.ease(t, 0.26, 0.97));
                r.drop += 0.045 * catch_weight;
                r.lean += 0.065 * catch_weight;
                r.nod += 0.19 * catch_weight - 0.12 * rebound;
                r.roll += 0.09 * std.math.sign(spent.twist) * catch_weight;
                r.tools[0] = toward(spent.tools[0], settled.tools[0], calc.ease(t, 0.34, 1));
                r.tools[0].pitch += deg(5) * rebound;
                r.tools[0].at.z -= 0.12 * calc.window(t, 0.25, 0.55, 0.57, 0.92);
            },
            .sweep => {
                const follow = calc.window(t, 0, 0.13, 0.15, 0.47);
                r.* = spent.mix(settled, calc.ease(t, 0.16, 1));
                r.twist += 0.14 * follow;
                r.shift.x += 0.04 * follow;
                r.roll -= 0.12 * follow;
                r.tools[0].at.z += 0.18 * calc.window(t, 0.27, 0.60, 0.70, 0.94);
                r.tools[0].yaw = lerp(spent.tools[0].yaw, settled.tools[0].yaw, calc.ease(t, 0.45, 1)) + 0.22 * follow;
                r.tools[0].pitch = lerp(spent.tools[0].pitch, settled.tools[0].pitch, calc.ease(t, 0.15, 0.85));
            },
            .fissure, .earthpiercer => {
                const sink = calc.window(t, 0, 0.055, 0.08, 0.21);
                const pull = 0.55 * calc.window(t, 0.13, 0.26, 0.28, 0.39) + calc.window(t, 0.41, Stuck.free, Stuck.free, 0.83);
                r.* = spent.mix(settled, calc.ease(t, Stuck.free, 1));
                r.lean -= 0.17 * pull;
                r.roll -= 0.08 * sink;
                r.shift.z -= 0.055 * pull;
                r.drop += 0.055 * sink - 0.045 * pull;
                r.nod -= 0.12 * pull;
                const lift = calc.ease(t, Stuck.free, 0.76);
                const rise = lift * (1 - calc.ease(t, 0.76, 0.92));
                r.drop -= 0.09 * rise;
                r.shift.z += 0.055 * rise;
                var clear = spent.tools[0];
                clear.at = clear.at.subtract(clear.frame().z.scale(0.27 * lift));
                r.tools[0] = swept(clear, v(-0.24, 1.42, 0.50), settled.tools[0], calc.ease(t, 0.74, 1));
                if (f.using(LordMove, .earthpiercer)) r.tools[0].yaw -= 1.45 * calc.window(t, 0.74, 0.84, 0.86, 1);
            },
        },
        .bandit_cutthroat => {
            const link = f.currentMove(KnifeMove).next() != null;
            r.* = spent.mix(settled, if (link) 0.30 * calc.ease(t, 0, 1) else calc.ease(t, 0.18, 1));
        },
        .bandit_crossbowman => {
            r.* = r.mix(aimed(r.*, spent.tools[0].pitch, 1), calc.window(t, 0, 0.09, 0.12, 0.42));
            r.* = r.mix(settled, calc.ease(t, 0.40, 1));
            r.draw = 0;
        },
    }
}

pub const Stuck = struct {
    // Share of the recovery the sword stays in the ground.
    pub const free: f32 = 0.66;
};

fn fidget(r: *Rig, breed: Breed, weight: f32, clock: f32) void {
    if (weight == 0) return;
    const t = @mod(clock, switch (breed) {
        .bandit_lord => @as(f32, 8.1),
        .bandit_cutthroat => 4.7,
        .bandit_crossbowman => 6.2,
    });
    const look = calc.window(t, 0.8, 1.2, 1.9, 2.3) - calc.window(t, 2.6, 3.0, 3.4, 3.8);
    r.gaze += 0.34 * weight * look;
    switch (breed) {
        .bandit_lord => {
            const shrug = calc.window(t, 5.0, 5.5, 5.7, 6.4);
            r.roll += 0.06 * weight * shrug;
            r.shift.x += 0.035 * weight * shrug;
        },
        .bandit_cutthroat => {
            const flick = calc.window(t, 0.4, 0.62, 0.70, 0.98);
            const second = calc.window(t, 1.0, 1.22, 1.30, 1.6);
            r.tools[0].pitch += 1.9 * weight * flick;
            r.tools[0].at.y += 0.14 * weight * flick;
            r.tools[1].pitch += 1.9 * weight * second;
            r.tools[1].at.y += 0.12 * weight * second;
            r.shift.x += 0.03 * weight * (flick - second);
        },
        .bandit_crossbowman => {
            const check = calc.window(t, 3.9, 4.3, 5.0, 5.5);
            r.tools[0].pitch += 0.45 * weight * check;
            r.tools[0].at.y += 0.08 * weight * check;
            r.nod += 0.24 * weight * check;
        },
    }
}

pub const Pose = struct {
    pos: V,
    face: V,
    breed: Breed,
    fitting: wardrobe.Fitting = .{},
    rig: Rig,
    gait: Gait = .{},
    boots: ?[2]Boot = null,
    tumble: f32 = 0,
    curl: f32 = 0,
    lit: u24,
    seed: u32 = 0,

    pub fn of(f: *const Foe, time: f32) Pose {
        const breed = Breed.of(f.kind).?;
        const m: ?*const Motion = if (f.bandit_motion) |*own| own else null;
        const clock = if (m) |own| own.clock else f.lifeClock(time);
        const goal = target(f, m, clock);
        var p = Pose{ .pos = f.pos, .face = f.face, .breed = breed, .fitting = f.fitting, .rig = goal, .lit = breed.part(.eyes).pigment() };
        if (m) |own| {
            if (std.meta.eql(own.key, Key.of(f))) {
                p.rig = own.mixed(goal);
            } else if (breed == .bandit_lord and f.state == .windup and f.attackProgress() == 0) {
                p.rig = own.shown;
            }
            p.gait = own.gait;
            if (breed == .bandit_lord) switch (f.state) {
                .windup => p.gait.moving *= 1 - calc.ease(f.attackProgress(), commitOf(f), 1),
                .recover => p.gait.moving = 0,
                else => {},
            };
            p.boots = localBoots(f, &own.soles);
            if (own.roll) |roll| p.tuck(roll);
        }
        p.flinch(f);
        return p;
    }

    pub fn resting(breed: Breed, pos: V, face: V, fitting: wardrobe.Fitting, clock: f32) Pose {
        return .{ .pos = pos, .face = face, .breed = breed, .fitting = fitting, .rig = rest(breed, clock), .lit = breed.part(.eyes).pigment() };
    }

    fn localBoots(f: *const Foe, prints: *const [2]Sole) [2]Boot {
        const scale = physique(Breed.of(f.kind).?).scale;
        const x = calc.rightXZ(f.face);
        const yaw = calc.yawOf(f.face);
        var out: [2]Boot = undefined;
        for (&out, prints) |*foot, sole| {
            const away = sole.at.subtract(f.pos);
            foot.* = .{ .at = v(calc.dotXZ(away, x) / scale, sole.at.y, calc.dotXZ(away, f.face) / scale), .yaw = calc.wrapAngle(sole.yaw - yaw), .pitch = sole.pitch };
        }
        return out;
    }

    fn flinch(p: *Pose, f: *const Foe) void {
        if (f.slain != null) return;
        const hit = f.recoil();
        const jolt = f.hitFlinch();
        p.rig.nod += 0.15 * hit.rebound - 0.24 * hit.follow - 0.13 * jolt;
        p.rig.lean -= 0.10 * jolt;
        p.rig.roll -= 0.17 * hit.side;
        p.rig.twist += 0.24 * hit.side;
        p.rig.free = p.rig.free.add(v(0.06, 0.10, 0).scale(hit.follow));
    }

    fn tuck(p: *Pose, r: Tumble) void {
        const t = r.progress();
        const yaw = calc.angleXZ(p.face, r.dir);
        const turned = calc.window(t, 0, 0.10, 0.68, 1);
        p.face = calc.Rotation.of(yaw * turned).yaw(p.face);
        p.curl = calc.window(t, 0, 0.17, 0.48, 0.84);
        p.tumble = @import("hero.zig").rollPitch(t);
        p.rig = p.rig.mix(tucked(p.breed), p.curl);
        const feet: [2]Boot = .{ .{ .at = p.rig.feet[0] }, .{ .at = p.rig.feet[1] } };
        p.boots = model.blendRig(p.boots orelse feet, feet, calc.window(t, 0, 0.08, 0.80, 1));
    }

    pub fn wear(p: *Pose, cuts: *const wardrobe.Cuts, looks: *const wardrobe.Looks) void {
        p.lit = cuts.dyed(p.fitting, p.breed.part(.eyes), looks);
    }

    pub fn still(p: Pose) Pose {
        return .{ .pos = calc.zero, .face = v(0, 0, 1), .breed = p.breed, .fitting = p.fitting, .rig = guard(p.breed, 0), .lit = p.lit, .seed = p.seed };
    }

    pub fn outer(p: Pose) Frame {
        return model.frameOf(p.pos, p.face).scaled(physique(p.breed).scale);
    }

    const pivot: f32 = 0.45;

    pub fn placed(p: Pose, a: V) V {
        if (p.tumble == 0) return a;
        return calc.Rotation.of(p.tumble).pitchAbout(a, pivot);
    }

    fn world(p: Pose, a: V) V {
        return p.outer().point(p.placed(a));
    }

    pub fn boot(p: Pose, i: usize) Frame {
        const b = if (p.boots) |all| all[i] else Boot{ .at = p.rig.feet[i], .yaw = toeOut(sides[i]) };
        const flat = Frame.turned(b.at, b.yaw, b.pitch, 0);
        const hinge: f32 = if (b.pitch < 0) toe else -heel;
        const level = Frame.turned(b.at, b.yaw, 0, 0);
        return flat.at(level.point(v(0, 0, hinge)).subtract(flat.vector(v(0, 0, hinge))));
    }

    pub const Body = struct {
        pelvis: Frame,
        chest: Frame,
        head: Frame,
        tool: [2]Frame,
        arms: [2]Limb,
        legs: [2]Limb,
        boots: [2]Frame,
    };
    pub const Limb = struct { root: V, joint: V, end: V };

    pub fn body(p: Pose) Body {
        const r = p.rig;
        const b = physique(p.breed);
        const live = 1 - r.lay;
        const swing = p.gait.armSwing() * live;
        const run = p.gait.run() * p.gait.moving;
        const bob = p.gait.bob() * live;
        const lean = r.lean + live * (lerp(0.05 * p.gait.forward, 0.27, p.gait.run()) * p.gait.moving);
        const roll_in = r.roll - 0.06 * p.gait.lateral * p.gait.moving * live;
        var out: Body = undefined;
        for (&out.boots, 0..) |*at, i| at.* = p.boot(i);
        var hip = v(r.shift.x - 0.03 * p.gait.stepSway() * live, b.hip - r.drop + bob, r.shift.z);
        for (out.boots, sides) |foot, s| {
            const at = foot.point(v(0, ankle, 0));
            const away = calc.lengthXZ(v(hip.x + s * hip_gap - at.x, 0, hip.z - at.z));
            const longest = 0.985 * (b.thigh + b.shin);
            hip.y = @min(hip.y, at.y + 0.04 + @sqrt(@max(0.01, longest * longest - away * away)));
        }
        out.pelvis = .turned(hip, r.hips - (0.13 + 0.12 * run) * swing, -0.30 * lean - r.lay * 0.95, roll_in + 0.05 * p.gait.stepSway());
        out.chest = .turned(out.pelvis.point(v(0, waist, 0)), r.twist + (0.10 + 0.14 * run) * swing, -lean, roll_in);
        out.head = .turned(out.chest.point(v(0, b.torso + 0.075, 0.012)), 0.45 * r.twist + r.gaze, -0.30 * lean - r.nod - 0.9 * r.lay, 0.35 * roll_in);
        for (&out.legs, sides, out.boots) |*leg, s, foot| {
            const root = out.pelvis.point(v(s * hip_gap, -0.04, 0));
            const pole = v(0.16 * s, 0.05, 1).subtract(up.scale(0.4 * r.lay));
            const bent = paper.twoBone(root, foot.point(v(0, ankle, 0)), b.thigh, b.shin, pole);
            leg.* = .{ .root = root, .joint = bent.middle, .end = bent.end };
        }
        var shoulders: [2]V = undefined;
        for (&shoulders, sides) |*at, s| at.* = out.chest.point(v(s * b.shoulder, b.torso, 0));
        const lift = v(0, bob, 0);
        const both = p.breed == .bandit_cutthroat;
        const loose: f32 = if (both) 1 else 1 - r.grip;
        const swung = v(0, 0.03 * @abs(swing), (0.13 + 0.10 * run) * swing);
        const span = 0.985 * (b.upper + b.lower);
        for (&out.tool, r.tools, 0..) |*frame, tool, i| {
            frame.* = tool.frame();
            const own = if (both) swung.scale(-sides[i]) else swung.scale(0.35 * loose);
            frame.origin = frame.origin.add(lift).add(own);
        }
        const main = &out.tool[0];
        const holds = p.grips();
        const freed = r.free.add(lift).add(swung.scale(-loose));
        for (0..6) |_| {
            pull(main, holds[0], shoulders[0], span, 1);
            if (!both) pull(main, holds[1], shoulders[1], span, r.grip);
        }
        if (both) for (0..2) |_| pull(&out.tool[1], 0, shoulders[1], span, 1);
        const off = if (both) out.tool[1].origin else freed.lerp(main.point(v(0, 0, holds[1])), r.grip);
        const hands = [2]V{ main.point(v(0, 0, holds[0])), off };
        for (&out.arms, sides, shoulders, hands) |*arm, s, root, hand| {
            const bent = paper.twoBone(root, hand, b.upper, b.lower, v(0.75 * s, -0.75, -0.45));
            arm.* = .{ .root = root, .joint = bent.middle, .end = bent.end };
        }
        return out;
    }

    pub fn grips(p: Pose) [2]f32 {
        return switch (p.breed) {
            .bandit_lord => .{ main_grip, off_grip },
            .bandit_cutthroat => .{ 0, 0 },
            .bandit_crossbowman => .{ 0, fore_grip },
        };
    }

    fn pull(tool: *Frame, hold: f32, shoulder: V, span: f32, share: f32) void {
        const away = tool.point(v(0, 0, hold)).subtract(shoulder);
        const length = away.length();
        if (length <= span) return;
        tool.origin = tool.origin.subtract(away.scale(share * (length - span) / length));
    }

    pub const edge_capacity = 2;
    pub const Edges = std.BoundedArray([2]V, edge_capacity);

    pub fn blades(p: Pose) Edges {
        const b = p.body();
        var out = Edges{};
        switch (p.breed) {
            .bandit_lord => out.appendAssumeCapacity(.{ p.world(b.tool[0].point(v(0, 0, blade_start))), p.world(b.tool[0].point(v(0, 0, greatsword_length))) }),
            .bandit_cutthroat => for (b.tool) |tool| out.appendAssumeCapacity(.{ p.world(tool.point(v(0, 0, 0.06))), p.world(tool.point(v(0, 0, knife_length))) }),
            .bandit_crossbowman => {},
        }
        return out;
    }

    pub fn swordHilt(edge: [2]V) V {
        return edge[0].lerp(edge[1], (pommel - blade_start) / (greatsword_length - blade_start));
    }

    pub fn swinging(p: Pose, f: *const Foe) Edges {
        const all = p.blades();
        if (p.breed != .bandit_cutthroat) return all;
        const side = f.currentMove(KnifeMove).side() orelse return all;
        var out = Edges{};
        out.appendAssumeCapacity(all.get(side));
        return out;
    }

    pub fn muzzle(p: Pose) V {
        return p.world(p.body().tool[0].point(v(0, 0.045, bow_nose)));
    }

    pub fn soles(p: Pose) [2]V {
        return .{ p.world(p.boot(0).origin), p.world(p.boot(1).origin) };
    }

    pub fn bounds(p: Pose) paper.Bounds {
        const radius: f32 = if (p.breed == .bandit_lord) 2.5 else 1.75;
        const height: f32 = if (p.breed == .bandit_lord) 1.2 else 0.8;
        return .{ .center = p.outer().point(v(0, lerp(height, 0.4, p.rig.lay), 0)), .radius = radius * physique(p.breed).scale };
    }
};

pub const dress = art.dress;
