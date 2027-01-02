const SceneView = @import("scene_view.zig").View;
const World = @import("world.zig").World;
const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const pixels_per_unit = @import("mesh_study.zig").pixels_per_unit;
const placement = @import("placement.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const play_camera = @import("play_camera.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const hero_model = @import("hero.zig");
const firebomb = @import("firebomb.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const workers = @import("workers.zig");
const frame_watch = @import("frame_watch.zig");
const slime = @import("slime.zig");
const golem = @import("golem.zig");
const centipede = @import("twinned_centipede.zig");
const melee = @import("melee.zig");
const stone_art = @import("stone_art.zig");
const figure_pose = @import("figure_pose.zig");
const effect_layer = @import("effect_layer.zig");
const swipe_trail = @import("swipe_trail.zig");
const effect_visibility = @import("effect_visibility.zig");
const scamper = @import("scamper.zig");
const fungal_art = @import("fungal_hazard_art.zig");
const fissure_art = @import("fissure_art.zig");
const hero_action = @import("hero_action.zig");
const wardrobe = @import("wardrobe.zig");
const foe_model = @import("foe.zig");
const cave = @import("cave.zig");
const foe_kind = @import("foe_kind.zig");
const progression = @import("progression.zig");

const Layer = effect_layer.Layer;
const trail_segments = swipe_trail.trail_segments;
const appendFoeSwooshes = swipe_trail.appendFoeSwooshes;
const FoePose = figure_pose.FoePose;
const LampFace = @import("scene_view.zig").LampFace;
const Props = stone_art.Props;
const V = rl.Vector3;
const v = V.init;

const tau: f32 = std.math.tau;
const canvas = @import("canvas.zig");
const height = canvas.height;
const f = calc.number;

const grove_mesh = @import("grove.zig");
const Scenery = @import("grove_chunks.zig").Chunks;
const ground_art = @import("ground_art.zig");

pub const Pass = enum { view, sun };

pub fn passView(scene: Props) SceneView {
    if (!scene.cull) return .all;
    return .of(rl.gl.rlGetMatrixProjection().m15 == 1, render_target.activeViewProjection());
}

pub fn world(grove: *const Scenery, view: SceneView, pass: Pass, shader: rl.Shader, scene: Props) void {
    // Raylib's untextured triangles inherit the last UV, including during shadow passes.
    rl.gl.rlTexCoord2f(0, 0);
    drawWorldCasters(grove, view, pass == .sun, shader, scene);
}

fn drawWorldCasters(grove: *const Scenery, view: SceneView, casting: bool, shader: rl.Shader, scene: Props) void {
    ground_art.ground(scene.ground, view, shader);
    stone_art.drawGateway(view, shader, scene);
    grove.draw(shader, view, if (casting) .static_shadows else .scene);
}

fn playOutline(bounds: paper.Bounds, body: *const paper.Mesh, membrane: *const paper.Mesh) ![4]f32 {
    const up = v(play_camera.offset.y, play_camera.offset.z, 0).normalize();
    var edge: [4]f32 = @splat(-std.math.inf(f32));
    try std.testing.expect(body.vertices.items.len > 0 and !body.out_of_memory and !membrane.out_of_memory);
    for ([_]*const paper.Mesh{ body, membrane }) |mesh| {
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(bounds.contains(vertex.p));
            const y = vertex.p.dotProduct(up);
            const x = vertex.p.z;
            for (&edge, [_]f32{ x, -x, y, -y }) |*limit, value| limit.* = @max(limit.*, value);
        }
    }
    return edge;
}

const FoeStudy = struct {
    area: *arena.Arena,
    g: game.Game,
    actors: Actors = .none,
    body: paper.Mesh = .{},
    membrane: paper.Mesh = .{},

    fn init() !FoeStudy {
        const area = try arena.testArena();
        var study = FoeStudy{ .area = area, .g = game.Game.fresh(area) };
        study.g.vision.everything = true;
        return study;
    }

    fn deinit(study: *FoeStudy) void {
        study.membrane.deinit();
        study.body.deinit();
        study.actors.deinit();
        study.g.deinit();
        study.area.destroy();
    }

    fn outline(study: *FoeStudy) ![4]f32 {
        study.actors.prepare(&study.g, .{}, study.area);
        const actor = study.actors.foes[0].?;
        actor.pose.dress(.{}, &study.body, &study.membrane);
        return playOutline(actor.bounds, &study.body, &study.membrane);
    }

    fn center(study: *const FoeStudy) V {
        return study.actors.foes[0].?.bounds.center;
    }
};

test "every foe finishes a signature move within its posed bounds" {
    const Study = @import("mesh_study.zig").SizedStudy("finishes", 640, 576);
    var frames = try Study.open("REVERIE_FINISH_FRAMES", calc.zero);
    defer if (frames) |*s| s.deinit();
    var study = try FoeStudy.init();
    defer study.deinit();
    const kinds = std.enums.values(foe_kind.Kind);
    for (kinds) |kind| {
        errdefer std.debug.print("finishing {s}\n", .{@tagName(kind)});
        const foe = &study.g.foes[0];
        foe.* = .spawn(kind, calc.zero);
        foe.face = v(-0.6, 0, 0.8);
        foe.initMotion(study.area);
        if (foe.centipede_motion) |*motion| motion.enter(.surface);
        if (kind == .skeleton_warrior) foe.shield_hp = 0;
        foe.blow = switch (kind) {
            .golem => foe_model.GolemBlow.slam.index(),
            .mother_lantern => foe_model.blowIndex(@import("mother_lantern.zig").Move, .spit),
            .great_twinned_toad => foe_model.blowIndex(@import("great_twinned_toad.zig").Move, .slam),
            .sporeling => foe_model.blowIndex(@import("sporeling.zig").Move, .bonk),
            .skeleton_warrior => foe_model.blowIndex(@import("skeleton_warrior.zig").Move, .smash),
            .fire_imp => foe_model.blowIndex(@import("fire_imp.zig").Move, .throw),
            .mimic => foe_model.blowIndex(@import("mimic.zig").Move, .bite),
            .quayside_scavenger => foe_model.blowIndex(@import("quayside_scavenger.zig").Move, .swallow),
            .fungal_oaf => foe_model.blowIndex(@import("fungal_brawler.zig").Move, .pound),
            .fungal_ravager => foe_model.blowIndex(@import("fungal_brawler.zig").Move, .second_cross),
            .fungal_devourer => foe_model.blowIndex(@import("fungal_devourer.zig").Move, .headbutt),
            .bandit_lord => foe_model.blowIndex(@import("bandit.zig").LordMove, .fissure),
            .bandit_cutthroat => foe_model.blowIndex(@import("bandit.zig").KnifeMove, .cross),
            .pib, .slime, .slime_half, .slime_quarter, .regal_slime, .bloat, .spine_spitter, .twinned_centipede, .larva, .corruptor, .split_morel, .fungal_warden, .fungal_shambler, .bandit_crossbowman => 0,
        };
        foe.state = .windup;
        foe.setWindupProgress(1);
        if (foe.fungal_motion) |*m| m.follow(foe);
        if (foe.lantern_motion) |*m| m.follow(foe);
        if (kind != .bloat) foe.finishWindup();
        var first: [4]f32 = undefined;
        var travel: f32 = 0;
        for ([_]f32{ 0, 0.15, 0.30, 0.47, 0.68, 1 }) |t| {
            if (kind == .bloat) foe.setWindupProgress(t) else foe.setRecoverProgress(t);
            if (foe.fungal_motion) |*m| m.follow(foe);
            if (foe.lantern_motion) |*m| m.follow(foe);
            const edge = try study.outline();
            if (t == 0) first = edge;
            for (first, edge) |a, b| travel = @max(travel, @abs(a - b));
            if (frames) |*s| {
                if (t == 0) {
                    const lead: f32 = switch (kind) {
                        .golem, .mother_lantern => 1.55,
                        else => 0,
                    };
                    s.frame(study.center().add(v(0, 0, lead)));
                }
                try s.add(&.{ &study.body, &study.membrane }, kind == kinds[kinds.len - 1] and t == 1);
            }
        }
        try std.testing.expect(travel * pixels_per_unit > 3);
    }
}

test "fungal fidgets move the outline at rest and leave the attack alone" {
    const Study = @import("mesh_study.zig").SizedStudy("fidgets", 320, 288);
    var frames = try Study.open("REVERIE_FIDGET_FRAMES", calc.zero);
    defer if (frames) |*s| s.deinit();
    var study = try FoeStudy.init();
    defer study.deinit();
    const kinds = [_]foe_kind.Kind{ .sporeling, .split_morel, .fungal_devourer, .fungal_oaf, .fungal_ravager };
    for (kinds) |kind| {
        errdefer std.debug.print("idle {s}\n", .{@tagName(kind)});
        const foe = &study.g.foes[0];
        foe.* = .spawn(kind, calc.zero);
        foe.face = v(-0.8, 0, 0.6);
        foe.initMotion(study.area);
        foe.calm_weight = 1;
        var peak: f32 = 0;
        for (0..6) |i| {
            study.g.time = 0.7 + 0.2 * f(i);
            foe.idle_weight = 0;
            const rest = try study.outline();
            foe.idle_weight = 1;
            const edge = try study.outline();
            var delta: f32 = 0;
            for (rest, edge) |a, b| delta = @max(delta, @abs(a - b));
            if (i == 0 or i == 5) try std.testing.expect(delta < 0.001);
            peak = @max(peak, delta);
            if (frames) |*s| {
                if (i == 0) s.frame(study.center());
                try s.add(&.{ &study.body, &study.membrane }, kind == kinds[kinds.len - 1] and i == 5);
            }
        }
        try std.testing.expect(peak * pixels_per_unit > 2);
        foe.pace = 0.5;
        try std.testing.expectEqual(@as(f32, 0.5), foe.fidgetWeight());
        foe.state = .windup;
        var weight = foe.fidgetWeight();
        try std.testing.expectEqual(@as(f32, 0.5), weight);
        while (weight > 0) {
            foe.easeRest(foe.idleBlend(), foe.calmBlend(), foe.patrolBlend());
            try std.testing.expect(foe.fidgetWeight() < weight and weight - foe.fidgetWeight() < 0.05);
            weight = foe.fidgetWeight();
        }
    }
}

test "resting gestures stay within bounds and leave sleeping ears and shells still" {
    const Study = @import("mesh_study.zig").SizedStudy("resting", 240, 240);
    var frames = try Study.open("REVERIE_RESTING_FRAMES", calc.zero);
    defer if (frames) |*s| s.deinit();
    var study = try FoeStudy.init();
    defer study.deinit();
    const foe = &study.g.foes[0];
    const kinds = [_]foe_kind.Kind{ .pib, .bloat, .spine_spitter, .larva, .fire_imp, .quayside_scavenger };
    for (kinds) |kind| {
        errdefer std.debug.print("resting {s}\n", .{@tagName(kind)});
        foe.* = .spawn(kind, calc.zero);
        foe.face = v(-0.8, 0, 0.6);
        var first: [4]f32 = undefined;
        var travel: f32 = 0;
        for (0..6) |i| {
            study.g.time = (if (kind == .fire_imp) @as(f32, 1.1) else 0.7) + 0.2 * f(i);
            const edge = try study.outline();
            if (i == 0) first = edge;
            for (first, edge) |a, b| travel = @max(travel, @abs(a - b));
            if (frames) |*s| {
                if (i == 0) s.frame(study.center());
                try s.add(&.{ &study.body, &study.membrane }, kind == kinds[kinds.len - 1] and i == 5);
            }
        }
        try std.testing.expect(travel * pixels_per_unit > 1);
    }
    foe.* = .spawn(.pib, calc.zero);
    const first = figure_pose.pibPose(foe.*, 0.93, study.area).ears;
    const second = figure_pose.pibPose(foe.*, 1.09, study.area).ears;
    try std.testing.expect(first[0] > 0.9 and first[1] == 0 and second[1] > 0.9 and second[0] < 0.3);
    foe.sleep_weight = 1;
    try std.testing.expectEqual([2]f32{ 0, 0 }, figure_pose.pibPose(foe.*, 0.93, study.area).ears);
    foe.* = .spawn(.spine_spitter, calc.zero);
    try std.testing.expect(foe.spitterPose(1.04).fidget > 0.5 and foe.spitterPose(1.42).fidget < 0);
    const rise = foe.spitterPose(3.4);
    try std.testing.expect(rise.fidget > 0.13 and foe.spitterPose(4.65).fidget < -0.13);
    foe.sleep_weight = 0.5;
    try std.testing.expectEqual(0.5 * rise.fidget, foe.spitterPose(3.4).fidget);
    foe.sleep_weight = 1;
    try std.testing.expectEqual(@as(f32, 0), foe.spitterPose(1.04).fidget);
    try std.testing.expectEqualDeep(foe.spitterPose(1.04), foe.spitterPose(3.4));
}

test "every foe has motion at rest or stays concealed" {
    const sim = @import("sim_time.zig");
    const Study = @import("mesh_study.zig").SizedStudy("idles", 640, 576);
    var frames = try Study.open("REVERIE_IDLE_FRAMES", calc.zero);
    defer if (frames) |*s| s.deinit();
    var study = try FoeStudy.init();
    defer study.deinit();
    const kinds = std.enums.values(foe_kind.Kind);
    const samples = [_]f32{ 0, 0.65, 1.10, 1.90, 3.45, 4.60 };
    for (kinds) |kind| {
        const foe = &study.g.foes[0];
        foe.* = .spawn(kind, calc.zero);
        foe.face = v(-0.8, 0, 0.6);
        foe.initMotion(study.area);
        if (kind == .twinned_centipede) {
            try std.testing.expect(foe.buried() and foe.bodyShown() == 0);
            continue;
        }
        var first: [4]f32 = undefined;
        var travel: f32 = 0;
        errdefer std.debug.print("idle {s}, {d:.2} px\n", .{ @tagName(kind), travel * pixels_per_unit });
        var elapsed: usize = 0;
        for (samples, 0..) |time, i| {
            const now = sim.ticksOf(time);
            @import("shot_foes.zig").advanceIdleRig(foe, now - elapsed);
            elapsed = now;
            study.g.time = time;
            const edge = try study.outline();
            if (i == 0) first = edge;
            for (edge, first) |a, b| travel = @max(travel, @abs(a - b));
            if (kind == .great_twinned_toad) {
                for (study.body.vertices.items) |vertex| {
                    if (vertex.arm < 0) travel = @max(travel, @import("foliage.zig").unpackStem(vertex.stem).length());
                }
                break;
            }
            if (frames) |*s| {
                if (i == 0) s.frame(study.center());
                try s.add(&.{ &study.body, &study.membrane }, kind == kinds[kinds.len - 1] and i == samples.len - 1);
            }
        }
        try std.testing.expect(travel * pixels_per_unit > 1);
    }
}

test "every foe drops into a full stun and rises within its bounds" {
    const sim = @import("sim_time.zig");
    const Study = @import("mesh_study.zig").SizedStudy("stun", 640, 576);
    var frames = try Study.open("REVERIE_STUN_FRAMES", calc.zero);
    defer if (frames) |*s| s.deinit();
    var study = try FoeStudy.init();
    defer study.deinit();
    const kinds = std.enums.values(foe_kind.Kind);
    for (kinds) |kind| {
        errdefer std.debug.print("stunned {s}\n", .{@tagName(kind)});
        const foe = &study.g.foes[0];
        foe.* = .spawn(kind, calc.zero);
        foe.face = v(-0.6, 0, 0.8);
        foe.state = .chase;
        foe.initMotion(study.area);
        if (foe.centipede_motion) |*motion| motion.enter(.surface);
        foe.daze(foe.stunThreshold());
        const ticks = sim.ticksOf(foe.stunDuration(1));
        var first: [4]f32 = undefined;
        var travel: f32 = 0;
        for (0..ticks + 1) |i| {
            if (foe.fungal_motion) |*m| m.follow(foe);
            if (foe.lantern_motion) |*m| m.follow(foe);
            const sample = i == 0 or i == 8 or i == 24 or i == ticks / 2 or i == ticks - 16 or i == ticks;
            if (sample or i == ticks - 1) {
                const edge = try study.outline();
                if (i == 0) first = edge;
                var delta: f32 = 0;
                for (first, edge) |a, b| delta = @max(delta, @abs(a - b));
                travel = @max(travel, delta);
                if (i == ticks - 1 and !foe.towering()) try std.testing.expect(delta < 0.02);
                if (sample) if (frames) |*s| {
                    if (i == 0) s.frame(study.center());
                    try s.add(&.{ &study.body, &study.membrane }, kind == kinds[kinds.len - 1] and i == ticks);
                };
            }
            foe.settleStun();
        }
        try std.testing.expect(foe.state == .chase and foe.stuns == 1);
        try std.testing.expect(travel * pixels_per_unit > 1);
    }
}

test "every foe recoils and settles through a light stagger" {
    try checkRecoil(false);
}

test "every foe takes a side hit through its own rig and settles in place" {
    const sim = @import("sim_time.zig");
    const ticks = sim.ticksOf(@import("combat.zig").stagger_time);
    const Study = @import("mesh_study.zig").SizedStudy("side-hits", 640, 576);
    var frames = try Study.open("REVERIE_SIDE_HIT_FRAMES", calc.zero);
    defer if (frames) |*s| s.deinit();
    var study = try FoeStudy.init();
    defer study.deinit();
    var opposite = paper.Mesh{};
    defer opposite.deinit();
    const kinds = std.enums.values(foe_kind.Kind);
    for (kinds) |kind| {
        errdefer std.debug.print("side hit on {s}\n", .{@tagName(kind)});
        const foe = &study.g.foes[0];
        foe.* = .spawn(kind, calc.zero);
        foe.face = v(-1, 0, 0);
        foe.state = .chase;
        foe.initMotion(study.area);
        if (foe.centipede_motion) |*m| m.enter(.surface);
        const origin = foe.pos;
        const face = foe.face;
        const across = calc.rightXZ(face);
        const damage = (foe.max_hp + 4) / 5;
        foe.wound(@floatFromInt(damage));
        study.g.foes[1] = foe.*;
        foe.reactToHit(damage, across);
        study.g.foes[1].reactToHit(damage, across.negate());
        if (foe.lantern_motion) |*motion| {
            try std.testing.expectEqual(motion.rig.claws, foe.lanternPose().rig.?.claws);
        }
        var peak: f32 = 0;
        for (0..ticks + 1) |i| {
            study.actors.prepare(&study.g, .{}, study.area);
            const other = study.actors.foes[1].?;
            other.pose.dress(.{}, &opposite, &study.membrane);
            _ = try playOutline(other.bounds, &opposite, &study.membrane);
            const actor = study.actors.foes[0].?;
            actor.pose.dress(.{}, &study.body, &study.membrane);
            _ = try playOutline(actor.bounds, &study.body, &study.membrane);
            try std.testing.expectEqual(opposite.vertices.items.len, study.body.vertices.items.len);
            var travel: f32 = 0;
            var sum: f32 = 0;
            for (opposite.vertices.items, study.body.vertices.items) |a, b| {
                const displacement = b.p.subtract(a.p).dotProduct(across);
                travel = @max(travel, @abs(displacement));
                sum += displacement;
            }
            if (i == 4) switch (foe.family()) {
                .pib, .slime, .golem => try std.testing.expect(sum > 0),
                else => {},
            };
            if (i == 0 or i == ticks) try std.testing.expect(travel < 0.001);
            peak = @max(peak, travel);
            if (frames) |*s| {
                if (i == 0) s.frame(study.center());
                if (i % 3 == 0 or i == ticks) try s.add(&.{ &study.body, &study.membrane }, kind == kinds[kinds.len - 1] and i == ticks);
            }
            for (study.g.foes[0..2]) |*target| {
                sim.countDown(&target.timer);
                sim.countDown(&target.flash);
                if (target.lantern_motion) |*m| m.follow(target);
                if (target.fungal_motion) |*m| m.follow(target);
            }
        }
        try std.testing.expect(peak * pixels_per_unit > 2);
        try std.testing.expectEqual(origin, foe.pos);
        try std.testing.expectEqual(face, foe.face);
    }
}

test "every foe with an attack recovery flinches without losing its finishing pose" {
    try checkRecoil(true);
}

fn checkRecoil(comptime recovering: bool) !void {
    const sim = @import("sim_time.zig");
    const ticks = sim.ticksOf(@import("combat.zig").stagger_time);
    const Study = @import("mesh_study.zig").SizedStudy(if (recovering) "recovery-hit" else "recoil", 448, 576);
    var frames = try Study.open(if (recovering) "REVERIE_RECOVERY_FRAMES" else "REVERIE_RECOIL_FRAMES", calc.zero);
    defer if (frames) |*s| s.deinit();
    var study = try FoeStudy.init();
    defer study.deinit();
    var baseline = paper.Mesh{};
    defer baseline.deinit();
    const kinds = std.enums.values(foe_kind.Kind);
    for (kinds) |kind| {
        errdefer std.debug.print("recoiling {s}\n", .{@tagName(kind)});
        const foe = &study.g.foes[0];
        foe.* = .spawn(kind, calc.zero);
        const origin = foe.pos;
        foe.state = .chase;
        if (recovering) {
            foe.blow = switch (kind) {
                .mimic => foe_model.blowIndex(@import("mimic.zig").Move, .bite),
                .fire_imp => foe_model.blowIndex(@import("fire_imp.zig").Move, .retreat),
                .skeleton_warrior => foe_model.blowIndex(@import("skeleton_warrior.zig").Move, .smash),
                .fungal_oaf => foe_model.blowIndex(@import("fungal_brawler.zig").Move, .pound),
                .fungal_ravager => foe_model.blowIndex(@import("fungal_brawler.zig").Move, .second_cross),
                .bandit_lord => foe_model.blowIndex(@import("bandit.zig").LordMove, .fissure),
                .bandit_cutthroat => foe_model.blowIndex(@import("bandit.zig").KnifeMove, .cross),
                else => 0,
            };
            if (foe.attack().recover == 0) continue;
            if (kind == .skeleton_warrior) foe.shield_hp = 0;
            if (kind == .fungal_warden) {
                foe.initMotion(study.area);
                foe.state = .windup;
                foe.fungal_motion.?.follow(foe);
            }
            foe.state = .recover;
            foe.setRecoverProgress(0.12);
            if (foe.fungal_motion) |*motion| motion.follow(foe);
        }
        foe.staggerFromHit(foe.max_hp);
        try std.testing.expectEqual(if (recovering) .recover else .stagger, foe.state);
        if (recovering) try std.testing.expectApproxEqAbs(@as(f32, 0.12), foe.recoverProgress(), 0.0001);
        var peak: f32 = 0;
        for (0..ticks + 1) |i| {
            if (recovering or i == 0) {
                const span = foe.reel_span;
                foe.reel_span = 0;
                study.actors.prepare(&study.g, .{}, study.area);
                study.actors.foes[0].?.pose.dress(.{}, &baseline, &study.membrane);
                foe.reel_span = span;
            }
            study.actors.prepare(&study.g, .{}, study.area);
            const actor = study.actors.foes[0].?;
            actor.pose.dress(.{}, &study.body, &study.membrane);
            try std.testing.expect(!study.body.out_of_memory and !baseline.out_of_memory and !study.membrane.out_of_memory);
            try std.testing.expectEqual(baseline.vertices.items.len, study.body.vertices.items.len);
            var travel: f32 = 0;
            for (baseline.vertices.items, study.body.vertices.items) |a, b| {
                try std.testing.expect(actor.bounds.contains(b.p));
                travel = @max(travel, a.p.distance(b.p));
            }
            for (study.membrane.vertices.items) |vertex| try std.testing.expect(actor.bounds.contains(vertex.p));
            if (i == 0 or i == ticks) try std.testing.expect(travel < 0.001);
            peak = @max(peak, travel);
            if (frames) |*s| {
                if (i == 0) s.frame(study.center());
                if (i % 3 == 0 or i == ticks) try s.add(&.{ &study.body, &study.membrane }, kind == kinds[kinds.len - 1] and i == ticks);
            }
            sim.countDown(&foe.timer);
        }
        try std.testing.expect(peak > (if (recovering) @as(f32, 0.01) else 0.03));
        try std.testing.expectEqual(origin, foe.pos);
        if (recovering) try std.testing.expect(foe.recoverProgress() > 0.12);
    }
}

test "the regal slime's meshes stay within bounds through movement, a lunge, healing and death" {
    var foe = foe_model.Foe.spawn(.regal_slime, v(2, 1, 3));
    var body = paper.Mesh{};
    defer body.deinit();
    var membrane = paper.Mesh{};
    defer membrane.deinit();
    for ([_]foe_model.FoeState{ .idle, .chase, .windup, .recover, .stagger, .stunned, .fallen }) |state| {
        foe.state = state;
        for (0..24) |frame| {
            const progress = f(frame) / 23;
            foe.stride = tau * progress;
            foe.pace = 1;
            foe.heal_glow = if (state == .idle) calc.arch(progress) else 0;
            foe.slain = if (state == .fallen) (slime.shudder_time + slime.sink_time) * progress else null;
            if (state == .windup) foe.setWindupProgress(progress);
            if (state == .recover) foe.setRecoverProgress(progress);
            const pose = figure_pose.slimePose(foe, progress);
            slime.dress(pose, .{}, &body, &membrane);
            try std.testing.expect(!body.out_of_memory and !membrane.out_of_memory);
            for ([_][]const paper.Vertex{ body.vertices.items, membrane.vertices.items }) |mesh| {
                for (mesh) |vertex| {
                    try std.testing.expect(pose.bounds().contains(vertex.p));
                    try std.testing.expect(vertex.p.y >= foe.pos.y);
                }
            }
        }
    }
}

test "a teleporting regal slime drains into the ground with its crown last and stays within bounds" {
    var foe = foe_model.Foe.spawn(.regal_slime, v(2, 1, 3));
    foe.state = .chase;
    var body = paper.Mesh{};
    defer body.deinit();
    var membrane = paper.Mesh{};
    defer membrane.deinit();
    const rest = try slimeHeights(&foe, &body, &membrane);
    foe.warp.coil = 1;
    const coiled = try slimeHeights(&foe, &body, &membrane);
    try std.testing.expect(coiled.gel > 1.1 * rest.gel and coiled.crown > rest.crown);
    var last = coiled;
    for (1..25) |step| {
        foe.warp.depth = f(step) / 24;
        const now = try slimeHeights(&foe, &body, &membrane);
        try std.testing.expect(now.gel <= last.gel + 0.02 and now.crown <= last.crown + 0.02);
        if (step <= 12) try std.testing.expect(now.crown > now.gel);
        last = now;
    }
    try std.testing.expect(last.gel < 0.1 and last.crown < 0);
}

const SlimeHeights = struct { gel: f32, crown: f32 };

fn slimeHeights(foe: *const foe_model.Foe, body: *paper.Mesh, membrane: *paper.Mesh) !SlimeHeights {
    const pose = figure_pose.slimePose(foe.*, 0.3);
    slime.dress(pose, .{}, body, membrane);
    var top = SlimeHeights{ .gel = 0, .crown = pose.crownGlowCenter().y - foe.pos.y };
    for (body.vertices.items) |vertex| try std.testing.expect(pose.bounds().contains(vertex.p));
    for (membrane.vertices.items) |vertex| {
        try std.testing.expect(pose.bounds().contains(vertex.p) and vertex.p.y >= foe.pos.y);
        top.gel = @max(top.gel, vertex.p.y - foe.pos.y);
    }
    return top;
}

const ShadowUniforms = render_target.ShadowUniforms;

const membrane_shadow: f32 = 0.5;

pub fn solidShadows(shader: rl.Shader, uniforms: ShadowUniforms) void {
    uniforms.put(shader, .opacity, @as(f32, 1));
}

const bird = @import("bird.zig");
const BirdPose = bird.Pose;
const dragonfly = @import("dragonfly.zig");
const list = @import("list.zig");
const List = list.List;
const RatPose = @import("rat.zig").Pose;
const SquirrelPose = @import("squirrel.zig").Pose;
const CrabPose = @import("crab.zig").Pose;
const ChestPose = @import("chest.zig").Pose;
const camper = @import("camper.zig");
const BridgePose = arena.bridge.Pose;
const weather = @import("weather.zig");

fn gateFixture(at: arena.Gate) paper.Fixture {
    return .{ .foot = v(at.x, arena.floor_y + at.y, at.z), .turn = at.turn };
}

pub const FogDoor = struct {
    at: arena.Gate,
    opacity: f32,
    time: f32,

    const Figure = paper.Figure(paper.Fixture);
    const columns = 20;
    const rows = 16;
    const layers = 3;
    const rise_speed = 0.45;
    const lateral_drift = 0.05;

    pub fn bounds(door: *const FogDoor) paper.Bounds {
        const veil = door.at.fog.?;
        const half = v(veil.half_width + lateral_drift, veil.height / 2, arena.Gate.Fog.half_depth);
        const center = gateFixture(door.at).foot.add(v(0, half.y, 0));
        return .ofBox(center.subtract(half), center.add(half));
    }

    fn figure(door: FogDoor, mesh: *paper.Mesh) Figure {
        const at = door.at;
        return .{ .map = gateFixture(at), .mesh = mesh, .fitting = at.fitting };
    }

    fn edge(u: f32, t: f32, a: f32, b: f32) f32 {
        const sides = 1 - calc.ease(@abs(u), 0.3 + 0.1 * b, 1);
        const top = 1 - calc.ease(t, 0.5 + 0.12 * a, 1);
        return sides * top;
    }

    pub fn append(door: FogDoor, mesh: *paper.Mesh) void {
        const veil = door.at.fog.?;
        const mist = veil.mist;
        const shown = door.opacity * mist.opacity;
        if (shown <= 0) return;
        const part: wardrobe.Part = if (mist.warmth >= 1) .fog_sealed else .fog_mist;
        const sheet = door.figure(mesh).painted(part);
        const pigment = part.pigment();
        const sealed_band = door.at.fitting.band(.fog_sealed);
        const width = veil.half_width;
        const tall = veil.height;
        const depth = arena.Gate.Fog.half_depth;
        const clock = door.time + calc.scatter(@truncate(door.at.seed)) * tau;
        for (0..layers) |k| {
            const layer = 2 * f(k) / (layers - 1) - 1;
            const lag = 2.1 * f(k);
            var last: [columns + 1]paper.Vertex = undefined;
            for (0..rows + 1) |j| {
                const t = f(j) / rows;
                const y = t * tall;
                var row: [columns + 1]paper.Vertex = undefined;
                for (&row, 0..) |*point, i| {
                    const u = 2 * f(i) / columns - 1;
                    const x = width * u;
                    const lifted = y - rise_speed * clock;
                    const a = @sin(2.4 * x + 0.8 * lifted + lag);
                    const b = @sin(-1.7 * x + 1.3 * lifted - 0.4 * clock + 1.6 * a);
                    const c = @sin(4.1 * x + 0.5 * lifted + 0.3 * clock + 1.9 * b + lag);
                    const swirl = 0.5 + 0.5 * (0.45 * a + 0.35 * b + 0.2 * c);
                    const wisp = swirl * swirl;
                    const at = v(x + lateral_drift * c, y, layer * depth * 0.7 + 0.08 * (1 - u * u) * b);
                    const density = shown * edge(u, t, a, b) * (0.22 + 0.5 * wisp);
                    const light = 0.42 + 0.62 * wisp;
                    const color = paper.tint(wardrobe.hexColor(pigment, calc.toByte(density)), light);
                    point.* = .{
                        .p = sheet.map.point(at),
                        .c = color,
                        .uv = sheet.map.uv(sheet.band, at),
                        .anchor = .{ @floatFromInt(sealed_band), mist.warmth, paper.shadow_anchor_offset + density },
                    };
                    if (i == 0 or j == 0) continue;
                    mesh.appendVertices(&.{ last[i - 1], last[i], point.*, last[i - 1], point.*, row[i - 1] });
                }
                last = row;
            }
        }
    }
};

pub const IronGate = struct {
    at: arena.Gate,
    opacity: f32,

    const Figure = paper.Figure(paper.Fixture);
    const iron = wardrobe.Part.gate_iron.pigment();
    const frame = 0x49545a;
    const collar = 0x656b6b;
    const rivet = 0x9b8972;
    const rivet_sides = 6;

    pub fn append(gate_pose: IronGate, mesh: *paper.Mesh) void {
        if (gate_pose.opacity <= 0) return;
        const at = gate_pose.at;
        const box = at.panel().?;
        var figure = (Figure{
            .map = gateFixture(at),
            .mesh = mesh,
            .alpha = calc.toByte(gate_pose.opacity),
            .shadow_opacity = gate_pose.opacity,
            .fitting = at.fitting,
        }).painted(.gate_iron);

        const post_half = arena.Gate.iron_post_half;
        const top = arena.Gate.iron_post_height;
        const post_top = arena.Gate.iron_post_top;
        const header_half = (top - post_top) / 2;
        for ([_]f32{ -1, 1 }) |side| {
            const x = side * (box.w + post_half);
            beam(figure, v(x, post_top / 2, 0), v(post_half - 0.01, post_top / 2, post_half - 0.01), 0.026, frame);
            beam(figure, v(x, 0.15, 0), v(post_half, 0.15, post_half), 0.012, collar);
            beam(figure, v(x, post_top - 0.1, 0), v(post_half, 0.08, post_half), 0.012, collar);
            for ([_]f32{ -1, 1 }) |face| brace(figure, side, face, box.w, box.d, post_top);
        }
        beam(figure, v(0, top - header_half, 0), v(arena.Gate.iron_half_span, header_half, post_half), 0.032, collar);

        figure.map.foot.y = box.bottom;
        const h = box.top - box.bottom;
        const latch_y = h * 0.56;
        const picket_span = box.w * 0.78;
        for ([_]f32{ -1, 1 }) |side| {
            beam(figure, v(side * (box.w - 0.065), h * 0.54, 0), v(0.058, h * 0.45, 0.052), 0.014, frame);
        }
        for (0..7) |i| {
            const x = picket_span * (f(i) / 3 - 1);
            const point = 0.025 + 0.035 * @abs(x);
            const base = section(v(x, point + 0.23, 0), 0.061, 0.042, 0.014);
            const shoulder = section(v(x, point + 0.34, 0), 0.049, 0.035, 0.011);
            const crown = section(v(x, h - 0.035, 0), 0.049, 0.035, 0.011);
            const color = paper.tintHex(iron, if (i % 2 == 0) 1 else 0.89);
            figure.join(&base, &shoulder, color);
            figure.join(&shoulder, &crown, color);
            figure.fanReversed(v(x, point, 0), &base, color);
            figure.fan(v(x, h - 0.035, 0), &crown, color);
        }
        for ([_]f32{ 0.44, latch_y, h - 0.09 }) |y| {
            beam(figure, v(0, y, 0), v(box.w, 0.076, 0.058), 0.023, collar);
            for ([_]f32{ -1, 1 }) |face| {
                for ([_]f32{ -picket_span, 0, picket_span }) |x| {
                    paper.rod(figure, rivet_sides, v(x, y, face * 0.055), v(x, y, face * box.d), 0.036, 0.025, rivet);
                }
            }
        }
        const latch_x = box.w * 0.58;
        beam(figure, v(latch_x, latch_y + 0.055, -0.049), v(0.215, 0.134, 0.018), 0.012, frame);
        beam(figure, v(latch_x, latch_y + 0.11, -0.066), v(0.14, 0.045, 0.009), 0.006, rivet);
    }

    fn section(center: V, w: f32, d: f32, cut: f32) [8]V {
        return .{
            center.add(v(-w, 0, -d + cut)), center.add(v(-w, 0, d - cut)),
            center.add(v(-w + cut, 0, d)),  center.add(v(w - cut, 0, d)),
            center.add(v(w, 0, d - cut)),   center.add(v(w, 0, -d + cut)),
            center.add(v(w - cut, 0, -d)),  center.add(v(-w + cut, 0, -d)),
        };
    }

    fn brace(figure: Figure, side: f32, face: f32, width: f32, depth: f32, top: f32) void {
        const x = side * (width + 0.13);
        const outer_z = face * (depth + 0.044);
        const inner_z = face * (depth + 0.003);
        var front = [3]V{
            v(x, top - 0.57, outer_z),
            v(x, top + 0.045, outer_z),
            v(side * (width - 0.43), top + 0.045, outer_z),
        };
        if (side != face) std.mem.swap(V, &front[1], &front[2]);
        var back = front;
        for (&back) |*p| p.z = inner_z;
        figure.tri(front[0], front[1], front[2], collar);
        figure.tri(back[0], back[2], back[1], frame);
        figure.join(&back, &front, frame);
        const pin_x = side * (width - 0.025);
        paper.rod(figure, rivet_sides, v(pin_x, top - 0.075, outer_z), v(pin_x, top - 0.075, outer_z + face * 0.017), 0.038, 0.026, rivet);
    }

    fn beam(figure: Figure, center: V, half: V, cut: f32, color: u24) void {
        const bottom = center.subtract(v(0, half.y, 0));
        const top = center.add(v(0, half.y, 0));
        const low = section(bottom, half.x, half.z, cut);
        const high = section(top, half.x, half.z, cut);
        figure.join(&low, &high, color);
        figure.fanReversed(bottom, &low, color);
        figure.fan(top, &high, color);
    }
};

test "fog door shows a moving veil on its own sight blocker and fades its shadows" {
    var map = World{ .start = .{ .x = -0.6, .z = 1.6 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .fog_door, .x = 0, .z = 0, .yaw = -20, .shape = @import("jitter.zig").defaultShape(.fog_door) });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.reveal(g.pos, area);
    var actors = Actors.init(&g, area);
    defer actors.deinit();
    var pose = actors.fog_doors[0].?;
    try std.testing.expectEqual(@as(f32, 1), pose.opacity);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    pose.append(mesh.start());
    try std.testing.expect(mesh.vertices.items.len > 0);
    const sphere = shadowBounds(&mesh).?;
    for (mesh.vertices.items) |*vertex| try std.testing.expect(sphere.contains(vertex.p));
    var face = LampFace{ .origin = sphere.center.add(v(0, 0, -10)), .direction = v(0, 0, 1), .near = 0.05, .far = 30 };
    try std.testing.expect(face.sees(sphere.center, sphere.radius));
    face.direction = v(0, 0, -1);
    try std.testing.expect(!face.sees(sphere.center, sphere.radius));
    face.origin = sphere.center.add(v(-10, 0, 10));
    try std.testing.expect(face.sees(sphere.center, sphere.radius));
    face.direction = v(1, 0, 0);
    try std.testing.expect(face.sees(sphere.center, sphere.radius));
    const index = mesh.vertices.items.len / 2 + 2;
    const first = mesh.vertices.items[index].p;
    for ([_]f32{ 0.5, 0, 0.5, 1 }) |opacity| {
        pose.time += 0.4;
        pose.opacity = opacity;
        pose.append(mesh.start());
        if (opacity == 0) {
            try std.testing.expectEqual(@as(usize, 0), mesh.vertices.items.len);
            continue;
        }
        try std.testing.expect(!std.meta.eql(first, mesh.vertices.items[index].p));
        const bounds = pose.bounds();
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(bounds.contains(vertex.p));
            try std.testing.expectEqual(wardrobe.Part.fog_mist.band(), wardrobe.bandAt(vertex.uv.x));
            const density = vertex.anchor[2] - paper.shadow_anchor_offset;
            try std.testing.expect(density <= opacity + 0.00001);
            try std.testing.expectApproxEqAbs(density, calc.fromByte(vertex.c.a), 0.002);
        }
    }
    g.pos = v(0, 0, 25);
    actors.prepare(&g, .{}, area);
    try std.testing.expect(actors.fog_doors[0] == null);
}

test "fog door carries both fitted materials through sealing and reopening" {
    var door = placement.Placement{ .kind = .fog_door, .x = 0, .z = 0, .shape = @import("jitter.zig").defaultShape(.fog_door) };
    door.tailoring.at(.fog_mist).set.insert(.green);
    door.tailoring.at(.fog_sealed).set.insert(.blue);
    var cuts = wardrobe.Cuts{};
    try cuts.wear(&.{door});
    var gate = arena.gateOf(door);
    gate.fitting = cuts.fitting(door);
    const unsealed = gate.fitting.band(.fog_mist);
    const sealed = gate.fitting.band(.fog_sealed);
    try std.testing.expect(unsealed != wardrobe.Part.fog_mist.band());
    try std.testing.expect(sealed != wardrobe.Part.fog_sealed.band());
    try std.testing.expect(unsealed != sealed);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ 0, 0.5, 1, 0.5, 0 }) |warmth| {
        gate.fog.?.mist.warmth = warmth;
        const pose = FogDoor{ .at = gate, .time = 0, .opacity = 1 };
        pose.append(mesh.start());
        const vertex = mesh.vertices.items[0];
        try std.testing.expectEqual(if (warmth == 1) sealed else unsealed, wardrobe.bandAt(vertex.uv.x));
        try std.testing.expectEqual(@as(f32, @floatFromInt(sealed)), vertex.anchor[0]);
        try std.testing.expectEqual(warmth, vertex.anchor[1]);
    }
}

test "fog door mist fades out toward both sides and the top" {
    for ([_]f32{ -1, 0, 1 }) |a| for ([_]f32{ -1, 0, 1 }) |b| {
        try std.testing.expectEqual(@as(f32, 1), FogDoor.edge(0, 0.2, a, b));
        for ([_]f32{ -1, 1 }) |side| {
            try std.testing.expectEqual(@as(f32, 0), FogDoor.edge(side, 0.2, a, b));
            var last: f32 = 1;
            for (1..11) |i| {
                const now = FogDoor.edge(side * f(i) / 10, 0.2, a, b);
                try std.testing.expect(now <= last);
                last = now;
            }
            try std.testing.expect(FogDoor.edge(side * 0.7, 0.2, a, b) < 0.6);
        }
        try std.testing.expectEqual(@as(f32, 0), FogDoor.edge(0, 1, a, b));
    };
}

test "the crystal close-up hides fog doors and the bosses they guard, but not other bosses" {
    var map = World{ .start = .{ .x = 0, .z = 2 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .crystal, .x = 1.5, .z = 2 });
    _ = try map.add(.{ .kind = .fog_door, .x = 0, .z = -3, .boss = 1, .shape = @import("jitter.zig").defaultShape(.fog_door) });
    _ = try map.add(.{ .kind = .mother_lantern, .x = -7, .z = 2, .boss = 1 });
    _ = try map.add(.{ .kind = .great_twinned_toad, .x = 7, .z = 2 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.placeFoes(area.spawns(), area);
    g.vision.revealAll();
    for ([_]bool{ false, true }) |resting| {
        g.resting = if (resting) .{ .crystal = 0, .from = g.pos, .seat = g.pos, .face_from = g.face, .face_to = g.face, .age = 8 } else null;
        try std.testing.expectEqual(resting, g.crystalCloseUp());
        var actors = Actors.init(&g, area);
        defer actors.deinit();
        try std.testing.expectEqual(resting, actors.fog_doors[0] == null);
        for (g.foes, actors.visibility) |*foe, shown| {
            if (foe.kind == .mother_lantern) try std.testing.expectEqual(resting, shown == 0);
            if (foe.kind == .great_twinned_toad) try std.testing.expect(shown > 0);
        }
    }
}

test "the iron gate raises its panel inside the fixed frame and fades the whole mesh" {
    var gate = arena.Gate{ .iron = true, .x = -3, .y = 0.4, .z = 5, .turn = .of(155) };
    var closed = paper.Mesh{};
    defer closed.deinit();
    (IronGate{ .at = gate, .opacity = 1 }).append(closed.start());

    var posed = paper.Mesh{};
    defer posed.deinit();
    for ([_]f32{ 0.5, 1, 0.5 }) |lift| {
        gate.lift = lift;
        const box = gate.panel().?;
        const rise = box.bottom - (arena.floor_y + gate.y);
        (IronGate{ .at = gate, .opacity = lift }).append(posed.start());
        try std.testing.expect(!closed.out_of_memory and !posed.out_of_memory);
        try std.testing.expectEqual(closed.vertices.items.len, posed.vertices.items.len);
        var fixed: usize = 0;
        var raised: usize = 0;
        for (closed.vertices.items, posed.vertices.items) |before, after| {
            try std.testing.expectEqual(before.p.x, after.p.x);
            try std.testing.expectEqual(before.p.z, after.p.z);
            try std.testing.expectEqual(calc.toByte(lift), after.c.a);
            try std.testing.expectEqual(paper.shadowAnchor(lift), after.anchor);
            try std.testing.expectEqual(wardrobe.Part.gate_iron.band(), wardrobe.bandAt(after.uv.x));
            const delta = after.p.y - before.p.y;
            if (@abs(delta) < 0.0001) {
                const local = gate.turn.undo(after.p.x - gate.x, after.p.z - gate.z);
                if (@abs(local.x) < box.w - 0.0001 and @abs(local.y) < box.d - 0.0001) {
                    try std.testing.expect(after.p.y >= box.top - 0.0001);
                }
                fixed += 1;
            } else {
                try std.testing.expectApproxEqAbs(rise, delta, 0.0001);
                try std.testing.expect(after.p.y >= box.bottom and after.p.y <= box.top);
                raised += 1;
            }
        }
        try std.testing.expect(fixed > 0 and raised > 0);
    }
    (IronGate{ .at = gate, .opacity = 0 }).append(posed.start());
    try std.testing.expectEqual(@as(usize, 0), posed.vertices.items.len);
}

fn distantGolemEye(g: *const game.Game, foe: *const foe_model.Foe, body_opacity: f32, area: *arena.Arena) ?golem.IrisGlow {
    const reach = @import("vision.zig").day_radius;
    if (foe.hp == 0 or foe.family() != .golem or body_opacity >= 1 or calc.distSquaredXZ(g.pos, foe.pos) >= reach * reach) return null;
    const darkness = 1 - calc.ease(g.vision.reach, reach - 3, reach);
    const distance = 1 - calc.ease(calc.distXZ(g.pos, foe.pos), reach * 0.7, reach);
    const opacity = darkness * distance * (1 - body_opacity) * (1 - g.vision.blindness);
    if (opacity <= 0) return null;
    const eye = v(g.pos.x, g.pos.y + arena.terrain.eye_lift, g.pos.z);
    const glow = golem.distantIris(golem.of(foe.*, g.time), eye, opacity) orelse return null;
    return if (area.clearStrike(eye, glow.center)) glow else null;
}

pub const Actors = struct {
    hero: figure_pose.Pose,
    rig: hero_model.Rig,
    birds: []?BirdPose = &.{},
    rats: []?RatPose = &.{},
    squirrels: []?SquirrelPose = &.{},
    crabs: []?CrabPose = &.{},
    shrooms: fungal_art.ShroomPoses = @splat(null),
    seeds: fungal_art.SeedPoses = @splat(null),
    firebombs: [firebomb.capacity]?firebomb.Pose = @splat(null),
    fissures: fissure_art.Poses = @splat(null),
    campers: []?camper.Pose = &.{},
    chests: []?ChestPose = &.{},
    chest_shadows: bool = false,
    bridges: []?BridgePose = &.{},
    iron_gates: []?IronGate = &.{},
    fog_doors: []?FogDoor = &.{},
    loose: []grove_mesh.Mesh.LoosePose = &.{},
    boulder_count: usize = 0,
    fragile_start: usize = 0,
    blasts: std.ArrayListUnmanaged(effect_visibility.ShownBlast) = .{},
    ladders: ground_art.Hanging = .{},
    mouths: []?cave.Pose = &.{},
    vines: []?cave.Pose = &.{},
    mouth_shadows: bool = false,
    vine_shadows: bool = false,
    foes: []?Foe = &.{},
    visibility: []f32 = &.{},
    fireballs: std.BoundedArray(effect_visibility.ShownFire, game.fireball_slots) = .{},
    fade: ?*const @import("vision.zig").TerrainFade = null,
    lantern_scale: f32 = 0,
    dragonflies: []?dragonfly.Pose = &.{},
    memory: std.heap.ArenaAllocator = .init(list.allocator),

    pub const none = Actors{ .hero = undefined, .rig = undefined };

    pub const Foe = struct {
        pose: FoePose,
        bounds: paper.Bounds,

        pub fn at(pose: FoePose) Foe {
            return .{ .pose = pose, .bounds = pose.bounds() };
        }
    };

    pub fn shownAt(a: *const Actors, shown: f32, g: *const game.Game, at: V, area: *arena.Arena) f32 {
        return @min(shown, g.vision.renderOpacity(g.pos, at, a.fade, area));
    }

    pub fn init(g: *const game.Game, area: *arena.Arena) Actors {
        var result: Actors = .none;
        result.prepare(g, .{}, area);
        return result;
    }

    pub fn deinit(a: *Actors) void {
        a.memory.deinit();
        a.* = undefined;
    }

    pub fn room(a: *Actors, comptime name: []const u8, count: usize) void {
        const held = &@field(a, name);
        const T = std.meta.Elem(@TypeOf(held.*));
        held.* = a.memory.allocator().alloc(T, count) catch @panic("Out of memory for drawn figures");
        @memset(held.*, if (@typeInfo(T) == .optional) null else if (T == f32) 0 else undefined);
    }

    pub const Preview = struct { bridges: []const arena.bridge.Span, gates: []const arena.Gate, dragonflies: []const arena.Perch = &.{}, ground: ?*const arena.terrain.Ground = null };

    pub const Options = struct {
        fade: ?*const @import("vision.zig").TerrainFade = null,
        preview: ?Preview = null,
        looks: ?*const wardrobe.Looks = null,
        phase: f32 = 0,
    };

    pub fn prepare(result: *Actors, g: *const game.Game, options: Options, area: *arena.Arena) void {
        const fade = options.fade;
        const preview = options.preview;
        const hero = figure_pose.prepareHero(g, area);
        const ground = if (preview) |edit| edit.ground orelse area.groundMap() else area.groundMap();
        var memory = result.memory;
        _ = memory.reset(.retain_capacity);
        result.* = .{ .hero = hero.pose, .rig = hero.rig, .fade = fade, .lantern_scale = lanternScale(g), .memory = memory };
        const gates = if (preview) |edit| edit.gates else area.gates();
        const bridges = if (preview) |edit| edit.bridges else area.bridges();
        result.room("foes", g.foes.len);
        result.room("visibility", g.foes.len);
        result.room("birds", g.birds.len);
        inline for (scamper.packs) |name| result.room(name, @field(g, name).len);
        result.room("campers", g.campers.len);
        result.room("chests", g.chests.len);
        result.room("iron_gates", gates.len);
        result.room("fog_doors", gates.len);
        result.room("bridges", bridges.len);
        result.room("mouths", g.caves.len);
        result.room("vines", g.caves.len);
        result.room("dragonflies", if (preview) |edit| edit.dragonflies.len else area.dragonflies().len);
        for (g.firebombs.constSlice(), 0..) |bomb, i| {
            const seen = effect_visibility.visibleOpacity(g, bomb.center, 1, fade, area);
            if (seen == 0) continue;
            result.firebombs[i] = bomb.pose(seen);
            const spent = bomb.flare() orelse continue;
            result.blasts.append(result.memory.allocator(), .{ .at = bomb.center, .ground = bomb.center.y - firebomb.radius, .spent = spent, .seed = i, .shown = seen }) catch @panic("Out of memory for blasts");
        }
        for (g.fireballs.constSlice(), 0..) |ball, i| {
            const shown = effect_visibility.visibleOpacity(g, ball.flight.tip, ball.opacity(), fade, area);
            if (shown > 0) result.fireballs.appendAssumeCapacity(.{ .index = i, .shown = shown });
        }
        for (result.foes, result.visibility, g.foes, 0..) |*actor, *opacity, *foe, slot| {
            const shown = g.foeShown(slot);
            if (shown == 0 or (preview == null and g.veiledInCloseUp(slot, area))) continue;
            const seen = if (g.vision.everything) shown else effect_visibility.visibleOpacity(g, g.nearestPart(foe), shown, fade, area);
            opacity.* = if (seen == shown) seen else @max(seen, shown * g.beacon(foe, area));
            if (opacity.* == 0) continue;
            var pose: FoePose = switch (foe.family()) {
                .slime => .{ .slime = figure_pose.slimePose(foe.*, g.time) },
                .pib => .{ .pib = figure_pose.pibPose(foe.*, g.time, area) },
                .bloat => .{ .bloat = figure_pose.bloatPose(foe.*, g.time) },
                .sporeling => .{ .sporeling = @import("sporeling.zig").Pose.of(foe, g.time) },
                .corruptor => .{ .corruptor = @import("corruptor.zig").Pose.of(foe, g.time, preview != null).onGround(ground) },
                .fungal_shambler => .{ .fungal_shambler = @import("fungal_shambler.zig").Pose.of(foe, g.time) },
                inline .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => |family| @unionInit(FoePose, @tagName(family), @import("bandit.zig").Pose.of(foe, g.time)),
                .fungal_devourer => .{ .fungal_devourer = @import("fungal_devourer.zig").Pose.of(foe, g.time) },
                .split_morel => .{ .split_morel = @import("split_morel.zig").Pose.of(foe, g.time) },
                .fungal_warden => .{ .fungal_warden = @import("fungal_warden.zig").Pose.of(foe, preview != null, g.time) },
                inline .fungal_oaf, .fungal_ravager => |family| @unionInit(FoePose, @tagName(family), @import("fungal_brawler.zig").Pose.of(foe, g.time)),
                .mimic => blk: {
                    const pose = @import("mimic.zig").Pose.of(foe, g.time);
                    break :blk .{ .mimic = if (g.grabber() == foe) pose.around(g.pos) else pose };
                },
                .quayside_scavenger => blk: {
                    const pose = @import("quayside_scavenger.zig").Pose.of(foe, g.time);
                    break :blk .{ .quayside_scavenger = if (g.grabber() == foe) pose.around(g.pos) else pose };
                },
                .fire_imp => .{ .fire_imp = @import("fire_imp.zig").Pose.of(foe, g.time, area) },
                .skeleton_warrior => .{ .skeleton_warrior = @import("skeleton_warrior.zig").Pose.of(foe, g.time, area) },
                .golem => .{ .golem = golem.of(foe.*, g.time) },
                .spine_spitter => .{ .spine_spitter = foe.spitterPose(g.time) },
                .twinned_centipede => .{ .twinned_centipede = foe.centipedePose() },
                .mother_lantern => .{ .mother_lantern = foe.lanternPose() },
                .larva => .{ .larva = foe.larvaPose(g.time) },
                .great_twinned_toad => .{ .great_twinned_toad = foe.toadPose(preview != null).onGround(ground) },
            };
            if (options.looks) |looks| dressFoe(&pose, looks, area.cuts(), options.phase);
            actor.* = .at(pose);
        }
        for (g.birds.constSlice(), 0..) |perched, i| {
            if (perched.escaped()) continue;
            const opacity = g.vision.renderOpacity(g.pos, perched.pos, fade, area);
            if (opacity == 0) continue;
            var pose = perched.pose(g.time) orelse continue;
            pose.shadow_opacity = opacity;
            result.birds[i] = pose;
        }
        inline for (scamper.packs) |name| for (@field(g, name).constSlice(), 0..) |*animal, i| {
            const opacity = g.vision.renderOpacity(g.pos, animal.run.pos, fade, area);
            if (opacity == 0) continue;
            var pose = animal.pose(g.time);
            pose.shadow_opacity = opacity;
            @field(result, name)[i] = pose;
        };
        if (preview) |edit| dragonfly.rest(result.dragonflies, edit.dragonflies) else {
            const vision = @import("vision.zig");
            const rain = g.local_weather.mix(g.weather).landing().strength;
            dragonfly.gather(result.dragonflies, .{ .pos = g.pos, .vision = &g.vision, .fade = fade }, g.time, vision.hourOf(options.phase), rain, area);
        }
        result.shrooms = fungal_art.shroomPoses(g, fade, area);
        result.seeds = fungal_art.seedPoses(g, fade, area);
        result.fissures = fissure_art.posesOf(g, fade, area);
        if (options.looks) |looks| for (&result.shrooms) |*optional| {
            if (optional.*) |*pose| pose.glow = area.cuts().dyed(pose.fitting, pose.strain.crystal(), looks);
        };
        const farthest = @import("vision.zig").day_radius + 2 * play_camera.height;
        for (g.campers.constSlice(), 0..) |*c, i| {
            var pose = c.pose(g.time);
            if (preview == null and !g.vision.everything and calc.distSquaredXZ(g.pos, pose.pos) > farthest * farthest) continue;
            pose.shadow_opacity = if (preview != null) 1 else g.vision.renderOpacity(g.pos, pose.pos, fade, area);
            if (options.looks) |looks| pose.wear(looks.generators);
            result.campers[i] = pose;
        }
        for (g.chests.constSlice(), 0..) |c, i| {
            const foot = v(c.at.x, c.at.y, c.at.z);
            const shadow_opacity = if (preview != null) 1 else g.vision.renderOpacity(g.pos, foot, fade, area);
            result.chest_shadows = result.chest_shadows or shadow_opacity > 0;
            result.chests[i] = .{
                .pos = foot.add(v(0, arena.floor_y, 0)),
                .turn = c.at.turn,
                .open = c.lid(g.time),
                .fitting = c.at.fitting,
                .shadow_opacity = shadow_opacity,
            };
        }
        for (gates, 0..) |at, i| {
            if (!at.iron and at.fog == null) continue;
            if (at.fog != null and preview == null and g.crystalCloseUp()) continue;
            const opacity = if (preview != null) 1 else g.vision.renderOpacity(g.pos, v(at.x, at.y, at.z), fade, area);
            if (opacity <= 0) continue;
            if (at.fog) |door| {
                if (door.mist.opacity > 0) result.fog_doors[i] = .{ .at = at, .opacity = opacity, .time = g.time };
            } else result.iron_gates[i] = .{ .at = at, .opacity = opacity };
        }
        for (bridges, 0..) |span, i| {
            if (preview == null and span.form == .planks and !span.usable) continue;
            var pose = BridgePose.of(span, if (preview != null or span.landed()) 1 else span.fall orelse 0);
            if (preview != null) {
                result.bridges[i] = pose;
                continue;
            }
            var visible = span.landed();
            for (&pose.opacity, 0..) |*opacity, j| {
                opacity.* = calc.toByte(g.vision.renderOpacity(g.pos, pose.sightPoint(j), fade, area));
                visible = visible or opacity.* != 0;
            }
            if (visible) result.bridges[i] = pose;
        }
        result.ladders = .of(ground, result.memory.allocator());
        const boulders = area.dropBoulders();
        const kegs = area.kegs();
        result.boulder_count = boulders.len;
        result.fragile_start = boulders.len + kegs.len;
        result.room("loose", result.fragile_start + area.fragile().len);
        for (boulders, result.loose[0..boulders.len]) |*b, *pose| {
            const motion = b.pose(area.groundMap());
            var sight = b.impactPoint();
            if (b.roll != null) {
                const box = b.prop.box;
                const toward = box.turn.undo(g.pos.x - motion.foot.x, g.pos.z - motion.foot.z);
                const pad = 2 * @import("vision.zig").cell_size;
                const factor = @max(1, @abs(toward.x) / (box.w + pad), @abs(toward.y) / (box.d + pad));
                const edge = box.turn.apply(toward.x / factor, toward.y / factor);
                sight = motion.foot.add(v(edge.x, 0, edge.y));
            }
            pose.* = .{
                .id = b.id,
                .transform = motion.transform,
                .radius_scale = motion.radius_scale,
                .rolling = b.roll != null or b.presence < 1,
                .cracks = @min(b.cracks, b.brittle -| 1),
                .opacity = b.presence * if (preview == null) g.vision.renderOpacity(g.pos, sight.subtract(v(0, arena.floor_y, 0)), fade, area) else 1,
            };
        }
        for (area.fragile(), result.loose[result.fragile_start..]) |*prop, *pose| {
            const opacity = if (preview != null) 1 else if (prop.opacity == 0) 0 else prop.opacity * g.vision.renderOpacity(g.pos, prop.center(), fade, area);
            pose.* = .{ .id = prop.id, .rolling = preview == null and prop.opacity < 1, .opacity = opacity };
        }
        for (kegs, result.loose[boulders.len..result.fragile_start]) |*k, *pose| {
            const seen = if (preview == null) g.vision.renderOpacity(g.pos, k.foot(), fade, area) else 1;
            pose.* = .{
                .id = k.id,
                .transform = k.transform(),
                .radius_scale = k.stretch(),
                .rolling = k.presence() < 1,
                .opacity = k.presence() * seen,
            };
            const spent = k.flare() orelse continue;
            if (seen > 0) result.blasts.append(result.memory.allocator(), .{ .at = k.heart(), .ground = k.box.bottom, .spent = spent, .seed = k.seed, .shown = seen }) catch @panic("Out of memory for blasts");
        }
        for (g.caves.constSlice(), 0..) |c, i| {
            const sight = g.vision.renderOpacity(g.pos, c.at.target(), fade, area);
            if (c.at.hasMouth()) {
                result.mouth_shadows = result.mouth_shadows or sight > 0;
                result.mouths[i] = .{ .at = c.at, .opacity = 255, .shadow_opacity = ceilByte(sight) };
            }
            const shown = c.vinesShown(g.time);
            const vine = ceilByte(shown);
            if (vine == 0) continue;
            const drop = if (c.hp == 0) 0.42 * calc.ease(c.age(g.time), 0, cave.vine_fade) else 0;
            const shadow = ceilByte(sight * shown);
            result.vine_shadows = result.vine_shadows or shadow > 0;
            result.vines[i] = .{ .at = c.at, .opacity = vine, .shadow_opacity = shadow, .drop = drop, .flash = c.age(g.time) < 0.13 };
        }
    }

    fn ceilByte(unit: f32) u8 {
        return @intFromFloat(@ceil(255 * unit));
    }

    fn dressFoe(foe: *FoePose, looks: *const wardrobe.Looks, cuts: *const wardrobe.Cuts, phase: f32) void {
        foe.wear(looks, cuts);
        if (foe.* != .great_twinned_toad) return;
        const pose = &foe.great_twinned_toad;
        if (pose.action) |*action| {
            if (action.idle > 0) {
                action.sleep = action.idle * placement.SpawnTime.night.weight(@import("vision.zig").hourOf(phase));
                action.squat -= action.sleep * 0.18;
            }
        } else pose.recipe = looks.generators.with(pose.build.style).great_twinned_toad;
    }

    fn lanternScale(g: *const game.Game) f32 {
        const base: f32 = if (g.traveler.lantern) 1 else 0;
        const moth: f32 = if (g.held_off.item == .moth_lantern) g.held_off.opacity else 0;
        const vision = @import("vision.zig");
        return std.math.lerp(base, vision.moth_scale, moth) + vision.glowcap_scale * g.traveler.buffs.strength(.glowcap);
    }

    pub fn castsLamp(a: *const Actors) bool {
        return a.lantern_scale > 0;
    }

    pub fn lantern(a: *const Actors) V {
        return a.rig.lampCenter();
    }

    pub fn boulderPoses(a: *const Actors) []const grove_mesh.Mesh.LoosePose {
        return a.loose[0..a.boulder_count];
    }

    pub fn loosePoses(a: *const Actors) grove_mesh.Mesh.LoosePoses {
        return .{
            .boulders = a.boulderPoses(),
            .kegs = a.loose[a.boulder_count..a.fragile_start],
            .fragile = a.loose[a.fragile_start..],
        };
    }

    pub fn sameCasters(a: *const Actors, b: *const Actors) bool {
        inline for (std.meta.fields(Actors)) |field| {
            if (comptime std.mem.eql(u8, field.name, "loose") or std.mem.eql(u8, field.name, "fireballs") or std.mem.eql(u8, field.name, "blasts") or std.mem.eql(u8, field.name, "dragonflies") or std.mem.eql(u8, field.name, "memory")) continue;
            const before = @field(a, field.name);
            const after = @field(b, field.name);
            if (comptime field.type == ground_art.Hanging) {
                if (!before.same(after)) return false;
            } else if (comptime @typeInfo(field.type) == .pointer and @typeInfo(field.type).pointer.size == .slice) {
                if (!calc.sameItems(std.meta.Elem(field.type), before, after)) return false;
            } else if (!std.meta.eql(before, after)) return false;
        }
        return calc.sameItems(grove_mesh.Mesh.LoosePose, a.loose, b.loose);
    }

    pub fn castShadows(a: *const Actors, figures: *const Figures, view: SceneView, shader: rl.Shader, uniforms: ShadowUniforms) void {
        solidShadows(shader, uniforms);
        ground_art.hangingLadders(&a.ladders, view, shader, null);
        _ = paper.beginVertexArrays(shader, rl.gl.rlGetTextureIdDefault());
        const hero_visible = view != .lamp or a.hero.inView(view.lamp);
        const faded = figures.shadowMeshes(a, view);
        if (hero_visible or faded.len != 0) {
            uniforms.put(shader, .vertexOpacity, true);
            for (faded.constSlice()) |mesh| mesh.drawBound();
            if (hero_visible) figures.hero.drawBound();
            uniforms.put(shader, .vertexOpacity, false);
        }
        for (figures.built.casters.constSlice()) |i| {
            const actor = &a.foes[i].?;
            if (!view.seesSphere(actor.bounds.center, actor.bounds.radius)) continue;
            uniforms.put(shader, .opacity, a.visibility[i]);
            figures.foes[i].drawBound();
            if (figures.membranes[i].uploaded != 0) {
                uniforms.put(shader, .opacity, membrane_shadow * a.visibility[i]);
                figures.membranes[i].drawBound();
            }
        }
        paper.endVertexArrays();
        solidShadows(shader, uniforms);
    }

    fn look(g: *const game.Game, i: usize) paper.FoeLook {
        const foe = &g.foes[i];
        return .{ .flash = foe.flashing(), .tell = foe.hp > 0 and (foe.state == .crouch or (foe.state == .windup and foe.attackProgress() > 0.26)) };
    }

    pub fn drawFoe(a: *const Actors, i: usize, figures: *const Figures, shader: rl.Shader, texture: u32) void {
        std.debug.assert(a.foes[i] != null);
        figures.foes[i].draw(shader, texture);
    }

    // Translucent gel goes after every opaque surface, without writing depth.
    pub fn drawMembrane(a: *const Actors, i: usize, figures: *const Figures, shader: rl.Shader, texture: u32) void {
        if (a.foes[i] != null) figures.membranes[i].draw(shader, texture);
    }

    pub fn castLamp(a: *const Actors, grove: *const Scenery, figures: *const Figures, face: LampFace, shader: rl.Shader, uniforms: ShadowUniforms, scene: Props) void {
        const view: SceneView = .{ .lamp = face };
        drawWorldCasters(grove, view, true, shader, scene);
        grove.drawMovingShadows(shader, view, a.loosePoses(), uniforms);
        a.castShadows(figures, view, shader, uniforms);
    }
};

fn meshBox(mesh: *const paper.Mesh) ?rl.BoundingBox {
    const vertices = mesh.vertices.items;
    if (vertices.len == 0) return null;
    var lo = vertices[0].p;
    var hi = lo;
    for (vertices[1..]) |*vertex| {
        const p = vertex.p;
        lo = v(@min(lo.x, p.x), @min(lo.y, p.y), @min(lo.z, p.z));
        hi = v(@max(hi.x, p.x), @max(hi.y, p.y), @max(hi.z, p.z));
    }
    return .{ .min = lo, .max = hi };
}

fn shadowBounds(mesh: *const paper.Mesh) ?paper.Bounds {
    const box = meshBox(mesh) orelse return null;
    return paper.Bounds.ofBox(box.min, box.max);
}

fn Cached(comptime Figure: type, comptime append: fn ([]const ?Figure, ?[]const ?Figure, *paper.Mesh) void) type {
    return struct {
        mesh: paper.Mesh = .{},
        bounds: ?paper.Bounds = null,
        poses: ?[]?Figure = null,

        pub fn build(crowd: *@This(), poses: []const ?Figure) !void {
            try crowd.rebuild(poses, false);
        }

        fn rebuild(crowd: *@This(), poses: []const ?Figure, comptime shadow_bounds: bool) !void {
            const prior = if (crowd.poses) |held| if (held.len == poses.len) held else null else null;
            if (prior) |held| if (calc.sameItems(?Figure, held, poses)) return;
            errdefer crowd.forget();
            const mesh = crowd.mesh.start();
            append(poses, prior, mesh);
            try mesh.upload();
            if (shadow_bounds) crowd.bounds = shadowBounds(mesh);
            if (prior == null) {
                crowd.forget();
                crowd.poses = try list.allocator.alloc(?Figure, poses.len);
            }
            @memcpy(crowd.poses.?, poses);
        }

        fn forget(crowd: *@This()) void {
            if (crowd.poses) |held| list.allocator.free(held);
            crowd.poses = null;
        }

        pub fn deinit(crowd: *@This()) void {
            crowd.mesh.deinit();
            crowd.forget();
        }
    };
}

fn Crowd(comptime Figure: type) type {
    return Cached(Figure, struct {
        fn append(poses: []const ?Figure, prior: ?[]const ?Figure, mesh: *paper.Mesh) void {
            paper.appendCrowd(Figure, poses, prior, mesh);
        }
    }.append);
}

pub fn Fixtures(comptime Figure: type, comptime emit: fn (Figure, *paper.Mesh) void) type {
    return Cached(Figure, struct {
        fn append(poses: []const ?Figure, _: ?[]const ?Figure, mesh: *paper.Mesh) void {
            for (poses) |pose| emit(pose orelse continue, mesh);
        }
    }.append);
}

pub const Figures = struct {
    birds: Crowd(BirdPose) = .{},
    flyers: Crowd(BirdPose) = .{},
    dragonflies: Crowd(dragonfly.Pose) = .{},
    rats: Crowd(RatPose) = .{},
    squirrels: Crowd(SquirrelPose) = .{},
    crabs: Crowd(CrabPose) = .{},
    shrooms: Fixtures(fungal_art.ShroomPose, fungal_art.ShroomPose.append) = .{},
    seeds: Fixtures(fungal_art.SeedPose, fungal_art.SeedPose.append) = .{},
    firebombs: Fixtures(firebomb.Pose, firebomb.Pose.append) = .{},
    fissures: Fixtures(fissure_art.Pose, fissure_art.Pose.append) = .{},
    campers: Cached(camper.Pose, camper.appendAll) = .{},
    swimmers: paper.Mesh = .{},
    chests: Fixtures(ChestPose, ChestPose.append) = .{},
    bridges: Fixtures(BridgePose, BridgePose.append) = .{},
    iron_gates: Fixtures(IronGate, IronGate.append) = .{},
    fog_doors: Fixtures(FogDoor, FogDoor.append) = .{},
    golem_eyes: paper.Mesh = .{},
    mouths: Fixtures(cave.Pose, cave.mouth) = .{},
    vines: Fixtures(cave.Pose, cave.vines) = .{},
    hero: paper.Mesh = .{},
    hero_bounds: ?rl.BoundingBox = null,
    foes: []paper.Mesh = &.{},
    membranes: []paper.Mesh = &.{},
    built: Built = .{},

    const Hero = struct { rig: hero_model.Rig, flash: bool };
    const Foe = struct { pose: FoePose, flash: bool, tell: bool };
    const Slots = List(usize);
    const Built = struct {
        hero: ?Hero = null,
        foes: []?Foe = &.{},
        casters: Slots = .{},
        changed: Changed = .{},

        fn deinit(cache: *Built) void {
            list.allocator.free(cache.foes);
            cache.casters.deinit();
            cache.changed.deinit();
        }

        fn update(cache: *Built, models: anytype, a: *const Actors, g: *const game.Game) !void {
            const hero = Hero{ .rig = a.rig, .flash = g.flashing() };
            if (cache.hero == null or !std.meta.eql(cache.hero.?, hero)) {
                cache.hero = null;
                try models.buildHero(&hero);
                cache.hero = hero;
            }
            const changed = &cache.changed;
            changed.clear();
            list.hold(?Foe, &cache.foes, a.foes.len, null);
            cache.casters.clear();
            for (a.foes, cache.foes[0..a.foes.len], 0..) |*optional, *last, i| {
                const pose = if (optional.*) |*actor| actor.pose else continue;
                cache.casters.add(i);
                const look = pose.meshLook(Actors.look(g, i));
                const foe = Foe{ .pose = pose, .flash = look.flash, .tell = look.tell };
                if (last.*) |previous| if (std.meta.eql(previous, foe)) continue;
                last.* = null;
                changed.add(.{ .slot = i, .foe = foe });
            }
            models.dressFoes(changed);
            frame_watch.count(.foe_meshes, changed.len);
            for (changed.constSlice()) |*change| {
                try models.uploadFoe(change.slot);
                cache.foes[change.slot] = change.foe;
            }
        }
    };

    const Changed = List(struct { slot: usize, foe: Foe });

    fn dressFoes(figures: *Figures, changed: *const Changed) void {
        const Dress = struct {
            figures: *Figures,
            changed: *const Changed,

            fn run(d: *const @This(), index: usize) void {
                const change = &d.changed.constSlice()[index];
                const i = change.slot;
                const foe = &change.foe;
                foe.pose.dress(.{ .flash = foe.flash, .tell = foe.tell }, &d.figures.foes[i], &d.figures.membranes[i]);
            }
        };
        workers.each(changed.len, &Dress{ .figures = figures, .changed = changed }, Dress.run);
    }

    const shadow_batches = .{"birds"} ++ scamper.packs ++ .{ "shrooms", "seeds", "firebombs", "fissures", "campers", "bridges", "iron_gates", "fog_doors", "mouths", "vines", "chests" };
    const ShadowMeshes = std.BoundedArray(*const paper.Mesh, shadow_batches.len);

    fn shadowMeshes(figures: *const Figures, a: *const Actors, view: SceneView) ShadowMeshes {
        const flags = .{ .mouths = a.mouth_shadows, .vines = a.vine_shadows, .chests = a.chest_shadows };
        var visible = ShadowMeshes{};
        inline for (shadow_batches) |name| {
            const batch = &@field(figures, name);
            const enabled = if (@hasField(@TypeOf(flags), name)) @field(flags, name) else true;
            if (enabled) if (batch.bounds) |bounds| {
                if (view.seesSphere(bounds.center, bounds.radius)) visible.appendAssumeCapacity(&batch.mesh);
            };
        }
        return visible;
    }

    pub fn build(figures: *Figures, a: *const Actors, g: *const game.Game) !void {
        list.hold(paper.Mesh, &figures.foes, a.foes.len, .{});
        list.hold(paper.Mesh, &figures.membranes, a.foes.len, .{});
        inline for (shadow_batches) |name| try @field(figures, name).rebuild(slices(&@field(a, name)), true);
        try figures.flyers.build(&g.local_weather.mix(g.weather).flyers());
        try figures.dragonflies.build(a.dragonflies);
        try figures.built.update(figures, a, g);
    }

    pub fn buildSwimmers(figures: *Figures, g: *const game.Game, fade: ?*const @import("vision.zig").TerrainFade, region: ?*const effect_layer.Region) !void {
        const mesh = figures.swimmers.start();
        @import("fish.zig").appendAll(g.schools.constSlice(), g.time, &g.vision, fade, region, mesh);
        @import("jellyfish.zig").appendAll(g.jellyfish.constSlice(), g.time, &g.vision, fade, region, mesh);
        try mesh.upload();
    }

    fn buildHero(figures: *Figures, hero: *const Hero) !void {
        try hero_model.build(&hero.rig, hero.flash, &figures.hero);
        figures.hero_bounds = meshBox(&figures.hero);
    }

    pub fn buildGolemEyes(figures: *Figures, g: *const game.Game, actors: *const Actors, area: *arena.Arena) !void {
        const mesh = figures.golem_eyes.start();
        if (g.vision.reach >= @import("vision.zig").day_radius or g.vision.blindness >= 1) return mesh.upload();
        for (g.foes, actors.visibility) |*foe, opacity| {
            if (distantGolemEye(g, foe, opacity, area)) |glow| glow.append(mesh);
        }
        try mesh.upload();
    }

    fn slices(poses: anytype) []const std.meta.Elem(std.meta.Child(@TypeOf(poses))) {
        return poses.*[0..];
    }

    fn uploadFoe(figures: *Figures, i: usize) !void {
        try FoePose.upload(&figures.foes[i], &figures.membranes[i]);
    }

    pub fn deinit(figures: *Figures) void {
        figures.built.deinit();
        inline for (std.meta.fields(Figures)) |field| {
            const member = &@field(figures, field.name);
            if (field.type == paper.Mesh) {
                member.deinit();
            } else if (field.type == []paper.Mesh) {
                for (member.*) |*mesh| mesh.deinit();
                list.allocator.free(member.*);
            } else if (@typeInfo(field.type) == .@"struct" and @hasField(field.type, "mesh")) {
                member.deinit();
            }
        }
    }
};

test "a golem eye glows beyond the lantern when the observer can see its face" {
    var map = World{};
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(@import("vision.zig").midnight, null);
    const foe = foe_model.Foe.spawn(.golem, v(0, 0, -8));
    try std.testing.expectEqual(@as(f32, 0), g.vision.renderOpacity(g.pos, foe.pos, null, area));
    const glow = distantGolemEye(&g, &foe, 0, area).?;
    try std.testing.expect(glow.opacity > 0.5);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    glow.append(mesh.start());
    for (mesh.vertices.items) |vertex| {
        try std.testing.expectEqual(@as(i32, wardrobe.eye_glow_band), wardrobe.bandAt(vertex.uv.x));
    }
    const beyond = foe_model.Foe.spawn(.golem, v(0, 0, -12));
    const faint = distantGolemEye(&g, &beyond, 0, area).?;
    try std.testing.expect(faint.opacity > 0 and faint.opacity < glow.opacity);
    g.vision.blindness = 0.5;
    try std.testing.expectApproxEqAbs(glow.opacity * 0.5, distantGolemEye(&g, &foe, 0, area).?.opacity, 0.001);
    g.vision.blindness = 1;
    try std.testing.expect(distantGolemEye(&g, &foe, 0, area) == null);
    var figures = Figures{};
    defer figures.deinit();
    var actors = Actors.init(&g, area);
    defer actors.deinit();
    glow.append(figures.golem_eyes.start());
    figures.golem_eyes.uploaded = figures.golem_eyes.vertices.items.len;
    try figures.buildGolemEyes(&g, &actors, area);
    try std.testing.expectEqual(0, figures.golem_eyes.uploaded);
    g.vision.blindness = 0;
    g.vision.setPhase(@import("vision.zig").noon, null);
    glow.append(figures.golem_eyes.start());
    figures.golem_eyes.uploaded = figures.golem_eyes.vertices.items.len;
    try figures.buildGolemEyes(&g, &actors, area);
    try std.testing.expectEqual(0, figures.golem_eyes.uploaded);
    g.vision.setPhase(@import("vision.zig").midnight, null);

    _ = try map.add(.{ .kind = .wall, .x = 0, .z = -4, .shape = .{ .w = 3, .d = 0.5, .top = 4 } });
    try area.load(&map);
    try std.testing.expect(distantGolemEye(&g, &foe, 0, area) == null);
}

test "chest vertices fade their shadow with sight and keep their surface color" {
    var map = try map_format.parse("version: 6\nfloor: 32 32\nstart: 0 2\nat: chest 0 0\n");
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    const vision = @import("vision.zig");
    g.vision.setPhase(vision.midnight, null);
    const nearby = g.pos;
    const distant = v(0, 0, 13);
    g.pos = distant;
    g.vision.reveal(g.pos, area);
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    _ = fade.update(&g.vision, 0, area.version());
    var actors: Actors = .none;
    defer actors.deinit();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var time: f32 = 0;
    for ([_]V{ nearby, distant }, [_]f32{ 1, 0 }) |pos, expected| {
        actors.prepare(&g, .{ .fade = &fade }, area);
        const before = actors.chests[0].?.shadow_opacity;
        g.pos = pos;
        g.vision.reveal(g.pos, area);
        time += vision.TerrainFade.seconds / 2;
        _ = fade.update(&g.vision, time, area.version());
        actors.prepare(&g, .{ .fade = &fade }, area);
        const step = actors.chests[0].?;
        try std.testing.expect(step.shadow_opacity > 0 and step.shadow_opacity < 1);
        try std.testing.expect(actors.chest_shadows);
        try std.testing.expect(@abs(step.shadow_opacity - expected) < @abs(before - expected));
        step.append(mesh.start());
        for (mesh.vertices.items) |vertex| {
            try std.testing.expectEqual(@as(u8, 255), vertex.c.a);
            try std.testing.expectEqual(paper.shadow_anchor_offset + step.shadow_opacity, vertex.anchor[2]);
        }
        time += vision.TerrainFade.seconds;
        _ = fade.update(&g.vision, time, area.version());
        actors.prepare(&g, .{ .fade = &fade }, area);
        try std.testing.expectEqual(expected, actors.chests[0].?.shadow_opacity);
        try std.testing.expectEqual(expected > 0, actors.chest_shadows);
    }
}

test "a cave door and its vines stay whole out of sight and take their fog from the cliff around them" {
    var map = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    const index = try @import("game_fixture.zig").vineIndex(&g, &map);
    const site = g.caves.constSlice()[index].at;
    const vision = @import("vision.zig");
    g.vision.setPhase(vision.midnight, null);
    const nearby = g.pos;
    g.pos = site.point(0, 0, 14);
    try std.testing.expectEqual(@as(f32, 0), g.vision.renderOpacity(g.pos, site.target(), null, area));
    var actors: Actors = .none;
    defer actors.deinit();
    actors.prepare(&g, .{}, area);
    try std.testing.expect(!actors.mouth_shadows and !actors.vine_shadows);
    var found: usize = 0;
    for (actors.mouths, actors.vines) |mouth, vine| for ([_]?cave.Pose{ mouth, vine }, 0..) |optional, part| {
        const pose = optional orelse continue;
        if (pose.at.id != site.id) continue;
        found += 1;
        try std.testing.expect(pose.opacity == 255 and pose.shadow_opacity == 0);
        var mesh = paper.Mesh{};
        defer mesh.deinit();
        if (part == 0) cave.mouth(pose, mesh.start()) else cave.vines(pose, mesh.start());
        for (mesh.vertices.items) |vertex| {
            const outward = calc.dotXZ(v(vertex.anchor[0], 0, vertex.anchor[1]).subtract(site.foot), site.into);
            try std.testing.expectApproxEqAbs(@as(f32, -0.035), outward, 0.001);
            try std.testing.expectEqual(paper.shadow_anchor_offset, vertex.anchor[2]);
        }
    };
    try std.testing.expectEqual(@as(usize, 2), found);
    const distant = g.pos;
    g.vision.reveal(distant, area);
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    var time: f32 = 0;
    _ = fade.update(&g.vision, time, area.version());
    for ([_]V{ nearby, distant }, [_]bool{ true, false }) |pos, visible| {
        g.pos = pos;
        g.vision.reveal(pos, area);
        time += vision.TerrainFade.seconds / 2;
        _ = fade.update(&g.vision, time, area.version());
        actors.prepare(&g, .{ .fade = &fade }, area);
        const shadow = actors.mouths[index].?.shadow_opacity;
        try std.testing.expect(shadow > 0 and shadow < 255);
        try std.testing.expectEqual(shadow, actors.vines[index].?.shadow_opacity);
        try std.testing.expect(actors.mouth_shadows and actors.vine_shadows);
        time += vision.TerrainFade.seconds;
        _ = fade.update(&g.vision, time, area.version());
        actors.prepare(&g, .{ .fade = &fade }, area);
        try std.testing.expectEqual(visible, actors.mouth_shadows);
        try std.testing.expectEqual(visible, actors.vine_shadows);
    }
}

test "a felled bridge keeps its terrain coverage beyond the lantern" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const span = area.bridges()[0];
    const center = span.deck(0, 0.5);
    var g = game.Game.with(.{ .pos = center }, area);
    defer g.deinit();
    area.restoreBridges(&.{ .{ .fall = 1 }, .{} });
    const vision = @import("vision.zig");
    g.vision.setPhase(vision.midnight, null);
    g.vision.reveal(g.pos, area);
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    _ = fade.update(&g.vision, 0, area.version());
    const lit = fade.opacity(center);
    try std.testing.expect(lit > 0);

    g.pos = v(10, 0, -8);
    g.vision.reveal(g.pos, area);
    var actors: Actors = .none;
    defer actors.deinit();
    for ([_]f32{ vision.TerrainFade.seconds / 2, vision.TerrainFade.seconds * 2 }) |time| {
        _ = fade.update(&g.vision, time, area.version());
        actors.prepare(&g, .{ .fade = &fade }, area);
        const landed = actors.bridges[0] orelse return error.TestUnexpectedResult;
        try std.testing.expect(landed.span.landed());
        try std.testing.expect(actors.bridges[1] == null);
    }
    try std.testing.expectEqual(@as(f32, 0), fade.opacity(center));
    const texel = arena.terrain.CenteredGrid(vision.side, vision.cell_size).cellAt(center.x, center.z).?;
    try std.testing.expect(fade.pixels[fade.bounds.index(texel % vision.side, texel / vision.side)].r > 0);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    actors.bridges[0].?.append(&mesh);
    try std.testing.expect(mesh.vertices.items.len > 0);
    for (mesh.vertices.items) |vertex| {
        try std.testing.expectEqual(@as(u8, 255), vertex.c.a);
        try std.testing.expectEqual(paper.material_anchor_offset, vertex.anchor[2]);
    }

    g.pos = center;
    g.vision.reveal(g.pos, area);
    _ = fade.update(&g.vision, vision.TerrainFade.seconds * 2.5, area.version());
    try std.testing.expect(fade.opacity(center) > 0 and fade.opacity(center) < lit);
}

test "a passing flock leaves the shadow casters untouched" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.with(.{}, area);
    defer g.deinit();
    g.vision.revealAll();
    var clear = Actors.init(&g, area);
    defer clear.deinit();
    g.weather = .{ .phase = .birds, .age = 5, .duration = 10, .anchor = g.pos };
    try std.testing.expect(weather.flyover(g.weather)[0] != null);
    var flock = Actors.init(&g, area);
    defer flock.deinit();
    try std.testing.expect(clear.sameCasters(&flock));
}

test "shadow casters compare only active loose poses" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.with(.{}, area);
    defer g.deinit();
    var a = Actors.init(&g, area);
    defer a.deinit();
    const Pose = grove_mesh.Mesh.LoosePose;
    var held = [_]Pose{.{ .id = 1 }};
    var other = [_]Pose{ .{ .id = 1 }, .{ .id = 2 } };
    a.loose = &held;
    var b = a;
    b.loose = &other;
    try std.testing.expect(!a.sameCasters(&b));
    b.loose = other[0..1];
    try std.testing.expect(a.sameCasters(&b));
    other[0].opacity = 0.5;
    try std.testing.expect(!a.sameCasters(&b));
}

test "foe mesh cache keys preserve body and membrane vertices for every kind" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.with(.{}, area);
    defer g.deinit();
    g.clearFoes();
    g.vision.revealAll();
    const kinds = std.enums.values(foe_kind.Kind);
    for (kinds, g.foes[0..kinds.len]) |kind, *foe| {
        foe.* = .spawn(kind, v(0, 0, 2));
        foe.initMotion(area);
        if (foe.centipede_motion) |*motion| motion.enter(.surface);
    }
    var actors = Actors.init(&g, area);
    defer actors.deinit();
    const looks = [_]paper.FoeLook{ .{ .flash = true }, .{ .tell = true }, .{ .flash = true, .tell = true } };
    for (actors.foes[0..kinds.len]) |actor| {
        const pose = (actor orelse return error.MissingActor).pose;
        for (looks) |look| {
            const key = pose.meshLook(look);
            if (std.meta.eql(key, look)) continue;
            var raw = [2]paper.Mesh{ .{}, .{} };
            defer for (&raw) |*mesh| mesh.deinit();
            var cached = [2]paper.Mesh{ .{}, .{} };
            defer for (&cached) |*mesh| mesh.deinit();
            pose.dress(look, &raw[0], &raw[1]);
            pose.dress(key, &cached[0], &cached[1]);
            for (&raw, &cached) |*a, *b| {
                try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(a.vertices.items), std.mem.sliceAsBytes(b.vertices.items));
            }
        }
    }
}

test "figure uploads follow individual poses and retry only unfinished meshes" {
    const area = try arena.testArena();
    defer area.destroy();
    const Uploads = struct {
        hero: usize = 0,
        foes: [2]usize = .{ 0, 0 },
        fail: bool = false,

        fn buildHero(u: *@This(), _: *const Figures.Hero) !void {
            u.hero += 1;
        }

        fn dressFoes(_: *@This(), _: *const Figures.Changed) void {}

        fn uploadFoe(u: *@This(), i: usize) !void {
            u.foes[i] += 1;
            if (u.fail and i == 1) return error.UploadFailed;
        }
    };
    var g = game.Game.with(.{}, area);
    defer g.deinit();
    g.clearFoes();
    g.vision.revealAll();
    for (g.foes[0..2], 0..) |*foe, i| foe.* = .spawn(.pib, v(@floatFromInt(i), 0, 2));
    var actors = Actors.init(&g, area);
    defer actors.deinit();
    var uploads = Uploads{};
    var cache = Figures.Built{};
    defer cache.deinit();
    try cache.update(&uploads, &actors, &g);
    try std.testing.expect(cache.changed.buffer.len < actors.foes.len);
    actors.rig.breath += 1;
    actors.visibility[0] = 0.5;
    try cache.update(&uploads, &actors, &g);
    try std.testing.expectEqual(@as(usize, 2), uploads.hero);
    try std.testing.expectEqual([2]usize{ 1, 1 }, uploads.foes);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, cache.casters.constSlice());

    g.foes[0].flash = 1;
    var moved = actors.foes[1].?.pose;
    moved.pib.pos.z += 1;
    actors.foes[1] = .at(moved);
    uploads.fail = true;
    try std.testing.expectError(error.UploadFailed, cache.update(&uploads, &actors, &g));
    try std.testing.expect(cache.foes[1] == null);
    uploads.fail = false;
    try cache.update(&uploads, &actors, &g);
    try std.testing.expectEqual(1, cache.changed.len);
    try std.testing.expectEqual(1, cache.changed.constSlice()[0].slot);
    try std.testing.expectEqual([2]usize{ 2, 3 }, uploads.foes);

    actors.foes[0] = null;
    try cache.update(&uploads, &actors, &g);
    try std.testing.expectEqualSlices(usize, &.{1}, cache.casters.constSlice());
    g.foes[0] = .spawn(.slime, v(0, 0, 2));
    actors.prepare(&g, .{}, area);
    try cache.update(&uploads, &actors, &g);
    try std.testing.expectEqual([2]usize{ 3, 4 }, uploads.foes);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, cache.casters.constSlice());
}

test "lamp face culling respects cave and chest shadow flags and draw order" {
    const figures = try std.testing.allocator.create(Figures);
    defer std.testing.allocator.destroy(figures);
    inline for (Figures.shadow_batches) |name| @field(figures, name).bounds = null;
    figures.mouths.bounds = .{ .center = v(0, 0, 6), .radius = 1 };
    figures.vines.bounds = figures.mouths.bounds;
    figures.chests.bounds = .{ .center = v(0, 0, -6), .radius = 1 };
    var actors: Actors = .none;
    actors.mouth_shadows = true;
    actors.vine_shadows = false;
    actors.chest_shadows = true;
    const view = SceneView{ .lamp = .{ .origin = v(0, 0, 0), .direction = v(0, 0, 1), .near = 0.24, .far = 8 } };
    const front = figures.shadowMeshes(&actors, view);
    try std.testing.expectEqualSlices(*const paper.Mesh, &.{&figures.mouths.mesh}, front.constSlice());
    actors.vine_shadows = true;
    const all = figures.shadowMeshes(&actors, .all);
    try std.testing.expectEqualSlices(*const paper.Mesh, &.{ &figures.mouths.mesh, &figures.vines.mesh, &figures.chests.mesh }, all.constSlice());
}

test "lamp face culling keeps straddling geometry, rolled swords and fallen figures" {
    const area = try arena.testArena();
    defer area.destroy();
    const view = LampFace{ .origin = v(0, 0, 0), .direction = v(0, 0, 1), .near = 0.24, .far = 8 };
    try std.testing.expect(view.sees(v(4.6, 0, 4), 0.5));
    try std.testing.expect(!view.sees(v(4.8, 0, 4), 0.5));
    try std.testing.expect(view.sees(v(0, 0, 8.3), 0.31));
    try std.testing.expect(!view.sees(v(0, 0, -1), 0.30));
    var g = game.Game.fresh(area);
    defer g.deinit();
    for ([_]hero_action.Action{ .swing, .heavy, .roll, .stagger }) |action| {
        g.current.action = action;
        g.current.duration = 1;
        for (0..25) |i| {
            g.current.timer = 1 - f(i) / 24;
            g.pos = v(0, 0, 0);
            var hero = figure_pose.prepareHero(&g, area).pose;
            const tip = hero.body.pt(hero.stroke.localEdge(1));
            g.pos = v(4 - tip.x, 0, 4 - tip.z);
            hero = figure_pose.prepareHero(&g, area).pose;
            try std.testing.expect(hero.inView(view));
        }
    }
    g.state = .dead;
    const fallen = figure_pose.prepareHero(&g, area).pose;
    const hand = fallen.body.pt(fallen.stroke.grip());
    const from_hand = LampFace{ .origin = height(hand, hand.y + 0.4), .direction = v(0, -1, 0), .near = 0.24, .far = 8 };
    try std.testing.expect(fallen.inView(from_hand));
}

test "twinned centipede pincer trails follow both tips and fade with the foe" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const foe = &g.foes[0];
    foe.* = .spawn(.twinned_centipede, g.pos);
    foe.state = .windup;
    const visibility = try std.testing.allocator.alloc(f32, g.foes.len);
    defer std.testing.allocator.free(visibility);
    @memset(visibility, 0);
    var buffer: [2 * trail_segments]Layer = undefined;
    var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
    const forward = v(0, 0, 1);
    foe.setWindupProgress(centipede.snapStart(false));
    visibility[0] = 1;
    appendFoeSwooshes(&g, &.{0}, visibility, forward, &layers, area);
    try std.testing.expectEqual(@as(usize, 0), layers.items.len);
    foe.setWindupProgress(0.96);
    appendFoeSwooshes(&g, &.{0}, visibility, forward, &layers, area);
    try std.testing.expectEqual(2 * trail_segments, layers.items.len);
    const alpha = layers.items[0].color.a;
    try std.testing.expect(alpha > 0);
    const tips = swipe_trail.foeEdges(.twinned_centipede, foe, null, g.time, area);
    for (tips.constSlice(), 0..) |edge, side| {
        try std.testing.expectEqual(edge[1], layers.items[side * trail_segments].shape.quad[1]);
    }
    layers.clearRetainingCapacity();
    visibility[0] = 0.5;
    appendFoeSwooshes(&g, &.{0}, visibility, forward, &layers, area);
    try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(alpha)) / 2, @as(f32, @floatFromInt(layers.items[0].color.a)), 1);
    layers.clearRetainingCapacity();
    foe.state = .recover;
    foe.setRecoverProgress(1);
    appendFoeSwooshes(&g, &.{0}, visibility, forward, &layers, area);
    try std.testing.expectEqual(@as(usize, 0), layers.items.len);
    const vision = @import("vision.zig");
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    var actors: Actors = .none;
    defer actors.deinit();
    g.vision.fillRows(0, vision.side, .blank);
    _ = fade.update(&g.vision, 0, 1);
    actors.prepare(&g, .{ .fade = &fade }, area);
    try std.testing.expect(actors.foes[0] == null);
    g.vision.fillRows(0, vision.side, .white);
    const duration = vision.TerrainFade.seconds;
    _ = fade.update(&g.vision, duration * 0.5, 1);
    actors.prepare(&g, .{ .fade = &fade }, area);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), actors.visibility[0], 0.005);
    _ = fade.update(&g.vision, duration, 1);
    g.vision.fillRows(0, vision.side, .blank);
    _ = fade.update(&g.vision, duration * 1.5, 1);
    actors.prepare(&g, .{ .fade = &fade }, area);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), actors.visibility[0], 0.005);
    g.vision.revealAll();
    foe.hp = 0;
    foe.slain = centipede.corpse_hold + centipede.fade_time / 2;
    actors.prepare(&g, .{}, area);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), actors.visibility[0], 0.001);
    foe.slain = centipede.corpse_hold + centipede.fade_time;
    actors.prepare(&g, .{}, area);
    try std.testing.expect(actors.foes[0] == null);
}

test "the textured heavy blade agrees with gameplay contact geometry through impact" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.with(.{ .face = v(0.6, 0, 0.8) }, area);
    defer g.deinit();
    g.clearFoes();
    for ([_]progression.Loadout{ .{}, .{ .right = .{ .buckler, .bow }, .left = .{ .sword, .wand } } }, [_]bool{ false, true }) |loadout, left| {
        g.restoreCharacter(.{ .loadout = loadout });
        g.current.action = .idle;
        g.update(.{ .heavy = true }, area);
        try std.testing.expect(g.current.action == .heavy and g.current.left == left);
        for ([_]f32{ 0.47, 0.58, 0.72 }) |t| {
            g.current.timer = g.current.duration * (1 - t);
            const rig = figure_pose.heroRig(&g, area);
            const contact = melee.CuttingEdge.forAttack(g.pos, g.face, g.current.weapon, t, .{ .strong = true, .left = left }, g.motion.breathLift()).?;
            try std.testing.expect(rl.math.vector3Distance(rig.point(rig.bladePoint(0)), contact.from) < 0.0001);
            try std.testing.expect(rl.math.vector3Distance(rig.point(rig.bladePoint(1)), contact.to) < 0.0001);
        }
    }
}

test "spear thrusts keep the model, trail and hit segment together at contact" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.with(.{
        .face = v(0.6, 0, 0.8),
        .loadout = progression.Loadout{ .right = .{ .spear, .sword } },
    }, area);
    defer g.deinit();
    g.clearFoes();
    for ([_]bool{ false, true }) |strong| {
        g.start(if (strong) .heavy else .swing);
        g.motion.breath = 0.85;
        const t = melee.thrustContact(strong);
        g.current.timer = g.current.duration * (1 - t);
        const rig = figure_pose.heroRig(&g, area);
        const impact = melee.CuttingEdge.forAttack(g.pos, g.face, g.current.weapon, g.actionProgress(), .{ .strong = strong, .left = g.current.left }, g.motion.breathLift()).?;
        const tip = rig.point(rig.bladePoint(1));
        try std.testing.expect(rl.math.vector3Distance(rig.point(rig.bladePoint(0)), impact.from) < 0.0001);
        try std.testing.expect(rl.math.vector3Distance(tip, impact.to) < 0.0001);

        var buffer: [trail_segments]Layer = undefined;
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
        swipe_trail.appendSwoosh(&g, g.face, &layers, .preview);
        try std.testing.expectEqual(trail_segments, layers.items.len);
        try std.testing.expect(rl.math.vector3Distance(tip, layers.items[0].shape.quad[1]) < 0.0001);
    }
}
