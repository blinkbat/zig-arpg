const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const masonry = @import("masonry.zig");
const paper = @import("paper.zig");
const terrain = @import("terrain.zig");
const wardrobe = @import("wardrobe.zig");
const world = @import("world.zig");
const V = rl.Vector3;
const v = V.init;

pub const fall_time: f32 = 0.85;
const bank_lip: f32 = 0.045;
const max_grade: f32 = 0.35;
const deck_taper: f32 = 0.84;
const sections = 8;

pub const Span = struct {
    root: V,
    tip: V,
    turn: masonry.Turn,
    run: f32,
    half_width: f32,
    snag: bool,
    sample: [2]u8,
    fitting: wardrobe.Fitting,
    usable: bool = false,
    fall: ?f32 = null,

    pub fn of(p: world.Placement, ground: *const terrain.Ground, fitting: wardrobe.Fitting) Span {
        var span = layout(p, ground, fitting);
        span.usable = span.crosses(ground);
        return span;
    }

    pub fn layout(p: world.Placement, ground: *const terrain.Ground, fitting: wardrobe.Fitting) Span {
        const yaw = masonry.Turn.of(p.yaw);
        const turn: masonry.Turn = if (p.fell_from_far) .{ .c = -yaw.c, .s = -yaw.s } else yaw;
        const half = turn.apply(0, p.shape.w / 2);
        const ax = p.x - half.x;
        const az = p.z - half.y;
        const bx = p.x + half.x;
        const bz = p.z + half.y;
        var prng = std.Random.DefaultPrng.init(p.seed);
        return .{
            .root = v(ax, ground.top(ax, az) + bank_lip, az),
            .tip = v(bx, ground.top(bx, bz) + bank_lip, bz),
            .turn = turn,
            .run = p.shape.w,
            .half_width = p.shape.d / 2,
            .snag = p.kind == .snag_bridge,
            .sample = .{ prng.random().int(u8), prng.random().int(u8) },
            .fitting = fitting,
        };
    }

    pub fn local(s: Span, x: f32, z: f32) rl.Vector2 {
        return s.turn.undo(x - s.root.x, z - s.root.z);
    }

    pub fn widthAt(s: Span, t: f32) f32 {
        return s.half_width * std.math.lerp(1, deck_taper, t);
    }

    pub fn deck(s: Span, across: f32, t: f32) V {
        const p = s.turn.apply(across, 0);
        const mid = rl.math.vector3Lerp(s.root, s.tip, t);
        return v(mid.x + p.x, mid.y, mid.z + p.y);
    }

    fn crosses(s: Span, ground: *const terrain.Ground) bool {
        if (ground.flat or @abs(s.root.y - s.tip.y) > s.run * max_grade) return false;
        const bounds = terrain.walkableOf(ground.floor());
        for ([_]V{ s.root, s.tip }) |end| {
            if (!bounds.contains(end.x, end.z) or ground.wet(end.x, end.z) or
                !ground.fitsBody(end.x, end.z, end.y - bank_lip)) return false;
        }
        var gap = false;
        const steps: usize = @intFromFloat(@ceil(s.run / (terrain.cell / 4)));
        for (0..steps + 1) |i| {
            const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
            for ([_]f32{ -1, 0, 1 }) |side| {
                const p = s.deck(side * s.widthAt(t), t);
                const bed = ground.top(p.x, p.z);
                if (bed > p.y + terrain.touch_eps) return false;
                if (side == 0 and (ground.wet(p.x, p.z) or p.y - bed > terrain.stride_reach)) gap = true;
            }
        }
        return gap;
    }

    pub fn landed(s: Span) bool {
        return (s.fall orelse return false) >= 1;
    }

    pub fn support(s: Span, x: f32, z: f32, height: f32) ?f32 {
        if (!s.landed()) return null;
        const p = s.local(x, z);
        const t = s.fractionOnDeck(p.x, p.y) orelse return null;
        const y = std.math.lerp(s.root.y, s.tip.y, t);
        return if (height + terrain.climb >= y) y else null;
    }

    fn fractionOnDeck(s: Span, across: f32, along: f32) ?f32 {
        if (along < 0 or along > s.run) return null;
        const t = along / s.run;
        return if (@abs(across) > s.widthAt(t)) null else t;
    }

    pub fn trunkCenter(s: Span) V {
        const center = s.turn.apply(0, s.half_width * 0.66);
        return v(s.root.x + center.x, s.root.y - bank_lip, s.root.z + center.y);
    }

    pub fn deckHit(s: Span, ray: rl.Ray) ?V {
        const origin = s.local(ray.position.x, ray.position.z);
        const dir = s.turn.undo(ray.direction.x, ray.direction.z);
        const grade = (s.tip.y - s.root.y) / s.run;
        const slope = ray.direction.y - grade * dir.y;
        if (@abs(slope) < terrain.touch_eps) return null;
        const distance = (masonry.floor_y + s.root.y + grade * origin.y - ray.position.y) / slope;
        if (distance < 0) return null;
        const along = origin.y + dir.y * distance;
        const across = origin.x + dir.x * distance;
        const t = s.fractionOnDeck(across, along) orelse return null;
        return s.deck(across, t);
    }
};

pub const Pose = struct {
    span: Span,
    axis: V,
    up: V,
    length: f32,
    opacity: [sections + 1]u8 = @splat(255),

    pub fn of(s: Span, progress: f32) Pose {
        const dy = s.tip.y - s.root.y;
        const angle = std.math.atan2(dy, s.run);
        const turn = std.math.lerp(@as(f32, std.math.pi) / 2, angle, progress * progress);
        const c: f32 = if (progress == 0) 0 else @cos(turn);
        const h: f32 = if (progress == 0) 1 else @sin(turn);
        return .{
            .span = s,
            .axis = v(s.turn.s * c, h, s.turn.c * c),
            .up = v(-s.turn.s * h, c, -s.turn.c * h),
            .length = @sqrt(s.run * s.run + dy * dy),
        };
    }

    pub fn point(p: Pose, x: f32, y: f32, t: f32) V {
        const root = p.span.root;
        return v(
            root.x + p.span.turn.c * x + p.up.x * y + p.axis.x * p.length * t,
            masonry.floor_y + root.y + p.up.y * y + p.axis.y * p.length * t,
            root.z - p.span.turn.s * x + p.up.z * y + p.axis.z * p.length * t,
        );
    }

    pub fn sightPoint(p: Pose, i: usize) V {
        const t = fraction(i);
        const at = p.point(0, 0, t);
        return v(at.x, at.y - masonry.floor_y, at.z);
    }

    fn fraction(i: usize) f32 {
        return @as(f32, @floatFromInt(i)) / sections;
    }

    fn ring(p: Pose, t: f32) [6]V {
        const w = p.span.widthAt(t);
        return .{
            p.point(-w, 0, t),                p.point(w, 0, t),
            p.point(w * 1.13, -w * 0.50, t),  p.point(w * 0.63, -w * 1.27, t),
            p.point(-w * 0.63, -w * 1.27, t), p.point(-w * 1.13, -w * 0.50, t),
        };
    }

    fn tri(mesh: *paper.Mesh, uv: rl.Vector2, color: rl.Color, a: V, b: V, c: V, aa: u8, ab: u8, ac: u8) void {
        mesh.pen = color;
        mesh.pen.a = aa;
        mesh.vertex(uv, a);
        mesh.pen.a = ab;
        mesh.vertex(uv, b);
        mesh.pen.a = ac;
        mesh.vertex(uv, c);
    }

    fn append(p: Pose, mesh: *paper.Mesh) void {
        const part: wardrobe.Part = if (p.span.snag) .wood else .bark;
        const bark = p.span.fitting.sampledUV(part, p.span.sample);
        const endwood = (wardrobe.Fitting{}).sampledUV(.heartwood, p.span.sample);
        const bark_color = part.color();
        const heartwood = wardrobe.Part.heartwood.color();
        var a = p.ring(0);
        for (0..sections) |i| {
            const b = p.ring(fraction(i + 1));
            const na = p.opacity[i];
            const nb = p.opacity[i + 1];
            if (na != 0 or nb != 0) for (0..a.len) |j| {
                const k = (j + 1) % a.len;
                const split = j == 0 and p.span.snag;
                const uv = if (split) endwood else bark;
                const color = if (split) heartwood else bark_color;
                tri(mesh, uv, color, a[j], b[j], a[k], na, nb, na);
                tri(mesh, uv, color, a[k], b[j], b[k], na, nb, nb);
            };
            a = b;
        }
        for ([_]usize{ 0, sections }) |end| {
            const alpha = p.opacity[end];
            if (alpha == 0) continue;
            const r = p.ring(fraction(end));
            for (1..r.len - 1) |i| {
                if (end == 0) {
                    tri(mesh, endwood, heartwood, r[0], r[i], r[i + 1], alpha, alpha, alpha);
                } else tri(mesh, endwood, heartwood, r[0], r[i + 1], r[i], alpha, alpha, alpha);
            }
        }
        if (p.span.snag and p.opacity[sections / 2] != 0) {
            const alpha = p.opacity[sections / 2];
            const w = p.span.half_width;
            const side: f32 = if (p.span.sample[0] % 2 == 0) -1 else 1;
            const base = p.point(side * w * 0.8, -w * 0.35, 0.46);
            const low = p.point(side * w * 0.8, -w * 0.85, 0.5);
            const back = p.point(side * w * 0.55, -w * 0.62, 0.58);
            const stub = p.point(side * w * 1.75, -w * 0.24, 0.62);
            tri(mesh, bark, bark_color, base, low, stub, alpha, alpha, alpha);
            tri(mesh, bark, bark_color, low, back, stub, alpha, alpha, alpha);
            tri(mesh, bark, bark_color, back, base, stub, alpha, alpha, alpha);
        }
    }
};

pub fn appendAll(poses: []const ?Pose, mesh: *paper.Mesh) void {
    for (poses) |optional| if (optional) |pose| pose.append(mesh);
}

test "the felling flag reverses both banks even for a large finite yaw" {
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    const map = world.World{};
    ground.buildSurface(&map);
    var p = world.Placement{ .kind = .trunk_bridge, .x = 1, .z = 2, .yaw = 1e20, .shape = .{ .w = 3, .d = 1 } };
    try std.testing.expect(world.accepted(p));
    const first = Span.layout(p, ground, .{});
    p.fell_from_far = true;
    const reversed = Span.layout(p, ground, .{});
    try std.testing.expectEqual(first.root, reversed.tip);
    try std.testing.expectEqual(first.tip, reversed.root);
}
