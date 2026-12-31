const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const capture_image = @import("capture.zig");
const foes = @import("foe.zig");
const hero_action = @import("hero_action.zig");
const lighting = @import("lighting.zig");
const map_bundle = @import("map_bundle.zig");
const play_camera = @import("play_camera.zig");
const play_view = @import("play_view.zig");
const shambler = @import("fungal_shambler.zig");
const shot_scene = @import("shot_scene.zig");
const sim = @import("game.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const Looks = @import("wardrobe.zig").Looks;

const V = rl.Vector3;
const v = V.init;
const cameraFor = play_view.cameraFor;
const lookFrom = shot_scene.lookFrom;

const Stage = struct {
    renderer: *lighting.Renderer,
    area: *arena.Arena,
    looks: Looks,
    map: *const world.World,

    fn scene(s: Stage) !sim.Game {
        var g = try shot_scene.sceneOn(s.renderer, s.map, s.area, true);
        errdefer g.deinit();
        _ = try shot_scene.placeSoloFoe(&g, .fungal_shambler, s.area);
        g.pos = v(9, 0, 9);
        g.time = 1.1;
        return g;
    }

    fn save(s: Stage, g: *const sim.Game, camera: rl.Camera3D, phase: f32, name: []const u8) !void {
        try shot_scene.saveSceneAt(s.renderer, g, camera, phase, 0, s.looks, s.area, name);
    }

    fn tile(s: Stage, sheet: *capture_image.Sheet, index: usize, g: *const sim.Game, camera: rl.Camera3D, phase: f32) !void {
        try shot_scene.sceneTile(sheet, index, s.renderer, g, camera, phase, 0, s.looks, s.area);
    }
};

const middle = v(0, 1.84, 0);

fn around(g: *const sim.Game, yaw: f32, field: f32) rl.Camera3D {
    const f = &g.foes[0];
    const target = f.pos.add(middle);
    return lookFrom(target.add(calc.heading(yaw, 0).scale(7)).add(v(0, 2.85, 0)), target, field);
}

fn face(g: *sim.Game, to: V) *foes.Foe {
    const f = &g.foes[0];
    f.face = calc.dirXZ(f.pos, to);
    return f;
}

pub fn capture(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    defer shot_scene.reloadFixture(renderer, area);
    var map = try map_bundle.loadBundled(map_bundle.shambler_fixture);
    defer map.deinit();
    const s = Stage{ .renderer = renderer, .area = area, .looks = looks, .map = &map };
    try captureStanding(s);
    try captureMoves(s);
    try captureVolley(s);
    try captureDemise(s);
}

fn captureStanding(s: Stage) !void {
    var g = try s.scene();
    defer g.deinit();
    const f = face(&g, v(0.4, 0, 6));
    g.pos = v(1.9, 0, 0.6);
    f.idle_weight = 0;
    for (0..sim_time.ticksOf(2)) |_| {
        shambler.shedSpores(f, g.time, &g.fx);
        g.fx.update(sim_time.tick, s.area);
        g.time += sim_time.tick;
    }
    try s.save(&g, cameraFor(&g), vision.noon, "shambler-play.png");
    try s.save(&g, cameraFor(&g), vision.midnight, "shambler-night.png");
    g.pos = v(9, 0, 9);
    f.idle_weight = 1;
    f.face = v(0, 0, 1);
    try s.save(&g, around(&g, 0.0, 4.5), vision.noon, "shambler-close.png");
    var sheet = capture_image.Sheet.init(6, 3, 560, 560);
    defer sheet.deinit();
    for ([_]f32{ 0.7, 1.57, 3.1, -1.57, -0.7 }, 0..) |yaw, i| try s.tile(&sheet, i, &g, around(&g, yaw, 4.5), vision.noon);
    const cap = shambler.Pose.of(f, g.time).capHeart();
    try s.tile(&sheet, 5, &g, lookFrom(cap.add(v(-0.3, 2, 5)), cap, 2.35), vision.noon);
    try sheet.save("shambler-turn.png");
}

fn captureMoves(s: Stage) !void {
    var g = try s.scene();
    defer g.deinit();
    const f = face(&g, v(3, 0, 0.6));
    var walk = capture_image.Sheet.init(8, 4, 420, 480);
    defer walk.deinit();
    f.state = .chase;
    f.idle_weight = 0;
    f.pace = 1;
    for (0..8) |i| {
        f.stride = @import("std").math.tau * calc.number(i) / 8;
        try s.tile(&walk, i, &g, around(&g, 0, 4.5), vision.noon);
    }
    try walk.save("shambler-walk.png");
    var swings = capture_image.Sheet.init(8, 4, 420, 480);
    defer swings.deinit();
    f.face = calc.heading(0.4, 0);
    f.pace = 0;
    f.windUpMove(shambler.Move, .flail);
    for ([_]f32{ 0.3, 0.54, 0.62, 0.68, 0.8, 0.9, 0.96, 1.15 }, 0..) |elapsed, i| {
        f.setWindupProgress(elapsed / shambler.Flail.tell);
        try s.tile(&swings, i, &g, around(&g, 0, 4.5), vision.noon);
    }
    try swings.save("shambler-flail.png");
}

const VolleyTime = struct {
    from: f32,
    moment: f32,

    fn reached(t: VolleyTime, g: *const sim.Game) bool {
        return g.time - t.from >= t.moment;
    }
};

fn captureVolley(s: Stage) !void {
    var g = try s.scene();
    defer g.deinit();
    const f = &g.foes[0];
    g.pos = f.pos.add(v(3, 0, 4));
    f.face = calc.dirXZ(f.pos, g.pos);
    f.state = .chase;
    f.idle_weight = 0;
    f.windUpMove(shambler.Move, .volley);
    f.recharge = @splat(60);
    var sheet = capture_image.Sheet.init(6, 3, 640, 480);
    defer sheet.deinit();
    const focus = f.pos.lerp(g.pos, 0.45).add(v(0, 0.8, 0));
    const from = g.time;
    for ([_]f32{ 0.5, 0.84, 0.9, 1.1, 1.4, 1.75 }, 0..) |moment, i| {
        try shot_scene.waitFor(&g, s.area, VolleyTime{ .from = from, .moment = moment }, VolleyTime.reached, error.ShamblingVolleyStalled);
        g.traveler.hp = g.traveler.stats.maxHp();
        if (i == 1) try s.save(&g, around(&g, 0.3, 4.6), vision.noon, "shambler-aim.png");
        const view = play_camera.at(focus, 0.75 * play_camera.height);
        try s.tile(&sheet, i, &g, view, if (i < 3) vision.noon else vision.midnight);
    }
    try sheet.save("shambler-volley.png");
}

fn demiseAt(moment: f32, g: *const sim.Game) bool {
    return (g.foes[0].slain orelse return true) >= moment;
}

fn captureDemise(s: Stage) !void {
    var g = try s.scene();
    defer g.deinit();
    const f = face(&g, v(0.4, 0, 6));
    f.idle_weight = 0;
    g.landWeaponHit(0, hero_action.light_strike.hit, @floatFromInt(f.hp), f.ownBody(), g.face, .hit, s.area);
    const D = shambler.Demise;
    var sheet = capture_image.Sheet.init(9, 3, 560, 480);
    defer sheet.deinit();
    for ([_]f32{ 0.2, 0.6, 1.0, 1.4, 1.8, D.burst + 0.03, D.burst + 0.1, D.burst + 0.25, D.burst + 0.5 }, 0..) |moment, i| {
        try shot_scene.waitFor(&g, s.area, moment, demiseAt, error.ShamblerDemiseStalled);
        try s.tile(&sheet, i, &g, around(&g, 0.2, 5.5), vision.noon);
        if (i == 4) {
            try s.save(&g, around(&g, 0.2, 3.6), vision.noon, "shambler-curled.png");
            try s.save(&g, around(&g, 0.2, 5.5), vision.midnight, "shambler-curled-night.png");
        }
    }
    try sheet.save("shambler-demise.png");
}
