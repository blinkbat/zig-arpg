const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const ai = @import("foe_ai.zig");
const fx = @import("fx.zig");
const toad = @import("great_twinned_toad.zig");
const tick = @import("sim_time.zig").tick;
const Foe = foes.Foe;
const V = @import("raylib").Vector3;
const turn_rate = 2.35;
const linger = 0.55;

pub fn airborne(f: *const Foe) bool {
    if (f.state != .windup) return false;
    return switch (f.toadMove()) {
        .slam, .second_slam => f.attackProgress() > toad.launch,
        .topple => f.attackProgress() > toad.tip_back,
        .lash, .slaps, .flies => false,
    };
}

pub fn touchingDown(f: *const Foe) bool {
    return switch (f.toadMove()) {
        .slam, .second_slam, .topple => true,
        .lash, .slaps, .flies => false,
    };
}

pub fn gather(f: *Foe, blow: u8) void {
    f.stride = 0;
    f.lash_aim = null;
    f.slam_target = null;
    f.front_time = 0;
    f.double_slam = blow == foes.toadIndex(.slam) and f.atHalfHealth();
    f.long_lash = blow == foes.toadIndex(.lash) and f.atHalfHealth();
}

pub fn breakOff(f: *Foe) void {
    if (f.state == .windup) {
        f.cutShort(f.blow, f.attack().cooldown);
        if (f.toadMove() == .flies) f.swarm_cut = .{ .t = f.attackProgress() };
    }
    if (f.state == .recover and f.toadMove() == .topple and toad.Action.attack(.topple, 1, f.recoverProgress()).rolling > 0.5 * std.math.pi) turnAround(f);
    f.stride = 0;
}

// The fall leaves him drawn half a turn away from the way he faces.
fn turnAround(f: *Foe) void {
    f.face = f.face.negate();
}

pub fn followUp(f: *Foe) bool {
    if (f.timer > 0) return false;
    if (f.double_slam) {
        f.windUp(foes.toadIndex(.second_slam));
        return true;
    }
    if (f.toadMove() == .topple) turnAround(f);
    return false;
}

pub fn bleed(f: *const Foe, hero: V, direction: V, wound: struct { spray: usize, power: f32, hard: bool }, effects: *fx.Effects) void {
    const out = calc.faceToward(f.pos, hero, direction.negate());
    const skin = calc.offsetXZ(f.pos, out, f.girth() * 1.12);
    const at = skin.add(.init(0, 1.1 * f.marks().lock, 0));
    effects.burstScaled(fx.fluidKind(f.tune().fluid), at.subtract(.init(0, 0.68, 0)), out, wound.spray, wound.power * 1.6, 2.8);
    effects.spurtScaled(.toad_bleed, at, out.add(.init(0, 0.34, 0)), if (wound.hard) 1.45 else 1.15, 2.15);
    if (!wound.hard) return;
    const side = calc.leftXZ(out);
    for ([_]f32{ -1.3, 1.3 }) |s| effects.spurtScaled(.toad_bleed, at, out.add(side.scale(s)), 1.12, 1.75);
}

pub fn updateScuttle(f: *Foe, previous: V) void {
    const grounded = f.state.traveling() and f.stride == 0;
    const rate = if (grounded) calc.dotXZ(calc.rightXZ(previous), f.face) / tick else 0;
    f.toad_scuttle.advance(rate, tick);
}

pub fn watchFront(f: *Foe, hero: V, area: *arena.Arena) void {
    const slap = foes.toad_blows.get(.slaps);
    const watching = f.state == .chase or (f.state == .recover and f.toadMove() != .topple);
    f.front_time = if (watching and combat.torsoStrike(f.pos, f.face, hero, slap.trigger * f.toad_build.size, slap.zone.arc, area))
        @min(linger, f.front_time + tick)
    else
        0;
}

pub fn choose(f: *const Foe, hero: V, distance: f32, area: *arena.Arena) ?u8 {
    if (!combat.sameLevel(f.pos, hero)) return null;
    const blow = candidate(f, hero, distance) orelse return null;
    return if (combat.clearTorso(f.pos, hero, area)) blow else null;
}

fn candidate(f: *const Foe, hero: V, distance: f32) ?u8 {
    const front = calc.dotXZ(f.face, calc.dirXZ(f.pos, hero));
    const rear = foes.toad_blows.get(.topple);
    if (front <= -rear.zone.arc and distance <= rear.trigger * f.toad_build.size and f.ready(toad.Move, .topple)) return foes.toadIndex(.topple);
    if (front < 0.42) return null;
    const slaps = foes.toad_blows.get(.slaps);
    const close = distance <= slaps.trigger * f.toad_build.size;
    if (close and f.ready(toad.Move, .slaps)) {
        if (front >= slaps.zone.arc and f.front_time >= linger) return foes.toadIndex(.slaps);
        return null;
    }
    const flies = foes.toad_blows.get(.flies);
    if (f.atHalfHealth() and front >= flies.zone.arc and distance <= flies.trigger and f.ready(toad.Move, .flies)) return foes.toadIndex(.flies);
    if (!close and f.ready(toad.Move, .lash) and distance <= foes.toad_blows.get(.lash).trigger * f.toad_build.size * toad.tongueLength(f.toad_recipe)) return foes.toadIndex(.lash);
    if (f.ready(toad.Move, .slam) and distance <= foes.toad_blows.get(.slam).trigger) return foes.toadIndex(.slam);
    return null;
}

pub fn pursue(f: *Foe, goal: V, area: *arena.Arena, random: std.Random, effects: *fx.Effects) void {
    const distance = calc.distXZ(f.pos, goal);
    if (f.stride == 0 and f.state == .chase) {
        if (choose(f, goal, distance, area)) |blow| {
            f.windUp(blow);
            if (f.toadMove() == .lash) f.lash_aim = .roll(random, distance);
            return;
        }
    }
    const target = area.pursuitTarget(f.pos, goal, false, &f.pursuit);
    const outlook = ai.outlook(f, target, goal);
    const heading = calc.faceToward(f.pos, outlook, f.face);
    f.turnTo(outlook, toad.Scuttle.turn_rate);
    if (f.stride == 0 and calc.dotXZ(f.face, heading) < 0.65) return;
    if (f.stride == 0 and f.state == .chase and f.front_time > 0 and f.ready(toad.Move, .slaps)) return;
    const gap = if (f.state == .chase) f.girth() + arena.actor_radius else @as(f32, 0);
    if (f.stride == 0 and distance <= gap + 0.07) return;
    const t = f.tune();
    const before = f.stride;
    const next = @min(1, before + tick * t.cadence);
    const drive = calc.ease(next, toad.hop_start, toad.hop_end) - calc.ease(before, toad.hop_start, toad.hop_end);
    const step = @min(t.speed / t.cadence * drive, @max(0, distance - gap), calc.distXZ(f.pos, target));
    if (step > 0) {
        const offset = calc.offsetXZ(f.pos, f.face, step);
        f.pos = area.moveWithRadius(f.pos, offset, f.girth());
    }
    if (before < toad.hop_end and next >= toad.hop_end) {
        if (!fx.splashAt(effects, f.pos, area, 6, 0.7)) effects.burst(.landing_dust, f.pos, f.face.negate(), 5, 0.5);
    }
    f.stride = if (next == 1) 0 else next;
}

fn lashes(previous: toad.Pose, current: toad.Pose, prey: ai.Prey, area: *arena.Arena) bool {
    if (!combat.clearLevelTorso(current.pos, prey.pos, area)) return false;
    for (toad.head_order) |paired| {
        const past = previous.tongue(paired);
        const now = current.tongue(paired);
        if (prey.touchedBy(past.tip(), now.tip(), now.tip_radius)) return true;
        for (now.path[1..], now.path[0 .. now.path.len - 1], past.path[1..]) |slice, prior, old| {
            if (prey.touchedBy(prior.at, slice.at, slice.w) or prey.touchedBy(old.at, slice.at, slice.w)) return true;
        }
    }
    return false;
}

fn leap(f: *Foe, hero: V, before: f32, t: f32, area: *arena.Arena) void {
    const size = f.toad_build.size;
    f.velocity = V.init(0, 0, 0);
    f.fall = 0;
    var ground = f.pos;
    ground.y -= toad.leapHeight(before) * size;
    if (before < toad.dive) {
        const second = f.toadMove() == .second_slam;
        const commit: f32 = if (second) toad.second_commit else toad.commit;
        if (before < commit and t >= commit) f.slam_target = hero;
        const target = f.slam_target orelse hero;
        const delta = calc.distXZ(ground, target);
        const heading = calc.faceToward(ground, target, f.face);
        if (delta > 0.75) f.face = calc.turnToward(f.face, heading, turn_rate * tick);
        if (t > toad.launch) {
            const left = (toad.dive - @max(before, toad.launch)) * f.attack().tell;
            const speed: f32 = if (second) toad.second_leap_speed else toad.leap_speed;
            const step = @min(speed * tick, delta * @min(1, 1.45 * tick / left));
            ground = area.moveWithRadius(ground, calc.offsetXZ(ground, heading, step), f.girth());
        }
    }
    f.pos = area.walkingPoint(ground);
    f.pos.y += toad.leapHeight(t) * size;
}

const clods = ai.Dust{ .count = 5, .splash = 1.4, .speed = 1.55, .size = 1.45 };

pub fn impact(at: V, reach: f32, effects: *fx.Effects, area: *arena.Arena) void {
    clods.ring(at, 0.88 * reach, 18, 1, effects, area);
}

pub fn thrash(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) ?ai.Hit {
    const t = f.recoverProgress();
    const dt = tick / f.attack().recover;
    for (toad.Thrash.beats) |beat| {
        if (t < beat.peak + 0.02 or t - dt >= beat.end()) continue;
        const side = f.toadPose(false).thrashingSide(beat.side);
        const outward = calc.rightXZ(f.face).scale(beat.side);
        if (t >= beat.end()) {
            const foot = area.walkingPoint(side[side.len - 1]);
            if (combat.clearLevelTorso(f.pos, foot, area))
                clods.kick(foot, outward, 0.55, effects, area);
        }
        if (f.landed or !prey.vulnerable or !combat.sameLevel(f.pos, prey.pos)) return null;
        if (calc.dotXZ(outward, prey.pos.subtract(f.pos)) < 0.85 * f.girth()) return null;
        for (side[0 .. side.len - 1], side[1..]) |a, b| {
            if (!calc.segmentReachesXZ(a, b, prey.pos, prey.radius + toad.Thrash.radius * f.toad_build.size)) continue;
            if (!combat.clearTorso(f.pos, prey.pos, area)) return null;
            f.landed = true;
            return .{ .damage = toad.Thrash.damage, .crushing = false, .away = calc.faceToward(f.pos, prey.pos, outward) };
        }
    }
    return null;
}

pub fn strike(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) ai.Strike {
    const before = f.attackProgress();
    const blow = f.attack();
    f.timer -= tick;
    const t = f.attackProgress();
    switch (f.toadMove()) {
        .lash => {
            const start = f.toadProgress(before);
            const wriggling = f.long_lash and start >= 1;
            var past = f.toadPose(false);
            const heading = calc.faceToward(f.pos, prey.pos, f.face);
            if (start < toad.snap) {
                f.turnTo(prey.pos, turn_rate);
                if (f.lash_aim) |*aim| aim.distance = calc.distXZ(f.pos, prey.pos);
            } else if (wriggling and calc.dotXZ(f.face, heading) > 0.5) {
                f.turnTo(prey.pos, 0.72);
                if (f.lash_aim) |*aim| {
                    const delta = calc.distXZ(f.pos, prey.pos) - aim.distance;
                    aim.distance += std.math.clamp(delta, -1.2 * tick, 1.2 * tick);
                }
            }
            if (f.toadProgress(t) <= toad.snap) return .{};
            const pose = f.toadPose(false);
            past.action = .attack(.lash, @max(start, toad.snap), 0);
            const caught = !f.landed and prey.vulnerable and lashes(past, pose, prey, area);
            for (toad.head_order) |paired| {
                const tongue = pose.tongue(paired);
                @import("game_props.zig").sweep(effects, area, f.pos, past.tongue(paired).tip(), tongue.tip(), tongue.tip_radius);
            }
            if (!caught) return .{};
            f.landed = true;
            var hit = f.hitOf(blow, calc.faceToward(f.pos, prey.pos, f.face));
            if (wriggling) hit.damage = toad.wriggle_damage;
            return .{ .hit = hit };
        },
        .slaps => {
            const beat = toad.Slap.at(t);
            if (t <= beat.start() or before >= beat.end) return .{};
            if (before <= beat.start()) f.landed = false;
            defer if (t >= beat.end) {
                const palm = area.walkingPoint(f.toadPose(false).slapEdge(beat.side)[0]);
                const props = @import("game_props.zig");
                if (!props.blockedSlam(effects, area, f.pos, palm)) {
                    if (combat.sameLevel(f.pos, palm)) clods.kick(palm, calc.leftXZ(f.face).scale(-beat.side), 0.62, effects, area);
                    props.blast(effects, area, palm, toad.Slap.radius * f.toad_build.size);
                }
            };
            if (f.landed or !prey.vulnerable or !combat.sameLevel(f.pos, prey.pos)) return .{};
            const pose = f.toadPose(false);
            var past = pose;
            past.action = .attack(.slaps, before, 0);
            const a = past.slapEdge(beat.side);
            const b = pose.slapEdge(beat.side);
            const radius = toad.Slap.radius * f.toad_build.size;
            if (!prey.touchedBy(a[0], b[0], radius) and !prey.touchedBy(b[0], b[1], radius) and !prey.touchedBy(a[1], b[1], radius)) return .{};
            if (!combat.clearTorso(f.pos, prey.pos, area)) return .{};
            f.landed = true;
            return .{ .hit = f.hitOf(blow, calc.faceToward(f.pos, prey.pos, f.face)) };
        },
        .flies => {
            const heading = calc.faceToward(f.pos, prey.pos, f.face);
            if (t < toad.Swarm.release) {
                f.turnTo(prey.pos, turn_rate);
                return .{};
            }
            if (t < toad.Swarm.fade_start and calc.dotXZ(f.face, heading) > 0.3)
                f.turnTo(prey.pos, toad.Swarm.turn_rate);
            if (!prey.vulnerable or @floor(t * toad.Swarm.pulses) == @floor(before * toad.Swarm.pulses)) return .{};
            const delta = prey.pos.subtract(f.pos);
            const along = calc.dotXZ(delta, f.face);
            if (along <= 0 or along > blow.reach) return .{};
            if (@abs(calc.dotXZ(delta, calc.leftXZ(f.face))) > toad.Swarm.width(along) + prey.radius) return .{};
            var hit = f.hitOf(blow, f.face);
            hit.delivery = .swarm;
            hit.damage = toad.Swarm.damage(t, along, blow.damage);
            if (hit.damage == 0) return .{};
            if (!combat.clearLevelTorso(f.pos, prey.pos, area)) return .{};
            return .{ .hit = hit };
        },
        .topple, .slam, .second_slam => {
            const backward = f.toadMove() == .topple;
            if (backward) {
                const travel = calc.ease(t, toad.tip_back, 1) - calc.ease(before, toad.tip_back, 1);
                if (travel > 0) {
                    const next = calc.offsetXZ(f.pos, f.face, -travel * toad.topple_step * f.toad_build.size);
                    f.pos = area.walkingPoint(area.moveWithRadius(f.pos, next, f.girth()));
                }
            } else leap(f, prey.pos, before, t, area);
            if (f.timer > 0) return .{};
            const reach = blow.reach * f.toad_build.size;
            impact(f.pos, reach, effects, area);
            if (!backward) {
                const pose = f.toadPose(false);
                for ([_]f32{ -1, 1 }) |side| {
                    const palm = area.walkingPoint(pose.slapEdge(side)[0]);
                    if (combat.clearLevelTorso(f.pos, palm, area)) clods.kick(palm, calc.dirXZ(f.pos, palm), 0.81, effects, area);
                }
            }
            const caught = prey.vulnerable and combat.radialReach(f.pos, prey.pos, reach + prey.radius, area);
            @import("game_props.zig").blast(effects, area, f.pos, reach);
            if (backward) f.landed = caught;
            return .{
                .tremor = .{ .at = f.pos, .strength = if (backward) 0.85 else 1.15 },
                .hit = if (caught) f.hitOf(blow, calc.faceToward(f.pos, prey.pos, if (backward) f.face.negate() else f.face)) else null,
            };
        },
    }
}
