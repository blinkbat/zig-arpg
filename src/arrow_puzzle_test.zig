const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const editor_commands = @import("editor_commands.zig");
const foe_model = @import("foe.zig");
const game = @import("game.zig");
const game_fixture = @import("game_fixture.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_rest = @import("game_rest.zig");
const hero_action = @import("hero_action.zig");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const placement = @import("placement.zig");
const projectiles = @import("projectile.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");

const testing = std.testing;
const Arrow = projectiles.Arrow;
const Element = arena.Element;
const Foe = foe_model.Foe;
const Game = game.Game;
const charged_shot = hero_action.charged_shot;
const quick_shot = hero_action.quick_shot;
const tick = @import("sim_time.zig").tick;
const ticksOf = @import("sim_time.zig").ticksOf;
const V = rl.Vector3;
const v = V.init;
const north = v(0, 0, -1);

fn puzzleArena() !*arena.Arena {
    var map = try map_bundle.loadBundled(map_bundle.arrow_fixture);
    defer map.deinit();
    return arena.Arena.loaded(&map);
}

fn fireAt(area: *const arena.Arena, x: f32, z: f32) *const arena.Brazier {
    for (area.braziers()) |*fire| if (@abs(fire.foot.x - x) < 0.1 and @abs(fire.foot.z - z) < 0.1) return fire;
    unreachable;
}

fn loose(area: *arena.Arena, pos: V, face: V, shot: *const projectiles.BowShot) Game {
    var g = game_fixture.archer(area, pos, face);
    shoot(&g, shot, area);
    return g;
}

fn shoot(g: *Game, shot: *const projectiles.BowShot, area: *arena.Arena) void {
    g.aimBow(shot, area);
    game_projectiles.fireArrow(g, shot, area);
}

fn fly(g: *Game, area: *arena.Arena) void {
    for (0..ticksOf(1.5)) |_| {
        game_projectiles.advanceArrows(g, area, true);
        area.advanceFires(tick);
    }
}

test "arrows trade fire and cold with each kind of flame" {
    const Case = struct { kind: placement.Kind, unlit: bool = false, brings: ?Element, leaves: ?Element, burning: bool };
    const cases = [_]Case{
        .{ .kind = .brazier, .brings = null, .leaves = .fire, .burning = true },
        .{ .kind = .brazier, .brings = .frost, .leaves = .frost, .burning = false },
        .{ .kind = .brazier, .unlit = true, .brings = null, .leaves = null, .burning = false },
        .{ .kind = .brazier, .unlit = true, .brings = .fire, .leaves = .fire, .burning = true },
        .{ .kind = .standing_torch, .unlit = true, .brings = .fire, .leaves = .fire, .burning = true },
        .{ .kind = .wall_torch, .unlit = true, .brings = .frost, .leaves = .frost, .burning = false },
        .{ .kind = .frost_bowl, .brings = null, .leaves = .frost, .burning = true },
        .{ .kind = .frost_bowl, .brings = .fire, .leaves = .frost, .burning = true },
        .{ .kind = .campfire, .brings = null, .leaves = .fire, .burning = true },
        .{ .kind = .campfire, .brings = .frost, .leaves = .fire, .burning = true },
        .{ .kind = .lantern_post, .brings = null, .leaves = null, .burning = true },
    };
    for (cases) |case| {
        const fire = arena.brazierOf(.{ .kind = case.kind, .x = 0, .z = 0, .unlit = case.unlit });
        const after = fire.exchange(case.brings);
        try testing.expectEqual(case.leaves, after.carries);
        try testing.expectEqual(case.burning, after.burning);
        var settled = fire;
        settled.burning = after.burning;
        try testing.expect(!settled.reacts(after.carries));
    }
}

test "Flame Bow lights cold fires without a source on both draws" {
    const area = try puzzleArena();
    defer area.destroy();
    for ([_]*const projectiles.BowShot{ &quick_shot, &charged_shot }) |shot| {
        var g = game_fixture.archer(area, v(-7, 0, -2), north);
        defer g.deinit();
        g.current.weapon = .flame_bow;
        for (area.braziers(), 0..) |fire, i| {
            if (fire.foot.z == -5) area.setBurning(i, false);
        }
        try testing.expect(!fireAt(area, -7, -5).burning);
        shoot(&g, shot, area);
        try testing.expect(g.shots.constSlice()[0].burning());
        fly(&g, area);
        try testing.expect(fireAt(area, -7, -5).burning);
    }
}

test "an arrow lit at a brazier kindles every cold fire in its line" {
    const area = try puzzleArena();
    defer area.destroy();
    try testing.expect(!fireAt(area, -7, -5).burning and !fireAt(area, -7, -9).burning);
    try testing.expectEqual(@as(f32, 0), fireAt(area, -7, -5).fire().light);
    var g = loose(area, v(-7, 0, 3), north, &charged_shot);
    defer g.deinit();
    fly(&g, area);
    for ([_]f32{ 0, -5, -9 }) |z| {
        try testing.expect(fireAt(area, -7, z).burning);
        try testing.expectEqual(@as(f32, 1), fireAt(area, -7, z).heat);
    }
}

test "a plain arrow leaves a cold fire cold" {
    const area = try puzzleArena();
    defer area.destroy();
    var g = loose(area, v(-7, 0, -2), north, &charged_shot);
    defer g.deinit();
    fly(&g, area);
    try testing.expect(!fireAt(area, -7, -5).burning and !fireAt(area, -7, -9).burning);
}

test "an arrow chilled at a frost bowl snuffs every fire in its line" {
    const area = try puzzleArena();
    defer area.destroy();
    const version = area.fire_version;
    var g = loose(area, v(0, 0, 3), north, &charged_shot);
    defer g.deinit();
    fly(&g, area);
    for ([_]f32{ -5, -9 }) |z| {
        try testing.expect(!fireAt(area, 0, z).burning);
        try testing.expectEqual(@as(f32, 0), fireAt(area, 0, z).fire().light);
    }
    try testing.expect(area.fire_version != version);
    try testing.expect(fireAt(area, 0, 0).burning);
}

test "a fire fades in and out instead of switching" {
    const area = try puzzleArena();
    defer area.destroy();
    const slot = for (area.braziers(), 0..) |*fire, i| {
        if (fire == fireAt(area, 0, -5)) break i;
    } else unreachable;
    var last: f32 = 1;
    for ([_]bool{ false, true }) |burning| {
        area.setBurning(slot, burning);
        area.advanceFires(tick);
        const part = area.braziers()[slot].heat;
        try testing.expect(part > 0 and part < 1);
        for (0..ticksOf(0.5)) |_| {
            area.advanceFires(tick);
            const heat = area.braziers()[slot].heat;
            try testing.expect(if (burning) heat >= last or last == 1 else heat <= last);
            last = heat;
        }
        try testing.expectEqual(@as(f32, if (burning) 1 else 0), last);
        last = if (burning) 1 else 0;
    }
}

test "the charging course lies on the arrow's real path and leaves the fires alone" {
    for ([_]f32{ -7, 0, 5 }, [_]V{ v(-7, 0, 3), v(0, 0, 3), v(5, 0, 2) }) |x, pos| {
        const area = try puzzleArena();
        defer area.destroy();
        var g = Game.with(.{ .pos = pos, .face = north, .arrows = @as(u8, 5) }, area);
        defer g.deinit();
        g.clearFoes();
        g.aimBow(&charged_shot, area);
        const version = area.fire_version;
        const course = game_projectiles.chargedCourse(&g, area);
        for (area.braziers()) |fire| try testing.expectEqual(fire.starts_lit, fire.burning);
        try testing.expectEqual(version, area.fire_version);
        try testing.expect(course.motes.len > 8);
        game_projectiles.fireArrow(&g, &charged_shot, area);
        var path = std.BoundedArray(V, 200){};
        while (g.shots.len > 0 and g.shots.constSlice()[0].flight.stopped == null) {
            path.appendAssumeCapacity(g.shots.constSlice()[0].flight.tip);
            game_projectiles.advanceArrows(&g, area, true);
        }
        for (course.motes.constSlice()) |mote| {
            var nearest = std.math.inf(f32);
            for (path.constSlice()[0 .. path.len - 1], path.constSlice()[1..]) |a, b| {
                const span = b.subtract(a);
                const t = std.math.clamp(mote.at.subtract(a).dotProduct(span) / span.lengthSqr(), 0, 1);
                nearest = @min(nearest, mote.at.distance(a.lerp(b, t)));
            }
            try testing.expect(nearest < 0.01);
        }
        const last = course.motes.constSlice()[course.motes.len - 1].at;
        try testing.expectEqual(x == 5, last.x > x + 1);
        try testing.expect(last.z > -5.6);
    }
}

test "a held bow switches only to stocked arrows" {
    const area = try puzzleArena();
    defer area.destroy();
    var g = game_fixture.archer(area, v(-7, 0, 3), north);
    defer g.deinit();
    g.traveler.loadout = .{ .right_slot = 1 };
    g.update(.{ .heavy = true, .heavy_held = true }, area);
    g.update(.{ .guard_pressed = true, .heavy_held = true }, area);
    try testing.expect(g.current.action == .charged_shot and !g.usingIce());
    g.traveler.ice_arrows = 1;
    g.update(.{ .heavy_held = true }, area);
    g.update(.{ .guard_pressed = true, .heavy_held = true }, area);
    try testing.expect(g.current.action == .charged_shot and g.usingIce());
    for (0..ticksOf(1)) |_| {
        g.update(.{}, area);
        if (g.shots.len > 0) break;
    }
    try testing.expectEqual(0, g.traveler.ice_arrows);
    try testing.expectEqual(5, g.traveler.arrows);
}

test "the course shows only for a free charged shot and fades with the draw" {
    const area = try puzzleArena();
    defer area.destroy();
    const progression = @import("progression.zig");
    var g = Game.with(.{ .pos = v(-7, 0, 3), .face = north, .arrows = @as(u8, 5), .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    defer g.deinit();
    g.clearFoes();
    g.update(.{ .heavy = true, .heavy_held = true }, area);
    g.update(.{ .heavy_held = true }, area);
    try testing.expect(g.current.action == .charged_shot and g.course_shown > 0 and g.course_shown < 1);
    for (0..ticksOf(1)) |_| g.update(.{ .heavy_held = true }, area);
    try testing.expectEqual(@as(f32, 1), g.course_shown);
    while (g.shots.len == 0) g.update(.{}, area);
    g.update(.{}, area);
    try testing.expect(g.course_shown > 0 and g.course_shown < 1);
    for (0..ticksOf(0.2)) |_| g.update(.{}, area);
    try testing.expectEqual(@as(f32, 0), g.course_shown);
    for (0..ticksOf(1)) |_| g.update(.{}, area);
    g.update(.{ .attack = true }, area);
    try testing.expectEqual(hero_action.Action.quick_shot, g.current.action);
    for (0..ticksOf(0.3)) |_| {
        g.update(.{}, area);
        try testing.expectEqual(@as(f32, 0), g.course_shown);
    }
    for ([_]bool{ false, true }) |locked| {
        var held = Game.with(.{ .pos = v(-7, 0, 3), .face = north, .arrows = @as(u8, 5), .loadout = progression.Loadout{ .right_slot = 1 } }, area);
        defer held.deinit();
        held.clearFoes();
        if (locked) {
            held.foes[0] = .spawn(.pib, v(-7, 0, -1));
            held.foes[0].ai = .idle_neutral;
            held.target = .{ .foe = 0 };
        }
        held.update(.{ .heavy = true, .heavy_held = true }, area);
        held.update(.{ .heavy_held = true }, area);
        if (!locked) {
            try testing.expect(held.course_shown > 0);
            held.course_shown = 0;
            held.traveler.arrows = 0;
        }
        for (0..ticksOf(0.5)) |_| {
            held.update(.{ .heavy_held = true }, area);
            try testing.expect(held.current.action == .charged_shot and (held.target != null) == locked);
            try testing.expectEqual(@as(f32, 0), held.course_shown);
        }
    }
}

fn expectThought(g: *Game, area: *arena.Arena, reach: @import("interaction.zig").Reach, text: []const u8) !void {
    var map = world.World{};
    defer map.deinit();
    for (0..2) |_| {
        try testing.expectEqual(reach, g.reachable(area).?);
        g.update(.{ .interact = true }, area);
        try testing.expect(g.script.active);
        try testing.expectEqualStrings(text, g.script.currentLine(&map.script).?.text.items());
        g.script.choose(&map.script, 0);
        try testing.expect(!g.script.active);
        g.update(.{}, area);
    }
}

test "inspecting a ricochet stone gives the same thought every time and from every side" {
    const area = try loneStone(30);
    defer area.destroy();
    const box = area.ricochetStones()[0];
    const beside = arena.actor_radius + 0.2;
    for ([_][2]f32{ .{ 0, box.d + beside }, .{ 0, -box.d - beside }, .{ box.w + beside, 0 }, .{ -box.w - beside, 0 } }) |side| {
        const near = box.world(side[0], side[1]);
        var g = Game.with(.{ .pos = area.walkingPoint(v(near.x, 0, near.y)), .face = north }, area);
        defer g.deinit();
        try expectThought(&g, area, .inspect_ricochet_stone, "I bet an arrow from the right angle would bounce right off this.");
        const far = box.world(side[0] * 6, side[1] * 6);
        g.pos = area.walkingPoint(v(far.x, 0, far.y));
        try testing.expect(g.reachable(area) == null);
    }
}

test "inspecting an unlit fire gives the same thought every time and a burning one offers nothing" {
    for ([_]placement.Kind{ .brazier, .standing_torch, .wall_torch }) |kind| {
        var map = world.World{};
        defer map.deinit();
        _ = try map.add(.{ .kind = kind, .x = 0, .z = -3, .seed = 4, .unlit = true });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        const fire = &area.braziers()[0];
        var g = Game.with(.{ .pos = area.walkingPoint(fire.contact.add(v(0, 0, fire.radius + arena.actor_radius + 0.2))), .face = north }, area);
        defer g.deinit();
        try expectThought(&g, area, if (kind == .brazier) .inspect_brazier else .inspect_torch, "Seems like a fire source would light this up.");
        area.setBurning(0, true);
        try testing.expect(g.reachable(area) == null);
        area.setBurning(0, false);
        try testing.expect(g.reachable(area) != null);
        g.pos = area.walkingPoint(v(0, 0, 2));
        try testing.expect(g.reachable(area) == null);
    }
}

test "a wall hides an unlit torch from a hero behind it" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .standing_torch, .x = 0, .z = -3, .seed = 4, .unlit = true });
    const wall = try map.add(.{ .kind = .wall, .x = 0, .z = -2.5, .seed = 4 });
    for ([_]bool{ true, false }) |walled| {
        if (!walled) map.placements.items[map.indexOf(wall).?].z = -20;
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var g = Game.with(.{ .pos = area.walkingPoint(v(0, 0, -2.05)), .face = north }, area);
        defer g.deinit();
        try testing.expectEqual(walled, g.reachable(area) == null);
    }
}

test "resting and restarting return fires to how they were placed" {
    const area = try puzzleArena();
    defer area.destroy();
    for ([_]enum { rest, restart }{ .rest, .restart }) |how| {
        var g = loose(area, v(-7, 0, 3), north, &charged_shot);
        defer g.deinit();
        fly(&g, area);
        g.pos = v(0, 0, 3);
        g.current = .{};
        shoot(&g, &charged_shot, area);
        fly(&g, area);
        try testing.expect(fireAt(area, -7, -5).burning and !fireAt(area, 0, -5).burning);
        switch (how) {
            .rest => game_rest.resetEncounterObstacles(area),
            .restart => g.reset(area),
        }
        for (0..ticksOf(0.5)) |_| area.advanceFires(tick);
        for (area.braziers()) |fire| try testing.expectEqual(@as(f32, if (fire.starts_lit) 1 else 0), fire.heat);
        try testing.expect(!fireAt(area, -7, -5).burning and fireAt(area, 0, -5).burning);
    }
}

test "a burning arrow turned by two ricochet stones reaches a fire around the corner" {
    const area = try puzzleArena();
    defer area.destroy();
    try testing.expect(!fireAt(area, 9, -9).burning);
    var g = loose(area, v(5, 0, 2), north, &charged_shot);
    defer g.deinit();
    fly(&g, area);
    try testing.expect(fireAt(area, 9, -9).burning);
}

fn loneStone(yaw: f32) !*arena.Arena {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .ricochet_stone, .x = 0, .z = -3, .yaw = yaw, .seed = 4 });
    return arena.Arena.loaded(&map);
}

fn arrowAt(tip: V, dir: V) Arrow {
    return .{ .flight = .{ .tip = tip, .dir = dir, .distance = 1 }, .shot = &quick_shot };
}

fn flyAlone(arrow: *Arrow, area: *arena.Arena) struct { bounces: usize, ticks: usize } {
    var bounces: usize = 0;
    var ticks: usize = 0;
    while (arrow.flight.stopped == null) : (ticks += 1) bounces += @intFromBool(arrow.advance(&.{}, area) == .ricochet);
    return .{ .bounces = bounces, .ticks = ticks };
}

test "a ricochet leaves the stone at the angle it came in and never lengthens the flight" {
    for ([_]f32{ 0, 20, 45, 60, 180, 225 }) |yaw| {
        const area = try loneStone(yaw);
        defer area.destroy();
        var arrow = arrowAt(v(0, 1, 0), north);
        while (arrow.advance(&.{}, area) != .ricochet) try testing.expect(arrow.flight.stopped == null);
        const turn = arena.masonry.Turn.of(yaw).apply(0, 1);
        const along = -turn.y;
        const expected = v(-2 * along * turn.x, 0, -1 - 2 * along * turn.y);
        const heading = arrow.flight.headingXZ();
        try testing.expectApproxEqAbs(expected.x, heading.x, 0.0001);
        try testing.expectApproxEqAbs(expected.z, heading.z, 0.0001);
        _ = flyAlone(&arrow, area);
        try testing.expect(arrow.flight.distance <= quick_shot.reach + 0.0001);
    }
}

test "an arrow that catches fire as it bounces turns toward a cold fire at once" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .ricochet_stone, .x = 0, .z = -3, .yaw = 45, .seed = 4 });
    _ = try map.add(.{ .kind = .standing_torch, .x = 0, .z = -3 });
    for ([_]f32{ -4, 4 }) |x| _ = try map.add(.{ .kind = .brazier, .x = x, .z = -3, .unlit = true });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const flame = fireAt(area, 0, -3).catches().?;
    const height = flame.heart().y;
    const bounce = area.bounceOff(v(0, height, 0), v(0, height, -3)).?;
    const face = -3 * bounce.fraction;
    try testing.expect(face < flame.heart().z + flame.radius);
    var g = Game.with(.{ .pos = calc.zero, .face = north }, area);
    defer g.deinit();
    g.clearFoes();
    const outside = flame.heart().z + flame.radius + 0.02;
    try testing.expect(outside - face < quick_shot.speed * tick);
    g.shots.appendAssumeCapacity(arrowAt(v(0, height, outside), north));
    game_projectiles.advanceArrows(&g, area, true);
    const arrow = g.shots.slice()[0];
    try testing.expect(arrow.burning() and @abs(arrow.flight.headingXZ().x) > 0.9);
    var level = arrow;
    level.charge = null;
    level.steer(g.foes, area);
    try testing.expect(@abs(level.flight.dir.y - arrow.flight.dir.y) > 0.01);
    fly(&g, area);
    try testing.expect(fireAt(area, -4, -3).burning or fireAt(area, 4, -3).burning);
}

test "arrows caught between facing stones stop on time" {
    var map = world.World{};
    defer map.deinit();
    for ([_]f32{ -2, 2 }) |z| _ = try map.add(.{ .kind = .ricochet_stone, .x = 0, .z = z });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var arrow = arrowAt(v(0, 1, 0), north);
    const flight = flyAlone(&arrow, area);
    try testing.expect(flight.bounces > 1);
    try testing.expect(flight.ticks <= ticksOf(quick_shot.reach / quick_shot.speed) + 1);
}

test "only the broad faces of a ricochet stone turn an arrow" {
    const area = try loneStone(90);
    defer area.destroy();
    var arrow = arrowAt(v(0, 1, 0), north);
    const flight = flyAlone(&arrow, area);
    try testing.expectEqual(@as(usize, 0), flight.bounces);
    try testing.expect(arrow.flight.tip.z > -3);
}

test "an arrow strikes a foe standing before a ricochet stone and one it is turned toward" {
    const area = try loneStone(45);
    defer area.destroy();
    for ([_]V{ v(0, 0, -1.8), v(3, 0, -3), v(-3, 0, -3) }) |at| {
        const foe = Foe.spawn(.pib, at);
        var arrow = arrowAt(v(0, 1, 0), north);
        var struck = false;
        while (arrow.flight.stopped == null and !struck) struck = arrow.advance(&.{foe}, area) == .foe;
        const turned = arena.masonry.Turn.of(45).apply(0, 1);
        const side = if (turned.x * turned.y > 0) @as(f32, 1) else -1;
        try testing.expectEqual(at.x == 0 or at.x * side > 0, struck);
    }
}

test "the arrow preview stops at a foe around a ricochet corner" {
    const area = try loneStone(45);
    defer area.destroy();
    const shot = Arrow{ .flight = .{ .tip = v(0, 1, 0), .dir = north }, .shot = &charged_shot };
    const empty = shot.course(&.{}, area);
    var arrow = shot;
    while (arrow.advance(&.{}, area) != .ricochet) try testing.expect(arrow.flight.stopped == null);
    const at = arrow.flight.tip.add(arrow.flight.headingXZ().scale(2.1));
    const foes = [_]Foe{.spawn(.pib, v(at.x, 0, at.z))};
    while (arrow.advance(&foes, area) != .foe) try testing.expect(arrow.flight.stopped == null);
    const preview = shot.course(&foes, area);
    try testing.expect(preview.motes.len < empty.motes.len);
    try testing.expect(preview.motes.constSlice()[preview.motes.len - 1].at.distance(arrow.flight.tip) <= Arrow.Course.spacing);
}

test "a free shot levels at the next mark but still drops toward a nearer foe or past cover" {
    const from = v(0, 1.19, 0);
    const Block = enum { none, foe, wall };
    for ([_]Block{ .none, .foe, .wall }) |block| {
        var map = world.World{};
        defer map.deinit();
        _ = try map.add(.{ .kind = .standing_torch, .x = 0, .z = -8 });
        if (block == .wall) _ = try map.add(.{ .kind = .wall, .x = 0, .z = -4, .shape = .{ .w = 2, .d = 0.4, .top = 2 } });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        const foes: []const Foe = if (block == .foe) &.{Foe.spawn(.pib, v(0, 0, -3))} else &.{};
        const dir = projectiles.loft(from, north, 12, .{ .arrow = null }, foes, area);
        try testing.expectApproxEqAbs(@as(f32, 1), dir.length(), 0.0001);
        const height = from.y - 8 * dir.y / dir.z;
        const heart = area.braziers()[0].catches().?.heart().y;
        if (block == .none) try testing.expectApproxEqAbs(heart, height, 0.001) else try testing.expect(height < from.y - 0.8);
    }
}

test "a Firebolt kindles a cold fire and crosses a frost bowl unchanged" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .frost_bowl, .x = 0, .z = -2 });
    _ = try map.add(.{ .kind = .standing_torch, .x = 0, .z = -5, .unlit = true });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = calc.zero, .face = north }, area);
    defer g.deinit();
    g.firebolts.appendAssumeCapacity(.{ .flight = .{ .tip = v(0, 1.2, -1), .dir = north }, .damage = 1 });
    for (0..ticksOf(0.6)) |_| game_projectiles.advanceFirebolts(&g, area, true);
    try testing.expect(fireAt(area, 0, -5).burning);
}

test "a shot meets the fires in one step in path order whatever order they were placed in" {
    const Fixture = struct { kind: placement.Kind, z: f32, unlit: bool = false };
    const bowl = Fixture{ .kind = .frost_bowl, .z = -2 };
    const lit = Fixture{ .kind = .brazier, .z = -4 };
    const cold = Fixture{ .kind = .brazier, .z = -6, .unlit = true };
    const Case = struct { shot: arena.Arena.Seeker, from: f32, to: f32, leaves: Element, lit: bool, cold: bool };
    const cases = [_]Case{
        .{ .shot = .{ .arrow = null }, .from = 0, .to = -8, .leaves = .frost, .lit = false, .cold = false },
        .{ .shot = .{ .arrow = null }, .from = -8, .to = 0, .leaves = .frost, .lit = true, .cold = false },
        .{ .shot = .{ .arrow = .fire }, .from = -8, .to = 0, .leaves = .frost, .lit = true, .cold = true },
        .{ .shot = .firebolt, .from = 0, .to = -8, .leaves = .fire, .lit = true, .cold = true },
        .{ .shot = .firebolt, .from = -8, .to = 0, .leaves = .fire, .lit = true, .cold = true },
    };
    for ([_][3]Fixture{ .{ bowl, lit, cold }, .{ cold, lit, bowl }, .{ lit, bowl, cold } }) |order| {
        var map = world.World{};
        defer map.deinit();
        for (order) |f| _ = try map.add(.{ .kind = f.kind, .x = 0, .z = f.z, .unlit = f.unlit });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        const height = fireAt(area, 0, lit.z).catches().?.heart().y;
        for (cases) |case| {
            area.resetFires();
            var passage = area.firesCrossed(v(0, height, case.from), v(0, height, case.to), case.shot);
            while (passage.nextSwitched()) |i| area.setBurning(i, !area.braziers()[i].burning);
            try testing.expectEqual(case.leaves, passage.carries().?);
            try testing.expectEqual(case.lit, fireAt(area, 0, lit.z).burning);
            try testing.expectEqual(case.cold, fireAt(area, 0, cold.z).burning);
        }
    }
}

test "a bucketed flame catches a shot at its rim at every size" {
    for ([_]placement.Kind{ .brazier, .standing_torch, .wall_torch, .campfire, .frost_bowl }) |kind| for ([_]f32{ 1, placement.max_scale }) |scale| {
        var map = world.World{};
        defer map.deinit();
        _ = try map.add(.{ .kind = kind, .x = 0, .z = 0, .scale = scale });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        const layout = area.loaded_layout;
        layout.brazier_cells.build(layout.braziers.constSlice(), arena.Layout.brazierRect);
        try testing.expect(layout.brazier_cells.built);
        const flame = layout.braziers.constSlice()[0].catches().?;
        const heart = flame.heart();
        const rim = 0.99 * flame.radius;
        for ([_][2]f32{ .{ rim, 0 }, .{ -rim, 0 }, .{ 0, rim }, .{ 0, -rim } }) |side| {
            const at = heart.add(v(side[0], 0, side[1]));
            try testing.expect(flame.crossedBy(at, at) != null);
            var near = area.firesNear(at, at);
            try testing.expectEqual(@as(?usize, 0), near.next());
        }
    };
}

test "a Firebolt cast at a cold fire kindles it from any distance in reach" {
    for ([_]placement.Kind{ .brazier, .standing_torch, .wall_torch }) |kind| for ([_]f32{ 0.8, 1, 1.3 }) |scale| {
        var map = world.World{};
        defer map.deinit();
        _ = try map.add(.{ .kind = kind, .x = 0, .z = 0, .scale = scale, .unlit = true });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        const flame = area.braziers()[0].catches().?.heart();
        for ([_]f32{ arena.actor_radius, 0.5, 0.7, 0.9, 1.2, 1.6, 2, 4, 6, 8, 10, 12 }) |away| {
            area.resetFires();
            var g = Game.with(.{ .pos = v(0, 0, flame.z + away), .face = north }, area);
            defer g.deinit();
            g.clearFoes();
            game_projectiles.fireBolt(&g, area);
            for (0..ticksOf(1)) |_| game_projectiles.advanceFirebolts(&g, area, true);
            try testing.expect(area.braziers()[0].burning);
        }
    };
}

test "a free Firebolt climbs only to cold fires and lights each one in its line" {
    const Case = struct { near: placement.Kind, unlit: bool = false, climbs: bool };
    for ([_]Case{
        .{ .near = .standing_torch, .unlit = true, .climbs = true },
        .{ .near = .standing_torch, .climbs = false },
        .{ .near = .frost_bowl, .climbs = false },
        .{ .near = .ricochet_stone, .climbs = false },
    }) |case| {
        var map = world.World{};
        defer map.deinit();
        _ = try map.add(.{ .kind = case.near, .x = 0, .z = -4, .unlit = case.unlit });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var g = Game.with(.{ .pos = calc.zero, .face = north }, area);
        defer g.deinit();
        g.clearFoes();
        game_projectiles.fireBolt(&g, area);
        try testing.expectEqual(case.climbs, g.firebolts.constSlice()[0].flight.dir.y > 0);
    }
    var map = world.World{};
    defer map.deinit();
    for ([_]f32{ -3, -6, -9 }) |z| _ = try map.add(.{ .kind = .standing_torch, .x = 0, .z = z, .unlit = true });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = calc.zero, .face = north }, area);
    defer g.deinit();
    g.clearFoes();
    game_projectiles.fireBolt(&g, area);
    for (0..ticksOf(1)) |_| game_projectiles.advanceFirebolts(&g, area, true);
    for (area.braziers()) |fire| try testing.expect(fire.burning);
}

test "a free Firebolt still strikes a foe standing before a cold fire" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .standing_torch, .x = 0, .z = -6, .unlit = true });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = calc.zero, .face = north }, area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = Foe.spawn(.pib, v(0, 0, -3));
    const life = g.foes[0].hp;
    game_projectiles.fireBolt(&g, area);
    for (0..ticksOf(1)) |_| game_projectiles.advanceFirebolts(&g, area, true);
    try testing.expect(g.foes[0].hp < life and !area.braziers()[0].burning);
}

test "kindling a fire opens its ground to a still hero at night" {
    const area = try puzzleArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(-7, 0, -1), .face = north }, area);
    defer g.deinit();
    g.clearFoes();
    g.vision.setPhase(vision.midnight, null);
    g.vision.reveal(g.pos, area);
    const slot = for (area.braziers(), 0..) |*fire, i| {
        if (fire == fireAt(area, -7, -9)) break i;
    } else unreachable;
    const spot = v(-7, 0, -8);
    const dark = g.vision.renderOpacity(g.pos, spot, null, area);
    area.setBurning(slot, true);
    for (0..ticksOf(0.5)) |_| {
        area.advanceFires(tick);
        g.vision.reveal(g.pos, area);
    }
    try testing.expect(g.vision.renderOpacity(g.pos, spot, null, area) > dark + 0.3);
}

test "a fire lit by day sweeps no sight again and still opens its ground at night" {
    const area = try puzzleArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(-7, 0, -1), .face = north }, area);
    defer g.deinit();
    g.clearFoes();
    g.vision.setPhase(vision.noon, null);
    g.vision.reveal(g.pos, area);
    const swept = g.vision.revealed_fires;
    for (area.braziers(), 0..) |*fire, i| {
        if (fire == fireAt(area, -7, -9)) area.setBurning(i, true);
    }
    for (0..ticksOf(0.5)) |_| {
        area.advanceFires(tick);
        g.vision.reveal(g.pos, area);
    }
    try testing.expect(area.fire_version != swept);
    try testing.expectEqual(swept, g.vision.revealed_fires);
    g.vision.setPhase(vision.midnight, null);
    g.vision.reveal(g.pos, area);
    try testing.expect(g.vision.renderOpacity(g.pos, v(-7, 0, -8), null, area) > 0.3);
}

test "an unlit fire saves its flag and only fires that can be lit accept it" {
    var map = try map_format.parse("version: 8\nat: brazier 1 0 unlit=1\nat: standing_torch 3 0 unlit=1\nat: brazier 5 0\n");
    defer map.deinit();
    const saved = try map_format.encode(&map);
    defer std.heap.page_allocator.free(saved);
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, saved, "unlit="));
    var back = try map_format.parse(saved);
    defer back.deinit();
    for (back.placements.items, [_]bool{ true, true, false }) |p, unlit| try testing.expectEqual(unlit, p.unlit);
    for ([_][]const u8{ "frost_bowl", "campfire", "ricochet_stone" }) |kind| {
        var buf: [64]u8 = undefined;
        try testing.expectError(error.UnknownField, map_format.parse(try std.fmt.bufPrint(&buf, "version: 8\nat: {s} 1 0 unlit=1\n", .{kind})));
    }
}

test "the editor offers to light a cold fire and put out a burning one" {
    for (std.enums.values(placement.Kind)) |kind| for ([_]bool{ false, true }) |unlit| {
        const p = placement.Placement{ .kind = kind, .x = 0, .z = 0, .unlit = unlit };
        const offered = editor_commands.extras(&p);
        const switchable = kind.has(.unlit);
        try testing.expectEqual(switchable and unlit, std.mem.indexOfScalar(editor_commands.Action, offered, .light_fire) != null);
        try testing.expectEqual(switchable and !unlit, std.mem.indexOfScalar(editor_commands.Action, offered, .put_out_fire) != null);
        if (arena.litKind(kind)) {
            const fire = arena.brazierOf(p);
            try testing.expectEqual(switchable, fire.switchable());
            try testing.expectEqual(switchable or kind == .campfire or kind == .frost_bowl, fire.catches() != null);
            if (switchable) try testing.expectEqual(!unlit, fire.source() == .fire);
        } else try testing.expect(!switchable);
    };
}

test "ice ammo cycles once in either hand and extinguishes a puzzle fire on either draw" {
    const area = try puzzleArena();
    defer area.destroy();
    for ([_]*const projectiles.BowShot{ &quick_shot, &charged_shot }, [_]@import("progression.zig").Hand{ .left, .right }) |shot, hand| {
        var g = game_fixture.archer(area, v(-7, 0, -2), north);
        defer g.deinit();
        g.traveler.loadout = .unarmed;
        g.traveler.loadout.put(hand, 0, .flame_bow);
        g.traveler.arrows = 0;
        g.traveler.ice_arrows = 1;
        for (area.braziers(), 0..) |fire, i| {
            if (fire.foot.z == -5) area.setBurning(i, true);
        }
        g.update(.{ .guard_pressed = true, .guard = true }, area);
        g.update(.{ .guard = true }, area);
        try testing.expect(g.usingIce() and g.current.action == .idle);
        g.current.weapon = .flame_bow;
        g.face = north;
        shoot(&g, shot, area);
        try testing.expect(g.shots.constSlice()[0].carries() == .frost);
        try testing.expectEqual(0, g.traveler.ice_arrows);
        fly(&g, area);
        try testing.expect(!fireAt(area, -7, -5).burning);
        g.traveler.arrows = 3;
        shoot(&g, shot, area);
        try testing.expectEqual(3, g.traveler.arrows);
        g.update(.{ .guard_pressed = true }, area);
        try testing.expectEqual(3, g.ammoCount());
    }
}
