const World = @import("world.zig").World;
const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_items = @import("map_items.zig");
const map_names = @import("map_names.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_hero = @import("game_hero.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_rest = @import("game_rest.zig");
const hero_action = @import("hero_action.zig");
const foe_model = @import("foe.zig");
const loot_model = @import("loot.zig");
const interaction = @import("interaction.zig");
const rest_model = @import("rest.zig");
const game_fixture = @import("game_fixture.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const crystal_model = @import("crystal.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const hazard_model = @import("lantern_hazards.zig");
const progression = @import("progression.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");

const Game = game.Game;
const Action = hero_action.Action;
const Foe = foe_model.Foe;
const FoeKind = foe_model.FoeKind;
const FoeState = foe_model.FoeState;
const Item = map_items.Item;
const Loot = map_items.Loot;
const LootNotices = loot_model.LootNotices;
const Reach = interaction.Reach;
const Respawn = rest_model.Respawn;
const Stats = hero_action.Stats;
const Weapon = hero_action.Weapon;
const action_recovery_delay = hero_action.action_recovery_delay;
const advance = game_fixture.advance;
const cracked_fragment_value = @import("consumables.zig").Consumable.cracked_fragment.fragments();
const crystalTestWorld = game_fixture.crystalTestWorld;
const damage_tip_delay = game_harm.damage_tip_delay;
const distXZ = calc.distXZ;
const dodge_tip_range = game_foes.dodge_tip_range;
const hurt_flash = game.hurt_flash;
const loadedArena = game_fixture.loadedArena;
const quick_shot = hero_action.quick_shot;
const restUntilRenewed = game_fixture.restUntilRenewed;
const roll_radius = hero_action.roll_radius;
const stagger_time = combat.stagger_time;
const starting_life_flasks = hero_action.starting_life_flasks;
const starting_mana_flasks = hero_action.starting_mana_flasks;
const tick = sim_time.tick;
const ticksOf = sim_time.ticksOf;
const tuning = foe_model.tuning;
const V = rl.Vector3;
const v = V.init;
const zero = calc.zero;

test "the sword tip waits for the Tome to close and follows a left-hand equip" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    game_rest.restoreCharacter(&g, .new_game);
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.sword)));
    const hud = @import("hud.zig");
    const hud_tips = @import("hud_tips.zig");
    const size = hud.View.reference;
    const pointer = rl.Vector2.init(0, 0);
    try std.testing.expect(hud_tips.stepSwordTip(&g, .{ .confirm = true }, pointer, size, 0.2));
    var tome = @import("character_view.zig").State{};
    try std.testing.expect(tome.update(&g, .{ .menu = .{ .tome = true }, .pointer = pointer }, size, &.{}, 0.2));
    try std.testing.expect(!g.traveler.tips.sword.active and g.traveler.tips.sword.waiting_for_equip);

    tome = .{ .page = .equipment, .gear = .{ .slot = 2 } };
    for (0..2) |_| try std.testing.expect(!tome.update(&g, .{ .menu = .{ .confirm = true }, .pointer = pointer }, size, &.{}, 0.2));
    try std.testing.expectEqual(Weapon.sword, g.traveler.loadout.wielded(.left).?);
    try std.testing.expect(!g.traveler.tips.sword.active);
    try std.testing.expect(tome.update(&g, .{ .menu = .{ .tome = true }, .pointer = pointer }, size, &.{}, 0.2));
    try std.testing.expect(g.traveler.tips.sword.active and !g.traveler.tips.sword.waiting_for_equip);
    try std.testing.expectEqual(progression.Hand.left, g.traveler.tips.sword.hand.?);
    try std.testing.expect(hud_tips.stepSwordTip(&g, .{ .confirm = true }, pointer, size, 0.2));

    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expect(g.current.action == .swing and g.current.left and g.current.weapon == .sword);
    advance(&g, ticksOf(hero_action.attack_time + action_recovery_delay) + 1, .{}, area);
    g.update(.{ .parry = true }, area);
    try std.testing.expect(g.current.action == .heavy and g.current.left and g.current.weapon == .sword);
    try std.testing.expect(tome.update(&g, .{ .menu = .{}, .pointer = pointer }, size, &.{}, 0.2));
    try std.testing.expect(!g.traveler.tips.sword.active);
}

test "bow, buckler and flask tips pause once per pickup and dismiss separately" {
    const hud = @import("hud.zig");
    const hud_tips = @import("hud_tips.zig");
    var g = Game{};
    game_rest.restoreCharacter(&g, .new_game);
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.arrows)));
    try std.testing.expect(!g.tutorialPauses());
    var loot = Loot.one(.bow);
    loot.set(.buckler, 1);
    loot.set(.empty_flask, 1);
    try std.testing.expect(game_hero.acquire(&g.traveler, loot));
    inline for (.{ Game.Tutorial.bow, Game.Tutorial.buckler, Game.Tutorial.empty_flask }) |tip| {
        try std.testing.expectEqual(tip, g.tutorial(true).?);
        try std.testing.expect(hud_tips.stepTutorialTip(&g, .{}, .zero(), hud.View.reference, hud.ui_fade / 2));
        try std.testing.expectEqual(tip, g.tutorial(false).?);
        try std.testing.expect(g.tipOpacity() > 0 and g.tipOpacity() < 1);
        try std.testing.expect(hud_tips.stepTutorialTip(&g, .{}, .zero(), hud.View.reference, hud.ui_fade));
        try std.testing.expect(hud_tips.stepTutorialTip(&g, .{ .confirm = true }, .zero(), hud.View.reference, hud.ui_fade / 2));
        try std.testing.expect(g.tipOpacity() > 0 and g.tipOpacity() < 1);
        _ = hud_tips.stepTutorialTip(&g, .{}, .zero(), hud.View.reference, hud.ui_fade);
    }
    try std.testing.expect(!g.tutorialPauses());
    try std.testing.expect(game_hero.acquire(&g.traveler, loot));
    try std.testing.expect(!g.tutorialPauses());
}

test "first pickups stack, repeat toasts stack by item and both expire independently" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.cracked_fragment)));
    g.advanceNotices(1);
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.sword)));
    try std.testing.expectEqual(@as(usize, 2), g.traveler.loot_notices.popups.len);
    g.traveler.tips.sword = .{};
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.cracked_fragment)));
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.sword)));
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.cracked_fragment)));
    try std.testing.expect(!g.traveler.tips.sword.active);
    try std.testing.expectEqual(@as(u16, 3), g.traveler.pouch.count(.cracked_fragment));
    try std.testing.expectEqual(@as(usize, 2), g.traveler.loot_notices.toasts.len);
    try std.testing.expectEqual(@as(u16, 2), g.traveler.loot_notices.toasts.constSlice()[0].count);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.loot_notices.toasts.constSlice()[1].count);

    g.advanceNotices(LootNotices.duration - LootNotices.fade / 2 - 1);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), g.traveler.loot_notices.popups.constSlice()[0].opacity(g.traveler.loot_notices.time), 0.001);
    g.advanceNotices(1 - LootNotices.fade);
    try std.testing.expectEqual(Item.sword, g.traveler.loot_notices.popups.constSlice()[0].what.item);
    try std.testing.expectEqual(@as(usize, 2), g.traveler.loot_notices.toasts.len);
    g.advanceNotices(1);
    try std.testing.expect(g.traveler.loot_notices.popups.len == 0 and g.traveler.loot_notices.toasts.len == 0);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.loot_notices.time);
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.cracked_fragment)));
    try std.testing.expect(g.traveler.loot_notices.popups.len == 0 and g.traveler.loot_notices.toasts.len == 1);
}

test "the mana flask stays locked until a second charge, then joins the belt once" {
    const BeltItem = @import("consumables.zig").BeltItem;
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for ([_]progression.Character{ .new_game, .{ .flask_life = 0, .belt = .{ .index = 1 } } }) |saved| {
        game_rest.restoreCharacter(&g, saved);
        const hero = &g.traveler;
        try std.testing.expect(!hero.hasManaFlask() and hero.belt.slotOf(.mana) == null);
        try std.testing.expectEqual(BeltItem.life, hero.belt.current().?);
        try std.testing.expect(hero.life_flasks == hero.flask_capacity and hero.mana_flasks == 0);
        game_fixture.seatedAtCrystal(&g);
        try std.testing.expect(!game_rest.allotFlasks(&g, 0));

        try std.testing.expect(game_hero.acquire(hero, .one(.empty_flask)));
        try std.testing.expect(hero.hasManaFlask() and hero.belt.slotOf(.mana) != null);
        try std.testing.expectEqual(BeltItem.life, hero.belt.current().?);
        try std.testing.expect(game_rest.allotFlasks(&g, 0));
        try std.testing.expectEqual(hero.flask_capacity, hero.mana_flasks);

        hero.belt.remove(.mana);
        try std.testing.expect(game_hero.acquire(hero, .one(.empty_flask)));
        try std.testing.expect(hero.belt.slotOf(.mana) == null);
    }
}

test "Empty Flasks add only available capacity and leave spent charges empty" {
    var g = Game{};
    game_rest.restoreCharacter(&g, .{ .flask_capacity = 254, .flask_life = 0 });
    g.traveler.mana_flasks = 0;
    const loot = Loot{ .counts = .{ .empty_flask = 2 } };
    try std.testing.expect(game_hero.acquire(&g.traveler, loot));
    try std.testing.expectEqual(@as(u8, 255), g.traveler.flask_capacity);
    try std.testing.expectEqual(@as(u8, 1), g.traveler.flask_life);
    try std.testing.expectEqual(@as(u8, 0), g.traveler.life_flasks);
    try std.testing.expectEqual(@as(u8, 0), g.traveler.mana_flasks);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.loot_notices.popups.constSlice()[0].count);
    try std.testing.expect(game_hero.acquire(&g.traveler, loot));
    try std.testing.expectEqual(@as(usize, 0), g.traveler.loot_notices.toasts.len);
    game_rest.refillFlasks(&g.traveler);
    try std.testing.expectEqual(@as(u8, 1), g.traveler.life_flasks);
    try std.testing.expectEqual(@as(u8, 254), g.traveler.mana_flasks);
}

test "a full pouch leaves no loot notice and a full purse keeps the item" {
    const most = std.math.maxInt(u16);
    var g = Game{};
    defer g.deinit();
    g.traveler.pouch.counts.cracked_fragment = most - 1;
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.cracked_fragment)));
    try std.testing.expectEqual(@as(u16, 1), g.traveler.loot_notices.popups.constSlice()[0].count);
    try std.testing.expect(game_hero.acquire(&g.traveler, .one(.cracked_fragment)));
    try std.testing.expectEqual(@as(usize, 0), g.traveler.loot_notices.toasts.len);
    g.traveler.fragments = most - cracked_fragment_value;
    try std.testing.expect(!g.traveler.useItems(.cracked_fragment, 2));
    try std.testing.expect(g.traveler.useItems(.cracked_fragment, 1));
    try std.testing.expect(!g.traveler.useItems(.cracked_fragment, 1));
    try std.testing.expectEqual(most, g.traveler.fragments);
    try std.testing.expectEqual(@as(u16, most - 1), g.traveler.pouch.count(.cracked_fragment));
}

test "the traveler crosses maps whole with a waiting gear swap applied" {
    const area = try arena.testArena();
    defer area.destroy();
    var surface = Game.with(.{ .hp = 1, .fragments = 7, .arrows = 3, .last_stand_spent = true }, area);
    defer surface.deinit();
    var swapped = surface.traveler.loadout;
    swapped.cycle(.right);
    surface.pending_loadout = swapped;
    var cave = Game.fresh(area);
    defer cave.deinit();
    cave.takeTraveler(&surface);
    var expected = surface.traveler;
    expected.loadout = swapped;
    try std.testing.expectEqualDeep(expected, cave.traveler);
    try std.testing.expectEqual(null, cave.pending_loadout);
}

test "pickup popups and timed toasts follow the traveler across maps" {
    const area = try arena.testArena();
    defer area.destroy();
    var surface = Game.fresh(area);
    defer surface.deinit();
    surface.time = 60;
    try std.testing.expect(game_hero.acquire(&surface.traveler, .default));
    surface.advanceNotices(0.5);
    try std.testing.expect(game_hero.acquire(&surface.traveler, .default));
    surface.advanceNotices(0.5);
    surface.traveler.loot_notices.dismissPopup();

    var cave = Game.fresh(area);
    defer cave.deinit();
    cave.takeTraveler(&surface);
    const popup = cave.traveler.loot_notices.popups.constSlice()[0];
    const toast = cave.traveler.loot_notices.toasts.constSlice()[0];
    try std.testing.expectEqual(@as(f32, 1), cave.traveler.loot_notices.time - popup.at);
    try std.testing.expectEqual(@as(f32, 0.5), cave.traveler.loot_notices.time - toast.at);
    cave.advanceNotices(LootNotices.fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), popup.opacity(cave.traveler.loot_notices.time), 0.001);
    cave.advanceNotices(LootNotices.fade);
    try std.testing.expect(cave.traveler.loot_notices.popups.len == 0 and cave.traveler.loot_notices.toasts.len == 1);
    cave.traveler.loot_notices.dismissPopup();
    cave.advanceNotices(LootNotices.fade);
    try std.testing.expectEqual(@as(usize, 1), cave.traveler.loot_notices.toasts.len);
    cave.advanceNotices(LootNotices.duration);
    try std.testing.expect(cave.traveler.loot_notices.toasts.len == 0);
    try std.testing.expect(game_hero.acquire(&cave.traveler, .default));
    try std.testing.expect(cave.traveler.loot_notices.popups.len == 0 and cave.traveler.loot_notices.toasts.len == 1);
}

test "ranged hits wake night sleepers and restart pursuit beyond normal sight range" {
    var map = World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1) }, area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    g.target = .{ .foe = 0 };
    const f = &g.foes[0];
    f.* = .spawn(.pib, v(0, 0, 8));
    for (0..ticksOf(1)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(@as(f32, 1), f.sleep_weight);
    g.aimBow(&quick_shot, area);
    game_projectiles.fireArrow(&g, &quick_shot, area);
    for (0..ticksOf(0.5)) |_| game_projectiles.advanceArrows(&g, area, true);
    try std.testing.expectEqual(quick_shot.weight.damage, f.max_hp - f.hp);
    try std.testing.expect(f.state == .stagger);
    for (0..ticksOf(stagger_time)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.hp < f.max_hp and f.state == .chase);
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.face.z > 0 and f.face.z < 1);
    for (0..ticksOf(0.4)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.pos.z < 8 and f.face.z < -0.99);

    g.current.weapon = .wand;
    f.* = .spawn(.golem, v(0, 0, 8));
    f.headHome();
    game_projectiles.fireBolt(&g, area);
    for (0..ticksOf(1)) |_| game_projectiles.advanceFirebolts(&g, area, true);
    try std.testing.expect(f.hp < f.max_hp and f.state == .chase and f.return_left == 0);
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state != .returning and f.state != .idle);
}

test "crystal gains, spells and loadout survive death while carried fragments go to the bud" {
    var map = World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try std.testing.expect(game_hero.acquire(&g.traveler, .{ .counts = .{ .empty_flask = 2 } }));
    try std.testing.expectEqual(@as(u8, 3), g.traveler.flask_capacity);
    try std.testing.expectEqual(@as(u8, 1), g.traveler.life_flasks);
    const spare = 11;
    g.traveler.fragments = spare;
    var priced = g.traveler.passives;
    for (0..2) |_| {
        g.traveler.fragments += priced.price();
        priced.unspent += 1;
    }
    try std.testing.expect(!game_rest.allocatePassive(&g, .strength) and !game_rest.memorize(&g, .firebolt));
    try restUntilRenewed(&g, area);
    while (!game_rest.atCrystal(&g)) g.update(.{}, area);
    const before = g.traveler.stats;
    try std.testing.expect(game_rest.allocatePassive(&g, .strength));
    try std.testing.expect(game_rest.allocatePassive(&g, .vitality));
    try std.testing.expect(g.traveler.stats.maxHp() > before.maxHp());
    try std.testing.expect(game_rest.memorize(&g, .firebolt));
    try std.testing.expectEqual(@as(u8, 3), g.traveler.life_flasks);
    try std.testing.expect(!game_rest.allotFlasks(&g, 4));
    try std.testing.expect(game_rest.allotFlasks(&g, 1));
    g.traveler.loadout.put(.right, 0, .mace);
    g.traveler.pouch.counts.cracked_fragment = 6;
    game_harm.die(&g, area);
    try std.testing.expectEqual(@as(u16, 0), game_rest.character(&g).fragments);
    game_rest.rise(&g, area);
    try std.testing.expectEqual(@as(u16, 6), g.traveler.pouch.count(.cracked_fragment));
    try std.testing.expectEqual(@as(u16, spare), game_rest.localBud(&g).?.fragments);
    try std.testing.expectEqual(Weapon.mace, g.weapon());
    try std.testing.expectEqual(progression.Spell.firebolt, g.traveler.memorized.?);
    try std.testing.expectEqual(1, g.traveler.beltCount(.life));
    try std.testing.expectEqual(2, g.traveler.beltCount(.mana));
    try std.testing.expect(g.traveler.passives.has(.strength) and g.traveler.passives.has(.vitality));
    try std.testing.expectEqual(g.traveler.stats.maxHp(), g.traveler.hp);
}

test "a Crystalline Bud returns fragments once on interact without interrupting a swing" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const fallen = v(-3, 0, -3);
    g.pos = fallen;
    g.traveler.fragments = 40;
    g.traveler.hp = 1;
    game_harm.receiveHit(&g, null, .{ .damage = 1, .away = v(1, 0, 0), .crushing = true }, area);
    try std.testing.expectEqual(fallen, game_rest.localBud(&g).?.pos);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
    game_rest.rise(&g, area);
    g.clearFoes();
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
    g.pos = fallen.add(v(0.8, 0, 0));
    advance(&g, ticksOf(crystalline_bud.grow_time), .{}, area);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
    try std.testing.expect(g.reachable(area).? == .crystalline_bud);
    g.update(.{ .attack = true }, area);
    try std.testing.expectEqual(Action.swing, g.current.action);
    const before = g.actionProgress();
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(Action.swing, g.current.action);
    try std.testing.expect(g.actionProgress() > before);
    try std.testing.expectEqual(@as(u16, 40), g.traveler.fragments);
    try std.testing.expect(g.traveler.bud == null and g.fading_bud.?.recovered);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 40), g.traveler.fragments);
}

test "a Crystalline Bud clears Mother Lantern and nearby foes on death and on rising" {
    var map = World{ .start = .{ .x = 0, .z = 8 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .mother_lantern, .x = 0, .z = 0 });
    _ = try map.add(.{ .kind = .golem, .x = 6, .z = 0 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const boss = &g.foes[0];
    const guard = &g.foes[1];
    const home = guard.pos;
    guard.pos = v(-2, 0, -2);
    g.pos = boss.pos;
    g.traveler.fragments = 31;
    game_harm.die(&g, area);
    const nearby = game_rest.localBud(&g).?.pos;
    try std.testing.expect(area.fitsAt(nearby, arena.actor_radius));
    try std.testing.expect(distXZ(nearby, boss.pos) < 5);
    for (g.foes[0..2]) |*foe| {
        var bodies = foe.contacts();
        while (bodies.next()) |body| {
            const gap = if (foe == boss) crystalline_bud.reach + arena.actor_radius else arena.actor_radius;
            try std.testing.expect(distXZ(nearby, body.pos) >= body.radius + gap);
        }
    }
    game_rest.rise(&g, area);
    guard.pos = v(-5, 0, 0);
    g.pos = home;
    g.traveler.fragments = 19;
    game_harm.die(&g, area);
    try std.testing.expectEqual(home, game_rest.localBud(&g).?.pos);
    game_rest.rise(&g, area);
    const bud = game_rest.localBud(&g).?;
    try std.testing.expectEqual(home, guard.pos);
    try std.testing.expect(distXZ(home, bud.pos) >= guard.tune().girth + arena.actor_radius);
    try std.testing.expect(distXZ(home, bud.pos) < 2.3);
    g.pos = bud.pos;
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 19), g.traveler.fragments);
}

fn crowdFloor(g: *Game) void {
    for (0..16) |i| {
        const x = @as(f32, @floatFromInt(i % 4)) * 2 - 3;
        const z = @as(f32, @floatFromInt(i / 4)) * 2 - 3;
        g.foes[i] = .spawn(.golem, v(x, 0, z));
    }
}

test "Nikol takes his share even when the bud has no room to grow" {
    const robbery = @import("game_robbery.zig");
    var map = World{ .floor_w = 8, .floor_d = 8, .start = .{ .x = 0, .z = 0 } };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]u16{ 14, 1 }) |fragments| {
        var g = Game.fresh(area);
        defer g.deinit();
        crowdFloor(&g);
        g.foes[16] = .spawn(.bandit_lord, v(0, 0, 2));
        g.traveler.fragments = fragments;
        g.traveler.hp = 1;
        game_harm.receive(&g, &g.foes[16], 50, area);
        try std.testing.expect(g.traveler.bud.?.waiting and !g.canRise());
        for (0..sim_time.ticksOf(game.fall_time + 0.1)) |_| {
            if (g.script.active) break;
            try std.testing.expect(robbery.advance(&g));
        }
        try std.testing.expect(g.script.active);
        g.script.choose(&.{}, 0);
        try std.testing.expect(!robbery.advance(&g));
        try std.testing.expect(g.canRise() and g.fading_bud == null);
        if (fragments == 1) {
            try std.testing.expect(g.traveler.bud == null);
        } else {
            game_rest.rise(&g, area);
            try std.testing.expectEqual(@as(u16, 10), g.localBud().?.fragments);
        }
    }
}

test "a fully occupied floor holds the fragments until the bud can grow" {
    var map = World{ .floor_w = 8, .floor_d = 8, .start = .{ .x = 0, .z = 0 } };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    crowdFloor(&g);
    g.traveler.fragments = 14;
    game_harm.die(&g, area);
    try std.testing.expect(game_rest.localBud(&g) == null);
    game_rest.rise(&g, area);
    try std.testing.expectEqual(@as(u16, 14), game_rest.localBud(&g).?.fragments);
    try std.testing.expectEqual(zero, game_rest.localBud(&g).?.pos);
}

test "a later death replaces the bud on clear ground or clears it with no Fragments" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .wall, .x = 3, .z = 4, .shape = .{ .w = 0.8, .d = 0.35, .top = 2 } });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(-3, 0, -3);
    g.traveler.fragments = 40;
    game_harm.die(&g, area);
    const first = game_rest.localBud(&g).?.pos;
    game_rest.rise(&g, area);
    advance(&g, ticksOf(crystalline_bud.grow_time), .{}, area);
    const blocked = v(3, 0, 4);
    try std.testing.expect(!area.fitsAt(blocked, arena.actor_radius));
    g.pos = blocked;
    g.traveler.fragments = 7;
    game_harm.die(&g, area);
    const bud = game_rest.localBud(&g).?;
    try std.testing.expectEqual(@as(u16, 7), bud.fragments);
    try std.testing.expect(area.fitsAt(bud.pos, arena.actor_radius));
    try std.testing.expect(distXZ(blocked, bud.pos) <= 1.0);
    try std.testing.expectEqual(first, g.fading_bud.?.pos);
    try std.testing.expect(!g.fading_bud.?.recovered);
    game_rest.rise(&g, area);
    game_harm.die(&g, area);
    try std.testing.expect(g.traveler.bud == null);
}

test "a worn Mourner's Ring keeps every Fragment through one death, then breaks" {
    var map = World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    var rings = g.traveler.rings;
    rings.unlocked = 3;
    rings.collect(.mourners_ring);
    rings.wear(2, .mourners_ring);
    g.traveler.editRings(rings);
    g.traveler.fragments = 0;
    game_harm.die(&g, area);
    game_rest.rise(&g, area);
    try std.testing.expectEqual(@as(?usize, 2), g.traveler.rings.slotOf(.mourners_ring));
    g.traveler.fragments = 137;
    game_harm.die(&g, area);
    game_rest.rise(&g, area);
    try std.testing.expectEqual(@as(@TypeOf(g.traveler.fragments), 137), g.traveler.fragments);
    try std.testing.expect(g.traveler.bud == null and !g.traveler.rings.owns(.mourners_ring));
    try std.testing.expect(g.traveler.rings.valid());
    game_harm.die(&g, area);
    game_rest.rise(&g, area);
    try std.testing.expect(g.traveler.fragments == 0 and g.traveler.bud.?.fragments == 137);
}

test "resting leaves a defeated boss's fog door open at the crystal seat" {
    var map = World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const approach = map.start.z;
    map.start.z = 5;
    _ = try map.add(.{ .kind = .fog_door, .x = 0, .z = crystal_model.seat_gap, .shape = @import("jitter.zig").defaultShape(.fog_door), .boss = 1 });
    _ = try map.add(.{ .kind = .mother_lantern, .x = -10, .z = -10, .boss = 1 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    game_foes.defeat(&g, &g.foes[area.firstSpawn(.mother_lantern).?], area);
    g.pos.z = approach;
    try game_fixture.restUntilRenewed(&g, area);
    try std.testing.expect(area.gates()[0].fog.?.mist.cleared);
    try std.testing.expectEqual(0, g.foes[area.firstSpawn(.mother_lantern).?].hp);
    try std.testing.expect(area.fitsAt(g.pos, arena.actor_radius));
    try std.testing.expectEqual(g.pos, g.respawn.?.pos);
    try std.testing.expectEqual(g.pos, g.resting.?.seat);
}

test "renewing a crystal moves the seat clear of a mended rock" {
    var map = World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const approach = map.start.z;
    map.start.z = 5;
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = crystal_model.seat_gap, .brittle = 1 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try std.testing.expectEqual(.broke, area.crackBoulder(0));
    g.pos.z = approach;
    g.hazards.root = hazard_model.root_time;
    try std.testing.expect(g.reachable(area) == null);
    g.hazards.tear();
    try game_fixture.restUntilRenewed(&g, area);
    try std.testing.expect(!area.dropBoulders()[0].broken());
    try std.testing.expect(area.fitsAt(g.pos, arena.actor_radius));
    try std.testing.expectEqual(g.pos, g.respawn.?.pos);
    g.update(.{}, area);
    try std.testing.expectEqual(g.pos, g.resting.?.seat);
}

test "resting at a crystal seats the hero, renews him under the curtain and rises on input once he can listen" {
    var w = World{};
    defer w.deinit();
    try crystalTestWorld(&w);
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const pib = &g.foes[0];
    const home = pib.pos;
    try std.testing.expectEqual(FoeKind.pib, pib.kind);
    pib.pos = v(9, 0, 6);
    pib.hp = 1;
    g.traveler.hp = 1;
    g.traveler.life_flasks = 0;
    g.traveler.mana_flasks = 0;
    g.traveler.ailments.poison.remaining = 3;
    g.traveler.ailments.bleed.remaining = 2;
    g.traveler.ailments.spurt = game_harm.heartbeat / 2;
    g.items.add(.{ .pos = v(2, 0, 2), .born = 0, .dropped = true });
    const placed = g.items.len - 1;
    try std.testing.expectEqual(Reach{ .crystal = 0 }, g.reachable(area).?);
    g.climb = .{ .ladder = 0, .t = 0, .up = true };
    try std.testing.expect(g.reachable(area) == null);
    g.climb = null;
    g.current.action = .roll;
    try std.testing.expect(!std.meta.eql(g.reachable(area), @as(?Reach, .{ .crystal = 0 })));
    g.current.action = .idle;

    g.current.chain = hero_action.chain_window;
    g.update(.{ .interact = true, .guard = true }, area);
    try std.testing.expectEqual(@as(f32, 0), g.current.chain);
    try std.testing.expect(g.resting != null and g.reachable(area) == null and !g.guard);
    try std.testing.expectEqual(Respawn{ .pos = g.resting.?.seat, .face = g.resting.?.face_to }, g.respawn.?);
    advance(&g, ticksOf(rest_model.renew_time) - 2, .{ .interact = true, .move = v(1, 0, 0) }, area);
    const rest = g.resting.?;
    try std.testing.expect(!rest.renewed and rest.rising == null and rest.curtain() > 0.9);
    try std.testing.expectEqual(@as(i32, 1), g.traveler.hp);
    try std.testing.expectEqual(v(9, 0, 6), pib.pos);
    const foot = g.crystals.constSlice()[0].at.site().foot;
    try std.testing.expectApproxEqAbs(crystal_model.seat_gap, distXZ(g.pos, foot), 0.01);
    try std.testing.expect(rl.math.vector3DotProduct(g.face, calc.dirXZ(foot, g.pos)) < -0.999);

    advance(&g, 3, .{}, area);
    try std.testing.expect(g.resting.?.renewed);
    try std.testing.expectEqual(g.traveler.stats.maxHp(), g.traveler.hp);
    try std.testing.expectEqual(starting_life_flasks, g.traveler.life_flasks);
    try std.testing.expectEqual(starting_mana_flasks, g.traveler.mana_flasks);
    try std.testing.expect(!g.poisoned());
    try std.testing.expect(!g.traveler.ailments.bleed.active() and g.traveler.ailments.spurt == 0);
    try std.testing.expectEqual(placed, g.items.len);
    try std.testing.expectEqual(home, pib.pos);
    try std.testing.expectEqual(pib.tune().hp, pib.hp);
    try std.testing.expectEqual(g.pos, g.respawn.?.pos);

    while (!g.resting.?.listening()) g.update(.{}, area);
    try std.testing.expect(g.crystals.constSlice()[0].glow > 0.99);
    g.update(.{ .move = v(1, 0, 0) }, area);
    try std.testing.expect(g.resting.?.rising != null);
    advance(&g, ticksOf(rest_model.curtain_down) - 2, .{}, area);
    try std.testing.expect(game_rest.restCurtain(&g) > 0.99 and g.seated() == 1 and game_rest.portrait(&g) != null);
    advance(&g, 3, .{}, area);
    try std.testing.expect(game_rest.restCurtain(&g) > 0.99 and g.seated() == 1 and game_rest.portrait(&g) == null);
    advance(&g, ticksOf(rest_model.leave_time - rest_model.curtain_down) + 1, .{}, area);
    try std.testing.expect(g.resting == null and g.seated() == 0);
    try std.testing.expect(g.crystals.constSlice()[0].glow < 1);
    advance(&g, ticksOf(rest_model.dim_time) + 1, .{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.crystals.constSlice()[0].glow);
}

test "respawn clears a start or crystal seat covered by a landed boulder" {
    var map = World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const trigger = v(5, 0, 5);
    const location = map_names.boundedName("collapse");
    _ = try map.add(.{ .kind = .location, .x = trigger.x, .z = trigger.z, .shape = .{ .w = 2, .d = 2 }, .location_name = location });
    _ = try map.add(.{ .kind = .boulder, .x = map.start.x, .z = map.start.z, .location_name = location });
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]bool{ false, true }) |rested| {
        var g = Game.fresh(area);
        defer g.deinit();
        if (rested) try restUntilRenewed(&g, area);
        const covered = if (g.respawn) |spot| spot.pos else area.heroStart();
        g.pos = trigger;
        try std.testing.expect(area.advanceBoulders(g.pos, arena.DropBoulder.fall_time).isSet(0));
        try std.testing.expect(!area.fitsAt(covered, roll_radius));
        game_harm.die(&g, area);
        game_rest.rise(&g, area);
        try std.testing.expect(g.state == .playing and area.fitsAt(g.pos, g.bodyRadius()));
        try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    }
}

test "rising on a map with no clear ground still ends death at the start" {
    const terrain = @import("terrain.zig");
    var map = World{ .floor_w = 8, .floor_d = 8 };
    defer map.deinit();
    const basin = map.floor_w / 2 - terrain.cell;
    terrain.paint(&map, -basin, basin, -basin, basin, -1);
    const area = try loadedArena(&map);
    defer area.destroy();
    try std.testing.expect(area.groundMap().fillAt(&map.terrain, 0, 0, .clear));
    try area.load(&map);
    try std.testing.expect(area.nearestGround(area.heroStart()) == null);
    var g = Game.fresh(area);
    defer g.deinit();
    game_harm.die(&g, area);
    try std.testing.expect(g.state != .playing);
    game_rest.rise(&g, area);
    try std.testing.expect(g.state == .playing);
    try std.testing.expectEqual(area.heroStart(), g.pos);
}

test "Pib drops follow their odds and other foes leave no item" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.drop_luck = std.Random.DefaultPrng.init(37);
    var rolls = g.drop_luck;
    var expected: usize = 0;
    for (0..32) |_| {
        var pib = Foe.spawn(.pib, zero);
        game_foes.defeat(&g, &pib, area);
        if (g.traveler.stats.rollsDrop(tuning(.pib).drop_odds.?, rolls.random())) expected += 1;
    }
    try std.testing.expect(expected > 0 and expected < 32);
    var slime = Foe.spawn(.slime, zero);
    game_foes.defeat(&g, &slime, area);
    try std.testing.expectEqual(expected, g.items.len);
}

test "a drop from a foe on a bridge can be collected from its deck" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = Game.with(.{ .stats = Stats{ .luck = std.math.maxInt(u8) } }, area);
    defer g.deinit();
    area.fellBridge(0);
    _ = area.advanceBridges(arena.bridge.fall_time);
    g.pos = area.bridges()[0].deck(0, 0.5);
    var pib = Foe.spawn(.pib, g.pos);
    game_foes.defeat(&g, &pib, area);
    try std.testing.expectEqual(@as(usize, 1), g.items.len);
    try std.testing.expectEqual(g.pos, g.items.constSlice()[0].pos);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.items.constSlice()[0].collected != null);
}

test "the first close enemy shows the dodge tip before dealing damage" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = World{};
    defer map.deinit();
    try area.loadPlayable(&map, null);
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.foes[0] = .spawn(.pib, v(0, 0, -4));
    var driver = @import("driver.zig").Driver{};
    var phase: f32 = 0;
    const hp = g.traveler.hp;
    driver.run(&g, &phase, tick, .{}, false, &map, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[0].state);
    try std.testing.expect(!g.traveler.tips.dodge.seen and !g.tutorialPauses());
    for (0..ticksOf(1.5)) |_| {
        if (g.traveler.tips.dodge.active) break;
        driver.run(&g, &phase, tick, .{}, false, &map, area);
    }
    try std.testing.expect(g.traveler.tips.dodge.seen and g.traveler.tips.dodge.active and g.tutorialPauses());
    try std.testing.expect(distXZ(g.pos, g.foes[0].pos) <= dodge_tip_range);
    try std.testing.expectEqual(hp, g.traveler.hp);
    const paused = g.time;
    driver.run(&g, &phase, tick, .{}, false, &map, area);
    try std.testing.expectEqual(paused, g.time);

    const hud = @import("hud.zig");
    const hud_tips = @import("hud_tips.zig");
    const size = hud.View.reference;
    try std.testing.expect(hud_tips.stepTutorialTip(&g, .{}, .zero(), size, 0.075));
    try std.testing.expect(g.traveler.tips.dodge.opacity > 0 and g.traveler.tips.dodge.opacity < 1);
    try std.testing.expect(hud_tips.stepTutorialTip(&g, .{}, .zero(), size, 0.075));
    try std.testing.expect(hud_tips.stepTutorialTip(&g, .{ .confirm = true }, .zero(), size, 0.075));
    try std.testing.expect(!g.traveler.tips.dodge.active and g.traveler.tips.dodge.opacity > 0 and g.tutorialPauses());
    try std.testing.expect(!hud_tips.stepTutorialTip(&g, .{}, .zero(), size, 0.15));
    driver.run(&g, &phase, tick, .{}, false, &map, area);
    try std.testing.expect(g.time > paused and !g.tutorialPauses());
}

test "the first damage popup waits through the hit reaction, then pauses once" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    var driver = @import("driver.zig").Driver{};
    var phase: f32 = 0;
    const initial_hp = g.traveler.hp;
    game_harm.loseHealth(&g, 0);
    try std.testing.expect(!g.traveler.tips.damage.active and !g.traveler.tips.damage.seen);
    game_harm.receiveHit(&g, null, .{ .damage = 2, .away = zero, .crushing = false }, area);
    try std.testing.expectEqual(initial_hp - 2, g.traveler.hp);
    try std.testing.expect(!g.traveler.tips.damage.active and !g.tutorialPauses());

    const hud = @import("hud.zig");
    const hud_tips = @import("hud_tips.zig");
    const size = hud.View.reference;
    try std.testing.expect(!hud_tips.stepTutorialTip(&g, .{ .confirm = true }, .zero(), size, 0.15));
    for (0..damage_tip_delay - 1) |i| {
        if (i == damage_tip_delay / 2) game_harm.loseHealth(&g, 1);
        driver.run(&g, &phase, tick, .{}, false, null, area);
        try std.testing.expect(!g.tutorialPauses() and g.traveler.tips.damage.opacity == 0);
    }
    try std.testing.expectEqual(Action.idle, g.current.action);
    try std.testing.expectApproxEqAbs((damage_tip_delay - 1) * tick, g.time, 0.0001);
    driver.run(&g, &phase, tick, .{}, false, null, area);
    try std.testing.expect(g.traveler.tips.damage.active and g.traveler.tips.damage.seen and g.tutorialPauses());
    try std.testing.expect(hud_tips.stepTutorialTip(&g, .{}, .zero(), size, 0.15));
    const time = g.time;
    const timer = g.current.timer;
    const paused_phase = phase;
    driver.run(&g, &phase, 1, .{ .use_item = true }, true, null, area);
    try std.testing.expectEqual(time, g.time);
    try std.testing.expectEqual(timer, g.current.timer);
    try std.testing.expectEqual(paused_phase, phase);
    try std.testing.expect(hud_tips.stepTutorialTip(&g, .{ .confirm = true }, .zero(), size, 0.075));
    try std.testing.expect(!g.traveler.tips.damage.active and g.traveler.tips.damage.opacity > 0 and g.tutorialPauses());
    try std.testing.expect(!hud_tips.stepTutorialTip(&g, .{}, .zero(), size, 0.15));
    game_harm.loseHealth(&g, 1);
    advance(&g, damage_tip_delay + 1, .{}, area);
    try std.testing.expect(!g.traveler.tips.damage.active and !g.tutorialPauses());
}

test "the first damage popup waits for a second stagger to finish" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    game_harm.receiveHit(&g, null, .{ .damage = 75, .away = zero, .crushing = false }, area);
    try std.testing.expectEqual(Action.stagger, g.current.action);
    advance(&g, ticksOf(hurt_flash) + 1, .{}, area);
    try std.testing.expect(game_harm.vulnerable(&g) and !g.tutorialPauses());
    game_harm.receiveHit(&g, null, .{ .damage = 75, .away = zero, .crushing = false }, area);
    advance(&g, damage_tip_delay - ticksOf(hurt_flash), .{}, area);
    try std.testing.expect(g.current.action == .stagger and !g.tutorialPauses());
    advance(&g, damage_tip_delay, .{}, area);
    try std.testing.expect(g.current.action == .idle and g.tutorialPauses());
}

test "resting before the first damage popup leaves it available for the next injury" {
    var map = World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    game_harm.loseHealth(&g, 1);
    try restUntilRenewed(&g, area);
    g.clearFoes();
    game_rest.leaveCrystal(&g);
    advance(&g, ticksOf(rest_model.leave_time) + damage_tip_delay + 1, .{}, area);
    try std.testing.expect(g.resting == null and !g.tutorialPauses() and !g.traveler.tips.damage.seen);
    game_harm.loseHealth(&g, 1);
    advance(&g, damage_tip_delay, .{}, area);
    try std.testing.expect(g.tutorialPauses() and g.traveler.tips.damage.seen);
}

test "dying before the first damage popup leaves it available after respawn" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.traveler.hp = 2;
    game_harm.receiveHit(&g, null, .{ .damage = 1, .away = zero, .crushing = false }, area);
    game_harm.receiveHit(&g, null, .{ .damage = 1, .away = zero, .crushing = false }, area);
    try std.testing.expect(g.state == .dead);
    game_rest.rise(&g, area);
    g.clearFoes();
    advance(&g, damage_tip_delay + 1, .{}, area);
    try std.testing.expect(!g.tutorialPauses() and !g.traveler.tips.damage.seen);
    game_harm.receiveHit(&g, null, .{ .damage = 1, .away = zero, .crushing = false }, area);
    advance(&g, damage_tip_delay, .{}, area);
    try std.testing.expect(g.tutorialPauses() and g.traveler.tips.damage.seen);
}
