const prompts = @import("prompt_text.zig");
const std = @import("std");
const rl = @import("raylib");
const V = rl.Vector2;
const R = rl.Rectangle;
const C = rl.Color;
pub const bronze = C.init(129, 105, 71, 255);
pub const gild = C.init(218, 186, 127, 255);
const ascii_first = ' ';
const ascii_last = '~';
const ascii_count = ascii_last - ascii_first + 1;

var small: rl.Texture2D = undefined;
var large: rl.Texture2D = undefined;
var panel_paper: rl.Texture2D = undefined;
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
    panel_paper = try loadPanelPaper();
    errdefer rl.unloadTexture(panel_paper);
    data = try loadFont(@embedFile("assets/SourceSans3-Regular.ttf"));
}

fn loadPanelPaper() !rl.Texture2D {
    var image = try rl.loadImageFromMemory(".png", @embedFile("assets/hero-paper.png"));
    defer rl.unloadImage(image);
    rl.imageColorBrightness(&image, -94);
    rl.imageColorContrast(&image, -12);
    var grain = try rl.loadTextureFromImage(image);
    mipmap(&grain);
    rl.setTextureWrap(grain, .mirror_repeat);
    return grain;
}

pub fn panel(bounds: R, fill: C) void {
    paper(bounds, faded(fill, 0.9));
}

pub fn paper(bounds: R, fill: C) void {
    if (fill.a == 0 or bounds.width <= 0 or bounds.height <= 0) return;
    const ink_color = C.init(fill.r *| 2 +| 8, fill.g *| 2 +| 8, fill.b *| 2 +| 8, fill.a);
    const grain_scale = 0.9;
    const source = R.init(bounds.x * grain_scale, bounds.y * grain_scale, bounds.width * grain_scale, bounds.height * grain_scale);
    rl.drawTexturePro(panel_paper, source, bounds, V.zero(), 0, ink_color);
}

pub fn panelBorder(bounds: R, alpha: u8) void {
    drawBorder(bounds, C.init(255, 255, 255, alpha), false);
}

pub fn smallBorder(bounds: R, tint: C) void {
    drawBorder(bounds, tint, true);
}

fn drawBorder(bounds: R, tint: C, force_small: bool) void {
    if (tint.a == 0 or bounds.width <= 0 or bounds.height <= 0) return;
    const transform = rl.gl.rlGetMatrixModelview();
    const scale = if (transform.m0 > 0) transform.m0 else 1;
    const x = @round(bounds.x * scale + transform.m12);
    const y = @round(bounds.y * scale + transform.m13);
    const w = @round((bounds.x + bounds.width) * scale + transform.m12) - x;
    const h = @round((bounds.y + bounds.height) * scale + transform.m13) - y;
    const ornate = !force_small and w >= 64 and h >= 48;
    const tex = if (ornate) large else small;
    const corner: f32 = if (ornate) 9 else 4;
    if (w < 2 * corner or h < 2 * corner) return;
    const cols = FrameAxis.init(@floatFromInt(tex.width), w, corner);
    const rows = FrameAxis.init(@floatFromInt(tex.height), h, corner);
    for (0..3) |row| for (0..3) |col| {
        if (row == 1 and col == 1) continue;
        var dy: f32 = 0;
        while (dy < rows.span[row]) : (dy += rows.tile[row]) {
            const height = @min(rows.tile[row], rows.span[row] - dy);
            var dx: f32 = 0;
            while (dx < cols.span[col]) : (dx += cols.tile[col]) {
                const width = @min(cols.tile[col], cols.span[col] - dx);
                const src = R.init(cols.source[col], rows.source[row], width, height);
                const dst = R.init((x + cols.dest[col] + dx - transform.m12) / scale, (y + rows.dest[row] + dy - transform.m13) / scale, width / scale, height / scale);
                rl.drawTexturePro(tex, src, dst, V.zero(), 0, tint);
            }
        }
    };
}

const FrameAxis = struct {
    source: [3]f32,
    dest: [3]f32,
    tile: [3]f32,
    span: [3]f32,

    fn init(png: f32, pixels: f32, corner: f32) FrameAxis {
        return .{
            .source = .{ 0, corner, png - corner },
            .dest = .{ 0, corner, pixels - corner },
            .tile = .{ corner, png - 2 * corner, corner },
            .span = .{ corner, pixels - 2 * corner, corner },
        };
    }
};

pub fn loadFont(bytes: []const u8) !rl.Font {
    const punctuation = [_]i32{ 0x2013, 0x2014, 0x2018, 0x2019, 0x201c, 0x201d, 0x2026, 0x2191, 0x2212 };
    const latin_count = 96;
    const alphabet_count = ascii_count + latin_count;
    var glyphs: [alphabet_count + punctuation.len]i32 = undefined;
    for (glyphs[0..ascii_count], ascii_first..) |*glyph, i| glyph.* = @intCast(i);
    for (glyphs[ascii_count..alphabet_count], 160..) |*glyph, i| glyph.* = @intCast(i);
    @memcpy(glyphs[alphabet_count..], &punctuation);
    var font = try rl.loadFontFromMemory(".ttf", bytes, 64, &glyphs);
    mipmap(&font.texture);
    return font;
}

pub fn glyphIndex(font: rl.Font, codepoint: i32) usize {
    if (codepoint >= ascii_first and codepoint <= ascii_last) {
        const index = codepoint - ascii_first;
        if (index < font.glyphCount and font.glyphs[@intCast(index)].value == codepoint) return @intCast(index);
    }
    return @intCast(rl.getGlyphIndex(font, codepoint));
}

pub fn deinit() void {
    rl.unloadFont(data);
    rl.unloadTexture(panel_paper);
    rl.unloadTexture(large);
    rl.unloadTexture(small);
}

pub const Icon = enum { shield, sword, bow, soul, arrows };

// `c` with its own alpha scaled by `k`, unlike `Color.fade`, which replaces it.
pub fn faded(c: C, k: f32) C {
    return C.init(c.r, c.g, c.b, @intFromFloat(@as(f32, @floatFromInt(c.a)) * std.math.clamp(k, 0, 1)));
}

pub fn icon(which: Icon, cx: f32, cy: f32, span: f32, opacity: f32) void {
    const glyph: [9]*const [9]u8 = switch (which) {
        .shield => .{ ".........", ".#######.", ".#######.", ".#######.", ".#######.", "..#####..", "...###...", "....#....", "........." },
        .sword => .{ ".......##", "......###", ".....###.", "....###..", ".#.###...", "..###....", "..####...", ".##..#...", "##......." },
        .bow => .{ "...####..", "...#...#.", "...#....#", "...#....#", ".########", "..##....#", "...#....#", "...#...#.", "...####.." },
        .soul => .{ "....#....", "....#....", "...###...", "..#####..", "#########", "..#####..", "...###...", "....#....", "....#...." },
        .arrows => .{ ".....####", "......###", "......#.#", ".....#..#", "....#....", "..##.....", ".##......", ".###.....", "#........" },
    };
    drawGlyph(glyph, cx, cy, @max(1, @floor(span / 12)), faded(gild, opacity));
}

fn drawGlyph(glyph: [9]*const [9]u8, cx: f32, cy: f32, step: f32, color: C) void {
    const half: f32 = @as(f32, glyph.len) / 2;
    const x = @round(cx - step * half);
    const y = @round(cy - step * half);
    for (glyph, 0..) |row, j| {
        for (row, 0..) |pixel, i| {
            if (pixel == '#') rl.drawRectangleRec(R.init(x + step * @as(f32, @floatFromInt(i)), y + step * @as(f32, @floatFromInt(j)), step, step), color);
        }
    }
}

pub fn flaskIcon(fill: C, cx: f32, cy: f32, span: f32, filled: f32, opacity: f32) void {
    const glyph = [9]*const [9]u8{ "...###...", "....#....", "...#.#...", "..#...#..", ".#.....#.", ".#.....#.", ".#.....#.", "..#...#..", "...###..." };
    const step = @max(1, @floor(span / 12));
    const outline = rl.colorLerp(rl.colorLerp(bronze, fill, 0.55), gild, filled);
    drawGlyph(glyph, cx, cy, step, faded(outline, opacity));
    if (filled > 0) {
        const x = @round(cx - 4.5 * step);
        const y = @round(cy - 4.5 * step);
        rl.drawRectangleRec(R.init(x + 2 * step, y + 5 * step, 5 * step, 2 * step), faded(fill, filled * opacity));
    }
}

pub fn frame(cx: f32, cy: f32, ornate: bool, opacity: f32) void {
    const tex = if (ornate) large else small;
    const w: f32 = @floatFromInt(tex.width);
    const h: f32 = @floatFromInt(tex.height);
    rl.drawTextureV(tex, V.init(@round(cx - w / 2), @round(cy - h / 2)), faded(.white, opacity));
}

fn shadow(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, spacing: f32, color: C) void {
    const offset = @max(1, @floor(size / 14)) + 1;
    rl.drawTextEx(font, s, V.init(x + offset, y + offset), size, spacing, shadowColor(color));
}

fn shadowColor(color: C) C {
    return C.init(0, 0, 0, @intCast(@as(u16, color.a) * 200 / 255));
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
    left,
    center,
    right,

    fn share(a: Align) f32 {
        return switch (a) {
            .left => 0,
            .center => 0.5,
            .right => 1,
        };
    }
};

pub fn alignX(font: rl.Font, s: [:0]const u8, x: f32, size: f32, spacing: f32, a: Align) f32 {
    return x - prompts.width(font, s, size, spacing) * a.share();
}

pub fn engraved(font: rl.Font, s: [:0]const u8, cx: f32, y: f32, size: f32, spacing: f32, color: C) void {
    engravedAt(font, s, cx, .center, y, size, spacing, color);
}

pub fn engravedAt(font: rl.Font, s: [:0]const u8, at: f32, anchor: Align, y: f32, size: f32, spacing: f32, color: C) void {
    var x = alignX(font, s, at, size, spacing, anchor);
    if (prompts.has(s)) return prompts.draw(font, s, V.init(x, y), size, spacing, color, shadowColor(color));
    shadow(font, s, x, y, size, spacing, color);
    const scale = size / @as(f32, @floatFromInt(font.baseSize));
    const tw: f32 = @floatFromInt(font.texture.width);
    const th: f32 = @floatFromInt(font.texture.height);
    const gl = rl.gl;
    gl.rlSetTexture(font.texture.id);
    gl.rlBegin(gl.rl_quads);
    var offset: usize = 0;
    while (offset < s.len and s[offset] != 0) {
        var bytes: i32 = 0;
        const ch = rl.getCodepointNext(s[offset..], &bytes);
        offset += @intCast(bytes);
        const i = glyphIndex(font, ch);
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
