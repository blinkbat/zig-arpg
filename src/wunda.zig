const std = @import("std");
const rl = @import("raylib");
const V = rl.Vector3;
const v = V.init;
const paper = @import("paper.zig");
const model = @import("creature_figure.zig");
const hero = @import("hero.zig");
const melee = @import("melee.zig");
const calc = @import("calc.zig");
const camp = @import("camp.zig");
const Recipe = @import("generation.zig").Wunda;
const wardrobe = @import("wardrobe.zig");
const Figure = model.Figure;
const expression = @import("expression.zig");
const Expression = expression.Expression;
const Frame = paper.Frame;
const lerp = std.math.lerp;
const tau = std.math.tau;
const sides = [_]f32{ -1, 1 };
const across = v(1, 0, 0);
const up = v(0, 1, 0);

const staff_at = v(0.47, 0, 0.23);
const staff_grip = v(0.47, 1.0, 0.23);
const staff_crown = v(staff_grip.x, staff_grip.y + 0.62, staff_grip.z);

// The claws of the staff hold a torch flame whatever the recipe says.
pub fn flame() V {
    const pose = Pose{ .pos = calc.zero, .face = v(0, 0, 1) };
    return pose.frame().point(staff_crown.add(v(0, 0.05, 0)));
}

const tome_at = v(-0.15, 1.01, 0.4);
const tome_hand = v(-0.17, 0.955, 0.36);

pub const Pose = struct {
    pos: V,
    face: V,
    clock: f32 = 0,
    recipe: Recipe = .{},
    seed: usize = 11,
    mood: Expression = .{},

    pub fn of(recipe: Recipe, seed: usize) Pose {
        return .{ .pos = calc.zero, .face = v(0, 0, 1), .recipe = recipe, .seed = seed };
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 1.1, 0)), .radius = 1.42 };
    }

    fn frame(p: Pose) Frame {
        return melee.bodyFrame(p.pos, p.face, 0, 0);
    }

    pub fn dress(p: Pose, mesh: *paper.Mesh) void {
        p.dressIn(mesh, .{});
    }

    pub fn dressIn(p: Pose, mesh: *paper.Mesh, fitting: wardrobe.Fitting) void {
        emit(.{ .map = .{ .frame = p.frame(), .seed = p.seed }, .mesh = mesh.start(), .shadow_opacity = 1, .fitting = fitting }, p);
    }
};

const Row = struct { y: f32, x: f32, z: f32, fore: f32 = 0 };
const around = 10;
const feet_apart = tau / 12.0;

// The first two points stand in front, one over each foot.
fn gather(row: Row, fold: f32, clock: f32) [around]V {
    const center = v(0, row.y, row.fore);
    var ring: [around]V = undefined;
    for (&ring, 0..) |*pt, i| {
        const n: f32 = @floatFromInt(i);
        const step = (tau - feet_apart) / @as(f32, around - 1);
        const turn = tau / 4.0 + if (i == 0) -0.5 * feet_apart else 0.5 * feet_apart + step * (n - 1);
        const k: f32 = if (i == 0 or i % 2 == 1) 1 else -1;
        const out = 1 + 0.075 * fold * k + 0.012 * fold * @sin(clock * 1.1 + 0.9 * n);
        pt.* = center.add(v(row.x * @cos(turn), 0, row.z * @sin(turn)).scale(out));
    }
    return ring;
}

fn drape(ring: *[around]V, rise: f32) void {
    for ([_]usize{ 0, 1 }) |i| ring[i].y += rise;
    for ([_]usize{ 2, around - 1 }) |i| ring[i].y += 0.4 * rise;
}

fn widened(row: Row, by: f32) Row {
    return .{ .y = row.y, .x = row.x * by, .z = row.z * by, .fore = row.fore };
}

const instep = 0.106;

const Step = struct { ahead: f32, y: f32, wide: f32 = 0, tall: f32 = 0 };

fn shoe(p: Figure, hem: V, r: Recipe) void {
    const s = std.math.sign(hem.x);
    const toe: []const Step = switch (r.shoes) {
        .plain => &.{ .{ .ahead = 0.1, .y = 0.026, .wide = 0.056, .tall = 0.05 }, .{ .ahead = 0.135, .y = 0.02 } },
        .pointed => &.{ .{ .ahead = 0.11, .y = 0.022, .wide = 0.046, .tall = 0.044 }, .{ .ahead = 0.23, .y = 0.016 } },
        .curled => &.{
            .{ .ahead = 0.12, .y = 0.048, .wide = 0.053, .tall = 0.05 },
            .{ .ahead = 0.195, .y = 0.105, .wide = 0.034, .tall = 0.034 },
            .{ .ahead = 0.19, .y = 0.175, .wide = 0.021, .tall = 0.022 },
            .{ .ahead = 0.12, .y = 0.178 },
        },
    };
    var steps = std.BoundedArray(Step, 6){};
    steps.appendSliceAssumeCapacity(&.{ .{ .ahead = -0.13, .y = 0.034, .wide = 0.066, .tall = 0.066 }, .{ .ahead = 0.025, .y = 0.034, .wide = 0.074, .tall = 0.068 } });
    steps.appendSliceAssumeCapacity(toe);
    const ahead = v(0.2 * s, 0, 1).normalize();
    const side = up.crossProduct(ahead);
    const sole = v(0.95 * hem.x, 0, hem.z);
    const leather = camp.ink(p, .wunda_shoes);
    var points: [6]V = undefined;
    for (steps.constSlice(), points[0..steps.len]) |step, *at| at.* = sole.add(ahead.scale(step.ahead)).add(v(0, step.y, 0));
    const last = steps.len - 1;
    var ring: [3]V = undefined;
    for (steps.constSlice()[0..last], 0..) |step, i| {
        const along = points[i + 1].subtract(points[i -| 1]).normalize();
        const next = paper.section(3, points[i], side.crossProduct(along), side, step.tall, step.wide);
        if (i > 0) leather.join(&next, &ring, p.map.worn(180 + i, 0.14));
        ring = next;
    }
    leather.fan(points[last], &ring, 1);
}

fn robe(p: Figure, clock: f32, r: Recipe) void {
    const full: f32 = switch (r.robe) {
        .narrow => 0.84,
        .full => 1,
        .heavy => 1.12,
    };
    const pleat: f32 = switch (r.robe) {
        .narrow => 0.6,
        .full => 1,
        .heavy => 1.5,
    };
    const rows = [_]Row{
        .{ .y = 0.025, .x = 0.385, .z = 0.345, .fore = -0.03 },
        .{ .y = 0.09, .x = 0.37, .z = 0.33, .fore = -0.025 },
        .{ .y = 0.48, .x = 0.29, .z = 0.236, .fore = -0.01 },
        .{ .y = 0.86, .x = 0.203, .z = 0.15 },
    };
    const folds = [_]f32{ 1, 0.95, 0.55, 0 };
    const waist = paper.ring(6, v(0, 0.86, 0), 0.215, 0.162);
    const chest = paper.ring(6, v(0, 1.1, 0), 0.29, 0.176);
    camp.ink(p, .wunda_robe).join(&waist, &chest, 1);
    var last = gather(widened(rows[0], full), folds[0] * pleat, clock);
    for (last[0..2]) |foot| shoe(p, foot, r);
    const rise = instep + 0.018 - rows[0].y;
    drape(&last, rise);
    for (rows[1..], folds[1..], 1..) |row, crease, j| {
        const fold = crease * pleat;
        var next = gather(if (j < 3) widened(row, full) else row, fold, clock);
        if (j == 1) drape(&next, rise);
        for (0..around) |i| {
            const k = (i + 1) % around;
            const front = i == 0;
            const shade: f32 = if (j == 1) 1 else if (front) 1.2 else if (i % 2 == 0 and fold > 0) 0.76 else 1;
            camp.ink(p, if (j == 1) .wunda_trim else .wunda_robe).quad(last[i], last[k], next[k], next[i], shade * p.map.worn(16 * j + i, 0.14));
        }
        last = next;
    }
}

fn belt(p: Figure) void {
    const low = paper.ring(8, v(0, 0.82, 0), 0.232, 0.178);
    const high = paper.ring(8, v(0, 0.89, 0), 0.226, 0.173);
    camp.ink(p, .wunda_leather).join(&low, &high, 1);
    camp.ink(p, .wunda_brass).spike(5, v(0, 0.855, 0.16), v(0, 0.855, 0.195), 0.046, 1);
    for ([_]f32{ 0.9, 2.35 }, [_]f32{ 0.075, 0.064 }) |angle, size| {
        const at = v(0.262 * @cos(angle), 0.74, 0.2 * @sin(angle) + 0.012);
        const belly = paper.ring(4, at, size * 1.05, size * 0.85);
        const mouth = paper.ring(4, at.add(v(0, size, 0)), size * 0.68, size * 0.54);
        camp.ink(p, .wunda_leather).fan(at.add(v(0, -size * 1.1, 0)), &belly, 0.8);
        camp.ink(p, .wunda_leather).join(&belly, &mouth, 1);
        camp.ink(p, .wunda_trim).cap(&mouth, 1);
    }
    for ([_]f32{ 0.45, 0.62 }, [_]wardrobe.Part{ .wunda_cover, .wunda_brass }) |angle, part| {
        const at = v(0.262 * @cos(angle), 0.8, 0.21 * @sin(angle));
        camp.ink(p, part).spike(4, at.add(v(0.012, -0.11, 0.006)), at, 0.028, 1.2);
    }
}

fn shawl(p: Figure, clock: f32, r: Recipe) void {
    const drop: f32 = switch (r.shawl) {
        .short => 0.07,
        .ragged => 0,
        .long => -0.12,
    };
    const tear: f32 = if (r.shawl == .ragged) 1 else 0.45;
    const n = 8;
    const collar = paper.ring(n, v(0, 1.262, 0.01), 0.15, 0.14);
    const yoke = paper.ring(n, v(0, 1.185, 0.0), 0.325, 0.205);
    var hem = paper.ring(n, v(0, 1.0 + drop, 0.005), 0.395 - 0.2 * drop, 0.272 - 0.15 * drop);
    for (&hem, 0..) |*pt, i| pt.y += 0.18 * @abs(pt.x) - 0.12 * pt.x * 0.6 - 0.05 * @max(0, -pt.z) / 0.27 + 0.006 * @sin(clock * 1.3 + @as(f32, @floatFromInt(i)));
    for (0..n) |i| {
        const j = (i + 1) % n;
        camp.ink(p, .wunda_shawl).quad(collar[i], collar[j], yoke[j], yoke[i], 1.2 * p.map.worn(300 + i, 0.14));
        camp.ink(p, .wunda_shawl).quad(yoke[i], yoke[j], hem[j], hem[i], p.map.worn(320 + i, 0.16));
        const point = hem[i].lerp(hem[j], 0.35 + 0.3 * p.map.noise(340 + i)).add(v(0, -tear * (0.07 + 0.08 * p.map.noise(360 + i)), 0));
        camp.ink(p, .wunda_shawl).tri(hem[i], hem[j], point, if (i % 2 == 0) 0.92 else 0.84);
    }
    camp.ink(p, .wunda_brass).spike(5, v(0.02, 1.175, 0.205), v(0.02, 1.172, 0.24), 0.047, 1);
}

fn lock(p: Figure, path: [4]V, radius: f32, shade: f32) void {
    const strands = camp.ink(p, .wunda_hair);
    strands.tube(4, path[0], path[1], 0.8 * radius, radius, shade);
    strands.tube(4, path[1], path[2], radius, 0.86 * radius, 0.94 * shade);
    strands.spike(4, path[2], path[3], 0.86 * radius, 0.88 * shade);
}

fn hair(p: Figure, clock: f32, r: Recipe) void {
    const strands = camp.ink(p, .wunda_hair);
    const length: f32 = if (r.hair == .short) 0.42 else 1;
    const wild: f32 = if (r.hair == .wild) 1.5 else 1;
    const sway = 0.012 * @sin(clock * 0.9);
    var hairline = paper.ring(7, v(0, 0, 0.014), 0.262, 0.23);
    for (&hairline) |*a| a.y = 1.365 + 0.48 * a.z;
    const roots = paper.ring(7, v(0, 1.54, 0.016), 0.264, 0.23);
    camp.ink(p, .wunda_hair).join(&hairline, &roots, 1);
    const back_top = [_]V{ v(-0.24, 1.44, -0.05), v(-0.1, 1.42, -0.225), v(0.1, 1.42, -0.225), v(0.24, 1.44, -0.05) };
    var last = back_top;
    for ([_]f32{ 1.1, 0.74 }, [_]f32{ 1.16, 0.76 }, [_]f32{ 0.07, 0.09 }, 0..) |y, wide, out, j| {
        var next: [back_top.len]V = undefined;
        for (&next, back_top, 0..) |*pt, top, i| pt.* = v(top.x * (1 + (wide * wild - 1) * length) + sway * @as(f32, @floatFromInt(j)), 1.42 - (1.42 - y) * length - 0.045 * wild * @as(f32, @floatFromInt(i % 2)), top.z - out * wild * length);
        for (0..back_top.len - 1) |i| strands.quad(last[i], last[i + 1], next[i + 1], next[i], (if (i % 2 == 0) @as(f32, 1) else 0.82) * p.map.worn(360 + 5 * j + i, 0.12));
        last = next;
    }
    for (sides, 0..) |s, i| {
        if (r.hair == .wild) lock(p, .{ v(s * 0.25, 1.42, -0.03), v(s * 0.34, 1.26, -0.06), v(s * 0.38, 1.06, -0.02), v(s * 0.43, 0.94, 0.04) }, 0.06, 0.9);
        const drop = 0.05 * @as(f32, @floatFromInt(i));
        if (r.hair != .short) lock(p, .{ v(s * 0.225, 1.47, 0.09), v(s * 0.255, 1.28, 0.135), v(s * 0.215, 1.08, 0.215), v(s * 0.155 + sway, 0.9 - drop, 0.215) }, 0.064, 1);
        strands.spike(4, v(s * 0.25, 1.46, 0.0), v(s * 0.3, 1.14, 0.09), 0.066, 0.82);
    }
}

fn skull(p: Figure) void {
    const skin = camp.ink(p, .wunda_skin);
    const chin = paper.ring(7, v(0, 1.242, 0.05), 0.12, 0.13);
    const jaw = paper.ring(7, v(0, 1.288, 0.038), 0.205, 0.184);
    const temple = paper.ring(7, v(0, 1.535, 0.018), 0.253, 0.217);
    skin.join(&chin, &jaw, 1);
    skin.join(&jaw, &temple, 1);
}

fn features(p: Figure, clock: f32, mood: Expression) void {
    const knit = 0.024 * mood.brow_angle;
    const raise = 0.022 * mood.brow_height;
    const blink = calc.window(@mod(clock, 5.1), 0.1, 0.17, 0.21, 0.31);
    for (sides) |s| {
        const at = v(s * 0.094, 1.41, 0.224);
        const tall = 0.031 * (1 - 0.9 * blink) * mood.eyeHeight(0.4);
        const white = paper.section(6, at.add(v(0, 0, 0.012)), v(1, 0, -0.42 * s), up, 0.038, tall);
        camp.ink(p, .wunda_pages).cap(&white, 1.12);
        const iris = paper.section(5, at.add(v(-s * 0.003, 0.001, 0.018)), v(1, 0, -0.42 * s), up, 0.021, 0.8 * tall);
        camp.ink(p, .wunda_eyes).cap(&iris, 0.62);
        const lash = [_]V{ at.add(v(-s * 0.04, 0.5 * tall, 0.032)), at.add(v(s * 0.05, 0.62 * tall, -0.002)) };
        camp.ink(p, .wunda_eyes).quad(lash[0], lash[1], lash[1].add(v(-s * 0.012, 0.022, 0)), lash[0].add(v(s * 0.012, 0.018, 0)), 0.34);
        camp.ink(p, .wunda_hair).quad(at.add(v(-s * 0.036, 0.063 + knit + raise, 0.022)), at.add(v(s * 0.05, 0.061 - 0.6 * knit + raise, -0.012)), at.add(v(s * 0.05, 0.054 - 0.6 * knit + raise, -0.012)), at.add(v(-s * 0.036, 0.051 + knit + raise, 0.022)), 0.82);
    }
    const bridge = v(0, 1.395, 0.234);
    const tip = v(0, 1.367, 0.262);
    camp.ink(p, .wunda_skin).tri(bridge, tip, v(0.018, 1.36, 0.232), 0.96);
    camp.ink(p, .wunda_skin).tri(bridge, v(-0.018, 1.36, 0.232), tip, 1.04);
    camp.ink(p, .wunda_skin).tri(tip, v(-0.018, 1.36, 0.232), v(0.018, 1.36, 0.232), 0.84);
    const lips = camp.ink(p, .wunda_robe);
    if (!mood.mouthMoves()) return lips.quad(v(-0.036, 1.324, 0.219), v(0, 1.331, 0.233), v(0.036, 1.325, 0.219), v(0, 1.311, 0.229), 1.5);
    const mouth = expression.Mouth{ .at = v(0, 1.324, 0.236), .reach = 0.044, .bow = 0.018, .curl = 0.02, .gape = 0.018 };
    for (mouth.strips(mood)) |c| lips.quad(c[0], c[1], c[2], c[3], 1.1);
}

const Bend = struct { at: V, x: f32, z: f32, dent: f32 = 0, side: f32 = 0 };

fn hat(p: Figure, clock: f32, r: Recipe) void {
    const tall: f32 = switch (r.hat_height) {
        .short => 0.76,
        .tall => 1,
        .towering => 1.2,
    };
    const sag: f32 = switch (r.hat_sag) {
        .upright => 0.15,
        .sagging => 1,
        .fallen => 1.5,
    };
    const press_depth: f32 = switch (r.hat_dents) {
        .smooth => 0,
        .dimpled => 1,
        .battered => 1.6,
    };
    const wide: f32 = if (r.hat_brim == .narrow) 0.8 else 1;
    const hang: f32 = if (r.hat_brim == .drooping) 0.11 else 0;
    const n = 8;
    const droop = 0.012 * @sin(clock * 1.4) + 0.006 * @sin(clock * 3.1);
    const seat = v(0, 1.545, 0.012);
    var brim = paper.ring(n, seat, 0.55 * wide, 0.5 * wide);
    var under = brim;
    for (&brim, &under, 0..) |*top, *bottom, i| {
        const turn = tau * (@as(f32, @floatFromInt(i)) + 0.5) / n;
        const radius = 1 + 0.07 * @cos(3 * turn + 0.6);
        top.* = seat.lerp(top.*, radius);
        top.y += 0.034 * @cos(3 * turn + 0.4) - 0.045 + 0.13 * @max(0, @sin(turn)) - 0.02 * @max(0, -@sin(turn));
        top.y -= hang * (0.4 + 0.6 * @abs(@cos(turn)));
        bottom.* = seat.lerp(top.*, 0.985).add(v(0, -0.022, 0));
    }
    const foot = paper.ring(n, v(0, 1.575, 0.008), 0.283, 0.246);
    camp.ink(p, .wunda_hat).cap(&under, 0.66);
    camp.ink(p, .wunda_hat).join(&under, &brim, 0.66);
    for (0..n) |i| {
        const j = (i + 1) % n;
        camp.ink(p, .wunda_hat).quad(brim[i], brim[j], foot[j], foot[i], p.map.worn(500 + i, 0.16));
    }
    const spine = [_]Bend{
        .{ .at = v(0, 1.66, 0.004), .x = 0.272, .z = 0.238 },
        .{ .at = v(-0.006, 1.81, -0.016), .x = 0.212, .z = 0.19, .dent = 0.4, .side = 1.05 },
        .{ .at = v(-0.034, 1.98, -0.058), .x = 0.15, .z = 0.14, .dent = 0.3, .side = 2.9 },
        .{ .at = v(-0.112 - 0.2 * droop, 2.15, -0.148), .x = 0.092, .z = 0.092, .dent = 0.35, .side = 2.1 },
        .{ .at = v(-0.232 - 0.7 * droop, 2.18 - 1.4 * droop, -0.25), .x = 0.05, .z = 0.052 },
    };
    const point = v(-0.322 - droop, 2.06 - 3 * droop, -0.312);
    var last = foot;
    // The base stands on the brim. Height and sag grow toward the point.
    const shape = struct {
        fn of(at: V, height: f32, fall: f32) V {
            const t = calc.ramp(at.y, 1.62, 2.1);
            const upright = v(0.25 * at.x, 1.62 + 1.12 * (at.y - 1.62) + 0.3 * @max(0, -at.x), 0.25 * at.z);
            const bent = upright.lerp(at, fall);
            return v(bent.x, 1.62 + (bent.y - 1.62) * lerp(1, height, t), bent.z);
        }
    }.of;
    const tip = shape(point, tall, sag);
    for (spine, 0..) |raw, j| {
        var bend = raw;
        bend.at = shape(raw.at, tall, sag);
        bend.dent *= press_depth;
        const ahead = if (j + 1 < spine.len) shape(spine[j + 1].at, tall, sag) else tip;
        const behind = if (j > 0) shape(spine[j - 1].at, tall, sag) else v(0, 1.5, 0.01);
        const axis = ahead.subtract(behind).normalize();
        const z = paper.orthogonal(v(0, 0, 1), axis);
        const x = paper.orthogonal(across, axis);
        var ring = paper.section(n, bend.at, x, z, bend.x, bend.z);
        for (&ring, 0..) |*pt, i| {
            const turn = tau * (@as(f32, @floatFromInt(i)) + 0.5) / n;
            const press = std.math.pow(f32, @max(0, @cos(turn - bend.side)), 4);
            pt.* = bend.at.lerp(pt.*, (1 - bend.dent * press) * p.map.worn(520 + n * j + i, 0.05));
        }
        for (0..n) |i| {
            const k = (i + 1) % n;
            camp.ink(p, if (j == 0) .wunda_leather else .wunda_hat).quad(last[i], last[k], ring[k], ring[i], p.map.worn(620 + n * j + i, if (j == 0) 0.08 else 0.18));
        }
        last = ring;
    }
    camp.ink(p, .wunda_hat).fan(tip, &last, 1);
    const buckle = v(0.07, 1.618, 0.236);
    camp.ink(p, .wunda_brass).spike(5, buckle, buckle.add(v(0.008, 0, 0.03)), 0.047, 1);
}

fn sleeveAndHand(p: Figure, hand: V, grip_axis: V, side: f32, clock: f32) void {
    const arm = hero.Arm.solve(melee.shoulderSocket(side), hand, grip_axis, side);
    const lower = arm.wrist.subtract(arm.elbow).normalize();
    camp.ink(p, .wunda_robe).tube(5, arm.shoulder.add(v(-0.03 * side, 0.01, 0)), arm.elbow, 0.112, 0.092, 1);
    const x = paper.orthogonal(up, lower);
    const y = x.crossProduct(lower);
    const n = 6;
    const start = paper.section(n, arm.elbow, y, x, 0.092, 0.095);
    var bell = paper.section(n, arm.elbow.lerp(arm.wrist, 0.86), y, x, 0.128, 0.13);
    var trim = paper.section(n, arm.elbow.lerp(arm.wrist, 0.98), y, x, 0.142, 0.144);
    for ([_]*[n]V{ &bell, &trim }, [_]f32{ 0.1, 0.13 }) |ring, hang| for (ring) |*pt| {
        const below = @max(0, arm.wrist.lerp(arm.elbow, 0.1).y - pt.y) / 0.14;
        pt.y -= hang * below * (1 + 0.06 * @sin(clock * 1.2 + side));
    };
    camp.ink(p, .wunda_robe).join(&start, &bell, 1);
    camp.ink(p, .wunda_trim).join(&bell, &trim, 1);
    camp.ink(p, .wunda_robe).cap(&bell, 0.76);
    const cuff = paper.section(5, arm.wrist.subtract(lower.scale(0.06)), y, x, 0.05, 0.054);
    const knuckles = paper.section(5, hand.add(lower.scale(0.06)), y, x, 0.066, 0.068);
    camp.ink(p, .wunda_skin).join(&cuff, &knuckles, 1);
    camp.ink(p, .wunda_skin).cap(&knuckles, 1.06);
}

fn staff(p: Figure, r: Recipe) void {
    const wander: f32 = switch (r.staff) {
        .straight => 0,
        .crooked => 1,
        .gnarled => 2.1,
    };
    const bends = [_]V{ staff_at.add(v(0.02 * wander, 0.012, 0)), staff_at.add(v(-0.014 * wander, 0.5, 0.012 * wander)), staff_grip, staff_grip.add(v(0.018 * wander, 0.34, 0.008 * wander)), staff_crown };
    const radii = [_]f32{ 0.026, 0.036, 0.034, 0.036, 0.05 };
    const wood = camp.ink(p, .wunda_staff);
    for (0..bends.len - 1) |i| wood.tube(4, bends[i], bends[i + 1], radii[i], radii[i + 1], p.map.worn(700 + i, 0.2));
    if (r.staff == .gnarled) for ([_]usize{ 1, 3 }) |i| wood.rod(3, bends[i].add(v(0, -0.035, 0)), bends[i].add(v(0, 0.035, 0)), radii[i] * 1.6, radii[i] * 1.4, 0.8);
    const crown = bends[bends.len - 1];
    for (0..3) |i| {
        const a = tau * @as(f32, @floatFromInt(i)) / 3 + 0.5;
        const out = v(@cos(a), 0, @sin(a));
        const elbow = crown.add(out.scale(0.115)).add(v(0, 0.11, 0));
        const tall = crown.add(out.scale(0.1)).add(v(0, 0.22 + 0.03 * p.map.noise(720 + i), 0));
        const tip = crown.add(out.scale(0.035)).add(v(0, 0.33 + 0.05 * p.map.noise(730 + i), 0));
        wood.tube(3, crown, elbow, 0.036, 0.03, 1);
        wood.tube(3, elbow, tall, 0.03, 0.022, 0.8);
        wood.spike(3, tall, tip, 0.022, 1);
    }
    const string = staff_grip.add(v(0.02, 0.47, 0.035));
    const plume = string.add(v(0.02, -0.1, 0.02));
    camp.ink(p, .wunda_trim).tube(3, string, plume, 0.007, 0.007, 1);
    camp.ink(p, .wunda_cover).tri(plume, plume.add(v(0.035, -0.06, 0.012)), plume.add(v(0.012, -0.17, 0.008)), 1.45);
    camp.ink(p, .wunda_cover).tri(plume, plume.add(v(0.012, -0.17, 0.008)), plume.add(v(-0.02, -0.06, 0.0)), 1.2);
}

fn tome(p: Figure, clock: f32, open: bool) void {
    const breath = 0.006 * @sin(clock * 1.7);
    const book = model.framed(p, Frame.turned(tome_at.add(v(0, breath, 0)), 0.1, 0.5, 0.04));
    const deep: f32 = 0.155;
    if (!open) {
        const shut = model.framed(p, Frame.turned(tome_at.add(v(0, breath - 0.02, 0)), 0.1, 0.32, 0.04));
        const shell = camp.ink(shut, .wunda_cover);
        camp.box(camp.ink(shut, .wunda_pages), v(0.004, 0.035, 0), v(0.112, 0.03, 0.15), 1, 790);
        camp.box(shell, v(0, 0.075, 0), v(0.124, 0.01, deep + 0.014), 1, 795);
        camp.box(shell, v(-0.122, 0.036, 0), v(0.012, 0.045, deep + 0.014), 0.86, 800);
        camp.box(camp.ink(shut, .wunda_brass), v(0.118, 0.036, 0), v(0.012, 0.045, 0.022), 1, 805);
        return;
    }
    for (sides) |s| {
        const spine = v(0.014 * s, 0, 0);
        const edge = v(0.232 * s, 0.05, 0);
        const lift = v(0, 0.012, 0);
        const drop = v(0, -0.012, 0);
        const z = v(0, 0, deep + 0.014);
        const outline = [_]V{ spine.subtract(z), edge.subtract(z), edge.add(z), spine.add(z) };
        var low: [4]V = undefined;
        var high: [4]V = undefined;
        for (outline, &low, &high) |at, *a, *b| {
            a.* = at.add(drop);
            b.* = at.add(lift);
        }
        camp.ink(book, .wunda_trim).join(&low, &high, 1);
        camp.ink(book, .wunda_cover).quad(low[0], low[1], low[2], low[3], 1);

        const curve = [_]V{ v(0.004 * s, 0.024, 0), v(0.068 * s, 0.075, 0), v(0.218 * s, 0.07, 0) };
        const d = v(0, 0, deep);
        for (curve[0 .. curve.len - 1], curve[1..], 0..) |a, b, i| camp.ink(book, .wunda_pages).quad(a.subtract(d), b.subtract(d), b.add(d), a.add(d), if (i == 0) 0.87 else 1);
        const fore = curve[curve.len - 1];
        const base = v(0.222 * s, 0.052, 0);
        camp.ink(book, .wunda_pages).quad(fore.subtract(d), base.subtract(d), base.add(d), fore.add(d), 0.87);
        for ([_]f32{ -1, 1 }) |end| for (curve[0 .. curve.len - 1], curve[1..]) |a, b| {
            const e = d.scale(end);
            camp.ink(book, .wunda_pages).quad(a.add(e), b.add(e), v(b.x, 0.05 * @abs(b.x) / 0.23 + 0.01, 0).add(e), v(a.x, 0.05 * @abs(a.x) / 0.23 + 0.01, 0).add(e), 0.87);
        };
        for (0..3) |i| {
            if (s < 0 and i < 1) continue;
            const row = -0.095 + 0.085 * @as(f32, @floatFromInt(i));
            const length = 0.09 + 0.035 * p.map.noise(780 + i);
            const from = v(0.075 * s, 0.079, row);
            const to = v((0.075 + length) * s, 0.0805, row);
            camp.ink(book, .wunda_pages).quad(from.add(v(0, 0, -0.011)), to.add(v(0, 0, -0.011)), to.add(v(0, 0, 0.011)), from.add(v(0, 0, 0.011)), 0.45);
        }
        if (s < 0) {
            const mark = v(-0.13, 0.083, -0.075);
            camp.ink(book, .wunda_robe).tri(mark.add(v(-0.034, 0, -0.024)), mark.add(v(0.034, 0, -0.024)), mark.add(v(0, 0, 0.036)), 1.2);
        }
    }
    camp.ink(book, .wunda_robe).quad(v(-0.01, 0.034, -deep), v(0.012, 0.034, -deep), v(0.012, 0.034, deep + 0.03), v(-0.01, 0.034, deep + 0.03), 1.2);
    camp.ink(book, .wunda_robe).quad(v(-0.01, 0.034, deep + 0.03), v(0.012, 0.034, deep + 0.03), v(0.03, -0.1, deep + 0.055), v(0.004, -0.085, deep + 0.055), 1.2);
}

fn emit(p: Figure, pose: Pose) void {
    const clock = pose.clock;
    const r = pose.recipe;
    robe(p, clock, r);
    belt(p);
    const chest = model.framed(p, Frame.turned(v(0, 0.005 * @sin(clock * 1.7), 0), 0, 0, 0));
    sleeveAndHand(chest, staff_grip, up, 1, clock);
    sleeveAndHand(chest, tome_hand, v(1, 0, 0), -1, clock);
    shawl(chest, clock, r);
    const lift = calc.window(@mod(clock, 11), 5, 6, 8.2, 9.4);
    const pivot = v(0, 1.25, 0);
    const nod = Frame.turned(pivot, lerp(0.09, -0.24, lift), lerp(-0.16, 0.02, lift), -0.03);
    const head = model.framed(chest, nod.at(pivot.subtract(nod.vector(pivot))));
    skull(head);
    features(head, clock, pose.mood);
    hair(head, clock, r);
    hat(head, clock, r);
    staff(p, r);
    tome(p, clock, r.tome == .open);
}

test "Wunda's arms reach her staff and tome at the hero's bone lengths" {
    for ([_]V{ staff_grip, tome_hand }, [_]V{ up, across }, [_]f32{ 1, -1 }) |hand, axis, side| {
        const arm = hero.Arm.solve(melee.shoulderSocket(side), hand, axis, side);
        try std.testing.expectApproxEqAbs(melee.upper_arm_length, arm.shoulder.distance(arm.elbow), 0.001);
        try std.testing.expectApproxEqAbs(melee.forearm_length, arm.elbow.distance(arm.wrist), 0.001);
        try std.testing.expectApproxEqAbs(melee.wrist_to_grip, arm.wrist.distance(hand), 0.001);
    }
}

const Hem = struct {
    shoes: std.BoundedArray([3]V, 128) = .{},
    skirt: std.BoundedArray([3]V, 256) = .{},

    pub fn face(h: *Hem, part: wardrobe.Part, a: V, b: V, c: V, _: rl.Color) void {
        if (part == .wunda_shoes) return h.shoes.appendAssumeCapacity(.{ a, b, c });
        const low = @min(a.y, @min(b.y, c.y)) < 0.4;
        if (low and (part == .wunda_robe or part == .wunda_trim)) h.skirt.appendAssumeCapacity(.{ a, b, c });
    }

    fn pierces(edges: []const [3]V, faces: []const [3]V) bool {
        for (edges) |edge| for (0..3) |i| {
            const from = edge[i];
            const span = edge[(i + 1) % 3].subtract(from);
            for (faces) |f| {
                const hit = rl.getRayCollisionTriangle(.{ .position = from, .direction = span.normalize() }, f[0], f[1], f[2]);
                if (hit.hit and hit.distance < span.length()) return true;
            }
        };
        return false;
    }
};

test "Wunda's robe hangs over her shoes without cutting into them" {
    for (std.enums.values(@FieldType(Recipe, "robe"))) |cut| for (std.enums.values(@FieldType(Recipe, "shoes"))) |shoes| {
        var hem = Hem{};
        camp.build(.wunda, 11, .{ .wunda = .{ .robe = cut, .shoes = shoes } }, &hem);
        try std.testing.expect(hem.shoes.len > 0 and hem.skirt.len > 0);
        try std.testing.expect(!Hem.pierces(hem.shoes.constSlice(), hem.skirt.constSlice()));
        try std.testing.expect(!Hem.pierces(hem.skirt.constSlice(), hem.shoes.constSlice()));
    };
}

test "Wunda stays on the ground inside her bounds and her hat tip droops below its highest fold" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..48) |i| {
        const pose = Pose{ .pos = v(-1, 0, 2), .face = v(0, 0, 1), .clock = @as(f32, @floatFromInt(i)) * 0.31 };
        pose.dress(&mesh);
        var top: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(vertex.p.y > -0.02);
            if (!pose.bounds().contains(vertex.p)) {
                std.debug.print("outside at {any}\n", .{vertex.p.subtract(pose.pos)});
                return error.TestUnexpectedResult;
            }
            top = @max(top, vertex.p.y);
        }
        mesh.vertices.clearRetainingCapacity();
        hat(.{ .map = .{ .frame = melee.bodyFrame(calc.zero, v(0, 0, 1), 0, 0), .seed = 11 }, .mesh = &mesh }, pose.clock, .{});
        var highest: f32 = 0;
        var tip = v(0, 0, 0);
        for (mesh.vertices.items) |vertex| {
            highest = @max(highest, vertex.p.y);
            if (calc.lengthXZ(vertex.p) > calc.lengthXZ(tip) and vertex.p.y > 1.95) tip = vertex.p;
        }
        try std.testing.expect(tip.y < highest - 0.08);
    }
}
