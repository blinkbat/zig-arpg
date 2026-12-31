const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;

pub const zero = v(0, 0, 0);

pub fn validText(text: []const u8) bool {
    return std.mem.indexOfScalar(u8, text, 0) == null and std.unicode.utf8ValidateSlice(text);
}

pub fn charStart(bytes: []const u8, i: usize) usize {
    var at = i;
    while (at > 0 and at < bytes.len and bytes[at] & 0xc0 == 0x80) at -= 1;
    return at;
}

pub fn fadeToward(value: f32, on: bool, step: f32) f32 {
    return approach(value, if (on) 1 else 0, step, step);
}

pub fn charLen(first: u8) usize {
    return std.unicode.utf8ByteSequenceLength(first) catch 1;
}

pub fn wholeCharsLen(bytes: []const u8) usize {
    if (bytes.len == 0) return 0;
    const last = charStart(bytes, bytes.len - 1);
    return if (last + charLen(bytes[last]) > bytes.len) last else bytes.len;
}

test "a cut buffer keeps only whole characters" {
    try std.testing.expectEqual(@as(usize, 2), wholeCharsLen("ab\xc3"));
    try std.testing.expectEqual(@as(usize, 1), wholeCharsLen("a\xe2\x82"));
    try std.testing.expectEqual(@as(usize, 3), wholeCharsLen("a\xc3\xa9"));
    try std.testing.expectEqual(@as(usize, 0), wholeCharsLen(""));
}

pub fn sameItems(comptime T: type, a: []const T, b: []const T) bool {
    if (a.len != b.len) return false;
    for (a, b) |*x, *y| if (!std.meta.eql(x.*, y.*)) return false;
    return true;
}

pub fn ramp(t: f32, lo: f32, hi: f32) f32 {
    return std.math.clamp((t - lo) / (hi - lo), 0, 1);
}

pub fn ease(t: f32, lo: f32, hi: f32) f32 {
    const u = ramp(t, lo, hi);
    return u * u * (3 - 2 * u);
}

pub fn number(i: usize) f32 {
    return @floatFromInt(i);
}

pub fn toByte(unit: f32) u8 {
    return @intFromFloat(@round(255 * std.math.clamp(unit, 0, 1)));
}

pub fn opaqueColor(rgb: V) @import("raylib").Color {
    return .init(toByte(rgb.x), toByte(rgb.y), toByte(rgb.z), 255);
}

pub fn fadeByte(n: u8, k: f32) u8 {
    return toByte(fromByte(n) * k);
}

pub fn fromByte(n: u8) f32 {
    return @as(f32, @floatFromInt(n)) / 255;
}

// The golden-ratio increment that decorrelates derived seeds.
pub const seed_mix: u64 = 0x9e3779b97f4a7c15;
pub const golden_angle: f32 = 2.39996;

pub fn goldenTurn(phase: f32, i: usize) f32 {
    return phase + @as(f32, @floatFromInt(i)) * golden_angle;
}

// A stable pseudo-random fraction in [0, 1) for an index.
pub fn scatter(i: usize) f32 {
    const x = @sin(@as(f32, @floatFromInt(i)) * 12.9898 + 4.1) * 437.5453;
    return x - @floor(x);
}

pub fn between(r: std.Random, lo: f32, hi: f32) f32 {
    return lo + r.float(f32) * (hi - lo);
}

pub fn pick(r: std.Random, range: [2]f32) f32 {
    return between(r, range[0], range[1]);
}

// Yaw 0 faces +Z and turns toward +X; pitch raises toward +Y.
pub const Frame = struct { forward: V, right: V, up: V };

pub fn frame(yaw: f32, pitch: f32) Frame {
    const sy = @sin(yaw);
    const cy = @cos(yaw);
    const sp = @sin(pitch);
    const cp = @cos(pitch);
    return .{ .forward = v(sy * cp, sp, cy * cp), .right = v(cy, 0, -sy), .up = v(-sy * sp, cp, -cy * sp) };
}

pub fn arch(t: f32) f32 {
    return @sin(t * std.math.pi);
}

pub fn parabola(t: f32) f32 {
    return 4 * t * (1 - t);
}

pub fn window(t: f32, rise_start: f32, rise_end: f32, fall_start: f32, fall_end: f32) f32 {
    return ease(t, rise_start, rise_end) * (1 - ease(t, fall_start, fall_end));
}

pub fn plunge(t: f32, from: f32) f32 {
    const u = ramp(t, from, 1);
    return u * u;
}

pub fn wrapStep(i: usize, len: usize, forward: bool) usize {
    return (i + (if (forward) @as(usize, 1) else len - 1)) % len;
}

pub fn cycle(comptime T: type, current: T, forward: bool) T {
    return stepIn(T, std.enums.values(T), current, forward);
}

pub fn stepIn(comptime T: type, items: []const T, current: T, forward: bool) T {
    const i = std.mem.indexOfScalar(T, items, current) orelse 0;
    return items[wrapStep(i, items.len, forward)];
}

pub fn approach(value: f32, target: f32, down: f32, up: f32) f32 {
    return value + std.math.clamp(target - value, -down, up);
}

pub fn dirXZ(from: V, to: V) V {
    const d = distXZ(from, to);
    return if (d < 0.00001) v(0, 0, 0) else v((to.x - from.x) / d, 0, (to.z - from.z) / d);
}

pub fn directionOrFacing(direction: V, fallback: V) V {
    const length = lengthXZ(direction);
    return if (length > 0.08) v(direction.x / length, 0, direction.z / length) else fallback;
}

pub fn faceToward(from: V, to: V, fallback: V) V {
    return directionOrFacing(dirXZ(from, to), fallback);
}

pub fn offsetXZ(p: V, dir: V, distance: f32) V {
    return v(p.x + dir.x * distance, p.y, p.z + dir.z * distance);
}

// A quarter turn of `d` to its left on the ground, opposite `frame().right`.
pub fn leftXZ(d: V) V {
    return v(-d.z, 0, d.x);
}

pub fn rightXZ(d: V) V {
    return v(d.z, 0, -d.x);
}

pub fn heading(yaw: f32, pitch: f32) V {
    return frame(yaw, pitch).forward;
}

pub fn randomHeading(r: std.Random) V {
    return heading(r.float(f32) * std.math.tau, 0);
}

pub fn yawOf(d: V) f32 {
    return std.math.atan2(d.x, d.z);
}

pub fn wrapAngle(angle: f32) f32 {
    return std.math.atan2(@sin(angle), @cos(angle));
}

pub fn turnYaw(yaw: f32, target: f32, max_turn: f32) f32 {
    return wrapAngle(yaw + std.math.clamp(wrapAngle(target - yaw), -max_turn, max_turn));
}

pub fn yawPitch(d: V) struct { yaw: f32, pitch: f32 } {
    return .{ .yaw = yawOf(d), .pitch = std.math.atan2(d.y, lengthXZ(d)) };
}

pub fn distSquaredXZ(a: V, b: V) f32 {
    const dx = a.x - b.x;
    const dz = a.z - b.z;
    return dx * dx + dz * dz;
}

pub fn distXZ(a: V, b: V) f32 {
    return @sqrt(distSquaredXZ(a, b));
}

pub fn crossXZ(a: V, b: V) f32 {
    return a.x * b.z - a.z * b.x;
}

pub fn lengthXZ(p: V) f32 {
    return @sqrt(p.x * p.x + p.z * p.z);
}

pub fn dotXZ(a: V, b: V) f32 {
    return a.x * b.x + a.z * b.z;
}

pub fn angleXZ(from: V, to: V) f32 {
    return std.math.atan2(from.x * to.z - from.z * to.x, from.x * to.x + from.z * to.z);
}

pub fn turnShare(from: V, to: V, share: f32) V {
    return turnToward(from, to, @abs(angleXZ(from, to)) * share);
}

pub fn turnToward(from: V, to: V, max_turn: f32) V {
    const angle = angleXZ(from, to);
    if (@abs(angle) <= max_turn) return to;
    const turn = std.math.clamp(angle, -max_turn, max_turn);
    const turned = Rotation.of(-turn).yaw(from);
    return v(turned.x, 0, turned.z);
}

pub fn apothem(sides: comptime_int) f32 {
    return @cos(@as(f32, std.math.pi) / sides);
}

pub fn descends(direction: V) bool {
    return direction.y <= -0.0001;
}

// Degrees from +Z. Quarter turns are exact.
pub const Turn = struct {
    c: f32 = 1,
    s: f32 = 0,

    pub fn of(degrees: f32) Turn {
        const wrapped = @rem(degrees, 360);
        const quarters = wrapped / 90;
        if (quarters == @round(quarters)) {
            const q: i32 = @mod(@as(i32, @intFromFloat(quarters)), 4);
            return switch (q) {
                0 => .{ .c = 1, .s = 0 },
                1 => .{ .c = 0, .s = 1 },
                2 => .{ .c = -1, .s = 0 },
                else => .{ .c = 0, .s = -1 },
            };
        }
        const r = std.math.degreesToRadians(wrapped);
        return .{ .c = @cos(r), .s = @sin(r) };
    }

    // Local x runs along (c, -s) and local z along (s, c).
    pub fn apply(t: Turn, lx: f32, lz: f32) @import("raylib").Vector2 {
        return .init(t.c * lx + t.s * lz, -t.s * lx + t.c * lz);
    }

    pub fn undo(t: Turn, dx: f32, dz: f32) @import("raylib").Vector2 {
        return .init(t.c * dx - t.s * dz, t.s * dx + t.c * dz);
    }

    pub fn forward(t: Turn) @import("raylib").Vector2 {
        return t.apply(0, 1);
    }

    pub fn yawFacing(dx: f32, dz: f32) f32 {
        const degrees = std.math.radiansToDegrees(std.math.atan2(@as(f64, dx), @as(f64, dz)));
        return @floatCast(@mod(degrees, 360));
    }
};

pub const Rotation = struct {
    s: f32 = 0,
    c: f32 = 1,

    pub fn of(angle: f32) Rotation {
        return .{ .s = @sin(angle), .c = @cos(angle) };
    }

    pub fn radians(r: Rotation) f32 {
        return std.math.atan2(r.s, r.c);
    }

    pub fn pitchAbout(r: Rotation, a: V, pivot_y: f32) V {
        const h = a.y - pivot_y;
        return v(a.x, h * r.c - a.z * r.s + pivot_y, h * r.s + a.z * r.c);
    }

    pub fn rollAbout(r: Rotation, a: V, pivot_y: f32) V {
        const h = a.y - pivot_y;
        return v(a.x * r.c - h * r.s, a.x * r.s + h * r.c + pivot_y, a.z);
    }

    pub fn yaw(r: Rotation, a: V) V {
        const turned = Turn.apply(.{ .c = r.c, .s = r.s }, a.x, a.z);
        return v(turned.x, a.y, turned.y);
    }
};

pub fn heightT(from: V, direction: V, y: f32) f32 {
    return (y - from.y) / direction.y;
}

pub fn heightHit(from: V, direction: V, y: f32) ?V {
    if (!descends(direction) or from.y < y) return null;
    const t = heightT(from, direction, y);
    return v(from.x + direction.x * t, y, from.z + direction.z * t);
}

pub fn closestPointXZ(a: V, b: V, point: V, lo: f32, hi: f32) V {
    const dx = b.x - a.x;
    const dz = b.z - a.z;
    const dot = (point.x - a.x) * dx + (point.z - a.z) * dz;
    const t = std.math.clamp(dot / @max(1e-12, dx * dx + dz * dz), lo, hi);
    return v(a.x + t * dx, a.y + t * (b.y - a.y), a.z + t * dz);
}

fn segmentGapSquaredXZ(a: V, b: V, target: V) f32 {
    return distSquaredXZ(closestPointXZ(a, b, target, 0, 1), target);
}

pub fn segmentReachesXZ(a: V, b: V, target: V, radius: f32) bool {
    return segmentGapSquaredXZ(a, b, target) <= radius * radius;
}

pub fn segmentCrossesXZ(a: V, b: V, target: V, radius: f32) bool {
    return segmentGapSquaredXZ(a, b, target) < radius * radius;
}

test "a descending ray hits a plane below its start and misses one above it" {
    const hit = heightHit(v(0, 10, 0), v(0.6, -0.8, 0), 2).?;
    try std.testing.expectApproxEqAbs(@as(f32, 6), hit.x, 1e-5);
    try std.testing.expect(heightHit(v(0, 1, 0), v(0.6, -0.8, 0), 2) == null);
}
