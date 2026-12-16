const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const foes = @import("foe.zig");
const centipede = @import("twinned_centipede.zig");
const bloat_model = @import("bloat.zig");
const golem_model = @import("golem.zig");
const slime_model = @import("slime.zig");
const time = @import("sim_time.zig");

const V = @import("raylib").Vector3;
const v = V.init;
const Foe = foes.Foe;
const Centipede = foes.Centipede;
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
const inArc = combat.inArc;
const torsoStrike = combat.torsoStrike;

pub const pib_trip_stun: f32 = 0.25;

pub const aggro_range: f32 = 4.85;
const spitter_aggro_margin: f32 = 0.5;
pub const leash_radius: f32 = 18;
pub const leash_grace: f32 = 2;
pub const return_timeout: f32 = 20;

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

pub fn trackLeash(f: *Foe, hero: V) bool {
    const outside = distXZ(hero, f.home) > leash_radius;
    if (!outside) f.outside_time = 0 else if (f.state != .idle and f.state != .returning) {
        f.outside_time += tick;
    }
    if (f.state == .chase and f.return_left == 0 and f.outside_time >= leash_grace) {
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

pub fn acquireTarget(f: *Foe, hero: V, distance: f32, outside: bool, area: *arena.Arena) bool {
    if ((f.state == .idle and !outside) or
        (f.return_left > 0 and (f.state == .returning or f.state == .chase)))
    {
        const spotted = distance < if (f.kind == .spine_spitter) spine_blow.trigger + spitter_aggro_margin else aggro_range;
        const sees_hero = spotted and
            (if (f.tune().sac) clearTorso(f.pos, hero, area) else area.sight().sightCoverage(f.pos, hero) > 0);
        if (sees_hero and f.state != .chase) {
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
        if (arrived or f.return_left == 0) {
            if (!arrived) f.home = f.pos;
            f.state = .idle;
            f.pursuit = .{};
            f.outside_time = 0;
            f.return_left = 0;
            return null;
        }
    }
    return goal;
}

pub fn groundChase(f: *Foe, goal: V, hero: V, distance: f32, area: *arena.Arena, random: std.Random, effects: *fx.Effects, clock: f32) void {
    const t = f.tune();
    const crawling = f.kind == .spine_spitter;
    if (!crawling) f.face = faceToward(f.pos, goal, f.face);
    const level = f.state != .returning and sameLevel(f.pos, hero);
    const lunge = if (t.dash) |dash| level and f.dash_cooldown == 0 and distance >= dash.min_range and distance <= dash.max_range else false;
    if (lunge and clearTorso(f.pos, hero, area)) {
        const dash = t.dash.?;
        f.state = .crouch;
        f.timer = dash.tell;
        f.dash_cooldown = dash.cooldown;
        if (dash.finish == .follow_up) f.blow = dash.finish.follow_up;
    } else if (if (level and !lunge) chooseBlow(f, hero, distance, area, random) else null) |i| {
        f.windUp(i);
        if (f.attack().zone == .spine) aimSpine(f, hero, clock);
    } else {
        const target = area.pursuitTarget(f.pos, goal, t.ladders, &f.pursuit);
        const heading = faceToward(f.pos, target, f.face);
        f.face = if (crawling) turnToward(f.face, heading, spitter_turn_rate * tick) else heading;
        const pace = if (crawling) calc.ease(calc.dotXZ(f.face, heading), 0.50, 0.98) else if (t.hops) f.hopDrive() else 1;
        const before = f.pos;
        f.pos = area.moveAlong(f.pos, heading, @min(t.speed * pace * tick, distXZ(f.pos, target)));
        const traveled = distXZ(before, f.pos);
        if (f.family() == .golem and f.dripDue(traveled)) {
            const fist = golem_model.of(f.*, clock).worldFist();
            effects.drip(fist, -golem_model.drip_drop, t.fluid);
            f.drip_distance = calc.between(effects.random(), 0.78, 1.43);
        }
        if (t.ladders and f.fall == 0) f.climb = area.ladderStart(f.pos, f.face);
        f.stride += t.cadence * (if (crawling) traveled / t.speed else tick);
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
            f.state = .recover;
            f.dash_recovery = true;
            f.timer = dash.skid_time;
        }
        return null;
    }
    const charge = dash.finish.charge;
    if (torsoStrike(f.pos, f.face, hero, charge.contact, 0.2, area) and vulnerable) {
        f.state = .recover;
        f.dash_recovery = true;
        f.timer = f.attack().recover;
        return charge.damage;
    }
    if (f.timer > 0 and !stalled) return null;
    const trips = random.float(f32) < charge.trip_chance;
    f.state = if (trips) .fallen else .recover;
    f.dash_recovery = !trips;
    f.timer = if (trips) charge.fallen_time else dash.skid_time;
    f.velocity = offset(v(0, 0, 0), f.face, if (trips) 2.2 else 1.4);
    if (trips) {
        f.daze(pib_trip_stun);
        effects.burst(.dust, f.pos, f.face, 10, 0.6);
    }
    return null;
}

pub fn advanceWindup(f: *Foe, hero: V, before: f32, clock: f32, area: *arena.Arena) void {
    const golem = f.golemBlow();
    if (f.attack().zone == .spine and before < foes.spine_aim_lock) aimSpine(f, hero, clock);
    if (golem) |blow| {
        if (golemFlight(blow, before) == 0) f.face = turnToward(f.face, faceToward(f.pos, hero, f.face), 2.8 * tick);
    }
    f.timer -= tick;
    if (golem) |blow| {
        const step = golemFlight(blow, f.attackProgress()) - golemFlight(blow, before);
        if (step > 0) f.pos = area.moveAlong(f.pos, f.face, step * blow.move().leap);
    }
}

fn aimSpine(f: *Foe, hero: V, clock: f32) void {
    f.face = turnToward(f.face, faceToward(f.pos, hero, f.face), spitter_turn_rate * tick);
    const muzzle = f.spitterPose(clock).releaseMuzzle();
    const distance = dot(f.face, hero.subtract(muzzle));
    f.spine_pitch = std.math.atan2(hero.y + combat.torso_y - muzzle.y, @max(0.3, distance));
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
    const cruise = @max(f.flight_anchor, goal.y) + cruise_height;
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

fn healableSlime(source: *const Foe, target: *const Foe, area: *arena.Arena) bool {
    if (target.hp == 0 or target.hp >= target.max_hp or target.family() != .slime) return false;
    return source == target or (sameLevel(source.pos, target.pos) and
        distXZ(source.pos, target.pos) <= Regal.heal_radius and clearTorso(source.pos, target.pos, area));
}

fn regalHeal(f: *Foe, peers: []Foe, area: *arena.Arena) void {
    if (f.heal_wait > 0 or f.flash > 0 or f.fall > 0) {
        f.heal_charge = 0;
        return;
    }
    if (f.heal_charge == 0 and f.hp == f.max_hp) {
        for (peers) |*target| {
            if (healableSlime(f, target, area)) break;
        } else return;
    }
    f.heal_charge += tick;
    if (f.heal_charge < Regal.windup) return;
    f.heal_charge = 0;
    f.heal_wait = Regal.cooldown;
    for (peers) |*target| {
        if (!healableSlime(f, target, area)) continue;
        target.hp = @min(target.max_hp, target.hp +| Regal.heal_amount);
        target.heal_motes = slime_model.heal_mote_time;
    }
}

pub fn regalStep(f: *Foe, hero: V, distance: f32, peers: []Foe, area: *arena.Arena, random: std.Random) void {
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

pub fn centipedeChase(f: *Foe, goal: V, hero: V, area: *arena.Arena, random: std.Random) void {
    const c = &f.centipede_motion.?;
    const head = c.lead.frame(&c.body);
    if (f.state == .chase and !c.blocked) {
        const bite = Centipede.blows.get(.bite);
        if (f.recharge[Centipede.index(.bite)] == 0) {
            for ([_]centipede.End{ c.lead, c.lead.other() }) |end| {
                const candidate = end.frame(&c.body);
                if (!inArc(candidate.pos, candidate.face, hero, bite.trigger, bite.zone.arc) or
                    !pincerSight(candidate.pos, hero, area)) continue;
                if (end != c.lead) c.reverse(f);
                f.windUp(Centipede.index(.bite));
                return;
            }
        }
        const lunge = Centipede.blows.get(.lunge);
        if (f.recharge[Centipede.index(.lunge)] == 0 and distXZ(head.pos, hero) >= lunge.near and
            inArc(head.pos, f.face, hero, lunge.trigger, lunge.zone.arc) and pincerSight(head.pos, hero, area))
        {
            f.windUp(Centipede.index(.lunge));
            return;
        }
    }
    centipedeCrawl(f, goal, area, random);
}

pub fn centipedeCrawl(f: *Foe, goal: V, area: *arena.Arena, random: std.Random) void {
    const c = &f.centipede_motion.?;
    const head = c.lead.frame(&c.body);
    if (c.arc == null or c.arc.?.angle >= c.arc.?.end) {
        const target = area.pursuitTarget(head.pos, goal, false, &f.pursuit);
        const side: f32 = if (dot(calc.leftXZ(f.face), calc.dirXZ(head.pos, target)) < 0) -1 else 1;
        const turn = if (c.arc) |old| -old.turn else if (random.float(f32) < 0.9) side else -side;
        const sweep: f32 = if (turn == side) 1.85 else 0.8;
        c.arc = .{
            .origin = head.pos,
            .face = f.face,
            .turn = turn,
            .short = calc.between(random, centipede.Arc.min_short, 1.2),
            .end = sweep + calc.between(random, -0.25, 0.44),
        };
        c.speed = calc.between(random, 0.79, 1.28);
    }
    const step = f.tune().speed * c.speed * tick;
    const next = c.arc.?.advance(step);
    if (!c.move(next, area)) {
        if (c.burrow == .surface and c.blocked and steerCentipede(f, head, goal, step, area)) {
            finishCentipedeStep(f, head.pos, goal);
            return;
        }
        c.reverse(f);
        c.blocked = true;
        c.trackCrawl(goal, true);
        return;
    }
    f.face = c.arc.?.heading();
    finishCentipedeStep(f, head.pos, goal);
}

const centipede_turns = [_]f32{ 0, std.math.pi / 4.0, -std.math.pi / 4.0, std.math.pi / 2.0, -std.math.pi / 2.0, 3.0 * std.math.pi / 4.0, -3.0 * std.math.pi / 4.0, std.math.pi };

fn steerCentipede(f: *Foe, head: centipede.Head, goal: V, distance: f32, area: *arena.Arena) bool {
    const c = &f.centipede_motion.?;
    const target = area.pursuitTarget(head.pos, goal, false, &f.pursuit);
    const toward = faceToward(head.pos, target, head.face);
    for (centipede_turns) |turn| {
        const face = calc.Rotation.of(turn).yaw(toward);
        if (!c.move(offset(head.pos, face, distance), area)) continue;
        f.face = face;
        c.arc = null;
        return true;
    }
    return false;
}

fn finishCentipedeStep(f: *Foe, previous_head: V, goal: V) void {
    const c = &f.centipede_motion.?;
    c.blocked = false;
    c.trackCrawl(goal, false);
    f.pos = c.body[centipede.middle];
    f.stride += distXZ(previous_head, c.body[c.lead.index(0)]) * f.tune().cadence;
}

pub fn centipedeEscape(f: *const Foe, goal: V, hero: V, area: *const arena.Arena) ?centipede.Body {
    const preferred = offset(f.pos, faceToward(f.pos, goal, f.face), @min(5.5, distXZ(f.pos, goal)));
    const nearby = arena.terrain.Window.around(preferred.x, preferred.z, 5, 5);
    const near_goal = arena.terrain.Window.around(goal.x, goal.z, 3, 3);
    return findCentipedeLanding(nearby, .{}, preferred, f.pos, 2, goal, hero, area) orelse
        findCentipedeLanding(near_goal, .{}, goal, f.pos, 1, goal, hero, area) orelse
        findFarCentipedeLanding(preferred, f.pos, goal, hero, area);
}

const Ring = struct { inner: f32 = 0, outer: f32 = std.math.inf(f32) };

fn findFarCentipedeLanding(preferred: V, origin: V, goal: V, hero: V, area: *const arena.Arena) ?centipede.Body {
    const floor = area.groundMap().floor();
    const whole = arena.terrain.Window.floor(floor.hx, floor.hz);
    var ring = Ring{ .outer = 8 };
    while (ring.outer < 2 * (floor.hx + floor.hz)) : (ring = .{ .inner = ring.outer, .outer = 2 * ring.outer }) {
        const window = arena.terrain.Window.around(preferred.x, preferred.z, ring.outer, ring.outer).clip(whole);
        if (findCentipedeLanding(window, ring, preferred, origin, 1, goal, hero, area)) |body| return body;
    }
    return findCentipedeLanding(whole, .{ .inner = ring.inner }, preferred, origin, 1, goal, hero, area);
}

fn findCentipedeLanding(window: arena.terrain.Window, ring: Ring, preferred: V, origin: V, minimum_travel: f32, goal: V, hero: V, area: *const arena.Arena) ?centipede.Body {
    var cells = window.cells();
    var nearest = ring.outer * ring.outer;
    var landing: ?centipede.Body = null;
    while (cells.next()) |index| {
        const x, const z = arena.terrain.center(index);
        const point = v(x, 0, z);
        const distance = calc.distSquaredXZ(point, preferred);
        if (distance >= nearest or distance < ring.inner * ring.inner or calc.distSquaredXZ(point, origin) < minimum_travel * minimum_travel) continue;
        const at = area.landingSurface(point);
        if (!area.fitsAt(at, centipede.girth)) continue;
        const body = centipedeLandingAt(at, faceToward(at, goal, v(0, 0, 1)), hero, area) orelse continue;
        nearest = distance;
        landing = body;
    }
    return landing;
}

fn centipedeLandingAt(at: V, toward: V, hero: V, area: *const arena.Arena) ?centipede.Body {
    for ([_]f32{ 1, 0.55 }) |length| {
        for (centipede_turns) |turn| {
            const face = calc.Rotation.of(turn).yaw(toward);
            var body = centipede.restingBody(at, face);
            for (&body) |*joint| joint.* = area.landingSurface(at.lerp(joint.*, length));
            if (centipedeLandingFits(&body, hero, area)) return body;
        }
    }
    return null;
}

pub fn centipedeBodyFits(body: *const centipede.Body, hero: ?V, area: *const arena.Arena) bool {
    const push = centipede.girth + arena.actor_radius;
    for (body) |joint| {
        if (!area.fitsAt(joint, centipede.girth)) return false;
        if (hero) |pos| if (sameLevel(joint, pos) and calc.distSquaredXZ(joint, pos) < push * push) return false;
    }
    return true;
}

pub fn centipedeLandingFits(body: *const centipede.Body, hero: ?V, area: *const arena.Arena) bool {
    if (!centipedeBodyFits(body, hero, area)) return false;
    const head = centipede.End.front.frame(body);
    var probe = Centipede{ .body = body.* };
    return probe.move(offset(head.pos, head.face, centipede.spacing / 2), area);
}

pub fn pincerSight(from: V, target: V, area: *arena.Arena) bool {
    return area.clearStrike(from.add(v(0, 0.30, 0)), target.add(v(0, 0.38, 0)));
}

test "a far centipede landing matches a scan of the whole floor" {
    const world = @import("world.zig");
    var map = world.World{ .floor_w = 120, .floor_d = 120 };
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    const origin = V.init(0, 0, 0);
    for ([_]f32{ 10, 25 }) |half| {
        var ridge = -half;
        while (ridge < half) : (ridge += 2 * arena.terrain.cell) {
            arena.terrain.paint(&map, ridge, ridge + arena.terrain.cell, -half, half, 4);
        }
        try area.loadEditor(&map);
        for ([_]V{ origin, .init(4.2, 0, -3.1), .init(half - 2, 0, 1) }) |preferred| {
            const floor = area.groundMap().floor();
            const whole = arena.terrain.Window.floor(floor.hx, floor.hz);
            const expected = findCentipedeLanding(whole, .{}, preferred, origin, 1, origin, origin, area);
            const found = findFarCentipedeLanding(preferred, origin, origin, origin, area);
            try std.testing.expect(expected != null);
            try std.testing.expectEqual(expected, found);
        }
    }
}
