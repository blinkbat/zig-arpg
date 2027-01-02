const std = @import("std");
const arena = @import("arena.zig");
const bandit = @import("bandit.zig");
const bandit_ai = @import("bandit_ai.zig");
const calc = @import("calc.zig");
const Ring = @import("fissure.zig").Ring;
const LordMove = bandit.LordMove;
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
    var reel = try Reel.open("REVERIE_BANDIT_FRAMES", calc.zero) orelse return;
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
        const pierce = breed == .bandit_lord and move == foe_model.blowIndex(LordMove, .earthpiercer);
        const distance = if (pierce) 0.90 * blow.reach else if (blow.near > 0) blow.near + 0.2 else if (blow.trigger > 0) 0.8 * blow.trigger else 0.68 * blow.reach;
        _ = y.swing(breed, @intCast(move), distance, calc.zero);
        try expect(y.lost() > 0);
        const round = breed == .bandit_lord and blow.zone.arc < 0;
        _ = y.swing(breed, @intCast(move), distance, (if (round) v(0, 0, 1.9) else v(2, 0, 0)).scale(size));
        try expectEqual(0, y.lost());
    };
}

test "Nikol reaches the hero pressed against him with every sword strike" {
    var y = try Yard.open();
    defer y.close();
    const contact = bandit.physique(.bandit_lord).girth() + arena.actor_radius;
    for (std.enums.values(LordMove)) |move| {
        const index = foe_model.blowIndex(LordMove, move);
        for ([_]f32{ -90, -30, 0, 30, 90, 180 }) |degrees| {
            const angle = std.math.degreesToRadians(degrees);
            const dodge = v(@sin(angle), 0, @cos(angle) - 1).scale(contact);
            _ = y.swing(.bandit_lord, index, contact, dodge);
            errdefer std.debug.print("{s} at {d} degrees\n", .{ @tagName(move), degrees });
            try expectEqual(@abs(degrees) <= 30 or (move == .sweep and @abs(degrees) == 90), y.lost() > 0);
        }
    }
}

test "Nikol mixes quick openers up close and can choose either long attack on approach" {
    var y = try Yard.open();
    defer y.close();
    var random = std.Random.DefaultPrng.init(37);
    const approach = foe_model.lord_blows.get(.stride_cleave).trigger;
    for ([_]f32{ 1.2, approach }) |distance| {
        var seen = std.EnumSet(LordMove).initEmpty();
        for (0..32) |_| {
            const f = y.meet(.bandit_lord, distance);
            f.bandit_motion.?.pause = 0;
            f.recharge = @splat(0);
            bandit_ai.pursue(f, y.g.pos, y.g.pos, distance, y.area, random.random());
            try expectEqual(.windup, f.state);
            seen.insert(f.currentMove(LordMove));
        }
        const expected: std.EnumSet(LordMove) = if (distance == approach)
            .initMany(&.{ .stride_cleave, .fissure })
        else
            .initMany(&.{ .cleave, .second_cleave, .sweep });
        try expect(seen.eql(expected));
    }
    for ([_]LordMove{ .second_cleave, .sweep }) |move| {
        try expect(foe_model.lord_blows.get(move).tell < 0.7 * foe_model.lord_blows.get(.cleave).tell);
    }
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

test "Nikol shakes the camera and pad at impact and along both fissures on a miss" {
    const area = try fixture.arenaWith(&.{});
    var y = Yard{ .area = area, .g = Game.fresh(area) };
    defer y.close();
    y.g.traveler.tips.skipPausing();
    for ([_]LordMove{ .fissure, .earthpiercer }) |move| {
        _ = y.swing(.bandit_lord, foe_model.blowIndex(LordMove, move), 7, v(1.5, 0, 0));
        const impact = y.g.feel.ground_jolt.?;
        try expectEqual(y.g.time, impact.began);
        try expect(impact.duration > @import("combat.zig").quake_during);
        try expect(y.g.feel.motor_low > 0.4 and y.g.feel.motor_high > 0);
        if (move == .earthpiercer) y.g.pos = y.g.fissure_rings.constSlice()[0].center.add(v(0, 0, 7));
        var pulses: usize = 0;
        var began = impact.began;
        var peak: f32 = 0;
        for (0..sim.ticksOf(1.9)) |_| {
            y.step();
            if (y.g.cameraKick()) |kick| peak = @max(peak, kick.length());
            const jolt = y.g.feel.ground_jolt orelse continue;
            if (jolt.began == began) continue;
            try expect(peak > 0.03);
            try expect(y.g.feel.shake > 0 and y.g.feel.motor_low > 0 and y.g.feel.motor_high > 0);
            began = jolt.began;
            peak = 0;
            pulses += 1;
        }
        try expectEqual(3, pulses);
        try expect(peak > 0.03);
        try expect(y.g.cameraKick() == null and y.g.feel.motor_low == 0 and y.g.feel.motor_high == 0);
        try expectEqual(0, y.lost());
    }
}

test "stunning Nikol before impact cancels either fissure and starts its cooldown" {
    var y = try Yard.open();
    defer y.close();
    for ([_]LordMove{ .fissure, .earthpiercer }) |move| {
        const f = y.meet(.bandit_lord, 6);
        f.recharge = @splat(0);
        f.hp = f.max_hp / 2;
        f.windUpMove(LordMove, move);
        while (f.attackProgress() < bandit.commitOf(f)) y.step();
        game_foes.dazeFoe(&y.g.traveler.passives, f, 1000);
        try expect(f.state == .stunned);
        try expect(!f.ready(LordMove, move));
        y.finish(1);
        try expectEqual(0, y.g.fissures.len);
        try expectEqual(0, y.g.fissure_rings.len);
        try expect(y.g.feel.ground_jolt == null);
        try expectEqual(0, y.lost());
    }
}

test "Nikol can choose Earthpiercer at any combat distance without extending the straight fissure" {
    const index = foe_model.blowIndex(LordMove, .earthpiercer);
    const ready = @import("foe_ai.zig").readyBlowsWithClearSight;
    for ([_]f32{ 1.5, 5, 12, 17 }) |distance| {
        const area = try fixture.arenaWith(&.{});
        var y = Yard{ .area = area, .g = Game.fresh(area) };
        defer y.close();
        y.g.traveler.tips.skipPausing();
        const f = y.meet(.bandit_lord, distance);
        errdefer std.debug.print("Earthpiercer at {d} units, state {s}\n", .{ distance, @tagName(f.state) });
        try expect(y.area.clearWalk(f.pos, y.g.pos));
        f.recharge = @splat(0);
        const far = distance > foe_model.lord_blows.get(.fissure).trigger;
        if (far) try expectEqual(0, ready(f, y.g.pos, distance, y.area).len);
        f.hp = f.max_hp / 2;
        const choices = ready(f, y.g.pos, distance, y.area);
        try expect(std.mem.indexOfScalar(u8, choices.constSlice(), index) != null);
        if (far) try expectEqual(1, choices.len);
        if (!far) f.recharge = @splat(60);
        f.recharge[index] = 0;
        f.bandit_motion.?.pause = 0;
        y.step();
        try expect(f.state == .windup and f.using(LordMove, .earthpiercer));
        while (f.state == .windup) y.step();
        try expectEqual(Ring.radii.len, y.g.fissure_rings.len);
        try expectEqual(0, y.g.fissures.len);
        try expect(std.mem.indexOfScalar(u8, ready(f, y.g.pos, distance, y.area).constSlice(), index) == null);
    }
}

test "Earthpiercer joins the available blows at half health and recharges independently" {
    var y = try Yard.open();
    defer y.close();
    const f = y.meet(.bandit_lord, 5);
    f.recharge = @splat(0);
    const index = foe_model.blowIndex(LordMove, .earthpiercer);
    const ready = @import("foe_ai.zig").readyBlowsWithClearSight;
    f.hp = f.max_hp / 2 + 1;
    try expect(std.mem.indexOfScalar(u8, ready(f, y.g.pos, 5, y.area).constSlice(), index) == null);
    f.hp -= 1;
    try expect(std.mem.indexOfScalar(u8, ready(f, y.g.pos, 5, y.area).constSlice(), index) != null);
    f.windUp(index);
    while (f.state == .windup) y.step();
    try expect(!f.ready(LordMove, .earthpiercer));
    try expect(f.ready(LordMove, .fissure));
    try expectEqual(0, y.g.fissures.len);
    try expectEqual(Ring.radii.len, y.g.fissure_rings.len);
    const center = y.g.fissure_rings.constSlice()[0].center;
    const tip = bandit.Pose.of(f, y.g.time).blades().get(0)[1];
    try expect(tip.y < 0 and calc.distXZ(center, tip) < 0.01);
    y.g.pos = calc.offsetXZ(center, f.face, Ring.radii[1]);
    y.finish(1.8);
    try expect(y.lost() > 0);
    y.finish(1);
    try expectEqual(0, y.g.fissure_rings.len);
}

test "Earthpiercer breaks three fixed rings in order with safe gaps and cover" {
    for ([_]bool{ false, true }) |covered| {
        const area = try fixture.arenaWith(if (covered) &.{.{ .kind = .iron_gate, .x = 0, .z = 4 }} else &.{});
        defer area.destroy();
        var g = Game.fresh(area);
        defer g.deinit();
        for ([_]f32{ 0, 1, 2, 3, 4, 5, 6, 7 }) |distance| {
            var rings = Ring.Pool{};
            Ring.launch(&rings, calc.zero, g.luck.random(), area);
            var hits: usize = 0;
            var breaks: usize = 0;
            for (0..sim.ticksOf(2.7)) |tick| {
                for (rings.slice()) |*ring| {
                    const before = g.fx.next_particle;
                    const target = @import("lantern_hazards.zig").Target{ .pos = v(0, 0, distance), .radius = arena.actor_radius, .vulnerable = true, .dodging = false };
                    const event = ring.advance(target.pos, target, area, &g.fx) orelse continue;
                    const source = event.tremor.?.at;
                    try expect(@abs(calc.distXZ(source, ring.center) - Ring.radii[ring.index]) < 0.12);
                    if (distance == Ring.radii[ring.index]) {
                        try expectEqual(!covered or distance == 2, calc.distXZ(source, target.pos) < 0.12);
                    }
                    try expectEqual(breaks, ring.index);
                    try expectEqual(sim.ticksOf(Ring.delay + Ring.interval * calc.number(breaks)), tick + 1);
                    try expect(before != g.fx.next_particle);
                    breaks += 1;
                    if (event.hit) |hit| {
                        try expectEqual(distance, Ring.radii[ring.index]);
                        try expect(hit.crushing and hit.away.z > 0.99);
                        hits += 1;
                    }
                }
            }
            try expectEqual(3, breaks);
            const exposed = distance == 2 or (!covered and (distance == 4 or distance == 6));
            try expectEqual(@as(usize, @intFromBool(exposed)), hits);
        }
    }
}

fn finishCut(y: *Yard, f: *foe_model.Foe, random: std.Random) !bool {
    f.timer = sim.tick;
    const prey = @import("foe_ai.zig").Prey{ .pos = y.g.pos, .radius = arena.actor_radius, .vulnerable = false };
    _ = bandit_ai.strike(f, prey, y.g.time, y.area, &y.g.fx, random);
    f.finishWindupIfDone();
    try expect(!bandit_ai.followUp(f, y.g.pos));
    f.timer *= 0.5;
    const far: f32 = if (f.bandit_motion.?.follow_up == .sweep) 4 else 8;
    try expect(!bandit_ai.followUp(f, v(0, 0, far)));
    return bandit_ai.followUp(f, y.g.pos);
}

test "Nikol varies the length of his cleave chain at half health and stops out of reach" {
    var y = try Yard.open();
    defer y.close();
    var random = std.Random.DefaultPrng.init(31);
    for ([_]bool{ false, true }) |second_phase| {
        var seen = [_]bool{false} ** 4;
        for (0..64) |_| {
            const f = y.meet(.bandit_lord, 3);
            if (second_phase) f.hp = f.max_hp / 2;
            f.windUpMove(LordMove, .cleave);
            var count: usize = 0;
            while (f.state == .windup) {
                try expect(count < seen.len);
                try expect(f.using(LordMove, if (count % 2 == 0) .cleave else .second_cleave));
                count += 1;
                if (!try finishCut(&y, f, random.random())) break;
            }
            seen[count - 1] = true;
        }
        try expectEqual([_]bool{ true, true, second_phase, second_phase }, seen);
    }
}

test "either opening cleave can stop, switch shoulders or end with a close sweep" {
    var y = try Yard.open();
    defer y.close();
    var random = std.Random.DefaultPrng.init(17);
    for ([_]LordMove{ .cleave, .second_cleave }) |first| {
        var stopped = false;
        var swept = false;
        var switched = false;
        for (0..32) |_| {
            const f = y.meet(.bandit_lord, 2);
            f.recharge = @splat(0);
            f.windUpMove(LordMove, first);
            if (!try finishCut(&y, f, random.random())) {
                stopped = true;
                continue;
            }
            if (f.using(LordMove, .sweep)) {
                swept = true;
            } else {
                try expect(f.using(LordMove, if (first == .cleave) .second_cleave else .cleave));
                switched = true;
            }
            try expect(!try finishCut(&y, f, random.random()));
        }
        try expect(stopped and swept and switched);
    }
}

test "Nikol carries each low finish into the next lift without losing the grip" {
    var y = try Yard.open();
    defer y.close();
    const chains = [_][]const LordMove{
        &.{ .stride_cleave, .second_cleave, .cleave, .second_cleave },
        &.{ .cleave, .sweep },
        &.{ .second_cleave, .sweep },
    };
    for (chains) |chain| {
        const f = y.meet(.bandit_lord, 4);
        f.hp = f.max_hp / 2;
        f.windUpMove(LordMove, chain[0]);
        for (chain[1..]) |next| try checkLift(&y, f, next);
    }
}

fn checkLift(y: *Yard, f: *foe_model.Foe, next: LordMove) !void {
    while (f.state == .windup) y.step();
    try expect(f.state == .recover);
    f.bandit_motion.?.follow_up = next;
    y.g.pos = calc.offsetXZ(f.pos, f.face, if (next == .sweep) 3 else 4);
    var last = bandit.Pose.of(f, y.g.time).blades().get(0);
    while (f.state == .recover or (f.state == .windup and f.attackProgress() < next.commit())) {
        y.step();
        const pose = bandit.Pose.of(f, y.g.time);
        const edge = pose.blades().get(0);
        errdefer std.debug.print("{s} {s} at {d}, grip {d} tip {d}\n", .{ @tagName(next), @tagName(f.state), f.attackProgress(), edge[0].distance(last[0]), edge[1].distance(last[1]) });
        try expect(edge[0].distance(last[0]) < 0.12 and edge[1].distance(last[1]) < 0.38);
        const body = pose.body();
        for (body.arms, pose.grips()) |arm, grip| try expect(body.tool[0].point(v(0, 0, grip)).distance(arm.end) < 0.03);
        last = edge;
    }
    try expect(f.state == .windup and f.using(LordMove, next));
}

test "Nikol loads each cut on its own side and raises Fissure straight up" {
    var y = try Yard.open();
    defer y.close();
    for (std.enums.values(LordMove)) |move| {
        const f = y.meet(.bandit_lord, 9);
        y.finish(0.3);
        f.windUpMove(LordMove, move);
        while (f.attackProgress() < 0.77 * move.commit()) y.step();
        while (f.attackProgress() < 0.94 * move.commit()) : (y.step()) {
            const body = bandit.Pose.of(f, y.g.time).body();
            const sword = body.tool[0];
            const point = sword.point(v(0, 0, bandit.greatsword_length));
            errdefer std.debug.print("{s} at {d}, point {any}, hand {any}\n", .{ @tagName(move), f.attackProgress(), point, sword.origin });
            switch (move) {
                .cleave => try expect(point.x < -0.50 and point.y > 2.3),
                .second_cleave => try expect(point.x > 0.50 and point.y > 2.3),
                .stride_cleave => try expect(point.x < -0.55 and point.z < -0.40),
                .sweep => try expect(point.x < -0.9 and point.y < body.head.origin.y + 0.15),
                .fissure => try expect(@abs(point.x) < 0.18 and point.y > 2.8 and sword.z.y > 0.96),
                .earthpiercer => try expect(sword.z.y < -0.80 and point.x < -0.40 and point.y > 0.15),
            }
        }
    }
}

test "Nikol sword and Earthpiercer CPU study" {
    const Study = @import("mesh_study.zig").SizedStudy("nikol", 420, 400);
    var reel = try Study.open("REVERIE_NIKOL_FRAMES", calc.zero) orelse return;
    defer reel.deinit();
    const area = try fixture.arenaWith(&.{});
    var y = Yard{ .area = area, .g = Game.fresh(area) };
    defer y.close();
    var body = paper.Mesh{};
    defer body.deinit();
    var floor = paper.Mesh{};
    defer floor.deinit();
    y.g.vision.everything = true;
    for (std.enums.values(LordMove)) |move| {
        if (move == .earthpiercer) reel.side.view = reel.play.view.scaled(0.42);
        const f = y.meet(.bandit_lord, 9);
        f.face = calc.heading(-0.62, 0);
        y.g.pos = f.face.scale(9);
        f.initMotion(y.area);
        f.bandit_motion.?.pause = 9;
        y.finish(0.3);
        f.windUpMove(LordMove, move);
        const blow = f.attack();
        const ticks = sim.ticksOf(blow.tell + blow.recover);
        var elapsed: usize = 0;
        for (0..30) |i| {
            const until = i * ticks / 29;
            while (elapsed < until) : (elapsed += 1) y.step();
            const pose = bandit.Pose.of(f, y.g.time);
            bandit.dress(pose, false, &body);
            _ = floor.start();
            for (fissure_art.posesOf(&y.g, null, y.area)) |crack| if (crack) |open| open.append(&floor);
            reel.frame(f.pos.add(v(0, 2.05, 0)));
            if (move == .earthpiercer) reel.side.center = calc.offsetXZ(f.pos, f.face, 1.5);
            try reel.add(&.{ &body, &floor }, false);
        }
    }
}

test "Earthpiercer and fissure keep the sword planted through the pull" {
    var y = try Yard.open();
    defer y.close();
    for ([_]LordMove{ .earthpiercer, .fissure }) |move| {
        const f = y.swing(.bandit_lord, foe_model.blowIndex(LordMove, move), 7, calc.zero);
        const edge = bandit.Pose.of(f, y.g.time).blades().get(0);
        while (f.state == .recover and f.recoverProgress() < bandit.Stuck.free) {
            const held = bandit.Pose.of(f, y.g.time).blades().get(0);
            errdefer std.debug.print("{s} at {d} drifted {d}\n", .{ @tagName(move), f.recoverProgress(), held[1].distance(edge[1]) });
            for (held, edge) |a, b| try expect(a.distance(b) < 0.015);
            y.step();
        }
        const along = edge[1].subtract(edge[0]).normalize();
        var tip = edge[1];
        while (f.state == .recover and tip.y < f.pos.y) : (y.step()) {
            const blade = bandit.Pose.of(f, y.g.time).blades().get(0);
            const slip = blade[1].subtract(edge[1]).crossProduct(along).length();
            errdefer std.debug.print("{s} at {d}, slip {d}, height {d}\n", .{ @tagName(move), f.recoverProgress(), slip, blade[1].y });
            try expect(slip < 0.015 and blade[1].y >= tip.y - 0.001);
            tip = blade[1];
        }
        try expect(tip.y >= f.pos.y and f.recoverProgress() < 0.77);
    }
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
        crack = .start(v(0, 0, 2), v(0, 0, 1), g.luck.random(), area);
        var pulses: usize = 0;
        while (crack.advance(null, area, &g.fx)) |step| {
            if (step.tremor != null) pulses += 1;
        }
        try expectEqual(@as(usize, if (covered) 0 else 3), pulses);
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
        bandit_ai.pursue(f, y.g.pos, y.g.pos, 7.5, area, y.g.luck.random());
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

test "the crossbowman sprints in short bursts, jogs while winded and the others never tire" {
    const burst = bandit_ai.crossbow_burst;
    var y = try Yard.open();
    defer y.close();
    for (std.enums.values(Breed)) |breed| {
        errdefer std.debug.print("{s}\n", .{@tagName(breed)});
        const build = bandit.physique(breed);
        const f = y.meet(breed, 3);
        const m = &f.bandit_motion.?;
        var sprinting: [2]usize = @splat(0);
        var jogging: usize = 0;
        for (0..sim.ticksOf(2 * burst.time + burst.rest)) |i| {
            f.state = .fleeing;
            f.pos = v(0, 0, 3);
            f.face = v(0, 0, 1);
            m.roll_wait = 9;
            const from = f.pos;
            _ = bandit_ai.evade(f, y.g.pos, null, y.area, y.g.luck.random(), &y.g.fx);
            bandit_ai.pursue(f, v(0, 0, 9), y.g.pos, 3, y.area, y.g.luck.random());
            const speed = calc.distXZ(from, f.pos) / sim.tick;
            if (speed > build.jog + 0.01) sprinting[@intFromBool(i > sim.ticksOf(burst.time + 0.5 * burst.rest))] += 1;
            if (@abs(speed - build.jog) < 0.01) jogging += 1;
        }
        if (breed == .bandit_crossbowman) {
            for (sprinting) |ticks| try std.testing.expectApproxEqAbs(calc.number(sim.ticksOf(burst.time)), calc.number(ticks), 2);
            try std.testing.expectApproxEqAbs(calc.number(sim.ticksOf(burst.rest)), calc.number(jogging), 2);
        } else try expectEqual(0, jogging);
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

test "both hands stay on the greatsword through every swing and recovery" {
    var y = try Yard.open();
    defer y.close();
    for (std.enums.values(LordMove)) |move| {
        const f = y.meet(.bandit_lord, 9);
        y.finish(0.3);
        f.windUpMove(LordMove, move);
        while (f.state == .windup or f.state == .recover) : (y.step()) {
            const pose = bandit.Pose.of(f, y.g.time);
            const b = pose.body();
            const sword = b.tool[0];
            const hood = b.head.point(v(0, 0.15, 0));
            const along = std.math.clamp(hood.subtract(sword.origin).dotProduct(sword.z), bandit.pommel, bandit.greatsword_length);
            errdefer std.debug.print("{s} {s} at {d}\n", .{ @tagName(move), @tagName(f.state), f.timer });
            try expect(sword.point(v(0, 0, along)).distance(hood) > 0.18);
            if (f.attackProgress() >= 0.25) {
                for (b.arms, pose.grips()) |arm, grip| try expect(sword.point(v(0, 0, grip)).distance(arm.end) < 0.03);
            }
        }
    }
}

test "Nikol plants his lead boot before each cleave and holds it through impact" {
    var y = try Yard.open();
    defer y.close();
    for ([_]LordMove{ .cleave, .second_cleave, .stride_cleave }) |move| {
        for ([_]f32{ 1.4, 9 }) |distance| {
            const f = y.meet(.bandit_lord, distance);
            y.finish(0.3);
            f.windUpMove(LordMove, move);
            while (f.state == .windup and f.timer > 0.055) y.step();
            const plant = bandit.Pose.of(f, y.g.time).soles()[1];
            while (f.state == .windup or (f.state == .recover and f.recoverProgress() < 0.12)) : (y.step()) {
                const pose = bandit.Pose.of(f, y.g.time);
                errdefer std.debug.print("{s} at {d} range, {s} at {d}, boot {any} from {any}\n", .{ @tagName(move), distance, @tagName(f.state), f.timer, pose.soles()[1], plant });
                try expect(pose.boot(1).origin.y < 0.001);
                try expect(pose.soles()[1].distance(plant) < 0.005);
                try expect(pose.body().pelvis.origin.y > 0.56);
            }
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

test "Nikol braces his boots the same way whichever way he faces" {
    var ahead: [2][240]V = undefined;
    for ([_]f32{ 0, 0.5 * std.math.pi, std.math.pi }) |yaw| {
        var f = foe_model.Foe.spawn(.bandit_lord, calc.zero);
        f.face = calc.heading(yaw, 0);
        f.bandit_motion = .init(&f);
        f.windUpMove(LordMove, .sweep);
        for (0..ahead[0].len) |i| {
            stepBandit(&f, if (i < 120) 2 else 0);
            for (&f.bandit_motion.?.soles, &ahead) |*sole, *track| {
                const away = sole.at.subtract(f.pos);
                const at = v(calc.dotXZ(away, calc.rightXZ(f.face)), sole.at.y, calc.dotXZ(away, f.face));
                if (yaw == 0) track[i] = at else try expect(at.distance(track[i]) < 0.005);
            }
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
