const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_rest = @import("game_rest.zig");
const game_surroundings = @import("game_surroundings.zig");
const ailment_model = @import("ailments.zig");
const hero_action = @import("hero_action.zig");
const game_fixture = @import("game_fixture.zig");
const arena = @import("arena.zig");
const combat = @import("combat.zig");
const calc = @import("calc.zig");
const hazard_model = @import("lantern_hazards.zig");
const lantern_ai = @import("mother_lantern_ai.zig");
const sim_time = @import("sim_time.zig");
const foe_model = @import("foe.zig");
const fx = @import("fx.zig");
const vision = @import("vision.zig");
const world_file = @import("world.zig");

const Game = game.Game;
const GasCloud = ailment_model.GasCloud;
const Input = hero_action.Input;
const advance = game_fixture.advance;
const clearTorso = combat.clearTorso;
const distXZ = calc.distXZ;
const environmental_poison = ailment_model.environmental_poison;
const loadedArena = game_fixture.loadedArena;
const loneSlime = game_fixture.loneSlime;
const max_hp = hero_action.max_hp;
const quake_during = combat.quake_during;
const terrain = arena.terrain;
const tick = sim_time.tick;
const ticksOf = sim_time.ticksOf;
const tuning = foe_model.tuning;
const V = rl.Vector3;
const v = V.init;
const zero = calc.zero;

test "a bridge touchdown raises dust on its far bank and sends one jolt" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const span = area.bridges()[0];
    area.fellBridge(0);
    advance(&g, ticksOf(arena.bridge.fall_time / 2), .{}, area);
    try std.testing.expect(!area.bridges()[0].landed() and game_harm.cameraKick(&g) == null and g.feel.motor_low == 0);
    for (0..ticksOf(arena.bridge.fall_time)) |_| {
        g.update(.{}, area);
        if (area.bridges()[0].landed()) break;
    } else return error.BridgeDidNotLand;
    try std.testing.expect(g.feel.shake > 0 and g.feel.motor_low > 0 and game_harm.cameraKick(&g) != null);
    try std.testing.expectEqual(g.time, g.feel.ground_jolt.?.began);
    var dust: usize = 0;
    for (&g.fx.particles) |*particle| {
        if (particle.life == 0 or particle.kind != .landing_dust) continue;
        try std.testing.expect(distXZ(particle.pos, span.tip) < span.half_width + 0.2);
        try std.testing.expect(!area.groundMap().wet(particle.pos.x, particle.pos.z));
        dust += 1;
    }
    try std.testing.expect(dust > 0);
    const emitted = g.fx.next_particle;
    const impact = g.feel.ground_jolt.?.began;
    advance(&g, ticksOf(quake_during / 4), .{}, area);
    try std.testing.expect(game_harm.cameraKick(&g).?.length() > 0);
    advance(&g, ticksOf(arena.bridge.rebound_time), .{}, area);
    try std.testing.expectEqual(emitted, g.fx.next_particle);
    try std.testing.expectEqual(impact, g.feel.ground_jolt.?.began);
    try std.testing.expect(game_harm.cameraKick(&g) == null and area.bridges()[0].rebound == 0);
}

test "fog doors block sight and combat both ways, seal on entry and clear only for their boss" {
    var map = try map_format.parse(
        \\version: 8
        \\start: -0.85 0 90
        \\at: fog_door 0 0 90 w=1.7 top=2.4 boss=8
        \\at: mother_lantern -12 12 boss=4
        \\at: mother_lantern 8 0 boss=8
        \\at: fog_door 0 7 90 w=1.7 top=2.4 boss=8
    );
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const near = g.pos;
    const far = v(2, 0, 0);
    const before = area.sightRevision();
    try std.testing.expect(!g.vision.canSee(near, far, area));
    try std.testing.expectEqual(@as(f32, 0), area.sight().sightCoverage(far, near));
    try std.testing.expect(!lantern_ai.inView(&g.foes[1], near, area));
    try std.testing.expect(!clearTorso(near, far, area) and !clearTorso(far, near, area));
    try std.testing.expect(area.move(near, far).x < 0 and area.move(far, near).x > 0);
    try std.testing.expect(g.reachable(area).? == .fog_door);
    g.update(.{ .interact = true }, area);
    advance(&g, ticksOf(0.35), .{}, area);
    try std.testing.expect(g.crossing != null and g.pos.x > near.x and g.pos.x < 1);
    try std.testing.expect(!game_harm.vulnerable(&g) and g.reachable(area) == null);
    try std.testing.expect(!area.gates()[0].fog.?.mist.locked);
    advance(&g, ticksOf(0.55), .{}, area);
    try std.testing.expect(g.crossing == null and g.pos.x > 1);
    try std.testing.expect(area.gates()[0].fog.?.mist.locked and area.gates()[1].fog.?.mist.locked);
    g.pos = v(30, 0, 0);
    g.foes[1].state = .idle;
    try std.testing.expect(g.loadoutLocked());
    g.pos = v(0.85, 0, 0);
    try std.testing.expect(g.reachable(area) == null);
    game_foes.defeat(&g, &g.foes[0], area);
    try std.testing.expect(!area.gates()[0].fog.?.mist.cleared);
    game_foes.defeat(&g, &g.foes[1], area);
    try std.testing.expect(area.gates()[0].fog.?.mist.cleared and area.gates()[1].fog.?.mist.cleared);
    try std.testing.expect(!g.loadoutLocked());
    try std.testing.expect(!before.eql(area.sightRevision()));
    try std.testing.expect(g.vision.canSee(near, far, area));
    try std.testing.expect(clearTorso(near, far, area));
    try std.testing.expectApproxEqAbs(far.x, area.move(near, far).x, 0.001);
    try std.testing.expect(area.fitsAt(v(0, 0, 1.7), arena.actor_radius));
    area.advanceGates(0.5);
    const fading = area.gates()[0].fog.?.mist.opacity;
    try std.testing.expect(fading > 0 and fading < 1);
    area.advanceGates(2);
    try std.testing.expectEqual(@as(f32, 0), area.gates()[0].fog.?.mist.opacity);
    const progress = area.layoutProgress();
    _ = try @import("lighting.zig").Renderer.loadPlayableMap(null, &map, .{ .progress = &progress }, area);
    try std.testing.expect(area.fitsAt(zero, arena.actor_radius));
    try std.testing.expect(g.vision.canSee(near, far, area));
    game_rest.rise(&g, area);
    area.advanceGates(0.5);
    const cleared = area.gates()[0].fog.?.mist;
    try std.testing.expect(!cleared.locked and cleared.cleared and cleared.opacity == 0);
    try std.testing.expect(g.foes[0].hp == 0 and g.foes[1].hp == 0);
    try std.testing.expect(g.reachable(area) == null and g.vision.canSee(near, far, area));
    g.reset(area);
    try std.testing.expect(g.foes[0].hp > 0 and g.foes[1].hp > 0);
    try std.testing.expect(!area.gates()[0].fog.?.mist.cleared and !g.vision.canSee(near, far, area));
}

test "a burning puddle keeps aging without hurting the hero during a fog crossing" {
    var map = try map_format.parse(game_fixture.fog_door);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(0, 0, -0.85);
    g.traveler.hp = 1;
    g.hazards.pool(g.pos, 0, .{});
    g.hazards.burn = hazard_model.burn_interval - tick / 2;
    g.update(.{ .interact = true }, area);
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.pos.z > 1 and g.crossing == null and g.state == .playing);
    try std.testing.expect(g.hazards.puddles.constSlice()[0].age > 0.9 and g.hazards.burn == 0);
}

test "fog protection lets gas and ailments age without hurting the hero" {
    var map = try map_format.parse(game_fixture.fog_door);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(0, 0, -0.85);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.crossing != null);
    g.gas[0] = .{ .pos = g.pos, .remaining = GasCloud.interval + 1 };
    g.traveler.ailments.bleed.start(.{ .per_second = sim_time.ticks_per_second, .duration = 2 });
    g.update(.{}, area);
    try std.testing.expect(g.traveler.ailments.bleed.remaining < 2);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(GasCloud.interval, g.gas[0].remaining);
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.crossing == null and g.fog_grace > 0);
    g.gas[0] = .{ .pos = g.pos, .remaining = GasCloud.interval + 1 };
    const remaining = g.traveler.ailments.bleed.remaining;
    g.update(.{}, area);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(0, g.traveler.ailments.poison.buildup.fraction);
    try std.testing.expect(g.traveler.ailments.bleed.remaining < remaining);
    advance(&g, ticksOf(0.4), .{}, area);
    try std.testing.expect(g.traveler.hp < max_hp);
}

test "fog doors without a boss allow either approach but never walk through another obstacle" {
    var map = try map_format.parse(game_fixture.fog_door);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for ([_]f32{ -1, 1 }) |side| {
        g.pos = v(0, 0, 0.85 * side);
        g.update(.{ .interact = true }, area);
        advance(&g, ticksOf(1), .{}, area);
        try std.testing.expect(g.pos.z * side < -1 and !area.gates()[0].fog.?.mist.locked);
    }
    _ = try map.add(.{ .kind = .crate, .x = 0, .z = 1.24 });
    try area.load(&map);
    g.pos = v(0, 0, -0.85);
    try std.testing.expect(g.reachable(area) == null);
}

test "a fog door is only its veil, sized by its width and height" {
    var map = try map_format.parse("version: 8\nat: fog_door 0 0 w=0.8 top=1.5\nat: fog_door 0 10 w=3 top=4\n");
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for (area.gates(), [_][2]f32{ .{ 0.8, 1.5 }, .{ 3, 4 } }) |gate, size| {
        try std.testing.expectEqual(@as(usize, 0), gate.frame().len);
        try std.testing.expectEqual(@as(usize, 1), gate.solids().len);
        const veil = gate.panel().?;
        try std.testing.expectEqual(size[0], veil.w);
        try std.testing.expectApproxEqAbs(size[1], veil.top - veil.bottom, 0.0001);
    }
    try std.testing.expect(area.fitsAt(v(1.3, 0, 0), arena.actor_radius));
    try std.testing.expect(!area.fitsAt(v(1.3, 0, 10), arena.actor_radius));
}

test "timed unit placements wait for their window and for the hero to leave" {
    var map = try map_format.parse(
        \\version: 7
        \\at: pib 3 0 spawnTime=night
        \\at: slime 4 2
        \\at: bird 3 2 spawnTime=dusk_night
        \\at: rat 3 -2 spawnTime=dawn
    );
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try std.testing.expect(g.foes[0].hp == 0 and g.foes[1].hp > 0);
    try std.testing.expectEqual(@as(?usize, 2), game_foes.openSlot(&g, &g.foes[1], true, area));

    g.advanceTimedUnits(vision.midnight, area);
    try std.testing.expect(g.foes[0].hp == 0 and g.birds.len == 0);
    g.pos.x = -20;
    g.advanceTimedUnits(vision.noon, area);
    try std.testing.expect(g.foes[0].hp == 0 and g.birds.len == 0 and g.rats.len == 0);
    g.advanceTimedUnits(vision.midnight, area);
    try std.testing.expect(g.foes[0].hp > 0 and g.birds.len == 1 and g.rats.len == 0);
    g.foes[0].hp = 0;
    g.advanceTimedUnits(vision.phaseAtHour(6), area);
    g.advanceTimedUnits(vision.midnight, area);
    try std.testing.expect(g.foes[0].hp == 0 and g.birds.len == 1 and g.rats.len == 1);

    g.placeLiveFoe(0, area.spawns()[0], area);
    g.foes[0].climb = .{ .ladder = 0, .t = 0.5, .up = true };
    game_rest.returnFoes(&g, area);
    try std.testing.expect(g.pending_foes.isSet(0) and g.foes[0].hp == 0);
    try std.testing.expect(g.foes[0].climb == null);
}

test "slime poison does little damage up front and lingers until the full dose expires" {
    var g = Game{};
    for ([_]arena.FoeKind{ .slime, .slime_half, .slime_quarter }) |kind| {
        const poison = tuning(kind).poison.?;
        g.traveler.ailments.poison.start(poison);
        g.traveler.hp = max_hp;
        for (0..ticksOf(4)) |_| game_harm.sufferPoison(&g);
        try std.testing.expectEqual(@as(u16, @intFromFloat(4 * poison.per_second)), max_hp - g.traveler.hp);
        for (ticksOf(4)..ticksOf(20)) |_| game_harm.sufferPoison(&g);
        try std.testing.expect(g.poisoned());
        for (ticksOf(20)..ticksOf(poison.duration) + 1) |_| game_harm.sufferPoison(&g);
        const expected: u8 = @intFromFloat(poison.duration * poison.per_second);
        try std.testing.expectEqual(expected, max_hp - g.traveler.hp);
        try std.testing.expect(!g.poisoned());
    }
}

test "environmental poison drains seventy-five health over its full dose" {
    var g = Game{};
    defer g.deinit();
    const before = g.traveler.hp;
    g.traveler.ailments.poison.add(environmental_poison, 1);
    for (0..ticksOf(environmental_poison.duration) + 1) |_| {
        g.time += tick;
        game_harm.sufferPoison(&g);
    }
    try std.testing.expectEqual(@as(u16, 75), before - g.traveler.hp);
    try std.testing.expect(!g.poisoned());
}

test "bloat gas pulses deal immediate damage and fill the poison meter" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    defer g.deinit();
    g.foes[0].hp = 0;
    g.gas[0] = .{ .pos = g.pos, .remaining = GasCloud.lifetime };
    for (0..GasCloud.interval) |_| game_surroundings.advanceGas(&g, area, true);
    try std.testing.expectEqual(@as(u16, max_hp - GasCloud.damage), g.traveler.hp);
    try std.testing.expectEqual(GasCloud.poison_dose, g.traveler.ailments.poison.buildup.fraction);
    try std.testing.expect(!g.poisoned());
    try std.testing.expect(g.flashing() and game_harm.vulnerable(&g));
    for (0..ticksOf(game.hero_flash_visible)) |_| g.fadeReactions(false);
    try std.testing.expect(!g.flashing());
    for (0..4 * GasCloud.interval) |_| game_surroundings.advanceGas(&g, area, true);
    try std.testing.expectEqual(@as(u16, max_hp - 5 * GasCloud.damage), g.traveler.hp);
    try std.testing.expect(g.poisoned());
    g.traveler.ailments.poison.tuning = tuning(.slime).poison.?;
    for (0..GasCloud.interval) |_| game_surroundings.advanceGas(&g, area, true);
    try std.testing.expectEqual(@as(u16, max_hp - 6 * GasCloud.damage), g.traveler.hp);
    try std.testing.expectEqual(tuning(.slime).poison.?, g.traveler.ailments.poison.tuning);
}

test "gas building poison during Last Stand grace causes no damage flash" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game_fixture.loneFoe(.pib, 10, area);
    defer g.deinit();
    g.traveler.last_stand_grace = 1;
    g.gas[0] = .{ .pos = g.pos, .remaining = GasCloud.interval + 1 };
    game_surroundings.advanceGas(&g, area, true);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(GasCloud.poison_dose, g.traveler.ailments.poison.buildup.fraction);
    try std.testing.expect(!g.flashing());
}

test "gas keeps drifting out while the hero lies dead or sits, and harms no one" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |seated| {
        var g = loneSlime(.slime, area);
        defer g.deinit();
        if (seated) game_fixture.seatedAtCrystal(&g) else game_harm.die(&g, area);
        const health = g.traveler.hp;
        const kinds = std.enums.values(GasCloud.Kind);
        const clouds = g.gas[0..kinds.len];
        for (kinds, clouds) |kind, *cloud| cloud.* = .{ .kind = kind, .pos = g.pos, .remaining = kind.duration() };
        g.foes[0].pos = g.pos;
        for (0..GasCloud.interval) |_| g.update(.{}, area);
        for (clouds) |cloud| try std.testing.expectEqual(cloud.kind.duration() - GasCloud.interval, cloud.remaining);
        try std.testing.expectEqual(health, g.traveler.hp);
        try std.testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
        try std.testing.expectEqual(@as(f32, 0), g.traveler.ailments.poison.buildup.fraction);
        try std.testing.expectEqual(@as(f32, 0), g.traveler.ailments.confused.fraction());
    }
}

test "large bubbles rise now and then on murkwater and fungal soup only, clear of their shores" {
    for (std.enums.values(terrain.WaterKind)) |kind| try checkBubbles(kind);
}

fn checkBubbles(kind: terrain.WaterKind) !void {
    var map = world_file.World{ .floor_w = 24, .floor_d = 24, .start = .{ .x = 0, .z = 5 } };
    defer map.deinit();
    terrain.paint(&map, -7, -1, -3, 3, -1);
    terrain.paint(&map, 1, 7, -3, 3, -1);
    var painted = map.cells();
    while (painted.next()) |c| {
        if (map.terrain.levels.at(c) != -1) continue;
        const x, _ = terrain.center(c);
        map.terrain.water.put(c, (if (x < 0) kind else terrain.WaterKind.clear).store(0));
    }
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const ground = area.groundMap();
    var risen: usize = 0;
    for (0..ticksOf(60)) |_| {
        advance(&g, 1, .{}, area);
        for (&g.fx.belches) |*b| {
            if (b.life <= 0 or b.life < b.span - 1.5 * tick) continue;
            risen += 1;
            const surface = game_surroundings.Bubbling.at(ground, b.pos.x, b.pos.z) orelse return error.BubbleOffItsPond;
            try std.testing.expectEqual(fx.Belch.Liquid.of(kind), b.liquid);
            try std.testing.expectApproxEqAbs(arena.floor_y + surface.height, b.pos.y, 0.0001);
            for ([_][2]f32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |o| {
                try std.testing.expect(game_surroundings.Bubbling.at(ground, b.pos.x + o[0] * b.size, b.pos.z + o[1] * b.size) != null);
            }
        }
    }
    try std.testing.expectEqual(fx.Belch.Liquid.of(kind) != null, risen > 0);
}

test "a deep fall throws spray and mist off the water that catches it in every liquid" {
    for (std.enums.values(terrain.WaterKind)) |kind| {
        var map = world_file.World{ .floor_w = 24, .floor_d = 24, .start = .{ .x = 0, .z = 6 } };
        defer map.deinit();
        terrain.paint(&map, -5, 5, -6, 0, 1);
        terrain.paint(&map, -3, 3, -4, 0, 0);
        terrain.paint(&map, -3, 3, 0, 3, -1);
        var painted = map.cells();
        while (painted.next()) |c| {
            const x, const z = terrain.center(c);
            if (@abs(x) < 3 and z > -4 and z < 3) map.terrain.water.put(c, kind.store(map.terrain.levels.at(c) + 1));
        }
        const area = try loadedArena(&map);
        defer area.destroy();
        var g = Game.fresh(area);
        defer g.deinit();
        const pool = arena.floor_y + terrain.waterRise(0);
        var seen = std.EnumSet(fx.Kind).initEmpty();
        for (0..ticksOf(4)) |_| {
            advance(&g, 1, .{}, area);
            for (&g.fx.particles) |*p| {
                if (p.life <= 0) continue;
                seen.insert(p.kind);
                if (p.life < p.max_life - 1.5 * tick) continue;
                try std.testing.expect(@abs(p.pos.x) < 3.3 and p.pos.z > 0 and p.pos.z < terrain.cell);
                try std.testing.expect(p.pos.y >= pool and p.pos.y < pool + 0.3);
            }
        }
        const thrown: std.EnumSet(fx.Kind) = switch (kind) {
            .clear => .initMany(&.{ .splash, .fall_mist }),
            .murkwater => .initMany(&.{ .murk_splash, .murk_gas }),
            .fungal_soup => .initMany(&.{ .soup_splash, .soup_gas }),
            .lava => .initOne(.cinder),
        };
        try std.testing.expect(seen.supersetOf(thrown));
    }
}

test "fog door grace delays murkwater exposure until protection ends" {
    var map = world_file.World{ .start = .{ .x = 0.25, .z = 0.25 } };
    defer map.deinit();
    map.terrain.water.put(terrain.cellAt(0.25, 0.25).?, terrain.WaterKind.murkwater.storeShallow());
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.fog_grace = 2 * tick;
    g.update(.{}, area);
    try std.testing.expectEqual(0, g.traveler.ailments.poison.buildup.fraction);
    g.update(.{}, area);
    try std.testing.expect(g.traveler.ailments.poison.buildup.fraction > 0);
}

test "lava contact hurts before ignition and only burning follows the hero onto land" {
    var map = world_file.World{ .start = .{ .x = 0.25, .z = 0.25 } };
    defer map.deinit();
    map.terrain.water.put(terrain.cellAt(0.25, 0.25).?, terrain.WaterKind.lava.storeShallow());
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const fire = &g.traveler.ailments.burning;
    const start = g.pos;
    g.pos.y = 1;
    for (0..ticksOf(1)) |_| try std.testing.expect(game_harm.sufferAilments(&g, area));
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(0, fire.fraction());
    g.pos = start;
    for (0..ticksOf(1)) |_| try std.testing.expect(game_harm.sufferAilments(&g, area));
    try std.testing.expectEqual(max_hp - @as(u16, @intFromFloat(ailment_model.lava_damage_per_second)), g.traveler.hp);
    try std.testing.expectApproxEqAbs(ailment_model.lava_buildup_per_second, fire.fraction(), 0.001);
    try std.testing.expect(!fire.active() and g.traveler.ailments.poison.fraction() == 0);
    for (0..ticksOf(1)) |_| try std.testing.expect(game_harm.sufferAilments(&g, area));
    try std.testing.expect(fire.active());
    g.pos = v(2, 0, 0);
    const left = g.traveler.hp;
    for (0..ticksOf(1)) |_| try std.testing.expect(game_harm.sufferAilments(&g, area));
    try std.testing.expectEqual(left - @as(u16, @intFromFloat(ailment_model.burning.per_second)), g.traveler.hp);
}

test "wading in fungal soup splashes and leaves the hero unharmed" {
    var map = world_file.World{ .start = .{ .x = 0.25, .z = 0.25 } };
    defer map.deinit();
    map.fill(.water, terrain.WaterKind.fungal_soup.storeShallow());
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const ailments = g.traveler.ailments;
    var splashed = false;
    for (0..ticksOf(0.5)) |_| {
        advance(&g, 1, .{ .move = v(1, 0, 0) }, area);
        splashed = splashed or game_fixture.particles(&g.fx, .soup_splash) > 0;
    }
    try std.testing.expectEqual(terrain.WaterKind.fungal_soup, area.wadingAt(g.pos).?.kind);
    try std.testing.expect(splashed);
    advance(&g, ticksOf(2), .{}, area);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(ailments, g.traveler.ailments);
}

test "walking into shallows splashes and only murkwater builds poison" {
    var map = world_file.World{ .start = .{ .x = -1.7, .z = 0.25 } };
    defer map.deinit();
    var painted = map.cells();
    while (painted.next()) |c| {
        const x, const z = terrain.center(c);
        if (@abs(z) > 1 or @abs(x) >= 1.5) continue;
        map.terrain.water.put(c, (if (x < 0) terrain.WaterKind.clear else terrain.WaterKind.murkwater).storeShallow());
    }
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const east = Input{ .move = v(1, 0, 0) };
    advance(&g, ticksOf(0.15), east, area);
    try std.testing.expectApproxEqAbs(-terrain.shallow_depth, g.pos.y, 0.0001);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.ailments.poison.buildup.fraction);
    try std.testing.expect(game_fixture.particles(&g.fx, .splash) > 0);
    var clear_ripple = false;
    for (&g.fx.ripples) |*r| clear_ripple = clear_ripple or (r.life > 0 and @abs(r.pos.y - arena.floor_y) < 0.01);
    try std.testing.expect(clear_ripple);

    advance(&g, ticksOf(0.4), east, area);
    try std.testing.expectEqual(terrain.WaterKind.murkwater, area.wadingAt(g.pos).?.kind);
    try std.testing.expect(game_fixture.particles(&g.fx, .murk_splash) > 0);
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.traveler.ailments.poison.buildup.fraction >= ailment_model.murkwater_buildup_per_second);
    try std.testing.expect(!g.poisoned());
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    for (&g.fx.particles) |*p| try std.testing.expect(p.life == 0 or p.kind != .murk_splash);

    advance(&g, ticksOf(0.5), east, area);
    try std.testing.expect(g.pos.x > 1.5);
    try std.testing.expectEqual(@as(f32, 0), g.pos.y);
    const dose = g.traveler.ailments.poison.buildup.fraction;
    advance(&g, ticksOf(3), .{}, area);
    try std.testing.expect(g.traveler.ailments.poison.buildup.fraction < dose);
    g.pos = area.grounded(v(0.75, 0, 0.25));
    advance(&g, ticksOf(4), .{}, area);
    try std.testing.expect(g.poisoned());
}
