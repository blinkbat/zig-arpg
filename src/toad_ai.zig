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

pub fn updateScuttle(f: *Foe, previous: V) void {
    const grounded = (f.state == .chase or f.state == .returning) and f.stride == 0;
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
    if (!combat.sameLevel(f.pos, hero) or !combat.clearTorso(f.pos, hero, area)) return null;
    const front = calc.dotXZ(f.face, calc.dirXZ(f.pos, hero));
    const rear = foes.toad_blows.get(.topple);
    if (front <= -rear.zone.arc and distance <= rear.trigger * f.toad_build.size and f.recharge[foes.toadIndex(.topple)] == 0) return foes.toadIndex(.topple);
    if (front < 0.42) return null;
    const slaps = foes.toad_blows.get(.slaps);
    const close = distance <= slaps.trigger * f.toad_build.size;
    if (close and f.recharge[foes.toadIndex(.slaps)] == 0) {
        if (front >= slaps.zone.arc and f.front_time >= linger) return foes.toadIndex(.slaps);
        return null;
    }
    const flies = foes.toad_blows.get(.flies);
    if (f.toadEnraged() and front >= flies.zone.arc and distance <= flies.trigger and f.recharge[foes.toadIndex(.flies)] == 0) return foes.toadIndex(.flies);
    const lash = foes.toadIndex(.lash);
    const slam = foes.toadIndex(.slam);
    if (!close and f.recharge[lash] == 0 and distance <= foes.toad_blows.get(.lash).trigger * f.toad_build.size * toad.tongueLength(f.toad_recipe)) return lash;
    if (f.recharge[slam] == 0 and distance <= foes.toad_blows.get(.slam).trigger) return slam;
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
    const heading = calc.faceToward(f.pos, target, f.face);
    f.face = calc.turnToward(f.face, heading, toad.Scuttle.turn_rate * tick);
    if (f.stride == 0 and calc.dotXZ(f.face, heading) < 0.65) return;
    if (f.stride == 0 and f.state == .chase and f.front_time > 0 and f.recharge[foes.toadIndex(.slaps)] == 0) return;
    const gap = if (f.state == .returning) @as(f32, 0) else f.girth() + arena.actor_radius;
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

fn crosses(a: V, b: V, radius: f32, prey: ai.Prey) bool {
    const near = calc.closestPointXZ(a, b, prey.pos, 0, 1);
    const dy = near.y - prey.pos.y;
    return dy >= -radius and dy <= combat.hero_height + radius and calc.distXZ(near, prey.pos) <= radius + prey.radius;
}

fn lashes(previous: toad.Pose, current: toad.Pose, prey: ai.Prey, area: *arena.Arena) bool {
    if (!combat.sameLevel(current.pos, prey.pos) or !combat.clearTorso(current.pos, prey.pos, area)) return false;
    for ([_]bool{ true, false }) |paired| {
        const past = previous.tongue(paired);
        const now = current.tongue(paired);
        if (crosses(past.tip(), now.tip(), now.tip_radius, prey)) return true;
        for (now.path[1..], now.path[0 .. now.path.len - 1], past.path[1..]) |slice, prior, old| {
            if (crosses(prior.at, slice.at, slice.w, prey) or crosses(old.at, slice.at, slice.w, prey)) return true;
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
        const commit: f32 = if (second) 0.78 else toad.commit;
        if (before < commit and t >= commit) f.slam_target = hero;
        const target = f.slam_target orelse hero;
        const delta = calc.distXZ(ground, target);
        const heading = calc.faceToward(ground, target, f.face);
        if (delta > 0.75) f.face = calc.turnToward(f.face, heading, turn_rate * tick);
        if (t > toad.launch) {
            const left = (toad.dive - @max(before, toad.launch)) * f.attack().tell;
            const speed: f32 = if (second) 25 else 19;
            const step = @min(speed * tick, delta * @min(1, 1.45 * tick / left));
            ground = area.moveWithRadius(ground, calc.offsetXZ(ground, heading, step), f.girth());
        }
    }
    f.pos = area.walkingPoint(ground);
    f.pos.y += toad.leapHeight(t) * size;
}

fn kickUp(at: V, dir: V, strength: f32, effects: *fx.Effects, area: *arena.Arena) void {
    if (!fx.splashAt(effects, at, area, 5, 1.4 * strength)) effects.burstScaled(.landing_dust, at, dir, 5, 1.55 * strength, 1.45 * strength);
}

pub fn impact(at: V, reach: f32, effects: *fx.Effects, area: *arena.Arena) void {
    for (0..18) |i| {
        const dir = calc.heading(@as(f32, @floatFromInt(i)) * std.math.tau / 18, 0);
        const rim = area.walkingPoint(calc.offsetXZ(at, dir, reach * 0.88));
        if (!combat.sameLevel(at, rim) or !combat.clearTorso(at, rim, area)) continue;
        kickUp(rim, dir, 1, effects, area);
    }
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
            if (combat.sameLevel(f.pos, foot) and combat.clearTorso(f.pos, foot, area))
                kickUp(foot, outward, 0.55, effects, area);
        }
        if (f.landed or !prey.vulnerable or !combat.sameLevel(f.pos, prey.pos)) return null;
        if (calc.dotXZ(outward, prey.pos.subtract(f.pos)) < 0.85 * f.girth()) return null;
        for (side[0 .. side.len - 1], side[1..]) |a, b| {
            if (!calc.segmentReachesXZ(a, b, prey.pos, prey.radius + 0.46 * f.toad_build.size)) continue;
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
                f.face = calc.turnToward(f.face, heading, turn_rate * tick);
                if (f.lash_aim) |*aim| aim.distance = calc.distXZ(f.pos, prey.pos);
            } else if (wriggling and calc.dotXZ(f.face, heading) > 0.5) {
                f.face = calc.turnToward(f.face, heading, 0.72 * tick);
                if (f.lash_aim) |*aim| {
                    const delta = calc.distXZ(f.pos, prey.pos) - aim.distance;
                    aim.distance += std.math.clamp(delta, -1.2 * tick, 1.2 * tick);
                }
            }
            if (f.toadProgress(t) <= toad.snap or f.landed or !prey.vulnerable) return .{};
            const pose = f.toadPose(false);
            past.action = .attack(.lash, @max(start, toad.snap), 0);
            if (!lashes(past, pose, prey, area)) return .{};
            f.landed = true;
            var hit = f.hitOf(blow, calc.faceToward(f.pos, prey.pos, f.face));
            if (wriggling) hit.damage = toad.wriggle_damage;
            return .{ .hit = hit };
        },
        .slaps => {
            const beat = toad.Slap.at(t);
            if (t <= beat.start() or before >= beat.end) return .{};
            if (before <= beat.start()) f.landed = false;
            if (t >= beat.end) {
                const palm = area.walkingPoint(f.toadPose(false).slapEdge(beat.side)[0]);
                if (combat.sameLevel(f.pos, palm) and combat.clearTorso(f.pos, palm, area))
                    kickUp(palm, calc.leftXZ(f.face).scale(-beat.side), 0.62, effects, area);
            }
            if (f.landed or !prey.vulnerable or !combat.sameLevel(f.pos, prey.pos)) return .{};
            const pose = f.toadPose(false);
            var past = pose;
            past.action = .attack(.slaps, before, 0);
            const a = past.slapEdge(beat.side);
            const b = pose.slapEdge(beat.side);
            const radius = 0.235 * f.toad_build.size;
            if (!crosses(a[0], b[0], radius, prey) and !crosses(b[0], b[1], radius, prey) and !crosses(a[1], b[1], radius, prey)) return .{};
            if (!combat.clearTorso(f.pos, prey.pos, area)) return .{};
            f.landed = true;
            return .{ .hit = f.hitOf(blow, calc.faceToward(f.pos, prey.pos, f.face)) };
        },
        .flies => {
            const heading = calc.faceToward(f.pos, prey.pos, f.face);
            if (t < toad.Swarm.release) {
                f.face = calc.turnToward(f.face, heading, turn_rate * tick);
                return .{};
            }
            if (t < toad.Swarm.fade_start and calc.dotXZ(f.face, heading) > 0.3)
                f.face = calc.turnToward(f.face, heading, toad.Swarm.turn_rate * tick);
            if (!prey.vulnerable or @floor(t * toad.Swarm.pulses) == @floor(before * toad.Swarm.pulses)) return .{};
            const delta = prey.pos.subtract(f.pos);
            const along = calc.dotXZ(delta, f.face);
            if (along <= 0 or along > blow.reach) return .{};
            if (@abs(calc.dotXZ(delta, calc.leftXZ(f.face))) > toad.Swarm.width(along) + prey.radius) return .{};
            var hit = f.hitOf(blow, f.face);
            hit.damage = toad.Swarm.damage(t, along, blow.damage);
            if (hit.damage == 0) return .{};
            if (!combat.sameLevel(f.pos, prey.pos) or !combat.clearTorso(f.pos, prey.pos, area)) return .{};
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
            const caught = prey.vulnerable and calc.distXZ(f.pos, prey.pos) <= reach + prey.radius and
                combat.sameLevel(f.pos, prey.pos) and combat.clearTorso(f.pos, prey.pos, area);
            if (backward) f.landed = caught;
            return .{
                .tremor = .{ .at = f.pos, .strength = if (backward) 0.85 else 1.15 },
                .hit = if (caught) f.hitOf(blow, calc.faceToward(f.pos, prey.pos, if (backward) f.face.negate() else f.face)) else null,
            };
        },
    }
}
