const rl = @import("raylib");
const game = @import("game.zig");
const progression = @import("progression.zig");
const game_attack = @import("game_attack.zig");
const game_harm = @import("game_harm.zig");
const game_surroundings = @import("game_surroundings.zig");
const projectiles = @import("projectile.zig");
const foe_model = @import("foe.zig");
const arc = @import("arc.zig");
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
const Sparks = struct { count: usize, power: f32 };
const Spine = projectiles.Spine;
const V = rl.Vector3;
const arrow_sparks = Sparks{ .count = 5, .power = 0.42 };
const bolt_pitch: f32 = -0.055;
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
    g.traveler.arrows -= 1;
    game_harm.jolt(&g.feel, .{ .high = shot.weight.rumble });
    const dir = g.bow_direction;
    const nock = bow.nockAt(g.bowShelf(), dir, shot.pull);
    if (!clearLaunch(&g.fx, v(g.pos.x, nock.y, g.pos.z), nock, dir.negate(), arrow_sparks, area)) return;
    g.shots.appendAssumeCapacity(.{
        .flight = .{ .tip = nock, .dir = dir },
        .shot = shot,
        .reach_scale = g.traveler.stats.factor(.bow_reach),
        .speed_scale = if (g.traveler.passives.hasCapstone(.deadeye)) deadeye_speed_scale else 1,
    });
}

pub fn sparksAt(effects: *fx.Effects, at: V, dir: V, sparks: Sparks) void {
    effects.burstAt(.spark, at, dir, sparks.count, sparks.power);
}

pub fn advanceProjectiles(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    advanceArrows(g, area, can_hit);
    advanceFirebolts(g, area, can_hit);
    arc.advance(&g.arcs);
    advanceSpines(g, before, area, can_hit);
    advanceFireballs(g, before, area, can_hit);
    advanceHazards(g, area, can_hit);
    advanceFungi(g, area, can_hit);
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
    const blow = foe_model.fungal_blows.get(struck.move);
    game_harm.receiveHit(g, null, blow.damage, struck.away, blow.crushing, .{}, area);
}

pub fn advanceHazards(g: *Game, area: *arena.Arena, can_hit: bool) void {
    const out = g.hazards.step(hazardTarget(g, can_hit), area, &g.fx);
    if (out.struck) |away| game_harm.receiveHit(g, null, foe_model.Lantern.blows.get(.spit).damage, away, false, .{}, area);
    if (out.burn != 0 and g.state == .playing) {
        game_harm.hurt(g, out.burn, area);
        g.fx.burst(.goo, g.pos, zero, 6, 0.4);
        game_harm.jolt(&g.feel, .{ .shake = 0.12, .low = 0.25, .high = 0.2 });
    }
    if (out.snared) {
        if (g.current.action != .stagger) g.endAction();
        g.queue.clear();
        game_harm.jolt(&g.feel, .{ .shake = 0.2, .low = 0.5, .high = 0.35 });
    }
}

pub fn advanceArrows(g: *Game, area: *arena.Arena, can_hit: bool) void {
    var i = g.shots.len;
    while (projectiles.nextFlying(&g.shots, &i, Arrow.fade_time)) |arrow| {
        const shot = arrow.shot;
        switch (arrow.advance(if (can_hit) &g.foes else &.{}, area)) {
            .clear => {},
            .cover => sparksAt(&g.fx, arrow.flight.tip, arrow.flight.dir.negate(), arrow_sparks),
            .foe => |hit| {
                const direction = arrow.flight.headingXZ();
                const weight = shot.weight;
                game_attack.landWeaponHit(g, hit.index, weight.hit, g.traveler.stats.weaponDamage(.bow, weight.damage), hit.contact.body, direction, shot.feedback, area);
            },
        }
    }
}

pub fn spellTip(g: *Game, area: *arena.Arena) ?V {
    const tip = game_attack.castPoint(g);
    return if (clearLaunch(&g.fx, combat.torso(g.pos), tip, g.aimProjectile(tip, bolt_pitch).negate(), bolt_sparks, area)) tip else null;
}

pub fn clearLaunch(effects: *fx.Effects, bore: V, tip: V, back: V, sparks: Sparks, area: *arena.Arena) bool {
    if (area.clearStrike(bore, tip)) return true;
    sparksAt(effects, Flight.coveredTip(bore, tip, area), back, sparks);
    return false;
}

pub fn fireBolt(g: *Game, area: *arena.Arena) void {
    const tip = spellTip(g, area) orelse return;
    const damage = game_attack.spellDamage(g, hero_action.spellTuning(.firebolt, false));
    g.firebolts.appendAssumeCapacity(.{ .flight = .{ .tip = tip, .dir = g.aimProjectile(tip, bolt_pitch) }, .damage = damage });
}

pub fn advanceFirebolts(g: *Game, area: *arena.Arena, can_hit: bool) void {
    var i = g.firebolts.len;
    while (projectiles.nextFlying(&g.firebolts, &i, Firebolt.fade_time)) |bolt| {
        const result = bolt.advance(if (can_hit) &g.foes else &.{}, area);
        if (result == .clear) continue;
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
    if (!area.clearStrike(bore, tip)) return;
    g.spines.appendAssumeCapacity(.{ .flight = .{ .tip = tip, .dir = dir } });
    sparksAt(&g.fx, tip, dir, spine_launch_sparks);
}

pub fn projectileTarget(g: *const Game, before: V, can_hit: bool) ?projectiles.HeroTarget {
    if (!can_hit or g.state != .playing or !game_harm.vulnerable(g)) return null;
    return .{ .before = before, .now = g.pos };
}

pub fn advanceFireballs(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    var i = g.fireballs.len;
    while (projectiles.nextFlying(&g.fireballs, &i, projectiles.Fireball.vanish)) |ball| {
        const event = ball.advance(projectileTarget(g, before, can_hit), area);
        const at = ball.flight.tip;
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
            .cover, .hero, .expired => {
                const recoil = if (event == .expired) dir.scale(0.55) else dir.negate();
                g.fx.cinders(at, recoil, 25, 2.1);
                g.fx.burstAt(.spark, at, recoil.scale(0.45), 14, 1.21);
                if (event == .hero) {
                    const blow = foe_model.imp_blows.get(.throw);
                    game_harm.receiveHit(g, null, blow.damage, dir, false, .{ .burning = blow.burning }, area);
                }
            },
        }
    }
}

pub fn advanceSpines(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
    var i = g.spines.len;
    while (projectiles.nextFlying(&g.spines, &i, Spine.vanish)) |spine| {
        switch (spine.advance(projectileTarget(g, before, can_hit), area)) {
            .clear => {},
            .cover => sparksAt(&g.fx, spine.flight.tip, spine.flight.dir.negate(), spine_cover_sparks),
            .hero => {
                sparksAt(&g.fx, spine.flight.tip, spine.flight.dir.negate(), spine_hit_sparks);
                const away = spine.flight.headingXZ();
                game_harm.receiveHit(g, null, spine_blow.damage, away, false, .{}, area);
            },
        }
    }
}
