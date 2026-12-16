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

const Viewer = @import("hero_view.zig").Viewer;
const checkFinish = shot_check.checkFinish;
const SceneProbe = shot_check.SceneProbe;
const checkReflection = shot_check.checkReflection;
const harness_wait = shot_scene.harness_wait;
const fixtureSpot = shot_scene.fixtureSpot;
const step = shot_scene.step;
const restage = shot_scene.restage;
const capture = shot_scene.capture;
const sceneOn = shot_scene.sceneOn;
const lookFrom = shot_scene.lookFrom;
const reloadFixture = shot_scene.reloadFixture;
const drawScene = shot_scene.drawScene;
const saveScene = shot_scene.saveScene;
const Looks = wardrobe.Looks;
const EditorSession = @import("editor_session.zig").Session;
const frame_dt = driver.frame_dt;
const cameraFor = play_view.cameraFor;
const draw = play_view.draw;
const playing = play_view.playing;

const menu_frames = 96;
const menu_margin = 8;

pub fn run(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    try capture_image.prepare();
    try step(captureFoeIdles, .{ renderer, looks, area });
    try step(captureSoulBud, .{ renderer, font, looks, area });
    try step(shot_check.checkInteractableLooks, .{ renderer, area });
    try step(shot_check.checkGroundUpload, .{ renderer, area });
    try step(captureFinish, .{ renderer, viewer, font, looks, area });
    try step(checkReflection, .{ renderer, area, .murkwater, .pond });
    try step(checkReflection, .{ renderer, area, .clear, .puddle });
    try step(checkReflection, .{ renderer, area, .murkwater, .puddle });
    try step(captureWarp, .{font});
    try step(captureCentipede, .{ renderer, looks, area });
    try step(shot_ground.captureSnagShadows, .{ renderer, looks, area });
    try step(shot_ground.captureWeather, .{ renderer, font, looks, area });
    try step(capturePlayerDeath, .{ renderer, font, looks, area });
    try step(captureCrystal, .{ renderer, looks, area });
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
    try step(captureSoulGrove, .{ renderer, font, looks, area });
    try step(captureChests, .{ renderer, viewer, font, looks, area });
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
    try step(capturePlayScenes, .{ renderer, font, looks, play, area });
    try step(captureEditors, .{ viewer, font, looks });
    try step(captureGenerators, .{ viewer, font, looks });
    try step(captureMapEditor, .{ renderer, viewer, font, looks, area });
    return step(Viewer.captureMotion, .{ viewer, font, looks });
}

fn captureFoeIdles(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{};
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.weather = .clearSkies(shot_scene.weather_seed);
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
            .golem => .{ 1.30, 4.2 },
            .spine_spitter => .{ 0.5, 2.5 },
            .twinned_centipede => .{ 0.60, 5.4 },
            else => unreachable,
        };
        g.pos = distant;
        g.foes[0] = .spawn(kind, sim.zero);
        const foe = &g.foes[0];
        if (kind == .twinned_centipede) foe.centipede_motion = .init(foe, area);
        const target = sim.v(0, camera_height, 0);
        const camera = lookFrom(target.add(sim.v(2.4, 1.65, 5.4)), target, field);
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
            } else if ((kind == .spine_spitter or kind == .bloat) and column >= 2) {
                foe.state = .chase;
                foe.idle_weight = if (column == 2) 0.5 else 0;
            }
            rl.beginDrawing();
            defer rl.endDrawing();
            try drawScene(renderer, &g, camera, if (kind == .regal_slime) vision.midnight else vision.noon, g.time, looks, area);
            try sheet.addScreen(capture_image.squareView(), row * frames + column);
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
    driver.beginNewGame(&g, &map, start, phase, area);
    g.weather = if (area.hasShowers()) .showers(shot_scene.weather_seed) else .clearSkies(shot_scene.weather_seed);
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
            try saveCaveIn("cave-in-roll.png", renderer, viewer, font, looks, &g, phase, &map, area);
            rolling = true;
        }
        if (landed_at == null and area.boulderState(boulders) == .landed) landed_at = g.time;
        if (!impact) if (landed_at) |at| {
            if (g.time - at >= 0.05) {
                try saveCaveIn("cave-in-impact.png", renderer, viewer, font, looks, &g, phase, &map, area);
                impact = true;
            }
        };
        if (g.script.active) {
            g.script.fade = 0.55;
            try saveCaveIn("cave-in-reaction.png", renderer, viewer, font, looks, &g, phase, &map, area);
            return if (rolling and impact) {} else error.MissingCaveInFrame;
        }
    }
    return error.MissingCaveInReaction;
}

fn saveCaveIn(comptime name: []const u8, renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, g: *sim.Game, phase: f32, map: *const world.World, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    _ = try draw(renderer, font, g, phase, false, &playing(looks), g.time, .live, area);
    @import("dialog_view.zig").draw(&g.script, &map.script, viewer, looks, font, false, false);
    try capture_image.saveScreen(name);
}

fn captureDialogue(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.fixtureName("dialogue"));
    defer map.deinit();
    var staged = try sceneOn(renderer, &map, area, false);
    staged.deinit();
    defer reloadFixture(renderer, area);
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, world.fixtureName("dialogue"), renderer, looks, area, false);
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
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.noon, false, &playing(looks), 0, .live, area);
        @import("dialog_view.zig").draw(&g.script, &map.script, viewer, looks, font, false, false);
        try capture_image.saveScreen(filename);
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
    for (0..sim.ticksOf(harness_wait)) |_| {
        if (g.held_main.item == .bow and g.held_main.opacity >= 1) break;
        g.update(.{}, area);
    } else return error.BowCaptureMissedSwap;
    try capture(renderer, font, &g, vision.morning, play, "bow-equipped.png", area);
    g.update(.{ .attack = true }, area);
    while (g.shots.len == 0 and g.current.action == .quick_shot) g.update(.{}, area);
    if (g.shots.len == 0) return error.BowCaptureMissedRelease;
    try capture(renderer, font, &g, vision.morning, play, "bow-quick-shot.png", area);
    for (0..sim.ticksOf(harness_wait)) |_| {
        if (g.current.action == .idle) break;
        g.update(.{}, area);
    } else return error.BowCaptureMissedRecovery;
    g.update(.{ .heavy = true }, area);
    while (g.bowGlint() < 0.9 and g.current.action == .charged_shot) g.update(.{}, area);
    if (g.bowGlint() < 0.9) return error.BowCaptureMissedGlint;
    try capture(renderer, font, &g, vision.morning, play, "bow-charged-twinkle.png", area);
}

fn captureProgression(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = try fixtureSpot(shot_scene.crowd_spot, area), .face = sim.v(1, 0, 0) }, area);
    defer g.deinit();
    g.clearFoes();
    var character = sim.progression.Character{ .souls = 75, .memorized = .firebolt };
    character.loadout.put(.right, 0, .staff);
    const path = [_]sim.progression.NodeId{
        .strength, .vitality, .fortitude, .hardy, .mending,
        .dexterity, .sure_footed, .light_step, .open_stride, .tumble, .quickstep, .soft_landing, .slipstream,
        .intelligence, .living_vessel, .conservation, .font, .deep_well, .channel, .economy, .wellspring,
    };
    character.tree.unspent = path.len + 1;
    for (path) |id| if (!character.tree.allocate(id)) return error.ProgressionFixture;
    g.restoreCharacter(character);
    driver.prime(&g, vision.morning, area);
    var ui = playing(looks);
    ui.screen = .character;
    ui.character.opacity = 1;
    try capture(renderer, font, &g, vision.morning, ui, "tome-stats.png", area);
    g.resting = .{ .crystal = 0, .from = g.pos, .seat = g.pos, .face_from = g.face, .face_to = g.face, .age = 3, .renewed = true };
    ui.character.page = .crystal;
    try capture(renderer, font, &g, vision.morning, ui, "crystal-menu.png", area);
    ui.character.page = .spells;
    ui.character.memory_pick = true;
    ui.character.memory_row = 1;
    try capture(renderer, font, &g, vision.morning, ui, "crystal-memory.png", area);
    ui.character.memory_pick = false;
    ui.character.page = .flasks;
    try capture(renderer, font, &g, vision.morning, ui, "crystal-flasks.png", area);
    ui.character.page = .waits;
    try capture(renderer, font, &g, vision.morning, ui, "crystal-wait.png", area);
    ui.character.page = .passives;
    ui.character.focus = .mending;
    try capture(renderer, font, &g, vision.morning, ui, "progression-tree.png", area);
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

// Bundled maps only: an empty store hides the owner's saved maps from the overview.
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
        var w = try warp_view.Warp.open(name, &map, ground, .{ map.start.x, map.start.z }, .{ .root = root }, pad);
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
    const size = render_target.windowPixels();
    const marker = play.filter.projectWorld(sim.v(x, ground.surfaceY(x, z), z), camera, size);
    const hit = @import("pick.zig").mapGroundHit(play.filter.rayAt(camera, marker, size), ground) orelse return error.CoordinateMarkerMissed;
    if (rl.math.vector3Distance(hit, sim.v(x, ground.surfaceY(x, z), z)) > 0.03) return error.CoordinateMarkerMismatch;
    const crown = @import("pick.zig").placementBound(ground.seat(tree)).center;
    const pointer = play.filter.projectWorld(crown, camera, render_target.windowPixels());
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
    const crop = rl.Rectangle.init(head.x * view.scale, head.y * view.scale, head.width * view.scale, head.height * view.scale);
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
    for (0..sim.ticksOf(arena.bridge.fall_time)) |_| {
        g.update(.{}, area);
        if (area.bridges()[reachable.bridge].landed()) break;
    } else return error.BridgeDidNotLand;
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
            if (before.width != frame.width or before.height != frame.height) return error.CaptureSizeChanged;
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
    g.tips.dodge = .{ .seen = true, .active = true, .opacity = 1 };
    inline for (.{ "dodge-keyboard.png", "dodge-controller.png" }, 0..) |name, i| {
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.noon, i == 1, &play, g.time, .live, area);
        try capture_image.saveScreen(name);
    }
    g.tips.dodge = .{};
    g.hp = g.stats.maxHp() / 2;
    g.tips.damage = .{ .seen = true, .active = true, .opacity = 1 };
    try capture(renderer, font, &g, vision.noon, play, "damage-life-flask.png", area);
    g.selected_flask = .mana;
    try capture(renderer, font, &g, vision.noon, play, "damage-switch-flask.png", area);
    g.tips.damage = .{};
    g.selected_flask = .life;
    g.update(.{ .drink_flask = true }, area);
    for (0..sim.ticksOf(hero_action.drink_time / 2)) |_| g.update(.{}, area);
    const eye = g.pos.add(sim.v(2.5, 1.9, 4));
    const camera = lookFrom(eye, g.pos.add(sim.v(0, 1.1, 0)), 2.4);
    try saveScene(renderer, &g, camera, looks, area, "drinking-life-flask.png");
    g.motion.look_up = 0.5;
    try saveScene(renderer, &g, camera, looks, area, "drinking-looking-up.png");
}

fn captureEquipmentHud(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .loadout = sim.progression.Loadout{ .left = .{ .bow, .empty } } }, area);
    defer g.deinit();
    g.clearFoes();
    g.souls = 120;
    g.arrows = 24;
    g.time = 1;
    var toast = loot_model.LootNotices.Entry.init(.cracked_soul, 0);
    toast.count = 3;
    try g.loot_notices.toasts.append(toast);
    try g.loot_notices.toasts.append(.init(.sword, 0.25));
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
            g.selected_flask = .mana;
            for (0..sim.ticksOf(0.4)) |_| g.update(.{}, area);
        }
    }
    g.feel.stamina_flash = sim.stamina_flash_time * 0.65;
    g.feel.mana_flash = sim.stamina_flash_time * 0.65;
    try capture(renderer, font, &g, vision.noon, ui, "hud-resource-flash.png", area);
}

fn captureCaves(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var cliffs = try world.loadBundled(world.cave_fixture);
    defer cliffs.deinit();
    try renderer.loadMap(&cliffs, area);
    defer reloadFixture(renderer, area);
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    const vine_index = for (g.caves.constSlice(), 0..) |cave, i| {
        if (cave.at.kind == .vine_cave) break i;
    } else return error.FixtureMissingCaves;
    g.pos = area.grounded(g.caves.constSlice()[vine_index].at.point(0.74, 0, 1.2));
    driver.prime(&g, vision.noon, area);
    const play = playing(looks);
    try capture(renderer, font, &g, vision.noon, play, "cave-cliff.png", area);
    g.update(.{ .interact = true }, area);
    if (!g.script.active) return error.FixtureCaveUnreachable;
    {
        rl.beginDrawing();
        defer rl.endDrawing();
        g.script.fade = 1;
        _ = try draw(renderer, font, &g, vision.noon, false, &play, g.time, .live, area);
        @import("dialog_view.zig").draw(&g.script, &cliffs.script, viewer, looks, font, false, false);
        try capture_image.saveScreen("cave-vines-inspected.png");
    }
    g.script.choose(&cliffs.script, 0);
    g.script.fade = 0;
    inline for (.{ "sword-found.png", "sword-equipped-left.png", "sword-equipped-right.png" }, 0..) |name, i| {
        rl.beginDrawing();
        defer rl.endDrawing();
        g.tips.sword = .{ .active = true, .opacity = 1, .hand = if (i == 0) null else if (i == 1) .left else .right };
        var character = sim.progression.Character.new_game;
        character.gear_access = .sword;
        if (g.tips.sword.hand) |hand| character.loadout.put(hand, 0, .sword);
        g.restoreCharacter(character);
        _ = try draw(renderer, font, &g, vision.noon, i != 2, &play, g.time, .live, area);
        try capture_image.saveScreen(name);
    }
    g.tips.sword = .{};
    g.restoreCharacter(.{});
    const vines = &g.caves.slice()[vine_index];
    vines.hp = 0;
    vines.hit = g.time;
    g.time += sim.cave_model.vine_fade / 2;
    try capture(renderer, font, &g, vision.noon, play, "cave-vines-fading.png", area);
    g.update(.{ .interact = true }, area);
    if (g.cave_request != vine_index) return error.FixtureCaveUnreachable;
    var travel = @import("cave_travel.zig").Travel{};
    defer travel.deinit();
    travel.begin(&g);
    for (0..10) |_| _ = travel.step(&g, frame_dt, vision.noon, &cliffs, world.cave_fixture, .{ .root = null }, renderer, area);
    try captureCurtain(renderer, font, &g, play, &travel, "cave-fade-out.png", area);
    for (0..20) |_| _ = travel.step(&g, frame_dt, vision.noon, &cliffs, world.cave_fixture, .{ .root = null }, renderer, area);
    if (!area.underground()) return error.FixtureCaveTravelFailed;
    try captureCurtain(renderer, font, &g, play, &travel, "cave-fade-in.png", area);
    try capture(renderer, font, &g, vision.noon, play, "cave-interior.png", area);
}

fn captureCurtain(renderer: *lighting.Renderer, font: rl.Font, g: *const sim.Game, play: menu.State, travel: *const @import("cave_travel.zig").Travel, comptime name: []const u8, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    _ = try draw(renderer, font, g, vision.noon, false, &play, g.time, .live, area);
    travel.draw(font);
    try capture_image.saveScreen(name);
}

fn captureSoulGrove(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var meadow = world.World{};
    defer meadow.deinit();
    meadow.start.z = 1.8;
    _ = try meadow.add(.{ .kind = .cracked_soul, .x = 2.7, .z = 0.4 });
    _ = try meadow.add(.{ .kind = .tree, .x = -3, .z = 0.8, .seed = 131, .style = .{ .tree = .{ .trunk_height = .tall, .bough_height = .high } } });
    _ = try meadow.add(.{ .kind = .bush, .x = 3.2, .z = -1.5, .seed = 131, .style = .{ .tree = .{ .bough_height = .low } } });
    var g = try sceneOn(renderer, &meadow, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.time = vision.TerrainFade.seconds;
    try capture(renderer, font, &g, vision.noon, playing(looks), "bush-and-tree.png", area);
    try capture(renderer, font, &g, vision.midnight, playing(looks), "cracked-soul.png", area);
    try saveScene(renderer, &g, play_camera.at(sim.v(2.7, 0.4, 0.4), 2.2), looks, area, "cracked-soul-close.png");
}

fn captureChests(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var camp = world.World{};
    defer camp.deinit();
    camp.start.z = 1.6;
    _ = try camp.add(.{ .kind = .chest, .x = -1.3, .z = -0.4, .yaw = 15 });
    var starting_loot = sim.Loot.one(.sword);
    starting_loot.set(.arrows, 12);
    _ = try camp.add(.{ .kind = .chest, .x = 1.3, .z = -0.4, .yaw = -20, .loot = starting_loot });
    for ([_]sim.Item{ .sword, .cracked_soul, .cracked_soul }, 0..) |item, i| {
        _ = try camp.add(.{ .kind = .chest, .x = 15 + 2 * @as(f32, @floatFromInt(i)), .z = -8, .loot = .one(item) });
    }
    var extra_x: f32 = 11;
    for (std.enums.values(sim.Item)) |item| {
        if (item == .sword or item == .cracked_soul) continue;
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
        g.tips.sword = .{};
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
        inline for (.{ g.loot_notices.popups.constSlice(), g.loot_notices.toasts.constSlice() }) |stack| {
            if (stack.len != loot_model.LootNotices.item_count) return error.MissingLootNotice;
            for (stack) |notice| if (notice.opacity(g.loot_notices.time) == 0) return error.MissingLootNotice;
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

fn captureSoulBud(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{};
    defer map.deinit();
    map.start.x = -3;
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.weather = .clearSkies(shot_scene.weather_seed);
    g.pos = sim.zero;
    g.souls = 40;
    g.hp = 0;
    g.update(.{}, area);
    const bud = g.localBud() orelse return error.MissingSoulBud;
    var sheet = capture_image.Sheet.init(4, 4, 400, 400);
    defer sheet.deinit();
    const camera = lookFrom(sim.v(3.2, 2.8, 5), sim.v(-0.25, 0.7, 0), 3.35);
    for (0..4) |i| {
        switch (i) {
            0 => {
                g.rise(area);
                g.pos = sim.v(-1.05, 0, 0.3);
                g.time = bud.born + 0.22;
            },
            1 => g.time = bud.born + 0.65,
            2 => {
                g.update(.{ .interact = true }, area);
                if (g.souls != 40) return error.MissedSoulRecovery;
                g.time += 0.18;
            },
            else => g.time += 0.5,
        }
        rl.beginDrawing();
        defer rl.endDrawing();
        try drawScene(renderer, &g, camera, vision.noon, g.time, looks, area);
        try sheet.addScreen(capture_image.squareView(), i);
        if (i == 1) {
            var play = playing(looks);
            play.debug_options.remove(.performance);
            inline for (.{ false, true }) |pad| {
                hud.resetTransitions();
                _ = try draw(renderer, font, &g, vision.noon, pad, &play, g.time, .live, area);
                try capture_image.saveScreen(if (pad) "crystal-bud-controller.png" else "crystal-bud-keyboard.png");
            }
        }
    }
    try sheet.save("crystal-bud.png");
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
        rl.beginDrawing();
        defer rl.endDrawing();
        try drawScene(renderer, &g, camera, frame.phase, g.time, looks, area);
        try strip.addScreen(capture_image.squareView(), i);
    }
    try strip.save("crystal.png");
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
        rl.beginDrawing();
        defer rl.endDrawing();
        try drawScene(renderer, &g, camera, if (i == times.len - 1) vision.midnight else vision.noon, 0, looks, area);
        try strip.addScreen(capture_image.squareView(), i);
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
    rl.beginDrawing();
    defer rl.endDrawing();
    try drawScene(renderer, &g, camera, vision.midnight, g.time, looks, area);
    try capture_image.saveScreen("torches.png");
}

fn captureGolem(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = world.World{};
    defer yard.deinit();
    var g = try sceneOn(renderer, &yard, area, true);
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
    const crop = capture_image.squareView();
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
        rl.beginDrawing();
        defer rl.endDrawing();
        if (night) g.fx = .{};
        try drawScene(renderer, &g, camera, if (night) vision.midnight else vision.noon, 0, looks, area);
        try strip.addScreen(crop, i);
    }
    try strip.save("mud-golem-slam.png");
}

fn captureGolemDash(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = world.World{};
    defer yard.deinit();
    var g = try sceneOn(renderer, &yard, area, true);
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
    const crop = capture_image.squareView();
    var elapsed: usize = 0;
    for (times, 0..) |time, i| {
        const at = sim.ticksOf(time);
        for (elapsed..at) |_| g.update(.{}, area);
        elapsed = at;
        rl.beginDrawing();
        defer rl.endDrawing();
        try drawScene(renderer, &g, camera, vision.noon, g.time, looks, area);
        try strip.addScreen(crop, i);
    }
    try strip.save("mud-golem-dash.png");
}

fn captureCentipede(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = try world.loadBundled(world.fixtureName("twinned_centipede"));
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
        const at = sim.ticksOf(frame.time);
        for (elapsed..at) |_| g.update(.{}, area);
        elapsed = at;
        const body = &foe.centipede_motion.?.body;
        const watched = switch (frame.focus) {
            .foe => foe.pos,
            .hero => g.pos,
            .split => body[0].lerp(body[body.len - 1], 0.5),
        };
        const target = watched.add(sim.v(0, 0.18, 0));
        const camera = lookFrom(target.add(sim.v(4.8, 7.4, 3.1)), target, 6.2);
        rl.beginDrawing();
        defer rl.endDrawing();
        try drawScene(renderer, &g, camera, vision.noon, g.time, looks, area);
        try sheet.addScreen(capture_image.squareView(), i);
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
                g.ailments.bleed.start(sim.Centipede.blows.get(.bite).bleed.?);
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
    const blows = [_]u8{ sim.Centipede.index(.bite), sim.Centipede.index(.lunge) };
    const poses = [_]f32{ 0, 0.45, 0.61, 0.84, 0.98 };
    var sheet = capture_image.Sheet.init(blows.len * poses.len, poses.len, 460, 460);
    defer sheet.deinit();
    const crop = capture_image.squareView();
    const target = sim.v(0, 0.35, 0.9);
    const camera = lookFrom(target.add(sim.v(4.4, 4.6, 4.7)), target, 6.4);
    for (blows, 0..) |blow, row| {
        var g = sim.Game.fresh(area);
        defer g.deinit();
        const foe = try shot_scene.prepareCentipede(&g, area);
        foe.centipede_motion.?.enter(.surface);
        foe.windUp(blow);
        const tell = foe.attack().tell;
        var elapsed: usize = 0;
        for (poses, 0..) |progress, column| {
            const at = sim.ticksOf(tell * progress);
            for (elapsed..at) |_| g.update(.{}, area);
            elapsed = at;
            rl.beginDrawing();
            defer rl.endDrawing();
            try drawScene(renderer, &g, camera, vision.noon, g.time, looks, area);
            try sheet.addScreen(crop, row * poses.len + column);
        }
    }
    try sheet.save("twinned-centipede-attacks.png");
}

fn captureSpitter(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = world.World{};
    defer yard.deinit();
    var g = try sceneOn(renderer, &yard, area, true);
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
    const crop = capture_image.squareView();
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
                for (0..60) |_| {
                    g.update(.{}, area);
                    if (g.spines.len > 0) break;
                } else return error.MissingSpine;
                for (0..2) |_| g.update(.{}, area);
            },
            .flight => for (0..8) |_| g.update(.{}, area),
            .impact => {
                for (0..60) |_| {
                    g.update(.{}, area);
                    if (g.hp < g.stats.maxHp()) break;
                } else return error.MissingSpineImpact;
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
        rl.beginDrawing();
        defer rl.endDrawing();
        try drawScene(renderer, &g, if (frame == .impact) impact_camera else camera, vision.noon, 0, looks, area);
        try sheet.addScreen(crop, i);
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
    const fx = @import("fx.zig");
    const scale = @import("spine_spitter.zig").scale;
    var yard = world.World{};
    defer yard.deinit();
    var g = try sceneOn(renderer, &yard, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(0, 0, 8);

    const length = 32;
    var tail: ?fx.MucusPoint = null;
    for (0..length + 1) |i| {
        const angle = std.math.lerp(@as(f32, -1.1), 0.58, @as(f32, @floatFromInt(i)) / length);
        const pos = sim.v(2.5 * @sin(angle), 0, 1.1 - 2.5 * @cos(angle));
        const direction = sim.v(@cos(angle), 0, @sin(angle));
        tail = g.fx.mucus(tail, pos, direction, scale, sim.tuning(.spine_spitter).fluid, g.time, area);
        g.fx.update(0.06, area);
        g.time += 0.06;
        if (i == length) {
            g.foes[0] = .spawn(.spine_spitter, sim.offset(pos, direction, 0.70 * scale));
            g.foes[0].face = direction;
        }
    }
    if (g.fx.next_stain != length) return error.BrokenMucusStreak;

    const fluids = std.enums.values(fx.Stain.Fluid);
    const spacing: f32 = 1.5;
    const span = spacing * @as(f32, @floatFromInt(fluids.len - 1));
    for (fluids, 0..) |fluid, column| {
        const x = spacing * @as(f32, @floatFromInt(column)) - span / 2;
        const drops = [_]sim.V{ sim.v(0.08, 0.3, 0.85), sim.v(0.39, 0.4, 0.99), sim.v(0.18, 0.31, 1.23), sim.v(-0.04, 0.25, 1.05) };
        for (drops, [_]f32{ 0.14, 0.10, 0.085, 0.05 }, 0..) |drop, size, i| {
            g.fx.particles[column * drops.len + i] = .{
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
    if (g.fx.next_stain != length + fluids.len * 4) return error.MissingSplashStains;
    const aspect = @as(f32, @floatFromInt(rl.getRenderWidth())) / @as(f32, @floatFromInt(rl.getRenderHeight()));
    const camera = lookFrom(sim.v(0, 5, 3), sim.v(0, 0, 0), @max(3.7, (span + 1.5) / aspect));
    try saveScene(renderer, &g, camera, looks, area, "ground-stains.png");
}

fn captureRegalSlime(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = world.World{};
    defer yard.deinit();
    var g = try sceneOn(renderer, &yard, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = sim.v(0, 0, 5.2);
    const regal = &g.foes[0];
    regal.* = .spawn(.regal_slime, sim.v(-0.8, 0, 0));
    regal.hp -= 4;
    const ally = &g.foes[1];
    ally.* = .spawn(.slime, sim.v(0.85, 0, 0.2));
    ally.hp -= 4;
    const camera = lookFrom(sim.v(2.7, 2.7, 5.4), sim.v(0, 0.69, 0), 3.3);
    try saveScene(renderer, &g, camera, looks, area, "regal-slime.png");
    for (0..120) |_| {
        g.update(.{}, area);
        if (regal.hp == regal.max_hp and ally.hp == ally.max_hp) break;
    } else return error.MissingRegalSlimeHeal;
    for (0..14) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "regal-slime-healing.png");
}

fn captureDeaths(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = world.World{};
    defer yard.deinit();
    var g = try sceneOn(renderer, &yard, area, true);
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
        rl.beginDrawing();
        defer rl.endDrawing();
        try drawScene(renderer, &g, camera, vision.noon, 0, looks, area);
        try strip.addScreen(capture_image.squareView(), i);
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
                    g.hp = 0;
                    g.state = .dead;
                    for (0..sim.ticksOf(harness_wait)) |_| {
                        if (g.fallProgress() >= falls[col - 1]) break;
                        g.update(.{}, area);
                    } else return error.DeathCaptureMissedFall;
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

fn captureBirds(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var meadow = world.World{};
    defer meadow.deinit();
    _ = try meadow.add(.{ .kind = .bird, .x = -1.4, .z = -3.5, .yaw = -68, .seed = 23 });
    _ = try meadow.add(.{ .kind = .bird, .x = 1.1, .z = -3.9, .yaw = 112, .seed = 9 });
    var g = try sceneOn(renderer, &meadow, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const play = playing(looks);
    for (0..600) |_| {
        g.update(.{}, area);
        if (g.birds.constSlice()[0].pose(g.time).?.peck > 0.9) break;
    }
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
    .spine_spitter = "spine-spitter-editor.png",
    .twinned_centipede = "twinned-centipede-editor.png",
    .regal_slime = "regal-slime-editor.png",
    .bird = "bird-editor.png",
    .rat = "rat-editor.png",
    .soul_bud = "crystal-bud-editor.png",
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
        // Authors may choose grayscale or zero contrast, so probe the shader with a known responsive dye.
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
        try shot_check.expectPartsRespond(preview, model, normal, .vary, "Variation", error.InactiveVariation);
        try shot_check.expectPartsRespond(preview, model, normal, .invert_red, "Preview dye", error.InactivePreviewPart);
    }
    try sheet.save("model-editor.png");
}

fn captureGenerators(viewer: *Viewer, font: rl.Font, looks: Looks) !void {
    const gen = @import("generation.zig");
    const Model = wardrobe.Model;
    const canopy = gen.Tree{ .branching = .whorled, .leaf_shape = .fan, .arrangement = .whorled, .crown = .spreading };
    const samples = [_]struct { model: Model, detail: bool = false, recipes: gen.Recipes }{
        .{ .model = .tree, .recipes = .{ .tree = canopy } },
        .{ .model = .tree, .detail = true, .recipes = .{ .tree = canopy } },
        .{ .model = .tree, .detail = true, .recipes = .{ .tree = .{ .leaf_shape = .lobed, .arrangement = .opposite } } },
        .{ .model = .tree, .detail = true, .recipes = .{ .tree = .{ .leaf_shape = .lance, .arrangement = .alternate, .crown = .weeping } } },
        .{ .model = .snag, .recipes = .{ .snag = .{ .crown = .splintered, .limbs = .reaching, .trunk = .leaning, .roots = .buttressed } } },
        .{ .model = .grass, .recipes = .{ .grass = .{ .tuft = .clumps, .blade = .broad, .bend = .arching, .arrangement = .swept } } },
        .{ .model = .flowers, .recipes = .{ .flowers = .{ .petal_shape = .pointed, .bloom_size = .large } } },
        .{ .model = .flowers, .recipes = .{ .flowers = .{ .petal_shape = .rounded, .bloom_size = .large } } },
        .{ .model = .flowers, .recipes = .{ .flowers = .{ .petal_shape = .notched, .bloom_size = .large } } },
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

fn capturePlayScenes(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, play: menu.State, area: *arena.Arena) !void {
    const slime = try shot_scene.fixtureSpawn(.slime, area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var scene = try g.clone();
    defer scene.deinit();
    scene.stamina = 0;
    scene.update(.{ .attack = true }, area);
    try capture(renderer, font, &scene, vision.morning, play, "stamina-denied.png", area);
    restage(&scene, try g.clone());
    scene.update(.{ .toggle_lock = true }, area);
    for (0..45) |_| scene.update(.{ .move = sim.v(-1, 0, 0) }, area);
    try capture(renderer, font, &scene, vision.morning, play, "lock-on.png", area);
    restage(&scene, try g.clone());
    scene.update(.{ .attack = true, .aim = sim.v(1, 0, 0) }, area);
    while (scene.current.action == .swing and scene.actionProgress() < hero_action.light_strike.contact) scene.update(.{}, area);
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
    scene.ailments.poison = .{ .remaining = 2, .tuning = sim.tuning(.slime_quarter).poison.? };
    for (0..6) |_| scene.fx.burst(.spore, scene.foes[0].pos, sim.zero, 1, 0.2);
    scene.fx.burst(.goo, scene.foes[2].pos, sim.v(1, 0, 0), 6, 0.6);
    try capture(renderer, font, &scene, vision.morning, play, "slime.png", area);
    const splash_at = scene.foes[2].pos;
    for ([_]@import("fx.zig").Kind{ .goo, .mud, .blood, .bubble }, 0..) |kind, row| for (0..6) |i| {
        const k: f32 = @floatFromInt(i);
        scene.fx.particles[row * 6 + i] = .{
            .kind = kind,
            .pos = sim.v(splash_at.x - 0.9 + 0.36 * k, splash_at.y + 0.35 + 0.3 * @as(f32, @floatFromInt(row)), splash_at.z + 0.6),
            .velocity = sim.v(0.8 * k, 1.5 - 0.6 * k, 0.3),
            .size = if (kind == .bubble) 0.05 else 0.16,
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
    try capture(renderer, font, &g, vision.morning, .{ .looks = looks }, "menu.png", area);
    inline for (comptime std.enums.values(retro.Filter)) |preset| {
        const suffix = switch (preset) {
            .original => "day",
            .game_boy => "game-boy",
            else => @tagName(preset),
        };
        try capture(renderer, font, &g, vision.morning, .{ .looks = looks, .screen = .playing, .filter = retro.Settings.fromPreset(preset) }, "filter-" ++ suffix ++ ".png", area);
    }
    try capture(renderer, font, &g, vision.late_night, .{ .looks = looks, .screen = .paused, .selected = .debug, .filter = retro.Settings.fromPreset(.crt) }, "pause.png", area);
    try capture(renderer, font, &g, vision.morning, .{ .looks = looks, .screen = .filters, .filter = retro.Settings.fromPreset(.default) }, "filters.png", area);
    try capture(renderer, font, &g, vision.late_night, .{ .looks = looks, .screen = .controls, .return_to = .paused }, "controls.png", area);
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
