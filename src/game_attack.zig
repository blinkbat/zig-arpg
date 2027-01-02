const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const game_bodies = @import("game_bodies.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_hero = @import("game_hero.zig");
const game_hook = @import("game_hook.zig");
const game_projectiles = @import("game_projectiles.zig");
const props = @import("game_props.zig");
const hero_action = @import("hero_action.zig");
const toad_ai = @import("toad_ai.zig");
const foe_model = @import("foe.zig");
const combat = @import("combat.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const sim_time = @import("sim_time.zig");
const fx = @import("fx.zig");
const hero_motion = @import("hero_motion.zig");
const interaction = @import("interaction.zig");
const melee = @import("melee.zig");
const warrior = @import("skeleton_warrior.zig");

const Game = game.Game;
const Traveler = game.Traveler;
const Action = hero_action.Action;
const Charge = hero_action.Charge;
const Contact = foe_model.Contact;
const Foe = foe_model.Foe;
const CurrentAction = game.CurrentAction;
const Dust = @import("foe_ai.zig").Dust;
const Feedback = combat.Feedback;
const HitEffect = combat.HitEffect;
const Input = hero_action.Input;
const V = rl.Vector3;
const Weapon = hero_action.Weapon;
const action_recovery_delay = hero_action.action_recovery_delay;
const countDown = sim_time.countDown;
const drink_time = hero_action.drink_time;
const guard_break_jolt = game_harm.guard_break_jolt;
const offset = calc.offsetXZ;
const roll_time = hero_action.roll_time;
const roll_turn_start = game.roll_turn_start;
const stagger_time = combat.stagger_time;
const strikeWeight = hero_action.strikeWeight;
const tick = sim_time.tick;
const torsoStrike = combat.torsoStrike;
const trail_ticks = game.trail_ticks;
const v = V.init;
const zero = calc.zero;

const RollScuff = struct { at: f32, dust: Dust };
const roll_trail = Dust{ .count = 5, .splash = 0.6, .speed = 0.8, .size = 0.8, .haze = 3 };
pub const roll_scuffs = [_]RollScuff{
    .{ .at = 0, .dust = .{ .count = 12, .splash = 0.9, .speed = 1, .size = 0.9, .haze = 6 } },
    .{ .at = 0.2, .dust = roll_trail },
    .{ .at = 0.4, .dust = roll_trail },
    .{ .at = 0.6, .dust = .{ .count = 3, .splash_count = 5, .splash = 0.6, .speed = 0.62, .size = 0.66, .haze = 1 } },
    .{ .at = hero_action.roll_landing, .dust = .{ .count = 2, .splash_count = 8, .splash = 0.8, .speed = 0.52, .size = 0.58 } },
};

pub fn rollScuffs(before: f32, progress: f32, pos: V, heading: V, effects: *fx.Effects, area: *arena.Arena) void {
    for (roll_scuffs) |scuff| {
        if (before <= scuff.at and progress > scuff.at) scuff.dust.kick(pos, heading.negate(), 1, effects, area);
    }
}

pub fn cost(hero: *const Traveler, action: Action, item: Weapon) f32 {
    if (action.weight(item)) |w| return w.cost;
    return switch (action) {
        .roll => hero_action.roll_cost * hero.stats.factor(.dodge_cost),
        .cast => hero_action.cast_stamina,
        .idle, .swing, .heavy, .quick_shot, .charged_shot, .hook, .parry, .drink, .stagger => 0,
    };
}

pub fn castManaCost(hero: *const Traveler) f32 {
    return spellManaCost(hero, hero.memorized orelse return 0);
}

pub fn spellManaCost(hero: *const Traveler, spell: @import("progression.zig").Spell) f32 {
    return hero_action.spellTuning(spell).mana * hero.stats.factor(.mana_cost);
}

pub fn start(g: *Game, action: Action) void {
    const gear = g.attackGear();
    startWith(g, action, gear.item, gear.left, if (action == .charged_shot) .{ .source = .heavy, .phase = .committed } else null);
}

pub fn startWith(g: *Game, action: Action, item: Weapon, left: bool, charge: ?Charge) void {
    beginAction(g, action, item, left, charge);
    if (action.strike() != null) {
        g.current.riposte = g.traveler.riposte > 0;
        g.traveler.riposte = 0;
    }
    g.traveler.stamina -= cost(&g.traveler, action, item);
    if (action == .cast) g.traveler.mana -= castManaCost(&g.traveler);
    g.traveler.rest = g.current.duration + action_recovery_delay;
    if (action == .roll) {
        g.compact_body = true;
        g.current.roll_heading = g.aimFacing();
    }
}

pub fn beginAction(g: *Game, action: Action, item: Weapon, left: bool, charge: ?Charge) void {
    if (g.current.grabbed_by != null) g.endAction();
    const duration: f32 = if (action.weight(item)) |w| w.time else switch (action) {
        .roll => roll_time,
        .parry => hero_action.parry_duration,
        .stagger => stagger_time * g.traveler.stats.factor(.stagger_recovery),
        .drink => drink_time,
        .cast => hero_action.castTime(item) * g.traveler.stats.factor(.cast_time),
        .idle, .swing, .heavy, .quick_shot, .charged_shot, .hook => unreachable,
    };
    const chain = if (action.strike() != null and g.current.weapon == item and g.current.left == left) g.current.chain else 0;
    const next = CurrentAction{
        .lightning = hero_action.lightningBonus(g.traveler.loadout, item, g.traveler.buffs),
        .action = action,
        .timer = duration,
        .duration = duration,
        .weapon = item,
        .left = left and action.takesEitherHand(),
        .charge = charge,
        .cut = if (chain <= 0) .fore else if (action == .heavy) g.current.cut else if (g.current.cut == .fore) .back else .fore,
        .strike_link = melee.strikeLink(chain),
        .roll_heading = g.current.roll_heading,
        .roots = if (action.strike() != null) @as([trail_ticks]V, @splat(g.pos)) else g.current.roots,
    };
    if (action == .roll) @import("sound_bank.zig").emit(.roll);
    if (action == .parry) @import("sound_bank.zig").emit(.parry_attempt);
    g.current = next;
    g.drinking = null;
    g.guard = false;
}

pub fn advanceAction(g: *Game, input: Input, walking: *bool, area: *arena.Arena) void {
    if (g.current.action == .idle) return g.advanceTurn();
    if (g.current.charge) |*charge| {
        const aim = if (charge.phase == .committed) zero else charge.releaseAim(input) orelse input.aim;
        if ((charge.phase == .drawing or g.current.action == .cast) and charge.released(input)) charge.phase = .committed;
        g.aimAt(g.lockedFacing(g.aimFacing()) orelse aim);
        g.pos = game_bodies.moveHero(g, g.pos, offset(g.pos, input.velocityAt(hero_motion.guard_speed * g.traveler.stats.factor(.move_speed)), tick), area);
        walking.* = input.moving();
    }
    const before = g.actionProgress();
    const left = g.current.timer;
    countDown(&g.current.timer);
    const progress = g.actionProgress();
    switch (g.current.action) {
        .roll => {
            if (g.fall == 0) rollScuffs(before, progress, g.pos, g.current.roll_heading, &g.fx, area);
            const exit = hero_action.rollExit(progress);
            const stride = input.moveVelocity(.{
                .guarding = g.canGuard() and input.guardActive(),
                .can_run = !g.traveler.sprint_exhausted and g.traveler.stamina > 0,
            }).scale(g.traveler.stats.factor(.move_speed));
            const forward = rl.math.vector3Scale(g.current.roll_heading, hero_action.roll_speed);
            if (progress >= roll_turn_start) {
                const desired = g.lockedFacing(g.current.roll_heading) orelse input.facingDirection();
                const aim = calc.directionOrFacing(desired, g.current.roll_heading);
                g.aimAt(calc.turnShare(g.current.roll_heading, aim, calc.ease(progress, roll_turn_start, 0.98)));
            }
            g.advanceTurn();
            const velocity = rl.math.vector3Lerp(forward, stride, exit);
            const to = offset(g.pos, velocity, tick);
            if (progress < hero_action.roll_recovery_start) props.charge(&g.fx, area, g.pos, to, g.bodyRadius());
            g.pos = game_bodies.moveHero(g, g.pos, to, area);
            walking.* = progress >= hero_action.roll_recovery_start and input.moving();
        },
        .swing, .heavy => {
            const last_pos = g.pos;
            const last_face = g.face;
            g.advanceTurn();
            const heavy = g.current.action == .heavy;
            const spear = g.current.weapon == .spear;
            const swing_arc = strikeArc(g.current.weapon, heavy, heavy_arc);
            const w = strikeWeight(g.current.weapon, g.current.action).?;
            const fraction = melee.advanceFraction(progress, w.contact);
            const push = fraction - melee.advanceFraction(before, w.contact);
            if (push > 0) {
                const from = g.pos;
                g.pos = game_bodies.moveHero(g, from, offset(from, g.face, w.advance * push), area);
                g.current.step_distance += std.math.clamp(calc.dotXZ(g.pos.subtract(from), g.face), 0, w.advance * push);
                if (fraction >= melee.plant and fraction - push < melee.plant) g.current.step_plant = g.current.step_distance / fraction;
            }
            const crossing = before < w.contact and progress >= w.contact;
            if (crossing) {
                @import("sound_bank.zig").emit(if (heavy) .heavy_swing else .swing);
                game_harm.jolt(&g.feel, .{ .high = w.rumble });
                if (g.current.bridge_chop orelse interaction.nearbyBridge(g.pos, g.face, area, swing_arc)) |i| {
                    area.fellBridge(i);
                    game_harm.jolt(&g.feel, .{ .low = 0.45, .high = 0.55 });
                }
            }
            const active = if (spear) crossing else if (heavy)
                progress >= melee.heavy_active_start and before < melee.heavy_end
            else
                progress >= melee.light_start and before < melee.light_end;
            if (active and g.current.bridge_chop == null) {
                const breath = g.motion.breathLift();
                const edge = melee.CuttingEdge.forAttack(g.pos, g.face, g.current.weapon, progress, .{ .strong = heavy, .left = g.current.left, .cut = g.current.cut }, breath).?;
                const between = if (!heavy and g.current.weapon.isBlade() and before >= melee.light_start)
                    melee.CuttingEdge.forAttack(last_pos.lerp(g.pos, 0.5), last_face.lerp(g.face, 0.5).normalize(), g.current.weapon, (before + progress) * 0.5, .{ .strong = false, .left = g.current.left, .cut = g.current.cut }, breath)
                else
                    null;
                for (g.foes, 0..) |*f, i| {
                    if (f.hp == 0 or g.current.struck.isSet(i)) continue;
                    if (!f.contactsNear(edge.from, edge.to, edge.margin) and (between == null or !f.contactsNear(between.?.from, between.?.to, between.?.margin))) continue;
                    var bodies = f.meleeContacts();
                    var landed: ?Contact = null;
                    while (bodies.next()) |body| {
                        if (!edge.touches(body.pos, body.radius, body.span, area) and (between == null or !between.?.touches(body.pos, body.radius, body.span, area))) continue;
                        if (landed == null or (body.part == .weak and landed.?.part != .weak)) {
                            landed = body;
                            if (body.span == null) break;
                        }
                    }
                    if (landed) |body| strike(g, i, g.current.action, body, area);
                }
                cutVines(g, heavy, area);
                const last = if (heavy) melee.heavy_end else melee.light_end;
                if (spear or progress >= last) props.swing(&g.fx, area, g.pos, g.face, hero_action.strikeReach(g.current.weapon) - arena.actor_radius, swing_arc);
            }
        },
        .quick_shot, .charged_shot, .cast => projectile: {
            const shot = g.current.action.shot();
            const contact = if (shot) |profile| profile.weight.contact else if (g.holdsCharge()) hero_action.cast_channel else hero_action.cast_release;
            const held = if (g.current.charge) |charge| charge.phase == .held else false;
            if (before < contact and g.current.charge == null) {
                if (g.lockedFacing(g.aimFacing())) |aim| g.aimAt(aim);
            }
            g.advanceTurn();
            if (before < contact or held) {
                if (shot) |profile| g.aimBow(profile, area);
                if (progress >= contact or held) {
                    if (g.current.charge) |*charge| {
                        if (charge.phase != .committed and !charge.released(input)) {
                            charge.phase = .held;
                            g.current.timer = g.current.duration * (1 - contact);
                            g.traveler.rest = @max(g.traveler.rest, g.current.timer + action_recovery_delay);
                            break :projectile;
                        }
                    }
                    g.current.charge = null;
                    if (shot) |w| game_projectiles.fireArrow(g, w, area) else castSpell(g, area);
                }
            }
        },
        .hook => {
            const contact = hero_action.hook_shot.contact;
            if (g.hook != null) {
                g.current.timer = left;
                g.traveler.rest = @max(g.traveler.rest, left + action_recovery_delay);
            } else if (before < contact) {
                game_hook.aim(g, area);
                if (progress >= contact) game_hook.fire(g, area);
            }
        },
        .drink => {
            g.advanceTurn();
            if (g.drinking) |item| {
                const contact = game_hero.useContact(item);
                if (before < contact and progress >= contact) game_hero.finishUse(g, item, area) else if (item == .crystal_echo) game_hero.chimeEcho(g);
            }
        },
        .parry, .stagger => g.advanceTurn(),
        .idle => unreachable,
    }
    if (g.current.timer == 0) {
        if (g.current.action == .swing) g.current.chain = hero_action.chain_window;
        g.endAction();
    }
}

const heavy_arc: f32 = 0.42;
const heavy_vine_arc: f32 = 0.58;

fn strikeArc(weapon: Weapon, heavy: bool, wide: f32) f32 {
    return if (weapon == .spear) 0.94 else if (heavy) wide else 0.02;
}

pub fn cutVines(g: *Game, heavy: bool, area: *arena.Arena) void {
    for (g.caves.slice(), 0..) |*c, i| {
        if (c.hp == 0 or g.current.struck_vines.isSet(i) or !interaction.caveFront(c.at, g.pos)) continue;
        const offset_x = std.math.clamp(c.at.across(g.pos), -c.at.half, c.at.half);
        const touch = c.at.target().add(calc.rightXZ(c.at.into).scale(offset_x));
        if (!torsoStrike(g.pos, g.face, touch, hero_action.strikeReach(g.current.weapon), strikeArc(g.current.weapon, heavy, heavy_vine_arc), area)) continue;
        @import("sound_bank.zig").emit(.cut_vines);
        g.current.struck_vines.set(i);
        c.hp = if (heavy) 0 else c.hp - 1;
        c.hit = g.time;
        game_harm.impact(&g.feel, if (heavy) .heavy_hit else .hit);
    }
}

pub fn strike(g: *Game, index: usize, action: Action, contact: Contact, area: *arena.Arena) void {
    const w = strikeWeight(g.current.weapon, action).?;
    const riposte: f64 = if (g.current.riposte) g.traveler.stats.factor(.riposte_damage) else 1;
    const damage = riposte * g.traveler.stats.weaponDamage(g.current.weapon, w.damage);
    var hit = w.hit;
    hit.lightning = g.current.lightning;
    hit.stun *= g.traveler.stats.factor(.stun);
    hit.knockback *= g.traveler.stats.factor(.knockback);
    g.current.struck.set(index);
    landWeaponHit(g, index, hit, damage, contact, calc.dirXZ(g.pos, g.foes[index].pos), if (action == .heavy) .heavy_hit else .hit, area);
}

pub fn landWeaponHit(g: *Game, index: usize, effect: HitEffect, damage: f64, contact: Contact, direction: V, landed: Feedback, area: *arena.Arena) void {
    const f = &g.foes[index];
    if (f.hp == 0 or f.disguised()) return;
    const t = f.tune();
    const fire: f64 = @floatFromInt(effect.fire);
    const lightning: f64 = @floatFromInt(effect.lightning);
    if (deflects(g, f, direction, damage + fire + lightning, landed, area)) return;
    const weakness = if (contact.part == .weak) f.weakness() else 1;
    const total = f.resisted(effect.element, damage) + f.resistedDamage(.fire, fire) + f.resistedDamage(.lightning, lightning);
    const before = f.hp;
    f.wound(total * weakness);
    const lost = before - f.hp;
    if (f.hp > 0) {
        if (effect.ignites_pitch or effect.element == .fire or effect.fire > 0) @import("pitch.zig").burnCoat(f);
        if (effect.buildup) |kind| f.weapon_ailments.apply(kind, &f.indicators);
    }
    if (f.hp > 0 and f.lantern_motion == null) f.provoke();
    if (f.lantern_motion) |*m| m.flinch(weakness > 1);
    f.velocity = offset(f.velocity, direction, effect.knockback * t.knockback_scale);
    if (f.hp != 0) {
        game_foes.dazeFoe(&g.traveler.passives, f, effect.stun);
        f.reactToHit(lost, direction);
    }
    _ = game_foes.resolveWound(g, index, direction, area);
    const spray: usize = @intFromFloat(@round(@as(f32, @floatFromInt(effect.spray)) * t.wound_scale));
    const bitten = offset(contact.pos, calc.dirXZ(contact.pos, g.pos), contact.radius);
    var spill = if (contact.mark == null) f.pos else bitten;
    switch (f.behavior()) {
        .skeleton_warrior => {
            g.fx.burst(.stone_chip, f.pos, direction, 6, 0.7);
            game_harm.impact(&g.feel, landed);
            return;
        },
        .great_twinned_toad => {
            const hard = landed == .heavy_hit or f.state == .stunned or f.hp == 0;
            toad_ai.bleed(f, g.pos, direction, .{ .spray = spray, .power = effect.spray_power, .hard = hard }, &g.fx);
            game_harm.jolt(&g.feel, if (hard) .{ .shake = 0.78, .low = 0.89 } else .{ .shake = 0.4, .low = 0.49 });
            spill = bitten;
        },
        .twinned_centipede, .mother_lantern => {
            spatter(&g.fx, f, contact, direction, weakness, spray, effect.spray_power);
            for (0..4) |_| g.fx.drip(contact.pos, 0.3, t.fluid);
        },
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .larva, .sporeling, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {
            spatter(&g.fx, f, contact, direction, weakness, spray, effect.spray_power);
        },
    }
    if (t.spores) g.fx.burst(.spore, f.pos, zero, 5, 0.4);
    g.fx.stain(spill, direction, effect.stain * t.wound_scale, t.fluid, area);
    game_harm.impact(&g.feel, if (weakness > 1) .heavy_hit else landed);
}

fn deflects(g: *Game, f: *Foe, direction: V, damage: f64, landed: Feedback, area: *arena.Arena) bool {
    switch (f.behavior()) {
        .bloat => {
            game_foes.defeat(g, f, area);
            game_harm.impact(&g.feel, landed);
            return true;
        },
        .skeleton_warrior => {
            if (!warrior.block(f, direction, damage, g.time, area, &g.fx)) return false;
            if (f.shield_hp == 0) {
                game_harm.jolt(&g.feel, guard_break_jolt);
            } else {
                game_harm.impact(&g.feel, .block);
                game_harm.jolt(&g.feel, .{ .low = 0.48, .high = 0.83 });
            }
            return true;
        },
        .pib, .slime, .regal_slime, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => return false,
    }
}

fn spatter(effects: *fx.Effects, f: *const Foe, contact: Contact, direction: V, weakness: f32, spray: usize, power: f32) void {
    const kind = fx.fluidKind(f.tune().fluid);
    if (contact.mark) |mark| {
        effects.burstAt(kind, mark, direction.negate(), @intFromFloat(@round(@as(f32, @floatFromInt(spray)) * weakness)), power);
    } else effects.burst(kind, f.pos.add(v(0, f.hop_height, 0)), direction, spray, power);
}

pub fn castSpell(g: *Game, area: *arena.Arena) void {
    switch (g.traveler.memorized orelse return) {
        .firebolt => game_projectiles.fireBolt(g, area),
    }
}

pub fn castPoint(g: *const Game) V {
    return combat.castPoint(g.pos, g.aimFacing());
}

pub fn spellDamage(g: *const Game, spell: *const hero_action.SpellTuning) f64 {
    return g.traveler.stats.weaponDamage(g.current.weapon, spell.damage.of(g.current.weapon));
}
