const std = @import("std");
const rl = @import("raylib");
const controls = @import("controls.zig");
const retro = @import("retro.zig");

pub const typingKey = controls.pressedOrRepeat;

pub const Modifiers = struct {
    ctrl: bool = false,
    shift: bool = false,
    alt: bool = false,

    pub fn sample() Modifiers {
        return .{ .ctrl = controls.ctrlDown(), .shift = controls.shiftDown(), .alt = controls.altDown() };
    }

    pub fn shortcutCtrl(held: Modifiers) bool {
        return held.ctrl and !held.alt;
    }
};

pub const Input = struct {
    camera: rl.Camera3D,
    filter: retro.Settings = .{},
    ray: rl.Ray,
    size: rl.Vector2 = .{ .x = 0, .y = 0 },
    mouse: rl.Vector2 = .{ .x = 0, .y = 0 },
    mouse_delta: rl.Vector2 = .{ .x = 0, .y = 0 },
    over_ui: bool = false,
    pressed: bool = false,
    down: bool = false,
    released: bool = false,
    look: bool = false,
    look_pressed: bool = false,
    look_released: bool = false,
    wheel: f32 = 0,
    shift: bool = false,
    ctrl: bool = false,
    alt: bool = false,
    pan: rl.Vector2 = .{ .x = 0, .y = 0 },
    keys: std.EnumSet(Key) = .{},
    escape: bool = false,
    enter: bool = false,
    backspace: bool = false,
    tab: bool = false,
    menu: controls.MenuInput = .{},
    home: bool = false,
    end: bool = false,
    typed: std.BoundedArray(u8, typed_capacity) = .{},
    text: TextKeys = .{},
    dt: f32 = 0,

    const typed_capacity = 16 * 4;

    pub fn has(in: Input, k: Key) bool {
        return in.keys.contains(k);
    }

    pub fn textKeys(in: *const Input) TextKeys {
        var held = in.text;
        held.typed = in.typed.constSlice();
        held.backspace = in.backspace;
        return held;
    }

    pub fn sampleKeys(held: Modifiers) std.EnumSet(Key) {
        var pressed = std.EnumSet(Key){};
        for (std.enums.values(Key)) |k| {
            const chord = keys.get(k);
            if (chord.matches(held)) pressed.setPresent(k, rl.isKeyPressed(chord.key));
        }
        const undo = pressed.contains(.undo);
        pressed.setPresent(.undo, undo and !held.shift);
        pressed.setPresent(.redo, pressed.contains(.redo) or (held.shift and undo));
        return pressed;
    }

    pub fn sampleTyped() std.BoundedArray(u8, typed_capacity) {
        var typed = std.BoundedArray(u8, typed_capacity){};
        var key = rl.getCharPressed();
        while (key > 0) : (key = rl.getCharPressed()) {
            if (key > 0x10ffff) continue;
            var bytes: [4]u8 = undefined;
            const length = std.unicode.utf8Encode(@intCast(key), &bytes) catch continue;
            typed.appendSlice(bytes[0..length]) catch {};
        }
        return typed;
    }

    pub fn sample(camera: rl.Camera3D, filter: retro.Settings, frame: controls.Frame, size: rl.Vector2, over_ui: bool, dt: f32) Input {
        const held = Modifiers.sample();
        const dirs = controls.direction_keys;
        return .{
            .camera = camera,
            .filter = filter,
            .ray = filter.rayAt(camera, frame.pointer, size),
            .size = size,
            .mouse = frame.pointer,
            .mouse_delta = frame.mouse_delta,
            .over_ui = over_ui,
            .pressed = frame.menu.mouse_pressed,
            .down = frame.menu.mouse_down,
            .released = frame.menu.mouse_released,
            .look = frame.right_mouse.down,
            .look_pressed = frame.right_mouse.pressed,
            .look_released = frame.right_mouse.released,
            .wheel = frame.wheel,
            .shift = held.shift,
            .ctrl = held.ctrl,
            .alt = held.alt,
            .pan = if (held.ctrl) .{ .x = 0, .y = 0 } else .{
                .x = controls.keyAxis(dirs.right, dirs.left),
                .y = controls.keyAxis(dirs.up, dirs.down),
            },
            .keys = sampleKeys(held),
            .escape = rl.isKeyPressed(controls.bindings.pause.key),
            .enter = rl.isKeyPressed(controls.bindings.confirm.key),
            .backspace = typingKey(.backspace),
            .tab = rl.isKeyPressed(.tab),
            .menu = frame.menu,
            .home = rl.isKeyPressed(.home),
            .end = rl.isKeyPressed(.end),
            .typed = sampleTyped(),
            .text = TextKeys.sample(""),
            .dt = dt,
        };
    }
};

pub const TextKeys = struct {
    left: bool = false,
    right: bool = false,
    up: bool = false,
    down: bool = false,
    home: bool = false,
    end: bool = false,
    backspace: bool = false,
    delete: bool = false,
    ctrl: bool = false,
    shift: bool = false,
    all: bool = false,
    copy: bool = false,
    cut: bool = false,
    undo: bool = false,
    redo: bool = false,
    paste: ?[]const u8 = null,
    typed: []const u8 = "",

    pub fn sample(typed: []const u8) TextKeys {
        const held = Modifiers.sample();
        const ctrl = held.shortcutCtrl();
        const shift = held.shift;
        const undo = ctrl and typingKey(.z);
        const clipboard = if (ctrl and typingKey(.v)) rl.cdef.GetClipboardText() else null;
        return .{
            .left = typingKey(.left),
            .right = typingKey(.right),
            .up = typingKey(.up),
            .down = typingKey(.down),
            .home = typingKey(.home),
            .end = typingKey(.end),
            .backspace = typingKey(.backspace),
            .delete = typingKey(.delete),
            .ctrl = ctrl,
            .shift = shift,
            .all = ctrl and rl.isKeyPressed(.a),
            .copy = ctrl and rl.isKeyPressed(.c),
            .cut = ctrl and rl.isKeyPressed(.x),
            .undo = undo and !shift,
            .redo = (undo and shift) or (ctrl and typingKey(.y)),
            .paste = if (clipboard) |text| std.mem.span(text) else null,
            .typed = typed,
        };
    }
};

pub const Chord = struct {
    key: rl.KeyboardKey,
    // Null: with or without Ctrl.
    ctrl: ?bool = false,

    fn matches(c: Chord, held: Modifiers) bool {
        const required = c.ctrl orelse return true;
        return if (required) held.shortcutCtrl() else !held.ctrl;
    }

    pub fn hint(comptime c: Chord) [:0]const u8 {
        return comptime (if (c.ctrl == true) controls.keyGlyph(.left_control) ++ "+" else "") ++ controls.keyGlyph(c.key);
    }
};

test "AltGr types without running Ctrl or plain letter shortcuts" {
    const altgr = Modifiers{ .ctrl = true, .alt = true };
    try std.testing.expect(!keys.get(.save).matches(altgr));
    try std.testing.expect(!keys.get(.focus).matches(altgr));
    try std.testing.expect(keys.get(.save).matches(.{ .ctrl = true }));
    try std.testing.expect(keys.get(.focus).matches(.{}));
}

pub const Key = enum {
    delete,
    copy,
    paste,
    duplicate,
    reroll,
    undo,
    redo,
    save,
    focus,
    playtest,
    preview,
    isolate,

    pub fn hint(comptime k: Key) [:0]const u8 {
        return comptime keys.get(k).hint();
    }
};

pub const keys = std.EnumArray(Key, Chord).init(.{
    .delete = .{ .key = .delete, .ctrl = null },
    .copy = .{ .key = .c, .ctrl = true },
    .paste = .{ .key = .v, .ctrl = true },
    .duplicate = .{ .key = .d, .ctrl = true },
    .reroll = .{ .key = .r },
    .undo = .{ .key = .z, .ctrl = true },
    .redo = .{ .key = .y, .ctrl = true },
    .save = .{ .key = .s, .ctrl = true },
    .focus = .{ .key = .f },
    .playtest = .{ .key = .f5, .ctrl = null },
    .preview = .{ .key = .p },
    .isolate = .{ .key = .i },
});
