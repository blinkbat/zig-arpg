const std = @import("std");
const expect = std.testing.expect;
const calc = @import("calc.zig");
const arena = @import("arena.zig");
const fixture = @import("game_fixture.zig");
const game = @import("game.zig");
const hero = @import("hero_action.zig");
const world = @import("world.zig");
const toad = @import("great_twinned_toad.zig");
const ai = @import("toad_ai.zig");
const v = game.v;

const Yard = struct {
    map: world.World,
    area: *arena.Arena,
    g: game.Game,

    fn open(y: *Yard) !void {
        y.map = try world.loadBundled(world.fixtureName("great_twinned_toad"));
        y.area = try fixture.loadedArena(&y.map);
        y.g = game.Game.fresh(y.area);
        y.g.traveler.tips.dodge.seen = true;
    }

    fn close(y: *Yard) void {
        y.g.deinit();
        y.area.destroy();
        y.map.deinit();
    }

    fn begin(y: *Yard, move: toad.Move, distance: f32) *game.Foe {
        const f = &y.g.foes[0];
        f.* = .fromSpawn(y.area.spawns()[0]);
        f.initMotion(y.area);
        y.g.pos = v(0, 0, distance);
        y.g.face = v(0, 0, -1);
        y.g.feel.flash = 0;
        y.g.current = .{};
        y.g.guard = false;
        y.g.traveler.hp = 100;
        y.g.traveler.stamina = 100;
        f.windUp(@import("foe.zig").toadIndex(move));
        return f;
    }

    fn finish(y: *Yard) void {
        const f = &y.g.foes[0];
        while (f.state == .windup) y.g.advanceFoe(f, y.area);
    }
};

test "placed preview toads wear their placement's Look" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .great_twinned_toad, .x = 0, .z = 0, .seed = 13, .style = .{ .great_twinned_toad = .{ .eyes = .huge } } });
    const area = try fixture.loadedArena(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.placeFoes(area.spawns(), area);
    try expect(g.foes[0].toad_recipe.eyes == .huge);
    g.placePreviewFoe(0, area.spawns()[0], area);
    try expect(g.foes[0].toad_recipe.eyes == .huge);
}

test "Toad ignores passers-by until struck, then lashes, jumps and returns to calm" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = &g.foes[0];
    try expect(f.kind == .great_twinned_toad and f.toad_build.seed == 42);
    try expect(f.tune().boss and !f.tune().anchored);
    fixture.advance(g, 100, .{}, y.area);
    try expect(f.state == .idle);
    g.landWeaponHit(0, hero.light_strike.hit, 2, f.ownBody(), g.face, .hit, y.area);
    try expect(f.state == .chase);
    g.advanceFoe(f, y.area);
    try expect(f.state == .windup and f.toadMove() == .lash);
    y.finish();
    try expect(f.state == .recover);
    for (0..game.ticksOf(f.attack().recover) + 2) |_| g.advanceFoe(f, y.area);
    try expect(f.state == .windup and f.toadMove() == .slam);
    y.finish();
    g.pos = v(0, 0, 21);
    for (0..game.ticksOf(7)) |_| g.advanceFoe(f, y.area);
    try expect(f.state == .idle and calc.distXZ(f.pos, f.home) < 0.6);
    g.pos = v(0, 0, 3);
    g.advanceFoe(f, y.area);
    try expect(f.state == .idle);
}

test "Toad tracks a crossing hero with both tongues then commits and recoils without a second hit" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = y.begin(.lash, 3.9);
    try expect(toad.snap * f.attack().tell >= fixture.min_tell);
    while (f.attackProgress() < toad.snap) {
        g.pos.x += 4 * game.tick;
        g.advanceFoe(f, y.area);
    }
    try expect(calc.dotXZ(f.face, calc.dirXZ(f.pos, g.pos)) > 0.999);
    const direction = f.face;
    const ready = f.toadPose(false);
    f.setWindupProgress(0.92);
    const extended = f.toadPose(false);
    const trails = @import("effects_art.zig").foeEdges(.great_twinned_toad, f.*, null, 0, y.area);
    try expect(trails.len == 2);
    for ([_]bool{ true, false }, trails.constSlice()) |paired, edge| {
        const long = extended.tongue(paired);
        const short = ready.tongue(paired);
        try expect(long.path[7].w < short.path[7].w * 0.7);
        try expect(calc.distXZ(long.tip(), f.pos) > 2.5 * calc.distXZ(short.tip(), f.pos));
        try expect(edge[0].lerp(edge[1], 0.5).distance(long.tip()) < 0.001);
    }
    g.pos = calc.offsetXZ(f.pos, direction, 5.55);
    y.finish();
    try expect(g.traveler.hp == 100 - f.attack().damage);
    try expect(f.face.distance(direction) < 0.001);
    const full = f.toadPose(false).tongue(true);
    f.setRecoverProgress(0.43);
    const coiled = f.toadPose(false).tongue(true);
    f.setRecoverProgress(0.51);
    const rebound = f.toadPose(false).tongue(true);
    try expect(coiled.tip_radius > full.tip_radius and calc.distXZ(f.pos, rebound.tip()) > calc.distXZ(f.pos, coiled.tip()) + 0.25);
    _ = y.begin(.lash, 4);
    f.setWindupProgress(toad.snap);
    g.pos.x = 1.7;
    y.finish();
    try expect(g.traveler.hp == 100);
}

test "Toad catches an early roll but a last instant roll escapes the dive" {
    for ([_]f32{ 0.53, 0.11 }) |lead| {
        var y: Yard = undefined;
        try y.open();
        defer y.close();
        const g = &y.g;
        const f = y.begin(.slam, 6.3);
        g.target = 0;
        for (0..game.ticksOf(f.attack().tell)) |_| {
            if (f.timer <= lead) break;
            g.update(.{}, y.area);
        }
        try expect(f.pos.y > 2 and f.state == .windup);
        try expect(g.target == 0 and @import("targeting.zig").lockElevation(g) > 0.2);
        const at = f.pos;
        g.update(.{ .roll = true, .move = v(1, 0, 0) }, y.area);
        try expect(g.current.action == .roll);
        for (0..game.ticksOf(lead) + 1) |_| g.update(.{}, y.area);
        try expect(f.state == .recover and f.pos.y == 0 and g.feel.ground_jolt != null);
        if (lead > 0.4) {
            try expect(f.pos.x > 2 and g.traveler.hp < 100);
        } else {
            try expect(calc.distXZ(at, f.pos) < 0.5 and g.traveler.hp == 100);
        }
    }
}

test "Toad guard, parry and damage apply once per attack" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    for ([_]toad.Move{ .lash, .slam }) |move| {
        const f = y.begin(move, 3);
        g.guard = true;
        y.finish();
        try expect((g.traveler.hp == 100) == (move == .lash));
        _ = y.begin(move, 3);
        fixture.holdParry(g);
        y.finish();
        try expect(f.state.disrupted() == (move == .lash));
        try expect(f.recharge[f.blow] > 0);
        _ = y.begin(move, 3);
        while (f.state == .windup) {
            g.feel.flash = 0;
            g.advanceFoe(f, y.area);
        }
        try expect(g.traveler.hp == 100 - f.attack().damage);
    }
}

test "Toad reach follows the posed tongue and landing from all sides, including close range" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    for (0..fixture.compass_points) |i| {
        const dir = calc.heading(fixture.compassAngle(i), 0);
        for ([_]toad.Move{ .lash, .slam }) |move| {
            for ([_]f32{ -0.1, 0.1 }) |margin| {
                const f = y.begin(move, 4);
                f.face = dir;
                f.setWindupProgress(if (move == .lash) toad.snap else toad.dive);
                if (move == .slam) f.pos.y = toad.leapHeight(toad.dive);
                var point = dir.scale(f.attack().reach);
                if (move == .lash) {
                    var pose = f.toadPose(false);
                    pose.action = .attack(.lash, 1, 0);
                    const tongue = pose.tongue(true);
                    point = calc.offsetXZ(tongue.tip(), dir, tongue.tip_radius);
                }
                y.g.pos = calc.offsetXZ(point, dir, arena.actor_radius + margin);
                y.g.pos.y = 0;
                y.finish();
                try expect((y.g.traveler.hp < 100) == (margin < 0));
            }
        }
        const f = y.begin(.lash, 2);
        f.face = dir;
        y.g.pos = dir.scale(f.girth() + arena.actor_radius);
        y.finish();
        try expect(y.g.traveler.hp < 100);
    }
}

test "Toad cannot strike through cover" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    _ = try y.map.add(.{ .kind = .wall, .x = 0, .z = 2, .shape = .{ .w = 4, .d = 0.6, .top = 3 } });
    try y.area.load(&y.map);
    for ([_]toad.Move{ .lash, .slam }) |move| {
        const f = y.begin(move, 4);
        try expect(ai.choose(f, y.g.pos, 4, y.area) == null);
        y.finish();
        try expect(y.g.traveler.hp == 100 and f.pos.z < 2);
    }
}

test "Toad randomly assigns tighter aim to one head and holds both offsets through the snap" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    var random = std.Random.DefaultPrng.init(91);
    var tight = [_]usize{ 0, 0 };
    var hits: usize = 0;
    for (0..96) |_| {
        const f = y.begin(.lash, 4);
        f.state = .chase;
        ai.pursue(f, y.g.pos, y.area, random.random(), &y.g.fx);
        const aim = f.lash_aim.?;
        y.g.pos.z += 0.4;
        while (f.attackProgress() < toad.snap) y.g.advanceFoe(f, y.area);
        try std.testing.expectEqual(aim.offsets, f.lash_aim.?.offsets);
        try std.testing.expectApproxEqAbs(y.g.pos.z, f.lash_aim.?.distance, 0.001);
        y.finish();
        var near: usize = 0;
        for ([_]bool{ false, true }, 0..) |paired, i| {
            const tip = f.toadPose(false).tongue(paired).tip();
            const gap = calc.distXZ(tip, y.g.pos);
            try expect(gap < 1.68);
            if (gap <= 0.85) {
                near += 1;
                tight[i] += 1;
            }
        }
        try expect(near == 1);
        if (y.g.traveler.hp < 100) hits += 1;
    }
    try expect(tight[0] > 24 and tight[1] > 24 and hits > 48 and hits < 96);
}

test "Toad chases in short springing bounds and starts the attack from planted feet" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const f = y.begin(.slam, 11);
    f.state = .chase;
    var high: f32 = 0;
    var peak: f32 = 0;
    for (0..game.ticksOf(2)) |_| {
        const planted = f.toadPose(false).action.?.bounce == 0;
        const at = f.pos;
        y.g.advanceFoe(f, y.area);
        const action = f.toadPose(false).action.?;
        high = @max(high, action.bounce);
        const step = calc.distXZ(at, f.pos);
        if (planted and action.bounce == 0) try expect(step == 0);
        peak = @max(peak, step / game.tick);
        if (f.state == .windup) break;
    }
    try expect(f.state == .windup and f.stride == 0 and high > 0.5 and peak > 2 * f.tune().speed);
}

test "Toad motion keeps toes out of the ground and every vertex within sight bounds" {
    const paper = @import("paper.zig");
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var worst: f32 = 0;
    for (0..101) |i| {
        const t = @as(f32, @floatFromInt(i)) / 100;
        for ([_]toad.Action{ .hop(t), .attack(.lash, t, 0), .attack(.lash, 1, t), .attack(.slam, t, 0), .attack(.slam, 1, t) }, 0..) |action, index| {
            const pos = v(0, if (index == 3) toad.leapHeight(t) else 0, 0);
            const pose = toad.Pose{ .action = action, .pos = pos, .face = v(0.6, 0, -0.8), .recipe = .{ .arms = .lanky, .feet = .splayed, .tongues = .extended } };
            toad.dress(pose, false, &mesh);
            const bounds = pose.bounds();
            for (mesh.vertices.items) |vertex| {
                try expect(bounds.contains(vertex.p));
                if (vertex.p.y < worst - 0.003) {
                    worst = vertex.p.y;
                    std.debug.print("pose {d} at {d} below ground by {d} {any} {any}\n", .{ index, t, -vertex.p.y, vertex.p, @import("wardrobe.zig").partAt(vertex.uv.x) });
                }
            }
        }
    }
    try expect(worst >= -0.003);
}
