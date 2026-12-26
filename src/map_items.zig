const std = @import("std");
const armor = @import("armor.zig");
const Consumable = @import("consumables.zig").Consumable;
const progression = @import("progression.zig");

pub const Gear = union(enum) {
    weapon: progression.Item,
    armor: armor.Piece,

    fn name(gear: Gear) [:0]const u8 {
        return switch (gear) {
            inline else => |item| item.name(),
        };
    }
};

pub fn migratedLootTag(text: []const u8) ?[]const u8 {
    return if (std.mem.eql(u8, text, "cracked_soul")) @tagName(Item.cracked_fragment) else null;
}

pub fn lootTag(comptime T: type, text: []const u8) ?T {
    return std.meta.stringToEnum(T, migratedLootTag(text) orelse text);
}

pub const Item = enum {
    cracked_fragment,
    sword,
    bow,
    mace,
    poleaxe,
    wand,
    staff,
    buckler,
    spear,
    arrows,
    hookshot,
    patched_cap,
    padded_vest,
    worn_boots,

    pub fn name(i: Item) [:0]const u8 {
        return switch (i) {
            .cracked_fragment => Consumable.cracked_fragment.name(),
            .arrows => "Arrows",
            inline else => |item| (comptime item.gear().?).name(),
        };
    }

    pub fn gear(i: Item) ?Gear {
        return switch (i) {
            .cracked_fragment, .arrows => null,
            inline else => |item| if (@hasField(armor.Piece, @tagName(item)))
                .{ .armor = @field(armor.Piece, @tagName(item)) }
            else
                .{ .weapon = @field(progression.Item, @tagName(item)) },
        };
    }
};

comptime {
    for (std.enums.values(progression.Item)) |weapon| if (weapon != .empty) requireTag(@tagName(weapon));
    for (std.enums.values(armor.Piece)) |piece| requireTag(@tagName(piece));
    for (std.enums.values(Consumable)) |item| requireTag(@tagName(item));
}

fn requireTag(comptime name: []const u8) void {
    if (!@hasField(Item, name)) @compileError("item has no map loot tag: " ++ name);
}

pub const Loot = struct {
    pub const items = std.enums.values(Item);
    pub const default = one(.cracked_fragment);
    const Counts = std.enums.EnumFieldStruct(Item, u8, 0);
    counts: Counts = .{},

    pub fn one(item: Item) Loot {
        var loot = Loot{};
        loot.set(item, 1);
        return loot;
    }

    pub fn count(loot: Loot, item: Item) u8 {
        return switch (item) {
            inline else => |tag| @field(loot.counts, @tagName(tag)),
        };
    }

    pub fn set(loot: *Loot, item: Item, quantity: u8) void {
        switch (item) {
            inline else => |tag| @field(loot.counts, @tagName(tag)) = quantity,
        }
    }

    pub fn total(loot: Loot) u16 {
        var quantity: u16 = 0;
        inline for (items) |item| quantity += loot.count(item);
        return quantity;
    }

    pub fn first(loot: Loot) ?Item {
        for (items) |item| if (loot.count(item) != 0) return item;
        return null;
    }

    pub fn eql(a: Loot, b: Loot) bool {
        return std.meta.eql(a.counts, b.counts);
    }

    pub fn read(text: []const u8) !Loot {
        var loot = Loot{};
        var entries = std.mem.splitScalar(u8, text, ',');
        while (entries.next()) |entry| {
            if (entry.len == 0) return error.MissingValue;
            const star = std.mem.indexOfScalar(u8, entry, '*') orelse entry.len;
            const item = lootTag(Item, entry[0..star]) orelse return error.UnknownOption;
            const quantity = if (star == entry.len) 1 else try std.fmt.parseInt(u8, entry[star + 1 ..], 10);
            if (quantity == 0 or loot.count(item) != 0) return error.ValueOutOfRange;
            loot.set(item, quantity);
        }
        return loot;
    }

    pub fn write(loot: Loot, out: anytype) !void {
        var comma = false;
        for (items) |item| {
            const quantity = loot.count(item);
            if (quantity == 0) continue;
            if (comma) try out.writeByte(',');
            try out.writeAll(@tagName(item));
            if (quantity != 1) try out.print("*{d}", .{quantity});
            comma = true;
        }
    }
};
