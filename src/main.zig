const std = @import("std");
const dialogue = @import("dialog_view.zig");
const rl = @import("raylib");
const calc = @import("calc.zig");
const controls = @import("controls.zig");
const hud = @import("hud.zig");
const lighting = @import("lighting.zig");
const menu = @import("menu.zig");
const Viewer = @import("hero_view.zig").Viewer;
const vision = @import("vision.zig");
const world = @import("world.zig");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const looks_store = @import("looks_store.zig");
const render_target = @import("render_target.zig");
const EditorSession = @import("editor_session.zig").Session;
const step = @import("driver.zig");
const Driver = step.Driver;
const freshGame = step.freshGame;
const play_view = @import("play_view.zig");
const cameraFor = play_view.cameraFor;
const draw = play_view.draw;
const FrozenFrame = play_view.FrozenFrame;
const SceneDraw = play_view.SceneDraw;
const shot = @import("shot.zig");
const bench = @import("bench.zig");
const debug_view = @import("debug_view.zig");
const frame_watch = @import("frame_watch.zig");
const save_slots = @import("save_slots.zig");
const warp_view = @import("warp_view.zig");

const SaveNotice = struct {
    slot: save_slots.Slot,
    failed: bool = false,
    age: f32 = 0,

    const duration = 2.6;

    fn draw(n: SaveNotice, font: rl.Font) void {
        const fade = hud.ui_fade;
        const alpha = calc.window(n.age, 0, fade, duration - fade, duration);
        if (alpha == 0) return;
        const view = hud.View.begin();
        defer rl.endMode2D();
        var buffer: [32]u8 = undefined;
        const label = std.fmt.bufPrintZ(&buffer, "{s} slot {d}", .{ if (n.failed) "Could not save to" else "Saved to", n.slot.number() }) catch unreachable;
        hud.center(font, label, view.w / 2, view.h * 0.73, 24, 0, hud.ivory.fade(alpha));
    }
};

fn loadAdventure(maps: world.Store, path: ?[]const u8, name: []const u8) !world.World {
    if (path) |file| return world.readFile(std.fs.cwd(), file);
    if (name.len != 0) return maps.load(name);
    return .{};
}

fn loadRun(maps: world.Store, path: ?[]const u8, name: []const u8, checkpoint: ?*const save_slots.Checkpoint, renderer: ?*lighting.Renderer, area: *arena.Arena, looks: @import("wardrobe.zig").Looks) !world.World {
    var next = if (checkpoint) |saved| try maps.load(saved.map.constSlice()) else try loadAdventure(maps, path, name);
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
    const maps = world.Store{ .root = tmp.dir };
    var map = world.World{};
    defer map.deinit();
    const edge = map.floor().hx - arena.actor_radius - 0.15;
    const seat = @import("game.zig").v(edge, 0, 9);
    const group = world.boundedName("collapse");
    const trigger = try map.add(.{ .kind = .location, .x = 5, .z = 5, .shape = .{ .w = 2, .d = 2 }, .location_name = group });
    _ = try map.add(.{ .kind = .boulder, .x = edge - 0.35, .z = seat.z, .location_name = group });
    try maps.save(&map, world.fixture_map);

    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    var g = freshGame(step.new_game_phase, area);
    defer g.deinit();
    g.respawn = .{ .pos = seat, .face = g.face };
    try std.testing.expect(area.startBoulders(trigger));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    try std.testing.expect(area.playtestStart(seat) == null);
    const clear = area.nearestGround(seat).?;
    var travel = @import("cave_travel.zig").Travel{};
    defer travel.deinit();
    var checkpoint = try save_slots.Checkpoint.capture(&g, &map, world.fixture_map, step.new_game_phase, &travel, area);
    defer checkpoint.deinit();

    var loaded = try loadRun(maps, null, "", &checkpoint, null, area, .{});
    defer loaded.deinit();
    checkpoint.restore(&g, &loaded, &travel, area);
    try std.testing.expectEqual(clear, g.pos);
    try std.testing.expectEqual(clear, g.respawn.?.pos);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
}

pub fn main() !void {
    var args = try std.process.argsWithAllocator(std.heap.page_allocator);
    defer args.deinit();
    _ = args.next();
    const Mode = enum { play, shot, bench, ground_examples };
    var run: Mode = .play;
    var map_path: ?[]const u8 = null;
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
            if (run != .play) return error.RepeatedArgument;
            run = m;
        } else if (std.mem.eql(u8, a, "--map")) {
            if (map_path != null) return error.RepeatedArgument;
            const path = args.next() orelse return error.MissingMapPath;
            if (path.len == 0 or std.mem.startsWith(u8, path, "--")) return error.MissingMapPath;
            map_path = path;
        } else return error.UnknownArgument;
    }
    const hidden = run != .play;
    if (hidden and run != .bench and map_path != null) return error.MapRequiresPlayOrBench;
    var store = try looks_store.Store.init();
    defer store.deinit();
    const maps = world.Store{ .root = store.root };
    const starting = if (map_path == null and !hidden) world.startingName() else null;
    var map = if (hidden and map_path == null)
        try world.loadBundled(world.fixture_map)
    else
        try loadAdventure(maps, map_path, starting orelse "");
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
    rl.initWindow(1280, 720, world.app_name);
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
    switch (run) {
        .play => {},
        .bench => return bench.run(&renderer, &viewer, font, looks, area, map_path),
        .ground_examples => return shot.captureGroundExamples(&renderer, &viewer, font, looks, area),
        .shot => return shot.run(&renderer, &viewer, font, looks, area),
    }
    rl.setExitKey(.null);
    rl.setWindowMinSize(@intFromFloat(menu.min_window.x), @intFromFloat(menu.min_window.y));
    rl.setTargetFPS(step.frames_per_second);

    var phase: f32 = step.new_game_phase;
    var g = freshGame(phase, area);
    defer g.deinit();
    const new_run_name = world.boundedName(if (map_path) |path| maps.nameOf(path) orelse "" else starting orelse "");
    var active_name = new_run_name;
    var active_slot: ?save_slots.Slot = null;
    var play_time_ns: u64 = 0;
    var save_notice: ?SaveNotice = null;
    var driver = Driver{};
    var travel = @import("cave_travel.zig").Travel{};
    defer travel.deinit();
    var pad = controls.Controls{};
    defer pad.stop();
    var ui = menu.State{ .looks = looks, .slots = save_slots.scan(&maps) };
    var frozen: ?FrozenFrame = null;
    var warp: ?warp_view.Warp = null;
    defer if (warp) |*w| w.deinit();
    var coordinate_alpha: f32 = 0;
    var session = EditorSession{ .editor = editor.Editor.init(maps.root) };
    defer session.deinit();
    if (repair_start) {
        ui.screen = .map;
        try session.enter(&map, active_name.constSlice(), &renderer, ui.looks, area, false);
        try session.view.frame(&session.editor, &renderer, session.draft, 0, area);
        session.editor.say("Move the hero start to open ground", .{});
    }
    defer frame_watch.stop();
    var was_focused = rl.isWindowFocused();
    while (true) {
        if (rl.windowShouldClose()) {
            if (ui.screen != .map or try session.requestQuit(ui.looks)) break;
        }
        const root_name = active_name.constSlice();
        const display_name = displayName(root_name, map_path);
        const watch_enabled = ui.debug_options.contains(.watch);
        if (watch_enabled != frame_watch.on) {
            if (watch_enabled) frame_watch.start(store.root, travel.name(display_name)) catch |err| {
                std.log.warn("frame watch could not start ({s})", .{@errorName(err)});
                ui.debug_options.remove(.watch);
            } else frame_watch.stop();
        } else frame_watch.beginFrame();
        if (rl.isKeyPressed(frame_watch.mark_key)) frame_watch.mark();
        if (rl.isWindowResized()) frame_watch.count(.resized, 1);
        const focused = rl.isWindowFocused();
        if (!focused) frame_watch.count(.unfocused, 1);
        if (ui.screen == .map) frame_watch.count(.editor, 1);
        const toggle_fullscreen = focused and rl.isKeyPressed(controls.bindings.confirm.key) and controls.altDown();
        if (toggle_fullscreen) rl.toggleBorderlessWindowed();
        const elapsed = rl.getFrameTime();
        if (was_focused and focused and ui.screen == .playing and !g.tutorialPauses() and active_slot != null and elapsed > 0) {
            play_time_ns +|= @intFromFloat(@as(f64, elapsed) * std.time.ns_per_s);
        }
        const dt = std.math.clamp(elapsed, 0, step.max_frame_dt);
        const notice_dt = @max(0, elapsed);
        if (save_notice) |*notice| {
            notice.age += notice_dt;
            if (notice.age >= SaveNotice.duration) save_notice = null;
        }
        const playtesting = ui.screen == .map and session.playtest != null;
        if (was_focused and !focused and ui.screen == .map and !playtesting) {
            try session.cancelInteraction();
            try session.view.frame(&session.editor, &renderer, session.draft, dt, area);
        }
        was_focused = focused;
        const pad_game = if (playtesting) &session.playtest.? else &g;
        pad_game.advanceNotices(notice_dt);
        const size = render_target.windowPixels();
        var frame = pad.read(dt, pad_game, cameraFor(pad_game), &ui.filter, size, (ui.screen == .playing or playtesting) and focused, ui.screen == .map and !playtesting);
        if (toggle_fullscreen) frame.menu.confirm = false;
        if (ui.screen == .map and !toggle_fullscreen and focused and try session.update(&renderer, &store, &ui.looks, &viewer, size, dt, frame, &ui.filter, area)) {
            try returnToTitle(&renderer, &map, &ui, &travel, &g, &phase, &active_slot, &save_notice, area);
            frame.menu = .{};
        }
        if (session.quit) break;
        if (ui.screen == .map) {
            if (focused and session.playtest != null and session.panel.prompt == null) {
                const game = &session.playtest.?;
                pad.rumble(game.motor_low, game.motor_high);
            } else {
                session.driver = .{};
                pad.stop();
            }
        } else if (focused and (travel.step(&g, dt, phase, &map, root_name, maps, &renderer, area) or
            (ui.screen == .playing and play_view.advanceModal(&g, travel.map(&map), frame, size, dt, !toggle_fullscreen, true, area))))
        {
            driver.pause(&g);
            pad.stop();
        } else if (focused) {
            const previous = ui.screen;
            if (ui.screen == .warp) {
                if (warp == null) warp = warp_view.Warp.open(travel.name(root_name), travel.map(&map), area.groundMap(), .{ g.pos.x, g.pos.z }, maps, pad.using_pad) catch |err| none: {
                    std.log.warn("warp map could not open ({s})", .{@errorName(err)});
                    ui.screen = .debug;
                    break :none null;
                };
                if (warp) |*w| if (w.update(frame, size, dt)) |action| {
                    switch (action) {
                        .back => ui.screen = .debug,
                        .warp => |target| {
                            travel.warp(&g, target.map, target.crystal, phase, &map, root_name, maps, &renderer, area) catch |err| {
                                std.log.warn("warp failed ({s})", .{@errorName(err)});
                            };
                            ui.screen = .playing;
                        },
                    }
                    w.deinit();
                    warp = null;
                };
            } else if (ui.screen == .character) {
                const before = g.character();
                ui.updateCharacter(&g, frame.menu, frame.pointer, size, dt);
                if (active_slot) |slot| {
                    if (g.atCrystal() and !std.meta.eql(before, g.character())) {
                        save_notice = saveCheckpoint(slot, &g, &map, root_name, phase, &travel, &ui, area, play_time_ns / std.time.ns_per_s);
                    }
                }
            } else {
                if (ui.update(frame.menu, pad.using_pad, frame.pointer, size, dt)) break;
                if (previous == .playing) ui.openProgression(&g, frame.menu);
                if (ui.to_title) {
                    ui.to_title = false;
                    try returnToTitle(&renderer, &map, &ui, &travel, &g, &phase, &active_slot, &save_notice, area);
                }
            }
            if (ui.advance_clock) {
                ui.advance_clock = false;
                phase = step.passTime(phase, 0, true);
                step.prime(&g, phase, area);
            }
            if (ui.screen == .map) {
                try session.enter(&map, root_name, &renderer, ui.looks, area, travel.current != null);
                try session.view.frame(&session.editor, &renderer, session.draft, 0, area);
            }
            if (ui.launch) |launch| attempt: {
                ui.launch = null;
                var checkpoint: ?save_slots.Checkpoint = if (launch.mode == .continue_game) save_slots.load(launch.slot) catch |err| {
                    std.log.warn("Cannot load slot ({s})", .{@errorName(err)});
                    ui.slot_error = "Could not read this save.";
                    break :attempt;
                } else null;
                defer if (checkpoint) |*saved| saved.deinit();
                const next = loadRun(maps, map_path, new_run_name.constSlice(), if (checkpoint) |*saved| saved else null, &renderer, area, ui.looks) catch |err| {
                    std.log.warn("Cannot start game ({s})", .{@errorName(err)});
                    ui.slot_error = "Could not load the map or spawn point.";
                    break :attempt;
                };
                travel.deinit();
                map.deinit();
                map = next;
                if (checkpoint) |*saved| {
                    active_name = saved.map;
                    phase = saved.phase;
                    saved.restore(&g, &map, &travel, area);
                } else {
                    active_name = new_run_name;
                    phase = step.new_game_phase;
                    step.beginNewGame(&g, &map, new_run_name.constSlice(), phase, area);
                }
                active_slot = launch.slot;
                play_time_ns = (if (checkpoint) |*saved| saved.play_seconds orelse 0 else 0) *| std.time.ns_per_s;
                save_notice = null;
                ui.screen = .playing;
            }
            if (ui.screen == .playing and previous == .playing) {
                if (frame.restart and g.state == .dead) {
                    travel.rise(&g, phase, &map, &renderer, area);
                    driver = .{};
                    pad.stop();
                }
                const renewed = if (g.resting) |rest| rest.renewed else false;
                travel.run(&driver, &g, &phase, dt, frame.input, frame.advance, &map, area);
                if (!renewed and g.resting != null and g.resting.?.renewed) {
                    if (active_slot) |slot| {
                        save_notice = saveCheckpoint(slot, &g, &map, active_name.constSlice(), phase, &travel, &ui, area, play_time_ns / std.time.ns_per_s);
                    }
                }
                pad.rumble(g.motor_low, g.motor_high);
            } else {
                driver = .{};
                pad.stop();
                if (ui.screen == .title) g.time += dt;
            }
        } else {
            driver = .{};
            ui.cancelInteraction();
            if (warp) |*w| w.cancelInteraction();
            pad.stop();
        }
        frame_watch.lap(.update);
        rl.beginDrawing();
        defer rl.endDrawing();
        const fade_step = dt / hud.ui_fade;
        coordinate_alpha = calc.approach(coordinate_alpha, if (ui.debug_options.contains(.coordinates)) 1 else 0, fade_step, fade_step);
        if (ui.screen == .map) {
            try session.draw(&renderer, &viewer, font, &ui.filter, pad.using_pad, ui.debug_options.contains(.performance), area);
            if (coordinate_alpha > 0) {
                if (session.playtest) |*play| {
                    if (session.character == null) {
                        const name = session.editor.name.constSlice();
                        _ = debug_view.draw(font, .playtest, session.travel.name(name), session.travel.map(&session.editor.map).placements.items, play.pos, cameraFor(play), &ui.filter, area.groundMap(), rl.getMousePosition(), coordinate_alpha);
                    }
                } else if (!session.look.isolated and !session.script.open) {
                    debug_view.drawEditor(font, &session.editor, session.view.filter(&ui.filter), rl.getMousePosition(), coordinate_alpha);
                }
            }
            if (session.playtest != null) {
                session.travel.draw(font);
                session.panel.drawModal(&session.editor, font);
            }
            frame_watch.lap(.overlay);
            frozen = null;
            continue;
        }
        if (ui.screen == .warp) {
            rl.clearBackground(.black);
            if (warp) |*w| w.draw(font, pad.using_pad);
            frozen = null;
            frame_watch.lap(.overlay);
            continue;
        }
        const next = FrozenFrame.forMenu(&ui, size, .{ rl.getRenderWidth(), rl.getRenderHeight() }, pad.using_pad, phase);
        const mode: SceneDraw = if (next == null) .live else if (std.meta.eql(next, frozen)) .reuse else .freeze;
        const retained = try draw(&renderer, font, &g, phase, pad.using_pad, &ui, @floatCast(rl.getTime()), mode, area);
        frozen = if (retained) next else null;
        if (coordinate_alpha > 0 and (ui.screen == .playing or ui.screen == .paused or (ui.screen == .debug and ui.debug_from == .paused))) {
            _ = debug_view.draw(font, .play, travel.name(displayName(active_name.constSlice(), map_path)), travel.map(&map).placements.items, g.pos, cameraFor(&g), &ui.filter, area.groundMap(), rl.getMousePosition(), coordinate_alpha);
        }
        if (ui.screen == .playing) {
            const active_map = travel.map(&map);
            try dialogue.drawPlay(&g, active_map, &viewer, ui.looks, font, pad.using_pad, &renderer.menu_title);
            travel.draw(font);
        } else if (ui.screen == .paused) {
            if (g.script.title) |title| try hud.drawAreaTitle(font, title, &renderer.menu_title, menu.pause_panel_right);
        }
        if (ui.screen == .playing or ui.screen == .character) {
            if (save_notice) |notice| notice.draw(font);
        }
        frame_watch.lap(.overlay);
    }
}

fn returnToTitle(renderer: *lighting.Renderer, map: *const world.World, ui: *menu.State, travel: *@import("cave_travel.zig").Travel, g: *@import("game.zig").Game, phase: *f32, active_slot: *?save_slots.Slot, save_notice: *?SaveNotice, area: *arena.Arena) !void {
    renderer.scene = null;
    try renderer.loadMapWithRecipes(map, ui.looks.generators, area);
    ui.screen = .title;
    ui.selected = .start;
    travel.deinit();
    active_slot.* = null;
    save_notice.* = null;
    phase.* = step.new_game_phase;
    step.restart(g, phase.*, area);
}

fn displayName(root_name: []const u8, map_path: ?[]const u8) []const u8 {
    return if (root_name.len == 0 and map_path != null) std.fs.path.stem(map_path.?) else root_name;
}

fn saveCheckpoint(slot: save_slots.Slot, g: *const @import("game.zig").Game, root: *const world.World, root_name: []const u8, phase: f32, travel: *const @import("cave_travel.zig").Travel, ui: *menu.State, area: *const arena.Arena, play_seconds: u64) SaveNotice {
    const result: anyerror!save_slots.Summary = attempt: {
        var state = save_slots.Checkpoint.capture(g, travel.map(root), root_name, phase, travel, area) catch |err| break :attempt err;
        defer state.deinit();
        state.play_seconds = play_seconds;
        save_slots.save(slot, &state) catch |err| break :attempt err;
        break :attempt state.summary(null);
    };
    const summary = result catch |err| {
        std.log.warn("Cannot save checkpoint ({s})", .{@errorName(err)});
        return .{ .slot = slot, .failed = true };
    };
    ui.slots[@intFromEnum(slot)] = .{ .ready = summary };
    return .{ .slot = slot };
}

test {
    _ = @import("areas.zig");
    _ = @import("script.zig");
    _ = @import("editor_script.zig");
    _ = @import("art.zig");
    _ = @import("progression.zig");
    _ = @import("save_slots.zig");
    _ = @import("character_view.zig");
    _ = @import("ground_art.zig");
    _ = @import("bird.zig");
    _ = @import("firefly.zig");
    _ = @import("rat.zig");
    _ = @import("fish.zig");
    _ = @import("calc.zig");
    _ = @import("scenery.zig");
    _ = @import("bloat.zig");
    _ = @import("chest.zig");
    _ = @import("bridge.zig");
    _ = @import("cave.zig");
    _ = @import("cave_travel.zig");
    _ = @import("crystal.zig");
    _ = @import("fx.zig");
    _ = @import("generation.zig");
    _ = @import("grove.zig");
    _ = @import("hero.zig");
    _ = @import("hero_motion.zig");
    _ = @import("hero_view.zig");
    _ = @import("masonry.zig");
    _ = @import("melee.zig");
    _ = @import("paper.zig");
    _ = @import("pib.zig");
    _ = @import("golem.zig");
    _ = @import("spine_spitter.zig");
    _ = @import("twinned_centipede.zig");
    _ = @import("slime.zig");
    _ = @import("trunks.zig");
    _ = @import("vision.zig");
    _ = @import("wardrobe.zig");
    _ = @import("looks_store.zig");
    _ = @import("weather.zig");
    _ = @import("weather_fog.zig");
    _ = @import("arena.zig");
    _ = @import("arena_navigation.zig");
    _ = @import("arena_sight.zig");
    _ = @import("world.zig");
    _ = @import("terrain.zig");
    _ = @import("jitter.zig");
    _ = @import("editor.zig");
    _ = @import("editor_tool.zig");
    _ = @import("pick.zig");
    _ = @import("editor_look.zig");
    _ = @import("editor_view.zig");
    _ = @import("editor_panel.zig");
    _ = @import("game.zig");
    _ = @import("projectile.zig");
    _ = @import("controls.zig");
    _ = @import("driver.zig");
    _ = @import("play_view.zig");
    _ = @import("editor_session.zig");
    _ = @import("lighting.zig");
    _ = @import("menu.zig");
    _ = warp_view;
    _ = @import("retro.zig");
    _ = @import("render_target.zig");
    _ = @import("hud.zig");
    _ = @import("workers.zig");
    _ = @import("frame_watch.zig");
    _ = @import("bench.zig");
    _ = @import("canvas.zig");
    _ = @import("arena_buckets.zig");
    _ = dialogue;
}
