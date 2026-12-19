const Icon = @import("prompt_text.zig").Icon;
const std = @import("std");
const rl = @import("raylib");
const hud = @import("hud.zig");
const controls = @import("controls.zig");
const calc = @import("calc.zig");
const MenuInput = controls.MenuInput;
const bindings = controls.bindings;
const retro = @import("retro.zig");
const Filter = retro.Filter;
const Game = @import("game.zig").Game;
const character_view = @import("character_view.zig");
const saves = @import("save_slots.zig");

pub const Screen = enum {
    title,
    slots,
    playing,
    paused,
    controls,
    filters,
    debug,
    warp,
    map,
    character,

    fn ownView(screen: Screen) bool {
        return switch (screen) {
            .warp, .map, .character => true,
            .title, .slots, .playing, .paused, .controls, .filters, .debug => false,
        };
    }
};
pub const Row = enum { start, debug, controls, editor, quit, main_menu, continue_game };
const DebugOption = enum {
    coordinates,
    performance,
    watch,

    fn label(option: DebugOption) [:0]const u8 {
        return switch (option) {
            .coordinates => "Coordinates",
            .performance => "Frame timing",
            .watch => "Frame watch",
        };
    }
};
const DebugOptions = std.EnumSet(DebugOption);
const DebugRow = union(enum) { toggle: DebugOption, filter, clock, warp, back };
const pause_rows: []const Row = &.{ .start, .controls, .editor, .debug, .main_menu };
const title_rows: []const Row = &.{ .continue_game, .start, .controls, .editor, .debug, .quit };
const SlotMode = enum { new_game, continue_game };
pub const Launch = union(enum) {
    start_empty: saves.Slot,
    replace: saves.Slot,
    continue_game: saves.Slot,

    pub fn activeSlot(launch: Launch) saves.ActiveSlot {
        return switch (launch) {
            .start_empty => |slot| .{ .slot = slot, .publication = .create },
            .replace, .continue_game => |slot| .{ .slot = slot, .publication = .replace },
        };
    }
};
const ReplaceChoice = enum(usize) {
    start,
    cancel,

    fn label(choice: ReplaceChoice) [:0]const u8 {
        return switch (choice) {
            .start => "Start New Game",
            .cancel => "Cancel",
        };
    }
};
const replace_choices = std.enums.values(ReplaceChoice);
const debug_rows = [_]DebugRow{ .{ .toggle = .coordinates }, .filter, .{ .toggle = .performance }, .{ .toggle = .watch }, .clock, .warp, .back };
const title_debug_rows = rows: {
    var rows: []const DebugRow = &.{};
    for (debug_rows) |row| {
        if (row != .warp) rows = rows ++ [_]DebugRow{row};
    }
    break :rows rows[0..].*;
};
comptime {
    var options = DebugOptions.initEmpty();
    for (debug_rows) |row| {
        if (row != .toggle) continue;
        if (options.contains(row.toggle)) @compileError("Duplicate debug option " ++ @tagName(row.toggle));
        options.insert(row.toggle);
    }
    if (options.count() != std.meta.fields(DebugOption).len) @compileError("Every debug option needs a row");
}
fn debugRowIndex(rows: []const DebugRow, row: DebugRow) usize {
    for (rows, 0..) |entry, i| if (std.meta.eql(entry, row)) return i;
    unreachable;
}
const v2 = rl.Vector2.init;
pub const min_window = v2(760, 480);
const filters_title = "Retro Filters";
pub const warp_title = "Warp to crystal";

const wardrobe = @import("wardrobe.zig");
const cycle = calc.cycle;

const effects = std.enums.values(retro.Effect);
const presets = [_]Filter{ .ps1, .crt, .vhs, .game_boy, .default };
// `.original` is the panel's All Off row; the pixel presets are reached only from the Debug filter row's arrows.
const unlisted_presets = [_]Filter{ .original, .pixel, .hard_pixel };

test "every filter is a panel preset or deliberately unlisted" {
    for (std.enums.values(Filter)) |f| {
        const listed = std.mem.indexOfScalar(Filter, &presets, f) != null;
        const unlisted = std.mem.indexOfScalar(Filter, &unlisted_presets, f) != null;
        try std.testing.expect(listed != unlisted);
    }
}
const filter_entries = entries: {
    var list: []const FilterEntry = &.{};
    for (effects) |e| list = list ++ [_]FilterEntry{.{ .effect = e }};
    for (presets) |p| list = list ++ [_]FilterEntry{.{ .preset = p }};
    break :entries list ++ [_]FilterEntry{ .reset, .off, .close };
};
const filter_rows = filter_entries.len;

fn rowOf(comptime entry: FilterEntry) usize {
    return comptime for (filter_entries, 0..) |e, i| {
        if (std.meta.eql(e, entry)) break i;
    } else unreachable;
}
const reset_row = rowOf(.reset);
const off_row = rowOf(.off);
const back_row = rowOf(.close);
const repeat_delay = controls.repeat_delay;
const coarse_step: f32 = 0.10;
const fine_step: f32 = 0.01;
const glide_rate: f32 = 0.25;
const Repeat = controls.Repeat;

const FilterEntry = union(enum) { effect: retro.Effect, preset: Filter, reset, off, close };

const PresetArrows = struct {
    previous_inset: f32,
    next_inset: f32,
    previous_padding: f32,
    previous_width: f32,
    next_padding: f32,

    fn previousStart(a: PresetArrows, right: f32) f32 {
        return right - a.previous_inset - a.previous_padding;
    }

    fn previousHit(a: PresetArrows, right: f32, x: f32) bool {
        const start = a.previousStart(right);
        return x >= start and x < start + a.previous_width;
    }

    fn nextHit(a: PresetArrows, right: f32, x: f32) bool {
        return x >= right - a.next_inset - a.next_padding;
    }
};

const title_scrim = rl.Color.init(11, 16, 19, 99);
const filters_scrim = rl.Color.init(10, 9, 8, 120);
const row_fill = rl.Color.init(51, 49, 43, 255);
const filter_row_fill = rl.Color.init(64, 53, 36, 245);
const filters_ink = rl.Color.init(188, 177, 155, 255);

fn pointing(input: MenuInput, pad: bool) bool {
    return (!pad and input.mouse_moved) or input.mouse_pressed;
}

const arrow_size = 19;
const debug_value_inset = 16;
const preset_name_gap = 15;
const track_arrow_size = 18;

const FilterPanel = struct {
    x: f32,
    y: f32,
    const width = 620;
    const rule_inset = 35;
    const row_inset = 22;
    const rows_top = 59;
    const chrome = rows_top + 39;
    const margin = 24;
    const row_pitch = @min(26, @divFloor(@as(comptime_int, hud.View.reference_h) - chrome - margin, filter_rows));
    const height = chrome + row_pitch * filter_rows;
    fn init(view: hud.View) FilterPanel {
        return .{ .x = (view.w - width) / 2, .y = (view.h - height) / 2 };
    }
    fn row(p: FilterPanel, i: usize) rl.Rectangle {
        return .{ .x = p.x + row_inset, .y = p.y + rows_top + row_pitch * @as(f32, @floatFromInt(i)), .width = width - 2 * row_inset, .height = row_pitch - 1 };
    }
    fn track(p: FilterPanel, i: usize) rl.Rectangle {
        const b = p.row(i);
        return .{ .x = p.x + width - 174, .y = b.y, .width = 130, .height = b.height };
    }
    fn effect(i: usize) ?retro.Effect {
        return switch (filter_entries[i]) {
            .effect => |e| e,
            else => null,
        };
    }
    fn entry(i: usize) FilterEntry {
        return filter_entries[i];
    }
};

const Layout = struct {
    x: f32,
    y: f32,
    panel_width: f32,
    height: f32,
    pitch: f32,
    const width = 342;
    const left = 54;
    const slots_width = 482;
    const preview = @import("save_preview.zig");
    const thumbnail_height = 60;
    const thumbnail_width = thumbnail_height * preview.width / preview.height;
    const slot_pitch = thumbnail_height + 16;
    const inset = 29;
    const row_inset = 19;
    const arrows = PresetArrows{ .previous_inset = 132, .next_inset = 23, .previous_padding = 9, .previous_width = 33, .next_padding = 8 };
    const rows_top = 91;
    const row_pitch = 49;
    fn centered(view: hud.View, count: usize, panel_width: f32, pitch: f32) Layout {
        const height = rows_top + @as(f32, @floatFromInt(count)) * pitch + 39;
        return .{ .x = left, .y = (view.h - height) / 2, .panel_width = panel_width, .height = height, .pitch = pitch };
    }
    fn withRows(view: hud.View, count: usize) Layout {
        return centered(view, count, width, row_pitch);
    }
    fn pointed(l: Layout, mouse: rl.Vector2, count: usize) ?usize {
        for (0..count) |i| if (rl.checkCollisionPointRec(mouse, l.rowAt(i))) return i;
        return null;
    }
    fn selectRow(l: Layout, current: ?usize, count: usize, input: MenuInput, pad: bool, mouse: rl.Vector2) struct { row: ?usize, clicked: bool } {
        const pointed_row = if (pointing(input, pad)) l.pointed(mouse, count) else null;
        if (pointed_row != null and input.mouse_pressed) return .{ .row = pointed_row, .clicked = true };
        const row = pointed_row orelse current;
        return .{
            .row = if (input.down != input.up) calc.wrapStep(row orelse 0, count, input.down) else row,
            .clicked = false,
        };
    }
    fn drawHeading(l: Layout, font: rl.Font, text: ?[:0]const u8) void {
        hud.borderedPanel(rl.Rectangle.init(l.x, l.y, l.panel_width, l.height), hud.ink);
        if (text) |t| hud.label(font, t, l.x + inset, l.y + 20, 43, 0, hud.ivory);
        hud.rule(l.x + inset, l.y + 76, l.x + l.panel_width - inset, hud.bronze);
    }
    fn drawRow(bounds: rl.Rectangle, font: rl.Font, text: [:0]const u8, selected: bool) void {
        if (selected) hud.panel(bounds, row_fill);
        hud.label(font, text, bounds.x + row_inset, bounds.y + @floor((bounds.height - 30) / 2), 26, 0, if (selected) hud.ivory else hud.dim);
    }
    fn rowAt(l: Layout, index: usize) rl.Rectangle {
        const i: f32 = @floatFromInt(index);
        return .{ .x = l.x + row_inset, .y = l.y + rows_top + i * l.pitch, .width = l.panel_width - 2 * row_inset, .height = l.pitch - 5 };
    }
};

pub fn headFrame(view: hud.View) rl.Rectangle {
    const box = Layout.withRows(view, title_rows.len);
    const first = box.rowAt(0);
    return .{ .x = box.x, .y = box.y, .width = Layout.width, .height = first.y + first.height - box.y };
}

pub const FrozenOverlay = union(enum) {
    paused: Row,
    controls,
    filters: usize,
    debug: struct { row: DebugRow, options: DebugOptions, preset: Filter },
};

pub const pause_panel_right: f32 = Layout.left + Layout.width;

pub const State = struct {
    screen: Screen = .title,
    filter: retro.Settings = retro.Settings.fromPreset(.default),
    selected: Row = .start,
    return_to: Screen = .title,
    debug_from: Screen = .title,
    debug_row: DebugRow = debug_rows[0],
    debug_options: DebugOptions = .initOne(.performance),
    advance_clock: bool = false,
    to_title: bool = false,
    slots:[saves.count]saves.Status = @splat(.empty),
    slot_mode: SlotMode = .new_game,
    slot_row: usize = 0,
    replace_slot: ?saves.Slot = null,
    launch: ?Launch = null,
    slot_error: ?[:0]const u8 = null,
    looks: wardrobe.Looks = .{},
    character: character_view.State = .{},
    character_from: Screen = .paused,
    filter_row: usize = 0,
    drag: ?usize = null,
    vertical: Repeat = .{},
    dial_dir: i8 = 0,
    dial_held: f32 = 0,

    pub fn frozenOverlay(s: *const State) ?FrozenOverlay {
        return switch (s.screen) {
            .paused => .{ .paused = s.selected },
            .controls => .controls,
            .filters => .{ .filters = s.filter_row },
            .debug => .{ .debug = .{ .row = s.debug_row, .options = s.debug_options, .preset = s.filter.preset } },
            .title, .slots, .playing, .warp, .map, .character => null,
        };
    }

    fn debugRows(s: *const State) []const DebugRow {
        return if (s.debug_from == .title) &title_debug_rows else &debug_rows;
    }

    pub fn cancelInteraction(s: *State) void {
        s.drag = null;
        s.character.cancelInteraction();
        s.vertical = .{};
        s.resetDial();
    }

    fn resetDial(s: *State) void {
        s.dial_dir = 0;
        s.dial_held = 0;
    }

    fn showControls(s: *State) void {
        s.return_to = s.screen;
        s.screen = .controls;
    }

    fn showCharacter(s: *State, page: character_view.Page) void {
        s.character_from = s.screen;
        s.screen = .character;
        s.character = .{ .page = page };
    }

    pub fn openCrystal(s: *State, g: *const Game) bool {
        if (s.screen != .playing or !g.atCrystal()) return false;
        s.showCharacter(.crystal);
        s.character.opacity = 1;
        return true;
    }

    pub fn atCrystalMenu(s: *const State, g: *const Game) bool {
        return s.screen == .character and !s.character.page.isTome() and g.resting != null;
    }

    pub fn updateCharacter(s: *State, g: *Game, frame: controls.Frame, size: rl.Vector2, dt: f32) void {
        if (frame.menu.pause and s.character.page.isTome() and s.character_from == .playing) {
            s.character_from = .paused;
            s.selected = .start;
        }
        if (s.character.update(g, frame, size, &s.filter, dt)) s.screen = s.character_from;
    }

    pub fn update(s: *State, input: MenuInput, pad: bool, pointer: rl.Vector2, size: rl.Vector2, dt: f32) bool {
        if (s.screen.ownView()) return false;
        if (s.screen == .playing) {
            if (input.help) {
                s.showControls();
            } else if (input.pause) {
                s.screen = .paused;
                s.selected = .start;
            } else if (input.tome) {
                s.showCharacter(.stats);
            }
            return false;
        }

        const view = hud.View.fromPixels(size);
        const mouse = view.toView(pointer);
        if (s.screen == .slots) {
            s.updateSlots(input, pad, mouse, view);
            return false;
        }
        if (s.screen == .controls) {
            const click_back = input.mouse_pressed and rl.checkCollisionPointRec(mouse, hud.backButton(view.w, view.h));
            if (input.backRequested() or input.help or click_back) s.screen = s.return_to;
            return false;
        }
        if (input.help) {
            s.cancelInteraction();
            s.showControls();
            return false;
        }
        if (s.screen == .filters) {
            s.updateFilters(input, pad, mouse, view, dt);
            return false;
        }
        if (s.screen == .debug) {
            const rows = s.debugRows();
            const layout = Layout.withRows(view, rows.len);
            const selection = layout.selectRow(debugRowIndex(rows, s.debug_row), rows.len, input, pad, mouse);
            s.debug_row = rows[selection.row.?];
            const clicked = selection.clicked;
            const activate = clicked or input.confirm;
            if (input.backRequested() or (activate and s.debug_row == .back)) {
                s.screen = s.debug_from;
            } else if (s.debug_row == .filter) {
                const bounds = layout.rowAt(debugRowIndex(rows, .filter));
                const right = bounds.x + bounds.width;
                const previous = (clicked and Layout.arrows.previousHit(right, mouse.x)) or (!clicked and input.left and !input.right);
                const next = (clicked and Layout.arrows.nextHit(right, mouse.x)) or (!clicked and input.right and !input.left);
                if (previous or next) {
                    s.filter.selectPreset(cycle(Filter, s.filter.preset, next));
                } else if (activate) {
                    s.screen = .filters;
                    s.filter_row = 0;
                    s.cancelInteraction();
                }
            } else if (activate) switch (s.debug_row) {
                .toggle => |option| s.debug_options.toggle(option),
                .clock => s.advance_clock = true,
                .warp => {
                    s.screen = .warp;
                    s.cancelInteraction();
                },
                .filter, .back => unreachable,
            };
            return false;
        }
        if (s.screen == .paused) {
            if (input.backRequested()) {
                s.screen = .playing;
                return false;
            }
            if (input.tome) {
                s.showCharacter(.stats);
                return false;
            }
        }

        const rows = s.menuRows();
        const layout = Layout.withRows(view, rows.len);
        const selection = layout.selectRow(std.mem.indexOfScalar(Row, rows, s.selected), rows.len, input, pad, mouse);
        if (selection.row) |i| s.selected = rows[i];
        if (!input.confirm and !selection.clicked) return false;
        switch (s.selected) {
            .start => if (s.screen == .title) s.showSlots(.new_game) else {
                s.screen = .playing;
            },
            .continue_game => s.showSlots(.continue_game),
            .controls => s.showControls(),
            .editor => {
                s.screen = .map;
                s.cancelInteraction();
            },
            .debug => {
                s.debug_from = s.screen;
                s.screen = .debug;
                s.debug_row = debug_rows[0];
            },
            .quit => return true,
            .main_menu => s.to_title = true,
        }
        return false;
    }

    fn showSlots(s: *State, mode: SlotMode) void {
        s.screen = .slots;
        s.slot_mode = mode;
        s.slot_row = 0;
        s.slot_error = null;
        s.replace_slot = null;
        for (s.slots, 0..) |status, i| {
            if ((mode == .new_game and status == .empty) or (mode == .continue_game and status == .ready)) {
                s.slot_row = i;
                break;
            }
        }
        s.cancelInteraction();
    }

    fn slotRows(s: *const State) usize {
        return if (s.replace_slot != null) replace_choices.len else saves.count + 1;
    }

    fn slotLayout(s: *const State, view: hud.View) Layout {
        if (s.replace_slot != null) return Layout.withRows(view, s.slotRows());
        return Layout.centered(view, s.slotRows(), Layout.slots_width, Layout.slot_pitch);
    }

    fn updateSlots(s: *State, input: MenuInput, pad: bool, mouse: rl.Vector2, view: hud.View) void {
        const n = s.slotRows();
        const layout = s.slotLayout(view);
        const selection = layout.selectRow(s.slot_row, n, input, pad, mouse);
        s.slot_row = selection.row.?;
        const activate = input.confirm or selection.clicked;
        if (s.replace_slot) |slot| {
            const choice: ReplaceChoice = @enumFromInt(s.slot_row);
            if (input.backRequested() or (activate and choice == .cancel)) {
                s.replace_slot = null;
                s.slot_row = @intFromEnum(slot);
            } else if (activate) {
                s.launch = .{ .replace = slot };
            }
            return;
        }
        if (input.backRequested() or (activate and s.slot_row == saves.count)) {
            s.screen = .title;
            return;
        }
        if (!activate) return;
        const slot: saves.Slot = @enumFromInt(s.slot_row);
        const status = s.slots[s.slot_row];
        s.slot_error = null;
        switch (s.slot_mode) {
            .continue_game => if (status == .ready) {
                s.launch = .{ .continue_game = slot };
            },
            .new_game => if (status == .empty) {
                s.launch = .{ .start_empty = slot };
            } else {
                s.replace_slot = slot;
                s.slot_row = @intFromEnum(ReplaceChoice.cancel);
            },
        }
    }

    fn updateFilters(s: *State, input: MenuInput, pad: bool, mouse: rl.Vector2, view: hud.View, dt: f32) void {
        if (input.backRequested()) {
            s.screen = .debug;
            s.cancelInteraction();
            return;
        }
        const p = FilterPanel.init(view);
        if (!input.mouse_down and !input.mouse_pressed and !input.mouse_released) s.drag = null;
        var clicked = false;
        if (s.drag == null and pointing(input, pad)) {
            for (0..filter_rows) |i| {
                if (!rl.checkCollisionPointRec(mouse, p.row(i))) continue;
                if (i != s.filter_row) s.resetDial();
                s.filter_row = i;
                clicked = input.mouse_pressed;
                if (clicked and FilterPanel.effect(i) != null and rl.checkCollisionPointRec(mouse, p.track(i))) s.drag = i;
                break;
            }
        }
        if (s.drag) |i| {
            const track = p.track(i);
            s.filter.set(FilterPanel.effect(i).?, hud.trackFraction(track, mouse.x));
            if (input.mouse_released) s.drag = null;
            return;
        }
        if (clicked) s.vertical = .{};
        const vertical = if (clicked) 0 else s.vertical.vertical(input, dt);
        if (vertical != 0) {
            s.filter_row = calc.wrapStep(s.filter_row, filter_rows, vertical > 0);
            s.resetDial();
        }
        const press = controls.axisStep(input.right, input.left);
        const held = controls.axisStep(input.right_held, input.left_held);
        const entry = FilterPanel.entry(s.filter_row);
        if (entry == .effect) {
            const e = entry.effect;
            var delta: f32 = 0;
            if (press != 0) {
                s.dial_dir = press;
                s.dial_held = 0;
                delta = @as(f32, @floatFromInt(press)) * (if (input.coarse) coarse_step else fine_step);
            } else if (held != 0 and held == s.dial_dir) {
                const before = s.dial_held;
                s.dial_held += dt;
                delta = @as(f32, @floatFromInt(held)) * glide_rate * (@max(0, s.dial_held - repeat_delay) - @max(0, before - repeat_delay));
            } else {
                s.resetDial();
            }
            if (delta != 0) s.filter.set(e, s.filter.value(e) + delta);
            return;
        }
        if (!clicked and !input.confirm) return;
        switch (entry) {
            .effect => unreachable,
            .preset => |preset| s.filter.selectPreset(preset),
            .reset => s.filter.selectPreset(.default),
            .off => s.filter.selectPreset(.original),
            .close => {
                s.screen = .debug;
                s.cancelInteraction();
            },
        }
    }

    pub fn draw(s: *const State, font: rl.Font, pad: bool, phase: f32) void {
        if (s.screen == .playing or s.screen.ownView()) return;
        const view = hud.View.begin();
        defer rl.endMode2D();
        if (s.screen == .controls) {
            hud.controlsPanel(font, view.w, view.h, pad, phase);
            return;
        }
        if (s.screen == .filters) {
            s.drawFilters(font, view, pad);
            return;
        }

        hud.rect(0, 0, view.w, view.h, title_scrim);
        if (s.screen == .slots) return s.drawSlots(font, view);
        const debug = s.screen == .debug;
        const rows = s.menuRows();
        const count = if (debug) s.debugRows().len else rows.len;
        const box = Layout.withRows(view, count);
        box.drawHeading(font, if (debug) rowName(.debug, false) else if (s.screen == .paused) "Paused" else null);
        if (debug) {
            for (s.debugRows(), 0..) |r, i| {
                const bounds = box.rowAt(i);
                Layout.drawRow(bounds, font, switch (r) {
                    .toggle => |option| option.label(),
                    .filter => filters_title,
                    .clock => bindings.advance.name,
                    .warp => warp_title,
                    .back => bindings.back.name,
                }, std.meta.eql(s.debug_row, r));
                var buf: [8]u8 = undefined;
                const value: ?[:0]const u8 = switch (r) {
                    .toggle => |option| if (s.debug_options.contains(option)) "On" else "Off",
                    .clock => hud.clockText(&buf, phase),
                    .filter, .warp, .back => null,
                };
                if (value) |status| hud.right(font, status, bounds.x + bounds.width - debug_value_inset, bounds.y + 8, 23, 0, hud.gild);
                if (r == .filter) {
                    const right = bounds.x + bounds.width;
                    hud.label(font, "<", right - Layout.arrows.previous_inset, bounds.y + 11, arrow_size, 0, hud.gild);
                    hud.right(font, s.filter.preset.displayName(), right - Layout.arrows.next_inset - preset_name_gap, bounds.y + 9, 22, 0, hud.gild);
                    hud.label(font, ">", right - Layout.arrows.next_inset, bounds.y + 11, arrow_size, 0, hud.gild);
                }
            }
        } else {
            for (rows, 0..) |r, i| {
                Layout.drawRow(box.rowAt(i), font, rowName(r, s.screen == .title), r == s.selected);
            }
        }
    }

    fn rowName(r: Row, title: bool) [:0]const u8 {
        return switch (r) {
            .start => if (title) "New Game" else "Resume",
            .continue_game => "Continue",
            .controls => "Controls",
            .debug => "Debug",
            .editor => "Editor",
            .quit => "Quit",
            .main_menu => "Quit to Main Menu",
        };
    }

    fn menuRows(s: *const State) []const Row {
        return if (s.screen == .title) title_rows else pause_rows;
    }

    fn drawSlots(s: *const State, font: rl.Font, view: hud.View) void {
        const box = s.slotLayout(view);
        var heading: [32]u8 = undefined;
        const title: [:0]const u8 = if (s.replace_slot) |slot|
            std.fmt.bufPrintZ(&heading, "Replace slot {d}?", .{slot.number()}) catch unreachable
        else rowName(if (s.slot_mode == .new_game) .start else .continue_game, true);
        box.drawHeading(font, title);
        if (s.replace_slot != null) {
            for (replace_choices) |choice| {
                const row = @intFromEnum(choice);
                Layout.drawRow(box.rowAt(row), font, choice.label(), s.slot_row == row);
            }
        } else {
            for (s.slots, 0..) |status, i| {
                const slot: saves.Slot = @enumFromInt(i);
                var label: [12]u8 = undefined;
                const row = box.rowAt(i);
                Layout.drawRow(row, font, std.fmt.bufPrintZ(&label, "Slot {d}", .{slot.number()}) catch unreachable, s.slot_row == i);
                var right = row.x + row.width - 16;
                const middle = row.y + @floor(row.height / 2);
                switch (status) {
                    .empty => hud.right(font, "Empty", right, middle - 12, 20, 0, hud.gild),
                    .unreadable => hud.right(font, "Unreadable", right, middle - 12, 20, 0, hud.gild),
                    .ready => |summary| {
                        if (summary.thumbnail) |image| {
                            const dest = rl.Rectangle.init(right - Layout.thumbnail_width, middle - Layout.thumbnail_height / 2, Layout.thumbnail_width, Layout.thumbnail_height);
                            const source = rl.Rectangle.init(0, 0, @floatFromInt(image.width), @floatFromInt(image.height));
                            rl.drawTexturePro(image, source, dest, v2(0, 0), 0, .white);
                            rl.drawRectangleLinesEx(dest, 1, hud.bronze);
                            right = dest.x - 16;
                        }
                        var buf: [@import("world.zig").name_capacity + 4]u8 = undefined;
                        var time: saves.Summary.PlayTimeBuffer = undefined;
                        const width = right - row.x - 99;
                        const named = summary.crystal_name.len != 0;
                        const offset: f32 = if (named) 10 else 0;
                        const area = hud.fitName(font, &buf, summary.area.constSlice(), width, 21);
                        hud.right(font, area, right, middle - 22 - offset, 21, 0, hud.gild);
                        if (named) {
                            const crystal = hud.fitName(font, &buf, summary.crystal_name.constSlice(), width, 17);
                            hud.right(font, crystal, right, middle - 8, 17, 0, hud.dim);
                        }
                        hud.right(font, summary.playTime(&time), right, middle + 2 + offset, 18, 0, hud.dim);
                    },
                }
            }
            Layout.drawRow(box.rowAt(saves.count), font, bindings.back.name, s.slot_row == saves.count);
        }
        if (s.slot_error) |err| hud.label(font, err, box.x + Layout.inset, box.y + box.height - 33, 17, 0, hud.gild);
    }

    fn filterHint(comptime pad: bool) [:0]const u8 {
        return comptime controls.actionHint(if (pad) Icon.dpad.text() else controls.arrow_glyphs.horizontal, "Adjust") ++ controls.hints_gap ++ "Hold " ++ bindings.coarse.with(pad, std.fmt.comptimePrint("{d}% steps", .{@as(u32, @intFromFloat(@round(coarse_step * 100)))})) ++ controls.hints_gap ++ bindings.back.with(pad, "Close");
    }




    fn drawFilters(s: *const State, font: rl.Font, view: hud.View, pad: bool) void {
        const p = FilterPanel.init(view);
        const width = FilterPanel.width;
        const height = FilterPanel.height;
        hud.rect(0, 0, view.w, view.h, filters_scrim);
        const panel = rl.Rectangle.init(p.x, p.y, width, height);
        hud.borderedPanel(panel, hud.ink);
        hud.center(font, filters_title, p.x + width / 2, p.y + 12, 32, 0.7, hud.ivory);
        const rule_inset = FilterPanel.rule_inset;
        hud.rule(p.x + rule_inset, p.y + 50, p.x + width - rule_inset, hud.bronze);
        for (0..filter_rows) |i| {
            const b = p.row(i);
            const selected = i == s.filter_row;
            if (selected) {
                hud.panel(b, filter_row_fill);
                hud.rule(b.x, b.y, b.x + b.width, hud.bronze);
                hud.rule(b.x, b.y + b.height - 1, b.x + b.width, hud.bronze);
            }
            var buf: [60]u8 = undefined;
            const name: [:0]const u8 = switch (FilterPanel.entry(i)) {
                .effect => |e| blk: {
                const strength = s.filter.value(e);
                const track = p.track(i);
                const y = track.y + 7;
                hud.framed(.{ .x = track.x, .y = y, .width = track.width, .height = 10 }, hud.bronze, hud.ink, 1);
                hud.rect(track.x + 1, y + 1, (track.width - 2) * strength, 8, hud.bronze);
                hud.rect(track.x + 1, y + 1, (track.width - 2) * strength, 1, hud.gild);
                if (selected) {
                    hud.label(font, "<", track.x - 18, y - 7, track_arrow_size, 0, hud.gild);
                    hud.label(font, ">", track.x + track.width + 6, y - 7, track_arrow_size, 0, hud.gild);
                }
                break :blk if (strength == 0) std.fmt.bufPrintZ(&buf, "{s}   Off", .{e.displayName()}) catch unreachable else std.fmt.bufPrintZ(&buf, "{s}   {d:.1}%", .{ e.displayName(), strength * 100 }) catch unreachable;
                },
                .preset => |preset| std.fmt.bufPrintZ(&buf, "Preset   {s}", .{preset.displayName()}) catch unreachable,
                .reset => "Reset to Default",
                .off => "All Off",
                .close => "Close",
            };
            hud.label(font, name, b.x + 23, b.y + 1, 20, 0, if (selected) hud.ivory else filters_ink);
        }
        hud.rule(p.x + rule_inset, p.y + height - 35, p.x + width - rule_inset, hud.bronze);
        hud.center(font, controls.byPad(pad, filterHint), p.x + width / 2, p.y + height - 30, 16, 0, hud.gild);
    }

    pub fn drawCursor(s: *const State, icon: *retro.Screen, seconds: f32) !void {
        const view = hud.View.screen();
        const row = switch (s.screen) {
            .title, .paused => Layout.withRows(view, s.menuRows().len).rowAt(std.mem.indexOfScalar(Row, s.menuRows(), s.selected) orelse 0),
            .slots => s.slotLayout(view).rowAt(s.slot_row),
            .debug => Layout.withRows(view, s.debugRows().len).rowAt(debugRowIndex(s.debugRows(), s.debug_row)),
            .filters => FilterPanel.init(view).row(s.filter_row),
            .playing, .controls, .warp, .map, .character => return,
        };
        const compact = s.screen == .filters;
        const size = if (compact) @min(21, row.height) else @as(f32, 28);
        const center = row.x + (if (compact) @as(f32, 11) else 3);
        const dest = rl.Rectangle.init((center - size / 2) * view.scale, (row.y + (row.height - size) / 2) * view.scale, size * view.scale, size * view.scale);
        try @import("menu_ring.zig").draw(icon, &s.filter, dest, seconds);
    }

    pub fn drawTitle(s: *const State, layer: *retro.Screen, font: rl.Font, seconds: f32) !void {
        if (s.screen != .title) return;
        const view = hud.View.screen();
        const box = Layout.withRows(view, title_rows.len);
        const name = @import("world.zig").app_name;
        const pad = 8;
        const size = 64;
        const height = size + 2 * pad;
        const width = hud.width(font, name, size, 0) + 2 * pad;
        const dest = rl.Rectangle.init((box.x + Layout.inset - pad) * view.scale, (box.y + 7 - pad) * view.scale, width * view.scale, height * view.scale);
        try layer.prepareGraphic(&s.filter, dest);
        if (layer.title_font != font.texture.id) {
            layer.begin(.blank);
            const scale = @as(f32, @floatFromInt(layer.target.?.texture.height)) / height;
            hud.label(font, name, pad * scale, pad * scale, size * scale, 0, hud.ivory);
            rl.endTextureMode();
            layer.title_font = font.texture.id;
        }
        layer.presentAt(&s.filter, seconds, dest);
    }
};

test "default startup and reset restore the selected filter mix" {
    var s = State{};
    const startup = s.filter;
    const expected = retro.Settings.fromPreset(.default);
    try std.testing.expectEqual(expected, startup);
    try std.testing.expectEqual(@as(f32, 0.15), startup.value(.edges));
    s.screen = .filters;
    s.filter.selectPreset(.vhs);
    s.filter_row = reset_row;
    _ = s.update(.{ .confirm = true }, true, v2(0, 0), v2(1280, 720), @import("driver.zig").frame_dt);
    try std.testing.expectEqual(startup, s.filter);
}

test "coordinates toggle from the pause menu survives resuming play" {
    var s = State{ .screen = .paused, .selected = .debug };
    const pos = v2(0, 0);
    _ = s.update(.{ .confirm = true }, true, pos, min_window, 0);
    try std.testing.expectEqual(.debug, s.screen);
    _ = s.update(.{ .confirm = true }, true, pos, min_window, 0);
    try std.testing.expect(s.debug_options.contains(.coordinates));
    _ = s.update(.{ .back = true }, true, pos, min_window, 0);
    try std.testing.expectEqual(.paused, s.screen);
    _ = s.update(.{ .back = true }, true, pos, min_window, 0);
    try std.testing.expect(s.screen == .playing and s.debug_options.contains(.coordinates));
}

test "the crystal menu opens when seated and backing out of a submenu stays seated" {
    const area = try @import("arena.zig").testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    var s = State{ .screen = .playing };
    try std.testing.expect(!s.openCrystal(&g));
    try std.testing.expectEqual(Screen.playing, s.screen);
    const zero = @import("game.zig").zero;
    g.resting = .{ .crystal = 0, .from = zero, .seat = zero, .face_from = zero, .face_to = zero, .age = 8, .renewed = true };
    s.screen = .paused;
    try std.testing.expect(!s.openCrystal(&g));
    try std.testing.expectEqual(Screen.paused, s.screen);
    s.screen = .playing;
    try std.testing.expect(s.openCrystal(&g));
    try std.testing.expect(s.screen == .character and s.character.page == .crystal);
    s.updateCharacter(&g, .{ .menu = .{ .confirm = true } }, min_window, 0.25);
    try std.testing.expectEqual(character_view.Page.passives, s.character.page);
    s.updateCharacter(&g, .{ .menu = .{ .back = true } }, min_window, 0.25);
    try std.testing.expect(s.character.page == .crystal and g.atCrystal());
    s.updateCharacter(&g, .{ .menu = .{ .back = true } }, min_window, 0.25);
    try std.testing.expect(s.screen == .character and g.resting.?.rising != null);
    while (g.crystalCloseUp()) g.update(.{}, area);
    s.updateCharacter(&g, .{}, min_window, 0.25);
    try std.testing.expect(s.screen == .playing and g.restCurtain() > 0.99);
    try std.testing.expect(!s.openCrystal(&g));
}

test "the Tome shortcut returns to play or opens the game menu on Select" {
    const area = try @import("arena.zig").testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    var s = State{ .screen = .playing };
    const pointer = v2(0, 0);
    _ = s.update(.{ .tome = true }, true, pointer, min_window, 0);
    try std.testing.expect(s.screen == .character and s.character.page == .stats);
    s.character.opacity = 1;
    s.updateCharacter(&g, .{ .menu = .{ .tome = true }, .pointer = pointer }, min_window, 0.2);
    try std.testing.expectEqual(Screen.playing, s.screen);
    _ = s.update(.{ .tome = true }, true, pointer, min_window, 0);
    s.character.opacity = 1;
    s.updateCharacter(&g, .{ .menu = .{ .pause = true }, .pointer = pointer }, min_window, 0.2);
    try std.testing.expect(s.screen == .paused and s.selected == .start);
    _ = s.update(.{ .tome = true }, true, pointer, min_window, 0);
    s.character.opacity = 1;
    s.updateCharacter(&g, .{ .menu = .{ .back = true }, .pointer = pointer }, min_window, 0.2);
    try std.testing.expectEqual(Screen.paused, s.screen);
}

test "Editor is available directly from the title and pause menus" {
    for ([_]Screen{ .title, .paused }) |screen| {
        var s = State{ .screen = screen, .selected = .editor };
        _ = s.update(.{ .confirm = true }, true, v2(0, 0), min_window, 0);
        try std.testing.expectEqual(.map, s.screen);
    }
}

test "warping to a crystal is offered only with a game in progress" {
    const pos = v2(0, 0);
    for ((State{ .debug_from = .title }).debugRows()) |row| try std.testing.expect(row != .warp);
    var s = State{ .screen = .debug, .debug_from = .paused, .debug_row = .warp };
    _ = s.update(.{ .confirm = true }, true, pos, min_window, 0);
    try std.testing.expectEqual(Screen.warp, s.screen);
    try std.testing.expect(!s.update(.{ .back = true }, true, pos, min_window, 0));
    try std.testing.expectEqual(Screen.warp, s.screen);
}

test "the game menu returns to the title instead of quitting" {
    var s = State{ .screen = .paused, .selected = .main_menu };
    try std.testing.expect(std.mem.indexOfScalar(Row, pause_rows, .quit) == null);
    try std.testing.expect(!s.update(.{ .confirm = true }, true, v2(0, 0), min_window, 0));
    try std.testing.expect(s.to_title);
}

test "new game and continue select separate slots and replacing asks for confirmation" {
    var s = State{};
    s.slots[0] = .{ .ready = .{ .area = @import("world.zig").boundedName("Mirevein Coast") } };
    const pos = v2(0, 0);
    const select = MenuInput{ .confirm = true };
    _ = s.update(select, true, pos, min_window, 0);
    try std.testing.expectEqual(@as(usize, 1), s.slot_row);
    _ = s.update(select, true, pos, min_window, 0);
    try std.testing.expectEqual(Launch{ .start_empty = .two }, s.launch.?);
    try std.testing.expectEqual(saves.ActiveSlot{ .slot = .two, .publication = .create }, s.launch.?.activeSlot());
    s.launch = null;
    _ = s.update(.{ .up = true }, true, pos, min_window, 0);
    _ = s.update(select, true, pos, min_window, 0);
    try std.testing.expectEqual(saves.Slot.one, s.replace_slot.?);
    try std.testing.expectEqual(@intFromEnum(ReplaceChoice.cancel), s.slot_row);
    try std.testing.expect(s.launch == null);
    _ = s.update(.{ .up = true }, true, pos, min_window, 0);
    _ = s.update(select, true, pos, min_window, 0);
    try std.testing.expectEqual(Launch{ .replace = .one }, s.launch.?);
    try std.testing.expectEqual(saves.ActiveSlot{ .slot = .one, .publication = .replace }, s.launch.?.activeSlot());
    s.launch = null;
    _ = s.update(.{ .back = true }, true, pos, min_window, 0);
    try std.testing.expect(s.replace_slot == null);
    _ = s.update(.{ .back = true }, true, pos, min_window, 0);
    _ = s.update(.{ .up = true }, true, pos, min_window, 0);
    _ = s.update(select, true, pos, min_window, 0);
    try std.testing.expectEqual(@as(usize, 0), s.slot_row);
    _ = s.update(select, true, pos, min_window, 0);
    try std.testing.expectEqual(Launch{ .continue_game = .one }, s.launch.?);
    try std.testing.expectEqual(saves.ActiveSlot{ .slot = .one, .publication = .replace }, s.launch.?.activeSlot());
}

test "the slot image and text share a click target at compact and wide sizes" {
    for ([_]rl.Vector2{ min_window, v2(1920, 1080) }) |size| {
        const view = hud.View.fromPixels(size);
        var s = State{ .screen = .slots, .slot_mode = .continue_game };
        s.slots[1] = .{ .ready = .{ .area = @import("world.zig").boundedName("Mirevein Coast") } };
        const box = s.slotLayout(view);
        const row = box.rowAt(1);
        try std.testing.expect(row.height >= Layout.thumbnail_height and row.x + row.width <= view.w);
        try std.testing.expect(box.y >= 0 and box.rowAt(saves.count).y + row.height < view.h);
        const pointer = v2((row.x + row.width - 35) * view.scale, (row.y + row.height - 10) * view.scale);
        try std.testing.expect(!s.update(.{ .mouse_pressed = true }, false, pointer, size, 0));
        try std.testing.expectEqual(Launch{ .continue_game = .two }, s.launch.?);
    }
}

test "debug menu centers its own rows and accepts clicks at their displayed positions" {
    const view = hud.View.fromPixels(min_window);
    const box = Layout.withRows(view, debug_rows.len);
    const bottom = box.y + box.height;
    try std.testing.expectApproxEqAbs(box.y, view.h - bottom, 0.001);
    var state = State{ .screen = .debug, .debug_from = .paused };
    const back = box.rowAt(debugRowIndex(&debug_rows, .back));
    const pointer = v2((back.x + back.width / 2) * view.scale, (back.y + back.height / 2) * view.scale);
    try std.testing.expect(!state.update(.{ .mouse_pressed = true }, false, pointer, min_window, 0));
    try std.testing.expectEqual(Screen.paused, state.screen);
}

test "title, pause, controls, and filter retain their context" {
    const last = Filter.original;
    const size = v2(1280, 720);
    const pos = v2(0, 0);
    var s = State{};
    _ = s.update(.{ .up = true }, true, pos, size, @import("driver.zig").frame_dt);
    _ = s.update(.{ .up = true }, true, pos, size, 0);
    _ = s.update(.{ .up = true }, true, pos, size, 0);
    _ = s.update(.{ .confirm = true }, true, pos, size, 0);
    _ = s.update(.{ .down = true }, true, pos, size, 0);
    _ = s.update(.{ .left = true }, true, pos, size, 0);
    try std.testing.expectEqual(last, s.filter.preset);
    _ = s.update(.{ .help = true }, false, pos, size, @import("driver.zig").frame_dt);
    _ = s.update(.{ .back = true }, true, pos, size, @import("driver.zig").frame_dt);
    try std.testing.expect(s.screen == .debug and s.debug_row == .filter);
    _ = s.update(.{ .back = true }, true, pos, size, 0);
    try std.testing.expect(s.screen == .title and s.selected == .debug);
    s.screen = .playing;
    _ = s.update(.{ .help = true }, false, pos, size, @import("driver.zig").frame_dt);
    _ = s.update(.{ .pause = true }, false, pos, size, @import("driver.zig").frame_dt);
    try std.testing.expectEqual(.playing, s.screen);
    _ = s.update(.{ .pause = true }, true, pos, size, @import("driver.zig").frame_dt);
    try std.testing.expect(s.screen == .paused and s.selected == .start and s.filter.preset == last);
    _ = s.update(.{ .back = true }, true, pos, size, @import("driver.zig").frame_dt);
    try std.testing.expectEqual(.playing, s.screen);
}

test "pointer uses scaled row bounds, filter arrows, and an explicit quit row" {
    const size = v2(960, 540);
    const view = hud.View.fromPixels(size);
    const r = Layout.withRows(view, title_debug_rows.len).rowAt(debugRowIndex(&title_debug_rows, .filter));
    const left = v2((Layout.arrows.previousStart(r.x + r.width) + Layout.arrows.previous_width / 2) * view.scale, (r.y + 20) * view.scale);
    var s = State{ .screen = .debug };
    _ = s.update(.{ .mouse_pressed = true }, false, left, size, @import("driver.zig").frame_dt);
    try std.testing.expect(s.debug_row == .filter and s.filter.preset == .original);
    _ = s.update(.{ .right = true }, false, left, size, @import("driver.zig").frame_dt);
    try std.testing.expectEqual(.default, s.filter.preset);
    try std.testing.expect(!s.update(.{ .mouse_pressed = true }, false, v2(0, 0), size, @import("driver.zig").frame_dt));
    _ = s.update(.{ .back = true }, false, left, size, 0);
    const q = Layout.withRows(view, title_rows.len).rowAt(std.mem.indexOfScalar(Row, title_rows, .quit).?);
    try std.testing.expect(s.update(.{ .mouse_pressed = true }, false, v2((q.x + 8) * view.scale, (q.y + 8) * view.scale), size, @import("driver.zig").frame_dt));
}

test "clicking Close during navigation leaves the filter unchanged" {
    const view = hud.View.fromPixels(min_window);
    const close = FilterPanel.init(view).row(back_row);
    var s = State{ .screen = .filters };
    const before = s.filter;
    s.updateFilters(.{ .mouse_pressed = true, .up = true }, false, v2(close.x + 4, close.y + 4), view, 0.01);
    try std.testing.expectEqual(Screen.debug, s.screen);
    try std.testing.expectEqualDeep(before, s.filter);
}

test "all effects are navigable and a held controller direction repeats after a delay" {
    const size = min_window;
    const mouse = v2(0, 0);
    var s = State{ .screen = .debug, .debug_row = .filter, .debug_from = .paused, .filter = .{} };
    _ = s.update(.{ .confirm = true }, true, mouse, size, 0.01);
    try std.testing.expect(s.screen == .filters and s.debug_from == .paused);
    for (effects) |e| {
        if (e != effects[0]) _ = s.update(.{ .down = true }, true, mouse, size, 0.01);
        try std.testing.expectEqual(e, FilterPanel.effect(s.filter_row).?);
        _ = s.update(.{ .right = true }, true, mouse, size, 0.01);
        try std.testing.expectApproxEqAbs(@as(f32, 0.01), s.filter.value(e), 1e-5);
    }
    const last = effects[effects.len - 1];
    _ = s.update(.{ .right_held = true }, true, mouse, size, 0.10);
    try std.testing.expectApproxEqAbs(@as(f32, 0.01), s.filter.value(last), 1e-5);
    for (0..3) |_| _ = s.update(.{ .right_held = true }, true, mouse, size, 0.10);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0225), s.filter.value(last), 1e-5);
    s.filter.set(last, 0.25);
    for (0..3) |_| _ = s.update(.{ .left = true, .coarse = true }, true, mouse, size, 0.01);
    try std.testing.expectEqual(@as(f32, 0), s.filter.value(last));
    _ = s.update(.{ .down = true }, true, mouse, size, 0.01);
    _ = s.update(.{ .confirm = true }, true, mouse, size, 0.01);
    try std.testing.expectEqual(retro.Settings.fromPreset(.ps1), s.filter);
    s.filter_row = rowOf(.{ .preset = .default });
    _ = s.update(.{ .confirm = true }, true, mouse, size, 0.01);
    const startup = (State{}).filter;
    try std.testing.expectEqual(startup, s.filter);
    s.filter.set(.grain, 1);
    s.filter_row = reset_row;
    _ = s.update(.{ .confirm = true }, true, mouse, size, 0.01);
    try std.testing.expectEqual(startup, s.filter);
    s.filter_row = off_row;
    _ = s.update(.{ .confirm = true }, true, mouse, size, 0.01);
    try std.testing.expect(!s.filter.active());
    _ = s.update(.{ .back = true }, true, mouse, size, 0.01);
    try std.testing.expect(s.screen == .debug and s.debug_row == .filter);
}

test "drag retains its slider when the pointer passes over another row and stops on release" {
    const size = min_window;
    const view = hud.View.fromPixels(size);
    const panel = FilterPanel.init(view);
    const track = panel.track(0);
    const middle = v2((track.x + track.width / 2) * view.scale, (track.y + 5) * view.scale);
    const low = v2((track.x - 10) * view.scale, (panel.track(2).y + 5) * view.scale);
    var s = State{ .screen = .filters };
    _ = s.update(.{ .mouse_pressed = true, .mouse_down = true }, false, middle, size, 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), s.filter.value(effects[0]), 1e-5);
    _ = s.update(.{ .mouse_moved = true, .mouse_down = true }, false, low, size, 0.01);
    try std.testing.expectEqual(@as(f32, 0), s.filter.value(effects[0]));
    try std.testing.expectEqual(@as(?usize, 0), s.drag);
    _ = s.update(.{}, false, low, size, 0.01);
    _ = s.update(.{ .mouse_moved = true }, false, middle, size, 0.01);
    try std.testing.expect(s.drag == null and s.filter.value(effects[0]) == 0);
    const back = panel.row(back_row);
    try std.testing.expect(back.y + back.height < view.h);
    try std.testing.expect(track.x + track.width < (view.w + FilterPanel.width) / 2);
}







