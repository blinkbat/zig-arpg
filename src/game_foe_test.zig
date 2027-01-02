const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const game_attack = @import("game_attack.zig");
const game_bodies = @import("game_bodies.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_rest = @import("game_rest.zig");
const foe_model = @import("foe.zig");
const targeting = @import("targeting.zig");
const fungal = @import("fungal_warden.zig");
const projectiles = @import("projectile.zig");
const ailment_model = @import("ailments.zig");
const game_fixture = @import("game_fixture.zig");
const foe_ai = @import("foe_ai.zig");
const arena = @import("arena.zig");
const hero_action = @import("hero_action.zig");
const calc = @import("calc.zig");
const centipede = @import("twinned_centipede.zig");
const centipede_ai = @import("centipede_ai.zig");
const foe_kind = @import("foe_kind.zig");
const fx = @import("fx.zig");
const imp = @import("fire_imp.zig");
const hazard_model = @import("lantern_hazards.zig");
const hero_motion = @import("hero_motion.zig");
const mother_lantern = @import("mother_lantern.zig");
const spitter = @import("spine_spitter.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");
const world_file = @import("world.zig");

const Game = game.Game;
const Blockers = game_bodies.Blockers;
const Centipede = foe_model.Centipede;
const Flight = projectiles.Flight;
const Foe = foe_model.Foe;
const FoeKind = foe_model.FoeKind;
const FoeState = foe_model.FoeState;
const FoeTrail = game.FoeTrail;
const GasCloud = ailment_model.GasCloud;
const GolemBlow = foe_model.GolemBlow;
const Spine = projectiles.Spine;
const V = rl.Vector3;
const advance = game_fixture.advance;
const aggro_range = foe_ai.aggro_range;
const block_cost = hero_action.block_cost;
const burrow_yard = game_fixture.burrow_yard;
const corpse_fade = foe_model.corpse_fade;
const distXZ = calc.distXZ;
const foeSpacing = foe_ai.foeSpacing;
const foe_slots = foe_kind.slots;
const hit_buildup = ailment_model.hit_buildup;
const leash_grace = foe_ai.leash_grace;
const leash_radius = foe_ai.leash_radius;
const light_strike = hero_action.light_strike;
const loadedArena = game_fixture.loadedArena;
const max_hp = hero_action.max_hp;
const offset = calc.offsetXZ;
const quick_shot = hero_action.quick_shot;
const return_timeout = foe_ai.return_timeout;
const separate = game_bodies.separate;
const spine_blow = foe_model.spine_blow;
const stagger_time = combat.stagger_time;
const terrain = arena.terrain;
const tick = sim_time.tick;
const ticksOf = sim_time.ticksOf;
const torso_y = combat.torso_y;
const trail_fraction = game.trail_fraction;
const tuning = foe_model.tuning;
const v = V.init;
const zero = calc.zero;

test "foes turn through a reversal before committing a hop or strike" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, -0.95) }, area);
    defer g.deinit();
    g.clearFoes();
    for ([_]FoeKind{ .pib, .slime, .slime_half, .slime_quarter, .golem, .larva, .skeleton_warrior, .mimic, .sporeling, .bloat, .regal_slime }) |kind| {
        var f = Foe.spawn(kind, zero);
        f.state = .chase;
        f.warp.wait = 1;
        f.flight_choice = 1;
        g.pos.z = if (kind == .bloat) -2.2 else -0.95;
        const limit = f.tune().steer.rate() * tick;
        for (0..ticksOf(0.5)) |i| {
            const before = f.face;
            game_foes.advanceFoe(&g, &f, area);
            const angle = @abs(calc.angleXZ(before, f.face));
            try std.testing.expect(angle <= limit + 0.00001);
            if (i == 0) try std.testing.expect(angle > 0 and f.face.z > 0);
            if (f.face.z < -0.96) break;
            try std.testing.expect(f.state == .chase and f.hop_height == 0);
        } else return error.FailedToTurn;
    }
}

test "a charge turns during its tell and holds its heading after launch" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, -3) }, area);
    defer g.deinit();
    g.clearFoes();
    for ([_]FoeKind{ .pib, .golem }) |kind| {
        var f = Foe.spawn(kind, zero);
        f.state = .chase;
        g.pos = v(0, 0, -3);
        for (0..ticksOf(f.tune().dash.?.tell) + 2) |_| {
            const before = f.face;
            game_foes.advanceFoe(&g, &f, area);
            try std.testing.expect(f.state == .crouch or f.state == .dash);
            try std.testing.expect(@abs(calc.angleXZ(before, f.face)) <= f.tune().steer.rate() * tick + 0.00001);
            if (f.state == .dash) break;
        } else return error.FailedToLaunch;
        try std.testing.expectEqual(v(0, 0, -1), f.face);
        g.pos = v(3, 0, 0);
        game_foes.advanceFoe(&g, &f, area);
        try std.testing.expectEqual(v(0, 0, -1), f.face);
    }
}

test "foe trails retain the full slam after wraparound without reserving history for flies" {
    var foe = Foe.spawn(.golem, zero);
    foe.windUp(GolemBlow.slam.index());
    var history = FoeTrail{};
    const duration = trail_fraction * foe.attack().tell;
    try std.testing.expect(history.samples.len < ticksOf(trail_fraction * foe_model.toad_blows.get(.flies).tell));
    for (0..history.samples.len * 2 + 1) |_| {
        history.record(&foe);
        foe.pos.x += 1;
    }
    try std.testing.expectApproxEqAbs(foe.pos.x - duration / tick, history.previous(&foe, duration).pos.x, 0.0001);
}

test "rewinding a moving foe uses its earlier root and heading" {
    var foe = Foe.spawn(.golem, v(2, 0, 3));
    foe.windUp(GolemBlow.slam.index());
    var history = FoeTrail{};
    history.record(&foe);
    foe.pos.x += 2;
    foe.face = v(1, 0, 0);
    const halfway = history.previous(&foe, tick / 2);
    try std.testing.expectEqual(v(3, 0, 3), halfway.pos);
    try std.testing.expectApproxEqAbs(halfway.face.x, halfway.face.z, 1e-6);
    const previous = history.previous(&foe, tick);
    try std.testing.expectEqual(v(2, 0, 3), previous.pos);
    try std.testing.expectEqual(v(0, 0, 1), previous.face);
}

test "replacing foes clears lingering gas and lantern roots" {
    var yard = world_file.World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.gas[0] = .{ .pos = zero, .remaining = 1 };
    g.hazards.root = 1;
    g.placeFoes(&.{}, area);
    try std.testing.expect(g.gas[0].remaining == 0 and !g.hazards.rooted());
}

test "twinned centipede bites with either head and commits a lunge along its heading" {
    var yard = world_file.World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const f = &g.foes[0];
    for ([_]centipede.End{ .front, .back }) |end| {
        f.* = .spawn(.twinned_centipede, zero);
        f.centipede_motion = Centipede.init(f, area);
        f.centipede_motion.?.burrow = .surface;
        f.state = .chase;
        const c = &f.centipede_motion.?;
        const head = end.frame(&c.body);
        g.pos = offset(head.pos, head.face, 0.82);
        g.traveler.hp = g.traveler.stats.maxHp();
        g.feel.flash = 0;
        g.current.action = .idle;
        centipede_ai.chase(f, g.pos, g.pos, area, g.luck.random());
        try std.testing.expectEqual(end, c.lead);
        try std.testing.expectEqual(FoeState.windup, f.state);
        for (0..ticksOf(f.attack().tell) + 1) |i| {
            if (f.state != .windup) break;
            const snap = centipede.snapProgress(1 - calc.ramp(f.timer - tick, 0, f.attack().tell), false);
            const hp = g.traveler.hp;
            game_foes.centipedeStrike(&g, f, area);
            if (snap < centipede.snap_hit_progress) try std.testing.expectEqual(hp, g.traveler.hp);
            if (hp != g.traveler.hp) try std.testing.expect(@as(f32, @floatFromInt(i + 1)) * tick >= 0.6);
        }
        try std.testing.expectEqual(g.traveler.stats.maxHp() - Centipede.blows.get(.bite).damage, g.traveler.hp);
        try std.testing.expectEqual(head.pos, f.centipedeHead().pos);
    }

    for ([_]struct { distance: f32, sidestep: bool = false }{
        .{ .distance = 1.1 },
        .{ .distance = 1.2 },
        .{ .distance = 2.1 },
        .{ .distance = 3.65 },
        .{ .distance = 2.1, .sidestep = true },
    }) |attempt| {
        errdefer std.debug.print("charge from {d:.2}, sidestep {}\n", .{ attempt.distance, attempt.sidestep });
        f.* = .spawn(.twinned_centipede, zero);
        f.centipede_motion = Centipede.init(f, area);
        f.centipede_motion.?.burrow = .surface;
        f.state = .chase;
        const head = f.centipedeHead();
        g.pos = offset(head.pos, f.face, attempt.distance);
        g.traveler.hp = g.traveler.stats.maxHp();
        g.feel.flash = 0;
        g.current.action = .idle;
        centipede_ai.chase(f, g.pos, g.pos, area, g.luck.random());
        try std.testing.expectEqual(FoeState.windup, f.state);
        try std.testing.expectEqual(Centipede.blows.get(.lunge).damage, f.attack().damage);
        if (attempt.sidestep) g.pos.x += 1.3;
        var bursts: usize = 0;
        for (0..ticksOf(f.attack().tell) + 1) |_| {
            if (f.state != .windup) break;
            const before = f.centipedeHead().pos;
            const progress = 1 - calc.ramp(f.timer - tick, 0, f.attack().tell);
            const snap = centipede.snapProgress(progress, true);
            const hp = g.traveler.hp;
            game_foes.centipedeStrike(&g, f, area);
            const step = distXZ(before, f.centipedeHead().pos);
            if (progress <= centipede.charge_launch_progress) try std.testing.expectEqual(head.pos, f.centipedeHead().pos);
            if (step > arena.touch_eps) bursts += 1;
            try std.testing.expect(step < 10 * tick);
            if (snap < centipede.snap_hit_progress) try std.testing.expectEqual(hp, g.traveler.hp);
        }
        try std.testing.expect(bursts > ticksOf(0.4));
        try std.testing.expectApproxEqAbs(head.pos.z + Centipede.blows.get(.lunge).lunge, f.centipedeHead().pos.z, 0.0001);
        try std.testing.expectEqual(head.pos.x, f.centipedeHead().pos.x);
        try std.testing.expectEqual(g.traveler.stats.maxHp() - if (attempt.sidestep) @as(u8, 0) else Centipede.blows.get(.lunge).damage, g.traveler.hp);
    }
    const tail = f.centipede_motion.?.body[centipede.End.back.index(0)];
    try std.testing.expect(projectiles.foeContact(tail.add(v(-1, 0.4, 0)), tail.add(v(1, 0.4, 0)), f, area) != null);
}

test "ranged hits drip hemolymph from the contacted centipede segment" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for ([_]bool{ false, true }) |spell| {
        g.clearFoes();
        g.fx = .{};
        const f = &g.foes[0];
        f.* = .spawn(.twinned_centipede, zero);
        f.centipede_motion = Centipede.init(f, area);
        const c = &f.centipede_motion.?;
        c.burrow = .surface;
        for (&c.body, 0..) |*joint, i| joint.* = v(0, 0, @as(f32, @floatFromInt(i)) * centipede.spacing - centipede.middle * centipede.spacing);
        const tail = c.body[c.body.len - 1];
        g.pos = f.pos.add(v(-3, 0, 0));
        const flight = Flight{ .tip = tail.add(v(-centipede.girth - 0.1, 0.4, 0)), .dir = v(1, 0, 0) };
        const hp = f.hp;
        if (spell) {
            g.firebolts = .{};
            g.firebolts.appendAssumeCapacity(.{ .flight = flight, .damage = 1 });
            game_projectiles.advanceFirebolts(&g, area, true);
            try std.testing.expectEqual(hp, f.hp);
            try std.testing.expect(g.firebolts.constSlice()[0].flight.distance < 0.1);
            game_projectiles.advanceFirebolts(&g, area, true);
            try std.testing.expectApproxEqAbs(@as(f32, 0.1), g.firebolts.constSlice()[0].flight.distance, 0.001);
        } else {
            g.shots = .{};
            g.shots.appendAssumeCapacity(.{ .flight = flight, .shot = &quick_shot });
            game_projectiles.advanceArrows(&g, area, true);
        }
        try std.testing.expect(f.hp < hp);
        var drips: usize = 0;
        for (&g.fx.particles) |*particle| {
            if (particle.kind != .hemolymph or particle.velocity.y >= 0) continue;
            try std.testing.expectApproxEqAbs(tail.z, particle.pos.z, 0.16);
            drips += 1;
        }
        try std.testing.expectEqual(@as(usize, 4), drips);
    }
}

test "junkyard dogs alternate rest and short walks until they spot the hero" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(10, 0, 10);
    for ([_]FoeKind{ .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .larva }) |kind| {
        var f = Foe.spawn(kind, zero);
        const initial = f.pos;
        const luck = g.luck;
        for (0..ticksOf(2)) |_| game_foes.advanceFoe(&g, &f, area);
        try std.testing.expectEqual(initial, f.pos);
        try std.testing.expectEqual(v(0, 0, 1), f.face);
        var walked = false;
        var still: usize = 0;
        for (0..ticksOf(30)) |_| {
            const before = f.pos;
            game_foes.advanceFoe(&g, &f, area);
            try std.testing.expect(f.state == .idle and f.climb == null);
            try std.testing.expect(distXZ(f.pos, f.home) <= foe_ai.Wander.radius);
            try std.testing.expectEqual(initial.y, f.pos.y);
            if (distXZ(f.pos, initial) > 0.3) walked = true;
            if (!walked) continue;
            if (std.meta.eql(before, f.pos)) {
                still += 1;
            } else if (still >= ticksOf(2)) break else still = 0;
        } else return error.MissingSecondWalk;
        try std.testing.expect(f.stride > 0 and f.wander.active());
        try std.testing.expectEqualDeep(luck, g.luck);
        g.pos = offset(f.pos, f.face, 2);
        g.pos.y = 0;
        const at = f.pos;
        game_foes.advanceFoe(&g, &f, area);
        try std.testing.expect(f.state == .chase and !f.wander.active());
        try std.testing.expectEqual(at, f.pos);
        g.pos = v(10, 0, 10);
    }
}

test "flying junkyard dogs drift over a pond without changing altitude" {
    var map = world_file.World{};
    defer map.deinit();
    var cells = terrain.Window.around(5, 0, 2, 2).cells();
    while (cells.next()) |cell| {
        map.terrain.levels.put(cell, -1);
        map.terrain.water.put(cell, 0);
    }
    const area = try loadedArena(&map);
    defer area.destroy();
    var f = Foe.spawn(.bloat, area.grounded(v(5, 0, 0)));
    try std.testing.expect(f.pos.y < area.flightFloor(f.pos));
    f.wander.goal = offset(f.pos, f.face, 0.8);
    const next = foe_ai.wanderStep(&f, area).?;
    try std.testing.expect(next.z > f.pos.z);
    try std.testing.expectEqual(f.pos.y, next.y);
}

test "junkyard dogs stop at a ramp or drop before their walking height changes" {
    var map = world_file.World{};
    defer map.deinit();
    terrain.paint(&map, -10, 10, 2, 10, 1);
    _ = try map.add(.{ .kind = .ramp, .x = 0, .z = 2, .yaw = 90, .shape = .{ .w = 1.5, .d = 1 } });
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]V{ v(0, 0, 0.3), v(0, terrain.step, 3.7), v(4, terrain.step, 2.25) }) |home| {
        for ([_]FoeKind{ .pib, .bloat }) |kind| {
            var f = Foe.spawn(kind, home);
            f.face = v(0, 0, if (home.y == 0) 1 else -1);
            const goal = offset(home, f.face, 1.1);
            try std.testing.expect(area.walkingHeight(goal) != home.y);
            f.wander.goal = goal;
            for (0..ticksOf(2)) |_| {
                f.pos = foe_ai.wanderStep(&f, area) orelse break;
                try std.testing.expectEqual(home.y, area.walkingHeight(f.pos));
            }
            try std.testing.expect(f.wander.goal == null and distXZ(f.pos, goal) > 0.4);
        }
    }
}

test "a wanderer checks the final slot and ignores a fallen blocker in the same tick" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game{};
    defer g.deinit();
    g.holdFoes(0);
    const walker = &g.foes[0];
    walker.* = .spawn(.pib, zero);
    const goal = v(0, 0, 1);
    walker.wander.goal = goal;
    const blocker = &g.foes[foe_slots - 1];
    blocker.* = .spawn(.pib, v(0, 0, 0.2));
    var peers = foe_ai.Peers{ .slots = g.foes };
    game_foes.wander(walker, area, &peers);
    try std.testing.expect(walker.wander.goal == null and walker.pos.z == 0);
    blocker.hp = 0;
    walker.wander.goal = goal;
    game_foes.wander(walker, area, &peers);
    try std.testing.expect(walker.pos.z > 0);
}

test "a crowd reserves room for every slime quarter" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game{};
    defer g.deinit();
    const spawns: [foe_slots / FoeKind.slime.slotsNeeded() + 1]arena.Spawn = @splat(.{ .kind = .slime, .pos = zero });
    g.placeFoes(&spawns, area);
    try std.testing.expect(g.foes.len >= arena.spawnSlotsNeeded(&spawns));
    try std.testing.expectEqual(g.foes.len, g.foe_trails.len);
}

test "the bestiary waits for the last piece of each separate slime" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game{};
    defer g.deinit();
    g.placeFoes(&.{
        .{ .kind = .slime, .pos = zero },
        .{ .kind = .slime, .pos = v(4, 0, 0) },
    }, area);
    var halves: [2]usize = undefined;
    for (&halves, 0..) |*half, i| {
        g.foes[i].hp = 40;
        half.* = game_foes.split(&g, i, v(0, 0, 1), area).?;
    }
    for (0..2) |i| game_foes.defeat(&g, &g.foes[i], area);
    try std.testing.expectEqual(0, g.traveler.bestiary.kills(.slime));
    g.foes[halves[0]].hp = 8;
    const quarter = game_foes.split(&g, halves[0], v(0, 0, 1), area).?;
    game_foes.defeat(&g, &g.foes[halves[0]], area);
    try std.testing.expectEqual(0, g.traveler.bestiary.kills(.slime));
    game_foes.defeat(&g, &g.foes[halves[1]], area);
    try std.testing.expectEqual(1, g.traveler.bestiary.kills(.slime));
    game_foes.defeat(&g, &g.foes[quarter], area);
    try std.testing.expectEqual(2, g.traveler.bestiary.kills(.slime));
}

test "a poison split beyond a healer's cached peers takes its turn in the same tick" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game{ .pos = v(0, 0, 4) };
    defer g.deinit();
    g.placeFoes(&.{
        .{ .kind = .regal_slime, .pos = v(-8, 0, 0), .ai = .idle_neutral },
        .{ .kind = .slime, .pos = zero },
    }, area);
    const slime = &g.foes[1];
    slime.hp = slime.max_hp / 2;
    slime.weapon_ailments.poison.start(.{ .per_second = 3, .duration = 8 });
    slime.weapon_ailments.poison.debt.owed = sim_time.ticks_per_second - 1;
    game_foes.advanceFoes(&g, area);
    try std.testing.expectEqual(.slime_half, g.foes[2].kind);
    try std.testing.expectEqual(game_foes.split_reel - tick, g.foes[2].timer);
}

test "Mother Lantern extends a cached peer range when her brood fills a later slot" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game{ .pos = v(0, 0, 4) };
    defer g.deinit();
    g.holdFoes(0);
    const mother = &g.foes[0];
    mother.* = .spawn(.mother_lantern, zero);
    mother.initMotion(area);
    mother.lantern_motion.?.brood_due = tick / 2;
    for (1..foe_slots - 1) |i| g.pending_foes.set(i);
    var peers = foe_ai.Peers{ .slots = g.foes };
    try std.testing.expectEqual(@as(usize, 1), peers.occupied().len);
    var smoke = @import("game_surroundings.zig").Smoke{};
    game_foes.stepFoe(&g, mother, area, &peers, &smoke);
    try std.testing.expect(g.foes[foe_slots - 1].summoner != null);
    try std.testing.expectEqual(@as(usize, foe_slots), peers.occupied().len);
}

test "a regal slime poisoned to death at any depth of its warp surfaces as a corpse" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    const Warp = @import("slime.zig").Warp;
    for ([_]f32{ 0.8 * Warp.windup, Warp.windup + Warp.under / 2, Warp.windup + Warp.under + 0.2 * Warp.rise }) |moment| {
        var g = game_fixture.loneFoe(.regal_slime, 2.4, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.state = .chase;
        for (0..ticksOf(moment)) |_| g.update(.{}, area);
        try std.testing.expect(f.warp.active() and f.sink() > 0);
        f.hp = 1;
        f.weapon_ailments.poison.start(.{ .per_second = 3, .duration = 8 });
        f.weapon_ailments.poison.debt.owed = sim_time.ticks_per_second - 1;
        g.update(.{}, area);
        try std.testing.expect(f.hp == 0 and f.slain != null);
        var sink = f.sink();
        while (sink > 0) {
            g.update(.{}, area);
            try std.testing.expect(f.sink() < sink and f.corpseShown() == 1);
            sink = f.sink();
        }
        try std.testing.expectEqual(1, f.bodyShown());
    }
}

test "a mimic poisoned to death after closing stays a shut chest" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    const Pose = @import("mimic.zig").Pose;
    var g = game_fixture.loneFoe(.mimic, 12, area);
    defer g.deinit();
    const f = &g.foes[0];
    try std.testing.expect(f.disguised());
    var last = Pose.of(f, g.time);
    f.hp = 1;
    f.weapon_ailments.poison.start(.{ .per_second = 3, .duration = 8 });
    for (0..ticksOf(1.2)) |_| {
        g.update(.{}, area);
        const now = Pose.of(f, g.time);
        try std.testing.expect(now.reveal == 0 and now.unfurl == 0 and now.scale == last.scale);
        try std.testing.expect(@abs(now.peek - last.peek) < 0.25);
        last = now;
    }
    try std.testing.expect(f.hp == 0 and f.slain != null);
}

test "a brood born beyond a healer's cached peers takes its turn in the same tick" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game{ .pos = v(0, 0, 4) };
    defer g.deinit();
    g.holdFoes(0);
    g.foes[0] = .spawn(.regal_slime, v(-8, 0, 0));
    g.foes[0].ai = .idle_neutral;
    const mother = &g.foes[1];
    mother.* = .spawn(.mother_lantern, zero);
    mother.initMotion(area);
    mother.lantern_motion.?.brood_due = tick / 2;
    for (2..foe_slots - 1) |i| g.pending_foes.set(i);
    game_foes.advanceFoes(&g, area);
    const child = &g.foes[foe_slots - 1];
    try std.testing.expect(child.summoner != null and child.idle_weight != null);
}

test "the first cave Pib stays hidden until aggro and a neutral Pib waits for a hit" {
    var map = try map_bundle.loadBundled(map_bundle.first_cave);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const index = area.firstSpawn(.pib).?;
    const f = &g.foes[index];
    const home = f.pos;
    const face = f.face;
    try std.testing.expect(f.ai == .idle);
    for (0..ticksOf(15)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(home, f.pos);
    try std.testing.expectEqual(face, f.face);
    try std.testing.expect(f.state == .idle);
    g.pos = offset(home, face, 0.8);
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state == .chase);
    f.* = .fromSpawn(.{ .kind = .pib, .pos = home, .ai = .idle_neutral });
    for (0..ticksOf(10)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state == .idle and std.meta.eql(home, f.pos));
    game_attack.landWeaponHit(&g, index, light_strike.hit, 5, f.ownBody(), g.face, .hit, area);
    try std.testing.expect(f.state == .stagger);
    for (0..ticksOf(stagger_time)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state == .chase);
}

test "night sleepers stop wandering, wake up close and stay alert until they return home" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for ([_]FoeKind{ .pib, .spine_spitter }) |kind| {
        g.vision.setPhase(vision.midnight, null);
        g.pos = v(0, 0, 3);
        var f = Foe.spawn(kind, zero);
        f.wander.goal = v(0, 0, 1);
        f.idle_weight = 0;
        for (0..ticksOf(0.2)) |_| game_foes.advanceFoe(&g, &f, area);
        try std.testing.expect(f.sleep_weight > 0 and f.sleep_weight < 1);
        for (0..ticksOf(8)) |_| game_foes.advanceFoe(&g, &f, area);
        try std.testing.expect(f.state == .idle and f.sleep_weight == 1 and !f.wander.active());
        try std.testing.expectEqual(zero, f.pos);
        if (kind == .spine_spitter) {
            const shell = f.spitterPose(0);
            try std.testing.expect(shell.retract == 1 and shell.muzzle().z < 0);
        }
        g.pos.z = if (kind == .pib) 1.4 else 1.9;
        game_foes.advanceFoe(&g, &f, area);
        try std.testing.expectEqual(FoeState.chase, f.state);
        g.pos.z = 8;
        game_foes.advanceFoe(&g, &f, area);
        try std.testing.expect(f.sleep_weight > 0 and f.sleep_weight < 1);
        for (0..ticksOf(0.3)) |_| game_foes.advanceFoe(&g, &f, area);
        try std.testing.expect(f.state == .chase and f.sleep_weight == 0 and f.pos.z > 0);

        f = Foe.spawn(kind, zero);
        g.pos.z = 3;
        for (0..ticksOf(1)) |_| game_foes.advanceFoe(&g, &f, area);
        g.vision.setPhase(vision.noon, null);
        game_foes.advanceFoe(&g, &f, area);
        try std.testing.expectEqual(FoeState.chase, f.state);
    }
}

test "night sleepers respect cover and neutral placements" {
    var map = world_file.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .wall, .x = 0, .z = 0.7, .shape = .{ .w = 2, .d = 0.2, .top = 2 } });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    for ([_]FoeKind{ .pib, .spine_spitter }) |kind| {
        var f = Foe.spawn(kind, zero);
        g.pos = v(0, 0, 1.4);
        for (0..ticksOf(1)) |_| game_foes.advanceFoe(&g, &f, area);
        try std.testing.expect(f.state == .idle and f.sleep_weight == 1);
        f.ai = .idle_neutral;
        g.pos.z = -1;
        game_foes.advanceFoe(&g, &f, area);
        try std.testing.expectEqual(FoeState.idle, f.state);
    }
    var slime = Foe.spawn(.slime, zero);
    g.pos.z = -3;
    game_foes.advanceFoe(&g, &slime, area);
    try std.testing.expectEqual(FoeState.chase, slime.state);
}

test "resting bloats open their eyes and resting spine spitters unfurl when they spot the hero" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const pose = @import("figure_pose.zig");
    g.pos = v(0, 0, 3);
    var bloat = Foe.spawn(.bloat, zero);
    var snail = Foe.spawn(.spine_spitter, zero);
    const rest = snail.spitterPose(0);
    try std.testing.expectEqual(@as(f32, 1), pose.bloatPose(bloat, 0).shut);
    try std.testing.expectEqual(@as(f32, 1), rest.retract);
    try std.testing.expect(rest.releaseMuzzle().z > rest.muzzle().z + 0.4);
    game_foes.advanceFoe(&g, &bloat, area);
    game_foes.advanceFoe(&g, &snail, area);
    try std.testing.expect(bloat.state == .chase and snail.state == .chase);
    try std.testing.expect(bloat.idleBlend() > 0 and bloat.idleBlend() < 1);
    try std.testing.expect(snail.idleBlend() > 0 and snail.idleBlend() < 1);
    for (0..ticksOf(0.22)) |_| {
        game_foes.advanceFoe(&g, &bloat, area);
        game_foes.advanceFoe(&g, &snail, area);
    }
    try std.testing.expectEqual(@as(f32, 0), pose.bloatPose(bloat, 1).shut);
    try std.testing.expectEqual(@as(f32, 0), snail.spitterPose(1).retract);
}

test "a hit interrupts a centipede diving to rest outside ambush range" {
    var map = try map_format.parse(burrow_yard);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    c.enter(.surface);
    f.headHome();
    game_foes.advanceFoe(&g, f, area);
    for (0..ticksOf(centipede.dive_time / 4)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(c.resting_dive and !f.buried());
    game_attack.landWeaponHit(&g, 0, hero_action.light_strike.hit, 1, f.ownBody(), g.face, .hit, area);
    for (0..ticksOf(centipede.dive_time + centipede.rise_time)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state == .chase and c.burrow == .surface);
    try std.testing.expectEqual(f.max_hp - 1, f.hp);
    try std.testing.expectEqual(Centipede.mend_limit, c.mends_left);
}

test "a returning centipede burrows to rest without healing or using a charge" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(8, 0, 8);
    var f = Foe.spawn(.twinned_centipede, zero);
    f.centipede_motion = .init(&f, area);
    const c = &f.centipede_motion.?;
    c.enter(.surface);
    f.hp = @max(f.max_hp / 2, 1);
    const life = f.hp;
    f.headHome();
    game_foes.advanceFoe(&g, &f, area);
    try std.testing.expect(f.state == .idle and c.burrow == .diving);
    for (0..ticksOf(centipede.dive_time / 2)) |_| game_foes.advanceFoe(&g, &f, area);
    try std.testing.expect(f.bodyShown() > 0 and f.sink() > 0 and f.sink() < 1);
    try std.testing.expect(f.centipedePose().dig_time > 0);
    var chips: usize = 0;
    var dust: usize = 0;
    for (&g.fx.particles) |*p| {
        if (p.life == 0) continue;
        if (p.kind == .stone_chip) chips += 1;
        if (p.kind == .landing_dust) dust += 1;
    }
    try std.testing.expect(chips >= 2 * (centipede.joint_count - 2) and dust >= chips);
    for (0..ticksOf(centipede.dive_time)) |_| game_foes.advanceFoe(&g, &f, area);
    try std.testing.expect(f.buried() and f.bodyShown() == 0 and c.burrow == .under);
    try std.testing.expectEqual(@as(f32, 0), f.centipedePose().dig_time);
    try std.testing.expectEqual(life, f.hp);
    try std.testing.expectEqual(Centipede.mend_limit, c.mends_left);
    g.pos = v(0, 0, 2.9);
    game_foes.advanceFoe(&g, &f, area);
    try std.testing.expect(c.burrow == .breaching and f.state == .chase);
}

test "a stagger on a surfacing centipede plays out while it rises" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(8, 0, 8);
    var f = Foe.spawn(.twinned_centipede, zero);
    f.centipede_motion = .init(&f, area);
    const c = &f.centipede_motion.?;
    c.enter(.rising);
    f.state = .chase;
    f.staggerFromHit(f.max_hp);
    try std.testing.expectEqual(.stagger, f.state);
    for (0..ticksOf(stagger_time) + 1) |_| game_foes.advanceFoe(&g, &f, area);
    try std.testing.expect(c.burrow == .rising and f.state == .chase);
}

test "twinned centipede waits buried, erupts under a close hero and surfaces into reach" {
    var yard = try map_format.parse(burrow_yard);
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    try std.testing.expect(f.buried() and g.sight().nearestTarget(area) == null);
    try std.testing.expectEqual(@as(f32, 0), f.bodyShown());
    try std.testing.expectEqual(@as(f32, 0), f.marksShown());
    try std.testing.expect(projectiles.foeContact(f.pos.add(v(-1, 0.4, 0)), f.pos.add(v(1, 0.4, 0)), f, area) == null);
    advance(&g, 30, .{}, area);
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);

    const middle = c.body[centipede.middle];
    g.pos = offset(middle, calc.dirXZ(middle, centipede.End.back.frame(&c.body).pos), 1.0);
    const full = g.traveler.hp;
    advance(&g, 1, .{}, area);
    try std.testing.expectEqual(centipede.Burrow.breaching, c.burrow);
    try std.testing.expectEqual(centipede.End.back, c.lead);
    try std.testing.expectEqual(full, g.traveler.hp);
    advance(&g, ticksOf(Centipede.breach_tell), .{}, area);
    try std.testing.expectEqual(centipede.Burrow.rising, c.burrow);
    try std.testing.expectEqual(full - Centipede.eruption.damage, g.traveler.hp);

    var shown = f.bodyShown();
    var between = false;
    while (c.burrow == .rising) {
        advance(&g, 1, .{}, area);
        try std.testing.expect(f.bodyShown() >= shown);
        shown = f.bodyShown();
        between = between or (shown > 0 and shown < 1);
    }
    try std.testing.expect(between and !f.buried() and f.marksShown() == 1);
    try std.testing.expectEqual(targeting.Target{ .foe = 0 }, g.sight().nearestTarget(area).?);
    try std.testing.expectEqual(ticksOf(Centipede.burrow_cooldown), c.burrow_wait);
    try std.testing.expectEqual(Centipede.mend_limit, c.mends_left);
    f.hp = 1;
    advance(&g, 1, .{}, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);

    game_rest.returnFoes(&g, area);
    try std.testing.expect(f.buried());
    try std.testing.expectEqual(@as(f32, 0), f.bodyShown());
}

test "an escaping centipede chooses another landing if a blocker reaches its warning ring" {
    var yard = world_file.World{ .start = .{ .x = 5, .z = 0 } };
    defer yard.deinit();
    _ = try yard.add(.{ .kind = .twinned_centipede, .x = 0, .z = 0 });
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    f.state = .chase;
    c.escaping = true;
    _ = centipede_ai.breach(f);
    c.burrow_ticks = ticksOf(Centipede.breach_tell) - 1;
    try std.testing.expect(area.fitsAt(f.pos, centipede.girth));
    _ = try yard.add(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 0.4, .top = 2 } });
    try area.load(&yard);
    try std.testing.expect(!area.fitsAt(f.pos, centipede.girth));

    const original = f.pos;
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(c.burrow == .breaching and c.burrow_ticks == 0 and f.buried());
    try std.testing.expect(distXZ(original, f.pos) > 1);
    for (c.body) |joint| try std.testing.expect(area.fitsAt(joint, centipede.girth));
}

test "twinned centipede stays underground before breaching and can mend only twice" {
    var yard = try map_format.parse(burrow_yard);
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    f.centipede_motion = Centipede.init(f, area);
    const c = &f.centipede_motion.?;
    c.burrow = .surface;
    f.state = .chase;
    f.recharge = @splat(10);
    const at_threshold = f.max_hp * Centipede.mend_health_percent / 100;
    f.hp = at_threshold + 1;
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    f.hp = at_threshold;
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    f.hp -= 1;
    const healed_hp = f.hp + Centipede.burrow_heal;
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.diving, c.burrow);
    var shown = f.bodyShown();
    var between = false;
    for (0..ticksOf(centipede.dive_time) - 1) |_| {
        game_foes.advanceFoe(&g, f, area);
        try std.testing.expect(f.bodyShown() <= shown);
        shown = f.bodyShown();
        between = between or (shown > 0 and shown < 1);
    }
    try std.testing.expect(between and f.buried());
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    try std.testing.expectEqual(healed_hp, f.hp);

    for (0..ticksOf(Centipede.tunnel_min) - 1) |_| {
        g.pos = c.body[centipede.middle];
        game_foes.advanceFoe(&g, f, area);
        try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    }
    g.pos = c.body[centipede.middle];
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.breaching, c.burrow);
    for (0..ticksOf(Centipede.breach_tell) + ticksOf(centipede.rise_time)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    const cooldown = ticksOf(Centipede.burrow_cooldown);
    try std.testing.expectEqual(cooldown, c.burrow_wait);
    try std.testing.expectEqual(healed_hp, f.hp);

    f.hp = 1;
    f.state = .stagger;
    f.timer = 11;
    for (0..cooldown - 1) |_| {
        game_foes.advanceFoe(&g, f, area);
        try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    }
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.diving, c.burrow);
    try std.testing.expectEqual(FoeState.chase, f.state);
    for (0..ticksOf(centipede.dive_time) - 1) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    try std.testing.expectEqual(1 + Centipede.burrow_heal, f.hp);

    f.state = .returning;
    for (0..ticksOf(Centipede.tunnel_limit) - 1) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.breaching, c.burrow);
    for (0..ticksOf(Centipede.breach_tell) + ticksOf(centipede.rise_time)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    f.hp = 1;
    f.state = .stagger;
    f.timer = 11;
    for (0..cooldown + 1) |_| {
        game_foes.advanceFoe(&g, f, area);
        try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    }
    try std.testing.expectEqual(@as(usize, 0), c.burrow_wait);
    try std.testing.expectEqual(@as(u8, 1), f.hp);
}

test "a slain twinned centipede splits and both halves crawl apart before curling up and sinking" {
    var yard = try map_format.parse(burrow_yard);
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(9, 0, 9);
    const f = &g.foes[0];
    f.centipede_motion = Centipede.init(f, area);
    const c = &f.centipede_motion.?;
    c.enter(.diving);
    c.burrow_ticks = ticksOf(centipede.dive_time) / 3;
    game_foes.defeat(&g, f, area);
    const front = c.body[centipede.middle];
    const back = c.body[centipede.middle + 1];
    const heads = [_]V{ c.body[centipede.End.front.index(0)], c.body[centipede.End.back.index(0)] };
    var depth = f.centipedePose().sink;
    try std.testing.expect(depth > 0);
    const rise_ticks = ticksOf(centipede.rise_time);
    for (1..rise_ticks + 1) |i| {
        advance(&g, 1, .{}, area);
        try std.testing.expect(f.centipedePose().sink <= depth);
        depth = f.centipedePose().sink;
        if (i == ticksOf(centipede.writhe_time / 2)) {
            try std.testing.expect(distXZ(c.body[centipede.middle], c.body[centipede.middle + 1]) > distXZ(front, back) + 0.5);
        }
    }
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    for ([_]centipede.End{ .front, .back }, heads) |end, start| try std.testing.expect(distXZ(start, c.body[end.index(0)]) > 0.4);
    try std.testing.expect(f.centipedePose().split and f.pace > 0);
    for (centipede.End.front.index(0)..centipede.End.front.half() - 1) |i| try std.testing.expect(distXZ(c.body[i], c.body[i + 1]) <= centipede.spacing + 0.0001);
    advance(&g, ticksOf(centipede.writhe_time) - rise_ticks + 1, .{}, area);
    const settled = c.body;
    try std.testing.expectEqual(@as(f32, 0), f.centipedePose().sink);
    advance(&g, ticksOf(centipede.corpse_hold - centipede.writhe_time), .{}, area);
    try std.testing.expectEqual(settled, c.body);
    advance(&g, ticksOf(centipede.fade_time / 2), .{}, area);
    const pose = f.centipedePose();
    try std.testing.expect(pose.sink > 0 and pose.sink < 1 and f.corpseShown() > 0 and f.corpseShown() < 1);
}

test "a bleeding wound drains its full dose within seconds in pulsing spurts" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const bleed = Centipede.blows.get(.bite).bleed.?;
    game_harm.receiveHit(&g, null, .{ .damage = 0, .away = v(1, 0, 0), .crushing = true, .afflictions = .{ .bleed = bleed } }, area);
    try std.testing.expectEqual(hit_buildup, g.traveler.ailments.bleed.buildup.fraction);
    try std.testing.expect(!g.traveler.ailments.bleed.active());
    game_harm.receiveHit(&g, null, .{ .damage = 0, .away = v(1, 0, 0), .crushing = true, .afflictions = .{ .bleed = bleed } }, area);
    try std.testing.expectEqual(bleed.duration, g.traveler.ailments.bleed.remaining);
    const before = g.traveler.hp;
    for (0..ticksOf(bleed.duration) + 2) |_| game_harm.sufferBleeding(&g);
    try std.testing.expect(!g.traveler.ailments.bleed.active());
    try std.testing.expectEqual(@as(f32, bleed.per_second * bleed.duration), @as(f32, @floatFromInt(before - g.traveler.hp)));
    var drops: usize = 0;
    for (g.fx.particles) |p| drops += @intFromBool(p.kind == .bleed and p.life > 0);
    try std.testing.expect(drops % fx.Effects.spurt_drops == 0 and drops >= fx.Effects.spurt_drops * @as(usize, @intFromFloat(bleed.duration / game_harm.heartbeat)));
}

test "spines stop at solid cover and remain spent after contact" {
    const area = try arena.testArena();
    defer area.destroy();
    const gate = area.gates()[0];
    var g = Game.with(.{ .pos = v(arena.pillar_x, gate.y, gate.z + 1.5) }, area);
    defer g.deinit();
    g.clearFoes();
    g.spines.appendAssumeCapacity(.{ .flight = .{ .tip = v(g.pos.x, g.pos.y + torso_y, gate.z - 1.5), .dir = v(0, 0, 1) } });
    for (0..ticksOf(spine_blow.reach / Spine.speed + Spine.vanish)) |_| game_projectiles.advanceSpines(&g, g.pos, area, true);
    try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
    try std.testing.expectEqual(@as(usize, 0), g.spines.len);
    try std.testing.expect(g.fx.particles[0].kind == .spark and g.fx.particles[0].life > 0);

    g.spines.appendAssumeCapacity(.{ .flight = .{ .tip = v(g.pos.x, g.pos.y + torso_y, g.pos.z + 1), .dir = v(0, 0, -1) } });
    g.face = v(0, 0, 1);
    g.guard = true;
    for (0..ticksOf(spine_blow.reach / Spine.speed + Spine.vanish)) |_| game_projectiles.advanceSpines(&g, g.pos, area, true);
    try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
    try std.testing.expectEqual(hero_action.max_stamina - block_cost, g.traveler.stamina);
    try std.testing.expectEqual(@as(usize, 0), g.spines.len);
}

test "a thrusting spitter cannot launch from the far side of a thin wall" {
    var yard = try map_format.parse("version: 1\nname: Spine lane\nfloor: 12 12\nstart: 0 2 180\nat: wall 0 0 0 1 w=1.8 d=0.2 top=1.5\n");
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    var foe = Foe.spawn(.spine_spitter, v(0, 0, -0.56));
    foe.state = .recover;
    foe.timer = foe.attack().recover;
    const tip = foe.spitterPose(g.time).muzzle();
    try std.testing.expect(area.clearStrike(offset(tip, foe.face, -0.19 * spitter.scale), tip));
    try std.testing.expect(!area.clearStrike(v(foe.pos.x, tip.y, foe.pos.z), tip));
    game_projectiles.fireSpine(&g, &foe, area);
    try std.testing.expectEqual(@as(usize, 0), g.spines.len);
}

test "the spitter paints a fading trail as it crawls and fades after the shell settles" {
    var yard = world_file.World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 10) }, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.* = .spawn(.spine_spitter, zero);
    f.state = .chase;
    advance(&g, ticksOf(2), .{}, area);
    try std.testing.expectApproxEqAbs(2 * f.tune().speed, f.pos.z, 0.02);
    try std.testing.expectApproxEqAbs(f.pos.z * (f.tune().cadence / f.tune().speed), f.stride, 0.01);
    try std.testing.expectApproxEqAbs(tuning(.slime).girth, f.tune().girth, 0.02);
    try std.testing.expect(f.tune().speed < hero_motion.walk_speed);
    try std.testing.expect(g.fx.stains[0].mark == .mucus and g.fx.stains[0].opacity() > 0 and g.fx.stains[0].pos.z < 0);
    const first_streak = g.fx.stains[0].streak.?;
    try std.testing.expectEqual(zero, first_streak.from.side);
    try std.testing.expectEqual(first_streak.to, g.fx.stains[1].streak.?.from);
    const before = g.fx.stains[0].opacity();
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.fx.stains[0].opacity() < before);

    game_foes.defeat(&g, f, area);
    advance(&g, ticksOf(spitter.crumble_hold), .{}, area);
    const settled = f.spitterPose(g.time);
    try std.testing.expectApproxEqAbs(@as(f32, 1), f.corpseShown(), 0.03);
    advance(&g, ticksOf(corpse_fade * 0.5), .{}, area);
    try std.testing.expectEqualDeep(settled, f.spitterPose(g.time));
    try std.testing.expect(f.corpseShown() > 0 and f.corpseShown() < 1);
    advance(&g, ticksOf(corpse_fade), .{}, area);
    try std.testing.expectEqual(@as(f32, 0), f.corpseShown());
}

test "a brief escape resets the leash timer and a sustained escape sends foes home wounded" {
    var map = world_file.World{ .floor_w = 64, .floor_d = 64 };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for ([_]FoeKind{ .pib, .slime, .golem, .bloat }) |kind| {
        var foe = Foe.spawn(kind, zero);
        foe.hp = 1;
        foe.state = .chase;
        g.pos = v(leash_radius + 4, 0, 0);
        for (0..ticksOf(leash_grace / 2)) |_| game_foes.advanceFoe(&g, &foe, area);
        try std.testing.expectEqual(FoeState.chase, foe.state);
        g.pos.x = leash_radius - 1;
        game_foes.advanceFoe(&g, &foe, area);
        try std.testing.expectEqual(0, foe.outside_time);
        g.pos.x = leash_radius + 4;
        for (0..ticksOf(leash_grace) + 2) |_| game_foes.advanceFoe(&g, &foe, area);
        try std.testing.expectEqual(FoeState.returning, foe.state);
        for (0..ticksOf(return_timeout)) |_| {
            game_foes.advanceFoe(&g, &foe, area);
            if (foe.state == .idle) break;
        }
        try std.testing.expectEqual(FoeState.idle, foe.state);
        try std.testing.expect(distXZ(foe.pos, foe.home) < 0.6);
        try std.testing.expectEqual(1, foe.hp);
        g.pos = v(2, 0, 0);
        game_foes.advanceFoe(&g, &foe, area);
        try std.testing.expectEqual(FoeState.chase, foe.state);
    }
}

test "attack-moving home acquires beyond melee range, pursues, fights and resumes the home order" {
    var map = world_file.World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    var foe = Foe.spawn(.slime, zero);
    foe.pos.x = leash_radius + 1;
    foe.state = .returning;
    foe.return_left = return_timeout;
    g.pos = foe.pos;
    g.pos.x += aggro_range - 0.5;
    const encounter_x = foe.pos.x;
    for (0..ticksOf(6)) |_| {
        game_foes.advanceFoe(&g, &foe, area);
        if (foe.state == .windup) break;
    }
    try std.testing.expectEqual(FoeState.windup, foe.state);
    try std.testing.expect(foe.pos.x > encounter_x + 1);
    g.pos.x += aggro_range * 2;
    for (0..ticksOf(8)) |_| {
        game_foes.advanceFoe(&g, &foe, area);
        if (foe.pos.x < encounter_x) break;
    }
    try std.testing.expectEqual(FoeState.returning, foe.state);
    try std.testing.expect(foe.pos.x < encounter_x);
    g.pos.x = foe.pos.x + 3;
    game_foes.advanceFoe(&g, &foe, area);
    try std.testing.expectEqual(FoeState.chase, foe.state);
}

test "a foe that loses the hero again on the way home gets the full time to return" {
    var map = world_file.World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    var foe = Foe.spawn(.pib, zero);
    foe.pos.x = leash_radius;
    foe.headHome();
    foe.return_left = 2 * tick;
    g.pos = foe.pos.add(v(aggro_range / 2, 0, 0));
    game_foes.advanceFoe(&g, &foe, area);
    try std.testing.expectEqual(FoeState.chase, foe.state);
    g.pos = v(-leash_radius * 2, 0, 0);
    game_foes.advanceFoe(&g, &foe, area);
    try std.testing.expectEqual(FoeState.returning, foe.state);
    try std.testing.expectApproxEqAbs(return_timeout, foe.return_left, 2 * tick);
    for (0..ticksOf(return_timeout)) |_| {
        game_foes.advanceFoe(&g, &foe, area);
        if (foe.state == .idle) break;
    }
    try std.testing.expectEqual(zero, foe.home);
    try std.testing.expect(foe.state == .idle and distXZ(foe.pos, zero) < 0.6);
}

test "a foe that gives up on getting home still spots the hero where it stopped" {
    var map = world_file.World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    var foe = Foe.spawn(.pib, zero);
    foe.pos.x = leash_radius * 2;
    foe.state = .returning;
    foe.return_left = tick;
    g.pos = v(-leash_radius * 2, 0, 0);
    game_foes.advanceFoe(&g, &foe, area);
    try std.testing.expectEqual(FoeState.idle, foe.state);
    g.pos = foe.pos;
    g.pos.x += 2;
    game_foes.advanceFoe(&g, &foe, area);
    try std.testing.expectEqual(FoeState.chase, foe.state);
}

test "a bloat that gives up on getting home keeps its cruise height above the ground" {
    var map = world_file.World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(-leash_radius * 2, 0, 0);
    var foe = Foe.spawn(.bloat, zero);
    const cruise = foe.pos.y;
    for ([_]f32{ leash_radius * 2, 0 }) |x| {
        foe.pos.x = x;
        foe.state = .returning;
        foe.return_left = tick;
        game_foes.advanceFoe(&g, &foe, area);
        try std.testing.expectEqual(FoeState.idle, foe.state);
        try std.testing.expectEqual(x, foe.home.x);
        foe.pos.x += 3;
        foe.state = .returning;
        foe.return_left = return_timeout;
        for (0..ticksOf(10)) |_| {
            game_foes.advanceFoe(&g, &foe, area);
            if (foe.state == .idle) break;
        }
        try std.testing.expectEqual(FoeState.idle, foe.state);
        try std.testing.expectApproxEqAbs(cruise, foe.pos.y, 0.001);
    }
}

test "defeating one Mother Lantern leaves the other's spit and silk active" {
    var map = world_file.World{};
    defer map.deinit();
    for ([_]f32{ -5, 5 }) |x| _ = try map.add(.{ .kind = .mother_lantern, .x = x, .z = -7 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for (g.foes[0..2]) |*mother| {
        mother.windUpMove(mother_lantern.Move, .spit);
        mother.timer = 0;
        game_foes.advanceFoe(&g, mother, area);
    }
    try std.testing.expectEqual(2, g.hazards.gobs.len);
    g.pos = v(5, 0, 2);
    game_foes.hangThreads(&g, &g.foes[1], area);
    game_foes.defeat(&g, &g.foes[0], area);
    const shots = g.hazards.gobs.constSlice();
    try std.testing.expect(shots[0].doused != null and shots[1].doused == null);
    const target = hazard_model.Target{ .pos = g.pos, .radius = arena.actor_radius, .dodging = false, .vulnerable = true };
    for (0..ticksOf(2)) |_| _ = g.hazards.step(target, &.{}, area, &g.fx);
    try std.testing.expect(g.hazards.rooted());
    try std.testing.expectEqual(1, g.hazards.puddles.len);
    try std.testing.expect(g.hazards.puddles.constSlice()[0].burns());
    game_foes.defeat(&g, &g.foes[1], area);
    try std.testing.expect(!g.hazards.rooted());
    try std.testing.expect(!g.hazards.puddles.constSlice()[0].burns());
}

test "a Mother Lantern giving up leaves a neighbor's brood alive" {
    var map = world_file.World{};
    defer map.deinit();
    for ([_]f32{ -5, 5 }) |x| _ = try map.add(.{ .kind = .mother_lantern, .x = x, .z = -7 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(0, 0, 5);
    for (g.foes[0..2]) |*mother| game_foes.bear(&g, mother, 2, area);
    const Brood = struct {
        fn living(foes: []const Foe, slot: usize) usize {
            var n: usize = 0;
            for (foes) |*foe| n += @intFromBool(foe.hp > 0 and foe.summoner == slot);
            return n;
        }
    };
    const kept = Brood.living(g.foes, 1);
    try std.testing.expect(kept > 0 and Brood.living(g.foes, 0) > 0);
    game_foes.forsake(&g, &g.foes[0], false, area);
    try std.testing.expectEqual(0, Brood.living(g.foes, 0));
    try std.testing.expectEqual(kept, Brood.living(g.foes, 1));
}

test "bloat gas settles on the bridge when the burst is above the deck" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    area.fellBridge(1);
    _ = area.advanceBridges(arena.bridge.fall_time);
    const deck = area.bridges()[1].deck(0, 0.5);
    const below = v(deck.x, area.groundMap().top(deck.x, deck.z), deck.z);
    for ([_]V{ deck, below }, 0..) |pos, i| {
        var foe = Foe.spawn(.bloat, pos);
        game_foes.defeat(&g, &foe, area);
        try std.testing.expect(g.gas[i].covers(pos, area));
        try std.testing.expect(!g.gas[i].covers(if (i == 0) below else deck, area));
    }
}

test "body classification follows initialized motion for every foe kind" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for (std.enums.values(FoeKind)) |kind| {
        var f = Foe.spawn(kind, zero);
        try std.testing.expect(f.single() and !f.towering());
        f.initMotion(area);
        const tower = f.lantern_motion != null or f.fungal_motion != null;
        const single = !tower and f.centipede_motion == null;
        try std.testing.expectEqual(tower, f.towering());
        try std.testing.expectEqual(single, f.single());
        try std.testing.expectEqual(!single or f.tune().gait == .anchored, f.jointed());
    }
}

test "foe spacing follows the scaled Toad in either slot order" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for (0..2) |i| {
        var g = Game{ .pos = v(8, 0, 8) };
        defer g.deinit();
        g.holdFoes(0);
        const toad = &g.foes[i];
        const pib = &g.foes[1 - i];
        toad.* = .spawn(.great_twinned_toad, zero);
        pib.* = .spawn(.pib, v(foeSpacing(toad.girth(), arena.actor_radius) + 0.1, 0, 0));
        toad.toad_build.size = 1.5;
        const spacing = foeSpacing(toad.girth(), pib.girth());
        try std.testing.expect(pib.pos.x < spacing);
        var blockers = Blockers{ .mode = .solid };
        _ = game_foes.spaceFoe(&g, 1, area, &blockers);
        try std.testing.expectApproxEqAbs(spacing, distXZ(toad.pos, pib.pos), 0.0001);
    }
}

test "bodies and gas on different steps do not reach each other" {
    const area = try arena.testArena();
    defer area.destroy();
    var upper = v(0, terrain.step, 0);
    var lower = zero;
    separate(&upper, &lower, foe_ai.foe_spacing, 0.5, .walk, .walk, area, null);
    try std.testing.expectEqual(v(0, terrain.step, 0), upper);
    try std.testing.expectEqual(zero, lower);
    const cloud = GasCloud{ .pos = lower, .remaining = GasCloud.lifetime / 2 };
    try std.testing.expect(cloud.covers(lower, area));
    try std.testing.expect(!cloud.covers(upper, area));
}

test "a hit late in a recovery draws it out without rewinding the pose" {
    const area = try arena.testArena();
    defer area.destroy();
    var f = foe_model.Foe.spawn(.mimic, zero);
    f.windUpMove(@import("mimic.zig").Move, .lash);
    f.finishWindup();
    f.setRecoverProgress(0.9);
    f.staggerFromHit(f.max_hp);
    try std.testing.expect(f.state == .recover and f.timer > (1 - 0.9) * f.attack().recover);
    try std.testing.expectApproxEqAbs(@as(f32, 0.9), f.recoverProgress(), 0.001);
    f.timer = 0;
    try std.testing.expectEqual(1, f.recoverProgress());
}

fn besideNeutralToad(area: *arena.Arena) Game {
    var g = Game.fresh(area);
    g.clearFoes();
    g.pos = v(-8, 0, 0);
    g.foes[0] = .spawn(.great_twinned_toad, zero);
    g.foes[0].initMotion(area);
    g.foes[0].ai = .idle_neutral;
    return g;
}

test "firebombs and vial gas provoke neutral foes while environmental gas leaves them idle" {
    const surroundings = @import("game_surroundings.zig");
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]enum { firebomb, vial, gas }{ .firebomb, .vial, .gas }) |source| {
        var g = besideNeutralToad(area);
        defer g.deinit();
        const f = &g.foes[0];
        if (source == .firebomb) {
            surroundings.blowFirebomb(&g, f.pos, true, area);
        } else {
            g.gas[0] = .{ .pos = f.pos, .remaining = ailment_model.GasCloud.interval + 1 };
            if (source == .vial) g.gas[0].kind = .vial;
            surroundings.advanceGas(&g, area, true);
        }
        try std.testing.expect(f.hp > 0 and f.hp < f.max_hp);
        for (0..ticksOf(1)) |_| g.advanceFoe(f, area);
        try std.testing.expectEqual(source == .gas, f.state == .idle or f.state == .returning);
    }
}

test "a neutral foe staggered on its way home by another foe still goes home" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = besideNeutralToad(area);
    defer g.deinit();
    const f = &g.foes[0];
    f.pos = v(4, 0, 0);
    f.headHome();
    f.staggerFromHit(f.max_hp);
    try std.testing.expectEqual(.stagger, f.state);
    for (0..ticksOf(1)) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(.returning, f.state);
}

test "a neutral foe staggered at rest by another foe settles again, and a hit from the hero still rouses it" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = besideNeutralToad(area);
    defer g.deinit();
    const f = &g.foes[0];
    _ = game_foes.hurtFoeFrom(&g, 0, f.max_hp / 2, null, v(4, 0, 0), true, area);
    try std.testing.expectEqual(.stagger, f.state);
    for (0..ticksOf(2)) |_| {
        g.advanceFoe(f, area);
        try std.testing.expect(distXZ(f.pos, f.home) < 0.6);
    }
    try std.testing.expectEqual(.idle, f.state);
    _ = game_foes.hurtFoeFrom(&g, 0, f.max_hp / 4, null, v(4, 0, 0), true, area);
    f.provoke();
    for (0..ticksOf(2)) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.state != .idle and f.state != .returning);
}

test "dying bosses lose their marks, settle, keep their slot and fade after a long hold" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    for ([_]FoeKind{ .great_twinned_toad, .mother_lantern, .fungal_warden }) |kind| {
        const f = &g.foes[0];
        f.* = .spawn(kind, v(3, 0, 3));
        f.initMotion(area);
        game_foes.defeat(&g, f, area);
        try std.testing.expectEqual(@as(?usize, 1), game_foes.openSlot(&g, &g.foes[2], false, area));
        for (0..ticksOf(@min(7, f.corpseHold() - 0.2))) |_| game_foes.settleFoes(&g, area);
        try std.testing.expect(f.bodyShown() == 1 and f.marksShown() == 0 and f.swipe() == null);
        const before = f.*;
        f.slain = f.corpseHold() - tick;
        game_foes.settleFoes(&g, area);
        try std.testing.expectApproxEqAbs(@as(f32, 1), f.bodyShown(), 0.001);
        if (kind == .fungal_warden) {
            try std.testing.expectEqual(fungal.Pose.of(&before, false, 0), fungal.Pose.of(f, false, 0));
        } else if (kind == .mother_lantern) {
            try std.testing.expectEqual(before.lanternPose(), f.lanternPose());
            try std.testing.expectEqual(f.pos, game_bodies.moveHero(&g, f.pos, f.pos, area));
        } else try std.testing.expectEqual(before.toadPose(false), f.toadPose(false));
        f.slain = f.corpseHold() + 0.5 * f.corpseFade();
        try std.testing.expectApproxEqAbs(@as(f32, 0.5), f.bodyShown(), 0.001);
        f.slain = f.corpseLife() - 0.5 * tick;
        game_foes.settleFoes(&g, area);
        try std.testing.expect(f.slain == null and f.bodyShown() == 0);
        try std.testing.expectEqual(@as(?usize, 0), game_foes.openSlot(&g, &g.foes[2], true, area));
    }
}

test "a slain foe fades out, and a split takes a faded slot before its body" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = Foe.spawn(.pib, v(3, 0, 3));
    g.foes[2] = Foe.spawn(.slime, v(-3, 0, 3));
    game_foes.defeat(&g, &g.foes[0], area);
    try std.testing.expectEqual(@as(?usize, 1), game_foes.vacantSlot(&g, &g.foes[2], area));
    for (g.foes[3..]) |*f| f.* = Foe.spawn(.pib, v(-3, 0, -3));
    g.foes[1] = Foe.spawn(.pib, v(-3, 0, -3));
    try std.testing.expectEqual(@as(?usize, null), game_foes.openSlot(&g, &g.foes[2], true, area));
    try std.testing.expectEqual(@as(?usize, 0), game_foes.openSlot(&g, &g.foes[2], false, area));
    const hold = g.foes[0].corpseHold();
    advance(&g, ticksOf(hold), .{}, area);
    try std.testing.expectEqual(@as(f32, 1), g.foes[0].corpseShown());
    try std.testing.expectEqual(@as(f32, 0), g.foes[0].marksShown());
    advance(&g, ticksOf(corpse_fade / 2), .{}, area);
    try std.testing.expect(g.foes[0].corpseShown() > 0 and g.foes[0].corpseShown() < 1);
    advance(&g, ticksOf(corpse_fade / 2) + 1, .{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.foes[0].corpseShown());
    try std.testing.expectEqual(@as(?f32, null), g.foes[0].slain);
}

test "a split or brood never takes the slot a fog door guards" {
    var map = world_file.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .fog_door, .x = 0, .z = -3, .boss = 1, .shape = @import("jitter.zig").defaultShape(.fog_door) });
    _ = try map.add(.{ .kind = .mother_lantern, .x = -7, .z = 2, .boss = 1 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const guarded = area.gates()[0].fog.?.mist.boss.?;
    g.clearFoes();
    const splitting = &g.foes[foe_slots - 1];
    for ([_]bool{ true, false }) |faded| {
        const slot = game_foes.openSlot(&g, splitting, faded, area) orelse return error.TestUnexpectedResult;
        try std.testing.expect(slot != guarded);
    }
}

test "a body slain in the air or on a ladder falls to the ground and keeps the killing shove" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = Foe.spawn(.pib, v(3, 1.5, 3));
    g.foes[0].climb = .{ .ladder = 0, .t = 0.5, .up = true };
    g.foes[0].velocity = v(2, 0, 0);
    game_foes.defeat(&g, &g.foes[0], area);
    try std.testing.expectEqual(@as(?arena.Climb, null), g.foes[0].climb);
    advance(&g, ticksOf(g.foes[0].corpseHold()), .{}, area);
    try std.testing.expectApproxEqAbs(area.groundMap().top(g.foes[0].pos.x, g.foes[0].pos.z), g.foes[0].pos.y, 1e-3);
    try std.testing.expect(g.foes[0].pos.x > 3.2);
}

test "a slime keeps hopping while it turns round" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, -5) }, area);
    defer g.deinit();
    g.clearFoes();
    for ([_]FoeKind{ .slime, .slime_half, .slime_quarter }) |kind| for ([_]f32{ -5, -1 }) |distance| {
        var f = Foe.spawn(kind, zero);
        f.state = .chase;
        f.stride = std.math.pi / 2.0;
        g.pos.z = distance;
        const step = f.tune().cadence * tick;
        while (f.face.z > 0.5) {
            const before = f.stride;
            game_foes.advanceFoe(&g, &f, area);
            try std.testing.expectApproxEqAbs(step, f.stride - before, 0.0001);
        }
    };
}

const Perch = struct {
    g: Game,
    area: *arena.Arena,

    const Kind = enum { ledge, walls, island, nook, terrace, open };

    fn init(kind: Kind, foe: FoeKind, distance: f32) !Perch {
        var map = world_file.World{ .floor_w = 80, .floor_d = 80 };
        defer map.deinit();
        switch (kind) {
            .ledge => arena.terrain.paint(&map, -3, 3, -3, 3, 1),
            .walls => for ([_]f32{ 0, 90 }) |yaw| for ([_]f32{ -2, 2 }) |side| {
                _ = try map.add(.{ .kind = .wall, .x = if (yaw == 0) 0 else side, .z = if (yaw == 0) side else 0, .yaw = yaw, .shape = .{ .w = 5, .d = 0.45, .top = 2 } });
            },
            .island => {
                var cells = arena.terrain.Window.around(0, 0, 4, 4).cells();
                while (cells.next()) |cell| {
                    const x, const z = arena.terrain.center(cell);
                    if (@max(@abs(x), @abs(z)) < 2) continue;
                    map.terrain.levels.put(cell, -1);
                    map.terrain.water.put(cell, arena.terrain.WaterKind.clear.store(0));
                }
            },
            .nook => {
                for ([_]f32{ -1, 1 }) |side| arena.terrain.paint(&map, @min(1.5 * side, 12 * side), @max(1.5 * side, 12 * side), -3, 2.5, 1);
                arena.terrain.paint(&map, -12, 12, 6, 9, 1);
            },
            .terrace => {
                arena.terrain.paint(&map, -12, 12, 6, 20, 1);
                _ = try map.add(.{ .kind = .ramp, .x = 0, .z = 4.25, .yaw = 90, .shape = .{ .w = 1.75, .d = 3 } });
            },
            .open => {},
        }
        const area = try loadedArena(&map);
        errdefer area.destroy();
        var g = Game.with(.{ .pos = area.walkingPoint(zero) }, area);
        g.clearFoes();
        g.foes[0] = .spawn(foe, area.walkingPoint(v(0, 0, distance)));
        g.foes[0].initMotion(area);
        g.foes[0].ai = .idle;
        g.foes[0].face = v(0, 0, -1);
        g.foes[0].restartPursuit(.chase);
        return .{ .g = g, .area = area };
    }

    fn deinit(p: *Perch) void {
        p.g.deinit();
        p.area.destroy();
    }

    fn shoot(p: *Perch) void {
        const f = &p.g.foes[0];
        game_projectiles.landShot(&p.g, .{ .index = 0, .contact = .{ .fraction = 0, .body = f.ownBody() } }, light_strike.hit, 1, calc.dirXZ(p.g.pos, f.pos), .hit, p.area);
    }

    fn run(p: *Perch, seconds: f32) void {
        for (0..ticksOf(seconds)) |_| {
            p.area.startPursuits();
            game_foes.advanceFoes(&p.g, p.area);
            game_foes.settleFoes(&p.g, p.area);
        }
    }

    fn gap(p: *const Perch) f32 {
        return distXZ(p.g.foes[0].pos, p.g.pos);
    }
};

test "a shot from out of reach sends every walking foe running inside its territory, then it turns to watch" {
    for (std.enums.values(FoeKind)) |kind| {
        switch (kind) {
            .bloat, .twinned_centipede, .mother_lantern, .corruptor, .quayside_scavenger => continue,
            else => {},
        }
        var p = try Perch.init(.ledge, kind, 8);
        defer p.deinit();
        const f = &p.g.foes[0];
        p.run(1);
        const before = p.gap();
        p.shoot();
        var fled = false;
        for (0..240) |_| {
            p.run(0.1);
            if (f.state == .fleeing) fled = true else if (fled) break;
            try std.testing.expect(distXZ(f.pos, f.home) <= leash_radius + 0.5);
        }
        errdefer std.debug.print("{s}: {s} from {d:.2} to {d:.2}\n", .{ @tagName(kind), @tagName(f.state), before, p.gap() });
        try std.testing.expect(fled and f.state != .fleeing);
        try std.testing.expect(p.gap() > before + 6);
    }
}

test "a cornered or fled foe faces the hero it cannot reach" {
    var p = try Perch.init(.ledge, .pib, 8);
    defer p.deinit();
    const f = &p.g.foes[0];
    p.shoot();
    p.run(0.5);
    try std.testing.expectEqual(.fleeing, f.state);
    try std.testing.expect(calc.dotXZ(f.face, calc.dirXZ(f.pos, p.g.pos)) < 0);
    for (0..240) |_| {
        p.run(0.1);
        if (f.state != .fleeing) break;
    }
    p.run(1.5);
    try std.testing.expectEqual(.chase, f.state);
    try std.testing.expect(calc.dotXZ(f.face, calc.dirXZ(f.pos, p.g.pos)) > 0.95);
}

test "a shot scatters a foe walled off from the hero but only angers one with a way in" {
    for ([_]Perch.Kind{ .walls, .open }) |kind| {
        var p = try Perch.init(kind, .pib, 5);
        defer p.deinit();
        const before = p.gap();
        p.shoot();
        p.run(1.5);
        const f = &p.g.foes[0];
        if (kind == .walls) {
            try std.testing.expectEqual(.fleeing, f.state);
            try std.testing.expect(p.gap() > before + 1);
        } else {
            try std.testing.expect(f.state != .fleeing and p.gap() < before - 1);
        }
    }
}

test "a stranded foe waits until a shot lands, and one that can shoot back stands its ground" {
    var calm = try Perch.init(.island, .pib, 7);
    defer calm.deinit();
    calm.run(2);
    try std.testing.expectEqual(.chase, calm.g.foes[0].state);

    var answer = try Perch.init(.island, .spine_spitter, 5);
    defer answer.deinit();
    answer.shoot();
    for (0..40) |_| {
        answer.run(0.05);
        try std.testing.expect(answer.g.foes[0].state != .fleeing);
    }
    try std.testing.expect(!answer.g.foes[0].sniped);
}

test "a foe that turns for home forgets the shot that would have scattered it" {
    var p = try Perch.init(.island, .pib, 5);
    defer p.deinit();
    const f = &p.g.foes[0];
    p.shoot();
    p.run(0.5);
    try std.testing.expectEqual(.fleeing, f.state);
    p.g.pos = offset(p.g.pos, v(1, 0, 0), leash_radius + 6);
    f.outside_time = leash_grace;
    f.hp = f.tune().hp;
    p.shoot();
    for (0..240) |_| {
        p.run(0.1);
        if (f.state == .idle) break;
    }
    try std.testing.expectEqual(.idle, f.state);
    p.g.pos = p.area.walkingPoint(v(0, 0, 1.6));
    f.face = calc.dirXZ(f.pos, p.g.pos);
    f.dash_cooldown = 60;
    for (0..20) |_| {
        p.run(0.1);
        try std.testing.expectEqual(.chase, f.state);
    }
}

test "a foe backing off stays where the hero can see it instead of slipping behind a bluff or up a slope" {
    const hideouts = [_]struct { ground: Perch.Kind, way: V, dark: V }{
        .{ .ground = .nook, .way = v(0, 0, 4.5), .dark = v(5, 0, 4.5) },
        .{ .ground = .terrace, .way = v(0, 0, 2), .dark = v(0, terrain.step, 8) },
    };
    for (hideouts) |hideout| for ([_]FoeKind{ .bandit_crossbowman, .split_morel, .regal_slime, .fire_imp, .fungal_warden }) |kind| {
        var p = try Perch.init(hideout.ground, kind, if (kind == .fire_imp) 1.8 else 2.4);
        defer p.deinit();
        const f = &p.g.foes[0];
        errdefer std.debug.print("{s}, {s} at {d:.2}, {d:.2}, {d:.2}\n", .{ @tagName(hideout.ground), @tagName(kind), f.pos.x, f.pos.y, f.pos.z });
        const sight = p.area.sight();
        try std.testing.expect(p.area.clearWalk(hideout.way, hideout.dark) and p.area.groundMap().direct(.{ hideout.way.x, hideout.way.y, hideout.way.z }, .{ hideout.dark.x, hideout.dark.z }));
        try std.testing.expectEqual(@as(f32, 0), sight.sightCoverage(p.g.pos, hideout.dark));
        if (kind == .fungal_warden) {
            p.g.foes[1] = .spawn(.fungal_oaf, p.area.walkingPoint(v(0, 0, -20)));
            p.g.foes[1].ai = .idle;
            p.g.foes[1].summoner = 0;
        }
        const began = p.gap();
        var widest = began;
        for (0..ticksOf(8)) |_| {
            f.recharge = @splat(60);
            if (kind == .fire_imp) f.wait(imp.Move, .retreat).* = 0;
            if (kind == .regal_slime) f.warp.wait = 60;
            const before = p.gap();
            const seen = sight.sightCoverage(p.g.pos, f.pos);
            p.run(tick);
            widest = @max(widest, p.gap());
            if (p.gap() > before) try std.testing.expect(sight.sightCoverage(p.g.pos, f.pos) >= seen);
        }
        if (hideout.ground == .nook) try std.testing.expect(widest > began + 0.5);
    };
}

test "a foe already out of sight may still back away" {
    var p = try Perch.init(.nook, .bandit_crossbowman, 4.5);
    defer p.deinit();
    const f = &p.g.foes[0];
    f.pos = p.area.walkingPoint(v(5, 0, 4.5));
    try std.testing.expectEqual(@as(f32, 0), p.area.sight().sightCoverage(p.g.pos, f.pos));
    try std.testing.expect(foe_ai.escape(f, p.g.pos, p.area) != null);
}

test "a fleeing foe turns on the hero as soon as the way is clear" {
    var p = try Perch.init(.ledge, .pib, 8);
    defer p.deinit();
    p.shoot();
    p.run(0.5);
    const f = &p.g.foes[0];
    try std.testing.expectEqual(.fleeing, f.state);
    p.g.pos = p.area.walkingPoint(offset(f.pos, v(1, 0, 0), 4));
    p.run(2 * tick);
    try std.testing.expect(f.state != .fleeing);
}

test "a real arrow from a ledge scatters the foe below" {
    var p = try Perch.init(.ledge, .golem, 9);
    defer p.deinit();
    const f = &p.g.foes[0];
    p.g.pos = p.area.walkingPoint(v(0, 0, 2.4));
    p.g.face = v(0, 0, 1);
    p.g.traveler.arrows = 1;
    const hp = f.hp;
    const mark = f.pos.add(v(0, 0.8, 0));
    const from = combat.torso(p.g.pos);
    p.g.shots.appendAssumeCapacity(.{ .flight = .{ .tip = from, .dir = mark.subtract(from).normalize() }, .shot = &hero_action.charged_shot });
    for (0..ticksOf(1)) |_| game_projectiles.advanceArrows(&p.g, p.area, true);
    try std.testing.expect(f.hp < hp and f.sniped);
    const before = p.gap();
    p.run(3);
    try std.testing.expect(p.gap() > before + 1);
}
