const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const calc = @import("calc.zig");
const camp = @import("camp.zig");
const gen = @import("generation.zig");
const paper = @import("paper.zig");
const wagon = @import("wagon.zig");
const Figure = @import("creature_figure.zig").Figure;
const Part = @import("wardrobe.zig").Part;
const sides = [_]f32{ -1, 1 };

const timber = Part.broken_wagon_timber;
const boards = Part.broken_wagon_boards;
const iron = Part.broken_wagon_iron;
const canvas = Part.broken_wagon_canvas;
const wheel_parts = wagon.WheelParts{ .wood = .broken_wagon_wheels, .iron = iron, .hub = iron };

const bed_x: f32 = 0.5;
const bed_z: f32 = 0.8;
const floor_y: f32 = 0.18;
const wall: f32 = 0.34;
// One wheel still stands and the far edge of the bed lies on the ground. Heights are above the axle.
const tilt: f32 = 0.52;
const axle_height: f32 = 0.17;

pub fn build(p: Figure, r: gen.BrokenWagon) void {
    const bed = camp.turned(p, v(0, axle_height, 0), 0, 0, tilt);
    chassis(bed);
    planks(bed, r);
    walls(bed, r);
    hoops(bed, r);
    wagon.wheel(camp.turned(bed, v(wagon.wheel_x, 0, wagon.axle_z), 0, 0.3, 0), wheel_parts, 1, 8, 1);
    lostWheel(p, r);
    shafts(p, bed);
    if (r.load == .spilled) spill(p);
}

fn chassis(bed: Figure) void {
    const wood = camp.ink(bed, timber);
    const z = wagon.axle_z;
    wood.tube(5, v(-0.28, 0, z), v(wagon.wheel_x, 0, z), 0.045, 0.042, 0.8);
    for (0..3) |i| {
        const y = 0.02 * (calc.number(i) - 1);
        wood.spike(3, v(-0.27, y, z + 0.02 * (calc.number(i) - 1)), v(-0.36 - 0.04 * bed.map.noise(300 + i), 1.8 * y, z + 0.035 * (calc.number(i) - 1)), 0.022, 1.25);
    }
    for (sides) |s| wood.tube(4, v(0.32 * s, 0.1, -bed_z + 0.02), v(0.32 * s, 0.1, bed_z - 0.02), 0.045, 0.045, 0.78);
    for ([_]f32{ -0.62, 0, 0.62 }) |at| wood.tube(4, v(-bed_x, 0.145, at), v(bed_x, 0.145, at), 0.03, 0.03, 0.72);
}

fn planks(bed: Figure, r: gen.BrokenWagon) void {
    const wood = camp.ink(bed, timber);
    const count = 5;
    const wide = 2 * bed_x / @as(f32, count);
    for (0..count) |i| {
        const x = -bed_x + wide * (calc.number(i) + 0.5);
        const shade = bed.map.worn(20 + i, 0.26);
        const broken = switch (r.boards) {
            .most => i == 2,
            .some => i == 1 or i == 3,
            .few => i != 0 and i != 4,
        };
        if (!broken) {
            camp.box(wood, v(x, floor_y, 0), v(0.46 * wide, 0.018, bed_z), shade, 30 + 6 * i);
            continue;
        }
        const back = 0.24 + 0.4 * bed.map.noise(60 + i);
        const fore = 0.16 + 0.3 * bed.map.noise(70 + i);
        plank(wood, v(x, floor_y, -bed_z), v(x, floor_y, -bed_z + 2 * bed_z * back), 0.46 * wide, 0.018, shade, 80 + 4 * i);
        plank(wood, v(x, floor_y, bed_z), v(x, floor_y, bed_z - 2 * bed_z * fore), 0.46 * wide, 0.018, shade, 82 + 4 * i);
    }
}

// The far end is snapped into two splinters.
fn plank(wood: camp.Ink(Figure), root: V, end: V, half: f32, thick: f32, shade: f32, salt: usize) void {
    const along = end.subtract(root).normalize();
    const side = calc.leftXZ(along).scale(half);
    const up = v(0, thick, 0);
    const near = [2]V{ root.add(side), root.subtract(side) };
    const far = [2]V{ end.add(side), end.subtract(side) };
    const split = root.lerp(end, 0.86);
    for (sides) |s| {
        const y = up.scale(s);
        wood.quad(near[0].add(y), near[1].add(y), far[1].add(y).lerp(split.add(y), 0.4), far[0].add(y).lerp(split.add(y), 0.4), if (s > 0) shade else 0.7 * shade);
        for (far, 0..) |at, k| {
            const base = at.lerp(split, 0.4).add(y);
            wood.tri(base, split.add(y), at.lerp(split, 0.2).add(along.scale(0.05 + 0.12 * wood.p.map.noise(salt + k))).add(y), if (s > 0) 1.2 * shade else 0.7 * shade);
        }
    }
    for (near, far) |a, b| {
        const to = b.lerp(split, 0.4);
        wood.quad(a.add(up), a.subtract(up), to.subtract(up), to.add(up), 0.8 * shade);
    }
}

fn walls(bed: Figure, r: gen.BrokenWagon) void {
    const wood = camp.ink(bed, timber);
    const paint = camp.ink(bed, boards);
    const rows = 3;
    const tall = wall / @as(f32, rows);
    for (sides, 0..) |s, side| {
        for (0..rows) |i| {
            const low = floor_y + 0.02 + tall * calc.number(i);
            const high = low + tall - 0.018;
            const salt = 110 + 10 * side + i;
            const kept: f32 = if (i == 0) 1 else switch (r.boards) {
                .most => if (s < 0 and i == 2) 0.55 else 1,
                .some => if (i == 2) (if (s < 0) 0 else 0.6) else if (s < 0) 0.5 else 1,
                .few => if (i == 2) 0 else if (s < 0) 0 else 0.45,
            };
            if (kept == 0) continue;
            const x = s * (bed_x + 0.03 + 0.02 * calc.number(i));
            const end = -bed_z + 2 * bed_z * kept;
            const droop: f32 = if (kept < 1) -0.03 else 0;
            const shade = bed.map.worn(salt, 0.24);
            for ([_]f32{ 0, -0.03 }) |in| {
                const at = x + s * in;
                paint.quad(v(at, low, -bed_z), v(at, high, -bed_z), v(at, high + droop, end), v(at, low + droop, end), if (in == 0) shade else 0.76 * shade);
                if (kept < 1) paint.tri(v(at, high + droop, end), v(at, low + droop, end), v(at, low + 0.3 * tall + droop, end + 0.07 + 0.09 * bed.map.noise(salt + 40)), 1.16 * shade);
            }
            paint.quad(v(x, high, -bed_z), v(x - 0.03 * s, high, -bed_z), v(x - 0.03 * s, high + droop, end), v(x, high + droop, end), 1.2 * shade);
        }
        for ([_]f32{ -bed_z + 0.05, 0.02, bed_z - 0.05 }, 0..) |z, i| {
            const top = floor_y + wall + (if (i == 1 and s < 0) @as(f32, -0.14) else 0.03);
            wood.tube(4, v(s * (bed_x + 0.04), 0.13, z), v(s * (bed_x + 0.08), top, z), 0.03, 0.028, 0.86 * bed.map.worn(150 + 3 * side + i, 0.2));
            wood.spike(4, v(s * (bed_x + 0.08), top, z), v(s * (bed_x + 0.08), top + 0.03, z), 0.028, 1.14);
        }
    }
    for (sides, 0..) |s, i| {
        const count: usize = if (r.boards == .few or s > 0) 1 else 2;
        for (0..count) |k| camp.box(paint, v(0, floor_y + 0.07 + 0.115 * calc.number(k), s * bed_z), v(bed_x + 0.02, 0.05, 0.018), bed.map.worn(170 + 2 * i + k, 0.22), 180 + 12 * i + 6 * k);
    }
}

const hoop_z = [_]f32{ -0.72, -0.08, 0.56 };
const arc_points = 7;

fn hoop(z: f32, i: usize) V {
    const a = std.math.pi * calc.number(i) / (arc_points - 1);
    return v((bed_x + 0.09) * @cos(a) * (1 + 0.12 * @sin(a)), floor_y + 0.24 + 0.86 * std.math.pow(f32, @max(0, @sin(a)), 0.8), z);
}

fn hoops(bed: Figure, r: gen.BrokenWagon) void {
    if (r.canopy == .bare) return;
    const wood = camp.ink(bed, timber);
    for (hoop_z, [_]usize{ arc_points - 1, 3, 4 }, 0..) |z, spans, k| {
        for (0..spans) |i| wood.tube(3, hoop(z, i), hoop(z, i + 1), 0.026, 0.026, 0.9);
        if (spans + 1 < arc_points) wood.spike(3, hoop(z, spans), hoop(z, spans + 1).lerp(hoop(z, spans), 0.55), 0.024, 1.2);
        if (spans == 3) wood.spike(3, hoop(z, arc_points - 1), hoop(z, arc_points - 2), 0.026, bed.map.worn(200 + k, 0.2));
    }
    if (r.canopy != .tattered) return;
    const cloth = camp.ink(bed, canvas);
    for (0..arc_points - 2) |i| {
        const out = 1.03;
        const a = lifted(hoop(hoop_z[0], i), out);
        const b = lifted(hoop(hoop_z[0], i + 1), out);
        const shade = bed.map.worn(210 + i, 0.18);
        const long: f32 = if (i < 3) 1.02 else 0.25 + 0.3 * bed.map.noise(220 + i);
        const sag = v(0, if (i < 3) -0.03 else -0.09, 0);
        const c = lifted(hoop(hoop_z[1], i + 1), out).lerp(b, 1 - long).add(sag);
        const d = lifted(hoop(hoop_z[1], i), out).lerp(a, 1 - long).add(sag);
        cloth.quad(a, b, c, d, shade);
        cloth.tri(d, c, d.lerp(c, 0.3 + 0.4 * bed.map.noise(230 + i)).add(v(0, -0.07, 0.07 + 0.16 * bed.map.noise(240 + i))), 0.92 * shade);
        cloth.tri(a, b, a.lerp(b, 0.5).add(v(0, -0.03, -0.05 - 0.07 * bed.map.noise(250 + i))), 0.86 * shade);
    }
}

fn lifted(at: V, by: f32) V {
    return v(at.x * by, floor_y + 0.24 + (at.y - floor_y - 0.24) * by, at.z);
}

fn lostWheel(p: Figure, r: gen.BrokenWagon) void {
    const flat = std.math.pi / 2.0;
    switch (r.wheel) {
        .leaning => wagon.wheel(camp.turned(p, v(-0.86, 0.46, 0.34), 0.12, 0, -0.62), wheel_parts, -1, 8, 3),
        .lying => wagon.wheel(camp.turned(p, v(-1.06, 0.06, 0.42), 0.4, 0, flat - 0.06), wheel_parts, 1, 8, 3),
        .gone => {},
    }
}

fn shafts(p: Figure, bed: Figure) void {
    const wood = camp.ink(p, timber);
    const root = [2]V{ local(p, bed, v(-0.36, 0.1, bed_z - 0.1)), local(p, bed, v(0.36, 0.1, bed_z - 0.1)) };
    const snapped = root[0].add(v(-0.02, 0.0, 0.34));
    wood.tube(4, root[0], snapped, 0.042, 0.04, 0.95);
    wood.spike(4, snapped, snapped.add(v(0.02, 0.03, 0.13)), 0.036, 1.25);
    const bend = v(root[1].x - 0.04, 0.19, 1.16);
    const tip = v(root[1].x - 0.1, 0.03, 1.72);
    wood.tube(4, root[1], bend, 0.044, 0.04, 1);
    wood.rod(4, bend, tip, 0.04, 0.03, 1.04);
    const stray = [2]V{ v(-0.42, 0.035, 1.22), v(0.06, 0.035, 1.6) };
    wood.rod(4, stray[0], stray[1], 0.036, 0.03, 0.94);
    camp.ink(p, iron).tube(5, tip.lerp(bend, 0.16), tip.lerp(bend, 0.26), 0.046, 0.047, 1);
}

fn local(p: Figure, bed: Figure, at: V) V {
    const d = bed.map.frame.point(at).subtract(p.map.frame.origin);
    const f = p.map.frame;
    return v(d.dotProduct(f.x), d.dotProduct(f.y), d.dotProduct(f.z));
}

fn spill(p: Figure) void {
    const sack = camp.turned(p, v(-0.78, 0.0, -0.42), 0.8, 0, 0);
    camp.sack(sack, .{}, canvas, timber, 0.86);
    const keg = camp.turned(p, v(-0.62, 0.16, 0.98), 0.9, std.math.pi / 2.0, 0);
    const k = camp.turned(keg, v(0, -0.2, 0), 0, 0, 0);
    camp.spun(k, 7, &.{
        .{ .y = 0.02, .r = 0.1, .part = timber, .shade = 0.7 },
        .{ .y = 0, .r = 0.13, .part = timber },
        .{ .y = 0.12, .r = 0.16, .part = timber },
        .{ .y = 0.17, .r = 0.165, .part = iron },
        .{ .y = 0.27, .r = 0.16, .part = timber },
        .{ .y = 0.39, .r = 0.13, .part = timber },
        .{ .y = 0.37, .r = 0.1, .part = timber, .shade = 0.7 },
    }, 260, 0.02);
}
