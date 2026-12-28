const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const controls = @import("controls.zig");
const hud = @import("hud.zig");
const art = @import("hud_art.zig");
const R = rl.Rectangle;
const V = rl.Vector2;

pub const columns = 5;
const rows = 4;
pub const capacity = columns * rows;
pub const cell_size: f32 = 82;
const gap: f32 = 8;
const pitch = cell_size + gap;
pub const width = columns * pitch - gap;
pub const height = rows * pitch - gap;
pub const details_width: f32 = 278;
pub const detail_pitch: f32 = 35;
const flare_time: f32 = 0.18;

pub fn requireRoom(comptime count: usize) void {
    if (count > capacity) @compileError("the item grid needs to scroll");
}

pub fn cell(origin: V, index: usize) R {
    return .init(origin.x + pitch * calc.number(index % columns), origin.y + pitch * calc.number(index / columns), cell_size, cell_size);
}

pub fn pointed(mouse: V, count: usize, origin: V) ?usize {
    return hud.pointedRow(mouse, count, origin, cell);
}

pub fn step(index: usize, count: usize, input: controls.MenuInput) usize {
    if (count == 0) return 0;
    const last: i32 = @intCast(count - 1);
    var at: i32 = @min(@as(i32, @intCast(index)), last);
    at = std.math.clamp(at + (controls.Axis{ .minus = input.left, .plus = input.right }).step(), 0, last);
    const down = (controls.Axis{ .minus = input.up, .plus = input.down }).step();
    const row = @divTrunc(at, columns) + down;
    if (down != 0 and row >= 0 and row <= @divTrunc(last, columns)) at = @min(at + columns * @as(i32, down), last);
    return @intCast(at);
}

pub const Motion = struct {
    flare: f32 = 0,
    crossing: f32 = 0,

    pub fn flash(m: *Motion) void {
        m.flare = 1;
    }

    pub fn turn(m: *Motion) void {
        m.crossing = 1 - m.crossing;
        m.flash();
    }

    pub fn advance(m: *Motion, dt: f32) void {
        m.flare = hud.fadeToward(m.flare, false, dt / flare_time);
        m.crossing = hud.fadeToward(m.crossing, false, dt / hud.ui_fade);
    }
};

pub fn tile(b: R, focused: bool, flare: f32, alpha: f32) void {
    const fill = if (focused) rl.colorLerp(.init(83, 64, 39, 225), .init(158, 124, 76, 235), flare) else rl.Color.init(13, 17, 22, 175);
    rl.drawRectangleRec(b, art.faded(fill, alpha));
    hud.panelBorder(b, art.faded(.white, if (focused) alpha else alpha * 0.45).a);
}

pub fn emptyWells(origin: V, from: usize, alpha: f32) void {
    for (from..capacity) |i| tile(cell(origin, i), false, 0, alpha * 0.55);
}

pub fn equippedMark(b: R, alpha: f32) void {
    rl.drawPoly(.init(b.x + 12, b.y + 12), 4, 4, 0, art.faded(hud.gild, alpha));
}

pub fn divider(origin: V, right: f32, alpha: f32) void {
    hud.rect(@round((origin.x + width + right) / 2), origin.y, 1, height, art.faded(hud.bronze, alpha));
}

pub fn detail(x: f32, y: f32, label: [:0]const u8, value: [:0]const u8, tint: rl.Color, alpha: f32) void {
    hud.label(art.data, label, x, y, 20, 0, art.faded(hud.dim, alpha));
    hud.right(art.data, value, x + details_width, y, 20, 0, art.faded(tint, alpha));
    hud.rule(x, y + 29, x + details_width, art.faded(hud.bronze, 0.45 * alpha));
}

pub fn change(before: anytype, after: @TypeOf(before)) rl.Color {
    return if (after > before) hud.better else if (after < before) hud.worse else hud.ivory;
}

test "every stack is reachable by direction and focus never rests on an empty well" {
    const origin = V.init(0, 0);
    for (1..capacity + 1) |count| {
        var visited = std.StaticBitSet(capacity).initEmpty();
        visited.set(0);
        for (0..count) |i| {
            try std.testing.expect(visited.isSet(i));
            const b = cell(origin, i);
            for (0..i) |j| try std.testing.expect(!rl.checkCollisionRecs(b, cell(origin, j)));
            try std.testing.expectEqual(@as(?usize, i), pointed(.init(b.x + 1, b.y + 1), count, origin));
            inline for (controls.directions) |dir| {
                var input = controls.MenuInput{};
                @field(input, dir) = true;
                const next = step(i, count, input);
                try std.testing.expect(next < count);
                visited.set(next);
            }
        }
    }
    try std.testing.expectEqual(@as(usize, columns), step(columns - 1, columns + 1, .{ .right = true }));
    try std.testing.expectEqual(@as(usize, columns), step(columns - 1, columns + 1, .{ .down = true }));
    try std.testing.expectEqual(@as(usize, 2), step(columns + 2, capacity, .{ .up = true }));
    try std.testing.expectEqual(@as(usize, 0), step(3, 0, .{ .right = true }));
}

test "focus flares once and settles while the layers cross" {
    var motion = Motion{};
    motion.turn();
    motion.advance(hud.ui_fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), motion.crossing, 0.001);
    try std.testing.expect(motion.flare > 0 and motion.flare < 1);
    motion.turn();
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), motion.crossing, 0.001);
    motion.advance(1);
    try std.testing.expectEqual(Motion{}, motion);
}
