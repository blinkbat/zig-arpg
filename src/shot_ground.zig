const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const play_camera = @import("play_camera.zig");
const lighting = @import("lighting.zig");
const liquids = @import("liquids.zig");
const enum_fields = @import("enum_fields.zig");
const vision = @import("vision.zig");
const capture_image = @import("capture.zig");
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");
const arena = @import("arena.zig");
const wardrobe = @import("wardrobe.zig");
const shot_scene = @import("shot_scene.zig");
const shot_check = @import("shot_check.zig");
const play_view = @import("play_view.zig");
const hero_action = @import("hero_action.zig");
const hero_motion = @import("hero_motion.zig");
const frame_dt = @import("driver.zig").frame_dt;
const calc = @import("calc.zig");
const sim_time = @import("sim_time.zig");
const foe_model = @import("foe.zig");
const fx = @import("fx.zig");

const V = rl.Vector3;
const v = V.init;

const Viewer = @import("hero_view.zig").Viewer;
const reflectionPond = shot_check.reflectionPond;
const fixtureSpot = shot_scene.fixtureSpot;
const waitFor = shot_scene.waitFor;
const step = shot_scene.step;
const capture = shot_scene.capture;
const sceneOn = shot_scene.sceneOn;
const lookFrom = shot_scene.lookFrom;
const reloadFixture = shot_scene.reloadFixture;
const sceneTile = shot_scene.sceneTile;
const captureSceneAt = shot_scene.captureSceneAt;
const saveScene = shot_scene.saveScene;
const saveSceneAt = shot_scene.saveSceneAt;
const Looks = wardrobe.Looks;
const EditorSession = @import("editor_session.zig").Session;
const playing = play_view.playing;

const pond_spot = rl.Vector3.init(1.5, 0, -3.2);

pub fn paintCoverBlocks(map: *world.World) void {
    const covers = std.enums.values(arena.terrain.Cover);
    var painted = map.cells();
    while (painted.next()) |c| {
        const at = arena.terrain.center(c);
        map.terrain.cover.put(c, covers[@intFromFloat(@mod(@floor(at[0] / 1.5) + 3 * @floor(at[1]), @as(f32, @floatFromInt(covers.len))))]);
    }
}

pub fn captureGroundExamples(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const Cover = arena.terrain.Cover;
    const Example = struct { name: []const u8, base: Cover, path: Cover, shoulder: Cover, border: arena.terrain.Border, showcase: bool = false };
    const folder = "ground-examples";
    const camera = play_camera.at(calc.zero, 6);
    try capture_image.prepareFolder(folder);
    try step(captureSwamp, .{ renderer, looks, area });
    try step(captureRelief, .{ renderer, viewer, font, looks, area, folder });
    try step(shot_check.checkGroundUpload, .{ renderer, area });
    try step(captureCavern, .{ renderer, viewer, font, looks, area, folder });
    try step(captureFungalDirt, .{ renderer, viewer, font, looks, area, folder });
    try step(captureCentipedeShallows, .{ renderer, looks, area, folder });
    try step(captureShallows, .{ renderer, font, looks, area, folder });
    try step(capturePondStudies, .{ renderer, looks, area, folder });
    try step(captureThickLighting, .{ renderer, looks, area, folder });
    try step(captureLiquidLooks, .{ renderer, looks, area, folder });
    try step(captureBelch, .{ renderer, looks, area, folder });
    try step(captureFungalSoup, .{ renderer, viewer, font, looks, area, folder });
    try captureTerraceCorners(renderer, looks, area, folder ++ "/terrace-corners.png");
    for ([_]Example{
        .{ .name = "moss-to-dirt", .base = .moss, .path = .dirt, .shoulder = .moss, .border = .natural, .showcase = true },
        .{ .name = "gravel-wash", .base = .sand, .path = .river_gravel, .shoulder = .red_clay, .border = .speckle },
        .{ .name = "woodland-path", .base = .lichen, .path = .dark_dirt, .shoulder = .pine_duff, .border = .scallop },
        .{ .name = "meadow-track", .base = .light_grass, .path = .loam, .shoulder = .dry_grass, .border = .frayed },
    }) |example| {
        var map = world.World{};
        defer map.deinit();
        var painted = map.cells();
        while (painted.next()) |c| {
            const at = arena.terrain.center(c);
            const offset = @abs(at[1] - 1.25 * @sin(at[0] * 0.58) - 0.22 * at[0]);
            map.terrain.cover.put(c, if (offset < 0.85) example.path else if (offset < 1.65) example.shoulder else example.base);
            if (map.terrain.cover.at(c) == example.path) map.terrain.border.put(c, example.border);
        }
        try renderer.loadMap(&map, area);
        var g = sim.Game.fresh(area);
        defer g.deinit();
        g.pos = v(12, 0, 12);
        g.vision.revealAll();
        var filename: [96]u8 = undefined;
        try saveScene(renderer, &g, camera, looks, area, try std.fmt.bufPrint(&filename, folder ++ "/{s}.png", .{example.name}));
        if (example.showcase) {
            {
                var session = EditorSession.init(null);
                defer session.closeFixture(renderer);
                try session.enter(&map, "Woodland path", renderer, looks, area, false);
                session.editor.arm(.{ .cover = example.path });
                session.look.selectModel(.floor);
                session.look.selectSlot(wardrobe.Part.ofCover(example.path));
                session.editor.orbit.dist = 12;
                session.tool.cursor = v(2, 0, 1);
                try session.shootFixture(renderer, viewer, font, area, folder ++ "/terrain-brush.png");
            }
            for (arena.terrain.Border.paintable) |border| {
                var bordered = map.cells();
                while (bordered.next()) |c| {
                    if (map.terrain.cover.at(c) == example.path) map.terrain.border.put(c, border);
                }
                try renderer.loadMap(&map, area);
                try saveScene(renderer, &g, camera, looks, area, try std.fmt.bufPrint(&filename, folder ++ "/border-{s}.png", .{@tagName(border)}));
            }
        }
    }
}

fn seated(_: void, g: *const sim.Game) bool {
    return g.portrait() != null and g.restCurtain() == 0;
}

fn captureCavern(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    var map = world.World{ .climate = .cave, .floor_w = 28, .floor_d = 24 };
    defer map.deinit();
    map.start.z = 1.9;
    _ = try map.add(.{ .kind = .crystal, .x = 0, .z = 0, .seed = 5 });
    var cells = arena.terrain.Window.around(4, 0, 6, 6).cells();
    while (cells.next()) |cell| {
        const x, const z = arena.terrain.center(cell);
        if (x < 2.5 or z > 4 + @sin(x)) continue;
        map.terrain.water.put(cell, arena.terrain.WaterKind.clear.storeShallow());
    }
    const chest = try map.add(.{ .kind = .chest, .x = -4, .z = 1, .loot = .{ .counts = .{ .bow = 1, .arrows = 12, .cracked_fragment = 3 } } });
    const pickup = try map.add(.{ .kind = .cracked_fragment, .x = -2, .z = 1, .loot = .one(.sword) });
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, false);
    defer g.deinit();
    @import("driver.zig").prime(&g, vision.noon, area);
    try saveScene(renderer, &g, play_view.cameraFor(&g), looks, area, folder ++ "/cavern-play.png");
    g.update(.{ .interact = true }, area);
    try waitFor(&g, area, {}, seated, error.CavernRestUnavailable);
    var camera = play_view.cameraFor(&g);
    try saveScene(renderer, &g, camera, looks, area, folder ++ "/cavern-rest.png");
    camera.target.y += 5;
    const roof = try shot_scene.captureScene(renderer, &g, camera, looks, area);
    defer rl.unloadImage(roof);
    try capture_image.saveImage(roof, folder ++ "/cavern-ceiling.png");
    camera.position.z += 1;
    camera.target.z += 1;
    const shifted = try shot_scene.captureScene(renderer, &g, camera, looks, area);
    defer rl.unloadImage(shifted);
    if (shot_scene.countPixels(roof, shifted, shot_scene.dyeChanged) < shot_scene.rgbaPixels(roof).len / 4) return error.MissingCeilingParallax;
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(&map, map_bundle.default_cave, renderer, looks, area, false);
    inline for (.{ .{ chest, "chest" }, .{ pickup, "pickup" } }) |pair| {
        const p = map.at(pair[0]).?;
        session.editor.orbit = .{ .target = v(p.x, 0.25, p.z), .dist = 10 };
        const cam = session.editor.orbit.camera();
        const pointer = rl.getWorldToScreen(cam.target, cam);
        _ = try session.tool.update(&session.editor, .{ .camera = cam, .ray = rl.getScreenToWorldRay(pointer, cam), .mouse = pointer });
        session.tooltip = .{};
        session.tip_pointer = pointer;
        session.tip_dt = 0.6;
        try session.shootFixture(renderer, viewer, font, area, folder ++ "/" ++ pair[1] ++ "-hover.png");
        if (session.tooltip.target.placement != p.id or session.tooltip.alpha != 1) return error.MissingLootTip;
    }
    session.tip_pointer = null;
    session.editor.arm(.skybox);
    session.look.selectModel(.floor);
    session.panel.tab = .object;
    session.editor.orbit = .{ .dist = 18 };
    inline for (.{
        .{ map_settings.Skybox{ .mode = .cavern, .red = 170, .green = 85, .blue = 145, .stalactites = 72 }, "cavern" },
        .{ map_settings.Skybox{ .mode = .open_sky, .red = 115, .green = 76, .blue = 133, .stars = 184, .clouds = 42 }, "night" },
    }) |pair| {
        try session.editor.beginGesture();
        session.editor.setSkybox(pair[0]);
        try session.editor.endGesture();
        session.editor.sky_preview_night = pair[0].mode == .open_sky;
        try session.shootFixture(renderer, viewer, font, area, folder ++ "/skybox-" ++ pair[1] ++ ".png");
        if (!std.meta.eql(area.skybox(), pair[0]) or !area.underground()) return error.SkyboxPreviewChangedClimate;
    }
}

fn captureFungalDirt(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    var map = try map_bundle.loadBundled(map_bundle.mushroom_fixture);
    defer map.deinit();
    var cells = arena.terrain.Window.around(0, 0, 10, 10).cells();
    while (cells.next()) |c| {
        const x, const z = arena.terrain.center(c);
        const edge = x + 0.9 * @sin(z * 1.2) + 0.4 * @sin(x + z * 2);
        if (edge * edge + z * z > 51) continue;
        map.terrain.cover.put(c, if (edge < 0) .fungal_dirt else .dark_fungal_dirt);
        map.terrain.border.put(c, .natural);
    }
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.foes[0] = .spawn(.sporeling, v(-2.2, 0, 0));
    g.foes[1] = .spawn(.sporeling, v(2, 0, 0));
    try saveScene(renderer, &g, play_view.cameraFor(&g), looks, area, folder ++ "/fungal-dirt-play.png");
    try saveScene(renderer, &g, play_camera.at(calc.zero, 4), looks, area, folder ++ "/fungal-dirt.png");
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(&map, map_bundle.mushroom_fixture, renderer, looks, area, false);
    session.editor.arm(.{ .cover = .dark_fungal_dirt });
    session.look.selectModel(.floor);
    session.panel.tab = .object;
    session.editor.orbit.dist = 12;
    try session.shootFixture(renderer, viewer, font, area, folder ++ "/fungal-dirt-brush.png");
}

fn captureTerraceCorners(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, name: []const u8) !void {
    const terrain = arena.terrain;
    var map = world.World{};
    defer map.deinit();
    var cells = terrain.Window.around(0, 0, 3, 3).cells();
    while (cells.next()) |c| {
        const x, const z = terrain.center(c);
        if (x < 0 or x > 2.5 or @abs(z) > 2.5) continue;
        map.terrain.levels.put(c, if (z < 0) 1 else if (x < 1.5 or z > 1) 2 else 0);
    }
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.pos = v(-12, arena.floor_y, -12);
    g.traveler.lantern = false;
    const camera = lookFrom(v(-6, 9, 6), v(0.6, terrain.step, 0), 7);
    try saveScene(renderer, &g, camera, looks, area, name);
}

fn captureCliffRims(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    const terrain = arena.terrain;
    var map = world.World{ .floor_w = 60, .floor_d = 40 };
    defer map.deinit();
    const covers = std.enums.values(terrain.Cover);
    const width = 4;
    var painted = map.cells();
    while (painted.next()) |c| {
        const x, const z = terrain.center(c);
        const column = @divFloor(x + width * calc.number(covers.len) / 2, width);
        if (column < 0 or column >= calc.number(covers.len)) continue;
        map.terrain.cover.put(c, covers[@intFromFloat(column)]);
        const local = x + width * calc.number(covers.len) / 2 - column * width;
        map.terrain.levels.put(c, if (z < 0.8 * @sin(local * 1.6)) 1 else 0);
    }
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.traveler.lantern = false;
    for (0..4) |i| {
        var name: [96]u8 = undefined;
        const x = (calc.number(i) - 1.5) * 13;
        g.pos = v(x, arena.floor_y, 4);
        try shot_scene.saveSceneAt(renderer, &g, play_camera.at(v(x, 1, 1), play_camera.viewHeight(16.0 / 9.0)), vision.early_afternoon, 0, looks, area, try std.fmt.bufPrint(&name, folder ++ "/rims-{d}.png", .{i}));
        try shot_scene.saveSceneAt(renderer, &g, lookFrom(v(x - 1, 7, 7), v(x, 1.6, 0), 4.5), vision.early_afternoon, 0, looks, area, try std.fmt.bufPrint(&name, folder ++ "/rims-near-{d}.png", .{i}));
    }
}

fn captureRelief(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    const terrain = arena.terrain;
    var map = world.World{};
    defer map.deinit();
    var painted = map.cells();
    while (painted.next()) |c| {
        const x, const z = terrain.center(c);
        map.terrain.relief.put(c, if (z < 0) (if (x < 0) .natural else .smooth) else if (x < 0) .rolling else .rumpled);
    }
    painted = map.cells();
    while (painted.next()) |c| {
        map.terrain.cover.put(c, if (@abs(terrain.center(c)[1]) < 3.4) .loam else .light_grass);
    }
    for ([_][2]f32{ .{ -4, -4 }, .{ 4, -4 }, .{ -4, 4 }, .{ 4, 4 } }, 0..) |at, seed| {
        _ = try map.add(.{ .kind = .pier, .x = at[0], .z = at[1], .seed = @intCast(seed), .shape = .{ .w = 0.5, .d = 0.5, .top = 2 } });
        _ = try map.add(.{ .kind = .boulder, .x = at[0] + 1.6, .z = at[1] - 1, .seed = @intCast(seed) });
    }
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.pos = v(0, 0, 0);
    try shot_scene.saveSceneAt(renderer, &g, play_camera.at(calc.zero, 14), vision.early_afternoon, 0, looks, area, folder ++ "/relief-styles.png");
    try shot_scene.saveSceneAt(renderer, &g, lookFrom(v(-7, 3, 12), v(0, 0, 0), 12), vision.early_afternoon, 0, looks, area, folder ++ "/relief-styles-low.png");
    {
        var session = EditorSession.init(null);
        defer session.closeFixture(renderer);
        try session.enter(&map, "Relief", renderer, looks, area, false);
        session.editor.arm(.{ .relief = .rumpled });
        session.editor.brush.radius = 2;
        session.tool.cursor = v(2, 0, 3);
        try session.shootFixture(renderer, viewer, font, area, folder ++ "/relief-brush.png");
        session.tool.cursor = null;
        var location = placement.Placement{ .kind = .location, .x = 0, .z = 0 };
        if (!location.setOutline(&.{ .{ -7, 2 }, .{ 7, 2 }, .{ 7, 7 }, .{ -7, 7 } })) return error.InvalidLocation;
        session.editor.select(try session.editor.place(location), false);
        session.editor.orbit.dist = 18;
        try session.shootFixture(renderer, viewer, font, area, folder ++ "/relief-outline.png");
    }

    try step(captureCliffRims, .{ renderer, looks, area, folder });
}

pub fn captureWeather(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer map.deinit();
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = try fixtureSpot(pond_spot, area);
    g.face = v(0, 0, -1);
    inline for (.{ .{ 23, "weather-sunbeams-in.png" }, .{ 33, "weather-sunbeams.png" }, .{ 45, "weather-sunbeams-out.png" } }) |study| {
        g.weather = .clearSkies(159);
        g.weather.advance(study[0], g.pos);
        try capture(renderer, font, &g, vision.early_afternoon, playing(looks), study[1], area);
    }
    g.weather = .clearSkies(shot_scene.weather_seed);
    const play = shot_scene.unmetered(looks);
    try capture(renderer, font, &g, vision.early_afternoon, play, "weather-clear-day.png", area);
    g.weather = .{ .phase = .moderate, .age = 30, .duration = 60, .seed = 42 };
    try capture(renderer, font, &g, vision.early_afternoon, play, "weather-rain-day.png", area);
    g.weather.phase = .storm;
    try capture(renderer, font, &g, vision.early_afternoon, play, "weather-overcast-day.png", area);
    g.weather = .{ .phase = .storm, .duration = 60, .seed = 42 };
    while (g.weather.phase == .storm and g.weather.lightning().power == 0) g.weather.advance(sim_time.tick, g.pos);
    if (g.weather.phase != .storm) return error.NoStormStrike;
    const before = g.weather.age - 2 * sim_time.tick;
    var peak = g.weather;
    while (true) {
        g.weather.advance(sim_time.tick, g.pos);
        if (g.weather.lightning().power <= peak.lightning().power) break;
        peak = g.weather;
    }
    g.weather.age = before;
    try capture(renderer, font, &g, vision.midnight, play, "weather-storm.png", area);
    g.weather = peak;
    try capture(renderer, font, &g, vision.midnight, play, "weather-lightning.png", area);
    g.weather.advance(0.12, g.pos);
    try capture(renderer, font, &g, vision.midnight, play, "weather-lightning-fade.png", area);
    g.weather = peak;
    try capture(renderer, font, &g, vision.early_afternoon, play, "weather-lightning-day.png", area);
}

pub fn captureTerrain(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer map.deinit();
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    const play = playing(looks);
    var g = try shot_scene.terrainGame(area);
    defer g.deinit();
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain.png", area);
    g.pos = for ([_]V{ v(6, 0, 4.5), v(6, 0, -0.5), v(8.5, 0, 2), v(3.5, 0, 2), v(6, 0, 2) }) |spot| {
        break fixtureSpot(spot, area) catch continue;
    } else return error.FixtureMissingRamp;
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-ramp.png", area);
    {
        var rise = world.World{};
        defer rise.deinit();
        var painted = rise.cells();
        while (painted.next()) |c| {
            if (arena.terrain.center(c)[0] < 0) rise.terrain.levels.put(c, 1);
        }
        _ = try rise.add(.{ .kind = .ramp, .x = 1.5, .z = 0, .shape = .{ .w = 1.5, .d = 1.5 } });
        rise.start = .{ .x = 2, .z = 3 };
        var climb = try sceneOn(renderer, &rise, area, true);
        defer climb.deinit();
        const ramp_target = v(1.5, 0.3, 0);
        const ramp_camera = lookFrom(rl.math.vector3Add(ramp_target, v(-1, 9, 7)), ramp_target, 4.5);
        try saveScene(renderer, &climb, ramp_camera, looks, area, "terrain-ramp-close.png");
        try renderer.loadMap(&map, area);
    }
    g.pos = try fixtureSpot(pond_spot, area);
    g.face = v(0, 0, -1);
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-water.png", area);
    try capture(renderer, font, &g, vision.midnight, play, "terrain-water-night.png", area);
    try shot_scene.stockPond(&g, area);
    try capture(renderer, font, &g, vision.early_afternoon, play, "fish.png", area);
    g.schools.clear();
    inline for (.{ .{ .moderate, "weather-rain.png" }, .{ .clearing, "weather-sun.png" }, .{ .birds, "weather-birds.png" } }) |study| {
        g.weather = .{ .phase = study[0], .age = 5, .duration = 10, .seed = shot_scene.weather_seed, .anchor = g.pos };
        try capture(renderer, font, &g, vision.early_afternoon, play, study[1], area);
    }
    g.weather = .{};
    const ladders = area.groundMap().ladders.constSlice();
    if (ladders.len == 0) return error.FixtureMissedLadder;
    g.pos = ladders[0].endpoint(.foot);
    g.update(.{ .interact = true }, area);
    for (0..70) |_| g.update(.{ .move = v(0, 0, -1) }, area);
    const climb = g.climb orelse return error.FixtureMissedLadder;
    const ladder_camera = lookFrom(rl.math.vector3Add(g.focusPoint(), v(5, 2, -4)), g.focusPoint(), 3.8);
    g.vision.revealAll();
    inline for (.{ "terrain-ladder.png", "pib-ladder.png" }, 0..) |name, i| {
        if (i == 1) {
            g.foes[0] = .spawn(.pib, g.pos);
            g.foes[0].face = g.face;
            g.foes[0].climb = climb;
            g.climb = null;
            g.pos = try fixtureSpot(shot_scene.terrain_spot, area);
        }
        try saveScene(renderer, &g, ladder_camera, looks, area, name);
    }
    paintCoverBlocks(&map);
    try renderer.loadMap(&map, area);
    shot_scene.restage(&g, try shot_scene.terrainGame(area));
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-cover.png", area);

    var shore = try map_bundle.loadBundled(map_bundle.shore_fixture);
    defer shore.deinit();
    shot_scene.restage(&g, try sceneOn(renderer, &shore, area, false));
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-inlet.png", area);
    var painted = shore.cells();
    while (painted.next()) |c| {
        shore.terrain.levels.put(c, -shore.terrain.levels.at(c));
    }
    shore.fill(.water, arena.terrain.dry);
    shore.start = .{ .x = -2.25, .z = -1.25 };
    shot_scene.restage(&g, try sceneOn(renderer, &shore, area, false));
    try capture(renderer, font, &g, vision.early_afternoon, play, "terrain-headland.png", area);
}

fn captureCentipedeShallows(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    const terrain = arena.terrain;
    const kinds = [_]terrain.WaterKind{ .clear, .murkwater };
    const columns = 2;
    var sheet = capture_image.Sheet.init(kinds.len * columns, columns, 460, 460);
    defer sheet.deinit();
    defer reloadFixture(renderer, area);
    for (kinds, 0..) |kind, row| {
        var map = world.World{ .start = .{ .x = 4.75, .z = 3.5 } };
        defer map.deinit();
        _ = try map.add(.{ .kind = .twinned_centipede, .x = 0, .z = 0 });
        var cells = terrain.Window.around(0, 0, 5, 5).cells();
        while (cells.next()) |cell| map.terrain.water.put(cell, kind.storeShallow());
        try renderer.loadMap(&map, area);
        var g = sim.Game.fresh(area);
        defer g.deinit();
        const foe = try shot_scene.prepareCentipede(&g, area);
        const motion = &foe.centipede_motion.?;
        foe.state = .chase;
        for (0..sim_time.ticksOf(0.46)) |_| g.update(.{}, area);
        if (!foe.buried()) return error.CentipedeNotTunneling;
        for (0..columns) |column| {
            const target = if (column == 0) foe.centipedeHead().pos else foe.pos;
            const camera = lookFrom(target.add(v(3.2, 5.6, 4.6)), target, 4.3);
            try sceneTile(&sheet, row * columns + column, renderer, &g, camera, vision.noon, g.time, looks, area);
            if (column != 0) break;
            motion.enter(.breaching);
            for (0..sim_time.ticksOf(foe_model.Centipede.breach_tell + 0.23)) |_| g.update(.{}, area);
            if (motion.burrow != .rising) return error.CentipedeNotSurfacing;
        }
    }
    try sheet.save(folder ++ "/centipede-shallows.png");
}

fn captureShallows(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    const terrain = arena.terrain;
    var map = world.World{ .start = .{ .x = -3.2, .z = 0.25 } };
    defer map.deinit();
    var painted = map.cells();
    while (painted.next()) |c| {
        const x, const z = terrain.center(c);
        if (@abs(z) > (if (@abs(x) > 2.5) @as(f32, 0.75) else 1.75) or @abs(x) > 3) continue;
        map.terrain.water.put(c, (if (x < 0) terrain.WaterKind.clear else terrain.WaterKind.murkwater).storeShallow());
    }
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const camera = lookFrom(v(-3, 13, 13), calc.zero, 6.5);
    const stroll = hero_action.Input{ .move = v(1, 0, 0) };
    for (0..sim_time.ticksOf(0.12)) |_| g.update(stroll, area);
    try saveScene(renderer, &g, camera, looks, area, folder ++ "/water-shallows.png");
    for (0..sim_time.ticksOf(0.46)) |_| g.update(stroll, area);
    try saveWake(renderer, &g, looks, area, folder ++ "/water-wake.png");
    for (0..sim_time.ticksOf(0.55)) |_| g.update(stroll, area);
    try saveWake(renderer, &g, looks, area, folder ++ "/murkwater-wake.png");
    try capture(renderer, font, &g, vision.noon, playing(looks), folder ++ "/murkwater-shallows.png", area);
    try captureShallowEdges(renderer, looks, area, folder);
}

fn saveWake(renderer: *lighting.Renderer, g: *const sim.Game, looks: Looks, area: *arena.Arena, name: []const u8) !void {
    const wake = v(g.pos.x + 0.1, g.pos.y, g.pos.z);
    try saveScene(renderer, g, lookFrom(v(wake.x - 1.5, wake.y + 6, wake.z + 6), wake, 3), looks, area, name);
}

fn steppedLiquid(kind: arena.terrain.WaterKind) world.World {
    const terrain = arena.terrain;
    var map = world.World{ .start = .{ .x = -4.25, .z = 2.75 } };
    var painted = map.cells();
    while (painted.next()) |c| {
        const x, const z = terrain.center(c);
        if (x > 3.5 and @abs(z) < 3) map.terrain.levels.put(c, 1);
        if (@abs(z) > 1.5 or x < -3 or x > 5) continue;
        if (x > -0.5 and x < 2) {
            map.terrain.levels.put(c, -1);
            map.terrain.water.put(c, kind.store(0));
        } else map.terrain.water.put(c, kind.storeShallow());
    }
    return map;
}

pub fn captureLiquidLooks(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    const Look = liquids.Look;
    const studies = [_]liquids.Depths{
        .{},
        .{ .deep = .{ .opacity = 35 }, .shallows = .{ .opacity = 35 } },
        .{ .deep = .{ .hue = 150 }, .shallows = Look{ .red = 180, .green = 60, .blue = 160 } },
        .{ .deep = .{ .brightness = 40 }, .shallows = .{ .brightness = 170, .saturation = 30 } },
    };
    const kinds = std.enums.values(arena.terrain.WaterKind);
    var sheet = capture_image.Sheet.init(studies.len * kinds.len, studies.len, 480, 480);
    defer sheet.deinit();
    defer reloadFixture(renderer, area);
    for (kinds, 0..) |kind, row| {
        var map = steppedLiquid(kind);
        defer map.deinit();
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        g.time = 7.3;
        for (studies, 0..) |study, column| {
            var edited = looks;
            enum_fields.at(&edited.liquids, kind).* = study;
            try sceneTile(&sheet, studies.len * row + column, renderer, &g, lookFrom(v(-1.5, 10, 10), v(1, -0.2, 0), 7.6), vision.noon, g.time, edited, area);
        }
    }
    try sheet.save(folder ++ "/liquid-looks.png");
}

fn captureShallowEdges(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    const terrain = arena.terrain;
    inline for (.{ terrain.WaterKind.clear, terrain.WaterKind.murkwater, terrain.WaterKind.fungal_soup }, .{ "/shallows-edges", "/murkwater-edges", "/fungal-soup-edges" }) |kind, name| {
        var map = steppedLiquid(kind);
        defer map.deinit();
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        g.time = 7.3;
        try saveSceneAt(renderer, &g, lookFrom(v(-1.5, 10, 10), v(0.5, -0.5, 0), 7), vision.noon, g.time, looks, area, folder ++ name ++ ".png");
        try saveSceneAt(renderer, &g, lookFrom(v(-3, 9, 7), v(3.5, 1.2, 0), 4), vision.noon, g.time, looks, area, folder ++ name ++ "-ledge.png");
    }
}

fn capturePondStudies(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    defer reloadFixture(renderer, area);
    const Kind = arena.terrain.WaterKind;
    const Study = struct { kind: Kind, basin: shot_check.Basin, name: []const u8 };
    for ([_]Study{
        .{ .kind = .clear, .basin = .pond, .name = folder ++ "/water-reflection.png" },
        .{ .kind = .murkwater, .basin = .pond, .name = folder ++ "/murkwater-reflection.png" },
        .{ .kind = .fungal_soup, .basin = .pond, .name = folder ++ "/fungal-soup-reflection.png" },
        .{ .kind = .clear, .basin = .puddle, .name = folder ++ "/puddle-reflection.png" },
        .{ .kind = .murkwater, .basin = .puddle, .name = folder ++ "/murkwater-puddle-reflection.png" },
    }) |study| {
        var pond = try reflectionPond(study.kind, study.basin);
        defer pond.deinit();
        _ = try pond.add(.{ .kind = .standing_torch, .x = -2.5, .z = -3.6, .seed = 5 });
        _ = try pond.add(.{ .kind = .boulder, .x = 2.6, .z = -3.7, .seed = 11 });
        var g = try sceneOn(renderer, &pond, area, true);
        defer g.deinit();
        try saveScene(renderer, &g, shot_check.reflectionCamera(), looks, area, study.name);
    }
    for ([_]Kind{ .clear, .murkwater }, [_][]const u8{ folder ++ "/water-rain.png", folder ++ "/murkwater-rain.png" }) |kind, name| {
        var pond = try reflectionPond(kind, .puddle);
        defer pond.deinit();
        var g = try sceneOn(renderer, &pond, area, true);
        defer g.deinit();
        g.weather = shot_scene.storm;
        const target = v(-2.5, 0, -2);
        const camera = shot_scene.rainCloseUp(target);
        const frame = try shot_scene.captureScene(renderer, &g, camera, looks, area);
        defer rl.unloadImage(frame);
        if (kind == .murkwater) try checkGreenShallows(frame, camera, target);
        try capture_image.saveImage(frame, name);
    }
}

fn captureThickLighting(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    try captureLiquidLighting(renderer, looks, area, .murkwater, folder ++ "/murkwater-shallows", checkGreenShallows);
    try captureLiquidLighting(renderer, looks, area, .fungal_soup, folder ++ "/fungal-soup-shallows", checkWarmShallows);
}

fn captureLiquidLighting(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, kind: arena.terrain.WaterKind, comptime prefix: []const u8, checkHue: *const fn (rl.Image, rl.Camera3D, V) anyerror!void) !void {
    var pond = try reflectionPond(kind, .puddle);
    defer pond.deinit();
    var g = try sceneOn(renderer, &pond, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const target = v(0.2, 0, 1.5);
    const camera = lookFrom(target.add(v(2, 5, 5)), target, 4.5);
    const Study = struct { clock: f32, lantern: bool = false, name: []const u8 };
    for ([_]Study{
        .{ .clock = vision.noon, .name = prefix ++ "-day.png" },
        .{ .clock = vision.dusk, .name = prefix ++ "-dusk.png" },
        .{ .clock = vision.midnight, .name = prefix ++ "-night.png" },
        .{ .clock = vision.midnight, .lantern = true, .name = prefix ++ "-lantern.png" },
    }) |study| {
        g.traveler.lantern = study.lantern;
        const frame = try captureSceneAt(renderer, &g, camera, study.clock, 0, looks, area);
        defer rl.unloadImage(frame);
        checkHue(frame, camera, target) catch |err| {
            std.debug.print("Liquid hue check failed in {s}\n", .{study.name});
            return err;
        };
        try capture_image.saveImage(frame, study.name);
    }
}

fn checkGreenShallows(frame: rl.Image, camera: rl.Camera3D, center: V) !void {
    if (!shallowsKeep(frame, camera, center, .murkwater)) return error.MurkwaterShallowsLostGreen;
}

fn checkWarmShallows(frame: rl.Image, camera: rl.Camera3D, center: V) !void {
    if (!shallowsKeep(frame, camera, center, .fungal_soup)) return error.FungalSoupShallowsLostOrange;
}

fn shallowsKeep(frame: rl.Image, camera: rl.Camera3D, center: V, liquid: fx.Belch.Liquid) bool {
    var kept: usize = 0;
    for ([_]V{ calc.zero, v(-0.45, 0, 0), v(0.45, 0, 0), v(0, 0, -0.45), v(0, 0, 0.45) }) |offset| {
        const pixel = rl.getWorldToScreenEx(center.add(offset), camera, frame.width, frame.height);
        const color = shot_scene.colorAt(frame, pixel);
        if (switch (liquid) {
            .murkwater => color.g > color.r and color.g > color.b,
            .fungal_soup => color.r > color.g and color.g > color.b,
        }) kept += 1;
    }
    return kept >= 4;
}

fn captureFungalSoup(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    const terrain = arena.terrain;
    const soup = terrain.WaterKind.fungal_soup;
    var map = try map_bundle.loadBundled(map_bundle.mushroom_fixture);
    defer map.deinit();
    map.start = .{ .x = 0, .z = 2.5 };
    var cells = terrain.Window.around(0, 0, 12, 10).cells();
    while (cells.next()) |c| {
        const x, const z = terrain.center(c);
        map.terrain.cover.put(c, if (x + 0.9 * @sin(z * 1.2) < 0) .fungal_dirt else .dark_fungal_dirt);
        map.terrain.border.put(c, .natural);
        if (@abs(x + 3) < 2 and @abs(z) < 2) {
            map.terrain.levels.put(c, -1);
            map.terrain.water.put(c, soup.store(0));
        } else if (@abs(x - 2.5) < 2.3 - 0.5 * @sin(z * 1.7) and @abs(z) < 2.6) map.terrain.water.put(c, soup.storeShallow());
    }
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    try saveScene(renderer, &g, play_view.cameraFor(&g), looks, area, folder ++ "/fungal-soup-play.png");
    try saveScene(renderer, &g, play_camera.at(v(-0.5, 0, 0), 4), looks, area, folder ++ "/fungal-soup.png");
    for (0..sim_time.ticksOf(0.7)) |_| g.update(.{ .move = v(0.75, 0, -0.65) }, area);
    if (area.wadingAt(g.pos) == null) return error.HeroMissedSoup;
    try saveWake(renderer, &g, looks, area, folder ++ "/fungal-soup-wake.png");
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(&map, map_bundle.mushroom_fixture, renderer, looks, area, false);
    session.editor.arm(.{ .shallows = soup });
    session.look.selectModel(.floor);
    session.panel.tab = .object;
    session.editor.orbit.dist = 12;
    try session.shootFixture(renderer, viewer, font, area, folder ++ "/fungal-soup-brush.png");
}

fn captureBelch(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, comptime folder: []const u8) !void {
    try captureLiquidBelch(renderer, looks, area, .murkwater, folder ++ "/murkwater-belch");
    try captureLiquidBelch(renderer, looks, area, .fungal_soup, folder ++ "/fungal-soup-belch");
}

fn captureLiquidBelch(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, kind: arena.terrain.WaterKind, comptime prefix: []const u8) !void {
    var pond = try reflectionPond(kind, .pond);
    defer pond.deinit();
    pond.start.z = 6;
    var g = try sceneOn(renderer, &pond, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const spot = v(0.5, area.groundMap().surfaceY(0.5, -0.5), -0.5);
    g.fx.belch(spot, fx.Belch.Liquid.of(kind).?);
    const camera = lookFrom(spot.add(v(0.8, 2.5, 3.6)), spot.add(v(0, 0.14, 0)), 2.1);
    var elapsed: usize = 0;
    while (g.fx.belches[0].progress() < 0.7) : (elapsed += 1) {
        if (elapsed >= shot_scene.harness_ticks) return error.BelchDidNotRise;
        g.fx.update(sim_time.tick, area);
    }
    try saveScene(renderer, &g, camera, looks, area, prefix ++ ".png");
    while (g.fx.belches[0].life > 0) : (elapsed += 1) {
        if (elapsed >= shot_scene.harness_ticks) return error.BelchDidNotFinish;
        g.fx.update(sim_time.tick, area);
    }
    for (0..sim_time.ticksOf(0.28)) |_| g.fx.update(sim_time.tick, area);
    try saveScene(renderer, &g, camera, looks, area, prefix ++ "-gas.png");
    for (0..sim_time.ticksOf(0.44)) |_| g.fx.update(sim_time.tick, area);
    try saveScene(renderer, &g, camera, looks, area, prefix ++ "-waft.png");
}

pub fn captureSwamp(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.corruptor_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.clearFoes();
    g.pos = v(1.4, 0, 2.9);
    g.time = 20;
    const Study = struct { phase: f32, weather: placement.LocalWeather, strength: @import("weather_plan.zig").Strength = .normal, name: []const u8, basin: bool = false };
    for ([_]Study{
        .{ .phase = vision.noon, .weather = .clear, .name = "swamp-clear.png" },
        .{ .phase = vision.noon, .weather = .clear, .basin = true, .name = "swamp-rising-mist.png" },
        .{ .phase = vision.noon, .weather = .moderate, .basin = true, .name = "swamp-acid-rain.png" },
        .{ .phase = vision.midnight, .weather = .acid_rain, .name = "swamp-acid-rain-night.png" },
        .{ .phase = vision.noon, .weather = .sunbeams, .name = "swamp-sunbeams.png" },
        .{ .phase = vision.noon, .weather = .swamp, .name = "swamp-murk.png" },
        .{ .phase = vision.midnight, .weather = .swamp, .name = "swamp-murk-night.png" },
        .{ .phase = vision.noon, .weather = .fog, .strength = .light, .name = "fog-light.png" },
        .{ .phase = vision.noon, .weather = .fog, .name = "fog-normal.png" },
        .{ .phase = vision.noon, .weather = .fog, .strength = .heavy, .name = "fog-heavy.png" },
        .{ .phase = vision.midnight, .weather = .fog, .strength = .heavy, .name = "fog-heavy-night.png" },
    }) |study| {
        g.local_weather = .{};
        g.local_weather.advanceBasin(4, study.basin);
        g.local_weather.advance(4, g.pos, g.weather, .{ .weather = study.weather, .strength = study.strength });
        try shot_scene.saveSceneAt(renderer, &g, play_view.cameraFor(&g), study.phase, 0, looks, area, study.name);
    }
}

pub fn captureGroundFog(renderer: *lighting.Renderer, g: *sim.Game, camera: rl.Camera3D, looks: Looks, area: *arena.Arena) !void {
    const phase = vision.phaseAtHour(5);
    g.time = 20;
    g.weather = .{ .phase = .fog, .duration = 45, .seed = 42 };
    const clear = try captureSceneAt(renderer, g, camera, phase, 0, looks, area);
    defer rl.unloadImage(clear);
    g.weather.age = 20;
    const fog = try captureSceneAt(renderer, g, camera, phase, 0, looks, area);
    defer rl.unloadImage(fog);
    const changed = shot_scene.countPixels(clear, fog, shot_scene.pixelChanged);
    if (changed < 1000) return error.GroundFogNotVisible;
    g.weather.age = g.weather.duration;
    const after = try captureSceneAt(renderer, g, camera, phase, 0, looks, area);
    defer rl.unloadImage(after);
    if (shot_scene.imageHash(clear) != shot_scene.imageHash(after)) return error.GroundFogDidNotClear;
    try capture_image.saveImage(clear, "weather-fog-clear.png");
    try capture_image.saveImage(fog, "weather-fog-morning.png");
}

pub fn captureSnagShadows(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .floor_w = 40, .floor_d = 40, .start = .{ .x = 0, .z = 6 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .snag, .x = -2.4, .z = 0, .scale = 1.3, .yaw = 62, .seed = 53 });
    _ = try map.add(.{ .kind = .snag, .x = 2.4, .z = 0, .lean = 18, .lean_dir = 250, .seed = 75 });
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.traveler.lantern = false;
    const camera = lookFrom(v(0, 13, 12), v(0, 1, -1), 13);
    const hours = [_]f32{ 7, 9, 12 };
    var strip = capture_image.Sheet.init(hours.len, hours.len, 500, 500);
    defer strip.deinit();
    for (hours, 0..) |hour, i| try sceneTile(&strip, i, renderer, &g, camera, vision.phaseAtHour(hour), 0, looks, area);
    try strip.save("snag-shadows.png");
}

pub fn captureFungalSnags(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .floor_w = 40, .floor_d = 40, .start = .{ .x = -1.4, .z = 2.6 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .snag, .x = -5.4, .z = -0.4, .seed = 75 });
    const spreads = std.enums.values(@FieldType(@import("generation.zig").FungalSnag, "spread"));
    for (spreads, 0..) |spread, i| {
        const x = -2.4 + 2.9 * @as(f32, @floatFromInt(i));
        _ = try map.add(.{ .kind = .fungal_snag, .x = x, .z = -0.6, .yaw = 40 * x, .lean = 5, .lean_dir = 90, .seed = 53 + i, .style = .{ .fungal_snag = .{ .spread = spread } } });
        _ = try map.add(.{ .kind = .fungal_snag, .x = x - 0.8, .z = -4.2, .yaw = 70 * x, .scale = 0.85, .seed = 8 + i, .style = .{ .fungal_snag = .{ .spread = spread, .caps = .crowded, .shelves = .large } } });
    }
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.traveler.lantern = false;
    try shot_scene.saveScene(renderer, &g, play_camera.at(v(0.2, 0.8, -1), 11), looks, area, "fungal-snags.png");
    try shot_scene.saveScene(renderer, &g, lookFrom(v(2.6, 4.2, 6.5), v(1.9, 1.7, -0.6), 5.6), looks, area, "fungal-snags-close.png");
}

pub fn captureRaisedCasters(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .floor_w = 30, .floor_d = 30, .start = .{ .x = 1.8, .z = 3.2 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .tree, .x = -1.4, .z = -0.9, .scale = 1.3, .lean = 16, .lean_dir = 85, .seed = 7 });
    _ = try map.add(.{ .kind = .pier, .x = 0.3, .z = -2.4, .yaw = 27, .shape = .{ .w = 0.72, .d = 0.50, .top = 5.2 } });
    _ = try map.add(.{ .kind = .boulder, .x = -1.7, .z = 1.8, .yaw = 49, .scale = 1.38, .lift = 0.55, .lean = 23, .lean_dir = 78 });
    defer reloadFixture(renderer, area);
    const camera = lookFrom(v(8, 8.1, 12), v(-0.45, 1.6, -0.1), 10.5);
    const low = lookFrom(v(7.2, 2, 8.2), v(-0.45, 2.3, 0), 9);
    const times = [_]f32{ vision.morning, vision.afternoon, vision.midnight };
    var strip = capture_image.Sheet.init(times.len * 2, times.len, 380, 380);
    defer strip.deinit();
    for (0..2) |level| {
        if (level > 0) arena.terrain.paint(&map, -8, -1, -6, 3, 1);
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        g.traveler.lantern = true;
        for (times, 0..) |phase, i| {
            try sceneTile(&strip, level * times.len + i, renderer, &g, if (level > 0 and i == times.len - 1) low else camera, phase, 0, looks, area);
        }
    }
    try strip.save("raised-casters.png");
}

pub fn captureFoliage(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .floor_w = 40, .floor_d = 40, .start = .{ .x = 0, .z = 8 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .snag, .x = -3, .z = -2, .seed = 53 });
    _ = try map.add(.{ .kind = .tree, .x = 3.2, .z = -2.4, .scale = 0.8, .seed = 7 });
    _ = try map.add(.{ .kind = .bush, .x = 1.7, .z = 0.5, .scale = 0.45, .seed = 5 });
    const kinds = [_]placement.Kind{ .grass, .tall_grass, .grass, .flowers, .grass, .cattails };
    for (0..70) |i| {
        const angle = @as(f32, @floatFromInt(i)) * std.math.phi * std.math.tau;
        const reach = 0.28 * @sqrt(@as(f32, @floatFromInt(i)));
        _ = try map.add(.{ .kind = kinds[i % kinds.len], .x = reach * @cos(angle), .z = 1 + reach * @sin(angle), .seed = i });
    }
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.traveler.lantern = false;
    const camera = lookFrom(v(0, 9, 10), v(0, 0.9, 0.2), 6.6);
    const away = g.pos;
    const Walk = struct { from: V, speed: V };
    const runner = Walk{ .from = v(-4, 0, 1.2), .speed = v(hero_motion.sprint_speed, 0, 0) };
    const moments = [_]struct { time: f32, at: V = undefined, walk: ?Walk = null }{
        .{ .time = 2, .at = away },
        .{ .time = 3.6, .at = away },
        .{ .time = 0.6, .walk = runner },
        .{ .time = 0.75, .walk = runner },
        .{ .time = 0.95, .walk = runner },
        .{ .time = 1.4, .walk = runner },
    };
    var sheet = capture_image.Sheet.init(moments.len, 2, 700, 700);
    defer sheet.deinit();
    for (moments, 0..) |moment, i| {
        g.time = moment.time;
        g.pos = moment.at;
        if (moment.walk) |walk| {
            renderer.tracks.reset();
            g.face = v(1, 0, 0);
            const frames: usize = @intFromFloat(@round(moment.time / frame_dt));
            for (0..frames + 1) |frame| {
                const time = @as(f32, @floatFromInt(frame)) * frame_dt;
                g.pos = walk.from.add(walk.speed.scale(time));
                renderer.tracks.hero.follow(g.pos, g.face, time);
                g.time = time;
            }
        }
        try sceneTile(&sheet, i, renderer, &g, camera, vision.noon, 0, looks, area);
    }
    try sheet.save("foliage.png");
}
