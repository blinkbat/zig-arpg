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

pub fn scrollMark(x: f32, y: f32, tall: f32, first: usize, shown: usize, total: usize, alpha: f32) void {
    if (total <= shown) return;
    const pixel = tall / calc.number(total);
    hud.rect(x, y, 3, tall, art.faded(hud.bronze, 0.45 * alpha));
    hud.rect(x, y + pixel * calc.number(first), 3, pixel * calc.number(shown), art.faded(hud.gild, alpha));
}

pub fn scrolled(first: usize, wheel: f32, shown: usize, total: usize) usize {
    if (wheel == 0) return first;
    const by: usize = @intFromFloat(@max(1, @round(@abs(wheel))));
    return if (wheel > 0) first -| by else @min(first + by, total -| shown);
}

pub const Scroll = struct {
    first_row: usize = 0,

    pub fn start(s: Scroll) usize {
        return s.first_row * columns;
    }

    pub fn shown(s: Scroll, count: usize) usize {
        return @min(capacity, count -| s.start());
    }

    pub fn reveal(s: *Scroll, index: usize, count: usize) void {
        const row = index / columns;
        s.first_row = @min(std.math.clamp(s.first_row, (row + 1) -| rows, row), rowsFor(count) -| rows);
    }

    pub fn turn(s: *Scroll, wheel: f32, index: usize, count: usize) usize {
        if (count == 0) return 0;
        s.first_row = scrolled(s.first_row, wheel, rows, rowsFor(count));
        const row = std.math.clamp(index / columns, s.first_row, s.first_row + rows - 1);
        return @min(row * columns + index % columns, count - 1);
    }

    pub fn draw(s: Scroll, origin: V, count: usize, alpha: f32) void {
        scrollMark(origin.x + width + gap, origin.y, height, s.first_row, rows, rowsFor(count), alpha);
    }

    fn rowsFor(count: usize) usize {
        return std.math.divCeil(usize, count, columns) catch unreachable;
    }
};

test "a scrolled grid always shows its focus and stops at both ends" {
    const count = 2 * capacity + 1;
    var s = Scroll{};
    var index: usize = 0;
    for ([_]controls.MenuInput{ .{ .down = true }, .{ .right = true }, .{ .up = true }, .{ .left = true } }) |input| {
        for (0..count) |_| {
            index = step(index, count, input);
            s.reveal(index, count);
            try std.testing.expect(index >= s.start() and index - s.start() < s.shown(count));
        }
    }
    try std.testing.expectEqual(0, s.first_row);
    for ([_]f32{ -1, 1 }) |wheel| for (0..count) |_| {
        index = s.turn(wheel, index, count);
        try std.testing.expect(index >= s.start() and index - s.start() < s.shown(count));
        try std.testing.expect(s.shown(count) > 0);
    };
    try std.testing.expectEqual(0, s.first_row);
    s.first_row = 2;
    s.reveal(0, 1);
    try std.testing.expectEqual(1, s.shown(1));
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
