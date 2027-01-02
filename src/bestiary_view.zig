const std = @import("std");
const rl = @import("raylib");
const bestiary = @import("bestiary.zig");
const calc = @import("calc.zig");
const controls = @import("controls.zig");
const grid = @import("item_grid.zig");
const hud = @import("hud.zig");
const art = @import("hud_art.zig");
const sounds = @import("sound_bank.zig");
const text_format = @import("text_format.zig");
const button = @import("character_view.zig").button;
const Bestiary = bestiary.Bestiary;
const Subject = bestiary.Subject;
const R = rl.Rectangle;
const V = rl.Vector2;
const State = @This();

const list_width: f32 = 280;
const row_height: f32 = 34;
const row_gap: f32 = 5;
const row_pitch = row_height + row_gap;
const listed: usize = @intFromFloat(@divFloor(grid.height + row_gap, row_pitch));
const prose_top: f32 = 78;
const line_size: f32 = 20;
const line_pitch: f32 = 26;
const lines_shown: usize = @intFromFloat(@divFloor(grid.height - prose_top, line_pitch));

index: usize = 0,
first: usize = 0,
line: usize = 0,

const Line = struct { text: []const u8, heading: bool = false };
const Lines = std.BoundedArray(Line, bestiary.max_lines);

fn wrap(b: *const Bestiary, subject: Subject, width: f32) Lines {
    var all = Lines{};
    const sections = b.sections(subject);
    for (sections.constSlice(), 0..) |section, i| {
        if (i > 0) all.appendAssumeCapacity(.{ .text = "" });
        if (section.heading) |heading| all.appendAssumeCapacity(.{ .text = heading, .heading = true });
        var rows: [bestiary.max_text][]const u8 = undefined;
        for (hud.wrapText(bestiary.max_text, art.data, section.text, line_size, width, &rows)) |row| all.appendAssumeCapacity(.{ .text = row });
    }
    return all;
}

fn rowAt(origin: V, i: usize) R {
    return .init(origin.x, origin.y + row_pitch * calc.number(i), list_width, row_height);
}

fn page(origin: V, edge: f32) R {
    const x = origin.x + list_width + 40;
    return .init(x, origin.y, edge - x, grid.height);
}

fn focused(s: *const State, known: []const Subject) ?Subject {
    return if (known.len == 0) null else known[@min(s.index, known.len - 1)];
}

fn scrollLines(s: *State, b: *const Bestiary, subject: Subject, wheel: f32, width: f32) void {
    if (wheel != 0) s.line = grid.scrolled(s.line, wheel, lines_shown, wrap(b, subject, width).len);
}

pub fn update(s: *State, b: *const Bestiary, input: controls.MenuInput, wheel: f32, mouse: V, origin: V, edge: f32) void {
    const known = b.known();
    if (known.len == 0) return;
    const before = @min(s.index, known.len - 1);
    s.index = before;
    const prose = page(origin, edge);
    if (rl.checkCollisionPointRec(mouse, prose)) {
        s.scrollLines(b, known.constSlice()[s.index], wheel, prose.width);
    } else {
        s.first = grid.scrolled(s.first, wheel, listed, known.len);
        if (wheel != 0) s.index = std.math.clamp(s.index, s.first, @min(s.first + listed, known.len) - 1);
    }
    s.scrollLines(b, known.constSlice()[s.index], @floatFromInt((controls.Axis{ .minus = input.right, .plus = input.left }).step()), prose.width);
    if (input.up != input.down) s.index = calc.wrapStep(s.index, known.len, input.down);
    if (input.mouse_pressed) if (hud.pointedRow(mouse, @min(listed, known.len - s.first), origin, rowAt)) |i| {
        s.index = s.first + i;
    };
    s.first = std.math.clamp(s.first, (s.index + 1) -| listed, s.index);
    if (s.index == before) return;
    s.line = 0;
    sounds.emit(.menu_move);
}

pub fn commands(s: *const State, row: *hud.CommandRow, b: *const Bestiary, origin: V, edge: f32) void {
    const known = b.known();
    const subject = s.focused(known.constSlice()) orelse return;
    if (known.len > 1) row.vertical("Move");
    if (wrap(b, subject, page(origin, edge).width).len > lines_shown) row.horizontal("Scroll");
}

pub fn draw(s: *const State, font: rl.Font, b: *const Bestiary, origin: V, edge: f32, alpha: f32) void {
    const known = b.known();
    const subject = s.focused(known.constSlice()) orelse {
        hud.label(art.data, "No foes recorded", origin.x, origin.y, 20, 0, art.faded(hud.dim, alpha));
        return;
    };
    for (s.first..@min(known.len, s.first + listed), 0..) |at, i| {
        const box = rowAt(origin, i);
        const here = known.constSlice()[at];
        const title = bestiary.name(here);
        const size = hud.fitSize(font, title, 21, box.width - 16);
        button(font, box, "", here == subject, alpha);
        hud.label(font, title, box.x + 8, box.y + (box.height - size) / 2, size, 0, art.faded(if (here == subject) hud.ivory else hud.dim, alpha));
    }
    grid.scrollMark(origin.x + list_width + 10, origin.y, grid.height, s.first, listed, known.len, alpha);

    const prose = page(origin, edge);
    const title = bestiary.name(subject);
    hud.label(font, title, prose.x, prose.y - 6, hud.fitSize(font, title, 32, prose.width), 0, art.faded(hud.ivory, alpha));
    const health_text = text_format.Format("{d}", .{u16});
    var buf: health_text.Buffer = undefined;
    hud.label(art.data, "Health", prose.x, prose.y + 38, line_size, 0, art.faded(hud.dim, alpha));
    hud.right(art.data, health_text.print(&buf, .{bestiary.health(subject)}), prose.x + prose.width, prose.y + 38, line_size, 0, art.faded(hud.ivory, alpha));
    hud.rule(prose.x, prose.y + 67, prose.x + prose.width, art.faded(hud.bronze, 0.45 * alpha));

    const lines = wrap(b, subject, prose.width);
    var copy: [bestiary.max_text + 1]u8 = undefined;
    for (lines.constSlice()[@min(s.line, lines.len)..@min(lines.len, s.line + lines_shown)], 0..) |line, i| {
        const tint = if (line.heading) hud.gild else hud.parchment;
        hud.label(art.data, hud.copyText(&copy, line.text), prose.x, prose.y + prose_top + line_pitch * calc.number(i), line_size, 0, art.faded(tint, alpha));
    }
    grid.scrollMark(prose.x + prose.width + 10, prose.y + prose_top, line_pitch * calc.number(lines_shown), s.line, lines_shown, lines.len, alpha);
}

const away = V.init(-1, -1);
const corner = V.init(0, 0);

fn everyFoe() Bestiary {
    var b = Bestiary{};
    for (@import("foe_kind.zig").placeable) |kind| {
        for (0..bestiary.milestones[bestiary.milestones.len - 1]) |_| _ = b.record(kind);
    }
    return b;
}

test "the bestiary list keeps its focus in view by key, wheel and pointer" {
    const b = everyFoe();
    const count = b.known().len;
    try std.testing.expect(count == bestiary.subjects.len and count > listed);
    var s = State{};
    for ([_]bool{ true, false }) |down| for (0..count + 1) |_| {
        const before = s.index;
        s.update(&b, .{ .up = !down, .down = down }, 0, away, corner, 770);
        try std.testing.expectEqual(calc.wrapStep(before, count, down), s.index);
        try std.testing.expect(s.index >= s.first and s.index < s.first + listed);
    };
    for ([_]f32{ -1, 1 }) |wheel| for (0..count) |_| {
        s.update(&b, .{}, wheel, away, corner, 770);
        try std.testing.expect(s.index >= s.first and s.index < s.first + listed and s.first + listed <= count);
    };
    const row = rowAt(corner, 3);
    s.update(&b, .{ .mouse_pressed = true }, 0, .init(row.x + 1, row.y + 1), corner, 770);
    try std.testing.expectEqual(s.first + 3, s.index);
}

test "a bestiary with no kills has nothing to select" {
    var s = State{ .index = 4 };
    s.update(&.{}, .{ .down = true }, -1, away, corner, 770);
    try std.testing.expectEqual(null, s.focused(&.{}));
}

test "the page text stops at its last line and a new choice starts at the top" {
    var font_buf: @import("game_fixture.zig").BlockFont = undefined;
    const held = art.data;
    defer art.data = held;
    art.data = font_buf.init(line_size, 10);
    const b = everyFoe();
    var s = State{};
    const edge = page(corner, 0).x + 60;
    const total = wrap(&b, s.focused(b.known().constSlice()).?, 60).len;
    try std.testing.expect(total > lines_shown);
    for (0..total) |_| s.update(&b, .{ .right = true }, 0, away, corner, edge);
    try std.testing.expectEqual(total - lines_shown, s.line);
    s.update(&b, .{ .down = true }, 0, away, corner, edge);
    try std.testing.expectEqual(0, s.line);
}
