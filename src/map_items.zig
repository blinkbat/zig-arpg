const std = @import("std");
const armor = @import("armor.zig");
const enum_fields = @import("enum_fields.zig");
const Consumable = @import("consumables.zig").Consumable;
const progression = @import("progression.zig");
const Ring = @import("rings.zig").Ring;
const Note = @import("notes.zig").Note;

pub const Gear = union(enum) {
    weapon: progression.Item,
    armor: armor.Piece,
    ring: Ring,
    scroll: progression.Spell,

    fn name(gear: Gear) [:0]const u8 {
        return switch (gear) {
            .scroll => |spell| spell.scrollName(),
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

const scroll_suffix = "_scroll";

pub const Item = enum {
    cracked_fragment,
    chipped_fragment,
    balanced_fragment,
    prismatic_fragment,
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
    copper_band,
    runners_ring,
    clouded_glass_ring,
    moss_ring,
    clotted_ring,
    pewter_knot,
    magpie_ring,
    duelists_ring,
    mourners_ring,
    firebolt_scroll,
    empty_flask,
    murkberry,
    barbed_hookshot,
    flame_bow,
    black_widow,
    mirror_shield,
    moth_lantern,
    brineberry,
    firebomb,
    poison_vial,
    rancid_meat,
    glowcap_morsel,
    smokebomb,
    firefly_wax,
    duskroot,
    crystal_echo,
    bloodcap,
    pitch_jar,
    ice_arrows,
    sporetenders_hood,
    needlepoint,

    pub fn name(i: Item) [:0]const u8 {
        return switch (i) {
            .arrows => "Arrows",
            .ice_arrows => "Ice Arrows",
            .empty_flask => "Empty Flask",
            inline else => |item| if (comptime item.consumable()) |kind| kind.name() else (comptime item.gear().?).name(),
        };
    }

    pub fn ammo(i: Item) ?progression.Ammo {
        return switch (i) {
            .arrows => .normal,
            .ice_arrows => .ice,
            else => null,
        };
    }

    pub fn consumable(i: Item) ?Consumable {
        return switch (i) {
            inline else => |item| if (@hasField(Consumable, @tagName(item))) @field(Consumable, @tagName(item)) else null,
        };
    }

    pub fn gear(i: Item) ?Gear {
        return switch (i) {
            .arrows, .ice_arrows, .empty_flask => null,
            inline else => |item| if (comptime item.consumable() != null)
                null
            else if (comptime std.mem.endsWith(u8, @tagName(item), scroll_suffix))
                .{ .scroll = @field(progression.Spell, @tagName(item)[0 .. @tagName(item).len - scroll_suffix.len]) }
            else if (@hasField(armor.Piece, @tagName(item)))
                .{ .armor = @field(armor.Piece, @tagName(item)) }
            else if (@hasField(Ring, @tagName(item)))
                .{ .ring = @field(Ring, @tagName(item)) }
            else
                .{ .weapon = @field(progression.Item, @tagName(item)) },
        };
    }
};

comptime {
    var tags = std.EnumSet(Item).initMany(&.{ .arrows, .ice_arrows, .empty_flask });
    for (std.enums.values(progression.Item)) |weapon| if (weapon != .empty) requireTag(&tags, @tagName(weapon));
    for (.{ armor.Piece, Ring, Consumable }) |T| {
        for (std.enums.values(T)) |item| requireTag(&tags, @tagName(item));
    }
    for (std.enums.values(progression.Spell)) |spell| requireTag(&tags, @tagName(spell) ++ scroll_suffix);
    if (tags.count() != std.enums.values(Item).len) @compileError("unassigned map loot tag");
}

fn requireTag(tags: *std.EnumSet(Item), comptime name: []const u8) void {
    if (!@hasField(Item, name)) @compileError("item has no map loot tag: " ++ name);
    const tag = @field(Item, name);
    if (tags.contains(tag)) @compileError("ambiguous map loot tag: " ++ name);
    tags.insert(tag);
}

pub const Loot = struct {
    pub const items = std.enums.values(Item);
    pub const default = one(.cracked_fragment);
    const Counts = std.enums.EnumFieldStruct(Item, u8, 0);
    const no_items = "none";
    counts: Counts = .{},
    note: ?Note = null,

    pub fn one(item: Item) Loot {
        var loot = Loot{};
        loot.set(item, 1);
        return loot;
    }

    pub fn count(loot: Loot, item: Item) u8 {
        return enum_fields.at(&loot.counts, item).*;
    }

    pub fn set(loot: *Loot, item: Item, quantity: u8) void {
        enum_fields.at(&loot.counts, item).* = quantity;
    }

    pub fn total(loot: Loot) u16 {
        var quantity: u16 = @intFromBool(loot.note != null);
        inline for (items) |item| quantity += loot.count(item);
        return quantity;
    }

    pub fn first(loot: Loot) ?Item {
        for (items) |item| if (loot.count(item) != 0) return item;
        return null;
    }

    pub fn eql(a: Loot, b: Loot) bool {
        return std.meta.eql(a, b);
    }

    // Rewording a note must not refill a chest the player already emptied.
    pub fn sameKinds(a: Loot, b: Loot) bool {
        return std.meta.eql(a.counts, b.counts) and (a.note == null) == (b.note == null);
    }

    pub fn soleName(loot: Loot) ?[:0]const u8 {
        if (loot.total() != 1) return null;
        return if (loot.note) |note| note.title() else loot.first().?.name();
    }

    // Saves record a lone item by its tag alone and anything else in full.
    pub fn savedTag(loot: Loot) Item {
        return loot.first() orelse .cracked_fragment;
    }

    pub fn beyondTag(loot: Loot) ?Loot {
        return if (loot.eql(.one(loot.savedTag()))) null else loot;
    }

    pub fn read(text: []const u8) !Loot {
        var loot = Loot{};
        if (std.mem.eql(u8, text, no_items)) return loot;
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
        if (!comma) try out.writeAll(no_items);
    }
};
