const std = @import("std");
const rl = @import("raylib");
const ui = @import("editor_ui.zig");
const Hover = @import("editor_tip.zig").Hover;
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
const PickKind = enum {
    line,
    portrait,
    branch,
    choice_branch,
    choice_flag,
    event,
    location,
    edge,
    settle_time,
    action_location,
    condition_kind,
    condition_target,
    action_kind,
    action_target,
    delay,

    fn page(kind: PickKind) Page {
        return switch (kind) {
            .line, .portrait, .branch, .choice_branch, .choice_flag => .dialogue,
            .event, .location, .edge, .settle_time, .action_location, .condition_kind, .condition_target, .action_kind, .action_target, .delay => .triggers,
        };
    }

    fn onOtherPage(comptime kind: PickKind, comptime here: Page) noreturn {
        if (comptime kind.page() == here) @compileError(@tagName(kind) ++ " picks on " ++ @tagName(here) ++ " but has no handler there");
        unreachable;
    }
};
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

    fn tip(command: Command) ?[]const u8 {
        return switch (command) {
            .page => |page| switch (page) {
                .dialogue => "Write conversations and link responses to different lines.",
                .triggers => "Choose an event, check conditions and run actions in order.",
                .flags => "Remember choices or events so later triggers can check them.",
            },
            .preview => "Play the conversation from the selected line.",
            .link_trigger => "Create a trigger that opens this conversation when the hero interacts at a named location.",
            .add_line => "Copy the speaker and portrait. A line with no responses or destination will continue to the new line.",
            .new_branch => "Create a line and make it the destination of this link.",
            .add_choice => "The first response inherits the current destination. Each response can lead to a different line.",
            .remove_choice => "Remove this response. Its destination line stays in the conversation.",
            .remove_condition => "Remove this requirement from the trigger.",
            .remove_action => "Remove this step from the sequence.",
            .move_action => "Run this action one step earlier.",
            .repeat => "Allow another run on a fresh event. For an entry trigger, the hero must leave and enter again.",
            .hold_for_boulders => "Pause player control during this sequence. The hero can still move clear of falling boulders.",
            .priority => "Higher numbers run first when several triggers fire together. Ties follow list order.",
            .add_condition => "Every condition must be true for the trigger to start.",
            .add_action => "Actions run from top to bottom. A wait delays the steps that follow.",
            .reset_portrait => "Restore this line’s lighting and background colors. Keep the portrait model.",
            .pick => |pick| switch (pick.kind) {
                .line => "Switch the line you are editing. Conversation links stay unchanged.",
                .branch => "Choose the next line after this one, or end the conversation.",
                .choice_branch => "Choose where this response leads, or end the conversation.",
                .choice_flag => "Set a flag when the player chooses this response. Triggers can check it later.",
                .edge => "Only count crossings through this side of the boundary.",
                .settle_time => "The hero must stay on the new side for this long. Crossing back cancels the event.",
                .action_location => "Choose the named location linked to the boulders, even if the trigger fires elsewhere.",
                .delay => "Wait this many seconds before the next action.",
                else => null,
            },
            else => null,
        };
    }
};

fn eventTip(event: script.Event) ?[]const u8 {
    return switch (event) {
        .enter_location, .exit_location => "Use a named location or area. Limit crossings by edge or require time on the new side.",
        .interact => "Offer an interaction while the hero is inside and all conditions are met.",
        .conditions_match => "Fire when all conditions become true together. Add at least one condition.",
        .boulders_landed => "Wait for the boulders linked to a placed location to finish falling and rolling.",
        .chest_opened => "Check the position of the chest, regardless of which side the hero stands on.",
        .new_game, .first_movement, .map_start => null,
    };
}

fn actionTip(action: script.ActionKind) ?[]const u8 {
    return switch (action) {
        .open_dialog => "Start at the opening line of the chosen conversation.",
        .clear_equipment => "Remove gear, arrows and the memorized spell. The player must collect equipment to unlock it again.",
        .collapse_boulders => "Take over the fall from the usual entry event. Wait for the group to settle before continuing.",
        .face_boulders => "Turn the hero toward the center of the linked group.",
        .collect_chest_item => "Give the hero the contents of the chest that fired this trigger.",
        .show_title => "Show a temporary title. Area boundaries and names stay unchanged.",
        .wait => "Pause this sequence for the chosen number of seconds.",
        .set_flag, .clear_flag, .wake_hero => null,
    };
}

pub const Request = enum { none, save, playtest };

const frame_margin = 26;
const inset = 22;
const row_height = 34;
const gutter = 8;
const row_gap = 6;
const row_step = row_height + row_gap;
const wheel_scroll = row_step * 2;
const Size = ui.Size;
const scroll_bar = ui.Scrollbar{ .width = 10, .min_thumb = 24, .track_color = ui.soft_fill, .thumb_color = ui.moss_ink };
const remove_width = 38;
const remove_reserve = remove_width + gutter;
const modal_inset = 22;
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
    list_drag: ui.Scrollbar.Drag = .{},
    detail_drag: ui.Scrollbar.Drag = .{},
    reveal_added: ?enum { choice, action, condition } = null,
    pick_focus: ?ui.ListFocus = null,
    query: Edit = .{ .field = .{ .kind = .name }, .cursor = 0 },
    picker: ?Pick = null,
    edit: ?Edit = null,
    deletion: ?Id = null,
    preview: ?script.Runtime = null,
    portrait_settings: bool = false,
    notice: ?[:0]const u8 = null,

    pub const Modal = enum { edit, deletion, picker };

    pub fn modal(s: *const Workspace) ?Modal {
        if (s.edit != null) return .edit;
        if (s.deletion != null) return .deletion;
        if (s.picker != null) return .picker;
        return null;
    }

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

    fn selectedTrigger(s: *const Workspace, data: *const script.Script) *const script.Trigger {
        return script.Script.find(data.triggers.items, s.selected).?;
    }

    fn normalize(s: *Workspace, data: *const script.Script) void {
        switch (s.page) {
            .dialogue => {
                if (!data.isDialog(s.selected)) {
                    s.selected = 0;
                    for (data.lines.items) |*line| if (line.opens()) {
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
            var preview = frame;
            preview.menu = frame.menu.editorList();
            dialogue.update(rt, &w.script, preview, size, dt, true);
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
            if (keys.contains(.save)) {
                s.notice = null;
                return .save;
            }
            if (keys.contains(.playtest)) return .playtest;
            const redo = keys.contains(.redo);
            const undo = keys.contains(.undo);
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
        var pass = Pass{ .view = view, .pointer = pointer, .click = frame.menu.mouse_pressed, .menu = frame.menu, .wheel = wheel };
        s.normalize(&w.script);
        if (s.picker) |pick| {
            if (pick.searchable()) {
                const before = s.query.bytes;
                _ = s.query.update(control.ctrlDown());
                if (!std.mem.eql(u8, before.constSlice(), s.query.bytes.constSlice())) s.pick_focus = null;
            }
            const editing = pick.searchable() and s.query.bytes.len != 0;
            pass.nav = .{
                .menu = frame.menu.editorList(),
                .dt = dt,
                .wheel = wheel,
                .home = !editing and rl.isKeyPressed(.home),
                .end = !editing and rl.isKeyPressed(.end),
            };
            const nav = pass.nav.?;
            if (!pass.click and !(s.pick_focus != null and s.pick_focus.?.drag.grab != null) and !nav.menu.confirm and !nav.home and !nav.end and wheel == 0 and
                !nav.menu.up and !nav.menu.down and !nav.menu.up_held and !nav.menu.down_held)
            {
                if (s.pick_focus) |*focus| focus.repeat = .{};
                return .none;
            }
            s.paintPicker(w, &pass, l, pick);
        } else {
            if (s.edit == null and s.deletion == null) {
                if (rl.checkCollisionPointRec(pointer, l.left)) s.list_scroll = @max(0, s.list_scroll - wheel * wheel_scroll);
                if (rl.checkCollisionPointRec(pointer, l.right)) s.detail_scroll = @max(0, s.detail_scroll - wheel * wheel_scroll);
            }
            if (!pass.click and wheel == 0 and s.list_drag.grab == null and s.detail_drag.grab == null and
                !(s.edit != null and s.edit.?.scroll.drag.grab != null)) return .none;
            s.paint(w, &pass, null);
        }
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
            .triggers => triggerText(s.selectedTrigger(data), field),
            .flags => script.Script.find(data.flags.items, s.selected).?.name.items(),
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
                s.pick_focus = null;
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
                    const previous = script.Script.find(next.lines.items, s.line_id).?;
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
                    const line = script.Script.find(next.lines.items, s.line_id).?;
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
                            .line => unreachable,
                            inline else => |kind| PickKind.onOtherPage(kind, .dialogue),
                        },
                        else => unreachable,
                    }
                }
            },
            .triggers => {
                const rule = script.Script.find(next.triggers.items, id).?;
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
            .flags => script.Script.find(next.flags.items, id).?.name = script.label(s.edit.?.bytes.constSlice()),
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
        s.reveal_added = switch (command) {
            .add_choice => .choice,
            .add_condition => .condition,
            .add_action => .action,
            else => null,
        };
        s.normalize(&e.map.script);
    }

    pub fn draw(s: *Workspace, e: *const Editor, font: rl.Font, viewer: *Viewer, looks: Looks, pad: bool, hover: *Hover) void {
        const w = &e.map;
        if (s.preview) |*rt| return dialogue.draw(rt, &w.script, viewer, looks, font, pad, true);
        const current = if (s.page == .dialogue) w.script.line(s.line_id) else null;
        const image = if (current) |line| viewer.portrait(line.portrait, looks, line.style()) catch null else null;
        const view = hud.View.begin();
        var pass = Pass{ .view = view, .pointer = view.toView(rl.getMousePosition()), .font = font, .pad = pad, .editor = e, .tips = hover };
        s.paint(w, &pass, image);
        rl.endMode2D();
    }

    fn paint(s: *Workspace, w: *const World, p: *Pass, portrait: ?rl.Texture2D) void {
        const l = Layout.init(p.view);
        const data = &w.script;
        const covered = s.modal() != null;
        const click = p.click;
        p.click = click and !covered;
        p.blocked = covered;
        if (p.font != null) {
            ui.dim(p.view);
            ui.surfacePanel(l.bounds);
            rl.drawRectangleRec(R(l.bounds.x + 8, l.bounds.y + 8, l.bounds.width - 16, 93), ui.forest);
            rl.drawRectangleRec(R(l.left.x + l.left.width + 12, l.left.y, 1, l.left.height), ui.rule);
        }
        const header = l.bounds.x + inset;
        p.text(if (p.editor != null and p.editor.?.dirty) "Map Script  *" else "Map Script", R(header, l.bounds.y + 16, 240, 33), Size.title, ui.pen);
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
                for (data.lines.items) |*line| count += @intFromBool(line.opens());
                break :dialog_count count;
            },
            .triggers => data.triggers.items.len,
            .flags => data.flags.items.len,
        };
        s.list_scroll = p.scrollbar(l.sidebar, @as(f32, @floatFromInt(count)) * row_step, s.list_scroll, &s.list_drag);
        p.clip(l.sidebar);
        var list = Column.init(l.sidebar, s.list_scroll);
        switch (s.page) {
            .dialogue => for (data.lines.items) |*line| {
                if (line.opens()) p.button(list.row(), dialogLabel(line), .{ .select = line.id }, s.selected == line.id);
            },
            .triggers => for (data.triggers.items) |*rule| {
                p.button(list.row(), triggerLabel(rule), .{ .select = rule.id }, s.selected == rule.id);
            },
            .flags => for (data.flags.items) |*flag| {
                p.button(list.row(), flagLabel(flag), .{ .select = flag.id }, s.selected == flag.id);
            },
        }
        p.unclip();
        var measure = Pass{ .view = p.view, .pointer = .zero(), .blocked = true };
        var content = Column.init(l.right, 0);
        s.paintDetails(w, &measure, &content, null);
        if (s.reveal_added != null) {
            s.detail_scroll = @max(s.detail_scroll, content.reveal_bottom - l.right.y - l.right.height);
            s.reveal_added = null;
        }
        s.detail_scroll = p.scrollbar(l.right, content.y - l.right.y, s.detail_scroll, &s.detail_drag);
        p.clip(l.right);
        var details = Column.init(l.right, s.detail_scroll);
        s.paintDetails(w, p, &details, portrait);
        p.unclip();
        const bottom = R(header, l.bounds.y + l.bounds.height - 43, l.bounds.width - inset * 2, 28);
        if (p.font != null) rl.drawRectangleRec(R(bottom.x, bottom.y - 5, bottom.width, 1), ui.rule);
        if (!covered) {
            const opacity = if (p.editor) |e| e.messageOpacity() else 0;
            if (s.notice) |notice| {
                p.text(notice, bottom, Size.small, ui.warn);
            } else if (opacity > 0) {
                p.text(p.editor.?.message.constSlice(), bottom, Size.body, ui.pen.fade(opacity));
            } else if (p.font != null) {
                var row = hud.CommandRow{ .pad = p.pad };
                row.bind(control.bindings.back, "Back");
                if (!p.pad) {
                    row.add(comptime ui.keyHint(.save, .title));
                    row.add(comptime ui.keyHint(.playtest, .title));
                    if (p.editor) |e| {
                        if (e.canUndo()) row.add(comptime ui.keyHint(.undo, .title));
                        if (e.canRedo()) row.add(comptime ui.keyHint(.redo, .title));
                    }
                }
                row.draw(bottom, ui.muted);
            }
        }
        p.click = click and covered;
        p.blocked = false;
        if (covered and p.font != null) ui.dim(p.view);
        if (s.picker) |pick| s.paintPicker(w, p, l, pick);
        if (s.edit) |*edit| edit.paint(p, l);
        if (s.deletion != null) {
            const panel = l.modal(510, 246);
            const item = switch (s.page) {
                .dialogue => if (s.deletion == s.selected) dialogLabel(data.line(s.selected).?) else lineLabel(data.line(s.deletion.?).?),
                .triggers => triggerLabel(s.selectedTrigger(data)),
                .flags => flagName(data, s.selected, untitled_flag),
            };
            p.panel(panel);
            p.text(switch (s.page) {
                .dialogue => if (s.deletion == s.selected) "Delete conversation?" else "Delete line?",
                .triggers => "Delete trigger?",
                .flags => "Delete flag?",
            }, modalRow(panel, 20, 42), Size.title, ui.pen);
            p.text(item, modalRow(panel, 63, 30), Size.subject, ui.chosen);
            const warning = if (s.page == .triggers) "You can undo this change." else if (s.page == .dialogue and s.deletion == s.selected) "All lines and links will be removed. You can undo this." else "Links to this item will be cleared. You can undo this.";
            p.text(warning, modalRow(panel, 102, 28), Size.button, ui.muted);
            const row = modalRow(panel, 151, row_height);
            p.button(cell(row, 2, 0), "Cancel", .cancel_delete, true);
            p.button(cell(row, 2, 1), "Delete", .confirm_delete, false);
            if (p.font != null) hud.CommandRow.single(modalRow(panel, 194, row_height), control.bindings.back.with(p.pad, "Cancel"), ui.muted);
        }
    }

    fn paintDetails(s: *const Workspace, w: *const World, p: *Pass, details: *Column, portrait: ?rl.Texture2D) void {
        const data = &w.script;
        if (s.selected == 0) {
            p.text(switch (s.page) {
                .dialogue => "Write a conversation",
                .triggers => "Connect an event to an action",
                .flags => "Remember what the player did",
            }, details.take(36), Size.headline, ui.pen);
            p.text(switch (s.page) {
                .dialogue => "Add a conversation to write its first line and choose a portrait.",
                .triggers => "Add a trigger to make something happen in play.",
                .flags => "Add a flag to record a response and check it in a trigger.",
            }, details.row(), Size.value, ui.muted);
        } else switch (s.page) {
            .dialogue => s.paintLine(data, p, details, portrait),
            .triggers => s.paintTrigger(w, p, details),
            .flags => {
                const flag = script.Script.find(data.flags.items, s.selected).?;
                details.title(p, "Flag");
                details.field(p, "Name", named(flag.name.items(), "Name this flag"), .{ .text = .{ .kind = .name } });
                p.text("Use this flag in a response or a trigger action.", details.row(), Size.body, ui.muted);
                p.button(details.take(34), "Delete flag", .delete, false);
            },
        }
    }

    fn paintLine(s: *const Workspace, data: *const script.Script, p: *Pass, col: *Column, portrait: ?rl.Texture2D) void {
        const line = data.line(s.line_id).?;
        const root = line.opens();
        const header = col.row();
        p.text(if (root) "Opening line" else "Dialogue line", cell(header, 2, 0), Size.title, ui.pen);
        p.button(cell(header, 4, 2), "Preview", .preview, true);
        p.button(cell(header, 4, 3), "Add trigger", .link_trigger, false);
        const nav = col.row();
        const chooser = cell(nav, 3, 0);
        p.button(R(chooser.x, chooser.y, chooser.width * 2 + gutter, chooser.height), lineLabel(line), .{ .pick = .{ .kind = .line } }, false);
        p.button(cell(nav, 3, 2), "+ Line", if (data.full(.dialog_line)) null else .add_line, false);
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
            p.text("None", R(picture.x + 13, picture.y + 22, 48, 24), Size.caption, ui.muted);
        }
        const picture_inset = picture_size + 14;
        const fields = R(portrait_row.x + picture_inset, portrait_row.y + 1, portrait_row.width - picture_inset, row_height);
        p.text("Speaker", R(fields.x, fields.y, 78, fields.height), Size.body, ui.pen);
        p.button(R(fields.x + 84, fields.y, fields.width - 84, fields.height), named(line.speaker.items(), "Unnamed"), .{ .text = .{ .kind = .speaker } }, false);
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
            p.button(cell(colors, 2, 0), std.fmt.bufPrint(&top, "Top  " ++ color_format, .{style.background_top}) catch unreachable, .{ .text = .{ .kind = .background_top } }, false);
            p.button(cell(colors, 2, 1), std.fmt.bufPrint(&bottom, "Bottom  " ++ color_format, .{style.background_bottom}) catch unreachable, .{ .text = .{ .kind = .background_bottom } }, false);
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
        p.text("Dialogue text", R(prose.x + 12, prose.y + 7, prose.width - 24, 20), Size.tab, ui.muted);
        const body = R(prose.x + 12, prose.y + 30, prose.width - 24, 68);
        if (line.text.items().len > 0) {
            p.paragraph(body, line.text.items(), Size.value, 3);
        } else {
            p.text("Write line", R(body.x, body.y, body.width, 25), Size.value, ui.pen);
        }
        col.gap(4);
        if (line.choices.items().len == 0) {
            col.field(p, "Continue to", lineName(data, line.next), .{ .pick = .{ .kind = .branch } });
        }
        const choices_title = col.row();
        p.text("Responses", cell(choices_title, 2, 0), Size.subheading, ui.pen);
        p.button(cell(choices_title, 3, 2), "+ Response", if (line.choices.full()) null else .add_choice, false);
        for (line.choices.items(), 0..) |*choice, i| {
            const row = col.row();
            const fields_width = row.width - remove_reserve;
            p.button(R(row.x, row.y, fields_width, row.height), named(choice.text.items(), "Write response"), .{ .text = .{ .kind = .choice, .index = i } }, false);
            removeButton(p, row, .{ .remove_choice = i });
            const links = col.row();
            var target: [96]u8 = undefined;
            var flag: [96]u8 = undefined;
            const target_label = std.fmt.bufPrint(&target, "Go to  /  {s}", .{lineName(data, choice.next)}) catch unreachable;
            const flag_label = std.fmt.bufPrint(&flag, "Set flag  /  {s}", .{flagName(data, choice.set_flag, "None")}) catch unreachable;
            p.button(cell(links, 2, 0), target_label, .{ .pick = .{ .kind = .choice_branch, .index = i } }, false);
            p.button(cell(links, 2, 1), flag_label, .{ .pick = .{ .kind = .choice_flag, .index = i } }, false);
            col.gap(7);
        }
        if (s.reveal_added == .choice) col.reveal_bottom = col.y;
        if (line.choices.items().len == 0) p.text("Add responses to let the player choose a path.", col.row(), Size.small, ui.muted);
        const footer = col.row();
        p.button(cell(footer, 2, 0), if (root) "Delete conversation" else "Delete line", if (root) .delete else .delete_line, false);
    }

    fn paintTrigger(s: *const Workspace, w: *const World, p: *Pass, col: *Column) void {
        const data = &w.script;
        const rule = s.selectedTrigger(data);
        col.title(p, "Trigger");
        col.field(p, "Name", named(rule.name.items(), "Name this trigger"), .{ .text = .{ .kind = .name } });
        const event_row = col.fieldRow(p, "When", event_names.get(rule.event), .{ .pick = .{ .kind = .event } });
        p.help(event_row, eventTip(rule.event));
        if (rule.event.usesLocation()) {
            col.field(p, "Location", named(rule.location.items(), "Choose a named location"), .{ .pick = .{ .kind = .location } });
            if (rule.eventLocationId(w) == null) p.text(
                if (rule.location.items().len == 0) "Name a location in the map editor, then choose it here." else "Location missing. Choose another location.",
                col.row(),
                Size.small,
                ui.warn,
            );
        }
        if (rule.event.hasLocationBoundary()) {
            const edge_label = if (rule.event == .enter_location) "From edge" else "Through edge";
            col.field(p, edge_label, if (rule.edge) |edge| edge_names.get(edge) else any_edge, .{ .pick = .{ .kind = .edge } });
            var time: SettleLabel = undefined;
            col.field(p, "Settle time", settleLabel(&time, rule.settle_ms orelse 0), .{ .pick = .{ .kind = .settle_time } });
        }
        const options = col.row();
        p.toggle(cell(options, 3, 0), "Enabled", .enable, rule.enabled);
        if (rule.event.oneShot()) {
            p.text("Runs once", cell(options, 3, 1), Size.body, ui.muted);
        } else p.toggle(cell(options, 3, 1), "Repeat", .repeat, rule.repeat);
        p.toggle(cell(options, 3, 2), "Hold hero", .hold_for_boulders, rule.hold_for_boulders);
        const priority = col.row();
        p.help(priority, (Command{ .priority = 1 }).tip());
        const rank = cell(priority, 2, 1);
        var name: [32]u8 = undefined;
        const label = std.fmt.bufPrint(&name, "Priority  {d}", .{rule.priority}) catch unreachable;
        p.text(label, cell(priority, 2, 0), Size.button, ui.pen);
        p.button(cell(rank, 2, 0), "−", .{ .priority = -1 }, false);
        p.button(cell(rank, 2, 1), "+", .{ .priority = 1 }, false);
        col.section(p, "All conditions", "+ Condition", if (rule.conditions.full()) null else .add_condition);
        for (rule.conditions.items(), 0..) |condition, i| {
            const row = col.row();
            const fields = R(row.x, row.y, row.width - remove_reserve, row.height);
            p.button(cell(fields, 2, 0), condition_names.get(condition.kind), .{ .pick = .{ .kind = .condition_kind, .index = i } }, false);
            const target_name = targetName(data, condition.kind.targetKind(), condition.target);
            p.button(cell(fields, 2, 1), target_name, .{ .pick = .{ .kind = .condition_target, .index = i } }, false);
            removeButton(p, row, .{ .remove_condition = i });
        }
        if (s.reveal_added == .condition) col.reveal_bottom = col.y;
        if (rule.conditions.items().len == 0 and rule.event == .conditions_match) p.text("Add a condition for this event to fire.", col.row(), Size.small, ui.warn);
        col.section(p, "Then do", "+ Action", if (rule.actions.full()) null else .add_action);
        for (rule.actions.items(), 0..) |action, i| {
            const row = col.row();
            const fields = R(row.x, row.y, row.width - (action_buttons_width + gutter), row.height);
            p.button(cell(fields, 2, 0), action_names.get(action.kind), .{ .pick = .{ .kind = .action_kind, .index = i } }, false);
            p.help(cell(fields, 2, 0), actionTip(action.kind));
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
            removeButton(p, row, .{ .remove_action = i });
        }
        if (s.reveal_added == .action) col.reveal_bottom = col.y;
        if (rule.actions.items().len == 0) p.text("Add an action to make this trigger do something.", col.row(), Size.small, ui.muted);
        p.button(cell(col.row(), 2, 0), "Delete trigger", .delete, false);
    }

    fn currentValue(s: *const Workspace, w: *const World, pick: Pick) ?u32 {
        const data = &w.script;
        switch (pick.kind.page()) {
            .dialogue => {
                const line = data.line(s.line_id).?;
                return switch (pick.kind) {
                    .line => line.id,
                    .portrait => @intFromEnum(line.portrait),
                    .branch => line.next,
                    .choice_branch => line.choices.items()[pick.index].next,
                    .choice_flag => line.choices.items()[pick.index].set_flag,
                    inline else => |kind| PickKind.onOtherPage(kind, .dialogue),
                };
            },
            .triggers => {
                const rule = s.selectedTrigger(data);
                return switch (pick.kind) {
                    .event => @intFromEnum(rule.event),
                    .edge => if (rule.edge) |edge| @intFromEnum(edge) else no_edge,
                    .settle_time => rule.settle_ms orelse 0,
                    .condition_kind => @intFromEnum(rule.conditions.items()[pick.index].kind),
                    .condition_target => rule.conditions.items()[pick.index].target,
                    .action_kind => @intFromEnum(rule.actions.items()[pick.index].kind),
                    .action_target => rule.actions.items()[pick.index].target,
                    .delay => rule.actions.items()[pick.index].seconds,
                    .location => rule.eventLocationId(w),
                    .action_location => blk: {
                        const action = &rule.actions.items()[pick.index];
                        const spot = w.namedLocation(action.boulderLocation(rule)) orelse return null;
                        break :blk if (action.location.items().len == 0) trigger_location else spot.id;
                    },
                    inline else => |kind| PickKind.onOtherPage(kind, .triggers),
                };
            },
            .flags => unreachable,
        }
    }

    fn paintPicker(s: *Workspace, w: *const World, p: *Pass, l: Layout, pick: Pick) void {
        const data = &w.script;
        const panel = l.modal(454, @min(520, l.bounds.height - 56));
        p.panel(panel);
        p.text(pickTitle(pick.kind), R(panel.x + 20, panel.y + 16, panel.width - 100, row_height), Size.subheading, ui.pen);
        p.button(R(panel.x + panel.width - 90, panel.y + 16, 70, row_height), "Close", .dismiss, false);
        const branch = pick.kind == .branch or pick.kind == .choice_branch;
        const search_height: f32 = if (pick.searchable()) row_step else 0;
        const footer = R(panel.x + 20, panel.y + panel.height - 48, panel.width - 40, row_height);
        const top = panel.y + 64 + search_height;
        const room = footer.y - top - (if (branch) @as(f32, row_step) else 0);
        const rows: usize = @intFromFloat(@floor(room / row_step));
        const first = R(footer.x, top, footer.width, row_height);
        const last = ui.stack(first, row_step, rows - 1);
        const query = if (pick.searchable()) s.query.bytes.constSlice() else "";
        if (pick.searchable()) {
            const search = R(first.x + 62, first.y - row_step, first.width - 62, row_height);
            p.text("Filter", R(first.x, search.y, 56, row_height), Size.body, ui.pen);
            s.query.paintInput(p, search, Size.body);
        }
        if (branch) p.button(ui.stack(first, row_step, rows), "+ New line and link", if (data.full(.dialog_line)) null else .new_branch, false);
        var options = ChoiceList{};
        const delays = [_]Seconds{ 0, 1, 2, 3, 4, 5, 6, 8, 10, 15, 20, 30 };
        var seconds: [delays.len + 1]SecondsLabel = undefined;
        const settle_times = [_]u16{ 0, 250, 500, 750, 1000, 1500, 2000 };
        var settle_labels: [settle_times.len + 1]SettleLabel = undefined;
        const current = s.currentValue(w, pick);
        switch (pick.kind) {
            .line, .branch, .choice_branch => {
                if (pick.kind != .line) options.add(0, end_conversation);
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
            .settle_time => options.addTimes(settle_times, current.?, &settle_labels, settleLabel),
            .condition_kind => options.addEnum(script.ConditionKind, condition_names),
            .action_kind => options.addEnum(script.ActionKind, action_names),
            .choice_flag => {
                options.add(0, "No flag");
                options.flags(data);
            },
            .condition_target => options.addTargets(data, s.selectedTrigger(data).conditions.items()[pick.index].kind.targetKind()),
            .action_target => options.addTargets(data, s.selectedTrigger(data).actions.items()[pick.index].kind.targetKind()),
            .location, .action_location => {
                const rule = s.selectedTrigger(data);
                if (pick.kind == .action_location and w.namedLocation(rule.locationName()) != null) {
                    options.add(trigger_location, "Use trigger location");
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
            .delay => options.addTimes(delays, current.?, &seconds, secondsLabel),
        }
        const matches = options.filter(query);
        if (p.font != null) {
            const commands = ui.listCommands(p.pad, if (matches.len > 0) "Choose" else null);
            commands.draw(R(footer.x, footer.y, footer.width - 88, footer.height), ui.muted);
        }
        if (matches.len == 0) {
            p.text(if (options.items.len != 0)
                "No matches. Try a shorter filter."
            else if (pick.kind == .location or pick.kind == .action_location)
                "Name a location in the map editor first."
            else
                "Create an item in its Script tab first.", first, Size.body, ui.muted);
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
            var row = ui.stack(first, row_step, i);
            if (matches.len > rows) row.width -= 12;
            const focused = focus.first + i == focus.index;
            if (p.click and p.hit(row)) p.command = .{ .value = item.value };
            if (p.font == null) continue;
            p.help(row, switch (pick.kind) {
                .event => eventTip(@enumFromInt(item.value)),
                .action_kind => actionTip(@enumFromInt(item.value)),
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
            var buf: [128]u8 = undefined;
            const total = ui.listCount(&buf, focus.*, matches.len);
            ui.textRight(art.data, total, footer, 0, ui.middleY(footer, Size.small), Size.small, ui.moss_ink);
        }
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
// No placement has this ID, so the picker can offer the trigger's own location beside real ones.
const trigger_location = world_map.unplaced_id;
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

const end_conversation = "End conversation";
const untitled_flag = "Untitled flag";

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
    return named(flag.name.items(), untitled_flag);
}

fn triggerLabel(rule: *const script.Trigger) []const u8 {
    return named(rule.name.items(), "Untitled trigger");
}

fn lineName(data: *const script.Script, id: Id) []const u8 {
    const line = data.line(id) orelse return end_conversation;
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

    fn addTargets(list: *ChoiceList, data: *const script.Script, kind: script.TargetKind) void {
        switch (kind) {
            .dialog => list.dialogs(data),
            .flag => list.flags(data),
            .none => {},
        }
    }

    fn dialogs(list: *ChoiceList, data: *const script.Script) void {
        for (data.lines.items) |*line| if (line.opens()) list.add(line.id, dialogLabel(line));
    }

    fn flags(list: *ChoiceList, data: *const script.Script) void {
        for (data.flags.items) |*flag| list.add(flag.id, flagLabel(flag));
    }
};

fn cell(row: rl.Rectangle, n: usize, i: usize) rl.Rectangle {
    return ui.cell(row, gutter, n, i);
}

fn removeButton(p: *Pass, row: rl.Rectangle, command: Command) void {
    p.button(R(row.x + row.width - remove_width, row.y, remove_width, row.height), "×", command, false);
}

fn modalRow(panel: rl.Rectangle, y: f32, height: f32) rl.Rectangle {
    return R(panel.x + modal_inset, panel.y + y, panel.width - 2 * modal_inset, height);
}

fn portraitLight(p: *Pass, row: rl.Rectangle, field: PortraitLight, value: i16) void {
    p.help(row, switch (field) {
        .key_angle => "Move the main light around the portrait.",
        .key => "Set the brightness of the main light.",
        .fill => "Lighten the shadows on the side facing away from the main light.",
        .rim => "Light the silhouette from behind to separate it from the background.",
    });
    const button_width: f32 = 36;
    const limits = field.limits();
    var buffer: [40]u8 = undefined;
    const label = std.fmt.bufPrint(&buffer, "{s}  {d}{s}", .{ field.label(), value, if (field == .key_angle) "°" else "%" }) catch unreachable;
    p.text(label, R(row.x, row.y, row.width - 2 * (button_width + gutter), row.height), Size.small, ui.pen);
    const right = row.x + row.width;
    p.button(R(right - 2 * button_width - gutter, row.y, button_width, row.height), ui.stepLabel(false), if (value > limits.low) .{ .portrait_light = .{ .field = field, .direction = -1 } } else null, false);
    p.button(R(right - button_width, row.y, button_width, row.height), ui.stepLabel(true), if (value < limits.high) .{ .portrait_light = .{ .field = field, .direction = 1 } } else null, false);
}

const Column = struct {
    bounds: rl.Rectangle,
    y: f32,
    reveal_bottom: f32 = 0,

    fn init(bounds: rl.Rectangle, offset: f32) Column {
        return .{ .bounds = bounds, .y = bounds.y - offset };
    }

    fn take(col: *Column, height: f32) rl.Rectangle {
        const box = R(col.bounds.x, col.y, col.bounds.width - scroll_bar.width - 4, height);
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
        p.text(value, col.row(), Size.title, ui.pen);
    }

    fn section(col: *Column, p: *Pass, value: []const u8, add: []const u8, action: ?Command) void {
        col.gap(6);
        const box = col.row();
        p.text(value, cell(box, 2, 0), Size.subheading, ui.pen);
        p.button(cell(box, 3, 2), add, action, false);
    }

    fn field(col: *Column, p: *Pass, label: []const u8, value: []const u8, command: Command) void {
        _ = col.fieldRow(p, label, value, command);
    }

    fn fieldRow(col: *Column, p: *Pass, label: []const u8, value: []const u8, command: Command) rl.Rectangle {
        const box = col.row();
        p.help(box, command.tip());
        p.text(label, cell(box, 3, 0), Size.button, ui.pen);
        const selection = cell(box, 3, 1);
        p.button(R(selection.x, selection.y, selection.width * 2 + gutter, selection.height), value, command, false);
        return box;
    }
};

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
    try std.testing.expectEqualStrings(Command.tip(.preview).?, h.message.constSlice());
    try std.testing.expect(pass.command == null);
}

const Pass = struct {
    view: hud.View,
    menu: ?control.MenuInput = null,
    wheel: f32 = 0,
    tips: ?*Hover = null,
    pointer: rl.Vector2,
    click: bool = false,
    nav: ?ui.Navigation = null,
    blocked: bool = false,
    pad: bool = false,
    editor: ?*const Editor = null,
    font: ?rl.Font = null,
    command: ?Command = null,
    clip_box: ?rl.Rectangle = null,

    fn visible(p: *const Pass, box: rl.Rectangle) bool {
        return if (p.clip_box) |bounds| rl.checkCollisionRecs(box, bounds) else true;
    }

    fn hit(p: *const Pass, box: rl.Rectangle) bool {
        return !p.blocked and rl.checkCollisionPointRec(p.pointer, box) and
            (p.clip_box == null or rl.checkCollisionPointRec(p.pointer, p.clip_box.?));
    }

    fn help(p: *const Pass, box: rl.Rectangle, message: ?[]const u8) void {
        const tips = p.tips orelse return;
        if (p.hit(box)) tips.offer(box, message);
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
        const font = if (size >= Size.subheading) heading else art.data;
        var buf: dialogue.TextBuffer = undefined;
        const shown = ui.fitName(font, &buf, value, box.width, @min(Size.small, size));
        if (!std.mem.eql(u8, shown, value)) p.help(box, value);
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
        if (hover) p.help(box, command.?.tip());
        if (hover and p.click) p.command = command;
        const kind: ?ui.FieldKind = if (command) |op| switch (op) {
            .pick => .pick,
            .text => .edit,
            else => null,
        } else null;
        if (kind) |field| {
            if (p.font != null) ui.fieldFrame(box, field, hover);
            p.text(value, R(box.x + ui.field_inset, box.y, box.width - ui.field_reserve, box.height), Size.button, ui.pen);
            return;
        }
        const active = selected and command != null;
        if (p.font != null) {
            rl.drawRectangleRec(box, if (active) ui.chosen else if (hover) ui.active_row else if (command == null) ui.tile else ui.row_fill);
            if (hover) rl.drawRectangleLinesEx(box, 2, if (active) ui.forest else ui.moss_ink);
        }
        p.text(value, R(box.x + 9, box.y, box.width - 18, box.height), Size.button, if (active) ui.forest else if (command != null) ui.pen else ui.muted);
    }

    fn toggle(p: *Pass, box: rl.Rectangle, label: []const u8, command: Command, on: bool) void {
        if (!p.visible(box)) return;
        p.help(box, command.tip());
        const hover = p.hit(box);
        if (hover and p.click) p.command = command;
        if (p.font == null) return;
        rl.drawRectangleRec(box, if (hover) ui.active_row else ui.row_fill);
        if (hover) rl.drawRectangleLinesEx(box, 2, ui.moss_ink);
        const track = R(box.x + box.width - 48, ui.middleY(box, 20), 38, 20);
        rl.drawRectangleRec(track, if (on) ui.moss_ink else ui.forest);
        if (!on) rl.drawRectangleLinesEx(track, 2, ui.muted);
        hud.rect(track.x + (if (on) @as(f32, 21) else 3), track.y + 3, 14, 14, if (on) ui.forest else ui.muted);
        p.text(label, R(box.x + 10, box.y, box.width - 66, box.height), Size.button, ui.pen);
    }

    fn card(p: *Pass, box: rl.Rectangle, command: Command) void {
        if (!p.visible(box)) return;
        const hover = p.hit(box);
        if (p.font != null) ui.fieldFrame(box, .edit, hover);
        if (hover and p.click) p.command = command;
    }

    fn panel(p: *const Pass, box: rl.Rectangle) void {
        if (p.font != null) ui.surfacePanel(box);
    }

    fn scrollbar(p: *Pass, bounds: rl.Rectangle, height: f32, current: f32, drag: *ui.Scrollbar.Drag) f32 {
        const max = @max(0, height - bounds.height);
        if (max == 0) {
            drag.* = .{};
            return 0;
        }
        const offset = std.math.clamp(current, 0, max);
        const rail = scroll_bar.rail(bounds.x + bounds.width, bounds.y, bounds.height);
        const bar = scroll_bar.thumb(bounds.height, bounds.height, height);
        if (p.font != null) scroll_bar.draw(rail, bar, offset, max);
        if (!p.blocked) if (p.menu) |menu| {
            if (drag.update(p.pointer, menu, rail, bar, offset / max)) |t| return max * t;
        };
        return offset;
    }
};

const Edit = struct {
    field: Field,
    bytes: std.BoundedArray(u8, script.max_text) = .{},
    cursor: usize,
    all: bool = false,
    scroll: ui.ListFocus = .{},
    line_count: usize = 1,
    follow: bool = true,

    const visible_lines = 8;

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

    fn insert(e: *Edit, new: []const u8) bool {
        if (e.all) e.remove(0, 0);
        if (e.bytes.len + new.len > e.limit()) return false;
        std.mem.copyBackwards(u8, e.bytes.buffer[e.cursor + new.len .. e.bytes.len + new.len], e.bytes.buffer[e.cursor..e.bytes.len]);
        @memcpy(e.bytes.buffer[e.cursor..][0..new.len], new);
        e.bytes.len += new.len;
        e.cursor += new.len;
        return true;
    }

    fn accept(e: *Edit, point: u21) bool {
        if (!world_map.printable(point) and !(point == '\n' and e.field.kind == .prose)) return true;
        var bytes: [4]u8 = undefined;
        const length = std.unicode.utf8Encode(point, &bytes) catch return true;
        return e.insert(bytes[0..length]);
    }

    fn acceptAll(e: *Edit, chars: *std.unicode.Utf8Iterator) void {
        while (chars.nextCodepoint()) |point| if (!e.accept(point)) break;
    }

    fn paste(e: *Edit, text: [*c]const u8) void {
        if (text == null) return;
        const utf8 = std.unicode.Utf8View.init(std.mem.span(text)) catch return;
        var chars = utf8.iterator();
        e.acceptAll(&chars);
    }

    fn update(e: *Edit, ctrl: bool) bool {
        const cursor = e.cursor;
        const len = e.bytes.len;
        defer if (cursor != e.cursor or len != e.bytes.len or pressed(.home) or pressed(.end)) {
            e.follow = true;
        };
        if (pressed(.enter)) {
            if (ctrl or e.field.kind != .prose) return true;
            _ = e.accept('\n');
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
        e.acceptAll(&chars);
        return false;
    }

    fn scrollInput(e: *Edit, p: *Pass, field: rl.Rectangle) void {
        const menu = p.menu orelse return;
        if (rl.checkCollisionPointRec(p.pointer, field)) _ = e.scroll.navigate(.{ .wheel = p.wheel }, e.line_count, visible_lines);
        const bounds = hud.outset(field, -5);
        _ = e.scroll.updateBar(p.pointer, menu, bounds, bounds, e.line_count, visible_lines);
    }

    fn firstLine(e: *Edit, count: usize, active: usize) usize {
        e.line_count = count;
        if (e.follow) e.scroll.reveal(active, visible_lines);
        e.follow = false;
        e.scroll.first = e.scroll.firstShown(count, visible_lines);
        return e.scroll.first;
    }

    fn paintInput(e: *Edit, p: *Pass, field: rl.Rectangle, size: f32) void {
        const long = e.field.kind == .prose;
        if (long) e.scrollInput(p, field);
        if (p.font != null) {
            const font = art.data;
            ui.fieldFrame(field, if (e.valid()) .typing else .invalid, false);
            const value = e.bytes.constSlice();
            var rows: dialogue.WrappedRows = undefined;
            var lines = if (long) dialogue.wrap(font, value, size, field.width - 24 - ui.list_bar.width, &rows) else rows[0..1];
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
            p.clip(hud.outset(field, -4));
            var buf: dialogue.TextBuffer = undefined;
            const first = e.firstLine(lines.len, active);
            for (lines[first..][0..@min(visible_lines, lines.len - first)], first..) |line, i| {
                const at = @intFromPtr(line.ptr) - @intFromPtr(value.ptr);
                const y = if (!long) ui.middleY(field, size) else field.y + 8 + @as(f32, @floatFromInt(i - first)) * 28;
                const base = field.x + 10;
                const cursor_x = if (i == active) hud.width(font, hud.copyText(&buf, line[0..@min(line.len, e.cursor - at)]), size, 0) else 0;
                const x = if (long) base else base - @max(0, cursor_x - field.width + 22);
                const shown = hud.copyText(&buf, line);
                if (e.all) hud.rect(x, y, hud.width(font, shown, size, 0), size + 2, ui.moss_ink);
                ui.text(font, shown, x, y, size, if (e.all) ui.forest else ui.pen);
                if (i == active and !e.all) ui.caret(x + cursor_x, y, size + 2);
            }
            p.unclip();
            const bounds = hud.outset(field, -5);
            e.scroll.drawBar(bounds, bounds, lines.len, visible_lines);
        }
    }

    fn paint(e: *Edit, p: *Pass, l: Layout) void {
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
        }, modalRow(panel, 15, 38), Size.dialog, ui.pen);
        const field = modalRow(panel, 63, if (long) 246 else 42);
        e.paintInput(p, field, Size.input);
        const footer = modalRow(panel, panel.height - 54, row_height);
        const apply = comptime editor_input.Chord.hint(.{ .key = .enter }) ++ " Apply";
        const long_apply = comptime editor_input.Chord.hint(.{ .key = .enter }) ++ " New line    " ++ editor_input.Chord.hint(.{ .key = .enter, .ctrl = true }) ++ " Apply";
        const valid_text = e.valid();
        if (e.bytes.len == e.limit() and !isBackground(e.field)) {
            p.text("Text limit reached", R(field.x, field.y + field.height + 5, field.width, 20), Size.caption, ui.warn);
        }
        if (!valid_text) p.text("Use #RRGGBB", R(field.x, field.y + field.height + 5, field.width, 20), Size.small, ui.warn);
        if (p.font != null) {
            var row = hud.CommandRow{ .pad = p.pad };
            row.bind(control.bindings.back, "Cancel");
            if (valid_text and !p.pad) row.add(if (long) long_apply else apply);
            row.draw(cell(footer, 2, 0), ui.muted);
        }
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

const pressed = editor_input.typingKey;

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
        .settle_time => {
            if ((rule.settle_ms orelse 0) != value) rule.settle_ms = if (value == 0) null else @intCast(value);
        },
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
        inline else => |kind| PickKind.onOtherPage(kind, .triggers),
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

test "script paste stops at the first character past the limit" {
    var e = Edit.init(.{ .kind = .name }, "a" ** (script.Label.max - 1));
    e.paste("éx");
    try std.testing.expectEqualStrings("a" ** (script.Label.max - 1), e.bytes.constSlice());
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

test "script pickers reveal the current row, filter and choose without changing a link during navigation" {
    var e = Editor.init(null);
    defer e.deinit();
    const data = &e.map.script;
    const root = try data.addLine(0);
    var last: Id = 0;
    for (0..18) |i| {
        last = try data.addLine(root);
        data.lines.items[i + 1].name = script.label(if (i < 2) "River" else "Hill");
    }
    data.lines.items[0].next = last;
    var s = Workspace{};
    s.show(&e);
    const view = hud.View.fromPixels(@import("menu.zig").min_window);
    const layout = Layout.init(view);
    const pick = Pick{ .kind = .branch };
    try s.apply(&e, .{ .pick = pick });
    var pass = Pass{ .view = view, .pointer = .init(0, 0), .nav = .{} };
    s.paintPicker(&e.map, &pass, layout, pick);
    try std.testing.expectEqual(@as(usize, 19), s.pick_focus.?.index);
    try std.testing.expect(s.pick_focus.?.first > 0);
    pass.nav = .{ .menu = .{ .up = true } };
    s.paintPicker(&e.map, &pass, layout, pick);
    try std.testing.expectEqual(@as(usize, 18), s.pick_focus.?.index);
    try std.testing.expectEqual(last, data.line(root).?.next);
    try s.apply(&e, .dismiss);
    try std.testing.expect(s.picker == null and !e.dirty);
    try s.apply(&e, .{ .pick = pick });
    s.query = Edit.init(.{ .kind = .name }, "missing");
    pass.nav = .{ .menu = .{ .confirm = true } };
    s.paintPicker(&e.map, &pass, layout, pick);
    try std.testing.expect(pass.command == null);
    s.query = Edit.init(.{ .kind = .name }, "RIV");
    pass.nav = .{ .menu = .{ .down = true, .confirm = true } };
    s.paintPicker(&e.map, &pass, layout, pick);
    const second = data.lines.items[2].id;
    try std.testing.expectEqual(second, pass.command.?.value);
    try s.apply(&e, pass.command.?);
    try std.testing.expectEqual(second, data.line(root).?.next);
    _ = try e.undo();
    try std.testing.expectEqual(last, data.line(root).?.next);
}

test "trigger pickers preserve authored times between and beyond presets on confirm" {
    var e = Editor.init(null);
    defer e.deinit();
    const data = &e.map.script;
    const id = try data.addTrigger();
    var s = Workspace{ .open = true, .page = .triggers, .selected = id };
    const rule = script.Script.find(data.triggers.items, id).?;
    try rule.actions.values.append(.{ .kind = .wait });
    const view = hud.View.fromPixels(@import("menu.zig").min_window);
    for ([_]PickKind{ .delay, .settle_time, .delay, .settle_time, .settle_time }, [_]u32{ 7, 1250, 255, 65535, 0 }) |kind, value| {
        const pick = Pick{ .kind = kind };
        if (kind == .settle_time) rule.settle_ms = @intCast(value) else rule.actions.values.slice()[0].seconds = @intCast(value);
        try s.apply(&e, .{ .pick = pick });
        var pass = Pass{ .view = view, .pointer = .init(0, 0), .nav = .{ .menu = .{ .confirm = true } } };
        s.paintPicker(&e.map, &pass, Layout.init(view), pick);
        try std.testing.expectEqual(value, pass.command.?.value);
        try s.apply(&e, pass.command.?);
        try std.testing.expect(s.picker == null and !e.dirty);
    }
}

test "trigger picker handles a non-searchable list and only commits on confirmation" {
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{ .open = true, .page = .triggers };
    try s.apply(&e, .add);
    try s.apply(&e, .add_action);
    const pick = Pick{ .kind = .action_kind };
    try s.apply(&e, .{ .pick = pick });
    const view = hud.View.fromPixels(hud.View.reference);
    var pass = Pass{ .view = view, .pointer = .init(0, 0), .nav = .{ .end = true } };
    s.paintPicker(&e.map, &pass, Layout.init(view), pick);
    try std.testing.expect(pass.command == null);
    try std.testing.expectEqual(@intFromEnum(script.ActionKind.open_dialog), s.currentValue(&e.map, pick).?);
    pass.nav = .{ .menu = .{ .confirm = true } };
    s.paintPicker(&e.map, &pass, Layout.init(view), pick);
    try s.apply(&e, pass.command.?);
    const kinds = std.enums.values(script.ActionKind);
    try std.testing.expectEqual(@intFromEnum(kinds[kinds.len - 1]), s.currentValue(&e.map, pick).?);
}

test "Script scrolls each column independently and hits the visible row at both ends" {
    var e = Editor.init(null);
    defer e.deinit();
    const data = &e.map.script;
    const id = try data.addTrigger();
    var last = id;
    for (0..20) |_| last = try data.addTrigger();
    var s = Workspace{ .open = true, .page = .triggers, .selected = id };
    for (0..6) |_| try s.apply(&e, .add_condition);
    for (0..8) |_| try s.apply(&e, .add_action);
    const view = hud.View.fromPixels(@import("menu.zig").min_window);
    const l = Layout.init(view);
    const bottom = l.right.y + l.right.height;
    var pass = Pass{ .view = view, .pointer = .init(l.right.x + 10, bottom - 20), .click = true };
    s.paint(&e.map, &pass, null);
    try std.testing.expect(s.detail_scroll > 0);
    try std.testing.expectEqual(7, pass.command.?.pick.index);
    try std.testing.expectEqual(PickKind.action_kind, pass.command.?.pick.kind);
    s.detail_scroll = 5000;
    pass = .{ .view = view, .pointer = .init(l.right.x + 10, bottom - 20), .click = true };
    s.paint(&e.map, &pass, null);
    try std.testing.expect(pass.command != null);
    try std.testing.expect(pass.command.? == .delete);
    try std.testing.expectEqual(0, s.list_scroll);
    const end = s.detail_scroll;
    const x = l.right.x + l.right.width - 2;
    pass = .{ .view = view, .pointer = .init(x, bottom - 5), .click = true, .menu = .{ .mouse_down = true, .mouse_pressed = true } };
    s.paint(&e.map, &pass, null);
    try std.testing.expect(pass.command == null);
    try std.testing.expectApproxEqAbs(end, s.detail_scroll, 0.01);
    pass = .{ .view = view, .pointer = .init(l.left.x, 0), .menu = .{ .mouse_released = true } };
    s.paint(&e.map, &pass, null);
    try std.testing.expectEqual(0, s.detail_scroll);
    try std.testing.expect(s.detail_drag.grab == null);
    s.list_scroll = 5000;
    pass = .{ .view = view, .pointer = .init(l.left.x + 8, bottom - 20), .click = true };
    s.paint(&e.map, &pass, null);
    try std.testing.expectEqual(last, pass.command.?.select);
    try std.testing.expectEqual(id, s.selected);
    try s.apply(&e, pass.command.?);
    try std.testing.expectEqual(last, s.selected);
    try std.testing.expectEqual(0, s.detail_scroll);
}

test "long Script drafts scroll without moving the caret and follow edits again" {
    var edit = Edit.init(.{ .kind = .prose }, "line\n" ** 20);
    const field = R(10, 50, 640, 246);
    var pass = Pass{ .view = hud.View.fromPixels(hud.View.reference), .pointer = .init(120, 80), .menu = .{}, .wheel = 50 };
    try std.testing.expectEqual(13, edit.firstLine(21, 20));
    const cursor = edit.cursor;
    edit.scrollInput(&pass, field);
    try std.testing.expectEqual(0, edit.firstLine(21, 20));
    try std.testing.expectEqual(cursor, edit.cursor);
    pass.wheel = -2;
    edit.scrollInput(&pass, field);
    try std.testing.expectEqual(2, edit.firstLine(21, 20));
    pass.pointer.y = 20;
    edit.scrollInput(&pass, field);
    try std.testing.expectEqual(2, edit.firstLine(21, 20));
    edit.follow = true;
    try std.testing.expectEqual(13, edit.firstLine(21, 20));
    try std.testing.expectEqual(0, edit.firstLine(1, 0));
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
    const defaults = script.PortraitStyle{};
    try std.testing.expectEqual(defaults.key_angle + PortraitLight.key_angle.limits().step, styled.key_angle);
    try std.testing.expectEqual(defaults.rim - PortraitLight.rim.limits().step, styled.rim);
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

test "trigger pickers resolve only locations accepted by the selected event and action" {
    var e = Editor.init(null);
    defer e.deinit();
    try e.editArea(.name_floor, world_map.boundedName("Coast"));
    const id = try e.map.add(.{ .kind = .location, .x = 3, .z = 0, .location_name = world_map.boundedName("Bridge") });
    var s = Workspace{ .open = true, .page = .triggers };
    try s.apply(&e, .add);
    try s.apply(&e, .add_action);
    const rule = &e.map.script.triggers.items[0];
    const location = Pick{ .kind = .location };
    const action = Pick{ .kind = .action_location };
    const coast = world_map.area_map.id(0);
    setTrigger(&e.map, rule, .{ .kind = .action_kind }, @intFromEnum(script.ActionKind.collapse_boulders));
    setTrigger(&e.map, rule, location, coast);
    try std.testing.expectEqual(coast, s.currentValue(&e.map, location).?);
    try std.testing.expect(s.currentValue(&e.map, action) == null);
    setTrigger(&e.map, rule, .{ .kind = .event }, @intFromEnum(script.Event.boulders_landed));
    try std.testing.expect(s.currentValue(&e.map, location) == null);
    setTrigger(&e.map, rule, location, id);
    try std.testing.expectEqual(id, s.currentValue(&e.map, location).?);
    try std.testing.expectEqual(trigger_location, s.currentValue(&e.map, action).?);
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
