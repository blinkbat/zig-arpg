const std = @import("std");
const rl = @import("raylib");

pub const MouseIcon = enum { left, right, middle, wheel, pointer };

pub const Prompt = union(enum) {
    face: FaceButton,
    pill: [:0]const u8,
    view,
    menu,
    key: [:0]const u8,
    arrow: Direction,
    dpad_direction: Direction,
    stick: enum { left, right },
    dpad,
    arrows,
    mouse: MouseIcon,

    pub fn width(p: Prompt, font: rl.Font, h: i32) i32 {
        const face = Face{ .font = font };
        return switch (p) {
            .face, .arrow, .dpad_direction, .stick, .dpad, .arrows, .mouse => h,
            .pill => |s| face.width(s, labelPx(h)) + h,
            .view, .menu => h + @divTrunc(h, 2),
            .key => |s| @max(h, face.width(s, labelPx(h)) + @divTrunc(h, 2)),
        };
    }

    pub fn draw(p: Prompt, font: rl.Font, cx: i32, cy: i32, h: i32, alpha: f32) void {
        const face = Face{ .font = font };
        const w = p.width(font, h);
        const box = rect(cx - @divTrunc(w, 2), cy - @divTrunc(h, 2), w, h);
        const ink = fade(prompt_ink, alpha);
        switch (p) {
            .stick => |side| {
                const c = rl.Vector2.init(@floatFromInt(cx), @floatFromInt(cy));
                const radius: f32 = @as(f32, @floatFromInt(h)) * 0.46;
                rl.drawCircleV(c, radius, fade(prompt_body, alpha));
                rl.drawRing(c, radius - STICK_RIM_PX, radius, 0, 360, 24, fade(prompt_edge, alpha));
                face.centred(if (side == .left) "L" else "R", cx, cy, labelPx(h), ink);
            },
            .dpad => drawDpad(cx, cy, h, null, ink),
            .dpad_direction => |d| drawDpad(cx, cy, h, d, ink),
            .arrows => {
                const step = @divTrunc(h, 3);
                for (std.enums.values(Direction)) |d| {
                    const offset = d.delta();
                    promptArrow(d, cx + offset.x * step, cy + offset.y * step, arrowPx(h), ink);
                }
            },
            .mouse => |button| {
                rounded(rect(cx - @divTrunc(h, 3), cy - @divTrunc(h, 2), @divTrunc(h * 2, 3), h), MOUSE_ROUND, alpha);
                const x: f32 = @floatFromInt(cx);
                const y: f32 = @floatFromInt(cy);
                const s: f32 = @floatFromInt(h);
                if (button == .left or button == .right) {
                    rl.drawRectangleRec(.{ .x = x + (if (button == .left) -s * 0.24 else @as(f32, 0.04)), .y = y - s * 0.33, .width = s * 0.2, .height = s * 0.3 }, ink);
                } else if (button != .pointer) {
                    WHEEL_ROUND.fill(.{ .x = x - WHEEL_PX / 2, .y = y - s * 0.3, .width = WHEEL_PX, .height = s * 0.3 }, ink);
                    if (button == .wheel) for ([_]Direction{ .n, .s }) |d| {
                        promptArrow(d, cx, cy + d.delta().y * @divTrunc(h, 3), arrowPx(h), ink);
                    };
                }
            },
            .face => |f| faceButton(face, f, cx, cy, h, alpha),
            .arrow => |d| {
                keycap(box, alpha);
                promptArrow(d, cx, cy - @divTrunc(h, 12), @divTrunc(h, 2), ink);
            },
            .pill => |s| {
                pill(box, alpha);
                face.centred(s, cx, cy, labelPx(h), ink);
            },
            .view => {
                pill(box, alpha);
                viewMark(cx, cy, h, alpha);
            },
            .menu => {
                pill(box, alpha);
                menuMark(cx, cy, h, alpha);
            },
            .key => |s| {
                keycap(box, alpha);
                face.centred(s, cx, cy - @divTrunc(h, 12), labelPx(h), ink);
            },
        }
    }
};

fn arrowPx(h: i32) i32 {
    return @max(6, @divTrunc(h, 3));
}

const STROKE_PX: f32 = 1.2;
const MARK_PX: f32 = 1.5;
const WHEEL_PX: f32 = 3;
const STICK_RIM_PX: f32 = 1.5;
const FACE_LIP_PX: f32 = 1;
const FACE_RING_PX: f32 = 2.6;
const DPAD_COMPACT_PX = 16;

fn promptArrow(d: Direction, cx: i32, cy: i32, size: i32, col: rl.Color) void {
    const delta = d.delta();
    const dx: f32 = @floatFromInt(delta.x);
    const dy: f32 = @floatFromInt(delta.y);
    const radius = @as(f32, @floatFromInt(size)) / 2;
    const x: f32 = @floatFromInt(cx);
    const y: f32 = @floatFromInt(cy);
    const tip = rl.Vector2{ .x = x + dx * radius, .y = y + dy * radius };
    rl.drawLineEx(.{ .x = x - dx * radius, .y = y - dy * radius }, tip, STROKE_PX, col);
    for ([_]f32{ -1, 1 }) |side| rl.drawLineEx(.{ .x = x - dy * radius * side, .y = y + dx * radius * side }, tip, STROKE_PX, col);
}

fn drawDpad(cx: i32, cy: i32, h: i32, selected: ?Direction, ink: rl.Color) void {
    if (h < 3 or ink.a == 0) return;
    if (h <= DPAD_COMPACT_PX) {
        drawCompactDpad(cx, cy, h, selected, ink);
        return;
    }
    const center = rl.Vector2.init(@floatFromInt(cx), @floatFromInt(cy));
    const size: f32 = @floatFromInt(h);
    const reach = size * 0.47;
    const half_width = size * 0.16;
    const tip = size * 0.08;
    const rim = size * 0.06;
    for (std.enums.values(Direction)) |arm| {
        const delta = arm.delta();
        const outward = rl.Vector2.init(@floatFromInt(delta.x), @floatFromInt(delta.y));
        const outer = dpadArm(center, outward, reach, half_width, tip);
        if (arm == selected) {
            rl.drawTriangleFan(&outer, ink);
        } else {
            const inner = dpadArm(center, outward, reach - rim, half_width - rim, tip + rim * @sqrt(@as(f32, 2)));
            var strip: [2 * (outer.len + 1)]rl.Vector2 = undefined;
            for (inner, outer, 0..) |inside, outside, i| {
                strip[2 * i] = inside;
                strip[2 * i + 1] = outside;
            }
            strip[2 * outer.len] = inner[0];
            strip[2 * outer.len + 1] = outer[0];
            rl.drawTriangleStrip(&strip, ink);
        }
    }
}

fn drawCompactDpad(cx: i32, cy: i32, h: i32, selected: ?Direction, ink: rl.Color) void {
    const side = @divTrunc(h, 3);
    const step = @divTrunc(h - side, 2);
    var outline = ink;
    if (selected != null) outline.a = @intCast(@as(u16, ink.a) * 2 / 3);
    for (std.enums.values(Direction)) |arm| {
        const delta = arm.delta();
        const box = rect(cx + delta.x * step - @divTrunc(side, 2), cy + delta.y * step - @divTrunc(side, 2), side, side);
        const active = arm == selected;
        const color = if (active) ink else outline;
        if (active or side < 3) {
            rl.drawRectangleRec(box, color);
        } else {
            rl.drawRectangleLinesEx(box, 1, color);
        }
    }
}

fn dpadArm(center: rl.Vector2, outward: rl.Vector2, reach: f32, half_width: f32, tip: f32) [5]rl.Vector2 {
    const shoulder = tip + half_width;
    var points = [5]rl.Vector2{
        .{ .x = half_width, .y = reach },
        .{ .x = half_width, .y = shoulder },
        .{ .x = 0, .y = tip },
        .{ .x = -half_width, .y = shoulder },
        .{ .x = -half_width, .y = reach },
    };
    for (&points) |*point| {
        const local = point.*;
        point.* = .{
            .x = center.x + outward.x * local.y + outward.y * local.x,
            .y = center.y + outward.y * local.y - outward.x * local.x,
        };
    }
    return points;
}

fn labelPx(h: i32) i32 {
    return @divTrunc(h * 11, 16);
}

pub const FaceButton = enum { a, b, x, y };

fn faceInk(b: FaceButton) rl.Color {
    return switch (b) {
        .a => rgb(0x5eb242),
        .b => rgb(0xd63e34),
        .x => rgb(0x2e78cd),
        .y => rgb(0xd0b581),
    };
}

fn faceButton(face: Face, b: FaceButton, cx: i32, cy: i32, h: i32, alpha: f32) void {
    const r: f32 = @as(f32, @floatFromInt(h)) / 2;
    const c = rl.Vector2.init(@floatFromInt(cx), @floatFromInt(cy));
    const col = fade(faceInk(b), alpha);
    rl.drawCircleV(c, r, fade(prompt_lip, alpha));
    rl.drawCircleV(c, r - FACE_LIP_PX, fade(prompt_body, alpha));
    rl.drawCircleV(.{ .x = c.x, .y = c.y - r * 0.12 }, r * 0.78, fade(prompt_face, alpha));
    rl.drawRing(c, r - FACE_RING_PX, r - FACE_LIP_PX, 0, 360, 32, col);
    const letter = [_:0]u8{std.ascii.toUpper(@tagName(b)[0])};
    face.centred(&letter, cx, cy, labelPx(h), col);
}

const Round = struct {
    roundness: f32,
    segments: i32,

    fn fill(r: Round, box: rl.Rectangle, col: rl.Color) void {
        rl.drawRectangleRounded(box, r.roundness, r.segments, col);
    }

    fn edge(r: Round, box: rl.Rectangle, col: rl.Color) void {
        rl.drawRectangleRoundedLinesEx(box, r.roundness, r.segments, 1, col);
    }
};
const PILL_ROUND = Round{ .roundness = 0.6, .segments = 8 };
const KEYCAP_ROUND = Round{ .roundness = 0.3, .segments = 6 };
const MOUSE_ROUND = Round{ .roundness = 0.65, .segments = 8 };
const WHEEL_ROUND = Round{ .roundness = 0.5, .segments = 4 };

fn pill(box: rl.Rectangle, alpha: f32) void {
    rounded(box, PILL_ROUND, alpha);
}

fn rounded(box: rl.Rectangle, r: Round, alpha: f32) void {
    r.fill(box, fade(prompt_body, alpha));
    r.edge(box, fade(prompt_edge, alpha));
}

fn keycap(box: rl.Rectangle, alpha: f32) void {
    const lip = @max(2, box.height / 8);
    KEYCAP_ROUND.fill(box, fade(prompt_lip, alpha));
    const top = rl.Rectangle{ .x = box.x, .y = box.y, .width = box.width, .height = box.height - lip };
    KEYCAP_ROUND.fill(top, fade(prompt_face, alpha));
    KEYCAP_ROUND.edge(top, fade(prompt_edge, alpha));
}

fn viewMark(cx: i32, cy: i32, h: i32, alpha: f32) void {
    const s: f32 = @as(f32, @floatFromInt(h)) * 0.22;
    const x: f32 = @floatFromInt(cx);
    const y: f32 = @floatFromInt(cy);
    const col = fade(prompt_ink, alpha);
    rl.drawRectangleLinesEx(.{ .x = x - s * 1.3, .y = y - s * 1.1, .width = s * 1.6, .height = s * 1.4 }, STROKE_PX, col);
    rl.drawRectangleLinesEx(.{ .x = x - s * 0.3, .y = y - s * 0.3, .width = s * 1.6, .height = s * 1.4 }, STROKE_PX, col);
}

fn menuMark(cx: i32, cy: i32, h: i32, alpha: f32) void {
    const s: f32 = @as(f32, @floatFromInt(h)) * 0.24;
    const x: f32 = @floatFromInt(cx);
    const y: f32 = @floatFromInt(cy);
    for ([_]f32{ -1, 0, 1 }) |k| rl.drawLineEx(.{ .x = x - s, .y = y + k * s * 0.7 }, .{ .x = x + s, .y = y + k * s * 0.7 }, MARK_PX, fade(prompt_ink, alpha));
}

pub const Direction = enum {
    n,
    s,
    w,
    e,

    fn delta(d: Direction) struct { x: i32, y: i32 } {
        return switch (d) {
            .n => .{ .x = 0, .y = -1 },
            .s => .{ .x = 0, .y = 1 },
            .w => .{ .x = -1, .y = 0 },
            .e => .{ .x = 1, .y = 0 },
        };
    }
};

const prompt_body = rgb(0x1b1713);
const prompt_face = rgb(0x28221c);
const prompt_edge = rgb(0x6a604e);
const prompt_lip = rgb(0x0c0a08);
const prompt_ink = rgb(0xe2d2b4);

fn rgb(value: u24) rl.Color {
    return rl.Color.init(@truncate(value >> 16), @truncate(value >> 8), @truncate(value), 255);
}

fn fade(color: rl.Color, alpha: f32) rl.Color {
    return color.fade(alpha);
}

fn rect(x: i32, y: i32, w: i32, h: i32) rl.Rectangle {
    return rl.Rectangle.init(@floatFromInt(x), @floatFromInt(y), @floatFromInt(w), @floatFromInt(h));
}

const Face = struct {
    font: rl.Font,

    fn width(face: Face, text: [:0]const u8, size: i32) i32 {
        return @intFromFloat(@ceil(rl.measureTextEx(face.font, text, @floatFromInt(size), 0).x));
    }

    fn centred(face: Face, text: [:0]const u8, cx: i32, cy: i32, size: i32, color: rl.Color) void {
        rl.drawTextEx(face.font, text, rl.Vector2.init(@floatFromInt(cx - @divTrunc(face.width(text, size), 2)), @floatFromInt(cy - @divTrunc(size, 2))), @floatFromInt(size), 0, color);
    }
};
