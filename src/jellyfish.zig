const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const swim = @import("swim.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const world = @import("world.zig");
const Region = @import("scene_view.zig").View;
const terrain = arena.terrain;
const tick = @import("sim_time.zig").tick;
const V = rl.Vector3;
const v = V.init;

const bell_radius: f32 = 0.27;
const bell_height: f32 = 0.22;
const arm_length: f32 = 0.34;
const tentacle_length: f32 = 0.62;
const surface_gap: f32 = 0.06;
const bed_gap: f32 = 0.1;
const bed_drape: f32 = 0.015;
const tether: f32 = 1.7;
pub const pick_radius = tentacle_length;
const arrive: f32 = 0.3;
const facing_target: f32 = 0.99;

const stroke: f32 = 0.27;
const glide: f32 = 0.08;
const push: f32 = 0.85;
const drag: f32 = 1.6;
const mean_speed = push * stroke / drag;
const turn_rate: f32 = 0.9;
const settle_rate: f32 = 0.5;
const narrowing: f32 = 0.3;
const heightening: f32 = 0.24;

const bell_pigment = wardrobe.Part.jellyfish_bell.pigment();
const arm_pigment = wardrobe.Part.jellyfish_arms.pigment();

fn roomFor(scale: f32) f32 {
    return (bell_height * (1 + heightening) + surface_gap + bed_gap) * scale;
}

pub fn fits(ground: *const terrain.Ground, p: placement.Placement) bool {
    return swim.holds(ground, .{ p.x, p.z }, roomFor(p.scale));
}

pub fn restHeight(ground: *const terrain.Ground, p: placement.Placement) ?f32 {
    return (Jellyfish.spawn(p, .{}, ground) orelse return null).y;
}

pub const Jellyfish = struct {
    range: swim.Range,
    pos: [2]f32,
    y: f32,
    bed: f32,
    depth: f32,
    yaw: f32,
    target: [2]f32,
    speed: f32 = 0,
    phase: f32,
    period: f32,
    scale: f32,
    shade: f32,
    warmth: f32,
    random: std.Random.DefaultPrng,
    fitting: wardrobe.Fitting = .{},

    pub fn spawn(p: placement.Placement, fitting: wardrobe.Fitting, ground: *const terrain.Ground) ?Jellyfish {
        if (!fits(ground, p)) return null;
        var random = p.prng();
        const r = random.random();
        const at = [2]f32{ p.x, p.z };
        var j = Jellyfish{
            .range = .{ .home = at, .reach = tether * p.scale, .margin = bell_radius * p.scale, .depth = roomFor(p.scale) },
            .pos = at,
            .y = undefined,
            .bed = undefined,
            .depth = calc.between(r, 0.1, 0.6),
            .yaw = calc.between(r, -std.math.pi, std.math.pi),
            .target = at,
            .phase = r.float(f32),
            .period = calc.between(r, 2.2, 3.1),
            .scale = p.scale,
            .shade = calc.between(r, 0.88, 1.08),
            .warmth = calc.between(r, -1, 1),
            .random = undefined,
            .fitting = fitting,
        };
        const span = j.levels(ground, at).?;
        j.bed = span.bed;
        j.y = span.rest;
        j.random = random;
        return j;
    }

    const Levels = struct { bed: f32, lowest: f32, highest: f32, rest: f32 };

    fn levels(j: *const Jellyfish, ground: *const terrain.Ground, at: [2]f32) ?Levels {
        const water = swim.swimmableColumn(ground, at, j.range.depth) orelse return null;
        const lowest = water.bed + bed_gap * j.scale;
        const highest = @max(lowest, water.top - (bell_height * (1 + heightening) + surface_gap) * j.scale);
        return .{ .bed = water.bed, .lowest = lowest, .highest = highest, .rest = std.math.lerp(highest, lowest, j.depth) };
    }

    pub fn update(j: *Jellyfish, ground: *const terrain.Ground) void {
        j.phase += tick / j.period;
        if (j.phase >= 1) {
            j.phase -= 1;
            j.steer(ground);
        }
        const to = [2]f32{ j.target[0] - j.pos[0], j.target[1] - j.pos[1] };
        const distance = @sqrt(to[0] * to[0] + to[1] * to[1]);
        const bearing = if (distance > 0) std.math.atan2(to[0], to[1]) else j.yaw;
        j.yaw = calc.turnYaw(j.yaw, bearing, turn_rate * tick);
        j.speed = j.speed * @exp(-drag * tick) + if (j.phase < stroke) push * tick else 0;
        const ahead = calc.heading(j.yaw, 0);
        const aligned = @cos(bearing - j.yaw);
        const step = j.speed * tick * @min(1, distance / arrive) * @max(0, aligned);
        const nose = step + j.range.margin;
        const next = [2]f32{ j.pos[0] + ahead.x * step, j.pos[1] + ahead.z * step };
        const front = [2]f32{ j.pos[0] + ahead.x * nose, j.pos[1] + ahead.z * nose };
        const span = move: {
            if (ground.submergedSegment(j.pos, front) and swim.holds(ground, front, j.range.depth)) {
                if (j.levels(ground, next)) |levels_at_next| {
                    j.pos = next;
                    break :move levels_at_next;
                }
            }
            if (aligned > facing_target) j.target = j.pos;
            break :move j.levels(ground, j.pos) orelse return;
        };
        j.bed = span.bed;
        const lift = (j.speed - mean_speed) + (span.rest - j.y) * settle_rate;
        j.y = std.math.clamp(j.y + lift * tick, span.lowest, span.highest);
    }

    fn steer(j: *Jellyfish, ground: *const terrain.Ground) void {
        const dx = j.target[0] - j.pos[0];
        const dz = j.target[1] - j.pos[1];
        if (dx * dx + dz * dz > arrive * arrive and ground.submergedSegment(j.pos, j.target)) return;
        j.target = j.range.pick(j.random.random(), j.pos, ground);
    }

    pub fn pose(j: *const Jellyfish, time: f32) Pose {
        return .{
            .pos = v(j.pos[0], j.y, j.pos[1]),
            .bed = j.bed,
            .yaw = j.yaw,
            .tilt = 0.08 + 0.9 * j.speed,
            .phase = j.phase,
            .sway = time + 5 * j.warmth,
            .scale = j.scale,
            .shade = j.shade,
            .warmth = j.warmth,
            .fitting = j.fitting,
        };
    }
};

fn squeezeAt(phase: f32) f32 {
    return calc.window(@mod(phase, 1), 0, stroke, stroke + glide, 1);
}

pub const Pose = struct {
    pos: V,
    bed: f32 = -std.math.inf(f32),
    yaw: f32 = 0,
    tilt: f32 = 0,
    phase: f32 = 0,
    sway: f32 = 0,
    scale: f32 = 1,
    shade: f32 = 1,
    warmth: f32 = 0,
    opacity: f32 = 1,
    fitting: wardrobe.Fitting = .{},

    const sides = 8;
    const arms = 4;
    const tentacles = 8;

    // Texture follows the resting shape while the map squeezes the bell and trails the tentacles.
    const Current = struct {
        frame: paper.Frame,
        phase: f32,
        sway: f32,
        scale: f32,
        floor: f32,
        pub const rod_sides = 3;

        pub fn point(c: Current, a: V) V {
            const below = @max(0, -a.y);
            const squeeze = squeezeAt(c.phase - 0.5 * below);
            const width = 1 - narrowing * squeeze;
            const height = 1 + heightening * squeeze;
            const bend = 0.22 * below;
            const at = c.frame.point(v(
                a.x * width + bend * @sin(1.5 * c.sway - 7 * below + 4 * a.x),
                a.y * height,
                a.z * width + bend * @cos(1.1 * c.sway - 6 * below + 4 * a.z),
            ).scale(c.scale));
            return v(at.x, @max(at.y, c.floor), at.z);
        }
    };

    const Pen = paper.Figure(Current);

    pub fn preview(at: V, time: f32) Pose {
        return .{ .pos = at, .yaw = 0.8, .tilt = 0.2, .phase = time / 2.6, .sway = time };
    }

    pub fn bounds(s: Pose) paper.Bounds {
        const reach = tentacle_length * (1 + heightening);
        const crown = bell_height * (1 + heightening);
        return .{ .center = s.pos.add(v(0, (crown - reach) / 2 * s.scale, 0)), .radius = (reach + crown) / 2 * 1.3 * s.scale };
    }

    pub fn append(s: Pose, mesh: *paper.Mesh) void {
        const p = Pen{
            .mesh = mesh,
            .map = .{ .frame = .turned(s.pos, s.yaw, -s.tilt, 0), .phase = s.phase, .sway = s.sway, .scale = s.scale, .floor = s.bed + bed_drape },
            .fitting = s.fitting,
            .alpha = calc.toByte(s.opacity),
        };
        const limbs = p.painted(.jellyfish_arms);
        const flesh = paper.tempered(arm_pigment, s.shade, s.warmth);
        for (0..tentacles) |i| {
            const a = std.math.tau * (calc.number(i) + 0.5) / tentacles;
            const long = tentacle_length * if (i % 2 == 0) @as(f32, 1) else 0.78;
            trail(limbs, v(@cos(a), 0, @sin(a)).scale(0.86 * bell_radius), long, 0.017, 4, paper.tintHex(flesh, 0.92));
        }
        for (0..arms) |i| {
            const a = std.math.tau * calc.number(i) / arms;
            trail(limbs, v(@cos(a), 0, @sin(a)).scale(0.3 * bell_radius), arm_length, 0.042, 3, flesh);
        }
        s.dome(p.painted(.jellyfish_bell), limbs);
    }

    fn trail(p: Pen, root: V, long: f32, thick: f32, comptime joints: usize, color: u24) void {
        var from = root;
        for (1..joints + 1) |i| {
            const k = calc.number(i) / joints;
            const to = v(root.x, -long * k, root.z);
            p.rod(from, to, thick * (1.1 - (k - 1.0 / @as(f32, joints))), thick * (1.1 - k), color);
            from = to;
        }
    }

    fn dome(s: Pose, p: Pen, heart: Pen) void {
        const pale = paper.tempered(bell_pigment, s.shade, s.warmth);
        const flesh = paper.tempered(arm_pigment, s.shade, s.warmth);
        const crown = v(0, bell_height, 0);
        const shoulder = paper.ring(sides, v(0, 0.78 * bell_height, 0), 0.62 * bell_radius, 0.62 * bell_radius);
        const belly = paper.ring(sides, v(0, 0.3 * bell_height, 0), bell_radius, bell_radius);
        const lip = paper.ring(sides, v(0, 0, 0), 0.9 * bell_radius, 0.9 * bell_radius);
        const hollow = v(0, 0.3 * bell_height, 0);
        for (0..sides) |i| {
            const j = (i + 1) % sides;
            const stripe: f32 = if (i % 2 == 0) 1 else 0.86;
            if (i % 2 == 0) p.tri(crown, shoulder[j], shoulder[i], paper.tintHex(pale, 1.1)) else heart.tri(crown, shoulder[j], shoulder[i], flesh);
            p.quad(belly[i], shoulder[i], shoulder[j], belly[j], paper.tintHex(pale, stripe));
            p.quad(lip[i], belly[i], belly[j], lip[j], paper.tintHex(pale, 0.84 * stripe));
            p.tri(hollow, lip[i], lip[j], paper.tintHex(pale, 0.72));
        }
    }
};

pub fn appendAll(jellyfish: []const Jellyfish, time: f32, sight: *const vision.Vision, fade: ?*const vision.TerrainFade, region: ?*const Region, mesh: *paper.Mesh) void {
    for (jellyfish) |*j| {
        var pose = j.pose(time);
        const bounds = pose.bounds();
        if (region) |view| if (!view.seesSphere(bounds.center, bounds.radius)) continue;
        pose.opacity = sight.groundRenderOpacity(pose.pos, fade);
        if (pose.opacity > 0) pose.append(mesh);
    }
}

fn testPond(w: *world.World) !*terrain.Ground {
    terrain.paint(w, -6, 6, -6, 6, -1);
    const ground = try terrain.Ground.create();
    ground.build(w);
    _ = ground.fill(&w.terrain, terrain.cellAt(0.25, 0.25).?);
    ground.build(w);
    return ground;
}

test "one jellyfish drifts in pulses inside its tether and between the bed and the surface" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    const ground = try testPond(&w);
    defer ground.destroy();
    try std.testing.expect(Jellyfish.spawn(.{ .kind = .jellyfish, .x = 9, .z = 0 }, .{}, ground) == null);
    for (0..6) |seed| {
        const home = [2]f32{ 5.6, 5.6 };
        var j = Jellyfish.spawn(.{ .kind = .jellyfish, .x = home[0], .z = home[1], .seed = seed }, .{}, ground).?;
        var farthest: f32 = 0;
        var fastest: f32 = 0;
        var slowest: f32 = std.math.inf(f32);
        var low = j.y;
        var high = j.y;
        for (0..60 * 60) |i| {
            const before = j;
            j.update(ground);
            const water = swim.column(ground, j.pos).?;
            try std.testing.expect(j.y >= water.bed + 0.9 * bed_gap);
            try std.testing.expect(j.y + bell_height * (1 + heightening) < water.top);
            try std.testing.expect(@abs(j.y - before.y) < 0.02);
            farthest = @max(farthest, std.math.hypot(j.pos[0] - home[0], j.pos[1] - home[1]));
            if (i > 600) {
                fastest = @max(fastest, j.speed);
                slowest = @min(slowest, j.speed);
                low = @min(low, j.y);
                high = @max(high, j.y);
            }
        }
        try std.testing.expect(farthest > 0.5 and farthest < tether + 0.1);
        try std.testing.expect(fastest > 2 * slowest and fastest < 0.5);
        try std.testing.expect(high - low > 0.05);
    }
}

test "a jellyfish blocked short of its target turns and swims elsewhere" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    const ground = try testPond(&w);
    defer ground.destroy();
    var j = Jellyfish.spawn(.{ .kind = .jellyfish, .x = 0, .z = 0, .scale = 3, .seed = 2 }, .{}, ground).?;
    const shore = [2]f32{ 5.15, 0 };
    j.pos = shore;
    j.target = .{ 5.95, 0 };
    try std.testing.expect(ground.submergedSegment(j.pos, j.target));
    for (0..60 * 60) |_| {
        j.update(ground);
        if (std.math.hypot(j.pos[0] - shore[0], j.pos[1] - shore[1]) > 1) return;
    }
    return error.JellyfishStuck;
}

test "a jellyfish needs deep water and its bell never breaks the surface" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    w.terrain.water.put(terrain.cellAt(0.25, 0.25).?, terrain.WaterKind.clear.storeShallow());
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.build(&w);
    try std.testing.expect(ground.swimmable(0.25, 0.25));
    try std.testing.expect(!fits(ground, .{ .kind = .jellyfish, .x = 0.25, .z = 0.25 }));
}

test "a jellyfish mesh stays in its bounds through a pulse, drapes on the bed and keeps its texture" {
    var rest = paper.Mesh{};
    defer rest.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    (Pose{ .pos = v(0, 0, 0) }).append(rest.start());
    var widest: f32 = 0;
    var narrowest: f32 = std.math.inf(f32);
    for (0..40) |i| {
        const pose = Pose{ .pos = v(0, 0, 0), .yaw = 1, .tilt = 0.4, .phase = calc.number(i) / 40, .sway = calc.number(i), .bed = -0.3 };
        pose.append(moving.start());
        try std.testing.expectEqual(rest.vertices.items.len, moving.vertices.items.len);
        const bounds = pose.bounds();
        var width: f32 = 0;
        for (rest.vertices.items, moving.vertices.items) |a, b| {
            try std.testing.expectEqual(a.uv, b.uv);
            try std.testing.expect(rl.math.vector3Distance(b.p, bounds.center) <= bounds.radius);
            try std.testing.expect(b.p.y >= -0.3);
            if (b.p.y > 0) width = @max(width, calc.lengthXZ(b.p));
        }
        widest = @max(widest, width);
        narrowest = @min(narrowest, width);
    }
    try std.testing.expect(narrowest < 0.9 * widest);
}

test "a jellyfish fades with the water above it" {
    var w = world.World{ .floor_w = 24, .floor_d = 24 };
    defer w.deinit();
    const ground = try testPond(&w);
    defer ground.destroy();
    const j = Jellyfish.spawn(.{ .kind = .jellyfish, .x = 0, .z = 0 }, .{}, ground).?;
    const area = try arena.testArena();
    defer area.destroy();
    var sight = vision.Vision{};
    defer sight.deinit();
    sight.setPhase(vision.midnight, null);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ 0.8 * sight.reach, sight.reach + 0.5 }, [_]bool{ true, false }) |far, shown| {
        sight.reveal(v(far, 0, 0), area);
        appendAll(&.{j}, 0, &sight, null, null, mesh.start());
        const opacity = sight.groundRenderOpacity(v(j.pos[0], j.y, j.pos[1]), null);
        try std.testing.expectEqual(shown, mesh.vertices.items.len > 0);
        if (shown) {
            try std.testing.expect(opacity > 0 and opacity < 1);
            try std.testing.expectEqual(calc.toByte(opacity), mesh.vertices.items[0].c.a);
        } else try std.testing.expectEqual(0, opacity);
    }
}
