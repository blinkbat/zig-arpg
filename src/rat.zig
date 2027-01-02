const std = @import("std");
const placement = @import("placement.zig");
const rl = @import("raylib");
const paper = @import("paper.zig");
const arena = @import("arena.zig");
const scamper = @import("scamper.zig");
const wardrobe = @import("wardrobe.zig");
const tick = @import("sim_time.zig").tick;
const V = rl.Vector3;
const v = V.init;
const fur = wardrobe.Part.fur.pigment();
const skin = 0xc79488;
const eye = 0x1e1a18;

pub const habits = scamper.Habits{
    .notice_range = 3.2,
    .calm_range = 7.5,
    .flee_speed = 4.86,
    .dart_speed = 1.53,
    .leash = 2.0,
    .turn_rate = 16.0,
    .stride_length = 0.52,
    .pause_time = .{ 0.35, 1.9 },
    .dart_time = .{ 0.12, 0.45 },
};

pub const Rat = struct {
    run: scamper.Scamper(habits),

    pub fn spawn(p: placement.Placement, fitting: wardrobe.Fitting) Rat {
        return .{ .run = .spawn(p, fitting) };
    }

    pub fn update(rat: *Rat, player: V, dt: f32, area: *arena.Arena) void {
        rat.run.update(player, dt, area);
    }

    pub fn pose(rat: *const Rat, time: f32) Pose {
        const r = &rat.run;
        const t = time + r.phase;
        const sniff = if (r.state == .pause) @max(0, @sin(t * 1.7)) * @sin(t * 23) else 0;
        return .{
            .pos = r.pos,
            .yaw = r.yaw,
            .scale = r.scale,
            .shade = r.shade,
            .warmth = r.warmth,
            .stride = r.stride,
            .gait = r.gait(),
            .stretch = r.stretch(),
            .sniff = sniff,
            .sway = @sin(t * 2.3),
            .fitting = r.fitting,
        };
    }
};

pub const Pose = struct {
    pos: V,
    yaw: f32,
    scale: f32 = 1,
    shade: f32 = 1,
    warmth: f32 = 0,
    stride: f32 = 0,
    gait: f32 = 0,
    stretch: f32 = 0,
    sniff: f32 = 0,
    sway: f32 = 0,
    shadow_opacity: f32 = 1,
    fitting: wardrobe.Fitting = .{},

    pub const layout = .rats;

    const Pen = paper.Figure(paper.Critter);
    const oval = paper.oval;

    pub fn append(s: Pose, mesh: *paper.Mesh) void {
        const cycle = s.stride * std.math.tau;
        const weight = s.gait * @cos(cycle);
        const p = Pen{ .mesh = mesh, .map = .{ .pos = s.pos, .scale = s.scale, .turn = .of(s.yaw), .lean = 0.26 * weight }, .fitting = s.fitting, .shadow_opacity = s.shadow_opacity };
        var legs = p;
        legs.map.lean = 0;
        const leg_coat = legs.painted(.fur);
        const coat = p.painted(.fur);
        const hair = paper.tempered(fur, s.shade, s.warmth);
        const pink = paper.tempered(skin, s.shade, s.warmth);
        const bound = s.gait * @abs(@sin(cycle));
        const hip = v(0, 0.13 + 0.018 * bound - 0.009 * s.stretch, -0.047);
        const chest = v(0, 0.104 + 0.012 * bound - 0.008 * s.stretch, 0.062 + 0.02 * s.stretch);
        oval(coat, hip, v(0.137, 0.109, 0.145 + 0.015 * s.stretch), hair);
        oval(coat, chest, v(0.093, 0.078, 0.103), hair);
        const skull = chest.add(v(0, 0.025 + 0.01 * s.sniff, 0.085));
        const nose = skull.add(v(0, -0.03 + 0.012 * s.sniff, 0.12));
        coat.rod(skull, nose, 0.048, 0.012, hair);
        p.rod(nose, nose.add(v(0, 0, 0.014)), 0.013, 0.005, pink);
        for ([_]f32{ -1, 1 }) |side| {
            oval(p, skull.add(v(side * 0.034, 0.038, -0.012)), v(0.022, 0.024, 0.007), pink);
            oval(p, skull.add(v(side * 0.033, 0.004, 0.045)), v(0.009, 0.009, 0.009), eye);
            for ([_]f32{ 0.4, 0 }, [_]V{ chest.add(v(side * 0.066, -0.03, 0.018)), hip.add(v(side * 0.094, -0.042, -0.03)) }) |lag, joint| {
                const step = cycle + lag;
                const foot = v(joint.x, 0.01 + 0.035 * s.gait * @max(0, -side * @cos(step)), joint.z - side * 0.062 * s.gait * @sin(step));
                leg_coat.rod(p.map.local(joint), foot, 0.027, 0.011, hair);
                legs.rod(foot, foot.add(v(0, 0, 0.03)), 0.011, 0.007, pink);
            }
        }
        var root = hip.add(v(0, -0.02, -0.12));
        const segments = 3;
        for (1..segments + 1) |i| {
            const k = @as(f32, @floatFromInt(i)) / segments;
            const tip = hip.add(v((0.07 * s.sway - 0.038 * weight) * k * k, -0.02 - 0.11 * k + 0.026 * k * k, -0.12 - 0.3 * k));
            p.rod(root, tip, 0.016 * (1.25 - k), 0.016 * (1 - k) + 0.003, pink);
            root = tip;
        }
    }
};

test "a rat pokes around its spot until the hero comes near, then bolts and settles further off" {
    try scamper.expectBoltsAndSettles(Rat, .rat, habits);
}

test "a rat only notices a hero within reach across terrain levels" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var rat = Rat.spawn(.{ .kind = .rat, .x = 0, .z = 0 }, .{});
    const far_above = v(0, arena.terrain.levelRise(arena.terrain.max_level), 0);
    rat.update(far_above, tick, area);
    try std.testing.expectEqual(.pause, rat.run.state);
    rat.update(rat.run.pos, tick, area);
    try std.testing.expectEqual(.flee, rat.run.state);
    rat.update(far_above, tick, area);
    try std.testing.expectEqual(.pause, rat.run.state);
}

test "placed rats vary slightly in coat and keep their own look on every load" {
    var lightest: f32 = 0;
    var darkest: f32 = 2;
    var warmest: f32 = -1;
    var coolest: f32 = 1;
    for (0..64) |seed| {
        const p = placement.Placement{ .kind = .rat, .x = 2, .z = -3, .seed = seed };
        const rat = Rat.spawn(p, .{});
        try std.testing.expectEqual(rat.run.shade, Rat.spawn(p, .{}).run.shade);
        try std.testing.expect(rat.run.shade >= habits.shade_range[0] and rat.run.shade <= habits.shade_range[1]);
        lightest = @max(lightest, rat.run.shade);
        darkest = @min(darkest, rat.run.shade);
        warmest = @max(warmest, rat.run.warmth);
        coolest = @min(coolest, rat.run.warmth);
    }
    try std.testing.expect(lightest - darkest > 0.6 * (habits.shade_range[1] - habits.shade_range[0]));
    try std.testing.expect(warmest > 0.6 and coolest < -0.6);
    const scale = @import("jitter.zig").bounds(.rat).scale;
    try std.testing.expect(scale.lo < 1 and scale.hi > 1 and scale.hi / scale.lo < 1.5);
}

test "a rat carries its broad back over alternating feet" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ 0, 0.5 }, [_]f32{ 1, -1 }) |stride, side| {
        const pose = Pose{ .pos = v(0, 0, 0), .yaw = 0, .stride = stride, .gait = 1 };
        pose.append(mesh.start());
        var top = pose.pos;
        var left: f32 = 0;
        var right: f32 = 0;
        var planted = false;
        for (mesh.vertices.items) |vertex| {
            const p = vertex.p;
            if (p.y > top.y) top = p;
            left = @min(left, p.x);
            right = @max(right, p.x);
            if (side * p.x > 0.08 and p.y < 0.012) planted = true;
        }
        try std.testing.expect(right - left > 0.25);
        try std.testing.expect(top.x * side > 0.05 and planted);
    }
}

test "texture rides with a rat's legs, head and tail as it runs and sniffs" {
    var still = paper.Mesh{};
    defer still.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    const standing = Pose{ .pos = v(0, 0, 0), .yaw = 0.4 };
    paper.appendCrowd(Pose, &.{standing}, null, still.start());
    paper.appendCrowd(Pose, &.{Pose{ .pos = standing.pos, .yaw = standing.yaw, .stride = 0.3, .gait = 1, .stretch = 1, .sniff = 1, .sway = 1 }}, null, moving.start());
    try paper.expectPaintedOn(still.vertices.items, moving.vertices.items);
}
