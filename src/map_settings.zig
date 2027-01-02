const enum_fields = @import("enum_fields.zig");
const LocalWeather = @import("placement.zig").LocalWeather;
const weather_plan = @import("weather_plan.zig");

pub const Climate = enum {
    clear,
    showers,
    light_fog,
    cave,

    pub fn cycles(c: Climate) bool {
        return c == .showers or c == .light_fog;
    }
};
pub const Options = struct {
    pub const Cycle = enum { running, fixed };
    pub const minutes_range = [2]f32{ 1, 60 };
    pub const default_minutes = 8.5;
    pub const fixed_default_hour = 12;

    weather: LocalWeather = .map,
    night_weather: LocalWeather = .map,
    weather_strength: weather_plan.Strength = .normal,
    night_strength: weather_plan.Strength = .normal,
    weather_cycle: weather_plan.Cycle = .{},
    cycle: Cycle = .running,
    hour: ?u8 = null,
    day_minutes: f32 = default_minutes,
};

pub const Start = struct { x: f32 = 0, z: f32 = 0, yaw: f32 = 0 };

pub const Skybox = struct {
    pub const Mode = enum { auto, open_sky, cavern };
    pub const Channel = enum {
        red,
        green,
        blue,
        height,
        stalactites,
        clouds,
        stars,

        pub fn limits(c: Channel) [2]f32 {
            return switch (c) {
                .height => .{ 5.75, 16 },
                .stalactites => .{ 0, 100 },
                .red, .green, .blue => .{ 10, 200 },
                .clouds, .stars => .{ 0, 200 },
            };
        }

        pub fn value(c: Channel, sky: anytype) @TypeOf(&sky.red) {
            return enum_fields.at(sky, c);
        }
    };

    mode: Mode = .auto,
    red: f32 = 100,
    green: f32 = 100,
    blue: f32 = 100,
    height: f32 = 7.5,
    stalactites: f32 = 46,
    clouds: f32 = 100,
    stars: f32 = 100,

    pub fn roof(s: Skybox, highest: f32) f32 {
        return highest + s.height;
    }

    pub fn covered(s: Skybox, underground: bool) bool {
        return switch (s.mode) {
            .auto => underground,
            .open_sky => false,
            .cavern => true,
        };
    }
};
