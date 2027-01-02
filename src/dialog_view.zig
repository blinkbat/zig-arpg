const std = @import("std");
const sounds = @import("sound_bank.zig");
const portraits = @import("portraits.zig");
const text_format = @import("text_format.zig");
const rl = @import("raylib");
const hud = @import("hud.zig");
const hud_title = @import("hud_title.zig");
const art = @import("hud_art.zig");
const controls = @import("controls.zig");
const script = @import("map_script.zig");
const sim = @import("game.zig");
const world = @import("world.zig");
const render_target = @import("render_target.zig");
const shop_view = @import("shop_view.zig");
const Viewer = @import("hero_view.zig").Viewer;
const Looks = @import("wardrobe.zig").Looks;
const R = rl.Rectangle.init;
const C = rl.Color.init;
const V = rl.Vector2.init;

pub const gold = C(233, 199, 130, 255);
pub const backing = C(29, 33, 30, 247);
const body_size = 22;
const row_height = 33;
const visible_rows = 5;
const line_height = 25;
const fade_time: f32 = 0.17;
const screen_margin = 72;

const choice_keys = blk: {
    var glyphs: [script.Choices.max][:0]const u8 = undefined;
    for (controls.DialogueInput.choice_keys, &glyphs) |key, *glyph| glyph.* = controls.keyGlyph(key);
    break :blk glyphs;
};
const choice_key_max = text_format.longestOf(choice_keys);
pub const TextBuffer = [script.max_text + 1]u8;
pub const WrappedRows = [script.Prose.max + 1][]const u8;

pub fn plateWidth(view: hud.View, widest: f32) f32 {
    return @min(view.w - screen_margin, widest);
}

pub fn rise(fade: f32) f32 {
    return 18 * (1 - fade);
}

pub fn drawScrim(view: hud.View, fade: f32) void {
    rl.drawRectangleRec(R(0, 0, view.w, view.h), rl.Color.black.fade(0.4 * fade));
}

pub fn wrap(font: rl.Font, value: []const u8, size: f32, width: f32, out: [][]const u8) [][]const u8 {
    return hud.wrapText(script.max_text, font, value, size, width, out);
}

const Layout = struct {
    plate: rl.Rectangle,
    picture: rl.Rectangle,
    copy: rl.Rectangle,
    body_y: f32,
    options_y: f32,

    fn init(view: hud.View, line: *const script.Line, cast: portraits.Cast, choices: usize, fade: f32, preview: bool, rows: [][]const u8) struct { Layout, [][]const u8 } {
        const width = plateWidth(view, 880);
        const picture = cast.portrait.figure != .none;
        const portrait_size = 136;
        const portrait_x = 24;
        const portrait_y = 26;
        const edge: f32 = if (picture) portrait_x + portrait_size + 16 else 28;
        const copy_width = width - edge - 28;
        const prose = wrap(art.data, line.text.items(), body_size, copy_width, rows);
        const body: f32 = if (cast.name.len == 0) 24 else 52;
        const prose_lines: f32 = @floatFromInt(@min(prose.len, visible_rows));
        const options: f32 = @floatFromInt(@max(1, choices));
        const choices_y = body + prose_lines * line_height + 10;
        const footer: f32 = if (preview or prose.len > visible_rows) 46 else 40;
        const height = @max(choices_y + options * row_height + footer, if (picture) @as(f32, portrait_y + portrait_size + 24) else 0);
        const plate = R((view.w - width) * 0.5, view.h - height - 32 + rise(fade), width, height);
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

fn answer(rt: *@import("script.zig").Runtime, s: *const script.Script, choice: usize) void {
    const replying = rt.options(s).len > 0;
    rt.choose(s, choice);
    sounds.emit(if (replying) .choose_reply else if (rt.active) .next_line else .end_conversation);
}

pub fn update(rt: *@import("script.zig").Runtime, w: *const world.World, library: *const portraits.Library, frame: controls.Frame, size: rl.Vector2, dt: f32, scene: ?@import("script.zig").Scene) void {
    if (rt.active) rt.tickDialogue(w, dt, scene);
    const s = &w.script;
    const preview = scene == null;
    rt.fade = hud.fadeToward(rt.fade, rt.active, dt / fade_time);
    if (!rt.active) return;
    if (rt.shop != null) return shop_view.update(rt, frame.menu);
    const line = rt.currentLine(s) orelse return;
    const choices = rt.options(s).len;
    const count = @max(choices, 1);
    const input = frame.menu;
    if (input.backRequested()) {
        sounds.emit(.end_conversation);
        return rt.close(s);
    }
    const highlighted = rt.cursor;
    if (input.up) rt.cursor -|= 1;
    if (input.down) rt.cursor = @min(rt.cursor + 1, count - 1);
    const wheel = frame.wheel;
    const page_up = input.left or frame.dialogue.page_up;
    const page_down = input.right or frame.dialogue.page_down;
    const pointer_moved = input.mouse_moved or input.mouse_pressed;
    if (wheel != 0 or page_down or pointer_moved) {
        const view = hud.View.fromPixels(size);
        var rows: WrappedRows = undefined;
        const l, const prose = Layout.init(view, line, library.cast(line), choices, rt.fade, preview, &rows);
        const mouse = view.toView(frame.pointer);
        const scroll = if (rl.checkCollisionPointRec(mouse, l.plate)) wheel else 0;
        if (scroll > 0 or page_up) rt.scroll -|= 1;
        if (scroll < 0 or page_down) rt.scroll = @min(rt.scroll + 1, prose.len -| visible_rows);
        if (pointer_moved) if (hud.pointedRow(mouse, count, l, Layout.option)) |i| {
            rt.cursor = i;
            if (input.mouse_pressed) return answer(rt, s, i);
        };
    } else if (page_up) {
        rt.scroll -|= 1;
    }
    if (frame.dialogue.choice) |i| if (i < count) return answer(rt, s, i);
    if (input.confirm or frame.input.interact) return answer(rt, s, rt.cursor);
    if (rt.cursor != highlighted) sounds.emit(.menu_move);
}

pub fn step(g: *sim.Game, w: *const world.World, library: *const portraits.Library, frame: controls.Frame, size: rl.Vector2, dt: f32, area: *@import("arena.zig").Arena) bool {
    const rt = &g.script;
    if (!rt.active and rt.fade == 0) return false;
    g.advanceReactionEffects(dt, area);
    update(rt, w, library, frame, size, dt, .{ .hero = g, .area = area });
    return true;
}

pub fn drawPlay(g: *sim.Game, w: *const world.World, viewer: *Viewer, looks: Looks, font: rl.Font, pad: bool, title: *@import("retro.zig").Screen) !void {
    draw(&g.script, &w.script, viewer, looks, font, .{ .pad = pad });
    try hud_title.drawScriptOverlay(font, g, title);
}

pub fn draw(rt: *@import("script.zig").Runtime, s: *const script.Script, viewer: *Viewer, looks: Looks, font: rl.Font, mode: struct { pad: bool = false, preview: bool = false }) void {
    const pad = mode.pad;
    const preview = mode.preview;
    if (!rt.active and rt.fade == 0) return;
    if (rt.shop) |shop| return shop_view.draw(shop, font, pad, rt.fade);
    const line = rt.currentLine(s) orelse return;
    const cast = viewer.library.cast(line);
    const portrait = viewer.savedPortrait(cast.portrait, looks) catch null;
    const view = hud.View.begin();
    defer rl.endMode2D();
    const alpha = rt.fade;
    const offered = rt.options(s);
    const options = offered.constSlice();
    var rows: WrappedRows = undefined;
    const l, const lines = Layout.init(view, line, cast, options.len, alpha, preview, &rows);
    drawScrim(view, alpha);
    hud.borderedPanel(l.plate, art.faded(backing, alpha));
    if (portrait) |image| drawPortrait(image, l.picture, alpha);
    var buf: TextBuffer = undefined;
    const speaker = hud.copyText(&buf, cast.name);
    hud.label(font, speaker, l.copy.x, l.copy.y, hud.fitSize(font, speaker, 24, l.copy.width), 0, gold.fade(alpha));
    const prose_font = art.data;
    const max_scroll = lines.len -| visible_rows;
    rt.scroll = @min(rt.scroll, max_scroll);
    for (lines[rt.scroll..][0..@min(lines.len - rt.scroll, visible_rows)], 0..) |row, i| {
        hud.label(prose_font, hud.copyText(&buf, row), l.copy.x, l.body_y + @as(f32, @floatFromInt(i)) * line_height, body_size, 0, hud.ivory.fade(alpha));
    }
    for (0..@max(options.len, 1)) |i| {
        const hit = i == rt.cursor;
        const box = l.option(i);
        rl.drawRectangleRec(box, (if (hit) C(87, 76, 48, 255) else C(48, 54, 49, 255)).fade(alpha));
        const text = if (options.len == 0) (if (line.next == 0) "End" else "Continue") else if (options[i].text.items().len == 0) "Untitled choice" else options[i].text.items();
        const shown = hud.copyText(&buf, text);
        const size = hud.fitSize(prose_font, shown, 20, box.width - 20);
        hud.label(prose_font, shown, box.x + 10, box.y + (box.height - size) / 2, size, 0, (if (hit) gold else hud.ivory).fade(alpha));
    }
    var commands = hud.CommandRow{ .pad = pad };
    if (options.len > 1) commands.vertical("Move");
    commands.bind(controls.bindings.confirm, if (options.len > 0) "Choose" else if (line.next == 0) "End" else "Continue");
    commands.bind(controls.bindings.back, if (preview) "Return to editor" else "Leave");
    if (max_scroll > 0) commands.add(controls.bindings.read_more.hint(pad));
    const range_text = text_format.Format("{s} - {s}", .{ choice_key_max, choice_key_max });
    var keys: range_text.Buffer = undefined;
    if (!pad and options.len > 1) {
        const range = range_text.print(&keys, .{ choice_keys[0], choice_keys[options.len - 1] });
        commands.action(range, "Choose by number");
    }
    commands.draw(R(l.copy.x, l.plate.y + l.plate.height - 38, l.copy.width, 30), gold.fade(alpha));
}

pub fn drawPortrait(image: rl.Texture2D, box: rl.Rectangle, alpha: f32) void {
    rl.drawTexturePro(image, render_target.flippedSource(image), box, V(0, 0), 0, rl.Color.white.fade(alpha));
    hud.smallBorder(hud.outset(box, 2), rl.Color.white.fade(alpha));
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
    const spaced = wrap(font, "a \xc3\xa9  \na", size, width, &rows);
    try std.testing.expectEqual(@as(usize, 2), spaced.len);
    try std.testing.expectEqualStrings("a", spaced[1]);
    const long_line = "a" ** 32;
    const tooltip = (long_line ++ "\n") ** 20;
    try std.testing.expect(tooltip.len > script.max_text);
    const long_rows = hud.wrapText(tooltip.len, font, tooltip, size, hud.width(font, long_line, size, 0), &rows);
    try std.testing.expectEqual(20, long_rows.len);
    for (long_rows) |row| try std.testing.expectEqualStrings(long_line, row);
    const just_narrower: f32 = @bitCast(@as(u32, @bitCast(width)) - 1);
    var clipped: TextBuffer = undefined;
    try std.testing.expectEqualStrings(value, hud.fitText(font, hud.copyText(&clipped, value), width, size));
    try std.testing.expectEqualStrings("a ", hud.fitText(font, hud.copyText(&clipped, value), just_narrower, size));
    try std.testing.expectEqualStrings("", hud.fitText(font, hud.copyText(&clipped, value), 0, size));
    const wrapped = wrap(font, value, size, just_narrower, &rows);
    try std.testing.expectEqual(@as(usize, 3), wrapped.len);
    try std.testing.expectEqualStrings("a", wrapped[0]);
    try std.testing.expectEqualStrings("\xc3\xa9", wrapped[1]);
    try std.testing.expectEqualStrings("a", wrapped[2]);
}

test "dialogue sounds the next line, a reply and the end" {
    var s = script.Script{};
    defer s.deinit();
    try s.lines.appendSlice(std.heap.page_allocator, &.{ .{ .id = 1, .next = 2 }, .{ .id = 2, .dialog = 1, .next = 3 }, .{ .id = 3, .dialog = 1 } });
    try s.lines.items[1].choices.values.append(.{ .next = 3 });
    var rt = @import("script.zig").Runtime{};
    rt.open(1);
    _ = sounds.takeLatest();
    for ([_]sounds.Cue{ .next_line, .choose_reply, .end_conversation }) |expected| {
        answer(&rt, &s, 0);
        try std.testing.expectEqual(expected, sounds.takeLatest().?);
    }
    try std.testing.expect(!rt.active);
}
