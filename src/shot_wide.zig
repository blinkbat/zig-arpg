const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const chunk_stream = @import("chunk_stream.zig");
const capture_image = @import("capture.zig");
const cave_travel = @import("cave_travel.zig");
const driver = @import("driver.zig");
const large_worlds = @import("large_worlds.zig");
const lighting = @import("lighting.zig");
const map_bundle = @import("map_bundle.zig");
const play_camera = @import("play_camera.zig");
const sim = @import("game.zig");
const shot_scene = @import("shot_scene.zig");
const shot_world = @import("shot_world.zig");
const terrain = @import("terrain.zig");
const vision = @import("vision.zig");
const Orbit = @import("editor.zig").Orbit;
const EditorSession = @import("editor_session.zig").Session;
const Looks = @import("wardrobe.zig").Looks;
const Viewer = @import("hero_view.zig").Viewer;
const World = @import("world.zig").World;
const cameraFor = @import("play_view.zig").cameraFor;

const V = rl.Vector3;
const v = V.init;

const stride = 6;

// The left fall pours over a corner where four chunks meet.
const falls_at = v(2.5 - 2 * chunk_stream.chunk_size, 0, 2 + chunk_stream.chunk_size);

const Stage = struct {
    renderer: *lighting.Renderer,
    viewer: *Viewer,
    font: rl.Font,
    looks: Looks,
    area: *arena.Arena,
    label: []const u8,
    g: sim.Game,

    fn begin(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, map: *const World, label: []const u8, area: *arena.Arena) !Stage {
        return .{ .renderer = renderer, .viewer = viewer, .font = font, .looks = looks, .area = area, .label = label, .g = try shot_scene.sceneOn(renderer, map, area, false) };
    }

    fn stand(s: *Stage, x: f32, z: f32) !void {
        s.g.pos = s.area.nearestGround(v(x, 0, z)) orelse return error.FixtureSpotBlocked;
        driver.prime(&s.g, vision.noon, s.area);
        try s.settle();
    }

    fn settle(s: *Stage) !void {
        const now = s.g.time;
        s.g.time += 2 * vision.TerrainFade.seconds;
        try s.frame();
        s.g.time = now;
        try s.frame();
    }

    fn frame(s: *Stage) !void {
        try shot_scene.drawSceneFrame(s.renderer, &s.g, cameraFor(&s.g), s.looks, s.area);
    }

    fn walk(s: *Stage, x: f32, z: f32) !void {
        const from = s.g.pos;
        const steps: usize = @intFromFloat(@ceil(calc.distXZ(from, v(x, 0, z))));
        for (1..steps + 1) |i| {
            const at = from.lerp(v(x, from.y, z), @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps)));
            s.g.pos = s.area.nearestGround(at) orelse continue;
            s.g.vision.reveal(s.g.pos, s.area);
            if (i % stride == 0) try s.frame();
        }
        try s.stand(x, z);
    }

    fn save(s: *Stage, camera: rl.Camera3D, name: []const u8) !void {
        var path: [64]u8 = undefined;
        try shot_scene.saveScene(s.renderer, &s.g, camera, s.looks, s.area, try std.fmt.bufPrint(&path, "wide/{s}-{s}.png", .{ s.label, name }));
    }

    fn play(s: *Stage, name: []const u8) !void {
        try s.save(cameraFor(&s.g), name);
    }

    fn overview(s: *Stage, height: f32, name: []const u8) !void {
        var camera = play_camera.at(s.g.cameraFocus(), height);
        camera.position = camera.target.add(play_camera.offset.scale(height / play_camera.height));
        try s.save(camera, name);
    }

    fn night(s: *Stage, name: []const u8) !void {
        driver.prime(&s.g, vision.midnight, s.area);
        try s.settle();
        var path: [64]u8 = undefined;
        try shot_scene.saveSceneAt(s.renderer, &s.g, cameraFor(&s.g), vision.midnight, 0, s.looks, s.area, try std.fmt.bufPrint(&path, "wide/{s}-{s}.png", .{ s.label, name }));
        driver.prime(&s.g, vision.noon, s.area);
        try s.settle();
    }

    fn throughDoor(s: *Stage, travel: *cave_travel.Travel, map: *const World) !void {
        const from = travel.current;
        s.g.cave_request = for (s.g.caves.constSlice(), 0..) |cave, i| {
            if (cave.returnable or cave.at.destination.len != 0) break i;
        } else return error.MissingDoor;
        travel.begin(&s.g);
        while (travel.busy()) {
            _ = travel.step(&s.g, 1, vision.noon, map, map_bundle.startingName().?, .{ .root = null }, s.renderer, s.area);
            try s.frame();
        }
        if (travel.current == from) return error.DoorClosed;
    }

    fn study(s: *Stage, x: f32, z: f32, comptime name: []const u8, floor: f32, source_floor: f32) !void {
        try s.look(x, z, name);
        const repeats = @floor((floor / 2 + @abs(x)) / source_floor);
        if (repeats > 0) try s.look(x - std.math.copysign(repeats * source_floor, x), z, name ++ "-far");
    }

    fn look(s: *Stage, x: f32, z: f32, comptime name: []const u8) !void {
        try s.stand(x, z);
        try s.play(name);
        try s.night(name ++ "-night");
        try s.overview(40, name ++ "-overview");
    }

    fn picture(s: *Stage) !rl.Image {
        return shot_scene.captureScene(s.renderer, &s.g, cameraFor(&s.g), s.looks, s.area);
    }
};

fn visiblyChanged(a: rl.Color, b: rl.Color) bool {
    const step = 3;
    return @abs(@as(i16, a.r) - b.r) > step or @abs(@as(i16, a.g) - b.g) > step or @abs(@as(i16, a.b) - b.b) > step;
}

fn expectSame(label: []const u8, what: []const u8, a: rl.Image, b: rl.Image) !void {
    try shot_scene.expectSameSize(a, b);
    const changed = shot_scene.countPixels(a, b, visiblyChanged);
    std.debug.print("wide {s}: {s} changed {d} pixels\n", .{ label, what, changed });
    if (changed > shot_scene.rgbaPixels(a).len / 10_000) return error.WideSceneChanged;
}

pub fn capture(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    try capture_image.prepareFolder("wide");
    defer shot_scene.reloadFixture(renderer, area);
    var source = try map_bundle.loadBundled(map_bundle.startingName() orelse return error.MissingStartingMap);
    defer source.deinit();
    var falls = shot_world.waterfallMap(source.floor_w, source.floor_d, falls_at);
    defer falls.deinit();
    var small_buf: [32]u8 = undefined;
    const small = try large_worlds.floorLabel(&small_buf, &source, source.floor_w);
    const first = try startPicture(renderer, viewer, font, looks, &source, small, area);
    defer rl.unloadImage(first);
    try shot_scene.step(captureMap, .{ renderer, viewer, font, looks, &source, &source, small, area });
    try shot_scene.step(captureFalls, .{ renderer, viewer, font, looks, &falls, &falls, small, area });
    const sizes = large_worlds.probeSizes(&source);
    for (sizes.constSlice()[1..]) |side| {
        var buf: [32]u8 = undefined;
        const label = try large_worlds.floorLabel(&buf, &source, side);
        var map = try large_worlds.surround(&source, side, .filled);
        defer map.deinit();
        try shot_scene.step(captureMap, .{ renderer, viewer, font, looks, &source, &map, label, area });
        var pouring = try large_worlds.surround(&falls, side, .filled);
        defer pouring.deinit();
        try shot_scene.step(captureFalls, .{ renderer, viewer, font, looks, &falls, &pouring, label, area });
    }
    const again = try startPicture(renderer, viewer, font, looks, &source, small, area);
    defer rl.unloadImage(again);
    try expectSame(small, "drawing wider maps with the same textures", first, again);
}

fn startPicture(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, map: *const World, label: []const u8, area: *arena.Arena) !rl.Image {
    var stage = try Stage.begin(renderer, viewer, font, looks, map, label, area);
    defer stage.g.deinit();
    try stage.stand(map.start.x, map.start.z);
    return stage.picture();
}

fn captureFalls(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, source: *const World, map: *const World, label: []const u8, area: *arena.Arena) !void {
    var stage = try Stage.begin(renderer, viewer, font, looks, map, label, area);
    defer stage.g.deinit();
    try stage.study(source.start.x, source.start.z, "falls", map.floor_w, source.floor_w);
}

fn captureMap(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, source: *const World, map: *const World, label: []const u8, area: *arena.Arena) !void {
    var stage = try Stage.begin(renderer, viewer, font, looks, map, label, area);
    defer stage.g.deinit();
    const home = v(source.start.x, 0, source.start.z);
    const away = v(-home.x - 50, 0, -home.z - 30);
    try stage.stand(home.x, home.z);
    try stage.play("middle");
    try stage.night("middle-night");

    try stage.walk(away.x, away.z);
    try stage.play("away");
    try stage.overview(90, "away-overview");
    try stage.walk(home.x, home.z);
    try stage.play("returned");
    try stage.overview(90, "returned-overview");
    {
        const before = try stage.picture();
        defer rl.unloadImage(before);
        try stage.walk(away.x, away.z);
        try stage.walk(home.x, home.z);
        const after = try stage.picture();
        defer rl.unloadImage(after);
        try expectSame(label, "a second round trip", before, after);

        var travel = cave_travel.Travel{};
        defer travel.deinit();
        try stage.throughDoor(&travel, map);
        try stage.settle();
        try stage.play("door");
        try stage.throughDoor(&travel, map);
        try stage.stand(home.x, home.z);
        const reentered = try stage.picture();
        defer rl.unloadImage(reentered);
        try expectSame(label, "a visit to another map", before, reentered);

        var copy = Stage{ .renderer = renderer, .viewer = viewer, .font = font, .looks = looks, .area = area, .label = label, .g = try stage.g.clone() };
        defer copy.g.deinit();
        try copy.stand(away.x, away.z);
        try copy.play("copy-away");
        const original = try stage.picture();
        defer rl.unloadImage(original);
        try expectSame(label, "drawing another game's fog between frames", before, original);
    }

    if (nearestRuin(area, home)) |site| {
        try stage.study(site.x, site.z + 4, "stone", map.floor_w, source.floor_w);
        const here = stage.g.pos;
        try stage.walk(here.x - std.math.copysign(@as(f32, 40), here.x), here.z);
        try stage.walk(here.x, here.z);
        try stage.overview(90, "walked-overview");
        const walked = try stage.picture();
        defer rl.unloadImage(walked);
        try stage.stand(home.x, home.z);
        try stage.stand(here.x, here.z);
        try stage.overview(90, "walked-again-overview");
        const again = try stage.picture();
        defer rl.unloadImage(again);
        try expectSame(label, "leaving a walked place for the start", walked, again);
    }
    if (nearestWaterBorder(area.groundMap(), source, home)) |at| try stage.study(at[0], at[1], "water-border", map.floor_w, source.floor_w);

    const rim = v(map.floor_w / 2 - 1, 0, map.floor_d / 2 - 1);
    try stage.stand(rim.x, home.z);
    try stage.play("edge");
    try stage.overview(60, "edge-overview");
    try stage.stand(-rim.x, -rim.z);
    try stage.play("corner");
    try stage.overview(60, "corner-overview");
    stage.g.vision.revealAll();
    try stage.settle();
    try stage.overview(60, "corner-revealed");
    try stage.stand(rim.x, rim.z);
    try stage.overview(60, "skirt-revealed");

    try captureEditor(renderer, viewer, font, looks, map, label, home, rim, area);
}

const Desk = struct {
    session: *EditorSession,
    renderer: *lighting.Renderer,
    viewer: *Viewer,
    font: rl.Font,
    area: *arena.Arena,
    label: []const u8,

    fn look(d: Desk, at: V, dist: f32) void {
        d.session.editor.orbit = .{ .target = d.session.editor.overlayPoint(at.x, at.z), .dist = dist };
    }

    fn save(d: Desk, comptime name: []const u8, args: anytype) !void {
        rl.beginDrawing();
        defer rl.endDrawing();
        try d.session.drawFixture(d.renderer, d.viewer, d.font, d.area);
        const image = try capture_image.readScreen();
        defer rl.unloadImage(image);
        var path: [64]u8 = undefined;
        try capture_image.saveImage(image, try std.fmt.bufPrint(&path, "wide/{s}-editor-" ++ name ++ ".png", .{d.label} ++ args));
    }
};

fn captureEditor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, map: *const World, label: []const u8, home: V, rim: V, area: *arena.Arena) !void {
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(map, "wide", renderer, looks, area, false);
    const desk = Desk{ .session = &session, .renderer = renderer, .viewer = viewer, .font = font, .area = area, .label = label };
    const orbit = &session.editor.orbit;
    const floor = map.floor();
    const near = 60;
    const farthest = Orbit.farthest(floor);
    desk.look(rim, near);
    try desk.save("rim", .{});
    desk.look(home, near);
    try desk.save("home", .{});

    var step: usize = 0;
    while (orbit.dist < farthest) : (step += 1) {
        orbit.zoom(-1, floor);
        try desk.save("zoom-{d:0>2}-out", .{step});
    }
    try desk.save("farthest", .{});
    for (0..4) |i| {
        orbit.pan(1, 0, 0.1);
        try desk.save("pan-{d}", .{i});
    }
    desk.look(home, farthest);
    while (step > 0) {
        step -= 1;
        orbit.zoom(1, floor);
        try desk.save("zoom-{d:0>2}-in", .{step});
    }
    desk.look(rim, farthest);
    try desk.save("farthest-rim", .{});
    inline for (.{ "shallow", "steep" }, .{ Orbit.max_pitch, Orbit.min_pitch }) |name, pitch| {
        desk.look(home, farthest);
        orbit.pitch = pitch;
        try desk.save("farthest-" ++ name, .{});
    }
}

fn nearestRuin(area: *const arena.Arena, to: V) ?arena.Site {
    var nearest: ?arena.Site = null;
    for (area.ruins()) |ruin| {
        const site = ruin.site;
        if (nearest == null or calc.distSquaredXZ(v(site.x, 0, site.z), to) < calc.distSquaredXZ(v(nearest.?.x, 0, nearest.?.z), to)) nearest = site;
    }
    return nearest;
}

fn nearestWaterBorder(ground: *const terrain.Ground, source: *const World, to: V) ?terrain.Point {
    var nearest: ?terrain.Point = null;
    var cells = terrain.Window.floor(source.floor_w / 2, source.floor_d / 2).cells();
    while (cells.next()) |c| {
        const at = terrain.center(c);
        if (nearest) |best| if (std.math.hypot(at[0] - to.x, at[1] - to.z) >= std.math.hypot(best[0] - to.x, best[1] - to.z)) continue;
        for (terrain.grid_steps) |d| {
            const next = terrain.neighbor(c, d[0], d[1]) orelse continue;
            if (crossesChunks(ground, c, next)) nearest = at;
        }
    }
    return nearest;
}

fn crossesChunks(ground: *const terrain.Ground, c: usize, next: usize) bool {
    const a = terrain.center(c);
    const b = terrain.center(next);
    return ground.cells.ref(c).wet and ground.cells.ref(next).wet and !std.meta.eql(chunk_stream.At.of(a[0], a[1]), chunk_stream.At.of(b[0], b[1]));
}
