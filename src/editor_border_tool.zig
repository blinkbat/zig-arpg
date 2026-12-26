const editor_tool = @import("editor_tool.zig");
const fixture = @import("editor_tool_fixture.zig");
const editor_grip = @import("editor_grip.zig");
const area_map = @import("areas.zig");
const map_names = @import("map_names.zig");
const terrain_grid = @import("terrain_grid.zig");
const std = @import("std");
const rl = @import("raylib");
const editor = @import("editor.zig");
const Editor = editor.Editor;
const AreaEdit = editor.AreaEdit;
const editor_input = @import("editor_input.zig");
const Input = editor_input.Input;
const V = rl.Vector3;
const testing = std.testing;

const BorderShape = struct {
    base: area_map.Set,
    shown: area_map.Set,
    cut: usize,
    index: usize,
    drag: editor_grip.GripDrag,
    attempted: ?area_map.Point = null,
    added: bool,
    changed: bool,
    blocked: bool = false,

    pub fn at(s: *const BorderShape, floor: terrain_grid.Floor) area_map.Point {
        return s.shown.borderPath(s.cut, floor).buffer[s.index];
    }

    fn deinit(s: *BorderShape) void {
        s.base.deinit();
        s.shown.deinit();
    }
};

const BorderDraft = union(enum) {
    begin,
    draw: area_map.Path,
    triangle: area_map.Path,
    choose: struct { path: area_map.Path, split: area_map.Split },
    shape: BorderShape,

    pub fn points(draft: *const BorderDraft) []const area_map.Point {
        return switch (draft.*) {
            .begin, .shape => &.{},
            .draw, .triangle => |*path| path.constSlice(),
            .choose => |*ready| ready.path.constSlice(),
        };
    }
};

pub fn borderSnap(e: *const Editor, point: area_map.Point) ?area_map.Point {
    return e.map.areas.snap(e.map.floor(), point, editor_grip.borderReach(e));
}

fn refuseShape(e: *Editor, err: anyerror) !void {
    switch (err) {
        error.TooManyPoints => e.say("This border has too many points", .{}),
        error.InvalidAreaBorder => e.say("Area borders can meet but not cross", .{}),
        else => return err,
    }
}

pub const BorderTool = struct {
    draft: BorderDraft = .begin,
    revision: u64 = 0,
    grip: ?area_map.Grip = null,

    pub fn clear(t: *BorderTool) void {
        t.grip = null;
        if (t.draft != .begin) t.set(.begin);
    }

    fn set(t: *BorderTool, draft: BorderDraft) void {
        if (t.draft == .shape) t.draft.shape.deinit();
        t.draft = draft;
        t.revision +%= 1;
    }

    pub fn shownAreas(t: *const BorderTool, e: *const Editor) *const area_map.Set {
        return if (t.draft == .shape) &t.draft.shape.shown else &e.map.areas;
    }

    fn beginShape(t: *BorderTool, e: *Editor, in: Input, grip: area_map.Grip, point: area_map.Point) !void {
        const added = grip.part == .line;
        const index = grip.index + @intFromBool(added);
        var base = (if (added)
            e.map.areas.reshape(e.map.floor(), grip.cut, .{ .insert = .{ .index = index, .at = grip.at } })
        else
            e.map.areas.clone()) catch |err| return refuseShape(e, err);
        errdefer base.deinit();
        t.set(.{ .shape = .{
            .base = base,
            .shown = try base.clone(),
            .cut = grip.cut,
            .index = index,
            .drag = .{ .from = grip.at, .grab = point, .press = in.mouse },
            .added = added,
            .changed = added,
        } });
        t.grip = null;
    }

    fn dragShape(t: *BorderTool, e: *Editor, in: Input, cursor: ?V) !void {
        const shape = &t.draft.shape;
        const target = shape.drag.target(in.mouse, cursor);
        if (in.down or in.released) if (target) |to| move: {
            if (shape.attempted) |last| if (std.meta.eql(last, to)) break :move;
            if (shape.base.reshape(e.map.floor(), shape.cut, .{ .move = .{ .index = shape.index, .to = to } })) |next| {
                shape.shown.deinit();
                shape.shown = next;
                shape.changed = shape.added or !std.meta.eql(to, shape.drag.from);
                shape.blocked = false;
                t.revision +%= 1;
            } else |err| {
                if (err != error.InvalidAreaBorder) return err;
                shape.blocked = true;
            }
            shape.attempted = to;
        };
        if (!in.down) try t.endShape(e);
    }

    pub fn endShape(t: *BorderTool, e: *Editor) !void {
        if (t.draft != .shape) return;
        const shape = &t.draft.shape;
        if (shape.changed) {
            try e.reshapeAreas(shape.shown);
            shape.shown = .{};
        }
        t.clear();
    }

    fn removePoint(t: *BorderTool, e: *Editor, grip: area_map.Grip) !void {
        t.grip = null;
        if (grip.part == .end) return e.say("Drag a border's end along the edge to move it", .{});
        if (e.map.areas.cuts.items[grip.cut].isTriangle()) return e.say("An area needs at least three points", .{});
        var next = e.map.areas.reshape(e.map.floor(), grip.cut, .{ .remove = grip.index }) catch |err| return refuseShape(e, err);
        errdefer next.deinit();
        try e.reshapeAreas(next);
    }

    fn takeBackPoint(t: *BorderTool) !void {
        var path = try area_map.Path.fromSlice(t.draft.points());
        _ = path.pop();
        t.set(if (path.len == 0) .begin else if (t.draft == .triangle) .{ .triangle = path } else .{ .draw = path });
    }

    pub fn update(t: *BorderTool, e: *Editor, in: Input, hovered: ?V, right_clicked: bool) !?AreaEdit {
        t.grip = null;
        if (t.draft == .shape) {
            try t.dragShape(e, in, hovered);
            return null;
        }
        const cursor = hovered orelse return null;
        const point: area_map.Point = .{ cursor.x, cursor.z };
        if (t.draft == .begin and !in.shift) t.grip = e.map.areas.grip(e.map.floor(), point, editor_grip.borderReach(e));
        if (right_clicked) {
            if (t.draft != .begin) {
                try t.takeBackPoint();
                return null;
            }
            if (t.grip) |grip| if (grip.part != .line) {
                try t.removePoint(e, grip);
                return null;
            };
            if (e.map.areas.containing(point)) |index| return .{ .rename = index };
            if (e.map.areas.faces.items.len == 0 and e.map.floor().contains(point[0], point[1])) return .name_floor;
            return null;
        }
        if (!in.pressed) return null;
        if (t.grip) |grip| {
            try t.beginShape(e, in, grip, point);
            return null;
        }
        if (t.draft == .choose) {
            const side = t.draft.choose.split.side(point) orelse return null;
            const path = t.draft.choose.path;
            t.clear();
            return .{ .add = .{ .path = path, .side = side } };
        }
        const floor = e.map.floor();
        const hit = if (t.draft == .triangle) null else borderSnap(e, point);
        var path = try area_map.Path.fromSlice(t.draft.points());
        if (hit == null and !floor.contains(point[0], point[1])) return null;
        path.append(hit orelse point) catch {
            try refuseShape(e, error.TooManyPoints);
            return null;
        };
        if (t.draft == .triangle or (t.draft == .begin and hit == null)) {
            if (path.len == 2 and !area_map.simple(path.constSlice(), false)) {
                e.say("Choose a different corner", .{});
                return null;
            }
            if (path.len == 3) {
                if (!e.map.areas.canEnclose(floor, path.constSlice())) {
                    e.say("Draw a triangle inside one area", .{});
                    return null;
                }
                t.clear();
                return .{ .add = .{ .path = path, .side = .inside } };
            }
            t.set(.{ .triangle = path });
        } else if (hit != null and path.len > 1) {
            const split = e.map.areas.preview(floor, path.constSlice()) catch {
                e.say("Draw the border through one area", .{});
                return null;
            };
            t.set(.{ .choose = .{ .path = path, .split = split } });
        } else t.set(.{ .draw = path });
        return null;
    }
};

test "three interior clicks request a named triangle without a floor title or side choice" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = editor_tool.Tool{};
    defer tool.deinit();
    e.arm(.area_border);
    var click = fixture.frameAt(-4, -3, .init(100, 100));
    click.pressed = true;
    try testing.expect(try tool.update(&e, click) == .none);
    try testing.expect(tool.border.draft == .triangle);
    click.ray = fixture.downAt(4, -3);
    try testing.expect(try tool.update(&e, click) == .none);
    click.ray = fixture.downAt(1, -3);
    try testing.expect(try tool.update(&e, click) == .none);
    try testing.expectEqual(@as(usize, 2), tool.border.draft.points().len);
    click.ray = fixture.downAt(0, 5);
    const request = try tool.update(&e, click);
    try testing.expect(request == .area and request.area == .add and request.area.add.side == .inside);
    try testing.expect(tool.border.draft == .begin and !e.canUndo());
    try e.editArea(request.area, map_names.boundedName("Grove"));
    try testing.expectEqualStrings("Grove", e.map.areas.titleAt(.{ 0, 0 }).?.constSlice());
    try testing.expectEqualStrings("Grove", e.map.areas.titleAt(.{ -2, 1 }).?.constSlice());
    try testing.expectEqualStrings(e.map.areas.base.constSlice(), e.map.areas.titleAt(.{ -3, 1 }).?.constSlice());
    _ = try e.undo();
    try testing.expect(e.map.areas.titleAt(.{ 0, 0 }) == null);
    _ = try e.redo();
    try testing.expectEqualStrings("Grove", e.map.areas.titleAt(.{ 0, 0 }).?.constSlice());
}

test "right click backs up a triangle and Escape discards the draft" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = editor_tool.Tool{};
    defer tool.deinit();
    e.arm(.area_border);
    var click = fixture.frameAt(0, 0, .init(100, 100));
    click.pressed = true;
    _ = try tool.update(&e, click);
    click.ray = fixture.downAt(2, 0);
    _ = try tool.update(&e, click);
    click.pressed = false;
    click.look_pressed = true;
    _ = try tool.update(&e, click);
    click.look_pressed = false;
    click.look_released = true;
    _ = try tool.update(&e, click);
    try testing.expect(tool.border.draft == .triangle and tool.border.draft.points().len == 1);
    click.look_released = false;
    click.escape = true;
    _ = try tool.update(&e, click);
    try testing.expect(tool.border.draft == .begin and e.armed == .area_border and !e.canUndo());
}

test "area tool draws along shared edges, chooses a side and requests a rename" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = editor_tool.Tool{};
    defer tool.deinit();
    e.arm(.area_border);
    const wall = e.map.halfX();
    var click = fixture.frameAt(0, 0, .{ .x = 100, .y = 100 });
    click.look_pressed = true;
    try testing.expect(try tool.update(&e, click) == .none);
    click.look_pressed = false;
    click.look_released = true;
    const name_floor = try tool.update(&e, click);
    try testing.expect(name_floor == .area and name_floor.area == .name_floor);
    try e.editArea(name_floor.area, map_names.boundedName("Coast"));
    try testing.expectEqualStrings("Coast", e.map.areas.titleAt(.{ -wall, 0 }).?.constSlice());
    _ = try e.undo();
    try testing.expect(e.map.areas.titleAt(.{ -wall, 0 }) == null);
    _ = try e.redo();
    click.look_released = false;
    click.ray = fixture.downAt(-wall, 0);
    click.pressed = true;
    try testing.expect(try tool.update(&e, click) == .none);
    click.ray = fixture.downAt(0, -3);
    try testing.expect(try tool.update(&e, click) == .none);
    click.ray = fixture.downAt(wall, 0);
    try testing.expect(try tool.update(&e, click) == .none);
    try testing.expect(tool.border.draft == .choose);
    click.ray = fixture.downAt(0, -5);
    const place = try tool.update(&e, click);
    try testing.expect(place == .area and place.area == .add);
    try e.editArea(place.area, map_names.boundedName("Quarry"));
    try testing.expectEqualStrings("Quarry", e.map.areas.titleAt(.{ 0, -5 }).?.constSlice());
    click.pressed = false;
    click.look_pressed = true;
    try testing.expect(try tool.update(&e, click) == .none);
    click.look_pressed = false;
    click.look_released = true;
    const rename = try tool.update(&e, click);
    try testing.expect(rename == .area and rename.area == .rename and rename.area.rename == 1);
}

test "area points drag, split a line and delete, each as one undo entry" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = editor_tool.Tool{};
    defer tool.deinit();
    e.arm(.area_border);
    const wall = e.map.halfX();
    const floor = e.map.floor();
    const path = try area_map.Path.fromSlice(&.{ .{ -wall, 0 }, .{ 0, 0 }, .{ wall, 0 } });
    try e.editArea(.{ .add = .{ .path = path, .side = .second } }, map_names.boundedName("Quarry"));
    const Pointer = struct {
        fn drag(t: *editor_tool.Tool, target: *Editor, from: [2]f32, to: [2]f32) !void {
            var in = fixture.frameAt(from[0], from[1], .{ .x = 100, .y = 100 });
            in.pressed = true;
            in.down = true;
            _ = try t.update(target, in);
            in = fixture.frameAt(to[0], to[1], if (std.meta.eql(from, to)) in.mouse else .{ .x = 200, .y = 200 });
            in.down = true;
            _ = try t.update(target, in);
            const revision = t.border.revision;
            _ = try t.update(target, in);
            try testing.expectEqual(revision, t.border.revision);
            in.down = false;
            in.released = true;
            _ = try t.update(target, in);
        }

        fn rightClick(t: *editor_tool.Tool, target: *Editor, at: [2]f32) !editor_tool.Request {
            var in = fixture.frameAt(at[0], at[1], .{ .x = 100, .y = 100 });
            in.look_pressed = true;
            _ = try t.update(target, in);
            in.look_pressed = false;
            in.look_released = true;
            return t.update(target, in);
        }
    };
    const start = e.history.cursor;

    try Pointer.drag(&tool, &e, .{ 0.1, 0 }, .{ 2.1, 3 });
    try testing.expectEqual(start + 1, e.history.cursor);
    try testing.expectApproxEqAbs(@as(f32, 2), e.map.areas.borderPath(0, floor).buffer[1][0], 0.001);
    try testing.expectApproxEqAbs(@as(f32, 3), e.map.areas.borderPath(0, floor).buffer[1][1], 0.001);
    try testing.expectEqualStrings("Quarry", e.map.areas.titleAt(.{ 2, 2 }).?.constSlice());
    _ = try e.undo();
    try testing.expectEqual(area_map.Point{ 0, 0 }, e.map.areas.borderPath(0, floor).buffer[1]);

    try Pointer.drag(&tool, &e, .{ 4, 0 }, .{ 4, -3 });
    try testing.expectEqual(start + 1, e.history.cursor);
    try testing.expectEqual(@as(usize, 4), e.map.areas.borderPath(0, floor).len);
    try testing.expectApproxEqAbs(@as(f32, -3), e.map.areas.borderPath(0, floor).buffer[2][1], 0.001);
    try testing.expect(try Pointer.rightClick(&tool, &e, .{ 4, -3 }) == .none);
    try testing.expectEqual(start + 2, e.history.cursor);
    try testing.expectEqual(@as(usize, 3), e.map.areas.borderPath(0, floor).len);

    try Pointer.drag(&tool, &e, .{ 0, 0 }, .{ 0, 0 });
    try Pointer.drag(&tool, &e, .{ 0, 0 }, .{ 0, floor.hz + 5 });
    try testing.expectEqual(start + 2, e.history.cursor);
    try testing.expect(try Pointer.rightClick(&tool, &e, .{ -wall, 0 }) == .none);
    try testing.expectEqual(start + 2, e.history.cursor);

    var in = fixture.frameAt(0.1, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try tool.update(&e, in);
    in.pressed = false;
    in.mouse.x = 200;
    in.ray = fixture.downAt(2.1, 3);
    _ = try tool.update(&e, in);
    try testing.expect(tool.border.draft.shape.changed);
    in.ray = fixture.downAt(0.1, 0);
    _ = try tool.update(&e, in);
    in.down = false;
    in.released = true;
    _ = try tool.update(&e, in);
    try testing.expect(tool.border.draft == .begin);
    try testing.expectEqual(start + 2, e.history.cursor);

    in = fixture.frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try tool.update(&e, in);
    in.pressed = false;
    in.mouse.x = 200;
    in.ray = fixture.downAt(0, 5);
    _ = try tool.update(&e, in);
    in.escape = true;
    _ = try tool.update(&e, in);
    try testing.expect(tool.border.draft == .begin);
    try testing.expectEqual(start + 2, e.history.cursor);

    in = fixture.frameAt(4, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.shift = true;
    _ = try tool.update(&e, in);
    try testing.expect(tool.border.draft == .draw);
    in.ray = fixture.downAt(4, -4);
    _ = try tool.update(&e, in);
    try testing.expectEqual(@as(usize, 2), tool.border.draft.draw.len);
    try testing.expect(try Pointer.rightClick(&tool, &e, .{ 4, -4 }) == .none);
    try testing.expectEqual(@as(usize, 1), tool.border.draft.draw.len);
}
