const prompts = @import("prompt_text.zig");
const hero_action = @import("hero_action.zig");
const sim_time = @import("sim_time.zig");

const V = rl.Vector3;
const v = V.init;
const Icon = prompts.Icon;
const arena = @import("arena.zig");
const std = @import("std");
const calc = @import("calc.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const xi = @import("xinput.zig");
const Settings = @import("retro.zig").Settings;

const Button = enum(u16) {
    RT = 0,
    LT = 0x0400,
    @"D-pad up" = 0x0001,
    @"D-pad down" = 0x0002,
    @"D-pad left" = 0x0004,
    @"D-pad right" = 0x0008,
    Start = 0x0010,
    Select = 0x0020,
    L3 = 0x0040,
    R3 = 0x0080,
    LB = 0x0100,
    RB = 0x0200,
    A = 0x1000,
    B = 0x2000,
    X = 0x4000,
    Y = 0x8000,

    const trigger_held: u8 = 128;

    fn held(b: Button, state: xi.Gamepad) bool {
        return switch (b) {
            .RT => state.right_trigger >= trigger_held,
            .LT => state.left_trigger >= trigger_held,
            else => state.buttons & @intFromEnum(b) != 0,
        };
    }
    fn raylibButton(b: Button) rl.GamepadButton {
        return switch (b) {
            .RT => .right_trigger_2,
            .LT => .left_trigger_2,
            .@"D-pad up" => .left_face_up,
            .@"D-pad down" => .left_face_down,
            .@"D-pad left" => .left_face_left,
            .@"D-pad right" => .left_face_right,
            .Start => .middle_right,
            .Select => .middle_left,
            .L3 => .left_thumb,
            .R3 => .right_thumb,
            .LB => .left_trigger_1,
            .RB => .right_trigger_1,
            .A => .right_face_down,
            .B => .right_face_right,
            .X => .right_face_left,
            .Y => .right_face_up,
        };
    }
};

pub fn keyLabel(comptime key: rl.KeyboardKey) [:0]const u8 {
    return comptime switch (key) {
        .delete => "Del",
        .escape => "Esc",
        .left_shift => "Shift",
        .zero, .one, .two, .three, .four, .five, .six, .seven, .eight, .nine => digit: {
            const digit = [_:0]u8{@intCast(@intFromEnum(key))};
            break :digit &digit;
        },
        else => label: {
            const tag = @tagName(key);
            const whole = tag.len == 1 or (tag[0] == 'f' and std.ascii.isDigit(tag[1]));
            var spelled: [tag.len:0]u8 = undefined;
            for (tag, 0..) |ch, i| spelled[i] = if (whole or i == 0) std.ascii.toUpper(ch) else ch;
            const final = spelled;
            break :label &final;
        },
    };
}

pub fn keyGlyph(comptime key: rl.KeyboardKey) [:0]const u8 {
    return comptime switch (key) {
        .up => Icon.up.text(),
        .down => Icon.down.text(),
        .left => Icon.west.text(),
        .right => Icon.east.text(),
        .left_control, .right_control => prompts.cap("Ctrl"),
        .left_alt, .right_alt => prompts.cap("Alt"),
        .page_up => prompts.cap("PgUp"),
        .page_down => prompts.cap("PgDn"),
        else => prompts.cap(keyLabel(key)),
    };
}

fn buttonGlyph(comptime button: Button) [:0]const u8 {
    return comptime switch (button) {
        .A => Icon.a.text(),
        .B => Icon.b.text(),
        .X => Icon.x.text(),
        .Y => Icon.y.text(),
        .Select => Icon.back.text(),
        .Start => Icon.menu.text(),
        .@"D-pad up" => Icon.du.text(),
        .@"D-pad down" => Icon.dd.text(),
        .@"D-pad left" => Icon.dl.text(),
        .@"D-pad right" => Icon.dr.text(),
        else => prompts.pill(@tagName(button)),
    };
}

fn buttonAlias(comptime button: Button) [:0]const u8 {
    return switch (button) {
        .RB => " / " ++ prompts.pill("R1"),
        .RT => " / " ++ prompts.pill("R2"),
        .LB => " / " ++ prompts.pill("L1"),
        .LT => " / " ++ prompts.pill("L2"),
        else => "",
    };
}

pub const Mouse = enum {
    left_click,
    shift_left_click,
    right_mouse,
    shift_right_click,
    middle_click,

    pub fn glyph(comptime m: Mouse) [:0]const u8 {
        return switch (m) {
            .left_click => Icon.left.text(),
            .shift_left_click => keyGlyph(.left_shift) ++ "+" ++ Icon.left.text(),
            .right_mouse => Icon.right.text(),
            .shift_right_click => keyGlyph(.left_shift) ++ "+" ++ Icon.right.text(),
            .middle_click => Icon.middle.text(),
        };
    }

    fn button(m: Mouse) rl.MouseButton {
        return switch (m) {
            .left_click, .shift_left_click => .left,
            .right_mouse, .shift_right_click => .right,
            .middle_click => .middle,
        };
    }

    fn pressed(m: Mouse, shift: bool) bool {
        const wants_shift = switch (m) {
            .left_click => false,
            .shift_left_click, .shift_right_click => true,
            .right_mouse, .middle_click => shift,
        };
        return rl.isMouseButtonPressed(m.button()) and shift == wants_shift;
    }

    fn down(m: Mouse) bool {
        return rl.isMouseButtonDown(m.button());
    }

    fn released(m: Mouse) bool {
        return rl.isMouseButtonReleased(m.button());
    }
};

pub const hint_gap = "   ";
pub const drag_threshold: f32 = 4;
pub const drag_glyph = "Drag " ++ Mouse.left_click.glyph();

pub fn dragged(dx: f32, dy: f32) bool {
    return dx * dx + dy * dy >= drag_threshold * drag_threshold;
}

pub fn draggedFrom(from: rl.Vector2, to: rl.Vector2) bool {
    return dragged(to.x - from.x, to.y - from.y);
}
pub const stick_zoom: f32 = 2.2;

pub const Binding = struct {
    name: [:0]const u8,
    key: rl.KeyboardKey,
    keys: [:0]const u8,
    mouse: ?Mouse,
    button: Button,
    buttons: [:0]const u8,

    const Spec = struct {
        name: [:0]const u8 = "",
        key: rl.KeyboardKey,
        display_key: ?rl.KeyboardKey = null,
        mouse: ?Mouse = null,
        button: Button,
        show_alias: bool = false,
    };

    fn of(comptime s: Spec) Binding {
        const keys = comptime keyGlyph(s.display_key orelse s.key);
        return .{
            .name = s.name,
            .key = s.key,
            .keys = if (s.mouse) |m| orMouse(keys, m) else keys,
            .mouse = s.mouse,
            .button = s.button,
            .buttons = comptime buttonGlyph(s.button) ++ (if (s.show_alias) buttonAlias(s.button) else ""),
        };
    }

    pub fn hint(b: Binding, pad: bool) [:0]const u8 {
        return if (pad) b.buttons else b.keys;
    }

    pub fn hintMax(b: Binding) usize {
        return @max(b.buttons.len, b.keys.len);
    }

    pub fn orClick(comptime b: Binding, comptime m: Mouse) [:0]const u8 {
        return comptime orMouse(b.keys, m);
    }

    pub fn held(comptime b: Binding, comptime on_pad: bool) [:0]const u8 {
        return comptime "Hold " ++ b.hint(on_pad);
    }

    pub fn hold(comptime b: Binding, pad: bool, comptime then: [:0]const u8) [:0]const u8 {
        return byPad(pad, struct {
            fn text(comptime on_pad: bool) [:0]const u8 {
                return b.held(on_pad) ++ then;
            }
        }.text);
    }

    fn mousePressed(b: Binding, shift: bool) bool {
        return if (b.mouse) |m| m.pressed(shift) else false;
    }

    fn mouseDown(b: Binding) bool {
        return if (b.mouse) |m| m.down() else false;
    }

    fn mouseReleased(b: Binding) bool {
        return if (b.mouse) |m| m.released() else false;
    }

    pub fn with(comptime b: Binding, pad: bool, comptime verb: [:0]const u8) [:0]const u8 {
        return deviceHint(pad, b.buttons, b.keys, verb);
    }

    pub fn prompt(comptime b: Binding, pad: bool) [:0]const u8 {
        if (b.name.len == 0) @compileError("This binding has no name to show");
        return b.with(pad, b.name);
    }
};

pub fn actionHint(comptime glyph: []const u8, comptime verb: []const u8) [:0]const u8 {
    return comptime std.fmt.comptimePrint("{s}" ++ hint_gap ++ "{s}", .{ glyph, verb });
}

pub fn byPad(pad: bool, comptime text: anytype) [:0]const u8 {
    return if (pad) comptime text(true) else comptime text(false);
}

pub fn deviceHint(pad: bool, comptime pad_glyph: [:0]const u8, comptime key_glyph: [:0]const u8, comptime verb: [:0]const u8) [:0]const u8 {
    return byPad(pad, struct {
        fn text(comptime on_pad: bool) [:0]const u8 {
            return actionHint(if (on_pad) pad_glyph else key_glyph, verb);
        }
    }.text);
}

fn orMouse(comptime keys: [:0]const u8, comptime m: Mouse) [:0]const u8 {
    return comptime keys ++ " / " ++ m.glyph();
}
pub const bindings = struct {
    pub const switch_part = Binding.of(.{ .name = "Switch lock point", .key = .v, .button = .L3 });
    pub const toggle_lock = Binding.of(.{ .name = "Toggle lock-on", .key = .tab, .mouse = .middle_click, .button = .R3 });
    pub const target = struct {
        pub const name = "Switch target";
        pub const previous_key: rl.KeyboardKey = .z;
        pub const next_key: rl.KeyboardKey = .c;

        pub fn hint(pad: bool) [:0]const u8 {
            return if (pad) comptime "Flick " ++ Icon.rs.text() else comptime keyGlyph(previous_key) ++ " / " ++ keyGlyph(next_key) ++ " / " ++ Icon.wheel.text();
        }
    };
    pub const read_more = struct {
        pub const up_key: rl.KeyboardKey = .page_up;
        pub const down_key: rl.KeyboardKey = .page_down;

        pub fn hint(pad: bool) [:0]const u8 {
            return deviceHint(pad, dpad_glyphs.horizontal, Icon.wheel.text(), "Read more");
        }
    };
    pub const confirm = Binding.of(.{ .key = .enter, .button = .A });
    // Menus treat the pause key as back too, so the hint advertises Esc.
    pub const back = Binding.of(.{ .name = "Back", .key = .backspace, .display_key = pause.key, .button = .B });
    pub const coarse = Binding.of(.{ .key = shift_keys[0], .button = .LB });
    pub const move = struct {
        pub const keys = direction_glyphs ++ " / " ++ Icon.arrows.text();

        pub fn hint(pad: bool) [:0]const u8 {
            return byPad(pad, struct {
                fn text(comptime on_pad: bool) [:0]const u8 {
                    return (if (on_pad) Icon.ls.text() else keys) ++ " / " ++ run.held(on_pad) ++ " to run";
                }
            }.text);
        }
    };
    pub const attack = Binding.of(.{ .name = "Light strike / Quick shot / Cast", .key = .j, .mouse = .left_click, .button = .RB, .show_alias = true });
    pub const heavy = Binding.of(.{ .name = "Heavy / Charge bow or spell", .key = .k, .mouse = .shift_left_click, .button = .RT, .show_alias = true });
    pub const swap_weapon = Binding.of(.{ .name = "Switch right-hand weapon", .key = .two, .button = .@"D-pad right" });
    pub const swap_left = Binding.of(.{ .name = "Switch left-hand weapon", .key = .one, .button = .@"D-pad left" });
    pub const guard = Binding.of(.{ .name = "Guard / Left-hand attack / Cycle arrows", .key = .l, .mouse = .right_mouse, .button = .LB, .show_alias = true });
    pub const parry = Binding.of(.{ .name = "Parry / Heavy left-hand blade strike", .key = .u, .mouse = .shift_right_click, .button = .LT, .show_alias = true });
    pub const roll = Binding.of(.{ .name = "Dodge", .key = .space, .button = .B });
    pub const run = roll;
    pub const use_item = Binding.of(.{ .name = "Use belt item", .key = .q, .button = .X });
    pub const cycle_item = Binding.of(.{ .name = "Cycle belt item", .key = .r, .button = .@"D-pad down" });
    pub const interact = Binding.of(.{ .name = "Interact", .key = .e, .button = .Y });
    pub const advance = Binding.of(.{ .name = "Advance time", .key = .t, .button = .@"D-pad up" });
    pub const pause = Binding.of(.{ .name = "Game menu", .key = .escape, .button = .Select });
    pub const tome = Binding.of(.{ .name = "Tome", .key = .f2, .button = .Start });
    pub const help = Binding.of(.{ .key = .f1, .button = pause.button });
    pub const restart = Binding.of(.{ .key = .r, .button = .A });
    pub const model = Binding.of(.{ .key = .m, .button = .RT });
    pub const panel = Binding.of(.{ .key = .c, .button = .R3 });
    pub const part = Binding.of(.{ .key = .tab, .button = .RB });
    pub const pattern = Binding.of(.{ .key = .e, .button = .X });
    pub const tune = Binding.of(.{ .key = .g, .button = .LB });
    pub const page_left = Binding.of(.{ .key = .q, .button = .LB });
    pub const page_right = Binding.of(.{ .key = .e, .button = .RB });
    pub const pages = struct {
        pub fn hint(pad: bool) [:0]const u8 {
            return byPad(pad, struct {
                fn text(comptime on_pad: bool) [:0]const u8 {
                    return page_left.hint(on_pad) ++ " " ++ page_right.hint(on_pad);
                }
            }.text);
        }
    };
    pub const remove = Binding.of(.{ .key = .r, .button = .X });
    pub const next_map = Binding.of(.{ .name = "Next map", .key = .tab, .button = .RB });
};

pub const MenuInput = struct {
    model: bool = false,
    panel: bool = false,
    part: bool = false,
    page_left: bool = false,
    page_right: bool = false,
    remove: bool = false,
    pattern: bool = false,
    tune: bool = false,
    next_map: bool = false,
    coarse: bool = false,
    up: bool = false,
    down: bool = false,
    left: bool = false,
    right: bool = false,
    up_held: bool = false,
    down_held: bool = false,
    left_held: bool = false,
    right_held: bool = false,
    confirm: bool = false,
    back: bool = false,
    backspace_only: bool = false,
    pause: bool = false,
    tome: bool = false,
    help: bool = false,
    mouse_moved: bool = false,
    mouse_pressed: bool = false,
    mouse_down: bool = false,
    mouse_released: bool = false,

    pub fn backRequested(input: MenuInput) bool {
        return input.back or input.pause;
    }

    pub fn cancelEditing(input: MenuInput) bool {
        return input.pause or (input.back and !input.backspace_only);
    }

    pub fn clicked(input: MenuInput, pointer: rl.Vector2, bounds: rl.Rectangle) bool {
        return input.mouse_pressed and rl.checkCollisionPointRec(pointer, bounds);
    }

    pub fn editorList(input: MenuInput) MenuInput {
        return input.withArrows(anyPressed, anyDown);
    }

    fn withArrows(input: MenuInput, pressed: anytype, held: anytype) MenuInput {
        var menu = input;
        inline for (.{ "up", "down" }) |d| {
            const arrows = direction_keys.arrow(@field(direction_keys, d));
            @field(menu, d) = @field(input, d) or pressed(arrows);
            @field(menu, d ++ "_held") = @field(input, d ++ "_held") or held(arrows);
        }
        return menu;
    }
};

pub const Frame = struct {
    input: hero_action.Input = .{},
    menu: MenuInput = .{},
    dialogue: DialogueInput = .{},
    pointer: rl.Vector2 = .{ .x = 0, .y = 0 },
    mouse_delta: rl.Vector2 = .{ .x = 0, .y = 0 },
    wheel: f32 = 0,
    right_stick_y: f32 = 0,
    right_stick_x: f32 = 0,
    left_stick: rl.Vector2 = .init(0, 0),
    tree_keys: rl.Vector2 = .init(0, 0),
    tree_zoom: i8 = 0,
    any_button: bool = false,
    dodge_down: bool = false,
    cycle_down: bool = false,
    right_mouse: struct { pressed: bool = false, down: bool = false, released: bool = false } = .{},
    restart: bool = false,
    advance: bool = false,
};

pub const DialogueInput = struct {
    pub const choice_keys = [_]rl.KeyboardKey{ .one, .two, .three, .four };
    choice: ?usize = null,
    page_up: bool = false,
    page_down: bool = false,

    fn read() DialogueInput {
        return .{
            .choice = for (choice_keys, 0..) |key, i| {
                if (rl.isKeyPressed(key)) break i;
            } else null,
            .page_up = rl.isKeyPressed(bindings.read_more.up_key),
            .page_down = rl.isKeyPressed(bindings.read_more.down_key),
        };
    }

    fn active(input: DialogueInput) bool {
        return input.choice != null or input.page_up or input.page_down;
    }
};

const left_deadzone: f32 = 0.29;
const right_deadzone: f32 = 0.40;
pub const tree_stick = struct {
    pub const release: f32 = 0.42;
    pub const press: f32 = 0.72;
    pub const same_heading: f32 = 0.766;
    pub const repeat_delay: f32 = 0.42;
    pub const repeat_interval: f32 = 0.20;
};

fn stick(x: f32, y: f32, deadzone: f32) V {
    const radius = @sqrt(x * x + y * y);
    if (radius <= deadzone) return calc.zero;
    const strength = calc.ramp(radius, deadzone, 1);
    return v(x * strength / radius, 0, y * strength / radius);
}

test "stick filters radial drift and scales smoothly to full strength" {
    for ([_]f32{ left_deadzone, right_deadzone }) |deadzone| {
        try std.testing.expectEqual(calc.zero, stick(0.19, -0.19, deadzone));
        try std.testing.expectEqual(calc.zero, stick(deadzone, 0, deadzone));
        try std.testing.expectApproxEqAbs(-0.01 / (1 - deadzone), stick(0, -(deadzone + 0.01), deadzone).z, 0.00001);
        try std.testing.expectEqual(v(1, 0, 0), stick(1, 0, deadzone));
    }
    var pad = std.mem.zeroes(xi.Gamepad);
    pad.left_x = 11500;
    pad.right_x = 11500;
    const input = nativeFrame(pad, pad).input;
    try std.testing.expect(input.move.x > 0);
    try std.testing.expectEqual(calc.zero, input.aim);
}

pub const Axis = struct {
    minus: bool,
    plus: bool,

    pub fn step(a: Axis) i8 {
        return @as(i8, @intFromBool(a.plus)) - @as(i8, @intFromBool(a.minus));
    }
};

pub const repeat_delay: f32 = 0.35;
const repeat_interval: f32 = 0.09;

pub const Repeat = struct {
    dir: i8 = 0,
    wait: f32 = 0,

    pub fn step(r: *Repeat, pressed: Axis, down: Axis, dt: f32) i8 {
        if (pressed.step() != 0) {
            r.dir = pressed.step();
            r.wait = repeat_delay;
            return r.dir;
        }
        const held = down.step();
        if (held != r.dir or held == 0) {
            r.dir = 0;
            return 0;
        }
        r.wait -= std.math.clamp(dt, 0, @import("driver.zig").max_frame_dt);
        if (r.wait > 0) return 0;
        r.wait += repeat_interval;
        return r.dir;
    }

    pub fn vertical(r: *Repeat, m: MenuInput, dt: f32) i8 {
        return r.step(.{ .minus = m.up, .plus = m.down }, .{ .minus = m.up_held, .plus = m.down_held }, dt);
    }

    pub fn horizontal(r: *Repeat, m: MenuInput, dt: f32) i8 {
        return r.step(.{ .minus = m.left, .plus = m.right }, .{ .minus = m.left_held, .plus = m.right_held }, dt);
    }
};

const Keys = []const rl.KeyboardKey;
pub const direction_keys = struct {
    pub const up: Keys = &.{ .up, .w };
    pub const down: Keys = &.{ .down, .s };
    pub const left: Keys = &.{ .left, .a };
    pub const right: Keys = &.{ .right, .d };

    pub fn arrow(keys: Keys) Keys {
        return keys[0..1];
    }

    pub fn letter(keys: Keys) Keys {
        return keys[1..];
    }
};
fn glyphPair(comptime first: [:0]const u8, comptime second: [:0]const u8) [:0]const u8 {
    return comptime first ++ " " ++ second;
}
pub const arrow_glyphs = struct {
    pub const vertical = pair(direction_keys.up, direction_keys.down);
    pub const horizontal = pair(direction_keys.left, direction_keys.right);

    fn pair(comptime first: Keys, comptime second: Keys) [:0]const u8 {
        return glyphPair(keyGlyph(direction_keys.arrow(first)[0]), keyGlyph(direction_keys.arrow(second)[0]));
    }
};
pub const dpad_glyphs = struct {
    pub const vertical = glyphPair(buttonGlyph(.@"D-pad up"), buttonGlyph(.@"D-pad down"));
    pub const horizontal = glyphPair(buttonGlyph(.@"D-pad left"), buttonGlyph(.@"D-pad right"));
};
pub const direction_glyphs: [:0]const u8 = blk: {
    var glyphs: [:0]const u8 = "";
    for ([_]Keys{ direction_keys.up, direction_keys.left, direction_keys.down, direction_keys.right }) |keys| {
        glyphs = glyphs ++ keyGlyph(direction_keys.letter(keys)[0]);
    }
    break :blk glyphs;
};
const shift_keys: Keys = &.{ .left_shift, .right_shift };

fn anyDown(keys: Keys) bool {
    for (keys) |key| if (rl.isKeyDown(key)) return true;
    return false;
}

pub fn ctrlDown() bool {
    return anyDown(&.{ .left_control, .right_control });
}

pub fn shiftDown() bool {
    return anyDown(shift_keys);
}

pub fn altDown() bool {
    return anyDown(&.{ .left_alt, .right_alt });
}

fn anyPressed(keys: Keys) bool {
    for (keys) |key| if (rl.isKeyPressed(key)) return true;
    return false;
}

pub fn pressedOrRepeat(key: rl.KeyboardKey) bool {
    return rl.isKeyPressed(key) or rl.isKeyPressedRepeat(key);
}

fn anyMenuPressed(keys: Keys) bool {
    for (keys) |key| {
        if (pressedOrRepeat(key)) return true;
    }
    return false;
}

pub fn keyAxis(pos: Keys, neg: Keys) f32 {
    var total: f32 = 0;
    for (pos) |key| total += @floatFromInt(@intFromBool(rl.isKeyDown(key)));
    for (neg) |key| total -= @floatFromInt(@intFromBool(rl.isKeyDown(key)));
    return std.math.clamp(total, -1, 1);
}

const menu_presses = blk: {
    const read_elsewhere = .{ "coarse", "help", "mouse_moved", "mouse_pressed", "mouse_down", "mouse_released", "backspace_only" };
    var names: []const [:0]const u8 = &.{};
    for (std.meta.fields(MenuInput)) |field| {
        if (listed(read_elsewhere, field.name) or listed(directions, field.name)) continue;
        if (std.mem.endsWith(u8, field.name, "_held") and listed(directions, field.name[0 .. field.name.len - "_held".len])) continue;
        if (!@hasDecl(bindings, field.name)) @compileError("Missing menu binding " ++ field.name);
        names = names ++ .{field.name};
    }
    break :blk names[0..names.len].*;
};

fn listed(comptime names: anytype, comptime name: []const u8) bool {
    inline for (names) |n| if (std.mem.eql(u8, n, name)) return true;
    return false;
}
const frame_presses = .{ "advance", "restart" };

pub const action_bindings = blk: {
    const order = [_]hero_action.Input.Field{
        .attack, .heavy,    .swap_weapon, .swap_left, .guard,       .parry,
        .roll,   .use_item, .cycle_item,  .interact,  .toggle_lock, .switch_part,
    };
    var list: [order.len]struct { field: hero_action.Input.Field, binding: Binding, held: bool } = undefined;
    var seen = std.EnumSet(hero_action.Input.Field).initEmpty();
    for (order, &list) |field, *entry| {
        if (seen.contains(field)) @compileError("Duplicate action binding " ++ @tagName(field));
        seen.insert(field);
        entry.* = .{ .field = field, .binding = @field(bindings, @tagName(field)), .held = field == .guard };
    }
    for (std.meta.fields(hero_action.Input)) |field| {
        if (field.type != bool) continue;
        const action = @field(hero_action.Input.Field, field.name);
        switch (action) {
            .run, .heavy_held, .first_item, .guard_pressed, .guard_aim_from_move => {},
            else => if (!seen.contains(action)) @compileError("Missing action binding " ++ field.name),
        }
    }
    break :blk list;
};

fn desktopActions(input: *hero_action.Input, shift: bool) void {
    inline for (action_bindings) |a| {
        const key = if (a.held) rl.isKeyDown(a.binding.key) else rl.isKeyPressed(a.binding.key);
        const mouse = if (a.held) a.binding.mouseDown() else a.binding.mousePressed(shift);
        @field(input, @tagName(a.field)) = key or mouse;
    }
}
pub const directions = .{ "up", "down", "left", "right" };

fn desktopDirections(m: *MenuInput, editing: bool, pressed: anytype, down: anytype) void {
    inline for (directions) |d| {
        const bound = @field(direction_keys, d);
        const keys: Keys = if (editing) &.{} else bound;
        @field(m, d) = pressed(keys);
        @field(m, d ++ "_held") = down(keys);
    }
}

fn desktopMenuPresses(menu: *MenuInput, mode: struct { editing: bool, ctrl: bool }, pressed: anytype) void {
    inline for (menu_presses) |name| {
        const key = @field(bindings, name).key;
        const copying = mode.editing and mode.ctrl and key == @import("editor_input.zig").keys.get(.copy).key;
        @field(menu, name) = !copying and pressed(key);
    }
}

fn holdToRun(held: *bool, input: *hero_action.Input, dodge: struct { down: bool, playing: bool }) void {
    input.roll = dodge.playing and input.roll;
    held.* = dodge.playing and dodge.down and (held.* or input.roll);
    input.run = held.*;
}

pub const Controls = struct {
    sprint_held: bool = false,
    key_sprint: bool = false,
    belt_hold: ?f32 = null,
    parry_mouse: bool = false,
    guard_mouse: bool = false,
    flick_ready: bool = false,
    previous: ?xi.Sample = null,
    discover: f32 = 0,
    motors: ?xi.Vibration = null,
    write_motors: *const fn (u32, xi.Vibration) bool = xi.vibrate,
    generic: ?i32 = null,
    guard_needs_release: bool = false,
    heavy_needs_release: bool = false,
    tree_needs_release: bool = false,
    heavy_mouse: bool = false,
    guard_was_down: bool = false,
    using_pad: bool = false,
    nav_x: i8 = 0,
    nav_y: i8 = 0,

    fn acceptsActions(g: *const sim.Game) bool {
        return g.acceptsPlayInput() and !g.tutorialPauses();
    }

    pub fn read(c: *Controls, dt: f32, g: *const sim.Game, camera: rl.Camera3D, settings: *const Settings, size: rl.Vector2, screen: struct { in_game: bool, editing: bool }) Frame {
        const playing = screen.in_game and acceptsActions(g);
        const shift = shiftDown();
        const mouse_light = bindings.attack.mousePressed(shift);
        const mouse_heavy = bindings.heavy.mousePressed(shift);
        const mouse_guard = bindings.guard.mouseDown();
        const mouse_delta = rl.getMouseDelta();
        const wheel = rl.getMouseWheelMove();
        var frame = Frame{
            .dialogue = DialogueInput.read(),
            .right_mouse = .{
                .pressed = rl.isMouseButtonPressed(.right),
                .down = rl.isMouseButtonDown(.right),
                .released = rl.isMouseButtonReleased(.right),
            },
            .pointer = rl.getMousePosition(),
            .mouse_delta = mouse_delta,
            .wheel = wheel,
            .tree_keys = .init(
                @floatFromInt((Axis{ .minus = anyMenuPressed(direction_keys.left), .plus = anyMenuPressed(direction_keys.right) }).step()),
                @floatFromInt((Axis{ .minus = anyMenuPressed(direction_keys.up), .plus = anyMenuPressed(direction_keys.down) }).step()),
            ),
            .input = .{
                .move = v(keyAxis(direction_keys.right, direction_keys.left), 0, keyAxis(direction_keys.down, direction_keys.up)),
                .cycle_target = (Axis{ .minus = rl.isKeyPressed(bindings.target.previous_key) or wheel > 0, .plus = rl.isKeyPressed(bindings.target.next_key) or wheel < 0 }).step(),
            },
            .menu = .{
                .coarse = shift,
                .help = rl.isKeyPressed(bindings.help.key),
                .mouse_moved = mouse_delta.x != 0 or mouse_delta.y != 0,
                .mouse_pressed = rl.isMouseButtonPressed(.left),
                .mouse_down = rl.isMouseButtonDown(.left),
                .mouse_released = rl.isMouseButtonReleased(.left),
            },
        };
        if (screen.in_game and g.script.wake != null) {
            frame.any_button = rl.getKeyPressed() != .null;
            inline for (comptime std.enums.values(rl.MouseButton)) |button| {
                frame.any_button = frame.any_button or rl.isMouseButtonPressed(button);
            }
        }
        desktopActions(&frame.input, shift);
        holdToRun(&c.key_sprint, &frame.input, .{ .down = rl.isKeyDown(bindings.roll.key), .playing = playing });
        const releasing_heavy = c.heavy_mouse and bindings.heavy.mouseReleased();
        const releasing_guard = playing and c.guard_mouse and bindings.guard.mouseReleased();
        const aim_right = c.rightMouse(.{ .down = mouse_guard, .parry_pressed = playing and bindings.parry.mousePressed(shift) });
        if (c.parry_mouse) frame.input.guard = rl.isKeyDown(bindings.guard.key);
        c.heavy_mouse = bindings.heavy.mouseDown() and (c.heavy_mouse or (playing and mouse_heavy));
        frame.input.heavy_held = rl.isKeyDown(bindings.heavy.key) or c.heavy_mouse;
        inline for (frame_presses) |name| @field(frame, name) = rl.isKeyPressed(@field(bindings, name).key);
        desktopDirections(&frame.menu, screen.editing, anyPressed, anyDown);
        desktopMenuPresses(&frame.menu, .{ .editing = screen.editing, .ctrl = ctrlDown() }, rl.isKeyPressed);
        const aim_mouse = mouse_light or mouse_heavy or aim_right or c.heavy_mouse or releasing_heavy;
        const riding = g.riding() and (!c.using_pad or frame.menu.mouse_moved);
        if (aim_mouse or releasing_guard or riding) {
            const ray = settings.rayAt(camera, frame.pointer, size);
            if (calc.heightHit(ray.position, ray.direction, if (riding) g.bowShelf().y else g.pos.y)) |p| {
                const aim = calc.dirXZ(g.pos, p);
                if (aim_mouse or riding) frame.input.aim = aim;
                if (releasing_guard) frame.input.guard_release_aim = aim;
            }
        }
        var pad = c.readPad(dt, Devices);
        c.runButton(&pad, playing);
        c.targetFlick(&pad, playing and g.target != null);
        frame = c.combine(frame, pad);
        c.beltButton(&frame.input, playing, rl.isKeyDown(bindings.cycle_item.key) or pad.cycle_down, dt);
        return frame;
    }

    fn beltButton(c: *Controls, input: *hero_action.Input, playing: bool, down: bool, dt: f32) void {
        const hold_time = 0.5;
        if (!playing) input.cycle_item = false;
        if (input.cycle_item) c.belt_hold = 0;
        if (!playing or !down) c.belt_hold = null;
        if (c.belt_hold) |*elapsed| {
            elapsed.* += dt;
            if (elapsed.* >= hold_time) {
                input.first_item = true;
                c.belt_hold = null;
            }
        }
    }

    fn rightMouse(c: *Controls, mouse: struct { down: bool, parry_pressed: bool = false }) bool {
        c.parry_mouse = mouse.down and (c.parry_mouse or mouse.parry_pressed);
        c.guard_mouse = mouse.down and !c.parry_mouse;
        return mouse.parry_pressed or c.guard_mouse;
    }

    fn runButton(c: *Controls, pad: *Frame, playing: bool) void {
        holdToRun(&c.sprint_held, &pad.input, .{ .down = pad.dodge_down, .playing = playing });
    }

    fn targetFlick(c: *Controls, pad: *Frame, locked: bool) void {
        const strength = calc.lengthXZ(pad.input.aim);
        if (strength < 0.32) {
            c.flick_ready = true;
        } else if (strength >= 0.72) {
            if (locked and c.flick_ready) pad.input.flick_target = calc.dirXZ(calc.zero, pad.input.aim);
            c.flick_ready = false;
        }
    }

    fn combine(c: *Controls, desktop: Frame, pad: Frame) Frame {
        var frame = desktop;
        if (active(pad)) c.using_pad = true else if (active(desktop)) c.using_pad = false;
        if (c.previous == null and c.generic == null) c.using_pad = false;
        if (pad.input.moving()) frame.input.move = pad.input.move;
        if (calc.lengthXZ(pad.input.aim) != 0) frame.input.aim = pad.input.aim;
        frame.right_stick_y = pad.input.aim.z;
        frame.right_stick_x = pad.input.aim.x;
        if (!c.tree_needs_release) frame.left_stick = .init(pad.input.move.x, pad.input.move.z);
        frame.tree_zoom = pad.tree_zoom;
        inline for (action_bindings) |binding| {
            const field = @tagName(binding.field);
            @field(frame.input, field) = @field(frame.input, field) or @field(pad.input, field);
        }
        frame.input.run = frame.input.run or pad.input.run;
        frame.input.heavy_held = frame.input.heavy_held or pad.input.heavy_held;
        frame.input.flick_target = pad.input.flick_target;
        frame.input.guard_pressed = frame.input.guard and !c.guard_was_down;
        c.guard_was_down = frame.input.guard;
        frame.any_button = frame.any_button or pad.any_button;
        inline for (std.meta.fields(MenuInput)) |field|
            @field(frame.menu, field.name) = @field(frame.menu, field.name) or @field(pad.menu, field.name);
        frame.menu.backspace_only = bindings.back.key == .backspace and desktop.menu.back and !pad.menu.back;
        inline for (frame_presses) |name| @field(frame, name) = @field(frame, name) or @field(pad, name);
        return frame;
    }

    fn readPad(c: *Controls, dt: f32, comptime devices: type) Frame {
        c.discover -= dt;
        const old = c.previous;
        const old_generic = c.generic;
        const keep_generic = if (old_generic) |slot| devices.available(slot) else false;
        const fallback = if (keep_generic) old_generic else if (old == null) genericSlot(devices.available) else null;
        if (old != null or (fallback != null and !keep_generic) or c.discover <= 0) {
            const preferred = if (old) |s| s.user else null;
            const current = devices.poll(preferred);
            c.discover = 0.75;
            const changed = c.selectNative(current);
            if (current) |s| {
                c.generic = null;
                const last = if (changed) s.pad else old.?.pad;
                return c.padFrame(nativeFrame(s.pad, last), changed);
            }
        }
        c.generic = if (old != null) genericSlot(devices.available) else fallback;
        if (c.generic) |slot| return c.padFrame(devices.generic(slot), old != null or slot != old_generic);
        c.sprint_held = false;
        return .{};
    }

    fn selectNative(c: *Controls, sample: ?xi.Sample) bool {
        const old_user = if (c.previous) |s| s.user else null;
        const user = if (sample) |s| s.user else null;
        if (old_user != user) {
            if (old_user) |slot| _ = c.write_motors(slot, .{});
            c.motors = null;
        }
        c.previous = sample;
        return old_user != user;
    }

    fn padFrame(c: *Controls, sampled: Frame, changed: bool) Frame {
        var result = sampled;
        if (changed) {
            c.flick_ready = false;
            c.sprint_held = false;
            c.nav_x = 0;
            c.nav_y = 0;
            // A held button on a newly selected device has no observed press.
            result = .{ .input = .{ .move = sampled.input.move, .aim = sampled.input.aim } };
            c.guard_needs_release = sampled.input.guard;
            c.heavy_needs_release = sampled.input.heavy_held;
            c.tree_needs_release = calc.lengthXZ(sampled.input.move) >= tree_stick.press;
        }
        if (c.tree_needs_release and calc.lengthXZ(sampled.input.move) < tree_stick.release) c.tree_needs_release = false;
        if (!sampled.input.guard) c.guard_needs_release = false;
        if (c.guard_needs_release) result.input.guard = false;
        if (!sampled.input.heavy_held) c.heavy_needs_release = false;
        if (c.heavy_needs_release) result.input.heavy_held = false;
        const x = navStep(&c.nav_x, sampled.input.move.x);
        const y = navStep(&c.nav_y, sampled.input.move.z);
        if (!changed) {
            const edges = .{ .up = y < 0, .down = y > 0, .left = x < 0, .right = x > 0 };
            const holds = .{ .up = c.nav_y < 0, .down = c.nav_y > 0, .left = c.nav_x < 0, .right = c.nav_x > 0 };
            inline for (directions) |d| {
                @field(result.menu, d) = @field(result.menu, d) or @field(edges, d);
                @field(result.menu, d ++ "_held") = @field(result.menu, d ++ "_held") or @field(holds, d);
            }
        }
        return result;
    }

    pub fn rumble(c: *Controls, low: f32, high: f32) void {
        const controller = c.previous orelse return;
        const next = xi.Vibration{ .left = motorSpeed(low), .right = motorSpeed(high) };
        if (c.motors) |last| if (std.meta.eql(last, next)) return;
        if (c.write_motors(controller.user, next)) c.motors = next;
    }
    pub fn stop(c: *Controls) void {
        c.rumble(0, 0);
    }
};

fn motorSpeed(level: f32) u16 {
    return @intFromFloat(std.math.clamp(level, 0, 1) * 65535);
}
fn active(f: Frame) bool {
    const i = f.input;
    inline for (std.meta.fields(MenuInput)) |field| if (@field(f.menu, field.name)) return true;
    inline for (action_bindings) |binding| if (@field(i, @tagName(binding.field))) return true;
    inline for (frame_presses) |name| if (@field(f, name)) return true;
    return f.dialogue.active() or f.wheel != 0 or i.heavy_held or i.cycle_target != 0 or i.moving() or calc.lengthXZ(i.aim) > 0;
}

test "every play action has its own key and a held dodge key runs" {
    const keys = comptime blk: {
        var list: []const rl.KeyboardKey = &.{ bindings.target.next_key, bindings.target.previous_key, bindings.advance.key };
        for (action_bindings) |a| list = list ++ .{a.binding.key};
        break :blk list;
    };
    inline for (keys, 0..) |key, i| inline for (keys[i + 1 ..]) |other| try std.testing.expect(key != other);
    var held = false;
    var input = hero_action.Input{ .roll = true };
    holdToRun(&held, &input, .{ .down = true, .playing = true });
    try std.testing.expect(input.roll and input.run);
    input = .{};
    holdToRun(&held, &input, .{ .down = true, .playing = true });
    try std.testing.expect(!input.roll and input.run);
    input = .{};
    holdToRun(&held, &input, .{ .down = false, .playing = true });
    try std.testing.expect(!input.run);
    input = .{ .roll = true };
    holdToRun(&held, &input, .{ .down = true, .playing = false });
    try std.testing.expect(!input.roll and !input.run);
}

test "each dialogue choice key shows its choice number" {
    inline for (DialogueInput.choice_keys, 1..) |key, number| {
        try std.testing.expectEqualStrings(prompts.cap(std.fmt.comptimePrint("{d}", .{number})), keyGlyph(key));
    }
}

test "a keyboard dialogue shortcut switches prompts from the idle controller" {
    var c = Controls{ .generic = 0, .using_pad = true };
    const frame = c.combine(.{ .dialogue = .{ .choice = 0 } }, .{});
    try std.testing.expect(!c.using_pad);
    try std.testing.expectEqual(@as(?usize, 0), frame.dialogue.choice);
}
fn navStep(previous: *i8, value: f32) i8 {
    const held = (previous.* == 1 and value >= 0.3) or (previous.* == -1 and value <= -0.3);
    const next: i8 = if (value > 0.58) 1 else if (value < -0.58) -1 else if (held) previous.* else 0;
    const edge: i8 = if (previous.* != next) next else 0;
    previous.* = next;
    return edge;
}
fn axis(n: i16) f32 {
    return @as(f32, @floatFromInt(n)) / 32768;
}
fn padButtons(move: V, aim: V, buttons: anytype) Frame {
    var frame = Frame{
        .input = .{ .move = move, .aim = aim },
        .dodge_down = buttons.down(bindings.roll.button),
        .cycle_down = buttons.down(bindings.cycle_item.button),
        .tree_zoom = (Axis{ .minus = buttons.down(.@"D-pad down"), .plus = buttons.down(.@"D-pad up") }).step(),
        .menu = .{ .coarse = buttons.down(bindings.coarse.button) },
    };
    inline for (comptime std.enums.values(Button)) |button| {
        frame.any_button = frame.any_button or buttons.pressed(button);
    }
    inline for (action_bindings) |a| @field(frame.input, @tagName(a.field)) = if (a.held) buttons.down(a.binding.button) else buttons.pressed(a.binding.button);
    frame.input.heavy_held = buttons.down(bindings.heavy.button);
    inline for (frame_presses) |name| @field(frame, name) = buttons.pressed(@field(bindings, name).button);
    inline for (directions) |d| {
        @field(frame.menu, d) = buttons.pressed(@field(Button, "D-pad " ++ d));
        @field(frame.menu, d ++ "_held") = buttons.down(@field(Button, "D-pad " ++ d));
    }
    inline for (menu_presses) |name| @field(frame.menu, name) = buttons.pressed(@field(bindings, name).button);
    return frame;
}

const NativeButtons = struct {
    current: xi.Gamepad,
    last: xi.Gamepad,
    fn down(s: NativeButtons, b: Button) bool {
        return b.held(s.current);
    }
    fn pressed(s: NativeButtons, b: Button) bool {
        return s.down(b) and !b.held(s.last);
    }
};
fn nativeFrame(p: xi.Gamepad, last: xi.Gamepad) Frame {
    return padButtons(
        stick(axis(p.left_x), -axis(p.left_y), left_deadzone),
        stick(axis(p.right_x), -axis(p.right_y), right_deadzone),
        NativeButtons{ .current = p, .last = last },
    );
}
const Glfw = struct {
    extern "c" fn glfwJoystickIsGamepad(slot: c_int) c_int;
    extern "c" fn glfwGetJoystickUserPointer(slot: c_int) ?*const anyopaque;
    extern "c" fn glfwSetJoystickUserPointer(slot: c_int, pointer: ?*const anyopaque) void;
};
var mapping_markers = [2]u8{ 0, 1 };
const raw_marker: *const anyopaque = &mapping_markers[0];
const mapped_marker: *const anyopaque = &mapping_markers[1];
const Devices = struct {
    const available = mappedPadAvailable;
    const generic = genericFrame;
    const poll = xi.poll;
};
fn mappedPadAvailable(slot: i32) bool {
    return rl.isGamepadAvailable(slot) and connectionMapped(slot, Glfw);
}
fn connectionMapped(slot: i32, comptime api: type) bool {
    // GLFW clears the user pointer on disconnect. Its mapping query polls the driver.
    const marker = api.glfwGetJoystickUserPointer(slot);
    if (marker == raw_marker) return false;
    if (marker == mapped_marker) return true;
    const mapped = api.glfwJoystickIsGamepad(slot) != 0;
    if (marker == null) api.glfwSetJoystickUserPointer(slot, if (mapped) mapped_marker else raw_marker);
    return mapped;
}
// raylib's pinned desktop configuration exposes four gamepad slots.
const gamepad_slots = 4;

fn genericSlot(available: anytype) ?i32 {
    for (0..gamepad_slots) |i| {
        const slot: i32 = @intCast(i);
        if (available(slot)) return slot;
    }
    return null;
}
const RaylibButtons = struct {
    slot: i32,
    fn down(s: RaylibButtons, b: Button) bool {
        return rl.isGamepadButtonDown(s.slot, b.raylibButton());
    }
    fn pressed(s: RaylibButtons, b: Button) bool {
        return rl.isGamepadButtonPressed(s.slot, b.raylibButton());
    }
};
fn genericFrame(slot: i32) Frame {
    return padButtons(
        stick(rl.getGamepadAxisMovement(slot, .left_x), rl.getGamepadAxisMovement(slot, .left_y), left_deadzone),
        stick(rl.getGamepadAxisMovement(slot, .right_x), rl.getGamepadAxisMovement(slot, .right_y), right_deadzone),
        RaylibButtons{ .slot = slot },
    );
}

test "controller edges, trigger threshold, and both motors" {
    const idle = std.mem.zeroes(xi.Gamepad);
    var p = idle;
    p.buttons = @intFromEnum(bindings.attack.button) | @intFromEnum(bindings.guard.button);
    p.right_trigger = 190;
    p.left_trigger = 127;
    p.left_y = 32767;
    const f = nativeFrame(p, idle).input;
    try std.testing.expect(f.attack and f.guard and f.heavy and f.heavy_held and !f.parry and f.move.z < -0.99);
    p.left_trigger = 128;
    try std.testing.expect(nativeFrame(p, idle).input.parry);
    const held = nativeFrame(p, p).input;
    try std.testing.expect(held.guard and held.heavy_held and !held.heavy and !held.attack and !held.parry);
    try std.testing.expect(!nativeFrame(idle, p).input.heavy_held);
    try std.testing.expect(nativeFrame(p, idle).menu.model);
    try std.testing.expect(!nativeFrame(p, p).menu.model);
    p.buttons = @intFromEnum(Button.L3);
    try std.testing.expect(nativeFrame(p, idle).input.switch_part);
    try std.testing.expect(!nativeFrame(p, p).input.switch_part);
    p.buttons = @intFromEnum(bindings.swap_weapon.button);
    const swap = nativeFrame(p, idle);
    try std.testing.expect(swap.input.swap_weapon and swap.input.cycle_target == 0 and swap.menu.right);
    try std.testing.expect(!nativeFrame(p, p).input.swap_weapon);
    p.buttons = @intFromEnum(Button.@"D-pad left");
    const left = nativeFrame(p, idle);
    try std.testing.expect(left.input.swap_left and !left.input.swap_weapon and left.input.cycle_target == 0);
    try std.testing.expect(!nativeFrame(p, p).input.swap_left);
    p.buttons = @intFromEnum(Button.@"D-pad down");
    const flask = nativeFrame(p, idle);
    try std.testing.expect(flask.input.cycle_item and flask.menu.down and flask.input.cycle_target == 0);
    try std.testing.expect(!nativeFrame(p, p).input.cycle_item);
    p.buttons = @intFromEnum(Button.X);
    try std.testing.expect(nativeFrame(p, idle).input.use_item and !nativeFrame(p, p).input.use_item);
    inline for (.{ Button.LB, Button.RB }, .{ "page_left", "page_right" }) |bumper, page| {
        p.buttons = @intFromEnum(bumper);
        try std.testing.expect(@field(nativeFrame(p, idle).menu, page) and !@field(nativeFrame(p, p).menu, page));
    }
    try std.testing.expectEqual(@as(u16, 65535), motorSpeed(1));
    try std.testing.expectEqual(@as(u16, 0), motorSpeed(0));
}

test "holding the cycle binding selects the first belt item once and menus break the hold" {
    var c = Controls{};
    var input = hero_action.Input{ .cycle_item = true };
    c.beltButton(&input, true, true, 0.25);
    try std.testing.expect(input.cycle_item and !input.first_item);
    input = .{};
    c.beltButton(&input, true, true, 0.25);
    try std.testing.expect(input.first_item and !input.cycle_item);
    input = .{};
    c.beltButton(&input, true, true, 1);
    try std.testing.expect(!input.first_item);
    input.cycle_item = true;
    c.beltButton(&input, false, true, 0.1);
    c.beltButton(&input, true, true, 1);
    try std.testing.expect(!input.first_item and !input.cycle_item);
}

test "menu stick navigation requires a fresh tilt and controller buttons use press edges" {
    var c = Controls{};
    const tilted = Frame{ .input = .{ .move = v(0, 0, 0.80) } };
    try std.testing.expect(!c.padFrame(tilted, true).menu.down);
    try std.testing.expect(!c.padFrame(tilted, false).menu.down);
    _ = c.padFrame(.{}, false);
    try std.testing.expect(c.padFrame(tilted, false).menu.down);
    try std.testing.expect(!c.padFrame(tilted, false).menu.down);

    const idle = std.mem.zeroes(xi.Gamepad);
    var p = idle;
    p.buttons = @intFromEnum(Button.Select) | @intFromEnum(Button.A) | @intFromEnum(Button.@"D-pad left");
    const first = nativeFrame(p, idle);
    try std.testing.expect(first.menu.pause and first.menu.confirm and first.menu.left and !first.menu.back and !first.menu.tome);
    try std.testing.expect(!first.input.use_item);
    const held = nativeFrame(p, p);
    try std.testing.expect(!held.menu.pause and !held.menu.confirm and !held.menu.left);
    p.buttons = @intFromEnum(Button.Start);
    const tome = nativeFrame(p, idle).menu;
    try std.testing.expect(tome.tome and !tome.pause);
    try std.testing.expect(!nativeFrame(p, p).menu.tome);
    try std.testing.expectEqual(rl.GamepadButton.middle_left, Button.Select.raylibButton());
    try std.testing.expectEqual(rl.GamepadButton.middle_right, Button.Start.raylibButton());
}

test "editor directions stay with the camera until a list takes the arrows" {
    const Keyboard = struct {
        fn pressed(keys: Keys) bool {
            return std.mem.indexOfScalar(rl.KeyboardKey, keys, .w) != null or std.mem.indexOfScalar(rl.KeyboardKey, keys, .up) != null;
        }
        fn down(keys: Keys) bool {
            return pressed(keys);
        }
    };
    var desktop = Frame{};
    desktopDirections(&desktop.menu, false, Keyboard.pressed, Keyboard.down);
    try std.testing.expect(desktop.menu.up and desktop.menu.up_held);
    desktopDirections(&desktop.menu, true, Keyboard.pressed, Keyboard.down);
    try std.testing.expect(!desktop.menu.up and !desktop.menu.up_held);
    const list = desktop.menu.withArrows(Keyboard.pressed, Keyboard.down);
    try std.testing.expect(list.up and list.up_held and !list.down);
    var c = Controls{};
    const combined = c.combine(desktop, .{ .menu = .{ .up = true } });
    try std.testing.expect(combined.menu.up);
}

test "editor text keeps Backspace without swallowing Escape or controller Back" {
    var controls = Controls{};
    var desktop = Frame{ .menu = .{ .back = true } };
    const typing = controls.combine(desktop, .{}).menu;
    try std.testing.expect(typing.backRequested() and !typing.cancelEditing());
    try std.testing.expect(controls.combine(desktop, .{ .menu = .{ .back = true } }).menu.cancelEditing());
    desktop.menu.pause = true;
    try std.testing.expect(controls.combine(desktop, .{}).menu.cancelEditing());
}

test "the editor copy chord leaves panel switching to a plain key or a controller" {
    const Keyboard = struct {
        fn pressed(key: rl.KeyboardKey) bool {
            return key == bindings.panel.key;
        }
    };
    var desktop = Frame{};
    desktopMenuPresses(&desktop.menu, .{ .editing = true, .ctrl = false }, Keyboard.pressed);
    try std.testing.expect(desktop.menu.panel);
    desktopMenuPresses(&desktop.menu, .{ .editing = true, .ctrl = true }, Keyboard.pressed);
    try std.testing.expect(!desktop.menu.panel);
    var controls = Controls{};
    try std.testing.expect(controls.combine(desktop, .{ .menu = .{ .panel = true } }).menu.panel);
}

test "shift right click aims the left strike once without starting a guard" {
    var c = Controls{};
    try std.testing.expect(c.rightMouse(.{ .down = true, .parry_pressed = true }));
    try std.testing.expect(!c.guard_mouse);
    try std.testing.expect(!c.rightMouse(.{ .down = true }));
    try std.testing.expect(!c.guard_mouse);
    try std.testing.expect(!c.rightMouse(.{ .down = false }));
    try std.testing.expect(c.rightMouse(.{ .down = true }) and c.guard_mouse);
    try std.testing.expect(c.rightMouse(.{ .down = true }) and c.guard_mouse);
}

test "overlapping guard bindings require a full release before the next guard edge" {
    var c = Controls{};
    for ([_]struct { keyboard_or_mouse: bool, pad: bool, pressed: bool }{
        .{ .keyboard_or_mouse = true, .pad = false, .pressed = true },
        .{ .keyboard_or_mouse = true, .pad = true, .pressed = false },
        .{ .keyboard_or_mouse = false, .pad = true, .pressed = false },
        .{ .keyboard_or_mouse = true, .pad = true, .pressed = false },
        .{ .keyboard_or_mouse = false, .pad = false, .pressed = false },
        .{ .keyboard_or_mouse = false, .pad = true, .pressed = true },
    }) |sample| {
        const input = c.combine(.{ .input = .{ .guard = sample.keyboard_or_mouse } }, .{ .input = .{ .guard = sample.pad } }).input;
        try std.testing.expectEqual(sample.keyboard_or_mouse or sample.pad, input.guard);
        try std.testing.expectEqual(sample.pressed, input.guard_pressed);
    }
}

test "moving the stick across center releases the old menu direction" {
    var c = Controls{};
    const right = Frame{ .input = .{ .move = v(0.8, 0, 0) } };
    const partly_left = Frame{ .input = .{ .move = v(-0.4, 0, 0) } };
    const left = Frame{ .input = .{ .move = v(-0.8, 0, 0) } };
    try std.testing.expect(c.padFrame(right, false).menu.right);
    const menu_input = c.padFrame(partly_left, false).menu;
    try std.testing.expect(!menu_input.right_held and !menu_input.left_held);
    try std.testing.expect(c.padFrame(left, false).menu.left);
    _ = c.padFrame(partly_left, true);
    try std.testing.expect(!c.padFrame(partly_left, false).menu.left_held);
}

test "controller handoff keeps walking but waits for a fresh tilt to navigate the skill tree" {
    var c = Controls{};
    const tilted = Frame{ .input = .{ .move = v(0.8, 0, -0.6) } };
    for ([_]bool{ true, false }) |changed| {
        const frame = c.combine(.{}, c.padFrame(tilted, changed));
        try std.testing.expectEqual(tilted.input.move, frame.input.move);
        try std.testing.expectEqual(rl.Vector2.init(0, 0), frame.left_stick);
    }
    const centered = Frame{ .input = .{ .move = v(0.1, 0, 0) } };
    for ([_]bool{ false, true }) |changed| {
        _ = c.padFrame(centered, changed);
        const fresh = c.combine(.{}, c.padFrame(tilted, false));
        try std.testing.expectEqual(rl.Vector2.init(0.8, -0.6), fresh.left_stick);
    }
}

test "generic discovery and a handoff with held buttons" {
    const Pads = struct {
        fn available(slot: i32) bool {
            return slot == 2;
        }
    };
    try std.testing.expectEqual(@as(?i32, 2), genericSlot(Pads.available));
    var c = Controls{};
    const held = Frame{ .input = .{ .move = v(1, 0, 0), .attack = true, .guard = true, .heavy_held = true }, .menu = .{ .pause = true } };
    const first = c.padFrame(held, true);
    try std.testing.expect(!first.input.attack and !first.input.guard and !first.input.heavy_held and !first.menu.pause and !first.menu.right and first.input.move.x == 1);
    const suppressed = c.padFrame(.{ .input = .{ .guard = true, .heavy_held = true } }, false);
    try std.testing.expect(!suppressed.input.guard and !suppressed.input.heavy_held);
    _ = c.padFrame(.{}, false);
    const fresh = c.padFrame(held, false);
    try std.testing.expect(fresh.input.guard and fresh.input.attack and fresh.input.heavy_held and fresh.menu.pause);
}

test "a joystick mapping is checked once per connection and leaves a foreign pointer alone" {
    const Device = struct {
        var marker: ?*const anyopaque = null;
        var mapped: bool = false;
        var queries: usize = 0;
        fn glfwGetJoystickUserPointer(_: i32) ?*const anyopaque {
            return marker;
        }
        fn glfwSetJoystickUserPointer(_: i32, value: ?*const anyopaque) void {
            marker = value;
        }
        fn glfwJoystickIsGamepad(_: i32) c_int {
            queries += 1;
            return @intFromBool(mapped);
        }
    };
    for ([_]bool{ false, true }) |mapped| {
        Device.marker = null;
        Device.mapped = mapped;
        Device.queries = 0;
        for (0..60) |_| try std.testing.expectEqual(mapped, connectionMapped(2, Device));
        try std.testing.expectEqual(@as(usize, 1), Device.queries);
    }
    var foreign: u8 = 0;
    Device.marker = &foreign;
    try std.testing.expect(connectionMapped(2, Device));
    try std.testing.expectEqual(@as(?*const anyopaque, &foreign), Device.marker);
}

test "native motor cache belongs to the selected user even when unplug stops fail" {
    const Device = struct {
        fn gone(_: u32, _: xi.Vibration) bool {
            return false;
        }
    };
    const pad = std.mem.zeroes(xi.Gamepad);
    var c = Controls{ .previous = .{ .user = 0, .pad = pad }, .motors = .{ .left = 321 }, .write_motors = Device.gone };
    try std.testing.expect(!c.selectNative(.{ .user = 0, .pad = pad }));
    try std.testing.expect(c.motors.?.left == 321);
    try std.testing.expect(c.selectNative(.{ .user = 2, .pad = pad }));
    try std.testing.expect(c.motors == null and c.previous.?.user == 2);
}

test "a transient native disconnect recovers rumble while the fallback stays connected" {
    const Mock = struct {
        var native: ?xi.Sample = null;
        var polls: usize = 0;
        fn poll(_: ?u32) ?xi.Sample {
            polls += 1;
            return native;
        }
        fn available(slot: i32) bool {
            return slot == 2;
        }
        fn generic(_: i32) Frame {
            return .{ .input = .{ .move = v(0, 0, 1) } };
        }
        fn vibrate(_: u32, _: xi.Vibration) bool {
            return false;
        }
    };
    var p = std.mem.zeroes(xi.Gamepad);
    p.buttons = @intFromEnum(bindings.attack.button);
    var c = Controls{ .previous = .{ .user = 1, .pad = p }, .write_motors = Mock.vibrate };
    Mock.native = null;
    Mock.polls = 0;
    _ = c.readPad(0.01, Mock);
    try std.testing.expect(c.generic == 2 and c.previous == null);
    Mock.native = .{ .user = 1, .pad = p };
    try std.testing.expect(c.readPad(0.12, Mock).input.move.z == 1);
    try std.testing.expectEqual(@as(usize, 1), Mock.polls);
    const recovered = c.readPad(0.65, Mock);
    try std.testing.expect(c.previous.?.user == 1 and c.generic == null and !recovered.input.attack);
    try std.testing.expectEqual(@as(usize, 2), Mock.polls);
}

test "controller-only menu and combat drive the selected XInput motors through impact and shutdown" {
    const area = try arena.testArena();
    defer area.destroy();
    const Pad = struct {
        const user: u32 = 2;
        var connected: bool = true;
        var raw: xi.Gamepad = std.mem.zeroes(xi.Gamepad);
        var writes: usize = 0;
        var last_user: u32 = 0;
        var last: xi.Vibration = .{};

        fn poll(_: ?u32) ?xi.Sample {
            return if (connected) .{ .user = user, .pad = raw } else null;
        }
        fn available(_: i32) bool {
            return !connected;
        }
        fn generic(_: i32) Frame {
            return .{};
        }
        fn record(slot: u32, speed: xi.Vibration) bool {
            writes += 1;
            last_user = slot;
            last = speed;
            return connected and slot == user;
        }
        fn sample(c: *Controls, buttons: u16, trigger: u8) Frame {
            raw.buttons = buttons;
            raw.right_trigger = trigger;
            const pad = c.readPad(sim_time.tick, @This());
            return c.combine(.{}, pad);
        }
        fn expectMotors(left: u16, right: u16) !void {
            try std.testing.expectEqual(user, last_user);
            try std.testing.expectEqual(xi.Vibration{ .left = left, .right = right }, last);
        }
        fn expectFelt(game: *const sim.Game) !void {
            try std.testing.expect(game.feel.motor_low > 0 or game.feel.motor_high > 0);
            try expectMotors(motorSpeed(game.feel.motor_low), motorSpeed(game.feel.motor_high));
        }
    };
    Pad.connected = true;
    Pad.raw = std.mem.zeroes(xi.Gamepad);
    Pad.writes = 0;
    var c = Controls{ .write_motors = Pad.record };
    var ui = @import("menu.zig").State{};
    const mouse = rl.Vector2.init(0, 0);
    const size = rl.Vector2.init(1280, 720);
    const confirm = @intFromEnum(bindings.confirm.button);
    const back = @intFromEnum(bindings.back.button);
    const up = @intFromEnum(Button.@"D-pad up");
    const down = @intFromEnum(Button.@"D-pad down");
    const right = @intFromEnum(Button.@"D-pad right");
    for ([_]u16{ confirm, up, 0, up, 0, up, confirm, down, confirm, down, 0, down, right, back, 0, back, up, 0, up, 0, up, confirm, back, up, 0, confirm, 0, confirm }) |buttons| {
        const frame = Pad.sample(&c, buttons, 0);
        try std.testing.expect(!ui.update(frame.menu, true, mouse, size, sim_time.tick));
    }
    try std.testing.expect(ui.screen == .slots and ui.filter.preset == .default);
    try std.testing.expect(!std.meta.eql(@import("retro.zig").Settings.fromPreset(.default), ui.filter));
    try std.testing.expect(ui.launch != null and ui.launch.? == .start_empty and ui.launch.?.start_empty == .one);
    ui.launch = null;
    ui.screen = .playing;

    var g = @import("game_fixture.zig").duel(area);
    defer g.deinit();
    g.traveler.fragments = 0;
    Pad.raw.right_y = 32767;
    g.foes[0].timer = 10 * sim_time.tick;
    Pad.raw.left_trigger = 255;
    for (0..11) |_| {
        g.update(Pad.sample(&c, 0, 0).input, area);
        if (g.feel.feedback == .parry) break;
    }
    try std.testing.expectEqual(.parry, g.feel.feedback);
    c.rumble(g.feel.motor_low, g.feel.motor_high);
    try Pad.expectFelt(&g);
    const peak = Pad.last;
    const peak_writes = Pad.writes;
    c.rumble(g.feel.motor_low, g.feel.motor_high);
    try std.testing.expectEqual(peak_writes, Pad.writes);
    g.update(Pad.sample(&c, 0, 0).input, area);
    c.rumble(g.feel.motor_low, g.feel.motor_high);
    try Pad.expectFelt(&g);
    try std.testing.expect(Pad.last.left < peak.left and Pad.last.right < peak.right);

    _ = ui.update(Pad.sample(&c, @intFromEnum(bindings.pause.button), 0).menu, true, mouse, size, sim_time.tick);
    try std.testing.expectEqual(.paused, ui.screen);
    c.stop();
    try Pad.expectMotors(0, 0);
    _ = ui.update(Pad.sample(&c, back, 0).menu, true, mouse, size, sim_time.tick);
    try std.testing.expectEqual(.playing, ui.screen);
    while (g.current.action == .parry) g.update(Pad.sample(&c, 0, 0).input, area);
    for (0..100) |_| {
        g.update(Pad.sample(&c, 0, 255).input, area);
        c.rumble(g.feel.motor_low, g.feel.motor_high);
        if (g.feel.feedback == .heavy_hit) break;
    }
    try std.testing.expect(g.foes[0].hp == 0 and g.feel.feedback == .heavy_hit);
    try Pad.expectFelt(&g);

    Pad.connected = false;
    _ = c.readPad(sim_time.tick, Pad);
    try Pad.expectMotors(0, 0);
    const stopped = Pad.writes;
    c.rumble(g.feel.motor_low, g.feel.motor_high);
    try std.testing.expect(c.generic != null and Pad.writes == stopped);

    Pad.connected = true;
    _ = c.readPad(0.8, Pad);
    {
        defer c.stop();
        c.rumble(g.feel.motor_low, g.feel.motor_high);
        try Pad.expectFelt(&g);
    }
    try Pad.expectMotors(0, 0);
    for (0..60) |_| {
        g.update(Pad.sample(&c, 0, 0).input, area);
        c.rumble(g.feel.motor_low, g.feel.motor_high);
    }
    try std.testing.expectEqual(@as(f32, 0), g.feel.motor_low);
    try std.testing.expectEqual(@as(f32, 0), g.feel.motor_high);
    try Pad.expectMotors(0, 0);
}

test "a stick flick is spent once and only a new flick can switch after locking" {
    var c = Controls{};
    var neutral = Frame{};
    var right = Frame{ .input = .{ .aim = v(1, 0, 0) } };
    c.targetFlick(&neutral, false);
    c.targetFlick(&right, false);
    c.targetFlick(&right, true);
    try std.testing.expect(right.input.flick_target == null);
    c.targetFlick(&neutral, true);
    c.targetFlick(&right, true);
    try std.testing.expect(right.input.flick_target.?.x > 0.99);
    right.input.flick_target = null;
    c.targetFlick(&right, true);
    try std.testing.expect(right.input.flick_target == null);
}

test "holding Back through dialogue and tutorial fades cannot start a sprint" {
    var g = sim.Game{};
    var c = Controls{};
    g.script.active = true;
    var press = Frame{ .dodge_down = true, .input = .{ .roll = true } };
    c.runButton(&press, Controls.acceptsActions(&g));
    try std.testing.expect(!c.sprint_held);
    g.script.active = false;
    g.script.fade = 0.5;
    try std.testing.expect(!Controls.acceptsActions(&g));
    g.script.fade = 0;
    g.traveler.tips.dodge.active = true;
    var key = hero_action.Input{ .roll = true };
    holdToRun(&c.key_sprint, &key, .{ .down = true, .playing = Controls.acceptsActions(&g) });
    g.traveler.tips.dodge.active = false;
    try std.testing.expect(Controls.acceptsActions(&g));
    var held = Frame{ .dodge_down = true };
    c.runButton(&held, true);
    holdToRun(&c.key_sprint, &key, .{ .down = true, .playing = true });
    try std.testing.expect(!held.input.run and !key.run);
}

test "B launches on the first tick, holds through landing and releases without another dodge" {
    const area = try arena.testArena();
    defer area.destroy();
    var c = Controls{};
    var g = sim.Game.with(.{ .pos = calc.zero }, area);
    defer g.deinit();
    const idle = std.mem.zeroes(xi.Gamepad);
    var raw = idle;
    raw.left_x = 32767;
    raw.buttons = @intFromEnum(bindings.roll.button);
    var press = nativeFrame(raw, idle);
    c.runButton(&press, true);
    g.update(press.input, area);
    try std.testing.expect(press.input.roll and g.current.action == .roll and g.pos.x > 0.09);
    for (0..75) |_| {
        var held = Frame{ .input = .{ .move = v(1, 0, 0) }, .dodge_down = true };
        c.runButton(&held, true);
        const before = g.pos;
        const running = g.current.action == .idle;
        g.update(held.input, area);
        try std.testing.expect(held.input.run and !held.input.roll);
        if (running) try std.testing.expectApproxEqAbs(@import("hero_motion.zig").sprint_speed * sim_time.tick, g.pos.x - before.x, 0.00001);
    }
    try std.testing.expect(g.current.action == .idle);
    var released = Frame{};
    c.runButton(&released, true);
    try std.testing.expect(!released.input.roll and !released.input.run);
    c.runButton(&press, false);
    var resumed = Frame{ .dodge_down = true };
    c.runButton(&resumed, true);
    try std.testing.expect(!resumed.input.roll and !resumed.input.run);
}
