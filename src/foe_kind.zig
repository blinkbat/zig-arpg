const std = @import("std");

pub const slots = 512;

pub const placeable = [_]Kind{ .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad };

comptime {
    var listed = std.EnumSet(Kind).initEmpty();
    for (placeable) |kind| {
        if (listed.contains(kind)) @compileError("duplicate foe placement for " ++ @tagName(kind));
        listed.insert(kind);
    }
    for (std.enums.values(Kind)) |kind| {
        if (listed.contains(kind) != kind.canPlace()) @compileError("foe placement list disagrees for " ++ @tagName(kind));
    }
}

pub fn placementTable(comptime T: type) std.EnumArray(T, ?Kind) {
    var table = std.EnumArray(T, ?Kind).initFill(null);
    for (placeable) |kind| {
        if (!@hasField(T, @tagName(kind))) @compileError(@typeName(T) ++ " lacks " ++ @tagName(kind));
        table.set(@field(T, @tagName(kind)), kind);
    }
    return table;
}

pub const Kind = enum {
    pib,
    slime,
    slime_half,
    slime_quarter,
    bloat,
    golem,
    spine_spitter,
    regal_slime,
    twinned_centipede,
    mother_lantern,
    larva,
    great_twinned_toad,

    pub fn canPlace(kind: Kind) bool {
        return kind != .slime_half and kind != .slime_quarter;
    }

    pub fn split(kind: Kind) ?Kind {
        return switch (kind) {
            .slime => .slime_half,
            .slime_half => .slime_quarter,
            else => null,
        };
    }

    pub fn slotsNeeded(kind: Kind) usize {
        if (kind == .mother_lantern) return 1 + @as(usize, @import("foe.zig").Lantern.brood_cap);
        return if (kind.split()) |child| 2 * child.slotsNeeded() else 1;
    }
};

pub const SwipeFamily = enum { pib, golem, twinned_centipede, mother_lantern, larva, great_twinned_toad };

pub const Family = enum {
    pib,
    slime,
    bloat,
    golem,
    spine_spitter,
    twinned_centipede,
    mother_lantern,
    larva,
    great_twinned_toad,

    pub fn of(kind: Kind) Family {
        return switch (kind) {
            .pib => .pib,
            .slime, .slime_half, .slime_quarter, .regal_slime => .slime,
            .bloat => .bloat,
            .golem => .golem,
            .spine_spitter => .spine_spitter,
            .twinned_centipede => .twinned_centipede,
            .mother_lantern => .mother_lantern,
            .larva => .larva,
            .great_twinned_toad => .great_twinned_toad,
        };
    }

    pub fn swipe(family: Family) ?SwipeFamily {
        return switch (family) {
            .pib => .pib,
            .golem => .golem,
            .twinned_centipede => .twinned_centipede,
            .larva => .larva,
            .great_twinned_toad => .great_twinned_toad,
            .mother_lantern => .mother_lantern,
            .slime, .bloat, .spine_spitter => null,
        };
    }
};
