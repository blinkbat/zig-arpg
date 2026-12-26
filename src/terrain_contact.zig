const std = @import("std");
const Vector3 = @import("raylib").Vector3;
const Point = @Vector(2, f32);

pub fn pushFrom(x: *f32, z: *f32, cx: f32, cz: f32, radius: f32) bool {
    const dx = x.* - cx;
    const dz = z.* - cz;
    const square = dx * dx + dz * dz;
    if (square >= radius * radius) return false;
    if (square == 0) {
        z.* = cz + radius;
        return true;
    }
    const k = radius / @sqrt(square);
    x.* = cx + dx * k;
    z.* = cz + dz * k;
    return true;
}

pub const Rect = struct {
    x0: f32,
    x1: f32,
    z0: f32,
    z1: f32,

    pub fn around(x: f32, z: f32, half_x: f32, half_z: f32) Rect {
        return .{ .x0 = x - half_x, .x1 = x + half_x, .z0 = z - half_z, .z1 = z + half_z };
    }

    pub fn spanning(a: Vector3, b: Vector3) Rect {
        return .{ .x0 = @min(a.x, b.x), .x1 = @max(a.x, b.x), .z0 = @min(a.z, b.z), .z1 = @max(a.z, b.z) };
    }

    pub fn padded(r: Rect, pad_x: f32, pad_z: f32) Rect {
        return .{ .x0 = r.x0 - pad_x, .x1 = r.x1 + pad_x, .z0 = r.z0 - pad_z, .z1 = r.z1 + pad_z };
    }

    pub fn covering(a: Rect, b: Rect) Rect {
        return .{ .x0 = @min(a.x0, b.x0), .x1 = @max(a.x1, b.x1), .z0 = @min(a.z0, b.z0), .z1 = @max(a.z1, b.z1) };
    }

    pub fn overlaps(a: Rect, b: Rect) bool {
        return a.x0 <= b.x1 and b.x0 <= a.x1 and a.z0 <= b.z1 and b.z0 <= a.z1;
    }

    pub fn contains(r: Rect, x: f32, z: f32) bool {
        return x >= r.x0 and x <= r.x1 and z >= r.z0 and z <= r.z1;
    }
};

// Requires clockwise X/Z winding, like turns.
pub fn polygonContact(x: *f32, z: *f32, radius: f32, points: []const Point) bool {
    const p = Point{ x.*, z.* };
    var nearest: f32 = std.math.inf(f32);
    var delta: Point = undefined;
    var outward: Point = undefined;
    var inside = false;
    var a = points[points.len - 1];
    for (points) |b| {
        const edge = b - a;
        const len2 = @reduce(.Add, edge * edge);
        if (len2 == 0) continue;
        const ap = p - a;
        if ((a[1] > z.*) != (b[1] > z.*) and x.* < a[0] + edge[0] * ap[1] / edge[1]) inside = !inside;
        const t = std.math.clamp(@reduce(.Add, ap * edge) / len2, 0, 1);
        const v = ap - edge * @as(Point, @splat(t));
        const d2 = @reduce(.Add, v * v);
        if (d2 < nearest) {
            nearest = d2;
            delta = v;
            outward = .{ -edge[1], edge[0] };
        }
        a = b;
    }
    if (!inside and nearest >= radius * radius) return false;
    const distance = @sqrt(nearest);
    const normal = if (distance > 0) delta / @as(Point, @splat(if (inside) -distance else distance)) else outward / @as(Point, @splat(@sqrt(@reduce(.Add, outward * outward))));
    const push = normal * @as(Point, @splat(if (inside) radius + distance else radius - distance));
    x.* += push[0];
    z.* += push[1];
    return true;
}

pub fn pushOut(x: *f32, z: *f32, radius: f32, r: Rect) bool {
    const qx = std.math.clamp(x.*, r.x0, r.x1);
    const qz = std.math.clamp(z.*, r.z0, r.z1);
    if (qx == x.* and qz == z.*) {
        const faces = [4]f32{ x.* - r.x0, r.x1 - x.*, z.* - r.z0, r.z1 - z.* };
        const i = std.mem.indexOfMin(f32, &faces);
        switch (i) {
            0 => x.* = r.x0 - radius,
            1 => x.* = r.x1 + radius,
            2 => z.* = r.z0 - radius,
            else => z.* = r.z1 + radius,
        }
        return true;
    }
    return pushFrom(x, z, qx, qz, radius);
}
