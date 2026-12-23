const std = @import("std");
const map_items = @import("map_items.zig");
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
        if (c.in.typed.len != 0 or c.in.backspace) {
            editName(&edit.name, c.in, .title);
            edit.failure = null;
        }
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
        drawName(c.font, linkInput(c.box, 0), edit.name.constSlice(), &buf, edit.failure != null);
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
        if (c.in.typed.len != 0 or c.in.backspace) {
            editName(&edit.title, c.in, .title);
            edit.message = null;
        }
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
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, if (edit.edit == .rename) "Rename area" else "Name area");
        drawName(c.font, linkInput(c.box, 0), edit.title.constSlice(), &buf, edit.message != null);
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
        const count = ui.listCount(&buf, o.focus, total);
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

pub const ItemPick = struct {
    id: ?u32,
    action: editor.Action,
    loot: map_items.Loot,

    fn ready(pick: *const ItemPick) bool {
        return pick.loot.total() != 0;
    }

    pub fn update(pick: *ItemPick, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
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
            const plus = ui.stepAt(c.mouse, itemButton(c.box, i), lootStep) orelse continue;
            const count = pick.loot.count(item);
            pick.loot.set(item, if (plus) count +| 1 else count -| 1);
            break;
        }
        return .none;
    }

    pub fn draw(pick: *const ItemPick, c: PromptPaint) void {
        promptTitle(c.font, c.box, pick.action.label());
        for (std.enums.values(map_items.Item), 0..) |item, i| {
            const row = itemButton(c.box, i);
            const count = pick.loot.count(item);
            const colors = ui.rowColors(count != 0);
            const minus = lootStep(row, false);
            const size = @import("dialog_view.zig").fit(c.font, item.name(), Size.body, minus.x - row.x - 12);
            ui.labeledTile(c.font, row, item.name(), 8, colors, size);
            ui.stepButtons(c.font, row, lootStep, colors);
            var count_buf: [4]u8 = undefined;
            const label = std.fmt.bufPrintZ(&count_buf, "{d}", .{count}) catch unreachable;
            const bounds = rl.Rectangle.init(minus.x + minus.width, row.y, lootStep(row, true).x - (minus.x + minus.width), row.height);
            const count_size = @import("dialog_view.zig").fit(c.font, label, Size.small, bounds.width - 2);
            text(c.font, label, ui.centeredX(c.font, bounds, label, count_size), ui.middleY(bounds, count_size), count_size, colors.ink);
        }
        c.drawAnswers("Apply", pick.ready());
    }
};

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
            .open => "Save the current map before opening another?",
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

    pub fn dismissible(p: Prompt) bool {
        return p == .menu or p == .item or p == .favorite_menu;
    }

    const Title = struct {
        text: map_names.Name = .{},
        can_rename: bool = false,

        pub fn update(value: *Title, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
            editName(&value.text, c.in, .title);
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
            var buf: [prompt_text]u8 = undefined;
            promptTitle(c.font, c.box, "Map title");
            drawName(c.font, linkInput(c.box, 0), value.text.constSlice(), &buf, false);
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
            if (c.in.typed.len != 0 or c.in.backspace) {
                const previous = n.name;
                editName(&n.name, c.in, .filename);
                if (!std.mem.eql(u8, previous.constSlice(), n.name.constSlice())) n.name_error = null;
            }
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
            var buf: [prompt_text]u8 = undefined;
            promptTitle(c.font, c.box, if (n.save_as == null) "New map" else "Save map as");
            text(c.font, "Filename", c.box.x + prompt_inset, c.box.y + 62, Size.small, moss_ink);
            drawName(c.font, promptRow(c.box, c.box.y + 84, ui.button_height), n.name.constSlice(), &buf, n.name_error != null);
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
                var number: [32]u8 = undefined;
                const label = std.fmt.bufPrintZ(&buf, "{s}: {s} m", .{ setting.label(), ui.valueText(&number, r.step, value) }) catch unreachable;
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
        const previous = rename.name;
        editName(&rename.name, c.in, .filename);
        if (!std.mem.eql(u8, previous.constSlice(), rename.name.constSlice())) rename.failure = null;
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
        drawName(c.font, linkInput(c.box, 0), rename.name.constSlice(), &buf, rename.failure != null);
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

pub const NameEntry = enum { filename, identifier, title };

pub const backspaceName = ui.backspaceName;

pub fn editName(value: *map_names.Name, in: editor_input.Input, entry: NameEntry) void {
    if (in.backspace and entry != .filename) backspaceName(value);
    const typed = in.typed.constSlice();
    if (entry != .title) {
        for (typed) |c| {
            if (!map_names.validMapNameByte(c)) continue;
            value.append(if (entry == .filename) std.ascii.toLower(c) else c) catch break;
        }
        if (in.backspace and entry == .filename) backspaceName(value);
        return;
    }
    var chars = (std.unicode.Utf8View.init(typed) catch return).iterator();
    while (chars.nextCodepointSlice()) |bytes| {
        const point = std.unicode.utf8Decode(bytes) catch unreachable;
        if (!map_names.printable(point)) continue;
        value.appendSlice(bytes) catch break;
    }
}

pub const prompt_w: f32 = 500;

pub const prompt_h: f32 = 340;

pub const prompt_inset: f32 = 20;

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
    return ui.cell(promptRow(box, box.y + box.height - 56, ui.large_button_height), 10, count, i);
}

pub fn promptTrack(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.stack(rl.Rectangle.init(box.x + 30, box.y + 177, box.width - 60, 10), 54, i);
}

pub fn listRow(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.stack(promptRow(box, box.y + 56, 25), 28, i);
}

pub fn itemButton(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.cell(listRow(box, i / 2), 8, 2, i % 2);
}

pub fn lootStep(row: rl.Rectangle, plus: bool) rl.Rectangle {
    return .init(row.x + row.width - (if (plus) @as(f32, 24) else 70), row.y, 24, row.height);
}

pub fn renameFileButton(box: rl.Rectangle) rl.Rectangle {
    return promptRow(box, box.y + 158, ui.large_button_height);
}

pub fn drawPrompt(pr: Prompt, e: *const editor.Editor, font: rl.Font, view: hud.View, pad: bool) void {
    if (pr == .menu or pr == .favorite_menu) {
        var row = hud.CommandRow{ .pad = false };
        row.action(left, "Select");
        row.add(esc ++ " Close");
        drawCommands(&row, view);
        if (pr == .menu) return drawMenu(pr.menu.actions.constSlice(), pr.menu.screen, font, view);
        return drawMenu(FavoriteAction.all, pr.favorite_menu.screen, font, view);
    }
    ui.dim(view);
    const box = promptBox(view);
    ui.surfacePanel(box);
    const c = PromptPaint{ .e = e, .font = font, .view = view, .box = box, .pad = pad };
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

pub fn drawName(font: rl.Font, row: rl.Rectangle, name: []const u8, buf: []u8, invalid: bool) void {
    ui.fieldFrame(row, if (invalid) .invalid else .typing, false);
    var shown = hud.copyText(buf, name);
    while (hud.width(font, shown, Size.value, 0) > row.width - 2 * ui.field_inset - 4 and shown.len > 0) {
        shown = shown[@import("calc.zig").charLen(shown[0])..];
    }
    const x = row.x + ui.field_inset;
    const y = ui.middleY(row, Size.value);
    text(font, shown, x, y, Size.value, pen);
    ui.caret(x + hud.width(font, shown, Size.value, 0), y, Size.value);
}

pub const open_footer_cells = 4;

pub fn openCancel(box: rl.Rectangle) rl.Rectangle {
    return promptButton(box, open_footer_cells - 1, open_footer_cells);
}
