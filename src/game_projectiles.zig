const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const progression = @import("progression.zig");
const game_attack = @import("game_attack.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_hook = @import("game_hook.zig");
const props = @import("game_props.zig");
const game_surroundings = @import("game_surroundings.zig");
const projectiles = @import("projectile.zig");
const foe_model = @import("foe.zig");
const foe_kind = @import("foe_kind.zig");
const arena = @import("arena.zig");
const bow = @import("bow.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const fissure = @import("fissure.zig");
const hazard_model = @import("lantern_hazards.zig");
const hero_action = @import("hero_action.zig");
const slime_model = @import("slime.zig");
const sim_time = @import("sim_time.zig");
const calc = @import("calc.zig");

const Game = game.Game;
const pitch = @import("pitch.zig");
const Arrow = projectiles.Arrow;
const BowShot = projectiles.BowShot;
const Firebolt = projectiles.Firebolt;
const Flight = projectiles.Flight;
const Foe = foe_model.Foe;
pub const Sparks = struct { count: usize, power: f32 };
const Spine = projectiles.Spine;
const V = rl.Vector3;
const arrow_sparks = Sparks{ .count = 5, .power = 0.42 };
const ricochet_sparks = Sparks{ .count = 9, .power = 0.55 };
const bolt_sparks = Sparks{ .count = 11, .power = 0.84 };
pub const deadeye_speed_scale = hero_action.percentFactor(Capstone.deadeye_bonus_percent, false);
const spine_cover_sparks = Sparks{ .count = 7, .power = 0.52 };
const spine_hit_sparks = Sparks{ .count = 5, .power = 0.47 };
const spine_launch_sparks = Sparks{ .count = 6, .power = 0.39 };
const tick = sim_time.tick;
const v = V.init;
const zero = calc.zero;
const Capstone = progression.Capstone;

pub fn fireArrow(g: *Game, shot: *const BowShot, area: *arena.Arena) void {
    if (!g.spendArrow()) return;
    @import("sound_bank.zig").emit(.bow_shot);
    game_harm.jolt(&g.feel, .{ .high = shot.weight.rumble });
    const arrow = nocked(g, shot);
    if (!launch(&g.fx, bowBore(g, arrow), arrow.flight.tip, arrow.flight.dir.negate(), .arrow, area).clear) return;
    g.shots.appendAssumeCapacity(arrow);
}

fn nocked(g: *const Game, shot: *const BowShot) Arrow {
    const weapon = if (g.current.weapon.isBow()) g.current.weapon else progression.Item.bow;
    var arrow = Arrow{
        .weapon = weapon,
        .flight = .{ .tip = bow.nockAt(g.bowShelf(), g.bow_direction, shot.pull), .dir = g.bow_direction },
        .shot = shot,
        .aimed = g.target != null,
        .reach_scale = g.bowReach(),
        .speed_scale = if (g.traveler.passives.hasCapstone(.deadeye)) deadeye_speed_scale else 1,
    };
    arrow.take(g.arrowCharge());
    return arrow;
}

fn bowBore(g: *const Game, arrow: Arrow) V {
    return v(g.pos.x, arrow.flight.tip.y, g.pos.z);
}

pub fn chargedCourse(g: *const Game, area: *arena.Arena) Arrow.Course {
    const arrow = nocked(g, &hero_action.charged_shot);
    return if (area.clearStrike(bowBore(g, arrow), arrow.flight.tip)) arrow.course(g.foes, area) else .{};
}

pub fn sparksAt(effects: *fx.Effects, at: V, dir: V, sparks: Sparks) void {
    effects.burstAt(.spark, at, dir, sparks.count, sparks.power);
}

pub fn advanceWithoutHits(g: *Game, before: V, area: *arena.Arena) void {
    advanceProjectiles(g, before, area, false);
    game_surroundings.advanceGas(g, area, false);
}

pub fn advanceProjectiles(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    advanceArrows(g, area, can_hit);
    advanceFirebolts(g, area, can_hit);
    @import("firebomb.zig").advance(g, area, can_hit);
    game_hook.advance(g, area, can_hit);
    advanceSpines(g, before, area, can_hit);
    advanceQuarrels(g, before, area, can_hit);
    advanceFissures(g, area, can_hit);
    advanceFireballs(g, before, area, can_hit);
    advanceHazards(g, area, can_hit);
    advanceFungi(g, area, can_hit);
    advancePods(g, area, can_hit);
    pitch.advance(g, area, can_hit);
}

fn hazardTarget(g: *const Game, can_hit: bool) ?hazard_model.Target {
    if (!can_hit or g.state != .playing or game_harm.protected(g)) return null;
    return .{
        .pos = g.pos,
        .radius = g.bodyRadius(),
        .vulnerable = game_harm.vulnerable(g),
        .dodging = g.current.action == .roll or g.climb != null,
    };
}

pub fn advanceFungi(g: *Game, area: *arena.Arena, can_hit: bool) void {
    const out = g.fungi.step(hazardTarget(g, can_hit), area, &g.fx);
    if (out.puff_damage != 0 and out.struck == null) game_harm.hurtByCloud(g, out.puff_damage, area);
    for (out.gas.constSlice()) |at| game_surroundings.releaseGas(g, .spores, at, area);
    if (out.tremor) |tremor| game_harm.groundImpact(g, tremor);
    const struck = out.struck orelse return;
    game_harm.receiveHit(g, null, struck.blow.hit(struck.away), area);
}

pub fn hazardFoes(g: *Game, can_hit: bool, count: usize) []Foe {
    if (!can_hit or count == 0) return &.{};
    return if (count == 1) g.foes else g.foes[0..Foe.liveEnd(g.foes)];
}

pub fn advancePods(g: *Game, area: *arena.Arena, can_hit: bool) void {
    const foes = hazardFoes(g, can_hit, g.pods.pods.len);
    const volley = foe_model.shambler_blows.get(.volley);
    const out = g.pods.step(hazardTarget(g, can_hit), foes, area, &g.fx);
    for (out.splashes.constSlice()) |splash| {
        game_surroundings.catchKegs(splash.foot, splash.reach, area);
        if (can_hit) game_surroundings.hurtFoesIn(g, .{ .splash = splash }, volley.damage, area);
        props.blast(&g.fx, area, splash.foot, splash.reach);
    }
    if (out.tremor) |tremor| game_harm.groundImpact(g, tremor);
    if (out.struck) |away| game_harm.receiveHit(g, null, volley.hit(away), area);
}

pub fn advanceHazards(g: *Game, area: *arena.Arena, can_hit: bool) void {
    const foes = hazardFoes(g, can_hit, g.hazards.gobs.len);
    const spit = foe_model.Lantern.blows.get(.spit);
    const out = g.hazards.step(hazardTarget(g, can_hit), foes, area, &g.fx);
    if (can_hit) {
        for (out.splashes.constSlice()) |splash| game_surroundings.hurtFoesIn(g, .{ .splash = splash }, spit.damage, area);
        if (out.sears) searFoes(g, area);
    }
    for (out.landings.constSlice()) |foot| props.blast(&g.fx, area, foot, hazard_model.Gob.splash);
    if (out.struck) |away| game_harm.receiveHit(g, null, spit.hit(away), area);
    if (out.burn != 0 and g.state == .playing) {
        game_harm.hurt(g, out.burn, .{ .exposure = spit.damage_type }, area);
        g.fx.burst(.goo, g.pos, zero, 6, 0.4);
        game_harm.jolt(&g.feel, .{ .shake = 0.12, .low = 0.25, .high = 0.2 });
    }
    if (out.snared) {
        if (g.current.action != .stagger) g.endAction();
        g.queue.clear();
        game_harm.jolt(&g.feel, .{ .shake = 0.2, .low = 0.5, .high = 0.35 });
    }
}

fn searFoes(g: *Game, area: *arena.Arena) void {
    var newborn = std.StaticBitSet(foe_kind.max_slots).initEmpty();
    for (g.foes, 0..) |*foe, i| {
        if (foe.hp == 0 or newborn.isSet(i) or foe.tune().gait == .float) continue;
        const pool = g.hazards.poolUnder(foe, i, area) orelse continue;
        g.fx.burst(.goo, foe.pos, zero, 6, 0.4);
        if (game_foes.hurtFoeFrom(g, i, hazard_model.foe_burn_damage, null, pool.pos, false, area)) |child| newborn.set(child);
    }
}

fn passFires(g: *Game, from: V, to: V, shot: arena.Arena.Seeker, area: *arena.Arena) arena.Arena.Passage {
    var passage = area.firesCrossed(from, to, shot);
    while (passage.nextSwitched()) |i| {
        const fire = area.braziers()[i];
        area.setBurning(i, !fire.burning);
        const heart = fire.catches().?.heart();
        if (!fire.burning) g.fx.cinders(heart, zero, 14, 0.9) else g.fx.chill(heart, zero, 7, 16);
    }
    return passage;
}

pub fn landShot(g: *Game, hit: projectiles.ProjectileHit, effect: combat.HitEffect, damage: f64, direction: V, landed: combat.Feedback, area: *arena.Arena) void {
    g.foes[hit.index].sniped = true;
    game_attack.landWeaponHit(g, hit.index, effect, damage, hit.contact.body, direction, landed, area);
}

fn trailCharge(g: *Game, arrow: *const Arrow) void {
    const element = arrow.carries() orelse return;
    const at = arrow.flight.tip;
    if (arrow.flight.stopped != null) return switch (element) {
        .fire => g.fx.cinders(at, arrow.flight.dir.negate(), 9, 0.9),
        .frost => g.fx.chill(at, arrow.flight.dir.negate(), 3, 10),
    };
    const drift = arrow.flight.dir.scale(1.1);
    switch (element) {
        .fire => g.fx.cinders(at, drift, 1, 0.3),
        .frost => g.fx.chill(at, drift, 0, 1),
    }
}

pub fn advanceArrows(g: *Game, area: *arena.Arena, can_hit: bool) void {
    const foes: []const Foe = if (can_hit) g.foes else &.{};
    var i = g.shots.len;
    while (projectiles.nextFlying(&g.shots, &i, Arrow.fade_time)) |arrow| {
        const shot = arrow.shot;
        const from = arrow.flight.tip;
        const outcome = arrow.advance(foes, area);
        const passage = passFires(g, from, arrow.flight.tip, arrow.seeker(), area);
        arrow.crossed(&passage, foes, area);
        if (arrow.burning()) {
            area.kindleKegs(from, arrow.flight.tip, arena.Keg.brush);
            pitch.spark(g, from, arrow.flight.tip, area);
        }
        props.shot(&g.fx, area, from, arrow.flight.tip, Flight.tip_radius);
        trailCharge(g, arrow);
        switch (outcome) {
            .clear => {},
            .ricochet => |at| sparksAt(&g.fx, at, arrow.flight.dir, ricochet_sparks),
            .cover => sparksAt(&g.fx, arrow.flight.tip, arrow.flight.dir.negate(), arrow_sparks),
            .foe => |hit| {
                const direction = arrow.flight.headingXZ();
                const weight = shot.weight;
                var effect = weight.hit;
                effect.ignites_pitch = arrow.burning();
                effect.fire += hero_action.flameBonus(arrow.weapon, arrow.burning());
                if (effect.fire > 0) effect.buildup = .burning;
                if (arrow.weapon == .black_widow) effect.buildup = .poison;
                landShot(g, hit, effect, g.traveler.stats.weaponDamage(arrow.weapon, weight.damage), direction, shot.feedback, area);
            },
        }
    }
}

const bolt_radius = 0.06;

pub fn clearLaunch(effects: *fx.Effects, bore: V, tip: V, back: V, sparks: Sparks, area: *arena.Arena) bool {
    const end = Flight.blockedTip(bore, tip, area) orelse return true;
    sparksAt(effects, end, back, sparks);
    return false;
}

fn launch(effects: *fx.Effects, bore: V, tip: V, back: V, shot: std.meta.Tag(arena.Arena.Seeker), area: *arena.Arena) struct { clear: bool, end: V } {
    const blocked = Flight.blockedTip(bore, tip, area);
    const end = blocked orelse tip;
    if (shot == .firebolt) area.kindleKegs(bore, end, arena.Keg.brush);
    props.shot(effects, area, bore, end, if (shot == .firebolt) bolt_radius else Flight.tip_radius);
    if (blocked != null) sparksAt(effects, end, back, if (shot == .firebolt) bolt_sparks else arrow_sparks);
    return .{ .clear = blocked == null, .end = end };
}

pub fn fireBolt(g: *Game, area: *arena.Arena) void {
    const chest = combat.torso(g.pos);
    const aimed = g.target != null;
    @import("sound_bank.zig").emit(.firebolt);
    var tip = game_attack.castPoint(g);
    var dir = g.aimProjectile(tip, Firebolt.pitch);
    if (!aimed) if (Firebolt.ignitable(chest, g.aimFacing(), Firebolt.reach, g.foes, area)) |mark| {
        dir = mark.subtract(chest).normalize();
        tip = chest.add(dir.scale(combat.spell_reach));
    };
    const fired = launch(&g.fx, chest, tip, dir.negate(), .firebolt, area);
    var origin = fired.end;
    if (fired.clear and g.current.action == .cast) {
        const focus = @import("figure_pose.zig").heroRig(g, area).spellFocus();
        origin = Flight.blockedTip(tip, focus, area) orelse focus;
    }
    g.current.cast_origin = origin;
    const staff = g.current.weapon == .staff;
    game_harm.jolt(&g.feel, .{ .high = if (staff) 0.37 else 0.23 });
    g.fx.cinders(origin, dir.scale(if (fired.clear) 0.82 else -0.62), if (!fired.clear) 15 else if (staff) 11 else 7, if (staff) 1.72 else 1.36);
    pitch.spark(g, chest, fired.end, area);
    const passage = passFires(g, chest, fired.end, .firebolt, area);
    if (!fired.clear) return;
    const damage = game_attack.spellDamage(g, hero_action.spellTuning(.firebolt));
    var bolt = Firebolt{ .flight = .{ .tip = tip, .dir = dir }, .damage = damage, .aimed = aimed, .emergence = if (staff) 0.2 else @max(0, origin.subtract(tip).dotProduct(dir)), .muzzle = origin, .staff = staff };
    bolt.lightning = g.current.lightning;
    if (passage.switches) bolt.steer(g.foes, area);
    g.firebolts.appendAssumeCapacity(bolt);
}

pub fn advanceFirebolts(g: *Game, area: *arena.Arena, can_hit: bool) void {
    var i = g.firebolts.len;
    while (projectiles.nextFlying(&g.firebolts, &i, Firebolt.fade_time)) |bolt| {
        const from = bolt.flight.tip;
        const foes: []const Foe = if (can_hit) g.foes else &.{};
        const result = bolt.advance(foes, area);
        const passage = passFires(g, from, bolt.flight.tip, .firebolt, area);
        pitch.spark(g, from, bolt.flight.tip, area);
        area.kindleKegs(from, bolt.flight.tip, arena.Keg.brush);
        props.shot(&g.fx, area, from, bolt.flight.tip, bolt_radius);
        if (result == .clear) {
            if (passage.switches) bolt.steer(foes, area);
            continue;
        }
        sparksAt(&g.fx, bolt.flight.tip, bolt.flight.dir.negate(), bolt_sparks);
        g.fx.cinders(bolt.flight.tip, bolt.flight.dir.scale(-0.92), if (bolt.staff) 26 else 19, if (bolt.staff) 2.72 else 2.10);
        if (result == .foe) {
            const hit = result.foe;
            var effect = hero_action.fireboltHit(bolt.staff);
            effect.lightning = bolt.lightning;
            landShot(g, hit, effect, bolt.damage, bolt.flight.headingXZ(), .hit, area);
        }
    }
}

pub fn spitGoo(effects: *fx.Effects, f: *const Foe) void {
    const t = f.tune();
    effects.burstScaled(fx.fluidKind(t.fluid), slime_model.spitPoint(f), zero, slime_model.spit_count, slime_model.spit_power, slime_model.spit_chunk * t.size);
}

pub fn fireSpine(g: *Game, f: *const Foe, area: *arena.Arena) void {
    const tip = f.spitterPose(g.time).muzzle();
    const dir = v(f.face.x * @cos(f.spine_pitch), @sin(f.spine_pitch), f.face.z * @cos(f.spine_pitch));
    const bore = v(f.pos.x, tip.y, f.pos.z);
    if (Flight.blockedTip(bore, tip, area)) |end| {
        props.shot(&g.fx, area, bore, end, Flight.tip_radius);
        return;
    }
    g.spines.append(.{ .flight = .{ .tip = tip, .dir = dir } }) catch return;
    sparksAt(&g.fx, tip, dir, spine_launch_sparks);
}

pub fn projectileTarget(g: *const Game, before: V, can_hit: bool) ?projectiles.HeroTarget {
    if (!can_hit or g.state != .playing or !game_harm.vulnerable(g)) return null;
    return .{ .before = before, .now = g.pos };
}

pub fn advanceFireballs(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    const foes: []const Foe = if (can_hit) g.foes else &.{};
    var i = g.fireballs.len;
    while (projectiles.nextFlying(&g.fireballs, &i, projectiles.Fireball.vanish)) |ball| {
        const from = ball.flight.tip;
        const event = ball.advance(projectileTarget(g, before, can_hit and !ball.reflected), foes, area);
        const at = ball.flight.tip;
        pitch.spark(g, from, at, area);
        area.kindleKegs(from, at, projectiles.Fireball.radius);
        props.shot(&g.fx, area, from, at, projectiles.Fireball.radius);
        const dir = ball.flight.dir;
        switch (event) {
            .clear => if (g.fx.random().float(f32) < 27 * tick) {
                g.fx.cinders(at, dir.scale(0.72), 1, 0.82);
            },
            .bounce => {
                const foot = at.subtract(v(0, projectiles.Fireball.radius - 0.055, 0));
                g.fx.burstAt(.spark, foot, dir.scale(0.15), 16, 1.13);
                g.fx.cinders(foot, dir.scale(0.48), 12, 1.74);
            },
            .cover, .hero, .expired, .foe => {
                const blow = foe_model.imp_blows.get(.throw);
                if (event == .hero and game_harm.reflectShot(g, blow.hit(dir), area)) {
                    ball.flight.reflect();
                    ball.reflected = true;
                    ball.thrower = foe_kind.nobody;
                    continue;
                }
                const recoil = if (event == .expired) dir.scale(0.55) else dir.negate();
                g.fx.cinders(at, recoil, 25, 2.1);
                g.fx.burstAt(.spark, at, recoil.scale(0.45), 14, 1.21);
                if (event == .foe) _ = game_foes.hurtFoeFrom(g, event.foe.index, blow.damage, .fire, from, true, area);
            },
        }
    }
}

pub fn advanceSpines(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    advanceDarts(g, &g.spines, before, area, can_hit);
}

fn advanceDarts(g: *Game, darts: anytype, before: V, area: *arena.Arena, can_hit: bool) void {
    const Shot = @TypeOf(darts.buffer[0]);
    const blow = Shot.blow;
    var i = darts.len;
    while (projectiles.nextFlying(darts, &i, Shot.vanish)) |shot| {
        const from = shot.flight.tip;
        if (shot.reflected) {
            const hit = projectiles.advanceHero(&shot.flight, shot.next(), if (can_hit) g.foes else &.{}, area);
            props.shot(&g.fx, area, from, shot.flight.tip, Flight.tip_radius);
            if (hit == .foe) _ = game_foes.hurtFoeFrom(g, hit.foe.index, blow.damage, null, from, true, area);
            if (hit != .clear) sparksAt(&g.fx, shot.flight.tip, shot.flight.dir.negate(), spine_cover_sparks);
            continue;
        }
        const event = shot.advance(projectileTarget(g, before, can_hit), area);
        props.shot(&g.fx, area, from, shot.flight.tip, Flight.tip_radius);
        switch (event) {
            .clear => {},
            .cover => sparksAt(&g.fx, shot.flight.tip, shot.flight.dir.negate(), spine_cover_sparks),
            .hero => {
                sparksAt(&g.fx, shot.flight.tip, shot.flight.dir.negate(), spine_hit_sparks);
                var hit = blow.hit(shot.flight.headingXZ());
                hit.dealt_by = Shot.owner;
                if (game_harm.reflectShot(g, hit, area)) {
                    shot.flight.reflect();
                    shot.reflected = true;
                }
            },
        }
    }
}

pub fn advanceQuarrels(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    advanceDarts(g, &g.quarrels, before, area, can_hit);
}

pub fn loose(g: *Game, f: *const Foe, flight: Flight, area: *arena.Arena) void {
    const bore = v(f.pos.x, flight.tip.y, f.pos.z);
    if (Flight.blockedTip(bore, flight.tip, area)) |end| {
        props.shot(&g.fx, area, bore, end, Flight.tip_radius);
        sparksAt(&g.fx, end, flight.dir.negate(), spine_cover_sparks);
        return;
    }
    g.quarrels.append(.{ .flight = flight }) catch return;
}

pub fn advanceFissures(g: *Game, area: *arena.Arena, can_hit: bool) void {
    for (g.fissures.slice()) |*crack| {
        const event = crack.advance(hazardTarget(g, can_hit), area, &g.fx) orelse continue;
        props.charge(&g.fx, area, event.from, event.to, fissure.half_width);
        if (event.tremor) |tremor| game_harm.groundImpact(g, tremor);
        if (event.hit) |hit| game_harm.receiveHit(g, null, hit, area);
    }
    for (g.fissure_rings.slice()) |*ring| {
        const event = ring.advance(g.pos, hazardTarget(g, can_hit), area, &g.fx) orelse continue;
        if (event.tremor) |tremor| game_harm.groundImpact(g, tremor);
        if (event.hit) |hit| game_harm.receiveHit(g, null, hit, area);
    }
    dropGone(&g.fissures);
    dropGone(&g.fissure_rings);
}

fn dropGone(pool: anytype) void {
    var i = pool.len;
    while (i > 0) {
        i -= 1;
        if (pool.constSlice()[i].gone()) _ = pool.orderedRemove(i);
    }
}
