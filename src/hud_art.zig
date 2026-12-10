const std = @import("std");
const rl = @import("raylib");
const V = rl.Vector2;
const R = rl.Rectangle;
const C = rl.Color;
pub const bronze = C.init(129, 105, 71, 255);
pub const gild = C.init(218, 186, 127, 255);

var small: rl.Texture2D = undefined;
var large: rl.Texture2D = undefined;
pub var data: rl.Font = undefined;

pub fn texture(bytes: []const u8) !rl.Texture2D {
    const image = try rl.loadImageFromMemory(".png", bytes);
    defer rl.unloadImage(image);
    return rl.loadTextureFromImage(image);
}

pub fn mipmap(t: *rl.Texture2D) void {
    rl.genTextureMipmaps(t);
    rl.setTextureFilter(t.*, .trilinear);
}

pub fn init() !void {
    small = try texture(@embedFile("assets/hud-border-small.png"));
    errdefer rl.unloadTexture(small);
    large = try texture(@embedFile("assets/hud-border.png"));
    errdefer rl.unloadTexture(large);
    data = try loadFont(@embedFile("assets/SourceSans3-Regular.ttf"));
}

pub fn loadFont(bytes: []const u8) !rl.Font {
    var font = try rl.loadFontFromMemory(".ttf", bytes, 64, null);
    mipmap(&font.texture);
    return font;
}

pub fn deinit() void {
    rl.unloadFont(data);
    rl.unloadTexture(large);
    rl.unloadTexture(small);
}

pub const Icon = enum { shield, sword, bow, flask, spent_flask, soul };

// `c` with its own alpha scaled by `k`, unlike `Color.fade`, which replaces it.
pub fn faded(c: C, k: f32) C {
    return C.init(c.r, c.g, c.b, @intFromFloat(@as(f32, @floatFromInt(c.a)) * std.math.clamp(k, 0, 1)));
}

pub fn icon(which: Icon, cx: f32, cy: f32, span: f32, opacity: f32) void {
    const glyph: [9]*const [9]u8 = switch (which) {
        .shield => .{ ".........", ".#######.", ".#######.", ".#######.", ".#######.", "..#####..", "...###...", "....#....", "........." },
        .sword => .{ ".......##", "......###", ".....###.", "....###..", ".#.###...", "..###....", "..####...", ".##..#...", "##......." },
        .bow => .{ "...####..", "...#...#.", "...#....#", "...#....#", ".########", "..##....#", "...#....#", "...#...#.", "...####.." },
        .flask, .spent_flask => .{ "...###...", "....#....", "...#.#...", "..#...#..", ".#.....#.", ".#.....#.", ".#.....#.", "..#...#..", "...###..." },
        .soul => .{ "....#....", "....#....", "...###...", "..#####..", "#########", "..#####..", "...###...", "....#....", "....#...." },
    };
    const step = @max(1, @floor(span / 12));
    const half: f32 = @as(f32, glyph.len) / 2;
    const x = @round(cx - step * half);
    const y = @round(cy - step * half);
    const gold = faded(if (which == .spent_flask) bronze else gild, opacity);
    for (glyph, 0..) |row, j| {
        for (row, 0..) |pixel, i| {
            if (pixel == '#') rl.drawRectangleRec(R.init(x + step * @as(f32, @floatFromInt(i)), y + step * @as(f32, @floatFromInt(j)), step, step), gold);
        }
    }
    if (which == .flask) rl.drawRectangleRec(R.init(x + 2 * step, y + 5 * step, 5 * step, 2 * step), gold);
}

pub fn equipmentSize() V {
    return V.init(@floatFromInt(large.width), @floatFromInt(large.height));
}

pub fn frame(cx: f32, cy: f32, ornate: bool, opacity: f32) void {
    const tex = if (ornate) large else small;
    const w: f32 = @floatFromInt(tex.width);
    const h: f32 = @floatFromInt(tex.height);
    rl.drawTextureV(tex, V.init(@round(cx - w / 2), @round(cy - h / 2)), faded(.white, opacity));
}

fn shadow(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, spacing: f32, color: C) void {
    const offset = @max(1, @floor(size / 14)) + 1;
    rl.drawTextEx(font, s, V.init(x + offset, y + offset), size, spacing, C.init(0, 0, 0, @intCast(@as(u16, color.a) * 200 / 255)));
}

// Engraved glyphs brighten above this fraction of their size and darken below it.
const highlight_line: f32 = 0.45;

fn ink(color: C, t: f32) C {
    const height = std.math.clamp(t, 0, 1);
    const light = C.init(255, 255, 255, color.a);
    const dark = C.init(0, 0, 0, color.a);
    return if (height < highlight_line) rl.colorLerp(color, light, highlight_line - height) else rl.colorLerp(color, dark, 0.35 * (height - highlight_line) / (1 - highlight_line));
}

pub const Align = enum {
    center,
    right,

    fn share(a: Align) f32 {
        return switch (a) {
            .center => 0.5,
            .right => 1,
        };
    }
};

pub fn alignX(font: rl.Font, s: [:0]const u8, x: f32, size: f32, spacing: f32, a: Align) f32 {
    return x - rl.measureTextEx(font, s, size, spacing).x * a.share();
}

pub fn engraved(font: rl.Font, s: [:0]const u8, cx: f32, y: f32, size: f32, spacing: f32, color: C) void {
    engravedAt(font, s, cx, .center, y, size, spacing, color);
}

pub fn engravedAt(font: rl.Font, s: [:0]const u8, at: f32, anchor: Align, y: f32, size: f32, spacing: f32, color: C) void {
    var x = alignX(font, s, at, size, spacing, anchor);
    shadow(font, s, x, y, size, spacing, color);
    const scale = size / @as(f32, @floatFromInt(font.baseSize));
    const tw: f32 = @floatFromInt(font.texture.width);
    const th: f32 = @floatFromInt(font.texture.height);
    const gl = rl.gl;
    gl.rlSetTexture(font.texture.id);
    gl.rlBegin(gl.rl_quads);
    for (s) |ch| {
        const i: usize = @intCast(rl.getGlyphIndex(font, ch));
        const glyph = font.glyphs[i];
        const src = font.recs[i];
        if (ch != ' ' and src.height > 0) {
            const left = x + @as(f32, @floatFromInt(glyph.offsetX)) * scale;
            const top = y + @as(f32, @floatFromInt(glyph.offsetY)) * scale;
            const bottom = top + src.height * scale;
            const rows = [3]f32{top, std.math.clamp(y + highlight_line * size, top, bottom), bottom};
            for (rows[0..2], rows[1..]) |a, b| {
                if (a == b) continue;
                for ([4]f32{0, 0, 1, 1}, [4]f32{a, b, b, a}) |edge, line| {
                    const c = ink(color, (line - y) / size);
                    gl.rlColor4ub(c.r, c.g, c.b, c.a);
                    gl.rlTexCoord2f((src.x + edge * src.width) / tw, (src.y + (line - top) / scale) / th);
                    gl.rlVertex2f(left + edge * src.width * scale, line);
                }
            }
        }
        x += spacing + scale * if (glyph.advanceX == 0) src.width else @as(f32, @floatFromInt(glyph.advanceX));
    }
    gl.rlEnd();
    gl.rlSetTexture(0);
}
