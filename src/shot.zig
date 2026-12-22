const std = @import("std");
const calc = @import("calc.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const play_camera = @import("play_camera.zig");
const lighting = @import("lighting.zig");
const menu = @import("menu.zig");
const hud = @import("hud.zig");
const retro = @import("retro.zig");
const hero_action = @import("hero_action.zig");
const loot_model = @import("loot.zig");
const rest_model = @import("rest.zig");
const vision = @import("vision.zig");
const ailments = @import("ailments.zig");
const capture_image = @import("capture.zig");
const world = @import("world.zig");
const warp_view = @import("warp_view.zig");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const editor_view = @import("editor_view.zig");
const editor_panel = @import("editor_panel.zig");
const editor_look = @import("editor_look.zig");
const wardrobe = @import("wardrobe.zig");
const shot_scene = @import("shot_scene.zig");
const shot_check = @import("shot_check.zig");
const shot_ground = @import("shot_ground.zig");
const render_target = @import("render_target.zig");
const driver = @import("driver.zig");
const play_view = @import("play_view.zig");
const generation = @import("generation.zig");
const great_twinned_toad = @import("great_twinned_toad.zig");
const mother_lantern = @import("mother_lantern.zig");
const dialog_view = @import("dialog_view.zig");
const pick = @import("pick.zig");
const fx = @import("fx.zig");
const Travel = @import("cave_travel.zig").Travel;
const Contact = @import("foe.zig").Contact;

const Viewer = @import("hero_view.zig").Viewer;
const checkFinish = shot_check.checkFinish;
const SceneProbe = shot_check.SceneProbe;
const checkReflection = shot_check.checkReflection;
const waitFor = shot_scene.waitFor;
const fixtureSpot = shot_scene.fixtureSpot;
const step = shot_scene.step;
const restage = shot_scene.restage;
const capture = shot_scene.capture;
const sceneOn = shot_scene.sceneOn;
const lookFrom = shot_scene.lookFrom;
const reloadFixture = shot_scene.reloadFixture;
const drawScene = shot_scene.drawScene;
const sceneTile = shot_scene.sceneTile;
const saveScene = shot_scene.saveScene;
const Looks = wardrobe.Looks;
const EditorSession = @import("editor_session.zig").Session;
const frame_dt = driver.frame_dt;
const cameraFor = play_view.cameraFor;
const draw = play_view.draw;
const playing = play_view.playing;

const menu_frames = 96;
const menu_margin = 8;
const boss_half_faded = @import("foe.zig").boss_hold + 0.5 * @import("foe.zig").boss_fade;

pub fn checkRender(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    try step(shot_check.checkGroundUpload, .{ renderer, area });
    try step(checkReflection, .{ renderer, area, .murkwater, .pond });
    try step(shot_check.checkLavaTargets, .{ renderer, area });
    try step(shot_check.checkExploration, .{ renderer, area });
    try step(shot_check.checkCoverVeil, .{ renderer, area });
    try step(shot_check.checkLensEffects, .{});
    std.debug.print("Render checks passed\n", .{});
}

pub fn runUI(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    try capture_image.prepare();
    try step(captureBosses, .{ renderer, font, looks, area, false });
    try step(captureProgression, .{ renderer, font, looks, area });
    try step(captureMenus, .{ renderer, font, looks, area });
    try step(captureWarp, .{font});
    try step(captureCombatTips, .{ renderer, font, looks, area });
    try step(captureDialogue, .{ renderer, viewer, font, looks, area });
    try step(captureMapEditor, .{ renderer, viewer, font, looks, area });
}

pub fn run(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    try capture_image.prepare();
    try step(captureLavaCave, .{ renderer, looks, area });
    try step(captureCorruptor, .{ renderer, looks, area });
    try step(captureSporelings, .{ renderer, font, looks, area });
    try step(captureFireImp, .{ renderer, font, looks, area });
    try step(captureSleepingFoes, .{ renderer, font, looks, area });
    try step(capturePlankBridges, .{ renderer, viewer, font, looks, area });
    try step(captureWaterfalls, .{ renderer, looks, area });
    try step(captureMushrooms, .{ renderer, viewer, font, looks, area });
    try step(captureBoulderFractures, .{ renderer, looks, area });
    try step(captureToadWeather, .{ renderer, font, looks, area });
    try step(captureLocationLight, .{ renderer, viewer, font, looks, area });
    try step(captureFogDoor, .{ renderer, viewer, font, looks, area });
    try step(captureMotherLantern, .{ renderer, looks, area });
    try step(captureFogRest, .{ renderer, font, looks, area });
    try step(captureDropLadder, .{ renderer, looks, area });
    try step(captureIronGate, .{ renderer, looks, area });
    try step(captureLarvae, .{ renderer, looks, area });
    try step(captureTwinnedToad, .{ renderer, looks, area });
    try step(captureBosses, .{ renderer, font, looks, area, true });
    try step(captureRockShapes, .{ renderer, looks, area });
    try step(captureLanternFight, .{ renderer, font, looks, area });
    try step(captureFoeIdles, .{ renderer, looks, area });
    try step(captureCrystallineBud, .{ renderer, font, looks, area });
    try step(shot_check.checkInteractableLooks, .{ renderer, area });
    try step(shot_check.checkGroundUpload, .{ renderer, area });
    try step(captureFinish, .{ renderer, viewer, font, looks, area });
    try step(checkReflection, .{ renderer, area, .murkwater, .pond });
    try step(checkReflection, .{ renderer, area, .clear, .puddle });
    try step(checkReflection, .{ renderer, area, .murkwater, .puddle });
    try step(captureWarp, .{font});
    try step(captureCentipede, .{ renderer, looks, area });
    try step(shot_ground.captureSnagShadows, .{ renderer, looks, area });
    try step(shot_ground.captureFoliage, .{ renderer, looks, area });
    try step(shot_ground.captureWeather, .{ renderer, font, looks, area });
    try step(capturePlayerDeath, .{ renderer, font, looks, area });
    try step(captureCrystal, .{ renderer, looks, area });
    try step(captureRest, .{ renderer, font, looks, area });
    try step(captureOpening, .{ renderer, font, looks, area });
    try step(captureAreaBorders, .{ renderer, viewer, font, looks, area });
    try step(captureCombatTips, .{ renderer, font, looks, area });
    try step(captureEquipmentHud, .{ renderer, font, looks, area });
    try step(Viewer.captureSheet, .{ viewer, font, looks });
    try step(Viewer.captureWake, .{ viewer, font, looks });
    try step(captureCaveIn, .{ renderer, viewer, font, looks, area });
    try step(captureDialogue, .{ renderer, viewer, font, looks, area });
    const play = playing(looks);
    try step(shot_check.checkCanopyReflection, .{ renderer, area });
    try step(lighting.checkActorFadeDepth, .{renderer});
    try step(captureShipwreck, .{ renderer, viewer, font, looks, play, area });
    try step(captureBridges, .{ renderer, viewer, font, looks, area });
    try step(captureBow, .{ renderer, font, play, area });
    try step(captureProgression, .{ renderer, font, looks, area });
    try step(captureCaves, .{ renderer, viewer, font, looks, area });
    try step(captureCoordinates, .{ renderer, font, play, area });
    try step(captureMenuMotion, .{ renderer, font, looks, area });
    try step(captureFragmentGrove, .{ renderer, font, looks, area });
    try step(captureChests, .{ renderer, viewer, font, looks, area });
    try step(captureMimics, .{ renderer, looks, area });
    try step(captureHighBloat, .{ renderer, font, play, area });
    try step(captureTreePreview, .{ renderer, looks, area });
    try step(captureBrazier, .{ renderer, looks, area });
    try step(captureTorches, .{ renderer, looks, area });
    try step(captureGolem, .{ renderer, looks, area });
    try step(captureGolemDash, .{ renderer, looks, area });
    try step(captureSpitter, .{ renderer, looks, area });
    try step(captureGroundStains, .{ renderer, looks, area });
    try step(captureRegalSlime, .{ renderer, looks, area });
    try step(captureDeaths, .{ renderer, looks, area });
    try step(captureBirds, .{ renderer, font, looks, area });
    try step(shot_ground.captureTerrain, .{ renderer, font, looks, area });
    try step(captureBloat, .{ renderer, font, play, area });
    try step(shot_check.checkSceneMaterials, .{ renderer, area });
    try step(shot_check.checkExploration, .{ renderer, area });
    try step(shot_check.checkCanopyFog, .{ renderer, area });
    try step(shot_check.checkCanopyOverRuin, .{ renderer, area });
    try step(shot_ground.captureRaisedCasters, .{ renderer, looks, area });
    try step(lighting.checkFoeLayers, .{ renderer, area, (try shot_scene.firstBrazier(area)).pos });
    try step(shot_check.checkCoverVeil, .{ renderer, area });
    try step(shot_check.checkFrozenFrame, .{ renderer, font, area });
    try step(shot_check.checkLensEffects, .{});
    try step(shot_check.checkSlashExposure, .{ renderer, font, area });
    try step(shot_check.smokeMovingShadows, .{ renderer, looks, area });
    try step(captureMenus, .{ renderer, font, looks, area });
    try step(capturePlayScenes, .{ renderer, font, looks, play, area });
    try step(captureEditors, .{ viewer, font, looks });
    try step(captureGenerators, .{ viewer, font, looks });
    try step(captureMapEditor, .{ renderer, viewer, font, looks, area });
    return step(Viewer.captureMotion, .{ viewer, font, looks });
}

fn captureTwinnedToad(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const v = sim.v;
    const Pose = @FieldType(generation.GreatTwinnedToad, "pose");
    const Shot = struct { pose: Pose, hero: sim.V, target: sim.V, view: sim.V, height: f32, phase: f32 };
    const shots = [_]Shot{
        .{ .pose = .rest, .hero = v(-4.7, 0, 3.35), .target = v(-1.02, 1.05, 0.64), .view = v(1, 7, 15), .height = 5.2, .phase = vision.noon },
        .{ .pose = .lash, .hero = v(-0.1, 0, 4.87), .target = v(0, 1.16, 1.62), .view = v(7, 7.2, 14), .height = 5.4, .phase = vision.morning },
        .{ .pose = .crouch, .hero = v(-2.86, 0, 2.79), .target = v(-0.42, 0.96, 0.61), .view = v(4, 5.5, 14), .height = 4.8, .phase = vision.early_afternoon },
        .{ .pose = .jump, .hero = v(1.64, 0, 2.41), .target = v(0, 2.94, 0.65), .view = v(4.5, 6.9, 14), .height = 8, .phase = vision.early_afternoon },
        .{ .pose = .land, .hero = v(-2.68, 0, 2.65), .target = v(0, 0.82, 0.47), .view = v(5.25, 6, 14), .height = 4.86, .phase = vision.noon },
    };
    defer reloadFixture(renderer, area);
    const folder = "great-twinned-toad";
    const prefix = folder ++ "/";
    try capture_image.prepareFolder(folder);
    var sheet = capture_image.Sheet.thumbnails(shots.len - 1);
    defer sheet.deinit();
    for (shots, 0..) |shot, i| {
        var map = world.World{ .start = .{ .x = shot.hero.x, .z = shot.hero.z } };
        defer map.deinit();
        if (shot.pose == .jump) {
            map.floor_d = 80;
            map.floor_w = 80;
        }
        _ = try map.add(.{ .kind = .great_twinned_toad, .x = 0, .z = 0, .seed = 42, .style = .{ .great_twinned_toad = .{ .pose = shot.pose } } });
        for (0..185) |k| {
            const x = 28 * calc.scatter(k + 23) - 14;
            const z = 22 * calc.scatter(k + 245) - 13;
            if (@abs(x) < 5.1 and z > -3.25 and z < 7.6) continue;
            if (shot.pose == .jump and (z < -3.25 and @abs(x - 0.32 * z) < 4.6 or (x < 9 and z < 7.8))) continue;
            const kind: world.Kind = if (z < -6 and k % 5 == 0) .tree else if (k % 9 == 0) .bush else if (k % 12 == 0) .rock else if (k % 4 == 0) .flowers else .grass;
            _ = try map.add(.{ .kind = kind, .x = x, .z = z, .seed = k + 16, .scale = 0.76 + 0.42 * calc.scatter(k + 872) });
        }
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        g.time = 0.6;
        g.placeFoes(area.spawns(), area);
        const toad = &g.foes[0];
        if (shot.pose != .rest) {
            toad.windUp(@import("foe.zig").toadIndex(if (shot.pose == .lash) .lash else .slam));
            if (shot.pose == .lash) toad.lash_aim = .roll(g.luck.random(), g.pos.z);
            toad.setWindupProgress(switch (shot.pose) {
                .crouch => 0.295,
                .jump => 0.76,
                else => 1,
            });
            if (shot.pose == .jump) toad.pos.y += great_twinned_toad.leapHeight(toad.attackProgress());
            if (shot.pose == .land) toad.finishWindup();
        }
        g.face = calc.dirXZ(g.pos, sim.zero);
        switch (shot.pose) {
            .rest => {},
            .lash, .jump => g.motion.guard = 1,
            .crouch => g.current = .{ .action = .heavy, .duration = 1, .timer = 0.65 },
            .land => {
                g.face = v(-0.8, 0, 0.6);
                g.current = .{ .action = .roll, .duration = 1, .timer = 0.59, .roll_heading = g.face };
                @import("toad_ai.zig").impact(toad.pos, toad.attack().reach, &g.fx, area);
                g.fx.update(0.117, area);
            },
        }
        const view = lookFrom(shot.target.add(shot.view), shot.target, shot.height);
        if (shot.pose == .rest or shot.pose == .lash or shot.pose == .jump) {
            var play = cameraFor(&g);
            if (shot.pose == .lash) play = play_camera.at(v(0, 1.05, 2.25), play.fovy);
            if (shot.pose == .jump) play = play_camera.at(v(0, 3.7, 0.9), play.fovy);
            try saveScene(renderer, &g, play, looks, area, switch (shot.pose) {
                .rest => prefix ++ "play.png",
                .lash => prefix ++ "lash-play.png",
                else => prefix ++ "jump-play.png",
            });
        }
        const frame = try shot_scene.captureSceneAt(renderer, &g, view, shot.phase, 0, looks, area);
        defer rl.unloadImage(frame);
        var path: [100]u8 = undefined;
        try capture_image.saveImage(frame, try std.fmt.bufPrint(&path, prefix ++ "{s}.png", .{@tagName(shot.pose)}));
        if (i > 0) sheet.addImage(frame, null, i - 1);
        if (shot.pose == .rest) {
            var hops = capture_image.Sheet.thumbnails(6);
            defer hops.deinit();
            toad.state = .chase;
            toad.face = v(-0.8, 0, 0.6);
            for ([_]f32{ 0.12, 0.29, 0.39, 0.58, 0.75, 0.85 }, 0..) |t, j| {
                toad.stride = t;
                toad.pos = toad.face.scale(1.8 * calc.ease(t, great_twinned_toad.hop_start, great_twinned_toad.hop_end));
                const play = try shot_scene.captureScene(renderer, &g, play_camera.at(v(-1.5, 1, 1), cameraFor(&g).fovy), looks, area);
                defer rl.unloadImage(play);
                hops.addImage(play, null, j);
            }
            try hops.save(prefix ++ "hop-motion.png");
        }
        if (shot.pose == .lash or shot.pose == .jump) {
            const lash = shot.pose == .lash;
            var phases = capture_image.Sheet.thumbnails(6);
            defer phases.deinit();
            var profile = capture_image.Sheet.thumbnails(6);
            defer profile.deinit();
            const beats: [6]f32 = if (lash) .{ 0.62, 0.83, 0.91, 1, 1.22, 1.51 } else .{ 0.29, 0.41, 0.55, 0.82, 1, 1.11 };
            const aim = toad.lash_aim;
            for (beats, 0..) |beat, j| {
                toad.windUp(@import("foe.zig").toadIndex(if (lash) .lash else .slam));
                toad.lash_aim = aim;
                holdBeat(toad, beat);
                if (!lash) {
                    toad.pos.y = great_twinned_toad.leapHeight(toad.attackProgress());
                    toad.pos.z = g.pos.z - 6 * (1 - calc.ease(beat, great_twinned_toad.launch, great_twinned_toad.dive));
                    toad.pos.x = g.pos.x;
                }
                const camera = if (lash) cameraFor(&g) else play_camera.at(toad.pos.add(v(0, 1.12, -0.3)), cameraFor(&g).fovy);
                const play = try shot_scene.captureScene(renderer, &g, camera, looks, area);
                defer rl.unloadImage(play);
                phases.addImage(play, null, j);
                if (!lash) {
                    const hero_pos = g.pos;
                    g.pos = g.pos.add(v(0, 0, 12));
                    defer g.pos = hero_pos;
                    const center = toad.pos.add(v(0, 1, -0.98));
                    const side = try shot_scene.captureScene(renderer, &g, lookFrom(center.add(v(-15, 4.5, 2.6)), center, 6.35), looks, area);
                    defer rl.unloadImage(side);
                    profile.addImage(side, null, j);
                }
            }
            if (!lash) try profile.save(prefix ++ "slam-profile.png");
            try phases.save(if (lash) prefix ++ "lash-motion.png" else prefix ++ "slam-motion.png");
        }
    }
    try sheet.save(prefix ++ "actions.png");
    try captureToadAttacks(renderer, looks, area, prefix);
}

fn holdBeat(foe: *sim.Foe, beat: f32) void {
    foe.setWindupProgress(@min(1, beat));
    if (beat <= 1) return;
    foe.finishWindup();
    foe.setRecoverProgress(beat - 1);
}

fn captureToadAttacks(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, comptime prefix: []const u8) !void {
    var map = try world.loadBundled(world.toad_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.placeFoes(area.spawns(), area);
    const slot = try shot_scene.fixtureSpawn(.great_twinned_toad, area);
    const toad = &g.foes[slot];
    toad.hp = toad.max_hp / 2;
    const Study = struct { move: great_twinned_toad.Move, name: []const u8, frames: []const f32, hero: sim.V };
    for ([_]Study{
        .{ .move = .slaps, .name = "slaps", .frames = &.{ 0.29, 0.37, 0.41, 0.46, 0.58, 0.68, 0.86, 0.98 }, .hero = sim.v(1.18, 0, 2) },
        .{ .move = .lash, .name = "lash-tell", .frames = &.{ 0.095, 0.19, 0.285, 0.43, 0.54, 0.69, 0.78, 0.94 }, .hero = sim.v(1.25, 0, 4) },
        .{ .move = .topple, .name = "topple", .frames = &.{ 0.7, 0.86, 1, 1.18, 1.24, 1.345, 1.405, 1.51, 1.57, 1.7, 1.88, 2 }, .hero = sim.v(1.75, 0, -2.25) },
        .{ .move = .flies, .name = "flies", .frames = &.{ 0.14, 0.24, 0.54, 0.78, 0.84, 0.92, 1.08, 1.65 }, .hero = sim.v(-2, 0, 5.65) },
    }) |study| {
        var sheet = capture_image.Sheet.init(study.frames.len, study.frames.len / 2, 440, 440);
        defer sheet.deinit();
        const backward = study.move == .topple;
        const play_frame: usize = if (backward) 4 else 2;
        const target = sim.v(0, 1.3, if (study.move == .flies) 4.4 else if (study.move == .lash) 1.8 else if (backward) -1 else 0);
        const camera = lookFrom(target.add(sim.v(6, 9, 14)), target, if (study.move == .flies) 11.7 else if (study.move == .lash) 9 else if (backward) 8 else 7);
        g.pos = study.hero;
        g.face = calc.dirXZ(g.pos, sim.zero);
        for (study.frames, 0..) |beat, i| {
            toad.windUp(@import("foe.zig").toadIndex(study.move));
            toad.pos = toad.home;
            if (backward) toad.pos.z -= great_twinned_toad.topple_step * calc.ease(beat, great_twinned_toad.tip_back, 1);
            holdBeat(toad, beat);
            g.time = @min(beat, 1) * toad.attack().tell + @max(beat - 1, 0) * toad.attack().recover;
            var path: [100]u8 = undefined;
            if (i == play_frame) try saveScene(renderer, &g, cameraFor(&g), looks, area, try std.fmt.bufPrint(&path, prefix ++ "{s}-play.png", .{study.name}));
            try sceneTile(&sheet, i, renderer, &g, camera, vision.noon, g.time, looks, area);
        }
        var path: [100]u8 = undefined;
        try sheet.save(try std.fmt.bufPrint(&path, prefix ++ "{s}.png", .{study.name}));
        if (study.move == .flies) {
            var cut = capture_image.Sheet.init(3, 3, 440, 440);
            defer cut.deinit();
            const beat = study.frames[play_frame];
            for ([_]f32{ 0, 0.5, 0.9 }, 0..) |share, i| {
                toad.windUp(@import("foe.zig").toadIndex(.flies));
                toad.pos = toad.home;
                holdBeat(toad, beat);
                g.time = beat * toad.attack().tell;
                toad.daze(std.math.inf(f32));
                toad.ageSwarmCut(share * great_twinned_toad.Swarm.vanish);
                try sceneTile(&cut, i, renderer, &g, camera, vision.noon, g.time, looks, area);
            }
            toad.stun = 0;
            toad.swarm_cut = null;
            try cut.save(prefix ++ "flies-cut.png");
        }
    }
    toad.state = .chase;
    g.pos = sim.v(1.6, 0, 0.88);
    g.face = calc.dirXZ(g.pos, toad.pos);
    const heavy = hero_action.heavy_strike;
    g.current = .{ .action = .heavy, .duration = heavy.time, .timer = heavy.time * (1 - heavy.contact) };
    g.landWeaponHit(slot, heavy.hit, @floatFromInt(heavy.damage), toad.ownBody(), g.face, .heavy_hit, area);
    var impact = capture_image.Sheet.init(4, 2, 440, 440);
    defer impact.deinit();
    const close = lookFrom(sim.v(3, 8, 13), sim.v(0.85, 1.2, 0), 7);
    for ([_]usize{ 3, 6, 14, 51 }, 0..) |ticks, i| {
        for (0..ticks) |_| {
            g.fx.update(sim.tick, area);
            g.time += sim.tick;
            toad.flash = @max(0, toad.flash - sim.tick);
            g.current.timer = @max(0, g.current.timer - sim.tick);
        }
        if (i == 2) try saveScene(renderer, &g, cameraFor(&g), looks, area, prefix ++ "impact-play.png");
        try sceneTile(&impact, i, renderer, &g, close, vision.noon, g.time, looks, area);
    }
    try impact.save(prefix ++ "impact.png");
}

fn captureBosses(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena, sheets: bool) !void {
    defer reloadFixture(renderer, area);
    for ([_]bool{ false, true }) |mother| {
        var map = try world.loadBundled(if (mother) world.lantern_fixture else world.toad_fixture);
        defer map.deinit();
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        const boss = &g.foes[0];
        boss.* = .spawn(if (mother) .mother_lantern else .great_twinned_toad, sim.zero);
        boss.face = sim.v(0, 0, 1);
        if (mother) boss.lantern_motion = .init(boss);
        g.pos = if (mother) sim.v(1.9, 0, 3.4) else sim.v(-2.65, 0, 1.15);
        g.face = calc.dirXZ(g.pos, sim.zero);
        boss.state = .chase;
        const play = playing(looks);
        if (mother) {
            try capture(renderer, font, &g, vision.noon, play, "ljosa-hud.png", area);
            boss.hp = 0;
            boss.slain = 0.9;
            boss.lantern_motion.?.follow(boss);
            g.time = boss.slain.?;
            try capture(renderer, font, &g, vision.noon, play, "ljosa-last-spit.png", area);
        } else {
            try capture(renderer, font, &g, vision.noon, play, "amphis-hud.png", area);
            const heavy = hero_action.heavy_strike;
            g.landWeaponHit(0, heavy.hit, @floatFromInt(heavy.damage), boss.ownBody(), g.face, .heavy_hit, area);
            for (0..sim.ticksOf(0.19)) |_| g.fx.update(sim.tick, area);
            boss.flash = 0;
            try capture(renderer, font, &g, vision.noon, play, "amphis-impact.png", area);
            g.fx = .{};
            g.feel = .{};
        }
        if (!sheets) continue;
        g.pos = if (mother) sim.v(0.85, 0, 5.25) else sim.v(-2.8, 0, 3.3);
        g.face = calc.dirXZ(g.pos, sim.zero);
        boss.state = .idle;
        boss.hp = 0;
        boss.slain = 0;
        const frames = if (mother) [_]f32{ 0, 0.66, 1.21, 1.91, 3.27, 3.8, 4.26, 4.72, 5.25, 5.55, 6.1, boss_half_faded } else [_]f32{ 0, 0.24, 0.58, 0.93, 1.31, 1.71, 1.98, 2.22, 2.44, 2.63, 3.1, boss_half_faded };
        for ([_]bool{ false, true }) |close| {
            var sheet = capture_image.Sheet.init(frames.len, 4, 520, 520);
            defer sheet.deinit();
            const target = sim.v(0, 1, if (mother) 1.32 else 0);
            const camera = if (close) lookFrom(target.add(sim.v(2, 9, 12)), target, if (mother) 8.7 else 7) else cameraFor(&g);
            for (frames, 0..) |age, i| {
                boss.slain = age;
                if (boss.lantern_motion) |*m| m.follow(boss);
                g.time = age;
                try sceneTile(&sheet, i, renderer, &g, camera, vision.noon, age, looks, area);
            }
            try sheet.save(if (mother) (if (close) "mother-lantern-death-close.png" else "mother-lantern-death.png") else (if (close) "toad-death-close.png" else "toad-death.png"));
        }
    }
}

fn captureFogDoor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .start = .{ .x = -0.6, .z = 1.6 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .fog_door, .x = 0, .z = 0, .yaw = -20, .boss = 1, .shape = @import("jitter.zig").defaultShape(.fog_door) });
    _ = try map.add(.{ .kind = .mother_lantern, .x = 3, .z = -8, .boss = 1 });
    var g = try sceneOn(renderer, &map, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.face = calc.dirXZ(g.pos, sim.zero);
    g.vision.reveal(g.pos, area);
    const camera = cameraFor(&g);
    try saveScene(renderer, &g, camera, looks, area, "fog-door.png");
    const target = sim.v(0, 1.35, 0);
    const close = lookFrom(target.add(sim.v(-1, 1.9, 8)), target, 4);
    try saveScene(renderer, &g, close, looks, area, "fog-door-detail.png");
    area.sealDoors(0);
    area.advanceGates(0.5);
    g.time += 0.5;
    try saveScene(renderer, &g, camera, looks, area, "fog-door-sealed.png");
    area.clearDoors(0);
    area.advanceGates(0.6);
    g.time += 0.6;
    g.vision.reveal(g.pos, area);
    try saveScene(renderer, &g, camera, looks, area, "fog-door-clearing.png");

    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, "test_fog_door", renderer, looks, area, false);
    const e = &session.editor;
    e.select(map.placements.items[0].id, false);
    e.focus();
    e.orbit.dist = 9;
    session.panel.tab = .look;
    session.look.selectModel(.fog_door);
    if (!try e.tailor(.fog_mist, looks.fog_mist, .{ .slider = .{ .which = .green, .value = 120 } })) return error.MistLookRefused;
    try e.endGesture();
    try session.shootFixture(renderer, viewer, font, area, "fog-door-look.png");
}

fn captureFogRest(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.intro_map);
    defer map.deinit();
    const fog = map.placements.items[editor.firstOfKind(map.placements.items, .fog_door) orelse return error.MissingFogDoor];
    var nearest: ?world.Placement = null;
    for (map.placements.items) |p| if (p.kind == .crystal) {
        const d = calc.distXZ(sim.v(p.x, 0, p.z), sim.v(fog.x, 0, fog.z));
        if (nearest == null or d < calc.distXZ(sim.v(nearest.?.x, 0, nearest.?.z), sim.v(fog.x, 0, fog.z))) nearest = p;
    };
    const crystal = nearest orelse return error.MissingCrystal;
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    const foot = sim.v(crystal.x, 0, crystal.z);
    var rested = false;
    inline for (0..6) |side| {
        var g = sim.Game.fresh(area);
        defer g.deinit();
        g.weather = .forArea(area, shot_scene.weather_seed);
        g.placeFoes(area.spawns(), area);
        const toward = calc.Rotation.of(@as(f32, side) * std.math.tau / 6).yaw(calc.dirXZ(foot, sim.v(fog.x, 0, fog.z)));
        g.pos = area.grounded(calc.offsetXZ(foot, toward, 1.6));
        g.face = calc.dirXZ(g.pos, foot);
        driver.prime(&g, vision.dusk, area);
        g.update(.{ .interact = true }, area);
        if (g.resting != null) {
            rested = true;
            var ui = playing(looks);
            try openCrystalMenu(&ui, &g, area);
            try waitFor(&g, area, @as(f32, 0), curtainAtMost, error.CrystalFogCurtainNeverLifted);
            const start = g.resting.?.age;
            inline for (.{ 30, 90 }) |seconds| {
                g.resting.?.age = start + seconds;
                try capture(renderer, font, &g, vision.dusk, ui, std.fmt.comptimePrint("crystal-rest-fog-{d}-{d}.png", .{ side, seconds }), area);
            }
        }
    }
    if (!rested) return error.FixtureCrystalUnreachable;
}

fn openCrystalMenu(ui: *menu.State, g: *sim.Game, area: *arena.Arena) !void {
    try waitFor(g, area, ui, menu.State.openCrystal, error.CrystalMenuNeverOpened);
}

fn curtainAtMost(level: f32, g: *const sim.Game) bool {
    return g.restCurtain() <= level;
}

fn leftCloseUp(_: void, g: *const sim.Game) bool {
    return !g.crystalCloseUp();
}

fn bowInHand(_: void, g: *const sim.Game) bool {
    return g.held_main.item == .bow and g.held_main.opacity >= 1;
}

fn quickShotLoosed(_: void, g: *const sim.Game) bool {
    return g.shots.len != 0 or g.current.action != .quick_shot;
}

fn idle(_: void, g: *const sim.Game) bool {
    return g.current.action == .idle;
}

fn glintingOrLoosed(_: void, g: *const sim.Game) bool {
    return g.bowGlint() >= 0.9 or g.current.action != .charged_shot;
}

fn fallenTo(progress: f32, g: *const sim.Game) bool {
    return g.fallProgress() >= progress;
}

fn slashLanded(_: void, g: *const sim.Game) bool {
    return g.current.action != .swing or g.actionProgress() >= hero_action.light_strike.contact;
}

fn captureIronGate(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .start = .{ .x = -1.4, .z = 1.5 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .iron_gate, .x = 0, .z = -1.2, .yaw = 155 });
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.face = calc.dirXZ(g.pos, sim.v(0, 0, -1.2));
    const camera = cameraFor(&g);
    try saveScene(renderer, &g, camera, looks, area, "iron-gate-closed.png");

    const target = sim.v(0, 2.1, -1.2);
    const close = lookFrom(target.add(sim.v(1.5, 1.9, 8)), target, 5.3);
    try saveScene(renderer, &g, close, looks, area, "iron-gate-detail.png");

    area.openGate(0);
    area.advanceGates(arena.Gate.lift_time / 2);
    try saveScene(renderer, &g, camera, looks, area, "iron-gate-lifting.png");
    area.advanceGates(arena.Gate.lift_time / 2);
    try saveScene(renderer, &g, camera, looks, area, "iron-gate-open.png");
}

fn captureDropLadder(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .start = .{ .x = 0.25, .z = 2.5, .yaw = 180 } };
    defer map.deinit();
    arena.terrain.paint(&map, -5, 5, -8, 0, 2);
    _ = try map.add(.{ .kind = .ladder, .x = 0.25, .z = 0.25, .yaw = 180, .raised = true });
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const ladder = area.groundMap().ladders.constSlice()[0];
    const below = g.pos;
    const target = sim.v(ladder.x, 3.4, ladder.z);
    const side = lookFrom(target.add(sim.v(7, 1.5, 6)), target, 7.5);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "ladder-raised-below.png");
    try saveScene(renderer, &g, side, looks, area, "ladder-raised-side.png");
    g.pos = ladder.endpoint(.top);
    g.face = sim.v(-ladder.dx, 0, -ladder.dz);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "ladder-raised-top.png");
    area.dropLadder(0);
    _ = area.advanceLadders(arena.terrain.Ladder.drop_time / 2);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "ladder-dropping.png");
    _ = area.advanceLadders(arena.terrain.Ladder.drop_time / 2);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "ladder-dropped-top.png");
    g.pos = below;
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "ladder-dropped-below.png");
    try saveScene(renderer, &g, side, looks, area, "ladder-dropped-side.png");
}

fn captureLarvae(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.lantern_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(0, 0, 7);
    g.face = sim.v(0, 0, -1);
    g.time = 0.6;
    const ring = [_]sim.V{ sim.v(0, 0, -1.6), sim.v(1.9, 0, -0.6), sim.v(1.7, 0, 1.3), sim.v(0, 0, 1.9), sim.v(-1.8, 0, 1.2), sim.v(-2, 0, -0.7) };
    for (ring, g.foes[0..ring.len], 0..) |offset, *foe, i| {
        foe.* = .spawn(.larva, g.pos.add(offset));
        foe.face = calc.dirXZ(foe.pos, g.pos);
        foe.state = .chase;
        foe.idle_weight = 0;
        foe.pace = 1;
        foe.stride = @as(f32, @floatFromInt(i)) * 1.3;
    }
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "larva-play.png");
    const stages = [_]struct { state: @FieldType(sim.Foe, "state"), at: f32, slain: ?f32 = null }{
        .{ .state = .idle, .at = 0 },    .{ .state = .windup, .at = 0.35 }, .{ .state = .windup, .at = 0.75 },           .{ .state = .windup, .at = 0.92 },
        .{ .state = .recover, .at = 0 }, .{ .state = .stunned, .at = 0 },   .{ .state = .chase, .at = 0, .slain = 0.2 }, .{ .state = .chase, .at = 0, .slain = 1.2 },
    };
    const views = [_]f32{ 0, 0.9, 2.2 };
    var beats = capture_image.Sheet.init(stages.len * views.len, stages.len, 360, 360);
    defer beats.deinit();
    g.clearFoes();
    const at = g.pos.add(sim.v(0, 0, -2.4));
    for (views, 0..) |yaw, row| for (stages, 0..) |stage, column| {
        g.foes[0] = .spawn(.larva, at);
        const foe = &g.foes[0];
        foe.face = arena.facingOf(std.math.radiansToDegrees(yaw));
        foe.state = stage.state;
        foe.slain = stage.slain;
        if (stage.slain != null) foe.hp = 0;
        if (stage.state == .windup) foe.setWindupProgress(stage.at);
        if (stage.state == .recover) foe.setRecoverProgress(stage.at);
        if (stage.state == .stunned) foe.stun = 0.5 * foe.stunThreshold();
        const target = at.add(sim.v(0, 0.35, 0));
        try sceneTile(&beats, row * stages.len + column, renderer, &g, play_camera.at(target, 2.3), vision.noon, g.time, looks, area);
    };
    try beats.save("larva-beats.png");
}

fn captureMotherLantern(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.lantern_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const at = sim.zero;
    g.foes[0] = .spawn(.mother_lantern, at);
    g.pos = sim.v(-1.1, 0, 3.4);
    g.face = calc.dirXZ(g.pos, at);
    g.time = 0.6;
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "mother-lantern-play.png");
    const stands = [_]sim.V{ sim.v(0.6, 0, 5.4), sim.v(5.4, 0, 1.2), sim.v(-0.6, 0, -5.4), sim.v(-5.4, 0, 1.2) };
    var around = capture_image.Sheet.init(stands.len, 2, 800, 800);
    defer around.deinit();
    g.foes[0].face = sim.v(0, 0, 1);
    g.foes[0].lantern_motion = .init(&g.foes[0]);
    for (stands, 0..) |stand, i| {
        g.pos = stand;
        g.face = calc.dirXZ(stand, at);
        for (0..sim.ticksOf(2)) |_| g.advanceFoe(&g.foes[0], area);
        try sceneTile(&around, i, renderer, &g, cameraFor(&g), vision.noon, g.time, looks, area);
    }
    try around.save("mother-lantern-play-around.png");
    g.pos = stands[1];
    g.face = calc.dirXZ(g.pos, at);
    const turner = &g.foes[0];
    turner.* = .spawn(.mother_lantern, at);
    turner.lantern_motion = .init(turner);
    const start = calc.yawOf(turner.face);
    var spun: usize = 0;
    const turn_frames = 8;
    var turning = capture_image.Sheet.init(turn_frames, 4, 640, 640);
    defer turning.deinit();
    const legs_view = lookFrom(at.add(sim.v(3, 9, 7)), at.add(sim.v(0, 0.6, 0)), 7);
    for (0..turn_frames) |i| {
        const ticks = if (i == 0) sim.ticksOf(0.5) else 4;
        for (0..ticks) |_| {
            spun += 1;
            turner.face = calc.heading(start + @import("mother_lantern_ai.zig").turn_rate * sim.tick * @as(f32, @floatFromInt(spun)), 0);
            turner.lantern_motion.?.follow(turner);
        }
        try sceneTile(&turning, i, renderer, &g, legs_view, vision.noon, g.time, looks, area);
    }
    try turning.save("mother-lantern-turn.png");
    g.pos = sim.v(-1.1, 0, 3.4);
    g.face = calc.dirXZ(g.pos, at);
    g.foes[0] = .spawn(.mother_lantern, at);
    const target = at.add(sim.v(0, 3.1, 0));
    const views = [_]sim.V{ sim.v(4.5, 5, 14), sim.v(0, 2.5, 15), sim.v(15, 3.5, 1.5), sim.v(-7, 6, -13) };
    var sheet = capture_image.Sheet.init(views.len, 2, 800, 800);
    defer sheet.deinit();
    for (views, 0..) |view, i| {
        try sceneTile(&sheet, i, renderer, &g, lookFrom(target.add(view), target, 8.6), vision.noon, g.time, looks, area);
    }
    try sheet.save("mother-lantern-model.png");
}

const LanternBeat = struct {
    move: ?mother_lantern.Move,
    at: f32,
    after: bool = false,

    fn reached(beat: LanternBeat, g: *const sim.Game) bool {
        const foe = &g.foes[0];
        const wanted: sim.FoeState = if (beat.after) .recover else .windup;
        return foe.state == wanted and foe.lanternMove() == beat.move and
            (if (beat.after) foe.recoverProgress() else foe.attackProgress()) >= beat.at;
    }
};

fn playLantern(g: *sim.Game, beat: LanternBeat, hero: sim.V, area: *arena.Arena) !void {
    g.clearFoes();
    g.foes[0] = .spawn(.mother_lantern, sim.zero);
    const foe = &g.foes[0];
    g.pos = hero;
    g.face = calc.dirXZ(hero, foe.pos);
    g.current = .{};
    g.velocity = sim.zero;
    g.feel = .{};
    g.fx = .{};
    g.traveler.ailments = .{};
    g.traveler.hp = g.traveler.stats.maxHp();
    foe.face = sim.v(0, 0, 1);
    foe.lantern_motion = .init(foe);
    foe.face = calc.dirXZ(foe.pos, hero);
    foe.state = .chase;
    const move = beat.move orelse {
        foe.state = .stunned;
        foe.stun = foe.stunThreshold();
        for (0..60) |_| g.update(.{}, area);
        return;
    };
    foe.lantern_motion.?.mark = hero;
    foe.windUpMove(mother_lantern.Move, move);
    try shot_scene.waitForTicks(g, area, 2000, beat, LanternBeat.reached, error.MissingLanternBeat);
}

const lantern_near = sim.v(0.4, 0, 2.6);
const lantern_shots = [_]struct { beat: LanternBeat, at: sim.V, name: []const u8 }{
    .{ .beat = .{ .move = .flash, .at = 0.9 }, .at = sim.v(5.6, 0, 6.4), .name = "mother-lantern-swell.png" },
    .{ .beat = .{ .move = .flash, .at = 0.9 }, .at = sim.v(8.1, 0, 5.88), .name = "mother-lantern-cover.png" },
    .{ .beat = .{ .move = .flash, .at = 0.01, .after = true }, .at = sim.v(2, 0, 4.5), .name = "mother-lantern-burst.png" },
    .{ .beat = .{ .move = .flash, .at = 0.35, .after = true }, .at = sim.v(2, 0, 4.5), .name = "mother-lantern-blinded.png" },
    .{ .beat = .{ .move = .stab, .at = 0.3, .after = true }, .at = sim.v(1, 0, 3.4), .name = "mother-lantern-hud.png" },
};

const LanternScene = struct { move: ?mother_lantern.Move = null, at: f32 = 0, after: bool = false, hero: sim.V, wait: f32 = 0, stage: enum { none, spat, pooled, glinting, falling, hanging, catching, rooted, releasing, fading } = .none };

fn stageLantern(g: *sim.Game, scene: LanternScene, area: *arena.Arena) !void {
    g.hazards = .{};
    const move: mother_lantern.Move = scene.move orelse .snap;
    try playLantern(g, .{ .move = move, .at = scene.at, .after = scene.after }, scene.hero, area);
    const foe = &g.foes[0];
    const h = &g.hazards;
    const hazards = sim.hazard_model;
    switch (scene.stage) {
        .none => {},
        .spat => {
            for (0..sim.ticksOf(scene.wait)) |_| g.update(.{}, area);
        },
        .pooled, .fading => {
            const source = g.lanternSource(foe);
            h.pool(g.pos.add(sim.v(1.5, 0, 0.6)), 1.3, source);
            h.pool(g.pos.add(sim.v(-0.4, 0, 0.1)), 4.1, source);
            for (h.puddles.slice()) |*puddle| puddle.age = if (scene.stage == .fading) hazards.Puddle.life - 0.45 * hazards.Puddle.fade else 1;
        },
        .glinting, .falling, .hanging => {
            g.hangThreads(foe, area);
            for (h.threads.slice()) |*thread| thread.age = switch (scene.stage) {
                .glinting => 0.7,
                .falling => hazards.Thread.glint + 0.75 * hazards.Thread.fall,
                else => 3,
            };
        },
        .catching, .rooted, .releasing => {
            g.hangThreads(foe, area);
            for (h.threads.slice()) |*thread| thread.age = 3;
            const frames = if (scene.stage == .catching) sim.ticksOf(0.06) else 30;
            for (0..frames) |i| g.update(.{ .attack = i == 26 }, area);
            if (scene.stage == .releasing) {
                h.tear();
                for (0..sim.ticksOf(0.14)) |_| g.update(.{}, area);
            }
        },
    }
}

const LanternSheet = struct {
    phase: f32,
    name: []const u8,

    fn pair(comptime subject: []const u8) [2]LanternSheet {
        const base = "mother-lantern-" ++ subject;
        return .{
            .{ .phase = vision.noon, .name = base ++ ".png" },
            .{ .phase = vision.midnight, .name = base ++ "-night.png" },
        };
    }

    fn init(count: usize) capture_image.Sheet {
        return capture_image.Sheet.init(count, 4, 560, 560);
    }

    fn resetSight(g: *sim.Game, area: *arena.Arena) void {
        g.vision.deinit();
        g.vision.bounds = .forGround(area.groundMap());
    }

    fn prepareSight(look: LanternSheet, g: *sim.Game, area: *arena.Arena) void {
        resetSight(g, area);
        if (look.phase == vision.noon) g.vision.revealAll() else driver.prime(g, look.phase, area);
    }

    fn capture(look: LanternSheet, sheet: *capture_image.Sheet, i: usize, renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
        look.prepareSight(g, area);
        try sceneTile(sheet, i, renderer, g, cameraFor(g), look.phase, g.time, looks, area);
    }
};

test "Lantern sheet keeps blindness at night and reveals the noon study" {
    var map = try world.loadBundled(world.lantern_fixture);
    defer map.deinit();
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    try playLantern(&g, .{ .move = .flash, .at = 0.3, .after = true }, lantern_near, area);
    const pair = LanternSheet.pair("beats");
    pair[1].prepareSight(&g, area);
    try std.testing.expectApproxEqAbs(vision.blind_radius, g.vision.reach, 0.00001);
    pair[0].prepareSight(&g, area);
    try std.testing.expect(g.vision.everything);
}

fn captureLanternHazards(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const far = sim.v(0.8, 0, 6.2);
    const scenes = [_]LanternScene{
        .{ .move = .spit, .at = 0.35, .hero = far },                                              .{ .move = .spit, .at = 0.82, .hero = far },                 .{ .move = .spit, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.2 }, .{ .move = .spit, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.8 },
        .{ .hero = far, .stage = .pooled },                                                       .{ .hero = far, .stage = .fading },                          .{ .move = .brood, .at = 0.5, .hero = far },                                            .{ .move = .brood, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.5 },
        .{ .move = .brood, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.75 }, .{ .move = .threads, .at = 0.7, .hero = far },               .{ .hero = far, .stage = .glinting },                                                   .{ .hero = far, .stage = .falling },
        .{ .hero = far, .stage = .hanging },                                                      .{ .hero = far, .stage = .catching },                        .{ .hero = far, .stage = .rooted },                                                     .{ .hero = far, .stage = .releasing },
        .{ .move = .flash, .at = 0.25, .after = true, .hero = far },                              .{ .move = .flash, .at = 0.37, .after = true, .hero = far }, .{ .move = .rouse, .at = 0.2, .hero = far },                                            .{ .move = .rouse, .at = 0.8, .hero = far },
    };
    for (LanternSheet.pair("hazards")) |look| {
        var sheet = LanternSheet.init(scenes.len);
        defer sheet.deinit();
        for (scenes, 0..) |scene, i| {
            try stageLantern(g, scene, area);
            try look.capture(&sheet, i, renderer, g, looks, area);
        }
        try sheet.save(look.name);
    }
    const close = [_]LanternScene{
        .{ .move = .spit, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.2 }, .{ .move = .spit, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.8 },
        .{ .hero = far, .stage = .pooled },                                                     .{ .hero = far, .stage = .rooted },
    };
    var sheet = capture_image.Sheet.init(close.len, 2, 800, 800);
    defer sheet.deinit();
    for (close, 0..) |scene, i| {
        try stageLantern(g, scene, area);
        g.vision.revealAll();
        const target = if (g.hazards.gobs.len != 0) g.hazards.gobs.get(0).pos() else g.pos.add(sim.v(0.3, 0.9, 0));
        try sceneTile(&sheet, i, renderer, g, play_camera.at(target, 3), vision.noon, g.time, looks, area);
    }
    try sheet.save("mother-lantern-goo.png");
    g.hazards = .{};
}

fn captureHatching(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const larva = @import("larva.zig");
    const shares = [_]f32{ 0.06, 0.17, 0.3, 0.42, 0.54, 0.66, 0.77, 0.9 };
    var sheet = LanternSheet.init(2 * shares.len);
    defer sheet.deinit();
    for ([_]bool{ true, false }, 0..) |close, half| {
        try stageLantern(g, .{ .move = .brood, .at = 0, .after = true, .hero = sim.v(0.4, 0, 6.2) }, area);
        g.vision.revealAll();
        const first = for (&g.foes) |*foe| {
            if (foe.kind == .larva and foe.hp != 0) break foe;
        } else return error.MissingLarva;
        for (shares, 0..) |share, i| {
            for (0..sim.ticksOf(larva.hatch_time) + 1) |_| {
                if (first.hatch <= (1 - share) * larva.hatch_time) break;
                g.pos = sim.v(0.4, 0, 6.2);
                g.update(.{}, area);
            } else return error.MissingHatchBeat;
            g.vision.revealAll();
            const target = sim.v(first.pos.x, 0.4, first.pos.z - 0.2);
            try sceneTile(&sheet, half * shares.len + i, renderer, g, if (close) play_camera.at(target, 4) else play_camera.at(sim.v(0, 0.5, 2.6), 9), vision.noon, g.time, looks, area);
        }
    }
    try sheet.save("mother-lantern-hatching.png");
    g.hazards = .{};
}

fn captureLanternRocks(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const tough = sim.v(-5.2, 0, 5.2);
    const weak = sim.v(5.0, 0, 5.9);
    const scenes = [_]struct { hero: sim.V, flashes: u8 = 0, wait: f32 = 0 }{
        .{ .hero = tough }, .{ .hero = tough, .flashes = 1, .wait = 0.1 }, .{ .hero = tough, .flashes = 1, .wait = 0.7 }, .{ .hero = tough, .flashes = 1, .wait = 3 },
        .{ .hero = weak },  .{ .hero = weak, .flashes = 1, .wait = 0.08 }, .{ .hero = weak, .flashes = 1, .wait = 0.35 }, .{ .hero = weak, .flashes = 1, .wait = 1.2 },
    };
    for (LanternSheet.pair("rocks")) |look| {
        var sheet = LanternSheet.init(scenes.len);
        defer sheet.deinit();
        for (scenes, 0..) |scene, i| {
            area.resetBoulders();
            g.fx = .{};
            try playLantern(g, .{ .move = .flash, .at = 0.5, .after = true }, scene.hero, area);
            g.traveler.ailments.blinded = .{};
            for (0..scene.flashes) |_| g.crackRocks(&g.foes[0], area);
            for (0..sim.ticksOf(scene.wait)) |_| {
                _ = area.advanceBoulders(null, sim.tick);
                g.fx.update(sim.tick, area);
            }
            try look.capture(&sheet, i, renderer, g, looks, area);
        }
        try sheet.save(look.name);
    }
    area.resetBoulders();
    g.fx = .{};
}

fn captureLanternRest(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const hero = sim.v(0.6, 0, 4.6);
    const scenes = [_]struct { age: f32, slain: bool = false }{
        .{ .age = 0 },                  .{ .age = mother_lantern.toil_peak }, .{ .age = 3.6 },                .{ .age = 8 },
        .{ .age = 0.3, .slain = true }, .{ .age = 1.2, .slain = true },       .{ .age = 2.6, .slain = true }, .{ .age = boss_half_faded, .slain = true },
    };
    for (LanternSheet.pair("rest")) |look| {
        var sheet = LanternSheet.init(scenes.len);
        defer sheet.deinit();
        for (scenes, 0..) |scene, i| {
            try playLantern(g, .{ .move = .snap, .at = 0 }, hero, area);
            const foe = &g.foes[0];
            for ([_]sim.V{ sim.v(2.6, 0, 1.6), sim.v(-2.7, 0, 1.3), sim.v(-1.6, 0, 2.9) }, 1..) |at, slot| {
                g.foes[slot] = .spawn(.larva, at);
                g.foes[slot].face = calc.dirXZ(at, hero);
            }
            foe.state = .idle;
            foe.timer = 0;
            foe.lantern_motion = .init(foe);
            const m = &foe.lantern_motion.?;
            if (scene.slain) {
                foe.hp = 1;
                g.landWeaponHit(0, hero_action.light_strike.hit, 200, foe.ownBody(), sim.v(0, 0, 1), .hit, area);
                for (0..sim.ticksOf(scene.age)) |_| g.update(.{}, area);
            } else {
                m.clock = mother_lantern.toil_period * @ceil(m.clock / mother_lantern.toil_period);
                m.toil = 1;
                for (0..sim.ticksOf(scene.age) + 1) |_| {
                    m.follow(foe);
                    g.time += sim.tick;
                }
            }
            try look.capture(&sheet, i, renderer, g, looks, area);
        }
        try sheet.save(look.name);
    }
    g.hazards = .{};
}

fn captureLanternFight(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.lantern_fixture);
    defer map.deinit();
    map.climate = .clear;
    var g = try sceneOn(renderer, &map, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.weather = .{};
    const near = lantern_near;
    const beats = [_]LanternBeat{
        .{ .move = .snap, .at = 0.2 },                  .{ .move = .snap, .at = 0.5 },                 .{ .move = .snap, .at = 0.8 },                 .{ .move = .snap, .at = 0.96 },
        .{ .move = .sweep, .at = 0.3 },                 .{ .move = .sweep, .at = 0.56 },               .{ .move = .sweep, .at = 0.8 },                .{ .move = .sweep, .at = 0.95 },
        .{ .move = .stab, .at = 0.4 },                  .{ .move = .stab, .at = 0.76 },                .{ .move = .stab, .at = 0.95 },                .{ .move = .stab, .at = 0.2, .after = true },
        .{ .move = .flash, .at = 0.1 },                 .{ .move = .flash, .at = 0.36 },               .{ .move = .flash, .at = 0.75 },               .{ .move = .flash, .at = 0.98 },
        .{ .move = .flash, .at = 0.05, .after = true }, .{ .move = .flash, .at = 0.5, .after = true }, .{ .move = .flash, .at = 0.9, .after = true }, .{ .move = null, .at = 0 },
    };
    for (LanternSheet.pair("beats")) |look| {
        var sheet = LanternSheet.init(beats.len);
        defer sheet.deinit();
        for (beats, 0..) |beat, i| {
            try playLantern(&g, beat, if (beat.move == .stab) sim.v(0.4, 0, 3.4) else near, area);
            try look.capture(&sheet, i, renderer, &g, looks, area);
        }
        try sheet.save(look.name);
    }
    try captureLanternBlood(renderer, font, &g, looks, area);
    try captureLanternHazards(renderer, &g, looks, area);
    try captureHatching(renderer, &g, looks, area);
    try captureLanternRocks(renderer, &g, looks, area);
    try captureLanternRest(renderer, &g, looks, area);
    const play = playing(looks);
    inline for (lantern_shots) |shot| {
        try playLantern(&g, shot.beat, shot.at, area);
        LanternSheet.resetSight(&g, area);
        g.foes[0].hp -= 300;
        g.foes[0].stun = 0.4 * g.foes[0].stunThreshold();
        try capture(renderer, font, &g, vision.midnight, play, shot.name, area);
    }
    inline for (.{ false, true }) |pad| {
        g.target = 0;
        g.target_tail = pad;
        try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, pad, if (pad) "mother-lantern-tail-pad.png" else "mother-lantern-body-keyboard.png", area);
    }
}

fn captureLanternBlood(renderer: *lighting.Renderer, font: rl.Font, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const hero = lantern_near;
    try playLantern(g, .{ .move = .flash, .at = 0.3, .after = true }, hero, area);
    g.traveler.ailments = .{};
    LanternSheet.resetSight(g, area);
    driver.prime(g, vision.noon, area);
    g.feel = .{};
    g.fx = .{};
    const f = &g.foes[0];
    var bodies = f.contacts();
    var wounds = std.BoundedArray(Contact, 2){};
    var parts = std.EnumSet(Contact.Part){};
    while (bodies.next()) |body| if ((body.part == .weak or body.part == .body) and !parts.contains(body.part)) {
        parts.insert(body.part);
        wounds.appendAssumeCapacity(body);
    };
    for (wounds.constSlice()) |wound| g.landWeaponHit(0, hero_action.light_strike.hit, 4, wound, calc.dirXZ(hero, f.pos), .hit, area);
    const play = playing(looks);
    const close = lookFrom(f.pos.add(sim.v(2.2, 3.2, 6.2)), f.pos.add(sim.v(0, 0.6, 1.8)), 4.2);
    inline for (.{ 0.12, 1.4 }, .{ "mother-lantern-blood.png", "mother-lantern-blood-pooled.png" }, .{ "mother-lantern-blood-close.png", "mother-lantern-blood-pooled-close.png" }) |wait, name, near| {
        for (0..sim.ticksOf(wait)) |_| g.update(.{}, area);
        try capture(renderer, font, g, vision.noon, play, name, area);
        try saveScene(renderer, g, close, looks, area, near);
    }
}

fn captureWaterfalls(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const terrain = arena.terrain;
    var map = world.World{ .start = .{ .x = 0, .z = 1.8 } };
    defer map.deinit();
    terrain.paint(&map, -7, 7, -8, -2, 1);
    terrain.paint(&map, -5, -0.5, -2, 2, -1);
    terrain.paint(&map, 0.5, 5, -2, 2, -1);
    for (&map.terrain.levels, &map.terrain.water, 0..) |level, *water, c| {
        const x, const z = terrain.center(c);
        const kind: terrain.WaterKind = if (x < 0) .clear else .murkwater;
        if (level == -1) {
            water.* = kind.store(0);
        } else if ((level == 1 and z > -7 and @abs(@abs(x) - 2.5) < 1) or
            (level == 0 and @abs(@abs(x) - 2.5) < 1.5 and z > 2 and z < 4))
        {
            water.* = kind.storeShallow();
        }
    }
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "waterfall-play.png");
    const close = lookFrom(sim.v(2, 4, 9), sim.v(0, 0.65, -1), 5.2);
    try saveScene(renderer, &g, close, looks, area, "waterfall-close.png");
    try shot_scene.saveSceneAt(renderer, &g, close, vision.noon, 0.14, looks, area, "waterfall-later.png");
}

fn captureBoulderFractures(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{};
    defer map.deinit();
    for ([_]bool{ false, true }, 0..) |round, row| for (0..4) |i| {
        const x = 3.25 * (@as(f32, @floatFromInt(i)) - 1.5);
        _ = try map.add(.{ .kind = .boulder, .x = x, .z = if (round) 2.3 else -2.3, .seed = 1185 + 4 * row + i, .round = round, .scale = 1.35, .brittle = if (i % 2 == 0) 2 else 1 });
    };
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "boulder-fractures.png");
    const close = play_camera.at(sim.v(0, 1.1, -2.3), 4.1);
    try saveScene(renderer, &g, close, looks, area, "boulder-fractures-close.png");
    if (area.crackBoulder(2) != .cracked) return error.MissingBoulderFracture;
    _ = area.advanceBoulders(null, 0.65);
    try saveScene(renderer, &g, close, looks, area, "boulder-fractures-hit.png");
}

fn captureLavaCave(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.lava_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "lava-cave.png");
    g.pos = sim.v(-0.45, 0, 4.5);
    const target = sim.v(0, 0.55, -1.6);
    try saveScene(renderer, &g, lookFrom(target.add(sim.v(-1.1, 5.2, 7.8)), target, 5.3), looks, area, "lava-cave-close.png");
}

fn captureRockShapes(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{};
    defer map.deinit();
    for ([_]bool{ false, true }, [_]f32{ -2.6, 1.9 }) |round, row| for (0..5) |i| {
        const x = 2.9 * (@as(f32, @floatFromInt(i)) - 2);
        _ = try map.add(.{ .kind = .boulder, .x = x, .z = row, .seed = 11 + i, .round = round });
        _ = try map.add(.{ .kind = .rock, .x = x + 0.5, .z = row + 1.9, .seed = 31 + i, .round = round });
        _ = try map.add(.{ .kind = .small_rocks, .x = x - 0.7, .z = row + 2.0, .seed = 51 + i, .round = round });
    };
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(0, 0, 8);
    try saveScene(renderer, &g, play_camera.at(sim.v(0, 0.5, 0.4), 12), looks, area, "rock-shapes.png");
}

fn captureMushrooms(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.mushroom_fixture);
    defer map.deinit();
    arena.terrain.paint(&map, -10, -8, -10, -7, 1);
    var g = try sceneOn(renderer, &map, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const camera = lookFrom(sim.v(2.0, 7.75, 9.6), sim.v(0, 0.8, -1.2), 10.5);
    g.vision.fillRows(0, vision.side, .white);
    try saveScene(renderer, &g, camera, looks, area, "mushroom-grove.png");
    const edge = vision.side / 2;
    const back = sim.v(-0.8, 0, -2.9);
    g.vision.fillRows(0, edge, .blank);
    g.time += vision.TerrainFade.seconds / 2;
    try saveScene(renderer, &g, camera, looks, area, "mushroom-fade-out.png");
    if (@abs(renderer.terrain_fade.opacity(back) - 0.5) > 0.01) return error.MushroomFadeOut;
    g.time += vision.TerrainFade.seconds;
    try shot_scene.drawSceneFrame(renderer, &g, camera, looks, area);
    if (renderer.terrain_fade.opacity(back) != 0) return error.MushroomStillVisible;
    g.vision.fillRows(0, edge, .white);
    g.time += vision.TerrainFade.seconds / 2;
    try saveScene(renderer, &g, camera, looks, area, "mushroom-fade-in.png");
    if (@abs(renderer.terrain_fade.opacity(back) - 0.5) > 0.01) return error.MushroomFadeIn;

    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, world.mushroom_fixture, renderer, looks, area, false);
    const e = &session.editor;
    const bell = map.placements.items[editor.firstOfKind(map.placements.items, .bellcap) orelse return error.MissingBellcap];
    e.select(bell.id, false);
    e.focus();
    e.orbit.dist = 10;
    session.panel.tab = .object;
    session.look.selectModel(.bellcap);
    try e.stepStyle(0, true);
    try session.shootFixture(renderer, viewer, font, area, "bellcap-object.png");
    session.panel.tab = .look;
    session.look.setIsolated(true);
    session.look.selectGenerator();
    try session.shootFixture(renderer, viewer, font, area, "bellcap-generator.png");
    session.look.selectModel(.puffballs);
    session.look.selectGenerator();
    try session.shootFixture(renderer, viewer, font, area, "puffball-generator.png");
}

fn captureFireImp(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const imp = @import("fire_imp.zig");
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(1.8, 0, 0.48);
    const f = &g.foes[0];
    f.* = .spawn(.fire_imp, sim.v(-1.8, 0, -0.48));
    f.face = calc.dirXZ(f.pos, g.pos);
    g.face = f.face.negate();
    f.windUpMove(imp.Move, .breath);
    f.timer = imp.exhale - 0.72;
    g.time = 1.32;
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "fire-imp-breath.png");
    afflict(&g.traveler.ailments.burning, ailments.burning, 0.85);
    try capture(renderer, font, &g, vision.noon, playing(looks), "fire-imp-burning.png", area);
}

fn captureCorruptor(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.corruptor_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.placeFoes(area.spawns(), area);
    const foe = &g.foes[0];
    const focus = sim.v(0, 1.54, 0);
    const close = lookFrom(focus.add(sim.v(-1.1, 2.4, 7.8)), focus, 4.65);
    g.pos = sim.v(1.4, 0, 2.92);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "corruptor-play.png");
    try saveScene(renderer, &g, close, looks, area, "corruptor-close.png");
    for (0..sim.ticksOf(@import("corruptor.zig").pulse.tell)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "corruptor-pulse.png");
    try shot_scene.saveSceneAt(renderer, &g, cameraFor(&g), vision.midnight, 0, looks, area, "corruptor-night.png");
    for (0..sim.ticksOf(0.54)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "corruptor-ring.png");
    g.landWeaponHit(0, hero_action.light_strike.hit, @floatFromInt(foe.hp), foe.ownBody(), g.face, .hit, area);
    for (0..sim.ticksOf(1.2)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "corruptor-spent.png");
}

fn captureSporelings(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const sporeling = @import("sporeling.zig");
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.time = 0.83;
    g.pos = sim.v(0, 0, 2.7);
    g.foes[0] = .spawn(.pib, sim.v(-1.5, 0, -0.5));
    g.foes[1] = .spawn(.sporeling, sim.v(0, 0, -0.5));
    g.foes[2] = .spawn(.sporeling, sim.v(1.6, 0, -0.5));
    g.foes[2].stride = sporeling.coil + sporeling.hop_flight / 2;
    g.foes[2].hop_height = sporeling.hop_apex;
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "sporeling-play.png");
    g.pos = sim.v(0, 0, 9);
    const target = sim.v(0, 0.66, -0.5);
    try saveScene(renderer, &g, lookFrom(target.add(sim.v(0, 2, 6)), target, 3.3), looks, area, "sporeling-close.png");
    g.pos = sim.v(0, 0, 1);
    g.foes[0].pos.z = -2;
    g.foes[1].pos = sim.v(1.5, 0, -2);
    const elapsed: u16 = comptime sim.ticksOf(1.5);
    g.gas[0] = .{ .pos = sim.v(-4.6, 0, 1.4), .remaining = ailments.GasCloud.Kind.poison.duration() - elapsed };
    g.gas[1] = .{ .pos = sim.v(3.6, 0, 1.4), .kind = .spores, .remaining = ailments.GasCloud.Kind.spores.duration() - elapsed };
    g.foes[2].pos = g.gas[1].pos;
    g.foes[2].state = .recover;
    g.foes[2].timer = sporeling.recovery - 0.17;
    g.foes[2].hop_height = 0;
    afflict(&g.traveler.ailments.confused, ailments.confusion, 0.75);
    try capture(renderer, font, &g, vision.noon, playing(looks), "sporeling-clouds.png", area);
    g.gas = @splat(.{});
    g.traveler.ailments = .{};
    g.pos = sim.v(0, 0, 1.5);
    afflict(&g.traveler.ailments.poison, ailments.environmental_poison, 2.0 / 3.0);
    const kinds = std.enums.values(ailments.Indicators.Kind);
    for (kinds, 0..) |kind, i| {
        const x = (@as(f32, @floatFromInt(i)) - @as(f32, @floatFromInt(kinds.len - 1)) / 2) * 2.2;
        const foe = &g.foes[i];
        foe.* = .spawn(if (i % 2 == 0) .pib else .sporeling, sim.v(x, 0, -1.4));
        foe.indicators.show(kind, 2);
        for (0..sim.ticksOf(0.3)) |_| foe.indicators.advance();
    }
    try capture(renderer, font, &g, vision.noon, playing(looks), "sporeling-status.png", area);
    g.time += 0.32;
    g.traveler.ailments = .{};
    afflict(&g.traveler.ailments.bleed, sim.Centipede.blows.get(.bite).bleed.?, 0.8);
    try capture(renderer, font, &g, vision.noon, playing(looks), "sporeling-bleed.png", area);
    g.traveler.ailments = .{};
    afflict(&g.traveler.ailments.blinded, ailments.blindness, 0.42);
    try capture(renderer, font, &g, vision.noon, playing(looks), "sporeling-blind.png", area);
    g.traveler.ailments = .{};
    g.clearFoes();
    g.pos = sim.v(4, 0, 0);
    const stages = [_]struct { state: sim.FoeState, left: f32 }{
        .{ .state = .idle, .left = 0 },
        .{ .state = .windup, .left = sporeling.flight },
        .{ .state = .windup, .left = sporeling.flight / 2 },
        .{ .state = .recover, .left = sporeling.recovery - 0.04 },
        .{ .state = .fallen, .left = sporeling.trip_time - 0.42 },
    };
    var beats = capture_image.Sheet.init(2 * stages.len, stages.len, 320, 320);
    defer beats.deinit();
    for ([_]sim.V{ sim.v(0, 0, 1), sim.v(1, 0, 0) }, 0..) |direction, row| {
        for (stages, 0..) |stage, i| {
            const foe = &g.foes[0];
            foe.* = .spawn(.sporeling, sim.zero);
            foe.face = direction;
            foe.state = stage.state;
            foe.timer = stage.left;
            if (stage.state == .windup) foe.hop_height = sporeling.leapHeight(stage.left);
            const focus = sim.v(0, 0.55 + foe.hop_height, 0);
            const cam = if (row == 0) play_camera.at(focus, 2.25) else lookFrom(focus.add(sim.v(0, 1.6, 6)), focus, 2.25);
            try sceneTile(&beats, row * stages.len + i, renderer, &g, cam, vision.noon, g.time, looks, area);
        }
    }
    try beats.save("sporeling-beats.png");
}

fn afflict(ailment: *ailments.TimedAilment, effect: @FieldType(ailments.TimedAilment, "tuning"), left: f32) void {
    ailment.start(effect);
    ailment.remaining *= left;
}

fn captureSleepingFoes(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(0, 0, 2.4);
    g.foes[0] = .spawn(.pib, sim.v(-1, 0, 0));
    g.foes[1] = .spawn(.spine_spitter, sim.v(1, 0, 0));
    g.foes[1].face = sim.v(-0.8, 0, 0.6);
    driver.prime(&g, vision.midnight, area);
    for (0..sim.ticksOf(1)) |_| g.update(.{}, area);
    try capture(renderer, font, &g, vision.midnight, playing(looks), "sleeping-foes.png", area);
    g.pos = sim.v(8, 0, 8);
    const target = sim.v(0, 0.6, 0);
    const camera = lookFrom(target.add(sim.v(0, 2.3, 5.4)), target, 2.5);
    try saveScene(renderer, &g, camera, looks, area, "sleeping-foes-close.png");
}

fn captureFoeIdles(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const distant = sim.v(8, 0, 8);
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
            .corruptor => .{ 1.65, 4.8 },
            .fire_imp => .{ 0.9, 3.3 },
            .skeleton_warrior => .{ 1.05, 3.4 },
            .golem => .{ 1.30, 4.2 },
            .spine_spitter => .{ 0.5, 2.5 },
            .twinned_centipede => .{ 0.60, 5.4 },
            .mother_lantern => .{ 3.0, 9.6 },
            .larva => .{ 0.34, 2.1 },
            .great_twinned_toad => .{ 1.5, 6.6 },
            .slime_half, .slime_quarter => unreachable,
        };
        g.pos = distant;
        g.foes[0] = .spawn(kind, sim.zero);
        const foe = &g.foes[0];
        foe.initMotion(area);
        const target = sim.v(0, camera_height, 0);
        const camera = lookFrom(target.add(sim.v(2.4, 1.65, 5.4).scale(@max(1, field / 5.4))), target, field);
        const times: [frames]f32 = if (kind == .golem) .{ 0.55, 1.8, 4.26, 5.4 } else .{ 0.55, 1.6, 3.60, 6.25 };
        for (times, 0..) |time, column| {
            g.time = time;
            if (kind == .twinned_centipede and column > 0) {
                const duration: f32 = switch (column) {
                    1 => 0.2,
                    2 => 0.42,
                    else => 0.45,
                };
                g.pos = sim.v(0, 0, 2.9);
                for (0..sim.ticksOf(duration)) |_| g.update(.{}, area);
                g.pos = distant;
            } else if (kind == .corruptor) {
                for (0..sim.ticksOf(if (column == 0) 0.1 else 0.56)) |_| g.update(.{}, area);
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

fn captureOpening(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const start = world.startingName() orelse return error.MissingStartingMap;
    var map = try world.loadBundled(start);
    defer map.deinit();
    _ = try lighting.Renderer.loadPlayableMap(renderer, &map, .{}, area);
    defer reloadFixture(renderer, area);
    var phase = driver.new_game_phase;
    var g = sim.Game{};
    defer g.deinit();
    driver.beginNewGame(&g, &map, driver.initialCharacter(start), phase, area);
    g.weather = .forArea(area, shot_scene.weather_seed);
    if (!driver.advanceWake(&g, 2, false)) return error.MissingWakeUp;
    try saveOpening(renderer, font, looks, &g, phase, "opening-shore.png", area);
    _ = driver.advanceWake(&g, frame_dt, true);
    _ = driver.advanceWake(&g, 1.35, false);
    try saveOpening(renderer, font, looks, &g, phase, "opening-wake.png", area);
    _ = driver.advanceWake(&g, 2, false);
    var stepper = driver.Driver{};
    for (0..sim.ticksOf(1)) |_| {
        g.advanceNotices(sim.tick);
        stepper.run(&g, &phase, sim.tick, .{ .move = sim.v(-1, 0, 0) }, false, &map, area);
    }
    try saveOpening(renderer, font, looks, &g, phase, "opening-title.png", area);
    if (g.script.title == null) return error.MissingCoastTitle;
    g.script.title.?.age = 3.65;
    try saveOpening(renderer, font, looks, &g, phase, "opening-title-dissolve.png", area);
    g.script.title = null;
    driver.prime(&g, vision.midnight, area);
    try saveOpening(renderer, font, looks, &g, vision.midnight, "opening-night.png", area);
}

fn saveOpening(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, g: *const sim.Game, phase: f32, comptime name: []const u8, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    var play = playing(looks);
    play.debug_options.remove(.performance);
    _ = try draw(renderer, font, g, phase, false, &play, g.time, .live, area);
    try hud.drawScriptOverlay(font, g, &renderer.menu_title);
    try capture_image.saveScreen(name);
}

fn captureCaveIn(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.first_cave);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    driver.restoreStartingCharacter(&g, driver.initialCharacter(world.first_cave));
    driver.startScript(&g, &map, area);
    g.pos = area.grounded(driver.first_cave_in.lookout(map.namedLocation(driver.first_cave_in.approach).?.*));
    var phase = vision.noon;
    driver.prime(&g, phase, area);
    var stepper = driver.Driver{};
    const boulders = map.namedLocation(driver.first_cave_in.boulders).?.id;
    var rolling = false;
    var impact = false;
    var landed_at: ?f32 = null;
    for (0..sim.ticksOf(3)) |_| {
        stepper.run(&g, &phase, sim.tick, .{}, false, &map, area);
        const boulder = &area.dropBoulders()[0];
        if (!rolling and !boulder.landed() and boulder.pose(area.groundMap()).foot.y < boulder.impactPoint().y + 1.55) {
            try saveDialogue("cave-in-roll.png", renderer, viewer, font, looks, &g, phase, &playing(looks), g.time, &map, area);
            rolling = true;
        }
        if (landed_at == null and area.boulderState(boulders) == .landed) landed_at = g.time;
        if (!impact) if (landed_at) |at| {
            if (g.time - at >= 0.05) {
                try saveDialogue("cave-in-impact.png", renderer, viewer, font, looks, &g, phase, &playing(looks), g.time, &map, area);
                impact = true;
            }
        };
        if (g.script.active) {
            g.script.fade = 0.55;
            try saveDialogue("cave-in-reaction.png", renderer, viewer, font, looks, &g, phase, &playing(looks), g.time, &map, area);
            return if (rolling and impact) {} else error.MissingCaveInFrame;
        }
    }
    return error.MissingCaveInReaction;
}

fn saveDialogue(comptime name: []const u8, renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, g: *sim.Game, phase: f32, ui: *const menu.State, fx_time: f32, map: *const world.World, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    _ = try draw(renderer, font, g, phase, false, ui, fx_time, .live, area);
    dialog_view.draw(&g.script, &map.script, viewer, looks, font, false, false);
    try capture_image.saveScreen(name);
}

fn captureDialogue(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.dialogue_fixture);
    defer map.deinit();
    var staged = try sceneOn(renderer, &map, area, false);
    staged.deinit();
    defer reloadFixture(renderer, area);
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, world.dialogue_fixture, renderer, looks, area, false);
    session.editor.resetGameView(render_target.windowAspect());
    session.script.show(&session.editor);
    try session.shootFixture(renderer, viewer, font, area, "script-dialogue.png");
    session.script.portrait_settings = true;
    try session.shootFixture(renderer, viewer, font, area, "script-portrait-settings.png");
    session.script.page = .triggers;
    try session.shootFixture(renderer, viewer, font, area, "script-triggers.png");
    renderer.scene = null;
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    g.script.tick(&map, 0, 0, true, 0, .{ .hero = &g, .area = area });
    if (!g.script.active) return error.DialogueFixtureDidNotOpen;
    g.script.fade = 0.55;
    inline for (.{ "dialogue-opening.png", "dialogue-options.png", "dialogue-closing.png" }, 0..) |filename, i| {
        if (i == 1) g.script.fade = 1;
        if (i == 2) {
            g.script.choose(&map.script, 1);
            g.script.fade = 0.55;
        }
        try saveDialogue(filename, renderer, viewer, font, looks, &g, vision.noon, &playing(looks), 0, &map, area);
    }
}

fn captureShipwreck(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, play: menu.State, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.wreck_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const camera = lookFrom(sim.v(9, 7, 12), sim.v(0.3, 0.30, -0.82), 8.5);
    try saveScene(renderer, &g, camera, looks, area, "shipwreck.png");
    g.time = 0.95;
    try saveScene(renderer, &g, camera, looks, area, "shipwreck-float.png");
    try saveScene(renderer, &g, lookFrom(sim.v(8, 4.2, 8), sim.v(-2.0, 1.0, 0.15), 5.2), looks, area, "shipwreck-bow.png");
    try capture(renderer, font, &g, vision.noon, play, "shipwreck-game-view.png", area);
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, world.wreck_fixture, renderer, looks, area, false);
    session.editor.arm(.{ .water = .clear });
    session.look.selectModel(.floor);
    session.editor.resetGameView(render_target.windowAspect());
    try session.shootFixture(renderer, viewer, font, area, "editor-water.png");
}

fn captureBow(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = try fixtureSpot(shot_scene.crowd_spot, area), .face = sim.v(1, 0, 0) }, area);
    defer g.deinit();
    g.clearFoes();
    driver.prime(&g, vision.morning, area);
    g.update(.{ .swap_weapon = true }, area);
    try waitFor(&g, area, {}, bowInHand, error.BowCaptureMissedSwap);
    try capture(renderer, font, &g, vision.morning, play, "bow-equipped.png", area);
    g.update(.{ .attack = true }, area);
    try waitFor(&g, area, {}, quickShotLoosed, error.BowCaptureStuckInQuickShot);
    if (g.shots.len == 0) return error.BowCaptureMissedRelease;
    try capture(renderer, font, &g, vision.morning, play, "bow-quick-shot.png", area);
    try waitFor(&g, area, {}, idle, error.BowCaptureMissedRecovery);
    g.update(.{ .heavy = true }, area);
    try waitFor(&g, area, {}, glintingOrLoosed, error.BowCaptureStuckInCharge);
    if (g.bowGlint() < 0.9) return error.BowCaptureMissedGlint;
    try capture(renderer, font, &g, vision.morning, play, "bow-charged-twinkle.png", area);
}

fn captureProgression(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = try fixtureSpot(shot_scene.crowd_spot, area), .face = sim.v(1, 0, 0) }, area);
    defer g.deinit();
    g.clearFoes();
    var character = sim.progression.Character{ .fragments = 75, .memorized = .firebolt };
    character.loadout.put(.right, 0, .staff);
    const path = [_]sim.progression.NodeId{
        .strength,     .vitality,     .fortitude,  .hardy,        .mending,
        .dexterity,    .sure_footed,  .light_step, .open_stride,  .tumble,
        .quickstep,    .soft_landing, .slipstream, .intelligence, .living_vessel,
        .conservation, .font,         .deep_well,  .channel,      .economy,
        .wellspring,
    };
    character.tree.unspent = path.len + 1;
    for (path) |id| if (!character.tree.allocate(id)) return error.ProgressionFixture;
    g.restoreCharacter(character);
    driver.prime(&g, vision.morning, area);
    var ui = playing(looks);
    ui.screen = .character;
    ui.character.opacity = 1;
    try capture(renderer, font, &g, vision.morning, ui, "tome-stats.png", area);
    @import("game_fixture.zig").seatedAtCrystal(&g);
    ui.character.page = .crystal;
    try capture(renderer, font, &g, vision.morning, ui, "crystal-menu.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.morning, ui, true, "crystal-menu-controller.png", area);
    inline for (.{ "crystal-saving-in.png", "crystal-saving.png", "crystal-saving-out.png" }, [_]f32{ hud.ui_fade / 2, 0.45, hud.SaveNotice.duration - hud.ui_fade / 2 }) |name, elapsed| {
        var notice = hud.SaveNotice{};
        notice.saved();
        notice.advance(elapsed);
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.morning, false, &ui, g.time, .live, area);
        notice.draw(font, &g, &ui);
        try capture_image.saveScreen(name);
    }
    {
        var notice = hud.SaveNotice{};
        notice.saved();
        notice.advance(0.45);
        const play = playing(looks);
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.morning, false, &play, g.time, .live, area);
        notice.draw(font, &g, &play);
        try capture_image.saveScreen("play-saving.png");
    }
    ui.character.page = .spells;
    ui.character.openSpellPicker(.firebolt);
    try capture(renderer, font, &g, vision.morning, ui, "crystal-memory.png", area);
    ui.character.openSpellPicker(.arc);
    try capture(renderer, font, &g, vision.morning, ui, "crystal-memory-arc.png", area);
    ui.character.memory_pick = false;
    ui.character.page = .flasks;
    try capture(renderer, font, &g, vision.morning, ui, "crystal-flasks.png", area);
    ui.character.page = .passives;
    ui.character.focus = .mending;
    try capture(renderer, font, &g, vision.morning, ui, "progression-tree.png", area);
    ui.character.focus = .endurance;
    inline for ([_]f32{ 0.5, 1 }, [_][]const u8{ "progression-confirm-fading.png", "progression-confirm.png" }) |opacity, name| {
        ui.character.purchase = .open(.endurance, &g);
        ui.character.purchase.?.opacity = opacity;
        try capture(renderer, font, &g, vision.morning, ui, name, area);
    }
    ui.character.purchase = null;
    ui.character.lens = .fit();
    ui.character.focus = .wellspring;
    try capture(renderer, font, &g, vision.morning, ui, "progression-fit.png", area);
    ui.character.lens = .{};
    ui.character.lens.centerOn(.wellspring);
    ui.character.lens.zoom = 2.10;
    try capture(renderer, font, &g, vision.morning, ui, "progression-capstone.png", area);
    ui.character.lens = .{};
    ui.character.lens.magnify(2.10, .init(155, 337));
    ui.character.lens.pan(.init(-95, 60));
    try capture(renderer, font, &g, vision.morning, ui, "progression-zoom.png", area);
    ui.character.lens = .fit();
    ui.character.focus = .archmage;
    try capture(renderer, font, &g, vision.morning, ui, "progression-planned.png", area);
    g.resting = null;
    ui.character.page = .equipment;
    try capture(renderer, font, &g, vision.morning, ui, "progression-equipment.png", area);
    ui.character.gear.pick = @import("equipment_view.zig").itemIndex(g.traveler.gear_access, .wand) orelse return error.ProgressionFixture;
    try shot_scene.captureDevice(renderer, font, &g, vision.morning, ui, true, "progression-equipment-picker.png", area);
    ui.character.gear = .{ .slot = sim.progression.Loadout.slots.len };
    try capture(renderer, font, &g, vision.morning, ui, "progression-equipment-armor.png", area);
    ui.character.gear = .{ .slot = 1 };
    try capture(renderer, font, &g, vision.morning, ui, "progression-equipment-bow.png", area);
    ui.screen = .playing;
    g.update(.{ .attack = true }, area);
    for (0..sim.ticksOf(0.37)) |_| g.update(.{}, area);
    if (g.firebolts.len == 0) return error.ProgressionFixture;
    try capture(renderer, font, &g, vision.morning, ui, "progression-firebolt.png", area);
    g.firebolts.len = 0;
    inline for ([_]hero_action.Weapon{ .mace, .poleaxe }, [_][]const u8{ "progression-mace.png", "progression-poleaxe.png" }) |item, name| {
        character.loadout.put(.right, 0, item);
        g.restoreCharacter(character);
        g.start(.heavy);
        g.current.timer = g.current.duration * 0.44;
        try capture(renderer, font, &g, vision.morning, ui, name, area);
    }
}

// An empty store excludes user maps from the overview.
fn captureWarp(font: rl.Font) !void {
    const folder = ".zig-cache/warp-shot-store";
    var root = try std.fs.cwd().makeOpenPath(folder, .{});
    defer root.close();
    const name = world.startingName() orelse return error.NoStartingMap;
    var map = try world.loadBundled(name);
    defer map.deinit();
    const ground = try world.gpa.create(arena.terrain.Ground);
    defer world.gpa.destroy(ground);
    ground.buildEditorSurface(&map);
    inline for (.{ false, true }, .{ "warp-map.png", "warp-map-pad.png" }) |pad, shot_name| {
        var w = try warp_view.Warp.open(name, name, &map, ground, .{ map.start.x, map.start.z }, .{ .root = root }, pad);
        defer w.deinit();
        if (pad) w.zoom = 3;
        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(.black);
        w.draw(font, pad);
        try capture_image.saveScreen(shot_name);
    }
}

fn captureCoordinates(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.fixture_map);
    defer map.deinit();
    const index = editor.firstOfKind(map.placements.items, .tree) orelse return error.FixtureMissingTree;
    const tree = map.placements.items[index];
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.pos = area.grounded(shot_scene.infront(tree.x, tree.z));
    driver.prime(&g, vision.morning, area);
    rl.beginDrawing();
    defer rl.endDrawing();
    _ = try draw(renderer, font, &g, vision.morning, false, &play, 0, .live, area);
    const camera = cameraFor(&g);
    const ground = area.groundMap();
    const x = g.pos.x + 2;
    const z = g.pos.z - 1;
    const spot = sim.v(x, ground.surfaceY(x, z), z);
    const size = render_target.windowPixels();
    const marker = play.filter.projectWorld(spot, camera, size);
    const hit = pick.mapGroundHit(play.filter.rayAt(camera, marker, size), ground) orelse return error.CoordinateMarkerMissed;
    if (rl.math.vector3Distance(hit, spot) > 0.03) return error.CoordinateMarkerMismatch;
    const crown = pick.placementBound(ground.seat(tree)).center;
    const pointer = play.filter.projectWorld(crown, camera, size);
    const selected = @import("debug_view.zig").draw(font, .play, world.fixture_map, map.placements.items, g.pos, camera, &play.filter, ground, pointer, 1);
    if (selected != index) return error.WrongTreeLabel;
    try capture_image.saveScreen("debug-coordinates.png");
}

fn captureMenuMotion(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.fresh(area);
    defer g.deinit();
    driver.prime(&g, vision.morning, area);
    const ui = menu.State{ .looks = looks };
    const view = hud.View.screen();
    const head = hud.outset(menu.headFrame(view), menu_margin);
    const crop = view.toPixels(head);
    var sheet = capture_image.Sheet.init(menu_frames, 8, @intFromFloat(crop.width), @intFromFloat(crop.height));
    defer sheet.deinit();
    try capture(renderer, font, &g, vision.morning, .{ .screen = .debug, .debug_row = .filter, .looks = looks }, "debug-menu.png", area);
    for (0..menu_frames) |i| {
        rl.beginDrawing();
        defer rl.endDrawing();
        const seconds = @as(f32, @floatFromInt(i)) / 12;
        _ = try draw(renderer, font, &g, vision.morning, false, &ui, seconds, if (i == 0) .freeze else .reuse, area);
        try sheet.addScreen(crop, i);
    }
    try sheet.save("menu-motion.png");
}

fn captureToadWeather(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.intro_map);
    defer map.deinit();
    const toad = map.placements.items[editor.firstOfKind(map.placements.items, .great_twinned_toad) orelse return error.MissingToad];
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.pos = area.grounded(sim.v(toad.x - 1.7, 0, toad.z + 2.6));
    g.face = calc.dirXZ(g.pos, sim.v(toad.x, 0, toad.z));
    g.weather = .forArea(area, shot_scene.weather_seed);
    inline for (.{ vision.noon, vision.midnight }, .{ "toad-rain.png", "toad-moonbeams.png" }) |phase, name| {
        driver.prime(&g, phase, area);
        g.local_weather.advance(4, g.pos, g.weather, area.weatherAt(g.pos, g.local_weather.night));
        try capture(renderer, font, &g, phase, playing(looks), name, area);
    }
}

fn captureLocationLight(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.toad_fixture);
    defer map.deinit();
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, world.toad_fixture, renderer, looks, area, false);
    const e = &session.editor;
    var location = world.Placement{ .kind = .location, .x = 0, .z = 0, .light = 74, .light_tint = 5, .light_round = 0, .light_night = 1, .light_sight = 1, .weather = .light, .night_weather = .moonbeams };
    if (!location.setOutline(&.{ .{ -6, -1 }, .{ -4, -5 }, .{ 4, -5 }, .{ 6, 1 }, .{ 2, 5 }, .{ -5, 4 } })) return error.InvalidLocation;
    const id = try e.place(location);
    e.select(id, false);
    e.focus();
    e.orbit.dist = 21;
    session.panel.tab = .object;
    try session.shootFixture(renderer, viewer, font, area, "location-day.png");
    e.preview_night = true;
    try session.shootFixture(renderer, viewer, font, area, "location-night.png");
}

fn captureMapEditor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    const arch = try session.openFixture(renderer, looks, .arch, area);
    const e = &session.editor;
    e.orbit.dist = 16;
    e.armed = .{ .kind = .tree };
    e.rollGhost(arch.x + 3, arch.z + 2);
    inline for (.{ .{ editor_panel.Tab.object, "map-editor.png" }, .{ editor_panel.Tab.look, "map-editor-look.png" } }) |shot| {
        session.panel.tab = shot[0];
        session.followSelection();
        try session.shootFixture(renderer, viewer, font, area, shot[1]);
    }
    for (e.map.placements.items) |p| {
        if (p.id == arch.id) continue;
        e.select(p.id, true);
        break;
    }
    session.panel.tab = .object;
    try session.shootFixture(renderer, viewer, font, area, "editor-group.png");

    e.select(arch.id, false);
    var cells = std.ArrayListUnmanaged(arena.terrain.CellId){};
    defer cells.deinit(world.gpa);
    var box = arena.terrain.Window.around(arch.x, arch.z, 3, 2).cells();
    while (box.next()) |c| try cells.append(world.gpa, @intCast(c));
    try e.selectCells(cells.items);
    try session.shootFixture(renderer, viewer, font, area, "editor-terrain-selection.png");

    e.deselect();
    session.panel.favorites = true;
    try session.shootFixture(renderer, viewer, font, area, "editor-favorites-empty.png");
    var willow = world.Placement{ .kind = .tree, .x = 0, .z = 0, .yaw = 40, .scale = 1.1, .seed = 71, .style = .{ .tree = .{ .crown = .weeping } } };
    willow.tailoring.at(.leaves).set.insert(.red);
    willow.tailoring.at(.leaves).values.red = 210;
    try e.favorites.add("Autumn willow", willow);
    try e.favorites.add("Tall gateway beside the flooded northern quarry road", arch);
    for (0..18) |i| {
        var name: [16]u8 = undefined;
        try e.favorites.add(try std.fmt.bufPrint(&name, "Rock {d}", .{i + 1}), .{ .kind = .rock, .x = 0, .z = 0, .seed = i });
    }
    e.arm(.{ .favorite = 0 });
    e.rollGhost(arch.x + 3, arch.z + 2);
    try session.shootFixture(renderer, viewer, font, area, "editor-favorites.png");
    session.panel.prompt = .{ .favorite_name = .{ .target = .{ .add = arch.id }, .name = world.boundedName("Autumn Willow"), .failure = error.FavoriteNameInUse } };
    try session.shootFixture(renderer, viewer, font, area, "editor-favorite-name.png");
    session.panel.prompt = .{ .favorite_menu = .{ .screen = .init(150, 330), .index = 2 } };
    try session.shootFixture(renderer, viewer, font, area, "editor-favorite-menu.png");
}

fn captureAreaBorders(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const start = world.startingName() orelse return error.MissingStartingMap;
    var map = try world.loadBundled(start);
    defer map.deinit();
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, start, renderer, looks, area, false);
    const e = &session.editor;
    e.arm(.area_border);
    session.look.selectModel(.floor);
    e.orbit.target = e.overlayPoint(15, -91);
    e.orbit.dist = 115;
    session.tool.cursor = e.overlayPoint(15, -91);
    try session.shootFixture(renderer, viewer, font, area, "editor-area-borders.png");

    const path = e.map.areas.borderPath(0, e.map.floor());
    const at = path.buffer[path.len / 2];
    e.orbit.target = e.overlayPoint(at[0], at[1]);
    e.orbit.dist = 45;
    var in = @import("editor_input.zig").Input{ .camera = e.orbit.camera(), .ray = .{ .position = .init(at[0], 40, at[1]), .direction = .init(0, -1, 0) } };
    _ = try session.tool.update(e, in);
    try session.shootFixture(renderer, viewer, font, area, "editor-area-point.png");
    in.pressed = true;
    in.down = true;
    _ = try session.tool.update(e, in);
    in.pressed = false;
    in.mouse = .init(100, 0);
    in.ray.position = .init(at[0] + 3, 40, at[1] + 6);
    _ = try session.tool.update(e, in);
    try session.shootFixture(renderer, viewer, font, area, "editor-area-drag.png");
}

fn capturePlankBridges(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const fixture = world.plank_bridges_fixture;
    var map = try world.loadBundled(fixture);
    defer map.deinit();
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    for (area.bridges()) |span| if (!span.usable) return error.FixtureBridgeUnreachable;
    g.pos = area.bridges()[0].deck(0, 0.31);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "plank-bridges-play.png");
    const target = sim.v(0, 0.4, 0);
    const camera = lookFrom(target.add(sim.v(-4, 8, 12)), target, 9);
    try saveScene(renderer, &g, camera, looks, area, "plank-bridges.png");
    const probe = SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = camera };
    try probe.checkParts(.rope_bridge);
    try probe.checkParts(.wood_bridge);
    g.pos = area.bridges()[1].deck(0, 0.6);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "wood-bridge-play.png");
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, fixture, renderer, looks, area, false);
    const e = &session.editor;
    e.select(e.map.placements.items[0].id, false);
    e.focus();
    e.orbit.dist = 14;
    session.panel.tab = .object;
    session.followSelection();
    try session.shootFixture(renderer, viewer, font, area, "plank-bridge-editor.png");
}

fn captureBridges(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    const target = sim.v(0, 0.4, -2.5);
    const camera = lookFrom(target.add(sim.v(-3, 10, 9)), target, 10);
    const reachable = g.reachable(area) orelse return error.FixtureBridgeUnreachable;
    if (reachable != .bridge or area.bridges()[reachable.bridge].snag) return error.FixtureBridgeUnreachable;
    try saveScene(renderer, &g, camera, looks, area, "bridge-standing.png");
    g.update(.{ .interact = true }, area);
    for (0..sim.ticksOf(arena.bridge.fall_time * 0.72)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "bridge-falling.png");
    try shot_scene.waitForTicks(&g, area, sim.ticksOf(arena.bridge.fall_time), &area.bridges()[reachable.bridge], bridgeLanded, error.BridgeDidNotLand);
    for (0..sim.ticksOf(arena.bridge.rebound_time / 2)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "bridge-impact.png");
    for (0..sim.ticksOf(0.5)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "bridge-landed.png");
    const wound = area.bridges()[reachable.bridge].deck(0, 0.5);
    g.fx.stain(wound, sim.v(1, 0, 0), 0.12, .blood, area);
    g.fx.burst(.blood, wound, sim.v(1, 0, 0), 8, 0.4);
    for (0..sim.ticksOf(0.12)) |_| g.fx.update(sim.tick, area);
    try saveScene(renderer, &g, camera, looks, area, "bridge-blood.png");
    try (SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = camera }).checkParts(.trunk_bridge);
    const snag_target = sim.v(0, 0.1, 5);
    const snag_camera = lookFrom(snag_target.add(sim.v(5, 6, 5.4)), snag_target, 7);
    try (SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = snag_camera }).checkParts(.snag_bridge);
    try shot_check.checkBridgeMemory(renderer, &g, camera, looks, area);

    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, world.bridge_fixture, renderer, looks, area, false);
    const e = &session.editor;
    const p = e.map.placements.items[editor.firstOfKind(e.map.placements.items, .trunk_bridge) orelse return error.FixtureBridgeUnreachable];
    e.select(p.id, false);
    e.focus();
    e.orbit.dist = 14;
    session.panel.tab = .object;
    session.followSelection();
    try session.shootFixture(renderer, viewer, font, area, "bridge-editor.png");
}

fn captureTreePreview(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = editor_view.View{};
    defer view.deinit();
    try renderer.loadMap(&e.map, area);
    defer reloadFixture(renderer, area);
    defer renderer.scene = null;
    try view.adopt(&e, renderer, area);
    _ = try e.place(.{ .kind = .tree, .x = -2, .z = 0, .seed = 41, .yaw = 27, .lean = 22, .lean_dir = 80, .scale = 1.4 });
    _ = try e.place(.{ .kind = .snag, .x = 2, .z = 0, .seed = 53, .yaw = 62, .lean = 18, .lean_dir = 250, .scale = 1.25 });
    const camera = play_camera.at(sim.v(0, 2, 0), 8);
    var live: ?rl.Image = null;
    defer if (live) |image| rl.unloadImage(image);
    inline for (.{ "tree-preview.png", "tree-baked.png" }, 0..) |name, i| {
        if (i == 1) try view.flush(&e, renderer, looks.generators, area);
        try view.frame(&e, renderer, looks, 0, area);
        if (i == 0 and (view.live.count() != 2 or view.draws.items.len < 2)) return error.MissingLiveTrees;
        if (i == 1 and (view.live.count() != 0 or renderer.grove.trees.items.len != 2)) return error.MissingBakedTrees;
        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(.black);
        try view.draw(renderer, camera, looks, &.{}, 0, area);
        const frame = try capture_image.readScreen();
        defer if (i == 1) rl.unloadImage(frame);
        if (i == 0) live = frame;
        try capture_image.saveImage(frame, name);
        if (i == 1) {
            const before = live.?;
            try shot_scene.expectSameSize(before, frame);
            const pixels = shot_scene.rgbaPixels(frame);
            var changed: usize = 0;
            for (shot_scene.rgbaPixels(before), pixels) |a, b| {
                const diff = @max(@abs(@as(i16, a.r) - b.r), @abs(@as(i16, a.g) - b.g), @abs(@as(i16, a.b) - b.b));
                if (diff > 12) changed += 1;
            }
            if (changed > pixels.len / 1000) {
                std.log.err("tree bake changed {d} preview pixels", .{changed});
                return error.TreePreviewMismatch;
            }
        }
    }
}

fn captureCombatTips(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    g.clearFoes();
    const play = playing(looks);
    inline for (.{ "keyboard", "controller" }, 0..) |device, i| {
        inline for (.{ "found", "left", "right" }, 0..) |state, j| {
            g.traveler.tips.sword = .{ .active = true, .opacity = 1, .hand = if (j == 0) null else if (j == 1) .left else .right };
            try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, i == 1, "sword-" ++ state ++ "-" ++ device ++ ".png", area);
        }
        g.traveler.tips.sword = .{};
        inline for (.{ "bow", "buckler" }) |item| {
            const tip = &@field(g.traveler.tips, item);
            tip.* = .{ .active = true, .opacity = 1 };
            try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, i == 1, item ++ "-found-" ++ device ++ ".png", area);
            tip.* = .{};
        }
    }
    g.traveler.tips.dodge = .{ .seen = true, .active = true, .opacity = 1 };
    inline for (.{ "dodge-keyboard.png", "dodge-controller.png" }, 0..) |name, i| try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, i == 1, name, area);
    g.traveler.tips.dodge = .{};
    g.traveler.hp = g.traveler.stats.maxHp() / 2;
    g.traveler.tips.damage = .{ .seen = true, .active = true, .opacity = 1 };
    try capture(renderer, font, &g, vision.noon, play, "damage-life-flask.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, true, "damage-life-flask-controller.png", area);
    g.traveler.selected_flask = .mana;
    try capture(renderer, font, &g, vision.noon, play, "damage-switch-flask.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, true, "damage-switch-flask-controller.png", area);
    g.traveler.tips.damage = .{};
    g.traveler.selected_flask = .life;
    g.traveler.fragments = std.math.maxInt(u16);
    g.script.prompt_ready = true;
    try g.traveler.loot_notices.toasts.append(.init(.cracked_fragment, 0));
    try g.traveler.loot_notices.toasts.append(.init(.arrows, 0));
    g.advanceNotices(1);
    try capture(renderer, font, &g, vision.noon, play, "hud-loot-keyboard.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, true, "hud-loot-controller.png", area);
    try g.traveler.loot_notices.popups.append(.init(.sword, 0));
    try capture(renderer, font, &g, vision.noon, play, "hud-loot-banner.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, true, "hud-loot-banner-controller.png", area);
    g.update(.{ .drink_flask = true }, area);
    for (0..sim.ticksOf(hero_action.drink_time / 2)) |_| g.update(.{}, area);
    const eye = g.pos.add(sim.v(2.5, 1.9, 4));
    const camera = lookFrom(eye, g.pos.add(sim.v(0, 1.1, 0)), 2.4);
    try saveScene(renderer, &g, camera, looks, area, "drinking-life-flask.png");
    g.motion.look_up = 0.5;
    try saveScene(renderer, &g, camera, looks, area, "drinking-looking-up.png");
}

const EquipmentState = struct {
    left: sim.progression.Item,
    right: sim.progression.Item,
    spell: ?sim.progression.Spell,
    mana: f32 = 1,
    flask: hero_action.Flask = .life,
    flasks: u8 = 3,
    arrows: u8 = 24,
};

const equipment_states = [_]EquipmentState{
    .{ .left = .empty, .right = .empty, .spell = null },
    .{ .left = .buckler, .right = .sword, .spell = .firebolt },
    .{ .left = .bow, .right = .mace, .spell = .arc, .mana = 0, .flask = .mana },
    .{ .left = .wand, .right = .bow, .spell = .firebolt, .arrows = 0 },
    .{ .left = .staff, .right = .poleaxe, .spell = .arc, .flasks = 0 },
    .{ .left = .empty, .right = .spear, .spell = null, .flask = .mana, .flasks = 0 },
};

fn captureEquipmentStates(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.with(.{}, area);
    defer g.deinit();
    g.clearFoes();
    driver.prime(&g, vision.noon, area);
    const ui = playing(looks);
    const h: f32 = @floatFromInt(rl.getScreenHeight());
    const cross = hud.equipmentArea(h);
    const crop = rl.Rectangle.init(0, cross.y - cross.x, cross.width + 2 * cross.x, h - cross.y + cross.x);
    var sheet = capture_image.Sheet.init(equipment_states.len + 1, 4, @intFromFloat(crop.width), @intFromFloat(crop.height));
    defer sheet.deinit();
    for (equipment_states ++ [_]EquipmentState{equipment_states[1]}, 0..) |state, i| {
        var loadout = sim.progression.Loadout.unarmed;
        loadout.put(.left, 0, state.left);
        loadout.put(.right, 0, state.right);
        g.editLoadout(loadout);
        g.traveler.memorized = state.spell;
        g.traveler.selected_flask = state.flask;
        g.traveler.life_flasks = state.flasks;
        g.traveler.mana_flasks = state.flasks;
        g.traveler.arrows = state.arrows;
        const swapping = i == equipment_states.len;
        if (swapping) g.editLoadout(.{ .left = .{ .bow, .empty }, .right = .{ .staff, .empty } });
        for (0..sim.ticksOf(if (swapping) 0.04 else 0.5)) |_| g.update(.{}, area);
        g.traveler.mana = state.mana * g.traveler.stats.maxMana();
        hud.resetTransitions();
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.noon, false, &ui, g.time, .live, area);
        try sheet.addScreen(crop, i);
    }
    try sheet.save("hud-equipment-states.png");
}

fn captureEquipmentHud(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    try captureEquipmentStates(renderer, font, looks, area);
    var g = sim.Game.with(.{ .loadout = sim.progression.Loadout{ .left = .{ .bow, .empty } }, .memorized = .firebolt }, area);
    defer g.deinit();
    g.clearFoes();
    g.traveler.fragments = 120;
    g.traveler.arrows = 24;
    g.time = 1;
    var toast = loot_model.LootNotices.Entry.init(.cracked_fragment, 0);
    toast.count = 3;
    try g.traveler.loot_notices.toasts.append(toast);
    try g.traveler.loot_notices.toasts.append(.init(.sword, 0.25));
    g.advanceNotices(1);
    const ui = playing(looks);
    inline for ([_]bool{ false, true }, [_]f32{ vision.noon, vision.midnight }, [_][:0]const u8{ "hud-equipment-keyboard.png", "hud-equipment-controller.png" }) |pad, phase, name| {
        driver.prime(&g, phase, area);
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, phase, pad, &ui, g.time, .live, area);
        try capture_image.saveScreen(name);
        if (!pad) {
            g.editLoadout(.{});
            g.traveler.memorized = .arc;
            g.traveler.selected_flask = .mana;
            for (0..sim.ticksOf(0.4)) |_| g.update(.{}, area);
        }
    }
    g.feel.stamina_flash = sim.stamina_flash_time * 0.65;
    g.feel.mana_flash = g.feel.stamina_flash;
    try capture(renderer, font, &g, vision.noon, ui, "hud-resource-flash.png", area);
    g.feel = .{};
    g.foes[0] = .spawn(.pib, g.pos.add(sim.v(1.6, 0, 1.2)));
    g.target = 0;
    driver.prime(&g, vision.noon, area);
    hud.resetTransitions();
    for ([_]bool{ false, true }) |spent| {
        if (spent) {
            g.time += 0.1;
            g.traveler.hp = g.traveler.stats.maxHp() * 3 / 5;
            g.traveler.stamina = 0.35 * g.traveler.stats.maxStamina();
            g.traveler.mana = 0.3 * g.traveler.stats.maxMana();
            g.foes[0].hp /= 3;
        }
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.noon, false, &ui, g.time, .live, area);
        if (spent) try capture_image.saveScreen("hud-spent-shadows.png");
    }
}

fn captureCaves(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var cliffs = try world.loadBundled(world.cave_fixture);
    defer cliffs.deinit();
    try renderer.loadMap(&cliffs, area);
    defer reloadFixture(renderer, area);
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    const vine_index = try @import("game_fixture.zig").vineIndex(&g, &cliffs);
    g.pos = area.grounded(g.caves.constSlice()[vine_index].at.point(0.74, 0, 1.2));
    driver.prime(&g, vision.noon, area);
    const play = playing(looks);
    try capture(renderer, font, &g, vision.noon, play, "cave-cliff.png", area);
    {
        const beside = g.pos;
        defer {
            g.pos = beside;
            driver.prime(&g, vision.noon, area);
        }
        const door = g.caves.constSlice()[vine_index].at;
        driver.prime(&g, vision.midnight, area);
        inline for ([_]f32{ 4.4, 7 }, [_][]const u8{ "cave-remembered-edge.png", "cave-remembered.png" }) |away, name| {
            g.pos = area.grounded(door.point(0.74, 0, away));
            g.vision.reveal(g.pos, area);
            try capture(renderer, font, &g, vision.midnight, play, name, area);
        }
    }
    g.update(.{ .interact = true }, area);
    if (!g.script.active) return error.FixtureCaveUnreachable;
    g.script.fade = 1;
    try saveDialogue("cave-vines-inspected.png", renderer, viewer, font, looks, &g, vision.noon, &play, g.time, &cliffs, area);
    g.script.choose(&cliffs.script, 0);
    g.script.fade = 0;
    inline for (.{ "sword-found.png", "sword-equipped-left.png", "sword-equipped-right.png" }, 0..) |name, i| {
        g.traveler.tips.sword = .{ .active = true, .opacity = 1, .hand = if (i == 0) null else if (i == 1) .left else .right };
        var character = sim.progression.Character.new_game;
        character.gear_access = .sword;
        if (g.traveler.tips.sword.hand) |hand| character.loadout.put(hand, 0, .sword);
        g.restoreCharacter(character);
        try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, i != 2, name, area);
    }
    g.traveler.tips.sword = .{};
    g.restoreCharacter(.{});
    const vines = &g.caves.slice()[vine_index];
    vines.hp = 0;
    vines.hit = g.time;
    g.time += sim.cave_model.vine_fade / 2;
    try capture(renderer, font, &g, vision.noon, play, "cave-vines-fading.png", area);
    g.update(.{ .interact = true }, area);
    if (g.cave_request != vine_index) return error.FixtureCaveUnreachable;
    var travel = Travel{};
    defer travel.deinit();
    travel.begin(&g);
    for (0..10) |_| _ = travel.step(&g, frame_dt, vision.noon, &cliffs, world.cave_fixture, .{ .root = null }, renderer, area);
    try captureCurtain(renderer, font, &g, play, &travel, "cave-fade-out.png", area);
    for (0..20) |_| _ = travel.step(&g, frame_dt, vision.noon, &cliffs, world.cave_fixture, .{ .root = null }, renderer, area);
    if (!area.underground()) return error.FixtureCaveTravelFailed;
    try captureCurtain(renderer, font, &g, play, &travel, "cave-fade-in.png", area);
    try capture(renderer, font, &g, vision.noon, play, "cave-interior.png", area);
}

fn captureCurtain(renderer: *lighting.Renderer, font: rl.Font, g: *const sim.Game, play: menu.State, travel: *const Travel, comptime name: []const u8, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    _ = try draw(renderer, font, g, vision.noon, false, &play, g.time, .live, area);
    travel.draw(font);
    try capture_image.saveScreen(name);
}

fn captureFragmentGrove(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var meadow = world.World{};
    defer meadow.deinit();
    meadow.start.z = 1.8;
    _ = try meadow.add(.{ .kind = .cracked_fragment, .x = 2.7, .z = 0.4 });
    _ = try meadow.add(.{ .kind = .tree, .x = -3, .z = 0.8, .seed = 131, .style = .{ .tree = .{ .trunk_height = .tall, .bough_height = .high } } });
    _ = try meadow.add(.{ .kind = .bush, .x = 3.2, .z = -1.5, .seed = 131, .style = .{ .tree = .{ .bough_height = .low } } });
    var g = try sceneOn(renderer, &meadow, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.time = vision.TerrainFade.seconds;
    try capture(renderer, font, &g, vision.noon, playing(looks), "bush-and-tree.png", area);
    try capture(renderer, font, &g, vision.midnight, playing(looks), "cracked-fragment.png", area);
    try saveScene(renderer, &g, play_camera.at(sim.v(2.7, 0.4, 0.4), 2.2), looks, area, "cracked-fragment-close.png");
}

fn captureMimics(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const mimic = @import("mimic.zig");
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(0, 0, 2.6);
    g.face = sim.v(0, 0, -1);
    for ([_]?mimic.Move{ null, .reveal, .lash, .bite }, 0..) |move, i| {
        const foe = &g.foes[i];
        foe.* = .spawn(.mimic, sim.v(2.5 * @as(f32, @floatFromInt(i)) - 3.75, 0, -0.6));
        foe.mimic_seed = i;
        foe.face = sim.facingOf(15);
        if (move) |attack| {
            foe.windUpMove(mimic.Move, attack);
            foe.setWindupProgress(if (attack == .bite) mimic.commit else 1);
        }
    }
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "mimic-play.png");
    const target = g.foes[1].pos.add(sim.v(0, 0.75, 0.3));
    try saveScene(renderer, &g, lookFrom(target.add(sim.v(0.5, 1.6, 6)), target, 2.35), looks, area, "mimic-close.png");
}

fn captureChests(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var camp = world.World{};
    defer camp.deinit();
    camp.start.z = 1.6;
    _ = try camp.add(.{ .kind = .chest, .x = -1.3, .z = -0.4, .yaw = 15 });
    var starting_loot = sim.Loot.one(.sword);
    starting_loot.set(.arrows, 12);
    _ = try camp.add(.{ .kind = .chest, .x = 1.3, .z = -0.4, .yaw = -20, .loot = starting_loot });
    for ([_]sim.Item{ .sword, .cracked_fragment, .cracked_fragment }, 0..) |item, i| {
        _ = try camp.add(.{ .kind = .chest, .x = 15 + 2 * @as(f32, @floatFromInt(i)), .z = -8, .loot = .one(item) });
    }
    var extra_x: f32 = 11;
    for (std.enums.values(sim.Item)) |item| {
        if (item == .sword or item == .cracked_fragment) continue;
        for ([_]f32{ -10, -12 }) |z| _ = try camp.add(.{ .kind = .chest, .x = extra_x, .z = z, .loot = .one(item) });
        extra_x += 2;
    }
    try renderer.loadMap(&camp, area);
    defer reloadFixture(renderer, area);
    {
        var g = sim.Game.fresh(area);
        defer g.deinit();
        g.restoreCharacter(.new_game);
        const chest = g.chests.constSlice()[1].at;
        const size = @import("chest.zig");
        const beside = chest.block().world(-0.42, size.half_depth + arena.actor_radius + 0.24);
        g.pos = sim.v(beside.x, chest.y, beside.y);
        g.face = sim.v(-chest.turn.s, 0, -chest.turn.c);
        const play = playing(looks);
        g.update(.{ .interact = true }, area);
        if (g.chests.constSlice()[1].opened == null) return error.ChestDidNotOpen;
        for (0..sim.ticksOf(0.75 * size.open_time)) |_| g.update(.{}, area);
        try capture(renderer, font, &g, vision.noon, play, "chest-opening.png", area);
        for (0..sim.ticksOf(0.25 * size.open_time) + 12) |_| g.update(.{}, area);
        try capture(renderer, font, &g, vision.noon, play, "chests.png", area);
        const detail = lookFrom(sim.v(chest.x + 1.8, chest.y + 2.5, chest.z + 3), sim.v(chest.x, chest.y + 0.52, chest.z), 1.75);
        driver.prime(&g, vision.noon, area);
        try saveScene(renderer, &g, detail, looks, area, "chest-contents.png");
        g.update(.{ .interact = true }, area);
        if (g.chests.constSlice()[1].collected == null) return error.ChestItemWasNotTaken;
        g.traveler.tips.sword = .{};
        for (0..sim.ticksOf(vision.TerrainFade.seconds / 2)) |_| {
            g.advanceNotices(sim.tick);
            g.update(.{}, area);
        }
        try capture(renderer, font, &g, vision.noon, play, "chest-taking.png", area);
        for (g.chests.slice(), 0..) |*other, i| {
            if (other.collected != null) continue;
            other.opened = g.time - size.open_time;
            g.collectChestLoot(i);
        }
        for (0..sim.ticksOf(loot_model.LootNotices.fade)) |_| {
            g.advanceNotices(sim.tick);
            g.update(.{}, area);
        }
        inline for (.{ g.traveler.loot_notices.popups.constSlice(), g.traveler.loot_notices.toasts.constSlice() }) |stack| {
            if (stack.len != loot_model.LootNotices.item_count) return error.MissingLootNotice;
            for (stack) |notice| if (notice.opacity(g.traveler.loot_notices.time) == 0) return error.MissingLootNotice;
        }
        try capture(renderer, font, &g, vision.noon, play, "chest-loot-notices.png", area);
    }
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&camp, world.fixtureName("chests"), renderer, looks, area, false);
    const e = &session.editor;
    e.select(e.map.placements.items[1].id, false);
    e.focus();
    e.orbit.dist = 9;
    session.followSelection();
    try session.shootFixture(renderer, viewer, font, area, "editor-chest.png");
}

fn captureCrystallineBud(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{};
    defer map.deinit();
    map.start.x = -3;
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.zero;
    g.traveler.fragments = 40;
    g.traveler.hp = 0;
    g.update(.{}, area);
    const bud = g.localBud() orelse return error.MissingCrystallineBud;
    const beats = 4;
    var sheet = capture_image.Sheet.init(beats, beats, 400, 400);
    defer sheet.deinit();
    const camera = lookFrom(sim.v(3.2, 2.8, 5), sim.v(-0.25, 0.7, 0), 3.35);
    for (0..beats) |i| {
        switch (i) {
            0 => {
                g.rise(area);
                g.pos = sim.v(-1.05, 0, 0.3);
                g.time = bud.born + 0.22;
            },
            1 => g.time = bud.born + 0.65,
            2 => {
                g.update(.{ .interact = true }, area);
                if (g.traveler.fragments != 40) return error.MissedFragmentRecovery;
                g.time += 0.18;
            },
            else => g.time += 0.5,
        }
        try sceneTile(&sheet, i, renderer, &g, camera, vision.noon, g.time, looks, area);
        if (i == 1) {
            var play = playing(looks);
            play.debug_options.remove(.performance);
            inline for (.{ false, true }) |pad| try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, pad, if (pad) "crystalline-bud-controller.png" else "crystalline-bud-keyboard.png", area);
        }
    }
    try sheet.save("crystalline-bud.png");
}

fn captureCrystal(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const crystal = @import("crystal.zig");
    var shrine = world.World{};
    defer shrine.deinit();
    shrine.start.z = 2;
    _ = try shrine.add(.{ .kind = .crystal, .x = 0, .z = 0, .seed = 5 });
    var g = try sceneOn(renderer, &shrine, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    try shot_check.checkCrystalLight(renderer, &g, area);
    const seat = sim.v(0, 0, crystal.seat_gap);
    const toward = sim.v(0, 0, -1);
    const settled = rest_model.sit_time + 2;
    const frames = [_]struct { age: ?f32, glow: f32, phase: f32, eye: sim.V }{
        .{ .age = null, .glow = 0, .phase = vision.midnight, .eye = sim.v(2.6, 2.2, 4.4) },
        .{ .age = rest_model.sit_time / 2, .glow = 0.3, .phase = vision.midnight, .eye = sim.v(2.6, 2.2, 4.4) },
        .{ .age = settled, .glow = 1, .phase = vision.midnight, .eye = sim.v(2.6, 2.2, 4.4) },
        .{ .age = settled, .glow = 1, .phase = vision.noon, .eye = sim.v(3.2, 1.1, 1.2) },
        .{ .age = settled, .glow = 1, .phase = vision.noon, .eye = sim.v(-2.0, 1.1, -0.3) },
        .{ .age = null, .glow = 0.3, .phase = vision.midnight, .eye = sim.v(2.6, 2.2, 4.4) },
    };
    const reach = crystal.size;
    var strip = capture_image.Sheet.init(frames.len, 3, 512, 512);
    defer strip.deinit();
    for (frames, 0..) |frame, i| {
        g.pos = seat;
        g.face = toward;
        g.time = 3;
        g.resting = if (frame.age) |age| .{ .crystal = 0, .age = age, .from = seat, .seat = seat, .face_from = toward, .face_to = toward } else null;
        g.crystals.slice()[0].glow = frame.glow;
        const camera = lookFrom(rl.math.vector3Scale(frame.eye, reach), sim.v(0, 0.6 * reach, 0.5), 3 * reach);
        try sceneTile(&strip, i, renderer, &g, camera, frame.phase, g.time, looks, area);
    }
    try strip.save("crystal.png");
}

fn captureRest(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var slots = menu.State{ .looks = looks };
    defer for (&slots.slots) |*status| status.deinit();
    var shrine = world.World{};
    defer shrine.deinit();
    shrine.start.z = 1.9;
    const crystal = try shrine.add(.{ .kind = .crystal, .x = 0, .z = 0, .seed = 5 });
    for ([_][2]f32{ .{ -4.5, -3 }, .{ 5, -4 }, .{ 5.5, 3.5 }, .{ -5, 4 } }, 0..) |at, i| _ = try shrine.add(.{ .kind = .tree, .x = at[0], .z = at[1], .seed = i + 1 });
    for (0..13) |i| {
        const n: f32 = @floatFromInt(i);
        _ = try shrine.add(.{ .kind = .tree, .x = 16 + 4 * @sin(n * 2.6), .z = -16 + 3 * n, .seed = i + 15 });
    }
    const visits = .{
        .{ vision.noon, "noon", "Wreckwatch", "Mirevein Coast", 2310 },
        .{ vision.midnight, "night", "Fisher’s Landing", "Murkwater Basin", 11460 },
    };
    inline for (visits, 0..) |visit, i| {
        const phase, const label, const name, const region, const seconds = visit;
        shrine.get(crystal).?.crystal_name = world.boundedName(name);
        var g = try sceneOn(renderer, &shrine, area, false);
        defer g.deinit();
        driver.prime(&g, phase, area);
        var ui = playing(looks);
        g.update(.{ .interact = true }, area);
        if (g.resting == null) return error.FixtureCrystalUnreachable;
        try openCrystalMenu(&ui, &g, area);
        try waitFor(&g, area, @as(f32, 0.5), curtainAtMost, error.CrystalRestCurtainNeverHalfLifted);
        try capture(renderer, font, &g, phase, ui, "crystal-rest-" ++ label ++ "-fading.png", area);
        try waitFor(&g, area, @as(f32, 0), curtainAtMost, error.CrystalRestCurtainNeverLifted);
        {
            rl.beginDrawing();
            defer rl.endDrawing();
            var snapshot: []const u8 = "";
            defer world.gpa.free(snapshot);
            _ = try draw(renderer, font, &g, phase, false, &ui, g.time, .{ .checkpoint = &snapshot }, area);
            try capture_image.saveScreen("crystal-rest-" ++ label ++ ".png");
            slots.slots[i] = .{ .ready = .{
                .area = world.boundedName(region),
                .crystal_name = g.respawn.?.crystal_name,
                .play_seconds = seconds,
                .thumbnail = @import("save_preview.zig").texture(snapshot) orelse return error.MissingSavePreview,
            } };
        }
        if (i + 1 == visits.len) {
            slots.showSlots(.continue_game);
            try capture(renderer, font, &g, phase, slots, "crystal-slots.png", area);
            slots.showSlots(.new_game);
            try capture(renderer, font, &g, phase, slots, "crystal-new-game.png", area);
        }
        g.leaveCrystal();
        try waitFor(&g, area, {}, leftCloseUp, error.CrystalCloseUpNeverLeft);
        ui = playing(looks);
        try waitFor(&g, area, @as(f32, 0.5), curtainAtMost, error.CrystalRiseCurtainNeverHalfLifted);
        try capture(renderer, font, &g, phase, ui, "crystal-rise-" ++ label ++ ".png", area);
    }
    _ = try shrine.add(.{ .kind = .wall, .x = -3.6, .z = -0.6, .yaw = 90, .shape = .{ .w = 3.2, .d = 0.32, .top = 3.4 } });
    var blocked = try sceneOn(renderer, &shrine, area, false);
    defer blocked.deinit();
    blocked.update(.{ .interact = true }, area);
    if (blocked.resting == null) return error.FixtureCrystalUnreachable;
    var panel = playing(looks);
    try openCrystalMenu(&panel, &blocked, area);
    const behind = &blocked.resting.?.portrait.?;
    behind.eye = sim.v(behind.target.x - calc.distXZ(behind.eye, behind.target), behind.eye.y, behind.target.z);
    inline for (.{ 10, 30, 90 }) |seconds| {
        blocked.resting.?.age = rest_model.renew_time + seconds;
        try capture(renderer, font, &blocked, vision.dusk, panel, std.fmt.comptimePrint("crystal-wall-{d}.png", .{seconds}), area);
    }
    reloadFixture(renderer, area);
}

fn captureBrazier(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const bowl = try shot_scene.firstBrazier(area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = sim.v(bowl.pos.x - 3, bowl.foot.y, bowl.pos.z + 2);
    g.vision.revealAll();
    const camera = play_camera.at(sim.v(bowl.pos.x, bowl.pos.y + 0.59 * bowl.scale, bowl.pos.z), 3.35 * bowl.scale);
    const times = [_]f32{ 0.17, 0.49, 0.86 };
    var strip = capture_image.Sheet.init(times.len, times.len, 384, 384);
    defer strip.deinit();
    for (times, 0..) |time, i| {
        g.time = time;
        try sceneTile(&strip, i, renderer, &g, camera, if (i == times.len - 1) vision.midnight else vision.noon, 0, looks, area);
    }
    try strip.save("brazier.png");
}

fn captureTorches(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = world.World{};
    defer yard.deinit();
    _ = try yard.add(.{ .kind = .standing_torch, .x = -1.1, .z = 0.65, .seed = 31 });
    _ = try yard.add(.{ .kind = .wall, .x = 1.1, .z = -0.28, .shape = .{ .w = 0.96, .d = 0.28, .top = 1.7 } });
    _ = try yard.add(.{ .kind = .wall_torch, .x = 1.1, .z = 0, .seed = 99 });
    var g = try sceneOn(renderer, &yard, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(4.2, 0, 2.7);
    g.time = 0.72;
    const camera = lookFrom(sim.v(1.5, 2.4, 6), sim.v(0.05, 0.78, 0.25), 2.6);
    try shot_scene.saveSceneAt(renderer, &g, camera, vision.midnight, g.time, looks, area, "torches.png");
}

fn captureGolem(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(-4, 0, 3);
    const foe = &g.foes[0];
    foe.* = .spawn(.golem, sim.zero);
    foe.face = sim.v(0, 0, 1);
    foe.blow = sim.GolemBlow.slam.index();
    const camera = lookFrom(sim.v(7, 5.1, 12), sim.v(0, 2.55, 1.4), 8.3);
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
            for (0..8) |_| g.fx.update(sim.tick, area);
        }
        if (night) g.fx = .{};
        try sceneTile(&strip, i, renderer, &g, camera, if (night) vision.midnight else vision.noon, 0, looks, area);
    }
    try strip.save("mud-golem-slam.png");
}

fn advanceTo(g: *sim.Game, elapsed: *usize, seconds: f32, area: *arena.Arena) void {
    const at = sim.ticksOf(seconds);
    for (elapsed.*..at) |_| g.update(.{}, area);
    elapsed.* = at;
}

fn captureGolemDash(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const distance = 3.8;
    g.pos = sim.zero;
    g.foes[0] = .spawn(.golem, sim.v(0, 0, -distance));
    g.foes[0].state = .chase;
    const dash = sim.tuning(.golem).dash.?;
    const punch = sim.golem_blows.get(.punch);
    const closes = dash.tell + (distance - punch.trigger) / dash.speed;
    const times = [_]f32{ dash.tell * 0.8, dash.tell + 0.14, closes + punch.tell * 0.75, closes + punch.tell + 0.05 };
    var strip = capture_image.Sheet.init(times.len, times.len, 400, 400);
    defer strip.deinit();
    const camera = lookFrom(sim.v(7, 4, 4), sim.v(0, 1.58, -1.65), 5.7);
    var elapsed: usize = 0;
    for (times, 0..) |time, i| {
        advanceTo(&g, &elapsed, time, area);
        try sceneTile(&strip, i, renderer, &g, camera, vision.noon, g.time, looks, area);
    }
    try strip.save("mud-golem-dash.png");
}

fn captureCentipede(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = try world.loadBundled(world.centipede_fixture);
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
        const target = watched.add(sim.v(0, 0.18, 0));
        const camera = lookFrom(target.add(sim.v(4.8, 7.4, 3.1)), target, 6.2);
        try sceneTile(&sheet, i, renderer, &g, camera, vision.noon, g.time, looks, area);
        switch (frame.after) {
            .none => {},
            .move => {
                g.pos = area.grounded(sim.v(4.2, 0, 5.7));
                g.velocity = sim.zero;
            },
            .wound => {
                foe.hp = 1;
                foe.centipede_motion.?.burrow_wait = 0;
            },
            .bleed => {
                g.traveler.ailments.bleed.start(sim.Centipede.blows.get(.bite).bleed.?);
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

fn captureCentipedeAttacks(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const attacks = [_]struct { blow: u8, frames: [6]f32 }{
        .{ .blow = sim.Centipede.index(.bite), .frames = .{ 0, 0.36, 0.70, 0.92, 0.99, 1.23 } },
        .{ .blow = sim.Centipede.index(.lunge), .frames = .{ 0, 0.38, 0.55, 0.70, 0.86, 1.12 } },
    };
    const columns = attacks[0].frames.len;
    var sheet = capture_image.Sheet.init(attacks.len * columns, columns, 460, 460);
    defer sheet.deinit();
    var detail = capture_image.Sheet.init(attacks.len * columns, columns, 460, 460);
    defer detail.deinit();
    const target = sim.v(0, 0.40, 1.4);
    const close = lookFrom(target.add(sim.v(4.4, 4.6, 4.7)), target, 6.8);
    for (attacks, 0..) |attack, row| {
        var g = sim.Game.fresh(area);
        defer g.deinit();
        const foe = try shot_scene.prepareCentipede(&g, area);
        g.pos = area.grounded(sim.v(1.45, 0, 2.2));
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

fn bridgeLanded(span: *const arena.bridge.Span, _: *const sim.Game) bool {
    return span.landed();
}

fn healed(foes: [2]*const sim.Foe, _: *const sim.Game) bool {
    for (foes) |f| if (f.hp != f.max_hp) return false;
    return true;
}

fn spineLaunched(_: void, g: *const sim.Game) bool {
    return g.spines.len > 0;
}

fn spineHit(_: void, g: *const sim.Game) bool {
    return g.traveler.hp < g.traveler.stats.maxHp();
}

fn captureSpitter(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(0, 0, 8);
    const foe = &g.foes[0];
    foe.* = .spawn(.spine_spitter, sim.zero);
    foe.state = .chase;
    const camera = lookFrom(sim.v(7.1, 4.8, 6.6), sim.v(0, 0.63, 1.6), 4.5);
    const impact_camera = lookFrom(sim.v(5.7, 4.8, 8.7), sim.v(0, 0.85, 4.85), 4.8);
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
    g.foes[0] = .spawn(.spine_spitter, sim.v(-0.95, 0, 0));
    g.foes[1] = .spawn(.slime, sim.v(0.9, 0, 0));
    const comparison = lookFrom(sim.v(3.6, 3.3, 6), sim.v(0, 0.59, 0), 3.3);
    try saveScene(renderer, &g, comparison, looks, area, "spine-spitter-slime.png");
}

fn captureGroundStains(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const spitter = @import("spine_spitter.zig");
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(0, 0, 8);

    const length = 32;
    var tail: ?fx.MucusPoint = null;
    for (0..length + 1) |i| {
        const angle = std.math.lerp(@as(f32, -1.1), 0.58, @as(f32, @floatFromInt(i)) / length);
        const pos = sim.v(2.5 * @sin(angle), 0, 1.1 - 2.5 * @cos(angle));
        const direction = sim.v(@cos(angle), 0, @sin(angle));
        tail = g.fx.mucus(tail, pos, direction, spitter.scale, sim.tuning(.spine_spitter).fluid, g.time, area);
        g.fx.update(0.06, area);
        g.time += 0.06;
        if (i == length) {
            g.foes[0] = .spawn(.spine_spitter, sim.offset(pos, direction, spitter.trail_offset));
            g.foes[0].face = direction;
        }
    }
    if (g.fx.next_stain != length) return error.BrokenMucusStreak;

    const fluids = std.enums.values(fx.Stain.Fluid);
    const stain_drops = [_]sim.V{ sim.v(0.08, 0.3, 0.85), sim.v(0.39, 0.4, 0.99), sim.v(0.18, 0.31, 1.23), sim.v(-0.04, 0.25, 1.05) };
    const spacing: f32 = 1.5;
    const span = spacing * @as(f32, @floatFromInt(fluids.len - 1));
    for (fluids, 0..) |fluid, column| {
        const x = spacing * @as(f32, @floatFromInt(column)) - span / 2;
        for (stain_drops, [_]f32{ 0.14, 0.10, 0.085, 0.05 }, 0..) |drop, size, i| {
            g.fx.particles[column * stain_drops.len + i] = .{
                .kind = fx.fluidKind(fluid),
                .pos = drop.add(sim.v(x, 0, 0)),
                .velocity = sim.v(0.1, -0.5, 0.08),
                .size = size,
                .life = 1,
                .max_life = 1,
            };
        }
    }
    for (0..sim.ticksOf(0.6)) |_| g.fx.update(sim.tick, area);
    if (g.fx.next_stain != length + fluids.len * stain_drops.len) return error.MissingSplashStains;
    const camera = lookFrom(sim.v(0, 5, 3), sim.v(0, 0, 0), @max(3.7, (span + 1.5) / render_target.windowAspect()));
    try saveScene(renderer, &g, camera, looks, area, "ground-stains.png");
}

fn captureRegalSlime(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(0, 0, 5.2);
    const regal = &g.foes[0];
    regal.* = .spawn(.regal_slime, sim.v(-0.8, 0, 0));
    regal.hp -= 20;
    const ally = &g.foes[1];
    ally.* = .spawn(.slime, sim.v(0.85, 0, 0.2));
    ally.hp -= 20;
    const camera = lookFrom(sim.v(2.7, 2.7, 5.4), sim.v(0, 0.69, 0), 3.3);
    try saveScene(renderer, &g, camera, looks, area, "regal-slime.png");
    try shot_scene.waitForTicks(&g, area, 120, [_]*const sim.Foe{ regal, ally }, healed, error.MissingRegalSlimeHeal);
    for (0..14) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "regal-slime-healing.png");
}

fn captureDeaths(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(-4, 0, 4);
    g.foes[0] = .spawn(.pib, sim.v(-1.6, 0, 0));
    g.foes[1] = .spawn(.golem, sim.v(1.8, 0, -0.5));
    for (g.foes[0..2]) |*foe| {
        foe.face = sim.v(0, 0, 1);
        foe.state = .windup;
        foe.setWindupProgress(0.5);
        foe.hp = 0;
    }
    const camera = lookFrom(sim.v(5, 5.5, 9), sim.v(0, 1, 0), 8);
    const ages = [_]f32{ 0, 0.15, 0.3, 0.5, 0.8, 1.5 };
    var strip = capture_image.Sheet.init(ages.len, 3, 450, 450);
    defer strip.deinit();
    for (ages, 0..) |age, i| {
        for (g.foes[0..2]) |*foe| foe.slain = age;
        try sceneTile(&strip, i, renderer, &g, camera, vision.noon, 0, looks, area);
    }
    try strip.save("foe-deaths.png");
}

fn capturePlayerDeath(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const presets = [_]retro.Filter{ .original, .vhs };
    const falls = [_]f32{ 0.075, 0.17, 0.7, 1 };
    const frames = 1 + falls.len + 2;
    var sheet = capture_image.Sheet.init(presets.len * frames, frames, 480, 270);
    defer sheet.deinit();
    for (presets, 0..) |preset, row| {
        var play = playing(looks);
        play.filter.selectPreset(preset);
        play.debug_options.remove(.performance);
        var g = sim.Game.fresh(area);
        defer g.deinit();
        g.clearFoes();
        g.vision.revealAll();
        driver.prime(&g, vision.noon, area);
        for (0..frames) |col| {
            switch (col) {
                0 => {},
                1...falls.len => {
                    g.traveler.hp = 0;
                    g.state = .dead;
                    try waitFor(&g, area, falls[col - 1], fallenTo, error.DeathCaptureMissedFall);
                },
                falls.len + 1 => {
                    g.rise(area);
                    g.clearFoes();
                    for (0..sim.ticksOf(0.075)) |_| g.update(.{}, area);
                },
                else => for (0..sim.ticksOf(0.15)) |_| g.update(.{}, area),
            }
            rl.beginDrawing();
            defer rl.endDrawing();
            _ = try draw(renderer, font, &g, vision.noon, false, &play, 0, .live, area);
            try sheet.addScreen(null, row * frames + col);
        }
    }
    try sheet.save("player-death.png");
}

fn pecking(_: void, g: *const sim.Game) bool {
    if (g.birds.len == 0) return false;
    const pose = g.birds.constSlice()[0].pose(g.time) orelse return false;
    return pose.peck > 0.9;
}

fn captureBirds(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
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

const editor_shots = std.enums.EnumFieldStruct(wardrobe.Model, ?[]const u8, @as(?[]const u8, null)){
    .ruins = "ruins-editor.png",
    .hero = "hero-editor.png",
    .floor = "ground-tile-editor.png",
    .bloat = "caustic-bloat-editor.png",
    .fire_imp = "fire-imp-editor.png",
    .mimic = "mimic-editor.png",
    .corruptor = "corruptor-editor.png",
    .spine_spitter = "spine-spitter-editor.png",
    .twinned_centipede = "twinned-centipede-editor.png",
    .regal_slime = "regal-slime-editor.png",
    .mother_lantern = "mother-lantern-editor.png",
    .larva = "larva-editor.png",
    .great_twinned_toad = "great-twinned-toad-editor.png",
    .bird = "bird-editor.png",
    .rat = "rat-editor.png",
    .crystalline_bud = "crystalline-bud-editor.png",
};

fn captureFinish(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var look = editor_look.Look{ .isolated = true, .orbit = .{ .yaw = -0.65, .pitch = 0.24 } };
    look.selectPanel(.finish);
    {
        rl.beginDrawing();
        defer rl.endDrawing();
        const preview = shot_check.PreviewProbe{ .viewer = viewer, .model = .hero, .orbit = look.orbit };
        try checkFinish(preview, .coat);
        var draft = looks;
        draft.coat.metalness = 165;
        draft.coat.shininess = 205;
        try viewer.draw(.hero, .coat, look.orbit, draft, false);
        editor_panel.drawLook(&look, draft, font);
        try capture_image.saveScreen("material-finish.png");
    }
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.vision.revealAll();
    const scene = SceneProbe{ .area = area, .renderer = renderer, .g = &g };
    try checkFinish(scene, .coat);
    try checkFinish(scene, .moss);
}

fn captureEditors(viewer: *Viewer, font: rl.Font, looks: Looks) !void {
    const models = std.enums.values(wardrobe.Model);
    var sheet = capture_image.Sheet.thumbnails(models.len);
    defer sheet.deinit();
    var model_ui = editor_look.Look{ .isolated = true };
    const draft = looks;
    for (models, 0..) |model, i| {
        model_ui.selectModel(model);
        rl.beginDrawing();
        defer rl.endDrawing();
        try viewer.draw(model, model_ui.slot, model_ui.orbit, draft, model_ui.shoot_detail);
        editor_panel.drawLook(&model_ui, draft, font);
        {
            const frame = try capture_image.readScreen();
            defer rl.unloadImage(frame);
            switch (model) {
                inline else => |m| if (comptime @field(editor_shots, @tagName(m))) |name| try capture_image.saveImage(frame, name),
            }
            sheet.addImage(frame, null, i);
        }
        if (model == .tree) {
            model_ui.slot = .leaves;
            inline for (.{ .{ editor_look.Panel.texture, "material-texture.png" }, .{ editor_look.Panel.variation, "material-variation.png" } }) |shot| {
                model_ui.selectPanel(shot[0]);
                try viewer.draw(model, model_ui.slot, model_ui.orbit, draft, false);
                editor_panel.drawLook(&model_ui, draft, font);
                try capture_image.saveScreen(shot[1]);
            }
            model_ui.selectPanel(.color);
        }
        // Use a responsive test dye since authored colors can be gray or have zero contrast.
        const preview = shot_check.PreviewProbe{ .viewer = viewer, .model = model, .orbit = model_ui.orbit };
        if (model == .floor) {
            try shot_check.checkFloorPatterns(preview);
            for (model.parts()) |part| {
                var tile = preview;
                tile.part = part;
                const normal = try tile.hash(.{});
                if (normal == try tile.hash(shot_check.PartEdit.invert_red.apply(part).?)) return error.InactivePreviewPart;
                const other: wardrobe.Part = if (part == .moss) .dirt else .moss;
                if (normal != try tile.hash(shot_check.PartEdit.invert_red.apply(other).?)) return error.UnselectedPreviewPart;
            }
            continue;
        }
        const normal = try preview.hash(.{});
        if (normal != try preview.hash(.{})) return error.UnstablePreview;
        try shot_check.expectPartsRespond(preview, model, normal, .vary, "Variation", error.InactiveVariation);
        try shot_check.expectPartsRespond(preview, model, normal, .invert_red, "Preview dye", error.InactivePreviewPart);
    }
    try sheet.save("model-editor.png");
}

fn captureGenerators(viewer: *Viewer, font: rl.Font, looks: Looks) !void {
    const Model = wardrobe.Model;
    const canopy = generation.Tree{ .branching = .whorled, .leaf_shape = .fan, .arrangement = .whorled, .crown = .spreading };
    const samples = [_]struct { model: Model, detail: bool = false, recipes: generation.Recipes }{
        .{ .model = .tree, .recipes = .{ .tree = canopy } },
        .{ .model = .tree, .detail = true, .recipes = .{ .tree = canopy } },
        .{ .model = .tree, .detail = true, .recipes = .{ .tree = .{ .leaf_shape = .lobed, .arrangement = .opposite } } },
        .{ .model = .tree, .detail = true, .recipes = .{ .tree = .{ .leaf_shape = .lance, .arrangement = .alternate, .crown = .weeping } } },
        .{ .model = .snag, .recipes = .{ .snag = .{ .crown = .splintered, .limbs = .reaching, .trunk = .leaning, .roots = .buttressed } } },
        .{ .model = .grass, .recipes = .{ .grass = .{ .tuft = .clumps, .blade = .broad, .bend = .arching, .arrangement = .swept } } },
        .{ .model = .flowers, .recipes = .{ .flowers = .{ .petal_shape = .pointed, .bloom_size = .large } } },
        .{ .model = .flowers, .recipes = .{ .flowers = .{ .petal_shape = .rounded, .bloom_size = .large } } },
        .{ .model = .flowers, .recipes = .{ .flowers = .{ .petal_shape = .notched, .bloom_size = .large } } },
        .{ .model = .mother_lantern, .recipes = .{} },
        .{ .model = .mother_lantern, .recipes = .{ .mother_lantern = .{ .neck = .craning, .head = .heavy, .antennae = .lush, .legs = .massive, .claws = .heavy, .tail = .ringed, .bulbs = .swollen, .wear = .ruined, .seed_variation = 7 } } },
        .{ .model = .mother_lantern, .recipes = .{ .mother_lantern = .{ .neck = .short, .head = .narrow, .antennae = .sparse, .legs = .spindly, .claws = .slender, .tail = .gaunt, .bulbs = .smooth, .wear = .worn, .seed_variation = 3 } } },
    };
    var sheet = capture_image.Sheet.thumbnails(samples.len);
    defer sheet.deinit();
    var model_ui = editor_look.Look{ .isolated = true };
    var draft = looks;
    for (samples, 0..) |sample, i| {
        model_ui.selectModel(sample.model);
        model_ui.selectGenerator();
        model_ui.shoot_detail = sample.detail;
        model_ui.orbit.pitch = if (sample.detail) editor_look.leaf_spray_pitch else 0.26;
        draft.generators = sample.recipes;
        rl.beginDrawing();
        defer rl.endDrawing();
        try viewer.draw(sample.model, model_ui.slot, model_ui.orbit, draft, sample.detail);
        editor_panel.drawLook(&model_ui, draft, font);
        try sheet.addScreen(null, i);
    }
    try sheet.save("model-generators.png");
}

fn captureBloat(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var scene = sim.Game.fresh(area);
    defer scene.deinit();
    scene.clearFoes();
    scene.foes[0] = .spawn(.bloat, sim.v(scene.pos.x, 0, scene.pos.z - 1.15));
    scene.foes[1] = .spawn(.bloat, sim.v(scene.pos.x + 3.25, 0, scene.pos.z - 1));
    try capture(renderer, font, &scene, vision.morning, play, "caustic-bloat.png", area);
    scene.foes[0].pos.y = scene.pos.y;
    scene.update(.{ .attack = true, .aim = sim.v(0, 0, -1) }, area);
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
    scene.foes[0] = .spawn(.bloat, sim.v(-1.8, 0, scene.pos.z - 0.6));
    scene.foes[1] = .spawn(.bloat, sim.v(1.8, 0, scene.pos.z - 4.55));
    try capture(renderer, font, &scene, vision.midnight, play, "caustic-bloat-night.png", area);
}

fn captureHighBloat(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var scene = sim.Game.with(.{ .pos = try fixtureSpot(sim.zero, area) }, area);
    defer scene.deinit();
    scene.clearFoes();
    scene.foes[0] = .spawn(.bloat, scene.pos.add(sim.v(2.1, 2.8, -0.55)));
    scene.update(.{ .toggle_lock = true }, area);
    for (0..20) |_| scene.update(.{}, area);
    if (scene.target != 0 or scene.motion.look_up <= 0) return error.HighBloatLockMissing;
    try capture(renderer, font, &scene, vision.noon, play, "lock-on-high-bloat.png", area);
    const target = scene.pos.add(sim.v(0.9, 2.55, -0.3));
    const detail = lookFrom(target.add(sim.v(3, 3.1, 6)), target, 5.9);
    driver.prime(&scene, vision.noon, area);
    try saveScene(renderer, &scene, detail, play.looks, area, "high-bloat-facing.png");
}

fn captureMenus(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.fresh(area);
    defer g.deinit();
    try capture(renderer, font, &g, vision.morning, .{ .looks = looks }, "menu.png", area);
    var ui = menu.State{ .looks = looks, .screen = .paused, .selected = .debug, .filter = retro.Settings.fromPreset(.crt) };
    var fade = play_view.MenuFade{};
    defer fade.deinit();
    area.applyTrunks(looks.generators);
    driver.prime(&g, vision.late_night, area);
    hud.resetTransitions();
    inline for (.{ "pause-in.png", "pause.png", "pause-out.png", "pause-resumed.png" }, 0..) |name, i| {
        rl.beginDrawing();
        defer rl.endDrawing();
        if (i == 2) ui.screen = .playing;
        const opening = fade.begin(.from(&ui));
        _ = try draw(renderer, font, &g, vision.late_night, false, &ui, g.time, if (opening) .{ .opening = &fade } else .live, area);
        fade.finish(hud.ui_fade / 2);
        if (i == 1) {
            for ([_]?rl.RenderTexture2D{ fade.outgoing.target, fade.latest.target }) |snapshot| {
                const target = snapshot orelse return error.MissingMenuSnapshot;
                if (target.texture.id == 0 or target.depth.id != 0) return error.InvalidMenuSnapshot;
            }
        }
        try capture_image.saveScreen(name);
    }
    try capture(renderer, font, &g, vision.morning, .{ .looks = looks, .screen = .filters, .filter = retro.Settings.fromPreset(.default) }, "filters.png", area);
    try capture(renderer, font, &g, vision.late_night, .{ .looks = looks, .screen = .controls, .return_to = .paused }, "controls.png", area);
}

fn capturePlayScenes(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, play: menu.State, area: *arena.Arena) !void {
    const slime = try shot_scene.fixtureSpawn(.slime, area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var scene = try g.clone();
    defer scene.deinit();
    scene.traveler.stamina = 0;
    scene.update(.{ .attack = true }, area);
    try capture(renderer, font, &scene, vision.morning, play, "stamina-denied.png", area);
    restage(&scene, try g.clone());
    scene.update(.{ .toggle_lock = true }, area);
    for (0..45) |_| scene.update(.{ .move = sim.v(-1, 0, 0) }, area);
    try capture(renderer, font, &scene, vision.morning, play, "lock-on.png", area);
    restage(&scene, try g.clone());
    scene.update(.{ .attack = true, .aim = sim.v(1, 0, 0) }, area);
    try waitFor(&scene, area, {}, slashLanded, error.SlashCaptureStuckInSwing);
    try capture(renderer, font, &scene, vision.morning, play, "slash.png", area);
    restage(&scene, try g.clone());
    scene.pos = sim.v(0, 0, 0);
    scene.foes[slime].pos = sim.v(4.84, 0, 0);
    try capture(renderer, font, &scene, vision.midnight, play, "lantern-edge-night.png", area);
    var explored = sim.Game.with(.{ .pos = try fixtureSpot(sim.v(1.4, 0, -4.6), area) }, area);
    defer explored.deinit();
    explored.vision.reveal(sim.v(0, 0, -10), area);
    try capture(renderer, font, &explored, vision.midnight, play, "fog-of-war.png", area);
    var lens = play;
    lens.filter = .{};
    lens.filter.set(.depth_blur, 0.8);
    lens.filter.set(.bloom, 0.75);
    lens.filter.set(.vignette, 0.45);
    try capture(renderer, font, &scene, vision.afternoon, lens, "lens.png", area);
    restage(&scene, sim.Game.with(.{ .pos = try fixtureSpot(sim.v(6.8, 0, 2.2), area) }, area));
    for (0..18) |_| scene.update(.{ .move = sim.v(-0.55, 0, 0.75) }, area);
    try capture(renderer, font, &scene, vision.morning, play, "hero-in-game.png", area);
    restage(&scene, sim.Game.with(.{ .pos = try fixtureSpot(shot_scene.grove_view, area) }, area));
    scene.clearFoes();
    try capture(renderer, font, &scene, vision.morning, play, "grove.png", area);
    var edited = play;
    edited.looks.generators = .{
        .tree = .{ .branching = .opposite_pairs, .leaf_shape = .lobed, .arrangement = .opposite, .crown = .spreading },
        .grass = .{ .tuft = .clumps, .bend = .arching },
        .snag = .{ .trunk = .leaning, .crown = .splintered },
    };
    try capture(renderer, font, &scene, vision.morning, edited, "grove-edited.png", area);
    restage(&scene, sim.Game.fresh(area));
    scene.clearFoes();
    const attacker = &scene.foes[0];
    attacker.* = .spawn(.pib, sim.v(1.2, 0, 2.5));
    attacker.state = .windup;
    attacker.timer = 0.22;
    attacker.face = calc.dirXZ(attacker.pos, scene.pos);
    const walker = &scene.foes[1];
    walker.* = .spawn(.pib, sim.v(-1.6, 0, 2.6));
    walker.stride = 0.9;
    walker.face = sim.v(0.6, 0, 0.8);
    try capture(renderer, font, &scene, vision.morning, play, "pib.png", area);
    restage(&scene, sim.Game.fresh(area));
    scene.clearFoes();
    scene.foes[0] = .spawn(.slime, sim.v(1.2, 0, 2.3));
    scene.foes[0].face = calc.dirXZ(scene.foes[0].pos, scene.pos);
    scene.foes[0].state = .windup;
    scene.foes[0].timer = 0.25;
    scene.foes[1] = .spawn(.slime_half, sim.v(-1.5, 0, 2.6));
    scene.foes[1].state = .chase;
    scene.foes[1].stride = 1.4;
    scene.foes[1].face = sim.v(0.6, 0, 0.8);
    scene.foes[2] = .spawn(.slime_quarter, sim.v(-0.4, 0, 1.7));
    scene.traveler.ailments.poison = .{ .remaining = 2, .tuning = sim.tuning(.slime_quarter).poison.? };
    for (0..6) |_| scene.fx.burst(.spore, scene.foes[0].pos, sim.zero, 1, 0.2);
    scene.fx.burst(.goo, scene.foes[2].pos, sim.v(1, 0, 0), 6, 0.6);
    try capture(renderer, font, &scene, vision.morning, play, "slime.png", area);
    const splash_at = scene.foes[2].pos;
    for ([_]fx.Kind{ .goo, .mud, .blood, .violet_spore }, 0..) |kind, row| for (0..6) |i| {
        const k: f32 = @floatFromInt(i);
        scene.fx.particles[row * 6 + i] = .{
            .kind = kind,
            .pos = sim.v(splash_at.x - 0.9 + 0.36 * k, splash_at.y + 0.35 + 0.3 * @as(f32, @floatFromInt(row)), splash_at.z + 0.6),
            .velocity = sim.v(0.8 * k, 1.5 - 0.6 * k, 0.3),
            .size = if (kind == .violet_spore) 0.05 else 0.16,
            .life = 0.8,
            .max_life = 1,
            .seed = 1.3 * k + 0.7 * @as(f32, @floatFromInt(row)),
        };
    };
    scene.vision.revealAll();
    var splash_camera = play_camera.at(splash_at, 3);
    splash_camera.target.y += 0.5;
    try saveScene(renderer, &scene, splash_camera, looks, area, "slime-particles.png");
    const arch = try shot_scene.firstRuin(.arch, false, area);
    restage(&scene, sim.Game.with(.{ .pos = sim.v(arch.x - arch.w + 0.3, 0, arch.z - arch.d - 0.45) }, area));
    scene.clearFoes();
    try capture(renderer, font, &scene, vision.morning, play, "hidden-hero.png", area);
    const broken_arch = try shot_scene.firstRuin(.arch, true, area);
    scene.pos = sim.v(broken_arch.x, 0, broken_arch.z + 2.5);
    try capture(renderer, font, &scene, vision.noon, play, "broken-arch.png", area);
    const trunk = try shot_scene.firstTree(false, area);
    scene.pos = sim.v(trunk.x, 0, trunk.z + 2.5);
    try capture(renderer, font, &scene, vision.noon, play, "trunk-blocker.png", area);
    inline for (comptime std.enums.values(retro.Filter)) |preset| {
        const suffix = switch (preset) {
            .original => "day",
            .game_boy => "game-boy",
            .hard_pixel => "hard-pixel",
            else => @tagName(preset),
        };
        try capture(renderer, font, &g, vision.morning, .{ .looks = looks, .screen = .playing, .filter = retro.Settings.fromPreset(preset) }, "filter-" ++ suffix ++ ".png", area);
    }
    try capture(renderer, font, &g, vision.late_night, play, "night.png", area);
    const duel = struct {
        fn stage(game: *sim.Game, foe: usize) void {
            game.pos = sim.v(-0.5, 0, 0.9);
            game.foes[foe].pos = sim.v(0.5, 0, 0);
        }
    };
    duel.stage(&g, slime);
    const aim = calc.dirXZ(g.pos, g.foes[slime].pos);
    g.update(.{ .heavy = true, .aim = aim }, area);
    for (0..120) |_| {
        g.update(.{ .aim = aim }, area);
        if (g.foes[slime].hp < g.foes[slime].max_hp) break;
    }
    if (g.foes[slime].hp == g.foes[slime].max_hp) return error.HeavyCaptureMissed;
    for (0..5) |_| g.update(.{}, area);
    try capture(renderer, font, &g, vision.afternoon, play, "heavy-impact.png", area);

    restage(&g, sim.Game.fresh(area));
    duel.stage(&g, slime);
    for (0..150) |_| {
        const incoming = g.foes[slime].state == .windup and g.foes[slime].timer < 0.08;
        g.update(.{ .aim = calc.dirXZ(g.pos, g.foes[slime].pos), .parry = incoming and g.current.action == .idle }, area);
        if (g.feel.feedback == .parry) break;
    }
    if (g.feel.feedback != .parry) return error.ParryCaptureMissed;
    for (0..9) |_| g.update(.{}, area);
    try capture(renderer, font, &g, vision.evening, play, "parry.png", area);
}
