const std = @import("std");
const arena = @import("arena.zig");
const bandit = @import("bandit.zig");
const calc = @import("calc.zig");
const fissure_art = @import("fissure_art.zig");
const fixture = @import("game_fixture.zig");
const foe_model = @import("foe.zig");
const game = @import("game.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_robbery = @import("game_robbery.zig");
const hero = @import("hero_action.zig");
const map_script = @import("map_script.zig");
const portraits = @import("portraits.zig");
const paper = @import("paper.zig");
const sim = @import("sim_time.zig");

const Breed = bandit.Breed;
const Game = game.Game;
const v = @import("raylib").Vector3.init;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const V = @import("raylib").Vector3;

const Reel = @import("mesh_study.zig").SizedStudy("bandits", 420, 400);
const columns = 6;

const Take = struct {
    out: *Reel,
    g: *Game,
    area: *arena.Arena,
    mesh: *paper.Mesh,
    last: bool = false,

    fn shoot(t: Take, end: bool) !void {
        const f = &t.g.foes[0];
        const pose = bandit.Pose.of(f, t.g.time);
        bandit.dress(pose, false, t.mesh);
        t.out.frame(f.pos.add(v(0, 1.1 * bandit.physique(pose.breed).scale, 0)));
        var floor = paper.Mesh{};
        defer floor.deinit();
        _ = floor.start();
        for (fissure_art.posesOf(t.g, null, t.area)) |crack| if (crack) |open| open.append(&floor);
        try t.out.add(&.{ t.mesh, &floor }, end and t.last);
    }

    fn stride(t: Take, speed: f32, seconds: f32) !void {
        const f = &t.g.foes[0];
        f.state = if (speed == 0) .idle else .chase;
        f.initMotion(t.area);
        const ticks = sim.ticksOf(seconds);
        const start = f.pos;
        var elapsed: usize = 0;
        for (0..columns) |i| {
            const until = 40 + i * ticks / (columns - 1);
            while (elapsed < until) : (elapsed += 1) {
                stepBandit(f, speed);
                t.g.time += sim.tick;
            }
            try std.testing.expectApproxEqAbs(speed * sim.tick * calc.number(elapsed), calc.distXZ(start, f.pos), 0.001);
            try t.shoot(false);
        }
    }

    fn over(t: Take, seconds: f32) !void {
        const ticks = sim.ticksOf(seconds);
        for (0..columns) |i| {
            try t.shoot(i + 1 == columns);
            const from = i * ticks / (columns - 1);
            const to = (i + 1) * ticks / (columns - 1);
            if (i + 1 < columns) fixture.advance(t.g, to - from, .{}, t.area);
        }
    }
};

test "the bandits' poses can be filmed" {
    var reel = try Reel.open("WANDERER_BANDIT_FRAMES", calc.zero) orelse return;
    defer reel.deinit();
    const area = try arena.testArena();
    defer area.destroy();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const Shot = enum { turnaround, stand, walk, run, attack, roll, roll_reel, roll_death, reel, stun, death };
    for (std.enums.values(Breed)) |breed| {
        for (std.enums.values(Shot)) |shot| {
            const moves: usize = if (shot == .attack) foe_model.tuning(breed.kind()).blows.len else 1;
            for (0..moves) |move| {
                var g = fixture.loneFoe(breed.kind(), 3, area);
                defer g.deinit();
                const f = &g.foes[0];
                f.pos = calc.zero;
                f.face = calc.heading(-0.95, 0);
                g.pos = f.face.scale(5.2);
                f.state = .chase;
                f.initMotion(area);
                f.bandit_motion.?.pause = 9;
                const t = Take{ .out = &reel, .g = &g, .area = area, .mesh = &mesh, .last = breed == .bandit_crossbowman and shot == .death };
                std.debug.print("{s} {s} {d}: frame {d}\n", .{ @tagName(breed), @tagName(shot), move, reel.play.count });
                switch (shot) {
                    .turnaround => for (0..columns) |i| {
                        f.state = .idle;
                        f.face = calc.heading(-0.5 * std.math.pi + std.math.tau * calc.number(i) / columns, 0);
                        f.initMotion(area);
                        try t.shoot(false);
                    },
                    .stand => try t.stride(0, 1.5),
                    .walk => try t.stride(bandit.physique(breed).jog, 0.75),
                    .run => try t.stride(bandit.physique(breed).sprint, 0.55),
                    .attack => {
                        fixture.advance(&g, 20, .{}, area);
                        f.windUp(@intCast(move));
                        const blow = f.attack();
                        const commit = bandit.commitOf(f);
                        const marks = [_]f32{ 0.30 * commit, 0.75 * commit, 0.98 * commit, commit + 0.55 * (1 - commit), 1 };
                        for (marks) |mark| {
                            try @import("shot_scene.zig").waitForWindup(&g, area, f, mark);
                            try t.shoot(false);
                        }
                        fixture.advance(&g, sim.ticksOf(0.45 * blow.recover), .{}, area);
                        try t.shoot(false);
                    },
                    .roll, .roll_reel, .roll_death => {
                        fixture.advance(&g, 20, .{}, area);
                        const roll = &f.bandit_motion.?.roll;
                        roll.* = .{ .dir = calc.heading(0.4, 0) };
                        const until: f32 = switch (shot) {
                            .roll => 0,
                            .roll_reel => hero.roll_recovery_start,
                            else => 0.4,
                        };
                        fixture.advance(&g, 2, .{}, area);
                        while (roll.*.?.progress() <= until) fixture.advance(&g, 1, .{}, area);
                        switch (shot) {
                            .roll => {},
                            .roll_reel => f.staggerFor(0.3, f.face.negate()),
                            else => game_foes.killFoe(&g, f, area),
                        }
                        try t.over(hero.roll_time - 0.05);
                    },
                    .reel => {
                        fixture.advance(&g, 20, .{}, area);
                        f.staggerFor(0.6, f.face.negate());
                        try t.over(0.6);
                    },
                    .stun => {
                        fixture.advance(&g, 20, .{}, area);
                        game_foes.dazeFoe(&g.traveler.passives, f, 1000);
                        try t.over(1.2);
                    },
                    .death => {
                        fixture.advance(&g, 20, .{}, area);
                        game_foes.killFoe(&g, f, area);
                        try t.over(if (breed == .bandit_lord) 2.6 else 1.2);
                    },
                }
            }
        }
    }
}

const Yard = struct {
    area: *arena.Arena,
    g: Game,

    fn open() !Yard {
        const area = try arena.testArena();
        var y = Yard{ .area = area, .g = Game.fresh(area) };
        y.g.traveler.tips.skipPausing();
        return y;
    }

    fn close(y: *Yard) void {
        y.g.deinit();
        y.area.destroy();
    }

    fn meet(y: *Yard, breed: Breed, distance: f32) *foe_model.Foe {
        const at = v(0, 0, distance);
        fixture.resetDuel(&y.g, at, v(0, 0, -1));
        y.g.clearFoes();
        const f = &y.g.foes[0];
        f.* = .spawn(breed.kind(), calc.zero);
        f.face = v(0, 0, 1);
        f.initMotion(y.area);
        f.state = .chase;
        f.recharge = @splat(60);
        f.bandit_motion.?.pause = 60;
        f.bandit_motion.?.roll_wait = 60;
        return f;
    }

    fn step(y: *Yard) void {
        y.g.update(.{}, y.area);
    }

    fn finish(y: *Yard, seconds: f32) void {
        for (0..sim.ticksOf(seconds)) |_| y.step();
    }

    fn lost(y: *const Yard) u32 {
        return fixture.healthLost(&y.g);
    }

    fn swing(y: *Yard, breed: Breed, move: u8, distance: f32, dodge: V) *foe_model.Foe {
        const f = y.meet(breed, distance);
        f.windUp(move);
        while (f.state == .windup) {
            const held = f.attackProgress() < bandit.commitOf(f);
            y.step();
            if (held and f.attackProgress() >= bandit.commitOf(f)) y.g.pos = y.g.pos.add(dodge);
        }
        return f;
    }
};

fn tallest(mesh: *const paper.Mesh) f32 {
    var top: f32 = 0;
    for (mesh.vertices.items) |vertex| top = @max(top, vertex.p.y);
    return top;
}

test "the smallest bandit stands as tall as the hero and Nikol almost twice as tall" {
    var y = try Yard.open();
    defer y.close();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const rig = @import("figure_pose.zig").heroRig(&y.g, y.area);
    @import("hero.zig").dress(&rig, false, &mesh);
    const hero_height = tallest(&mesh);
    var ratios = std.EnumArray(Breed, f32).initUndefined();
    for (std.enums.values(Breed)) |breed| {
        bandit.dress(bandit.Pose.resting(breed, calc.zero, v(0, 0, 1), .{}, 0), false, &mesh);
        ratios.set(breed, tallest(&mesh) / hero_height);
        std.debug.print("{s} stands {d:.2} times the hero's height\n", .{ @tagName(breed), ratios.get(breed) });
    }
    try std.testing.expectApproxEqAbs(1, ratios.get(.bandit_cutthroat), 0.03);
    try expect(ratios.get(.bandit_crossbowman) > ratios.get(.bandit_cutthroat));
    try expect(ratios.get(.bandit_lord) > 1.8 and ratios.get(.bandit_lord) < 2);
}

test "every blade lands on a hero in its path and misses one who leaves after it commits" {
    var y = try Yard.open();
    defer y.close();
    for ([_]Breed{ .bandit_lord, .bandit_cutthroat }) |breed| for (foe_model.tuning(breed.kind()).blows, 0..) |blow, move| {
        errdefer std.debug.print("{s} blow {d}\n", .{ @tagName(breed), move });
        const size = bandit.physique(breed).scale;
        const distance = if (blow.near > 0) blow.near + 0.2 else if (blow.trigger > 0) 0.8 * blow.trigger else 0.68 * blow.reach;
        _ = y.swing(breed, @intCast(move), distance, calc.zero);
        try expect(y.lost() > 0);
        const round = breed == .bandit_lord and blow.zone.arc < 0;
        _ = y.swing(breed, @intCast(move), distance, (if (round) v(0, 0, 1.9) else v(2, 0, 0)).scale(size));
        try expectEqual(0, y.lost());
    };
}

test "a wind-up holds still long enough to read before anything moves fast" {
    for (std.enums.values(Breed)) |breed| for (foe_model.tuning(breed.kind()).blows, 0..) |blow, i| {
        var f = foe_model.Foe.spawn(breed.kind(), calc.zero);
        f.windUp(@intCast(i));
        const chained = blow.trigger == 0 and breed == .bandit_cutthroat;
        try expect(blow.tell * bandit.commitOf(&f) >= if (chained) 0.18 else fixture.min_tell);
    };
}

test "the fissure runs past the sword along the line it was aimed on" {
    var y = try Yard.open();
    defer y.close();
    const move = foe_model.blowIndex(bandit.LordMove, .fissure);
    const far = foe_model.lord_blows.get(.fissure).reach + 2.1;
    for ([_]f32{ 0, 1.5 }, [_]bool{ true, false }) |aside, hit| {
        _ = y.swing(.bandit_lord, move, far, v(aside, 0, 0));
        try expectEqual(0, y.lost());
        y.finish(0.6);
        try expectEqual(hit, y.lost() > 0);
    }
    for ([_]bandit.LordMove{ .cleave, .stride_cleave, .sweep }) |plain| {
        _ = y.swing(.bandit_lord, foe_model.blowIndex(bandit.LordMove, plain), far, calc.zero);
        try expectEqual(0, y.g.fissures.len);
    }
}

test "a stun before the blow lands leaves the ground whole and the fissure recharging" {
    var y = try Yard.open();
    defer y.close();
    const f = y.meet(.bandit_lord, 6);
    f.recharge = @splat(0);
    f.windUpMove(bandit.LordMove, .fissure);
    while (f.attackProgress() < bandit.commitOf(f)) y.step();
    game_foes.dazeFoe(&y.g.traveler.passives, f, 1000);
    try expect(f.state == .stunned);
    try expect(!f.ready(bandit.LordMove, .fissure));
    y.finish(1);
    try expectEqual(0, y.g.fissures.len);
    try expectEqual(0, y.lost());
}

test "a closed gate blocks the edge of a fissure from hitting the hero" {
    const fissure = @import("fissure.zig");
    for ([_]bool{ false, true }) |covered| {
        const area = try fixture.arenaWith(if (covered) &.{.{ .kind = .iron_gate, .x = 0, .z = 4 }} else &.{});
        defer area.destroy();
        var g = Game.fresh(area);
        defer g.deinit();
        g.pos = v(0, 0, 4.445);
        try expect(area.fitsAt(g.pos, arena.actor_radius));
        const tip = v(0, 0, 3.675 - fissure.speed * sim.tick);
        var crack = fissure.Fissure.start(tip, v(0, 0, 1), g.luck.random(), area);
        const event = crack.advance(.{ .pos = g.pos, .radius = arena.actor_radius, .vulnerable = true, .dodging = false }, area, &g.fx).?;
        try expect(event.to.z > tip.z);
        try expectEqual(!covered, event.hit != null);
        try expectEqual(!covered, crack.struck);
    }
}

test "pursuit starts a ready crossbow shot only with a clear path" {
    for ([_]bool{ false, true }) |covered| {
        const area = try fixture.arenaWith(if (covered) &.{.{ .kind = .pier, .x = 0, .z = 4, .shape = @import("jitter.zig").defaultShape(.pier) }} else &.{});
        var y = Yard{ .area = area, .g = Game.fresh(area) };
        defer y.close();
        const f = y.meet(.bandit_crossbowman, 7.5);
        f.bandit_motion.?.pause = 0;
        f.wait(bandit.BowMove, .shoot).* = 0;
        @import("bandit_ai.zig").pursue(f, y.g.pos, y.g.pos, 7.5, area, y.g.luck.random());
        try expectEqual(!covered, f.state == .windup);
    }
}

test "cover stops the fissure and the bolt" {
    const area = try fixture.arenaWith(&.{.{ .kind = .pier, .x = 0, .z = 4, .shape = @import("jitter.zig").defaultShape(.pier) }});
    var y = Yard{ .area = area, .g = Game.fresh(area) };
    defer y.close();
    y.g.traveler.tips.skipPausing();
    _ = y.swing(.bandit_lord, foe_model.blowIndex(bandit.LordMove, .fissure), 6.8, calc.zero);
    y.finish(1);
    try expectEqual(0, y.lost());
    _ = y.swing(.bandit_crossbowman, 0, 7.5, calc.zero);
    y.finish(1);
    try expectEqual(0, y.lost());
}

test "a bolt flies where the crossbow pointed when it was loosed" {
    var y = try Yard.open();
    defer y.close();
    _ = y.swing(.bandit_crossbowman, 0, 7, calc.zero);
    y.finish(0.7);
    try expect(y.lost() > 0);
    _ = y.swing(.bandit_crossbowman, 0, 7, v(1.6, 0, 0));
    y.finish(0.7);
    try expectEqual(0, y.lost());
}

test "the crossbowman backs away from a hero who closes in and the others do not" {
    var y = try Yard.open();
    defer y.close();
    const f = y.meet(.bandit_crossbowman, 3);
    y.finish(2.5);
    try expect(calc.distXZ(f.pos, y.g.pos) > 5.5);
    try expect(calc.distXZ(f.pos, y.g.pos) < foe_model.bow_blows.get(.shoot).trigger);
    for ([_]Breed{ .bandit_lord, .bandit_cutthroat }) |breed| {
        const near = y.meet(breed, 6);
        near.bandit_motion.?.pause = 0;
        y.finish(2);
        try expect(calc.distXZ(near.pos, y.g.pos) < 4);
    }
}

test "a bandit rolls out of a swing, keeps the hero's lock and must wait to roll again" {
    var y = try Yard.open();
    defer y.close();
    for (std.enums.values(Breed)) |breed| {
        errdefer std.debug.print("{s}\n", .{@tagName(breed)});
        const f = y.meet(breed, 1.5);
        const m = &f.bandit_motion.?;
        m.roll_wait = 0;
        y.g.setTarget(.{ .foe = 0 });
        y.g.update(.{ .attack = true }, y.area);
        var rolled = false;
        const from = f.pos;
        for (0..sim.ticksOf(hero.roll_time + 0.3)) |_| {
            y.step();
            rolled = rolled or f.evading();
            var bodies = f.contactsFor(.all);
            try expectEqual(f.evading(), bodies.next() == null);
            try expectEqual(0, y.g.lockedFoe().?);
        }
        try expect(rolled);
        try expectEqual(f.max_hp, f.hp);
        try expect(calc.distXZ(from, f.pos) > 1.5);
        try expect(m.roll == null and m.roll_wait > 2);

        y.g.pos = f.pos.add(v(0, 0, 1.4));
        y.g.face = v(0, 0, -1);
        y.g.current = .{};
        y.g.traveler.stamina = hero.max_stamina;
        y.g.update(.{ .attack = true }, y.area);
        for (0..sim.ticksOf(0.5)) |_| {
            y.step();
            try expect(m.roll == null);
        }
    }
}

test "a blow or a death during a roll lets the body finish it and keeps the wait" {
    var y = try Yard.open();
    defer y.close();
    for (std.enums.values(Breed)) |breed| {
        for ([_]bool{ false, true }) |slain| {
            errdefer std.debug.print("{s} slain {}\n", .{ @tagName(breed), slain });
            const f = y.meet(breed, 1.5);
            const m = &f.bandit_motion.?;
            m.roll_wait = 0;
            y.g.update(.{ .attack = true }, y.area);
            const struck_at: f32 = if (slain) 0.4 else hero.roll_recovery_start;
            for (0..sim.ticksOf(1)) |_| {
                if (m.roll) |roll| if (roll.progress() > struck_at) break;
                y.step();
            }
            try expect(m.roll != null);
            var curl = bandit.Pose.of(f, y.g.time).curl;
            try expect(curl > 0.1);
            if (slain) game_foes.killFoe(&y.g, f, y.area) else f.staggerFromHit(1);
            try expect(!f.evading() and m.roll_wait > 2);
            for (0..sim.ticksOf(hero.roll_time)) |_| {
                y.step();
                const next = bandit.Pose.of(f, y.g.time).curl;
                try expect(next <= curl and curl - next < 0.2);
                curl = next;
            }
            try expect(m.roll == null and m.roll_wait > 2);
            try expectEqual(0, curl);
            try expectEqual(0, bandit.Pose.of(f, y.g.time).tumble);
        }
    }
}

test "both hands stay on the greatsword through every swing" {
    var y = try Yard.open();
    defer y.close();
    for (0..foe_model.tuning(.bandit_lord).blows.len) |move| {
        const f = y.meet(.bandit_lord, 9);
        f.windUp(@intCast(move));
        while (f.state != .chase) {
            y.step();
            const progress = f.attackProgress();
            if (f.state == .windup and progress < 0.25) continue;
            const pose = bandit.Pose.of(f, y.g.time);
            const b = pose.body();
            for (b.arms, pose.grips()) |arm, grip| try expect(f.state != .windup or b.tool[0].point(v(0, 0, grip)).distance(arm.end) < 0.03);
        }
    }
}

fn stepBandit(f: *foe_model.Foe, speed: f32) void {
    f.pos = calc.offsetXZ(f.pos, f.face, speed * sim.tick);
    f.bandit_motion.?.follow(f);
}

test "a planted boot holds its spot while a bandit walks and runs" {
    for (std.enums.values(Breed)) |breed| {
        const build = bandit.physique(breed);
        for ([_]f32{ build.jog, build.sprint }) |speed| {
            var f = foe_model.Foe.spawn(breed.kind(), calc.zero);
            f.state = .chase;
            f.face = v(0, 0, 1);
            f.bandit_motion = .init(&f);
            var held: [2]?V = .{ null, null };
            var steps: usize = 0;
            for (0..sim.ticksOf(3)) |i| {
                stepBandit(&f, speed);
                if (i < 60) continue;
                for (&f.bandit_motion.?.soles, &held) |*sole, *spot| {
                    if (sole.at.y > 0.001) {
                        spot.* = null;
                    } else if (spot.*) |at| {
                        try expect(calc.distXZ(at, sole.at) < 0.02);
                    } else {
                        spot.* = sole.at;
                        steps += 1;
                    }
                }
            }
            try expect(steps >= 6);
        }
    }
}

test "a bandit's mesh stays inside its bounds and near its peers' triangle counts" {
    var y = try Yard.open();
    defer y.close();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (std.enums.values(Breed)) |breed| {
        const budget: usize = if (breed == .bandit_lord) 2000 else 1400;
        for (0..foe_model.tuning(breed.kind()).blows.len) |move| {
            const f = y.meet(breed, 9);
            f.windUp(@intCast(move));
            for (0..50) |_| {
                for (0..4) |_| y.step();
                const pose = bandit.Pose.of(f, y.g.time);
                bandit.dress(pose, false, &mesh);
                _ = try fixture.expectMeshFits(&mesh, pose.bounds(), budget);
            }
        }
        const f = y.meet(breed, 9);
        game_foes.killFoe(&y.g, f, y.area);
        for (0..40) |_| {
            for (0..4) |_| y.step();
            const pose = bandit.Pose.of(f, y.g.time);
            bandit.dress(pose, false, &mesh);
            _ = try fixture.expectMeshFits(&mesh, pose.bounds(), budget);
        }
    }
}

test "the boss bar names Nikol and follows only him" {
    var y = try Yard.open();
    defer y.close();
    const f = y.meet(.bandit_lord, 5);
    y.g.foes[1] = .spawn(.bandit_cutthroat, v(2, 0, 0));
    y.g.foes[2] = .spawn(.bandit_crossbowman, v(-2, 0, 0));
    for (y.g.foes[1..3]) |*other| {
        other.state = .chase;
        other.hp = 1;
    }
    var meter = @import("hud_meters.zig").BossMeter{};
    _ = meter.update(&y.g);
    try std.testing.expectEqualStrings("Nikol, Bandit Lord", meter.name);
    try expectEqual(1, meter.health);
    f.hp = f.max_hp / 2;
    _ = meter.update(&y.g);
    try expectEqual(0.5, meter.health);
    f.hp = 0;
    meter = .{};
    _ = meter.update(&y.g);
    try expectEqual(null, meter.slot);
}

const purse = 203;

fn fallTo(y: *Yard, killer: Breed, move: u8, distance: f32) void {
    const f = y.meet(killer, distance);
    if (killer != .bandit_lord) y.g.foes[1] = .spawn(.bandit_lord, v(0, 0, -12));
    y.g.traveler.fragments = purse;
    y.g.traveler.bud = null;
    y.g.robbery = .{};
    y.g.death_age = 0;
    y.g.traveler.hp = 1;
    f.windUp(move);
    for (0..sim.ticksOf(3)) |_| if (y.g.state == .playing) y.step();
}

test "Nikol speaks before he takes his quarter, whichever bandit struck the hero down" {
    var y = try Yard.open();
    defer y.close();
    const Fall = struct { breed: Breed, move: u8 = 0, distance: f32 };
    for ([_]Fall{
        .{ .breed = .bandit_lord, .distance = 2.2 },
        .{ .breed = .bandit_lord, .move = foe_model.blowIndex(bandit.LordMove, .fissure), .distance = 6.5 },
        .{ .breed = .bandit_cutthroat, .distance = 1.3 },
        .{ .breed = .bandit_crossbowman, .distance = 7 },
    }) |fall| {
        errdefer std.debug.print("{s} {d}\n", .{ @tagName(fall.breed), fall.move });
        fallTo(&y, fall.breed, fall.move, fall.distance);
        try expectEqual(.dead, y.g.state);
        try expect(!y.g.canRise());
        var waited: usize = 0;
        while (!y.g.script.active) : (waited += 1) {
            try expect(waited < sim.ticksOf(game.fall_time));
            try expectEqual(purse, y.g.localBud().?.fragments);
            y.step();
        }
        const line = y.g.script.currentLine(&.{}).?;
        try std.testing.expectEqualStrings("Nikol", line.speaker.items());
        try std.testing.expectEqualStrings("Ahh, now what was this chump carryin'?", line.text.items());
        try expectEqual(.bandit_lord, line.portrait);
        y.finish(0.5);
        try expectEqual(purse, y.g.localBud().?.fragments);
        try expect(!y.g.canRise());
        y.g.script.choose(&.{}, 0);
        y.step();
        try expectEqual(purse - 51, y.g.localBud().?.fragments);
        try expect(y.g.canRise() and !y.g.readyToRise());
        y.finish(game.fall_time + game.death_hold + 0.1);
        try expect(y.g.readyToRise() and !y.g.script.active);
        try expectEqual(purse - 51, y.g.localBud().?.fragments);
        y.g.rise(y.area);
    }
}

test "Nikol leaves a hero alone who carries nothing, fell to something else or already beat him" {
    var y = try Yard.open();
    defer y.close();
    for (0..3) |i| {
        _ = y.meet(.bandit_cutthroat, 1.3);
        if (i != 2) y.g.foes[1] = .spawn(.bandit_lord, v(0, 0, -12));
        y.g.traveler.fragments = if (i == 0) 0 else purse;
        y.g.traveler.bud = null;
        y.g.traveler.hp = 1;
        if (i == 1) game_harm.hurt(&y.g, 1, .ongoing, y.area) else game_harm.receive(&y.g, &y.g.foes[0], 50, y.area);
        try expectEqual(.dead, y.g.state);
        try expect(y.g.canRise());
        y.finish(game.fall_time + game.death_hold + 0.1);
        try expect(y.g.readyToRise() and !y.g.script.active);
        if (i != 0) try expectEqual(purse, y.g.localBud().?.fragments);
        y.g.rise(y.area);
    }
}

test "Nikol rounds his quarter up and takes a last Fragment whole" {
    for ([_]u16{ 1, 3, 4, 5, 100, 65535 }, [_]u16{ 1, 1, 1, 2, 25, 16384 }) |carried, taken| try expectEqual(taken, game_robbery.cut(carried));
}

test "Nikol is a speaker with his own portrait" {
    const library = portraits.Shelf.bundled();
    const cast = library.cast(&map_script.robbery_line);
    try std.testing.expectEqualStrings("Nikol", cast.name);
    try expectEqual(.bandit_lord, cast.portrait.figure);
}
