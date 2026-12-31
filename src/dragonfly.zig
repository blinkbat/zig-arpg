const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const map_format = @import("map_format.zig");
const paper = @import("paper.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const wing_length = @import("dragonfly_perch.zig").wing_length;
const Perch = arena.Perch;
const V = rl.Vector3;
const v = V.init;
const between = calc.between;

const reach: f32 = 17;
const fade_from: f32 = 14.5;

const legs = 5;
const dart_share: f32 = 0.34;
const rest_share = [2]f32{ 0.34, 0.52 };
const roam = [2]f32{ 0.7, 2.6 };
const climb = [2]f32{ -0.15, 0.85 };
const take_off: f32 = 0.22;
const wary_near: f32 = 0.9;
const wary_far: f32 = 2.7;
const dodge_out: f32 = 1.3;
const dodge_up: f32 = 0.8;
const clearance = [2]f32{ 0.05, 0.3 };
const shelter_from = [2]f32{ 0.05, 0.4 };
const wing_rate: f32 = 58;
const stand: f32 = 0.055;

const Flight = struct {
    perch: V,
    home_yaw: f32,
    period: f32,
    rest: f32,
    offset: f32,
    seed: u64,

    fn of(perch: *const Perch) Flight {
        var prng = std.Random.DefaultPrng.init(perch.seed);
        const r = prng.random();
        const period = between(r, 12, 19);
        return .{
            .perch = perch.pos,
            .home_yaw = perch.yaw,
            .period = period,
            .rest = period * between(r, rest_share[0], rest_share[1]),
            .offset = between(r, 0, period),
            .seed = r.int(u64),
        };
    }

    const Moment = struct { pos: V, yaw: f32, airborne: f32 };

    fn pose(f: *const Flight, perch: *const Perch, moment: Moment) Pose {
        return .{
            .pos = moment.pos,
            .yaw = moment.yaw,
            .scale = perch.scale,
            .airborne = moment.airborne,
            .shade = 0.84 + 0.3 * f.offset / f.period,
            .warmth = 2 * (f.rest / f.period - rest_share[0]) / (rest_share[1] - rest_share[0]) - 1,
            .sway = perch.sway * (1 - moment.airborne),
            .fitting = perch.fitting,
        };
    }

    fn stops(f: *const Flight, round: u64) [legs + 1]V {
        var prng = std.Random.DefaultPrng.init(f.seed +% round *% calc.seed_mix);
        const r = prng.random();
        var points: [legs + 1]V = @splat(f.perch);
        for (points[1..legs]) |*point| {
            const angle = between(r, 0, std.math.tau);
            const far = between(r, roam[0], roam[1]);
            point.* = f.perch.add(v(far * @cos(angle), between(r, climb[0], climb[1]), far * @sin(angle)));
        }
        return points;
    }

    fn at(f: *const Flight, time: f32) Moment {
        const clock = @max(0, time) + f.offset;
        const round = @floor(clock / f.period);
        const age = clock - round * f.period;
        if (age <= f.rest) return .{ .pos = f.perch, .yaw = f.home_yaw, .airborne = 0 };
        const span = (f.period - f.rest) / legs;
        const aloft = age - f.rest;
        const leg = @min(legs - 1, @as(usize, @intFromFloat(aloft / span)));
        const part = aloft / span - @as(f32, @floatFromInt(leg));
        const points = f.stops(@intFromFloat(round));
        const heading = f.yawOn(&points, leg);
        const turning = f.yawOn(&points, if (leg == 0) legs else leg - 1);
        const landing = leg == legs - 1;
        const facing = if (landing and part > dart_share)
            turn(heading, f.home_yaw, calc.ease(part, dart_share, 0.8))
        else
            turn(turning, heading, calc.ease(part, 0, 0.5 * dart_share));
        const lifted = calc.ease(aloft, 0, take_off);
        const airborne = if (landing) lifted * (1 - calc.ease(part, 0.7 * dart_share, 1.5 * dart_share)) else lifted;
        const bob = v(0.05 * @sin(1.9 * clock), 0.045 * @sin(3.1 * clock), 0.05 * @cos(2.3 * clock)).scale(airborne);
        return .{ .pos = points[leg].lerp(points[leg + 1], calc.ease(part, 0, dart_share)).add(bob), .yaw = facing, .airborne = airborne };
    }

    fn yawOn(f: *const Flight, points: *const [legs + 1]V, leg: usize) f32 {
        return if (leg == legs) f.home_yaw else calc.yawOf(points[leg + 1].subtract(points[leg]));
    }

    fn wary(f: *const Flight, time: f32, hero: V) Moment {
        var moment = f.at(time);
        const delta = moment.pos.subtract(hero);
        const distance = @sqrt(delta.x * delta.x + delta.z * delta.z);
        const alarm = 1 - calc.ease(distance, wary_near, wary_far);
        if (alarm == 0) return moment;
        const away = alarm * dodge_out / @max(distance, 0.35);
        moment.pos = moment.pos.add(v(delta.x * away, alarm * dodge_up, delta.z * away));
        moment.airborne = @max(moment.airborne, calc.ease(alarm, 0, 0.12));
        return moment;
    }
};

fn turn(from: f32, to: f32, t: f32) f32 {
    return calc.wrapAngle(from + calc.wrapAngle(to - from) * t);
}

pub const Watcher = struct {
    pos: V,
    vision: *const vision.Vision,
    fade: ?*const vision.TerrainFade,
};

pub fn gather(swarm: []?Pose, watcher: Watcher, time: f32, hour: f32, rain: f32, area: *arena.Arena) void {
    @memset(swarm, null);
    if (area.skybox().covered(area.underground())) return;
    const dry = 1 - calc.ease(rain, shelter_from[0], shelter_from[1]);
    if (dry == 0) return;
    const floor = area.groundMap().floor();
    for (area.dragonflies(), swarm) |*perch, *shown| {
        const distance = calc.distXZ(perch.pos, watcher.pos);
        if (distance >= reach) continue;
        const active = dry * perch.time.weight(hour);
        if (active == 0) continue;
        const flight = Flight.of(perch);
        const moment = flight.wary(time, watcher.pos);
        if (watcher.vision.renderOpacity(watcher.pos, moment.pos, watcher.fade, area) == 0) continue;
        var pose = flight.pose(perch, moment);
        var clear: f32 = 1;
        if (moment.airborne > 0) {
            const height = moment.pos.y - (arena.floor_y + area.flightFloor(moment.pos));
            clear = std.math.lerp(1, calc.ease(height, clearance[0], clearance[1]), moment.airborne);
            pose.beat = @mod(time * wing_rate + flight.offset, std.math.tau);
        }
        const near = 1 - calc.ease(distance, fade_from, reach);
        const contained = active * clear * near * floor.edgeFade(moment.pos.x, moment.pos.z);
        if (contained == 0) continue;
        pose.opacity = contained;
        shown.* = pose;
    }
}

pub fn rest(swarm: []?Pose, perches: []const Perch) void {
    @memset(swarm, null);
    for (perches, swarm) |*perch, *shown| {
        const flight = Flight.of(perch);
        shown.* = flight.pose(perch, .{ .pos = perch.pos, .yaw = perch.yaw, .airborne = 0 });
    }
}

const chitin = wardrobe.Part.dragonfly_body.pigment();
const membrane = wardrobe.Part.dragonfly_wings.pigment();

pub const Pose = struct {
    pos: V,
    yaw: f32 = 0,
    scale: f32 = 1,
    airborne: f32 = 0,
    beat: f32 = 0,
    shade: f32 = 1,
    warmth: f32 = 0,
    // How far the reed below carries it in the wind.
    sway: f32 = 0,
    opacity: f32 = 1,
    fitting: wardrobe.Fitting = .{},

    pub const layout = .dragonflies;

    const Pen = paper.Figure(paper.Critter);

    pub fn preview(at: V, time: f32) Pose {
        return .{ .pos = at, .yaw = 0.8, .airborne = 0.5 - 0.5 * @cos(0.9 * time), .beat = @mod(time * wing_rate, std.math.tau) };
    }

    fn dyed(s: Pose, pigment: u24, factor: f32) u24 {
        return s.warmed(pigment, factor, 0.4);
    }

    fn veined(s: Pose, factor: f32) u24 {
        return s.warmed(membrane, factor, 0.08);
    }

    fn warmed(s: Pose, pigment: u24, factor: f32, hue: f32) u24 {
        const k = s.shade * factor;
        return paper.tintChannels(pigment, .{ k * (1 + hue * s.warmth), k, k * (1 - 0.4 * hue * s.warmth) });
    }

    pub fn append(s: Pose, mesh: *paper.Mesh) void {
        const first = mesh.vertices.items.len;
        const p = Pen{ .mesh = mesh, .map = .{ .pos = s.pos, .scale = s.scale, .turn = .of(s.yaw) }, .fitting = s.fitting, .alpha = calc.toByte(s.opacity), .shadow_opacity = s.opacity };
        s.body(p.painted(.dragonfly_body));
        for ([_]f32{ -1, 1 }) |side| {
            s.wing(p.painted(.dragonfly_wings), side, 0.052, wing_length, 0.10, 0);
            s.wing(p.painted(.dragonfly_wings), side, -0.018, 0.285, -0.075, 0.45 * std.math.pi);
        }
        if (s.sway > 0) for (mesh.vertices.items[first..]) |*vertex| {
            vertex.arm = s.sway;
        };
    }

    fn body(s: Pose, p: Pen) void {
        const y = stand;
        const coat = s.dyed(chitin, 1);
        const dark = s.dyed(chitin, 0.62);
        paper.oval(p, v(0, y, 0.03), v(0.036, 0.040, 0.062), coat);
        paper.oval(p, v(0, y + 0.004, 0.106), v(0.022, 0.024, 0.022), dark);
        for ([_]f32{ -1, 1 }) |side| paper.oval(p, v(0.021 * side, y + 0.013, 0.116), v(0.021, 0.022, 0.022), s.dyed(0x8c3f33, 1));
        const droop = 0.018 * (1 - s.airborne);
        const joints = [_]struct { z: f32, r: f32 }{ .{ .z = -0.02, .r = 0.024 }, .{ .z = -0.11, .r = 0.017 }, .{ .z = -0.20, .r = 0.018 }, .{ .z = -0.31, .r = 0.021 } };
        for (joints[0 .. joints.len - 1], joints[1..], 0..) |a, b, i| {
            p.rod(v(0, y + droop * a.z / 0.31, a.z), v(0, y + droop * b.z / 0.31, b.z), a.r, b.r, if (i % 2 == 0) coat else dark);
        }
        for ([_]f32{ -1, 1 }) |side| for ([_]f32{ 0.06, 0.03, 0.0 }) |z| {
            const hip = v(0.02 * side, y - 0.025, z);
            const foot = v(std.math.lerp(0.034, 0.018, s.airborne) * side, std.math.lerp(0, y - 0.045, s.airborne), z + std.math.lerp(0.012, -0.03, s.airborne));
            p.rod(hip, foot, 0.006, 0.004, dark);
        };
    }

    fn wing(s: Pose, p: Pen, side: f32, z: f32, length: f32, sweep: f32, lag: f32) void {
        const angle = std.math.lerp(0.06, 0.15 + 0.62 * @sin(s.beat + lag), s.airborne);
        const root = v(0.018 * side, stand + 0.032, z);
        const across = v(side * @cos(angle), @sin(angle), 0);
        const lead = root.add(across.scale(0.62 * length)).add(v(0, 0, 0.70 * sweep));
        const tip = root.add(across.scale(length)).add(v(0, 0, sweep));
        const trail = root.add(across.scale(0.68 * length)).add(v(0, 0, sweep - 0.088));
        const inner = root.add(across.scale(0.16 * length)).add(v(0, 0, -0.036));
        const pale = s.veined(1);
        p.tri(root, lead, inner, s.veined(0.86));
        p.tri(lead, trail, inner, pale);
        p.tri(lead, tip, trail, s.veined(1.07));
        const mark = root.add(across.scale(0.84 * length)).add(v(0, 0.003, 0.92 * sweep));
        p.tri(mark, tip.add(v(0, 0.003, 0)), mark.add(v(0, 0, -0.028)), s.dyed(chitin, 0.8));
    }
};

fn testFlight() Flight {
    const at = v(0.05, arena.floor_y + 1.3, 0);
    return .of(&.{ .ground = at, .pos = at });
}

test "a dragonfly rests on its reed, darts between hovers and comes home without a jump" {
    const f = testFlight();
    const step: f32 = 1.0 / 120.0;
    var rested: f32 = 0;
    var hovering: f32 = 0;
    var farthest: f32 = 0;
    var fastest: f32 = 0;
    var last = f.at(0);
    var t = step;
    while (t < 3 * f.period) : (t += step) {
        const now = f.at(t);
        const speed = now.pos.distance(last.pos) / step;
        fastest = @max(fastest, speed);
        farthest = @max(farthest, now.pos.distance(f.perch));
        try std.testing.expect(@abs(calc.wrapAngle(now.yaw - last.yaw)) < 0.35);
        try std.testing.expect(@abs(now.airborne - last.airborne) < 0.1);
        if (now.airborne == 0) {
            rested += step;
            try std.testing.expect(now.pos.distance(f.perch) < 0.02);
        } else if (speed < 0.4) hovering += step;
        last = now;
    }
    try std.testing.expect(rested > 3 * 0.33 * f.period);
    try std.testing.expect(hovering > 3);
    try std.testing.expect(fastest > 2 and fastest < 16);
    try std.testing.expect(farthest > roam[0] and farthest < roam[1] + climb[1] + 0.2);
}

test "walking up to a perched dragonfly lifts it off and leaving lets it settle back" {
    const f = testFlight();
    const perched = f.period - f.offset + 0.4 * f.rest;
    try std.testing.expectEqual(f.perch, f.wary(perched, v(wary_far + 0.2, 0, 0)).pos);
    var last = f.wary(perched, v(wary_far + 0.2, 0, 0));
    var x: f32 = wary_far + 0.2;
    while (x > -wary_far - 0.3) : (x -= 0.04) {
        const now = f.wary(perched, v(x, 0, 0.3));
        try std.testing.expect(now.pos.distance(last.pos) < 0.3);
        last = now;
    }
    try std.testing.expectEqual(f.perch, last.pos);
    const startled = f.wary(perched, v(0.8, 0, 0));
    try std.testing.expect(startled.airborne == 1 and startled.pos.y > f.perch.y + 0.6 and startled.pos.x < f.perch.x - 0.8);
}

test "placed dragonflies fly by day and fade for night, rain and distance" {
    var map = try map_format.parse("version: 9\n");
    defer map.deinit();
    for (0..12) |i| _ = try map.add(.{ .kind = if (i >= 8) .dragonfly else .cattails, .x = -9 + 6.2 * @as(f32, @floatFromInt(i % 4)), .z = -8 + 6.2 * @as(f32, @floatFromInt(i / 4)), .lift = 1, .seed = i });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var fog = vision.Vision{};
    fog.everything = true;
    const watcher = Watcher{ .pos = v(0, 0, 14), .vision = &fog, .fade = null };
    var swarm: [4]?Pose = undefined;
    const Count = struct {
        fn of(poses: []const ?Pose) usize {
            var n: usize = 0;
            for (poses) |pose| n += @intFromBool(pose != null);
            return n;
        }
    };
    gather(&swarm, watcher, 3, 12, 0, area);
    const day = swarm;
    try std.testing.expectEqual(4, Count.of(&day));
    const flight = Flight.of(&area.dragonflies()[0]);
    const resting = flight.period - flight.offset + 0.4 * flight.rest;
    gather(&swarm, watcher, resting, 12, 0, area);
    const perched = swarm[0].?;
    try std.testing.expectEqual(0, perched.airborne);
    gather(&swarm, watcher, resting + 1.0 / 60.0, 12, 0, area);
    try std.testing.expectEqualDeep(perched, swarm[0].?);
    gather(&swarm, watcher, 3, 0, 0, area);
    try std.testing.expectEqual(@as(usize, 0), Count.of(&swarm));
    gather(&swarm, watcher, 3, 12, 1, area);
    try std.testing.expectEqual(@as(usize, 0), Count.of(&swarm));
    gather(&swarm, watcher, 3, 7.175, 0, area);
    for (day, swarm) |full, partial| {
        const a = full orelse continue;
        try std.testing.expectApproxEqAbs(0.5 * a.opacity, partial.?.opacity, 1e-4);
    }
    gather(&swarm, .{ .pos = v(60, 0, 60), .vision = &fog, .fade = null }, 3, 12, 0, area);
    try std.testing.expectEqual(@as(usize, 0), Count.of(&swarm));
    fog.everything = false;
    const bounds = vision.Bounds.forGround(area.groundMap());
    var fade = vision.TerrainFade{ .bounds = bounds, .pixels = try std.testing.allocator.alloc(rl.Color, bounds.width() * bounds.height()) };
    defer fade.deinit();
    const fading = Watcher{ .pos = watcher.pos, .vision = &fog, .fade = &fade };
    for ([_]u8{ 128, 0, 128 }) |sight| {
        @memset(fade.pixels, .init(sight, sight, sight, sight));
        gather(&swarm, fading, 3, 12, 0, area);
        if (sight == 0) {
            try std.testing.expectEqual(0, Count.of(&swarm));
        } else {
            try std.testing.expectEqualDeep(day, swarm);
        }
    }
}

test "a wing override alone updates cached dragonfly paint" {
    const plain = Pose{ .pos = v(0, 0, 0) };
    var cut = plain;
    cut.fitting.cuts[1] = 3;
    var cached = paper.Mesh{};
    defer cached.deinit();
    var fresh = paper.Mesh{};
    defer fresh.deinit();
    paper.appendCrowd(Pose, &.{plain}, null, cached.start());
    paper.appendCrowd(Pose, &.{cut}, &.{plain}, cached.start());
    paper.appendCrowd(Pose, &.{cut}, null, fresh.start());
    try std.testing.expectEqualSlices(paper.Vertex, fresh.vertices.items, cached.vertices.items);
}

test "a perched dragonfly rides its reed and paint stays put while the wings beat" {
    var still = paper.Mesh{};
    defer still.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    const perched = Pose{ .pos = v(0, 1.3, 0), .yaw = 0.4, .sway = 1.3 };
    paper.appendCrowd(Pose, &.{perched}, null, still.start());
    paper.appendCrowd(Pose, &.{Pose{ .pos = perched.pos, .yaw = perched.yaw, .airborne = 1, .beat = 1.2 }}, null, moving.start());
    try paper.expectPaintedOn(still.vertices.items, moving.vertices.items);
    for (still.vertices.items, moving.vertices.items) |a, b| try std.testing.expect(a.arm == 1.3 and b.arm == 0);
    try std.testing.expect(still.vertices.items.len / 3 < 320);
}
