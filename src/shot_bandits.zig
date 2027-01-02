const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const bandit = @import("bandit.zig");
const calc = @import("calc.zig");
const capture_image = @import("capture.zig");
const lighting = @import("lighting.zig");
const map_bundle = @import("map_bundle.zig");
const play_view = @import("play_view.zig");
const shot_scene = @import("shot_scene.zig");
const shot_ui = @import("shot_ui.zig");
const sim = @import("game.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");
const Looks = @import("wardrobe.zig").Looks;
const Viewer = @import("hero_view.zig").Viewer;

const V = rl.Vector3;
const v = V.init;
const cameraFor = play_view.cameraFor;

const lineup = std.enums.values(bandit.Breed);
const Spawns = std.EnumArray(bandit.Breed, arena.Spawn);

fn cast(area: *arena.Arena) !Spawns {
    var spawns: Spawns = undefined;
    for (lineup) |breed| spawns.set(breed, area.spawns()[try shot_scene.fixtureSpawn(breed.kind(), area)]);
    return spawns;
}

test "bandit captures find each breed regardless of map order" {
    var map = try @import("map_format.zig").parse(
        \\version: 9
        \\at: bandit_crossbowman 3 0 0
        \\at: bandit_lord 0 0 0
        \\at: bandit_cutthroat -3 0 0
    );
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const spawns = try cast(area);
    var g = gather(area, &spawns);
    defer g.deinit();
    for (lineup, 0..) |breed, i| try std.testing.expectEqual(breed.kind(), g.foes[i].kind);
}

fn gather(area: *arena.Arena, spawns: *const Spawns) sim.Game {
    var g = shot_scene.freshScene(area, true);
    g.placeFoes(&spawns.values, area);
    g.traveler.tips.skipPausing();
    g.pos = v(0.4, 0, 1.8);
    g.face = v(0, 0, -1);
    for (g.foes[0..lineup.len]) |*f| {
        f.state = .chase;
        f.initMotion(area);
        f.bandit_motion.?.pause = 60;
        f.bandit_motion.?.roll_wait = 60;
        f.recharge = @splat(60);
        f.face = calc.faceToward(f.pos, g.pos, f.face);
    }
    return g;
}

fn run(g: *sim.Game, seconds: f32, area: *arena.Arena) void {
    for (0..sim_time.ticksOf(seconds)) |_| g.update(.{}, area);
}

pub fn capture(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.bandit_fixture);
    defer map.deinit();
    defer shot_scene.reloadFixture(renderer, area);
    try renderer.loadMap(&map, area);
    const ui = shot_scene.unmetered(looks);
    const spawns = try cast(area);

    var g = shot_scene.freshScene(area, true);
    defer g.deinit();
    g.placeFoes(&spawns.values, area);
    g.traveler.tips.skipPausing();
    g.pos = v(0.2, 0, 3.4);
    try shot_scene.saveScene(renderer, &g, cameraFor(&g), looks, area, "bandits-idle.png");
    shot_scene.restage(&g, gather(area, &spawns));
    run(&g, 0.6, area);
    try shot_scene.capture(renderer, font, &g, vision.noon, ui, "bandits-play.png", area);
    try shot_scene.saveSceneAt(renderer, &g, cameraFor(&g), vision.midnight, 0, looks, area, "bandits-night.png");
    inline for (lineup, 0..) |breed, slot| {
        const tall = bandit.physique(breed).scale;
        const focus = g.foes[slot].pos.add(v(0, 0.95 * tall, 0));
        try shot_scene.saveScene(renderer, &g, shot_scene.lookFrom(focus.add(v(1.6, 2.4, 6)), focus, 2.7 * tall), looks, area, comptime subject(breed) ++ "-close.png");
    }

    inline for (lineup, 0..) |breed, slot| {
        const Move = switch (breed) {
            .bandit_lord => bandit.LordMove,
            .bandit_cutthroat => bandit.KnifeMove,
            .bandit_crossbowman => bandit.BowMove,
        };
        const moves = std.enums.values(Move);
        const Marks = [4]f32;
        const columns = @typeInfo(Marks).array.len + 1;
        var sheet = capture_image.Sheet.init(columns * moves.len, columns, 480, 480);
        defer sheet.deinit();
        for (moves, 0..) |move, row| {
            shot_scene.restage(&g, gather(area, &spawns));
            for (g.foes[0..lineup.len], 0..) |*f, i| if (i != slot) {
                f.hp = 0;
            };
            const f = &g.foes[slot];
            f.pos = v(0, 0, -2);
            f.face = v(0, 0, 1);
            f.initMotion(area);
            g.pos = v(0.3, 0, if (breed == .bandit_crossbowman) 5 else 1.6);
            run(&g, 0.2, area);
            f.windUpMove(Move, move);
            const commit = bandit.commitOf(f);
            const aim = shot_scene.lookFrom(v(0, 17.05, 14.4), v(0, 0.6, 0), 6 * bandit.physique(breed).scale);
            const marks = Marks{ 0.5 * commit, 0.97 * commit, 0.5 + 0.5 * commit, 1 };
            for (marks, 0..) |mark, i| {
                try shot_scene.waitForWindup(&g, area, f, mark);
                try shot_scene.sceneTile(&sheet, columns * row + i, renderer, &g, aim, vision.noon, g.time, looks, area);
            }
            run(&g, 0.3, area);
            try shot_scene.sceneTile(&sheet, columns * row + marks.len, renderer, &g, aim, vision.noon, g.time, looks, area);
        }
        try sheet.save(comptime subject(breed) ++ "-moves.png");
    }

    for ([_]bandit.LordMove{ .fissure, .earthpiercer }, [_]f32{ 0.5, 1.08 }, [_][2][]const u8{
        .{ "nikol-fissure.png", "nikol-fissure-night.png" },
        .{ "nikol-earthpiercer.png", "nikol-earthpiercer-night.png" },
    }) |move, settle, names| {
        shot_scene.restage(&g, gather(area, &spawns));
        for (g.foes[0..lineup.len]) |*f| if (f.kind != .bandit_lord) {
            f.hp = 0;
        };
        const f = &g.foes[std.enums.EnumIndexer(bandit.Breed).indexOf(.bandit_lord)];
        f.pos = v(-2, 0, -2);
        f.face = v(0.6, 0, 0.8);
        f.initMotion(area);
        g.pos = v(-1.4, 0, 2.6);
        f.windUpMove(bandit.LordMove, move);
        try shot_scene.waitForWindup(&g, area, f, 1);
        run(&g, settle, area);
        for ([_]f32{ vision.noon, vision.midnight }, names) |phase, name| try shot_scene.saveSceneAt(renderer, &g, cameraFor(&g), phase, g.time, looks, area, name);
    }

    shot_scene.restage(&g, gather(area, &spawns));
    g.traveler.fragments = 480;
    g.traveler.hp = 1;
    const lord = &g.foes[std.enums.EnumIndexer(bandit.Breed).indexOf(.bandit_lord)];
    lord.windUpMove(bandit.LordMove, .cleave);
    g.pos = lord.pos.add(v(0.1, 0, 2.6));
    for (0..sim_time.ticksOf(6)) |_| if (!g.script.active) g.update(.{}, area);
    if (!g.script.active) return error.NikolStayedSilent;
    g.script.fade = 1;
    try shot_ui.saveDialogue("nikol-robbery.png", renderer, viewer, font, looks, &g, vision.noon, &ui, 0, &map, area);
}

fn subject(comptime breed: bandit.Breed) []const u8 {
    return switch (breed) {
        .bandit_lord => "nikol",
        .bandit_cutthroat => "cutthroat",
        .bandit_crossbowman => "crossbowman",
    };
}
