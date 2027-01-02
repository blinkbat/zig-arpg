const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_names = @import("map_names.zig");
const world_store = @import("world_store.zig");
const dialogue = @import("dialog_view.zig");
const rl = @import("raylib");
const controls = @import("controls.zig");
const hud = @import("hud.zig");
const hud_title = @import("hud_title.zig");
const save_notice = @import("save_notice.zig");
const lighting = @import("lighting.zig");
const menu = @import("menu.zig");
const player_options = @import("player_options.zig");
const sound_io = @import("sound_io.zig");
const shot_minecart = @import("shot_minecart.zig");
const shot_ground = @import("shot_ground.zig");
const Viewer = @import("hero_view.zig").Viewer;
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const looks_store = @import("looks_store.zig");
const render_target = @import("render_target.zig");
const EditorSession = @import("editor_session.zig").Session;
const step = @import("driver.zig");
const progression = @import("progression.zig");

const v = rl.Vector3.init;
const Driver = step.Driver;
const freshGame = step.freshGame;
const play_view = @import("play_view.zig");
const cameraFor = play_view.cameraFor;
const filmFor = play_view.filmFor;
const draw = play_view.draw;
const FrozenFrame = play_view.FrozenFrame;
const SceneDraw = play_view.SceneDraw;
const shot = @import("shot.zig");
const bench = @import("bench.zig");
const debug_view = @import("debug_view.zig");
const frame_watch = @import("frame_watch.zig");
const save_slots = @import("save_slots.zig");
const warp_view = @import("warp_view.zig");
const sim = @import("game.zig");
const Travel = @import("cave_travel.zig").Travel;

const Adventure = struct {
    name: map_names.Name = .{},
    path: ?[]const u8 = null,
    character: progression.Character = .{},

    fn load(a: Adventure, maps: world_store.Store) !world.World {
        if (a.path) |file| return world_store.readFile(std.fs.cwd(), file);
        if (a.name.len != 0) return maps.load(a.name.constSlice());
        return .{};
    }

    fn rename(a: *Adventure, before: map_names.Name, after: map_names.Name) void {
        if (map_files.follow(&a.name, before.constSlice(), after.constSlice())) a.path = null;
    }
};

test "an explicit adventure can start again after its editor file is renamed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const before = map_bundle.fixtureName("launch_before");
    const after = map_bundle.fixtureName("launch_after");
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(before, 40, 40);
    try e.save();
    var buffer: world_store.Store.Path = undefined;
    const path = try tmp.dir.realpathAlloc(std.testing.allocator, try world_store.Store.relative(&buffer, before));
    defer std.testing.allocator.free(path);
    var adventure = Adventure{ .name = map_names.boundedName(e.store.nameOf(path).?), .path = path, .character = .new_game };
    try e.renameFile(after);
    adventure.rename(map_names.boundedName(before), e.name);
    var reopened = try adventure.load(e.store);
    defer reopened.deinit();
    try std.testing.expectEqualStrings(after, reopened.name.constSlice());
    try std.testing.expectEqual(progression.Character.new_game, adventure.character);
    try std.testing.expectError(error.FileNotFound, world_store.readFile(std.fs.cwd(), path));
}

fn loadRoot(maps: world_store.Store, adventure: Adventure, name: []const u8) !world.World {
    return if (map_files.sameName(name, adventure.name.constSlice())) adventure.load(maps) else maps.load(name);
}

test "the title map is the last saved one after the editor moves on to another map" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = map_bundle.fixtureName("title_root");
    const other = map_bundle.fixtureName("title_other");
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(root, 28, 30);
    try e.save();
    e.newMap(other, 40, 40);
    try e.save();
    for ([_]Adventure{ .{ .name = map_names.boundedName(root) }, .{ .name = map_names.boundedName(other) } }) |adventure| {
        var shown = try loadRoot(e.store, adventure, root);
        defer shown.deinit();
        try std.testing.expectEqual(@as(f32, 28), shown.floor_w);
    }
}

fn loadRun(maps: world_store.Store, adventure: Adventure, checkpoint: ?*const save_slots.Checkpoint, renderer: ?*lighting.Renderer, area: *arena.Arena, looks: @import("wardrobe.zig").Looks) !world.World {
    var next = if (checkpoint) |saved| try maps.load(saved.map.constSlice()) else try adventure.load(maps);
    errdefer next.deinit();
    const progress = if (checkpoint) |saved| try saved.layoutProgress(&next) else null;
    const target = if (checkpoint) |saved| saved.spawn.pos else null;
    _ = try lighting.Renderer.loadPlayableMap(renderer, &next, .{
        .target = target,
        .fallback_target = target,
        .progress = if (progress) |*saved| saved else null,
        .recipes = looks.generators,
    }, area);
    return next;
}

test "continue finds clear ground when restored map progress blocks the checkpoint seat" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const maps = world_store.Store{ .root = tmp.dir };
    var map = world.World{};
    defer map.deinit();
    const edge = map.floor().hx - arena.actor_radius - 0.15;
    const seat = v(edge, 0, 9);
    const group = map_names.boundedName("collapse");
    const trigger = try map.add(.{ .kind = .location, .x = 5, .z = 5, .shape = .{ .w = 2, .d = 2 }, .location_name = group });
    _ = try map.add(.{ .kind = .boulder, .x = edge - 0.35, .z = seat.z, .location_name = group });
    try maps.save(&map, map_bundle.fixture_map);

    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = freshGame(step.new_game_phase, area);
    defer g.deinit();
    g.respawn = .{ .pos = seat, .face = g.face };
    try std.testing.expect(area.startBoulders(trigger));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    try std.testing.expect(area.playtestStart(seat) == null);
    const clear = area.nearestGround(seat).?;
    var travel = Travel{};
    defer travel.deinit();
    var checkpoint = try save_slots.Checkpoint.capture(&g, &map, map_bundle.fixture_map, step.new_game_phase, &travel, area);
    defer checkpoint.deinit();

    var loaded = try loadRun(maps, .{}, &checkpoint, null, area, .{});
    defer loaded.deinit();
    checkpoint.restore(&g, &loaded, &travel, area);
    try std.testing.expectEqual(clear, g.pos);
    try std.testing.expectEqual(clear, g.respawn.?.pos);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
}

const Options = struct {
    const Mode = enum { play, shot, shot_ui, shot_wide, film, check_render, bench, probe, ground_examples };

    mode: Mode = .play,
    map_path: ?[]const u8 = null,
    clip: ?[]const u8 = null,

    fn argument(args: anytype, previous: ?[]const u8, comptime missing: anyerror) ![]const u8 {
        if (previous != null) return error.RepeatedArgument;
        const value = args.next() orelse return missing;
        if (value.len == 0 or std.mem.startsWith(u8, value, "--")) return missing;
        return value;
    }

    fn parse(args: anytype) !Options {
        var options = Options{};
        _ = args.next();
        while (args.next()) |a| {
            const mode: ?Mode = inline for (comptime std.enums.values(Mode)) |m| {
                if (m == .play) continue;
                const flag = comptime blk: {
                    var name = @tagName(m)[0..].*;
                    std.mem.replaceScalar(u8, &name, '_', '-');
                    break :blk "--" ++ name;
                };
                if (std.mem.eql(u8, a, flag)) break m;
            } else null;
            if (mode) |m| {
                if (options.mode != .play) return error.RepeatedArgument;
                options.mode = m;
            } else if (std.mem.eql(u8, a, "--map")) {
                options.map_path = try argument(args, options.map_path, error.MissingMapPath);
            } else if (std.mem.eql(u8, a, "--clip")) {
                options.clip = try argument(args, options.clip, error.MissingClipName);
            } else return error.UnknownArgument;
        }
        if (options.clip != null and options.mode != .film) return error.ClipRequiresFilm;
        if (options.mode != .play and options.mode != .bench and options.map_path != null) return error.MapRequiresPlayOrBench;
        return options;
    }
};

test "a film takes one clip name and never consumes another option as its name" {
    const Args = std.process.ArgIteratorGeneral(.{});
    var args = try Args.init(std.testing.allocator, "reverie --film --clip whip");
    defer args.deinit();
    try std.testing.expectEqualStrings("whip", (try Options.parse(&args)).clip.?);
    var repeated = try Args.init(std.testing.allocator, "reverie --clip stomp --film --clip whip");
    defer repeated.deinit();
    try std.testing.expectError(error.RepeatedArgument, Options.parse(&repeated));
    var missing = try Args.init(std.testing.allocator, "reverie --film --clip --shot");
    defer missing.deinit();
    try std.testing.expectError(error.MissingClipName, Options.parse(&missing));
}

pub fn main() !void {
    var args = try std.process.argsWithAllocator(std.heap.page_allocator);
    defer args.deinit();
    const options = try Options.parse(&args);
    if (options.mode == .probe) return @import("large_worlds.zig").probe();
    const map_path = options.map_path;
    const hidden = options.mode != .play;
    var store = try looks_store.Store.init();
    defer store.deinit();
    const maps = world_store.Store{ .root = store.root };
    const starting = if (map_path == null and !hidden) map_bundle.startingName() else null;
    const name = if (map_path) |path| maps.nameOf(path) orelse "" else starting orelse "";
    const adventure = Adventure{ .path = map_path, .name = map_names.boundedName(name), .character = step.initialCharacter(name) };
    var map = if (hidden and map_path == null)
        try map_bundle.loadBundled(map_bundle.fixture_map)
    else
        try adventure.load(maps);
    defer map.deinit();
    const looks = try store.load();
    const area = try arena.Arena.create();
    defer area.destroy();
    const repair_start = if (hidden) loaded: {
        try area.loadWithRecipes(&map, looks.generators);
        break :loaded false;
    } else loaded: {
        area.loadTitle(&map, looks.generators) catch |err| {
            if (err != error.BlockedStart) return err;
            try area.loadEditorWithRecipes(&map, looks.generators);
            break :loaded true;
        };
        break :loaded false;
    };
    rl.setConfigFlags(.{ .window_hidden = hidden, .window_unfocused = hidden, .window_resizable = !hidden, .vsync_hint = !hidden, .msaa_4x_hint = true });
    rl.initWindow(1280, 720, map_names.app_name);
    if (!rl.isWindowReady()) return error.WindowInit;
    defer rl.closeWindow();
    try hud.init();
    defer hud.deinit();
    var renderer = try lighting.Renderer.init(looks.generators, &map, area);
    defer renderer.deinit();
    const font = try @import("hud_art.zig").loadFont(@embedFile("assets/Balthazar-Regular.ttf"));
    defer rl.unloadFont(font);
    var viewer = Viewer{};
    defer viewer.deinit();
    switch (options.mode) {
        .play, .probe => {},
        .bench => return bench.run(&renderer, &viewer, font, looks, area, map_path),
        .ground_examples => return shot_ground.captureGroundExamples(&renderer, &viewer, font, looks, area),
        .shot => return shot.run(&renderer, &viewer, font, looks, area),
        .film => {
            const prefix = "weapons-";
            if (options.clip) |clip| {
                if (std.meta.stringToEnum(shot_minecart.Clip, clip)) |ride| return shot_minecart.film(&renderer, looks, area, ride);
                if (std.mem.startsWith(u8, clip, prefix)) return @import("shot_weapons.zig").film(&renderer, looks, area, clip[prefix.len..]);
            }
            return @import("shot_fungal.zig").film(&renderer, &viewer, font, looks, area, options.clip);
        },
        .check_render => return shot.checkRender(&renderer, area),
        .shot_ui => return shot.runUI(&renderer, &viewer, font, looks, area),
        .shot_wide => return shot.runWide(&renderer, &viewer, font, looks, area),
    }
    rl.setExitKey(.null);
    rl.setWindowMinSize(@intFromFloat(menu.min_window.x), @intFromFloat(menu.min_window.y));
    rl.setTargetFPS(step.frames_per_second);

    const options_store = player_options.Store.open();
    var app = App{
        .maps = maps,
        .adventure = adventure,
        .store = &store,
        .map = &map,
        .area = area,
        .renderer = &renderer,
        .viewer = &viewer,
        .font = font,
        .active_name = adventure.name,
        .g = freshGame(step.new_game_phase, area),
        .ui = .{ .looks = looks, .slots = save_slots.scan(&maps), .options = options_store.saved },
        .options_store = options_store,
        .session = .init(maps.root),
    };
    defer app.deinit();
    app.session.editor.favorites = .open(store.root);
    app.session.shelf = .open(store.root);
    sound_io.initialGain(app.ui.options.gain());
    app.session.sounds.init(store.root);
    viewer.library = &app.session.shelf.library;
    if (repair_start) try app.repairStart();
    app.was_focused = rl.isWindowFocused();
    while (try app.update()) try app.drawFrame();
}

const App = struct {
    maps: world_store.Store,
    adventure: Adventure,
    store: *looks_store.Store,
    map: *world.World,
    area: *arena.Arena,
    renderer: *lighting.Renderer,
    viewer: *Viewer,
    font: rl.Font,
    active_name: map_names.Name,
    active_slot: ?save_slots.ActiveSlot = null,
    play_time_ns: u64 = 0,
    save_notice: save_notice.SaveNotice = .{},
    pending_save: ?save_slots.Checkpoint = null,
    phase: f32 = step.new_game_phase,
    g: sim.Game,
    driver: Driver = .{},
    travel: Travel = .{},
    pad: controls.Controls = .{},
    ui: menu.State,
    options_store: player_options.Store,
    frozen: ?FrozenFrame = null,
    menu_fade: play_view.MenuFade = .{},
    warp: ?warp_view.Warp = null,
    coordinate_alpha: f32 = 0,
    session: EditorSession,
    was_focused: bool = false,
    dt: f32 = 0,

    fn deinit(app: *App) void {
        frame_watch.stop();
        app.options_store.flush(app.ui.options);
        app.menu_fade.deinit();
        if (app.pending_save) |*state| state.deinit();
        for (&app.ui.slots) |*status| status.deinit();
        app.session.deinit();
        if (app.warp) |*w| w.deinit();
        app.pad.stop();
        app.travel.deinit();
        app.g.deinit();
    }

    fn rootName(app: *const App) []const u8 {
        return app.active_name.constSlice();
    }

    fn mapName(app: *const App) []const u8 {
        return app.travel.name(displayName(app.rootName(), app.adventure.path));
    }

    fn activeMap(app: *const App) *const world.World {
        return app.travel.map(app.map);
    }

    fn playtesting(app: *const App) bool {
        return app.ui.screen == .map and app.session.playtest != null;
    }

    fn repairStart(app: *App) !void {
        app.ui.screen = .map;
        try app.enterEditor(false);
        app.session.editor.say("Move the hero start to open ground", .{});
    }

    fn enterEditor(app: *App, from_cave: bool) !void {
        try app.session.enter(app.map, app.rootName(), app.renderer, app.ui.looks, app.area, from_cave);
        try app.session.view.frame(&app.session.editor, app.renderer, app.session.draft, 0, app.area);
    }

    fn update(app: *App) !bool {
        if (rl.windowShouldClose()) {
            if (app.ui.screen != .map or app.session.requestQuit(app.ui.looks) catch |err| app.session.survive(err)) return false;
        }
        app.watchFrame();
        const focused = rl.isWindowFocused();
        if (!focused) frame_watch.count(.unfocused, 1);
        if (app.ui.screen == .map) frame_watch.count(.editor, 1);
        const toggle_fullscreen = focused and rl.isKeyPressed(controls.bindings.confirm.key) and controls.altDown();
        if (toggle_fullscreen) rl.toggleBorderlessWindowed();
        app.passTime(focused);
        const size = render_target.windowPixels();
        const in_game = if (app.playtesting())
            app.session.character == null and app.session.panel.prompt == null and !app.session.travel.busy()
        else
            app.ui.screen == .playing and !app.travel.busy();
        var frame = app.pad.read(app.dt, app.padGame(), cameraFor(app.padGame()), filmFor(app.padGame(), &app.ui.filter), size, .{ .in_game = in_game and focused, .editing = app.ui.screen == .map and !app.playtesting() });
        if (toggle_fullscreen) frame.menu.confirm = false;
        if (app.ui.screen == .map and !toggle_fullscreen and focused) {
            const leave = app.session.update(app.renderer, app.store, &app.ui.looks, app.viewer, size, app.dt, frame, &app.ui.filter, app.area) catch |err| app.session.survive(err);
            if (app.session.renamed_map) |rename| {
                app.session.renamed_map = null;
                app.adventure.rename(rename.before, rename.after);
                for (&app.ui.slots) |*status| status.deinit();
                app.ui.slots = save_slots.scan(&app.maps);
                if (map_files.follow(&app.active_name, rename.before.constSlice(), rename.after.constSlice())) app.reloadRoot();
            }
            if (leave) {
                app.reloadRoot();
                try app.returnToTitle();
                frame.menu = .{};
            }
        }
        if (app.session.quit) return false;
        if (app.ui.screen == .map) {
            app.feelPlaytest(focused);
        } else if (!focused) {
            app.driver = .{};
            app.ui.cancelInteraction();
            if (app.warp) |*w| w.cancelInteraction();
            app.pad.stop();
        } else if (app.heldByModal(frame, size, !toggle_fullscreen)) {
            app.driver.pause(&app.g);
            app.pad.stop();
        } else {
            const previous = app.ui.screen;
            if (!try app.updateScreen(frame, size)) return false;
            if (app.ui.screen == .playing and previous == .playing) {
                app.play(frame);
            } else if (app.ui.atCrystalMenu(&app.g)) {
                app.travel.runSeated(&app.driver, &app.g, app.phase, app.dt, app.map, app.area);
                app.pad.stop();
            } else {
                app.driver = .{};
                app.pad.stop();
                if (app.ui.screen == .title) app.g.time += app.dt;
            }
        }
        const s = &app.session;
        if (app.playtesting()) {
            s.sounds.listen(&s.playtest.?, s.travel.name(s.editor.name.constSlice()));
        } else if (app.ui.screen == .playing or app.ui.atCrystalMenu(&app.g)) {
            s.sounds.listen(&app.g, app.travel.name(app.rootName()));
        } else s.sounds.leavePlay();
        sound_io.setGain(app.ui.options.gain());
        app.options_store.keep(app.ui.options, app.ui.screen == .options);
        frame_watch.lap(.update);
        return true;
    }

    fn watchFrame(app: *App) void {
        const enabled = app.ui.debug_options.contains(.watch);
        if (enabled != frame_watch.on) {
            if (enabled) frame_watch.start(app.store.root, app.mapName()) catch |err| {
                std.log.warn("frame watch could not start ({s})", .{@errorName(err)});
                app.ui.debug_options.remove(.watch);
            } else frame_watch.stop();
        } else frame_watch.beginFrame();
        if (rl.isKeyPressed(frame_watch.mark_key)) frame_watch.mark();
        if (rl.isWindowResized()) frame_watch.count(.resized, 1);
    }

    fn passTime(app: *App, focused: bool) void {
        const elapsed = rl.getFrameTime();
        if (app.was_focused and focused and app.ui.screen == .playing and !app.g.tutorialPauses() and app.active_slot != null and elapsed > 0) {
            app.play_time_ns +|= @intFromFloat(@as(f64, elapsed) * std.time.ns_per_s);
        }
        app.dt = std.math.clamp(elapsed, 0, step.max_frame_dt);
        const notice_dt = @max(0, elapsed);
        app.save_notice.advance(notice_dt);
        if (app.was_focused and !focused and app.ui.screen == .map and !app.playtesting()) {
            app.session.loseFocus(app.renderer, app.dt, app.area) catch |err| {
                _ = app.session.survive(err);
            };
        }
        app.was_focused = focused;
        app.padGame().advanceNotices(app.dt);
    }

    fn padGame(app: *App) *sim.Game {
        return if (app.playtesting()) &app.session.playtest.? else &app.g;
    }

    fn feelPlaytest(app: *App, focused: bool) void {
        if (focused and app.session.playtest != null and app.session.panel.prompt == null) {
            const game = &app.session.playtest.?;
            app.pad.rumble(game.feel.motor_low, game.feel.motor_high);
        } else {
            app.session.driver = .{};
            app.pad.stop();
            if (!focused) if (app.session.character) |*panel| panel.cancelInteraction();
        }
    }

    fn heldByModal(app: *App, frame: controls.Frame, size: rl.Vector2, allow_wake_press: bool) bool {
        return app.travel.step(&app.g, app.dt, app.phase, app.map, app.rootName(), app.maps, app.renderer, app.area) or
            (app.ui.screen == .playing and play_view.advanceModal(&app.g, app.activeMap(), &app.session.shelf.library, frame, size, app.dt, .{ .wake_press = allow_wake_press }, app.area));
    }

    fn updateScreen(app: *App, frame: controls.Frame, size: rl.Vector2) !bool {
        switch (app.ui.screen) {
            .warp => app.updateWarp(frame, size),
            .character => app.updateCharacter(frame, size),
            else => {
                if (!app.ui.openCrystal(&app.g) and app.ui.update(frame.menu, app.pad.using_pad, frame.pointer, size, app.dt)) return false;
                if (app.ui.screen == .warp) app.openWarp();
                if (app.ui.to_title) {
                    app.ui.to_title = false;
                    try app.returnToTitle();
                }
            },
        }
        if (app.ui.advance_clock) {
            app.ui.advance_clock = false;
            app.phase = step.passTime(app.phase, 0, true, app.area.mapOptions());
            step.prime(&app.g, app.phase, app.area);
        }
        if (app.ui.screen == .map) try app.enterEditor(app.travel.current != null);
        if (app.ui.launch) |launch| {
            app.ui.launch = null;
            app.startRun(launch);
        }
        return true;
    }

    fn openWarp(app: *App) void {
        app.warp = warp_view.Warp.open(app.travel.name(app.rootName()), app.mapName(), app.activeMap(), app.area.groundMap(), .{ app.g.pos.x, app.g.pos.z }, app.maps, app.pad.using_pad) catch |err| {
            std.log.warn("warp map could not open ({s})", .{@errorName(err)});
            app.ui.screen = .debug;
            return;
        };
    }

    fn updateWarp(app: *App, frame: controls.Frame, size: rl.Vector2) void {
        const w = &app.warp.?;
        const action = w.update(frame, size, app.dt) orelse return;
        @import("sound_bank.zig").emit(if (action == .back) .menu_cancel else .menu_confirm);
        switch (action) {
            .back => app.ui.screen = .debug,
            .warp => |target| {
                app.travel.warp(&app.g, target.map, target.crystal, app.phase, app.map, app.rootName(), app.maps, app.renderer, app.area) catch |err| app.travel.reportFailure("warp", err, 0);
                app.ui.screen = .playing;
            },
        }
        w.deinit();
        app.warp = null;
    }

    fn updateCharacter(app: *App, frame: controls.Frame, size: rl.Vector2) void {
        const before = app.g.character();
        app.ui.updateCharacter(&app.g, frame, size, app.dt);
        if (app.g.atCrystal() and !std.meta.eql(before, app.g.character())) app.saveCheckpoint();
    }

    fn startRun(app: *App, launch: menu.Launch) void {
        var checkpoint: ?save_slots.Checkpoint = if (launch == .continue_game) save_slots.load(launch.continue_game) catch |err| {
            std.log.warn("Cannot load slot ({s})", .{@errorName(err)});
            app.ui.slot_error = "Could not read this save.";
            return;
        } else null;
        defer if (checkpoint) |*saved| saved.deinit();
        const next = loadRun(app.maps, app.adventure, if (checkpoint) |*saved| saved else null, app.renderer, app.area, app.ui.looks) catch |err| {
            std.log.warn("Cannot start game ({s})", .{@errorName(err)});
            app.ui.slot_error = "Could not load the map or spawn point.";
            return;
        };
        app.travel.deinit();
        app.map.deinit();
        app.map.* = next;
        if (checkpoint) |*saved| {
            app.active_name = saved.map;
            app.phase = saved.phase;
            saved.restore(&app.g, app.map, &app.travel, app.area);
        } else {
            app.active_name = app.adventure.name;
            app.phase = step.startPhase(step.new_game_phase, app.area);
            step.beginNewGame(&app.g, app.map, app.adventure.character, app.phase, app.area);
        }
        app.active_slot = launch.activeSlot();
        app.play_time_ns = (if (checkpoint) |*saved| saved.play_seconds orelse 0 else 0) *| std.time.ns_per_s;
        app.save_notice = .{};
        app.ui.screen = .playing;
    }

    fn play(app: *App, frame: controls.Frame) void {
        const g = &app.g;
        if (frame.restart and g.canRise()) {
            app.travel.rise(g, app.phase, app.map, app.renderer, app.area);
            app.driver = .{};
            app.pad.stop();
        }
        if (app.travel.run(&app.driver, g, &app.phase, app.dt, frame.input, frame.advance, app.map, app.area) == .renewed) {
            app.renderer.tracks.reset();
            app.saveCheckpoint();
        }
        app.pad.rumble(g.feel.motor_low, g.feel.motor_high);
    }

    fn reloadRoot(app: *App) void {
        const next = loadRoot(app.maps, app.adventure, app.rootName()) catch |err| {
            std.log.warn("Cannot reload the title map ({s})", .{@errorName(err)});
            return;
        };
        app.map.deinit();
        app.map.* = next;
    }

    fn returnToTitle(app: *App) !void {
        app.renderer.scene = null;
        try app.renderer.loadMapWithRecipes(app.map, app.ui.looks.generators, app.area);
        app.ui.screen = .title;
        app.ui.selected = .start;
        app.travel.deinit();
        app.active_slot = null;
        app.save_notice = .{};
        app.phase = step.new_game_phase;
        step.restart(&app.g, app.phase, app.area);
    }

    fn saveCheckpoint(app: *App) void {
        if (app.active_slot == null) return;
        if (app.pending_save) |*stale| {
            stale.deinit();
            app.pending_save = null;
        }
        app.pending_save = save_slots.Checkpoint.capture(&app.g, app.map, app.rootName(), app.phase, &app.travel, app.area) catch |err| return app.saveFailed(err);
        app.pending_save.?.play_seconds = app.play_time_ns / std.time.ns_per_s;
    }

    fn saveFailed(app: *App, err: anyerror) void {
        std.log.warn("Cannot save checkpoint ({s})", .{@errorName(err)});
        app.save_notice = .{ .failed_slot = app.active_slot.?.slot.number(), .age = 0 };
    }

    fn publishCheckpoint(app: *App) void {
        const state = if (app.pending_save) |*pending| pending else return;
        defer {
            state.deinit();
            app.pending_save = null;
        }
        const slot = app.active_slot.?.slot;
        app.active_slot.?.save(state) catch |err| return app.saveFailed(err);
        const status = &app.ui.slots[@intFromEnum(slot)];
        status.deinit();
        status.* = .{ .ready = state.menuSummary(null) };
        app.save_notice.saved();
    }

    fn menuView(app: *const App) play_view.MenuView {
        var view = play_view.MenuView.from(&app.ui);
        if (view.screen == .map) {
            const s = &app.session;
            if (s.panel.prompt) |*prompt| {
                view.prompt = std.meta.activeTag(prompt.*);
                view.picker = prompt.* == .link and prompt.link.picker != null;
            }
            view.favorites = s.panel.favorites;
            view.script = s.script.open;
            if (s.studio) |studio| if (studio.open) {
                view.sounds = studio.modal != null;
            };
            if (s.script.open) view.modal = s.script.modal();
            if (s.portraits.open) view.portraits = .{ .modal = s.portraits.modal() };
            view.playtest = s.playtest != null;
            if (s.character) |*state| view.picker = state.picking();
        }
        return view;
    }

    fn drawFrame(app: *App) !void {
        rl.beginDrawing();
        defer rl.endDrawing();
        defer frame_watch.lap(.overlay);
        app.coordinate_alpha = hud.fadeToward(app.coordinate_alpha, app.ui.debug_options.contains(.coordinates), app.dt / hud.ui_fade);
        const opening = app.menu_fade.begin(app.menuView());
        switch (app.ui.screen) {
            .map => {
                app.drawEditor();
                app.frozen = null;
            },
            .warp => {
                rl.clearBackground(.black);
                app.warp.?.draw(app.font, app.pad.using_pad);
                app.frozen = null;
            },
            else => try app.drawGame(opening),
        }
        app.menu_fade.finish(app.dt);
    }

    fn drawEditor(app: *App) void {
        const s = &app.session;
        s.draw(app.renderer, app.viewer, app.font, &app.ui.filter, .{ .pad = app.pad.using_pad, .performance = app.ui.debug_options.contains(.performance) }, app.area) catch |err| {
            _ = s.survive(err);
        };
        if (app.coordinate_alpha > 0) {
            if (s.playtest) |*play_game| {
                if (s.character == null) {
                    _ = debug_view.draw(app.font, .playtest, s.travel.name(if (s.fight != null) "Fight" else s.editor.name.constSlice()), s.travel.map(s.playtestRoot()).placements.items, play_game.pos, cameraFor(play_game), filmFor(play_game, &app.ui.filter), app.area, rl.getMousePosition(), app.coordinate_alpha);
                }
            } else if (!s.look.isolated and !s.covered()) {
                debug_view.drawEditor(app.font, &s.editor, s.view.filter(&app.ui.filter), rl.getMousePosition(), app.coordinate_alpha);
            }
        }
        if (s.playtest != null) {
            s.travel.draw(app.font);
            s.panel.drawModal(&s.editor, app.font);
        }
    }

    fn drawGame(app: *App, opening: bool) !void {
        const g = &app.g;
        const screen = app.ui.screen;
        const phase = step.mapPhase(app.phase, app.area);
        const next = FrozenFrame.forMenu(&app.ui, filmFor(g, &app.ui.filter), render_target.windowPixels(), .{ rl.getRenderWidth(), rl.getRenderHeight() }, app.pad.using_pad, phase);
        const mode: SceneDraw = if (app.pending_save) |*state|
            .{ .checkpoint = &state.snapshot }
        else if (opening)
            .{ .opening = &app.menu_fade }
        else if (next == null)
            .live
        else if (std.meta.eql(next, app.frozen)) .reuse else .freeze;
        errdefer app.publishCheckpoint();
        const retained = try draw(app.renderer, app.font, g, phase, app.pad.using_pad, &app.ui, @floatCast(rl.getTime()), mode, app.area);
        app.publishCheckpoint();
        app.frozen = if (retained) next else null;
        if (app.coordinate_alpha > 0 and (screen == .playing or screen == .paused or (screen == .debug and app.ui.debug_from == .paused))) {
            _ = debug_view.draw(app.font, .play, app.mapName(), app.activeMap().placements.items, g.pos, cameraFor(g), filmFor(g, &app.ui.filter), app.area, rl.getMousePosition(), app.coordinate_alpha);
        }
        if (screen == .playing) {
            try dialogue.drawPlay(g, app.activeMap(), app.viewer, app.ui.looks, app.font, app.pad.using_pad, &app.renderer.menu_title);
            app.travel.draw(app.font);
        } else if (screen == .paused) {
            if (g.script.title) |title| try hud_title.drawAreaTitle(app.font, title, &app.renderer.menu_title, menu.pause_panel_right);
        }
        if (screen == .playing or screen == .character) {
            app.save_notice.draw(app.font, g, &app.ui);
        }
    }
};

fn displayName(root_name: []const u8, map_path: ?[]const u8) []const u8 {
    return if (root_name.len == 0 and map_path != null) std.fs.path.stem(map_path.?) else root_name;
}

test "fixed storage stays within the memory budgets" {
    const mib = 1024 * 1024;
    inline for (.{
        .{ App, 20 * mib },
        .{ EditorSession, 17 * mib },
        .{ sim.Game, 3 * mib },
        .{ arena.Arena, 48 * mib },
        .{ lighting.Renderer, 3 * mib },
        .{ save_slots.Checkpoint, 320 * 1024 },
    }) |budget| {
        const T, const limit = budget;
        if (@sizeOf(T) > limit) {
            std.debug.print("{s} uses {d} bytes of {d} allowed\n", .{ @typeName(T), @sizeOf(T), limit });
            return error.StorageBudgetExceeded;
        }
    }
}

test {
    _ = map_files;
    _ = world_store;
    _ = @import("foe.zig");
    _ = @import("game_foes.zig");
    _ = @import("armor.zig");
    _ = @import("rings.zig");
    _ = @import("enum_fields.zig");
    _ = @import("item_facts.zig");
    _ = @import("targeting.zig");
    _ = @import("text_format.zig");
    _ = @import("interaction.zig");
    _ = @import("hero_action.zig");
    _ = @import("ailments.zig");
    _ = @import("loot.zig");
    _ = @import("notes.zig");
    _ = @import("bestiary.zig");
    _ = @import("bestiary_view.zig");
    _ = @import("editor_favorites.zig");
    _ = @import("editor_fields.zig");
    _ = @import("editor_tip.zig");
    _ = @import("play_camera.zig");
    _ = @import("rest.zig");
    _ = @import("stone_art.zig");
    _ = @import("wolf.zig");
    _ = @import("wagon.zig");
    _ = @import("camp.zig");
    _ = @import("candles.zig");
    _ = @import("graves.zig");
    _ = @import("small_snag.zig");
    _ = @import("remains.zig");
    _ = @import("camper.zig");
    _ = @import("luido.zig");
    _ = @import("shop_view.zig");
    _ = @import("wunda.zig");
    _ = @import("figure_pose.zig");
    _ = @import("effects_art.zig");
    _ = @import("foe_layers.zig");
    _ = @import("combat.zig");
    _ = @import("foe_ai.zig");
    _ = @import("lighting_map.zig");
    _ = @import("editor_overlay.zig");
    _ = @import("arena_props.zig");
    _ = @import("areas.zig");
    _ = @import("script.zig");
    _ = @import("script_test.zig");
    _ = @import("editor_input.zig");
    _ = @import("editor_script.zig");
    _ = @import("editor_script_text.zig");
    _ = @import("text_edit.zig");
    _ = @import("editor_script_view.zig");
    _ = @import("editor_board.zig");
    _ = @import("editor_sounds.zig");
    _ = @import("sound_bank.zig");
    _ = @import("sound_actions.zig");
    _ = @import("sound_project.zig");
    _ = @import("sound_theme.zig");
    _ = @import("sound_io.zig");
    _ = @import("player_options.zig");
    _ = @import("sound_mix.zig");
    _ = @import("sound_style.zig");
    _ = @import("sound_effects.zig");
    _ = @import("sound_presets.zig");
    _ = @import("editor_portraits.zig");
    _ = @import("portraits.zig");
    _ = @import("expression.zig");
    _ = @import("art.zig");
    _ = @import("progression.zig");
    _ = @import("passive_nodes.zig");
    _ = @import("passive_board.zig");
    _ = @import("save_slots.zig");
    _ = @import("saved_slots.zig");
    _ = @import("list.zig");
    _ = @import("chunk_stream.zig");
    _ = @import("foe_crowd.zig");
    _ = @import("foe_rest.zig");
    _ = @import("open_ground.zig");
    _ = @import("save_preview.zig");
    _ = @import("character_view.zig");
    _ = @import("dialog_view.zig");
    _ = @import("command_row.zig");
    _ = @import("equipment_view.zig");
    _ = @import("item_grid.zig");
    _ = @import("items_view.zig");
    _ = @import("consumables.zig");
    _ = @import("ground_art.zig");
    _ = @import("water_art.zig");
    _ = @import("bird.zig");
    _ = @import("firefly.zig");
    _ = @import("foliage.zig");
    _ = @import("foliage_tracks.zig");
    _ = @import("rat.zig");
    _ = @import("squirrel.zig");
    _ = @import("crab.zig");
    _ = @import("jellyfish.zig");
    _ = @import("minecart.zig");
    _ = @import("game_minecart.zig");
    _ = @import("minecart_art.zig");
    _ = @import("shot_minecart.zig");
    _ = @import("fish.zig");
    _ = @import("calc.zig");
    _ = @import("scenery.zig");
    _ = @import("formations.zig");
    _ = @import("mushroom.zig");
    _ = @import("bloat.zig");
    _ = @import("sporeling.zig");
    _ = @import("skeleton_warrior.zig");
    _ = @import("bandit.zig");
    _ = @import("bandit_art.zig");
    _ = @import("bandit_ai.zig");
    _ = @import("bandit_test.zig");
    _ = @import("fissure.zig");
    _ = @import("fissure_art.zig");
    _ = @import("fire_imp.zig");
    _ = @import("chest.zig");
    _ = @import("mimic.zig");
    _ = @import("quayside_scavenger_test.zig");
    _ = @import("grab.zig");
    _ = @import("bridge.zig");
    _ = @import("cave.zig");
    _ = @import("cavern.zig");
    _ = @import("cave_travel.zig");
    _ = @import("crystalline_bud.zig");
    _ = @import("crystal.zig");
    _ = @import("fx.zig");
    _ = @import("generation.zig");
    _ = @import("grove.zig");
    _ = @import("grove_chunks.zig");
    _ = @import("hero.zig");
    _ = @import("hero_motion.zig");
    _ = @import("hero_view.zig");
    _ = @import("masonry.zig");
    _ = @import("melee.zig");
    _ = @import("paper.zig");
    _ = @import("pib.zig");
    _ = @import("golem.zig");
    _ = @import("spine_spitter.zig");
    _ = @import("corruptor.zig");
    _ = @import("fungal_shambler.zig");
    _ = @import("fungal_shambler_test.zig");
    _ = @import("fungal_motion_test.zig");
    _ = @import("split_morel.zig");
    _ = @import("fungal_devourer.zig");
    _ = @import("fungal_warden_test.zig");
    _ = @import("fungal_brawler_test.zig");
    _ = @import("fungal_hazards.zig");
    _ = @import("fungal_hazard_art.zig");
    _ = @import("laser_barrage.zig");
    _ = @import("twinned_centipede.zig");
    _ = @import("great_twinned_toad.zig");
    _ = @import("toad_test.zig");
    _ = @import("mother_lantern.zig");
    _ = @import("larva.zig");
    _ = @import("mother_lantern_ai.zig");
    _ = @import("lantern_hazards.zig");
    _ = @import("lantern_hazard_art.zig");
    _ = @import("mother_lantern_test.zig");
    _ = @import("centipede_ai.zig");
    _ = @import("slime.zig");
    _ = @import("trunks.zig");
    _ = @import("fungal_snag.zig");
    _ = @import("vision.zig");
    _ = @import("wardrobe.zig");
    _ = @import("liquids.zig");
    _ = @import("material_texture.zig");
    _ = @import("looks_store.zig");
    _ = @import("waterfall.zig");
    _ = @import("weather.zig");
    _ = @import("ambience.zig");
    _ = @import("dragonfly.zig");
    _ = @import("dragonfly_perch.zig");
    _ = @import("haunts.zig");
    _ = @import("ground_texels.zig");
    _ = @import("weather_fog.zig");
    _ = @import("weather_plan.zig");
    _ = @import("editor_weather.zig");
    _ = @import("arena.zig");
    _ = @import("arena_bits.zig");
    _ = @import("arena_test.zig");
    _ = @import("arena_navigation.zig");
    _ = @import("terrain_grid.zig");
    _ = @import("terrain_paths.zig");
    _ = @import("arena_sight.zig");
    _ = @import("world.zig");
    _ = @import("terrain.zig");
    _ = @import("relief.zig");
    _ = @import("cliff_rim.zig");
    _ = @import("jitter.zig");
    _ = @import("editor.zig");
    _ = @import("editor_test.zig");
    _ = @import("world_test.zig");
    _ = @import("terrain_test.zig");
    _ = @import("terrain_refresh_test.zig");
    _ = @import("distant_chunks.zig");
    _ = @import("editor_roster.zig");
    _ = @import("placement_ledger.zig");
    _ = @import("editor_large_test.zig");
    _ = @import("game_surroundings.zig");
    _ = @import("hud_test.zig");
    _ = @import("hud_loot.zig");
    _ = @import("hud_play.zig");
    _ = @import("effects_art_test.zig");
    _ = @import("grove_test.zig");
    _ = @import("editor_tool.zig");
    _ = @import("editor_pick.zig");
    _ = @import("editor_wheel.zig");
    _ = @import("editor_box.zig");
    _ = @import("editor_location_tool.zig");
    _ = @import("editor_border_tool.zig");
    _ = @import("pick.zig");
    _ = @import("editor_look.zig");
    _ = @import("editor_view.zig");
    _ = @import("editor_panel.zig");
    _ = @import("editor_panel_test.zig");
    _ = @import("editor_prompt.zig");
    _ = @import("game.zig");
    _ = @import("game_test.zig");
    _ = @import("game_world_test.zig");
    _ = @import("game_foe_test.zig");
    _ = @import("game_foe_attack_test.zig");
    _ = @import("game_hero_test.zig");
    _ = @import("game_rest_test.zig");
    _ = @import("arrow_puzzle_test.zig");
    _ = @import("field_items_test.zig");
    _ = @import("projectile.zig");
    _ = @import("controls.zig");
    _ = @import("driver.zig");
    _ = @import("replay.zig");
    _ = @import("play_view.zig");
    _ = @import("editor_session.zig");
    _ = @import("large_worlds.zig");
    _ = @import("lighting.zig");
    _ = @import("lighting_model.zig");
    _ = @import("lighting_upload.zig");
    _ = @import("lighting_lights.zig");
    _ = @import("menu.zig");
    _ = warp_view;
    _ = @import("retro.zig");
    _ = @import("render_target.zig");
    _ = @import("hud.zig");
    _ = @import("hud_art.zig");
    _ = @import("workers.zig");
    _ = @import("frame_watch.zig");
    _ = @import("bench.zig");
    _ = shot;
    _ = @import("capture.zig");
    _ = @import("shot_scene.zig");
    _ = @import("shot_items.zig");
    _ = @import("shot_bandits.zig");
    _ = @import("shot_weapons.zig");
    _ = @import("shot_foes.zig");
    _ = @import("shot_hookshot.zig");
    _ = @import("shot_ui.zig");
    _ = @import("shot_check.zig");
    _ = @import("explosive_barrel_test.zig");
    _ = @import("drawbridge_test.zig");
    _ = @import("firebomb.zig");
    _ = @import("pitch.zig");
    _ = @import("game_props_test.zig");
    _ = @import("friendly_fire_test.zig");
    _ = @import("hook_pole.zig");
    _ = @import("game_hook_test.zig");
    _ = @import("weapon_variants_test.zig");
    _ = @import("shot_bosses.zig");
    _ = @import("canvas.zig");
    _ = @import("arena_buckets.zig");
    _ = dialogue;
}
