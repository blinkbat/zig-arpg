const std = @import("std");
const arena = @import("arena.zig");
const brawler = @import("fungal_brawler.zig");
const calc = @import("calc.zig");
const fixture = @import("game_fixture.zig");
const foe_kind = @import("foe_kind.zig");
const foes = @import("foe.zig");
const fungal = @import("fungal_warden.zig");
const warden_ai = @import("fungal_warden_ai.zig");
const game = @import("game.zig");
const foe_ai = @import("foe_ai.zig");
const game_foes = @import("game_foes.zig");
const generation = @import("generation.zig");
const hero = @import("hero_action.zig");
const paper = @import("paper.zig");
const time = @import("sim_time.zig");
const world = @import("world.zig");

const Move = brawler.Move;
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
        const area = try arena.testArena();
        var y = Yard{ .area = area, .g = game.Game.fresh(area) };
        y.g.traveler.tips.skipPausing();
        return y;
    }

    fn close(y: *Yard) void {
        y.g.deinit();
        y.area.destroy();
    }

    fn meet(y: *Yard, kind: foes.FoeKind, at: V) *foes.Foe {
        fixture.resetDuel(&y.g, at, calc.dirXZ(at, calc.zero));
        const f = &y.g.foes[0];
        f.* = .spawn(kind, calc.zero);
        f.initMotion(y.area);
        f.state = .chase;
        return f;
    }

    fn heal(y: *Yard) void {
        y.g.traveler.hp = hero.max_hp;
        y.g.traveler.ailments = .{};
    }

    fn step(y: *Yard) void {
        y.g.update(.{}, y.area);
    }

    fn lost(y: *const Yard) u32 {
        return fixture.healthLost(&y.g);
    }

    fn brawl(y: *Yard, breed: brawler.Breed, at: V) *foes.Foe {
        return y.meet(breed.kind(), at);
    }

    fn strike(y: *Yard, breed: brawler.Breed, move: Move, at: V, input: hero.Input) u32 {
        const f = y.brawl(breed, at);
        f.recharge = @splat(60);
        f.windUpMove(Move, move);
        while (f.state == .windup) y.g.update(input, y.area);
        return y.lost();
    }

    fn standing(y: *const Yard) usize {
        var n: usize = 0;
        for (y.g.foes) |*f| n += @intFromBool(brawler.Breed.of(f.kind) != null and f.hp > 0);
        return n;
    }

    fn summon(y: *Yard) *foes.Foe {
        const f = y.meet(.fungal_warden, v(0, 0, 5));
        f.hp = f.max_hp / 2;
        f.recharge = @splat(60);
        f.windUpMove(fungal.Move, .summon);
        while (f.state == .windup) y.step();
        return f;
    }
};

test "a brawler reuses its rest layout across motion and refreshes it for a different Look" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const f = foes.Foe.spawn(.fungal_oaf, v(1, 0, 2));
    var pose = brawler.Pose.of(&f, 0);
    brawler.dress(pose, false, &mesh);
    for (0..6) |i| {
        switch (i) {
            0 => pose = brawler.Pose.of(&f, 0.37),
            1 => pose.build.recipe.cap = .huge,
            2 => pose.build.seed = 73,
            3 => pose.fitting.cuts[0] = 1,
            4 => {},
            5 => pose.breed = .fungal_ravager,
            else => unreachable,
        }
        const flash = i >= 4;
        var fresh = paper.Mesh{};
        defer fresh.deinit();
        brawler.dress(pose, flash, &fresh);
        const scratch = paper.restLayout();
        brawler.dress(pose, flash, &mesh);
        try expectEqual(i == 0, scratch.vertices.items.len == 0);
        try std.testing.expectEqualSlices(paper.Vertex, fresh.vertices.items, mesh.vertices.items);
    }
}

test "a brawler's mesh stays on the ground, inside its bounds and near its peers' triangle counts, however it is shaped" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..std.meta.fields(brawler.Recipe).len) |row| for (std.enums.values(brawler.Breed)) |breed| {
        var recipes = generation.Recipes{};
        var first = true;
        while (first or !std.meta.eql(recipes.fungal_oaf, brawler.Recipe{})) : (recipes.step(.fungal_oaf, row, true)) {
            if (row + 1 == std.meta.fields(brawler.Recipe).len and recipes.fungal_oaf.seed_variation > 6) break;
            first = false;
            for ([_]foes.FoeState{ .idle, .chase, .windup, .recover, .stagger, .stunned }) |state| for (std.enums.values(Move)) |move| for ([_]f32{ 0.2, 0.7, 1 }) |t| {
                var f = fixture.posedFoe(breed.kind(), state, move, t);
                f.brawler_build = .{ .seed = row, .recipe = recipes.fungal_oaf };
                if (state == .recover) try std.testing.expectApproxEqAbs(t, f.recoverProgress(), 0.0001);
                try fits(brawler.Pose.of(&f, 0.3), &mesh);
            };
            for ([_]f32{ 0.1, 0.4, 0.8, 1.2, 2.4 }) |age| {
                var f = foes.Foe.spawn(breed.kind(), v(1, 0, 2));
                f.brawler_build = .{ .seed = row, .recipe = recipes.fungal_oaf };
                f.hp = 0;
                f.slain = age;
                try fits(brawler.Pose.of(&f, 0.3), &mesh);
            }
        }
    };
}

fn fits(pose: brawler.Pose, mesh: *paper.Mesh) !void {
    brawler.dress(pose, false, mesh);
    const lowest = try fixture.expectMeshFits(mesh, pose.bounds(), 1200);
    try expect(lowest >= 0 and lowest < 0.05 * brawler.physique(pose.breed).scale);
}

test "brawler arms share the torso skin and all mesh edges close through every swing" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var points = std.AutoHashMap([3]u32, u16).init(std.testing.allocator);
    defer points.deinit();
    var edges = std.AutoHashMap([2]u16, u8).init(std.testing.allocator);
    defer edges.deinit();
    for (std.enums.values(brawler.Breed)) |breed| {
        var f = foes.Foe.spawn(breed.kind(), calc.zero);
        var moves = favoured(breed).iterator();
        while (moves.next()) |move| {
            f.windUpMove(Move, move);
            for (0..17) |step| {
                f.setWindupProgress(calc.number(step) / 16);
                brawler.dress(.of(&f, 0.3), false, &mesh);
                points.clearRetainingCapacity();
                edges.clearRetainingCapacity();
                var triangles = std.mem.window(paper.Vertex, mesh.vertices.items, 3, 3);
                while (triangles.next()) |tri| {
                    var ids: [3]u16 = undefined;
                    for (tri, &ids) |vertex, *id| {
                        const p = vertex.p;
                        const point = try points.getOrPut(@bitCast([3]f32{ p.x, p.y, p.z }));
                        if (!point.found_existing) point.value_ptr.* = @intCast(points.count());
                        id.* = point.value_ptr.*;
                    }
                    for (ids, 0..) |a, j| {
                        const b = ids[(j + 1) % 3];
                        try expect(a != b);
                        const edge = try edges.getOrPutValue(.{ @min(a, b), @max(a, b) }, 0);
                        edge.value_ptr.* += 1;
                    }
                }
                var counts = edges.valueIterator();
                while (counts.next()) |count| try expectEqual(2, count.*);
                // Euler characteristic of one upper body, two legs and two feet.
                try expectEqual(2 * 5, points.count() + mesh.vertices.items.len / 3 - edges.count());
            }
        }
    }
}

test "brawler fists carry through each combo link and fall from the interrupted pose" {
    var f = foes.Foe.spawn(.fungal_ravager, calc.zero);
    f.windUpMove(Move, .hook);
    while (true) {
        f.setWindupProgress(0.8);
        const striking = brawler.Pose.of(&f, 1).fists();
        f.slain = 0;
        for (striking, brawler.Pose.of(&f, 1).fists()) |a, b| try expect(a.distance(b) < 0.001);
        f.slain = null;
        f.setWindupProgress(1);
        const finish = brawler.Pose.of(&f, 1).fists();
        f.finishWindup();
        for (finish, brawler.Pose.of(&f, 1).fists()) |a, b| try expect(a.distance(b) < 0.001);
        f.timer = 0;
        const link = brawler.Pose.of(&f, 1).fists();
        if (!brawler.followUp(&f)) break;
        for (link, brawler.Pose.of(&f, 1).fists()) |a, b| try expect(a.distance(b) < 0.001);
        try expect(link[0].distance(link[1]) > 0.35);
    }
}

test "each planted foot holds its spot while a brawler walks" {
    for (std.enums.values(brawler.Breed)) |breed| {
        const frame = brawler.physique(breed);
        var f = foes.Foe.spawn(breed.kind(), calc.zero);
        f.state = .chase;
        f.idle_weight = 0;
        f.pace = 1;
        var spot: [2]?V = .{ null, null };
        var steps: usize = 0;
        for (0..ticksOf(4)) |_| {
            f.pos.z += frame.speed * tick;
            f.stride += frame.cadence() * tick;
            for (brawler.Pose.of(&f, 0).soles(), &spot) |sole, *held| {
                if (sole.y > 0.001) {
                    held.* = null;
                    continue;
                }
                if (held.*) |at| try expect(calc.distXZ(at, sole) < 0.01) else {
                    held.* = sole;
                    steps += 1;
                }
            }
        }
        try expect(steps >= 6);
    }
}

test "the quick brawler lands four blows on a hero who stands there, and a guard or a step back beats the first" {
    var y = try Yard.open();
    defer y.close();
    const reach = brawler.physique(.fungal_ravager).armReach();
    const blows = foes.brawler_blows.get(.fungal_ravager);
    for ([_]f32{ 0.6, 0.8, 0.95 }) |distance| {
        try expectEqual(blows.get(.hook).damage, y.strike(.fungal_ravager, .hook, v(0, 0, distance * reach), .{}));
        const f = &y.g.foes[0];
        for ([_]Move{ .cross, .second_hook, .second_cross }) |move| {
            while (f.state == .recover) y.step();
            try expect(f.state == .windup and f.using(Move, move));
            y.heal();
            y.g.pos = v(f.pos.x, 0, f.pos.z).add(f.face.scale(distance * reach));
            y.g.feel.flash = 0;
            while (f.state == .windup) y.step();
            try expect(y.lost() >= blows.get(move).damage);
        }
        while (f.state == .recover) y.step();
        try expect(f.state != .windup);
    }
    try expectEqual(0, y.strike(.fungal_ravager, .hook, v(0, 0, 0.9 * reach), .{ .guard = true }));
    try expectEqual(0, y.strike(.fungal_ravager, .hook, v(0, 0, 1.7 * reach), .{}));
}

test "the slow brawler's haymaker lands once, never chains and can be guarded" {
    var y = try Yard.open();
    defer y.close();
    const reach = brawler.physique(.fungal_oaf).armReach();
    for ([_]f32{ 0.6, 0.8, 0.95 }) |distance| {
        try expect(y.strike(.fungal_oaf, .haymaker, v(0, 0, distance * reach), .{}) >= foes.brawler_blows.get(.fungal_oaf).get(.haymaker).damage);
        const f = &y.g.foes[0];
        while (f.state == .recover) y.step();
        try expect(f.state != .windup);
    }
    try expectEqual(0, y.strike(.fungal_oaf, .haymaker, v(0, 0, 0.8 * reach), .{ .guard = true }));
}

fn favoured(breed: brawler.Breed) std.EnumSet(Move) {
    var out = std.EnumSet(Move).initEmpty();
    for (std.enums.values(Move)) |move| {
        const blow = foes.brawler_blows.get(breed).get(move);
        if (blow.trigger == 0) continue;
        out.insert(move);
        var after = move.next();
        while (after) |m| : (after = m.next()) out.insert(m);
    }
    return out;
}

test "the quick brawler is small, short in the arm and light in the fist, and the slow one the reverse" {
    const quick = brawler.physique(.fungal_ravager);
    const slow = brawler.physique(.fungal_oaf);
    try expect(quick.scale < 0.8 * slow.scale and quick.arm < 0.7 * slow.arm and quick.speed > 1.4 * slow.speed);
    const combo = favoured(.fungal_ravager);
    const heavy = favoured(.fungal_oaf);
    try expect(combo.count() == 4 and heavy.count() == 2 and combo.intersectWith(heavy).count() == 0);
    var jabs = combo.iterator();
    while (jabs.next()) |a| {
        const jab = foes.brawler_blows.get(.fungal_ravager).get(a);
        var hits = heavy.iterator();
        while (hits.next()) |b| {
            const hit = foes.brawler_blows.get(.fungal_oaf).get(b);
            try expect(2 * jab.tell < hit.tell and 2 * jab.damage < hit.damage);
        }
    }
}

test "a pound breaks through a guard in front of a brawler and misses a hero behind it" {
    var y = try Yard.open();
    defer y.close();
    const size = brawler.physique(.fungal_oaf).scale;
    try expect(y.strike(.fungal_oaf, .pound, v(0, 0, 1.5), .{}) >= foes.brawler_blows.get(.fungal_oaf).get(.pound).damage);
    try expect(y.strike(.fungal_oaf, .pound, v(0, 0, 1.5), .{ .guard = true }) > 0);
    const f = y.brawl(.fungal_oaf, v(0, 0, 1.5));
    f.recharge = @splat(60);
    f.windUpMove(Move, .pound);
    while (f.attackProgress() < Move.pound.commit()) y.step();
    y.g.pos = f.pos.subtract(f.face.scale(brawler.Pound.out * size));
    while (f.state == .windup) y.step();
    try expectEqual(0, y.lost());
    for (brawler.Pose.of(f, 0).fists()) |fist| try expect(fist.y < 0.45 * size);
}

test "a brawler is middling fodder: tougher than a Pib, softer and gentler than a Skeleton Warrior" {
    const warrior = foes.tuning(.skeleton_warrior);
    for (std.enums.values(brawler.Breed)) |breed| {
        var f = foes.Foe.spawn(breed.kind(), calc.zero);
        const own = f.tune();
        try expect(own.hp > foes.tuning(.pib).hp and own.hp < warrior.hp);
        try expect(f.marks().bar < foes.Foe.spawn(.golem, calc.zero).marks().bar);
        var heaviest: [2]u16 = .{ 0, 0 };
        for ([_]*const foes.Tuning{ own, warrior }, &heaviest) |tuning, *most| for (tuning.blows) |blow| {
            most.* = @max(most.*, blow.damage);
        };
        try expect(heaviest[0] < heaviest[1]);
    }
}

test "Neruj calls brawlers only below half health and never has more than two" {
    var y = try Yard.open();
    defer y.close();
    for ([_]bool{ false, true }) |weak| {
        const f = y.meet(.fungal_warden, v(0, 0, 5));
        if (weak) f.hp = f.max_hp / 2;
        var most: usize = 0;
        for (0..ticksOf(40)) |_| {
            y.heal();
            y.step();
            most = @max(most, y.standing());
        }
        try expectEqual(if (weak) foe_kind.brawlers.len else 0, most);
    }
}

test "Neruj calls brawlers as soon as he drops to half health" {
    var y = try Yard.open();
    defer y.close();
    const f = y.meet(.fungal_warden, v(0, 0, 5));
    for (0..ticksOf(4)) |_| {
        y.heal();
        y.step();
    }
    f.hp = f.max_hp / 2;
    while (f.state != .chase or f.fungal_motion.?.step != null) {
        y.heal();
        y.step();
    }
    for (0..ticksOf(2)) |_| {
        y.heal();
        y.step();
        if (f.state == .windup) break;
    }
    try expect(f.state == .windup and f.using(fungal.Move, .summon));
}

test "Neruj's legs shoulder brawlers aside instead of passing through them" {
    var y = try Yard.open();
    defer y.close();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]bool{ false, true }) |circling| {
        const f = y.summon();
        var inside: usize = 0;
        var seen: usize = 0;
        var landed = false;
        for (0..ticksOf(30)) |i| {
            y.heal();
            const away = calc.dirXZ(f.pos, y.g.pos);
            y.g.update(.{ .move = if (circling) calc.dirXZ(calc.zero, calc.leftXZ(away).add(away.scale(0.8 * (3 - calc.distXZ(f.pos, y.g.pos))))) else calc.zero }, y.area);
            for (y.g.foes) |*other| landed = landed or (brawler.Breed.of(other.kind) != null and other.landed);
            if (i % 6 != 0) continue;
            const legs = fungal.Pose.of(f, false, 0).shanks();
            for (y.g.foes) |*other| if (brawler.Breed.of(other.kind) != null and other.hp > 0 and other.hatch == 0) {
                seen += 1;
                mesh.vertices.clearRetainingCapacity();
                brawler.dress(brawler.Pose.of(other, 0), false, &mesh);
                inside += @intFromBool(for (mesh.vertices.items) |vertex| {
                    const caught = for (legs) |leg| {
                        if (for (leg) |spot| {
                            if (vertex.p.distance(spot.at) < 0.7 * spot.radius) break true;
                        } else false) break true;
                    } else false;
                    if (caught) break true;
                } else false);
            };
        }
        try expect(seen > 0 and 20 * inside < seen);
        try expect(circling or landed);
    }
}

test "a brawler climbing out beside a Neruj of any size has the room it is pushed to" {
    var y = try Yard.open();
    defer y.close();
    for ([_]f32{ 0.7, 1, 1.4 }) |size| {
        const f = y.meet(.fungal_warden, v(0, 0, 8));
        f.fungal_build.size = size;
        f.initMotion(y.area);
        const other = &y.g.foes[1];
        const frame = brawler.physique(.fungal_oaf);
        const room = warden_ai.skirt(f) + foe_ai.foeSpacing(0, frame.girth()) + frame.berth();
        for ([_]f32{ room + 0.01, room - 0.1 }) |out| {
            other.* = .spawn(.fungal_oaf, v(0, 0, -out));
            other.initMotion(y.area);
            var blockers = @import("game_bodies.zig").Blockers{ .mode = .solid };
            _ = game_foes.spaceFoe(&y.g, 1, y.area, &blockers);
            try expectEqual(out < room, calc.distXZ(other.pos, v(0, 0, -out)) > 0.001);
        }
    }
}

test "Neruj waits out the whole cooldown even if his last brawler falls while he walks home" {
    var y = try Yard.open();
    defer y.close();
    const f = y.summon();
    f.recharge = @splat(0);
    f.state = .returning;
    for (y.g.foes) |*other| if (brawler.Breed.of(other.kind) != null) game_foes.defeat(&y.g, other, y.area);
    warden_ai.muster(f, 0);
    try expectEqual(warden_ai.blow(.summon).cooldown, f.wait(fungal.Move, .summon).*);
    try expect(!f.fungal_motion.?.riled);
}

test "two brawlers after the same hero keep their caps apart" {
    var y = try Yard.open();
    defer y.close();
    const f = y.meet(.fungal_oaf, v(0, 0, 3));
    const other = &y.g.foes[1];
    other.* = .spawn(.fungal_oaf, v(1, 0, 0));
    other.initMotion(y.area);
    other.state = .chase;
    for (0..ticksOf(10)) |i| {
        y.heal();
        y.step();
        if (i > ticksOf(1)) try expect(calc.distXZ(f.pos, other.pos) > 0.9 * foe_ai.spacingBetween(f, other));
    }
}

test "Neruj calls no more brawlers until both have fallen, then rages and waits out the whole cooldown" {
    var y = try Yard.open();
    defer y.close();
    const f = y.summon();
    f.recharge = @splat(0);
    try expectEqual(foe_kind.brawlers.len, y.standing());
    for (0..foe_kind.brawlers.len) |_| {
        try expect(!warden_ai.offered(f, .summon) and !f.fungal_motion.?.riled);
        for (y.g.foes) |*other| if (brawler.Breed.of(other.kind) != null and other.hp > 0) {
            game_foes.defeat(&y.g, other, y.area);
            break;
        };
        y.heal();
        y.step();
    }
    try expectEqual(0, y.standing());
    try expect(f.wait(fungal.Move, .summon).* > warden_ai.blow(.summon).cooldown - 1);
    const Seen = std.EnumSet(fungal.Move);
    var seen = Seen.initEmpty();
    var waited: f32 = 0;
    while (y.standing() == 0) : (waited += tick) {
        y.heal();
        y.g.pos = y.area.walkingPoint(f.pos.add(f.face.scale(2.6)));
        y.step();
        if (f.state != .windup) continue;
        if (seen.count() == 0) try expect(f.using(fungal.Move, .rile));
        seen.insert(f.currentMove(fungal.Move));
        try expect(waited < 2 * warden_ai.blow(.summon).cooldown);
    }
    try expect(waited > warden_ai.blow(.summon).cooldown);
    try expect(seen.contains(.stomp) and seen.contains(.whip) and seen.contains(.slaps));
}

test "while his brawlers stand Neruj backs away, never follows, spits spores and keeps the whole arena in shrooms" {
    var y = try Yard.open();
    defer y.close();
    for ([_]f32{ 0, 1.5 }) |press| {
        const f = y.summon();
        while (f.state != .chase) y.step();
        f.recharge = @splat(0);
        y.g.pos = y.area.walkingPoint(f.pos.add(f.face.scale(2.6)));
        const began = calc.distXZ(f.pos, y.g.pos);
        var used = std.EnumArray(fungal.Move, usize).initFill(0);
        var winding = false;
        var widest: f32 = 0;
        for (0..ticksOf(60)) |_| {
            y.heal();
            for (y.g.foes) |*other| if (brawler.Breed.of(other.kind) != null) {
                other.hp = other.max_hp;
            };
            const before = calc.distXZ(f.pos, y.g.pos);
            const from = f.pos;
            y.g.update(.{ .move = calc.dirXZ(y.g.pos, f.pos).scale(@min(1, press)) }, y.area);
            if (press == 0) y.g.velocity = calc.zero;
            widest = @max(widest, before);
            if (before > warden_ai.standoff) try expect(calc.distXZ(from, f.pos) < 0.001 or calc.distXZ(f.pos, y.g.pos) > before - 0.2);
            if (f.state == .windup and !winding) used.getPtr(f.currentMove(fungal.Move)).* += 1;
            winding = f.state == .windup;
        }
        try expect(calc.distXZ(f.pos, f.home) < foe_ai.leash_radius);
        for ([_]fungal.Move{ .stomp, .whip, .slaps, .summon, .rile }) |move| try expectEqual(0, used.get(move));
        try expect(used.get(.spores) > 0);
        const alone = warden_ai.blow(.sprout);
        try expect(@as(f32, @floatFromInt(used.get(.sprout))) > 60 / (alone.tell + alone.cooldown));
        if (press == 0) try expect(widest > began + 2) else try expect(calc.distXZ(f.pos, y.g.pos) < warden_ai.standoff);
    }
}

test "Neruj never calls brawlers through a wall or a fog door" {
    for ([_][]const u8{ "wall 0 -0.9 w=9 d=0.2 top=3", "fog_door 0 -0.9 w=9 top=3" }) |barrier| {
        var text: [96]u8 = undefined;
        var map = try @import("map_format.zig").parse(try std.fmt.bufPrint(&text, "version: 8\nat: {s}\n", .{barrier}));
        defer map.deinit();
        const area = try fixture.loadedArena(&map);
        defer area.destroy();
        var y = Yard{ .area = area, .g = game.Game.fresh(area) };
        defer y.g.deinit();
        y.g.traveler.tips.skipPausing();
        for (0..8) |_| {
            _ = y.meet(.fungal_warden, v(0, 0, -5));
            const f = &y.g.foes[0];
            f.hp = f.max_hp / 2;
            f.recharge = @splat(60);
            f.windUpMove(fungal.Move, .summon);
            while (f.state == .windup) y.step();
            try expect(y.standing() > 0);
            for (y.g.foes) |*other| if (brawler.Breed.of(other.kind) != null and other.hp > 0) try expect(other.pos.z > -0.9);
        }
    }
}

test "called brawlers climb out of the ground unhurt, then fight" {
    var y = try Yard.open();
    defer y.close();
    const f = y.meet(.fungal_warden, v(0, 0, 5));
    f.hp = f.max_hp / 2;
    f.recharge = @splat(60);
    f.windUpMove(fungal.Move, .summon);
    while (y.standing() == 0) y.step();
    const child = for (y.g.foes) |*other| {
        if (brawler.Breed.of(other.kind) != null) break other;
    } else unreachable;
    try expect(child.bodyShown() == 0 and child.buried());
    var shown: f32 = 0;
    var faded = false;
    while (child.hatch > 0) {
        y.heal();
        y.step();
        try expect(child.bodyShown() >= shown);
        shown = child.bodyShown();
        faded = faded or (shown > 0.1 and shown < 0.9);
    }
    try expect(faded and shown == 1 and !child.buried() and child.state == .chase);
    y.heal();
    f.recharge = @splat(60);
    for (0..ticksOf(8)) |_| {
        f.pos = v(0, 0, -30);
        y.step();
        if (y.lost() > 0) break;
    }
    try expect(y.lost() > 0);
}

test "a brawler lowers and raises its guard gradually on the way home" {
    var y = try Yard.open();
    defer y.close();
    for (std.enums.values(brawler.Breed)) |breed| {
        const f = y.meet(breed.kind(), v(0, 0, 8));
        for (0..ticksOf(0.6)) |_| f.easeRest(f.idleBlend(), f.calmBlend(), f.patrolBlend());
        try expectEqual(0, f.calmBlend());
        for ([_]foes.FoeState{ .returning, .idle, .chase }) |state| {
            const before = f.calmBlend();
            const hands = brawler.Pose.of(f, 1).rig.hands;
            f.state = state;
            for (hands, brawler.Pose.of(f, 1).rig.hands) |a, b| try expect(a.distance(b) < 0.001);
            f.easeRest(f.idleBlend(), before, f.patrolBlend());
            try expect(@abs(f.calmBlend() - before) <= 5 * tick + 0.0001);
            for (0..ticksOf(0.6)) |_| f.easeRest(f.idleBlend(), f.calmBlend(), f.patrolBlend());
            try expectEqual(@as(f32, if (state == .chase) 0 else 1), f.calmBlend());
        }
    }
}

test "a brawler killed halfway up settles on the ground, and one still buried stays under" {
    for (std.enums.values(brawler.Breed)) |breed| {
        var f = foes.Foe.spawn(breed.kind(), calc.zero);
        f.hatch = 0.6 * f.tune().hatch;
        const live = brawler.Pose.of(&f, 0);
        f.hp = 0;
        f.slain = 0;
        try expectEqual(live.risen, brawler.Pose.of(&f, 0).risen);
        f.slain = brawler.corpse_hold;
        try expectEqual(1, brawler.Pose.of(&f, 0).risen);
        f.hatch = f.tune().hatch;
        try expectEqual(0, brawler.Pose.of(&f, 0).risen);
        try expectEqual(0, f.bodyShown());
    }
}

test "brawlers go down with Neruj, and calling more never pays" {
    var y = try Yard.open();
    defer y.close();
    _ = y.summon();
    const before = y.g.traveler.fragments;
    for (y.g.foes) |*other| if (brawler.Breed.of(other.kind) != null and other.hp > 0) {
        game_foes.defeat(&y.g, other, y.area);
        break;
    };
    try expectEqual(foes.summoned_fragments, y.g.traveler.fragments - before);
    game_foes.defeat(&y.g, &y.g.foes[0], y.area);
    try expectEqual(0, y.standing());
    for (0..ticksOf(brawler.corpse_hold + 2)) |_| y.step();
    for (y.g.foes) |*other| if (brawler.Breed.of(other.kind) != null) try expectEqual(0, other.bodyShown());
}

test "Neruj calls one quick brawler and one slow one" {
    var y = try Yard.open();
    defer y.close();
    for (0..4) |_| {
        _ = y.summon();
        var seen = std.EnumArray(brawler.Breed, usize).initFill(0);
        for (y.g.foes) |*other| if (brawler.Breed.of(other.kind) != null and other.hp > 0) {
            seen.getPtr(brawler.Breed.of(other.kind).?).* += 1;
        };
        for (seen.values) |count| try expectEqual(1, count);
    }
}

test "a placed brawler keeps its own shape and seed" {
    var map = world.World{};
    defer map.deinit();
    const style = generation.Style{ .fungal_ravager = .{ .arms = .massive } };
    _ = try map.add(.{ .kind = .fungal_ravager, .x = 0, .z = 0, .seed = 13, .style = style });
    var text = std.ArrayList(u8).init(std.testing.allocator);
    defer text.deinit();
    try @import("map_format.zig").write(&map, text.writer());
    var loaded = try @import("map_format.zig").parse(text.items);
    defer loaded.deinit();
    const area = try fixture.loadedArena(&loaded);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.placeFoes(area.spawns(), area);
    const build = g.foes[0].brawler_build;
    try expect(build.seed == 13 and g.foes[0].kind == .fungal_ravager and build.recipe.arms == .massive and build.recipe.cap == .broad);
}
