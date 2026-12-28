const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const placement = @import("placement.zig");
const placing = @import("placing.zig");
const scenery = @import("scenery.zig");
const terrain_grid = @import("terrain_grid.zig");
const wardrobe = @import("wardrobe.zig");
const V = rl.Vector3;
const v = V.init;

pub const Kind = enum {
    reeds,
    caps,
    crystals,

    pub fn of(kind: placement.Kind) ?Kind {
        return switch (kind) {
            .cattails => .reeds,
            .broadcap, .bellcap, .tablecap => .caps,
            .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge, .crystal_growth, .floor_crystals, .wall_crystals => .crystals,
            else => null,
        };
    }
};

pub const Haunt = struct {
    foot: V,
    perch: V,
    reach: f32,
    seed: u64,
    part: wardrobe.Part,
    fitting: wardrobe.Fitting,

    // `p` is seated on the ground.
    pub fn of(kind: Kind, p: placement.Placement, fitting: wardrobe.Fitting) Haunt {
        const pose = placing.Placing.of(p);
        const size = scenery.extents(p.kind);
        const local = if (kind == .reeds) reedTop(p) else v(0, size.height, 0);
        return .{
            .foot = pose.apply(calc.zero),
            .perch = pose.apply(local),
            .reach = size.reach * pose.scale,
            .seed = p.seed ^ @as(u64, @as(u32, @bitCast(p.x))) << 32 ^ @as(u32, @bitCast(p.z)),
            .part = wardrobe.Model.mainPart(p.kind),
            .fitting = fitting,
        };
    }

    pub fn height(h: *const Haunt) f32 {
        return h.perch.y - h.foot.y;
    }

    pub fn prng(h: *const Haunt) std.Random.DefaultPrng {
        return .init(h.seed);
    }
};

const TopOf = struct {
    part: wardrobe.Part,
    top: V = calc.zero,

    pub fn face(s: *TopOf, part: wardrobe.Part, a: V, b: V, c: V, _: rl.Color) void {
        if (part != s.part) return;
        for ([_]V{ a, b, c }) |p| if (p.y > s.top.y) {
            s.top = p;
        };
    }
};

fn reedTop(p: placement.Placement) V {
    var sink = TopOf{ .part = .cattail_heads };
    scenery.build(p.kind, p.seed, false, .{}, &sink);
    return sink.top;
}

pub const spacing: f32 = 6;
const side: usize = @intFromFloat(@ceil(terrain_grid.max_floor / spacing));
const capacity = side * side;

pub fn within(comptime reach: f32) usize {
    const across: usize = @intFromFloat(@ceil(2 * reach / spacing));
    return (across + 1) * (across + 1);
}

// At most one haunt of each kind per tile, so dense beds stay quiet and counts stay bounded.
pub const Haunts = struct {
    lists: std.EnumArray(Kind, std.BoundedArray(Haunt, capacity)) = .initFill(.{}),
    taken: std.EnumArray(Kind, std.StaticBitSet(capacity)) = .initFill(.initEmpty()),

    pub fn clear(h: *Haunts) void {
        for (&h.lists.values) |*list| list.len = 0;
        for (&h.taken.values) |*tiles| tiles.* = .initEmpty();
    }

    pub fn isEmpty(h: *const Haunts) bool {
        for (&h.lists.values, &h.taken.values) |*list, *tiles| if (list.len != 0 or tiles.count() != 0) return false;
        return true;
    }

    pub fn add(h: *Haunts, p: placement.Placement, fitting: wardrobe.Fitting) void {
        const kind = Kind.of(p.kind) orelse return;
        const tile = tileAt(p.x, p.z) orelse return;
        const tiles = h.taken.getPtr(kind);
        if (tiles.isSet(tile)) return;
        tiles.set(tile);
        h.lists.getPtr(kind).appendAssumeCapacity(.of(kind, p, fitting));
    }

    pub fn of(h: *const Haunts, kind: Kind) []const Haunt {
        return h.lists.getPtrConst(kind).constSlice();
    }
};

fn tileAt(x: f32, z: f32) ?usize {
    const i = tileIndex(x) orelse return null;
    const j = tileIndex(z) orelse return null;
    return j * side + i;
}

fn tileIndex(x: f32) ?usize {
    const at = (x + terrain_grid.max_floor / 2) / spacing;
    if (at < 0 or at >= @as(f32, @floatFromInt(side))) return null;
    return @intFromFloat(at);
}

test "a crowded bed offers one haunt per tile and clearing frees them all" {
    var haunts = Haunts{};
    for (0..40) |i| haunts.add(.{ .kind = .cattails, .x = 0.1 * @as(f32, @floatFromInt(i)), .z = 1, .seed = i }, .{});
    try std.testing.expectEqual(@as(usize, 1), haunts.of(.reeds).len);
    haunts.add(.{ .kind = .cattails, .x = 0.1 + spacing, .z = 1 }, .{});
    haunts.add(.{ .kind = .bellcap, .x = 0.1, .z = 1 }, .{});
    haunts.add(.{ .kind = .grass, .x = 30, .z = 1 }, .{});
    try std.testing.expectEqual(@as(usize, 2), haunts.of(.reeds).len);
    try std.testing.expectEqual(@as(usize, 1), haunts.of(.caps).len);
    try std.testing.expectEqual(@as(usize, 0), haunts.of(.crystals).len);
    haunts.clear();
    haunts.add(.{ .kind = .cattails, .x = 0.1, .z = 1 }, .{});
    try std.testing.expectEqual(@as(usize, 1), haunts.of(.reeds).len);
}

test "a reed's perch is the top of its own tallest cattail head at any scale and turn" {
    for (0..16) |seed| {
        const plain = placement.Placement{ .kind = .cattails, .x = 0, .z = 0, .seed = seed };
        const top = reedTop(plain);
        try std.testing.expect(top.y > 0.9 and top.y < scenery.extents(.cattails).height);
        var turned = plain;
        turned.x = 4;
        turned.z = -3;
        turned.yaw = 130;
        turned.scale = 1.2;
        turned.lift = 1;
        const haunt = Haunt.of(.reeds, turned, .{});
        try std.testing.expectApproxEqAbs(1.2 * top.y, haunt.height(), 1e-4);
        try std.testing.expectApproxEqAbs(1.2 * @sqrt(top.x * top.x + top.z * top.z), calc.distXZ(haunt.perch, haunt.foot), 1e-4);
    }
}
