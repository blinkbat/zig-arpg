const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const placement = @import("placement.zig");
const wardrobe = @import("wardrobe.zig");
const V = rl.Vector3;
const pick = calc.pick;

pub const Habits = struct {
    notice_range: f32,
    calm_range: f32,
    flee_speed: f32,
    dart_speed: f32,
    leash: f32,
    turn_rate: f32,
    stride_length: f32,
    pause_time: [2]f32,
    dart_time: [2]f32,
    zig_time: [2]f32 = .{ 0.2, 0.45 },
    zig_swerve: f32 = 0.5,
    dodge_swerve: f32 = 1.6,
    shade_range: [2]f32 = .{ 0.8, 1.08 },
};

pub const kinds = [_]placement.Kind{ .rat, .squirrel, .crab };
pub const packs = blk: {
    var names: [kinds.len][]const u8 = undefined;
    for (kinds, &names) |kind, *name| name.* = @tagName(arena.PlacementCap.of(kind).?);
    break :blk names;
};

pub fn Scamper(comptime habits: Habits) type {
    return struct {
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

        const Self = @This();

        pub fn spawn(p: placement.Placement, fitting: wardrobe.Fitting) Self {
            var luck = p.prng();
            const random = luck.random();
            const yaw = p.yawRadians();
            const at = arena.standing(p);
            return .{
                .pos = at,
                .home = at,
                .yaw = yaw,
                .heading = yaw,
                .scale = p.scale,
                .shade = pick(random, habits.shade_range),
                .warmth = calc.between(random, -1, 1),
                .phase = calc.between(random, 0, 24),
                .timer = pick(random, habits.pause_time),
                .luck = luck,
                .fitting = fitting,
            };
        }

        fn rest(s: *Self, random: std.Random) void {
            if (s.state == .flee) s.home = s.pos;
            s.state = .pause;
            s.timer = pick(random, habits.pause_time);
        }

        fn dart(s: *Self, random: std.Random) void {
            s.state = .dart;
            s.timer = pick(random, habits.dart_time);
            s.heading = if (calc.distXZ(s.pos, s.home) > habits.leash)
                calc.yawOf(s.home.subtract(s.pos)) + calc.between(random, -0.7, 0.7)
            else
                calc.between(random, -std.math.pi, std.math.pi);
        }

        fn blocked(s: *Self, random: std.Random) void {
            switch (s.state) {
                .flee => {
                    s.swerve = if (random.boolean()) habits.dodge_swerve else -habits.dodge_swerve;
                    s.timer = habits.zig_time[1];
                },
                .dart => s.rest(random),
                .pause => {},
            }
        }

        pub fn update(s: *Self, player: V, dt: f32, area: *arena.Arena) void {
            const random = s.luck.random();
            const horizontal = calc.distSquaredXZ(s.pos, player);
            const dy = s.pos.y - player.y;
            const near = horizontal + dy * dy;
            if (near < habits.notice_range * habits.notice_range and s.state != .flee) {
                s.state = .flee;
                s.timer = 0;
            }
            s.timer -= dt;
            switch (s.state) {
                .flee => if (near > habits.calm_range * habits.calm_range) s.rest(random) else {
                    if (s.timer <= 0) {
                        s.swerve = calc.between(random, -habits.zig_swerve, habits.zig_swerve);
                        s.timer = pick(random, habits.zig_time);
                    }
                    const away = if (horizontal > 0.0001) calc.yawOf(s.pos.subtract(player)) else s.yaw;
                    s.heading = away + s.swerve;
                },
                .pause => if (s.timer <= 0) s.dart(random),
                .dart => if (s.timer <= 0) s.rest(random),
            }
            const pace: f32 = switch (s.state) {
                .pause => 0,
                .dart => habits.dart_speed,
                .flee => habits.flee_speed,
            };
            s.speed = calc.approach(s.speed, pace, 40 * dt, 40 * dt);
            s.yaw = calc.turnYaw(s.yaw, s.heading, habits.turn_rate * dt);
            if (s.speed > 0) {
                const want = s.speed * dt;
                const next = area.move(s.pos, s.pos.add(calc.heading(s.yaw, 0).scale(want)));
                const moved = calc.distXZ(s.pos, next);
                s.pos = next;
                s.stride += moved / (habits.stride_length * s.scale);
                if (moved < 0.5 * want) s.blocked(random);
            }
            area.settle(&s.pos, &s.fall, dt);
        }

        pub fn gait(s: *const Self) f32 {
            return @min(1, s.speed / habits.dart_speed);
        }

        pub fn stretch(s: *const Self) f32 {
            return calc.ramp(s.speed, habits.dart_speed, habits.flee_speed);
        }
    };
}

pub fn expectBoltsAndSettles(comptime Animal: type, comptime kind: placement.Kind, comptime habits: Habits) !void {
    const tick = @import("sim_time.zig").tick;
    const area = try arena.testArena();
    defer area.destroy();
    var animal = Animal.spawn(.{ .kind = kind, .x = 1, .z = 1, .seed = 5 }, .{});
    const home = animal.run.pos;
    const far = V.init(-20, 0, 20);
    var roamed: f32 = 0;
    for (0..1200) |_| {
        animal.update(far, tick, area);
        roamed = @max(roamed, calc.distXZ(home, animal.run.pos));
    }
    try std.testing.expect(roamed > 0.3 and roamed < habits.leash + habits.dart_speed * habits.dart_time[1] + 0.1);
    const hero = animal.run.pos.add(V.init(-1, 0, 0));
    for (0..90) |_| animal.update(hero, tick, area);
    try std.testing.expectEqual(.flee, animal.run.state);
    try std.testing.expect(calc.distXZ(hero, animal.run.pos) > habits.notice_range);
    for (0..300) |_| animal.update(hero, tick, area);
    try std.testing.expect(calc.distXZ(hero, animal.run.pos) > habits.calm_range);
    try std.testing.expect(animal.run.state != .flee);
    try std.testing.expect(calc.distXZ(hero, animal.run.home) > habits.calm_range);
}
