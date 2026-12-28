const std = @import("std");
const enum_fields = @import("enum_fields.zig");

pub const Consumable = enum {
    cracked_fragment,
    murkberry,

    pub fn name(item: Consumable) [:0]const u8 {
        return switch (item) {
            .cracked_fragment => "Cracked Fragment",
            .murkberry => "Murkberry",
        };
    }

    pub fn fragments(item: Consumable) u16 {
        return switch (item) {
            .cracked_fragment => 20,
            .murkberry => 0,
        };
    }
};

pub const BeltItem = enum {
    life,
    mana,
    cracked_fragment,
    murkberry,

    pub fn of(kind: Consumable) BeltItem {
        return switch (kind) {
            inline else => |tag| @field(BeltItem, @tagName(tag)),
        };
    }

    pub fn consumable(item: BeltItem) ?Consumable {
        return switch (item) {
            .life, .mana => null,
            inline else => |kind| @field(Consumable, @tagName(kind)),
        };
    }

    pub fn name(item: BeltItem) [:0]const u8 {
        return switch (item) {
            .life => "Life flask",
            .mana => "Mana flask",
            else => item.consumable().?.name(),
        };
    }
};

pub const Belt = struct {
    pub const capacity = 5;
    pub const starting: Belt = .{ .slots = .{ .life, null, null, null, null } };

    slots: [capacity]?BeltItem = .{ .life, .mana, null, null, null },
    index: u8 = 0,

    pub fn current(belt: Belt) ?BeltItem {
        return belt.slots[belt.index];
    }

    pub fn slotOf(belt: Belt, item: BeltItem) ?usize {
        return std.mem.indexOfScalar(?BeltItem, &belt.slots, item);
    }

    pub fn put(belt: *Belt, slot: usize, item: ?BeltItem) void {
        if (item) |kind| if (belt.slotOf(kind)) |old| {
            belt.slots[old] = null;
            if (old == belt.index) belt.index = @intCast(slot);
        };
        belt.slots[slot] = item;
        if (belt.current() == null) belt.first();
    }

    pub fn add(belt: *Belt, item: BeltItem) void {
        const free = std.mem.indexOfScalar(?BeltItem, &belt.slots, null) orelse return;
        belt.put(free, item);
    }

    pub fn remove(belt: *Belt, item: BeltItem) void {
        if (belt.slotOf(item)) |slot| belt.put(slot, null);
    }

    pub fn first(belt: *Belt) void {
        belt.index = 0;
        if (belt.current() == null) belt.cycle();
    }

    pub fn cycle(belt: *Belt) void {
        for (1..capacity) |step| {
            const next = (belt.index + step) % capacity;
            if (belt.slots[next] == null) continue;
            belt.index = @intCast(next);
            return;
        }
    }

    pub fn valid(belt: Belt, pouch: Pouch) bool {
        if (belt.index >= capacity) return false;
        for (belt.slots, 0..) |entry, i| {
            const item = entry orelse continue;
            if (belt.current() == null or belt.slotOf(item) != i) return false;
            if (item.consumable()) |kind| if (pouch.count(kind) == 0) return false;
        }
        return true;
    }
};

pub const Stack = struct { item: Consumable, count: u16 };

pub const Pouch = struct {
    const Counts = std.enums.EnumFieldStruct(Consumable, u16, 0);
    counts: Counts = .{},

    pub fn count(pouch: Pouch, item: Consumable) u16 {
        return enum_fields.at(&pouch.counts, item).*;
    }

    pub fn add(pouch: *Pouch, item: Consumable, quantity: u16) u16 {
        const held = enum_fields.at(&pouch.counts, item);
        const before = held.*;
        held.* +|= quantity;
        return held.* - before;
    }

    pub fn remove(pouch: *Pouch, item: Consumable, quantity: u16) void {
        enum_fields.at(&pouch.counts, item).* -= quantity;
    }

    pub fn usable(pouch: Pouch, item: Consumable, purse: u16) u16 {
        return switch (item) {
            .cracked_fragment => @min(pouch.count(item), (std.math.maxInt(u16) - purse) / item.fragments()),
            .murkberry => @min(pouch.count(item), 1),
        };
    }
};

test "cycling skips gaps, holding returns to the first assignment and an empty belt stays empty" {
    var belt = Belt{};
    belt.put(0, null);
    belt.put(4, .murkberry);
    belt.cycle();
    try std.testing.expect(belt.current() == .murkberry);
    belt.cycle();
    try std.testing.expect(belt.current() == .mana);
    belt.cycle();
    belt.first();
    try std.testing.expect(belt.current() == .mana);
    belt.put(1, null);
    try std.testing.expect(belt.current() == .murkberry);
    belt.put(4, null);
    belt.cycle();
    try std.testing.expect(belt.current() == null);
    belt.put(3, .life);
    try std.testing.expect(belt.current() == .life);
}

test "moving the selected item between belt slots keeps it selected" {
    var belt = Belt{};
    belt.put(4, .life);
    try std.testing.expect(belt.current() == .life and belt.index == 4);
    belt.put(0, .mana);
    try std.testing.expect(belt.current() == .life);
}

test "invalid selections, duplicate assignments and missing stacks cannot load" {
    var belt = Belt{};
    belt.index = Belt.capacity;
    try std.testing.expect(!belt.valid(.{}));
    belt.index = 0;
    belt.slots[1] = .life;
    try std.testing.expect(!belt.valid(.{}));
    belt.slots[1] = .murkberry;
    try std.testing.expect(!belt.valid(.{}));
}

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
