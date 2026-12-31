const std = @import("std");
const area_map = @import("areas.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const editor_tool = @import("editor_tool.zig");
const editor_border_tool = @import("editor_border_tool.zig");
const editor_grip = @import("editor_grip.zig");
const editor_location_tool = @import("editor_location_tool.zig");
const ui = @import("editor_ui.zig");
const jitter = @import("jitter.zig");
const editor_view = @import("editor_view.zig");
const editor_history = @import("editor_history.zig");
const editor_roster = @import("editor_roster.zig");
const render_target = @import("render_target.zig");
const SceneView = @import("scene_view.zig").View;

const Placement = map_placement.Placement;
const V = rl.Vector3;
const v = V.init;
const gpa = std.heap.page_allocator;
const View = editor_view.View;

// Draws the floor's outline a hair inside its edge, where the ground still has a height.
const rim_inset: f32 = 0.9999;

const Segment = struct { a: V, b: V, color: rl.Color };

fn directionArrow(from: V, to: V, color: rl.Color) [3]Segment {
    const dx = to.x - from.x;
    const dz = to.z - from.z;
    const length = @sqrt(dx * dx + dz * dz);
    const size = @min(0.38, length * 0.42);
    const back = rl.math.vector3Lerp(to, from, size / length);
    const wing = v(dz, 0, -dx).scale(0.64 * size / length);
    return .{
        .{ .a = from, .b = to, .color = color },
        .{ .a = back.add(wing), .b = to, .color = color },
        .{ .a = back.subtract(wing), .b = to, .color = color },
    };
}

pub const Outlines = struct {
    const Span = arena.bridge.Span;

    segments: std.ArrayListUnmanaged(Segment) = .{},
    area_from: usize = 0,
    selection_end: usize = 0,
    ghost_from: usize = 0,
    of: ?Of = null,
    builds: usize = 0,
    selection_builds: usize = 0,
    cell_segments: std.ArrayListUnmanaged(Segment) = .{},
    cells_of: ?Cells = null,
    cell_builds: usize = 0,
    draft: DraftOutline = .{},

    const Selection = struct { revision: editor_history.PlacementRevision, ids: u64, cells: u64, areas_revision: ?u64 };
    const Of = struct { selection: Selection, hover: ?u32, ghost: ?Placement, ghost_ok: bool };
    const Cells = struct { cells: u64, ground: ?u64 };

    pub fn deinit(o: *Outlines) void {
        o.segments.deinit(gpa);
        o.cell_segments.deinit(gpa);
        o.draft.segments.deinit(gpa);
    }

    pub fn track(o: *Outlines, e: *const editor.Editor, hover: ?u32, bridges: []const Span) !void {
        const of = Of{
            .selection = .{
                .revision = e.sceneRevision().geometry,
                .ids = std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(e.selection.items)),
                .cells = e.selected_cells_hash,
                .areas_revision = if (e.armed == .area_border) e.history.map_revision else null,
            },
            .hover = hover,
            .ghost = e.ghost,
            .ghost_ok = e.ghost_state == .ok,
        };
        const previous = o.of;
        if (previous) |cached| if (std.meta.eql(cached, of)) return;
        o.of = null;
        o.builds += 1;
        const selection_changed = previous == null or !std.meta.eql(previous.?.selection, of.selection);
        if (selection_changed) {
            o.segments.clearRetainingCapacity();
            o.area_from = 0;
            o.selection_end = 0;
            o.ghost_from = 0;
            o.selection_builds += 1;
            var marked = editor_roster.each(e, .marked);
            while (marked.next()) |p| {
                if (p.kind == .location and !e.selected(p.id)) try o.outline(e, p.*, null, ui.water_blue);
                if (p.kind != .location) try o.direction(e, p.*, bridgeSpan(e, p.*, bridges), if (e.selected(p.id)) ui.chosen else ui.water_blue);
            }
            for (e.selection.items) |id| {
                const p = e.map.at(id) orelse continue;
                try o.outline(e, p, bridgeSpan(e, p, bridges), ui.chosen);
            }
            const cells = Cells{ .cells = of.selection.cells, .ground = if (e.groundStale()) null else e.ground.serial };
            if (o.cells_of == null or !std.meta.eql(o.cells_of.?, cells)) {
                o.cells_of = null;
                o.cell_segments.clearRetainingCapacity();
                o.cell_builds += 1;
                try cellEdges(e, GroundLine(Listed){ .e = e, .out = .{ .segments = &o.cell_segments, .color = ui.chosen } });
                o.cells_of = cells;
            }
            try o.segments.appendSlice(gpa, o.cell_segments.items);
            o.area_from = o.segments.items.len;
            if (of.selection.areas_revision != null) {
                try eachBorder(&e.map.areas, e.map.floor(), GroundLine(Listed){ .e = e, .out = .{ .segments = &o.segments, .color = ui.water_blue } });
            }
            o.selection_end = o.segments.items.len;
        }
        if (selection_changed or previous.?.hover != hover) {
            o.segments.shrinkRetainingCapacity(o.selection_end);
            o.ghost_from = o.selection_end;
            if (hover) |id| if (!e.selected(id)) if (e.map.at(id)) |p| try o.outline(e, p, bridgeSpan(e, p, bridges), ui.hover_ring);
            o.ghost_from = o.segments.items.len;
        }
        o.segments.shrinkRetainingCapacity(o.ghost_from);
        if (e.ghost) |g| {
            const color = if (e.ghost_state == .ok) ui.ghost_white else ui.refused;
            const span = bridgeSpan(e, g, bridges);
            try o.outline(e, g, span, color);
            try o.direction(e, g, span, color);
        }
        o.of = of;
    }

    fn bridgeSpan(e: *const editor.Editor, p: Placement, bridges: []const Span) ?Span {
        if (!p.kind.bridge()) return null;
        for (bridges) |*span| if (span.id == p.id) return span.*;
        return Span.of(p, e.builtGround(), .{});
    }

    fn direction(o: *Outlines, e: *const editor.Editor, p: Placement, bridge: ?Span, color: rl.Color) !void {
        if (bridge) |span| {
            if (!p.kind.has(.fell_from_far)) return;
            const lift = v(0, arena.floor_y + 0.065, 0);
            const from = span.deck(0, 0.08).add(lift);
            const to = span.deck(0, @min(0.46, 0.08 + 1.6 / span.run)).add(lift);
            try o.segments.appendSlice(gpa, &directionArrow(from, to, if (span.usable) color else ui.refused));
        } else if (p.kind == .iron_gate) {
            const facing = arena.masonry.Turn.of(p.yaw).forward();
            const approach = facing.scale(arena.Gate.opening_side);
            const near: f32 = 0.475;
            const far = near + 1.2;
            const lift = v(0, 0.06, 0);
            const from = e.overlayPoint(p.x + approach.x * far, p.z + approach.y * far).add(lift);
            const to = e.overlayPoint(p.x + approach.x * near, p.z + approach.y * near).add(lift);
            try o.segments.appendSlice(gpa, &directionArrow(from, to, color));
        } else if (p.isDropBoulder()) {
            const target = arena.DropBoulder.rollTarget(&p, e.builtGround().floor()) orelse return;
            if (@abs(target[0] - p.x) + @abs(target[1] - p.z) <= arena.touch_eps) return;
            const lift = v(0, 0.08, 0);
            const from = e.overlayPoint(p.x, p.z).add(lift);
            const to = e.overlayPoint(target[0], target[1]).add(lift);
            try o.segments.appendSlice(gpa, &directionArrow(from, to, color));
        }
    }

    fn outline(o: *Outlines, e: *const editor.Editor, p: Placement, bridge: ?Span, color: rl.Color) !void {
        if (p.kind == .location) {
            const outline_path = p.region().outline();
            return eachSide(outline_path.points(), Unplaced{}, GroundLine(Listed){ .e = e, .out = .{ .segments = &o.segments, .color = color } });
        }
        if (bridge) |span| {
            const shade = if (span.usable) color else ui.refused;
            const lift = v(0, arena.floor_y + 0.035, 0);
            for ([_]f32{ 0, 1 }) |t| try o.segments.append(gpa, .{
                .a = span.deck(-span.widthAt(t), t).add(lift),
                .b = span.deck(span.widthAt(t), t).add(lift),
                .color = shade,
            });
            for (0..span.pieces()) |i| {
                const a, const b = span.section(i) orelse continue;
                for ([_]f32{ -1, 1 }) |side| try o.segments.append(gpa, .{
                    .a = span.deck(side * span.widthAt(a), a).add(lift),
                    .b = span.deck(side * span.widthAt(b), b).add(lift),
                    .color = shade,
                });
            }
            return;
        }
        const out = Listed{ .segments = &o.segments, .color = color };
        const footprint = jitter.footprint(p, e.map.floor());
        if (footprint.len == 0) return eachSide(&unit_circle, Flat{ .center = e.overlayPoint(p.x, p.z), .radius = @max(0.35, e.bound(p).radius * 0.45) }, out);
        for (footprint.shapes[0..footprint.len]) |shape| switch (shape) {
            .circle => |c| try eachSide(&unit_circle, Flat{ .center = e.overlayPoint(c.x, c.z), .radius = c.r }, out),
            .box => |b| try eachSide(&b.corners(), Overlay{ .e = e }, out),
        };
    }

    fn draw(segments: []const Segment) void {
        for (segments) |s| worldLine(s.a, s.b, s.color);
    }
};

// The shader lifts only the ends of a line onto the relief, so a long one is drawn in short pieces.
const Pieces = struct {
    a: V,
    b: V,
    steps: usize,
    drawn: usize = 0,

    fn of(a: V, b: V) Pieces {
        return .{ .a = a, .b = b, .steps = @max(1, arena.terrain.halfCellSteps(b.x - a.x, b.z - a.z)) };
    }

    fn at(p: Pieces, i: usize) V {
        if (i == p.steps) return p.b;
        return p.a.lerp(p.b, @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(p.steps)));
    }

    fn next(p: *Pieces) ?[2]V {
        if (p.drawn == p.steps) return null;
        defer p.drawn += 1;
        return .{ p.at(p.drawn), p.at(p.drawn + 1) };
    }

    const culled_together = 64;

    fn nextSeen(p: *Pieces, view: *const SceneView) ?[2]V {
        while (p.drawn < p.steps and p.drawn % culled_together == 0) {
            const end = @min(p.drawn + culled_together, p.steps);
            const a = p.at(p.drawn);
            const b = p.at(end);
            if (view.seesRaised(a.lerp(b, 0.5), a.distance(b) / 2)) break;
            p.drawn = end;
        }
        return p.next();
    }
};

test "a long rim skips the pieces out of view and draws every piece in view" {
    const m = rl.math.matrixOrtho(-8, 8, -8, 8, 0.1, 100);
    const view = SceneView.of(true, m);
    const a = v(-512, 0, -1);
    const b = v(512, 0, -1);
    var every = Pieces.of(a, b);
    var seen = Pieces.of(a, b);
    var drawn: usize = 0;
    var next = seen.nextSeen(&view);
    while (every.next()) |piece| {
        if (next != null and std.meta.eql(next.?, piece)) {
            drawn += 1;
            next = seen.nextSeen(&view);
        } else try std.testing.expect(!view.seesRaised(piece[0].lerp(piece[1], 0.5), piece[0].distance(piece[1]) / 2));
    }
    try std.testing.expect(next == null and drawn > 0 and drawn < every.steps / 16);
}

fn worldLine(a: V, b: V, color: rl.Color) void {
    var pieces = Pieces.of(a, b);
    while (pieces.next()) |piece| rl.drawLine3D(piece[0], piece[1], color);
}

test "a long outline is drawn in connected pieces short enough to follow the relief" {
    const a = v(-7.3, 0.4, 2.1);
    for ([_]V{ v(9.2, 1.6, -3.4), v(-7.2, 0.4, 2.1), a }) |b| {
        var pieces = Pieces.of(a, b);
        var from = a;
        while (pieces.next()) |piece| {
            try std.testing.expectEqual(from, piece[0]);
            const across = piece[1].subtract(piece[0]);
            try std.testing.expect(@max(@abs(across.x), @abs(across.z)) <= arena.terrain.cell / 2 + 1e-4);
            from = piece[1];
        }
        try std.testing.expectEqual(b, from);
    }
}

fn cellEdges(e: *const editor.Editor, out: anytype) !void {
    const terrain = arena.terrain;
    const half = terrain.cell / 2;
    const cells = e.selected_cells.items;
    if (cells.len == 0) return;
    var bounds = terrain.Window.empty;
    for (cells) |c| {
        const i, const j = terrain.coords(c);
        bounds.include(i, j);
    }
    var selected = terrain.CellSet.empty;
    defer selected.deinit();
    selected.reset(.enclosing(bounds));
    for (cells) |c| selected.set(c);
    for (cells) |c| {
        const m = terrain.center(c);
        for ([_][2]isize{ .{ -1, 0 }, .{ 1, 0 }, .{ 0, -1 }, .{ 0, 1 } }) |step| {
            if (terrain.neighbor(c, step[0], step[1])) |n| if (selected.isSet(n)) continue;
            const dx: f32 = @floatFromInt(step[0]);
            const dz: f32 = @floatFromInt(step[1]);
            const mid = [2]f32{ m[0] + dx * half, m[1] + dz * half };
            try out.side(.{ mid[0] - dz * half, mid[1] - dx * half }, .{ mid[0] + dz * half, mid[1] + dx * half });
        }
    }
}

fn edgeSteps(e: *const editor.Editor, a: [2]f32, b: [2]f32) usize {
    return if (e.groundStale() or e.builtGround().flat) 1 else @max(1, arena.terrain.halfCellSteps(b[0] - a[0], b[1] - a[1]));
}

fn edgePoint(a: [2]f32, b: [2]f32, i: usize, steps: usize) [2]f32 {
    const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
    return .{ std.math.lerp(a[0], b[0], t), std.math.lerp(a[1], b[1], t) };
}

fn rectCorners(x0: f32, z0: f32, x1: f32, z1: f32) [4][2]f32 {
    return .{ .{ x0, z0 }, .{ x1, z0 }, .{ x1, z1 }, .{ x0, z1 } };
}

fn eachBorder(areas: *const area_map.Set, floor: terrain_grid.Floor, out: anytype) @typeInfo(@TypeOf(@TypeOf(out).path)).@"fn".return_type.? {
    for (areas.cuts.items, 0..) |*cut, i| {
        const path = areas.borderPath(i, floor);
        try out.path(path.constSlice(), cut.side == .inside);
    }
}

fn GroundLine(comptime Output: type) type {
    return struct {
        e: *const editor.Editor,
        out: Output,
        const Line = @This();

        fn side(o: Line, a: [2]f32, b: [2]f32) @typeInfo(@TypeOf(Output.side)).@"fn".return_type.? {
            const steps = edgeSteps(o.e, a, b);
            var from = o.e.overlayPoint(a[0], a[1]);
            var last = from;
            for (1..steps + 1) |i| {
                const at = edgePoint(a, b, i, steps);
                const next = o.e.overlayPoint(at[0], at[1]);
                if (from.y != last.y or last.y != next.y) {
                    if (i > 1) try o.out.side(from, last);
                    from = last;
                }
                last = next;
            }
            try o.out.side(from, last);
        }

        fn path(o: Line, points: []const [2]f32, closed: bool) @typeInfo(@TypeOf(Output.side)).@"fn".return_type.? {
            if (points.len < 2) return;
            for (points[0 .. points.len - 1], points[1..]) |a, b| try o.side(a, b);
            if (closed) try o.side(points[points.len - 1], points[0]);
        }
    };
}

const DraftOutline = struct {
    segments: std.ArrayListUnmanaged(Segment) = .{},
    fixed_end: usize = 0,
    key: ?DraftKey = null,
    cursor: ?Cursor = null,
    snap: ?[2]f32 = null,

    const DraftKey = struct { ground: u64, stale: bool, areas_revision: u64, draft: u64, side: ?area_map.Side };
    const Cursor = struct { point: [2]f32, distance: f32 };

    pub fn track(draft: *DraftOutline, e: *const editor.Editor, tool: *const editor_tool.Tool) !void {
        if (e.armed != .area_border) return;
        const point: ?[2]f32 = if (tool.cursor) |cursor| .{ cursor.x, cursor.z } else null;
        const side = if (tool.border.draft == .choose and point != null) tool.border.draft.choose.split.side(point.?) else null;
        const next = DraftKey{
            .ground = e.sceneRevision().geometry.ground,
            .stale = e.groundStale(),
            .areas_revision = e.history.map_revision,
            .draft = tool.border.revision,
            .side = side,
        };
        const line = GroundLine(Listed){ .e = e, .out = .{ .segments = &draft.segments, .color = ui.chosen } };
        const points = tool.border.draft.points();
        if (!std.meta.eql(draft.key, @as(?DraftKey, next))) {
            draft.key = null;
            draft.cursor = null;
            draft.snap = null;
            draft.segments.clearRetainingCapacity();
            if (side) |active| {
                const split = &tool.border.draft.choose.split;
                const face = if (active == .first) &split.first else &split.second;
                try eachSide(face.points(), Unplaced{}, line);
            } else try line.path(points, false);
            if (tool.border.draft == .shape) try eachBorder(tool.border.shownAreas(e), e.map.floor(), line);
            draft.fixed_end = draft.segments.items.len;
            draft.key = next;
        }

        const cursor: ?Cursor = if (tool.border.draft != .choose and tool.border.draft != .shape and point != null) .{ .point = point.?, .distance = e.orbit.dist } else null;
        if (std.meta.eql(cursor, draft.cursor)) return;
        draft.cursor = null;
        draft.snap = null;
        draft.segments.shrinkRetainingCapacity(draft.fixed_end);
        errdefer {
            draft.segments.shrinkRetainingCapacity(draft.fixed_end);
            draft.snap = null;
        }
        if (cursor) |active| {
            if (tool.border.draft != .triangle) draft.snap = editor_border_tool.borderSnap(e, active.point);
            if (points.len != 0) try line.side(points[points.len - 1], draft.snap orelse active.point);
            if (tool.border.draft == .triangle and points.len == 2) try line.side(active.point, points[0]);
        }
        draft.cursor = cursor;
    }

    fn draw(draft: *const DraftOutline, e: *const editor.Editor, tool: *const editor_tool.Tool) void {
        Outlines.draw(draft.segments.items);
        const radius = editor_grip.zoomedReach(e, handle_reach);
        try eachBorder(tool.border.shownAreas(e), e.map.floor(), Handles{ .e = e, .half = radius * point_half, .color = ui.water_blue });
        for (tool.border.draft.points()) |at| drawHandle(e, at, radius * point_half, ui.chosen);
        if (tool.border.draft == .shape) {
            const shape = &tool.border.draft.shape;
            drawHandle(e, shape.at(e.map.floor()), radius * grip_half, if (shape.blocked) ui.refused else ui.chosen);
        } else if (tool.border.grip) |grip| {
            drawHandle(e, grip.at, radius * grip_half, ui.chosen);
        } else if (draft.snap) |at| {
            const marker = Flat{ .center = e.overlayPoint(at[0], at[1]), .radius = radius };
            try eachSide(&unit_circle, marker, Drawn{ .color = ui.chosen });
        }
    }

    fn drawLocation(e: *const editor.Editor, tool: *const editor_tool.Tool) void {
        const radius = editor_grip.zoomedReach(e, handle_reach);
        const handles = Handles{ .e = e, .half = radius * point_half, .color = ui.chosen };
        const points = tool.location.path.constSlice();
        if (points.len != 0) {
            const line = GroundLine(Drawn){ .e = e, .out = .{ .color = ui.chosen } };
            try line.path(points, false);
            try handles.path(points, false);
            if (tool.cursor) |cursor| {
                var at = area_map.Point{ cursor.x, cursor.z };
                e.map.floor().clamp(&at[0], &at[1]);
                if (tool.location.closes(e, at)) at = points[0];
                try line.side(points[points.len - 1], at);
                drawHandle(e, at, radius * grip_half, ui.chosen);
            }
        } else if (editor_location_tool.editableLocation(e)) |outline| {
            try handles.path(outline.points(), true);
            if (tool.location.held) |d| {
                drawHandle(e, outline.points()[d.grip.index], radius * grip_half, if (d.blocked) ui.refused else ui.chosen);
            } else if (tool.location.grip) |grip| drawHandle(e, grip.at, radius * grip_half, ui.chosen);
        }
    }

    const handle_reach = 0.008;
    const point_half = 0.5;
    const grip_half = 0.8;

    const Handles = struct {
        e: *const editor.Editor,
        half: f32,
        color: rl.Color,

        fn path(h: Handles, points: []const area_map.Point, _: bool) error{}!void {
            for (points) |at| drawHandle(h.e, at, h.half, h.color);
        }
    };

    fn drawHandle(e: *const editor.Editor, at: area_map.Point, half: f32, color: rl.Color) void {
        const center = e.overlayPoint(at[0], at[1]);
        rl.drawPlane(center, .init(2.6 * half, 2.6 * half), ui.handle_edge);
        rl.drawPlane(center, .init(2 * half, 2 * half), color);
    }
};

test "a triangle shows all three sides while aiming and after naming" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.arm(.area_border);
    _ = e.groundNow();
    const path = try area_map.Path.fromSlice(&.{ .{ -3, -2 }, .{ 3, -2 }, .{ 0, 4 } });
    var tool = editor_tool.Tool{ .cursor = v(0, 0, 4), .border = .{ .draft = .{ .triangle = try area_map.Path.fromSlice(path.constSlice()[0..2]) } } };
    defer tool.deinit();
    var o = Outlines{};
    defer o.deinit();
    try o.draft.track(&e, &tool);
    try std.testing.expectEqual(@as(usize, 3), o.draft.segments.items.len);
    try e.editArea(.{ .add = .{ .path = path, .side = .inside } }, map_names.boundedName("Grove"));
    try o.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 3), o.selection_end - o.area_from);
    try std.testing.expectEqual(o.segments.items[o.area_from].a, o.segments.items[o.selection_end - 1].b);
}

test "a stationary area snap follows a border through undo and redo" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.arm(.area_border);
    var tool = editor_tool.Tool{ .cursor = v(0, 0, 0) };
    defer tool.deinit();
    var draft = DraftOutline{};
    defer draft.segments.deinit(gpa);
    try draft.track(&e, &tool);
    try std.testing.expect(draft.snap == null);

    const wall = e.map.halfX();
    const path = try area_map.Path.fromSlice(&.{ .{ -wall, 0 }, .{ wall, 0 } });
    try e.editArea(.{ .add = .{ .path = path, .side = .second } }, map_names.boundedName("Quarry"));
    try draft.track(&e, &tool);
    try std.testing.expectEqual([2]f32{ 0, 0 }, draft.snap.?);

    _ = try e.undo();
    try draft.track(&e, &tool);
    try std.testing.expect(draft.snap == null);
    _ = try e.redo();
    try draft.track(&e, &tool);
    try std.testing.expectEqual([2]f32{ 0, 0 }, draft.snap.?);
}

pub fn drawOverlays(view: *const View, e: *const editor.Editor, tool: *const editor_tool.Tool) void {
    const outlines = &view.outlines;
    const segments = outlines.segments.items;
    Outlines.draw(segments[0..outlines.area_from]);
    Outlines.draw(segments[outlines.selection_end..outlines.ghost_from]);
    if (e.armed.paints()) if (tool.cursor) |c| {
        if (e.armed == .water) {
            try eachSide(&unit_circle, Flat{ .center = e.overlayPoint(c.x, c.z), .radius = arena.terrain.cell / 2 }, Drawn{ .color = ui.water_blue });
        } else try eachSide(&unit_circle, BrushEdge{ .e = e, .center = c, .camera = e.orbit.camera() }, Drawn{ .color = if (e.armed == .shallows) ui.water_blue else ui.ghost_white });
    };
    const marker = e.startMarker();
    const marker_color = if (e.selected(editor.start_id)) ui.chosen else ui.water_blue;
    try eachSide(&unit_circle, Flat{ .center = marker, .radius = editor.start_marker.ring_radius }, Drawn{ .color = marker_color });
    const facing = arena.facingOf(e.map.start.yaw);
    const reach = editor.start_marker.facing_length;
    Outlines.draw(&directionArrow(marker, v(marker.x + facing.x * reach, marker.y, marker.z + facing.z * reach), marker_color));
    Outlines.draw(segments[outlines.ghost_from..]);
    const rim = view.rim.constSlice();
    const seen = SceneView.of(e.orbit.camera().projection == .orthographic, render_target.activeViewProjection());
    if (rim.len > 1) for (rim[0 .. rim.len - 1], rim[1..]) |a, b| {
        var pieces = Pieces.of(a, b);
        while (pieces.nextSeen(&seen)) |piece| rl.drawLine3D(piece[0], piece[1], ui.floor_edge);
    };
    if (e.armed == .area_border or tool.location.path.len != 0 or (e.armed == .none and e.leadKind() == .location)) {
        rl.gl.rlDrawRenderBatchActive();
        rl.gl.rlDisableDepthTest();
        if (e.armed == .area_border) {
            if (tool.border.draft != .shape) Outlines.draw(segments[outlines.area_from..outlines.selection_end]);
            outlines.draft.draw(e, tool);
        } else DraftOutline.drawLocation(e, tool);
        rl.gl.rlDrawRenderBatchActive();
        rl.gl.rlEnableDepthTest();
    }
}

pub const Rim = std.BoundedArray(V, 1 + 4 * arena.terrain.halfCellSteps(terrain_grid.max_floor, 0));

pub fn followRim(points: *Rim, drawn: *arena.terrain.Ground.Moment, e: *const editor.Editor) void {
    const g = e.builtGround();
    defer drawn.* = g.tiles.moment();
    if (g.tiles.continues(drawn.*)) {
        const floor = g.floorWindow();
        var changed = g.tiles.changedSince(drawn.clock);
        while (changed.next()) |w| {
            if (w.i0 <= floor.i0 or w.i1 >= floor.i1 or w.j0 <= floor.j0 or w.j1 >= floor.j1) break;
        } else return;
    }
    buildRim(points, e);
}

pub fn buildRim(points: *Rim, e: *const editor.Editor) void {
    points.len = 0;
    const hx = e.map.halfX();
    const hz = e.map.halfZ();
    try eachSide(&rectCorners(-hx, -hz, hx, hz), Unplaced{}, RimPoints{ .points = points, .e = e });
}

const RimPoints = struct {
    points: *Rim,
    e: *const editor.Editor,

    fn side(r: RimPoints, a: [2]f32, b: [2]f32) error{}!void {
        const steps = edgeSteps(r.e, a, b);
        if (r.points.len == 0) r.points.appendAssumeCapacity(r.e.overlayPoint(a[0] * rim_inset, a[1] * rim_inset));
        for (1..steps + 1) |k| {
            const at = edgePoint(a, b, k, steps);
            const next = r.e.overlayPoint(at[0] * rim_inset, at[1] * rim_inset);
            const drawn = r.points.constSlice();
            if (k > 1 and drawn[drawn.len - 1].y == next.y and drawn[drawn.len - 2].y == next.y) {
                r.points.buffer[r.points.len - 1] = next;
            } else r.points.appendAssumeCapacity(next);
        }
    }
};

test "a large sculpted floor draws four rim segments until an edge changes height" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.map.floor_w = terrain_grid.max_floor;
    e.map.floor_d = terrain_grid.max_floor;
    arena.terrain.paint(&e.map, -1, 1, -1, 1, 1);
    var rim = Rim{};
    _ = e.groundNow();
    try std.testing.expect(!e.ground.flat);
    buildRim(&rim, &e);
    try std.testing.expectEqual(@as(usize, 5), rim.len);
    try std.testing.expectEqual(rim.get(0), rim.get(4));
    arena.terrain.paint(&e.map, -2, 2, -e.map.halfZ() - 1, -e.map.halfZ() + 1, 1);
    e.ground_state = .lost;
    _ = e.groundNow();
    buildRim(&rim, &e);
    try std.testing.expect(rim.len > 5);
    for (rim.constSlice()) |at| if (at.y >= arena.terrain.step) return;
    return error.MissingRaisedEdge;
}

test "terrain outlines follow the grid edge and the hole inside a selection" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    var outlines = Outlines{};
    defer outlines.deinit();

    const row = arena.terrain.side;
    try e.selectCells(&.{ 0, 1, 2, row, row + 2, 2 * row, 2 * row + 1, 2 * row + 2 });
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 16), outlines.segments.items.len);
    try e.selectCells(&.{row + 1});
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 12), outlines.segments.items.len);
    e.deselect();
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 0), outlines.segments.items.len);
}

test "color edits keep outlines and ghost clearance until geometry changes" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 5, .z = 0 });
    e.select(tree, false);
    _ = e.groundNow();
    var outlines = Outlines{};
    defer outlines.deinit();
    try outlines.track(&e, null, &.{});
    const ghost = Placement{ .kind = .tree, .x = 5, .z = 0 };
    try std.testing.expectEqual(.overlap, e.checkGhost(ghost));
    const base = (@import("wardrobe.zig").Looks{}).leaves;
    for ([_]u8{ 9, 11 }) |red| {
        try std.testing.expect(try e.tailor(.leaves, base, .{ .slider = .{ .which = .red, .value = red } }));
        try std.testing.expectEqual(e.cuts_serial, e.gesture.?.look_room.?.serial);
        try outlines.track(&e, null, &.{});
        try std.testing.expectEqual(.overlap, e.checkGhost(ghost));
        try std.testing.expectEqual(1, outlines.selection_builds);
    }
    try e.endGesture();
    _ = try e.undo();
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(1, outlines.selection_builds);
    e.map.get(tree).?.x = -5;
    e.touchGeometry(tree, .tree);
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(.ok, e.checkGhost(ghost));
    try std.testing.expectEqual(2, outlines.selection_builds);
}

test "outlines rebuild for placement changes but not for the hero start marker" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const a = try e.place(.{ .kind = .arch, .x = 0, .z = 0, .shape = jitter.defaultShape(.arch) });
    const b = try e.place(.{ .kind = .tree, .x = 6, .z = 0 });
    _ = e.groundNow();
    var o = Outlines{};
    defer o.deinit();
    e.select(a, false);
    try e.selectCells(&.{ 0, 1 });
    try o.track(&e, null, &.{});
    const arch_only = o.segments.items.len;
    try std.testing.expect(arch_only > 0 and o.ghost_from == arch_only);
    try o.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 1), o.builds);
    try o.track(&e, a, &.{});
    try std.testing.expectEqual(arch_only, o.segments.items.len);
    try o.track(&e, b, &.{});
    try std.testing.expectEqual(arch_only + ring_segments, o.segments.items.len);
    e.ghost = .{ .kind = .tree, .x = -6, .z = 0 };
    try o.track(&e, b, &.{});
    try std.testing.expectEqual(arch_only + 2 * ring_segments, o.segments.items.len);
    try std.testing.expectEqual(arch_only + ring_segments, o.ghost_from);
    try o.track(&e, b, &.{});
    try std.testing.expectEqual(@as(usize, 4), o.builds);
    try std.testing.expectEqual(@as(usize, 1), o.selection_builds);
    e.moveStart(2, -3);
    try o.track(&e, b, &.{});
    try std.testing.expectEqual(@as(usize, 4), o.builds);
    try std.testing.expectEqual(@as(usize, 1), o.selection_builds);
    e.editSelection(@as(f32, 2), struct {
        fn move(x: f32, p: *Placement) void {
            p.x = x;
        }
    }.move);
    try o.track(&e, b, &.{});
    try std.testing.expectEqual(@as(usize, 5), o.builds);
    try std.testing.expectEqual(@as(usize, 2), o.selection_builds);
    try std.testing.expectEqual(@as(usize, 1), o.cell_builds);
}

test "bridge ghost outlines use the preview span and fall back to the ground if absent" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.ghost = .{ .kind = .trunk_bridge, .x = 0, .z = 0, .shape = .{ .w = 7, .d = 1.25 } };
    var preview = arena.bridge.Span.of(e.ghost.?, e.groundNow(), .{});
    var placed = preview;
    placed.id = 1;
    preview.usable = true;
    var outlines = Outlines{};
    defer outlines.segments.deinit(gpa);
    try outlines.track(&e, null, &.{ placed, preview });
    try std.testing.expectEqual(ui.ghost_white, outlines.segments.items[outlines.ghost_from].color);
    e.ghost.?.x += 1;
    try outlines.track(&e, null, &.{placed});
    try std.testing.expectEqual(ui.refused, outlines.segments.items[outlines.ghost_from].color);
}

test "an unselected iron gate shows its approach arrow and reversing the opening side updates it" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .iron_gate, .x = 2, .z = 3, .yaw = 360 * (1 << 25) });
    _ = e.groundNow();
    var outlines = Outlines{};
    defer outlines.segments.deinit(gpa);
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 3), outlines.segments.items.len);
    const approach = outlines.segments.items[0];
    try std.testing.expect(approach.a.z < approach.b.z and approach.b.z < 3);

    const menu = e.menu(.{ .x = 0, .y = 0 }, id, null).?;
    try std.testing.expect(std.mem.indexOfScalar(editor.Action, menu.actions.constSlice(), .reverse_gate) != null);
    try menu.choose(&e, .reverse_gate);
    try outlines.track(&e, null, &.{});
    const reversed = outlines.segments.items[0];
    try std.testing.expect(reversed.a.z > reversed.b.z and reversed.b.z > 3);
    _ = try e.undo();
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(approach.a, outlines.segments.items[0].a);
    try std.testing.expectEqual(approach.b, outlines.segments.items[0].b);
}

test "a rolling boulder arrow points to its impact inside the playable floor" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const location = map_names.boundedName("fall");
    _ = try e.place(.{ .kind = .location, .x = 2, .z = 3, .location_name = location });
    const id = try e.place(.{ .kind = .boulder, .x = 2, .z = 3, .location_name = location, .roll_to = .{ 48, 3 } });
    _ = e.groundNow();
    var outlines = Outlines{};
    defer outlines.segments.deinit(gpa);
    try outlines.direction(&e, e.map.at(id).?, null, .white);
    const scene = try arena.Arena.loaded(&e.map);
    defer scene.destroy();
    const impact = scene.dropBoulders()[0].impactPoint();
    const arrow = outlines.segments.items[0];
    try std.testing.expect(impact.x < 48);
    try std.testing.expectEqual(impact.x, arrow.b.x);
    try std.testing.expectEqual(impact.z, arrow.b.z);
}

test "location outlines merge level spans and preserve height transitions" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    _ = try e.place(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 20, .d = 20 } });
    var outlines = Outlines{};
    defer outlines.segments.deinit(gpa);
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 4), outlines.segments.items.len);
    const corners = [_]V{ e.overlayPoint(-10, -10), e.overlayPoint(10, -10), e.overlayPoint(10, 10), e.overlayPoint(-10, 10) };
    for (outlines.segments.items, 0..) |segment, i| {
        try std.testing.expectEqualDeep(Segment{ .a = corners[i], .b = corners[(i + 1) % corners.len], .color = ui.water_blue }, segment);
    }

    arena.terrain.paint(&e.map, -0.5, 0.5, -10.5, -9.5, 1);
    e.ground_state = .lost;
    _ = e.groundNow();
    try outlines.track(&e, null, &.{});
    try std.testing.expect(outlines.segments.items.len <= 8);
    const raised = e.overlayPoint(0, -10).y;
    try std.testing.expect(raised > corners[0].y);
    var reached_raise = false;
    for (outlines.segments.items, 0..) |segment, i| {
        const next = outlines.segments.items[(i + 1) % outlines.segments.items.len];
        try std.testing.expectEqual(segment.b, next.a);
        reached_raise = reached_raise or segment.a.y == raised;
    }
    try std.testing.expect(reached_raise);
}

const ring_segments = 40;
const unit_circle = blk: {
    var points: [ring_segments][2]f32 = undefined;
    for (&points, 0..) |*point, i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / ring_segments;
        point.* = .{ @cos(a), @sin(a) };
    }
    break :blk points;
};

fn eachSide(points: anytype, place: anytype, out: anytype) !void {
    for (points, 0..) |a, i| try out.side(place.at(a), place.at(points[(i + 1) % points.len]));
}

const Unplaced = struct {
    fn at(_: Unplaced, p: anytype) @TypeOf(p) {
        return p;
    }
};

const Flat = struct {
    center: V,
    radius: f32,

    fn at(f: Flat, p: [2]f32) V {
        return v(f.center.x + p[0] * f.radius, f.center.y, f.center.z + p[1] * f.radius);
    }
};

const Overlay = struct {
    e: *const editor.Editor,

    fn at(o: Overlay, p: rl.Vector2) V {
        return o.e.overlayPoint(p.x, p.y);
    }
};

const BrushEdge = struct {
    e: *const editor.Editor,
    center: V,
    camera: rl.Camera3D,

    fn at(b: BrushEdge, p: [2]f32) V {
        const r = b.e.brush.radius / (b.e.brush.shape.polygonDistance(p[0], p[1]) orelse 1);
        const x = b.center.x + p[0] * r;
        const z = b.center.z + p[1] * r;
        const top = b.e.overlayPoint(x, z);
        if (b.e.armed != .cover) return top;
        const rise = b.e.riseAt(x, z);
        if (b.e.topAt(x, z) - rise <= 0.001) return top;
        const bed = v(x, arena.floor_y + rise, z);
        const toward = if (b.camera.projection == .orthographic) b.camera.position.subtract(b.camera.target) else b.camera.position.subtract(bed);
        if (toward.y <= 0) return top;
        return bed.add(toward.scale((top.y - bed.y) / toward.y));
    }
};

const Drawn = struct {
    color: rl.Color,

    fn side(d: Drawn, a: V, b: V) error{}!void {
        worldLine(a, b, d.color);
    }
};

const Listed = struct {
    segments: *std.ArrayListUnmanaged(Segment),
    color: rl.Color,

    fn side(l: Listed, a: V, b: V) !void {
        try l.segments.append(gpa, .{ .a = a, .b = b, .color = l.color });
    }
};
