const std = @import("std");
const map_format = @import("map_format.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const foes = @import("foe.zig");
const foe_ai = @import("foe_ai.zig");
const centipede = @import("twinned_centipede.zig");
const time = @import("sim_time.zig");

const V = @import("raylib").Vector3;
const v = V.init;
const zero = calc.zero;
const Foe = foes.Foe;
const Centipede = foes.Centipede;
const tick = time.tick;
const ticksOf = time.ticksOf;
const faceToward = calc.faceToward;
const offset = calc.offsetXZ;
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const sameLevel = combat.sameLevel;
const inArc = combat.inArc;

const Prey = foe_ai.Prey;
const Hit = foe_ai.Hit;
const Outcome = foe_ai.Strike;

pub fn considerMending(f: *Foe) void {
    const c = &f.centipede_motion.?;
    if (c.burrow != .surface) return;
    c.burrow_wait -|= 1;
    if (!c.wantsToMend(f)) return;
    c.mends_left -= 1;
    c.dive(false);
    f.state = .chase;
}

pub fn rest(f: *Foe) void {
    const c = &f.centipede_motion.?;
    c.dive(false);
    c.resting_dive = true;
}

pub fn settleBody(f: *Foe, area: *arena.Arena, effects: *fx.Effects) void {
    f.ensureMotion(area);
    if (f.slain) |age| writhe(f, age, area, effects);
    f.centipede_motion.?.settle(f, area);
}

pub fn pursue(f: *Foe, goal: V, hero: V, area: *arena.Arena, random: std.Random) void {
    chase(f, goal, hero, area, random);
    const c = &f.centipede_motion.?;
    if ((f.state == .chase or f.state == .returning) and c.needsEscape()) c.dive(true);
}

pub fn chase(f: *Foe, goal: V, hero: V, area: *arena.Arena, random: std.Random) void {
    const c = &f.centipede_motion.?;
    const head = c.lead.frame(&c.body);
    if (f.state == .chase and !c.blocked) {
        const bite = Centipede.blows.get(.bite);
        if (f.ready(Centipede.Move, .bite)) {
            for ([_]centipede.End{ c.lead, c.lead.other() }) |end| {
                const candidate = end.frame(&c.body);
                if (!inArc(candidate.pos, candidate.face, hero, bite.trigger, bite.zone.arc) or
                    !pincerSight(candidate.pos, hero, area)) continue;
                if (end != c.lead) c.reverse(f);
                f.windUpMove(Centipede.Move, .bite);
                return;
            }
        }
        const lunge = Centipede.blows.get(.lunge);
        if (f.ready(Centipede.Move, .lunge) and distXZ(head.pos, hero) >= lunge.near and
            inArc(head.pos, f.face, hero, lunge.trigger, lunge.zone.arc) and pincerSight(head.pos, hero, area))
        {
            f.windUpMove(Centipede.Move, .lunge);
            return;
        }
    }
    crawl(f, goal, area, random);
}

pub fn crawl(f: *Foe, goal: V, area: *arena.Arena, random: std.Random) void {
    const c = &f.centipede_motion.?;
    const head = c.lead.frame(&c.body);
    var pursued: ?V = null;
    if (c.arc == null or c.arc.?.angle >= c.arc.?.end) {
        const target = area.pursuitTarget(head.pos, goal, false, &f.pursuit);
        pursued = target;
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
        if (c.burrow == .surface and c.blocked and steer(f, head, pursued orelse area.pursuitTarget(head.pos, goal, false, &f.pursuit), step, area)) {
            finishStep(f, head.pos, goal);
            return;
        }
        c.reverse(f);
        c.blocked = true;
        c.trackCrawl(goal, true);
        return;
    }
    f.face = c.arc.?.heading();
    finishStep(f, head.pos, goal);
}

const turns = [_]f32{ 0, std.math.pi / 4.0, -std.math.pi / 4.0, std.math.pi / 2.0, -std.math.pi / 2.0, 3.0 * std.math.pi / 4.0, -3.0 * std.math.pi / 4.0, std.math.pi };

fn steer(f: *Foe, head: centipede.Head, target: V, distance: f32, area: *arena.Arena) bool {
    const c = &f.centipede_motion.?;
    const toward = faceToward(head.pos, target, head.face);
    for (turns) |turn| {
        const face = calc.Rotation.of(turn).yaw(toward);
        if (!c.move(offset(head.pos, face, distance), area)) continue;
        f.face = face;
        c.arc = null;
        return true;
    }
    return false;
}

fn finishStep(f: *Foe, previous_head: V, goal: V) void {
    const c = &f.centipede_motion.?;
    c.blocked = false;
    c.trackCrawl(goal, false);
    f.pos = c.body[centipede.middle];
    f.stride += distXZ(previous_head, c.body[c.lead.index(0)]) * f.tune().cadence;
}

fn escapeBody(f: *const Foe, hero: V, area: *const arena.Arena) ?centipede.Body {
    const goal = if (f.state == .returning) f.returnGoal() else hero;
    const preferred = offset(f.pos, faceToward(f.pos, goal, f.face), @min(5.5, distXZ(f.pos, goal)));
    const nearby = arena.terrain.Window.around(preferred.x, preferred.z, 5, 5);
    const near_goal = arena.terrain.Window.around(goal.x, goal.z, 3, 3);
    return findLanding(nearby, .{}, preferred, f.pos, 2, goal, hero, area) orelse
        findLanding(near_goal, .{}, goal, f.pos, 1, goal, hero, area) orelse
        findFarLanding(preferred, f.pos, goal, hero, area);
}

const Ring = struct { inner: f32 = 0, outer: f32 = std.math.inf(f32) };

fn findFarLanding(preferred: V, origin: V, goal: V, hero: V, area: *const arena.Arena) ?centipede.Body {
    const floor = area.groundMap().floor();
    const whole = area.groundMap().floorWindow();
    var ring = Ring{ .outer = 8 };
    while (ring.outer < 2 * (floor.hx + floor.hz)) : (ring = .{ .inner = ring.outer, .outer = 2 * ring.outer }) {
        const window = arena.terrain.Window.around(preferred.x, preferred.z, ring.outer, ring.outer).clip(whole);
        if (findLanding(window, ring, preferred, origin, 1, goal, hero, area)) |body| return body;
    }
    return findLanding(whole, .{ .inner = ring.inner }, preferred, origin, 1, goal, hero, area);
}

fn findLanding(window: arena.terrain.Window, ring: Ring, preferred: V, origin: V, minimum_travel: f32, goal: V, hero: V, area: *const arena.Arena) ?centipede.Body {
    var cells = window.cells();
    var nearest = ring.outer * ring.outer;
    var landing: ?centipede.Body = null;
    while (cells.next()) |index| {
        const x, const z = arena.terrain.center(index);
        const point = v(x, 0, z);
        const distance = calc.distSquaredXZ(point, preferred);
        if (distance >= nearest or distance < ring.inner * ring.inner or calc.distSquaredXZ(point, origin) < minimum_travel * minimum_travel) continue;
        const at = area.landingSurface(point);
        if (!area.fitsAt(at, centipede.girth) or combat.acrossMist(origin, at, area)) continue;
        const body = landingAt(at, faceToward(at, goal, v(0, 0, 1)), hero, area) orelse continue;
        nearest = distance;
        landing = body;
    }
    return landing;
}

fn landingAt(at: V, toward: V, hero: V, area: *const arena.Arena) ?centipede.Body {
    for ([_]f32{ 1, 0.55 }) |length| {
        attempt: for (turns) |turn| {
            const face = calc.Rotation.of(turn).yaw(toward);
            var body = centipede.restingBody(at, face);
            for (&body) |*joint| {
                joint.* = area.landingSurface(at.lerp(joint.*, length));
                if (!jointFits(joint.*, hero, area)) continue :attempt;
            }
            if (canAdvance(&body, area)) return body;
        }
    }
    return null;
}

fn jointFits(joint: V, hero: ?V, area: *const arena.Arena) bool {
    const push = centipede.girth + arena.actor_radius;
    if (!area.fitsAt(joint, centipede.girth)) return false;
    if (hero) |pos| if (sameLevel(joint, pos) and calc.distSquaredXZ(joint, pos) < push * push) return false;
    return true;
}

fn bodyFits(body: *const centipede.Body, hero: ?V, area: *const arena.Arena) bool {
    for (body) |joint| if (!jointFits(joint, hero, area)) return false;
    return true;
}

fn landingFits(body: *const centipede.Body, hero: ?V, area: *const arena.Arena) bool {
    return bodyFits(body, hero, area) and canAdvance(body, area);
}

fn canAdvance(body: *const centipede.Body, area: *const arena.Arena) bool {
    const head = centipede.End.front.frame(body);
    var probe = Centipede{ .body = body.* };
    return probe.move(offset(head.pos, head.face, centipede.spacing / 2), area);
}

fn pincerSight(from: V, target: V, area: *arena.Arena) bool {
    return area.clearStrike(from.add(v(0, 0.30, 0)), target.add(v(0, 0.38, 0)));
}

fn dig(c: *const Centipede, area: *const arena.Arena, effects: *fx.Effects) void {
    const age = c.burrowAge();
    for (1..centipede.joint_count - 1) |i| {
        for ([_]f32{ -1, 1 }) |side| {
            const leg = centipede.Dig.stroke(age, @floatFromInt(i), side);
            const stroke = leg.scatter(&c.body, i, side, tick) orelse continue;
            const at = area.walkingPoint(stroke.at);
            if (!sameLevel(at, c.body[i]) or splash(effects, at, area, 2, 0.67)) continue;
            effects.burstScaled(.landing_dust, at, stroke.out, 1, 0.52, 0.8);
            effects.burstScaled(.stone_chip, at, stroke.out, 1, 0.68, 0.55);
        }
    }
}

pub fn burrow(f: *Foe, prey: Prey, area: *arena.Arena, random: std.Random, effects: *fx.Effects) Outcome {
    const c = &f.centipede_motion.?;
    c.burrow_ticks += 1;
    if (f.state == .stagger) {
        time.countDown(&f.timer);
        if (f.timer == 0) f.state = .chase;
    }
    const head = c.lead.frame(&c.body).pos;
    const fold = c.body[centipede.middle];
    const puff = c.burrow_ticks % ticksOf(0.07) == 0;
    switch (c.burrow) {
        .surface => unreachable,
        .diving => {
            if (f.state == .stunned) {
                c.surface();
                return .{};
            }
            const mending = !c.escaping and !c.resting_dive;
            if (mending) crawl(f, if (f.state == .returning) f.returnGoal() else prey.pos, area, random);
            dig(c, area, effects);
            if (puff and !splash(effects, head, area, burrow_drops, 0.86)) effects.burst(.landing_dust, head, zero, 3, 0.45);
            if (c.burrow_ticks < ticksOf(centipede.dive_time)) return .{};
            c.enter(.under);
            if (mending) f.heal(Centipede.burrow_heal);
        },
        .under => {
            if (c.escaping) {
                if (c.escape_landing == null and (c.burrow_ticks == 1 or c.burrow_ticks % ticksOf(Centipede.escape_delay) == 0)) {
                    c.escape_landing = escapeBody(f, prey.pos, area);
                    if (c.escape_landing != null) {
                        c.burrow_ticks = 1;
                    } else if (bodyFits(&c.body, null, area)) {
                        c.enter(.rising);
                        return .{};
                    }
                }
                const landing = if (c.escape_landing) |*body| body else return .{};
                if (puff and c.burrow_ticks > 1) {
                    const age = c.burrowAge();
                    const at = fold.lerp(landing[centipede.middle], calc.ramp(age, 0, Centipede.escape_underground));
                    trail(effects, area.walkingPoint(at), area);
                }
                if (c.burrow_ticks < ticksOf(Centipede.escape_underground)) return .{};
                if (landingFits(landing, prey.pos, area)) {
                    c.emergeAt(f, landing.*);
                    return breach(f);
                }
                c.escape_landing = null;
                return .{};
            }
            if (f.state == .idle or c.resting_dive) {
                if (distXZ(fold, prey.pos) > Centipede.ambush_range or !sameLevel(fold, prey.pos)) return .{};
                const other = c.lead.other().frame(&c.body).pos;
                if (distXZ(other, prey.pos) < distXZ(head, prey.pos)) c.reverse(f);
                return breach(f);
            }
            const hunting = f.state != .returning;
            crawl(f, if (hunting) prey.pos else f.returnGoal(), area, random);
            if (puff) trail(effects, c.lead.frame(&c.body).pos, area);
            if (c.burrow_ticks < ticksOf(Centipede.tunnel_min)) return .{};
            const middle = c.body[centipede.middle];
            const close = hunting and distXZ(middle, prey.pos) <= Centipede.breach_range and sameLevel(middle, prey.pos);
            if (close or c.burrow_ticks >= ticksOf(Centipede.tunnel_limit)) return breach(f);
        },
        .breaching => {
            if (puff) {
                if (!splash(effects, fold, area, 7, 0.86)) {
                    effects.burstScaled(.landing_dust, fold, zero, 5, 0.7, 1.3);
                    effects.burstAt(.stone_chip, fold, zero, 4, 0.8);
                }
                const turn = @as(f32, @floatFromInt(c.burrow_ticks)) * 0.37;
                for (0..4) |k| {
                    const angle = turn + @as(f32, @floatFromInt(k)) * std.math.tau / 4.0;
                    const rim = area.walkingPoint(fold.add(v(@cos(angle), 0, @sin(angle)).scale(Centipede.eruption.radius)));
                    if (!splash(effects, rim, area, 3, 0.60)) effects.burstAt(.landing_dust, rim, zero, 3, 0.35);
                }
            }
            if (c.burrow_ticks >= ticksOf(Centipede.breach_tell)) {
                if (c.escaping and !landingFits(&c.body, null, area)) {
                    if (escapeBody(f, prey.pos, area)) |body| {
                        c.emergeAt(f, body);
                        return breach(f);
                    }
                    c.enter(.under);
                } else return erupt(f, prey, area, effects);
            }
        },
        .rising => {
            if (c.burrow_ticks >= ticksOf(centipede.rise_time)) {
                c.enter(.surface);
                if (!c.escaping) c.burrow_wait = ticksOf(Centipede.burrow_cooldown);
                c.escaping = false;
                c.escape_landing = null;
            }
        },
    }
    return .{};
}

pub fn breach(f: *Foe) Outcome {
    const c = &f.centipede_motion.?;
    c.enter(.breaching);
    c.arc = null;
    if (!c.escaping) f.state = .chase;
    f.pursuit = .{};
    return .{ .tremor = .{ .at = c.body[centipede.middle], .strength = 0.35, .duration = Centipede.breach_tell } };
}

fn erupt(f: *Foe, prey: Prey, area: *arena.Arena, effects: *fx.Effects) Outcome {
    const c = &f.centipede_motion.?;
    c.enter(.rising);
    c.erupting = true;
    const at = c.body[centipede.middle];
    if (!splash(effects, at, area, 26, 1.8)) {
        effects.burstScaled(.landing_dust, at, zero, 26, 1.7, 1.7);
        effects.burstScaled(.stone_chip, at, zero, 12, 2.1, 1.9);
        effects.burst(.stone_chip, at, zero, 22, 1.8);
        effects.burstScaled(.cave_smoke, at, zero, 12, 1.1, 1.3);
    }
    for (0..8) |k| {
        const angle = @as(f32, @floatFromInt(k)) * std.math.tau / 8.0;
        const out = v(@cos(angle), 0, @sin(angle));
        const rim = area.walkingPoint(offset(at, out, 0.6 * Centipede.eruption.radius));
        if (!splash(effects, rim, area, 4, 1.05)) effects.burstScaled(.landing_dust, rim, out, 4, 0.9, 1.3);
    }
    for (centipede.middle - 1..centipede.middle + 2) |i| {
        const joint = c.body[i];
        if (!splash(effects, joint, area, 5, 0.95)) {
            effects.burstAt(.stone_chip, joint, zero, 4, 1.1);
            effects.burstScaled(.landing_dust, joint, zero, 3, 0.8, 1.2);
        }
    }
    const caught = !c.escaping and prey.vulnerable and
        combat.radialReach(at, prey.pos, Centipede.eruption.radius + prey.radius, area);
    return .{
        .tremor = .{ .at = at, .strength = 1.15 },
        .eruption = if (c.escaping) null else at,
        .hit = if (caught) .{ .damage = Centipede.eruption.damage, .away = faceToward(at, prey.pos, f.face), .crushing = true } else null,
    };
}

pub fn strike(f: *Foe, prey: Prey, area: *arena.Arena, effects: *fx.Effects) ?Hit {
    const c = &f.centipede_motion.?;
    const head = c.lead.frame(&c.body);
    const before = f.attackProgress();
    const blow = f.attack();
    const charging = blow.lunge > 0;
    f.timer -= tick;
    const progress = f.attackProgress();
    const snap = centipede.snapProgress(progress, charging);
    var hit: ?Hit = null;
    if (charging and !c.blocked and progress > centipede.charge_launch_progress) {
        const previous = centipede.chargeTravel(before);
        const step = centipede.chargeTravel(progress) - previous;
        c.arc = null;
        c.blocked = !c.move(offset(head.pos, f.face, blow.lunge * step), area);
        f.pos = c.body[centipede.middle];
        const traveled = distXZ(head.pos, c.body[c.lead.index(0)]);
        f.stride += traveled * f.tune().cadence;
        if (previous == 0 and traveled > 0 and !splash(effects, f.pos, area, 8, 0.8)) {
            effects.burstScaled(.landing_dust, f.pos, f.face.scale(-1), 9, 0.85, 1.3);
        }
    }
    if (snap >= centipede.snap_hit_progress and !f.landed and prey.vulnerable) {
        const next = c.lead.frame(&c.body);
        if (distXZ(next.pos, prey.pos) <= blow.reach and sameLevel(next.pos, prey.pos) and pincerSight(next.pos, prey.pos, area)) {
            const pose = f.centipedePose();
            var previous_pose = pose;
            previous_pose.snap = .{ .windup = before };
            const old = previous_pose.pincers(head, c.lead);
            const jaws = pose.pincers(next, c.lead);
            const radius = prey.radius + 0.04;
            for (old, jaws) |previous, current| {
                if (!calc.segmentReachesXZ(current[0], current[1], prey.pos, radius) and
                    !calc.segmentReachesXZ(current[1], current[2], prey.pos, radius) and
                    !calc.segmentReachesXZ(previous[2], current[2], prey.pos, radius)) continue;
                f.landed = true;
                hit = f.hitOf(blow, faceToward(next.pos, prey.pos, next.face));
                break;
            }
        }
    }
    if (snap >= centipede.snap_hit_progress and centipede.snapProgress(before, charging) < centipede.snap_hit_progress) {
        const next = c.lead.frame(&c.body);
        @import("game_props.zig").swing(effects, area, next.pos, next.face, blow.reach, 0.5);
    }
    return hit;
}

fn writhe(f: *Foe, age: f32, area: *arena.Arena, effects: *fx.Effects) void {
    const c = &f.centipede_motion.?;
    const strength = 1 - calc.ramp(age, 0, centipede.writhe_time);
    const breaks = [_]centipede.End{ .front, .back };
    const fluid = f.tune().fluid;
    c.surface();
    if (age <= tick) {
        const gap = c.body[centipede.middle].lerp(c.body[centipede.middle + 1], 0.5);
        const across = calc.dirXZ(c.body[centipede.middle + 1], c.body[centipede.middle]);
        for ([_]f32{ -1, 1 }) |side| effects.burst(fx.fluidKind(fluid), gap.add(v(0, 0.2, 0)), across.scale(side), 8, 0.7);
        for (0..6) |_| effects.drip(gap, 0.24, fluid);
        effects.stain(gap, across, 0.24, fluid, area);
    }
    if (strength == 0) return;
    const speed = Centipede.writhe_speed * strength * strength;
    for (breaks, 0..) |end, side| {
        const head = end.frame(&c.body);
        const sway: f32 = if ((f.fate >> @intCast(side)) & 1 == 0) 1 else -1;
        const phase = @as(f32, @floatFromInt(f.fate % 13)) + 2.1 * @as(f32, @floatFromInt(side));
        const heading = calc.Rotation.of(sway * 3.4 * @cos(age * 6.3 + phase) * tick).yaw(head.face);
        const next = offset(head.pos, heading, speed * tick);
        const reached = area.moveWithRadius(head.pos, next, centipede.girth);
        if (distXZ(reached, next) > arena.touch_eps) continue;
        const travel = distXZ(head.pos, next);
        c.leg_stride[side] += end.strideOver(travel);
        c.body[end.index(0)] = v(next.x, reached.y, next.z);
        for (1..end.half()) |distance| {
            const i = end.index(distance);
            if (Centipede.followChain(c.body[i], c.body[end.index(distance - 1)])) |behind| c.body[i] = area.moveWithRadius(c.body[i], behind, centipede.girth);
        }
        const stump = c.body[end.index(end.half() - 1)];
        const beat = age + 0.09 * @as(f32, @floatFromInt(side));
        if (@mod(beat, 0.18) < tick) effects.drip(stump, 0.2, fluid);
        if (@mod(beat, 0.35) < tick) effects.stain(stump, heading, 0.07 + 0.06 * strength, fluid, area);
    }
    f.stride += speed * tick * f.tune().cadence;
    f.pace = strength;
}

fn trail(effects: *fx.Effects, at: V, area: *const arena.Arena) void {
    if (!splash(effects, at, area, burrow_drops, 0.86)) effects.burstScaled(.landing_dust, at, zero, 4, 0.4, 1.2);
}

const splash = fx.splashAt;
pub const burrow_drops = 6;

test "a centipede tunneling back follows a lead before heading home" {
    const area = try @import("game_fixture.zig").arenaWith(&.{});
    defer area.destroy();
    var f = Foe.spawn(.twinned_centipede, calc.zero);
    f.home = v(-8, 0, 0);
    f.smell(v(8, 0, 0), 0);
    const hero = v(0, 0, 8);
    const toward_meal = escapeBody(&f, hero, area).?;
    try std.testing.expect(toward_meal[centipede.middle].x > 0);
    f.headHome();
    const toward_home = escapeBody(&f, hero, area).?;
    try std.testing.expect(toward_home[centipede.middle].x < 0);
}

test "a centipede escape cannot tunnel through a fog door" {
    var map = try map_format.parse(
        \\version: 8
        \\at: fog_door 0 0 w=3 top=2.4 boss=1
        \\at: mother_lantern 10 0 boss=1
    );
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const origin = v(0, 0, -2);
    const goal = v(0, 0, 8);
    const window = arena.terrain.Window.around(0, 3.5, 1, 1);
    const preferred = v(0, 0, 3.5);
    try std.testing.expect(findLanding(window, .{}, preferred, origin, 2, goal, goal, area) == null);
    area.clearDoors(0);
    try std.testing.expect(findLanding(window, .{}, preferred, origin, 2, goal, goal, area) != null);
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
            const whole = area.groundMap().floorWindow();
            const expected = findLanding(whole, .{}, preferred, origin, 1, origin, origin, area);
            const found = findFarLanding(preferred, origin, origin, origin, area);
            try std.testing.expect(expected != null);
            try std.testing.expectEqual(expected, found);
        }
    }
}

test "a centipede penned at both ends follows the wall out without snapping its head round" {
    const world = @import("world.zig");
    var map = world.World{ .floor_w = 60, .floor_d = 60 };
    defer map.deinit();
    const half = 1.5;
    arena.terrain.paint(&map, -14, 14, half, 2 * half, 4);
    arena.terrain.paint(&map, -14, 14, -2 * half, -half, 4);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&map);
    const goal = v(12, 0, 0);
    const seeds = 40;
    var stuck: usize = 0;
    for (0..seeds) |seed| {
        var prng = std.Random.DefaultPrng.init(seed);
        var f = Foe.spawn(.twinned_centipede, zero);
        f.face = v(0, 0, 1);
        f.state = .chase;
        f.centipede_motion = Centipede.init(&f, area);
        const c = &f.centipede_motion.?;
        c.enter(.surface);
        for (0..ticksOf(2)) |_| {
            area.startPursuits();
            const lead = c.lead;
            const before = lead.frame(&c.body).face;
            crawl(&f, goal, area, prng.random());
            try std.testing.expect(@abs(calc.angleXZ(before, lead.frame(&c.body).face)) < std.math.pi / 6.0);
            if (c.needsEscape()) {
                stuck += 1;
                break;
            }
        }
    }
    try std.testing.expect(stuck < seeds / 2);
}
