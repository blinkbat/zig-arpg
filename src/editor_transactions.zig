const std = @import("std");
const area_map = @import("areas.zig");
const map_placement = @import("placement.zig");
const scripting = @import("map_script.zig");
const world = @import("world.zig");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const editor_history = @import("editor_history.zig");
const wardrobe = @import("wardrobe.zig");

const Record = editor_history.Record;
const Header = editor_history.Header;
const LookChange = editor_history.LookChange;
const CellEdit = editor_history.CellEdit;
const Entry = editor_history.Entry;
const terrain = arena.terrain;
const World = world.World;
const Placement = map_placement.Placement;
const gpa = std.heap.page_allocator;

const editor_placement = @import("editor_placement.zig");
const editor = @import("editor.zig");
const editor_roster = @import("editor_roster.zig");
const start_id = editor.start_id;
const Editor = editor.Editor;

pub const Gesture = struct {
    before: []Record,
    header_before: Header,
    look_room: ?struct { part: wardrobe.Part, serial: u64 } = null,

    fn headerMoved(g: Gesture, e: *const Editor) bool {
        return !std.meta.eql(g.header_before, e.header());
    }

    fn changes(g: Gesture, e: *const Editor) ![]Record {
        var count: usize = 0;
        for (g.before) |*r| {
            if (!std.meta.eql(r.placement, e.map.at(r.id))) count += 1;
        }
        if (count == g.before.len) return g.before;
        const changed = try gpa.alloc(Record, count);
        if (count == 0) return changed;
        var i: usize = 0;
        for (g.before) |*r| {
            if (std.meta.eql(r.placement, e.map.at(r.id))) continue;
            changed[i] = r.*;
            i += 1;
        }
        return changed;
    }
};

pub const GestureClaim = struct {
    serial: ?u32 = null,

    pub fn holds(c: GestureClaim, e: *const Editor) bool {
        const serial = c.serial orelse return false;
        return e.continuesGesture(serial);
    }

    pub fn foreign(c: GestureClaim, e: *const Editor) bool {
        const open = e.openGesture() orelse return false;
        return c.serial != open;
    }

    pub fn begin(c: *GestureClaim, e: *Editor) !void {
        try e.beginGesture();
        c.serial = e.openGesture();
    }

    pub fn end(c: *GestureClaim, e: *Editor) !void {
        const serial = c.serial orelse return;
        try e.endGestureOf(serial);
        c.serial = null;
    }
};

pub fn snapshot(e: *const Editor, of: anytype) ![]Record {
    const records = try gpa.alloc(Record, of.len);
    for (of, records) |item, *r| r.* = record(e, if (@TypeOf(item) == Record) item.id else item);
    return records;
}

pub fn editedRecords(e: *Editor, ids: []const u32) !Entry {
    const before = try snapshot(e, ids);
    errdefer gpa.free(before);
    return .{ .before = before, .after = try gpa.dupe(Record, before) };
}

fn record(e: *const Editor, id: u32) Record {
    return .{ .id = id, .placement = e.map.at(id) };
}

pub fn placementOrder(_: void, a: Placement, b: Placement) bool {
    return a.id < b.id;
}

pub fn replacePresent(e: *Editor, records: []const Record) void {
    for (records) |r| {
        const p = r.placement orelse continue;
        const slot = e.map.get(r.id) orelse continue;
        if (std.meta.eql(slot.*, p)) continue;
        e.touchReplacement(slot, &p);
        slot.* = p;
    }
}

pub fn pruneSelection(e: *Editor) void {
    var kept: usize = 0;
    for (e.selection.items) |id| {
        if (id != start_id and e.map.indexOf(id) == null) continue;
        e.selection.items[kept] = id;
        kept += 1;
    }
    e.selection.shrinkRetainingCapacity(kept);
}

// Sorted IDs allow single-pass removal and reinsertion.
pub fn applyRecords(e: *Editor, records: []const Record, opposite: []const Record, prune_selection: bool) !void {
    var gone = std.ArrayListUnmanaged(usize){};
    defer gone.deinit(gpa);
    var returning = std.ArrayListUnmanaged(Placement){};
    defer returning.deinit(gpa);
    const removing = records.len == 0;
    for (if (removing) opposite else records) |*r| {
        if (r.id == start_id) continue;
        const index = e.map.indexOf(r.id);
        if (!removing and r.placement != null) {
            if (index == null) try returning.append(gpa, r.placement.?);
        } else if (index) |i| {
            try gone.append(gpa, i);
        }
    }
    const list = &e.map.placements;
    try list.ensureTotalCapacity(gpa, list.items.len - gone.items.len + returning.items.len);
    e.replacePresent(records);
    if (gone.items.len > 0) {
        std.mem.sort(usize, gone.items, {}, std.sort.asc(usize));
        e.removePlacements(gone.items);
        if (prune_selection) e.pruneSelection();
    }
    if (returning.items.len > 0) {
        std.mem.sort(Placement, returning.items, {}, placementOrder);
        const old_len = list.items.len;
        _ = list.addManyAsSliceAssumeCapacity(returning.items.len);
        var from = old_len;
        var back = returning.items.len;
        var to = list.items.len;
        while (back > 0) {
            to -= 1;
            if (from > 0 and list.items[from - 1].id > returning.items[back - 1].id) {
                from -= 1;
                list.items[to] = list.items[from];
            } else {
                back -= 1;
                list.items[to] = returning.items[back];
            }
        }
        for (returning.items) |p| {
            e.map.next_id = @max(e.map.next_id, p.id + 1);
            e.touch(p.id, p.kind);
        }
    }
}

pub fn removePlacements(e: *Editor, gone: []const usize) void {
    const items = e.map.placements.items;
    for (gone) |i| e.touch(items[i].id, items[i].kind);
    editor_roster.closeGaps(Placement, items, gone);
    e.map.placements.shrinkRetainingCapacity(items.len - gone.len);
}

pub fn commit(e: *Editor, entry: Entry) !void {
    var full = entry;
    errdefer full.deinit();
    try e.reserveEdit();
    try e.commitReserved(&full);
}

pub fn commitReserved(e: *Editor, entry: *Entry) !void {
    if (entry.touchesGeometry()) entry.terrain = try drainStranded(e, entry.terrain);
    e.recordEdit(entry.*);
}

pub fn reserveEdit(e: *Editor) !void {
    try e.bankLooks();
    try e.history.reserve();
}

pub fn recordEdit(e: *Editor, entry: Entry) void {
    e.history.pushAssumeCapacity(entry);
}

fn drainStranded(e: *Editor, edits: ?[]CellEdit) !?[]CellEdit {
    const g = e.groundNow();
    if (!g.stranded_water) return edits;
    const out = try strandedEdits(&e.map, g, edits);
    const kept = if (edits) |t| t.len else 0;
    for (out[kept..]) |edit| {
        e.map.terrain.water.put(edit.index, edit.after);
        e.followCell(.water, edit.index);
    }
    if (edits) |t| gpa.free(t);
    return out;
}

pub fn strandedEdits(map: *const World, g: *const terrain.Ground, edits: ?[]const CellEdit) ![]CellEdit {
    var list = std.ArrayListUnmanaged(CellEdit){};
    defer list.deinit(gpa);
    if (edits) |t| try list.appendSlice(gpa, t);
    var tiles = g.strandedWindows();
    while (tiles.next()) |window| {
        var stored = window.cells();
        while (stored.next()) |c| {
            const water = map.terrain.water.at(c);
            if (water == terrain.dry or terrain.WaterKind.isShallow(water) or g.cells.at(c).wet) continue;
            try list.append(gpa, .{ .index = @intCast(c), .layer = .water, .before = water, .after = terrain.dry });
        }
    }
    return list.toOwnedSlice(gpa);
}

pub fn undo(e: *Editor) !?LookChange {
    return step(e, false);
}

pub fn redo(e: *Editor) !?LookChange {
    return step(e, true);
}

pub fn stepHistory(e: *Editor, pressed: struct { undo: bool = false, redo: bool = false }) !?wardrobe.Looks {
    if (pressed.undo and !pressed.redo) if (try e.undo()) |l| return l.after;
    if (pressed.redo) if (try e.redo()) |l| return l.after;
    return null;
}

pub fn canUndo(e: *const Editor) bool {
    return e.history.cursor > 0 or e.pending_looks != null;
}

pub fn canRedo(e: *const Editor) bool {
    return e.history.cursor < e.history.entries.items.len and e.pending_looks == null;
}

fn step(e: *Editor, forward: bool) !?LookChange {
    try e.bankLooks();
    if (e.gesture != null or e.stroke != null or !(if (forward) e.canRedo() else e.canUndo())) return null;
    const index = if (forward) e.history.cursor else e.history.cursor - 1;
    const entry = e.history.at(index);
    try e.applyRecords(if (forward) entry.after else entry.before, if (forward) entry.before else entry.after, true);
    e.history.cursor = if (forward) index + 1 else index;
    if (if (forward) entry.header_after else entry.header_before) |h| try e.setHeader(h);
    if (entry.title) |title| e.map.name = if (forward) title.after else title.before;
    if (entry.terrain) |t| e.setTerrain(t, forward);
    if (entry.script) |*saved| {
        std.mem.swap(scripting.Script, saved, &e.map.script);
        e.map.script.mergeIdHistory(saved);
    }
    if (entry.areas) |*saved| std.mem.swap(area_map.Set, saved, &e.map.areas);
    if (entry.touchesMap()) {
        e.history.map_revision = if (forward) entry.after_revision else entry.before_revision;
    }
    const looks = entry.looks orelse return null;
    return if (forward) looks.* else .{ .before = looks.after, .after = looks.before };
}

pub fn changeLooks(e: *Editor, before: wardrobe.Looks, after: wardrobe.Looks) void {
    const first = if (e.pending_looks) |change| change.before else before;
    e.pending_looks = if (std.meta.eql(first, after)) null else .{ .before = first, .after = after };
}

pub fn bankLooks(e: *Editor) !void {
    if (e.pending_looks) |*change| {
        try e.history.pushLooks(change);
        e.pending_looks = null;
    }
}

pub fn beginGesture(e: *Editor) !void {
    try e.endGesture();
    e.gesture = .{ .before = try snapshot(e, e.selection.items), .header_before = e.header() };
    e.gesture_serial +%= 1;
}

pub fn reshapeLocation(e: *Editor, path: *const area_map.Path) bool {
    const id = e.lead() orelse return false;
    const p = e.map.get(id) orelse return false;
    if (p.kind != .location or !p.setOutline(path.constSlice())) return false;
    e.touchGeometry(id, .location);
    return true;
}

pub fn beginPlacementDrag(e: *Editor) !bool {
    try e.beginGesture();
    for (e.gesture.?.before) |saved| {
        const p = saved.placement orelse continue;
        if (p.kind.landform()) return true;
    }
    return false;
}

pub fn dragSelection(e: *Editor, dx: f32, dz: f32) void {
    const gesture = e.gesture orelse return;
    const start = gesture.header_before.start;
    const inf = std.math.inf(f32);
    var min_x = inf;
    var max_x = -inf;
    var min_z = inf;
    var max_z = -inf;
    var moves_start = false;
    for (gesture.before) |saved| {
        const x, const z = if (saved.id == start_id) pos: {
            moves_start = true;
            break :pos .{ start.x, start.z };
        } else if (saved.placement) |p| .{ p.x, p.z } else continue;
        min_x = @min(min_x, x);
        max_x = @max(max_x, x);
        min_z = @min(min_z, z);
        max_z = @max(max_z, z);
    }
    const shift_x = dragShift(dx, min_x, max_x, e.map.halfX());
    const shift_z = dragShift(dz, min_z, max_z, e.map.halfZ());
    var cliff_moved = false;
    for (gesture.before) |saved| {
        const original = saved.placement orelse continue;
        const p = e.map.get(saved.id) orelse continue;
        const x = shifted(original.x, shift_x, e.map.halfX());
        const z = shifted(original.z, shift_z, e.map.halfZ());
        if (p.x == x and p.z == z) continue;
        p.x = x;
        p.z = z;
        if (original.kind.cliff()) {
            p.yaw = original.yaw;
            cliff_moved = true;
        }
        e.touchGeometry(saved.id, p.kind);
    }
    if (cliff_moved) for (gesture.before) |saved| {
        const original = saved.placement orelse continue;
        if (!original.kind.cliff()) continue;
        const p = e.map.get(saved.id) orelse continue;
        e.orient(p);
    };
    if (moves_start) e.moveStart(start.x + shift_x, start.z + shift_z);
}

fn dragShift(delta: f32, low: f32, high: f32, half: f32) f32 {
    const lower = -half - low;
    const upper = half - high;
    return if (lower <= upper) std.math.clamp(delta, lower, upper) else 0;
}

// Rounding can carry a sum just past the edge its shift was fitted to.
fn shifted(at: f32, shift: f32, half: f32) f32 {
    return if (shift == 0) at else std.math.clamp(at + shift, -half, half);
}

pub fn openGesture(e: *const Editor) ?u32 {
    return if (e.gesture != null) e.gesture_serial else null;
}

// A gesture owns its initial selection. Changing selection requires a new gesture.
pub fn continuesGesture(e: *const Editor, serial: u32) bool {
    const g = e.gesture orelse return false;
    if (e.gesture_serial != serial or g.before.len != e.selection.items.len) return false;
    for (g.before, e.selection.items) |r, id| if (r.id != id) return false;
    return true;
}

pub fn endGestureOf(e: *Editor, serial: u32) !void {
    if (e.gesture != null and e.gesture_serial == serial) try e.endGesture();
}

pub fn finishPlacementGesture(e: *Editor) !void {
    const gesture = e.gesture orelse return;
    var crowd = try editor_placement.Crowd.init(e, e.selection.items, gesture.before.len);
    defer crowd.deinit();
    for (gesture.before) |old| {
        const p = e.map.at(old.id) orelse continue;
        const refusal = e.wetOr(p, crowd.check(p));
        if (refusal != .ok) {
            try e.cancelGesture();
            return e.refuse(refusal, p.kind);
        }
    }
    try e.endGesture();
}

pub fn endGesture(e: *Editor) !void {
    const g = e.gesture orelse return;
    const before = try g.changes(e);
    const compacted = before.len != g.before.len;
    errdefer if (compacted) gpa.free(before);
    const header_moved = g.headerMoved(e);
    if (before.len == 0 and !header_moved) {
        e.gesture = null;
        gpa.free(g.before);
        return;
    }
    const after = try snapshot(e, before);
    errdefer gpa.free(after);
    try e.reserveEdit();
    var edit = Entry{
        .before = before,
        .after = after,
        .header_before = if (header_moved) g.header_before else null,
        .header_after = if (header_moved) e.header() else null,
    };
    try e.commitReserved(&edit);
    if (compacted) gpa.free(g.before);
    e.gesture = null;
}

pub fn cancelGesture(e: *Editor) !void {
    const g = e.gesture orelse return;
    try e.applyRecords(g.before, &.{}, true);
    e.gesture = null;
    defer gpa.free(g.before);
    try e.setHeader(g.header_before);
}
