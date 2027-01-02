const std = @import("std");
const rl = @import("raylib");
const ui = @import("editor_ui.zig");
const Hover = @import("editor_tip.zig").Hover;
const hud = @import("hud.zig");
const control = @import("controls.zig");
const editor_input = @import("editor_input.zig");
const script_text = @import("editor_script_text.zig");
const text_edit = @import("text_edit.zig");
const dialogue = @import("dialog_view.zig");
const art = @import("hud_art.zig");
const Editor = @import("editor.zig").Editor;
const R = rl.Rectangle.init;
const Size = ui.Size;

pub const frame_margin = 26;
const frame_gap = 12;
const bar_bottom = ui.bar_height * ui.zoom;
pub const max_width = 1280;
pub const inset = 22;
pub const row_height = 34;
pub const gutter = 8;
pub const row_gap = 6;
pub const row_step = row_height + row_gap;
pub const wheel_scroll = row_step * 2;
pub const scroll_bar = ui.Scrollbar{ .width = 10, .min_thumb = 24, .track_color = ui.soft_fill, .thumb_color = ui.moss_ink };
pub const remove_width = 38;
pub const remove_reserve = remove_width + gutter;
pub const modal_inset = 22;
pub const move_width = 36;
pub const field_label_width = 150;
const max_fields = 16;

pub const Layout = struct {
    bounds: rl.Rectangle,
    left: rl.Rectangle,
    right: rl.Rectangle,
    sidebar: rl.Rectangle,

    pub fn init(view: hud.View) Layout {
        const width = @min(max_width, view.w - frame_margin * 2);
        const top = bar_bottom + frame_gap;
        const panel = R((view.w - width) / 2, top, width, view.h - top - frame_gap);
        const left = R(panel.x + inset, panel.y + 112, @min(250, panel.width * 0.27), panel.height - 170);
        return .{
            .bounds = panel,
            .left = left,
            .right = R(left.x + left.width + 26, left.y, panel.x + panel.width - inset - (left.x + left.width + 26), left.height),
            .sidebar = R(left.x, left.y + 46, left.width, left.height - 46),
        };
    }

    pub fn modal(l: Layout, width: f32, height: f32) rl.Rectangle {
        return R(l.bounds.x + (l.bounds.width - width) / 2, l.bounds.y + (l.bounds.height - height) / 2, width, height);
    }
};

pub fn cover(l: Layout, p: anytype, covered: bool) bool {
    const click = p.click;
    p.click = click and !covered;
    p.blocked = covered;
    frame(l, p);
    return click;
}

pub fn uncover(p: anytype, covered: bool, click: bool) void {
    p.click = click and covered;
    p.blocked = false;
}

fn frame(l: Layout, p: anytype) void {
    if (p.font == null) return;
    hud.rect(0, bar_bottom, p.view.w, p.view.h - bar_bottom, hud.scrim);
    ui.surfacePanel(l.bounds);
    rl.drawRectangleRec(R(l.bounds.x + 8, l.bounds.y + 8, l.bounds.width - 16, 93), ui.forest);
    rl.drawRectangleRec(R(l.left.x + l.left.width + 12, l.left.y, 1, l.left.height), ui.rule);
    const row = commandRow(l);
    rl.drawRectangleRec(R(row.x, row.y - 5, row.width, 1), ui.rule);
}

pub fn commandRow(l: Layout) rl.Rectangle {
    return R(l.bounds.x + inset, l.bounds.y + l.bounds.height - 43, l.bounds.width - inset * 2, 28);
}

pub fn cell(row: rl.Rectangle, n: usize, i: usize) rl.Rectangle {
    return ui.cell(row, gutter, n, i);
}

pub fn modalRow(panel: rl.Rectangle, y: f32, height: f32) rl.Rectangle {
    return R(panel.x + modal_inset, panel.y + y, panel.width - 2 * modal_inset, height);
}

// `Command` supplies `tip()` and `fieldKind()`, plus `dismiss` and `apply_text` for the text editor.
pub fn Pass(comptime Command: type) type {
    return struct {
        const Self = @This();

        view: hud.View,
        menu: ?control.MenuInput = null,
        wheel: f32 = 0,
        tips: ?*Hover = null,
        pointer: rl.Vector2,
        click: bool = false,
        nav: ?ui.Navigation = null,
        blocked: bool = false,
        pad: bool = false,
        editor: ?*const Editor = null,
        font: ?rl.Font = null,
        command: ?Command = null,
        clip_box: ?rl.Rectangle = null,
        typing: ?Typing = null,
        typing_box: ?rl.Rectangle = null,
        measuring: bool = false,
        captured: bool = false,
        fields: std.BoundedArray(Command, max_fields) = .{},
        seek: ?Command = null,
        anchor: ?rl.Rectangle = null,

        pub const Typing = struct { edit: *script_text.Edit, at: Command };

        fn locate(p: *Self, box: rl.Rectangle, command: Command) bool {
            if (p.measuring and command.fieldKind() == .edit) p.fields.append(command) catch {};
            if (p.seek) |seek| if (std.meta.eql(seek, command)) {
                p.anchor = box;
            };
            const typing = p.typing orelse return false;
            if (!std.meta.eql(typing.at, command)) return false;
            p.typing_box = box;
            return true;
        }

        pub fn visible(p: *const Self, box: rl.Rectangle) bool {
            return if (p.clip_box) |bounds| rl.checkCollisionRecs(box, bounds) else true;
        }

        pub fn hit(p: *const Self, box: rl.Rectangle) bool {
            return !p.blocked and rl.checkCollisionPointRec(p.pointer, box) and
                (p.clip_box == null or rl.checkCollisionPointRec(p.pointer, p.clip_box.?));
        }

        pub fn help(p: *const Self, box: rl.Rectangle, message: ?[]const u8) void {
            const tips = p.tips orelse return;
            if (p.hit(box)) tips.offer(box, message);
        }

        pub fn clip(p: *Self, box: rl.Rectangle) void {
            p.clip_box = box;
            if (p.font != null) p.view.beginScissor(box);
        }

        pub fn unclip(p: *Self) void {
            if (p.font != null) rl.endScissorMode();
            p.clip_box = null;
        }

        fn narrow(p: *Self, box: rl.Rectangle) ?rl.Rectangle {
            const outer = p.clip_box;
            p.clip(if (outer) |bounds| rl.getCollisionRec(bounds, box) else box);
            return outer;
        }

        fn widen(p: *Self, outer: ?rl.Rectangle) void {
            if (outer) |bounds| p.clip(bounds) else p.unclip();
        }

        pub fn text(p: *const Self, value: []const u8, box: rl.Rectangle, size: f32, color: rl.Color) void {
            p.alignedText(value, box, size, color, false);
        }

        pub fn textEnd(p: *const Self, value: []const u8, box: rl.Rectangle, size: f32, color: rl.Color) void {
            p.alignedText(value, box, size, color, true);
        }

        fn alignedText(p: *const Self, value: []const u8, box: rl.Rectangle, size: f32, color: rl.Color, end: bool) void {
            if (!p.visible(box)) return;
            const heading = p.font orelse return;
            const font = if (size >= Size.subheading) heading else art.data;
            var buf: dialogue.TextBuffer = undefined;
            const shown = ui.fitName(font, &buf, value, box.width, @min(Size.small, size));
            if (!std.mem.eql(u8, shown, value)) p.help(box, value);
            const actual = hud.fitSize(font, shown, size, box.width);
            const x = if (end) hud.alignX(font, shown, box.x + box.width, actual, 0, .right) else box.x;
            ui.text(font, shown, x, ui.middleY(box, actual), actual, color);
        }

        pub fn paragraph(p: *const Self, box: rl.Rectangle, value: []const u8, size: f32, count: usize) void {
            if (!p.visible(box)) return;
            if (p.font == null) return;
            const font = art.data;
            var buf: dialogue.TextBuffer = undefined;
            var rows: dialogue.WrappedRows = undefined;
            const lines = dialogue.wrap(font, value, size, box.width, &rows);
            for (lines[0..@min(count, lines.len)], 0..) |line, i| {
                const shown = if (i + 1 == count and count < lines.len)
                    std.fmt.bufPrintZ(&buf, "{s} …", .{line}) catch hud.copyText(&buf, line)
                else
                    hud.copyText(&buf, line);
                ui.text(font, shown, box.x, box.y + @as(f32, @floatFromInt(i)) * text_edit.linePitch(size), size, ui.pen);
            }
        }

        pub fn button(p: *Self, box: rl.Rectangle, value: []const u8, command: ?Command, selected: bool) void {
            p.accentButton(box, value, command, selected, ui.chosen);
        }

        pub fn accentButton(p: *Self, box: rl.Rectangle, value: []const u8, command: ?Command, selected: bool, accent: rl.Color) void {
            if (command) |op| if (op.fieldKind() != null) return p.fieldInput(box, null, value, value, op);
            if (!p.visible(box)) return;
            const hover = p.hit(box) and command != null;
            if (hover) p.help(box, command.?.tip());
            if (hover and p.click) p.command = command;
            const active = selected and command != null;
            if (p.font != null) {
                rl.drawRectangleRec(box, if (active) accent else if (hover) ui.active_row else if (command == null) ui.tile else ui.row_fill);
                if (hover) rl.drawRectangleLinesEx(box, 2, if (active) ui.forest else ui.moss_ink);
            }
            const color = if (active) ui.forest else if (command != null) ui.pen else ui.muted;
            if (isSymbol(value)) p.centered(value, box, Size.subheading, color) else p.text(value, R(box.x + 9, box.y, box.width - 18, box.height), Size.button, color);
        }

        pub fn centered(p: *const Self, value: []const u8, box: rl.Rectangle, size: f32, color: rl.Color) void {
            if (p.font == null or !p.visible(box)) return;
            var buf: dialogue.TextBuffer = undefined;
            const shown = hud.copyText(&buf, value);
            ui.text(art.data, shown, ui.centeredX(art.data, box, shown, size), ui.middleY(box, size), size, color);
        }

        pub fn toggle(p: *Self, box: rl.Rectangle, label: []const u8, command: Command, on: bool) void {
            if (!p.visible(box)) return;
            p.help(box, command.tip());
            const hover = p.hit(box);
            if (hover and p.click) p.command = command;
            if (p.font == null) return;
            rl.drawRectangleRec(box, if (hover) ui.active_row else ui.row_fill);
            if (hover) rl.drawRectangleLinesEx(box, 2, ui.moss_ink);
            const track = R(box.x + box.width - 48, ui.middleY(box, 20), 38, 20);
            rl.drawRectangleRec(track, if (on) ui.moss_ink else ui.forest);
            if (!on) rl.drawRectangleLinesEx(track, 2, ui.muted);
            hud.rect(track.x + (if (on) @as(f32, 21) else 3), track.y + 3, 14, 14, if (on) ui.forest else ui.muted);
            p.text(label, R(box.x + 10, box.y, box.width - 66, box.height), Size.button, ui.pen);
        }

        pub fn sliderTrack(row: rl.Rectangle) rl.Rectangle {
            const label_width = 132;
            const value_width = 50;
            return R(row.x + label_width, row.y + (row.height - 6) / 2, row.width - label_width - value_width - gutter, 6);
        }

        pub fn slider(p: *Self, row: rl.Rectangle, label: []const u8, shown: []const u8, range: ui.Range, value: f32, held: bool, focused: bool) ?f32 {
            const track = sliderTrack(row);
            if (p.visible(row)) {
                const hot = held or p.hit(row);
                if (p.font != null and (hot or focused)) rl.drawRectangleRec(row, if (hot) ui.active_row else ui.row_fill);
                p.text(label, R(row.x + 6, row.y, track.x - row.x - 14, row.height), Size.body, ui.pen);
                if (p.font != null) ui.gauge(track, range.fraction(value), if (focused) ui.chosen else ui.moss_ink);
                p.text(shown, R(track.x + track.width + gutter + 4, row.y, row.x + row.width - track.x - track.width - gutter - 4, row.height), Size.body, ui.pen);
            }
            const menu = p.menu orelse return null;
            const pressed = p.click and p.hit(R(track.x - gutter, row.y, track.width + 2 * gutter, row.height));
            return if (pressed or (held and menu.mouse_down)) ui.valueAt(range, track, p.pointer.x) else null;
        }

        pub fn fieldInput(p: *Self, box: rl.Rectangle, label: ?[:0]const u8, value: []const u8, placeholder: []const u8, command: Command) void {
            const bounds = if (label != null) ui.withLabel(box) else box;
            defer if (label) |caption| {
                if (p.font != null and p.visible(bounds)) ui.floatingLabel(art.data, box, caption);
            };
            if (p.locate(bounds, command)) return if (!p.measuring) paintInput(p.typing.?.edit, p, box, Size.button);
            if (!p.visible(box)) return;
            p.frameField(box, command);
            const inner = R(box.x + ui.field_inset, box.y, box.width - ui.field_reserve, box.height);
            p.text(if (value.len == 0) placeholder else value, inner, Size.button, if (value.len == 0) ui.muted else ui.pen);
        }

        fn frameField(p: *Self, box: rl.Rectangle, command: Command) void {
            const hover = p.hit(box);
            if (hover) p.help(box, command.tip());
            if (hover and p.click) p.command = command;
            const open = p.seek != null and std.meta.eql(p.seek.?, command);
            if (p.font != null) ui.fieldFrame(box, if (open) .expanded else command.fieldKind().?, hover);
        }

        pub fn prose(p: *Self, box: rl.Rectangle, value: []const u8, placeholder: []const u8, command: Command) void {
            if (p.locate(box, command)) return if (!p.measuring) paintInput(p.typing.?.edit, p, box, Size.button);
            if (!p.visible(box)) return;
            p.frameField(box, command);
            const top = text_edit.linePitch(Size.button);
            if (value.len == 0) return p.text(placeholder, R(box.x + ui.field_inset, box.y + 5, box.width - ui.field_reserve, top), Size.button, ui.muted);
            p.paragraph(text_edit.inner(box), value, Size.button, text_edit.rowsIn(box, Size.button));
        }

        pub fn panel(p: *const Self, box: rl.Rectangle) void {
            if (p.font != null) ui.surfacePanel(box);
        }

        pub fn scrollbar(p: *Self, bounds: rl.Rectangle, height: f32, current: f32, drag: *ui.Scrollbar.Drag) f32 {
            const max = @max(0, height - bounds.height);
            if (max == 0) {
                drag.* = .{};
                return 0;
            }
            const offset = std.math.clamp(current, 0, max);
            const rail = scroll_bar.rail(bounds.x + bounds.width, bounds.y, bounds.height);
            const bar = scroll_bar.thumb(bounds.height, bounds.height, height);
            if (p.font != null) scroll_bar.draw(rail, bar, offset, max);
            if (!p.blocked) if (p.menu) |menu| {
                if (drag.update(p.pointer, menu, rail, bar, offset / max)) |t| return max * t;
            };
            return offset;
        }
    };
}

fn isSymbol(value: []const u8) bool {
    return (std.unicode.utf8CountCodepoints(value) catch 0) == 1;
}

pub fn reveal(box: rl.Rectangle, row: rl.Rectangle, scroll: f32) f32 {
    const top = row.y - box.y;
    return @min(top, @max(scroll, top + row.height - box.height));
}

pub fn Column(comptime Command: type) type {
    return struct {
        const Self = @This();
        bounds: rl.Rectangle,
        y: f32,
        reveal_bottom: f32 = 0,
        focused: ?rl.Rectangle = null,

        pub fn init(bounds: rl.Rectangle, offset: f32) Self {
            return .{ .bounds = bounds, .y = bounds.y - offset };
        }

        pub fn width(col: *const Self) f32 {
            return col.bounds.width - scroll_bar.width - 4;
        }

        pub fn take(col: *Self, height: f32) rl.Rectangle {
            const box = R(col.bounds.x, col.y, col.width(), height);
            col.y += height + row_gap;
            return box;
        }

        pub fn row(col: *Self) rl.Rectangle {
            return col.take(row_height);
        }

        pub fn floatingRow(col: *Self) rl.Rectangle {
            col.gap(ui.label_above);
            return col.row();
        }

        pub fn gap(col: *Self, height: f32) void {
            col.y += height;
        }

        pub fn title(col: *Self, p: *Pass(Command), value: []const u8) void {
            p.text(value, col.row(), Size.title, ui.pen);
        }

        pub fn section(col: *Self, p: *Pass(Command), value: []const u8, add: []const u8, action: ?Command) void {
            col.gap(6);
            const box = col.row();
            p.text(value, cell(box, 2, 0), Size.subheading, ui.pen);
            p.button(cell(box, 3, 2), add, action, false);
        }

        pub fn field(col: *Self, p: *Pass(Command), label: []const u8, value: []const u8, command: Command) void {
            _ = col.fieldRow(p, label, value, command);
        }

        pub fn input(col: *Self, p: *Pass(Command), label: []const u8, value: []const u8, placeholder: []const u8, command: Command) void {
            const sides = labeled(col.row());
            p.text(label, sides.label, Size.button, ui.pen);
            p.fieldInput(sides.field, null, value, placeholder, command);
        }

        pub fn fieldRow(col: *Self, p: *Pass(Command), label: []const u8, value: []const u8, command: Command) rl.Rectangle {
            const box = col.row();
            p.help(box, command.tip());
            const sides = labeled(box);
            p.text(label, sides.label, Size.button, ui.pen);
            p.button(sides.field, value, command, false);
            return box;
        }
    };
}

pub fn labeled(row: rl.Rectangle) struct { label: rl.Rectangle, field: rl.Rectangle } {
    const width = @min(field_label_width, row.width / 3);
    return .{
        .label = R(row.x, row.y, width - gutter, @min(row.height, row_height)),
        .field = R(row.x + width, row.y, row.width - width, row.height),
    };
}

pub fn paintInput(e: *script_text.Edit, p: anytype, field: rl.Rectangle, size: f32) void {
    e.text.place(field, size, if (e.field.kind == .prose) text_edit.rowsIn(field, size) else 1);
    if (p.menu) |menu| if (!p.blocked and (!menu.mouse_pressed or p.hit(field))) {
        if (e.text.point(p.pointer, menu, control.shiftDown(), rl.getTime())) p.captured = true;
    };
    if (p.font == null or !p.visible(field)) return;
    ui.fieldFrame(field, if (e.valid()) .typing else .invalid, false);
    const outer = p.narrow(hud.outset(field, -4));
    e.text.draw();
    p.widen(outer);
}

pub fn paintQuestion(p: anytype, panel: rl.Rectangle, title: []const u8, subject: []const u8) void {
    p.panel(panel);
    p.text(title, modalRow(panel, 20, 42), Size.title, ui.pen);
    p.text(subject, modalRow(panel, 63, 30), Size.subject, ui.chosen);
}

pub fn paintDelete(p: anytype, panel: rl.Rectangle, title: []const u8, subject: []const u8, warning: []const u8, cancel: @typeInfo(@FieldType(@TypeOf(p.*), "command")).optional.child) void {
    paintQuestion(p, panel, title, subject);
    p.text(warning, modalRow(panel, 102, 28), Size.button, ui.muted);
    const row = modalRow(panel, 151, row_height);
    p.button(cell(row, 2, 0), "Cancel", cancel, true);
    p.button(cell(row, 2, 1), "Delete", .confirm_delete, false);
}

pub fn paintEdit(e: *script_text.Edit, p: anytype, l: Layout, title: []const u8, problem: ?[]const u8) void {
    const panel = l.modal(@min(700, l.bounds.width - 60), 196);
    p.panel(panel);
    p.text(title, modalRow(panel, 15, 38), Size.dialog, ui.pen);
    const field = modalRow(panel, 63, 42);
    paintInput(e, p, field, Size.input);
    const footer = modalRow(panel, panel.height - 54, row_height);
    const valid_text = e.valid();
    const note: ?[]const u8 = problem orelse if (!valid_text) "Use #RRGGBB" else if (e.text.full() and e.field.kind != .color) limit_reached else null;
    if (note) |message| p.text(message, R(field.x, field.y + field.height + 5, field.width, 20), Size.small, ui.warn);
    if (p.font != null) {
        var row = hud.CommandRow{ .pad = p.pad };
        row.bind(control.bindings.back, "Cancel");
        if (valid_text and !p.pad) row.action(enter_hint, "Apply");
        row.draw(cell(footer, 2, 0), ui.muted);
    }
    p.button(cell(footer, 4, 2), "Cancel", .dismiss, false);
    p.button(cell(footer, 4, 3), "Apply", if (valid_text) .apply_text else null, true);
}

pub const limit_reached = "Text limit reached";
pub const enter_hint = editor_input.Chord.hint(.{ .key = .enter });
pub const ctrl_enter_hint = editor_input.Chord.hint(.{ .key = .enter, .ctrl = true });

const TestCommand = union(enum) {
    dismiss,
    apply_text,
    text: u8,
    pick: u8,

    pub fn tip(_: TestCommand) ?[]const u8 {
        return null;
    }

    pub fn fieldKind(command: TestCommand) ?ui.FieldKind {
        return switch (command) {
            .text => .edit,
            .pick => .pick,
            else => null,
        };
    }
};

test "a long draft scrolls without moving the caret and typing returns to it" {
    var edit = script_text.Edit.init(.{ .kind = .prose }, "line\n" ** 20);
    const field = R(10, 50, 640, text_edit.rowsHeight(Size.button, 8));
    edit.text.place(field, Size.button, 8);
    try std.testing.expectEqual(13, edit.text.scroll.first);
    const cursor = edit.text.now.cursor;
    edit.text.wheel(50);
    edit.text.place(field, Size.button, 8);
    try std.testing.expectEqual(0, edit.text.scroll.first);
    try std.testing.expectEqual(cursor, edit.text.now.cursor);
    edit.text.insert("x", true);
    edit.text.place(field, Size.button, 8);
    try std.testing.expectEqual(13, edit.text.scroll.first);
}

test "a field being typed in takes presses inside its clip and records its place outside it" {
    var edit = script_text.Edit.init(.{ .kind = .name }, "Mire");
    const TestPass = Pass(TestCommand);
    const press = control.MenuInput{ .mouse_pressed = true, .mouse_down = true };
    const view = hud.View.fromPixels(hud.View.reference);
    const field = R(100, 100, 300, row_height);
    const typing = TestPass.Typing{ .edit = &edit, .at = .{ .text = 1 } };
    var pass = TestPass{ .view = view, .pointer = .init(150, 110), .click = true, .menu = press, .typing = typing };
    pass.fieldInput(field, null, "Mire", "", .{ .text = 1 });
    try std.testing.expect(pass.captured and pass.command == null);
    pass = .{ .view = view, .pointer = .init(150, 110), .click = true, .menu = press, .typing = typing };
    pass.clip(R(0, 115, 900, 300));
    pass.fieldInput(field, null, "Mire", "", .{ .text = 1 });
    try std.testing.expect(!pass.captured);
    try std.testing.expectEqual(field, pass.typing_box.?);
    pass = .{ .view = view, .pointer = .init(150, 110), .click = true, .menu = press, .typing = typing, .seek = .{ .pick = 2 } };
    pass.fieldInput(field, null, "Mire", "", .{ .text = 2 });
    try std.testing.expectEqual(TestCommand{ .text = 2 }, pass.command.?);
    pass.fieldInput(ui.stack(field, row_step, 1), null, "Flag", "", .{ .pick = 2 });
    try std.testing.expectEqual(ui.stack(field, row_step, 1), pass.anchor.?);
}

test "floating labels clear adjacent rows and scroll into view with the active field" {
    const view = hud.View.fromPixels(@import("menu.zig").min_window);
    const bounds = Layout.init(view).right;
    var col = Column(TestCommand).init(bounds, 0);
    const before = col.row();
    const field = col.floatingRow();
    const picker = col.floatingRow();
    try std.testing.expect(ui.withLabel(field).y >= before.y + before.height + row_gap);
    try std.testing.expect(ui.withLabel(picker).y >= field.y + field.height + row_gap);
    try std.testing.expect(ui.withLabel(field).y + Size.tab < ui.middleY(field, Size.button));
    var edit = script_text.Edit.init(.{ .kind = .choice }, "Continue");
    var pass = Pass(TestCommand){
        .view = view,
        .pointer = .init(picker.x + 5, picker.y + 5),
        .click = true,
        .typing = .{ .edit = &edit, .at = .{ .text = 1 } },
        .seek = .{ .pick = 2 },
    };
    pass.fieldInput(field, "Response", edit.value(), "", .{ .text = 1 });
    try std.testing.expectEqual(ui.withLabel(field), pass.typing_box.?);
    try std.testing.expectEqual(field, edit.text.box);
    try std.testing.expectEqual(ui.withLabel(field).y - bounds.y, reveal(bounds, pass.typing_box.?, bounds.height));
    pass.fieldInput(picker, "Flag", "Ready", "", .{ .pick = 2 });
    try std.testing.expectEqual(ui.withLabel(picker), pass.anchor.?);
    try std.testing.expectEqual(TestCommand{ .pick = 2 }, pass.command.?);
}

test "a full-screen workspace fits its controls at the minimum window size" {
    const view = hud.View.fromPixels(@import("menu.zig").min_window);
    const layout = Layout.init(view);
    try std.testing.expect(layout.right.width > 550);
    try std.testing.expect(layout.sidebar.height > row_height * 10);
    try std.testing.expect(layout.right.x + layout.right.width < view.w - frame_margin);
    try std.testing.expect(layout.right.y + layout.right.height < view.h - frame_margin);
}
