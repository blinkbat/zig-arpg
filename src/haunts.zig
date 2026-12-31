const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const List = @import("list.zig").List;
const Flags = @import("list.zig").Flags;
const placement = @import("placement.zig");
const placing = @import("placing.zig");
const scenery = @import("scenery.zig");
const terrain_grid = @import("terrain_grid.zig");
const wardrobe = @import("wardrobe.zig");
const V = rl.Vector3;
const v = V.init;

pub const Kind = enum {
    caps,
    crystals,

    pub fn of(kind: placement.Kind) ?Kind {
        return switch (kind) {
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
    pub fn of(p: placement.Placement, fitting: wardrobe.Fitting) Haunt {
        const pose = placing.Placing.of(p);
        const size = scenery.extents(p.kind);
        return .{
            .foot = pose.apply(calc.zero),
            .perch = pose.apply(v(0, size.height, 0)),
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

pub const spacing: f32 = 6;
const side: usize = @intFromFloat(@ceil(terrain_grid.max_floor / spacing));

pub fn within(comptime reach: f32) usize {
    const across: usize = @intFromFloat(@ceil(2 * reach / spacing));
    return (across + 1) * (across + 1);
}

// At most one haunt of each kind per tile, so dense beds stay quiet and counts stay bounded.
pub const Haunts = struct {
    lists: std.EnumArray(Kind, List(Haunt)) = .initFill(.{}),
    taken: std.EnumArray(Kind, Flags) = .initFill(.{}),

    pub fn clear(h: *Haunts) void {
        for (&h.lists.values) |*list| list.clear();
        for (&h.taken.values) |*tiles| tiles.clear();
    }

    pub fn deinit(h: *Haunts) void {
        for (&h.lists.values) |*list| list.deinit();
        for (&h.taken.values) |*tiles| tiles.deinit();
    }

    pub fn isEmpty(h: *const Haunts) bool {
        for (&h.lists.values, &h.taken.values) |*list, *tiles| if (list.len != 0 or tiles.count() != 0) return false;
        return true;
    }

    // `p` is seated on the ground.
    pub fn add(h: *Haunts, p: placement.Placement, fitting: wardrobe.Fitting) void {
        h.take(Offer.of(p, fitting) orelse return);
    }

    pub const Offer = struct {
        kind: Kind,
        tile: usize,
        haunt: Haunt,

        pub fn of(p: placement.Placement, fitting: wardrobe.Fitting) ?Offer {
            const kind = Kind.of(p.kind) orelse return null;
            return .{ .kind = kind, .tile = tileAt(p.x, p.z) orelse return null, .haunt = .of(p, fitting) };
        }
    };

    pub fn take(h: *Haunts, offer: Offer) void {
        const tiles = h.taken.getPtr(offer.kind);
        if (tiles.isSet(offer.tile)) return;
        tiles.set(offer.tile);
        h.lists.getPtr(offer.kind).add(offer.haunt);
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
    defer haunts.deinit();
    for (0..40) |i| haunts.add(.{ .kind = .crystal_ridge, .x = 0.1 * @as(f32, @floatFromInt(i)), .z = 1, .seed = i }, .{});
    try std.testing.expectEqual(@as(usize, 1), haunts.of(.crystals).len);
    haunts.add(.{ .kind = .crystal_ridge, .x = 0.1 + spacing, .z = 1 }, .{});
    haunts.add(.{ .kind = .bellcap, .x = 0.1, .z = 1 }, .{});
    haunts.add(.{ .kind = .grass, .x = 30, .z = 1 }, .{});
    try std.testing.expectEqual(@as(usize, 2), haunts.of(.crystals).len);
    try std.testing.expectEqual(@as(usize, 1), haunts.of(.caps).len);
    haunts.clear();
    haunts.add(.{ .kind = .crystal_ridge, .x = 0.1, .z = 1 }, .{});
    try std.testing.expectEqual(@as(usize, 1), haunts.of(.crystals).len);
}
