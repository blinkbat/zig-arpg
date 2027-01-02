const rl = @import("raylib");
const game = @import("game.zig");
const game_attack = @import("game_attack.zig");
const game_foes = @import("game_foes.zig");
const game_hero = @import("game_hero.zig");
const game_rest = @import("game_rest.zig");
const game_surroundings = @import("game_surroundings.zig");
const progression = @import("progression.zig");
const combat = @import("combat.zig");
const consumables = @import("consumables.zig");
const foe_model = @import("foe.zig");
const ailment_model = @import("ailments.zig");
const arena = @import("arena.zig");
const hero_action = @import("hero_action.zig");
const calc = @import("calc.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const foe_ai = @import("foe_ai.zig");
const sim_time = @import("sim_time.zig");

const Game = game.Game;
const Feel = game.Feel;
const Traveler = game.Traveler;
const Capstone = progression.Capstone;
const EvergreenRecovery = game.EvergreenRecovery;
const Feedback = combat.Feedback;
const Foe = foe_model.Foe;
pub const Jolt = struct { shake: f32 = 0, low: f32 = 0, high: f32 = 0 };
const V = rl.Vector3;
const block_cost = hero_action.block_cost;
const block_rest: f32 = 0.6;
pub const damage_tip_delay = ticksOf(0.5);
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const environmental_poison = ailment_model.environmental_poison;
const evergreen_share = @as(f32, Capstone.evergreen_share_percent) / 100;
const feedback_hold: f32 = 0.38;
pub const guard_break_jolt = Jolt{ .shake = 0.8, .low = 0.92, .high = 0.55 };
const guard_break_shove: f32 = 7.8;
const hit_buildup = ailment_model.hit_buildup;
const hurt_flash = game.hurt_flash;
pub const hurt_shove: f32 = 5.6;
const offset = calc.offsetXZ;
pub const quake_reach: f32 = 12;
const shake_decay = game.shake_decay;
const tick = sim_time.tick;
const v = V.init;
const zero = calc.zero;
const ticksOf = sim_time.ticksOf;

pub fn advanceAilments(g: *Game) void {
    g.traveler.ailments.decayBuildup();
    advanceBuffs(g);
    _ = g.traveler.ailments.blinded.advance();
    _ = g.traveler.ailments.confused.advance();
    const fire = &g.traveler.ailments.burning;
    if (fire.active()) loseHealth(g, fire.advance());
    sufferPoison(g);
    sufferBleeding(g);
}

fn advanceBuffs(g: *Game) void {
    const buffs = &g.traveler.buffs;
    buffs.advance();
    if (buffs.startsSlump()) g.feel.stamina_flash = game.stamina_flash_time;
    if (buffs.shedsMote()) g.fx.burstAt(.heal, g.pos.add(v(0, 1.1, 0)), calc.randomHeading(g.fx.random()), 1, 0.3);
}

pub fn sufferAilments(g: *Game, area: *arena.Arena) bool {
    advanceAilments(g);
    if (!protected(g)) if (area.wadingAt(g.pos)) |water| {
        if (g.current.action == .roll) g.traveler.buffs.wax = 0;
        switch (water.kind) {
            .clear, .fungal_soup => {},
            .murkwater => addPoison(&g.traveler, environmental_poison, ailment_model.murkwater_buildup_per_second * tick),
            .lava => {
                ignite(&g.traveler, ailment_model.lava_buildup_per_second * tick);
                loseHealth(g, g.lava_damage.drain(ailment_model.lava_damage_per_second));
            },
        }
    };
    return surviveExposure(g, area);
}

pub fn surviveExposure(g: *Game, area: *arena.Arena) bool {
    if (g.traveler.hp == 0) {
        die(g, area);
        return false;
    }
    game_surroundings.advanceGas(g, area, true);
    return g.state == .playing;
}

pub fn regenerateLife(hero: *Traveler) void {
    const max = hero.stats.maxHp();
    if (hero.hp >= max) return clearLifeRecovery(hero);
    if (hero.brineberry_ticks > 0) {
        hero.brineberry_ticks -= 1;
        const interval = @divExact(consumables.brineberry_ticks, consumables.brineberry_life);
        if (hero.brineberry_ticks % interval == 0) hero.life_recovery += 1;
    }
    hero.life_recovery += hero.stats.modifier(.life_regen) * tick;
    hero.life_recovery += evergreen_share * @as(f32, @floatFromInt(hero.evergreen.active_damage)) / EvergreenRecovery.duration;
    hero.evergreen.advance();
    const healed: u16 = @intFromFloat(@min(hero.life_recovery, @as(f32, @floatFromInt(max - hero.hp))));
    hero.hp += healed;
    if (hero.hp == max) return clearLifeRecovery(hero);
    hero.life_recovery -= @floatFromInt(healed);
}

pub fn clampLife(hero: *Traveler) void {
    const max = hero.stats.maxHp();
    if (hero.hp < max) return;
    hero.hp = max;
    clearLifeRecovery(hero);
}

pub fn clearLifeRecovery(hero: *Traveler) void {
    hero.tips.damage.delay_ticks = null;
    hero.life_recovery = 0;
    hero.brineberry_ticks = 0;
    hero.ward_savings = .{};
    if (hero.evergreen.active_damage != 0) hero.evergreen = .{};
}

pub fn sufferPoison(g: *Game) void {
    if (!g.poisoned()) return;
    loseHealth(g, g.traveler.ailments.poison.advance());
}

pub const heartbeat: f32 = 0.38;

pub fn sufferBleeding(g: *Game) void {
    const ailments = &g.traveler.ailments;
    const bleed = &ailments.bleed;
    if (!bleed.active() or g.traveler.hp == 0) return;
    const strength = calc.ramp(bleed.remaining, 0, bleed.tuning.duration);
    loseHealth(g, bleed.advance());
    ailments.spurt -= tick;
    if (ailments.spurt <= 0) {
        ailments.spurt += heartbeat;
        const side = calc.randomHeading(g.fx.random());
        g.fx.spurt(combat.torso(offset(g.pos, side, 0.16)), side, 0.9 + 0.8 * strength);
    }
    if (!bleed.active()) ailments.spurt = 0;
}

pub fn loseHealth(g: *Game, damage: u16) void {
    damageHealth(g, damage, .ongoing);
}

const Harm = union(enum) {
    ongoing,
    breath: foe_model.DamageType,
    exposure: foe_model.DamageType,
    hit: foe_model.DamageType,
    impact: *const foe_ai.Hit,
    squeeze,

    fn taken(source: Harm, hero: *Traveler, dealt: u16) u16 {
        const damage = switch (source) {
            .ongoing, .exposure, .breath => dealt,
            .hit, .impact, .squeeze => hero.outfit.soften(dealt),
        };
        const kind = switch (source) {
            .ongoing, .squeeze => return damage,
            .hit, .exposure, .breath => |kind| kind,
            .impact => |hit| hit.damage_type,
        };
        const chaos: f64 = if (source == .impact) @floatFromInt(source.impact.chaos_percent) else 0;
        const saved = (100 - chaos) * resistance(hero, kind) + chaos * resistance(hero, .chaos);
        return damage - hero.ward_savings.take(@as(f64, @floatFromInt(damage)) * saved / 10000);
    }

    fn resistance(hero: *const Traveler, kind: foe_model.DamageType) f64 {
        const effect: progression.Modifier = switch (kind) {
            .physical => return 0,
            .fire => .fire_resist,
            .cold => .cold_resist,
            .lightning => .lightning_resist,
            .chaos => .chaos_resist,
        };
        const hood: f64 = if (kind == .chaos and hero.outfit.poisonProof()) @import("armor.zig").hood_chaos_resist else 0;
        return @min(100, 100 - hero.stats.total(effect) + hood);
    }
};

pub fn damageHealth(g: *Game, dealt: u16, source: Harm) void {
    if (dealt == 0 or g.traveler.hp == 0 or g.traveler.last_stand_grace > 0 or (source != .squeeze and protected(g))) return;
    const damage = source.taken(&g.traveler, dealt);
    if (damage == 0) return;
    if (source != .ongoing and g.drinking == .crystal_echo and !g.echoing) game_hero.shatterEcho(g);
    if (damage >= g.traveler.hp and !g.traveler.last_stand_spent and g.traveler.passives.hasCapstone(.last_stand)) {
        g.traveler.hp = 1;
        @import("sound_bank.zig").emit(.last_stand);
        g.traveler.last_stand_spent = true;
        g.traveler.last_stand_grace = Capstone.last_stand_seconds;
        game_hero.interruptAction(g);
        game_hero.healBurst(&g.fx, g.pos);
        return;
    }
    if (source != .ongoing and source != .breath and damage < g.traveler.hp) @import("sound_bank.zig").emit(.hurt);
    g.traveler.hp -|= damage;
    if (source != .ongoing and source != .breath and g.traveler.hp > 0 and g.traveler.passives.hasCapstone(.evergreen)) g.traveler.evergreen.add(damage);
    if (!g.traveler.tips.damage.seen and g.traveler.tips.damage.delay_ticks == null) g.traveler.tips.damage.delay_ticks = damage_tip_delay;
}

pub fn hurt(g: *Game, damage: u16, source: Harm, area: *const arena.Arena) void {
    damageHealth(g, damage, source);
    if (g.traveler.hp == 0) die(g, area);
}

pub fn hurtByCloud(g: *Game, damage: u16, area: *const arena.Arena) void {
    const before = g.traveler.hp;
    hurt(g, damage, .{ .exposure = .chaos }, area);
    if (g.traveler.hp < before) g.feel.cloud_flash = game.hero_flash_visible;
}

pub fn die(g: *Game, area: *const arena.Arena) void {
    if (g.state == .dead) return;
    if (game_rest.localBud(g)) |bud| g.fading_bud = crystalline_bud.Fade.start(bud, g.time, false);
    g.traveler.bud = null;
    if (g.traveler.fragments > 0 and g.traveler.rings.slotOf(.mourners_ring) != null) {
        var rings = g.traveler.rings;
        rings.destroy(.mourners_ring);
        g.traveler.editRings(rings);
    } else if (g.traveler.fragments > 0) {
        g.traveler.bud = .{ .pos = g.pos, .fragments = g.traveler.fragments, .map = g.map_name, .born = g.time };
        game_rest.seatBud(g, area);
        g.traveler.fragments = 0;
    }
    @import("sound_bank.zig").emit(.death);
    g.state = .dead;
    g.echoing = false;
    g.traveler.tips.damage.delay_ticks = null;
    g.endAction();
    g.queue.clear();
    g.climb = null;
    g.guard = false;
}

pub fn addPoison(hero: *Traveler, poison: foe_model.Poison, dose: f32) void {
    if (hero.buffs.poison_immunity > 0 or hero.outfit.poisonProof()) return;
    hero.ailments.poison.add(poison, hero.stats.ailmentBuildup(.poison_resist, dose));
}

pub fn ignite(hero: *Traveler, dose: f32) void {
    hero.ailments.burning.add(ailment_model.burning, hero.stats.ailmentBuildup(null, dose));
}

pub fn reactToHit(g: *Game, damage: u16, away: V, shove: f32) void {
    g.velocity = offset(g.velocity, away, shove);
    if (!combat.breaksPoise(&g.traveler.poise, damage, g.traveler.stats.maxHp())) return;
    g.climb = null;
    g.queue.clear();
    game_attack.start(g, .stagger);
}

pub fn protected(g: *const Game) bool {
    return g.carried() or g.fog_grace > 0 or g.grabber() != null;
}

pub fn vulnerable(g: *const Game) bool {
    const intangible = g.current.action == .roll and g.actionProgress() < hero_action.roll_recovery_start * g.traveler.stats.factor(.dodge_window);
    return !intangible and !protected(g) and g.feel.flash == 0 and g.traveler.last_stand_grace == 0;
}

pub fn parryActive(g: *const Game) bool {
    if (g.current.action != .parry or g.current.parry_spent) return false;
    const t = g.actionProgress();
    return t >= hero_action.parry_open and t < hero_action.parry_close;
}

pub fn receive(g: *Game, f: *Foe, damage: u16, area: *arena.Arena) void {
    var hit = f.hitOf(f.attack(), calc.dirXZ(f.pos, g.pos));
    hit.damage = damage;
    game_foes.receiveFoeHit(g, f, hit, area);
}

pub fn receiveHit(g: *Game, attacker: ?*Foe, hit: foe_ai.Hit, area: *arena.Arena) void {
    _ = resolveHit(g, attacker, hit, area);
}

pub fn reflectShot(g: *Game, hit: foe_ai.Hit, area: *arena.Arena) bool {
    return resolveHit(g, null, hit, area) and g.traveler.loadout.shield() == .mirror_shield;
}

fn resolveHit(g: *Game, attacker: ?*Foe, hit: foe_ai.Hit, area: *arena.Arena) bool {
    if (g.traveler.last_stand_grace > 0 or g.grabber() != null) return false;
    const facing = dot(g.face, hit.away) <= -0.05;
    const front = g.guard and facing;
    const guard_cost = block_cost * g.traveler.stats.factor(.guard_cost);
    if (facing and !hit.crushing and parryActive(g)) {
        g.current.parry_spent = true;
        g.traveler.riposte = hero_action.riposte_window;
        g.traveler.stamina = @min(g.traveler.stats.maxStamina(), g.traveler.stamina + hero_action.parry_refund * g.traveler.stats.factor(.parry_refund));
        if (attacker) |f| {
            f.staggerFor(hero_action.parry_reel, hit.away.negate());
            if (f.tune().knockback_scale != 0) f.velocity = offset(zero, hit.away, -4.25);
            game_foes.dazeFoe(&g.traveler.passives, f, hero_action.parry_stun);
        }
        g.fx.burst(.spark, @import("figure_pose.zig").heroRig(g, area).shieldImpact(), g.face, 30, 1.45);
        @import("sound_bank.zig").emit(.parry);
        impact(&g.feel, .parry);
        return true;
    } else if (front and !hit.crushing and g.traveler.stamina >= guard_cost) {
        g.traveler.stamina -= guard_cost;
        g.traveler.rest = if (g.traveler.stamina == 0) 0 else block_rest;
        g.velocity = offset(g.velocity, hit.away, 3.3);
        g.fx.burst(.spark, @import("figure_pose.zig").heroRig(g, area).shieldImpact(), hit.away, 14, 0.8);
        g.motion.react(.block);
        @import("sound_bank.zig").emit(.block);
        impact(&g.feel, .block);
    } else {
        defer {
            if (front and !hit.crushing) g.traveler.rest = 0;
        }
        if (front) {
            @import("sound_bank.zig").emit(.guard_break);
            g.guard = false;
            g.traveler.stamina = 0;
            game_hero.warnStamina(&g.feel);
        }
        const before = g.traveler.hp;
        damageHealth(g, hit.damage, .{ .impact = &hit });
        if (g.traveler.last_stand_grace > 0) return false;
        g.hazards.tear();
        if (hit.afflictions.poison) |poison| addPoison(&g.traveler, poison, hit_buildup);
        if (hit.afflictions.burning) ignite(&g.traveler, hit_buildup);
        if (hit.afflictions.bleed) |bleed| if (g.traveler.buffs.bleed_immunity == 0) g.traveler.ailments.bleed.add(bleed, g.traveler.stats.ailmentBuildup(.bleed_resist, hit_buildup));
        g.feel.flashFor(hit.hurt_flash orelse hurt_flash);
        const force = if (hit.shove != null and (hit.shove.?.through_guard or !front)) hit.shove.?.force else if (front) guard_break_shove else hurt_shove;
        reactToHit(g, before - g.traveler.hp, hit.away, force);
        g.fx.burst(.blood, g.pos, hit.away, 3, 0.65);
        g.fx.stain(g.pos, hit.away, 0.065, .blood, area);
        impact(&g.feel, if (front) .break_guard else .hurt);
        if (g.traveler.hp == 0) {
            die(g, area);
            @import("game_robbery.zig").mark(g, hit.dealt_by);
        }
    }
    return false;
}

pub fn bridgeImpact(g: *Game, span: arena.bridge.Span, area: *arena.Arena) void {
    const ground = area.groundMap();
    for ([_]f32{ -1, 1 }) |side| {
        const at = span.deck(side * span.widthAt(1) * 0.78, 1);
        if (!ground.floor().contains(at.x, at.z) or ground.wet(at.x, at.z)) continue;
        const outward = span.turn.apply(side, 0);
        g.fx.burst(.landing_dust, v(at.x, area.floorAt(at.x, at.z), at.z), v(outward.x, 0, outward.y), 10, 0.55);
    }
    const nearest = calc.closestPointXZ(span.root, span.tip, g.pos, 0, 1);
    groundImpact(g, .{ .at = nearest, .strength = 0.78 });
}

pub fn caveTremor(g: *Game, at: V) void {
    groundImpact(g, .{ .at = at, .strength = 1.0, .duration = 0.68 });
}

pub fn advanceReactionEffects(g: *Game, dt: f32, area: *arena.Arena) void {
    if (g.startled == 0) return;
    g.fx.update(dt, area);
    if (g.feel.ground_jolt) |*kick| {
        kick.began -= dt;
        if (g.time - kick.began >= kick.duration) g.feel.ground_jolt = null;
    }
    g.feel.shake = @max(0, g.feel.shake - shake_decay * dt);
}

pub fn groundImpact(g: *Game, tremor: foe_ai.Tremor) void {
    const near = (1 - calc.ramp(distXZ(tremor.at, g.pos), 0, quake_reach)) * tremor.strength;
    if (near <= 0) return;
    const current = if (g.feel.ground_jolt) |kick| kick.strength * (1 - calc.ramp(g.time - kick.began, 0, kick.duration)) else 0;
    if (near >= current) g.feel.ground_jolt = .{ .began = g.time, .strength = near, .duration = tremor.duration };
    jolt(&g.feel, .{ .shake = 0.26 * near, .low = 0.62 * near, .high = 0.14 * near });
}

pub fn cameraKick(g: *const Game) ?rl.Vector2 {
    const kick = g.feel.ground_jolt orelse return null;
    const age = g.time - kick.began;
    if (age >= kick.duration) return null;
    const weight = kick.strength * calc.window(age, 0, 0.026, 0.045, kick.duration);
    return .init(0.043 * weight * @sin(age * 64), 0.095 * weight * @sin(age * 77));
}

pub fn jolt(feel: *Feel, j: Jolt) void {
    feel.shake = @max(feel.shake, j.shake);
    feel.motor_low = @max(feel.motor_low, j.low);
    feel.motor_high = @max(feel.motor_high, j.high);
}

pub fn impact(feel: *Feel, feedback: Feedback) void {
    const kick: Jolt = switch (feedback) {
        .hit => .{ .shake = 0.28, .low = 0.31, .high = 0.46 },
        .heavy_hit => .{ .shake = 0.56, .low = 0.70, .high = 0.42 },
        .block => .{ .shake = 0.33, .low = 0.37, .high = 0.65 },
        .parry => .{ .shake = 0.67, .low = 0.70, .high = 1.0 },
        .hurt => .{ .shake = 0.60, .low = 0.76, .high = 0.40 },
        .break_guard => guard_break_jolt,
        .none => return,
    };
    if (feedback.priority() >= feel.feedback.priority() or feel.feedback_time == 0) {
        feel.feedback = feedback;
        feel.feedback_time = feedback_hold;
    }
    jolt(feel, kick);
}
