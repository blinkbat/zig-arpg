const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const play_camera = @import("play_camera.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const larva = @import("larva.zig");
const mother_lantern = @import("mother_lantern.zig");
const stone_art = @import("stone_art.zig");
const figure_pose = @import("figure_pose.zig");
const canvas = @import("canvas.zig");
const art = @import("art.zig");
const ailment_model = @import("ailments.zig");
const imp = @import("fire_imp.zig");
const mimic = @import("mimic.zig");
const warrior = @import("skeleton_warrior.zig");
const fx = @import("fx.zig");
const vision = @import("vision.zig");
const toad = @import("great_twinned_toad.zig");
const f = calc.number;
const Region = @import("scene_view.zig").View;
const effect_layer = @import("effect_layer.zig");
const swipe_trail = @import("swipe_trail.zig");
const effects_art = @import("effects_art.zig");
const foe_model = @import("foe.zig");
const foe_kind = @import("foe_kind.zig");
const sim_time = @import("sim_time.zig");

const V = rl.Vector3;
const v = V.init;
const TerrainFade = vision.TerrainFade;
const particleColor = fx.particleColor;
const rgb = canvas.rgb;
const Actors = art.Actors;
const blob = effect_layer.blob;
const FireMote = effects_art.FireMote;
const EffectLayers = effects_art.EffectLayers;
const foeEdges = swipe_trail.foeEdges;
const foeSwing = swipe_trail.foeSwing;
const splash_rims = effects_art.splash_rims;
const stain_rim = effects_art.stain_rim;
const flameCorners = effects_art.flameCorners;
const drawCoals = effects_art.drawCoals;
const droplet = effect_layer.droplet;
const LastSpit = effects_art.LastSpit;
const swarm_death_fade = effects_art.swarm_death_fade;
const Fly = effects_art.Fly;
const trail_segments = swipe_trail.trail_segments;
const facesEye = effect_layer.facesEye;
const cubeBounds = effects_art.cubeBounds;
const Layer = effect_layer.Layer;
const slam_rim = effects_art.slam_rim;
const coalBounds = effects_art.coalBounds;
const dropletReach = effect_layer.dropletReach;
const blood_color = effects_art.blood_color;
const appendSwoosh = swipe_trail.appendSwoosh;

test "every effect layer's bounds hold the points it paints" {
    var g = game.Game{};
    defer g.deinit();
    g.holdFoes(0);
    g.gas[0] = .{ .remaining = ailment_model.GasCloud.lifetime };
    const camera = play_camera.at(g.pos, 10);
    const area = try arena.testArena();
    defer area.destroy();
    var effects = EffectLayers{};
    defer effects.deinit();
    effects.prepare(&g, camera, area.braziers(), &@as([foe_kind.slots]f32, @splat(1)), area, null, null, .{}, &.{});
    var puffs: usize = 0;
    for (effects.layers.items) |layer| {
        const b = layer.bounds();
        switch (layer.shape) {
            .bubble => unreachable,
            .puff => |puff| {
                puffs += 1;
                for (blob(2, 5, puff.center, puff.radii, puff.turn)) |row| for (row) |p| try std.testing.expect(rl.math.vector3Distance(p, b.center) <= b.radius + 1e-5);
            },
            .vapor, .quad => |points| {
                const up = rl.math.vector3Subtract(points[0], b.center);
                const right = rl.math.vector3Subtract(points[1], b.center);
                for (0..16) |k| {
                    const a = std.math.tau * f(k) / 16;
                    const rim = rl.math.vector3Add(b.center, rl.math.vector3Add(rl.math.vector3Scale(right, @cos(a)), rl.math.vector3Scale(up, @sin(a))));
                    if (layer.shape == .vapor) try std.testing.expect(rl.math.vector3Distance(rim, b.center) <= b.radius + 1e-5);
                }
                for (points) |p| try std.testing.expect(rl.math.vector3Distance(p, b.center) <= b.radius + 1e-5);
            },
        }
    }
    try std.testing.expect(puffs > 0 and effects.layers.items.len > puffs);
}

test "particle highlights cool and fade through the tail of a brief burst" {
    const base = rgb(effects_art.blood_color);
    const start = particleColor(base, 1);
    const mid = particleColor(base, 0.5);
    const tail = particleColor(base, 0.02 / 0.14);
    try std.testing.expect(start.r > mid.r and mid.r > tail.r);
    try std.testing.expect(f(tail.b) / f(tail.r) > f(base.b) / f(base.r));
    try std.testing.expect(start.a == 255 and tail.a > 0 and tail.a < mid.a);
    try std.testing.expectEqual(@as(u8, 0), particleColor(base, 0).a);
}

test "a puff shows only the facets that face the eye, whatever their winding" {
    const points = blob(3, 7, v(1, 2, 3), v(0.3, 0.2, 0.25), 0.4);
    const forward = rl.math.vector3Normalize(v(0.2, -0.8, -0.6));
    const center = v(1, 2, 3);
    var shown: usize = 0;
    for (0..3) |i| for (0..7) |j| {
        const k = (j + 1) % 7;
        const corners = [3]V{ points[i][j], points[i][k], points[i + 1][k] };
        const reversed = [3]V{ corners[0], corners[2], corners[1] };
        try std.testing.expectEqual(facesEye(corners, center, forward), facesEye(reversed, center, forward));
        if (!facesEye(corners, center, forward)) continue;
        shown += 1;
        const centroid = paper.triCenter(corners[0], corners[1], corners[2]);
        try std.testing.expect(rl.math.vector3DotProduct(rl.math.vector3Subtract(centroid, center), forward) < 0.05);
    };
    try std.testing.expect(shown > 0 and shown < 21);
}

test "the fire emitter bound contains each moving mote and its cube" {
    const bowl = arena.brazierOf(.{ .kind = .brazier, .x = 2, .z = -3, .scale = 2 });
    const bounds = FireMote.bounds(bowl);
    for (0..100) |i| for (0..FireMote.count) |j| {
        const mote = FireMote.at(bowl, f(i) / 10, j);
        const box = cubeBounds(mote.point, mote.size);
        try std.testing.expect(rl.math.vector3Distance(bounds.center, box.center) + box.radius <= bounds.radius);
    };
}

test "a fire's smoke bounds enclose every puff throughout its cycle" {
    for ([_]placement.Kind{ .brazier, .standing_torch, .wall_torch, .smoldering_campfire }) |kind| {
        var buffer: [EffectLayers.puffs_per_fire]Layer = undefined;
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
        var puff_count: usize = 0;
        for (0..12) |seed| {
            const bowl = arena.brazierOf(.{ .kind = kind, .x = 1, .z = 2, .scale = 1.8, .lean = 15, .seed = seed });
            const bounds = EffectLayers.smokeBounds(bowl);
            for (0..60) |sample| {
                layers.clearRetainingCapacity();
                EffectLayers.appendSmoke(bowl, f(sample) / 12, 1, v(0, 0, 1), &layers);
                for (layers.items) |layer| {
                    const puff = layer.bounds();
                    try std.testing.expect(rl.math.vector3Distance(puff.center, bounds.center) + puff.radius <= bounds.radius);
                    puff_count += 1;
                }
            }
        }
        try std.testing.expect(puff_count > 0);
    }
}

test "a foe's fast blow leaves the hero's swipe trail behind its striking edge, fading in and out" {
    const area = try arena.testArena();
    defer area.destroy();
    const pos = v(2, 0, 3);
    var pib = foe_model.Foe.spawn(.pib, pos);
    pib.windUp(0);
    try expectSwipeTrail(area, pib, figure_pose.pib_slam_start);
    var hatchling = foe_model.Foe.spawn(.larva, pos);
    hatchling.windUp(0);
    try expectSwipeTrail(area, hatchling, larva.snap_start);
    var frog = foe_model.Foe.spawn(.great_twinned_toad, pos);
    frog.windUp(@import("foe.zig").toadIndex(.slaps));
    try expectSwipeTrail(area, frog, toad.Slap.beats[2].start());
    for (std.enums.values(foe_model.GolemBlow)) |blow| {
        var foe = foe_model.Foe.spawn(.golem, pos);
        foe.windUp(blow.index());
        try expectSwipeTrail(area, foe, foe_model.golemCommit(blow));
    }
    for (std.enums.values(mother_lantern.Move)) |move| {
        if (!move.armed()) continue;
        var foe = foe_model.Foe.spawn(.mother_lantern, pos);
        foe.initMotion(area);
        foe.windUpMove(mother_lantern.Move, move);
        try expectSwipeTrail(area, foe, mother_lantern.fastFrom(move));
    }
}

fn expectSwipeTrail(area: *arena.Arena, attacker: foe_model.Foe, fast_from: f32) !void {
    var foe = attacker;
    var g = game.Game{};
    defer g.deinit();
    g.holdFoes(0);
    const camera = play_camera.at(g.pos, 10);
    var effects = EffectLayers{};
    defer effects.deinit();
    const trail = game.trail_fraction * foe.attack().tell;
    var alphas: [5]u8 = undefined;
    for ([_]f32{ fast_from - 0.01, fast_from + 0.25 * trail / foe.attack().tell, 1, 0.5 * trail, 1.01 * trail }, &alphas, 0..) |at, *alpha, i| {
        if (i < 3) foe.setWindupProgress(at) else {
            foe.state = .recover;
            foe.setRecoverProgress(at / foe.attack().recover);
        }
        g.foes[0] = foe;
        effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, null, null, .{}, &.{});
        alpha.* = 0;
        for (effects.layers.items) |layer| alpha.* = @max(alpha.*, layer.color.a);
        if (i == 2) {
            const edges = foeEdges(foe.swipe().?.family, &foe, null, g.time, area);
            const outer = edges.constSlice()[0][1];
            var touches = false;
            for (effects.layers.items) |layer| touches = touches or rl.math.vector3Distance(layer.shape.quad[1], outer) < 1e-4;
            try std.testing.expect(touches);
        }
        effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(0)), area, null, null, .{}, &.{});
        try std.testing.expectEqual(@as(usize, 0), effects.layers.items.len);
    }
    try std.testing.expect(alphas[0] == 0 and alphas[4] == 0);
    try std.testing.expect(alphas[1] > 0 and alphas[1] < alphas[2] and alphas[3] > 0 and alphas[3] < alphas[2]);
}

test "mimic trails its bite and both lashing arms but leaves the reveal clear" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = foe_model.Foe.spawn(.mimic, v(2, 0, 3));
    foe.windUpMove(mimic.Move, .reveal);
    try std.testing.expect(foe.swipe() == null);
    foe.windUpMove(mimic.Move, .grab);
    try std.testing.expect(foe.swipe() == null);
    for ([_]mimic.Move{ .bite, .lash, .backhand }) |move| {
        foe.windUpMove(mimic.Move, move);
        try expectSwipeTrail(area, foe, mimic.commit);
        const edges = foeEdges(.mimic, &foe, null, 0, area);
        try std.testing.expectEqual(1, edges.len);
    }
}

test "skeleton warrior trails the blade on all three axe swings and keeps the shield push clear" {
    const area = try arena.testArena();
    defer area.destroy();
    for (std.enums.values(warrior.Move)) |move| {
        var foe = foe_model.Foe.spawn(.skeleton_warrior, v(2, 0, 3));
        if (move == .smash) foe.shield_hp = 0;
        foe.windUpMove(warrior.Move, move);
        if (move == .push) {
            try std.testing.expect(foe.swipe() == null);
        } else try expectSwipeTrail(area, foe, move.commit());
    }
}

test "fire imp has a separate trail along the free claw for each cut" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = foe_model.Foe.spawn(.fire_imp, v(2, 0, 3));
    foe.windUpMove(imp.Move, .claw);
    for (imp.strikes) |beat| {
        foe.timer = imp.combo - beat + 0.09;
        try std.testing.expect(foeSwing(&foe) == null);
        foe.timer = imp.combo - beat;
        const swing = foeSwing(&foe).?;
        try std.testing.expectApproxEqAbs(imp.slash_half, swing.into, 0.0001);
        const edges = foeEdges(swing.family, &foe, null, 0, area);
        try std.testing.expectEqual(1, edges.len);
        for (edges.constSlice()[0]) |at| try std.testing.expect(at.z > foe.pos.z + 1.3);
        foe.timer -= 0.115;
        const fading = foeSwing(&foe).?;
        try std.testing.expect(fading.after > 0 and fading.after < fading.trail);
    }
    foe.windUpMove(imp.Move, .breath);
    try std.testing.expect(foeSwing(&foe) == null);
}

test "a recovering pib charge does not leave a chop trail" {
    var foe = foe_model.Foe.spawn(.pib, v(2, 0, 3));
    foe.state = .recover;
    foe.timer = foe.attack().recover;
    try std.testing.expect(foeSwing(&foe) != null);
    foe.dash_recovery = true;
    try std.testing.expect(foeSwing(&foe) == null);
}

test "foe effects retain partially visible slots in draw order and clear them next frame" {
    var g = game.Game{};
    defer g.deinit();
    g.holdFoes(0);
    const area = try arena.testArena();
    defer area.destroy();
    const camera = play_camera.at(g.pos, 10);
    var effects = EffectLayers{};
    defer effects.deinit();
    var visibility: [foe_kind.slots]f32 = @splat(0);
    visibility[foe_kind.slots - 1] = 0.3;
    visibility[2] = 1;
    effects.prepare(&g, camera, &.{}, &visibility, area, null, null, .{}, &.{});
    try std.testing.expectEqualSlices(usize, &.{ 2, foe_kind.slots - 1 }, effects.visible_foes.constSlice());
    effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(0)), area, null, null, .{}, &.{});
    try std.testing.expectEqual(0, effects.visible_foes.len);
    try std.testing.expect(effects.layers.capacity < game.gas_slots * EffectLayers.wisps);
}

test "gas layers grow past the empty scene budget for visible clouds" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game{};
    defer g.deinit();
    g.vision.revealAll();
    const camera = play_camera.at(g.pos, 10);
    var effects = EffectLayers{};
    defer effects.deinit();
    effects.prepare(&g, camera, &.{}, &.{}, area, null, null, .{}, &.{});
    const count = effects.layers.capacity / EffectLayers.wisps + 1;
    try std.testing.expect(count <= g.gas.len);
    @memset(g.gas[0..count], .{ .remaining = ailment_model.GasCloud.lifetime });
    effects.prepare(&g, camera, &.{}, &.{}, area, null, null, .{}, &.{});
    try std.testing.expectEqual(count * EffectLayers.wisps, effects.layers.items.len);
}

test "fading gas submits only wisps with visible opacity" {
    var g = game.Game{};
    defer g.deinit();
    g.holdFoes(0);
    g.vision.revealAll();
    g.gas[0] = .{ .remaining = ailment_model.GasCloud.lifetime };
    const camera = play_camera.at(g.pos, 10);
    const area = try arena.testArena();
    defer area.destroy();
    var effects = EffectLayers{};
    defer effects.deinit();
    effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, null, null, .{}, &.{});
    try std.testing.expectEqual(EffectLayers.wisps, effects.layers.items.len);
    g.gas[0].remaining = 1;
    effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, null, null, .{}, &.{});
    try std.testing.expect(effects.layers.items.len < EffectLayers.wisps);
    for (effects.layers.items) |layer| try std.testing.expect(layer.color.a > 0);
}

test "effects cull offscreen cinders, drops and fire motes independently of smoke" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    const camera = play_camera.at(v(0, 0, 0), 10);
    const region = Region{ .ortho = .init(rl.math.matrixIdentity()) };
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    var effects = EffectLayers{};
    defer effects.deinit();
    var bowls = [_]arena.Brazier{
        arena.brazierOf(.{ .kind = .frost_bowl, .x = 0, .z = 0 }),
        arena.brazierOf(.{ .kind = .brazier, .x = 0, .z = 0, .unlit = true }),
        arena.brazierOf(.{ .kind = .lantern_post, .x = 0, .z = 0 }),
        arena.brazierOf(.{ .kind = .brazier, .x = 20, .z = 0 }),
    };
    for (&bowls) |*bowl| bowl.pos.y = 0;
    for ([_]f32{ 0, 20 }, [_]usize{ 1, 0 }) |x, count| {
        for ([_]fx.Kind{ .cinder, .blood }, 0..) |kind, i| {
            g.fx.particles[i] = .{ .kind = kind, .pos = v(x, 0, 0), .size = 0.03, .life = 0.5, .max_life = 1 };
        }
        bowls[0].pos.x = x;
        effects.prepare(&g, camera, &bowls, &@as([foe_kind.slots]f32, @splat(1)), area, &region, null, .{}, &.{});
        try std.testing.expectEqual(count, effects.particles.len);
        try std.testing.expectEqual(count, effects.cinders.len);
        try std.testing.expectEqual(count, effects.fire_motes.len);
        try std.testing.expectEqual(0, effects.layers.items.len);
    }
    bowls[3].pos.x = 1.6;
    const embers = arena.brazierOf(.{ .kind = .smoldering_campfire, .x = 0, .z = 0 });
    for ([_]arena.Brazier{ bowls[3], embers }) |fire| {
        effects.prepare(&g, camera, &.{fire}, &@as([foe_kind.slots]f32, @splat(1)), area, &region, null, .{}, &.{});
        try std.testing.expectEqual(0, effects.fire_motes.len);
        try std.testing.expect(effects.layers.items.len > 0);
    }
}

test "offscreen gas skips preparation and the cull bounds contain every wisp" {
    const area = try arena.testArena();
    defer area.destroy();
    const camera = play_camera.at(v(0, 0, 0), 10);
    const region = Region{ .ortho = .init(rl.math.matrixIdentity()) };
    var g = game.Game{};
    defer g.deinit();
    g.holdFoes(0);
    g.vision.revealAll();
    var effects = EffectLayers{};
    defer effects.deinit();
    for (std.enums.values(ailment_model.GasCloud.Kind)) |kind| {
        const ticks = kind.duration();
        for ([_]u16{ ticks, ticks * 7 / 8, ticks / 2, ticks / 4 }, 0..) |remaining, seed| {
            g.gas[0] = .{ .kind = kind, .remaining = remaining, .seed = @intCast(seed), .pos = v(20, 0, 0) };
            const bounds = EffectLayers.gasBounds(g.gas[0].pos, g.gas[0].radius(), kind);
            if (kind != .poison and remaining == ticks) {
                effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, null, null, .{}, &.{});
                try std.testing.expectEqual(@as(usize, 0), effects.layers.items.len);
                continue;
            }
            effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, null, null, .{}, &.{});
            try std.testing.expect(effects.layers.items.len > 0);
            for (effects.layers.items) |layer| {
                const wisp = layer.bounds();
                try std.testing.expect(rl.math.vector3Distance(wisp.center, bounds.center) + wisp.radius <= bounds.radius);
            }
            effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, &region, null, .{}, &.{});
            try std.testing.expectEqual(@as(usize, 0), effects.layers.items.len);
        }
    }
}

test "poison vial gas blooms green and dissipates" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game{};
    defer g.deinit();
    g.holdFoes(0);
    g.vision.revealAll();
    var effects = EffectLayers{};
    defer effects.deinit();
    const camera = play_camera.at(g.pos, 10);
    const cloud = &g.gas[0];
    const lifetime = ailment_model.GasCloud.Kind.vial.duration();
    var opacity: [5]usize = @splat(0);
    for ([_]u16{ lifetime, lifetime - 8, lifetime / 2, 60, 0 }, &opacity) |remaining, *total| {
        cloud.* = .{ .kind = .vial, .remaining = remaining };
        effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, null, null, .{}, &.{});
        for (effects.layers.items) |layer| {
            try std.testing.expect(layer.color.g > layer.color.r and layer.color.g > layer.color.b);
            total.* += layer.color.a;
        }
    }
    try std.testing.expect(opacity[0] == 0 and opacity[4] == 0);
    try std.testing.expect(opacity[1] > 0 and opacity[1] < opacity[2]);
    try std.testing.expect(opacity[3] > 0 and opacity[3] < opacity[2]);
}

test "gas wisps track intermediate sight opacity in both directions" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game{};
    defer g.deinit();
    g.holdFoes(0);
    g.gas[0] = .{ .remaining = ailment_model.GasCloud.lifetime };
    const camera = play_camera.at(g.pos, 10);
    var effects = EffectLayers{};
    defer effects.deinit();
    var mask: TerrainFade = .{};
    defer mask.deinit();
    _ = mask.update(&g.vision, 0, 0);
    var full: [EffectLayers.wisps]u8 = undefined;
    for ([_]u8{ 255, 128, 0, 128, 255 }) |sight| {
        @memset(mask.pixels, .{ .r = 0, .g = 0, .b = 0, .a = sight });
        effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, null, &mask, .{}, &.{});
        if (sight == 0) {
            try std.testing.expectEqual(@as(usize, 0), effects.layers.items.len);
            continue;
        }
        try std.testing.expectEqual(full.len, effects.layers.items.len);
        for (effects.layers.items, &full) |layer, *a| {
            if (sight == 255) a.* = layer.color.a else {
                try std.testing.expect(layer.color.a > 0 and layer.color.a < a.*);
            }
        }
    }
}

test "splash blobs are concave within the supported stain footprint" {
    for (splash_rims) |rim| {
        var area: f32 = 0;
        var concave = false;
        for (rim, 0..) |a, i| {
            const b = rim[(i + 1) % rim.len];
            const c = rim[(i + 2) % rim.len];
            const wedge = calc.crossXZ(a, b);
            try std.testing.expect(wedge > 0 and calc.lengthXZ(a) <= 1.000001);
            area += wedge * 0.5;
            concave = concave or calc.crossXZ(b.subtract(a), c.subtract(b)) < 0;
        }
        try std.testing.expect(concave and area > 2.3);
    }
}

test "the slam's mud imprint has an irregular rim inside the original support with the same area" {
    var original_area: f32 = 0;
    for (stain_rim, 0..) |a, i| original_area += calc.crossXZ(a, stain_rim[(i + 1) % stain_rim.len]);
    var area: f32 = 0;
    var concave: usize = 0;
    for (slam_rim, 0..) |a, i| {
        const b = slam_rim[(i + 1) % slam_rim.len];
        const c = slam_rim[(i + 2) % slam_rim.len];
        const wedge = calc.crossXZ(a, b);
        try std.testing.expect(wedge > 0 and calc.lengthXZ(a) <= 1.000001);
        area += wedge;
        concave += @intFromBool(calc.crossXZ(b.subtract(a), c.subtract(b)) < 0);
    }
    try std.testing.expect(concave > 1);
    try std.testing.expectApproxEqAbs(original_area, area, 0.00001);
}

test "doubling a leaning brazier scales its upright flame about the foot" {
    const small = arena.brazierOf(.{ .kind = .brazier, .x = 2, .z = -3, .lean = 20, .lean_dir = 60, .seed = 87 });
    const large = arena.brazierOf(.{ .kind = .brazier, .x = 2, .z = -3, .lean = 20, .lean_dir = 60, .seed = 87, .scale = 2 });
    const right = v(1, 0, 0);
    const up = v(0, 1, 0);
    for (flameCorners(right, up, small), flameCorners(right, up, large)) |a, b| {
        const expected = paper.along(small.foot, a.subtract(small.foot), 2);
        try std.testing.expect(rl.math.vector3Distance(expected, b) < 0.00001);
    }
}

test "a brazier's coal bounds hold every coal it paints" {
    const bowl = arena.brazierOf(.{ .kind = .brazier, .x = 3, .z = -1, .scale = 1.7, .yaw = 40, .lean = 15, .lean_dir = 45, .lift = 0.5 });
    var list = std.ArrayListUnmanaged(stone_art.StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    try canvas.record(&list, drawCoals, .{ 2.5, &.{bowl}, null });
    try std.testing.expect(list.items.len > 0);
    const b = coalBounds(bowl);
    for (list.items) |vertex| try std.testing.expect(rl.math.vector3Distance(vertex.p, b.center) <= b.radius);
}

test "a droplet is a round, lumpy bead inside its reach, unlike its neighbors and stretched by flight" {
    const center = v(1, 2, 3);
    var spans: [2]f32 = undefined;
    for ([_]V{ v(0, 0, 0), v(0, -6, 0) }, &spans) |velocity, *span| {
        const a = droplet(center, 0.1, velocity, 0.7);
        const b = droplet(center, 0.1, velocity, 2.9);
        var low: f32 = 10;
        var high: f32 = -10;
        var differ = false;
        var wide: f32 = 0;
        for (a, b) |row_a, row_b| for (row_a, row_b) |p, q| {
            try std.testing.expect(rl.math.vector3Distance(p, center) <= dropletReach(0.1, velocity));
            differ = differ or rl.math.vector3Distance(p, q) > 0.005;
            low = @min(low, p.y);
            high = @max(high, p.y);
            wide = @max(wide, calc.distXZ(p, center));
        };
        try std.testing.expect(differ and wide > 0.05);
        span.* = high - low;
    }
    try std.testing.expect(spans[1] > 1.3 * spans[0]);
}

test "the last drops rise from the dying Lantern's mouth and fade on the way down" {
    const face = v(0, 0, 1);
    var pose = mother_lantern.Pose{ .pos = calc.zero, .face = face };
    const held = pose.rigged();
    pose.rig = mother_lantern.posed(.{ .beat = .{ .slain = mother_lantern.last_spit_time } }, held);
    const origin = pose.lastSpitOrigin(held, 1);
    try std.testing.expectEqual(pose.mouth(), origin);
    for (0..LastSpit.count) |i| {
        const start = LastSpit.drop(origin, face, 0, 0, i);
        try std.testing.expectEqual(origin, start.at);
        try std.testing.expect(start.opacity == 0 and start.velocity.y > 0);
        for ([_]f32{ 0.025, 0.52 }) |t| {
            const d = LastSpit.drop(origin, face, 0, t, i);
            try std.testing.expect(d.opacity > 0 and d.opacity < 1 and d.at.z > origin.z);
        }
        const end = LastSpit.drop(origin, face, 0, LastSpit.duration, i);
        try std.testing.expect(end.opacity == 0 and end.velocity.y < 0);
    }
}

test "Toad flies fade on death during both the inhale and the stream while the body stays visible" {
    var map = try map_bundle.loadBundled(map_bundle.toad_fixture);
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const foe = &g.foes[0];
    for ([_]f32{ 0.15, 0.5 }) |progress| {
        foe.* = .fromSpawn(area.spawns()[0]);
        foe.windUpMove(toad.Move, .flies);
        foe.setWindupProgress(progress);
        for ([_]?f32{ null, 0, 0.5 * swarm_death_fade, swarm_death_fade }) |age| {
            if (age != null) foe.hp = 0;
            foe.slain = age;
            var actors = Actors.init(&g, area);
            defer actors.deinit();
            try std.testing.expectEqual(@as(f32, 1), actors.visibility[0]);
            var effects = EffectLayers{};
            defer effects.deinit();
            effects.prepare(&g, play_camera.at(g.pos, 13), &.{}, actors.visibility, area, null, null, .{}, &.{});
            effects.prepareSwarms(&g, &actors, area, null);
            if (age == swarm_death_fade) {
                try std.testing.expect(effects.swarmOf(0) == null);
                continue;
            }
            const swarm = effects.swarmOf(0).?;
            var strongest: f32 = 0;
            for (swarm.flies.constSlice()) |member| strongest = @max(strongest, member.fly.opacity);
            try std.testing.expectApproxEqAbs(@as(f32, if ((age orelse 0) == 0) 1 else 0.5), strongest, 0.001);
        }
    }
}

test "Toad flies fade out when a stun cuts the stream" {
    var map = try map_bundle.loadBundled(map_bundle.toad_fixture);
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const foe = &g.foes[0];
    foe.* = .fromSpawn(area.spawns()[0]);
    foe.windUpMove(toad.Move, .flies);
    foe.setWindupProgress(0.5);
    foe.staggerFromHit(foe.max_hp);
    try std.testing.expect(foe.state == .stagger);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), foe.swarm_cut.?.t, 0.001);
    foe.* = .fromSpawn(area.spawns()[0]);
    foe.windUpMove(toad.Move, .flies);
    foe.setWindupProgress(0.5);
    foe.daze(std.math.inf(f32));
    try std.testing.expect(foe.state == .stunned);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), foe.swarm_cut.?.t, 0.001);
    for ([_]f32{ 0, 0.5 * swarm_death_fade, swarm_death_fade }) |age| {
        foe.swarm_cut = .{ .t = 0.5 };
        foe.ageCuts(age);
        var actors = Actors.init(&g, area);
        defer actors.deinit();
        var effects = EffectLayers{};
        defer effects.deinit();
        effects.prepare(&g, play_camera.at(g.pos, 13), &.{}, actors.visibility, area, null, null, .{}, &.{});
        effects.prepareSwarms(&g, &actors, area, null);
        if (age == swarm_death_fade) {
            try std.testing.expect(foe.swarm_cut == null and effects.swarmOf(0) == null);
            continue;
        }
        const swarm = effects.swarmOf(0).?;
        var strongest: f32 = 0;
        for (swarm.flies.constSlice()) |member| strongest = @max(strongest, member.fly.opacity);
        try std.testing.expectApproxEqAbs(@as(f32, if (age == 0) 1 else 0.5), strongest, 0.001);
    }
}

test "Toad idle flies drift slowly relative to the body and follow its movement" {
    const pose = toad.Pose{ .pos = calc.zero, .face = v(0, 0, 1), .action = .{} };
    var moved = pose;
    moved.pos = v(5, 1, -2);
    for (0..Fly.hovering) |i| {
        for (0..120) |step| {
            const t = f(step) * 0.1;
            const at = Fly.hover(&pose, i, t);
            try std.testing.expect(at.distance(Fly.hover(&pose, i, t + 0.1)) < 0.24);
            try std.testing.expect(at.add(moved.pos).distance(Fly.hover(&moved, i, t)) < 0.001);
        }
    }
}

test "Toad flies darken near the ground without changing the damage fade" {
    const low = Fly.wingColor(0, 0.7);
    const high = Fly.wingColor(1, 0.7);
    try std.testing.expect(low.r < high.r and low.g < high.g and low.b < high.b);
    try std.testing.expect(low.a == high.a and Fly.wingColor(1, 0).a == 0);
}

test "Toad mixes small, medium and large flies from both mouths along the stream" {
    for (0..Fly.flying / 10) |group| {
        for (0..2) |mouth| {
            var sizes = [_]usize{ 0, 0, 0 };
            for (0..5) |j| {
                const size = Fly.bodySize(Fly.waiting + group * 10 + 2 * j + mouth);
                const band: usize = if (size < 0.1) 0 else if (size < 0.17) 1 else 2;
                sizes[band] += 1;
            }
            try std.testing.expectEqual([_]usize{ 2, 2, 1 }, sizes);
        }
    }
}

test "Toad flies fill the height, both edges and the middle of the stream" {
    for (0..120) |step| {
        var left: f32 = 0;
        var right: f32 = 0;
        var middle: usize = 0;
        var low: f32 = 3;
        var high: f32 = 0;
        const time = f(step) * 0.02;
        for (Fly.waiting..Fly.waiting + Fly.flying) |i| {
            const x = Fly.spread(i, time);
            const y = Fly.height(i, time, 0.7, x);
            try std.testing.expect(y > 0.2 and y < 3);
            low = @min(low, y);
            high = @max(high, y);
            try std.testing.expect(@abs(x) < 1);
            if (@abs(x) < 0.25) middle += 1;
            left = @min(left, x);
            right = @max(right, x);
        }
        try std.testing.expect(left < -0.84 and right > 0.84 and middle > 3);
        try std.testing.expect(low < 0.48 and high > 2.65);
    }
}

test "only visible swelling water bubbles submit a translucent dome" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    g.vision.reveal(g.pos, area);
    const near = g.pos.add(v(g.vision.reach * 0.8, 0, 0));
    g.fx.belch(near, .murkwater);
    g.fx.belch(g.pos.add(v(g.vision.reach + 1, 0, 0)), .murkwater);
    const camera = play_camera.at(g.pos, play_camera.height);
    var effects = EffectLayers{};
    defer effects.deinit();
    effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, null, null, .{}, &.{});
    try std.testing.expectEqual(@as(usize, 0), effects.layers.items.len);

    g.fx.update(0.25, area);
    effects.prepare(&g, camera, &.{}, &@as([foe_kind.slots]f32, @splat(1)), area, null, null, .{}, &.{});
    const layers = effects.layers.items;
    try std.testing.expectEqual(@as(usize, 1), layers.len);
    try std.testing.expectEqual(near, layers[0].shape.bubble.dome.center);
    try std.testing.expect(layers[0].color.a > 0 and layers[0].color.a < 255);
}

test "combat particles fade at their own position and disappear beyond sight" {
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&.{});
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    const near = g.pos.add(v(0, 0.4, -0.8 * g.vision.reach));
    const far = g.pos.add(v(0, 0.4, -g.vision.reach - 1));
    g.vision.reveal(g.pos, area);
    g.fx.particles[0] = .{ .kind = .blood, .pos = near, .life = 0.5, .size = 0.1 };
    g.fx.particles[1] = .{ .kind = .spark, .pos = far, .life = 0.5 };
    var effects = EffectLayers{};
    defer effects.deinit();
    effects.prepare(&g, play_camera.at(g.pos, 13), &.{}, &@as([foe_kind.slots]f32, @splat(0)), area, null, null, .{}, &.{});
    const visible = effects.particles.constSlice();
    try std.testing.expectEqual(@as(usize, 1), visible.len);
    try std.testing.expectEqual(@as(usize, 0), visible[0].index);
    const full = particleColor(rgb(blood_color), g.fx.particles[0].visualLife(area)).a;
    try std.testing.expect(visible[0].color.a > 0 and visible[0].color.a < full);
    try std.testing.expectEqual(near, visible[0].bounds.center);
    try std.testing.expect(visible[0].bounds.radius >= visible[0].radius and visible[0].radius > 0);
}

test "the swing trail follows actual travel including a lunge stopped by the rim" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |blocked| {
        const edge = area.halfX() - arena.actor_radius;
        var g = game.Game.with(.{ .pos = v(if (blocked) edge - 0.30 else 0, 0, 0), .face = v(1, 0, 0) }, area);
        defer g.deinit();
        g.clearFoes();
        var samples: [64]V = undefined;
        samples[0] = g.pos;
        var i: usize = 0;
        while (i == 0 or g.actionProgress() < 0.57) {
            g.update(.{ .heavy = i == 0, .aim = g.face }, area);
            i += 1;
            samples[i] = g.pos;
        }
        if (blocked) try std.testing.expectApproxEqAbs(edge, g.pos.x, 1e-4);
        const t = g.actionProgress() - game.trail_fraction;
        const tick_sample = @as(f32, @floatFromInt(i)) - game.trail_fraction * g.current.duration / sim_time.tick;
        const index: usize = @intFromFloat(tick_sample);
        const expected = rl.math.vector3Lerp(samples[index], samples[index + 1], tick_sample - @floor(tick_sample));
        try std.testing.expect(calc.distXZ(g.pos, expected) > 0.10);
        const blade = figure_pose.heroStroke(&g, t);
        var body = figure_pose.heroBody(&g, t, blade);
        var buffer: [trail_segments]Layer = undefined;
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
        appendSwoosh(&g, g.face, &layers, .preview);
        try std.testing.expect(rl.math.vector3Distance(body.pt(blade.localEdge(1)), layers.items[trail_segments - 1].shape.quad[2]) < 1e-4);
        layers.clearRetainingCapacity();
        appendSwoosh(&g, g.face, &layers, .world);
        body.pos = expected;
        try std.testing.expect(rl.math.vector3Distance(body.pt(blade.localEdge(1)), layers.items[trail_segments - 1].shape.quad[2]) < 1e-4);
    }
}
