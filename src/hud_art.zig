const prompts = @import("prompt_text.zig");
const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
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
pub var data: rl.Font = std.mem.zeroes(rl.Font);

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

test "the small border's gold line runs unbroken between its corners" {
    // Raylib logs to stdout, which carries the test runner's protocol.
    rl.setTraceLogLevel(.none);
    defer rl.setTraceLogLevel(.info);
    const image = try rl.loadImageFromMemory(".png", @embedFile("assets/hud-border-small.png"));
    defer rl.unloadImage(image);
    const last_x = image.width - 2;
    const last_y = image.height - 2;
    var x: i32 = 1;
    while (x <= last_x) : (x += 1) for ([_]i32{ 1, last_y }) |y| try expectGold(image, x, y);
    var y: i32 = 1;
    while (y <= last_y) : (y += 1) for ([_]i32{ 1, last_x }) |edge| try expectGold(image, edge, y);
}

fn expectGold(image: rl.Image, x: i32, y: i32) !void {
    const c = rl.getImageColor(image, x, y);
    try std.testing.expect(c.a == 255 and c.r >= bronze.r and c.g >= bronze.g);
}

pub fn loadFont(bytes: []const u8) !rl.Font {
    const extra = [_]i32{
        'ı',  'Ł',  'ł',  'Œ',  'œ',  'Š',  'š',  'Ÿ',  'Ž',  'ž',  'ƒ',  'ˆ',  'ˇ',  '˘',
        '˙',  '˚',  '˛',  '˜',  '˝',  'π',  '–', '—', '‘', '’', '‚', '“', '”', '„',
        '†', '‡', '•', '…', '‰', '‹', '›', '⁄', '€', '™', 'Ω', '↑', '∂', '∆',
        '∏', '∑', '−', '√', '∞', '∫', '≈', '≠', '≤', '≥', '◊', 'ﬁ', 'ﬂ',
    };
    const latin_count = 96;
    const alphabet_count = ascii_count + latin_count;
    var glyphs: [alphabet_count + extra.len]i32 = undefined;
    for (glyphs[0..ascii_count], ascii_first..) |*glyph, i| glyph.* = @intCast(i);
    for (glyphs[ascii_count..alphabet_count], 160..) |*glyph, i| glyph.* = @intCast(i);
    @memcpy(glyphs[alphabet_count..], &extra);
    var font = try rl.loadFontFromMemory(".ttf", bytes, 64, &glyphs);
    mipmap(&font.texture);
    return font;
}

pub fn glyphAdvance(font: rl.Font, codepoint: i32) f32 {
    const index = glyphIndex(font, codepoint);
    const glyph = font.glyphs[index];
    return if (glyph.advanceX > 0)
        @floatFromInt(glyph.advanceX)
    else
        font.recs[index].width + @as(f32, @floatFromInt(glyph.offsetX));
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

pub const Icon = enum { shield, sword, bow, mace, poleaxe, wand, staff, spear, hookshot, firebolt, fragment, chipped_fragment, balanced_fragment, prismatic_fragment, murkberry, brineberry, firebomb, poison_vial, rancid_meat, glowcap_morsel, smokebomb, firefly_wax, duskroot, crystal_echo, bloodcap, pitch_jar, ice_arrows, needlepoint, sporetenders_hood, arrows, patched_cap, padded_vest, worn_boots, copper_band, runners_ring, clouded_glass_ring, moss_ring, clotted_ring, pewter_knot, magpie_ring, duelists_ring, mourners_ring, scroll, note, bestiary, empty_flask, barbed_hookshot, flame_bow, black_widow, mirror_shield, moth_lantern };

pub fn withAlpha(c: C, alpha: u8) C {
    return C.init(c.r, c.g, c.b, alpha);
}

pub fn faded(c: C, k: f32) C {
    return withAlpha(c, calc.fadeByte(c.a, std.math.clamp(k, 0, 1)));
}

pub fn icon(which: Icon, cx: f32, cy: f32, span: f32, opacity: f32) void {
    iconIn(which, cx, cy, span, faded(gild, opacity));
}

pub fn iconIn(which: Icon, cx: f32, cy: f32, span: f32, color: C) void {
    drawGlyph(glyphOf(which), cx, cy, @max(1, @floor(span / 12)), color);
}

const ring_band = [_]*const [9]u8{ "...###...", "..#...#..", ".#.....#.", ".#.....#.", "..#...#..", "...###..." };

fn glyphOf(which: Icon) [9]*const [9]u8 {
    return switch (which) {
        .shield => .{ ".........", ".#######.", ".#######.", ".#######.", ".#######.", "..#####..", "...###...", "....#....", "........." },
        .sword => .{ ".......##", "......###", ".....###.", "....###..", ".#.###...", "..###....", "..####...", ".##..#...", "##......." },
        .bow => .{ "...####..", "...#...#.", "...#....#", "...#....#", ".########", "..##....#", "...#....#", "...#...#.", "...####.." },
        .mace => .{ "......#..", ".....###.", "....#####", ".....###.", "....#.#..", "...#.....", "..#......", "##.......", "#........" },
        .poleaxe => .{ "....#....", "....#.#..", "....####.", "...######", "....####.", "....#.#..", "....#....", "....#....", "....#...." },
        .wand => .{ "........#", "......#..", ".....###.", "......#..", ".....#...", "....#....", "...#.....", "..#......", ".#......." },
        .staff => .{ "...###...", "..#...#..", "..#.#.#..", "...###...", "....#....", "....#....", "....#....", "....#....", "...###..." },
        .spear => .{ "....#....", "...###...", "...###...", "....#....", "...###...", "....#....", "....#....", "....#....", "....#...." },
        .hookshot => .{ "....#....", "...###...", "..#####..", ".##.#.##.", ".#..#..#.", "....#....", "...###...", "...###...", "...###..." },
        .barbed_hookshot => .{ "....#....", "..#####..", ".##.#.##.", ".#..#..#.", "...###...", "..#.#.#..", "....#....", "...###...", "...###..." },
        .flame_bow => .{ "..###..#.", "..#..#.##", "..#..####", "..#..#.#.", "#########", "..#...#..", "..#..#...", "..#..#...", "..###...." },
        .black_widow => .{ "..#####..", "..#....#.", "..#.##..#", "..#..#..#", ".########", "..#..#..#", "..#.##..#", "..#....#.", "..#####.." },
        .mirror_shield => .{ "...###...", ".##...##.", ".#....#..", "#....#..#", "#...#...#", "#..#....#", ".##....#.", ".##...##.", "...###..." },
        .moth_lantern => .{ "...###...", "...#.#...", "..#####..", ".#######.", "..#.#.#..", "..#.#.#..", "..#.#.#..", ".#######.", "....#...." },
        .bestiary => .{ ".........", ".###.###.", "#...#...#", "#.#.#.#.#", "#...#...#", "#.#.#.#.#", "#...#...#", ".###.###.", "....#...." },
        .firebolt => .{ "....#....", "...##....", "...###...", "..####.#.", "..#####..", ".###.###.", ".##...##.", ".###.###.", "..#####.." },
        .murkberry => .{ "...#..###", "....####.", ".##.#....", "...#..##.", ".###.####", "####.####", ".###..##.", "...###...", "....#...." },
        .brineberry => .{ "..#...###", "...#.###.", "....#....", "..#####..", ".###.###.", ".##...##.", ".###.###.", "..#####..", "...###..." },
        .firebomb => .{ ".....##.#", "....#..#.", "...###..#", "..#####..", ".#######.", ".##...##.", ".#######.", "..#####..", "...###..." },
        .poison_vial => .{ "...###...", "..#####..", "...#.#...", "...#.#...", "..#...#..", ".#.....#.", ".#######.", ".#######.", "..#####.." },
        .rancid_meat => .{ "...####..", "..######.", ".###..###", ".###..###", ".#######.", "..#####..", ".##......", "###......", ".#......." },
        .glowcap_morsel => .{ "#...#...#", "...###...", "..#####..", ".#######.", ".##.#.##.", "....#....", "....#....", "...##....", "........." },
        .smokebomb => .{ "..##.....", ".####.##.", "..##.####", "....#.##.", "...###...", "..#####..", ".#######.", "..#####..", "...###..." },
        .firefly_wax => .{ "#...#...#", ".#..#..#.", ".........", "...###...", "..#####..", ".#######.", ".#######.", "..#####..", "........." },
        .duskroot => .{ "...#.#...", "....#....", "...###...", "..#####..", "..####...", "...###...", "...##.#..", "..#.#....", ".#...#..." },
        .crystal_echo => .{ "....#....", "....#....", ".#.###.#.", "#..###..#", "#.#####.#", "#..###..#", ".#.###.#.", "....#....", "....#...." },
        .fragment => .{ "....#....", "....#....", "...###...", "..#####..", "#########", "..#####..", "...###...", "....#....", "....#...." },
        .chipped_fragment => .{ ".....#...", "....###..", "...###...", "..###....", "..######.", "..#####..", "..####...", "...##....", "...#....." },
        .balanced_fragment => .{ "....#....", "...###...", "..#.#.#..", ".#..#..#.", ".#######.", ".#..#..#.", "..#.#.#..", "...###...", "....#...." },
        .prismatic_fragment => .{ "....#....", ".#.###.#.", "..##.##..", ".##...##.", "##..#..##", ".##...##.", "..##.##..", ".#.###.#.", "....#...." },
        .empty_flask => .{ "...###...", "....#....", "...#.#...", "..#...#..", ".#.....#.", ".#.....#.", ".#.....#.", "..#...#..", "...###..." },
        .bloodcap => .{ "...###...", "..#####..", ".#######.", "#########", "....#....", "...##....", "...###...", "..#####..", "...###..." },
        .pitch_jar => .{ "..#####..", "...###...", "..#####..", ".#######.", "###...###", "##..#..##", "###...###", ".#######.", "..#####.." },
        .ice_arrows => .{ ".....####", "....#####", "......###", "...#.#.##", "....#..#.", "...#.#...", ".##......", ".###.....", "#........" },
        .needlepoint => .{ ".........", ".......##", ".....###.", "..#.###..", "...###...", "...##....", "..#..#...", ".#.......", "##......." },
        .sporetenders_hood => .{ "...###...", "..#####..", ".#######.", ".##...##.", "##.....##", "##.....##", "###...###", ".###.###.", "...###..." },
        .arrows => .{ ".....####", "......###", "......#.#", ".....#..#", "....#....", "..##.....", ".##......", ".###.....", "#........" },
        .patched_cap => .{ ".........", "...###...", "..####.#.", ".####.##.", ".###.###.", ".#######.", "#########", ".........", "........." },
        .padded_vest => .{ ".........", ".##...##.", ".###.###.", "..##.##..", "..##.##..", "..##.##..", "..##.##..", "..##.##..", "........." },
        .worn_boots => .{ "..####...", "..####...", ".........", "..###....", "..###....", "..#####..", "..######.", ".........", "..######." },
        .copper_band => .{ ".........", "..#####..", ".##...##.", ".#.....#.", ".#.....#.", ".#.....#.", ".##...##.", "..#####..", "........." },
        .runners_ring => .{ "..#.#....", "...#.#...", "..#.#...." } ++ ring_band,
        .clouded_glass_ring => .{ "...###...", "..#####..", "..#####.." } ++ ring_band,
        .moss_ring => .{ ".##...##.", ".###.###.", "...#.#..." } ++ ring_band,
        .clotted_ring => .{ "....#....", "...###...", "...###..." } ++ ring_band,
        .pewter_knot => .{ "..##.##..", "..#.#.#..", "..##.##.." } ++ ring_band,
        .magpie_ring => .{ ".##...#..", ".##..###.", "..##..#.." } ++ ring_band,
        .duelists_ring => .{ "..#...#..", "...#.#...", "....#...." } ++ ring_band,
        .mourners_ring => .{ "...###...", "..#.#.#..", "...###...", "...#.#...", "..#...#..", ".#.......", ".#.....#.", "..#...#..", "...###..." },
        .note => .{ ".#####...", ".#...##..", ".#...###.", ".#.....#.", ".#.###.#.", ".#.....#.", ".#.###.#.", ".#.....#.", ".#######." },
        .scroll => .{ ".#######.", "##.....##", ".#######.", "..#...#..", "..#.#.#..", "..#...#..", ".#######.", "##.....##", ".#######." },
    };
}

const well_top = C.init(13, 11, 9, 255);
const well_bottom = C.init(6, 5, 4, 255);
const well_alpha = [2]f32{ 68, 148 };
const outline_alpha = [2]f32{ 80, 150 };
const rim_alpha = [2]f32{ 122, 240 };
const candle = C.init(255, 176, 90, 16);

fn between(range: [2]f32, k: f32) u8 {
    return @intFromFloat(std.math.lerp(range[0], range[1], std.math.clamp(k, 0, 1)));
}

pub fn slot(bounds: R, held: f32) void {
    const x = @round(bounds.x);
    const y = @round(bounds.y);
    const w = @round(bounds.width);
    const h = @round(bounds.height);
    rl.drawRectangleRec(bounds, withAlpha(well_top, between(outline_alpha, held)));
    const well = between(well_alpha, held);
    rl.drawRectangleGradientV(@intFromFloat(x), @intFromFloat(y), @intFromFloat(w), @intFromFloat(h), withAlpha(well_top, well), withAlpha(well_bottom, well));
    const lip = @min(@floor(h / 5), 9);
    rl.drawRectangleGradientV(@intFromFloat(x + 1), @intFromFloat(y + 1), @intFromFloat(w - 2), @intFromFloat(lip), C.init(0, 0, 0, 130), C.init(0, 0, 0, 0));
    if (held > 0) rl.drawCircleGradient(@intFromFloat(x + w / 2), @intFromFloat(y + h / 2), @min(w, h) * 0.55, faded(candle, held), faded(candle, 0));
    panelBorder(bounds, between(rim_alpha, held));
}

pub fn tallyShelf(bounds: R, opacity: f32) void {
    rl.drawRectangleRec(bounds, faded(C.init(0, 0, 0, 170), opacity));
    rl.drawRectangleRec(R.init(bounds.x, bounds.y, bounds.width, 1), faded(withAlpha(bronze, 70), opacity));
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
    const glyph = glyphOf(.empty_flask);
    const step = @max(1, @floor(span / 12));
    const outline = rl.colorLerp(rl.colorLerp(bronze, fill, 0.55), gild, filled);
    drawGlyph(glyph, cx, cy, step, faded(outline, opacity));
    if (filled > 0) {
        const x = @round(cx - 4.5 * step);
        const y = @round(cy - 4.5 * step);
        rl.drawRectangleRec(R.init(x + 2 * step, y + 5 * step, 5 * step, 2 * step), faded(fill, filled * opacity));
    }
}

pub fn frame(cx: f32, cy: f32, scale: f32, opacity: f32) void {
    const w = @as(f32, @floatFromInt(large.width)) * scale;
    const h = @as(f32, @floatFromInt(large.height)) * scale;
    panelBorder(R.init(cx - w / 2, cy - h / 2, w, h), calc.toByte(opacity));
}

fn shadow(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, spacing: f32, color: C) void {
    const offset = @max(1, @floor(size / 14)) + 1;
    rl.drawTextEx(font, s, V.init(x + offset, y + offset), size, spacing, shadowColor(color));
}

fn shadowColor(color: C) C {
    return C.init(0, 0, 0, @intCast(@as(u16, color.a) * 200 / 255));
}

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
            const rows = [3]f32{ top, std.math.clamp(y + highlight_line * size, top, bottom), bottom };
            for (rows[0..2], rows[1..]) |a, b| {
                if (a == b) continue;
                for ([4]f32{ 0, 0, 1, 1 }, [4]f32{ a, b, b, a }) |edge, line| {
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
