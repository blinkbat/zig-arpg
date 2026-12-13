const Icon = @import("prompt_text.zig").Icon;
const std = @import("std");
const rl = @import("raylib");
const hud = @import("hud.zig");
const art = @import("hud_art.zig");
const controls = @import("controls.zig");
const script = @import("script.zig");
const sim = @import("game.zig");
const world = @import("world.zig");
const Viewer = @import("hero_view.zig").Viewer;
const Looks = @import("wardrobe.zig").Looks;
const R = rl.Rectangle.init;
const C = rl.Color.init;
const V = rl.Vector2.init;

const ink = C(241, 232, 210, 255);
const gold = C(233, 199, 130, 255);
const backing = C(29, 33, 30, 247);
const body_size = 22;
const row_height = 33;
const visible_rows = 5;
const line_height = 25;
const fade_time: f32 = 0.17;

const choice_prefix = blk: {
    var glyphs: [script.Choices.max][:0]const u8 = undefined;
    var max_len: usize = 0;
    for (controls.DialogueInput.choice_keys, &glyphs) |key, *glyph| {
        glyph.* = controls.keyGlyph(key);
        max_len = @max(max_len, glyph.len + 2);
    }
    break :blk .{ .glyphs = glyphs, .max_len = max_len };
};
pub const TextBuffer = [@max(script.max_text, script.Caption.max + choice_prefix.max_len) + 1]u8;
pub const WrappedRows = [script.Prose.max + 1][]const u8;

pub fn fit(font: rl.Font, s: [:0]const u8, size: f32, width: f32) f32 {
    return @min(size, size * width / @max(1, hud.width(font, s, size, 0)));
}

pub fn wrap(font: rl.Font, value: []const u8, size: f32, width: f32, out: [][]const u8) [][]const u8 {
    if (value.len == 0) return out[0..0];
    const scale = if (font.texture.id != 0 and value.len <= script.max_text and
        std.mem.indexOfScalar(u8, value, 0) == null and std.unicode.utf8ValidateSlice(value))
        size / @as(f32, @floatFromInt(font.baseSize))
    else
        null;
    var pos: usize = 0;
    var count: usize = 0;
    var buf: TextBuffer = undefined;
    while (pos < value.len and count < out.len) {
        var end = pos;
        var space = pos;
        var advance: f32 = 0;
        while (end < value.len and value[end] != '\n') {
            const next = end + (std.unicode.utf8ByteSequenceLength(value[end]) catch 1);
            if (next > value.len) break;
            const measured = if (scale) |factor| measured: {
                const codepoint = std.unicode.utf8Decode(value[end..next]) catch unreachable;
                const index = art.glyphIndex(font, codepoint);
                const glyph = font.glyphs[index];
                advance += if (glyph.advanceX > 0)
                    @floatFromInt(glyph.advanceX)
                else
                    font.recs[index].width + @as(f32, @floatFromInt(glyph.offsetX));
                break :measured @max(0, advance) * factor;
            } else hud.width(font, hud.copyText(&buf, value[pos..next]), size, 0);
            if (measured > width and end > pos) {
                if (value[end] != ' ' and space > pos) end = space;
                break;
            }
            if (value[end] == ' ') space = end;
            end = next;
        }
        out[count] = value[pos..end];
        count += 1;
        pos = @max(pos + 1, end);
        if (end < value.len and value[end] == '\n') pos = end + 1 else {
            while (pos < value.len and value[pos] == ' ') pos += 1;
        }
    }
    return out[0..count];
}

const Layout = struct {
    plate: rl.Rectangle,
    picture: rl.Rectangle,
    copy: rl.Rectangle,
    body_y: f32,
    options_y: f32,

    fn init(view: hud.View, line: *const script.Line, fade: f32, preview: bool, rows: [][]const u8) struct { Layout, [][]const u8 } {
        const width = @min(view.w - 72, 880);
        const picture = line.portrait != .none;
        const portrait_size = 136;
        const portrait_x = 24;
        const portrait_y = 26;
        const edge: f32 = if (picture) portrait_x + portrait_size + 16 else 28;
        const copy_width = width - edge - 28;
        const prose = wrap(art.data, line.text.items(), body_size, copy_width, rows);
        const body: f32 = if (line.speaker.items().len == 0) 24 else 52;
        const prose_lines: f32 = @floatFromInt(@min(prose.len, visible_rows));
        const options: f32 = @floatFromInt(@max(1, line.choices.items().len));
        const choices_y = body + prose_lines * line_height + 10;
        const footer: f32 = if (preview or prose.len > visible_rows) 37 else 18;
        const height = @max(choices_y + options * row_height + footer, if (picture) @as(f32, portrait_y + portrait_size + 24) else 0);
        const plate = R((view.w - width) * 0.5, view.h - height - 32 + 18 * (1 - fade), width, height);
        return .{
            .{
                .plate = plate,
                .picture = R(plate.x + portrait_x, plate.y + portrait_y, portrait_size, portrait_size),
                .copy = R(plate.x + edge, plate.y + 22, copy_width, plate.height - 44),
                .body_y = plate.y + body,
                .options_y = plate.y + choices_y,
            },
            prose,
        };
    }

    fn option(l: Layout, i: usize) rl.Rectangle {
        return R(l.copy.x, l.options_y + @as(f32, @floatFromInt(i)) * row_height, l.copy.width, row_height - 4);
    }
};

pub fn update(rt: *script.Runtime, s: *const script.Script, frame: controls.Frame, size: rl.Vector2, dt: f32, preview: bool) void {
    rt.fade = std.math.clamp(rt.fade + (if (rt.active) dt else -dt) / fade_time, 0, 1);
    if (!rt.active) return;
    const line = rt.currentLine(s) orelse return;
    const count = @max(line.choices.items().len, 1);
    const input = frame.menu;
    if (input.back or input.pause) {
        rt.active = false;
        return;
    }
    if (input.up) rt.cursor -|= 1;
    if (input.down) rt.cursor = @min(rt.cursor + 1, count - 1);
    const wheel = frame.wheel;
    const page_up = input.left or frame.dialogue.page_up;
    const page_down = input.right or frame.dialogue.page_down;
    const pointer_moved = input.mouse_moved or input.mouse_pressed;
    if (wheel != 0 or page_down or pointer_moved) {
        const view = hud.View.fromPixels(size);
        var rows: WrappedRows = undefined;
        const l, const prose = Layout.init(view, line, rt.fade, preview, &rows);
        const mouse = view.toView(frame.pointer);
        const scroll = if (rl.checkCollisionPointRec(mouse, l.plate)) wheel else 0;
        if (scroll > 0 or page_up) rt.scroll -|= 1;
        if (scroll < 0 or page_down) rt.scroll = @min(rt.scroll + 1, prose.len -| visible_rows);
        if (pointer_moved) for (0..count) |i| {
            if (!rl.checkCollisionPointRec(mouse, l.option(i))) continue;
            rt.cursor = i;
            if (input.mouse_pressed) return rt.choose(s, i);
        };
    } else if (page_up) {
        rt.scroll -|= 1;
    }
    if (frame.dialogue.choice) |i| if (i < count) return rt.choose(s, i);
    if (input.confirm or frame.input.interact) rt.choose(s, rt.cursor);
}

pub fn step(g: *sim.Game, w: *const world.World, frame: controls.Frame, size: rl.Vector2, dt: f32, area: *@import("arena.zig").Arena) bool {
    const rt = &g.script;
    if (!rt.active and rt.fade == 0) return false;
    g.advanceReactionEffects(dt, area);
    update(rt, &w.script, frame, size, dt, false);
    return true;
}

pub fn drawPlay(g: *sim.Game, w: *const world.World, viewer: *Viewer, looks: Looks, font: rl.Font, pad: bool, title: *@import("retro.zig").Screen) !void {
    draw(&g.script, &w.script, viewer, looks, font, pad, false);
    try hud.drawScriptOverlay(font, g, title);
}

pub fn draw(rt: *script.Runtime, s: *const script.Script, viewer: *Viewer, looks: Looks, font: rl.Font, pad: bool, preview: bool) void {
    if (!rt.active and rt.fade == 0) return;
    const line = rt.currentLine(s) orelse return;
    const portrait = viewer.portrait(line.portrait, looks, line.style()) catch null;
    const view = hud.View.begin();
    defer rl.endMode2D();
    const alpha = rt.fade;
    var rows: WrappedRows = undefined;
    const l, const lines = Layout.init(view, line, alpha, preview, &rows);
    rl.drawRectangleRec(R(0, 0, view.w, view.h), rl.Color.black.fade(0.4 * alpha));
    hud.borderedPanel(l.plate, backing.fade(alpha));
    if (portrait) |image| drawPortrait(image, l.picture, alpha);
    var buf: TextBuffer = undefined;
    const speaker = hud.copyText(&buf, line.speaker.items());
    hud.label(font, speaker, l.copy.x, l.copy.y, fit(font, speaker, 24, l.copy.width), 0, gold.fade(alpha));
    const prose_font = art.data;
    const max_scroll = lines.len -| visible_rows;
    rt.scroll = @min(rt.scroll, max_scroll);
    for (lines[rt.scroll..][0..@min(lines.len - rt.scroll, visible_rows)], 0..) |row, i| {
        hud.label(prose_font, hud.copyText(&buf, row), l.copy.x, l.body_y + @as(f32, @floatFromInt(i)) * line_height, body_size, 0, ink.fade(alpha));
    }
    const options = line.choices.items();
    for (0..@max(options.len, 1)) |i| {
        const hit = i == rt.cursor;
        const box = l.option(i);
        rl.drawRectangleRec(box, (if (hit) C(87, 76, 48, 255) else C(48, 54, 49, 255)).fade(alpha));
        const text = if (options.len == 0) (if (line.next == 0) "End" else "Continue") else if (options[i].text.items().len == 0) "Untitled choice" else options[i].text.items();
        const shown = if (!pad and options.len > 0) std.fmt.bufPrintZ(&buf, "{s}  {s}", .{ choice_prefix.glyphs[i], text }) catch unreachable else hud.copyText(&buf, text);
        const size = fit(prose_font, shown, 20, box.width - 20);
        hud.label(prose_font, shown, box.x + 10, box.y + (box.height - size) / 2, size, 0, (if (hit) gold else ink).fade(alpha));
    }
    const footer = l.plate.y + l.plate.height - 26;
    if (preview) {
        const back = if (pad) comptime controls.bindings.back.hint(true) ++ " Return to editor" else comptime controls.bindings.back.hint(false) ++ " Return to editor";
        hud.label(font, back, l.copy.x, footer, 16, 0, gold.fade(alpha));
    }
    if (max_scroll > 0) {
        const scroll_pad = comptime Icon.dl.text() ++ " " ++ Icon.dr.text() ++ " Read more";
        const scroll_mouse = comptime Icon.wheel.text() ++ " Read more";
        const hint = if (pad) scroll_pad else scroll_mouse;
        hud.right(font, hint, l.copy.x + l.copy.width, footer, 16, 0, gold.fade(alpha));
    }
}

pub fn drawPortrait(image: rl.Texture2D, box: rl.Rectangle, alpha: f32) void {
    rl.drawRectangleRec(hud.outset(box, 2), gold.fade(alpha));
    rl.drawTexturePro(image, R(0, 0, @floatFromInt(image.width), -@as(f32, @floatFromInt(image.height))), box, V(0, 0), 0, rl.Color.white.fade(alpha));
}

test "dialogue wrap matches Raylib prefix width at a line break" {
    var pixel = rl.Color.white;
    const image = rl.Image{ .data = &pixel, .width = 1, .height = 1, .mipmaps = 1, .format = .uncompressed_r8g8b8a8 };
    var glyphs = [_]rl.GlyphInfo{
        .{ .value = 'a', .offsetX = 0, .offsetY = 0, .advanceX = 11, .image = image },
        .{ .value = ' ', .offsetX = 0, .offsetY = 0, .advanceX = 7, .image = image },
        .{ .value = '?', .offsetX = -2, .offsetY = 0, .advanceX = 0, .image = image },
    };
    var rects = [_]rl.Rectangle{ R(0, 0, 8, 0), R(0, 0, 3, 0), R(0, 0, 14.5, 0) };
    const font = rl.Font{
        .baseSize = 29,
        .glyphCount = glyphs.len,
        .glyphPadding = 0,
        .texture = .{ .id = 1, .width = 1, .height = 1, .mipmaps = 1, .format = image.format },
        .recs = &rects,
        .glyphs = &glyphs,
    };
    const size = 24;
    const width = hud.width(font, "a \xc3\xa9", size, 0);
    var rows: WrappedRows = undefined;
    const value = "a \xc3\xa9\na";
    const exact = wrap(font, value, size, width, &rows);
    try std.testing.expectEqual(@as(usize, 2), exact.len);
    try std.testing.expectEqualStrings("a \xc3\xa9", exact[0]);
    try std.testing.expectEqualStrings("a", exact[1]);
    const space_break = wrap(font, "a \xc3\xa9 a", size, width, &rows);
    try std.testing.expectEqual(@as(usize, 2), space_break.len);
    try std.testing.expectEqualStrings("a \xc3\xa9", space_break[0]);
    try std.testing.expectEqualStrings("a", space_break[1]);
    const just_narrower: f32 = @bitCast(@as(u32, @bitCast(width)) - 1);
    const wrapped = wrap(font, value, size, just_narrower, &rows);
    try std.testing.expectEqual(@as(usize, 3), wrapped.len);
    try std.testing.expectEqualStrings("a", wrapped[0]);
    try std.testing.expectEqualStrings("\xc3\xa9", wrapped[1]);
    try std.testing.expectEqualStrings("a", wrapped[2]);
}
