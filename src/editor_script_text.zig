const script_command = @import("editor_script_command.zig");
const std = @import("std");
const text_format = @import("text_format.zig");
const text_edit = @import("text_edit.zig");
const rl = @import("raylib");
const editor_input = @import("editor_input.zig");
const script = @import("map_script.zig");

pub const Edit = struct {
    field: script_command.Field,
    text: text_edit.TextEdit(script.max_text),

    pub fn init(field: script_command.Field, initial: []const u8) Edit {
        return .{ .field = field, .text = .init(initial, if (field.kind == .prose) .prose else .line, switch (field.kind) {
            .name, .speaker, .title => script.Label.max,
            .prose => script.Prose.max,
            .choice => script.Caption.max,
            .color => color_text.max,
        }) };
    }

    pub fn value(e: *const Edit) []const u8 {
        return e.text.value();
    }

    pub fn valid(e: *const Edit) bool {
        return e.field.kind != .color or parseColor(e.value()) != null;
    }

    pub fn update(e: *Edit, ctrl: bool) bool {
        const typed = editor_input.Input.sampleTyped();
        const multiline = e.field.kind == .prose and !ctrl;
        const enter = if (multiline) editor_input.typingKey(.enter) else rl.isKeyPressed(.enter);
        return e.press(.sample(typed.constSlice()), if (!enter) .none else if (multiline) .newline else .confirm);
    }

    pub fn updateFilter(e: *Edit) void {
        const typed = editor_input.Input.sampleTyped();
        e.pressFilter(.sample(typed.constSlice()));
    }

    fn pressFilter(e: *Edit, keys: editor_input.TextKeys) void {
        var kept = keys;
        kept.up = false;
        kept.down = false;
        e.text.press(kept);
    }

    fn press(e: *Edit, keys: editor_input.TextKeys, enter: enum { none, newline, confirm }) bool {
        e.text.press(keys);
        switch (enter) {
            .none => {},
            .newline => e.text.insert("\n", true),
            .confirm => return true,
        }
        return false;
    }
};

test "editor fields finish typing before handling Enter in the same frame" {
    var name = Edit.init(.{ .kind = .name }, "Caf");
    try std.testing.expect(name.press(.{ .typed = "é" }, .confirm));
    try std.testing.expectEqualStrings("Café", name.value());

    var prose = Edit.init(.{ .kind = .prose }, "One");
    try std.testing.expect(!prose.press(.{ .typed = "." }, .newline));
    try std.testing.expect(prose.press(.{ .paste = "Two." }, .confirm));
    try std.testing.expectEqualStrings("One.\nTwo.", prose.value());
}

test "stepping through a filtered list leaves the filter's caret and selection alone" {
    var filter = Edit.init(.{ .kind = .name }, "");
    filter.pressFilter(.{ .typed = "ga" });
    for ([_]bool{ false, true }) |shift| {
        filter.pressFilter(.{ .down = true, .shift = shift });
        filter.pressFilter(.{ .up = true, .shift = shift });
    }
    filter.pressFilter(.{ .typed = "t" });
    try std.testing.expectEqualStrings("gat", filter.value());
}

pub const color_format = "#{X:0>6}";
pub const color_text = text_format.Format(color_format, .{u24});

pub fn parseColor(input: []const u8) ?u24 {
    const digits = if (input.len > 0 and input[0] == '#') input[1..] else input;
    if (digits.len != 6) return null;
    for (digits) |digit| {
        if (!std.ascii.isHex(digit)) return null;
    }
    return std.fmt.parseInt(u24, digits, 16) catch null;
}

pub fn source(line: *const script.Line, field: script_command.Field) []const u8 {
    return switch (field.kind) {
        .name => line.name.items(),
        .speaker => line.speaker.items(),
        .prose => line.text.items(),
        .choice => line.choices.items()[field.index].text.items(),
        .title, .color => unreachable,
    };
}

pub fn storeText(line: *script.Line, edit: *const Edit) void {
    const bytes = edit.value();
    switch (edit.field.kind) {
        .name => line.name = script.label(bytes),
        .speaker => line.speaker = script.label(bytes),
        .prose => line.text = script.Prose.fromSlice(bytes) catch unreachable,
        .choice => line.choices.values.slice()[edit.field.index].text = script.Caption.fromSlice(bytes) catch unreachable,
        .title, .color => unreachable,
    }
}

pub fn triggerText(rule: *const script.Trigger, field: script_command.Field) []const u8 {
    return if (field.kind == .title) rule.actions.items()[field.index].text.items() else rule.name.items();
}
