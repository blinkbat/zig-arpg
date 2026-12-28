const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const figure_pose = @import("figure_pose.zig");
const fixture = @import("game_fixture.zig");
const foes = @import("foe.zig");
const ai = @import("foe_ai.zig");
const game = @import("game.zig");
const game_foes = @import("game_foes.zig");
const hero = @import("hero_action.zig");
const hero_model = @import("hero.zig");
const map_format = @import("map_format.zig");
const paper = @import("paper.zig");
const scavenger = @import("quayside_scavenger.zig");
const terrain = @import("terrain.zig");
const time = @import("sim_time.zig");
const world = @import("world.zig");

const Foe = foes.Foe;
const Move = scavenger.Move;
const Pose = scavenger.Pose;
const V = @import("raylib").Vector3;
const v = V.init;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const tick = time.tick;
const ticksOf = time.ticksOf;

const Yard = struct {
    area: *arena.Arena,
    g: game.Game,

    fn open() !Yard {
        return .on(try arena.testArena(), 1.6);
    }

    fn split(width: f32, distance: f32) !Yard {
        var map = world.World{};
        defer map.deinit();
        for (map.terrain.levels, 0..) |_, c| {
            if (@abs(terrain.center(c)[1] + distance / 2) < width / 2) map.terrain.levels[c] = -3;
        }
        return .on(try arena.Arena.playable(&map, null), distance);
    }

    fn on(area: *arena.Arena, distance: f32) Yard {
        var y = Yard{ .area = area, .g = fixture.loneFoe(.quayside_scavenger, distance, area) };
        y.g.traveler.tips.skipPausing();
        y.bird().state = .chase;
        y.bird().face = v(0, 0, 1);
        return y;
    }

    fn close(y: *Yard) void {
        y.g.deinit();
        y.area.destroy();
    }

    fn bird(y: *Yard) *Foe {
        return &y.g.foes[0];
    }

    fn lost(y: *const Yard) u32 {
        return @as(u32, hero.max_hp) - y.g.traveler.hp;
    }

    fn swing(y: *Yard, move: Move) u32 {
        const f = y.bird();
        f.recharge = @splat(60);
        f.windUpMove(Move, move);
        while (f.state == .windup) y.g.update(.{}, y.area);
        return y.lost();
    }

    fn standsOnGround(y: *Yard) !void {
        const at = y.bird().pos;
        try expect(y.area.fitsAt(at, y.bird().girth()));
        try std.testing.expectApproxEqAbs(y.area.walkingPoint(at).y, at.y, 0.01);
        try std.testing.expectApproxEqAbs(@as(f32, 0), at.y, 0.01);
        try expectEqual(@as(f32, 0), y.bird().hop_height);
    }
};

fn posed(state: foes.FoeState, move: Move, t: f32) Foe {
    var f = Foe.spawn(.quayside_scavenger, v(1, 0, 2));
    f.blow = @intFromEnum(move);
    f.state = state;
    f.pace = 1;
    f.stride = std.math.tau * t;
    if (state == .recover) f.setRecoverProgress(t) else f.setWindupProgress(t);
    return f;
}

fn fits(f: *const Foe, pose: Pose, faces: *?usize, mesh: *paper.Mesh) !void {
    scavenger.dress(pose, false, mesh);
    const count = mesh.vertices.items.len;
    try expect(!mesh.out_of_memory and count / 3 <= 1000);
    try expectEqual(faces.* orelse count, count);
    faces.* = count;
    const box = pose.bounds();
    var lowest: f32 = 9;
    for (mesh.vertices.items) |vertex| {
        try expect(std.math.isFinite(vertex.p.x + vertex.p.y + vertex.p.z));
        try expect(box.contains(vertex.p));
        lowest = @min(lowest, vertex.p.y);
    }
    try expect(lowest > -0.03);
    if (f.flight == null) try expect(lowest < 0.06);
}

test "a scavenger's mesh keeps its faces, its bounds and the ground through every motion" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var faces: ?usize = null;
    for ([_]foes.FoeState{ .idle, .chase, .windup, .recover, .stagger, .stunned }) |state| for (std.enums.values(Move)) |move| for (0..11) |i| {
        const f = posed(state, move, 0.1 * calc.number(i));
        try fits(&f, Pose.of(&f, 0.7 * calc.number(i)), &faces, &mesh);
    };
    for (0..21) |i| {
        const t = 0.05 * calc.number(i);
        var f = posed(.recover, .swallow, t);
        f.landed = t < scavenger.hold.let_go;
        const held = f.pos.add(f.face.scale(scavenger.hold.at(t).distance.?));
        try fits(&f, Pose.of(&f, 0).around(held), &faces, &mesh);
        f = Foe.spawn(.quayside_scavenger, v(1, 0, 2));
        f.hp = 0;
        f.slain = scavenger.corpse_hold * t;
        try fits(&f, Pose.of(&f, 0), &faces, &mesh);
    }
}

test "a scavenger's feet clear the ground whenever it takes off, flies and lands" {
    var y = try Yard.open();
    defer y.close();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ 2, 8 }) |span| {
        const f = y.bird();
        f.* = .spawn(.quayside_scavenger, v(1, 0, -4));
        f.state = .chase;
        f.flight = scavenger.Flight.between(f.pos, f.pos.add(v(0, 0, span)), f.girth(), y.area).?;
        var faces: ?usize = null;
        var i: usize = 0;
        while (f.flight != null) : (i += 1) {
            _ = scavenger.advanceFlight(f, y.area, &y.g.fx);
            if (i % 6 == 0) try fits(f, Pose.of(f, 0), &faces, &mesh);
        }
        try y.standsOnGround();
    }
}

test "a walking scavenger plants its feet and holds its head still between thrusts" {
    var f = Foe.spawn(.quayside_scavenger, calc.zero);
    f.state = .chase;
    f.idle_weight = 0;
    f.pace = 1;
    var spot: [2]?V = .{ null, null };
    var steps: usize = 0;
    var still: usize = 0;
    var last = Pose.of(&f, 0).billLine()[0];
    const ticks = ticksOf(4);
    for (0..ticks) |_| {
        f.pos.z += scavenger.speed * tick;
        f.stride += scavenger.cadence * tick;
        const pose = Pose.of(&f, 0);
        for (pose.rig().feet, &spot) |foot, *held| {
            const at = pose.frame().nested(foot).point(v(0, -scavenger.sole, 0));
            if (at.y > 0.004) {
                held.* = null;
                continue;
            }
            if (held.*) |planted| try expect(calc.distXZ(planted, at) < 0.03) else {
                held.* = at;
                steps += 1;
            }
        }
        const head = pose.billLine()[0];
        still += @intFromBool(@abs(head.z - last.z) < 0.25 * scavenger.speed * tick);
        last = head;
    }
    try expect(steps >= 6);
    try expect(still > ticks / 2);
}

test "each peck and sweep lands once in reach and misses a hero out of reach" {
    for ([_]Move{ .peck, .swipe_left, .swipe_right }) |move| {
        for ([_]f32{ 1.1, 1.8, 2.3 }) |distance| {
            var y = try Yard.open();
            defer y.close();
            y.bird().pos.z = -distance;
            const blow = y.bird().blowFor(Move, move);
            try expectEqual(@as(u32, blow.damage), y.swing(move));
        }
        var y = try Yard.open();
        defer y.close();
        y.bird().pos.z = -(y.bird().blowFor(Move, move).reach + 0.9);
        try expectEqual(0, y.swing(move));
    }
}

test "a scavenger can open with a swallow at peck range and follows a peck with a ready grab" {
    var y = try Yard.open();
    defer y.close();
    const f = y.bird();
    const range = f.blowFor(Move, .peck).trigger;
    f.pos.z = -range;
    const opening = ai.readyBlows(f, y.g.pos, range, y.area);
    try expect(std.mem.indexOfScalar(u8, opening.constSlice(), scavenger.hold.blow) != null);
    f.pos.z = -1.6;
    f.windUpMove(Move, .peck);
    for (0..ticksOf(2)) |_| {
        y.g.update(.{}, y.area);
        if (f.state == .windup and f.using(Move, .swallow)) break;
    } else return error.ExpectedSwallow;
    try expect(!f.ready(Move, .peck));
    while (f.state == .windup) y.g.update(.{}, y.area);
    try expect(y.g.grabber() == f);
    try expect(!f.ready(Move, .swallow));
}

test "a scavenger can still sweep after a peck while its swallow recharges" {
    var y = try Yard.open();
    defer y.close();
    const f = y.bird();
    f.wait(Move, .peck).* = 0.1;
    f.wait(Move, .swallow).* = 1;
    y.g.update(.{}, y.area);
    try expect(f.state == .windup);
    try expect(f.using(Move, .swipe_left) or f.using(Move, .swipe_right));
}

test "a swallow tracks until the lunge and misses a hero who sidesteps after commitment" {
    var y = try Yard.open();
    defer y.close();
    const f = y.bird();
    f.windUpMove(Move, .swallow);
    const commit = Move.swallow.commit();
    f.setWindupProgress(commit - 0.07);
    y.g.pos.x = 0.46;
    while (f.attackProgress() < commit) y.g.update(.{}, y.area);
    const locked = f.face;
    try expect(locked.x > 0.2);
    y.g.pos.x = -0.8;
    while (f.state == .windup) y.g.update(.{}, y.area);
    try expectEqual(locked, f.face);
    try expect(y.g.grabber() == null);
}

test "a swallowed hero takes each gulp, then is set down on the ground while the scavenger still recovers" {
    var y = try Yard.open();
    defer y.close();
    const f = y.bird();
    try expectEqual(0, y.swing(.swallow));
    try expect(y.g.grabber() == f);
    const gulp = f.attack().damage;
    var last_gulp: usize = 0;
    var held: usize = 0;
    var taken: u32 = 0;
    var highest: f32 = 0;
    while (y.g.grabber() != null) : (held += 1) {
        highest = @max(highest, y.g.squeezed().lift);
        y.g.update(.{ .move = v(1, 0, 0), .roll = true }, y.area);
        if (y.lost() == taken) continue;
        try expectEqual(taken + gulp, y.lost());
        taken = y.lost();
        last_gulp = held;
    }
    try expectEqual(@as(u32, gulp) * scavenger.hold.crushes.len, taken);
    try expect(highest > 1.5);
    try expect(held > ticksOf(2) and held - last_gulp > ticksOf(0.5));
    try expect(f.state == .recover and f.timer > 0.4);
    try expect(calc.distXZ(y.g.pos, f.pos) > f.girth() + arena.actor_radius);
    try expect(y.g.velocity.length() < 0.5);
    try std.testing.expectApproxEqAbs(y.area.walkingPoint(y.g.pos).y, y.g.pos.y, 0.01);
}

test "a tossed hero comes down into the bill and nothing of him shows until he is set down" {
    var y = try Yard.open();
    defer y.close();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const f = y.bird();
    _ = y.swing(.swallow);
    var highest: f32 = 0;
    var hidden: usize = 0;
    while (y.g.grabber() != null) : (y.g.update(.{}, y.area)) {
        const t = f.recoverProgress();
        highest = @max(highest, y.g.squeezed().lift);
        if (t < scavenger.gone_by or t > scavenger.lowered_by) continue;
        hidden += 1;
        const pose = Pose.of(f, y.g.time).around(y.g.pos);
        const gullet = pose.frame().nested(pose.rig().head).point(scavenger.gullet);
        const rig = figure_pose.heroRig(&y.g, y.area);
        hero_model.dress(&rig, false, &mesh);
        for (mesh.vertices.items) |vertex| try expect(vertex.p.distance(gullet) < 0.12);
    }
    try expect(highest > scavenger.marks.bar);
    try expect(hidden > ticksOf(1));
}

test "a stagger, a kill or a lethal gulp ends the swallow, and a miss recovers sooner" {
    for (0..3) |ending| {
        var y = try Yard.open();
        defer y.close();
        const f = y.bird();
        _ = y.swing(.swallow);
        try expect(y.g.grabber() == f);
        switch (ending) {
            0 => f.staggerFromHit(f.max_hp),
            1 => f.hp = 0,
            2 => y.g.traveler.hp = 1,
            else => unreachable,
        }
        const before = y.g.traveler.hp;
        for (0..ticksOf(f.attack().recover * scavenger.hold.crushes[0]) + 2) |_| y.g.update(.{}, y.area);
        try expect(y.g.grabber() == null);
        try expectEqual(if (ending == 2) 0 else before, y.g.traveler.hp);
        try expectEqual(ending == 2, y.g.state == .dead);
        for (0..ticksOf(1.5)) |_| y.g.update(.{}, y.area);
        try std.testing.expectApproxEqAbs(y.area.walkingPoint(y.g.pos).y, y.g.pos.y, 0.01);
    }
    var y = try Yard.open();
    defer y.close();
    y.bird().pos.z = -4;
    _ = y.swing(.swallow);
    try expect(y.g.grabber() == null);
    try std.testing.expectApproxEqAbs(scavenger.hold.missed, y.bird().timer, 2 * tick);
}

test "a scavenger hops a narrow gap, flies a wide one and always comes down on the hero's ledge" {
    for ([_]struct { gap: f32, distance: f32, hops: bool }{
        .{ .gap = 1.5, .distance = 5, .hops = true },
        .{ .gap = 6, .distance = 9, .hops = false },
    }) |case| {
        var y = try Yard.split(case.gap, case.distance);
        defer y.close();
        const f = y.bird();
        var aloft: usize = 0;
        for (0..ticksOf(6)) |_| {
            y.g.traveler.hp = hero.max_hp;
            y.g.update(.{}, y.area);
            const flight = f.flight orelse {
                if (aloft > 0) break;
                continue;
            };
            try expectEqual(case.hops, flight.hops());
            aloft += @intFromBool(flight.airborne());
        }
        try expect(aloft > ticksOf(0.3) and f.flight == null);
        try y.standsOnGround();
        try expect(f.pos.z > -case.distance / 2 + case.gap / 2);
    }
}

test "a light hit interrupts takeoff but a dead scavenger completes a long flight before fading" {
    var y = try Yard.split(6, 13);
    defer y.close();
    const f = y.bird();
    const to = calc.zero;
    const flight = scavenger.Flight.between(f.pos, to, f.girth(), y.area) orelse return error.MissingFlight;
    f.flight = flight;
    f.flight.?.age = scavenger.Flight.gather / 2;
    _ = game_foes.hurtFoeFrom(&y.g, 0, 1, null, y.g.pos, true, y.area);
    try expect(f.flight == null and !f.state.disrupted());
    f.flight = flight;
    f.flight.?.age = scavenger.Flight.gather + tick;
    game_foes.killFoe(&y.g, f, y.area);
    try expect(game_foes.openSlot(&y.g, &y.g.foes[1], false, y.area) != 0);
    for (0..ticksOf(flight.ending())) |_| {
        if (!scavenger.airborne(f)) break;
        try expectEqual(@as(f32, 1), f.corpseShown());
        game_foes.settleFoes(&y.g, y.area);
    }
    try expect(calc.distXZ(f.pos, to) < 0.05);
    try y.standsOnGround();
    for (0..ticksOf(f.corpseFade() + tick)) |_| game_foes.settleFoes(&y.g, y.area);
    try expect(f.slain == null);
}

test "a scavenger hurt in mid-air still comes down on the far ledge" {
    for ([_]bool{ false, true }) |slain| {
        var y = try Yard.split(6, 9);
        defer y.close();
        const f = y.bird();
        for (0..ticksOf(6)) |_| {
            y.g.update(.{}, y.area);
            if (scavenger.airborne(f)) break;
        }
        try expect(scavenger.airborne(f));
        const to = f.flight.?.to;
        for (0..ticksOf(0.3)) |_| y.g.update(.{}, y.area);
        if (slain) game_foes.killFoe(&y.g, f, y.area) else f.daze(f.stunThreshold());
        for (0..ticksOf(f.flight.?.ending())) |_| {
            if (!scavenger.airborne(f)) break;
            y.g.update(.{}, y.area);
        }
        try expect(calc.distXZ(f.pos, to) < 0.05);
        try y.standsOnGround();
    }
}

test "a scavenger that loses the hero flies back over the gap to its post" {
    var y = try Yard.split(6, 9);
    defer y.close();
    const f = y.bird();
    const home = f.home;
    f.pos = v(0, 0, 0.5);
    f.state = .returning;
    y.g.pos = v(12, 0, 12);
    var flew = false;
    for (0..ticksOf(8)) |_| {
        y.g.update(.{}, y.area);
        flew = flew or scavenger.airborne(f);
    }
    try expect(flew and calc.distXZ(f.pos, home) < 0.6);
    try y.standsOnGround();
}

test "a scavenger never flies through mist, past its range or onto ground it can't stand on" {
    var map = try map_format.parse(fixture.fog_door);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    const from = v(0, 0, -3);
    const to = v(0, 0, 3);
    try expect(combat.acrossMist(from, to, area));
    try expect(scavenger.Flight.between(from, to, scavenger.girth, area) == null);
    var y = try Yard.split(6, 9);
    defer y.close();
    try expect(scavenger.Flight.between(v(0, 0, -9), v(0, 0, 0), scavenger.girth, y.area) != null);
    try expect(scavenger.Flight.between(v(0, 0, -9), v(0, 0, -4.5), scavenger.girth, y.area) == null);
    try expect(scavenger.Flight.between(v(0, 0, -9), v(0, 0, 9), scavenger.girth, y.area) == null);
}

test "a scavenger takes more killing and more stunning than the common foes" {
    const own = foes.tuning(.quayside_scavenger);
    for ([_]foes.FoeKind{ .pib, .skeleton_warrior, .mimic, .fire_imp }) |kind| {
        try expect(own.hp > foes.tuning(kind).hp);
        try expect(own.poise > foes.tuning(kind).poise);
    }
}
