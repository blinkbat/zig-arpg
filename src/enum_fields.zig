const std = @import("std");

pub fn at(fields: anytype, key: anytype) @TypeOf(&@field(fields, std.meta.fieldNames(@TypeOf(key))[0])) {
    return switch (key) {
        inline else => |tag| &@field(fields, @tagName(tag)),
    };
}

pub fn Flags(comptime Key: type) type {
    return std.enums.EnumFieldStruct(Key, bool, false);
}

pub fn every(comptime Key: type) Flags(Key) {
    var flags = Flags(Key){};
    for (std.enums.values(Key)) |key| at(&flags, key).* = true;
    return flags;
}

test "each key reaches only the field that shares its name" {
    const Key = enum { first, second, third };
    for (std.enums.values(Key)) |key| {
        var flags = Flags(Key){};
        at(&flags, key).* = true;
        for (std.enums.values(Key)) |other| try std.testing.expectEqual(other == key, at(&flags, other).*);
    }
    try std.testing.expectEqual(Flags(Key){ .first = true, .second = true, .third = true }, every(Key));
}
