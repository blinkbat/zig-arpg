const std = @import("std");
const rl = @import("raylib");
const wardrobe = @import("wardrobe.zig");
const calc = @import("calc.zig");
const gl = rl.gl;
const V = rl.Vector3;
const file = @This();

pub const Glow = struct { at: V, color: u24, power: f32, reach: f32, halo: f32, casts: bool = false };

pub fn uv(band: wardrobe.Band, point: V) rl.Vector2 {
    return glowUv(band, point, 1);
}

pub fn glowUv(band: wardrobe.Band, point: V, emission: f32) rl.Vector2 {
    return .{
        .x = wardrobe.bandOffset(band) + wardrobe.withinBand(point.x * 1.15 + point.z * 0.63),
        .y = if (band == wardrobe.eye_glow_band) emission else point.y * 1.15 - point.z * 0.89,
    };
}

pub const flash_color: u24 = 0xffc39e;
pub const tell_glow: u24 = 0xffa153;

fn tintChannel(channel: u8, factor: f32) u8 {
    return @intFromFloat(@min(255, @as(f32, @floatFromInt(channel)) * factor));
}

pub fn tint(color: rl.Color, factor: f32) rl.Color {
    return .{ .r = tintChannel(color.r, factor), .g = tintChannel(color.g, factor), .b = tintChannel(color.b, factor), .a = color.a };
}

pub const Critter = struct {
    pos: V,
    scale: f32,
    turn: calc.Rotation,
    lean: f32 = 0,
    pub const rod_sides = 4;

    pub fn point(m: Critter, p: V) V {
        return m.pos.add(m.turn.yaw(m.local(p)).scale(m.scale));
    }

    pub fn local(m: Critter, p: V) V {
        if (m.lean == 0) return p;
        return V.init(p.x + m.lean * p.y, p.y - m.lean * p.x, p.z);
    }
};

pub const Fixture = struct {
    foot: V,
    turn: @import("masonry.zig").Turn,
    scale: f32 = 1,
    pub const rod_sides = 4;

    pub fn point(m: Fixture, a: V) V {
        const o = m.turn.apply(a.x * m.scale, a.z * m.scale);
        return V.init(m.foot.x + o.x, m.foot.y + a.y * m.scale, m.foot.z + o.y);
    }

    // The ground-fixture tag preserves vertex colors in the terrain pass.
    pub fn uv(_: Fixture, band: wardrobe.Band, at: V) rl.Vector2 {
        return if (band == 0) .{ .x = 0, .y = @import("surface_tags.zig").Tag.plain.value() } else file.uv(band, at);
    }
};

pub fn glowShells(center: V, radii: []const f32, alphas: []const f32, scale: f32, color: rl.Color, opacity: f32) void {
    for (radii, alphas) |radius, alpha| rl.drawSphereEx(center, radius * scale, 4, 8, color.fade(alpha * opacity));
}

pub const Motes = struct {
    count: usize,
    base_radius: f32,
    spread: f32,
    rise: f32,
    drop: f32,
    curl: f32 = 0,
    angle_step: f32 = calc.golden_angle,
    floored: bool = false,
    width: f32,
    shrink: f32,
    tip: f32,
    fade_in: f32,
    color: rl.Color,

    const segments = 9;

    fn at(m: Motes, center: V, base_y: f32, angle: f32, age: f32) V {
        const a = angle + m.curl * age;
        const radius = m.base_radius + m.spread * @max(age, 0);
        const y = base_y + age * m.rise;
        return V.init(center.x + radius * @cos(a), if (m.floored) @max(base_y, y) else y, center.z + radius * @sin(a));
    }

    pub fn draw(m: Motes, center: V, base_y: f32, clock: f32, spin: f32, opacity: f32) void {
        const n: f32 = @floatFromInt(m.count);
        const span = m.drop / m.rise;
        for (0..m.count) |i| {
            const k: f32 = @floatFromInt(i);
            const age = @mod(clock + k / n, 1);
            const shown = opacity * calc.ease(age, 0, m.fade_in) * (1 - age * age);
            if (shown <= 0) continue;
            const angle = spin + k * m.angle_step;
            const head_width = m.width * (1 - m.shrink * age);
            var spine: [segments + 1]V = undefined;
            for (&spine, 0..) |*p, s| p.* = m.at(center, base_y, angle, age - span * @as(f32, @floatFromInt(s)) / segments);
            var sides: [segments + 1][2]V = undefined;
            for (&sides, 0..) |*side, s| {
                const along_path = rl.math.vector3Subtract(spine[@max(s, 1) - 1], spine[@min(s + 1, segments)]);
                const tangent = rl.math.vector3Normalize(along_path);
                const flat = rl.math.vector3CrossProduct(tangent, V.init(0, 1, 0));
                const first = if (rl.math.vector3Length(flat) < 1e-3) V.init(1, 0, 0) else rl.math.vector3Normalize(flat);
                side.* = .{ first, rl.math.vector3Normalize(rl.math.vector3CrossProduct(tangent, first)) };
            }
            gl.rlBegin(gl.rl_quads);
            defer gl.rlEnd();
            for (0..2) |plane| for (0..segments) |s| {
                const ends = [2]usize{ s, s + 1 };
                var corners: [4]struct { p: V, a: f32 } = undefined;
                for (ends, 0..) |e, j| {
                    const share = @as(f32, @floatFromInt(e)) / segments;
                    const half = rl.math.vector3Scale(sides[e][plane], std.math.lerp(head_width, m.tip, share));
                    const a = shown * (1 - share);
                    corners[j] = .{ .p = rl.math.vector3Add(spine[e], half), .a = a };
                    corners[3 - j] = .{ .p = rl.math.vector3Subtract(spine[e], half), .a = a };
                }
                for ([_][4]usize{ .{ 0, 1, 2, 3 }, .{ 3, 2, 1, 0 } }) |order| for (order) |c| {
                    colorVertex(corners[c].p, m.color.fade(corners[c].a));
                };
            };
        }
    }
};

pub fn tintHex(color: u24, factor: f32) u24 {
    return tintChannels(color, @splat(factor));
}

pub fn tintChannels(color: u24, factors: [3]f32) u24 {
    var out: u24 = 0;
    inline for (factors, 0..) |factor, i| {
        const shift = 16 - 8 * i;
        out |= @as(u24, tintChannel(@truncate(color >> shift), factor)) << shift;
    }
    return out;
}

pub fn tempered(color: u24, shade: f32, warmth: f32) u24 {
    return tintChannels(color, .{ (1 + 0.07 * warmth) * shade, shade, (1 - 0.09 * warmth) * shade });
}

test "enclosing bounds hold both spheres' far points and keep a sphere already inside" {
    const a = Bounds{ .center = V.init(0, 1, 0), .radius = 1 };
    const b = Bounds{ .center = V.init(5, 1, 0), .radius = 2 };
    const both = a.enclosing(b);
    try std.testing.expectApproxEqAbs(@as(f32, 4), both.radius, 0.0001);
    for ([_]V{ V.init(-1, 1, 0), V.init(7, 1, 0), V.init(5, 3, 0) }) |far| try std.testing.expect(rl.math.vector3Distance(far, both.center) <= both.radius + 0.0001);
    const inner = Bounds{ .center = V.init(0.2, 1, 0), .radius = 0.5 };
    try std.testing.expectEqual(a, a.enclosing(inner));
    try std.testing.expectEqual(a, inner.enclosing(a));
}

test "tinting a color and tinting its hex agree channel for channel" {
    for ([_]u24{ 0x000000, 0xffffff, 0xef6324, 0x36576a, 0x7f8081, 0x010203 }) |hex| {
        const color = rl.Color{ .r = @truncate(hex >> 16), .g = @truncate(hex >> 8), .b = @truncate(hex), .a = 77 };
        for (0..41) |step| {
            const factor = @as(f32, @floatFromInt(step)) * 0.05;
            const tinted = tintHex(hex, factor);
            try std.testing.expectEqual(rl.Color{ .r = @truncate(tinted >> 16), .g = @truncate(tinted >> 8), .b = @truncate(tinted), .a = 77 }, tint(color, factor));
        }
    }
}

pub fn along(from: V, dir: V, d: f32) V {
    return rl.math.vector3Add(from, rl.math.vector3Scale(dir, d));
}

// Length is twice the triangle area.
pub fn triNormal(a: V, b: V, c: V) V {
    return rl.math.vector3CrossProduct(rl.math.vector3Subtract(b, a), rl.math.vector3Subtract(c, a));
}

pub fn triCenter(a: V, b: V, c: V) V {
    return a.add(b).add(c).scale(1.0 / 3.0);
}

pub fn ring(comptime n: usize, center: V, rx: f32, rz: f32) [n]V {
    return section(n, center, V.init(1, 0, 0), V.init(0, 0, 1), rx, rz);
}

// First point at start radians, with no half-step.
pub fn ringFrom(comptime n: usize, center: V, rx: f32, rz: f32, start: f32) [n]V {
    var contour: [n]V = undefined;
    for (&contour, 0..) |*point, i| {
        point.* = ellipsePoint(center, V.init(1, 0, 0), V.init(0, 0, 1), rx, rz, std.math.tau * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n)) + start);
    }
    return contour;
}

pub fn boxCorners(center: V, half: V) struct { low: [4]V, high: [4]V } {
    var low: [4]V = undefined;
    var high: [4]V = undefined;
    for (&low, &high, [_][2]f32{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } }) |*a, *b, at| {
        a.* = center.add(V.init(at[0] * half.x, -half.y, at[1] * half.z));
        b.* = center.add(V.init(at[0] * half.x, half.y, at[1] * half.z));
    }
    return .{ .low = low, .high = high };
}

pub fn circlePoint(center: V, radius: f32, a: f32) V {
    return ellipsePoint(center, V.init(1, 0, 0), V.init(0, 0, 1), radius, radius, a);
}

pub fn section(comptime n: usize, center: V, x: V, y: V, width: f32, depth: f32) [n]V {
    var contour: [n]V = undefined;
    inline for (0..n) |i| contour[i] = ellipsePoint(center, x, y, width, depth, sectionAngle(n, i));
    return contour;
}

pub fn lid(comptime n: usize, center: V, x: V, y: V, width: f32, depth: f32, shut: f32) struct { center: V, edge: [n]V } {
    const line = depth * (1 - 2 * shut);
    var edge: [n]V = undefined;
    inline for (0..n) |i| {
        const a = sectionAngle(n, i);
        edge[i] = along(along(center, x, width * @cos(a)), y, @max(depth * @sin(a), line));
    }
    return .{ .center = along(center, y, (line + depth) / 2), .edge = edge };
}

inline fn sectionAngle(comptime n: usize, i: usize) f32 {
    return (@as(f32, @floatFromInt(i)) + 0.5) * std.math.tau / @as(f32, @floatFromInt(n));
}

// Plain arithmetic rather than `along` so comptime tables can call it.
inline fn ellipsePoint(center: V, x: V, y: V, width: f32, depth: f32, a: f32) V {
    const across = width * @cos(a);
    const deep = depth * @sin(a);
    return V.init(center.x + x.x * across + y.x * deep, center.y + x.y * across + y.y * deep, center.z + x.z * across + y.z * deep);
}

pub const Basis = struct { x: V, y: V };

pub const Frame = struct {
    origin: V = V.init(0, 0, 0),
    x: V,
    y: V,
    z: V,

    pub const level = Frame{ .x = V.init(1, 0, 0), .y = V.init(0, 1, 0), .z = V.init(0, 0, 1) };

    pub fn turned(origin: V, yaw: f32, pitch: f32, roll: f32) Frame {
        const axes = calc.frame(yaw, pitch);
        const x = axes.right.scale(@cos(roll)).add(axes.up.scale(@sin(roll)));
        return .{ .origin = origin, .x = x, .y = axes.forward.crossProduct(x), .z = axes.forward };
    }

    pub fn at(f: Frame, origin: V) Frame {
        var out = f;
        out.origin = origin;
        return out;
    }

    pub fn scaled(f: Frame, s: f32) Frame {
        return .{ .origin = f.origin, .x = f.x.scale(s), .y = f.y.scale(s), .z = f.z.scale(s) };
    }

    pub fn point(f: Frame, a: V) V {
        return along(along(along(f.origin, f.x, a.x), f.y, a.y), f.z, a.z);
    }

    pub fn vector(f: Frame, a: V) V {
        return f.at(V.init(0, 0, 0)).point(a);
    }

    pub fn nested(outer: Frame, inner: Frame) Frame {
        return .{ .origin = outer.point(inner.origin), .x = outer.vector(inner.x), .y = outer.vector(inner.y), .z = outer.vector(inner.z) };
    }
};

pub fn basis(axis: V, ref: V, limit: ?f32) Basis {
    const up = if (limit) |most| (if (@abs(rl.math.vector3DotProduct(axis, ref)) < most) ref else V.init(ref.y, ref.z, ref.x)) else ref;
    const x = rl.math.vector3Normalize(rl.math.vector3CrossProduct(up, axis));
    return .{ .x = x, .y = rl.math.vector3CrossProduct(axis, x) };
}

pub fn bendPoint(root: V, aim: V, span: f32, upper: f32, lower: f32, out: V) V {
    const projected = (span * span + upper * upper - lower * lower) / (2 * span);
    return along(along(root, aim, projected), out, @sqrt(@max(0, upper * upper - projected * projected)));
}

pub fn orthogonal(ref: V, axis: V) V {
    return rl.math.vector3Normalize(along(ref, axis, -rl.math.vector3DotProduct(ref, axis)));
}

pub const TwoBone = struct { middle: V, end: V };

pub fn twoBone(root: V, target: V, upper: f32, lower: f32, pole: V) TwoBone {
    const line = rl.math.vector3Subtract(target, root);
    const aim = rl.math.vector3Normalize(line);
    const span = @min(rl.math.vector3Length(line), upper + lower);
    return .{ .middle = bendPoint(root, aim, span, upper, lower, orthogonal(pole, aim)), .end = along(root, aim, span) };
}

pub const Bounds = struct {
    center: V,
    radius: f32,

    pub fn contains(b: Bounds, point: V) bool {
        return rl.math.vector3Distance(point, b.center) < b.radius;
    }

    // Padded so `contains` holds for the box corners.
    pub fn ofBox(lo: V, hi: V) Bounds {
        return .{ .center = rl.math.vector3Lerp(lo, hi, 0.5), .radius = 0.5 * rl.math.vector3Distance(lo, hi) + 0.001 };
    }

    pub fn enclosing(a: Bounds, b: Bounds) Bounds {
        const apart = rl.math.vector3Distance(a.center, b.center);
        if (apart + b.radius <= a.radius) return a;
        if (apart + a.radius <= b.radius) return b;
        const radius = (apart + a.radius + b.radius) / 2;
        return .{ .center = along(a.center, rl.math.vector3Normalize(b.center.subtract(a.center)), radius - a.radius), .radius = radius };
    }
};

pub const Strike = union(enum) { idle, windup: f32, recover: f32 };

pub const Marks = struct {
    bar: f32,
    lock: f32,

    pub fn lockPoint(m: Marks, origin: V) V {
        return V.init(origin.x, origin.y + m.lock, origin.z);
    }

    pub fn raised(m: Marks, lift: f32) Marks {
        return .{ .bar = m.bar + lift, .lock = m.lock + lift };
    }

    pub fn scaled(m: Marks, size: f32) Marks {
        return .{ .bar = m.bar * size, .lock = m.lock * size };
    }

    pub fn radius(m: Marks) f32 {
        return m.bar - m.lock;
    }

    pub fn bottom(m: Marks) f32 {
        return m.lock - m.radius();
    }
};

fn WriterType(comptime P: type) type {
    return switch (@typeInfo(P)) {
        .pointer => |info| info.child,
        else => P,
    };
}

fn Pigment(comptime P: type) type {
    return @typeInfo(@TypeOf(WriterType(P).tri)).@"fn".params[4].type.?;
}

pub fn quad(p: anytype, a: V, b: V, c: V, d: V, color: Pigment(@TypeOf(p))) void {
    if (@hasDecl(WriterType(@TypeOf(p)), "emitQuad")) {
        p.emitQuad(a, b, c, d, color);
    } else {
        p.tri(a, b, c, color);
        p.tri(a, c, d, color);
    }
}

pub fn join(p: anytype, a: []const V, b: []const V, color: Pigment(@TypeOf(p))) void {
    std.debug.assert(a.len == b.len);
    if (@hasDecl(WriterType(@TypeOf(p)), "emitBand")) return p.emitBand(.join, a, b, null, color);
    for (a, 0..) |point, i| {
        const j = (i + 1) % a.len;
        quad(p, point, a[j], b[j], b[i], color);
    }
}

// Opposite join winding. Counterclockwise rings seen from below face out. cap closes the top.
pub fn strip(p: anytype, low: []const V, high: []const V, cap: ?V, color: Pigment(@TypeOf(p))) void {
    std.debug.assert(low.len == high.len);
    if (@hasDecl(WriterType(@TypeOf(p)), "emitBand")) return p.emitBand(.strip, low, high, cap, color);
    for (low, high, 0..) |l, h, i| {
        const j = (i + 1) % low.len;
        quad(p, l, h, high[j], low[j], color);
        if (cap) |top| p.tri(top, high[j], h, color);
    }
}

pub fn fan(p: anytype, center: V, edge: []const V, color: Pigment(@TypeOf(p))) void {
    if (@hasDecl(WriterType(@TypeOf(p)), "emitFan")) return p.emitFan(.forward, center, edge, color);
    for (edge, 0..) |a, i| p.tri(center, a, edge[(i + 1) % edge.len], color);
}

pub fn fanReversed(p: anytype, center: V, edge: []const V, color: Pigment(@TypeOf(p))) void {
    if (@hasDecl(WriterType(@TypeOf(p)), "emitFan")) return p.emitFan(.reversed, center, edge, color);
    for (edge, 0..) |a, i| p.tri(center, edge[(i + 1) % edge.len], a, color);
}

const Band = enum { join, strip };
const Turn = enum { forward, reversed };

pub const FeatherEdge = struct { inner: V, outer: V, color: rl.Color };

pub inline fn featheredSector(center: V, center_color: rl.Color, edge_color: rl.Color, a: FeatherEdge, b: FeatherEdge) void {
    var clear = edge_color;
    clear.a = 0;
    colorVertex(center, center_color);
    colorVertex(a.inner, a.color);
    colorVertex(b.inner, b.color);
    colorVertex(a.inner, a.color);
    colorVertex(a.outer, clear);
    colorVertex(b.outer, clear);
    colorVertex(a.inner, a.color);
    colorVertex(b.outer, clear);
    colorVertex(b.inner, b.color);
}

pub inline fn colorVertex(at: V, color: rl.Color) void {
    gl.rlColor4ub(color.r, color.g, color.b, color.a);
    gl.rlVertex3f(at.x, at.y, at.z);
}

pub fn oval(p: anytype, center: V, radii: V, color: Pigment(@TypeOf(p))) void {
    const bottom = center.subtract(V.init(0, radii.y, 0));
    const top = center.add(V.init(0, radii.y, 0));
    const low = ring(7, center.subtract(V.init(0, radii.y * 0.34, 0)), radii.x * 0.88, radii.z * 0.91);
    const high = ring(7, center.add(V.init(0, radii.y * 0.4, 0)), radii.x, radii.z);
    strip(p, &low, &high, top, color);
    fan(p, bottom, &low, color);
}

pub fn appendTri(list: *std.ArrayListUnmanaged(Vertex), a: V, b: V, c: V, color: rl.Color, t: rl.Vector2) error{OutOfMemory}!void {
    try list.appendSlice(std.heap.page_allocator, &.{ .{ .p = a, .c = color, .uv = t }, .{ .p = b, .c = color, .uv = t }, .{ .p = c, .c = color, .uv = t } });
}

pub fn rod(p: anytype, comptime sides: usize, a: V, b: V, r0: f32, r1: f32, color: u24) void {
    const axis = rl.math.vector3Normalize(rl.math.vector3Subtract(b, a));
    const frame = basis(axis, V.init(0, 1, 0), 0.85);
    const low = section(sides, a, frame.x, frame.y, r0, r0);
    const high = section(sides, b, frame.x, frame.y, r1, r1);
    join(p, &low, &high, color);
    fan(p, a, &low, color);
    fan(p, b, &high, color);
}

// Map.point poses rest points. Optional Map.uv overrides UVs and Map.rod_sides sets rod resolution.
pub fn Figure(comptime Map: type) type {
    return struct {
        map: Map,
        mesh: *Mesh,
        flash: bool = false,
        band: wardrobe.Band = 0,
        alpha: u8 = 255,
        shadow_opacity: f32 = 0,
        fitting: wardrobe.Fitting = .{},
        flash_tint: u24 = flash_color,

        const Self = @This();

        pub fn painted(p: Self, part: wardrobe.Part) Self {
            return p.banded(p.fitting.band(part));
        }

        pub fn banded(p: Self, band: wardrobe.Band) Self {
            var q = p;
            q.band = if (p.flash) 0 else band;
            return q;
        }

        pub fn plain(p: Self) Self {
            var q = p;
            q.band = 0;
            return q;
        }

        fn posedVertex(p: Self, a: V) Vertex {
            return .{
                .p = p.map.point(a),
                .c = p.mesh.pen,
                .uv = if (@hasDecl(Map, "uv")) p.map.uv(p.band, a) else uv(p.band, a),
                .anchor = shadowAnchor(p.shadow_opacity),
            };
        }

        pub fn vertex(p: Self, a: V) void {
            p.mesh.appendVertices(&.{p.posedVertex(a)});
        }

        fn ink(p: Self, color: u24) void {
            p.mesh.tint(if (p.flash) p.flash_tint else color, p.alpha);
        }

        pub fn tri(p: Self, a: V, b: V, c: V, color: u24) void {
            p.ink(color);
            p.mesh.appendVertices(&.{ p.posedVertex(a), p.posedVertex(b), p.posedVertex(c) });
        }

        fn emitQuad(p: Self, a: V, b: V, c: V, d: V, color: u24) void {
            p.ink(color);
            const first = p.posedVertex(a);
            const second = p.posedVertex(b);
            const third = p.posedVertex(c);
            const fourth = p.posedVertex(d);
            p.mesh.appendVertices(&.{ first, second, third, first, third, fourth });
        }

        fn emitBand(p: Self, comptime winding: Band, a: []const V, b: []const V, cap: ?V, color: u24) void {
            if (a.len == 0) return;
            p.ink(color);
            const top = if (cap) |at| p.posedVertex(at) else null;
            const a0 = p.posedVertex(a[0]);
            const b0 = p.posedVertex(b[0]);
            var ai = a0;
            var bi = b0;
            for (1..a.len + 1) |k| {
                const aj = if (k == a.len) a0 else p.posedVertex(a[k]);
                const bj = if (k == a.len) b0 else p.posedVertex(b[k]);
                switch (winding) {
                    .join => p.mesh.appendVertices(&.{ ai, aj, bj, ai, bj, bi }),
                    .strip => {
                        p.mesh.appendVertices(&.{ ai, bi, bj, ai, bj, aj });
                        if (top) |t| p.mesh.appendVertices(&.{ t, bj, bi });
                    },
                }
                ai = aj;
                bi = bj;
            }
        }

        fn emitFan(p: Self, comptime turn: Turn, center: V, edge: []const V, color: u24) void {
            if (edge.len == 0) return;
            p.ink(color);
            const hub = p.posedVertex(center);
            const first = p.posedVertex(edge[0]);
            var near = first;
            for (1..edge.len + 1) |k| {
                const far = if (k == edge.len) first else p.posedVertex(edge[k]);
                switch (turn) {
                    .forward => p.mesh.appendVertices(&.{ hub, near, far }),
                    .reversed => p.mesh.appendVertices(&.{ hub, far, near }),
                }
                near = far;
            }
        }

        pub const quad = file.quad;
        pub const join = file.join;
        pub const fan = file.fan;
        pub const fanReversed = file.fanReversed;

        pub fn rod(p: Self, a: V, b: V, r0: f32, r1: f32, color: u24) void {
            file.rod(p, Map.rod_sides, a, b, r0, r1, color);
        }
    };
}

test "a batched figure quad emits the same posed vertices as two triangles" {
    const Map = struct {
        pub fn point(_: @This(), a: V) V {
            return a.add(V.init(2, 3, 4));
        }

        pub fn uv(_: @This(), band: wardrobe.Band, a: V) rl.Vector2 {
            return .init(a.x + @as(f32, @floatFromInt(band)), a.z - a.y);
        }
    };
    var batched = Mesh{};
    defer batched.deinit();
    var reference = Mesh{};
    defer reference.deinit();
    for ([_]bool{ false, true }) |flash| {
        const figure = Figure(Map){ .map = .{}, .mesh = batched.start(), .flash = flash, .alpha = 147, .shadow_opacity = 0.55 };
        const other = Figure(Map){ .map = .{}, .mesh = reference.start(), .flash = flash, .alpha = 147, .shadow_opacity = 0.55 };
        const points = [_]V{ V.init(-1, 0, 1), V.init(1, 0, 1), V.init(1, 1, 0), V.init(-1, 1, 0) };
        const color = 0xab875f;
        figure.banded(2).quad(points[0], points[1], points[2], points[3], color);
        other.banded(2).tri(points[0], points[1], points[2], color);
        other.banded(2).tri(points[0], points[2], points[3], color);
        try std.testing.expectEqualDeep(reference.vertices.items, batched.vertices.items);
    }
}

test "ring emitters pose each point once and match face-by-face emission" {
    const Map = struct {
        posed: *usize,

        pub fn point(m: @This(), a: V) V {
            m.posed.* += 1;
            return V.init(2 * a.x - a.z, a.y + 3, a.z + 0.5 * a.x);
        }
    };
    const Faces = struct {
        figure: Figure(Map),

        fn tri(f: @This(), a: V, b: V, c: V, color: u24) void {
            f.figure.tri(a, b, c, color);
        }
    };
    var posed: usize = 0;
    var rings = Mesh{};
    defer rings.deinit();
    var faces = Mesh{};
    defer faces.deinit();
    const low = ring(5, V.init(0, 0, 0), 1, 0.8);
    const high = ring(5, V.init(0.1, 1, 0), 0.7, 0.6);
    for ([_]bool{ false, true }) |flash| {
        const figure = Figure(Map){ .map = .{ .posed = &posed }, .mesh = rings.start(), .flash = flash, .alpha = 201, .shadow_opacity = 0.3 };
        const reference = Faces{ .figure = .{ .map = .{ .posed = &posed }, .mesh = faces.start(), .flash = flash, .alpha = 201, .shadow_opacity = 0.3 } };
        inline for (.{ figure, reference }) |p| {
            join(p, &low, &high, 0x8a6b4c);
            strip(p, &low, &high, null, 0x4c6b8a);
            strip(p, &low, &high, V.init(0, 1.4, 0), 0x6b8a4c);
            fan(p, V.init(0, -0.2, 0), &low, 0x123456);
            fanReversed(p, V.init(0, 1.2, 0), &high, 0x654321);
        }
        try std.testing.expectEqualSlices(Vertex, faces.vertices.items, rings.vertices.items);
    }
    posed = 0;
    const figure = Figure(Map){ .map = .{ .posed = &posed }, .mesh = rings.start() };
    join(figure, &low, &high, 0x8a6b4c);
    try std.testing.expectEqual(2 * low.len, posed);
    posed = 0;
    strip(figure, &low, &high, V.init(0, 1.4, 0), 0x6b8a4c);
    try std.testing.expectEqual(2 * low.len + 1, posed);
    posed = 0;
    fan(figure, V.init(0, -0.2, 0), &low, 0x123456);
    try std.testing.expectEqual(low.len + 1, posed);
}

// Anchor Z selects debris motion, plant footing, or shadow coverage with optional baked material coordinates.
pub const Vertex = extern struct { p: V, c: rl.Color, uv: rl.Vector2, anchor: [3]f32 = .{ 0, 0, 0 }, arm: f32 = 0, stem: [3]f16 = .{ 0, 0, 0 }, negative_reach: f16 = 0 };
comptime {
    // Bytewise comparisons require fully initialized vertices.
    std.debug.assert(@sizeOf(Vertex) == @offsetOf(Vertex, "negative_reach") + @sizeOf(f16));
}
const max_buffer_vertices: usize = std.math.maxInt(i32) / @sizeOf(Vertex);
pub const shadow_anchor_offset: f32 = 2;
pub const material_anchor_offset: f32 = 4;
pub const anchor_glsl =
    "const float shadowAnchorOffset = " ++ @import("render_target.zig").glslFloat(shadow_anchor_offset) ++ ";\n" ++
    "const float materialAnchorOffset = " ++ @import("render_target.zig").glslFloat(material_anchor_offset) ++ ";\n" ++
    "bool hasMaterialAnchor(float kind) { return kind >= materialAnchorOffset; }\n" ++
    "bool hasSurfaceMaterialAnchor(float kind) { return kind >= 0.5 * materialAnchorOffset; }\n";

pub fn shadowAnchor(opacity: f32) [3]f32 {
    return .{ 0, 0, shadow_anchor_offset + opacity };
}

// rlgl has no name for OpenGL's half float.
const gl_half_float = 0x140B;

fn bindVertexLayout() void {
    gl.rlSetVertexAttribute(gl.rl_default_shader_attrib_location_texcoord2, 3, gl.rl_float, false, @sizeOf(Vertex), @offsetOf(Vertex, "anchor"));
    gl.rlEnableVertexAttribute(gl.rl_default_shader_attrib_location_texcoord2);
    // Tangent's location: raylib's own batches leave it at zero.
    gl.rlSetVertexAttribute(gl.rl_default_shader_attrib_location_tangent, 1, gl.rl_float, false, @sizeOf(Vertex), @offsetOf(Vertex, "arm"));
    gl.rlEnableVertexAttribute(gl.rl_default_shader_attrib_location_tangent);
    gl.rlSetVertexAttribute(gl.rl_default_shader_attrib_location_normal, 4, gl_half_float, false, @sizeOf(Vertex), @offsetOf(Vertex, "stem"));
    gl.rlEnableVertexAttribute(gl.rl_default_shader_attrib_location_normal);
    gl.rlSetVertexAttribute(gl.rl_default_shader_attrib_location_position, 3, gl.rl_float, false, @sizeOf(Vertex), @offsetOf(Vertex, "p"));
    gl.rlEnableVertexAttribute(gl.rl_default_shader_attrib_location_position);
    gl.rlSetVertexAttribute(gl.rl_default_shader_attrib_location_texcoord, 2, gl.rl_float, false, @sizeOf(Vertex), @offsetOf(Vertex, "uv"));
    gl.rlEnableVertexAttribute(gl.rl_default_shader_attrib_location_texcoord);
    gl.rlSetVertexAttribute(gl.rl_default_shader_attrib_location_color, 4, gl.rl_unsigned_byte, true, @sizeOf(Vertex), @offsetOf(Vertex, "c"));
    gl.rlEnableVertexAttribute(gl.rl_default_shader_attrib_location_color);
}

pub const VertexArray = struct {
    vao: u32,
    vbo: u32,
    count: usize,

    pub fn deinit(array: VertexArray) void {
        gl.rlUnloadVertexArray(array.vao);
        gl.rlUnloadVertexBuffer(array.vbo);
    }

    pub fn fill(array: VertexArray, offset: usize, bytes: []const u8) void {
        std.debug.assert(offset + bytes.len <= array.count * @sizeOf(Vertex));
        gl.rlUpdateVertexBuffer(array.vbo, bytes.ptr, @intCast(bytes.len), @intCast(offset));
        gl.rlDisableVertexBuffer();
    }

    pub fn drawRuns(array: VertexArray, runs: anytype) void {
        var run = runs.next() orelse return;
        _ = gl.rlEnableVertexArray(array.vao);
        defer gl.rlDisableVertexArray();
        while (true) {
            std.debug.assert(run.first + run.count <= array.count);
            gl.rlDrawVertexArray(@intCast(run.first), @intCast(run.count));
            run = runs.next() orelse break;
        }
    }

    pub fn drawRange(array: VertexArray, shader: rl.Shader, texture: u32, first: usize, count: usize) void {
        _ = beginVertexArrays(shader, texture);
        defer endVertexArrays();
        array.drawBoundRange(first, count);
    }

    fn drawBoundRange(array: VertexArray, first: usize, count: usize) void {
        var one = Run.Once{ .run = .{ .first = first, .count = count } };
        array.drawRuns(&one);
    }
};

pub const Run = struct {
    first: usize,
    count: usize,

    pub const Once = struct {
        run: ?Run,

        pub fn next(o: *Once) ?Run {
            defer o.run = null;
            return o.run;
        }
    };
};

const buffer = struct {
    // The binding refuses the null data that reserves an empty buffer.
    extern "c" fn rlLoadVertexBuffer(data: ?*const anyopaque, size: c_int, dynamic: bool) c_uint;
};

pub fn loadVertexArray(vertices: ?[*]const Vertex, count: usize, dynamic: bool) !VertexArray {
    if (count > max_buffer_vertices) return error.VertexBufferTooLarge;
    const vao = gl.rlLoadVertexArray();
    if (vao == 0) return error.VertexArrayFailed;
    errdefer gl.rlUnloadVertexArray(vao);
    if (!gl.rlEnableVertexArray(vao)) return error.VertexArrayFailed;
    defer gl.rlDisableVertexArray();
    const vbo = buffer.rlLoadVertexBuffer(vertices, @intCast(count * @sizeOf(Vertex)), dynamic);
    if (vbo == 0) return error.VertexBufferFailed;
    defer gl.rlDisableVertexBuffer();
    bindVertexLayout();
    return .{ .vao = vao, .vbo = vbo, .count = count };
}

test "an oversized vertex buffer is refused before touching GL" {
    const vertex = [_]Vertex{.{ .p = .init(0, 0, 0), .c = .white, .uv = .init(0, 0) }};
    try std.testing.expectError(error.VertexBufferTooLarge, loadVertexArray(&vertex, max_buffer_vertices + 1, false));
}

pub fn beginVertexArrays(shader: rl.Shader, texture: u32) rl.Matrix {
    gl.rlDrawRenderBatchActive();
    gl.rlEnableShader(shader.id);
    const mvp = @import("render_target.zig").activeViewProjection();
    gl.rlSetUniformMatrix(shader.locs[@intFromEnum(rl.ShaderLocationIndex.matrix_mvp)], mvp);
    gl.rlActiveTextureSlot(0);
    gl.rlEnableTexture(texture);
    return mvp;
}

pub fn endVertexArrays() void {
    gl.rlDisableTexture();
    gl.rlDisableShader();
}

pub const ModelUniform = struct {
    location: i32,
    projection: ?rl.Matrix,

    pub fn init(shader: rl.Shader, projection: rl.Matrix, model: ?i32) ModelUniform {
        if (model) |location| return .{ .location = location, .projection = null };
        return .{ .location = shader.locs[@intFromEnum(rl.ShaderLocationIndex.matrix_mvp)], .projection = projection };
    }

    pub fn put(u: ModelUniform, model: rl.Matrix) void {
        gl.rlSetUniformMatrix(u.location, if (u.projection) |vp| rl.math.matrixMultiply(model, vp) else model);
    }

    pub fn reset(u: ModelUniform) void {
        gl.rlSetUniformMatrix(u.location, u.projection orelse rl.math.matrixIdentity());
    }
};

pub fn translucent(comptime draw: anytype, args: anytype) void {
    gl.rlDrawRenderBatchActive();
    gl.rlDisableDepthMask();
    @call(.auto, draw, args);
    gl.rlDrawRenderBatchActive();
    gl.rlEnableDepthMask();
}

const gl_color_writemask = 0x0C23;
extern var glad_glGetBooleanv: *const fn (u32, [*]u8) callconv(@import("render_target.zig").gl_callconv) void;

fn maskAlpha() [4]u8 {
    gl.rlDrawRenderBatchActive();
    var mask: [4]u8 = undefined;
    glad_glGetBooleanv(gl_color_writemask, &mask);
    gl.rlColorMask(mask[0] != 0, mask[1] != 0, mask[2] != 0, false);
    return mask;
}

fn restoreMask(mask: [4]u8) void {
    gl.rlDrawRenderBatchActive();
    gl.rlColorMask(mask[0] != 0, mask[1] != 0, mask[2] != 0, mask[3] != 0);
}

pub fn colorOnly(comptime draw: anytype, args: anytype) void {
    const mask = maskAlpha();
    @call(.auto, draw, args);
    restoreMask(mask);
}

pub fn translucentColor(comptime draw: anytype, args: anytype) void {
    const mask = maskAlpha();
    gl.rlDisableDepthMask();
    @call(.auto, draw, args);
    restoreMask(mask);
    gl.rlEnableDepthMask();
}

threadlocal var rest_build: Mesh = .{};

pub fn restLayout() *Mesh {
    return rest_build.start();
}

pub fn drape(mesh: *Mesh) void {
    mesh.out_of_memory = mesh.out_of_memory or rest_build.out_of_memory;
    if (mesh.out_of_memory) return;
    const rest = rest_build.vertices.items;
    std.debug.assert(rest.len == mesh.vertices.items.len);
    for (mesh.vertices.items, rest) |*posed, still| posed.uv = still.uv;
}

test "an incomplete rest pose fails the figure upload" {
    var mesh = Mesh{};
    restLayout().out_of_memory = true;
    defer _ = restLayout();
    drape(&mesh);
    try std.testing.expectError(error.OutOfMemory, mesh.upload());
}

pub fn expectPaintedOn(rest: []const Vertex, posed: []const Vertex) !void {
    try std.testing.expectEqual(rest.len, posed.len);
    var moved: usize = 0;
    for (rest, posed) |a, b| {
        try std.testing.expectEqual(a.uv, b.uv);
        moved += @intFromBool(rl.math.vector3Distance(a.p, b.p) > 0.02);
    }
    try std.testing.expect(moved > rest.len / 10);
}

fn nextFitting(comptime Pose: type, poses: *[]const ?Pose) ?wardrobe.Fitting {
    while (poses.len > 0) {
        const head = poses.*[0];
        poses.* = poses.*[1..];
        if (head) |pose| return pose.fitting;
    }
    return null;
}

fn sameFittings(comptime Pose: type, a: []const ?Pose, b: []const ?Pose) bool {
    var left = a;
    var right = b;
    while (nextFitting(Pose, &left)) |fitting| {
        if (!std.meta.eql(fitting, nextFitting(Pose, &right) orelse return false)) return false;
    }
    return nextFitting(Pose, &right) == null;
}

fn atRest(pose: anytype) @TypeOf(pose) {
    var rest = @TypeOf(pose){ .pos = pose.pos, .yaw = pose.yaw };
    inline for (.{ "scale", "shade", "warmth", "fitting" }) |trait| {
        if (@hasField(@TypeOf(pose), trait)) @field(rest, trait) = @field(pose, trait);
    }
    return rest;
}

// Fixed vertex counts per pose let the shared rest layout track only material bands.
pub fn appendCrowd(comptime Pose: type, poses: []const ?Pose, previous: ?[]const ?Pose, mesh: *Mesh) void {
    for (poses) |optional| if (optional) |pose| pose.append(mesh);
    const key = Mesh.LayoutKey{ .shape = Pose.layout };
    if (previous) |prior| if (sameFittings(Pose, prior, poses) and mesh.drapeCached(key)) return;
    const rest = restLayout();
    for (poses) |optional| if (optional) |pose| atRest(pose).append(rest);
    mesh.cacheDrape(key);
}

pub const FoeLook = struct { flash: bool = false, tell: bool = false };

pub const Mesh = struct {
    pub const LayoutKey = struct {
        shape: union(enum) {
            hero,
            pib,
            golem,
            bloat_core,
            bloat_membrane,
            flock,
            dragonflies,
            rats,
            squirrels,
            crabs,
            campers,
            quayside_scavenger,
            bandit: struct { breed: @import("bandit.zig").Breed, lit: bool },
            fungal_brawler: struct { breed: @import("fungal_brawler.zig").Breed, seed: u64, recipe: @import("generation.zig").FungalBrawler },
        },
        gear: [2]?@import("progression.zig").Item = @splat(null),
        lantern: bool = false,
        fitting: wardrobe.Fitting = .{},
        flash: bool = false,
    };

    vertices: std.ArrayListUnmanaged(Vertex) = .{},
    rest_uvs: std.ArrayListUnmanaged(rl.Vector2) = .{},
    layout_key: ?LayoutKey = null,
    pen: rl.Color = .white,
    array: ?VertexArray = null,
    uploaded: usize = 0,
    out_of_memory: bool = false,

    pub fn start(m: *Mesh) *Mesh {
        m.vertices.clearRetainingCapacity();
        m.out_of_memory = false;
        return m;
    }

    pub fn tint(m: *Mesh, c: u24, alpha: u8) void {
        m.pen = wardrobe.hexColor(c, alpha);
    }

    pub fn dress(m: *Mesh, key: LayoutKey, context: anytype, comptime emit: fn (@TypeOf(context), *Mesh, bool) void) void {
        emit(context, m.start(), false);
        if (m.drapeCached(key)) return;
        emit(context, restLayout(), true);
        m.cacheDrape(key);
    }

    pub fn drapeCached(m: *Mesh, key: LayoutKey) bool {
        if (m.out_of_memory) return true;
        const cached = m.layout_key orelse return false;
        if (!std.meta.eql(key, cached) or m.rest_uvs.items.len != m.vertices.items.len) return false;
        for (m.vertices.items, m.rest_uvs.items) |*posed, cached_uv| posed.uv = cached_uv;
        return true;
    }

    pub fn cacheDrape(m: *Mesh, key: LayoutKey) void {
        drape(m);
        if (m.out_of_memory) return;
        m.rest_uvs.resize(std.heap.page_allocator, m.vertices.items.len) catch {
            m.layout_key = null;
            return;
        };
        for (m.rest_uvs.items, m.vertices.items) |*cached_uv, posed| cached_uv.* = posed.uv;
        m.layout_key = key;
    }

    pub fn vertex(m: *Mesh, t: rl.Vector2, p: V) void {
        m.anchoredVertex(t, p, .{ 0, 0, 0 });
    }

    pub fn patternedVertex(m: *Mesh, t: rl.Vector2, p: V, pattern: rl.Vector2, shadow_opacity: u8) void {
        m.anchoredVertex(t, p, .{ pattern.x, pattern.y, material_anchor_offset + calc.fromByte(shadow_opacity) });
    }

    pub fn foggedVertex(m: *Mesh, t: rl.Vector2, p: V, fog: rl.Vector2, shadow_opacity: u8) void {
        m.anchoredVertex(t, p, .{ fog.x, fog.y, shadow_anchor_offset + calc.fromByte(shadow_opacity) });
    }

    fn anchoredVertex(m: *Mesh, t: rl.Vector2, p: V, anchor: [3]f32) void {
        m.appendVertices(&.{.{ .p = p, .c = m.pen, .uv = t, .anchor = anchor }});
    }

    pub fn appendVertices(m: *Mesh, vertices: []const Vertex) void {
        m.vertices.appendSlice(std.heap.page_allocator, vertices) catch {
            m.out_of_memory = true;
        };
    }

    pub fn feed(m: *const Mesh, sink: anytype) void {
        if (m.out_of_memory) {
            if (comptime std.meta.hasMethod(@TypeOf(sink), "outOfMemory")) sink.outOfMemory();
            return;
        }
        var triangles = std.mem.window(Vertex, m.vertices.items, 3, 3);
        while (triangles.next()) |tri| {
            sink.face(wardrobe.partAt(tri[0].uv.x).?, tri[0].p, tri[1].p, tri[2].p, tri[0].c);
            if (comptime std.meta.hasMethod(@TypeOf(sink), "inheritMotion")) sink.inheritMotion(tri);
        }
    }

    pub fn upload(m: *Mesh) !void {
        m.uploaded = 0;
        if (m.out_of_memory) return error.OutOfMemory;
        const count = m.vertices.items.len;
        if (count == 0) return;
        if (count > max_buffer_vertices) return error.VertexBufferTooLarge;
        if (m.array == null or count > m.array.?.count) {
            const capacity = @min(max_buffer_vertices, count + count / 2);
            try m.vertices.ensureTotalCapacity(std.heap.page_allocator, capacity);
            if (m.array) |array| array.deinit();
            m.array = null;
            m.array = try loadVertexArray(m.vertices.items.ptr, capacity, true);
        } else gl.rlUpdateVertexBuffer(m.array.?.vbo, m.vertices.items.ptr, @intCast(count * @sizeOf(Vertex)), 0);
        m.uploaded = count;
    }

    pub fn deinit(m: *Mesh) void {
        if (m.array) |array| array.deinit();
        m.rest_uvs.deinit(std.heap.page_allocator);
        m.vertices.deinit(std.heap.page_allocator);
    }

    pub fn draw(m: *const Mesh, shader: rl.Shader, texture: u32) void {
        if (m.uploaded == 0) return;
        m.array.?.drawRange(shader, texture, 0, m.uploaded);
    }

    pub fn drawBound(m: *const Mesh) void {
        if (m.uploaded == 0) return;
        m.array.?.drawBoundRange(0, m.uploaded);
    }
};
