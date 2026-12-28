const std = @import("std");

// The shader reads these V tags by enum name with a Tag suffix.
pub const Tag = enum {
    ground,
    cliff,
    plain,
    water,
    murkwater,
    spill,
    murkSpill,
    lava,
    lavaSpill,
    soup,
    soupSpill,
    torrent,
    murkTorrent,
    lavaTorrent,
    soupTorrent,
    rim,

    pub fn value(t: Tag) f32 {
        return -2 * @as(f32, @floatFromInt(@as(u8, @intFromEnum(t)) + 1));
    }
};
pub const land_tag_tolerance: f32 = (Tag.ground.value() - Tag.cliff.value()) / 2;
comptime {
    std.debug.assert(Tag.ground.value() + land_tag_tolerance < 0);
}
pub const tags_glsl = blk: {
    var source: []const u8 = "";
    for (std.enums.values(Tag)) |t| source = source ++ std.fmt.comptimePrint("{s}Tag = {d}, ", .{ @tagName(t), t.value() });
    break :blk source ++ std.fmt.comptimePrint("landTagTolerance = {d}", .{land_tag_tolerance});
};
