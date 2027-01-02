const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const rl = @import("raylib");
const wardrobe = @import("wardrobe.zig");
const ailments = @import("ailments.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const play_view = @import("play_view.zig");
const shot_scene = @import("shot_scene.zig");
const capture_image = @import("capture.zig");
const driver = @import("driver.zig");
const hero_action = @import("hero_action.zig");
const lighting = @import("lighting.zig");
const menu = @import("menu.zig");
const play_camera = @import("play_camera.zig");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const sim_time = @import("sim_time.zig");
const foe_model = @import("foe.zig");
const brawler = @import("fungal_brawler.zig");
const warrior = @import("skeleton_warrior.zig");

const V = rl.Vector3;
const v = V.init;

const Looks = wardrobe.Looks;
const cameraFor = play_view.cameraFor;
const capture = shot_scene.capture;
const fixtureSpot = shot_scene.fixtureSpot;
const lookFrom = shot_scene.lookFrom;
const playing = play_view.playing;
const reloadFixture = shot_scene.reloadFixture;
const restage = shot_scene.restage;
const saveScene = shot_scene.saveScene;
const sceneOn = shot_scene.sceneOn;
const sceneTile = shot_scene.sceneTile;
const waitFor = shot_scene.waitFor;

pub fn captureFireImp(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const imp = @import("fire_imp.zig");
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(1.8, 0, 0.48);
    const f = &g.foes[0];
    f.* = .spawn(.fire_imp, v(-1.8, 0, -0.48));
    f.face = calc.dirXZ(f.pos, g.pos);
    g.face = f.face.negate();
    f.windUpMove(imp.Move, .breath);
    f.timer = imp.exhale - 0.72;
    g.time = 1.32;
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "fire-imp-breath.png");
    afflict(&g.traveler.ailments.burning, ailments.burning, 0.85);
    try capture(renderer, font, &g, vision.noon, playing(looks), "fire-imp-burning.png", area);
}

pub fn captureCorruptor(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.corruptor_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const foe = try shot_scene.placeSoloFoe(&g, .corruptor, area);
    const focus = v(0, 1.54, 0);
    const close = lookFrom(focus.add(v(-1.1, 2.4, 7.8)), focus, 4.65);
    g.pos = v(1.4, 0, 2.92);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "corruptor-play.png");
    try saveScene(renderer, &g, close, looks, area, "corruptor-close.png");
    for (0..sim_time.ticksOf(@import("corruptor.zig").pulse.tell)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "corruptor-pulse.png");
    try shot_scene.saveSceneAt(renderer, &g, cameraFor(&g), vision.midnight, 0, looks, area, "corruptor-night.png");
    for (0..sim_time.ticksOf(0.54)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "corruptor-ring.png");
    g.landWeaponHit(0, hero_action.light_strike.hit, @floatFromInt(foe.hp), foe.ownBody(), g.face, .hit, area);
    for (0..sim_time.ticksOf(1.2)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "corruptor-spent.png");
}

fn fungalStride(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena, name: []const u8, height: f32) !void {
    const foe = &g.foes[0];
    const saved = foe.*;
    const hero = g.pos;
    const time = g.time;
    defer {
        foe.* = saved;
        g.pos = hero;
        g.time = time;
    }
    var frames = capture_image.Sheet.init(8, 4, 380, 380);
    defer frames.deinit();
    g.pos = v(-4, 0, 1);
    foe.face = v(0, 0, 1);
    foe.state = .chase;
    foe.pace = 1;
    const focus = v(0, height, 0);
    const camera = lookFrom(focus.add(v(4.55, 2.54, 4.2)), focus, 2 * height + 1.42);
    for (0..8) |i| {
        foe.stride = std.math.tau * calc.number(i) / 8;
        g.time = foe.stride / foe.tune().cadence;
        foe.pos.z = (foe.stride - std.math.pi) * foe.tune().speed / foe.tune().cadence;
        try sceneTile(&frames, i, renderer, g, camera, vision.noon, g.time, looks, area);
    }
    try frames.save(name);
}

fn fungalTurns(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena, name: []const u8, height: f32, field: f32) !void {
    const foe = &g.foes[0];
    const face = foe.face;
    defer foe.face = face;
    var turns = capture_image.Sheet.init(4, 4, 480, 480);
    defer turns.deinit();
    for ([_]V{ v(0, 0, 1), v(1, 0, 0), v(0, 0, -1), v(-1, 0, 0) }, 0..) |way, i| {
        foe.face = way;
        try sceneTile(&turns, i, renderer, g, lookFrom(v(0, 8.4, 6.4), v(0, height, 0), field), vision.noon, 0.4, looks, area);
    }
    try turns.save(name);
}

fn advanceSwallow(g: *sim.Game, foe: *const foe_model.Foe, elapsed: *usize, moment: f32, area: *arena.Arena) !void {
    const blow = foe.attack();
    const hold = foe.holdOf().?;
    advanceTo(g, elapsed, blow.tell + moment * blow.recover, area);
    if (foe.state != .recover or foe.blow != hold.blow or (g.grabber() == foe) != (moment < hold.let_go)) return error.UnexpectedSwallow;
}

pub fn captureDevourer(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const devourer = @import("fungal_devourer.zig");
    var map = try map_bundle.loadBundled(map_bundle.devourer_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    var foe = try shot_scene.placeSoloFoe(&g, .fungal_devourer, area);
    g.traveler.tips.skipPausing();
    g.pos = v(1.6, 0, 2.6);
    g.face = calc.dirXZ(g.pos, foe.pos);
    foe.face = g.face.negate();
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "fungal-devourer-play.png");
    try fungalStride(renderer, &g, looks, area, "fungal-devourer-stride.png", 1.28);
    try shot_scene.saveSceneAt(renderer, &g, cameraFor(&g), vision.midnight, 0, looks, area, "fungal-devourer-night.png");
    const focus = v(0, 1.28, 0);
    const close = lookFrom(focus.add(v(2.5, 2.17, 5.6)), focus, 3.92);
    try fungalTurns(renderer, &g, looks, area, "fungal-devourer-turns.png", focus.y, 4.15);
    foe.face = v(0, 0, 1);
    g.pos = v(-4, 0, 1);
    try saveScene(renderer, &g, close, looks, area, "fungal-devourer-close.png");
    const start = foe.*;
    for (std.enums.values(devourer.Move)) |move| {
        restage(&g, shot_scene.freshScene(area, true));
        g.traveler.tips.skipPausing();
        foe = &g.foes[0];
        foe.* = start;
        const distance: f32 = if (move == .charge) 5.6 else 1.7;
        g.pos = v(0, 0, distance);
        g.face = v(0, 0, -1);
        foe.windUpMove(devourer.Move, move);
        var frames = capture_image.Sheet.init(6, 3, 560, 420);
        defer frames.deinit();
        const camera = lookFrom(v(7, 4.3, 4.8), v(0, 1.3, distance * 0.5), if (move == .charge) 6.7 else 4.7);
        var elapsed: usize = 0;
        const blow = foe.attack();
        for ([_]f32{ 0.33, 0.60, 0.74, 0.92, 1.04, 1.42 }, 0..) |moment, i| {
            advanceTo(&g, &elapsed, moment * blow.tell, area);
            try sceneTile(&frames, i, renderer, &g, camera, vision.noon, g.time, looks, area);
        }
        var name: [64]u8 = undefined;
        try frames.save(try std.fmt.bufPrint(&name, "fungal-devourer-{s}.png", .{@tagName(move)}));
    }
}

pub fn captureSplitMorel(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const morel = @import("split_morel.zig");
    var map = try map_bundle.loadBundled(map_bundle.morel_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const foe = try shot_scene.placeSoloFoe(&g, .split_morel, area);
    const original = foe.*;
    g.traveler.tips.skipPausing();
    const Stand = struct {
        const at = v(1.6, 0, 2.6);
    };
    const restart = struct {
        fn at(game: *sim.Game, start: *const foe_model.Foe, face: V) void {
            const f = &game.foes[0];
            f.* = start.*;
            f.face = face;
            game.pos = Stand.at;
            game.face = calc.dirXZ(Stand.at, f.pos);
        }
    }.at;
    restart(&g, &original, calc.dirXZ(original.pos, Stand.at));
    try fungalTurns(renderer, &g, looks, area, "split-morel-turns.png", 1.1, 3.65);
    for (0..sim_time.ticksOf(2)) |_| {
        morel.shedSpores(foe, g.time, &g.fx);
        g.fx.update(sim_time.tick, area);
        g.time += sim_time.tick;
    }
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "split-morel-play.png");
    try fungalStride(renderer, &g, looks, area, "split-morel-stride.png", 1.24);
    const focus = v(0, 1.24, 0.2);
    const close = lookFrom(focus.add(v(2.18, 1.82, 5.6)), focus, 3.25);
    restart(&g, &original, v(0, 0, 1));
    g.pos = v(-3.5, 0, 1.2);
    try saveScene(renderer, &g, close, looks, area, "split-morel-close.png");
    g.pos = Stand.at;
    try shot_scene.saveSceneAt(renderer, &g, cameraFor(&g), vision.midnight, 0, looks, area, "split-morel-night.png");
    foe.windUpMove(morel.Move, .screech);
    foe.setWindupProgress(0.95);
    try saveScene(renderer, &g, close, looks, area, "split-morel-inhale.png");
    foe.setWindupProgress(1);
    for (0..sim_time.ticksOf(0.7 * morel.Wail.flight)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "split-morel-screech.png");
    g.pos = v(-3.5, 0, 1.2);
    try saveScene(renderer, &g, close, looks, area, "split-morel-screech-close.png");
    restart(&g, &original, calc.dirXZ(original.pos, Stand.at));
    foe.windUpMove(morel.Move, .sprout);
    foe.setWindupProgress(1);
    for (0..sim_time.ticksOf(2.4)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "split-morel-shrooms.png");
    restart(&g, &original, v(0, 0, 1));
    g.fungi = .{};
    g.pos = Stand.at;
    foe.windUpMove(morel.Move, .puffs);
    foe.setWindupProgress(1);
    for (0..sim_time.ticksOf(1.5)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "split-morel-seeds.png");
    try shot_scene.saveSceneAt(renderer, &g, cameraFor(&g), vision.midnight, 0, looks, area, "split-morel-seeds-night.png");
    const seed = farthest: {
        var best = g.fungi.puffs.constSlice()[0];
        for (g.fungi.puffs.constSlice()) |puff| {
            if (calc.distXZ(puff.pos(), foe.pos) > calc.distXZ(best.pos(), foe.pos)) best = puff;
        }
        break :farthest best;
    };
    var seeds = capture_image.Sheet.init(8, 4, 480, 400);
    defer seeds.deinit();
    for (0..8) |i| {
        g.fungi.puffs.clear();
        var turning = seed;
        turning.age = 1.5 + 0.2 * @as(f32, @floatFromInt(i));
        g.fungi.puffs.appendAssumeCapacity(turning);
        const middle = turning.pos().add(v(0, 0.25, 0));
        try sceneTile(&seeds, i, renderer, &g, lookFrom(middle.add(v(0, 2.2, 3)), middle, 1.3), vision.noon, g.time, looks, area);
    }
    try seeds.save("split-morel-seeds-turning.png");
    restart(&g, &original, v(0, 0, 1));
    g.fungi = .{};
    g.landWeaponHit(0, hero_action.light_strike.hit, @floatFromInt(foe.hp), foe.ownBody(), g.face, .hit, area);
    for (0..sim_time.ticksOf(0.75 * morel.corpse_hold)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, close, looks, area, "split-morel-dead.png");
}

pub fn captureSporelings(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const sporeling = @import("sporeling.zig");
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.time = 0.83;
    g.pos = v(0, 0, 2.7);
    g.foes[0] = .spawn(.pib, v(-1.5, 0, -0.5));
    g.foes[1] = .spawn(.sporeling, v(0, 0, -0.5));
    g.foes[2] = .spawn(.sporeling, v(1.6, 0, -0.5));
    g.foes[2].stride = sporeling.coil + sporeling.hop_flight / 2;
    g.foes[2].hop_height = sporeling.hop_apex;
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "sporeling-play.png");
    g.pos = v(0, 0, 9);
    const target = v(0, 0.66, -0.5);
    try saveScene(renderer, &g, lookFrom(target.add(v(0, 2, 6)), target, 3.3), looks, area, "sporeling-close.png");
    g.pos = v(0, 0, 1);
    g.foes[0].pos.z = -2;
    g.foes[1].pos = v(1.5, 0, -2);
    const elapsed: u16 = comptime sim_time.ticksOf(1.5);
    g.gas[0] = .{ .pos = v(-4.6, 0, 1.4), .remaining = ailments.GasCloud.Kind.poison.duration() - elapsed };
    g.gas[1] = .{ .pos = v(3.6, 0, 1.4), .kind = .spores, .remaining = ailments.GasCloud.Kind.spores.duration() - elapsed };
    g.foes[2].pos = g.gas[1].pos;
    g.foes[2].state = .recover;
    g.foes[2].timer = sporeling.recovery - 0.17;
    g.foes[2].hop_height = 0;
    afflict(&g.traveler.ailments.confused, ailments.confusion, 0.75);
    try capture(renderer, font, &g, vision.noon, playing(looks), "sporeling-clouds.png", area);
    g.gas = @splat(.{});
    g.traveler.ailments = .{};
    g.pos = v(0, 0, 1.5);
    afflict(&g.traveler.ailments.poison, ailments.environmental_poison, 2.0 / 3.0);
    const kinds = std.enums.values(ailments.Indicators.Kind);
    for (kinds, 0..) |kind, i| {
        const x = (@as(f32, @floatFromInt(i)) - @as(f32, @floatFromInt(kinds.len - 1)) / 2) * 2.2;
        const foe = &g.foes[i];
        foe.* = .spawn(if (i % 2 == 0) .pib else .sporeling, v(x, 0, -1.4));
        foe.indicators.show(kind, 2);
        for (0..sim_time.ticksOf(0.3)) |_| foe.indicators.advance();
    }
    try capture(renderer, font, &g, vision.noon, playing(looks), "sporeling-status.png", area);
    g.time += 0.32;
    g.traveler.ailments = .{};
    afflict(&g.traveler.ailments.bleed, foe_model.Centipede.blows.get(.bite).bleed.?, 0.8);
    try capture(renderer, font, &g, vision.noon, playing(looks), "sporeling-bleed.png", area);
    g.traveler.ailments = .{};
    afflict(&g.traveler.ailments.blinded, ailments.blindness, 0.42);
    try capture(renderer, font, &g, vision.noon, playing(looks), "sporeling-blind.png", area);
    g.traveler.ailments = .{};
    g.clearFoes();
    g.pos = v(4, 0, 0);
    const stages = [_]struct { state: foe_model.FoeState, left: f32 }{
        .{ .state = .idle, .left = 0 },
        .{ .state = .windup, .left = sporeling.flight },
        .{ .state = .windup, .left = sporeling.flight / 2 },
        .{ .state = .recover, .left = sporeling.recovery - 0.04 },
        .{ .state = .fallen, .left = sporeling.trip_time - 0.42 },
    };
    var beats = capture_image.Sheet.init(2 * stages.len, stages.len, 320, 320);
    defer beats.deinit();
    for ([_]V{ v(0, 0, 1), v(1, 0, 0) }, 0..) |direction, row| {
        for (stages, 0..) |stage, i| {
            const foe = &g.foes[0];
            foe.* = .spawn(.sporeling, calc.zero);
            foe.face = direction;
            foe.state = stage.state;
            foe.timer = stage.left;
            if (stage.state == .windup) foe.hop_height = sporeling.leapHeight(stage.left);
            const focus = v(0, 0.55 + foe.hop_height, 0);
            const cam = if (row == 0) play_camera.at(focus, 2.25) else lookFrom(focus.add(v(0, 1.6, 6)), focus, 2.25);
            try sceneTile(&beats, row * stages.len + i, renderer, &g, cam, vision.noon, g.time, looks, area);
        }
    }
    try beats.save("sporeling-beats.png");
}

pub fn afflict(ailment: *ailments.TimedAilment, effect: @FieldType(ailments.TimedAilment, "tuning"), left: f32) void {
    ailment.start(effect);
    ailment.remaining *= left;
}

pub fn captureSleepingFoes(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(0, 0, 2.4);
    g.foes[0] = .spawn(.pib, v(-1, 0, 0));
    g.foes[1] = .spawn(.spine_spitter, v(1, 0, 0));
    g.foes[1].face = v(-0.8, 0, 0.6);
    driver.prime(&g, vision.midnight, area);
    for (0..sim_time.ticksOf(1)) |_| g.update(.{}, area);
    try capture(renderer, font, &g, vision.midnight, playing(looks), "sleeping-foes.png", area);
    g.pos = v(8, 0, 8);
    const target = v(0, 0.6, 0);
    const camera = lookFrom(target.add(v(0, 2.3, 5.4)), target, 2.5);
    try saveScene(renderer, &g, camera, looks, area, "sleeping-foes-close.png");
}

pub fn captureWarriorWalk(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const frames = 8;
    const eyes = [_]V{ v(5.6, 0.6, 0.4), v(1.6, 1.4, 5.4) };
    var sheet = capture_image.Sheet.init(2 * eyes.len * frames, frames, 270, 270);
    defer sheet.deinit();
    g.pos = v(8, 0, 8);
    const target = v(0, 1.06 * warrior.size, 0);
    for ([_]@import("foe.zig").FoeState{ .idle, .chase }, 0..) |state, pace| {
        for (eyes, 0..) |eye, view| for (0..frames) |i| {
            g.foes[0] = .spawn(.skeleton_warrior, calc.zero);
            const foe = &g.foes[0];
            foe.state = state;
            foe.idle_weight = 0;
            foe.pace = 1;
            foe.stride = std.math.tau * @as(f32, @floatFromInt(i)) / frames;
            try sceneTile(&sheet, (2 * pace + view) * frames + i, renderer, &g, lookFrom(target.add(eye), target, 2.7 * warrior.size), vision.noon, 0, looks, area);
        };
    }
    try sheet.save("warrior-walk.png");
    g.pos = v(0, 0, 2.7);
    for (0..4) |i| {
        g.foes[i] = .spawn(.skeleton_warrior, v(1.5 * warrior.size * (@as(f32, @floatFromInt(i)) - 1.5), 0, -0.8));
        const foe = &g.foes[i];
        foe.state = .chase;
        foe.idle_weight = 0;
        foe.pace = 1;
        foe.stride = std.math.tau * @as(f32, @floatFromInt(i)) / 4;
    }
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "warrior-walk-play.png");
}

pub fn captureWarriorSlam(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const moments = [_]f32{ 0.15, 0.55, 0.9, 1.04, 1.18, 1.95 };
    const eyes = [_]?V{ null, v(6, 2.2, 1.5) };
    var sheet = capture_image.Sheet.init(eyes.len * moments.len, moments.len, 400, 400);
    defer sheet.deinit();
    try renderer.loadMap(&.{}, area);
    defer reloadFixture(renderer, area);
    for (eyes, 0..) |eye, row| {
        renderer.resetMapEffects();
        var g = shot_scene.freshScene(area, true);
        defer g.deinit();
        g.pos = v(0, 0, 3);
        g.face = v(0, 0, -1);
        const foe = &g.foes[0];
        foe.* = .spawn(.skeleton_warrior, calc.zero);
        foe.shield_hp = 0;
        foe.windUpMove(warrior.Move, .smash);
        const tell = foe.attack().tell;
        var elapsed: usize = 0;
        for (moments, 0..) |moment, i| {
            advanceTo(&g, &elapsed, moment * tell, area);
            const target = v(0, warrior.size, 1.4);
            const camera = if (eye) |from| lookFrom(target.add(from), target, 4.8 * warrior.size) else cameraFor(&g);
            try sceneTile(&sheet, row * moments.len + i, renderer, &g, camera, vision.noon, g.time, looks, area);
        }
    }
    try sheet.save("warrior-slam.png");
}

pub fn captureTall(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(0, 0, 0);
    g.face = v(0, 0, -1);
    g.time = 1.1;
    const Kind = @import("foe_kind.zig").Kind;
    const Model = struct { kind: Kind, walking: bool = false };
    const rows = [_][5]Model{
        .{
            .{ .kind = .skeleton_warrior, .walking = true },
            .{ .kind = .fungal_shambler, .walking = true },
            .{ .kind = .golem, .walking = true },
            .{ .kind = .fungal_oaf, .walking = true },
            .{ .kind = .fungal_ravager, .walking = true },
        },
        .{
            .{ .kind = .quayside_scavenger, .walking = true },
            .{ .kind = .corruptor },
            .{ .kind = .split_morel },
            .{ .kind = .bloat },
            .{ .kind = .fire_imp },
        },
    };
    for ([_][]const u8{ "tall-front.png", "tall-turn.png", "tall-back.png" }, 0..) |name, side| {
        for (rows, 0..) |row, j| for (row, 0..) |model, i| {
            const f = &g.foes[j * row.len + i];
            f.* = .spawn(model.kind, v(3.65 * calc.number(i) - 7.3, 0, if (j == 0) -3.4 else 3.8));
            f.face = calc.heading(1.57 * calc.number(side), 0);
            f.idle_weight = 0;
            f.state = .chase;
            f.initMotion(area);
        };
        try saveScene(renderer, &g, cameraFor(&g), looks, area, name);
    }
    for (rows, 0..) |row, j| for (row, 0..) |model, i| {
        const f = &g.foes[j * row.len + i];
        f.face = calc.heading(0.35, 0);
        if (model.walking) f.pace = 1;
        f.stride = 1.8;
    };
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "tall-stride.png");
    for ([_][]const u8{ "tall-bosses.png", "tall-bosses-side.png" }, 0..) |name, side| {
        g.clearFoes();
        for ([_]Kind{ .fungal_warden, .mother_lantern, .great_twinned_toad }, 0..) |kind, i| {
            const f = &g.foes[i];
            f.* = .spawn(kind, v(6.6 * calc.number(i) - 6.6, 0, if (i == 1) 3.8 else 0.8));
            f.face = calc.heading(1.15 * calc.number(side), 0);
            f.idle_weight = 0;
            f.state = .chase;
            f.initMotion(area);
        }
        try saveScene(renderer, &g, cameraFor(&g), looks, area, name);
    }
}

pub fn advanceIdleRig(foe: *foe_model.Foe, ticks: usize) void {
    if (foe.lantern_motion) |*m| {
        for (0..ticks) |_| m.follow(foe);
    } else if (foe.fungal_motion) |*m| {
        for (0..ticks) |_| m.follow(foe);
    } else if (foe.bandit_motion) |*m| {
        for (0..ticks) |_| m.follow(foe);
    }
}

pub fn captureFoeIdles(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const distant = v(8, 0, 8);
    const frames = 4;
    const kinds = @import("foe_kind.zig").placeable;
    var sheet = capture_image.Sheet.init(kinds.len * frames, frames, 270, 270);
    defer sheet.deinit();
    for (kinds, 0..) |kind, row| {
        const camera_height: f32, const field: f32 = switch (kind) {
            .pib => .{ 0.80, 2.8 },
            .slime => .{ 0.40, 2.1 },
            .regal_slime => .{ 0.75, 3.3 },
            .bloat => .{ 2.20, 3.9 },
            .sporeling => .{ 0.54, 2.1 },
            .mimic => .{ 0.75, 3.1 },
            .quayside_scavenger => .{ 1.35, 4.6 },
            .corruptor => .{ 1.65, 4.8 },
            .split_morel => .{ 1.23, 3.65 },
            .fungal_devourer => .{ 1.28, 4.2 },
            .fungal_warden => .{ 5.1, 12.2 },
            .fungal_oaf, .fungal_ravager => framed: {
                const scale = brawler.physique(brawler.Breed.of(kind).?).scale;
                break :framed .{ 1.35 * scale, 4 * scale };
            },
            .fire_imp => .{ 0.9, 3.3 },
            .skeleton_warrior => .{ 0.97 * warrior.size, 3.15 * warrior.size },
            .golem => .{ 1.30, 4.2 },
            .fungal_shambler => .{ 1.84, 5.0 },
            .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => framed: {
                const build = @import("bandit.zig").physique(@import("bandit.zig").Breed.of(kind).?);
                break :framed .{ 0.55 * build.top * build.scale, 1.7 * build.top * build.scale };
            },
            .spine_spitter => .{ 0.5, 2.5 },
            .twinned_centipede => .{ 0.60, 5.4 },
            .mother_lantern => .{ 3.0, 9.6 },
            .larva => .{ 0.34, 2.1 },
            .great_twinned_toad => .{ 1.5, 6.6 },
            .slime_half, .slime_quarter => unreachable,
        };
        g.resetEncounter();
        g.fx = .{};
        g.pos = distant;
        g.foes[0] = .spawn(kind, calc.zero);
        const foe = &g.foes[0];
        foe.initMotion(area);
        const target = v(0, camera_height, 0);
        const camera = lookFrom(target.add(v(2.4, 1.65, 5.4).scale(@max(1, field / 5.4))), target, field);
        const times: [frames]f32 = switch (kind) {
            .golem => .{ 0.55, 1.8, 4.26, 5.4 },
            .mother_lantern => .{ 0.15, 1.6, 2.35, 3.60 },
            .bandit_lord => .{ 0.55, 1.6, 3.25, 5.60 },
            .bandit_cutthroat => .{ 0.15, 0.66, 1.25, 1.85 },
            .bandit_crossbowman => .{ 0.55, 1.6, 4.50, 5.75 },
            .slime, .regal_slime => .{ 0.15, 1.12, 1.91, 3.60 },
            .sporeling, .larva, .spine_spitter, .split_morel, .fungal_devourer, .fungal_oaf, .fungal_ravager => .{ 0.55, 1.08, 1.38, 1.85 },
            else => .{ 0.55, 1.6, 3.60, 6.25 },
        };
        var elapsed: usize = 0;
        for (times, 0..) |time, column| {
            const now = sim_time.ticksOf(time);
            advanceIdleRig(foe, now - elapsed);
            elapsed = now;
            g.time = time;
            if (kind == .twinned_centipede and column > 0) {
                const duration: f32 = switch (column) {
                    1 => 0.2,
                    2 => 0.42,
                    else => 0.45,
                };
                g.pos = v(0, 0, 2.9);
                for (0..sim_time.ticksOf(duration)) |_| g.update(.{}, area);
                g.pos = distant;
            } else if (kind == .corruptor) {
                for (0..sim_time.ticksOf(if (column == 0) 0.1 else 0.56)) |_| g.update(.{}, area);
            } else if (kind == .mimic and column > 0) {
                foe.windUpMove(@import("mimic.zig").Move, .reveal);
                foe.setWindupProgress(if (column == 1) 0.5 else 1);
            } else if ((kind == .spine_spitter or kind == .bloat) and column >= 2) {
                foe.state = .chase;
                foe.idle_weight = if (column == 2) 0.5 else 0;
            }
            try sceneTile(&sheet, row * frames + column, renderer, &g, camera, if (kind == .regal_slime) vision.midnight else vision.noon, g.time, looks, area);
        }
    }
    try sheet.save("foe-idles.png");
}

pub fn captureMimics(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const mimic = @import("mimic.zig");
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(0, 0, 2.6);
    g.face = v(0, 0, -1);
    for ([_]?mimic.Move{ null, .reveal, .lash, .bite }, 0..) |move, i| {
        const foe = &g.foes[i];
        foe.* = .spawn(.mimic, v(2.5 * @as(f32, @floatFromInt(i)) - 3.75, 0, -0.6));
        foe.mimic_seed = i;
        foe.face = arena.facingOf(15);
        if (move) |attack| {
            foe.windUpMove(mimic.Move, attack);
            foe.setWindupProgress(if (attack == .bite) mimic.commit else 1);
        }
    }
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "mimic-play.png");
    const target = g.foes[1].pos.add(v(0, 0.75, 0.3));
    try saveScene(renderer, &g, lookFrom(target.add(v(0.5, 1.6, 6)), target, 2.35), looks, area, "mimic-close.png");
}

pub fn captureScavengers(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const scavenger = @import("quayside_scavenger.zig");
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const turns = [_]f32{ 0, 90, 180, 270 };
    for (turns, 0..) |degrees, i| {
        const foe = &g.foes[i];
        foe.* = .spawn(.quayside_scavenger, v(3.1 * @as(f32, @floatFromInt(i)) - 4.65, 0, -0.8));
        foe.face = arena.facingOf(degrees);
    }
    g.pos = v(0, 0, 2.6);
    g.face = v(0, 0, -1);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "scavenger-play.png");

    const columns = 6;
    const Beat = struct { move: ?scavenger.Move = null, t: f32 = 0, back: ?f32 = null };
    const beats = [_]Beat{
        .{ .t = 0.4 },                       .{ .t = 3.0 },                       .{ .t = 4.3 },                    .{ .t = 9.8 },                    .{ .move = .peck, .t = 0.6 },     .{ .move = .peck, .t = 1 },
        .{ .move = .swipe_left, .t = 0.55 }, .{ .move = .swipe_left, .t = 0.82 }, .{ .move = .swipe_left, .t = 1 }, .{ .move = .swallow, .t = 0.62 }, .{ .move = .swallow, .t = 0.92 }, .{ .move = .swallow, .t = 1, .back = 0.4 },
    };
    const moments = [_]f32{
        0.01, 0.08, 0.14, 0.19, 0.23, 0.30,
        0.36, 0.38, 0.41, 0.45, 0.50, 0.59,
        0.68, 0.78, 0.82, 0.84, 0.86, 0.88,
    };
    const movement_start = beats.len + moments.len;
    const movement_count = 2 * columns;
    var sheet = capture_image.Sheet.init(movement_start + movement_count, columns, 300, 300);
    defer sheet.deinit();
    const side = lookFrom(v(5.6, 2.6, 1.6), v(0, 1.6, 0.7), 5);
    g.clearFoes();
    for (beats, 0..) |beat, i| {
        g.pos = v(0, 0, 9);
        g.current = .{};
        const foe = &g.foes[0];
        foe.* = .spawn(.quayside_scavenger, calc.zero);
        g.time = beat.t;
        if (beat.move) |move| {
            foe.windUpMove(scavenger.Move, move);
            foe.idle_weight = 0;
            foe.setWindupProgress(beat.t);
            if (beat.back) |back| {
                foe.timer = 0;
                foe.finishWindup();
                foe.setRecoverProgress(back);
            }
        }
        try sceneTile(&sheet, i, renderer, &g, side, vision.noon, g.time, looks, area);
    }
    {
        restage(&g, shot_scene.freshScene(area, true));
        g.traveler.tips.skipPausing();
        g.pos = v(0, 0, 1.6);
        g.face = v(0, 0, -1);
        const bird = &g.foes[0];
        bird.* = .spawn(.quayside_scavenger, calc.zero);
        bird.face = g.face.negate();
        bird.windUpMove(scavenger.Move, .swallow);
        const tossed = lookFrom(v(5.6, 4.1, 1.6), v(0, 2.88, 0.9), 6.8);
        var elapsed: usize = 0;
        for (moments, 0..) |moment, i| {
            try advanceSwallow(&g, bird, &elapsed, moment, area);
            try sceneTile(&sheet, beats.len + i, renderer, &g, tossed, vision.noon, g.time, looks, area);
        }
        restage(&g, shot_scene.freshScene(area, true));
    }
    g.pos = v(0, 0, 9);
    for (0..movement_count) |i| {
        const foe = &g.foes[0];
        foe.* = .spawn(.quayside_scavenger, calc.zero);
        const u = @as(f32, @floatFromInt(i % columns)) / (columns - 1);
        if (i < columns) {
            foe.state = .chase;
            foe.idle_weight = 0;
            foe.pace = 1;
            foe.stride = std.math.pi * 2 * u;
            if (i >= 4) {
                foe.state = .stunned;
                foe.stun = u;
            }
        } else {
            const apex = 1.7;
            var flight = scavenger.Flight{ .from = calc.zero, .to = v(0, 0, 6), .apex = apex, .time = 1.4 };
            foe.idle_weight = 0;
            if (i < columns + 4) {
                flight.age = scavenger.Flight.gather * 0.8 + 0.42 * @as(f32, @floatFromInt(i - columns));
                foe.flight = flight;
                foe.hop_height = 0.3;
                foe.state = .chase;
            } else {
                foe.hp = 0;
                foe.slain = if (i == columns + 4) 0.3 else 1.2;
            }
        }
        const view = if (i >= columns and i < columns + 4) lookFrom(v(3.6, 4.6, 4.4), v(0, 1.4, 0), 4.7) else side;
        try sceneTile(&sheet, movement_start + i, renderer, &g, view, vision.noon, 1, looks, area);
    }
    try sheet.save("scavenger-moves.png");

    g.clearFoes();
    const foe = &g.foes[0];
    foe.* = .spawn(.quayside_scavenger, calc.zero);
    g.time = 0.6;
    try saveScene(renderer, &g, shot_scene.scavengerCloseUp(foe.pos), looks, area, "scavenger-close.png");
    foe.face = arena.facingOf(70);
    try saveScene(renderer, &g, lookFrom(v(3.4, 2.6, 4.4), v(0.5, 2.0, 0.2), 1.9), looks, area, "scavenger-head.png");
}

pub fn captureGolem(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(-4, 0, 3);
    const foe = &g.foes[0];
    foe.* = .spawn(.golem, calc.zero);
    foe.face = v(0, 0, 1);
    foe.blow = foe_model.GolemBlow.slam.index();
    const camera = lookFrom(v(7, 5.1, 12), v(0, 2.55, 1.4), 8.3);
    const progress = [_]f32{ 0, 0.81, 0.953, 1, 0 };
    var strip = capture_image.Sheet.init(progress.len, progress.len, 450, 450);
    defer strip.deinit();
    for (progress, 0..) |t, i| {
        const night = i == progress.len - 1;
        foe.state = if (i == 0 or night) .idle else .windup;
        foe.setWindupProgress(t);
        g.time = t * foe.attack().tell;
        if (i == 3) {
            foe.state = .recover;
            foe.timer = foe.attack().recover;
            _ = @import("golem.zig").slamImpact(foe.*, g.time, &g.fx, area);
            for (0..8) |_| g.fx.update(sim_time.tick, area);
        }
        if (night) g.fx = .{};
        try sceneTile(&strip, i, renderer, &g, camera, if (night) vision.midnight else vision.noon, 0, looks, area);
    }
    try strip.save("mud-golem-slam.png");
}

pub fn advanceTo(g: *sim.Game, elapsed: *usize, seconds: f32, area: *arena.Arena) void {
    const at = sim_time.ticksOf(seconds);
    for (elapsed.*..at) |_| g.update(.{}, area);
    elapsed.* = at;
}

pub fn captureGolemDash(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const distance = 3.8;
    g.pos = calc.zero;
    g.foes[0] = .spawn(.golem, v(0, 0, -distance));
    g.foes[0].state = .chase;
    const dash = foe_model.tuning(.golem).dash.?;
    const punch = foe_model.golem_blows.get(.punch);
    const closes = dash.tell + (distance - punch.trigger) / dash.speed;
    const times = [_]f32{ dash.tell * 0.8, dash.tell + 0.14, closes + punch.tell * 0.75, closes + punch.tell + 0.05 };
    var strip = capture_image.Sheet.init(times.len, times.len, 400, 400);
    defer strip.deinit();
    const camera = lookFrom(v(7, 4, 4), v(0, 1.58, -1.65), 5.7);
    var elapsed: usize = 0;
    for (times, 0..) |time, i| {
        advanceTo(&g, &elapsed, time, area);
        try sceneTile(&strip, i, renderer, &g, camera, vision.noon, g.time, looks, area);
    }
    try strip.save("mud-golem-dash.png");
}

pub fn captureCentipede(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = try map_bundle.loadBundled(map_bundle.centipede_fixture);
    defer yard.deinit();
    try renderer.loadMap(&yard, area);
    defer reloadFixture(renderer, area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const foe = try shot_scene.prepareCentipede(&g, area);
    const Frame = struct {
        time: f32,
        focus: enum { foe, hero, split } = .foe,
        after: enum { none, move, wound, bleed, kill } = .none,
    };
    const frames = [_]Frame{
        .{ .time = 0.3 },
        .{ .time = 0.62 },
        .{ .time = 0.84 },
        .{ .time = 1.05, .after = .move },
        .{ .time = 1.4, .after = .wound },
        .{ .time = 1.75 },
        .{ .time = 2.4, .after = .bleed },
        .{ .time = 2.6, .focus = .hero },
        .{ .time = 2.8, .focus = .hero, .after = .kill },
        .{ .time = 2.95, .focus = .split },
        .{ .time = 3.6, .focus = .split },
        .{ .time = 4.03, .focus = .split },
        .{ .time = 4.55, .focus = .split },
        .{ .time = 5.4, .focus = .split },
        .{ .time = 5.85, .focus = .split },
    };
    var sheet = capture_image.Sheet.init(frames.len, 5, 460, 460);
    defer sheet.deinit();
    var elapsed: usize = 0;
    for (frames, 0..) |frame, i| {
        advanceTo(&g, &elapsed, frame.time, area);
        const body = &foe.centipede_motion.?.body;
        const watched = switch (frame.focus) {
            .foe => foe.pos,
            .hero => g.pos,
            .split => body[0].lerp(body[body.len - 1], 0.5),
        };
        const target = watched.add(v(0, 0.18, 0));
        const camera = lookFrom(target.add(v(4.8, 7.4, 3.1)), target, 6.2);
        try sceneTile(&sheet, i, renderer, &g, camera, vision.noon, g.time, looks, area);
        switch (frame.after) {
            .none => {},
            .move => {
                g.pos = area.grounded(v(4.2, 0, 5.7));
                g.velocity = calc.zero;
            },
            .wound => {
                foe.hp = 1;
                foe.centipede_motion.?.burrow_wait = 0;
            },
            .bleed => {
                g.traveler.ailments.bleed.start(foe_model.Centipede.blows.get(.bite).bleed.?);
            },
            .kill => {
                foe.hp = 0;
                foe.slain = 0;
                foe.fate = 5;
            },
        }
    }
    try sheet.save("twinned-centipede.png");
    try captureCentipedeAttacks(renderer, looks, area);
}

pub fn captureCentipedeAttacks(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const attacks = [_]struct { blow: u8, frames: [6]f32 }{
        .{ .blow = foe_model.Centipede.index(.bite), .frames = .{ 0, 0.36, 0.70, 0.92, 0.99, 1.23 } },
        .{ .blow = foe_model.Centipede.index(.lunge), .frames = .{ 0, 0.38, 0.55, 0.70, 0.86, 1.12 } },
    };
    const columns = attacks[0].frames.len;
    var sheet = capture_image.Sheet.init(attacks.len * columns, columns, 460, 460);
    defer sheet.deinit();
    var detail = capture_image.Sheet.init(attacks.len * columns, columns, 460, 460);
    defer detail.deinit();
    const target = v(0, 0.40, 1.4);
    const close = lookFrom(target.add(v(4.4, 4.6, 4.7)), target, 6.8);
    for (attacks, 0..) |attack, row| {
        var g = sim.Game.fresh(area);
        defer g.deinit();
        const foe = try shot_scene.prepareCentipede(&g, area);
        g.pos = area.grounded(v(1.45, 0, 2.2));
        const camera = cameraFor(&g);
        foe.centipede_motion.?.enter(.surface);
        foe.windUp(attack.blow);
        const tell = foe.attack().tell;
        var elapsed: usize = 0;
        for (attack.frames, 0..) |progress, column| {
            advanceTo(&g, &elapsed, tell * progress, area);
            for ([_]rl.Camera3D{ camera, close }, [_]*capture_image.Sheet{ &sheet, &detail }) |view, output| {
                try sceneTile(output, row * columns + column, renderer, &g, view, vision.noon, g.time, looks, area);
            }
        }
    }
    try sheet.save("twinned-centipede-attacks.png");
    try detail.save("twinned-centipede-attacks-detail.png");
}

pub fn healed(foes: [2]*const foe_model.Foe, _: *const sim.Game) bool {
    for (foes) |f| if (f.hp != f.max_hp) return false;
    return true;
}

pub fn spineLaunched(_: void, g: *const sim.Game) bool {
    return g.spines.len > 0;
}

pub fn spineHit(_: void, g: *const sim.Game) bool {
    return g.traveler.hp < g.traveler.stats.maxHp();
}

pub fn captureSpitter(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(0, 0, 8);
    const foe = &g.foes[0];
    foe.* = .spawn(.spine_spitter, calc.zero);
    foe.state = .chase;
    const camera = lookFrom(v(7.1, 4.8, 6.6), v(0, 0.63, 1.6), 4.5);
    const impact_camera = lookFrom(v(5.7, 4.8, 8.7), v(0, 0.85, 4.85), 4.8);
    const Frame = enum { distant, approaching, close, windup, launch, flight, impact, recover, fallen, crumbling, scattered, fading };
    const frames = std.enums.values(Frame);
    var sheet = capture_image.Sheet.init(frames.len, 4, 420, 420);
    defer sheet.deinit();
    for (frames, 0..) |frame, i| {
        switch (frame) {
            .distant => for (0..220) |_| g.update(.{}, area),
            .approaching => for (0..35) |_| g.update(.{}, area),
            .close => {
                g.pos.z = 5.9;
                for (0..38) |_| g.update(.{}, area);
            },
            .windup => for (0..43) |_| g.update(.{}, area),
            .launch => {
                try shot_scene.waitForTicks(&g, area, 60, {}, spineLaunched, error.MissingSpine);
                for (0..2) |_| g.update(.{}, area);
            },
            .flight => for (0..8) |_| g.update(.{}, area),
            .impact => {
                try shot_scene.waitForTicks(&g, area, 60, {}, spineHit, error.MissingSpineImpact);
                for (0..4) |_| g.update(.{}, area);
            },
            .recover => for (0..50) |_| g.update(.{}, area),
            .fallen => {
                foe.hp = 0;
                foe.slain = 0.16;
                foe.fate = 91;
                g.spines.len = 0;
            },
            .crumbling => foe.slain = 0.47,
            .scattered => foe.slain = 0.86,
            .fading => foe.slain = foe.corpseHold() + foe.corpseFade() * 0.5,
        }
        try sceneTile(&sheet, i, renderer, &g, if (frame == .impact) impact_camera else camera, vision.noon, 0, looks, area);
    }
    try sheet.save("spine-spitter.png");
    g.clearFoes();
    g.fx = .{};
    g.foes[0] = .spawn(.spine_spitter, v(-0.95, 0, 0));
    g.foes[1] = .spawn(.slime, v(0.9, 0, 0));
    const comparison = lookFrom(v(3.6, 3.3, 6), v(0, 0.59, 0), 3.3);
    try saveScene(renderer, &g, comparison, looks, area, "spine-spitter-slime.png");
}

pub fn captureRegalSlime(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(0, 0, 5.2);
    const regal = &g.foes[0];
    regal.* = .spawn(.regal_slime, v(-0.8, 0, 0));
    regal.hp -= 20;
    const ally = &g.foes[1];
    ally.* = .spawn(.slime, v(0.85, 0, 0.2));
    ally.hp -= 20;
    const camera = lookFrom(v(2.7, 2.7, 5.4), v(0, 0.69, 0), 3.3);
    try saveScene(renderer, &g, camera, looks, area, "regal-slime.png");
    try shot_scene.waitForTicks(&g, area, 120, [_]*const foe_model.Foe{ regal, ally }, healed, error.MissingRegalSlimeHeal);
    for (0..14) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "regal-slime-healing.png");
}

pub fn captureRegalWarp(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const Warp = @import("slime.zig").Warp;
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(-1.3, 0, 0.4);
    g.face = v(1, 0, 0);
    const regal = &g.foes[0];
    regal.* = .spawn(.regal_slime, v(1.4, 0, 0.4));
    regal.state = .chase;
    const surfaced = Warp.windup + Warp.under;
    const moments = [_]f32{ 0.05, 0.6, 1.1, 1.3, 1.45, 1.6, surfaced - 0.1, surfaced + 0.2, surfaced + 0.3, surfaced + 0.4, surfaced + 0.55, surfaced + Warp.rise + 0.1 };
    var play = capture_image.Sheet.init(moments.len, 4, 540, 540);
    defer play.deinit();
    var close = capture_image.Sheet.init(moments.len, 4, 450, 450);
    defer close.deinit();
    var ticks: usize = 0;
    for (moments, 0..) |moment, i| {
        advanceTo(&g, &ticks, moment, area);
        try sceneTile(&play, i, renderer, &g, cameraFor(&g), vision.noon, 0, looks, area);
        const target = regal.pos.add(v(0, 0.7, 0));
        try sceneTile(&close, i, renderer, &g, lookFrom(target.add(v(1.6, 3.4, 5)), target, 3.6), vision.noon, 0, looks, area);
    }
    if (calc.dotXZ(g.face, calc.dirXZ(g.pos, regal.pos)) > 0) return error.RegalSlimeStayedInFront;
    try play.save("regal-slime-teleport.png");
    try close.save("regal-slime-teleport-close.png");
}

pub fn captureDeaths(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(-4, 0, 4);
    g.foes[0] = .spawn(.pib, v(-1.6, 0, 0));
    g.foes[1] = .spawn(.golem, v(1.8, 0, -0.5));
    for (g.foes[0..2]) |*foe| {
        foe.face = v(0, 0, 1);
        foe.state = .windup;
        foe.setWindupProgress(0.5);
        foe.hp = 0;
    }
    const camera = lookFrom(v(5, 5.5, 9), v(0, 1, 0), 8);
    const ages = [_]f32{ 0, 0.15, 0.3, 0.5, 0.8, 1.5 };
    var strip = capture_image.Sheet.init(ages.len, 3, 450, 450);
    defer strip.deinit();
    for (ages, 0..) |age, i| {
        for (g.foes[0..2]) |*foe| foe.slain = age;
        try sceneTile(&strip, i, renderer, &g, camera, vision.noon, 0, looks, area);
    }
    try strip.save("foe-deaths.png");
}

pub fn pecking(_: void, g: *const sim.Game) bool {
    if (g.birds.len == 0) return false;
    const pose = g.birds.constSlice()[0].pose(g.time) orelse return false;
    return pose.peck > 0.9;
}

pub fn captureBirds(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var meadow = world.World{};
    defer meadow.deinit();
    _ = try meadow.add(.{ .kind = .bird, .x = -1.4, .z = -3.5, .yaw = -68, .seed = 23 });
    _ = try meadow.add(.{ .kind = .bird, .x = 1.1, .z = -3.9, .yaw = 112, .seed = 9 });
    var g = try sceneOn(renderer, &meadow, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const play = playing(looks);
    try waitFor(&g, area, {}, pecking, error.MissingBirdPeck);
    try capture(renderer, font, &g, vision.early_afternoon, play, "birds-foraging.png", area);
    g.pos.z = -2;
    for (0..59) |_| g.update(.{}, area);
    try capture(renderer, font, &g, vision.early_afternoon, play, "birds-takeoff.png", area);
}

pub fn captureBloat(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var scene = sim.Game.fresh(area);
    defer scene.deinit();
    scene.clearFoes();
    scene.foes[0] = .spawn(.bloat, v(scene.pos.x, 0, scene.pos.z - 1.15));
    scene.foes[1] = .spawn(.bloat, v(scene.pos.x + 3.25, 0, scene.pos.z - 1));
    try capture(renderer, font, &scene, vision.morning, play, "caustic-bloat.png", area);
    scene.foes[0].pos.y = scene.pos.y;
    scene.update(.{ .attack = true, .aim = v(0, 0, -1) }, area);
    for (0..60) |_| {
        if (scene.gas[0].remaining > 0) break;
        scene.update(.{}, area);
    }
    for (0..8) |_| scene.update(.{}, area);
    try capture(renderer, font, &scene, vision.morning, play, "caustic-pop.png", area);
    for (0..310) |_| scene.update(.{}, area);
    if (scene.foes[0].hp != 0 or scene.gas[0].remaining == 0) return error.MissingBloatBurst;
    try capture(renderer, font, &scene, vision.morning, play, "caustic-gas.png", area);
    restage(&scene, sim.Game.fresh(area));
    scene.clearFoes();
    scene.foes[0] = .spawn(.bloat, v(-1.8, 0, scene.pos.z - 0.6));
    scene.foes[1] = .spawn(.bloat, v(1.8, 0, scene.pos.z - 4.55));
    try capture(renderer, font, &scene, vision.midnight, play, "caustic-bloat-night.png", area);
}

pub fn captureHighBloat(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var scene = sim.Game.with(.{ .pos = try fixtureSpot(calc.zero, area) }, area);
    defer scene.deinit();
    scene.clearFoes();
    scene.foes[0] = .spawn(.bloat, scene.pos.add(v(2.1, 2.8, -0.55)));
    scene.update(.{ .toggle_lock = true }, area);
    for (0..20) |_| scene.update(.{}, area);
    if (scene.lockedFoe() != 0 or scene.motion.look_up <= 0) return error.HighBloatLockMissing;
    try capture(renderer, font, &scene, vision.noon, play, "lock-on-high-bloat.png", area);
    const target = scene.pos.add(v(0.9, 2.55, -0.3));
    const detail = lookFrom(target.add(v(3, 3.1, 6)), target, 5.9);
    driver.prime(&scene, vision.noon, area);
    try saveScene(renderer, &scene, detail, play.looks, area, "high-bloat-facing.png");
}
