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
const vision = @import("vision.zig");
const World = @import("world.zig").World;

const Game = game.Game;
const Reach = @import("interaction.zig").Reach;
const V = rl.Vector3;
const v = V.init;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const advance = game_fixture.advance;

const longest_grapple = ticksOf(hero_action.hook_shot.time + 2 * hookshot.reach / hookshot.speed + 2);
const hook_line = "This looks sturdy, like something could hook into it.";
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

test "lethal burning on the landing tick ends a grapple before gas or foes advance" {
    const ailments = @import("ailments.zig");
    const clock = @import("sim_time.zig");
    var site = try Site.init();
    defer site.deinit();
    var g = site.hero(v(-4, 0, -1), v(4.6, 0, 0), equipped);
    defer g.deinit();
    g.update(.{ .attack = true }, site.area);
    for (0..longest_grapple) |_| {
        if (g.pull()) |pull| if (pull.age + clock.tick >= pull.duration()) break;
        g.update(.{}, site.area);
    } else return error.NoLanding;

    g.traveler.hp = 1;
    g.traveler.ailments.burning.start(ailments.burning);
    g.traveler.ailments.burning.debt.owed = clock.ticks_per_second - ailments.burning.per_second;
    g.gas[0].remaining = ailments.GasCloud.lifetime;
    g.update(.{}, site.area);
    try expect(g.hook == null);
    try expectEqual(@as(u16, 0), g.traveler.hp);
    try expect(g.state == .dead);
    try expectEqual(ailments.GasCloud.lifetime, g.gas[0].remaining);
}

test "Hookshot is offered across a gap with only a destination pole" {
    var map = try map_bundle.loadBundled(map_bundle.hookshot_fixture);
    defer map.deinit();
    map.placements.clearRetainingCapacity();
    _ = try map.add(.{ .kind = .hook_pole, .x = 4.6, .z = 0 });
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    try expectEqual(1, area.hookPoles().len);
    const far = area.hookPoles()[0].foot;
    var site = Site{ .map = .{}, .area = area };
    var g = site.hero(v(-4, 0, -1), far, .{ .right = .{ .sword, .empty }, .left = .{ .empty, .empty } });
    defer g.deinit();
    g.vision.setPhase(vision.noon, null);
    g.traveler.gear_access = .sword;
    try expect(g.reachable(area) == null);
    g.update(.{ .interact = true }, area);
    try expect(!g.script.active and g.current.action == .idle and g.hook == null);
    g.traveler.gear_access = g.traveler.gear_access.unlock(.hookshot);
    try expectEqual(Reach{ .hook_pole = 0 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try expect(g.current.borrowed and g.current.hook_pole == 0);
    try finish(&g, area);
    try expect(calc.distXZ(g.pos, far) < 1.2);
    try expectEqual(Reach.inspect_hook_pole, g.reachable(area).?);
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
            const rig = @import("figure_pose.zig").heroRig(&g, area);
            try expect(rig.weapon == .hookshot and rig.weapon_opacity == 1 and rig.hook_opacity == 0);
        }
        if (g.current.action == .idle) break;
    }
    try expect(shown and g.pos.x > 3);
    advance(&g, ticksOf(0.3), .{}, area);
    try expectEqual(@as(f32, 0), g.borrowed.weight);
    try expectEqual(loadout, g.traveler.loadout);
    try expectEqual(@as(?hero_action.Weapon, .sword), @import("figure_pose.zig").heroRig(&g, area).weapon);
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

test "a post in front of one hand refuses the grapple only to that hand" {
    const from = v(-4, 0, -1);
    const target = v(4.6, 0, 0);
    const toward = calc.dirXZ(from, target);
    for ([_]bool{ false, true }) |blocked_left| {
        var map = try map_bundle.loadBundled(map_bundle.hookshot_fixture);
        defer map.deinit();
        const post = hookshot.grip(from, toward, blocked_left).add(toward.scale(0.4));
        _ = try map.add(.{ .kind = .wall, .x = post.x, .z = post.z, .shape = .{ .w = 0.2, .d = 0.2, .top = 3 } });
        var site = Site{ .map = .{}, .area = try arena.Arena.playable(&map, null) };
        defer site.deinit();
        for ([_]progression.Loadout{ equipped, .{ .right = .{ .sword, .bow }, .left = .{ .hookshot, .empty } } }, [_]bool{ false, true }) |loadout, left| {
            var g = site.hero(from, target, loadout);
            defer g.deinit();
            g.pos = site.area.walkingPoint(from);
            g.face = toward;
            const reach = g.reachable(site.area);
            try expectEqual(left != blocked_left, reach != null and reach.? == .hook_pole);
        }
    }
}

test "without a hookshot facing across the gap still lets you inspect a pole beside you" {
    var site = try Site.init();
    defer site.deinit();
    const near = site.area.hookPoles()[poleNear(site.area, -4.6, 0)].foot;
    var g = site.hero(near.add(v(0.75, 0, 0)), v(4.6, 0, 0), .unarmed);
    defer g.deinit();
    g.restoreCharacter(.new_game);
    try expect(!g.traveler.gear_access.allows(.hookshot));
    try expectEqual(Reach.inspect_hook_pole, g.reachable(site.area).?);
    for (0..2) |_| {
        g.update(.{ .interact = true }, site.area);
        try expect(g.script.active and g.current.action == .idle and g.hook == null);
        try std.testing.expectEqualStrings(hook_line, g.script.currentLine(&site.map.script).?.text.items());
        g.script.choose(&site.map.script, 0);
        try expect(!g.script.active);
        g.update(.{}, site.area);
    }
}

test "standing beside a pole gives the same thought from any side, with or without a hookshot" {
    var site = try Site.init();
    defer site.deinit();
    const area = site.area;
    const pole = area.hookPoles()[poleNear(area, -4.6, 0)];
    for ([_]progression.Character{ .new_game, .{ .loadout = equipped } }) |character| {
        var sides: usize = 0;
        for (0..8) |turn| {
            const out = calc.Rotation.of(std.math.tau * calc.number(turn) / 8).yaw(v(0, 0, 1));
            const from = area.walkingPoint(calc.offsetXZ(pole.foot, out, pole.half + arena.actor_radius + 0.15));
            if (!area.fitsAt(from, arena.actor_radius)) continue;
            var g = site.hero(from, pole.foot, equipped);
            defer g.deinit();
            g.restoreCharacter(character);
            g.pos = from;
            const reach = g.reachable(area).?;
            if (reach == .hook_pole) continue;
            try expectEqual(Reach.inspect_hook_pole, reach);
            g.update(.{ .interact = true }, area);
            try expect(g.script.active and g.current.action == .idle and g.hook == null);
            try std.testing.expectEqualStrings(hook_line, g.script.currentLine(&site.map.script).?.text.items());
            sides += 1;
        }
        try expect(sides >= 4);
    }
}

test "darkness across the gap refuses the grapple until a fire burns beside the far pole" {
    for ([_]struct { character: progression.Character, phase: f32, burning: bool, line: ?[]const u8 }{
        .{ .character = .{ .loadout = equipped }, .phase = vision.midnight, .burning = false, .line = "It's too dark right now to see where this goes..." },
        .{ .character = .new_game, .phase = vision.midnight, .burning = false, .line = hook_line },
        .{ .character = .{ .loadout = equipped }, .phase = vision.midnight, .burning = true, .line = null },
        .{ .character = .{ .loadout = equipped }, .phase = vision.noon, .burning = false, .line = null },
    }) |case| {
        var map = try map_bundle.loadBundled(map_bundle.hookshot_fixture);
        defer map.deinit();
        _ = try map.add(.{ .kind = .standing_torch, .x = 6.2, .z = 1.2, .unlit = !case.burning });
        const area = try arena.Arena.playable(&map, null);
        defer area.destroy();
        var site = Site{ .map = map, .area = area };
        const far = poleNear(area, 4.6, 0);
        const far_foot = area.hookPoles()[far].foot;
        const from = area.hookPoles()[poleNear(area, -4.6, 0)].foot.add(v(0.75, 0, 0));
        var g = site.hero(from, far_foot, equipped);
        defer g.deinit();
        g.restoreCharacter(case.character);
        g.pos = area.walkingPoint(from);
        g.face = calc.dirXZ(g.pos, far_foot);
        g.vision.setPhase(case.phase, null);
        const expected: Reach = if (case.line == null) .{ .hook_pole = far } else if (case.character.gear_access.allows(.hookshot)) .unlit_hook_pole else .inspect_hook_pole;
        try expectEqual(expected, g.reachable(area).?);
        g.update(.{ .interact = true }, area);
        if (case.line) |line| {
            try expect(g.script.active and g.hook == null);
            try std.testing.expectEqualStrings(line, g.script.currentLine(&map.script).?.text.items());
        } else {
            try finish(&g, area);
            try expect(calc.distXZ(g.pos, far_foot) < 1);
        }
    }
}

test "a grapple needs sight at contact for both free shots and Interact" {
    var map = try map_bundle.loadBundled(map_bundle.hookshot_fixture);
    defer map.deinit();
    map.placements.clearRetainingCapacity();
    _ = try map.add(.{ .kind = .hook_pole, .x = 4.6, .z = 0, .scale = 0.5 });
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var site = Site{ .map = .{}, .area = area };
    const far = area.hookPoles()[0].foot;
    const from = v(-3.85, 0, -hookshot.hand.x);
    for ([_]bool{ false, true }) |interact| {
        for ([_]bool{ false, true }) |visible| {
            var g = site.hero(from, from.add(v(1, 0, 0)), equipped);
            defer g.deinit();
            g.vision.setPhase(if (interact) vision.noon else vision.midnight, null);
            try expectEqual(interact, g.vision.canSee(g.pos, far, area));
            g.update(.{ .attack = !interact, .interact = interact }, area);
            for (0..longest_grapple) |_| {
                if (g.hook != null) break;
                g.update(.{}, area);
            }
            try expect(g.hook != null and g.hook.?.phase == .out);
            g.vision.setPhase(if (visible) vision.noon else vision.midnight, null);
            try finish(&g, area);
            if (visible) {
                try expect(calc.distXZ(g.pos, far) < 1.2);
            } else try expect(calc.distXZ(g.pos, from) < 0.1);
        }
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
    try expect(taken.reachable(area).? == .hook_pole);
    var spots = far.landings(taken.pos);
    var blocked: usize = 0;
    while (spots.next(area)) |spot| : (blocked += 1) taken.foes[blocked] = .spawn(.corruptor, spot);
    try expect(blocked > 0);
    if (taken.reachable(area)) |reach| try expect(reach != .hook_pole);
    taken.clearFoes();
    taken.foes[0] = .spawn(.golem, area.walkingPoint(far.foot));
    const open = @import("interaction.zig").landingOpen;
    const landing = area.walkingPoint(far.foot.add(v(-0.6, 0, 0)));
    try expect(!open(taken.foes, landing));
    taken.foes[0] = .spawn(.corruptor, landing);
    taken.foes[0].hp = 0;
    taken.foes[0].slain = 1;
    try expect(!open(taken.foes, landing));
    taken.foes[0].slain = null;
    try expect(open(taken.foes, landing));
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
    var caught: f32 = 0;
    for (0..longest_grapple) |_| {
        g.update(.{}, area);
        if (g.hook) |*hook| returning = returning or hook.phase == .back;
        if (returning and g.hook == null) caught = @max(caught, g.hookLoad().pull * g.hookRaise());
        if (g.current.action == .idle) break;
    }
    try expect(returning and g.hook == null);
    try expect(caught > 0.6 and g.hookLoad().pull == 0);
    try expect(g.foes[0].hp < game_fixture.sturdy_hp and g.foes[0].hp > 0);
    try expect(g.foes[0].stun > 0 or g.foes[0].state == .stunned);
    try expect(calc.distXZ(g.pos, calc.zero) < 0.5);
}

test "a fired hook takes a full shield, follows it under tension and returns empty" {
    const warrior = @import("skeleton_warrior.zig");
    const area = try arena.testArena();
    defer area.destroy();
    var g = game_fixture.loneFoe(.skeleton_warrior, 6, area);
    defer g.deinit();
    g.restoreCharacter(.{ .loadout = equipped });
    g.pos = calc.zero;
    g.face = v(0, 0, -1);
    const f = &g.foes[0];
    f.state = .chase;
    f.face = g.face.negate();
    try expectEqual(warrior.shield_hp, f.shield_hp);
    g.update(.{ .attack = true, .aim = g.face }, area);
    var latched: usize = 0;
    var taut: f32 = 0;
    var travel: f32 = 0;
    var returning = false;
    for (0..longest_grapple) |_| {
        g.update(.{}, area);
        if (g.hook) |*hook| switch (hook.phase) {
            .snagged => |i| {
                try expect(i == 0 and f.state == .stagger and f.shield_hp == 0);
                try expect(f.sniped);
                try expect(hook.flight.tip.distance(warrior.hookedCenter(f).?) < 0.001);
                travel = @max(travel, hook.flight.tip.z - f.shield_origin.z);
                taut = @max(taut, g.hookLoad().pull);
                latched += 1;
            },
            .out => try expect(f.shield_hp == warrior.shield_hp),
            .back => returning = true,
            .pulling, .reeling => return error.UnexpectedGrapple,
        };
        if (g.current.action == .idle and g.hook == null) break;
    }
    try expect(latched > 12 and travel > 0.6 and taut > 0.95);
    try expect(returning and g.hook == null and f.hp == f.max_hp);
    try expect(!warrior.available(f, .push, 1) and warrior.available(f, .smash, 3));
    g.landWeaponHit(0, hero_action.hook_shot.hit, 6, f.ownBody(), g.face, .heavy_hit, area);
    try expectEqual(f.max_hp - 6, f.hp);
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
