const std = @import("std");
const map_format = @import("map_format.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const game_attack = @import("game_attack.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_surroundings = @import("game_surroundings.zig");
const hero_action = @import("hero_action.zig");
const foe_model = @import("foe.zig");
const projectiles = @import("projectile.zig");
const ailment_model = @import("ailments.zig");
const game_fixture = @import("game_fixture.zig");
const arena = @import("arena.zig");
const foe_ai = @import("foe_ai.zig");
const calc = @import("calc.zig");
const centipede = @import("twinned_centipede.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const foe_kind = @import("foe_kind.zig");
const imp = @import("fire_imp.zig");
const mimic = @import("mimic.zig");
const slime_model = @import("slime.zig");
const sporeling = @import("sporeling.zig");
const warrior = @import("skeleton_warrior.zig");
const world_file = @import("world.zig");

const Game = game.Game;
const Action = hero_action.Action;
const Centipede = foe_model.Centipede;
const Flight = projectiles.Flight;
const Foe = foe_model.Foe;
const FoeKind = foe_model.FoeKind;
const FoeState = foe_model.FoeState;
const GasCloud = ailment_model.GasCloud;
const GolemBlow = foe_model.GolemBlow;
const Input = hero_action.Input;
const V = rl.Vector3;
const advance = game_fixture.advance;
const bodiesOverlap = foe_ai.bodiesOverlap;
const countDown = sim_time.countDown;
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const environmental_poison = ailment_model.environmental_poison;
const foeSpacing = foe_ai.foeSpacing;
const foe_slots = foe_kind.slots;
const golem_blows = foe_model.golem_blows;
const heavy_strike = hero_action.heavy_strike;
const hit_buildup = ailment_model.hit_buildup;
const light_strike = hero_action.light_strike;
const living = game_fixture.living;
const loadedArena = game_fixture.loadedArena;
const loneFoe = game_fixture.loneFoe;
const loneSlime = game_fixture.loneSlime;
const max_hp = hero_action.max_hp;
const quake_during = combat.quake_during;
const quake_reach = game_harm.quake_reach;
const quick_shot = hero_action.quick_shot;
const sameLevel = combat.sameLevel;
const terrain = arena.terrain;
const tick = sim_time.tick;
const ticksOf = sim_time.ticksOf;
const tuning = foe_model.tuning;
const v = V.init;
const withNodes = game_fixture.withNodes;
const zero = calc.zero;

test "every foe in the slime family skids once at both edges, even on a miss" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]FoeKind{ .slime, .slime_half, .slime_quarter, .regal_slime }) |kind| {
        var g = loneFoe(kind, 3, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.windUp(0);
        f.timer = 1.5 * tick;
        game_foes.advanceFoe(&g, f, area);
        try std.testing.expectEqual(@as(usize, 0), g.fx.next_particle);
        game_foes.advanceFoe(&g, f, area);
        try std.testing.expectEqual(.recover, f.state);
        try std.testing.expectEqual(max_hp, g.traveler.hp);
        const count = g.fx.next_particle;
        var sides = [_]bool{ false, false };
        for (g.fx.particles[0..count]) |piece| {
            try std.testing.expectEqual(.landing_dust, piece.kind);
            const across = dot(piece.pos.subtract(f.pos), calc.leftXZ(f.face));
            try std.testing.expectApproxEqAbs(f.girth(), @abs(across), 0.09);
            sides[@intFromBool(across > 0)] = true;
        }
        try std.testing.expect(sides[0] and sides[1]);
        game_foes.advanceFoe(&g, f, area);
        try std.testing.expectEqual(count, g.fx.next_particle);
    }
}

test "fungal hits divide one blow between its original type and chaos" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const volley = foe_model.shambler_blows.get(.volley);
    const flail = foe_model.shambler_blows.get(.flail);
    const spores = foe_model.fungal_blows.get(.spores);
    try std.testing.expect(flail.chaos_percent > 0 and flail.chaos_percent < volley.chaos_percent);
    try std.testing.expect(volley.chaos_percent < spores.chaos_percent and spores.chaos_percent < 100);
    const before = g.traveler.hp;
    game_harm.receiveHit(&g, null, volley.hit(g.face), area);
    try std.testing.expectEqual(volley.damage, before - g.traveler.hp);
    try withNodes(&g, &.{ .void_ward, .deep_ward });
    try std.testing.expectEqual(@as(f32, 20), g.traveler.stats.modifier(.chaos_resist));
    g.traveler.stats.modifiers.set(.fire_resist, 10);
    g.traveler.stats.modifiers.set(.elemental_resist, 0);
    for ([_]foe_model.Blow{ flail, volley }) |blow| {
        var hit = blow.hit(g.face);
        hit.damage = 100;
        const hp = g.traveler.hp;
        game_harm.receiveHit(&g, null, hit, area);
        try std.testing.expectEqual(@as(u16, if (hit.damage_type == .fire) 86 else 97), hp - g.traveler.hp);
    }
}

test "a slain slime spits goo at full opacity before sinking and fading" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = Foe.spawn(.slime, v(3, 0, 3));
    game_foes.defeat(&g, &g.foes[0], area);
    g.fx = .{};
    const first_burst = ticksOf(slime_model.spit_interval) + 1;
    advance(&g, first_burst, .{}, area);
    const chunks_per_burst = g.fx.next_particle;
    try std.testing.expect(chunks_per_burst > 0);
    advance(&g, ticksOf(slime_model.shudder_time) - 1 - first_burst, .{}, area);
    try std.testing.expectEqual(@as(f32, 1), g.foes[0].corpseShown());
    const particles = g.fx.next_particle;
    var chunks: usize = 0;
    for (g.fx.particles[0..particles]) |piece| {
        if (piece.kind == .goo) chunks += 1;
    }
    const bursts: usize = @intFromFloat(@floor(slime_model.shudder_time / slime_model.spit_interval));
    try std.testing.expectEqual(bursts * chunks_per_burst, chunks);
    advance(&g, ticksOf(slime_model.sink_time / 2) + 1, .{}, area);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), g.foes[0].corpseShown(), 0.03);
    advance(&g, ticksOf(slime_model.sink_time / 2) + 2, .{}, area);
    try std.testing.expectEqual(particles, g.fx.next_particle);
    try std.testing.expectEqual(@as(f32, 0), g.foes[0].corpseShown());
    try std.testing.expectEqual(@as(?f32, null), g.foes[0].slain);
}

test "a blow that leaves a slime under half its hp splits it into two halves" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    defer g.deinit();
    const threshold = g.foes[0].max_hp / 2;
    const damage: u16 = @intFromFloat(g.traveler.stats.weaponDamage(.sword, light_strike.damage));
    g.foes[0].hp = threshold + damage;
    game_attack.strike(&g, 0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(@as(usize, 1), living(&g));
    game_attack.strike(&g, 0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(@as(usize, 2), living(&g));
    var remaining: u16 = 0;
    for (g.foes) |f| if (f.hp > 0) {
        try std.testing.expectEqual(FoeKind.slime_half, f.kind);
        try std.testing.expectEqual(f.hp, f.max_hp);
        remaining += f.hp;
    };
    try std.testing.expectEqual(@as(u16, threshold - damage), remaining);
    var halves: [2]V = undefined;
    var n: usize = 0;
    for (g.foes) |f| if (f.hp > 0) {
        halves[n] = f.pos;
        n += 1;
    };
    try std.testing.expect(distXZ(halves[0], halves[1]) > 0.3);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
}

test "both slime splits spray from the old body and splash under each new body" {
    var yard = world_file.World{};
    defer yard.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    var cells = terrain.Window.around(0, 0, 3, 3).cells();
    while (cells.next()) |cell| yard.terrain.water.put(cell, terrain.WaterKind.clear.storeShallow());
    try area.load(&yard);
    for ([_]FoeKind{ .slime, .slime_half }) |kind| {
        var g = loneSlime(kind, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.pos = area.walkingPoint(zero);
        const seam = slime_model.spitPoint(f);
        f.hp = 5;
        const other = game_foes.split(&g, 0, v(0, 0, 1), area).?;
        var wet = [_]bool{ false, false };
        var gel = false;
        for (g.fx.particles[0..g.fx.next_particle]) |piece| {
            if (piece.kind == .splash) {
                for (&wet, [_]usize{ 0, other }) |*found, i| {
                    if (distXZ(piece.source, g.foes[i].pos) < 0.01) found.* = true;
                }
            } else {
                try std.testing.expect(distXZ(piece.pos, seam) < 0.12 and @abs(piece.pos.y - seam.y) <= 0.046);
                if (piece.kind == .goo) gel = true;
            }
        }
        try std.testing.expect(gel and wet[0] and wet[1]);
    }
}

test "a split preserves odd remaining health across its two living children" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]u8{ 50, 16 }) |before| {
        var g = loneSlime(.slime, area);
        defer g.deinit();
        g.foes[0].hp = before;
        game_attack.strike(&g, 0, .heavy, g.foes[0].ownBody(), area);
        try std.testing.expectEqual(@as(usize, 2), living(&g));
        const expected = @max(2, before - heavy_strike.damage);
        try std.testing.expectEqual(expected, g.foes[0].hp + g.foes[1].hp);
        for (g.foes[0..2]) |child| try std.testing.expectEqual(child.hp, child.max_hp);
    }
}

test "a split keeps a stunned slime stunned and never shortens its downtime" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]FoeState{ .stunned, .recover, .chase }) |before| {
        var g = loneSlime(.slime, area);
        defer g.deinit();
        g.foes[0].hp = 45;
        g.foes[0].state = before;
        g.foes[0].timer = 1.5;
        if (before == .stunned) g.foes[0].stun = g.foes[0].stunThreshold();
        game_attack.strike(&g, 0, .swing, g.foes[0].ownBody(), area);
        try std.testing.expectEqual(@as(usize, 2), living(&g));
        for (g.foes) |f| if (f.hp > 0) {
            try std.testing.expectEqual(if (before == .stunned) FoeState.stunned else FoeState.stagger, f.state);
            try std.testing.expectEqual(if (before == .chase) game_foes.split_reel else 1.5, f.timer);
        };
    }
}

test "a gas pulse splits a wounded slime once and both halves inherit its sword hit state" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |struck| {
        var g = loneSlime(.slime, area);
        defer g.deinit();
        g.foes[0].hp = 40;
        g.current.struck.setValue(0, struck);
        g.current.struck.setValue(1, !struck);
        g.gas[0] = .{ .pos = g.foes[0].pos, .remaining = GasCloud.interval + 1 };
        game_surroundings.advanceGas(&g, area, true);
        try std.testing.expectEqual(@as(usize, 2), living(&g));
        try std.testing.expectEqual(@as(u16, 35), g.foes[0].hp + g.foes[1].hp);
        for (g.foes[0..2], 0..) |child, i| {
            try std.testing.expectEqual(.slime_half, child.kind);
            try std.testing.expectEqual(child.max_hp, child.hp);
            try std.testing.expectEqual(struck, g.current.struck.isSet(i));
        }
    }
}

test "gas splitting a neutral slime leaves both halves peaceful until provoked" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    defer g.deinit();
    g.foes[0].ai = .idle_neutral;
    g.foes[0].hp = g.foes[0].max_hp / 2;
    g.gas[0] = .{ .pos = g.foes[0].pos, .remaining = GasCloud.interval + 1 };
    game_surroundings.advanceGas(&g, area, true);
    for (g.foes[0..2]) |*child| {
        try std.testing.expectEqual(.slime_half, child.kind);
        for (0..ticksOf(2)) |_| game_foes.advanceFoe(&g, child, area);
        try std.testing.expectEqual(.idle, child.state);
        child.provoke();
        try std.testing.expectEqual(.chase, child.state);
    }
}

test "arrows and Firebolts preserve sword hit state when splitting a slime" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]bool{ false, true }) |firebolt| {
        for ([_]bool{ false, true }) |struck| {
            var g = loneSlime(.slime, area);
            defer g.deinit();
            g.foes[0].hp = 40;
            g.current.struck.setValue(0, struck);
            g.current.struck.setValue(1, !struck);
            const flight = Flight{ .tip = g.foes[0].pos.add(v(0, 0.4, 0.2)), .dir = v(0, 0, -1) };
            if (firebolt) {
                g.firebolts.appendAssumeCapacity(.{ .flight = flight, .damage = 1 });
                game_projectiles.advanceFirebolts(&g, area, true);
            } else {
                g.shots.appendAssumeCapacity(.{ .flight = flight, .shot = &quick_shot });
                game_projectiles.advanceArrows(&g, area, true);
            }
            try std.testing.expectEqual(@as(usize, 2), living(&g));
            try std.testing.expectEqual(struck, g.current.struck.isSet(0));
            try std.testing.expectEqual(struck, g.current.struck.isSet(1));
        }
    }
}

test "fire imp takes three light cuts then jumps back with two wingbeats" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 1.25, area);
    defer g.deinit();
    const f = &g.foes[0];
    game_foes.advanceFoe(&g, f, area);
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state == .windup and f.using(imp.Move, .claw));
    const cut = f.attack().damage;
    var hits: usize = 0;
    for (0..ticksOf(imp.combo + 0.03)) |_| {
        const hp = g.traveler.hp;
        countDown(&g.feel.flash);
        game_foes.advanceFoe(&g, f, area);
        if (hp != g.traveler.hp) {
            try std.testing.expectEqual(cut, hp - g.traveler.hp);
            try std.testing.expect(g.flashing());
            hits += 1;
        }
    }
    try std.testing.expectEqual(imp.strikes.len, hits);
    for (0..ticksOf(0.53)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state == .windup and f.using(imp.Move, .retreat));
    const from = f.pos;
    var height: f32 = 0;
    for (0..ticksOf(imp.leap)) |_| {
        game_foes.advanceFoe(&g, f, area);
        height = @max(height, f.hop_height);
    }
    try std.testing.expect(f.hop_height == 0 and height > 0.8 and f.pos.z < from.z - 2.8 and f.face.z > 0.99);
}

test "fire imp misses a roll and a parry stops the next claw" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 1.2, area);
    defer g.deinit();
    g.face = v(0, 0, -1);
    const f = &g.foes[0];
    f.windUpMove(imp.Move, .claw);
    g.current = .{ .action = .roll, .duration = 1, .timer = 0.9 };
    for (0..ticksOf(0.43)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(g.traveler.hp == max_hp and !f.landed);
    game_fixture.holdParry(&g);
    for (0..ticksOf(0.26)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(g.current.parry_spent and f.state.disrupted() and g.traveler.hp == max_hp);
    try std.testing.expect(!f.ready(imp.Move, .claw));
    try std.testing.expect(f.quench != null);
}

test "a fire imp finishes a throw without release sparks when the projectile list is full" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 7.1, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.windUpMove(imp.Move, .throw);
    f.timer = tick;
    while (g.fireballs.len < g.fireballs.capacity()) g.fireballs.appendAssumeCapacity(.{ .flight = .{ .tip = zero, .dir = f.face } });
    const cursor = g.fx.next_particle;
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state == .recover and !f.ready(imp.Move, .throw));
    try std.testing.expectEqual(cursor, g.fx.next_particle);
    try std.testing.expectEqual(g.fireballs.capacity(), g.fireballs.len);
    for (g.fireballs.constSlice()) |ball| try std.testing.expectEqual(zero, ball.flight.tip);
}

test "wards stack only on the matching share of each foe attack" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try withNodes(&g, &.{ .heat_ward, .ember_ward, .frost_ward, .winter_ward, .storm_ward, .thunder_ward, .prismatic_ward, .aegis, .deep_ward });
    const stats = g.traveler.stats;
    for ([_]@import("progression.zig").Modifier{ .fire_resist, .cold_resist, .lightning_resist }) |effect| {
        try std.testing.expectEqual(@as(f32, 62), stats.total(effect));
    }
    try std.testing.expectEqual(@as(f32, 80), stats.total(.chaos_resist));
    const hp = g.traveler.hp;
    const bolt = foe_model.imp_blows.get(.throw);
    game_harm.receiveHit(&g, null, bolt.hit(g.face), area);
    try std.testing.expectEqual(@as(u16, 56), hp - g.traveler.hp);
    try std.testing.expectEqual(hit_buildup, g.traveler.ailments.burning.fraction());
    const claw = foe_model.imp_blows.get(.claw);
    const after = g.traveler.hp;
    game_harm.receiveHit(&g, null, claw.hit(g.face), area);
    try std.testing.expectEqual(claw.damage, after - g.traveler.hp);
    game_harm.loseHealth(&g, 10);
    try std.testing.expectEqual(claw.damage + 10, after - g.traveler.hp);
    try std.testing.expectEqual(.lightning, foe_model.Lantern.blows.get(.flash).damage_type);
    try std.testing.expectEqual(.chaos, foe_model.Lantern.blows.get(.spit).damage_type);
    try std.testing.expectEqual(.cold, foe_model.fungal_blows.get(.sprout).damage_type);
    try std.testing.expectEqual(.cold, foe_model.morel_blows.get(.sprout).damage_type);
}

test "fire wards save fractions across breath ticks without changing burning buildup" {
    const area = try arena.testArena();
    defer area.destroy();
    var lost: [2]u16 = undefined;
    var buildup: [2]f32 = undefined;
    for (0..2) |i| {
        var g = loneFoe(.fire_imp, 3.4, area);
        defer g.deinit();
        if (i == 1) try withNodes(&g, &.{ .heat_ward, .ember_ward });
        const hp = g.traveler.hp;
        for (0..ticksOf(imp.inhale + 0.8)) |_| game_foes.advanceFoe(&g, &g.foes[0], area);
        lost[i] = hp - g.traveler.hp;
        buildup[i] = g.traveler.ailments.burning.fraction();
    }
    try std.testing.expect(lost[0] > 20 and buildup[0] > 0);
    try std.testing.expectEqual(lost[0] - lost[0] / 5, lost[1]);
    try std.testing.expectEqual(buildup[0], buildup[1]);
}

test "fire imp breath commits, builds burning on contact and stops on interruption" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 3.4, area);
    defer g.deinit();
    const f = &g.foes[0];
    game_foes.advanceFoe(&g, f, area);
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state == .windup and f.using(imp.Move, .breath));
    const status = &g.traveler.ailments.burning;
    for (0..ticksOf(imp.inhale)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(status.fraction() == 0 and g.traveler.hp == max_hp);
    for (0..ticksOf(0.59)) |_| game_foes.advanceFoe(&g, f, area);
    const dose = status.fraction();
    try std.testing.expect(dose > 0.3 and dose < 0.6 and g.traveler.hp < max_hp);
    g.pos.x = 2;
    for (0..ticksOf(0.2)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(dose, status.fraction());
    g.pos.x = 0;
    for (0..ticksOf(0.8)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(status.active());
    f.state = .stagger;
    try std.testing.expect(imp.Pose.of(f, 0, area).jet == null);
    const hp = g.traveler.hp;
    for (0..ticksOf(ailment_model.burning.duration) + 2) |_| game_harm.advanceAilments(&g);
    try std.testing.expect(!status.active());
    try std.testing.expectEqual(100, hp - g.traveler.hp);
    try std.testing.expect(ailment_model.burning.per_second > environmental_poison.per_second and ailment_model.burning.duration < environmental_poison.duration);
}

test "fire imp leaves rising embers and harmless drifting fire after exhaling" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(4, 0, 0) }, area);
    defer g.deinit();
    g.clearFoes();
    const f = &g.foes[0];
    f.* = .spawn(.fire_imp, zero);
    f.windUpMove(imp.Move, .breath);
    f.timer = 0.65;
    for (0..ticksOf(0.66)) |_| game_foes.advanceFoe(&g, f, area);
    const last = imp.Pose.of(f, g.time, area).jet.?;
    try std.testing.expect(f.state == .recover and last.length > 4 and last.spent > 0);
    try std.testing.expect(!last.touches(v(0, 0, 3), area));
    f.timer = f.attack().recover - imp.disperse * 0.5;
    const fading = imp.Pose.of(f, g.time, area).jet.?;
    try std.testing.expect(fading.spent > last.spent and fading.at(3).y > last.at(3).y);
    f.timer = f.attack().recover - imp.disperse - tick;
    try std.testing.expect(imp.Pose.of(f, g.time, area).jet == null);
    try std.testing.expect(g.fx.next_particle >= 10);
    const mote = &g.fx.particles[0];
    const from = mote.pos.y;
    g.fx.update(0.12, area);
    try std.testing.expect(mote.kind == .cinder and mote.pos.y > from and mote.life < mote.max_life);
    g.fx.update(1, area);
    try std.testing.expect(mote.life == 0);
}

test "stopping or slaying a fire imp lets its fire fade without burning the hero" {
    const area = try arena.testArena();
    defer area.destroy();
    const Break = enum { stagger, stun, slay };
    for ([_]imp.Move{ .breath, .throw }) |move| for (std.enums.values(Break)) |by| {
        var g = loneFoe(.fire_imp, 3.4, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.windUpMove(imp.Move, move);
        f.setWindupProgress(0.9);
        var last = imp.Pose.of(f, 0, area);
        try std.testing.expect((last.jet != null) == (move == .breath) and (last.charge() > 0.5) == (move == .throw));
        switch (by) {
            .stagger => f.staggerFromHit(f.max_hp),
            .stun => f.daze(f.stunThreshold()),
            .slay => game_foes.killFoe(&g, f, area),
        }
        const cut = imp.Pose.of(f, 0, area);
        try std.testing.expectApproxEqAbs(last.fireScale(), cut.fireScale(), 0.001);
        try std.testing.expectApproxEqAbs(last.charge(), cut.charge(), 0.001);
        for (0..ticksOf(imp.disperse) + 1) |_| {
            g.update(.{}, area);
            const now = imp.Pose.of(f, 0, area);
            const before = if (last.jet) |jet| 1 - jet.spent else 0;
            const after = if (now.jet) |jet| 1 - jet.spent else 0;
            try std.testing.expect(@abs(after - before) < 0.05);
            try std.testing.expect(@abs(now.fireScale() - last.fireScale()) < 0.06 and @abs(now.charge() - last.charge()) < 0.06);
            last = now;
        }
        try std.testing.expect(last.jet == null and f.quench == null);
        if (by != .stagger) try std.testing.expectEqual(@as(f32, 0), last.charge());
        try std.testing.expectEqual(max_hp, g.traveler.hp);
        try std.testing.expectEqual(@as(f32, 0), g.traveler.ailments.burning.fraction());
    };
}

test "fire imp throws a slow bouncing ball that burns once and fades" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 7.1, area);
    defer g.deinit();
    const f = &g.foes[0];
    game_foes.advanceFoe(&g, f, area);
    game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.state == .windup and f.using(imp.Move, .throw));
    for (0..ticksOf(0.84)) |_| game_foes.advanceFoe(&g, f, area);
    const windup = imp.Pose.of(f, g.time, area);
    try std.testing.expect(windup.charge() > 0.9 and g.fireballs.len == 0);
    for (0..ticksOf(imp.cast_time) + 1 - ticksOf(0.84)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expectEqual(1, g.fireballs.len);
    try std.testing.expect(g.fireballs.constSlice()[0].flight.tip.z > windup.flameCenter().z + 1);
    try std.testing.expectEqual(0, g.fireballs.constSlice()[0].opacity());
    var bounced = false;
    var fading = false;
    for (0..ticksOf(2.65)) |i| {
        const previous = if (g.fireballs.len != 0) g.fireballs.constSlice()[0].lift else 0;
        const cursor = g.fx.next_particle;
        game_projectiles.advanceFireballs(&g, g.pos, area, true);
        if (g.fireballs.len == 0) break;
        const ball = g.fireballs.constSlice()[0];
        if (i == 3) try std.testing.expect(ball.opacity() > 0 and ball.opacity() < 1);
        if (i < ticksOf(0.85)) try std.testing.expectEqual(max_hp, g.traveler.hp);
        if (!bounced and ball.lift > 0 and previous < 0) {
            try std.testing.expect(g.fx.next_particle >= cursor + 20);
            try std.testing.expectApproxEqAbs(projectiles.Fireball.radius, ball.flight.tip.y - area.floorBelow(ball.flight.tip), 0.001);
            bounced = true;
        }
        if (ball.flight.stopped != null and ball.opacity() > 0 and ball.opacity() < 1) fading = true;
    }
    try std.testing.expect(bounced and fading and g.fireballs.len == 0);
    try std.testing.expectEqual(max_hp - f.attack().damage, g.traveler.hp);
    try std.testing.expectEqual(hit_buildup, g.traveler.ailments.burning.fraction());
}

test "fire imp orb flares and breaks into embers even when it reaches its range without a hit" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(4, 0, 0) }, area);
    defer g.deinit();
    try g.fireballs.append(.{ .flight = .{ .tip = v(0, 1, 0), .dir = v(0, 0, 1), .distance = imp.ball_range - 0.01 } });
    game_projectiles.advanceFireballs(&g, g.pos, area, false);
    try std.testing.expect(g.fx.next_particle >= 25);
    for (0..ticksOf(0.06)) |_| game_projectiles.advanceFireballs(&g, g.pos, area, false);
    const ball = g.fireballs.constSlice()[0];
    try std.testing.expect(ball.flare() > 1.3 and ball.sputter() > 0);
    for (0..ticksOf(projectiles.Fireball.vanish)) |_| game_projectiles.advanceFireballs(&g, g.pos, area, false);
    try std.testing.expect(g.fireballs.len == 0 and g.traveler.hp == max_hp);
}

test "fire imp breath and fireball stop at cover" {
    var yard = try map_format.parse("version: 1\nname: Fire lane\nfloor: 12 12\nstart: 0 2 180\nat: wall 0 0 0 1 w=1.8 d=0.2 top=2\n");
    defer yard.deinit();
    const area = try arena.Arena.loaded(&yard);
    defer area.destroy();
    var f = Foe.spawn(.fire_imp, v(0, 0, -2));
    f.windUpMove(imp.Move, .breath);
    f.timer = 1;
    const jet = imp.Pose.of(&f, 0, area).jet.?;
    try std.testing.expect(jet.at(jet.length).z < 0 and !jet.touches(v(0, 0, 1), area));
    var ball = projectiles.Fireball{ .flight = .{ .tip = combat.torso(f.pos), .dir = f.face } };
    for (0..ticksOf(1)) |_| if (ball.advance(null, &.{}, area) == .cover) break;
    try std.testing.expect(ball.flight.stopped != null and ball.flight.tip.z < 0);
}

test "fire imp cannot hit a hero just behind a closed iron gate" {
    var map = world_file.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .iron_gate, .x = 0, .z = 5.88 });
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    const hero = v(0, 0, 6.34);
    for ([_]bool{ false, true }) |open| {
        if (open) {
            area.openGate(0);
            area.advanceGates(arena.Gate.lift_time);
        }
        var ball = projectiles.Fireball{ .flight = .{ .tip = v(0, 1, 5.64), .dir = v(0, 0, 1) } };
        for (0..12) |_| {
            const result = ball.advance(.{ .before = hero, .now = hero }, &.{}, area);
            if (result == .clear) continue;
            try std.testing.expect(if (open) result == .hero else result == .cover);
            break;
        } else return error.MissedContact;
    }
}

test "sporeling clouds build once per tick, reverse both movement axes and spare aim and health" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    const status = &g.traveler.ailments.confused;
    for (0..2) |_| game_surroundings.releaseGas(&g, .spores, g.pos, area);
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.gas[0].covers(v(2.55, 0, 0), area));
    try std.testing.expect(!g.gas[0].covers(v(2.65, 0, 0), area));
    try std.testing.expectApproxEqAbs(ailment_model.spore_buildup_per_second, status.fraction(), 0.0001);
    advance(&g, ticksOf(1.5), .{}, area);
    try std.testing.expect(status.active());
    const input = Input{ .move = v(0.4, 0, 0.7), .aim = v(1, 0, 0) };
    advance(&g, ticksOf(0.2), input, area);
    try std.testing.expect(g.pos.x < 0 and g.pos.z < 0 and g.face.x > 0.99);
    advance(&g, ticksOf(5.6), .{}, area);
    try std.testing.expect(status.active());
    advance(&g, ticksOf(0.2), .{}, area);
    try std.testing.expect(!status.active() and status.fraction() == 0);
    const before = g.pos;
    advance(&g, ticksOf(0.2), input, area);
    try std.testing.expect(g.pos.x > before.x and g.pos.z > before.z);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.ailments.poison.fraction());
}

test "sporeling prefers a grounded headbutt in reach and cannot turn through the strike" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |evade| {
        var g = Game.with(.{ .pos = v(0, 0, 1.1) }, area);
        defer g.deinit();
        g.clearFoes();
        const f = &g.foes[0];
        f.* = .spawn(.sporeling, zero);
        f.state = .chase;
        game_foes.advanceFoe(&g, f, area);
        try std.testing.expect(f.state == .windup and !sporeling.leaping(f) and !f.diving());
        if (evade) g.pos.z *= -1;
        for (0..ticksOf(0.45)) |_| game_foes.advanceFoe(&g, f, area);
        try std.testing.expect(f.state == .recover and !f.landing() and g.gas[0].remaining == 0);
        try std.testing.expectEqual(if (evade) max_hp else max_hp - f.attack().damage, g.traveler.hp);
    }
}

test "sporeling commits before leaping, only strikes on landing, and sometimes falls flat instead" {
    const area = try arena.testArena();
    defer area.destroy();
    var landed = false;
    var tripped = false;
    for (0..12) |seed| {
        var g = Game.with(.{ .pos = v(0, 0, 3) }, area);
        defer g.deinit();
        g.clearFoes();
        g.luck = std.Random.DefaultPrng.init(seed);
        const f = &g.foes[0];
        f.* = .spawn(.sporeling, zero);
        game_foes.advanceFoe(&g, f, area);
        game_foes.advanceFoe(&g, f, area);
        try std.testing.expectEqual(FoeState.windup, f.state);
        const evade = seed % 2 == 1;
        if (evade) g.pos.x = 3;
        var high: f32 = 0;
        for (0..ticksOf(1.3)) |_| {
            try std.testing.expectEqual(max_hp, g.traveler.hp);
            game_foes.advanceFoe(&g, f, area);
            high = @max(high, f.hop_height);
            if (f.state != .windup) break;
        }
        if (f.state == .fallen) {
            tripped = true;
            try std.testing.expect(high == 0 and g.gas[0].remaining == 0 and g.traveler.hp == max_hp);
            try std.testing.expectEqual(zero, f.pos);
        } else {
            landed = true;
            try std.testing.expect(f.state == .recover and high > 1.6 and f.hop_height == 0);
            try std.testing.expectApproxEqAbs(@as(f32, 3), f.pos.z, 0.0001);
            try std.testing.expectEqual(@as(f32, 0), f.pos.x);
            try std.testing.expectEqual(GasCloud.Kind.spores, g.gas[0].kind);
            try std.testing.expectEqual(GasCloud.spore_lifetime, g.gas[0].remaining);
            try std.testing.expectEqual(@as(u16, if (evade) max_hp else max_hp - f.attack().damage), g.traveler.hp);
            try std.testing.expect(g.gas[1].remaining == 0);
        }
    }
    try std.testing.expect(landed and tripped);
}

test "a stagger keeps a runner on its stepping foot and a hopper starts its next hop afresh" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]FoeKind{ .fire_imp, .quayside_scavenger, .skeleton_warrior, .slime, .sporeling }) |kind| {
        var g = loneFoe(kind, 2, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.shield_hp = 0;
        f.state = .chase;
        f.pace = 1;
        f.stride = 0.1;
        f.staggerFromHit(f.max_hp);
        try std.testing.expectEqual(.stagger, f.state);
        g.update(.{}, area);
        try std.testing.expectEqual(if (f.tune().gait == .pace) @as(f32, 0.1) else 0, f.stride);
    }
}

test "a hit during a stagger does not flinch again when the stagger ends" {
    var f = Foe.spawn(.pib, zero);
    f.staggerFromHit(f.max_hp);
    f.wound(1);
    f.state = .chase;
    try std.testing.expect(f.flash > 0);
    try std.testing.expectEqual(@as(f32, 0), f.hitFlinch());
}

test "light stagger grounds interrupted leaps before pursuit resumes" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]FoeKind{ .fire_imp, .skeleton_warrior, .sporeling }) |kind| {
        var g = loneFoe(kind, 2, area);
        defer g.deinit();
        const f = &g.foes[0];
        switch (kind) {
            .fire_imp => f.windUpMove(imp.Move, .retreat),
            .skeleton_warrior => {
                f.shield_hp = 0;
                f.windUpMove(warrior.Move, .smash);
            },
            .sporeling => {
                f.windUpMove(sporeling.Move, .leap);
                f.timer = sporeling.flight / 2;
            },
            else => unreachable,
        }
        for (0..ticksOf(2)) |_| {
            game_foes.advanceFoe(&g, f, area);
            if (f.hop_height > 0.8) break;
        } else return error.MissingLeap;
        const height = f.hop_height;
        f.wound(15);
        f.staggerFromHit(15);
        try std.testing.expectEqual(.stagger, f.state);
        g.update(.{}, area);
        try std.testing.expect(f.hop_height > 0 and f.hop_height < height);
        for (0..ticksOf(combat.stagger_time)) |_| {
            if (f.state != .stagger) break;
            g.update(.{}, area);
        }
        try std.testing.expectEqual(.chase, f.state);
        try std.testing.expectEqual(@as(f32, 0), f.hop_height);
        try std.testing.expect(!foe_ai.skipsSpacing(f));
    }
}

test "stunning an airborne sporeling cancels the impact and cloud and lowers its lock point" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.sporeling, 1.8, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.windUpMove(sporeling.Move, .leap);
    f.timer = sporeling.flight / 2;
    f.leap_distance = 3.6;
    game_foes.advanceFoe(&g, f, area);
    const lock = f.aimPoint(false);
    try std.testing.expect(lock.y > 2 and f.diving());
    var contacts = f.meleeContacts();
    try std.testing.expect(contacts.next().?.span.?[0] > 1.6);
    f.daze(f.stunThreshold());
    g.update(.{}, area);
    try std.testing.expect(f.hop_height > 1.5 and f.aimPoint(false).y < lock.y);
    advance(&g, ticksOf(0.5), .{}, area);
    try std.testing.expect(f.hop_height == 0 and g.gas[0].remaining == 0 and g.traveler.hp == max_hp);
}

test "sporeling buildup decays outside the cloud, respects height and leaves foes unharmed" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.pib, 0, area);
    defer g.deinit();
    game_surroundings.releaseGas(&g, .spores, zero, area);
    const status = &g.traveler.ailments.confused;
    for (0..ticksOf(0.5)) |_| game_surroundings.advanceGas(&g, area, true);
    const dose = status.fraction();
    try std.testing.expect(dose > 0 and dose < 1);
    try std.testing.expect(!g.flashing() and !g.foes[0].flashing());
    g.pos.y = terrain.step;
    for (0..ticksOf(1)) |_| game_surroundings.advanceGas(&g, area, true);
    try std.testing.expectEqual(dose, status.fraction());
    for (0..ticksOf(5)) |_| {
        game_surroundings.advanceGas(&g, area, true);
        game_harm.advanceAilments(&g);
    }
    try std.testing.expectEqual(@as(f32, 0), status.fraction());
    try std.testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
    game_surroundings.releaseGas(&g, .poison, zero, area);
    for (0..GasCloud.interval) |_| game_surroundings.advanceGas(&g, area, true);
    const foe = &g.foes[0];
    try std.testing.expectEqual(foe.max_hp - GasCloud.foe_damage, foe.hp);
    try std.testing.expect(foe.flashing() and foe.hitFlinch() == 0);
    try std.testing.expect(!foe.indicators.active() and !g.flashing());
}

test "sporeling finishes an idle hop without pushing its neighbor" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game{ .pos = v(0, 0, 30) };
    defer g.deinit();
    g.holdFoes(0);
    const f = &g.foes[0];
    f.* = .spawn(.sporeling, zero);
    f.wander.goal = v(0, 0, 1);
    const other = &g.foes[1];
    other.* = .spawn(.pib, v(0, 0, 1.2));
    for (0..ticksOf(0.8)) |_| game_foes.advanceFoe(&g, f, area);
    try std.testing.expect(f.pos.z > 0 and distXZ(f.pos, other.pos) >= foeSpacing(f.girth(), other.girth()));
    try std.testing.expect(f.hop_height == 0 and f.stride == 0);
}

test "sporeling counts down the leash while hopping home and settles at timeout" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 30) }, area);
    defer g.deinit();
    g.clearFoes();
    var f = Foe.spawn(.sporeling, zero);
    f.pos.z = 3;
    f.headHome();
    f.return_left = 2 * tick;
    f.stride = sporeling.coil;
    f.leap_distance = 1;
    game_foes.advanceFoe(&g, &f, area);
    try std.testing.expect(f.state == .returning and f.hop_height > 0);
    game_foes.advanceFoe(&g, &f, area);
    try std.testing.expect(f.state == .idle and f.stride == 0 and f.hop_height == 0);
    try std.testing.expectEqual(f.pos, f.home);
}

test "sporeling short hops pause for the coil and cover one stride without leaving a cloud" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 7) }, area);
    defer g.deinit();
    g.clearFoes();
    var f = Foe.spawn(.sporeling, zero);
    f.state = .chase;
    for (0..ticksOf(0.12)) |_| game_foes.advanceFoe(&g, &f, area);
    try std.testing.expectEqual(zero, f.pos);
    for (0..ticksOf(0.21)) |_| game_foes.advanceFoe(&g, &f, area);
    try std.testing.expect(f.hop_height > 0.4 and f.pos.z > 0.45);
    for (0..ticksOf(0.31)) |_| game_foes.advanceFoe(&g, &f, area);
    try std.testing.expectApproxEqAbs(@as(f32, sporeling.hop_reach), f.pos.z, 0.0001);
    try std.testing.expect(f.hop_height == 0 and g.gas[0].remaining == 0);
}

test "a lethal blow never splits and a quarter slime never splits" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime_half, area);
    defer g.deinit();
    g.foes[0].hp = 10;
    game_attack.strike(&g, 0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(@as(usize, 0), living(&g));
    try std.testing.expectEqual(tuning(.slime_half).fragments, g.traveler.fragments);
    g.deinit();
    g = loneSlime(.slime_quarter, area);
    g.foes[0].hp = 15;
    game_attack.strike(&g, 0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(@as(usize, 1), living(&g));
}

test "a Mold Slime pays the same total for every combination of splits" {
    const area = try arena.testArena();
    defer area.destroy();
    for (0..4) |splits| {
        var g = loneSlime(.slime, area);
        defer g.deinit();
        for (0..splits) |_| {
            for (g.foes, 0..) |*f, i| {
                if (f.hp == 0 or f.kind.split() == null) continue;
                try std.testing.expect(game_foes.hurtFoeFrom(&g, i, @intCast(f.hp / 2 + 1), null, g.pos, true, area) != null);
                break;
            } else return error.MissingSlime;
        }
        try std.testing.expectEqual(splits + 1, living(&g));
        try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
        for (g.foes, 0..) |*f, i| {
            if (f.hp > 0) _ = game_foes.hurtFoeFrom(&g, i, @intCast(f.hp), null, g.pos, true, area);
        }
        try std.testing.expectEqual(@as(u16, 20), g.traveler.fragments);
    }
}

test "a big slime can become four quarters inside the reserved slots" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(20, 0, 20) }, area);
    defer g.deinit();
    const start = living(&g);
    const big = area.firstSpawn(.slime).?;
    var hits: usize = 0;
    while (hits < 40) : (hits += 1) {
        for (g.foes, 0..) |*f, index| {
            if (f.hp == 0 or f.tune().gait != .hop or f.kind.split() == null) continue;
            if (distXZ(f.pos, area.spawns()[big].pos) > 4) continue;
            f.stun = 0;
            const damage = g.traveler.stats.weaponDamage(.bow, quick_shot.weight.damage);
            game_attack.landWeaponHit(&g, index, quick_shot.weight.hit, damage, f.ownBody(), calc.dirXZ(g.pos, f.pos), quick_shot.feedback, area);
            break;
        }
    }
    var quarters: usize = 0;
    for (g.foes) |f| quarters += @intFromBool(f.hp > 0 and f.kind == .slime_quarter);
    try std.testing.expectEqual(@as(usize, 4), quarters);
    try std.testing.expectEqual(start + 3, living(&g));
}

test "ambient slime spores preserve the combat random stream" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    defer g.deinit();
    var expected = g.luck;
    for (0..240) |_| game_foes.shedSpores(g.foes, &g.fx);
    try std.testing.expectEqual(expected.random().int(u64), g.luck.random().int(u64));
}

test "a slime hit builds up poison and a second dose causes damage over time" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    defer g.deinit();
    g.foes[0].face = v(0, 0, 1);
    g.foes[0].state = .windup;
    g.foes[0].timer = tick;
    g.update(.{}, area);
    const struck = max_hp - tuning(.slime).blows[0].damage;
    try std.testing.expectEqual(@as(u16, struck), g.traveler.hp);
    try std.testing.expectEqual(hit_buildup, g.traveler.ailments.poison.buildup.fraction);
    try std.testing.expect(!g.poisoned());
    g.foes[0].hp = 0;
    const poison = tuning(.slime).poison.?;
    game_harm.receiveHit(&g, null, .{ .damage = 0, .away = v(1, 0, 0), .crushing = true, .afflictions = .{ .poison = poison } }, area);
    try std.testing.expect(g.poisoned());
    advance(&g, ticksOf(poison.duration) + 2, .{}, area);
    const lost = struck - g.traveler.hp;
    try std.testing.expectApproxEqAbs(poison.per_second * poison.duration, @as(f32, @floatFromInt(lost)), 1);
    try std.testing.expect(!g.poisoned());
    const settled = g.traveler.hp;
    advance(&g, 240, .{}, area);
    try std.testing.expectEqual(settled, g.traveler.hp);
}

test "a regal slime notices a golem wound after another healer checked the same tick" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = game_fixture.loneGolem(4 - GolemBlow.slam.move().leap, area);
    defer g.deinit();
    g.pos = v(-12, 0, 0);
    g.foes[1] = g.foes[0];
    g.foes[1].face = v(0, 0, 1);
    g.foes[1].windUp(GolemBlow.slam.index());
    g.foes[1].timer = tick / 2;
    g.foes[0] = .spawn(.regal_slime, v(-3, 0, 0));
    g.foes[2] = .spawn(.regal_slime, v(3, 0, 0));
    const ally = &g.foes[foe_slots - 1];
    ally.* = .spawn(.slime, zero);
    ally.max_hp = 400;
    ally.hp = ally.max_hp;
    game_foes.advanceFoes(&g, area);
    try std.testing.expectEqual(ally.max_hp - golem_blows.get(.slam).damage, ally.hp);
    try std.testing.expectEqual(@as(f32, 0), g.foes[0].heal_charge);
    try std.testing.expectEqual(tick, g.foes[2].heal_charge);
}

test "the golem slam harms other foes once in its lane and respects cover and elevation" {
    for (std.enums.values(enum { open, wall, rack })) |cover| {
        const blocked = cover != .open;
        var map = world_file.World{};
        defer map.deinit();
        if (cover == .wall) _ = try map.add(.{ .kind = .wall, .x = 0, .z = -1.5, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
        if (cover == .rack) _ = try map.add(.{ .kind = .weapon_rack, .x = 0, .z = -2 });
        const area = try loadedArena(&map);
        defer area.destroy();
        var g = game_fixture.loneGolem(4 - GolemBlow.slam.move().leap, area);
        defer g.deinit();
        g.pos = if (cover == .rack) zero else v(-5, 0, 0);
        const source = &g.foes[0];
        source.face = v(0, 0, 1);
        source.windUp(GolemBlow.slam.index());
        source.timer = tick / 2;
        g.foes[1] = .spawn(.golem, zero);
        g.foes[2] = .spawn(.golem, v(0, terrain.step, 0));
        g.foes[3] = .spawn(.golem, v(-3, 0, 0));
        const crawler = &g.foes[4];
        crawler.* = .spawn(.twinned_centipede, v(centipede.middle * centipede.spacing, 0, 0));
        crawler.centipede_motion = Centipede.init(crawler, area);
        crawler.centipede_motion.?.burrow = .surface;
        for (&crawler.centipede_motion.?.body, 0..) |*joint, i| joint.* = v(@as(f32, @floatFromInt(i)) * centipede.spacing, 0, 0);
        const health = g.traveler.hp;
        game_foes.advanceFoe(&g, source, area);
        game_foes.advanceFoe(&g, source, area);
        if (cover == .rack) try std.testing.expect(area.fragile()[0].broken);
        try std.testing.expectEqual(health, g.traveler.hp);
        try std.testing.expectEqual(source.max_hp, source.hp);
        try std.testing.expectEqual(g.foes[1].max_hp - if (blocked) @as(u8, 0) else golem_blows.get(.slam).damage, g.foes[1].hp);
        try std.testing.expectEqual(g.foes[2].max_hp, g.foes[2].hp);
        try std.testing.expectEqual(g.foes[3].max_hp, g.foes[3].hp);
        try std.testing.expectEqual(crawler.max_hp - if (blocked) @as(u8, 0) else golem_blows.get(.slam).damage, crawler.hp);
        if (!blocked) {
            const after = crawler.hp;
            g.gas[0] = .{ .pos = v(-3, 0, 0), .remaining = GasCloud.interval + 1 };
            try std.testing.expect(!g.gas[0].covers(crawler.pos, area));
            try std.testing.expect(g.gas[0].covers(crawler.centipede_motion.?.body[1], area));
            game_surroundings.advanceGas(&g, area, true);
            try std.testing.expectEqual(after - GasCloud.foe_damage, crawler.hp);
        }
    }
}

test "mimic squeezes once while nearby foes step back and all other damage is blocked" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = @import("game_fixture.zig").loneFoe(.mimic, 1, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.windUpMove(mimic.Move, .grab);
    const grab = f.attack();
    f.timer = tick;
    const hp = g.traveler.hp;
    g.update(.{}, area);
    try std.testing.expect(g.grabber() == f and !game_harm.vulnerable(&g));
    const other = &g.foes[1];
    other.* = .spawn(.pib, v(1.1, 0, 0));
    other.state = .chase;
    game_harm.receiveHit(&g, other, .{ .damage = 50, .away = other.face, .crushing = true }, area);
    game_harm.loseHealth(&g, 35);
    game_harm.hurt(&g, 25, .{ .hit = .physical }, area);
    for (0..ticksOf(grab.recover * 0.46)) |_| g.update(.{ .interact = true, .move = v(1, 0, 0) }, area);
    try std.testing.expectEqual(hp, g.traveler.hp);
    try std.testing.expectEqual(zero, g.pos);
    try std.testing.expect(other.pos.x > 1.6 and g.squeezed().lift > 0.28);
    for (0..ticksOf(grab.recover * 0.19)) |_| g.update(.{}, area);
    try std.testing.expect(g.grabber() == f and g.squeezed().pressure > 0.5);
    try std.testing.expectEqual(grab.damage, hp - g.traveler.hp);
    game_harm.loseHealth(&g, 35);
    for (0..ticksOf(grab.recover * 0.21)) |_| g.update(.{}, area);
    try std.testing.expectEqual(grab.damage, hp - g.traveler.hp);
    try std.testing.expect(g.grabber() == null and g.current.action == .idle);
    game_harm.loseHealth(&g, 1);
    try std.testing.expectEqual(grab.damage + 1, hp - g.traveler.hp);
}

test "a hopper caught beside a held hero lands its hop, then gives room" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]FoeKind{ .sporeling, .mimic, .slime }) |kind| {
        errdefer std.debug.print("{s}\n", .{@tagName(kind)});
        var g = @import("game_fixture.zig").loneFoe(.mimic, 1, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        const holder = &g.foes[0];
        holder.windUpMove(mimic.Move, .grab);
        holder.timer = tick;
        g.update(.{}, area);
        const clearance = holder.holdOf().?.clearance;
        const other = &g.foes[1];
        other.* = .spawn(kind, v(clearance - 0.3, 0, 0));
        other.state = .chase;
        other.face = v(-1, 0, 0);
        other.recharge = @splat(60);
        const bound = other.tune().gait == .bound;
        other.stride = if (bound) 0.3 else 0.5;
        for (0..ticksOf(1.5)) |_| {
            const before = other.stride;
            g.update(.{}, area);
            try std.testing.expect(g.grabber() == holder);
            if (calc.distXZ(other.pos, g.pos) >= clearance) break;
            if (bound and before == 0) try std.testing.expectEqual(0, other.hop_height) else try std.testing.expect(other.stride != before);
        } else return error.NeverGaveRoom;
        if (bound) try std.testing.expectEqual(0, other.stride);
    }
}

test "a hero freed early leaves the holder's grip open" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = @import("game_fixture.zig").loneFoe(.mimic, 1, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.windUpMove(mimic.Move, .grab);
    f.timer = tick;
    g.update(.{}, area);
    try std.testing.expect(g.grabber() == f);
    g.holdForScript();
    try std.testing.expect(g.grabber() == null and !f.gripping());
}

test "a blast that kills the grabber and staggers the hero preserves the fall height" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.quayside_scavenger, 1, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const holder = &g.foes[0];
    holder.hp = 100;
    holder.windUpMove(@import("quayside_scavenger.zig").Move, .swallow);
    holder.timer = tick;
    g.update(.{}, area);
    holder.setRecoverProgress(0.3);
    g.update(.{}, area);
    const lift = g.squeezed().lift;
    try std.testing.expect(lift > 1);
    const height = g.pos.y + lift;
    const shambler = &g.foes[1];
    shambler.* = .spawn(.fungal_shambler, g.pos.add(v(1, 0, 0)));
    shambler.hp = 0;
    shambler.slain = g.time;
    game_surroundings.blowShambler(&g, shambler, area);
    try std.testing.expect(holder.hp == 0 and g.current.grabbed_by == null);
    try std.testing.expectEqual(.stagger, g.current.action);
    try std.testing.expectEqual(height, g.pos.y);
    g.update(.{}, area);
    try std.testing.expect(g.pos.y > 0 and g.pos.y < height);
}

test "a lethal mimic squeeze releases the hero on death or Last Stand" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |survive| {
        var g = @import("game_fixture.zig").loneFoe(.mimic, 1, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        if (survive) try withNodes(&g, &.{.last_stand});
        g.traveler.hp = 3;
        const f = &g.foes[0];
        f.windUpMove(mimic.Move, .grab);
        f.timer = tick;
        for (0..ticksOf(f.attack().recover * mimic.crush_at) + 3) |_| g.update(.{}, area);
        try std.testing.expect(g.grabber() == null and g.current.grabbed_by == null);
        try std.testing.expectEqual(survive, g.traveler.last_stand_spent);
        try std.testing.expectEqual(!survive, g.state == .dead);
        try std.testing.expectEqual(@as(u16, @intFromBool(survive)), g.traveler.hp);
        const pose = mimic.Pose.of(f, g.time);
        try std.testing.expect(!f.gripping() and pose.grab == 1 and pose.squeeze.pressure > 0.9);
        try std.testing.expectEqual(pose.around(zero).victim, pose.victim);
        f.windUpMove(mimic.Move, .grab);
        f.finishWindup();
        f.setRecoverProgress(mimic.crush_at);
        try std.testing.expectEqual(0, mimic.Pose.of(f, g.time).grab);
    }
}

test "a slam shakes and rumbles faintly, fading with distance" {
    const area = try arena.testArena();
    defer area.destroy();
    var near = Game.with(.{ .pos = zero }, area);
    defer near.deinit();
    game_harm.groundImpact(&near, .{ .at = v(0, 0, -3), .strength = 1 });
    var far = Game.with(.{ .pos = zero }, area);
    defer far.deinit();
    game_harm.groundImpact(&far, .{ .at = v(0, 0, -9), .strength = 1 });
    var beyond = Game.with(.{ .pos = zero }, area);
    defer beyond.deinit();
    game_harm.groundImpact(&beyond, .{ .at = v(0, 0, -quake_reach), .strength = 1 });
    try std.testing.expect(near.feel.shake > far.feel.shake and far.feel.shake > 0 and beyond.feel.shake == 0);
    try std.testing.expect(near.feel.motor_low > far.feel.motor_low and beyond.feel.motor_low == 0);
    near.time += quake_during / 4;
    far.time += quake_during / 4;
    try std.testing.expect(near.cameraKick().?.length() > far.cameraKick().?.length());
    try std.testing.expect(beyond.cameraKick() == null);
    var hurt = Game.with(.{ .pos = zero }, area);
    defer hurt.deinit();
    game_harm.impact(&hurt.feel, .hurt);
    try std.testing.expect(near.feel.shake < 0.5 * hurt.feel.shake);
}

test "a bloat flies over the hero without pushing and arms behind them" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.bloat, 2.9, area);
    defer g.deinit();
    g.luck = std.Random.DefaultPrng.init(0);
    const f = &g.foes[0];
    const start = g.pos;
    var overhead = false;
    const crossing = (distXZ(f.pos, start) + 1) / @import("bloat.zig").Flyover.glideSpeed(f);
    for (0..ticksOf(crossing + 1)) |_| {
        g.update(.{}, area);
        try std.testing.expectEqual(start, g.pos);
        if (distXZ(f.pos, start) < arena.actor_radius) {
            try std.testing.expect(!bodiesOverlap(f.pos, start));
            overhead = true;
        }
        if (f.state == .windup) break;
    } else return error.MissingWindup;
    try std.testing.expect(overhead and dot(g.face, f.pos.subtract(start)) < -0.8);
}

test "a bloat clears sword reach and commits to the hero's back at takeoff" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.bloat, 1, area);
    defer g.deinit();
    const f = &g.foes[0];
    g.luck = std.Random.DefaultPrng.init(0);
    f.state = .chase;
    const start = g.pos;
    const facing = g.face;
    for (0..ticksOf(0.3)) |_| {
        game_foes.advanceFoe(&g, f, area);
        if (f.pos.y > 2) break;
    } else return error.MissingAscent;
    try std.testing.expect(f.state == .chase);
    for ([_]Action{ .swing, .heavy }) |attack| {
        game_attack.start(&g, attack);
        var walking = false;
        while (g.current.action != .idle) game_attack.advanceAction(&g, .{}, &walking, area);
        try std.testing.expect(f.hp > 0);
    }
    g.pos = start;
    g.face = facing.scale(-1);
    const crossing = (distXZ(f.pos, start) + 1) / @import("bloat.zig").Flyover.glideSpeed(f);
    for (0..ticksOf(crossing + 1)) |_| {
        game_foes.advanceFoe(&g, f, area);
        if (f.state == .windup) break;
    } else return error.MissingDescent;
    try std.testing.expect(sameLevel(f.pos, g.pos));
    try std.testing.expect(dot(facing, f.pos.subtract(start)) < -0.8);
}
