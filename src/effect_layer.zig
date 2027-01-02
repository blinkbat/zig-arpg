const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const canvas = @import("canvas.zig");
const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;
const fx = @import("fx.zig");
const liquids = @import("liquids.zig");
const quad = canvas.quad;
const tint = paper.tint;
const f = calc.number;
const tau: f32 = std.math.tau;

fn solid(comptime rings: usize, comptime sides: usize, points: *const [rings][sides]V, colors: [rings]Color, forward: V) void {
    var inside = v(0, 0, 0);
    for (points) |row| for (row) |p| {
        inside = rl.math.vector3Add(inside, p);
    };
    inside = rl.math.vector3Scale(inside, 1 / f(rings * sides));
    for (0..rings - 1) |i| for (0..sides) |j| {
        const k = (j + 1) % sides;
        facet(.{ points[i][j], points[i][k], points[i + 1][k] }, .{ colors[i], colors[i], colors[i + 1] }, inside, forward);
        facet(.{ points[i][j], points[i + 1][k], points[i + 1][j] }, .{ colors[i], colors[i + 1], colors[i + 1] }, inside, forward);
    };
}

pub fn facesEye(corners: [3]V, inside: V, forward: V) bool {
    const a, const b, const c = corners;
    const n = paper.triNormal(a, b, c);
    const outward = rl.math.vector3DotProduct(n, rl.math.vector3Subtract(paper.triCenter(a, b, c), inside));
    return outward * rl.math.vector3DotProduct(n, forward) < 0;
}

fn facet(corners: [3]V, colors: [3]Color, inside: V, forward: V) void {
    if (!facesEye(corners, inside, forward)) return;
    for (corners, colors) |p, color| paper.colorVertex(p, color);
}

pub fn blob(comptime bands: usize, comptime sides: usize, center: V, radii: V, turn: f32) [bands + 1][sides]V {
    var points: [bands + 1][sides]V = undefined;
    for (&points, 0..) |*row, i| {
        const theta = std.math.pi * f(i) / bands;
        const stagger: f32 = if (i % 2 == 1) 0.5 else 0;
        for (row, 0..) |*p, j| {
            const a = turn + tau * (f(j) + stagger) / sides;
            p.* = v(center.x + @sin(theta) * @cos(a) * radii.x, center.y + @cos(theta) * radii.y, center.z + @sin(theta) * @sin(a) * radii.z);
        }
    }
    return points;
}

pub const Region = @import("scene_view.zig").View;

pub fn reachesRegion(region: ?*const Region, b: paper.Bounds) bool {
    const view = region orelse return true;
    return view.seesRaised(b.center, b.radius);
}

const Puff = struct {
    center: V,
    radii: V,
    turn: f32,

    fn bounds(puff: Puff) paper.Bounds {
        return .{ .center = puff.center, .radius = @max(puff.radii.x, puff.radii.y, puff.radii.z) };
    }
};

pub const Layer = struct {
    shape: Shape,
    color: Color,
    depth: f32,

    const Shape = union(enum) { quad: [4]V, vapor: [4]V, puff: Puff, bubble: Bubble };

    pub fn init(shape: Shape, color: Color, forward: V) Layer {
        const depth = switch (shape) {
            .quad, .vapor => |points| sum: {
                var depth: f32 = 0;
                for (points) |p| depth += rl.math.vector3DotProduct(p, forward);
                break :sum depth * 0.25;
            },
            .puff => |puff| rl.math.vector3DotProduct(puff.center, forward),
            .bubble => |bubble| rl.math.vector3DotProduct(bubble.dome.center, forward),
        };
        return .{ .shape = shape, .color = color, .depth = depth };
    }

    pub fn vapor(center: V, right: V, up: V, color: Color, forward: V) Layer {
        return init(.{ .vapor = .{ center.add(up), center.add(right), center.subtract(up), center.subtract(right) } }, color, forward);
    }

    pub fn bounds(layer: Layer) paper.Bounds {
        return switch (layer.shape) {
            .quad, .vapor => |points| cornerBounds(&points),
            .puff => |puff| puff.bounds(),
            .bubble => |bubble| bubble.dome.bounds(),
        };
    }
};

pub const Wisp = struct {
    roll: f32,
    reach: f32,
    size: f32,
    at: V,

    const inner: f32 = 0.10;
    const outer: f32 = 0.74;
    const reach_pulse: f32 = 0.06;
    const size_base: f32 = 0.19;
    const size_range: f32 = 0.14;
    const size_pulse: f32 = 0.045;
    const height_range: f32 = 0.48;
    const height_pulse: f32 = 0.17;
    const width: f32 = 1.18;
    const width_pulse: f32 = 0.12;
    const rise: f32 = 0.62;
    const rise_pulse: f32 = 0.10;
    pub const tallest = rise + rise_pulse;
    pub const lowest: f32 = 0.20;
    pub const highest = lowest + height_range + 2 * height_pulse;
    pub const farthest = inner + outer + reach_pulse;
    pub const widest = (size_base + size_range + size_pulse) * (width + width_pulse);

    pub fn sample(rng: std.Random, i: usize, count: usize, age: f32, spread: f32) Wisp {
        const axis = tau * rng.float(f32);
        const roll = tau * rng.float(f32) + age * (0.35 + 0.65 * rng.float(f32));
        const bearing = axis + 0.35 * @sin(roll);
        const reach = inner + outer * @sqrt((f(i) + rng.float(f32)) / f(count)) + reach_pulse * @sin(roll);
        const size = spread * (size_base + size_range * rng.float(f32) + size_pulse * @cos(roll));
        const height = lowest + height_range * rng.float(f32) + height_pulse * (1 + @sin(roll));
        return .{ .roll = roll, .reach = reach, .size = size, .at = v(spread * reach * @cos(bearing), height, spread * reach * @sin(bearing)) };
    }

    pub fn radius(w: Wisp) f32 {
        return w.size * (width + width_pulse);
    }

    pub fn thickness(w: Wisp) f32 {
        return (0.84 + 0.16 * @cos(w.roll)) * (1 - 0.23 * w.reach);
    }

    pub fn layer(w: Wisp, center: V, loft: f32, color: Color, view: anytype) Layer {
        const dx = view.right.scale(w.size * (width + width_pulse * @sin(w.roll)));
        const dy = view.up.scale(w.size * (rise + 0.27 * loft + rise_pulse * @cos(w.roll)));
        return .vapor(center, dx, dy, color, view.forward);
    }
};

pub fn deeperFirst(comptime T: type) fn (void, T, T) bool {
    return struct {
        fn order(_: void, a: T, b: T) bool {
            return a.depth > b.depth;
        }
    }.order;
}

pub fn facing(forward: V) paper.Basis {
    return paper.basis(forward, v(0, 1, 0), 0.95);
}

pub fn paintHalo(center: V, right: V, up: V, color: rl.Color, forward: V, region: ?*const Region) void {
    paintLayers(&.{Layer.vapor(center, right, up, color, forward)}, forward, region);
}

pub fn paintLayers(layers: []const Layer, forward: V, region: ?*const Region) void {
    const vapor_rim = comptime rim: {
        var directions: [9]rl.Vector2 = undefined;
        for (&directions, 0..) |*d, k| {
            const a = tau * f(k) / (directions.len - 1);
            d.* = .{ .x = @cos(a), .y = @sin(a) };
        }
        break :rim directions;
    };
    for (layers) |layer| if (region == null or reachesRegion(region, layer.bounds())) switch (layer.shape) {
        .quad => |p| quad(p[0], p[1], p[2], p[3], layer.color),
        .puff => |puff| {
            const points = blob(2, 5, puff.center, puff.radii, puff.turn);
            rl.gl.rlBegin(rl.gl.rl_triangles);
            solid(points.len, points[0].len, &points, @splat(layer.color), forward);
            rl.gl.rlEnd();
        },
        .bubble => |bubble| @call(.never_inline, paintWaterBubble, .{ bubble, calc.fromByte(layer.color.a), forward }),
        .vapor => |p| {
            const gl = rl.gl;
            const center = rl.math.vector3Scale(rl.math.vector3Add(p[0], p[2]), 0.5);
            const up = rl.math.vector3Subtract(p[0], center);
            const right = rl.math.vector3Subtract(p[1], center);
            const c = layer.color;
            const center_color = tint(c, 0.82);
            var rim: [vapor_rim.len]paper.FeatherEdge = undefined;
            for (&rim, vapor_rim) |*vertex, d| {
                const edge = rl.math.vector3Add(rl.math.vector3Scale(right, d.x), rl.math.vector3Scale(up, d.y));
                const sun = 0.55 * d.y - 0.35 * d.x;
                vertex.* = .{
                    .inner = paper.along(center, edge, 0.57 + 0.11 * d.x * d.y),
                    .outer = rl.math.vector3Add(center, edge),
                    .color = tint(c, 1.0 + 0.38 * sun),
                };
                vertex.color.a = @intFromFloat(f(c.a) * (0.76 + 0.21 * sun));
            }
            gl.rlBegin(gl.rl_triangles);
            for (rim[0 .. rim.len - 1], rim[1..]) |a, b| {
                paper.featheredSector(center, center_color, c, a, b);
            }
            gl.rlEnd();
        },
    };
}

const Bubble = struct { dome: Puff, film: Film };
pub const Film = struct {
    body: [3]f32,
    rim: [3]f32,

    pub fn of(liquid: fx.Belch.Liquid, look: *const liquids.Look) Film {
        const natural = films.get(liquid);
        return .{ .body = look.dye(natural.body), .rim = look.dye(natural.rim) };
    }

    const films = std.EnumArray(fx.Belch.Liquid, Film).init(.{
        .murkwater = .{ .body = .{ 0.30, 0.44, 0.27 }, .rim = .{ 0.92, 0.94, 0.74 } },
        .fungal_soup = .{ .body = .{ 0.64, 0.40, 0.22 }, .rim = .{ 1.00, 0.93, 0.76 } },
    });
};

fn paintWaterBubble(shown: Bubble, opacity: f32, forward: V) void {
    const bubble = shown.dome;
    const film = shown.film;
    const sides = 12;
    const rows = 4;
    const points = blob(2 * (rows - 1), sides, bubble.center, bubble.radii, bubble.turn);
    const toward_eye = forward.scale(-1);
    const shine = rl.math.vector3Normalize(toward_eye.add(v(-0.56, 0.92, 0.25)));
    var shades: [rows][sides]Color = undefined;
    for (&shades, points[0..rows]) |*strip, positions| for (strip, positions) |*color, point| {
        const d = point.subtract(bubble.center);
        const r = bubble.radii;
        const normal = rl.math.vector3Normalize(v(d.x / (r.x * r.x), d.y / (r.y * r.y), d.z / (r.z * r.z)));
        const rim = calc.ease(1 - rl.math.vector3DotProduct(normal, toward_eye), 0.30, 1);
        const highlight = calc.ease(rl.math.vector3DotProduct(normal, shine), 0.80, 1);
        const light = @max(0.55 * rim, highlight);
        color.* = Color.init(
            calc.toByte(std.math.lerp(film.body[0], film.rim[0], light)),
            calc.toByte(std.math.lerp(film.body[1], film.rim[1], light)),
            calc.toByte(std.math.lerp(film.body[2], film.rim[2], light)),
            calc.toByte(opacity * (0.16 + 0.33 * rim + 0.52 * highlight)),
        );
    };
    rl.gl.rlBegin(rl.gl.rl_triangles);
    defer rl.gl.rlEnd();
    for (0..rows - 1) |i| {
        const top = &points[i];
        const bottom = &points[i + 1];
        const upper = &shades[i];
        const lower = &shades[i + 1];
        for (0..sides) |j| {
            const k = (j + 1) % sides;
            facet(.{ top[j], top[k], bottom[k] }, .{ upper[j], upper[k], lower[k] }, bubble.center, forward);
            facet(.{ top[j], bottom[k], bottom[j] }, .{ upper[j], lower[k], lower[j] }, bubble.center, forward);
        }
    }
}

pub fn cornerBounds(corners: []const V) paper.Bounds {
    var center = v(0, 0, 0);
    for (corners) |p| center = rl.math.vector3Add(center, p);
    center = rl.math.vector3Scale(center, 1 / f(corners.len));
    var radius_sq: f32 = 0;
    for (corners) |p| radius_sq = @max(radius_sq, rl.math.vector3DistanceSqr(p, center));
    return .{ .center = center, .radius = @sqrt(radius_sq) };
}

const droplet_bands = 4;
const droplet_sides = 7;
const droplet_lump: f32 = 0.12;
const droplet_skew: f32 = 0.18;
const droplet_stretch: f32 = 0.12;
const droplet_max_stretch: f32 = 1.7;
const droplet_crown: f32 = 1.15;
const droplet_underside: f32 = 0.7;

pub fn droplet(center: V, radius: f32, velocity: V, seed: f32) [droplet_bands + 1][droplet_sides]V {
    const radii = v(
        radius * (1 + droplet_skew * @sin(seed * 3.1)),
        radius * (1 + droplet_skew * @sin(seed * 5.3 + 1.2)),
        radius * (1 + droplet_skew * @sin(seed * 7.7 + 2.4)),
    );
    var points = blob(droplet_bands, droplet_sides, v(0, 0, 0), radii, seed);
    const speed = rl.math.vector3Length(velocity);
    const along_flight = if (speed > 0) rl.math.vector3Scale(velocity, 1 / speed) else v(0, 1, 0);
    const stretch = @min(droplet_max_stretch, 1 + droplet_stretch * speed) - 1;
    for (&points, 0..) |*row, i| for (row, 0..) |*q, j| {
        const pole = i == 0 or i == droplet_bands;
        const bump = 1 + droplet_lump * @sin(seed * 11.0 + f(i) * 2.3 + (if (pole) 0 else f(j) * 1.9));
        const lumped = rl.math.vector3Scale(q.*, bump);
        const reach = rl.math.vector3DotProduct(lumped, along_flight) * stretch;
        q.* = rl.math.vector3Add(center, paper.along(lumped, along_flight, reach));
    };
    return points;
}

pub fn dropletReach(radius: f32, velocity: V) f32 {
    const stretch = @min(droplet_max_stretch, 1 + droplet_stretch * rl.math.vector3Length(velocity));
    return radius * (1 + droplet_skew) * (1 + droplet_lump) * stretch;
}

pub fn paintDroplet(center: V, radius: f32, velocity: V, seed: f32, color: Color, forward: V) void {
    const points = droplet(center, radius, velocity, seed);
    var colors: [droplet_bands + 1]Color = undefined;
    for (&colors, 0..) |*c, i| c.* = tint(color, std.math.lerp(droplet_crown, droplet_underside, f(i) / droplet_bands));
    rl.gl.rlBegin(rl.gl.rl_triangles);
    solid(points.len, points[0].len, &points, colors, forward);
    rl.gl.rlEnd();
}
