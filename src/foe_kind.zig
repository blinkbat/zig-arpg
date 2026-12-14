const std = @import("std");

pub const slots = 192;

pub const placeable = [_]Kind{ .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede };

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
        return if (kind.split()) |child| 2 * child.slotsNeeded() else 1;
    }
};

pub const SwipeFamily = enum { pib, golem, twinned_centipede };

pub const Family = enum {
    pib,
    slime,
    bloat,
    golem,
    spine_spitter,
    twinned_centipede,

    pub fn of(kind: Kind) Family {
        return switch (kind) {
            .pib => .pib,
            .slime, .slime_half, .slime_quarter, .regal_slime => .slime,
            .bloat => .bloat,
            .golem => .golem,
            .spine_spitter => .spine_spitter,
            .twinned_centipede => .twinned_centipede,
        };
    }

    pub fn swipe(family: Family) ?SwipeFamily {
        return switch (family) {
            .pib => .pib,
            .golem => .golem,
            .twinned_centipede => .twinned_centipede,
            .slime, .bloat, .spine_spitter => null,
        };
    }
};
