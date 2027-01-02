const std = @import("std");
const map_format = @import("map_format.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const water_art = @import("water_art.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const vision = @import("vision.zig");
const V = rl.Vector3;
const v = V.init;

const fade_from = 8.0;
const reach = 12.5;
pub const max_group = 4;
pub const light_radius = 1.15;
pub const light_power = 0.20;
pub const light_color = [3]f32{ 0.75, 1.0, 0.34 };
pub const flight_radius = 1.3;
pub const flight_height = 0.55;
const altitude_range = [2]f32{ 0.37, 0.68 };
const bob: f32 = 0.16;

fn flightReach(extent: f32) f32 {
    const vertical = @max(flight_height - altitude_range[0], altitude_range[1] - flight_height) + bob;
    return @sqrt(extent * extent + vertical * vertical);
}

const preview_floor: f32 = 0.22;
const glow_color = rl.Color{ .r = 234, .g = 255, .b = 147, .a = 255 };
const list = @import("list.zig");
const Flies = list.List(rl.Vector4);
const sight_fade = vision.TerrainFade.seconds;

const Fly = struct {
    phase: V,
    speed: V,
    altitude: f32,
    period: f32,
    blink: f32,

    fn init(random: std.Random) Fly {
        return .{
            .phase = v(calc.between(random, 0, std.math.tau), calc.between(random, 0, std.math.tau), calc.between(random, 0, std.math.tau)),
            .speed = v(calc.between(random, 0.28, 0.59), calc.between(random, 0.44, 0.82), calc.between(random, 0.28, 0.59)),
            .altitude = calc.between(random, altitude_range[0], altitude_range[1]),
            .period = calc.between(random, 3.6, 6.2),
            .blink = random.float(f32),
        };
    }

    fn position(f: Fly, group: arena.FireflyGroup, time: f32) V {
        const a = f.phase.add(f.speed.scale(time));
        return group.pos.add(v(
            group.scale * (0.68 * @sin(a.x) + 0.23 * @sin(a.z + a.y)),
            f.altitude + bob * @sin(a.y),
            group.scale * (0.68 * @sin(a.z) + 0.23 * @cos(a.x - a.y)),
        ));
    }

    fn pulse(f: Fly, time: f32) f32 {
        const age = @mod(time / f.period + f.blink, 1);
        return calc.window(age, 0.0, 0.18, 0.25, 0.62);
    }
};

pub const Observer = struct {
    eye: V,
    blindness: f32 = 0,
};

pub const Flock = struct {
    flies: Flies = .{},
    seen: []Seen = &.{},
    eye: V = calc.zero,
    time: f32 = 0,
    map: u64 = 0,

    const Seen = struct { time: f32 = -1, shown: f32 = 0 };

    const Step = struct {
        from: f32,
        to: f32,
        share: f32,

        fn advance(step: Step, seen: *Seen, clear: bool) f32 {
            const target: f32 = if (clear) 1 else 0;
            seen.shown = if (seen.time == step.from) calc.approach(seen.shown, target, step.share, step.share) else target;
            seen.time = step.to;
            return seen.shown;
        }
    };

    pub fn deinit(f: *Flock) void {
        f.flies.deinit();
        list.allocator.free(f.seen);
        f.* = .{};
    }

    fn observe(f: *Flock, groups: usize, eye: V, time: f32, map: u64) Step {
        list.hold(Seen, &f.seen, groups * max_group, .{});
        const jumped = f.map != map or time < f.time or (time == f.time and !std.meta.eql(f.eye, eye));
        const step = Step{ .from = f.time, .to = time, .share = if (jumped) 1 else (time - f.time) / sight_fade };
        f.eye = eye;
        f.time = time;
        f.map = map;
        return step;
    }
};

pub fn gather(flock: *Flock, groups: []const arena.FireflyGroup, observer: ?Observer, time: f32, hour: f32, area: *arena.Arena, view: water_art.LightView) []const rl.Vector4 {
    const flies = &flock.flies;
    flies.clear();
    if (groups.len == 0) return &.{};
    const observer_eye = if (observer) |o| o.eye else null;
    const blindness = if (observer) |o| o.blindness else 0;
    const far = std.math.lerp(reach, vision.blind_radius, blindness);
    const near = std.math.lerp(fade_from, vision.blind_radius * (1 - vision.falloff_fraction), blindness);
    const ground = area.groundMap();
    const floor = ground.floor();
    const step = if (observer_eye) |eye| flock.observe(groups.len, eye, time, area.version()) else null;
    var sight: ?arena.visibility.EyeSection = null;
    for (groups, 0..) |group, g| {
        const active = if (observer_eye != null) group.time.weight(hour) else 1;
        const extent = flight_radius * group.scale;
        if (active == 0 or !view.seesSphere(group.pos.add(v(0, flight_height, 0)), flightReach(extent) + light_radius)) continue;
        if (observer_eye) |pos| {
            const limit = far + extent;
            if (calc.distSquaredXZ(pos, group.pos) >= limit * limit) continue;
        }
        var animation = animate(group, time, if (observer_eye == null) preview_floor else 0);
        for (animation.slice(), 0..) |*fly, i| {
            if (fly.w == 0) continue;
            const at = v(fly.x, fly.y, fly.z);
            if (!view.seesSphere(at, light_radius)) continue;
            const edge = floor.edgeFade(at.x, at.z);
            if (edge == 0) continue;
            if (observer_eye) |pos| {
                const distance = 1 - calc.ease(calc.distXZ(pos, at), near, far);
                if (distance == 0) continue;
                const shown = step.?.advance(&flock.seen[g * max_group + i], ground.overlooks(.{ pos.x, pos.z }, .{ at.x, at.z }, pos.y));
                if (shown == 0) continue;
                const clearance = calc.ease(at.y - (arena.floor_y + area.flightFloor(at)), 0.02, 0.23);
                if (clearance == 0) continue;
                if (sight == null) sight = area.sight().atEye(pos.y, .observer);
                fly.w *= distance * shown * clearance * sight.?.transmission(pos, at).object;
            }
            fly.w *= active * edge;
            if (fly.w > 0) flies.add(fly.*);
        }
    }
    return flies.constSlice();
}

fn animate(group: arena.FireflyGroup, time: f32, minimum: f32) std.BoundedArray(rl.Vector4, max_group) {
    var result: std.BoundedArray(rl.Vector4, max_group) = .{};
    var prng = std.Random.DefaultPrng.init(group.seed ^ 0xf17ef1);
    const random = prng.random();
    const count = random.intRangeAtMost(usize, 2, max_group);
    for (0..count) |_| {
        const fly = Fly.init(random);
        const opacity = std.math.lerp(minimum, 1, fly.pulse(time));
        const at = fly.position(group, time);
        result.appendAssumeCapacity(.init(at.x, at.y, at.z, opacity));
    }
    return result;
}

pub fn preview(time: f32) void {
    const flies = animate(.{ .pos = v(0, 0, 0), .seed = 17 }, time, preview_floor);
    draw(flies.constSlice());
}

pub fn draw(flies: []const rl.Vector4) void {
    for (flies) |fly| {
        const at = v(fly.x, fly.y, fly.z);
        paper.glowShells(at, &.{ 0.027, 0.066 }, &.{ 0.85, 0.10 }, 1, glow_color, fly.w);
    }
}

test "firefly pulses fade in and out independently of smooth local flight" {
    var prng = std.Random.DefaultPrng.init(17);
    const fly = Fly.init(prng.random());
    const peak = (0.22 - fly.blink) * fly.period;
    try std.testing.expectApproxEqAbs(@as(f32, 1), fly.pulse(peak), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), fly.pulse((0.09 - fly.blink) * fly.period), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), fly.pulse((0.435 - fly.blink) * fly.period), 1e-6);
    try std.testing.expectEqual(@as(f32, 0), fly.pulse((0.8 - fly.blink) * fly.period));
    const group = arena.FireflyGroup{ .pos = v(3, 1, -3) };
    const start = fly.position(group, 0);
    var moved: f32 = 0;
    for (0..120) |i| {
        const t = @as(f32, @floatFromInt(i)) * 0.05;
        const at = fly.position(group, t);
        try std.testing.expect(calc.distSquaredXZ(at, group.pos) < flight_radius * flight_radius);
        try std.testing.expect(at.distance(fly.position(group, t + 0.05)) < 0.055);
        moved = @max(moved, at.distance(start));
    }
    try std.testing.expect(moved > 0.7);
}

test "small firefly groups retain the full vertical flight at the screen edge" {
    const group = arena.FireflyGroup{ .pos = v(0, 0, 0), .scale = 0.2 };
    var prng = std.Random.DefaultPrng.init(17);
    var fly = Fly.init(prng.random());
    fly.altitude = altitude_range[0];
    fly.phase.y = -std.math.pi / 2.0;
    const distance = fly.position(group, 0).distance(v(0, flight_height, 0));
    try std.testing.expect(distance > flight_radius * group.scale);
    try std.testing.expect(distance <= flightReach(flight_radius * group.scale));
}

test "a bank outside the screen keeps its firefly light in visible water" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    const groups = [_]arena.FireflyGroup{ .{ .pos = v(0, 3.2, 0) }, .{ .pos = v(6, 3.2, 0) } };
    const screen = @import("scene_view.zig").View{ .ortho = .init(rl.math.matrixOrtho(-2, 2, -5, 0.5, -10, 10)) };
    var lists: [3]Flock = @splat(.{});
    defer for (&lists) |*l| l.deinit();
    const direct = gather(&lists[0], &groups, null, 0, 0, area, .{ .screen = &screen });
    try std.testing.expectEqual(@as(usize, 0), direct.len);
    var water = water_art.VisibleWater{};
    water.reflective.set(water_art.waterPlane(0, true));
    const reflected = gather(&lists[1], &groups, null, 0, 0, area, .{ .screen = &screen, .reflections = &water });
    const expected = gather(&lists[2], groups[0..1], null, 0, 0, area, .{});
    try std.testing.expect(expected.len > 0);
    try std.testing.expectEqualSlices(rl.Vector4, expected, reflected);
}

test "placed fireflies fade at dusk and stay visible beyond ordinary night sight" {
    var map = try map_format.parse("version: 7\nat: fireflies 7 0 seed=17\nat: pier 0 10 w=0.5 d=0.5 top=2\n");
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const at = v(0, area.walkingEye(v(0, 0, 0)), 0);
    const time = 3.2;
    try std.testing.expectEqual(@as(usize, 1), area.fireflies().len);
    const sight_uses = area.sight_uses;
    var lists: [3]Flock = @splat(.{});
    defer for (&lists) |*l| l.deinit();
    try std.testing.expectEqual(@as(usize, 0), gather(&lists[0], area.fireflies(), .{ .eye = at }, time, 12, area, .{}).len);
    try std.testing.expectEqual(sight_uses, area.sight_uses);
    const night = gather(&lists[0], area.fireflies(), .{ .eye = at }, time, 0, area, .{});
    try std.testing.expect(night.len > 0);
    try std.testing.expectEqual(sight_uses + 1, area.sight_uses);
    try std.testing.expectEqualSlices(rl.Vector4, night, gather(&lists[1], area.fireflies(), .{ .eye = at }, time, 0, area, .{}));
    const twilight = gather(&lists[1], area.fireflies(), .{ .eye = at }, time, 17.175, area, .{});
    try std.testing.expectEqual(night.len, twilight.len);
    var distant = false;
    const lantern_reach = vision.sightReach(vision.midnight);
    for (night, twilight) |full, partial| {
        const pos = v(full.x, full.y, full.z);
        try std.testing.expectEqual(pos, v(partial.x, partial.y, partial.z));
        try std.testing.expectApproxEqAbs(full.w * 0.5, partial.w, 1e-5);
        distant = distant or (full.w > 0.1 and calc.distSquaredXZ(at, pos) > lantern_reach * lantern_reach);
    }
    try std.testing.expect(distant);
    const blinded = gather(&lists[1], area.fireflies(), .{ .eye = at, .blindness = 1 }, time, 0, area, .{});
    try std.testing.expectEqual(@as(usize, 0), blinded.len);
    const fly = night[0];
    const close = gather(&lists[1], area.fireflies(), .{ .eye = v(fly.x, at.y, fly.z), .blindness = 1 }, time, 0, area, .{});
    try std.testing.expect(close.len > 0);
    try std.testing.expect(gather(&lists[1], area.fireflies(), null, time, 12, area, .{}).len >= 2);
}

test "fireflies above a cliff fade into view at the climbing hero's eye height" {
    const terrain = arena.terrain;
    var map = try map_format.parse("version: 7\nat: fireflies 3 0 seed=17\n");
    defer map.deinit();
    terrain.paint(&map, 0, 10, -10, 10, 1);
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const foot = v(-0.8, terrain.step - 0.05, 0);
    var fog = vision.Vision{};
    const walking = v(foot.x, fog.eyeHeight(foot, area), foot.z);
    fog.climbing = true;
    const climbing = v(foot.x, fog.eyeHeight(foot, area), foot.z);
    var flock = Flock{};
    defer flock.deinit();
    var settled = Flock{};
    defer settled.deinit();
    const groups = area.fireflies();
    var time: f32 = 3.2;
    try std.testing.expectEqual(@as(usize, 0), gather(&flock, groups, .{ .eye = walking }, time, 0, area, .{}).len);
    for ([_]V{ climbing, climbing, walking }, [_]f32{ 0.5, 1, 0.5 }) |eye, share| {
        time += sight_fade / 2;
        const full = gather(&settled, groups, .{ .eye = climbing }, time, 0, area, .{});
        const fading = gather(&flock, groups, .{ .eye = eye }, time, 0, area, .{});
        try std.testing.expect(full.len > 0);
        try std.testing.expectEqual(full.len, fading.len);
        for (full, fading) |whole, part| try std.testing.expectApproxEqAbs(whole.w * share, part.w, 1e-4);
    }
    time += sight_fade;
    try std.testing.expectEqual(@as(usize, 0), gather(&flock, groups, .{ .eye = walking }, time, 0, area, .{}).len);
}
