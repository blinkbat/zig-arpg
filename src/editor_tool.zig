const fixture = @import("editor_tool_fixture.zig");
const editor_border_tool = @import("editor_border_tool.zig");
const editor_location_tool = @import("editor_location_tool.zig");
const editor_grip = @import("editor_grip.zig");
const editor_box = @import("editor_box.zig");
const editor_wheel = @import("editor_wheel.zig");
const editor_pick = @import("editor_pick.zig");
const area_map = @import("areas.zig");
const map_bundle = @import("map_bundle.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const editor_fields = @import("editor_fields.zig");
const std = @import("std");
const rl = @import("raylib");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const terrain = arena.terrain;
const wardrobe = @import("wardrobe.zig");
const editor = @import("editor.zig");
const Editor = editor.Editor;
const Field = editor_fields.Field;
const Menu = editor.Menu;
const start_id = editor.start_id;
const settle_seconds = editor.settle_seconds;
const editor_input = @import("editor_input.zig");
const controls = @import("controls.zig");
const Input = editor_input.Input;
const V = rl.Vector3;
const pick_math = @import("pick.zig");
const heightHit = pick_math.heightHit;
const groundHit = pick_math.groundHit;
const SessionRequest = @import("editor_panel.zig").Request;
const drag_threshold = controls.drag_threshold;
const draggedFrom = controls.draggedFrom;
const testing = std.testing;

const v = V.init;

pub const Request = union(enum) { none, preview, looks: wardrobe.Looks, menu: Menu, session: SessionRequest, area: editor.AreaEdit };

pub fn sessionKey(in: Input) ?SessionRequest {
    if (in.has(.save)) return .{ .save = .{} };
    if (in.has(.playtest)) return .playtest;
    return null;
}

fn keyRequest(in: Input) ?Request {
    if (sessionKey(in)) |request| return .{ .session = request };
    if (in.has(.preview)) return .preview;
    return null;
}

// Separate undo entries must stay outside active gestures.
const entry_keys = [_]editor_input.Key{ .delete, .copy, .paste, .duplicate, .reroll };
const one_entry_keys = std.EnumSet(editor_input.Key).initMany(&(entry_keys ++ [_]editor_input.Key{ .undo, .redo }));

pub const Drag = struct {
    from: V,
    press: rl.Vector2,
    gesture: ?u32 = null,
    // A ramp or ladder drag changes the ground, so retain the grab height.
    level: ?f32 = null,

    fn ownsGesture(d: Drag, e: *const Editor) bool {
        return d.gesture != null and d.gesture == e.openGesture();
    }
};

test "right-clicking a bridge tip sets only that bridge's felling bank and undoes in one step" {
    var e = Editor.init(null);
    defer e.deinit();
    const a = try e.place(.{ .kind = .trunk_bridge, .x = -3, .z = 2, .yaw = 90, .shape = .{ .w = 6, .d = 1 } });
    const b = try e.place(.{ .kind = .snag_bridge, .x = 2, .z = 5, .shape = .{ .w = 4, .d = 1 } });
    e.select(a, false);
    e.select(b, true);
    var tool = Tool{};
    defer tool.deinit();
    const ray = rl.Ray{ .position = v(-0.2, 8, 2.25), .direction = v(0, -1, 0) };
    var in = Input{ .camera = e.orbit.camera(), .ray = ray, .look_pressed = true };
    _ = try tool.update(&e, in);
    in.look_pressed = false;
    in.look_released = true;
    const menu = (try tool.update(&e, in)).menu;
    try std.testing.expectEqual(@as(?u32, a), menu.placement_id);
    try std.testing.expect(std.mem.indexOfScalar(editor.Action, menu.actions.constSlice(), .fell_here) != null);
    try menu.choose(&e, .fell_here);
    try std.testing.expect(e.map.at(a).?.fell_from_far);
    try std.testing.expect(!e.map.at(b).?.fell_from_far);
    _ = try e.stepHistory(.{ .undo = true });
    try std.testing.expect(!e.map.at(a).?.fell_from_far);
    _ = try e.stepHistory(.{ .undo = true, .redo = true });
    try std.testing.expect(e.map.at(a).?.fell_from_far);
}

test "a bridge context menu picks from the ground after an undo on release" {
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .trunk_bridge, .x = 5, .z = 3, .shape = .{ .w = 6, .d = 1 } });
    try e.beginStroke();
    e.paint(-5, -5, false);
    try e.endStroke();
    try std.testing.expectEqual(terrain.step, e.groundNow().rise(-5, -5));

    var tool = Tool{};
    defer tool.deinit();
    var in = Input{ .camera = e.orbit.camera(), .ray = fixture.downAt(5, 5), .look_pressed = true };
    _ = try tool.update(&e, in);
    in.look_pressed = false;
    in.look_released = true;
    in.keys.insert(.undo);
    const menu = (try tool.update(&e, in)).menu;
    try std.testing.expectEqual(@as(?u32, id), menu.placement_id);
    try std.testing.expectEqual(@as(f32, 0), e.builtGround().rise(-5, -5));
}

const Stamp = struct { x: f32, z: f32, brush: editor.Brush, armed: editor.Armed, erase: bool, floor: terrain_grid.Floor };

pub const Tool = struct {
    drag: ?Drag = null,
    box: ?editor_box.BoxSelect = null,
    location: editor_location_tool.LocationTool = .{},
    border: editor_border_tool.BorderTool = .{},
    hover: ?u32 = null,
    wheel_idle: f32 = 0,
    wheel_mode: ?Field = null,
    wheel_gesture: editor.GestureClaim = .{},
    painting: bool = false,
    last_stamp: ?Stamp = null,
    cursor: ?V = null,
    right_press: ?rl.Vector2 = null,
    orbiting: bool = false,
    picker: editor_pick.Picker = .{},

    pub fn deinit(t: *Tool) void {
        t.border.clear();
    }

    fn holding(t: *const Tool) bool {
        return t.drag != null or t.box != null or t.painting;
    }

    fn endPaint(t: *Tool, e: *Editor) !void {
        if (!t.painting) return;
        t.painting = false;
        t.last_stamp = null;
        try e.endStroke();
    }

    fn stamp(t: *Tool, e: *Editor, from: ?V, point: V, erase: bool) void {
        const next = Stamp{ .x = point.x, .z = point.z, .brush = e.brush, .armed = e.armed, .erase = erase, .floor = e.map.floor() };
        var stamps = std.BoundedArray(V, 64){};
        if (from) |last| {
            const dx = point.x - last.x;
            const dz = point.z - last.z;
            const steps = terrain.halfCellSteps(dx, dz);
            for (1..@max(1, steps)) |i| {
                const fraction = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
                stamps.appendAssumeCapacity(V.init(last.x + dx * fraction, 0, last.z + dz * fraction));
                if (stamps.len == stamps.buffer.len) {
                    e.paintStamps(stamps.constSlice(), erase);
                    stamps.len = 0;
                }
            }
        }
        if (t.last_stamp == null or !std.meta.eql(t.last_stamp.?, next)) stamps.appendAssumeCapacity(point);
        e.paintStamps(stamps.constSlice(), erase);
        t.last_stamp = next;
    }

    pub fn endWheel(t: *Tool, e: *Editor) !void {
        try t.wheel_gesture.end(e);
        t.wheel_mode = null;
    }

    pub fn finishGesture(t: *Tool, e: *Editor) !void {
        try t.endWheel(e);
        try t.endPaint(e);
        if (t.drag) |d| if (d.ownsGesture(e)) try e.finishPlacementGesture();
        try e.endGesture();
        t.drag = null;
        t.box = null;
        t.location.cancel(e);
        t.right_press = null;
        t.orbiting = false;
        try t.border.endShape(e);
        t.border.clear();
    }

    pub fn beginDrag(t: *Tool, e: *Editor) !void {
        const reshapes = try e.beginPlacementDrag();
        if (t.drag) |*d| {
            d.gesture = e.openGesture();
            d.level = if (reshapes) d.from.y else null;
        }
    }

    pub fn update(t: *Tool, e: *Editor, in: Input) !Request {
        if (in.look_pressed) {
            t.right_press = if (in.over_ui) null else in.mouse;
            t.orbiting = false;
        }
        if (t.right_press) |press| {
            if (draggedFrom(press, in.mouse)) {
                t.right_press = null;
                t.orbiting = true;
            }
        }
        if (in.look and t.orbiting) e.orbit.look(in.mouse_delta.x, in.mouse_delta.y);
        const right_clicked = in.look_released and t.right_press != null;
        if (in.look_released) {
            t.right_press = null;
            t.orbiting = false;
        }
        if (in.pan.x != 0 or in.pan.y != 0) e.orbit.pan(in.pan.x, in.pan.y, in.dt);
        const pick_layer: pick_math.TerrainTarget = if (e.armed == .cover) .bed else .surface;
        const hit = t.picker.hitGround(in.ray, e.groundNow(), pick_layer);
        const last_cursor = t.cursor;
        t.cursor = if (in.over_ui) null else hit;
        t.location.grip = null;
        if (t.location.held != null) {
            try t.location.drag(e, in, t.cursor);
            return .none;
        }
        if (e.armed == .area_border) {
            if (t.holding() or !t.location.idle() or t.wheel_mode != null) try t.finishGesture(e);
            t.hover = null;
            if (try t.draftKeys(e, in, .border)) |request| return request;
            return if (try t.border.update(e, in, t.cursor, right_clicked)) |edit| .{ .area = edit } else .none;
        }
        t.border.clear();
        t.hover = if (in.over_ui) null else t.picker.pickAt(e, in.ray, hit);
        if (in.escape and (t.drag != null or t.box != null)) {
            if (t.drag) |d| if (d.ownsGesture(e)) try e.cancelGesture();
            t.drag = null;
            t.box = null;
            return .none;
        }
        if (e.armed.drawsLocation()) {
            if (!t.holding()) {
                try t.endWheel(e);
                if (try t.draftKeys(e, in, .location)) |request| return request;
                try t.location.draw(e, in, t.cursor, right_clicked);
                return .none;
            }
        } else t.location.cancel(e);
        if (in.escape and (in.pressed or right_clicked) and !in.over_ui and !t.painting) return .none;
        if (hit) |h| e.rollGhost(h.x, h.z) else e.ghost = null;
        if (!in.shift and t.drag == null and t.box == null) if (t.cursor) |cursor| {
            if (editor_location_tool.editableLocation(e)) |outline| {
                const point = area_map.Point{ cursor.x, cursor.z };
                t.location.grip = area_map.closedGrip(outline.points(), point, editor_grip.borderReach(e));
                if (t.location.grip) |grip| {
                    if (in.pressed or (right_clicked and grip.part == .point)) {
                        try t.endWheel(e);
                        try t.location.edit(e, in, outline.points(), grip, point, !in.pressed);
                        return .none;
                    }
                }
            }
        };

        if (t.wheel_mode != null) {
            t.wheel_idle += in.dt;
            if (t.wheel_idle > settle_seconds) try t.endWheel(e);
        }
        if (in.wheel != 0 and !in.over_ui) {
            const grabbed = if (t.hover) |id| e.selected(id) else false;
            if (!grabbed or t.drag != null) {
                e.orbit.zoom(in.wheel, e.map.floor());
            } else if (!t.wheel_gesture.foreign(e)) {
                const w = editor_wheel.wheelEdit(in.wheel, .{ .shift = in.shift, .alt = in.alt, .ctrl = in.ctrl });
                if (t.wheel_mode != w.field or !t.wheel_gesture.holds(e)) {
                    try t.endWheel(e);
                    try t.wheel_gesture.begin(e);
                    t.wheel_mode = w.field;
                }
                t.wheel_idle = 0;
                e.editFields(w, editor_wheel.Wheel.edit);
            }
        }

        if (t.drag) |*d| {
            if (in.down or (in.released and !in.over_ui)) {
                if (d.gesture == null and draggedFrom(d.press, in.mouse)) try t.beginDrag(e);
                const point = if (d.level) |y| heightHit(in.ray, y) else hit;
                if (d.ownsGesture(e)) if (point) |h| e.dragSelection(h.x - d.from.x, h.z - d.from.z);
            }
            if (!in.down) {
                if (d.ownsGesture(e)) try e.finishPlacementGesture();
                t.drag = null;
            }
        } else if (t.painting) {
            if (in.down or in.released) {
                if (t.cursor) |h| t.stamp(e, last_cursor, h, in.shift);
            }
            if (!in.down) try t.endPaint(e);
        } else if (t.box) |*b| {
            b.to = in.mouse;
            if (!in.down) {
                try editor_box.selectBox(e, b.*, in, in.size);
                t.box = null;
            }
        } else if (in.pressed and !in.over_ui) {
            try t.endWheel(e);
            switch (e.armed) {
                .kind, .favorite => if (e.ghost != null and (try e.placeGhost()) == null) e.refuse(e.ghost_state, e.armedKind().?),
                .ground, .cover, .relief, .shallows, .eraser => if (hit) |h| {
                    try e.beginStroke();
                    t.painting = true;
                    t.stamp(e, null, h, in.shift);
                },
                .water => |kind| if (hit) |h| try e.pour(h.x, h.z, if (in.shift) null else kind),
                .start => if (hit) |h| try e.placeStart(h.x, h.z),
                .area_border => unreachable,
                .none, .floor, .map_options, .skybox => if (t.hover) |id| {
                    if (in.shift) e.select(id, true) else if (!e.selected(id)) e.select(id, false);
                    if (e.selected(id)) if (hit) |h| {
                        t.drag = .{ .from = h, .press = in.mouse };
                    };
                } else {
                    t.box = .{ .from = in.mouse, .to = in.mouse, .add = in.shift };
                },
            }
        }

        if (in.keys.intersectWith(one_entry_keys).count() > 0) {
            try t.endPaint(e);
            try t.endWheel(e);
        }
        if (try e.stepHistory(.{ .undo = in.has(.undo), .redo = in.has(.redo) })) |looks| return .{ .looks = looks };
        if (e.gesture == null) inline for (entry_keys) |key| if (in.has(key)) switch (key) {
            .copy => try e.copySelection(),
            .paste => if (t.cursor) |at| try e.pasteAt(at),
            else => try e.perform(comptime map_placement.sameTag(editor.Action, key) orelse @compileError("entry key " ++ @tagName(key) ++ " has no handler"), null),
        };
        if (in.has(.focus)) try e.perform(comptime map_placement.sameTag(editor.Action, editor_input.Key.focus).?, null);
        if (right_clicked) {
            if (!t.holding() and !in.over_ui) {
                try t.endWheel(e);
                if (e.gesture == null) {
                    const surface = t.picker.hitGround(in.ray, e.groundNow(), .surface);
                    t.hover = t.picker.pickAt(e, in.ray, surface);
                    const picked = if (t.hover) |id| e.map.at(id) else null;
                    const at = if (picked != null and picked.?.kind.bridge()) e.bridgeLayout(picked.?).deckHit(in.ray) else surface;
                    if (e.menu(in.mouse, t.hover, at)) |m| return .{ .menu = m };
                }
            }
        }
        if (keyRequest(in)) |request| return request;
        if (in.has(.isolate)) return .{ .session = .isolate };
        if (in.escape) {
            if (t.painting) {
                try t.endPaint(e);
            } else if (e.hasSelection()) {
                e.deselect();
            } else if (e.armed != .none) {
                e.arm(.none);
            } else return .{ .session = .{ .transition = .leave } };
        }
        return .none;
    }

    fn draftKeys(t: *Tool, e: *Editor, in: Input, comptime draft: enum { location, border }) !?Request {
        if (in.escape or in.has(.undo) or in.has(.redo)) {
            const idle = switch (draft) {
                .location => t.location.idle(),
                .border => t.border.draft == .begin,
            };
            if (in.escape and idle) e.arm(.none);
            switch (draft) {
                .location => t.location.cancel(e),
                .border => t.border.clear(),
            }
            if (!idle and in.has(.undo)) return .none;
            if (try e.stepHistory(.{ .undo = in.has(.undo), .redo = in.has(.redo) })) |looks| return .{ .looks = looks };
            return .none;
        }
        if (keyRequest(in)) |request| return request;
        if (!in.over_ui and in.wheel != 0) e.orbit.zoom(in.wheel, e.map.floor());
        return null;
    }
};

test "undo during an area or location draft discards only the draft" {
    for ([_]editor.Armed{ .area_border, .{ .kind = .location } }) |armed| {
        var e = Editor.init(null);
        defer e.deinit();
        var t = Tool{};
        defer t.deinit();
        const crate = try e.place(.{ .kind = .crate, .x = -5, .z = -5 });
        e.arm(armed);
        for ([_][2]f32{ .{ 1, 1 }, .{ 4, 6 } }) |corner| {
            var click = fixture.frameAt(corner[0], corner[1], .init(100, 100));
            click.pressed = true;
            click.down = true;
            _ = try t.update(&e, click);
            click.pressed = false;
            click.down = false;
            click.released = true;
            _ = try t.update(&e, click);
        }
        try testing.expect(t.border.draft != .begin or !t.location.idle());
        var in = fixture.frameAt(4, 6, .init(100, 100));
        in.keys.insert(.undo);
        _ = try t.update(&e, in);
        try testing.expect(t.border.draft == .begin and t.location.idle());
        try testing.expect(e.map.at(crate) != null);
        _ = try t.update(&e, in);
        try testing.expect(e.map.at(crate) == null);
    }
}

test "pasting identical terrain keeps redo and Escape deselects the new cells" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    _ = try e.place(.{ .kind = .crate, .x = 3, .z = 3 });
    _ = try e.undo();
    try e.selectCells(&.{@intCast(terrain.cellAt(1, 1).?)});
    try e.copySelection();
    try testing.expect(e.canPaste());
    try e.pasteAt(v(2, 0, 2));
    try testing.expect(e.cellSelected(terrain.cellAt(2, 2).?) and e.canRedo());
    var in = fixture.frameAt(2, 2, .{ .x = 50, .y = 50 });
    in.escape = true;
    try testing.expect(try t.update(&e, in) == .none);
    try testing.expect(!e.hasSelection());
}

test "a held ramp drag invalidates ground only when the ramp moves" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const id = try e.place(.{ .kind = .ramp, .x = 0, .z = 0, .shape = jitter.defaultShape(.ramp) });
    e.select(id, false);
    try t.beginDrag(&e);
    _ = t.picker.pickAt(&e, fixture.downAt(0, 0), null);
    e.dragSelection(1, 0);
    const built = e.groundNow().serial;
    _ = t.picker.pickAt(&e, fixture.downAt(1, 0), null);
    const revision = e.placement_serial;
    e.dragSelection(1, 0);
    try testing.expectEqual(built, e.groundNow().serial);
    try testing.expectEqual(revision, e.placement_serial);
    e.dragSelection(1, 1);
    try testing.expect(e.groundNow().serial != built);
    try testing.expect(e.placement_serial != revision);
}

test "a ramp dragged across a step stays put under a held cursor" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    var painted = e.map.cells();
    while (painted.next()) |c| {
        if (terrain.center(c)[0] > 1.5) e.map.terrain.levels.put(c, 1);
    }
    e.ground_state = .lost;
    const id = try e.place(.{ .kind = .ramp, .x = 0, .z = 0, .shape = jitter.defaultShape(.ramp) });
    e.select(id, false);
    const look = v(-1, -1.11, 0);
    t.drag = .{ .from = groundHit(.{ .position = v(10, 12.3, 0), .direction = look }, e.groundNow()).?, .press = .{ .x = 100, .y = 100 } };
    var in = fixture.frameAt(0, 0, .{ .x = 140, .y = 100 });
    in.ray = .{ .position = v(10.2, 12.3, 0), .direction = look };
    in.down = true;
    var positions: [8]f32 = undefined;
    for (&positions) |*x| {
        _ = try t.update(&e, in);
        x.* = e.map.get(id).?.x;
    }
    try testing.expect(positions[0] > 0);
    for (positions[1..]) |x| try testing.expectEqual(positions[0], x);
}

test "right clicks and drags starting in a sidebar leave the camera still" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const orbit = e.orbit;
    var in = fixture.frameAt(4, 2, .{ .x = 100, .y = 100 });
    in.look_pressed = true;
    in.look = true;
    in.over_ui = true;
    in.mouse_delta = .init(10, 10);
    _ = try t.update(&e, in);
    in.look_pressed = false;
    in.over_ui = false;
    in.mouse.x += 200;
    _ = try t.update(&e, in);
    in.look = false;
    in.look_released = true;
    try testing.expect(try t.update(&e, in) == .none);
    try testing.expectEqualDeep(orbit, e.orbit);
}

test "returning to the press point after orbiting does not open a menu" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    var in = fixture.frameAt(4, 2, .{ .x = 100, .y = 100 });
    in.look_pressed = true;
    in.look = true;
    _ = try t.update(&e, in);
    in.look_pressed = false;
    const orbit = e.orbit;
    try testing.expect(!t.orbiting);
    in.mouse.x += drag_threshold;
    in.mouse_delta.x = drag_threshold;
    _ = try t.update(&e, in);
    try testing.expect(!std.meta.eql(orbit, e.orbit));
    in.mouse.x -= drag_threshold;
    in.look = false;
    in.look_released = true;
    try testing.expect(try t.update(&e, in) == .none);
}

test "finishing an edit for a file command validates drags and banks paint and gauges" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    _ = try e.place(.{ .kind = .tree, .x = 2, .z = 0 });
    var input = fixture.frameAt(0, 0, .{ .x = 10, .y = 10 });
    input.pressed = true;
    input.down = true;
    _ = try t.update(&e, input);
    input = fixture.frameAt(2, 0, .{ .x = 100, .y = 10 });
    input.down = true;
    _ = try t.update(&e, input);
    try t.finishGesture(&e);
    try testing.expectEqual(@as(f32, 0), e.map.get(id).?.x);
    try testing.expect(t.drag == null and e.gesture == null);
    e.markSaved();
    try e.beginGesture();
    e.setFloor(30, 30);
    try t.finishGesture(&e);
    try testing.expect(e.dirty() and e.gesture == null);
    e.markSaved();
    try e.beginStroke();
    t.painting = true;
    e.paint(0, 0, false);
    try t.finishGesture(&e);
    try testing.expect(e.dirty() and e.stroke == null and !t.painting);
}

test "dragging a group to the floor edge preserves its spacing and undoes as one move" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    e.setFloor(8, 8);
    e.moveStart(-2, -3);
    const a = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    const b = try e.place(.{ .kind = .tree, .x = 2, .z = 1 });
    e.select(a, false);
    e.select(b, true);
    e.select(start_id, true);
    try t.beginDrag(&e);
    e.dragSelection(6, -6);
    try e.finishPlacementGesture();
    try testing.expectEqual(v(2, 0, -1), v(e.map.at(a).?.x, 0, e.map.at(a).?.z));
    try testing.expectEqual(v(4, 0, 0), v(e.map.at(b).?.x, 0, e.map.at(b).?.z));
    try testing.expectEqual(v(0, 0, -4), e.startPosition());
    _ = try e.undo();
    try testing.expectEqual(v(0, 0, 0), v(e.map.at(a).?.x, 0, e.map.at(a).?.z));
    try testing.expectEqual(v(2, 0, 1), v(e.map.at(b).?.x, 0, e.map.at(b).?.z));
    try testing.expectEqual(v(-2, 0, -3), e.startPosition());
}

test "a mixed cliff drag rebuilds the final terrain once" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    terrain.paint(&e.map, -8, 8, 0, 8, 1);
    const shape = map_placement.Shape{ .w = 1.5, .d = 0.25 };
    const first = try e.place(.{ .kind = .ramp, .x = -4.25, .z = 0, .yaw = 90, .shape = shape });
    const cave = try e.place(.{ .kind = .cave, .x = 0.25, .z = -0.25, .yaw = 180 });
    const last = try e.place(.{ .kind = .ramp, .x = 4.25, .z = 0, .yaw = 90, .shape = shape });
    e.select(first, false);
    e.select(cave, true);
    e.select(last, true);
    try tool.beginDrag(&e);
    const before = e.groundNow().serial;
    e.dragSelection(0.5, 0);
    try e.finishPlacementGesture();
    try testing.expectEqual(before + 1, e.groundNow().serial);
    try testing.expectEqual(@as(f32, 0), e.map.at(cave).?.yaw);
    try testing.expectEqual(@as(f32, 4.75), e.map.at(last).?.x);
}

test "a drag that ends refused snaps back, a clear one is one entry, and wheel ticks bank as one gesture" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const a = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    _ = try e.place(.{ .kind = .tree, .x = 6, .z = 0 });
    const entries = e.history.entries.items.len;
    var in = fixture.frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    try testing.expect(e.selected(a));
    in = fixture.frameAt(3, 0, .{ .x = 140, .y = 100 });
    in.down = true;
    _ = try t.update(&e, in);
    in = fixture.frameAt(6, 0, .{ .x = 180, .y = 100 });
    in.down = true;
    _ = try t.update(&e, in);
    try testing.expectEqual(@as(f32, 6), e.map.get(a).?.x);
    _ = try t.update(&e, fixture.frameAt(6, 0, .{ .x = 180, .y = 100 }));
    try testing.expectEqual(@as(f32, 0), e.map.get(a).?.x);
    try testing.expectEqual(entries, e.history.entries.items.len);

    in = fixture.frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    in = fixture.frameAt(0, 3, .{ .x = 100, .y = 140 });
    in.down = true;
    _ = try t.update(&e, in);
    _ = try t.update(&e, fixture.frameAt(0, 3, .{ .x = 100, .y = 140 }));
    try testing.expectEqual(@as(f32, 3), e.map.get(a).?.z);
    try testing.expectEqual(entries + 1, e.history.entries.items.len);

    const yaw = e.map.get(a).?.yaw;
    for (0..4) |_| {
        in = fixture.frameAt(0, 3, .{ .x = 100, .y = 140 });
        in.wheel = 1;
        _ = try t.update(&e, in);
    }
    try testing.expectApproxEqAbs(@mod(yaw + 4 * editor_wheel.wheel_turn.step, 360), e.map.get(a).?.yaw, 0.001);
    for (0..40) |_| _ = try t.update(&e, fixture.frameAt(0, 3, .{ .x = 100, .y = 140 }));
    try testing.expectEqual(entries + 2, e.history.entries.items.len);
}

test "placement and paint gestures apply the release position before banking" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 2, .z = 2 });
    const entries = e.history.entries.items.len;
    var press = fixture.frameAt(2, 2, .init(100, 100));
    press.pressed = true;
    press.down = true;
    _ = try t.update(&e, press);
    var release = fixture.frameAt(5, 2, .init(140, 100));
    release.released = true;
    _ = try t.update(&e, release);
    try testing.expectEqual(@as(f32, 5), e.map.at(id).?.x);
    try testing.expectEqual(entries + 1, e.history.entries.items.len);
    _ = try e.stepHistory(.{ .undo = true });
    try testing.expectEqual(@as(f32, 2), e.map.at(id).?.x);

    e.arm(.{ .cover = .dirt });
    press = fixture.frameAt(-6.25, 2.25, .init(100, 100));
    press.pressed = true;
    press.down = true;
    _ = try t.update(&e, press);
    release = fixture.frameAt(-2.25, 2.25, .init(140, 100));
    release.released = true;
    _ = try t.update(&e, release);
    const finish = terrain.cellAt(-2.25, 2.25).?;
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover.at(finish));
    try testing.expectEqual(entries + 1, e.history.entries.items.len);
    _ = try e.stepHistory(.{ .undo = true });
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(finish));
}

test "Escape on release cancels a drag or box without changing selection or history" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    var cancel_press = fixture.frameAt(6, 0, .init(100, 100));
    cancel_press.pressed = true;
    cancel_press.down = true;
    cancel_press.escape = true;
    try testing.expect(try tool.update(&e, cancel_press) == .none);
    try testing.expect(tool.box == null);
    const id = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(id, false);
    const entries = e.history.entries.items.len;
    for ([_]f32{ 0, 6 }) |x| {
        var in = fixture.frameAt(x, 0, .init(100, 100));
        in.pressed = true;
        in.down = true;
        _ = try tool.update(&e, in);
        in = fixture.frameAt(x + 2, 0, .init(140, 100));
        in.down = true;
        _ = try tool.update(&e, in);
        try testing.expect(if (x == 0) e.map.at(id).?.x == 2 else tool.box != null);
        in.down = false;
        in.released = true;
        in.escape = true;
        _ = try tool.update(&e, in);
        try testing.expect(tool.drag == null and tool.box == null and e.openGesture() == null);
        try testing.expectEqual(@as(f32, 0), e.map.at(id).?.x);
        try testing.expect(e.selected(id));
        try testing.expectEqual(entries, e.history.entries.items.len);
    }
}

test "a held drag cannot move or cancel a replacement gesture" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    const first = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    const second = try e.place(.{ .kind = .tree, .x = -6, .z = 0 });
    var in = fixture.frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try tool.update(&e, in);
    in = fixture.frameAt(2, 0, .{ .x = 140, .y = 100 });
    in.down = true;
    _ = try tool.update(&e, in);
    try testing.expectEqual(@as(f32, 2), e.map.at(first).?.x);
    try e.endGesture();
    e.select(second, false);
    try e.beginGesture();
    const replacement = e.openGesture();
    in = fixture.frameAt(4, 0, .{ .x = 180, .y = 100 });
    in.down = true;
    _ = try tool.update(&e, in);
    try testing.expectEqual(@as(f32, 2), e.map.at(first).?.x);
    try testing.expectEqual(@as(f32, -6), e.map.at(second).?.x);
    in.escape = true;
    _ = try tool.update(&e, in);
    try testing.expectEqual(replacement, e.openGesture());
    try testing.expect(tool.drag == null);
}

test "scrolling over the selection preserves a held Look edit" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(id, false);
    var look = editor.GestureClaim{};
    try look.begin(&e);
    const leaves = (wardrobe.Looks{}).leaves;
    try testing.expect(try e.tailor(.leaves, leaves, .{ .slider = .{ .which = .red, .value = 11 } }));
    var in = fixture.frameAt(0, 0, .init(100, 100));
    in.wheel = 1;
    _ = try t.update(&e, in);
    try testing.expect(look.holds(&e));
    try testing.expectEqual(@as(f32, 0), e.map.at(id).?.yaw);
    try look.end(&e);
    _ = try e.undo();
    try testing.expect(e.map.at(id).?.tailoring.empty());
}

test "a wheel run that outlives a selection change undoes each selection's turn" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const a = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    const b = try e.place(.{ .kind = .tree, .x = 6, .z = 0 });
    e.select(a, false);
    var in = fixture.frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.wheel = 1;
    _ = try t.update(&e, in);
    e.select(b, false);
    in = fixture.frameAt(6, 0, .{ .x = 100, .y = 100 });
    in.wheel = 1;
    _ = try t.update(&e, in);
    try t.finishGesture(&e);
    try testing.expect(e.map.at(a).?.yaw != 0 and e.map.at(b).?.yaw != 0);
    _ = try e.undo();
    try testing.expectEqual(@as(f32, 0), e.map.at(b).?.yaw);
    try testing.expect(e.map.at(a).?.yaw != 0);
    _ = try e.undo();
    try testing.expectEqual(@as(f32, 0), e.map.at(a).?.yaw);
}

test "a brush stroke is one undo entry and a ladder ghost turns to face the cliff beside it" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    e.armed = .ground;
    e.brush = .{ .level = 1, .radius = 0.25 };
    var in = fixture.frameAt(0.25, 2.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    for (1..8) |k| {
        in = fixture.frameAt(0.25 + 0.5 * @as(f32, @floatFromInt(k)), 2.25, .{ .x = 100, .y = 100 });
        in.down = true;
        _ = try t.update(&e, in);
    }
    _ = try t.update(&e, fixture.frameAt(4, 2.25, .{ .x = 100, .y = 100 }));
    try testing.expectEqual(@as(usize, 1), e.history.entries.items.len);
    try testing.expectEqual(terrain.step, e.groundNow().rise(2.25, 2.25));
    try testing.expectEqual(@as(f32, 0), e.groundNow().rise(2.25, 1.75));
    e.armed = .{ .kind = .ladder };
    e.rollGhost(2.25, 1.8);
    try testing.expectEqual(@as(f32, 0), e.ghost.?.yaw);
    e.rollGhost(4.25, 2.25);
    try testing.expectEqual(@as(f32, 270), e.ghost.?.yaw);
    _ = try e.undo();
    try testing.expectEqual(@as(f32, 0), e.groundNow().rise(2.25, 2.25));
    _ = try e.redo();
    try testing.expectEqual(terrain.step, e.groundNow().rise(2.25, 2.25));
}

test "pasting during a cover stroke banks the cover first and stops the held brush" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    const original = try e.place(.{ .kind = .tree, .x = -4, .z = -4 });
    e.select(original, false);
    try e.copySelection();
    e.arm(.{ .cover = .dirt });
    const at = terrain.cellAt(2.25, 2.25).?;
    var in = fixture.frameAt(2.25, 2.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try tool.update(&e, in);
    in.pressed = false;
    in.keys.insert(.paste);
    _ = try tool.update(&e, in);
    in.keys.remove(.paste);
    _ = try tool.update(&e, in);
    try testing.expect(!tool.painting and e.stroke == null);
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.levels.at(at));
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 1), e.map.placements.items.len);
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover.at(at));
    _ = try e.undo();
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(at));
}

test "a held brush at a fixed point responds to changes in the brush and Shift" {
    var e = Editor.init(null);
    defer e.deinit();
    e.armed = .{ .cover = .dirt };
    e.brush.radius = 0.25;
    var tool = Tool{};
    defer tool.deinit();
    const at = terrain.cellAt(0.25, 0.25).?;
    var in = fixture.frameAt(0.25, 0.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try tool.update(&e, in);
    in.pressed = false;
    e.brush.border = .straight;
    _ = try tool.update(&e, in);
    try std.testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover.at(at));
    try std.testing.expectEqual(terrain.Border.straight, e.map.terrain.border.at(at));
    in.shift = true;
    _ = try tool.update(&e, in);
    try std.testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(at));
    try std.testing.expectEqual(terrain.Border.inherit, e.map.terrain.border.at(at));
    in.shift = false;
    _ = try tool.update(&e, in);
    in.down = false;
    _ = try tool.update(&e, in);
    try std.testing.expectEqual(@as(usize, 1), e.history.entries.items.len);
    _ = try e.undo();
    try std.testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(at));
}

test "a missed eraser stamp reserves no records and a failed drag restores earlier removals" {
    var e = Editor.init(null);
    defer e.deinit();
    const tree = try e.map.add(.{ .kind = .tree, .x = 0, .z = 0 });
    e.arm(.eraser);
    e.brush.radius = 0.25;
    try e.beginStroke();
    e.paint(4, 4, false);
    try testing.expectEqual(0, e.erased.capacity);
    e.paint(0, 0, false);
    try testing.expect(e.map.get(tree) == null);
    e.stroke.?.erase_failed = true;
    try testing.expectError(error.OutOfMemory, e.endStroke());
    try testing.expect(e.map.get(tree) != null and e.erased.items.len == 0);
}

test "batched eraser matches individual stamps across chunk boundaries for every shape" {
    for (std.enums.values(editor.Brush.Shape)) |shape| {
        var batch = Editor.init(null);
        defer batch.deinit();
        var single = Editor.init(null);
        defer single.deinit();
        for ([_]*Editor{ &batch, &single }) |e| {
            for (0..161) |i| {
                const x = @as(f32, @floatFromInt(i)) * 0.125 - 10;
                _ = try e.map.add(.{ .kind = .tree, .x = x, .z = if (i % 3 == 0) 0.25 else 0.2 });
            }
            e.arm(.eraser);
            e.brush = .{ .shape = shape, .radius = 0.25 };
            try e.beginStroke();
        }
        var tool = Tool{};
        defer tool.deinit();
        tool.stamp(&batch, v(-10, 0, 0), v(10, 0, 0), false);
        for (1..81) |i| single.paint(-10 + 20 * (@as(f32, @floatFromInt(i)) / 80), 0, false);
        try batch.endStroke();
        try single.endStroke();
        try testing.expectEqualDeep(single.map.placements.items, batch.map.placements.items);
        _ = try batch.undo();
        try testing.expectEqual(@as(usize, 161), batch.map.placements.items.len);
        _ = try batch.redo();
        try testing.expectEqualDeep(single.map.placements.items, batch.map.placements.items);
    }
}

test "one eraser drag clears paint, shallows and scenery live and restores them together" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const c = terrain.cellAt(0.25, 0.25).?;
    const end = terrain.cellAt(2.25, 0.25).?;
    e.map.terrain.cover.put(c, .red_clay);
    e.map.terrain.border.put(c, .jagged);
    e.map.terrain.water.put(c, terrain.WaterKind.clear.storeShallow());
    e.map.terrain.water.put(end, terrain.WaterKind.murkwater.storeShallow());
    const tree = try e.map.add(.{ .kind = .tree, .x = 1.25, .z = 0.25, .seed = 245 });
    const cap = try e.map.add(.{ .kind = .broadcap, .x = 0.25, .z = 0.25 });
    const outside = try e.map.add(.{ .kind = .flowers, .x = 0.25, .z = 0.75 });
    e.select(cap, false);
    e.arm(.eraser);
    e.brush.radius = 0.25;
    try testing.expect(e.selection.items.len == 0);
    var in = fixture.frameAt(0.25, 0.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    try testing.expect(e.map.at(cap) == null and e.changes.contains(cap));
    try testing.expect(e.groundNow().shallowsAt(0.25, 0.25) == null);
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(c));
    try testing.expectEqual(terrain.Border.inherit, e.map.terrain.border.at(c));
    in = fixture.frameAt(2.25, 0.25, .{ .x = 180, .y = 100 });
    in.released = true;
    _ = try t.update(&e, in);
    try testing.expect(e.map.at(tree) == null and e.map.at(outside) != null);
    try testing.expectEqual(terrain.dry, e.map.terrain.water.at(end));
    try testing.expectEqual(1, e.history.cursor);
    _ = try e.undo();
    try testing.expectEqual(245, e.map.at(tree).?.seed);
    try testing.expectEqual(cap, e.map.placements.items[1].id);
    try testing.expectEqual(terrain.Cover.red_clay, e.map.terrain.cover.at(c));
    try testing.expectEqual(terrain.Border.jagged, e.map.terrain.border.at(c));
    try testing.expectEqual(terrain.WaterKind.clear.storeShallow(), e.map.terrain.water.at(c));
    try testing.expectEqual(terrain.WaterKind.murkwater.storeShallow(), e.map.terrain.water.at(end));
    try e.beginStroke();
    e.paint(5, 5, false);
    try e.endStroke();
    try testing.expect(e.canRedo());
    _ = try e.redo();
    try testing.expect(e.map.at(tree) == null and e.map.at(cap) == null and e.map.at(outside) != null);
    try testing.expectEqual(terrain.dry, e.map.terrain.water.at(c));
}

test "the shallows brushes paint level ground, recolor it and erase with undo" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    e.brush.radius = 0.25;
    e.arm(.{ .shallows = .clear });
    var in = fixture.frameAt(0.25, 0.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    try t.finishGesture(&e);
    const ground = e.groundNow();
    try testing.expect(!ground.stranded_water);
    try testing.expectEqual(@as(f32, 0), ground.top(0.25, 0.25));
    try testing.expectEqual(-terrain.shallow_depth, ground.rise(0.25, 0.25));
    try testing.expect(ground.direct(.{ 0.75, 0, 0.25 }, .{ 0.25, 0.25 }));
    try testing.expect(ground.direct(.{ 0.25, -terrain.shallow_depth, 0.25 }, .{ 0.75, 0.25 }));
    const shallow = terrain.cellAt(0.25, 0.25).?;
    const dry = terrain.cellAt(0.75, 0.25).?;
    var paths = terrain.Paths{};
    defer paths.deinit();
    try paths.start(ground, shallow, false);
    try testing.expect(try paths.reach(dry, null));
    try testing.expectEqual(shallow, paths.after(dry));
    e.arm(.{ .shallows = .murkwater });
    _ = try t.update(&e, in);
    try t.finishGesture(&e);
    try testing.expectEqual(terrain.WaterKind.murkwater, e.groundNow().shallowsAt(0.25, 0.25).?.kind);
    in.shift = true;
    _ = try t.update(&e, in);
    try t.finishGesture(&e);
    try testing.expect(!e.groundNow().wet(0.25, 0.25));
    _ = try e.undo();
    try testing.expectEqual(terrain.WaterKind.murkwater, e.groundNow().shallowsAt(0.25, 0.25).?.kind);
    _ = try e.undo();
    try testing.expectEqual(terrain.WaterKind.clear, e.groundNow().shallowsAt(0.25, 0.25).?.kind);
}

test "the murkwater tool fills, converts and drains a single pond with undo" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    terrain.paint(&e.map, -2, 2, -2, 2, -1);
    terrain.paint(&e.map, 5, 7, -2, 2, -1);
    e.arm(.{ .water = .murkwater });
    var in = fixture.frameAt(0.25, 0.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    _ = try t.update(&e, in);
    const cell = terrain.cellAt(0.25, 0.25).?;
    const far_bank = terrain.cellAt(-1.25, 1.25).?;
    const murkwater = terrain.WaterKind.murkwater.store(0);
    try testing.expectEqual(murkwater, e.map.terrain.water.at(cell));
    try testing.expectEqual(murkwater, e.map.terrain.water.at(far_bank));
    try testing.expect(!e.groundNow().wet(5.75, 0.25));
    const height = e.groundNow().surfaceY(0.25, 0.25);
    e.arm(.{ .water = .clear });
    _ = try t.update(&e, in);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water.at(cell));
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water.at(far_bank));
    try testing.expectEqual(height, e.groundNow().surfaceY(0.25, 0.25));
    _ = try e.undo();
    try testing.expectEqual(murkwater, e.map.terrain.water.at(far_bank));
    e.arm(.{ .water = .murkwater });
    in.shift = true;
    _ = try t.update(&e, in);
    try testing.expect(!e.groundNow().wet(-1.25, 1.25));
    _ = try e.undo();
    try testing.expectEqual(murkwater, e.map.terrain.water.at(far_bank));
}

test "filling the Undercroft pool from the editor leaves the chamber floor dry" {
    var e = Editor.init(null);
    defer e.deinit();
    e.map = try map_bundle.loadBundled(map_bundle.default_cave);
    e.map.fill(.water, terrain.dry);
    var t = Tool{};
    defer t.deinit();
    const x: f32 = 2.25;
    const z: f32 = 2.25;
    const pool = terrain.cellAt(x, z).?;
    const chamber = terrain.cellAt(0, -3.75).?;
    try testing.expectEqual(@as(i8, -1), e.map.terrain.levels.at(pool));
    try testing.expectEqual(@as(i8, 0), e.map.terrain.levels.at(chamber));
    var input = fixture.frameAt(x, z, .{ .x = 100, .y = 100 });
    input.pressed = true;
    e.arm(.{ .water = .clear });
    _ = try t.update(&e, input);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water.at(pool));
    try testing.expect(e.groundNow().wet(x, z));
    try testing.expect(!e.groundNow().wet(0, -3.75));
    const taken = e.history.entries.items.len;
    _ = try t.update(&e, input);
    try testing.expectEqual(taken, e.history.entries.items.len);
    e.arm(.{ .water = .murkwater });
    _ = try t.update(&e, input);
    try testing.expectEqual(terrain.WaterKind.murkwater.store(0), e.map.terrain.water.at(pool));
    var painted = e.map.cells();
    while (painted.next()) |c| {
        if (e.map.terrain.water.at(c) != terrain.dry) try testing.expectEqual(@as(i8, -1), e.map.terrain.levels.at(c));
    }
    _ = try e.undo();
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water.at(pool));
    _ = try e.undo();
    try testing.expectEqual(terrain.dry, e.map.terrain.water.at(pool));
}

test "an oblique cover stroke hits the pond bed beneath the cursor" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -4, 4, -4, 4, -1);
    try e.pour(0, 0, .clear);
    const ray = rl.Ray{ .position = v(-3.6, 3, 0.25), .direction = v(0.6, -0.8, 0) };
    const ground = e.groundNow();
    const surface = pick_math.groundHit(ray, ground).?;
    const bed = pick_math.terrainHit(ray, ground, .bed).?;
    try testing.expect(ground.wet(surface.x, surface.z) and ground.wet(bed.x, bed.z));
    const surface_cell = terrain.cellAt(surface.x, surface.z).?;
    const bed_cell = terrain.cellAt(bed.x, bed.z).?;
    try testing.expect(surface_cell != bed_cell);
    e.armed = .{ .cover = .dirt };
    e.brush.radius = terrain.cell / 2;
    var t = Tool{};
    defer t.deinit();
    var in = fixture.frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.ray = ray;
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover.at(bed_cell));
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(surface_cell));
}

test "a cover stroke paints only the cover layer as one undo entry and Shift paints the base cover back" {
    var e = Editor.init(null);
    defer e.deinit();
    const serial = e.groundNow().serial;
    var t = Tool{};
    defer t.deinit();
    e.armed = .{ .cover = .dirt };
    e.brush = .{ .level = 3, .radius = 0.25 };
    var in = fixture.frameAt(0.25, 2.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    in = fixture.frameAt(1.25, 2.25, .{ .x = 100, .y = 100 });
    in.down = true;
    _ = try t.update(&e, in);
    _ = try t.update(&e, fixture.frameAt(1.25, 2.25, .{ .x = 100, .y = 100 }));
    try testing.expectEqual(@as(usize, 1), e.history.entries.items.len);
    const painted = terrain.cellAt(1.25, 2.25).?;
    const cover = &e.map.terrain.cover;
    try testing.expectEqual(terrain.Cover.dirt, cover.at(terrain.cellAt(0.75, 2.25).?));
    try testing.expectEqual(terrain.Cover.dirt, e.groundNow().cells.at(painted).cover);
    try testing.expectEqual(terrain.Cover.base, cover.at(terrain.cellAt(1.25, 2.75).?));
    try testing.expect(std.mem.allEqual(i8, e.map.terrain.levels.items, 0));
    in = fixture.frameAt(1.25, 2.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    in.shift = true;
    _ = try t.update(&e, in);
    _ = try t.update(&e, fixture.frameAt(1.25, 2.25, .{ .x = 100, .y = 100 }));
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(painted));
    _ = try e.undo();
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover.at(painted));
    _ = try e.undo();
    try testing.expectEqual(terrain.Cover.base, e.groundNow().cells.at(painted).cover);
    _ = try e.redo();
    try testing.expectEqual(terrain.Cover.dirt, e.groundNow().cells.at(painted).cover);
    try testing.expectEqual(serial, e.ground.serial);
}
