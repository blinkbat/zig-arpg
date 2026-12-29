const std = @import("std");
const rl = @import("raylib");
const ai = @import("foe_ai.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const fx = @import("fx.zig");
const hazards = @import("fungal_hazards.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const sim_time = @import("sim_time.zig");
const wardrobe = @import("wardrobe.zig");

const Foe = foes.Foe;
const Figure = model.Figure;
const Frame = paper.Frame;
const Part = wardrobe.Part;
const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const tau = std.math.tau;
const tick = sim_time.tick;
const number = calc.number;
const tone = paper.tintHex;
const up = v(0, 1, 0);

pub const Move = enum(u8) { screech, sprout };

pub const marks = paper.Marks{ .bar = 2.94, .lock = 1.19 };
pub const girth: f32 = 0.74;
pub const speed: f32 = 1.6;
pub const aggro: f32 = 8;
const keep_away: f32 = 9;
const lose: f32 = 13;
const turn_rate: f32 = 5.5;
const crop = 3;
const breather: f32 = 1.6;
pub const corpse_hold: f32 = 1.5;
const settle_time: f32 = 0.7;

const step_length: f32 = 0.2;
pub const cadence = tau * speed / (4 * step_length);

pub const Wail = struct {
    age: f32,
    shown: f32 = 1,

    pub const start: f32 = 0.7;
    pub const reach: f32 = 4.6;
    pub const flight: f32 = 0.62;
    pub const tail: f32 = 0.24;
    const edge: f32 = 0.16;

    pub fn radius(w: Wail) f32 {
        return lerp(start, reach, calc.ramp(w.age, 0, flight));
    }

    pub fn opacity(w: Wail) f32 {
        return w.shown * calc.ease(w.age, 0, 0.05) * (1 - calc.ease(w.age, flight - 0.06, flight + tail));
    }

    pub const corners = 80;
    pub const Echo = struct { lag: f32, width: f32, strength: f32 };
    pub const echoes = [_]Echo{
        .{ .lag = 0, .width = 0.075, .strength = 1 },
        .{ .lag = 0.29, .width = 0.10, .strength = 0.63 },
        .{ .lag = 0.58, .width = 0.08, .strength = 0.38 },
    };

    pub fn corner(w: Wail, origin: V, echo: Echo, i: usize) struct { at: V, out: V, strength: f32 } {
        const a = tau * number(i % corners) / corners;
        const out = v(@cos(a), 0, @sin(a));
        const phase = 18 * w.age - 5 * echo.lag;
        const wave = 0.65 * @sin(7 * a + phase) + 0.35 * @sin(13 * a - phase);
        const radius_here = w.radius() - echo.lag * (1 + 0.16 * wave);
        return .{
            .at = origin.add(out.scale(radius_here)).add(v(0, 0.12 + 0.035 * wave, 0)),
            .out = out,
            .strength = if (echo.lag == 0) 1 else calc.ease(radius_here, 0.4, start) * calc.ease(wave, -0.9, 0.45),
        };
    }

    fn touches(w: Wail, origin: V, prey: ai.Prey, area: *arena.Arena) bool {
        if (w.age <= 0 or w.age > flight) return false;
        const band = prey.radius + edge;
        return @abs(calc.distXZ(origin, prey.pos) - w.radius()) <= band and combat.radialReach(origin, prey.pos, reach + band, area);
    }
};

pub const Cut = struct {
    wail: Wail,
    age: f32 = 0,

    pub const vanish = Wail.tail;
};

pub fn wailOf(f: *const Foe) ?Wail {
    const wail = if (f.wail_cut) |cut|
        Wail{ .age = cut.wail.age + cut.age, .shown = cut.wail.shown * (1 - calc.ease(cut.age, 0, Cut.vanish)) }
    else if (f.state == .recover and f.using(Move, .screech))
        Wail{ .age = f.recoverProgress() * f.attack().recover + (f.slain orelse 0) }
    else
        return null;
    return if (wail.age < Wail.flight + Wail.tail) wail else null;
}

pub fn breakOff(f: *Foe) void {
    if (wailOf(f)) |wail| f.wail_cut = .{ .wail = wail };
    if (f.state == .windup) f.cutShort(f.blow, f.attack().cooldown);
}

pub const Outcome = struct { strike: ai.Strike = .{}, sprouts: usize = 0 };

pub fn acts(f: *const Foe) bool {
    return f.state == .chase or f.state == .windup or f.state == .recover;
}

pub fn advance(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) Outcome {
    switch (f.state) {
        .chase => flee(f, prey.pos, area),
        .windup => {
            f.turnTo(prey.pos, turn_rate);
            f.timer -= tick;
            if (f.timer <= 0) return release(f, effects, area);
        },
        .recover => {
            const heard = if (wailOf(f)) |wail| !f.landed and prey.vulnerable and wail.touches(f.pos, prey, area) else false;
            f.timer -= tick;
            if (f.timer <= 0) f.state = .chase;
            if (!heard) return .{};
            f.landed = true;
            return .{ .strike = .{ .hit = f.hitOf(f.attack(), calc.faceToward(f.pos, prey.pos, f.face)) } };
        },
        .idle, .returning, .stagger, .stunned, .crouch, .dash, .fallen => {},
    }
    return .{};
}

fn release(f: *Foe, effects: *fx.Effects, area: *arena.Arena) Outcome {
    const move = f.currentMove(Move);
    const other = f.wait(Move, switch (move) {
        .screech => .sprout,
        .sprout => .screech,
    });
    f.finishWindup();
    other.* = @max(other.*, f.attack().recover + breather);
    switch (move) {
        .screech => {
            const dust = ai.Dust{ .count = 2, .splash = 0.6, .speed = 1.5, .size = 1 };
            dust.ring(f.pos, girth, 9, 1, effects, area);
            return .{ .strike = .{ .tremor = .{ .at = f.pos, .strength = 0.7, .duration = Wail.flight } } };
        },
        .sprout => {
            effects.burst(.crystal_mote, f.pos.add(up), calc.zero, 14, 1.5);
            return .{ .sprouts = crop };
        },
    }
}

pub fn sproutBed(f: *const Foe, hero: V) hazards.Bed {
    const reach = f.blowFor(Move, .sprout).reach;
    const toward = calc.faceToward(f.pos, hero, f.face);
    return .{
        .middle = calc.offsetXZ(f.pos, toward, @min(0.5 * reach, 0.5 * calc.distXZ(f.pos, hero))),
        .reach = reach,
        .strain = .split_morel,
        .spared = .{ .at = f.pos, .radius = girth },
    };
}

fn flee(f: *Foe, hero: V, area: *arena.Arena) void {
    const distance = calc.distXZ(f.pos, hero);
    if (distance > lose) return f.headHome();
    if (combat.sameLevel(f.pos, hero)) for (std.enums.values(Move)) |move| {
        if (distance > f.blowFor(Move, move).trigger or !f.ready(Move, move)) continue;
        if (!combat.clearTorso(f.pos, hero, area)) break;
        return f.windUpMove(Move, move);
    };
    const dir = if (distance < keep_away) escape(f, hero, distance, area) else null;
    const way = dir orelse return f.turnTo(hero, turn_rate);
    f.face = calc.turnToward(f.face, way, turn_rate * tick);
    const before = f.pos;
    f.pos = area.moveAlong(f.pos, way, speed * calc.ease(calc.dotXZ(f.face, way), 0.2, 0.9) * tick);
    f.stride += f.strideOver(calc.distXZ(before, f.pos), 1);
}

fn escape(f: *const Foe, hero: V, distance: f32, area: *arena.Arena) ?V {
    const probe: f32 = 1.2;
    const away = calc.faceToward(hero, f.pos, f.face);
    var best: f32 = 0;
    var way: ?V = null;
    for ([_]f32{ 0, 0.45, -0.45, 0.9, -0.9, 1.4, -1.4 }) |turn| {
        const dir = calc.Rotation.of(turn).yaw(away);
        const end = area.moveAlong(f.pos, dir, probe);
        const run = calc.distXZ(f.pos, end);
        if (run < 0.4 * probe or calc.distXZ(end, f.home) > ai.leash_radius) continue;
        const gained = calc.distXZ(end, hero) - distance;
        if (gained <= 0) continue;
        const score = gained + 0.25 * probe * (1 + calc.dotXZ(dir, f.face));
        if (score <= best) continue;
        best = score;
        way = calc.dirXZ(f.pos, end);
    }
    return way;
}

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    eyes: u24 = Part.morel_eyes.pigment(),
    clock: f32 = 0,
    stride: f32 = 0,
    pace: f32 = 0,
    squat: f32 = 0,
    pitch: f32 = 0,
    roll: f32 = 0,
    swell: f32 = 0,
    throb: f32 = 0,
    gape: f32 = 0,
    thrust: f32 = 0,
    shiver: f32 = 0,
    glow: f32 = rest_glow,
    splay: f32 = 0,
    wilt: f32 = 0,
    wail: ?Wail = null,

    const rest_glow: f32 = 0.9;

    pub fn of(f: *const Foe, time: f32) Pose {
        var p = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting, .clock = f.lifeClock(time), .stride = f.stride, .pace = f.pace, .wail = wailOf(f) };
        p.glow = lerp(1.05, rest_glow, f.idleBlend());
        switch (f.state) {
            .windup => switch (f.currentMove(Move)) {
                .screech => p.inhale(f.attackProgress()),
                .sprout => p.strain(f.attackProgress()),
            },
            .recover => switch (f.currentMove(Move)) {
                .screech => p.cry(f.recoverProgress() * f.attack().recover),
                .sprout => p.relieve(f.recoverProgress()),
            },
            .stunned => {
                p.squat = 0.42;
                p.roll = 0.09 * f.stunSway();
                p.pitch = 0.12;
                p.glow = 0.3;
                p.gape = 0.3;
            },
            .stagger => {
                p.squat = 0.2;
                p.pitch = -0.2;
            },
            .idle, .chase, .returning, .crouch, .dash, .fallen => {},
        }
        p.pitch -= 0.10 * f.flashLevel();
        p.squat += 0.08 * f.flashLevel();
        if (f.slain) |age| p.collapse(age, f.fate);
        return p;
    }

    pub fn preview(p: *Pose, clock: f32) void {
        p.clock = clock;
    }

    pub fn wear(p: *Pose, cuts: *const wardrobe.Cuts, looks: *const wardrobe.Looks) void {
        p.eyes = cuts.dyed(p.fitting, .morel_eyes, looks);
    }

    fn inhale(p: *Pose, t: f32) void {
        const draw = calc.ease(t, 0, 0.55);
        p.squat = 0.42 * draw;
        p.pitch = 0.17 * draw;
        p.swell = draw;
        p.thrust = -0.13 * draw;
        p.shiver = calc.ease(t, 0.35, 1);
        p.glow = lerp(p.glow, 1.7, calc.ease(t, 0.1, 1));
    }

    fn cry(p: *Pose, seconds: f32) void {
        const spent = calc.ease(seconds, 0, 0.09);
        const loud = calc.window(seconds, 0, 0.09, Wail.flight, Wail.flight + 0.45);
        p.squat = 0.42 * (1 - spent);
        p.pitch = 0.17 * (1 - spent) - 0.36 * loud;
        p.swell = 1 - 1.25 * spent + 0.25 * calc.ease(seconds, Wail.flight, Wail.flight + 0.6);
        p.thrust = 0.16 * loud - 0.13 * (1 - spent);
        p.gape = loud;
        p.shiver = @max(1 - spent, loud);
        p.glow = lerp(lerp(1.7, p.glow, spent), 2.2, loud);
    }

    fn strain(p: *Pose, t: f32) void {
        const press = calc.ease(t, 0, 0.35);
        const push = calc.ease(t, 0.86, 1);
        p.squat = 0.46 * press * (1 - 0.55 * push);
        p.throb = press;
        p.swell = 0.55 * press + 0.7 * push;
        p.shiver = 0.45 * press;
        p.pitch = 0.1 * press;
        p.glow = lerp(p.glow, 1.3, press);
    }

    fn relieve(p: *Pose, t: f32) void {
        const left = 1 - calc.ease(t, 0, 0.8);
        p.squat = 0.46 * 0.45 * left;
        p.throb = left;
        p.swell = 1.25 * left * @cos(9 * t);
        p.shiver = 0.45 * left;
        p.pitch = 0.1 * left;
        p.glow = lerp(p.glow, 1.3, left);
    }

    fn collapse(p: *Pose, age: f32, fate: u32) void {
        const t = calc.ease(age, 0, settle_time);
        const drop = calc.plunge(calc.ramp(age, 0, 0.6 * settle_time), 0);
        const side: f32 = if (fate & 1 == 0) -1 else 1;
        p.squat = lerp(p.squat, 1, drop);
        p.pitch = lerp(p.pitch, 0.10, t);
        p.roll = lerp(p.roll, side * lerp(0.07, 0.15, calc.scatter(fate % 997)), t);
        p.splay = t;
        p.wilt = calc.ease(age, 0.1, corpse_hold);
        p.gape = lerp(p.gape, 0.55, t);
        p.glow *= 1 - t;
        inline for (.{ "swell", "throb", "thrust", "shiver", "pace" }) |field| @field(p, field) *= 1 - t;
    }

    fn breath(p: Pose, phase: f32) f32 {
        return (1 - p.wilt) * @sin(2.1 * p.clock + phase);
    }

    fn root(p: Pose) Frame {
        return model.frameOf(p.pos, p.face);
    }

    fn trunk(p: Pose) Frame {
        const bob = 0.060 * p.pace * @abs(@sin(p.stride)) + 0.012 * p.breath(0);
        const quake = 0.018 * p.shiver;
        const at = v(quake * @sin(71 * p.clock), bob - (pivot - flat_height) * p.squat, quake * @cos(83 * p.clock));
        return .turned(at.add(v(0, pivot, 0)), 0, -p.pitch, p.roll + 0.098 * p.pace * @sin(p.stride - 0.42));
    }

    fn crown(p: Pose) Frame {
        var frame = p.trunk().nested(.turned(cap_seat, 0, cap_tilt, 0));
        const fat = 1 + 0.045 * p.swell + 0.015 * p.breath(0.4) + 0.08 * p.wilt;
        frame.x = frame.x.scale(fat);
        frame.z = frame.z.scale(fat);
        frame.y = frame.y.scale((1 + 0.10 * p.swell) * (1 - 0.30 * p.wilt));
        return frame;
    }

    fn skull(p: Pose) Frame {
        const nod = skull_tilt + 0.05 * p.breath(1.3) + 0.12 * p.pace * @sin(p.stride);
        const droop = 0.5 * p.splay;
        return p.trunk().nested(.turned(v(0.018, 0.30 + 0.06 * p.gape, 0.575 + p.thrust), 0.13 * p.pace * @sin(0.5 * p.stride), 0.33 - 0.21 * p.gape - droop, nod));
    }

    pub fn eyeCenter(p: Pose) V {
        return p.root().nested(p.skull()).point(eyes[0].at.add(v(0, 0, 0.07)));
    }

    pub fn power(p: Pose) f32 {
        return 0.48 * p.glow * p.glow;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 1.08, 0)).add(p.face.scale(0.035)), .radius = 2.19 };
    }
};

const pivot: f32 = 0.84;

const flat_height: f32 = 0.2;
const skull_tilt: f32 = -0.138;

const Leg = struct { hip: V, foot: V, phase: f32, girth: f32, knee: f32 };
const legs = [_]Leg{
    .{ .hip = v(0.33, -0.09, 0.32), .foot = v(0.863, 0, 0.847), .phase = 0, .girth = 0.94, .knee = 0.4 },
    .{ .hip = v(-0.34, -0.10, 0.32), .foot = v(-0.731, 0, 0.752), .phase = 0.5, .girth = 1.04, .knee = -0.3 },
    .{ .hip = v(0.33, -0.07, -0.29), .foot = v(0.84, 0, -0.684), .phase = 0.44, .girth = 1.08, .knee = -0.5 },
    .{ .hip = v(-0.33, -0.08, -0.31), .foot = v(-0.968, 0, -0.65), .phase = 0.94, .girth = 0.89, .knee = 0.6 },
};

fn footing(p: Pose, leg: Leg) V {
    const t = @mod(p.stride / tau + leg.phase, 1);
    const planted = t < 0.56;
    const swing = calc.ramp(t, 0.56, 1);
    const along = step_length * (if (planted) 1.12 - 4 * t else lerp(-1.12, 1.12, calc.ease(swing, 0.06, 0.94)));
    const lift = if (planted) 0 else 0.205 * calc.arch(swing);
    const spread = 1 + 0.16 * p.splay + 0.06 * p.squat;
    return v(leg.foot.x * (spread + 0.52 * lift * p.pace), lift * p.pace, leg.foot.z * spread + along * p.pace);
}

fn stalk(fig: Figure, p: Pose, index: usize) void {
    const leg = legs[index];
    const flesh = Part.morel_flesh.pigment();
    const hip = p.trunk().point(leg.hip);
    const foot = footing(p, leg);
    const front = leg.foot.z > 0;
    const side = std.math.sign(leg.foot.x);
    const out = v(side, 0, if (front) 0.53 else -0.43).normalize();
    const forward = v(side * 0.46, 0, if (front) 1 else -1).normalize();
    const wide = calc.rightXZ(forward);
    const heel = foot.add(v(0, 0.167, 0)).subtract(forward.scale(0.044));
    const ankle = heel.add(v(-side * 0.117, 0.135, if (front) -0.14 else 0.095));
    const arch = if (front) 0.237 - 0.05 * side else 0.114 + 0.04 * side;
    const bow = out.scale(0.138 + 0.078 * leg.knee).add(v(0, arch, 0.11 * leg.knee));
    const elbow = hip.lerp(ankle, 0.56).add(bow.scale(1 - 0.53 * p.squat));
    const bend = elbow.lerp(ankle, 0.31).add(out.scale(0.043));
    const g = leg.girth;
    model.limb(fig, &.{
        .{ .at = hip.subtract(out.scale(0.12)), .w = 0.17 * g, .h = 0.15 * g, .shade = 0.58 },
        .{ .at = hip.lerp(elbow, 0.58).add(v(0, 0.022, 0)), .w = 0.149 * g, .h = 0.163 * g, .shade = 0.96 },
        .{ .at = elbow, .w = 0.142 * g, .h = 0.132 * g, .shade = 1.07 },
        .{ .at = bend, .w = 0.101 * g, .h = 0.112 * g },
        .{ .at = ankle, .w = 0.094 * g, .h = 0.106 * g },
        .{ .at = heel, .w = 0.132 * g, .h = 0.121 * g, .shade = 0.89 },
        .{ .at = foot.add(v(0, 0.062, 0)), .w = 0.146 * g, .h = 0.097 * g, .shade = 0.72 },
    }, wide, 5, flesh, 73 + index * 131, 0.138);
    for ([_]f32{ -1, 0, 1 }) |digit| {
        const spread = wide.scale(g * digit);
        const center = foot.add(spread.scale(0.102));
        const tip = center.add(forward.scale(if (digit == 0) 0.202 else 0.131)).add(spread.scale(0.014));
        const high = heel.add(spread.scale(0.075)).add(forward.scale(0.058)).add(v(0, if (digit == 0) 0.035 else -0.012, 0));
        const base = center.subtract(forward.scale(0.085));
        const a = base.add(wide.scale(0.083 * g));
        const b = base.subtract(wide.scale(0.083 * g));
        const c = tip.subtract(wide.scale(0.057 * g));
        const d = tip.add(wide.scale(0.057 * g));
        fig.tri(a, b, high, 0x512336);
        fig.tri(b, c, high, 0x592236);
        fig.tri(c, d, high, 0x662837);
        fig.tri(d, a, high, 0x592339);
    }
}

const cap_seat = v(0, 0.66, -0.067);
const cap_tilt: f32 = 0.16;

const Shelf = struct { at: V, yaw: f32, wide: f32, long: f32, droop: f32 };
const shelves = [_]Shelf{
    .{ .at = v(0.37, 0.218, 0.10), .yaw = 1.31, .wide = 0.19, .long = 0.45, .droop = -0.01 },
    .{ .at = v(-0.39, 0.219, 0.17), .yaw = -1.38, .wide = 0.19, .long = 0.45, .droop = -0.03 },
};

const across = 10;
const length = 16;
const Brim = [2 * across + length + 1]V;

fn cortex(fig: Figure, p: Pose, side: f32) Brim {
    const skin = tone(Part.morel_folds.pigment(), 1 - 0.28 * p.wilt);
    const wine = wardrobe.blendHex(skin, 0x481029, 0.86);
    const profile = [_]f32{ 0.24, 0.60, 0.84, 0.96, 1, 0.96, 0.88, 0.73, 0.55, 0.32, 0 };
    const widths = [_]f32{ 0, 0.048, 0.117, 0.22, 0.355, 0.50, 0.64, 0.76, 0.87, 0.96, 1 };
    const relief = if (side > 0)
        [_]f32{ 0.32, 1, 0.65, 0.05, 0.12, 0.93, 0.93, 0.09, 0.04, 0.92, 1, 0.16, 0.01, 0.94, 1, 0.22, 0.50 }
    else
        [_]f32{ 0.38, 1, 0.79, 0.02, 0.06, 0.83, 1, 0.73, 0.04, 0.006, 0.66, 1, 0.70, 0.02, 0.23, 1, 0.66 };
    const sweep = [_]f32{ 0, 0.028, 0.114, 0.137, 0.065, -0.104, -0.185, -0.086, -0.145, -0.29, -0.34 };
    const hook = [_]f32{ 0, 0.10, 0.21, 0.17, -0.07, -0.15, -0.087, 0.17, 0.16, 0.052, -0.06 };
    const curl = [_]f32{ 0, -0.05, -0.071, -0.116, 0.05, 0.23, 0.195, -0.10, -0.23, -0.054, -0.028 };
    const edge = [_]f32{ 0, 0.051, 0.106, 0.149, 0.155, 0.115, 0.001, -0.086, -0.09, -0.14, -0.17 };
    var brim: Brim = undefined;
    var previous: [across + 1]V = undefined;
    for (relief, 0..) |ridge, j| {
        const t = number(j) / length;
        var row: [across + 1]V = undefined;
        for (&row, widths, profile, 0..) |*at, x, h, i| {
            const round = @max(0, @sin(std.math.pi * t));
            const front = 1 - calc.ease(t, 0.34, 0.77);
            const path = if (side > 0) lerp(sweep[i], hook[i], calc.ease(t, 0.13, 0.46)) else curl[i];
            const wave = lerp(0.15 * @sin(9 * x - 6 * t + side), path, front);
            const turn = if (side > 0) calc.window(t, 0.02, 0.28, 0.34, 0.55) else calc.window(t, 0.21, 0.36, 0.41, 0.6);
            const bend = turn * @sin(10 * x - 1.7 * side) * calc.arch(x);
            const a = std.math.pi * t + 0.174 * bend + wave * calc.ease(t, 0, 0.16) * calc.ease(x, 0, 0.15);
            const fold = if (i == 0) 0 else ridge;
            const pulse = 0.018 * p.breath(a + side) + 0.055 * p.throb * @sin(15 * p.clock + 3 * a + side);
            const depth = (fold - 0.43) * (0.187 + pulse * calc.ease(x, 0, 0.12));
            const seam = 0.215 * @sin(5.3 * t - 0.76) * round + 0.026;
            const reach = (1.16 - 0.088 * side) * (0.75 + 0.25 * round) + 0.089 * fold;
            const meander = (0.080 * @sin(t * 10 + side) + 0.066 * @sin(14 * t + 7 * x)) * calc.arch(x) * round;
            const hump = if (i == 0) 0.90 else 0.917 + depth + side * 0.132;
            const y = h * @sin(a) * hump + edge[i] * (1 - round) - x * round * (0.15 + 0.04 * side);
            const z = @cos(a) * (0.72 + 0.184 * @sin(3.42 * x) + depth * h) - x * (0.13 + 0.20 * side) - 0.074 * side * round * calc.arch(x);
            at.* = v(seam * (1 - x) + side * (x * reach + meander + 0.054 * turn * calc.arch(x)), y, z);
            if (j == 0) brim[i] = at.*;
            if (j == length) brim[brim.len - 1 - i] = at.*;
            if (i == across) brim[across + j] = at.*;
        }
        if (j != 0) for (0..across) |i| {
            const summit = 0.5 * (ridge + relief[j - 1]);
            const pigment = wardrobe.blendHex(wine, skin, if (i == 0) 0.10 else summit);
            const color = tone(pigment, (0.83 + 0.38 * summit) * fig.map.worn(40 * j + i, 0.10));
            const k = i + 1;
            if (side > 0) fig.quad(previous[i], previous[k], row[k], row[i], color) else fig.quad(previous[k], previous[i], row[i], row[k], color);
        };
        previous = row;
    }
    return brim;
}

fn funnel(fig: Figure, p: Pose, side: f32, brim: Brim) void {
    const flesh = Part.morel_flesh.pigment();
    const heave = 1 + 0.035 * p.breath(2) + 0.10 * p.swell;
    const crown = p.crown();
    const trunk = p.trunk();
    const count = brim.len - 1;
    var prev: V = undefined;
    var shoulder: V = undefined;
    var hip: V = undefined;
    for (0..count + 1) |i| {
        const point = crown.point(brim[if (side > 0) i else count - i]);
        const a = std.math.pi * (number(i) / count + @as(f32, if (side > 0) 0 else 1));
        const ray = v(@sin(a), 0, @cos(a));
        const radius: f32 = if (i % 2 == 0) 0.475 else 0.384;
        const neck = trunk.point(ray.scale(radius * heave).add(v(0, 0.102 + 0.17 * ray.z, 0)));
        if (i > 0) {
            const shade: f32 = if (i % 2 == 0) 0.61 else 0.87;
            fig.quad(shoulder, neck, point, prev, tone(flesh, shade));
            fig.tri(hip, neck, shoulder, tone(flesh, 0.88 * shade));
        }
        if (i % 2 == 0) {
            const next = trunk.point(ray.scale(0.417 * heave).add(v(0, -0.29, 0)));
            if (i > 0) {
                fig.tri(hip, next, neck, tone(flesh, 0.84));
                fig.tri(trunk.point(v(0, -0.41, 0)), next, hip, tone(flesh, 0.68));
            }
            hip = next;
        }
        prev = point;
        shoulder = neck;
    }
}

pub fn shedSpores(f: *const Foe, clock: f32, effects: *fx.Effects) void {
    const random = effects.random();
    if (f.hp == 0 or random.float(f32) >= 4 * tick) return;
    const p = Pose.of(f, clock);
    const s = shelves[random.uintLessThan(usize, shelves.len)];
    const rim = p.root().nested(p.trunk()).nested(.turned(s.at, s.yaw, s.droop, 0));
    const at = rim.point(v(calc.between(random, -0.44, 0.44) * s.wide, 0, 0.98 * s.long));
    effects.burstAt(.volatile_spore, at, rim.z, 1, 0.18);
}

fn shelf(fig: Figure, s: Shelf, skin: u24, salt: usize) void {
    const count = 6;
    const part = model.framed(fig, .turned(s.at, s.yaw, s.droop, 0));
    var top: [count]V = undefined;
    var low: [count]V = undefined;
    for (&top, &low, 0..) |*high, *under, i| {
        const t = number(i) / (count - 1);
        const x = lerp(-1, 1, t);
        const reach = s.long * @sqrt(@sin(std.math.pi * lerp(0.10, 0.90, t))) * part.map.worn(salt + i, 0.22);
        const wave = 0.022 * @sin(4.1 * x + number(salt % 7));
        high.* = v(x * s.wide, wave + 0.04, reach);
        under.* = v(0.92 * x * s.wide, wave - 0.036, 0.93 * reach);
    }
    const root_high = v(0, 0.135, -0.10);
    const root_low = v(0, -0.051, -0.10);
    for (top[0 .. count - 1], top[1..], low[0 .. count - 1], low[1..], 0..) |a, b, c, d, i| {
        part.tri(root_high, a, b, tone(skin, part.map.worn(salt + 10 + i, 0.2)));
        part.quad(c, d, b, a, tone(skin, 1.2));
        part.tri(root_low, d, c, tone(skin, 0.55));
    }
}

const Eye = struct { at: V, size: f32 };
const eyes = [_]Eye{
    .{ .at = v(-0.012, 0.196, 0.239), .size = 0.090 },
    .{ .at = v(0.179, 0.085, 0.153), .size = 0.053 },
    .{ .at = v(-0.195, 0.060, 0.163), .size = 0.058 },
};
const socket_plum: u24 = 0x482039;

fn head(base: Figure, p: Pose) void {
    const bone = Part.morel_skull.pigment();
    const fig = model.framed(base.painted(.morel_skull), p.skull());
    const sides = 14;
    var skull: [sides]V = undefined;
    var lip: [sides]V = undefined;
    var throat: [sides]V = undefined;
    const open = lerp(0.415 + 0.116 * p.breath(1), 1, p.gape);
    const cheek_x = [_]f32{ -0.03, 0.148, 0.295, 0.324, 0.247, 0.208, 0.139, 0.012, -0.162, -0.222, -0.271, -0.335, -0.30, -0.164 };
    const cheek_y = [_]f32{ 0.45, 0.36, 0.26, 0.052, -0.09, -0.229, -0.373, -0.469, -0.37, -0.224, -0.096, 0.038, 0.237, 0.32 };
    const rim_x = [_]f32{ -0.08, 0.43, 0.79, 0.91, 0.96, 0.81, 0.5, 0.065, -0.53, -0.87, -0.96, -0.88, -0.69, -0.49 };
    const rim_y = [_]f32{ 0.014, 0.041, 0.139, 0.28, 0.50, 0.77, 0.92, 1, 0.91, 0.75, 0.56, 0.31, 0.18, 0.062 };
    const hollow = v(0.026, -0.235 - 0.214 * open, 0.085);
    for (0..sides) |i| {
        const fall = rim_y[i] * open;
        const corner = @abs(rim_x[i]);
        skull[i] = v(cheek_x[i], cheek_y[i] - 0.376 * fall, 0.151 - 0.17 * corner + 0.21 * fall + 0.063 * rim_y[i]);
        lip[i] = v((0.104 + 0.105 * open) * rim_x[i], 0.043 - 0.371 * rim_y[i] - 0.398 * fall, 0.265 - 0.11 * corner + 0.15 * fall + 0.023 * rim_y[i]);
        throat[i] = lip[i].lerp(hollow, 0.51);
    }
    const back = paper.section(sides, v(0, 0.12, -0.415), v(0, 1, 0), v(1, 0, 0), 0.409, 0.371);
    const dark = fig.plain();
    for (0..sides) |i| {
        const j = (i + 1) % sides;
        fig.quad(back[j], back[i], skull[i], skull[j], tone(bone, 0.855));
        fig.quad(skull[j], skull[i], lip[i], lip[j], tone(bone, fig.map.worn(730 + i, 0.13)));
        dark.quad(lip[j], lip[i], throat[i], throat[j], tone(socket_plum, 0.63 + 0.22 * rim_y[i]));
        const depth = calc.ease(rim_y[i], 0.27, 0.82);
        dark.tri(throat[j], throat[i], hollow, wardrobe.blendHex(0x231329, p.eyes, 0.42 * depth * calc.ramp(p.glow, 0, 1)));
    }
    for (eyes) |eye| socket(fig, p, eye);
    for ([_]usize{ 0, 2, 5, 6, 8, 11, 13 }, [_]f32{ 0.074, 0.143, 0.106, 0.084, 0.138, 0.098, 0.118 }) |i, size| {
        const a = lip[i];
        const b = lip[(i + 1) % sides];
        const upper = i < 3 or i > 9;
        const sign: f32 = if (upper) -1 else 1;
        const mid = a.lerp(b, 0.5);
        const root = mid.add(v(0, -sign * 0.025, 0.027));
        const tip = mid.add(v(-0.23 * mid.x, sign * size * (0.75 + 0.37 * open), if (upper) 0.028 else -0.022));
        fig.tri(b, a, tip, tone(bone, 0.83));
        fig.tri(root, b, tip, tone(bone, 1.15));
        fig.tri(a, root, tip, tone(bone, 0.98));
    }
}

fn socket(fig: Figure, p: Pose, eye: Eye) void {
    const sides = 7;
    const out = v(eye.at.x * 1.57, eye.at.y * 1.46, 1).normalize();
    const axes = paper.basis(out, up, 0.98);
    const size = eye.size * lerp(0.96, 1.04, calc.ramp(p.glow, 1, 2.2));
    const lit = if (p.glow > 0.02) fig.banded(wardrobe.eye_glow_band) else fig.plain();
    const shine = calc.ramp(p.glow, 0, 1);
    const color = wardrobe.blendHex(wardrobe.blendHex(socket_plum, p.eyes, lerp(0.12, 1, shine)), 0xf2fff8, 0.21 * calc.ramp(p.glow, 1, 2.2));
    const root = paper.section(sides, eye.at.subtract(out.scale(0.11)), axes.x, axes.y, 1.97 * size, 1.95 * size);
    const rim = paper.section(sides, eye.at.add(out.scale(0.020)), axes.x, axes.y, 1.45 * size, 1.37 * size);
    const ball = paper.section(sides, eye.at.add(out.scale(0.009)), axes.x, axes.y, 0.89 * size, 0.89 * size);
    fig.join(&root, &rim, tone(Part.morel_skull.pigment(), 0.95));
    fig.plain().join(&rim, &ball, socket_plum);
    const center = eye.at.add(out.scale(0.012 + 0.62 * size));
    for (0..sides) |i| lit.tri(center, ball[i], ball[(i + 1) % sides], tone(color, 0.76 + 0.22 * fig.map.worn(120 + i, 0.54)));
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const base = Figure{ .mesh = mesh.start(), .map = .{ .frame = p.root(), .seed = 3, .facet_contrast = 0.7 }, .flash = flash, .fitting = p.fitting };
    for (0..legs.len) |i| stalk(base.painted(.morel_flesh), p, i);
    const cap = model.framed(base.painted(.morel_folds), p.crown());
    for ([_]f32{ -1, 1 }) |side| funnel(base.painted(.morel_flesh), p, side, cortex(cap, p, side));
    const stem = model.framed(base.painted(.morel_folds), p.trunk());
    for (shelves, 0..) |s, i| shelf(stem, s, 0xd66739, 1900 + 40 * i);
    shelf(stem, .{ .at = v(0.45, 0.103, 0.02), .yaw = 1.64, .wide = 0.16, .long = 0.42, .droop = -0.06 }, 0xc35630, 2010);
    head(base, p);
    for (mesh.vertices.items) |*vertex| vertex.p.y = @max(vertex.p.y, p.pos.y);
}

const sim = @import("game.zig");
const fixture = @import("game_fixture.zig");
const expect = std.testing.expect;

fn screeching(distance: f32, area: *arena.Arena) sim.Game {
    var g = fixture.loneFoe(.split_morel, distance, area);
    g.traveler.tips.skipPausing();
    g.foes[0].face = v(0, 0, 1);
    g.foes[0].windUpMove(Move, .screech);
    g.foes[0].setWindupProgress(1);
    return g;
}

test "split morel plants diagonal pairs through a scuttle and clears each foot" {
    const f = Foe.spawn(.split_morel, calc.zero);
    var p = Pose.of(&f, 0);
    p.pace = 1;
    var last: [legs.len]V = undefined;
    var raised = [_]bool{false} ** legs.len;
    for (0..101) |i| {
        p.stride = tau * number(i) / 100;
        const travel = speed * p.stride / cadence;
        var down: usize = 0;
        for (legs, 0..) |leg, k| {
            const foot = footing(p, leg).add(v(0, 0, travel));
            if (foot.y == 0) {
                down += 1;
                if (i > 0 and last[k].y == 0) try expect(calc.distXZ(foot, last[k]) < 0.0001);
            }
            if (foot.y > 0.19) raised[k] = true;
            last[k] = foot;
        }
        try expect(down >= 2);
    }
    for (raised) |lifted| try expect(lifted);
}

test "split morel stays grounded and inside its bounds, and its eyes go dark on death" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = Foe.spawn(.split_morel, v(1, -0.15, 3));
    f.face = v(0.6, 0, 0.8);
    var rest: f32 = 0;
    const moves = std.enums.values(Move);
    const samples = 5;
    const phase_samples = moves.len * samples;
    const death_start = 2 + 2 * phase_samples;
    for (0..death_start + 6) |i| {
        f.state = .chase;
        f.pace = 0;
        if (i == 1) {
            f.pace = 1;
            f.stride = 1.1;
        } else if (i >= 2 and i < death_start) {
            const k = i - 2;
            f.windUpMove(Move, moves[k / samples % moves.len]);
            const t = number(k % samples) / (samples - 1);
            if (k < phase_samples) f.setWindupProgress(t) else {
                f.finishWindup();
                f.setRecoverProgress(t);
            }
        } else if (i >= death_start) {
            f.hp = 0;
            f.fate = @intCast(i);
            f.slain = 0.5 * number(i - death_start);
        }
        const p = Pose.of(&f, 0.37 * number(i));
        dress(p, false, &mesh);
        try expect(!mesh.out_of_memory and mesh.vertices.items.len / 3 <= 1550);
        var soles: usize = 0;
        var lit: usize = 0;
        var height: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            try expect(p.bounds().contains(vertex.p));
            const y = vertex.p.y - f.pos.y;
            try expect(y >= 0);
            if (y < 0.001) soles += 1;
            height = @max(height, y);
            if (wardrobe.bandAt(vertex.uv.x) == wardrobe.eye_glow_band) lit += 1;
        }
        try expect(soles > 0 and height < marks.bar);
        if (i == 0) rest = height;
        if (f.slain != null and f.slain.? >= settle_time) {
            try expect(lit == 0 and p.power() == 0 and height < rest);
        } else try expect(lit > 0 and p.power() > 0);
    }
}

test "split morel backs away from the hero and stays within its leash" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.split_morel, 3, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.state = .chase;
    for (std.enums.values(Move)) |move| f.wait(Move, move).* = 60;
    const before = calc.distXZ(f.pos, g.pos);
    var last = f.pos;
    for (0..sim_time.ticksOf(2.5)) |_| {
        g.update(.{}, area);
        try expect(calc.distXZ(last, f.pos) <= speed * tick * 1.01);
        try expect(calc.distXZ(f.pos, f.home) <= ai.leash_radius);
        last = f.pos;
    }
    try expect(calc.distXZ(f.pos, g.pos) > before + 1.5);
    try expect(speed < @import("hero_motion.zig").walk_speed);
}

test "the living morel sheds fine motes from both shelf fungi" {
    var f = Foe.spawn(.split_morel, v(3, 0, -1));
    f.face = v(0.6, 0, 0.8);
    var effects = fx.Effects{};
    for (0..sim_time.ticksOf(6)) |i| shedSpores(&f, number(i) * tick, &effects);
    const count = effects.next_particle;
    try expect(count > 0 and count < 48);
    var sides = [_]bool{ false, false };
    for (effects.particles[0..count]) |particle| {
        try expect(particle.kind == .volatile_spore and particle.size < 0.04);
        const side = calc.dotXZ(particle.pos.subtract(f.pos), calc.rightXZ(f.face));
        try expect(@abs(side) > 0.7 and particle.pos.y > f.pos.y);
        sides[@intFromBool(side > 0)] = true;
    }
    try expect(sides[0] and sides[1]);
    f.hp = 0;
    for (0..sim_time.ticksOf(3)) |_| shedSpores(&f, 0, &effects);
    try std.testing.expectEqual(count, effects.next_particle);
}

test "screech closes at the contact radius with fading echoes behind it" {
    const origin = v(-3, 1, 4);
    for (0..sim_time.ticksOf(Wail.flight + Wail.tail)) |frame| {
        const w = Wail{ .age = number(frame) * tick };
        for (Wail.echoes) |echo| {
            try std.testing.expectEqual(w.corner(origin, echo, 0), w.corner(origin, echo, Wail.corners));
            for (0..Wail.corners) |i| {
                const point = w.corner(origin, echo, i);
                const radius = calc.distXZ(origin, point.at);
                if (echo.lag == 0) {
                    try std.testing.expectApproxEqAbs(w.radius(), radius, 0.001);
                    try expect(point.strength == 1);
                } else try expect(radius > 0 and radius + echo.width < w.radius());
            }
        }
    }
    for ([_]f32{ 0.025, Wail.flight + 0.1 }) |age| {
        const alpha = (Wail{ .age = age }).opacity();
        try expect(alpha > 0 and alpha < 1);
    }
}

test "screech hits once as its edge arrives and a guard does not stop it" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |guard| {
        var g = screeching(2.8, area);
        defer g.deinit();
        g.face = v(0, 0, -1);
        const hp = g.traveler.hp;
        const input = @import("hero_action.zig").Input{ .guard = guard };
        g.update(input, area);
        while (wailOf(&g.foes[0]).?.radius() < 2) {
            try expect(g.traveler.hp == hp);
            g.update(input, area);
        }
        for (0..sim_time.ticksOf(Wail.flight + Wail.tail)) |_| g.update(input, area);
        try expect(g.traveler.hp == hp - g.foes[0].blowFor(Move, .screech).damage);
    }
}

test "rolling through the screech or standing outside it is safe" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]struct { away: f32, roll: bool }{ .{ .away = 2.8, .roll = true }, .{ .away = Wail.reach + 1.2, .roll = false } }) |case| {
        var g = screeching(case.away, area);
        defer g.deinit();
        const hp = g.traveler.hp;
        g.update(.{}, area);
        for (0..sim_time.ticksOf(1.2)) |_| {
            const near = if (wailOf(&g.foes[0])) |wail| wail.radius() > case.away - 0.9 else false;
            g.update(.{ .roll = case.roll and near, .move = v(0, 0, if (case.roll and near) -1 else 0) }, area);
        }
        try expect(g.traveler.hp == hp);
    }
}

test "killing or stunning a screecher ends the harm and fades the ring" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |kill| {
        var g = screeching(3.4, area);
        defer g.deinit();
        const f = &g.foes[0];
        for (0..sim_time.ticksOf(0.15)) |_| g.update(.{}, area);
        const hp = g.traveler.hp;
        var last = wailOf(f).?.opacity();
        if (kill)
            g.landWeaponHit(0, @import("hero_action.zig").light_strike.hit, @floatFromInt(f.hp), f.ownBody(), g.face, .hit, area)
        else
            f.daze(f.stunThreshold());
        for (0..sim_time.ticksOf(1.2)) |_| {
            g.update(.{}, area);
            const now = if (wailOf(f)) |wail| wail.opacity() else 0;
            try expect(@abs(now - last) < 0.2);
            last = now;
        }
        try expect(last == 0 and g.traveler.hp == hp);
    }
}

test "its mushrooms are smaller and weaker than the Fungal Warden's and spare its own body" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.split_morel, 4, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.windUpMove(Move, .sprout);
    f.setWindupProgress(1);
    g.update(.{}, area);
    const shrooms = g.fungi.shrooms.constSlice();
    try expect(shrooms.len > 0 and shrooms.len <= crop);
    for (shrooms) |s| {
        try expect(s.strain == .split_morel);
        try expect(s.size <= hazards.Strain.split_morel.sizes()[1]);
        try expect(calc.distXZ(s.pos, f.pos) >= girth);
    }
    try expect(hazards.Strain.split_morel.sizes()[1] < hazards.Strain.neruj.sizes()[1]);
    try expect(hazards.Strain.split_morel.blow().damage < hazards.Strain.neruj.blow().damage);
}
