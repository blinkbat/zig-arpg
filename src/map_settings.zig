pub const Climate = enum { clear, showers, cave };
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
            return switch (c) {
                inline else => |tag| &@field(sky, @tagName(tag)),
            };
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
