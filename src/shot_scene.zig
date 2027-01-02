const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const play_camera = @import("play_camera.zig");
const lighting = @import("lighting.zig");
const menu = @import("menu.zig");
const vision = @import("vision.zig");
const capture_image = @import("capture.zig");
const world = @import("world.zig");
const arena = @import("arena.zig");
const wardrobe = @import("wardrobe.zig");
const driver = @import("driver.zig");
const play_view = @import("play_view.zig");
const sim_time = @import("sim_time.zig");
const fish = @import("fish.zig");
const foe_model = @import("foe.zig");

const V = rl.Vector3;
const v = V.init;

const Looks = wardrobe.Looks;
const draw = play_view.draw;

pub const ticks_per_frame: usize = ticks: {
    const fps = 30;
    const rate = sim_time.ticks_per_second / fps;
    if (rate < 1 or rate != @floor(rate)) @compileError("A film frame must span a whole number of ticks");
    break :ticks @intFromFloat(rate);
};

pub fn clipFrame(tick: usize) ?usize {
    return if (tick % ticks_per_frame == 0) tick / ticks_per_frame else null;
}

test "film clips sample thirty sequential frames per second starting at tick zero" {
    var count: usize = 0;
    for (0..sim_time.ticksOf(1)) |i| {
        const frame = clipFrame(i) orelse continue;
        try std.testing.expectEqual(count, frame);
        count += 1;
    }
    try std.testing.expectEqual(30, count);
    try std.testing.expectEqual(0, clipFrame(0).?);
}

pub const grove_spot = v(-11, 0, 9);
pub const crowd_spot = v(9, 0, -7.5);
pub const terrain_spot = v(-4, 0, 1);
pub const grove_view = v(grove_spot.x, 0, grove_spot.z + 0.4);
pub const weather_seed: u32 = 97;
pub const storm: @import("weather.zig").Weather = .{ .phase = .storm, .age = 30, .duration = 60, .seed = weather_seed };

pub fn rainCloseUp(target: V) rl.Camera3D {
    return lookFrom(target.add(v(2.8, 3.2, 4.8)), target, 4.5);
}

pub fn scavengerCloseUp(pos: V) rl.Camera3D {
    return lookFrom(pos.add(v(5.6, 2.2, 2.4)), pos.add(v(0, 1.45, 0.3)), 3.4);
}

pub const harness_ticks = sim_time.ticksOf(5);

pub fn waitFor(g: *sim.Game, area: *arena.Arena, context: anytype, comptime done: anytype, comptime timeout: anytype) @TypeOf(timeout)!void {
    return waitForTicks(g, area, harness_ticks, context, done, timeout);
}

pub fn waitForTicks(g: *sim.Game, area: *arena.Arena, ticks: usize, context: anytype, comptime done: anytype, comptime timeout: anytype) @TypeOf(timeout)!void {
    if (done(context, g)) return;
    for (0..ticks) |_| {
        g.update(.{}, area);
        if (done(context, g)) return;
    }
    return timeout;
}

pub fn waitForDrink(g: *sim.Game, area: *arena.Arena, stage: f32) !void {
    try waitFor(g, area, stage, struct {
        fn done(mark: f32, game: *const sim.Game) bool {
            return game.current.action != .drink or game.actionProgress() >= mark;
        }
    }.done, error.DrinkStageMissed);
    if (g.current.action != .drink) return error.DrinkStageMissed;
}

pub fn waitForWindup(g: *sim.Game, area: *arena.Arena, f: *const foe_model.Foe, mark: f32) !void {
    const Windup = struct {
        foe: *const foe_model.Foe,
        progress: f32,

        fn reached(w: @This(), _: *const sim.Game) bool {
            return w.foe.state != .windup or w.foe.attackProgress() >= w.progress;
        }
    };
    try waitFor(g, area, Windup{ .foe = f, .progress = mark }, Windup.reached, error.WindupStalled);
}

test "capture wait accepts the final tick but never advances beyond the deadline" {
    const Deadline = struct {
        remaining: usize,

        fn reached(d: *@This(), _: *const sim.Game) bool {
            if (d.remaining == 0) return true;
            d.remaining -= 1;
            return false;
        }
    };
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    var last = Deadline{ .remaining = harness_ticks };
    try waitFor(&g, area, &last, Deadline.reached, error.Timeout);
    var late = Deadline{ .remaining = harness_ticks + 1 };
    try std.testing.expectError(error.Timeout, waitFor(&g, area, &late, Deadline.reached, error.Timeout));
}

pub fn fixtureSpot(at: V, area: *arena.Arena) !V {
    const open = area.playtestStart(at) orelse return error.FixtureSpotBlocked;
    if (!std.meta.eql(open, at)) return error.FixtureSpotBlocked;
    return at;
}

// Every step holds whole Games by value; inlined together their frames outgrow the stack.
pub fn step(comptime f: anytype, args: anytype) !void {
    return @call(.never_inline, f, args);
}

pub fn restage(scene: *sim.Game, next: sim.Game) void {
    scene.deinit();
    scene.* = next;
}

pub fn capture(renderer: *lighting.Renderer, font: rl.Font, g: *const sim.Game, phase: f32, ui: menu.State, comptime name: []const u8, area: *arena.Arena) !void {
    try captureDevice(renderer, font, g, phase, ui, false, name, area);
}

pub noinline fn captureDevice(renderer: *lighting.Renderer, font: rl.Font, g: *const sim.Game, phase: f32, ui: menu.State, pad: bool, comptime name: []const u8, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    var sample = try g.clone();
    defer sample.deinit();
    area.applyTrunks(ui.looks.generators);
    driver.prime(&sample, phase, area);
    @import("hud_play.zig").resetTransitions();
    _ = try draw(renderer, font, &sample, phase, pad, &ui, g.time, .live, area);
    try capture_image.saveScreen(name);
}

pub fn unmetered(looks: Looks) menu.State {
    var play = play_view.playing(looks);
    play.debug_options.remove(.performance);
    return play;
}

pub fn terrainGame(area: *arena.Arena) !sim.Game {
    var g = sim.Game.fresh(area);
    errdefer g.deinit();
    g.clearFoes();
    g.pos = try fixtureSpot(terrain_spot, area);
    return g;
}

pub fn stockPond(g: *sim.Game, area: *arena.Arena) !void {
    const ground = area.groundMap();
    var dz: f32 = -2.5;
    while (dz > -9 and g.schools.len < 3) : (dz -= 0.5) for ([_]f32{ -2.5, 0, 2.5 }) |dx| {
        const x = g.pos.x + dx;
        const z = g.pos.z + dz;
        const apart = for (g.schools.constSlice()) |s| {
            if (@abs(s.home[0] - x) + @abs(s.home[1] - z) < 2) break false;
        } else true;
        if (!apart or g.schools.len == 3) continue;
        const school = fish.School.spawn(.{ .kind = .fish, .x = x, .z = z, .seed = g.schools.len * 31 + 5 }, ground) orelse continue;
        try g.schools.append(school);
    };
    if (g.schools.len == 0) return error.FixtureMissingPond;
    for (0..90) |_| for (g.schools.slice()) |*s| s.update(ground);
}

pub fn screenHash() !u64 {
    const frame = try capture_image.readScreen();
    defer rl.unloadImage(frame);
    return imageHash(frame);
}

pub fn rgbaPixels(frame: rl.Image) []const rl.Color {
    std.debug.assert(frame.format == .uncompressed_r8g8b8a8);
    const pixels: [*]const rl.Color = @ptrCast(frame.data);
    const width: usize = @intCast(frame.width);
    const height: usize = @intCast(frame.height);
    return pixels[0 .. width * height];
}

pub fn imageHash(frame: rl.Image) u64 {
    return std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(rgbaPixels(frame)));
}

pub fn fixtureSpawn(kind: arena.FoeKind, area: *arena.Arena) !usize {
    return area.firstSpawn(kind) orelse error.FixtureMissingFoe;
}

pub fn placeSoloFoe(g: *sim.Game, kind: arena.FoeKind, area: *arena.Arena) !*foe_model.Foe {
    const slot = try fixtureSpawn(kind, area);
    g.placeFoes(area.spawns()[slot..][0..1], area);
    return &g.foes[0];
}

test "solo captures isolate the requested foe from a mixed fixture" {
    var map = try @import("map_format.zig").parse("version: 9\nat: pib 3 0 0\nat: split_morel 0 0 0\n");
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = freshScene(area, false);
    defer g.deinit();
    const foe = try placeSoloFoe(&g, .split_morel, area);
    try std.testing.expect(foe == &g.foes[0] and foe.kind == .split_morel and g.foes[1].hp == 0);
    try std.testing.expectError(error.FixtureMissingFoe, placeSoloFoe(&g, .corruptor, area));
}

pub fn prepareCentipede(g: *sim.Game, area: *arena.Arena) !*foe_model.Foe {
    const foe = &g.foes[try fixtureSpawn(.twinned_centipede, area)];
    if (foe.centipede_motion == null) return error.FixtureMissingCentipedeMotion;
    g.traveler.tips.skipPausing();
    g.vision.revealAll();
    return foe;
}

pub fn firstBrazier(area: *const arena.Arena) !arena.Brazier {
    const bowls = area.braziers();
    if (bowls.len == 0) return error.FixtureMissingBrazier;
    return bowls[0];
}

pub fn firstTree(snag: bool, area: *arena.Arena) !arena.Tree {
    for (area.trees()) |t| if (t.snag == snag and !t.fungal) return t;
    return error.FixtureMissingTree;
}

pub fn firstRuin(kind: @import("masonry.zig").Kind, broken: bool, area: *arena.Arena) !arena.Site {
    for (area.ruins()) |r| if (r.site.kind == kind and (r.site.missing > 0) == broken) return r.site;
    return error.FixtureMissingRuin;
}

pub fn infront(x: f32, z: f32) V {
    return v(x, 0, z + 2);
}

// A foe-free game on a throwaway map; the caller reloads the fixture when done.
pub fn sceneOn(renderer: *lighting.Renderer, map: *const world.World, area: *arena.Arena, reveal: bool) !sim.Game {
    try renderer.loadMap(map, area);
    return freshScene(area, reveal);
}

pub fn freshScene(area: *arena.Arena, reveal: bool) sim.Game {
    var g = sim.Game.fresh(area);
    g.weather = .forArea(area, weather_seed);
    g.clearFoes();
    if (reveal) g.vision.revealAll();
    return g;
}

pub fn lookFrom(eye: V, target: V, fovy: f32) rl.Camera3D {
    var camera = play_camera.at(target, fovy);
    camera.position = eye;
    return camera;
}

pub fn reloadFixture(renderer: *lighting.Renderer, area: *arena.Arena) void {
    var fixture = map_bundle.loadBundled(map_bundle.fixture_map) catch |err| std.debug.panic("Reloading the fixture: {s}", .{@errorName(err)});
    defer fixture.deinit();
    renderer.loadMap(&fixture, area) catch |err| std.debug.panic("Reloading the fixture: {s}", .{@errorName(err)});
}

pub fn drawScene(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, phase: f32, fx_time: f32, looks: Looks, area: *arena.Arena) !void {
    rl.clearBackground(.black);
    try renderer.draw(g, camera, phase, &.{}, .{ .scene = fx_time, .film = fx_time }, looks, area);
}

pub fn sceneTile(sheet: *capture_image.Sheet, index: usize, renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, phase: f32, fx_time: f32, looks: Looks, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    try drawScene(renderer, g, camera, phase, fx_time, looks, area);
    try sheet.addScreen(capture_image.squareView(), index);
}

pub fn heroTile(sheet: *capture_image.Sheet, index: usize, renderer: *lighting.Renderer, g: *const sim.Game, looks: Looks, area: *arena.Arena) !void {
    const view = play_view.cameraFor(g);
    const frame = try captureSceneAt(renderer, g, view, vision.noon, g.time, looks, area);
    defer rl.unloadImage(frame);
    const hero = rl.getWorldToScreen(g.pos.add(v(0, 0.9, 0)), view);
    sheet.addImage(frame, .init(hero.x - 90, hero.y - 90, 180, 180), index);
}

pub fn drawSceneFrame(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, looks: Looks, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    try drawScene(renderer, g, camera, vision.noon, 0, looks, area);
}

pub fn captureScene(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, looks: Looks, area: *arena.Arena) !rl.Image {
    return captureSceneAt(renderer, g, camera, vision.noon, 0, looks, area);
}

pub fn captureSceneAt(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, phase: f32, fx_time: f32, looks: Looks, area: *arena.Arena) !rl.Image {
    rl.beginDrawing();
    defer rl.endDrawing();
    try drawScene(renderer, g, camera, phase, fx_time, looks, area);
    return capture_image.readScreen();
}

pub fn saveScene(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, looks: Looks, area: *arena.Arena, name: []const u8) !void {
    try saveSceneAt(renderer, g, camera, vision.noon, 0, looks, area, name);
}

pub fn saveSceneAt(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, phase: f32, fx_time: f32, looks: Looks, area: *arena.Arena, name: []const u8) !void {
    const frame = try captureSceneAt(renderer, g, camera, phase, fx_time, looks, area);
    defer rl.unloadImage(frame);
    try capture_image.saveImage(frame, name);
}

pub fn captureFade(renderer: *lighting.Renderer, g: *sim.Game, camera: rl.Camera3D, looks: Looks, area: *arena.Arena, at: V, comptime name: []const u8) !void {
    const seconds = vision.TerrainFade.seconds;
    const edge = vision.side / 2;
    g.vision.fillRows(0, edge, .blank);
    g.time += seconds / 2;
    try saveScene(renderer, g, camera, looks, area, name ++ "-fade-out.png");
    try expectHalfFaded(renderer, at);
    g.time += seconds;
    try drawSceneFrame(renderer, g, camera, looks, area);
    if (renderer.terrain_fade.opacity(at) != 0) return error.StillVisible;
    g.vision.fillRows(0, edge, .white);
    g.time += seconds / 2;
    try saveScene(renderer, g, camera, looks, area, name ++ "-fade-in.png");
    try expectHalfFaded(renderer, at);
    g.time += seconds;
}

fn expectHalfFaded(renderer: *const lighting.Renderer, at: V) error{NotHalfFaded}!void {
    if (@abs(renderer.terrain_fade.opacity(at) - 0.5) > 0.01) return error.NotHalfFaded;
}

pub fn capturePoint(pos: V, camera: rl.Camera3D) rl.Vector2 {
    return rl.getWorldToScreenEx(pos, camera, rl.getRenderWidth(), rl.getRenderHeight());
}

pub fn colorAt(image: rl.Image, pixel: rl.Vector2) rl.Color {
    return rl.getImageColor(image, @intFromFloat(pixel.x), @intFromFloat(pixel.y));
}

pub fn expectSameSize(a: rl.Image, b: rl.Image) error{CaptureSizeChanged}!void {
    if (a.width != b.width or a.height != b.height) return error.CaptureSizeChanged;
}

pub fn countPixels(first: rl.Image, second: rl.Image, comptime counts: fn (rl.Color, rl.Color) bool) usize {
    const a = rgbaPixels(first);
    const b = rgbaPixels(second);
    var total: usize = 0;
    for (a, b) |x, y| total += @intFromBool(counts(x, y));
    return total;
}

pub fn pixelChanged(before: rl.Color, after: rl.Color) bool {
    return !std.meta.eql(before, after);
}

pub fn dyeChanged(before: rl.Color, after: rl.Color) bool {
    return @abs(@as(i16, before.r) - after.r) > 1;
}
