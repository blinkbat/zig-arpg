const prompts = @import("prompt_text.zig");
const Icon = prompts.Icon;
const std = @import("std");
const rl = @import("raylib");
const ui = @import("editor_ui.zig");
const hud = @import("hud.zig");
const control = @import("controls.zig");
const editor_input = @import("editor_input.zig");
const script = @import("script.zig");
const dialogue = @import("dialog_view.zig");
const art = @import("hud_art.zig");
const Editor = @import("editor.zig").Editor;
const world_map = @import("world.zig");
const World = world_map.World;
const Viewer = @import("hero_view.zig").Viewer;
const Looks = @import("wardrobe.zig").Looks;
const R = rl.Rectangle.init;
const Id = script.Id;

const Page = enum { dialogue, triggers, flags };
const TextKind = enum { name, speaker, prose, choice, title, background_top, background_bottom };
const Field = struct { kind: TextKind, index: usize = 0 };
const PortraitLight = enum {
    key_angle,
    key,
    fill,
    rim,

    fn label(light: PortraitLight) []const u8 {
        return switch (light) {
            .key_angle => "Key direction",
            .key => "Key strength",
            .fill => "Fill strength",
            .rim => "Rim strength",
        };
    }

    fn limits(light: PortraitLight) struct { low: i16, high: i16, step: i16 } {
        return if (light == .key_angle)
            .{ .low = script.PortraitStyle.min_key_angle, .high = script.PortraitStyle.max_key_angle, .step = 15 }
        else
            .{ .low = 0, .high = script.PortraitStyle.max_intensity, .step = 5 };
    }
};
const PickKind = enum { line, portrait, branch, choice_branch, choice_flag, event, location, edge, settle_time, action_location, condition_kind, condition_target, action_kind, action_target, delay };
const Pick = struct {
    kind: PickKind,
    index: usize = 0,

    fn searchable(pick: Pick) bool {
        return switch (pick.kind) {
            .line, .portrait, .branch, .choice_branch, .choice_flag, .location, .action_location, .condition_target, .action_target => true,
            .event, .edge, .settle_time, .condition_kind, .action_kind, .delay => false,
        };
    }
};
const Item = struct { value: u32, label: []const u8 };
const Command = union(enum) {
    close,
    page: Page,
    select: Id,
    add,
    add_line,
    new_branch,
    add_choice,
    add_condition,
    add_action,
    remove_choice: usize,
    remove_condition: usize,
    remove_action: usize,
    move_action: usize,
    priority: i8,
    enable,
    repeat,
    hold_for_boulders,
    delete,
    delete_line,
    confirm_delete,
    cancel_delete,
    preview,
    link_trigger,
    text: Field,
    pick: Pick,
    value: u32,
    dismiss,
    apply_text,
    portrait_settings,
    portrait_light: struct { field: PortraitLight, direction: i16 },
    reset_portrait,
};

pub const Request = enum { none, save, playtest };

const frame_margin = 26;
const inset = 22;
const row_height = 34;
const gutter = 8;
const row_gap = 6;
const row_step = row_height + row_gap;
const muted_ink = ui.muted_ink;
const error_ink = ui.error_ink;
const remove_width = 38;
const remove_reserve = remove_width + gutter;
const move_width = 36;
const action_buttons_width = 81;

const Layout = struct {
    bounds: rl.Rectangle,
    left: rl.Rectangle,
    right: rl.Rectangle,
    sidebar: rl.Rectangle,

    fn init(view: hud.View) Layout {
        const width = @min(1280, view.w - frame_margin * 2);
        const panel = R((view.w - width) / 2, frame_margin, width, view.h - frame_margin * 2);
        const left = R(panel.x + inset, panel.y + 112, @min(250, panel.width * 0.27), panel.height - 170);
        return .{
            .bounds = panel,
            .left = left,
            .right = R(left.x + left.width + 26, left.y, panel.x + panel.width - inset - (left.x + left.width + 26), left.height),
            .sidebar = R(left.x, left.y + 46, left.width, left.height - 46),
        };
    }

    fn modal(l: Layout, width: f32, height: f32) rl.Rectangle {
        return R(l.bounds.x + (l.bounds.width - width) / 2, l.bounds.y + (l.bounds.height - height) / 2, width, height);
    }
};

pub const Workspace = struct {
    open: bool = false,
    page: Page = .dialogue,
    selected: Id = 0,
    line_id: Id = 0,
    from_location: ?u32 = null,
    list_scroll: f32 = 0,
    detail_scroll: f32 = 0,
    pick_scroll: f32 = 0,
    query: Edit = .{ .field = .{ .kind = .name }, .cursor = 0 },
    picker: ?Pick = null,
    edit: ?Edit = null,
    deletion: ?Id = null,
    preview: ?script.Runtime = null,
    portrait_settings: bool = false,
    notice: ?[:0]const u8 = null,

    pub fn show(s: *Workspace, e: *const Editor) void {
        s.* = .{ .open = true };
        if (e.lead()) |id| if (e.map.at(id)) |p| {
            if (p.kind == .location) s.from_location = id;
        };
        s.normalize(&e.map.script);
    }

    fn locationName(w: *const World, id: ?u32) script.LocationName {
        const value = id orelse return .{};
        if (w.areas.indexOf(value)) |i| return script.LocationName.fromSlice(w.areas.faces.items[i].title.constSlice()) catch unreachable;
        const placement = w.at(value) orelse return .{};
        return if (placement.kind == .location) script.LocationName.fromSlice(placement.location_name.constSlice()) catch unreachable else .{};
    }

    fn normalize(s: *Workspace, data: *const script.Script) void {
        switch (s.page) {
            .dialogue => {
                if (!data.isDialog(s.selected)) {
                    s.selected = 0;
                    for (data.lines.items) |*line| if (line.dialog == 0) {
                        s.selected = line.id;
                        break;
                    };
                }
                if (data.line(s.line_id) == null or data.line(s.line_id).?.root() != s.selected) s.line_id = s.selected;
            },
            .triggers => if (script.Script.index(data.triggers.items, s.selected) == null) {
                s.selected = if (data.triggers.items.len > 0) data.triggers.items[0].id else 0;
            },
            .flags => if (script.Script.index(data.flags.items, s.selected) == null) {
                s.selected = if (data.flags.items.len > 0) data.flags.items[0].id else 0;
            },
        }
    }

    pub fn update(s: *Workspace, e: *Editor, looks: *Looks, frame: control.Frame, size: rl.Vector2, dt: f32) !Request {
        const w = &e.map;
        if (s.preview) |*rt| {
            if (frame.menu.backRequested()) rt.active = false;
            dialogue.update(rt, &w.script, frame, size, dt, true);
            if (!rt.active and rt.fade == 0) s.preview = null;
            return .none;
        }
        if (s.edit) |*edit| {
            if (frame.menu.pause or (frame.menu.back and !rl.isKeyPressed(.backspace))) {
                s.edit = null;
                return .none;
            }
            if (edit.update(control.ctrlDown())) {
                if (edit.valid()) s.applyNoticed(e, .apply_text);
                return .none;
            }
        } else if (frame.menu.pause or (frame.menu.back and !(s.picker != null and rl.isKeyPressed(.backspace)))) {
            if (s.picker != null) s.picker = null else if (s.deletion != null) s.deletion = null else s.open = false;
            return .none;
        } else if (s.picker == null and s.deletion == null) {
            const keys = editor_input.Input.sampleKeys(control.ctrlDown(), control.shiftDown());
            if (keys.contains(.save)) return .save;
            if (keys.contains(.playtest)) return .playtest;
            const redo = keys.contains(.redo);
            const undo = keys.contains(.undo) and !redo;
            if (undo or redo) {
                if (try e.stepHistory(undo, redo)) |after| looks.* = after;
                s.normalize(&w.script);
                s.notice = null;
            }
        }
        const view = hud.View.fromPixels(size);
        const l = Layout.init(view);
        const pointer = view.toView(frame.pointer);
        const wheel = frame.wheel;
        var choose_match = false;
        if (s.picker) |pick| {
            if (pick.searchable()) {
                const before = s.query.bytes.len;
                choose_match = s.query.update(control.ctrlDown());
                if (before != s.query.bytes.len) s.pick_scroll = 0;
            }
            s.pick_scroll = @max(0, s.pick_scroll - wheel * row_step * 2);
        } else if (s.edit == null and s.deletion == null) {
            if (rl.checkCollisionPointRec(pointer, l.left)) s.list_scroll = @max(0, s.list_scroll - wheel * row_step * 2);
            if (rl.checkCollisionPointRec(pointer, l.right)) s.detail_scroll = @max(0, s.detail_scroll - wheel * row_step * 2);
        }
        s.normalize(&w.script);
        if (!frame.menu.mouse_pressed and !choose_match) return .none;
        var pass = Pass{ .view = view, .pointer = pointer, .click = frame.menu.mouse_pressed, .confirm_match = choose_match };
        s.paint(w, &pass, null);
        if (pass.command) |command| s.applyNoticed(e, command);
        return .none;
    }

    fn applyNoticed(s: *Workspace, e: *Editor, command: Command) void {
        s.apply(e, command) catch |err| {
            s.notice = switch (err) {
                error.ScriptLimit, error.Overflow => "This map has reached its script limit.",
                else => "The script change could not be applied.",
            };
        };
    }

    fn fieldText(s: *const Workspace, data: *const script.Script, field: Field, color: *ColorText) []const u8 {
        return switch (s.page) {
            .dialogue => source(data.line(s.line_id).?, field, color),
            .triggers => triggerText(&data.triggers.items[script.Script.index(data.triggers.items, s.selected).?], field),
            .flags => data.flags.items[script.Script.index(data.flags.items, s.selected).?].name.items(),
        };
    }

    fn apply(s: *Workspace, e: *Editor, command: Command) !void {
        s.notice = null;
        switch (command) {
            .close => {
                s.open = false;
                return;
            },
            .page => |page| {
                if (s.page == page) return;
                s.page = page;
                s.selected = 0;
                s.line_id = 0;
                s.list_scroll = 0;
                s.detail_scroll = 0;
                s.normalize(&e.map.script);
                return;
            },
            .select => |id| {
                s.selected = id;
                s.line_id = id;
                s.detail_scroll = 0;
                return;
            },
            .preview => {
                s.preview = .{};
                s.preview.?.open(s.line_id);
                return;
            },
            .portrait_settings => {
                s.portrait_settings = !s.portrait_settings;
                return;
            },
            .pick => |pick| {
                s.picker = pick;
                s.pick_scroll = 0;
                s.query = Edit.init(.{ .kind = .name }, "");
                return;
            },
            .value => |id| if (s.picker.?.kind == .line) {
                s.line_id = @intCast(id);
                s.detail_scroll = 0;
                s.picker = null;
                return;
            },
            .text => |field| {
                var color: ColorText = undefined;
                s.edit = Edit.init(field, s.fieldText(&e.map.script, field, &color));
                if (isBackground(field)) s.edit.?.all = true;
                while (rl.getCharPressed() > 0) {}
                return;
            },
            .delete, .delete_line => {
                s.deletion = if (command == .delete_line) s.line_id else s.selected;
                return;
            },
            .cancel_delete => {
                s.deletion = null;
                return;
            },
            .dismiss => {
                s.picker = null;
                s.edit = null;
                return;
            },
            else => {},
        }
        if (command == .apply_text) {
            const edit = &s.edit.?;
            var color: ColorText = undefined;
            if (std.mem.eql(u8, s.fieldText(&e.map.script, edit.field, &color), edit.bytes.constSlice())) {
                s.edit = null;
                return;
            }
        }
        var next = try e.map.script.clone();
        defer next.deinit();
        const id = s.selected;
        var selected = s.selected;
        var current_line = s.line_id;
        var page = s.page;
        if (command == .add) {
            selected = switch (s.page) {
                .dialogue => try next.addLine(0),
                .triggers => try next.addTrigger(),
                .flags => try next.addFlag(),
            };
            current_line = selected;
            if (s.page == .triggers) next.triggers.items[next.triggers.items.len - 1].location = locationName(&e.map, s.from_location);
        } else if (command == .link_trigger) {
            selected = try next.addTrigger();
            page = .triggers;
            const trigger = &next.triggers.items[next.triggers.items.len - 1];
            trigger.name = next.line(id).?.name;
            trigger.event = .interact;
            trigger.location = locationName(&e.map, s.from_location);
            trigger.actions.values.appendAssumeCapacity(.{ .target = id });
        } else if (command == .confirm_delete) {
            switch (s.page) {
                .dialogue => next.removeLine(s.deletion.?),
                .triggers => _ = next.triggers.orderedRemove(script.Script.index(next.triggers.items, id).?),
                .flags => next.removeFlag(id),
            }
        } else switch (s.page) {
            .dialogue => {
                if (command == .add_line or command == .new_branch) {
                    current_line = try next.addLine(id);
                    const previous = &next.lines.items[script.Script.index(next.lines.items, s.line_id).?];
                    const added = &next.lines.items[next.lines.items.len - 1];
                    added.speaker = previous.speaker;
                    added.portrait = previous.portrait;
                    added.portrait_style = previous.portrait_style;
                    if (command == .new_branch and s.picker.?.kind == .choice_branch) {
                        previous.choices.values.slice()[s.picker.?.index].next = current_line;
                    } else if (command == .new_branch or (previous.choices.items().len == 0 and previous.next == 0)) {
                        previous.next = current_line;
                    }
                } else {
                    const line = &next.lines.items[script.Script.index(next.lines.items, s.line_id).?];
                    switch (command) {
                        .apply_text => storeText(line, &s.edit.?),
                        .reset_portrait => line.portrait_style = null,
                        .portrait_light => |change| {
                            var style = line.style();
                            const limits = change.field.limits();
                            switch (change.field) {
                                inline else => |field| {
                                    const level = &@field(style, @tagName(field));
                                    level.* = @intCast(std.math.clamp(@as(i16, level.*) + limits.step * change.direction, limits.low, limits.high));
                                },
                            }
                            line.setStyle(style);
                        },
                        .add_choice => {
                            try line.choices.values.append(.{ .next = if (line.choices.items().len == 0) line.next else 0 });
                        },
                        .remove_choice => |i| _ = line.choices.values.orderedRemove(i),
                        .value => |v| switch (s.picker.?.kind) {
                            .portrait => line.portrait = @enumFromInt(v),
                            .branch => line.next = @intCast(v),
                            .choice_branch => line.choices.values.slice()[s.picker.?.index].next = @intCast(v),
                            .choice_flag => line.choices.values.slice()[s.picker.?.index].set_flag = @intCast(v),
                            .line, .event, .location, .edge, .settle_time, .action_location, .condition_kind, .condition_target, .action_kind, .action_target, .delay => unreachable,
                        },
                        else => unreachable,
                    }
                }
            },
            .triggers => {
                const rule = &next.triggers.items[script.Script.index(next.triggers.items, id).?];
                switch (command) {
                    .apply_text => {
                        const edit = &s.edit.?;
                        const value = script.label(edit.bytes.constSlice());
                        if (edit.field.kind == .title) {
                            rule.actions.values.slice()[edit.field.index].text = value;
                        } else rule.name = value;
                    },
                    .enable => rule.enabled = !rule.enabled,
                    .repeat => rule.repeat = !rule.repeat,
                    .hold_for_boulders => rule.hold_for_boulders = !rule.hold_for_boulders,
                    .priority => |delta| rule.priority +|= delta,
                    .add_condition => try rule.conditions.values.append(.{}),
                    .remove_condition => |i| _ = rule.conditions.values.orderedRemove(i),
                    .add_action => try rule.actions.values.append(.{}),
                    .remove_action => |i| _ = rule.actions.values.orderedRemove(i),
                    .move_action => |i| std.mem.swap(script.Action, &rule.actions.values.slice()[i], &rule.actions.values.slice()[i - 1]),
                    .value => |v| setTrigger(&e.map, rule, s.picker.?, v),
                    else => unreachable,
                }
            },
            .flags => next.flags.items[script.Script.index(next.flags.items, id).?].name = script.label(s.edit.?.bytes.constSlice()),
        }
        try e.replaceScript(&next);
        s.selected = selected;
        s.line_id = current_line;
        s.page = page;
        s.picker = null;
        s.edit = null;
        s.deletion = null;
        if (command == .add or command == .add_line or command == .new_branch or command == .link_trigger) s.detail_scroll = 0;
        if (command == .add or command == .link_trigger) s.list_scroll = std.math.floatMax(f32);
        s.normalize(&e.map.script);
    }

    pub fn draw(s: *Workspace, w: *const World, font: rl.Font, viewer: *Viewer, looks: Looks, pad: bool) void {
        if (s.preview) |*rt| return dialogue.draw(rt, &w.script, viewer, looks, font, pad, true);
        const current = if (s.page == .dialogue) w.script.line(s.line_id) else null;
        const image = if (current) |line| viewer.portrait(line.portrait, looks, line.style()) catch null else null;
        const view = hud.View.begin();
        var pass = Pass{ .view = view, .pointer = view.toView(rl.getMousePosition()), .font = font };
        s.paint(w, &pass, image);
        rl.endMode2D();
    }

    fn paint(s: *Workspace, w: *const World, p: *Pass, portrait: ?rl.Texture2D) void {
        const l = Layout.init(p.view);
        const data = &w.script;
        const modal = s.edit != null or s.picker != null or s.deletion != null;
        const click = p.click;
        p.click = click and !modal;
        if (p.font != null) {
            rl.drawRectangleRec(R(0, 0, p.view.w, p.view.h), rl.Color.black.fade(0.48));
            rl.drawRectangleRec(l.bounds, ui.pale);
            hud.panelBorder(l.bounds, 255);
            rl.drawRectangleRec(R(l.bounds.x + 8, l.bounds.y + 8, l.bounds.width - 16, 93), ui.forest);
            rl.drawRectangleRec(R(l.left.x + l.left.width + 12, l.left.y, 1, l.left.height), ui.rule);
        }
        const header = l.bounds.x + inset;
        p.text("Map Script", R(header, l.bounds.y + 16, 240, 33), 30, ui.pale);
        p.button(R(l.bounds.x + l.bounds.width - inset - 114, l.bounds.y + 19, 114, row_height), "Back to map", .close, false);
        for (std.enums.values(Page), 0..) |page, i| {
            p.button(R(header + @as(f32, @floatFromInt(i)) * 122, l.bounds.y + 58, 114, row_height), page_names.get(page), .{ .page = page }, page == s.page);
        }
        p.button(R(l.left.x, l.left.y, l.left.width, row_height), switch (s.page) {
            .dialogue => "+ Conversation",
            .triggers => "+ Trigger",
            .flags => "+ Flag",
        }, .add, true);
        const count = switch (s.page) {
            .dialogue => dialog_count: {
                var count: usize = 0;
                for (data.lines.items) |*line| count += @intFromBool(line.dialog == 0);
                break :dialog_count count;
            },
            .triggers => data.triggers.items.len,
            .flags => data.flags.items.len,
        };
        s.list_scroll = @min(s.list_scroll, @max(0, @as(f32, @floatFromInt(count)) * row_step - l.sidebar.height));
        p.clip(l.sidebar);
        var list = Column.init(l.sidebar, s.list_scroll);
        switch (s.page) {
            .dialogue => for (data.lines.items) |*line| {
                if (line.dialog == 0) p.button(list.row(), dialogLabel(line), .{ .select = line.id }, s.selected == line.id);
            },
            .triggers => for (data.triggers.items) |*rule| {
                p.button(list.row(), named(rule.name.items(), "Untitled trigger"), .{ .select = rule.id }, s.selected == rule.id);
            },
            .flags => for (data.flags.items) |*flag| {
                p.button(list.row(), flagLabel(flag), .{ .select = flag.id }, s.selected == flag.id);
            },
        }
        p.unclip();
        s.list_scroll = p.scrollbar(l.sidebar, list, s.list_scroll);
        p.clip(l.right);
        var details = Column.init(l.right, s.detail_scroll);
        if (s.selected == 0) {
            p.text(switch (s.page) {
                .dialogue => "Write a conversation",
                .triggers => "Connect an event to an action",
                .flags => "Remember what the player did",
            }, details.take(36), 31, ui.pen);
            p.text(switch (s.page) {
                .dialogue => "Add a conversation to write its first line and choose a portrait.",
                .triggers => "Add a trigger to make something happen in play.",
                .flags => "Add a flag to record a response and check it in a trigger.",
            }, details.row(), 21, muted_ink);
        } else switch (s.page) {
            .dialogue => s.paintLine(data, p, &details, portrait),
            .triggers => s.paintTrigger(w, p, &details),
            .flags => {
                const flag = &data.flags.items[script.Script.index(data.flags.items, s.selected).?];
                details.title(p, "Flag");
                details.field(p, "Name", named(flag.name.items(), "Name this flag"), .{ .text = .{ .kind = .name } });
                p.text("Use this flag in a response or a trigger action.", details.row(), 19, muted_ink);
                p.button(details.take(34), "Delete flag", .delete, false);
            },
        }
        p.unclip();
        s.detail_scroll = p.scrollbar(l.right, details, s.detail_scroll);
        const bottom = R(header, l.bounds.y + l.bounds.height - 43, l.bounds.width - inset * 2, 28);
        if (p.font != null) rl.drawRectangleRec(R(bottom.x, bottom.y - 5, bottom.width, 1), ui.rule);
        const hints = comptime ui.keyHint(.save, .title) ++ "     " ++ ui.keyHint(.playtest, .title) ++ "     " ++ ui.keyHint(.undo, .title);
        p.text(s.notice orelse hints, bottom, 18, if (s.notice != null) error_ink else muted_ink);
        p.click = click and modal;
        if (modal and p.font != null) rl.drawRectangleRec(R(0, 0, p.view.w, p.view.h), rl.Color.black.fade(0.47));
        if (s.picker) |pick| s.paintPicker(w, p, l, pick);
        if (s.edit) |*edit| edit.paint(p, l);
        if (s.deletion != null) {
            const panel = l.modal(470, 168);
            p.panel(panel);
            p.text(switch (s.page) {
                .dialogue => if (s.deletion == s.selected) "Delete conversation?" else "Delete line?",
                .triggers => "Delete trigger?",
                .flags => "Delete flag?",
            }, R(panel.x + 22, panel.y + 20, panel.width - 44, 42), 30, ui.pen);
            p.text(if (s.page == .triggers) "You can undo this change." else "Links to this item will be cleared. You can undo this.", R(panel.x + 22, panel.y + 63, panel.width - 44, 28), 20, muted_ink);
            const row = R(panel.x + 22, panel.y + 109, panel.width - 44, row_height);
            p.button(cell(row, 2, 0), "Cancel", .cancel_delete, true);
            p.button(cell(row, 2, 1), "Delete", .confirm_delete, false);
        }
    }

    fn paintLine(s: *const Workspace, data: *const script.Script, p: *Pass, col: *Column, portrait: ?rl.Texture2D) void {
        const line = data.line(s.line_id).?;
        const root = line.dialog == 0;
        const header = col.row();
        p.text(if (root) "Opening line" else "Dialogue line", cell(header, 2, 0), 30, ui.pen);
        p.button(cell(header, 4, 2), "Preview", .preview, true);
        p.button(cell(header, 4, 3), "Add trigger", .link_trigger, false);
        const nav = col.row();
        const chooser = cell(nav, 3, 0);
        p.button(R(chooser.x, chooser.y, chooser.width * 2 + gutter, chooser.height), lineLabel(line), .{ .pick = .{ .kind = .line } }, false);
        p.button(cell(nav, 3, 2), "+ Line", if (data.lines.items.len < script.max_lines) .add_line else null, false);
        col.field(p, if (root) "Conversation" else "Line name", named(line.name.items(), "Untitled"), .{ .text = .{ .kind = .name } });
        const has_portrait = line.portrait != .none;
        const settings = has_portrait and s.portrait_settings;
        const picture_size: f32 = if (settings) 138 else 72;
        const portrait_row = col.take(picture_size + 13);
        const picture = R(portrait_row.x, portrait_row.y + 4, picture_size, picture_size);
        if (portrait) |image| {
            if (p.visible(picture) and p.font != null) dialogue.drawPortrait(image, picture, 1);
        } else if (p.font != null and p.visible(picture)) {
            rl.drawRectangleRec(picture, ui.soft_fill);
            p.text("None", R(picture.x + 13, picture.y + 22, 48, 24), 17, muted_ink);
        }
        const picture_inset = picture_size + 14;
        const fields = R(portrait_row.x + picture_inset, portrait_row.y + 1, portrait_row.width - picture_inset, row_height);
        p.button(fields, named(line.speaker.items(), "Speaker name"), .{ .text = .{ .kind = .speaker } }, false);
        var portrait_label: [72]u8 = undefined;
        const portrait_name = std.fmt.bufPrint(&portrait_label, "Portrait  /  {s}", .{portraitName(line.portrait)}) catch unreachable;
        const portrait_controls = R(fields.x, fields.y + row_step, fields.width, row_height);
        p.button(if (has_portrait) cell(portrait_controls, 2, 0) else portrait_controls, portrait_name, .{ .pick = .{ .kind = .portrait } }, false);
        if (has_portrait) p.button(cell(portrait_controls, 2, 1), "Portrait settings", .portrait_settings, settings);
        if (settings) {
            const colors = R(fields.x, fields.y + 2 * row_step, fields.width, row_height);
            var top: [24]u8 = undefined;
            var bottom: [24]u8 = undefined;
            const style = line.style();
            p.button(cell(colors, 2, 0), std.fmt.bufPrint(&top, "Top  #{X:0>6}", .{style.background_top}) catch unreachable, .{ .text = .{ .kind = .background_top } }, false);
            p.button(cell(colors, 2, 1), std.fmt.bufPrint(&bottom, "Bottom  #{X:0>6}", .{style.background_bottom}) catch unreachable, .{ .text = .{ .kind = .background_bottom } }, false);
            const light_row = col.row();
            portraitLight(p, cell(light_row, 2, 0), .key_angle, style.key_angle);
            portraitLight(p, cell(light_row, 2, 1), .key, style.key);
            const edge_row = col.row();
            portraitLight(p, cell(edge_row, 2, 0), .fill, style.fill);
            portraitLight(p, cell(edge_row, 2, 1), .rim, style.rim);
            const reset_row = col.row();
            p.button(cell(reset_row, 3, 2), "Reset portrait", if (line.portrait_style != null) .reset_portrait else null, false);
        }
        const prose = col.take(110);
        p.card(prose, .{ .text = .{ .kind = .prose } });
        p.text("Dialogue text", R(prose.x + 12, prose.y + 7, prose.width - 24, 20), 16, muted_ink);
        const body = R(prose.x + 12, prose.y + 30, prose.width - 24, 68);
        if (line.text.items().len > 0) {
            p.paragraph(body, line.text.items(), 21, 3);
        } else {
            p.text(comptime Icon.left.text() ++ " Write line", R(body.x, body.y, body.width, 25), 21, ui.pen);
        }
        col.gap(4);
        if (line.choices.items().len == 0) {
            col.field(p, "Continue to", lineName(data, line.next), .{ .pick = .{ .kind = .branch } });
        }
        const choices_title = col.row();
        p.text("Responses", cell(choices_title, 2, 0), 26, ui.pen);
        p.button(cell(choices_title, 3, 2), "+ Response", if (line.choices.items().len < line.choices.values.capacity()) .add_choice else null, false);
        for (line.choices.items(), 0..) |*choice, i| {
            const row = col.row();
            const fields_width = row.width - remove_reserve;
            p.button(R(row.x, row.y, fields_width, row.height), named(choice.text.items(), "Write response"), .{ .text = .{ .kind = .choice, .index = i } }, false);
            p.button(R(row.x + fields_width + gutter, row.y, remove_width, row.height), "×", .{ .remove_choice = i }, false);
            const links = col.row();
            var target: [96]u8 = undefined;
            var flag: [96]u8 = undefined;
            const target_label = std.fmt.bufPrint(&target, "Go to  /  {s}", .{lineName(data, choice.next)}) catch unreachable;
            const flag_label = std.fmt.bufPrint(&flag, "Set flag  /  {s}", .{flagName(data, choice.set_flag, "None")}) catch unreachable;
            p.button(cell(links, 2, 0), target_label, .{ .pick = .{ .kind = .choice_branch, .index = i } }, false);
            p.button(cell(links, 2, 1), flag_label, .{ .pick = .{ .kind = .choice_flag, .index = i } }, false);
            col.gap(7);
        }
        if (line.choices.items().len == 0) p.text("Add responses to let the player choose a path.", col.row(), 18, muted_ink);
        const footer = col.row();
        p.button(cell(footer, 2, 0), if (root) "Delete conversation" else "Delete line", if (root) .delete else .delete_line, false);
    }

    fn paintTrigger(s: *const Workspace, w: *const World, p: *Pass, col: *Column) void {
        const data = &w.script;
        const rule = &data.triggers.items[script.Script.index(data.triggers.items, s.selected).?];
        col.title(p, "Trigger");
        col.field(p, "Name", named(rule.name.items(), "Name this trigger"), .{ .text = .{ .kind = .name } });
        col.field(p, "When", event_names.get(rule.event), .{ .pick = .{ .kind = .event } });
        if (rule.event.usesLocation()) {
            col.field(p, "Location", named(rule.location.items(), "Choose a named location"), .{ .pick = .{ .kind = .location } });
            if (!rule.hasEventLocation(w)) p.text(
                if (rule.location.items().len == 0) "Name a location in the map editor, then choose it here." else "Location missing. Choose another location.",
                col.row(),
                18,
                error_ink,
            );
        }
        if (rule.event.hasLocationBoundary()) {
            const edge_label = if (rule.event == .enter_location) "From edge" else "Through edge";
            col.field(p, edge_label, if (rule.edge) |edge| edge_names.get(edge) else any_edge, .{ .pick = .{ .kind = .edge } });
            var time: SettleLabel = undefined;
            col.field(p, "Settle time", settleLabel(&time, rule.settle_ms orelse 0), .{ .pick = .{ .kind = .settle_time } });
        }
        const options = col.row();
        p.button(cell(options, 3, 0), if (rule.enabled) "Enabled" else "Disabled", .enable, rule.enabled);
        p.button(cell(options, 3, 1), if (rule.repeat and !rule.event.oneShot()) "Repeat" else "Once", if (rule.event.oneShot()) null else .repeat, rule.repeat and !rule.event.oneShot());
        p.button(cell(options, 3, 2), "Hold hero", .hold_for_boulders, rule.hold_for_boulders);
        const priority = col.row();
        const rank = cell(priority, 2, 1);
        var name: [32]u8 = undefined;
        const label = std.fmt.bufPrint(&name, "Priority  {d}", .{rule.priority}) catch unreachable;
        p.text(label, cell(priority, 2, 0), 20, ui.pen);
        p.button(cell(rank, 2, 0), "−", .{ .priority = -1 }, false);
        p.button(cell(rank, 2, 1), "+", .{ .priority = 1 }, false);
        col.section(p, "All conditions", "+ Condition", if (rule.conditions.items().len < rule.conditions.values.capacity()) .add_condition else null);
        for (rule.conditions.items(), 0..) |condition, i| {
            const row = col.row();
            const fields = R(row.x, row.y, row.width - remove_reserve, row.height);
            p.button(cell(fields, 2, 0), condition_names.get(condition.kind), .{ .pick = .{ .kind = .condition_kind, .index = i } }, false);
            const target_name = targetName(data, condition.kind.targetKind(), condition.target);
            p.button(cell(fields, 2, 1), target_name, .{ .pick = .{ .kind = .condition_target, .index = i } }, false);
            p.button(R(row.x + row.width - remove_width, row.y, remove_width, row.height), "×", .{ .remove_condition = i }, false);
        }
        if (rule.conditions.items().len == 0 and rule.event == .conditions_match) p.text("Add a condition for this event to fire.", col.row(), 18, error_ink);
        col.section(p, "Then do", "+ Action", if (rule.actions.items().len < rule.actions.values.capacity()) .add_action else null);
        for (rule.actions.items(), 0..) |action, i| {
            const row = col.row();
            const fields = R(row.x, row.y, row.width - (action_buttons_width + gutter), row.height);
            p.button(cell(fields, 2, 0), action_names.get(action.kind), .{ .pick = .{ .kind = .action_kind, .index = i } }, false);
            var seconds: SecondsLabel = undefined;
            const parameter: ?struct { label: []const u8, command: Command } = switch (action.kind.parameter()) {
                .delay => .{
                    .label = secondsLabel(&seconds, action.seconds),
                    .command = .{ .pick = .{ .kind = .delay, .index = i } },
                },
                .dialog, .flag => .{
                    .label = targetName(data, action.kind.targetKind(), action.target),
                    .command = .{ .pick = .{ .kind = .action_target, .index = i } },
                },
                .boulder_location => .{
                    .label = if (w.namedLocation(action.boulderLocation(rule))) |loc| loc.location_name.constSlice() else "Choose a location",
                    .command = .{ .pick = .{ .kind = .action_location, .index = i } },
                },
                .title => .{
                    .label = named(action.text.items(), "Enter title"),
                    .command = .{ .text = .{ .kind = .title, .index = i } },
                },
                .none => null,
            };
            if (parameter) |field| p.button(cell(fields, 2, 1), field.label, field.command, false);
            p.button(R(row.x + row.width - action_buttons_width, row.y, move_width, row.height), "↑", if (i == 0) null else .{ .move_action = i }, false);
            p.button(R(row.x + row.width - remove_width, row.y, remove_width, row.height), "×", .{ .remove_action = i }, false);
        }
        if (rule.actions.items().len == 0) p.text("Add an action to make this trigger do something.", col.row(), 18, muted_ink);
        p.button(cell(col.row(), 2, 0), "Delete trigger", .delete, false);
    }

    fn paintPicker(s: *Workspace, w: *const World, p: *Pass, l: Layout, pick: Pick) void {
        const data = &w.script;
        const panel = l.modal(454, @min(520, l.bounds.height - 56));
        p.panel(panel);
        p.text(pickTitle(pick.kind), R(panel.x + 20, panel.y + 16, panel.width - 100, row_height), 26, ui.pen);
        p.button(R(panel.x + panel.width - 90, panel.y + 16, 70, row_height), "Close", .dismiss, false);
        const branch = pick.kind == .branch or pick.kind == .choice_branch;
        const search_height: f32 = if (pick.searchable()) row_step else 0;
        const bounds = R(panel.x + 20, panel.y + 64 + search_height, panel.width - 40, panel.height - search_height - (if (branch) @as(f32, 126) else 82));
        const query = if (pick.searchable()) s.query.bytes.constSlice() else "";
        if (pick.searchable()) {
            const search = R(bounds.x, bounds.y - row_step, bounds.width, row_height);
            if (p.font != null) {
                rl.drawRectangleRec(search, ui.active_row);
                rl.drawRectangleLinesEx(search, 1, ui.moss_ink);
            }
            p.text(named(query, "Type to filter"), R(search.x + 9, search.y, search.width - 18, search.height), 19, if (query.len == 0) muted_ink else ui.pen);
        }
        if (branch) p.button(R(bounds.x, bounds.y + bounds.height + 6, bounds.width, row_height), "+ New line and link", if (data.lines.items.len < script.max_lines) .new_branch else null, true);
        var options = ChoiceList{};
        const delays = [_]Seconds{ 0, 1, 2, 3, 4, 5, 6, 8, 10, 15, 20, 30 };
        var seconds: [delays.len]SecondsLabel = undefined;
        const settle_times = [_]u16{ 0, 250, 500, 750, 1000, 1500, 2000 };
        var settle_labels: [settle_times.len]SettleLabel = undefined;
        switch (pick.kind) {
            .line, .branch, .choice_branch => {
                if (pick.kind != .line) options.add(0, "End conversation");
                for (data.lines.items) |*line| {
                    if (line.root() == s.selected) options.add(line.id, lineLabel(line));
                }
            },
            .portrait => for (std.enums.values(script.Portrait)) |value| options.add(@intFromEnum(value), portraitName(value)),
            .event => options.addEnum(script.Event, event_names),
            .edge => {
                options.add(no_edge, any_edge);
                options.addEnum(script.LocationEdge, edge_names);
            },
            .settle_time => for (settle_times, 0..) |ms, i| options.add(ms, settleLabel(&settle_labels[i], ms)),
            .condition_kind => options.addEnum(script.ConditionKind, condition_names),
            .action_kind => options.addEnum(script.ActionKind, action_names),
            .choice_flag => {
                options.add(0, "No flag");
                options.flags(data);
            },
            .condition_target => {
                const rule = &data.triggers.items[script.Script.index(data.triggers.items, s.selected).?];
                options.addTargets(data, rule.conditions.items()[pick.index].kind.targetKind());
            },
            .action_target => {
                const rule = &data.triggers.items[script.Script.index(data.triggers.items, s.selected).?];
                options.addTargets(data, rule.actions.items()[pick.index].kind.targetKind());
            },
            .location, .action_location => {
                const rule = &data.triggers.items[script.Script.index(data.triggers.items, s.selected).?];
                if (pick.kind == .action_location and rule.event.usesLocation() and w.namedLocation(rule.location.items()) != null) {
                    options.add(world_map.unplaced_id, "Use trigger location");
                }
                if (pick.kind == .location) {
                    if (rule.event.locationKind() == .named) for (w.areas.faces.items, 0..) |*face, i| {
                        options.add(world_map.area_map.id(i), face.title.constSlice());
                    };
                }
                for (w.placements.items) |*placement| {
                    if (placement.kind == .location and placement.location_name.len > 0) options.add(placement.id, placement.location_name.constSlice());
                }
            },
            .delay => for (delays, 0..) |delay, i| {
                options.add(delay, secondsLabel(&seconds[i], delay));
            },
        }
        p.clip(bounds);
        var col = Column.init(bounds, s.pick_scroll);
        var matches: usize = 0;
        var match: u32 = 0;
        for (options.items.constSlice()) |option| {
            if (std.ascii.indexOfIgnoreCase(option.label, query) == null) continue;
            p.button(col.row(), option.label, .{ .value = option.value }, false);
            matches += 1;
            match = option.value;
        }
        if (p.confirm_match and matches == 1) p.command = .{ .value = match };
        if (options.items.len == 0) p.text(
            if (pick.kind == .location) "Name a location in the map editor first." else "Create an item in its Script tab first.",
            col.row(),
            19,
            muted_ink,
        ) else if (matches == 0) p.text(
            "No matches",
            col.row(),
            19,
            muted_ink,
        );
        p.unclip();
        s.pick_scroll = p.scrollbar(bounds, col, s.pick_scroll);
    }
};

const page_names = std.EnumArray(Page, []const u8).init(.{
    .dialogue = "Dialogue",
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
});
const no_edge = std.math.maxInt(u32);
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
});

fn pickTitle(kind: PickKind) []const u8 {
    return switch (kind) {
        .line => "Go to line",
        .branch, .choice_branch => "Response destination",
        .portrait => "Portrait model",
        .choice_flag, .condition_target, .action_target => "Choose target",
        .event => "Trigger event",
        .location => "Named location",
        .edge => "Location edge",
        .settle_time => "Settle time",
        .action_location => "Boulder location",
        .condition_kind => "Condition",
        .action_kind => "Action",
        .delay => "Wait duration",
    };
}

fn named(value: []const u8, fallback: []const u8) []const u8 {
    return if (value.len == 0) fallback else value;
}

fn portraitName(portrait: script.Portrait) []const u8 {
    return if (@import("hero_view.zig").portraitModel(portrait)) |model| model.name() else "No portrait";
}

fn lineLabel(line: *const script.Line) []const u8 {
    return named(line.name.items(), "Untitled line");
}

fn dialogLabel(line: *const script.Line) []const u8 {
    return named(line.name.items(), "Untitled conversation");
}

fn flagLabel(flag: *const script.Flag) []const u8 {
    return named(flag.name.items(), "Untitled flag");
}

fn lineName(data: *const script.Script, id: Id) []const u8 {
    const line = data.line(id) orelse return "End conversation";
    return lineLabel(line);
}

fn dialogName(data: *const script.Script, id: Id) []const u8 {
    const line = data.line(id) orelse return "Choose conversation";
    return dialogLabel(line);
}

fn flagName(data: *const script.Script, id: Id, fallback: []const u8) []const u8 {
    const at = script.Script.index(data.flags.items, id) orelse return fallback;
    return flagLabel(&data.flags.items[at]);
}

fn targetName(data: *const script.Script, kind: script.TargetKind, id: Id) []const u8 {
    return switch (kind) {
        .dialog => dialogName(data, id),
        .flag => flagName(data, id, "Choose flag"),
        .none => "",
    };
}

const ChoiceList = struct {
    const capacity = 1 + @max(script.max_lines, script.max_flags, @import("arena.zig").PlacementCap.locations.limit() + world_map.area_map.max_areas);
    items: std.BoundedArray(Item, capacity) = .{},

    fn add(list: *ChoiceList, value: u32, label: []const u8) void {
        list.items.appendAssumeCapacity(.{ .value = value, .label = label });
    }

    fn addEnum(list: *ChoiceList, comptime E: type, names: std.EnumArray(E, []const u8)) void {
        for (std.enums.values(E)) |value| list.add(@intFromEnum(value), names.get(value));
    }

    fn addTargets(list: *ChoiceList, data: *const script.Script, kind: script.TargetKind) void {
        switch (kind) {
            .dialog => list.dialogs(data),
            .flag => list.flags(data),
            .none => {},
        }
    }

    fn dialogs(list: *ChoiceList, data: *const script.Script) void {
        for (data.lines.items) |*line| if (line.dialog == 0) list.add(line.id, dialogLabel(line));
    }

    fn flags(list: *ChoiceList, data: *const script.Script) void {
        for (data.flags.items) |*flag| list.add(flag.id, flagLabel(flag));
    }
};

fn cell(row: rl.Rectangle, n: usize, i: usize) rl.Rectangle {
    return ui.cell(row, gutter, n, i);
}

fn portraitLight(p: *Pass, row: rl.Rectangle, field: PortraitLight, value: i16) void {
    const button_width: f32 = 36;
    const limits = field.limits();
    var buffer: [40]u8 = undefined;
    const label = std.fmt.bufPrint(&buffer, "{s}  {d}{s}", .{ field.label(), value, if (field == .key_angle) "°" else "%" }) catch unreachable;
    p.text(label, R(row.x, row.y, row.width - 2 * (button_width + gutter), row.height), 18, ui.pen);
    const right = row.x + row.width;
    p.button(R(right - 2 * button_width - gutter, row.y, button_width, row.height), ui.stepLabel(false), if (value > limits.low) .{ .portrait_light = .{ .field = field, .direction = -1 } } else null, false);
    p.button(R(right - button_width, row.y, button_width, row.height), ui.stepLabel(true), if (value < limits.high) .{ .portrait_light = .{ .field = field, .direction = 1 } } else null, false);
}

const Column = struct {
    bounds: rl.Rectangle,
    y: f32,
    start: f32,

    fn init(bounds: rl.Rectangle, offset: f32) Column {
        const start = bounds.y - offset;
        return .{ .bounds = bounds, .y = start, .start = start };
    }

    fn take(col: *Column, height: f32) rl.Rectangle {
        const box = R(col.bounds.x, col.y, col.bounds.width - 8, height);
        col.y += height + row_gap;
        return box;
    }

    fn row(col: *Column) rl.Rectangle {
        return col.take(row_height);
    }

    fn gap(col: *Column, height: f32) void {
        col.y += height;
    }

    fn title(col: *Column, p: *Pass, value: []const u8) void {
        p.text(value, col.row(), 30, ui.pen);
    }

    fn section(col: *Column, p: *Pass, value: []const u8, add: []const u8, action: ?Command) void {
        col.gap(6);
        const box = col.row();
        p.text(value, cell(box, 2, 0), 26, ui.pen);
        p.button(cell(box, 3, 2), add, action, false);
    }

    fn field(col: *Column, p: *Pass, label: []const u8, value: []const u8, command: Command) void {
        const box = col.row();
        p.text(label, cell(box, 3, 0), 20, ui.pen);
        const selection = cell(box, 3, 1);
        p.button(R(selection.x, selection.y, selection.width * 2 + gutter, selection.height), value, command, false);
    }
};

const Pass = struct {
    view: hud.View,
    pointer: rl.Vector2,
    click: bool = false,
    confirm_match: bool = false,
    font: ?rl.Font = null,
    command: ?Command = null,
    clip_box: ?rl.Rectangle = null,

    fn visible(p: *const Pass, box: rl.Rectangle) bool {
        return if (p.clip_box) |bounds| rl.checkCollisionRecs(box, bounds) else true;
    }

    fn hit(p: *const Pass, box: rl.Rectangle) bool {
        return rl.checkCollisionPointRec(p.pointer, box) and
            (p.clip_box == null or rl.checkCollisionPointRec(p.pointer, p.clip_box.?));
    }

    fn clip(p: *Pass, box: rl.Rectangle) void {
        p.clip_box = box;
        if (p.font != null) {
            const k = p.view.scale;
            rl.beginScissorMode(@intFromFloat(box.x * k), @intFromFloat(box.y * k), @intFromFloat(box.width * k), @intFromFloat(box.height * k));
        }
    }

    fn unclip(p: *Pass) void {
        if (p.font != null) rl.endScissorMode();
        p.clip_box = null;
    }

    fn text(p: *const Pass, value: []const u8, box: rl.Rectangle, size: f32, color: rl.Color) void {
        if (!p.visible(box)) return;
        const heading = p.font orelse return;
        const font = if (size >= 26) heading else art.data;
        var buf: dialogue.TextBuffer = undefined;
        const shown = hud.copyText(&buf, value);
        const actual = dialogue.fit(font, shown, size, box.width);
        ui.text(font, shown, box.x, ui.middleY(box, actual), actual, color);
    }

    fn paragraph(p: *const Pass, box: rl.Rectangle, prose: []const u8, size: f32, count: usize) void {
        if (!p.visible(box)) return;
        if (p.font == null) return;
        const font = art.data;
        var buf: dialogue.TextBuffer = undefined;
        var rows: dialogue.WrappedRows = undefined;
        const lines = dialogue.wrap(font, prose, size, box.width, &rows);
        for (lines[0..@min(count, lines.len)], 0..) |line, i| {
            const shown = if (i + 1 == count and count < lines.len)
                std.fmt.bufPrintZ(&buf, "{s} …", .{line}) catch hud.copyText(&buf, line)
            else
                hud.copyText(&buf, line);
            ui.text(font, shown, box.x, box.y + @as(f32, @floatFromInt(i)) * (size + 2), size, ui.pen);
        }
    }

    fn button(p: *Pass, box: rl.Rectangle, value: []const u8, command: ?Command, selected: bool) void {
        if (!p.visible(box)) return;
        const hover = p.hit(box) and command != null;
        if (p.font != null) {
            rl.drawRectangleRec(box, if (selected) ui.chosen else if (hover) ui.active_row else ui.row_fill);
            if (hover) rl.drawRectangleLinesEx(box, 1, ui.moss_ink);
        }
        if (hover and p.click) p.command = command;
        const picker = if (command) |operation| operation == .pick else false;
        p.text(value, R(box.x + 9, box.y, box.width - (if (picker) @as(f32, 38) else 18), box.height), 20, if (command != null) ui.pen else muted_ink);
        if (picker) p.text(">", R(box.x + box.width - 22, box.y, 14, box.height), 18, muted_ink);
    }

    fn card(p: *Pass, box: rl.Rectangle, command: Command) void {
        if (!p.visible(box)) return;
        const hover = p.hit(box);
        if (p.font != null) {
            rl.drawRectangleRec(box, if (hover) ui.active_row else ui.row_fill);
            rl.drawRectangleLinesEx(box, 1, if (hover) ui.moss_ink else ui.rule);
        }
        if (hover and p.click) p.command = command;
    }

    fn panel(p: *const Pass, box: rl.Rectangle) void {
        if (p.font != null) {
            rl.drawRectangleRec(box, ui.pale);
            hud.panelBorder(box, 255);
        }
    }

    fn scrollbar(p: *Pass, bounds: rl.Rectangle, col: Column, current: f32) f32 {
        const height = col.y - col.start;
        const max = @max(0, height - bounds.height);
        const offset = @min(current, max);
        if (max == 0) return 0;
        const rail = R(bounds.x + bounds.width - 5, bounds.y, 5, bounds.height);
        const bar = @max(24, bounds.height * bounds.height / height);
        if (p.font != null) {
            rl.drawRectangleRec(rail, ui.soft_fill);
            rl.drawRectangleRec(R(rail.x, rail.y + offset / max * (bounds.height - bar), rail.width, bar), ui.moss_ink);
        }
        if (p.click and p.hit(hud.outset(rail, 2))) {
            return max * std.math.clamp((p.pointer.y - rail.y - bar / 2) / (rail.height - bar), 0, 1);
        }
        return offset;
    }
};

const Edit = struct {
    field: Field,
    bytes: std.BoundedArray(u8, script.max_text) = .{},
    cursor: usize,
    all: bool = false,

    fn init(field: Field, value: []const u8) Edit {
        return .{ .field = field, .bytes = std.BoundedArray(u8, script.max_text).fromSlice(value) catch unreachable, .cursor = value.len };
    }

    fn limit(e: Edit) usize {
        return switch (e.field.kind) {
            .name, .speaker, .title => script.Label.max,
            .prose => script.Prose.max,
            .choice => script.Caption.max,
            .background_top, .background_bottom => @typeInfo(ColorText).array.len,
        };
    }

    fn valid(e: *const Edit) bool {
        return !isBackground(e.field) or parseBackground(e.bytes.constSlice()) != null;
    }

    fn prev(e: *const Edit) usize {
        return @import("calc.zig").charStart(&e.bytes.buffer, e.cursor -| 1);
    }

    fn next(e: *const Edit) usize {
        if (e.cursor == e.bytes.len) return e.cursor;
        return @min(e.bytes.len, e.cursor + (std.unicode.utf8ByteSequenceLength(e.bytes.buffer[e.cursor]) catch 1));
    }

    fn remove(e: *Edit, from: usize, to: usize) void {
        if (e.all) {
            e.bytes.len = 0;
            e.cursor = 0;
            e.all = false;
        } else {
            std.mem.copyForwards(u8, e.bytes.buffer[from..], e.bytes.buffer[to..e.bytes.len]);
            e.bytes.len -= to - from;
            e.cursor = from;
        }
    }

    fn insert(e: *Edit, new: []const u8) void {
        if (e.all) e.remove(0, 0);
        if (e.bytes.len + new.len > e.limit()) return;
        std.mem.copyBackwards(u8, e.bytes.buffer[e.cursor + new.len .. e.bytes.len + new.len], e.bytes.buffer[e.cursor..e.bytes.len]);
        @memcpy(e.bytes.buffer[e.cursor..][0..new.len], new);
        e.bytes.len += new.len;
        e.cursor += new.len;
    }

    fn accept(e: *Edit, point: u21) void {
        if (!editor_input.printable(point) and !(point == '\n' and e.field.kind == .prose)) return;
        var bytes: [4]u8 = undefined;
        const length = std.unicode.utf8Encode(point, &bytes) catch return;
        e.insert(bytes[0..length]);
    }

    fn paste(e: *Edit, text: [*c]const u8) void {
        if (text == null) return;
        const utf8 = std.unicode.Utf8View.init(std.mem.span(text)) catch return;
        var chars = utf8.iterator();
        while (chars.nextCodepoint()) |cp| e.accept(cp);
    }

    fn update(e: *Edit, ctrl: bool) bool {
        if (pressed(.enter)) {
            if (ctrl or e.field.kind != .prose) return true;
            e.accept('\n');
        }
        if (ctrl and rl.isKeyPressed(.a)) e.all = true;
        if (ctrl and (rl.isKeyPressed(.c) or rl.isKeyPressed(.x))) {
            var buf: dialogue.TextBuffer = undefined;
            rl.setClipboardText(hud.copyText(&buf, e.bytes.constSlice()));
            if (rl.isKeyPressed(.x)) {
                e.all = true;
                e.remove(0, 0);
            }
        }
        if (ctrl and rl.isKeyPressed(.v)) e.paste(rl.cdef.GetClipboardText());
        if (pressed(.left)) {
            e.cursor = if (e.all) 0 else e.prev();
            e.all = false;
        }
        if (pressed(.right)) {
            e.cursor = if (e.all) e.bytes.len else e.next();
            e.all = false;
        }
        if (pressed(.home)) {
            e.cursor = 0;
            e.all = false;
        }
        if (pressed(.end)) {
            e.cursor = e.bytes.len;
            e.all = false;
        }
        if (pressed(.backspace)) e.remove(e.prev(), e.cursor);
        if (pressed(.delete)) e.remove(e.cursor, e.next());
        const typed = editor_input.Input.sampleTyped();
        var chars = std.unicode.Utf8View.initUnchecked(typed.constSlice()).iterator();
        while (chars.nextCodepoint()) |point| e.accept(point);
        return false;
    }

    fn paint(e: *const Edit, p: *Pass, l: Layout) void {
        const long = e.field.kind == .prose;
        const panel = l.modal(@min(700, l.bounds.width - 60), if (long) 398 else 196);
        p.panel(panel);
        p.text(switch (e.field.kind) {
            .name => "Edit name",
            .speaker => "Edit speaker name",
            .prose => "Edit dialogue text",
            .choice => "Edit response",
            .title => "Edit title",
            .background_top => "Top gradient color",
            .background_bottom => "Bottom gradient color",
        }, R(panel.x + 22, panel.y + 15, panel.width - 44, 38), 29, ui.pen);
        const field = R(panel.x + 22, panel.y + 63, panel.width - 44, if (long) 246 else 42);
        if (p.font != null) {
            const font = art.data;
            rl.drawRectangleRec(field, if (e.all) ui.active_row else ui.row_fill);
            rl.drawRectangleLinesEx(field, 1, ui.moss_ink);
            const size = 24;
            const value = e.bytes.constSlice();
            var rows: dialogue.WrappedRows = undefined;
            var lines = if (long) dialogue.wrap(font, value, size, field.width - 24, &rows) else rows[0..1];
            if (!long or lines.len == 0) {
                rows[0] = value;
                lines = rows[0..1];
            } else if (value[value.len - 1] == '\n') {
                rows[lines.len] = value[value.len..];
                lines = rows[0 .. lines.len + 1];
            }
            var active: usize = 0;
            for (lines, 0..) |line, i| {
                if (@intFromPtr(line.ptr) - @intFromPtr(value.ptr) > e.cursor) break;
                active = i;
            }
            p.clip(field);
            var buf: dialogue.TextBuffer = undefined;
            const first = active -| 7;
            for (lines[first..][0..@min(8, lines.len - first)], first..) |line, i| {
                const at = @intFromPtr(line.ptr) - @intFromPtr(value.ptr);
                const y = field.y + 8 + @as(f32, @floatFromInt(i - first)) * 28;
                const base = field.x + 10;
                const cursor_x = if (i == active) hud.width(font, hud.copyText(&buf, line[0..@min(line.len, e.cursor - at)]), size, 0) else 0;
                const x = if (long) base else base - @max(0, cursor_x - field.width + 22);
                ui.text(font, hud.copyText(&buf, line), x, y, size, ui.pen);
                if (i == active and !e.all) rl.drawRectangleRec(R(x + cursor_x + 1, y, 2, 26), ui.moss_ink);
            }
            p.unclip();
        }
        const footer = R(panel.x + 22, panel.y + panel.height - 54, panel.width - 44, row_height);
        const apply = comptime editor_input.Chord.hint(.{ .key = .enter }) ++ " Apply";
        const long_apply = comptime editor_input.Chord.hint(.{ .key = .enter, .ctrl = true }) ++ " Apply";
        const valid_text = e.valid();
        p.text(if (!valid_text) "Use #RRGGBB" else if (long) long_apply else apply, cell(footer, 2, 0), 18, if (valid_text) muted_ink else error_ink);
        p.button(cell(footer, 4, 2), "Cancel", .dismiss, false);
        p.button(cell(footer, 4, 3), "Apply", if (valid_text) .apply_text else null, true);
    }
};

const Seconds = @FieldType(script.Action, "seconds");
const color_format = "#{X:0>6}";
const ColorText = [std.fmt.count(color_format, .{std.math.maxInt(u24)})]u8;
const SecondsLabel = [std.fmt.count("{d} seconds", .{std.math.maxInt(Seconds)})]u8;
const SettleLabel = [std.fmt.count("{d} ms", .{std.math.maxInt(u16)})]u8;

fn secondsLabel(buffer: *SecondsLabel, seconds: Seconds) []const u8 {
    return std.fmt.bufPrint(buffer, "{d} seconds", .{seconds}) catch unreachable;
}

fn settleLabel(buffer: *SettleLabel, ms: u16) []const u8 {
    return if (ms == 0) "Immediate" else std.fmt.bufPrint(buffer, "{d} ms", .{ms}) catch unreachable;
}

fn pressed(key: rl.KeyboardKey) bool {
    return rl.isKeyPressed(key) or rl.isKeyPressedRepeat(key);
}

fn isBackground(field: Field) bool {
    return field.kind == .background_top or field.kind == .background_bottom;
}

fn parseBackground(input: []const u8) ?u24 {
    const digits = if (input.len > 0 and input[0] == '#') input[1..] else input;
    if (digits.len != 6) return null;
    for (digits) |digit| {
        if (!std.ascii.isHex(digit)) return null;
    }
    return std.fmt.parseInt(u24, digits, 16) catch null;
}

fn source(line: *const script.Line, field: Field, color: *ColorText) []const u8 {
    return switch (field.kind) {
        .name => line.name.items(),
        .speaker => line.speaker.items(),
        .prose => line.text.items(),
        .choice => line.choices.items()[field.index].text.items(),
        .background_top, .background_bottom => |kind| std.fmt.bufPrint(color, color_format, .{if (kind == .background_top) line.style().background_top else line.style().background_bottom}) catch unreachable,
        .title => unreachable,
    };
}

fn storeText(line: *script.Line, edit: *const Edit) void {
    const bytes = edit.bytes.constSlice();
    switch (edit.field.kind) {
        .name => line.name = script.label(bytes),
        .speaker => line.speaker = script.label(bytes),
        .prose => line.text = script.Prose.fromSlice(bytes) catch unreachable,
        .choice => line.choices.values.slice()[edit.field.index].text = script.Caption.fromSlice(bytes) catch unreachable,
        .background_top, .background_bottom => |kind| {
            var style = line.style();
            const color = parseBackground(bytes) orelse unreachable;
            if (kind == .background_top) style.background_top = color else style.background_bottom = color;
            line.setStyle(style);
        },
        .title => unreachable,
    }
}

fn triggerText(rule: *const script.Trigger, field: Field) []const u8 {
    return if (field.kind == .title) rule.actions.items()[field.index].text.items() else rule.name.items();
}

fn setTrigger(w: *const World, rule: *script.Trigger, pick: Pick, value: u32) void {
    switch (pick.kind) {
        .event => {
            rule.event = @enumFromInt(value);
            if (rule.event.oneShot()) rule.repeat = false;
        },
        .location => rule.location = Workspace.locationName(w, value),
        .edge => rule.edge = if (value == no_edge) null else @enumFromInt(value),
        .settle_time => rule.settle_ms = if (value == 0) null else @intCast(value),
        .action_location => {
            const action = &rule.actions.values.slice()[pick.index];
            action.location = Workspace.locationName(w, value);
            action.use_trigger_location = null;
        },
        .condition_kind => {
            const condition = &rule.conditions.values.slice()[pick.index];
            const kind: script.ConditionKind = @enumFromInt(value);
            if (condition.kind != kind) condition.* = .{ .kind = kind };
        },
        .condition_target => rule.conditions.values.slice()[pick.index].target = @intCast(value),
        .action_kind => {
            const action = &rule.actions.values.slice()[pick.index];
            const kind: script.ActionKind = @enumFromInt(value);
            if (action.kind != kind) action.* = .{ .kind = kind };
        },
        .action_target => rule.actions.values.slice()[pick.index].target = @intCast(value),
        .delay => rule.actions.values.slice()[pick.index].seconds = @intCast(value),
        .line, .portrait, .branch, .choice_branch, .choice_flag => unreachable,
    }
}

test "script paste preserves selected text when the clipboard has no usable text" {
    var e = Edit.init(.{ .kind = .prose }, "original");
    e.all = true;
    e.paste(null);
    e.paste("bad\xff");
    try std.testing.expect(e.all);
    try std.testing.expectEqualStrings("original", e.bytes.constSlice());
    e.paste("Café\r\nMire");
    try std.testing.expectEqualStrings("Café\nMire", e.bytes.constSlice());
}

test "reselecting a script kind preserves its settings" {
    var e = Editor.init(null);
    defer e.deinit();
    const flag = try e.map.script.addFlag();
    const trigger = try e.map.script.addTrigger();
    const rule = &e.map.script.triggers.items[0];
    try rule.conditions.values.append(.{ .kind = .flag_on, .target = flag });
    try rule.actions.values.append(.{ .kind = .wait, .seconds = 5 });
    var s = Workspace{ .page = .triggers, .selected = trigger };
    try s.apply(&e, .{ .pick = .{ .kind = .condition_kind } });
    try s.apply(&e, .{ .value = @intFromEnum(script.ConditionKind.flag_on) });
    try s.apply(&e, .{ .pick = .{ .kind = .action_kind } });
    try s.apply(&e, .{ .value = @intFromEnum(script.ActionKind.wait) });
    try std.testing.expectEqual(flag, e.map.script.triggers.items[0].conditions.items()[0].target);
    try std.testing.expectEqual(@as(u8, 5), e.map.script.triggers.items[0].actions.items()[0].seconds);
    try std.testing.expect(!e.dirty);
}

test "authoring a location conversation is undoable with the placement's rename" {
    const world = @import("world.zig");
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.map.add(.{ .kind = .location, .x = 3, .z = 0, .shape = .{ .w = 3, .d = 2 }, .location_name = world.boundedName("crossing") });
    e.select(id, false);
    var s = Workspace{};
    s.show(&e);
    try s.apply(&e, .add);
    try s.apply(&e, .add_choice);
    try s.apply(&e, .{ .pick = .{ .kind = .choice_branch } });
    try s.apply(&e, .new_branch);
    const root = s.selected;
    const child = s.line_id;
    try std.testing.expectEqual(child, e.map.script.line(root).?.choices.items()[0].next);
    try s.apply(&e, .link_trigger);
    try std.testing.expectEqualStrings("crossing", e.map.script.triggers.items[0].location.items());
    try e.editLocationName(id, "bridge");
    try std.testing.expectEqualStrings("bridge", e.map.script.triggers.items[0].location.items());
    _ = try e.undo();
    try std.testing.expectEqualStrings("crossing", e.map.at(id).?.location_name.constSlice());
    try std.testing.expectEqualStrings("crossing", e.map.script.triggers.items[0].location.items());
    _ = try e.undo();
    try std.testing.expectEqual(@as(usize, 0), e.map.script.triggers.items.len);
    _ = try e.redo();
    _ = try e.redo();
    try std.testing.expectEqualStrings("bridge", e.map.script.triggers.items[0].location.items());
}

test "the script workspace fits its controls at the minimum window size" {
    const view = hud.View.fromPixels(@import("menu.zig").min_window);
    const layout = Layout.init(view);
    try std.testing.expect(layout.right.width > 550);
    try std.testing.expect(layout.sidebar.height > row_height * 10);
    try std.testing.expect(layout.right.x + layout.right.width < view.w - frame_margin);
    try std.testing.expect(layout.right.y + layout.right.height < view.h - frame_margin);
}

test "portrait colors and lighting save per line and reset through undo" {
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{};
    s.show(&e);
    try s.apply(&e, .add);
    const first = s.line_id;
    try s.apply(&e, .{ .pick = .{ .kind = .portrait } });
    try s.apply(&e, .{ .value = @intFromEnum(script.Portrait.hero) });
    try s.apply(&e, .add_line);
    const second = s.line_id;

    s.edit = Edit.init(.{ .kind = .background_top }, "#281C6A");
    try std.testing.expect(s.edit.?.valid());
    try s.apply(&e, .apply_text);
    try s.apply(&e, .{ .portrait_light = .{ .field = .key_angle, .direction = 1 } });
    try s.apply(&e, .{ .portrait_light = .{ .field = .rim, .direction = -1 } });
    const styled = e.map.script.line(second).?.style();
    try std.testing.expectEqual(@as(u24, 0x281c6a), styled.background_top);
    try std.testing.expectEqual(@as(i16, -25), styled.key_angle);
    try std.testing.expectEqual(@as(u8, 90), styled.rim);
    try std.testing.expect(e.map.script.line(first).?.portrait_style == null);
    try std.testing.expect(!Edit.init(.{ .kind = .background_bottom }, "#24xxEE").valid());

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const world = @import("world.zig");
    try world.writeFile(&e.map, tmp.dir, "test_portraits.world");
    var loaded = try world.readFile(tmp.dir, "test_portraits.world");
    defer loaded.deinit();
    try std.testing.expectEqual(styled, loaded.script.line(second).?.style());
    try std.testing.expectEqual(script.PortraitStyle{}, loaded.script.line(first).?.style());

    try s.apply(&e, .reset_portrait);
    try std.testing.expect(e.map.script.line(second).?.portrait_style == null);
    _ = try e.undo();
    try std.testing.expectEqual(styled, e.map.script.line(second).?.style());
}

test "location links use the current name and the full placement ID" {
    const world = @import("world.zig");
    var e = Editor.init(null);
    defer e.deinit();
    e.map.next_id = 65_536;
    const id = try e.map.add(.{ .kind = .location, .x = 3, .z = 0, .shape = .{ .w = 3, .d = 2 }, .location_name = world.boundedName("crossing") });
    e.select(id, false);
    try e.editLocationName(id, "bridge");
    var s = Workspace{};
    s.show(&e);
    _ = try e.undo();
    try s.apply(&e, .add);
    try s.apply(&e, .link_trigger);
    try std.testing.expectEqualStrings("crossing", e.map.script.triggers.items[0].location.items());
    try e.editLocationName(id, "bridge");
    try s.apply(&e, .{ .pick = .{ .kind = .location } });
    try s.apply(&e, .{ .value = id });
    try std.testing.expectEqualStrings("bridge", e.map.script.triggers.items[0].location.items());
}
