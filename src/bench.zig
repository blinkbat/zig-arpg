const std = @import("std");
const frame_watch = @import("frame_watch.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const lighting = @import("lighting.zig");
const Viewer = @import("hero_view.zig").Viewer;
const vision = @import("vision.zig");
const world = @import("world.zig");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const Looks = @import("wardrobe.zig").Looks;
const EditorSession = @import("editor_session.zig").Session;
const driver = @import("driver.zig");
const Driver = driver.Driver;
const frame_dt = driver.frame_dt;
const play_view = @import("play_view.zig");
const draw = play_view.draw;
const playing = play_view.playing;
const shot = @import("shot.zig");
const fixtureSpot = shot.fixtureSpot;
const grove_spot = shot.grove_spot;
// A fixed, fully ramped downpour, so a showery map's rain costs the same every run.
const full_shower = @import("weather.zig").Weather{ .phase = .moderate, .age = 10, .duration = 100, .seed = shot.weather_seed };

extern var glad_glFinish: *const fn () callconv(@import("render_target.zig").gl_callconv) void;

fn finishBenchDraw() void {
    rl.gl.rlDrawRenderBatchActive();
    glad_glFinish();
}

// Frame-cost measurement only: scripted inputs exercise each rendering path, not play quality.
pub fn run(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena, chosen: ?[]const u8) !void {
    var over = try runMap(renderer, font, looks, area, chosen orelse world.fixture_map, chosen == null);
    if (chosen == null) {
        over = (try benchEditor(renderer, viewer, font, looks, area)) or over;
        over = (try benchSculpt(renderer, viewer, font, looks, area)) or over;
        if (world.startingName()) |name| {
            var map = try world.loadBundled(name);
            defer map.deinit();
            try area.load(&map);
            area.applyTrunks(looks.generators);
            var shipped = try lighting.Renderer.init(looks.generators, &map, area);
            defer shipped.deinit();
            over = (try runMap(&shipped, font, looks, area, name, false)) or over;
        }
    }
    if (over) return error.OverFrameBudget;
}

fn runMap(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena, name: []const u8, on_fixture: bool) !bool {
    std.debug.print("{s}\n", .{name});
    var over = false;
    const Scenario = struct { name: []const u8, phase: f32, walk: bool, start: ?sim.V, crowd: bool = false, hunted: bool = false, trailed: bool = false };
    const crowd_spot = if (on_fixture) try fixtureSpot(shot.crowd_spot, area) else area.heroStart();
    const grove = if (on_fixture) try fixtureSpot(grove_spot, area) else area.heroStart();
    const floor = area.loaded_layout.floor;
    const far_field = area.grounded(sim.v(floor.hx * 0.75, 0, floor.hz * 0.75));
    const scenarios = [_]Scenario{
        .{ .name = "day, circling the first golem", .phase = vision.early_afternoon, .walk = true, .start = besideSpawn(area, .golem) },
        .{ .name = "day, slimes giving chase", .phase = vision.early_afternoon, .walk = true, .start = besideSpawn(area, .slime), .hunted = true },
        .{ .name = "day, passing a spine spitter", .phase = vision.early_afternoon, .walk = true, .start = besideSpawn(area, .spine_spitter) },
        .{ .name = "night, pibs closing in", .phase = vision.midnight, .walk = false, .start = crowd_spot, .crowd = true },
        .{ .name = "day, standing", .phase = vision.early_afternoon, .walk = false, .start = area.heroStart() },
        .{ .name = "day, walking in the grove", .phase = vision.early_afternoon, .walk = true, .start = grove },
        .{ .name = "dusk, standing", .phase = vision.dusk, .walk = false, .start = area.heroStart() },
        .{ .name = "night, walking", .phase = vision.midnight, .walk = true, .start = grove },
        .{ .name = "day, hunted far afield", .phase = vision.early_afternoon, .walk = true, .start = far_field, .hunted = true },
        .{ .name = "night, hunted far afield", .phase = vision.midnight, .walk = true, .start = far_field, .hunted = true },
        .{ .name = "day, fleeing every foe", .phase = vision.early_afternoon, .walk = true, .start = area.heroStart(), .trailed = true },
    };
    const ui = playing(looks);
    for (scenarios) |s| {
        const start = s.start orelse {
            std.debug.print("{s:<28} skipped (no spawn)\n", .{s.name});
            continue;
        };
        var g = sim.Game.with(.{ .pos = start }, area);
        if (area.hasShowers()) g.weather = full_shower;
        if (s.crowd) {
            var k: f32 = 0;
            for (&g.foes) |*f| if (f.kind == .pib) {
                f.pos = sim.v(start.x - 2 + 2 * k, 0, start.z - 2.5);
                k += 1;
            };
        }
        if (s.hunted or s.trailed) for (&g.foes) |*f| if (f.hp > 0) {
            f.state = .chase;
        };
        if (s.trailed) {
            var k: f32 = 0;
            for (&g.foes) |*f| if (f.hp > 0) {
                const angle = k * 2.4;
                f.pos = area.grounded(sim.v(start.x + trail_ring * @cos(angle), 0, start.z + trail_ring * @sin(angle)));
                f.home = f.pos;
                k += 1;
            };
        }
        driver.prime(&g, s.phase, area);
        var stepper = Driver{};
        var phase = s.phase;
        var sim_time = Tally{};
        var draw_time = Tally{};
        var frame_time = Tally{};
        for (0..bench_frames + bench_warmup) |i| {
            const angle = @as(f32, @floatFromInt(i)) * 0.012;
            const input = sim.Input{ .move = if (s.walk) sim.v(@cos(angle), 0, @sin(angle)) else sim.zero, .run = s.trailed };
            g.hp = g.stats.maxHp();
            g.stamina = g.stats.maxStamina();
            var timer = try std.time.Timer.start();
            stepper.run(&g, &phase, frame_dt, input, false, area);
            const sim_lap = timer.lap();
            rl.beginDrawing();
            _ = try draw(renderer, font, &g, phase, false, &ui, g.time, .live, area);
            finishBenchDraw();
            const draw_lap = timer.lap();
            rl.endDrawing();
            sim_time.add(i, sim_lap);
            draw_time.add(i, draw_lap);
            frame_time.add(i, sim_lap + draw_lap);
        }
        const late = overBudget(sim_time.mean() + draw_time.mean());
        over = over or late;
        std.debug.print("{s:<28} sim {d:>6.3} ms   draw {d:>6.3} ms   worst {d:>6.3} ms{s}\n", .{ s.name, sim_time.mean(), draw_time.mean(), frame_watch.nanosToMs(frame_time.worst), budgetNote(late) });
    }
    return over;
}

fn besideSpawn(area: *arena.Arena, kind: sim.FoeKind) ?sim.V {
    const spawn = area.spawns()[area.firstSpawn(kind) orelse return null];
    return area.playtestStart(sim.v(spawn.pos.x + spawn_gap, spawn.pos.y, spawn.pos.z));
}

const bench_frames = 360;
const trail_ring = 8;
const spawn_gap = 3;
const bench_warmup = 30;

const Tally = struct {
    total: u64 = 0,
    worst: u64 = 0,

    fn add(t: *Tally, frame: usize, ns: u64) void {
        if (frame < bench_warmup) return;
        t.total += ns;
        t.worst = @max(t.worst, ns);
    }

    fn mean(t: Tally) f64 {
        return frame_watch.nanosToMs(t.total) / bench_frames;
    }
};

// Drags one tree and scrubs its yaw through the live tier.
fn benchEditor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !bool {
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    const tree = try session.openFixture(renderer, looks, .tree, area);
    const e = &session.editor;
    try e.beginGesture();
    const Drag = struct {
        e: *editor.Editor,
        tree: world.Placement,
        fn to(at: [2]f32, p: *world.Placement) void {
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
    std.debug.print("{s:<28} frame {d:>6.3} ms   worst {d:>6.3} ms   bake {d:>7.3} ms   bakes {d}   live left {d}{s}\n", .{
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
        try session.drawFixture(renderer, viewer, font, area);
        finishBenchDraw();
        rl.endDrawing();
        frame_time.add(i, timer.read());
    }
    return frame_time;
}

fn overBudget(mean_ms: f64) bool {
    return mean_ms > frame_watch.budgetMs();
}

fn budgetNote(late: bool) []const u8 {
    return if (late) "   OVER FRAME BUDGET" else "";
}

// Raises a ring of ground one brush step at a time, so every frame rebuilds the ground.
fn benchSculpt(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !bool {
    var session = EditorSession{ .editor = editor.Editor.init(null) };
    defer session.closeFixture(renderer);
    const tree = try session.openFixture(renderer, looks, .tree, area);
    const e = &session.editor;
    e.deselect();
    try e.beginStroke();
    const Sculpt = struct {
        e: *editor.Editor,
        tree: world.Placement,
        fn step(s: @This(), i: usize, t: f32) void {
            s.e.brush.level = if (i % 2 == 0) 1 else 2;
            s.e.paint(s.tree.x + 3 * @sin(t), s.tree.z + 3 * @cos(t), false);
        }
    };
    const frame_time = try timeFixture(&session, renderer, viewer, font, area, Sculpt{ .e = e, .tree = tree });
    try e.endStroke();
    const late = overBudget(frame_time.mean());
    std.debug.print("{s:<28} frame {d:>6.3} ms   worst {d:>6.3} ms{s}\n", .{ "editor, sculpting", frame_time.mean(), frame_watch.nanosToMs(frame_time.worst), budgetNote(late) });
    return late;
}
