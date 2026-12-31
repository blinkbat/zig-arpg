const std = @import("std");
const rl = @import("raylib");
const art = @import("hud_art.zig");
const hud = @import("hud.zig");
const ui = @import("editor_ui.zig");
const calc = @import("calc.zig");
const controls = @import("controls.zig");
const dialogue = @import("dialog_view.zig");
const map_names = @import("map_names.zig");
const TextKeys = @import("editor_input.zig").TextKeys;

pub const Rules = enum {
    line,
    prose,
    identifier,
    filename,

    fn admit(rules: Rules, point: u21) ?u21 {
        switch (rules) {
            .line, .prose => {
                if (point == '\n' and rules == .prose) return point;
                if (point == '\n' or point == '\t') return ' ';
                return if (map_names.printable(point)) point else null;
            },
            .identifier, .filename => {
                const byte = std.math.cast(u8, point) orelse return null;
                if (!map_names.validMapNameByte(byte)) return null;
                return if (rules == .filename) std.ascii.toLower(byte) else byte;
            },
        }
    }
};

const undo_depth = 24;
const multi_click_seconds = 0.35;
const multi_click_reach = 4;
const text_top = 8;
const line_gap = 5;

pub fn linePitch(size: f32) f32 {
    return size + line_gap;
}

pub fn rowsHeight(size: f32, rows: usize) f32 {
    return linePitch(size) * @as(f32, @floatFromInt(rows)) + text_top * 2;
}

pub fn rowsIn(box: rl.Rectangle, size: f32) usize {
    return @intFromFloat(@max(1, @floor((box.height - text_top * 2 + 0.5) / linePitch(size))));
}

pub fn inner(box: rl.Rectangle) rl.Rectangle {
    return .init(box.x + ui.field_inset, box.y + text_top, box.width - 2 * ui.field_inset - ui.list_bar.width, box.height - 2 * text_top);
}

pub fn proseRows(value: []const u8, size: f32, width: f32) usize {
    var out: dialogue.WrappedRows = undefined;
    const rows = dialogue.wrap(art.data, value, size, width, &out).len;
    return rows + @intFromBool(value.len == 0 or value[value.len - 1] == '\n');
}

const Class = enum { space, word, mark };

fn classOf(byte: u8) Class {
    if (byte == ' ' or byte == '\n') return .space;
    return if (std.ascii.isAlphanumeric(byte) or byte == '_' or byte == '\'' or byte >= 0x80) .word else .mark;
}

pub fn TextEdit(comptime capacity: usize) type {
    return struct {
        const Self = @This();
        const Bytes = std.BoundedArray(u8, capacity);
        const State = struct { bytes: Bytes = .{}, cursor: usize = 0, anchor: usize = 0, row_end: bool = false };
        const States = std.BoundedArray(State, undo_depth);
        const Run = enum { typing, erasing };
        const Buffer = [capacity + 1]u8;
        const Rows = [capacity + 2][]const u8;
        pub const Span = struct { from: usize, to: usize };

        now: State = .{},
        rules: Rules,
        limit: usize = capacity,
        past: States = .{},
        future: States = .{},
        run: ?Run = null,
        goal: ?f32 = null,
        box: rl.Rectangle = .init(0, 0, 0, 0),
        size: f32 = ui.Size.body,
        visible: usize = 1,
        shift_x: f32 = 0,
        scroll: ui.ListFocus = .{},
        follow: bool = true,
        dragging: bool = false,
        focused: bool = true,
        clicks: u8 = 0,
        clicked_at: f64 = 0,
        click_spot: rl.Vector2 = .init(0, 0),
        drag_spot: rl.Vector2 = .init(0, 0),

        fn measure(bytes: []const u8, size: f32) f32 {
            var buf: Buffer = undefined;
            return hud.width(art.data, hud.copyText(&buf, bytes), size, 0);
        }

        pub fn init(initial: []const u8, rules: Rules, limit: usize) Self {
            return .{
                .now = .{ .bytes = Bytes.fromSlice(initial) catch unreachable, .cursor = initial.len, .anchor = initial.len },
                .rules = rules,
                .limit = limit,
            };
        }

        pub fn value(e: *const Self) []const u8 {
            return e.now.bytes.constSlice();
        }

        pub fn selection(e: *const Self) Span {
            return .{ .from = @min(e.now.cursor, e.now.anchor), .to = @max(e.now.cursor, e.now.anchor) };
        }

        pub fn selected(e: *const Self) []const u8 {
            const span = e.selection();
            return e.value()[span.from..span.to];
        }

        pub fn selectAll(e: *Self) void {
            e.now.anchor = 0;
            e.now.cursor = e.value().len;
            e.now.row_end = false;
            e.settle();
        }

        pub fn full(e: *const Self) bool {
            return e.value().len == e.limit;
        }

        fn settle(e: *Self) void {
            e.run = null;
            e.goal = null;
            e.follow = true;
        }

        fn before(e: *const Self, at: usize) usize {
            return calc.charStart(&e.now.bytes.buffer, at -| 1);
        }

        fn after(e: *const Self, at: usize) usize {
            const text = e.value();
            return if (at >= text.len) text.len else @min(text.len, at + calc.charLen(text[at]));
        }

        fn wordBefore(e: *const Self, from: usize) usize {
            const text = e.value();
            var at = from;
            while (at > 0 and classOf(text[at - 1]) == .space) at -= 1;
            if (at == 0) return 0;
            const class = classOf(text[at - 1]);
            while (at > 0 and classOf(text[at - 1]) == class) at -= 1;
            return at;
        }

        fn wordAfter(e: *const Self, from: usize) usize {
            const text = e.value();
            var at = from;
            if (at < text.len and classOf(text[at]) != .space) at = e.classEnd(at);
            while (at < text.len and classOf(text[at]) == .space) at += 1;
            return at;
        }

        fn classEnd(e: *const Self, from: usize) usize {
            const text = e.value();
            var at = from;
            while (at < text.len and classOf(text[at]) == classOf(text[from])) at += 1;
            return at;
        }

        fn wordAt(e: *const Self, at: usize) Span {
            const text = e.value();
            if (text.len == 0) return .{ .from = 0, .to = 0 };
            const inside = if (at == text.len or (at > 0 and classOf(text[at]) == .space)) at -| 1 else at;
            var from = inside;
            while (from > 0 and classOf(text[from - 1]) == classOf(text[inside])) from -= 1;
            return .{ .from = from, .to = e.classEnd(inside) };
        }

        fn paragraphAt(e: *const Self, at: usize) Span {
            const text = e.value();
            return .{
                .from = if (std.mem.lastIndexOfScalar(u8, text[0..at], '\n')) |i| i + 1 else 0,
                .to = std.mem.indexOfScalarPos(u8, text, at, '\n') orelse text.len,
            };
        }

        fn remember(e: *Self, run: ?Run) void {
            e.future.len = 0;
            if (run != null and run == e.run) return;
            if (e.past.len == undo_depth) _ = e.past.orderedRemove(0);
            e.past.appendAssumeCapacity(e.now);
        }

        fn replace(e: *Self, span: Span, new: []const u8, run: ?Run) void {
            if (span.from == span.to and new.len == 0) return;
            e.remember(run);
            e.now.bytes.replaceRange(span.from, span.to - span.from, new) catch unreachable;
            e.now.cursor = span.from + new.len;
            e.now.row_end = false;
            e.now.anchor = e.now.cursor;
            e.settle();
            e.run = run;
        }

        pub fn insert(e: *Self, text: []const u8, typed: bool) void {
            const span = e.selection();
            const room = e.limit -| (e.value().len - (span.to - span.from));
            var fitted = Bytes{};
            const utf8 = std.unicode.Utf8View.init(if (e.rules == .prose) text else std.mem.trimRight(u8, text, "\r\n")) catch return;
            var points = utf8.iterator();
            while (points.nextCodepoint()) |raw| {
                const char = e.rules.admit(raw) orelse continue;
                var bytes: [4]u8 = undefined;
                const length = std.unicode.utf8Encode(char, &bytes) catch continue;
                if (fitted.len + length > room) break;
                fitted.appendSliceAssumeCapacity(bytes[0..length]);
            }
            if (fitted.len == 0) return;
            if (span.from != span.to) e.run = null;
            e.replace(span, fitted.constSlice(), if (typed) .typing else null);
            if (classOf(fitted.buffer[fitted.len - 1]) == .space) e.run = null;
        }

        fn erase(e: *Self, to: usize) void {
            const chosen = e.selection();
            if (chosen.from != chosen.to) return e.replace(chosen, "", null);
            e.replace(.{ .from = @min(to, e.now.cursor), .to = @max(to, e.now.cursor) }, "", .erasing);
        }

        fn step(e: *Self, from: *States, to: *States) void {
            const state = from.pop() orelse return;
            to.appendAssumeCapacity(e.now);
            e.now = state;
            e.settle();
        }

        fn moveTo(e: *Self, at: usize, extend: bool) void {
            e.now.cursor = at;
            e.now.row_end = false;
            if (!extend) e.now.anchor = at;
            e.settle();
        }

        pub fn press(e: *Self, keys: TextKeys) void {
            if (keys.all) e.selectAll();
            if (keys.undo) e.step(&e.past, &e.future);
            if (keys.redo) e.step(&e.future, &e.past);
            if ((keys.copy or keys.cut) and e.selected().len != 0) {
                var buf: Buffer = undefined;
                rl.setClipboardText(hud.copyText(&buf, e.selected()));
                if (keys.cut) e.erase(e.now.cursor);
            }
            if (keys.paste) |text| e.insert(text, false);
            const at = e.now.cursor;
            const span = e.selection();
            const chosen = span.from != span.to;
            if (keys.left) e.moveTo(if (chosen and !keys.shift) span.from else if (keys.ctrl) e.wordBefore(at) else e.before(at), keys.shift);
            if (keys.right) e.moveTo(if (chosen and !keys.shift) span.to else if (keys.ctrl) e.wordAfter(at) else e.after(at), keys.shift);
            if (keys.up) e.moveRow(-1, keys.shift);
            if (keys.down) e.moveRow(1, keys.shift);
            if (keys.home) e.moveTo(if (keys.ctrl) 0 else e.rowEdge(.start), keys.shift);
            if (keys.end) {
                e.moveTo(if (keys.ctrl) e.value().len else e.rowEdge(.end), keys.shift);
                e.now.row_end = !keys.ctrl;
            }
            if (keys.backspace) e.erase(if (keys.ctrl) e.wordBefore(e.now.cursor) else e.before(e.now.cursor));
            if (keys.delete) e.erase(if (keys.ctrl) e.wordAfter(e.now.cursor) else e.after(e.now.cursor));
            if (keys.typed.len > 0) e.insert(keys.typed, true);
        }

        fn textWidth(e: *const Self) f32 {
            return if (e.rules == .prose) inner(e.box).width else e.box.width - 2 * ui.field_inset;
        }

        fn wrapped(e: *const Self, out: *Rows) [][]const u8 {
            const text = e.value();
            if (e.rules != .prose or text.len == 0) {
                out[0] = text;
                return out[0..1];
            }
            const lines = hud.wrapText(capacity, art.data, text, e.size, e.textWidth(), out[0 .. capacity + 1]);
            if (text[text.len - 1] != '\n') return lines;
            out[lines.len] = text[text.len..];
            return out[0 .. lines.len + 1];
        }

        pub fn rowCount(e: *const Self) usize {
            var out: Rows = undefined;
            return e.wrapped(&out).len;
        }

        fn startOf(e: *const Self, row: []const u8) usize {
            return @intFromPtr(row.ptr) - @intFromPtr(e.value().ptr);
        }

        fn rowOf(e: *const Self, rows: []const []const u8, at: usize) usize {
            var index: usize = 0;
            for (rows, 0..) |row, i| {
                if (e.startOf(row) > at) break;
                index = i;
                if (e.now.row_end and e.startOf(row) + row.len == at) break;
            }
            return index;
        }

        fn caretX(e: *const Self, row: []const u8) f32 {
            return measure(row[0..@min(row.len, e.now.cursor - e.startOf(row))], e.size);
        }

        fn rowEdge(e: *const Self, edge: enum { start, end }) usize {
            var out: Rows = undefined;
            const rows = e.wrapped(&out);
            const row = rows[e.rowOf(rows, e.now.cursor)];
            return e.startOf(row) + (if (edge == .end) row.len else 0);
        }

        fn moveRow(e: *Self, by: i2, extend: bool) void {
            var out: Rows = undefined;
            const rows = e.wrapped(&out);
            const index = e.rowOf(rows, e.now.cursor);
            if (by < 0 and index == 0) return e.moveTo(0, extend);
            if (by > 0 and index + 1 == rows.len) return e.moveTo(e.value().len, extend);
            const goal = e.goal orelse e.caretX(rows[index]);
            const row = rows[if (by < 0) index - 1 else index + 1];
            e.moveIn(row, goal, extend);
            e.goal = goal;
        }

        fn moveIn(e: *Self, row: []const u8, x: f32, extend: bool) void {
            const offset = e.offsetIn(row, x);
            e.moveTo(e.startOf(row) + offset, extend);
            e.now.row_end = offset == row.len;
        }

        fn offsetIn(e: *const Self, row: []const u8, x: f32) usize {
            const scale = hud.glyphScale(art.data, row, e.size);
            var advance: f32 = 0;
            var at: usize = 0;
            var left: f32 = 0;
            while (at < row.len) {
                const next = @min(row.len, at + calc.charLen(row[at]));
                const right = if (scale) |factor|
                    hud.extendWidth(art.data, row[at..next], factor, &advance)
                else
                    measure(row[0..next], e.size);
                if (x < (left + right) / 2) return at;
                at = next;
                left = right;
            }
            return at;
        }

        pub fn place(e: *Self, box: rl.Rectangle, size: f32, visible: usize) void {
            e.box = box;
            e.size = size;
            e.visible = visible;
            var out: Rows = undefined;
            const rows = e.wrapped(&out);
            const index = e.rowOf(rows, e.now.cursor);
            if (e.follow) {
                e.scroll.reveal(index, visible);
                if (e.rules != .prose) {
                    const room = @max(0, e.textWidth());
                    const x = e.caretX(rows[index]);
                    e.shift_x = std.math.clamp(e.shift_x, @max(0, x - room), x);
                    e.shift_x = @min(e.shift_x, @max(0, measure(e.value(), size) - room));
                }
            }
            e.follow = false;
            e.scroll.first = e.scroll.firstShown(rows.len, visible);
        }

        fn origin(e: *const Self) rl.Vector2 {
            return .init(e.box.x + ui.field_inset - e.shift_x, if (e.rules == .prose) e.box.y + text_top else ui.middleY(e.box, e.size));
        }

        fn bar(e: *const Self) rl.Rectangle {
            return hud.outset(e.box, -5);
        }

        pub fn held(e: *const Self) bool {
            return e.dragging or e.scroll.drag.grab != null;
        }

        pub fn overflows(e: *const Self) bool {
            return e.rowCount() > e.visible;
        }

        pub fn wheel(e: *Self, amount: f32) void {
            _ = e.scroll.navigate(.{ .wheel = amount }, e.rowCount(), e.visible);
        }

        fn textPoint(e: *const Self, pointer: rl.Vector2) rl.Vector2 {
            const local = pointer.subtract(e.origin());
            return .init(local.x, @floor(local.y / linePitch(e.size)) + @as(f32, @floatFromInt(e.scroll.first)));
        }

        fn moveUnder(e: *Self, spot: rl.Vector2, extend: bool) void {
            e.drag_spot = spot;
            var out: Rows = undefined;
            const rows = e.wrapped(&out);
            const index: usize = if (e.rules != .prose) 0 else @intFromFloat(std.math.clamp(spot.y, 0, @as(f32, @floatFromInt(rows.len - 1))));
            e.moveIn(rows[index], spot.x, extend);
        }

        // Returns whether the press belongs to this field.
        pub fn point(e: *Self, pointer: rl.Vector2, menu: controls.MenuInput, extend: bool, seconds: f64) bool {
            if (e.scroll.updateBar(pointer, menu, e.bar(), e.bar(), e.rowCount(), e.visible)) return true;
            if (menu.mouse_pressed) {
                e.dragging = menu.clicked(pointer, e.box);
                if (!e.dragging) return false;
                const near = rl.Vector2.distance(pointer, e.click_spot) < multi_click_reach;
                e.clicks = if (near and seconds - e.clicked_at < multi_click_seconds) e.clicks % 3 + 1 else 1;
                e.clicked_at = seconds;
                e.click_spot = pointer;
                e.moveUnder(e.textPoint(pointer), extend);
                if (e.clicks != 1) {
                    const at = e.now.cursor;
                    const span = if (e.clicks == 2) e.wordAt(at) else e.paragraphAt(at);
                    e.now.anchor = span.from;
                    e.now.cursor = span.to;
                    e.now.row_end = false;
                }
                return true;
            }
            if (e.dragging and e.clicks == 1 and (menu.mouse_down or menu.mouse_released)) {
                const spot = e.textPoint(pointer);
                if (!std.meta.eql(spot, e.drag_spot)) e.moveUnder(spot, true);
            }
            if (!menu.mouse_down) e.dragging = false;
            return e.dragging;
        }

        // The caller clips to the field.
        pub fn draw(e: *const Self) void {
            var out: Rows = undefined;
            const rows = e.wrapped(&out);
            const span = e.selection();
            const active = e.rowOf(rows, e.now.cursor);
            const from = e.origin();
            const first = e.scroll.first;
            for (rows[first..][0..@min(e.visible, rows.len - first)], first..) |row, i| {
                const y = from.y + linePitch(e.size) * @as(f32, @floatFromInt(i - first));
                const start = e.startOf(row);
                const ends = i + 1 == rows.len;
                const left = std.math.clamp(span.from, start, start + row.len) - start;
                const right = std.math.clamp(span.to, start, start + row.len) - start;
                const wraps = !ends and span.from <= start + row.len and span.to > start + row.len;
                if (e.focused and (right > left or (wraps and span.from != span.to))) {
                    const x = measure(row[0..left], e.size);
                    const tail: f32 = if (wraps) e.size / 4 else 0;
                    hud.rect(from.x + x, y - 1, measure(row[0..right], e.size) - x + tail, e.size + 3, ui.selection);
                }
                var buf: Buffer = undefined;
                ui.text(art.data, hud.copyText(&buf, row), from.x, y, e.size, ui.pen);
                if (e.focused and i == active) ui.caret(from.x + e.caretX(row) - 1, y, e.size + 2);
            }
            e.scroll.drawBar(e.bar(), e.bar(), rows.len, e.visible);
        }
    };
}

const Sample = TextEdit(64);

fn keyed(text: []const u8) TextKeys {
    return .{ .typed = text };
}

test "typing replaces the selection and undo returns whole words" {
    var e = Sample.init("old road", .line, 64);
    e.press(.{ .left = true, .ctrl = true, .shift = true });
    try std.testing.expectEqualStrings("road", e.selected());
    for ([_][]const u8{ "b", "r", "i", "d", "g", "e" }) |key| e.press(keyed(key));
    try std.testing.expectEqualStrings("old bridge", e.value());
    e.press(keyed(" "));
    e.press(keyed("x"));
    e.press(.{ .undo = true });
    try std.testing.expectEqualStrings("old bridge ", e.value());
    e.press(.{ .undo = true });
    try std.testing.expectEqualStrings("old road", e.value());
    try std.testing.expectEqualStrings("road", e.selected());
    e.press(.{ .redo = true });
    try std.testing.expectEqualStrings("old bridge ", e.value());
    e.press(keyed("y"));
    e.press(.{ .redo = true });
    try std.testing.expectEqualStrings("old bridge y", e.value());
}

test "caret movement and erasing keep whole characters and words" {
    var e = Sample.init("Côte d'été, nord", .line, 64);
    e.press(.{ .backspace = true, .ctrl = true });
    try std.testing.expectEqualStrings("Côte d'été, ", e.value());
    e.press(.{ .left = true, .ctrl = true });
    e.press(.{ .left = true });
    e.press(.{ .backspace = true });
    try std.testing.expectEqualStrings("Côte d'éé, ", e.value());
    e.press(.{ .home = true });
    e.press(.{ .right = true });
    e.press(.{ .delete = true });
    try std.testing.expectEqualStrings("Cte d'éé, ", e.value());
    e.press(.{ .delete = true, .ctrl = true });
    try std.testing.expectEqualStrings("Cd'éé, ", e.value());
    e.press(.{ .end = true, .shift = true });
    e.press(.{ .left = true });
    try std.testing.expectEqual(1, e.now.cursor);
    e.press(.{ .copy = true, .cut = true });
    try std.testing.expectEqualStrings("Cd'éé, ", e.value());
}

test "pasted text follows the field's rules and limit" {
    var e = Sample.init("original", .prose, 64);
    e.selectAll();
    e.insert("bad\xff", false);
    e.insert("\x01", false);
    try std.testing.expectEqualStrings("original", e.selected());
    e.insert("Café\r\nMire", false);
    try std.testing.expectEqualStrings("Café\nMire", e.value());
    e = Sample.init("", .line, 64);
    e.insert("one\r\ntwo\n", false);
    try std.testing.expectEqualStrings("one two", e.value());
    e = Sample.init("map", .filename, 64);
    e.insert("_É Two-3", false);
    try std.testing.expectEqualStrings("map_two-3", e.value());
    e = Sample.init("aaa", .line, 4);
    e.insert("éx", false);
    try std.testing.expectEqualStrings("aaa", e.value());
    e.press(keyed("xy"));
    try std.testing.expectEqualStrings("aaax", e.value());
    try std.testing.expect(e.full());
}

test "an arrow pressed with an edit moves from the edited text's own selection" {
    for ([_]TextKeys{ .{ .paste = "x", .right = true }, .{ .paste = "x", .left = true }, .{ .undo = true, .right = true } }) |keys| {
        var e = Sample.init("ab", .line, 64);
        e.insert("cdef", false);
        e.selectAll();
        e.press(keys);
        try std.testing.expect(e.now.cursor <= e.value().len and e.now.anchor <= e.value().len);
        e.press(keyed("!"));
        try std.testing.expect(std.mem.indexOfScalar(u8, e.value(), '!') != null);
    }
}

test "a long run of edits keeps the newest undo steps" {
    var e = Sample.init("", .line, 64);
    for (0..undo_depth * 2) |_| e.insert("a", false);
    for (0..undo_depth * 2) |_| e.press(.{ .undo = true });
    try std.testing.expectEqual(undo_depth, e.value().len);
}

test "up and down keep their column and home and end stay on the row" {
    var glyphs = [_]rl.GlyphInfo{ glyph('a', 10), glyph('b', 10), glyph('i', 4) };
    var rects: [glyphs.len]rl.Rectangle = @splat(.init(0, 0, 8, 0));
    const before = art.data;
    defer art.data = before;
    art.data = .{
        .baseSize = 20,
        .glyphCount = glyphs.len,
        .glyphPadding = 0,
        .texture = .{ .id = 1, .width = 1, .height = 1, .mipmaps = 1, .format = .uncompressed_r8g8b8a8 },
        .recs = &rects,
        .glyphs = &glyphs,
    };
    var e = Sample.init("aaaa\nii\nbbbb", .prose, 64);
    e.place(.init(0, 0, 300, 200), 20, 8);
    e.press(.{ .up = true });
    try std.testing.expectEqual("aaaa\nii".len, e.now.cursor);
    e.press(.{ .up = true });
    try std.testing.expectEqual("aaaa".len, e.now.cursor);
    e.press(.{ .home = true });
    try std.testing.expectEqual(0, e.now.cursor);
    e.press(.{ .down = true, .shift = true });
    e.press(.{ .end = true, .shift = true });
    try std.testing.expectEqualStrings("aaaa\nii", e.selected());

    const row = e.box.y + text_top + linePitch(20) * 2 + 5;
    const left = e.box.x + ui.field_inset;
    const down = controls.MenuInput{ .mouse_pressed = true, .mouse_down = true };
    try std.testing.expect(e.point(.init(left + 21, row), down, false, 1));
    try std.testing.expectEqual("aaaa\nii\nbb".len, e.now.cursor);
    _ = e.point(.init(left + 5, row - linePitch(20) * 2), .{ .mouse_down = true }, false, 1.1);
    try std.testing.expectEqualStrings("aaa\nii\nbb", e.selected());
    _ = e.point(.init(left + 21, row), .{ .mouse_down = true }, false, 1.15);
    try std.testing.expectEqualStrings("", e.selected());
    _ = e.point(.init(left, row), .{ .mouse_released = true }, false, 1.2);
    try std.testing.expectEqualStrings("bb", e.selected());
    _ = e.point(.init(left + 21, row), down, false, 5);
    _ = e.point(.init(left + 21, row), down, false, 5.1);
    try std.testing.expectEqualStrings("bbbb", e.selected());
    try std.testing.expect(!e.point(.init(500, 500), down, false, 9));
    try std.testing.expectEqualStrings("bbbb", e.selected());

    var wrapped = Sample.init("a" ** 8, .prose, 64);
    wrapped.place(.init(0, 0, 41 + 2 * ui.field_inset + ui.list_bar.width, 100), 20, 2);
    try std.testing.expectEqual(2, wrapped.rowCount());
    wrapped.press(.{ .up = true });
    try std.testing.expectEqual(4, wrapped.now.cursor);
    wrapped.press(.{ .up = true });
    try std.testing.expectEqual(0, wrapped.now.cursor);
    wrapped.press(.{ .end = true });
    wrapped.press(.{ .home = true, .shift = true });
    try std.testing.expectEqualStrings("aaaa", wrapped.selected());
    try std.testing.expect(wrapped.point(.init(left + 39, text_top + 5), down, false, 10));
    wrapped.press(.{ .home = true });
    try std.testing.expectEqual(0, wrapped.now.cursor);
    try std.testing.expect(wrapped.point(.init(left + 1, text_top + linePitch(20) + 5), down, false, 11));
    wrapped.press(.{ .end = true });
    try std.testing.expectEqual(8, wrapped.now.cursor);

    var wide = Sample.init("a" ** 40, .line, 64);
    wide.place(.init(0, 0, 120, 30), 20, 1);
    const end = wide.shift_x;
    const mixed = "ai\xc3\xa9b" ** 10;
    for (0..301) |pixel| {
        const x: f32 = @floatFromInt(pixel);
        var offset: usize = 0;
        while (offset < mixed.len) {
            const next = offset + calc.charLen(mixed[offset]);
            const midpoint = (Sample.measure(mixed[0..offset], 20) + Sample.measure(mixed[0..next], 20)) / 2;
            if (x < midpoint) break;
            offset = next;
        }
        try std.testing.expectEqual(offset, wide.offsetIn(mixed, x));
    }
    try std.testing.expectApproxEqAbs(400 - wide.textWidth(), end, 0.01);
    for (0..3) |_| wide.press(.{ .left = true });
    wide.place(wide.box, 20, 1);
    try std.testing.expectEqual(end, wide.shift_x);
    wide.press(.{ .home = true });
    wide.place(wide.box, 20, 1);
    try std.testing.expectEqual(0, wide.shift_x);
    try std.testing.expect(wide.point(.init(left, 15), down, false, 15));
    const beyond = rl.Vector2.init(left + wide.textWidth() + 20, 15);
    for (0..2) |_| {
        const selected = wide.selected().len;
        _ = wide.point(beyond, .{ .mouse_down = true }, false, 15.1);
        try std.testing.expect(wide.selected().len > selected);
        wide.place(wide.box, 20, 1);
    }
}

fn glyph(value: i32, advance: i32) rl.GlyphInfo {
    return .{ .value = value, .offsetX = 0, .offsetY = 0, .advanceX = advance, .image = undefined };
}
