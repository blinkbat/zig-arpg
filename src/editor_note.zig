const std = @import("std");
const rl = @import("raylib");
const editor_board = @import("editor_board.zig");
const editor_input = @import("editor_input.zig");
const editor_panel = @import("editor_panel.zig");
const editor_prompt = @import("editor_prompt.zig");
const hud = @import("hud.zig");
const notes = @import("notes.zig");
const text_edit = @import("text_edit.zig");
const text_format = @import("text_format.zig");
const ui = @import("editor_ui.zig");
const Note = notes.Note;
const Size = ui.Size;
const gpa = std.heap.page_allocator;

pub const Field = enum { title, body };

pub const Writer = struct {
    title: editor_prompt.NameEdit,
    body: text_edit.TextEdit(notes.max_body),
    focus: Field = .title,

    pub const Outcome = union(enum) { writing, cancelled, written: Note };

    pub fn open(note: ?Note) !*Writer {
        const w = try gpa.create(Writer);
        w.* = .{
            .title = .init(if (note) |held| held.title() else "", .line, notes.max_title),
            .body = .init(if (note) |held| held.body() else "", .prose, notes.max_body),
        };
        return w;
    }

    pub fn close(w: *Writer) void {
        gpa.destroy(w);
    }

    pub fn row(box: rl.Rectangle, field: Field) rl.Rectangle {
        const top = box.y + 74;
        const first = editor_prompt.promptRow(box, top, 36);
        if (field == .title) return first;
        const y = first.y + first.height + 22;
        return editor_prompt.promptRow(box, y, editor_prompt.newButton(box, .create).y - 16 - y);
    }

    fn place(w: *Writer, box: rl.Rectangle) void {
        const page = row(box, .body);
        w.title.place(row(box, .title), Size.value, 1);
        w.body.place(page, Size.value, text_edit.rowsIn(page, Size.value));
        w.title.focused = w.focus == .title;
        w.body.focused = w.focus == .body;
    }

    fn heading(w: *const Writer) []const u8 {
        return std.mem.trim(u8, w.title.value(), " ");
    }

    fn ready(w: *const Writer) bool {
        return w.heading().len != 0;
    }

    fn finish(w: *const Writer) !Outcome {
        if (!w.ready()) return .writing;
        return .{ .written = try .of(w.heading(), std.mem.trimRight(u8, w.body.value(), " \n")) };
    }

    pub fn update(w: *Writer, c: *const editor_prompt.PromptInput) !Outcome {
        w.place(c.box);
        const now = rl.getTime();
        inline for (comptime std.enums.values(Field)) |field| {
            if (@field(w, @tagName(field)).point(c.mouse, c.pointerButtons(), c.in.shift, now) and c.in.pressed) w.focus = field;
        }
        if (c.in.wheel != 0) w.body.wheel(c.in.wheel);
        switch (w.focus) {
            inline else => |field| @field(w, @tagName(field)).press(c.in.textKeys()),
        }
        if (c.in.tab) w.focus = if (w.focus == .title) .body else .title;
        if (c.in.enter) {
            if (c.in.ctrl) return w.finish();
            if (w.focus == .body) w.body.insert("\n", true) else w.focus = .body;
        }
        if (!c.in.pressed) return .writing;
        if (rl.checkCollisionPointRec(c.mouse, editor_prompt.newButton(c.box, .create))) return w.finish();
        return if (rl.checkCollisionPointRec(c.mouse, editor_prompt.newButton(c.box, .cancel))) .cancelled else .writing;
    }

    pub fn draw(w: *const Writer, c: editor_prompt.PromptPaint) void {
        editor_prompt.promptTitle(c.font, c.box, "Write note");
        var shown = w.*;
        shown.place(c.box);
        inline for (comptime std.enums.values(Field)) |field| {
            const area = row(c.box, field);
            ui.fieldFrame(area, if (w.focus == field) .typing else .edit, false);
            c.view.beginScissor(hud.outset(area, -4));
            @field(shown, @tagName(field)).draw();
            rl.endScissorMode();
            ui.floatingLabel(c.font, area, if (field == .title) "Title" else "Text");
        }
        const count_text = text_format.Format("{d} / {d}", .{ usize, usize });
        var buf: count_text.Buffer = undefined;
        const count = count_text.print(&buf, .{ w.body.value().len, notes.max_body });
        ui.textRight(c.font, count, c.box, editor_prompt.prompt_inset, c.box.y + 26, Size.small, if (w.body.full()) ui.warn else ui.muted);
        c.buttons("Done", w.ready());
        var commands = hud.CommandRow{ .pad = false };
        if (w.focus == .body) commands.action(editor_board.enter_hint, "New line");
        commands.action(editor_input.Chord.hint(.{ .key = .tab }), "Switch field");
        if (w.ready()) commands.action(editor_board.ctrl_enter_hint, "Done");
        commands.action(editor_panel.esc, "Cancel");
        editor_panel.drawCommands(&commands, c.view);
    }
};
