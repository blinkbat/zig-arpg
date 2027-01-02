const std = @import("std");
const enum_fields = @import("enum_fields.zig");
const liquids = @import("liquids.zig");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_items = @import("map_items.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const rl = @import("raylib");
const editor_panel = @import("editor_panel.zig");
const editor_links = @import("editor_links.zig");
const editor_prompt = @import("editor_prompt.zig");
const terrain = @import("terrain.zig");
const editor = @import("editor.zig");
const wardrobe = @import("wardrobe.zig");
const Hover = @import("editor_tip.zig").Hover;
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");
const ui = @import("editor_ui.zig");
const arena = @import("arena.zig");
const controls = @import("controls.zig");
const editor_fields = @import("editor_fields.zig");
const editor_input = @import("editor_input.zig");
const editor_look = @import("editor_look.zig");
const gen = @import("generation.zig");
const hud = @import("hud.zig");
const jitter = @import("jitter.zig");
const map_files = @import("map_files.zig");
const render_target = @import("render_target.zig");

const Panel = editor_panel.Panel;
const Cover = terrain.Cover;
const DetailRows = editor.DetailRows;
const Entry = editor_panel.Entry;
const FavoriteAction = editor_prompt.FavoriteAction;
const FileAction = editor_panel.FileAction;
const Gauge = editor_panel.Gauge;
const Model = wardrobe.Model;
const Group = Model.Group;
const Kind = map_placement.Kind;
const LeaveChoice = editor_prompt.LeaveChoice;
const LinkFields = editor_links.LinkFields;
const LinkPicker = editor_links.LinkPicker;
const ListFocus = editor_links.ListFocus;
const MapTitleText = editor_panel.MapTitleText;
const PaletteLayout = editor_panel.PaletteLayout;
const Placement = map_placement.Placement;
const Request = editor_panel.Request;
const Save = editor_panel.Save;
const Size = ui.Size;
const SkyButton = editor_panel.SkyButton;
const Tab = editor_panel.Tab;
const actionTip = editor_panel.actionTip;
const borderButton = editor_panel.borderButton;
const borders = terrain.Border.paintable;
const chooseLinkOption = editor_links.chooseLinkOption;
const clickAt = editor_panel.clickAt;
const coverButton = editor_panel.coverButton;
const dayNightButton = editor_panel.dayNightButton;
const detailRow = editor_panel.detailRow;
const extraButton = editor_panel.extraButton;
const extrasFor = editor_panel.extrasFor;
const favorites_tab = editor_panel.favorites_tab;
const fileButton = editor_panel.fileButton;
const firstOf = editor_panel.firstOf;
const foe_entries = editor_panel.foe_entries;
const forest = ui.forest;
const game_view_button = editor_panel.game_view_button;
const gaugeRow = editor_panel.gaugeRow;
const gaugeTrack = editor_panel.gaugeTrack;
const gaugesFor = editor_panel.gaugesFor;
const generatorChoice = editor_panel.generatorChoice;
const gpa = std.heap.page_allocator;
const groupHeadingY = editor_panel.groupHeadingY;
const groupRow = editor_panel.groupRow;
const groupStep = editor_panel.groupStep;
const groupTab = editor_panel.groupTab;
const group_edits = editor_panel.group_edits;
const inside = editor_panel.inside;
const ItemPick = editor_prompt.ItemPick;
const itemButton = ItemPick.itemButton;
const leave_choices = editor_prompt.leave_choices;
const lightPreviewRow = editor_panel.lightPreviewRow;
const linkInput = editor_links.linkInput;
const listRow = editor_prompt.listRow;
const lootStep = editor_prompt.lootStep;
const map_title_button = editor_panel.map_title_button;
const menuCell = editor_panel.menuCell;
const menuRow = editor_panel.menuRow;
const modified_title_mark = editor_panel.modified_title_mark;
const moss_ink = ui.moss_ink;
const newButton = editor_prompt.newButton;
const openCancel = editor_prompt.openCancel;
const open_rows = editor_prompt.open_rows;
const palette = editor_panel.palette;
const palette_top = editor_panel.palette_top;
const pen = ui.pen;
const pixels = editor_panel.pixels;
const playButton = editor_panel.playButton;
const previewTileButton = editor_panel.previewTileButton;
const promptBox = editor_prompt.promptBox;
const promptButton = editor_prompt.promptButton;
const promptRow = editor_prompt.promptRow;
const promptTrack = editor_prompt.promptTrack;
const railItem = editor_panel.railItem;
const railTab = editor_panel.railTab;
const railTrack = editor_panel.railTrack;
const rail_w = ui.rail_w;
const rail_x = ui.rail_x;
const row_fill = ui.row_fill;
const shapeButton = editor_panel.shapeButton;
const shownMapTitle = editor_panel.shownMapTitle;
const skyPreviewRow = editor_panel.skyPreviewRow;
const tabButton = editor_panel.tabButton;
const tunedLiquid = editor_panel.tunedLiquid;
const v2 = rl.Vector2.init;
const warn = ui.warn;
const water_controls = editor_panel.water_controls;
const liquid_controls = editor_panel.liquid_controls;
const liquidReset = editor_panel.liquidReset;

test "each rail menu fits above the group controls and file buttons" {
    const view = ui.view(hud.View.reference);
    const ground = PaletteLayout.init(view, .ground, false);
    try std.testing.expect(ground.count <= ground.rows);
    for ([_]bool{ false, true }) |multi| {
        for (std.enums.values(Group)) |g| {
            var layout = PaletteLayout.init(view, g, multi);
            var reached = std.StaticBitSet(palette.len).initEmpty();
            for (0..(layout.count -| layout.rows) + 1) |first| {
                layout.first = first;
                var below: f32 = palette_top;
                for (palette, 0..) |entry, i| {
                    const box = layout.row(i) orelse continue;
                    try std.testing.expectEqual(g, entry.group());
                    try std.testing.expectEqual(below, box.y);
                    try std.testing.expect(box.height >= Size.small + 8);
                    below = box.y + box.height + ui.tab_gap;
                    reached.set(i);
                }
                try std.testing.expect(below <= layout.bottom);
            }
            for (palette, 0..) |entry, i| try std.testing.expectEqual(entry.group() == g, reached.isSet(i));
            try std.testing.expectEqual(g, firstOf(g).group());
        }
    }
    const last_row = groupRow(view, group_edits.len - 1);
    try std.testing.expect(last_row.y + last_row.height < fileButton(view, .new).y);
    var edge: f32 = 0;
    for (std.enums.values(FileAction)) |action| {
        const button_rect = fileButton(view, action);
        try std.testing.expect(button_rect.x >= edge and button_rect.width > 0);
        edge = button_rect.x + button_rect.width;
    }
}

test "crowded palettes scroll over the list and dispatch the last visible tool" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var draft = wardrobe.Looks{};
    const last = comptime last: {
        var i = palette.len - 1;
        while (palette[i].group() != .props) i -= 1;
        break :last palette[i].armed;
    };
    for ([_]rl.Vector2{ @import("menu.zig").min_window, hud.View.reference, v2(1920, 1080) }) |size| {
        var panel = Panel{};
        defer panel.deinit();
        var look = editor_look.Look{};
        look.selectModel(.tree);
        e.arm(.{ .kind = .tree });
        const view = ui.view(size);
        const top = panel.railLayout(&e, &look, view);
        try std.testing.expect(top.count > top.rows);
        const index = for (palette, 0..) |entry, i| {
            if (std.meta.eql(entry.armed, last)) break i;
        } else unreachable;
        try std.testing.expect(top.row(index) == null);
        const over = inside(view, railItem(0));
        try std.testing.expect(panel.overUi(view, over));
        _ = try panel.update(&e, &look, &draft, .{ .pointer = inside(view, fileButton(view, .save)), .wheel = -40 }, size, 0, area);
        try std.testing.expectEqual(0, panel.palette_focus.first);
        _ = try panel.update(&e, &look, &draft, .{ .pointer = over, .wheel = -40 }, size, 0, area);
        const bottom = panel.railLayout(&e, &look, view);
        try std.testing.expectEqual(top.count - top.rows, bottom.first);
        try std.testing.expectEqual(Kind.tree, e.armed.kind);
        const box = bottom.row(index).?;
        try std.testing.expect(box.y + box.height < fileButton(view, .new).y);
        _ = try panel.update(&e, &look, &draft, .{ .pointer = inside(view, box), .menu = .{ .mouse_pressed = true } }, size, 0, area);
        try std.testing.expectEqual(last, e.armed);
        _ = try panel.update(&e, &look, &draft, .{ .pointer = over, .wheel = 40 }, size, 0, area);
        try std.testing.expectEqual(0, panel.palette_focus.first);
    }
}

test "the palette lists one cave door and each other placeable kind once" {
    for (std.enums.values(Kind)) |kind| {
        var n: usize = 0;
        for (palette) |entry| n += @intFromBool(std.meta.eql(entry.armed, editor.Armed{ .kind = kind }));
        const count: usize = switch (kind) {
            .gate, .vine_cave, .cave_exit => 0,
            else => 1,
        };
        try std.testing.expectEqual(count, n);
    }
}

test "Units lists the Fungal Oaf and Fungal Ravager as units with their own Looks and Generator" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const view = ui.view(@import("menu.zig").min_window);
    for ([_]Kind{ .fungal_oaf, .fungal_ravager }, [_]Kind{ .fungal_ravager, .fungal_oaf }, [_][:0]const u8{ "Fungal Oaf", "Fungal Ravager" }, [_]f32{ -4, 4 }) |kind, other, name, x| {
        const model = Model.of(kind);
        const entry = for (foe_entries) |entry| {
            if (entry.model == model) break entry;
        } else return error.MissingUnit;
        try std.testing.expectEqualStrings(name, model.name());
        for (model.parts()) |part| try std.testing.expect(std.mem.indexOfScalar(wardrobe.Part, Model.of(other).parts(), part) == null);
        try std.testing.expect(model.generator().? != Model.of(other).generator().?);
        e.arm(entry.armed);
        e.rollGhost(x, 2);
        const id = (try e.placeGhost()).?;
        try std.testing.expectEqual(kind, e.map.at(id).?.kind);
        try std.testing.expect(e.map.at(id).?.style == null);
        var hover = Hover{ .pointer = .init(view.w / 2, view.h / 2) };
        Panel.placementTip(view, &e.map, id, &hover);
        try std.testing.expect(std.mem.startsWith(u8, hover.message.constSlice(), name));
    }
}

test "a kind uses the Object tab's detail rows for at most one purpose" {
    for (std.enums.values(map_placement.Kind)) |kind| {
        const count = @as(usize, @intFromBool(kind.holdsItem())) + @intFromBool(kind.styled() != null) + @intFromBool(kind.has(.destination)) + @intFromBool(kind == .crystal);
        try std.testing.expect(count <= 1);
        if (DetailRows.of(kind) == .item) {
            const p = Placement{ .kind = kind, .x = 0, .z = 0 };
            try std.testing.expect(@import("editor_facts.zig").placementText(&p) != null);
        }
    }
}

test "the open list's rows end above its Cancel button" {
    const view = ui.view(hud.View.reference);
    const box = promptBox(view);
    const last = listRow(box, open_rows - 1);
    try std.testing.expect(last.y + last.height <= openCancel(box).y);
    const next = listRow(box, open_rows);
    try std.testing.expect(next.y + next.height > openCancel(box).y);
    for ([_]usize{ 1, 2, 3 }) |count| {
        const row = promptRow(box, box.y, ui.large_button_height);
        const end = promptButton(box, count - 1, count);
        try std.testing.expectApproxEqAbs(row.x + row.width, end.x + end.width, 0.001);
        try std.testing.expectEqual(row.x, promptButton(box, 0, count).x);
    }
}

test "right-click loot edits a bundle on either kind and applies it as one undo" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const pickup = try e.place(.{ .kind = .cracked_fragment, .x = -3, .z = 2 });
    const chest = try e.place(.{ .kind = .chest, .x = 3, .z = 2 });
    e.select(pickup, false);
    e.select(chest, true);
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const box = ItemPick.box(view);
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]u32{ pickup, chest }, [_]editor.Action{ .set_item, .set_contents }) |id, action| {
        const m = e.menu(v2(40, 40), id, null).?;
        const row = std.mem.indexOfScalar(editor.Action, m.actions.constSlice(), action).?;
        panel.openPrompt(.{ .menu = m });
        _ = try panel.updatePrompt(&e, view, clickAt(view, menuRow(view, m, row)), area);
        try std.testing.expectEqual(@as(?u32, id), panel.prompt.?.item.id);
        const other = panel.prompt.?.item.matches(.cracked_fragment)[0];
        try std.testing.expect(other.map.len == 0 and other.id != id);
        for (panel.prompt.?.item.matches(.arrows)) |target| {
            if (target.map.len == 0) try std.testing.expect(id == chest and target.id == pickup);
        }
        const apply = newButton(box, .create);
        _ = try panel.updatePrompt(&e, view, clickAt(view, lootStep(itemButton(box, @intFromEnum(map_items.Item.cracked_fragment)), false)), area);
        _ = try panel.updatePrompt(&e, view, clickAt(view, apply), area);
        try std.testing.expect(panel.prompt != null);
        for (std.enums.values(map_items.Item), 0..) |_, i| {
            const option = itemButton(box, i);
            try std.testing.expect(option.y + option.height <= apply.y);
            _ = try panel.updatePrompt(&e, view, clickAt(view, lootStep(option, true)), area);
        }
        _ = try panel.updatePrompt(&e, view, clickAt(view, lootStep(itemButton(box, @intFromEnum(map_items.Item.arrows)), true)), area);
        try std.testing.expect(e.map.at(id).?.loot.eql(.default));
        _ = try panel.updatePrompt(&e, view, clickAt(view, apply), area);
        try std.testing.expect(panel.prompt == null);
        const loot = e.map.at(id).?.loot;
        try std.testing.expectEqual(@as(u8, 2), loot.count(.arrows));
        try std.testing.expectEqual(@as(u8, 1), loot.count(.empty_flask));
        try std.testing.expectEqual(@as(u16, map_items.Loot.items.len + 1), loot.total());
    }
    _ = try e.undo();
    try std.testing.expectEqual(@as(u8, 2), e.map.at(pickup).?.loot.count(.arrows));
    try std.testing.expect(e.map.at(chest).?.loot.eql(.default));
    const written = try map_format.encode(&e.map);
    defer std.heap.page_allocator.free(written);
    var loaded = try map_format.parse(written);
    defer loaded.deinit();
    try std.testing.expect(loaded.placements.items[0].loot.eql(e.map.at(pickup).?.loot));
    try std.testing.expect(loaded.placements.items[1].loot.eql(.default));
}

test "a note takes a typed title and text, edits in place and applies with the rest of the loot" {
    const Writer = @import("editor_note.zig").Writer;
    var e = editor.Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .cracked_fragment, .x = 0, .z = 2, .loot = .one(.sword) });
    e.select(id, false);
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const box = ItemPick.box(view);
    const area = try arena.testArena();
    defer area.destroy();
    const cell = itemButton(box, ItemPick.note_cell);
    const loot = map_items.Loot;
    try std.testing.expect(cell.y + cell.height <= newButton(box, .create).y and ItemPick.note_cell == loot.items.len);
    panel.openPrompt(.{ .item = try .init(&e, id, .set_item, .one(.sword)) });
    const pick = &panel.prompt.?.item;
    const nowhere = v2(box.x + 2, box.y + 2);
    const Keys = struct {
        fn typing(at: editor_input.Input, text: []const u8) !editor_input.Input {
            var in = editor_input.Input{ .camera = at.camera, .ray = at.ray, .mouse = at.mouse };
            try in.typed.appendSlice(text);
            return in;
        }
    };
    const idle = try Keys.typing(clickAt(view, .init(nowhere.x, nowhere.y, 1, 1)), "");
    var enter = idle;
    enter.enter = true;

    _ = try panel.updatePrompt(&e, view, clickAt(view, cell), area);
    _ = try panel.updatePrompt(&e, view, clickAt(view, newButton(box, .create)), area);
    try std.testing.expect(pick.writing != null);
    _ = try panel.updatePrompt(&e, view, try Keys.typing(idle, " Prisoner's Diary "), area);
    _ = try panel.updatePrompt(&e, view, enter, area);
    _ = try panel.updatePrompt(&e, view, try Keys.typing(idle, "Day 1"), area);
    _ = try panel.updatePrompt(&e, view, enter, area);
    _ = try panel.updatePrompt(&e, view, try Keys.typing(idle, "Day 2"), area);
    _ = try panel.updatePrompt(&e, view, clickAt(view, newButton(box, .create)), area);
    try std.testing.expect(pick.writing == null and e.map.at(id).?.loot.note == null);
    try std.testing.expectEqualStrings("Prisoner's Diary", pick.loot.note.?.title());
    try std.testing.expectEqualStrings("Day 1\nDay 2", pick.loot.note.?.body());

    _ = try panel.updatePrompt(&e, view, clickAt(view, cell), area);
    const page = Writer.row(box, .body);
    _ = try panel.updatePrompt(&e, view, clickAt(view, page), area);
    try std.testing.expect(pick.writing.?.focus == .body);
    var escape = idle;
    escape.escape = true;
    _ = try panel.updatePrompt(&e, view, escape, area);
    try std.testing.expect(panel.prompt != null and pick.writing == null);
    try std.testing.expectEqualStrings("Day 1\nDay 2", pick.loot.note.?.body());

    _ = try panel.updatePrompt(&e, view, enter, area);
    try std.testing.expect(panel.prompt == null);
    const stored = e.map.at(id).?.loot;
    try std.testing.expect(stored.count(.sword) == 1 and stored.total() == 2);
    try std.testing.expectEqualStrings("Prisoner's Diary", stored.note.?.title());
    _ = try e.undo();
    try std.testing.expect(e.map.at(id).?.loot.eql(.one(.sword)));

    panel.openPrompt(.{ .item = try .init(&e, id, .set_item, stored) });
    _ = try panel.updatePrompt(&e, view, clickAt(view, lootStep(cell, false)), area);
    try std.testing.expect(panel.prompt.?.item.writing == null and panel.prompt.?.item.loot.eql(.one(.sword)));
}

test "the contents editor counts other placements once per bundle and skips every edit target" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const chest = try e.place(.{ .kind = .chest, .x = 1, .z = 1, .loot = .one(.bow) });
    const pickup = try e.place(.{ .kind = .cracked_fragment, .x = 2, .z = 1, .loot = .one(.sword) });
    _ = try e.place(.{ .kind = .tree, .x = 4, .z = 1 });
    _ = try e.place(.{ .kind = .chest, .x = 6, .z = 1, .loot = .{ .counts = .{ .arrows = 12, .bow = 1 } } });
    _ = try e.place(.{ .kind = .cracked_fragment, .x = 8, .z = 1, .loot = .one(.arrows) });
    e.select(chest, false);
    e.select(pickup, true);
    var pick = ItemPick{ .id = null, .action = .set_contents, .loot = e.firstPlacement().?.loot };
    defer pick.deinit();
    try pick.scan(&e, .{}, &e.map);
    try std.testing.expectEqual(0, pick.matches(.cracked_fragment).len);
    try std.testing.expectEqual(0, pick.matches(.sword).len);
    try std.testing.expectEqual(1, pick.matches(.bow).len);
    try std.testing.expectEqual(2, pick.matches(.arrows).len);
    const view = ui.view(hud.View.reference);
    const panel = Panel{ .prompt = .{ .item = pick } };
    const row = itemButton(ItemPick.box(view), @intFromEnum(map_items.Item.arrows));
    var hover = Hover{ .pointer = view.toView(inside(view, row)) };
    panel.menuTip(view, &hover);
    try std.testing.expect(std.mem.endsWith(u8, hover.message.constSlice(), "Other placements   2"));
    _ = try e.undo();
    var after = ItemPick{ .id = chest, .action = .set_contents, .loot = pick.loot };
    defer after.deinit();
    try after.scan(&e, .{}, &e.map);
    try std.testing.expectEqual(1, after.matches(.arrows).len);
}

test "a right-clicked object joins the Favorites tab by name and places identical copies" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var tree = Placement{ .kind = .tree, .x = -6, .z = 2, .yaw = 37, .scale = 1.2, .seed = 71, .style = .{ .tree = .{ .crown = .weeping } } };
    tree.tailoring.at(.leaves).set.insert(.red);
    tree.tailoring.at(.leaves).values.red = 120;
    const id = try e.place(tree);
    var panel = Panel{};
    defer panel.deinit();
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const apply = clickAt(view, newButton(promptBox(view), .create));

    const m = e.menu(v2(400, 300), id, null).?;
    const row = std.mem.indexOfScalar(editor.Action, m.actions.constSlice(), .add_favorite).?;
    panel.openPrompt(.{ .menu = m });
    _ = try panel.updatePrompt(&e, view, clickAt(view, menuRow(view, m, row)), area);
    _ = try panel.updatePrompt(&e, view, apply, area);
    try std.testing.expectEqual(@as(?anyerror, error.UnnamedFavorite), panel.prompt.?.favorite_name.failure);
    var typed = editor_input.Input{ .camera = apply.camera, .ray = apply.ray };
    try typed.typed.appendSlice("Big willow");
    _ = try panel.updatePrompt(&e, view, typed, area);
    _ = try panel.updatePrompt(&e, view, apply, area);
    try std.testing.expect(panel.prompt == null);
    try std.testing.expectEqualStrings("Big willow", e.favorites.items()[0].name.constSlice());

    const Press = struct {
        fn at(v: hud.View, box: rl.Rectangle) controls.Frame {
            return .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(v, box) };
        }
    };
    _ = try panel.update(&e, &look, &draft, Press.at(view, railTab(favorites_tab)), size, 0, area);
    try std.testing.expect(panel.favorites);
    _ = try panel.update(&e, &look, &draft, Press.at(view, railItem(0)), size, 0, area);
    try std.testing.expectEqual(editor.Armed{ .favorite = 0 }, e.armed);
    try std.testing.expectEqual(Model.tree, look.model);
    for ([_]f32{ 0, 8 }) |x| {
        e.rollGhost(x, 3);
        var want = tree;
        want.x = x;
        want.z = 3;
        try std.testing.expect(e.map.at((try e.placeGhost()).?).?.same(want));
    }

    _ = try panel.update(&e, &look, &draft, .{ .pointer = inside(view, railItem(0)), .right_mouse = .{ .pressed = true } }, size, 0, area);
    try std.testing.expect(panel.prompt.? == .favorite_menu);
    const screen = panel.prompt.?.favorite_menu.screen;
    const remove = clickAt(view, menuCell(view, screen, FavoriteAction.all.len, @intFromEnum(FavoriteAction.remove)));
    _ = try panel.updatePrompt(&e, view, remove, area);
    var key = editor_input.Input{ .camera = apply.camera, .ray = apply.ray, .enter = true };
    _ = try panel.updatePrompt(&e, view, key, area);
    try std.testing.expect(panel.prompt.? == .remove_favorite);
    key.enter = false;
    key.escape = true;
    _ = try panel.updatePrompt(&e, view, key, area);
    try std.testing.expect(panel.prompt == null and e.armed == .favorite and e.favorites.items().len == 1);
    _ = try panel.update(&e, &look, &draft, .{ .pointer = screen, .right_mouse = .{ .pressed = true } }, size, 0, area);
    try std.testing.expect(panel.prompt.? == .favorite_menu);
    _ = try panel.updatePrompt(&e, view, remove, area);
    _ = try panel.updatePrompt(&e, view, apply, area);
    try std.testing.expect(panel.prompt == null and e.armed == .none and e.favorites.items().len == 0);
    _ = try panel.update(&e, &look, &draft, Press.at(view, groupTab(.props)), size, 0, area);
    try std.testing.expect(!panel.favorites);
}

test "the Favorites list scrolls to its last row and stops above the group controls" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const size = hud.View.reference;
    const view = ui.view(size);
    var draft = wardrobe.Looks{};
    e.select(try e.map.add(.{ .kind = .rock, .x = 0, .z = 0 }), false);
    e.select(try e.map.add(.{ .kind = .rock, .x = 2, .z = 0 }), true);
    const rows = PaletteLayout.init(view, .props, true).rows;
    try std.testing.expect(railItem(rows - 1).y + railItem(rows - 1).height <= groupHeadingY(view));
    for (0..rows + 3) |i| {
        var buf: [16]u8 = undefined;
        try e.favorites.add(try std.fmt.bufPrint(&buf, "Rock {d}", .{i}), .{ .kind = .rock, .x = 0, .z = 0 });
    }
    var panel = Panel{ .favorites = true };
    defer panel.deinit();
    var look = editor_look.Look{};
    const over = inside(view, railItem(0));
    for (0..rows) |_| _ = try panel.update(&e, &look, &draft, .{ .pointer = over, .wheel = -1 }, size, 0, area);
    try std.testing.expectEqual(3, panel.railLayout(&e, &look, view).first);
    _ = try panel.update(&e, &look, &draft, .{ .pointer = over, .menu = .{ .mouse_pressed = true } }, size, 0, area);
    try std.testing.expectEqual(@as(usize, 3), e.armed.favorite);
    try e.removeFavorite(0);
    try std.testing.expectEqual(@as(usize, 2), e.armed.favorite);
    try std.testing.expectEqualStrings("Rock 3", e.favorites.items()[e.armed.favorite].name.constSlice());
    try std.testing.expectEqual(2, panel.railLayout(&e, &look, view).first);
    const track = railTrack();
    const top = pixels(view, track.x + track.width - 1, track.y + 1);
    _ = try panel.update(&e, &look, &draft, .{ .pointer = top, .menu = .{ .mouse_pressed = true } }, size, 0, area);
    try std.testing.expectEqual(0, panel.railLayout(&e, &look, view).first);
    try std.testing.expectEqual(@as(usize, 2), e.armed.favorite);
}

test "the link picker matches door and location labels independently of filename casing" {
    const link = LinkFields{ .id = 1, .mode = .link_door, .values = .{ map_names.boundedName("Cave"), map_names.boundedName("Entrance") } };
    try std.testing.expectEqual(map_files.sameName("cave", "Cave"), link.matches(0, "cave"));
    try std.testing.expect(link.matches(1, "entrance"));
    const location = LinkFields{ .id = 1, .mode = .drop_on_location, .values = .{ map_names.boundedName("Collapse"), .{} } };
    try std.testing.expect(location.matches(0, "collapse"));
}

test "targeted loot history keeps the ground of an unchanged selected ramp" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    const chest = try e.place(.{ .kind = .chest, .x = 0, .z = 2 });
    const ramp = try e.place(.{ .kind = .ramp, .x = -6, .z = -6, .shape = .{ .w = 1.5, .d = 1 } });
    e.select(ramp, false);
    e.select(chest, true);
    const serial = e.groundNow().serial;
    var contents = map_items.Loot.default;
    contents.set(.cracked_fragment, 3);
    try e.setLoot(chest, contents);
    _ = try e.undo();
    try std.testing.expect(e.map.at(chest).?.loot.eql(map_items.Loot.default));
    try std.testing.expectEqual(serial, e.groundNow().serial);
    _ = try e.redo();
    try std.testing.expect(e.map.at(chest).?.loot.eql(contents));
    try std.testing.expectEqual(serial, e.groundNow().serial);
}

test "a crystal name belongs to one selected crystal and survives undo and map storage" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    const id = try e.place(.{ .kind = .crystal, .x = 0, .z = 2 });
    const other = try e.place(.{ .kind = .crystal, .x = 5, .z = 2 });
    const ramp = try e.place(.{ .kind = .ramp, .x = -6, .z = -6, .shape = .{ .w = 1.5, .d = 1 } });
    e.select(ramp, false);
    e.select(other, true);
    e.select(id, true);
    const serial = e.groundNow().serial;
    try std.testing.expect(e.selected(ramp) and e.selected(other));
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const area = try arena.testArena();
    defer area.destroy();
    const m = e.menu(v2(40, 40), id, null).?;
    panel.openPrompt(.{ .menu = m });
    const row = menuRow(view, m, std.mem.indexOfScalar(editor.Action, m.actions.constSlice(), .name_crystal).?);
    _ = try panel.updatePrompt(&e, view, clickAt(view, row), area);
    const title = "René's 50% Rock";
    var in = clickAt(view, linkInput(promptBox(view), 0));
    try in.typed.appendSlice(" " ++ title ++ " ");
    in.enter = true;
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings(title, e.map.at(id).?.crystal_name.constSlice());
    try std.testing.expectEqualStrings("", e.map.at(other).?.crystal_name.constSlice());
    try e.editCrystalName(id, " ");
    try std.testing.expectEqualStrings("", e.map.at(id).?.crystal_name.constSlice());
    _ = try e.undo();
    const written = try map_format.encode(&e.map);
    defer std.heap.page_allocator.free(written);
    var loaded = try map_format.parse(written);
    defer loaded.deinit();
    try std.testing.expectEqualStrings(title, loaded.placements.items[0].crystal_name.constSlice());
    try std.testing.expectEqualStrings("", loaded.placements.items[1].crystal_name.constSlice());
    _ = try e.redo();
    try std.testing.expectEqualStrings("", e.map.at(id).?.crystal_name.constSlice());
    try std.testing.expectEqual(serial, e.groundNow().serial);
}

test "the cave context menu names a door and picks its remote destination" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    const id = try e.place(.{ .kind = .cave, .x = 0, .z = 2 });
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const area = try arena.testArena();
    defer area.destroy();
    const m = e.menu(v2(40, 40), id, null).?;
    const actions = m.actions.constSlice();
    panel.openPrompt(.{ .menu = m });
    const name_row = menuRow(view, m, std.mem.indexOfScalar(editor.Action, actions, .name_door).?);
    _ = try panel.updatePrompt(&e, view, clickAt(view, name_row), area);
    try std.testing.expectEqual(.name_door, panel.prompt.?.link.mode);
    var in = clickAt(view, linkInput(promptBox(view), 0));
    try in.typed.appendSlice("oéuter");
    in.enter = true;
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("outer", e.map.at(id).?.door_name.constSlice());

    panel.openPrompt(.{ .menu = m });
    const link_row = menuRow(view, m, std.mem.indexOfScalar(editor.Action, actions, .link_door).?);
    _ = try panel.updatePrompt(&e, view, clickAt(view, link_row), area);
    try std.testing.expectEqual(.link_door, panel.prompt.?.link.mode);
    try chooseLinkOption(&panel, &e, view, area, 0, map_bundle.first_cave);
    try chooseLinkOption(&panel, &e, view, area, 1, "entrance");
    _ = try panel.updatePrompt(&e, view, clickAt(view, newButton(promptBox(view), .create)), area);
    try std.testing.expect(panel.prompt == null);
    const door = e.map.at(id).?;
    try std.testing.expectEqualStrings(map_bundle.first_cave, door.destination.constSlice());
    try std.testing.expectEqualStrings("entrance", door.target_door.constSlice());
    panel.openLink(&e, id, .link_door);
    try chooseLinkOption(&panel, &e, view, area, 0, "");
    try std.testing.expectEqual(@as(usize, 0), panel.prompt.?.link.values[1].len);
    const target = try e.map.add(.{ .kind = .vine_cave, .x = 0, .z = 10, .door_name = map_names.boundedName("local") });
    try chooseLinkOption(&panel, &e, view, area, 1, "local");
    _ = try panel.updatePrompt(&e, view, clickAt(view, newButton(promptBox(view), .create)), area);
    try std.testing.expectEqual(target, e.map.namedDoor(e.map.at(id).?.target_door.constSlice()).?);
    try std.testing.expectEqual(@as(usize, 0), e.map.at(id).?.destination.len);
    _ = try e.undo();
    try std.testing.expectEqualStrings(map_bundle.first_cave, e.map.at(id).?.destination.constSlice());

    for ([_]editor.Action{ .add_door_vines, .remove_door_vines }, [_]Kind{ .vine_cave, .cave }) |action, kind| {
        const menu = e.menu(v2(40, 40), id, null).?;
        panel.openPrompt(.{ .menu = menu });
        const row = menuRow(view, menu, std.mem.indexOfScalar(editor.Action, menu.actions.constSlice(), action).?);
        _ = try panel.updatePrompt(&e, view, clickAt(view, row), area);
        const edited = e.map.at(id).?;
        try std.testing.expectEqual(kind, edited.kind);
        try std.testing.expectEqualStrings("outer", edited.door_name.constSlice());
        try std.testing.expectEqualStrings(map_bundle.first_cave, edited.destination.constSlice());
        try std.testing.expectEqualStrings("entrance", edited.target_door.constSlice());
    }
    _ = try e.undo();
    try std.testing.expectEqual(.vine_cave, e.map.at(id).?.kind);
}

test "fog door context picker applies a particular boss, saves, unlinks and undoes" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.newMap("test_fog_door", 40, 40);
    const tree = try e.map.add(.{ .kind = .tree, .x = 10, .z = 10 });
    const id = try e.map.add(.{ .kind = .fog_door, .x = 0, .z = 0, .shape = jitter.defaultShape(.fog_door) });
    _ = try e.map.add(.{ .kind = .mother_lantern, .x = -8, .z = 5 });
    const boss = try e.map.add(.{ .kind = .mother_lantern, .x = 8, .z = 5 });
    e.select(tree, false);
    try e.deleteSelection();
    try std.testing.expect(boss != 3);
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const m = e.menu(.init(350, 200), id, null).?;
    panel.openPrompt(.{ .menu = m });
    const row = menuRow(view, m, std.mem.indexOfScalar(editor.Action, m.actions.constSlice(), .set_boss).?);
    _ = try panel.updatePrompt(&e, view, clickAt(view, row), area);
    const name = "Ljósa, Mother Lantern #3 (8.0, 5.0)";
    try chooseLinkOption(&panel, &e, view, area, 0, name);
    try std.testing.expectEqual(@as(u32, 0), e.map.at(id).?.boss);
    try std.testing.expectEqual(boss, panel.prompt.?.link.boss_id.?);
    panel.prompt.?.link.values[0] = map_names.boundedName("Updated caption");
    const apply = clickAt(view, newButton(promptBox(view), .create));
    _ = try panel.updatePrompt(&e, view, apply, area);
    const key = e.map.at(id).?.boss;
    try std.testing.expectEqual(boss, e.map.bossPlacement(key).?.id);
    const saved = try map_format.encode(&e.map);
    defer gpa.free(saved);
    var loaded = try map_format.parse(saved);
    defer loaded.deinit();
    try std.testing.expectEqual(@as(f32, 8), loaded.bossPlacement(loaded.placements.items[0].boss).?.x);
    panel.openLink(&e, id, .set_boss);
    try std.testing.expectEqualStrings(name, panel.prompt.?.link.values[0].constSlice());
    try std.testing.expectEqual(boss, panel.prompt.?.link.boss_id.?);
    try chooseLinkOption(&panel, &e, view, area, 0, "");
    _ = try panel.updatePrompt(&e, view, apply, area);
    try std.testing.expectEqual(@as(u32, 0), e.map.at(id).?.boss);
    _ = try e.undo();
    try std.testing.expectEqual(key, e.map.at(id).?.boss);
    e.select(boss, false);
    try e.deleteSelection();
    try std.testing.expectEqual(@as(u32, 0), e.map.at(id).?.boss);
    _ = try e.undo();
    try std.testing.expectEqual(boss, e.map.bossPlacement(e.map.at(id).?.boss).?.id);
    e.select(id, false);
    e.select(boss, true);
    try e.duplicateSelection();
    const copied = e.map.at(e.selection.items[0]).?;
    try std.testing.expect(copied.boss != key);
    try std.testing.expectEqual(e.selection.items[1], e.map.bossPlacement(copied.boss).?.id);
}

test "location dropdowns link and unlink boulders and map titles have their own undo step" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.newMap("test_title", 30, 30);
    _ = try e.map.add(.{ .kind = .location, .x = 1, .z = 0, .location_name = map_names.boundedName("bridge") });
    const boulder = try e.map.add(.{ .kind = .boulder, .x = 3, .z = 4 });
    e.select(boulder, false);
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const apply = clickAt(view, newButton(promptBox(view), .create));
    for ([_][]const u8{ "bridge", "" }) |name| {
        panel.openLink(&e, boulder, .drop_on_location);
        try chooseLinkOption(&panel, &e, view, area, 0, name);
        _ = try panel.updatePrompt(&e, view, apply, area);
        try std.testing.expectEqualStrings(name, e.map.at(boulder).?.location_name.constSlice());
    }
    panel.openPrompt(.{ .title = .{} });
    var typing = apply;
    try typing.typed.appendSlice("Côte");
    _ = try panel.updatePrompt(&e, view, typing, area);
    try std.testing.expectEqualStrings("Côte", e.map.name.constSlice());
    try std.testing.expectEqualStrings("test_title", e.name.constSlice());
    _ = try e.undo();
    try std.testing.expectEqualStrings("test_title", e.map.name.constSlice());
    _ = try e.undo();
    try std.testing.expectEqualStrings("bridge", e.map.at(boulder).?.location_name.constSlice());
}

test "a list scrolls only from clicks on its drawn bar" {
    const first = rl.Rectangle.init(0, 0, 100, 10);
    const last = rl.Rectangle.init(0, 90, 100, 10);
    const bar = ui.list_bar.rail(first.x + first.width, first.y, last.y + last.height - first.y);
    var focus = ListFocus{};
    const press = controls.MenuInput{ .mouse_pressed = true, .mouse_down = true };
    try std.testing.expect(!focus.updateBar(.{ .x = bar.x - 1, .y = 50 }, press, first, last, 40, 10));
    try std.testing.expect(focus.updateBar(.{ .x = bar.x + 1, .y = 50 }, press, first, last, 40, 10));
    try std.testing.expect(focus.first > 0);
    try std.testing.expect(focus.updateBar(v2(-20, 150), .{ .mouse_down = true }, first, last, 40, 10));
    try std.testing.expectEqual(30, focus.first);
    try std.testing.expect(focus.index >= focus.first);
    try std.testing.expect(focus.updateBar(v2(120, -1), .{ .mouse_released = true }, first, last, 40, 10));
    try std.testing.expectEqual(0, focus.first);
    try std.testing.expect(!focus.updateBar(v2(99, 90), .{ .mouse_down = true }, first, last, 40, 10));
}

test "list focus follows arrows, endpoints, typing and wheel without hiding the active row" {
    const names = [_][]const u8{ "arch", "beach", "bridge", "brook", "cliff", "gate", "grove", "pond", "vale" };
    var focus = ListFocus{};
    var in = clickAt(ui.view(hud.View.reference), map_title_button);
    in.end = true;
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 8), focus.index);
    try std.testing.expectEqual(@as(usize, 5), focus.first);
    in.end = false;
    in.menu.up = true;
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 7), focus.index);
    in.menu = .{};
    try in.typed.appendSlice("BR");
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 2), focus.index);
    in.typed = .{};
    try in.typed.append('o');
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 3), focus.index);
    in.typed = .{};
    in.backspace = true;
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqualStrings("BR", focus.prefix.constSlice());
    try std.testing.expectEqual(@as(usize, 2), focus.index);
    in.backspace = false;
    in.wheel = -1;
    for (0..12) |_| focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 5), focus.index);
    in.wheel = 0;
    in.home = true;
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 0), focus.first);
    try std.testing.expectEqual(@as(usize, 0), focus.index);
    focus.update(in, &.{}, 0, 4);
}

test "a link picker reveals the current location and keeps navigation separate from Apply" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    for (0..10) |i| {
        var buf: [8]u8 = undefined;
        const name = try std.fmt.bufPrint(&buf, "site{d}", .{i});
        _ = try e.map.add(.{ .kind = .location, .x = 1, .z = 0, .location_name = map_names.boundedName(name) });
    }
    const id = try e.map.add(.{ .kind = .boulder, .x = 3, .z = 4, .location_name = map_names.boundedName("site9") });
    var p = Panel{};
    defer p.deinit();
    const view = ui.view(hud.View.reference);
    const click = clickAt(view, linkInput(promptBox(view), 0));
    e.select(id, false);
    p.openLink(&e, id, .drop_on_location);
    _ = try p.updatePrompt(&e, view, click, area);
    const focus = p.prompt.?.link.picker.?.focus;
    try std.testing.expectEqual(@as(usize, 10), focus.index);
    try std.testing.expectEqual(@as(usize, 11 - LinkPicker.rows), focus.first);
    const bar = p.prompt.?.link.picker.?.row(promptBox(view), view, 0);
    var jump = click;
    jump.mouse = pixels(view, bar.x + bar.width - 2, bar.y + 1);
    _ = try p.updatePrompt(&e, view, jump, area);
    try std.testing.expectEqual(@as(usize, 0), p.prompt.?.link.picker.?.focus.index);
    try std.testing.expectEqualStrings("site9", p.prompt.?.link.values[0].constSlice());
    var in = editor_input.Input{ .camera = click.camera, .ray = click.ray, .menu = .{ .up = true } };
    _ = try p.updatePrompt(&e, view, in, area);
    in.menu = .{ .back = true };
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expect(p.prompt.?.link.picker == null);
    try std.testing.expectEqualStrings("site9", p.prompt.?.link.values[0].constSlice());
    _ = try p.updatePrompt(&e, view, click, area);
    in.menu = .{ .up = true };
    _ = try p.updatePrompt(&e, view, in, area);
    in.menu = .{ .confirm = true };
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("site8", p.prompt.?.link.values[0].constSlice());
    try std.testing.expectEqualStrings("site9", e.map.at(id).?.location_name.constSlice());
    in.menu = .{};
    in.enter = true;
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("site8", e.map.at(id).?.location_name.constSlice());
}

test "floor sliders capture a single dimension and ignore a release from another control" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var p = Panel{};
    defer p.deinit();
    p.openPrompt(.{ .new = .{} });
    const view = ui.view(hud.View.reference);
    const box = promptBox(view);
    var in = clickAt(view, promptTrack(box, 1));
    in.pressed = false;
    in.released = true;
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expectEqual(terrain_grid.default_floor, p.prompt.?.new.d);
    in = clickAt(view, promptTrack(box, 0));
    in.down = true;
    _ = try p.updatePrompt(&e, view, in, area);
    in.pressed = false;
    in.down = false;
    in.released = true;
    in.mouse = pixels(view, box.x + box.width, promptTrack(box, 1).y);
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expectEqual(terrain_grid.max_floor, p.prompt.?.new.w);
    try std.testing.expectEqual(terrain_grid.default_floor, p.prompt.?.new.d);
    try std.testing.expect(p.prompt.?.new.dragging == null);
}

test "a map title is edited at the caret and keeps complete characters at the byte limit" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var panel = Panel{};
    defer panel.deinit();
    const prefix = "a" ** (map_names.name_capacity - 2);
    panel.openPrompt(.{ .title = .{ .text = map_names.boundedName(prefix) } });
    const view = ui.view(hud.View.reference);
    var in = clickAt(view, promptBox(view));
    in.pressed = false;
    try in.typed.appendSlice("éx");
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings(prefix ++ "é", panel.prompt.?.title.text.constSlice());
    in.typed = .{};
    in.text.home = true;
    in.text.delete = true;
    _ = try panel.updatePrompt(&e, view, in, area);
    in.text = .{};
    try in.typed.append('C');
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("C" ++ prefix[1..] ++ "é", panel.prompt.?.title.text.constSlice());
    in.typed = .{};
    in.text.undo = true;
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings(prefix[1..] ++ "é", panel.prompt.?.title.text.constSlice());
}

test "dark editor text and button states keep small text contrast" {
    const colors = struct {
        fn linear(byte: u8) f32 {
            const c = @as(f32, @floatFromInt(byte)) / 255;
            return if (c <= 0.04045) c / 12.92 else std.math.pow(f32, (c + 0.055) / 1.055, 2.4);
        }

        fn luminance(c: rl.Color) f32 {
            const w = render_target.rec709_weights;
            return w[0] * linear(c.r) + w[1] * linear(c.g) + w[2] * linear(c.b);
        }

        fn ratio(x: rl.Color, y: rl.Color) f32 {
            const a = luminance(x);
            const b = luminance(y);
            return (@max(a, b) + 0.05) / (@min(a, b) + 0.05);
        }
    };
    for ([_]ui.RowColors{
        ui.accent,
        ui.quiet,
        ui.secondary,
        ui.approve,
        ui.danger,
        ui.menu_row,
        ui.category_row,
        ui.rowColors(true),
        ui.rowColors(false),
        ui.railColors(false),
        .{ .ink = pen, .fill = ui.active_row },
        .{ .ink = pen, .fill = ui.selection },
        .{ .ink = ui.muted, .fill = row_fill },
        .{ .ink = moss_ink, .fill = ui.surface },
        .{ .ink = warn, .fill = ui.surface },
        .{ .ink = ui.muted, .fill = forest },
        .{ .ink = ui.muted, .fill = ui.tile },
        .{ .ink = ui.chosen, .fill = forest },
        .{ .ink = forest, .fill = ui.water_blue },
        .{ .ink = forest, .fill = ui.lilac },
    }) |pair| try std.testing.expect(colors.ratio(pair.ink, pair.fill) >= 4.5);
    for ([_]rl.Color{ ui.field_edge, ui.chosen, warn }) |edge| {
        for ([_]rl.Color{ forest, ui.surface, ui.tile }) |fill| try std.testing.expect(colors.ratio(edge, fill) >= 3);
    }
}

test "a fitted map title keeps its unsaved marker" {
    var font_buf: @import("game_fixture.zig").BlockFont = undefined;
    const font = font_buf.init(@intFromFloat(Size.body), 20);
    var buf: MapTitleText = undefined;
    const name = "é" ** (map_names.name_capacity / 2);
    const shown = shownMapTitle(font, &buf, name, true);
    try std.testing.expect(std.mem.endsWith(u8, shown, hud.fit_suffix ++ modified_title_mark));
    try std.testing.expect(std.unicode.utf8ValidateSlice(shown));
    try std.testing.expect(hud.width(font, shown, Size.body, 0) <= map_title_button.width - ui.field_reserve);
    try std.testing.expectEqualStrings("Côte", shownMapTitle(font, &buf, "Côte", false));
}

test "leaving Look during a held adjustment banks one undoable object edit" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(tree, false);
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.tree);
    look.tuning = true;
    var draft = wardrobe.Looks{};
    const size = v2(1280, 720);
    const view = ui.view(size);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .right = true, .right_held = true }, .pointer = v2(0, 0) }, size, 0, area);
    try std.testing.expect(e.gesture != null);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .right_held = true }, .pointer = clickAt(view, tabButton(view, .object)).mouse }, size, 0, area);
    try std.testing.expect(panel.tab == .object and e.gesture == null);
    try std.testing.expect(!e.map.get(tree).?.tailoring.empty());
    _ = try e.undo();
    try std.testing.expect(e.map.get(tree).?.tailoring.empty());
}

test "cancel and a failed replacement leave the current map intact" {
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(map_files.fixture_dir);
    try tmp.dir.writeFile(.{ .sub_path = std.fmt.comptimePrint(map_files.path_format, .{ map_files.fixture_dir, comptime map_bundle.fixtureName("bad_open") }), .data = "invalid" });
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(map_bundle.fixtureName("keep_me"), 42, 44);
    var p = Panel{};
    defer p.deinit();
    const view = ui.view(v2(1280, 720));
    const box = promptBox(view);
    p.prompt = .{ .unsaved = .open };
    const cancel = promptButton(box, @intFromEnum(LeaveChoice.cancel), leave_choices);
    try std.testing.expect((try p.updatePrompt(&e, view, clickAt(view, cancel), area)) == .none);
    try std.testing.expect(p.prompt == null and e.dirty());

    p.chooseMap(&e, .open);
    const folder = clickAt(view, listRow(box, 0));
    for (p.prompt.?.open.names) |name| try std.testing.expect(!map_files.isFixture(name));
    try std.testing.expectEqual(.none, try p.updatePrompt(&e, view, folder, area));
    try std.testing.expect(p.prompt.?.open.tests);
    for (p.prompt.?.open.names) |name| try std.testing.expect(map_files.isFixture(name));
    try std.testing.expectEqual(.none, try p.updatePrompt(&e, view, .{ .camera = folder.camera, .ray = folder.ray, .escape = true }, area));
    try std.testing.expect(!p.prompt.?.open.tests);
    try std.testing.expectEqual(.none, try p.updatePrompt(&e, view, folder, area));
    var open = &p.prompt.?.open;
    const index = for (open.names, 1..) |name, i| {
        if (std.mem.eql(u8, name, map_bundle.fixtureName("bad_open"))) break i;
    } else return error.MissingTestMap;
    open.focus.reveal(index, open_rows);
    try std.testing.expect((try p.updatePrompt(&e, view, clickAt(view, listRow(box, index - open.focus.first)), area)) == .none);
    try std.testing.expect(e.dirty() and e.map.floor_w == 42);
    try std.testing.expectEqualStrings(map_bundle.fixtureName("keep_me"), e.name.constSlice());
    var over_cap = world.World{};
    defer over_cap.deinit();
    for (0..arena.max_braziers + 1) |_| _ = try over_cap.add(.{ .kind = .brazier, .x = 0, .z = 0 });
    try e.store.save(&over_cap, map_bundle.fixtureName("over_cap"));
    try std.testing.expectError(error.TooManyBraziers, e.open(map_bundle.fixtureName("over_cap"), area));
    try std.testing.expect(e.dirty() and e.map.floor_w == 42);
    try std.testing.expectEqualStrings(map_bundle.fixtureName("keep_me"), e.name.constSlice());
}

test "new map and save as refuse an existing map name even if the file is malformed" {
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(map_files.fixture_dir);
    const taken = comptime map_bundle.fixtureName("name_in_use");
    const filename = comptime if (@import("builtin").os.tag == .windows) map_bundle.fixtureName("Name_In_Use") else taken;
    const path = std.fmt.comptimePrint(map_files.path_format, .{ map_files.fixture_dir, filename });
    try tmp.dir.writeFile(.{ .sub_path = path, .data = "malformed" });
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap("", 42, 44);
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(v2(1280, 720));
    const create = clickAt(view, newButton(promptBox(view), .create));
    for ([_]?Save{ null, .{} }) |save_as| {
        for ([_][]const u8{ taken, map_bundle.fixture_map }) |name| {
            panel.openPrompt(.{ .new = .{ .name = map_names.boundedName(name), .w = 40, .d = 40, .save_as = save_as } });
            try std.testing.expectEqual(.none, try panel.updatePrompt(&e, view, create, area));
            try std.testing.expectEqual(@as(?anyerror, error.MapNameInUse), panel.prompt.?.new.name_error);
            try std.testing.expect(e.dirty() and e.name.len == 0 and e.map.floor_w == 42 and e.map.floor_d == 44);
        }
    }
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("malformed", try tmp.dir.readFile(path, &buffer));
}

test "renaming a map file reopens the title prompt only for an unapplied title" {
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(comptime map_bundle.fixtureName("rename_before"), 40, 40);
    try e.setMapTitle("Coast");
    try e.save();
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const apply = clickAt(view, newButton(promptBox(view), .create));
    panel.openPrompt(.{ .rename_file = .{ .name = e.name, .title_draft = .{ .text = map_names.boundedName("Draft") } } });
    _ = try panel.updatePrompt(&e, view, .{ .camera = apply.camera, .ray = apply.ray, .escape = true }, area);
    try std.testing.expectEqualStrings("Draft", panel.prompt.?.title.text.constSlice());
    for ([_][]const u8{ "Coast", "Quarry" }, [_][]const u8{ comptime map_bundle.fixtureName("rename_first"), comptime map_bundle.fixtureName("rename_second") }) |title, name| {
        panel.openPrompt(.{ .rename_file = .{ .name = map_names.boundedName(name), .title_draft = .{ .text = map_names.boundedName(title), .can_rename = true } } });
        const request = try panel.updatePrompt(&e, view, apply, area);
        try std.testing.expectEqualStrings(name, request.renamed.after.constSlice());
        try std.testing.expectEqualStrings("Coast", e.map.name.constSlice());
        if (std.mem.eql(u8, title, "Coast")) {
            try std.testing.expect(panel.prompt == null);
        } else try std.testing.expectEqualStrings(title, panel.prompt.?.title.text.constSlice());
    }
}

test "save as edits a prefilled UTF-8 name and only clears errors when the name changes" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var panel = Panel{};
    defer panel.deinit();
    panel.openPrompt(.{ .new = .{
        .name = map_names.boundedName("map_é"),
        .save_as = .{},
        .name_error = error.MapNameInUse,
    } });
    const view = ui.view(hud.View.reference);
    var in = clickAt(view, promptBox(view));
    in.pressed = false;
    try in.typed.appendSlice("é!");
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("map_é", panel.prompt.?.new.name.constSlice());
    try std.testing.expectEqual(@as(?anyerror, error.MapNameInUse), panel.prompt.?.new.name_error);

    in.typed = .{};
    in.backspace = true;
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("map_", panel.prompt.?.new.name.constSlice());
    try std.testing.expectEqual(@as(?anyerror, null), panel.prompt.?.new.name_error);

    in.backspace = false;
    try in.typed.appendSlice("B-2");
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("map_b-2", panel.prompt.?.new.name.constSlice());
}

test "editor fight targets the selected foe or the isolated model" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .sporeling, .x = 3, .z = 0 });
    e.select(id, false);
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    var panel = Panel{ .tab = .object };
    defer panel.deinit();
    const size = v2(1280, 720);
    const view = ui.view(size);
    const click = controls.MenuInput{ .mouse_pressed = true };
    const object = inside(view, editor_look.fightButton(view, true));
    const selected = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = object }, size, 0, area);
    try std.testing.expect(selected == .fight and selected.fight == .sporeling);
    panel.tab = .look;
    look.selectModel(.fire_imp);
    look.setIsolated(true);
    const fight = editor_look.fightButton(view, false);
    const gap = pixels(view, fight.x - 4, fight.y + 5);
    try std.testing.expectEqual(Request.none, try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = gap }, size, 0, area));
    try std.testing.expect(look.isolated);
    const at = inside(view, fight);
    const preview = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = at }, size, 0, area);
    try std.testing.expect(preview == .fight and preview.fight == .fire_imp);
    const confirm = try panel.update(&e, &look, &draft, .{ .menu = .{ .confirm = true } }, size, 0, area);
    try std.testing.expect(confirm == .fight and confirm.fight == .fire_imp);
    try std.testing.expect(e.selected(id) and look.isolated);
    look.selectModel(.hero);
    try std.testing.expect(look.opponent() == null);
}

test "Reset to Game View restores gameplay framing at the edited spot from either tab" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.paint(3, 4, false);
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    for ([_]Tab{ .object, .look }, [_]rl.Vector2{ v2(1280, 720), v2(768, 900) }) |tab, size| {
        var panel = Panel{ .tab = tab };
        look.isolated = tab == .look;
        e.orbit = .{ .target = .init(3, -7, 4), .yaw = 1, .pitch = -0.3, .dist = 65 };
        const at = inside(ui.view(size), game_view_button);
        try std.testing.expect(panel.overUi(ui.view(size), at));
        _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = at }, size, 0, area);
        const play_camera = @import("play_camera.zig");
        try std.testing.expect(!look.isolated);
        try std.testing.expectEqual((editor.Orbit{}).yaw, e.orbit.yaw);
        try std.testing.expectEqual((editor.Orbit{}).pitch, e.orbit.pitch);
        try std.testing.expectEqual(rl.Vector3.init(3, terrain.step + play_camera.focus_y, 4), e.orbit.target);
        try std.testing.expectApproxEqAbs(play_camera.viewHeight(size.x / size.y), e.orbit.camera().fovy, 0.0001);
    }
}

test "the top bar opens each workspace and stays clear of the panels" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = @import("menu.zig").min_window;
    const view = ui.view(size);
    for (std.enums.values(editor_panel.Workspace)) |w| {
        var panel = Panel{};
        const box = editor_panel.workspaceTab(w);
        try std.testing.expect(box.x + box.width <= view.w and box.y + box.height < ui.bar_height);
        try std.testing.expect(ui.bar_height < ui.withLabel(map_title_button).y and ui.bar_height < tabButton(view, .object).y);
        const at = inside(view, box);
        try std.testing.expect(panel.overUi(view, at));
        look.isolated = true;
        const request = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = at }, size, 0, area);
        if (w == .map) {
            try std.testing.expectEqual(editor_panel.Request.none, request);
            try std.testing.expect(!look.isolated);
        } else try std.testing.expectEqual(w, request.workspace);
    }
}

test "the status bar along the viewport bottom is panel space" {
    const size = @import("menu.zig").min_window;
    const view = ui.view(size);
    const panel = Panel{};
    const bar = ui.statusBar(view);
    try std.testing.expect(panel.overUi(view, inside(view, bar)));
    const commands = ui.commandBar(view);
    try std.testing.expect(panel.overUi(view, inside(view, commands)));
    const above = rl.Rectangle.init(bar.x, commands.y - bar.height, bar.width, bar.height);
    try std.testing.expect(!panel.overUi(view, inside(view, above)));
}

test "Play from here requests the F5 playtest from either map editor tab" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = @import("menu.zig").min_window;
    const view = ui.view(size);
    for ([_]Tab{ .object, .look }) |tab| {
        var panel = Panel{ .tab = tab };
        const at = inside(view, playButton(view));
        try std.testing.expect(panel.overUi(view, at));
        const request = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = at }, size, 0, area);
        try std.testing.expectEqual(.playtest, std.meta.activeTag(request));
    }
}

test "the paint row stays lit for whichever cover it arms" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    for (std.enums.values(Cover)) |cover| {
        panel.paint_cover = cover;
        panel.selectPaint(&e, &look);
        var rows: usize = 0;
        for (palette) |entry| if (entry.lit(e.armed)) {
            try std.testing.expect(entry.armed == .cover);
            rows += 1;
        };
        try std.testing.expectEqual(@as(usize, 1), rows);
    }
    e.arm(.none);
    for (palette) |entry| try std.testing.expect(!entry.lit(e.armed));
}

test "terrain palette selects materials and paints each brush footprint" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const click = controls.MenuInput{ .mouse_pressed = true };
    for ([_]rl.Rectangle{ groupTab(.ground), coverButton(view, .red_clay) }) |box| {
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, box) }, size, 0, area);
    }
    try std.testing.expectEqual(Tab.object, panel.tab);
    try std.testing.expectEqual(Cover.red_clay, e.armed.cover);
    try std.testing.expectEqual(Request.isolate, try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, previewTileButton(view)) }, size, 0, area));
    try std.testing.expectEqual(wardrobe.Part.red_clay, look.slot);
    for ([_]Cover{ .fungal_dirt, .dark_fungal_dirt }) |cover| {
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, coverButton(view, cover)) }, size, 0, area);
        try std.testing.expectEqual(cover, e.armed.cover);
        try std.testing.expectEqual(Request.isolate, try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, previewTileButton(view)) }, size, 0, area));
        try std.testing.expectEqual(wardrobe.Part.ofCover(cover), look.slot);
    }
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, coverButton(view, .red_clay)) }, size, 0, area);
    const border = borderButton(view, std.mem.indexOfScalar(terrain.Border, borders, .jagged).?);
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, border) }, size, 0, area);
    e.brush.radius = 1.5;
    for (std.enums.values(editor.Brush.Shape), [_]usize{ 29, 49, 25 }) |shape, expected| {
        const box = shapeButton(view, shape, 1);
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, box) }, size, 0, area);
        e.paint(0.25, 0.25, false);
        try std.testing.expectEqual(terrain.Border.jagged, e.groundNow().cells.at(terrain.cellAt(0.25, 0.25).?).border);
        try std.testing.expectEqual(expected, std.mem.count(Cover, e.map.terrain.cover.items, &.{.red_clay}));
        e.paint(0.25, 0.25, true);
    }
    for (palette, 0..) |entry, i| {
        if (!entry.armed.drivesPanel()) continue;
        panel.tab = .look;
        look.setIsolated(true);
        const row = PaletteLayout.init(view, .ground, false).row(i).?;
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = clickAt(view, row).mouse }, size, 0, area);
        try std.testing.expect(panel.tab == .object and !look.isolated);
    }
}

test "location tint swatches respond to a click and night preview stays out of undo" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var panel = Panel{ .tab = .object };
    defer panel.deinit();
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const id = try e.place(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 9, .d = 8 }, .light = 70 });
    e.select(id, false);
    const size = hud.View.reference;
    const view = ui.view(size);
    const gauges = gaugesFor(&e);
    const i = (Gauge{ .field = .light_tint }).index(gauges.constSlice()).?;
    const track = gaugeTrack(view, i);
    const moon = pixels(view, track.x + track.width * 5 / 7, track.y + 6);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = moon }, size, 0, area);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = moon }, size, 0, area);
    try std.testing.expect(e.map.get(id).?.light_tint == 5);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, dayNightButton(lightPreviewRow(view, gauges.len), true)) }, size, 0, area);
    try std.testing.expect(e.preview_night and !e.sky_preview_night and e.map.get(id).?.light_night == 0);
    _ = try e.undo();
    try std.testing.expect(e.map.get(id).?.light_tint == 0 and e.map.get(id).?.light == 70);
    const sight_row = (Gauge{ .field = .light_sight }).index(gauges.constSlice()).?;
    const sight_track = gaugeTrack(view, sight_row);
    const extend = pixels(view, sight_track.x + sight_track.width - 1, sight_track.y + 6);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = extend }, size, 0, area);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = extend }, size, 0, area);
    try std.testing.expect(e.map.get(id).?.light_sight == 1);
    _ = try e.undo();
    try std.testing.expect(e.map.get(id).?.light_sight == 0);
    const night_row = (Gauge{ .field = .night_weather }).index(gauges.constSlice()).?;
    const night_track = gaugeTrack(view, night_row);
    const last = pixels(view, night_track.x + night_track.width - 1, night_track.y + 6);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = last }, size, 0, area);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = last }, size, 0, area);
    try std.testing.expect(e.map.get(id).?.night_weather == .moonbeams and e.map.get(id).?.weather == .map);
    _ = try e.undo();
    try std.testing.expectEqual(map_placement.LocalWeather.map, e.map.get(id).?.night_weather);
    const preview_button = dayNightButton(lightPreviewRow(view, gauges.len), true);
    try std.testing.expect(preview_button.y + preview_button.height <= view.h);
}

test "the relief tool offers each style and remembers the last one" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.floor);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const click = controls.MenuInput{ .mouse_pressed = true };
    const entry = for (palette, 0..) |entry, i| {
        if (entry.armed == .relief) break PaletteLayout.init(view, .ground, false).row(i).?;
    } else unreachable;
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, entry) }, size, 0, area);
    try std.testing.expect(panel.tab == .object and std.meta.eql(e.armed, .{ .relief = .smooth }));
    for (std.enums.values(terrain.Relief)) |relief| {
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, editor_panel.reliefButton(view, relief)) }, size, 0, area);
        try std.testing.expectEqual(relief, e.armed.relief);
    }
    e.arm(.none);
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, entry) }, size, 0, area);
    try std.testing.expectEqual(terrain.Relief.rumpled, e.armed.relief);
}

test "map options edit the day cycle and weather, preserve cave overrides and undo a reset" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.setSkybox(.{ .stars = 80 });
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.floor);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const click = controls.MenuInput{ .mouse_pressed = true };
    for (palette, 0..) |entry, i| {
        if (entry.armed != .map_options) continue;
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, PaletteLayout.init(view, .ground, false).row(i).?) }, size, 0, area);
        break;
    }
    try std.testing.expect(panel.tab == .object and e.armed == .map_options and !e.dirty());
    try std.testing.expectEqual(6, gaugesFor(&e).len);
    for ([_]usize{ 1, 2, 3, 4, 5, 0 }) |row| {
        const track = gaugeTrack(view, row);
        const end = pixels(view, track.x + track.width, track.y + 6);
        _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = inside(view, track) }, size, 0, area);
        _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = end }, size, 0, area);
    }
    try std.testing.expect(e.dirty() and e.map.climate == .cave);
    const edited = e.map.options;
    try std.testing.expectEqual(map_settings.Options{ .weather = .swamp, .night_weather = .moonbeams, .cycle = .fixed, .hour = 23, .day_minutes = 60 }, edited);
    try std.testing.expectEqual(4, gaugesFor(&e).len);
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, extraButton(view, 0, gaugesFor(&e).len)) }, size, 0, area);
    try std.testing.expectEqual(map_settings.Options{}, e.map.options);
    try std.testing.expect(e.map.climate == .clear and e.map.skybox.stars == 80);
    _ = try e.undo();
    try std.testing.expectEqual(edited, e.map.options);
    try std.testing.expect(e.map.climate == .cave);
    _ = try e.undo();
    try std.testing.expect(e.map.climate == .clear and gaugesFor(&e).len == 6);
    try std.testing.expectEqual(edited, e.map.options);
    _ = try e.redo();
    try std.testing.expect(e.map.climate == .cave);
}

test "the weather page tunes strength and cycle shares, previews without edits and closes" {
    const area = try arena.testArena();
    defer area.destroy();
    const Click = struct {
        fn at(panel: *Panel, e: *editor.Editor, look: *editor_look.Look, draft: *wardrobe.Looks, view: hud.View, box: rl.Rectangle, to: f32, on: *arena.Arena) !void {
            const point = pixels(view, box.x + box.width * to, box.y + box.height / 2);
            _ = try panel.update(e, look, draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = point }, hud.View.reference, 0, on);
            _ = try panel.update(e, look, draft, .{ .menu = .{ .mouse_released = true }, .pointer = point }, hud.View.reference, 0, on);
        }
    };
    const view = ui.view(hud.View.reference);
    for ([_]bool{ false, true }) |local| {
        var e = editor.Editor.init(null);
        defer e.deinit();
        var panel = Panel{ .tab = .object };
        defer panel.deinit();
        var look = editor_look.Look{};
        var draft = wardrobe.Looks{};
        const id = if (local) try e.place(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 9, .d = 8 } }) else 0;
        if (local) e.select(id, false) else e.arm(.map_options);
        const main_rows = gaugesFor(&e).len;
        const open = editor_panel.weatherButton(view, main_rows);
        try std.testing.expect(open.y + open.height < view.h);
        try Click.at(&panel, &e, &look, &draft, view, open, 0.5, area);
        try std.testing.expect(e.weather_page);
        const first: usize = if (local) 0 else 1;
        try std.testing.expectEqual(first + 2, gaugesFor(&e).len);
        const fog: f32 = @floatFromInt(@intFromEnum(map_placement.LocalWeather.fog));
        const custom: f32 = @floatFromInt(@intFromEnum(map_placement.LocalWeather.custom));
        const days: f32 = @floatFromInt(map_placement.LocalWeather.day_count - 1);
        try Click.at(&panel, &e, &look, &draft, view, gaugeTrack(view, first), fog / days, area);
        try Click.at(&panel, &e, &look, &draft, view, gaugeTrack(view, first + 1), 0.99, area);
        try Click.at(&panel, &e, &look, &draft, view, gaugeTrack(view, first + 2), custom / (days + 1), area);
        const rows = gaugesFor(&e);
        const storm = (Gauge{ .tuning = .{ .share = .storm } }).index(rows.constSlice()).?;
        try Click.at(&panel, &e, &look, &draft, view, gaugeTrack(view, storm), 0.5, area);
        const plan = @import("weather_plan.zig").Choice;
        const day: plan = if (local) .of(e.map.get(id).?, false) else .of(&e.map.options, false);
        const night: plan = if (local) .of(e.map.get(id).?, true) else .of(&e.map.options, true);
        try std.testing.expect(day.weather == .fog and day.strength == .heavy and night.weather == .custom);
        try std.testing.expectEqual(50, night.cycle.shares.storm);
        const next = editor_panel.nextSpellButton(view, rows.len);
        try std.testing.expect(next.y + next.height < view.h);
        const serial = e.history;
        try Click.at(&panel, &e, &look, &draft, view, editor_panel.previewModeButton(view, rows.len, .night), 0.5, area);
        try std.testing.expect(e.weather_preview.mode == .night);
        e.weather_preview.advance(&e, 0);
        const seed = e.weather_preview.local.playing(.custom).seed;
        try Click.at(&panel, &e, &look, &draft, view, next, 0.5, area);
        try std.testing.expect(seed != e.weather_preview.local.playing(.custom).seed);
        try std.testing.expect(std.meta.eql(serial, e.history));
        _ = try e.undo();
        try std.testing.expectEqual(0, if (local) e.map.get(id).?.weather_cycle.shares.storm else e.map.options.weather_cycle.shares.storm);
        try Click.at(&panel, &e, &look, &draft, view, editor_panel.weatherBack(view), 0.5, area);
        try std.testing.expect(!e.weather_page);
        try std.testing.expectEqual(main_rows, gaugesFor(&e).len);
    }
}

test "the skybox tool isolates map settings and groups a color drag for undo" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.floor);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const click = controls.MenuInput{ .mouse_pressed = true };
    for (palette, 0..) |entry, i| {
        if (entry.armed != .skybox) continue;
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, PaletteLayout.init(view, .ground, false).row(i).?) }, size, 0, area);
        break;
    }
    try std.testing.expect(panel.tab == .object and e.armed == .skybox and !e.dirty());
    const open = gaugesFor(&e);
    try std.testing.expectEqual(map_settings.Skybox.Channel.stars, open.constSlice()[4].setting.sky);
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, dayNightButton(skyPreviewRow(view, open.len), true)) }, size, 0, area);
    try std.testing.expect(e.sky_preview_night and !e.preview_night and !e.dirty());
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, SkyButton.cavern.box(view, open.len)) }, size, 0, area);
    try std.testing.expect(e.map.skybox.mode == .cavern and e.dirty() and e.map.climate == .clear);
    const cave = gaugesFor(&e);
    try std.testing.expectEqual(map_settings.Skybox.Channel.stalactites, cave.constSlice()[4].setting.sky);
    const track = gaugeTrack(view, 0);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = inside(view, track) }, size, 0, area);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = pixels(view, track.x + track.width, track.y + 6) }, size, 0, area);
    const edited = e.map.skybox;
    try std.testing.expectEqual(@as(f32, 200), edited.red);
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, SkyButton.reset.box(view, cave.len)) }, size, 0, area);
    try std.testing.expectEqual(map_settings.Skybox{}, e.map.skybox);
    _ = try e.undo();
    try std.testing.expectEqual(edited, e.map.skybox);
    _ = try e.undo();
    try std.testing.expectEqual(map_settings.Skybox{ .mode = .cavern }, e.map.skybox);
    _ = try e.undo();
    try std.testing.expectEqual(map_settings.Skybox{}, e.map.skybox);
    _ = try e.redo();
    try std.testing.expectEqual(map_settings.Skybox.Mode.cavern, e.map.skybox.mode);
    try std.testing.expectEqual(wardrobe.Looks{}, draft);
}

test "each liquid brush tunes and resets its own shared look without editing terrain" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.floor);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    var brushes = std.EnumArray(liquids.Depth, std.EnumSet(terrain.WaterKind)).initFill(.{});
    for (palette, 0..) |entry, row| {
        const place = tunedLiquid(entry.armed) orelse continue;
        const kinds = brushes.getPtr(place.depth);
        try std.testing.expect(!kinds.contains(place.kind));
        kinds.insert(place.kind);
        panel.tab = .look;
        _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, PaletteLayout.init(view, .ground, false).row(row).?) }, size, 0, area);
        try std.testing.expect(panel.tab == .object and std.meta.eql(place, tunedLiquid(e.armed).?));
        const gauges = gaugesFor(&e);
        var expected = wardrobe.Looks{};
        for (liquid_controls) |control| {
            const gauge = Gauge{ .setting = .{ .liquid = .{ .place = place, .control = control } } };
            const track = gaugeTrack(view, gauge.index(gauges.constSlice()).?);
            const left = pixels(view, track.x, track.y + track.height * 0.5);
            _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = inside(view, track) }, size, 0, area);
            try std.testing.expect(panel.adjustingLiquid());
            _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = left }, size, 0, area);
            enum_fields.at(place.look(&expected.liquids), control).* = place.range(control).lo;
            try std.testing.expectEqual(expected.liquids, draft.liquids);
        }
        _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, liquidReset(view, place, gauges.len)) }, size, 0, area);
        try std.testing.expectEqual(wardrobe.Looks{}, draft);
        try std.testing.expect(!panel.adjustingLiquid() and !e.dirty() and e.gesture == null);
    }
    for (brushes.values) |kinds| try std.testing.expectEqual(std.enums.values(terrain.WaterKind).len, kinds.count());
}

test "the group rotation button orbits both props in one undo step" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const a = try e.place(.{ .kind = .bush, .x = -1, .z = 0 });
    const imported_yaw: f32 = 360 * (1 << 25);
    const b = try e.place(.{ .kind = .tree, .x = 1, .z = 0, .yaw = imported_yaw });
    e.select(a, false);
    e.select(b, true);
    var panel = Panel{};
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const box = groupStep(groupRow(view, @intFromEnum(editor.Editor.GroupEdit.rotate)), true);
    const mouse = inside(view, box);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = mouse }, size, 0, area);
    try std.testing.expect(e.map.at(a).?.z > 0 and e.map.at(b).?.z < 0);
    try std.testing.expectEqual(editor.Editor.group_turn, e.map.at(b).?.yaw);
    _ = try e.undo();
    try std.testing.expectEqual(@as(f32, 0), e.map.at(a).?.z);
    try std.testing.expectEqual(imported_yaw, e.map.at(b).?.yaw);
}

test "New seed on a tree-led selection leaves a ramp in it unseeded" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0, .seed = 1 });
    const ramp = try e.place(.{ .kind = .ramp, .x = 6, .z = 0, .shape = jitter.defaultShape(.ramp) });
    e.select(tree, true);
    e.select(ramp, true);
    var panel = Panel{};
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const b = extraButton(view, std.mem.indexOfScalar(editor.Action, extrasFor(&e), .new_seed).?, gaugesFor(&e).len);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, b) }, size, 0, area);
    try std.testing.expect(e.map.at(tree).?.seed != 1);
    try std.testing.expectEqual(@as(u64, 0), e.map.at(ramp).?.seed);
}

test "Object actions, generator help, terrain and loot fit the minimum window" {
    const view = ui.view(@import("menu.zig").min_window);
    const limit = view.h - 16;
    var tool = editor.Editor.init(null);
    defer tool.deinit();
    for (palette) |entry| {
        const place = tunedLiquid(entry.armed) orelse continue;
        tool.arm(entry.armed);
        try std.testing.expect(editor_panel.liquidHintTop(view, place, gaugesFor(&tool).len) + 40 < limit);
    }
    for (std.enums.values(Kind)) |kind| {
        const fields = editor_fields.kindFields(kind).len;
        const extras = editor.extras(&.{ .kind = kind, .x = 0, .z = 0 }).len;
        if (fields > 0) {
            const row = gaugeRow(view, fields - 1);
            try std.testing.expect(row.y + row.height < limit);
        }
        if (extras > 0 or kind == .location) {
            const row = extraButton(view, extras -| 1, fields);
            try std.testing.expect(row.y + row.height < limit);
        }
        const first = detailRow(view, 0, fields, extras);
        switch (DetailRows.of(kind)) {
            .generator => |model| {
                const count = gen.Style.rows(model).len;
                const end = generatorChoice(view, first, count, count);
                try std.testing.expect(end.height >= Size.value + 6);
                try std.testing.expect(end.y + 40 <= limit);
            },
            .destination => {
                const destination = detailRow(view, 1, fields, extras);
                try std.testing.expect(ui.withLabel(destination).y > first.y + first.height);
                try std.testing.expect(destination.y + destination.height <= limit);
            },
            .crystal_name, .item => try std.testing.expect(first.y + first.height <= limit),
            .none => {},
        }
    }
    const border = borderButton(view, borders.len - 1);
    try std.testing.expect(border.y + border.height < limit);
    const box = ItemPick.box(view);
    const loot = itemButton(box, ItemPick.note_cell);
    try std.testing.expect(loot.y + loot.height <= newButton(box, .create).y);
    try std.testing.expect(box.x >= 0 and box.y >= 0 and box.y + box.height <= view.h);
}

test "clicking a tree's generator row steps it forward from the right half and back from the left" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0, .seed = 1 });
    e.select(tree, false);
    var panel = Panel{};
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const rows = gen.Style.rows(.tree);
    const first = detailRow(view, 0, gaugesFor(&e).len, extrasFor(&e).len);
    const last = generatorChoice(view, first, rows.len, rows.len);
    try std.testing.expect(last.y + 40 <= view.h);
    const crown = std.meta.fieldIndex(gen.Override(gen.Tree), "crown").?;
    const box = generatorChoice(view, first, rows.len, crown);
    for ([_]f32{ box.x + box.width - 4, box.x + 4, box.x + 4 }, [_]?gen.Style{ .{ .tree = .{ .crown = .natural } }, null, .{ .tree = .{ .crown = .weeping } } }) |x, want| {
        _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = pixels(view, x, box.y + 10) }, size, 0, area);
        try std.testing.expectEqual(want, e.map.at(tree).?.style);
    }
}

test "every palette group tab fits the rail above the first palette row" {
    for (std.enums.values(Group)) |g| {
        const tab = groupTab(g);
        try std.testing.expect(tab.x >= rail_x and tab.x + tab.width <= rail_x + rail_w + 0.001);
        try std.testing.expect(tab.y + tab.height <= palette_top);
    }
}

test "editor tooltip uses the clamped context row and skips self-explanatory actions" {
    const size = @import("menu.zig").min_window;
    const view = ui.view(size);
    var menu = editor.Menu{ .screen = size, .at = null };
    menu.actions.appendSliceAssumeCapacity(&.{ .focus, .objects_only });
    const panel = Panel{ .prompt = .{ .menu = menu } };
    const last = menuRow(view, menu, menu.actions.len - 1);
    try std.testing.expect(last.y + last.height <= ui.commandBar(view).y);
    var hover = Hover{ .pointer = view.toView(inside(view, menuRow(view, menu, 0))) };
    panel.menuTip(view, &hover);
    try std.testing.expect(hover.message.len == 0);
    hover.pointer = view.toView(inside(view, menuRow(view, menu, 1)));
    panel.menuTip(view, &hover);
    try std.testing.expectEqualStrings(actionTip(.objects_only).?, hover.message.constSlice());
}

test "hover lists the current contents of a pickup or chest without selecting it" {
    var map = world.World{};
    defer map.deinit();
    const view = ui.view(hud.View.reference);
    var hover = Hover{ .pointer = .init(view.w / 2, view.h / 2) };
    const pickup = try map.add(.{ .kind = .cracked_fragment, .x = 0, .z = 0 });
    Panel.placementTip(view, &map, pickup, &hover);
    try std.testing.expectEqualStrings("Pickup\nCracked Fragment   1\n    Gives 20 Fragments when used", hover.message.constSlice());
    const chest = try map.add(.{ .kind = .chest, .x = 2, .z = 0, .loot = .{ .counts = .{ .arrows = 12, .cracked_fragment = 3 } } });
    Panel.placementTip(view, &map, chest, &hover);
    try std.testing.expectEqualStrings("Chest\nCracked Fragment   3\n    Gives 20 Fragments when used\nArrows   12\n    Ammunition for the bow", hover.message.constSlice());
    for (map_items.Loot.items) |item| map.get(chest).?.loot.set(item, 255);
    Panel.placementTip(view, &map, chest, &hover);
    const total = map_items.Loot.items.len;
    const room = @import("editor_tip.zig").max_rows - 2;
    const named = if (total > room) room - 1 else total;
    const more = if (named < total) std.fmt.comptimePrint("\n{d} more", .{total - named}) else "";
    try std.testing.expectEqual(named, std.mem.count(u8, hover.message.constSlice(), "   255"));
    try std.testing.expect(std.mem.endsWith(u8, hover.message.constSlice(), more));
    map.get(chest).?.loot.note = try .of("x" ** 64, "Text");
    Panel.placementTip(view, &map, chest, &hover);
    try std.testing.expect(std.mem.endsWith(u8, hover.message.constSlice(), more ++ "\nNote   " ++ "x" ** 64));
}

test "every row of the loot dialog shows that item's facts" {
    const item_facts = @import("item_facts.zig");
    const view = ui.view(hud.View.reference);
    const panel = Panel{ .prompt = .{ .item = .{ .id = null, .action = .set_contents, .loot = .default } } };
    for (map_items.Loot.items, 0..) |item, i| {
        var hover = Hover{ .pointer = view.toView(inside(view, itemButton(ItemPick.box(view), i))) };
        panel.menuTip(view, &hover);
        var rows = std.mem.splitScalar(u8, hover.message.constSlice(), '\n');
        try std.testing.expectEqualStrings(item.name(), rows.next().?);
        for (item_facts.lines(item)) |line| try std.testing.expectEqualStrings(line, rows.next().?);
        try std.testing.expect(rows.next() == null);
    }
}

test "foe tooltip shows placement overrides and species defaults without selecting" {
    const tuning = @import("foe.zig").tuning;
    var map = world.World{};
    defer map.deinit();
    const view = ui.view(hud.View.reference);
    var hover = Hover{ .pointer = .init(view.w / 2, view.h / 2) };
    const pib = try map.add(.{ .kind = .pib, .x = 0, .z = 0, .ai = .idle, .spawn_time = .night });
    Panel.placementTip(view, &map, pib, &hover);
    try std.testing.expectEqualStrings(comptime std.fmt.comptimePrint("Pib   {d} HP, {d} Fragments\nAI   Idle\nSpawn time   Night", .{ tuning(.pib).hp, tuning(.pib).fragments }), hover.message.constSlice());
    const toad = try map.add(.{ .kind = .great_twinned_toad, .x = 5, .z = 0 });
    Panel.placementTip(view, &map, toad, &hover);
    try std.testing.expectEqualStrings(comptime std.fmt.comptimePrint("Amphis, Great Twinned Toad   {d} HP, {d} Fragments\nAI   Idle neutral\nSpawn time   Any time", .{ tuning(.great_twinned_toad).hp, tuning(.great_twinned_toad).fragments }), hover.message.constSlice());
}

test "editor tooltip distinguishes placement rules and spawn schedules" {
    for (foe_entries) |entry| try std.testing.expect(entry.tip() != null);
    for (water_controls) |water| {
        const gauge = Gauge{ .setting = .{ .water = water } };
        try std.testing.expect(gauge.tip(null) != null);
    }
    for (liquid_controls) |control| {
        const gauge = Gauge{ .setting = .{ .liquid = .{ .place = .{ .kind = .lava, .depth = .deep }, .control = control } } };
        try std.testing.expect(gauge.tip(null) != null);
    }
    const spawn = Gauge{ .field = .spawn_time };
    for ([_]map_placement.Kind{ .fireflies, .dragonfly }) |kind| try std.testing.expect(!std.mem.eql(u8, spawn.tip(kind).?, spawn.tip(.pib).?));
    try std.testing.expect(Entry.nested(.grass).tip() == null);
}

test "a Look key during another control's gesture leaves that gesture open to cancel" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(tree, false);
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.tree);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    try e.beginGesture();
    const serial = e.openGesture().?;
    e.map.get(tree).?.x = 3;
    e.touchGeometry(tree, .tree);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .pattern = true, .mouse_down = true }, .pointer = v2(0, 0) }, size, 0, area);
    try std.testing.expect(e.continuesGesture(serial));
    try std.testing.expect(e.map.at(tree).?.tailoring.of(look.slot).empty());
    try e.cancelGesture();
    try std.testing.expectEqual(@as(f32, 0), e.map.at(tree).?.x);
}

test "the map's Look tab edits the selection's own look, and its defaults button opens and leaves the viewer" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(tree, false);
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.tree);
    look.selectSlot(.leaves);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const release = controls.MenuInput{ .mouse_pressed = true, .mouse_released = true };
    const red = editor_look.sliderTrack(view, .red);
    _ = try panel.update(&e, &look, &draft, .{ .menu = release, .pointer = pixels(view, red.x + red.width, red.y) }, size, 0, area);
    try std.testing.expectEqual(wardrobe.Looks{}, draft);
    const own = e.map.at(tree).?.tailoring.of(.leaves);
    try std.testing.expect(own.set.count() == 1 and own.set.contains(.red) and own.values.red == 255);
    try std.testing.expect(e.gesture == null);

    const red_end = pixels(view, red.x + red.width, red.y);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = red_end }, size, 0, area);
    try std.testing.expect(look.dragging());
    e.deselect();
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_down = true }, .pointer = red_end }, size, 0, area);
    try std.testing.expect(!look.dragging() and e.gesture == null);
    e.select(tree, false);

    const b = editor_look.defaultsButton(view);
    try std.testing.expectEqual(Request.isolate, try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, b) }, size, 0, area));
    look.isolated = true;
    const green = editor_look.sliderTrack(view, .green);
    const green_end = pixels(view, green.x + green.width, green.y);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = green_end }, size, 0, area);
    try std.testing.expectEqual(@as(u8, 255), draft.leaves.green);
    try std.testing.expect(look.dragging());
    look.setIsolated(false);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_down = true }, .pointer = green_end }, size, 0, area);
    try std.testing.expectEqual(own, e.map.at(tree).?.tailoring.of(.leaves));
    look.setIsolated(true);
    const object = clickAt(view, tabButton(view, .object)).mouse;
    _ = try panel.update(&e, &look, &draft, .{ .menu = release, .pointer = object }, size, 0, area);
    try std.testing.expect(panel.tab == .object and !look.isolated);
    try std.testing.expectEqual(tree, e.lead().?);
    panel.tab = .look;
    look.isolated = true;
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, b) }, size, 0, area);
    try std.testing.expect(!look.isolated);
    for ([_]wardrobe.Model{ .cracked_fragment, .chest, .crystal, .iron_gate, .fog_door, .cave, .ladder, .crystalline_bud }) |model| {
        look.selectModel(model);
        const pointer = inside(view, b);
        try std.testing.expectEqual(Request.isolate, try panel.update(&e, &look, &draft, .{ .menu = release, .pointer = pointer }, size, 0, area));
        look.isolated = true;
        try std.testing.expectEqual(Request.none, try panel.update(&e, &look, &draft, .{ .menu = release, .pointer = pointer }, size, 0, area));
        try std.testing.expect(!look.isolated);
    }
}

test "every palette heading stands directly above a model in its own section" {
    for (editor_panel.palette, 0..) |entry, i| {
        if (!entry.headed()) {
            try std.testing.expect(entry.indent or entry.armed == .start);
            continue;
        }
        try std.testing.expect(i + 1 < editor_panel.palette.len);
        try std.testing.expect(editor_panel.palette[i + 1].indent);
        try std.testing.expectEqual(entry.group(), editor_panel.palette[i + 1].group());
    }
}
