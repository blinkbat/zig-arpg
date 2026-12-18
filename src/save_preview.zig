const std = @import("std");
const rl = @import("raylib");
const world = @import("world.zig");
const Portrait = @import("play_camera.zig").Portrait;
const Film = @import("retro.zig").Settings;
const codec = std.base64.standard_no_pad;

pub const width = 144;
pub const height = 96;
const Pixels = [width * height * 3]u8;
pub const encoded_size = codec.Encoder.calcSize(@sizeOf(Pixels));

const framed_width: f32 = 6.6;

fn crop(w: f32, h: f32, portrait: ?Portrait, film: *const Film) rl.Rectangle {
    const shown: f32 = if (portrait) |p| p.viewHeight() else framed_width;
    const reach = framed_width / shown * h / 2;
    const left_edge = film.curveProjection(.init(Portrait.subject_share * w - reach, h / 2), w, h).x;
    const right_edge = film.curveProjection(.init(Portrait.subject_share * w + reach, h / 2), w, h).x;
    const span = @min(w, h * width / height, right_edge - left_edge);
    const tall = span * height / width;
    const left = std.math.clamp((left_edge + right_edge - span) / 2, 0, w - span);
    return .init(@floor(left), @floor((h - tall) / 2), @floor(span), @floor(tall));
}

pub fn capture(portrait: ?Portrait, film: *const Film) ![]const u8 {
    var image = try @import("capture.zig").readScreen();
    defer rl.unloadImage(image);
    if (image.width < width or image.height < height) return error.FrameTooSmall;
    rl.imageCrop(&image, crop(@floatFromInt(image.width), @floatFromInt(image.height), portrait, film));
    rl.imageResize(&image, width, height);
    rl.imageFormat(&image, .uncompressed_r8g8b8);
    if (image.width != width or image.height != height or image.format != .uncompressed_r8g8b8) return error.ResizeFailed;
    const pixels: *const Pixels = @ptrCast(image.data);
    return codec.Encoder.encode(try world.gpa.alloc(u8, encoded_size), pixels);
}

fn decode(bytes: []const u8, pixels: *Pixels) bool {
    if (bytes.len != encoded_size) return false;
    codec.Decoder.decode(pixels, bytes) catch return false;
    return true;
}

pub fn texture(bytes: []const u8) ?rl.Texture2D {
    var pixels: Pixels = undefined;
    if (!decode(bytes, &pixels)) return null;
    const image = rl.Image{ .data = &pixels, .width = width, .height = height, .mipmaps = 1, .format = .uncompressed_r8g8b8 };
    const result = rl.loadTextureFromImage(image) catch return null;
    rl.setTextureFilter(result, .bilinear);
    return result;
}

test "the save crop keeps the seated pair in frame on compact and wide screens" {
    const h = 600;
    const pair_half = 1.35;
    for ([_]f32{ 7.5, 11 }) |distance| {
        const portrait = Portrait{ .eye = .init(distance, 2, 0), .target = .init(0, 1.45, 0) };
        const half = pair_half * h / portrait.viewHeight();
        for ([_]Film{ .{}, @import("retro.zig").crystal_scene }) |film| for ([_]f32{ 760, 1280, 2560 }) |w| {
            const frame = crop(w, h, portrait, &film);
            const left = film.curveProjection(.init(Portrait.subject_share * w - half, h / 2), w, h).x;
            const right = film.curveProjection(.init(Portrait.subject_share * w + half, h / 2), w, h).x;
            try std.testing.expect(frame.x >= 0 and frame.x + frame.width <= w and frame.y >= 0 and frame.y + frame.height <= h);
            try std.testing.expect(frame.x < left and frame.x + frame.width > right);
            try std.testing.expectApproxEqAbs(@as(f32, 1.5), frame.width / frame.height, 0.005);
        };
    }
}

test "a missing or damaged thumbnail falls back to the slot text" {
    var pixels: Pixels = undefined;
    try std.testing.expect(!decode("", &pixels));
    var bytes: [encoded_size]u8 = @splat('A');
    try std.testing.expect(decode(&bytes, &pixels));
    try std.testing.expectEqual(@as(u8, 0), pixels[pixels.len - 1]);
    bytes[0] = '!';
    try std.testing.expect(!decode(&bytes, &pixels));
}
