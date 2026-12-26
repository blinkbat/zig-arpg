const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const wardrobe = @import("wardrobe.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const play_view = @import("play_view.zig");
const shot_scene = @import("shot_scene.zig");
const capture_image = @import("capture.zig");
const driver = @import("driver.zig");
const editor = @import("editor.zig");
const generation = @import("generation.zig");
const great_twinned_toad = @import("great_twinned_toad.zig");
const hero_action = @import("hero_action.zig");
const lighting = @import("lighting.zig");
const mother_lantern = @import("mother_lantern.zig");
const play_camera = @import("play_camera.zig");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const shot_bosses = @import("shot_bosses.zig");
const foe_model = @import("foe.zig");
const sim_time = @import("sim_time.zig");
const hazard_model = @import("lantern_hazards.zig");

const V = rl.Vector3;
const v = V.init;

const Contact = @import("foe.zig").Contact;

const Looks = wardrobe.Looks;
const boss_half_faded = @import("foe.zig").boss_hold + 0.5 * @import("foe.zig").boss_fade;
const cameraFor = play_view.cameraFor;
const capture = shot_scene.capture;
const lantern_near = rl.Vector3.init(0.4, 0, 2.6);
const lantern_shots = [_]struct { beat: shot_bosses.LanternBeat, at: V, name: []const u8 }{
    .{ .beat = .{ .move = .flash, .at = 0.9 }, .at = v(5.6, 0, 6.4), .name = "mother-lantern-swell.png" },
    .{ .beat = .{ .move = .flash, .at = 0.9 }, .at = v(8.1, 0, 5.88), .name = "mother-lantern-cover.png" },
    .{ .beat = .{ .move = .flash, .at = 0.01, .after = true }, .at = v(2, 0, 4.5), .name = "mother-lantern-burst.png" },
    .{ .beat = .{ .move = .flash, .at = 0.35, .after = true }, .at = v(2, 0, 4.5), .name = "mother-lantern-blinded.png" },
    .{ .beat = .{ .move = .stab, .at = 0.3, .after = true }, .at = v(1, 0, 3.4), .name = "mother-lantern-hud.png" },
};
const lookFrom = shot_scene.lookFrom;
const playing = play_view.playing;
const reloadFixture = shot_scene.reloadFixture;
const saveScene = shot_scene.saveScene;
const sceneOn = shot_scene.sceneOn;
const sceneTile = shot_scene.sceneTile;

pub fn captureTwinnedToad(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const Pose = @FieldType(generation.GreatTwinnedToad, "pose");
    const Shot = struct { pose: Pose, hero: V, target: V, view: V, height: f32, phase: f32 };
    const shots = [_]Shot{
        .{ .pose = .rest, .hero = v(-4.7, 0, 3.35), .target = v(-1.02, 1.05, 0.64), .view = v(1, 7, 15), .height = 5.2, .phase = vision.noon },
        .{ .pose = .lash, .hero = v(-0.1, 0, 4.87), .target = v(0, 1.16, 1.62), .view = v(7, 7.2, 14), .height = 5.4, .phase = vision.morning },
        .{ .pose = .crouch, .hero = v(-2.86, 0, 2.79), .target = v(-0.42, 0.96, 0.61), .view = v(4, 5.5, 14), .height = 4.8, .phase = vision.early_afternoon },
        .{ .pose = .jump, .hero = v(1.64, 0, 2.41), .target = v(0, 2.94, 0.65), .view = v(4.5, 6.9, 14), .height = 8, .phase = vision.early_afternoon },
        .{ .pose = .land, .hero = v(-2.68, 0, 2.65), .target = v(0, 0.82, 0.47), .view = v(5.25, 6, 14), .height = 4.86, .phase = vision.noon },
    };
    defer reloadFixture(renderer, area);
    const folder = "great-twinned-toad";
    const prefix = folder ++ "/";
    try capture_image.prepareFolder(folder);
    var sheet = capture_image.Sheet.thumbnails(shots.len - 1);
    defer sheet.deinit();
    for (shots, 0..) |shot, i| {
        var map = world.World{ .start = .{ .x = shot.hero.x, .z = shot.hero.z } };
        defer map.deinit();
        if (shot.pose == .jump) {
            map.floor_d = 80;
            map.floor_w = 80;
        }
        _ = try map.add(.{ .kind = .great_twinned_toad, .x = 0, .z = 0, .seed = 42, .style = .{ .great_twinned_toad = .{ .pose = shot.pose } } });
        for (0..185) |k| {
            const x = 28 * calc.scatter(k + 23) - 14;
            const z = 22 * calc.scatter(k + 245) - 13;
            if (@abs(x) < 5.1 and z > -3.25 and z < 7.6) continue;
            if (shot.pose == .jump and (z < -3.25 and @abs(x - 0.32 * z) < 4.6 or (x < 9 and z < 7.8))) continue;
            const kind: placement.Kind = if (z < -6 and k % 5 == 0) .tree else if (k % 9 == 0) .bush else if (k % 12 == 0) .rock else if (k % 4 == 0) .flowers else .grass;
            _ = try map.add(.{ .kind = kind, .x = x, .z = z, .seed = k + 16, .scale = 0.76 + 0.42 * calc.scatter(k + 872) });
        }
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        g.time = 0.6;
        g.placeFoes(area.spawns(), area);
        const toad = &g.foes[0];
        if (shot.pose != .rest) {
            toad.windUp(@import("foe.zig").toadIndex(if (shot.pose == .lash) .lash else .slam));
            if (shot.pose == .lash) toad.lash_aim = .roll(g.luck.random(), g.pos.z);
            toad.setWindupProgress(switch (shot.pose) {
                .crouch => 0.295,
                .jump => 0.76,
                else => 1,
            });
            if (shot.pose == .jump) toad.pos.y += great_twinned_toad.leapHeight(toad.attackProgress());
            if (shot.pose == .land) toad.finishWindup();
        }
        g.face = calc.dirXZ(g.pos, calc.zero);
        switch (shot.pose) {
            .rest => {},
            .lash, .jump => g.motion.guard = 1,
            .crouch => g.current = .{ .action = .heavy, .duration = 1, .timer = 0.65 },
            .land => {
                g.face = v(-0.8, 0, 0.6);
                g.current = .{ .action = .roll, .duration = 1, .timer = 0.59, .roll_heading = g.face };
                @import("toad_ai.zig").impact(toad.pos, toad.attack().reach, &g.fx, area);
                g.fx.update(0.117, area);
            },
        }
        const view = lookFrom(shot.target.add(shot.view), shot.target, shot.height);
        if (shot.pose == .rest or shot.pose == .lash or shot.pose == .jump) {
            var play = cameraFor(&g);
            if (shot.pose == .lash) play = play_camera.at(v(0, 1.05, 2.25), play.fovy);
            if (shot.pose == .jump) play = play_camera.at(v(0, 3.7, 0.9), play.fovy);
            try saveScene(renderer, &g, play, looks, area, switch (shot.pose) {
                .rest => prefix ++ "play.png",
                .lash => prefix ++ "lash-play.png",
                else => prefix ++ "jump-play.png",
            });
        }
        const frame = try shot_scene.captureSceneAt(renderer, &g, view, shot.phase, 0, looks, area);
        defer rl.unloadImage(frame);
        var path: [100]u8 = undefined;
        try capture_image.saveImage(frame, try std.fmt.bufPrint(&path, prefix ++ "{s}.png", .{@tagName(shot.pose)}));
        if (i > 0) sheet.addImage(frame, null, i - 1);
        if (shot.pose == .rest) {
            var hops = capture_image.Sheet.thumbnails(6);
            defer hops.deinit();
            toad.state = .chase;
            toad.face = v(-0.8, 0, 0.6);
            for ([_]f32{ 0.12, 0.29, 0.39, 0.58, 0.75, 0.85 }, 0..) |t, j| {
                toad.stride = t;
                toad.pos = toad.face.scale(1.8 * calc.ease(t, great_twinned_toad.hop_start, great_twinned_toad.hop_end));
                const play = try shot_scene.captureScene(renderer, &g, play_camera.at(v(-1.5, 1, 1), cameraFor(&g).fovy), looks, area);
                defer rl.unloadImage(play);
                hops.addImage(play, null, j);
            }
            try hops.save(prefix ++ "hop-motion.png");
        }
        if (shot.pose == .lash or shot.pose == .jump) {
            const lash = shot.pose == .lash;
            var phases = capture_image.Sheet.thumbnails(6);
            defer phases.deinit();
            var profile = capture_image.Sheet.thumbnails(6);
            defer profile.deinit();
            const beats: [6]f32 = if (lash) .{ 0.62, 0.83, 0.91, 1, 1.22, 1.51 } else .{ 0.29, 0.41, 0.55, 0.82, 1, 1.11 };
            const aim = toad.lash_aim;
            for (beats, 0..) |beat, j| {
                toad.windUp(@import("foe.zig").toadIndex(if (lash) .lash else .slam));
                toad.lash_aim = aim;
                holdBeat(toad, beat);
                if (!lash) {
                    toad.pos.y = great_twinned_toad.leapHeight(toad.attackProgress());
                    toad.pos.z = g.pos.z - 6 * (1 - calc.ease(beat, great_twinned_toad.launch, great_twinned_toad.dive));
                    toad.pos.x = g.pos.x;
                }
                const camera = if (lash) cameraFor(&g) else play_camera.at(toad.pos.add(v(0, 1.12, -0.3)), cameraFor(&g).fovy);
                const play = try shot_scene.captureScene(renderer, &g, camera, looks, area);
                defer rl.unloadImage(play);
                phases.addImage(play, null, j);
                if (!lash) {
                    const hero_pos = g.pos;
                    g.pos = g.pos.add(v(0, 0, 12));
                    defer g.pos = hero_pos;
                    const center = toad.pos.add(v(0, 1, -0.98));
                    const side = try shot_scene.captureScene(renderer, &g, lookFrom(center.add(v(-15, 4.5, 2.6)), center, 6.35), looks, area);
                    defer rl.unloadImage(side);
                    profile.addImage(side, null, j);
                }
            }
            if (!lash) try profile.save(prefix ++ "slam-profile.png");
            try phases.save(if (lash) prefix ++ "lash-motion.png" else prefix ++ "slam-motion.png");
        }
    }
    try sheet.save(prefix ++ "actions.png");
    try captureToadAttacks(renderer, looks, area, prefix);
}

pub fn holdBeat(foe: *foe_model.Foe, beat: f32) void {
    foe.setWindupProgress(@min(1, beat));
    if (beat <= 1) return;
    foe.finishWindup();
    foe.setRecoverProgress(beat - 1);
}

pub fn captureToadAttacks(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, comptime prefix: []const u8) !void {
    var map = try map_bundle.loadBundled(map_bundle.toad_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.placeFoes(area.spawns(), area);
    const slot = try shot_scene.fixtureSpawn(.great_twinned_toad, area);
    const toad = &g.foes[slot];
    toad.hp = toad.max_hp / 2;
    const Study = struct { move: great_twinned_toad.Move, name: []const u8, frames: []const f32, hero: V };
    for ([_]Study{
        .{ .move = .slaps, .name = "slaps", .frames = &.{ 0.29, 0.37, 0.41, 0.46, 0.58, 0.68, 0.86, 0.98 }, .hero = v(1.18, 0, 2) },
        .{ .move = .lash, .name = "lash-tell", .frames = &.{ 0.095, 0.19, 0.285, 0.43, 0.54, 0.69, 0.78, 0.94 }, .hero = v(1.25, 0, 4) },
        .{ .move = .topple, .name = "topple", .frames = &.{ 0.7, 0.86, 1, 1.18, 1.24, 1.345, 1.405, 1.51, 1.57, 1.7, 1.88, 2 }, .hero = v(1.75, 0, -2.25) },
        .{ .move = .flies, .name = "flies", .frames = &.{ 0.14, 0.24, 0.54, 0.78, 0.84, 0.92, 1.08, 1.65 }, .hero = v(-2, 0, 5.65) },
    }) |study| {
        var sheet = capture_image.Sheet.init(study.frames.len, study.frames.len / 2, 440, 440);
        defer sheet.deinit();
        const backward = study.move == .topple;
        const play_frame: usize = if (backward) 4 else 2;
        const target = v(0, 1.3, if (study.move == .flies) 4.4 else if (study.move == .lash) 1.8 else if (backward) -1 else 0);
        const camera = lookFrom(target.add(v(6, 9, 14)), target, if (study.move == .flies) 11.7 else if (study.move == .lash) 9 else if (backward) 8 else 7);
        g.pos = study.hero;
        g.face = calc.dirXZ(g.pos, calc.zero);
        for (study.frames, 0..) |beat, i| {
            toad.windUp(@import("foe.zig").toadIndex(study.move));
            toad.pos = toad.home;
            if (backward) toad.pos.z -= great_twinned_toad.topple_step * calc.ease(beat, great_twinned_toad.tip_back, 1);
            holdBeat(toad, beat);
            g.time = @min(beat, 1) * toad.attack().tell + @max(beat - 1, 0) * toad.attack().recover;
            var path: [100]u8 = undefined;
            if (i == play_frame) try saveScene(renderer, &g, cameraFor(&g), looks, area, try std.fmt.bufPrint(&path, prefix ++ "{s}-play.png", .{study.name}));
            try sceneTile(&sheet, i, renderer, &g, camera, vision.noon, g.time, looks, area);
        }
        var path: [100]u8 = undefined;
        try sheet.save(try std.fmt.bufPrint(&path, prefix ++ "{s}.png", .{study.name}));
        if (study.move == .flies) {
            var cut = capture_image.Sheet.init(3, 3, 440, 440);
            defer cut.deinit();
            const beat = study.frames[play_frame];
            for ([_]f32{ 0, 0.5, 0.9 }, 0..) |share, i| {
                toad.windUp(@import("foe.zig").toadIndex(.flies));
                toad.pos = toad.home;
                holdBeat(toad, beat);
                g.time = beat * toad.attack().tell;
                toad.daze(std.math.inf(f32));
                toad.ageCuts(share * great_twinned_toad.Swarm.vanish);
                try sceneTile(&cut, i, renderer, &g, camera, vision.noon, g.time, looks, area);
            }
            toad.stun = 0;
            toad.swarm_cut = null;
            try cut.save(prefix ++ "flies-cut.png");
        }
    }
    toad.state = .chase;
    g.pos = v(1.6, 0, 0.88);
    g.face = calc.dirXZ(g.pos, toad.pos);
    const heavy = hero_action.heavy_strike;
    g.current = .{ .action = .heavy, .duration = heavy.time, .timer = heavy.time * (1 - heavy.contact) };
    g.landWeaponHit(slot, heavy.hit, @floatFromInt(heavy.damage), toad.ownBody(), g.face, .heavy_hit, area);
    var impact = capture_image.Sheet.init(4, 2, 440, 440);
    defer impact.deinit();
    const close = lookFrom(v(3, 8, 13), v(0.85, 1.2, 0), 7);
    for ([_]usize{ 3, 6, 14, 51 }, 0..) |ticks, i| {
        for (0..ticks) |_| {
            g.fx.update(sim_time.tick, area);
            g.time += sim_time.tick;
            toad.flash = @max(0, toad.flash - sim_time.tick);
            g.current.timer = @max(0, g.current.timer - sim_time.tick);
        }
        if (i == 2) try saveScene(renderer, &g, cameraFor(&g), looks, area, prefix ++ "impact-play.png");
        try sceneTile(&impact, i, renderer, &g, close, vision.noon, g.time, looks, area);
    }
    try impact.save(prefix ++ "impact.png");
}

pub fn captureBosses(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena, sheets: bool) !void {
    defer reloadFixture(renderer, area);
    for ([_]bool{ false, true }) |mother| {
        var map = try map_bundle.loadBundled(if (mother) map_bundle.lantern_fixture else map_bundle.toad_fixture);
        defer map.deinit();
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        const boss = &g.foes[0];
        boss.* = .spawn(if (mother) .mother_lantern else .great_twinned_toad, calc.zero);
        boss.face = v(0, 0, 1);
        if (mother) boss.lantern_motion = .init(boss);
        g.pos = if (mother) v(1.9, 0, 3.4) else v(-2.65, 0, 1.15);
        g.face = calc.dirXZ(g.pos, calc.zero);
        boss.state = .chase;
        const play = playing(looks);
        if (mother) {
            try capture(renderer, font, &g, vision.noon, play, "ljosa-hud.png", area);
            boss.hp = 0;
            boss.slain = 0.9;
            boss.lantern_motion.?.follow(boss);
            g.time = boss.slain.?;
            try capture(renderer, font, &g, vision.noon, play, "ljosa-last-spit.png", area);
        } else {
            try capture(renderer, font, &g, vision.noon, play, "amphis-hud.png", area);
            const heavy = hero_action.heavy_strike;
            g.landWeaponHit(0, heavy.hit, @floatFromInt(heavy.damage), boss.ownBody(), g.face, .heavy_hit, area);
            for (0..sim_time.ticksOf(0.19)) |_| g.fx.update(sim_time.tick, area);
            boss.flash = 0;
            try capture(renderer, font, &g, vision.noon, play, "amphis-impact.png", area);
            g.fx = .{};
            g.feel = .{};
        }
        if (!sheets) continue;
        g.pos = if (mother) v(0.85, 0, 5.25) else v(-2.8, 0, 3.3);
        g.face = calc.dirXZ(g.pos, calc.zero);
        boss.state = .idle;
        boss.hp = 0;
        boss.slain = 0;
        const frames = if (mother) [_]f32{ 0, 0.66, 1.21, 1.91, 3.27, 3.8, 4.26, 4.72, 5.25, 5.55, 6.1, boss_half_faded } else [_]f32{ 0, 0.24, 0.58, 0.93, 1.31, 1.71, 1.98, 2.22, 2.44, 2.63, 3.1, boss_half_faded };
        for ([_]bool{ false, true }) |close| {
            var sheet = capture_image.Sheet.init(frames.len, 4, 520, 520);
            defer sheet.deinit();
            const target = v(0, 1, if (mother) 1.32 else 0);
            const camera = if (close) lookFrom(target.add(v(2, 9, 12)), target, if (mother) 8.7 else 7) else cameraFor(&g);
            for (frames, 0..) |age, i| {
                boss.slain = age;
                if (boss.lantern_motion) |*m| m.follow(boss);
                g.time = age;
                try sceneTile(&sheet, i, renderer, &g, camera, vision.noon, age, looks, area);
            }
            try sheet.save(if (mother) (if (close) "mother-lantern-death-close.png" else "mother-lantern-death.png") else (if (close) "toad-death-close.png" else "toad-death.png"));
        }
    }
}

pub fn captureLarvae(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.lantern_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.pos = v(0, 0, 7);
    g.face = v(0, 0, -1);
    g.time = 0.6;
    const ring = [_]V{ v(0, 0, -1.6), v(1.9, 0, -0.6), v(1.7, 0, 1.3), v(0, 0, 1.9), v(-1.8, 0, 1.2), v(-2, 0, -0.7) };
    for (ring, g.foes[0..ring.len], 0..) |offset, *foe, i| {
        foe.* = .spawn(.larva, g.pos.add(offset));
        foe.face = calc.dirXZ(foe.pos, g.pos);
        foe.state = .chase;
        foe.idle_weight = 0;
        foe.pace = 1;
        foe.stride = @as(f32, @floatFromInt(i)) * 1.3;
    }
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "larva-play.png");
    const stages = [_]struct { state: @FieldType(foe_model.Foe, "state"), at: f32, slain: ?f32 = null }{
        .{ .state = .idle, .at = 0 },    .{ .state = .windup, .at = 0.35 }, .{ .state = .windup, .at = 0.75 },           .{ .state = .windup, .at = 0.92 },
        .{ .state = .recover, .at = 0 }, .{ .state = .stunned, .at = 0 },   .{ .state = .chase, .at = 0, .slain = 0.2 }, .{ .state = .chase, .at = 0, .slain = 1.2 },
    };
    const views = [_]f32{ 0, 0.9, 2.2 };
    var beats = capture_image.Sheet.init(stages.len * views.len, stages.len, 360, 360);
    defer beats.deinit();
    g.clearFoes();
    const at = g.pos.add(v(0, 0, -2.4));
    for (views, 0..) |yaw, row| for (stages, 0..) |stage, column| {
        g.foes[0] = .spawn(.larva, at);
        const foe = &g.foes[0];
        foe.face = arena.facingOf(std.math.radiansToDegrees(yaw));
        foe.state = stage.state;
        foe.slain = stage.slain;
        if (stage.slain != null) foe.hp = 0;
        if (stage.state == .windup) foe.setWindupProgress(stage.at);
        if (stage.state == .recover) foe.setRecoverProgress(stage.at);
        if (stage.state == .stunned) foe.stun = 0.5 * foe.stunThreshold();
        const target = at.add(v(0, 0.35, 0));
        try sceneTile(&beats, row * stages.len + column, renderer, &g, play_camera.at(target, 2.3), vision.noon, g.time, looks, area);
    };
    try beats.save("larva-beats.png");
}

pub fn captureMotherLantern(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.lantern_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const at = calc.zero;
    g.foes[0] = .spawn(.mother_lantern, at);
    g.pos = v(-1.1, 0, 3.4);
    g.face = calc.dirXZ(g.pos, at);
    g.time = 0.6;
    try saveScene(renderer, &g, cameraFor(&g), looks, area, "mother-lantern-play.png");
    const stands = [_]V{ v(0.6, 0, 5.4), v(5.4, 0, 1.2), v(-0.6, 0, -5.4), v(-5.4, 0, 1.2) };
    var around = capture_image.Sheet.init(stands.len, 2, 800, 800);
    defer around.deinit();
    g.foes[0].face = v(0, 0, 1);
    g.foes[0].lantern_motion = .init(&g.foes[0]);
    for (stands, 0..) |stand, i| {
        g.pos = stand;
        g.face = calc.dirXZ(stand, at);
        for (0..sim_time.ticksOf(2)) |_| g.advanceFoe(&g.foes[0], area);
        try sceneTile(&around, i, renderer, &g, cameraFor(&g), vision.noon, g.time, looks, area);
    }
    try around.save("mother-lantern-play-around.png");
    g.pos = stands[1];
    g.face = calc.dirXZ(g.pos, at);
    const turner = &g.foes[0];
    turner.* = .spawn(.mother_lantern, at);
    turner.lantern_motion = .init(turner);
    const start = calc.yawOf(turner.face);
    var spun: usize = 0;
    const turn_frames = 8;
    var turning = capture_image.Sheet.init(turn_frames, 4, 640, 640);
    defer turning.deinit();
    const legs_view = lookFrom(at.add(v(3, 9, 7)), at.add(v(0, 0.6, 0)), 7);
    for (0..turn_frames) |i| {
        const ticks = if (i == 0) sim_time.ticksOf(0.5) else 4;
        for (0..ticks) |_| {
            spun += 1;
            turner.face = calc.heading(start + @import("mother_lantern_ai.zig").turn_rate * sim_time.tick * @as(f32, @floatFromInt(spun)), 0);
            turner.lantern_motion.?.follow(turner);
        }
        try sceneTile(&turning, i, renderer, &g, legs_view, vision.noon, g.time, looks, area);
    }
    try turning.save("mother-lantern-turn.png");
    g.pos = v(-1.1, 0, 3.4);
    g.face = calc.dirXZ(g.pos, at);
    g.foes[0] = .spawn(.mother_lantern, at);
    const target = at.add(v(0, 3.1, 0));
    const views = [_]V{ v(4.5, 5, 14), v(0, 2.5, 15), v(15, 3.5, 1.5), v(-7, 6, -13) };
    var sheet = capture_image.Sheet.init(views.len, 2, 800, 800);
    defer sheet.deinit();
    for (views, 0..) |view, i| {
        try sceneTile(&sheet, i, renderer, &g, lookFrom(target.add(view), target, 8.6), vision.noon, g.time, looks, area);
    }
    try sheet.save("mother-lantern-model.png");
    try captureAntennae(renderer, &g, looks, area);
}

fn captureAntennae(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const hero = v(0.8, 0, 4.6);
    const focus = v(0, 3, 0.8);
    const view = lookFrom(focus.add(play_camera.offset), focus, 11);
    const clocks = [_]f32{ 0.02, 0.08, 0.16, 0.24, 0.9, 1.6, 2.4, 3.4 };
    var resting = capture_image.Sheet.init(clocks.len, 4, 640, 560);
    defer resting.deinit();
    const f = &g.foes[0];
    f.face = calc.dirXZ(f.pos, hero);
    f.lantern_motion = .init(f);
    g.pos = hero;
    for (clocks, 0..) |clock, i| {
        f.lantern_motion.?.clock = clock;
        try sceneTile(&resting, i, renderer, g, view, vision.noon, g.time, looks, area);
    }
    try resting.save("mother-lantern-antennae-rest.png");
    const beats = [_]LanternBeat{
        .{ .move = .snap, .at = 0.5 },
        .{ .move = .sweep, .at = 0.5 },
        .{ .move = .sweep, .at = 0.85 },
        .{ .move = .stab, .at = 0.6 },
        .{ .move = .flash, .at = 0.9 },
        .{ .move = .spit, .at = 0.05, .after = true },
        .{ .move = .threads, .at = 0.6 },
        .{ .move = .rouse, .at = 0.8 },
    };
    var acting = capture_image.Sheet.init(beats.len, 4, 640, 560);
    defer acting.deinit();
    for (beats, 0..) |beat, i| {
        try playLantern(g, beat, hero, area);
        try sceneTile(&acting, i, renderer, g, view, vision.noon, g.time, looks, area);
    }
    try acting.save("mother-lantern-antennae.png");
}

pub const LanternBeat = struct {
    move: ?mother_lantern.Move,
    at: f32,
    after: bool = false,

    fn reached(beat: LanternBeat, g: *const sim.Game) bool {
        const foe = &g.foes[0];
        const wanted: foe_model.FoeState = if (beat.after) .recover else .windup;
        return foe.state == wanted and foe.lanternMove() == beat.move and
            (if (beat.after) foe.recoverProgress() else foe.attackProgress()) >= beat.at;
    }
};

pub fn playLantern(g: *sim.Game, beat: LanternBeat, hero: V, area: *arena.Arena) !void {
    g.clearFoes();
    g.foes[0] = .spawn(.mother_lantern, calc.zero);
    const foe = &g.foes[0];
    g.pos = hero;
    g.face = calc.dirXZ(hero, foe.pos);
    g.current = .{};
    g.velocity = calc.zero;
    g.feel = .{};
    g.fx = .{};
    g.traveler.ailments = .{};
    g.traveler.hp = g.traveler.stats.maxHp();
    foe.face = v(0, 0, 1);
    foe.lantern_motion = .init(foe);
    foe.face = calc.dirXZ(foe.pos, hero);
    foe.state = .chase;
    const move = beat.move orelse {
        foe.state = .stunned;
        foe.stun = foe.stunThreshold();
        for (0..60) |_| g.update(.{}, area);
        return;
    };
    foe.lantern_motion.?.mark = hero;
    foe.windUpMove(mother_lantern.Move, move);
    try shot_scene.waitForTicks(g, area, 2000, beat, LanternBeat.reached, error.MissingLanternBeat);
}

pub const LanternScene = struct { move: ?mother_lantern.Move = null, at: f32 = 0, after: bool = false, hero: V, wait: f32 = 0, stage: enum { none, spat, pooled, glinting, falling, hanging, catching, rooted, releasing, fading } = .none };

pub fn stageLantern(g: *sim.Game, scene: LanternScene, area: *arena.Arena) !void {
    g.hazards = .{};
    const move: mother_lantern.Move = scene.move orelse .snap;
    try playLantern(g, .{ .move = move, .at = scene.at, .after = scene.after }, scene.hero, area);
    const foe = &g.foes[0];
    const h = &g.hazards;
    const hazards = hazard_model;
    switch (scene.stage) {
        .none => {},
        .spat => {
            for (0..sim_time.ticksOf(scene.wait)) |_| g.update(.{}, area);
        },
        .pooled, .fading => {
            const source = @import("game_foes.zig").hazardSource(&g.foes, foe);
            h.pool(g.pos.add(v(1.5, 0, 0.6)), 1.3, source);
            h.pool(g.pos.add(v(-0.4, 0, 0.1)), 4.1, source);
            for (h.puddles.slice()) |*puddle| puddle.age = if (scene.stage == .fading) hazards.Puddle.life - 0.45 * hazards.Puddle.fade else 1;
        },
        .glinting, .falling, .hanging => {
            g.hangThreads(foe, area);
            for (h.threads.slice()) |*thread| thread.age = switch (scene.stage) {
                .glinting => 0.7,
                .falling => hazards.Thread.glint + 0.75 * hazards.Thread.fall,
                else => 3,
            };
        },
        .catching, .rooted, .releasing => {
            g.hangThreads(foe, area);
            for (h.threads.slice()) |*thread| thread.age = 3;
            const frames = if (scene.stage == .catching) sim_time.ticksOf(0.06) else 30;
            for (0..frames) |i| g.update(.{ .attack = i == 26 }, area);
            if (scene.stage == .releasing) {
                h.tear();
                for (0..sim_time.ticksOf(0.14)) |_| g.update(.{}, area);
            }
        },
    }
}

pub const LanternSheet = struct {
    phase: f32,
    name: []const u8,

    fn pair(comptime subject: []const u8) [2]LanternSheet {
        const base = "mother-lantern-" ++ subject;
        return .{
            .{ .phase = vision.noon, .name = base ++ ".png" },
            .{ .phase = vision.midnight, .name = base ++ "-night.png" },
        };
    }

    fn init(count: usize) capture_image.Sheet {
        return capture_image.Sheet.init(count, 4, 560, 560);
    }

    fn resetSight(g: *sim.Game, area: *arena.Arena) void {
        g.vision.deinit();
        g.vision.bounds = .forGround(area.groundMap());
    }

    fn prepareSight(look: LanternSheet, g: *sim.Game, area: *arena.Arena) void {
        resetSight(g, area);
        if (look.phase == vision.noon) g.vision.revealAll() else driver.prime(g, look.phase, area);
    }

    fn capture(look: LanternSheet, sheet: *capture_image.Sheet, i: usize, renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
        look.prepareSight(g, area);
        try sceneTile(sheet, i, renderer, g, cameraFor(g), look.phase, g.time, looks, area);
    }
};

test "Lantern sheet keeps blindness at night and reveals the noon study" {
    var map = try map_bundle.loadBundled(map_bundle.lantern_fixture);
    defer map.deinit();
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    try playLantern(&g, .{ .move = .flash, .at = 0.3, .after = true }, lantern_near, area);
    const pair = LanternSheet.pair("beats");
    pair[1].prepareSight(&g, area);
    try std.testing.expectApproxEqAbs(vision.blind_radius, g.vision.reach, 0.00001);
    pair[0].prepareSight(&g, area);
    try std.testing.expect(g.vision.everything);
}

pub fn captureLanternHazards(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const far = v(0.8, 0, 6.2);
    const scenes = [_]LanternScene{
        .{ .move = .spit, .at = 0.35, .hero = far },                                              .{ .move = .spit, .at = 0.82, .hero = far },                 .{ .move = .spit, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.2 }, .{ .move = .spit, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.8 },
        .{ .hero = far, .stage = .pooled },                                                       .{ .hero = far, .stage = .fading },                          .{ .move = .brood, .at = 0.5, .hero = far },                                            .{ .move = .brood, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.5 },
        .{ .move = .brood, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.75 }, .{ .move = .threads, .at = 0.7, .hero = far },               .{ .hero = far, .stage = .glinting },                                                   .{ .hero = far, .stage = .falling },
        .{ .hero = far, .stage = .hanging },                                                      .{ .hero = far, .stage = .catching },                        .{ .hero = far, .stage = .rooted },                                                     .{ .hero = far, .stage = .releasing },
        .{ .move = .flash, .at = 0.25, .after = true, .hero = far },                              .{ .move = .flash, .at = 0.37, .after = true, .hero = far }, .{ .move = .rouse, .at = 0.2, .hero = far },                                            .{ .move = .rouse, .at = 0.8, .hero = far },
    };
    for (LanternSheet.pair("hazards")) |look| {
        var sheet = LanternSheet.init(scenes.len);
        defer sheet.deinit();
        for (scenes, 0..) |scene, i| {
            try stageLantern(g, scene, area);
            try look.capture(&sheet, i, renderer, g, looks, area);
        }
        try sheet.save(look.name);
    }
    const close = [_]LanternScene{
        .{ .move = .spit, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.2 }, .{ .move = .spit, .at = 0.0, .after = true, .hero = far, .stage = .spat, .wait = 0.8 },
        .{ .hero = far, .stage = .pooled },                                                     .{ .hero = far, .stage = .rooted },
    };
    var sheet = capture_image.Sheet.init(close.len, 2, 800, 800);
    defer sheet.deinit();
    for (close, 0..) |scene, i| {
        try stageLantern(g, scene, area);
        g.vision.revealAll();
        const target = if (g.hazards.gobs.len != 0) g.hazards.gobs.get(0).pos() else g.pos.add(v(0.3, 0.9, 0));
        try sceneTile(&sheet, i, renderer, g, play_camera.at(target, 3), vision.noon, g.time, looks, area);
    }
    try sheet.save("mother-lantern-goo.png");
    g.hazards = .{};
}

pub fn captureHatching(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const larva = @import("larva.zig");
    const shares = [_]f32{ 0.06, 0.17, 0.3, 0.42, 0.54, 0.66, 0.77, 0.9 };
    var sheet = LanternSheet.init(2 * shares.len);
    defer sheet.deinit();
    for ([_]bool{ true, false }, 0..) |close, half| {
        try stageLantern(g, .{ .move = .brood, .at = 0, .after = true, .hero = v(0.4, 0, 6.2) }, area);
        g.vision.revealAll();
        const first = for (&g.foes) |*foe| {
            if (foe.kind == .larva and foe.hp != 0) break foe;
        } else return error.MissingLarva;
        for (shares, 0..) |share, i| {
            for (0..sim_time.ticksOf(larva.hatch_time) + 1) |_| {
                if (first.hatch <= (1 - share) * larva.hatch_time) break;
                g.pos = v(0.4, 0, 6.2);
                g.update(.{}, area);
            } else return error.MissingHatchBeat;
            g.vision.revealAll();
            const target = v(first.pos.x, 0.4, first.pos.z - 0.2);
            try sceneTile(&sheet, half * shares.len + i, renderer, g, if (close) play_camera.at(target, 4) else play_camera.at(v(0, 0.5, 2.6), 9), vision.noon, g.time, looks, area);
        }
    }
    try sheet.save("mother-lantern-hatching.png");
    g.hazards = .{};
}

pub fn captureLanternRocks(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const tough = v(-5.2, 0, 5.2);
    const weak = v(5.0, 0, 5.9);
    const scenes = [_]struct { hero: V, flashes: u8 = 0, wait: f32 = 0 }{
        .{ .hero = tough }, .{ .hero = tough, .flashes = 1, .wait = 0.1 }, .{ .hero = tough, .flashes = 1, .wait = 0.7 }, .{ .hero = tough, .flashes = 1, .wait = 3 },
        .{ .hero = weak },  .{ .hero = weak, .flashes = 1, .wait = 0.08 }, .{ .hero = weak, .flashes = 1, .wait = 0.35 }, .{ .hero = weak, .flashes = 1, .wait = 1.2 },
    };
    for (LanternSheet.pair("rocks")) |look| {
        var sheet = LanternSheet.init(scenes.len);
        defer sheet.deinit();
        for (scenes, 0..) |scene, i| {
            area.resetBoulders();
            g.fx = .{};
            try playLantern(g, .{ .move = .flash, .at = 0.5, .after = true }, scene.hero, area);
            g.traveler.ailments.blinded = .{};
            for (0..scene.flashes) |_| g.crackRocks(&g.foes[0], area);
            for (0..sim_time.ticksOf(scene.wait)) |_| {
                _ = area.advanceBoulders(null, sim_time.tick);
                g.fx.update(sim_time.tick, area);
            }
            try look.capture(&sheet, i, renderer, g, looks, area);
        }
        try sheet.save(look.name);
    }
    area.resetBoulders();
    g.fx = .{};
}

pub fn captureLanternRest(renderer: *lighting.Renderer, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const hero = v(0.6, 0, 4.6);
    const scenes = [_]struct { age: f32, slain: bool = false }{
        .{ .age = 0 },                  .{ .age = mother_lantern.toil_peak }, .{ .age = 3.6 },                .{ .age = 8 },
        .{ .age = 0.3, .slain = true }, .{ .age = 1.2, .slain = true },       .{ .age = 2.6, .slain = true }, .{ .age = boss_half_faded, .slain = true },
    };
    for (LanternSheet.pair("rest")) |look| {
        var sheet = LanternSheet.init(scenes.len);
        defer sheet.deinit();
        for (scenes, 0..) |scene, i| {
            try playLantern(g, .{ .move = .snap, .at = 0 }, hero, area);
            const foe = &g.foes[0];
            for ([_]V{ v(2.6, 0, 1.6), v(-2.7, 0, 1.3), v(-1.6, 0, 2.9) }, 1..) |at, slot| {
                g.foes[slot] = .spawn(.larva, at);
                g.foes[slot].face = calc.dirXZ(at, hero);
            }
            foe.state = .idle;
            foe.timer = 0;
            foe.lantern_motion = .init(foe);
            const m = &foe.lantern_motion.?;
            if (scene.slain) {
                foe.hp = 1;
                g.landWeaponHit(0, hero_action.light_strike.hit, 200, foe.ownBody(), v(0, 0, 1), .hit, area);
                for (0..sim_time.ticksOf(scene.age)) |_| g.update(.{}, area);
            } else {
                m.clock = mother_lantern.toil_period * @ceil(m.clock / mother_lantern.toil_period);
                m.toil = 1;
                for (0..sim_time.ticksOf(scene.age) + 1) |_| {
                    m.follow(foe);
                    g.time += sim_time.tick;
                }
            }
            try look.capture(&sheet, i, renderer, g, looks, area);
        }
        try sheet.save(look.name);
    }
    g.hazards = .{};
}

pub fn captureLanternFight(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.lantern_fixture);
    defer map.deinit();
    map.climate = .clear;
    var g = try sceneOn(renderer, &map, area, false);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.weather = .{};
    const near = lantern_near;
    const beats = [_]LanternBeat{
        .{ .move = .snap, .at = 0.2 },                  .{ .move = .snap, .at = 0.5 },                 .{ .move = .snap, .at = 0.8 },                 .{ .move = .snap, .at = 0.96 },
        .{ .move = .sweep, .at = 0.3 },                 .{ .move = .sweep, .at = 0.56 },               .{ .move = .sweep, .at = 0.8 },                .{ .move = .sweep, .at = 0.95 },
        .{ .move = .stab, .at = 0.4 },                  .{ .move = .stab, .at = 0.76 },                .{ .move = .stab, .at = 0.95 },                .{ .move = .stab, .at = 0.2, .after = true },
        .{ .move = .flash, .at = 0.1 },                 .{ .move = .flash, .at = 0.36 },               .{ .move = .flash, .at = 0.75 },               .{ .move = .flash, .at = 0.98 },
        .{ .move = .flash, .at = 0.05, .after = true }, .{ .move = .flash, .at = 0.5, .after = true }, .{ .move = .flash, .at = 0.9, .after = true }, .{ .move = null, .at = 0 },
    };
    for (LanternSheet.pair("beats")) |look| {
        var sheet = LanternSheet.init(beats.len);
        defer sheet.deinit();
        for (beats, 0..) |beat, i| {
            try playLantern(&g, beat, if (beat.move == .stab) v(0.4, 0, 3.4) else near, area);
            try look.capture(&sheet, i, renderer, &g, looks, area);
        }
        try sheet.save(look.name);
    }
    try captureLanternBlood(renderer, font, &g, looks, area);
    try captureLanternHazards(renderer, &g, looks, area);
    try captureHatching(renderer, &g, looks, area);
    try captureLanternRocks(renderer, &g, looks, area);
    try captureLanternRest(renderer, &g, looks, area);
    const play = playing(looks);
    inline for (lantern_shots) |shot| {
        try playLantern(&g, shot.beat, shot.at, area);
        LanternSheet.resetSight(&g, area);
        g.foes[0].hp -= 300;
        g.foes[0].stun = 0.4 * g.foes[0].stunThreshold();
        try capture(renderer, font, &g, vision.midnight, play, shot.name, area);
    }
    inline for (.{ false, true }) |pad| {
        g.target = .{ .foe = 0 };
        g.target_tail = pad;
        try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, pad, if (pad) "mother-lantern-tail-pad.png" else "mother-lantern-body-keyboard.png", area);
    }
}

pub fn captureLanternBlood(renderer: *lighting.Renderer, font: rl.Font, g: *sim.Game, looks: Looks, area: *arena.Arena) !void {
    const hero = lantern_near;
    try playLantern(g, .{ .move = .flash, .at = 0.3, .after = true }, hero, area);
    g.traveler.ailments = .{};
    LanternSheet.resetSight(g, area);
    driver.prime(g, vision.noon, area);
    g.feel = .{};
    g.fx = .{};
    const f = &g.foes[0];
    var bodies = f.contacts();
    var wounds = std.BoundedArray(Contact, 2){};
    var parts = std.EnumSet(Contact.Part){};
    while (bodies.next()) |body| if ((body.part == .weak or body.part == .body) and !parts.contains(body.part)) {
        parts.insert(body.part);
        wounds.appendAssumeCapacity(body);
    };
    for (wounds.constSlice()) |wound| g.landWeaponHit(0, hero_action.light_strike.hit, 4, wound, calc.dirXZ(hero, f.pos), .hit, area);
    const play = playing(looks);
    const close = lookFrom(f.pos.add(v(2.2, 3.2, 6.2)), f.pos.add(v(0, 0.6, 1.8)), 4.2);
    inline for (.{ 0.12, 1.4 }, .{ "mother-lantern-blood.png", "mother-lantern-blood-pooled.png" }, .{ "mother-lantern-blood-close.png", "mother-lantern-blood-pooled-close.png" }) |wait, name, near| {
        for (0..sim_time.ticksOf(wait)) |_| g.update(.{}, area);
        try capture(renderer, font, g, vision.noon, play, name, area);
        try saveScene(renderer, g, close, looks, area, near);
    }
}

pub fn captureToadWeather(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.intro_map);
    defer map.deinit();
    const toad = map.placements.items[editor.firstOfKind(map.placements.items, .great_twinned_toad) orelse return error.MissingToad];
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.pos = area.grounded(v(toad.x - 1.7, 0, toad.z + 2.6));
    g.face = calc.dirXZ(g.pos, v(toad.x, 0, toad.z));
    g.weather = .forArea(area, shot_scene.weather_seed);
    inline for (.{ vision.noon, vision.midnight }, .{ "toad-rain.png", "toad-moonbeams.png" }) |phase, name| {
        driver.prime(&g, phase, area);
        g.local_weather.advance(4, g.pos, g.weather, area.weatherAt(g.pos, g.local_weather.night));
        try capture(renderer, font, &g, phase, playing(looks), name, area);
    }
}
