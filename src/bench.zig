const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const frame_watch = @import("frame_watch.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const lighting = @import("lighting.zig");
const shot_scene = @import("shot_scene.zig");
const hero_action = @import("hero_action.zig");
const Viewer = @import("hero_view.zig").Viewer;
const vision = @import("vision.zig");
const world = @import("world.zig");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const Looks = @import("wardrobe.zig").Looks;
const EditorSession = @import("editor_session.zig").Session;
const driver = @import("driver.zig");
const calc = @import("calc.zig");
const foe_model = @import("foe.zig");
const sim_time = @import("sim_time.zig");
const foe_kind = @import("foe_kind.zig");
const hero_motion = @import("hero_motion.zig");
const large_worlds = @import("large_worlds.zig");
const terrain_grid = @import("terrain_grid.zig");
const UploadBudget = @import("chunk_stream.zig").Budget;

const V = rl.Vector3;
const v = V.init;
const Driver = driver.Driver;
const frame_dt = driver.frame_dt;
const play_view = @import("play_view.zig");
const draw = play_view.draw;
const playing = play_view.playing;
const fixtureSpot = shot_scene.fixtureSpot;
const grove_spot = shot_scene.grove_spot;
// A fixed, fully ramped downpour, so a showery map's rain costs the same every run.
const full_shower = @import("weather.zig").Weather{ .phase = .moderate, .age = 10, .duration = 100, .seed = shot_scene.weather_seed };
const full_fog = @import("weather.zig").Weather{ .phase = .fog, .age = 10, .duration = 100, .seed = shot_scene.weather_seed, .amount = @import("weather_plan.zig").Strength.light.amount() };

extern var glad_glFinish: *const fn () callconv(@import("render_target.zig").gl_callconv) void;

fn benchDrawTime(timer: *std.time.Timer) u64 {
    rl.gl.rlDrawRenderBatchActive();
    glad_glFinish();
    return timer.read();
}

pub fn run(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena, chosen: ?[]const u8) !void {
    var over = try runMap(renderer, font, looks, area, chosen orelse map_bundle.fixture_map, chosen == null);
    if (chosen == null) {
        over = (try benchEditor(renderer, viewer, font, looks, area)) or over;
        over = (try benchSculpt(renderer, viewer, font, looks, area)) or over;
        if (map_bundle.startingName()) |name| {
            var map = try map_bundle.loadBundled(name);
            defer map.deinit();
            try renderer.loadMapWithRecipes(&map, looks.generators, area);
            over = (try runMap(renderer, font, looks, area, name, false)) or over;
            over = (try benchStraightRun(renderer, font, looks, area, &map)) or over;
        }
    }
    if (over) return error.OverFrameBudget;
}

fn runMap(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena, name: []const u8, on_fixture: bool) !bool {
    std.debug.print("{s}\n", .{name});
    var over = false;
    const Scenario = struct { name: []const u8, phase: f32, walk: bool, start: ?V, crowd: bool = false, hunted: bool = false, trailed: bool = false };
    const start_at = area.playtestStart(area.heroStart());
    const crowd_spot = if (on_fixture) try fixtureSpot(shot_scene.crowd_spot, area) else start_at;
    const grove = if (on_fixture) try fixtureSpot(grove_spot, area) else start_at;
    const far_field = area.playtestStart(v(area.halfX() * 0.75, 0, area.halfZ() * 0.75));
    const scenarios = [_]Scenario{
        .{ .name = "day, circling a golem", .phase = vision.early_afternoon, .walk = true, .start = besideSpawn(area, .golem) },
        .{ .name = "day, slimes giving chase", .phase = vision.early_afternoon, .walk = true, .start = besideSpawn(area, .slime), .hunted = true },
        .{ .name = "day, passing a spine spitter", .phase = vision.early_afternoon, .walk = true, .start = besideSpawn(area, .spine_spitter) },
        .{ .name = "day, dodging a twinned centipede", .phase = vision.early_afternoon, .walk = true, .start = besideSpawn(area, .twinned_centipede) },
        .{ .name = "night, pibs closing in", .phase = vision.midnight, .walk = false, .start = crowd_spot, .crowd = true },
        .{ .name = "day, standing", .phase = vision.early_afternoon, .walk = false, .start = start_at },
        .{ .name = "day, walking in the grove", .phase = vision.early_afternoon, .walk = true, .start = grove },
        .{ .name = "dusk, standing", .phase = vision.dusk, .walk = false, .start = start_at },
        .{ .name = "night, walking", .phase = vision.midnight, .walk = true, .start = grove },
        .{ .name = "day, hunted far afield", .phase = vision.early_afternoon, .walk = true, .start = far_field, .hunted = true },
        .{ .name = "night, hunted far afield", .phase = vision.midnight, .walk = true, .start = far_field, .hunted = true },
        .{ .name = "day, fleeing every foe", .phase = vision.early_afternoon, .walk = true, .start = start_at, .trailed = true },
    };
    const ui = playing(looks);
    var measured = false;
    for (scenarios) |s| {
        const start = s.start orelse {
            std.debug.print(label ++ " skipped (no open start)\n", .{s.name});
            continue;
        };
        var g = benchmarkGame(start, area);
        defer g.deinit();
        driver.prime(&g, s.phase, area);
        if (s.crowd and !startCrowd(&g, area)) {
            std.debug.print(label ++ " skipped (no pibs in pursuit)\n", .{s.name});
            continue;
        }
        if (s.hunted or s.trailed) {
            var chasing = false;
            for (g.foes) |*f| if (f.hp > 0) {
                f.state = .chase;
                chasing = true;
            };
            if (!chasing) {
                std.debug.print(label ++ " skipped (no active foes)\n", .{s.name});
                continue;
            }
        }
        if (s.trailed) {
            var k: f32 = 0;
            for (g.foes) |*f| if (f.hp > 0) {
                const angle = k * calc.golden_angle;
                const pos = area.grounded(v(start.x + trail_ring * @cos(angle), 0, start.z + trail_ring * @sin(angle)));
                if (area.fitsAt(pos, f.tune().girth)) placePursuer(f, pos, area);
                k += 1;
            };
        }
        measured = true;
        var stepper = Driver{};
        var phase = s.phase;
        var sim_cost = Tally{};
        var draw_time = Tally{};
        var frame_time = Tally{};
        for (0..bench_frames + bench_warmup) |i| {
            const angle = @as(f32, @floatFromInt(i)) * 0.012;
            const input = hero_action.Input{ .move = if (s.walk) v(@cos(angle), 0, @sin(angle)) else calc.zero, .run = s.trailed };
            g.traveler.hp = g.traveler.stats.maxHp();
            g.traveler.stamina = g.traveler.stats.maxStamina();
            var timer = try std.time.Timer.start();
            stepper.run(&g, &phase, frame_dt, input, false, null, area);
            const sim_lap = timer.lap();
            rl.beginDrawing();
            defer rl.endDrawing();
            _ = try draw(renderer, font, &g, phase, false, &ui, g.time, .live, area);
            const draw_lap = benchDrawTime(&timer);
            sim_cost.add(i, sim_lap);
            draw_time.add(i, draw_lap);
            frame_time.add(i, sim_lap + draw_lap);
        }
        const late = overBudget(frame_time.mean());
        over = over or late;
        std.debug.print(label ++ " sim {d:>6.3} ms   draw {d:>6.3} ms   worst {d:>6.3} ms{s}\n", .{ s.name, sim_cost.mean(), draw_time.mean(), frame_watch.nanosToMs(frame_time.worst), budgetNote(late) });
    }
    if (!measured) return error.NoBenchmarkScenarios;
    return over;
}

fn benchmarkGame(start: V, area: *arena.Arena) sim.Game {
    var g = sim.Game.with(.{ .pos = start }, area);
    g.traveler.tips.skipPausing();
    g.weather = switch (area.climate()) {
        .showers => full_shower,
        .light_fog => full_fog,
        .clear, .cave => .clearSkies(shot_scene.weather_seed),
    };
    return g;
}

fn startCrowd(g: *sim.Game, area: *arena.Arena) bool {
    var x = g.pos.x - 2;
    var chasing = false;
    for (g.foes) |*f| {
        if (f.hp == 0 or f.kind != .pib) continue;
        const pos = area.grounded(v(x, 0, g.pos.z - 2.5));
        x += 2;
        if (!area.fitsAt(pos, f.tune().girth)) continue;
        placePursuer(f, pos, area);
        if (@import("foe_ai.zig").acquireTarget(f, g.pos, calc.distXZ(pos, g.pos), .{}, area)) chasing = true;
    }
    return chasing;
}

test "a benchmark crowd requires a pib in pursuit" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = benchmarkGame(calc.zero, area);
    defer g.deinit();
    try std.testing.expect(!startCrowd(&g, area));
    g.foes[0] = .spawn(.pib, v(20, 0, 0));
    try std.testing.expect(startCrowd(&g, area));
    try std.testing.expect(g.foes[0].state == .chase);
    try std.testing.expectEqual(g.foes[0].pos, g.foes[0].home);
}

fn placePursuer(foe: *foe_model.Foe, pos: V, area: *const arena.Arena) void {
    foe.pos = pos.add(v(0, foe.pos.y - foe.home.y, 0));
    foe.home = pos;
    foe.initMotion(area);
}

test "relocating a centipede for the benchmark moves its settled body" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .twinned_centipede, .x = -5, .z = 0 });
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = benchmarkGame(calc.zero, area);
    defer g.deinit();
    const foe = &g.foes[0];
    const pos = v(5, 0, 0);
    placePursuer(foe, pos, area);
    foe.centipede_motion.?.settle(foe, area);
    try std.testing.expectEqual(pos, foe.pos);
}

test "a benchmark keeps simulating after the first hit" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = benchmarkGame(calc.zero, area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = .spawn(.pib, v(0, 0, -0.9));
    var stepper = Driver{};
    var phase = vision.noon;
    const hp = g.traveler.hp;
    for (0..sim_time.ticksOf(1)) |_| {
        if (g.traveler.hp < hp) break;
        stepper.run(&g, &phase, sim_time.tick, .{}, false, null, area);
    }
    try std.testing.expect(g.traveler.hp < hp);
    const struck = g.time;
    stepper.run(&g, &phase, sim_time.tick, .{}, false, null, area);
    try std.testing.expect(g.time > struck and !g.tutorialPauses());
}

const StraightRun = struct {
    west: f32,
    east: f32,

    const stride = hero_motion.sprint_speed * frame_dt;

    fn across(area: *const arena.Arena) StraightRun {
        const edge = area.halfX() - arena.actor_radius;
        return .{ .west = -edge, .east = edge };
    }

    fn frames(r: StraightRun) usize {
        return @intFromFloat(@ceil((r.east - r.west) / stride));
    }

    fn at(r: StraightRun, frame: usize, area: *const arena.Arena) V {
        return area.grounded(v(@min(r.west + @as(f32, @floatFromInt(frame)) * stride, r.east), 0, 0));
    }
};

fn benchStraightRun(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena, source: *const world.World) !bool {
    var map = try large_worlds.surround(source, terrain_grid.max_floor, .filled);
    defer map.deinit();
    try renderer.loadMapWithRecipes(&map, looks.generators, area);
    const run_line = StraightRun.across(area);
    const east = v(1, 0, 0);
    var g = benchmarkGame(run_line.at(0, area), area);
    defer g.deinit();
    var phase: f32 = vision.early_afternoon;
    driver.prime(&g, phase, area);
    const ui = playing(looks);
    var stepper = Driver{};
    var frame_time = Tally{};
    var late_before: usize = 0;
    var uploaded_before: usize = 0;
    var most_uploaded: usize = 0;
    for (0..bench_warmup + run_line.frames()) |i| {
        if (i == bench_warmup) {
            late_before = renderer.lateChunks();
            uploaded_before = UploadBudget.granted;
        }
        g.standAt(run_line.at(i -| bench_warmup, area), east, false);
        g.traveler.hp = g.traveler.stats.maxHp();
        g.traveler.stamina = g.traveler.stats.maxStamina();
        const uploaded = UploadBudget.granted;
        var timer = try std.time.Timer.start();
        stepper.run(&g, &phase, frame_dt, .{ .move = if (i < bench_warmup) calc.zero else east, .run = true }, false, null, area);
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, phase, false, &ui, g.time, .live, area);
        frame_time.add(i, benchDrawTime(&timer));
        if (i >= bench_warmup) most_uploaded = @max(most_uploaded, UploadBudget.granted - uploaded);
    }
    const late_chunks = renderer.lateChunks() - late_before;
    const over = frame_time.over > 0 or late_chunks > 0;
    std.debug.print(label ++ " frame {d:>6.3} ms   worst {d:>6.3} ms   over budget {d} of {d}   late chunks {d}   uploaded {d:.1} MB, {d:.2} MB at most in a frame{s}\n", .{
        "day, sprinting edge to edge",
        frame_time.mean(),
        frame_watch.nanosToMs(frame_time.worst),
        frame_time.over,
        frame_time.samples,
        late_chunks,
        megabytes(UploadBudget.granted - uploaded_before),
        megabytes(most_uploaded),
        budgetNote(over),
    });
    return over;
}

fn megabytes(bytes: usize) f64 {
    return @as(f64, @floatFromInt(bytes)) / (1024 * 1024);
}

test "a benchmark's straight run crosses the whole floor at sprinting pace" {
    var map = world.World{ .floor_w = 96, .floor_d = 48 };
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const line = StraightRun.across(area);
    for ([_]usize{ 0, line.frames() }) |i| try std.testing.expectApproxEqAbs(area.halfX() - arena.actor_radius, @abs(line.at(i, area).x), 0.001);
    for (1..line.frames()) |i| {
        try std.testing.expectApproxEqAbs(hero_motion.sprint_speed * frame_dt, line.at(i, area).x - line.at(i - 1, area).x, 0.001);
    }
}

fn besideSpawn(area: *arena.Arena, kind: foe_kind.Kind) ?V {
    const offsets = [_]V{ v(spawn_gap, 0, 0), v(-spawn_gap, 0, 0), v(0, 0, spawn_gap), v(0, 0, -spawn_gap) };
    for (area.spawns()) |spawn| {
        if (spawn.kind != kind or spawn.time != .always) continue;
        for (offsets) |offset| {
            if (area.playtestStart(spawn.pos.add(offset))) |start| return start;
        }
    }
    return null;
}

test "a close benchmark starts beside a present foe, skipping timed spawns" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .golem, .x = -8, .z = 0, .spawn_time = .night });
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&map);
    try std.testing.expect(besideSpawn(area, .golem) == null);
    _ = try map.add(.{ .kind = .golem, .x = 8, .z = 0 });
    try area.loadEditor(&map);
    try std.testing.expectEqual(v(8 + spawn_gap, 0, 0), besideSpawn(area, .golem).?);
}

test "a benchmark spawn with a flooded east approach uses open ground to the west" {
    var map = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer map.deinit();
    const spawn = v(-6.5, 0, -7);
    _ = try map.add(.{ .kind = .spine_spitter, .x = spawn.x, .z = spawn.z });
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&map);
    try std.testing.expect(area.playtestStart(spawn.add(v(spawn_gap, 0, 0))) == null);
    try std.testing.expectEqual(spawn.add(v(-spawn_gap, 0, 0)), besideSpawn(area, .spine_spitter).?);
}

const bench_frames = 360;
const trail_ring = 8;
const spawn_gap = 3;
const bench_warmup = 30;
const label = "{s:<28}";

const Tally = struct {
    total: u64 = 0,
    worst: u64 = 0,
    over: usize = 0,
    samples: usize = 0,

    fn add(t: *Tally, frame: usize, ns: u64) void {
        if (frame < bench_warmup) return;
        t.total += ns;
        t.worst = @max(t.worst, ns);
        t.over += @intFromBool(overBudget(frame_watch.nanosToMs(ns)));
        t.samples += 1;
    }

    fn mean(t: Tally) f64 {
        return frame_watch.nanosToMs(t.total) / @as(f64, @floatFromInt(@max(1, t.samples)));
    }
};

fn benchEditor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !bool {
    defer shot_scene.reloadFixture(renderer, area);
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    const tree = try session.openFixture(renderer, looks, .tree, area);
    const e = &session.editor;
    try e.beginGesture();
    const Drag = struct {
        e: *editor.Editor,
        tree: placement.Placement,
        fn to(at: [2]f32, p: *placement.Placement) void {
            p.x = at[0];
            p.z = at[1];
            p.yaw += 2;
        }
        fn step(d: @This(), _: usize, t: f32) void {
            d.e.editSelection([2]f32{ d.tree.x + 2 * @sin(t), d.tree.z + 2 * @cos(t) }, to);
        }
    };
    const frame_time = try timeFixture(&session, renderer, viewer, font, area, Drag{ .e = e, .tree = tree });
    try e.endGesture();
    var timer = try std.time.Timer.start();
    try session.view.flush(e, renderer, looks.generators, area);
    const bake_ms = frame_watch.nanosToMs(timer.read());
    const late = overBudget(frame_time.mean());
    std.debug.print(label ++ " frame {d:>6.3} ms   worst {d:>6.3} ms   bake {d:>7.3} ms   bakes {d}   live left {d}{s}\n", .{
        "editor, dragging a tree",
        frame_time.mean(),
        frame_watch.nanosToMs(frame_time.worst),
        bake_ms,
        session.view.bakes,
        session.view.live.count(),
        budgetNote(late),
    });
    return late;
}

fn timeFixture(session: *EditorSession, renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, area: *arena.Arena, edit: anytype) !Tally {
    var frame_time = Tally{};
    for (0..bench_frames + bench_warmup) |i| {
        var timer = try std.time.Timer.start();
        edit.step(i, @as(f32, @floatFromInt(i)) * frame_dt);
        rl.beginDrawing();
        defer rl.endDrawing();
        try session.drawFixture(renderer, viewer, font, area);
        frame_time.add(i, benchDrawTime(&timer));
    }
    return frame_time;
}

fn overBudget(mean_ms: f64) bool {
    return mean_ms > frame_watch.budgetMs();
}

fn budgetNote(late: bool) []const u8 {
    return if (late) "   OVER FRAME BUDGET" else "";
}

fn benchSculpt(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !bool {
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    const tree = try session.openFixture(renderer, looks, .tree, area);
    const e = &session.editor;
    e.deselect();
    try e.beginStroke();
    const Sculpt = struct {
        e: *editor.Editor,
        tree: placement.Placement,
        fn step(s: @This(), i: usize, t: f32) void {
            s.e.brush.level = if (i % 2 == 0) 1 else 2;
            s.e.paint(s.tree.x + 3 * @sin(t), s.tree.z + 3 * @cos(t), false);
        }
    };
    const frame_time = try timeFixture(&session, renderer, viewer, font, area, Sculpt{ .e = e, .tree = tree });
    try e.endStroke();
    const late = overBudget(frame_time.mean());
    std.debug.print(label ++ " frame {d:>6.3} ms   worst {d:>6.3} ms{s}\n", .{ "editor, sculpting", frame_time.mean(), frame_watch.nanosToMs(frame_time.worst), budgetNote(late) });
    return late;
}
