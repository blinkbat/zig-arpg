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
const Outcome = struct { hit: ?ai.Hit = null, tremor: ?ai.Tremor = null };

pub fn choose(f: *const Foe, hero: V, distance: f32, area: *arena.Arena) ?u8 {
    if (!combat.sameLevel(f.pos, hero) or !combat.clearTorso(f.pos, hero, area)) return null;
    const lash = @intFromEnum(toad.Move.lash);
    const slam = @intFromEnum(toad.Move.slam);
    if (f.recharge[lash] == 0 and distance <= foes.toad_blows.get(.lash).trigger * f.toad_build.size * toad.tongueLength(f.toad_recipe)) return lash;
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
    f.face = calc.turnToward(f.face, heading, 8 * tick);
    const gap = if (f.state == .returning) @as(f32, 0) else f.girth() + arena.actor_radius;
    if (f.stride == 0 and distance <= gap + 0.07) return;
    const t = f.tune();
    const before = f.stride;
    const next = @min(1, before + tick * t.cadence);
    const drive = calc.ease(next, toad.hop_start, toad.hop_end) - calc.ease(before, toad.hop_start, toad.hop_end);
    const step = @min(t.speed / t.cadence * drive, @max(0, distance - gap), calc.distXZ(f.pos, target));
    if (step > 0) {
        const offset = calc.offsetXZ(f.pos, heading, step);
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
        const delta = calc.distXZ(ground, hero);
        const heading = calc.faceToward(ground, hero, f.face);
        if (delta > 0.75) f.face = calc.turnToward(f.face, heading, 7.5 * tick);
        if (t > toad.launch) {
            const left = (toad.dive - @max(before, toad.launch)) * f.attack().tell;
            const step = @min(19 * tick, delta * @min(1, 1.45 * tick / left));
            ground = area.moveWithRadius(ground, calc.offsetXZ(ground, heading, step), f.girth());
        }
    }
    f.pos = area.walkingPoint(ground);
    f.pos.y += toad.leapHeight(t) * size;
}

pub fn impact(at: V, reach: f32, effects: *fx.Effects, area: *arena.Arena) void {
    for (0..18) |i| {
        const dir = calc.heading(@as(f32, @floatFromInt(i)) * std.math.tau / 18, 0);
        const rim = area.walkingPoint(calc.offsetXZ(at, dir, reach * 0.88));
        if (!combat.sameLevel(at, rim) or !combat.clearTorso(at, rim, area)) continue;
        if (!fx.splashAt(effects, rim, area, 5, 1.4)) effects.burstScaled(.landing_dust, rim, dir, 5, 1.55, 1.45);
    }
}

pub fn strike(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) Outcome {
    const before = f.attackProgress();
    const blow = f.attack();
    f.timer -= tick;
    const t = f.attackProgress();
    switch (f.toadMove()) {
        .lash => {
            if (before < toad.snap) {
                f.face = calc.turnToward(f.face, calc.faceToward(f.pos, prey.pos, f.face), 9.5 * tick);
                if (f.lash_aim) |*aim| aim.distance = calc.distXZ(f.pos, prey.pos);
            }
            if (t <= toad.snap or f.landed or !prey.vulnerable) return .{};
            const pose = f.toadPose(false);
            var past = pose;
            past.action = .attack(.lash, @max(before, toad.snap), 0);
            if (!lashes(past, pose, prey, area)) return .{};
            f.landed = true;
            return .{ .hit = f.hitOf(blow, calc.faceToward(f.pos, prey.pos, f.face)) };
        },
        .slam => {
            leap(f, prey.pos, before, t, area);
            if (f.timer > 0) return .{};
            const reach = blow.reach * f.toad_build.size;
            impact(f.pos, reach, effects, area);
            const caught = prey.vulnerable and calc.distXZ(f.pos, prey.pos) <= reach + prey.radius and
                combat.sameLevel(f.pos, prey.pos) and combat.clearTorso(f.pos, prey.pos, area);
            return .{
                .tremor = .{ .at = f.pos, .strength = 1.15 },
                .hit = if (caught) f.hitOf(blow, calc.faceToward(f.pos, prey.pos, f.face)) else null,
            };
        },
    }
}
