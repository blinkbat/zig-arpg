const std = @import("std");
const rl = @import("raylib");
const world = @import("world.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const terrain = arena.terrain;
const V = rl.Vector3;
const v = V.init;

pub const max_fish = 6;
const min_fish = 3;
// The school darts about inside this reach of where it was placed.
pub const tether: f32 = 1.8;
const spread: f32 = 0.4;
const dash_speed: f32 = 2.4;
const dash_accel: f32 = 16;
const length: f32 = 0.22;
const smallest: f32 = 0.7;
const largest: f32 = 1.35;
const shallowest: f32 = 0.06;
const deepest: f32 = 0.45;
const bed_clearance: f32 = 0.03;
const belly_drop: f32 = 0.07;
const arrive: f32 = 0.08;
const picks = 12;

pub const Fish = struct {
    offset: [2]f32,
    pos: [2]f32,
    y: f32,
    depth: f32,
    yaw: f32,
    follow: f32,
    size: f32,
    phase: f32,
    color: u24,
};

pub const School = struct {
    home: [2]f32,
    scale: f32,
    center: [2]f32,
    velocity: [2]f32 = .{ 0, 0 },
    target: [2]f32,
    rest: f32,
    random: std.Random.DefaultPrng,
    fish: std.BoundedArray(Fish, max_fish) = .{},

    // A school placed on dry ground has nowhere to swim.
    pub fn spawn(p: world.Placement, ground: *const terrain.Ground) ?School {
        if (!ground.wet(p.x, p.z)) return null;
        var random = p.prng();
        const r = random.random();
        var s = School{ .home = .{ p.x, p.z }, .scale = p.scale, .center = .{ p.x, p.z }, .target = .{ p.x, p.z }, .rest = calc.between(r, 0, 1), .random = undefined };
        const silver = r.float(f32) < 0.25;
        const hue = calc.between(r, -20, 55);
        const count = r.intRangeAtMost(usize, min_fish, max_fish);
        for (0..count) |i| {
            const offset = formation(i, count, p.scale);
            const at = [2]f32{ p.x + offset[0], p.z + offset[1] };
            const depth = calc.between(r, shallowest, deepest);
            s.fish.appendAssumeCapacity(.{
                .offset = offset,
                .pos = at,
                .y = swimHeight(ground, at, depth),
                .depth = depth,
                .yaw = calc.between(r, 0, std.math.tau),
                .follow = calc.between(r, 5, 11),
                .size = calc.between(r, smallest, largest),
                .phase = calc.between(r, 0, std.math.tau),
                .color = scaleColor(r, hue, silver),
            });
        }
        s.random = random;
        return s;
    }

    pub fn update(s: *School, dt: f32, ground: *const terrain.Ground) void {
        if (s.rest > 0) {
            s.rest -= dt;
            const drag = @exp(-6 * dt);
            s.velocity = .{ s.velocity[0] * drag, s.velocity[1] * drag };
        } else {
            const to = [2]f32{ s.target[0] - s.center[0], s.target[1] - s.center[1] };
            const d = @sqrt(to[0] * to[0] + to[1] * to[1]);
            if (d < arrive) {
                const r = s.random.random();
                s.rest = calc.between(r, 0.15, 1.1);
                s.target = s.pick(ground);
            } else {
                const speed = dash_speed * @min(1, d / 0.35);
                for (&s.velocity, to) |*vel, toward| {
                    const change = toward / d * speed - vel.*;
                    vel.* += std.math.clamp(change, -dash_accel * dt, dash_accel * dt);
                }
            }
        }
        const next = [2]f32{ s.center[0] + s.velocity[0] * dt, s.center[1] + s.velocity[1] * dt };
        if (ground.wet(next[0], next[1])) {
            s.center = next;
        } else {
            s.velocity = .{ 0, 0 };
            s.target = s.pick(ground);
        }
        for (s.fish.slice()) |*f| {
            var goal = [2]f32{ s.center[0] + f.offset[0], s.center[1] + f.offset[1] };
            if (!ground.wet(goal[0], goal[1])) goal = s.center;
            const share = 1 - @exp(-f.follow * dt);
            const step = [2]f32{ (goal[0] - f.pos[0]) * share, (goal[1] - f.pos[1]) * share };
            f.pos = .{ f.pos[0] + step[0], f.pos[1] + step[1] };
            if (step[0] * step[0] + step[1] * step[1] > 1e-8) {
                const heading = std.math.atan2(step[0], step[1]);
                const turn = calc.wrapAngle(heading - f.yaw);
                f.yaw += turn * @min(1, 14 * dt);
            }
            f.y = swimHeight(ground, f.pos, f.depth);
        }
    }

    fn pick(s: *School, ground: *const terrain.Ground) [2]f32 {
        const r = s.random.random();
        const margin = spread * s.scale;
        for (0..picks) |_| {
            const angle = r.float(f32) * std.math.tau;
            const reach = tether * s.scale * if (r.float(f32) < 0.4) 1 else @sqrt(r.float(f32));
            const at = [2]f32{ s.home[0] + @sin(angle) * reach, s.home[1] + @cos(angle) * reach };
            if (!ground.wet(at[0], at[1])) continue;
            for ([_][2]f32{ .{ margin, 0 }, .{ -margin, 0 }, .{ 0, margin }, .{ 0, -margin } }) |o| {
                if (!ground.wet(at[0] + o[0], at[1] + o[1])) break;
            } else return at;
        }
        return s.home;
    }

    pub fn append(s: *const School, time: f32, mesh: *paper.Mesh) void {
        for (s.fish.constSlice()) |f| appendFish(f, s.scale, time, mesh);
    }
};

fn formation(i: usize, count: usize, scale: f32) [2]f32 {
    const angle = @as(f32, @floatFromInt(i)) * paper.golden_angle;
    const reach = spread * scale * @sqrt((@as(f32, @floatFromInt(i)) + 0.5) / @as(f32, @floatFromInt(count)));
    return .{ @sin(angle) * reach, @cos(angle) * reach };
}

pub fn appendPreview(origin: V, mesh: *paper.Mesh) void {
    var random = std.Random.DefaultPrng.init(7);
    const r = random.random();
    const hue = calc.between(r, -20, 55);
    const count = max_fish - 3;
    for (0..count) |i| {
        const offset = formation(i, count, 1);
        appendFish(.{
            .offset = offset,
            .pos = .{ origin.x + offset[0], origin.z + offset[1] },
            .y = origin.y,
            .depth = 0,
            .yaw = 0.8 + calc.between(r, -0.3, 0.3),
            .follow = 0,
            .size = calc.between(r, smallest, largest),
            .phase = calc.between(r, 0, std.math.tau),
            .color = scaleColor(r, hue, false),
        }, 1, 0, mesh);
    }
}

fn swimHeight(ground: *const terrain.Ground, at: [2]f32, depth: f32) f32 {
    const s = ground.sample(at[0], at[1]) orelse return @max(arena.floor_y - depth, arena.floor_y + bed_clearance);
    return @max(arena.floor_y + s.top() - depth, arena.floor_y + s.y + bed_clearance);
}

fn bedY(ground: *const terrain.Ground, at: [2]f32) f32 {
    return arena.floor_y + ground.rise(at[0], at[1]);
}

// Warm hues and the odd silver school stand out against the water's blues and greens.
fn scaleColor(r: std.Random, hue: f32, silver: bool) u24 {
    const h = @mod(hue + calc.between(r, -18, 18), 360);
    const sat = if (silver) calc.between(r, 0.05, 0.18) else calc.between(r, 0.5, 0.85);
    const value = calc.between(r, 0.8, 1);
    return @import("wardrobe.zig").hexOf(rl.colorFromHSV(h, sat, value));
}

fn appendFish(f: Fish, scale: f32, time: f32, mesh: *paper.Mesh) void {
    const size = length * scale * f.size;
    const wag = 0.45 * @sin(time * 13 + f.phase);
    const forward = v(@sin(f.yaw), 0, @cos(f.yaw));
    const side = v(@cos(f.yaw), 0, -@sin(f.yaw));
    const at = v(f.pos[0], f.y + belly_drop * size, f.pos[1]);
    const point = struct {
        fn of(base: V, fwd: V, right: V, along: f32, across: f32, up: f32) V {
            return base.add(fwd.scale(along)).add(right.scale(across)).add(v(0, up, 0));
        }
    }.of;
    const nose = point(at, forward, side, 0.5 * size, 0, 0);
    const root = point(at, forward, side, -0.28 * size, 0, 0);
    const left = point(at, forward, side, 0.05 * size, -0.17 * size, 0);
    const right = point(at, forward, side, 0.05 * size, 0.17 * size, 0);
    const back = point(at, forward, side, 0.05 * size, 0, 0.09 * size);
    const belly = point(at, forward, side, 0.05 * size, 0, -belly_drop * size);
    const tail = v(-@sin(f.yaw + wag), 0, -@cos(f.yaw + wag));
    const tail_side = v(@cos(f.yaw + wag), 0, -@sin(f.yaw + wag));
    const fin_l = root.add(tail.scale(0.26 * size)).add(tail_side.scale(-0.14 * size));
    const fin_r = root.add(tail.scale(0.26 * size)).add(tail_side.scale(0.14 * size));
    const rim = [_]V{ nose, right, root, left };
    tri(mesh, f.color, back, rim[0], rim[1]);
    tri(mesh, paper.tintHex(f.color, 0.82), back, rim[1], rim[2]);
    tri(mesh, paper.tintHex(f.color, 0.82), back, rim[2], rim[3]);
    tri(mesh, f.color, back, rim[3], rim[0]);
    const pale = paper.tintHex(f.color, 1.18);
    for (0..rim.len) |i| tri(mesh, pale, belly, rim[(i + 1) % rim.len], rim[i]);
    tri(mesh, paper.tintHex(f.color, 0.7), root, fin_l, fin_r);
}

fn tri(mesh: *paper.Mesh, color: u24, a: V, b: V, c: V) void {
    mesh.tint(color, 255);
    for ([_]V{ a, b, c }) |p| mesh.vertex(paper.uv(0, p), p);
}

pub fn appendAll(schools: []const School, time: f32, sight: *const @import("vision.zig").Vision, mesh: *paper.Mesh) void {
    for (schools) |*s| if (sight.groundVisibility(v(s.center[0], 0, s.center[1])) > 0) s.append(time, mesh);
}

const vertices_per_fish = 3 * 9;

test "a school only spawns in water and darts about within its tether without leaving the water" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    terrain.paint(&w, -6, 6, -6, 6, -1);
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    ground.build(&w);
    try std.testing.expect(ground.fill(&w.terrain, terrain.cellAt(0.25, 0.25).?));
    ground.build(&w);
    try std.testing.expect(ground.wet(4, 4) and !ground.wet(8, 0));
    try std.testing.expect(School.spawn(.{ .kind = .fish, .x = 8, .z = 0, .seed = 3 }, ground) == null);
    const placed = world.Placement{ .kind = .fish, .x = 4, .z = 4, .seed = 3 };
    var s = School.spawn(placed, ground).?;
    try std.testing.expect(s.fish.len >= min_fish and s.fish.len <= max_fish);
    const tick = @import("game.zig").tick;
    var farthest: f32 = 0;
    var dashes: usize = 0;
    var was_resting = s.rest > 0;
    const seconds = 60;
    for (0..@as(usize, @intFromFloat(@round(seconds / tick)))) |_| {
        s.update(tick, ground);
        farthest = @max(farthest, @sqrt((s.center[0] - 4) * (s.center[0] - 4) + (s.center[1] - 4) * (s.center[1] - 4)));
        dashes += @intFromBool(was_resting and s.rest <= 0);
        was_resting = s.rest > 0;
        for (s.fish.constSlice()) |f| {
            try std.testing.expect(ground.wet(f.pos[0], f.pos[1]));
            try std.testing.expect(f.y < ground.surfaceY(f.pos[0], f.pos[1]) and f.y > bedY(ground, f.pos));
        }
    }
    try std.testing.expect(farthest > tether / 2 and farthest <= tether + 0.05);
    try std.testing.expect(dashes > seconds / 4);
}

test "a school whose dash is blocked by dry ground picks another target" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    terrain.paint(&w, -6, 6, -6, 6, -1);
    terrain.paint(&w, -1, 1, -1, 1, 0);
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    ground.build(&w);
    try std.testing.expect(ground.fill(&w.terrain, terrain.cellAt(3.25, 0.25).?));
    ground.build(&w);
    try std.testing.expect(ground.wet(2, 0) and ground.wet(-2, 0) and !ground.wet(0, 0));
    var s = School.spawn(.{ .kind = .fish, .x = 2, .z = 0, .seed = 3 }, ground).?;
    s.rest = 0;
    s.target = .{ -2, 0 };
    const tick = @import("game.zig").tick;
    var dashes: usize = 0;
    var was_resting = false;
    for (0..@as(usize, @intFromFloat(@round(10 / tick)))) |_| {
        s.update(tick, ground);
        dashes += @intFromBool(was_resting and s.rest <= 0);
        was_resting = s.rest > 0;
    }
    try std.testing.expect(dashes > 0);
}

test "fish in a school vary in color around one hue and each swims at its own depth" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    terrain.paint(&w, -6, 6, -6, 6, -1);
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    ground.build(&w);
    _ = ground.fill(&w.terrain, terrain.cellAt(0.25, 0.25).?);
    ground.build(&w);
    for (0..20) |seed| {
        const s = School.spawn(.{ .kind = .fish, .x = 0, .z = 0, .seed = seed }, ground).?;
        var distinct: usize = 0;
        var depths: usize = 0;
        for (s.fish.constSlice(), 0..) |f, i| {
            distinct += @intFromBool(i == 0 or f.color != s.fish.get(i - 1).color);
            depths += @intFromBool(i == 0 or f.depth != s.fish.get(i - 1).depth);
        }
        try std.testing.expect(distinct > s.fish.len / 2);
        try std.testing.expectEqual(s.fish.len, depths);
        var mesh = paper.Mesh{};
        defer mesh.deinit();
        s.append(0, mesh.start());
        try std.testing.expectEqual(s.fish.len * vertices_per_fish, mesh.vertices.items.len);
    }
}
