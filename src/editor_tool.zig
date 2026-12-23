const area_map = @import("areas.zig");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const prompts = @import("prompt_text.zig");
const editor_history = @import("editor_history.zig");
const editor_fields = @import("editor_fields.zig");
const Icon = prompts.Icon;
const std = @import("std");
const rl = @import("raylib");
const map_settings = @import("map_settings.zig");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const centipede = @import("twinned_centipede.zig");
const terrain = arena.terrain;
const wardrobe = @import("wardrobe.zig");
const editor = @import("editor.zig");
const Editor = editor.Editor;
const Orbit = editor.Orbit;
const Field = editor_fields.Field;
const Menu = editor.Menu;
const SceneRevision = editor_history.SceneRevision;
const listed = editor_fields.listed;
const start_id = editor.start_id;
const settle_seconds = editor.settle_seconds;
const editor_input = @import("editor_input.zig");
const controls = @import("controls.zig");
const Input = editor_input.Input;
const Placement = map_placement.Placement;
const V = rl.Vector3;
const v = V.init;
const gpa = std.heap.page_allocator;

const pick_math = @import("pick.zig");
const Bounds = @import("paper.zig").Bounds;
const heightHit = pick_math.heightHit;
const groundHit = pick_math.groundHit;

pub const Request = union(enum) { none, preview, looks: wardrobe.Looks, menu: Menu, session: SessionRequest, area: editor.AreaEdit };

const SessionRequest = @import("editor_panel.zig").Request;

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

const grip_reach = 0.015;
const crossing_location = "Keep the location edges from crossing";

// Separate undo entries must stay outside active gestures.
const entry_keys = [_]editor_input.Key{ .delete, .copy, .paste, .duplicate, .reroll };
const one_entry_keys = std.EnumSet(editor_input.Key).initMany(&(entry_keys ++ [_]editor_input.Key{ .undo, .redo }));

const drag_threshold = controls.drag_threshold;
const dragged = controls.dragged;
const draggedFrom = controls.draggedFrom;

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

pub const BoxSelect = struct {
    from: rl.Vector2,
    to: rl.Vector2,
    add: bool,

    pub fn span(from: rl.Vector2, to: rl.Vector2) rl.Rectangle {
        return .init(@min(from.x, to.x), @min(from.y, to.y), @abs(to.x - from.x), @abs(to.y - from.y));
    }

    fn rowWindow(bounds: rl.Rectangle, projector: *const @import("retro.zig").Projector, floor: terrain.Window, j: usize) terrain.Window {
        var row = terrain.Window{ .i0 = floor.i0, .i1 = floor.i1, .j0 = j, .j1 = j };
        if (projector.projection.m15 != 1 or projector.view.m4 != 0 or projector.settings.value(.curve) != 0) return row;
        const left = terrain.center(terrain.index(row.i0, j));
        const right = terrain.center(terrain.index(row.i1, j));
        const start = projector.project(v(left[0], 0, left[1])).x;
        const end = projector.project(v(right[0], 0, right[1])).x;
        if (@abs(end - start) < 1) return row;
        const count: f32 = @floatFromInt(row.i1 - row.i0);
        const a = (bounds.x - 1 - start) / (end - start);
        const b = (bounds.x + bounds.width + 1 - start) / (end - start);
        row.i1 = floor.i0 + @as(usize, @intFromFloat(@ceil(count * std.math.clamp(@max(a, b), 0, 1))));
        row.i0 = floor.i0 + @as(usize, @intFromFloat(count * std.math.clamp(@min(a, b), 0, 1)));
        return row;
    }

    fn contains(r: rl.Rectangle, p: rl.Vector2) bool {
        return p.x >= r.x and p.x <= r.x + r.width and p.y >= r.y and p.y <= r.y + r.height;
    }
};

fn pickBound(e: *const Editor, p: *const Placement) ?Bounds {
    if (p.kind == .location or p.kind == .twinned_centipede or p.kind.bridge()) return null;
    return e.bound(p.*);
}

fn pick(e: *const Editor, ray: rl.Ray, surface: ?V, bounds: []?Bounds, rebuild: bool) ?u32 {
    var near = pick_math.Nearest{};
    var location: ?u32 = null;
    for (e.map.placements.items, 0..) |*p, i| {
        const bound = if (rebuild or bounds.len == 0) pickBound(e, p) else bounds[i];
        if (rebuild and bounds.len != 0) bounds[i] = bound;
        if (bound) |sphere| {
            near.offer(ray, sphere, i);
            continue;
        }
        if (p.kind == .location) {
            if (surface) |at| {
                if (p.region().contains(at.x, at.z)) location = p.id;
            }
            continue;
        }
        if (p.kind == .twinned_centipede) {
            const body = centipede.restingBody(arena.standing(p.*), arena.facingOf(p.yaw));
            for (body) |joint| {
                const at = v(joint.x, e.riseAt(joint.x, joint.z), joint.z);
                near.offer(ray, .{ .center = centipede.marks.lockPoint(at), .radius = centipede.marks.radius() }, i);
            }
        } else if (p.kind.bridge()) {
            const span = e.bridgeLayout(p.*);
            const at = span.deckHit(ray) orelse continue;
            const q = span.local(at.x, at.z);
            const score = 0.05 + 0.75 * @abs(q.x) / span.widthAt(q.y / span.run);
            if (score < near.score) near = .{ .index = i, .score = score };
        }
    }
    if (pick_math.rayHitsSphere(ray, e.startPickCenter(), editor.start_marker.pick_radius)) |s| if (s < near.score) return start_id;
    if (near.index) |i| return e.map.placements.items[i].id;
    return location;
}

test "hovering either head or the middle picks the same centipede" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    const id = try e.place(.{ .kind = .twinned_centipede, .x = 4, .z = 3, .yaw = 125 });
    _ = e.groundNow();
    const body = centipede.restingBody(v(4, 0, 3), arena.facingOf(125));
    for (body) |joint| try std.testing.expectEqual(id, tool.pickAt(&e, downAt(joint.x, joint.z), joint).?);
    try std.testing.expect(tool.pickAt(&e, downAt(7, 3), null) == null);
}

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
    _ = try e.stepHistory(true, false);
    try std.testing.expect(!e.map.at(a).?.fell_from_far);
    _ = try e.stepHistory(true, true);
    try std.testing.expect(e.map.at(a).?.fell_from_far);
}

test "location picks follow the terrain hit and canceled drags cannot place" {
    var e = Editor.init(null);
    defer e.deinit();
    const bed = try e.map.add(.{ .kind = .location, .x = 4, .z = 3, .shape = .{ .w = 1, .d = 1 } });
    const surface = try e.map.add(.{ .kind = .location, .x = 6, .z = 3, .shape = .{ .w = 1, .d = 1 } });
    const ray = rl.Ray{ .position = v(10, 6, 3), .direction = v(-0.6, -0.8, 0) };
    var tool = Tool{ .location_from = v(4, 0, 3) };
    defer tool.deinit();
    try std.testing.expectEqual(bed, tool.pickAt(&e, ray, v(4, 0, 3)).?);
    try std.testing.expectEqual(surface, tool.pickAt(&e, ray, v(6, 1, 3)).?);
    try tool.finishGesture(&e);
    try std.testing.expect(tool.location_from == null);
}

test "a pick prefers scene objects and falls back to the last overlapping location" {
    var e = Editor.init(null);
    defer e.deinit();
    _ = try e.place(.{ .kind = .location, .x = 4, .z = 3, .shape = .{ .w = 6, .d = 4 } });
    const location = try e.place(.{ .kind = .location, .x = 4, .z = 3, .shape = .{ .w = 4, .d = 2 } });
    var tool = Tool{};
    defer tool.deinit();
    const ray = downAt(4, 3);
    const ground = v(4, 0, 3);
    try std.testing.expectEqual(@as(?u32, location), tool.pickAt(&e, ray, ground));
    e.moveStart(4, 3);
    try std.testing.expectEqual(@as(?u32, start_id), tool.pickAt(&e, ray, ground));
    e.moveStart(0, 0);
    const tree = try e.place(.{ .kind = .tree, .x = 4, .z = 3 });
    try std.testing.expectEqual(@as(?u32, tree), tool.pickAt(&e, ray, ground));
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
    var in = Input{ .camera = e.orbit.camera(), .ray = downAt(5, 5), .look_pressed = true };
    _ = try tool.update(&e, in);
    in.look_pressed = false;
    in.look_released = true;
    in.keys.insert(.undo);
    const menu = (try tool.update(&e, in)).menu;
    try std.testing.expectEqual(@as(?u32, id), menu.placement_id);
    try std.testing.expectEqual(@as(f32, 0), e.builtGround().rise(-5, -5));
}

pub const Wheel = struct {
    field: Field,
    amount: f32,

    fn edit(w: Wheel, p: *Placement, fields: []const Field) void {
        if (w.field != .scale) return editor_fields.FieldShift.apply(.{ .field = w.field, .delta = w.amount }, p, fields);
        if (listed(fields, .scale)) p.scale *= 1 + w.amount;
    }
};

const Modifier = enum { Shift, Alt, Ctrl };

const WheelMode = struct { field: Field, name: []const u8, step: f32, fine: f32 };

const wheel_turn = WheelMode{ .field = .yaw, .name = "yaw", .step = 7.5, .fine = 7.5 };

const wheel_modes = std.EnumArray(Modifier, WheelMode).init(.{
    .Shift = .{ .field = .scale, .name = "scale", .step = 0.04, .fine = 0.005 },
    .Alt = .{ .field = .lean, .name = "lean", .step = 0.5, .fine = 0.1 },
    .Ctrl = .{ .field = .lean_dir, .name = "lean dir", .step = 10, .fine = 10 },
});

pub const wheel_hints = hints: {
    var rows: [1 + std.enums.values(Modifier).len]struct { field: Field, text: [:0]const u8 } = undefined;
    rows[0] = .{ .field = wheel_turn.field, .text = controls.actionHint(Icon.wheel.text(), wheel_turn.name) };
    for (std.enums.values(Modifier), 1..) |m, i| {
        const mode = wheel_modes.get(m);
        rows[i] = .{ .field = mode.field, .text = controls.actionHint(prompts.cap(@tagName(m)) ++ "+" ++ Icon.wheel.text(), mode.name) };
    }
    break :hints rows;
};

pub fn wheelEdit(wheel: f32, shift: bool, alt: bool, ctrl: bool) Wheel {
    const fine = ctrl and (shift or alt);
    const held = std.EnumArray(Modifier, bool).init(.{ .Shift = shift, .Alt = alt, .Ctrl = ctrl });
    const mode = for (std.enums.values(Modifier)) |m| {
        if (held.get(m)) break wheel_modes.get(m);
    } else wheel_turn;
    return .{ .field = mode.field, .amount = wheel * (if (fine) mode.fine else mode.step) };
}

const Stamp = struct { x: f32, z: f32, brush: editor.Brush, armed: editor.Armed, erase: bool, floor: terrain_grid.Floor };

const GripDrag = struct {
    from: area_map.Point,
    grab: area_map.Point,
    press: rl.Vector2,
    moving: bool = false,

    fn target(d: *GripDrag, mouse: rl.Vector2, cursor: ?V) ?area_map.Point {
        if (draggedFrom(d.press, mouse)) d.moving = true;
        if (!d.moving) return null;
        const c = cursor orelse return null;
        return .{ d.from[0] + (c.x - d.grab[0]), d.from[1] + (c.z - d.grab[1]) };
    }
};

const BorderShape = struct {
    base: area_map.Set,
    shown: area_map.Set,
    cut: usize,
    index: usize,
    drag: GripDrag,
    attempted: ?area_map.Point = null,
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

pub const Tool = struct {
    drag: ?Drag = null,
    box: ?BoxSelect = null,
    location_from: ?V = null,
    location_press: rl.Vector2 = .init(0, 0),
    location_path: area_map.Path = .{},
    location_grip: ?area_map.Grip = null,
    location_drag: ?struct {
        path: area_map.Path,
        grip: area_map.Grip,
        drag: GripDrag,
        serial: u32,
        inserted: bool,
        blocked: bool = false,
    } = null,
    border: BorderDraft = .begin,
    border_revision: u64 = 0,
    border_grip: ?area_map.Grip = null,
    hover: ?u32 = null,
    wheel_idle: f32 = 0,
    wheel_mode: ?Field = null,
    wheel_gesture: editor.GestureClaim = .{},
    painting: bool = false,
    last_stamp: ?Stamp = null,
    cursor: ?V = null,
    right_press: ?rl.Vector2 = null,
    orbiting: bool = false,
    ground_hit: ?struct { ray: rl.Ray, serial: u64, target: pick_math.TerrainTarget, point: ?V } = null,
    pick_hit: ?struct { ray: rl.Ray, revision: SceneRevision, surface: ?V, id: ?u32 } = null,
    pick_bounds: std.ArrayListUnmanaged(?Bounds) = .{},
    pick_bounds_revision: ?editor_history.PlacementRevision = null,

    fn hitGround(t: *Tool, ray: rl.Ray, ground: *const terrain.Ground, target: pick_math.TerrainTarget) ?V {
        if (t.ground_hit) |hit| {
            if (hit.serial == ground.serial and hit.target == target and std.meta.eql(hit.ray, ray)) return hit.point;
        }
        const point = pick_math.terrainHit(ray, ground, target);
        t.ground_hit = .{ .ray = ray, .serial = ground.serial, .target = target, .point = point };
        return point;
    }

    pub fn deinit(t: *Tool) void {
        t.clearBorder();
        t.pick_bounds.deinit(gpa);
    }

    fn pickAt(t: *Tool, e: *const Editor, ray: rl.Ray, surface: ?V) ?u32 {
        const revision = e.sceneRevision();
        if (t.pick_hit) |hit| {
            if (std.meta.eql(revision, hit.revision) and std.meta.eql(ray, hit.ray) and std.meta.eql(surface, hit.surface)) return hit.id;
        }
        const rebuild = !std.meta.eql(t.pick_bounds_revision, @as(?editor_history.PlacementRevision, revision.geometry));
        if (rebuild) {
            const count = e.map.placements.items.len;
            t.pick_bounds.resize(gpa, count) catch t.pick_bounds.clearRetainingCapacity();
            t.pick_bounds_revision = if (t.pick_bounds.items.len == count) revision.geometry else null;
        }
        const id = pick(e, ray, surface, t.pick_bounds.items, rebuild);
        t.pick_hit = .{ .ray = ray, .revision = revision, .surface = surface, .id = id };
        return id;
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

    fn cancelLocation(t: *Tool, e: *Editor) void {
        if (t.location_from != null) e.ghost = null;
        t.location_from = null;
        t.location_path.len = 0;
        t.location_drag = null;
        t.location_grip = null;
    }

    pub fn finishGesture(t: *Tool, e: *Editor) !void {
        try t.endWheel(e);
        try t.endPaint(e);
        if (t.drag) |d| if (d.ownsGesture(e)) try e.finishPlacementGesture();
        try e.endGesture();
        t.drag = null;
        t.box = null;
        t.cancelLocation(e);
        t.right_press = null;
        t.orbiting = false;
        try t.endShape(e);
        t.clearBorder();
    }

    fn beginDrag(t: *Tool, e: *Editor) !void {
        const reshapes = try e.beginPlacementDrag();
        if (t.drag) |*d| {
            d.gesture = e.openGesture();
            d.level = if (reshapes) d.from.y else null;
        }
    }

    fn moveDrag(t: *Tool, e: *Editor, dx: f32, dz: f32) void {
        const revision = e.sceneRevision().geometry;
        const refresh_bounds = !e.ground_stale and std.meta.eql(t.pick_bounds_revision, @as(?editor_history.PlacementRevision, revision));
        const bounds = if (refresh_bounds) t.pick_bounds.items else null;
        e.dragSelection(dx, dz, bounds, refreshDragBound);
        if (refresh_bounds and !e.ground_stale) t.pick_bounds_revision = e.sceneRevision().geometry;
    }

    fn refreshDragBound(bounds: ?[]?Bounds, e: *const Editor, index: usize, p: *const Placement) void {
        const cache = bounds orelse return;
        if (!e.ground_stale) cache[index] = pickBound(e, p);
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
        const hit = t.hitGround(in.ray, e.groundNow(), pick_layer);
        const last_cursor = t.cursor;
        t.cursor = if (in.over_ui) null else hit;
        t.location_grip = null;
        if (t.location_drag != null) {
            try t.dragLocation(e, in);
            return .none;
        }
        if (e.armed == .area_border) {
            if (t.holding() or t.location_path.len != 0 or t.wheel_mode != null or t.location_from != null) try t.finishGesture(e);
            t.hover = null;
            return t.updateBorder(e, in, right_clicked);
        }
        t.clearBorder();
        t.hover = if (in.over_ui) null else t.pickAt(e, in.ray, hit);
        if (in.escape and (t.drag != null or t.box != null)) {
            if (t.drag) |d| if (d.ownsGesture(e)) try e.cancelGesture();
            t.drag = null;
            t.box = null;
            return .none;
        }
        if (e.armed.drawsLocation()) {
            if (!t.holding()) {
                try t.endWheel(e);
                return t.drawLocation(e, in, right_clicked);
            }
        } else t.cancelLocation(e);
        if (in.escape and (in.pressed or right_clicked) and !in.over_ui and !t.painting) return .none;
        if (hit) |h| e.rollGhost(h.x, h.z) else e.ghost = null;
        if (!in.shift and t.drag == null and t.box == null) if (t.cursor) |cursor| {
            if (editableLocation(e)) |outline| {
                const point = area_map.Point{ cursor.x, cursor.z };
                t.location_grip = area_map.closedGrip(outline.points(), point, borderReach(e));
                if (t.location_grip) |grip| {
                    if (in.pressed or (right_clicked and grip.part == .point)) {
                        try t.endWheel(e);
                        try t.editLocation(e, in, outline.points(), grip, point, !in.pressed);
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
                e.orbit.zoom(in.wheel);
            } else if (!t.wheel_gesture.foreign(e)) {
                const w = wheelEdit(in.wheel, in.shift, in.alt, in.ctrl);
                if (t.wheel_mode != w.field or !t.wheel_gesture.holds(e)) {
                    try t.endWheel(e);
                    try t.wheel_gesture.begin(e);
                    t.wheel_mode = w.field;
                }
                t.wheel_idle = 0;
                e.editFields(w, Wheel.edit);
            }
        }

        if (t.drag) |*d| {
            if (in.down or (in.released and !in.over_ui)) {
                if (d.gesture == null and draggedFrom(d.press, in.mouse)) try t.beginDrag(e);
                const point = if (d.level) |y| heightHit(in.ray, y) else hit;
                if (d.ownsGesture(e)) if (point) |h| t.moveDrag(e, h.x - d.from.x, h.z - d.from.z);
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
                try selectBox(e, b.*, in, in.size);
                t.box = null;
            }
        } else if (in.pressed and !in.over_ui) {
            try t.endWheel(e);
            switch (e.armed) {
                .kind, .favorite => if (e.ghost != null and (try e.placeGhost()) == null) e.refuse(e.ghost_state, e.armedKind().?),
                .ground, .cover, .shallows, .eraser => if (hit) |h| {
                    try e.beginStroke();
                    t.painting = true;
                    t.stamp(e, null, h, in.shift);
                },
                .water => |kind| if (hit) |h| try e.pour(h.x, h.z, if (in.shift) null else kind),
                .start => if (hit) |h| try e.placeStart(h.x, h.z),
                .area_border => unreachable,
                .none, .floor, .skybox => if (t.hover) |id| {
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
        if (try e.stepHistory(in.has(.undo), in.has(.redo))) |looks| return .{ .looks = looks };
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
                    const surface = t.hitGround(in.ray, e.groundNow(), .surface);
                    t.hover = t.pickAt(e, in.ray, surface);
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

    pub fn editableLocation(e: *const Editor) ?area_map.Polygon {
        if (e.armed != .none or e.selection.items.len != 1) return null;
        const p = e.firstPlacement() orelse return null;
        return if (p.kind == .location) p.region().outline() else null;
    }

    fn editLocation(t: *Tool, e: *Editor, in: Input, points: []const area_map.Point, grip: area_map.Grip, point: area_map.Point, remove: bool) !void {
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
        t.location_drag = .{ .path = path, .grip = held, .drag = .{ .from = held.at, .grab = point, .press = in.mouse }, .serial = e.openGesture().?, .inserted = grip.part == .line };
    }

    fn dragLocation(t: *Tool, e: *Editor, in: Input) !void {
        const d = &t.location_drag.?;
        if (!e.continuesGesture(d.serial) or in.escape) {
            if (e.continuesGesture(d.serial)) try e.cancelGesture();
            t.location_drag = null;
            return;
        }
        if (d.drag.target(in.mouse, t.cursor)) |target| {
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
            t.location_drag = null;
        }
    }

    pub fn closesLocation(t: *const Tool, e: *const Editor, point: area_map.Point) bool {
        const reach = borderReach(e);
        return t.location_path.len >= 3 and area_map.distanceSq(point, t.location_path.buffer[0]) <= reach * reach;
    }

    fn draftKeys(t: *Tool, e: *Editor, in: Input, comptime draft: enum { location, border }) !?Request {
        if (in.escape or in.has(.undo) or in.has(.redo)) {
            const idle = switch (draft) {
                .location => t.location_from == null and t.location_path.len == 0,
                .border => t.border == .begin,
            };
            if (in.escape and idle) e.arm(.none);
            switch (draft) {
                .location => t.cancelLocation(e),
                .border => t.clearBorder(),
            }
            if (try e.stepHistory(in.has(.undo), in.has(.redo))) |looks| return .{ .looks = looks };
            return .none;
        }
        if (keyRequest(in)) |request| return request;
        if (!in.over_ui and in.wheel != 0) e.orbit.zoom(in.wheel);
        return null;
    }

    fn drawLocation(t: *Tool, e: *Editor, in: Input, right_clicked: bool) !Request {
        if (try t.draftKeys(e, in, .location)) |request| return request;
        if (right_clicked and !in.over_ui) {
            _ = t.location_path.pop();
            return .none;
        }
        var cursor = t.cursor orelse {
            if (!in.down) t.location_from = null;
            e.ghost = null;
            return .none;
        };
        e.map.floor().clamp(&cursor.x, &cursor.z);
        const point = area_map.Point{ cursor.x, cursor.z };
        if (t.location_from) |from| {
            if (!draggedFrom(t.location_press, in.mouse)) {
                e.ghost = null;
                if (!in.down) {
                    t.location_from = null;
                    t.location_path.appendAssumeCapacity(.{ from.x, from.z });
                }
                return .none;
            }
            e.ghost = .{ .kind = .location, .x = (from.x + cursor.x) / 2, .z = (from.z + cursor.z) / 2, .shape = .{
                .w = @max(map_placement.limits(.location, .w).?[0], @abs(from.x - cursor.x)),
                .d = @max(map_placement.limits(.location, .d).?[0], @abs(from.z - cursor.z)),
            } };
            if (in.down) {
                e.ghost_state = e.checkGhost(e.ghost.?);
                return .none;
            }
            t.location_from = null;
        } else if (!in.pressed) {
            return .none;
        } else if (t.location_path.len == 0) {
            t.location_from = cursor;
            t.location_press = in.mouse;
            return .none;
        } else if (t.closesLocation(e, point)) {
            var location = Placement{ .kind = .location, .x = 0, .z = 0, .light_round = 0 };
            if (!location.setOutline(t.location_path.constSlice())) {
                e.say("Close the location without crossing its edges", .{});
                return .none;
            }
            e.ghost = location;
        } else {
            t.location_path.append(point) catch {
                e.say("Click the first point to close the location", .{});
                return .none;
            };
            if (!area_map.simple(t.location_path.constSlice(), false)) {
                _ = t.location_path.pop();
                e.say(crossing_location, .{});
            }
            return .none;
        }
        if (try e.placeGhost()) |id| {
            t.cancelLocation(e);
            e.arm(.none);
            e.select(id, false);
        } else {
            e.ghost = null;
            e.refuse(e.ghost_state, .location);
        }
        return .none;
    }

    fn clearBorder(t: *Tool) void {
        t.border_grip = null;
        if (t.border != .begin) t.setBorder(.begin);
    }

    fn setBorder(t: *Tool, draft: BorderDraft) void {
        if (t.border == .shape) t.border.shape.deinit();
        t.border = draft;
        t.border_revision +%= 1;
    }

    fn borderReach(e: *const Editor) f32 {
        return zoomedReach(e, grip_reach);
    }

    pub fn zoomedReach(e: *const Editor, per_distance: f32) f32 {
        return @max(0.2, e.orbit.dist * per_distance);
    }

    pub fn borderSnap(e: *const Editor, point: area_map.Point) ?area_map.Point {
        return e.map.areas.snap(e.map.floor(), point, borderReach(e));
    }

    pub fn shownAreas(t: *const Tool, e: *const Editor) *const area_map.Set {
        return if (t.border == .shape) &t.border.shape.shown else &e.map.areas;
    }

    fn refuseShape(e: *Editor, err: anyerror) !void {
        switch (err) {
            error.TooManyPoints => e.say("This border has too many points", .{}),
            error.InvalidAreaBorder => e.say("Area borders can meet but not cross", .{}),
            else => return err,
        }
    }

    fn beginShape(t: *Tool, e: *Editor, in: Input, grip: area_map.Grip, point: area_map.Point) !void {
        const added = grip.part == .line;
        const index = grip.index + @intFromBool(added);
        var base = (if (added)
            e.map.areas.reshape(e.map.floor(), grip.cut, .{ .insert = .{ .index = index, .at = grip.at } })
        else
            e.map.areas.clone()) catch |err| return refuseShape(e, err);
        errdefer base.deinit();
        t.setBorder(.{ .shape = .{
            .base = base,
            .shown = try base.clone(),
            .cut = grip.cut,
            .index = index,
            .drag = .{ .from = grip.at, .grab = point, .press = in.mouse },
            .changed = added,
        } });
        t.border_grip = null;
    }

    fn dragShape(t: *Tool, e: *Editor, in: Input) !void {
        const shape = &t.border.shape;
        const target = shape.drag.target(in.mouse, t.cursor);
        if (in.down or in.released) if (target) |to| move: {
            if (shape.attempted) |last| if (std.meta.eql(last, to)) break :move;
            if (shape.base.reshape(e.map.floor(), shape.cut, .{ .move = .{ .index = shape.index, .to = to } })) |next| {
                shape.shown.deinit();
                shape.shown = next;
                shape.changed = true;
                shape.blocked = false;
                t.border_revision +%= 1;
            } else |err| {
                if (err != error.InvalidAreaBorder) return err;
                shape.blocked = true;
            }
            shape.attempted = to;
        };
        if (!in.down) try t.endShape(e);
    }

    fn endShape(t: *Tool, e: *Editor) !void {
        if (t.border != .shape) return;
        const shape = &t.border.shape;
        if (shape.changed) {
            try e.reshapeAreas(shape.shown);
            shape.shown = .{};
        }
        t.clearBorder();
    }

    fn removeBorderPoint(t: *Tool, e: *Editor, grip: area_map.Grip) !void {
        t.border_grip = null;
        if (grip.part == .end) return e.say("Drag a border's end along the edge to move it", .{});
        if (e.map.areas.cuts.items[grip.cut].isTriangle()) return e.say("An area needs at least three points", .{});
        var next = e.map.areas.reshape(e.map.floor(), grip.cut, .{ .remove = grip.index }) catch |err| return refuseShape(e, err);
        errdefer next.deinit();
        try e.reshapeAreas(next);
    }

    fn takeBackPoint(t: *Tool) !void {
        var path = try area_map.Path.fromSlice(t.border.points());
        _ = path.pop();
        t.setBorder(if (path.len == 0) .begin else if (t.border == .triangle) .{ .triangle = path } else .{ .draw = path });
    }

    fn updateBorder(t: *Tool, e: *Editor, in: Input, right_clicked: bool) !Request {
        if (try t.draftKeys(e, in, .border)) |request| return request;
        t.border_grip = null;
        if (t.border == .shape) {
            try t.dragShape(e, in);
            return .none;
        }
        const cursor = t.cursor orelse return .none;
        const point: area_map.Point = .{ cursor.x, cursor.z };
        if (t.border == .begin and !in.shift) t.border_grip = e.map.areas.grip(e.map.floor(), point, borderReach(e));
        if (right_clicked) {
            if (t.border != .begin) {
                try t.takeBackPoint();
                return .none;
            }
            if (t.border_grip) |grip| if (grip.part != .line) {
                try t.removeBorderPoint(e, grip);
                return .none;
            };
            if (e.map.areas.containing(point)) |index| return .{ .area = .{ .rename = index } };
            if (e.map.areas.faces.items.len == 0 and e.map.floor().contains(point[0], point[1])) return .{ .area = .name_floor };
            return .none;
        }
        if (!in.pressed) return .none;
        if (t.border_grip) |grip| {
            try t.beginShape(e, in, grip, point);
            return .none;
        }
        if (t.border == .choose) {
            const side = t.border.choose.split.side(point) orelse return .none;
            const path = t.border.choose.path;
            t.clearBorder();
            return .{ .area = .{ .add = .{ .path = path, .side = side } } };
        }
        const floor = e.map.floor();
        const hit = if (t.border == .triangle) null else borderSnap(e, point);
        var path = try area_map.Path.fromSlice(t.border.points());
        if (hit == null and !floor.contains(point[0], point[1])) return .none;
        path.append(hit orelse point) catch {
            try refuseShape(e, error.TooManyPoints);
            return .none;
        };
        if (t.border == .triangle or (t.border == .begin and hit == null)) {
            if (path.len == 2 and !area_map.simple(path.constSlice(), false)) {
                e.say("Choose a different corner", .{});
                return .none;
            }
            if (path.len == 3) {
                if (!e.map.areas.canEnclose(floor, path.constSlice())) {
                    e.say("Draw a triangle inside one area", .{});
                    return .none;
                }
                t.clearBorder();
                return .{ .area = .{ .add = .{ .path = path, .side = .inside } } };
            }
            t.setBorder(.{ .triangle = path });
        } else if (hit != null and path.len > 1) {
            const split = e.map.areas.preview(floor, path.constSlice()) catch {
                e.say("Draw the border through one area", .{});
                return .none;
            };
            t.setBorder(.{ .choose = .{ .path = path, .split = split } });
        } else t.setBorder(.{ .draw = path });
        return .none;
    }

    fn selectBox(e: *Editor, b: BoxSelect, in: Input, size: rl.Vector2) !void {
        if (!b.add) e.deselect();
        const existing = e.selection.items.len;
        if (!dragged(b.to.x - b.from.x, 0) and !dragged(0, b.to.y - b.from.y)) return;
        const projector = @import("retro.zig").Projector.init(in.camera, size, &in.filter);
        const bounds = BoxSelect.span(b.from, b.to);
        for (e.map.placements.items) |p| {
            const point = projector.projectClipped(e.groundPoint(p)) orelse continue;
            if (BoxSelect.contains(bounds, point) and std.mem.indexOfScalar(u32, e.selection.items[0..existing], p.id) == null)
                try e.appendToSelection(p.id);
        }
        if (projector.projectClipped(e.startMarker())) |start| {
            if (BoxSelect.contains(bounds, start) and !e.selected(start_id)) try e.appendToSelection(start_id);
        }
        var cells = std.ArrayListUnmanaged(terrain.CellId){};
        defer cells.deinit(gpa);
        const floor = terrain.Window.floor(e.map.halfX(), e.map.halfZ());
        for (floor.j0..floor.j1 + 1) |j| {
            var row = BoxSelect.rowWindow(bounds, &projector, floor, j).cells();
            while (row.next()) |c| {
                const m = terrain.center(c);
                const point = projector.projectClipped(e.overlayPoint(m[0], m[1])) orelse continue;
                if (BoxSelect.contains(bounds, point)) try cells.append(gpa, @intCast(c));
            }
        }
        try e.selectOrderedCells(&cells);
    }
};

const testing = std.testing;

fn frameAt(x: f32, z: f32, mouse: rl.Vector2) Input {
    return .{ .camera = (Orbit{}).camera(), .ray = downAt(x, z), .mouse = mouse, .dt = @import("driver.zig").frame_dt };
}

fn downAt(x: f32, z: f32) rl.Ray {
    return .{ .position = v(x, 10, z), .direction = v(0, -1, 0) };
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
    var in = frameAt(2, 2, .{ .x = 50, .y = 50 });
    in.escape = true;
    try testing.expect(try t.update(&e, in) == .none);
    try testing.expect(!e.hasSelection());
}

test "location corners close, reshape, cancel, delete and undo on the closing side" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const Pointer = struct {
        fn click(tool: *Tool, target: *Editor, point: [2]f32, right: bool) !void {
            var in = frameAt(point[0], point[1], .init(100, 100));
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
    try testing.expectEqual(@as(usize, 1), t.location_path.len);
    for ([_][2]f32{ .{ 9, 1 }, .{ 9, 9 }, .{ 5, 5 }, .{ 1, 9 }, .{ 1, 1 } }) |point| try Pointer.click(&t, &e, point, false);
    const id = e.lead().?;
    try testing.expectEqual(@as(usize, 5), e.map.at(id).?.path.len);
    try testing.expectEqual(@as(usize, 1), e.history.cursor);
    try testing.expect(t.pickAt(&e, downAt(5, 8), v(5, 0, 8)) == null);
    try testing.expectEqual(id, t.pickAt(&e, downAt(5, 3), v(5, 0, 3)).?);
    var cancel_press = frameAt(1, 5, .init(100, 100));
    cancel_press.pressed = true;
    cancel_press.down = true;
    cancel_press.escape = true;
    _ = try t.update(&e, cancel_press);
    try testing.expect(t.location_drag == null and e.openGesture() == null);
    try testing.expectEqual(@as(usize, 5), e.map.at(id).?.path.len);
    try Pointer.click(&t, &e, .{ 1, 5 }, false);
    try testing.expectEqual(@as(usize, 6), e.map.at(id).?.path.len);
    const before = e.history.cursor;
    const Release = enum { cancel, origin, moved };
    for (std.enums.values(Release)) |release| {
        var in = frameAt(1, 5, .init(100, 100));
        in.pressed = true;
        in.down = true;
        _ = try t.update(&e, in);
        in = frameAt(-2, 5, .init(50, 100));
        in.down = true;
        _ = try t.update(&e, in);
        try testing.expect(e.map.at(id).?.region().contains(-1, 5));
        if (release == .origin) in = frameAt(1, 5, .init(100, 100));
        in.escape = release == .cancel;
        in.released = true;
        in.down = false;
        _ = try t.update(&e, in);
        try testing.expectEqual(release == .moved, e.map.at(id).?.region().contains(-1, 5));
        if (release != .moved) try testing.expectEqual(before, e.history.cursor);
    }
    var cancel_remove = frameAt(-2, 5, .init(100, 100));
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
    var t = Tool{};
    defer t.deinit();
    const limit = arena.PlacementCap.limit(.locations);
    for (0..limit - 1) |_| _ = try e.map.add(.{ .kind = .location, .x = 0, .z = 0 });
    e.arm(.{ .kind = .location });
    var in = frameAt(2, 3, .{ .x = 50, .y = 50 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    in = frameAt(6, 8, .{ .x = 90, .y = 100 });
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
    var t = Tool{};
    defer t.deinit();
    e.arm(.{ .kind = .location });
    var in = frameAt(2, 3, .{ .x = 50, .y = 50 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    in = frameAt(6, 8, .{ .x = 90, .y = 100 });
    in.released = true;
    _ = try t.update(&e, in);
    const id = e.lead() orelse return error.NoSelectedLocation;
    const location = e.map.at(id).?;
    try testing.expectEqual(map_placement.Region{ .x0 = 2, .z0 = 3, .x1 = 6, .z1 = 8 }, location.region());
    try testing.expectEqual(id, t.pickAt(&e, downAt(3, 4), v(3, 0, 4)).?);
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
}

test "three interior clicks request a named triangle without a floor title or side choice" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    e.arm(.area_border);
    var click = frameAt(-4, -3, .init(100, 100));
    click.pressed = true;
    try testing.expect(try tool.update(&e, click) == .none);
    try testing.expect(tool.border == .triangle);
    click.ray = downAt(4, -3);
    try testing.expect(try tool.update(&e, click) == .none);
    click.ray = downAt(1, -3);
    try testing.expect(try tool.update(&e, click) == .none);
    try testing.expectEqual(@as(usize, 2), tool.border.points().len);
    click.ray = downAt(0, 5);
    const request = try tool.update(&e, click);
    try testing.expect(request == .area and request.area == .add and request.area.add.side == .inside);
    try testing.expect(tool.border == .begin and !e.canUndo());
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
    var tool = Tool{};
    defer tool.deinit();
    e.arm(.area_border);
    var click = frameAt(0, 0, .init(100, 100));
    click.pressed = true;
    _ = try tool.update(&e, click);
    click.ray = downAt(2, 0);
    _ = try tool.update(&e, click);
    click.pressed = false;
    click.look_pressed = true;
    _ = try tool.update(&e, click);
    click.look_pressed = false;
    click.look_released = true;
    _ = try tool.update(&e, click);
    try testing.expect(tool.border == .triangle and tool.border.points().len == 1);
    click.look_released = false;
    click.escape = true;
    _ = try tool.update(&e, click);
    try testing.expect(tool.border == .begin and e.armed == .area_border and !e.canUndo());
}

test "area tool draws along shared edges, chooses a side and requests a rename" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    e.arm(.area_border);
    const wall = e.map.halfX();
    var click = frameAt(0, 0, .{ .x = 100, .y = 100 });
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
    click.ray = downAt(-wall, 0);
    click.pressed = true;
    try testing.expect(try tool.update(&e, click) == .none);
    click.ray = downAt(0, -3);
    try testing.expect(try tool.update(&e, click) == .none);
    click.ray = downAt(wall, 0);
    try testing.expect(try tool.update(&e, click) == .none);
    try testing.expect(tool.border == .choose);
    click.ray = downAt(0, -5);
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
    var tool = Tool{};
    defer tool.deinit();
    e.arm(.area_border);
    const wall = e.map.halfX();
    const floor = e.map.floor();
    const path = try area_map.Path.fromSlice(&.{ .{ -wall, 0 }, .{ 0, 0 }, .{ wall, 0 } });
    try e.editArea(.{ .add = .{ .path = path, .side = .second } }, map_names.boundedName("Quarry"));
    const Pointer = struct {
        fn drag(t: *Tool, target: *Editor, from: [2]f32, to: [2]f32) !void {
            var in = frameAt(from[0], from[1], .{ .x = 100, .y = 100 });
            in.pressed = true;
            in.down = true;
            _ = try t.update(target, in);
            in = frameAt(to[0], to[1], if (std.meta.eql(from, to)) in.mouse else .{ .x = 200, .y = 200 });
            in.down = true;
            _ = try t.update(target, in);
            const revision = t.border_revision;
            _ = try t.update(target, in);
            try testing.expectEqual(revision, t.border_revision);
            in.down = false;
            in.released = true;
            _ = try t.update(target, in);
        }

        fn rightClick(t: *Tool, target: *Editor, at: [2]f32) !Request {
            var in = frameAt(at[0], at[1], .{ .x = 100, .y = 100 });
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

    var in = frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try tool.update(&e, in);
    in.pressed = false;
    in.mouse.x = 200;
    in.ray = downAt(0, 5);
    _ = try tool.update(&e, in);
    in.escape = true;
    _ = try tool.update(&e, in);
    try testing.expect(tool.border == .begin);
    try testing.expectEqual(start + 2, e.history.cursor);

    in = frameAt(4, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.shift = true;
    _ = try tool.update(&e, in);
    try testing.expect(tool.border == .draw);
    in.ray = downAt(4, -4);
    _ = try tool.update(&e, in);
    try testing.expectEqual(@as(usize, 2), tool.border.draw.len);
    try testing.expect(try Pointer.rightClick(&tool, &e, .{ 4, -4 }) == .none);
    try testing.expectEqual(@as(usize, 1), tool.border.draw.len);
}

test "location drag endpoints stay inside the active map" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const floor = e.map.floor();
    e.arm(.{ .kind = .location });
    var press = frameAt(-3 * floor.hx, -3 * floor.hz, .{ .x = 20, .y = 20 });
    press.pressed = true;
    press.down = true;
    _ = try t.update(&e, press);
    var release = frameAt(3 * floor.hx, 3 * floor.hz, .{ .x = 90, .y = 100 });
    release.released = true;
    _ = try t.update(&e, release);
    const location = e.map.at(e.lead() orelse return error.NoSelectedLocation).?;
    try testing.expectEqual(map_placement.Region{ .x0 = -floor.hx, .z0 = -floor.hz, .x1 = floor.hx, .z1 = floor.hz }, location.region());
    const data = try map_format.encode(&e.map);
    defer std.heap.page_allocator.free(data);
    var roundtrip = try map_format.parse(data);
    roundtrip.deinit();
}

test "a moving pointer reuses bounds and picks moved geometry after an edit" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    const left = try e.place(.{ .kind = .tree, .x = -8, .z = 3, .lean = 3 });
    const right = try e.place(.{ .kind = .tree, .x = 7, .z = 3 });
    const left_ray = downAt(-8, 3);
    const right_ray = downAt(7, 3);
    try testing.expectEqual(@as(?u32, left), tool.pickAt(&e, left_ray, null));
    const revision = tool.pick_bounds_revision.?;
    try testing.expectEqual(@as(?u32, right), tool.pickAt(&e, right_ray, null));
    try testing.expectEqual(revision, tool.pick_bounds_revision.?);

    const start_ray = downAt(4, 5);
    try testing.expectEqual(@as(?u32, null), tool.pickAt(&e, start_ray, null));
    e.moveStart(4, 5);
    try testing.expectEqual(@as(?u32, start_id), tool.pickAt(&e, start_ray, null));
    try testing.expectEqual(revision, tool.pick_bounds_revision.?);

    e.select(left, false);
    try e.beginGesture();
    const Move = struct {
        fn to(x: f32, p: *Placement) void {
            p.x = x;
        }
    };
    e.editSelection(@as(f32, -3), Move.to);
    try e.endGesture();
    try testing.expectEqual(@as(?u32, null), tool.pickAt(&e, left_ray, null));
    try testing.expectEqual(@as(?u32, left), tool.pickAt(&e, downAt(-3, 3), null));
    try testing.expectEqual(e.sceneRevision().geometry, tool.pick_bounds_revision.?);
    try testing.expect(!std.meta.eql(revision, tool.pick_bounds_revision.?));
}

test "box selection keeps the exact projected cells across camera rotations and curved views" {
    var e = Editor.init(null);
    defer e.deinit();
    var in = frameAt(0, 0, .init(0, 0));
    const size = rl.Vector2.init(800, 600);
    const box = BoxSelect{ .from = .init(314, 265), .to = .init(451, 354), .add = false };
    const bounds = BoxSelect.span(box.from, box.to);
    for ([_]f32{ 0, 1.57, 2.8, -0.6 }) |yaw| {
        in.camera = (Orbit{ .yaw = yaw }).camera();
        if (yaw < 0) in.filter.set(.curve, 0.7);
        const projector = @import("retro.zig").Projector.init(in.camera, size, &in.filter);
        try Tool.selectBox(&e, box, in, size);
        var cells = terrain.Window.floor(e.map.halfX(), e.map.halfZ()).cells();
        var found: usize = 0;
        while (cells.next()) |c| {
            const m = terrain.center(c);
            const point = projector.projectClipped(e.overlayPoint(m[0], m[1])) orelse continue;
            if (!BoxSelect.contains(bounds, point)) continue;
            try testing.expect(found < e.selected_cells.items.len);
            try testing.expectEqual(c, e.selected_cells.items[found]);
            found += 1;
        }
        try testing.expectEqual(found, e.selected_cells.items.len);
        try testing.expect(found > 0);
        try testing.expectEqual(std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(e.selected_cells.items)), e.selected_cells_hash);
        e.deselect();
        try testing.expectEqual(0, e.selected_cells_hash);
    }
}

test "a selection box includes the hero start once across additive selections" {
    var e = Editor.init(null);
    defer e.deinit();
    var in = frameAt(0, 0, .init(0, 0));
    in.camera = (Orbit{ .target = e.startMarker() }).camera();
    var box = BoxSelect{ .from = .init(410, 310), .to = .init(390, 290), .add = false };
    try Tool.selectBox(&e, box, in, .init(800, 600));
    box.add = true;
    try Tool.selectBox(&e, box, in, .init(800, 600));
    try testing.expectEqualSlices(u32, &.{start_id}, e.selection.items);
}

test "a selection box skips a placement behind the camera" {
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .grass, .x = 0, .z = -3.18, .lift = 1, .scale = 0.2 });
    var in = frameAt(0, 0, .init(0, 0));
    var orbit = Orbit{ .yaw = 0, .pitch = Orbit.max_pitch, .dist = 2 };
    in.camera = orbit.camera();
    const box = BoxSelect{ .from = .init(390, 290), .to = .init(410, 310), .add = false };
    try Tool.selectBox(&e, box, in, .init(800, 600));
    try testing.expect(!e.selected(id));

    orbit.target = e.groundPoint(e.map.at(id).?);
    in.camera = orbit.camera();
    try Tool.selectBox(&e, box, in, .init(800, 600));
    try testing.expect(e.selected(id));
}

test "the wheel only edits what a kind saves and bakes" {
    var e = Editor.init(null);
    defer e.deinit();
    const arch = try e.place(.{ .kind = .arch, .x = 0, .z = 0, .shape = .{ .w = 1.7, .d = 0.46, .top = 3 } });
    const gate = try e.place(.{ .kind = .gate, .x = 6, .z = 0 });
    const pib = try e.place(.{ .kind = .pib, .x = -6, .z = 0 });
    for ([_]u32{ arch, gate, pib, start_id }) |id| e.select(id, true);
    e.editFields(wheelEdit(3, true, false, false), Wheel.edit);
    e.editFields(wheelEdit(3, false, true, false), Wheel.edit);
    try testing.expectEqual(map_settings.Start{}, e.map.start);
    e.editFields(wheelEdit(3, false, false, false), Wheel.edit);
    try testing.expect(e.map.start.yaw > 0);
    for ([_]u32{ arch, gate, pib }) |id| try testing.expectEqual(@as(f32, 1), e.map.get(id).?.scale);
    try testing.expectEqual(@as(f32, 0), e.map.get(gate).?.yaw);
    try testing.expectEqual(@as(f32, 0), e.map.get(gate).?.lean);
    try testing.expectEqual(@as(f32, 0), e.map.get(pib).?.lean);
    try testing.expect(e.map.get(arch).?.lean > 0 and e.map.get(pib).?.yaw > 0);
}

test "wheel edits preserve legacy positions outside the current floor" {
    var e = Editor.init(null);
    defer e.deinit();
    const x = e.map.floor().hx + 1;
    e.map.start = .{ .x = x, .z = 0, .yaw = -30 };
    const pib = try e.place(.{ .kind = .pib, .x = -x, .z = 0, .yaw = -30 });
    e.select(pib, false);
    e.select(start_id, true);
    const before = e.map.start;
    const foe = e.map.at(pib).?;
    e.editFields(wheelEdit(1, true, false, false), Wheel.edit);
    try testing.expectEqual(before, e.map.start);
    try testing.expectEqual(foe, e.map.at(pib).?);
    e.editFields(wheelEdit(1, false, false, false), Wheel.edit);
    try testing.expectEqual(x, e.map.start.x);
    try testing.expectEqual(-x, e.map.at(pib).?.x);
    try testing.expectEqual(@as(f32, 337.5), e.map.start.yaw);
    try testing.expectEqual(e.map.start.yaw, e.map.at(pib).?.yaw);
}

test "a held ramp drag invalidates ground only when the ramp moves" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const id = try e.place(.{ .kind = .ramp, .x = 0, .z = 0, .shape = jitter.defaultShape(.ramp) });
    e.select(id, false);
    try t.beginDrag(&e);
    _ = t.pickAt(&e, downAt(0, 0), null);
    const old_bounds = t.pick_bounds_revision;
    t.moveDrag(&e, 1, 0);
    try testing.expectEqual(old_bounds, t.pick_bounds_revision);
    const built = e.groundNow().serial;
    _ = t.pickAt(&e, downAt(1, 0), null);
    try testing.expectEqual(e.sceneRevision().geometry, t.pick_bounds_revision.?);
    const revision = e.placement_serial;
    t.moveDrag(&e, 1, 0);
    try testing.expectEqual(built, e.groundNow().serial);
    try testing.expectEqual(revision, e.placement_serial);
    t.moveDrag(&e, 1, 1);
    try testing.expect(e.groundNow().serial != built);
    try testing.expect(e.placement_serial != revision);
}

test "a ramp dragged across a step stays put under a held cursor" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    for (0..e.map.terrain.levels.len) |c| {
        if (terrain.center(c)[0] > 1.5) e.map.terrain.levels[c] = 1;
    }
    e.ground_stale = true;
    const id = try e.place(.{ .kind = .ramp, .x = 0, .z = 0, .shape = jitter.defaultShape(.ramp) });
    e.select(id, false);
    const look = v(-1, -1.11, 0);
    t.drag = .{ .from = groundHit(.{ .position = v(10, 12.3, 0), .direction = look }, e.groundNow()).?, .press = .{ .x = 100, .y = 100 } };
    var in = frameAt(0, 0, .{ .x = 140, .y = 100 });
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
    var in = frameAt(4, 2, .{ .x = 100, .y = 100 });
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
    var in = frameAt(4, 2, .{ .x = 100, .y = 100 });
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

test "the cached ground hit follows both the ray and a terrain edit under a stationary cursor" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const ray = downAt(1.25, 2.25);
    const flat = t.hitGround(ray, e.groundNow(), .surface).?;
    try testing.expectEqual(flat, t.hitGround(ray, e.groundNow(), .surface).?);
    e.paint(1.25, 2.25, false);
    const raised = t.hitGround(ray, e.groundNow(), .surface).?;
    try testing.expectApproxEqAbs(terrain.step, raised.y - flat.y, 0.001);
    const moved = t.hitGround(downAt(6, 6), e.groundNow(), .surface).?;
    try testing.expectApproxEqAbs(flat.y, moved.y, 0.001);
    try testing.expectEqual(@as(f32, 6), moved.x);
}

test "a stationary pick follows placement edits, undo, the start marker and map replacement" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const ray = downAt(4, 2);
    _ = e.groundNow();
    try testing.expectEqual(null, t.pickAt(&e, ray, null));
    const id = try e.place(.{ .kind = .pib, .x = 4, .z = 2 });
    try testing.expectEqual(id, t.pickAt(&e, ray, null).?);
    e.select(id, false);
    try e.deleteSelection();
    try testing.expectEqual(null, t.pickAt(&e, ray, null));
    _ = try e.undo();
    try testing.expectEqual(id, t.pickAt(&e, ray, null).?);
    e.reset(.{}, "");
    try testing.expectEqual(null, t.pickAt(&e, ray, null));
    e.moveStart(4, 2);
    try testing.expectEqual(start_id, t.pickAt(&e, ray, null).?);
    try testing.expectEqual(null, t.pickAt(&e, downAt(8, 2), null));
}

test "dragging an object refreshes only its pick bound and keeps hover current" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    const moving = try e.place(.{ .kind = .tree, .x = 4, .z = 2 });
    const standing = try e.place(.{ .kind = .tree, .x = -4, .z = 2 });
    _ = e.groundNow();
    try testing.expectEqual(@as(?u32, moving), tool.pickAt(&e, downAt(4, 2), null));
    const stationary_bound = tool.pick_bounds.items[1];
    e.select(moving, false);
    try tool.beginDrag(&e);
    tool.moveDrag(&e, 3, 0);
    try testing.expectEqual(e.sceneRevision().geometry, tool.pick_bounds_revision.?);
    try testing.expectEqual(stationary_bound, tool.pick_bounds.items[1]);
    try testing.expectEqual(e.bound(e.map.at(moving).?), tool.pick_bounds.items[0]);
    try testing.expectEqual(@as(?u32, null), tool.pickAt(&e, downAt(4, 2), null));
    try testing.expectEqual(@as(?u32, moving), tool.pickAt(&e, downAt(7, 2), null));
    try testing.expectEqual(@as(?u32, standing), tool.pickAt(&e, downAt(-4, 2), null));
}

test "finishing an edit for a file command validates drags and banks paint and gauges" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    _ = try e.place(.{ .kind = .tree, .x = 2, .z = 0 });
    var input = frameAt(0, 0, .{ .x = 10, .y = 10 });
    input.pressed = true;
    input.down = true;
    _ = try t.update(&e, input);
    input = frameAt(2, 0, .{ .x = 100, .y = 10 });
    input.down = true;
    _ = try t.update(&e, input);
    try t.finishGesture(&e);
    try testing.expectEqual(@as(f32, 0), e.map.get(id).?.x);
    try testing.expect(t.drag == null and e.gesture == null);
    e.dirty = false;
    try e.beginGesture();
    e.setFloor(30, 30);
    try t.finishGesture(&e);
    try testing.expect(e.dirty and e.gesture == null);
    e.dirty = false;
    try e.beginStroke();
    t.painting = true;
    e.paint(0, 0, false);
    try t.finishGesture(&e);
    try testing.expect(e.dirty and e.stroke == null and !t.painting);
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
    t.moveDrag(&e, 6, -6);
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
    tool.moveDrag(&e, 0.5, 0);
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
    var in = frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    try testing.expect(e.selected(a));
    in = frameAt(3, 0, .{ .x = 140, .y = 100 });
    in.down = true;
    _ = try t.update(&e, in);
    in = frameAt(6, 0, .{ .x = 180, .y = 100 });
    in.down = true;
    _ = try t.update(&e, in);
    try testing.expectEqual(@as(f32, 6), e.map.get(a).?.x);
    _ = try t.update(&e, frameAt(6, 0, .{ .x = 180, .y = 100 }));
    try testing.expectEqual(@as(f32, 0), e.map.get(a).?.x);
    try testing.expectEqual(entries, e.history.entries.items.len);

    in = frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    in = frameAt(0, 3, .{ .x = 100, .y = 140 });
    in.down = true;
    _ = try t.update(&e, in);
    _ = try t.update(&e, frameAt(0, 3, .{ .x = 100, .y = 140 }));
    try testing.expectEqual(@as(f32, 3), e.map.get(a).?.z);
    try testing.expectEqual(entries + 1, e.history.entries.items.len);

    const yaw = e.map.get(a).?.yaw;
    for (0..4) |_| {
        in = frameAt(0, 3, .{ .x = 100, .y = 140 });
        in.wheel = 1;
        _ = try t.update(&e, in);
    }
    try testing.expectApproxEqAbs(@mod(yaw + 4 * wheel_turn.step, 360), e.map.get(a).?.yaw, 0.001);
    for (0..40) |_| _ = try t.update(&e, frameAt(0, 3, .{ .x = 100, .y = 140 }));
    try testing.expectEqual(entries + 2, e.history.entries.items.len);
}

test "placement and paint gestures apply the release position before banking" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 2, .z = 2 });
    const entries = e.history.entries.items.len;
    var press = frameAt(2, 2, .init(100, 100));
    press.pressed = true;
    press.down = true;
    _ = try t.update(&e, press);
    var release = frameAt(5, 2, .init(140, 100));
    release.released = true;
    _ = try t.update(&e, release);
    try testing.expectEqual(@as(f32, 5), e.map.at(id).?.x);
    try testing.expectEqual(entries + 1, e.history.entries.items.len);
    _ = try e.stepHistory(true, false);
    try testing.expectEqual(@as(f32, 2), e.map.at(id).?.x);

    e.arm(.{ .cover = .dirt });
    press = frameAt(-6.25, 2.25, .init(100, 100));
    press.pressed = true;
    press.down = true;
    _ = try t.update(&e, press);
    release = frameAt(-2.25, 2.25, .init(140, 100));
    release.released = true;
    _ = try t.update(&e, release);
    const finish = terrain.cellAt(-2.25, 2.25).?;
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover[finish]);
    try testing.expectEqual(entries + 1, e.history.entries.items.len);
    _ = try e.stepHistory(true, false);
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover[finish]);
}

test "Escape on release cancels a drag or box without changing selection or history" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = Tool{};
    defer tool.deinit();
    var cancel_press = frameAt(6, 0, .init(100, 100));
    cancel_press.pressed = true;
    cancel_press.down = true;
    cancel_press.escape = true;
    try testing.expect(try tool.update(&e, cancel_press) == .none);
    try testing.expect(tool.box == null);
    const id = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(id, false);
    const entries = e.history.entries.items.len;
    for ([_]f32{ 0, 6 }) |x| {
        var in = frameAt(x, 0, .init(100, 100));
        in.pressed = true;
        in.down = true;
        _ = try tool.update(&e, in);
        in = frameAt(x + 2, 0, .init(140, 100));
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
    var in = frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try tool.update(&e, in);
    in = frameAt(2, 0, .{ .x = 140, .y = 100 });
    in.down = true;
    _ = try tool.update(&e, in);
    try testing.expectEqual(@as(f32, 2), e.map.at(first).?.x);
    try e.endGesture();
    e.select(second, false);
    try e.beginGesture();
    const replacement = e.openGesture();
    in = frameAt(4, 0, .{ .x = 180, .y = 100 });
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
    var in = frameAt(0, 0, .init(100, 100));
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
    var in = frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.wheel = 1;
    _ = try t.update(&e, in);
    e.select(b, false);
    in = frameAt(6, 0, .{ .x = 100, .y = 100 });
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
    var in = frameAt(0.25, 2.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    for (1..8) |k| {
        in = frameAt(0.25 + 0.5 * @as(f32, @floatFromInt(k)), 2.25, .{ .x = 100, .y = 100 });
        in.down = true;
        _ = try t.update(&e, in);
    }
    _ = try t.update(&e, frameAt(4, 2.25, .{ .x = 100, .y = 100 }));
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
    var in = frameAt(2.25, 2.25, .{ .x = 100, .y = 100 });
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
    try testing.expectEqual(@as(i8, 0), e.map.terrain.levels[at]);
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 1), e.map.placements.items.len);
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover[at]);
    _ = try e.undo();
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover[at]);
}

test "a held brush at a fixed point responds to changes in the brush and Shift" {
    var e = Editor.init(null);
    defer e.deinit();
    e.armed = .{ .cover = .dirt };
    e.brush.radius = 0.25;
    var tool = Tool{};
    defer tool.deinit();
    const at = terrain.cellAt(0.25, 0.25).?;
    var in = frameAt(0.25, 0.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try tool.update(&e, in);
    in.pressed = false;
    e.brush.border = .straight;
    _ = try tool.update(&e, in);
    try std.testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover[at]);
    try std.testing.expectEqual(terrain.Border.straight, e.map.terrain.border[at]);
    in.shift = true;
    _ = try tool.update(&e, in);
    try std.testing.expectEqual(terrain.Cover.base, e.map.terrain.cover[at]);
    try std.testing.expectEqual(terrain.Border.inherit, e.map.terrain.border[at]);
    in.shift = false;
    _ = try tool.update(&e, in);
    in.down = false;
    _ = try tool.update(&e, in);
    try std.testing.expectEqual(@as(usize, 1), e.history.entries.items.len);
    _ = try e.undo();
    try std.testing.expectEqual(terrain.Cover.base, e.map.terrain.cover[at]);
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
    e.map.terrain.cover[c] = .red_clay;
    e.map.terrain.border[c] = .jagged;
    e.map.terrain.water[c] = terrain.WaterKind.clear.storeShallow();
    e.map.terrain.water[end] = terrain.WaterKind.murkwater.storeShallow();
    const tree = try e.map.add(.{ .kind = .tree, .x = 1.25, .z = 0.25, .seed = 245 });
    const cap = try e.map.add(.{ .kind = .broadcap, .x = 0.25, .z = 0.25 });
    const outside = try e.map.add(.{ .kind = .flowers, .x = 0.25, .z = 0.75 });
    e.select(cap, false);
    e.arm(.eraser);
    e.brush.radius = 0.25;
    try testing.expect(e.selection.items.len == 0);
    var in = frameAt(0.25, 0.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    try testing.expect(e.map.at(cap) == null and e.changes.contains(cap));
    try testing.expect(e.groundNow().shallowsAt(0.25, 0.25) == null);
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover[c]);
    try testing.expectEqual(terrain.Border.inherit, e.map.terrain.border[c]);
    in = frameAt(2.25, 0.25, .{ .x = 180, .y = 100 });
    in.released = true;
    _ = try t.update(&e, in);
    try testing.expect(e.map.at(tree) == null and e.map.at(outside) != null);
    try testing.expectEqual(terrain.dry, e.map.terrain.water[end]);
    try testing.expectEqual(1, e.history.cursor);
    _ = try e.undo();
    try testing.expectEqual(245, e.map.at(tree).?.seed);
    try testing.expectEqual(cap, e.map.placements.items[1].id);
    try testing.expectEqual(terrain.Cover.red_clay, e.map.terrain.cover[c]);
    try testing.expectEqual(terrain.Border.jagged, e.map.terrain.border[c]);
    try testing.expectEqual(terrain.WaterKind.clear.storeShallow(), e.map.terrain.water[c]);
    try testing.expectEqual(terrain.WaterKind.murkwater.storeShallow(), e.map.terrain.water[end]);
    try e.beginStroke();
    e.paint(5, 5, false);
    try e.endStroke();
    try testing.expect(e.canRedo());
    _ = try e.redo();
    try testing.expect(e.map.at(tree) == null and e.map.at(cap) == null and e.map.at(outside) != null);
    try testing.expectEqual(terrain.dry, e.map.terrain.water[c]);
}

test "the shallows brushes paint level ground, recolor it and erase with undo" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = Tool{};
    defer t.deinit();
    e.brush.radius = 0.25;
    e.arm(.{ .shallows = .clear });
    var in = frameAt(0.25, 0.25, .{ .x = 100, .y = 100 });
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
    try testing.expectEqual(shallow, paths.next[dry]);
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
    var in = frameAt(0.25, 0.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    _ = try t.update(&e, in);
    const cell = terrain.cellAt(0.25, 0.25).?;
    const far_bank = terrain.cellAt(-1.25, 1.25).?;
    const murkwater = terrain.WaterKind.murkwater.store(0);
    try testing.expectEqual(murkwater, e.map.terrain.water[cell]);
    try testing.expectEqual(murkwater, e.map.terrain.water[far_bank]);
    try testing.expect(!e.groundNow().wet(5.75, 0.25));
    const height = e.groundNow().surfaceY(0.25, 0.25);
    e.arm(.{ .water = .clear });
    _ = try t.update(&e, in);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water[cell]);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water[far_bank]);
    try testing.expectEqual(height, e.groundNow().surfaceY(0.25, 0.25));
    _ = try e.undo();
    try testing.expectEqual(murkwater, e.map.terrain.water[far_bank]);
    e.arm(.{ .water = .murkwater });
    in.shift = true;
    _ = try t.update(&e, in);
    try testing.expect(!e.groundNow().wet(-1.25, 1.25));
    _ = try e.undo();
    try testing.expectEqual(murkwater, e.map.terrain.water[far_bank]);
}

test "filling the Undercroft pool from the editor leaves the chamber floor dry" {
    var e = Editor.init(null);
    defer e.deinit();
    e.map = try map_bundle.loadBundled(map_bundle.default_cave);
    @memset(&e.map.terrain.water, terrain.dry);
    var t = Tool{};
    defer t.deinit();
    const x: f32 = 2.25;
    const z: f32 = 2.25;
    const pool = terrain.cellAt(x, z).?;
    const chamber = terrain.cellAt(0, -3.75).?;
    try testing.expectEqual(@as(i8, -1), e.map.terrain.levels[pool]);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.levels[chamber]);
    var input = frameAt(x, z, .{ .x = 100, .y = 100 });
    input.pressed = true;
    e.arm(.{ .water = .clear });
    _ = try t.update(&e, input);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water[pool]);
    try testing.expect(e.groundNow().wet(x, z));
    try testing.expect(!e.groundNow().wet(0, -3.75));
    const taken = e.history.entries.items.len;
    _ = try t.update(&e, input);
    try testing.expectEqual(taken, e.history.entries.items.len);
    e.arm(.{ .water = .murkwater });
    _ = try t.update(&e, input);
    try testing.expectEqual(terrain.WaterKind.murkwater.store(0), e.map.terrain.water[pool]);
    for (&e.map.terrain.water, &e.map.terrain.levels) |water, level| {
        if (water != terrain.dry) try testing.expectEqual(@as(i8, -1), level);
    }
    _ = try e.undo();
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water[pool]);
    _ = try e.undo();
    try testing.expectEqual(terrain.dry, e.map.terrain.water[pool]);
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
    var in = frameAt(0, 0, .{ .x = 100, .y = 100 });
    in.ray = ray;
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover[bed_cell]);
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover[surface_cell]);
}

test "a cover stroke paints only the cover layer as one undo entry and Shift paints the base cover back" {
    var e = Editor.init(null);
    defer e.deinit();
    const serial = e.groundNow().serial;
    var t = Tool{};
    defer t.deinit();
    e.armed = .{ .cover = .dirt };
    e.brush = .{ .level = 3, .radius = 0.25 };
    var in = frameAt(0.25, 2.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    _ = try t.update(&e, in);
    in = frameAt(1.25, 2.25, .{ .x = 100, .y = 100 });
    in.down = true;
    _ = try t.update(&e, in);
    _ = try t.update(&e, frameAt(1.25, 2.25, .{ .x = 100, .y = 100 }));
    try testing.expectEqual(@as(usize, 1), e.history.entries.items.len);
    const painted = terrain.cellAt(1.25, 2.25).?;
    const cover = &e.map.terrain.cover;
    try testing.expectEqual(terrain.Cover.dirt, cover[terrain.cellAt(0.75, 2.25).?]);
    try testing.expectEqual(terrain.Cover.dirt, e.groundNow().cells[painted].cover);
    try testing.expectEqual(terrain.Cover.base, cover[terrain.cellAt(1.25, 2.75).?]);
    try testing.expect(std.mem.allEqual(i8, &e.map.terrain.levels, 0));
    in = frameAt(1.25, 2.25, .{ .x = 100, .y = 100 });
    in.pressed = true;
    in.down = true;
    in.shift = true;
    _ = try t.update(&e, in);
    _ = try t.update(&e, frameAt(1.25, 2.25, .{ .x = 100, .y = 100 }));
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover[painted]);
    _ = try e.undo();
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover[painted]);
    _ = try e.undo();
    try testing.expectEqual(terrain.Cover.base, e.groundNow().cells[painted].cover);
    _ = try e.redo();
    try testing.expectEqual(terrain.Cover.dirt, e.groundNow().cells[painted].cover);
    try testing.expectEqual(serial, e.ground.serial);
}
