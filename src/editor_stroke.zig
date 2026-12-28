const std = @import("std");
const camp = @import("camp.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const editor_history = @import("editor_history.zig");
const editor = @import("editor.zig");
const wardrobe = @import("wardrobe.zig");

const Record = editor_history.Record;
const CellEdit = editor_history.CellEdit;
const Entry = editor_history.Entry;
const terrain = arena.terrain;
const Placement = placement.Placement;
const V = rl.Vector3;
const gpa = std.heap.page_allocator;
const Editor = editor.Editor;

// Undo in reverse to restore cells edited twice.
pub fn setTerrain(e: *Editor, edits: []const CellEdit, after: bool) void {
    for (0..edits.len) |n| {
        const edit = edits[if (after) n else edits.len - 1 - n];
        e.setCell(edit.layer, edit.index, if (after) edit.after else edit.before);
    }
}

pub fn setCell(e: *Editor, layer: terrain.Grid.Layer, c: usize, value: i8) void {
    if (e.stroke) |*s| s.remember(&e.map.terrain, layer, terrain.coords(c)[1]);
    e.map.terrain.set(layer, c, value);
    if (e.ground_stale) return;
    switch (layer) {
        .levels, .water => e.ground_stale = true,
        .relief => {
            const i, const j = terrain.coords(c);
            e.relief_changes.include(i, j);
        },
        .cover, .border => e.ground.setCover(c, e.map.terrain.cover[c], e.map.terrain.border[c]),
    }
}

pub fn beginStroke(e: *Editor) !void {
    try e.beginStrokeAs(e.armed == .eraser);
}

pub fn beginStrokeAs(e: *Editor, erasing: bool) !void {
    try e.endStroke();
    if (e.armed == .shallows) _ = e.groundNow();
    if (erasing) try e.erased.ensureTotalCapacity(gpa, e.map.placements.items.len);
    if (e.stroke_buffer == null) e.stroke_buffer = try gpa.create(terrain.Grid);
    e.stroke = .{ .before = e.stroke_buffer.?, .erasing = erasing };
}

pub fn pour(e: *Editor, x: f32, z: f32, kind: ?terrain.WaterKind) !void {
    if (!e.map.floor().contains(x, z)) return;
    const ground = e.groundNow();
    if (ground.shallowsAt(x, z) != null) return;
    if (ground.waterKindAt(x, z) == kind) {
        if (kind != null) try e.endStroke();
        return;
    }
    try e.beginStrokeAs(false);
    e.stroke.?.before.water = e.map.terrain.water;
    e.stroke.?.rows.set(.water, .initFull());
    const g = e.groundNow();
    if (if (kind) |water| g.fillAt(&e.map.terrain, x, z, water) else g.drain(&e.map.terrain, g.surfaceCell(x, z).?)) {
        e.ground_stale = true;
    } else if (kind != null) e.say("Refused: no basin here holds water", .{});
    try e.endStroke();
}

pub fn paint(e: *Editor, x: f32, z: f32, erase: bool) void {
    e.paintStamps(&.{V.init(x, 0, z)}, erase);
}

pub fn paintStamps(e: *Editor, points: []const V, erase: bool) void {
    if (points.len == 0) return;
    if (e.stroke) |*stroke| if (stroke.erasing) return e.eraseStamps(points);
    for (points) |point| e.paintPoint(point.x, point.z, erase);
}

pub fn paintPoint(e: *Editor, x: f32, z: f32, erase: bool) void {
    switch (e.armed) {
        .eraser => return,
        .cover => |cover| e.paintLayer(.cover, @intFromEnum(if (erase) terrain.Cover.base else cover), x, z, erase),
        .relief => |relief| e.paintLayer(.relief, @intFromEnum(if (erase) terrain.Relief.natural else relief), x, z, erase),
        .shallows => |kind| e.paintLayer(.water, if (erase) terrain.dry else kind.storeShallow(), x, z, erase),
        .none, .kind, .favorite, .start, .floor, .map_options, .skybox, .ground, .water, .area_border => e.paintHeight(x, z, erase),
    }
}

pub fn erasable(p: *const Placement) bool {
    if (camp.pieceOf(p.kind) != null or wardrobe.Model.of(p.kind).group() == .interactables) return false;
    return switch (p.kind.group()) {
        .trunk, .tuft, .decor => true,
        .prop => p.kind != .shipwreck and !p.isLooseBoulder(),
        .cliff => p.kind == .cliff_vines,
        else => false,
    };
}

pub fn eraseStamps(e: *Editor, points: []const V) void {
    const floor = e.map.floor();
    var bounds: ?terrain.Rect = null;
    for (points) |point| {
        if (!floor.contains(point.x, point.z)) continue;
        e.paintLayer(.cover, @intFromEnum(terrain.Cover.base), point.x, point.z, true);
        e.paintLayer(.water, terrain.dry, point.x, point.z, true);
        if (bounds) |*b| {
            b.x0 = @min(b.x0, point.x);
            b.z0 = @min(b.z0, point.z);
            b.x1 = @max(b.x1, point.x);
            b.z1 = @max(b.z1, point.z);
        } else bounds = terrain.Rect.around(point.x, point.z, 0, 0);
    }
    const centers = bounds orelse return;
    const radius = e.brush.radius;
    const items = e.map.placements.items;
    var kept: usize = 0;
    for (items, 0..) |*p, i| {
        const near = p.x - centers.x1 <= radius and centers.x0 - p.x <= radius and p.z - centers.z1 <= radius and centers.z0 - p.z <= radius;
        const hit = near and erasable(p) and for (points) |point| {
            if (floor.contains(point.x, point.z) and e.brush.shape.contains(p.x - point.x, p.z - point.z, radius)) break true;
        } else false;
        if (hit) {
            e.erased.appendAssumeCapacity(.{ .id = p.id, .placement = p.* });
            e.touch(p.id, p.kind);
        } else {
            if (kept != i) items[kept] = p.*;
            kept += 1;
        }
    }
    if (kept == items.len) return;
    e.map.placements.shrinkRetainingCapacity(kept);
    e.pruneSelection();
}

pub fn paintHeight(e: *Editor, x: f32, z: f32, erase: bool) void {
    e.paintLayer(.levels, if (erase) 0 else e.brush.level, x, z, erase);
}

pub fn paintLayer(e: *Editor, layer: terrain.Grid.Layer, value: i8, x: f32, z: f32, erase: bool) void {
    if (!e.map.floor().contains(x, z)) return;
    const grid = &e.map.terrain;
    const under = terrain.floorCell(x, z, e.map.halfX(), e.map.halfZ());
    const win = terrain.Window.around(x, z, e.brush.radius, e.brush.radius).clip(terrain.Window.floor(e.map.halfX(), e.map.halfZ()));
    var cells = win.cells();
    while (cells.next()) |c| {
        const m = terrain.center(c);
        const dx = m[0] - x;
        const dz = m[1] - z;
        if (c != under and !e.brush.shape.contains(dx, dz, e.brush.radius)) continue;
        if (layer == .water) {
            const shallow = terrain.WaterKind.isShallow(grid.water[c]);
            if (erase) {
                if (!shallow) continue;
            } else if (e.ground.cells[c].sloped() or (!shallow and grid.water[c] != terrain.dry)) continue;
        }
        if (grid.get(layer, c) != value) e.setCell(layer, c, value);
        if (layer == .cover) {
            const border: terrain.Border = if (erase) .inherit else e.brush.border;
            if (grid.border[c] != border) e.setCell(.border, c, @intFromEnum(border));
        }
    }
}

pub fn cancelStroke(e: *Editor) void {
    const stroke = e.stroke orelse return;
    for (std.enums.values(terrain.Grid.Layer)) |layer| {
        var rows = stroke.rows.getPtrConst(layer).iterator(.{});
        while (rows.next()) |j| editor_history.copyRow(&e.map.terrain, stroke.before, layer, j);
    }
    if (e.erased.items.len != 0) {
        e.restoreDeleted(e.erased.items, e.erased.items.len);
        e.erased.clearRetainingCapacity();
    }
    e.ground_stale = true;
    e.stroke = null;
}

pub fn endStroke(e: *Editor) !void {
    const stroke = e.stroke orelse return;
    errdefer e.cancelStroke();
    var edits = std.ArrayListUnmanaged(CellEdit){};
    defer edits.deinit(gpa);
    inline for (comptime std.enums.values(terrain.Grid.Layer)) |layer| {
        var rows = stroke.rows.getPtrConst(layer).iterator(.{});
        while (rows.next()) |j| {
            const old = terrain.row(&@field(stroke.before, @tagName(layer)), j);
            const new = terrain.row(&@field(e.map.terrain, @tagName(layer)), j);
            if (std.mem.eql(@TypeOf(old[0]), old, new)) continue;
            for (old, new, 0..) |b, a, i| {
                if (b == a) continue;
                const c = terrain.index(i, j);
                try edits.append(gpa, .{ .index = @intCast(c), .layer = layer, .before = stroke.before.get(layer, c), .after = e.map.terrain.get(layer, c) });
            }
        }
    }
    if (edits.items.len != 0 or e.erased.items.len != 0) {
        try e.reserveEdit();
        var entry = Entry{};
        errdefer entry.deinit();
        if (e.erased.items.len != 0) entry.before = try gpa.dupe(Record, e.erased.items);
        if (edits.items.len != 0) entry.terrain = try edits.toOwnedSlice(gpa);
        if (stroke.erasing and stroke.rows.get(.water).count() == 0) e.recordEdit(entry) else try e.commitReserved(&entry);
        e.erased.clearRetainingCapacity();
    }
    e.stroke = null;
}
