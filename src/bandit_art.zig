const std = @import("std");
const rl = @import("raylib");
const bandit = @import("bandit.zig");
const calc = @import("calc.zig");
const hero_motion = @import("hero_motion.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");

const Breed = bandit.Breed;
const Pose = bandit.Pose;
const Body = Pose.Body;
const Figure = model.Figure;
const Frame = paper.Frame;
const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const number = calc.number;
const tau = std.math.tau;
const tone = paper.tintHex;
const sides = bandit.sides;
const up = v(0, 1, 0);

const round = 8;
const Ring = [round]V;

fn ring(frame: Frame, y: f32, rx: f32, rz: f32, z: f32) Ring {
    return paper.section(round, frame.point(v(0, y, z)), frame.x, frame.z, rx, rz);
}

fn wall(fig: Figure, low: []const V, high: []const V, color: u24, salt: usize, rough: f32) void {
    for (0..low.len) |i| {
        const k = (i + 1) % low.len;
        fig.quad(low[i], high[i], high[k], low[k], tone(color, fig.map.worn(salt + i, rough)));
    }
}

fn block(fig: Figure, frame: Frame, center: V, half: V, color: u24) void {
    const box = paper.boxCorners(center, half);
    var low: [4]V = undefined;
    var high: [4]V = undefined;
    for (&low, &high, box.low, box.high) |*a, *b, c, d| {
        a.* = frame.point(c);
        b.* = frame.point(d);
    }
    fig.join(&low, &high, tone(color, 0.86));
    fig.quad(high[0], high[1], high[2], high[3], tone(color, 1.12));
    fig.quad(low[3], low[2], low[1], low[0], tone(color, 0.68));
}

const Look = struct {
    fig: Figure,
    color: u24,

    fn of(fig: Figure, p: Pose, comptime piece: bandit.Piece) Look {
        const part = p.breed.part(piece);
        return .{ .fig = fig.painted(part), .color = part.pigment() };
    }
};

fn torso(fig: Figure, p: Pose, b: *const Body) void {
    const build = bandit.physique(p.breed);
    const w = build.width;
    const t = build.torso / 0.27;
    const cloth = Look.of(fig, p, .clothes);
    const leather = Look.of(fig, p, .leather);
    const steel = Look.of(fig, p, .steel);
    const rows = [_]Ring{
        ring(b.pelvis, -0.21, 0.215 * w, 0.185 * w, 0),
        ring(b.pelvis, -0.05, 0.19 * w, 0.155 * w, 0),
        ring(b.pelvis, 0.05, 0.168 * w, 0.135 * w, 0),
        ring(b.chest, 0.03, 0.165 * w, 0.132 * w, 0),
        ring(b.chest, 0.13 * t, 0.205 * w, 0.158 * w, 0.01),
        ring(b.chest, 0.23 * t, 0.225 * w, 0.155 * w, 0),
        ring(b.chest, 0.30 * t, 0.155 * w, 0.115 * w, 0),
        ring(b.chest, 0.36 * t, 0.075, 0.075, 0.005),
    };
    const shades = [_]f32{ 0.78, 0.90, 0.95, 0.95, 1.02, 1.08, 1.12 };
    for (rows[0 .. rows.len - 1], rows[1..], shades, 0..) |low, high, shade, j| wall(cloth.fig, &low, &high, tone(cloth.color, shade), 20 + 9 * j, 0.20);
    cloth.fig.fan(b.pelvis.point(v(0, -0.12, 0)), &rows[0], tone(cloth.color, 0.5));
    const belt = [2]Ring{ ring(b.pelvis, 0.015, 0.192 * w, 0.158 * w, 0), ring(b.pelvis, 0.085, 0.187 * w, 0.153 * w, 0) };
    wall(leather.fig, &belt[0], &belt[1], tone(leather.color, 0.92), 110, 0.14);
    block(steel.fig, b.pelvis, v(0, 0.05, 0.163 * w), v(0.040, 0.036, 0.012), steel.color);
    const crossed = p.breed == .bandit_cutthroat;
    strap(leather, b, w, t, 1);
    if (crossed) strap(leather, b, w, t, -1);
}

fn strap(leather: Look, b: *const Body, w: f32, t: f32, s: f32) void {
    const path = [_]V{ v(-0.15 * s, 0.30 * t, 0.10 * w), v(-0.05 * s, 0.215 * t, 0.176 * w), v(0.06 * s, 0.115 * t, 0.178 * w), v(0.145 * s, 0.0, 0.135 * w) };
    const wide = v(0.026, 0.026 * s, 0);
    for (path[0 .. path.len - 1], path[1..], 0..) |a, c, i| {
        leather.fig.quad(b.chest.point(a.subtract(wide)), b.chest.point(a.add(wide)), b.chest.point(c.add(wide)), b.chest.point(c.subtract(wide)), tone(leather.color, leather.fig.map.worn(130 + i, 0.2)));
    }
}

fn legs(fig: Figure, p: Pose, b: *const Body) void {
    const w = bandit.physique(p.breed).width;
    const cloth = Look.of(fig, p, .clothes);
    const leather = Look.of(fig, p, .leather);
    for (b.legs, b.boots, 0..) |leg, boot, i| {
        const front = boot.z;
        model.limb(cloth.fig, &.{
            .{ .at = leg.root, .w = 0.100 * w, .h = 0.108 * w, .shade = 0.72 },
            .{ .at = leg.root.lerp(leg.joint, 0.55), .w = 0.086 * w, .h = 0.092 * w, .shade = 0.80 },
            .{ .at = leg.joint, .w = 0.066 * w, .h = 0.071 * w, .shade = 0.88 },
            .{ .at = leg.joint.lerp(leg.end, 0.45), .w = 0.062 * w, .h = 0.066 * w, .shade = 0.74 },
        }, front, 6, tone(cloth.color, 0.86), 200 + 40 * i, 0.10);
        const cuff = leg.joint.lerp(leg.end, 0.26);
        model.limb(leather.fig, &.{
            .{ .at = cuff, .w = 0.086 * w, .h = 0.090 * w, .shade = 0.8 },
            .{ .at = leg.joint.lerp(leg.end, 0.42), .w = 0.074 * w, .h = 0.079 * w, .shade = 1.05 },
            .{ .at = leg.joint.lerp(leg.end, 0.94), .w = 0.052, .h = 0.057, .shade = 0.92 },
        }, front, 6, leather.color, 290 + 40 * i, 0.10);
        const foot = model.framed(leather.fig, boot);
        model.loft(foot, &.{
            .{ .at = v(0, 0.060, -0.075), .w = 0.042, .h = 0.050, .shade = 0.8 },
            .{ .at = v(0, 0.066, -0.01), .w = 0.054, .h = 0.064, .shade = 0.95 },
            .{ .at = v(0, 0.044, 0.09), .w = 0.054, .h = 0.044, .shade = 1.02 },
            .{ .at = v(0, 0.026, 0.175), .w = 0.030, .h = 0.022, .shade = 0.9 },
        }, up, 6, tone(leather.color, 0.88), 380 + 40 * i, 0.06);
    }
}

fn arms(fig: Figure, p: Pose, b: *const Body) void {
    const w = bandit.physique(p.breed).width;
    const cloth = Look.of(fig, p, .clothes);
    const leather = Look.of(fig, p, .leather);
    for (b.arms, sides, 0..) |arm, s, i| {
        const out = b.chest.x.scale(s);
        const along = arm.end.subtract(arm.joint).normalize();
        model.limb(cloth.fig, &.{
            .{ .at = arm.root.subtract(out.scale(0.05)), .w = 0.080 * w, .h = 0.082 * w, .shade = 1.05 },
            .{ .at = arm.root.lerp(arm.joint, 0.42), .w = 0.070 * w, .h = 0.074 * w, .shade = 1.04 },
            .{ .at = arm.joint, .w = 0.052 * w, .h = 0.056 * w, .shade = 0.94 },
            .{ .at = arm.joint.lerp(arm.end, 0.4), .w = 0.050 * w, .h = 0.052 * w, .shade = 0.9 },
        }, b.chest.z, 6, tone(cloth.color, 1.06), 470 + 40 * i, 0.10);
        model.limb(leather.fig, &.{
            .{ .at = arm.joint.lerp(arm.end, 0.30), .w = 0.064 * w, .h = 0.066 * w, .shade = 0.9 },
            .{ .at = arm.joint.lerp(arm.end, 0.82), .w = 0.045, .h = 0.047, .shade = 1.06 },
            .{ .at = arm.end.subtract(along.scale(0.01)), .w = 0.050, .h = 0.054, .shade = 0.96 },
            .{ .at = arm.end.add(along.scale(0.052)), .w = 0.040, .h = 0.044, .shade = 0.86 },
        }, b.chest.z, 6, leather.color, 560 + 40 * i, 0.08);
    }
}

// A diamond section, sharp along y, that narrows into the point.
fn blade(steel: Look, frame: Frame, from: f32, length: f32, wide: f32, thick: f32, comptime rows: usize) void {
    var below: [4]V = undefined;
    for (0..rows) |j| {
        const t = number(j) / rows;
        const width = wide * lerp(1, 0.72, t);
        const z = lerp(from, length - 1.7 * wide, t * rows / @as(f32, @floatFromInt(rows - 1)));
        const section = [4]V{
            frame.point(v(0, width, z)),
            frame.point(v(thick, 0, z)),
            frame.point(v(0, -width, z)),
            frame.point(v(-thick, 0, z)),
        };
        if (j > 0) for (0..4) |i| {
            const k = (i + 1) % 4;
            steel.fig.quad(below[i], section[i], section[k], below[k], tone(steel.color, (if (i % 2 == 0) @as(f32, 1.10) else 0.86) * steel.fig.map.worn(700 + 5 * j + i, 0.10)));
        };
        below = section;
    }
    steel.fig.fan(frame.point(v(0, 0, length)), &below, tone(steel.color, 1.06));
}

fn greatsword(fig: Figure, p: Pose, tool: Frame) void {
    const steel = Look.of(fig, p, .steel);
    const leather = Look.of(fig, p, .leather);
    leather.fig.rod(tool.point(v(0, 0, -0.20)), tool.point(v(0, 0, 0.13)), 0.024, 0.027, leather.color);
    block(steel.fig, tool, v(0, 0, -0.225), v(0.034, 0.034, 0.032), tone(steel.color, 0.80));
    const guard = model.framed(steel.fig, tool);
    for (sides) |s| {
        const root = [4]V{ v(0.024, 0, 0.125), v(0.024, 0, 0.175), v(-0.024, 0, 0.175), v(-0.024, 0, 0.125) };
        const tip = [4]V{ v(0.014, 0.21 * s, 0.17), v(0.014, 0.21 * s, 0.205), v(-0.014, 0.21 * s, 0.205), v(-0.014, 0.21 * s, 0.17) };
        guard.join(&root, &tip, tone(steel.color, 0.84));
        guard.quad(tip[0], tip[1], tip[2], tip[3], tone(steel.color, 1.0));
    }
    blade(steel, tool, 0.165, bandit.greatsword_length, 0.064, 0.025, 4);
    // Two lugs above the grip leave a second guard on the flat of the blade.
    for (sides) |s| guard.tri(v(0, 0.055 * s, 0.27), v(0, 0.125 * s, 0.335), v(0, 0.052 * s, 0.37), tone(steel.color, 0.92));
}

fn knife(fig: Figure, p: Pose, tool: Frame) void {
    const steel = Look.of(fig, p, .steel);
    const leather = Look.of(fig, p, .leather);
    leather.fig.rod(tool.point(v(0, 0, -0.085)), tool.point(v(0, 0, 0.055)), 0.022, 0.019, leather.color);
    block(steel.fig, tool, v(0, 0, 0.066), v(0.017, 0.062, 0.013), tone(steel.color, 0.82));
    blade(steel, tool, 0.075, bandit.knife_length, 0.040, 0.012, 3);
}

const wood = wardrobe.Part.crossbowman_wood;

fn crossbow(fig: Figure, p: Pose, tool: Frame) void {
    const steel = Look.of(fig, p, .steel);
    const leather = Look.of(fig, p, .leather);
    const stock = fig.painted(wood);
    block(stock, tool, v(0, 0.012, 0.16), v(0.026, 0.030, 0.33), wood.pigment());
    block(stock, tool, v(0, -0.022, -0.17), v(0.024, 0.052, 0.085), tone(wood.pigment(), 0.88));
    const strung = lerp(bandit.string_rest, bandit.string_drawn, p.rig.draw);
    const flex = 0.05 * p.rig.draw;
    const prod = model.framed(steel.fig, tool);
    const nut = v(0, 0.048, strung);
    for (sides) |s| {
        const bow = [_]V{ v(0, 0.02, 0.44), v(0.17 * s, 0.022, 0.425 - 0.4 * flex), v(0.31 * s, 0.026, bandit.string_rest - flex) };
        const half = [_]f32{ 0.031, 0.026, 0.013 };
        for (0..2) |j| {
            const deep = v(0, 0, 0.018);
            const a = bow[j];
            const c = bow[j + 1];
            const root = [4]V{ a.add(up.scale(half[j])).subtract(deep), a.add(up.scale(half[j])).add(deep), a.subtract(up.scale(half[j])).add(deep), a.subtract(up.scale(half[j])).subtract(deep) };
            const tip = [4]V{ c.add(up.scale(half[j + 1])).subtract(deep), c.add(up.scale(half[j + 1])).add(deep), c.subtract(up.scale(half[j + 1])).add(deep), c.subtract(up.scale(half[j + 1])).subtract(deep) };
            prod.join(&root, &tip, tone(steel.color, if (j == 0) 0.92 else 1.04));
        }
        paper.rod(model.framed(leather.fig, tool), 3, bow[2], nut, 0.006, 0.006, tone(leather.color, 1.5));
    }
    const loaded = calc.ramp(p.rig.draw, 0.96, 1);
    const tail = v(0, 0.056, strung);
    const shaft = model.framed(stock, tool);
    const point = v(0, 0.056, lerp(strung, bandit.bow_nose + 0.03, loaded));
    paper.rod(shaft, 4, tail, tail.lerp(point, 0.86), 0.010 * loaded, 0.010 * loaded, tone(wood.pigment(), 1.25));
    prod.fan(point, &paper.section(4, tail.lerp(point, 0.84), v(1, 0, 0), up, 0.022 * loaded, 0.022 * loaded), tone(steel.color, 1.05));
}

fn quiver(fig: Figure, p: Pose, b: *const Body) void {
    const leather = Look.of(fig, p, .leather);
    const frame = b.pelvis.nested(.turned(v(0.215, -0.02, 0.03), 0, -0.35, -0.16));
    const case = model.framed(leather.fig, frame);
    const low = paper.ring(6, v(0, -0.27, 0), 0.050, 0.062);
    const high = paper.ring(6, v(0, 0.04, 0), 0.062, 0.076);
    case.fanReversed(v(0, -0.28, 0), &low, tone(leather.color, 0.7));
    wall(case, &low, &high, tone(leather.color, 1.08), 820, 0.2);
    case.fan(v(0, 0.0, 0), &high, tone(leather.color, 0.5));
    const shaft = model.framed(fig.painted(wood), frame);
    for (0..4) |i| {
        const at = v(0.026 * (number(i % 2) * 2 - 1), 0.02, 0.032 * (number(i / 2) * 2 - 1));
        const top = at.add(v(0, 0.10 + 0.02 * number(i % 3), 0));
        for (0..2) |k| {
            const wing = if (k == 0) v(0.020, 0, 0) else v(0, 0, 0.020);
            shaft.tri(at, top.add(wing), top.subtract(wing), tone(wood.pigment(), if (k == 0) 1.35 else 1.15));
        }
    }
}

const Hood = struct {
    const columns = 10;
    // Half the angle the face shows through.
    const gap: f32 = 0.92;
    const Row = struct { y: f32, rx: f32, rz: f32, z: f32 };

    fn rows(breed: Breed) [4]Row {
        return switch (breed) {
            .bandit_lord => .{
                .{ .y = -0.055, .rx = 0.155, .rz = 0.150, .z = -0.005 },
                .{ .y = 0.075, .rx = 0.158, .rz = 0.172, .z = 0.005 },
                .{ .y = 0.215, .rx = 0.150, .rz = 0.172, .z = 0.010 },
                .{ .y = 0.330, .rx = 0.100, .rz = 0.138, .z = -0.020 },
            },
            .bandit_cutthroat => .{
                .{ .y = -0.055, .rx = 0.150, .rz = 0.145, .z = 0 },
                .{ .y = 0.070, .rx = 0.158, .rz = 0.170, .z = 0.005 },
                .{ .y = 0.200, .rx = 0.152, .rz = 0.170, .z = 0.012 },
                .{ .y = 0.300, .rx = 0.098, .rz = 0.128, .z = -0.015 },
            },
            .bandit_crossbowman => .{
                .{ .y = -0.060, .rx = 0.190, .rz = 0.175, .z = 0 },
                .{ .y = 0.075, .rx = 0.180, .rz = 0.186, .z = 0.005 },
                .{ .y = 0.215, .rx = 0.168, .rz = 0.186, .z = 0.015 },
                .{ .y = 0.325, .rx = 0.108, .rz = 0.142, .z = -0.020 },
            },
        };
    }

    fn peak(breed: Breed) V {
        return switch (breed) {
            .bandit_lord => v(0, 0.440, -0.130),
            .bandit_cutthroat => v(0, 0.345, -0.070),
            .bandit_crossbowman => v(0, 0.395, -0.175),
        };
    }

    // Column 0 and the last one border the opening, on either side of the face.
    fn at(row: Row, i: usize) V {
        const a = lerp(gap, tau - gap, number(i) / (columns - 1));
        return v(row.rx * @sin(a), row.y, row.z + row.rz * @cos(a));
    }
};

fn head(fig: Figure, p: Pose, b: *const Body) void {
    const cloak = Look.of(fig, p, .cloak);
    const cloth = Look.of(fig, p, .clothes);
    const hood = model.framed(cloak.fig, b.head);
    const rows = Hood.rows(p.breed);
    const peak = Hood.peak(p.breed);
    var points: [4][Hood.columns]V = undefined;
    for (&points, rows, 0..) |*line, row, j| for (line, 0..) |*point, i| {
        const crease = 1 + 0.05 * (hood.map.noise(900 + 11 * j + i) - 0.5);
        const mid = Hood.at(row, i);
        point.* = v(mid.x * crease, mid.y, row.z + (mid.z - row.z) * crease);
    };
    for (0..3) |j| for (0..Hood.columns - 1) |i| {
        const shade = ([_]f32{ 0.86, 1.0, 1.10 })[j] * hood.map.worn(940 + 11 * j + i, 0.16);
        hood.quad(points[j][i], points[j + 1][i], points[j + 1][i + 1], points[j][i + 1], tone(cloak.color, shade));
    };
    const top = points[3];
    for (0..Hood.columns - 1) |i| hood.tri(top[i], peak, top[i + 1], tone(cloak.color, 1.16 * hood.map.worn(980 + i, 0.14)));
    const brow = v(0, rows[3].y + 0.004, rows[3].z + rows[3].rz + 0.030);
    hood.tri(top[0], brow, peak, tone(cloak.color, 1.20));
    hood.tri(peak, brow, top[Hood.columns - 1], tone(cloak.color, 1.12));
    // The deep hue of the cloth itself fills the hollow behind the face.
    const hollow = wardrobe.blendHex(tone(cloak.color, 0.30), 0x2a1838, 0.45);
    const back = v(0, 0.15, 0.03);
    const last = Hood.columns - 1;
    const rim = [_]V{ points[0][0], points[1][0], points[2][0], top[0], brow, top[last], points[2][last], points[1][last], points[0][last] };
    for (rim[0 .. rim.len - 1], rim[1..]) |a, c| hood.tri(back, a, c, hollow);
    const mask = model.framed(cloth.fig, b.head);
    const nose = v(0, 0.112, 0.176);
    const chin = v(0, -0.050, 0.142);
    for (sides) |s| {
        const jaw = v(0.108 * s, -0.045, 0.082);
        const cheek = v(0.118 * s, 0.095, 0.098);
        mask.quad(nose, cheek, jaw, chin, tone(cloth.color, if (s < 0) 1.12 else 0.96));
        mask.tri(cheek, nose, v(0, 0.118, 0.09), tone(cloth.color, 0.7));
    }
    eyes(fig, p, b);
    if (p.breed == .bandit_lord) circlet(fig, p, b, rows[2], rows[3]);
}

fn eyes(fig: Figure, p: Pose, b: *const Body) void {
    const power = p.rig.eyes;
    const hollow: u24 = 0x3a2140;
    const color = wardrobe.blendHex(hollow, p.lit, power);
    const lit = model.framed(if (power > 0.02) fig.banded(wardrobe.eye_glow_band) else fig.plain(), b.head);
    const heart = wardrobe.blendHex(color, 0xfff2cf, 0.55 * power);
    for (sides) |s| {
        const inner = v(0.018 * s, 0.140, 0.182);
        const outer = v(0.104 * s, 0.188, 0.142);
        const over = v(0.058 * s, 0.196, 0.172);
        const under = v(0.064 * s, 0.140, 0.170);
        const mid = inner.lerp(outer, 0.45).add(v(0, 0.004, 0.012));
        const edge = [_]V{ inner, over, outer, under };
        lit.fan(mid, &edge, color);
        const small = [_]V{ mid.lerp(inner, 0.45), mid.lerp(over, 0.45), mid.lerp(outer, 0.45), mid.lerp(under, 0.45) };
        lit.fan(mid.add(v(0, 0, 0.004)), &small, heart);
    }
}

fn circlet(fig: Figure, p: Pose, b: *const Body, low: Hood.Row, high: Hood.Row) void {
    const steel = Look.of(fig, p, .steel);
    const band = model.framed(steel.fig, b.head);
    const n = 10;
    var below: [n]V = undefined;
    var above: [n]V = undefined;
    for (&below, &above, 0..) |*under, *over, i| {
        const a = number(i) * tau / n;
        const wide = lerp(low.rx, high.rx, 0.22) + 0.016;
        const deep = lerp(low.rz, high.rz, 0.22) + 0.016;
        const rise = 0.020 * @cos(a);
        under.* = v(wide * @sin(a), 0.236 + rise, 0.008 + deep * @cos(a));
        over.* = v(0.95 * wide * @sin(a), 0.274 + rise, 0.004 + 0.95 * deep * @cos(a));
    }
    wall(band, &below, &above, steel.color, 1010, 0.14);
    for ([_]usize{ n - 1, 0, 1, 3, 7 }, 0..) |i, j| {
        const k = (i + 1) % n;
        const before = above[(i + n - 1) % n];
        const height: f32 = if (i == 0) 0.115 else 0.070;
        const tip = above[i].scale(1.02).add(v(0, height, 0));
        band.tri(above[i].lerp(before, 0.42), tip, above[i].lerp(above[k], 0.42), tone(steel.color, steel.fig.map.worn(1030 + j, 0.16)));
    }
}

fn pauldron(fig: Figure, p: Pose, b: *const Body) void {
    const steel = Look.of(fig, p, .steel);
    const leather = Look.of(fig, p, .leather);
    const build = bandit.physique(p.breed);
    const frame = b.chest.nested(.turned(v(build.shoulder + 0.045, build.torso + 0.025, 0), 0, 0, -0.42));
    const shells = [_]struct { y: f32, size: f32, top: f32 }{ .{ .y = -0.115, .size = 0.106, .top = -0.05 }, .{ .y = -0.065, .size = 0.116, .top = 0.00 }, .{ .y = -0.005, .size = 0.092, .top = 0.052 } };
    for (shells, 0..) |shell, j| {
        const look = if (j + 1 == shells.len) steel else leather;
        const plate = model.framed(look.fig, frame);
        const rim = paper.ring(7, v(0.01, shell.y, 0), shell.size, 1.12 * shell.size);
        const crown = paper.ring(7, v(0, lerp(shell.y, shell.top, 0.62), 0), 0.68 * shell.size, 0.76 * shell.size);
        wall(plate, &rim, &crown, tone(look.color, 0.70 + 0.08 * number(j)), 1050 + 9 * j, 0.18);
        plate.fan(v(0, shell.top, 0), &crown, tone(look.color, 0.84));
    }
}

const Cloak = struct {
    const columns = 10;
    const Points = [columns]V;

    fold: hero_motion.Folds,
    body: *const Body,
    breed: Breed,
    lay: f32,
    curl: f32,
    seed: usize,

    const Cut = struct { spread: f32, hem: f32, flare: f32, seam: f32, shoulder: f32 };

    fn cut(breed: Breed) Cut {
        return switch (breed) {
            .bandit_lord => .{ .spread = 1.95, .hem = 0.98, .flare = 0.23, .seam = 0.105, .shoulder = 0.262 },
            .bandit_cutthroat => .{ .spread = 1.80, .hem = 0.52, .flare = 0.24, .seam = 0.110, .shoulder = 0.255 },
            .bandit_crossbowman => .{ .spread = 2.25, .hem = 0.70, .flare = 0.27, .seam = 0.120, .shoulder = 0.300 },
        };
    }

    fn noise(c: Cloak, i: usize) f32 {
        return model.seededNoise(c.seed, 1100 + i);
    }

    fn drift(c: Cloak, length: f32, across: f32) V {
        const tuning = hero_motion.fold_tuning;
        const x = across * (hero_motion.fold_columns - 1);
        const j: usize = @min(hero_motion.fold_columns - 2, @as(usize, @intFromFloat(x)));
        const u = x - number(j);
        const upper = c.fold[0][j].lerp(c.fold[0][j + 1], u);
        const lower = c.fold[1][j].lerp(c.fold[1][j + 1], u);
        const at = if (length < tuning[0].length)
            upper.scale(length / tuning[0].length)
        else
            upper.lerp(lower, (length - tuning[0].length) / (tuning[1].length - tuning[0].length));
        return v(-at.x, at.y, at.z);
    }

    fn collar(c: Cloak) Points {
        const shape = cut(c.breed);
        const tall = bandit.physique(c.breed).torso;
        var out: Points = undefined;
        for (&out, 0..) |*point, i| {
            const a = shape.spread * (2 * number(i) / (columns - 1) - 1);
            point.* = c.body.chest.point(v(shape.seam * @sin(a), tall + 0.075, -shape.seam * @cos(a)));
        }
        return out;
    }

    fn yoke(c: Cloak, i: usize) V {
        const shape = cut(c.breed);
        const tall = bandit.physique(c.breed).torso;
        const a = shape.spread * (2 * number(i) / (columns - 1) - 1);
        const over = @abs(@sin(a));
        return c.body.chest.point(v(shape.shoulder * @sin(a), tall - 0.005 + 0.045 * over, -0.165 * @cos(a) - 0.01));
    }

    fn hang(c: Cloak, i: usize, length: f32) V {
        const shape = cut(c.breed);
        const across = number(i) / (columns - 1);
        const span = 2 * across - 1;
        const a = shape.spread * span * (1 - 0.22 * calc.ramp(length, 0, 0.35));
        const chest = &c.body.chest;
        const ease = lerp(lerp(0.55, 0.18, calc.ramp(length, 0, 0.6)), 1, @max(c.lay, c.curl));
        const down = up.negate().lerp(chest.y.negate(), ease).normalize();
        const out = chest.x.scale(@sin(a)).add(chest.z.scale(-@cos(a)));
        const pleat: f32 = if (i % 2 == 0) 0.075 else -0.045;
        const loose = 1 - @max(0.8 * c.lay, 0.9 * c.curl);
        const fold = c.drift(length, across).scale(loose);
        var at = c.yoke(i).add(down.scale(length)).add(out.scale(length * (shape.flare + pleat) * lerp(0.35, 1, loose))).add(fold);
        at = c.clear(at, 0.05 + 0.04 * number(i % 2));
        return c.landed(at, out, i);
    }

    // Cloth rides outside the hips and thighs it falls over.
    fn clear(c: Cloak, at: V, gap: f32) V {
        const pelvis = &c.body.pelvis;
        const away = at.subtract(pelvis.origin);
        const y = away.dotProduct(pelvis.y);
        if (y > 0.25 or y < -0.40) return at;
        const x = away.dotProduct(pelvis.x);
        const z = away.dotProduct(pelvis.z);
        const wide = 0.20 + gap;
        const deep = 0.155 + gap;
        const level = @sqrt((x * x) / (wide * wide) + (z * z) / (deep * deep));
        if (level >= 1) return at;
        const push = (1 - level) * calc.window(y, -0.40, -0.25, 0.10, 0.25);
        return at.subtract(pelvis.z.scale(push * deep));
    }

    fn landed(c: Cloak, at: V, out: V, i: usize) V {
        const floor = 0.018 + 0.016 * c.noise(40 + i);
        if (at.y >= floor) return at;
        const spill = floor - at.y;
        const flat = v(out.x, 0, out.z);
        return v(at.x, floor, at.z).add(flat.scale(@min(0.5, 0.6 * spill)));
    }
};

fn cloakOf(p: Pose, b: *const Body, seed: usize) Cloak {
    return .{ .fold = p.gait.folds(), .body = b, .breed = p.breed, .lay = p.rig.lay, .curl = p.curl, .seed = seed };
}

fn drape(fig: Figure, p: Pose, b: *const Body) void {
    const look = Look.of(fig, p, .cloak);
    const c = cloakOf(p, b, fig.map.seed + 7 * @as(usize, @intFromEnum(p.breed)));
    const shape = Cloak.cut(p.breed);
    const last = Cloak.columns - 1;
    const lengths = [_]f32{ 0.17, 0.42, 0.70 };
    var rows: [5]Cloak.Points = undefined;
    rows[0] = c.collar();
    for (&rows[1], 0..) |*at, i| at.* = c.yoke(i);
    for (rows[2..], lengths) |*row, share| for (row, 0..) |*at, i| {
        at.* = c.hang(i, share * shape.hem);
    };
    const shades = [_]f32{ 1.10, 1.06, 0.98, 0.90 };
    for (0..rows.len - 1) |j| for (0..last) |i| {
        const pleat: f32 = if (i % 2 == 0) 1.09 else 0.88;
        const color = tone(look.color, shades[j] * pleat * look.fig.map.worn(1200 + 11 * j + i, 0.20));
        const holed = j == 3 and (i == 2 or i == 6);
        patch(look.fig, rows[j][i], rows[j + 1][i], rows[j + 1][i + 1], rows[j][i + 1], color, holed);
    };
    var hem: Cloak.Points = undefined;
    for (&hem, 0..) |*at, i| at.* = c.hang(i, shape.hem * lerp(0.80, 0.98, c.noise(i)));
    const low = &rows[rows.len - 1];
    for (0..last) |i| {
        const pleat: f32 = if (i % 2 == 0) 1.02 else 0.80;
        const color = tone(look.color, pleat * look.fig.map.worn(1260 + i, 0.24));
        // Each strip narrows on its own, so rips open between them toward the hem.
        const rip = 0.10 + 0.34 * c.noise(20 + i);
        const left = hem[i].lerp(hem[i + 1], 0.5 * rip);
        const right = hem[i + 1].lerp(hem[i], 0.5 * rip);
        look.fig.quad(low[i], left, right, low[i + 1], color);
        const tongue = c.hang(i, shape.hem * lerp(0.98, 1.24, c.noise(30 + i))).lerp(c.hang(i + 1, shape.hem * lerp(0.98, 1.20, c.noise(50 + i))), lerp(0.2, 0.8, c.noise(60 + i)));
        look.fig.tri(left, tongue, right, tone(color, 0.86));
    }
    if (p.breed != .bandit_lord) return clasp(fig, p, b);
    // A torn half-cape over one shoulder keeps the lord's outline uneven.
    for (0..3) |i| {
        const a = c.yoke(i);
        const d = c.yoke(i + 1);
        const drop = c.hang(i, 0.34 + 0.12 * c.noise(70 + i));
        const next = c.hang(i + 1, 0.30 + 0.12 * c.noise(74 + i));
        const lifted = b.chest.y.scale(0.028);
        const out = a.lerp(d, 0.5).subtract(b.chest.origin);
        const off = v(out.x, 0, out.z).normalize().scale(0.035);
        look.fig.quad(a.add(lifted), drop.add(off), next.lerp(drop, 0.25).add(off), d.add(lifted), tone(look.color, 1.14 * look.fig.map.worn(1300 + i, 0.2)));
    }
    clasp(fig, p, b);
}

// A worn-through patch leaves a hole and keeps its four corners.
fn patch(fig: Figure, a: V, b: V, c: V, d: V, color: u24, holed: bool) void {
    if (!holed) return fig.quad(a, b, c, d, color);
    const mid = a.lerp(c, 0.5).lerp(b.lerp(d, 0.5), 0.5);
    const outer = [4]V{ a, b, c, d };
    var inner: [4]V = undefined;
    for (&inner, outer, [_]f32{ 0.40, 0.52, 0.34, 0.60 }) |*at, corner, reach| at.* = mid.lerp(corner, reach);
    for (0..4) |i| {
        const k = (i + 1) % 4;
        fig.quad(outer[i], outer[k], inner[k], inner[i], color);
    }
}

fn clasp(fig: Figure, p: Pose, b: *const Body) void {
    const steel = Look.of(fig, p, .steel);
    const leather = Look.of(fig, p, .leather);
    const tall = bandit.physique(p.breed).torso;
    const y = tall + 0.012;
    leather.fig.quad(b.chest.point(v(-0.15, y + 0.028, 0.115)), b.chest.point(v(-0.15, y - 0.014, 0.125)), b.chest.point(v(0.15, y - 0.014, 0.125)), b.chest.point(v(0.15, y + 0.028, 0.115)), leather.color);
    const pin = b.chest.at(b.chest.point(v(0, y + 0.004, 0.128)));
    steel.fig.fan(pin.point(v(0, 0, 0.030)), &paper.section(6, pin.origin, pin.x, pin.y, 0.036, 0.036), steel.color);
}

fn emit(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const root = Frame{ .x = v(1, 0, 0), .y = up, .z = v(0, 0, 1) };
    const fig = Figure{ .mesh = mesh, .map = .{ .frame = root, .seed = p.seed, .facet_contrast = 0.78 }, .flash = flash, .fitting = p.fitting };
    const b = p.body();
    legs(fig, p, &b);
    torso(fig, p, &b);
    arms(fig, p, &b);
    head(fig, p, &b);
    drape(fig, p, &b);
    switch (p.breed) {
        .bandit_lord => {
            greatsword(fig, p, b.tool[0]);
            pauldron(fig, p, &b);
        },
        .bandit_cutthroat => for (b.tool) |tool| knife(fig, p, tool),
        .bandit_crossbowman => {
            crossbow(fig, p, b.tool[0]);
            quiver(fig, p, &b);
        },
    }
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    emit(p, flash, mesh.start());
    const key = paper.Mesh.LayoutKey{ .shape = .{ .bandit = .{ .breed = p.breed, .lit = p.rig.eyes > 0.02 } }, .flash = flash, .fitting = p.fitting };
    if (!mesh.drapeCached(key)) {
        var still = p.still();
        still.rig.eyes = p.rig.eyes;
        emit(still, flash, paper.restLayout());
        mesh.cacheDrape(key);
    }
    const outer = p.outer();
    for (mesh.vertices.items) |*vertex| {
        const at = p.placed(vertex.p);
        vertex.p = outer.point(v(at.x, settled(at.y), at.z));
    }
}

// Keeps loose gear on the ground without folding what stands on it.
fn settled(y: f32) f32 {
    const give = 0.012;
    return if (y >= give) y else give * @exp((y - give) / give);
}
