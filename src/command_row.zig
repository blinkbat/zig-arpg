const std = @import("std");
const rl = @import("raylib");
const controls = @import("controls.zig");
const hud = @import("hud.zig");
const art = @import("hud_art.zig");

const Row = @This();
const capacity = 24;
const Entry = struct { glyph: [:0]const u8 = "", text: [:0]const u8, opacity: f32 = 1 };
const max_gap = 21;
const min_gap = 12;
pad: bool,
size: f32 = 18,
entries: std.BoundedArray(Entry, capacity) = .{},
backing: bool = false,

fn push(row: *Row, entry: Entry) void {
    if (entry.opacity <= 0 or entry.text.len == 0) return;
    row.entries.append(entry) catch return;
}

pub fn reveal(row: *Row, text: [:0]const u8, opacity: f32) void {
    row.push(.{ .text = text, .opacity = opacity });
}

pub fn add(row: *Row, text: [:0]const u8) void {
    row.push(.{ .text = text });
}

pub fn action(row: *Row, glyph: [:0]const u8, text: [:0]const u8) void {
    row.push(.{ .glyph = glyph, .text = text });
}

test "a full row preserves higher priority commands" {
    var row = Row{ .pad = false };
    row.bind(controls.bindings.back, "Cancel");
    for (0..capacity) |_| row.add("More");
    try std.testing.expectEqual(capacity, row.entries.len);
    try std.testing.expectEqualStrings("Cancel", row.entries.constSlice()[0].text);
}

pub fn bind(row: *Row, comptime binding: controls.Binding, text: [:0]const u8) void {
    row.action(binding.hint(row.pad), text);
}

pub fn vertical(row: *Row, text: [:0]const u8) void {
    row.action(if (row.pad) controls.dpad_glyphs.vertical else controls.arrow_glyphs.vertical, text);
}

pub fn horizontal(row: *Row, text: [:0]const u8) void {
    row.action(if (row.pad) controls.dpad_glyphs.horizontal else controls.arrow_glyphs.horizontal, text);
}

test "command glyphs follow the active device and keep the same action" {
    for ([_]bool{ false, true }) |pad| {
        var row = Row{ .pad = pad };
        row.bind(controls.bindings.confirm, "Equip");
        row.reveal("Unavailable", 0);
        try std.testing.expectEqual(1, row.entries.len);
        const entry = row.entries.constSlice()[0];
        try std.testing.expectEqualStrings(controls.bindings.confirm.hint(pad), entry.glyph);
        try std.testing.expectEqualStrings("Equip", entry.text);
    }
}

pub fn single(bounds: rl.Rectangle, text: [:0]const u8, color: rl.Color) void {
    var row = Row{ .pad = false };
    row.add(text);
    row.draw(bounds, color);
}

pub fn draw(row: *const Row, bounds: rl.Rectangle, color: rl.Color) void {
    if (color.a == 0 or bounds.width <= 0) return;
    const entries = row.entries.constSlice();
    if (entries.len == 0) return;
    const size = row.size;
    const join = hud.width(art.data, controls.hint_gap, size, 0);
    var widths: [capacity]f32 = undefined;
    var glyphs: [capacity]f32 = undefined;
    var opacity: f32 = 0;
    var used: f32 = 0;
    var count: usize = 0;
    for (entries, 0..) |entry, i| {
        glyphs[i] = if (entry.glyph.len == 0) 0 else hud.width(art.data, entry.glyph, size, 0) + join;
        widths[i] = glyphs[i] + hud.width(art.data, entry.text, size, 0);
        const total = used + widths[i];
        if (i > 0 and total + min_gap * @as(f32, @floatFromInt(i)) > bounds.width) break;
        opacity = @max(opacity, entry.opacity);
        used = total;
        count += 1;
    }
    const spaces: f32 = @floatFromInt(count - 1);
    const gap = @min(max_gap, (bounds.width - used) / @max(1, spaces));
    used += spaces * gap;
    const scale = @min(1, bounds.width / @max(1, used));
    var x = @round(bounds.x + (bounds.width - used * scale) / 2);
    const y = @round(bounds.y + (bounds.height - size * scale) / 2);
    if (row.backing) hud.rect(x - 8, y - 4, used * scale + 16, size * scale + 8, art.faded(hud.ink, opacity * 0.83));
    for (entries[0..count], 0..) |entry, i| {
        const ink = art.faded(color, entry.opacity);
        if (glyphs[i] > 0) hud.label(art.data, entry.glyph, x, y, size * scale, 0, ink);
        hud.label(art.data, entry.text, x + glyphs[i] * scale, y, size * scale, 0, ink);
        x += widths[i] + gap;
    }
}
