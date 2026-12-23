const std = @import("std");

pub fn keyed(comptime key: anytype, comptime format: []const u8) []const u8 {
    return @tagName(key) ++ ": " ++ format;
}

pub const record_options: std.json.StringifyOptions = .{ .emit_null_optional_fields = false };

pub fn writeRecord(comptime key: anytype, value: anytype, out: anytype) !void {
    try out.writeAll(keyed(key, ""));
    try std.json.stringify(value, record_options, out);
    try out.writeByte('\n');
}
