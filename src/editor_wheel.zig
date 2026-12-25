const map_placement = @import("placement.zig");
const prompts = @import("prompt_text.zig");
const editor_fields = @import("editor_fields.zig");
const Icon = prompts.Icon;
const std = @import("std");
const map_settings = @import("map_settings.zig");
const editor = @import("editor.zig");
const Editor = editor.Editor;
const Field = editor_fields.Field;
const listed = editor_fields.listed;
const start_id = editor.start_id;
const editor_input = @import("editor_input.zig");
const controls = @import("controls.zig");
const Placement = map_placement.Placement;
const testing = std.testing;

pub const Wheel = struct {
    field: Field,
    amount: f32,

    pub fn edit(w: Wheel, p: *Placement, fields: []const Field) void {
        if (w.field != .scale) return editor_fields.FieldShift.apply(.{ .field = w.field, .delta = w.amount }, p, fields);
        if (listed(fields, .scale)) p.scale *= 1 + w.amount;
    }
};

const Modifier = enum { Shift, Alt, Ctrl };

const WheelMode = struct { field: Field, name: []const u8, step: f32, fine: f32 };

pub const wheel_turn = WheelMode{ .field = .yaw, .name = "yaw", .step = 7.5, .fine = 7.5 };

const wheel_modes = std.EnumArray(Modifier, WheelMode).init(.{
    .Shift = .{ .field = .scale, .name = "scale", .step = 0.04, .fine = 0.005 },
    .Alt = .{ .field = .lean, .name = "lean", .step = 0.5, .fine = 0.1 },
    .Ctrl = .{ .field = .lean_dir, .name = "lean dir", .step = 10, .fine = 10 },
});

pub const wheel_hints = hints: {
    var rows: [1 + std.enums.values(Modifier).len]struct { field: Field, text: [:0]const u8 } = undefined;
    rows[0] = .{ .field = wheel_turn.field, .text = controls.actionHint(Icon.wheel.text(), wheel_turn.name) };
    for (std.enums.values(Modifier), 1..) |m, i| {
        const mode = wheel_modes.get(m);
        rows[i] = .{ .field = mode.field, .text = controls.actionHint(prompts.cap(@tagName(m)) ++ "+" ++ Icon.wheel.text(), mode.name) };
    }
    break :hints rows;
};

pub fn wheelEdit(wheel: f32, keys: editor_input.Modifiers) Wheel {
    const fine = keys.ctrl and (keys.shift or keys.alt);
    const held = std.EnumArray(Modifier, bool).init(.{ .Shift = keys.shift, .Alt = keys.alt, .Ctrl = keys.ctrl });
    const mode = for (std.enums.values(Modifier)) |m| {
        if (held.get(m)) break wheel_modes.get(m);
    } else wheel_turn;
    return .{ .field = mode.field, .amount = wheel * (if (fine) mode.fine else mode.step) };
}

test "the wheel only edits what a kind saves and bakes" {
    var e = Editor.init(null);
    defer e.deinit();
    const arch = try e.place(.{ .kind = .arch, .x = 0, .z = 0, .shape = .{ .w = 1.7, .d = 0.46, .top = 3 } });
    const gate = try e.place(.{ .kind = .gate, .x = 6, .z = 0 });
    const pib = try e.place(.{ .kind = .pib, .x = -6, .z = 0 });
    for ([_]u32{ arch, gate, pib, start_id }) |id| e.select(id, true);
    e.editFields(wheelEdit(3, .{ .shift = true }), Wheel.edit);
    e.editFields(wheelEdit(3, .{ .alt = true }), Wheel.edit);
    try testing.expectEqual(map_settings.Start{}, e.map.start);
    e.editFields(wheelEdit(3, .{}), Wheel.edit);
    try testing.expect(e.map.start.yaw > 0);
    for ([_]u32{ arch, gate, pib }) |id| try testing.expectEqual(@as(f32, 1), e.map.get(id).?.scale);
    try testing.expectEqual(@as(f32, 0), e.map.get(gate).?.yaw);
    try testing.expectEqual(@as(f32, 0), e.map.get(gate).?.lean);
    try testing.expectEqual(@as(f32, 0), e.map.get(pib).?.lean);
    try testing.expect(e.map.get(arch).?.lean > 0 and e.map.get(pib).?.yaw > 0);
}

test "wheel edits preserve legacy positions outside the current floor" {
    var e = Editor.init(null);
    defer e.deinit();
    const x = e.map.floor().hx + 1;
    e.map.start = .{ .x = x, .z = 0, .yaw = -30 };
    const pib = try e.place(.{ .kind = .pib, .x = -x, .z = 0, .yaw = -30 });
    e.select(pib, false);
    e.select(start_id, true);
    const before = e.map.start;
    const foe = e.map.at(pib).?;
    e.editFields(wheelEdit(1, .{ .shift = true }), Wheel.edit);
    try testing.expectEqual(before, e.map.start);
    try testing.expectEqual(foe, e.map.at(pib).?);
    e.editFields(wheelEdit(1, .{}), Wheel.edit);
    try testing.expectEqual(x, e.map.start.x);
    try testing.expectEqual(-x, e.map.at(pib).?.x);
    try testing.expectEqual(@as(f32, 337.5), e.map.start.yaw);
    try testing.expectEqual(e.map.start.yaw, e.map.at(pib).?.yaw);
}
