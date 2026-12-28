const std = @import("std");
const rl = @import("raylib");
const V = rl.Vector3;
const v = V.init;
const paper = @import("paper.zig");
const Frame = paper.Frame;
const model = @import("creature_figure.zig");
const Figure = model.Figure;
const camp = @import("camp.zig");
const ink = camp.ink;
const bones = @import("skeleton_warrior.zig");
const placement = @import("placement.zig");
const scenery = @import("scenery.zig");
const wardrobe = @import("wardrobe.zig");
const Part = wardrobe.Part;
const sides = [_]f32{ -1, 1 };
const up = v(0, 1, 0);
const quarter = std.math.pi / 2.0;

pub const Piece = enum {
    huddled_corpse,
    lying_corpse,
    pointing_corpse,
    huddled_skeleton,
    lying_skeleton,
    pointing_skeleton,

    fn pose(piece: Piece) Pose {
        return switch (piece) {
            .huddled_corpse, .huddled_skeleton => .huddled,
            .lying_corpse, .lying_skeleton => .lying,
            .pointing_corpse, .pointing_skeleton => .pointing,
        };
    }

    pub fn solid(piece: Piece) scenery.Solid {
        return switch (piece.pose()) {
            .huddled => .{ .half = 0.29, .depth = 0.34, .height = 0.74 },
            .lying => .{ .half = 0.25, .depth = 0.78, .height = 0.26 },
            .pointing => .{ .half = 0.25, .depth = 0.77, .height = 0.25 },
        };
    }

    pub fn extents(piece: Piece) scenery.Extents {
        return switch (piece.pose()) {
            .huddled => .{ .height = 0.96, .reach = 0.57 },
            .lying => .{ .height = 0.45, .reach = 1.05 },
            .pointing => .{ .height = 0.45, .reach = 1.23 },
        };
    }
};

pub fn pieceOf(kind: placement.Kind) ?Piece {
    return placement.sameTag(Piece, kind);
}

const Pose = enum { huddled, lying, pointing };
const Limb = struct { bend: V, end: V, tip: V };
const Rig = struct {
    hips: Frame,
    ribs: Frame,
    head: Frame,

    fn of(pose: Pose, turn: f32) Rig {
        const frame = Frame.turned;
        return switch (pose) {
            .huddled => .{
                .hips = frame(v(0, 8, -26), 0, 0.45, 0),
                .ribs = frame(v(-2, 44, -21), 0.09, -0.38, 0.08),
                .head = frame(v(-8, 72, 1), -0.36 + turn, -0.17, 0.39),
            },
            .lying => .{
                .hips = frame(v(0, 9, 5), 0, quarter, 0),
                .ribs = frame(v(0, 13, -31), 0.06, quarter - 0.08, 0),
                .head = frame(v(-3, 16, -65), -quarter, 1.05 + turn, quarter + 0.1),
            },
            .pointing => .{
                .hips = frame(v(0, 9, -28), 0, -quarter, 0),
                .ribs = frame(v(0, 15, 8), 0, -quarter + 0.08, -0.06),
                .head = frame(v(2, 17, 43), 1.26, 0.11 + turn, quarter + 0.09),
            },
        };
    }

    fn arm(pose: Pose, s: f32) Limb {
        return switch (pose) {
            .huddled => .{ .bend = v(32 * s, 33, -4), .end = v(12 * s, 40 + 4 * s, 17), .tip = v(-4 * s, 40 + 4 * s, 19) },
            .lying => if (s > 0)
                .{ .bend = v(38, 6, -17), .end = v(62, 4, -4), .tip = v(78, 3, -3) }
            else
                .{ .bend = v(-37, 6, -16), .end = v(-11, 20, -10), .tip = v(5, 23, -13) },
            .pointing => if (s > 0)
                .{ .bend = v(30, 7, 54), .end = v(29, 4, 84), .tip = v(29, 3, 107) }
            else
                .{ .bend = v(-55, 6, 8), .end = v(-46, 4, 35), .tip = v(-34, 3, 45) },
        };
    }

    fn leg(pose: Pose, s: f32) Limb {
        return switch (pose) {
            .huddled => .{ .bend = v(16 * s, 45 + 4 * s, 8), .end = v(17 * s, 6, 24 + 3 * s), .tip = v(24 * s, 5, 42 + 3 * s) },
            .lying => if (s > 0)
                .{ .bend = v(17, 6, 47), .end = v(23, 6, 87), .tip = v(36, 18, 91) }
            else
                .{ .bend = v(-36, 15, 40), .end = v(-15, 6, 74), .tip = v(-30, 15, 78) },
            .pointing => if (s > 0)
                .{ .bend = v(17, 6, -67), .end = v(26, 6, -104), .tip = v(41, 5, -110) }
            else
                .{ .bend = v(-43, 7, -54), .end = v(-22, 6, -87), .tip = v(-34, 5, -98) },
        };
    }
};

pub fn build(piece: Piece, parts: []const Part, seed: u64, sink: anytype) void {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const p = Figure{
        .map = .{ .frame = Frame.turned(v(0, 0, 0), 0, 0, 0).scaled(0.01), .uv_scale = 0.01, .seed = @intCast(seed % 65521) },
        .mesh = mesh.start(),
        .shadow_opacity = 1,
    };
    const pose = piece.pose();
    const rig = Rig.of(pose, (p.map.noise(83) - 0.5) * 0.36);
    const bare = switch (piece) {
        .huddled_skeleton, .lying_skeleton, .pointing_skeleton => true,
        .huddled_corpse, .lying_corpse, .pointing_corpse => false,
    };
    const exposed = if (bare) parts[0] else parts[2];
    if (bare) {
        const head = model.framed(p.painted(exposed), rig.head.scaled(0.65));
        bones.skull(head, head.band);
        bones.torso(p.painted(exposed), rig.hips, rig.ribs, rig.head.origin, null);
    } else {
        features(ink(model.framed(p, rig.head), exposed));
        tunic(p, rig, parts[0], parts[1]);
    }
    for (sides) |s| {
        const hip = rig.hips.point(v(s * 14, 2, 0));
        const shoulder = rig.ribs.point(bones.collarEnd(s));
        const leg = Rig.leg(pose, s);
        const arm = Rig.arm(pose, s);
        if (bare) {
            skeletalLimb(p, exposed, hip, leg, 4);
            skeletalLimb(p, exposed, shoulder, arm, 3.4);
            const foot = ink(p, exposed);
            const spread = up.crossProduct(leg.tip.subtract(leg.end)).normalize().scale(3);
            for (sides) |toe| foot.rod(3, leg.end, leg.tip.add(spread.scale(toe)), 3.1, 1.8, 0.92);
        } else {
            const leather = ink(p, parts[1]);
            const cloth = ink(p, parts[0]);
            leather.rod(6, hip, leg.bend, 10, 6.6, 0.8);
            leather.rod(5, leg.bend, leg.end, 7.5, 5.5, 1);
            leather.rod(6, leg.bend.lerp(leg.end, 0.22), leg.bend.lerp(leg.end, 0.36), 8.8, 8, 1.4);
            leather.rod(6, leg.end.lerp(leg.tip, -0.26), leg.tip, 7, 5.3, 0.92);
            cloth.rod(6, shoulder.lerp(arm.bend, -0.16), arm.bend, 10, 7, 1);
            const sleeve = shoulder.lerp(arm.bend, 0.32);
            cloth.rod(6, sleeve, sleeve.lerp(arm.bend, 0.18), 9.7, 9.3, 1.39);
            const cuff = arm.bend.lerp(arm.end, 0.48);
            cloth.rod(5, arm.bend, cuff, 7.4, 6.2, 0.8);
            leather.rod(5, cuff, arm.end, 6.6, 4, 1.26);
        }
        hand(ink(p, exposed), arm, s, pose == .pointing and s > 0);
    }
    mesh.feed(sink);
}

fn skeletalLimb(p: Figure, part: Part, root: V, limb: Limb, r: f32) void {
    const bone = ink(p, part);
    bones.longBone(bone.p, root, limb.bend, r);
    const across = paper.basis(limb.end.subtract(limb.bend).normalize(), up, 0.92).x.scale(r * 0.66);
    for (sides) |s| {
        const offset = across.scale(s);
        bone.tube(3, limb.bend.add(offset), limb.end.add(offset.scale(0.66)), 0.72 * r, 0.5 * r, if (s > 0) 1 else 0.81);
    }
    for ([_]V{ root, limb.bend, limb.end }) |joint| {
        const ring = paper.ring(4, joint, 1.6 * r, 1.6 * r);
        bone.fan(joint.add(up.scale(r * 1.6)), &ring, 0.96);
        bone.fan(joint.subtract(up.scale(r * 1.6)), &ring, 0.73);
    }
}

fn hand(skin: camp.Ink(Figure), arm: Limb, s: f32, pointing: bool) void {
    const wrist = arm.end;
    const forward = arm.tip.subtract(wrist).normalize();
    const across = up.crossProduct(forward).normalize().scale(s);
    const palm = wrist.add(forward.scale(8));
    skin.rod(4, wrist, palm, 3.6, 4.6, 0.92);
    skin.rod(3, wrist.add(forward.scale(4)), palm.subtract(across.scale(7)), 2.5, 1.3, 0.87);
    for ([_]f32{ -1, 0, 1 }) |i| {
        const base = palm.add(across.scale(i * 2.8));
        const tip = if (pointing and i >= 0) base.add(forward.scale(4)).subtract(up.scale(2)) else arm.tip.add(across.scale(4 * i));
        skin.rod(3, base, tip, 2.3, 1.5, 1);
    }
}

fn features(skin: camp.Ink(Figure)) void {
    const chin = paper.ring(8, v(0, -14, 6), 7, 8);
    const jaw = paper.ring(8, v(0, -7, 4), 10, 10);
    const cheek = paper.ring(8, v(0, -2, 3), 13, 12);
    const temples = paper.ring(8, v(0, 3, 3), 12, 11);
    const brow = paper.ring(8, v(0, 6, 2), 14, 14);
    skin.fan(v(0, -16, 9), &chin, 0.53);
    skin.join(&chin, &jaw, 0.69);
    skin.join(&jaw, &cheek, 0.84);
    skin.join(&cheek, &temples, 0.48);
    skin.join(&temples, &brow, 0.85);
    skin.fan(v(0, 17, 1), &brow, 0.72);
    for (sides) |s| {
        skin.tri(v(0, 5, 15), v(3 * s, -5, 14), v(0, -5, 18), if (s > 0) 0.94 else 0.73);
        skin.tri(v(2 * s, 0, 14.5), v(10 * s, 2, 10), v(6 * s, 0, 13.2), 0.26);
        skin.tri(v(0, -8, 14), v(5 * s, -9, 13), v(0, -10, 14), 0.34);
    }
    skin.tri(v(-3, -5, 14), v(0, -5, 18), v(3, -5, 14), 0.4);
}

fn tunic(p: Figure, rig: Rig, cloth: Part, hide: Part) void {
    const wool = ink(p, cloth);
    const leather = ink(p, hide);
    const belt = rig.hips.origin.lerp(rig.ribs.origin, 0.4);
    var hem = paper.ring(10, v(0, -6, 0), 23, 12);
    for (&hem, 0..) |*point, i| {
        point.y -= p.map.noise(63 + i) * 10;
        point.* = rig.hips.point(point.*);
        point.y = @max(0.4, point.y);
    }
    const waist = rig.ribs.at(belt);
    const lower = ringAt(waist, -3, 18, 11);
    const upper = ringAt(waist, 3, 18, 11);
    const ribs = ringAt(rig.ribs, 6, 24, 15);
    const shoulders = ringAt(rig.ribs, 16, 31, 12);
    const neck = ringAt(rig.ribs, 23, 12, 10);
    wool.join(&hem, &lower, 0.77);
    for (hem, 0..) |a, i| {
        const b = hem[(i + 1) % hem.len];
        if (a.y < 2 or b.y < 2) continue;
        const tip = a.lerp(b, 0.34).subtract(rig.hips.y.scale(4 + 8 * p.map.noise(48 + i)));
        wool.tri(a, b, tip, p.map.worn(i, 0.51));
    }
    leather.join(&lower, &upper, 1);
    wool.join(&upper, &ribs, 0.94);
    wool.join(&ribs, &shoulders, 1);
    wool.join(&shoulders, &neck, 0.88);
    wool.join(&neck, &ringAt(rig.head, -8, 14, 12), 0.71);
    const mantle = ringAt(rig.ribs, 8, 33, 17);
    const trim = ringAt(rig.ribs, 6, 34, 17.5);
    wool.join(&neck, &ringAt(rig.ribs, 18, 29, 14), 1.18);
    wool.join(&ringAt(rig.ribs, 18, 29, 14), &mantle, 1.09);
    wool.join(&mantle, &trim, 1.48);
    const strap = ink(model.framed(p, rig.ribs), hide);
    for (sides) |s| {
        strap.quad(v(-16, 18, 13 * s), v(-10, 18, 15 * s), v(3, 6, 18 * s), v(-4, 6, 18 * s), 1.28);
        strap.quad(v(-4, 6, 18 * s), v(3, 6, 18 * s), v(16, -16, 8 * s), v(10, -16, 10 * s), 1.08);
    }

    const hood = ink(model.framed(p, rig.head), cloth);
    const back = paper.section(10, v(0, 2, -11), v(1, 0, 0), up, 14, 14);
    const crown = paper.section(10, v(0, 2, 1), v(1, 0, 0), up, 18, 19);
    var brim = paper.section(10, v(0, 1, 10), v(1, 0, 0), up, 15, 16);
    for (&brim, 0..) |*point, i| point.z += point.y * 0.33 + p.map.noise(33 + i) * 2;
    hood.fan(v(0, 3, -17), &back, 0.65);
    hood.join(&back, &crown, 0.86);
    hood.join(&crown, &brim, 1.06);
    var edge = brim;
    for (&edge) |*point| point.* = point.scale(0.86);
    hood.join(&brim, &edge, 0.61);
    hood.join(&edge, &paper.section(10, v(0, 0, 0), v(1, 0, 0), up, 11, 12), 0.36);
}

fn ringAt(frame: Frame, y: f32, w: f32, d: f32) [10]V {
    return paper.section(10, frame.point(v(0, y, 0)), frame.x, frame.z, w, d);
}

test "remains fit their bounds and use only their own Look in every pose" {
    const Probe = struct {
        parts: std.EnumSet(Part) = .{},
        min_y: f32 = 1,
        max_y: f32 = 0,
        reach: f32 = 0,
        front: V = v(0, 0, 0),
        faces: usize = 0,

        pub fn face(self: *@This(), part: Part, a: V, b: V, c: V, _: rl.Color) void {
            self.parts.insert(part);
            self.faces += 1;
            for ([_]V{ a, b, c }) |pt| {
                self.min_y = @min(self.min_y, pt.y);
                self.max_y = @max(self.max_y, pt.y);
                self.reach = @max(self.reach, @import("calc.zig").lengthXZ(pt));
                if (pt.z > self.front.z) self.front = pt;
            }
        }
    };
    for (std.enums.values(Piece)) |piece| {
        const kind = placement.sameTag(placement.Kind, piece).?;
        const parts = wardrobe.Model.of(kind).parts();
        const bounds = piece.extents();
        for (0..16) |seed| {
            var probe = Probe{};
            scenery.build(kind, seed, false, .{}, &probe);
            try std.testing.expectEqual(parts.len, probe.parts.count());
            for (parts) |part| try std.testing.expect(probe.parts.contains(part));
            try std.testing.expect(probe.faces <= 800);
            try std.testing.expect(probe.min_y >= -0.06 and probe.min_y <= 0.03);
            try std.testing.expect(probe.max_y <= bounds.height and probe.reach <= bounds.reach);
            if (piece.pose() == .pointing) {
                try std.testing.expect(probe.front.z > 1 and probe.front.y < 0.06);
                try std.testing.expect(@abs(probe.front.x - 0.25) < 0.04);
            }
        }
    }
}

test "remains block the body but leave room for a separate pickup after turning" {
    const Editor = @import("editor.zig").Editor;
    const format = @import("map_format.zig");
    const jitter = @import("jitter.zig");
    const arena = @import("arena.zig");
    const scene = try arena.Arena.create();
    defer scene.destroy();
    var prng = std.Random.DefaultPrng.init(42);
    for (std.enums.values(Piece)) |piece| {
        var editor = Editor.init(null);
        defer editor.deinit();
        const kind = placement.sameTag(placement.Kind, piece).?;
        const id = try editor.place(.{ .kind = kind, .x = 3, .z = 0, .yaw = 90, .seed = 9 });
        const p = editor.map.at(id).?;
        const text = try format.placementText(std.testing.allocator, p);
        defer std.testing.allocator.free(text);
        const loaded = try format.parsePlacementText(text, format.version);
        try std.testing.expectEqual(kind, loaded.kind);
        try std.testing.expectEqual(p.yaw, jitter.reroll(loaded, prng.random()).yaw);
        const box = scenery.block(loaded).?;
        try std.testing.expect(kind.prop() and !kind.holdsItem() and !scenery.hidesSight(kind));
        try std.testing.expect(box.contains(3, 0) and !box.contains(3, 0.4));
        try std.testing.expectEqual(piece.pose() != .huddled, box.contains(3.6, 0));
        const item = try editor.place(.{ .kind = .cracked_fragment, .x = 3, .z = 0.48 });
        try scene.load(&editor.map);
        try std.testing.expect(!scene.fitsAt(v(3, 0, 0), arena.actor_radius));
        try std.testing.expect(scene.fitsAt(v(3, 0, 0.7), arena.actor_radius));
        try std.testing.expectEqual(@as(usize, 1), scene.items().len);
        _ = try editor.undo();
        try std.testing.expect(editor.map.at(item) == null and editor.map.at(id) != null);
    }
}
