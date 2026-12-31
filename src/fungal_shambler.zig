const std = @import("std");
const rl = @import("raylib");
const ai = @import("foe_ai.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const fx = @import("fx.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const skeleton = @import("skeleton_warrior.zig");
const wardrobe = @import("wardrobe.zig");
const Glow = paper.Glow;
const tick = @import("sim_time.zig").tick;

const Foe = foes.Foe;
const V = rl.Vector3;
const v = V.init;
const Figure = model.Figure;
const Frame = paper.Frame;
const turned = Frame.turned;
const lerp = std.math.lerp;
const tau = std.math.tau;
const ease = calc.ease;
const number = calc.number;
const tone = paper.tintHex;
const blend = wardrobe.blendHex;
const up = v(0, 1, 0);

pub const size = 1.1;
// World units per model unit. The body below is measured in model units.
const scale = 0.0122 * size;
pub const speed: f32 = 1.15;
pub const girth = 0.34 * size;
pub const marks = paper.Marks{ .bar = 3.64 * size, .lock = 1.9 * size };
pub const swipe_tint: u24 = 0xf0b7b4;
pub const triangle_limit = 1850;
const cycle: f32 = 1.24;
pub const cadence = tau * speed / cycle;

const sides = [_]f32{ -1, 1 };
const claw = 0;
const horn = 1;
const rotten = 0;

pub const Move = enum { volley, flail };

pub const Volley = struct {
    pub const aim: f32 = 0.85;
    pub const gap: f32 = 0.16;
    pub const count = 4;
    pub const tell = aim + gap * count;
    const spread: f32 = 1.15;

    pub fn shot(i: usize) f32 {
        return aim + gap * number(i);
    }

    fn since(elapsed: f32) ?f32 {
        if (elapsed < aim) return null;
        return elapsed - shot(@min(count - 1, @as(usize, @intFromFloat((elapsed - aim) / gap))));
    }
};

pub const Flail = struct {
    pub const first: f32 = 0.66;
    pub const gap: f32 = 0.25;
    pub const half: f32 = 0.1;
    pub const count = 5;
    pub const tell = first + gap * (count - 1) + half;
    const lurch: f32 = 0.75;

    pub fn beat(i: usize) f32 {
        return first + gap * number(i);
    }

    pub fn arm(i: usize) usize {
        return (i + 1) % 2;
    }

    pub const Swing = struct { arm: usize, open: f32, close: f32 };

    pub fn swing(i: usize) Swing {
        return .{ .arm = arm(i), .open = beat(i) - half, .close = beat(i) + half };
    }

    pub const cuts = cuts: {
        var out: [count]Swing = undefined;
        for (&out, 0..) |*cut, i| cut.* = swing(i);
        break :cuts out;
    };

    pub fn swinging(elapsed: f32) usize {
        var last = cuts[0].arm;
        for (cuts) |cut| {
            if (elapsed >= cut.open) last = cut.arm;
        }
        return last;
    }
};

pub const Demise = struct {
    pub const curled: f32 = 1.2;
    pub const burst: f32 = 1.9;
    pub const scatter: f32 = 0.85;

    fn heat(age: f32) f32 {
        return ease(age, 0.3, burst - 0.05);
    }

    fn throb(age: f32) f32 {
        return heat(age) * @sin(age * (7 + 11 * age));
    }
};

pub const Outcome = struct { strike: ai.Strike = .{}, lob: ?struct { from: V, to: V } = null };

pub fn advance(f: *Foe, prey: ai.Prey, clock: f32, area: *arena.Arena, random: std.Random, effects: *fx.Effects) Outcome {
    return switch (f.currentMove(Move)) {
        .volley => volley(f, prey, clock, area, random, effects),
        .flail => .{ .strike = flail(f, prey, clock, area, effects) },
    };
}

fn volley(f: *Foe, prey: ai.Prey, clock: f32, area: *arena.Arena, random: std.Random, effects: *fx.Effects) Outcome {
    const before = f.attackElapsed();
    f.turnTo(prey.pos, if (before < Volley.aim) 3.4 else 1.1);
    f.timer -= tick;
    const elapsed = f.attackElapsed();
    if (elapsed < Volley.aim) {
        if (effects.random().float(f32) < 30 * tick * f.attackProgress()) {
            const muzzle = Pose.of(f, clock).muzzle();
            effects.burstAt(.volatile_spore, muzzle.at, muzzle.dir.scale(0.3), 1, 0.3);
        }
        return .{};
    }
    const i: usize = for (0..Volley.count) |i| {
        if (before < Volley.shot(i) and elapsed >= Volley.shot(i)) break i;
    } else return .{};
    const muzzle = Pose.of(f, clock).muzzle();
    effects.burstAt(.volatile_spore, muzzle.at, muzzle.dir, 9, 1.4);
    effects.burstScaled(.volatile_smoke, muzzle.at.subtract(up.scale(0.4)), muzzle.dir.scale(0.6), 3, 0.7, 0.5);
    if (!area.clearStrike(combat.torso(f.pos), muzzle.at)) return .{};
    const reach = f.attack().reach;
    const toward = calc.faceToward(f.pos, prey.pos, f.face);
    const heading = if (calc.dotXZ(toward, f.face) > 0.8) toward else f.face;
    const mark = calc.offsetXZ(f.pos, heading, @min(reach, calc.distXZ(f.pos, prey.pos)));
    const stray: f32 = if (i == 0) 0 else Volley.spread * calc.between(random, 0.35, 1);
    const to = area.walkingPoint(calc.offsetXZ(v(mark.x, prey.pos.y, mark.z), calc.randomHeading(random), stray));
    return .{ .lob = .{ .from = muzzle.at, .to = to } };
}

fn flail(f: *Foe, prey: ai.Prey, clock: f32, area: *arena.Arena, effects: *fx.Effects) ai.Strike {
    const blow = f.attack();
    const before = f.attackElapsed();
    const old = Pose.of(f, clock);
    f.turnTo(prey.pos, if (before < Flail.first) 4 else 2.2);
    f.timer -= tick;
    const elapsed = f.attackElapsed();
    const drive = calc.ramp(elapsed, Flail.first, Flail.tell) - calc.ramp(before, Flail.first, Flail.tell);
    const room = @max(0, calc.distXZ(f.pos, prey.pos) - girth - prey.radius);
    f.pos = area.moveAlong(f.pos, f.face, @min(room, Flail.lurch * drive));
    for (0..Flail.count) |i| {
        const cut = Flail.swing(i);
        if (before < cut.open and elapsed >= cut.open) f.landed = false;
        if (elapsed < cut.open or elapsed > cut.close) continue;
        const now = Pose.of(f, clock).edge(cut.arm);
        const past = old.edge(cut.arm);
        const radius: f32 = if (cut.arm == horn) 0.26 else 0.17;
        defer @import("game_props.zig").sweep(effects, area, f.pos, now[0], now[1], radius);
        if (f.landed or !prey.vulnerable or !combat.torsoStrike(f.pos, f.face, prey.pos, blow.reach, blow.zone.arc, area)) continue;
        if (!prey.touchedBy(past[1], now[1], radius) and !prey.touchedBy(now[0], now[1], radius)) continue;
        f.landed = true;
        return .{ .hit = f.hitOf(blow, calc.faceToward(f.pos, prey.pos, f.face)) };
    }
    return .{};
}

pub fn shedSpores(f: *const Foe, clock: f32, effects: *fx.Effects) void {
    const heat = if (f.slain) |age| (if (age < Demise.burst) Demise.heat(age) else return) else 0;
    const random = effects.random();
    const gas = random.float(f32) < (3 + 9 * heat) * tick;
    const motes = random.float(f32) < (6 + 60 * heat) * tick;
    if (!gas and !motes) return;
    const pose = Pose.of(f, clock);
    if (random.float(f32) < 0.22) {
        const mouth = pose.muzzle();
        if (gas) effects.burstScaled(.volatile_smoke, mouth.at, mouth.dir.scale(0.4), 1, 0.25, 0.36);
        if (motes) effects.burstAt(.volatile_spore, mouth.at, mouth.dir.scale(0.4), 1, 0.35);
        return;
    }
    const pick = random.float(f32);
    const coral = if (pick < 0.6) Coral.crown else if (pick < 0.86) Coral.spur else Coral.bud;
    const around = calc.between(random, 0, tau);
    const lip = paper.basis(coral.axis(), v(0, 0, 1), null);
    const at = pose.capFrame().point(coral.mouth.add(Coral.radial(lip, around).scale(0.58 * coral.radius)));
    if (gas) effects.burstScaled(.volatile_smoke, at, up.scale(0.2), 1, 0.2, calc.between(random, 0.32, 0.56) + 0.5 * heat);
    if (motes) effects.burstScaled(.volatile_spore, at, calc.zero, 1, 0.15 + 0.9 * heat, 0.7 + 0.5 * heat);
}

pub fn bursts(before: f32, age: f32) bool {
    return before < Demise.burst and age >= Demise.burst;
}

const Stance = struct {
    drop: f32 = 5,
    lean: f32 = 0.2,
    arch: f32 = 0,
    roll: f32 = 0.03,
    twist: f32 = 0,
    nod: f32 = 0.08,
    loll: f32 = 0.14,
    // Measured from the ground under him, not from his bent back.
    hands: [2]V,
    curl: f32 = 0,

    fn hang(clock: f32) Stance {
        const breath = @sin(1.6 * clock);
        const drift = @sin(0.7 * clock + 0.6);
        const listen = calc.window(@mod(clock, 6.4), 2.1, 2.5, 3.2, 4.6);
        return .{
            .drop = 8 + 1.3 * breath,
            .lean = 0.29 + 0.025 * breath,
            .arch = 0.31,
            .twist = -0.06 + 0.05 * drift,
            .roll = 0.04 + 0.02 * drift,
            .nod = -0.32 + 0.05 * breath - 0.18 * listen,
            .loll = 0.23 + 0.07 * drift - 0.24 * listen,
            .hands = .{ v(-74 + 5 * drift, 89 + 4 * breath, 23 + 9 * drift), v(72 - 4 * breath, 98 + 5 * drift, 51 - 8 * breath) },
        };
    }

    fn reach(clock: f32) Stance {
        const twitch = @sin(4.1 * clock) * @sin(1.3 * clock);
        return .{
            .drop = 11,
            .lean = 0.33,
            .arch = 0.29,
            .nod = -0.46,
            .loll = 0.22 + 0.06 * twitch,
            .hands = .{ v(-73 + 6 * twitch, 128 + 9 * twitch, 89), v(74, 94 + 4 * twitch, 55) },
        };
    }

    fn reeling(sway: f32) Stance {
        return .{ .drop = 17, .lean = 0.1, .roll = 0.14 * sway, .twist = 0.15, .nod = 0.3, .loll = 0.2 + 0.2 * sway, .hands = .{ v(-48, 76, 8), v(64 + 4 * sway, 84, 16) } };
    }

    fn curled() Stance {
        return .{ .drop = 101, .lean = 0.92, .roll = 0, .twist = -0.1, .nod = 0.16, .loll = 0.1, .curl = 1, .hands = .{ v(-17, 30, 46), v(34, 44, 48) } };
    }

    fn mix(a: Stance, b: Stance, t: f32) Stance {
        return model.blendRig(a, b, t);
    }

    fn brace(s: *Stance, elapsed: f32) void {
        const raise = ease(elapsed, 0.05, 0.6);
        const load = calc.window(elapsed, 0.4, Volley.aim - 0.08, Volley.aim - 0.04, Volley.aim);
        const kick = if (Volley.since(elapsed)) |since| @exp(-13 * since) else 0;
        const aimed = Stance{
            .drop = 16 + 5 * load - 2 * kick,
            .lean = 0.12 - 0.14 * load - 0.10 * kick,
            .roll = -0.04,
            .twist = -0.20 + 0.16 * kick,
            .nod = 0.02 - 0.12 * kick,
            .loll = 0.2 + 0.1 * kick,
            .hands = .{ v(12, 160, 54 - 6 * load - 9 * kick), v(25, 181 + 7 * kick, 86 - 12 * load - 15 * kick) },
        };
        s.* = s.mix(aimed, raise);
    }

    fn rage(s: *Stance, elapsed: f32) void {
        const wild = ease(elapsed, 0, Flail.first - Flail.half);
        var out = Stance{ .drop = 13, .lean = 0.28, .nod = -0.16, .hands = undefined };
        for (&out.hands, sides, 0..) |*hand, s_, i| hand.* = whirl(s_, i, elapsed);
        out.twist = 0.62;
        for (0..Flail.count) |i| {
            const u = ease(elapsed, Flail.swing(i).open - 0.085, Flail.swing(i).close - 0.024);
            out.twist = lerp(out.twist, -0.62 * sides[Flail.arm(i)], u);
            out.drop += 9 * calc.arch(u);
            out.lean += 0.12 * calc.arch(u);
            out.nod -= 0.11 * calc.arch(u);
        }
        out.roll = -0.24 * out.twist;
        out.loll = 0.14 + 0.5 * out.twist;
        s.* = s.mix(out, wild);
    }

    fn whirl(s: f32, arm: usize, elapsed: f32) V {
        const back = 2.0;
        const across = -0.85;
        var yaw: f32 = back;
        var height: f32 = 222;
        var last: ?f32 = null;
        for (0..Flail.count) |i| {
            if (Flail.arm(i) != arm) continue;
            const cut = Flail.swing(i);
            if (last) |from| if (elapsed > from) {
                const wind = ease(elapsed, from, cut.open);
                yaw = lerp(across, back, wind);
                height = lerp(108, 222, wind) + 26 * calc.arch(wind);
            };
            if (elapsed > cut.open) {
                const u = ease(elapsed, cut.open, cut.close);
                yaw = lerp(back, across, u);
                height = lerp(222, 108, u);
            }
            last = cut.close;
        }
        const out = lerp(82, 101, @cos(yaw) * 0.5 + 0.5);
        return v(s * (14 + out * @sin(yaw)), height, 14 + out * @cos(yaw));
    }
};

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    glow: u24 = wardrobe.Part.shambler_spores.pigment(),
    stance: Stance = Stance.hang(0),
    stride: f32 = 0,
    pace: f32 = 0,
    clock: f32 = 0,
    charge: f32 = 0,
    kick: f32 = 0,
    heat: f32 = 0,
    throb: f32 = 0,
    shattered: ?f32 = null,
    fate: u32 = 0,

    pub fn of(f: *const Foe, time: f32) Pose {
        var p = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting, .stride = f.stride, .pace = f.pace, .clock = f.lifeClock(time), .fate = f.fate };
        p.stance = Stance.reach(p.clock).mix(Stance.hang(p.clock), f.calmBlend());
        switch (f.state) {
            .windup, .recover => {
                const move = f.currentMove(Move);
                const elapsed = @min(f.attackElapsed(), f.attack().tell);
                var struck = p.stance;
                switch (move) {
                    .volley => struck.brace(elapsed),
                    .flail => struck.rage(elapsed),
                }
                const back = if (f.state == .recover) f.recoverProgress() else 0;
                const spent = ease(back, 0.1, 1);
                struck.nod += 0.24 * calc.window(back, 0, 0.2, 0.4, 0.9);
                if (move == .volley) {
                    const sag = calc.window(back, 0.05, 0.28, 0.32, 0.65);
                    struck.hands[1] = struck.hands[1].add(v(25, -48, -9).scale(sag));
                    struck.hands[0].y -= 26 * calc.window(back, 0.18, 0.40, 0.44, 0.73);
                    struck.roll -= 0.16 * sag;
                    const drag = calc.window(back, 0.13, 0.36, 0.43, 0.73);
                    struck.loll += 0.41 * drag;
                    struck.twist -= 0.32 * drag;
                } else {
                    const catch_weight = calc.window(back, 0, 0.18, 0.22, 0.64);
                    struck.drop += 14 * catch_weight;
                    struck.lean += 0.21 * catch_weight;
                    struck.hands[horn] = struck.hands[horn].add(v(-10, -35, 11).scale(catch_weight));
                    struck.hands[claw].y -= 45 * calc.window(back, 0.07, 0.32, 0.39, 0.78);
                }
                p.stance = struck.mix(p.stance, spent);
                if (move == .volley) {
                    p.charge = ease(elapsed, 0.15, Volley.aim) * (1 - spent);
                    if (f.state == .windup) if (Volley.since(elapsed)) |since| {
                        p.kick = @exp(-15 * since);
                    };
                }
            },
            .stagger => p.stance = p.stance.mix(.reeling(-0.8), 0.52 * f.recoil().kick),
            .stunned => {
                const slump = Stance.reeling(f.stunSway());
                const nod = p.stance.nod;
                p.stance = p.stance.mix(slump, f.stunWeight());
                p.stance.nod = lerp(nod, slump.nod, f.stunDrag());
            },
            .idle, .chase, .fleeing, .returning, .crouch, .dash, .fallen => {},
        }
        const hit = f.recoil();
        p.stance.lean -= 0.13 * hit.kick;
        p.stance.roll -= 0.15 * hit.side;
        p.stance.loll += 0.12 * hit.rebound - 0.18 * hit.follow;
        const recoil = f.hitFlinch();
        p.stance.lean -= 0.12 * recoil;
        p.stance.nod -= 0.16 * recoil;
        if (f.slain) |age| p.die(@max(0, age));
        return p;
    }

    fn die(p: *Pose, age: f32) void {
        p.pace *= 1 - ease(age, 0, 0.25);
        const buckled = Stance{ .drop = 38, .lean = 0.05, .nod = -0.25, .loll = 0.3, .twist = 0.2, .hands = .{ v(-46, 82, 30), v(62, 84, 22) } };
        p.stance = p.stance.mix(buckled, ease(age, 0, 0.32)).mix(Stance.curled(), ease(age, 0.26, Demise.curled));
        p.heat = Demise.heat(age);
        p.throb = Demise.throb(age);
        const lit = 1 - ease(age, 0, 0.2);
        p.charge *= lit;
        p.kick *= lit;
        if (age >= Demise.burst) p.shattered = age - Demise.burst;
    }

    pub fn preview(p: *Pose, clock: f32) void {
        p.clock = clock;
        p.stance = .hang(clock);
    }

    fn world(p: Pose) Frame {
        return model.frameOf(p.pos, p.face).scaled(scale);
    }

    pub fn capFrame(p: Pose) Frame {
        return p.world().nested(Rig.of(p).cap);
    }

    pub fn capHeart(p: Pose) V {
        return p.capFrame().point(Coral.crown.throat());
    }

    pub fn heart(p: Pose) V {
        return p.world().point(Rig.of(p).ribs.point(v(0, -14, 6)));
    }

    pub fn muzzle(p: Pose) struct { at: V, dir: V } {
        const bell = p.world().nested(Rig.of(p).bell);
        return .{ .at = bell.point(v(0, 0, 22)), .dir = bell.z.normalize() };
    }

    pub fn edge(p: Pose, arm: usize) [2]V {
        const outer = p.world();
        const rig = Rig.of(p);
        const grip = if (arm == horn) rig.bell else rig.fist;
        return .{ outer.point(grip.point(v(0, 0, -26))), outer.point(grip.point(v(0, 0, if (arm == horn) 21 else 28))) };
    }

    pub fn soles(p: Pose) [2]V {
        const outer = p.world();
        const gait = Gait.of(p);
        var out: [2]V = undefined;
        for (&out, 0..) |*at, i| at.* = outer.point(gait.foot(i).at.subtract(v(0, ankle, 0)));
        return out;
    }

    pub const glow_count = 3;

    pub fn glows(p: Pose) [glow_count]Glow {
        const lit: f32 = if (p.shattered != null) 0 else 1;
        const pulse = 1 + 0.35 * p.throb;
        const mouth = p.muzzle();
        return .{
            .{ .at = p.capHeart(), .color = p.glow, .power = lit * (0.8 + 0.12 * @sin(1.9 * p.clock) + 9 * p.heat * pulse), .reach = 2.6 + 3.4 * p.heat, .halo = 0, .casts = p.heat > 0 },
            .{ .at = p.heart(), .color = p.glow, .power = lit * 7 * p.heat * pulse, .reach = 4.2, .halo = 0 },
            .{ .at = mouth.at.add(mouth.dir.scale(0.12)), .color = p.glow, .power = lit * (2.4 * p.charge + 5 * p.kick + 4 * p.heat * pulse), .reach = 2.6 + 1.6 * p.kick, .halo = 0 },
        };
    }

    pub fn bounds(p: Pose) paper.Bounds {
        if (p.shattered != null) return .{ .center = p.pos.add(up.scale(1)), .radius = 5 };
        return .{ .center = p.pos.add(up.scale(1.8 * size)), .radius = 2.35 * size };
    }
};

const ankle = 8;
const toes = [2]f32{ 38, 24 };
const hip_height = 124;
const thigh_length = 59;
const shin_length = 61;

const Gait = struct {
    weight: f32,
    phase: f32,
    sway: f32,
    bob: f32,
    drag: f32,
    curl: f32,

    // Long on the sound leg, short on the rotten one, so he drops onto it and hauls it through.
    const stance = [2]f32{ 0.55, 0.68 };

    fn of(p: Pose) Gait {
        const phase = @mod(p.stride / tau, 1);
        const sound = calc.arch(calc.ramp(phase, 0.02, stance[horn] - 0.04));
        const sunk = calc.arch(calc.ramp(phase, 0.56, 1));
        return .{
            .weight = p.pace,
            .phase = phase,
            .sway = p.pace * (8 * sound - 5 * sunk),
            .bob = p.pace * (4 * sound - 5 * sunk),
            .drag = -p.pace * @cos(tau * phase),
            .curl = p.stance.curl,
        };
    }

    fn foot(g: Gait, i: usize) struct { at: V, pitch: f32, turn: f32 } {
        const bad = i == rotten;
        const planted = stance[i];
        const phase = @mod(g.phase - if (bad) @as(f32, 0.56) else 0, 1);
        const swung = calc.ramp(phase, planted, 1);
        const ahead = (cycle / scale) * if (phase < planted) 0.5 * planted - phase else planted * (ease(swung, 0, 1) - 0.5);
        const rest = if (bad) v(-23, ankle, -7) else v(19, ankle, 12);
        const raked: f32 = if (bad) -0.07 * calc.window(phase, planted - 0.08, planted + 0.05, 0.9, 1) else -0.3 * calc.window(phase, planted - 0.1, planted, planted + 0.05, 0.85) + 0.22 * calc.window(phase, 0.84, 0.94, 0.96, 1);
        const rake = raked * g.weight * (1 - g.curl);
        const lift = calc.arch(swung) * (if (bad) @as(f32, 1.8) else 14) + toes[i] * @sin(@max(0, -raked));
        const step = v(if (bad) -20 else 13, ankle + lift, ahead + if (bad) @as(f32, -4) else 2);
        const tucked = v(if (bad) -17 else 11, ankle, if (bad) 23 else 30);
        return .{
            .at = rest.lerp(step, g.weight).lerp(tucked, g.curl),
            .pitch = rake,
            .turn = lerp(if (bad) @as(f32, -0.5) else 0.22, 0.12 * sides[i], g.curl),
        };
    }
};

const Arm = struct { shoulder: V, elbow: V, hand: V };

const Rig = struct {
    pelvis: Frame,
    ribs: Frame,
    head: Frame,
    cap: Frame,
    arms: [2]Arm,
    fist: Frame,
    bell: Frame,
    gait: Gait,

    const upper = 63;
    const lower = 67;
    const reaches = 0.985 * (upper + lower);

    fn of(p: Pose) Rig {
        const s = p.stance;
        const gait = Gait.of(p);
        const shiver = p.heat * p.heat;
        const jitter = v(1.3 * @sin(83 * p.clock), 0.8 * @sin(97 * p.clock), 0).scale(shiver * if (p.shattered == null) @as(f32, 1) else 0);
        const jerk = v(1.4 * shiver * p.throb, 0, 0).add(jitter);
        const pelvis = turned(v(gait.sway, hip_height - s.drop + gait.bob, -2 - 13 * s.curl).add(jerk), 0.3 * s.twist + 0.16 * gait.drag, 0, s.roll - 0.012 * gait.sway);
        const half = turned(calc.zero, 0.6 * s.twist, s.arch - 0.55 * s.lean, 0.7 * s.roll);
        const ribs = turned(pelvis.origin.add(half.point(v(-0.3 * gait.sway, 55 - 17 * s.curl, 0))), s.twist - 0.14 * gait.drag, -s.lean, s.roll + 0.014 * gait.sway);
        const head = turned(ribs.point(v(0, 40 - 4 * s.curl, 18 - 3 * s.curl)), 0.42 * s.twist + 0.11 * gait.drag, -0.45 * s.lean - s.nod + 0.09 * p.pace * @sin(p.stride * 2 - 1), s.loll + 0.016 * gait.sway);
        const lag = p.pace * @sin(p.stride - 0.86);
        const sag = (1 - s.curl) * (0.04 * @sin(2.4 * p.clock) + 0.12 * lag - 0.13 * s.twist);
        const cap = head.nested(turned(v(-9, 0, 13), 0.05 * lag, 0.07 * lag - 0.12 * p.kick, sag));
        var out = Rig{ .pelvis = pelvis, .ribs = ribs, .head = head, .cap = cap, .arms = undefined, .fist = undefined, .bell = undefined, .gait = gait };
        for (&out.arms, sides, 0..) |*arm, side, i| {
            const shoulder = ribs.point(v(21 * side, 15, 0));
            const dangle = v(0.45 * gait.sway + side * 4 * p.pace * @sin(p.stride - 0.4), 0.7 * gait.bob + side * 6 * p.pace * @sin(p.stride), -side * 24 * p.pace * @cos(p.stride - 0.36));
            const goal = s.hands[i].add(dangle).add(jerk);
            const span = goal.subtract(shoulder);
            const hand = if (span.length() > reaches) shoulder.add(span.scale(reaches / span.length())) else goal;
            const pole = v(0.5 * side, -0.85, -0.8).lerp(v(side, 0.1, -0.2), s.curl);
            const bent = paper.twoBone(shoulder, hand, upper, lower, pole);
            arm.* = .{ .shoulder = shoulder, .elbow = bent.middle, .hand = bent.end };
        }
        out.fist = along(out.arms[claw]);
        out.bell = along(out.arms[horn]);
        return out;
    }

    fn along(arm: Arm) Frame {
        const z = arm.hand.subtract(arm.elbow).normalize();
        const axes = paper.basis(z, arm.elbow.subtract(arm.shoulder).normalize(), null);
        return .{ .origin = arm.hand, .x = axes.x, .y = axes.y, .z = z };
    }
};

const Skin = struct {
    bone: Figure,
    cap: Figure,
    gill: Figure,
    shelf: Figure,
    lit: Figure,
    glow: u24,
    charge: f32,
    kick: f32,
    heat: f32,
    throb: f32,
    swell: f32,

    const cap_tone = wardrobe.Part.shambler_cap.pigment();
    const gill_tone = wardrobe.Part.shambler_gills.pigment();
    const shelf_tone = wardrobe.Part.shambler_shelf.pigment();
    const wine: u24 = 0x4a1f33;

    fn of(fig: Figure, p: Pose) Skin {
        return .{
            .bone = fig.painted(.shambler_bone),
            .cap = fig.painted(.shambler_cap),
            .gill = fig.painted(.shambler_gills),
            .shelf = fig.painted(.shambler_shelf),
            .lit = fig.banded(wardrobe.eye_glow_band),
            .glow = p.glow,
            .charge = p.charge,
            .kick = p.kick,
            .heat = p.heat,
            .throb = p.throb,
            .swell = 0.42 * p.heat + 0.08 * p.throb,
        };
    }

    fn within(s: Skin, frame: Frame) Skin {
        var out = s;
        inline for (.{ "bone", "cap", "gill", "shelf", "lit" }) |name| @field(out, name) = model.framed(@field(s, name), frame);
        return out;
    }

    fn warmed(s: Skin, color: u24) u24 {
        return blend(color, s.glow, 0.42 * s.heat);
    }

    // The glow catches one facet at a time, so it spreads across the caps as he heats up.
    fn coat(s: Skin, fig: Figure, color: u24, salt: usize, light: f32) struct { Figure, u24 } {
        const catches = 0.08 + 0.5 * calc.scatter(salt);
        const caught = calc.ramp(s.heat, catches, catches + 0.4);
        if (caught == 0) return .{ fig, s.warmed(color) };
        return .{ s.lit, tone(blend(tone(color, 0.8), s.ember(0.52 + 0.3 * caught + 0.16 * s.throb), 0.3 + 0.6 * caught), light) };
    }

    fn facing(a: V, b: V, c: V) f32 {
        const out = b.subtract(a).crossProduct(c.subtract(a)).normalize();
        return 0.94 + 0.2 * out.dotProduct(v(0.35, 0.62, 0.7));
    }

    fn quad(s: Skin, fig: Figure, a: V, b: V, c: V, d: V, color: u24, salt: usize) void {
        const worn, const shown = s.coat(fig, color, salt, facing(a, b, c));
        worn.quad(a, b, c, d, shown);
    }

    fn ember(s: Skin, level: f32) u24 {
        const heat = std.math.clamp(level, 0, 1);
        return blend(blend(wine, s.glow, heat), 0xffe3dc, 0.55 * calc.ramp(heat, 0.7, 1));
    }
};

const Row = struct { z: f32, r: f32, shade: f32 };

const Coral = struct {
    root: V,
    bend: V,
    mouth: V,
    radius: f32,
    salt: usize,

    const crown = Coral{ .root = v(3, -2, -5), .bend = v(-19, 14, 4), .mouth = v(-32, 61, 18), .radius = 27, .salt = 40 };
    const spur = Coral{ .root = v(-17, 15, 4), .bend = v(-43, 12, 5), .mouth = v(-65, 32, 14), .radius = 17, .salt = 90 };
    const bud = Coral{ .root = v(-20, 22, 4), .bend = v(-9, 31, -10), .mouth = v(12, 44, -15), .radius = 12, .salt = 120 };

    fn axis(c: Coral) V {
        return c.mouth.subtract(c.bend).normalize();
    }

    fn radial(lip: paper.Basis, angle: f32) V {
        return lip.x.scale(@cos(angle)).add(lip.y.scale(@sin(angle)));
    }

    fn throat(c: Coral) V {
        return c.mouth.subtract(c.axis().scale(0.78 * c.radius));
    }

    fn draw(c: Coral, s: Skin, comptime n: usize) void {
        const stem = c.bend.subtract(c.root).normalize();
        const out = c.axis();
        const front = v(0, 0, 1);
        const base = paper.basis(stem, front, null);
        const fork = paper.basis(stem.add(out).normalize(), front, null);
        const lip = paper.basis(out, front, null);
        const throat_at = c.throat();
        const r = c.radius * (1 + s.swell);
        const root = paper.section(n, c.root, base.x, base.y, 0.33 * r, 0.38 * r);
        const bend = paper.section(n, c.bend, fork.x, fork.y, 0.54 * r, 0.49 * r);
        var neck: [n]V = undefined;
        var shoulder: [n]V = undefined;
        var rim: [n]V = undefined;
        var fold: [n]V = undefined;
        var well: [n]V = undefined;
        for (0..n) |i| {
            const a = tau * (number(i) + 0.5) / n;
            const lobe: f32 = if (i % 2 == 0) 1 else -1;
            const ray = radial(lip, a);
            const wave = 0.17 * @sin(3 * a + number(c.salt)) + 0.052 * lobe + 0.075 * @sin(2 * a - 1.2);
            const edge = ray.scale(r * (1 + 0.035 * lobe + 0.13 * @sin(3 * a + 1) + 0.05 * @cos(2 * a)));
            neck[i] = throat_at.add(ray.scale(r * (0.53 + 0.051 * lobe)));
            shoulder[i] = neck[i].lerp(c.mouth.add(edge), 0.6).add(ray.scale(r * 0.155)).subtract(out.scale(c.radius * (0.14 - 0.53 * wave)));
            rim[i] = c.mouth.add(edge).add(out.scale(c.radius * wave));
            fold[i] = c.mouth.add(edge.scale(0.79)).add(out.scale(c.radius * (wave + 0.035)));
            well[i] = c.mouth.add(ray.scale(0.32 * r)).subtract(out.scale(0.47 * c.radius));
        }
        for (0..n) |i| {
            const k = (i + 1) % n;
            const grain = s.cap.map.worn(c.salt + i, 0.22);
            const flute = grain * @as(f32, if (i % 2 == 0) 0.85 else 1.09);
            s.quad(s.cap, root[i], root[k], bend[k], bend[i], tone(Skin.cap_tone, 0.78 * grain), c.salt + i);
            s.quad(s.cap, bend[i], bend[k], neck[k], neck[i], tone(Skin.cap_tone, flute), c.salt + n + i);
            s.quad(s.cap, neck[i], neck[k], shoulder[k], shoulder[i], tone(Skin.cap_tone, flute), c.salt + 2 * n + i);
            s.quad(s.cap, shoulder[i], shoulder[k], rim[k], rim[i], tone(blend(Skin.cap_tone, Skin.gill_tone, 0.3), 1.1 * flute), c.salt + 5 * n + i);
            s.quad(s.gill, rim[i], rim[k], fold[k], fold[i], tone(Skin.gill_tone, 1.12 * grain), c.salt + 3 * n + i);
            s.quad(s.cap, fold[i], fold[k], well[k], well[i], tone(Skin.cap_tone, 0.67 * flute), c.salt + 4 * n + i);
            s.lit.tri(well[i], well[k], throat_at, s.ember(0.12 + 0.15 * flute + 0.75 * s.heat));
        }
    }
};

const bell_columns = 12;
const BellRing = [bell_columns]V;

fn bellRing(z: f32, r: f32, frill: f32) BellRing {
    var ring: BellRing = undefined;
    for (&ring, 0..) |*at, i| {
        const a = number(i) * tau / bell_columns;
        const ragged: f32 = if (i % 2 == 0) 1 else -1;
        const wide = r * (1 + frill * (0.043 * ragged + 0.14 * @sin(3 * a + 0.8)));
        at.* = v(wide * @cos(a), wide * @sin(a), z + frill * (1.5 * ragged + 2.4 * @sin(2 * a + 0.4)));
    }
    return ring;
}

fn trumpet(s: Skin) void {
    const gorged = 1 + 0.24 * s.charge - 0.20 * s.kick + s.swell;
    const flare = 1 + 0.10 * s.charge + 0.16 * s.kick + 0.8 * s.swell;
    const outside = [_]Row{
        .{ .z = -Rig.lower, .r = 3.6, .shade = 0.74 },
        .{ .z = -32, .r = 8.5 * gorged, .shade = 0.88 },
        .{ .z = 0, .r = 11 * gorged, .shade = 1.0 },
        .{ .z = 11, .r = 18.5 * flare, .shade = 1.05 },
        .{ .z = 21, .r = 25 * flare, .shade = 1.12 },
    };
    var below: BellRing = undefined;
    for (outside, 0..) |row, j| {
        const last = j + 1 == outside.len;
        var ring = bellRing(row.z, row.r, if (last) 1 else 0.25);
        if (j == 1) for (&ring, 0..) |*at, i| {
            at.x += 4.8;
            at.y -= 3.5;
            at.z += 9 * @sin(number(i) * 2.4);
        };
        if (j == 2) for (&ring) |*at| {
            at.x -= 2.3;
            at.y -= 1.2;
        };
        if (j > 0) for (0..bell_columns) |i| {
            const k = (i + 1) % bell_columns;
            const ridge = @as(f32, if (i % 2 == 0) 1.08 else 0.84);
            const color = blend(Skin.cap_tone, Skin.gill_tone, 0.19 * number(j - 1));
            s.quad(s.cap, below[i], below[k], ring[k], ring[i], tone(color, ridge * row.shade * s.cap.map.worn(230 + 13 * j + i, 0.2)), 230 + 13 * j + i);
        };
        below = ring;
    }
    const inside = [_]Row{ .{ .z = 16, .r = 15 * flare, .shade = 0.96 }, .{ .z = 6, .r = 8.4 * gorged, .shade = 0.6 } };
    for (inside, 0..) |row, j| {
        const ring = bellRing(row.z, row.r, 0.2);
        for (0..bell_columns) |i| {
            const k = (i + 1) % bell_columns;
            const grain = s.gill.map.worn(330 + 13 * j + i, 0.2) * @as(f32, if (i % 2 == 0) 1.06 else 0.8);
            if (j == 0) s.gill.quad(below[i], below[k], ring[k], ring[i], s.warmed(tone(Skin.gill_tone, row.shade * grain))) else s.lit.quad(below[i], below[k], ring[k], ring[i], tone(s.ember(0.10 + 0.55 * s.charge + 0.6 * s.kick + 0.7 * s.heat), grain));
        }
        below = ring;
    }
    s.lit.fan(v(0, 0, 0), &below, s.ember(0.14 + 0.75 * s.charge + 0.8 * s.kick + 0.9 * s.heat));
}

const Shelf = struct { at: Frame, wide: f32, deep: f32, salt: usize };

fn shelf(skin: Skin, b: Shelf) void {
    const segments = 6;
    const s = skin.within(b.at);
    const grown = 1 + s.swell;
    const thick = 0.25 * b.deep;
    var rim: [segments + 1]V = undefined;
    var lip: [segments + 1]V = undefined;
    for (0..segments + 1) |i| {
        const a = lerp(-1.6, 1.6, number(i) / segments);
        const ragged = 1 + 0.16 * (calc.scatter(b.salt + i) - 0.5) + 0.05 * @sin(3 * a + number(b.salt));
        const out = v(b.wide * @sin(a) * ragged, 0, b.deep * @cos(a) * ragged).scale(grown);
        const wave = 0.10 * b.deep * @sin(2.6 * a + number(b.salt));
        rim[i] = v(out.x, 0.12 * thick + wave, out.z);
        lip[i] = v(0.90 * out.x, wave - thick * (1 + 0.4 * s.swell), 0.90 * out.z);
    }
    const crown = v(0, 1.5 * thick, -2);
    const under = v(0, -1.7 * thick, -2);
    for (0..segments) |i| {
        const grain = s.shelf.map.worn(b.salt * 3 + i, 0.22);
        const pale = blend(Skin.shelf_tone, Skin.gill_tone, 0.85);
        const top, const color = s.coat(s.shelf, tone(Skin.shelf_tone, grain), b.salt + i, Skin.facing(crown, rim[i], rim[i + 1]));
        top.tri(crown, rim[i], rim[i + 1], color);
        s.quad(s.gill, rim[i], lip[i], lip[i + 1], rim[i + 1], tone(pale, 1.06 * grain), b.salt + 2 * i);
        const below = tone(Skin.gill_tone, 0.66 * grain);
        if (s.heat > 0.02) s.lit.tri(under, lip[i + 1], lip[i], blend(tone(below, 0.6), s.ember(1), s.heat)) else s.gill.tri(under, lip[i + 1], lip[i], below);
    }
}

fn skullHead(s: Skin, rig: Rig) void {
    const frame = Frame{ .origin = rig.head.origin, .x = rig.head.x.scale(0.90), .y = rig.head.y.scale(1.03), .z = rig.head.z.scale(0.94) };
    skeleton.skull(model.framed(s.bone, frame), 0);
    const eye = s.within(frame).lit;
    const socket = v(10, -2.1, 19);
    const stare = s.ember(0.82 + 0.2 * s.heat);
    eye.quad(socket.add(v(-3.4, 0, 0)), socket.add(v(0, -2.6, 0)), socket.add(v(3.4, 0.6, -1)), socket.add(v(0, 2.4, 0)), stare);
    const cap = s.within(rig.cap);
    model.limb(cap.cap, &.{
        .{ .at = v(-2, -11, -4), .w = 4, .h = 4 },
        .{ .at = v(-7, 3, -2), .w = 11, .h = 10, .shade = 0.85 },
        .{ .at = v(-5, 16, -9), .w = 13, .h = 11, .shade = 1.12 },
        .{ .at = v(6, 19, -18), .w = 4, .h = 5, .shade = 0.76 },
    }, v(1, 0, 0), 5, s.warmed(Skin.cap_tone), 450, 0.25);
    thorn(cap.bone, v(-6, 11, -7), v(-3, 25, -1), 11, skeleton.ivory);
    thorn(cap.bone, v(-8, 6, -10), v(-16, 13, -14), 9, skeleton.bone);
    Coral.crown.draw(cap, 16);
    Coral.spur.draw(cap, 10);
    Coral.bud.draw(cap, 8);
}

fn torso(s: Skin, rig: Rig) void {
    const p = s.bone;
    const spine = [_]V{ rig.pelvis.point(v(0, 2, -4)), rig.pelvis.origin.lerp(rig.ribs.origin, 0.6).add(rig.pelvis.vector(v(0, 0, -7 - 5 * rig.gait.curl))), rig.ribs.point(v(0, 6, -9)), rig.head.point(v(0, -4, -4)) };
    skeleton.arch(p, &spine, v(0, 0, 1), 4.6, 5, skeleton.joint);
    model.limb(s.cap, &.{
        .{ .at = rig.pelvis.point(v(-9, 0, 0)), .w = 4, .h = 5 },
        .{ .at = rig.pelvis.point(v(-4, 17, 3)), .w = 10, .h = 9, .shade = 0.83 },
        .{ .at = spine[1].add(rig.pelvis.vector(v(5, -3, 2))), .w = 11, .h = 12, .shade = 0.71 },
        .{ .at = rig.ribs.point(v(-4, -8, 3)), .w = 12, .h = 13, .shade = 0.98 },
        .{ .at = rig.ribs.point(v(-9, 11, -1)), .w = 8, .h = 10, .shade = 0.8 },
        .{ .at = rig.head.point(v(-9, -5, -2)), .w = 4, .h = 5, .shade = 1.08 },
    }, rig.pelvis.z, 5, s.warmed(Skin.cap_tone), 520, 0.22);
    skeleton.arch(model.framed(s.cap, rig.ribs), &.{ v(-11, 11, 0), v(-12, 1, 15), v(3, -12, 9) }, up, 3.6, 4, s.warmed(tone(Skin.cap_tone, 1.14)));
    const hip = model.framed(p, rig.pelvis);
    skeleton.arch(hip, &.{ v(-14, 8, -3), v(-9, -2, 1), v(9, -2, 1), v(14, 8, -3) }, v(0, 0, 1), 4.8, 5.6, skeleton.bone);
    const chest = model.framed(p, rig.ribs);
    for (sides) |side| {
        for ([_]f32{ 17, 18.5, 15 }, 0..) |w, i| {
            const y = 9 - 10 * number(i);
            const rib = [_]V{ v(0, y + 3, -9), v(side * w * 0.88, y + 1, -7), v(side * w * 1.14, y - 2, 4), v(side * w * 0.80, y - 4, 13), v(side * 3, y - 1, 16) };
            const gone = side < 0 and i == 2;
            skeleton.arch(chest, rib[0..if (gone) @as(usize, 3) else rib.len], up, 2.9, 3.3, if (i == 1) skeleton.bone else skeleton.ivory);
        }
        skeleton.arch(chest, &.{ v(0, 13, 14), v(21 * side, 16, 1) }, up, 3.4, 3.2, skeleton.bone);
    }
    skeleton.shaft(chest, v(0, 13, 15), v(0, -13, 17), 4.2, 2, skeleton.ivory);
    for ([_]f32{ 15, 3, -9 }) |y| thorn(chest, v(0, y, -11), v(0, y - 5, -23), 3.4, skeleton.bone);
}

fn overgrowth(s: Skin, rig: Rig) void {
    const belly = rig.pelvis.at(rig.pelvis.origin.lerp(rig.ribs.origin, 0.42));
    shelf(s, .{ .at = belly.nested(turned(v(-6, -4, 5), -0.12, 0.06, -0.10)), .wide = 22, .deep = 22, .salt = 31 });
    shelf(s, .{ .at = belly.nested(turned(v(8, 11, 1), 0.75, 0.10, 0.20)), .wide = 18, .deep = 21, .salt = 47 });
    shelf(s, .{ .at = belly.nested(turned(v(-2, 3, -6), 2.85, 0.12, 0.08)), .wide = 18, .deep = 15, .salt = 59 });
    shelf(s, .{ .at = rig.ribs.nested(turned(v(-14, -6, 2), -1.15, 0.16, 0.12)), .wide = 13, .deep = 14, .salt = 71 });
}

fn leg(s: Skin, rig: Rig, i: usize) void {
    const side = sides[i];
    const step = rig.gait.foot(i);
    const hip = rig.pelvis.point(v(11 * side, 0, 0));
    const pole = v(@sin(step.turn), 0, @cos(step.turn)).lerp(v(0.75 * side, 0.7, 0.35), rig.gait.curl);
    const bent = paper.twoBone(hip, step.at, thigh_length, shin_length, pole);
    const knee = bent.middle;
    const heel = bent.end;
    skeleton.longBone(s.bone, hip, knee, 4.45);
    skeleton.longBone(s.bone, knee, heel, 3.7);
    const foot = turned(heel, step.turn, step.pitch, 0);
    if (i != rotten) {
        skeleton.arch(s.bone, &.{ knee, knee.lerp(heel, 0.46).add(foot.x.scale(6.3)), heel }, foot.z, 1.9, 2.3, skeleton.bone);
        skeleton.knob(s.bone, knee.add(v(0, 1, 2)), v(5.6, 6.4, 6.2), skeleton.ivory);
        const growth = limbFrame(knee, hip, v(0.4, 0, 0.9));
        shelf(s, .{ .at = growth.nested(turned(v(0, 0, 3), 0.5, 0.1, 0)), .wide = 9, .deep = 10, .salt = 83 });
        bareFoot(model.framed(s.bone, foot));
        return;
    }
    const thigh = limbFrame(hip.lerp(knee, 0.34), hip, v(-0.35, 0, 0.94));
    const roots = model.framed(s.cap, thigh);
    thorn(roots, v(-2, 0, 1), v(0, 20, 0), 15, s.warmed(tone(Skin.cap_tone, 0.85)));
    thorn(roots, v(-2, 0, 1), v(-3, -28, 2), 13, s.warmed(Skin.cap_tone));
    shelf(s, .{ .at = thigh.nested(turned(v(-2, 0, -3), -0.35, 0.05, -0.08)), .wide = 18, .deep = 19, .salt = 97 });
    skeleton.knob(s.cap, knee.add(v(-1, 1, 3)), v(8, 9, 8), s.warmed(tone(Skin.cap_tone, 0.9)));
    const shin = limbFrame(knee.lerp(heel, 0.56), knee, v(-0.5, 0, 0.86));
    const calf = s.within(shin.at(heel));
    model.limb(calf.cap, &.{
        .{ .at = v(0, 4, 0), .w = 12, .h = 12 },
        .{ .at = v(-4, 22, 2), .w = 9, .h = 10, .shade = 1.06 },
        .{ .at = v(-4, 37, -4), .w = 7, .h = 8, .shade = 0.72 },
        .{ .at = v(1, shin_length, 0), .w = 3, .h = 4, .shade = 0.94 },
    }, v(0, 0, 1), 5, s.warmed(Skin.cap_tone), 600, 0.28);
    thorn(calf.cap, v(-6, 17, 5), v(3, 37, 1), 12, s.warmed(tone(Skin.cap_tone, 1.18)));
    shelf(s, .{ .at = shin.nested(turned(v(-2, 9, -1), -1.2, 0.08, 0.05)), .wide = 13, .deep = 18, .salt = 109 });
    shelf(s, .{ .at = shin.nested(turned(v(1, 24, -1), 0.9, 0.06, -0.05)), .wide = 10, .deep = 14, .salt = 127 });
    clubFoot(s.within(foot));
}

fn limbFrame(at: V, above: V, ahead: V) Frame {
    const y = above.subtract(at).normalize();
    const z = paper.orthogonal(ahead, y);
    return .{ .origin = at, .x = y.crossProduct(z), .y = y, .z = z };
}

fn bareFoot(p: Figure) void {
    skeleton.knob(p, v(0, -2, 1), v(7, 6, 9), skeleton.joint);
    for ([_]f32{ -1, 0, 1 }) |i| skeleton.shaft(p, v(i * 2.4, -2.5, 3), v(i * 7, -6.4, 21 - i * 2.2), 4, 2.1, if (i == 0) skeleton.ivory else skeleton.bone);
}

fn clubFoot(s: Skin) void {
    const slices = [_]model.Slice{
        .{ .at = v(1, -1, -20), .w = 9, .h = 6.4, .shade = 0.66 },
        .{ .at = v(0, 6, -7), .w = 19, .h = 13.4, .shade = 0.82 },
        .{ .at = v(-3, 4.4, 10), .w = 20, .h = 11.8, .shade = 0.94 },
        .{ .at = v(-4, -0.4, 27), .w = 16, .h = 7.2, .shade = 1.04 },
        .{ .at = v(-4, -6, 40), .w = 2.4, .h = 1.4, .shade = 1.14 },
    };
    model.loft(s.cap, &slices, up, 10, s.warmed(tone(Skin.cap_tone, 0.9)), 420, 0.16);
    shelf(s, .{ .at = turned(v(-13, 7, 4), -1.25, 0.12, 0.05), .wide = 17, .deep = 19, .salt = 139 });
    for ([_]V{ v(-9, 12, 21), v(5, 13, 13), v(9, 5.5, 26), v(-19, 4, 27) }, [_]f32{ 5.5, 4.4, 3.6, 3.8 }) |at, size_| thorn(s.gill, at.subtract(up.scale(size_)), at.add(up.scale(size_)), 3 * size_, s.warmed(tone(Skin.gill_tone, 0.92)));
}

fn thorn(p: Figure, from: V, tip: V, thick: f32, color: u24) void {
    _ = model.spike(p, from, tip, 0.5 * thick, 0.5 * thick, color);
}

fn boneArm(s: Skin, rig: Rig) void {
    const a = rig.arms[claw];
    skeleton.knob(s.bone, a.shoulder, v(5.8, 5.6, 5.6), skeleton.bone);
    skeleton.longBone(s.bone, a.shoulder, a.elbow, 4.0);
    skeleton.knob(s.bone, a.elbow, v(4.6, 4.6, 4.6), skeleton.joint);
    const spread = rig.fist.x.scale(3.1);
    skeleton.shaft(s.bone, a.elbow.add(spread), a.hand.add(spread), 3.8, 2.9, skeleton.bone);
    skeleton.shaft(s.bone, a.elbow.subtract(spread), a.hand.subtract(spread), 3.2, 2.75, skeleton.ivory);
    const p = model.framed(s.bone, rig.fist);
    skeleton.knob(p, v(0, 0, 3), v(6.6, 4.6, 6.4), skeleton.bone);
    for ([_]f32{ -1.5, -0.5, 0.5, 1.5 }, 0..) |x, i| {
        const knuckle = v(3.8 * x, 0.5, 8 - 0.6 * x * x);
        const bend = v(6.4 * x, 1.5, 21 - 1.4 * x * x);
        skeleton.shaft(p, knuckle, bend, 2.5, 2, if (i % 2 == 0) skeleton.ivory else skeleton.bone);
        thorn(p, bend, v(7.2 * x, -9, 33 - 2.4 * x * x), 2.4, skeleton.ivory);
    }
}

fn hornArm(s: Skin, rig: Rig) void {
    const a = rig.arms[horn];
    skeleton.knob(s.bone, a.shoulder, v(5.8, 5.6, 5.6), skeleton.bone);
    skeleton.longBone(s.bone, a.shoulder, a.elbow, 4.1);
    skeleton.knob(s.cap, a.elbow, v(6.6, 6.4, 6.6), s.warmed(tone(Skin.cap_tone, 0.84)));
    thorn(s.cap, a.elbow, a.elbow.lerp(a.shoulder, 0.49).add(rig.ribs.x.scale(3)), 13, s.warmed(Skin.cap_tone));
    thorn(s.cap, a.elbow, a.elbow.lerp(a.shoulder, 0.27).add(rig.ribs.z.scale(4)), 9, s.warmed(tone(Skin.cap_tone, 1.14)));
    const forearm = s.within(rig.bell);
    skeleton.shaft(forearm.bone, v(0, 0, -Rig.lower), v(-4, 2, -26), 3.8, 2.6, blend(skeleton.bone, Skin.cap_tone, 0.32));
    thorn(forearm.cap, v(4, -2, -34), v(-5, 1, -55), 13, s.warmed(tone(Skin.cap_tone, 1.16)));
    trumpet(forearm);
}

const Thread = struct { at: V, fall: f32, wide: f32 };

// Loose growth that hangs off him and swings as he moves.
fn threads(s: Skin, rig: Rig, p: Pose) void {
    const a = rig.arms;
    const cap = rig.cap;
    const hung = [_]Thread{
        .{ .at = a[horn].shoulder.lerp(a[horn].elbow, 0.55), .fall = 21, .wide = 3.4 },
        .{ .at = a[horn].elbow, .fall = 30, .wide = 4 },
        .{ .at = a[claw].shoulder.lerp(a[claw].elbow, 0.7), .fall = 24, .wide = 3.4 },
        .{ .at = a[claw].elbow.lerp(a[claw].hand, 0.3), .fall = 17, .wide = 3 },
        .{ .at = rig.pelvis.point(v(-9, 0, 10)), .fall = 27, .wide = 4.4 },
        .{ .at = rig.pelvis.point(v(10, 0, 6)), .fall = 22, .wide = 4 },
        .{ .at = cap.point(Coral.spur.bend.add(v(-2, -4, 1))), .fall = 20, .wide = 3.4 },
        .{ .at = cap.point(Coral.crown.bend.add(v(-1, -8, 5))), .fall = 27, .wide = 3.6 },
    };
    const slack = 1 - 0.75 * p.stance.curl;
    for (hung, 0..) |thread, i| {
        const beat = 1.7 * p.clock + 1.9 * number(i);
        const drag = p.pace * @sin(p.stride - 0.7 + 0.24 * number(i));
        const swing = v(3.6 * @sin(beat) - 0.7 * rig.gait.sway - 8 * p.stance.twist, 0, 3.4 * @cos(0.8 * beat) - 6 * p.pace + 7 * drag);
        const tip = thread.at.add(v(0, -thread.fall * slack, 0)).add(swing);
        const color = s.warmed(tone(Skin.gill_tone, 0.62 + 0.24 * calc.scatter(i + 61)));
        for ([_]V{ v(1, 0, 0.4), v(-0.4, 0, 1) }) |flat| {
            const side = flat.scale(0.5 * thread.wide);
            const bend = thread.at.lerp(tip, 0.48).subtract(swing.scale(0.32));
            const left = bend.subtract(side.scale(0.63));
            const right = bend.add(side.scale(0.63));
            s.gill.quad(thread.at.subtract(side), left, right, thread.at.add(side), color);
            s.gill.quad(thread.at.add(side), right, left, thread.at.subtract(side), color);
            s.gill.tri(left, tip, right, color);
            s.gill.tri(right, tip, left, color);
        }
    }
}

fn fling(mesh: *paper.Mesh, start: usize, t: f32, seed: usize) void {
    if (mesh.out_of_memory) return;
    const piece = mesh.vertices.items[start..];
    if (piece.len == 0) return;
    var pivot = calc.zero;
    for (piece) |vertex| pivot = pivot.add(vertex.p);
    pivot = pivot.scale(1 / number(piece.len));
    const heading = calc.goldenTurn(0.7 * calc.scatter(seed), seed);
    const out = v(@sin(heading), 0, @cos(heading)).scale(150 + 130 * calc.scatter(seed + 7));
    const rise = 190 + 170 * calc.scatter(seed + 13);
    const shrink = 1 - ease(t, 0.45, Demise.scatter);
    const spin = 5 + 9 * calc.scatter(seed + 19);
    const rotation = turned(calc.zero, spin * t, 0.8 * spin * t, 0.6 * spin * t).scaled(shrink);
    const at = pivot.add(out.scale(t)).add(v(0, rise * t - 520 * t * t, 0));
    const landed = v(at.x, @max(9, at.y), at.z);
    for (piece) |*vertex| vertex.p = landed.add(rotation.vector(vertex.p.subtract(pivot)));
}

test "the shambler's growth follows the skull, broken ribs, forearm and dragging leg" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var pose = Pose{ .pos = calc.zero, .face = v(0, 0, 1), .pace = 1 };
    for (0..16) |i| {
        pose.stride = number(i) * tau / 16;
        pose.stance = Stance.reach(pose.stride);
        pose.stance.rage(Flail.tell * number(i) / 16);
        dress(pose, false, &mesh);
        const rig = Rig.of(pose);
        const arm = rig.arms[horn];
        const sites = [_]V{
            rig.head.point(v(-11, 16, -4)),
            rig.ribs.point(v(-12, 0, 12)),
            arm.elbow.lerp(arm.hand, 0.24),
            rig.gait.foot(rotten).at.add(up.scale(24)),
        };
        for (sites) |site| {
            const at = pose.world().point(site);
            for (mesh.vertices.items) |vertex| {
                if (wardrobe.partAt(vertex.uv.x) == .shambler_cap and vertex.p.distance(at) < 12 * scale) break;
            } else return error.MissingGrowth;
        }
    }
}

test "the shambler carries its crown forward and swings opposite the leading foot" {
    var pose = Pose{ .pos = calc.zero, .face = v(0, 0, 1), .pace = 1 };
    const rest = Rig.of(pose);
    try std.testing.expect(rest.head.origin.z > rest.ribs.origin.z + 28);
    try std.testing.expect(rest.head.origin.y > 190);
    const camera = @import("play_camera.zig").offset.normalize();
    const screen_up = v(0, camera.z, -camera.y);
    try std.testing.expect(rest.head.z.dotProduct(camera) > 0.7);
    try std.testing.expect(rest.head.origin.subtract(rest.pelvis.origin).dotProduct(screen_up) > 40);
    pose.stride = std.math.pi;
    const trailing = Rig.of(pose);
    try std.testing.expect(rest.gait.foot(horn).at.z > trailing.gait.foot(horn).at.z);
    try std.testing.expect(rest.arms[claw].hand.z > trailing.arms[claw].hand.z);
    try std.testing.expect(rest.arms[horn].hand.z < trailing.arms[horn].hand.z);
    for (0..64) |i| {
        pose.stride = number(i) * tau / 64;
        const rig = Rig.of(pose);
        for (sides, 0..) |side, j| {
            const hip = rig.pelvis.point(v(11 * side, 0, 0));
            try std.testing.expect(hip.distance(rig.gait.foot(j).at) < thigh_length + shin_length);
        }
    }
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const root = Frame{ .x = v(1, 0, 0), .y = up, .z = v(0, 0, 1) };
    const fig = Figure{ .mesh = mesh.start(), .map = .{ .frame = root, .uv_scale = scale, .facet_contrast = 0.74 }, .flash = flash, .fitting = p.fitting };
    const rig = Rig.of(p);
    const s = Skin.of(fig, p);
    if (p.shattered) |t| {
        shatter(s, rig, t);
    } else {
        for (0..2) |i| leg(s, rig, i);
        torso(s, rig);
        overgrowth(s, rig);
        boneArm(s, rig);
        hornArm(s, rig);
        skullHead(s, rig);
        threads(s, rig, p);
    }
    const outer = p.world();
    for (mesh.vertices.items) |*vertex| vertex.p = outer.point(vertex.p);
}

fn shatter(s: Skin, rig: Rig, t: f32) void {
    const mesh = s.bone.mesh;
    const spots = [_][2]V{
        .{ rig.arms[0].shoulder, rig.arms[0].elbow },                              .{ rig.arms[0].elbow, rig.arms[0].hand },
        .{ rig.arms[1].shoulder, rig.arms[1].elbow },                              .{ rig.pelvis.point(v(14, 0, 0)), rig.gait.foot(1).at.add(v(0, 20, 0)) },
        .{ rig.pelvis.point(v(-14, 0, 0)), rig.gait.foot(0).at.add(v(0, 20, 0)) }, .{ rig.gait.foot(1).at, rig.gait.foot(1).at.add(v(4, 33, 6)) },
        .{ rig.gait.foot(0).at, rig.gait.foot(0).at.add(v(-4, 33, 6)) },
    };
    for (spots, 0..) |ends, i| {
        const start = mesh.vertices.items.len;
        skeleton.longBone(s.bone, ends[0], ends[1], 3.8);
        fling(mesh, start, t, i);
    }
    const chest = model.framed(s.bone, rig.ribs);
    for (sides, 0..) |side, j| for (0..3) |i| {
        const start = mesh.vertices.items.len;
        const y = 9 - 9 * number(i);
        skeleton.arch(chest, &.{ v(0, y + 3, -9), v(side * 21, y + 1, -4), v(side * 18, y - 3, 11), v(side * 3, y - 1, 16) }, up, 2.9, 3.3, skeleton.ivory);
        fling(mesh, start, t, 10 + 3 * j + i);
    };
    const start = mesh.vertices.items.len;
    skeleton.skull(model.framed(s.bone, rig.head.scaled(0.8)), 0);
    fling(mesh, start, t, 23);
}
