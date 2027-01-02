const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const model = @import("creature_figure.zig");
const Figure = model.Figure;
const wardrobe = @import("wardrobe.zig");
const skin = wardrobe.Part.imp_skin.pigment();
const horn = wardrobe.Part.imp_horns.pigment();
const web = wardrobe.Part.imp_wings.pigment();
const tint = paper.tintHex;
const front = v(0, 0, 1);
const up = v(0, 1, 0);
const sides = [_]f32{ -1, 1 };
pub const scale: f32 = 1.2;
const Foe = @import("foe.zig").Foe;
const ai = @import("foe_ai.zig");
const Effects = @import("fx.zig").Effects;
const arena = @import("arena.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const tick = sim_time.tick;
const countDown = sim_time.countDown;
pub const speed: f32 = 2.2;
pub const turn_rate: f32 = 8.5;
const step_length: f32 = 0.71;
pub const cadence = speed * std.math.pi / step_length;
pub const close: f32 = 1.5;
pub const medium: f32 = 4.8;
pub const reach: f32 = 5.4;
pub const far: f32 = 9.6;
pub const ball_range: f32 = 11;
pub const aggro = far + 0.6;
pub const inhale: f32 = 0.76;
pub const exhale: f32 = 1.85;
pub const disperse: f32 = 0.43;
pub const scorch_interval: f32 = 0.4;
pub const cast_time: f32 = 1.15;
const release_start = cast_time - 0.33;
const breath_rate = 2.7;
pub const combo: f32 = 1.05;
pub const leap: f32 = 0.81;
pub const Move = enum(u8) { claw, breath, throw, retreat };
pub const strikes = [_]f32{ 0.32, 0.61, 0.92 };
pub const slash_half: f32 = 0.084;
const settle_time: f32 = 0.43;
pub const corpse_hold: f32 = 0.9;
pub const swipe_tint: u24 = 0xffbd76;
pub const marks = paper.Marks{ .bar = 1.98, .lock = 0.93 };
pub const Cut = struct { open: f32, close: f32 };
pub const cuts = cuts: {
    var out: [strikes.len]Cut = undefined;
    for (strikes, &out) |beat, *c| c.* = .{ .open = beat - slash_half, .close = beat + slash_half };
    break :cuts out;
};

pub fn available(f: *const Foe, move: Move, hero: V, distance: f32, area: *arena.Arena) bool {
    const pressured = !f.ready(Move, .claw) and f.ready(Move, .retreat) and distance <= f.blowFor(Move, .retreat).trigger;
    const back = f.face.negate();
    const escape = pressured and calc.distXZ(f.pos, area.moveAlong(f.pos, back, 1.4)) > 1.2 and
        !ai.Exposure.of(f, hero, area).lostAt(area.moveAlong(f.pos, back, glide(1)));
    return switch (move) {
        .retreat => escape,
        .claw, .throw => true,
        .breath => !escape,
    };
}

fn flight(t: f32) f32 {
    return calc.ramp(t, 0.15, leap);
}

fn glide(u: f32) f32 {
    return 1.85 * u + 0.61 * calc.ease(u, 0.12, 0.44) + 0.49 * calc.ease(u, 0.49, 0.82);
}

fn advanceMotion(f: *Foe, move: Move, elapsed: f32, hero: V, area: *arena.Arena) void {
    countDown(&f.timer);
    const lock: f32 = switch (move) {
        .throw => release_start,
        .breath => inhale - 0.17,
        .claw => 0.21,
        .retreat => 0,
    };
    if (elapsed < lock) f.turnTo(hero, turn_rate);
    if (move == .retreat) {
        const u = flight(leap - f.timer);
        f.hop_height = calc.parabola(u) * (0.82 + 0.1 * @sin(u * 4 * std.math.pi));
        f.pos = area.moveAlong(f.pos, f.face.negate(), glide(u) - glide(flight(elapsed)));
    } else if (move == .claw) {
        for (strikes) |beat| {
            const drive = calc.ease(elapsed + tick, beat - 0.15, beat) - calc.ease(elapsed, beat - 0.15, beat);
            if (drive > 0) f.pos = area.moveAlong(f.pos, f.face, @min(0.36 * drive, @max(0, calc.distXZ(f.pos, hero) - 1.2)));
        }
    }
}

pub const Outcome = union(enum) {
    none,
    hit: ai.Hit,
    breath: struct { jet: Jet, damage: ?u8 },
    fireball: V,
};

pub fn advance(f: *Foe, prey: ai.Prey, time: f32, area: *arena.Arena, effects: *Effects) Outcome {
    const move = f.currentMove(Move);
    const before = f.attackElapsed();
    advanceMotion(f, move, before, prey.pos, area);
    switch (move) {
        .retreat => return .none,
        .throw => {
            const pose = Pose.of(f, time, area);
            if (f.timer > 0) {
                if (effects.random().float(f32) < 23 * tick * pose.charge()) effects.cinders(pose.flameCenter(), v(0, 0, 0), 1, 0.57);
                return .none;
            }
            const at = pose.flameCenter();
            if (!area.clearStrike(combat.torso(f.pos), at)) return .none;
            return .{ .fireball = at };
        },
        .breath => {
            const jet = Pose.of(f, time, area).jet orelse return .none;
            const rng = effects.random();
            if (rng.float(f32) < 51 * tick * jet.length / reach) {
                const d = jet.length * calc.between(rng, 0.06, 0.94);
                const width = Jet.radius(d);
                const point = jet.at(d).add(calc.rightXZ(f.face).scale(width * calc.between(rng, -0.88, 0.88)));
                effects.cinders(point, f.face.scale(calc.between(rng, 1.1, 3.9)), 1, 1.18);
            }
            const hit = prey.vulnerable and combat.sameLevel(f.pos, prey.pos) and jet.touches(prey.pos, area);
            return .{ .breath = .{ .jet = jet, .damage = if (hit) f.flame_debt.drain(@floatFromInt(f.attack().damage)) else null } };
        },
        .claw => {
            const elapsed = f.attackElapsed();
            defer {
                for (strikes) |beat| if (before < beat and elapsed >= beat) {
                    @import("game_props.zig").swing(effects, area, f.pos, f.face, f.attack().reach, f.attack().zone.arc);
                };
            }
            for (cuts) |cut| {
                if (before < cut.open and elapsed >= cut.open) f.landed = false;
                if (elapsed < cut.open or elapsed > cut.close or f.landed or !prey.vulnerable) continue;
                const edge = Pose.of(f, time, area).edge();
                const at = edge[0].lerp(edge[1], 0.5);
                const blow = f.attack();
                if (!combat.torsoStrike(f.pos, f.face, prey.pos, blow.reach, blow.zone.arc, area) or calc.distXZ(at, prey.pos) > arena.actor_radius + 0.32) continue;
                f.landed = true;
                return .{ .hit = f.hitOf(blow, calc.dirXZ(f.pos, prey.pos)) };
            }
            return .none;
        },
    }
}

pub const Jet = struct {
    start: V,
    dir: V,
    length: f32,
    spent: f32 = 0,

    pub const spread = 2.1;

    pub fn at(j: Jet, distance: f32) V {
        return j.start.add(j.dir.scale(distance));
    }

    pub fn radius(distance: f32) f32 {
        return 0.105 + 0.177 * distance;
    }

    pub fn touches(j: Jet, hero: V, area: *arena.Arena) bool {
        return j.reaches(hero, combat.hero_torso_span, arena.actor_radius, area);
    }

    pub fn reaches(j: Jet, body: V, span: [2]f32, girth: f32, area: *arena.Arena) bool {
        if (j.spent > 0) return false;
        const delta = body.subtract(j.start);
        const d = calc.dotXZ(delta, j.dir);
        if (d < 0 or d > j.length) return false;
        const point = j.at(d);
        const target = v(body.x, std.math.clamp(point.y, body.y + span[0], body.y + span[1]), body.z);
        return point.distance(target) <= radius(d) + girth and area.clearStrike(j.start, target);
    }
};

const Exhaled = struct { elapsed: f32, age: f32 = 0 };

pub const Quench = struct {
    exhaled: ?Exhaled,
    flame: f32,
    charge: f32,
    age: f32 = 0,

    pub const vanish = disperse;

    fn left(q: Quench) f32 {
        return 1 - calc.ease(q.age, 0, vanish);
    }
};

pub fn breakOff(f: *Foe) void {
    if (f.state != .windup and f.state != .recover) return;
    const p = Pose.withoutJet(f, 0);
    f.quench = .{ .exhaled = p.exhaled, .flame = p.flame(), .charge = p.charge() };
}

pub const Pose = struct {
    pos: V,
    face: V,
    clock: f32,
    fitting: wardrobe.Fitting = .{},
    stride: f32 = 0,
    pace: f32 = 0,
    idle: f32 = 1,
    move: ?Move = null,
    elapsed: f32 = 0,
    fall: f32 = 0,
    exhaled: ?Exhaled = null,
    quench: ?Quench = null,
    jet: ?Jet = null,
    flinch: @import("foe.zig").Recoil = .{},
    droop: f32 = 0,

    pub fn of(f: *const Foe, time: f32, area: *arena.Arena) Pose {
        var p = withoutJet(f, time);
        p.jet = p.stream(area);
        return p;
    }

    fn withoutJet(f: *const Foe, time: f32) Pose {
        const age = f.slain orelse 0;
        var p = Pose{
            .pos = f.pos.add(up.scale(f.hop_height)),
            .face = f.face,
            .clock = f.lifeClock(time),
            .fitting = f.fitting,
            .stride = f.stride,
            .pace = calc.ease(f.pace, 0, 1),
            .idle = calc.ease(f.idleBlend(), 0, 1),
            .fall = calc.ease(age, 0, settle_time),
            .quench = f.quench,
            .flinch = f.recoil(),
            .droop = f.stunWeight(),
        };
        if (f.quench) |quench| if (quench.exhaled) |exhaled| {
            p.exhaled = .{ .elapsed = exhaled.elapsed, .age = exhaled.age + quench.age };
        };
        if (f.state != .windup and f.state != .recover) return p;
        p.move = f.currentMove(Move);
        p.elapsed = f.attackElapsed();
        if (p.move == .breath and p.elapsed > inhale) {
            const elapsed = @min(p.elapsed, inhale + exhale);
            p.exhaled = .{ .elapsed = elapsed, .age = p.elapsed - elapsed + age };
        }
        return p;
    }

    fn stream(p: Pose, area: *arena.Arena) ?Jet {
        const exhaled = p.exhaled orelse return null;
        if (exhaled.age >= disperse) return null;
        const spent = exhaled.age / disperse;
        var source = p;
        source.move = .breath;
        source.clock -= exhaled.age;
        source.elapsed = exhaled.elapsed;
        source.fall = 0;
        source.flinch = .{};
        source.droop = 0;
        const start = source.bodyFrame().nested(source.head()).point(lip);
        const extension = calc.ease(exhaled.elapsed, inhale, inhale + 0.24);
        var jet = Jet{ .start = start, .dir = p.face.add(v(0, -0.034 + 0.12 * spent * spent, 0)), .length = (reach - calc.dotXZ(start.subtract(p.pos), p.face)) * extension, .spent = spent };
        const end = jet.at(jet.length);
        if (!area.clearStrike(combat.torso(p.pos), start)) return null;
        if (@import("projectile.zig").Flight.blockedTip(start, end, area)) |tip| jet.length = calc.distXZ(start, tip);
        return if (jet.length > 0.01) jet else null;
    }

    fn cycle(p: Pose) f32 {
        return @mod(p.clock, 6.6);
    }

    fn tend(p: Pose) f32 {
        return p.idle * calc.window(p.cycle(), 0.42, 1.17, 2.14, 2.81);
    }

    fn throwWeight(p: Pose) f32 {
        return if (p.move == .throw) calc.window(p.elapsed, 0.13, 0.78, cast_time + 0.06, cast_time + 0.67) else 0;
    }

    fn release(p: Pose) f32 {
        return calc.ease(p.elapsed, release_start, cast_time + 0.085);
    }

    fn grip(p: Pose) f32 {
        return if (p.move == .throw) calc.window(p.elapsed, 0.19, 0.61, cast_time + 0.2, cast_time + 0.6) else 0;
    }

    fn snap(p: Pose) f32 {
        return calc.ease(p.elapsed, cast_time - 0.09, cast_time + 0.115);
    }

    pub fn charge(p: Pose) f32 {
        const held = if (p.move == .throw) calc.window(p.elapsed, 0.18, cast_time - 0.22, cast_time, cast_time + 0.09) else 0;
        const quenched = if (p.quench) |quench| quench.charge * quench.left() else 0;
        return @max(held, quenched) * (1 - p.fall);
    }

    fn drawIn(p: Pose) f32 {
        return if (p.move == .breath) calc.window(p.elapsed, 0, 0.54, 0.59, inhale + 0.08) else 0;
    }

    fn blow(p: Pose) f32 {
        return if (p.move == .breath) calc.window(p.elapsed, 0.38, inhale, inhale + exhale - 0.08, inhale + exhale + 0.68) else 0;
    }

    fn airborne(p: Pose) f32 {
        return if (p.move == .retreat) calc.window(p.elapsed, 0.11, 0.37, 0.56, leap) else 0;
    }

    fn rake(p: Pose) f32 {
        return if (p.move == .claw) calc.window(p.elapsed, 0, 0.21, combo, combo + 0.32) else 0;
    }

    fn arc(p: Pose) f32 {
        const beat = if (p.elapsed < strikes[1]) strikes[1] - strikes[0] else strikes[2] - strikes[1];
        const phase = (p.elapsed - strikes[1]) / beat;
        return @sin(std.math.clamp(phase, -1.5, 1.5) * std.math.pi);
    }

    fn breath(p: Pose) f32 {
        const crouch = if (p.move == .retreat) calc.window(p.elapsed, 0, 0.11, 0.13, 0.26) + calc.window(p.elapsed, 0.71, leap, leap + 0.02, leap + 0.23) else 0;
        const gather = if (p.move == .throw) calc.window(p.elapsed, 0, 0.26, 0.3, 0.73) + 0.66 * calc.window(p.elapsed, 0.94, 1.19, 1.22, 1.66) else 0;
        return 0.026 * @sin(breath_rate * p.clock) - 0.043 * p.pace * @cos(p.stride * 2) - 0.086 * crouch + 0.049 * p.drawIn() - 0.067 * p.blow() + 0.044 * p.arc() * p.rake() - 0.095 * gather;
    }

    fn spreadArms(p: Pose) f32 {
        return if (p.move == .breath) calc.window(p.elapsed, inhale - 0.36, inhale - 0.025, inhale + exhale, inhale + exhale + 0.61) else 0;
    }

    fn palmTarget(p: Pose) V {
        const t = p.cycle();
        const dip = calc.window(t, 0.5, 0.72, 0.73, 0.95) + calc.window(t, 2.44, 2.57, 2.6, 2.95);
        const flick = calc.window(t, 0.74, 0.97, 1, 1.32) + calc.window(t, 2.1, 2.32, 2.4, 2.57);
        const t0 = p.clock;
        const step = p.pace * @cos(p.stride - 0.42);
        var point = v(0.142 - 0.18 * p.tend() + 0.054 * @sin(2.3 * t0), 0.605 + 0.053 * @sin(breath_rate * t0 - 1.1) + (0.124 * flick - 0.093 * dip) * p.idle, 0.516 + 0.051 * @sin(3.3 * t0) + 0.104 * step);
        point = point.lerp(v(-0.15, 0.89, 0.56), p.drawIn());
        const spread = p.spreadArms();
        point = point.lerp(v(-0.85 + 0.067 * @sin(t0 * 4.1), 0.68 + 0.089 * @sin(t0 * 5.6), -0.17 + 0.113 * @cos(t0 * 4.3)), spread).add(v(-0.18, 0.12, 0.22).scale(calc.arch(spread)));
        if (p.move == .throw) {
            const windup = v(-0.81, 1.36, 0.13);
            const draw = p.throwWeight();
            const cast = p.release();
            const outside = v(-0.35, -0.18, 0.37).scale(calc.arch(draw) * (1 - cast));
            const swing = v(-0.38, 0.18, 0.075).scale(calc.arch(cast));
            const follow = v(-0.13, 0.72, 1.075).add(v(0.14, -0.21, -0.09).scale(p.snap()));
            point = point.lerp(windup.lerp(follow, cast).add(swing), draw).add(outside);
        }
        point = point.lerp(v(-0.42, 0.64 - 0.22 * p.elapsed, 0.42), p.airborne());
        return point.lerp(v(-0.46 - 0.093 * p.arc(), 0.57 - 0.1 * p.arc(), 0.35 + 0.087 * @sin(p.elapsed * 10)), p.rake());
    }

    fn highTarget(p: Pose) V {
        const t = p.cycle();
        const catch_at = calc.window(t, 1.32, 1.53, 1.62, 1.9);
        const lift = calc.window(t, 1.84, 2.02, 2.06, 2.35);
        const wave = p.clock * breath_rate;
        const step = p.pace * @cos(p.stride - 0.51);
        var point = v(0.54 + 0.098 * @sin(wave - 1.6) - 0.095 * p.pace, 0.774 + 0.162 * @sin(wave - 0.81) - 0.147 * p.pace - 0.076 * step, 0.383 + 0.086 * @sin(3.45 * p.clock) - 0.198 * step);
        point = point.lerp(v(0.57 + 0.11 * catch_at - 0.105 * lift, 0.827 - 0.133 * catch_at + 0.112 * lift, 0.463 + 0.082 * @sin(t * 5)), p.tend());
        point = point.lerp(v(0.39, 0.84, 0.55), p.drawIn());
        const spread = p.spreadArms();
        point = point.lerp(v(0.76 + 0.086 * @sin(wave + 0.2), 0.62 + 0.134 * @sin(wave * 1.76), -0.19 - 0.103 * @sin(wave * 1.27)), spread).add(v(0.12, 0.09, 0.14).scale(calc.arch(spread)));
        if (p.move == .throw) {
            point = point.lerp(v(0.21, 0.68, 0.64), calc.window(p.elapsed, 0, 0.25, 0.27, 0.56));
            const pull = calc.ease(p.elapsed, cast_time - 0.44, cast_time + 0.04);
            const guard = v(0.23, 0.92, 0.72).lerp(v(0.59, 0.39, -0.31), pull).add(v(0.33, -0.08, 0.13).scale(calc.arch(pull)));
            point = point.lerp(guard, p.throwWeight());
        }
        point = point.lerp(v(0.78, 0.71 + 0.19 * @sin(p.elapsed * 10), 0.24), p.airborne());
        const a = p.arc();
        return point.lerp(v(0.66 * a, 0.77 + 0.29 * a + 0.093 * @sin(p.elapsed * 10), 0.875 - 0.44 * a * a), p.rake());
    }

    fn palm(p: Pose) V {
        return p.arm(-1).hand.subtract(p.wristOffset());
    }

    fn high(p: Pose) V {
        return p.arm(1).hand;
    }

    fn fire(p: Pose) V {
        if (p.idle == 0) return p.palm();
        const t = p.cycle();
        const out = calc.ramp(t, 0.95, 1.42);
        const back = calc.ramp(t, 2, 2.49);
        const loft = 0.361 * calc.parabola(out) + 0.309 * calc.parabola(back);
        return p.palm().lerp(p.high().add(v(-0.088, 0.146, 0.045)), p.idle * (out - back)).add(up.scale(loft * p.idle));
    }

    pub fn fireScale(p: Pose) f32 {
        return scale * (1 - p.fall) * p.flame();
    }

    fn flame(p: Pose) f32 {
        const refill = if (p.move == .throw) 1 - calc.window(p.elapsed, cast_time, cast_time + 0.09, cast_time + 0.27, cast_time + 0.69) else 1;
        const held = refill * (1 - p.spreadArms() + 0.23 * p.charge());
        const quench = p.quench orelse return held;
        return std.math.lerp(held, quench.flame, quench.left());
    }

    fn frame(p: Pose) paper.Frame {
        const root = model.frameOf(p.pos, p.face);
        const size = scale * (1 - 0.26 * p.fall);
        return .{ .origin = root.origin, .x = root.x.scale(size), .y = root.y.scale(size * (1 - 0.85 * p.fall)), .z = root.z.scale(size) };
    }

    fn torso(p: Pose) paper.Frame {
        const cast = p.throwWeight() * (2 * p.release() - 1);
        const sway = 0.093 * @sin(p.stride) * p.pace + 0.032 * @sin(breath_rate * p.clock) + 0.061 * cast + 0.063 * p.rake() * p.arc();
        const kick = (p.flinch.kick - 0.31 * p.flinch.rebound) * (1 - p.fall);
        const shift = v(sway + 0.11 * p.flinch.side * (1 - p.fall), p.breath() - 0.055 * kick, 0.085 * p.pace + 0.088 * p.rake() + 0.135 * cast - 0.066 * p.drawIn() + 0.053 * p.blow() - 0.12 * kick);
        const yaw = 0.17 * p.pace * @cos(p.stride) + 0.18 * p.tend() + 0.089 * @sin(breath_rate * p.clock - 0.37) + 0.32 * p.arc() * p.rake() + 0.31 * cast;
        return model.frameOf(shift, calc.frame(yaw, 0).forward);
    }

    fn bodyFrame(p: Pose) paper.Frame {
        return p.frame().nested(p.torso());
    }

    fn wristOffset(p: Pose) V {
        const carry = v(-0.097 - 0.041 * p.tend(), -0.152, 0.047 + 0.041 * @sin(p.clock * breath_rate - 0.7));
        const behind = v(-0.065, -0.056, -0.26).lerp(v(0.038, 0.117, -0.245), p.snap());
        const weight = p.grip();
        return carry.lerp(behind, weight).add(v(-0.105, -0.041, 0).scale(calc.arch(weight))).lerp(v(-0.067, -0.15, 0), p.spreadArms());
    }

    const Arm = struct {
        shoulder: V,
        elbow: V,
        hand: V,

        fn length(side: f32) f32 {
            return if (side > 0) 0.84 else 0.92;
        }
    };

    fn arm(p: Pose, side: f32) Arm {
        const grip_weight = if (side < 0) p.grip() else 0;
        const target = if (side > 0) p.highTarget() else p.palmTarget().add(p.wristOffset());
        const roll = 0.041 * @sin(p.clock * breath_rate - side * 0.64) + 0.043 * side * p.pace * @sin(p.stride);
        const root = v(-0.12 + 0.145 * side, 0.77 + roll, -0.05);
        const lead = calc.ease(p.elapsed, cast_time - 0.43, cast_time - 0.06);
        const drive = v(-0.038, 0.09, -0.055).lerp(v(0.063, -0.025, 0.116), lead).scale(grip_weight);
        const shoulder = root.add(v(0.11 * (target.x - root.x), 0.13 * (target.y - root.y), 0.14 * target.z)).add(drive);
        const resting = v(side * (0.59 + 0.16 * @sin(p.clock * 3.1)), -0.84, -0.73);
        const pole = resting.lerp(v(-1, -0.53 + 0.56 * calc.arch(lead), 0.54 - 0.97 * lead), grip_weight).lerp(v(0.21 * side, 0.17, -1), p.spreadArms());
        const line = target.subtract(shoulder);
        const length = Arm.length(side);
        const span = line.length();
        const fit = @min(span, length - 0.009);
        const wrist = shoulder.add(line.scale(fit / span));
        const joint_at = paper.twoBone(shoulder, wrist, length * 0.48, length * 0.52, pole);
        return .{ .shoulder = shoulder, .elbow = joint_at.middle, .hand = joint_at.end };
    }

    fn castingFinger(p: Pose, held: Arm, i: f32) [4]V {
        const hand = held.hand;
        const forearm = hand.subtract(held.elbow).normalize();
        const flex = 0.036 * @sin(p.clock * 3.6 + i * 0.67) + 0.044 * p.tend();
        const spread = i * (0.104 + 0.31 * flex);
        const rest = [_]V{
            v(i * 0.032, -0.019 * i, 0.016),
            v(0.084 + spread * 0.73, 0.044 - spread * 0.6, 0.098),
            v(0.158 + spread, 0.129 - spread * 0.66 - i * i * 0.027 - flex * 0.32, 0.111 + flex * 0.38),
            v(0.172 + spread, 0.193 - spread * 0.69 - i * i * 0.033 - flex, 0.057 + flex),
        };
        const curled = [_]V{
            v(-0.015, i * 0.045, 0.014),
            v(-0.084 + 0.057 * i * i, 0.024 + 0.132 * i, 0.06),
            v(-0.167 + 0.119 * i * i, 0.042 + 0.195 * i, 0.164),
            v(-0.14 + 0.136 * i * i, 0.036 + 0.186 * i, 0.275),
        };
        const open = [_]V{
            v(0.038 * i, 0.015 * i, 0.012),
            v(0.091 * i, 0.036 * i - 0.025, 0.116),
            v(0.135 * i, 0.052 * i - 0.105, 0.213),
            v(0.139 * i, 0.056 * i - 0.219, 0.258 - 0.039 * i * i),
        };
        var points: [4]V = undefined;
        for (&points, rest, curled, open, 0..) |*point, a, b, c, j| {
            const lag = 0.012 * (@as(f32, @floatFromInt(j)) + i);
            const flick = calc.ease(p.elapsed - lag, cast_time - 0.124, cast_time + 0.086);
            const wind = calc.ease(p.elapsed - lag, 0.19, 0.61) * p.grip();
            const along = @as(f32, @floatFromInt(j)) / 3;
            const carry = a.add(forearm.scale(along * (0.052 + 0.038 * @sin(p.stride - 0.4) * p.pace))).add(p.wristOffset().add(v(0.097, 0.152, -0.047)).scale(-along * (1 - p.grip())));
            const trailing = v(-0.086 * along, i * 0.113 * along - 0.18 * along * along, 0.21 * along).add(forearm.scale(0.123 * along));
            point.* = hand.add(carry.lerp(b.lerp(c, flick), wind).lerp(trailing, p.spreadArms()));
        }
        return points;
    }

    fn finger(p: Pose, free: Arm, i: f32) [4]V {
        const wave = @sin(p.clock * 3.4 - 0.51 * i);
        const spread = i * (0.092 + 0.022 * wave + 0.027 * p.tend());
        const turn = 1.12 * p.tend() + 0.65 * p.blow() + 0.35 * @sin(p.clock * breath_rate - 1.45);
        const forearm = free.hand.subtract(free.elbow).normalize();
        const pull = p.throwWeight() * calc.ease(p.elapsed, cast_time - 0.39, cast_time + 0.15);
        const trail = @max(p.spreadArms(), pull);
        const points = [_]V{
            v(i * 0.033, -0.023 * i, 0),
            v(0.058 + spread, 0.068 - spread * 0.51, 0.029),
            v(0.083 + spread, 0.182 - spread * 0.79 - i * i * 0.046, 0.065),
            v(0.011 + spread, 0.213 - spread * 0.9 - i * i * 0.057, 0.133),
        };
        var result: [4]V = undefined;
        for (points, &result, 0..) |d, *out, j| {
            const r = @as(f32, @floatFromInt(j)) / 3;
            const swing = p.pace * (0.72 + 0.57 * @cos(p.stride - 0.92));
            const bend = r * (0.55 + 0.46 * wave + swing - 0.52 * p.tend() + 0.43 * p.airborne() + 0.66 * p.throwWeight());
            const y = d.y * @cos(bend) - d.z * @sin(bend);
            const curled = v(d.x * @cos(turn) - y * @sin(turn), d.x * @sin(turn) + y * @cos(turn), d.z * @cos(bend) + d.y * @sin(bend));
            const raking = v(0.06 * p.arc() * r, i * (0.036 + 0.087 * r) + 0.04 * calc.arch(r), 0.24 * r);
            const relaxed = curled.scale(0.84).add(forearm.scale(0.10 * r));
            const trailing = forearm.scale(0.17 * r).add(v(0.094 * i * r, -0.21 * r * r, 0.089 * r));
            out.* = free.hand.add(relaxed.lerp(trailing, trail).lerp(raking, p.rake()));
        }
        return result;
    }

    pub fn edge(p: Pose) [2]V {
        const frame_at = p.bodyFrame();
        const free = p.arm(1);
        return .{ frame_at.point(p.finger(free, -1)[3]), frame_at.point(p.finger(free, 1)[3]) };
    }

    fn ankleAt(p: Pose, s: f32) V {
        const u = @mod(p.stride / std.math.pi + (if (s > 0) @as(f32, 0) else 1), 2);
        const swing = @max(0, u - 1);
        const lift = calc.arch(swing);
        const travel = if (u < 1) 0.5 - u else calc.ease(swing, 0, 1) - 0.5;
        const foot = v(-0.014 + s * (0.228 + 0.093 * lift * p.pace), 0.079 + 0.133 * lift * p.pace, -0.029 + 0.132 * s * (1 - p.pace) + travel * step_length / scale * p.pace);
        return foot.add(v(-0.06 * s, 0.121, 0.08 * s).scale(p.airborne()));
    }

    pub fn flameCenter(p: Pose) V {
        return p.bodyFrame().point(p.fire());
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 0.77 * scale, 0)), .radius = 1.38 * scale };
    }

    pub fn fireBounds(p: Pose) paper.Bounds {
        const jet = p.jet orelse return p.bounds();
        const half = jet.length / 2;
        return p.bounds().enclosing(.{ .center = jet.at(half), .radius = half + Jet.spread * Jet.radius(jet.length) });
    }

    fn head(p: Pose) paper.Frame {
        const t = p.cycle();
        const scan = -0.99 * calc.window(t, 2.92, 3.48, 3.97, 4.75) + 0.63 * calc.window(t, 4, 4.88, 5.61, 6.42);
        const yaw = (0.215 + 0.102 * @sin(p.clock * 1.4) + scan + 0.57 * p.tend()) * p.idle;
        const pitch = (0.185 + 0.067 * @sin(p.clock * breath_rate - 0.6) - 0.4 * p.tend() + 0.74 * (p.fire().y - p.palm().y)) * p.idle;
        return .turned(
            v(-0.135 + 0.125 * p.blow(), 0.983, 0.203 + 0.09 * p.blow()),
            yaw - 0.75 * p.torso().z.x,
            pitch - 0.035 * p.blow() + 0.29 * p.drawIn() - 0.09 * p.pace + 0.056 * @sin(p.clock * 5.2),
            (0.108 + 0.064 * @sin(1.9 * p.clock)) * (1 - p.blow()),
        );
    }
};

const lip = v(0.01, -0.098, 0.194);

const joint = model.Slice.round;

fn spike(p: Figure, root: V, tip: V, radius: f32, color: u24) void {
    const rim = model.spike(p, root, tip, radius, radius, color);
    p.tri(rim[0], rim[2], rim[1], color);
}

fn face(base: Figure, pose: Pose) void {
    const t = pose.clock;
    const head = model.framed(base, pose.head());
    model.loft(head, &.{
        joint(v(0.019, -0.207, 0.09), 0.025),
        .{ .at = v(0, -0.067, 0.024), .w = 0.193, .h = 0.16 },
        .{ .at = v(0, 0.051, 0), .w = 0.222, .h = 0.207 },
        .{ .at = v(-0.012, 0.132, -0.036), .w = 0.182, .h = 0.173 },
        .{ .at = v(-0.029, 0.179, -0.057), .w = 0.113, .h = 0.11 },
        joint(v(-0.038, 0.196, -0.067), 0.037),
    }, front, 7, skin, 12, 0.125);
    const soot = head.plain();
    for (sides) |s| {
        curledHorn(head.painted(.imp_horns), s);
        const shut = calc.window(@mod(t + s * 0.033, 4.6), 3.8, 3.89, 3.91, 4.04);
        const eye = v(0.088 * s, -0.004 + 0.007 * s, 0.184);
        const across = v(0.88 * s, 0.387, -0.39);
        const rim = paper.section(5, eye, across, up, 0.096, 0.05);
        soot.fan(eye.add(v(0, 0, 0.029)), &rim, 0x231827);
        const fissure = eye.add(v(0, -0.007, 0.025));
        const iris = paper.section(6, fissure, across, up, 0.064, (0.022 - 0.005 * s) * (1 - 0.95 * shut));
        const glow = head.banded(wardrobe.eye_glow_band);
        glow.fan(fissure.add(v(0, 0, 0.015)), &iris, 0xffd575);
        glow.fanReversed(eye, &iris, 0xff782a);
        const inner = v(0.009 * s, 0.004, 0.218);
        const outer = v(0.226 * s, 0.113, 0.094);
        const ridge = v(0.141 * s, 0.064, 0.198);
        head.tri(inner, ridge, v(0.084 * s, 0.144, 0.081), tint(skin, 1.28));
        head.tri(outer, ridge, v(0.084 * s, 0.144, 0.081), skin);
        head.tri(inner, ridge, v(0.109 * s, 0.011, 0.157), tint(skin, 0.6));
        head.tri(outer, ridge, v(0.109 * s, 0.011, 0.157), tint(skin, 0.78));
        spike(head, v(0.134 * s, -0.024, 0.059), v(0.324 * s, 0.057 + s * 0.033, -0.136), 0.092, skin);
        const corner = v(0.145 * s, -0.048 - s * 0.018, 0.132);
        soot.tri(lip, corner, v(0.012, -0.133 - 0.07 * pose.blow(), 0.178), 0x2a1521);
        const tooth = lip.lerp(corner, if (s < 0) 0.66 else 0.39);
        spike(soot, tooth, tooth.add(v(-s * 0.009, -0.046 + s * 0.012, 0.003)), 0.021, 0xc99965);
    }
}

fn curledHorn(p: Figure, s: f32) void {
    const broken = s < 0;
    const path = [_]model.Slice{
        joint(v(0.111 * s, 0.079, -0.046), 0.095),
        joint(v(0.162 * s, 0.157, -0.077), 0.093),
        joint(v(0.217 * s, 0.222, -0.122), 0.076),
        joint(v(0.249 * s, 0.299, -0.147), 0.065),
        joint(v(0.238 * s, 0.387, -0.131), 0.048),
        joint(v(0.199 * s, 0.465, -0.068), 0.029),
        joint(v(0.193 * s, 0.527, 0.023), 0.004),
    };
    var prev: [5]V = undefined;
    const count: usize = if (broken) 4 else path.len;
    for (path[0..count], 0..) |node, j| {
        const line = path[@min(j + 1, path.len - 1)].at.subtract(path[j -| 1].at).normalize();
        const basis = paper.basis(line, front, null);
        var ring = paper.section(prev.len, node.at, basis.x, basis.y, node.w, node.h);
        for (&ring, 0..) |*point, i| {
            const chip = if (broken and j == count - 1) @as(f32, 0.108) else 0.017;
            point.* = point.add(line.scale((calc.scatter(i + 13 * j) - 0.5) * chip));
        }
        if (j > 0) {
            const shade = [_]f32{ 0, 0.52, 0.72, 0.94, 1.19, 0.84, 0.47 };
            p.join(&prev, &ring, tint(horn, shade[j]));
        }
        prev = ring;
    }
    p.fan(path[count - 1].at, &prev, if (broken) 0xe4b07e else horn);
}

fn wing(body: Figure, s: f32, pose: Pose) void {
    const t = pose.clock;
    const twitch = @mod(t + 0.11 * s, 2.79 + s * 0.38);
    const kick = calc.window(twitch, 0.38, 0.46, 0.48, 0.64) - 0.48 * calc.window(twitch, 0.54, 0.61, 0.64, 0.78);
    const flap = 0.64 * @sin(3.2 * t + s * 0.38) + 1.52 * kick + 0.58 * pose.pace * @sin(pose.stride - 0.6 * s) + 0.81 * pose.drawIn() - 0.49 * pose.rake() * pose.arc() + pose.throwWeight() * (1.6 - 3.1 * pose.release());
    const brake = if (pose.move == .retreat) calc.window(pose.elapsed - leap, 0, 0.06, 0.08, 0.23) else 0;
    const since = pose.elapsed - cast_time - (1 + s) * 0.034;
    const fan = if (pose.move == .throw) calc.window(since, 0, 0.13, 0.17, 0.36) - 0.55 * calc.window(since, 0.26, 0.40, 0.42, 0.62) else 0;
    const flutter = (0.56 + 0.16 * s) * pose.flinch.follow - (0.28 - 0.10 * s) * pose.flinch.rebound;
    const catch_time = if (s > 0) @as(f32, 1.42) else 2.49;
    const catch_beat = if (pose.move == null) pose.idle * calc.window(pose.cycle() - catch_time, 0, 0.1, 0.13, 0.37) else 0;
    const beat = pose.airborne() * @cos((flight(pose.elapsed) - 0.11) * 4 * std.math.pi) + (flutter + 0.44 * brake + 0.84 * fan - 0.95 * pose.droop - 0.42 * catch_beat) * (1 - pose.fall);
    const wing_frame = paper.Frame{
        .origin = v(-0.146 + s * 0.116, 0.79, -0.163),
        .x = v(s * (0.9 - 0.115 * s + 0.24 * pose.airborne()), 0.12 * flap + 0.17 * s + 0.73 * beat, -0.48 + 0.18 * flap + 0.3 * beat),
        .y = v(0, 0.94, -0.35),
        .z = front,
    };
    const bone = model.framed(body, wing_frame);
    const sail = bone.painted(.imp_wings);
    const root = v(0, 0, 0);
    const knuckle = v(0.322, 0.315, 0);
    const edge = [_]V{
        v(0.607, 0.065, -0.056), v(0.456, -0.13 + 0.073 * s, 0.035), v(0.232, -0.18, 0.054), v(0.023, -0.108, 0.01),
    };
    const elbow = v(0.187, 0.075, 0);
    paper.rod(bone, 3, root, elbow, 0.052, 0.038, skin);
    paper.rod(bone, 3, elbow, knuckle, 0.042, 0.032, skin);
    const torn: usize = if (s < 0) 2 else 1;
    spike(bone, knuckle, knuckle.add(v(0.022, 0.062, 0.015)), 0.04, skin);
    for (edge, 0..) |tip, i| {
        spike(bone, knuckle, tip, if (i == 0) 0.049 else 0.028, skin);
        if (i == 0) continue;
        const a = edge[i - 1];
        const notch = a.lerp(tip, 0.5).lerp(knuckle, 0.29);
        const fold = notch.lerp(knuckle, 0.39).add(v(0, 0, -0.038));
        if (i == 2) {
            const hole = knuckle.lerp(a, 0.57).lerp(fold, 0.31);
            const outside = [_]V{ knuckle, a, fold };
            for (outside, 0..) |point, j| {
                const next = outside[(j + 1) % outside.len];
                sail.quad(point, next, hole.lerp(next, 0.21), hole.lerp(point, 0.21), tint(web, if (j == 2) 0.83 else 1));
            }
        } else sail.tri(knuckle, a, fold, web);
        sail.tri(knuckle, fold, tip, tint(web, 0.72));
        if (i == torn) {
            sail.tri(a, a.lerp(notch, 0.69), fold, web);
            sail.tri(notch.lerp(tip, 0.21), tip, fold, tint(web, 0.69));
        } else {
            sail.tri(a, notch, fold, tint(web, 1.15));
            sail.tri(notch, tip, fold, tint(web, 0.93));
        }
    }
    sail.tri(knuckle, edge[3], elbow, tint(web, 0.63));
    sail.tri(elbow, edge[3], root, tint(web, 0.72));
}

fn tail(body: Figure, pose: Pose) void {
    const t = pose.clock;
    const wag = 0.09 * @sin(breath_rate * t - 1.2) + 0.082 * pose.pace * @sin(pose.stride - 1.1) + 0.14 * pose.airborne();
    const since = pose.elapsed - cast_time;
    const lash = if (pose.move == .throw) calc.window(since, 0.02, 0.18, 0.23, 0.42) - 0.51 * calc.window(since, 0.32, 0.48, 0.51, 0.69) else 0;
    const curl = 0.143 * @sin(2.22 * t) - 0.118 * pose.rake() * @sin(pose.elapsed * 10 - 1.3) - 0.19 * pose.airborne() - 0.35 * lash * (1 - pose.fall);
    const tip = v(-0.59 + 0.046 * @sin(3.86 * t), 0.39 + wag, -0.24 + curl);
    model.loft(body, &.{
        joint(v(-0.076, 0.36, -0.09), 0.059),
        joint(v(-0.19, 0.24, -0.21), 0.048),
        joint(v(-0.334, 0.15, -0.27), 0.037),
        joint(v(-0.49, 0.151 + wag * 0.35, -0.29 + curl * 0.36), 0.034),
        joint(v(-0.591, 0.226 + wag * 0.63, -0.27 + curl * 0.7), 0.032),
        joint(tip, 0.027),
    }, front, 4, skin, 3, 0.04);
    const edge = [_]V{ tip.add(v(-0.083, -0.079, 0)), tip.add(v(-0.039, 0.045, 0)), tip.add(v(0.059, 0.114, 0)), tip.add(v(0.036, 0.022, 0)), tip.add(v(0.088, -0.07, 0)), tip.add(v(0, -0.049, 0)) };
    for (sides) |s| body.painted(.imp_horns).fan(tip.add(v(0, 0, 0.052 * s)), &edge, tint(horn, 0.69));
}

fn claw(body: Figure, root: V, knuckle: V, bend: V, tip: V) void {
    const a = paper.basis(bend.subtract(root).normalize(), front, 0.94);
    const b = paper.basis(tip.subtract(knuckle).normalize(), front, 0.94);
    const start = paper.section(3, root, a.x, a.y, 0.048, 0.046);
    const base = paper.section(3, knuckle, a.x, a.y, 0.051, 0.049);
    const end = paper.section(3, bend, b.x, b.y, 0.032, 0.031);
    body.join(&start, &base, skin);
    body.join(&base, &end, skin);
    body.fan(tip, &end, tint(skin, 0.68));
}

fn arms(body: Figure, pose: Pose) void {
    const free = pose.arm(1);
    const held = pose.arm(-1);
    const high = free.hand;
    const low = held.hand;
    model.loft(body, &.{
        joint(free.shoulder, 0.103),
        joint(free.shoulder.lerp(free.elbow, 0.53), 0.06),
        joint(free.elbow, 0.086),
        joint(free.elbow.lerp(high, 0.52).add(v(0.018, -0.025, 0.031)), 0.071),
        joint(high, 0.085),
        joint(pose.finger(free, 0)[1], 0.048),
    }, free.elbow.subtract(free.shoulder).crossProduct(high.subtract(free.elbow)).normalize(), 5, skin, 8, 0.064);
    model.loft(body, &.{
        joint(held.shoulder, 0.113),
        joint(held.shoulder.lerp(held.elbow, 0.46), 0.1),
        joint(held.elbow, 0.072),
        joint(held.elbow.lerp(low, 0.51), 0.094),
        joint(held.elbow.lerp(low, 0.78), 0.069),
        joint(low, 0.09),
        joint(pose.castingFinger(held, 0)[1], 0.041),
    }, held.elbow.subtract(held.shoulder).crossProduct(low.subtract(held.elbow)).normalize(), 5, skin, 77, 0.07);
    for ([_]f32{ -1, 0, 1 }) |i| {
        const finger = pose.finger(free, i);
        claw(body, finger[0], finger[1], finger[2], finger[3]);
        const cast = pose.castingFinger(held, i);
        claw(body, cast[0], cast[1], cast[2], cast[3]);
    }
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const base = (Figure{ .map = .{ .frame = p.frame(), .facet_contrast = 0.92 }, .mesh = mesh.start(), .flash = flash, .fitting = p.fitting }).painted(.imp_skin);
    const body = model.framed(base, p.torso());
    model.loft(body, &.{
        .{ .at = v(-0.009, 0.245, -0.061), .w = 0.112, .h = 0.114 },
        .{ .at = v(-0.018, 0.351, -0.103), .w = 0.211, .h = 0.188 },
        .{ .at = v(-0.124, 0.517, -0.136), .w = 0.169, .h = 0.137 },
        .{ .at = v(-0.157, 0.681, -0.117), .w = 0.231, .h = 0.179 },
        .{ .at = v(-0.143, 0.81, -0.08), .w = 0.248, .h = 0.195 },
        joint(v(-0.144, 0.911, 0.036), 0.155),
    }, front, 6, skin, 43, 0.068);
    for (sides) |s| {
        wing(body, s, p);
        const ankle = p.ankleAt(s);
        model.loft(base, &.{
            joint(ankle, 0.066),
            joint(ankle.add(v(0.022 * s, 0.069, -0.045)), 0.059),
            joint(ankle.add(v(0.068 * s, 0.176, 0.077 - 0.4 * p.pace * ankle.z)), 0.091),
            joint(p.torso().point(v(-0.029 + 0.116 * s, 0.356, -0.061)), 0.109),
        }, front, 4, skin, 34, 0.05);
        const heel = paper.ring(5, ankle.add(v(0, -0.029, 0.019)), 0.098, 0.114);
        base.fan(ankle.add(v(0, -0.079, 0.03)), &heel, tint(skin, 0.61));
        base.fanReversed(ankle.add(v(0, 0.072, -0.022)), &heel, skin);
        for ([_]f32{ -1, 0, 1 }) |i| {
            const foot = ankle.add(v(0.034 * i, -0.018, 0));
            const pad = ankle.add(v(0.071 * i + s * 0.056, -0.039, 0.103 - 0.031 * i * i));
            const rim = paper.section(4, pad, v(1, 0, 0), up, 0.063, 0.052);
            base.fanReversed(foot.subtract(front.scale(0.058)), &rim, skin);
            base.fan(pad.add(v(i * 0.047 + s * 0.033, -0.036, 0.103 - 0.018 * i * i)), &rim, tint(skin, 0.77));
        }
    }
    tail(body, p);
    face(body, p);
    arms(body, p);
}

test "fire imp breath reports contact between damage ticks and pauses damage while the hero evades" {
    const area = try arena.testArena();
    defer area.destroy();
    var f = Foe.spawn(.fire_imp, v(0, 0, -3));
    f.windUpMove(Move, .breath);
    f.timer = 1;
    var effects = Effects{};
    var prey = ai.Prey{ .pos = v(0, 0, 0), .radius = arena.actor_radius, .vulnerable = true };
    const contact = advance(&f, prey, 0, area, &effects);
    try std.testing.expect(contact == .breath and contact.breath.damage == 0);
    const owed = f.flame_debt.owed;
    try std.testing.expect(owed > 0);
    prey.vulnerable = false;
    const missed = advance(&f, prey, tick, area, &effects);
    try std.testing.expect(missed == .breath and missed.breath.damage == null);
    try std.testing.expect(missed.breath.jet.length > 0);
    try std.testing.expectEqual(owed, f.flame_debt.owed);
}

test "fire imp keeps its feet planted and cradles the light throughout its idle" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..132) |i| {
        const t = @as(f32, @floatFromInt(i)) / 20;
        const pose = Pose{ .pos = v(3, 0.17, -2), .face = calc.frame(t, 0).forward, .clock = t };
        dress(pose, false, &mesh);
        try std.testing.expect(mesh.vertices.items.len <= 900 * 3);
        const light = pose.flameCenter();
        const bounds = pose.bounds();
        var grounded = [_]bool{ false, false };
        var near_fire: usize = 0;
        var top: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(bounds.contains(vertex.p));
            const offset = vertex.p.subtract(pose.pos);
            top = @max(top, offset.y);
            try std.testing.expect(offset.y >= -0.0001);
            if (offset.y < 0.0001) grounded[@intFromBool(offset.dotProduct(calc.rightXZ(pose.face)) > 0)] = true;
            if (vertex.p.distance(light) < 0.21 * scale) near_fire += 1;
        }
        try std.testing.expect(grounded[0] and grounded[1]);
        try std.testing.expectApproxEqAbs(@as(f32, 1.83), top, 0.115);
        if (pose.tend() == 0) try std.testing.expect(near_fire >= 12);
    }
}

test "fire imp throws to the other claw, catches the return and scans both ways" {
    var p = Pose{ .pos = v(0, 0, 0), .face = front, .clock = 0.95 };
    try std.testing.expect(p.fire().distance(p.palm()) < 0.001);
    p.clock = 1.185;
    try std.testing.expect(p.fire().y > p.high().y + 0.28);
    p.clock = 1.63;
    try std.testing.expect(p.fire().distance(p.high()) < 0.2);
    p.clock = 2.245;
    try std.testing.expect(p.fire().y > p.high().y + 0.21);
    p.clock = 2.57;
    try std.testing.expect(p.fire().distance(p.palm()) < 0.001);
    p.clock = 3.7;
    try std.testing.expect(p.head().z.x < -0.5);
    p.clock = 5.2;
    try std.testing.expect(p.head().z.x > 0.55);
}

test "fire imp draws the orb clear of its face and horns and snaps the claw over the throw" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ 0, 1.2, 2.5, 4.1 }) |phase| {
        var p = Pose{ .pos = v(0, 0, 0), .face = front, .clock = phase, .idle = 0, .move = .throw };
        while (p.elapsed < cast_time + 0.68) : (p.elapsed += tick) {
            p.clock = phase + p.elapsed;
            const frame = p.bodyFrame();
            const body = (Figure{ .map = .{ .frame = frame, .facet_contrast = 0.92 }, .mesh = mesh.start(), .flash = false, .fitting = p.fitting }).painted(.imp_skin);
            face(body, p);
            const hand = p.arm(-1).hand;
            const wrist = frame.point(hand);
            const orb = p.flameCenter();
            for (mesh.vertices.items) |vertex| {
                try std.testing.expect(wrist.distance(vertex.p) > 0.1);
                try std.testing.expect(orb.distance(vertex.p) > @import("projectile.zig").Fireball.radius);
            }
            if (p.grip() == 1) try std.testing.expect(p.fire().z > hand.z + 0.2);
        }
        p.elapsed = cast_time + 0.14;
        const held = p.arm(-1);
        try std.testing.expect(p.castingFinger(held, 0)[3].y < held.hand.y - 0.14);
    }
}

test "fire imp sweeps both claws out of the stream before exhaling" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var p = Pose{ .pos = v(0, 0, 0), .face = front, .clock = 0, .idle = 0, .move = .breath, .elapsed = inhale };
    while (p.elapsed < inhale + exhale) : (p.elapsed += tick) {
        p.clock += tick;
        const frame = p.bodyFrame();
        const mouth = frame.nested(p.head()).point(lip);
        const body = (Figure{ .map = .{ .frame = frame, .facet_contrast = 0.92 }, .mesh = mesh.start(), .flash = false, .fitting = p.fitting }).painted(.imp_skin);
        arms(body, p);
        for (mesh.vertices.items) |vertex| try std.testing.expect(vertex.p.z < mouth.z - 0.09);
        for (sides) |s| try std.testing.expect(p.arm(s).hand.x * s > 0.6);
        try std.testing.expectEqual(0, p.fireScale());
    }
}

test "fire imp elbows follow both hands without popping through strikes and recovery" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]?Move{ null, .claw, .breath, .throw, .retreat }) |move| {
        var pose = Pose{ .pos = v(0, 0, 0), .face = front, .clock = 0, .move = move, .idle = if (move == null) 1 else 0 };
        var distance = [_]f32{ 0, 0 };
        for (0..if (move == null) @as(usize, 792) else 440) |i| {
            const previous = pose;
            pose.clock += tick;
            pose.elapsed += tick;
            for (sides, 0..) |s, j| {
                const before = previous.arm(s);
                const after = pose.arm(s);
                const travel = before.elbow.distance(after.elbow);
                const length = Pose.Arm.length(s);
                try std.testing.expectApproxEqAbs(0.48 * length, after.shoulder.distance(after.elbow), 0.001);
                try std.testing.expectApproxEqAbs(0.52 * length, after.hand.distance(after.elbow), 0.001);
                try std.testing.expect(travel < 0.105);
                try std.testing.expect(before.hand.distance(after.hand) < 0.105);
                distance[j] += travel;
            }
            if (i % 4 == 0) {
                dress(pose, false, &mesh);
                for (mesh.vertices.items) |vertex| try std.testing.expect(pose.bounds().contains(vertex.p));
            }
        }
        for (distance) |d| try std.testing.expect(d > 0.5);
    }
}

test "fire imp planted foot holds through a wide step and the other clears the ground" {
    var p = Pose{ .pos = v(0, 0, 0), .face = front, .clock = 0, .pace = 1, .idle = 0 };
    const plant = p.frame().point(p.ankleAt(1));
    for (0..30) |i| {
        const u = @as(f32, @floatFromInt(i)) / 30;
        p.pos.z = step_length * u;
        p.stride = std.math.pi * u;
        try std.testing.expect(p.frame().point(p.ankleAt(1)).distance(plant) < 0.0001);
        if (i == 15) {
            try std.testing.expect(p.ankleAt(-1).y > 0.2);
            try std.testing.expect(p.ankleAt(1).x - p.ankleAt(-1).x > 0.54);
        }
    }
}
