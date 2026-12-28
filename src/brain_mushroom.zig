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

pub const marks = paper.Marks{ .bar = 2.4, .lock = 0.95 };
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
        .strain = .brain_mushroom,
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
    f.stride += cadence * calc.distXZ(before, f.pos) / speed;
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
    eyes: u24 = Part.brain_eyes.pigment(),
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
        p.eyes = cuts.dyed(p.fitting, .brain_eyes, looks);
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
        p.glow = lerp(p.glow, 2.2, loud);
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
        const bob = 0.035 * p.pace * @abs(@sin(p.stride)) + 0.012 * p.breath(0);
        const quake = 0.018 * p.shiver;
        const at = v(quake * @sin(71 * p.clock), bob - (pivot - flat_height) * p.squat, quake * @cos(83 * p.clock));
        return .turned(at.add(v(0, pivot, 0)), 0, -p.pitch, p.roll + 0.055 * p.pace * @sin(p.stride));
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
        return p.trunk().nested(.turned(v(0, -0.09 + 0.10 * p.gape + 0.10 * p.splay, 1.10 + p.thrust), 0.13 * p.pace * @sin(0.5 * p.stride), 0.42 + 0.05 * p.gape - droop, nod));
    }

    pub fn eyeCenter(p: Pose) V {
        return p.root().nested(p.skull()).point(eyes[0].at.scale(1.35));
    }

    pub fn power(p: Pose) f32 {
        return 1.15 * p.glow * p.glow;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 0.88, 0)).add(p.face.scale(0.12)), .radius = 1.86 };
    }
};

const pivot: f32 = 0.47;

const flat_height: f32 = 0.2;
const skull_tilt: f32 = -0.15;

const Leg = struct { hip: V, foot: V, phase: f32, girth: f32, knee: f32 };
const legs = [_]Leg{
    .{ .hip = v(0.40, -0.03, 0.46), .foot = v(0.72, 0, 0.80), .phase = 0, .girth = 0.94, .knee = 0.4 },
    .{ .hip = v(-0.42, -0.05, 0.40), .foot = v(-0.80, 0, 0.62), .phase = 0.5, .girth = 1.22, .knee = -0.3 },
    .{ .hip = v(0.42, -0.03, -0.42), .foot = v(0.86, 0, -0.56), .phase = 0.5, .girth = 1.08, .knee = -0.5 },
    .{ .hip = v(-0.40, -0.05, -0.44), .foot = v(-0.70, 0, -0.78), .phase = 0, .girth = 0.80, .knee = 0.6 },
};

fn footing(p: Pose, leg: Leg) V {
    const t = @mod(p.stride / tau + leg.phase, 1);
    const planted = t < 0.5;
    const swing = 2 * t - 1;
    const along = if (planted) lerp(step_length, -step_length, 2 * t) else lerp(-step_length, step_length, swing);
    const lift = if (planted) 0 else 0.20 * calc.arch(swing);
    const spread = 1 + 0.16 * p.splay + 0.06 * p.squat;
    return v(leg.foot.x * spread, lift * p.pace, leg.foot.z * spread + along * p.pace);
}

fn stalk(base: Figure, p: Pose, index: usize) void {
    const sides = 6;
    const leg = legs[index];
    const flesh = Part.brain_flesh.pigment();
    const hip = p.trunk().point(leg.hip);
    const foot = footing(p, leg);
    const out = v(leg.foot.x, 0, 0.5 * leg.foot.z).normalize();
    const ankle = foot.add(v(0, 0.16, 0));
    const bent = paper.twoBone(hip, ankle, 0.33, 0.33, up.scale(0.9).add(out).add(calc.rightXZ(out).scale(leg.knee)));
    const knee = bent.middle;
    const wide = calc.rightXZ(out);
    const rows = [_]struct { at: V, axis: V, size: f32, shade: f32 }{
        .{ .at = hip, .axis = knee.subtract(hip), .size = 0.215, .shade = 0.7 },
        .{ .at = hip.lerp(knee, 0.62), .axis = knee.subtract(hip), .size = 0.175, .shade = 0.92 },
        .{ .at = knee, .axis = ankle.subtract(hip), .size = 0.175, .shade = 1.08 },
        .{ .at = knee.lerp(ankle, 0.55), .axis = ankle.subtract(knee), .size = 0.140, .shade = 0.98 },
        .{ .at = foot.add(v(0, 0.10, 0)).add(out.scale(0.02)), .axis = up.scale(-1), .size = 0.155, .shade = 0.86 },
        .{ .at = foot.add(out.scale(0.05)), .axis = up.scale(-1), .size = 0.205, .shade = 0.68 },
    };
    var above: [sides]V = undefined;
    for (rows, 0..) |row, j| {
        const axes = paper.basis(row.axis.normalize(), wide, null);
        const ring = paper.section(sides, row.at, axes.x, axes.y, leg.girth * row.size, leg.girth * row.size * base.map.worn(380 + 11 * index + j, 0.3));
        if (j > 0) for (0..sides) |i| {
            const k = (i + 1) % sides;
            base.quad(above[i], above[k], ring[k], ring[i], tone(flesh, row.shade * base.map.worn(400 + 31 * index + 7 * j + i, 0.22)));
        };
        above = ring;
    }
}

const Bead = struct { at: V, size: f32 };
const Roll = struct { age: f32, beads: []const Bead };
const rolls = [_]Roll{
    .{ .age = 0.05, .beads = &.{ .{ .at = v(0.10, 0.60, 0.30), .size = 0.18 }, .{ .at = v(-0.14, 0.84, 0.12), .size = 0.25 }, .{ .at = v(0.02, 1.06, -0.16), .size = 0.30 }, .{ .at = v(0.34, 1.12, -0.34), .size = 0.32 }, .{ .at = v(0.60, 0.92, -0.22), .size = 0.27 }, .{ .at = v(0.54, 0.70, 0.06), .size = 0.22 }, .{ .at = v(0.32, 0.74, 0.12), .size = 0.13 } } },
    .{ .age = 0.30, .beads = &.{ .{ .at = v(-0.80, 0.20, 0.42), .size = 0.13 }, .{ .at = v(-0.58, 0.42, 0.60), .size = 0.24 }, .{ .at = v(-0.22, 0.50, 0.72), .size = 0.28 }, .{ .at = v(0.12, 0.36, 0.80), .size = 0.22 }, .{ .at = v(0.30, 0.18, 0.84), .size = 0.12 } } },
    .{ .age = 0.00, .beads = &.{ .{ .at = v(0.46, 0.64, 0.46), .size = 0.15 }, .{ .at = v(0.76, 0.44, 0.34), .size = 0.26 }, .{ .at = v(0.98, 0.14, 0.10), .size = 0.32 }, .{ .at = v(0.94, -0.08, -0.22), .size = 0.27 }, .{ .at = v(0.82, -0.04, -0.52), .size = 0.14 } } },
    .{ .age = 0.45, .beads = &.{ .{ .at = v(-0.28, 0.74, 0.38), .size = 0.14 }, .{ .at = v(-0.62, 0.62, 0.20), .size = 0.25 }, .{ .at = v(-0.86, 0.42, -0.06), .size = 0.29 }, .{ .at = v(-0.78, 0.18, -0.36), .size = 0.23 }, .{ .at = v(-0.88, 0.06, -0.62), .size = 0.12 } } },
    .{ .age = 0.15, .beads = &.{ .{ .at = v(0.18, 0.84, -0.66), .size = 0.15 }, .{ .at = v(-0.16, 0.72, -0.72), .size = 0.27 }, .{ .at = v(-0.46, 0.46, -0.80), .size = 0.31 }, .{ .at = v(-0.52, 0.18, -0.98), .size = 0.17 } } },
    .{ .age = 0.60, .beads = &.{ .{ .at = v(0.68, 0.62, -0.50), .size = 0.17 }, .{ .at = v(0.56, 0.42, -0.80), .size = 0.27 }, .{ .at = v(0.22, 0.24, -0.98), .size = 0.26 }, .{ .at = v(-0.10, 0.12, -1.06), .size = 0.14 } } },
    .{ .age = 0.85, .beads = &.{ .{ .at = v(-0.42, 0.70, -0.30), .size = 0.24 }, .{ .at = v(-0.54, 0.98, -0.26), .size = 0.21 }, .{ .at = v(-0.46, 1.24, -0.10), .size = 0.17 }, .{ .at = v(-0.24, 1.28, 0.06), .size = 0.10 } } },
    .{ .age = 0.40, .beads = &.{ .{ .at = v(0.34, 0.54, 0.54), .size = 0.16 }, .{ .at = v(0.62, 0.26, 0.64), .size = 0.23 }, .{ .at = v(0.68, 0.04, 0.42), .size = 0.15 } } },
    .{ .age = 0.70, .beads = &.{ .{ .at = v(-0.64, 0.12, 0.64), .size = 0.11 }, .{ .at = v(-0.90, 0.10, 0.36), .size = 0.19 }, .{ .at = v(-1.00, 0.04, 0.04), .size = 0.17 }, .{ .at = v(-0.92, 0.00, -0.26), .size = 0.10 } } },
    .{ .age = 0.20, .beads = &.{ .{ .at = v(-0.10, 0.80, -0.28), .size = 0.17 }, .{ .at = v(-0.20, 0.92, -0.46), .size = 0.24 }, .{ .at = v(0.08, 0.96, -0.62), .size = 0.21 }, .{ .at = v(0.32, 0.84, -0.64), .size = 0.13 } } },
};
const core = v(0, 0.36, -0.08);
const core_radii = v(0.74, 0.42, 0.80);

const Shelf = struct { at: V, yaw: f32, wide: f32, long: f32, droop: f32 };
const shelves = [_]Shelf{
    .{ .at = v(0.70, 0.40, -0.62), .yaw = 2.35, .wide = 0.44, .long = 0.56, .droop = -0.10 },
    .{ .at = v(-0.84, 0.30, 0.24), .yaw = -1.45, .wide = 0.36, .long = 0.46, .droop = -0.45 },
};

const weathered: u24 = 0x8f6a50;
const liver: u24 = 0x3f1530;

fn cortex(fig: Figure, p: Pose) void {
    const skin = tone(Part.brain_folds.pigment(), 1 - 0.28 * p.wilt);
    model.blob(fig, .{ .center = core, .radii = core_radii, .salt = 900, .rough = 0.1 }, liver);
    for (rolls, 0..) |lobe, i| {
        const beat = 0.035 * p.breath(1.7 * number(i)) + 0.13 * p.throb * @sin(15 * p.clock + 2.1 * number(i));
        const plump = (1 + beat) * (1 + 0.13 * p.swell) * (1 - 0.06 * p.wilt);
        curl(fig, lobe.beads, plump, 960 + 80 * i, wardrobe.blendHex(skin, weathered, 0.7 * lobe.age));
    }
    for (shelves, 0..) |s, i| shelf(fig, s, wardrobe.blendHex(skin, weathered, 0.3 + 0.3 * number(i)), 1900 + 40 * i);
}

fn beadAt(beads: []const Bead, t: f32) Bead {
    const i: usize = @min(@as(usize, @intFromFloat(t)), beads.len - 2);
    const u = t - number(i);
    const a = beads[i -| 1];
    const b = beads[i];
    const c = beads[i + 1];
    const d = beads[@min(i + 2, beads.len - 1)];
    return .{ .at = rl.math.vector3CubicHermite(b.at, c.at.subtract(a.at).scale(0.5), c.at, d.at.subtract(b.at).scale(0.5), u), .size = lerp(b.size, c.size, calc.ease(u, 0, 1)) };
}

fn curl(fig: Figure, beads: []const Bead, plump: f32, salt: usize, skin: u24) void {
    const sides = 6;
    const steps = 2 * (beads.len - 1);
    var below: [sides]V = undefined;
    for (0..steps + 1) |j| {
        const t = 0.5 * number(j);
        const bead = beadAt(beads, t);
        const along = beadAt(beads, @min(t + 0.2, number(beads.len - 1))).at.subtract(beadAt(beads, @max(t - 0.2, 0)).at).normalize();
        const outward = bead.at.subtract(core).normalize();
        const axes = paper.basis(along, outward, null);
        const size = bead.size * plump * fig.map.worn(salt + j, 0.24);
        var ring = paper.section(sides, bead.at, axes.x, axes.y, size, size);
        for (&ring, 0..) |*at, i| at.* = bead.at.lerp(at.*, fig.map.worn(salt + 13 + 6 * j + i, 0.2));
        if (j == 0) {
            const tip = bead.at.subtract(along.scale(0.7 * size));
            for (0..sides) |i| fig.tri(tip, ring[(i + 1) % sides], ring[i], tone(skin, 0.8));
        } else for (0..sides) |i| {
            const k = (i + 1) % sides;
            const middle = below[i].add(ring[k]).scale(0.5);
            const facing = calc.ramp(middle.subtract(bead.at).normalize().dotProduct(outward), -0.35, 0.75);
            if (facing == 0) continue;
            const shade = tone(skin, lerp(0.55, 1.12, facing) * fig.map.worn(salt + 40 + 6 * j + i, 0.18));
            fig.quad(below[i], below[k], ring[k], ring[i], wardrobe.blendHex(liver, shade, lerp(0.35, 1, facing)));
        }
        if (j == steps) {
            const tip = bead.at.add(along.scale(0.7 * size));
            for (0..sides) |i| fig.tri(tip, ring[i], ring[(i + 1) % sides], tone(skin, 0.9));
        }
        below = ring;
    }
}

pub fn shedSpores(f: *const Foe, clock: f32, effects: *fx.Effects) void {
    const random = effects.random();
    if (f.hp == 0 or random.float(f32) >= 4 * tick) return;
    const p = Pose.of(f, clock);
    const s = shelves[random.uintLessThan(usize, shelves.len)];
    const rim = p.root().nested(p.crown()).nested(.turned(s.at, s.yaw, s.droop, 0));
    const at = rim.point(v(calc.between(random, -0.6, 0.6) * s.wide, 0, 0.9 * s.long));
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
        const wave = 0.07 * @sin(4.1 * x + number(salt % 7));
        high.* = v(x * s.wide, wave + 0.04, reach);
        under.* = v(0.92 * x * s.wide, wave - 0.06, 0.93 * reach);
    }
    const root_high = v(0, 0.12, -0.10);
    const root_low = v(0, -0.14, -0.10);
    for (top[0 .. count - 1], top[1..], low[0 .. count - 1], low[1..], 0..) |a, b, c, d, i| {
        part.tri(root_high, a, b, tone(skin, part.map.worn(salt + 10 + i, 0.2)));
        part.quad(c, d, b, a, tone(skin, 1.2));
        part.tri(root_low, d, c, tone(skin, 0.55));
    }
}

const cap_seat = v(0, 0.24, -0.03);
const cap_tilt: f32 = 0.15;

fn funnel(fig: Figure, p: Pose) void {
    const sides = 16;
    const Ring = struct { y: f32, wide: f32, pleat: f32, shade: f32 };
    const rings = [_]Ring{
        .{ .y = -0.24, .wide = 0.26, .pleat = 0, .shade = 0.60 },
        .{ .y = -0.10, .wide = 0.50, .pleat = 0.02, .shade = 0.80 },
        .{ .y = 0.04, .wide = 0.46, .pleat = 0.05, .shade = 0.94 },
        .{ .y = 0.17, .wide = 0.45, .pleat = 0.09, .shade = 1.02 },
        .{ .y = 0.33, .wide = 0.64, .pleat = 0.11, .shade = 1.06 },
        .{ .y = 0.45, .wide = 0.86, .pleat = 0.07, .shade = 0.92 },
    };
    const flesh = Part.brain_flesh.pigment();
    const heave = 0.04 * p.breath(2) + 0.08 * p.swell;
    var below: [sides]V = undefined;
    for (rings, 0..) |ring, j| {
        const flare = calc.ramp(ring.y, rings[3].y, rings[rings.len - 1].y);
        const wide = ring.wide * (1 + heave * (1 - flare));
        var row: [sides]V = undefined;
        for (&row, 0..) |*at, i| {
            const a = tau * number(i) / sides;
            const fold_in: f32 = if (i % 2 == 0) ring.pleat else -ring.pleat;
            const radius = wide * (1 + fold_in + 0.05 * @sin(2 * a + 0.8)) * fig.map.worn(500 + sides * j + i, 0.10);
            const lifted = ring.y + flare * (cap_tilt * wide * @sin(a) + 0.07 * @sin(3 * a + 0.5));
            at.* = v(radius * @cos(a), lifted, 1.10 * radius * @sin(a) - 0.04);
        }
        if (j == 0) {
            const base = v(0, ring.y - 0.03, -0.04);
            for (0..sides) |i| fig.tri(base, row[i], row[(i + 1) % sides], tone(flesh, 0.55));
        } else for (0..sides) |i| {
            const k = (i + 1) % sides;
            const crease: f32 = if (i % 2 == 0) 1 else 0.80;
            fig.quad(row[i], row[k], below[k], below[i], tone(flesh, ring.shade * crease * fig.map.worn(600 + sides * j + i, 0.12)));
        }
        below = row;
    }
}

const Eye = struct { at: V, size: f32 };
const eyes = [_]Eye{
    .{ .at = v(0.012, 0.13, 0.225), .size = 0.102 },
    .{ .at = v(0.152, 0.012, 0.212), .size = 0.056 },
    .{ .at = v(-0.146, -0.012, 0.212), .size = 0.074 },
};
const socket_plum: u24 = 0x4c2140;

fn head(base: Figure, p: Pose) void {
    const bone = Part.brain_skull.pigment();
    const flesh = base.painted(.brain_flesh);
    const fig = model.framed(base.painted(.brain_skull), p.skull());
    const neck = p.trunk().point(v(0, -0.14, 0.50));
    const nape = p.skull().point(v(0, 0, -0.16));
    model.loft(flesh, &.{
        .{ .at = neck, .w = 0.20, .h = 0.17, .shade = 0.62 },
        .{ .at = neck.lerp(nape, 0.55), .w = 0.15, .h = 0.13, .shade = 0.74 },
        .{ .at = nape, .w = 0.16, .h = 0.14, .shade = 0.84 },
    }, up, 6, Part.brain_flesh.pigment(), 610, 0.1);
    const sides = 10;
    const rows = [_]struct { z: f32, y: f32, w: f32, h: f32, shade: f32 }{
        .{ .z = -0.20, .y = 0.03, .w = 0.17, .h = 0.14, .shade = 0.7 },
        .{ .z = -0.07, .y = 0.05, .w = 0.285, .h = 0.235, .shade = 0.92 },
        .{ .z = 0.09, .y = 0.045, .w = 0.30, .h = 0.235, .shade = 1.0 },
        .{ .z = 0.205, .y = 0.03, .w = 0.225, .h = 0.185, .shade = 1.08 },
    };
    var back: [sides]V = undefined;
    for (rows, 0..) |row, j| {
        var ring = paper.section(sides, v(0, row.y, row.z), v(1, 0, 0), up, row.w, row.h);
        for (&ring, 0..) |*at, i| at.* = v(0, row.y, row.z).lerp(at.*, fig.map.worn(700 + 13 * j + i, 0.16));
        if (j > 0) for (0..sides) |i| {
            const k = (i + 1) % sides;
            fig.quad(back[i], back[k], ring[k], ring[i], tone(bone, row.shade * fig.map.worn(740 + 13 * j + i, 0.14)));
        };
        back = ring;
    }
    fig.fan(v(0, 0.035, 0.235), &back, tone(bone, 1.1));
    for (eyes) |eye| socket(fig, p, eye);
    for (crack[0 .. crack.len - 1], crack[1..], 0..) |a, b, i| {
        const side = v(0.016 - 0.004 * number(i), 0, 0.006);
        const lift = v(0.005, 0.014, 0);
        fig.plain().quad(a.add(lift).subtract(side), a.add(lift).add(side), b.add(lift).add(side), b.add(lift).subtract(side), tone(socket_plum, 1.1));
    }
    maw(fig, p, bone);
}

fn socket(fig: Figure, p: Pose, eye: Eye) void {
    const sides = 7;
    const out = v(eye.at.x * 1.5, eye.at.y * 1.1, eye.at.z).normalize();
    const axes = paper.basis(out, up, 0.98);
    const size = eye.size * lerp(1, 1.1, calc.ramp(p.glow, 1, 2.2));
    const lit = if (p.glow > 0.02) fig.banded(wardrobe.eye_glow_band) else fig.plain();
    const shine = calc.ramp(p.glow, 0, 1);
    const color = wardrobe.blendHex(wardrobe.blendHex(socket_plum, p.eyes, lerp(0.12, 1, shine)), 0xf2fff8, 0.55 * calc.ramp(p.glow, 1, 2.2));
    const rim = paper.section(sides, eye.at.subtract(out.scale(0.05)), axes.x, axes.y, 1.42 * size, 1.42 * size);
    const lip = paper.section(sides, eye.at.add(out.scale(0.022)), axes.x, axes.y, 1.26 * size, 1.26 * size);
    const ball = paper.section(sides, eye.at.add(out.scale(0.030)), axes.x, axes.y, 0.90 * size, 0.90 * size);
    fig.plain().join(&rim, &lip, socket_plum);
    fig.plain().join(&lip, &ball, tone(socket_plum, 0.82));
    lit.fan(eye.at.add(out.scale(0.030 + 0.55 * size)), &ball, color);
}

const fangs = [_]struct { x: f32, long: f32 }{
    .{ .x = -0.220, .long = 0.10 }, .{ .x = -0.135, .long = 0.19 }, .{ .x = -0.045, .long = 0.13 },
    .{ .x = 0.040, .long = 0.045 }, .{ .x = 0.130, .long = 0.15 },  .{ .x = 0.210, .long = 0.075 },
};
const crack = [_]V{ v(0.075, 0.262, 0.115), v(0.125, 0.238, 0.075), v(0.105, 0.262, 0.02), v(0.165, 0.232, -0.03) };

fn gum(x: f32) V {
    return v(x, -0.10 - 0.02 * @cos(9 * x), 0.215 - 1.9 * x * x);
}

fn maw(fig: Figure, p: Pose, bone: u24) void {
    const half: f32 = 0.047;
    for (fangs, 0..) |fang, i| {
        const a = gum(fang.x - half);
        const b = gum(fang.x + half);
        const out = v(fang.x * 2.2, 0, 1).normalize();
        const ridge = a.lerp(b, 0.5).add(out.scale(0.035)).add(v(0, -0.02, 0));
        const top = a.lerp(b, 0.5).add(out.scale(0.018)).add(v(0, 0.075, 0));
        const tip = ridge.add(v(0, -fang.long, 0)).subtract(out.scale(0.05));
        const shade = fig.map.worn(820 + i, 0.18);
        fig.tri(a, ridge, top, tone(bone, 0.96 * shade));
        fig.tri(ridge, b, top, tone(bone, 0.88 * shade));
        fig.tri(a, tip, ridge, tone(bone, 0.92 * shade));
        fig.tri(ridge, tip, b, tone(bone, 0.78 * shade));
        fig.tri(b, tip, a, tone(bone, 0.6 * shade));
    }
    const jaw = model.framed(fig, .turned(v(0.012, -0.09, -0.04), 0, -0.72 * p.gape, 0.09));
    const throat = jaw.plain();
    const count = 6;
    var lip: [count]V = undefined;
    var chin: [count]V = undefined;
    for (&lip, &chin, 0..) |*high, *low, i| {
        const a = std.math.pi * number(i) / (count - 1);
        high.* = v(-0.175 * @cos(a), -0.045, 0.02 + 0.20 * @sin(a));
        low.* = v(-0.12 * @cos(a), -0.115, 0.13 * @sin(a));
    }
    const wet = tone(socket_plum, lerp(0.95, 1.3, p.gape));
    for (lip[0 .. count - 1], lip[1..], chin[0 .. count - 1], chin[1..], 0..) |a, b, c, d, i| {
        jaw.quad(c, d, b, a, tone(bone, 0.82 * fig.map.worn(860 + i, 0.16)));
        jaw.tri(a, b, a.lerp(b, 0.5).add(v(0, 0.075, 0)), tone(bone, 0.9));
        throat.tri(v(0, -0.055, 0), a, b, wet);
    }
    const roof = [_]V{ gum(-0.2), gum(-0.1), gum(0), gum(0.1), gum(0.2) };
    for (roof[0 .. roof.len - 1], roof[1..]) |a, b| fig.plain().tri(v(0, -0.06, -0.06), b, a, wet);
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const base = Figure{ .mesh = mesh.start(), .map = .{ .frame = p.root(), .seed = 3, .facet_contrast = 0.7 }, .flash = flash, .fitting = p.fitting };
    for (0..legs.len) |i| stalk(base.painted(.brain_flesh), p, i);
    cortex(model.framed(base.painted(.brain_folds), p.crown()), p);
    funnel(model.framed(base.painted(.brain_flesh), p.trunk()), p);
    head(base, p);
    for (mesh.vertices.items) |*vertex| vertex.p.y = @max(vertex.p.y, p.pos.y);
}

const sim = @import("game.zig");
const fixture = @import("game_fixture.zig");
const expect = std.testing.expect;

fn screeching(distance: f32, area: *arena.Arena) sim.Game {
    var g = fixture.loneFoe(.brain_mushroom, distance, area);
    g.traveler.tips.skipPausing();
    g.foes[0].face = v(0, 0, 1);
    g.foes[0].windUpMove(Move, .screech);
    g.foes[0].setWindupProgress(1);
    return g;
}

test "brain mushroom stays grounded and inside its bounds, and its eyes go dark on death" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = Foe.spawn(.brain_mushroom, v(1, -0.15, 3));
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

test "brain mushroom backs away from the hero and stays within its leash" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.brain_mushroom, 3, area);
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

test "the living brain sheds fine motes from both shelf fungi" {
    var f = Foe.spawn(.brain_mushroom, v(3, 0, -1));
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
    var g = fixture.loneFoe(.brain_mushroom, 4, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.windUpMove(Move, .sprout);
    f.setWindupProgress(1);
    g.update(.{}, area);
    const shrooms = g.fungi.shrooms.constSlice();
    try expect(shrooms.len > 0 and shrooms.len <= crop);
    for (shrooms) |s| {
        try expect(s.strain == .brain_mushroom);
        try expect(s.size <= hazards.Strain.brain_mushroom.sizes()[1]);
        try expect(calc.distXZ(s.pos, f.pos) >= girth);
    }
    try expect(hazards.Strain.brain_mushroom.sizes()[1] < hazards.Strain.neruj.sizes()[1]);
    try expect(hazards.Strain.brain_mushroom.blow().damage < hazards.Strain.neruj.blow().damage);
}
