const std = @import("std");
const rl = @import("raylib");
const hud = @import("hud.zig");
const calc = @import("calc.zig");
const gen = @import("generation.zig");
const v2 = rl.Vector2.init;
const col = rl.Color.init;

pub const zoom: f32 = 0.75;

pub fn view(size: rl.Vector2) hud.View {
    return hud.View.fromPixels(size).zoomed(zoom);
}

pub fn screen() hud.View {
    return hud.View.screen().zoomed(zoom);
}

pub fn begin() hud.View {
    return screen().enter();
}

pub const rail: f32 = 242;
pub const inspector: f32 = 270;
pub const rail_x: f32 = 16;
pub const rail_w = rail - 2 * rail_x - 1;
pub const inspector_w = inspector - 2 * rail_x - 1;

pub fn inspectorX(v: hud.View) f32 {
    return v.w - inspector + rail_x;
}

pub fn inspectorRow(v: hud.View, y: f32, h: f32) rl.Rectangle {
    return rl.Rectangle.init(inspectorX(v), y, inspector_w, h);
}

pub fn railRow(y: f32, h: f32) rl.Rectangle {
    return rl.Rectangle.init(rail_x, y, rail_w, h);
}

pub fn viewport(v: hud.View, panel_scale: f32) rl.Rectangle {
    const left = rail * panel_scale;
    return rl.Rectangle.init(left, 0, v.w - inspector * panel_scale - left, v.h);
}

pub fn inViewport(v: hud.View, x: f32) bool {
    const bounds = viewport(v, 1);
    return x > bounds.x and x < bounds.x + bounds.width;
}

pub const tab_gap: f32 = 2;
pub const tab_height: f32 = 33;
pub const button_height: f32 = 34;
pub const back_button_height: f32 = 33;
pub const footer_button_height: f32 = 35;
pub const file_button_height: f32 = 36;
pub const large_button_height: f32 = 38;
pub const label_rise: f32 = 26;

pub fn tabStrip(v: hud.View, y: f32, h: f32, count: usize, i: usize) rl.Rectangle {
    return cell(rl.Rectangle.init(inspectorX(v), y, inspector_w - tab_gap, h), tab_gap, count, i);
}

pub fn footerY(v: hud.View) f32 {
    return v.h - 58;
}

pub fn cell(row: rl.Rectangle, gap: f32, count: usize, i: usize) rl.Rectangle {
    const n: f32 = @floatFromInt(count);
    const w = (row.width - gap * (n - 1)) / n;
    return rl.Rectangle.init(row.x + @as(f32, @floatFromInt(i)) * (w + gap), row.y, w, row.height);
}

pub fn gridCell(first_row: rl.Rectangle, pitch: f32, gap: f32, columns: usize, i: usize) rl.Rectangle {
    return cell(stack(first_row, pitch, i / columns), gap, columns, i % columns);
}

pub fn stack(first_row: rl.Rectangle, pitch: f32, i: usize) rl.Rectangle {
    var row = first_row;
    row.y += pitch * @as(f32, @floatFromInt(i));
    return row;
}

pub fn gridRows(count: usize, columns: usize) usize {
    return (count + columns - 1) / columns;
}

pub fn tagTitle(value: anytype) [:0]const u8 {
    return switch (value) {
        inline else => |tag| comptime blk: {
            @setEvalBranchQuota(10_000);
            const name = @tagName(tag);
            var buf: [name.len + 1]u8 = undefined;
            const shown = gen.display(name, &buf);
            var out: [shown.len:0]u8 = undefined;
            @memcpy(&out, shown);
            const final = out;
            break :blk &final;
        },
    };
}

pub const forest = col(36, 47, 43, 255);
pub const tile = col(52, 65, 58, 255);
pub const moss_ink = col(75, 96, 73, 255);
pub const pale = col(246, 240, 223, 255);
pub const pen = col(48, 53, 44, 255);
pub const rule = col(191, 184, 163, 255);
pub const row_fill = col(231, 226, 208, 255);
pub const active_row = col(224, 229, 207, 255);
pub const soft_fill = col(228, 222, 202, 255);
pub const confirm = col(210, 222, 167, 255);
pub const chosen = col(240, 206, 120, 255);
pub const muted = col(187, 199, 180, 255);
pub const warn = col(196, 84, 62, 255);
pub const muted_ink = col(103, 105, 86, 255);
pub const error_ink = col(145, 58, 43, 255);
pub const water_blue = col(120, 190, 240, 255);
pub const ghost_white = col(255, 255, 255, 220);
pub const refused = col(230, 60, 50, 255);
pub const hover_ring = col(220, 220, 220, 160);
pub const floor_edge = col(90, 96, 84, 255);
pub const channel_red = col(169, 82, 68, 255);
pub const channel_blue = col(79, 106, 144, 255);
const hover_trim = col(160, 145, 93, 255);

pub const Size = struct {
    pub const title: f32 = 30;
    pub const heading: f32 = 27;
    pub const section: f32 = 23;
    pub const value: f32 = 21;
    pub const button: f32 = 20;
    pub const body: f32 = 19;
    pub const small: f32 = 18;
    pub const caption: f32 = 17;
    pub const tab: f32 = 16;
    pub const hint: f32 = 15;
};

pub fn text(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, color: rl.Color) void {
    @import("prompt_text.zig").draw(font, s, v2(x, y), size, 0, color, null);
}

const line_pitch = 22;

pub fn lines(font: rl.Font, rows: [2][:0]const u8, x: f32, y: f32, size: f32, color: rl.Color) void {
    for (rows, 0..) |s, i| text(font, s, x, y + line_pitch * @as(f32, @floatFromInt(i)), size, color);
}

pub fn centeredX(font: rl.Font, box: rl.Rectangle, s: [:0]const u8, size: f32) f32 {
    return hud.alignX(font, s, box.x + box.width / 2, size, 0, .center);
}

pub fn textRight(font: rl.Font, s: [:0]const u8, box: rl.Rectangle, inset: f32, y: f32, size: f32, color: rl.Color) void {
    text(font, s, hud.alignX(font, s, box.x + box.width - inset, size, 0, .right), y, size, color);
}

pub fn hovered(box: rl.Rectangle) bool {
    return rl.checkCollisionPointRec(screen().toView(rl.getMousePosition()), box);
}

pub fn hoverOutline(box: rl.Rectangle) void {
    if (hovered(box)) hud.smallBorder(box, hover_trim);
}

pub fn middleY(box: rl.Rectangle, size: f32) f32 {
    return box.y + (box.height - size) / 2;
}

pub fn button(font: rl.Font, box: rl.Rectangle, label: [:0]const u8, colors: RowColors, size: f32) void {
    rl.drawRectangleRec(box, colors.fill);
    hoverOutline(box);
    text(font, label, centeredX(font, box, label, size), middleY(box, size), size, colors.ink);
}

pub fn labeledTile(font: rl.Font, box: rl.Rectangle, label: [:0]const u8, inset: f32, colors: RowColors, size: f32) void {
    rl.drawRectangleRec(box, colors.fill);
    hoverOutline(box);
    text(font, label, box.x + inset, middleY(box, size), size, colors.ink);
}

pub fn toggleButton(font: rl.Font, box: rl.Rectangle, label: [:0]const u8, on: bool, size: f32) void {
    button(font, box, label, if (on) .{ .fill = forest, .ink = pale } else quiet, size);
}

pub const RowColors = struct { fill: rl.Color, ink: rl.Color };

pub const accent = RowColors{ .fill = chosen, .ink = forest };
pub const quiet = RowColors{ .fill = rule, .ink = pen };
pub const secondary = RowColors{ .fill = soft_fill, .ink = pen };

pub fn rowColors(active: bool) RowColors {
    return if (active) .{ .fill = moss_ink, .ink = pale } else .{ .fill = row_fill, .ink = pen };
}

pub fn railColors(active: bool) RowColors {
    return if (active) .{ .fill = pale, .ink = forest } else .{ .fill = tile, .ink = pale };
}

pub fn tileColors(active: bool) RowColors {
    return if (active) .{ .fill = forest, .ink = pale } else .{ .fill = row_fill, .ink = pen };
}

pub fn tabColors(active: bool) RowColors {
    return .{ .fill = if (active) forest else tile, .ink = pale };
}

const step_signs = [_]bool{ false, true };

pub fn stepLabel(plus: bool) [:0]const u8 {
    return if (plus) "+" else "-";
}

pub fn stepButtons(font: rl.Font, context: anytype, comptime rect: fn (@TypeOf(context), bool) rl.Rectangle, colors: RowColors) void {
    for (step_signs) |plus| button(font, rect(context, plus), stepLabel(plus), colors, Size.button);
}

pub fn stepAt(mouse: rl.Vector2, context: anytype, comptime rect: fn (@TypeOf(context), bool) rl.Rectangle) ?bool {
    for (step_signs) |plus| if (rl.checkCollisionPointRec(mouse, rect(context, plus))) return plus;
    return null;
}

const Key = @import("editor_input.zig").Key;

const key_verbs = std.EnumArray(Key, [:0]const u8).init(.{
    .delete = "delete",
    .copy = "copy",
    .paste = "paste",
    .duplicate = "duplicate",
    .reroll = "re-roll",
    .undo = "undo",
    .redo = "redo",
    .save = "save",
    .focus = "focus",
    .playtest = "playtest",
    .preview = "preview",
    .isolate = "isolate",
});

pub const VerbCase = enum { lower, title };

pub fn keyHint(comptime k: Key, comptime case: VerbCase) [:0]const u8 {
    comptime {
        const verb = key_verbs.get(k);
        return switch (case) {
            .lower => std.fmt.comptimePrint("{s} {s}", .{ k.hint(), verb }),
            .title => std.fmt.comptimePrint("{s} {c}{s}", .{ k.hint(), std.ascii.toUpper(verb[0]), verb[1..] }),
        };
    }
}

pub fn choiceRect(v: hud.View, top: f32, i: usize) rl.Rectangle {
    return stack(inspectorRow(v, top, choice_height), choice_pitch, i);
}

const choice_pitch = 55;
const choice_height = 50;

pub const ChoiceLayout = enum { full, compact };

pub fn choiceRow(font: rl.Font, box: rl.Rectangle, label: [:0]const u8, option: [:0]const u8, colors: RowColors, layout: ChoiceLayout) void {
    rl.drawRectangleRec(box, colors.fill);
    hoverOutline(box);
    if (layout == .compact) {
        text(font, label, box.x + 6, middleY(box, Size.caption), Size.caption, colors.ink);
        textRight(font, option, box, 8, middleY(box, Size.value), Size.value, colors.ink);
        return;
    }
    text(font, label, box.x + 8, box.y + 3, Size.caption, colors.ink);
    text(font, option, centeredX(font, box, option, Size.section), box.y + 22, Size.section, colors.ink);
    stepArrows(font, box, box.y + 22, Size.value, colors.ink);
}

const arrow_inset = 8;

pub fn stepArrows(font: rl.Font, box: rl.Rectangle, y: f32, size: f32, ink: rl.Color) void {
    text(font, "<", box.x + arrow_inset, y, size, ink);
    textRight(font, ">", box, arrow_inset, y, size, ink);
}

pub fn choiceForward(box: rl.Rectangle, mouse: rl.Vector2) bool {
    return mouse.x >= box.x + box.width / 2;
}

pub const RowText = struct { label_x: f32, label_size: f32, value_inset: f32, value_y: f32 };

pub fn rowText(font: rl.Font, row: rl.Rectangle, label: [:0]const u8, value: [:0]const u8, style: RowText) void {
    text(font, label, row.x + style.label_x, row.y + 1, style.label_size, pen);
    textRight(font, value, row, style.value_inset, row.y + style.value_y, Size.body, pen);
}

pub const Range = struct {
    lo: f32,
    hi: f32,
    step: f32,

    pub fn fraction(r: Range, value: f32) f32 {
        return calc.ramp(value, r.lo, r.hi);
    }

    pub fn clamp(r: Range, value: f32) f32 {
        return std.math.clamp(value, r.lo, r.hi);
    }
};

pub fn valueAt(range: Range, track: rl.Rectangle, x: f32) f32 {
    return @round(std.math.lerp(range.lo, range.hi, hud.trackFraction(track, x)) / range.step) * range.step;
}

pub fn valueText(buf: []u8, step: f32, value: f32) [:0]const u8 {
    return (if (step >= 1) std.fmt.bufPrintZ(buf, "{d:.0}", .{value}) else std.fmt.bufPrintZ(buf, "{d:.2}", .{value})) catch unreachable;
}

pub fn knob(track: rl.Rectangle, t: f32) void {
    hud.rect(track.x + track.width * t - 3, track.y - 5, 6, track.height + 10, pen);
}

pub fn gauge(track: rl.Rectangle, t: f32, fill: rl.Color) void {
    rl.drawRectangleRec(track, rule);
    hud.rect(track.x, track.y, track.width * t, track.height, fill);
    knob(track, t);
}
