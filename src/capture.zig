const std = @import("std");
const rl = @import("raylib");
const render_target = @import("render_target.zig");

pub const dir = "shots";

pub fn scaleRect(rect: rl.Rectangle, from: rl.Vector2, to: rl.Vector2) rl.Rectangle {
    const x = to.x / from.x;
    const y = to.y / from.y;
    return .init(rect.x * x, rect.y * y, rect.width * x, rect.height * y);
}

test "capture crops and one-to-one presentation use framebuffer pixels" {
    const window = rl.Vector2.init(1280, 720);
    const frame = rl.Vector2.init(2560, 1440);
    const crop = rl.Rectangle.init(280, 0, 720, 720);
    try std.testing.expectEqual(crop, scaleRect(crop, window, window));
    const pixels = scaleRect(crop, window, frame);
    try std.testing.expectEqual(rl.Rectangle.init(560, 0, 1440, 1440), pixels);
    try std.testing.expectEqual(crop, scaleRect(pixels, frame, window));
}

pub fn squareView() rl.Rectangle {
    const width = rl.getScreenWidth();
    const height = rl.getScreenHeight();
    const side = @min(width, height);
    const span: f32 = @floatFromInt(side);
    return rl.Rectangle.init(@floatFromInt(@divTrunc(width - side, 2)), @floatFromInt(@divTrunc(height - side, 2)), span, span);
}

pub fn prepare() !void {
    try std.fs.cwd().makePath(dir);
}

pub fn prepareFolder(comptime folder: []const u8) !void {
    try std.fs.cwd().makePath(dir ++ "/" ++ folder);
}

pub fn readScreen() !rl.Image {
    const width = rl.getRenderWidth();
    const height = rl.getRenderHeight();
    if (width <= 0 or height <= 0) return error.FrameTooSmall;
    rl.gl.rlDrawRenderBatchActive();
    const pixels = rl.gl.cdef.rlReadScreenPixels(width, height) orelse return error.CaptureFailed;
    return .{ .data = pixels, .width = width, .height = height, .mipmaps = 1, .format = .uncompressed_r8g8b8a8 };
}

pub fn renderTarget(target: rl.RenderTexture2D, camera: rl.Camera3D, scene: anytype) !rl.Image {
    rl.beginTextureMode(target);
    rl.clearBackground(.black);
    rl.beginMode3D(camera);
    rl.gl.rlDisableBackfaceCulling();
    scene.draw();
    rl.gl.rlEnableBackfaceCulling();
    rl.endMode3D();
    rl.endTextureMode();
    return rl.loadImageFromTexture(target.texture);
}

pub fn saveImage(image: rl.Image, name: []const u8) !void {
    var path: [std.fs.max_path_bytes]u8 = undefined;
    if (!rl.exportImage(image, try std.fmt.bufPrintZ(&path, "{s}/{s}", .{ dir, name }))) return error.CaptureFailed;
}

pub fn saveScreen(comptime name: []const u8) !void {
    const image = try readScreen();
    defer rl.unloadImage(image);
    try saveImage(image, name);
}

pub const Sheet = struct {
    image: rl.Image,
    columns: usize,
    cell: rl.Vector2,

    pub fn init(count: usize, columns: usize, cell_width: i32, cell_height: i32) Sheet {
        const rows: i32 = @intCast((count + columns - 1) / columns);
        return .{
            .image = rl.genImageColor(cell_width * @as(i32, @intCast(columns)), cell_height * rows, .blank),
            .columns = columns,
            .cell = .{ .x = @floatFromInt(cell_width), .y = @floatFromInt(cell_height) },
        };
    }

    pub fn thumbnails(count: usize) Sheet {
        return init(count, 2, @divTrunc(rl.getScreenWidth(), 2), @divTrunc(rl.getScreenHeight(), 2));
    }

    pub fn deinit(s: Sheet) void {
        rl.unloadImage(s.image);
    }

    pub fn addScreen(s: *Sheet, source: ?rl.Rectangle, index: usize) !void {
        const frame = try readScreen();
        defer rl.unloadImage(frame);
        s.addImage(frame, source, index);
    }

    pub fn addImage(s: *Sheet, frame: rl.Image, window_crop: ?rl.Rectangle, index: usize) void {
        const pixels = rl.Vector2.init(@floatFromInt(frame.width), @floatFromInt(frame.height));
        const from = if (window_crop) |crop| scaleRect(crop, render_target.windowPixels(), pixels) else rl.Rectangle.init(0, 0, pixels.x, pixels.y);
        const x = @as(f32, @floatFromInt(index % s.columns)) * s.cell.x;
        const y = @as(f32, @floatFromInt(index / s.columns)) * s.cell.y;
        rl.imageDraw(&s.image, frame, from, rl.Rectangle.init(x, y, s.cell.x, s.cell.y), .white);
    }

    pub fn save(s: Sheet, name: []const u8) !void {
        try saveImage(s.image, name);
    }
};
