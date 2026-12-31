const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const sim_time = @import("sim_time.zig");

const V = @import("raylib").Vector3;
const expect = std.testing.expect;
const calc = @import("calc.zig");
const arena = @import("arena.zig");
const fixture = @import("game_fixture.zig");
const game = @import("game.zig");
const hero = @import("hero_action.zig");
const world = @import("world.zig");
const toad = @import("great_twinned_toad.zig");
const ai = @import("toad_ai.zig");
const foes = @import("foe.zig");
const v = @import("raylib").Vector3.init;

const Yard = struct {
    map: world.World,
    area: *arena.Arena,
    g: game.Game,

    fn open(y: *Yard) !void {
        y.map = try map_bundle.loadBundled(map_bundle.toad_fixture);
        y.area = try fixture.loadedArena(&y.map);
        y.g = game.Game.fresh(y.area);
        y.g.traveler.tips.dodge.seen = true;
    }

    fn close(y: *Yard) void {
        y.g.deinit();
        y.area.destroy();
        y.map.deinit();
    }

    fn begin(y: *Yard, move: toad.Move, distance: f32) *foes.Foe {
        const f = &y.g.foes[0];
        f.* = .fromSpawn(y.area.spawns()[0]);
        f.initMotion(y.area);
        y.g.pos = v(0, 0, distance);
        y.g.face = v(0, 0, -1);
        y.g.feel.flash = 0;
        y.g.current = .{};
        y.g.guard = false;
        y.g.traveler.hp = hero.max_hp;
        y.g.traveler.stamina = hero.max_stamina;
        f.windUp(foes.toadIndex(move));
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
    try expect(f.tune().boss and f.tune().gait != .anchored);
    fixture.advance(g, 100, .{}, y.area);
    try expect(f.state == .idle);
    g.landWeaponHit(0, hero.light_strike.hit, 2, f.ownBody(), g.face, .hit, y.area);
    try expect(f.state == .chase);
    try std.testing.expectEqual(calc.zero, f.velocity);
    g.advanceFoe(f, y.area);
    try expect(f.state == .windup and f.toadMove() == .lash);
    y.finish();
    try expect(f.state == .recover);
    for (0..sim_time.ticksOf(f.attack().recover) + 2) |_| g.advanceFoe(f, y.area);
    try expect(f.state == .windup and f.toadMove() == .slam);
    y.finish();
    g.pos = v(0, 0, 21);
    for (0..sim_time.ticksOf(7)) |_| g.advanceFoe(f, y.area);
    try expect(f.state == .idle and calc.distXZ(f.pos, f.home) < 0.6);
    g.pos = v(0, 0, 3);
    g.advanceFoe(f, y.area);
    try expect(f.state == .idle);
}

test "Toad holds his ground against the hero and other foes in either slot order" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = &g.foes[0];
    const home = f.pos;
    g.pos = home.add(v(0, 0, f.girth() + arena.actor_radius));
    fixture.advance(g, sim_time.ticksOf(0.5), .{ .move = v(0, 0, -1) }, y.area);
    try std.testing.expectEqual(home, f.pos);
    try expect(calc.distXZ(g.pos, home) >= f.girth() + arena.actor_radius - arena.touch_eps);
    for ([_]usize{ 0, 1 }) |i| {
        const other = 1 - i;
        g.foes[i] = .fromSpawn(y.area.spawns()[0]);
        g.foes[i].initMotion(y.area);
        g.foes[other] = .spawn(.pib, home.add(v(0.5, 0, 0)));
        g.foes[other].state = .stunned;
        g.foes[other].timer = 1;
        g.update(.{}, y.area);
        try std.testing.expectEqual(home, g.foes[i].pos);
        try expect(calc.distXZ(home, g.foes[other].pos) > 1);
    }
}

test "Toad tracks a crossing hero with both tongues then commits and recoils without a second hit" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = y.begin(.lash, 3.9);
    try expect(toad.snap * f.attack().tell >= fixture.min_tell);
    while (f.attackProgress() < toad.snap) {
        g.pos.x += 4 * sim_time.tick;
        g.advanceFoe(f, y.area);
    }
    try expect(calc.dotXZ(f.face, calc.dirXZ(f.pos, g.pos)) > 0.999);
    const direction = f.face;
    const ready = f.toadPose(false);
    f.setWindupProgress(0.92);
    const extended = f.toadPose(false);
    const trails = @import("swipe_trail.zig").foeEdges(.great_twinned_toad, f, null, 0, y.area);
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
    try expect(g.traveler.hp == hero.max_hp - f.attack().damage);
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
    try expect(g.traveler.hp == hero.max_hp);
}

test "Toad double blinks on the same beat in both phases, then keeps the second phase tongues live" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = y.begin(.lash, 4);
    for ([_]bool{ false, true }) |enraged| {
        if (enraged) f.hp = f.max_hp / 2;
        f.windUp(foes.toadIndex(.lash));
        for ([_]f32{ 0.15, 0.31, 0.46, 0.68 }, [_]f32{ 1, 0, 1, 0 }) |beat, closed| {
            f.setWindupProgress(beat * toad.lash_time / f.attack().tell);
            const action = f.toadPose(false).action.?;
            try expect(action.blink == closed and action.stretch == 0);
        }
    }
    try expect(f.attack().damage == foes.toad_blows.get(.lash).damage);
    f.lash_aim = .{ .distance = 4, .offsets = .{ v(0.4, 0, 0), v(-0.4, 0, 0) } };
    f.setWindupProgress(toad.lash_time / f.attack().tell);
    g.pos = v(3, 0, 3.5);
    for (0..sim_time.ticksOf(0.17)) |_| g.advanceFoe(f, y.area);
    try expect(g.traveler.hp == hero.max_hp and f.state == .windup);
    try expect(f.face.x > 0.08 and f.face.x < 0.16);
    try expect(f.lash_aim.?.distance > 4.1 and f.lash_aim.?.distance < 4.3);
    const moving = f.toadPose(false);
    var still = moving;
    still.action.?.wriggle = 0;
    for ([_]bool{ true, false }) |paired| {
        try expect(moving.tongue(paired).tip().distance(still.tongue(paired).tip()) > 0.1);
    }
    g.pos = moving.tongue(true).tip();
    g.pos.y = 0;
    g.advanceFoe(f, y.area);
    try expect(g.traveler.hp == hero.max_hp - toad.wriggle_damage);
    while (f.state == .windup) {
        g.feel.flash = 0;
        g.pos = f.toadPose(false).tongue(false).tip();
        g.pos.y = 0;
        g.advanceFoe(f, y.area);
    }
    try expect(g.traveler.hp == hero.max_hp - toad.wriggle_damage);
}

test "Toad second phase snap still hits hard and prevents a second hit from the wriggle" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = y.begin(.lash, 4);
    f.hp = f.max_hp / 2;
    f.windUp(foes.toadIndex(.lash));
    f.lash_aim = .{ .distance = 4, .offsets = .{ calc.zero, calc.zero } };
    while (f.timer > toad.lash_hold) g.advanceFoe(f, y.area);
    try expect(g.traveler.hp == hero.max_hp - foes.toad_blows.get(.lash).damage);
    while (f.state == .windup) {
        g.feel.flash = 0;
        g.advanceFoe(f, y.area);
    }
    try expect(g.traveler.hp == hero.max_hp - foes.toad_blows.get(.lash).damage);
}

test "Toad wriggle can catch a stationary hero between the tips but cannot turn back on a flanker" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    for ([_]bool{ false, true }) |behind| {
        const f = y.begin(.lash, 4);
        f.hp = f.max_hp / 2;
        f.windUp(foes.toadIndex(.lash));
        f.lash_aim = .{ .distance = 4, .offsets = .{ v(0.8, 0, 0), v(-0.8, 0, 0) } };
        f.setWindupProgress(toad.snap * toad.lash_time / f.attack().tell);
        while (f.timer > toad.lash_hold) y.g.advanceFoe(f, y.area);
        try expect(y.g.traveler.hp == hero.max_hp);
        if (behind) y.g.pos = v(1, 0, -3);
        y.finish();
        try expect(f.face.z > 0.999 and y.g.traveler.hp == @as(u16, if (behind) hero.max_hp else hero.max_hp - toad.wriggle_damage));
    }
}

test "Toad takes a sword slash at his outer body without expanding his solid footprint" {
    for ([_]f32{ 3.1, 3.5 }) |distance| {
        var y: Yard = undefined;
        try y.open();
        defer y.close();
        const g = &y.g;
        const f = y.begin(.lash, distance);
        f.state = .idle;
        try expect(f.meleeContacts().radius > f.contacts().radius and f.contacts().radius == f.girth());
        g.update(.{ .attack = true, .aim = g.face }, y.area);
        fixture.advance(g, 35, .{}, y.area);
        try expect((f.hp < f.max_hp) == (distance == 3.1));
    }
}

test "Toad catches a roll at launch but a roll near the peak escapes the dive" {
    for ([_]f32{ 0.74, 0.53, 0.11 }) |lead| {
        var y: Yard = undefined;
        try y.open();
        defer y.close();
        const g = &y.g;
        const f = y.begin(.slam, 6.3);
        g.target = .{ .foe = 0 };
        for (0..sim_time.ticksOf(f.attack().tell)) |_| {
            if (f.timer <= lead) break;
            g.update(.{}, y.area);
        }
        try expect(f.pos.y > 0 and f.state == .windup and g.lockedFoe() == 0);
        if (lead <= 0.53) try expect(f.pos.y > 2 and g.lockElevation() > 0.2);
        const at = f.pos;
        g.update(.{ .roll = true, .move = v(1, 0, 0) }, y.area);
        try expect(g.current.action == .roll);
        for (0..sim_time.ticksOf(lead) + 1) |_| g.update(.{}, y.area);
        try expect(f.state == .recover and f.pos.y == 0 and g.feel.ground_jolt != null);
        if (lead > 0.6) {
            try expect(f.pos.x > 2 and g.traveler.hp < hero.max_hp);
        } else if (lead > 0.4) {
            try expect(f.pos.x < 1.2 and g.traveler.hp == hero.max_hp);
        } else {
            try expect(calc.distXZ(at, f.pos) < 0.5 and g.traveler.hp == hero.max_hp);
        }
    }
}

test "Toad commits to a landing point before the peak and picks a fresh one next leap" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const f = y.begin(.slam, 6);
    const g = &y.g;
    while (f.attackProgress() < 0.68) g.advanceFoe(f, y.area);
    const target = g.pos;
    g.pos.x += 3;
    y.finish();
    try expect(calc.distXZ(f.pos, target) < 0.05 and g.traveler.hp == hero.max_hp);
    f.windUp(@import("foe.zig").toadIndex(.slam));
    y.finish();
    try expect(calc.distXZ(f.pos, g.pos) < 0.05 and g.traveler.hp < hero.max_hp);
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
        try expect((g.traveler.hp == hero.max_hp) == (move == .lash));
        _ = y.begin(move, 3);
        fixture.holdParry(g);
        y.finish();
        try expect(f.state.disrupted() == (move == .lash));
        try std.testing.expectEqual(calc.zero, f.velocity);
        try expect(f.recharge[f.blow] > 0);
        _ = y.begin(move, 3);
        while (f.state == .windup) {
            g.feel.flash = 0;
            g.advanceFoe(f, y.area);
        }
        try expect(g.traveler.hp == hero.max_hp - f.attack().damage);
    }
}

test "Toad reach follows the posed tongue and landing from all sides, including close range" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    for (0..fixture.compass_points) |i| {
        const dir = calc.heading(fixture.compassAngle(i), 0);
        for ([_]toad.Move{ .lash, .slam, .second_slam, .topple }) |move| {
            for ([_]f32{ -0.1, 0.1 }) |margin| {
                const f = y.begin(move, 4);
                f.face = dir;
                var point = dir.scale(f.attack().reach);
                if (move == .lash) {
                    f.setWindupProgress(toad.snap);
                    var pose = f.toadPose(false);
                    pose.action = .attack(.lash, 1, 0);
                    const tongue = pose.tongue(true);
                    point = calc.offsetXZ(tongue.tip(), dir, tongue.tip_radius);
                } else if (move == .topple) {
                    f.face = dir.negate();
                    point = calc.offsetXZ(point, dir, toad.topple_step);
                } else {
                    f.setWindupProgress(toad.dive);
                    f.pos.y = toad.leapHeight(toad.dive);
                }
                y.g.pos = calc.offsetXZ(point, dir, arena.actor_radius + margin);
                y.g.pos.y = 0;
                y.finish();
                try expect((y.g.traveler.hp < hero.max_hp) == (margin < 0));
            }
        }
        const f = y.begin(.lash, 4);
        f.face = dir;
        f.lash_aim = .{ .distance = 4, .offsets = .{ v(0, 0, -0.5), v(0, 0, -1.2) } };
        y.g.pos = dir.scale(f.girth() + arena.actor_radius);
        y.finish();
        try expect(y.g.traveler.hp < hero.max_hp);
        const pose = f.toadPose(false);
        for (toad.head_order) |paired| {
            const tip = pose.tongue(paired).tip();
            const extension = calc.dotXZ(dir, tip.subtract(pose.mouthPoint(paired)));
            try std.testing.expectApproxEqAbs(toad.min_lash_extension * f.toad_build.size, extension, 0.001);
        }
    }
}

test "Toad saves his lash for mid range, waiting for a swat up close" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const f = y.begin(.lash, 1.9);
    f.state = .chase;
    try expect(ai.choose(f, v(0, 0, 3.4), 3.4, y.area) == foes.toadIndex(.lash));
    try expect(ai.choose(f, v(0, 0, 6), 6, y.area) == foes.toadIndex(.slam));
    for (0..sim_time.ticksOf(0.4)) |_| y.g.advanceFoe(f, y.area);
    try expect(f.state == .chase and f.stride == 0);
    for (0..sim_time.ticksOf(0.2)) |_| y.g.advanceFoe(f, y.area);
    try expect(f.state == .windup and f.toadMove() == .slaps);
    f.recharge[foes.toadIndex(.slaps)] = 1;
    try expect(ai.choose(f, y.g.pos, 1.9, y.area) != foes.toadIndex(.lash));
}

test "Toad needs sustained exposure in front before three distinct, parryable slaps" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = y.begin(.lash, 1.85);
    f.finishWindup();
    for (0..sim_time.ticksOf(0.4)) |_| g.advanceFoe(f, y.area);
    try expect(ai.choose(f, g.pos, 1.85, y.area) != foes.toadIndex(.slaps));
    ai.watchFront(f, v(2, 0, 0), y.area);
    try expect(f.front_time == 0);
    _ = y.begin(.lash, 1.85);
    f.finishWindup();
    while (f.state == .recover) g.advanceFoe(f, y.area);
    g.advanceFoe(f, y.area);
    try expect(f.state == .windup and f.toadMove() == .slaps);
    for ([_]f32{ 1.52, 1.85, 2.35 }) |distance| {
        _ = y.begin(.slaps, distance);
        while (f.state == .windup) {
            g.feel.flash = 0;
            g.advanceFoe(f, y.area);
        }
        try std.testing.expectEqual(hero.max_hp - 3 * f.attack().damage, g.traveler.hp);
    }
    _ = y.begin(.slaps, -1.85);
    y.finish();
    try expect(g.traveler.hp == hero.max_hp);
    _ = y.begin(.slaps, 1.85);
    fixture.holdParry(g);
    y.finish();
    try expect(f.state.disrupted() and g.traveler.hp == hero.max_hp);
}

test "Toad takes quick alternating steps while turning in place and settles when aligned" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    for ([_]f32{ -1, 1 }) |side| {
        const f = y.begin(.lash, -4);
        f.state = .chase;
        y.g.pos.x = side * 3;
        const start = f.pos;
        var high: f32 = 0;
        var low: f32 = 0;
        for (0..sim_time.ticksOf(0.3)) |_| {
            y.g.advanceFoe(f, y.area);
            const a = f.toadPose(false).action.?;
            high = @max(high, a.step_lift);
            low = @min(low, a.step_lift);
            try expect(a.bounce == 0 and f.pos.distance(start) < 0.001);
        }
        try expect(high > 0.9 and low < -0.9);
        try std.testing.expectApproxEqAbs(@as(f32, 0.93), side * calc.yawOf(f.face), 0.03);
        y.g.pos = calc.offsetXZ(f.pos, f.face, 1.8);
        for (0..sim_time.ticksOf(0.1)) |_| y.g.advanceFoe(f, y.area);
        const planted = f.toadPose(false).action.?;
        try expect(f.state == .chase and f.stride == 0 and planted.step_lift == 0 and planted.step_yaw == 0);
    }
}

test "Toad turns gradually at range and falls backward on a close pursuer before struggling upright" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = y.begin(.lash, -5);
    f.state = .chase;
    g.advanceFoe(f, y.area);
    try expect(f.state == .chase and @abs(f.face.x) > 0 and @abs(f.face.x) < 0.03);
    _ = y.begin(.lash, -3);
    f.state = .chase;
    g.advanceFoe(f, y.area);
    try expect(f.state == .windup and f.toadMove() == .topple);
    try expect(f.timer <= 0.65 and f.attack().reach >= 1.8);
    y.finish();
    try std.testing.expectApproxEqAbs(-toad.topple_step, f.pos.z, 0.01);
    try expect(g.traveler.hp == hero.max_hp - f.attack().damage and f.landing());
    for (0..sim_time.ticksOf(1.2)) |_| g.advanceFoe(f, y.area);
    try expect(f.state == .recover and f.toadPose(false).action.?.tipping > std.math.pi / 2.0);
    while (f.state == .recover) g.advanceFoe(f, y.area);
    try expect(f.face.z < -0.99);
    _ = y.begin(.topple, 1.7);
    y.finish();
    try expect(g.traveler.hp == hero.max_hp);
}

test "a Toad stunned while he struggles upright keeps the way he is drawn facing" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    for ([_]f32{ 0.3, 0.95 }) |progress| {
        const f = y.begin(.topple, -3);
        y.finish();
        while (f.recoverProgress() < progress) y.g.advanceFoe(f, y.area);
        const before = f.toadPose(false);
        const drawn = before.face.scale(@cos(before.action.?.rolling));
        f.daze(f.stunThreshold());
        try expect(f.state == .stunned and f.face.dotProduct(drawn) > 0);
    }
}

test "Toad kicks once per fall on either flank, leaving both ends safe and sparing the landing victim" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    for ([_]V{ v(1.8, 0, 0.12), v(-1.8, 0, 0.12), v(0, 0, 1.6), v(0, 0, -1.6) }) |offset| {
        const f = y.begin(.topple, 4);
        y.finish();
        g.pos = f.pos.add(offset);
        while (f.state == .recover) {
            g.feel.flash = 0;
            g.advanceFoe(f, y.area);
            if (f.recoverProgress() < toad.Thrash.beats[0].peak) try expect(g.traveler.hp == hero.max_hp);
            if (f.landed) g.pos.x = -1.8;
        }
        try expect(g.traveler.hp == @as(u16, if (offset.x == 0) hero.max_hp else hero.max_hp - toad.Thrash.damage));
    }
    for ([_]bool{ false, true }) |crushed| {
        const f = y.begin(.topple, if (crushed) -2 else 4);
        y.finish();
        g.pos = f.pos.add(v(1.8, 0, 0.12));
        g.face = calc.dirXZ(g.pos, f.pos);
        g.guard = !crushed;
        g.feel.flash = 0;
        while (f.state == .recover) g.advanceFoe(f, y.area);
        try expect(g.traveler.hp == @as(u16, if (crushed) hero.max_hp - foes.toad_blows.get(.topple).damage else hero.max_hp));
        if (!crushed) try expect(g.traveler.stamina < hero.max_stamina);
    }
}

test "Toad hands and feet sweep the outer flanks only while the toad is belly up" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    for (toad.Thrash.beats) |beat| {
        for ([_]f32{ -0.95, 1.3 }) |z| {
            for ([_]f32{ 3.85, 4.4 }) |distance| {
                const f = y.begin(.topple, 4);
                y.finish();
                g.pos = f.pos.add(v(beat.side * distance, 0, z));
                f.setRecoverProgress(beat.peak);
                try expect(f.toadPose(false).action.?.splay == 1);
                try expect(g.traveler.hp == hero.max_hp);
                while (f.recoverProgress() < beat.end()) g.advanceFoe(f, y.area);
                try std.testing.expectEqual(@as(u16, if (distance < 4) hero.max_hp - toad.Thrash.damage else hero.max_hp), g.traveler.hp);
            }
        }
    }
    const f = y.begin(.topple, 4);
    y.finish();
    g.pos = f.pos.add(v(1.82, 0, 0));
    f.setRecoverProgress(0.59);
    while (f.state == .recover) g.advanceFoe(f, y.area);
    try expect(g.traveler.hp == hero.max_hp);
}

test "Toad flies at half health track the hero, leave a flanking opening and kill through a held guard" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = y.begin(.flies, 5.8);
    f.hp = f.max_hp / 2 + 1;
    try expect(ai.choose(f, g.pos, 5.8, y.area) != foes.toadIndex(.flies));
    f.hp = f.max_hp / 2;
    try expect(ai.choose(f, g.pos, 5.8, y.area) == foes.toadIndex(.flies));
    while (f.attackProgress() < 0.43) g.advanceFoe(f, y.area);
    const wounded = g.traveler.hp;
    try expect(wounded < hero.max_hp and wounded > 0 and g.feel.flash == 0);
    g.pos = v(3, 0, 2);
    const aimed = f.face;
    var ticks: f32 = 0;
    while (f.attackProgress() < 0.6) : (ticks += 1) g.advanceFoe(f, y.area);
    const tracked = f.face;
    try std.testing.expectApproxEqAbs(toad.Swarm.turn_rate * sim_time.tick * ticks, @abs(calc.angleXZ(aimed, tracked)), 0.001);
    try expect(tracked.x > 0 and toad.Swarm.turn_rate * toad.Swarm.full_range < @import("hero_motion.zig").walk_speed);
    g.pos = v(0, 0, -1.6);
    y.finish();
    try expect(f.face.distance(tracked) < 0.001 and g.traveler.hp == wounded);
    _ = y.begin(.flies, 5.8);
    g.traveler.stats.vitality += 10;
    g.traveler.hp = g.traveler.stats.maxHp();
    g.guard = true;
    while (f.state == .windup and g.traveler.hp > 0) g.advanceFoe(f, y.area);
    try expect(g.traveler.hp == 0);
}

test "Toad fly cone catches both wider edges and stops turning as the stream thins" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    for ([_]f32{ -1, 1 }) |side| {
        const f = y.begin(.flies, 8);
        f.setWindupProgress(0.5 - sim_time.tick * 0.5 / f.attack().tell);
        g.pos.x = side * 2.12;
        g.advanceFoe(f, y.area);
        try expect(g.traveler.hp == hero.max_hp - foes.toad_blows.get(.flies).damage);
        g.pos.x = side * 3.2;
        f.setWindupProgress(toad.Swarm.fade_start);
        const facing = f.face;
        y.finish();
        try expect(g.traveler.hp == hero.max_hp - foes.toad_blows.get(.flies).damage and f.face.distance(facing) < 0.001);
    }
}

test "Toad fly damage falls with the visible swarm at distance and at the end of the breath" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const full: f32 = @floatFromInt(foes.toad_blows.get(.flies).damage);
    const Sample = struct { distance: f32, pulse: f32, share: f32 };
    for ([_]Sample{
        .{ .distance = 8, .pulse = 14, .share = 1 },
        .{ .distance = 9.8, .pulse = 14, .share = 0.5 },
        .{ .distance = 10.8, .pulse = 14, .share = 0 },
        .{ .distance = 5.7, .pulse = 24, .share = 0.36 },
        .{ .distance = 5.7, .pulse = 25, .share = 0 },
    }) |sample| {
        const f = y.begin(.flies, sample.distance);
        f.setWindupProgress(sample.pulse / toad.Swarm.pulses - sim_time.tick * 0.5 / f.attack().tell);
        g.advanceFoe(f, y.area);
        const density = toad.Swarm.density(f.attackProgress(), sample.distance);
        try expect(density > 0 and (density <= 0.2) == (sample.share == 0));
        try std.testing.expectApproxEqAbs(sample.share * full, @as(f32, @floatFromInt(hero.max_hp - g.traveler.hp)), 0.01 * full);
    }
    try expect(toad.Swarm.density(1, 8) == 0);
    try expect(toad.Swarm.density(0.5, toad.Swarm.range) == 0);
}

test "Toad catches his breath after the last flies and stays open to attack" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = y.begin(.flies, 10.9);
    f.hp = 50;
    try expect(f.attack().tell > 4 and f.attack().tell * toad.Swarm.release < 0.8);
    y.finish();
    try expect(g.traveler.hp == hero.max_hp and f.state == .recover);
    const tired = f.toadPose(false).action.?;
    try expect(tired.squat < 0.7 and tired.sleep > 0.6);
    g.pos = v(0, 0, -1.75);
    g.landWeaponHit(0, hero.light_strike.hit, 2, f.ownBody(), v(0, 0, 1), .hit, y.area);
    try expect(f.hp == 48);
    for (0..sim_time.ticksOf(1.8)) |_| g.advanceFoe(f, y.area);
    try expect(f.state == .recover and f.face.z > 0.99 and g.traveler.hp == hero.max_hp);
    while (f.state == .recover) g.advanceFoe(f, y.area);
    try expect(f.state == .chase and f.toadPose(false).action.?.squat == 1);
}

test "Toad second leap resets aim, strikes faster and lighter, and catches an early roll" {
    for ([_]f32{ 0.53, 0.11 }) |lead| {
        var y: Yard = undefined;
        try y.open();
        defer y.close();
        const g = &y.g;
        const f = y.begin(.slam, 6);
        try expect(!f.double_slam);
        f.hp = 50;
        f.windUp(foes.toadIndex(.slam));
        const first = f.attack();
        y.finish();
        try expect(g.traveler.hp == hero.max_hp - first.damage and f.timer <= 0.2);
        g.pos = v(0, 0, 2);
        g.feel.flash = 0;
        g.current = .{};
        while (f.state == .recover) g.advanceFoe(f, y.area);
        try expect(f.state == .windup and f.toadMove() == .second_slam and f.slam_target == null);
        try expect(first.recover + f.attack().tell < 1 and f.attack().damage < first.damage);
        try expect(f.attack().reach > first.reach);
        while (f.timer > lead) g.update(.{}, y.area);
        g.update(.{ .roll = true, .move = v(1, 0, 0) }, y.area);
        try expect(g.current.action == .roll);
        for (0..sim_time.ticksOf(lead) + 1) |_| g.update(.{}, y.area);
        try expect(f.state == .recover and !f.double_slam and f.pos.z < 3);
        try expect((g.traveler.hp < hero.max_hp - first.damage) == (lead > 0.4));
    }
}

test "Toad keeps partial stun buildup and bleeds outward without being moved" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    const g = &y.g;
    const f = &g.foes[0];
    f.daze(0.5 * f.stunThreshold());
    for (0..sim_time.ticksOf(foes.pressure_time + 1)) |_| f.settleStun();
    try std.testing.expectApproxEqAbs(0.5 - f.tune().stun_drain, f.stunLevel(), 0.002);
    g.pos = v(0, 0, 1.75);
    g.landWeaponHit(0, hero.heavy_strike.hit, 3, f.ownBody(), v(0, 0, -1), .heavy_hit, y.area);
    try expect(g.feel.shake > 0.56 and f.velocity.z == 0);
    var drops: usize = 0;
    for (g.fx.particles) |p| {
        if (p.life == 0) continue;
        try expect(p.kind != .blood and p.kind != .bleed);
        if (p.kind != .toad_bleed) continue;
        try expect(p.pos.z >= f.girth() and p.velocity.z > 0);
        drops += 1;
    }
    try std.testing.expectEqual(3 * @import("fx.zig").Effects.spurt_drops, drops);
    try expect(g.fx.stains[0].fluid == .toad_blood);
    f.flash *= 0.8;
    try expect(f.toadPose(false).action.?.squat < 0.9);
}

test "Toad cannot strike through cover" {
    var y: Yard = undefined;
    try y.open();
    defer y.close();
    _ = try y.map.add(.{ .kind = .wall, .x = 0, .z = 2, .shape = .{ .w = 4, .d = 0.6, .top = 3 } });
    try y.area.load(&y.map);
    for (std.enums.values(toad.Move)) |move| {
        const f = y.begin(move, 4);
        try expect(ai.choose(f, y.g.pos, 4, y.area) == null);
        y.finish();
        try expect(y.g.traveler.hp == hero.max_hp and f.pos.z < 2);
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
        const f = y.begin(.lash, 4.8);
        f.toad_recipe.tongues = .extended;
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
        if (y.g.traveler.hp < hero.max_hp) hits += 1;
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
    for (0..sim_time.ticksOf(2)) |_| {
        const planted = f.toadPose(false).action.?.bounce == 0;
        const at = f.pos;
        y.g.advanceFoe(f, y.area);
        const action = f.toadPose(false).action.?;
        high = @max(high, action.bounce);
        const step = calc.distXZ(at, f.pos);
        if (planted and action.bounce == 0) try expect(step == 0);
        peak = @max(peak, step / sim_time.tick);
        if (f.state == .windup) break;
    }
    try expect(f.state == .windup and f.stride == 0 and high > 0.5 and peak > 2 * f.tune().speed);
}

test "Toad sits above both shallows without lifting his collision or shortening his leap" {
    const terrain = arena.terrain;
    var map = try map_bundle.loadBundled(map_bundle.toad_fixture);
    defer map.deinit();
    var cells = terrain.Window.around(0, 0, 3, 3).cells();
    while (cells.next()) |c| {
        const kind: terrain.WaterKind = if (terrain.center(c)[0] < 0) .clear else .murkwater;
        map.terrain.water.put(c, kind.storeShallow());
    }
    const area = try fixture.loadedArena(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const f = &g.foes[0];
    var mesh = @import("paper.zig").Mesh{};
    defer mesh.deinit();
    for ([_]f32{ -0.25, 0.25, 2.95 }) |x| {
        const bed = area.walkingPoint(v(x, 0, 0));
        try expect(bed.y == -terrain.shallow_depth);
        for ([_]f32{ 0.28, 0.65, 0.96, 1 }) |t| {
            f.windUp(foes.toadIndex(.slam));
            f.setWindupProgress(t);
            const height = toad.leapHeight(t);
            f.pos = bed.add(v(0, height, 0));
            var actors = @import("art.zig").Actors.init(&g, area);
            defer actors.deinit();
            const pose = actors.foes[0].?.pose.great_twinned_toad;
            try std.testing.expectApproxEqAbs(height, pose.pos.y, 0.0001);
            try std.testing.expectApproxEqAbs(height + bed.y, f.pos.y, 0.0001);
            toad.dress(pose, false, &mesh);
            for (mesh.vertices.items) |vertex| try expect(vertex.p.y >= -0.0001);
        }
    }
}

test "Toad motion keeps toes out of the ground and every vertex within sight bounds" {
    const paper = @import("paper.zig");
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var worst: f32 = 0;
    for (0..101) |i| {
        const t = @as(f32, @floatFromInt(i)) / 100;
        var turning = toad.Action{};
        (toad.Scuttle{ .phase = @mod(2 * t, 2), .rate = toad.Scuttle.turn_rate }).apply(&turning);
        for ([_]toad.Action{
            .hop(t),               .attack(.lash, t, 0),   .attack(.lash, 1, t),
            .attack(.slam, t, 0),  .attack(.slam, 1, t),   .attack(.slaps, t, 0),
            .attack(.slaps, 1, t), .attack(.topple, t, 0), .attack(.topple, 1, t),
            .attack(.flies, t, 0), .attack(.flies, 1, t),  .attack(.lash, 1 + t * toad.lash_hold / toad.lash_time, 0),
            turning,
        }, 0..) |action, index| {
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
