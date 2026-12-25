const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const art = @import("prompt_icon.zig");

const open = "\x1e";
const close = "\x1f";

pub fn cap(comptime name: [:0]const u8) [:0]const u8 {
    return open ++ name ++ close;
}

pub const Icon = enum {
    a,
    b,
    x,
    y,
    back,
    menu,
    ls,
    rs,
    dpad,
    du,
    dd,
    dl,
    dr,
    arrows,
    left,
    right,
    middle,
    wheel,
    pointer,
    up,
    down,
    west,
    east,

    pub fn text(comptime value: Icon) [:0]const u8 {
        return open ++ ":" ++ @tagName(value) ++ close;
    }

    fn prompt(value: Icon) art.Prompt {
        return switch (value) {
            inline .a, .b, .x, .y => |button| .{ .face = @field(art.FaceButton, @tagName(button)) },
            .back => .view,
            .menu => .menu,
            .ls => .{ .stick = .left },
            .rs => .{ .stick = .right },
            .dpad => .dpad,
            .du => .{ .dpad_direction = .n },
            .dd => .{ .dpad_direction = .s },
            .dl => .{ .dpad_direction = .w },
            .dr => .{ .dpad_direction = .e },
            .arrows => .arrows,
            inline .left, .right, .middle, .wheel, .pointer => |mouse| .{ .mouse = @field(art.MouseIcon, @tagName(mouse)) },
            .up => .{ .arrow = .n },
            .down => .{ .arrow = .s },
            .west => .{ .arrow = .w },
            .east => .{ .arrow = .e },
        };
    }
};

pub fn pill(comptime name: [:0]const u8) [:0]const u8 {
    return open ++ "+" ++ name ++ close;
}

pub fn has(text: [:0]const u8) bool {
    return std.mem.indexOfScalar(u8, text, open[0]) != null;
}

fn icon(token: [:0]const u8) art.Prompt {
    if (token.len != 0) switch (token[0]) {
        ':' => if (std.meta.stringToEnum(Icon, token[1..])) |value| return value.prompt(),
        '+' => return .{ .pill = token[1..] },
        else => {},
    };
    return .{ .key = token };
}

pub fn width(font: rl.Font, text: [:0]const u8, size: f32, spacing: f32) f32 {
    if (font.glyphCount == 0) return 0;
    if (!has(text)) return rl.measureTextEx(font, text, size, spacing).x;
    return layout(font, text, size, spacing, null);
}

const Ink = struct { at: rl.Vector2, color: rl.Color, shade: ?rl.Color };

pub fn draw(font: rl.Font, text: [:0]const u8, at: rl.Vector2, size: f32, spacing: f32, color: rl.Color, shade: ?rl.Color) void {
    const ink = Ink{ .at = at, .color = color, .shade = shade };
    if (has(text)) {
        _ = layout(font, text, size, spacing, ink);
    } else drawWords(font, text, ink, 0, size, spacing);
}

fn drawWords(font: rl.Font, text: [:0]const u8, ink: Ink, offset: f32, size: f32, spacing: f32) void {
    const x = ink.at.x + offset;
    if (ink.shade) |color| rl.drawTextEx(font, text, rl.Vector2.init(x + 1, ink.at.y + 2), size, spacing, color);
    rl.drawTextEx(font, text, rl.Vector2.init(x, ink.at.y), size, spacing, ink.color);
}

fn layout(font: rl.Font, text: [:0]const u8, size: f32, spacing: f32, ink: ?Ink) f32 {
    var offset: f32 = 0;
    var rest: [:0]const u8 = text;
    var buf: [256]u8 = undefined;
    const height: i32 = @max(1, @as(i32, @intFromFloat(@round(size))));
    while (rest.len != 0) {
        const marker = std.mem.indexOfScalar(u8, rest, open[0]) orelse break;
        const end = std.mem.indexOfScalarPos(u8, rest, marker + 1, close[0]) orelse break;
        if (marker != 0) {
            const words = std.fmt.bufPrintZ(&buf, "{s}", .{rest[0..marker]}) catch break;
            if (ink) |paint| drawWords(font, words, paint, offset, size, spacing);
            offset += rl.measureTextEx(font, words, size, spacing).x + spacing;
        }
        const token = std.fmt.bufPrintZ(&buf, "{s}", .{rest[marker + 1 .. end]}) catch break;
        const glyph = icon(token);
        const advance: f32 = @floatFromInt(glyph.width(font, height) + 2);
        if (ink) |paint| glyph.draw(font, @intFromFloat(@round(paint.at.x + offset + advance / 2)), @intFromFloat(@round(paint.at.y + size / 2)), height, calc.fromByte(paint.color.a));
        offset += advance;
        rest = rest[end + 1 ..];
    }
    if (rest.len != 0) {
        if (ink) |paint| drawWords(font, rest, paint, offset, size, spacing);
        offset += rl.measureTextEx(font, rest, size, spacing).x;
    }
    return offset;
}
