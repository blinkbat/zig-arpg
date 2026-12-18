const std = @import("std");
const rl = @import("raylib");
const world = @import("world.zig");
const masonry = @import("masonry.zig");
const wardrobe = @import("wardrobe.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;
const Part = wardrobe.Part;
const between = calc.between;
const lerp = rl.math.vector3Lerp;

pub const Piece = enum { shipwreck, plank, crate, barrel };

comptime {
    for (std.enums.values(world.Debris)) |d| if (!@hasField(Piece, @tagName(d))) @compileError("debris without a wreck piece: " ++ @tagName(d));
}

pub fn pieceOf(kind: world.Kind) ?Piece {
    return world.sameTag(Piece, kind.base());
}

pub fn size(p: Piece) @import("scenery.zig").Extents {
    return switch (p) {
        .shipwreck => .{ .height = 2.8, .reach = 3.5 },
        .plank => .{ .height = 0.21, .reach = 0.96 },
        .crate => .{ .height = 0.72, .reach = 0.57 },
        .barrel => .{ .height = 0.78, .reach = 0.39 },
    };
}

pub fn draft(kind: world.Kind) f32 {
    return switch (world.sameTag(world.Debris, kind.base()).?) {
        .plank => 0.077,
        .crate => 0.29,
        .barrel => 0.39,
    };
}

const hull_top: f32 = 0.85;

pub fn block(p: world.Placement) masonry.Block {
    const turn = masonry.Turn.of(p.yaw);
    const mid = turn.apply(0, -0.38 * p.scale);
    const bottom = masonry.floor_y + p.lift;
    return .{ .x = p.x + mid.x, .z = p.z + mid.y, .w = 0.79 * p.scale, .d = 1.72 * p.scale, .bottom = bottom, .top = bottom + hull_top * p.scale, .turn = turn };
}

pub const bow_blocks = 2;

pub fn bowBlocks(p: world.Placement) [bow_blocks]masonry.Block {
    const turn = masonry.Turn.of(p.yaw);
    const lean = @import("trunks.zig").Lean.degrees(p.lean, p.lean_dir);
    const foot = v(p.x, masonry.floor_y + p.lift, p.z);
    const bow = hull_spine[1..4];
    var result: [bow_blocks]masonry.Block = undefined;
    for (&result, bow[0..bow_blocks], bow[1..], [_]f32{ 0.54, 0.30 }) |*piece, from, to, width| {
        const a = foot.add(lean.afterTurn(turn, from.scale(p.scale)));
        const b = foot.add(lean.afterTurn(turn, to.scale(p.scale)));
        const delta = b.subtract(a);
        const mid = lerp(a, b, 0.5);
        piece.* = .{
            .x = mid.x,
            .z = mid.z,
            .w = width * p.scale,
            .d = 0.5 * calc.lengthXZ(delta) + 0.12 * p.scale,
            .bottom = foot.y,
            .top = @max(foot.y + hull_top * p.scale, a.y, b.y),
            .turn = if (calc.lengthXZ(delta) > 0.001) .of(masonry.Turn.yawFacing(delta.x, delta.z)) else turn,
        };
    }
    return result;
}

pub fn build(p: Piece, random: std.Random, sink: anytype) void {
    switch (p) {
        .shipwreck => hull(sink, random),
        .plank => plank(sink, random),
        .crate => crate(sink, random),
        .barrel => barrel(sink, random),
    }
}

fn quad(sink: anytype, part: Part, a: V, b: V, c: V, d: V, color: Color) void {
    sink.face(part, a, b, c, color);
    sink.face(part, a, c, d, color);
}

const Edge = struct { a: V, b: V, inset: V };

fn board(sink: anytype, part: Part, path: []const Edge, color: Color) void {
    const first = path[0];
    const last = path[path.len - 1];
    const cut = paper.tint(color, 1.21);
    const edge = paper.tint(color, 0.61);
    quad(sink, part, first.a, first.b, first.b.add(first.inset), first.a.add(first.inset), cut);
    quad(sink, part, last.b, last.a, last.a.add(last.inset), last.b.add(last.inset), cut);
    for (path[0 .. path.len - 1], path[1..]) |from, to| {
        const a = lerp(from.a, from.b, 0.12);
        const b = lerp(to.a, to.b, 0.12);
        quad(sink, part, from.a, to.a, b, a, cut);
        quad(sink, part, a, b, to.b, from.b, color);
        const fa = from.a.add(from.inset);
        const fb = from.b.add(from.inset);
        const ta = to.a.add(to.inset);
        const tb = to.b.add(to.inset);
        quad(sink, part, fa, fb, tb, ta, color);
        quad(sink, part, from.a, fa, ta, to.a, edge);
        quad(sink, part, from.b, to.b, tb, fb, edge);
    }
}

fn beam(sink: anytype, part: Part, a: V, b: V, half: V, thickness: f32, splinter: f32, color: Color) void {
    const along = b.subtract(a).normalize();
    const inset = rl.math.vector3CrossProduct(half, along).normalize().scale(thickness);
    const root = a.subtract(inset.scale(0.5));
    const tip = b.subtract(inset.scale(0.5));
    board(sink, part, &.{
        .{ .a = root.subtract(half), .b = root.add(half), .inset = inset },
        .{ .a = tip.subtract(half).subtract(along.scale(splinter)), .b = tip.add(half).add(along.scale(splinter)), .inset = inset },
    }, color);
}

const Station = struct { z: f32, width: f32, keel: f32, sheer: f32 };
const stations = [_]Station{
    .{ .z = -2.85, .width = 1.30, .keel = 0.19, .sheer = 1.85 },
    .{ .z = -2.07, .width = 1.55, .keel = 0.10, .sheer = 2.02 },
    .{ .z = -1.13, .width = 1.57, .keel = 0.06, .sheer = 2.16 },
    .{ .z = -0.15, .width = 1.47, .keel = 0.05, .sheer = 2.18 },
    .{ .z = 0.79, .width = 1.24, .keel = 0.12, .sheer = 2.20 },
    .{ .z = 1.62, .width = 0.93, .keel = 0.27, .sheer = 2.25 },
    .{ .z = 2.34, .width = 0.49, .keel = 0.53, .sheer = 2.15 },
    .{ .z = 2.82, .width = 0.04, .keel = 0.94, .sheer = 2.30 },
};
const stem: f32 = stations.len - 1;
const hull_spine = [_]V{ v(0, 0.12, -2.62), v(0, 0.10, 1.11), v(0, 0.39, 2.24), v(0, 0.91, 2.83), v(0, 1.61, 3.01), v(0.015, 2.44, 3.20) };
const timber: Part = .wreck_wood;
const scrap: Part = .debris_wood;

fn flank(at: Station, side: f32, rise: f32) V {
    const flare = rise * (1.67 - 0.67 * rise);
    return v(side * at.width * flare, at.keel + rise * (at.sheer - at.keel - side * at.width * 0.23), at.z + rise * (0.35 - at.width * 0.19));
}

fn shell(at: f32, side: f32, rise: f32) V {
    const i: usize = @min(@as(usize, @intFromFloat(at)), stations.len - 2);
    return lerp(flank(stations[i], side, rise), flank(stations[i + 1], side, rise), at - @as(f32, @floatFromInt(i)));
}

fn strake(sink: anytype, random: std.Random, side: f32, low: f32, high: f32, start: f32, end: f32) void {
    const inset = v(-side * 0.086, 0.023, 0);
    var edges: std.BoundedArray(Edge, stations.len + 2) = .{};
    const split = @min((end - start) * 0.19, 0.23);
    edges.appendAssumeCapacity(.{ .a = shell(start + split, side, high), .b = shell(start, side, low), .inset = inset });
    var at = @floor(start + split) + 1;
    while (at < end - split) : (at += 1) {
        edges.appendAssumeCapacity(.{ .a = shell(at, side, high), .b = shell(at, side, low), .inset = inset });
    }
    edges.appendAssumeCapacity(.{ .a = shell(end, side, high), .b = shell(end - split * 0.72, side, low), .inset = inset });
    board(sink, timber, edges.constSlice(), paper.tint(timber.color(), between(random, 0.60, 1.17)));
}

fn hull(sink: anytype, random: std.Random) void {
    const frame = paper.tint(timber.color(), 0.78);
    for ([_]f32{ -1, 1 }) |side| {
        for (1..stations.len - 1) |i| {
            const at = stations[i];
            const max_rise = if (side < 0) between(random, 0.89, 1.03) else between(random, 0.36, 0.67);
            const inset = v(-side * 0.145, 0.03, 0);
            const half = v(0, 0, between(random, 0.065, 0.097));
            var edges: [4]Edge = undefined;
            for ([_]f32{ 0.02, 0.27, 0.53, 1 }, &edges) |t, *edge| {
                const point = flank(at, side, t * max_rise).add(inset.scale(0.63));
                edge.* = .{ .a = point.subtract(half), .b = point.add(half), .inset = inset };
            }
            edges[3].b.y -= between(random, 0.04, 0.15);
            board(sink, timber, &edges, paper.tint(frame, between(random, 0.77, 1.30)));
        }
    }

    strake(sink, random, -1, 0.025, 0.17, 0.52, stem - 0.3);
    strake(sink, random, -1, 0.19, 0.34, 0.22, stem);
    strake(sink, random, -1, 0.36, 0.50, 1.45, stem);
    strake(sink, random, -1, 0.54, 0.66, 0.11, 2.48);
    strake(sink, random, -1, 0.56, 0.72, 3.12, stem);
    strake(sink, random, -1, 0.76, 0.86, 1.05, 4.56);
    strake(sink, random, -1, 0.91, 1.01, 0.08, stem);
    strake(sink, random, 1, 0.025, 0.17, 0.73, stem - 0.18);
    strake(sink, random, 1, 0.19, 0.33, 1.41, stem);
    strake(sink, random, 1, 0.35, 0.47, 0.34, 2.72);
    strake(sink, random, 1, 0.36, 0.50, 4.13, stem);
    strake(sink, random, 1, 0.52, 0.68, 5.35, stem);
    strake(sink, random, 1, 0.73, 0.87, 6.25, stem);

    var keel: [hull_spine.len]Edge = undefined;
    for (hull_spine, &keel) |p, *edge| {
        edge.* = .{ .a = p.add(v(-0.105, 0, 0)), .b = p.add(v(0.105, 0, 0)), .inset = v(0, -0.13, -0.12) };
    }
    keel[keel.len - 1].a.y -= 0.11;
    board(sink, timber, &keel, paper.tint(frame, 1.28));

    for ([_]f32{ -0.52, -0.29, -0.08, 0.17, 0.39, 0.62 }) |x| {
        const y = between(random, 0.19, 0.29);
        beam(sink, timber, v(x, y, between(random, -2.51, -1.2)), v(x + between(random, -0.17, 0.18), y + 0.12, between(random, 0.2, 1.73)), v(0.098, 0, 0), 0.08, 0.12, paper.tint(frame, between(random, 0.84, 1.28)));
    }
    beam(sink, timber, v(-1.34, 1.54, -1.77), v(0.88, 0.32, -0.87), v(0, 0, 0.115), 0.12, 0.15, frame);
    beam(sink, timber, v(-0.74, 0.64, 1.84), v(0.78, 0.28, 0.47), v(0, 0, 0.14), 0.10, -0.19, paper.tint(frame, 1.27));
    beam(sink, timber, v(-0.74, 0.13, -0.73), v(0.88, 0.79, 0.70), v(0, 0, 0.17), 0.11, 0.21, paper.tint(frame, 1.06));
}

fn plank(sink: anytype, random: std.Random) void {
    const reach = between(random, 0.53, 0.84);
    const half = between(random, 0.09, 0.16);
    const inset = v(0, -0.10, 0);
    board(sink, scrap, &.{
        .{ .a = v(-half * 0.62, 0.135, -reach), .b = v(half, 0.11, -reach + 0.17), .inset = inset },
        .{ .a = v(-half, 0.13, -reach * 0.09), .b = v(half, 0.115, -reach * 0.09), .inset = inset },
        .{ .a = v(-half * 0.91, 0.16, reach - 0.15), .b = v(half * 0.74, 0.15, reach), .inset = inset },
    }, paper.tint(scrap.color(), between(random, 0.80, 1.16)));
}

fn crate(sink: anytype, random: std.Random) void {
    const w = between(random, 0.29, 0.38);
    const d = between(random, 0.27, 0.35);
    const h = between(random, 0.43, 0.65);
    const turn = random.uintLessThan(usize, 4);
    const frame = paper.tint(scrap.color(), 0.81);
    for (0..4) |side| {
        const face = masonry.Turn.of(@as(f32, @floatFromInt(side)) * 90);
        const width = if (side % 2 == 0) w else d;
        const depth = if (side % 2 == 0) d else w;
        const left = face.apply(-width + 0.02, depth);
        const right = face.apply(width - 0.02, depth);
        const post = face.apply(-width, depth);
        for (0..3) |i| {
            const y = h / 3 * (@as(f32, @floatFromInt(i)) + 0.5);
            const end: f32 = if (side == turn and i == 2) 0.48 else 1;
            const tip = lerp(v(left.x, y, left.y), v(right.x, y, right.y), end);
            beam(sink, scrap, v(left.x, y, left.y), tip, v(0, h / 6 - 0.008, 0), 0.046, if (end < 1) 0.058 else 0, paper.tint(scrap.color(), between(random, 0.74, 1.10)));
        }
        beam(sink, scrap, v(post.x, 0.012, post.y), v(post.x, h + 0.019, post.y), v(0.036, 0, 0), 0.073, 0, frame);
    }
    for ([_]f32{ -1, 1 }) |side| {
        const x = side * w * 0.49;
        beam(sink, scrap, v(x, 0.034, -d), v(x, 0.034, d), v(w * 0.47, 0, 0), 0.056, 0, frame);
    }
    beam(sink, scrap, v(-w, 0.07, d + 0.032), v(w, h - 0.045, d + 0.032), v(0, 0.042, 0), 0.045, 0, paper.tint(frame, 1.17));
}

fn barrel(sink: anytype, random: std.Random) void {
    const radius = between(random, 0.28, 0.36);
    const height = between(random, 0.58, 0.76);
    const n = 10;
    const stave_gap = 0.024;
    const recess = v(0, 0.043, 0);
    const base = paper.ringFrom(n, v(0, 0.015, 0), radius * 0.81, radius * 0.81, 0);
    const top = paper.ringFrom(n, v(0, height, 0), radius * 0.81, radius * 0.81, 0);
    const middle = paper.ringFrom(n, v(0, height * 0.50, 0), radius, radius, 0);
    const hoop = paper.tint(scrap.color(), 0.41);
    const lid = v(0, height, 0).subtract(recess);
    for (0..n) |i| {
        const j = (i + 1) % n;
        const tone = paper.tint(scrap.color(), between(random, 0.72, 1.12));
        const a = lerp(base[i], base[j], stave_gap);
        const b = lerp(base[j], base[i], stave_gap);
        const c = lerp(middle[i], middle[j], stave_gap);
        const d = lerp(middle[j], middle[i], stave_gap);
        const e = lerp(top[i], top[j], stave_gap);
        const f = lerp(top[j], top[i], stave_gap);
        const inset = v(-middle[i].x - middle[j].x, 0, -middle[i].z - middle[j].z).normalize().scale(0.036);
        board(sink, scrap, &.{ .{ .a = a, .b = b, .inset = inset }, .{ .a = c, .b = d, .inset = inset }, .{ .a = e, .b = f, .inset = inset } }, tone);
        sink.face(scrap, lid, e.add(inset).subtract(recess), f.add(inset).subtract(recess), paper.tint(tone, 0.83));
        sink.face(scrap, v(0, a.y, 0), b, a, tone);
        for ([_][4]V{ .{ base[i], base[j], middle[i], middle[j] }, .{ top[i], top[j], middle[i], middle[j] } }) |stave| {
            const rim = inset.scale(-0.54);
            quad(sink, scrap, lerp(stave[0], stave[2], 0.36).add(rim), lerp(stave[1], stave[3], 0.36).add(rim), lerp(stave[1], stave[3], 0.52).add(rim), lerp(stave[0], stave[2], 0.52).add(rim), hoop);
        }
    }
}
