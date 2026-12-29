const std = @import("std");
const expect = std.testing.expect;
const arena = @import("arena.zig");
const world = @import("world.zig");
const fx = @import("fx.zig");
const props = @import("game_props.zig");
const Game = @import("game.zig").Game;
const action = @import("game_attack.zig");
const fixture = @import("game_fixture.zig");
const surroundings = @import("game_surroundings.zig");
const Kind = @import("placement.zig").Kind;
const v = @import("raylib").Vector3.init;
const forward = v(0, 0, 1);
const ticksOf = @import("sim_time.zig").ticksOf;

fn count(effects: *const fx.Effects, kind: fx.Kind) usize {
    var n: usize = 0;
    for (&effects.particles) |*p| {
        if (p.life > 0 and p.kind == kind) n += 1;
    }
    return n;
}

test "fragile props open on contact, fade, stay gone across travel and return on rest" {
    var map = world.World{};
    defer map.deinit();
    try fixture.crystalTestWorld(&map);
    const kinds = [_]Kind{ .crate, .barrel, .sack, .weapon_rack, .goods_table, .plank };
    for (kinds, 0..) |kind, i| _ = try map.add(.{ .kind = kind, .x = 4, .z = @as(f32, @floatFromInt(i)) * 2 - 5, .yaw = 30 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const items = g.items.len;
    const blocks = area.blocks().len;
    try expect(area.fragile().len == kinds.len);
    for (area.fragile()) |*prop| {
        const at = prop.center();
        const foot = v(at.x, 0, at.z);
        try expect(area.fitsAt(foot, arena.actor_radius) == (prop.kind == .plank));
        props.swing(&g.fx, area, foot.subtract(forward), forward, 1, 0.1);
        try expect(prop.broken and area.fitsAt(foot, arena.actor_radius));
    }
    try expect(g.items.len == items and area.blocks().len == blocks - 5);
    try expect(count(&g.fx, .hoop) == 2 and count(&g.fx, .blade) > 0 and count(&g.fx, .cloth) > 0);
    area.advanceProps(0.05);
    for (area.fragile()) |*p| try expect(p.opacity > 0 and p.opacity < 1);
    area.advanceProps(1);
    for (area.fragile()) |*p| try expect(p.opacity == 0);
    const progress = area.layoutProgress();
    _ = try area.loadPlayablePrepared(&map, .{ .progress = &progress }, {}, arena.Arena.noMapPrepare);
    for (area.fragile()) |*p| try expect(p.broken and p.opacity == 0);
    try fixture.restUntilRenewed(&g, area);
    try expect(area.blocks().len == blocks);
    area.advanceProps(0.04);
    for (area.fragile()) |*p| try expect(!p.broken and p.opacity > 0 and p.opacity < 1);
    area.advanceProps(1);
    for (area.fragile()) |*p| try expect(p.opacity == 1);
}

test "a swing breaks only forward debris and rolling through the next crate clears the path" {
    var map = world.World{};
    defer map.deinit();
    for ([_]f32{ -1, 1, 2.3 }) |z| _ = try map.add(.{ .kind = .crate, .x = 0, .z = z });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 0), .face = forward }, area);
    defer g.deinit();
    action.start(&g, .swing);
    fixture.advance(&g, ticksOf(0.6), .{}, area);
    const row = area.fragile();
    try expect(!row[0].broken and row[1].broken and !row[2].broken);
    g.face = forward;
    action.start(&g, .roll);
    fixture.advance(&g, ticksOf(0.45), .{}, area);
    try expect(!row[0].broken and row[2].broken and g.pos.z > 2.3);
    var settled = false;
    for (&g.fx.particles) |*p| {
        if (p.kind == .board and p.life > 0 and p.settled()) settled = true;
    }
    try expect(settled);
    fixture.advance(&g, ticksOf(2), .{}, area);
    try expect(count(&g.fx, .board) == 0);
}

test "bushes and small mushrooms shed once per impact and never disappear" {
    var map = world.World{};
    defer map.deinit();
    for ([_]Kind{ .bush, .mushroom_cluster, .puffballs }, [_]f32{ -1, 0, 1 }) |kind, x| _ = try map.add(.{ .kind = kind, .x = x, .z = 1.25 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var effects = fx.Effects{};
    const version = area.version();
    for (0..3) |_| props.swing(&effects, area, v(0, 0, 0), forward, 2, 0.1);
    try expect(count(&effects, .spore) == 10 and count(&effects, .leaf) == 7);
    area.advanceProps(1);
    props.blast(&effects, area, v(0, 0, 0), 2);
    try expect(count(&effects, .spore) == 20 and count(&effects, .leaf) == 14);
    try expect(area.fragile().len == 0 and area.version() == version and area.trees().len == 1);
}

test "blasts respect cover, direct hits respect height and ordinary impacts spare explosive barrels" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .explosive_barrel, .x = 0, .z = 0 });
    _ = try map.add(.{ .kind = .wall, .x = 0, .z = 1, .shape = .{ .w = 3, .d = 0.35, .top = 2.2 } });
    _ = try map.add(.{ .kind = .crate, .x = 0, .z = 2 });
    _ = try map.add(.{ .kind = .barrel, .x = 0, .z = -2 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = v(5, 0, 0) }, area);
    defer g.deinit();
    props.charge(&g.fx, area, v(-1, 0, 0), v(1, 0, 0), 0.3);
    try expect(area.kegs()[0].state == .standing);
    area.lightKeg(0, 0);
    surroundings.landImpacts(&g, surroundings.advanceSurroundings(&g, area), area);
    try expect(!area.fragile()[0].broken and area.fragile()[1].broken);
    props.shot(&g.fx, area, v(-1, 1, 2), v(0, 1, 2), 0.04);
    try expect(!area.fragile()[0].broken);
    props.shot(&g.fx, area, v(-1, 0.3, 2), v(-0.28, 0.3, 2), 0.04);
    try expect(area.fragile()[0].broken);
}

test "a fireball cannot break a crate through a closed gate" {
    for ([_]bool{ false, true }) |covered| {
        var map = world.World{};
        defer map.deinit();
        if (covered) _ = try map.add(.{ .kind = .iron_gate, .x = 0, .z = 0 });
        _ = try map.add(.{ .kind = .crate, .x = 0, .z = 0.4 });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var g = Game.with(.{ .pos = v(5, 0, 0) }, area);
        defer g.deinit();
        try g.fireballs.append(.{ .flight = .{ .tip = v(0, 0.42, -0.1), .dir = forward } });
        @import("game_projectiles.zig").advanceFireballs(&g, g.pos, area, true);
        try std.testing.expectEqual(!covered, area.fragile()[0].broken);
    }
}

test "an enemy swing breaks a crate without hitting the traveler" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .crate, .x = 0, .z = -2 });
    for ([_]@import("foe.zig").FoeKind{ .pib, .fungal_devourer }) |kind| {
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var g = fixture.loneFoe(kind, 3, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.face = forward;
        f.windUp(0);
        f.timer = @import("sim_time.zig").tick;
        const hp = g.traveler.hp;
        @import("game_foes.zig").advanceFoe(&g, f, area);
        try expect(area.fragile()[0].broken and g.traveler.hp == hp);
    }
}

test "an arrow breaks the rack that stops its first step" {
    const shots = @import("game_projectiles.zig");
    const hero = @import("hero_action.zig");
    inline for (.{ &hero.quick_shot, &hero.charged_shot }, [_]f32{ 1.255, 1.24 }) |shot, z| {
        var map = world.World{};
        defer map.deinit();
        _ = try map.add(.{ .kind = .weapon_rack, .x = 0, .z = z });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var g = Game.with(.{ .pos = v(0, 0, 0), .face = forward, .arrows = 1 }, area);
        defer g.deinit();
        g.aimBow(shot, area);
        shots.fireArrow(&g, shot, area);
        shots.advanceArrows(&g, area, true);
        try expect(g.shots.len == 1 and g.shots.constSlice()[0].flight.stopped != null);
        try expect(area.fragile()[0].broken);
    }
}

test "a sword swing stops at the rack it breaks" {
    for ([_]bool{ false, true }) |covered| {
        var map = world.World{};
        defer map.deinit();
        if (covered) _ = try map.add(.{ .kind = .weapon_rack, .x = 0, .z = 0.85 });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var g = fixture.loneFoe(.pib, -1.5, area);
        defer g.deinit();
        g.face = forward;
        const hp = g.foes[0].hp;
        action.startWith(&g, .swing, .sword, false, null);
        var walking = false;
        while (g.current.action == .swing) action.advanceAction(&g, .{}, &walking, area);
        try std.testing.expectEqual(!covered, g.foes[0].hp < hp);
        if (covered) try expect(area.fragile()[0].broken);
    }
}

test "a crushing blow stops at the rack it breaks" {
    const sporeling = @import("sporeling.zig");
    const brawler = @import("fungal_brawler.zig");
    const toad = @import("great_twinned_toad.zig");
    const Case = struct { kind: @import("foe.zig").FoeKind, rack: f32, hero: f32 };
    for ([_]Case{
        .{ .kind = .sporeling, .rack = 0.65, .hero = 1.15 },
        .{ .kind = .fungal_oaf, .rack = 1.75, .hero = 2.3 },
        .{ .kind = .fungal_oaf, .rack = 0.9, .hero = 1.9 },
        .{ .kind = .fungal_warden, .rack = 1.7, .hero = 2.7 },
        .{ .kind = .great_twinned_toad, .rack = 1.5, .hero = 2.05 },
        .{ .kind = .fungal_devourer, .rack = 1.1, .hero = 1.7 },
    }) |case| for ([_]?Kind{ null, .weapon_rack, .wall }) |cover| {
        var map = world.World{};
        defer map.deinit();
        if (cover) |kind| _ = try map.add(.{ .kind = kind, .x = 0, .z = case.rack, .shape = if (kind == .wall) .{ .w = 3, .d = 0.2, .top = 2.2 } else .{} });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var g = fixture.loneFoe(case.kind, 0, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        g.pos = v(0, 0, case.hero);
        const f = &g.foes[0];
        f.face = forward;
        switch (case.kind) {
            .sporeling => f.windUpMove(sporeling.Move, .bonk),
            .fungal_oaf => f.windUpMove(brawler.Move, .pound),
            .fungal_warden => f.windUpMove(@import("fungal_warden.zig").Move, .slaps),
            .fungal_devourer => f.windUpMove(@import("fungal_devourer.zig").Move, .inhale),
            else => f.windUpMove(toad.Move, .second_slam),
        }
        f.timer = @import("sim_time.zig").tick;
        const hp = g.traveler.hp;
        @import("game_foes.zig").advanceFoe(&g, f, area);
        try std.testing.expectEqual(cover == null, g.traveler.hp < hp);
        if (cover == .weapon_rack) try expect(area.fragile()[0].broken);
    };
}

test "sweeping limbs, stabs and landing spores break scenery beside them" {
    const shambler = @import("fungal_shambler.zig");
    const scavenger = @import("quayside_scavenger.zig");
    const lantern = @import("mother_lantern.zig");
    const Blow = enum { flail, swing, claw, stab, pod, spit, bloom };
    for (std.enums.values(Blow)) |blow| {
        var map = world.World{};
        defer map.deinit();
        _ = try map.add(switch (blow) {
            .flail, .swing => .{ .kind = .weapon_rack, .x = 0, .z = 1.5 },
            .claw => .{ .kind = .weapon_rack, .x = 0, .z = 6 },
            .stab => .{ .kind = .crate, .x = 0, .z = 3 },
            .pod, .spit, .bloom => .{ .kind = .crate, .x = 0, .z = 1.5 },
        });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var g = fixture.loneFoe(switch (blow) {
            .flail => .fungal_shambler,
            .swing => .quayside_scavenger,
            .claw, .stab => .mother_lantern,
            else => .pib,
        }, 0, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        g.pos = v(0, 0, if (blow == .stab) 3.6 else 9);
        const f = &g.foes[0];
        f.face = forward;
        f.state = .chase;
        const source = @import("lantern_hazards.zig").Source{ .slot = 0 };
        switch (blow) {
            .flail => f.windUpMove(shambler.Move, .flail),
            .swing => f.windUpMove(scavenger.Move, .swipe_left),
            .claw => f.windUpMove(lantern.Move, .sweep),
            .stab => f.windUpMove(lantern.Move, .stab),
            .pod => g.pods.lob(v(0, 1.5, -2), v(0, 0, 0.6), 0, source),
            .spit => g.hazards.spit(v(0, 1.5, -2), v(0, 0, 0.6), 0, source),
            .bloom => g.fungi.shrooms.appendAssumeCapacity(.{ .pos = v(0, 0, 0), .seed = 0, .fuse = 0.1 }),
        }
        for (0..ticksOf(4)) |_| {
            if (area.fragile()[0].broken) break;
            switch (blow) {
                .flail, .swing, .claw, .stab => {
                    if (f.state != .windup) break;
                    @import("game_foes.zig").advanceFoe(&g, f, area);
                },
                .pod, .spit, .bloom => @import("game_projectiles.zig").advanceProjectiles(&g, g.pos, area, true),
            }
        }
        if (!area.fragile()[0].broken) {
            std.debug.print("{s} left the prop standing\n", .{@tagName(blow)});
            return error.PropStanding;
        }
    }
}

test "each skeleton scatters once and leaves corpses, floating debris and separate pickups intact" {
    var map = world.World{};
    defer map.deinit();
    for ([_]Kind{ .huddled_skeleton, .lying_skeleton, .pointing_skeleton }, [_]f32{ -1, 0, 1 }) |kind, x| {
        _ = try map.add(.{ .kind = kind, .x = x, .z = 1.5 });
    }
    _ = try map.add(.{ .kind = .lying_corpse, .x = 2, .z = 0 });
    _ = try map.add(.{ .kind = .floating_crate, .x = -2, .z = 0 });
    _ = try map.add(.{ .kind = .cracked_fragment, .x = 1, .z = 0.5 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var mesh = try @import("grove.zig").Mesh.generate(&map, .{}, &.{});
    defer mesh.deinit();
    var g = Game.with(.{ .pos = v(0, 0, 0) }, area);
    defer g.deinit();
    g.vision.everything = true;
    for (0..2) |_| props.blast(&g.fx, area, g.pos, 3);
    try expect(count(&g.fx, .skull) == 3 and count(&g.fx, .bone) == 30);
    try expect(g.items.len == 1 and g.items.constSlice()[0].collected == null);
    try expect(area.blocks().len == 1 and area.blocks()[0].x == 2);
    area.advanceProps(0.06);
    const actors = @import("art.zig").Actors.init(&g, area);
    const poses = actors.loosePoses().fragile;
    try expect(poses.len == 3 and mesh.fragile.items.len == poses.len);
    for (poses, mesh.fragile.items, area.fragile()) |pose, item, prop| {
        try expect(pose.id == item.id and prop.id == item.id and pose.opacity > 0 and pose.opacity < 1);
        try expect(@import("wardrobe.zig").Model.of(prop.kind).group() == .interactables);
    }
    g.rise(area);
    try expect(area.blocks().len == 4);
}
