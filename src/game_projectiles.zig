const rl = @import("raylib");
const game = @import("game.zig");
const progression = @import("progression.zig");
const game_attack = @import("game_attack.zig");
const game_harm = @import("game_harm.zig");
const game_hook = @import("game_hook.zig");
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
    g.traveler.arrows -= 1;
    game_harm.jolt(&g.feel, .{ .high = shot.weight.rumble });
    const arrow = nocked(g, shot);
    if (!clearLaunch(&g.fx, bowBore(g, arrow), arrow.flight.tip, arrow.flight.dir.negate(), arrow_sparks, area)) return;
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
    game_harm.receiveHit(g, null, .{ .damage = blow.damage, .away = struck.away, .crushing = blow.crushing }, area);
}

pub fn advanceHazards(g: *Game, area: *arena.Arena, can_hit: bool) void {
    const out = g.hazards.step(hazardTarget(g, can_hit), area, &g.fx);
    if (out.struck) |away| game_harm.receiveHit(g, null, .{ .damage = foe_model.Lantern.blows.get(.spit).damage, .away = away, .crushing = false }, area);
    if (out.burn != 0 and g.state == .playing) {
        game_harm.hurt(g, out.burn, .exposure, area);
        g.fx.burst(.goo, g.pos, zero, 6, 0.4);
        game_harm.jolt(&g.feel, .{ .shake = 0.12, .low = 0.25, .high = 0.2 });
    }
    if (out.snared) {
        if (g.current.action != .stagger) g.endAction();
        g.queue.clear();
        game_harm.jolt(&g.feel, .{ .shake = 0.2, .low = 0.5, .high = 0.35 });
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

pub fn spellTip(g: *Game, area: *arena.Arena) ?V {
    const tip = game_attack.castPoint(g);
    return if (clearLaunch(&g.fx, combat.torso(g.pos), tip, g.aimProjectile(tip, Firebolt.pitch).negate(), bolt_sparks, area)) tip else null;
}

pub fn clearLaunch(effects: *fx.Effects, bore: V, tip: V, back: V, sparks: Sparks, area: *arena.Arena) bool {
    if (area.clearStrike(bore, tip)) return true;
    sparksAt(effects, Flight.coveredTip(bore, tip, area), back, sparks);
    return false;
}

pub fn fireBolt(g: *Game, area: *arena.Arena) void {
    const chest = combat.torso(g.pos);
    const aimed = g.target != null;
    var tip = game_attack.castPoint(g);
    var dir = g.aimProjectile(tip, Firebolt.pitch);
    if (!aimed) if (Firebolt.ignitable(chest, g.face, Firebolt.reach, &g.foes, area)) |mark| {
        dir = mark.subtract(chest).normalize();
        tip = chest.add(dir.scale(combat.spell_reach));
    };
    const clear = clearLaunch(&g.fx, chest, tip, dir.negate(), bolt_sparks, area);
    const end = if (clear) tip else Flight.coveredTip(chest, tip, area);
    const passage = passFires(g, chest, end, .firebolt, area);
    area.kindleKegs(chest, end, arena.Keg.brush);
    if (!clear) return;
    const damage = game_attack.spellDamage(g, hero_action.spellTuning(.firebolt, false));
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
        const from = ball.flight.tip;
        const event = ball.advance(projectileTarget(g, before, can_hit), area);
        const at = ball.flight.tip;
        area.kindleKegs(from, at, projectiles.Fireball.radius);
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
                    game_harm.receiveHit(g, null, .{ .damage = blow.damage, .away = dir, .crushing = false, .afflictions = .{ .burning = blow.burning } }, area);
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
                game_harm.receiveHit(g, null, .{ .damage = spine_blow.damage, .away = away, .crushing = false }, area);
            },
        }
    }
}
