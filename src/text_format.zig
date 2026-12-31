const std = @import("std");
const calc = @import("calc.zig");

// `limits` names the widest value each argument can take: a number type, or a byte count for text.
pub fn Format(comptime format: []const u8, comptime limits: anytype) type {
    return struct {
        pub const max = widest(format, limits);
        pub const Buffer = [max + 1]u8;

        pub fn print(buf: anytype, args: Args(limits)) [:0]const u8 {
            comptime if (buf.len < max + 1) @compileError("the buffer is too small for " ++ format);
            var fitted = args;
            inline for (limits, 0..) |limit, i| {
                if (@TypeOf(limit) != type) fitted[i] = clip(args[i], limit);
            }
            return std.fmt.bufPrintZ(buf, format, fitted) catch unreachable;
        }
    };
}

pub fn Shared(comptime formats: anytype) type {
    var most: usize = 0;
    for (formats) |T| most = @max(most, T.max);
    return [most + 1]u8;
}

pub fn numberTypes(comptime Tuple: type) [std.meta.fields(Tuple).len]type {
    var types: [std.meta.fields(Tuple).len]type = undefined;
    for (std.meta.fields(Tuple), &types) |field, *T| T.* = field.type;
    return types;
}

pub fn copy(buf: []u8, value: []const u8) [:0]u8 {
    const text = clip(value, buf.len - 1);
    @memcpy(buf[0..text.len], text);
    buf[text.len] = 0;
    return buf[0..text.len :0];
}

pub fn clip(text: []const u8, max: usize) []const u8 {
    return text[0..calc.charStart(text, @min(text.len, max))];
}

pub fn tenths(value: f64) f64 {
    return @round(value * 10) / 10;
}

pub fn longest(comptime E: type, comptime name: anytype) usize {
    @setEvalBranchQuota(100_000);
    var most: usize = 0;
    for (std.enums.values(E)) |value| most = @max(most, name(value).len);
    return most;
}

pub fn longestOf(comptime texts: anytype) usize {
    var most: usize = 0;
    for (texts) |text| most = @max(most, text.len);
    return most;
}

pub fn longestTag(comptime E: type) usize {
    return longest(E, struct {
        fn name(value: E) []const u8 {
            return @tagName(value);
        }
    }.name);
}

fn Args(comptime limits: anytype) type {
    var types: [limits.len]type = undefined;
    for (limits, &types) |limit, *T| T.* = if (@TypeOf(limit) == type) limit else []const u8;
    return std.meta.Tuple(&types);
}

fn widest(comptime format: []const u8, comptime limits: anytype) usize {
    @setEvalBranchQuota(1_000_000);
    var args: Args(limits) = undefined;
    for (limits, 0..) |limit, i| args[i] = if (@TypeOf(limit) != type) "x" ** limit else extreme(limit, .high);
    for (limits, 0..) |limit, i| {
        if (@TypeOf(limit) != type) continue;
        const high = std.fmt.count(format, args);
        args[i] = extreme(limit, .low);
        if (std.fmt.count(format, args) < high) args[i] = extreme(limit, .high);
    }
    return std.fmt.count(format, args);
}

fn extreme(comptime T: type, comptime end: enum { low, high }) T {
    return switch (@typeInfo(T)) {
        .int => if (end == .low) std.math.minInt(T) else std.math.maxInt(T),
        .float => if (end == .low) -std.math.floatTrueMin(T) else -std.math.floatMax(T),
        else => @compileError("no widest value for " ++ @typeName(T)),
    };
}

test "the widest arguments fill a format exactly and longer text is clipped between characters" {
    const Row = Format("{s} #{d}", .{ 4, u8 });
    var buf: Row.Buffer = undefined;
    try std.testing.expectEqual(4 + 2 + 3, Row.max);
    try std.testing.expectEqualStrings("abcd #255", Row.print(&buf, .{ "abcdef", 255 }));
    try std.testing.expectEqualStrings("abc #0", Row.print(&buf, .{ "abcé", 0 }));
}

test "a format holds both extremes of its number types" {
    const Numbers = Format("{d} {d:.2} {d}", .{ i16, f32, f64 });
    var buf: Numbers.Buffer = undefined;
    for ([_]f32{ -std.math.floatMax(f32), std.math.inf(f32), -std.math.floatTrueMin(f32), 0 }) |single| {
        for ([_]f64{ -std.math.floatMax(f64), -std.math.floatTrueMin(f64), 0.1 }) |double| _ = Numbers.print(&buf, .{ std.math.minInt(i16), single, double });
    }
}
