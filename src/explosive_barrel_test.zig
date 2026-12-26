const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const foe_model = @import("foe.zig");
const game = @import("game.zig");
const game_foes = @import("game_foes.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_rest = @import("game_rest.zig");
const game_surroundings = @import("game_surroundings.zig");
const hero_action = @import("hero_action.zig");
const hud = @import("hud.zig");
const hud_play = @import("hud_play.zig");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const scenery = @import("scenery.zig");
const wardrobe = @import("wardrobe.zig");
const world = @import("world.zig");
const Blast = @import("keg.zig").Blast;

const testing = std.testing;
const Foe = foe_model.Foe;
const Game = game.Game;
const V = rl.Vector3;
const v = V.init;
const north = v(0, 0, -1);
const tick = @import("sim_time.zig").tick;
const ticksOf = @import("sim_time.zig").ticksOf;

fn arenaWith(placements: []const placement.Placement) !*arena.Arena {
    var map = world.World{};
    defer map.deinit();
    for (placements) |p| _ = try map.add(p);
    return arena.Arena.loaded(&map);
}

fn barrel(x: f32, z: f32) placement.Placement {
    return .{ .kind = .explosive_barrel, .x = x, .z = z, .seed = 7 };
}

fn heroAt(area: *arena.Arena, pos: V) Game {
    var g = Game.with(.{ .pos = pos, .face = north, .arrows = @as(u8, 5) }, area);
    g.clearFoes();
    return g;
}

fn settle(g: *Game, area: *arena.Arena, seconds: f32) void {
    for (0..ticksOf(seconds)) |_| {
        game_projectiles.advanceArrows(g, area, true);
        game_projectiles.advanceFirebolts(g, area, true);
        game_surroundings.landImpacts(g, game_surroundings.advanceSurroundings(g, area), area);
    }
}

fn blow(g: *Game, area: *arena.Arena, i: usize) void {
    area.lightKeg(i, 0);
    settle(g, area, tick);
}

fn standing(area: *const arena.Arena) usize {
    var count: usize = 0;
    for (area.kegs()) |*keg| count += @intFromBool(keg.stands());
    return count;
}

test "an explosive barrel keeps the barrel's size and has its own red body, pale trim and interactable Look" {
    const plain = scenery.block(.{ .kind = .barrel, .x = 1, .z = 2, .scale = 1.1 }).?;
    try testing.expectEqual(plain, scenery.block(.{ .kind = .explosive_barrel, .x = 1, .z = 2, .scale = 1.1 }).?);
    try testing.expectEqual(scenery.extents(.barrel), scenery.extents(.explosive_barrel));
    const model = wardrobe.Model.of(.explosive_barrel);
    try testing.expectEqual(wardrobe.Model.Group.interactables, model.group());
    const body = model.parts()[0].color();
    const trim = model.parts()[1].color();
    try testing.expect(body.r > 2 * @as(u16, body.g) and body.r > 2 * @as(u16, body.b));
    try testing.expect(@min(trim.r, trim.g, trim.b) > 200);
}

test "a Firebolt pops a barrel ahead of the hero and a plain or cold arrow does not" {
    for ([_]?arena.Element{ null, .frost, .fire }) |element| {
        const area = try arenaWith(&.{barrel(0, -4)});
        defer area.destroy();
        var g = heroAt(area, v(0, 0, 1));
        defer g.deinit();
        const shot = &hero_action.charged_shot;
        g.aimBow(shot, area);
        game_projectiles.fireArrow(&g, shot, area);
        const arrow = &g.shots.slice()[0];
        arrow.take(element);
        arrow.steer(&g.foes, area);
        settle(&g, area, 1);
        try testing.expectEqual(@as(usize, if (element == .fire) 0 else 1), standing(area));
    }
    for ([_]f32{ 1, -1.5, -3.1 }) |z| {
        const area = try arenaWith(&.{barrel(0, -4)});
        defer area.destroy();
        var g = heroAt(area, v(0, 0, z));
        defer g.deinit();
        game_projectiles.fireBolt(&g, area);
        settle(&g, area, 1);
        try testing.expectEqual(@as(usize, 0), standing(area));
        try testing.expectEqual(z < -1.3, g.traveler.hp < g.traveler.stats.maxHp());
    }
}

test "a fireball and an imp's breath each pop a barrel" {
    {
        const area = try arenaWith(&.{barrel(0, -3)});
        defer area.destroy();
        var g = heroAt(area, v(8, 0, 0));
        defer g.deinit();
        try g.fireballs.append(.{ .flight = .{ .tip = v(0, 1, 0), .dir = north } });
        for (0..ticksOf(2)) |_| {
            game_projectiles.advanceFireballs(&g, g.pos, area, true);
            game_surroundings.landImpacts(&g, game_surroundings.advanceSurroundings(&g, area), area);
        }
        try testing.expectEqual(@as(usize, 0), standing(area));
    }
    {
        const imp = @import("fire_imp.zig");
        const area = try arenaWith(&.{barrel(0, -1.4)});
        defer area.destroy();
        var g = heroAt(area, v(0, 0, -8));
        defer g.deinit();
        const f = &g.foes[0];
        f.* = Foe.spawn(.fire_imp, v(0, 0, 0));
        f.face = north;
        f.windUpMove(imp.Move, .breath);
        for (0..ticksOf(2)) |_| {
            if (standing(area) == 0) break;
            f.timer -= tick;
            game_foes.impAttack(&g, f, area);
            _ = area.advanceKegs(tick);
        }
        try testing.expectEqual(@as(usize, 0), standing(area));
    }
}

test "a blast hurts most up close, fades with distance and stops at its reach" {
    var before: u16 = std.math.maxInt(u16);
    for ([_]f32{ 0.7, 1.6, 2.4, 3.6 }, 0..) |distance, i| {
        const area = try arenaWith(&.{barrel(0, 0)});
        defer area.destroy();
        var g = heroAt(area, v(distance, 0, 0));
        defer g.deinit();
        g.guard = true;
        g.face = v(-1, 0, 0);
        const full = g.traveler.hp;
        blow(&g, area, 0);
        const lost = full - g.traveler.hp;
        try testing.expect(lost < before);
        before = lost;
        if (i == 0) {
            try testing.expectEqual(Blast.hero_damage, lost);
            try testing.expect(lost * 5 > g.traveler.stats.maxHp() * 2);
            try testing.expect(g.velocity.x > 0 and g.traveler.ailments.burning.buildup.fraction > 0);
        }
        if (i == 3) try testing.expectEqual(@as(u16, 0), lost);
    }
}

test "a wall shelters the hero from a blast and the start of a roll slips through it" {
    const wall = placement.Placement{ .kind = .wall, .x = 0.9, .z = 0, .yaw = 90, .shape = .{ .w = 2.4, .d = 0.4, .top = 2.2 } };
    for ([_]bool{ false, true }) |walled| {
        const both = [_]placement.Placement{ barrel(0, 0), wall };
        const area = try arenaWith(both[0..if (walled) 2 else 1]);
        defer area.destroy();
        var g = heroAt(area, v(1.7, 0, 0));
        defer g.deinit();
        const full = g.traveler.hp;
        blow(&g, area, 0);
        try testing.expectEqual(walled, g.traveler.hp == full);
    }
    const area = try arenaWith(&.{barrel(0, 0)});
    defer area.destroy();
    var g = heroAt(area, v(1, 0, 0));
    defer g.deinit();
    @import("game_attack.zig").start(&g, .roll);
    const full = g.traveler.hp;
    blow(&g, area, 0);
    try testing.expectEqual(full, g.traveler.hp);
}

test "a blast kills weak foes beside it and wounds each body once" {
    const area = try arenaWith(&.{barrel(0, 0)});
    defer area.destroy();
    var g = heroAt(area, v(9, 0, 0));
    defer g.deinit();
    g.foes[0] = Foe.spawn(.pib, v(0.8, 0, 0));
    g.foes[1] = Foe.spawn(.golem, v(-1.2, 0, 0));
    g.foes[2] = Foe.spawn(.pib, v(0, 0, 5));
    const golem = g.foes[1].hp;
    const far = g.foes[2].hp;
    blow(&g, area, 0);
    try testing.expectEqual(@as(@TypeOf(golem), 0), g.foes[0].hp);
    try testing.expect(g.foes[1].hp < golem and golem - g.foes[1].hp <= Blast.foe_damage);
    try testing.expectEqual(far, g.foes[2].hp);
}

test "a blast bursts a hovering bloat in reach and spares one flying high or behind a wall" {
    const wall = placement.Placement{ .kind = .wall, .x = -0.9, .z = 0, .yaw = 90, .shape = .{ .w = 2.4, .d = 0.4, .top = 3 } };
    const area = try arenaWith(&.{ barrel(0, 0), wall });
    defer area.destroy();
    var g = heroAt(area, v(9, 0, 0));
    defer g.deinit();
    g.foes[0] = Foe.spawn(.bloat, v(0.8, 0, 0));
    g.foes[1] = Foe.spawn(.bloat, v(0, Blast.reach, 0.8));
    g.foes[2] = Foe.spawn(.bloat, v(-1.7, 0, 0));
    blow(&g, area, 0);
    try testing.expectEqual(0, g.foes[0].hp);
    try testing.expect(g.foes[1].hp > 0 and g.foes[2].hp > 0);
}

test "a blast sets off the next barrel in a row but not one beyond its reach" {
    const area = try arenaWith(&.{ barrel(0, 0), barrel(0, -1.8), barrel(0, -3.6), barrel(0, -8) });
    defer area.destroy();
    var g = heroAt(area, v(9, 0, 0));
    defer g.deinit();
    blow(&g, area, 0);
    try testing.expectEqual(@as(usize, 3), standing(area));
    settle(&g, area, 0.6);
    try testing.expectEqual(@as(usize, 1), standing(area));
    try testing.expect(area.kegs()[3].stands());
}

test "a blown barrel opens the way, fades out and returns only after a rest" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(barrel(0, 0));
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = heroAt(area, v(9, 0, 0));
    defer g.deinit();
    const a = v(0, 0.3, 1);
    const b = v(0, 0.3, -1);
    try testing.expect(!area.clearStrike(a, b));
    try testing.expectEqual(@as(usize, 0), area.landedBoulderBlocks().len);
    blow(&g, area, 0);
    try testing.expect(area.clearStrike(a, b));
    const shown = area.kegs()[0].presence();
    settle(&g, area, 0.05);
    const fading = area.kegs()[0].presence();
    try testing.expect(shown > fading and fading > 0);
    settle(&g, area, 1);
    try testing.expect(area.kegs()[0].presence() == 0 and area.kegs()[0].flare() == null);

    const progress = area.layoutProgress();
    _ = try area.loadPlayablePrepared(&map, .{ .progress = &progress }, {}, struct {
        fn prepare(_: void, _: anytype, _: anytype) !void {}
    }.prepare);
    try testing.expectEqual(@as(usize, 0), standing(area));
    try testing.expect(area.clearStrike(a, b) and area.kegs()[0].flare() == null);
    game_rest.resetEncounterObstacles(area);
    try testing.expectEqual(@as(usize, 1), standing(area));
    try testing.expect(!area.clearStrike(a, b));
}

test "the barrel map pops its puzzle lane from a brazier-lit arrow" {
    var map = try map_bundle.loadBundled(map_bundle.barrel_fixture);
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = heroAt(area, v(-7, 0, 4));
    defer g.deinit();
    const before = standing(area);
    const shot = &hero_action.charged_shot;
    g.aimBow(shot, area);
    game_projectiles.fireArrow(&g, shot, area);
    settle(&g, area, 1.5);
    try testing.expectEqual(before - 1, standing(area));
}

fn lockedHero(area: *arena.Arena, pos: V, foes: []const Foe) Game {
    var g = heroAt(area, pos);
    @memcpy(g.foes[0..foes.len], foes);
    g.vision.reveal(g.pos, area);
    g.update(.{ .toggle_lock = true }, area);
    return g;
}

test "lock-on holds a barrel, turns the hero toward it and lets go once a locked Firebolt pops it" {
    const area = try arenaWith(&.{barrel(3, -3)});
    defer area.destroy();
    var g = lockedHero(area, v(0, 0, 0), &.{});
    defer g.deinit();
    const keg = &area.kegs()[0];
    try testing.expectEqual(keg.id, g.lockedKeg().?.id);
    g.update(.{ .move = v(-1, 0, 0) }, area);
    try testing.expect(calc.dotXZ(g.face, calc.dirXZ(g.pos, keg.heart())) > 0.999);
    game_projectiles.fireBolt(&g, area);
    for (0..ticksOf(1)) |_| g.update(.{}, area);
    try testing.expectEqual(@as(usize, 0), standing(area));
    try testing.expect(g.target == null);
}

test "lock-on takes a foe before a nearer barrel, switches between them and never drifts onto a barrel" {
    const area = try arenaWith(&.{ barrel(2, -3), barrel(20, 0) });
    defer area.destroy();
    var g = lockedHero(area, v(0, 0, 0), &.{.spawn(.pib, v(-3, 0, -5))});
    defer g.deinit();
    const near = area.kegs()[0].id;
    try testing.expectEqual(0, g.lockedFoe());
    g.update(.{ .cycle_target = 1 }, area);
    try testing.expectEqual(near, g.lockedKeg().?.id);
    g.update(.{ .cycle_target = 1 }, area);
    try testing.expectEqual(0, g.lockedFoe());
    g.update(.{ .flick_target = v(1, 0, 0) }, area);
    try testing.expectEqual(near, g.lockedKeg().?.id);
    area.lightKeg(0, 0);
    g.update(.{}, area);
    g.update(.{}, area);
    try testing.expectEqual(0, g.lockedFoe());
    game_rest.resetEncounterObstacles(area);
    g.foes[0].hp = 0;
    g.update(.{}, area);
    try testing.expect(g.target == null);
}

test "lock-on cannot take a barrel behind a wall or out of range" {
    const wall = placement.Placement{ .kind = .wall, .x = 0, .z = -2, .shape = .{ .w = 6, .d = 0.5, .top = 2.2 } };
    inline for (.{ .{ barrel(0, -4), wall }, .{ barrel(0, -9), barrel(0, 9) } }) |placements| {
        const area = try arenaWith(&placements);
        defer area.destroy();
        var g = lockedHero(area, v(0, 0, 0), &.{});
        defer g.deinit();
        try testing.expect(g.target == null);
    }
}

test "the lock mark fades off one barrel before it shows on the next" {
    const area = try arenaWith(&.{ barrel(-2, -3), barrel(2, -3) });
    defer area.destroy();
    var g = lockedHero(area, v(0, 0, 0), &.{});
    defer g.deinit();
    var lock = hud_play.KegLock{};
    try testing.expectEqual(@as(f32, 1), lock.update(&g));
    const first = lock.mark.?.id;
    g.update(.{ .cycle_target = 1 }, area);
    try testing.expect(g.lockedKeg().?.id != first);
    g.time += hud.ui_fade / 2;
    const fading = lock.update(&g);
    try testing.expect(fading > 0 and fading < 1 and lock.mark.?.id == first);
    g.time += hud.ui_fade;
    _ = lock.update(&g);
    g.time += hud.ui_fade / 2;
    const rising = lock.update(&g);
    try testing.expect(rising > 0 and rising < 1 and lock.mark.?.id == g.lockedKeg().?.id);
}
