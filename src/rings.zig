const std = @import("std");
const passives = @import("passive_nodes.zig");
const riposte_window = @import("hero_action.zig").riposte_window;
const Bonus = passives.Bonus;
const enum_fields = @import("enum_fields.zig");

pub const Ring = enum {
    copper_band,
    runners_ring,
    clouded_glass_ring,
    moss_ring,
    clotted_ring,
    pewter_knot,
    magpie_ring,
    duelists_ring,
    mourners_ring,

    pub fn name(ring: Ring) [:0]const u8 {
        return switch (ring) {
            .copper_band => "Copper Band",
            .runners_ring => "Runner's Ring",
            .clouded_glass_ring => "Clouded Glass Ring",
            .moss_ring => "Moss Ring",
            .clotted_ring => "Clotted Ring",
            .pewter_knot => "Pewter Knot",
            .magpie_ring => "Magpie Ring",
            .duelists_ring => "Duelist's Ring",
            .mourners_ring => "Mourner's Ring",
        };
    }

    pub fn bonus(ring: Ring) ?Bonus {
        return switch (ring) {
            .copper_band => .modifying(.max_health, 100),
            .runners_ring => .modifying(.max_stamina, 30),
            .clouded_glass_ring => .modifying(.max_mana, 20),
            .moss_ring => .modifying(.poison_resist, 50),
            .clotted_ring => .modifying(.bleed_resist, 50),
            .pewter_knot => .modifying(.confusion_resist, 50),
            .magpie_ring => .modifying(.item_drops, 100),
            .duelists_ring => .modifying(.riposte_damage, 100),
            .mourners_ring => null,
        };
    }

    pub fn lines(ring: Ring) []const [:0]const u8 {
        return switch (ring) {
            inline else => |tag| comptime tag.described(),
        };
    }

    fn described(comptime ring: Ring) []const [:0]const u8 {
        return switch (ring) {
            .mourners_ring => &.{ "Keep 100% of Fragments on death", "Breaks when it saves them" },
            .duelists_ring => &.{ ring.written(), std.fmt.comptimePrint("Next strike within {d} s of a parry", .{riposte_window}) },
            else => &.{ring.written()},
        };
    }

    fn written(comptime ring: Ring) [:0]const u8 {
        @setEvalBranchQuota(20_000);
        var buf: Bonus.Text.Buffer = undefined;
        return std.fmt.comptimePrint("{s}", .{ring.bonus().?.print(&buf)});
    }
};

pub const Rings = struct {
    pub const slots = 4;
    pub const every_ring: Rings = .{ .owned = enum_fields.every(Ring), .unlocked = slots };

    owned: enum_fields.Flags(Ring) = .{},
    worn: [slots]?Ring = @splat(null),
    unlocked: u8 = 1,

    pub fn active(r: *const Rings) []const ?Ring {
        return r.worn[0..@min(r.unlocked, slots)];
    }

    pub fn collect(r: *Rings, ring: Ring) void {
        enum_fields.at(&r.owned, ring).* = true;
    }

    pub fn owns(r: Rings, ring: Ring) bool {
        return enum_fields.at(&r.owned, ring).*;
    }

    pub fn slotOf(r: Rings, ring: Ring) ?usize {
        for (r.active(), 0..) |worn, i| if (worn == ring) return i;
        return null;
    }

    pub fn wear(r: *Rings, slot: usize, ring: ?Ring) void {
        if (slot >= r.active().len) return;
        if (ring) |next| {
            if (!r.owns(next)) return;
            if (r.slotOf(next)) |previous| r.worn[previous] = null;
        }
        r.worn[slot] = ring;
    }

    pub fn destroy(r: *Rings, ring: Ring) void {
        if (r.slotOf(ring)) |slot| r.worn[slot] = null;
        enum_fields.at(&r.owned, ring).* = false;
    }

    pub fn valid(r: Rings) bool {
        if (r.unlocked == 0 or r.unlocked > slots) return false;
        for (r.worn, 0..) |worn, i| {
            const ring = worn orelse continue;
            if (!r.owns(ring) or r.slotOf(ring) != i) return false;
        }
        return true;
    }
};

test "collecting rings leaves only the first slot open and a locked slot cannot take a worn ring" {
    var rings = Rings{};
    rings.collect(.moss_ring);
    rings.collect(.copper_band);
    rings.wear(0, .moss_ring);
    for (1..Rings.slots) |slot| {
        rings.wear(slot, .moss_ring);
        rings.wear(slot, .copper_band);
        try std.testing.expectEqual(Ring.moss_ring, rings.worn[0].?);
        try std.testing.expectEqual(null, rings.worn[slot]);
    }
    try std.testing.expect(rings.valid());
    rings.worn[1] = .copper_band;
    try std.testing.expect(!rings.valid());
    try std.testing.expectEqual(null, rings.slotOf(.copper_band));
    rings.unlocked = 2;
    try std.testing.expect(rings.valid());
    try std.testing.expect(!(Rings{ .unlocked = 0 }).valid());
    try std.testing.expect(!(Rings{ .unlocked = Rings.slots + 1 }).valid());
}

test "a ring is worn once, moves between slots and needs to be owned" {
    var rings = Rings{ .unlocked = Rings.slots };
    for (std.enums.values(Ring)) |ring| {
        rings.wear(0, ring);
        try std.testing.expectEqual(null, rings.slotOf(ring));
        rings.collect(ring);
        for (0..Rings.slots) |slot| {
            rings.wear(slot, ring);
            try std.testing.expectEqual(slot, rings.slotOf(ring).?);
            for (rings.worn, 0..) |worn, i| try std.testing.expectEqual(i == slot, worn == ring);
            try std.testing.expect(rings.valid());
        }
        var doubled = rings;
        doubled.worn[0] = ring;
        try std.testing.expect(!doubled.valid());
        rings.destroy(ring);
        try std.testing.expect(!rings.owns(ring) and rings.valid());
        try std.testing.expectEqual(Rings{ .unlocked = Rings.slots }, rings);
    }
}

test "every ring states its effect as a number" {
    for (std.enums.values(Ring)) |ring| {
        const text = ring.lines()[0];
        try std.testing.expect(std.mem.indexOfAny(u8, text, "123456789") != null);
        const bonus = ring.bonus() orelse continue;
        var buf: Bonus.Text.Buffer = undefined;
        try std.testing.expectEqualStrings(bonus.print(&buf), text);
    }
}
