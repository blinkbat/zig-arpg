const std = @import("std");
const arena = @import("arena.zig");
const bandit = @import("bandit.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foe_ai = @import("foe_ai.zig");
const foes = @import("foe.zig");
const fx = @import("fx.zig");
const game_attack = @import("game_attack.zig");
const hero_action = @import("hero_action.zig");
const props = @import("game_props.zig");
const Flight = @import("projectile.zig").Flight;
const time = @import("sim_time.zig");

const V = @import("raylib").Vector3;
const Breed = bandit.Breed;
const Foe = foes.Foe;
const LordMove = bandit.LordMove;
const KnifeMove = bandit.KnifeMove;
const Motion = bandit.Motion;
const tick = time.tick;
const countDown = time.countDown;
const distXZ = calc.distXZ;

// Extra ground beyond a weapon's reach that still counts as danger.
pub const wary: f32 = 0.35;
const reflex: f32 = 0.10;
const foresight: f32 = 0.34;
const chain_from: f32 = 0.42;

const Temper = struct {
    roll_wait: f32,
    pause: [2]f32,
    // Distance to hold while waiting for an opening.
    hold: f32,
    guard_speed: f32,
    // Turn off the line of danger, in radians, and how much the bandit likes it.
    dodges: []const [2]f32,
};

fn temper(breed: Breed) Temper {
    const flank = std.math.pi / 2.0;
    const size = bandit.physique(breed).scale;
    return switch (breed) {
        .bandit_lord => .{ .roll_wait = 7, .pause = .{ 0.25, 0.75 }, .hold = 2.25 * size, .guard_speed = 2.0, .dodges = &.{ .{ flank, 1 }, .{ -flank, 1 }, .{ 0.8, 0.8 }, .{ -0.8, 0.8 }, .{ 0, 0.5 } } },
        .bandit_cutthroat => .{ .roll_wait = 3.5, .pause = .{ 0.2, 0.55 }, .hold = 2.55 * size, .guard_speed = 2.9, .dodges = &.{ .{ flank, 1 }, .{ -flank, 1 }, .{ 2.1, 0.85 }, .{ -2.1, 0.85 }, .{ 0.8, 0.8 }, .{ -0.8, 0.8 }, .{ 0, 0.5 } } },
        .bandit_crossbowman => .{ .roll_wait = 5, .pause = .{ 0.15, 0.5 }, .hold = 6.6, .guard_speed = 2.3, .dodges = &.{ .{ 0, 1 }, .{ 0.8, 1 }, .{ -0.8, 1 }, .{ flank, 0.7 }, .{ -flank, 0.7 } } },
    };
}

const close_quarters: f32 = 4.2;
const safe_distance: f32 = 6.5;
const far_shot: f32 = 8.6;
const cornered: f32 = 2.2;

pub const Outcome = struct {
    strike: foe_ai.Strike = .{},
    bolt: ?Flight = null,
    crack: ?V = null,
};

pub fn breakOff(f: *Foe) void {
    if (f.state == .windup) f.cutShort(f.blow, f.attack().cooldown);
    const m = if (f.bandit_motion) |*own| own else return;
    m.alarm = 0;
    m.fleeing = false;
}

pub fn incoming(f: *const Foe, flight: *const Flight, speed: f32) bool {
    if (flight.stopped != null) return false;
    const away = f.pos.subtract(flight.tip);
    const heading = flight.headingXZ();
    const ahead = calc.dotXZ(away, heading);
    if (ahead <= 0 or ahead > speed * foresight) return false;
    return @abs(calc.dotXZ(away, calc.rightXZ(heading))) < f.girth() + wary;
}

pub fn evade(f: *Foe, hero: V, danger: ?V, area: *arena.Arena, random: std.Random, effects: *fx.Effects) bool {
    const m = if (f.bandit_motion) |*own| own else return false;
    const nature = temper(Breed.of(f.kind).?);
    if (m.roll != null and !f.state.disrupted()) {
        tumble(f, m, hero, area, effects);
        return true;
    }
    countDown(&m.roll_wait);
    if (f.state != .chase) {
        m.alarm = 0;
        return false;
    }
    countDown(&m.pause);
    const heading = danger orelse {
        m.alarm = 0;
        return false;
    };
    m.alarm += tick;
    if (m.alarm < reflex or m.roll_wait > 0) return false;
    const dir = clearest(f, nature.dodges, heading, area, random) orelse return false;
    startRoll(m, nature, dir);
    tumble(f, m, hero, area, effects);
    return true;
}

fn startRoll(m: *Motion, nature: Temper, dir: V) void {
    m.roll = .{ .dir = dir };
    m.roll_wait = nature.roll_wait;
    m.alarm = 0;
    m.pause = 0;
}

fn clearest(f: *const Foe, dodges: []const [2]f32, heading: V, area: *arena.Arena, random: std.Random) ?V {
    const probe: f32 = 2.6;
    var best: f32 = 1.1;
    var found: ?V = null;
    for (dodges) |dodge| {
        const dir = calc.Rotation.of(dodge[0]).yaw(heading);
        const room = distXZ(f.pos, area.moveAlong(f.pos, dir, probe));
        const score = room * dodge[1] * calc.between(random, 0.88, 1.12);
        if (room < 1.1 or score <= best) continue;
        best = score;
        found = dir;
    }
    return found;
}

fn tumble(f: *Foe, m: *Motion, hero: V, area: *arena.Arena, effects: *fx.Effects) void {
    const roll = &m.roll.?;
    const before = roll.progress();
    roll.age += tick;
    const progress = roll.progress();
    game_attack.rollScuffs(before, progress, f.pos, roll.dir, effects, area);
    const speed = std.math.lerp(hero_action.roll_speed, f.tune().speed, hero_action.rollExit(progress));
    const to = area.moveAlong(f.pos, roll.dir, speed * tick);
    if (progress < hero_action.roll_recovery_start) props.charge(effects, area, f.pos, to, f.girth());
    f.pos = to;
    f.turnTo(hero, 9);
    if (progress >= 1) m.roll = null;
}

pub fn pursue(f: *Foe, goal: V, hero: V, distance: f32, area: *arena.Arena, random: std.Random) void {
    const m = if (f.bandit_motion) |*own| own else return;
    const breed = Breed.of(f.kind).?;
    const build = bandit.physique(breed);
    if (f.state != .chase) return travel(f, goal, if (f.state == .fleeing) build.sprint else 0.7 * build.jog, area);
    const facing_off = combat.sameLevel(f.pos, hero) and area.clearWalk(f.pos, hero) and combat.clearTorso(f.pos, hero, area);
    if (!facing_off) {
        m.fleeing = false;
        return travel(f, goal, if (distance > safe_distance) build.sprint else build.jog, area);
    }
    if (breed == .bandit_crossbowman) return skirmish(f, m, hero, distance, area, random);
    const nature = temper(breed);
    if (m.pause == 0) {
        const ready = foe_ai.readyBlowsWithClearSight(f, distance, area);
        if (ready.len == 0) return travel(f, hero, if (distance > 1.35 * nature.hold) build.sprint else build.jog, area);
        if (!f.squaredUp(f.steerToward(hero))) return;
        return f.windUp(ready.get(random.uintLessThan(usize, ready.len)));
    }
    circle(f, m, hero, distance, nature.hold, nature.guard_speed, area, random);
}

fn skirmish(f: *Foe, m: *Motion, hero: V, distance: f32, area: *arena.Arena, random: std.Random) void {
    const build = bandit.physique(.bandit_crossbowman);
    const nature = temper(.bandit_crossbowman);
    if (distance < close_quarters) m.fleeing = true;
    if (distance > safe_distance) m.fleeing = false;
    if (m.fleeing) {
        if (distance < cornered and m.roll_wait == 0) if (clearest(f, nature.dodges, calc.faceToward(hero, f.pos, f.face), area, random)) |dir| {
            f.face = calc.faceToward(f.pos, hero, f.face);
            return startRoll(m, nature, dir);
        };
        if (foe_ai.escape(f, hero, area)) |spot| return travel(f, spot, build.sprint, area);
        m.fleeing = false;
    }
    if (m.pause == 0) {
        const ready = foe_ai.readyBlowsWithClearSight(f, distance, area);
        if (std.mem.indexOfScalar(u8, ready.constSlice(), foes.blowIndex(bandit.BowMove, .shoot)) != null) {
            if (!f.squaredUp(f.steerToward(hero))) return;
            return f.windUpMove(bandit.BowMove, .shoot);
        }
    }
    if (distance > far_shot) return travel(f, hero, build.jog, area);
    circle(f, m, hero, distance, nature.hold, nature.guard_speed, area, random);
}

fn travel(f: *Foe, goal: V, speed: f32, area: *arena.Arena) void {
    const target = area.pursuitTarget(f.pos, goal, false, &f.pursuit);
    const heading = f.steerToward(foe_ai.outlook(f, target, goal));
    const pace = calc.ease(calc.dotXZ(f.face, heading), 0.2, 0.9);
    f.pos = area.moveAlong(f.pos, heading, @min(speed * pace * tick, distXZ(f.pos, target)));
}

fn circle(f: *Foe, m: *Motion, hero: V, distance: f32, hold: f32, speed: f32, area: *arena.Arena, random: std.Random) void {
    countDown(&m.circle_time);
    if (m.circle_time == 0) {
        m.circle_time = calc.between(random, 1.1, 2.6);
        if (random.float(f32) < 0.4) m.circle = -m.circle;
    }
    const toward = f.steerToward(hero);
    const draw = std.math.clamp(distance - hold, -1, 1);
    const dir = calc.rightXZ(toward).scale(m.circle).add(toward.scale(1.4 * draw)).normalize();
    const next = area.moveAlong(f.pos, dir, speed * tick);
    if (distXZ(next, f.pos) < 0.4 * speed * tick) {
        m.circle = -m.circle;
        m.circle_time = 1;
    }
    f.pos = next;
}

pub fn strike(f: *Foe, prey: foe_ai.Prey, clock: f32, area: *arena.Arena, effects: *fx.Effects, random: std.Random) Outcome {
    if (f.bandit_motion == null) f.initMotion(area);
    const m = &f.bandit_motion.?;
    const breed = Breed.of(f.kind).?;
    if (f.timer - tick <= 0) {
        const pause = temper(breed).pause;
        m.pause = calc.between(random, pause[0], pause[1]);
        m.chain = random.float(f32) < 0.65;
    }
    return switch (breed) {
        .bandit_lord => cleave(f, prey, clock, area, effects),
        .bandit_cutthroat => .{ .strike = .{ .hit = swing(f, f.currentMove(KnifeMove).drive(), 5.5, 0.09, prey, clock, area, effects) } },
        .bandit_crossbowman => shoot(f, m, prey, clock),
    };
}

fn cleave(f: *Foe, prey: foe_ai.Prey, clock: f32, area: *arena.Arena, effects: *fx.Effects) Outcome {
    const move = f.currentMove(LordMove);
    var out = Outcome{ .strike = .{ .hit = swing(f, move.drive(), 3.2, 0.13, prey, clock, area, effects) } };
    if (f.timer > 0 or move == .sweep) return out;
    const tip = bandit.Pose.of(f, clock).blades().get(0)[1];
    const at = area.walkingPoint(tip);
    if (!combat.clearLevelTorso(f.pos, at, area)) return out;
    const deep = move == .fissure;
    const thump = foe_ai.Dust{ .count = if (deep) 9 else 5, .splash = 1, .speed = 0.9, .size = if (deep) 1.25 else 0.95, .haze = if (deep) 4 else 1 };
    for (bandit.sides) |s| thump.kick(at, calc.rightXZ(f.face).scale(s), 1, effects, area);
    out.strike.tremor = .{ .at = at, .strength = if (deep) 0.95 else 0.4 };
    if (deep) out.crack = at;
    return out;
}

const blade_samples = 5;

fn swing(f: *Foe, drive: bandit.Drive, turn_rate: f32, thickness: f32, prey: foe_ai.Prey, clock: f32, area: *arena.Arena, effects: *fx.Effects) ?foe_ai.Hit {
    const commit = bandit.commitOf(f);
    const blow = f.attack();
    const size = bandit.physique(Breed.of(f.kind).?).scale;
    const before = f.attackProgress();
    const next = f.timer - tick;
    const after = f.attackProgressAt(next);
    const old = if (after > commit) bandit.Pose.of(f, clock).swinging(f) else null;
    if (before < commit) f.turnTo(prey.pos, turn_rate);
    const room = @max(0, distXZ(f.pos, prey.pos) - f.girth() - prey.radius);
    f.pos = area.moveAlong(f.pos, f.face, @min(room, size * drive.between(before, after)));
    f.timer = next;
    const was = old orelse return null;
    const now = bandit.Pose.of(f, clock).swinging(f);
    const radius = thickness * size;
    var caught = false;
    for (was.constSlice(), now.constSlice()) |a, b| {
        props.sweep(effects, area, f.pos, a[1], b[1], radius);
        for (0..blade_samples) |i| {
            const u = calc.number(i) / (blade_samples - 1);
            caught = caught or prey.touchedBy(a[0].lerp(a[1], u), b[0].lerp(b[1], u), radius);
        }
    }
    if (!caught or f.landed or !prey.vulnerable or !combat.torsoStrike(f.pos, f.face, prey.pos, blow.reach, blow.zone.arc, area)) return null;
    f.landed = true;
    return f.hitOf(blow, calc.faceToward(f.pos, prey.pos, f.face));
}

fn shoot(f: *Foe, m: *Motion, prey: foe_ai.Prey, clock: f32) Outcome {
    if (f.attackProgress() < bandit.commitOf(f)) {
        f.turnTo(prey.pos, 5);
        const muzzle = bandit.Pose.of(f, clock).muzzle();
        const ahead = @max(0.4, calc.dotXZ(prey.pos.subtract(muzzle), f.face));
        m.aim_pitch = calc.approach(m.aim_pitch, std.math.atan2(prey.pos.y + combat.torso_y - muzzle.y, ahead), 3 * tick, 3 * tick);
    }
    f.timer -= tick;
    if (f.timer > 0) return .{};
    const pose = bandit.Pose.of(f, clock);
    return .{ .bolt = .{ .tip = pose.muzzle(), .dir = V.init(f.face.x * @cos(m.aim_pitch), @sin(m.aim_pitch), f.face.z * @cos(m.aim_pitch)) } };
}

pub fn followUp(f: *Foe, hero: V) bool {
    const m = if (f.bandit_motion) |*own| own else return false;
    const reachable = combat.sameLevel(f.pos, hero) and calc.dotXZ(f.face, calc.faceToward(f.pos, hero, f.face)) > -0.1;
    const breed = Breed.of(f.kind).?;
    const size = bandit.physique(breed).scale;
    switch (breed) {
        .bandit_lord => {
            const next = f.currentMove(LordMove).next() orelse return false;
            if (!m.chain or !reachable or f.recoverProgress() < chain_from or distXZ(f.pos, hero) > 2.68 * size) return false;
            f.windUpMove(LordMove, next);
        },
        .bandit_cutthroat => {
            if (f.timer > 0) return false;
            const next = f.currentMove(KnifeMove).next() orelse return false;
            if (!reachable or distXZ(f.pos, hero) > 2.55 * size) return false;
            f.windUpMove(KnifeMove, next);
        },
        .bandit_crossbowman => return false,
    }
    return true;
}
