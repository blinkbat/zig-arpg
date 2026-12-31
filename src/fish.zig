const std = @import("std");
const placement = @import("placement.zig");
const rl = @import("raylib");
const world = @import("world.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const workers = @import("workers.zig");
const Region = @import("scene_view.zig").View;
const terrain = arena.terrain;
const sim_time = @import("sim_time.zig");
const tick = sim_time.tick;
const V = rl.Vector3;
const v = V.init;

pub const max_fish = 6;
const hue_range = [2]f32{ -20, 55 };
const min_fish = 3;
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
    follow_share: f32,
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

    pub fn spawn(p: placement.Placement, ground: *const terrain.Ground) ?School {
        if (!ground.swimmable(p.x, p.z)) return null;
        var random = p.prng();
        const r = random.random();
        var s = School{ .home = .{ p.x, p.z }, .scale = p.scale, .center = .{ p.x, p.z }, .target = .{ p.x, p.z }, .rest = calc.between(r, 0, 1), .random = undefined };
        const silver = r.float(f32) < 0.25;
        const hue = calc.pick(r, hue_range);
        const count = r.intRangeAtMost(usize, min_fish, max_fish);
        for (0..count) |i| {
            const offset = formation(i, count, p.scale);
            const at = [2]f32{ p.x + offset[0], p.z + offset[1] };
            const depth = calc.between(r, shallowest, deepest);
            const y = if (ground.submergedSegment(s.home, at)) swimHeight(ground, at, depth) else null;
            s.fish.appendAssumeCapacity(.{
                .offset = offset,
                .pos = if (y != null) at else s.home,
                .y = y orelse swimHeight(ground, s.home, depth).?,
                .depth = depth,
                .yaw = calc.between(r, 0, std.math.tau),
                .follow_share = 1 - @exp(-calc.between(r, 5, 11) * tick),
                .size = calc.between(r, smallest, largest),
                .phase = calc.between(r, 0, std.math.tau),
                .color = scaleColor(r, hue, silver),
            });
        }
        s.random = random;
        return s;
    }

    pub fn update(s: *School, ground: *const terrain.Ground) void {
        const dt = tick;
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
        if (ground.submergedSegment(s.center, next)) {
            s.center = next;
        } else {
            s.velocity = .{ 0, 0 };
            s.target = s.pick(ground);
        }
        for (s.fish.slice()) |*f| {
            const formation_goal = [2]f32{ s.center[0] + f.offset[0], s.center[1] + f.offset[1] };
            const direct = ground.submergedSegment(f.pos, formation_goal);
            const goal = if (direct) formation_goal else s.center;
            const step = [2]f32{ (goal[0] - f.pos[0]) * f.follow_share, (goal[1] - f.pos[1]) * f.follow_share };
            const at = [2]f32{ f.pos[0] + step[0], f.pos[1] + step[1] };
            if (!direct and !ground.submergedSegment(f.pos, at)) continue;
            f.y = swimHeight(ground, at, f.depth) orelse continue;
            f.pos = at;
            if (step[0] * step[0] + step[1] * step[1] > 1e-8) {
                const heading = std.math.atan2(step[0], step[1]);
                const turn = calc.wrapAngle(heading - f.yaw);
                f.yaw += turn * @min(1, 14 * dt);
            }
        }
    }

    // A school only follows its own water, so schools may swim beside the rest of a tick.
    pub const Shoal = struct {
        schools: []School,
        ground: *const terrain.Ground,
        aside: workers.Aside = .{},

        const band = 16;

        pub fn start(shoal: *Shoal) void {
            shoal.aside.start(shoal.schools.len, band, @as(*const Shoal, shoal), swim);
        }

        pub fn finish(shoal: *Shoal) void {
            shoal.aside.finish();
        }

        fn swim(shoal: *const Shoal, first: usize, end: usize) void {
            for (shoal.schools[first..end]) |*school| school.update(shoal.ground);
        }
    };

    fn pick(s: *School, ground: *const terrain.Ground) [2]f32 {
        const r = s.random.random();
        const margin = spread * s.scale;
        for (0..picks) |_| {
            const angle = r.float(f32) * std.math.tau;
            const reach = tether * s.scale * if (r.float(f32) < 0.4) 1 else @sqrt(r.float(f32));
            const at = [2]f32{ s.home[0] + @sin(angle) * reach, s.home[1] + @cos(angle) * reach };
            if (!ground.submergedSegment(s.center, at)) continue;
            for ([_][2]f32{ .{ margin, 0 }, .{ -margin, 0 }, .{ 0, margin }, .{ 0, -margin } }) |o| {
                if (!ground.swimmable(at[0] + o[0], at[1] + o[1])) break;
            } else return at;
        }
        return if (ground.submergedSegment(s.center, s.home)) s.home else s.center;
    }
};

fn formation(i: usize, count: usize, scale: f32) [2]f32 {
    const angle = @as(f32, @floatFromInt(i)) * calc.golden_angle;
    const reach = spread * scale * @sqrt((@as(f32, @floatFromInt(i)) + 0.5) / @as(f32, @floatFromInt(count)));
    return .{ @sin(angle) * reach, @cos(angle) * reach };
}

pub fn appendPreview(origin: V, mesh: *paper.Mesh) void {
    var random = std.Random.DefaultPrng.init(7);
    const r = random.random();
    const hue = calc.pick(r, hue_range);
    const count = min_fish;
    for (0..count) |i| {
        const offset = formation(i, count, 1);
        appendFish(.{
            .offset = offset,
            .pos = .{ origin.x + offset[0], origin.z + offset[1] },
            .y = origin.y,
            .depth = 0,
            .yaw = 0.8 + calc.between(r, -0.3, 0.3),
            .follow_share = 0,
            .size = calc.between(r, smallest, largest),
            .phase = calc.between(r, 0, std.math.tau),
            .color = scaleColor(r, hue, false),
        }, 1, 0, 1, mesh);
    }
}

fn swimHeight(ground: *const terrain.Ground, at: [2]f32, depth: f32) ?f32 {
    const s = ground.sample(at[0], at[1]) orelse return null;
    const top = s.top();
    if (s.y >= top) return null;
    const clearance = @min(bed_clearance, (top - s.y) / 2);
    return arena.floor_y + @max(top - depth, s.y + clearance);
}

pub fn schoolHeight(ground: *const terrain.Ground, x: f32, z: f32) ?f32 {
    return swimHeight(ground, .{ x, z }, (shallowest + deepest) / 2);
}

fn bedY(ground: *const terrain.Ground, at: [2]f32) f32 {
    return arena.floor_y + ground.rise(at[0], at[1]);
}

fn scaleColor(r: std.Random, hue: f32, silver: bool) u24 {
    const h = @mod(hue + calc.between(r, -18, 18), 360);
    const sat = if (silver) calc.between(r, 0.05, 0.18) else calc.between(r, 0.5, 0.85);
    const value = calc.between(r, 0.8, 1);
    return wardrobe.hexOf(rl.colorFromHSV(h, sat, value));
}

fn fishBounds(f: Fish, scale: f32) paper.Bounds {
    return .{ .center = v(f.pos[0], f.y, f.pos[1]), .radius = length * scale * f.size };
}

fn appendFish(f: Fish, scale: f32, time: f32, opacity: f32, mesh: *paper.Mesh) void {
    const size = length * scale * f.size;
    const wag = 0.45 * @sin(time * 13 + f.phase);
    const alpha = calc.toByte(opacity);
    const axes = calc.frame(f.yaw, 0);
    const body = paper.Frame{ .origin = v(f.pos[0], f.y + belly_drop * size, f.pos[1]), .x = axes.right, .y = v(0, 1, 0), .z = axes.forward };
    const nose = body.point(v(0, 0, 0.5 * size));
    const root = body.point(v(0, 0, -0.28 * size));
    const left = body.point(v(-0.17 * size, 0, 0.05 * size));
    const right = body.point(v(0.17 * size, 0, 0.05 * size));
    const back = body.point(v(0, 0.09 * size, 0.05 * size));
    const belly = body.point(v(0, -belly_drop * size, 0.05 * size));
    const swing = calc.frame(f.yaw + wag, 0);
    const tail = swing.forward.negate();
    const tail_side = swing.right;
    const fin_l = root.add(tail.scale(0.26 * size)).add(tail_side.scale(-0.14 * size));
    const fin_r = root.add(tail.scale(0.26 * size)).add(tail_side.scale(0.14 * size));
    const rim = [_]V{ nose, right, root, left };
    tri(mesh, body.origin, f.color, alpha, back, rim[0], rim[1]);
    tri(mesh, body.origin, paper.tintHex(f.color, 0.82), alpha, back, rim[1], rim[2]);
    tri(mesh, body.origin, paper.tintHex(f.color, 0.82), alpha, back, rim[2], rim[3]);
    tri(mesh, body.origin, f.color, alpha, back, rim[3], rim[0]);
    const pale = paper.tintHex(f.color, 1.18);
    for (0..rim.len) |i| tri(mesh, body.origin, pale, alpha, belly, rim[(i + 1) % rim.len], rim[i]);
    tri(mesh, body.origin, paper.tintHex(f.color, 0.7), alpha, root, fin_l, fin_r);
}

fn tri(mesh: *paper.Mesh, origin: V, color: u24, alpha: u8, a: V, b: V, c: V) void {
    mesh.tint(color, alpha);
    for ([_]V{ a, b, c }) |p| mesh.vertex(paper.uv(0, p.subtract(origin)), p);
}

pub fn appendAll(schools: []const School, time: f32, sight: *const vision.Vision, fade: ?*const vision.TerrainFade, region: ?*const Region, mesh: *paper.Mesh) void {
    for (schools) |*s| {
        for (s.fish.constSlice()) |f| {
            const bounds = fishBounds(f, s.scale);
            if (region) |view| if (!view.seesSphere(bounds.center, bounds.radius)) continue;
            const opacity = sight.groundRenderOpacity(bounds.center, fade);
            if (opacity > 0) appendFish(f, s.scale, time, opacity, mesh);
        }
    }
}

const vertices_per_fish = 3 * 9;

test "fish geometry outside the orthographic viewport is skipped" {
    var school = School{ .home = .{ 0, 0 }, .scale = 1, .center = .{ 0, 0 }, .target = .{ 0, 0 }, .rest = 0, .random = undefined };
    const fish = Fish{ .offset = .{ 0, 0 }, .pos = .{ 0, 0 }, .y = 0, .depth = 0, .yaw = 0, .follow_share = 1, .size = 1, .phase = 0, .color = 0xffffff };
    for ([_]f32{ 0, 1.05, 2 }) |x| {
        var at = fish;
        at.pos[0] = x;
        school.fish.appendAssumeCapacity(at);
    }
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const sight = vision.Vision{ .everything = true };
    appendAll(&.{school}, 0, &sight, null, null, &mesh);
    try std.testing.expectEqual(school.fish.len * vertices_per_fish, mesh.vertices.items.len);
    for (school.fish.constSlice(), 0..) |at, i| {
        const bounds = fishBounds(at, school.scale);
        for (mesh.vertices.items[i * vertices_per_fish ..][0..vertices_per_fish]) |vertex| {
            try std.testing.expect(rl.math.vector3Distance(vertex.p, bounds.center) <= bounds.radius);
        }
    }
    const region = Region{ .ortho = .init(rl.math.matrixIdentity()) };
    _ = mesh.start();
    appendAll(&.{school}, 0, &sight, null, &region, &mesh);
    try std.testing.expectEqual(@as(usize, 2 * vertices_per_fish), mesh.vertices.items.len);
}

test "fish on either side of a sight boundary use their own water visibility" {
    const area = try arena.testArena();
    defer area.destroy();
    var sight = vision.Vision{};
    defer sight.deinit();
    sight.setPhase(vision.midnight, null);
    const reach = sight.reach;
    const dark = reach + 0.5;
    const fading = reach * 0.8;
    sight.reveal(v(0, 0, 0), area);
    var school = School{ .home = .{ dark, 0 }, .scale = 1, .center = .{ dark, 0 }, .target = .{ dark, 0 }, .rest = 0, .random = undefined };
    for ([_]f32{ dark, fading }) |x| school.fish.appendAssumeCapacity(.{
        .offset = .{ 0, 0 },
        .pos = .{ x, 0 },
        .y = 0,
        .depth = 0,
        .yaw = 0,
        .follow_share = 1,
        .size = 1,
        .phase = 0,
        .color = 0xffffff,
    });
    try std.testing.expectEqual(@as(f32, 0), sight.groundRenderOpacity(v(dark, 0, 0), null));
    const opacity = sight.groundRenderOpacity(v(fading, 0, 0), null);
    try std.testing.expect(opacity > 0 and opacity < 1);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    appendAll(&.{school}, 0, &sight, null, null, &mesh);
    try std.testing.expectEqual(@as(usize, vertices_per_fish), mesh.vertices.items.len);
    for (mesh.vertices.items) |vertex| try std.testing.expectEqual(calc.toByte(opacity), vertex.c.a);
}

test "a school only spawns in water and darts about within its tether without leaving the water" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    terrain.paint(&w, -6, 6, -6, 6, -1);
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.build(&w);
    try std.testing.expect(ground.fill(&w.terrain, terrain.cellAt(0.25, 0.25).?));
    ground.build(&w);
    try std.testing.expect(ground.wet(4, 4) and !ground.wet(8, 0));
    try std.testing.expect(School.spawn(.{ .kind = .fish, .x = 8, .z = 0, .seed = 3 }, ground) == null);
    const placed = placement.Placement{ .kind = .fish, .x = 4, .z = 4, .seed = 3 };
    var s = School.spawn(placed, ground).?;
    try std.testing.expect(s.fish.len >= min_fish and s.fish.len <= max_fish);
    var farthest: f32 = 0;
    var dashes: usize = 0;
    var was_resting = s.rest > 0;
    const seconds = 60;
    for (0..sim_time.ticksOf(seconds)) |_| {
        s.update(ground);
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

test "a school cannot spawn or swim across a bank into a separate pond" {
    var map = world.World{ .floor_w = 12, .floor_d = 12 };
    defer map.deinit();
    terrain.paint(&map, -1, 1, -1, 0.5, -1);
    terrain.paint(&map, -1, 1, 1.5, 3, -1);
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.buildSurface(&map);
    const home = [2]f32{ 0.25, 0.25 };
    const other = [2]f32{ 0.25, 2.25 };
    try std.testing.expect(ground.fillAt(&map.terrain, home[0], home[1], .clear));
    try std.testing.expect(ground.fillAt(&map.terrain, other[0], other[1], .murkwater));
    ground.buildSurface(&map);
    try std.testing.expect(ground.wet(other[0], other[1]) and !ground.wet(home[0], 1));
    try std.testing.expect(!ground.submergedSegment(home, other));

    var school = School.spawn(.{ .kind = .fish, .x = home[0], .z = home[1], .scale = placement.max_scale, .seed = 0 }, ground).?;
    try std.testing.expectEqual(home, school.fish.constSlice()[0].pos);
    for (0..sim_time.ticksOf(4)) |_| {
        school.update(ground);
        for (school.fish.constSlice()) |fish| try std.testing.expect(fish.pos[1] < 1);
    }
}

test "a fish cannot cut across a dry tip at a faceted shore" {
    var map = world.World{ .floor_w = 12, .floor_d = 12 };
    defer map.deinit();
    terrain.paint(&map, -4, 4, -4, 4, -1);
    const island = terrain.cellAt(0.25, 0.25).?;
    map.terrain.levels.put(island, 0);
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.buildSurface(&map);
    try std.testing.expect(ground.fillAt(&map.terrain, -1, -1, .clear));
    ground.buildSurface(&map);

    const cut = ground.bend(island, terrain.turnOf(-1, -1)).?.profile.cut[0];
    const offset: f32 = 0.005;
    const from = terrain.Point{ cut + 3 * offset, -offset };
    const to = terrain.Point{ cut - 2 * offset, offset };
    const around = terrain.Point{ cut - 4 * offset, offset };
    try std.testing.expect(ground.wet(from[0], from[1]) and ground.wet(to[0], to[1]));
    try std.testing.expect(!ground.wet((from[0] + to[0]) / 2, 0));
    var old_path = terrain.March.init(from, to);
    const sample = old_path.next().?;
    try std.testing.expect(ground.wet(sample[0], sample[1]));
    try std.testing.expectEqual(@as(?[2]f32, null), old_path.next());
    try std.testing.expect(!ground.submergedSegment(from, to));
    try std.testing.expect(!ground.submergedSegment(to, from));
    try std.testing.expect(ground.submergedSegment(from, around));
    try std.testing.expect(ground.submergedSegment(around, from));
}

test "a school whose dash is blocked by dry ground picks another target" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    terrain.paint(&w, -6, 6, -6, 6, -1);
    terrain.paint(&w, -1, 1, -1, 1, 0);
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.build(&w);
    try std.testing.expect(ground.fill(&w.terrain, terrain.cellAt(3.25, 0.25).?));
    ground.build(&w);
    try std.testing.expect(ground.wet(2, 0) and ground.wet(-2, 0) and !ground.wet(0, 0));
    var s = School.spawn(.{ .kind = .fish, .x = 2, .z = 0, .seed = 3 }, ground).?;
    s.rest = 0;
    s.target = .{ -2, 0 };
    var dashes: usize = 0;
    var was_resting = false;
    for (0..sim_time.ticksOf(10)) |_| {
        s.update(ground);
        dashes += @intFromBool(was_resting and s.rest <= 0);
        was_resting = s.rest > 0;
    }
    try std.testing.expect(dashes > 0);
}

test "fish on a shallow ramp stay between the ramp and the surface" {
    var w = world.World{};
    defer w.deinit();
    terrain.paint(&w, -4, 4, -3, 3, -1);
    _ = try w.add(.{ .kind = .ramp, .x = 4, .z = 0, .shape = .{ .w = 1.5, .d = 1 } });
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.build(&w);
    const shore = terrain.waterlineX(ground, 0.25, 4, 6, 0) - 0.0025;
    try std.testing.expect(ground.fillAt(&w.terrain, shore, 0.25, .clear));
    ground.build(&w);
    try std.testing.expect(ground.surfaceY(shore, 0.25) - bedY(ground, .{ shore, 0.25 }) < bed_clearance);
    try std.testing.expect(ground.submergedSegment(.{ 4.5, 0.25 }, .{ shore, 0.25 }));
    try std.testing.expect(!ground.submergedSegment(.{ 4.5, 0.25 }, .{ shore + 0.02, 0.25 }));
    try std.testing.expect(ground.submergedSegment(.{ shore - 0.02, 0.25 }, .{ shore, 0.25 }));
    try std.testing.expect(!ground.submergedSegment(.{ shore - 0.02, 0.25 }, .{ shore + 0.02, 0.25 }));

    var school = School.spawn(.{ .kind = .fish, .x = shore, .z = 0.25, .seed = 3 }, ground).?;
    for (0..sim_time.ticksOf(10)) |_| {
        for (school.fish.constSlice()) |f| {
            try std.testing.expect(ground.wet(f.pos[0], f.pos[1]));
            try std.testing.expect(f.y < ground.surfaceY(f.pos[0], f.pos[1]) and f.y > bedY(ground, f.pos));
        }
        school.update(ground);
    }
}

test "fish in a school vary in color around one hue and each swims at its own depth" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    terrain.paint(&w, -6, 6, -6, 6, -1);
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.build(&w);
    _ = ground.fill(&w.terrain, terrain.cellAt(0.25, 0.25).?);
    ground.build(&w);
    for (0..20) |seed| {
        const s = School.spawn(.{ .kind = .fish, .x = 0, .z = 0, .seed = seed }, ground).?;
        var distinct: usize = 0;
        var depths: usize = 0;
        for (s.fish.constSlice(), 0..) |f, i| {
            distinct += @intFromBool(i == 0 or f.color != s.fish.constSlice()[i - 1].color);
            depths += @intFromBool(i == 0 or f.depth != s.fish.constSlice()[i - 1].depth);
        }
        try std.testing.expect(distinct > s.fish.len / 2);
        try std.testing.expectEqual(s.fish.len, depths);
        var mesh = paper.Mesh{};
        defer mesh.deinit();
        const sight = vision.Vision{ .everything = true };
        appendAll(&.{s}, 0, &sight, null, null, mesh.start());
        try std.testing.expectEqual(s.fish.len * vertices_per_fish, mesh.vertices.items.len);
    }
}

test "a fish far from the origin still decodes as the plain band" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_][2]f32{ .{ 0, 0 }, .{ 20, 20 }, .{ -40, 35 }, .{ 90, -90 } }) |at| {
        appendFish(.{ .offset = .{ 0, 0 }, .pos = at, .y = -1, .depth = 1, .yaw = 0.7, .follow_share = 0, .size = 1.2, .phase = 0, .color = 0xff8040 }, 1, 0.3, 1, &mesh);
    }
    for (mesh.vertices.items) |vertex| try std.testing.expectEqual(@as(i32, 0), wardrobe.bandAt(vertex.uv.x));
}
