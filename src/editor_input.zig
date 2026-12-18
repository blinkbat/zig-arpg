const std = @import("std");
const rl = @import("raylib");
const controls = @import("controls.zig");

pub fn typingKey(key: rl.KeyboardKey) bool {
    return rl.isKeyPressed(key) or rl.isKeyPressedRepeat(key);
}

pub const Input = struct {
    camera: rl.Camera3D,
    filter: @import("retro.zig").Settings = .{},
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
    dt: f32 = 0,

    const typed_capacity = 16 * 4;

    pub fn has(in: Input, k: Key) bool {
        return in.keys.contains(k);
    }

    pub fn sampleKeys(ctrl: bool, shift: bool) std.EnumSet(Key) {
        var pressed = std.EnumSet(Key){};
        for (std.enums.values(Key)) |k| pressed.setPresent(k, keys.get(k).pressed(ctrl));
        const undo = pressed.contains(.undo);
        pressed.setPresent(.undo, undo and !shift);
        pressed.setPresent(.redo, pressed.contains(.redo) or (shift and undo));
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

    pub fn sample(camera: rl.Camera3D, filter: @import("retro.zig").Settings, frame: controls.Frame, size: rl.Vector2, over_ui: bool, arrows_taken: bool, dt: f32) Input {
        const ctrl = controls.ctrlDown();
        const shift = controls.shiftDown();
        const dirs = controls.direction_keys;
        const pan = struct {
            fn keys(all: []const rl.KeyboardKey, letters_only: bool) []const rl.KeyboardKey {
                return if (letters_only) dirs.letter(all) else all;
            }
        }.keys;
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
            .look = rl.isMouseButtonDown(.right),
            .look_pressed = rl.isMouseButtonPressed(.right),
            .look_released = rl.isMouseButtonReleased(.right),
            .wheel = frame.wheel,
            .shift = shift,
            .ctrl = ctrl,
            .alt = controls.altDown(),
            .pan = if (ctrl) .{ .x = 0, .y = 0 } else .{
                .x = controls.keyAxis(pan(dirs.right, arrows_taken), pan(dirs.left, arrows_taken)),
                .y = controls.keyAxis(pan(dirs.up, arrows_taken), pan(dirs.down, arrows_taken)),
            },
            .keys = sampleKeys(ctrl, shift),
            .escape = rl.isKeyPressed(controls.bindings.pause.key),
            .enter = rl.isKeyPressed(controls.bindings.confirm.key),
            .backspace = typingKey(.backspace),
            .tab = rl.isKeyPressed(.tab),
            .menu = frame.menu,
            .home = rl.isKeyPressed(.home),
            .end = rl.isKeyPressed(.end),
            .typed = sampleTyped(),
            .dt = dt,
        };
    }
};

pub const Chord = struct {
    key: rl.KeyboardKey,
    // Null: with or without Ctrl.
    ctrl: ?bool = false,

    fn pressed(c: Chord, ctrl: bool) bool {
        return (c.ctrl == null or c.ctrl.? == ctrl) and rl.isKeyPressed(c.key);
    }

    pub fn hint(comptime c: Chord) [:0]const u8 {
        return comptime (if (c.ctrl == true) controls.keyGlyph(.left_control) ++ "+" else "") ++ controls.keyGlyph(c.key);
    }
};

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
