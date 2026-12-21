const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const foes = @import("foe.zig");
const bloat_model = @import("bloat.zig");
const sporeling = @import("sporeling.zig");
const imp = @import("fire_imp.zig");
const warrior = @import("skeleton_warrior.zig");
const golem_model = @import("golem.zig");
const slime_model = @import("slime.zig");
const time = @import("sim_time.zig");

const V = @import("raylib").Vector3;
const v = V.init;
const Foe = foes.Foe;
const max_blows = foes.max_blows;
const cruise_height = foes.cruise_height;
const spine_blow = foes.spine_blow;
const spitter_turn_rate = foes.spitter_turn_rate;
const golemFlight = foes.golemFlight;
const tick = time.tick;
const countDown = time.countDown;
const faceToward = calc.faceToward;
const turnToward = calc.turnToward;
const offset = calc.offsetXZ;
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const sameLevel = combat.sameLevel;
const clearTorso = combat.clearTorso;
const torsoStrike = combat.torsoStrike;

pub const Prey = struct {
    pos: V,
    radius: f32,
    vulnerable: bool,
    silk: enum { clear, falling, held } = .clear,

    pub fn touchedBy(prey: Prey, from: V, to: V, radius: f32) bool {
        const bounds = [2]f32{ prey.pos.y - radius, prey.pos.y + combat.hero_height + radius };
        return combat.sweptContact(from, to, prey.pos, bounds, radius + prey.radius, 0) != null;
    }
};

test "swept attacks reach the hero only where height and radius overlap" {
    const prey = Prey{ .pos = v(0, 0, 0), .radius = 0.3, .vulnerable = true };
    const high = v(0, combat.hero_height + 1, 0);
    const low = v(0, 1, 0);
    try std.testing.expect(prey.touchedBy(high, low, 0.1));
    try std.testing.expect(prey.touchedBy(low, high, 0.1));
    try std.testing.expect(!prey.touchedBy(high, v(0, combat.hero_height + 0.2, 0), 0.1));
    try std.testing.expect(!prey.touchedBy(high, v(1, 1, 0), 0.1));
    try std.testing.expect(!prey.touchedBy(v(0.41, 1, 0), v(0.41, 0, 0), 0.1));
}

pub const Hit = struct {
    damage: u8,
    away: V,
    crushing: bool,
    afflictions: foes.Afflictions = .{},
    delivery: enum { impact, swarm } = .impact,
};
pub const Tremor = struct { at: V, strength: f32, duration: f32 = combat.quake_during };
pub const Strike = struct { hit: ?Hit = null, tremor: ?Tremor = null };

pub const pib_trip_stun: f32 = 0.25;

pub const aggro_range: f32 = 4.85;
const asleep_range_scale: f32 = 0.32;
pub const leash_radius: f32 = 18;
pub const leash_grace: f32 = 2;
pub const return_timeout: f32 = 20;

pub const Wander = struct {
    pub const radius = 1.25;
    const pause = [2]f32{ 2.5, 6.5 };
    pub const speed_scale = 0.46;
    const turn_rate = 3.6;

    goal: ?V = null,
    wait: f32 = 0,
    cycle: u32 = 0,

    pub fn active(w: *const Wander) bool {
        return w.goal != null and w.wait == 0;
    }

    fn plan(w: *Wander, home: V, pos: V) void {
        var prng = std.Random.DefaultPrng.init(std.hash.Wyhash.hash(w.cycle, std.mem.asBytes(&home)));
        w.cycle +%= 1;
        const random = prng.random();
        w.wait = calc.pick(random, pause);
        const angle = calc.between(random, 0, std.math.tau);
        const dir = v(@cos(angle), 0, @sin(angle));
        const reach = calc.between(random, 0.48, radius);
        const target = offset(home, dir, reach);
        w.goal = if (distXZ(pos, target) < 0.45) offset(home, dir, -reach) else target;
    }
};

pub fn displace(p: V, dir: V, amount: f32, flying: bool, area: *arena.Arena) V {
    if (!flying) return area.moveAlong(p, dir, amount);
    return glide(p, dir, amount, p.y, area);
}

fn glide(p: V, dir: V, amount: f32, altitude: f32, area: *arena.Arena) V {
    const next = offset(p, dir, amount);
    return if (area.floorClearance(next) >= arena.actor_radius and area.flightFloor(next) <= altitude) next else p;
}

pub fn updateSleep(f: *Foe, night: bool) bool {
    if (f.kind != .pib and f.kind != .spine_spitter) return false;
    const asleep = night and f.state == .idle and f.climb == null and f.fall == 0;
    if (asleep) f.wander.goal = null;
    f.sleep_weight = calc.approach(f.sleep_weight, if (asleep) 1 else 0, 5 * tick, 1.5 * tick);
    return asleep;
}

pub fn wanderStep(f: *Foe, area: *arena.Arena) ?V {
    if (f.ai != .idle_junkyard_dog or f.fall != 0 or f.heal_charge > 0) return null;
    const w = &f.wander;
    if (w.goal == null) w.plan(f.home, f.pos);
    countDown(&w.wait);
    if (w.wait > 0) return null;
    const goal = w.goal.?;
    const left = distXZ(f.pos, goal);
    if (left < 0.02) {
        w.goal = null;
        return null;
    }
    const t = f.tune();
    const dir = faceToward(f.pos, goal, f.face);
    f.face = turnToward(f.face, dir, Wander.turn_rate * tick);
    if (dot(f.face, dir) < 0.98) return null;
    const drive = if (t.hops) f.hopDrive() else 1;
    const step = @min(left, t.speed * Wander.speed_scale * drive * tick);
    const next = if (t.sac)
        glide(f.pos, dir, step, @max(f.pos.y, area.groundMap().top(f.pos.x, f.pos.z)), area)
    else
        area.moveAlong(f.pos, dir, step);
    if (distXZ(next, goal) > left - step * 0.5 or distXZ(next, f.home) > Wander.radius or
        @abs(area.walkingHeight(next) - f.home.y) > arena.touch_eps)
    {
        w.goal = null;
        return null;
    }
    return next;
}

pub const Regal = struct {
    const spacing = 3.5;
    const heal_radius = 4.5;
    pub const heal_amount: u8 = 6;
    pub const windup: f32 = 0.85;
    const cooldown: f32 = 5;
    pub const afterglow: f32 = 0.66;
};

pub fn tickCooldowns(f: *Foe) void {
    countDown(&f.dash_cooldown);
    for (&f.recharge) |*wait| countDown(wait);
    f.settleStun();
    if (f.kind == .regal_slime) countDown(&f.heal_wait);
}

pub fn updateHealingGlow(f: *Foe) void {
    if (f.state != .idle and f.state != .chase) f.heal_charge = 0;
    const charge = calc.ramp(f.heal_charge, 0, Regal.windup);
    const pulse = calc.ramp(f.heal_wait, Regal.cooldown - Regal.afterglow, Regal.cooldown);
    f.heal_glow = calc.approach(f.heal_glow, @max(charge, pulse), 6 * tick, 5 * tick);
}

// Whether the hero has stayed beyond the leash past its grace.
pub fn tallyOutside(f: *Foe, outside: bool) bool {
    f.outside_time = if (outside) f.outside_time + tick else 0;
    return f.outside_time >= leash_grace;
}

pub fn trackLeash(f: *Foe, hero: V) bool {
    const outside = distXZ(hero, f.home) > leash_radius;
    const settled = f.state == .idle or f.state == .returning;
    const past_grace = if (outside and settled) f.outside_time >= leash_grace else tallyOutside(f, outside);
    if (f.state == .chase and f.return_left == 0 and past_grace) {
        f.headHome();
        f.return_left = return_timeout;
    }
    return outside;
}

pub fn climb(f: *Foe, area: *arena.Arena) bool {
    if (f.climb) |*ladder| {
        if (area.climbStep(ladder, &f.pos, &f.face, tick)) f.climb = null;
        f.stride += tick * f.tune().cadence;
        return true;
    }
    return false;
}

pub fn acquireTarget(f: *Foe, hero: V, distance: f32, outside: bool, asleep: bool, area: *arena.Arena) bool {
    if (f.ai == .idle_neutral) return false;
    if ((f.state == .idle and !outside) or
        (f.return_left > 0 and (f.state == .returning or f.state == .chase)))
    {
        const range = f.tune().aggro;
        const spotted = distance < if (asleep) range * asleep_range_scale else range;
        const sees_hero = spotted and
            (if (f.tune().sac) clearTorso(f.pos, hero, area) else area.sight().sightCoverage(f.pos, hero) > 0);
        if (sees_hero and f.state != .chase) {
            f.wander.goal = null;
            f.state = .chase;
            f.pursuit = .{};
            return true;
        }
        if (!sees_hero and f.state == .chase) f.headHome();
    }
    return false;
}

pub fn pursuitGoal(f: *Foe, hero: V) ?V {
    const returning = f.state == .returning;
    const goal = if (returning) f.home else hero;
    if (returning) {
        countDown(&f.return_left);
        const arrived = distXZ(f.pos, goal) < 0.6 and (f.tune().sac or sameLevel(f.pos, goal));
        const hopper = f.tune().hop_strides;
        if (arrived and hopper and f.stride > 0 and f.return_left > 0) return goal;
        if (arrived or f.return_left == 0) {
            if (hopper) {
                f.stride = 0;
                f.hop_height = 0;
            }
            if (!arrived) f.home = if (f.tune().sac) v(f.pos.x, f.home.y, f.pos.z) else f.pos;
            f.restartPursuit(.idle);
            return null;
        }
    }
    return goal;
}

pub fn sporelingStep(f: *Foe, goal: V, area: *arena.Arena, effects: *fx.Effects) void {
    if (f.stride == 0) {
        const distance = distXZ(f.pos, goal);
        const chasing = f.state == .chase;
        f.face = faceToward(f.pos, goal, f.face);
        if (chasing and distance <= f.blowFor(sporeling.Move, .leap).trigger and sameLevel(f.pos, goal) and clearTorso(f.pos, goal, area)) {
            const close = distance <= f.blowFor(sporeling.Move, .bonk).trigger;
            if (close and f.ready(sporeling.Move, .bonk)) return f.windUpMove(sporeling.Move, .bonk);
            if (f.ready(sporeling.Move, .leap)) {
                f.leap_distance = @max(0.8, distance);
                return f.windUpMove(sporeling.Move, .leap);
            }
            if (close) return;
        }
        const target = if (f.state == .idle) goal else area.pursuitTarget(f.pos, goal, false, &f.pursuit);
        f.face = faceToward(f.pos, target, f.face);
        f.leap_distance = @min(sporeling.hop_reach, distXZ(f.pos, target));
    }
    const before = calc.ramp(f.stride - sporeling.coil, 0, sporeling.hop_flight);
    f.stride += tick;
    const t = calc.ramp(f.stride - sporeling.coil, 0, sporeling.hop_flight);
    f.hop_height = @max(0, sporeling.hop_apex * calc.arch(t));
    if (t > before) {
        const next = area.moveAlong(f.pos, f.face, f.leap_distance * (t - before));
        if (f.state != .idle or (@abs(area.walkingHeight(next) - f.home.y) <= arena.touch_eps and distXZ(next, f.home) <= Wander.radius)) f.pos = next;
        if (t == 1) effects.burst(.dust, f.pos, f.face, 4, 0.32);
    }
    if (f.stride >= sporeling.hop_time) {
        f.stride = 0;
        f.wander.goal = null;
    }
}

pub fn fling(f: *Foe, area: *arena.Arena, random: std.Random, effects: *fx.Effects) bool {
    const before = f.timer;
    countDown(&f.timer);
    if (f.timer >= sporeling.flight) {
        if (f.timer < sporeling.flight + 0.3 * sporeling.gather and effects.random().float(f32) < 9 * tick)
            effects.burst(.violet_spore, f.pos, f.face, 1, 0.24);
        return false;
    }
    const b = f.attack();
    if (before >= sporeling.flight and random.float(f32) < 0.28) {
        f.state = .fallen;
        f.timer = sporeling.trip_time;
        f.wait(sporeling.Move, .leap).* = sporeling.trip_time + b.cooldown * 0.55 * calc.between(random, 0.9, 1.2);
        return false;
    }
    const step = (@min(before, sporeling.flight) - f.timer) / sporeling.flight;
    f.pos = area.moveAlong(f.pos, f.face, f.leap_distance * step);
    f.hop_height = sporeling.leapHeight(f.timer);
    if (f.timer > 0) {
        if (effects.random().float(f32) < 26 * tick) effects.burst(.violet_spore, f.pos.add(v(0, f.hop_height, 0)), f.face, 1, 0.24);
        return false;
    }
    f.pos = area.walkingPoint(f.pos);
    f.fall = 0;
    f.finishWindup();
    f.wait(sporeling.Move, .leap).* = b.cooldown * calc.pick(random, sporeling.cooldown_scale) - b.tell;
    effects.burst(.violet_spore, f.pos, v(0, 0, 0), 24, 1.6);
    if (!fx.splashAt(effects, f.pos, area, 14, 1)) effects.burst(.dust, f.pos, f.face, 14, 0.66);
    return true;
}

pub fn groundChase(f: *Foe, goal: V, hero: V, distance: f32, area: *arena.Arena, random: std.Random, effects: *fx.Effects, clock: f32) void {
    const t = f.tune();
    const facing = faceToward(f.pos, goal, f.face);
    if (t.turn_rate == null) f.face = facing;
    const level = f.state != .returning and sameLevel(f.pos, hero);
    const lunge = if (t.dash) |dash| level and f.dash_cooldown == 0 and distance >= dash.min_range and distance <= dash.max_range else false;
    if (lunge and clearTorso(f.pos, hero, area)) {
        const dash = t.dash.?;
        f.state = .crouch;
        f.timer = dash.tell;
        f.dash_cooldown = dash.cooldown;
        if (dash.finish == .follow_up) f.blow = dash.finish.follow_up;
    } else if (if (level and !lunge and (!t.squares_up or dot(f.face, facing) > 0.96)) chooseBlow(f, hero, distance, area, random) else null) |i| {
        if (t.squares_up) f.face = turnToward(f.face, facing, t.turn_rate.? * tick);
        f.windUp(i);
        if (f.attack().zone == .spine) aimSpine(f, hero, clock);
    } else {
        const target = area.pursuitTarget(f.pos, goal, t.ladders, &f.pursuit);
        const heading = faceToward(f.pos, target, f.face);
        f.face = if (t.turn_rate) |rate| turnToward(f.face, heading, rate * tick) else heading;
        const pace = if (t.turn_rate != null) calc.ease(dot(f.face, heading), 0.50, 0.98) else if (t.hops) f.hopDrive() else 1;
        const before = f.pos;
        f.pos = area.moveAlong(f.pos, heading, @min(t.speed * pace * tick, distXZ(f.pos, target)));
        const traveled = distXZ(before, f.pos);
        if (f.family() == .golem and f.dripDue(traveled)) {
            const fist = golem_model.of(f.*, clock).worldFist();
            effects.drip(fist, -golem_model.drip_drop, t.fluid);
            f.drip_distance = calc.between(effects.random(), 0.78, 1.43);
        }
        if (t.ladders and f.fall == 0) f.climb = area.ladderStart(f.pos, f.face);
        f.stride += t.cadence * (if (t.stride_by_travel) traveled / t.speed else tick);
    }
}

pub fn advanceCrouch(f: *Foe, hero: V, dash: foes.Dash) void {
    f.face = faceToward(f.pos, hero, f.face);
    f.timer -= tick;
    if (f.timer <= 0) {
        f.state = .dash;
        f.timer = dash.duration;
    }
}

pub fn advanceDash(f: *Foe, dash: foes.Dash, hero: V, vulnerable: bool, area: *arena.Arena, random: std.Random, effects: *fx.Effects) ?u8 {
    const before = f.pos;
    f.pos = area.moveAlong(f.pos, f.face, dash.speed * tick);
    f.stride += tick * 2.2 * f.tune().cadence;
    f.timer -= tick;
    const stalled = distXZ(before, f.pos) < 0.3 * dash.speed * tick;
    if (dash.finish == .follow_up) {
        const blow = f.attack();
        if (torsoStrike(f.pos, f.face, hero, blow.trigger, blow.zone.arc, area)) {
            f.windUp(f.blow);
        } else if (f.timer <= 0 or stalled) {
            endDash(f, .recover, dash.skid_time);
        }
        return null;
    }
    const charge = dash.finish.charge;
    if (torsoStrike(f.pos, f.face, hero, charge.contact, 0.2, area) and vulnerable) {
        endDash(f, .recover, f.attack().recover);
        return charge.damage;
    }
    if (f.timer > 0 and !stalled) return null;
    const trips = random.float(f32) < charge.trip_chance;
    endDash(f, if (trips) .fallen else .recover, if (trips) charge.fallen_time else dash.skid_time);
    f.velocity = offset(v(0, 0, 0), f.face, if (trips) 2.2 else 1.4);
    if (trips) {
        f.daze(pib_trip_stun);
        effects.burst(.dust, f.pos, f.face, 10, 0.6);
    }
    return null;
}

fn endDash(f: *Foe, state: foes.FoeState, timer: f32) void {
    f.state = state;
    f.dash_recovery = state == .recover;
    f.timer = timer;
}

pub fn advanceWindup(f: *Foe, hero: V, before: f32, clock: f32, area: *arena.Arena) void {
    const golem = f.golemBlow();
    if (f.attack().zone == .spine and before < foes.spine_aim_lock) aimSpine(f, hero, clock);
    if (golem) |blow| {
        if (golemFlight(blow, before) == 0) f.turnTo(hero, 2.8);
    }
    f.timer -= tick;
    if (golem) |blow| {
        const step = golemFlight(blow, f.attackProgress()) - golemFlight(blow, before);
        if (step > 0) f.pos = area.moveAlong(f.pos, f.face, step * blow.move().leap);
    }
}

fn aimSpine(f: *Foe, hero: V, clock: f32) void {
    f.turnTo(hero, spitter_turn_rate);
    const muzzle = f.spitterPose(clock).releaseMuzzle();
    const distance = dot(f.face, hero.subtract(muzzle));
    f.spine_pitch = std.math.atan2(hero.y + combat.torso_y - muzzle.y, @max(0.3, distance));
}

fn blowAvailable(f: *const Foe, index: u8, distance: f32, area: *arena.Arena) bool {
    return switch (f.family()) {
        .skeleton_warrior => warrior.available(f, foes.blowOf(warrior.Move, index), distance),
        .fire_imp => imp.available(f, foes.blowOf(imp.Move, index), distance, area),
        else => true,
    };
}

fn chooseBlow(f: *const Foe, hero: V, distance: f32, area: *arena.Arena, random: std.Random) ?u8 {
    const t = f.tune();
    const follow_up: ?usize = if (t.dash) |dash| switch (dash.finish) {
        .charge => null,
        .follow_up => |i| i,
    } else null;
    var ready: [max_blows]u8 = undefined;
    var count: usize = 0;
    for (t.blows, f.recharge[0..t.blows.len], 0..) |b, wait, i| {
        if (i == follow_up or distance > b.trigger or distance < b.near or wait > 0) continue;
        if (!blowAvailable(f, @intCast(i), distance, area)) continue;
        ready[count] = @intCast(i);
        count += 1;
    }
    if (count == 0 or !clearTorso(f.pos, hero, area)) return null;
    return if (count == 1) ready[0] else ready[random.uintLessThan(usize, count)];
}

pub fn flyBloat(f: *Foe, goal: V, hero: V, area: *arena.Arena, random: std.Random, effects: *fx.Effects) void {
    const distance = distXZ(f.pos, goal);
    const t = f.tune();
    f.face = faceToward(f.pos, goal, f.face);
    countDown(&f.flight_choice);
    if (f.state == .chase and distance < 3 and f.flight_choice == 0) {
        f.flight_lift = if (f.flight_lift == 0 and random.float(f32) < 0.35) calc.between(random, 2.2, 3.7) else 0;
        f.flight_choice = if (f.flight_lift > 0) 1.8 else 3;
    }
    const approach = calc.ease(distance, 1.5, 3.5);
    const cruise = @max(f.home.y, goal.y) + cruise_height;
    const desired = if (f.state == .returning) cruise else std.math.lerp(goal.y, cruise, approach) + f.flight_lift;
    const next = offset(f.pos, f.face, @min(distance, t.speed * tick));
    const ahead = area.flightFloor(next);
    const nose = offset(f.pos, f.face, @min(distance, arena.actor_radius));
    const altitude = @max(desired, ahead, area.rise(nose.x, nose.z));
    f.pos.y = calc.approach(f.pos.y, altitude, 1.5 * tick, 2.4 * tick);
    const before = f.pos;
    if (f.pos.y >= ahead and area.floorClearance(next) >= arena.actor_radius) {
        f.pos.x = next.x;
        f.pos.z = next.z;
    }
    f.stride += tick * t.cadence;
    if (f.state == .chase and f.flight_lift == 0 and sameLevel(f.pos, goal)) if (chooseBlow(f, hero, distance, area, random)) |i| f.windUp(i);
    if (f.dripDue(distXZ(before, f.pos))) {
        effects.drip(offset(f.pos, f.face, -bloat_model.drip_back), bloat_model.drip_height, t.fluid);
        const gap = effects.random().float(f32);
        f.drip_distance = 0.25 + 1.5 * gap * gap;
    }
}

fn woundedSlime(target: *const Foe) bool {
    return target.hp > 0 and target.hp < target.max_hp and target.family() == .slime;
}

pub const Peers = struct {
    slots: []Foe,
    live_end: ?usize = null,
    wounded_end: ?usize = null,

    pub fn invalidate(p: *Peers) void {
        p.* = .{ .slots = p.slots };
    }

    pub fn occupied(p: *Peers) []Foe {
        if (p.live_end == null) {
            var n = p.slots.len;
            while (n > 0 and p.slots[n - 1].hp == 0) n -= 1;
            p.live_end = n;
        }
        return p.slots[0..p.live_end.?];
    }

    fn candidates(p: *Peers) []Foe {
        if (p.wounded_end == null) {
            var n = p.occupied().len;
            while (n > 0 and !woundedSlime(&p.slots[n - 1])) n -= 1;
            p.wounded_end = n;
        }
        return p.slots[0..p.wounded_end.?];
    }
};

test "healing stops at the last wound without hiding later peers from wandering" {
    var slots = [_]Foe{Foe.spawn(.slime, v(0, 0, 0))} ** 4;
    slots[0].hp -= 1;
    slots[1].hp = 0;
    slots[3].hp = 0;
    var peers = Peers{ .slots = &slots };
    try std.testing.expectEqual(@as(usize, 1), peers.candidates().len);
    try std.testing.expectEqual(@as(usize, 3), peers.occupied().len);
    slots[3] = slots[0];
    peers.invalidate();
    try std.testing.expectEqual(slots.len, peers.candidates().len);
}

fn healableSlime(source: *const Foe, target: *const Foe, area: *arena.Arena) bool {
    if (!woundedSlime(target)) return false;
    return source == target or combat.radialReach(source.pos, target.pos, Regal.heal_radius, area);
}

fn regalHeal(f: *Foe, peers: *Peers, area: *arena.Arena) void {
    if (f.heal_wait > 0 or f.flash > 0 or f.fall > 0) {
        f.heal_charge = 0;
        return;
    }
    if (f.heal_charge == 0 and f.hp == f.max_hp) {
        for (peers.candidates()) |*target| {
            if (healableSlime(f, target, area)) break;
        } else return;
    }
    f.heal_charge += tick;
    if (f.heal_charge < Regal.windup) return;
    f.heal_charge = 0;
    f.heal_wait = Regal.cooldown;
    for (peers.candidates()) |*target| {
        if (!healableSlime(f, target, area)) continue;
        target.hp = @min(target.max_hp, target.hp +| Regal.heal_amount);
        target.heal_motes = slime_model.heal_mote_time;
    }
}

pub fn regalStep(f: *Foe, hero: V, distance: f32, peers: *Peers, area: *arena.Arena, random: std.Random) void {
    if (f.state == .chase and distance < Regal.spacing and sameLevel(f.pos, hero) and clearTorso(f.pos, hero, area)) {
        f.face = faceToward(f.pos, hero, f.face);
        const away = f.face.negate();
        const t = f.tune();
        const step = t.speed * f.hopDrive() * tick;
        for ([_]f32{ 0, std.math.pi / 4.0, -std.math.pi / 4.0 }) |turn| {
            const dir = calc.Rotation.of(turn).yaw(away);
            const next = area.move(f.pos, offset(f.pos, dir, step));
            if (distXZ(next, hero) < distance + step * 0.25 or distXZ(next, f.home) > leash_radius) continue;
            f.heal_charge = 0;
            f.pos = next;
            f.stride += t.cadence * tick;
            return;
        }
        if (distance <= f.attack().trigger) {
            f.heal_charge = 0;
            if (chooseBlow(f, hero, distance, area, random)) |i| f.windUp(i);
            return;
        }
    }
    regalHeal(f, peers, area);
}
