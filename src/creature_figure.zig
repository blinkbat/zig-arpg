const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const melee = @import("melee.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");

const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const cross = rl.math.vector3CrossProduct;
const normalize = rl.math.vector3Normalize;
const tau = std.math.tau;
const scatter = calc.scatter;

pub const frameOf = melee.groundFrame;

pub fn step(phase: f32, cycle: f32) struct { ahead: f32, lift: f32 } {
    const t = @mod(phase / tau, 1);
    const swing = calc.ramp(t, 0.5, 1);
    const arch = calc.parabola(swing);
    return .{
        .ahead = cycle * (0.25 - t + calc.ease(swing, 0, 1)),
        .lift = arch * arch,
    };
}

pub fn blendRig(a: anytype, b: @TypeOf(a), t: f32) @TypeOf(a) {
    const T = @TypeOf(a);
    if (T == f32) return lerp(a, b, t);
    if (T == V) return a.lerp(b, t);
    var out: T = undefined;
    switch (@typeInfo(T)) {
        .array => for (&out, a, b) |*o, x, y| {
            o.* = blendRig(x, y, t);
        },
        .@"struct" => |info| inline for (info.fields) |field| {
            @field(out, field.name) = blendRig(@field(a, field.name), @field(b, field.name), t);
        },
        else => @compileError("unsupported rig field " ++ @typeName(T)),
    }
    return out;
}

pub const Map = struct {
    uv_scale: f32 = 1,
    frame: paper.Frame,
    seed: usize = 0,
    wear: f32 = 1,
    facet_contrast: f32 = 1,
    pub const rod_sides = 5;

    pub fn point(m: Map, a: V) V {
        return m.frame.point(a);
    }

    pub fn uv(m: Map, band: wardrobe.Band, at: V) rl.Vector2 {
        return paper.glowUv(band, at.scale(m.uv_scale), wardrobe.own_glow);
    }

    pub fn noise(m: Map, i: usize) f32 {
        return seededNoise(m.seed, i);
    }

    pub fn grain(m: Map, i: usize) f32 {
        return lerp(0.5, m.noise(i), m.facet_contrast);
    }

    pub fn worn(m: Map, i: usize, amount: f32) f32 {
        return seededWear(m.seed, i, amount * m.wear);
    }
};
pub const Figure = paper.Figure(Map);

pub fn seededNoise(seed: usize, i: usize) f32 {
    return scatter(i + 131 * seed);
}

pub fn seededWear(seed: usize, i: usize, amount: f32) f32 {
    return 1 + amount * (seededNoise(seed, i) - 0.5);
}

pub fn framed(p: Figure, frame: paper.Frame) Figure {
    var q = p;
    q.map.frame = p.map.frame.nested(frame);
    return q;
}

pub const Slice = struct {
    at: V,
    w: f32,
    h: f32,
    shade: f32 = 1,

    pub fn round(at: V, radius: f32) Slice {
        return .{ .at = at, .w = radius, .h = radius };
    }
};

// The base stays open.
pub fn spike(p: Figure, root: V, tip: V, width: f32, depth: f32, color: u24) [3]V {
    const axes = paper.basis(normalize(tip.subtract(root)), v(0, 1, 0), 0.93);
    const rim = paper.section(3, root, axes.x, axes.y, width, depth);
    p.fan(tip, &rim, color);
    return rim;
}

pub fn loft(p: Figure, slices: []const Slice, up: V, comptime sides: usize, color: u24, salt: usize, rough: f32) void {
    _ = loftRings(p, slices, up, sides, color, salt, rough, false, null);
}

pub fn limb(p: Figure, slices: []const Slice, up: V, comptime sides: usize, color: u24, salt: usize, rough: f32) void {
    _ = loftRings(p, slices, up, sides, color, salt, rough, true, null);
}

pub fn limbFrom(p: Figure, socket: anytype, slices: []const Slice, up: V, color: u24, salt: usize, rough: f32) [socket.len]V {
    return loftRings(p, slices, up, socket.len, color, salt, rough, true, socket);
}

fn loftRings(p: Figure, slices: []const Slice, up: V, comptime sides: usize, color: u24, salt: usize, rough: f32, comptime follow: bool, socket: ?*const [sides]V) [sides]V {
    var previous: [sides]V = undefined;
    var tangent: V = undefined;
    var axis = up;
    for (slices, 0..) |slice, j| {
        const ahead = slices[@min(j + 1, slices.len - 1)].at;
        const behind = slices[j -| 1].at;
        const z = normalize(ahead.subtract(behind));
        if (follow and j > 0) {
            const turn = tangent.add(z);
            axis = axis.subtract(turn.scale(axis.dotProduct(z) / @max(0.0001, 1 + tangent.dotProduct(z))));
        }
        const y = paper.orthogonal(axis, z);
        if (follow) {
            tangent = z;
            axis = y;
        }
        if (j == 0) if (socket) |edge| {
            previous = edge.*;
            continue;
        };
        const x = cross(y, z);
        var ring = paper.section(sides, slice.at, x, y, slice.w, slice.h);
        for (&ring, 0..) |*at, i| at.* = slice.at.lerp(at.*, p.map.worn(salt + 13 * j + i, rough));
        if (j == 0) p.fan(slice.at, &ring, paper.tintHex(color, 0.5)) else for (0..sides) |i| {
            const k = (i + 1) % sides;
            const tint = lerp(1, slice.shade, 0.5 + 0.5 * p.map.facet_contrast);
            p.quad(previous[i], previous[k], ring[k], ring[i], paper.tintHex(color, tint * p.map.worn(salt + 29 * j + 3 * i, 0.30 * p.map.facet_contrast)));
        }
        if (j + 1 == slices.len and socket == null) p.fan(slice.at, &ring, paper.tintHex(color, 0.5));
        previous = ring;
    }
    return previous;
}

pub const Blob = struct { center: V = v(0, 0, 0), radii: V, salt: usize, rough: f32 = 0.2, contrast: f32 = 0.2 };

pub fn blob(p: Figure, b: Blob, color: u24) void {
    const sides = 9;
    const rows = [_]struct { y: f32, r: f32 }{ .{ .y = -0.74, .r = 0.64 }, .{ .y = -0.22, .r = 0.98 }, .{ .y = 0.36, .r = 0.94 }, .{ .y = 0.82, .r = 0.55 } };
    var points: [rows.len][sides]V = undefined;
    for (&points, rows, 0..) |*row, shape, j| for (row, 0..) |*at, i| {
        const angle = (@as(f32, @floatFromInt(i)) + 0.5 * @as(f32, @floatFromInt(j % 2))) * tau / sides;
        const reach = shape.r * p.map.worn(b.salt + 13 * j + i, b.rough);
        at.* = b.center.add(v(@cos(angle) * b.radii.x * reach, shape.y * b.radii.y, @sin(angle) * b.radii.z * reach));
    };
    const bottom = b.center.subtract(v(0, b.radii.y, 0));
    const top = b.center.add(v(0, b.radii.y, 0));
    for (0..sides) |i| {
        const k = (i + 1) % sides;
        p.tri(bottom, points[0][i], points[0][k], paper.tintHex(color, 0.86 - b.contrast * (0.3 + p.map.grain(b.salt + i))));
        p.tri(top, points[rows.len - 1][k], points[rows.len - 1][i], paper.tintHex(color, 1.08 - b.contrast * p.map.grain(b.salt + 3 * i)));
        for (0..rows.len - 1) |j| {
            const height = 0.06 * @as(f32, @floatFromInt(rows.len - 2 - j));
            p.quad(points[j][i], points[j + 1][i], points[j + 1][k], points[j][k], paper.tintHex(color, 1.04 - height - b.contrast * p.map.grain(b.salt + 7 * i + 31 * j)));
        }
    }
}
