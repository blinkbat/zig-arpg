const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const scenery = @import("scenery.zig");
const Part = @import("wardrobe.zig").Part;

const half_width: f32 = 0.62;
const half_depth: f32 = 0.13;
const top: f32 = 1.75;
const lintel: f32 = 1.6;
const post: f32 = 0.09;
const plinth_top: f32 = 0.16;
const worn: f32 = 0.014;
const backing: f32 = 0.06;
const disc_height: f32 = 0.9;
const disc_sides = 10;

pub const solid = scenery.Solid{ .half = half_width, .depth = half_depth, .height = top };
pub const extents = scenery.Extents{ .height = top + worn, .reach = 0.76 };

pub fn build(r: std.Random, sink: anytype) void {
    block(sink, r, v(0, plinth_top / 2 - 0.03, 0), v(half_width + 0.08, plinth_top / 2 + 0.03, half_depth + 0.07), 0.9);
    const middle = (plinth_top + lintel) / 2;
    for ([_]f32{ -1, 1 }) |side| block(sink, r, v(side * (half_width - post), middle, 0), v(post, lintel - middle, half_depth), 1);
    block(sink, r, v(0, (lintel + top) / 2, 0), v(half_width + 0.03, (top - lintel) / 2, half_depth + 0.02), 1.08);
    block(sink, r, v(0, middle, 0), v(half_width - post, lintel - middle, backing), 0.8);
    const turn = calc.between(r, 0, std.math.tau);
    for ([_]f32{ -1, 1 }) |side| disc(sink, side, turn);
}

fn block(sink: anytype, r: std.Random, center: V, half: V, tone: f32) void {
    var low: [4]V = undefined;
    var high: [4]V = undefined;
    for (&low, &high, [_][2]f32{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } }) |*a, *b, at| {
        a.* = center.add(v(at[0] * half.x, -half.y, at[1] * half.z));
        b.* = center.add(v(at[0] * half.x + chip(r), half.y + chip(r), at[1] * half.z + chip(r)));
    }
    for (0..4) |i| {
        const j = (i + 1) % 4;
        quad(sink, .ricochet_frame, .{ low[i], low[j], high[j], high[i] }, tone * calc.between(r, 0.9, 1.06));
    }
    quad(sink, .ricochet_frame, high, tone * calc.between(r, 1, 1.1));
}

fn chip(r: std.Random) f32 {
    return calc.between(r, -worn, worn);
}

fn disc(sink: anytype, side: f32, turn: f32) void {
    const foot = ring(side, turn, 0.52, backing);
    const lip = ring(side, turn, 0.49, half_depth);
    const well = ring(side, turn, 0.41, half_depth - 0.045);
    const center = v(0, disc_height, side * (half_depth - 0.045));
    for (0..disc_sides) |i| {
        const j = (i + 1) % disc_sides;
        quad(sink, .ricochet_plate, .{ foot[i], foot[j], lip[j], lip[i] }, 0.8);
        quad(sink, .ricochet_plate, .{ lip[i], lip[j], well[j], well[i] }, 0.9);
        sink.face(.ricochet_plate, center, well[i], well[j], Part.ricochet_plate.color());
    }
}

fn ring(side: f32, turn: f32, radius: f32, z: f32) [disc_sides]V {
    var points: [disc_sides]V = undefined;
    for (&points, 0..) |*point, i| {
        const angle = turn - side * std.math.tau * calc.number(i) / disc_sides;
        point.* = v(radius * @cos(angle), disc_height + radius * @sin(angle), side * z);
    }
    return points;
}

fn quad(sink: anytype, part: Part, corners: [4]V, tone: f32) void {
    const color = paper.tint(part.color(), tone);
    sink.face(part, corners[0], corners[1], corners[2], color);
    sink.face(part, corners[0], corners[2], corners[3], color);
}
