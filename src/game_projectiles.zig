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
const hazard_model = @import("lantern_hazards.zig");
const hero_action = @import("hero_action.zig");
const slime_model = @import("slime.zig");
const sim_time = @import("sim_time.zig");
const calc = @import("calc.zig");

const Game = game.Game;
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
const bolt_sparks = Sparks{ .count = 8, .power = 0.5 };
pub const deadeye_speed_scale = hero_action.percentFactor(Capstone.deadeye_bonus_percent, false);
const spine_blow = foe_model.spine_blow;
const spine_cover_sparks = Sparks{ .count = 7, .power = 0.52 };
const spine_hit_sparks = Sparks{ .count = 5, .power = 0.47 };
const spine_launch_sparks = Sparks{ .count = 6, .power = 0.39 };
const tick = sim_time.tick;
const v = V.init;
const zero = calc.zero;
const Capstone = progression.Capstone;

pub fn fireArrow(g: *Game, shot: *const BowShot, area: *arena.Arena) void {
    if (g.traveler.arrows == 0) return;
    @import("sound_bank.zig").emit(.bow_shot);
    g.traveler.arrows -= 1;
    game_harm.jolt(&g.feel, .{ .high = shot.weight.rumble });
    const arrow = nocked(g, shot);
    if (!launch(&g.fx, bowBore(g, arrow), arrow.flight.tip, arrow.flight.dir.negate(), .arrow, area).clear) return;
    g.shots.appendAssumeCapacity(arrow);
}

fn nocked(g: *const Game, shot: *const BowShot) Arrow {
    return .{
        .flight = .{ .tip = bow.nockAt(g.bowShelf(), g.bow_direction, shot.pull), .dir = g.bow_direction },
        .shot = shot,
        .aimed = g.target != null,
        .reach_scale = g.traveler.stats.factor(.bow_reach),
        .speed_scale = if (g.traveler.passives.hasCapstone(.deadeye)) deadeye_speed_scale else 1,
    };
}

fn bowBore(g: *const Game, arrow: Arrow) V {
    return v(g.pos.x, arrow.flight.tip.y, g.pos.z);
}

pub fn chargedCourse(g: *const Game, area: *arena.Arena) Arrow.Course {
    const arrow = nocked(g, &hero_action.charged_shot);
    return if (area.clearStrike(bowBore(g, arrow), arrow.flight.tip)) arrow.course(&g.foes, area) else .{};
}

pub fn sparksAt(effects: *fx.Effects, at: V, dir: V, sparks: Sparks) void {
    effects.burstAt(.spark, at, dir, sparks.count, sparks.power);
}

pub fn advanceProjectiles(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    advanceArrows(g, area, can_hit);
    advanceFirebolts(g, area, can_hit);
    game_hook.advance(g, area, can_hit);
    advanceSpines(g, before, area, can_hit);
    advanceFireballs(g, before, area, can_hit);
    advanceHazards(g, area, can_hit);
    advanceFungi(g, area, can_hit);
    advancePods(g, area, can_hit);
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
    for (out.gas.constSlice()) |at| game_surroundings.releaseGas(&g.gas, g.fx.random(), .spores, at, area);
    if (out.tremor) |tremor| game_harm.groundImpact(g, tremor);
    const struck = out.struck orelse return;
    game_harm.receiveHit(g, null, struck.blow.hit(struck.away), area);
}

fn hazardFoes(g: *const Game, can_hit: bool, count: usize) []const Foe {
    if (!can_hit or count == 0) return &.{};
    return if (count == 1) &g.foes else g.foes[0..Foe.liveEnd(&g.foes)];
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
    var newborn = std.StaticBitSet(foe_kind.slots).initEmpty();
    for (&g.foes, 0..) |*foe, i| {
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
    const foes: []const Foe = if (can_hit) &g.foes else &.{};
    var i = g.shots.len;
    while (projectiles.nextFlying(&g.shots, &i, Arrow.fade_time)) |arrow| {
        const shot = arrow.shot;
        const from = arrow.flight.tip;
        const outcome = arrow.advance(foes, area);
        const passage = passFires(g, from, arrow.flight.tip, arrow.seeker(), area);
        arrow.crossed(&passage, foes, area);
        if (arrow.burning()) area.kindleKegs(from, arrow.flight.tip, arena.Keg.brush);
        props.shot(&g.fx, area, from, arrow.flight.tip, Flight.tip_radius);
        trailCharge(g, arrow);
        switch (outcome) {
            .clear => {},
            .ricochet => |at| sparksAt(&g.fx, at, arrow.flight.dir, ricochet_sparks),
            .cover => sparksAt(&g.fx, arrow.flight.tip, arrow.flight.dir.negate(), arrow_sparks),
            .foe => |hit| {
                const direction = arrow.flight.headingXZ();
                const weight = shot.weight;
                game_attack.landWeaponHit(g, hit.index, weight.hit, g.traveler.stats.weaponDamage(.bow, weight.damage), hit.contact.body, direction, shot.feedback, area);
            },
        }
    }
}

const shot_radius = 0.06;

pub fn clearLaunch(effects: *fx.Effects, bore: V, tip: V, back: V, sparks: Sparks, area: *arena.Arena) bool {
    const end = Flight.blockedTip(bore, tip, area) orelse return true;
    sparksAt(effects, end, back, sparks);
    return false;
}

fn launch(effects: *fx.Effects, bore: V, tip: V, back: V, shot: std.meta.Tag(arena.Arena.Seeker), area: *arena.Arena) struct { clear: bool, end: V } {
    const blocked = Flight.blockedTip(bore, tip, area);
    const end = blocked orelse tip;
    if (shot == .firebolt) area.kindleKegs(bore, end, arena.Keg.brush);
    props.shot(effects, area, bore, end, shot_radius);
    if (blocked != null) sparksAt(effects, end, back, if (shot == .firebolt) bolt_sparks else arrow_sparks);
    return .{ .clear = blocked == null, .end = end };
}

pub fn fireBolt(g: *Game, area: *arena.Arena) void {
    const chest = combat.torso(g.pos);
    const aimed = g.target != null;
    @import("sound_bank.zig").emit(.firebolt);
    var tip = game_attack.castPoint(g);
    var dir = g.aimProjectile(tip, Firebolt.pitch);
    if (!aimed) if (Firebolt.ignitable(chest, g.face, Firebolt.reach, &g.foes, area)) |mark| {
        dir = mark.subtract(chest).normalize();
        tip = chest.add(dir.scale(combat.spell_reach));
    };
    const fired = launch(&g.fx, chest, tip, dir.negate(), .firebolt, area);
    const passage = passFires(g, chest, fired.end, .firebolt, area);
    if (!fired.clear) return;
    const damage = game_attack.spellDamage(g, hero_action.spellTuning(.firebolt));
    var bolt = Firebolt{ .flight = .{ .tip = tip, .dir = dir }, .damage = damage, .aimed = aimed };
    if (passage.switches) bolt.steer(&g.foes, area);
    g.firebolts.appendAssumeCapacity(bolt);
}

pub fn advanceFirebolts(g: *Game, area: *arena.Arena, can_hit: bool) void {
    var i = g.firebolts.len;
    while (projectiles.nextFlying(&g.firebolts, &i, Firebolt.fade_time)) |bolt| {
        const from = bolt.flight.tip;
        const foes: []const Foe = if (can_hit) &g.foes else &.{};
        const result = bolt.advance(foes, area);
        const passage = passFires(g, from, bolt.flight.tip, .firebolt, area);
        area.kindleKegs(from, bolt.flight.tip, arena.Keg.brush);
        props.shot(&g.fx, area, from, bolt.flight.tip, shot_radius);
        if (result == .clear) {
            if (passage.switches) bolt.steer(foes, area);
            continue;
        }
        sparksAt(&g.fx, bolt.flight.tip, bolt.flight.dir.negate(), bolt_sparks);
        if (result == .foe) {
            const hit = result.foe;
            game_attack.landWeaponHit(g, hit.index, hero_action.firebolt.hit, bolt.damage, hit.contact.body, bolt.flight.headingXZ(), .hit, area);
        }
    }
}

pub fn spitGoo(effects: *fx.Effects, f: *const Foe) void {
    const size = f.tune().size;
    effects.burstScaled(fx.fluidKind(f.tune().fluid), v(f.pos.x, f.pos.y + slime_model.spitHeight(size), f.pos.z), zero, slime_model.spit_count, slime_model.spit_power, slime_model.spit_chunk * size);
}

pub fn fireSpine(g: *Game, f: *const Foe, area: *arena.Arena) void {
    const tip = f.spitterPose(g.time).muzzle();
    const dir = v(f.face.x * @cos(f.spine_pitch), @sin(f.spine_pitch), f.face.z * @cos(f.spine_pitch));
    const bore = v(f.pos.x, tip.y, f.pos.z);
    if (Flight.blockedTip(bore, tip, area)) |end| {
        props.shot(&g.fx, area, bore, end, shot_radius);
        return;
    }
    g.spines.appendAssumeCapacity(.{ .flight = .{ .tip = tip, .dir = dir } });
    sparksAt(&g.fx, tip, dir, spine_launch_sparks);
}

pub fn projectileTarget(g: *const Game, before: V, can_hit: bool) ?projectiles.HeroTarget {
    if (!can_hit or g.state != .playing or !game_harm.vulnerable(g)) return null;
    return .{ .before = before, .now = g.pos };
}

pub fn advanceFireballs(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    const foes: []const Foe = if (can_hit) &g.foes else &.{};
    var i = g.fireballs.len;
    while (projectiles.nextFlying(&g.fireballs, &i, projectiles.Fireball.vanish)) |ball| {
        const from = ball.flight.tip;
        const event = ball.advance(projectileTarget(g, before, can_hit), foes, area);
        const at = ball.flight.tip;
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
                const recoil = if (event == .expired) dir.scale(0.55) else dir.negate();
                g.fx.cinders(at, recoil, 25, 2.1);
                g.fx.burstAt(.spark, at, recoil.scale(0.45), 14, 1.21);
                const blow = foe_model.imp_blows.get(.throw);
                if (event == .hero) game_harm.receiveHit(g, null, blow.hit(dir), area);
                if (event == .foe) _ = game_foes.hurtFoeFrom(g, event.foe.index, blow.damage, .fire, from, true, area);
            },
        }
    }
}

pub fn advanceSpines(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    var i = g.spines.len;
    while (projectiles.nextFlying(&g.spines, &i, Spine.vanish)) |spine| {
        const from = spine.flight.tip;
        const event = spine.advance(projectileTarget(g, before, can_hit), area);
        props.shot(&g.fx, area, from, spine.flight.tip, Flight.tip_radius);
        switch (event) {
            .clear => {},
            .cover => sparksAt(&g.fx, spine.flight.tip, spine.flight.dir.negate(), spine_cover_sparks),
            .hero => {
                sparksAt(&g.fx, spine.flight.tip, spine.flight.dir.negate(), spine_hit_sparks);
                const away = spine.flight.headingXZ();
                game_harm.receiveHit(g, null, spine_blow.hit(away), area);
            },
        }
    }
}
