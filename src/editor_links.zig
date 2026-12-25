const std = @import("std");
const text_format = @import("text_format.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const editor_panel = @import("editor_panel.zig");
const editor_prompt = @import("editor_prompt.zig");
const ui = @import("editor_ui.zig");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const world = @import("world.zig");
const hud = @import("hud.zig");
const map_files = @import("map_files.zig");

const Panel = editor_panel.Panel;
const PromptInput = editor_prompt.PromptInput;
const PromptPaint = editor_prompt.PromptPaint;
const Request = editor_panel.Request;
const Size = ui.Size;
const clickAt = editor_panel.clickAt;
const fitName = ui.fitName;
const forest = ui.forest;
const gpa = std.heap.page_allocator;
const identifier_hint = editor_prompt.identifier_hint;
const moss_ink = ui.moss_ink;
const open_failed = editor_prompt.open_failed;
const pen = ui.pen;
const promptBox = editor_prompt.promptBox;
const promptCommands = editor_prompt.promptCommands;
const promptRow = editor_prompt.promptRow;
const promptTitle = editor_prompt.promptTitle;
const prompt_inset = editor_prompt.prompt_inset;
const prompt_text = editor_prompt.prompt_text;
const text = ui.text;
const warn = ui.warn;

pub fn placementLabel(at: *const placement.Placement, index: usize) map_names.Name {
    const label_text = text_format.Format("{s} #{d}", .{ editor.kind_label_max, usize });
    var buf: label_text.Buffer = undefined;
    return map_names.boundedName(label_text.print(&buf, .{ editor.kindLabel(at.kind), index + 1 }));
}

pub const LinkFields = struct {
    pub const Mode = enum { name_crystal, name_door, link_door, name_location, drop_on_location, set_boss };

    pub fn bossLabel(at: *const placement.Placement, index: usize) map_names.Name {
        const boss_text = text_format.Format("{s} ({d:.1}, {d:.1})", .{ map_names.name_capacity, f32, f32 });
        var buf: boss_text.Buffer = undefined;
        return map_names.boundedName(boss_text.print(&buf, .{ placementLabel(at, index).constSlice(), at.x, at.z }));
    }

    id: u32,
    mode: Mode,
    boss_id: ?u32 = null,
    values: [2]map_names.Name = @splat(.{}),
    picker: ?LinkPicker = null,
    message: ?[:0]const u8 = null,

    fn labels(d: *const LinkFields) []const [:0]const u8 {
        return switch (d.mode) {
            .name_crystal => &.{"Crystal name"},
            .name_door => &.{"Door name"},
            .link_door => &.{ "Destination map", "Target door" },
            .name_location => &.{"Location name"},
            .drop_on_location => &.{"Location"},
            .set_boss => &.{"Boss"},
        };
    }

    pub fn selecting(d: *const LinkFields) bool {
        return d.mode == .link_door or d.mode == .drop_on_location or d.mode == .set_boss;
    }

    fn mapField(d: *const LinkFields, field: usize) bool {
        return d.mode == .link_door and field == 0;
    }

    pub fn matches(d: *const LinkFields, field: usize, name: []const u8) bool {
        const current = d.values[field].constSlice();
        return if (d.mapField(field)) map_files.sameName(name, current) else map_names.sameLabel(name, current);
    }

    fn emptyLabel(d: *const LinkFields, field: usize) [:0]const u8 {
        if (d.mode == .drop_on_location or d.mode == .set_boss) return "None";
        if (field == 0) return "This map";
        return if (d.values[0].len == 0) "No explicit destination" else "Hero start";
    }

    fn optionNames(d: *const LinkFields, e: *const editor.Editor, field: usize) ![][]const u8 {
        if (d.mapField(field)) return e.store.listDestinations(gpa, map_files.isFixture(e.name.constSlice()));
        const map = d.values[0].constSlice();
        const local = d.mode != .link_door or e.localDestination(map);
        var remote: world.World = undefined;
        if (!local) remote = try e.store.load(map);
        defer if (!local) remote.deinit();
        const w = if (local) &e.map else &remote;
        var names = std.ArrayList([]const u8).init(gpa);
        errdefer {
            for (names.items) |name| gpa.free(name);
            names.deinit();
        }
        for (w.placements.items) |*at| {
            const name = if (d.mode == .drop_on_location) location: {
                if (at.kind != .location) continue;
                break :location at.location_name.constSlice();
            } else door: {
                if (local and at.id == d.id) continue;
                break :door at.door_name.constSlice();
            };
            if (name.len == 0) continue;
            try names.ensureUnusedCapacity(1);
            names.appendAssumeCapacity(try gpa.dupe(u8, name));
        }
        map_files.sortNames(names.items);
        return names.toOwnedSlice();
    }

    pub fn dropPicker(d: *LinkFields) void {
        const pick = d.picker orelse return;
        if (pick.bosses) |bosses| {
            gpa.free(bosses);
            gpa.free(pick.names);
        } else map_files.freeNames(gpa, pick.names);
        d.picker = null;
    }

    fn title(d: *const LinkFields) [:0]const u8 {
        return switch (d.mode) {
            inline else => |mode| @field(editor.Action, @tagName(mode)).label(),
        };
    }

    pub fn update(d: *LinkFields, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (d.picker) |*pick| {
            pick.focus.update(c.in, pick.names, 1, pick.visible());
            if (pick.focus.updateBar(c.mouse, c.pointerButtons(), pick.row(c.box, c.view, 0), pick.row(c.box, c.view, pick.visible() - 1), pick.names.len + 1, pick.visible())) return .none;
            if (!ui.ListFocus.confirmed(c.in)) return .none;
            defer d.dropPicker();
            const rows = struct {
                pick: @TypeOf(pick),
                c: *const PromptInput,
                pub fn row(r: @This(), i: usize) rl.Rectangle {
                    return r.pick.row(r.c.box, r.c.view, i);
                }
            }{ .pick = pick, .c = c };
            if (pick.focus.chosen(c.in, c.mouse, pick.visible(), rows)) |i| {
                const name = pick.name(i);
                if (d.mapField(pick.field) and name.len != 0) {
                    if (!map_names.validDestination(name)) {
                        d.message = "This filename cannot be used as a destination.";
                        return .none;
                    }
                    if (!e.localDestination(name)) {
                        var remote = e.store.load(name) catch |err| {
                            e.say(open_failed, .{ name, @errorName(err) });
                            return .none;
                        };
                        remote.deinit();
                    }
                }
                if (d.mapField(pick.field) and !d.matches(pick.field, name)) d.values[1] = .{};
                if (d.mode == .set_boss) d.boss_id = pick.bossId(pick.focus.first + i);
                d.values[pick.field] = map_names.boundedName(name);
                d.message = null;
            }
            return .none;
        }
        if (d.selecting()) {
            if (c.in.pressed) for (0..d.labels().len) |i| {
                if (!rl.checkCollisionPointRec(c.mouse, linkInput(c.box, i))) continue;
                d.picker = LinkPicker.open(d, e, i) catch |err| {
                    e.say("Could not list targets: {s}", .{@errorName(err)});
                    return .none;
                };
                const pick = &d.picker.?;
                for (1..pick.names.len + 1) |index| {
                    if (pick.selected(d, index)) {
                        pick.focus.reveal(index, pick.visible());
                        break;
                    }
                }
                return .none;
            };
        } else if (c.edited) d.message = null;
        if (c.answer == .create) {
            const value = d.values[0].constSlice();
            const edited = switch (d.mode) {
                .name_crystal => e.editCrystalName(d.id, value),
                .name_door => e.editDoor(d.id, .{ .name = value }),
                .link_door => e.editDoor(d.id, .{ .link = .{ .map = value, .door = d.values[1].constSlice() } }),
                .name_location, .drop_on_location => e.editLocationName(d.id, value),
                .set_boss => e.setBoss(d.id, d.boss_id),
            };
            edited catch |err| {
                d.message = switch (err) {
                    error.DuplicateDoorName => "That door name is already used on this map.",
                    error.DuplicateLocationName => "That location name is already used on this map.",
                    error.UnknownLocation => "There is no location with that name on this map.",
                    else => return err,
                };
                return .none;
            };
            p.closePrompt();
        } else if (c.answer == .cancel) p.closePrompt();
        return .none;
    }

    pub fn draw(d: *const LinkFields, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, d.title());
        for (d.labels(), 0..) |label, i| {
            const row = linkInput(c.box, i);
            text(c.font, label, row.x, row.y - ui.label_rise, Size.body, pen);
            if (d.selecting()) {
                const name = d.values[i].constSlice();
                const shown = fitName(c.font, &buf, if (name.len == 0) d.emptyLabel(i) else name, row.width - ui.field_reserve, Size.value);
                const expanded = d.picker != null and d.picker.?.field == i;
                ui.fieldTile(c.font, row, shown, if (expanded) .expanded else .pick, Size.value);
            } else {
                c.drawName(row, d.values[i], d.message != null);
                if (d.mode != .name_crystal) text(c.font, identifier_hint, row.x, row.y + row.height + 10, Size.small, ui.muted);
            }
        }
        if (d.message) |message| text(c.font, message, c.box.x + prompt_inset, c.box.y + 228, Size.body, warn);
        c.buttons("Apply", true);
        if (d.picker == null) promptCommands(c.view, "Apply");
        if (d.picker) |pick| {
            const first = pick.row(c.box, c.view, 0);
            const last = pick.row(c.box, c.view, pick.visible() - 1);
            const bounds = rl.Rectangle.init(first.x, first.y, first.width, last.y + last.height - first.y);
            rl.drawRectangleRec(hud.outset(bounds, 2), moss_ink);
            for (0..pick.visible()) |i| {
                const row = pick.row(c.box, c.view, i);
                const name = pick.name(i);
                const shown = hud.copyText(&buf, if (name.len == 0) d.emptyLabel(pick.field) else name);
                const focused = pick.focus.index == pick.focus.first + i;
                ui.labeledTile(c.font, row, hud.fitText(c.font, shown, row.width - 28, Size.body), 12, ui.rowColors(focused), Size.body);
                if (pick.selected(d, pick.focus.first + i)) ui.currentMark(row, 3, 4, focused);
            }
            const footer = ui.stack(first, LinkPicker.pitch, pick.visible());
            rl.drawRectangleRec(hud.outset(footer, 2), moss_ink);
            rl.drawRectangleRec(footer, forest);
            c.listHint(pick.focus, "Choose", hud.outset(footer, -6));
            pick.focus.drawBar(first, last, pick.names.len + 1, pick.visible());
        }
    }
};

pub const ListFocus = ui.ListFocus;

pub const LinkPicker = struct {
    field: usize,
    names: [][]const u8,
    bosses: ?[]Boss = null,
    focus: ListFocus = .{},

    const Boss = struct {
        id: u32,
        label: map_names.Name,

        fn less(_: void, a: Boss, b: Boss) bool {
            return std.mem.lessThan(u8, a.label.constSlice(), b.label.constSlice());
        }
    };

    fn open(d: *const LinkFields, e: *const editor.Editor, field: usize) !LinkPicker {
        if (d.mode != .set_boss) return .{ .field = field, .names = try d.optionNames(e, field) };
        var options = std.ArrayList(Boss).init(gpa);
        defer options.deinit();
        for (e.map.placements.items, 0..) |*at, i| {
            if (editor.bossCandidate(at.kind)) try options.append(.{ .id = at.id, .label = LinkFields.bossLabel(at, i) });
        }
        std.mem.sort(Boss, options.items, {}, Boss.less);
        const names = try gpa.alloc([]const u8, options.items.len);
        errdefer gpa.free(names);
        const bosses = try options.toOwnedSlice();
        for (names, bosses) |*name_, *boss| name_.* = boss.label.constSlice();
        return .{ .field = field, .names = names, .bosses = bosses };
    }

    fn bossId(p: LinkPicker, index: usize) ?u32 {
        return if (index == 0) null else p.bosses.?[index - 1].id;
    }

    fn selected(p: LinkPicker, d: *const LinkFields, index: usize) bool {
        if (p.bosses != null) return d.boss_id == p.bossId(index);
        return d.matches(p.field, if (index == 0) "" else p.names[index - 1]);
    }

    pub const rows = 7;
    const pitch = 34;

    fn visible(p: LinkPicker) usize {
        return @min(rows, p.names.len + 1);
    }

    pub fn row(p: LinkPicker, box: rl.Rectangle, view: hud.View, i: usize) rl.Rectangle {
        const anchor = linkInput(box, p.field);
        const height: f32 = @floatFromInt((p.visible() + 1) * pitch);
        const top = ui.popupTop(anchor, height, 2, 2, view.h);
        return ui.stack(rl.Rectangle.init(anchor.x, top, anchor.width, pitch), pitch, i);
    }

    fn name(p: LinkPicker, i: usize) []const u8 {
        const index = p.focus.first + i;
        return if (index == 0) "" else p.names[index - 1];
    }
};

pub fn chooseLinkOption(panel: *Panel, e: *editor.Editor, view: hud.View, area: *arena.Arena, field: usize, name: []const u8) !void {
    const box = promptBox(view);
    _ = try panel.updatePrompt(e, view, clickAt(view, linkInput(box, field)), area);
    const pick = &panel.prompt.?.link.picker.?;
    const index = if (name.len == 0) 0 else for (pick.names, 1..) |choice, i| {
        if (std.mem.eql(u8, choice, name)) break i;
    } else return error.MissingOption;
    const scroll = @min(index, pick.names.len + 1 - pick.visible());
    while (pick.focus.first < scroll) {
        var input = clickAt(view, pick.row(box, view, 0));
        input.pressed = false;
        input.wheel = -1;
        _ = try panel.updatePrompt(e, view, input, area);
    }
    _ = try panel.updatePrompt(e, view, clickAt(view, pick.row(box, view, index - pick.focus.first)), area);
    try std.testing.expect(panel.prompt.?.link.picker == null);
}

pub fn linkInput(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.stack(promptRow(box, box.y + 91, ui.button_height), 76, i);
}
