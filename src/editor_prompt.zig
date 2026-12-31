const std = @import("std");
const text_format = @import("text_format.zig");
const map_items = @import("map_items.zig");
const Writer = @import("editor_note.zig").Writer;
const map_names = @import("map_names.zig");
const terrain_grid = @import("terrain_grid.zig");
const rl = @import("raylib");
const editor_panel = @import("editor_panel.zig");
const editor_links = @import("editor_links.zig");
const ui = @import("editor_ui.zig");
const arena = @import("arena.zig");
const controls = @import("controls.zig");
const editor = @import("editor.zig");
const editor_input = @import("editor_input.zig");
const hud = @import("hud.zig");
const map_files = @import("map_files.zig");

const Panel = editor_panel.Panel;
const Destination = editor_panel.Destination;
const Dimension = editor_panel.Dimension;
const LinkFields = editor_links.LinkFields;
const ListFocus = editor_links.ListFocus;
const Request = editor_panel.Request;
const Save = editor_panel.Save;
const Size = ui.Size;
const button = ui.button;
const drawCommands = editor_panel.drawCommands;
const drawMenu = editor_panel.drawMenu;
const esc = editor_panel.esc;
const fitName = ui.fitName;
const left = editor_panel.left;
const linkInput = editor_links.linkInput;
const moss_ink = ui.moss_ink;
const pen = ui.pen;
const text = ui.text;
const text_edit = @import("text_edit.zig");
const warn = ui.warn;

pub const FavoriteAction = enum {
    rename,
    remove,

    pub const all = std.enums.values(FavoriteAction);

    pub fn label(a: FavoriteAction) [:0]const u8 {
        return ui.tagTitle(a);
    }
};

pub const FavoriteMenu = struct { screen: rl.Vector2, index: usize };

pub const RemoveFavorite = struct {
    index: usize,

    pub fn update(f: *const RemoveFavorite, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (!c.in.pressed) return .none;
        if (rl.checkCollisionPointRec(c.mouse, newButton(c.box, .create))) {
            e.removeFavorite(f.index) catch |err| {
                var buf: [editor.message_capacity]u8 = undefined;
                e.say("{s}", .{favoriteFailure(&buf, err)});
            };
        } else if (!rl.checkCollisionPointRec(c.mouse, newButton(c.box, .cancel))) return .none;
        p.closePrompt();
        return .none;
    }

    pub fn draw(f: *const RemoveFavorite, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, "Remove from Favorites?");
        const row = linkInput(c.box, 0);
        const name = fitName(c.font, &buf, c.e.favorites.items()[f.index].name.constSlice(), row.width, Size.section);
        text(c.font, name, row.x, row.y, Size.section, ui.chosen);
        ui.lines(c.font, .{ "Placed copies stay on the map.", "Removal is permanent." }, row.x, row.y + 50, Size.body, pen);
        button(c.font, newButton(c.box, .create), "Remove", ui.danger, Size.button);
        button(c.font, newButton(c.box, .cancel), "Cancel", ui.secondary, Size.button);
    }
};

pub const FavoriteName = struct {
    target: union(enum) { add: u32, rename: usize },
    name: map_names.Name = .{},
    failure: ?anyerror = null,

    fn apply(f: *const FavoriteName, e: *editor.Editor) !void {
        switch (f.target) {
            .add => |id| try e.addFavorite(id, f.name.constSlice()),
            .rename => |index| try e.favorites.rename(index, f.name.constSlice()),
        }
    }

    fn ready(edit: *const FavoriteName) bool {
        return edit.name.len > 0;
    }

    pub fn update(edit: *FavoriteName, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (c.edited) edit.failure = null;
        if (c.answer == .create) {
            edit.apply(e) catch |err| {
                edit.failure = err;
                return .none;
            };
            if (edit.target == .add) p.favorites_focus.first = e.favorites.items().len;
            p.closePrompt();
        } else if (c.answer == .cancel) p.closePrompt();
        return .none;
    }

    pub fn draw(edit: *const FavoriteName, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, if (edit.target == .rename) "Rename favorite" else "Name favorite");
        c.drawName(linkInput(c.box, 0), edit.name, edit.failure != null);
        if (edit.failure) |err| text(c.font, favoriteFailure(&buf, err), c.box.x + prompt_inset, c.box.y + 148, Size.body, warn);
        c.drawAnswers("Apply", edit.ready() and edit.failure != @as(?anyerror, error.FavoriteNameInUse));
    }
};

pub fn favoriteFailure(buf: []u8, err: anyerror) [:0]const u8 {
    return switch (err) {
        error.UnnamedFavorite => "Enter a name.",
        error.FavoriteNameInUse => "A favorite already uses that name.",
        error.UnreadableFavoritesOnDisk => "The favorites file could not be read.",
        else => std.fmt.bufPrintZ(buf, "Could not save favorites ({s})", .{@errorName(err)}) catch "Could not save favorites",
    };
}

pub const prompt_text = map_names.name_capacity + 32;

pub const open_failed = "Could not open {s}: {s}";

pub const PromptInput = struct {
    in: editor_input.Input,
    view: hud.View,
    box: rl.Rectangle,
    mouse: rl.Vector2,
    answer: ?NewChoice,
    edited: bool = false,
    area: *arena.Arena,

    pub fn pointerButtons(c: *const PromptInput) controls.MenuInput {
        return .{ .mouse_pressed = c.in.pressed, .mouse_down = c.in.down, .mouse_released = c.in.released };
    }
};

pub const PromptPaint = struct {
    e: *const editor.Editor,
    font: rl.Font,
    view: hud.View,
    box: rl.Rectangle,
    pad: bool,
    typing: ?*const NameEdit = null,

    pub fn drawName(c: PromptPaint, row: rl.Rectangle, name: map_names.Name, invalid: bool) void {
        var edit = if (c.typing) |typing| typing.* else NameEdit.init(name.constSlice(), .line, map_names.name_capacity);
        edit.place(row, Size.value, 1);
        ui.fieldFrame(row, if (invalid) .invalid else .typing, false);
        c.view.beginScissor(hud.outset(row, -4));
        edit.draw();
        rl.endScissorMode();
    }

    pub fn buttons(c: PromptPaint, label: [:0]const u8, ready: bool) void {
        button(c.font, newButton(c.box, .create), label, if (ready) ui.approve else ui.quiet, Size.button);
        button(c.font, newButton(c.box, .cancel), "Cancel", ui.quiet, Size.button);
    }

    fn drawAnswers(c: PromptPaint, label: [:0]const u8, ready: bool) void {
        c.buttons(label, ready);
        promptCommands(c.view, if (ready) label else null);
    }

    pub fn listHint(c: PromptPaint, focus: ListFocus, action: [:0]const u8, row: rl.Rectangle) void {
        var commands = ui.listCommands(c.pad, action);
        var buf: [prompt_text]u8 = undefined;
        if (!c.pad) commands.add(if (focus.prefix.len == 0) "Type to jump" else hud.copyText(&buf, focus.prefix.constSlice()));
        commands.draw(row, ui.muted);
    }
};

pub const AreaName = struct {
    edit: editor.AreaEdit,
    title: map_names.Name = .{},
    message: ?[:0]const u8 = null,

    fn ready(edit: *const AreaName) bool {
        return edit.title.len > 0;
    }

    pub fn update(edit: *AreaName, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (c.edited) edit.message = null;
        if (c.answer == .create) {
            e.editArea(edit.edit, map_names.titleName(edit.title.constSlice())) catch |err| {
                edit.message = switch (err) {
                    error.InvalidAreaTitle => "Enter an area name.",
                    error.DuplicateLocationName => "That location name is already used.",
                    error.InvalidAreaBorder => "The border must divide one area.",
                    error.TooManyAreas => "This map has reached its area limit.",
                    else => return err,
                };
                return .none;
            };
            p.closePrompt();
        } else if (c.answer == .cancel) p.closePrompt();
        return .none;
    }

    pub fn draw(edit: *const AreaName, c: PromptPaint) void {
        promptTitle(c.font, c.box, if (edit.edit == .rename) "Rename area" else "Name area");
        c.drawName(linkInput(c.box, 0), edit.title, edit.message != null);
        if (edit.message) |message| text(c.font, message, c.box.x + prompt_inset, c.box.y + 188, Size.body, warn);
        c.drawAnswers("Apply", edit.ready());
    }
};

pub const OpenMap = struct {
    names: [][]const u8,
    tests: bool,
    focus: ListFocus = .{},

    pub fn update(o: *OpenMap, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        o.focus.update(c.in, o.names, 1, open_rows);
        if (o.focus.updateBar(c.mouse, c.pointerButtons(), listRow(c.box, 0), listRow(c.box, open_rows - 1), o.names.len + 1, open_rows)) return .none;
        if (c.in.pressed and rl.checkCollisionPointRec(c.mouse, openCancel(c.box))) {
            p.closePrompt();
            return .none;
        }
        if (!ui.ListFocus.confirmed(c.in)) return .none;
        const first = o.focus.first;
        const rows = struct {
            box: rl.Rectangle,
            pub fn row(r: @This(), i: usize) rl.Rectangle {
                return listRow(r.box, i);
            }
        }{ .box = c.box };
        if (o.focus.chosen(c.in, c.mouse, @min(o.names.len + 1, first + open_rows) - first, rows)) |i| {
            if (first + i == 0) {
                p.openMapPicker(e, !o.tests);
                return .none;
            }
            const name = o.names[first + i - 1];
            e.open(name, c.area) catch |err| {
                e.say(open_failed, .{ name, @errorName(err) });
                p.closePrompt();
                return .none;
            };
            p.closePrompt();
            return .opened;
        }
        return .none;
    }

    pub fn draw(o: *const OpenMap, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, if (o.tests) "Test maps" else "Open map");
        const total = o.names.len + 1;
        var count_buf: ui.ListCount.Buffer = undefined;
        const count = ui.listCount(&count_buf, o.focus, total);
        ui.textRight(c.font, count, c.box, prompt_inset, c.box.y + 23, Size.body, moss_ink);
        const first = o.focus.first;
        for (first..@min(total, first + open_rows)) |index| {
            const row = listRow(c.box, index - first);
            const folder = if (o.tests) "Back to maps" else "test/";
            const name = if (index == 0) folder else o.names[index - 1];
            const shown = fitName(c.font, &buf, name, row.width - 24, Size.body);
            ui.labeledTile(c.font, row, shown, 8, ui.rowColors(index == o.focus.index), Size.body);
        }
        o.focus.drawBar(listRow(c.box, 0), listRow(c.box, open_rows - 1), total, open_rows);
        const cancel = openCancel(c.box);
        c.listHint(o.focus, "Open", rl.Rectangle.init(c.box.x + prompt_inset, cancel.y, cancel.x - c.box.x - prompt_inset, cancel.height));
        button(c.font, openCancel(c.box), "Cancel", ui.secondary, Size.button);
    }
};

pub const LootTarget = struct {
    map: map_names.Name = map_names.no_name,
    id: u32,
    item: map_items.Item,
    kind: @import("placement.zig").Kind,
    x: f32,
    z: f32,

    const Location = text_format.Format("{s}  ({d:.1}, {d:.1})   {s}", .{ editor.kind_label_max, f32, f32, map_names.name_capacity });

    fn location(target: *const LootTarget, buf: *Location.Buffer) [:0]const u8 {
        return Location.print(buf, .{ editor.kindLabel(target.kind), target.x, target.z, if (target.map.len == 0) "This map" else target.map.constSlice() });
    }

    pub fn open(target: LootTarget, e: *editor.Editor, area: *arena.Arena) !void {
        try e.openChecked(target.map.constSlice(), area, target);
    }

    pub fn validate(target: LootTarget, map: *const @import("world.zig").World) !void {
        const at = map.at(target.id) orelse return error.PlacementChanged;
        if (at.kind != target.kind or at.x != target.x or at.z != target.z or at.loot.count(target.item) == 0)
            return error.PlacementChanged;
    }

    pub fn focus(target: LootTarget, e: *editor.Editor, p: *Panel) void {
        e.select(target.id, false);
        e.focus();
        p.tab = .object;
    }
};

pub const ItemPick = struct {
    id: ?u32,
    action: editor.Action,
    loot: map_items.Loot,
    initial: map_items.Loot = .default,
    placements: std.EnumArray(map_items.Item, std.ArrayListUnmanaged(LootTarget)) = .initFill(.{}),
    selected: ?map_items.Item = null,
    index: usize = 0,
    partial: bool = false,
    writing: ?*Writer = null,

    const gpa = std.heap.page_allocator;
    const columns = 3;
    const column_gap = 8;
    const column_width = 232;
    const cells = map_items.Loot.items.len + 1;
    pub const note_cell = cells - 1;

    pub fn init(e: *const editor.Editor, id: ?u32, action: editor.Action, loot: map_items.Loot) !ItemPick {
        var pick = ItemPick{ .id = id, .action = action, .loot = loot, .initial = loot };
        errdefer pick.deinit();
        try pick.scan(e, map_names.no_name, &e.map);
        const names = e.store.listFolder(gpa, map_files.isFixture(e.name.constSlice())) catch {
            pick.partial = true;
            return pick;
        };
        defer map_files.freeNames(gpa, names);
        for (names) |name| {
            if (e.localDestination(name)) continue;
            var map = e.store.load(name) catch {
                pick.partial = true;
                continue;
            };
            defer map.deinit();
            try pick.scan(e, map_names.boundedName(name), &map);
        }
        return pick;
    }

    pub fn deinit(pick: *ItemPick) void {
        pick.dropWriter();
        for (&pick.placements.values) |*list| list.deinit(gpa);
    }

    pub fn dropWriter(pick: *ItemPick) void {
        if (pick.writing) |writer| writer.close();
        pick.writing = null;
    }

    pub fn scan(pick: *ItemPick, e: *const editor.Editor, name: map_names.Name, map: *const @import("world.zig").World) !void {
        for (map.placements.items) |*at| {
            if (!at.kind.holdsItem()) continue;
            if (name.len == 0 and (if (pick.id) |target| at.id == target else e.selected(at.id))) continue;
            for (map_items.Loot.items) |item| {
                if (at.loot.count(item) == 0) continue;
                try pick.add(.{ .map = name, .id = at.id, .kind = at.kind, .x = at.x, .z = at.z, .item = item });
            }
        }
    }

    pub fn add(pick: *ItemPick, target: LootTarget) !void {
        try pick.placements.getPtr(target.item).append(gpa, target);
        if (pick.selected == null or (pick.loot.count(pick.selected.?) == 0 and pick.loot.count(target.item) != 0))
            pick.selected = target.item;
    }

    pub fn matches(pick: *const ItemPick, item: map_items.Item) []const LootTarget {
        return pick.placements.get(item).items;
    }

    pub fn box(view: hud.View) rl.Rectangle {
        const count: f32 = @floatFromInt(std.math.divCeil(usize, cells, columns) catch unreachable);
        const w = 2 * prompt_inset + columns * column_width + (columns - 1) * column_gap;
        const h = @max(prompt_h, list_top + count * list_pitch + 76 + prompt_footer);
        return .init((view.w - w) / 2, (view.h - h) / 2, w, h);
    }

    pub fn itemButton(frame: rl.Rectangle, i: usize) rl.Rectangle {
        return ui.cell(listRow(frame, i / columns), column_gap, columns, i % columns);
    }

    fn ready(pick: *const ItemPick) bool {
        return pick.loot.total() != 0;
    }

    pub fn goButton(frame: rl.Rectangle) rl.Rectangle {
        return .init(frame.x + frame.width - prompt_inset - 228, frame.y + frame.height - prompt_footer - 56, 228, ui.large_button_height);
    }

    pub fn placementStep(frame: rl.Rectangle, next: bool) rl.Rectangle {
        const go = goButton(frame);
        return editor_panel.groupStep(.init(frame.x, go.y, go.x - frame.x - 8, go.height), next);
    }

    pub fn update(pick: *ItemPick, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (pick.writing) |writer| {
            switch (try writer.update(c)) {
                .writing => return .none,
                .cancelled => {},
                .written => |note| pick.loot.note = note,
            }
            pick.dropWriter();
            return .none;
        }
        if (c.answer == .create) {
            if (pick.ready()) {
                try e.setLoot(pick.id, pick.loot);
                p.closePrompt();
            }
            return .none;
        }
        if (!c.in.pressed) return .none;
        if (c.answer == .cancel) {
            p.closePrompt();
            return .none;
        }
        for (std.enums.values(map_items.Item), 0..) |item, i| {
            const row = itemButton(c.box, i);
            if (!rl.checkCollisionPointRec(c.mouse, row)) continue;
            if (pick.selected != item) {
                pick.selected = item;
                pick.index = 0;
            }
            if (ui.stepAt(c.mouse, row, lootStep)) |plus| {
                const count = pick.loot.count(item);
                pick.loot.set(item, if (plus) count +| 1 else count -| 1);
            }
            return .none;
        }
        const note_row = itemButton(c.box, note_cell);
        if (rl.checkCollisionPointRec(c.mouse, note_row)) {
            if (ui.stepAt(c.mouse, note_row, lootStep) == false) pick.loot.note = null else pick.writing = try .open(pick.loot.note);
            return .none;
        }
        const targets = pick.matches(pick.selected orelse return .none);
        if (targets.len == 0) return .none;
        if (targets.len > 1) {
            if (ui.stepAt(c.mouse, c.box, placementStep)) |next|
                pick.index = @import("calc.zig").wrapStep(pick.index, targets.len, next);
        }
        if (pick.ready() and rl.checkCollisionPointRec(c.mouse, goButton(c.box))) {
            const target = targets[pick.index];
            if (!pick.loot.eql(pick.initial)) try e.setLoot(pick.id, pick.loot);
            p.closePrompt();
            if (target.map.len != 0) return .{ .transition = .{ .placement = target } };
            target.focus(e, p);
        }
        return .none;
    }

    pub fn draw(pick: *const ItemPick, c: PromptPaint) void {
        if (pick.writing) |writer| return writer.draw(c);
        promptTitle(c.font, c.box, pick.action.label());
        const legend: [:0]const u8 = if (pick.partial) "Placed elsewhere   Some maps could not be checked" else "Placed elsewhere   Select an item to find it";
        const header = promptRow(c.box, c.box.y + 18, Size.title);
        const x = hud.alignX(c.font, legend, header.x + header.width, Size.small, 0, .right);
        ui.currentMark(header, x - header.x - 10, 7, false);
        text(c.font, legend, x, ui.middleY(header, Size.small), Size.small, pen);
        for (std.enums.values(map_items.Item), 0..) |item, i| {
            const row = itemButton(c.box, i);
            const count = pick.loot.count(item);
            const size = hud.fitSize(c.font, item.name(), Size.body, lootStep(row, false).x - row.x - 18);
            drawCell(c, row, item.name(), size, count);
            if (pick.matches(item).len != 0) ui.currentMark(row, 4, 5, count != 0);
        }
        const note_row = itemButton(c.box, note_cell);
        var name: hud.FittedName = undefined;
        const note_name = if (pick.loot.note) |note| fitName(c.font, &name, note.title(), lootStep(note_row, false).x - note_row.x - 18, Size.body) else "Note";
        drawCell(c, note_row, note_name, Size.body, @intFromBool(pick.loot.note != null));
        pick.drawPlacement(c);
        c.drawAnswers("Apply", pick.ready());
    }

    fn drawCell(c: PromptPaint, row: rl.Rectangle, name: [:0]const u8, size: f32, count: u8) void {
        const colors = ui.rowColors(count != 0);
        const minus = lootStep(row, false);
        ui.labeledTile(c.font, row, name, 14, colors, size);
        ui.stepButtons(c.font, row, lootStep, colors);
        const count_text = text_format.Format("{d}", .{u8});
        var count_buf: count_text.Buffer = undefined;
        const label = count_text.print(&count_buf, .{count});
        const bounds = rl.Rectangle.init(minus.x + minus.width, row.y, lootStep(row, true).x - (minus.x + minus.width), row.height);
        const count_size = hud.fitSize(c.font, label, Size.small, bounds.width - 2);
        text(c.font, label, ui.centeredX(c.font, bounds, label, count_size), ui.middleY(bounds, count_size), count_size, colors.ink);
    }

    fn drawPlacement(pick: *const ItemPick, c: PromptPaint) void {
        const go = goButton(c.box);
        const x = c.box.x + prompt_inset;
        const item = pick.selected orelse {
            text(c.font, if (pick.partial) "No placements found in checked maps" else "No other placements", x, ui.middleY(go, Size.body), Size.body, moss_ink);
            return;
        };
        const targets = pick.matches(item);
        const item_width = comptime text_format.longest(map_items.Item, map_items.Item.name);
        const partial = "No matches in checked maps";
        const empty = "No other placements";
        const Missing = text_format.Format("{s}   {s}", .{ item_width, @max(partial.len, empty.len) });
        const Heading = text_format.Format("{s}   {d} of {d}", .{ item_width, usize, usize });
        var buf: text_format.Shared(.{ Missing, Heading }) = undefined;
        if (targets.len == 0) {
            const label = Missing.print(&buf, .{ item.name(), if (pick.partial) partial else empty });
            text(c.font, label, x, ui.middleY(go, Size.body), Size.body, pen);
            return;
        }
        const target = targets[pick.index];
        const heading = Heading.print(&buf, .{ item.name(), pick.index + 1, targets.len });
        text(c.font, heading, x, go.y - 6, Size.button, pen);
        var address: LootTarget.Location.Buffer = undefined;
        const location = target.location(&address);
        var clipped: [LootTarget.Location.max + hud.fit_room]u8 = undefined;
        text(c.font, fitName(c.font, &clipped, location, placementStep(c.box, false).x - x - 8, Size.small), x, go.y + 20, Size.small, moss_ink);
        if (targets.len > 1) {
            button(c.font, placementStep(c.box, false), "<", ui.secondary, Size.button);
            button(c.font, placementStep(c.box, true), ">", ui.secondary, Size.button);
        }
        button(c.font, go, if (pick.loot.eql(pick.initial)) "Go to placement" else "Apply and go to placement", if (pick.ready()) ui.secondary else ui.quiet, Size.button);
    }
};

test "loot locations retain the full destination before fitting to the panel" {
    const name = "w" ** map_names.name_capacity;
    var target = LootTarget{ .id = 1, .kind = .cracked_fragment, .item = .arrows, .x = -12.5, .z = 2, .map = map_names.boundedName(name) };
    var buf: LootTarget.Location.Buffer = undefined;
    try std.testing.expectEqualStrings("Pickup  (-12.5, 2.0)   " ++ name, target.location(&buf));
    target.kind = .chest;
    target.map = map_names.no_name;
    try std.testing.expectEqualStrings("Chest  (-12.5, 2.0)   This map", target.location(&buf));
}

pub const UnsavedPrompt = struct {
    pub fn update(destination: Destination, p: *Panel, c: *const PromptInput) Request {
        if (!c.in.pressed) return .none;
        for (std.enums.values(LeaveChoice), 0..) |choice, i| if (rl.checkCollisionPointRec(c.mouse, promptButton(c.box, i, leave_choices))) {
            p.closePrompt();
            return switch (choice) {
                .save => .{ .save = .{ .then = destination } },
                .discard => .{ .discard = destination },
                .cancel => .none,
            };
        };
        return .none;
    }

    pub fn draw(destination: Destination, c: PromptPaint) void {
        promptTitle(c.font, c.box, if (destination == .leave) "Leave the editor?" else "Unsaved changes");
        text(c.font, switch (destination) {
            .leave => "Save the map and models before leaving?",
            .quit => "Save the map and models before quitting?",
            .open, .placement => "Save the current map before opening another?",
            .new => "Save the current map before creating another?",
        }, c.box.x + prompt_inset, c.box.y + 70, Size.body, moss_ink);
        for (std.enums.values(LeaveChoice), 0..) |choice, i| button(c.font, promptButton(c.box, i, leave_choices), ui.tagTitle(choice), switch (choice) {
            .save => ui.approve,
            .discard => ui.danger,
            .cancel => ui.quiet,
        }, Size.button);
    }
};

pub const LeavePrompt = struct {
    pub fn update(p: *Panel, c: *const PromptInput) Request {
        if (c.answer == .create) {
            p.closePrompt();
            return .leave;
        }
        if (c.answer == .cancel) p.closePrompt();
        return .none;
    }

    pub fn draw(c: PromptPaint) void {
        promptTitle(c.font, c.box, "Leave the editor?");
        c.drawAnswers("Return to menu", true);
    }
};

pub const Prompt = union(enum) {
    unsaved: Destination,
    leave,
    new: NewMap,
    title: Title,
    area: AreaName,
    rename_file: FileRename,
    open: OpenMap,
    link: LinkFields,
    item: ItemPick,
    menu: editor.Menu,
    favorite_name: FavoriteName,
    favorite_menu: FavoriteMenu,
    remove_favorite: RemoveFavorite,

    pub fn frame(p: Prompt, view: hud.View) rl.Rectangle {
        return if (p == .item) ItemPick.box(view) else promptBox(view);
    }

    pub fn dismissible(p: Prompt) bool {
        return p == .menu or (p == .item and p.item.writing == null) or p == .favorite_menu;
    }

    const Entry = struct { value: *map_names.Name, rules: text_edit.Rules, row: rl.Rectangle };

    pub fn entry(p: *Prompt, box: rl.Rectangle) ?Entry {
        return switch (p.*) {
            .title => |*title| .{ .value = &title.text, .rules = .line, .row = linkInput(box, 0) },
            .area => |*area| .{ .value = &area.title, .rules = .line, .row = linkInput(box, 0) },
            .favorite_name => |*favorite| .{ .value = &favorite.name, .rules = .line, .row = linkInput(box, 0) },
            .rename_file => |*rename| .{ .value = &rename.name, .rules = .filename, .row = linkInput(box, 0) },
            .new => |*new| .{ .value = &new.name, .rules = .filename, .row = NewMap.nameRow(box) },
            .link => |*link| if (link.selecting()) null else .{
                .value = &link.values[0],
                .rules = if (link.mode == .name_crystal) .line else .identifier,
                .row = linkInput(box, 0),
            },
            .unsaved, .leave, .open, .item, .menu, .favorite_menu, .remove_favorite => null,
        };
    }

    const Title = struct {
        text: map_names.Name = .{},
        can_rename: bool = false,

        pub fn update(value: *Title, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
            if (c.answer == .create) {
                try e.setMapTitle(value.text.constSlice());
                p.closePrompt();
            } else if (c.answer == .cancel) {
                p.closePrompt();
            } else if (c.in.pressed and value.can_rename and rl.checkCollisionPointRec(c.mouse, renameFileButton(c.box))) {
                p.openPrompt(.{ .rename_file = .{ .name = e.name, .title_draft = value.* } });
            }
            return .none;
        }

        pub fn draw(value: *const Title, c: PromptPaint) void {
            promptTitle(c.font, c.box, "Map title");
            c.drawName(linkInput(c.box, 0), value.text, false);
            if (value.can_rename) button(c.font, renameFileButton(c.box), "Rename map file", ui.quiet, Size.button);
            c.drawAnswers("Apply", true);
        }
    };

    pub const NewMap = struct {
        name: map_names.Name = map_names.no_name,
        w: f32 = terrain_grid.default_floor,
        d: f32 = terrain_grid.default_floor,
        save_as: ?Save = null,
        name_error: ?anyerror = null,
        dragging: ?Dimension = null,
        floor_fit: ?struct { floor: terrain_grid.Floor, fits: bool } = null,

        fn nameRow(box: rl.Rectangle) rl.Rectangle {
            return promptRow(box, box.y + 84, ui.button_height);
        }

        fn floor(n: *NewMap, dimension: Dimension) *f32 {
            return dimension.in(n);
        }

        pub fn refreshFit(n: *NewMap, e: *const editor.Editor) void {
            if (n.save_as == null) return;
            const proposed = terrain_grid.Floor.of(n.w, n.d);
            if (n.floor_fit) |cached| if (std.meta.eql(cached.floor, proposed)) return;
            n.floor_fit = .{ .floor = proposed, .fits = e.fitsFloor(n.w, n.d) };
        }

        fn floorFits(n: *const NewMap) bool {
            return if (n.floor_fit) |cached| cached.fits else true;
        }

        fn ready(n: *const NewMap) bool {
            return n.name.len > 0 and n.floorFits();
        }

        pub fn update(n: *NewMap, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
            if (c.edited) n.name_error = null;
            if (c.in.pressed) {
                n.dragging = null;
                for (std.enums.values(Dimension), 0..) |setting, i| {
                    if (rl.checkCollisionPointRec(c.mouse, hud.outset(promptTrack(c.box, i), 10))) n.dragging = setting;
                }
            }
            if (n.dragging) |setting| {
                if (c.in.pressed or c.in.down or c.in.released) {
                    const track = promptTrack(c.box, @intFromEnum(setting));
                    n.floor(setting).* = ui.valueAt(setting.range(), track, c.mouse.x);
                }
                if (!c.in.down or c.in.released) n.dragging = null;
            }
            n.refreshFit(e);
            if (c.answer == .create and n.ready()) {
                const exists = e.store.contains(n.name.constSlice()) catch |err| {
                    n.name_error = err;
                    return .none;
                };
                if (exists) {
                    n.name_error = error.MapNameInUse;
                    return .none;
                }
                if (n.save_as) |save| {
                    const request = Save{ .then = save.then, .copy = .{ .name = n.name, .w = n.w, .d = n.d } };
                    p.closePrompt();
                    return .{ .save = request };
                }
                e.newMap(n.name.constSlice(), n.w, n.d);
                p.closePrompt();
                return .none;
            }
            if (c.answer == .cancel) p.closePrompt();
            return .none;
        }

        pub fn draw(n: *const NewMap, c: PromptPaint) void {
            promptTitle(c.font, c.box, if (n.save_as == null) "New map" else "Save map as");
            text(c.font, "Filename", c.box.x + prompt_inset, c.box.y + 62, Size.small, moss_ink);
            c.drawName(nameRow(c.box), n.name, n.name_error != null);
            const hint: [:0]const u8 = if (n.name_error) |err| switch (err) {
                error.MapNameInUse => "Filename in use. Choose another name.",
                else => "Could not check the filename. Try again.",
            } else identifier_hint;
            text(c.font, hint, c.box.x + prompt_inset, c.box.y + 124, Size.caption, if (n.name_error != null) warn else ui.muted);
            var floors = n.*;
            for (std.enums.values(Dimension), 0..) |setting, i| {
                const track = promptTrack(c.box, i);
                const value = floors.floor(setting).*;
                const r = setting.range();
                const size_text = text_format.Format("{s}: {s} m", .{ text_format.longest(Dimension, Dimension.label), @typeInfo(ui.ValueBuffer).array.len });
                var number: ui.ValueBuffer = undefined;
                var size_buf: size_text.Buffer = undefined;
                const label = size_text.print(&size_buf, .{ setting.label(), ui.valueText(&number, r.step, value) });
                text(c.font, label, track.x, track.y - ui.label_rise, Size.body, pen);
                ui.gauge(track, r.fraction(value), moss_ink);
            }
            if (!n.floorFits()) text(c.font, "Objects, area borders and the hero start must fit.", c.box.x + prompt_inset, c.box.y + 251, Size.caption, warn);
            c.drawAnswers(if (n.save_as == null) "Create" else "Save", n.ready() and n.name_error != @as(?anyerror, error.MapNameInUse));
        }
    };
};

pub const FileRename = struct {
    name: map_names.Name,
    title_draft: Prompt.Title,
    failure: ?anyerror = null,

    fn changed(rename: FileRename, e: *const editor.Editor) bool {
        return rename.name.len != 0 and !map_files.sameName(rename.name.constSlice(), e.name.constSlice());
    }

    pub fn update(rename: *FileRename, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (c.edited) rename.failure = null;
        if (c.answer == .create) {
            if (!rename.changed(e)) return .none;
            const before = e.name;
            const draft = rename.title_draft;
            const retitled = !std.mem.eql(u8, draft.text.constSlice(), e.map.name.constSlice());
            e.renameFile(rename.name.constSlice()) catch |err| {
                rename.failure = err;
                return .none;
            };
            if (retitled) p.openPrompt(.{ .title = draft }) else p.closePrompt();
            return .{ .renamed = .{ .before = before, .after = e.name } };
        }
        if (c.answer == .cancel) p.openPrompt(.{ .title = rename.title_draft });
        return .none;
    }

    pub fn draw(rename: *const FileRename, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, "Rename map file");
        c.drawName(linkInput(c.box, 0), rename.name, rename.failure != null);
        text(c.font, "Filename", c.box.x + prompt_inset, c.box.y + 65, Size.body, pen);
        text(c.font, identifier_hint, c.box.x + prompt_inset, c.box.y + 136, Size.small, ui.muted);
        text(c.font, "Saves this map and updates linked doors.", c.box.x + prompt_inset, c.box.y + 178, Size.body, pen);
        if (rename.failure) |err| {
            const message = switch (err) {
                error.MapNameInUse => "That filename is already used.",
                error.MapFileMissing => "Save a map file before renaming it.",
                error.SaveReadFailed => "Could not read a save. Try again.",
                error.LinkedFileChanged => "A linked file changed. Try again.",
                error.LinkRollbackFailed => "Some files could not be restored.",
                else => std.fmt.bufPrintZ(&buf, "Rename failed ({s})", .{@errorName(err)}) catch "Rename failed",
            };
            text(c.font, message, c.box.x + prompt_inset, c.box.y + 205, Size.body, warn);
        }
        c.drawAnswers("Rename and save", rename.changed(c.e) and rename.failure != @as(?anyerror, error.MapNameInUse));
    }
};

pub const NewChoice = enum { create, cancel };

pub fn newButton(box: rl.Rectangle, choice: NewChoice) rl.Rectangle {
    return promptButton(box, @intFromEnum(choice), std.enums.values(NewChoice).len);
}

pub fn promptAnswer(in: editor_input.Input, mouse: rl.Vector2, box: rl.Rectangle) ?NewChoice {
    if (in.enter) return .create;
    if (in.pressed) for (std.enums.values(NewChoice)) |choice| {
        if (rl.checkCollisionPointRec(mouse, newButton(box, choice))) return choice;
    };
    return null;
}

pub const LeaveChoice = enum { save, discard, cancel };

pub const leave_choices = std.enums.values(LeaveChoice).len;

pub const open_rows = rows: {
    const box = rl.Rectangle.init(0, 0, prompt_w, prompt_h);
    var n: usize = 0;
    while (listRow(box, n).y + listRow(box, n).height <= openCancel(box).y) n += 1;
    break :rows n;
};

pub const NameEdit = text_edit.TextEdit(map_names.name_capacity);

pub const prompt_w: f32 = 500;

pub const prompt_h: f32 = 340;

pub const prompt_inset: f32 = 20;

const prompt_footer: f32 = 56;
const list_top: f32 = 56;
const list_pitch: f32 = 28;

pub fn promptRow(box: rl.Rectangle, y: f32, h: f32) rl.Rectangle {
    return rl.Rectangle.init(box.x + prompt_inset, y, box.width - 2 * prompt_inset, h);
}

pub fn promptTitle(font: rl.Font, box: rl.Rectangle, title: [:0]const u8) void {
    text(font, title, box.x + prompt_inset, box.y + 18, Size.title, pen);
}

pub fn promptBox(view: hud.View) rl.Rectangle {
    return rl.Rectangle.init(view.w / 2 - prompt_w / 2, view.h / 2 - prompt_h / 2, prompt_w, prompt_h);
}

pub fn promptButton(box: rl.Rectangle, i: usize, count: usize) rl.Rectangle {
    return ui.cell(promptRow(box, box.y + box.height - prompt_footer, ui.large_button_height), 10, count, i);
}

pub fn promptTrack(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.stack(rl.Rectangle.init(box.x + 30, box.y + 177, box.width - 60, 10), 54, i);
}

pub fn listRow(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.stack(promptRow(box, box.y + list_top, 25), list_pitch, i);
}

pub fn lootStep(row: rl.Rectangle, plus: bool) rl.Rectangle {
    return .init(row.x + row.width - (if (plus) @as(f32, 24) else 70), row.y, 24, row.height);
}

pub fn renameFileButton(box: rl.Rectangle) rl.Rectangle {
    return promptRow(box, box.y + 158, ui.large_button_height);
}

pub fn drawPrompt(pr: Prompt, typing: ?*const NameEdit, e: *const editor.Editor, font: rl.Font, view: hud.View, pad: bool) void {
    if (pr == .menu or pr == .favorite_menu) {
        var row = hud.CommandRow{ .pad = false };
        row.action(left, "Select");
        row.add(esc ++ " Close");
        drawCommands(&row, view);
        if (pr == .menu) return drawMenu(pr.menu.actions.constSlice(), pr.menu.screen, font, view);
        return drawMenu(FavoriteAction.all, pr.favorite_menu.screen, font, view);
    }
    ui.dim(view);
    const box = pr.frame(view);
    ui.surfacePanel(box);
    const c = PromptPaint{ .e = e, .font = font, .view = view, .box = box, .pad = pad, .typing = typing };
    if (pr == .unsaved or pr == .remove_favorite) promptCommands(view, null);
    switch (pr) {
        .unsaved => |destination| UnsavedPrompt.draw(destination, c),
        .leave => LeavePrompt.draw(c),
        .menu, .favorite_menu => unreachable,
        inline else => |*prompt| prompt.draw(c),
    }
}

pub fn promptCommands(view: hud.View, action: ?[:0]const u8) void {
    var row = hud.CommandRow{ .pad = false };
    row.action(left, "Choose");
    if (action) |label| row.bind(controls.bindings.confirm, label);
    row.action(esc, "Cancel");
    drawCommands(&row, view);
}

pub const identifier_hint = "Use letters, numbers, hyphens or underscores.";

pub const open_footer_cells = 4;

pub fn openCancel(box: rl.Rectangle) rl.Rectangle {
    return promptButton(box, open_footer_cells - 1, open_footer_cells);
}
