const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const game_bodies = @import("game_bodies.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_hero = @import("game_hero.zig");
const game_hook = @import("game_hook.zig");
const game_projectiles = @import("game_projectiles.zig");
const hero_action = @import("hero_action.zig");
const toad_ai = @import("toad_ai.zig");
const foe_model = @import("foe.zig");
const combat = @import("combat.zig");
const arc = @import("arc.zig");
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
const refused_kick = game_hero.refused_kick;
const roll_exit_end = game.roll_exit_end;
const roll_time = hero_action.roll_time;
const roll_turn_start = game.roll_turn_start;
const stagger_time = combat.stagger_time;
const strikeWeight = hero_action.strikeWeight;
const tick = sim_time.tick;
const torsoStrike = combat.torsoStrike;
const trail_ticks = game.trail_ticks;
const turnToward = calc.turnToward;
const v = V.init;
const zero = calc.zero;

pub fn cost(hero: *const Traveler, action: Action, item: Weapon) f32 {
    if (action.weight(item)) |w| return w.cost;
    return switch (action) {
        .roll => hero_action.roll_cost * hero.stats.factor(.dodge_cost),
        .cast => hero_action.cast_stamina,
        .idle, .swing, .heavy, .quick_shot, .charged_shot, .hook, .parry, .drink, .stagger => 0,
    };
}

pub fn castManaCost(hero: *const Traveler, charged: bool) f32 {
    const spell = hero.memorized orelse return 0;
    return hero_action.spellTuning(spell, charged).mana * hero.stats.factor(.mana_cost);
}

pub fn castsCharged(charge: ?Charge) bool {
    return if (charge) |c| c.source == .heavy else false;
}

// Tap and hold share a button, so defer the charge cost until held.
pub fn payOffHandCharge(g: *Game) bool {
    const charge = g.current.charge orelse return false;
    if (charge.source != .off_hand or charge.phase != .held) return false;
    const extra = castManaCost(&g.traveler, true) - castManaCost(&g.traveler, false);
    if (g.traveler.mana < extra) {
        game_hero.refuse(&g.feel, &g.feel.mana_flash, refused_kick);
        return false;
    }
    g.traveler.mana -= extra;
    return true;
}

pub fn start(g: *Game, action: Action) void {
    const gear = g.attackGear();
    startWith(g, action, gear.item, gear.left, if (action == .charged_shot) .{ .source = .heavy, .phase = .committed } else null);
}

pub fn startWith(g: *Game, action: Action, item: Weapon, left: bool, charge: ?Charge) void {
    beginAction(g, action, item, left, charge);
    g.traveler.stamina -= cost(&g.traveler, action, item);
    if (action == .cast) g.traveler.mana -= castManaCost(&g.traveler, castsCharged(charge));
    g.traveler.rest = g.current.duration + action_recovery_delay;
    if (action == .roll) {
        g.compact_body = true;
        g.current.roll_heading = g.face;
        g.fx.burst(.dust, g.pos, offset(zero, g.face, -1), 8, 0.55);
    }
}

pub fn beginAction(g: *Game, action: Action, item: Weapon, left: bool, charge: ?Charge) void {
    const duration: f32 = if (action.weight(item)) |w| w.time else switch (action) {
        .roll => roll_time,
        .parry => hero_action.parry_duration,
        .stagger => stagger_time * g.traveler.stats.factor(.stagger_recovery),
        .drink => drink_time,
        .cast => hero_action.cast_time * g.traveler.stats.factor(.cast_time),
        .idle, .swing, .heavy, .quick_shot, .charged_shot, .hook => unreachable,
    };
    const next = CurrentAction{
        .action = action,
        .timer = duration,
        .duration = duration,
        .weapon = item,
        .left = left and action.takesEitherHand(),
        .charge = charge,
        .cut = if (action == .swing and g.current.chain > 0 and g.current.cut == .fore) .back else .fore,
        .roll_heading = g.current.roll_heading,
        .roots = if (action.strike() != null) @as([trail_ticks]V, @splat(g.pos)) else g.current.roots,
    };
    g.current = next;
    g.drinking = null;
    g.guard = false;
}

pub fn advanceAction(g: *Game, input: Input, walking: *bool, area: *arena.Arena) void {
    if (g.current.action == .idle) return;
    if (g.current.charge) |*charge| {
        const aim = if (charge.phase == .committed) zero else charge.releaseAim(input) orelse input.aim;
        if (charge.phase == .drawing and charge.released(input)) charge.phase = .committed;
        g.face = g.lockedFacing(g.face) orelse calc.directionOrFacing(aim, g.face);
        g.pos = game_bodies.moveHero(g, g.pos, offset(g.pos, input.velocityAt(hero_motion.guard_speed * g.traveler.stats.factor(.move_speed)), tick), area);
        walking.* = input.moving();
    }
    const before = g.actionProgress();
    countDown(&g.current.timer);
    const progress = g.actionProgress();
    switch (g.current.action) {
        .roll => {
            const exit = calc.ease(progress, 0.27, roll_exit_end);
            const stride = input.moveVelocity(.{
                .guarding = g.canGuard() and input.guardActive(),
                .can_run = !g.traveler.sprint_exhausted and g.traveler.stamina > 0,
            }).scale(g.traveler.stats.factor(.move_speed));
            const forward = rl.math.vector3Scale(g.current.roll_heading, 11.8);
            if (progress >= roll_turn_start) {
                const desired = g.lockedFacing(g.current.roll_heading) orelse input.facingDirection();
                const aim = calc.directionOrFacing(desired, g.current.roll_heading);
                const turn = @abs(calc.angleXZ(g.current.roll_heading, aim)) * calc.ease(progress, roll_turn_start, 0.98);
                g.face = turnToward(g.current.roll_heading, aim, turn);
            }
            const velocity = rl.math.vector3Lerp(forward, stride, exit);
            g.pos = game_bodies.moveHero(g, g.pos, offset(g.pos, velocity, tick), area);
            walking.* = progress >= hero_action.roll_recovery_start and input.moving();
        },
        .swing, .heavy => {
            const heavy = g.current.action == .heavy;
            const swing_arc: f32 = if (heavy) 0.42 else 0.02;
            const w = strikeWeight(g.current.weapon, g.current.action).?;
            const lunge_from = w.contact - 0.19;
            const lunge_to = w.contact + 0.11;
            const push = calc.ease(progress, lunge_from, lunge_to) - calc.ease(before, lunge_from, lunge_to);
            if (push > 0) g.pos = game_bodies.moveHero(g, g.pos, offset(g.pos, g.face, w.advance * push), area);
            const crossing = before < w.contact and progress >= w.contact;
            if (crossing) {
                game_harm.jolt(&g.feel, .{ .high = w.rumble });
                if (g.current.bridge_chop orelse interaction.nearbyBridge(g.pos, g.face, area, swing_arc)) |i| {
                    area.fellBridge(i);
                    game_harm.jolt(&g.feel, .{ .low = 0.45, .high = 0.55 });
                }
            }
            const spear = g.current.weapon == .spear;
            const active = if (heavy and !spear) progress >= melee.heavy_active_start and before < melee.heavy_end else crossing;
            if (active and g.current.bridge_chop == null) {
                const breath = g.motion.breathLift();
                const blade = melee.CuttingEdge.forAttack(g.pos, g.face, g.current.weapon, progress, .{ .strong = heavy, .left = g.current.left }, breath);
                const reach = hero_action.strikeReach(g.current.weapon);
                for (&g.foes, 0..) |*f, i| {
                    if (f.hp == 0 or g.current.struck.isSet(i)) continue;
                    if (blade) |edge| {
                        if (!f.contactsNear(edge.from, edge.to, melee.edge_slop)) continue;
                    } else if (!f.contactsNear(g.pos, g.pos, reach)) continue;
                    var bodies = f.meleeContacts();
                    var landed: ?Contact = null;
                    while (bodies.next()) |body| {
                        const hit = if (blade) |edge|
                            edge.touches(body.pos, body.radius, body.span, area)
                        else
                            body.withinBodyAt(g.pos.y) and
                                torsoStrike(g.pos, g.face, body.pos, reach + body.radius - arena.actor_radius, swing_arc, area);
                        if (!hit) continue;
                        if (landed == null or (body.part == .weak and landed.?.part != .weak)) {
                            landed = body;
                            if (body.span == null) break;
                        }
                    }
                    if (landed) |body| strike(g, i, g.current.action, body, area);
                }
                cutVines(g, heavy, area);
            }
        },
        .quick_shot, .charged_shot, .cast => projectile: {
            const shot = g.current.action.shot();
            const contact = if (shot) |profile| profile.weight.contact else hero_action.cast_release;
            const held = if (g.current.charge) |charge| charge.phase == .held else false;
            if (before < contact or held) {
                if (shot) |profile| {
                    g.face = g.lockedFacing(g.face) orelse g.face;
                    g.aimBow(profile, area);
                }
                if (progress >= contact or held) {
                    if (g.current.charge) |*charge| {
                        if (charge.phase != .committed and !charge.released(input)) {
                            charge.phase = .held;
                            g.current.timer = g.current.duration * (1 - contact);
                            g.traveler.rest = @max(g.traveler.rest, g.current.timer + action_recovery_delay);
                            break :projectile;
                        }
                    }
                    const charged = castsCharged(g.current.charge) or (shot == null and payOffHandCharge(g));
                    g.current.charge = null;
                    if (shot) |w| game_projectiles.fireArrow(g, w, area) else {
                        g.face = g.lockedFacing(g.face) orelse g.face;
                        castSpell(g, charged, area);
                    }
                }
            }
        },
        .hook => {
            const contact = hero_action.hook_shot.contact;
            if (before < contact and g.hook == null) {
                game_hook.aim(g, area);
                if (progress >= contact) game_hook.fire(g, area);
            }
            if (g.hook != null) {
                g.current.timer = g.current.duration * (1 - contact);
                g.traveler.rest = @max(g.traveler.rest, g.current.timer + action_recovery_delay);
            }
        },
        .drink => if (g.current.timer == 0) {
            if (g.drinking) |flask| game_hero.finishDrink(g, flask);
        },
        .idle, .stagger, .parry => {},
    }
    if (g.current.timer == 0) {
        if (g.current.action == .swing) g.current.chain = hero_action.chain_window;
        g.endAction();
    }
}

pub fn cutVines(g: *Game, heavy: bool, area: *arena.Arena) void {
    for (g.caves.slice(), 0..) |*c, i| {
        if (c.hp == 0 or g.current.struck_vines.isSet(i) or !interaction.caveFront(c.at, g.pos)) continue;
        const offset_x = std.math.clamp(c.at.across(g.pos), -c.at.half, c.at.half);
        const touch = c.at.target().add(calc.rightXZ(c.at.into).scale(offset_x));
        if (!torsoStrike(g.pos, g.face, touch, hero_action.strikeReach(g.current.weapon), if (heavy) 0.58 else 0.02, area)) continue;
        g.current.struck_vines.set(i);
        c.hp = if (heavy) 0 else c.hp - 1;
        c.hit = g.time;
        game_harm.impact(&g.feel, if (heavy) .heavy_hit else .hit);
    }
}

pub fn strike(g: *Game, index: usize, action: Action, contact: Contact, area: *arena.Arena) void {
    const w = strikeWeight(g.current.weapon, action).?;
    const damage = g.traveler.stats.weaponDamage(g.current.weapon, w.damage);
    var hit = w.hit;
    hit.stun *= g.traveler.stats.factor(.stun);
    hit.knockback *= g.traveler.stats.factor(.knockback);
    g.current.struck.set(index);
    landWeaponHit(g, index, hit, damage, contact, calc.dirXZ(g.pos, g.foes[index].pos), if (action == .heavy) .heavy_hit else .hit, area);
}

pub fn landWeaponHit(g: *Game, index: usize, effect: HitEffect, damage: f64, contact: Contact, direction: V, landed: Feedback, area: *arena.Arena) void {
    const f = &g.foes[index];
    // One strike of an Arc can fell a foe the next was aimed at.
    if (f.hp == 0 or f.disguised()) return;
    const t = f.tune();
    if (deflects(g, f, direction, damage, landed, area)) return;
    const weakness = if (contact.part == .weak) f.weakness() else 1;
    const before = f.hp;
    f.wound(damage * weakness);
    if (f.hp > 0 and f.lantern_motion == null) f.provoke();
    if (f.lantern_motion) |*m| m.flinch(weakness > 1);
    f.velocity = offset(f.velocity, direction, effect.knockback * t.knockback_scale);
    if (f.hp != 0) {
        game_foes.dazeFoe(&g.traveler.passives, f, effect.stun);
        f.staggerFromHit(before - f.hp);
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
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .larva, .sporeling, .fire_imp, .mimic, .corruptor, .fungal_warden, .fungal_brawler => {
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
        .pib, .slime, .regal_slime, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .fire_imp, .mimic, .corruptor, .fungal_warden, .fungal_brawler => return false,
    }
}

fn spatter(effects: *fx.Effects, f: *const Foe, contact: Contact, direction: V, weakness: f32, spray: usize, power: f32) void {
    const kind = fx.fluidKind(f.tune().fluid);
    if (contact.mark) |mark| {
        effects.burstAt(kind, mark, direction.negate(), @intFromFloat(@round(@as(f32, @floatFromInt(spray)) * weakness)), power);
    } else effects.burst(kind, f.pos.add(v(0, f.hop_height, 0)), direction, spray, power);
}

pub fn castSpell(g: *Game, charged: bool, area: *arena.Arena) void {
    switch (g.traveler.memorized orelse return) {
        .firebolt => game_projectiles.fireBolt(g, area),
        .arc => dischargeArc(g, charged, area),
    }
}

pub fn castPoint(g: *const Game) V {
    return combat.castPoint(g.pos, g.face);
}

pub fn spellDamage(g: *const Game, spell: *const hero_action.SpellTuning) f64 {
    return g.traveler.stats.weaponDamage(g.current.weapon, spell.damage.of(g.current.weapon));
}

pub fn arcCaster(g: *const Game) arc.Caster {
    return .{ .pos = g.pos, .face = g.face, .foes = &g.foes, .target = g.target, .target_tail = g.target_tail };
}

pub fn dischargeArc(g: *Game, charged: bool, area: *arena.Arena) void {
    const tip = game_projectiles.spellTip(g, area) orelse return;
    const spell = hero_action.spellTuning(.arc, charged);
    const damage = spellDamage(g, spell);
    const result = arc.discharge(arcCaster(g), tip, charged, g.fx.random(), area);
    for (result.bolts.constSlice()) |bolt| g.arcs.append(bolt) catch break;
    for (result.strikes.constSlice()) |*strike_at| {
        g.fx.burstAt(.shock, strike_at.mark, strike_at.direction, 6, 0.75);
        landWeaponHit(g, strike_at.index, spell.hit, damage, strike_at.contact, strike_at.direction, if (charged) .heavy_hit else .hit, area);
    }
    if (result.strikes.len == 0) g.fx.burstAt(.shock, result.bolts.constSlice()[0].to, g.face.negate(), 5, 0.6);
    if (result.shocks_hero and game_harm.vulnerable(g)) game_harm.receiveHit(g, null, .{ .damage = arc.self_damage, .away = zero, .crushing = true }, area);
}
