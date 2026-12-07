const std = @import("std");
const rl = @import("raylib");
const paper = @import("paper.zig");
const world = @import("world.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const wardrobe = @import("wardrobe.zig");
const V = rl.Vector3;
const v = V.init;
const fur = wardrobe.Part.fur.pigment();
const skin = 0xc79488;
const eye = 0x1e1a18;

const notice_range = 3.2;
const calm_range = 7.5;
const flee_speed = 4.86;
const dart_speed = 1.53;
const leash = 2.0;
const turn_rate = 16.0;
const stride_length = 0.52;
const pause_time = [2]f32{ 0.35, 1.9 };
const dart_time = [2]f32{ 0.12, 0.45 };
const zig_time = [2]f32{ 0.2, 0.45 };
const zig_swerve = 0.5;
const dodge_swerve = 1.6;
const shade_range = [2]f32{ 0.8, 1.08 };

fn pick(random: std.Random, range: [2]f32) f32 {
    return calc.between(random, range[0], range[1]);
}

fn wrapped(angle: f32) f32 {
    return std.math.atan2(@sin(angle), @cos(angle));
}

pub const Rat = struct {
    pos: V,
    home: V,
    yaw: f32,
    heading: f32,
    swerve: f32 = 0,
    scale: f32,
    shade: f32,
    warmth: f32,
    phase: f32,
    speed: f32 = 0,
    stride: f32 = 0,
    fall: f32 = 0,
    timer: f32,
    state: enum { pause, dart, flee } = .pause,
    luck: std.Random.DefaultPrng,
    fitting: wardrobe.Fitting = .{},

    pub fn spawn(p: world.Placement, fitting: wardrobe.Fitting) Rat {
        var luck = std.Random.DefaultPrng.init(p.seed ^ @as(u64, @bitCast([2]f32{ p.x, p.z })));
        const random = luck.random();
        const yaw = std.math.degreesToRadians(@rem(p.yaw, 360));
        const at = arena.standing(p);
        return .{
            .pos = at,
            .home = at,
            .yaw = yaw,
            .heading = yaw,
            .scale = p.scale,
            .shade = pick(random, shade_range),
            .warmth = calc.between(random, -1, 1),
            .phase = calc.between(random, 0, 24),
            .timer = pick(random, pause_time),
            .luck = luck,
            .fitting = fitting,
        };
    }

    fn rest(r: *Rat, random: std.Random) void {
        if (r.state == .flee) r.home = r.pos;
        r.state = .pause;
        r.timer = pick(random, pause_time);
    }

    fn dart(r: *Rat, random: std.Random) void {
        r.state = .dart;
        r.timer = pick(random, dart_time);
        r.heading = if (calc.distXZ(r.pos, r.home) > leash)
            calc.yawOf(r.home.subtract(r.pos)) + calc.between(random, -0.7, 0.7)
        else
            calc.between(random, -std.math.pi, std.math.pi);
    }

    fn blocked(r: *Rat, random: std.Random) void {
        switch (r.state) {
            .flee => {
                r.swerve = if (random.boolean()) dodge_swerve else -dodge_swerve;
                r.timer = zig_time[1];
            },
            .dart => r.rest(random),
            .pause => {},
        }
    }

    pub fn update(r: *Rat, player: V, dt: f32, area: *arena.Arena) void {
        const random = r.luck.random();
        const near = calc.distSquaredXZ(r.pos, player);
        if (near < notice_range * notice_range and r.state != .flee) {
            r.state = .flee;
            r.timer = 0;
        }
        r.timer -= dt;
        switch (r.state) {
            .flee => if (near > calm_range * calm_range) r.rest(random) else {
                if (r.timer <= 0) {
                    r.swerve = calc.between(random, -zig_swerve, zig_swerve);
                    r.timer = pick(random, zig_time);
                }
                const away = if (near > 0.0001) calc.yawOf(r.pos.subtract(player)) else r.yaw;
                r.heading = away + r.swerve;
            },
            .pause => if (r.timer <= 0) r.dart(random),
            .dart => if (r.timer <= 0) r.rest(random),
        }
        const pace: f32 = switch (r.state) {
            .pause => 0,
            .dart => dart_speed,
            .flee => flee_speed,
        };
        r.speed = calc.approach(r.speed, pace, 40 * dt, 40 * dt);
        r.yaw = wrapped(r.yaw + std.math.clamp(wrapped(r.heading - r.yaw), -turn_rate * dt, turn_rate * dt));
        if (r.speed > 0) {
            const want = r.speed * dt;
            const next = area.move(r.pos, v(r.pos.x + @sin(r.yaw) * want, r.pos.y, r.pos.z + @cos(r.yaw) * want));
            const moved = calc.distXZ(r.pos, next);
            r.pos = next;
            r.stride += moved / (stride_length * r.scale);
            if (moved < 0.5 * want) r.blocked(random);
        }
        area.settle(&r.pos, &r.fall, dt);
    }

    pub fn pose(r: Rat, time: f32) Pose {
        const t = time + r.phase;
        const sniff = if (r.state == .pause) @max(0, @sin(t * 1.7)) * @sin(t * 23) else 0;
        return .{
            .pos = r.pos,
            .yaw = r.yaw,
            .scale = r.scale,
            .shade = r.shade,
            .warmth = r.warmth,
            .stride = r.stride,
            .gait = @min(1, r.speed / dart_speed),
            .stretch = std.math.clamp((r.speed - dart_speed) / (flee_speed - dart_speed), 0, 1),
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
    fitting: wardrobe.Fitting = .{},

    pub const part = .fur;
    pub const layout = .rats;

    const Map = struct {
        pose: Pose,
        turn: calc.Rotation,
        lean: f32 = 0,
        pub const rod_sides = 4;

        pub fn point(m: Map, p: V) V {
            return m.pose.pos.add(m.turn.yaw(m.local(p)).scale(m.pose.scale));
        }

        fn local(m: Map, p: V) V {
            return v(p.x + m.lean * p.y, p.y - m.lean * p.x, p.z);
        }
    };
    const Pen = paper.Figure(Map);
    const oval = paper.oval;

    fn tinted(s: Pose, pigment: u24) u24 {
        const warm = [3]f32{ 1 + 0.07 * s.warmth, 1, 1 - 0.09 * s.warmth };
        var out: u24 = 0;
        inline for (warm, 0..) |w, i| {
            const shift = 16 - 8 * i;
            const channel: f32 = @floatFromInt((pigment >> shift) & 0xff);
            out |= @as(u24, @intFromFloat(@min(255, channel * w * s.shade))) << shift;
        }
        return out;
    }

    pub fn still(s: Pose) Pose {
        return .{ .pos = s.pos, .yaw = s.yaw, .scale = s.scale, .shade = s.shade, .warmth = s.warmth, .fitting = s.fitting };
    }

    pub fn append(s: Pose, mesh: *paper.Mesh) void {
        const cycle = s.stride * std.math.tau;
        const weight = s.gait * @cos(cycle);
        const p = Pen{ .mesh = mesh, .map = .{ .pose = s, .turn = .of(s.yaw), .lean = 0.26 * weight }, .fitting = s.fitting };
        var legs = p;
        legs.map.lean = 0;
        const leg_coat = legs.painted(.fur);
        const coat = p.painted(.fur);
        const hair = s.tinted(fur);
        const pink = s.tinted(skin);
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
    const tick = @import("game.zig").tick;
    const area = try arena.testArena();
    defer area.destroy();
    var rat = Rat.spawn(.{ .kind = .rat, .x = 1, .z = 1, .seed = 5 }, .{});
    const home = rat.pos;
    const far = v(-20, 0, 20);
    var roamed: f32 = 0;
    for (0..1200) |_| {
        rat.update(far, tick, area);
        roamed = @max(roamed, calc.distXZ(home, rat.pos));
    }
    try std.testing.expect(roamed > 0.3 and roamed < leash + dart_speed * dart_time[1] + 0.1);
    const hero = rat.pos.add(v(-1, 0, 0));
    for (0..90) |_| rat.update(hero, tick, area);
    try std.testing.expectEqual(.flee, rat.state);
    try std.testing.expect(calc.distXZ(hero, rat.pos) > notice_range);
    for (0..240) |_| rat.update(hero, tick, area);
    try std.testing.expect(calc.distXZ(hero, rat.pos) > calm_range);
    try std.testing.expect(rat.state != .flee);
    try std.testing.expect(calc.distXZ(hero, rat.home) > calm_range);
}

test "placed rats vary slightly in coat and keep their own look on every load" {
    var lightest: f32 = 0;
    var darkest: f32 = 2;
    var warmest: f32 = -1;
    var coolest: f32 = 1;
    for (0..64) |seed| {
        const p = world.Placement{ .kind = .rat, .x = 2, .z = -3, .seed = seed };
        const rat = Rat.spawn(p, .{});
        try std.testing.expectEqual(rat.shade, Rat.spawn(p, .{}).shade);
        try std.testing.expect(rat.shade >= shade_range[0] and rat.shade <= shade_range[1]);
        lightest = @max(lightest, rat.shade);
        darkest = @min(darkest, rat.shade);
        warmest = @max(warmest, rat.warmth);
        coolest = @min(coolest, rat.warmth);
    }
    try std.testing.expect(lightest - darkest > 0.6 * (shade_range[1] - shade_range[0]));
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
