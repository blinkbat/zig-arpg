const fixture = @import("editor_tool_fixture.zig");
const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const terrain = arena.terrain;
const editor = @import("editor.zig");
const Editor = editor.Editor;
const Orbit = editor.Orbit;
const start_id = editor.start_id;
const editor_input = @import("editor_input.zig");
const controls = @import("controls.zig");
const Input = editor_input.Input;
const gpa = std.heap.page_allocator;
const dragged = controls.dragged;
const testing = std.testing;
const V = rl.Vector3;
const v = V.init;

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

pub fn selectBox(e: *Editor, b: BoxSelect, in: Input, size: rl.Vector2) !void {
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

test "box selection keeps the exact projected cells across camera rotations and curved views" {
    var e = Editor.init(null);
    defer e.deinit();
    var in = fixture.frameAt(0, 0, .init(0, 0));
    const size = rl.Vector2.init(800, 600);
    const box = BoxSelect{ .from = .init(314, 265), .to = .init(451, 354), .add = false };
    const bounds = BoxSelect.span(box.from, box.to);
    for ([_]f32{ 0, 1.57, 2.8, -0.6 }) |yaw| {
        in.camera = (Orbit{ .yaw = yaw }).camera();
        if (yaw < 0) in.filter.set(.curve, 0.7);
        const projector = @import("retro.zig").Projector.init(in.camera, size, &in.filter);
        try selectBox(&e, box, in, size);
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
    var in = fixture.frameAt(0, 0, .init(0, 0));
    in.camera = (Orbit{ .target = e.startMarker() }).camera();
    var box = BoxSelect{ .from = .init(410, 310), .to = .init(390, 290), .add = false };
    try selectBox(&e, box, in, .init(800, 600));
    box.add = true;
    try selectBox(&e, box, in, .init(800, 600));
    try testing.expectEqualSlices(u32, &.{start_id}, e.selection.items);
}

test "a selection box skips a placement behind the camera" {
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .grass, .x = 0, .z = -3.18, .lift = 1, .scale = 0.2 });
    var in = fixture.frameAt(0, 0, .init(0, 0));
    var orbit = Orbit{ .yaw = 0, .pitch = Orbit.max_pitch, .dist = 2 };
    in.camera = orbit.camera();
    const box = BoxSelect{ .from = .init(390, 290), .to = .init(410, 310), .add = false };
    try selectBox(&e, box, in, .init(800, 600));
    try testing.expect(!e.selected(id));

    orbit.target = e.groundPoint(e.map.at(id).?);
    in.camera = orbit.camera();
    try selectBox(&e, box, in, .init(800, 600));
    try testing.expect(e.selected(id));
}
