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
pub const rebound_time: f32 = 0.24;
const bank_lip: f32 = 0.045;
pub const max_grade: f32 = 0.35;
const deck_taper: f32 = 0.84;
const sections = 8;
pub const profile = [_]rl.Vector2{
    .init(0.63, -1.27), .init(-0.63, -1.27), .init(-1.13, -0.50),
    .init(-1, 0),       .init(1, 0),         .init(1.13, -0.50),
};
const deck_face = 3;
const profile_reach = reach: {
    var far: f32 = 0;
    for (profile) |p| far = @max(far, @sqrt(p.x * p.x + p.y * p.y));
    break :reach far;
};
const perimeter = perimeter: {
    var offsets: [profile.len + 1]f32 = undefined;
    offsets[0] = 0;
    for (0..profile.len) |i| {
        const from = profile[i];
        const to = profile[(i + 1) % profile.len];
        const dx = to.x - from.x;
        const dy = to.y - from.y;
        offsets[i + 1] = offsets[i] + @sqrt(dx * dx + dy * dy);
    }
    break :perimeter offsets;
};

pub const Span = struct {
    id: u32 = world.unplaced_id,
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
    rebound: f32 = 0,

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
            .id = p.id,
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
            if (!bounds.contains(end.x, end.z) or ground.deepWaterAt(end.x, end.z) or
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
                if (side == 0 and (ground.deepWaterAt(p.x, p.z) or p.y - bed > terrain.stride_reach)) gap = true;
            }
        }
        return gap;
    }

    pub fn landed(s: Span) bool {
        return (s.fall orelse return false) >= 1;
    }

    pub fn advance(s: *Span, dt: f32) bool {
        const fall = if (s.fall) |*progress| progress else return false;
        if (fall.* == 1) {
            s.rebound = @max(0, s.rebound - dt);
            return false;
        }
        const time_to_land = (1 - fall.*) * fall_time;
        fall.* = @min(1, fall.* + dt / fall_time);
        if (fall.* < 1) return false;
        s.rebound = @max(0, rebound_time - @max(0, dt - time_to_land));
        return true;
    }

    pub fn support(s: Span, x: f32, z: f32, height: f32) ?f32 {
        if (!s.landed()) return null;
        const p = s.local(x, z);
        const t = s.fractionOnDeck(p.x, p.y) orelse return null;
        const y = std.math.lerp(s.root.y, s.tip.y, t);
        return if (height + terrain.climb >= y) y else null;
    }

    pub fn slideAlongEdge(s: Span, target: V) V {
        const inset = 0.0001;
        const side = std.math.sign(s.local(target.x, target.z).x);
        const a = s.deck(side * (s.widthAt(0) - inset), 0);
        const b = s.deck(side * (s.widthAt(1) - inset), 1);
        const edge = calc.closestPointXZ(a, b, target, inset / s.run, 1 - inset / s.run);
        return v(edge.x, target.y, edge.z);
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

    pub fn collisionReach(s: Span) f32 {
        const swing = if (s.fall != null) s.run + @abs(s.tip.y - s.root.y) else 0;
        return swing + s.half_width * profile_reach;
    }

    pub fn collisionPose(s: Span) Pose {
        var physical = s;
        physical.rebound = 0;
        return Pose.of(physical, s.fall orelse 0);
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
        const hop = if (progress >= 1 and s.rebound > 0)
            @min(0.16, s.half_width * 0.26) * calc.arch(1 - s.rebound / rebound_time)
        else
            0;
        const turn = std.math.lerp(@as(f32, std.math.pi) / 2, angle, progress * progress) + std.math.atan2(hop, s.run);
        const c: f32 = if (progress == 0) 0 else @cos(turn);
        const h: f32 = if (progress == 0) 1 else @sin(turn);
        const forward = s.turn.forward();
        return .{
            .span = s,
            .axis = v(forward.x * c, h, forward.y * c),
            .up = v(-forward.x * h, c, -forward.y * h),
            .length = @sqrt(s.run * s.run + dy * dy),
        };
    }

    pub fn point(p: Pose, x: f32, y: f32, t: f32) V {
        const root = p.span.root;
        const across = p.span.turn.apply(x, 0);
        return v(
            root.x + across.x + p.up.x * y + p.axis.x * p.length * t,
            masonry.floor_y + root.y + p.up.y * y + p.axis.y * p.length * t,
            root.z + across.y + p.up.z * y + p.axis.z * p.length * t,
        );
    }

    pub fn local(p: Pose, at: V) V {
        const delta = at.subtract(p.point(0, 0, 0));
        return v(
            p.span.turn.undo(delta.x, delta.z).x,
            rl.math.vector3DotProduct(delta, p.up),
            rl.math.vector3DotProduct(delta, p.axis),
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

    const SurfacePoint = struct { pos: V, pattern: rl.Vector2, alpha: u8 };

    const Ring = struct {
        points: [profile.len]V,
        width: f32,
        along: f32,
        alpha: u8,

        fn side(r: Ring, i: usize, split: bool) SurfacePoint {
            const corner = i % profile.len;
            const across = if (split) profile[corner].x else perimeter[i];
            return .{ .pos = r.points[corner], .pattern = .init(across * r.width, r.along), .alpha = r.alpha };
        }

        fn cap(r: Ring, i: usize) SurfacePoint {
            const rest = profile[i];
            return .{ .pos = r.points[i], .pattern = .init(rest.x * r.width, rest.y * r.width), .alpha = r.alpha };
        }
    };

    fn ring(p: Pose, i: usize) Ring {
        const t = fraction(i);
        const width = p.span.widthAt(t);
        var points: [profile.len]V = undefined;
        for (&points, profile) |*at, rest| at.* = p.point(rest.x * width, rest.y * width, t);
        return .{ .points = points, .width = width, .along = p.length * t, .alpha = p.opacity[i] };
    }

    fn tri(p: *const Pose, mesh: *paper.Mesh, uv: rl.Vector2, color: rl.Color, a: SurfacePoint, b: SurfacePoint, c: SurfacePoint) void {
        mesh.pen = color;
        for ([_]SurfacePoint{ a, b, c }) |point_at| {
            mesh.pen.a = if (p.span.landed()) 255 else point_at.alpha;
            mesh.patternedVertex(uv, point_at.pos, point_at.pattern, point_at.alpha);
        }
    }

    pub fn append(p: Pose, mesh: *paper.Mesh) void {
        const part: wardrobe.Part = if (p.span.snag) .wood else .bark;
        const bark = p.span.fitting.sampledUV(part, p.span.sample);
        const endwood = p.span.fitting.sampledUV(.heartwood, p.span.sample);
        const bark_color = part.color();
        const heartwood = wardrobe.Part.heartwood.color();
        var a = p.ring(0);
        for (0..sections) |i| {
            const b = p.ring(i + 1);
            if (p.span.landed() or a.alpha != 0 or b.alpha != 0) for (0..profile.len) |j| {
                const k = j + 1;
                const split = j == deck_face and p.span.snag;
                const uv = if (split) endwood else bark;
                const color = if (split) heartwood else bark_color;
                p.tri(mesh, uv, color, a.side(j, split), b.side(j, split), a.side(k, split));
                p.tri(mesh, uv, color, a.side(k, split), b.side(j, split), b.side(k, split));
            };
            a = b;
        }
        for ([_]usize{ 0, sections }) |end| {
            const r = p.ring(end);
            if (r.alpha == 0 and !p.span.landed()) continue;
            for (1..profile.len - 1) |i| {
                if (end == 0) {
                    p.tri(mesh, endwood, heartwood, r.cap(0), r.cap(i), r.cap(i + 1));
                } else p.tri(mesh, endwood, heartwood, r.cap(0), r.cap(i + 1), r.cap(i));
            }
        }
        if (p.span.snag and (p.span.landed() or p.opacity[sections / 2] != 0)) {
            const alpha = p.opacity[sections / 2];
            const w = p.span.half_width;
            const side: f32 = if (p.span.sample[0] % 2 == 0) -1 else 1;
            const base = p.knot(side * w * 0.8, -w * 0.35, 0.46, alpha);
            const low = p.knot(side * w * 0.8, -w * 0.85, 0.5, alpha);
            const back = p.knot(side * w * 0.55, -w * 0.62, 0.58, alpha);
            const stub = p.knot(side * w * 1.75, -w * 0.24, 0.62, alpha);
            p.tri(mesh, bark, bark_color, base, low, stub);
            p.tri(mesh, bark, bark_color, low, back, stub);
            p.tri(mesh, bark, bark_color, back, base, stub);
        }
    }

    fn knot(p: Pose, x: f32, y: f32, t: f32, alpha: u8) SurfacePoint {
        return .{ .pos = p.point(x, y, t), .pattern = .init(x + y, p.length * t), .alpha = alpha };
    }
};

test "collision reach encloses the trunk through a fall in either direction" {
    for ([_]f32{ -33, 67, 90 }) |yaw| {
        const turn = masonry.Turn.of(yaw);
        const root = v(5, 0, 7);
        const run = 4;
        const end = turn.apply(0, run);
        for ([_]f32{ -1, 0, 1 }) |rise| {
            var span = Span{ .root = root, .tip = v(root.x + end.x, rise, root.z + end.y), .turn = turn, .run = run,
                .half_width = 0.5, .snag = false, .sample = .{ 0, 0 }, .fitting = .{} };
            for (0..11) |i| {
                const progress = @as(f32, @floatFromInt(i)) / 10;
                span.fall = if (i == 0) null else progress;
                const pose = Pose.of(span, progress);
                for ([_]f32{ 0, 1 }) |t| for (profile) |corner| {
                    const width = span.widthAt(t);
                    const p = pose.point(corner.x * width, corner.y * width, t);
                    try std.testing.expect(calc.distXZ(root, p) <= span.collisionReach() + 0.000001);
                };
            }
        }
    }
}

test "bridge shadow coverage follows each visible span section" {
    const span = Span{
        .root = v(0, 0, 0),
        .tip = v(0, 0, 4),
        .turn = .of(0),
        .run = 4,
        .half_width = 0.5,
        .snag = true,
        .sample = wardrobe.neutral_sample,
        .fitting = .{},
    };
    var pose = Pose.of(span, 1);
    pose.opacity[0] = 0;
    pose.opacity[1] = 127;
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    pose.append(&mesh);

    try std.testing.expectEqual(@as(u8, 0), mesh.vertices.items[0].c.a);
    try std.testing.expectEqual(@as(u8, 127), mesh.vertices.items[1].c.a);
    for (mesh.vertices.items) |vertex| try std.testing.expectEqual(paper.material_anchor_offset + calc.fromByte(vertex.c.a), vertex.anchor[2]);
}

test "a landed trunk rebounds from its pivot and settles on its original deck" {
    var span = Span{
        .root = v(0, 0, 0),
        .tip = v(0, 0.3, 4),
        .turn = .of(0),
        .run = 4,
        .half_width = 0.5,
        .snag = false,
        .sample = .{ 0, 0 },
        .fitting = .{},
        .fall = 0,
    };
    const settled = Pose.of(span, 1);
    try std.testing.expect(!span.advance(fall_time * 0.5));
    try std.testing.expect(!span.landed());
    try std.testing.expect(span.advance(fall_time * 0.5));
    try std.testing.expectEqual(settled.point(0, 0, 1), Pose.of(span, 1).point(0, 0, 1));
    try std.testing.expect(!span.advance(rebound_time * 0.5));
    const hop = Pose.of(span, 1);
    try std.testing.expectEqual(settled.point(0, 0, 0), hop.point(0, 0, 0));
    const rise = hop.point(0, 0, 1).y - settled.point(0, 0, 1).y;
    try std.testing.expect(rise > 0.06 and rise < 0.17);
    try std.testing.expectEqual(span.tip.y, span.support(span.tip.x, span.tip.z, span.tip.y).?);
    try std.testing.expect(!span.advance(rebound_time * 0.5));
    try std.testing.expectEqual(settled.point(0, 0, 1), Pose.of(span, 1).point(0, 0, 1));
}

test "bridge textures keep their material and surface coordinates through felling" {
    for ([_]world.Kind{ .trunk_bridge, .snag_bridge }) |kind| {
        const snag = kind == .snag_bridge;
        const outer: wardrobe.Part = if (snag) .wood else .bark;
        var placement = world.Placement{ .kind = kind, .x = 0, .z = 0 };
        placement.tailoring.at(outer).set.insert(.red);
        placement.tailoring.at(.heartwood).set.insert(.pattern);
        var cuts = wardrobe.Cuts{};
        try cuts.sync(&.{placement});
        const fit = cuts.fitting(placement);
        const span = Span{
            .root = v(-7, 0.5, 4),
            .tip = v(-7, 1.5, 52),
            .turn = .of(0),
            .run = 48,
            .half_width = 3,
            .snag = snag,
            .sample = .{ 18, 207 },
            .fitting = fit,
        };
        var standing = paper.Mesh{};
        defer standing.deinit();
        Pose.of(span, 0).append(&standing);
        var moving = paper.Mesh{};
        defer moving.deinit();
        const wood_band = fit.band(outer);
        const ring_band = fit.band(.heartwood);
        try std.testing.expect(wood_band != outer.band() and ring_band != wardrobe.Part.heartwood.band());
        for ([_]f32{ 0.23, 0.6, 1 }) |progress| {
            Pose.of(span, progress).append(moving.start());
            const a = standing.vertices.items;
            const b = moving.vertices.items;
            try std.testing.expect(a.len > 0 and a.len == b.len);
            var cut_faces: usize = 0;
            var changed = false;
            for (a, b) |rest, posed| {
                try std.testing.expectEqual(rest.anchor, posed.anchor);
                try std.testing.expectEqual(rest.uv, posed.uv);
                changed = changed or !std.meta.eql(rest.p, posed.p);
                const band = wardrobe.bandAt(rest.uv.x);
                try std.testing.expect(band == wood_band or band == ring_band);
                if (band == ring_band) cut_faces += 1;
            }
            try std.testing.expect(changed);
            try std.testing.expectEqual(@as(usize, 2 * (profile.len - 2) * 3) + if (snag) @as(usize, 6 * sections) else 0, cut_faces);
            try std.testing.expect(standing.vertices.items[0].anchor[0] != standing.vertices.items[2].anchor[0]);
            try std.testing.expect(standing.vertices.items[0].anchor[1] != standing.vertices.items[1].anchor[1]);
        }
    }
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
