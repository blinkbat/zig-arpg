const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const centipede = @import("twinned_centipede.zig");
const foe_ai = @import("foe_ai.zig");
const foe_model = @import("foe.zig");
const game = @import("game.zig");
const game_fixture = @import("game_fixture.zig");
const game_foes = @import("game_foes.zig");
const game_projectiles = @import("game_projectiles.zig");
const hazards = @import("lantern_hazards.zig");
const imp = @import("fire_imp.zig");
const projectiles = @import("projectile.zig");
const world = @import("world.zig");

const Centipede = foe_model.Centipede;
const Foe = foe_model.Foe;
const Game = game.Game;
const V = rl.Vector3;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const ticksOf = @import("sim_time.zig").ticksOf;
const v = V.init;

const mother_slot = 9;

fn stage(source: Foe, area: *arena.Arena) Game {
    var g = game_fixture.loneFoe(.pib, 1, area);
    g.pos = v(-9, 0, 9);
    g.foes[0] = source;
    return g;
}

fn bystander(at: V) Foe {
    var f = Foe.spawn(.golem, at);
    f.ai = .idle_neutral;
    return f;
}

fn wallAt(map: *world.World, z: f32) !void {
    _ = try map.add(.{ .kind = .wall, .x = 0, .z = z, .shape = .{ .w = 3, .d = 0.3, .top = 2 } });
}

test "an erupting centipede hurts foes above it once, never itself, and cover stops it" {
    for (std.enums.values(enum { open, wall, rack })) |cover| {
        const covered = cover != .open;
        var map = world.World{};
        defer map.deinit();
        if (cover == .wall) try wallAt(&map, 0.75);
        if (cover == .rack) _ = try map.add(.{ .kind = .weapon_rack, .x = 0, .z = 0.75 });
        const area = try game_fixture.loadedArena(&map);
        defer area.destroy();
        var g = stage(.spawn(.twinned_centipede, v(centipede.middle * centipede.spacing, 0, 0)), area);
        defer g.deinit();
        const source = &g.foes[0];
        source.centipede_motion = Centipede.init(source, area);
        const c = &source.centipede_motion.?;
        for (&c.body, 0..) |*joint, i| joint.* = v((@as(f32, @floatFromInt(i)) - centipede.middle) * centipede.spacing, 0, 0);
        source.state = .chase;
        g.foes[1] = bystander(v(0, 0, 1.5));
        g.foes[2] = bystander(v(0, 0, -6));
        _ = @import("centipede_ai.zig").breach(source);
        for (0..ticksOf(Centipede.breach_tell) + ticksOf(centipede.rise_time) / 2) |_| game_foes.advanceFoe(&g, source, area);
        try expectEqual(centipede.Burrow.rising, c.burrow);
        const dealt: u16 = if (covered) 0 else Centipede.eruption.damage;
        if (cover == .rack) try expect(area.fragile()[0].broken);
        try expectEqual(g.foes[1].max_hp - dealt, g.foes[1].hp);
        try expectEqual(g.foes[2].max_hp, g.foes[2].hp);
        try expectEqual(source.max_hp, source.hp);
    }
}

test "imp breath scorches a foe standing in it, spares the imp and stops at cover" {
    for ([_]bool{ false, true }) |covered| {
        var map = world.World{};
        defer map.deinit();
        if (covered) try wallAt(&map, 1.4);
        const area = try game_fixture.loadedArena(&map);
        defer area.destroy();
        var g = stage(.spawn(.fire_imp, calc.zero), area);
        defer g.deinit();
        const source = &g.foes[0];
        source.face = v(0, 0, 1);
        g.pos = v(0, 0, 9);
        g.foes[1] = bystander(v(0, 0, 2.8));
        g.foes[2] = bystander(v(0, 0, -2.8));
        source.windUpMove(imp.Move, .breath);
        var peers = foe_ai.Peers{ .slots = g.foes };
        while (source.state == .windup) game_foes.impAttack(&g, source, area, &peers);
        const total = @as(f32, @floatFromInt(source.blowFor(imp.Move, .breath).damage)) * imp.exhale;
        const lost = g.foes[1].max_hp - g.foes[1].hp;
        if (covered) try expectEqual(0, lost) else {
            try expect(lost > 0 and @as(f32, @floatFromInt(lost)) <= total);
            try expect(!g.foes[1].weapon_ailments.burning.active());
            try expect(!g.foes[1].indicators.active());
        }
        try expectEqual(g.foes[2].max_hp, g.foes[2].hp);
        try expectEqual(source.max_hp, source.hp);
    }
}

test "a new foe in a fallen imp's slot can intercept its fireball" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = stage(.spawn(.fire_imp, calc.zero), area);
    defer g.deinit();
    g.pos = v(0, 0, 6);
    const health = g.traveler.hp;
    try g.fireballs.append(.{ .flight = .{ .tip = v(0, 1, 0), .dir = v(0, 0, 1) }, .thrower = 0 });
    g.foes[0].hp = 0;
    game_foes.fillSlot(&g, 0, bystander(v(0, 0, 3)));
    for (0..ticksOf(imp.ball_range / projectiles.Fireball.speed + 1)) |_| game_projectiles.advanceFireballs(&g, g.pos, area, true);
    try expectEqual(g.foes[0].max_hp - foe_model.imp_blows.get(.throw).damage, g.foes[0].hp);
    try expectEqual(health, g.traveler.hp);
}

test "an imp fireball stops at the first foe in its way, but not at its thrower" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = stage(.spawn(.fire_imp, calc.zero), area);
    defer g.deinit();
    g.pos = v(0, 0, 6);
    g.foes[1] = bystander(v(0, 0, 3));
    const ball = projectiles.Fireball{ .flight = .{ .tip = v(0, 1, 0), .dir = v(0, 0, 1) }, .thrower = 0 };
    for ([_]bool{ true, false }) |can_hit| {
        g.fireballs.len = 0;
        try g.fireballs.append(ball);
        const before = g.foes[1].hp;
        const health = g.traveler.hp;
        for (0..ticksOf(imp.ball_range / projectiles.Fireball.speed + 1)) |_| game_projectiles.advanceFireballs(&g, g.pos, area, can_hit);
        const dealt: u16 = if (can_hit) foe_model.imp_blows.get(.throw).damage else 0;
        try expectEqual(before - dealt, g.foes[1].hp);
        try expectEqual(health, g.traveler.hp);
        try expectEqual(g.foes[0].max_hp, g.foes[0].hp);
    }
}

test "fire barely marks an imp from another imp's breath, its fireball or a Firebolt, and never staggers it" {
    const area = try arena.testArena();
    defer area.destroy();
    const Fire = enum { breath, fireball, firebolt };
    for (std.enums.values(Fire)) |fire| {
        var lost: [2]f32 = undefined;
        for ([_]foe_model.FoeKind{ .golem, .fire_imp }, &lost) |kind, *share| {
            var g = stage(.spawn(.fire_imp, calc.zero), area);
            defer g.deinit();
            g.pos = v(0, 0, 9);
            const source = &g.foes[0];
            source.face = v(0, 0, 1);
            const target = &g.foes[1];
            target.* = .spawn(kind, v(0, 0, 2.8));
            target.max_hp = 1000;
            target.hp = target.max_hp;
            switch (fire) {
                .breath => {
                    source.windUpMove(imp.Move, .breath);
                    var peers = foe_ai.Peers{ .slots = g.foes };
                    while (source.state == .windup) game_foes.impAttack(&g, source, area, &peers);
                },
                .fireball => {
                    try g.fireballs.append(.{ .flight = .{ .tip = v(0, 1, 0), .dir = v(0, 0, 1) }, .thrower = 0 });
                    for (0..ticksOf(1)) |_| game_projectiles.advanceFireballs(&g, g.pos, area, true);
                },
                .firebolt => {
                    g.firebolts.appendAssumeCapacity(.{ .flight = .{ .tip = v(0, 0.9, 1.5), .dir = v(0, 0, 1) }, .damage = 40 });
                    for (0..ticksOf(1)) |_| game_projectiles.advanceFirebolts(&g, area, true);
                },
            }
            share.* = @floatFromInt(target.max_hp - target.hp);
        }
        const kept = 1 - foe_model.tuning(.fire_imp).fire_resist_percent / 100;
        try expect(lost[0] > 0);
        try std.testing.expectApproxEqAbs(lost[0] * kept, lost[1], 1);
    }
    var g = stage(.spawn(.fire_imp, calc.zero), area);
    defer g.deinit();
    const f = &g.foes[0];
    f.windUpMove(imp.Move, .breath);
    _ = game_foes.hurtFoeFrom(&g, 0, foe_model.imp_blows.get(.throw).damage, .fire, v(0, 0, 3), true, area);
    try expectEqual(foe_model.FoeState.windup, f.state);
}

test "acid spit splashes foes where it lands or strikes, and spares the slot that spat it" {
    const area = try arena.testArena();
    defer area.destroy();
    const Landing = enum { beside, through };
    for (std.enums.values(Landing)) |landing| {
        var g = stage(bystander(v(0, 0, if (landing == .beside) 5.8 else 3)), area);
        defer g.deinit();
        g.foes[mother_slot] = bystander(calc.zero);
        const target = v(0, 0, if (landing == .beside) 5 else 6);
        g.hazards.spit(v(0, 1.5, 0), target, 1, .{ .slot = mother_slot });
        while (g.hazards.gobs.len != 0) game_projectiles.advanceHazards(&g, area, true);
        try expectEqual(g.foes[0].max_hp - foe_model.Lantern.blows.get(.spit).damage, g.foes[0].hp);
        try expectEqual(g.foes[mother_slot].max_hp, g.foes[mother_slot].hp);
        if (landing == .through) try expect(g.hazards.puddles.constSlice()[0].pos.z < target.z - 1);
    }
}

test "acid pools burn a foe once per interval however many overlap, and spare floaters and their owner" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = stage(bystander(calc.zero), area);
    defer g.deinit();
    g.foes[1] = .spawn(.bloat, v(0.4, 0, 0));
    g.foes[mother_slot] = bystander(v(-0.3, 0, 0));
    for (0..2) |_| g.hazards.pool(calc.zero, 1, .{ .slot = mother_slot });
    const beats = 3;
    for (0..beats * ticksOf(hazards.burn_interval) + 2) |_| game_projectiles.advanceHazards(&g, area, true);
    try expectEqual(g.foes[0].max_hp - beats * hazards.foe_burn_damage, g.foes[0].hp);
    try expectEqual(g.foes[1].max_hp, g.foes[1].hp);
    try expectEqual(g.foes[mother_slot].max_hp, g.foes[mother_slot].hp);
    const settled = g.foes[0].hp;
    g.hazards.quench(mother_slot);
    for (0..ticksOf(1)) |_| game_projectiles.advanceHazards(&g, area, true);
    try expectEqual(settled, g.foes[0].hp);
}
