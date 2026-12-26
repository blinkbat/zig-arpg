const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const capture_image = @import("capture.zig");
const foe_model = @import("foe.zig");
const brawler = @import("fungal_brawler.zig");
const fungal = @import("fungal_warden.zig");
const game_foes = @import("game_foes.zig");
const generation = @import("generation.zig");
const hero = @import("hero_action.zig");
const lighting = @import("lighting.zig");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const play_view = @import("play_view.zig");
const shot_scene = @import("shot_scene.zig");
const sim = @import("game.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const Input = @import("hero_action.zig").Input;

const V = rl.Vector3;
const v = V.init;
const Looks = wardrobe.Looks;
const Move = fungal.Move;
const Viewer = @import("hero_view.zig").Viewer;
const cameraFor = play_view.cameraFor;
const saveScene = shot_scene.saveScene;

const Stage = struct {
    renderer: *lighting.Renderer,
    looks: Looks,
    area: *arena.Arena,
    g: sim.Game,

    fn open(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !Stage {
        var map = try map_bundle.loadBundled(map_bundle.fungal_fixture);
        defer map.deinit();
        var s = Stage{ .renderer = renderer, .looks = looks, .area = area, .g = try shot_scene.sceneOn(renderer, &map, area, true) };
        s.reset(v(0, 0, 4), v(0, 0, -3));
        return s;
    }

    fn close(s: *Stage) void {
        s.g.deinit();
        shot_scene.reloadFixture(s.renderer, s.area);
    }

    fn boss(s: *Stage) *foe_model.Foe {
        return &s.g.foes[0];
    }

    fn reset(s: *Stage, stand: V, at: V) void {
        const g = &s.g;
        g.clearFoes();
        g.gas = @splat(.{});
        g.fungi = .{};
        g.fx = .{};
        g.traveler.tips.skipPausing();
        g.traveler.hp = hero.max_hp;
        g.traveler.ailments = .{};
        g.state = .playing;
        g.current = .{};
        g.pos = stand;
        g.face = calc.dirXZ(stand, at);
        const f = s.boss();
        f.* = .spawn(.fungal_warden, at);
        f.face = calc.dirXZ(at, stand);
        f.initMotion(s.area);
    }

    fn wait(s: *Stage, seconds: f32) void {
        for (0..sim_time.ticksOf(seconds)) |_| s.g.update(.{}, s.area);
    }

    fn begin(s: *Stage, move: Move) void {
        const f = s.boss();
        if (move == .summon) f.hp = @min(f.hp, f.max_hp / 2);
        f.recharge = @splat(60);
        f.windUpMove(Move, move);
    }

    fn closeUp(s: *Stage) rl.Camera3D {
        const focus = s.boss().pos.add(v(0, 5, 0));
        return shot_scene.lookFrom(focus.add(v(1.6, 1.9, 11)), focus, 11.4);
    }

    fn save(s: *Stage, camera: rl.Camera3D, name: []const u8) !void {
        try saveScene(s.renderer, &s.g, camera, s.looks, s.area, name);
    }
};

const Look = struct { head: brawler.Head = .oyster, yaw: f32 = 0, show: enum { rest, walk, hook, cross, haymaker, raised, pound, stunned, dead, rising } = .rest, at: f32 = 0 };

fn pose(s: *Stage, look: Look, slot: usize, at: V) void {
    const f = &s.g.foes[slot];
    f.* = .spawn(.fungal_brawler, at);
    f.face = calc.heading(look.yaw, 0);
    f.brawler_build = .{ .seed = slot + 3, .style = .{ .fungal_brawler = .{ .head = look.head } } };
    f.initMotion(s.area);
    f.idle_weight = if (look.show == .rest) 1 else 0;
    switch (look.show) {
        .rest => {},
        .walk => {
            f.state = .chase;
            f.pace = 1;
            f.stride = std.math.tau * look.at;
        },
        .hook, .cross, .haymaker, .raised, .pound => {
            f.windUpMove(brawler.Move, switch (look.show) {
                .hook => .hook,
                .cross => .cross,
                .haymaker => .haymaker,
                else => .pound,
            });
            f.setWindupProgress(look.at);
        },
        .stunned => {
            f.state = .stunned;
            f.stun = 0.5 * f.stunThreshold();
        },
        .dead => {
            f.hp = 0;
            f.slain = look.at;
        },
        .rising => f.hatch = (1 - look.at) * f.tune().hatch,
    }
}

pub fn captureBrawlers(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var s = try Stage.open(renderer, looks, area);
    defer s.close();
    const Sheet = struct { name: []const u8, looks: [4]Look };
    for ([_]Sheet{
        .{ .name = "brawler-turn.png", .looks = .{ .{ .yaw = 0.5 }, .{ .yaw = 1.6 }, .{ .yaw = 0.5, .head = .chanterelle }, .{ .yaw = 3.5 } } },
        .{ .name = "brawler-moves.png", .looks = .{ .{ .yaw = 0.4, .show = .hook, .at = 0.5, .head = .chanterelle }, .{ .yaw = 0.4, .show = .cross, .at = 0.84, .head = .chanterelle }, .{ .yaw = 0.4, .show = .haymaker, .at = 0.7 }, .{ .yaw = 0.9, .show = .raised, .at = 0.7 } } },
        .{ .name = "brawler-states.png", .looks = .{ .{ .yaw = 1.1, .show = .walk, .at = 0.05 }, .{ .yaw = 0.4, .show = .walk, .at = 0.3, .head = .chanterelle }, .{ .yaw = 0.4, .show = .stunned }, .{ .yaw = 0.2, .show = .stunned, .head = .chanterelle } } },
        .{ .name = "brawler-ends.png", .looks = .{ .{ .yaw = 0.4, .show = .rising, .at = 0.3 }, .{ .yaw = 0.4, .show = .rising, .at = 0.6, .head = .chanterelle }, .{ .yaw = 1.2, .show = .dead, .at = 2 }, .{ .yaw = 0.8, .show = .dead, .at = 2, .head = .chanterelle } } },
    }) |sheet| {
        s.reset(v(0, 0, 9), v(0, 0, -3));
        s.g.clearFoes();
        for (sheet.looks, 0..) |look, i| pose(&s, look, i, v(brawler.largest * (3 * @as(f32, @floatFromInt(i)) - 4.5), 0, -1));
        const focus = v(0, 1.25 * brawler.largest, -1);
        try s.save(shot_scene.lookFrom(focus.add(v(0, 2.2, 11)), focus, 6.4 * brawler.largest), sheet.name);
    }
    s.reset(v(0.4, 0, 1.8), v(0, 0, -3));
    pose(&s, .{ .yaw = 0.3, .show = .walk, .at = 0.1 }, 1, v(-2.1, 0, 0.2));
    pose(&s, .{ .yaw = -0.5, .show = .walk, .at = 0.6, .head = .chanterelle }, 2, v(2.6, 0, 0.4));
    try s.save(cameraFor(&s.g), "brawler-play.png");
}

pub fn capture(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var s = try Stage.open(renderer, looks, area);
    defer s.close();
    s.reset(v(1.2, 0, 1.6), v(0, 0, -3));
    try s.save(cameraFor(&s.g), "fungal-warden-play.png");
    try s.save(s.closeUp(), "fungal-warden-close.png");
    const focus = s.boss().pos.add(v(0, 7.7, 0.4));
    try s.save(shot_scene.lookFrom(focus.add(v(-1.8, 0.4, 8)), focus, 4.8), "fungal-warden-head.png");
    for ([_]struct { f32, V, []const u8 }{
        .{ 5.4, v(-3, 1.6, 7), "fungal-warden-trunk.png" },
        .{ 5.4, v(3, 2.4, -7), "fungal-warden-back.png" },
        .{ 1.2, v(2.5, 5, 7), "fungal-warden-feet.png" },
    }) |part| {
        const at = s.boss().pos.add(v(0, part[0], 0));
        try s.save(shot_scene.lookFrom(at.add(part[1]), at, 4.2), part[2]);
    }
    const Beat = struct { move: Move, at: f32, stand: V = v(2, 0, -0.4), tired: bool = false };
    const beats = [_]Beat{
        .{ .move = .stomp, .at = 0.62 },
        .{ .move = .stomp, .at = 1.0 },
        .{ .move = .whip, .at = 0.5 },
        .{ .move = .whip, .at = 0.88 },
        .{ .move = .spores, .at = 0.42, .stand = v(5, 0, 0) },
        .{ .move = .spores, .at = 0.9, .stand = v(5, 0, 0) },
        .{ .move = .sprout, .at = 0.6, .stand = v(5, 0, 0) },
        .{ .move = .slaps, .at = 0.29 },
        .{ .move = .slaps, .at = 0.93 },
        .{ .move = .slaps, .at = 1.02 },
        .{ .move = .summon, .at = 0.3, .stand = v(3, 0, 0.6) },
        .{ .move = .summon, .at = 0.46, .stand = v(3, 0, 0.6) },
        .{ .move = .summon, .at = 0.8, .stand = v(3, 0, 0.6) },
        .{ .move = .stomp, .at = 1.12 },
        .{ .move = .stomp, .at = 1.8 },
        .{ .move = .whip, .at = 2.6, .tired = true },
        .{ .move = .whip, .at = 3.4, .tired = true },
        .{ .move = .sprout, .at = 2.7, .stand = v(5, 0, 0) },
        .{ .move = .sprout, .at = 2.9, .stand = v(5, 0, 0) },
        .{ .move = .rile, .at = 0.3, .stand = v(3, 0, 0.6) },
        .{ .move = .rile, .at = 0.45, .stand = v(3, 0, 0.6) },
    };
    for (beats, 0..) |beat, i| {
        s.reset(beat.stand, v(0, 0, -3));
        s.wait(0.4);
        s.begin(beat.move);
        if (beat.tired) s.boss().fungal_motion.?.strain = 1;
        s.wait(beat.at * s.boss().attack().tell - 2 * sim_time.tick);
        var name: [64]u8 = undefined;
        try s.save(cameraFor(&s.g), try std.fmt.bufPrint(&name, "fungal-{d}-{s}.png", .{ i, @tagName(beat.move) }));
    }
}

pub fn captureEditor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const Variant = struct { x: f32, scale: f32 = 1, style: generation.Style };
    const variants = [_]Variant{
        .{ .x = -7.6, .style = .{ .fungal_warden = .{ .build = .lean, .cap = .tall, .hem = .ragged, .crystal = .towering, .neck = .long, .arms = .thin, .legs = .slender } } },
        .{ .x = -3.8, .scale = 0.7, .style = .{ .fungal_warden = .{ .pose = .stomp, .cap = .squat, .spots = .dense, .eyes = .huge } } },
        .{ .x = 0, .style = .{ .fungal_warden = .{} } },
        .{ .x = 3.6, .style = .{ .fungal_warden = .{ .pose = .whip, .hem = .smooth, .spots = .sparse, .crystal = .small, .eyes = .small } } },
        .{ .x = 7.8, .scale = 1.3, .style = .{ .fungal_warden = .{ .pose = .shrooms, .build = .stout, .cap = .squat, .neck = .short, .arms = .heavy, .legs = .heavy } } },
    };
    var map = try map_bundle.loadBundled(map_bundle.fungal_fixture);
    defer map.deinit();
    map.placements.clearRetainingCapacity();
    var last: u32 = 0;
    for (variants, 1..) |variant, seed| {
        var p = placement.Placement{ .kind = .fungal_warden, .x = variant.x, .z = -3, .scale = variant.scale, .seed = seed, .style = variant.style };
        if (seed == 2) {
            p.tailoring.at(.neruj_cap).set.insert(.red);
            p.tailoring.at(.neruj_cap).values.red = 40;
            p.tailoring.at(.neruj_eyes).set.insert(.green);
            p.tailoring.at(.neruj_eyes).values.green = 80;
        }
        last = try map.add(p);
    }
    var session = @import("editor_session.zig").Session.init(null);
    defer session.closeFixture(renderer);
    try session.enter(&map, map_bundle.fungal_fixture, renderer, looks, area, false);
    session.editor.select(last, false);
    session.editor.focus();
    session.editor.orbit.target = v(0, 2, -3);
    session.editor.orbit.dist = 32;
    session.followSelection();
    inline for (.{ .object, .look }, .{ "fungal-editor-object.png", "fungal-editor-look.png" }) |tab, name| {
        session.panel.tab = tab;
        if (tab == .look) session.look.selectGenerator();
        try session.shootFixture(renderer, viewer, font, area, name);
    }
}

const Clip = struct {
    name: []const u8,
    seconds: f32,
    hero: V,
    boss: V = v(0, 0, -2),
    move: ?Move = null,
    walk: enum { stand, back, circle, wade } = .stand,
    act: enum { model, stride, attack, fight, spar, die } = .attack,
};

const clips = [_]Clip{
    .{ .name = "model", .seconds = 9, .hero = v(-2.2, 0, 0.6), .act = .model },
    .{ .name = "strides", .seconds = 11, .hero = v(5, 0, 2), .boss = v(-3, 0, -2), .walk = .circle, .act = .stride },
    .{ .name = "stomp", .seconds = 8, .hero = v(2.6, 0, -0.6), .move = .stomp },
    .{ .name = "whip", .seconds = 7, .hero = v(2.6, 0, -0.2), .move = .whip, .walk = .back },
    .{ .name = "shrooms", .seconds = 11, .hero = v(5.2, 0, 1.6), .move = .sprout, .walk = .wade },
    .{ .name = "spores", .seconds = 10, .hero = v(5.6, 0, 0.6), .move = .spores },
    .{ .name = "slaps", .seconds = 10, .hero = v(2.6, 0, -0.2), .move = .slaps, .walk = .back },
    .{ .name = "summon", .seconds = 13, .hero = v(3.4, 0, 0.8), .move = .summon },
    .{ .name = "brawlers", .seconds = 13, .hero = v(0.6, 0, 2.6), .act = .spar },
    .{ .name = "fight", .seconds = 32, .hero = v(4, 0, 1), .walk = .circle, .act = .fight },
    .{ .name = "death", .seconds = 9.6, .hero = v(2.6, 0, 0.2), .act = .die },
};

const frame_ticks = 4;

pub fn film(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena, wanted: ?[]const u8) !void {
    try capture_image.prepare();
    const name = wanted orelse {
        try captureBrawlers(renderer, looks, area);
        try capture(renderer, looks, area);
        return captureEditor(renderer, viewer, font, looks, area);
    };
    for (clips) |clip| if (std.mem.eql(u8, clip.name, name)) {
        var s = try Stage.open(renderer, looks, area);
        defer s.close();
        return shoot(&s, clip);
    };
    return error.UnknownClip;
}

fn shoot(s: *Stage, clip: Clip) !void {
    s.reset(clip.hero, clip.boss);
    if (clip.act == .spar) for ([_]Look{ .{}, .{ .head = .chanterelle } }, [_]f32{ -2, 2 }, 0..) |look, x, slot| {
        pose(s, look, slot, clip.boss.add(v(x, 0, 0)));
        s.g.foes[slot].state = .chase;
    };
    const f = s.boss();
    var begun = false;
    var calm: f32 = 0;
    for (0..sim_time.ticksOf(clip.seconds)) |i| {
        const now = @as(f32, @floatFromInt(i)) * sim_time.tick;
        if (i % frame_ticks == 0) {
            const camera = if (clip.act == .model) orbit(f.pos, now / clip.seconds) else cameraFor(&s.g);
            var file: [64]u8 = undefined;
            try shot_scene.saveSceneAt(s.renderer, &s.g, camera, vision.noon, now, s.looks, s.area, try std.fmt.bufPrint(&file, "clip-{s}-{d:0>4}.qoi", .{ clip.name, i / frame_ticks }));
        }
        if (clip.act == .model) {
            f.fungal_motion.?.follow(f);
            continue;
        }
        if (clip.act != .fight and clip.act != .spar and f.hp > 0) f.recharge = @splat(60);
        calm = if (f.state == .chase) calm + sim_time.tick else 0;
        if (clip.move) |move| if (calm > 0.7 and !(begun and (move == .sprout or move == .summon))) {
            s.begin(move);
            begun = true;
        };
        if (clip.act == .fight and now > 0.4 * clip.seconds) f.hp = @min(f.hp, f.max_hp / 2);
        if (clip.act == .die and !begun and now > 1.2) {
            game_foes.killFoe(&s.g, f, s.area);
            begun = true;
        }
        s.g.traveler.hp = hero.max_hp;
        s.g.update(.{ .move = walk(s, clip, now) }, s.area);
    }
}

fn orbit(at: V, turn: f32) rl.Camera3D {
    const focus = at.add(v(0, 5, 0));
    const a = 0.5 + std.math.tau * turn;
    return shot_scene.lookFrom(focus.add(v(11 * @sin(a), 1.9, 11 * @cos(a))), focus, 11.2);
}

fn walk(s: *Stage, clip: Clip, now: f32) V {
    const away = calc.dirXZ(s.boss().pos, s.g.pos);
    return switch (clip.walk) {
        .stand => calc.zero,
        .back => if (s.boss().state == .chase and calc.distXZ(s.boss().pos, s.g.pos) < 2.6) away else calc.zero,
        .circle => calc.dirXZ(calc.zero, calc.leftXZ(away).add(away.scale(0.8 * (4.6 - calc.distXZ(s.boss().pos, s.g.pos))))),
        .wade => if (now < 4.6) calc.zero else nearestShroom(s),
    };
}

fn nearestShroom(s: *Stage) V {
    var best: ?V = null;
    for (s.g.fungi.shrooms.constSlice()) |shroom| {
        if (best == null or calc.distSquaredXZ(shroom.pos, s.g.pos) < calc.distSquaredXZ(best.?, s.g.pos)) best = shroom.pos;
    }
    return if (best) |at| calc.dirXZ(s.g.pos, at) else calc.zero;
}
