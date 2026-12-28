const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const masonry = @import("masonry.zig");
const wardrobe = @import("wardrobe.zig");
const V = rl.Vector3;
const v = V.init;

pub const half_width: f32 = 0.46;
pub const half_depth: f32 = 0.3;
pub const body_height: f32 = 0.44;
const dome: f32 = 0.8 * half_depth;
const proud: f32 = 0.004;
pub const height = body_height + dome + proud;
pub const open_time: f32 = 0.8;
const open_angle: f32 = 1.9;

const wood = wardrobe.Part.chest_wood.pigment();
const seam = 0x6b2f2b;
const gold = wardrobe.Part.chest_trim.pigment();
const hollow = 0x2e1e18;
const seam_half: f32 = 0.017;
const dome_facets = 4;

pub fn lidAt(since: f32) f32 {
    return calc.ease(since, 0, open_time);
}

pub const Pose = struct {
    pos: V,
    turn: masonry.Turn = .{},
    open: f32 = 0,
    lid_offset: V = v(0, 0, 0),
    warp: f32 = 0,
    shadow_opacity: f32 = 1,
    fitting: wardrobe.Fitting = .{},

    const Pen = paper.Figure(struct {
        fixture: paper.Fixture,
        pose: *const Pose,
        lid: bool = false,

        pub fn point(m: @This(), a: V) V {
            return m.fixture.point(if (m.lid) m.pose.hinged(a) else m.pose.board(a));
        }

        pub fn uv(m: @This(), band: wardrobe.Band, a: V) rl.Vector2 {
            return m.fixture.uv(band, a);
        }
    });

    pub fn hinged(s: Pose, a: V) V {
        const bend = s.warp * (0.073 * @abs(a.x) + 0.034 * a.x);
        var p = calc.Rotation.of(-s.open * open_angle).pitchAbout(v(a.x, a.y + bend, a.z + half_depth), body_height);
        p.z -= half_depth;
        return p.add(s.lid_offset);
    }

    fn lidQuad(s: Pose, p: Pen, a: V, b: V, c: V, d: V, color: u24) void {
        if (s.warp != 0 and a.x < 0 and b.x > 0) {
            const low = a.lerp(b, 0.5);
            const high = d.lerp(c, 0.5);
            p.quad(a, low, high, d, color);
            p.quad(low, b, c, high, color);
            return;
        }
        p.quad(a, b, c, d, color);
    }

    pub fn board(s: Pose, a: V) V {
        const flare = s.warp * a.y / body_height;
        return v(a.x * (1 + 0.085 * flare), a.y + 0.042 * flare * a.x, a.z * (1 + 0.074 * flare));
    }

    fn facetAngle(k: usize) f32 {
        return std.math.pi * @as(f32, @floatFromInt(k)) / dome_facets;
    }

    fn profile(k: usize) [2]f32 {
        const angle = facetAngle(k);
        return .{ half_depth * @cos(angle), body_height + dome * @sin(angle) };
    }

    pub fn append(s: Pose, mesh: *paper.Mesh) void {
        s.draw(mesh, false);
    }

    pub fn draw(s: Pose, mesh: *paper.Mesh, flash: bool) void {
        const p = (Pen{ .mesh = mesh, .map = .{ .fixture = .{ .foot = s.pos, .turn = s.turn }, .pose = &s }, .shadow_opacity = s.shadow_opacity, .fitting = s.fitting, .flash = flash }).painted(.chest_wood);
        const trim = p.painted(.chest_trim);
        const w = half_width;
        const d = half_depth;
        const h = body_height;
        p.quad(v(-w, 0, d), v(w, 0, d), v(w, h, d), v(-w, h, d), wood);
        p.quad(v(-w, 0, -d), v(-w, h, -d), v(w, h, -d), v(w, 0, -d), wood);
        for ([_]f32{ -1, 1 }) |side| p.quad(v(side * w, 0, -d), v(side * w, 0, d), v(side * w, h, d), v(side * w, h, -d), wood);
        const floor = paper.Figure(paper.Fixture){ .mesh = mesh, .map = p.map.fixture, .shadow_opacity = s.shadow_opacity, .flash = flash };
        floor.quad(v(-w, 0.08, -d), v(w, 0.08, -d), v(w, 0.08, d), v(-w, 0.08, d), hollow);
        for ([_]f32{ 0.15, 0.3 }) |y| {
            p.quad(v(-w, y - seam_half, d + proud), v(w, y - seam_half, d + proud), v(w, y + seam_half, d + proud), v(-w, y + seam_half, d + proud), seam);
            for ([_]f32{ -1, 1 }) |side| {
                const x = side * (w + proud);
                p.quad(v(x, y - seam_half, -d), v(x, y - seam_half, d), v(x, y + seam_half, d), v(x, y + seam_half, -d), seam);
            }
        }
        const latch = 0.06;
        trim.quad(v(-latch, h - 0.12, d + 2 * proud), v(latch, h - 0.12, d + 2 * proud), v(latch, h, d + 2 * proud), v(-latch, h, d + 2 * proud), gold);
        p.quad(v(-0.028, h - 0.09, d + 3 * proud), v(0.028, h - 0.09, d + 3 * proud), v(0.028, h - 0.045, d + 3 * proud), v(-0.028, h - 0.045, d + 3 * proud), seam);

        var lid = p;
        lid.map.lid = true;
        const rim = lid.painted(.chest_trim);
        for (0..dome_facets) |k| {
            const a = profile(k);
            const b = profile(k + 1);
            s.lidQuad(lid, v(-w, a[1], a[0]), v(w, a[1], a[0]), v(w, b[1], b[0]), v(-w, b[1], b[0]), wood);
            for ([_]f32{ -1, 1 }) |side| lid.tri(v(side * w, h, 0), v(side * w, a[1], a[0]), v(side * w, b[1], b[0]), wood);
        }
        for (1..dome_facets) |k| {
            const c = profile(k);
            const angle = facetAngle(k);
            const out = v(0, @sin(angle) * proud, @cos(angle) * proud);
            const along = v(0, @cos(angle) * seam_half, -@sin(angle) * seam_half);
            const mid = v(0, c[1], c[0]).add(out);
            s.lidQuad(lid, v(-w, mid.y - along.y, mid.z - along.z), v(w, mid.y - along.y, mid.z - along.z), v(w, mid.y + along.y, mid.z + along.z), v(-w, mid.y + along.y, mid.z + along.z), seam);
        }
        const band = 0.07;
        const lip = 0.012;
        s.lidQuad(rim, v(-w - lip, h, d + lip), v(w + lip, h, d + lip), v(w + lip, h + band, d + lip), v(-w - lip, h + band, d + lip), gold);
        for ([_]f32{ -1, 1 }) |side| {
            const x = side * (w + lip);
            s.lidQuad(rim, v(x, h, -d - lip), v(x, h, d + lip), v(x, h + band, d + lip), v(x, h + band, -d - lip), gold);
        }
        s.lidQuad(rim, v(-0.07, h, d + lip + proud), v(0.07, h, d + lip + proud), v(0.07, h + 0.075, d + lip + proud), v(-0.07, h + 0.075, d + lip + proud), gold);
    }
};

test "the lid eases from shut to fully open over the open time and lifts its front edge over the hinge" {
    try std.testing.expectEqual(@as(f32, 0), lidAt(-1));
    try std.testing.expectEqual(@as(f32, 0.5), lidAt(open_time / 2));
    try std.testing.expectEqual(@as(f32, 1), lidAt(open_time * 2));
    const shut = Pose{ .pos = v(0, 0, 0) };
    const front = v(0, body_height, half_depth);
    try std.testing.expectEqual(front, shut.hinged(front));
    const open = Pose{ .pos = v(0, 0, 0), .open = 1 };
    const raised = open.hinged(front);
    try std.testing.expect(raised.y > height and raised.z < 0);
    for (0..dome_facets + 1) |k| try std.testing.expect(Pose.profile(k)[1] <= height + 1e-6);
}

test "chest wood and trim stay attached as the lid opens" {
    var closed = paper.Mesh{};
    defer closed.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    for ([_]f32{ 0, 1 }) |warp| {
        var pose = Pose{ .pos = calc.zero, .warp = warp };
        pose.append(closed.start());
        for ([_]f32{ 0.5, 1 }) |open| {
            pose.open = open;
            pose.append(moving.start());
            try std.testing.expectEqual(closed.vertices.items.len, moving.vertices.items.len);
            var lifted = false;
            for (closed.vertices.items, moving.vertices.items) |before, after| {
                try std.testing.expectEqual(before.uv, after.uv);
                if (after.p.y > before.p.y + half_depth) lifted = true;
            }
            try std.testing.expect(lifted);
        }
    }
}

test "a chest's mesh is turned and placed by its pose" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const pose = Pose{ .pos = v(3, 1, -2), .turn = .of(90) };
    pose.append(mesh.start());
    var lo = v(std.math.inf(f32), std.math.inf(f32), std.math.inf(f32));
    var hi = v(-std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32));
    for (mesh.vertices.items) |vertex| {
        lo = rl.math.vector3Min(lo, vertex.p);
        hi = rl.math.vector3Max(hi, vertex.p);
        const band = wardrobe.bandAt(vertex.uv.x);
        try std.testing.expect(band == 0 or band == wardrobe.Part.chest_wood.band() or band == wardrobe.Part.chest_trim.band());
    }
    try std.testing.expectApproxEqAbs(@as(f32, 1), lo.y, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1 + height), hi.y, 1e-5);
    try std.testing.expect(hi.x - lo.x < 2 * half_depth + 0.05 and hi.z - lo.z > 2 * half_width);
}
