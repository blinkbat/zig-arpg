const std = @import("std");
const crowd = @import("foe_crowd.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const foes = @import("foe.zig");
const imp = @import("fire_imp.zig");
const fungal = @import("fungal_warden.zig");
const fungal_ai = @import("fungal_warden_ai.zig");
const warrior = @import("skeleton_warrior.zig");
const scavenger = @import("quayside_scavenger.zig");
const golem_model = @import("golem.zig");
const hero_action = @import("hero_action.zig");
const slime_model = @import("slime.zig");
const time = @import("sim_time.zig");

const V = @import("raylib").Vector3;
const v = V.init;
const Foe = foes.Foe;
const max_blows = foes.max_blows;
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

    pub fn touchedByRing(prey: Prey, origin: V, radius: f32, reach: f32, band: f32, area: *arena.Arena) bool {
        const edge = prey.radius + band;
        return @abs(calc.distXZ(origin, prey.pos) - radius) <= edge and combat.radialReach(origin, prey.pos, reach + edge, area);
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
    damage: u16,
    damage_type: foes.DamageType = .physical,
    chaos_percent: u8 = 0,
    away: V,
    crushing: bool,
    afflictions: foes.Afflictions = .{},
    delivery: enum { impact, swarm } = .impact,
    shove: ?foes.Shove = null,
    hurt_flash: ?f32 = null,
    dealt_by: ?foes.FoeKind = null,
};

pub fn landBlow(f: *Foe, blow: foes.Blow, prey: Prey, area: *arena.Arena) ?Hit {
    if (f.landed or !prey.vulnerable or !torsoStrike(f.pos, f.face, prey.pos, blow.reach, blow.zone.arc, area)) return null;
    f.landed = true;
    return f.hitOf(blow, calc.faceToward(f.pos, prey.pos, f.face));
}

pub const Tremor = struct { at: V, strength: f32, duration: f32 = combat.quake_during };
pub const Strike = struct { hit: ?Hit = null, tremor: ?Tremor = null, eruption: ?V = null };

pub const pib_trip_stun: f32 = 0.25;

pub const aggro_range: f32 = 4.85;
const asleep_range_scale: f32 = 0.32;

pub const Dust = struct {
    count: usize,
    splash: f32,
    speed: f32,
    size: f32,
    haze: usize = 0,
    splash_count: ?usize = null,

    pub fn kick(d: Dust, at: V, dir: V, strength: f32, effects: *fx.Effects, area: *arena.Arena) void {
        if (fx.splashAt(effects, at, area, d.splash_count orelse d.count, d.splash * strength)) return;
        effects.burstScaled(.landing_dust, at, dir, d.count, d.speed * strength, d.size * strength);
        effects.burstScaled(.dust_haze, at, dir, d.haze, d.speed * strength, d.size * strength);
    }

    pub fn ring(d: Dust, at: V, radius: f32, points: usize, strength: f32, effects: *fx.Effects, area: *arena.Arena) void {
        for (0..points) |i| {
            const dir = calc.heading(@as(f32, @floatFromInt(i)) * std.math.tau / @as(f32, @floatFromInt(points)), 0);
            const rim = area.walkingPoint(offset(at, dir, radius));
            if (combat.clearLevelTorso(at, rim, area)) d.kick(rim, dir, strength, effects, area);
        }
    }
};
pub const leash_radius: f32 = 18;
pub const leash_grace: f32 = 2;
pub const return_timeout: f32 = 20;

fn reached(f: *const Foe, target: V, radius: f32) bool {
    return distXZ(f.pos, target) < radius and (f.tune().gait == .float or sameLevel(f.pos, target));
}

pub const Lead = struct {
    at: V,
    bait: ?u32 = null,
    searched: f32 = 0,

    pub const search_time: f32 = 2.5;
    const reach: f32 = 0.6;

    pub fn reachedBy(lead: *const Lead, f: *const Foe) bool {
        return reached(f, lead.at, reach + f.girth());
    }

    fn goal(lead: *Lead, f: *Foe) ?V {
        if (!lead.reachedBy(f)) {
            if (lead.bait == null) countDown(&f.return_left);
            return if (f.return_left > 0) lead.at else null;
        }
        if (lead.bait == null) lead.searched += tick;
        if (lead.searched >= search_time) return null;
        return if (f.tune().gait == .float) v(f.pos.x, lead.at.y, f.pos.z) else f.pos;
    }
};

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
        const dir = calc.randomHeading(random);
        const reach = calc.between(random, 0.48, radius);
        const target = offset(home, dir, reach);
        w.goal = if (distXZ(pos, target) < 0.45) offset(home, dir, -reach) else target;
    }
};

pub fn displace(p: V, dir: V, amount: f32, gait: foes.Gait, area: *arena.Arena) V {
    if (gait != .float) return area.moveAlong(p, dir, amount);
    return glide(p, dir, amount, p.y, area);
}

fn glide(p: V, dir: V, amount: f32, altitude: f32, area: *arena.Arena) V {
    const next = offset(p, dir, amount);
    return if (area.floorClearance(next) >= arena.actor_radius and area.flightFloor(next) <= altitude) next else p;
}

pub fn updateSleep(f: *Foe, night: bool) bool {
    if (!f.tune().sleeps) return false;
    const asleep = night and f.state == .idle and f.climb == null and f.fall == 0;
    if (asleep) f.wander.goal = null;
    f.sleep_weight = calc.approach(f.sleep_weight, if (asleep) 1 else 0, 5 * tick, 1.5 * tick);
    return asleep;
}

fn onPatch(f: *const Foe, at: V, area: *arena.Arena) bool {
    return distXZ(at, f.home) <= Wander.radius and @abs(area.standingHeight(at) - f.home.y) <= arena.touch_eps;
}

pub fn wanderStep(f: *Foe, area: *arena.Arena) ?V {
    if (f.ai != .idle_junkyard_dog or f.fall != 0) return null;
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
    const drive = if (t.gait == .hop) f.hopDrive() else 1;
    const step = @min(left, t.speed * Wander.speed_scale * drive * tick);
    const next = if (t.gait == .float)
        glide(f.pos, dir, step, @max(f.pos.y, area.groundMap().top(f.pos.x, f.pos.z)), area)
    else
        area.moveAlong(f.pos, dir, step);
    if (distXZ(next, goal) > left - step * 0.5 or !onPatch(f, next, area)) {
        w.goal = null;
        return null;
    }
    return next;
}

pub fn beginTurn(f: *Foe) struct { f32, f32, f32 } {
    const rest = .{ f.idleBlend(), f.calmBlend(), f.patrolBlend() };
    countDown(&f.dash_cooldown);
    for (&f.recharge) |*wait| countDown(wait);
    f.settleStun();
    countDown(&f.heal_wait);
    countDown(&f.warp.wait);
    f.indicators.advance();
    return rest;
}

pub fn tallyOutside(f: *Foe, outside: bool) bool {
    f.outside_time = if (outside) f.outside_time + tick else 0;
    return f.outside_time >= leash_grace;
}

pub fn trackLeash(f: *Foe, hero: V) bool {
    const outside = distXZ(hero, f.home) > leash_radius;
    const settled = f.state == .idle or f.state == .returning;
    const past_grace = if (outside and settled) f.outside_time >= leash_grace else tallyOutside(f, outside);
    if (f.state == .chase and f.return_left == 0 and past_grace) f.headHome();
    return outside;
}

pub fn climb(f: *Foe, area: *arena.Arena) bool {
    if (f.climb) |*ladder| {
        var heading = f.face;
        if (area.climbStep(ladder, &f.pos, &heading, tick)) f.climb = null;
        f.steerAlong(heading);
        f.stride += tick * f.tune().cadence;
        return true;
    }
    return false;
}

pub const Senses = struct { outside: bool = false, asleep: bool = false, hidden: bool = false, reach: f32 = std.math.inf(f32) };

pub fn acquireTarget(f: *Foe, hero: V, distance: f32, senses: Senses, area: *arena.Arena) bool {
    if (f.lead) |lead| {
        if (f.state == .chase) f.state = .returning;
        if (lead.bait != null) return false;
    }
    if (f.ai == .idle_neutral) {
        if (f.state == .chase and f.return_left > 0) f.headHome();
        return false;
    }
    if ((f.state == .idle and !senses.outside) or
        (f.return_left > 0 and (f.state == .returning or f.state == .chase)))
    {
        const range = f.tune().aggro * @as(f32, if (senses.asleep) asleep_range_scale else 1);
        const spotted = !senses.hidden and distance < @min(range, senses.reach);
        const sees_hero = spotted and
            (if (f.tune().gait == .float) clearTorso(f.pos, hero, area) else area.sight().sightCoverage(f.pos, hero) > 0);
        if (sees_hero and f.state != .chase) {
            f.wander.goal = null;
            f.state = .chase;
            f.pursuit = .{};
            f.lead = null;
            return true;
        }
        if (!sees_hero and f.state == .chase) f.headHome();
    }
    return false;
}

pub fn takeFright(f: *Foe, hero: V, distance: f32, area: *arena.Arena) void {
    if (!f.sniped or f.state != .chase) return;
    _ = area.pursuitTarget(f.pos, hero, f.tune().ladders, &f.pursuit);
    if (f.pursuit.way == .unknown) return;
    f.sniped = false;
    if (f.pursuit.way == .shut and landlocked(f, hero, area) and !outranges(f, hero, distance, area)) f.state = .fleeing;
}

fn landlocked(f: *const Foe, hero: V, area: *arena.Arena) bool {
    return switch (f.behavior()) {
        .bloat, .twinned_centipede, .mother_lantern, .corruptor => false,
        .quayside_scavenger => f.flight == null and scavenger.Flight.beside(f, hero, area) == null,
        .regal_slime => !f.warp.active(),
        .pib, .slime, .golem, .spine_spitter, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => true,
    };
}

fn outranges(f: *const Foe, hero: V, distance: f32, area: *arena.Arena) bool {
    if (!sameLevel(f.pos, hero) or !clearTorso(f.pos, hero, area)) return false;
    return for (f.tune().blows) |b| {
        if (std.math.isFinite(b.trigger) and distance >= b.near and distance <= b.trigger) break true;
    } else false;
}

pub const Exposure = struct {
    hero: V,
    area: *arena.Arena,
    seen: f32,

    pub fn of(f: *const Foe, hero: V, area: *arena.Arena) Exposure {
        return .{ .hero = hero, .area = area, .seen = area.sight().sightCoverage(hero, f.pos) };
    }

    pub fn lostAt(e: Exposure, to: V) bool {
        return e.seen > 0 and e.area.sight().sightCoverage(e.hero, to) < e.seen;
    }
};

const escape_probe: f32 = 1.2;
const escape_turns = [_]f32{ 0, 0.45, -0.45, 0.9, -0.9, 1.4, -1.4 };

pub fn escape(f: *const Foe, hero: V, area: *arena.Arena) ?V {
    const t = f.tune();
    const probe = @max(escape_probe, t.speed / t.cadence);
    const distance = distXZ(f.pos, hero);
    const bounds = @max(leash_radius, distXZ(f.pos, f.home));
    const away = faceToward(hero, f.pos, f.face);
    const exposure = Exposure.of(f, hero, area);
    var best: f32 = 0;
    var spot: ?V = null;
    for (escape_turns) |turn| {
        const dir = calc.Rotation.of(turn).yaw(away);
        const end = area.moveAlong(f.pos, dir, probe);
        if (distXZ(f.pos, end) < 0.4 * probe or distXZ(end, f.home) > bounds) continue;
        const gained = distXZ(end, hero) - distance;
        if (gained <= 0) continue;
        const score = gained + 0.25 * probe * (1 + dot(dir, f.face));
        if (score <= best or exposure.lostAt(end)) continue;
        best = score;
        spot = end;
    }
    return spot;
}

fn refuge(f: *const Foe, hero: V, area: *arena.Arena) ?V {
    if (distXZ(f.pos, hero) >= hero_action.charged_shot.reach) return null;
    const open = area.groundMap().direct(.{ f.pos.x, f.pos.y, f.pos.z }, .{ hero.x, hero.z }) and area.clearWalk(f.pos, hero);
    return if (open) null else escape(f, hero, area);
}

pub fn outlook(f: *const Foe, target: V, goal: V) V {
    return if (distXZ(f.pos, target) < arena.touch_eps) goal else target;
}

pub fn pursuitGoal(f: *Foe, hero: V, area: *arena.Arena) ?V {
    if (f.state == .fleeing) {
        if (refuge(f, hero, area)) |spot| return spot;
        f.state = .chase;
        f.pursuit = .{};
        return null;
    }
    const returning = f.state == .returning;
    if (returning) if (f.lead) |*lead| {
        if (lead.goal(f)) |spot| return spot;
        f.headHome();
    };
    const goal = if (returning) f.home else hero;
    if (returning) {
        countDown(&f.return_left);
        const arrived = reached(f, goal, 0.6);
        const hopper = f.tune().gait == .bound;
        if (arrived and hopper and f.stride > 0 and f.return_left > 0) return goal;
        if (arrived or f.return_left == 0) {
            if (hopper) {
                f.stride = 0;
                f.hop_height = 0;
            }
            if (!arrived) f.home = if (f.tune().gait == .float) v(f.pos.x, f.home.y, f.pos.z) else f.pos;
            f.restartPursuit(.idle);
            return null;
        }
    }
    return goal;
}

pub const Hop = struct {
    reach: f32,
    coil: f32,
    flight: f32,
    apex: f32,
    duration: f32,

    pub fn speed(h: Hop) f32 {
        return h.reach / h.flight;
    }

    pub fn advance(h: Hop, f: *Foe, goal: V, area: *arena.Arena) bool {
        if (f.stride == 0) {
            const target = if (f.state == .idle) goal else area.pursuitTarget(f.pos, goal, false, &f.pursuit);
            if (f.state != .idle and !f.alignTo(outlook(f, target, goal))) return false;
            f.leap_distance = @min(h.reach, distXZ(f.pos, target));
        }
        const before = calc.ramp(f.stride - h.coil, 0, h.flight);
        f.stride += tick;
        const t = calc.ramp(f.stride - h.coil, 0, h.flight);
        f.hop_height = @max(0, h.apex * calc.arch(t));
        if (t > before) {
            const next = area.moveAlong(f.pos, f.face, f.leap_distance * (t - before));
            if (f.state != .idle or onPatch(f, next, area)) f.pos = next;
        }
        if (f.stride >= h.duration) {
            f.stride = 0;
            f.wander.goal = null;
        }
        return before < 1 and t == 1;
    }
};

pub fn groundChase(f: *Foe, goal: V, hero: V, distance: f32, area: *arena.Arena, random: std.Random, effects: *fx.Effects, clock: f32) void {
    const t = f.tune();
    const level = f.state == .chase and sameLevel(f.pos, hero);
    const lunge = if (t.dash) |dash| level and f.dash_cooldown == 0 and distance >= dash.min_range and distance <= dash.max_range else false;
    if (lunge and clearTorso(f.pos, hero, area)) {
        _ = f.steerToward(hero);
        const dash = t.dash.?;
        f.state = .crouch;
        f.timer = dash.tell;
        f.dash_cooldown = dash.cooldown;
        switch (dash.finish) {
            .charge => @import("sound_bank.zig").foe(f.kind, .attack, f.pos),
            .follow_up => |blow| f.blow = blow,
        }
        return;
    }
    const ready = if (level and !lunge) readyBlows(f, hero, distance, area) else Ready{};
    if (ready.len != 0) {
        if (t.steer == .square_up) {
            const facing = f.steerToward(hero);
            if (!f.squaredUp(facing)) return f.hopInPlace();
        }
        f.windUp(pickBlow(ready, random));
        if (f.attack().zone == .spine) aimSpine(f, hero, clock);
    } else {
        const target = area.pursuitTarget(f.pos, goal, t.ladders, &f.pursuit);
        const heading = f.steerToward(outlook(f, target, goal));
        const drive = if (t.gait == .hop) f.hopDrive() else 1;
        const pace = calc.ease(dot(f.face, heading), 0.50, 0.98) * drive;
        const before = f.pos;
        f.pos = area.moveAlong(f.pos, heading, @min(t.speed * pace * tick, distXZ(f.pos, target)));
        const traveled = distXZ(before, f.pos);
        if (f.family() == .golem and f.dripDue(traveled)) {
            const fist = golem_model.of(f.*, clock).worldFist();
            effects.drip(fist, -golem_model.drip_drop, t.fluid);
            f.drip_distance = calc.between(effects.random(), 0.78, 1.43);
        }
        if (t.ladders and f.fall == 0) f.climb = area.ladderStart(f.pos, f.face);
        if (traveled > 0) f.stride += f.strideOver(traveled, 1) else f.hopInPlace();
    }
}

pub fn advanceCrouch(f: *Foe, hero: V, dash: foes.Dash) void {
    _ = f.steerToward(hero);
    f.timer -= tick;
    if (f.timer <= 0) {
        f.state = .dash;
        f.timer = dash.duration;
    }
}

pub fn advanceDash(f: *Foe, dash: foes.Dash, hero: V, vulnerable: bool, area: *arena.Arena, random: std.Random, effects: *fx.Effects) ?u16 {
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
        if (!fx.splashAt(effects, f.pos, area, 10, 0.9)) effects.burst(.dust, f.pos, f.face, 10, 0.6);
    }
    return null;
}

fn endDash(f: *Foe, state: foes.FoeState, timer: f32) void {
    f.state = state;
    f.dash_recovery = state == .recover;
    f.reel_span = 0;
    f.recover_rate = 1;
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

pub fn finishLunge(f: *Foe, blow: foes.Blow) void {
    f.velocity = offset(f.velocity, f.face, blow.lunge);
    f.finishWindup();
}

fn aimSpine(f: *Foe, hero: V, clock: f32) void {
    f.turnTo(hero, spitter_turn_rate);
    const muzzle = f.spitterPose(clock).releaseMuzzle();
    const distance = dot(f.face, hero.subtract(muzzle));
    f.spine_pitch = std.math.atan2(hero.y + combat.torso_y - muzzle.y, @max(0.3, distance));
}

fn blowAvailable(f: *const Foe, index: u8, hero: V, distance: f32, area: *arena.Arena) bool {
    return switch (f.behavior()) {
        .skeleton_warrior => warrior.available(f, foes.blowOf(warrior.Move, index), distance),
        .fungal_warden => fungal_ai.offered(f, foes.blowOf(fungal.Move, index)),
        .fire_imp => imp.available(f, foes.blowOf(imp.Move, index), hero, distance, area),
        .quayside_scavenger => scavenger.available(f, foes.blowOf(scavenger.Move, index)),
        .bandit_lord => foes.blowOf(@import("bandit.zig").LordMove, index) != .earthpiercer or f.atHalfHealth(),
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .mimic, .split_morel, .fungal_devourer, .corruptor, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_cutthroat, .bandit_crossbowman => true,
    };
}

pub const Ready = std.BoundedArray(u8, max_blows);

pub fn readyBlows(f: *const Foe, hero: V, distance: f32, area: *arena.Arena) Ready {
    const ready = readyBlowsWithClearSight(f, hero, distance, area);
    if (ready.len != 0 and !clearTorso(f.pos, hero, area)) return .{};
    return ready;
}

pub fn readyBlowsWithClearSight(f: *const Foe, hero: V, distance: f32, area: *arena.Arena) Ready {
    const t = f.tune();
    const follow_up: ?usize = if (t.dash) |dash| switch (dash.finish) {
        .charge => null,
        .follow_up => |i| i,
    } else null;
    var ready = Ready{};
    for (t.blows, f.recharge[0..t.blows.len], 0..) |b, wait, i| {
        if (i == follow_up or distance > b.trigger or distance < b.near or wait > 0) continue;
        if (!blowAvailable(f, @intCast(i), hero, distance, area)) continue;
        ready.appendAssumeCapacity(@intCast(i));
    }
    return ready;
}

pub fn chooseBlow(f: *const Foe, hero: V, distance: f32, area: *arena.Arena, random: std.Random) ?u8 {
    const ready = readyBlows(f, hero, distance, area);
    return if (ready.len == 0) null else pickBlow(ready, random);
}

fn pickBlow(ready: Ready, random: std.Random) u8 {
    return ready.get(if (ready.len == 1) 0 else random.uintLessThan(usize, ready.len));
}

pub const foe_spacing: f32 = 0.82;

pub fn foeSpacing(girth: f32, other_girth: f32) f32 {
    return foe_spacing + girth + other_girth - 2 * arena.actor_radius;
}

pub fn spacingBetween(a: *const Foe, b: *const Foe) f32 {
    return spacingFrom(a.girth(), a.tune().berth, b);
}

pub fn spacingFrom(girth: f32, berth: f32, other: *const Foe) f32 {
    return foeSpacing(girth, other.girth()) + @max(berth, other.tune().berth);
}

pub fn fixedSpacingLimit(girth: f32, berth: f32) f32 {
    const largest = comptime blk: {
        var radius: f32 = 0;
        var extra: f32 = 0;
        for (std.enums.values(foes.FoeKind)) |kind| {
            const rule = foes.tuning(kind);
            radius = @max(radius, rule.girth);
            extra = @max(extra, rule.berth);
        }
        break :blk .{ .girth = radius, .berth = extra };
    };
    return foeSpacing(girth, largest.girth) + @max(berth, largest.berth);
}

pub fn beyondFixedSpacing(at: V, other: *const Foe, limit: f32) bool {
    return (@abs(at.x - other.pos.x) >= limit or @abs(at.z - other.pos.z) >= limit) and other.girthScale() == null;
}

pub fn bodiesOverlap(a: V, b: V) bool {
    return @abs(a.y - b.y) < @import("masonry.zig").body_height;
}

pub fn skipsSpacing(f: *const Foe) bool {
    return f.hatch > 0 or f.buried() or f.diving() or f.evading();
}

pub const Peers = struct {
    const Wounds = std.StaticBitSet(@import("foe_kind.zig").max_slots);

    slots: []Foe,
    live_end: ?usize = null,
    checked_wounds: bool = false,
    wounds: ?Wounds = null,

    pub fn invalidate(p: *Peers) void {
        p.* = .{ .slots = p.slots };
    }

    pub fn occupied(p: *Peers) []Foe {
        if (p.live_end == null) p.live_end = Foe.liveEnd(p.slots);
        return p.slots[0..p.live_end.?];
    }

    pub fn wanderClear(p: *Peers, f: *Foe, next: V) bool {
        if (p.clearAt(f, next)) return true;
        f.wander.goal = null;
        return false;
    }

    pub fn clearAt(p: *Peers, f: *const Foe, next: V) bool {
        const girth = f.girth();
        const berth = f.tune().berth;
        const limit = fixedSpacingLimit(girth, berth);
        var near = crowd.Body.of(f).neighbors(next, limit, p.occupied().len);
        while (near.next()) |i| {
            const other = &p.slots[i];
            if (other.hp == 0 or other == f or !bodiesOverlap(next, other.pos)) continue;
            if (beyondFixedSpacing(next, other, limit)) continue;
            const gap = spacingFrom(girth, berth, other);
            if (calc.distSquaredXZ(next, other.pos) >= gap * gap or skipsSpacing(other)) continue;
            return false;
        }
        return true;
    }

    pub fn healingCandidates(p: *Peers) ?Wounds.Iterator(.{}) {
        if (!p.checked_wounds) {
            for (p.occupied(), 0..) |*f, i| if (slime_model.Regal.wounded(f)) {
                if (p.wounds == null) p.wounds = Wounds.initEmpty();
                p.wounds.?.set(i);
            };
            p.checked_wounds = true;
        }
        return if (p.wounds) |*wounds| wounds.iterator(.{}) else null;
    }
};

test "the spacing limit excludes fixed bodies only and bounds every fixed pairing" {
    for (std.enums.values(foes.FoeKind)) |kind| {
        const f = Foe.spawn(kind, v(0, 0, 0));
        const limit = fixedSpacingLimit(f.girth(), f.tune().berth);
        for (std.enums.values(foes.FoeKind)) |other_kind| {
            const other = Foe.spawn(other_kind, v(limit, 0, 0));
            const fixed = switch (other.behavior()) {
                .great_twinned_toad, .fungal_warden, .mimic => false,
                else => true,
            };
            try std.testing.expectEqual(fixed, beyondFixedSpacing(f.pos, &other, limit));
            if (fixed) try std.testing.expect(spacingBetween(&f, &other) <= limit);
        }
    }
}

test "healing lists only wounds without hiding later peers from wandering" {
    var slots = [_]Foe{Foe.spawn(.slime, v(0, 0, 0))} ** 4;
    var peers = Peers{ .slots = &slots };
    try std.testing.expect(peers.healingCandidates() == null);
    slots[0].hp -= 1;
    slots[1].hp = 0;
    slots[3].hp = 0;
    peers.invalidate();
    var first = peers.healingCandidates().?;
    try std.testing.expectEqual(0, first.next().?);
    try std.testing.expectEqual(null, first.next());
    try std.testing.expectEqual(@as(usize, 3), peers.occupied().len);
    slots[3] = slots[0];
    peers.invalidate();
    var it = peers.healingCandidates().?;
    try std.testing.expectEqual(0, it.next().?);
    try std.testing.expectEqual(3, it.next().?);
    try std.testing.expectEqual(null, it.next());
}
