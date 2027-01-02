const std = @import("std");
const arena = @import("arena.zig");
const game = @import("game.zig");
const fixture = @import("game_fixture.zig");
const projectiles = @import("game_projectiles.zig");
const attack = @import("game_attack.zig");
const action = @import("hero_action.zig");
const hook = @import("game_hook.zig");
const Kind = @import("foe_kind.zig").Kind;
const rules = @import("progression.zig");
const driver = @import("driver.zig");
const vision = @import("vision.zig");
const calc = @import("calc.zig");
const ticksOf = @import("sim_time.zig").ticksOf;
const v = @import("raylib").Vector3.init;
const north = v(0, 0, -1);
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "variant loot unlocks independent items and the lantern only fits on the left" {
    const loot = try @import("map_items.zig").Loot.read("barbed_hookshot,flame_bow,black_widow,mirror_shield,moth_lantern");
    var hero = game.Traveler{ .gear_access = .unarmed, .loadout = .unarmed };
    try expect(hero.loadout.hook(hero.gear_access) == null);
    try std.testing.expect(@import("game_hero.zig").acquire(&hero, loot));
    for ([_]rules.Item{ .barbed_hookshot, .flame_bow, .black_widow, .mirror_shield, .moth_lantern }) |item| try expect(hero.gear_access.allows(item));
    try expect(!hero.gear_access.allows(.bow));
    try expect(hero.loadout.hook(hero.gear_access) == .barbed_hookshot);
    try expect(hero.loadout.hook(.all) == .hookshot);
    hero.loadout.equip(.right, 0, .all, .moth_lantern);
    try expect(hero.loadout.wielded(.right) == null);
    hero.loadout.equip(.left, 0, .all, .moth_lantern);
    try expect(hero.loadout.wielded(.left) == .moth_lantern);
    hero.loadout.put(.right, 1, .moth_lantern);
    try expect(!hero.loadout.allowedBy(.all));
}

test "Barbed Hookshot reels in tiny foes, leaves medium foes and pulls the hero toward large foes" {
    const area = try arena.testArena();
    defer area.destroy();
    try equal(Kind.HookWeight.large, Kind.twinned_centipede.hookWeight());
    for ([_]Kind{ .pib, .fire_imp, .golem }) |kind| {
        var g = fixture.loneFoe(kind, 6, area);
        defer g.deinit();
        const f = &g.foes[0];
        g.face = north;
        g.setTarget(.{ .foe = 0 });
        g.traveler.loadout.put(.right, 0, .barbed_hookshot);
        for (0..2) |i| {
            f.pos = v(0, 0, -6);
            g.pos = calc.zero;
            attack.beginAction(&g, .hook, .barbed_hookshot, false, null);
            hook.aim(&g, area);
            hook.fire(&g, area);
            for (0..ticksOf(2)) |_| hook.advance(&g, area, true);
            try expect(g.hook == null);
            try expect(f.hp < f.max_hp);
            try equal(i == 1, f.weapon_ailments.bleed.active());
            try expect((f.pos.z > -2) == (kind == .pib));
            try expect((g.pos.z < -3) == (kind == .golem));
            try expect(calc.distXZ(g.pos, f.pos) >= f.girth() + g.bodyRadius());
        }
    }
}

test "bow variants keep their payload after a swap and build separate timed ailments" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]rules.Item{ .flame_bow, .black_widow, .bow }) |item| {
        var g = fixture.loneFoe(.golem, 5, area);
        defer g.deinit();
        g.face = north;
        g.setTarget(.{ .foe = 0 });
        const f = &g.foes[0];
        for (0..2) |n| {
            g.current.weapon = item;
            g.aimBow(&action.quick_shot, area);
            projectiles.fireArrow(&g, &action.quick_shot, area);
            g.current.weapon = .sword;
            for (0..ticksOf(1)) |_| projectiles.advanceArrows(&g, area, true);
            if (n == 0) {
                try equal(@as(u16, if (item == .flame_bow) 12 else 8), f.max_hp - f.hp);
                try expect(!f.indicators.active());
            }
        }
        try equal(item == .flame_bow, f.weapon_ailments.burning.active());
        try equal(item == .black_widow, f.weapon_ailments.poison.active());
        const hp = f.hp;
        for (0..ticksOf(0.6)) |_| @import("game_foes.zig").advanceFoes(&g, area);
        try equal(item != .bow, f.hp < hp);
        try equal(item != .bow, f.indicators.active());
    }
}

test "Mirror Shield only returns direct shots on a successful timed parry" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]rules.Item{ .mirror_shield, .buckler }) |shield| {
        for ([_]bool{ true, false }) |parry| {
            var g = fixture.loneFoe(.golem, 3, area);
            defer g.deinit();
            g.face = north;
            g.traveler.loadout.put(.left, 0, shield);
            g.snapHeldItems();
            if (parry) fixture.holdParry(&g) else g.guard = true;
            try g.spines.append(.{ .flight = .{ .tip = v(0, 0.9, -0.2), .dir = north.negate() } });
            projectiles.advanceSpines(&g, g.pos, area, true);
            const returned = parry and shield == .mirror_shield;
            try equal(returned, g.spines.constSlice()[0].reflected);
            for (0..ticksOf(0.5)) |_| projectiles.advanceSpines(&g, g.pos, area, true);
            try equal(returned, g.foes[0].hp < g.foes[0].max_hp);
            try equal(@as(u32, 0), fixture.healthLost(&g));
        }
    }
}

test "Mirror Shield sends an imp fireball back at its thrower" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.fire_imp, 2, area);
    defer g.deinit();
    g.face = north;
    g.traveler.loadout.put(.left, 0, .mirror_shield);
    g.snapHeldItems();
    fixture.holdParry(&g);
    try g.fireballs.append(.{ .flight = .{ .tip = v(0, 0.6, -0.3), .dir = north.negate() }, .thrower = 0 });
    projectiles.advanceFireballs(&g, g.pos, area, true);
    try expect(g.fireballs.constSlice()[0].reflected);
    for (0..ticksOf(1)) |_| projectiles.advanceFireballs(&g, g.pos, area, true);
    try expect(g.foes[0].hp < g.foes[0].max_hp);
}

test "Moth Lantern extends midnight sight and adds lightning to sword hits and wand casts" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.golem, 3, area);
    defer g.deinit();
    g.face = north;
    g.traveler.loadout.put(.left, 0, .moth_lantern);
    g.snapHeldItems();
    driver.prime(&g, vision.midnight, area);
    try equal(vision.moth_radius, g.vision.reach);
    const f = &g.foes[0];
    attack.beginAction(&g, .swing, .sword, false, null);
    attack.strike(&g, 0, .swing, f.ownBody(), area);
    try equal(@as(u16, action.light_strike.damage + action.moth_damage), f.max_hp - f.hp);
    g.traveler.loadout.put(.right, 0, .wand);
    g.snapHeldItems();
    g.setTarget(.{ .foe = 0 });
    attack.beginAction(&g, .cast, .wand, false, null);
    projectiles.fireBolt(&g, area);
    g.traveler.loadout.put(.right, 0, .flame_bow);
    try equal(@as(u8, 0), action.lightningBonus(g.traveler.loadout, .flame_bow, g.traveler.buffs));
    driver.prime(&g, vision.midnight, area);
    try equal(vision.lantern_radius, g.vision.reach);
    const before = f.hp;
    for (0..ticksOf(1)) |_| projectiles.advanceFirebolts(&g, area, true);
    try equal(@as(u16, action.firebolt.damage.wand + action.moth_damage), before - f.hp);
}

test "Needlepoint cuts faster and shorter than the sword and builds bleed on contact" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.slime, 0.95, area);
    defer g.deinit();
    g.face = north;
    g.traveler.loadout.put(.right, 0, .needlepoint);
    const foe = &g.foes[0];
    fixture.sturdy(foe);
    for ([_]action.Action{ .swing, .heavy }) |move| {
        const dagger = action.strikeWeight(.needlepoint, move).?;
        try expect(dagger.time < action.strikeWeight(.sword, move).?.time);
        try expect(action.strikeReach(.needlepoint) < action.strikeReach(.sword));
        const before = foe.hp;
        g.pos = calc.zero;
        attack.startWith(&g, move, .needlepoint, false, null);
        var walking = false;
        for (0..ticksOf(dagger.time) + 1) |_| attack.advanceAction(&g, .{}, &walking, area);
        try expect(foe.hp < before);
    }
    try expect(foe.weapon_ailments.bleed.active());
}
