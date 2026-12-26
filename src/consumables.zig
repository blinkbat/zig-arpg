const std = @import("std");

pub const Consumable = enum {
    cracked_fragment,

    pub fn name(item: Consumable) [:0]const u8 {
        return switch (item) {
            .cracked_fragment => "Cracked Fragment",
        };
    }

    pub fn fragments(item: Consumable) u16 {
        return switch (item) {
            .cracked_fragment => 20,
        };
    }
};

pub const Stack = struct { item: Consumable, count: u16 };

pub const Pouch = struct {
    const Counts = std.enums.EnumFieldStruct(Consumable, u16, 0);
    counts: Counts = .{},

    fn slot(pouch: *Pouch, item: Consumable) *u16 {
        return switch (item) {
            inline else => |tag| &@field(pouch.counts, @tagName(tag)),
        };
    }

    pub fn count(pouch: Pouch, item: Consumable) u16 {
        return switch (item) {
            inline else => |tag| @field(pouch.counts, @tagName(tag)),
        };
    }

    pub fn add(pouch: *Pouch, item: Consumable, quantity: u16) u16 {
        const held = pouch.slot(item);
        const before = held.*;
        held.* +|= quantity;
        return held.* - before;
    }

    pub fn remove(pouch: *Pouch, item: Consumable, quantity: u16) void {
        pouch.slot(item).* -= quantity;
    }

    pub fn usable(pouch: Pouch, item: Consumable, purse: u16) u16 {
        return @min(pouch.count(item), (std.math.maxInt(u16) - purse) / item.fragments());
    }
};

test "a pouch counts only what fits and offers only what the purse can hold" {
    const most = std.math.maxInt(u16);
    var pouch = Pouch{};
    try std.testing.expectEqual(@as(u16, 3), pouch.add(.cracked_fragment, 3));
    try std.testing.expectEqual(@as(u16, 3), pouch.usable(.cracked_fragment, 0));
    const worth = Consumable.cracked_fragment.fragments();
    try std.testing.expectEqual(@as(u16, 2), pouch.usable(.cracked_fragment, most - 2 * worth));
    try std.testing.expectEqual(@as(u16, 0), pouch.usable(.cracked_fragment, most - worth + 1));
    try std.testing.expectEqual(most - 3, pouch.add(.cracked_fragment, most));
    try std.testing.expectEqual(@as(u16, 0), pouch.add(.cracked_fragment, 1));
    pouch.remove(.cracked_fragment, most - 1);
    try std.testing.expectEqual(@as(u16, 1), pouch.count(.cracked_fragment));
}
