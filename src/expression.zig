const std = @import("std");
const V = @import("raylib").Vector3;

pub const Expression = struct {
    // Angry at -1, worried at 1. Zero keeps the model's own face for every field.
    brow_angle: f32 = 0,
    brow_height: f32 = 0,
    eyes: f32 = 0,
    mouth: f32 = 0,
    mouth_open: f32 = 0,

    pub fn eyeHeight(e: Expression, widened: f32) f32 {
        return if (e.eyes > 0) 1 + widened * e.eyes else 1 + 0.88 * e.eyes;
    }

    pub fn mouthMoves(e: Expression) bool {
        return e.mouth != 0 or e.mouth_open != 0;
    }
};

// A curved mouth facing +Z. `bow` is how far its corners wrap back around the face.
pub const Mouth = struct {
    at: V,
    reach: f32,
    bow: f32,
    curl: f32,
    gape: f32,
    corner: f32 = 0.002,

    const steps = 6;

    pub fn strips(m: Mouth, e: Expression) [steps][4]V {
        const reach = m.reach * @min(1, 4 * @max(@abs(e.mouth), e.mouth_open));
        var out: [steps][4]V = undefined;
        for (0..steps + 1) |i| {
            const t = 2 * @as(f32, @floatFromInt(i)) / steps - 1;
            const upper = m.at.add(.init(reach * t, m.curl * e.mouth * (t * t - 0.4), -m.bow * t * t));
            const lower = upper.add(.init(0, -m.corner - (0.005 + m.gape * e.mouth_open) * (1 - t * t), 0));
            if (i > 0) {
                out[i - 1][1] = upper;
                out[i - 1][2] = lower;
            }
            if (i < steps) {
                out[i][0] = upper;
                out[i][3] = lower;
            }
        }
        return out;
    }
};

pub const Features = struct { brows: bool = false, eyes: bool = false, mouth: bool = false };

pub const Mood = enum {
    neutral,
    happy,
    angry,
    sad,
    surprised,
    weary,

    pub fn percents(mood: Mood) struct { brow_angle: i16 = 0, brow_height: i16 = 0, eyes: i16 = 0, mouth: i16 = 0, mouth_open: i16 = 0 } {
        return switch (mood) {
            .neutral => .{},
            .happy => .{ .brow_angle = 55, .brow_height = 60, .eyes = 25, .mouth = 100, .mouth_open = 35 },
            .angry => .{ .brow_angle = -100, .brow_height = -25, .eyes = 15, .mouth = -80, .mouth_open = 45 },
            .sad => .{ .brow_angle = 100, .brow_height = 25, .eyes = -30, .mouth = -100 },
            .surprised => .{ .brow_angle = 40, .brow_height = 100, .eyes = 100, .mouth_open = 100 },
            .weary => .{ .brow_angle = 45, .brow_height = -20, .eyes = -75, .mouth = -35 },
        };
    }
};

test "a smile lifts the corners of the mouth, a frown lowers them, and opening it widens the gap" {
    const mouth = Mouth{ .at = .init(0, 1, 0.2), .reach = 0.05, .bow = 0.01, .curl = 0.02, .gape = 0.03 };
    const smile = mouth.strips(.{ .mouth = 1 });
    const frown = mouth.strips(.{ .mouth = -1 });
    const open = mouth.strips(.{ .mouth = 1, .mouth_open = 1 });
    const middle = smile.len / 2;
    try std.testing.expect(smile[0][0].y > smile[middle][0].y and frown[0][0].y < frown[middle][0].y);
    try std.testing.expect(open[middle][0].y - open[middle][3].y > 2 * (smile[middle][0].y - smile[middle][3].y));
    for (smile[0 .. smile.len - 1], smile[1..]) |left, right| {
        try std.testing.expectEqual(left[1], right[0]);
        try std.testing.expectEqual(left[2], right[3]);
    }
}

test "a neutral expression leaves the eyes at their own height and the mouth still" {
    const still = Expression{};
    try std.testing.expectEqual(@as(f32, 1), still.eyeHeight(1));
    try std.testing.expect(!still.mouthMoves());
    const shut = Expression{ .eyes = -1 };
    try std.testing.expect(shut.eyeHeight(1) > 0 and shut.eyeHeight(1) < 0.2);
}
