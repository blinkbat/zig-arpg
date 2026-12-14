const std = @import("std");
const rl = @import("raylib");
const P = rl.Vector2;
const V = rl.Vector3;
const p = P.init;
const Lean = @import("trunks.zig").Lean;
pub const floor_y: f32 = -0.015;
pub const body_height: f32 = 1.8;

pub fn bodyBand(feet: f32, lift: f32) [2]f32 {
    return .{ floor_y + feet - lift, body_height + feet - lift };
}
pub const max_stones: usize = @max(2 * (1 + arch_shaft_rows + 1) + voussoirs, 4 + 3 * pier_drums, wall_stone_count);
const arch_shaft_rows = 4;
const wall_courses = [_]struct { end: f32, stones: usize }{
    .{ .end = 1, .stones = 4 },
    .{ .end = 0.92, .stones = 3 },
    .{ .end = 0.53, .stones = 3 },
    .{ .end = 0.08, .stones = 2 },
    .{ .end = -0.39, .stones = 1 },
};
const wall_stone_count = count: {
    var n: usize = 0;
    for (wall_courses) |course| n += course.stones;
    break :count n;
};
pub const voussoirs = 9;
const keystone = voussoirs / 2;
// The voussoirs over the right post, which falls once they are all missing.
const right_half = voussoirs - 1 - keystone;
const chipped_voussoirs = [_]usize{ 2, 7 };
pub const tones = [_]u24{ 0x939383, 0x878b7d, 0x969386, 0x808777, 0xa09a89, 0x929489, 0x899182, 0x989688, 0x828779, 0x9c9989, 0x8b887c };

// Yaw in degrees as the cosine and sine of the turn; 0 faces +Z. Quarter turns are exact.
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
    pub fn apply(t: Turn, lx: f32, lz: f32) P {
        return p(t.c * lx + t.s * lz, -t.s * lx + t.c * lz);
    }

    pub fn undo(t: Turn, dx: f32, dz: f32) P {
        return p(t.c * dx - t.s * dz, t.s * dx + t.c * dz);
    }

    pub fn forward(t: Turn) P {
        return t.apply(0, 1);
    }

    pub fn yawFacing(dx: f32, dz: f32) f32 {
        const degrees = std.math.radiansToDegrees(std.math.atan2(@as(f64, dx), @as(f64, dz)));
        return @floatCast(@mod(degrees, 360));
    }
};

// A box standing on the floor: half extents `w` along its own x and `d` along its own z.
pub const Block = struct {
    x: f32,
    z: f32,
    w: f32,
    d: f32,
    top: f32,
    turn: Turn = .{},
    bottom: f32 = floor_y,

    pub fn local(b: Block, x: f32, z: f32) P {
        return b.turn.undo(x - b.x, z - b.z);
    }

    pub fn world(b: Block, lx: f32, lz: f32) P {
        const o = b.turn.apply(lx, lz);
        return p(b.x + o.x, b.z + o.y);
    }

    pub fn contains(b: Block, x: f32, z: f32) bool {
        const l = b.local(x, z);
        return @abs(l.x) <= b.w and @abs(l.y) <= b.d;
    }

    pub fn near(b: Block, x: f32, z: f32, pad: f32) bool {
        return @abs(x - b.x) < b.extentX() + pad and @abs(z - b.z) < b.extentZ() + pad;
    }

    pub fn within(b: Block, x: f32, z: f32, pad: f32) bool {
        if (!b.near(x, z, pad)) return false;
        const l = b.local(x, z);
        return @abs(l.x) < b.w + pad and @abs(l.y) < b.d + pad;
    }

    pub fn extentX(b: Block) f32 {
        return @abs(b.turn.c) * b.w + @abs(b.turn.s) * b.d;
    }

    pub fn extentZ(b: Block) f32 {
        return @abs(b.turn.s) * b.w + @abs(b.turn.c) * b.d;
    }

    pub fn tilted(b: Block, foot: P, height: f32, lean: Lean) Prism {
        var prism = Prism{ .origin = foot, .turn = b.turn, .vertices = undefined };
        const corners = [_]P{ b.world(-b.w, -b.d), b.world(b.w, -b.d), b.world(b.w, b.d), b.world(-b.w, b.d) };
        for (corners, 0..) |corner, i| {
            for ([_]f32{ b.bottom, b.top }, 0..) |y, side| {
                prism.vertices[side * 4 + i] = tiltPoint(foot, height, lean, V.init(corner.x, y, corner.y));
            }
        }
        return prism;
    }
};

fn tiltPoint(foot: P, height: f32, lean: Lean, point: V) V {
    if (lean.angle == 0) return point;
    const offset = lean.apply(V.init(point.x - foot.x, point.y - height, point.z - foot.y));
    return V.init(foot.x + offset.x, height + offset.y, foot.y + offset.z);
}

pub const Prism = struct {
    origin: P,
    turn: Turn,
    vertices: [8]V,

    pub fn band(prism: Prism, low: f32, high: f32) ?Block {
        const Range = struct {
            min: P = p(std.math.inf(f32), std.math.inf(f32)),
            max: P = p(-std.math.inf(f32), -std.math.inf(f32)),

            fn include(range: *@This(), shape: *const Prism, at: V) void {
                const local = shape.turn.undo(at.x - shape.origin.x, at.z - shape.origin.y);
                range.min = p(@min(range.min.x, local.x), @min(range.min.y, local.y));
                range.max = p(@max(range.max.x, local.x), @max(range.max.y, local.y));
            }

            fn edge(range: *@This(), shape: *const Prism, a: V, b: V, y: f32) void {
                if ((a.y < y) == (b.y < y)) return;
                range.include(shape, rl.math.vector3Lerp(a, b, (y - a.y) / (b.y - a.y)));
            }
        };
        var range = Range{};
        var bottom = std.math.inf(f32);
        var top = -bottom;
        for (prism.vertices, 0..) |a, i| {
            bottom = @min(bottom, a.y);
            top = @max(top, a.y);
            if (a.y >= low and a.y <= high) range.include(&prism, a);
            const next = prism.vertices[(i & 4) + (i + 1) % 4];
            for ([_]f32{ low, high }) |y| {
                range.edge(&prism, a, next, y);
                if (i < 4) range.edge(&prism, a, prism.vertices[i + 4], y);
            }
        }
        if (bottom > high or top <= low or range.min.x >= range.max.x or range.min.y >= range.max.y) return null;
        const center = prism.turn.apply((range.min.x + range.max.x) / 2, (range.min.y + range.max.y) / 2);
        return .{
            .x = prism.origin.x + center.x,
            .z = prism.origin.y + center.y,
            .w = (range.max.x - range.min.x) / 2,
            .d = (range.max.y - range.min.y) / 2,
            .top = top,
            .bottom = bottom,
            .turn = prism.turn,
        };
    }

    pub fn bounds(prism: Prism) Block {
        return prism.band(-std.math.inf(f32), std.math.inf(f32)).?;
    }
};

// A cut stone is a convex elevation extruded between two parallel wall faces, in its ruin's frame.
pub const Stone = struct {
    profile: [4]P,
    across: f32,
    depth: f32,
    origin: P,
    turn: Turn,
    tone: u8,

    pub fn vertex(s: Stone, point: P, side: f32) V {
        const o = s.turn.apply(point.x, s.across + side * s.depth);
        return V.init(s.origin.x + o.x, point.y, s.origin.y + o.y);
    }

    // World x/z into the stone's elevation axis and its offset from the wall's center plane.
    pub fn local(s: Stone, x: f32, z: f32) struct { along: f32, across: f32 } {
        const l = s.turn.undo(x - s.origin.x, z - s.origin.y);
        return .{ .along = l.x, .across = l.y - s.across };
    }

    pub fn localFootprint(s: Stone, ceiling: f32) ?Block {
        return s.localBand(floor_y, ceiling);
    }

    pub fn localBand(s: Stone, bottom: f32, ceiling: f32) ?Block {
        var lo = std.math.inf(f32);
        var hi = -lo;
        var top = floor_y;
        for (s.profile, 0..) |a, i| {
            const b = s.profile[(i + 1) % s.profile.len];
            top = @max(top, a.y);
            if (a.y >= bottom and a.y <= ceiling) {
                lo = @min(lo, a.x);
                hi = @max(hi, a.x);
            }
            for ([_]f32{ bottom, ceiling }) |edge| {
                if ((a.y < edge) != (b.y < edge)) {
                    const x = std.math.lerp(a.x, b.x, (edge - a.y) / (b.y - a.y));
                    lo = @min(lo, x);
                    hi = @max(hi, x);
                }
            }
        }
        if (hi <= lo or top <= bottom) return null;
        return .{ .x = (lo + hi) / 2, .z = s.across, .w = (hi - lo) / 2, .d = s.depth, .top = top };
    }

    pub fn footprint(s: Stone, ceiling: f32) ?Block {
        return s.place(s.localFootprint(ceiling) orelse return null);
    }

    pub fn place(s: Stone, local_box: Block) Block {
        const o = s.turn.apply(local_box.x, local_box.z);
        return .{ .x = s.origin.x + o.x, .z = s.origin.y + o.y, .w = local_box.w, .d = local_box.d, .top = local_box.top, .turn = s.turn };
    }
};

pub const Kind = enum { arch, pier, wall };
pub const Site = struct {
    x: f32,
    z: f32,
    // Half-length along the run and half-thickness through the wall.
    w: f32,
    d: f32,
    top: f32,
    kind: Kind,
    yaw: f32 = 0,
    mirror: bool = false,
    missing: usize = 0,
    // Raises the built stones; `Fabric.build` stays on the floor and callers shift by it.
    lift: f32 = 0,
    lean: Lean = .{},

    pub fn bounds(s: Site) Block {
        return .{ .x = s.x, .z = s.z, .w = s.w, .d = s.d, .top = s.top, .turn = .of(s.yaw) };
    }

    pub fn pose(s: Site, point: V) V {
        const at = tiltPoint(p(s.x, s.z), floor_y, s.lean, point);
        return V.init(at.x, at.y + s.lift, at.z);
    }

    pub fn unpose(s: Site, point: V) V {
        var inverse = s.lean;
        inverse.angle = -inverse.angle;
        return tiltPoint(p(s.x, s.z), floor_y, inverse, V.init(point.x, point.y - s.lift, point.z));
    }

    pub fn prism(s: Site, stone: Stone) Prism {
        var shape = Prism{ .origin = p(s.x, s.z), .turn = stone.turn, .vertices = undefined };
        for (stone.profile, 0..) |point, i| {
            shape.vertices[i] = s.pose(stone.vertex(point, -1));
            shape.vertices[i + 4] = s.pose(stone.vertex(point, 1));
        }
        return shape;
    }

    pub fn bodyBox(s: Site, stone: Stone, feet: f32) ?Block {
        if (s.lean.angle != 0) {
            const low, const high = bodyBand(feet, 0);
            return s.prism(stone).band(low, high);
        }
        const low, const high = bodyBand(feet, s.lift);
        return stone.place(stone.localBand(low, high) orelse return null);
    }
};
const arch_inner: f32 = 0.61;
const arch_outer: f32 = 0.94;

pub fn archPost(w: f32) f32 {
    return w * (arch_inner + arch_outer) / 2;
}
// Course heights: the arch's in metres, the pier's as fractions of its height.
const arch_plinth = 0.19;
const arch_impost = 0.16;
const pier_base = 0.11;
const pier_plinth = 0.19;
const pier_drum = 0.166;
const pier_drums = 4;
const pier_capital = 0.92;
// Below this springing height the shaft courses invert.
const arch_min_spring: f32 = 0.55;

pub fn archMinTop(w: f32) f32 {
    return floor_y + w * arch_outer + arch_min_spring;
}

pub const Fabric = struct {
    stones: [max_stones]Stone = undefined,
    count: usize = 0,

    fn add(f: *Fabric, site: Site, points: [4]P, depth: f32) void {
        var profile = points;
        for (&profile, 0..) |*q, i| {
            const a = points[if (site.mirror) points.len - 1 - i else i];
            q.* = p(if (site.mirror) -a.x else a.x, floor_y + a.y);
        }
        f.stones[f.count] = .{ .profile = profile, .across = 0, .depth = depth, .origin = p(site.x, site.z), .turn = .of(site.yaw), .tone = @intCast((f.count * 13 + f.count / 3 * 7) % tones.len) };
        f.count += 1;
    }

    fn course(f: *Fabric, s: Site, x: f32, w: f32, y: f32, top: f32, d: f32, break_y: f32) void {
        f.add(s, .{ p(x - w, y), p(x + w, y), p(x + w, top - @min(break_y, 0.8 * (top - y))), p(x - w, top) }, d);
    }

    pub fn build(s: Site) Fabric {
        var f = Fabric{};
        const span = s.w;
        const d = s.d;
        const h = s.top - floor_y;
        switch (s.kind) {
            .arch => {
                const inner = span * arch_inner;
                const outer = span * arch_outer;
                const spring = h - outer;
                const post = archPost(span);
                const shaft = (outer - inner) / 2;
                const shaft_height = spring - (arch_plinth + arch_impost);
                for ([_]f32{ -post, post }, 0..) |x, side| {
                    f.course(s, x, span - post, 0, arch_plinth, d, 0);
                    const broken = side == 1 and s.missing >= right_half;
                    for (0..arch_shaft_rows) |row| {
                        const y = arch_plinth + shaft_height * number(row) / arch_shaft_rows;
                        if (broken and row > 1) break;
                        f.course(s, x, shaft, y, y + shaft_height / arch_shaft_rows, d * 0.81, if (broken and row == 1) 0.12 else 0);
                    }
                    if (!broken) f.course(s, x, span - post, spring - arch_impost, spring, d, 0);
                }
                const laid = voussoirs -| s.missing;
                for (0..laid) |i| {
                    const a = std.math.pi * number(i) / voussoirs;
                    const b = std.math.pi * number(i + 1) / voussoirs;
                    const crown: f32 = if (i == keystone) 0.06 else 0;
                    const max_chip = 0.8 * (outer + crown - inner);
                    const chip_a: f32 = if (std.mem.indexOfScalar(usize, &chipped_voussoirs, i) != null) 0.13 else 0.025 * number(i % 3);
                    const chip_b: f32 = if (i + 1 == laid and s.missing > 0) 0.23 else 0.031 * number((i + 1) % 3);
                    const outer_a = outer + crown - @min(max_chip, chip_a);
                    const outer_b = outer + crown - @min(max_chip, chip_b);
                    f.add(s, .{ p(-inner * @cos(a), spring + inner * @sin(a)), p(-inner * @cos(b), spring + inner * @sin(b)), p(-outer_b * @cos(b), spring + outer_b * @sin(b)), p(-outer_a * @cos(a), spring + outer_a * @sin(a)) }, d * (if (i == keystone) @as(f32, 0.97) else 0.87));
                }
                if (s.missing > 0) {
                    const reach = 0.65;
                    const fit = @min(1, span / reach);
                    f.add(s, .{ p(0.12 * fit, 0), p(reach * fit, 0), p(0.58 * fit, 0.33), p(0.21 * fit, 0.45) }, d * 0.74);
                }
            },
            .pier => {
                f.course(s, 0, span, 0, h * pier_base, d, 0);
                f.course(s, 0, span * 0.91, h * pier_base, h * pier_plinth, d * 0.91, 0);
                for (0..pier_drums) |row| {
                    const y = h * (pier_plinth + pier_drum * number(row));
                    f.course(s, 0, span * 0.71, y, y + h * pier_drum, d * 0.71, 0);
                    for ([_]f32{ -0.47, 0.47 }) |flute| {
                        f.course(s, span * flute, span * 0.103, y, y + h * pier_drum, d * 0.83, 0);
                    }
                }
                f.course(s, 0, span * 0.84, h * (pier_plinth + pier_drum * pier_drums), h * pier_capital, d * 0.84, 0);
                f.course(s, -span * 0.28, span * 0.58, h * pier_capital, h, d * 0.86, h * 0.06);
            },
            .wall => {
                for (wall_courses, 0..) |course_spec, row| {
                    const n = course_spec.stones;
                    const lo = -span + (if (row == wall_courses.len - 1) 0.09 else @as(f32, 0));
                    const hi = span * course_spec.end;
                    var left = lo;
                    // Under half a stone each way, so neighbouring joints never cross on a short wall.
                    const jitter = @min(0.09, 0.45 * (hi - lo) / number(n));
                    for (0..n) |i| {
                        const frac = number(i + 1) / number(n);
                        const right = if (i + 1 == n) hi else std.math.lerp(lo, hi, frac) + jitter * @sin(number(row * 7 + i * 3));
                        const depth = if (row == 0) d else d * (0.90 + 0.07 * @cos(number(i * 3 + row)));
                        f.course(s, (left + right) / 2, (right - left) / 2, h * number(row) / wall_courses.len, h * number(row + 1) / wall_courses.len, depth, if (i + 1 == n) h * 0.075 else 0);
                        left = right;
                    }
                }
            },
        }
        return f;
    }
};

pub fn number(i: anytype) f32 {
    return @floatFromInt(i);
}

test "large yaw values retain the angle within their last turn" {
    try std.testing.expectEqual(Turn.of(280), Turn.of(1_000_000_000));
    try std.testing.expectEqual(Turn.of(-280), Turn.of(-1_000_000_000));
}

test "the largest ruin's stones exactly fill the fabric" {
    const world = @import("world.zig");
    var largest: usize = 0;
    inline for (comptime std.enums.values(Kind)) |kind| for (0..world.max_missing + 1) |missing| {
        const shape = @import("jitter.zig").defaultShape(@field(world.Kind, @tagName(kind)));
        const fabric = Fabric.build(.{ .kind = kind, .x = 0, .z = 0, .w = shape.w, .d = shape.d, .top = shape.top, .missing = missing });
        largest = @max(largest, fabric.count);
    };
    try std.testing.expectEqual(@as(usize, max_stones), largest);
}

test "every stone of the shortest wall winds the same way as a long wall's" {
    const shortest = @import("world.zig").limits(.wall, .w).?[0];
    for ([_]f32{ shortest, 0.32, 0.34, 1 }) |width| {
        const fabric = Fabric.build(.{ .kind = .wall, .x = 0, .z = 0, .w = width, .d = 0.25, .top = 2 });
        for (fabric.stones[0..fabric.count]) |stone| try std.testing.expect(stone.profile[1].x > stone.profile[0].x);
    }
}

test "every pier course stands on the course below it" {
    const shape = @import("jitter.zig").defaultShape(.pier);
    const fabric = Fabric.build(.{ .kind = .pier, .x = 0, .z = 0, .w = shape.w, .d = shape.d, .top = shape.top });
    for (fabric.stones[0..fabric.count]) |stone| {
        const bottom = stone.profile[0].y;
        if (bottom == floor_y) continue;
        for (fabric.stones[0..fabric.count]) |below| {
            if (@abs(below.profile[3].y - bottom) < 1e-5) break;
        } else return error.TestUnexpectedResult;
    }
}

test "short narrow broken arches retain convex stones on both sides" {
    const width = 0.3;
    for ([_]bool{ false, true }) |mirror| for (0..voussoirs) |missing| {
        const fabric = Fabric.build(.{ .kind = .arch, .x = 0, .z = 0, .w = width, .d = 0.25, .top = archMinTop(width), .missing = missing, .mirror = mirror });
        for (fabric.stones[0..fabric.count]) |stone| {
            for (stone.profile, 0..) |a, i| {
                const b = stone.profile[(i + 1) % stone.profile.len];
                const c = stone.profile[(i + 2) % stone.profile.len];
                try std.testing.expect((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) > 0);
            }
        }
    };
}
