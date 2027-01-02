const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const scamper = @import("scamper.zig");
const wardrobe = @import("wardrobe.zig");
const tick = @import("sim_time.zig").tick;
const V = rl.Vector3;
const v = V.init;
const shell_pigment = wardrobe.Part.crab_shell.pigment();
const leg_pigment = wardrobe.Part.crab_legs.pigment();
const claw_pigment = wardrobe.Part.crab_claws.pigment();
const eye = 0x2b1a30;

pub const habits = scamper.Habits{
    .notice_range = 2.7,
    .calm_range = 5.6,
    .flee_speed = 3.3,
    .dart_speed = 1.05,
    .leash = 1.7,
    // It strafes, so its travel turns at once while the body swings round behind it.
    .turn_rate = std.math.inf(f32),
    .stride_length = 0.24,
    .pause_time = .{ 0.7, 3.2 },
    .dart_time = .{ 0.25, 0.8 },
    .zig_swerve = 0.35,
};
const swing_rate: f32 = 5;
const guard_rate: f32 = 7;
const lower_rate: f32 = 1.6;

pub const Crab = struct {
    run: scamper.Scamper(habits),
    facing: f32,
    guard: f32 = 0,

    pub fn spawn(p: placement.Placement, fitting: wardrobe.Fitting) Crab {
        return .{ .run = .spawn(p, fitting), .facing = p.yawRadians() };
    }

    pub fn update(c: *Crab, player: V, dt: f32, area: *arena.Arena) void {
        c.run.update(player, dt, area);
        if (c.run.speed > 0) {
            const travel = calc.wrapAngle(c.run.yaw - c.facing);
            c.facing = calc.turnYaw(c.facing, c.run.yaw - std.math.copysign(@as(f32, std.math.pi / 2.0), travel), swing_rate * dt);
        }
        c.guard = calc.approach(c.guard, if (c.run.state == .flee) 1 else 0, lower_rate * dt, guard_rate * dt);
    }

    pub fn pose(c: *const Crab, time: f32) Pose {
        const r = &c.run;
        const t = time + r.phase;
        return .{
            .pos = r.pos,
            .yaw = c.facing,
            .scale = r.scale,
            .shade = r.shade,
            .warmth = r.warmth,
            .travel = r.yaw - c.facing,
            .stride = r.stride,
            .gait = r.gait(),
            .guard = calc.ease(c.guard, 0, 1),
            .feed = (1 - r.gait()) * @sin(t * 3.1),
            .peek = @sin(t * 1.3),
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
    travel: f32 = std.math.pi / 2.0,
    stride: f32 = 0,
    gait: f32 = 0,
    guard: f32 = 0,
    feed: f32 = 0,
    peek: f32 = 0,
    shadow_opacity: f32 = 1,
    fitting: wardrobe.Fitting = .{},

    pub const layout = .crabs;

    const Pen = paper.Figure(paper.Critter);
    const oval = paper.oval;
    const Leg = struct { hip: f32, foot: [2]f32 };
    const legs = [_]Leg{
        .{ .hip = 0.036, .foot = .{ 0.215, 0.1 } },
        .{ .hip = 0.006, .foot = .{ 0.25, 0.028 } },
        .{ .hip = -0.026, .foot = .{ 0.245, -0.055 } },
        .{ .hip = -0.054, .foot = .{ 0.2, -0.13 } },
    };
    const Step = struct {
        reach: f32,
        lift: f32,

        // A planted foot slides back exactly as fast as the body travels.
        fn at(stride: f32) Step {
            const half = habits.stride_length / 4;
            const age = 2 * @mod(stride, 1);
            if (age < 1) return .{ .reach = half * (1 - 2 * age), .lift = 0 };
            return .{ .reach = -half * @cos(std.math.pi * (age - 1)), .lift = 0.036 * @sin(std.math.pi * (age - 1)) };
        }
    };
    const outline = [_][2]f32{ .{ 0.158, 0.03 }, .{ 0.075, 0.084 }, .{ -0.075, 0.084 }, .{ -0.158, 0.03 }, .{ -0.118, -0.05 }, .{ -0.05, -0.09 }, .{ 0.05, -0.09 }, .{ 0.118, -0.05 } };
    const Ring = [outline.len]V;

    fn slab(y: f32, size: f32) Ring {
        var ring: Ring = undefined;
        for (&ring, outline) |*point, at| point.* = v(at[0] * size, y, at[1] * size);
        return ring;
    }

    pub fn append(s: Pose, mesh: *paper.Mesh) void {
        const p = Pen{ .mesh = mesh, .map = .{ .pos = s.pos, .scale = s.scale, .turn = .of(s.yaw) }, .fitting = s.fitting, .shadow_opacity = s.shadow_opacity };
        const cycle = s.stride * std.math.tau;
        const ride = 0.082 + 0.012 * s.guard + 0.006 * s.gait * @sin(2 * cycle);
        s.shell(p, ride);
        s.walk(p, ride);
        for ([_]f32{ -1, 1 }) |side| s.claw(p, side, ride);
    }

    fn shell(s: Pose, p: Pen, ride: f32) void {
        const hue = paper.tempered(shell_pigment, s.shade, s.warmth);
        const hull = p.painted(.crab_shell);
        const under = slab(ride - 0.026, 0.72);
        const rim = slab(ride, 1);
        const brow = slab(ride + 0.034, 0.76);
        paper.fan(hull, v(0, ride - 0.034, 0), &under, paper.tintHex(hue, 0.72));
        paper.strip(hull, &under, &rim, null, paper.tintHex(hue, 0.84));
        paper.strip(hull, &rim, &brow, null, hue);
        paper.fanReversed(hull, v(0, ride + 0.052, -0.008), &brow, paper.tintHex(hue, 1.12));
        for ([_]f32{ -1, 1 }) |side| {
            const root = v(side * 0.032, ride + 0.022, 0.066);
            const tip = v(side * 0.042, ride + 0.074 + 0.007 * side * s.peek, 0.082);
            hull.rod(root, tip, 0.009, 0.007, paper.tintHex(hue, 0.9));
            oval(p, tip.add(v(0, 0.007, 0)), v(0.015, 0.017, 0.015), eye);
        }
    }

    fn walk(s: Pose, p: Pen, ride: f32) void {
        const hue = paper.tempered(leg_pigment, s.shade, s.warmth);
        const pen = p.painted(.crab_legs);
        const along = calc.heading(s.travel, 0).scale(s.gait);
        for ([_]f32{ -1, 1 }, 0..) |side, flank| for (legs, 0..) |leg, i| {
            const step = Step.at(s.stride + 0.5 * calc.number((i + flank) % 2));
            const foot = v(side * leg.foot[0], 0.004 + step.lift * s.gait, leg.foot[1]).add(along.scale(step.reach));
            const hip = v(side * 0.105, ride - 0.006, leg.hip);
            const knee = hip.lerp(foot, 0.56).add(v(0, 0.072, 0));
            pen.rod(hip, knee, 0.016, 0.014, hue);
            pen.rod(knee, foot, 0.013, 0.004, paper.tintHex(hue, 0.84));
        };
    }

    fn claw(s: Pose, p: Pen, side: f32, ride: f32) void {
        const hue = paper.tempered(claw_pigment, s.shade, s.warmth);
        const pen = p.painted(.crab_claws);
        const size: f32 = if (side > 0) 1.25 else 0.95;
        const feeding = (1 - s.guard) * @max(0, side * s.feed);
        const shoulder = v(side * 0.1, ride - 0.002, 0.058);
        const elbow = v(side * 0.168, ride + 0.012, 0.102).lerp(v(side * 0.176, ride + 0.05, 0.088), s.guard);
        const low = v(side * 0.112, ride - 0.016, 0.158).lerp(v(side * 0.05, ride + 0.004, 0.122), feeding);
        const wrist = low.lerp(v(side * 0.152, ride + 0.118, 0.118), s.guard);
        pen.rod(shoulder, elbow, 0.019, 0.02, paper.tintHex(hue, 0.84));
        pen.rod(elbow, wrist, 0.02, 0.017, hue);
        const aim = v(-side * 0.45, -0.1, 1).lerp(v(-side * 0.25, 0.95, 0.5), s.guard).normalize();
        const spread = paper.orthogonal(v(side, 0, 0), aim);
        const palm = wrist.add(aim.scale(0.03 * size));
        oval(pen, palm, v(0.031, 0.03, 0.034).scale(size), hue);
        const open = 0.012 + 0.016 * s.guard + 0.006 * feeding;
        for ([_]f32{ -1, 1 }, [_]f32{ 0.014, 0.01 }) |jaw, thick| {
            const base = palm.add(aim.scale(0.016 * size)).add(spread.scale(jaw * 0.015 * size));
            const tip = base.add(aim.scale(0.054 * size)).add(spread.scale(jaw * (open - 0.008) * size));
            pen.rod(base, tip, thick * size, 0.004 * size, paper.tintHex(hue, 0.78));
        }
    }
};

test "a crab pokes around its spot until the hero comes near, then bolts and settles further off" {
    try scamper.expectBoltsAndSettles(Crab, .crab, habits);
}

test "a crab runs sideways and raises its claws while the hero is close" {
    const area = try arena.testArena();
    defer area.destroy();
    for (0..8) |seed| {
        var c = Crab.spawn(.{ .kind = .crab, .x = 1, .z = 1, .seed = seed }, .{});
        const hero = c.run.pos.add(v(-1, 0, 0));
        for (0..40) |_| {
            const facing = c.facing;
            c.update(hero, tick, area);
            try std.testing.expect(@abs(calc.wrapAngle(c.facing - facing)) <= swing_rate * tick + 1e-5);
        }
        try std.testing.expect(@abs(@cos(c.run.yaw - c.facing)) < 0.35);
        try std.testing.expectEqual(1, c.guard);
        for (0..600) |_| c.update(hero, tick, area);
        try std.testing.expectEqual(0, c.guard);
    }
}

test "a crab's planted feet hold the ground as the body travels" {
    const count = 240;
    const travel = habits.stride_length / @as(f32, count);
    var planted: usize = 0;
    for (0..count) |i| {
        const now = Pose.Step.at(calc.number(i) / count);
        const next = Pose.Step.at(calc.number(i + 1) / count);
        try std.testing.expect(@abs(next.reach - now.reach) < 2 * travel and @abs(next.lift - now.lift) < 2 * travel);
        if (now.lift > 0 or next.lift > 0) continue;
        planted += 1;
        try std.testing.expectApproxEqAbs(-travel, next.reach - now.reach, 1e-5);
    }
    try std.testing.expect(planted >= count / 2 - 1);
}

test "texture rides with a crab's legs and claws" {
    var still = paper.Mesh{};
    defer still.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    const standing = Pose{ .pos = v(0, 0, 0), .yaw = 0.4 };
    paper.appendCrowd(Pose, &.{standing}, null, still.start());
    paper.appendCrowd(Pose, &.{Pose{ .pos = standing.pos, .yaw = standing.yaw, .stride = 0.2, .gait = 1, .guard = 1, .peek = 1 }}, null, moving.start());
    try paper.expectPaintedOn(still.vertices.items, moving.vertices.items);
}
