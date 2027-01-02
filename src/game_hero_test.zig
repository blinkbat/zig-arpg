const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const game_attack = @import("game_attack.zig");
const game_bodies = @import("game_bodies.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_rest = @import("game_rest.zig");
const hero_action = @import("hero_action.zig");
const projectiles = @import("projectile.zig");
const progression = @import("progression.zig");
const combat = @import("combat.zig");
const foe_model = @import("foe.zig");
const game_fixture = @import("game_fixture.zig");
const arena = @import("arena.zig");
const bow = @import("bow.zig");
const calc = @import("calc.zig");
const targeting = @import("targeting.zig");
const sim_time = @import("sim_time.zig");
const world_file = @import("world.zig");
const game_hero = @import("game_hero.zig");

const Game = game.Game;
const Action = hero_action.Action;
const BodyContacts = game_bodies.BodyContacts;
const BowShot = projectiles.BowShot;
const Capstone = progression.Capstone;
const Charge = hero_action.Charge;
const Feedback = combat.Feedback;
const BeltItem = @import("consumables.zig").BeltItem;
const Foe = foe_model.Foe;
const FoeState = foe_model.FoeState;
const Input = hero_action.Input;
const Stats = hero_action.Stats;
const Weapon = hero_action.Weapon;
const action_recovery_delay = hero_action.action_recovery_delay;
const advance = game_fixture.advance;
const charged_shot = hero_action.charged_shot;
const crystalTestWorld = game_fixture.crystalTestWorld;
const damage_tip_delay = game_harm.damage_tip_delay;
const deadeye_speed_scale = game_projectiles.deadeye_speed_scale;
const drink_time = hero_action.drink_time;
const duel = game_fixture.duel;
const gateZ = game_fixture.gateZ;
const heavy_strike = hero_action.heavy_strike;
const hurt_flash = game.hurt_flash;
const light_strike = hero_action.light_strike;
const loadedArena = game_fixture.loadedArena;
const loneFoe = game_fixture.loneFoe;
const loneSlime = game_fixture.loneSlime;
const max_hp = hero_action.max_hp;
const offset = calc.offsetXZ;
const quick_shot = hero_action.quick_shot;
const restUntilRenewed = game_fixture.restUntilRenewed;
const roll_radius = hero_action.roll_radius;
const roll_time = hero_action.roll_time;
const stagger_time = combat.stagger_time;
const starting_life_flasks = hero_action.starting_life_flasks;
const strikeWeight = hero_action.strikeWeight;
const stun_damage = foe_model.stun_damage;
const stun_time = foe_model.stun_time;
const terrain = arena.terrain;
const tick = sim_time.tick;
const ticksOf = sim_time.ticksOf;
const torso_y = combat.torso_y;
const V = rl.Vector3;
const v = V.init;
const windrunner_cost_scale = game_hero.windrunner_cost_scale;
const withNodes = game_fixture.withNodes;
const zero = calc.zero;

test "a missed parry opens for one short interval and commits through recovery" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    g.clearFoes();
    g.update(.{ .parry = true }, area);
    try std.testing.expect(g.current.action == .parry and !g.guard and !game_harm.parryActive(&g));
    advance(&g, 6, .{}, area);
    try std.testing.expect(game_harm.parryActive(&g));
    advance(&g, 16, .{}, area);
    try std.testing.expect(game_harm.parryActive(&g));
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.current.action == .parry and !g.guard and !game_harm.parryActive(&g));
    advance(&g, 26, .{ .guard = true }, area);
    try std.testing.expect(g.current.action == .idle and g.guard and !game_harm.parryActive(&g));

    g.deinit();
    g = duel(area);
    g.update(.{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.block, g.feel.feedback);
}

test "light stagger uses max health on both sides and clears only the broken meter" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.golem, 4, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.windUp(0);
    f.hp = 100;
    g.traveler.hp = 150;
    game_attack.start(&g, .heavy);
    g.queue.action = .roll;
    g.queue.time = hero_action.queue_window;
    game_harm.receiveHit(&g, null, .{ .damage = 70, .away = zero, .crushing = false }, area);
    game_attack.landWeaponHit(&g, 0, light_strike.hit, 25, f.ownBody(), g.face, .hit, area);
    try std.testing.expect(g.current.action == .heavy and g.queue.action == .roll);
    try std.testing.expect(f.state == .windup and f.hp == 75);
    game_attack.landWeaponHit(&g, 0, light_strike.hit, 5, f.ownBody(), g.face, .hit, area);
    try std.testing.expectEqual(FoeState.stagger, f.state);
    try std.testing.expectEqual(stagger_time, f.timer);
    try std.testing.expectEqual(2 * light_strike.hit.stun, f.stun);
    try std.testing.expectEqual(0, f.poise.active_damage);
    try std.testing.expectEqual(70, g.traveler.poise.active_damage);
    advance(&g, ticksOf(hurt_flash) + 1, .{}, area);
    try std.testing.expect(game_harm.vulnerable(&g) and f.state != .stagger);
    game_harm.receiveHit(&g, null, .{ .damage = 5, .away = zero, .crushing = false }, area);
    try std.testing.expect(g.current.action == .stagger and g.queue.action == .idle);
    try std.testing.expectEqual(stagger_time, g.current.duration);
    advance(&g, ticksOf(stagger_time), .{}, area);
    try std.testing.expect(g.current.action == .idle and !game_harm.vulnerable(&g));
}

test "expired hits cannot interrupt a later action and a full stun wins on the same hit" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.golem, 4, area);
    defer g.deinit();
    const f = &g.foes[0];
    g.traveler.tips.damage.seen = true;
    game_harm.receiveHit(&g, null, .{ .damage = 70, .away = zero, .crushing = false }, area);
    game_attack.landWeaponHit(&g, 0, light_strike.hit, 25, f.ownBody(), g.face, .hit, area);
    advance(&g, combat.Poise.duration, .{}, area);
    f.windUp(0);
    game_attack.start(&g, .swing);
    game_harm.receiveHit(&g, null, .{ .damage = 5, .away = zero, .crushing = false }, area);
    game_attack.landWeaponHit(&g, 0, light_strike.hit, 5, f.ownBody(), g.face, .hit, area);
    try std.testing.expect(g.current.action == .swing and f.state == .windup);
    f.stun = f.stunThreshold() - heavy_strike.hit.stun;
    game_attack.landWeaponHit(&g, 0, heavy_strike.hit, 25, f.ownBody(), g.face, .heavy_hit, area);
    try std.testing.expect(f.state == .stunned and f.poise.active_damage == 0);
}

test "a stunned foe cannot act, takes extra damage, and stands once its bar drains" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    game_fixture.sturdy(&g.foes[0]);
    game_fixture.parryDuelHit(&g, area);
    const foe = &g.foes[0];
    const stun = foe.stun;
    game_attack.strike(&g, 0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(FoeState.stunned, foe.state);
    try std.testing.expectEqual(@as(u8, game_fixture.sturdy_hp - light_strike.damage * stun_damage), foe.hp);
    try std.testing.expectEqual(stun, foe.stun);
    const stunned_for = ticksOf(foe.stunLevel() * stun_time);
    advance(&g, stunned_for - 2, .{}, area);
    try std.testing.expect(foe.state == .stunned and foe.stun > 0 and g.traveler.hp == max_hp);
    advance(&g, 4, .{}, area);
    try std.testing.expect(foe.state != .stunned and foe.stun == 0 and foe.stuns == 1);
}

test "a Duelist's Ring doubles one strike made soon after a parry" {
    const area = try arena.testArena();
    defer area.destroy();
    const Strike = enum { first, second, late };
    var dealt: [2]std.EnumArray(Strike, u16) = @splat(.initFill(0));
    for (&dealt, [_]bool{ false, true }) |*totals, worn| {
        for ([_]bool{ false, true }) |late| {
            var g = duel(area);
            defer g.deinit();
            var rings = g.traveler.rings;
            rings.collect(.duelists_ring);
            if (worn) rings.wear(0, .duelists_ring);
            g.traveler.editRings(rings);
            const foe = &g.foes[0];
            foe.max_hp = 200;
            foe.hp = foe.max_hp;
            game_fixture.parryDuelHit(&g, area);
            try std.testing.expect(g.traveler.riposte > 0);
            if (late) advance(&g, ticksOf(hero_action.riposte_window) + 1, .{}, area);
            for (if (late) &[_]Strike{.late} else &[_]Strike{ .first, .second }) |which| {
                const before = foe.hp;
                game_attack.start(&g, .swing);
                game_attack.strike(&g, 0, .swing, foe.ownBody(), area);
                totals.set(which, before - foe.hp);
            }
        }
    }
    try std.testing.expect(dealt[0].get(.first) > 0 and dealt[0].get(.late) > 0);
    try std.testing.expectEqual(2 * dealt[0].get(.first), dealt[1].get(.first));
    try std.testing.expectEqual(dealt[0].get(.second), dealt[1].get(.second));
    try std.testing.expectEqual(dealt[0].get(.late), dealt[1].get(.late));
}

test "heavy blows build more stun for their damage than light ones" {
    try std.testing.expect(heavy_strike.hit.stun / @as(f32, heavy_strike.damage) > light_strike.hit.stun / @as(f32, light_strike.damage));
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.golem, area);
    defer g.deinit();
    const foe = &g.foes[0];
    game_attack.strike(&g, 0, .heavy, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(heavy_strike.hit.stun, foe.stun);
    game_attack.strike(&g, 0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectApproxEqAbs(heavy_strike.hit.stun + light_strike.hit.stun, foe.stun, 1e-6);
}

test "bow arrows keep bow scaling after a weapon swap and stop at the closest target or stone" {
    for ([_]bool{ false, true }) |blocked| {
        var map = world_file.World{};
        defer map.deinit();
        if (blocked) _ = try map.add(.{ .kind = .wall, .x = 0, .z = 2, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
        const area = try loadedArena(&map);
        defer area.destroy();
        var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .stats = Stats{ .dexterity = 30 }, .loadout = progression.Loadout{ .right_slot = 1 } }, area);
        defer g.deinit();
        g.foes[0] = .spawn(.golem, v(0, 0, 6));
        g.foes[1] = .spawn(.golem, v(0, 0, 4));
        game_attack.start(&g, .charged_shot);
        g.aimBow(&charged_shot, area);
        game_projectiles.fireArrow(&g, &charged_shot, area);
        g.traveler.loadout.put(.right, 1, .mace);
        var stopped = false;
        for (0..ticksOf(1)) |_| {
            game_projectiles.advanceArrows(&g, area, true);
            for (g.shots.constSlice()) |arrow| stopped = stopped or arrow.flight.stopped != null;
        }
        try std.testing.expect(stopped and g.shots.len == 0);
        try std.testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
        try std.testing.expectEqual(FoeState.idle, g.foes[0].state);
        try std.testing.expectEqual(if (blocked) FoeState.idle else FoeState.stagger, g.foes[1].state);
        try std.testing.expectEqual(g.foes[1].max_hp - if (blocked) @as(u8, 0) else 2 * charged_shot.weight.damage, g.foes[1].hp);
    }
}

test "bow at full draw points the nocked shaft through a locked foe above the hero" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    defer g.deinit();
    g.foes[0] = .spawn(.bloat, v(0, 0, 4));
    g.foes[0].pos.y += 2;
    g.target = .{ .foe = 0 };
    game_attack.start(&g, .charged_shot);
    g.current.timer = charged_shot.weight.time * (1 - charged_shot.weight.contact);
    g.aimBow(&charged_shot, area);
    try std.testing.expect(g.bow_direction.y > 0);
    var pose = @import("art.zig").Actors.init(&g, area);
    defer pose.deinit();
    const at = g.bowShelf().add(g.bow_direction.scale(bow.arrow_length - charged_shot.pull));
    try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(at, pose.rig.bowGlintPoint()), 0.0001);
    game_projectiles.fireArrow(&g, &charged_shot, area);
    for (0..ticksOf(0.5)) |_| game_projectiles.advanceArrows(&g, area, true);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);
}

test "locked arrows and Firebolts hit a bloat directly overhead" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1) }, area);
    defer g.deinit();
    g.foes[0] = .spawn(.bloat, zero);
    g.foes[0].pos.y = 4;
    g.target = .{ .foe = 0 };
    g.aimBow(&charged_shot, area);
    game_projectiles.fireArrow(&g, &charged_shot, area);
    for (0..ticksOf(0.5)) |_| game_projectiles.advanceArrows(&g, area, true);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);

    g.foes[0] = .spawn(.bloat, zero);
    g.foes[0].pos.y = 4;
    g.current.weapon = .wand;
    game_projectiles.fireBolt(&g, area);
    for (0..ticksOf(0.5)) |_| game_projectiles.advanceFirebolts(&g, area, true);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);
}

test "bow ammo survives an interrupted draw, a crystal rest and rising after death" {
    var map = world_file.World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .arrows = 3, .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    defer g.deinit();
    g.update(.{ .heavy = true }, area);
    try std.testing.expectEqual(Action.charged_shot, g.current.action);
    game_attack.start(&g, .stagger);
    advance(&g, ticksOf(stagger_time) + 1, .{}, area);
    try std.testing.expect(g.traveler.arrows == 3 and g.shots.len == 0);
    try restUntilRenewed(&g, area);
    try std.testing.expectEqual(@as(u8, 3), g.traveler.arrows);
    game_harm.die(&g, area);
    game_rest.rise(&g, area);
    try std.testing.expect(g.traveler.arrows == 3 and g.weapon() == .bow);
}

test "Firebolt retains its staff potency after a hand swap and stops at stone or the nearest foe" {
    for ([_]bool{ false, true }) |blocked| {
        var map = world_file.World{};
        defer map.deinit();
        if (blocked) _ = try map.add(.{ .kind = .wall, .x = 0, .z = 2, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
        const area = try loadedArena(&map);
        defer area.destroy();
        var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .stats = Stats{ .intelligence = 24 } }, area);
        defer g.deinit();
        g.current.weapon = .wand;
        game_projectiles.fireBolt(&g, area);
        const wand_damage = g.firebolts.constSlice()[0].damage;
        g.firebolts.len = 0;
        g.traveler.loadout.put(.right, 0, .staff);
        g.current.weapon = .staff;
        game_projectiles.fireBolt(&g, area);
        const damage = g.firebolts.constSlice()[0].damage;
        try std.testing.expect(damage > wand_damage);
        try std.testing.expect(damage > (Stats{}).weaponDamage(.staff, hero_action.firebolt.damage.staff));
        g.traveler.loadout.cycle(.right);
        g.traveler.stats = .{};
        g.foes[0] = .spawn(.golem, v(0, 0, 6));
        g.foes[1] = .spawn(.golem, v(0, 0, 4));
        for (0..ticksOf(1)) |_| game_projectiles.advanceFirebolts(&g, area, true);
        try std.testing.expectEqual(@as(usize, 0), g.firebolts.len);
        try std.testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
        try std.testing.expectEqual(g.foes[1].max_hp - if (blocked) @as(u8, 0) else @as(u16, @intFromFloat(damage)), g.foes[1].hp);
    }
}

test "starter weapon damage and fractional bonuses on separate foes" {
    const base = Stats{};
    try std.testing.expectEqual(500, base.maxHp());
    try std.testing.expectEqual(10, base.weaponDamage(.sword, light_strike.damage));
    try std.testing.expectEqual(15, base.weaponDamage(.sword, heavy_strike.damage));
    try std.testing.expectEqual(8, base.weaponDamage(.bow, quick_shot.weight.damage));
    try std.testing.expectEqual(24, base.weaponDamage(.bow, charged_shot.weight.damage));

    var imp_foe = Foe.spawn(.fire_imp, zero);
    for (0..4) |_| imp_foe.wound(base.weaponDamage(.sword, light_strike.damage));
    try std.testing.expectEqual(5, imp_foe.hp);
    imp_foe.wound(base.weaponDamage(.sword, light_strike.damage));
    try std.testing.expectEqual(0, imp_foe.hp);

    var stats = base;
    var first = Foe.spawn(.golem, zero);
    var second = Foe.spawn(.golem, zero);
    for (0..5) |_| {
        stats.modifiers.set(.melee_damage, 6);
        first.wound(stats.weaponDamage(.sword, light_strike.damage));
        stats.modifiers.set(.melee_damage, 8);
        second.wound(stats.weaponDamage(.sword, light_strike.damage));
    }
    try std.testing.expectEqual(53, first.max_hp - first.hp);
    try std.testing.expectEqual(54, second.max_hp - second.hp);
}

test "healing clears fractional damage only at full life and stun multiplies the whole hit" {
    var f = Foe.spawn(.golem, zero);
    f.wound(10.75);
    f.heal(5);
    f.wound(10.25);
    try std.testing.expectEqual(16, f.max_hp - f.hp);
    f.wound(10.75);
    f.heal(f.max_hp);
    f.state = .stunned;
    f.wound(10.75);
    try std.testing.expectEqual(21, f.max_hp - f.hp);
}

test "both starter sword attacks use dexterity and heavy weapons use strength" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .stats = Stats{ .dexterity = 30 } }, area);
    defer g.deinit();
    for ([_]Action{ .swing, .heavy }) |action| {
        const foe = &g.foes[0];
        foe.* = .spawn(.golem, zero);
        game_attack.strike(&g, 0, action, g.foes[0].ownBody(), area);
        try std.testing.expectEqual(foe.max_hp - 2 * action.strike().?.damage, foe.hp);
    }
    try std.testing.expectEqual(3, g.traveler.stats.weaponDamage(.mace, 3));
    g.traveler.stats.strength = 30;
    try std.testing.expectEqual(6, g.traveler.stats.weaponDamage(.mace, 3));
}

test "mace and poleaxe use strength even for their light moves" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .stats = Stats{ .strength = 30, .dexterity = 10 } }, area);
    defer g.deinit();
    g.clearFoes();
    for ([_]Weapon{ .mace, .poleaxe }) |item| {
        g.traveler.loadout.put(.right, 0, item);
        g.current.action = .idle;
        g.traveler.stamina = g.traveler.stats.maxStamina();
        g.update(.{ .attack = true }, area);
        try std.testing.expectEqual(Action.swing, g.current.action);
        try std.testing.expectEqual(item, g.current.weapon);
        const weight = strikeWeight(item, .swing).?;
        try std.testing.expect(weight.time > light_strike.time);
        const foe = &g.foes[0];
        foe.* = .spawn(.golem, zero);
        game_attack.strike(&g, 0, .swing, g.foes[0].ownBody(), area);
        try std.testing.expectEqual(foe.max_hp - 2 * weight.damage, foe.hp);
    }
}

test "belt use commits the original stack on completion and cures only poison" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.pib, 3, area);
    defer g.deinit();
    g.foes[0].ai = .idle_neutral;
    g.traveler.tips.skipPausing();
    const hero = &g.traveler;
    _ = hero.pouch.add(.murkberry, 1);
    hero.belt.put(4, .murkberry);
    hero.belt.index = 1;
    g.update(.{ .cycle_item = true }, area);
    try std.testing.expect(g.loadoutLocked() and g.drinking == null);
    try std.testing.expectEqual(BeltItem.murkberry, hero.belt.current().?);
    hero.ailments.poison.start(@import("ailments.zig").environmental_poison);
    g.update(.{ .use_item = true }, area);
    try std.testing.expectEqual(BeltItem.murkberry, g.drinking.?);
    g.update(.{ .roll = true }, area);
    try std.testing.expect(g.drinking == null and g.poisoned());
    try std.testing.expectEqual(1, hero.beltCount(.murkberry));
    advance(&g, ticksOf(roll_time) + 1, .{}, area);
    hero.ailments.burning.start(.{ .duration = 5, .per_second = 1 });
    g.update(.{ .use_item = true }, area);
    g.update(.{ .cycle_item = true }, area);
    try std.testing.expect(g.poisoned() and hero.belt.current() == .life);
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expect(!g.poisoned() and hero.ailments.burning.active());
    try std.testing.expectEqual(0, hero.beltCount(.murkberry));
    try std.testing.expect(hero.belt.slots[4] == null and hero.belt.current() == .life);
    try std.testing.expectEqual(starting_life_flasks, hero.life_flasks);
}

test "Brineberry restores 100 life evenly over 20 seconds and cannot stack" {
    var hero = game.Traveler{ .hp = 100 };
    _ = hero.pouch.add(.brineberry, 2);
    try std.testing.expect(!hero.useItems(.brineberry, 2));
    try std.testing.expect(hero.useItems(.brineberry, 1));
    try std.testing.expectEqual(100, hero.hp);
    for (1..101) |point| {
        for (1..ticksOf(0.2)) |_| game_harm.regenerateLife(&hero);
        try std.testing.expectEqual(99 + point, hero.hp);
        try std.testing.expect(!hero.useItems(.brineberry, 1));
        game_harm.regenerateLife(&hero);
        try std.testing.expectEqual(100 + point, hero.hp);
    }
    for (0..ticksOf(1)) |_| game_harm.regenerateLife(&hero);
    try std.testing.expectEqual(200, hero.hp);
    try std.testing.expectEqual(1, hero.usableItems(.brineberry));
}

test "Brineberry belt use keeps the berry if life fills before the action finishes" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const hero = &g.traveler;
    _ = hero.pouch.add(.brineberry, 1);
    hero.belt.put(0, .brineberry);
    hero.hp -= 1;
    g.update(.{ .use_item = true }, area);
    try std.testing.expectEqual(BeltItem.brineberry, g.drinking.?);
    game_rest.refillResources(hero);
    advance(&g, ticksOf(drink_time) + 1, .{}, area);
    try std.testing.expectEqual(1, hero.beltCount(.brineberry));
    hero.hp -= 1;
    g.update(.{ .use_item = true }, area);
    advance(&g, ticksOf(drink_time) + ticksOf(0.2), .{}, area);
    try std.testing.expectEqual(hero.stats.maxHp(), hero.hp);
    try std.testing.expect(hero.belt.slotOf(.brineberry) == null);
    try std.testing.expectEqual(0, hero.brineberry_ticks);
    hero.hp -= 5;
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expectEqual(hero.stats.maxHp() - 5, hero.hp);
}

test "a flask survives a small hit but an early roll or breaking poise interrupts it without spending a charge" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.traveler.hp = 150;
    const idle = @import("figure_pose.zig").heroRig(&g, area);
    g.update(.{ .use_item = true }, area);
    advance(&g, ticksOf(drink_time / 2), .{}, area);
    try std.testing.expectEqual(BeltItem.life, g.drinking.?);
    const sipping = @import("figure_pose.zig").heroRig(&g, area);
    try std.testing.expect(sipping.grip.y > idle.grip.y + 0.35 and sipping.flask.?.opacity > 0.8);
    g.endAction();
    g.update(.{ .use_item = true }, area);
    g.update(.{ .roll = true }, area);
    try std.testing.expectEqual(Action.roll, g.current.action);
    try std.testing.expect(g.drinking == null);
    try std.testing.expect(@import("figure_pose.zig").heroRig(&g, area).flask == null);
    advance(&g, ticksOf(roll_time) + 1, .{}, area);
    try std.testing.expectEqual(@as(u16, 150), g.traveler.hp);
    try std.testing.expectEqual(starting_life_flasks, g.traveler.life_flasks);

    g.update(.{ .use_item = true }, area);
    game_harm.receiveHit(&g, null, .{ .damage = 10, .away = zero, .crushing = false }, area);
    try std.testing.expect(g.current.action == .drink and g.drinking == .life);
    try std.testing.expectEqual(@as(u8, @intCast(damage_tip_delay)), g.traveler.tips.damage.delay_ticks.?);
    advance(&g, ticksOf(hurt_flash) + 1, .{}, area);
    try std.testing.expect(game_harm.vulnerable(&g) and g.current.action == .drink);
    game_harm.receiveHit(&g, null, .{ .damage = 65, .away = zero, .crushing = false }, area);
    try std.testing.expectEqual(Action.stagger, g.current.action);
    try std.testing.expect(g.drinking == null);
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expectEqual(@as(u16, 75), g.traveler.hp);
    try std.testing.expectEqual(starting_life_flasks, g.traveler.life_flasks);
}

test "a drink refuses every change of mind once committed and heals before it ends" {
    const area = try arena.testArena();
    defer area.destroy();
    const presses = [_]Input{ .{ .roll = true }, .{ .attack = true }, .{ .heavy = true }, .{ .parry = true } };
    for (presses) |press| {
        var g = Game.fresh(area);
        defer g.deinit();
        g.clearFoes();
        g.traveler.hp = 150;
        g.update(.{ .use_item = true }, area);
        while (g.actionProgress() < hero_action.drink_commit) g.update(.{}, area);
        while (g.traveler.hp == 150) {
            g.update(press, area);
            try std.testing.expectEqual(Action.drink, g.current.action);
        }
        try std.testing.expectApproxEqAbs(hero_action.drink_effect, g.actionProgress(), 2 * tick / drink_time);
        try std.testing.expectEqual(150 + hero_action.flask_heal, g.traveler.hp);
        try std.testing.expectEqual(starting_life_flasks - 1, g.traveler.life_flasks);
        while (g.current.timer > tick) {
            g.update(press, area);
            try std.testing.expectEqual(Action.drink, g.current.action);
        }
        advance(&g, 2, press, area);
        try std.testing.expect(g.current.action != .drink and g.current.action != .idle and g.drinking == null);
        try std.testing.expectEqual(150 + hero_action.flask_heal, g.traveler.hp);
        try std.testing.expectEqual(starting_life_flasks - 1, g.traveler.life_flasks);
    }
}

test "Evergreen capstone recovers a quarter of hit damage over time alongside life regeneration" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.evergreen});
    const initial = g.traveler.hp;
    game_harm.receiveHit(&g, null, .{ .damage = 200, .away = v(1, 0, 0), .crushing = false }, area);
    try std.testing.expectEqual(initial - 200, g.traveler.hp);
    const ordinary_per_second: u16 = @intFromFloat(g.traveler.stats.modifier(.life_regen));
    advance(&g, ticksOf(1.5), .{}, area);
    try std.testing.expect(g.traveler.hp > initial - 200 + ordinary_per_second);
    game_harm.receiveHit(&g, null, .{ .damage = 100, .away = v(1, 0, 0), .crushing = false }, area);
    advance(&g, ticksOf(1.5) + 1, .{}, area);
    try std.testing.expectEqual(@as(u32, 100), g.traveler.evergreen.active_damage);
    try std.testing.expectEqual(initial - 300 + 3 * ordinary_per_second + 62, g.traveler.hp);
    advance(&g, ticksOf(1.5) + 2, .{}, area);
    try std.testing.expectEqual(initial - 300 + 9 * ordinary_per_second / 2 + 75, g.traveler.hp);
    game_harm.loseHealth(&g, 5);
    try std.testing.expectEqual(@as(u32, 0), g.traveler.evergreen.active_damage);
}

test "removing a Copper Band at full remaining life cancels injury recovery and the pending tip" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try withNodes(&g, &.{.evergreen});
    const hero = &g.traveler;
    var rings = hero.rings;
    rings.collect(.copper_band);
    rings.wear(0, .copper_band);
    hero.editRings(rings);
    game_rest.refillResources(hero);
    game_harm.damageHealth(&g, 50, .{ .hit = .physical });
    try std.testing.expect(hero.tips.damage.delay_ticks != null and hero.evergreen.active_damage > 0);
    rings.wear(0, null);
    hero.editRings(rings);
    try std.testing.expectEqual(hero.stats.maxHp(), hero.hp);
    try std.testing.expect(hero.tips.damage.delay_ticks == null and !hero.tips.damage.seen);
    try std.testing.expectEqual(0, hero.evergreen.active_damage);
}

test "clearing equipment takes the rings and leaves every open ring slot" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const hero = &g.traveler;
    for (1..@TypeOf(hero.rings).slots + 1) |open| {
        var rings = hero.rings;
        rings.unlocked = @intCast(open);
        rings.collect(.copper_band);
        rings.wear(open - 1, .copper_band);
        hero.editRings(rings);
        g.clearEquipment();
        try std.testing.expect(!hero.rings.owns(.copper_band) and hero.rings.slotOf(.copper_band) == null);
        try std.testing.expectEqual(open, hero.rings.active().len);
    }
}

test "Earthshaker capstone extends a stun caused by the traveler" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.earthshaker});
    g.foes[0] = .spawn(.golem, v(0, 0, 4));
    const foe = &g.foes[0];
    game_foes.dazeFoe(&g.traveler.passives, foe, foe.stunThreshold());
    for (0..ticksOf(stun_time) + 1) |_| foe.settleStun();
    try std.testing.expectEqual(FoeState.stunned, foe.state);
    for (0..ticksOf(stun_time / 2)) |_| foe.settleStun();
    try std.testing.expectEqual(FoeState.chase, foe.state);
}

test "Bastion and Last Stand capstones use a held guard and replenish at a crystal" {
    var w = world_file.World{};
    defer w.deinit();
    try crystalTestWorld(&w);
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{ .bastion, .last_stand });
    g.traveler.loadout.left = .{ .buckler, .empty };
    g.traveler.stamina = 50;
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.guard);
    try std.testing.expectApproxEqAbs(50 + g.traveler.stats.staminaRegen(false) * tick, g.traveler.stamina, 0.0001);

    const away = g.face.negate();
    game_harm.receiveHit(&g, null, .{ .damage = 5, .away = away, .crushing = false }, area);
    try std.testing.expect(g.traveler.rest > 0);
    g.traveler.hp = 2;
    g.traveler.stamina = 4;
    g.foes[0] = .spawn(.golem, offset(g.pos, g.face, 5));
    g.setTarget(.{ .foe = 0 });
    game_harm.receiveHit(&g, null, .{ .damage = 5, .away = away, .crushing = false }, area);
    try std.testing.expectEqual(0, g.lockedFoe());
    g.clearFoes();
    try std.testing.expectEqual(@as(u16, 1), g.traveler.hp);
    try std.testing.expect(g.traveler.last_stand_spent and !game_harm.vulnerable(&g));
    try std.testing.expectEqual(Action.idle, g.current.action);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.rest);
    game_harm.loseHealth(&g, 5);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.hp);
    advance(&g, ticksOf(Capstone.last_stand_seconds) + 1, .{}, area);
    try std.testing.expect(game_harm.vulnerable(&g));
    game_harm.receiveHit(&g, null, .{ .damage = 25, .away = v(1, 0, 0), .crushing = true }, area);
    try std.testing.expectEqual(.dead, g.state);
    game_rest.rise(&g, area);
    try std.testing.expect(g.traveler.last_stand_spent);
    game_rest.sit(&g, 0, area);
    game_rest.renew(&g, area);
    try std.testing.expect(!g.traveler.last_stand_spent);
    g.traveler.hp = 2;
    game_harm.loseHealth(&g, 5);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.hp);
}

test "Windrunner capstone spends half as much on a sprint and recovers on the first stopped tick" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.windrunner});
    const initial = g.traveler.stamina;
    const run = Input{ .move = v(1, 0, 0), .run = true };
    g.traveler.rest = action_recovery_delay;
    advance(&g, 12, run, area);
    const spent = hero_action.run_cost * g.traveler.stats.factor(.sprint_cost) * windrunner_cost_scale * 12 * tick;
    try std.testing.expectApproxEqAbs(initial - spent, g.traveler.stamina, 0.001);
    g.update(.{}, area);
    try std.testing.expectApproxEqAbs(initial - spent + g.traveler.stats.staminaRegen(false) * tick, g.traveler.stamina, 0.001);
}

test "maximum bow reach fits the arrow preview and sustained releases" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .arrows = @as(u8, 24) }, area);
    defer g.deinit();
    g.clearFoes();
    g.traveler.stats.modifiers = progression.maximum_bonuses.modifiers;
    g.bow_direction = v(0, 0, -1);
    const course = game_projectiles.chargedCourse(&g, area);
    try std.testing.expect(course.motes.len > 0);
    try std.testing.expect(course.motes.constSlice()[course.motes.len - 1].along > 0.95);

    const interval = ticksOf(quick_shot.weight.time * quick_shot.weight.contact);
    var peak: usize = 0;
    while (g.traveler.arrows > 0) {
        game_projectiles.fireArrow(&g, &quick_shot, area);
        peak = @max(peak, g.shots.len);
        for (0..interval) |_| game_projectiles.advanceArrows(&g, area, true);
    }
    try std.testing.expect(peak > 1);
}

test "Deadeye capstone speeds up quick and charged arrows without changing their shot type" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.deadeye});
    g.bow_direction = v(0, 0, -1);
    for ([_]*const BowShot{ &quick_shot, &charged_shot }) |shot| {
        game_projectiles.fireArrow(&g, shot, area);
        const arrow = &g.shots.slice()[g.shots.len - 1];
        try std.testing.expectEqual(shot, arrow.shot);
        _ = arrow.advance(&.{}, area);
        const before = arrow.flight.distance;
        _ = arrow.advance(&.{}, area);
        try std.testing.expectApproxEqAbs(shot.speed * deadeye_speed_scale * tick, arrow.flight.distance - before, 0.0001);
    }
}

test "mana never recovers on its own without Intelligence" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{}, area);
    defer g.deinit();
    g.clearFoes();
    g.traveler.mana = 5;
    advance(&g, ticksOf(10), .{}, area);
    try std.testing.expectEqual(@as(f32, 5), g.traveler.mana);
}

test "Wellspring capstone recovers mana through the Firebolt windup and held charge" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .loadout = progression.Loadout{ .right = .{ .wand, .empty } }, .memorized = .firebolt }, area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.wellspring});
    try std.testing.expect(g.traveler.stats.manaRegen() > 0);
    g.traveler.mana = game_attack.castManaCost(&g.traveler);
    g.update(.{ .heavy = true, .heavy_held = true }, area);
    try std.testing.expectEqual(Action.cast, g.current.action);
    try std.testing.expectApproxEqAbs(g.traveler.stats.manaRegen() * tick, g.traveler.mana, 0.0001);
    advance(&g, ticksOf(hero_action.cast_time), .{ .heavy_held = true }, area);
    try std.testing.expectEqual(Charge.Phase.held, g.current.charge.?.phase);
    const mana = g.traveler.mana;
    g.update(.{ .heavy_held = true }, area);
    try std.testing.expectApproxEqAbs(mana + g.traveler.stats.manaRegen() * tick, g.traveler.mana, 0.0001);
}

test "expanded passive nodes affect life regeneration dodge and Firebolt" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{}, area);
    defer g.deinit();
    g.clearFoes();
    var traveler = progression.Character{ .memorized = .firebolt };
    traveler.loadout.right = .{ .wand, .empty };
    traveler.tree = try game_fixture.treeWith(&.{ .mending, .quickstep, .short_incantation, .conservation });
    game_rest.restoreCharacter(&g, traveler);

    g.traveler.hp -= 10;
    advance(&g, ticksOf(1) + 1, .{}, area);
    try std.testing.expectEqual(g.traveler.stats.maxHp() - 5, g.traveler.hp);
    game_attack.start(&g, .roll);
    try std.testing.expectApproxEqAbs(g.traveler.stats.maxStamina() - hero_action.roll_cost * g.traveler.stats.factor(.dodge_cost), g.traveler.stamina, 0.001);
    g.current.timer = g.current.duration * (1 - hero_action.roll_recovery_start - 0.01);
    try std.testing.expect(!game_harm.vulnerable(&g));

    g.endAction();
    const mana = g.traveler.mana;
    game_attack.start(&g, .cast);
    try std.testing.expectApproxEqAbs(hero_action.cast_time * g.traveler.stats.factor(.cast_time), g.current.duration, 0.001);
    try std.testing.expectApproxEqAbs(mana - hero_action.firebolt.mana * g.traveler.stats.factor(.mana_cost), g.traveler.mana, 0.001);
}

test "a charging pib hits through the open doorway but stops dealing damage across its lintel" {
    const area = try arena.testArena();
    defer area.destroy();
    const center = area.gates()[0].lintelCenter();
    for ([_]f32{ 0, center.y - torso_y }) |y| {
        var g = duel(area);
        defer g.deinit();
        g.pos = v(center.x, y, center.z + 0.4);
        const foe = &g.foes[0];
        foe.pos = v(center.x, y, center.z - 0.4);
        foe.face = v(0, 0, 1);
        foe.state = .dash;
        foe.timer = 0.2;
        game_foes.advanceDash(&g, foe, foe.tune().dash.?, area);
        try std.testing.expectEqual(y == 0, g.traveler.hp < max_hp);
    }
}

test "compact movement checks the whole segment and skips distant bodies" {
    const foes = [_]Foe{
        .spawn(.golem, v(20, 0, 0)),
        .spawn(.golem, v(0, 0, 3)),
        .spawn(.golem, v(0, 0, 6)),
    };
    var sweep = BodyContacts{ .foes = &foes, .at = zero, .to = v(0, 0, 6), .radius = roll_radius };
    try std.testing.expectEqual(foes[1].pos, sweep.next().?.pos);
    try std.testing.expectEqual(foes[2].pos, sweep.next().?.pos);
    try std.testing.expect(sweep.next() == null);
    var standing = BodyContacts{ .foes = &foes, .at = sweep.to, .to = sweep.to, .radius = arena.actor_radius };
    try std.testing.expectEqual(foes[2].pos, standing.next().?.pos);
    try std.testing.expect(standing.next() == null);
}

test "a roll fits into a narrow corridor and the hero can walk out before standing" {
    var map = world_file.World{};
    defer map.deinit();
    const half_gap = (arena.actor_radius + roll_radius) / 2;
    const wall_depth: f32 = 0.4;
    for ([_]f32{ -1, 1 }) |side| {
        _ = try map.add(.{ .kind = .wall, .x = side * (half_gap + wall_depth), .z = 0, .yaw = 90, .shape = .{ .w = 3, .d = wall_depth, .top = 2 } });
    }
    const area = try loadedArena(&map);
    defer area.destroy();
    const start = v(0, 0, -3.7);
    const center = v(0, 0, 0);
    try std.testing.expect(!area.fitsAt(center, arena.actor_radius));
    try std.testing.expect(area.fitsAt(center, roll_radius));
    var walking = Game.with(.{ .pos = start }, area);
    defer walking.deinit();
    advance(&walking, ticksOf(1), .{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(walking.pos.z < -3);

    var rolling = Game.with(.{ .pos = start }, area);
    defer rolling.deinit();
    rolling.update(.{ .roll = true, .move = v(0, 0, 1) }, area);
    try std.testing.expectEqual(roll_radius, rolling.bodyRadius());
    try std.testing.expect(roll_radius <= arena.actor_radius * 0.6);
    advance(&rolling, ticksOf(roll_time), .{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(rolling.pos.z > -2.5 and rolling.pos.z < 3);
    try std.testing.expect(rolling.current.action == .idle and rolling.compact_body and game_harm.vulnerable(&rolling));
    advance(&rolling, ticksOf(2), .{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(rolling.pos.z > 3 and !rolling.compact_body);
    try std.testing.expect(area.fitsAt(rolling.pos, arena.actor_radius));
}

test "stamina recovers under a quiet held guard even after blocking a hit" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    g.foes[0].timer = 0.25;
    advance(&g, 32, .{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.block, g.feel.feedback);
    g.foes[0].hp = 0;
    advance(&g, 400, .{ .guard = true }, area);
    try std.testing.expectEqual(@as(f32, hero_action.max_stamina), g.traveler.stamina);
    try std.testing.expect(g.guard and !game_harm.parryActive(&g));
}

test "remembered ground cannot acquire a lock and an existing lock has two seconds of sight grace" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, gateZ(area) - 0.55) }, area);
    g.foes[0].pos = v(arena.pillar_x, 0, gateZ(area) - 0.65);
    for (g.foes[1..]) |*f| f.hp = 0;
    defer g.deinit();
    g.vision.reveal(g.pos, area);
    g.target = g.sight().nearestTarget(area);
    try std.testing.expectEqual(0, g.lockedFoe());
    const visible = g.pos;
    g.pos = v(arena.pillar_x, 0, gateZ(area) + 1.5);
    const hidden = g.pos;
    g.vision.reveal(g.pos, area);
    g.refreshTarget(area);
    try std.testing.expect(g.lockedFoe() == 0 and g.sight().nearestTarget(area) == null);
    var hidden_actors = @import("art.zig").Actors.init(&g, area);
    defer hidden_actors.deinit();
    try std.testing.expect(hidden_actors.foes[0] == null);
    g.time = targeting.lock_sight_grace - 0.1;
    g.refreshTarget(area);
    try std.testing.expectEqual(0, g.lockedFoe());
    g.pos = visible;
    g.vision.reveal(g.pos, area);
    g.refreshTarget(area);
    try std.testing.expect(g.target_hidden_since == null);
    g.pos = hidden;
    g.vision.reveal(g.pos, area);
    g.time = 2;
    g.refreshTarget(area);
    g.time += targeting.lock_sight_grace;
    g.refreshTarget(area);
    try std.testing.expect(g.target == null);
}

test "taking a ladder drops guard and parry until the hero steps off" {
    const area = try arena.testArena();
    defer area.destroy();
    try game_fixture.onTerrainMap(area);
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = v(0.25, 0, 1.55);
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.guard and !game_harm.parryActive(&g));
    g.update(.{ .interact = true, .guard = true }, area);
    try std.testing.expect(g.climb != null and !g.guard and !game_harm.parryActive(&g));
    g.update(.{}, area);
    g.update(.{ .guard = true, .parry = true }, area);
    try std.testing.expect(g.climb != null and !g.guard and !game_harm.parryActive(&g));
    const ascent_ticks = ticksOf(terrain.step / terrain.climb_speed);
    advance(&g, ascent_ticks, .{ .move = v(0, 0, -1), .guard = true }, area);
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.climb == null and g.guard);
}

test "a shot released away from a wall leaves on the aimed side before the hero has turned" {
    var map = world_file.World{ .floor_w = 20, .floor_d = 20 };
    defer map.deinit();
    const edge = 1;
    arena.terrain.paint(&map, -4, 4, edge, 3, 4);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&map);
    var g = Game.with(.{ .pos = v(0, 0, edge - arena.actor_radius), .face = v(0, 0, 1) }, area);
    defer g.deinit();
    g.clearFoes();
    g.traveler.memorized = .firebolt;
    g.current.weapon = .staff;
    const chest = combat.torso(g.pos);
    try std.testing.expect(!area.clearStrike(chest, combat.castPoint(g.pos, g.face)));
    g.aimAt(v(0, 0, -1));
    game_projectiles.fireBolt(&g, area);
    try std.testing.expectEqual(@as(usize, 1), g.firebolts.len);
    const bolt = g.firebolts.constSlice()[0].flight;
    try std.testing.expect(bolt.dir.z < -0.98 and bolt.tip.z < g.pos.z);
    g.aimBow(&charged_shot, area);
    game_projectiles.fireArrow(&g, &charged_shot, area);
    try std.testing.expectEqual(@as(usize, 1), g.shots.len);
    try std.testing.expect(g.shots.constSlice()[0].flight.tip.z < g.pos.z);
}

test "Murkberry and Bloodcap prevent buildup for thirty seconds and clear existing ailments" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]f32{ 0, 0.4, 1 }) |dose| {
        var g = Game.fresh(area);
        defer g.deinit();
        const hero = &g.traveler;
        const poison = @import("ailments.zig").environmental_poison;
        const bleed = foe_model.Ailment{ .duration = 4, .per_second = 10 };
        game_harm.addPoison(hero, poison, dose);
        hero.ailments.bleed.add(bleed, dose);
        hero.ailments.spurt = 0.2;
        _ = hero.pouch.add(.bloodcap, 2);
        _ = hero.pouch.add(.murkberry, 2);
        try std.testing.expect(hero.useItems(.bloodcap, 1));
        try std.testing.expectEqual(0, hero.ailments.spurt);
        try std.testing.expectEqual(dose > 0, hero.ailments.poison.fraction() > 0);
        try std.testing.expect(hero.useItems(.murkberry, 1));
        try std.testing.expect(!hero.useItems(.murkberry, 1) and !hero.useItems(.bloodcap, 1));
        for (0..ticksOf(30) - 1) |_| hero.buffs.advance();
        const hit = @import("foe_ai.zig").Hit{ .damage = 1, .away = v(0, 0, 1), .crushing = true, .afflictions = .{ .bleed = bleed, .poison = poison } };
        game_harm.receiveHit(&g, null, hit, area);
        try std.testing.expectEqual(0, hero.ailments.bleed.fraction());
        try std.testing.expectEqual(0, hero.ailments.poison.fraction());
        hero.buffs.advance();
        g.feel.flash = 0;
        game_harm.receiveHit(&g, null, hit, area);
        try std.testing.expect(hero.ailments.bleed.fraction() > 0 and hero.ailments.poison.fraction() > 0);
    }
}

test "Sporetender's Hood stops poison but only reduces chaos damage while worn" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const hero = &g.traveler;
    hero.outfit.collect(.sporetenders_hood);
    hero.outfit.wear(.head, .sporetenders_hood);
    const hp = hero.hp;
    game_harm.addPoison(hero, @import("ailments.zig").environmental_poison, 1);
    game_harm.damageHealth(&g, 100, .{ .exposure = .chaos });
    try std.testing.expectEqual(hp - 60, hero.hp);
    try std.testing.expectEqual(0, hero.ailments.poison.fraction());
    hero.outfit.wear(.head, null);
    game_harm.addPoison(hero, @import("ailments.zig").environmental_poison, 1);
    game_harm.damageHealth(&g, 100, .{ .exposure = .chaos });
    try std.testing.expectEqual(hp - 160, hero.hp);
    try std.testing.expect(g.poisoned());
}
