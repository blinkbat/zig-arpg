const std = @import("std");
const text_format = @import("text_format.zig");
const map_names = @import("map_names.zig");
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
pub const bar_height: f32 = 36;
pub const inspector_tabs_y = bar_height + 6;
pub const inspector_body_y = inspector_tabs_y + tab_height + 7;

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
    const top = bar_height * panel_scale;
    return rl.Rectangle.init(left, top, v.w - inspector * panel_scale - left, v.h - top);
}

pub const status_height: f32 = 26;

pub fn statusBar(v: hud.View) rl.Rectangle {
    const bounds = viewport(v, 1);
    return rl.Rectangle.init(bounds.x, v.h - status_height, bounds.width, status_height);
}

pub fn commandBar(v: hud.View) rl.Rectangle {
    var bar = statusBar(v);
    bar.height = 34;
    bar.y -= bar.height;
    return bar;
}

pub fn inViewport(v: hud.View, p: rl.Vector2) bool {
    const bounds = viewport(v, 1);
    return p.x > bounds.x and p.x < bounds.x + bounds.width and p.y >= bounds.y and p.y < commandBar(v).y;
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

pub const forest = col(20, 28, 29, 255);
pub const surface = col(29, 39, 40, 255);
pub const tile = col(43, 56, 56, 255);
pub const moss_ink = col(162, 208, 172, 255);
pub const pen = col(246, 240, 223, 255);
pub const rule = col(90, 107, 105, 255);
pub const row_fill = col(49, 64, 64, 255);
pub const active_row = col(63, 82, 79, 255);
pub const selection = col(70, 104, 99, 255);
pub const soft_fill = col(57, 72, 71, 255);
pub const confirm = col(167, 209, 161, 255);
pub const chosen = col(240, 206, 120, 255);
pub const muted = col(190, 204, 199, 255);
pub const warn = col(255, 157, 130, 255);
pub const water_blue = col(120, 190, 240, 255);
pub const lilac = col(212, 184, 242, 255);
pub const ghost_white = col(255, 255, 255, 220);
pub const refused = col(230, 60, 50, 255);
pub const hover_ring = col(220, 220, 220, 160);
pub const handle_edge = col(24, 28, 26, 255);
pub const floor_edge = col(90, 96, 84, 255);
pub const channel_red = col(235, 133, 112, 255);
pub const channel_blue = col(130, 182, 238, 255);
const hover_trim = col(255, 228, 161, 255);
pub const field_edge = col(128, 153, 148, 255);
pub const field_inset = 10;
pub const field_reserve = field_inset + 34;
pub const label_above = 11;

pub fn withLabel(box: rl.Rectangle) rl.Rectangle {
    return .init(box.x, box.y - label_above, box.width, box.height + label_above);
}

pub fn floatingLabel(font: rl.Font, box: rl.Rectangle, label: [:0]const u8) void {
    const pad = 4;
    const size = hud.fitSize(font, label, Size.tab, box.width - 2 * field_inset - 2 * pad);
    const width = hud.width(font, label, size, 0);
    const y = withLabel(box).y;
    hud.rect(box.x + field_inset - pad, y, width + 2 * pad, Size.tab, forest);
    text(font, label, box.x + field_inset, y, size, moss_ink);
}

pub const FieldKind = enum { edit, pick, expanded, typing, invalid };

pub fn fieldFrame(box: rl.Rectangle, kind: FieldKind, hover: bool) void {
    const active = kind == .typing or kind == .invalid or kind == .expanded;
    const edge = if (kind == .invalid) warn else if (active) chosen else if (hover) hover_trim else field_edge;
    rl.drawRectangleRec(box, if (hover) tile else forest);
    rl.drawRectangleLinesEx(box, if (active) 3 else if (hover) 2 else 1.5, edge);
    const x = box.x + box.width - 18;
    const y = box.y + @min(box.height, 36) / 2;
    const ink = if (hover or active) edge else muted;
    switch (kind) {
        .edit => {
            rl.drawLineEx(v2(x - 4, y + 4), v2(x + 4, y - 4), 4, ink);
            rl.drawLineEx(v2(x + 5, y - 5), v2(x + 7, y - 7), 4, ink);
            rl.drawTriangle(v2(x - 5, y + 3), v2(x - 7, y + 7), v2(x - 3, y + 5), ink);
        },
        .pick, .expanded => {
            const d: f32 = if (kind == .expanded) -3 else 3;
            rl.drawLineEx(v2(x - 6, y - d), v2(x, y + d), 3, ink);
            rl.drawLineEx(v2(x, y + d), v2(x + 6, y - d), 3, ink);
        },
        .typing, .invalid => {},
    }
}

pub const fitName = hud.fitName;

pub fn fieldTile(font: rl.Font, box: rl.Rectangle, value: [:0]const u8, kind: FieldKind, size: f32) void {
    fieldFrame(box, kind, hovered(box));
    text(font, value, box.x + field_inset, middleY(box, size), size, pen);
}

pub fn surfacePanel(box: rl.Rectangle) void {
    rl.drawRectangleRec(box, surface);
    hud.panelBorder(box, pen.a);
}

pub fn dim(v: hud.View) void {
    hud.rect(0, 0, v.w, v.h, hud.scrim);
}

pub fn caret(x: f32, y: f32, height: f32) void {
    hud.rect(x + 1, y, 2, height, chosen);
}

pub const Size = struct {
    pub const headline: f32 = 31;
    pub const title: f32 = 30;
    pub const dialog: f32 = 29;
    pub const heading: f32 = 27;
    pub const subheading: f32 = 26;
    pub const input: f32 = 24;
    pub const section: f32 = 23;
    pub const subject: f32 = 22;
    pub const value: f32 = 21;
    pub const button: f32 = 20;
    pub const body: f32 = 19;
    pub const small: f32 = 18;
    pub const caption: f32 = 17;
    pub const tab: f32 = 16;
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
    if (hovered(box)) rl.drawRectangleLinesEx(box, 2, hover_trim);
}

pub fn middleY(box: rl.Rectangle, size: f32) f32 {
    return box.y + (box.height - size) / 2;
}

pub fn button(font: rl.Font, box: rl.Rectangle, label: [:0]const u8, colors: RowColors, size: f32) void {
    rl.drawRectangleRec(box, colors.fill);
    hoverOutline(box);
    const actual = hud.fitSize(font, label, size, box.width - 6);
    text(font, label, centeredX(font, box, label, actual), middleY(box, actual), actual, colors.ink);
}

pub fn labeledTile(font: rl.Font, box: rl.Rectangle, label: [:0]const u8, inset: f32, colors: RowColors, size: f32) void {
    rl.drawRectangleRec(box, colors.fill);
    hoverOutline(box);
    const actual = hud.fitSize(font, label, size, box.width - inset - 4);
    text(font, label, box.x + inset, middleY(box, actual), actual, colors.ink);
}

pub fn toggleButton(font: rl.Font, box: rl.Rectangle, label: [:0]const u8, on: bool, size: f32) void {
    button(font, box, label, tabColors(on), size);
}

pub const RowColors = struct { fill: rl.Color, ink: rl.Color };

pub const accent = RowColors{ .fill = chosen, .ink = forest };
pub const quiet = RowColors{ .fill = tile, .ink = muted };
pub const secondary = RowColors{ .fill = soft_fill, .ink = pen };
pub const approve = RowColors{ .fill = confirm, .ink = forest };
pub const danger = RowColors{ .fill = warn, .ink = forest };
pub const menu_row = RowColors{ .fill = surface, .ink = pen };
pub const category_row = RowColors{ .fill = forest, .ink = moss_ink };

pub fn rowColors(active: bool) RowColors {
    return if (active) .{ .fill = moss_ink, .ink = forest } else .{ .fill = row_fill, .ink = pen };
}

pub fn railColors(active: bool) RowColors {
    return if (active) accent else .{ .fill = tile, .ink = pen };
}

pub fn tileColors(active: bool) RowColors {
    return if (active) accent else rowColors(false);
}

pub fn tabColors(active: bool) RowColors {
    return if (active) accent else secondary;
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
    .delete = "Delete",
    .copy = "Copy",
    .paste = "Paste",
    .duplicate = "Duplicate",
    .reroll = "Re-roll",
    .undo = "Undo",
    .redo = "Redo",
    .save = "Save",
    .focus = "Focus",
    .playtest = "Playtest",
    .preview = "Preview",
    .isolate = "Isolate",
});

pub fn keyHint(comptime k: Key) [:0]const u8 {
    return comptime controls.actionHint(k.hint(), key_verbs.get(k));
}

pub fn choiceRect(v: hud.View, top: f32, i: usize, layout: ChoiceLayout) rl.Rectangle {
    const height: f32 = switch (layout) {
        .full => 50,
        .compact => 38,
    };
    return stack(inspectorRow(v, top, height), height + choice_gap, i);
}

const choice_gap = 5;

pub const ChoiceLayout = enum { full, compact };

pub fn choiceRow(font: rl.Font, box: rl.Rectangle, label: [:0]const u8, option: [:0]const u8, colors: RowColors, layout: ChoiceLayout) void {
    rl.drawRectangleRec(box, colors.fill);
    hoverOutline(box);
    if (layout == .compact) {
        stepArrows(font, box, middleY(box, Size.value), Size.value, colors.ink);
        const inset = 24;
        const room = box.width - 2 * inset - 6;
        const scale = pairFit(font, label, Size.caption, option, Size.value, room);
        text(font, label, box.x + inset, middleY(box, Size.caption * scale), Size.caption * scale, colors.ink);
        textRight(font, option, box, inset, middleY(box, Size.value * scale), Size.value * scale, colors.ink);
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
    const room = row.width - style.label_x - style.value_inset - 6;
    const scale = pairFit(font, label, style.label_size, value, Size.body, room);
    text(font, label, row.x + style.label_x, row.y + 1, style.label_size * scale, pen);
    textRight(font, value, row, style.value_inset, row.y + style.value_y, Size.body * scale, pen);
}

fn pairFit(font: rl.Font, label: [:0]const u8, label_size: f32, value: [:0]const u8, value_size: f32, room: f32) f32 {
    return @min(1, room / @max(1, hud.width(font, label, label_size, 0) + hud.width(font, value, value_size, 0)));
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

const whole_text = text_format.Format("{d:.0}", .{f32});
const decimal_text = text_format.Format("{d:.2}", .{f32});
const percent_text = text_format.Format("{d:.0}%", .{f32});
pub const ValueBuffer = text_format.Shared(.{ whole_text, decimal_text, percent_text });

pub fn valueText(buf: *ValueBuffer, step: f32, value: f32) [:0]const u8 {
    return if (step >= 1) whole_text.print(buf, .{value}) else decimal_text.print(buf, .{value});
}

pub fn percentText(buf: *ValueBuffer, value: f32) [:0]const u8 {
    return percent_text.print(buf, .{value});
}

pub fn knob(track: rl.Rectangle, t: f32) void {
    const x = track.x + track.width * t;
    hud.rect(x - 5, track.y - 6, 10, track.height + 12, forest);
    hud.rect(x - 3, track.y - 4, 6, track.height + 8, pen);
}

pub fn gauge(track: rl.Rectangle, t: f32, fill: rl.Color) void {
    rl.drawRectangleRec(track, rule);
    hud.rect(track.x, track.y, track.width * t, track.height, fill);
    knob(track, t);
}

const controls = @import("controls.zig");
const editor_input = @import("editor_input.zig");

pub const Navigation = struct {
    menu: controls.MenuInput = .{},
    dt: f32 = 0,
    home: bool = false,
    end: bool = false,
    wheel: f32 = 0,
};

pub fn listCommands(pad: bool, action: ?[:0]const u8) hud.CommandRow {
    var commands = hud.CommandRow{ .pad = pad };
    if (action) |verb| {
        commands.action(browseGlyph(pad), "Browse");
        commands.bind(controls.bindings.confirm, verb);
    }
    commands.bind(controls.bindings.back, "Back");
    return commands;
}

pub fn browseGlyph(pad: bool) [:0]const u8 {
    const Icon = @import("prompt_text.zig").Icon;
    return if (pad) Icon.ls.text() else comptime Icon.up.text() ++ Icon.down.text();
}

pub fn backspaceName(value: *map_names.Name) void {
    if (value.len == 0) return;
    value.len = @intCast(calc.charStart(&value.buffer, value.len - 1));
}

pub fn popupTop(anchor: rl.Rectangle, height: f32, gap_below: f32, gap_above: f32, bottom: f32) f32 {
    const below = anchor.y + anchor.height + gap_below;
    return if (below + height <= bottom) below else anchor.y - height - gap_above;
}

pub fn currentMark(row: rl.Rectangle, x: f32, y: f32, focused: bool) void {
    hud.rect(row.x + x, row.y + y, 4, row.height - 2 * y, if (focused) forest else chosen);
}

pub const ListCount = text_format.Format("{d} / {d}", .{ usize, usize });

pub fn listCount(buf: *ListCount.Buffer, focus: ListFocus, count: usize) [:0]const u8 {
    return ListCount.print(buf, .{ focus.index + 1, count });
}

pub const Scrollbar = struct {
    width: f32,
    min_thumb: f32,
    track_color: rl.Color,
    thumb_color: rl.Color,

    pub fn rail(s: Scrollbar, right: f32, y: f32, height: f32) rl.Rectangle {
        return rl.Rectangle.init(right - s.width, y, s.width, height);
    }

    pub fn thumb(s: Scrollbar, height: f32, shown: f32, total: f32) f32 {
        return @max(s.min_thumb, height * shown / total);
    }

    pub const Drag = struct {
        grab: ?f32 = null,

        pub fn update(d: *Drag, mouse: rl.Vector2, menu: controls.MenuInput, track: rl.Rectangle, bar: f32, position: f32) ?f32 {
            const travel = track.height - bar;
            if (menu.mouse_pressed or (!menu.mouse_down and !menu.mouse_released)) d.grab = null;
            if (travel <= 0) return null;
            const y = mouse.y - track.y;
            if (menu.clicked(mouse, track)) {
                const offset = y - travel * position;
                d.grab = if (offset >= 0 and offset <= bar) offset else bar / 2;
            }
            const grab = d.grab orelse return null;
            if (!menu.mouse_down or menu.mouse_released) d.grab = null;
            return std.math.clamp((y - grab) / travel, 0, 1);
        }
    };

    pub fn draw(s: Scrollbar, track: rl.Rectangle, thumb_height: f32, scrolled: f32, range: f32) void {
        rl.drawRectangleRec(track, s.track_color);
        hud.rect(track.x, track.y + (track.height - thumb_height) * scrolled / range, track.width, thumb_height, s.thumb_color);
    }
};

pub const list_bar = Scrollbar{ .width = 10, .min_thumb = 20, .track_color = forest, .thumb_color = chosen };
const prefix_seconds = 0.85;

pub const ListFocus = struct {
    first: usize = 0,
    index: usize = 0,
    drag: Scrollbar.Drag = .{},
    repeat: controls.Repeat = .{},
    prefix: map_names.Name = .{},
    timeout: f32 = 0,

    pub fn reveal(f: *ListFocus, index: usize, rows: usize) void {
        f.index = index;
        f.first = std.math.clamp(f.first, (index + 1) -| rows, index);
    }

    pub fn firstShown(f: ListFocus, count: usize, rows: usize) usize {
        return @min(f.first, count -| rows);
    }

    pub fn navigate(f: *ListFocus, nav: Navigation, count: usize, rows: usize) bool {
        if (count == 0) return false;
        const step = f.repeat.vertical(nav.menu, nav.dt);
        if (!nav.home and !nav.end and step == 0 and nav.wheel == 0) return false;
        f.prefix = .{};
        if (nav.home) {
            f.reveal(0, rows);
        } else if (nav.end) {
            f.reveal(count - 1, rows);
        } else if (step != 0) {
            f.reveal(if (step < 0) f.index -| 1 else @min(count - 1, f.index + 1), rows);
        } else {
            const amount: usize = @intFromFloat(@max(1, @round(@abs(nav.wheel))));
            f.first = if (nav.wheel > 0) f.first -| amount else @min(count -| rows, f.first + amount);
            f.index = std.math.clamp(f.index, f.first, @min(count, f.first + rows) - 1);
        }
        return true;
    }

    pub fn update(f: *ListFocus, in: editor_input.Input, names: []const []const u8, extra: usize, rows: usize) void {
        const count = names.len + extra;
        if (count == 0 or f.navigate(.{ .menu = in.menu, .dt = in.dt, .home = in.home, .end = in.end, .wheel = in.wheel }, count, rows)) return;
        f.timeout -= in.dt;
        if (f.timeout <= 0) f.prefix = .{};
        if (in.backspace and f.prefix.len > 0) {
            backspaceName(&f.prefix);
            f.timeout = prefix_seconds;
            if (f.prefix.len == 0) return;
        } else if (in.typed.len == 0 or in.ctrl or in.alt) return;
        const old = f.prefix.len;
        f.prefix.appendSlice(in.typed.constSlice()) catch return;
        f.timeout = prefix_seconds;
        for (names, extra..) |name, i| {
            if (std.ascii.startsWithIgnoreCase(name, f.prefix.constSlice())) return f.reveal(i, rows);
        }
        f.prefix.len = old;
    }

    pub fn confirmed(in: editor_input.Input) bool {
        return in.pressed or in.enter or in.menu.confirm;
    }

    pub fn chosen(f: ListFocus, in: editor_input.Input, mouse: rl.Vector2, visible: usize, rows: anytype) ?usize {
        for (0..visible) |i| {
            if (if (in.pressed) rl.checkCollisionPointRec(mouse, rows.row(i)) else f.first + i == f.index) return i;
        }
        return null;
    }

    pub fn updateBar(f: *ListFocus, mouse: rl.Vector2, menu: controls.MenuInput, first: rl.Rectangle, last: rl.Rectangle, count: usize, rows: usize) bool {
        if (count <= rows) {
            f.drag = .{};
            return false;
        }
        const track = barTrack(first, last);
        const thumb = list_bar.thumb(track.height, @floatFromInt(rows), @floatFromInt(count));
        const range: f32 = @floatFromInt(count - rows);
        const position = @as(f32, @floatFromInt(f.first)) / range;
        const t = f.drag.update(mouse, menu, track, thumb, position) orelse return false;
        if (menu.mouse_pressed) {
            const y = mouse.y - track.y;
            const top = position * (track.height - thumb);
            if (y < top or y > top + thumb) f.index = @intFromFloat(y / track.height * @as(f32, @floatFromInt(count)));
        }
        f.first = @intFromFloat(@round(t * range));
        f.index = std.math.clamp(f.index, f.first, f.first + rows - 1);
        f.prefix = .{};
        return true;
    }

    pub fn drawBar(f: ListFocus, first: rl.Rectangle, last: rl.Rectangle, count: usize, rows: usize) void {
        if (count <= rows) return;
        const track = barTrack(first, last);
        const thumb = list_bar.thumb(track.height, @floatFromInt(rows), @floatFromInt(count));
        list_bar.draw(track, thumb, @floatFromInt(f.first), @floatFromInt(count - rows));
    }

    fn barTrack(first: rl.Rectangle, last: rl.Rectangle) rl.Rectangle {
        return list_bar.rail(first.x + first.width, first.y, last.y + last.height - first.y);
    }
};
