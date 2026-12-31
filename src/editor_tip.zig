const std = @import("std");
const rl = @import("raylib");
const hud = @import("hud.zig");
const art = @import("hud_art.zig");
const ui = @import("editor_ui.zig");
const calc = @import("calc.zig");

const delay = 0.36;
const margin = 8;
const pad = 10;
const pitch = 23;
const size = ui.Size.body;
pub const max_rows: usize = @intFromFloat(@divFloor(hud.View.reference_h / ui.zoom - 2 * margin - 2 * pad, pitch));
const message_capacity = 2048;
pub const Message = std.BoundedArray(u8, message_capacity);
const Rows = [max_rows][]const u8;

pub const Hover = struct {
    pointer: ?rl.Vector2 = null,
    placement: ?u32 = null,
    box: rl.Rectangle = undefined,
    message: Message = .{},

    pub fn over(h: *const Hover, box: rl.Rectangle) bool {
        return rl.checkCollisionPointRec(h.pointer orelse return false, box);
    }

    pub fn offer(h: *Hover, box: rl.Rectangle, message: ?[]const u8) void {
        const value = message orelse return;
        if (!h.offerLines(box, value)) return;
        std.mem.replaceScalar(u8, h.message.slice(), '\n', ' ');
    }

    pub fn offerLines(h: *Hover, box: rl.Rectangle, message: []const u8) bool {
        if (message.len == 0 or !h.over(box)) return false;
        h.message = Message.fromSlice(message) catch return false;
        h.box = box;
        h.placement = null;
        return true;
    }

    pub fn atPointer(h: *Hover, id: u32, message: []const u8) void {
        const p = h.pointer orelse return;
        h.message = Message.fromSlice(message) catch return;
        h.box = .init(p.x, p.y, 1, 1);
        h.placement = id;
    }
};

pub const Tooltip = struct {
    target: Hover = .{},
    elapsed: f32 = 0,
    alpha: f32 = 0,

    fn advance(t: *Tooltip, hover: *const Hover, dt: f32) void {
        const same = hover.message.len != 0 and t.target.message.len != 0 and
            hover.placement == t.target.placement and (hover.placement != null or std.meta.eql(hover.box, t.target.box)) and
            std.mem.eql(u8, hover.message.constSlice(), t.target.message.constSlice());
        if (!same) t.elapsed = 0;
        if (hover.message.len != 0 and (same or t.alpha == 0)) {
            if (!same or t.elapsed == 0 or hover.placement != null) t.target = hover.*;
            t.elapsed += dt;
        }
        const step = dt / hud.ui_fade;
        t.alpha = calc.fadeToward(t.alpha, t.elapsed >= delay, step);
    }

    pub fn draw(t: *Tooltip, hover: *const Hover, view: hud.View, dt: f32) void {
        t.advance(hover, dt);
        if (t.alpha == 0) return;
        _ = view.enter();
        defer rl.endMode2D();
        var rows: Rows = undefined;
        const lines = wrap(t.target.message.constSlice(), &rows);
        var buf: [message_capacity + 1]u8 = undefined;
        var width: f32 = 0;
        for (lines) |line| width = @max(width, hud.width(art.data, hud.copyText(&buf, line), size, 0));
        const bounds = place(view, t.target.box, t.target.pointer.?, @ceil(width) + 2 * pad, pitch * @as(f32, @floatFromInt(lines.len)) + 2 * pad);
        rl.drawRectangleRec(bounds, art.faded(ui.forest, t.alpha));
        rl.drawRectangleLinesEx(bounds, 1, art.faded(ui.moss_ink, t.alpha));
        for (lines, 0..) |line, i| {
            ui.text(art.data, hud.copyText(&buf, line), bounds.x + pad, bounds.y + pad + pitch * @as(f32, @floatFromInt(i)), size, art.faded(ui.pen, t.alpha));
        }
    }
};

fn wrap(message: []const u8, rows: *Rows) []const []const u8 {
    const lines = hud.wrapText(message_capacity, art.data, message, size, 342, rows);
    if (lines.len == 0) return lines;
    const last = &lines[lines.len - 1];
    if (@intFromPtr(last.ptr) + last.len < @intFromPtr(message.ptr) + message.len) last.* = hud.fit_suffix;
    return lines;
}

fn place(view: hud.View, row: rl.Rectangle, pointer: rl.Vector2, w: f32, h: f32) rl.Rectangle {
    const x = std.math.clamp(pointer.x + 14, margin, view.w - w - margin);
    const y = ui.popupTop(row, h, 12, 8, view.h - margin);
    return .init(x, std.math.clamp(y, margin, view.h - h - margin), w, h);
}

test "foe tooltip follows the pointer on one placement and resets between identical neighbors" {
    var tip = Tooltip{};
    var h = Hover{ .pointer = .init(400, 120) };
    h.atPointer(1, "Pib\nIdle");
    tip.advance(&h, delay * 0.8);
    h.pointer = .init(405, 126);
    h.atPointer(1, "Pib\nIdle");
    tip.advance(&h, delay * 0.3);
    try std.testing.expect(tip.alpha > 0);
    try std.testing.expectEqual(h.pointer, tip.target.pointer);
    h.atPointer(2, "Pib\nIdle");
    tip.advance(&h, hud.ui_fade);
    try std.testing.expectEqual(@as(f32, 0), tip.alpha);
}

test "editor tooltip waits on one control, fades both ways and forgets hidden rows" {
    var tip = Tooltip{};
    var h = Hover{ .pointer = .init(20, 16) };
    const row = rl.Rectangle.init(10, 10, 100, 30);
    h.offer(row, "First");
    h.offer(.init(10, 50, 100, 30), "Miss");
    tip.advance(&h, delay - 0.01);
    try std.testing.expectEqual(@as(f32, 0), tip.alpha);
    tip.advance(&h, hud.ui_fade / 2);
    try std.testing.expect(tip.alpha > 0 and tip.alpha < 1);
    tip.advance(&h, hud.ui_fade);
    try std.testing.expectEqual(@as(f32, 1), tip.alpha);
    h.offer(row, "Replacement");
    tip.advance(&h, hud.ui_fade / 2);
    try std.testing.expect(tip.alpha > 0 and tip.alpha < 1);
    try std.testing.expectEqualStrings("First", tip.target.message.constSlice());
    tip.advance(&.{}, hud.ui_fade);
    try std.testing.expectEqual(@as(f32, 0), tip.alpha);
    tip.advance(&h, 0.01);
    try std.testing.expectEqualStrings("Replacement", tip.target.message.constSlice());
    try std.testing.expectEqual(@as(f32, 0), tip.alpha);
}

test "a tooltip with more rows than fit ends in dots and a full one keeps its last row" {
    var rows: Rows = undefined;
    const full = "row\n" ** (max_rows - 1) ++ "last";
    const kept = wrap(full, &rows);
    try std.testing.expectEqual(max_rows, kept.len);
    try std.testing.expectEqualStrings("last", kept[max_rows - 1]);
    const cut = wrap(full ++ "\nlost", &rows);
    try std.testing.expectEqual(max_rows, cut.len);
    try std.testing.expectEqualStrings(hud.fit_suffix, cut[max_rows - 1]);
    try std.testing.expectEqual(0, wrap("", &rows).len);
}

test "editor tooltip clears the source row and fits both editor scales at window edges" {
    for ([_]rl.Vector2{ @import("menu.zig").min_window, .init(1920, 1080) }) |pixels| {
        for ([_]hud.View{ ui.view(pixels), hud.View.fromPixels(pixels) }) |view| {
            for ([_]f32{ 0, view.w - 100 }) |x| for ([_]f32{ 0, view.h - 30 }) |y| {
                const row = rl.Rectangle.init(x, y, 100, 30);
                const box = place(view, row, .init(x + 98, y + 15), 365, 90);
                try std.testing.expect(box.x >= margin and box.x + box.width <= view.w - margin);
                try std.testing.expect(box.y >= margin and box.y + box.height <= view.h - margin);
                try std.testing.expect(!rl.checkCollisionRecs(row, box));
            };
        }
    }
}

test "editor tooltip owns temporary text and resets the delay between adjacent controls" {
    var tip = Tooltip{};
    var h = Hover{ .pointer = .init(5, 5) };
    var temporary = "Map\nname".*;
    h.offer(.init(0, 0, 50, 20), &temporary);
    @memset(&temporary, 'x');
    try std.testing.expectEqualStrings("Map name", h.message.constSlice());
    tip.advance(&h, delay * 0.8);
    h.pointer = .init(5, 25);
    h.offer(.init(0, 20, 50, 20), "Map name");
    tip.advance(&h, delay * 0.8);
    try std.testing.expectEqual(@as(f32, 0), tip.alpha);
    tip.advance(&h, delay * 0.3);
    try std.testing.expect(tip.alpha > 0);
}
