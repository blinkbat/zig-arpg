const board = @import("editor_board.zig");
const portraits = @import("portraits.zig");
const script_view = @import("editor_script_view.zig");
const script_text = @import("editor_script_text.zig");
const script_command = @import("editor_script_command.zig");
const std = @import("std");
const area_map = @import("areas.zig");
const map_names = @import("map_names.zig");
const world_store = @import("world_store.zig");
const rl = @import("raylib");
const ui = @import("editor_ui.zig");
const Hover = @import("editor_tip.zig").Hover;
const hud = @import("hud.zig");
const control = @import("controls.zig");
const editor_input = @import("editor_input.zig");
const script = @import("map_script.zig");
const dialogue = @import("dialog_view.zig");
const Editor = @import("editor.zig").Editor;
const world_map = @import("world.zig");
const World = world_map.World;
const Viewer = @import("hero_view.zig").Viewer;
const Looks = @import("wardrobe.zig").Looks;
const Id = script.Id;

pub const Request = union(enum) { none, save, playtest, portrait: portraits.Ref };

const Added = union(enum) { choice, action, condition, choice_condition: usize };
const FieldStep = enum { previous, next };

pub const Workspace = struct {
    open: bool = false,
    page: script_command.Page = .dialogue,
    selected: Id = 0,
    line_id: Id = 0,
    from_location: ?u32 = null,
    location_check: ?struct { key: LocationKey, missing: bool } = null,
    locations: LocationOptions = .{},
    list_scroll: f32 = 0,
    detail_scroll: f32 = 0,
    list_drag: ui.Scrollbar.Drag = .{},
    detail_drag: ui.Scrollbar.Drag = .{},
    reveal_added: ?Added = null,
    reveal_edit: bool = false,
    reveal_row: bool = false,
    pick_focus: ?ui.ListFocus = null,
    query: script_text.Edit = .init(.{ .kind = .name }, ""),
    picker: ?script_command.Pick = null,
    edit: ?script_text.Edit = null,
    deletion: ?Id = null,
    preview: ?@import("script.zig").Runtime = null,
    shelf: ?*portraits.Shelf = null,
    notice: ?[:0]const u8 = null,

    pub const Modal = enum { deletion, picker };
    const LocationKey = struct { map: u32, revision: u64, placements: u64, trigger: Id };
    const LocationOptions = struct {
        key: ?LocationKey = null,
        pick: ?script_command.Pick = null,
        current: ?u32 = null,
        use_trigger: bool = false,
        boulders: [@TypeOf((script.Trigger{}).actions).max]?usize = @splat(null),
        indices: std.BoundedArray(usize, @import("arena.zig").PlacementCap.locations.limit()) = .{},

        fn named(list: *const LocationOptions, w: *const World, name: []const u8) ?usize {
            if (name.len == 0) return null;
            for (list.indices.constSlice()) |i| {
                if (map_names.sameLabel(w.placements.items[i].location_name.constSlice(), name)) return i;
            }
            return null;
        }
    };

    fn locationKey(s: *const Workspace, e: *const Editor) LocationKey {
        return .{ .map = e.map_serial, .revision = e.history.map_revision, .placements = e.placement_serial, .trigger = s.selected };
    }

    pub fn locationOptions(s: *Workspace, w: *const World, editor: ?*const Editor, pick: ?script_command.Pick) *const LocationOptions {
        const list = &s.locations;
        const key = if (editor) |e| s.locationKey(e) else null;
        if (key == null or !std.meta.eql(key, list.key)) {
            list.key = key;
            list.pick = null;
            list.indices.len = 0;
            for (w.placements.items, 0..) |*p, i| {
                if (p.kind == .location and p.location_name.len > 0) list.indices.appendAssumeCapacity(i);
            }
            const rule = s.selectedTrigger(&w.script);
            list.use_trigger = list.named(w, rule.locationName()) != null;
            for (rule.actions.items(), 0..) |*action, i| {
                if (action.kind.parameter() == .boulder_location) list.boulders[i] = list.named(w, action.boulderLocation(rule));
            }
        }
        if (pick != null and !std.meta.eql(pick, list.pick)) {
            list.pick = pick;
            list.current = s.currentValue(w, pick.?);
        }
        return list;
    }

    pub fn missingLocation(s: *Workspace, w: *const World, editor: ?*const Editor) bool {
        if (s.page != .triggers or s.selected == 0) return false;
        const rule = s.selectedTrigger(&w.script);
        if (!rule.event.usesLocation()) return false;
        const e = editor orelse return w.eventLocationId(rule) == null;
        const key = s.locationKey(e);
        if (s.location_check) |check| if (std.meta.eql(key, check.key)) return check.missing;
        const missing = w.eventLocationId(rule) == null;
        s.location_check = .{ .key = key, .missing = missing };
        return missing;
    }

    pub fn modal(s: *const Workspace) ?Modal {
        if (s.deletion != null) return .deletion;
        if (s.picker != null) return .picker;
        return null;
    }

    pub fn show(s: *Workspace, e: *const Editor) void {
        s.* = .{ .open = true, .shelf = s.shelf };
        if (e.lead()) |id| if (e.map.at(id)) |p| {
            if (p.kind == .location) s.from_location = id;
        };
        s.normalize(&e.map.script);
    }

    pub fn library(s: *const Workspace) *const portraits.Library {
        return if (s.shelf) |shelf| &shelf.library else &portraits.plain;
    }

    pub fn selectedSpeaker(s: *const Workspace) *const portraits.Speaker {
        return s.library().speaker(s.selected).?;
    }

    pub fn selectedTrigger(s: *const Workspace, data: *const script.Script) *const script.Trigger {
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
            .speakers => if (s.library().speaker(s.selected) == null) {
                const speakers = s.library().speakers.constSlice();
                s.selected = if (speakers.len > 0) speakers[0].id else 0;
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
            dialogue.update(rt, w, s.library(), preview, size, dt, null);
            if (!rt.active and rt.fade == 0) s.preview = null;
            return .none;
        }
        if (s.edit) |*edit| {
            if (frame.menu.cancelEditing()) {
                s.edit = null;
                return .none;
            }
            const at = edit.field;
            const before = edit.text.now.bytes;
            const held = editor_input.Modifiers.sample();
            const keys = editor_input.Input.sampleKeys(held);
            const request: Request = if (keys.contains(.save)) .save else if (keys.contains(.playtest)) .playtest else .none;
            const tab = rl.isKeyPressed(.tab);
            if (edit.update(held.shortcutCtrl()) or tab or request != .none) {
                if (!s.commitDraft(e)) return .none;
                if (tab) s.stepField(e, hud.View.fromPixels(size), at, if (control.shiftDown()) .previous else .next);
                return request;
            }
            if (!std.mem.eql(u8, before.constSlice(), edit.value())) s.reveal_edit = true;
        } else if (if (s.picker != null) frame.menu.cancelEditing() else frame.menu.backRequested()) {
            if (s.picker != null) s.picker = null else if (s.deletion != null) s.deletion = null else s.open = false;
            return .none;
        } else if (s.picker == null and s.deletion == null) {
            const keys = editor_input.Input.sampleKeys(.sample());
            if (keys.contains(.save)) {
                s.notice = null;
                return .save;
            }
            if (keys.contains(.playtest)) return .playtest;
            const redo = keys.contains(.redo);
            const undo = keys.contains(.undo);
            if (undo or redo) {
                if (try e.stepHistory(.{ .undo = undo, .redo = redo })) |after| looks.* = after;
                s.normalize(&w.script);
                s.notice = null;
            }
        }
        const view = hud.View.fromPixels(size);
        const l = script_view.Layout.init(view);
        const pointer = view.toView(frame.pointer);
        const wheel = frame.wheel;
        var pass = script_view.Pass{ .view = view, .pointer = pointer, .click = frame.menu.mouse_pressed, .menu = frame.menu, .wheel = wheel, .editor = e };
        s.normalize(&w.script);
        if (s.picker) |pick| {
            if (pick.searchable()) {
                const before = s.query.text.now.bytes;
                s.query.updateFilter();
                if (!std.mem.eql(u8, before.constSlice(), s.query.value())) s.pick_focus = null;
            }
            const editing = pick.searchable() and s.query.value().len != 0;
            pass.nav = .{
                .menu = frame.menu.editorList(),
                .dt = dt,
                .wheel = wheel,
                .home = !editing and rl.isKeyPressed(.home),
                .end = !editing and rl.isKeyPressed(.end),
            };
            const nav = pass.nav.?;
            if (!pass.click and !s.query.text.dragging and !(s.pick_focus != null and s.pick_focus.?.drag.grab != null) and !nav.menu.confirm and !nav.home and !nav.end and wheel == 0 and
                !nav.menu.up and !nav.menu.down and !nav.menu.up_held and !nav.menu.down_held)
            {
                if (s.pick_focus) |*focus| focus.repeat = .{};
                return .none;
            }
        } else {
            const typing: ?*script_text.Edit = if (s.edit) |*edit| edit else null;
            const over_text = typing != null and typing.?.text.overflows() and rl.checkCollisionPointRec(pointer, typing.?.text.box);
            if (over_text) {
                if (wheel != 0) typing.?.text.wheel(wheel);
            } else if (s.deletion == null) {
                if (rl.checkCollisionPointRec(pointer, l.left)) s.list_scroll = @max(0, s.list_scroll - wheel * board.wheel_scroll);
                if (rl.checkCollisionPointRec(pointer, l.right)) s.detail_scroll = @max(0, s.detail_scroll - wheel * board.wheel_scroll);
            }
            if (!pass.click and wheel == 0 and s.list_drag.grab == null and s.detail_drag.grab == null and
                !(typing != null and typing.?.text.held())) return .none;
        }
        script_view.paint(s, w, &pass, null);
        if (frame.menu.mouse_pressed and !pass.captured) {
            if (!s.commitDraft(e)) return .none;
            if (pass.command == null) s.picker = null;
        }
        const command = pass.command orelse return .none;
        if (command == .edit_portrait) return .{ .portrait = s.library().resolve(if (s.page == .speakers)
            s.selectedSpeaker().portrait
        else
            s.library().cast(w.script.line(s.line_id).?).portrait) };
        s.applyNoticed(e, command);
        if (command == .text and s.edit != null) {
            var landing = script_view.Pass{ .view = view, .pointer = pointer, .click = true, .menu = frame.menu, .editor = e };
            script_view.paint(s, w, &landing, null);
        }
        return .none;
    }

    pub fn requestClose(s: *Workspace, e: *Editor) void {
        s.applyNoticed(e, .close);
    }

    pub fn commitDraft(s: *Workspace, e: *Editor) bool {
        if (s.edit != null) s.applyNoticed(e, .apply_text);
        return s.edit == null;
    }

    fn stepField(s: *Workspace, e: *Editor, view: hud.View, from: script_command.Field, step: FieldStep) void {
        var survey = script_view.Pass{ .view = view, .pointer = .zero(), .blocked = true, .measuring = true };
        _ = script_view.measureDetails(s, &e.map, &survey);
        const fields = survey.fields.constSlice();
        const at = for (fields, 0..) |command, i| {
            if (std.meta.eql(command.text, from)) break i;
        } else return;
        const next = if (step == .next) at + 1 else std.math.sub(usize, at, 1) catch return;
        if (next >= fields.len) return;
        s.applyNoticed(e, fields[next]);
        s.reveal_edit = true;
        if (s.edit) |*edit| if (edit.field.kind != .prose) edit.text.selectAll();
    }

    fn startTyping(s: *Workspace, data: *const script.Script, field: script_command.Field) void {
        s.edit = script_text.Edit.init(field, s.fieldText(data, field));
        s.reveal_edit = true;
        while (rl.getCharPressed() > 0) {}
    }

    fn storeDraft(s: *Workspace, e: *Editor) !void {
        const edit = if (s.edit) |*open| open else return;
        if (!std.mem.eql(u8, s.fieldText(&e.map.script, edit.field), edit.value())) {
            if (s.page == .speakers) {
                const shelf = s.shelf orelse return;
                var library_next = shelf.library;
                try library_next.renameSpeaker(s.selected, edit.value());
                try shelf.replace(&library_next);
            } else {
                var next = try e.map.script.clone();
                defer next.deinit();
                switch (s.page) {
                    .dialogue => script_text.storeText(script.Script.find(next.lines.items, s.line_id).?, edit),
                    .triggers => {
                        const rule = script.Script.find(next.triggers.items, s.selected).?;
                        const target = if (edit.field.kind == .title) &rule.actions.values.slice()[edit.field.index].text else &rule.name;
                        target.* = script.label(edit.value());
                    },
                    .flags => script.Script.find(next.flags.items, s.selected).?.name = script.label(edit.value()),
                    .speakers => unreachable,
                }
                try e.replaceScript(&next);
            }
        }
        s.edit = null;
    }

    fn applyNoticed(s: *Workspace, e: *Editor, command: script_command.Command) void {
        s.apply(e, command) catch |err| {
            s.notice = switch (err) {
                error.ScriptLimit, error.Overflow => "This map has reached its script limit.",
                error.UnreadablePortraitsOnDisk, error.SpeakerLimit, error.Unnamed, error.NameInUse => portraits.saveProblem(err),
                else => if (s.page == .speakers or command == .save_speaker) portraits.saveProblem(err) else "The script change could not be applied.",
            };
        };
    }

    fn fieldText(s: *const Workspace, data: *const script.Script, field: script_command.Field) []const u8 {
        return switch (s.page) {
            .dialogue => script_text.source(data.line(s.line_id).?, field),
            .speakers => s.selectedSpeaker().name.constSlice(),
            .triggers => script_text.triggerText(s.selectedTrigger(data), field),
            .flags => script.Script.find(data.flags.items, s.selected).?.name.items(),
        };
    }

    pub fn apply(s: *Workspace, e: *Editor, command: script_command.Command) !void {
        s.notice = null;
        if (command == .dismiss) {
            s.picker = null;
            s.edit = null;
            return;
        }
        try s.storeDraft(e);
        switch (command) {
            .apply_text => return,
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
            .edit_speaker => {
                const id = s.library().speakerOf(e.map.script.line(s.line_id).?).?.id;
                try s.apply(e, .{ .page = .speakers });
                s.selected = id;
                s.reveal_row = true;
                return;
            },
            .select => |id| {
                s.selected = id;
                s.line_id = id;
                s.detail_scroll = 0;
                return;
            },
            .select_line => |id| {
                s.line_id = id;
                s.detail_scroll = 0;
                return;
            },
            .preview => {
                s.preview = .{};
                s.preview.?.open(s.line_id);
                return;
            },
            .pick => |pick| {
                s.picker = pick;
                s.pick_focus = null;
                s.query = script_text.Edit.init(.{ .kind = .name }, "");
                return;
            },
            .text => |field| return s.startTyping(&e.map.script, field),
            .delete, .delete_line => {
                s.deletion = if (command == .delete_line) s.line_id else s.selected;
                return;
            },
            .cancel_delete => {
                s.deletion = null;
                return;
            },
            else => {},
        }
        if (s.page == .speakers) return s.applySpeaker(e, command);
        var next = try e.map.script.clone();
        defer next.deinit();
        const id = s.selected;
        var selected = s.selected;
        var current_line = s.line_id;
        var page = s.page;
        const chosen: ?u32 = switch (command) {
            .value => |v| v,
            .new_flag => try addNamedFlag(&next, s.query.value()),
            else => null,
        };
        if (command == .add) {
            selected = switch (s.page) {
                .dialogue => try next.addLine(0),
                .triggers => try next.addTrigger(),
                .flags => try next.addFlag(),
                .speakers => unreachable,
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
                .speakers => unreachable,
            }
        } else switch (s.page) {
            .dialogue => {
                if (command == .add_line or command == .new_branch) {
                    current_line = try next.addLine(id);
                    const previous = script.Script.find(next.lines.items, s.line_id).?;
                    const added = &next.lines.items[next.lines.items.len - 1];
                    added.speaker = previous.speaker;
                    added.portrait = previous.portrait;
                    added.portrait_version = previous.portrait_version;
                    added.saved_speaker = previous.saved_speaker;
                    if (command == .new_branch and s.picker.?.kind == .choice_branch) {
                        previous.choices.values.slice()[s.picker.?.index].next = current_line;
                    } else if (command == .new_branch or (previous.choices.items().len == 0 and previous.next == 0)) {
                        previous.next = current_line;
                    }
                } else {
                    const line = script.Script.find(next.lines.items, s.line_id).?;
                    switch (command) {
                        .save_speaker => {
                            const shelf = s.shelf orelse return;
                            var speakers = shelf.library;
                            const added = try speakers.addSpeaker(line.speaker.items(), .of(line));
                            try shelf.replace(&speakers);
                            linkSpeaker(line, s.library().speaker(added).?);
                        },
                        .add_choice => {
                            try line.choices.values.append(.{ .next = if (line.choices.items().len == 0) line.next else 0 });
                        },
                        .add_choice_condition => |i| try line.choices.values.slice()[i].conditions.values.append(.{}),
                        .remove_choice_condition => |slot| _ = line.choices.values.slice()[slot.choice].conditions.values.orderedRemove(slot.condition),
                        .remove_choice => |i| _ = line.choices.values.orderedRemove(i),
                        .value, .new_flag => switch (s.picker.?.kind) {
                            .speaker => {
                                const shown = s.library().cast(line);
                                line.speaker = script.label(shown.name);
                                shown.portrait.store(line);
                                line.saved_speaker = null;
                                if (chosen.? != 0) linkSpeaker(line, s.library().speaker(@intCast(chosen.?)).?);
                            },
                            .portrait => if (chosen.? == script_command.speaker_portrait) {
                                linkSpeaker(line, s.library().speakerOf(line).?);
                            } else {
                                s.library().decode(chosen.?).store(line);
                                if (line.saved_speaker) |*saved| saved.portrait = .line;
                            },
                            .branch => line.next = @intCast(chosen.?),
                            .choice_branch => line.choices.values.slice()[s.picker.?.index].next = @intCast(chosen.?),
                            .choice_flag => line.choices.values.slice()[s.picker.?.index].set_flag = @intCast(chosen.?),
                            .choice_condition_kind => choiceCondition(line, s.picker.?).setKind(@enumFromInt(chosen.?)),
                            .choice_condition_target => choiceCondition(line, s.picker.?).target = @intCast(chosen.?),
                            inline else => |kind| script_command.PickKind.onOtherPage(kind, .dialogue),
                        },
                        else => unreachable,
                    }
                }
            },
            .triggers => {
                const rule = script.Script.find(next.triggers.items, id).?;
                switch (command) {
                    .enable => rule.enabled = !rule.enabled,
                    .repeat => rule.repeat = !rule.repeat,
                    .hold_for_boulders => rule.hold_for_boulders = !rule.hold_for_boulders,
                    .priority => |delta| rule.priority +|= delta,
                    .add_condition => try rule.conditions.values.append(.{}),
                    .remove_condition => |i| _ = rule.conditions.values.orderedRemove(i),
                    .add_action => try rule.actions.values.append(.{}),
                    .remove_action => |i| _ = rule.actions.values.orderedRemove(i),
                    .move_action => |i| std.mem.swap(script.Action, &rule.actions.values.slice()[i], &rule.actions.values.slice()[i - 1]),
                    .value, .new_flag => setTrigger(&e.map, rule, s.picker.?, chosen.?),
                    else => unreachable,
                }
            },
            .flags, .speakers => unreachable,
        }
        try e.replaceScript(&next);
        s.selected = selected;
        s.line_id = current_line;
        s.page = page;
        s.picker = null;
        s.deletion = null;
        if (command == .add or command == .add_line or command == .new_branch or command == .link_trigger) {
            s.detail_scroll = 0;
            s.reveal_row = true;
        }
        s.reveal_added = switch (command) {
            .add_choice => .choice,
            .add_choice_condition => |i| .{ .choice_condition = i },
            .add_condition => .condition,
            .add_action => .action,
            else => null,
        };
        s.normalize(&e.map.script);
        const data = &e.map.script;
        switch (command) {
            .add => s.startTyping(data, .{ .kind = if (s.page == .dialogue) .prose else .name }),
            .add_line, .new_branch => s.startTyping(data, .{ .kind = .prose }),
            .add_choice => s.startTyping(data, .{ .kind = .choice, .index = data.line(s.line_id).?.choices.items().len - 1 }),
            else => {},
        }
    }

    // Speakers live in the portrait library, outside the map and its undo history.
    fn applySpeaker(s: *Workspace, e: *const Editor, command: script_command.Command) !void {
        const shelf = s.shelf orelse return;
        var next = shelf.library;
        var selected = s.selected;
        switch (command) {
            .add => selected = try next.addUntitledSpeaker(),
            .confirm_delete => next.removeSpeaker(selected),
            .value => |v| next.castSpeaker(selected, next.decode(v)),
            else => unreachable,
        }
        try shelf.replace(&next);
        s.selected = selected;
        s.picker = null;
        s.deletion = null;
        s.normalize(&e.map.script);
        if (command == .add) {
            s.reveal_row = true;
            s.startTyping(&e.map.script, .{ .kind = .name });
            s.edit.?.text.selectAll();
        }
    }

    pub fn reveals(s: *const Workspace, added: Added) bool {
        return std.meta.eql(s.reveal_added, @as(?Added, added));
    }

    pub fn draw(s: *Workspace, e: *const Editor, font: rl.Font, viewer: *Viewer, looks: Looks, pad: bool, hover: *Hover) void {
        const w = &e.map;
        if (s.preview) |*rt| return dialogue.draw(rt, &w.script, viewer, looks, font, .{ .pad = pad, .preview = true });
        const image = switch (s.page) {
            .dialogue => if (w.script.line(s.line_id)) |line| viewer.linePortrait(line, looks) catch null else null,
            .speakers => if (s.library().speaker(s.selected)) |speaker| viewer.savedPortrait(speaker.portrait, looks) catch null else null,
            .triggers, .flags => null,
        };
        const view = hud.View.begin();
        var pass = script_view.Pass{ .view = view, .pointer = view.toView(rl.getMousePosition()), .font = font, .pad = pad, .editor = e, .tips = hover };
        script_view.paint(s, w, &pass, image);
        rl.endMode2D();
    }

    pub fn currentValue(s: *const Workspace, w: *const World, pick: script_command.Pick) ?u32 {
        const data = &w.script;
        switch (pick.kind.page()) {
            .dialogue => {
                const line = data.line(s.line_id).?;
                return switch (pick.kind) {
                    .speaker => if (s.library().speakerOf(line)) |speaker| speaker.id else 0,
                    .portrait => if (s.library().usesSpeakerPortrait(line)) script_command.speaker_portrait else portraits.Library.code(s.library().resolve(.of(line))),
                    .branch => line.next,
                    .choice_branch => line.choices.items()[pick.index].next,
                    .choice_flag => line.choices.items()[pick.index].set_flag,
                    .choice_condition_kind => @intFromEnum(line.choices.items()[pick.index].conditions.items()[pick.part].kind),
                    .choice_condition_target => line.choices.items()[pick.index].conditions.items()[pick.part].target,
                    inline else => |kind| script_command.PickKind.onOtherPage(kind, .dialogue),
                };
            },
            .triggers => {
                const rule = s.selectedTrigger(data);
                return switch (pick.kind) {
                    .event => @intFromEnum(rule.event),
                    .edge => if (rule.edge) |edge| @intFromEnum(edge) else script_command.no_edge,
                    .settle_time => rule.settle_ms orelse 0,
                    .event_line => rule.line,
                    .action_shop => if (rule.actions.items()[pick.index].shop) |shop| @intFromEnum(shop) else null,
                    .condition_kind => @intFromEnum(rule.conditions.items()[pick.index].kind),
                    .condition_target => rule.conditions.items()[pick.index].target,
                    .action_kind => @intFromEnum(rule.actions.items()[pick.index].kind),
                    .action_target => rule.actions.items()[pick.index].target,
                    .delay => rule.actions.items()[pick.index].seconds,
                    .location => w.eventLocationId(rule),
                    .action_location => blk: {
                        const action = &rule.actions.items()[pick.index];
                        const spot = w.namedLocation(action.boulderLocation(rule)) orelse return null;
                        break :blk if (action.location.items().len == 0) script_command.trigger_location else spot.id;
                    },
                    inline else => |kind| script_command.PickKind.onOtherPage(kind, .triggers),
                };
            },
            .speakers => return portraits.Library.code(s.library().resolve(s.selectedSpeaker().portrait)),
            .flags => unreachable,
        }
    }
};

fn linkSpeaker(line: *script.Line, speaker: *const portraits.Speaker) void {
    line.saved_speaker = .{ .id = speaker.id };
    line.speaker = script.label(speaker.name.constSlice());
    speaker.portrait.store(line);
}

fn addNamedFlag(data: *script.Script, name: []const u8) !Id {
    const id = try data.addFlag();
    script.Script.find(data.flags.items, id).?.name = script.label(name);
    return id;
}

fn locationName(w: *const World, id: ?u32) script.LocationName {
    const value = id orelse return .{};
    if (w.areas.indexOf(value)) |i| return script.LocationName.holding(w.areas.faces.items[i].title);
    const placement = w.at(value) orelse return .{};
    return if (placement.kind == .location) script.LocationName.holding(placement.location_name) else .{};
}

fn choiceCondition(line: *script.Line, pick: script_command.Pick) *script.Condition {
    return &line.choices.values.slice()[pick.index].conditions.values.slice()[pick.part];
}

fn setTrigger(w: *const World, rule: *script.Trigger, pick: script_command.Pick, value: u32) void {
    switch (pick.kind) {
        .event => {
            rule.event = @enumFromInt(value);
            if (rule.event.oneShot()) rule.repeat = false;
        },
        .location => rule.location = locationName(w, value),
        .edge => rule.edge = if (value == script_command.no_edge) null else @enumFromInt(value),
        .settle_time => {
            if ((rule.settle_ms orelse 0) != value) rule.settle_ms = if (value == 0) null else @intCast(value);
        },
        .action_location => {
            const action = &rule.actions.values.slice()[pick.index];
            action.location = locationName(w, value);
            action.use_trigger_location = null;
        },
        .condition_kind => rule.conditions.values.slice()[pick.index].setKind(@enumFromInt(value)),
        .event_line => rule.line = @intCast(value),
        .action_shop => rule.actions.values.slice()[pick.index].shop = @enumFromInt(value),
        .condition_target => rule.conditions.values.slice()[pick.index].target = @intCast(value),
        .action_kind => {
            const action = &rule.actions.values.slice()[pick.index];
            const kind: script.ActionKind = @enumFromInt(value);
            if (action.kind != kind) action.* = .{ .kind = kind };
        },
        .action_target => rule.actions.values.slice()[pick.index].target = @intCast(value),
        .delay => rule.actions.values.slice()[pick.index].seconds = @intCast(value),
        inline else => |kind| script_command.PickKind.onOtherPage(kind, .triggers),
    }
}

test "dialogue preview runs line triggers before choosing a response and resets its flags" {
    var e = Editor.init(null);
    defer e.deinit();
    e.map = try @import("map_format.zig").parse(
        \\version: 9
        \\dialog_line: {"id":1,"choices":[{"conditions":[{"kind":"flag_on","target":1}],"next":2}]}
        \\dialog_line: {"id":2,"dialog":1}
        \\trigger: {"id":1,"event":"line_shown","line":1,"actions":[{"kind":"wait","seconds":1},{"kind":"set_flag","target":1}]}
        \\script_flag: {"id":1}
    );
    var looks = Looks{};
    var s = Workspace{};
    s.show(&e);
    try s.apply(&e, .preview);
    _ = try s.update(&e, &looks, .{}, hud.View.reference, 0);
    try std.testing.expectEqual(0, s.preview.?.options(&e.map.script).len);
    _ = try s.update(&e, &looks, .{ .menu = .{ .confirm = true } }, hud.View.reference, 1);
    try std.testing.expectEqual(2, s.preview.?.shown);
    try s.apply(&e, .preview);
    try std.testing.expectEqual(0, s.preview.?.options(&e.map.script).len);
    try std.testing.expect(!e.dirty());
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
    try std.testing.expect(!e.dirty());
}

test "authoring a location conversation is undoable with the placement's rename" {
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.map.add(.{ .kind = .location, .x = 3, .z = 0, .shape = .{ .w = 3, .d = 2 }, .location_name = map_names.boundedName("crossing") });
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
    const layout = script_view.Layout.init(view);
    const pick = script_command.Pick{ .kind = .branch };
    try s.apply(&e, .{ .pick = pick });
    var pass = script_view.Pass{ .view = view, .pointer = .init(0, 0), .nav = .{} };
    script_view.paintPicker(&s, &e.map, &pass, layout, pick);
    try std.testing.expectEqual(@as(usize, 19), s.pick_focus.?.index);
    try std.testing.expect(s.pick_focus.?.first > 0);
    pass.nav = .{ .menu = .{ .up = true } };
    script_view.paintPicker(&s, &e.map, &pass, layout, pick);
    try std.testing.expectEqual(@as(usize, 18), s.pick_focus.?.index);
    try std.testing.expectEqual(last, data.line(root).?.next);
    try s.apply(&e, .dismiss);
    try std.testing.expect(s.picker == null and !e.dirty());
    try s.apply(&e, .{ .pick = pick });
    s.query = script_text.Edit.init(.{ .kind = .name }, "missing");
    pass.nav = .{ .menu = .{ .confirm = true } };
    script_view.paintPicker(&s, &e.map, &pass, layout, pick);
    try std.testing.expect(pass.command == null);
    s.query = script_text.Edit.init(.{ .kind = .name }, "RIV");
    pass.nav = .{ .menu = .{ .down = true, .confirm = true } };
    script_view.paintPicker(&s, &e.map, &pass, layout, pick);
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
    for ([_]script_command.PickKind{ .delay, .settle_time, .delay, .settle_time, .settle_time }, [_]u32{ 7, 1250, 255, 65535, 0 }) |kind, value| {
        const pick = script_command.Pick{ .kind = kind };
        if (kind == .settle_time) rule.settle_ms = @intCast(value) else rule.actions.values.slice()[0].seconds = @intCast(value);
        try s.apply(&e, .{ .pick = pick });
        var pass = script_view.Pass{ .view = view, .pointer = .init(0, 0), .nav = .{ .menu = .{ .confirm = true } } };
        script_view.paintPicker(&s, &e.map, &pass, script_view.Layout.init(view), pick);
        try std.testing.expectEqual(value, pass.command.?.value);
        try s.apply(&e, pass.command.?);
        try std.testing.expect(s.picker == null and !e.dirty());
    }
}

test "trigger picker handles a non-searchable list and only commits on confirmation" {
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{ .open = true, .page = .triggers };
    try s.apply(&e, .add);
    try s.apply(&e, .add_action);
    const pick = script_command.Pick{ .kind = .action_kind };
    try s.apply(&e, .{ .pick = pick });
    const view = hud.View.fromPixels(hud.View.reference);
    var pass = script_view.Pass{ .view = view, .pointer = .init(0, 0), .nav = .{ .end = true } };
    script_view.paintPicker(&s, &e.map, &pass, script_view.Layout.init(view), pick);
    try std.testing.expect(pass.command == null);
    try std.testing.expectEqual(@intFromEnum(script.ActionKind.open_dialog), s.currentValue(&e.map, pick).?);
    pass.nav = .{ .menu = .{ .confirm = true } };
    script_view.paintPicker(&s, &e.map, &pass, script_view.Layout.init(view), pick);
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
    const l = script_view.Layout.init(view);
    const bottom = l.right.y + l.right.height;
    var pass = script_view.Pass{ .view = view, .pointer = .init(l.right.x + 10, bottom - 20), .click = true };
    script_view.paint(&s, &e.map, &pass, null);
    try std.testing.expect(s.detail_scroll > 0);
    try std.testing.expectEqual(7, pass.command.?.pick.index);
    try std.testing.expectEqual(script_command.PickKind.action_kind, pass.command.?.pick.kind);
    s.detail_scroll = 5000;
    pass = .{ .view = view, .pointer = .init(l.right.x + 10, bottom - 20), .click = true };
    script_view.paint(&s, &e.map, &pass, null);
    try std.testing.expect(pass.command != null);
    try std.testing.expect(pass.command.? == .delete);
    try std.testing.expectEqual(0, s.list_scroll);
    const end = s.detail_scroll;
    const x = l.right.x + l.right.width - 2;
    pass = .{ .view = view, .pointer = .init(x, bottom - 5), .click = true, .menu = .{ .mouse_down = true, .mouse_pressed = true } };
    script_view.paint(&s, &e.map, &pass, null);
    try std.testing.expect(pass.command == null);
    try std.testing.expectApproxEqAbs(end, s.detail_scroll, 0.01);
    pass = .{ .view = view, .pointer = .init(l.left.x, 0), .menu = .{ .mouse_released = true } };
    script_view.paint(&s, &e.map, &pass, null);
    try std.testing.expectEqual(0, s.detail_scroll);
    try std.testing.expect(s.detail_drag.grab == null);
    s.list_scroll = 5000;
    pass = .{ .view = view, .pointer = .init(l.left.x + 8, bottom - 20), .click = true };
    script_view.paint(&s, &e.map, &pass, null);
    try std.testing.expectEqual(last, pass.command.?.select);
    try std.testing.expectEqual(id, s.selected);
    try s.apply(&e, pass.command.?);
    try std.testing.expectEqual(last, s.selected);
    try std.testing.expectEqual(0, s.detail_scroll);
}

test "each line keeps its own saved portrait version and falls back when it is deleted" {
    var shelf = portraits.Shelf{};
    const library = &shelf.library;
    const mad = try library.add(.pib, "mad", .{ .turn = 30 });
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{ .shelf = &shelf };
    s.show(&e);
    try s.apply(&e, .add);
    const first = s.line_id;
    try s.apply(&e, .{ .pick = .{ .kind = .portrait } });
    try s.apply(&e, .{ .value = portraits.Library.code(mad) });
    try s.apply(&e, .add_line);
    const second = s.line_id;
    try std.testing.expectEqual(mad, portraits.Ref.of(e.map.script.line(second).?));
    try s.apply(&e, .{ .pick = .{ .kind = .portrait } });
    try s.apply(&e, .{ .value = portraits.Library.code(.{ .figure = .hero }) });

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try world_store.writeFile(&e.map, tmp.dir, "test_portraits.world");
    var loaded = try world_store.readFile(tmp.dir, "test_portraits.world");
    defer loaded.deinit();
    try std.testing.expectEqual(mad, portraits.Ref.of(loaded.script.line(first).?));
    try std.testing.expectEqual(portraits.Ref{ .figure = .hero }, portraits.Ref.of(loaded.script.line(second).?));

    _ = try e.undo();
    try std.testing.expectEqual(mad, portraits.Ref.of(e.map.script.line(second).?));
    library.remove(mad.version);
    try std.testing.expectEqual(portraits.Library.code(.{ .figure = .pib }), s.currentValue(&e.map, .{ .kind = .portrait }).?);
}

test "a speaker saved from one line is reused, renamed everywhere and overridden per line" {
    var shelf = portraits.Shelf{};
    const mad = try shelf.library.add(.pib, "mad", .{});
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{ .shelf = &shelf };
    s.show(&e);
    try s.apply(&e, .add);
    const first = s.line_id;
    try s.apply(&e, .{ .text = .{ .kind = .speaker } });
    s.edit = script_text.Edit.init(.{ .kind = .speaker }, "Gatekeeper");
    try s.apply(&e, .apply_text);
    try s.apply(&e, .{ .pick = .{ .kind = .portrait } });
    try s.apply(&e, .{ .value = portraits.Library.code(.{ .figure = .pib }) });
    try s.apply(&e, .save_speaker);
    try s.apply(&e, .add);
    const second = s.line_id;
    try s.apply(&e, .{ .pick = .{ .kind = .speaker } });
    try s.apply(&e, .{ .value = shelf.library.speakers.get(0).id });
    try s.apply(&e, .{ .pick = .{ .kind = .portrait } });
    try s.apply(&e, .{ .value = portraits.Library.code(mad) });

    try s.apply(&e, .edit_speaker);
    try std.testing.expectEqual(.speakers, s.page);
    s.edit = script_text.Edit.init(.{ .kind = .name }, "Captain");
    try s.apply(&e, .apply_text);
    for ([_]Id{ first, second }, [_]portraits.Ref{ .{ .figure = .pib }, mad }) |id, portrait| {
        const cast = shelf.library.cast(e.map.script.line(id).?);
        try std.testing.expectEqualStrings("Captain", cast.name);
        try std.testing.expectEqual(portrait, cast.portrait);
    }
    try s.apply(&e, .delete);
    try s.apply(&e, .confirm_delete);
    try std.testing.expectEqual(@as(usize, 0), shelf.library.speakers.len);
    try std.testing.expectEqualStrings("Gatekeeper", shelf.library.cast(e.map.script.line(second).?).name);
}

test "a speaker that cannot be saved leaves the selection on one that exists" {
    var shelf = portraits.Shelf{ .home = .unreadable };
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{ .shelf = &shelf };
    s.show(&e);
    try s.apply(&e, .{ .page = .speakers });
    try std.testing.expectError(error.UnreadablePortraitsOnDisk, s.apply(&e, .add));
    try std.testing.expectEqual(0, s.selected);
}

test "the trigger location warning follows selection, edits and undo" {
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.map.add(.{ .kind = .location, .x = 3, .z = 0, .location_name = map_names.boundedName("Bridge") });
    var s = Workspace{ .open = true, .page = .triggers };
    try s.apply(&e, .add);
    const first = s.selected;
    const pick = script_command.Pick{ .kind = .location };
    try std.testing.expectEqualSlices(usize, &.{0}, s.locationOptions(&e.map, &e, pick).indices.constSlice());
    try std.testing.expect(s.missingLocation(&e.map, &e));
    try s.apply(&e, .{ .pick = .{ .kind = .location } });
    try s.apply(&e, .{ .value = id });
    try std.testing.expect(!s.missingLocation(&e.map, &e));
    try std.testing.expectEqual(id, s.locationOptions(&e.map, &e, pick).current.?);
    _ = try e.undo();
    try std.testing.expect(s.locationOptions(&e.map, &e, pick).current == null);
    try std.testing.expect(s.missingLocation(&e.map, &e));
    _ = try e.redo();
    try std.testing.expect(!s.missingLocation(&e.map, &e));
    try s.apply(&e, .add);
    try std.testing.expect(s.missingLocation(&e.map, &e));
    s.selected = first;
    try std.testing.expect(!s.missingLocation(&e.map, &e));
}

test "trigger pickers resolve only locations accepted by the selected event and action" {
    var e = Editor.init(null);
    defer e.deinit();
    try e.editArea(.name_floor, map_names.boundedName("Coast"));
    const id = try e.map.add(.{ .kind = .location, .x = 3, .z = 0, .location_name = map_names.boundedName("Bridge") });
    var s = Workspace{ .open = true, .page = .triggers };
    try s.apply(&e, .add);
    try s.apply(&e, .add_action);
    const rule = &e.map.script.triggers.items[0];
    const location = script_command.Pick{ .kind = .location };
    const action = script_command.Pick{ .kind = .action_location };
    const coast = area_map.id(0);
    setTrigger(&e.map, rule, .{ .kind = .action_kind }, @intFromEnum(script.ActionKind.collapse_boulders));
    setTrigger(&e.map, rule, location, coast);
    try std.testing.expectEqual(coast, s.currentValue(&e.map, location).?);
    try std.testing.expect(s.currentValue(&e.map, action) == null);
    setTrigger(&e.map, rule, .{ .kind = .event }, @intFromEnum(script.Event.boulders_landed));
    try std.testing.expect(s.currentValue(&e.map, location) == null);
    setTrigger(&e.map, rule, location, id);
    try std.testing.expectEqual(id, s.currentValue(&e.map, location).?);
    try std.testing.expectEqual(script_command.trigger_location, s.currentValue(&e.map, action).?);
    const options = s.locationOptions(&e.map, &e, action);
    try std.testing.expect(options.use_trigger);
    try std.testing.expectEqual(id, e.map.placements.items[options.boulders[0].?].id);
    try std.testing.expectEqual(id, s.locationOptions(&e.map, &e, location).current.?);
}

test "location links use the current name and the full placement ID" {
    var e = Editor.init(null);
    defer e.deinit();
    e.map.next_id = 65_536;
    const id = try e.map.add(.{ .kind = .location, .x = 3, .z = 0, .shape = .{ .w = 3, .d = 2 }, .location_name = map_names.boundedName("crossing") });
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

test "a condition added to a response scrolls into view" {
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{};
    s.show(&e);
    try s.apply(&e, .add);
    for (0..script.Choices.max) |_| try s.apply(&e, .add_choice);
    const view = hud.View.fromPixels(@import("menu.zig").min_window);
    var reached: [script.Choices.max]f32 = undefined;
    for (&reached, 0..) |*scroll, i| {
        while (e.map.script.line(s.line_id).?.choices.items()[i].conditions.items().len < script.Conditions.max) try s.apply(&e, .{ .add_choice_condition = i });
        s.detail_scroll = 0;
        var pass = script_view.Pass{ .view = view, .pointer = .init(0, 0) };
        script_view.paint(&s, &e.map, &pass, null);
        try std.testing.expect(s.reveal_added == null);
        scroll.* = s.detail_scroll;
    }
    try std.testing.expect(reached[0] > 0);
    for (reached[0 .. reached.len - 1], reached[1..]) |above, below| try std.testing.expect(below > above);
}

test "response conditions and line triggers are edited like other script fields" {
    var e = Editor.init(null);
    defer e.deinit();
    const flag = try e.map.script.addFlag();
    var s = Workspace{};
    s.show(&e);
    try s.apply(&e, .add);
    const line = s.line_id;
    try s.apply(&e, .add_choice);
    try s.apply(&e, .{ .add_choice_condition = 0 });
    try s.apply(&e, .{ .pick = .{ .kind = .choice_condition_kind } });
    try s.apply(&e, .{ .value = @intFromEnum(script.ConditionKind.flag_off) });
    try s.apply(&e, .{ .pick = .{ .kind = .choice_condition_target } });
    try s.apply(&e, .{ .value = flag });
    const gated = script.Condition{ .kind = .flag_off, .target = flag };
    try std.testing.expectEqual(gated, e.map.script.line(line).?.choices.items()[0].conditions.items()[0]);
    try s.apply(&e, .{ .remove_choice_condition = .{ .choice = 0, .condition = 0 } });
    try std.testing.expectEqual(@as(usize, 0), e.map.script.line(line).?.choices.items()[0].conditions.items().len);
    _ = try e.undo();
    try std.testing.expectEqual(gated, e.map.script.line(line).?.choices.items()[0].conditions.items()[0]);

    try s.apply(&e, .{ .page = .triggers });
    try s.apply(&e, .add);
    try s.apply(&e, .{ .pick = .{ .kind = .event } });
    try s.apply(&e, .{ .value = @intFromEnum(script.Event.line_shown) });
    try s.apply(&e, .{ .pick = .{ .kind = .event_line } });
    try s.apply(&e, .{ .value = line });
    try s.apply(&e, .add_action);
    try s.apply(&e, .{ .pick = .{ .kind = .action_kind } });
    try s.apply(&e, .{ .value = @intFromEnum(script.ActionKind.open_shop) });
    try s.apply(&e, .{ .pick = .{ .kind = .action_shop } });
    try s.apply(&e, .{ .value = @intFromEnum(script.Shop.luido) });
    const rule = &e.map.script.triggers.items[0];
    try std.testing.expectEqual(line, rule.line.?);
    try std.testing.expectEqual(script.Shop.luido, rule.actions.items()[0].shop.?);
}

fn testClick(view: hud.View, box: rl.Rectangle) control.Frame {
    const x = (box.x + box.width / 2) * view.scale;
    const y = (box.y + box.height / 2) * view.scale;
    return .{ .pointer = .init(x, y), .menu = .{ .mouse_pressed = true, .mouse_down = true } };
}

fn fieldBox(s: *Workspace, e: *const Editor, view: hud.View, command: script_command.Command) !rl.Rectangle {
    var pass = script_view.Pass{ .view = view, .pointer = .zero(), .blocked = true, .measuring = true, .seek = command };
    _ = script_view.measureDetails(s, &e.map, &pass);
    var box = pass.anchor orelse return error.MissingField;
    box.y -= s.detail_scroll;
    return box;
}

test "clicking another control stores the text being typed and still acts" {
    var e = Editor.init(null);
    defer e.deinit();
    var looks = Looks{};
    const size = hud.View.reference;
    const view = hud.View.fromPixels(size);
    var s = Workspace{};
    s.show(&e);
    try s.apply(&e, .add);
    try std.testing.expectEqual(script_command.Field{ .kind = .prose }, s.edit.?.field);
    s.edit.?.text.insert("Mind the step.", true);
    const speaker = script_command.Command{ .text = .{ .kind = .speaker } };
    _ = try s.update(&e, &looks, testClick(view, try fieldBox(&s, &e, view, speaker)), size, 0);
    const id = s.line_id;
    try std.testing.expectEqualStrings("Mind the step.", e.map.script.line(id).?.text.items());
    try std.testing.expectEqual(speaker.text, s.edit.?.field);
    s.edit.?.text.insert("Wunda", true);
    _ = try s.update(&e, &looks, testClick(view, .init(script_view.Layout.init(view).right.x + 2, script_view.Layout.init(view).right.y + 2, 1, 1)), size, 0);
    try std.testing.expect(s.edit == null);
    try std.testing.expectEqualStrings("Wunda", e.map.script.line(id).?.speaker.items());
    _ = try e.undo();
    try std.testing.expectEqualStrings("", e.map.script.line(id).?.speaker.items());
    try std.testing.expectEqualStrings("Mind the step.", e.map.script.line(id).?.text.items());
}

test "stepping between fields follows their order on the page and stops at the ends" {
    var e = Editor.init(null);
    defer e.deinit();
    const view = hud.View.fromPixels(@import("menu.zig").min_window);
    var s = Workspace{ .open = true, .page = .triggers };
    try s.apply(&e, .add);
    for (0..2) |i| {
        try s.apply(&e, .add_action);
        try s.apply(&e, .{ .pick = .{ .kind = .action_kind, .index = i } });
        try s.apply(&e, .{ .value = @intFromEnum(script.ActionKind.show_title) });
    }
    try s.apply(&e, .{ .text = .{ .kind = .name } });
    for ([_]script_command.Field{ .{ .kind = .title, .index = 0 }, .{ .kind = .title, .index = 1 } }) |field| {
        const from = s.edit.?.field;
        try std.testing.expect(s.commitDraft(&e));
        s.stepField(&e, view, from, .next);
        try std.testing.expectEqual(field, s.edit.?.field);
    }
    const last = s.edit.?.field;
    try std.testing.expect(s.commitDraft(&e));
    s.stepField(&e, view, last, .next);
    try std.testing.expect(s.edit == null);
    s.stepField(&e, view, last, .previous);
    try std.testing.expectEqual(script_command.Field{ .kind = .title, .index = 0 }, s.edit.?.field);
}

test "only flag target pickers offer to create a missing flag" {
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{};
    s.show(&e);
    try s.apply(&e, .add);
    try s.apply(&e, .add_choice);
    try s.apply(&e, .{ .add_choice_condition = 0 });
    try expectFlagCreation(&s, &e, .choice_condition_target, true);

    try s.apply(&e, .{ .page = .triggers });
    try s.apply(&e, .add);
    try s.apply(&e, .add_condition);
    try expectFlagCreation(&s, &e, .condition_target, true);
    try s.apply(&e, .add_action);
    try expectFlagCreation(&s, &e, .action_target, false);
    try s.apply(&e, .{ .pick = .{ .kind = .action_kind } });
    try s.apply(&e, .{ .value = @intFromEnum(script.ActionKind.set_flag) });
    try expectFlagCreation(&s, &e, .action_target, true);
}

fn expectFlagCreation(s: *Workspace, e: *Editor, kind: script_command.PickKind, expected: bool) !void {
    const pick = script_command.Pick{ .kind = kind };
    try s.apply(e, .{ .pick = pick });
    s.query.text.insert("Missing flag", true);
    const view = hud.View.fromPixels(hud.View.reference);
    var pass = script_view.Pass{ .view = view, .pointer = .zero(), .nav = .{ .menu = .{ .confirm = true } } };
    script_view.paintPicker(s, &e.map, &pass, script_view.Layout.init(view), pick);
    try std.testing.expectEqual(expected, pass.command != null and pass.command.? == .new_flag);
    s.picker = null;
}

test "naming a flag in a picker creates it and links it in one undo step" {
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{};
    s.show(&e);
    try s.apply(&e, .add);
    try s.apply(&e, .add_choice);
    const pick = script_command.Pick{ .kind = .choice_flag };
    try s.apply(&e, .{ .pick = pick });
    s.query.text.insert("Met Luido", true);
    const view = hud.View.fromPixels(hud.View.reference);
    var pass = script_view.Pass{ .view = view, .pointer = .zero(), .nav = .{ .menu = .{ .confirm = true } } };
    script_view.paintPicker(&s, &e.map, &pass, script_view.Layout.init(view), pick);
    try s.apply(&e, pass.command.?);
    const flag = e.map.script.flags.items[0];
    try std.testing.expectEqualStrings("Met Luido", flag.name.items());
    try std.testing.expectEqual(flag.id, e.map.script.line(s.line_id).?.choices.items()[0].set_flag);
    try s.apply(&e, .{ .pick = pick });
    s.query.text.insert("  ", true);
    pass.command = null;
    script_view.paintPicker(&s, &e.map, &pass, script_view.Layout.init(view), pick);
    try std.testing.expect(pass.command == null or pass.command.? != .new_flag);
    s.query.text.insert("met luido ", true);
    pass.command = null;
    script_view.paintPicker(&s, &e.map, &pass, script_view.Layout.init(view), pick);
    try std.testing.expectEqual(flag.id, pass.command.?.value);
    _ = try e.undo();
    try std.testing.expectEqual(0, e.map.script.flags.items.len);
    try std.testing.expectEqual(0, e.map.script.line(s.line_id).?.choices.items()[0].set_flag);
}

test "a dropdown stays inside the window under every field" {
    for ([_]rl.Vector2{ @import("menu.zig").min_window, hud.View.reference, .init(3440, 1440) }) |size| {
        const l = script_view.Layout.init(hud.View.fromPixels(size));
        var y = l.right.y;
        while (y < l.right.y + l.right.height - board.row_height) : (y += 20) {
            const anchor = rl.Rectangle.init(l.right.x + l.right.width - 120, y, 110, board.row_height);
            for ([_]usize{ 0, 3, 90 }) |options| {
                const box, const rows = script_view.dropdown(l, anchor, options, 2);
                try std.testing.expect(rows >= @min(3, @max(1, options)));
                try std.testing.expect(box.y >= l.bounds.y and box.y + box.height <= l.bounds.y + l.bounds.height);
                try std.testing.expect(box.x >= l.bounds.x and box.x + box.width <= l.bounds.x + l.bounds.width);
                try std.testing.expect(!rl.checkCollisionRecs(box, anchor));
            }
        }
    }
}

test "a conversation lists its lines and unnamed ones go by their first words" {
    var e = Editor.init(null);
    defer e.deinit();
    var s = Workspace{};
    s.show(&e);
    try s.apply(&e, .add);
    const root = s.line_id;
    s.edit.?.text.insert("\nHalt.\nWho goes there?", true);
    try s.apply(&e, .add_line);
    const reply = s.line_id;
    var rows = script_view.listRows(&s, &e.map.script);
    try std.testing.expectEqual(3, rows.len);
    try std.testing.expectEqualStrings("Halt.", rows.get(0).label);
    try std.testing.expect(rows.get(1).active and rows.get(1).command.select_line == reply);
    try s.apply(&e, rows.get(0).command);
    try std.testing.expectEqual(root, s.line_id);
    rows = script_view.listRows(&s, &e.map.script);
    try std.testing.expect(rows.get(0).active and !rows.get(1).active);
}
