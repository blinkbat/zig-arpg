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

pub const Move = enum(u8) { screech, sprout, fan, ring, line, echo, puffs };
pub const encore: f32 = 1.12;

pub const marks = paper.Marks{ .bar = 3.52, .lock = 1.42 };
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

const step_length: f32 = 0.34;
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
        return w.age > 0 and w.age <= flight and prey.touchedByRing(origin, w.radius(), reach, edge, area);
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
    else if (f.state == .recover and (f.using(Move, .screech) or f.using(Move, .echo))) pulsing: {
        const elapsed = f.recoverProgress() * f.attack().recover;
        const age = if (f.using(Move, .echo) and elapsed >= encore) elapsed - encore else elapsed;
        break :pulsing Wail{ .age = age + (f.slain orelse 0) };
    } else return null;
    return if (wail.age < Wail.flight + Wail.tail) wail else null;
}

pub fn breakOff(f: *Foe) void {
    if (wailOf(f)) |wail| f.wail_cut = .{ .wail = wail };
    if (f.state == .windup) f.cutShort(f.blow, f.attack().cooldown);
}

pub const Outcome = struct {
    strike: ai.Strike = .{},
    sprouts: usize = 0,
    puffs: bool = false,
    plants: std.BoundedArray(V, 3) = .{},

    fn plant(out: *Outcome, f: *const Foe, forward: f32, side: f32) void {
        out.plants.appendAssumeCapacity(calc.offsetXZ(f.pos, f.face, forward).add(calc.rightXZ(f.face).scale(side)));
    }
};

fn pattern(f: *const Foe, beat: usize) Outcome {
    var out = Outcome{};
    const i = number(beat);
    switch (f.currentMove(Move)) {
        .fan => for ([_]f32{ -1, 0, 1 }) |side| out.plant(f, 1.63 + 1.48 * i - 0.32 * @abs(side), side * (1.32 + 0.62 * i)),
        .ring => {
            const a = 0.32 + 0.62 * i;
            const radius = 2.65 - 0.20 * i;
            for ([_]f32{ -1, 1 }) |side| out.plant(f, 4.72 + radius * @cos(a), side * radius * @sin(a));
        },
        .line => out.plant(f, 1.45 + 1.51 * i, 0),
        else => unreachable,
    }
    return out;
}

fn nextBeat(f: *Foe, before: f32, after: f32, effects: *fx.Effects, area: *arena.Arena) Outcome {
    const move = f.currentMove(Move);
    const interval: f32 = switch (move) {
        .fan => 0.26,
        .ring => 0.24,
        .line => 0.16,
        .echo => {
            if (before < encore and after >= encore) {
                f.landed = false;
                return emitWail(f, effects, area);
            }
            return .{};
        },
        else => return .{},
    };
    const count: usize = switch (move) {
        .fan => 3,
        .ring => 4,
        else => 5,
    };
    if (sim_time.beats(before, after, interval)) {
        const beat: usize = @intFromFloat(after / interval);
        if (beat < count) return pattern(f, beat);
    }
    return .{};
}

pub fn acts(f: *const Foe) bool {
    return f.state == .chase or f.state == .windup or f.state == .recover;
}

pub fn advance(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects, random: std.Random) Outcome {
    switch (f.state) {
        .chase => flee(f, prey.pos, area, random),
        .windup => {
            if (f.attackProgress() < 0.70) f.turnTo(prey.pos, turn_rate);
            f.timer -= tick;
            if (f.timer <= 0) return release(f, effects, area);
        },
        .recover => {
            const before = f.recoverProgress() * f.attack().recover;
            const heard = if (wailOf(f)) |wail| !f.landed and prey.vulnerable and wail.touches(f.pos, prey, area) else false;
            f.timer -= tick;
            if (f.timer <= 0) f.state = .chase;
            if (!heard) return nextBeat(f, before, f.recoverProgress() * f.attack().recover, effects, area);
            f.landed = true;
            return .{ .strike = .{ .hit = f.hitOf(f.attack(), calc.faceToward(f.pos, prey.pos, f.face)) } };
        },
        .idle, .fleeing, .returning, .stagger, .stunned, .crouch, .dash, .fallen => {},
    }
    return .{};
}

fn emitWail(f: *Foe, effects: *fx.Effects, area: *arena.Arena) Outcome {
    const dust = ai.Dust{ .count = 2, .splash = 0.6, .speed = 1.5, .size = 1 };
    dust.ring(f.pos, girth, 9, 1, effects, area);
    return .{ .strike = .{ .tremor = .{ .at = f.pos, .strength = 0.7, .duration = Wail.flight } } };
}

fn release(f: *Foe, effects: *fx.Effects, area: *arena.Arena) Outcome {
    f.finishWindup();
    for (f.recharge[0..std.enums.values(Move).len]) |*wait| wait.* = @max(wait.*, f.attack().recover + breather);
    switch (f.currentMove(Move)) {
        .screech, .echo => return emitWail(f, effects, area),
        .sprout => {
            effects.burst(.crystal_mote, f.pos.add(up), calc.zero, 14, 1.5);
            return .{ .sprouts = crop };
        },
        .fan, .ring, .line => return pattern(f, 0),
        .puffs => return .{ .puffs = true },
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

fn flee(f: *Foe, hero: V, area: *arena.Arena, random: std.Random) void {
    const distance = calc.distXZ(f.pos, hero);
    if (distance > lose) return f.headHome();
    if (combat.sameLevel(f.pos, hero)) {
        if (ai.chooseBlow(f, hero, distance, area, random)) |index| return f.windUp(index);
    }
    const spot = if (distance < keep_away) ai.escape(f, hero, area) else null;
    const way = calc.dirXZ(f.pos, spot orelse return f.turnTo(hero, turn_rate));
    f.face = calc.turnToward(f.face, way, turn_rate * tick);
    const before = f.pos;
    f.pos = area.moveAlong(f.pos, way, speed * calc.ease(calc.dotXZ(f.face, way), 0.2, 0.9) * tick);
    f.stride += f.strideOver(calc.distXZ(before, f.pos), 1);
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
    clench: f32 = 0,
    thrust: f32 = 0,
    cap_roll: f32 = 0,
    shiver: f32 = 0,
    glow: f32 = rest_glow,
    splay: f32 = 0,
    wilt: f32 = 0,
    wail: ?Wail = null,

    const rest_glow: f32 = 0.9;

    pub fn of(f: *const Foe, time: f32) Pose {
        var p = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting, .clock = f.lifeClock(time), .stride = f.stride, .pace = f.pace, .wail = wailOf(f) };
        p.glow = lerp(1.05, rest_glow, f.idleBlend());
        const idle = f.fidgetWeight();
        if (idle > 0) {
            const t = @mod(p.clock, 6.2);
            p.roll = -0.105 * idle * calc.window(t, 0.70, 1.05, 1.14, 1.54);
            p.cap_roll = 0.32 * idle * (calc.window(t, 0.94, 1.22, 1.28, 1.49) - 0.55 * calc.window(t, 1.35, 1.48, 1.51, 1.70));
        }
        switch (f.state) {
            .windup => switch (f.currentMove(Move)) {
                .screech => p.inhale(f.attackProgress()),
                .echo => {
                    p.inhale(f.attackProgress());
                    p.cap_roll += 0.37 * calc.window(f.attackProgress(), 0, 0.39, 0.63, 1);
                    p.gape = 0.52 * calc.window(f.attackProgress(), 0.18, 0.56, 0.65, 0.95);
                },
                .puffs => p.loft(f.attackProgress(), 0),
                .sprout => p.strain(f.attackProgress()),
                .fan, .ring, .line => |move| p.cast(move, f.attackProgress(), 0),
            },
            .recover => switch (f.currentMove(Move)) {
                .screech => p.cry(f.recoverProgress() * f.attack().recover),
                .echo => {
                    const seconds = f.recoverProgress() * f.attack().recover;
                    if (seconds >= encore) {
                        p.cry(seconds - encore);
                    } else {
                        p.cry(seconds);
                        var draw = Pose{ .pos = p.pos, .face = p.face };
                        draw.inhale(1);
                        const blend = calc.ease(seconds, 0.58, encore);
                        inline for (.{ "squat", "pitch", "swell", "thrust", "gape", "roll", "cap_roll", "shiver", "glow" }) |name| {
                            @field(p, name) = lerp(@field(p, name), @field(draw, name), blend);
                        }
                    }
                },
                .puffs => p.loft(1, f.recoverProgress()),
                .sprout => p.relieve(f.recoverProgress()),
                .fan, .ring, .line => |move| p.cast(move, 1, f.recoverProgress()),
            },
            .stunned => {
                const sag = f.stunWeight();
                const drag = f.stunDrag();
                p.squat = 0.42 * sag;
                p.roll += 0.09 * f.stunSway() * sag;
                p.pitch = 0.12 * sag;
                p.glow = lerp(p.glow, 0.3, sag);
                p.gape = 0.3 * drag;
                p.cap_roll += 0.17 * (drag - sag);
            },
            .idle, .chase, .fleeing, .returning, .crouch, .dash, .fallen, .stagger => {},
        }
        const hit = f.recoil();
        p.squat += 0.17 * hit.kick;
        p.pitch -= 0.18 * hit.kick;
        p.roll += 0.09 * hit.follow - 0.18 * hit.side;
        p.cap_roll += 0.15 * (hit.follow - hit.rebound);
        p.gape = @max(p.gape, 0.24 * hit.follow);
        p.pitch -= 0.10 * f.hitFlinch();
        p.squat += 0.08 * f.hitFlinch();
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
        const sag = calc.window(seconds - Wail.flight, 0.15, 0.49, 0.56, 1);
        p.squat = 0.42 * (1 - spent) + 0.18 * sag;
        p.pitch = 0.17 * (1 - spent) - 0.36 * loud + 0.14 * sag;
        p.swell = 1 - 1.25 * spent + 0.25 * calc.ease(seconds, Wail.flight, Wail.flight + 0.6);
        p.thrust = 0.16 * loud - 0.13 * (1 - spent);
        p.gape = loud;
        const after = seconds - Wail.flight;
        p.roll = 0.26 * calc.window(after, 0, 0.32, 0.36, 0.64) - 0.13 * calc.window(after, 0.48, 0.69, 0.71, 1.03);
        p.gape += 0.26 * calc.window(after, 0.40, 0.53, 0.59, 0.84);
        p.cap_roll = -0.22 * calc.window(after, 0, 0.21, 0.25, 0.46) + 0.27 * calc.window(after, 0.32, 0.53, 0.57, 0.91);
        p.shiver = @max(1 - spent, loud);
        p.glow = lerp(lerp(1.7, p.glow, spent), 2.2, loud);
    }

    fn cast(p: *Pose, move: Move, t: f32, r: f32) void {
        const load = calc.ease(t, 0, 0.72) * (1 - calc.ease(t, 0.78, 1));
        const push = calc.ease(t, 0.78, 1) * (1 - calc.ease(r, 0.34, 0.91));
        p.swell = 0.95 * load + 0.54 * push;
        p.throb = load + push;
        p.glow += 0.48 * p.throb;
        switch (move) {
            .fan => {
                p.roll += -0.36 * load + 0.31 * push;
                p.cap_roll += 0.22 * load + 0.28 * push * @sin(10 * r);
                p.squat = 0.42 * push;
            },
            .ring => {
                p.squat = -0.17 * load + 0.65 * push;
                p.pitch = -0.22 * load + 0.17 * push;
                p.splay = 0.72 * push;
                p.gape = 0.42 * load;
            },
            .line => {
                p.pitch = -0.34 * load + 0.39 * push;
                p.thrust = -0.17 * load + 0.24 * push;
                p.squat = 0.31 * load + 0.14 * push;
            },
            else => unreachable,
        }
    }

    fn loft(p: *Pose, t: f32, r: f32) void {
        const brace = calc.ease(t, 0, 0.69) * (1 - calc.ease(t, 0.90, 1));
        const pop = calc.ease(t, 0.90, 1) * (1 - calc.ease(r, 0.04, 0.26));
        const settle = calc.window(r, 0.10, 0.31, 0.36, 0.83);
        p.clench = calc.ease(t, 0.12, 0.65) * (1 - calc.ease(t, 0.92, 1));
        p.shiver = 0.64 * calc.window(t, 0.43, 0.76, 0.91, 1);
        p.squat = 0.54 * brace - 0.18 * pop + 0.38 * settle;
        p.splay = 0.64 * (brace + pop);
        p.pitch = -0.14 * brace + 0.26 * pop - 0.17 * settle;
        p.swell = -2.85 * brace + 1.36 * pop - 0.94 * settle;
        p.throb = -0.64 * brace + 2.16 * pop;
        p.gape = 0.65 * pop;
        p.thrust = 0.1 * p.clench;
        p.cap_roll = 0.15 * settle * @sin(14 * r);
        p.glow += 0.55 * (brace + pop);
    }

    fn vent(p: Pose) V {
        return v(0.46 + 0.061 * p.pace * @sin(p.stride - 2), 1.69, 0);
    }

    fn flare(p: Pose) f32 {
        return 1 + 0.05 * p.throb + 0.09 * p.gape + 0.04 * p.breath(1.3) - 0.34 * p.clench;
    }

    pub fn pore(p: Pose) V {
        return p.root().nested(p.crown()).point(p.vent());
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
        p.splay = lerp(p.splay, 1, t);
        p.wilt = calc.ease(age, 0.1, corpse_hold);
        p.gape = lerp(p.gape, 0.55, t);
        p.glow *= 1 - t;
        inline for (.{ "swell", "throb", "thrust", "shiver", "pace", "cap_roll", "clench" }) |field| @field(p, field) *= 1 - t;
    }

    fn breath(p: Pose, phase: f32) f32 {
        return (1 - p.wilt) * @sin(2.1 * p.clock + phase);
    }

    fn root(p: Pose) Frame {
        return model.frameOf(p.pos, p.face);
    }

    fn trunk(p: Pose) Frame {
        const weight = p.pace * @sin(p.stride - 0.43);
        const bob = 0.046 * p.pace * (1 - @cos(2 * p.stride - 0.51)) + 0.023 * p.breath(0);
        const quake = 0.018 * p.shiver;
        const at = v(0.103 * weight + quake * @sin(71 * p.clock), bob - (pivot - flat_height) * p.squat, 0.036 * p.pace * @sin(2 * p.stride) + quake * @cos(83 * p.clock));
        return .turned(at.add(v(0, pivot, 0)), 0.115 * p.pace * @cos(p.stride), -p.pitch, p.roll + 0.126 * weight);
    }

    fn crown(p: Pose) Frame {
        var frame = p.trunk().nested(.turned(cap_seat, -0.09 * p.pace * @cos(p.stride - 0.73), 0.26 + 0.042 * p.breath(0.76) + 0.085 * p.pace * @sin(2 * p.stride - 1.3), p.cap_roll - 0.145 * p.pace * @sin(p.stride - 1.21)));
        const fat = 1 + 0.093 * p.swell + 0.015 * p.breath(0.4) + 0.08 * p.wilt;
        frame.x = frame.x.scale(fat);
        frame.z = frame.z.scale(fat);
        frame.y = frame.y.scale((1 + 0.056 * p.swell) * (1 - 0.58 * p.wilt));
        return frame.scaled(puff_scale);
    }

    fn skull(p: Pose) Frame {
        const nod = skull_tilt + 0.05 * p.breath(1.3) + 0.12 * p.pace * @sin(p.stride);
        const droop = 0.5 * p.splay - 0.59 * p.clench;
        return p.trunk().nested(.turned(v(0.018, 0.19 + 0.06 * p.gape, 0.76 + 0.8 * p.thrust), 0.13 * p.pace * @sin(p.stride - 0.98), 0.33 - 0.21 * p.gape - droop, nod)).scaled(0.79);
    }

    pub fn eyeCenter(p: Pose) V {
        return p.root().nested(p.skull()).point(eyes[0].at.add(v(0, 0, 0.07)));
    }

    pub fn power(p: Pose) f32 {
        return 0.48 * p.glow * p.glow;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 1.38, 0)).subtract(p.face.scale(0.21)), .radius = 2.55 };
    }
};

const pivot: f32 = 0.54;
const host_scale: f32 = 0.76;
const puff_scale: f32 = 1.32;
const flat_height: f32 = 0.2;
const skull_tilt: f32 = -0.138;

const Arm = struct { root: V, pad: V, phase: f32, girth: f32 };
const arms = [_]Arm{
    .{ .root = v(0.29, -0.04, 0.32), .pad = v(0.74, 0, 0.83), .phase = 0, .girth = 0.98 },
    .{ .root = v(-0.29, -0.05, 0.32), .pad = v(-0.72, 0, 0.80), .phase = 0.50, .girth = 1.06 },
    .{ .root = v(0.28, -0.03, -0.24), .pad = v(0.78, 0, -0.65), .phase = 0.25, .girth = 1.05 },
    .{ .root = v(-0.28, -0.04, -0.24), .pad = v(-0.83, 0, -0.67), .phase = 0.75, .girth = 0.96 },
};

fn footing(p: Pose, arm: Arm) V {
    const t = @mod(p.stride / tau + arm.phase, 1);
    const stance = 0.68;
    const swing = calc.ramp(t, stance, 1);
    const along = step_length * (if (t < stance) 2 * stance - 4 * t else 2 * stance * (2 * calc.ease(swing, 0.05, 0.95) - 1));
    const lift = 0.235 * calc.parabola(swing) * calc.parabola(swing) * p.pace;
    const spread = 0.89 + 0.17 * p.splay + 0.05 * p.squat;
    return v(arm.pad.x * (spread + 0.52 * lift), lift, arm.pad.z * spread + along * p.pace);
}

fn tentacle(p: Pose, arm: Arm) [13]model.Slice {
    const root = p.trunk().point(arm.root.scale(host_scale));
    const pad = footing(p, arm);
    const side = std.math.sign(arm.pad.x);
    const front = std.math.sign(arm.pad.z);
    const out = v(side * 0.8, 0, front * 0.6);
    const wide = v(side * 0.6, 0, -front * 0.8);
    const beat = p.stride + tau * arm.phase;
    const flex = p.breath(8 * arm.phase) + p.pace * @sin(beat - 0.6);
    const bulge = wide.scale(0.15 + 0.046 * flex);
    const heel = pad.add(v(0, 0.075 * host_scale, 0));
    const a = root.add(out.scale(0.37)).add(bulge).add(up.scale(0.035 + 0.08 * pad.y));
    const b = heel.subtract(out.scale(0.26)).add(bulge).add(up.scale(0.13 * (1 - p.squat)));
    var path: [13]model.Slice = undefined;
    for (path[0..7], 0..) |*slice, j| {
        const t = number(j) / 6;
        const mid = a.lerp(b, t);
        const at = root.lerp(a, t).lerp(mid, t).lerp(mid.lerp(b.lerp(heel, t), t), t);
        const r = host_scale * arm.girth * lerp(0.195, 0.108, t);
        slice.* = .{ .at = at, .w = r, .h = r, .shade = 0.62 + 0.46 * calc.arch(t) };
    }
    const curl = (1 - p.wilt) * (0.93 + 0.19 * flex + 0.18 * p.throb + 1.05 * pad.y);
    var tip = heel;
    for (path[7..], 0..) |*slice, j| {
        const t = number(j) / 5;
        const turn = t * (0.8 + curl) - 0.14 + 0.33 * side * front * t;
        const rise = -0.08 + curl * t * t * 2.29;
        const dir = out.scale(@cos(turn)).add(wide.scale(@sin(turn)));
        const reach = 0.115 * arm.girth;
        tip = tip.add(dir.scale(reach * @cos(rise))).add(up.scale(reach * @sin(rise)));
        const r = host_scale * arm.girth * lerp(0.099, 0.014, t);
        slice.* = .{ .at = tip, .w = r, .h = r, .shade = 0.86 + 0.33 * t };
    }
    return path;
}

const cap_seat = v(0, 0.18, -0.14);

const Shelf = struct { at: V, yaw: f32, wide: f32, long: f32, droop: f32 };
const shelves = [_]Shelf{
    .{ .at = v(0.37, 0.218, 0.32), .yaw = 1.03, .wide = 0.23, .long = 0.55, .droop = -0.01 },
    .{ .at = v(-0.39, 0.219, 0.36), .yaw = -1.11, .wide = 0.23, .long = 0.55, .droop = -0.03 },
};

const Band = struct {
    y: f32,
    radius: f32,
    shade: f32,
    studs: u16 = 0,
};

const bellows = [_]Band{
    .{ .y = -0.15, .radius = 0.28, .shade = 0.48 },
    .{ .y = -0.04, .radius = 0.56, .shade = 0.54 },
    .{ .y = 0.06, .radius = 0.69, .shade = 0.73 },
    .{ .y = 0.13, .radius = 0.70, .shade = 0.92 },
    .{ .y = 0.18, .radius = 0.62, .shade = 0.67 },
    .{ .y = 0.23, .radius = 0.76, .shade = 0.53 },
    .{ .y = 0.31, .radius = 0.82, .shade = 0.84 },
    .{ .y = 0.39, .radius = 0.80, .shade = 1.00 },
    .{ .y = 0.44, .radius = 0.73, .shade = 0.66 },
    .{ .y = 0.51, .radius = 0.87, .shade = 0.59, .studs = 0x0802 },
    .{ .y = 0.66, .radius = 0.90, .shade = 0.86, .studs = 0x1048 },
    .{ .y = 0.88, .radius = 0.84, .shade = 0.99, .studs = 0x4211 },
    .{ .y = 1.09, .radius = 0.72, .shade = 1.03, .studs = 0x0884 },
    .{ .y = 1.27, .radius = 0.55, .shade = 1.08, .studs = 0x2121 },
    .{ .y = 1.39, .radius = 0.35, .shade = 1.08, .studs = 0x8410 },
};

const flutes = 16;
const Ring = [flutes]V;

fn trumpet(fig: Figure, p: Pose, shoulder: Ring, gold: u24) void {
    const mouth = p.vent();
    const open = p.flare();
    var prev = shoulder;
    var throat: Ring = undefined;
    var rim: Ring = undefined;
    for (0..flutes) |i| {
        const a = tau * number(i) / flutes;
        const x = @sin(a);
        const z = @cos(a);
        const wing = @max(x, 0);
        const flute: f32 = if (i % 2 == 0) 1.11 else 0.89;
        const wave = 0.038 * @sin(5 * a + 0.3) + 0.022 * @sin(3 * a);
        throat[i] = mouth.add(v(-0.095 + 0.16 * x * flute * open, -0.18, 0.15 * z * flute * open));
        rim[i] = mouth.add(v((0.31 + 0.25 * wing) * x * open, 0.085 * wing * wing - 0.09 * z + wave, 0.325 * z * open));
    }
    const shades = [_]f32{ 0.93, 0.91, 0.95, 1.16, 0.81, 0.61 };
    for (shades, 0..) |shade, j| {
        var ring: Ring = undefined;
        for (&ring, 0..) |*at, i| {
            const lip = rim[i];
            const base = throat[i];
            at.* = switch (j) {
                0 => base,
                1 => base.lerp(lip, 0.42).add(v(0, -0.044, 0)),
                2 => lip.add(v(0, -0.044, 0)),
                3 => lip.lerp(mouth, 0.08),
                4 => mouth.lerp(lip, 0.51).add(v(0, -0.045, 0)),
                else => mouth.lerp(base, 0.54),
            };
        }
        for (0..flutes) |i| {
            const k = (i + 1) % flutes;
            const gill: f32 = if (j < 3 and i % 2 == 0) 0.77 else 1;
            fig.quad(prev[i], prev[k], ring[k], ring[i], tone(gold, shade * gill * fig.map.worn(2100 + i, 0.1)));
        }
        prev = ring;
    }
    fig.fan(mouth.add(v(-0.055, -0.155, 0)), &prev, tone(gold, 0.51));
}

fn puffball(fig: Figure, p: Pose) void {
    const skin = Part.morel_folds.pigment();
    const red = paper.tintChannels(skin, .{ 1, 0.74, 0.89 });
    const gold = wardrobe.blendHex(skin, 0xffb53e, 0.92);
    const life = 1 - 0.28 * p.wilt;
    const lean = p.vent().x - 0.21;
    var prev: Ring = undefined;
    for (bellows, 0..) |band, j| {
        const t = calc.ramp(band.y, 0, 1.39);
        const bend = calc.ease(t, 0.47, 1);
        const offset = lean * bend;
        const pulse = 0.024 * p.pace * @sin(2 * p.stride - 3 * t) + 0.018 * p.breath(-3 * t);
        var ring: Ring = undefined;
        for (&ring, 0..) |*point, i| {
            const a = (number(i) + 0.20 * @sin(1.6 * number(j)) * bend) * tau / flutes;
            const lobe = 0.045 * @sin(3 * a - t) + 0.028 * @sin(5 * a + 2 * t);
            const width = band.radius * (1 + lobe + pulse) * fig.map.worn(340 + 37 * j + i, 0.041);
            const fold = 0.075 * @cos(4 * a + t) + 0.037 * @sin(3 * a - 0.52) + 0.06 * @cos(a);
            const rise = fold * (1 - bend) + pulse * band.radius;
            point.* = v(offset + @sin(a) * width, band.y + rise, 0.86 * @cos(a) * width);
        }
        if (j == 0) {
            fig.fanReversed(v(0, -0.21, 0), &ring, tone(red, 0.46 * life));
        } else for (0..flutes) |i| {
            const k = (i + 1) % flutes;
            const amber = bend * (0.87 + 0.11 * @sin(3 * tau * number(i) / flutes + 3 * t));
            const body = wardrobe.blendHex(red, gold, amber);
            const color = tone(body, life * band.shade * fig.map.worn(1121 + j * 47 + i, 0.14));
            if (band.studs & (@as(u16, 1) << @intCast(i)) == 0) {
                fig.quad(prev[i], prev[k], ring[k], ring[i], color);
            } else {
                const cell = [_]V{ prev[i], prev[k], ring[k], ring[i] };
                const center = prev[i].lerp(ring[k], 0.5);
                const normal = prev[k].subtract(prev[i]).crossProduct(ring[i].subtract(prev[i])).normalize();
                const size = fig.map.worn(1770 + j * 29 + i, 0.65);
                var rim: [4]V = undefined;
                for (&rim, cell) |*at, corner| at.* = center.lerp(corner, 0.5 * size).add(normal.scale(0.029));
                fig.join(&cell, &rim, color);
                fig.fan(center.add(normal.scale(0.116 * size)), &rim, tone(0xffb64d, life));
            }
        }
        prev = ring;
    }
    trumpet(fig, p, prev, tone(gold, life));
}

pub fn shedSpores(f: *const Foe, clock: f32, effects: *fx.Effects) void {
    const random = effects.random();
    if (f.hp == 0 or random.float(f32) >= 4 * tick) return;
    const p = Pose.of(f, clock);
    const s = shelves[random.uintLessThan(usize, shelves.len)];
    const rim = p.root().nested(p.trunk().scaled(host_scale)).nested(.turned(s.at, s.yaw, s.droop, 0));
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
    const open = (1 - p.clench) * lerp(0.32 + 0.147 * p.breath(1) + 0.08 * p.pace * @sin(2 * p.stride - 1.5), 1, p.gape);
    const cheek_x = [_]f32{ -0.03, 0.148, 0.295, 0.324, 0.247, 0.208, 0.139, 0.012, -0.162, -0.222, -0.271, -0.335, -0.30, -0.164 };
    const cheek_y = [_]f32{ 0.45, 0.36, 0.26, 0.052, -0.09, -0.229, -0.373, -0.469, -0.37, -0.224, -0.096, 0.038, 0.237, 0.32 };
    const rim_x = [_]f32{ -0.08, 0.43, 0.79, 0.91, 0.96, 0.81, 0.5, 0.065, -0.53, -0.87, -0.96, -0.88, -0.69, -0.49 };
    const rim_y = [_]f32{ 0.014, 0.041, 0.139, 0.28, 0.50, 0.77, 0.92, 1, 0.91, 0.75, 0.56, 0.31, 0.18, 0.062 };
    const hollow = v(0.026, -0.235 - 0.214 * open, 0.085);
    for (0..sides) |i| {
        const fall = rim_y[i] * open;
        const corner = @abs(rim_x[i]);
        const strain = corner * p.clench;
        skull[i] = v(cheek_x[i] * (1 + 0.23 * strain), cheek_y[i] - 0.376 * fall + 0.15 * p.clench * rim_y[i], 0.151 - 0.17 * corner + 0.21 * fall + 0.063 * rim_y[i]);
        lip[i] = v((0.118 + 0.128 * open) * rim_x[i], 0.043 - 0.371 * rim_y[i] - 0.398 * fall, 0.265 - 0.11 * corner + 0.15 * fall + 0.023 * rim_y[i]);
        lip[i].x *= 1 + 1.05 * p.clench;
        lip[i].y += 0.21 * p.clench * rim_y[i] - 0.105 * strain;
        lip[i].z += 0.08 * strain;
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
    const size = eye.size * lerp(1.09, 1.17, calc.ramp(p.glow, 1, 2.2));
    const lit = if (p.glow > 0.02) fig.banded(wardrobe.eye_glow_band) else fig.plain();
    const shine = calc.ramp(p.glow, 0, 1);
    const color = wardrobe.blendHex(wardrobe.blendHex(socket_plum, p.eyes, lerp(0.12, 1, shine)), 0xf2fff8, 0.21 * calc.ramp(p.glow, 1, 2.2));
    const root = paper.section(sides, eye.at.subtract(out.scale(0.11)), axes.x, axes.y, 1.97 * size, 1.95 * size);
    const rim = paper.section(sides, eye.at.add(out.scale(0.020)), axes.x, axes.y, 1.45 * size, (1.37 - 0.79 * p.clench) * size);
    const ball = paper.section(sides, eye.at.add(out.scale(0.009)), axes.x, axes.y, 0.89 * size, (0.89 - 0.69 * p.clench) * size);
    fig.join(&root, &rim, tone(Part.morel_skull.pigment(), 0.95));
    fig.plain().join(&rim, &ball, socket_plum);
    const center = eye.at.add(out.scale(0.012 + (0.62 - 0.47 * p.clench) * size));
    for (0..sides) |i| lit.tri(center, ball[i], ball[(i + 1) % sides], tone(color, 0.76 + 0.22 * fig.map.worn(120 + i, 0.54)));
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const base = Figure{ .mesh = mesh.start(), .map = .{ .frame = p.root(), .seed = 3, .facet_contrast = 0.7 }, .flash = flash, .fitting = p.fitting };
    const flesh = base.painted(.morel_flesh);
    model.blob(model.framed(flesh, p.trunk()), .{ .center = v(0, 0, 0.13), .radii = v(0.36, 0.29, 0.52), .salt = 58, .rough = 0.11 }, Part.morel_flesh.pigment());
    for (arms, 0..) |arm, i| {
        const path = tentacle(p, arm);
        model.limb(flesh, &path, up, 6, Part.morel_flesh.pigment(), 73 + i * 131, 0.055);
    }
    puffball(model.framed(base.painted(.morel_folds), p.crown()), p);
    const stem = model.framed(base.painted(.morel_folds), p.trunk().scaled(host_scale));
    for (shelves, 0..) |s, i| shelf(stem, s, 0xd66739, 1900 + 40 * i);
    shelf(stem, .{ .at = v(0.45, 0.103, 0.29), .yaw = 1.32, .wide = 0.16, .long = 0.42, .droop = -0.06 }, 0xc35630, 2010);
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

test "creeping puffball squeezes shut then springs open at launch" {
    var foe = Foe.spawn(.split_morel, calc.zero);
    const rest = Pose.of(&foe, 0);
    foe.windUpMove(Move, .puffs);
    foe.setWindupProgress(0.82);
    const tight = Pose.of(&foe, 0);
    try expect(tight.clench == 1 and tight.crown().x.length() < 0.8 * rest.crown().x.length());
    foe.setWindupProgress(1);
    const release_pose = Pose.of(&foe, 0);
    try expect(release_pose.clench == 0 and release_pose.gape > 0.5);
    try expect(tight.flare() < rest.flare() and release_pose.flare() > 1.8 * tight.flare());
    const crown = release_pose.root().nested(release_pose.crown());
    try expect(release_pose.pore().subtract(crown.origin).dotProduct(crown.x.normalize()) > 0.5);
    try expect(release_pose.pore().y - tight.pore().y > 0.65);
    foe.finishWindup();
    try expect(Pose.of(&foe, 0).pore().subtract(release_pose.pore()).length() < 0.001);
}

test "creeping puffball keeps its supporting tentacles planted through a four-beat walk" {
    const f = Foe.spawn(.split_morel, calc.zero);
    var p = Pose.of(&f, 0);
    p.pace = 1;
    var last: [arms.len]V = undefined;
    var raised = [_]bool{false} ** arms.len;
    for (0..101) |i| {
        p.stride = tau * number(i) / 100;
        const travel = speed * p.stride / cadence;
        var down: usize = 0;
        for (arms, 0..) |arm, k| {
            const foot = footing(p, arm).add(v(0, 0, travel));
            if (foot.y == 0) {
                down += 1;
                if (i > 0 and last[k].y == 0) try expect(calc.distXZ(foot, last[k]) < 0.0001);
            }
            if (foot.y > 0.22) {
                const path = tentacle(p, arm);
                try expect(path[path.len - 1].at.y > foot.y + 0.2);
                raised[k] = true;
            }
            last[k] = foot;
        }
        try expect(down == 2 or down == 3);
    }
    for (raised) |lifted| try expect(lifted);
}

test "creeping puffball stays grounded and inside its bounds, and its eyes go dark on death" {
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
        errdefer std.debug.print("puffball pose {d}, {d} triangles\n", .{ i, mesh.vertices.items.len / 3 });
        try expect(!mesh.out_of_memory and mesh.vertices.items.len / 3 <= 1950);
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
        if (i == 0) {
            rest = height;
            try expect(p.eyeCenter().y - f.pos.y < height * 0.33);
        }
        if (f.slain != null and f.slain.? >= settle_time) {
            try expect(lit == 0 and p.power() == 0 and height < rest);
        } else try expect(lit > 0 and p.power() > 0);
    }
}

test "creeping puffball backs away from the hero and stays within its leash" {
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

test "the living puffball sheds fine motes from both shelf fungi" {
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
        try expect(@abs(side) > 0.7 * host_scale and particle.pos.y > f.pos.y);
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
