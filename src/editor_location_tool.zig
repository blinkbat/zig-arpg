const editor_tool = @import("editor_tool.zig");
const fixture = @import("editor_tool_fixture.zig");
const editor_grip = @import("editor_grip.zig");
const area_map = @import("areas.zig");
const map_format = @import("map_format.zig");
const map_placement = @import("placement.zig");
const std = @import("std");
const rl = @import("raylib");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const Editor = editor.Editor;
const editor_input = @import("editor_input.zig");
const controls = @import("controls.zig");
const Input = editor_input.Input;
const Placement = map_placement.Placement;
const V = rl.Vector3;
const draggedFrom = controls.draggedFrom;
const testing = std.testing;
const v = V.init;

const crossing_location = "Keep the location edges from crossing";

test "location picks follow the terrain hit and canceled drags cannot place" {
    var e = Editor.init(null);
    defer e.deinit();
    const bed = try e.map.add(.{ .kind = .location, .x = 4, .z = 3, .shape = .{ .w = 1, .d = 1 } });
    const surface = try e.map.add(.{ .kind = .location, .x = 6, .z = 3, .shape = .{ .w = 1, .d = 1 } });
    const ray = rl.Ray{ .position = v(10, 6, 3), .direction = v(-0.6, -0.8, 0) };
    var tool = editor_tool.Tool{ .location = .{ .from = v(4, 0, 3) } };
    defer tool.deinit();
    try std.testing.expectEqual(bed, tool.picker.pickAt(&e, ray, v(4, 0, 3)).?);
    try std.testing.expectEqual(surface, tool.picker.pickAt(&e, ray, v(6, 1, 3)).?);
    try tool.finishGesture(&e);
    try std.testing.expect(tool.location.from == null);
}

pub fn editableLocation(e: *const Editor) ?area_map.Polygon {
    if (e.armed != .none or e.selection.items.len != 1) return null;
    const p = e.firstPlacement() orelse return null;
    return if (p.kind == .location) p.region().outline() else null;
}

pub const LocationTool = struct {
    from: ?V = null,
    press: rl.Vector2 = .init(0, 0),
    path: area_map.Path = .{},
    grip: ?area_map.Grip = null,
    held: ?struct {
        path: area_map.Path,
        grip: area_map.Grip,
        drag: editor_grip.GripDrag,
        serial: u32,
        inserted: bool,
        blocked: bool = false,
    } = null,

    pub fn idle(t: *const LocationTool) bool {
        return t.from == null and t.path.len == 0;
    }

    pub fn cancel(t: *LocationTool, e: *Editor) void {
        if (t.from != null) e.ghost = null;
        t.from = null;
        t.path.len = 0;
        t.held = null;
        t.grip = null;
    }

    pub fn edit(t: *LocationTool, e: *Editor, in: Input, points: []const area_map.Point, grip: area_map.Grip, point: area_map.Point, remove: bool) !void {
        var path = try area_map.Path.fromSlice(points);
        var held = grip;
        if (remove) {
            if (path.len == 3) return e.say("A location needs at least three points", .{});
            _ = path.orderedRemove(held.index);
        } else if (held.part == .line) {
            held.index += 1;
            held.part = .point;
            path.insert(held.index, held.at) catch return e.say("This location has too many points", .{});
        }
        try e.beginGesture();
        if ((remove or grip.part == .line) and !e.reshapeLocation(&path)) {
            try e.cancelGesture();
            return e.say(crossing_location, .{});
        }
        if (remove) return e.endGesture();
        t.held = .{ .path = path, .grip = held, .drag = .{ .from = held.at, .grab = point, .press = in.mouse }, .serial = e.openGesture().?, .inserted = grip.part == .line };
    }

    pub fn drag(t: *LocationTool, e: *Editor, in: Input, cursor: ?V) !void {
        const d = &t.held.?;
        if (!e.continuesGesture(d.serial) or in.escape) {
            if (e.continuesGesture(d.serial)) try e.cancelGesture();
            t.held = null;
            return;
        }
        if (d.drag.target(in.mouse, cursor)) |target| {
            var at = target;
            if (!std.meta.eql(at, d.grip.at)) e.map.floor().clamp(&at[0], &at[1]);
            const old = &d.path.buffer[d.grip.index];
            if (!std.meta.eql(old.*, at)) {
                old.* = at;
                d.blocked = !e.reshapeLocation(&d.path);
            }
        }
        if (!in.down) {
            if (d.drag.moving and !d.inserted and std.meta.eql(d.path.buffer[d.grip.index], d.grip.at))
                try e.cancelGesture()
            else
                try e.endGesture();
            t.held = null;
        }
    }

    pub fn closes(t: *const LocationTool, e: *const Editor, point: area_map.Point) bool {
        const reach = editor_grip.borderReach(e);
        return t.path.len >= 3 and area_map.distanceSq(point, t.path.buffer[0]) <= reach * reach;
    }

    pub fn draw(t: *LocationTool, e: *Editor, in: Input, hovered: ?V, right_clicked: bool) !void {
        if (right_clicked and !in.over_ui) {
            _ = t.path.pop();
            return;
        }
        var cursor = hovered orelse {
            if (!in.down) t.from = null;
            e.ghost = null;
            return;
        };
        e.map.floor().clamp(&cursor.x, &cursor.z);
        const point = area_map.Point{ cursor.x, cursor.z };
        if (t.from) |from| {
            if (!draggedFrom(t.press, in.mouse)) {
                e.ghost = null;
                if (!in.down) {
                    t.from = null;
                    t.path.appendAssumeCapacity(.{ from.x, from.z });
                }
                return;
            }
            e.ghost = .{ .kind = .location, .x = (from.x + cursor.x) / 2, .z = (from.z + cursor.z) / 2, .shape = .{
                .w = @max(map_placement.limits(.location, .w).?[0], @abs(from.x - cursor.x)),
                .d = @max(map_placement.limits(.location, .d).?[0], @abs(from.z - cursor.z)),
            } };
            if (in.down) {
                e.ghost_state = e.checkGhost(e.ghost.?);
                return;
            }
            t.from = null;
        } else if (!in.pressed) {
            return;
        } else if (t.path.len == 0) {
            t.from = cursor;
            t.press = in.mouse;
            return;
        } else if (t.closes(e, point)) {
            var location = Placement{ .kind = .location, .x = 0, .z = 0, .light_round = 0 };
            if (!location.setOutline(t.path.constSlice())) {
                e.say("Close the location without crossing its edges", .{});
                return;
            }
            e.ghost = location;
        } else {
            t.path.append(point) catch {
                e.say("Click the first point to close the location", .{});
                return;
            };
            if (!area_map.simple(t.path.constSlice(), false)) {
                _ = t.path.pop();
                e.say(crossing_location, .{});
            }
            return;
        }
        if (try e.placeGhost()) |id| {
            t.cancel(e);
            e.arm(.none);
            e.select(id, false);
        } else {
            e.ghost = null;
            e.refuse(e.ghost_state, .location);
        }
    }
};

test "location corners close, reshape, cancel, delete and undo on the closing side" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = editor_tool.Tool{};
    defer t.deinit();
    const Pointer = struct {
        fn click(tool: *editor_tool.Tool, target: *Editor, point: [2]f32, right: bool) !void {
            var in = fixture.frameAt(point[0], point[1], .init(100, 100));
            in.pressed = !right;
            in.down = !right;
            in.look_pressed = right;
            _ = try tool.update(target, in);
            in.pressed = false;
            in.down = false;
            in.released = !right;
            in.look_pressed = false;
            in.look_released = right;
            _ = try tool.update(target, in);
        }
    };
    e.arm(.{ .kind = .location });
    try Pointer.click(&t, &e, .{ 1, 1 }, false);
    try Pointer.click(&t, &e, .{ 4, 6 }, false);
    try Pointer.click(&t, &e, .{ 4, 6 }, true);
    try testing.expectEqual(@as(usize, 1), t.location.path.len);
    for ([_][2]f32{ .{ 9, 1 }, .{ 9, 9 }, .{ 5, 5 }, .{ 1, 9 }, .{ 1, 1 } }) |point| try Pointer.click(&t, &e, point, false);
    const id = e.lead().?;
    try testing.expectEqual(@as(usize, 5), e.map.at(id).?.path.len);
    try testing.expectEqual(@as(usize, 1), e.history.cursor);
    try testing.expect(t.picker.pickAt(&e, fixture.downAt(5, 8), v(5, 0, 8)) == null);
    try testing.expectEqual(id, t.picker.pickAt(&e, fixture.downAt(5, 3), v(5, 0, 3)).?);
    var cancel_press = fixture.frameAt(1, 5, .init(100, 100));
    cancel_press.pressed = true;
    cancel_press.down = true;
    cancel_press.escape = true;
    _ = try t.update(&e, cancel_press);
    try testing.expect(t.location.held == null and e.openGesture() == null);
    try testing.expectEqual(@as(usize, 5), e.map.at(id).?.path.len);
    try Pointer.click(&t, &e, .{ 1, 5 }, false);
    try testing.expectEqual(@as(usize, 6), e.map.at(id).?.path.len);
    const before = e.history.cursor;
    const Release = enum { cancel, origin, moved };
    for (std.enums.values(Release)) |release| {
        var in = fixture.frameAt(1, 5, .init(100, 100));
        in.pressed = true;
        in.down = true;
        _ = try t.update(&e, in);
        in = fixture.frameAt(-2, 5, .init(50, 100));
        in.down = true;
        _ = try t.update(&e, in);
        try testing.expect(e.map.at(id).?.region().contains(-1, 5));
        if (release == .origin) in = fixture.frameAt(1, 5, .init(100, 100));
        in.escape = release == .cancel;
        in.released = true;
        in.down = false;
        _ = try t.update(&e, in);
        try testing.expectEqual(release == .moved, e.map.at(id).?.region().contains(-1, 5));
        if (release != .moved) try testing.expectEqual(before, e.history.cursor);
    }
    var cancel_remove = fixture.frameAt(-2, 5, .init(100, 100));
    cancel_remove.look_pressed = true;
    _ = try t.update(&e, cancel_remove);
    cancel_remove.look_pressed = false;
    cancel_remove.look_released = true;
    cancel_remove.escape = true;
    _ = try t.update(&e, cancel_remove);
    try testing.expectEqual(@as(usize, 6), e.map.at(id).?.path.len);
    try Pointer.click(&t, &e, .{ -2, 5 }, true);
    try testing.expectEqual(@as(usize, 5), e.map.at(id).?.path.len);
    _ = try e.undo();
    try testing.expect(e.map.at(id).?.region().contains(-1, 5));
    _ = try e.undo();
    try testing.expect(!e.map.at(id).?.region().contains(-1, 5));
}

test "a held location rectangle uses the placement cache and respects the limit" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = editor_tool.Tool{};
    defer t.deinit();
    const limit = arena.PlacementCap.limit(.locations);
    for (0..limit - 1) |_| _ = try e.map.add(.{ .kind = .location, .x = 0, .z = 0 });
    e.arm(.{ .kind = .location });
    var in = fixture.frameAt(2, 3, .{ .x = 50, .y = 50 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    in = fixture.frameAt(6, 8, .{ .x = 90, .y = 100 });
    in.down = true;
    _ = try t.update(&e, in);
    try testing.expect(e.ghost_footing_of != null);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    _ = try e.map.add(.{ .kind = .location, .x = 0, .z = 0 });
    _ = try t.update(&e, in);
    try testing.expectEqual(jitter.Refusal.full, e.ghost_state);
    in.down = false;
    in.released = true;
    _ = try t.update(&e, in);
    try testing.expect(e.ghost == null);
    try testing.expectEqual(limit, e.map.placements.items.len);
}

test "dragging a location creates one selectable rectangle and one undo entry" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = editor_tool.Tool{};
    defer t.deinit();
    e.arm(.{ .kind = .location });
    var in = fixture.frameAt(2, 3, .{ .x = 50, .y = 50 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    in = fixture.frameAt(6, 8, .{ .x = 90, .y = 100 });
    in.released = true;
    _ = try t.update(&e, in);
    const id = e.lead() orelse return error.NoSelectedLocation;
    const location = e.map.at(id).?;
    try testing.expectEqual(map_placement.Region{ .x0 = 2, .z0 = 3, .x1 = 6, .z1 = 8 }, location.region());
    try testing.expectEqual(id, t.picker.pickAt(&e, fixture.downAt(3, 4), v(3, 0, 4)).?);
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
}

test "location drag endpoints stay inside the active map" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = editor_tool.Tool{};
    defer t.deinit();
    const floor = e.map.floor();
    e.arm(.{ .kind = .location });
    var press = fixture.frameAt(-3 * floor.hx, -3 * floor.hz, .{ .x = 20, .y = 20 });
    press.pressed = true;
    press.down = true;
    _ = try t.update(&e, press);
    var release = fixture.frameAt(3 * floor.hx, 3 * floor.hz, .{ .x = 90, .y = 100 });
    release.released = true;
    _ = try t.update(&e, release);
    const location = e.map.at(e.lead() orelse return error.NoSelectedLocation).?;
    try testing.expectEqual(map_placement.Region{ .x0 = -floor.hx, .z0 = -floor.hz, .x1 = floor.hx, .z1 = floor.hz }, location.region());
    const data = try map_format.encode(&e.map);
    defer std.heap.page_allocator.free(data);
    var roundtrip = try map_format.parse(data);
    roundtrip.deinit();
}
