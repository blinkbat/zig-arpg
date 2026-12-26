const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const game = @import("game.zig");
const game_fixture = @import("game_fixture.zig");
const hero_action = @import("hero_action.zig");
const hookshot = @import("hookshot.zig");
const map_bundle = @import("map_bundle.zig");
const progression = @import("progression.zig");
const ticksOf = @import("sim_time.zig").ticksOf;
const World = @import("world.zig").World;

const Game = game.Game;
const Reach = @import("interaction.zig").Reach;
const V = rl.Vector3;
const v = V.init;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const advance = game_fixture.advance;

const longest_grapple = ticksOf(hero_action.hook_shot.time + 2 * hookshot.reach / hookshot.speed + 2);
const equipped = progression.Loadout{ .right = .{ .hookshot, .bow } };

const Site = struct {
    map: World,
    area: *arena.Arena,

    fn init() !Site {
        var map = try map_bundle.loadBundled(map_bundle.hookshot_fixture);
        errdefer map.deinit();
        return .{ .map = map, .area = try arena.Arena.playable(&map, null) };
    }

    fn deinit(site: *Site) void {
        site.area.destroy();
        site.map.deinit();
    }

    fn hero(site: *Site, from: V, toward: V, loadout: progression.Loadout) Game {
        var g = Game.with(.{ .pos = site.area.walkingPoint(from), .face = calc.dirXZ(from, toward) }, site.area);
        g.clearFoes();
        g.restoreCharacter(.{ .loadout = loadout });
        g.pos = site.area.walkingPoint(from);
        g.face = calc.dirXZ(from, toward);
        g.update(.{}, site.area);
        return g;
    }
};

fn poleNear(area: *arena.Arena, x: f32, z: f32) usize {
    for (area.hookPoles(), 0..) |*pole, i| {
        if (calc.distXZ(pole.foot, v(x, 0, z)) < 0.1) return i;
    }
    unreachable;
}

fn finish(g: *Game, area: *arena.Arena) !void {
    for (0..longest_grapple) |_| {
        g.update(.{}, area);
        if (g.current.action == .idle and g.hook == null) return;
    }
    return error.GrappleNeverEnded;
}

test "a fired hook carries the hero over a chasm, over water and down a cliff to land beside the pole" {
    var site = try Site.init();
    defer site.deinit();
    const area = site.area;
    for ([_]struct { from: V, pole: V }{
        .{ .from = v(-4, 0, -1), .pole = v(4.6, 0, 0) },
        .{ .from = v(4, 0, 1), .pole = v(-4.6, 0, 0) },
        .{ .from = v(-4, 0, 8), .pole = v(4.6, 0, 9) },
        .{ .from = v(6.8, 0, -7.5), .pole = v(4.6, 0, 0) },
    }) |crossing| {
        const pole = area.hookPoles()[poleNear(area, crossing.pole.x, crossing.pole.z)];
        var g = site.hero(crossing.from, crossing.pole, equipped);
        defer g.deinit();
        const before = g.pos;
        const hp = g.traveler.hp;
        g.update(.{ .attack = true }, area);
        try expectEqual(hero_action.Action.hook, g.current.action);
        var pulled = false;
        var lowest = g.pos.y;
        for (0..longest_grapple) |_| {
            const last = g.pos;
            g.update(.{ .move = v(0, 0, 1) }, area);
            if (g.pull() == null) {
                if (pulled) break;
                continue;
            }
            pulled = true;
            lowest = @min(lowest, g.pos.y);
            try expect(g.pos.distance(last) < 0.6);
            try expect(g.pos.y >= area.groundMap().rise(g.pos.x, g.pos.z));
        }
        try expect(pulled);
        try expect(g.hook == null);
        try expect(calc.distXZ(g.pos, pole.foot) < 1.2);
        try expectEqual(@as(f32, 0), g.fall);
        try expectEqual(hp, g.traveler.hp);
        try std.testing.expectApproxEqAbs(pole.foot.y, g.pos.y, 0.05);
        try expect(lowest >= @min(before.y, pole.foot.y) - 0.01);
        try expect(area.fitsAt(g.pos, arena.actor_radius));
    }
}

test "Interact borrows an unequipped hookshot and puts it away afterwards" {
    var site = try Site.init();
    defer site.deinit();
    const area = site.area;
    const far = poleNear(area, 4.6, 0);
    const loadout = progression.Loadout{ .right = .{ .sword, .mace }, .left = .{ .buckler, .empty } };
    var g = site.hero(v(-4, 0, -1), v(4.6, 0, 0), loadout);
    defer g.deinit();
    try expectEqual(Reach{ .hook_pole = far }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try expect(g.current.action == .hook and g.current.weapon == .hookshot and !g.current.left and g.current.borrowed);
    var shown = false;
    for (0..longest_grapple) |_| {
        g.update(.{}, area);
        if (g.pull() != null) {
            shown = true;
            const rig = @import("art.zig").Actors.init(&g, area).rig;
            try expect(rig.weapon == .hookshot and rig.weapon_opacity == 1 and rig.hook_opacity == 0);
        }
        if (g.current.action == .idle) break;
    }
    try expect(shown and g.pos.x > 3);
    advance(&g, ticksOf(0.3), .{}, area);
    try expectEqual(@as(f32, 0), g.borrowed.weight);
    try expectEqual(loadout, g.traveler.loadout);
    try expectEqual(@as(?hero_action.Weapon, .sword), @import("art.zig").Actors.init(&g, area).rig.weapon);
}

test "Interact fires a hookshot from the hand that already holds it" {
    var site = try Site.init();
    defer site.deinit();
    for ([_]struct { loadout: progression.Loadout, left: bool }{
        .{ .loadout = equipped, .left = false },
        .{ .loadout = .{ .right = .{ .sword, .bow }, .left = .{ .hookshot, .empty } }, .left = true },
    }) |held| {
        var g = site.hero(v(-4, 0, -1), v(4.6, 0, 0), held.loadout);
        defer g.deinit();
        g.update(.{ .interact = true }, site.area);
        try expect(g.current.action == .hook and g.current.left == held.left and !g.current.borrowed);
        try finish(&g, site.area);
        try expect(g.pos.x > 3);
    }
}

test "a pole reached without a hookshot gives the same thought every time and no action" {
    var site = try Site.init();
    defer site.deinit();
    var g = site.hero(v(-4, 0, -1), v(4.6, 0, 0), .{});
    defer g.deinit();
    g.restoreCharacter(.new_game);
    g.pos = site.area.walkingPoint(v(-4, 0, -1));
    g.face = calc.dirXZ(g.pos, v(4.6, 0, 0));
    try expect(!g.traveler.gear_access.allows(.hookshot));
    try expect(g.reachable(site.area).? == .hook_pole);
    for (0..2) |_| {
        g.update(.{ .interact = true }, site.area);
        try expect(g.script.active and g.current.action == .idle and g.hook == null);
        try std.testing.expectEqualStrings("This looks sturdy, like something could hook into it.", g.script.currentLine(&site.map.script).?.text.items());
        g.script.choose(&site.map.script, 0);
        try expect(!g.script.active);
        g.update(.{}, site.area);
    }
}

test "a pole offers no grapple when walking reaches it, when faced away or when its landing is taken" {
    var site = try Site.init();
    defer site.deinit();
    const area = site.area;
    var near = site.hero(v(-9, 0, 1), v(-4.6, 0, 0), equipped);
    defer near.deinit();
    near.face = v(1, 0, 0);
    if (near.reachable(area)) |reach| try expect(reach != .hook_pole or reach.hook_pole != poleNear(area, -4.6, 0));

    var away = site.hero(v(-4, 0, -1), v(-10, 0, -1), equipped);
    defer away.deinit();
    try expect(away.reachable(area) == null);

    var taken = site.hero(v(-4, 0, -1), v(4.6, 0, 0), equipped);
    defer taken.deinit();
    const far = area.hookPoles()[poleNear(area, 4.6, 0)];
    try expect(taken.reachable(area) != null);
    taken.foes[0] = .spawn(.golem, area.walkingPoint(far.foot));
    const open = @import("interaction.zig").landingOpen;
    try expect(!open(&taken.foes, area.walkingPoint(far.foot.add(v(-0.6, 0, 0)))));
}

test "a pole on a ledge the hero cannot see from below offers no grapple" {
    var site = try Site.init();
    defer site.deinit();
    const area = site.area;
    var g = site.hero(v(8, 0, 0), v(8, 0, -7.9), equipped);
    defer g.deinit();
    const pole = area.hookPoles()[poleNear(area, 8, -7.9)];
    try expect(!g.vision.canSee(g.pos, pole.foot, area));
    try expect(g.reachable(area) == null);
}

test "a hook stuns harder than a heavy strike, hurts less and returns" {
    const area = try arena.testArena();
    defer area.destroy();
    try expect(hero_action.hook_shot.hit.stun > hero_action.heavy_strike.hit.stun);
    try expect(hero_action.hook_shot.damage < hero_action.light_strike.damage);
    var g = game_fixture.loneFoe(.pib, 6, area);
    defer g.deinit();
    game_fixture.sturdy(&g.foes[0]);
    g.restoreCharacter(.{ .loadout = equipped });
    g.pos = calc.zero;
    g.face = v(0, 0, -1);
    g.update(.{ .attack = true, .aim = v(0, 0, -1) }, area);
    var returning = false;
    for (0..longest_grapple) |_| {
        g.update(.{}, area);
        if (g.hook) |*hook| returning = returning or hook.phase == .back;
        if (g.current.action == .idle) break;
    }
    try expect(returning and g.hook == null);
    try expect(g.foes[0].hp < game_fixture.sturdy_hp and g.foes[0].hp > 0);
    try expect(g.foes[0].stun > 0 or g.foes[0].state == .stunned);
    try expect(calc.distXZ(g.pos, calc.zero) < 0.5);
}

test "a hook that meets nothing turns back at its reach and leaves the hero in place" {
    var site = try Site.init();
    defer site.deinit();
    var g = site.hero(v(-15, 0, 11), v(-15, 0, -14), equipped);
    defer g.deinit();
    const before = g.pos;
    g.update(.{ .attack = true }, site.area);
    var farthest: f32 = 0;
    for (0..longest_grapple) |_| {
        g.update(.{}, site.area);
        if (g.hook) |*hook| farthest = @max(farthest, calc.distXZ(before, hook.flight.tip));
        try expect(g.pull() == null);
    }
    try expect(farthest > 0.8 * hookshot.reach and farthest < hookshot.reach + 1.5);
    try expect(g.hook == null and calc.distXZ(before, g.pos) < 0.01);
}

test "an interrupted shot retracts instead of pulling" {
    var site = try Site.init();
    defer site.deinit();
    var g = site.hero(v(-4, 0, -1), v(4.6, 0, 0), equipped);
    defer g.deinit();
    g.update(.{ .attack = true }, site.area);
    while (g.hook == null) g.update(.{}, site.area);
    @import("game_attack.zig").beginAction(&g, .stagger, .sword, false, null);
    for (0..longest_grapple) |_| {
        g.update(.{}, site.area);
        try expect(g.pull() == null);
    }
    try expect(g.hook == null and g.pos.x < -3);
}

test "a hook called while an interrupted one is still returning waits for it and then pulls" {
    var site = try Site.init();
    defer site.deinit();
    var g = site.hero(v(-4, 0, -1), v(4.6, 0, 0), equipped);
    defer g.deinit();
    g.update(.{ .attack = true }, site.area);
    while (g.hook == null) g.update(.{}, site.area);
    while (g.hook.?.flight.distance < 0.5 * hookshot.reach) g.update(.{}, site.area);
    const game_attack = @import("game_attack.zig");
    game_attack.beginAction(&g, .stagger, .sword, false, null);
    g.update(.{}, site.area);
    try expect(g.hook != null);
    game_attack.beginAction(&g, .hook, .hookshot, false, null);
    try finish(&g, site.area);
    try expect(g.pos.x > 3);
}

test "a scene that takes over ends a hook in flight" {
    var site = try Site.init();
    defer site.deinit();
    var g = site.hero(v(-4, 0, -1), v(4.6, 0, 0), equipped);
    defer g.deinit();
    g.update(.{ .attack = true }, site.area);
    while (g.hook == null) g.update(.{}, site.area);
    g.holdForScript();
    advance(&g, longest_grapple, .{}, site.area);
    try expect(g.hook == null);
}
