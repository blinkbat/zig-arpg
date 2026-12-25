const editor_script = @import("editor_script.zig");
const script_text = @import("editor_script_text.zig");
const text_edit = @import("text_edit.zig");
const script_command = @import("editor_script_command.zig");
const board = @import("editor_board.zig");
const portraits = @import("portraits.zig");
const std = @import("std");
const text_format = @import("text_format.zig");
const area_map = @import("areas.zig");
const rl = @import("raylib");
const ui = @import("editor_ui.zig");
const Hover = @import("editor_tip.zig").Hover;
const hud = @import("hud.zig");
const control = @import("controls.zig");
const script = @import("map_script.zig");
const dialogue = @import("dialog_view.zig");
const shop_view = @import("shop_view.zig");
const art = @import("hud_art.zig");
const world_map = @import("world.zig");
const World = world_map.World;
const R = rl.Rectangle.init;
const Id = script.Id;
const Size = ui.Size;

const inset = board.inset;
const row_height = board.row_height;
const gutter = board.gutter;
const remove_width = board.remove_width;
const remove_reserve = board.remove_reserve;
const move_width = board.move_width;
const row_step = board.row_step;
const cell = board.cell;
const modalRow = board.modalRow;
const Column = board.Column(script_command.Command);
pub const Layout = board.Layout;
pub const Pass = board.Pass(script_command.Command);

const Item = struct { value: u32, label: []const u8 };

const action_buttons_width = 81;
const edit_portrait_width = 120;

pub fn paint(s: *editor_script.Workspace, w: *const World, p: *Pass, portrait: ?rl.Texture2D) void {
    const l = Layout.init(p.view);
    const data = &w.script;
    const covered = s.modal() != null;
    const click = p.click;
    p.click = click and !covered;
    p.blocked = covered;
    board.frame(l, p);
    const header = l.bounds.x + inset;
    p.text(if (p.editor != null and p.editor.?.dirty) "Map Script  *" else "Map Script", R(header, l.bounds.y + 16, 240, 33), Size.title, ui.pen);
    p.button(R(l.bounds.x + l.bounds.width - inset - 114, l.bounds.y + 19, 114, row_height), "Back to map", .close, false);
    for (std.enums.values(script_command.Page), 0..) |page, i| {
        p.button(R(header + @as(f32, @floatFromInt(i)) * 122, l.bounds.y + 58, 114, row_height), page_names.get(page), .{ .page = page }, page == s.page);
    }
    p.button(R(l.left.x, l.left.y, l.left.width, row_height), switch (s.page) {
        .dialogue => "+ Conversation",
        .speakers => "+ Speaker",
        .triggers => "+ Trigger",
        .flags => "+ Flag",
    }, .add, false);
    paintList(s, data, p, l);
    p.typing = if (s.edit) |*edit| .{ .edit = edit, .at = .{ .text = edit.field } } else null;
    p.seek = if (s.picker) |pick| .{ .pick = pick } else null;
    var measure = Pass{ .view = p.view, .pointer = .zero(), .blocked = true, .measuring = true, .typing = p.typing };
    const content = measureDetails(s, w, &measure);
    if (s.reveal_added != null) {
        s.detail_scroll = @max(s.detail_scroll, content.reveal_bottom - l.right.y - l.right.height);
        s.reveal_added = null;
    }
    if (s.reveal_edit) if (measure.typing_box) |box| {
        const top = box.y - l.right.y;
        s.detail_scroll = @min(top, @max(s.detail_scroll, top + box.height - l.right.height));
    };
    s.reveal_edit = false;
    s.detail_scroll = p.scrollbar(l.right, content.y - l.right.y, s.detail_scroll, &s.detail_drag);
    p.clip(l.right);
    var details = Column.init(l.right, s.detail_scroll);
    paintDetails(s, w, p, &details, portrait);
    p.unclip();
    const bottom = board.commandRow(l);
    if (!covered) {
        const opacity = if (p.editor) |e| e.messageOpacity() else 0;
        if (s.notice) |notice| {
            p.text(notice, bottom, Size.small, ui.warn);
        } else if (opacity > 0) {
            p.text(p.editor.?.message.constSlice(), bottom, Size.body, ui.pen.fade(opacity));
        } else if (s.edit) |*edit| {
            paintTyping(edit, p, bottom);
        } else if (p.font != null) {
            var row = hud.CommandRow{ .pad = p.pad };
            row.bind(control.bindings.back, "Back");
            if (!p.pad) {
                row.add(comptime ui.keyHint(.save));
                row.add(comptime ui.keyHint(.playtest));
                if (p.editor) |e| {
                    if (e.canUndo()) row.add(comptime ui.keyHint(.undo));
                    if (e.canRedo()) row.add(comptime ui.keyHint(.redo));
                }
            }
            row.draw(bottom, ui.muted);
        }
    }
    p.click = click and covered;
    p.blocked = false;
    if (s.deletion != null and p.font != null) ui.dim(p.view);
    if (s.picker) |pick| paintPicker(s, w, p, l, pick);
    if (s.deletion != null) {
        const panel = l.modal(510, 246);
        const item = switch (s.page) {
            .dialogue => if (s.deletion == s.selected) lineLabel(data.line(s.selected).?) else lineLabel(data.line(s.deletion.?).?),
            .triggers => triggerLabel(s.selectedTrigger(data)),
            .speakers => s.selectedSpeaker().name.constSlice(),
            .flags => flagName(data, s.selected, untitled_flag),
        };
        p.panel(panel);
        p.text(switch (s.page) {
            .dialogue => if (s.deletion == s.selected) "Delete conversation?" else "Delete line?",
            .triggers => "Delete trigger?",
            .speakers => "Delete speaker?",
            .flags => "Delete flag?",
        }, modalRow(panel, 20, 42), Size.title, ui.pen);
        p.text(item, modalRow(panel, 63, 30), Size.subject, ui.chosen);
        const warning = switch (s.page) {
            .speakers => "Lines go back to their own name and portrait. You can’t undo this.",
            .triggers => "You can undo this change.",
            .dialogue => if (s.deletion == s.selected) "All lines and links will be removed. You can undo this." else "Links to this item will be cleared. You can undo this.",
            .flags => "Links to this item will be cleared. You can undo this.",
        };
        p.text(warning, modalRow(panel, 102, 28), Size.button, ui.muted);
        const row = modalRow(panel, 151, row_height);
        p.button(cell(row, 2, 0), "Cancel", .cancel_delete, true);
        p.button(cell(row, 2, 1), "Delete", .confirm_delete, false);
        if (p.font != null) hud.CommandRow.single(modalRow(panel, 194, row_height), control.bindings.back.with(p.pad, "Cancel"), ui.muted);
    }
}

const ListRow = struct { label: []const u8, command: script_command.Command, active: bool, indent: f32 = 0 };
const ListRows = std.BoundedArray(ListRow, 1 + @max(script.max_lines, script.max_triggers, script.max_flags, portraits.Library.max_speakers));
const line_indent = 18;

pub fn listRows(s: *const editor_script.Workspace, data: *const script.Script) ListRows {
    var rows = ListRows{};
    switch (s.page) {
        .dialogue => for (data.lines.items) |*line| {
            if (!line.opens()) continue;
            rows.appendAssumeCapacity(.{ .label = lineLabel(line), .command = .{ .select = line.id }, .active = s.line_id == line.id });
            if (line.id != s.selected) continue;
            for (data.lines.items) |*reply| {
                if (reply.dialog == line.id) rows.appendAssumeCapacity(.{ .label = lineLabel(reply), .command = .{ .select_line = reply.id }, .active = s.line_id == reply.id, .indent = line_indent });
            }
            rows.appendAssumeCapacity(.{ .label = "+ Line", .command = .add_line, .active = false, .indent = line_indent });
        },
        .speakers => for (s.library().speakers.constSlice()) |*speaker| {
            rows.appendAssumeCapacity(.{ .label = speaker.name.constSlice(), .command = .{ .select = speaker.id }, .active = s.selected == speaker.id });
        },
        .triggers => for (data.triggers.items) |*rule| {
            rows.appendAssumeCapacity(.{ .label = triggerLabel(rule), .command = .{ .select = rule.id }, .active = s.selected == rule.id });
        },
        .flags => for (data.flags.items) |*flag| {
            rows.appendAssumeCapacity(.{ .label = flagLabel(flag), .command = .{ .select = flag.id }, .active = s.selected == flag.id });
        },
    }
    return rows;
}

fn paintList(s: *editor_script.Workspace, data: *const script.Script, p: *Pass, l: Layout) void {
    const rows = listRows(s, data);
    if (s.reveal_row) for (rows.constSlice(), 0..) |*row, i| if (row.active) {
        const top = @as(f32, @floatFromInt(i)) * row_step;
        s.list_scroll = std.math.clamp(s.list_scroll, @max(0, top + row_step - l.sidebar.height), top);
    };
    s.reveal_row = false;
    s.list_scroll = p.scrollbar(l.sidebar, @as(f32, @floatFromInt(rows.len)) * row_step, s.list_scroll, &s.list_drag);
    p.clip(l.sidebar);
    defer p.unclip();
    var list = Column.init(l.sidebar, s.list_scroll);
    for (rows.constSlice()) |*row| {
        const box = list.row();
        const full = row.command == .add_line and data.full(.dialog_line);
        p.button(R(box.x + row.indent, box.y, box.width - row.indent, box.height), row.label, if (full) null else row.command, row.active);
    }
}

pub fn measureDetails(s: *const editor_script.Workspace, w: *const World, measure: *Pass) Column {
    var content = Column.init(Layout.init(measure.view).right, 0);
    paintDetails(s, w, measure, &content, null);
    return content;
}

const usage_text = text_format.Format("{d} of {d}", .{ usize, usize });

fn paintTyping(edit: *const script_text.Edit, p: *Pass, bottom: rl.Rectangle) void {
    if (p.font == null) return;
    const used = edit.value().len;
    const limit = edit.text.limit;
    const usage_width = 110;
    if (used * 4 >= limit * 3) {
        var buf: usage_text.Buffer = undefined;
        ui.textRight(art.data, usage_text.print(&buf, .{ used, limit }), bottom, 0, ui.middleY(bottom, Size.small), Size.small, if (edit.text.full()) ui.warn else ui.muted);
    }
    var row = hud.CommandRow{ .pad = p.pad };
    row.bind(control.bindings.back, "Cancel");
    if (!p.pad) {
        const long = edit.field.kind == .prose;
        row.action(if (long) board.ctrl_enter_hint else board.enter_hint, "Apply");
        if (long) row.action(board.enter_hint, "New line");
        row.action(comptime control.keyGlyph(.tab), "Next field");
        row.add(comptime ui.keyHint(.save));
    }
    row.draw(R(bottom.x + usage_width, bottom.y, bottom.width - 2 * usage_width, bottom.height), ui.muted);
}

fn paintDetails(s: *const editor_script.Workspace, w: *const World, p: *Pass, details: *Column, portrait: ?rl.Texture2D) void {
    const data = &w.script;
    if (s.selected == 0) {
        p.text(switch (s.page) {
            .dialogue => "Write a conversation",
            .triggers => "Connect an event to an action",
            .speakers => "Save a name with a portrait",
            .flags => "Remember what the player did",
        }, details.take(36), Size.headline, ui.pen);
        p.text(switch (s.page) {
            .dialogue => "Add a conversation to write its first line and choose a portrait.",
            .triggers => "Add a trigger to make something happen in play.",
            .speakers => "Add a speaker to use the same character on any line in any map.",
            .flags => "Add a flag to record a response and check it in a trigger.",
        }, details.row(), Size.value, ui.muted);
    } else switch (s.page) {
        .dialogue => paintLine(s, data, p, details, portrait),
        .speakers => paintSpeaker(s, p, details, portrait),
        .triggers => paintTrigger(s, w, p, details),
        .flags => {
            const flag = script.Script.find(data.flags.items, s.selected).?;
            details.title(p, "Flag");
            details.input(p, "Name", flag.name.items(), "Name this flag", .{ .text = .{ .kind = .name } });
            p.text("Use this flag in a response or a trigger action.", details.row(), Size.body, ui.muted);
            details.gap(footer_gap);
            p.button(cell(details.row(), 3, 0), "Delete flag", .delete, false);
        },
    }
}

fn paintPicture(p: *Pass, picture: rl.Rectangle, portrait: ?rl.Texture2D) void {
    if (p.font == null or !p.visible(picture)) return;
    if (portrait) |image| return dialogue.drawPortrait(image, picture, 1);
    rl.drawRectangleRec(picture, ui.soft_fill);
    p.text("None", R(picture.x + 13, picture.y + (picture.height - 24) / 2, picture.width - 24, 24), Size.caption, ui.muted);
}

fn paintSpeaker(s: *const editor_script.Workspace, p: *Pass, col: *Column, portrait: ?rl.Texture2D) void {
    const speaker = s.selectedSpeaker();
    col.title(p, "Speaker");
    col.field(p, "Name", speaker.name.constSlice(), .{ .text = .{ .kind = .name } });
    var name: portraits.NameBuffer = undefined;
    col.field(p, "Portrait", s.library().name(speaker.portrait, &name), .{ .pick = .{ .kind = .speaker_portrait } });
    const picture = col.take(speaker_picture_size + 12);
    paintPicture(p, R(picture.x, picture.y + 6, speaker_picture_size, speaker_picture_size), portrait);
    p.button(cell(col.row(), 3, 0), "Edit portrait", .edit_portrait, false);
    p.text("Every map can use this speaker. A line can still show a different portrait.", col.row(), Size.body, ui.muted);
    p.button(cell(col.row(), 3, 0), "Delete speaker", .delete, false);
}

const speaker_picture_size = 200;

fn paintLine(s: *const editor_script.Workspace, data: *const script.Script, p: *Pass, col: *Column, portrait: ?rl.Texture2D) void {
    const line = data.line(s.line_id).?;
    const root = line.opens();
    const header = col.row();
    p.text(if (root) "Opening line" else "Dialogue line", cell(header, 2, 0), Size.title, ui.pen);
    p.button(cell(header, 4, 2), "Preview", .preview, false);
    p.button(cell(header, 4, 3), "Add trigger", .link_trigger, false);
    col.input(p, if (root) "Conversation" else "Line name", line.name.items(), "Optional. Lists show the first words instead.", .{ .text = .{ .kind = .name } });
    const picture_size = 72;
    const portrait_row = col.take(picture_size + 13);
    paintPicture(p, R(portrait_row.x, portrait_row.y + 4, picture_size, picture_size), portrait);
    const picture_inset = picture_size + 14;
    const fields = R(portrait_row.x + picture_inset, portrait_row.y + 1, portrait_row.width - picture_inset, row_height);
    const caption_width = board.field_label_width - picture_inset;
    p.text("Speaker", R(fields.x, fields.y, caption_width - 6, fields.height), Size.body, ui.pen);
    const who = R(fields.x + caption_width, fields.y, fields.width - caption_width, fields.height);
    const names = R(who.x, who.y, who.width - edit_portrait_width - gutter, who.height);
    const side = R(who.x + who.width - edit_portrait_width, who.y, edit_portrait_width, who.height);
    if (s.library().speakerOf(line)) |speaker| {
        p.button(names, speaker.name.constSlice(), .{ .pick = .{ .kind = .speaker } }, false);
        p.button(side, "Edit speaker", .edit_speaker, false);
    } else {
        p.input(cell(names, 2, 0), line.speaker.items(), "No name", .{ .text = .{ .kind = .speaker } });
        p.button(cell(names, 2, 1), "Saved speakers", .{ .pick = .{ .kind = .speaker } }, false);
        p.button(side, "Save speaker", if (line.speaker.items().len == 0) null else .save_speaker, false);
    }
    const look_row = R(fields.x, fields.y + row_step, fields.width, row_height);
    p.text("Portrait", R(look_row.x, look_row.y, caption_width - 6, look_row.height), Size.body, ui.pen);
    const looks = R(look_row.x + caption_width, look_row.y, look_row.width - caption_width, look_row.height);
    const chooser_width = looks.width - edit_portrait_width - gutter;
    var portrait_name: portraits.NameBuffer = undefined;
    p.button(R(looks.x, looks.y, chooser_width, looks.height), s.library().name(s.library().cast(line).portrait, &portrait_name), .{ .pick = .{ .kind = .portrait } }, false);
    p.button(R(looks.x + chooser_width + gutter, looks.y, edit_portrait_width, looks.height), "Edit portrait", .edit_portrait, false);
    paintProse(s, line, p, col);
    if (line.canRunOut()) {
        col.field(p, continue_to, lineName(data, line.next), .{ .pick = .{ .kind = .branch } });
    }
    const choices_title = col.row();
    p.text("Responses", cell(choices_title, 2, 0), Size.subheading, ui.pen);
    p.button(cell(choices_title, 3, 2), "+ Response", if (line.choices.full()) null else .add_choice, false);
    for (line.choices.items(), 0..) |*choice, i| {
        const row = col.row();
        const fields_width = row.width - remove_reserve;
        p.input(R(row.x, row.y, fields_width, row.height), choice.text.items(), "Write response", .{ .text = .{ .kind = .choice, .index = i } });
        removeButton(p, row, .{ .remove_choice = i });
        const links = col.row();
        const target_text = text_format.Format("Go to  /  {s}", .{script.Label.max});
        const flag_text = text_format.Format("Set flag  /  {s}", .{script.Label.max});
        var target: target_text.Buffer = undefined;
        var flag: flag_text.Buffer = undefined;
        const target_label = target_text.print(&target, .{lineName(data, choice.next)});
        const flag_label = flag_text.print(&flag, .{flagName(data, choice.set_flag, "None")});
        p.button(cell(links, 3, 0), target_label, .{ .pick = .{ .kind = .choice_branch, .index = i } }, false);
        p.button(cell(links, 3, 1), flag_label, .{ .pick = .{ .kind = .choice_flag, .index = i } }, false);
        p.button(cell(links, 3, 2), "+ Condition", if (choice.conditions.full()) null else .{ .add_choice_condition = i }, false);
        for (choice.conditions.items(), 0..) |condition, part| conditionRow(
            p,
            col,
            data,
            condition,
            .{ .kind = .choice_condition_kind, .index = i, .part = part },
            .{ .kind = .choice_condition_target, .index = i, .part = part },
            .{ .remove_choice_condition = .{ .choice = i, .condition = part } },
        );
        if (s.reveals(.{ .choice_condition = i })) col.reveal_bottom = col.y;
        col.gap(7);
    }
    if (s.reveals(.choice)) col.reveal_bottom = col.y;
    if (line.choices.items().len == 0) p.text("Add responses to let the player choose a path.", col.row(), Size.small, ui.muted);
    col.gap(footer_gap);
    p.button(cell(col.row(), 3, 0), if (root) "Delete conversation" else "Delete line", if (root) .delete else .delete_line, false);
}

fn paintProse(s: *const editor_script.Workspace, line: *const script.Line, p: *Pass, col: *Column) void {
    const shown = if (s.edit) |*edit| (if (edit.field.kind == .prose) edit.value() else line.text.items()) else line.text.items();
    const width = text_edit.inner(board.labeled(R(col.bounds.x, 0, col.width(), row_height)).field).width;
    const rows = std.math.clamp(text_edit.proseRows(shown, Size.button, width), min_prose_rows, max_prose_rows);
    const sides = board.labeled(col.take(text_edit.rowsHeight(Size.button, rows)));
    p.text("Text", sides.label, Size.button, ui.pen);
    p.prose(sides.field, line.text.items(), "Write what they say", .{ .text = .{ .kind = .prose } });
}

const footer_gap = 14;
const min_prose_rows = 3;
const max_prose_rows = 8;

fn conditionRow(p: *Pass, col: *Column, data: *const script.Script, condition: script.Condition, kind: script_command.Pick, target: script_command.Pick, remove: script_command.Command) void {
    const row = col.row();
    const fields = R(row.x, row.y, row.width - remove_reserve, row.height);
    p.button(cell(fields, 2, 0), condition_names.get(condition.kind), .{ .pick = kind }, false);
    p.button(cell(fields, 2, 1), targetName(data, condition.kind.targetKind(), condition.target), .{ .pick = target }, false);
    removeButton(p, row, remove);
}

fn paintTrigger(s: *const editor_script.Workspace, w: *const World, p: *Pass, col: *Column) void {
    const data = &w.script;
    const rule = s.selectedTrigger(data);
    col.title(p, "Trigger");
    col.input(p, "Name", rule.name.items(), "Name this trigger", .{ .text = .{ .kind = .name } });
    const event_row = col.fieldRow(p, "When", event_names.get(rule.event), .{ .pick = .{ .kind = .event } });
    p.help(event_row, script_command.eventTip(rule.event));
    if (rule.event.usesLocation()) {
        col.field(p, "Location", named(rule.location.items(), "Choose a named location"), .{ .pick = .{ .kind = .location } });
        if (w.eventLocationId(rule) == null) p.text(
            if (rule.location.items().len == 0) "Name a location in the map editor, then choose it here." else "Location missing. Choose another location.",
            col.row(),
            Size.small,
            ui.warn,
        );
    }
    if (rule.event == .line_shown) {
        col.field(p, "Line", targetName(data, .line, rule.line orelse 0), .{ .pick = .{ .kind = .event_line } });
        if (rule.line == null) p.text("Choose the line that fires this trigger.", col.row(), Size.small, ui.warn);
    }
    if (rule.event.hasLocationBoundary()) {
        const edge_label = if (rule.event == .enter_location) "From edge" else "Through edge";
        col.field(p, edge_label, if (rule.edge) |edge| edge_names.get(edge) else any_edge, .{ .pick = .{ .kind = .edge } });
        var time: settle_text.Buffer = undefined;
        col.field(p, "Settle time", settleLabel(&time, rule.settle_ms orelse 0), .{ .pick = .{ .kind = .settle_time } });
    }
    const options = col.row();
    p.toggle(cell(options, 3, 0), "Enabled", .enable, rule.enabled);
    if (rule.event.oneShot()) {
        p.text("Runs once", cell(options, 3, 1), Size.body, ui.muted);
    } else p.toggle(cell(options, 3, 1), "Repeat", .repeat, rule.repeat);
    p.toggle(cell(options, 3, 2), "Hold hero", .hold_for_boulders, rule.hold_for_boulders);
    const priority = board.labeled(col.row());
    p.help(priority.label, (script_command.Command{ .priority = 1 }).tip());
    p.text("Priority", priority.label, Size.button, ui.pen);
    const priority_text = text_format.Format("{d}", .{@FieldType(script.Trigger, "priority")});
    var rank: priority_text.Buffer = undefined;
    const step_width = 38;
    const rank_width = 52;
    const lower = R(priority.field.x, priority.field.y, step_width, row_height);
    p.button(lower, "−", .{ .priority = -1 }, false);
    p.centered(priority_text.print(&rank, .{rule.priority}), R(lower.x + step_width, lower.y, rank_width, row_height), Size.button, ui.pen);
    p.button(R(lower.x + step_width + rank_width, lower.y, step_width, row_height), "+", .{ .priority = 1 }, false);
    col.section(p, "All conditions", "+ Condition", if (rule.conditions.full()) null else .add_condition);
    for (rule.conditions.items(), 0..) |condition, i| conditionRow(
        p,
        col,
        data,
        condition,
        .{ .kind = .condition_kind, .index = i },
        .{ .kind = .condition_target, .index = i },
        .{ .remove_condition = i },
    );
    if (s.reveals(.condition)) col.reveal_bottom = col.y;
    if (rule.conditions.items().len == 0 and rule.event == .conditions_match) p.text("Add a condition for this event to fire.", col.row(), Size.small, ui.warn);
    col.section(p, "Then do", "+ Action", if (rule.actions.full()) null else .add_action);
    for (rule.actions.items(), 0..) |action, i| {
        const row = col.row();
        const fields = R(row.x, row.y, row.width - (action_buttons_width + gutter), row.height);
        p.button(cell(fields, 2, 0), action_names.get(action.kind), .{ .pick = .{ .kind = .action_kind, .index = i } }, false);
        p.help(cell(fields, 2, 0), script_command.actionTip(action.kind));
        var seconds: seconds_text.Buffer = undefined;
        const parameter: ?struct { label: []const u8, command: script_command.Command } = switch (action.kind.parameter()) {
            .delay => .{
                .label = secondsLabel(&seconds, action.seconds),
                .command = .{ .pick = .{ .kind = .delay, .index = i } },
            },
            .line, .flag => .{
                .label = targetName(data, action.kind.targetKind(), action.target),
                .command = .{ .pick = .{ .kind = .action_target, .index = i } },
            },
            .shop => .{
                .label = if (action.shop) |shop| shop_view.title(shop) else "Choose a shop",
                .command = .{ .pick = .{ .kind = .action_shop, .index = i } },
            },
            .boulder_location => .{
                .label = if (w.namedLocation(action.boulderLocation(rule))) |loc| loc.location_name.constSlice() else "Choose a location",
                .command = .{ .pick = .{ .kind = .action_location, .index = i } },
            },
            .title => title: {
                p.input(cell(fields, 2, 1), action.text.items(), "Enter title", .{ .text = .{ .kind = .title, .index = i } });
                break :title null;
            },
            .none => null,
        };
        if (parameter) |field| p.button(cell(fields, 2, 1), field.label, field.command, false);
        p.button(R(row.x + row.width - action_buttons_width, row.y, move_width, row.height), "↑", if (i == 0) null else .{ .move_action = i }, false);
        removeButton(p, row, .{ .remove_action = i });
    }
    if (s.reveals(.action)) col.reveal_bottom = col.y;
    if (rule.actions.items().len == 0) p.text("Add an action to make this trigger do something.", col.row(), Size.small, ui.muted);
    col.gap(footer_gap);
    p.button(cell(col.row(), 3, 0), "Delete trigger", .delete, false);
}

pub fn paintPicker(s: *editor_script.Workspace, w: *const World, p: *Pass, l: Layout, pick: script_command.Pick) void {
    const data = &w.script;
    var options = ChoiceList{};
    const delays = [_]Seconds{ 0, 1, 2, 3, 4, 5, 6, 8, 10, 15, 20, 30 };
    var seconds: [delays.len + 1]seconds_text.Buffer = undefined;
    const settle_times = [_]u16{ 0, 250, 500, 750, 1000, 1500, 2000 };
    var settle_labels: [settle_times.len + 1]settle_text.Buffer = undefined;
    var line_names: LineNames = undefined;
    const portrait_refs = s.library().refs();
    var portrait_names: [portraits.Library.max_refs]portraits.NameBuffer = undefined;
    const current = s.currentValue(w, pick);
    switch (pick.kind) {
        .branch, .choice_branch => {
            options.add(0, end_conversation);
            for (data.lines.items) |*line| {
                if (line.root() == s.selected) options.add(line.id, lineLabel(line));
            }
        },
        .speaker => {
            options.add(0, "A name for this line only");
            for (s.library().speakers.constSlice()) |*speaker| options.add(speaker.id, speaker.name.constSlice());
        },
        .portrait, .speaker_portrait => {
            if (pick.kind == .portrait and s.library().speakerOf(data.line(s.line_id).?) != null) options.add(script_command.speaker_portrait, "Speaker’s portrait");
            options.add(portraits.Library.code(.{ .figure = .none }), portraits.figureName(.none));
            for (portrait_refs.constSlice(), portrait_names[0..portrait_refs.len]) |ref, *buffer| options.add(portraits.Library.code(ref), s.library().name(ref, buffer));
        },
        .event => options.addEnum(script.Event, event_names),
        .edge => {
            options.add(script_command.no_edge, any_edge);
            options.addEnum(script.LocationEdge, edge_names);
        },
        .settle_time => options.addTimes(settle_times, current.?, &settle_labels, settleLabel),
        .condition_kind => options.addEnum(script.ConditionKind, condition_names),
        .action_kind => options.addEnum(script.ActionKind, action_names),
        .choice_condition_kind => options.addEnum(script.ConditionKind, condition_names),
        .choice_condition_target => options.addTargets(data, data.line(s.line_id).?.choices.items()[pick.index].conditions.items()[pick.part].kind.targetKind(), &line_names),
        .event_line => options.addTargets(data, .line, &line_names),
        .action_shop => for (std.enums.values(script.Shop)) |shop| options.add(@intFromEnum(shop), shop_view.title(shop)),
        .choice_flag => {
            options.add(0, "No flag");
            options.flags(data);
        },
        .condition_target => options.addTargets(data, s.selectedTrigger(data).conditions.items()[pick.index].kind.targetKind(), &line_names),
        .action_target => options.addTargets(data, s.selectedTrigger(data).actions.items()[pick.index].kind.targetKind(), &line_names),
        .location, .action_location => {
            const rule = s.selectedTrigger(data);
            if (pick.kind == .action_location and w.namedLocation(rule.locationName()) != null) {
                options.add(script_command.trigger_location, "Use trigger location");
            }
            if (pick.kind == .location) {
                if (rule.event.locationKind() == .named) for (w.areas.faces.items, 0..) |*face, i| {
                    options.add(area_map.id(i), face.title.constSlice());
                };
            }
            for (w.placements.items) |*placement| {
                if (placement.kind == .location and placement.location_name.len > 0) options.add(placement.id, placement.location_name.constSlice());
            }
        },
        .delay => options.addTimes(delays, current.?, &seconds, secondsLabel),
    }
    const query = if (pick.searchable()) s.query.value() else "";
    var flag_label: new_flag_text.Buffer = undefined;
    const create: ?struct { label: []const u8, command: ?script_command.Command } = if (pick.kind == .branch or pick.kind == .choice_branch)
        .{ .label = "+ New line and link", .command = if (data.full(.dialog_line)) null else .new_branch }
    else if (picksFlag(s, data, pick)) .{
        .label = if (query.len == 0) "Type a name to add a flag" else new_flag_text.print(&flag_label, .{query}),
        .command = if (query.len == 0 or data.full(.script_flag) or options.holds(query)) null else .new_flag,
    } else null;
    const panel, const rows = dropdown(l, p.anchor, options.items.len, @as(usize, @intFromBool(pick.searchable())) + @intFromBool(create != null));
    p.panel(panel);
    if (p.hit(panel)) p.captured = true;
    var first = R(panel.x + drop_pad, panel.y + drop_pad, panel.width - 2 * drop_pad, row_height);
    if (pick.searchable()) {
        const search = board.labeled(first);
        p.text("Filter", search.label, Size.body, ui.muted);
        board.paintInput(&s.query, p, R(first.x + 56, first.y, first.width - 56, first.height), Size.body);
        first.y += row_step;
    }
    if (create) |new| {
        p.button(first, new.label, new.command, false);
        first.y += row_step;
    }
    const footer = R(first.x, panel.y + panel.height - drop_footer, first.width, drop_footer - 4);
    const last = ui.stack(first, drop_step, rows - 1);
    const matches = options.filter(query);
    const names_flag = matches.len == 0 and create != null and create.?.command != null and create.?.command.? == .new_flag;
    if (p.font != null) {
        const action: ?[:0]const u8 = if (matches.len > 0) "Choose" else if (names_flag) "Create" else null;
        ui.listCommands(p.pad, action).draw(R(footer.x, footer.y, footer.width - 60, footer.height), ui.muted);
    }
    if (matches.len == 0) {
        p.text(if (options.items.len != 0)
            (if (names_flag) "No match. Create it, or try a shorter filter." else "No matches. Try a shorter filter.")
        else if (pick.kind == .location or pick.kind == .action_location)
            "Name a location in the map editor first."
        else if (create != null)
            "No flags yet."
        else
            "Create an item in its Script tab first.", first, Size.body, ui.muted);
        if (p.nav) |nav| if (nav.menu.confirm and !p.click and names_flag) {
            p.command = .new_flag;
        };
        return;
    }
    if (s.pick_focus == null) {
        s.pick_focus = .{};
        for (matches, 0..) |item, i| if (item.value == current) {
            s.pick_focus.?.reveal(i, rows);
            break;
        };
    }
    const focus = &s.pick_focus.?;
    focus.reveal(@min(focus.index, matches.len - 1), rows);
    focus.first = focus.firstShown(matches.len, rows);
    if (p.nav) |nav| {
        _ = focus.navigate(nav, matches.len, rows);
        if (focus.updateBar(p.pointer, nav.menu, first, last, matches.len, rows)) return;
        if (!p.click and nav.menu.confirm) p.command = .{ .value = matches[focus.index].value };
    }
    const count = @min(matches.len - focus.first, rows);
    for (matches[focus.first..][0..count], 0..) |item, i| {
        var row = ui.stack(first, drop_step, i);
        if (matches.len > rows) row.width -= 12;
        const focused = focus.first + i == focus.index;
        if (p.click and p.hit(row)) p.command = .{ .value = item.value };
        if (p.font == null) continue;
        p.help(row, switch (pick.kind) {
            .event => script_command.eventTip(@enumFromInt(item.value)),
            .action_kind => script_command.actionTip(@enumFromInt(item.value)),
            else => null,
        });
        const colors = ui.rowColors(focused);
        rl.drawRectangleRec(row, colors.fill);
        if (p.hit(row)) rl.drawRectangleLinesEx(row, 2, if (focused) ui.forest else ui.chosen);
        if (item.value == current) ui.currentMark(row, 4, 6, focused);
        p.text(item.label, R(row.x + 14, row.y, row.width - 24, row.height), Size.button, colors.ink);
    }
    if (p.font != null) {
        focus.drawBar(first, last, matches.len, rows);
        var buf: ui.ListCount.Buffer = undefined;
        const total = ui.listCount(&buf, focus.*, matches.len);
        ui.textRight(art.data, total, footer, 0, ui.middleY(footer, Size.small), Size.small, ui.moss_ink);
    }
}

const drop_pad = 10;
const drop_gap = 4;
const drop_step = row_height + 2;
const drop_footer = 32;
const max_drop_rows = 10;
const min_drop_width = 400;
const max_drop_width = 600;
const new_flag_text = text_format.Format("+ New flag  “{s}”", .{script.Label.max});

// Opens under the field that asked, or above it when there is more room.
pub fn dropdown(l: Layout, anchor: ?rl.Rectangle, options: usize, extra_rows: usize) struct { rl.Rectangle, usize } {
    const from = anchor orelse R(l.right.x, l.right.y, min_drop_width, row_height);
    const chrome = 2 * drop_pad + drop_footer + @as(f32, @floatFromInt(extra_rows)) * row_step;
    const wanted = std.math.clamp(options, 1, max_drop_rows);
    const top = l.bounds.y + drop_pad;
    const bottom = l.bounds.y + l.bounds.height - drop_pad;
    const below = bottom - (from.y + from.height + drop_gap);
    const above = from.y - drop_gap - top;
    const down = below >= above or chrome + drop_step * @as(f32, @floatFromInt(wanted)) <= below;
    const fits: usize = @intFromFloat(@max(1, @floor(((if (down) below else above) - chrome) / drop_step)));
    const rows = @min(wanted, fits);
    const height = chrome + drop_step * @as(f32, @floatFromInt(rows));
    const width = std.math.clamp(from.width, min_drop_width, max_drop_width);
    const right = l.bounds.x + l.bounds.width - inset - width;
    return .{ R(@min(from.x, right), if (down) from.y + from.height + drop_gap else from.y - drop_gap - height, width, height), rows };
}

fn picksFlag(s: *const editor_script.Workspace, data: *const script.Script, pick: script_command.Pick) bool {
    return switch (pick.kind) {
        .choice_flag => true,
        .choice_condition_target => data.line(s.line_id).?.choices.items()[pick.index].conditions.items()[pick.part].kind.targetKind() == .flag,
        .condition_target => s.selectedTrigger(data).conditions.items()[pick.index].kind.targetKind() == .flag,
        .action_target => s.selectedTrigger(data).actions.items()[pick.index].kind.targetKind() == .flag,
        else => false,
    };
}

const page_names = std.EnumArray(script_command.Page, []const u8).init(.{
    .dialogue = "Dialogue",
    .speakers = "Speakers",
    .triggers = "Triggers",
    .flags = "Flags",
});
const event_names = std.EnumArray(script.Event, []const u8).init(.{
    .new_game = "New game starts",
    .first_movement = "First movement in a new game",
    .map_start = "Map starts",
    .enter_location = "Enter a location",
    .interact = "Interact at a location",
    .conditions_match = "Conditions become true",
    .boulders_landed = "Linked boulders settle",
    .chest_opened = "Open a chest at a location",
    .exit_location = "Exit a location",
    .line_shown = "Dialogue line appears",
});

const any_edge = "Any edge";
const edge_names = std.EnumArray(script.LocationEdge, []const u8).init(.{
    .north = "North",
    .east = "East",
    .south = "South",
    .west = "West",
});
const condition_names = std.EnumArray(script.ConditionKind, []const u8).init(.{
    .flag_on = "Flag is set",
    .flag_off = "Flag is clear",
    .finished_dialog = "Conversation finished",
});
const action_names = std.EnumArray(script.ActionKind, []const u8).init(.{
    .open_dialog = "Open dialogue",
    .set_flag = "Set flag",
    .clear_flag = "Clear flag",
    .wait = "Wait",
    .clear_equipment = "Clear equipment",
    .collapse_boulders = "Collapse linked boulders",
    .face_boulders = "Turn toward boulders",
    .collect_chest_item = "Collect chest contents",
    .wake_hero = "Wake hero",
    .show_title = "Show title",
    .open_shop = "Open shop",
});

const continue_to = "Continue to";
const end_conversation = "End conversation";
const untitled_flag = "Untitled flag";

fn named(value: []const u8, fallback: []const u8) []const u8 {
    return if (value.len == 0) fallback else value;
}

// A line without a name goes by its first words.
fn lineLabel(line: *const script.Line) []const u8 {
    if (line.name.items().len > 0) return line.name.items();
    var paragraphs = std.mem.tokenizeScalar(u8, line.text.items(), '\n');
    const opening = text_format.clip(paragraphs.next() orelse "", script.Label.max);
    return named(opening, if (line.opens()) "Untitled conversation" else "Untitled line");
}

fn flagLabel(flag: *const script.Flag) []const u8 {
    return named(flag.name.items(), untitled_flag);
}

fn triggerLabel(rule: *const script.Trigger) []const u8 {
    return named(rule.name.items(), event_names.get(rule.event));
}

fn lineName(data: *const script.Script, id: Id) []const u8 {
    const line = data.line(id) orelse return end_conversation;
    return lineLabel(line);
}

fn dialogName(data: *const script.Script, id: Id) []const u8 {
    const line = data.line(id) orelse return "Choose conversation";
    return lineLabel(line);
}

fn flagName(data: *const script.Script, id: Id, fallback: []const u8) []const u8 {
    const at = script.Script.index(data.flags.items, id) orelse return fallback;
    return flagLabel(&data.flags.items[at]);
}

fn targetName(data: *const script.Script, kind: script.TargetKind, id: Id) []const u8 {
    return switch (kind) {
        .dialog => dialogName(data, id),
        .line => if (data.line(id)) |line| lineLabel(line) else "Choose line",
        .flag => flagName(data, id, "Choose flag"),
        .none => "",
    };
}

const line_path = text_format.Format("{s}  /  {s}", .{ script.Label.max, script.Label.max });
const LineNames = [script.max_lines]line_path.Buffer;

const ChoiceList = struct {
    const capacity = 2 + @max(script.max_lines, script.max_flags, portraits.Library.max_refs, @import("arena.zig").PlacementCap.locations.limit() + area_map.max_areas);
    items: std.BoundedArray(Item, capacity) = .{},

    fn add(list: *ChoiceList, value: u32, label: []const u8) void {
        list.items.appendAssumeCapacity(.{ .value = value, .label = label });
    }

    fn addTimes(list: *ChoiceList, presets: anytype, current: u32, labels: anytype, comptime format: anytype) void {
        var pending = true;
        for (presets, 0..) |value, i| {
            if (pending and current <= value) {
                if (current < value) list.add(current, format(&labels[presets.len], @intCast(current)));
                pending = false;
            }
            list.add(value, format(&labels[i], value));
        }
        if (pending) list.add(current, format(&labels[presets.len], @intCast(current)));
    }

    fn holds(list: *const ChoiceList, label: []const u8) bool {
        for (list.items.constSlice()) |item| if (std.ascii.eqlIgnoreCase(item.label, label)) return true;
        return false;
    }

    fn filter(list: *ChoiceList, query: []const u8) []const Item {
        if (query.len == 0) return list.items.constSlice();
        var count: usize = 0;
        for (list.items.constSlice()) |item| {
            if (std.ascii.indexOfIgnoreCase(item.label, query) == null) continue;
            list.items.buffer[count] = item;
            count += 1;
        }
        return list.items.constSlice()[0..count];
    }

    fn addEnum(list: *ChoiceList, comptime E: type, names: std.EnumArray(E, []const u8)) void {
        for (std.enums.values(E)) |value| list.add(@intFromEnum(value), names.get(value));
    }

    fn addTargets(list: *ChoiceList, data: *const script.Script, kind: script.TargetKind, names: *LineNames) void {
        switch (kind) {
            .dialog => list.dialogs(data),
            .line => for (data.lines.items, 0..) |*line, i| {
                list.add(line.id, if (line.opens()) lineLabel(line) else line_path.print(&names[i], .{ dialogName(data, line.dialog), lineLabel(line) }));
            },
            .flag => list.flags(data),
            .none => {},
        }
    }

    fn dialogs(list: *ChoiceList, data: *const script.Script) void {
        for (data.lines.items) |*line| if (line.opens()) list.add(line.id, lineLabel(line));
    }

    fn flags(list: *ChoiceList, data: *const script.Script) void {
        for (data.flags.items) |*flag| list.add(flag.id, flagLabel(flag));
    }
};

fn removeButton(p: *Pass, row: rl.Rectangle, command: script_command.Command) void {
    p.button(R(row.x + row.width - remove_width, row.y, remove_width, row.height), "×", command, false);
}

test "editor tooltip on a Script control respects clipping, modals and disabled commands" {
    var h = Hover{ .pointer = .init(24, 18) };
    var pass = Pass{ .pointer = h.pointer.?, .view = hud.View.fromPixels(hud.View.reference), .tips = &h };
    const row = R(10, 10, 150, 32);
    pass.clip(R(10, 24, 300, 100));
    pass.button(row, "Preview", .preview, true);
    try std.testing.expect(h.message.len == 0);
    pass.unclip();
    pass.blocked = true;
    pass.toggle(row, "Hold hero", .hold_for_boulders, false);
    try std.testing.expect(h.message.len == 0);
    pass.blocked = false;
    pass.button(row, "Preview", null, false);
    try std.testing.expect(h.message.len == 0);
    pass.button(row, "Preview", .preview, true);
    try std.testing.expectEqualStrings(script_command.Command.tip(.preview).?, h.message.constSlice());
    try std.testing.expect(pass.command == null);
}

const Seconds = @FieldType(script.Action, "seconds");
const seconds_text = text_format.Format("{d} seconds", .{Seconds});
const settle_text = text_format.Format("{d} ms", .{u16});

fn secondsLabel(buffer: *seconds_text.Buffer, seconds: Seconds) []const u8 {
    return seconds_text.print(buffer, .{seconds});
}

fn settleLabel(buffer: *settle_text.Buffer, ms: u16) []const u8 {
    return if (ms == 0) "Immediate" else settle_text.print(buffer, .{ms});
}
