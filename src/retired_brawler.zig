const std = @import("std");
const placement = @import("placement.zig");
const Breed = @import("fungal_brawler.zig").Breed;
const Part = @import("wardrobe.zig").Part;

pub const tag = "fungal_brawler";
pub const morel_tag = "brain_mushroom";
pub const head_key = "head";

const Head = enum {
    oyster,
    chanterelle,

    fn kind(head: Head) placement.Kind {
        return switch (head) {
            .oyster => .fungal_oaf,
            .chanterelle => .fungal_ravager,
        };
    }
};

const Retired = struct {
    look: []const u8,
    key: []const u8,
    part: Part,

    fn of(comptime look: []const u8, part: Part) Retired {
        return .{ .look = look, .key = placement.styleKey(look), .part = part };
    }
};

const morel_materials = [_]Retired{
    .of("brain_folds", .morel_folds),
    .of("brain_flesh", .morel_flesh),
    .of("brain_eyes", .morel_eyes),
    .of("brain_skull", .morel_skull),
    .of("brain_shrooms", .morel_shrooms),
};

const brawler_materials = [_]Retired{
    .of("brawler_oyster", .oaf_cap),
    .of("brawler_gills", .oaf_gills),
    .of("brawler_flesh", .oaf_flesh),
    .of("brawler_chanterelle", .ravager_cap),
    .of("brawler_flesh", .ravager_flesh),
};

pub fn kindOf(fields: std.mem.TokenIterator(u8, .any)) error{UnknownOption}!placement.Kind {
    var rest = fields;
    while (rest.next()) |field| {
        if (!std.mem.startsWith(u8, field, head_key ++ "=")) continue;
        return (std.meta.stringToEnum(Head, field[head_key.len + 1 ..]) orelse return error.UnknownOption).kind();
    }
    return Head.oyster.kind();
}

pub fn partOf(key: []const u8, parts: []const Part) union(enum) { unknown, dropped, part: Part } {
    for (morel_materials) |m| {
        if (std.mem.eql(u8, m.key, key) and std.mem.indexOfScalar(Part, parts, m.part) != null) return .{ .part = m.part };
    }
    var known = false;
    var brawler = false;
    for (brawler_materials) |m| {
        const own = std.mem.indexOfScalar(Part, parts, m.part) != null;
        brawler = brawler or own;
        if (!std.mem.eql(u8, m.key, key)) continue;
        if (own) return .{ .part = m.part };
        known = true;
    }
    return if (known and brawler) .dropped else .unknown;
}

pub fn splitLooks(saved: *std.json.Value) !void {
    if (saved.* != .object) return;
    for (brawler_materials ++ morel_materials) |m| try inherit(&saved.object, m.look, @tagName(m.part));
    const generators = saved.object.getPtr("generators") orelse return;
    if (generators.* != .object) return;
    for (std.enums.values(Breed)) |breed| try inherit(&generators.object, tag, @tagName(breed));
}

fn inherit(map: *std.json.ObjectMap, old: []const u8, new: []const u8) !void {
    if (!map.contains(new)) try map.put(new, map.get(old) orelse return);
}
