const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const shot_ui = @import("shot_ui.zig");
const wardrobe = @import("wardrobe.zig");
const shot_check = @import("shot_check.zig");
const arena = @import("arena.zig");
const dragonfly = @import("dragonfly.zig");
const calc = @import("calc.zig");
const hero_action = @import("hero_action.zig");
const play_view = @import("play_view.zig");
const shot_scene = @import("shot_scene.zig");
const capture_image = @import("capture.zig");
const driver = @import("driver.zig");
const editor = @import("editor.zig");
const editor_look = @import("editor_look.zig");
const editor_panel = @import("editor_panel.zig");
const editor_view = @import("editor_view.zig");
const fx = @import("fx.zig");
const game_projectiles = @import("game_projectiles.zig");
const hud_title = @import("hud_title.zig");
const lighting = @import("lighting.zig");
const loot_model = @import("loot.zig");
const menu = @import("menu.zig");
const play_camera = @import("play_camera.zig");
const render_target = @import("render_target.zig");
const rest_model = @import("rest.zig");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const sim_time = @import("sim_time.zig");
const progression = @import("progression.zig");
const cave_model = @import("cave.zig");
const map_items = @import("map_items.zig");
const foe_model = @import("foe.zig");

const V = rl.Vector3;
const v = V.init;

const EditorSession = @import("editor_session.zig").Session;
const Travel = @import("cave_travel.zig").Travel;
const Viewer = @import("hero_view.zig").Viewer;

const Looks = wardrobe.Looks;
const SceneProbe = shot_check.SceneProbe;
const cameraFor = play_view.cameraFor;
const capture = shot_scene.capture;
const checkFinish = shot_check.checkFinish;
fn curtainAtMost(level: f32, g: *const sim.Game) bool {
    return g.restCurtain() <= level;
}
const draw = play_view.draw;
const frame_dt = driver.frame_dt;
fn leftCloseUp(_: void, g: *const sim.Game) bool {
    return !g.crystalCloseUp();
}
const lookFrom = shot_scene.lookFrom;
fn openCrystalMenu(ui: *menu.State, g: *sim.Game, area: *arena.Arena) !void {
    try waitFor(g, area, ui, menu.State.openCrystal, error.CrystalMenuNeverOpened);
}
const playing = play_view.playing;
const reloadFixture = shot_scene.reloadFixture;
const saveScene = shot_scene.saveScene;
const sceneOn = shot_scene.sceneOn;
const sceneTile = shot_scene.sceneTile;
const waitFor = shot_scene.waitFor;

pub fn captureFogDoor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .start = .{ .x = -0.6, .z = 1.6 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .fog_door, .x = 0, .z = 0, .yaw = -20, .boss = 1, .shape = @import("jitter.zig").defaultShape(.fog_door) });
    _ = try map.add(.{ .kind = .mother_lantern, .x = 3, .z = -8, .boss = 1 });
    var g = try sceneOn(renderer, &map, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.face = calc.dirXZ(g.pos, calc.zero);
    g.vision.reveal(g.pos, area);
    const camera = cameraFor(&g);
    try saveScene(renderer, &g, camera, looks, area, "fog-door.png");
    const target = v(0, 1.35, 0);
    const close = lookFrom(target.add(v(-1, 1.9, 8)), target, 4);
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

    var session = EditorSession.init(null);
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

pub fn captureFogRest(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.intro_map);
    defer map.deinit();
    const fog = map.placements.items[editor.firstOfKind(map.placements.items, .fog_door) orelse return error.MissingFogDoor];
    var nearest: ?placement.Placement = null;
    for (map.placements.items) |p| if (p.kind == .crystal) {
        const d = calc.distXZ(v(p.x, 0, p.z), v(fog.x, 0, fog.z));
        if (nearest == null or d < calc.distXZ(v(nearest.?.x, 0, nearest.?.z), v(fog.x, 0, fog.z))) nearest = p;
    };
    const crystal = nearest orelse return error.MissingCrystal;
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    const foot = v(crystal.x, 0, crystal.z);
    var rested = false;
    inline for (0..6) |side| {
        var g = sim.Game.fresh(area);
        defer g.deinit();
        g.weather = .forArea(area, shot_scene.weather_seed);
        g.placeFoes(area.spawns(), area);
        const toward = calc.Rotation.of(@as(f32, side) * std.math.tau / 6).yaw(calc.dirXZ(foot, v(fog.x, 0, fog.z)));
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

pub fn captureIronGate(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .start = .{ .x = -1.4, .z = 1.5 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .iron_gate, .x = 0, .z = -1.2, .yaw = 155 });
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.face = calc.dirXZ(g.pos, v(0, 0, -1.2));
    const camera = cameraFor(&g);
    try saveScene(renderer, &g, camera, looks, area, "iron-gate-closed.png");

    const target = v(0, 2.1, -1.2);
    const close = lookFrom(target.add(v(1.5, 1.9, 8)), target, 5.3);
    try saveScene(renderer, &g, close, looks, area, "iron-gate-detail.png");

    area.openGate(0);
    area.advanceGates(arena.Gate.lift_time / 2);
    try saveScene(renderer, &g, camera, looks, area, "iron-gate-lifting.png");
    area.advanceGates(arena.Gate.lift_time / 2);
    try saveScene(renderer, &g, camera, looks, area, "iron-gate-open.png");
}

pub fn captureDropLadder(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    defer reloadFixture(renderer, area);
    const names = .{
        .{ 1, "ladder-low" },
        .{ 4, "ladder-tall" },
    };
    inline for (names) |entry| {
        const levels, const name = entry;
        var map = world.World{ .start = .{ .x = 0.25, .z = 2.5, .yaw = 180 } };
        defer map.deinit();
        arena.terrain.paint(&map, -5, 5, -8, 0, levels);
        _ = try map.add(.{ .kind = .ladder, .x = 0.25, .z = 0.25, .yaw = 180, .raised = true });
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        const ladder = area.groundMap().ladders.constSlice()[0];
        const below = g.pos;
        const rise = ladder.high - ladder.low;
        const target = v(ladder.x, rise / 2, ladder.z);
        const side = lookFrom(target.add(v(7, 1.5, 6)), target, rise + 2.7);
        const lip = v(ladder.x, ladder.high, ladder.z);
        const close = lookFrom(lip.add(v(2.4, 1.5, 3)), lip, 2.4);
        try saveScene(renderer, &g, cameraFor(&g), looks, area, name ++ "-raised-below.png");
        try saveScene(renderer, &g, side, looks, area, name ++ "-raised-side.png");
        g.pos = ladder.endpoint(.top);
        g.face = v(-ladder.dx, 0, -ladder.dz);
        try saveScene(renderer, &g, cameraFor(&g), looks, area, name ++ "-raised-top.png");
        g.pos = g.pos.add(v(-1.6, 0, -0.6));
        try saveScene(renderer, &g, close, looks, area, name ++ "-raised-detail.png");
        area.dropLadder(0);
        _ = area.advanceLadders(ladder.dropTime() * 0.7);
        try saveScene(renderer, &g, side, looks, area, name ++ "-dropping-side.png");
        _ = area.advanceLadders(ladder.dropTime());
        g.pos = ladder.endpoint(.top);
        try saveScene(renderer, &g, cameraFor(&g), looks, area, name ++ "-dropped-top.png");
        g.pos = below;
        try saveScene(renderer, &g, cameraFor(&g), looks, area, name ++ "-dropped-below.png");
        try saveScene(renderer, &g, side, looks, area, name ++ "-dropped-side.png");
        g.pos = ladder.endpoint(.foot);
        g.climb = area.ladderReach(g.pos);
        g.climb.?.t = 0.5;
        _ = area.climbStep(&g.climb.?, &g.pos, &g.face, 0);
        try saveScene(renderer, &g, cameraFor(&g), looks, area, name ++ "-climb.png");
    }
}

pub fn waterfallMap(floor_w: f32, floor_d: f32, at: V) world.World {
    const terrain = arena.terrain;
    var map = world.World{ .floor_w = floor_w, .floor_d = floor_d, .start = .{ .x = at.x, .z = at.z + 1.8 } };
    terrain.paint(&map, at.x - 7, at.x + 7, at.z - 8, at.z - 2, 1);
    terrain.paint(&map, at.x - 5, at.x - 0.5, at.z - 2, at.z + 2, -1);
    terrain.paint(&map, at.x + 0.5, at.x + 5, at.z - 2, at.z + 2, -1);
    var painted = map.cells();
    while (painted.next()) |c| {
        const cx, const cz = terrain.center(c);
        const x, const z = .{ cx - at.x, cz - at.z };
        const kind: terrain.WaterKind = if (x < 0) .clear else .murkwater;
        if (map.terrain.levels.at(c) == -1) {
            map.terrain.water.put(c, kind.store(0));
        } else if ((map.terrain.levels.at(c) == 1 and z > -7 and @abs(@abs(x) - 2.5) < 1) or
            (map.terrain.levels.at(c) == 0 and @abs(@abs(x) - 2.5) < 1.5 and z > 2 and z < 4))
        {
            map.terrain.water.put(c, kind.storeShallow());
        }
    }
    return map;
}

pub fn captureWaterfalls(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const side = @import("terrain_grid.zig").default_floor;
    var map = waterfallMap(side, side, v(0, 0, 0));
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "waterfall-play.png");
    const close = lookFrom(v(2, 4, 9), v(0, 0.65, -1), 5.2);
    try saveScene(renderer, &g, close, looks, area, "waterfall-close.png");
    try shot_scene.saveSceneAt(renderer, &g, close, vision.noon, 0.14, looks, area, "waterfall-later.png");
}

fn rolledTo(progress: f32, g: *const sim.Game) bool {
    return g.current.action != .roll or g.actionProgress() >= progress;
}

pub fn captureDodge(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const view = cameraFor(&g);
    const move = v(1, 0, 0);
    g.update(.{ .roll = true, .move = move }, area);
    inline for (.{ "launch", "tumble", "landing" }, .{ 0.15, 0.55, 0.92 }) |name, progress| {
        try waitFor(&g, area, progress, rolledTo, error.DodgeStalled);
        try saveScene(renderer, &g, view, looks, area, "dodge-" ++ name ++ ".png");
    }
}

pub fn captureTorrents(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    defer reloadFixture(renderer, area);
    const terrain = arena.terrain;
    const Pair = struct { kinds: [2]terrain.WaterKind, name: []const u8 };
    inline for ([_]Pair{
        .{ .kinds = .{ .clear, .murkwater }, .name = "torrent-water" },
        .{ .kinds = .{ .fungal_soup, .lava }, .name = "torrent-thick" },
    }) |pair| {
        var map = world.World{ .start = .{ .x = 0, .z = 3.2 } };
        defer map.deinit();
        terrain.paint(&map, -8, 8, -9, -2, 1);
        for ([_]f32{ -6, 0.5 }, pair.kinds) |left, kind| {
            terrain.paint(&map, left, left + 5.5, -2, 2, -1);
            terrain.paint(&map, left + 1, left + 4.5, -6, -2, 0);
            terrain.paint(&map, left + 2, left + 3.5, -2, -1, 0);
            const window = terrain.Window.around(left + 2.75, -2, 2.7, 3.95);
            var cells = window.cells();
            while (cells.next()) |c| switch (map.terrain.levels.at(c)) {
                0 => map.terrain.water.put(c, kind.store(1)),
                -1 => map.terrain.water.put(c, kind.store(0)),
                else => {},
            };
        }
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        if (area.groundMap().stranded_water or !area.groundMap().pouring()) return error.TorrentDrained;
        for (0..sim_time.ticksOf(1.5)) |_| g.update(.{}, area);
        try saveScene(renderer, &g, cameraFor(&g), looks, area, pair.name ++ "-play.png");
        for ([_]f32{ -3.25, 3.25 }, pair.kinds) |x, kind| {
            const close = lookFrom(v(x + 2.6, 4.6, 6), v(x, 0.35, -1.2), 5.4);
            var name: [64]u8 = undefined;
            try saveScene(renderer, &g, close, looks, area, try std.fmt.bufPrintZ(&name, "torrent-{s}.png", .{@tagName(kind)}));
        }
        const later = 0.14;
        for (0..sim_time.ticksOf(later)) |_| g.update(.{}, area);
        try shot_scene.saveSceneAt(renderer, &g, lookFrom(v(-0.65, 4.6, 6), v(-3.25, 0.35, -1.2), 5.4), vision.noon, later, looks, area, pair.name ++ "-later.png");
    }
}

pub fn captureBoulderFractures(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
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
    const close = play_camera.at(v(0, 1.1, -2.3), 4.1);
    try saveScene(renderer, &g, close, looks, area, "boulder-fractures-close.png");
    if (area.crackBoulder(2) != .cracked) return error.MissingBoulderFracture;
    _ = area.advanceBoulders(null, 0.65);
    try saveScene(renderer, &g, close, looks, area, "boulder-fractures-hit.png");
}

pub fn captureLavaCave(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.lava_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "lava-cave.png");
    g.pos = v(-0.45, 0, 4.5);
    const target = v(0, 0.55, -1.6);
    try saveScene(renderer, &g, lookFrom(target.add(v(-1.1, 5.2, 7.8)), target, 5.3), looks, area, "lava-cave-close.png");
}

pub fn captureWildlife(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{};
    defer map.deinit();
    defer reloadFixture(renderer, area);
    arena.terrain.paint(&map, 3, 12, -6, 3, -1);
    const pond = arena.terrain.cellAt(7.25, -1.25).?;
    {
        const ground = try arena.terrain.Ground.create();
        defer ground.destroy();
        ground.build(&map);
        if (!ground.fill(&map.terrain, pond)) return error.FixtureMissingPond;
    }
    const jellies = [_][2]f32{ .{ 5.2, -3.6 }, .{ 7.6, -1.8 }, .{ 9.6, -3.9 } };
    for (jellies, 0..) |at, i| _ = try map.add(.{ .kind = .jellyfish, .x = at[0], .z = at[1], .scale = 0.9 + 0.15 * calc.number(i), .seed = i + 2 });
    for ([_]placement.Kind{ .squirrel, .crab, .rat }, 0..) |kind, row| for (0..3) |i| {
        _ = try map.add(.{ .kind = kind, .x = -6 + 1.5 * calc.number(i), .z = -3 + 1.6 * calc.number(row), .yaw = 25 + 65 * calc.number(i), .seed = i + 4 });
    };
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.weather = .{};
    g.time = 12;
    g.pos = v(0.5, arena.floor_y, 2.4);
    for (0..240) |_| for (g.jellyfish.slice()) |*jelly| jelly.update(area.groundMap());
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "wildlife.png");
    try shot_scene.saveSceneAt(renderer, &g, cameraFor(&g), vision.midnight, 0, looks, area, "wildlife-night.png");
    const jelly = &g.jellyfish.constSlice()[1];
    for ([_][]const u8{ "jellyfish-open.png", "jellyfish-squeezed.png" }, [_]f32{ 0, 0.3 }) |name, phase| {
        while (@abs(jelly.phase - phase) > 0.01) for (g.jellyfish.slice()) |*each| each.update(area.groundMap());
        const camera = play_camera.at(v(jelly.pos[0], jelly.y, jelly.pos[1]), 2.6);
        try saveScene(renderer, &g, camera, looks, area, name);
        if (phase == 0) try (SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = camera }).checkParts(.jellyfish);
    }
    const squirrel = &g.squirrels.slice()[1];
    const crab = &g.crabs.slice()[1];
    try saveScene(renderer, &g, play_camera.at(squirrel.run.pos.add(v(0, 0.2, 0)), 1.8), looks, area, "squirrel-sitting.png");
    try saveScene(renderer, &g, play_camera.at(crab.run.pos.add(v(0, 0.1, 0)), 1.4), looks, area, "crab-resting.png");
    for (0..24) |_| {
        squirrel.update(squirrel.run.pos.add(v(-1, 0, 0.3)), sim_time.tick, area);
        crab.update(crab.run.pos.add(v(-1, 0, 0.6)), sim_time.tick, area);
    }
    try saveScene(renderer, &g, play_camera.at(squirrel.run.pos.add(v(0, 0.2, 0)), 1.8), looks, area, "squirrel-running.png");
    try saveScene(renderer, &g, play_camera.at(crab.run.pos.add(v(0, 0.1, 0)), 1.4), looks, area, "crab-fleeing.png");
}

pub fn captureAmbience(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{};
    defer map.deinit();
    defer reloadFixture(renderer, area);
    for (0..18) |i| {
        const n: f32 = @floatFromInt(i);
        const reed = placement.Placement{ .kind = .cattails, .x = -29 + 3 * @mod(n, 6), .z = -5 + 3.4 * @floor(n / 6), .seed = i };
        _ = try map.add(reed);
        if (i % 3 == 0) _ = try map.add(.{ .kind = .dragonfly, .x = reed.x, .z = reed.z, .yaw = 70 * n, .seed = i });
    }
    for ([_]placement.Kind{ .bellcap, .broadcap, .tablecap, .bellcap, .broadcap }, 0..) |kind, i| {
        const n: f32 = @floatFromInt(i);
        _ = try map.add(.{ .kind = kind, .x = -6 + 3.4 * n, .z = if (i % 2 == 0) -3.5 else 0.5, .seed = i + 3 });
    }
    for ([_]placement.Kind{ .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge, .crystal_growth }, 0..) |kind, i| {
        const n: f32 = @floatFromInt(i);
        _ = try map.add(.{ .kind = kind, .x = 16 + 2.9 * n, .z = if (i % 2 == 0) -2.4 else 0, .seed = i + 5 });
    }
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.weather = .{};
    g.time = 40;
    g.pos = v(-21, arena.floor_y, 3.4);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "ambience-dragonflies.png");
    const swarm = try std.heap.page_allocator.alloc(?dragonfly.Pose, area.dragonflies().len);
    defer std.heap.page_allocator.free(swarm);
    dragonfly.gather(swarm, .{ .pos = g.pos, .vision = &g.vision, .fade = null }, g.time, vision.hourOf(vision.noon), 0, area);
    const perched = for (swarm) |pose| {
        if (pose) |shown| if (shown.airborne == 0) break shown;
    } else return error.NoPerchedDragonfly;
    const camera = play_camera.at(perched.pos, 2.6);
    try saveScene(renderer, &g, camera, looks, area, "ambience-dragonfly-close.png");
    try (SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = camera }).checkParts(.dragonfly);
    g.pos = v(1, arena.floor_y, 3);
    inline for (.{ .{ vision.early_afternoon, "ambience-spores-day.png" }, .{ vision.midnight, "ambience-spores-night.png" } }) |study| {
        try shot_scene.saveSceneAt(renderer, &g, cameraFor(&g), study[0], 0, looks, area, study[1]);
    }
    g.traveler.lantern = true;
    inline for (.{ .{ 19, "ambience-glints-left.png" }, .{ 24, "ambience-glints-right.png" } }) |study| {
        g.pos = v(study[0], arena.floor_y, 2);
        try shot_scene.saveSceneAt(renderer, &g, play_camera.at(v(21.5, 0.8, -1), 7), vision.midnight, 0, looks, area, study[1]);
    }
}

pub fn captureFormations(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.formation_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "formations.png");
    for ([_]struct { target: V, name: []const u8 }{
        .{ .target = v(-3.6, 0.8, -1.2), .name = "formations-basalt.png" },
        .{ .target = v(3.4, 0.9, -1.2), .name = "formations-crystals.png" },
    }) |close| try saveScene(renderer, &g, play_camera.at(close.target, 6.2), looks, area, close.name);
}

fn burnsAt(z: f32, g: *const sim.Game) bool {
    const shots = g.shots.constSlice();
    return shots.len == 0 or shots[0].flight.tip.z <= z;
}

fn hasBounced(_: void, g: *const sim.Game) bool {
    const shots = g.shots.constSlice();
    return shots.len == 0 or (shots[0].flight.dir.x > 0.5 and shots[0].flight.tip.x > 6);
}

pub fn captureArrowPuzzles(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.arrow_fixture);
    defer map.deinit();
    const shot = &hero_action.charged_shot;
    for ([_]struct { x: f32, stop: ?f32, name: []const u8 }{
        .{ .x = -7, .stop = -2.4, .name = "arrow-fire" },
        .{ .x = 0, .stop = -2.4, .name = "arrow-frost" },
        .{ .x = 5, .stop = null, .name = "arrow-ricochet" },
        .{ .x = -7, .stop = -11, .name = "arrow-kindled" },
        .{ .x = 0, .stop = -11, .name = "arrow-snuffed" },
    }) |scene| {
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        g.pos = v(scene.x, 0, 2.5);
        g.face = v(0, 0, -1);
        g.traveler.arrows = 5;
        g.traveler.loadout = .{ .right_slot = 1 };
        g.aimBow(shot, area);
        game_projectiles.fireArrow(&g, shot, area);
        if (scene.stop) |z| try waitFor(&g, area, z, burnsAt, error.ArrowNeverArrived) else try waitFor(&g, area, {}, hasBounced, error.ArrowNeverBounced);
        const target = v(scene.x + @as(f32, if (scene.stop == null) 2 else 0), 0.6, -3);
        inline for (.{ "-day.png", "-night.png" }, .{ vision.noon, vision.midnight }) |suffix, phase| {
            var name: [48]u8 = undefined;
            try shot_scene.saveSceneAt(renderer, &g, play_camera.at(target, play_camera.height), phase, g.time, looks, area, try std.fmt.bufPrint(&name, "{s}" ++ suffix, .{scene.name}));
        }
        if (scene.stop == -2.4) {
            var name: [48]u8 = undefined;
            const tip = g.shots.constSlice()[0].flight.tip;
            try shot_scene.saveSceneAt(renderer, &g, play_camera.at(tip, 2.6), vision.noon, g.time, looks, area, try std.fmt.bufPrint(&name, "{s}-close.png", .{scene.name}));
        }
    }
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    for ([_]f32{ -7, 5 }, [_][2][]const u8{ .{ "arrow-course-fire-day.png", "arrow-course-fire-night.png" }, .{ "arrow-course-ricochet-day.png", "arrow-course-ricochet-night.png" } }) |x, names| {
        g.pos = v(x, 0, 2.5);
        g.face = v(0, 0, -1);
        g.traveler.arrows = 5;
        g.traveler.loadout = .{ .right_slot = 1 };
        g.current = .{};
        g.course_shown = 0;
        g.update(.{ .heavy = true, .heavy_held = true }, area);
        for (0..sim_time.ticksOf(1)) |_| g.update(.{ .heavy_held = true }, area);
        if (g.course_shown != 1) return error.CourseNeverShown;
        for (names, [_]f32{ vision.noon, vision.midnight }) |name, phase| try shot_scene.saveSceneAt(renderer, &g, play_camera.at(v(x + 2, 0.6, -3), play_camera.height), phase, g.time, looks, area, name);
    }
    g.current = .{};
    g.course_shown = 0;
    g.pos = v(-3, 0, 9);
    g.time = 0.72;
    for ([_]struct { target: V, name: []const u8 }{
        .{ .target = v(0, 0.55, 0), .name = "arrow-frost-bowl.png" },
        .{ .target = v(5, 0.85, -5), .name = "arrow-ricochet-stone.png" },
        .{ .target = v(-7, 0.55, -9), .name = "arrow-cold-brazier.png" },
        .{ .target = v(-7, 0.85, -5), .name = "arrow-cold-torch.png" },
    }) |close| try saveScene(renderer, &g, play_camera.at(close.target, 2.8), looks, area, close.name);
}

pub fn captureRockShapes(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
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
    g.pos = v(0, 0, 8);
    try saveScene(renderer, &g, play_camera.at(v(0, 0.5, 0.4), 12), looks, area, "rock-shapes.png");
}

pub fn captureMushrooms(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.mushroom_fixture);
    defer map.deinit();
    arena.terrain.paint(&map, -10, -8, -10, -7, 1);
    var g = try sceneOn(renderer, &map, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const camera = lookFrom(v(2.0, 7.75, 9.6), v(0, 0.8, -1.2), 10.5);
    g.vision.fillRows(0, vision.side, .white);
    try saveScene(renderer, &g, camera, looks, area, "mushroom-grove.png");
    try shot_scene.captureFade(renderer, &g, camera, looks, area, v(-0.8, 0, -2.9), "mushroom");

    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(&map, map_bundle.mushroom_fixture, renderer, looks, area, false);
    const e = &session.editor;
    try session.focusFixture(.bellcap, 10, error.MissingBellcap);
    session.panel.tab = .object;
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

pub fn captureOpening(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const start = map_bundle.startingName() orelse return error.MissingStartingMap;
    var map = try map_bundle.loadBundled(start);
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
    for (0..sim_time.ticksOf(1)) |_| {
        g.advanceNotices(sim_time.tick);
        stepper.run(&g, &phase, sim_time.tick, .{ .move = v(-1, 0, 0) }, false, &map, area);
    }
    try saveOpening(renderer, font, looks, &g, phase, "opening-title.png", area);
    if (g.script.title == null) return error.MissingCoastTitle;
    g.script.title.?.age = 3.65;
    try saveOpening(renderer, font, looks, &g, phase, "opening-title-dissolve.png", area);
    g.script.title = null;
    driver.prime(&g, vision.midnight, area);
    try saveOpening(renderer, font, looks, &g, vision.midnight, "opening-night.png", area);
}

pub fn saveOpening(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, g: *const sim.Game, phase: f32, comptime name: []const u8, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    var play = shot_scene.unmetered(looks);
    _ = try draw(renderer, font, g, phase, false, &play, g.time, .live, area);
    try hud_title.drawScriptOverlay(font, g, &renderer.menu_title);
    try capture_image.saveScreen(name);
}

pub fn captureCaveIn(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.first_cave);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    driver.restoreStartingCharacter(&g, driver.initialCharacter(map_bundle.first_cave));
    driver.startScript(&g, &map, area);
    g.pos = area.grounded(driver.first_cave_in.lookout(map.namedLocation(driver.first_cave_in.approach).?.*));
    var phase = vision.noon;
    driver.prime(&g, phase, area);
    var stepper = driver.Driver{};
    const boulders = map.namedLocation(driver.first_cave_in.boulders).?.id;
    var rolling = false;
    var impact = false;
    var landed_at: ?f32 = null;
    for (0..sim_time.ticksOf(3)) |_| {
        stepper.run(&g, &phase, sim_time.tick, .{}, false, &map, area);
        const boulder = &area.dropBoulders()[0];
        if (!rolling and !boulder.landed() and boulder.pose(area.groundMap()).foot.y < boulder.impactPoint().y + 1.55) {
            try shot_ui.saveDialogue("cave-in-roll.png", renderer, viewer, font, looks, &g, phase, &playing(looks), g.time, &map, area);
            rolling = true;
        }
        if (landed_at == null and area.boulderState(boulders) == .landed) landed_at = g.time;
        if (!impact) if (landed_at) |at| {
            if (g.time - at >= 0.05) {
                try shot_ui.saveDialogue("cave-in-impact.png", renderer, viewer, font, looks, &g, phase, &playing(looks), g.time, &map, area);
                impact = true;
            }
        };
        if (g.script.active) {
            g.script.fade = 0.55;
            try shot_ui.saveDialogue("cave-in-reaction.png", renderer, viewer, font, looks, &g, phase, &playing(looks), g.time, &map, area);
            return if (rolling and impact) {} else error.MissingCaveInFrame;
        }
    }
    return error.MissingCaveInReaction;
}

pub fn captureShipwreck(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, play: menu.State, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.wreck_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const camera = lookFrom(v(9, 7, 12), v(0.3, 0.30, -0.82), 8.5);
    try saveScene(renderer, &g, camera, looks, area, "shipwreck.png");
    g.time = 0.95;
    try saveScene(renderer, &g, camera, looks, area, "shipwreck-float.png");
    try saveScene(renderer, &g, lookFrom(v(8, 4.2, 8), v(-2.0, 1.0, 0.15), 5.2), looks, area, "shipwreck-bow.png");
    try capture(renderer, font, &g, vision.noon, play, "shipwreck-game-view.png", area);
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(&map, map_bundle.wreck_fixture, renderer, looks, area, false);
    session.editor.arm(.{ .water = .clear });
    session.look.selectModel(.floor);
    session.editor.resetGameView(render_target.windowAspect());
    try session.shootFixture(renderer, viewer, font, area, "editor-water.png");
}

pub fn captureLocationLight(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.toad_fixture);
    defer map.deinit();
    defer reloadFixture(renderer, area);
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enterFixture(&map, map_bundle.toad_fixture, renderer, looks, area);
    const e = &session.editor;
    var location = placement.Placement{ .kind = .location, .x = 0, .z = 0, .light = 74, .light_tint = 5, .light_round = 0, .light_night = 1, .light_sight = 1, .weather = .light, .night_weather = .moonbeams };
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

pub fn captureAreaBorders(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const start = map_bundle.startingName() orelse return error.MissingStartingMap;
    var map = try map_bundle.loadBundled(start);
    defer map.deinit();
    defer reloadFixture(renderer, area);
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enterFixture(&map, start, renderer, looks, area);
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

pub fn capturePlankBridges(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const fixture = map_bundle.plank_bridges_fixture;
    var map = try map_bundle.loadBundled(fixture);
    defer map.deinit();
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    for (area.bridges()) |span| if (!span.usable) return error.FixtureBridgeUnreachable;
    g.pos = area.bridges()[0].deck(0, 0.31);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "plank-bridges-play.png");
    const target = v(0, 0.4, 0);
    const camera = lookFrom(target.add(v(-4, 8, 12)), target, 9);
    try saveScene(renderer, &g, camera, looks, area, "plank-bridges.png");
    const probe = SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = camera };
    try probe.checkParts(.rope_bridge);
    try probe.checkParts(.wood_bridge);
    g.pos = area.bridges()[1].deck(0, 0.6);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "wood-bridge-play.png");
    var session = EditorSession.init(null);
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

pub fn captureDrawbridge(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const fixture = map_bundle.drawbridge_fixture;
    var map = try map_bundle.loadBundled(fixture);
    defer map.deinit();
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    const span = &area.bridges()[0];
    if (!span.usable) return error.FixtureBridgeUnreachable;
    const target = span.root.add(v(0.4, 1.3, 0));
    const camera = lookFrom(target.add(v(-5.5, 4.5, 8)), target, 8);
    const settle = sim_time.ticksOf(1);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "drawbridge-play.png");
    try saveScene(renderer, &g, camera, looks, area, "drawbridge-raised.png");
    try (SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = camera }).checkParts(.drawbridge);
    _ = area.breakChain(0, 1);
    for (0..sim_time.ticksOf(0.1)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "drawbridge-chain-parting.png");
    for (0..settle) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "drawbridge-one-chain.png");
    _ = area.breakChain(0, 0);
    for (0..sim_time.ticksOf(arena.bridge.fall_time * 0.72)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "drawbridge-falling.png");
    for (0..settle) |_| g.update(.{}, area);
    if (!span.landed()) return error.BridgeDidNotLand;
    g.pos = span.deck(0, 0.3);
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "drawbridge-lowered.png");
    g.pos = area.grounded(span.tip.add(v(1, 0, 2.5)));
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "drawbridge-far-bank.png");

    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(&map, fixture, renderer, looks, area, false);
    try session.focusFixture(.drawbridge, 14, error.FixtureBridgeUnreachable);
    session.panel.tab = .object;
    try session.shootFixture(renderer, viewer, font, area, "drawbridge-editor.png");
}

pub fn captureBridges(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    defer reloadFixture(renderer, area);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    const target = v(0, 0.4, -2.5);
    const camera = lookFrom(target.add(v(-3, 10, 9)), target, 10);
    const reachable = g.reachable(area) orelse return error.FixtureBridgeUnreachable;
    if (reachable != .bridge or area.bridges()[reachable.bridge].form != .trunk) return error.FixtureBridgeUnreachable;
    try saveScene(renderer, &g, camera, looks, area, "bridge-standing.png");
    g.update(.{ .interact = true }, area);
    for (0..sim_time.ticksOf(arena.bridge.fall_time * 0.72)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "bridge-falling.png");
    try shot_scene.waitForTicks(&g, area, sim_time.ticksOf(arena.bridge.fall_time), &area.bridges()[reachable.bridge], bridgeLanded, error.BridgeDidNotLand);
    for (0..sim_time.ticksOf(arena.bridge.rebound_time / 2)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "bridge-impact.png");
    for (0..sim_time.ticksOf(0.5)) |_| g.update(.{}, area);
    try saveScene(renderer, &g, camera, looks, area, "bridge-landed.png");
    const wound = area.bridges()[reachable.bridge].deck(0, 0.5);
    g.fx.stain(wound, v(1, 0, 0), 0.12, .blood, area);
    g.fx.burst(.blood, wound, v(1, 0, 0), 8, 0.4);
    for (0..sim_time.ticksOf(0.12)) |_| g.fx.update(sim_time.tick, area);
    try saveScene(renderer, &g, camera, looks, area, "bridge-blood.png");
    try (SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = camera }).checkParts(.trunk_bridge);
    const snag_target = v(0, 0.1, 5);
    const snag_camera = lookFrom(snag_target.add(v(5, 6, 5.4)), snag_target, 7);
    try (SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = snag_camera }).checkParts(.snag_bridge);
    try shot_check.checkBridgeMemory(renderer, &g, camera, looks, area);

    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(&map, map_bundle.bridge_fixture, renderer, looks, area, false);
    try session.focusFixture(.trunk_bridge, 14, error.FixtureBridgeUnreachable);
    session.panel.tab = .object;
    try session.shootFixture(renderer, viewer, font, area, "bridge-editor.png");
}

fn previewDrift(a: rl.Color, b: rl.Color) bool {
    return @max(@abs(@as(i16, a.r) - b.r), @abs(@as(i16, a.g) - b.g), @abs(@as(i16, a.b) - b.b)) > 12;
}

pub fn captureTreePreview(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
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
    const camera = play_camera.at(v(0, 2, 0), 8);
    var live: ?rl.Image = null;
    defer if (live) |image| rl.unloadImage(image);
    inline for (.{ "tree-preview.png", "tree-baked.png" }, 0..) |name, i| {
        if (i == 1) try view.flush(&e, renderer, looks.generators, area);
        try view.frame(&e, renderer, looks, 0, area);
        if (i == 0 and (view.live.count() != 2 or view.draws.items.len < 2)) return error.MissingLiveTrees;
        if (i == 1 and (view.live.count() != 0 or renderer.grove.count(.trees) != 2)) return error.MissingBakedTrees;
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
            const changed = shot_scene.countPixels(before, frame, previewDrift);
            if (changed > shot_scene.rgbaPixels(frame).len / 1000) {
                std.log.err("tree bake changed {d} preview pixels", .{changed});
                return error.TreePreviewMismatch;
            }
        }
    }
}

pub fn captureCaves(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var cliffs = try map_bundle.loadBundled(map_bundle.cave_fixture);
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
    try shot_ui.saveDialogue("cave-vines-inspected.png", renderer, viewer, font, looks, &g, vision.noon, &play, g.time, &cliffs, area);
    g.script.choose(&cliffs.script, 0);
    g.script.fade = 0;
    inline for (.{ "sword-found.png", "sword-equipped-left.png", "sword-equipped-right.png" }, 0..) |name, i| {
        g.traveler.tips.sword = .{ .active = true, .opacity = 1, .hand = if (i == 0) null else if (i == 1) .left else .right };
        var character = progression.Character.new_game;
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
    g.time += cave_model.vine_fade / 2;
    try capture(renderer, font, &g, vision.noon, play, "cave-vines-fading.png", area);
    g.update(.{ .interact = true }, area);
    if (g.cave_request != vine_index) return error.FixtureCaveUnreachable;
    var travel = Travel{};
    defer travel.deinit();
    travel.begin(&g);
    for (0..10) |_| _ = travel.step(&g, frame_dt, vision.noon, &cliffs, map_bundle.cave_fixture, .{ .root = null }, renderer, area);
    try shot_ui.captureCurtain(renderer, font, &g, play, &travel, "cave-fade-out.png", area);
    for (0..20) |_| _ = travel.step(&g, frame_dt, vision.noon, &cliffs, map_bundle.cave_fixture, .{ .root = null }, renderer, area);
    if (!area.underground()) return error.FixtureCaveTravelFailed;
    try shot_ui.captureCurtain(renderer, font, &g, play, &travel, "cave-fade-in.png", area);
    try capture(renderer, font, &g, vision.noon, play, "cave-interior.png", area);
}

pub fn captureFragmentGrove(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var meadow = world.World{};
    defer meadow.deinit();
    meadow.start.z = 1.8;
    _ = try meadow.add(.{ .kind = .cracked_fragment, .x = 2.7, .z = 0.4 });
    _ = try meadow.add(.{ .kind = .tree, .x = -3, .z = 0.8, .seed = 131, .style = .{ .tree = .{ .trunk_height = .tall, .bough_height = .high } } });
    _ = try meadow.add(.{ .kind = .bush, .x = 3.2, .z = -1.5, .seed = 131, .style = .{ .bush = .{ .bough_height = .low } } });
    var g = try sceneOn(renderer, &meadow, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.time = vision.TerrainFade.seconds;
    try capture(renderer, font, &g, vision.noon, playing(looks), "bush-and-tree.png", area);
    try capture(renderer, font, &g, vision.midnight, playing(looks), "cracked-fragment.png", area);
    try saveScene(renderer, &g, play_camera.at(v(2.7, 0.4, 0.4), 2.2), looks, area, "cracked-fragment-close.png");
}

pub fn captureChests(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var camp = world.World{};
    defer camp.deinit();
    camp.start.z = 1.6;
    _ = try camp.add(.{ .kind = .chest, .x = -1.3, .z = -0.4, .yaw = 15 });
    var starting_loot = map_items.Loot.one(.sword);
    starting_loot.set(.arrows, 12);
    _ = try camp.add(.{ .kind = .chest, .x = 1.3, .z = -0.4, .yaw = -20, .loot = starting_loot });
    for ([_]map_items.Item{ .sword, .cracked_fragment, .cracked_fragment }, 0..) |item, i| {
        _ = try camp.add(.{ .kind = .chest, .x = 15 + 2 * @as(f32, @floatFromInt(i)), .z = -8, .loot = .one(item) });
    }
    var extra_x: f32 = 11;
    for (std.enums.values(map_items.Item)) |item| {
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
        g.pos = v(beside.x, chest.y, beside.y);
        g.face = v(-chest.turn.s, 0, -chest.turn.c);
        const play = playing(looks);
        g.update(.{ .interact = true }, area);
        if (g.chests.constSlice()[1].opened == null) return error.ChestDidNotOpen;
        for (0..sim_time.ticksOf(0.75 * size.open_time)) |_| g.update(.{}, area);
        try capture(renderer, font, &g, vision.noon, play, "chest-opening.png", area);
        for (0..sim_time.ticksOf(0.25 * size.open_time) + 12) |_| g.update(.{}, area);
        try capture(renderer, font, &g, vision.noon, play, "chests.png", area);
        const detail = lookFrom(v(chest.x + 1.8, chest.y + 2.5, chest.z + 3), v(chest.x, chest.y + 0.52, chest.z), 1.75);
        driver.prime(&g, vision.noon, area);
        try saveScene(renderer, &g, detail, looks, area, "chest-contents.png");
        g.update(.{ .interact = true }, area);
        if (g.chests.constSlice()[1].collected == null) return error.ChestItemWasNotTaken;
        g.traveler.tips.sword = .{};
        for (0..sim_time.ticksOf(vision.TerrainFade.seconds / 2)) |_| {
            g.advanceNotices(sim_time.tick);
            g.update(.{}, area);
        }
        try capture(renderer, font, &g, vision.noon, play, "chest-taking.png", area);
        for (g.chests.slice(), 0..) |*other, i| {
            if (other.collected != null) continue;
            other.opened = g.time - size.open_time;
            g.collectChestLoot(i);
        }
        for (0..sim_time.ticksOf(loot_model.LootNotices.fade)) |_| {
            g.advanceNotices(sim_time.tick);
            g.update(.{}, area);
        }
        inline for (.{ &g.traveler.loot_notices.popups, &g.traveler.loot_notices.toasts }) |stack| {
            if (stack.len != map_items.Loot.items.len) return error.MissingLootNotice;
            for (loot_model.LootNotices.shown(stack)) |notice| if (notice.opacity(g.traveler.loot_notices.time) == 0) return error.MissingLootNotice;
        }
        try capture(renderer, font, &g, vision.noon, play, "chest-loot-notices.png", area);
    }
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(&camp, map_bundle.fixtureName("chests"), renderer, looks, area, false);
    const e = &session.editor;
    e.select(e.map.placements.items[1].id, false);
    e.focus();
    e.orbit.dist = 9;
    session.followSelection();
    try session.shootFixture(renderer, viewer, font, area, "editor-chest.png");
}

pub fn captureCrystallineBud(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{};
    defer map.deinit();
    map.start.x = -3;
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = calc.zero;
    g.traveler.fragments = 40;
    g.traveler.hp = 0;
    g.update(.{}, area);
    const bud = g.localBud() orelse return error.MissingCrystallineBud;
    const beats = 4;
    var sheet = capture_image.Sheet.init(beats, beats, 400, 400);
    defer sheet.deinit();
    const camera = lookFrom(v(3.2, 2.8, 5), v(-0.25, 0.7, 0), 3.35);
    for (0..beats) |i| {
        switch (i) {
            0 => {
                g.rise(area);
                g.pos = v(-1.05, 0, 0.3);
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
            const play = shot_scene.unmetered(looks);
            inline for (.{ false, true }) |pad| try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, pad, if (pad) "crystalline-bud-controller.png" else "crystalline-bud-keyboard.png", area);
        }
    }
    try sheet.save("crystalline-bud.png");
}

pub fn captureCrystal(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const crystal = @import("crystal.zig");
    var shrine = world.World{};
    defer shrine.deinit();
    shrine.start.z = 2;
    _ = try shrine.add(.{ .kind = .crystal, .x = 0, .z = 0, .seed = 5 });
    var g = try sceneOn(renderer, &shrine, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    try shot_check.checkCrystalLight(renderer, &g, area);
    const seat = v(0, 0, crystal.seat_gap);
    const toward = v(0, 0, -1);
    const settled = rest_model.sit_time + 2;
    const frames = [_]struct { age: ?f32, glow: f32, phase: f32, eye: V }{
        .{ .age = null, .glow = 0, .phase = vision.midnight, .eye = v(2.6, 2.2, 4.4) },
        .{ .age = rest_model.sit_time / 2, .glow = 0.3, .phase = vision.midnight, .eye = v(2.6, 2.2, 4.4) },
        .{ .age = settled, .glow = 1, .phase = vision.midnight, .eye = v(2.6, 2.2, 4.4) },
        .{ .age = settled, .glow = 1, .phase = vision.noon, .eye = v(3.2, 1.1, 1.2) },
        .{ .age = settled, .glow = 1, .phase = vision.noon, .eye = v(-2.0, 1.1, -0.3) },
        .{ .age = null, .glow = 0.3, .phase = vision.midnight, .eye = v(2.6, 2.2, 4.4) },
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
        const camera = lookFrom(rl.math.vector3Scale(frame.eye, reach), v(0, 0.6 * reach, 0.5), 3 * reach);
        try sceneTile(&strip, i, renderer, &g, camera, frame.phase, g.time, looks, area);
    }
    try strip.save("crystal.png");
}

pub fn captureRest(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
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
        .{ vision.noon, "noon", "Wreckwatch", "Brinewake Coast", 2310 },
        .{ vision.midnight, "night", "Fisher’s Landing", "Murkwater Basin", 11460 },
    };
    inline for (visits, 0..) |visit, i| {
        const phase, const label, const name, const region, const seconds = visit;
        shrine.get(crystal).?.crystal_name = map_names.boundedName(name);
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
            defer std.heap.page_allocator.free(snapshot);
            _ = try draw(renderer, font, &g, phase, false, &ui, g.time, .{ .checkpoint = &snapshot }, area);
            try capture_image.saveScreen("crystal-rest-" ++ label ++ ".png");
            slots.slots[i] = .{ .ready = .{
                .area = map_names.boundedName(region),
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
    behind.eye = v(behind.target.x - calc.distXZ(behind.eye, behind.target), behind.eye.y, behind.target.z);
    inline for (.{ 10, 30, 90 }) |seconds| {
        blocked.resting.?.age = rest_model.renew_time + seconds;
        try capture(renderer, font, &blocked, vision.dusk, panel, std.fmt.comptimePrint("crystal-wall-{d}.png", .{seconds}), area);
    }
    reloadFixture(renderer, area);
}

pub fn captureTallSight(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{};
    defer map.deinit();
    const tall = [_]struct { kind: placement.Kind, x: f32 }{ .{ .kind = .tree, .x = -5 }, .{ .kind = .pier, .x = -1.8 }, .{ .kind = .hook_pole, .x = 0.6 }, .{ .kind = .standing_torch, .x = 2.4 }, .{ .kind = .bellcap, .x = 4.4 } };
    for (tall) |t| _ = try map.add(.{ .kind = t.kind, .x = t.x, .z = 2.5, .seed = 7, .unlit = t.kind == .standing_torch, .shape = @import("jitter.zig").defaultShape(t.kind) });
    var g = try shot_scene.sceneOn(renderer, &map, area, false);
    defer g.deinit();
    defer shot_scene.reloadFixture(renderer, area);
    for ([_]f32{ vision.midnight, vision.noon }, [_]f32{ 6.5, 13 }, [_][]const u8{ "tall-sight-night.png", "tall-sight-day.png" }) |phase, distance, name| {
        g.vision.fillRows(0, vision.side, .blank);
        g.pos = v(0, 0, 2.5 - distance);
        g.traveler.lantern = phase == vision.midnight;
        g.vision.setPhase(phase, null);
        g.vision.observer = null;
        g.vision.reveal(g.pos, area);
        try shot_scene.saveSceneAt(renderer, &g, play_camera.at(v(0, play_camera.focus_y, 0), play_camera.height), phase, 0, looks, area, name);
    }
}

pub fn captureBrazier(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const bowl = try shot_scene.firstBrazier(area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = v(bowl.pos.x - 3, bowl.foot.y, bowl.pos.z + 2);
    g.vision.revealAll();
    const camera = play_camera.at(v(bowl.pos.x, bowl.pos.y + 0.59 * bowl.scale, bowl.pos.z), 3.35 * bowl.scale);
    const times = [_]f32{ 0.17, 0.49, 0.86 };
    var strip = capture_image.Sheet.init(times.len, times.len, 384, 384);
    defer strip.deinit();
    for (times, 0..) |time, i| {
        g.time = time;
        try sceneTile(&strip, i, renderer, &g, camera, if (i == times.len - 1) vision.midnight else vision.noon, 0, looks, area);
    }
    try strip.save("brazier.png");
}

pub fn captureTorches(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var yard = world.World{};
    defer yard.deinit();
    _ = try yard.add(.{ .kind = .standing_torch, .x = -1.1, .z = 0.65, .seed = 31 });
    _ = try yard.add(.{ .kind = .wall, .x = 1.1, .z = -0.28, .shape = .{ .w = 0.96, .d = 0.28, .top = 1.7 } });
    _ = try yard.add(.{ .kind = .wall_torch, .x = 1.1, .z = 0, .seed = 99 });
    var g = try sceneOn(renderer, &yard, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(4.2, 0, 2.7);
    g.time = 0.72;
    const camera = lookFrom(v(1.5, 2.4, 6), v(0.05, 0.78, 0.25), 2.6);
    try shot_scene.saveSceneAt(renderer, &g, camera, vision.midnight, g.time, looks, area, "torches.png");
}

pub fn bridgeLanded(span: *const arena.bridge.Span, _: *const sim.Game) bool {
    return span.landed();
}

pub fn captureGroundStains(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const spitter = @import("spine_spitter.zig");
    var g = try sceneOn(renderer, &.{}, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(0, 0, 8);

    const length = 32;
    var tail: ?fx.MucusPoint = null;
    for (0..length + 1) |i| {
        const angle = std.math.lerp(@as(f32, -1.1), 0.58, @as(f32, @floatFromInt(i)) / length);
        const pos = v(2.5 * @sin(angle), 0, 1.1 - 2.5 * @cos(angle));
        const direction = v(@cos(angle), 0, @sin(angle));
        tail = g.fx.mucus(tail, pos, direction, spitter.scale, foe_model.tuning(.spine_spitter).fluid, g.time, area);
        g.fx.update(0.06, area);
        g.time += 0.06;
        if (i == length) {
            g.foes[0] = .spawn(.spine_spitter, calc.offsetXZ(pos, direction, spitter.trail_offset));
            g.foes[0].face = direction;
        }
    }
    if (g.fx.next_stain != length) return error.BrokenMucusStreak;

    const fluids = std.enums.values(fx.Stain.Fluid);
    const stain_drops = [_]V{ v(0.08, 0.3, 0.85), v(0.39, 0.4, 0.99), v(0.18, 0.31, 1.23), v(-0.04, 0.25, 1.05) };
    const spacing: f32 = 1.5;
    const span = spacing * @as(f32, @floatFromInt(fluids.len - 1));
    for (fluids, 0..) |fluid, column| {
        const x = spacing * @as(f32, @floatFromInt(column)) - span / 2;
        for (stain_drops, [_]f32{ 0.14, 0.10, 0.085, 0.05 }, 0..) |drop, size, i| {
            g.fx.particles[column * stain_drops.len + i] = .{
                .kind = fx.fluidKind(fluid),
                .pos = drop.add(v(x, 0, 0)),
                .velocity = v(0.1, -0.5, 0.08),
                .size = size,
                .life = 1,
                .max_life = 1,
            };
        }
    }
    for (0..sim_time.ticksOf(0.6)) |_| g.fx.update(sim_time.tick, area);
    if (g.fx.next_stain != length + fluids.len * stain_drops.len) return error.MissingSplashStains;
    const camera = lookFrom(v(0, 5, 3), v(0, 0, 0), @max(3.7, (span + 1.5) / render_target.windowAspect()));
    try saveScene(renderer, &g, camera, looks, area, "ground-stains.png");
}

pub fn captureFinish(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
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
