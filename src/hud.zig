const map_names = @import("map_names.zig");
const text_format = @import("text_format.zig");
const prompts = @import("prompt_text.zig");
const std = @import("std");
const rl = @import("raylib");
const art = @import("hud_art.zig");
const calc = @import("calc.zig");
pub const CommandRow = @import("command_row.zig");
pub const init = art.init;
pub const deinit = art.deinit;
pub const panel = art.panel;
pub const panelBorder = art.panelBorder;
pub const smallBorder = art.smallBorder;
const v2 = rl.Vector2.init;
const col = rl.Color.init;
pub const bronze = art.bronze;
pub const gild = art.gild;
pub const withAlpha = art.withAlpha;
pub const copyText = text_format.copy;
pub const alignX = art.alignX;
pub const fadeToward = calc.fadeToward;

pub const ink = col(19, 21, 24, 247);
pub const ivory = col(242, 231, 208, 255);
pub const dim = col(194, 190, 179, 255);
pub const scrim = col(10, 13, 16, 154);
pub const better = col(142, 199, 232, 255);
pub const worse = col(240, 119, 91, 255);
const shadow = col(9, 12, 16, 197);

pub fn rect(x: f32, y: f32, w: f32, h: f32, c: rl.Color) void {
    rl.drawRectangleRec(.{ .x = x, .y = y, .width = w, .height = h }, c);
}
pub fn rule(x: f32, y: f32, end: f32, c: rl.Color) void {
    rect(x, y, end - x, 1, c);
}
pub fn label(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, spacing: f32, c: rl.Color) void {
    prompts.draw(font, s, v2(x, y), size, spacing, c, art.faded(shadow, calc.fromByte(c.a)));
}
pub fn width(font: rl.Font, s: [:0]const u8, size: f32, spacing: f32) f32 {
    return prompts.width(font, s, size, spacing);
}

pub fn glyphScale(font: rl.Font, text: []const u8, size: f32) ?f32 {
    if (font.texture.id == 0 or !calc.validText(text)) return null;
    return size / @as(f32, @floatFromInt(font.baseSize));
}

pub fn extendWidth(font: rl.Font, glyph: []const u8, scale: f32, advance: *f32) f32 {
    const codepoint = std.unicode.utf8Decode(glyph) catch unreachable;
    advance.* += art.glyphAdvance(font, codepoint);
    return @max(0, advance.*) * scale;
}

pub fn fitSize(font: rl.Font, s: [:0]const u8, size: f32, max_width: f32) f32 {
    return @min(size, size * max_width / @max(1, width(font, s, size, 0)));
}

pub fn wrapText(comptime capacity: usize, font: rl.Font, value: []const u8, size: f32, max_width: f32, out: [][]const u8) [][]const u8 {
    if (value.len == 0) return out[0..0];
    const scale = glyphScale(font, value, size);
    var pos: usize = 0;
    var count: usize = 0;
    var buf: [capacity + 1]u8 = undefined;
    while (pos < value.len and count < out.len) {
        var end = pos;
        var space = pos;
        var advance: f32 = 0;
        while (end < value.len and value[end] != '\n') {
            const next = end + calc.charLen(value[end]);
            if (next > value.len) break;
            const measured = if (scale) |factor|
                extendWidth(font, value[end..next], factor, &advance)
            else
                width(font, copyText(&buf, value[pos..next]), size, 0);
            if (measured > max_width and end > pos) {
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
            if (pos > end and pos < value.len and value[pos] == '\n') pos += 1;
        }
    }
    return out[0..count];
}

pub fn fitText(font: rl.Font, text: [:0]u8, max_width: f32, size: f32) [:0]const u8 {
    if (!prompts.has(text)) if (glyphScale(font, text, size)) |scale| {
        var it = std.unicode.Utf8View.initUnchecked(text).iterator();
        var advance: f32 = 0;
        var widest: f32 = 0;
        var fit: usize = 0;
        while (it.nextCodepoint()) |ch| {
            if (ch == '\n') {
                widest = @max(widest, advance);
                advance = 0;
            } else advance += art.glyphAdvance(font, ch);
            if (@max(widest, advance) * scale <= max_width) fit = it.i;
        }
        text[fit] = 0;
        return text[0..fit :0];
    };
    var end = text.len;
    while (end > 0 and width(font, text[0..end :0], size, 0) > max_width) {
        end = calc.charStart(text, end - 1);
        text[end] = 0;
    }
    return text[0..end :0];
}

pub const fit_suffix = "...";
pub const fit_room = fit_suffix.len + 1;
pub const FittedName = [map_names.name_capacity + fit_room]u8;

pub fn fitName(font: rl.Font, buf: []u8, name: []const u8, max_width: f32, size: f32) [:0]const u8 {
    const full = copyText(buf, name);
    if (width(font, full, size, 0) <= max_width) return full;
    const short = fitText(font, full, max_width - width(font, fit_suffix, size, 0), size);
    const end = short.len + fit_suffix.len;
    if (end >= buf.len) return short;
    @memcpy(buf[short.len..end], fit_suffix);
    buf[end] = 0;
    return buf[0..end :0];
}

pub fn right(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, spacing: f32, c: rl.Color) void {
    label(font, s, alignX(font, s, x, size, spacing, .right), y, size, spacing, c);
}
pub fn center(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, spacing: f32, c: rl.Color) void {
    label(font, s, alignX(font, s, x, size, spacing, .center), y, size, spacing, c);
}
pub fn outset(r: rl.Rectangle, by: f32) rl.Rectangle {
    return .{ .x = r.x - by, .y = r.y - by, .width = r.width + 2 * by, .height = r.height + 2 * by };
}
pub fn framed(r: rl.Rectangle, border: rl.Color, fill: rl.Color, thickness: f32) void {
    rl.drawRectangleRec(r, border);
    rl.drawRectangleRec(outset(r, -thickness), fill);
}
pub fn borderedPanel(r: rl.Rectangle, fill: rl.Color) void {
    panel(r, fill);
    panelBorder(r, fill.a);
}
pub const Dialog = struct {
    pub const inset = 28;

    pub fn frame(over: rl.Rectangle, size: rl.Vector2) rl.Rectangle {
        return .init(over.x + (over.width - size.x) / 2, over.y + (over.height - size.y) / 2, size.x, size.y);
    }

    pub fn choice(box: rl.Rectangle, y: f32, height: f32, comptime E: type, value: E) rl.Rectangle {
        const count = comptime calc.number(std.enums.values(E).len);
        const wide = (box.width - (count + 1) * inset) / count;
        return .init(box.x + inset + (wide + inset) * calc.number(@intFromEnum(value)), box.y + y, wide, height);
    }

    pub fn draw(over: rl.Rectangle, box: rl.Rectangle, shown: f32) void {
        rl.drawRectangleRec(over, rl.Color.black.fade(0.55 * shown));
        borderedPanel(box, art.faded(ink, shown));
    }
};
pub fn trackFraction(track: rl.Rectangle, x: f32) f32 {
    return calc.ramp(x, track.x, track.x + track.width);
}
pub fn pointedRow(pointer: rl.Vector2, count: usize, rows: anytype, comptime rowAt: fn (@TypeOf(rows), usize) rl.Rectangle) ?usize {
    for (0..count) |i| if (rl.checkCollisionPointRec(pointer, rowAt(rows, i))) return i;
    return null;
}

pub fn moveGlyph(pad: bool) [:0]const u8 {
    return if (pad) prompts.Icon.dpad.text() else prompts.Icon.arrows.text();
}

pub const View = struct {
    w: f32,
    h: f32,
    scale: f32,
    pub const reference_w: f32 = 1000;
    pub const reference_h: f32 = 720;
    pub const reference = v2(reference_w, reference_h);

    pub fn fromPixels(size: rl.Vector2) View {
        const scale = @min(@max(1, size.y) / reference_h, @max(1, size.x) / reference_w);
        return .{ .w = size.x / scale, .h = size.y / scale, .scale = scale };
    }
    pub fn screen() View {
        return fromPixels(@import("render_target.zig").windowPixels());
    }
    pub fn unscaled(size: rl.Vector2) View {
        return .{ .w = size.x, .h = size.y, .scale = 1 };
    }
    pub fn toView(view: View, pixels: rl.Vector2) rl.Vector2 {
        return v2(pixels.x / view.scale, pixels.y / view.scale);
    }
    pub fn toPixels(view: View, box: rl.Rectangle) rl.Rectangle {
        return .init(box.x * view.scale, box.y * view.scale, box.width * view.scale, box.height * view.scale);
    }
    pub fn beginScissor(view: View, box: rl.Rectangle) void {
        const r = view.toPixels(box);
        rl.beginScissorMode(@intFromFloat(r.x), @intFromFloat(r.y), @intFromFloat(r.width), @intFromFloat(r.height));
    }
    pub fn zoomed(view: View, k: f32) View {
        return .{ .w = view.w / k, .h = view.h / k, .scale = view.scale * k };
    }
    pub fn enter(view: View) View {
        rl.beginMode2D(.{ .target = v2(0, 0), .offset = v2(0, 0), .rotation = 0, .zoom = view.scale });
        return view;
    }
    pub fn begin() View {
        return screen().enter();
    }
};

pub fn drawNotice(font: rl.Font, text: [:0]const u8, row: f32, size: f32, spacing: f32, color: rl.Color) void {
    const view = View.begin();
    defer rl.endMode2D();
    center(font, text, view.w / 2, view.h * row, size, spacing, color);
}

pub const hud_margin = v2(30, 26);

pub const parchment = col(216, 205, 180, 255);
pub const blood = col(158, 36, 28, 255);
pub const blood_edge = col(204, 66, 52, 255);
pub const mana_tint = col(83, 144, 195, 255);
pub const poison = col(118, 166, 84, 255);
pub const endurance = col(112, 136, 58, 255);
pub const panel_fill = col(25, 22, 20, 225);
pub const button_fill = col(46, 44, 41, 255);

pub const dismiss_verb = "Dismiss";

pub const ui_fade: f32 = 0.15;

pub fn curtain(view: View, opacity: f32) void {
    const shade = calc.toByte(opacity);
    if (shade > 0) rect(0, 0, view.w, view.h, col(0, 0, 0, shade));
}

pub fn windowCurtain(opacity: f32) void {
    curtain(.unscaled(@import("render_target.zig").windowPixels()), opacity);
}

pub fn flashAmber(opacity: f32) rl.Color {
    return col(246, 179, 92, calc.toByte(opacity));
}
