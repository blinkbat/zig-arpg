const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const masonry = @import("masonry.zig");
const placement = @import("placement.zig");
const scenery = @import("scenery.zig");
const terrain = @import("terrain.zig");
const arena_props = @import("arena_props.zig");
const V = rl.Vector3;
const v = V.init;

pub const Breakage = enum {
    crate,
    barrel,
    plank,
    sack,
    weapon_rack,
    goods_table,
    bones,

    pub fn of(kind: placement.Kind) ?Breakage {
        return switch (kind) {
            .huddled_skeleton, .lying_skeleton, .pointing_skeleton => .bones,
            else => placement.sameTag(Breakage, kind),
        };
    }
};

pub fn fragile(kind: placement.Kind) bool {
    return Breakage.of(kind) != null;
}

pub fn sheds(kind: placement.Kind) bool {
    return switch (kind) {
        .bush, .mushroom_cluster, .puffballs => true,
        else => false,
    };
}

pub const Target = struct {
    id: u32,
    kind: placement.Kind,
    box: masonry.Block,
    solid: bool,
    broken: bool = false,
    opacity: f32 = 1,
    ready_at: f32 = 0,

    pub fn of(p: placement.Placement, ground: *const terrain.Ground) Target {
        const shape = scenery.block(p);
        const box = shape orelse blk: {
            const size: scenery.Solid = switch (p.kind) {
                .plank => .{ .half = 0.14, .depth = 0.7, .height = 0.16 },
                .bush => .{ .half = 0.45, .height = 0.95 },
                .mushroom_cluster => .{ .half = 0.42, .height = 0.52 },
                .puffballs => .{ .half = 0.36, .height = 0.32 },
                else => unreachable,
            };
            const bottom = masonry.floor_y + p.lift;
            break :blk scenery.leaned(p, .{
                .x = p.x,
                .z = p.z,
                .w = size.half * p.scale,
                .d = (size.depth orelse size.half) * p.scale,
                .turn = .of(p.yaw),
                .bottom = bottom,
                .top = bottom + size.height * p.scale,
            }).box;
        };
        return .{ .id = p.id, .kind = p.kind, .box = box, .solid = shape != null and !arena_props.belowGround(box, ground) };
    }

    pub fn center(t: *const Target) V {
        return v(t.box.x, (t.box.bottom + t.box.top) * 0.5, t.box.z);
    }

    pub fn closestFoot(t: *const Target, origin: V) V {
        const box = t.box;
        const local = box.local(origin.x, origin.z);
        const edge = box.world(std.math.clamp(local.x, -box.w, box.w), std.math.clamp(local.y, -box.d, box.d));
        return v(edge.x, box.bottom - masonry.floor_y, edge.y);
    }

    pub fn advance(t: *Target, dt: f32) void {
        t.opacity = calc.fadeToward(t.opacity, !t.broken, dt / 0.12);
    }
};
