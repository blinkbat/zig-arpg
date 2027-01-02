const std = @import("std");
const enum_fields = @import("enum_fields.zig");
const placement = @import("placement.zig");
const LocalWeather = placement.LocalWeather;

pub const Strength = enum {
    light,
    normal,
    heavy,

    pub fn amount(s: Strength) f32 {
        return switch (s) {
            .light => 0.55,
            .normal => 1,
            .heavy => 1.5,
        };
    }
};

pub const Spell = enum {
    fair,
    light_fog,
    fog,
    heavy_fog,
    light_rain,
    rain,
    storm,
};

pub const Cycle = struct {
    pub const Shares = std.enums.EnumFieldStruct(Spell, u8, 0);
    pub const share_range = [2]f32{ 0, 100 };
    pub const length_range = [2]f32{ 25, 400 };
    const length_key = "length";

    shares: Shares = .{ .fair = 50, .light_fog = 50 },
    length: u16 = 100,

    pub fn share(c: *const Cycle, spell: Spell) f32 {
        var total: f32 = 0;
        for (std.enums.values(Spell)) |each| total += @floatFromInt(enum_fields.at(&c.shares, each).*);
        if (total == 0) return if (spell == .fair) 1 else 0;
        return @as(f32, @floatFromInt(enum_fields.at(&c.shares, spell).*)) / total;
    }

    pub fn pace(c: Cycle) f32 {
        return placement.percent(c.length);
    }

    pub fn valid(c: Cycle) bool {
        for (std.enums.values(Spell)) |spell| if (enum_fields.at(&c.shares, spell).* > share_range[1]) return false;
        return c.length >= length_range[0] and c.length <= length_range[1];
    }

    pub fn write(c: Cycle, out: anytype) !void {
        try out.print(length_key ++ ":{d}", .{c.length});
        for (std.enums.values(Spell)) |spell| {
            const held = enum_fields.at(&c.shares, spell).*;
            if (held != 0) try out.print(",{s}:{d}", .{ @tagName(spell), held });
        }
    }

    pub fn read(text: []const u8) !Cycle {
        var c = Cycle{ .shares = .{} };
        var seen = std.EnumSet(Spell).initEmpty();
        var sized = false;
        var pairs = std.mem.splitScalar(u8, text, ',');
        while (pairs.next()) |pair| {
            const colon = std.mem.indexOfScalar(u8, pair, ':') orelse return error.MissingValue;
            const value = pair[colon + 1 ..];
            if (std.mem.eql(u8, pair[0..colon], length_key)) {
                if (sized) return error.ExtraValue;
                sized = true;
                c.length = try std.fmt.parseInt(u16, value, 10);
                continue;
            }
            const spell = std.meta.stringToEnum(Spell, pair[0..colon]) orelse return error.UnknownOption;
            if (seen.contains(spell)) return error.ExtraValue;
            seen.insert(spell);
            enum_fields.at(&c.shares, spell).* = try std.fmt.parseInt(u8, value, 10);
        }
        return if (c.valid()) c else error.ValueOutOfRange;
    }
};

pub const Choice = struct {
    weather: LocalWeather = .map,
    strength: Strength = .normal,
    cycle: Cycle = .{},

    pub fn of(source: anytype, night: bool) Choice {
        return .{
            .weather = if (night) source.night_weather else source.weather,
            .strength = if (night) source.night_strength else source.weather_strength,
            .cycle = source.weather_cycle,
        };
    }
};

test "a weather cycle survives its text and rejects bad or repeated entries" {
    const cycle = Cycle{ .shares = .{ .fair = 30, .heavy_fog = 60, .storm = 10 }, .length = 150 };
    var buf: [160]u8 = undefined;
    var out = std.io.fixedBufferStream(&buf);
    try cycle.write(out.writer());
    try std.testing.expectEqual(cycle, try Cycle.read(out.getWritten()));
    try std.testing.expectApproxEqAbs(@as(f32, 0.6), cycle.share(.heavy_fog), 1e-6);
    out.reset();
    try (Cycle{ .shares = .{} }).write(out.writer());
    try std.testing.expectEqual(Cycle{ .shares = .{} }, try Cycle.read(out.getWritten()));
    try std.testing.expectEqual(1, (Cycle{ .shares = .{} }).share(.fair));
    try std.testing.expectError(error.ExtraValue, Cycle.read("fog:10,fog:20"));
    try std.testing.expectError(error.UnknownOption, Cycle.read("hail:10"));
    try std.testing.expectError(error.ValueOutOfRange, Cycle.read("fog:101"));
    try std.testing.expectError(error.ValueOutOfRange, Cycle.read("length:5,fog:10"));
}
