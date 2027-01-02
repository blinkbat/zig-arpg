const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const bridge = @import("bridge.zig");
const calc = @import("calc.zig");
const game = @import("game.zig");
const game_fixture = @import("game_fixture.zig");
const game_projectiles = @import("game_projectiles.zig");
const hero_action = @import("hero_action.zig");
const map_bundle = @import("map_bundle.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const script = @import("map_script.zig");
const wardrobe = @import("wardrobe.zig");
const world = @import("world.zig");
const ticksOf = @import("sim_time.zig").ticksOf;
const tick = @import("sim_time.zig").tick;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const Game = game.Game;
const barrel = game_fixture.barrel;
const settle = game_fixture.settle;
const V = rl.Vector3;
const v = V.init;

const Site = struct {
    map: world.World,
    area: *arena.Arena,

    fn of(items: []const placement.Placement) !Site {
        var map = try map_bundle.loadBundled(map_bundle.drawbridge_fixture);
        errdefer map.deinit();
        map.placements.clearRetainingCapacity();
        for (items) |p| _ = try map.add(p);
        return .{ .map = map, .area = try arena.Arena.playable(&map, null) };
    }

    fn deinit(s: *Site) void {
        s.area.destroy();
        s.map.deinit();
    }
};

fn drawn(far: bool) placement.Placement {
    return .{ .kind = .drawbridge, .x = 0, .z = 0, .yaw = 90, .shape = .{ .w = 8, .d = 2 }, .seed = 4, .fell_from_far = far };
}

fn trunk(far: bool) placement.Placement {
    return .{ .kind = .trunk_bridge, .x = 0, .z = 0, .yaw = 90, .shape = .{ .w = 8, .d = 1.25 }, .seed = 4, .fell_from_far = far };
}

fn brokenChains(area: *const arena.Arena) usize {
    var count: usize = 0;
    for (area.bridges()[0].form.draw.broken) |since| count += @intFromBool(since != null);
    return count;
}

test "a barrel blast fells a standing trunk within reach from any side and spares one behind cover or too far" {
    const wall = placement.Placement{ .kind = .wall, .x = 4.95, .z = 0, .yaw = 90, .shape = .{ .w = 3, .d = 0.2, .top = 2.2 } };
    const rack = placement.Placement{ .kind = .weapon_rack, .x = wall.x, .z = wall.z, .yaw = wall.yaw };
    const cases = [_]struct { at: [2]f32, cover: ?placement.Placement = null, fells: bool }{
        .{ .at = .{ 5.5, 0 }, .fells = true },
        .{ .at = .{ 4.2, 1.8 }, .fells = true },
        .{ .at = .{ 5.9, 0 }, .cover = wall, .fells = false },
        .{ .at = .{ 5.9, 0 }, .cover = rack, .fells = false },
        .{ .at = .{ 8.5, 0 }, .fells = false },
    };
    for (cases) |case| {
        const items = [_]placement.Placement{ trunk(true), barrel(case.at[0], case.at[1]), case.cover orelse wall };
        var site = try Site.of(items[0..if (case.cover != null) 3 else 2]);
        defer site.deinit();
        const area = site.area;
        var g = game_fixture.archer(area, v(-7, 0, 4), v(1, 0, 0));
        defer g.deinit();
        try expect(area.bridges()[0].usable and area.bridges()[0].rooted());
        area.lightKeg(0, 0);
        settle(&g, area, tick);
        if (area.fragile().len > 0) try expect(area.fragile()[0].broken);
        try expectEqual(case.fells, area.bridges()[0].fall != null);
        settle(&g, area, bridge.fall_time + 0.1);
        try expectEqual(case.fells, area.bridges()[0].landed());
    }
}

test "a burning bolt across the gap fells the far trunk through its barrel" {
    var site = try Site.of(&.{ trunk(true), barrel(5, 1.6) });
    defer site.deinit();
    const area = site.area;
    var g = game_fixture.archer(area, v(-4.6, 0, 1.6), v(1, 0, 0));
    defer g.deinit();
    game_projectiles.fireBolt(&g, area);
    settle(&g, area, 2.5);
    try expect(!area.kegs()[0].stands() and area.bridges()[0].landed());
}

test "a drawbridge stays raised on one chain and lowers once both are broken" {
    var site = try Site.of(&.{drawn(false)});
    defer site.deinit();
    const area = site.area;
    const span = &area.bridges()[0];
    try expect(span.usable and !span.landed());
    const near = span.root.add(v(-0.45, 0, 0));
    const across = span.root.add(v(0.5, 0, 0));
    try expect(!area.clearStrike(near.add(v(0, 1, 0)), across.add(v(0, 1, 0))));
    try expect(calc.distXZ(area.move(near, across), near) < 0.45);
    area.fellBridge(0);
    try expect(span.fall == null);

    try expect(area.breakChain(0, 0));
    try expect(!area.breakChain(0, 0));
    for (0..ticksOf(1)) |_| _ = area.advanceBridges(tick);
    try expect(span.fall == null);
    const leaning = bridge.Pose.of(span.*, 0).point(0, 0, 1);
    try expect(leaning.x - span.root.x > 0.2 and leaning.x - span.root.x < 0.8);

    try expect(area.breakChain(0, 1));
    const before = area.version();
    for (0..ticksOf(bridge.fall_time) + 1) |_| _ = area.advanceBridges(tick);
    try expect(span.landed() and area.version() != before);
    try expect(area.clearStrike(near.add(v(0, 1, 0)), across.add(v(0, 1, 0))));
    const middle = span.deck(0, 0.5);
    try expectEqual(middle.y, span.support(middle.x, middle.z, middle.y).?);
    try expect(!area.clearStrike(middle.add(v(0, 0.5, 0)), middle.add(v(0, -0.5, 0))));
}

test "the hero strikes each chain from its post, then walks across" {
    var site = try Site.of(&.{drawn(false)});
    defer site.deinit();
    const area = site.area;
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    for (0..2) |side| {
        const ring = area.bridges()[0].ring(side);
        g.pos = area.grounded(v(ring.x - 1.1, 0, ring.z));
        g.face = v(1, 0, 0);
        try expect(g.reachable(area).? == .inspect_chain);
        g.update(.{ .attack = true }, area);
        for (0..ticksOf(1.2)) |_| g.update(.{}, area);
        try expectEqual(side + 1, brokenChains(area));
    }
    settle(&g, area, bridge.fall_time);
    const span = area.bridges()[0];
    try expect(span.landed());
    g.pos = area.grounded(span.root.add(v(-0.6, 0, 0)));
    for (0..ticksOf(5)) |_| {
        g.update(.{ .move = v(1, 0, 0) }, area);
        if (g.pos.x > span.tip.x + 0.4) break;
    } else return error.DrawbridgeCrossingBlocked;
    try expect(g.fall == 0);
}

test "inspecting a chain gives a thought and leaves it holding" {
    var site = try Site.of(&.{drawn(false)});
    defer site.deinit();
    var g = Game.fresh(site.area);
    defer g.deinit();
    g.clearFoes();
    const ring = site.area.bridges()[0].ring(0);
    g.pos = site.area.grounded(v(ring.x - 0.9, 0, ring.z));
    g.update(.{ .interact = true }, site.area);
    try expect(g.script.active);
    try std.testing.expectEqualStrings(script.chain_thought.text.items(), g.script.currentLine(&site.map.script).?.text.items());
    try expectEqual(@as(usize, 0), brokenChains(site.area));
}

test "arrows from across the gap break one chain each" {
    var site = try Site.of(&.{drawn(true)});
    defer site.deinit();
    const area = site.area;
    var g = game_fixture.archer(area, v(-4.8, 0, 0), v(1, 0, 0));
    defer g.deinit();
    for (0..2) |side| {
        g.pos.z += area.bridges()[0].ring(side).z - g.bowShelf().z;
        const shot = &hero_action.charged_shot;
        g.aimBow(shot, area);
        game_projectiles.fireArrow(&g, shot, area);
        settle(&g, area, 1.5);
        try expectEqual(side + 1, brokenChains(area));
    }
}

test "a blast breaks the chains it reaches, a wall shields them and a roll leaves them alone" {
    const wall = placement.Placement{ .kind = .wall, .x = 5.6, .z = 0, .yaw = 90, .shape = .{ .w = 6, .d = 0.2, .top = 2.4 } };
    for ([_]struct { x: f32, z: f32, covered: bool, breaks: usize }{
        .{ .x = 5.6, .z = 0, .covered = false, .breaks = 2 },
        .{ .x = 5.2, .z = 3.2, .covered = false, .breaks = 1 },
        .{ .x = 6.4, .z = 0, .covered = true, .breaks = 0 },
    }) |case| {
        const items = [_]placement.Placement{ drawn(true), barrel(case.x, case.z), wall };
        var site = try Site.of(items[0..if (case.covered) 3 else 2]);
        defer site.deinit();
        var g = game_fixture.archer(site.area, v(-7, 0, 4), v(1, 0, 0));
        defer g.deinit();
        site.area.lightKeg(0, 0);
        settle(&g, site.area, tick);
        try expectEqual(case.breaks, brokenChains(site.area));
        try expectEqual(case.breaks == 2, site.area.bridges()[0].fall != null);
    }
    var site = try Site.of(&.{drawn(false)});
    defer site.deinit();
    var effects = @import("fx.zig").Effects{};
    const ring = site.area.bridges()[0].ring(0);
    @import("game_props.zig").charge(&effects, site.area, site.area.grounded(v(ring.x - 1, 0, ring.z)), site.area.grounded(ring), 0.3);
    try expectEqual(@as(usize, 0), brokenChains(site.area));
}

test "a half-broken drawbridge keeps its broken chain across a reload and a new game mends it" {
    var site = try Site.of(&.{drawn(false)});
    defer site.deinit();
    const area = site.area;
    try expect(area.breakChain(0, 1));
    const progress = area.layoutProgress();
    _ = try area.loadPlayablePrepared(&site.map, .{ .progress = &progress }, {}, arena.Arena.noMapPrepare);
    try expectEqual([2]bool{ false, true }, area.bridges()[0].progress().broken);
    try expect(area.breakChain(0, 0));
    _ = area.advanceBridges(bridge.fall_time);
    const lowered = area.layoutProgress();
    _ = try area.loadPlayablePrepared(&site.map, .{ .progress = &lowered }, {}, arena.Arena.noMapPrepare);
    const span = &area.bridges()[0];
    const eye = span.root.add(v(-0.45, 1, 0));
    try expect(span.landed() and area.clearStrike(eye, eye.add(v(1, 0, 0))));
    area.restoreBridges(&.{});
    try expect(!area.bridges()[0].landed() and brokenChains(area) == 0);
    try expect(!area.clearStrike(eye, eye.add(v(1, 0, 0))));
}

test "a drawbridge needs solid ground under its posts" {
    var site = try Site.of(&.{drawn(false)});
    defer site.deinit();
    const ground = site.area.groundMap();
    try expect(bridge.Span.of(drawn(false), ground, .{}).usable);
    var narrow = drawn(false);
    narrow.x = -6.5;
    try expect(!bridge.Span.of(narrow, ground, .{}).usable);
}

test "every drawbridge part is drawn raised, half broken and lowered, and a broken chain's middle fades out" {
    var site = try Site.of(&.{drawn(false)});
    defer site.deinit();
    var span = site.area.bridges()[0];
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const parts = wardrobe.Model.of(.drawbridge).parts();
    for ([_]usize{ 0, 1, 2 }) |broken| {
        if (broken > 0) try expect(span.breakChain(broken - 1));
        for (0..2) |_| {
            _ = span.advance(0.09);
            bridge.Pose.of(span, span.fall orelse 0).append(mesh.start());
            var seen = std.EnumSet(wardrobe.Part).initEmpty();
            var fading = false;
            for (mesh.vertices.items) |vertex| {
                try expect(std.math.isFinite(vertex.p.length()));
                fading = fading or (vertex.c.a > 0 and vertex.c.a < 255);
                for (parts) |part| {
                    if (wardrobe.bandAt(vertex.uv.x) == part.band()) seen.insert(part);
                }
            }
            try expectEqual(parts.len, seen.count());
            if (broken == 0) try expect(!fading);
        }
    }
}

test "the drawbridge map loads with every bridge usable" {
    var map = try map_bundle.loadBundled(map_bundle.drawbridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    try expectEqual(@as(usize, 3), area.bridges().len);
    for (area.bridges()) |span| try expect(span.usable and !span.landed());
    try expectEqual(@as(usize, 2), area.kegs().len);
}
