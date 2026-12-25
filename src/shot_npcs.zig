const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const capture_image = @import("capture.zig");
const editor = @import("editor.zig");
const lighting = @import("lighting.zig");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const play_camera = @import("play_camera.zig");
const sim = @import("game.zig");
const shot_scene = @import("shot_scene.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const world = @import("world.zig");
const EditorSession = @import("editor_session.zig").Session;
const Viewer = @import("hero_view.zig").Viewer;

const V = rl.Vector3;
const v = V.init;
const Looks = wardrobe.Looks;
const lookFrom = shot_scene.lookFrom;
const fire_time: f32 = 1.3;

pub fn captureNpcs(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    defer shot_scene.reloadFixture(renderer, area);
    var map = try map_bundle.loadBundled(map_bundle.camp_fixture);
    defer map.deinit();
    // Sight only fades over ground that steps.
    arena.terrain.paint(&map, -10, -8, -10, -7, 1);
    try captureCamp(renderer, &map, looks, area);
    try captureTurntables(renderer, looks, area);
    try captureRest(renderer, looks, area);
    try captureEditor(renderer, viewer, font, &map, looks, area);
}

fn captureCamp(renderer: *lighting.Renderer, map: *const world.World, looks: Looks, area: *arena.Arena) !void {
    var g = try shot_scene.sceneOn(renderer, map, area, false);
    defer g.deinit();
    g.vision.fillRows(0, vision.side, .white);
    g.pos = v(2, 0, 3.4);
    g.face = v(-0.35, 0, -1).normalize();
    const focus = v(-0.6, 0.9, 0.6);
    const wide = lookFrom(focus.add(play_camera.offset), focus, play_camera.height);
    try shot_scene.saveScene(renderer, &g, wide, looks, area, "npc-play.png");

    const back = v(-0.8, 0, -2.4);
    const edge = vision.side / 2;
    g.vision.fillRows(0, edge, .blank);
    g.time += vision.TerrainFade.seconds / 2;
    try shot_scene.saveScene(renderer, &g, wide, looks, area, "npc-fade-out.png");
    if (@abs(renderer.terrain_fade.opacity(back) - 0.5) > 0.01) return error.CampFadeOut;
    g.time += vision.TerrainFade.seconds;
    try shot_scene.drawSceneFrame(renderer, &g, wide, looks, area);
    if (renderer.terrain_fade.opacity(back) != 0) return error.CampStillVisible;
    g.vision.fillRows(0, edge, .white);
    g.time += vision.TerrainFade.seconds / 2;
    try shot_scene.saveScene(renderer, &g, wide, looks, area, "npc-fade-in.png");
    if (@abs(renderer.terrain_fade.opacity(back) - 0.5) > 0.01) return error.CampFadeIn;
    g.time += vision.TerrainFade.seconds;
    const awake = g.campers;
    for (g.campers.slice()) |*c| c.update(true, 0);
    try shot_scene.saveSceneAt(renderer, &g, wide, vision.midnight, fire_time, looks, area, "npc-play-night.png");
    const settled = g.campers;

    g.pos = v(0, 0, 9);
    const Close = struct { at: V, eye: V, height: f32, night: bool = false, name: []const u8 };
    for ([_]Close{
        .{ .at = v(-2.2, 0.8, 1.8), .eye = v(1.5, 5, 9), .height = 5.4, .name = "npc-camp-close.png" },
        .{ .at = v(-3.8, 0.9, 1.6), .eye = v(6, 3.4, 5.5), .height = 4.2, .name = "npc-tent.png" },
        .{ .at = v(-1, 0.95, -2.1), .eye = v(2.6, 3.4, 9), .height = 3.6, .name = "npc-wagon.png" },
        .{ .at = v(1.6, 0.8, 0.5), .eye = v(-0.6, 4, 8), .height = 3.3, .name = "npc-stall.png" },
        .{ .at = v(-0.9, 0.6, 2.4), .eye = v(0.8, 3, 7), .height = 2.6, .night = true, .name = "npc-campfire-night.png" },
        .{ .at = v(1.8, 1.0, 0.9), .eye = v(0.8, 3, 7), .height = 2.8, .night = true, .name = "npc-lantern-night.png" },
        .{ .at = v(3.3, 1.2, 1.5), .eye = v(-0.6, 2.4, 8), .height = 2.8, .night = true, .name = "npc-wunda-night.png" },
    }) |shot| {
        const phase: f32 = if (shot.night) vision.midnight else vision.noon;
        g.campers = if (shot.night) settled else awake;
        try shot_scene.saveSceneAt(renderer, &g, lookFrom(shot.at.add(shot.eye), shot.at, shot.height), phase, fire_time, looks, area, shot.name);
    }
}

fn captureTurntables(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const Table = struct { kind: placement.Kind, middle: f32, height: f32, name: []const u8 };
    for ([_]Table{
        .{ .kind = .luido, .middle = 0.75, .height = 1.9, .name = "npc-luido.png" },
        .{ .kind = .wunda, .middle = 1.12, .height = 2.7, .name = "npc-wunda.png" },
        .{ .kind = .wolf, .middle = 0.85, .height = 2.9, .name = "npc-wolf.png" },
    }) |table| {
        var map = world.World{ .start = .{ .x = 0, .z = 9 } };
        defer map.deinit();
        _ = try map.add(.{ .kind = table.kind, .x = 0, .z = 0, .seed = 3 });
        var g = try shot_scene.sceneOn(renderer, &map, area, true);
        defer g.deinit();
        const count = 4;
        var sheet = capture_image.Sheet.init(count, count, 480, 480);
        defer sheet.deinit();
        const focus = v(0, table.middle, 0);
        for ([_]f32{ -0.35, 0.95, std.math.pi, -1.57 }, 0..) |angle, i| {
            const eye = focus.add(v(8 * @sin(angle), 3.4, 8 * @cos(angle)));
            try shot_scene.sceneTile(&sheet, i, renderer, &g, lookFrom(eye, focus, table.height), vision.noon, 0, looks, area);
        }
        try sheet.save(table.name);
        if (table.kind == .wolf) continue;
        const face = v(0, if (table.kind == .luido) 1.05 else 1.5, 0);
        const name = if (table.kind == .luido) "npc-luido-close.png" else "npc-wunda-close.png";
        try shot_scene.saveScene(renderer, &g, lookFrom(face.add(v(-1.6, 0.9, 6)), face, if (table.kind == .luido) 1.1 else 1.75), looks, area, name);
    }
}

fn captureRest(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const Wolf = @import("wolf.zig").Life;
    const Moment = struct { life: @FieldType(@import("camper.zig").Camper, "life"), time: f32 = 0 };
    const luck = std.Random.DefaultPrng.init(1);
    const wolf = [_]Wolf{
        .{ .luck = luck, .since = 9 },
        .{ .luck = luck, .to = .sitting, .since = 0.7 },
        .{ .luck = luck, .from = .sitting, .to = .sitting },
        .{ .luck = luck, .to = .lying, .since = 1.9 },
        .{ .luck = luck, .from = .lying, .to = .lying },
        .{ .luck = luck, .from = .lying, .to = .lying, .doze = 1 },
        .{ .luck = luck, .from = .lying, .to = .standing, .since = 0.7 },
    };
    var resting: [wolf.len]Moment = undefined;
    for (&resting, wolf) |*moment, life| moment.* = .{ .life = .{ .wolf = life }, .time = 1.4 };
    var sitting: [7]Moment = undefined;
    for (&sitting, [_]f32{ 0, 0.8, 1.25, 1.65, 2.1, 2.9, 3.8 }) |*moment, fetched| {
        moment.* = .{ .life = .{ .luido = .{ .luck = luck, .fetched = fetched } } };
    }
    const Row = struct { kind: placement.Kind, moments: []const Moment, middle: f32, height: f32, name: []const u8 };
    for ([_]Row{
        .{ .kind = .wolf, .moments = &resting, .middle = 0.65, .height = 2.7, .name = "npc-wolf-rest.png" },
        .{ .kind = .luido, .moments = &sitting, .middle = 0.65, .height = 1.9, .name = "npc-luido-stool.png" },
    }) |row| {
        var map = world.World{ .start = .{ .x = 0, .z = 9 } };
        defer map.deinit();
        _ = try map.add(.{ .kind = row.kind, .x = 0, .z = 0, .seed = 3 });
        var g = try shot_scene.sceneOn(renderer, &map, area, true);
        defer g.deinit();
        const views = [_]f32{ 0.6, 1.5, 3.7 };
        const columns = row.moments.len;
        var sheet = capture_image.Sheet.init(columns * views.len, columns, 340, 320);
        defer sheet.deinit();
        const focus = v(0, row.middle, 0);
        for (views, 0..) |angle, j| for (row.moments, 0..) |moment, i| {
            g.campers.slice()[0].life = moment.life;
            g.campers.slice()[0].phase = moment.time;
            const eye = focus.add(v(8 * @sin(angle), 3.6, 8 * @cos(angle)));
            try shot_scene.sceneTile(&sheet, j * columns + i, renderer, &g, lookFrom(eye, focus, row.height), vision.noon, 0, looks, area);
        };
        try sheet.save(row.name);
    }
}

fn captureEditor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, map: *world.World, looks: Looks, area: *arena.Arena) !void {
    try renderer.loadMap(map, area);
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(map, map_bundle.camp_fixture, renderer, looks, area, false);
    const e = &session.editor;
    const tent = map.placements.items[editor.firstOfKind(map.placements.items, .tent) orelse return error.MissingTent];
    e.select(tent.id, false);
    e.focus();
    e.orbit.dist = 9;
    session.panel.tab = .object;
    session.look.selectModel(.tent);
    try session.shootFixture(renderer, viewer, font, area, "npc-editor-tent.png");
    session.panel.tab = .look;
    session.look.setIsolated(true);
    session.look.selectGenerator();
    try session.shootFixture(renderer, viewer, font, area, "npc-editor-tent-generator.png");
    inline for ([_]struct { model: wardrobe.Model, name: []const u8 }{
        .{ .model = .luido, .name = "npc-editor-luido.png" },
        .{ .model = .weapon_rack, .name = "npc-editor-rack.png" },
        .{ .model = .goods_table, .name = "npc-editor-table.png" },
    }) |shot| {
        session.look.selectModel(shot.model);
        session.look.selectGenerator();
        try session.shootFixture(renderer, viewer, font, area, shot.name);
    }
}
