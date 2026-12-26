const rl = @import("raylib");
const arena = @import("arena.zig");
const capture_image = @import("capture.zig");
const editor = @import("editor.zig");
const lighting = @import("lighting.zig");
const map_bundle = @import("map_bundle.zig");
const play_camera = @import("play_camera.zig");
const shot_scene = @import("shot_scene.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const EditorSession = @import("editor_session.zig").Session;
const Looks = @import("wardrobe.zig").Looks;
const Viewer = @import("hero_view.zig").Viewer;

const V = rl.Vector3;
const v = V.init;
const lookFrom = shot_scene.lookFrom;

pub fn capture(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    defer shot_scene.reloadFixture(renderer, area);
    var map = try map_bundle.loadBundled(map_bundle.barrel_fixture);
    defer map.deinit();
    try captureStanding(renderer, &map, looks, area);
    try captureLock(renderer, &map, font, looks, area);
    try captureBlast(renderer, &map, looks, area);
    try captureEditor(renderer, viewer, font, &map, looks, area);
}

fn captureStanding(renderer: *lighting.Renderer, map: *const world.World, looks: Looks, area: *arena.Arena) !void {
    var g = try shot_scene.sceneOn(renderer, map, area, true);
    defer g.deinit();
    g.pos = v(2.4, 0, 2.2);
    for (0..10) |_| g.update(.{}, area);
    const middle = v(2.2, 0.5, 0);
    try shot_scene.saveScene(renderer, &g, lookFrom(middle.add(play_camera.offset), middle, play_camera.height), looks, area, "barrels-play.png");
    const pair = v(3.9, 0.36, 1.1);
    try shot_scene.saveScene(renderer, &g, lookFrom(pair.add(v(0, 4, 8)), pair, 1.5), looks, area, "barrels-close.png");
}

fn captureLock(renderer: *lighting.Renderer, map: *const world.World, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = try shot_scene.sceneOn(renderer, map, area, true);
    defer g.deinit();
    g.pos = v(2.4, 0, 1);
    g.clearFoes();
    g.update(.{ .toggle_lock = true }, area);
    for (0..10) |_| g.update(.{}, area);
    if (g.lockedKeg() == null) return error.BarrelLockMissing;
    try shot_scene.capture(renderer, font, &g, vision.noon, shot_scene.unmetered(looks), "barrels-lock.png", area);
}

fn captureBlast(renderer: *lighting.Renderer, map: *const world.World, looks: Looks, area: *arena.Arena) !void {
    const moments = [_]f32{ 0.02, 0.07, 0.14, 0.24, 0.36, 0.5 };
    var sheet = capture_image.Sheet.init(moments.len, 3, 640, 480);
    defer sheet.deinit();
    var g = try shot_scene.sceneOn(renderer, map, area, true);
    defer g.deinit();
    g.pos = v(3.2, 0, -1.5);
    for (0..10) |_| g.update(.{}, area);
    area.lightKeg(1, 0);
    const focus = v(1, 0.7, -3.2);
    const from = g.time;
    for (moments, 0..) |moment, i| {
        for (0..sim_time.ticksOf(moment) + 2) |_| {
            if (g.time - from >= moment) break;
            g.update(.{}, area);
        }
        const view = lookFrom(focus.add(play_camera.offset), focus, 0.62 * play_camera.height);
        try shot_scene.sceneTile(&sheet, i, renderer, &g, view, vision.midnight, 0, looks, area);
        if (i == 2) try shot_scene.saveScene(renderer, &g, lookFrom(focus.add(play_camera.offset), focus, play_camera.height), looks, area, "barrels-blast-play.png");
    }
    try sheet.save("barrels-blast.png");
}

fn captureEditor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, map: *world.World, looks: Looks, area: *arena.Arena) !void {
    try renderer.loadMap(map, area);
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(map, map_bundle.barrel_fixture, renderer, looks, area, false);
    const keg = map.placements.items[editor.firstOfKind(map.placements.items, .explosive_barrel) orelse return error.MissingBarrel];
    session.editor.select(keg.id, false);
    session.editor.focus();
    session.editor.orbit.dist = 7;
    session.panel.tab = .look;
    session.look.selectModel(.explosive_barrel);
    session.look.setIsolated(true);
    try session.shootFixture(renderer, viewer, font, area, "barrels-editor.png");
}
