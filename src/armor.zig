const std = @import("std");
const EnumFieldStruct = std.enums.EnumFieldStruct;

pub const Slot = enum {
    head,
    chest,
    boots,

    pub fn name(slot: Slot) [:0]const u8 {
        return switch (slot) {
            .head => "Head",
            .chest => "Chest",
            .boots => "Boots",
        };
    }
};

pub const Piece = enum {
    patched_cap,
    padded_vest,
    worn_boots,

    pub fn name(piece: Piece) [:0]const u8 {
        return switch (piece) {
            .patched_cap => "Patched Cap",
            .padded_vest => "Padded Vest",
            .worn_boots => "Worn Boots",
        };
    }

    pub fn slot(piece: Piece) Slot {
        return switch (piece) {
            .patched_cap => .head,
            .padded_vest => .chest,
            .worn_boots => .boots,
        };
    }

    pub fn rating(piece: Piece) u16 {
        return switch (piece) {
            .patched_cap => 6,
            .padded_vest => 12,
            .worn_boots => 7,
        };
    }
};

const halving_rating = 100;

pub const Outfit = struct {
    pub const every_piece: Outfit = all: {
        var outfit = Outfit{};
        for (std.enums.values(Piece)) |piece| outfit.collect(piece);
        break :all outfit;
    };

    owned: EnumFieldStruct(Piece, bool, false) = .{},
    worn: EnumFieldStruct(Slot, ?Piece, @as(?Piece, null)) = .{},

    pub fn collect(o: *Outfit, piece: Piece) void {
        switch (piece) {
            inline else => |tag| @field(o.owned, @tagName(tag)) = true,
        }
    }

    pub fn owns(o: Outfit, piece: Piece) bool {
        return switch (piece) {
            inline else => |tag| @field(o.owned, @tagName(tag)),
        };
    }

    pub fn at(o: Outfit, slot: Slot) ?Piece {
        return switch (slot) {
            inline else => |tag| @field(o.worn, @tagName(tag)),
        };
    }

    pub fn wear(o: *Outfit, slot: Slot, piece: ?Piece) void {
        if (piece) |p| if (!o.owns(p) or p.slot() != slot) return;
        switch (slot) {
            inline else => |tag| @field(o.worn, @tagName(tag)) = piece,
        }
    }

    pub fn valid(o: Outfit) bool {
        for (std.enums.values(Slot)) |slot| {
            const piece = o.at(slot) orelse continue;
            if (!o.owns(piece) or piece.slot() != slot) return false;
        }
        return true;
    }

    pub fn rating(o: Outfit) u16 {
        var total: u16 = 0;
        for (std.enums.values(Slot)) |slot| if (o.at(slot)) |piece| {
            total += piece.rating();
        };
        return total;
    }

    pub fn soften(o: Outfit, damage: u16) u16 {
        if (damage == 0) return 0;
        const scale = halving_rating + @as(u32, o.rating());
        return @intCast(@max(1, (@as(u32, damage) * halving_rating + scale / 2) / scale));
    }
};

test "armor softens every blow without raising it, and never blocks one completely" {
    var outfit = Outfit.every_piece;
    try std.testing.expectEqual(@as(u16, 0), outfit.rating());
    for ([_]u16{ 0, 1, 25, 410, std.math.maxInt(u16) }) |damage| try std.testing.expectEqual(damage, outfit.soften(damage));
    for (std.enums.values(Piece)) |piece| {
        const before = outfit;
        outfit.wear(piece.slot(), piece);
        try std.testing.expectEqual(before.rating() + piece.rating(), outfit.rating());
        var previous: u16 = 0;
        for (1..500) |i| {
            const damage: u16 = @intCast(i);
            const taken = outfit.soften(damage);
            try std.testing.expect(taken >= 1 and taken >= previous and taken <= before.soften(damage));
            const exact = @as(f32, @floatFromInt(damage)) * halving_rating / @as(f32, @floatFromInt(halving_rating + outfit.rating()));
            try std.testing.expect(@abs(@as(f32, @floatFromInt(taken)) - exact) <= 0.5 or taken == 1);
            previous = taken;
        }
        try std.testing.expect(outfit.soften(400) < before.soften(400));
    }
}

test "only owned armor goes on, and only in its own slot" {
    var outfit = Outfit{};
    for (std.enums.values(Piece)) |piece| {
        outfit.wear(piece.slot(), piece);
        try std.testing.expectEqual(@as(?Piece, null), outfit.at(piece.slot()));
        outfit.collect(piece);
        for (std.enums.values(Slot)) |slot| {
            outfit.wear(slot, piece);
            try std.testing.expectEqual(slot == piece.slot(), outfit.at(slot) == piece);
        }
        try std.testing.expect(outfit.valid());
        var stolen = outfit;
        stolen.owned = .{};
        try std.testing.expect(!stolen.valid());
        outfit.wear(piece.slot(), null);
        try std.testing.expectEqual(@as(u16, 0), outfit.rating());
    }
}
