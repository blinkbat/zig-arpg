const std = @import("std");
const calc = @import("calc.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const lighting = @import("lighting.zig");
const menu = @import("menu.zig");
const hud = @import("hud.zig");
const retro = @import("retro.zig");
const Viewer = @import("hero_view.zig").Viewer;
const vision = @import("vision.zig");
const capture_image = @import("capture.zig");
const world = @import("world.zig");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const editor_view = @import("editor_view.zig");
const editor_panel = @import("editor_panel.zig");
const editor_look = @import("editor_look.zig");
const wardrobe = @import("wardrobe.zig");
const Looks = wardrobe.Looks;
const render_target = @import("render_target.zig");
const EditorSession = @import("editor_session.zig").Session;
const driver = @import("driver.zig");
const frame_dt = driver.frame_dt;
const play_view = @import("play_view.zig");
const cameraFor = play_view.cameraFor;
const draw = play_view.draw;
const playing = play_view.playing;
const SceneDraw = play_view.SceneDraw;

pub const grove_spot = sim.v(-11, 0, 9);
pub const crowd_spot = sim.v(9, 0, -7.5);
const terrain_spot = sim.v(-4, 0, 1);
const grove_view = sim.v(grove_spot.x, 0, grove_spot.z + 0.4);
pub const weather_seed: u32 = 97;
const menu_frames = 96;
const menu_margin = 8;

// Bench and capture spots are hand-placed on the loaded fixture's open floor.
pub fn fixtureSpot(at: sim.V, area: *arena.Arena) !sim.V {
    const open = area.playtestStart(at) orelse return error.FixtureSpotBlocked;
    if (!std.meta.eql(open, at)) return error.FixtureSpotBlocked;
    return at;
}

pub fn run(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    try capture_image.prepare();
    try step(captureOpening, .{ renderer, font, looks, area });
    try step(Viewer.captureSheet, .{ viewer, font, looks });
    try step(Viewer.captureWake, .{ viewer, font, looks });
    try step(captureCaveIn, .{ renderer, viewer, font, looks, area });
    try step(captureDialogue, .{ renderer, viewer, font, looks, area });
    const play = playing(looks);
    try step(checkCanopyReflection, .{ renderer, area });
    try step(lighting.checkActorFadeDepth, .{renderer});
    try step(captureShipwreck, .{ renderer, viewer, font, looks, play, area });
    try step(captureBridges, .{ renderer, viewer, font, looks, area });
    try step(captureBow, .{ renderer, font, play, area });
    try step(captureProgression, .{ renderer, font, looks, area });
    try step(captureCaves, .{ renderer, font, looks, area });
    try step(captureCoordinates, .{ renderer, font, play, area });
    try step(captureMenuMotion, .{ renderer, font, looks, area });
    try step(captureSoulGrove, .{ renderer, font, looks, area });
    try step(captureChests, .{ renderer, viewer, font, looks, area });
    try step(captureHighBloat, .{ renderer, font, play, area });
    try step(captureCrystal, .{ renderer, looks, area });
    try step(captureTreePreview, .{ renderer, looks, area });
    try step(captureBrazier, .{ renderer, looks, area });
    try step(captureTorches, .{ renderer, looks, area });
    try step(captureGolem, .{ renderer, looks, area });
    try step(captureSpitter, .{ renderer, looks, area });
    try step(captureRegalSlime, .{ renderer, looks, area });
    try step(captureDeaths, .{ renderer, looks, area });
    try step(captureBirds, .{ renderer, font, looks, area });
    try step(captureTerrain, .{ renderer, font, looks, area });
    try step(captureBloat, .{ renderer, font, play, area });
    try step(checkSceneMaterials, .{ renderer, area });
    try step(checkExploration, .{ renderer, area });
    try step(checkCanopyFog, .{ renderer, area });
    try step(checkCanopyOverRuin, .{ renderer, area });
    try step(lighting.checkFoeLayers, .{ renderer, area });
    try step(checkCoverVeil, .{ renderer, area });
    try step(checkFrozenFrame, .{ renderer, font, area });
    try step(checkLensEffects, .{});
    try step(checkSlashExposure, .{ renderer, font, area });
    try step(smokeMovingShadows, .{ renderer, looks, area });
    try step(capturePlayScenes, .{ renderer, font, looks, play, area });
    try step(captureEditors, .{ viewer, font, looks });
    try step(captureGenerators, .{ viewer, font, looks });
    try step(captureMapEditor, .{ renderer, viewer, font, looks, area });
    return step(Viewer.captureMotion, .{ viewer, font, looks });
}

fn captureOpening(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const start = world.startingName() orelse return error.MissingStartingMap;
    var map = try world.loadBundled(start);
    defer map.deinit();
    _ = try lighting.Renderer.loadPlayableMap(renderer, &map, .{}, area);
    defer reloadFixture(renderer, area);
    var phase = driver.new_game_phase;
    var g: sim.Game = undefined;
    driver.beginNewGame(&g, &map, start, phase, area);
    if (area.hasShowers()) g.weather = .showers(weather_seed);
    if (!driver.advanceWake(&g, 2, false)) return error.MissingWakeUp;
    try saveOpening(renderer, font, looks, &g, phase, "opening-shore.png", area);
    _ = driver.advanceWake(&g, frame_dt, true);
    _ = driver.advanceWake(&g, 1.35, false);
    try saveOpening(renderer, font, looks, &g, phase, "opening-wake.png", area);
    _ = driver.advanceWake(&g, 2, false);
    var stepper = driver.Driver{};
    for (0..sim.ticksOf(1)) |_| stepper.run(&g, &phase, sim.tick, .{ .move = sim.v(-1, 0, 0) }, false, &map, area);
    try saveOpening(renderer, font, looks, &g, phase, "opening-title.png", area);
    g.time = (g.script.title orelse return error.MissingCoastTitle).start + 3.65;
    try saveOpening(renderer, font, looks, &g, phase, "opening-title-dissolve.png", area);
    g.script.title = null;
    driver.prime(&g, vision.midnight, area);
    try saveOpening(renderer, font, looks, &g, vision.midnight, "opening-night.png", area);
}

fn saveOpening(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, g: *const sim.Game, phase: f32, comptime name: []const u8, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    var play = playing(looks);
    play.performance = false;
    _ = try draw(renderer, font, g, phase, false, &play, g.time, .live, area);
    try hud.drawScriptOverlay(font, g, &renderer.menu_title);
    try capture_image.saveScreen(name);
}

fn captureCaveIn(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.first_cave);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, false);
    defer reloadFixture(renderer, area);
    driver.restoreStartingCharacter(&g, driver.initialCharacter(world.first_cave));
    driver.startScript(&g, &map, area);
    const entry = map.namedLocation("sword_approach").?;
    g.pos = area.grounded(sim.v(entry.x + 1.8, 0, entry.z + entry.shape.d * 0.5 - 0.25));
    var phase = vision.noon;
    driver.prime(&g, phase, area);
    var stepper = driver.Driver{};
    const boulders = map.namedLocation("cave_in").?.id;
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
    _ = try sceneOn(renderer, &map, area, false);
    defer reloadFixture(renderer, area);
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    try session.enter(&map, world.fixtureName("dialogue"), renderer, looks, area, false);
    session.editor.resetGameView(render_target.windowAspect());
    session.script.show(&session.editor);
    try session.shootFixture(renderer, viewer, font, area, "script-dialogue.png");
    session.script.page = .triggers;
    try session.shootFixture(renderer, viewer, font, area, "script-triggers.png");
    renderer.scene = null;
    var g = driver.freshGame(vision.noon, area);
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
    session.editor.arm(.water);
    session.look.selectModel(.floor);
    session.editor.resetGameView(render_target.windowAspect());
    try session.shootFixture(renderer, viewer, font, area, "editor-water.png");
}

fn captureBow(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = try fixtureSpot(crowd_spot, area), .face = sim.v(1, 0, 0) }, area);
    g.clearFoes();
    driver.prime(&g, vision.morning, area);
    g.update(.{ .swap_weapon = true }, area);
    while (g.held_main.item != .bow or g.held_main.opacity < 1) g.update(.{}, area);
    try capture(renderer, font, &g, vision.morning, play, "bow-equipped.png", area);
    g.update(.{ .attack = true }, area);
    while (g.shots.len == 0 and g.action == .quick_shot) g.update(.{}, area);
    if (g.shots.len == 0) return error.BowCaptureMissedRelease;
    try capture(renderer, font, &g, vision.morning, play, "bow-quick-shot.png", area);
    while (g.action != .idle) g.update(.{}, area);
    g.update(.{ .heavy = true }, area);
    while (g.bowGlint() < 0.9 and g.action == .charged_shot) g.update(.{}, area);
    if (g.bowGlint() < 0.9) return error.BowCaptureMissedGlint;
    try capture(renderer, font, &g, vision.morning, play, "bow-charged-twinkle.png", area);
}

fn captureProgression(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = try fixtureSpot(crowd_spot, area), .face = sim.v(1, 0, 0) }, area);
    g.clearFoes();
    var character = sim.progression.Character{ .souls = 75, .memorized = .firebolt };
    character.loadout.put(.right, 0, .staff);
    character.tree.unspent = 4;
    if (!character.tree.allocate(.strength) or !character.tree.allocate(.vitality) or !character.tree.allocate(.fortitude)) return error.ProgressionFixture;
    g.restoreCharacter(character);
    driver.prime(&g, vision.morning, area);
    var ui = playing(looks);
    ui.screen = .character;
    ui.character.opacity = 1;
    try capture(renderer, font, &g, vision.morning, ui, "tome-stats.png", area);
    ui.character.page = .passives;
    ui.character.focus = .fortitude;
    try capture(renderer, font, &g, vision.morning, ui, "progression-tree.png", area);
    ui.character.page = .equipment;
    try capture(renderer, font, &g, vision.morning, ui, "progression-equipment.png", area);
    ui.screen = .playing;
    g.update(.{ .attack = true }, area);
    for (0..sim.ticksOf(0.37)) |_| g.update(.{}, area);
    if (g.firebolts.len == 0) return error.ProgressionFixture;
    try capture(renderer, font, &g, vision.morning, ui, "progression-firebolt.png", area);
    g.firebolts.len = 0;
    inline for ([_]sim.Weapon{ .mace, .poleaxe }, [_][]const u8{ "progression-mace.png", "progression-poleaxe.png" }) |item, name| {
        character.loadout.put(.right, 0, item);
        g.restoreCharacter(character);
        g.start(.heavy);
        g.timer = g.duration * 0.44;
        try capture(renderer, font, &g, vision.morning, ui, name, area);
    }
}

fn captureCoordinates(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.fixture_map);
    defer map.deinit();
    const index = editor.firstOfKind(map.placements.items, .tree) orelse return error.FixtureMissingTree;
    const tree = map.placements.items[index];
    var g = sim.Game.fresh(area);
    g.pos = area.grounded(infront(tree.x, tree.z));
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

// Every step holds whole Games by value; inlined together their frames outgrow the stack.
fn step(comptime f: anytype, args: anytype) !void {
    return @call(.never_inline, f, args);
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

fn captureBridges(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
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
    try (SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = camera }).checkParts(.trunk_bridge);
    const snag_target = sim.v(0, 0.1, 5);
    const snag_camera = lookFrom(snag_target.add(sim.v(5, 6, 5.4)), snag_target, 7);
    try (SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = snag_camera }).checkParts(.snag_bridge);
    try checkBridgeMemory(renderer, &g, camera, looks, area);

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

fn checkBridgeMemory(renderer: *lighting.Renderer, g: *sim.Game, camera: rl.Camera3D, looks: Looks, area: *arena.Arena) !void {
    g.pos = sim.v(10, 0, -8);
    g.vision.everything = false;
    g.vision.setPhase(vision.midnight, null);
    var dyed = looks;
    wardrobe.material(&dyed, .bark).red ^= 255;
    wardrobe.material(&dyed, .heartwood).red ^= 255;
    for ([_]bool{ true, false }) |explored| {
        const known: u8 = if (explored) 255 else 0;
        g.vision.fillRows(0, vision.side, .init(known, 0, known, 0));
        const before = try captureScene(renderer, g, camera, looks, area);
        defer rl.unloadImage(before);
        const after = try captureScene(renderer, g, camera, dyed, area);
        defer rl.unloadImage(after);
        if ((imageHash(before) != imageHash(after)) != explored) return error.IncorrectBridgeMemory;
        if (explored) try capture_image.saveImage(before, "bridge-remembered.png");
    }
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
    const camera = sim.playCamera(sim.v(0, 2, 0), 8);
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
            var changed: usize = 0;
            for (0..@intCast(frame.height)) |y| for (0..@intCast(frame.width)) |x| {
                const a = rl.getImageColor(live.?, @intCast(x), @intCast(y));
                const b = rl.getImageColor(frame, @intCast(x), @intCast(y));
                const diff = @max(@abs(@as(i16, a.r) - b.r), @abs(@as(i16, a.g) - b.g), @abs(@as(i16, a.b) - b.b));
                if (diff > 12) changed += 1;
            };
            if (changed > @as(usize, @intCast(frame.width * frame.height)) / 1000) {
                std.log.err("tree bake changed {d} preview pixels", .{changed});
                return error.TreePreviewMismatch;
            }
        }
    }
}

noinline fn capture(renderer: *lighting.Renderer, font: rl.Font, g: *const sim.Game, phase: f32, ui: menu.State, comptime name: []const u8, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    var sample = g.*;
    driver.prime(&sample, phase, area);
    _ = try draw(renderer, font, &sample, phase, false, &ui, g.time, .live, area);
    try capture_image.saveScreen(name);
}

fn captureCaves(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var cliffs = try world.loadBundled(world.cave_fixture);
    defer cliffs.deinit();
    var fixture = try world.loadBundled(world.fixture_map);
    defer fixture.deinit();
    try renderer.loadMap(&cliffs, area);
    var g = driver.freshGame(vision.noon, area);
    const vine_index = for (g.caves.constSlice(), 0..) |cave, i| {
        if (cave.at.kind == .vine_cave) break i;
    } else return error.FixtureMissingCaves;
    const play = playing(looks);
    try capture(renderer, font, &g, vision.noon, play, "cave-cliff.png", area);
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
    try renderer.loadMap(&fixture, area);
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
    defer reloadFixture(renderer, area);
    g.time = vision.TerrainFade.seconds;
    try capture(renderer, font, &g, vision.noon, playing(looks), "bush-and-tree.png", area);
    try capture(renderer, font, &g, vision.midnight, playing(looks), "cracked-soul.png", area);
    try saveScene(renderer, &g, sim.playCamera(sim.v(2.7, 0.4, 0.4), 2.2), looks, area, "cracked-soul-close.png");
}

fn captureChests(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var camp = world.World{};
    defer camp.deinit();
    camp.start.z = 1.6;
    _ = try camp.add(.{ .kind = .chest, .x = -1.3, .z = -0.4, .yaw = 15 });
    _ = try camp.add(.{ .kind = .chest, .x = 1.3, .z = -0.4, .yaw = -20 });
    try renderer.loadMap(&camp, area);
    defer reloadFixture(renderer, area);
    {
        var g = sim.Game.fresh(area);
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
        for (0..sim.ticksOf(vision.TerrainFade.seconds / 2)) |_| g.update(.{}, area);
        try capture(renderer, font, &g, vision.noon, play, "chest-taking.png", area);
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

fn captureCrystal(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const crystal = @import("crystal.zig");
    var shrine = world.World{};
    defer shrine.deinit();
    shrine.start.z = 2;
    _ = try shrine.add(.{ .kind = .crystal, .x = 0, .z = 0, .seed = 5 });
    var g = try sceneOn(renderer, &shrine, area, true);
    defer reloadFixture(renderer, area);
    try checkCrystalLight(renderer, &g, area);
    const seat = sim.v(0, 0, crystal.seat_gap);
    const toward = sim.v(0, 0, -1);
    const settled = sim.sit_time + 2;
    const frames = [_]struct { age: ?f32, glow: f32, phase: f32, eye: sim.V }{
        .{ .age = sim.sit_time / 2, .glow = 0.3, .phase = vision.midnight, .eye = sim.v(2.6, 2.2, 4.4) },
        .{ .age = settled, .glow = 1, .phase = vision.midnight, .eye = sim.v(2.6, 2.2, 4.4) },
        .{ .age = settled, .glow = 1, .phase = vision.noon, .eye = sim.v(3.2, 1.1, 1.2) },
        .{ .age = settled, .glow = 0, .phase = vision.noon, .eye = sim.v(-2.0, 1.1, -0.3) },
    };
    const reach = crystal.size;
    var strip = capture_image.Sheet.init(frames.len, 2, 512, 512);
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

fn checkCrystalLight(renderer: *lighting.Renderer, g: *sim.Game, area: *arena.Arena) !void {
    const camera = sim.playCamera(sim.zero, 10);
    const ground = sim.v(2.25, arena.floor_y, 0.5);
    const pixel = rl.getWorldToScreen(ground, camera);
    const count = g.crystals.len;
    const crystal = &g.crystals.slice()[0];
    g.pos.z = 18;
    var colors: [3]rl.Color = undefined;
    for (&colors, 0..) |*color, i| {
        g.crystals.len = if (i == 0) 0 else count;
        crystal.glow = if (i == 2) 1 else 0;
        rl.beginDrawing();
        defer rl.endDrawing();
        try drawScene(renderer, g, camera, vision.midnight, 0, .{}, area);
        const image = try capture_image.readScreen();
        defer rl.unloadImage(image);
        color.* = rl.getImageColor(image, @intFromFloat(pixel.x), @intFromFloat(pixel.y));
    }
    const dark, const idle, const kindled = colors;
    const red = @as(i16, idle.r) - dark.r;
    const blue = @as(i16, idle.b) - dark.b;
    if (blue < 6 or blue <= red or kindled.b <= idle.b) {
        std.log.err("Crystal ground lighting gave red {d} and blue {d}, with kindled blue {d}", .{ red, blue, @as(i16, kindled.b) - dark.b });
        return error.CrystalMissingBlueLight;
    }
}

fn captureBrazier(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const bowl = area.braziers()[0];
    var g = sim.Game.fresh(area);
    g.clearFoes();
    g.pos = sim.v(bowl.pos.x - 3, bowl.foot.y, bowl.pos.z + 2);
    g.vision.revealAll();
    const camera = sim.playCamera(sim.v(bowl.pos.x, bowl.pos.y + 0.59 * bowl.scale, bowl.pos.z), 3.35 * bowl.scale);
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

fn captureSpitter(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = world.World{};
    defer yard.deinit();
    var g = try sceneOn(renderer, &yard, area, true);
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
            .fading => foe.slain = @import("spine_spitter.zig").crumble_hold + sim.corpse_fade * 0.5,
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

fn captureRegalSlime(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = world.World{};
    defer yard.deinit();
    var g = try sceneOn(renderer, &yard, area, true);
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

fn captureBirds(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var meadow = world.World{};
    defer meadow.deinit();
    _ = try meadow.add(.{ .kind = .bird, .x = -1.4, .z = -3.5, .yaw = -68, .seed = 23 });
    _ = try meadow.add(.{ .kind = .bird, .x = 1.1, .z = -3.9, .yaw = 112, .seed = 9 });
    var g = try sceneOn(renderer, &meadow, area, false);
    defer reloadFixture(renderer, area);
    const play = playing(looks);
    for (0..600) |_| {
        g.update(.{}, area);
        if (g.birds.get(0).pose(g.time).?.peck > 0.9) break;
    }
    try capture(renderer, font, &g, vision.early_afternoon, play, "birds-foraging.png", area);
    g.pos.z = -2;
    for (0..59) |_| g.update(.{}, area);
    try capture(renderer, font, &g, vision.early_afternoon, play, "birds-takeoff.png", area);
}

// Every cover in turn, in blocks, so each borders the others and the fixture's steps.
fn paintCoverBlocks(map: *world.World) void {
    const covers = std.enums.values(arena.terrain.Cover);
    for (&map.terrain.cover, 0..) |*cover, c| {
        const at = arena.terrain.center(c);
        cover.* = covers[@intFromFloat(@mod(@floor(at[0] / 1.5) + 3 * @floor(at[1]), @as(f32, @floatFromInt(covers.len))))];
    }
}

pub fn captureGroundExamples(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const Cover = arena.terrain.Cover;
    const Example = struct { name: []const u8, base: Cover, path: Cover, shoulder: Cover, border: arena.terrain.Border, showcase: bool = false };
    const folder = "ground-examples";
    const camera = sim.playCamera(sim.zero, 6);
    try capture_image.prepareFolder(folder);
    for ([_]Example{
        .{ .name = "moss-to-dirt", .base = .moss, .path = .dirt, .shoulder = .moss, .border = .natural, .showcase = true },
        .{ .name = "gravel-wash", .base = .sand, .path = .river_gravel, .shoulder = .red_clay, .border = .speckle },
        .{ .name = "woodland-path", .base = .lichen, .path = .dark_dirt, .shoulder = .pine_duff, .border = .scallop },
        .{ .name = "meadow-track", .base = .light_grass, .path = .loam, .shoulder = .dry_grass, .border = .frayed },
    }) |example| {
        var map = world.World{};
        defer map.deinit();
        for (&map.terrain.cover, 0..) |*cover, c| {
            const at = arena.terrain.center(c);
            const offset = @abs(at[1] - 1.25 * @sin(at[0] * 0.58) - 0.22 * at[0]);
            cover.* = if (offset < 0.85) example.path else if (offset < 1.65) example.shoulder else example.base;
            if (cover.* == example.path) map.terrain.border[c] = example.border;
        }
        try renderer.loadMap(&map, area);
        var g = sim.Game.fresh(area);
        g.pos = sim.v(12, 0, 12);
        g.vision.revealAll();
        var filename: [96]u8 = undefined;
        try saveScene(renderer, &g, camera, looks, area, try std.fmt.bufPrint(&filename, folder ++ "/{s}.png", .{example.name}));
        if (example.showcase) {
            {
                var session = EditorSession{ .editor = editor.Editor.init(null) };
                defer session.closeFixture(renderer);
                try session.enter(&map, "Woodland path", renderer, looks, area, false);
                session.editor.arm(.{ .cover = example.path });
                session.look.selectModel(.floor);
                session.look.selectSlot(wardrobe.Part.ofCover(example.path));
                session.editor.orbit.dist = 12;
                session.tool.cursor = sim.v(2, 0, 1);
                try session.shootFixture(renderer, viewer, font, area, folder ++ "/terrain-brush.png");
            }
            for (arena.terrain.Border.paintable) |border| {
                for (&map.terrain.border, &map.terrain.cover) |*edge, cover| {
                    if (cover == example.path) edge.* = border;
                }
                try renderer.loadMap(&map, area);
                try saveScene(renderer, &g, camera, looks, area, try std.fmt.bufPrint(&filename, folder ++ "/border-{s}.png", .{@tagName(border)}));
            }
        }
    }
}

fn terrainGame(area: *arena.Arena) !sim.Game {
    var g = sim.Game.fresh(area);
    g.clearFoes();
    g.pos = try fixtureSpot(terrain_spot, area);
    return g;
}

fn stockPond(g: *sim.Game, area: *arena.Arena) !void {
    const ground = area.groundMap();
    var dz: f32 = -2.5;
    while (dz > -9 and g.schools.len < 3) : (dz -= 0.5) for ([_]f32{ -2.5, 0, 2.5 }) |dx| {
        const x = g.pos.x + dx;
        const z = g.pos.z + dz;
        const apart = for (g.schools.constSlice()) |s| {
            if (@abs(s.home[0] - x) + @abs(s.home[1] - z) < 2) break false;
        } else true;
        if (!apart or g.schools.len == 3) continue;
        const school = sim.School.spawn(.{ .kind = .fish, .x = x, .z = z, .seed = g.schools.len * 31 + 5 }, ground) orelse continue;
        try g.schools.append(school);
    };
    if (g.schools.len == 0) return error.FixtureMissingPond;
    for (0..90) |_| for (g.schools.slice()) |*s| s.update(ground);
}

fn captureTerrain(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.terrain_fixture);
    defer map.deinit();
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    const play = playing(looks);
    var g = try terrainGame(area);
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain.png", area);
    g.pos = for ([_]sim.V{ sim.v(6, 0, 4.5), sim.v(6, 0, -0.5), sim.v(8.5, 0, 2), sim.v(3.5, 0, 2), sim.v(6, 0, 2) }) |spot| {
        break fixtureSpot(spot, area) catch continue;
    } else return error.FixtureMissingRamp;
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-ramp.png", area);
    {
        var rise = world.World{};
        defer rise.deinit();
        for (&rise.terrain.levels, 0..) |*level, c| {
            if (arena.terrain.center(c)[0] < 0) level.* = 1;
        }
        _ = try rise.add(.{ .kind = .ramp, .x = 1.5, .z = 0, .shape = .{ .w = 1.5, .d = 1.5 } });
        rise.start = .{ .x = 2, .z = 3 };
        const climb = try sceneOn(renderer, &rise, area, true);
        const ramp_target = sim.v(1.5, 0.3, 0);
        const ramp_camera = lookFrom(rl.math.vector3Add(ramp_target, sim.v(-1, 9, 7)), ramp_target, 4.5);
        try saveScene(renderer, &climb, ramp_camera, looks, area, "terrain-ramp-close.png");
        try renderer.loadMap(&map, area);
    }
    g.pos = try fixtureSpot(sim.v(1.5, 0, -3.2), area);
    g.face = sim.v(0, 0, -1);
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-water.png", area);
    try capture(renderer, font, &g, vision.midnight, play, "terrain-water-night.png", area);
    try stockPond(&g, area);
    try capture(renderer, font, &g, vision.early_afternoon, play, "fish.png", area);
    g.schools = .{};
    inline for (.{ .{ .moderate, "weather-rain.png" }, .{ .clearing, "weather-sun.png" }, .{ .birds, "weather-birds.png" } }) |study| {
        g.weather = .{ .phase = study[0], .age = 5, .duration = 10, .seed = weather_seed, .anchor = g.pos };
        try capture(renderer, font, &g, vision.early_afternoon, play, study[1], area);
    }
    g.weather = .{};
    g.pos = try fixtureSpot(sim.v(0.25, 0, 0.9), area);
    for (0..70) |_| g.update(.{ .move = sim.v(0, 0, 1) }, area);
    const climb = g.climb orelse return error.FixtureMissedLadder;
    const ladder_camera = lookFrom(rl.math.vector3Add(g.focusPoint(), sim.v(5, 2, -4)), g.focusPoint(), 3.8);
    g.vision.revealAll();
    inline for (.{ "terrain-ladder.png", "pib-ladder.png" }, 0..) |name, i| {
        if (i == 1) {
            g.foes[0] = .spawn(.pib, g.pos);
            g.foes[0].face = g.face;
            g.foes[0].climb = climb;
            g.climb = null;
            g.pos = try fixtureSpot(terrain_spot, area);
        }
        try saveScene(renderer, &g, ladder_camera, looks, area, name);
    }
    paintCoverBlocks(&map);
    try renderer.loadMap(&map, area);
    g = try terrainGame(area);
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-cover.png", area);

    var shore = try world.loadBundled(world.shore_fixture);
    defer shore.deinit();
    g = try sceneOn(renderer, &shore, area, false);
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-inlet.png", area);
    for (&shore.terrain.levels) |*level| level.* = -level.*;
    @memset(&shore.terrain.water, arena.terrain.dry);
    shore.start = .{ .x = -2.25, .z = -1.25 };
    g = try sceneOn(renderer, &shore, area, false);
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-headland.png", area);
}

const editor_shots = std.enums.EnumFieldStruct(wardrobe.Model, ?[]const u8, @as(?[]const u8, null)){
    .ruins = "ruins-editor.png",
    .hero = "hero-editor.png",
    .floor = "ground-tile-editor.png",
    .bloat = "caustic-bloat-editor.png",
    .spine_spitter = "spine-spitter-editor.png",
    .regal_slime = "regal-slime-editor.png",
    .bird = "bird-editor.png",
    .rat = "rat-editor.png",
};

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
        switch (model) {
            inline else => |m| if (comptime @field(editor_shots, @tagName(m))) |name| try capture_image.saveScreen(name),
        }
        try sheet.addScreen(null, i);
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
        const preview = PreviewProbe{ .viewer = viewer, .model = model, .orbit = model_ui.orbit };
        if (model == .floor) {
            try checkFloorPatterns(preview);
            for (model.parts()) |part| {
                var tile = preview;
                tile.part = part;
                const normal = try tile.hash(.{});
                if (normal == try tile.hash(PartEdit.invert_red.apply(part).?)) return error.InactivePreviewPart;
                const other: wardrobe.Part = if (part == .moss) .dirt else .moss;
                if (normal != try tile.hash(PartEdit.invert_red.apply(other).?)) return error.UnselectedPreviewPart;
            }
            continue;
        }
        const normal = try preview.hash(.{});
        try expectPartsRespond(preview, model, normal, .vary, "Variation", error.InactiveVariation);
        try expectPartsRespond(preview, model, normal, .invert_red, "Preview dye", error.InactivePreviewPart);
    }
    try sheet.save("model-editor.png");
}

const PartEdit = enum {
    vary,
    invert_red,
    zero_red,

    fn apply(edit: PartEdit, part: wardrobe.Part) ?Looks {
        var looks = Looks{};
        const m = wardrobe.material(&looks, part);
        switch (edit) {
            .vary => {
                if (!part.varied()) return null;
                m.hue_low = 224;
                m.hue_high = 224;
            },
            .invert_red => m.red ^= 255,
            .zero_red => m.red = 0,
        }
        return looks;
    }
};

fn checkFloorPatterns(probe: anytype) !void {
    const patterns = comptime std.enums.values(wardrobe.Pattern);
    var hashes: [patterns.len]u64 = undefined;
    var looks = Looks{};
    looks.moss.variance = 255;
    for (patterns, 0..) |pattern, i| {
        looks.moss.pattern = pattern;
        hashes[i] = try probe.hash(looks);
        if (std.mem.indexOfScalar(u64, hashes[0..i], hashes[i]) != null) return error.IndistinguishablePattern;
    }
}

fn expectPartsRespond(probe: anytype, model: wardrobe.Model, baseline: u64, edit: PartEdit, comptime what: []const u8, failure: anyerror) !void {
    for (model.parts()) |part| {
        const looks = edit.apply(part) orelse continue;
        if (baseline == try probe.hash(looks)) {
            std.log.err(what ++ " had no effect on {s}/{s}", .{ @tagName(model), @tagName(part) });
            return failure;
        }
    }
}

const PreviewProbe = struct {
    viewer: *Viewer,
    model: wardrobe.Model,
    orbit: @import("hero_view.zig").Orbit,
    part: wardrobe.Part = .moss,

    fn hash(p: PreviewProbe, looks: Looks) !u64 {
        try p.viewer.draw(p.model, p.part, p.orbit, looks, false);
        return screenHash();
    }
};

const SceneProbe = struct {
    area: *arena.Arena,
    renderer: *lighting.Renderer,
    g: *const sim.Game,
    camera: ?rl.Camera3D = null,

    fn hash(p: SceneProbe, looks: Looks) !u64 {
        const frame = try captureScene(p.renderer, p.g, p.camera orelse cameraFor(p.g), looks, p.area);
        defer rl.unloadImage(frame);
        return imageHash(frame);
    }

    fn checkParts(p: SceneProbe, model: wardrobe.Model) !void {
        const baseline = try p.hash(.{});
        try expectPartsRespond(p, model, baseline, .zero_red, "Scene dye", error.InactiveScenePart);
        try expectPartsRespond(p, model, baseline, .vary, "Scene variation", error.InactiveSceneVariation);
    }
};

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

fn screenHash() !u64 {
    const frame = try capture_image.readScreen();
    defer rl.unloadImage(frame);
    return imageHash(frame);
}

fn imageHash(frame: rl.Image) u64 {
    std.debug.assert(frame.format == .uncompressed_r8g8b8a8);
    const bytes: [*]const u8 = @ptrCast(frame.data);
    const width: usize = @intCast(frame.width);
    const height: usize = @intCast(frame.height);
    return std.hash.Wyhash.hash(0, bytes[0 .. width * height * @sizeOf(rl.Color)]);
}

fn fixtureSpawn(kind: arena.FoeKind, area: *arena.Arena) !usize {
    return area.firstSpawn(kind) orelse error.FixtureMissingFoe;
}

fn firstTree(snag: bool, area: *arena.Arena) !arena.Tree {
    for (area.trees()) |t| if (t.snag == snag) return t;
    return error.FixtureMissingTree;
}

fn firstRuin(kind: @import("masonry.zig").Kind, broken: bool, area: *arena.Arena) !arena.Site {
    for (area.ruins()) |r| if (r.site.kind == kind and (r.site.missing > 0) == broken) return r.site;
    return error.FixtureMissingRuin;
}

fn infront(x: f32, z: f32) sim.V {
    return sim.v(x, 0, z + 2);
}

fn checkSceneMaterials(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    for (std.enums.values(wardrobe.Model)) |model| {
        var g = sim.Game.fresh(area);
        g.pos = switch (model) {
            .trunk_bridge, .snag_bridge => continue,
            .tree, .snag => blk: {
                const t = try firstTree(model == .snag, area);
                break :blk infront(t.x, t.z);
            },
            .ruins => infront(area.ruins()[0].site.x, area.ruins()[0].site.z),
            .brazier => infront(area.braziers()[0].pos.x, area.braziers()[0].pos.z),
            .hero, .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .grass, .floor, .bird, .fish, .rat, .cracked_soul, .chest, .crystal => area.heroStart(),
            .rocks, .small_rocks, .stump, .tall_grass, .cattails, .flowers, .shipwreck, .debris => {
                try checkSceneryParts(renderer, area, model);
                continue;
            },
        };
        g.foes[try fixtureSpawn(.slime, area)].pos = sim.v(g.pos.x + 1.5, 0, g.pos.z - 1);
        g.foes[try fixtureSpawn(.pib, area)].pos = sim.v(g.pos.x - 1.5, 0, g.pos.z - 1);
        if (model == .golem) {
            g.clearFoes();
            g.foes[0] = .spawn(.golem, sim.v(g.pos.x + 2, g.pos.y, g.pos.z - 1));
        }
        if (model == .spine_spitter) {
            g.clearFoes();
            g.foes[0] = .spawn(.spine_spitter, g.pos.add(sim.v(1.75, 0, -1)));
        }
        if (model == .regal_slime) {
            g.clearFoes();
            g.foes[0] = .spawn(.regal_slime, g.pos.add(sim.v(1.75, 0, -1)));
        }
        if (model == .bird) {
            g.birds = .{};
            try g.birds.append(sim.Bird.spawn(.{ .kind = .bird, .x = g.pos.x + 1, .z = g.pos.z + 1 }, .{}));
        }
        if (model == .rat) {
            g.rats = .{};
            try g.rats.append(sim.Rat.spawn(.{ .kind = .rat, .x = g.pos.x + 1, .z = g.pos.z + 1, .scale = 2 }, .{}));
        }
        if (model == .bloat) {
            const b = &g.foes[try fixtureSpawn(.bloat, area)];
            b.pos = sim.v(g.pos.x + 2.2, 0, g.pos.z + 1);
            b.face = sim.v(0, 0, 1);
        }
        g.vision.reveal(g.pos, area);
        const scene = SceneProbe{ .area = area, .renderer = renderer, .g = &g };
        if (model == .floor) {
            try checkFloorPatterns(scene);
            try checkGroundParts(renderer, area);
            continue;
        }
        try scene.checkParts(model);
    }
}

fn checkSceneryParts(renderer: *lighting.Renderer, area: *arena.Arena, model: wardrobe.Model) !void {
    const name = if (model == .shipwreck or model == .debris) world.wreck_fixture else world.fixture_map;
    var fixture = try world.loadBundled(name);
    defer fixture.deinit();
    var p = for (fixture.placements.items) |p| {
        if (p.kind.scenery() and wardrobe.Model.of(p.kind) == model) break p;
    } else return error.FixtureMissingScenery;
    p.x = 0;
    p.z = 0;
    var map = world.World{ .start = .{ .x = -2, .z = 1 } };
    defer map.deinit();
    _ = try map.add(p);
    const g = try sceneOn(renderer, &map, area, true);
    defer reloadFixture(renderer, area);
    const scene = SceneProbe{ .area = area, .renderer = renderer, .g = &g };
    try scene.checkParts(model);
}

// Cliff faces need ground that steps, so the ground's parts answer on the terrain fixture, painted with every cover.
fn checkGroundParts(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var map = try world.loadBundled(world.terrain_fixture);
    defer map.deinit();
    paintCoverBlocks(&map);
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    var g = try terrainGame(area);
    g.vision.reveal(g.pos, area);
    const scene = SceneProbe{ .area = area, .renderer = renderer, .g = &g };
    try expectPartsRespond(scene, .floor, try scene.hash(.{}), .zero_red, "Scene dye", error.InactiveScenePart);
}

// A foe-free game on a throwaway map; the caller reloads the fixture when done.
fn sceneOn(renderer: *lighting.Renderer, map: *const world.World, area: *arena.Arena, reveal: bool) !sim.Game {
    try renderer.loadMap(map, area);
    var g = sim.Game.fresh(area);
    g.clearFoes();
    if (reveal) g.vision.revealAll();
    return g;
}

fn lookFrom(eye: sim.V, target: sim.V, fovy: f32) rl.Camera3D {
    var camera = sim.playCamera(target, fovy);
    camera.position = eye;
    return camera;
}

fn reloadFixture(renderer: *lighting.Renderer, area: *arena.Arena) void {
    var fixture = world.loadBundled(world.fixture_map) catch |err| std.debug.panic("Reloading the fixture: {s}", .{@errorName(err)});
    defer fixture.deinit();
    renderer.loadMap(&fixture, area) catch |err| std.debug.panic("Reloading the fixture: {s}", .{@errorName(err)});
}

fn drawScene(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, phase: f32, fx_time: f32, looks: Looks, area: *arena.Arena) !void {
    rl.clearBackground(.black);
    try renderer.draw(g, camera, phase, &.{}, fx_time, looks, area);
}

fn captureScene(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, looks: Looks, area: *arena.Arena) !rl.Image {
    rl.beginDrawing();
    defer rl.endDrawing();
    try drawScene(renderer, g, camera, vision.noon, 0, looks, area);
    return capture_image.readScreen();
}

fn saveScene(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, looks: Looks, area: *arena.Arena, name: []const u8) !void {
    const frame = try captureScene(renderer, g, camera, looks, area);
    defer rl.unloadImage(frame);
    try capture_image.saveImage(frame, name);
}

fn checkCanopyFog(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    renderer.dropCachedShadows();
    const tree = try firstTree(false, area);
    var g = sim.Game.with(.{ .pos = infront(tree.x, tree.z) }, area);
    const camera = cameraFor(&g);
    const edge_z = tree.z - 2;
    for (0..vision.side) |row| {
        const z = vision.cellCenter(row);
        const level: u8 = if (z < edge_z) 255 else 0;
        g.vision.fillRows(row, row + 1, rl.Color.init(level, level, 0, 0));
    }
    const edge = rl.getWorldToScreen(sim.v(tree.x, arena.floor_y, edge_z), camera).y;
    var frames: [2]rl.Image = undefined;
    var count: usize = 0;
    defer for (frames[0..count]) |frame| rl.unloadImage(frame);
    for (&frames, 0..) |*frame, i| {
        var looks = Looks{};
        looks.leaves.red = if (i == 0) 0 else 255;
        if (i == 0) rl.unloadImage(try captureScene(renderer, &g, camera, looks, area));
        frame.* = try captureScene(renderer, &g, camera, looks, area);
        count += 1;
    }
    var revealed: usize = 0;
    var y: i32 = 0;
    while (y < frames[0].height) : (y += 2) {
        var x: i32 = 0;
        while (x < frames[0].width) : (x += 2) {
            const before = rl.getImageColor(frames[0], x, y);
            const after = rl.getImageColor(frames[1], x, y);
            if (!dyeChanged(before, after)) continue;
            // Bilinear filtering feathers one fog texel on either side.
            if (@as(f32, @floatFromInt(y)) > edge + 8) {
                std.log.err("canopy fog changed pixel ({d}, {d}) below edge {d:.2}: RGB ({d}, {d}, {d}) to ({d}, {d}, {d})", .{ x, y, edge, before.r, before.g, before.b, after.r, after.g, after.b });
                return error.CanopyOutsideFloorFog;
            }
            revealed += 1;
        }
    }
    if (revealed < 50) return error.CanopyMissingInsideFloorFog;
}

fn dyeChanged(before: rl.Color, after: rl.Color) bool {
    return @abs(@as(i16, before.r) - after.r) > 1;
}

fn checkCanopyReflection(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var map = world.World{ .floor_w = 24, .floor_d = 24, .start = .{ .z = 4 } };
    defer map.deinit();
    const terrain = arena.terrain;
    terrain.paint(&map, -4, 4, -3, 3, -1);
    for (&map.terrain.levels, &map.terrain.water) |level, *water| {
        if (level == -1) water.* = 0;
    }
    _ = try map.add(.{ .kind = .tree, .x = 0, .z = -3.5, .seed = 7 });
    _ = try map.add(.{ .kind = .pier, .x = 9, .z = -2, .shape = .{ .w = 0.7, .d = 0.7, .top = 3 } });
    const g = try sceneOn(renderer, &map, area, true);
    defer reloadFixture(renderer, area);
    const camera = lookFrom(sim.v(0, 5, 8), sim.v(0, 0, -1), 9);
    var looks = Looks{};
    looks.leaves.red = 0;
    const first = try captureScene(renderer, &g, camera, looks, area);
    rl.unloadImage(first);
    const mirror = renderer.water_mirror orelse return error.MissingWaterMirror;
    const before = try rl.loadImageFromTexture(mirror.texture);
    defer rl.unloadImage(before);
    looks.leaves.red = 255;
    const second = try captureScene(renderer, &g, camera, looks, area);
    rl.unloadImage(second);
    const after = try rl.loadImageFromTexture(mirror.texture);
    defer rl.unloadImage(after);
    const cold = try rl.loadImageColors(before);
    defer rl.unloadImageColors(cold);
    const warm = try rl.loadImageColors(after);
    defer rl.unloadImageColors(warm);
    var changed: usize = 0;
    for (cold, warm) |a, b| changed += @intFromBool(dyeChanged(a, b));
    std.debug.print("Reflected canopy dye changed {d} pixels\n", .{changed});
    if (changed < 50) return error.CanopyMissingFromWaterMirror;
    try checkMirrorCrop(renderer, &g, looks, area);
}

fn checkMirrorCrop(renderer: *lighting.Renderer, g: *const sim.Game, looks: Looks, area: *arena.Arena) !void {
    const camera = lookFrom(sim.v(6, 5, 9), sim.v(6, 0, 0), 8);
    const scene = renderer.scene;
    defer renderer.scene = scene;
    renderer.scene = .{ .props = @import("art.zig").Props.loaded(area) };
    var frames: [2]rl.Image = undefined;
    var mirrors: [2]rl.Image = undefined;
    var captured: usize = 0;
    defer for (frames[0..captured], mirrors[0..captured]) |frame, mirror| {
        rl.unloadImage(frame);
        rl.unloadImage(mirror);
    };
    for (&frames, &mirrors, [_]bool{ true, false }) |*frame, *mirror, cull| {
        renderer.scene.?.props.cull = cull;
        frame.* = try captureScene(renderer, g, camera, looks, area);
        errdefer rl.unloadImage(frame.*);
        mirror.* = try rl.loadImageFromTexture(renderer.water_mirror.?.texture);
        captured += 1;
    }
    const cropped = try rl.loadImageColors(mirrors[0]);
    defer rl.unloadImageColors(cropped);
    const full = try rl.loadImageColors(mirrors[1]);
    defer rl.unloadImageColors(full);
    var omitted: usize = 0;
    for (cropped, full) |a, b| omitted += @intFromBool(a.a == 0 and b.a != 0);
    if (omitted == 0) return error.MirrorProbeMissedCrop;
    const actual = try rl.loadImageColors(frames[0]);
    defer rl.unloadImageColors(actual);
    const expected = try rl.loadImageColors(frames[1]);
    defer rl.unloadImageColors(expected);
    if (!std.mem.eql(u8, std.mem.sliceAsBytes(actual), std.mem.sliceAsBytes(expected))) return error.MirrorCropChangedVisiblePixels;
    std.debug.print("Pond-edge mirror omitted {d} shaded pixels with an identical final frame\n", .{omitted});
}

fn checkCanopyOverRuin(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var g = sim.Game.fresh(area);
    const camera = cameraFor(&g);
    const ruin = try firstRuin(.pier, false, area);
    const top = rl.getWorldToScreen(sim.v(ruin.x - ruin.w, ruin.top, ruin.z - ruin.d), camera);
    const bottom = rl.getWorldToScreen(sim.v(ruin.x + ruin.w, arena.floor_y, ruin.z + ruin.d), camera);
    const x0: i32 = @intFromFloat(@ceil(top.x) + 2);
    const y0: i32 = @intFromFloat(@ceil(top.y) + 2);
    const x1: i32 = @intFromFloat(@floor(bottom.x) - 2);
    const y1: i32 = @intFromFloat(@floor(bottom.y) - 2);
    var frames: [4]rl.Image = undefined;
    var count: usize = 0;
    defer for (frames[0..count]) |frame| rl.unloadImage(frame);
    for (&frames, 0..) |*frame, i| {
        const floor: u8 = if (i < 2) 255 else 0;
        g.vision.fillRows(0, vision.side, rl.Color.init(floor, floor, 255, 255));
        var looks = Looks{};
        looks.leaves.red = if (i % 2 == 0) 0 else 255;
        frame.* = try captureScene(renderer, &g, camera, looks, area);
        count += 1;
    }
    var leaves: usize = 0;
    var y = y0;
    while (y < y1) : (y += 1) {
        var x = x0;
        while (x < x1) : (x += 1) {
            const expected = dyeChanged(rl.getImageColor(frames[0], x, y), rl.getImageColor(frames[1], x, y));
            const visible = dyeChanged(rl.getImageColor(frames[2], x, y), rl.getImageColor(frames[3], x, y));
            if (expected != visible) return error.RuinClipsForegroundCanopy;
            leaves += @intFromBool(expected);
        }
    }
    if (leaves < 50) return error.MissingRuinCanopyOverlap;
}

fn checkExploration(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = sim.v(-1, 0, 2) }, area);
    g.clearFoes();
    const camera = cameraFor(&g);
    const pixel = rl.getWorldToScreen(sim.v(0, arena.floor_y, 0), camera);
    var levels: [3]f32 = undefined;
    const away = g.vision.reach * vision.murk_reach + vision.cell_size;
    for ([_]f32{ away, 2, away }, &levels) |z, *level| {
        g.pos.z = z;
        g.vision.reveal(g.pos, area);
        const frame = try captureScene(renderer, &g, camera, .{}, area);
        defer rl.unloadImage(frame);
        level.* = render_target.luma(rl.getImageColor(frame, @intFromFloat(pixel.x), @intFromFloat(pixel.y)));
    }
    if (levels[0] != 0 or levels[2] <= levels[0] or levels[1] <= levels[2]) return error.ExploredFloorExposure;
}

fn checkCoverVeil(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = sim.v(area.gates()[0].x + arena.pillar_x, 0, area.gates()[0].z - arena.pillar_depth / 2 - 0.5) }, area);
    g.clearFoes();
    const camera = cameraFor(&g);
    const chest = rl.getWorldToScreen(g.focusPoint(), camera);
    const x: i32 = @intFromFloat(chest.x);
    const y: i32 = @intFromFloat(chest.y);
    g.vision.reveal(g.pos, area);
    const hidden = try captureScene(renderer, &g, camera, .{}, area);
    defer rl.unloadImage(hidden);
    g.pos.x += 1.5;
    g.vision.reveal(g.pos, area);
    const bare = try captureScene(renderer, &g, camera, .{}, area);
    defer rl.unloadImage(bare);
    const veiled = render_target.luma(rl.getImageColor(hidden, x, y));
    const open = render_target.luma(rl.getImageColor(bare, x, y));
    if (veiled > 0.7 * open) return error.CoverMissingFigureVeil;
}

fn checkFrozenFrame(renderer: *lighting.Renderer, font: rl.Font, area: *arena.Arena) !void {
    var paused = sim.Game.fresh(area);
    paused.vision.reveal(paused.pos, area);
    const g = &paused;
    var ui = menu.State{ .screen = .paused, .filter = retro.Settings.fromPreset(.pixel) };
    var hashes: [4]u64 = undefined;
    for ([_]bool{ false, true, false, true }, 0..) |reuse, i| {
        if (i == 1) ui.filter.set(.grain, 0.7);
        rl.beginDrawing();
        defer rl.endDrawing();
        if (!try draw(renderer, font, g, vision.noon, false, &ui, if (i == 3) 2 else 1, if (reuse) .reuse else .freeze, area)) return error.FrozenSceneUnavailable;
        hashes[i] = try screenHash();
    }
    if (hashes[1] != hashes[2]) return error.FrozenSceneMismatch;
    if (hashes[0] == hashes[1] or hashes[2] == hashes[3]) return error.FrozenFilmDidNotChange;
    ui.filter = .{};
    var direct_hash: u64 = 0;
    for ([_]f32{ 0, 0, 0.75 }, 0..) |seconds, i| {
        const mode: SceneDraw = if (i == 0) .freeze else .reuse;
        rl.beginDrawing();
        defer rl.endDrawing();
        if (!try draw(renderer, font, g, vision.noon, false, &ui, seconds, mode, area)) return error.FrozenSceneUnavailable;
        const hash = try screenHash();
        if (i == 0) direct_hash = hash;
        if (i == 1 and hash != direct_hash) return error.FrozenDirectMismatch;
        if (i == 2 and hash == direct_hash) return error.MenuRingDidNotTurn;
    }
}

fn checkSlashExposure(renderer: *lighting.Renderer, font: rl.Font, area: *arena.Arena) !void {
    for ([_]retro.Filter{ .original, .default }) |preset| {
        var g = sim.Game.fresh(area);
        var ui = menu.State{ .screen = .playing, .filter = retro.Settings.fromPreset(preset) };
        var first: ?f32 = null;
        var frame_index: usize = 0;
        while (frame_index < 2 or g.action == .swing) : (frame_index += 1) {
            g.update(.{ .attack = frame_index == 1, .aim = sim.v(0, 0, -1) }, area);
            rl.beginDrawing();
            defer rl.endDrawing();
            g.vision.reveal(g.pos, area);
            _ = try draw(renderer, font, &g, vision.morning, false, &ui, g.time, .live, area);
            const image = try capture_image.readScreen();
            defer rl.unloadImage(image);
            var sum: f32 = 0;
            var samples: f32 = 0;
            var y: i32 = 8;
            while (y < image.height) : (y += 16) {
                var x: i32 = 8;
                while (x < image.width) : (x += 16) {
                    sum += 255 * render_target.luma(rl.getImageColor(image, x, y));
                    samples += 1;
                }
            }
            const exposure = sum / samples;
            if (@abs(exposure - (first orelse exposure)) > 5) return error.SlashChangedSceneExposure;
            if (first == null) first = exposure;
        }
    }
}

fn smokeMovingShadows(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const filters = retro.Settings.fromPreset(.default);
    var g = sim.Game.with(.{ .pos = try fixtureSpot(grove_view, area) }, area);
    for (0..360) |frame| {
        const t = @as(f32, @floatFromInt(frame)) * frame_dt;
        const input = sim.Input{ .move = sim.v(@cos(t), 0, @sin(t)), .run = true, .roll = frame % 120 == 0 };
        g.update(input, area);
        g.update(.{ .move = input.move, .run = true }, area);
        const phase = 0.2 + t * 0.1;
        g.vision.setPhase(phase, frame_dt);
        g.vision.reveal(g.pos, area);
        rl.beginDrawing();
        defer rl.endDrawing();
        try renderer.draw(&g, cameraFor(&g), phase, &filters, t, looks, area);
    }
}

fn captureBloat(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var scene = sim.Game.fresh(area);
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
    scene = sim.Game.fresh(area);
    scene.clearFoes();
    scene.foes[0] = .spawn(.bloat, sim.v(-1.8, 0, scene.pos.z - 0.6));
    scene.foes[1] = .spawn(.bloat, sim.v(1.8, 0, scene.pos.z - 4.55));
    try capture(renderer, font, &scene, vision.midnight, play, "caustic-bloat-night.png", area);
}

fn captureHighBloat(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var scene = sim.Game.with(.{ .pos = try fixtureSpot(sim.zero, area) }, area);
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
    const slime = try fixtureSpawn(.slime, area);
    var g = sim.Game.fresh(area);
    var scene = g;
    scene.stamina = 0;
    scene.update(.{ .attack = true }, area);
    try capture(renderer, font, &scene, vision.morning, play, "stamina-denied.png", area);
    scene = g;
    scene.update(.{ .toggle_lock = true }, area);
    for (0..45) |_| scene.update(.{ .move = sim.v(-1, 0, 0) }, area);
    try capture(renderer, font, &scene, vision.morning, play, "lock-on.png", area);
    scene = g;
    scene.update(.{ .attack = true, .aim = sim.v(1, 0, 0) }, area);
    while (scene.action == .swing and scene.actionProgress() < sim.light_strike.contact) scene.update(.{}, area);
    try capture(renderer, font, &scene, vision.morning, play, "slash.png", area);
    scene = g;
    scene.pos = sim.v(0, 0, 0);
    scene.foes[slime].pos = sim.v(4.84, 0, 0);
    try capture(renderer, font, &scene, vision.midnight, play, "lantern-edge-night.png", area);
    var explored = sim.Game.with(.{ .pos = try fixtureSpot(sim.v(1.4, 0, -4.6), area) }, area);
    explored.vision.reveal(sim.v(0, 0, -10), area);
    try capture(renderer, font, &explored, vision.midnight, play, "fog-of-war.png", area);
    var lens = play;
    lens.filter = .{};
    lens.filter.set(.depth_blur, 0.8);
    lens.filter.set(.bloom, 0.75);
    lens.filter.set(.vignette, 0.45);
    try capture(renderer, font, &scene, vision.afternoon, lens, "lens.png", area);
    scene = sim.Game.with(.{ .pos = try fixtureSpot(sim.v(6.8, 0, 2.2), area) }, area);
    for (0..18) |_| scene.update(.{ .move = sim.v(-0.55, 0, 0.75) }, area);
    try capture(renderer, font, &scene, vision.morning, play, "hero-in-game.png", area);
    scene = sim.Game.with(.{ .pos = try fixtureSpot(grove_view, area) }, area);
    scene.clearFoes();
    try capture(renderer, font, &scene, vision.morning, play, "grove.png", area);
    var edited = play;
    edited.looks.generators = .{
        .tree = .{ .branching = .opposite_pairs, .leaf_shape = .lobed, .arrangement = .opposite, .crown = .spreading },
        .grass = .{ .tuft = .clumps, .bend = .arching },
        .snag = .{ .trunk = .leaning, .crown = .splintered },
    };
    try capture(renderer, font, &scene, vision.morning, edited, "grove-edited.png", area);
    scene = sim.Game.fresh(area);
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
    scene = sim.Game.fresh(area);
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
    scene.poison = 2;
    scene.venom = sim.tuning(.slime_quarter).poison.?;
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
    var splash_camera = sim.playCamera(splash_at, 3);
    splash_camera.target.y += 0.5;
    try saveScene(renderer, &scene, splash_camera, looks, area, "slime-particles.png");
    const arch = try firstRuin(.arch, false, area);
    scene = sim.Game.with(.{ .pos = sim.v(arch.x - arch.w + 0.3, 0, arch.z - arch.d - 0.45) }, area);
    scene.clearFoes();
    try capture(renderer, font, &scene, vision.morning, play, "hidden-hero.png", area);
    const broken_arch = try firstRuin(.arch, true, area);
    scene.pos = sim.v(broken_arch.x, 0, broken_arch.z + 2.5);
    try capture(renderer, font, &scene, vision.noon, play, "broken-arch.png", area);
    const trunk = try firstTree(false, area);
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

    g = sim.Game.fresh(area);
    duel.stage(&g, slime);
    for (0..150) |_| {
        const incoming = g.foes[slime].state == .windup and g.foes[slime].timer < 0.08;
        g.update(.{ .aim = calc.dirXZ(g.pos, g.foes[slime].pos), .parry = incoming and g.action == .idle }, area);
        if (g.feedback == .parry) break;
    }
    if (g.feedback != .parry) return error.ParryCaptureMissed;
    for (0..9) |_| g.update(.{}, area);
    try capture(renderer, font, &g, vision.evening, play, "parry.png", area);
}

fn checkLensEffects() !void {
    var screen = retro.Screen{};
    defer screen.deinit();
    var settings = retro.Settings{};
    settings.set(.depth_blur, 1);
    try screen.prepare(&settings);
    const camera = rl.Camera3D{ .position = sim.v(0, 0, 10), .target = sim.zero, .up = sim.v(0, 1, 0), .fovy = 4, .projection = .orthographic };
    screen.setFocus(camera, sim.zero);
    screen.begin(rl.Color.init(48, 48, 48, 255));
    rl.beginMode3D(camera);
    const near = sim.v(-1, 0, 0);
    const far = sim.v(2.2, 0, -8);
    const far_center = sim.v(0, 0, -8);
    for ([_]sim.V{ near, far, far_center }) |p| rl.drawCube(p, 0.04, 0.55, 0.02, .white);
    rl.endMode3D();
    rl.endTextureMode();
    const left: i32 = @intFromFloat(rl.getWorldToScreen(near, camera).x);
    const right: i32 = @intFromFloat(rl.getWorldToScreen(far, camera).x);
    const y = @divTrunc(rl.getScreenHeight(), 2);
    var reference: [4]u8 = undefined;
    for ([_]?retro.Effect{ null, .depth_blur, .bloom, .vignette }) |effect| {
        settings = .{};
        if (effect) |e| settings.set(e, 1);
        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(.black);
        screen.present(&settings, 0);
        const frame = try capture_image.readScreen();
        defer rl.unloadImage(frame);
        const pixels = [4]u8{ rl.getImageColor(frame, left, y).r, rl.getImageColor(frame, right, y).r, rl.getImageColor(frame, right + 6, y).r, rl.getImageColor(frame, 5, 5).r };
        if (effect) |e| switch (e) {
            .depth_blur => {
                if (pixels[0] != reference[0] or pixels[1] +| 10 >= reference[1] or pixels[2] <= reference[2]) return error.DepthBlurCaptureFailed;
                const center = rl.getImageColor(frame, @divTrunc(rl.getScreenWidth(), 2), y).r;
                if (center <= pixels[1] +| 10) return error.CenterFocusCaptureFailed;
            },
            .bloom => if (pixels[2] <= reference[2] +| 5 or pixels[3] != reference[3]) return error.BloomCaptureFailed,
            .vignette => if (pixels[3] >= reference[3] or pixels[0] != reference[0]) return error.VignetteCaptureFailed,
            else => unreachable,
        } else reference = pixels;
    }
}
