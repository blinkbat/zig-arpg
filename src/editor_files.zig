const std = @import("std");
const text_format = @import("text_format.zig");
const area_map = @import("areas.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const world_store = @import("world_store.zig");
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const save_slots = @import("save_slots.zig");
const arena = @import("arena.zig");
const editor_history = @import("editor_history.zig");
const editor = @import("editor.zig");

const Record = editor_history.Record;
const Header = editor_history.Header;
const Entry = editor_history.Entry;
const terrain = arena.terrain;
const World = world.World;
const Placement = placement.Placement;
const DoorList = editor.DoorList;
const strandedEdits = Editor.strandedEdits;
const Editor = editor.Editor;

pub fn floorHeader(e: *const Editor, w: f32, d: f32) Header {
    var h = e.header();
    h.floor_w = terrain_grid.clampFloor(w);
    h.floor_d = terrain_grid.clampFloor(d);
    return h;
}

pub fn setSkybox(e: *Editor, skybox: map_settings.Skybox) void {
    e.map.skybox = skybox;
}

pub fn objectsFitFloor(e: *const Editor, w: f32, d: f32) bool {
    const next = e.floorHeader(w, d);
    if (next.floor_w >= e.map.floor_w and next.floor_d >= e.map.floor_d) return true;
    const floor = terrain_grid.Floor.of(next.floor_w, next.floor_d);
    if (!floor.contains(e.map.start.x, e.map.start.z)) return false;
    for (e.map.placements.items) |*p| {
        if (!floor.contains(p.x, p.z)) return false;
    }
    return true;
}

pub fn fitsFloor(e: *const Editor, w: f32, d: f32) bool {
    const next = e.floorHeader(w, d);
    if (next.floor_w == e.map.floor_w and next.floor_d == e.map.floor_d) return true;
    return e.objectsFitFloor(next.floor_w, next.floor_d) and e.map.areas.fits(terrain_grid.Floor.of(next.floor_w, next.floor_d));
}

pub fn setFloor(e: *Editor, w: f32, d: f32) void {
    if (!e.objectsFitFloor(w, d)) return e.say("Move the objects and hero start inside the smaller floor first", .{});
    e.setHeader(e.floorHeader(w, d)) catch e.say("Area borders must fit inside the floor", .{});
}

pub fn reset(e: *Editor, map: World, name: []const u8) void {
    e.dropPending();
    e.map.deinit();
    e.map = map;
    e.map_serial +%= 1;
    e.cuts_serial +%= 1;
    e.ground_state = .lost;
    e.setName(name);
    e.new_name = false;
    e.rememberDoorNames();
    e.history.deinit();
    e.pending_looks = null;
    e.deselect();
    e.changes.clearRetainingCapacity();
    e.floor_changed = true;
    e.ghost = null;
    _ = e.groundNow();
    e.orbit.target = e.startPosition();
}

pub fn setName(e: *Editor, name: []const u8) void {
    e.name = map_names.boundedName(name);
}

pub fn followFilename(map: *World, previous: []const u8, next: []const u8) void {
    if (map.name.len == 0 or std.mem.eql(u8, map.name.constSlice(), previous)) map.setName(next);
}

pub fn rebaseName(e: *Editor, name: []const u8, moved_file: bool) void {
    const old_title = e.map.name;
    followFilename(&e.map, e.name.constSlice(), name);
    if (!std.mem.eql(u8, old_title.constSlice(), e.map.name.constSlice())) {
        for (e.history.entries.items) |*entry| if (entry.title) |*title| {
            if (std.mem.eql(u8, title.before.constSlice(), old_title.constSlice())) title.before = e.map.name;
            if (std.mem.eql(u8, title.after.constSlice(), old_title.constSlice())) title.after = e.map.name;
        };
    }
    const from = e.name;
    e.setName(name);
    if (std.mem.eql(u8, from.constSlice(), e.name.constSlice())) return;
    const copied_here = map_files.sameName(e.clipboard_map.constSlice(), from.constSlice());
    if (from.len != 0) {
        for (e.map.placements.items) |*p| {
            if (rebaseDoor(p, from.constSlice(), e.name)) e.touch(p.id, p.kind);
        }
        for (e.history.entries.items) |entry| {
            rebaseDoors(entry.before, from.constSlice(), e.name);
            rebaseDoors(entry.after, from.constSlice(), e.name);
        }
        if (moved_file or copied_here) {
            for (e.clipboard.items) |*p| _ = rebaseDoor(p, from.constSlice(), e.name);
        }
    }
    if (copied_here) e.clipboard_map = e.name;
}

pub fn rebaseDoor(p: *Placement, from: []const u8, to: map_names.Name) bool {
    return p.kind.has(.destination) and map_files.follow(&p.destination, from, to.constSlice());
}

pub fn rebaseDoors(records: []Record, from: []const u8, to: map_names.Name) void {
    for (records) |*saved| if (saved.placement) |*p| {
        _ = rebaseDoor(p, from, to);
    };
}

pub fn setMapTitle(e: *Editor, title: []const u8) !void {
    try e.endGesture();
    const before = e.map.name;
    const after = map_names.titleName(title);
    if (std.mem.eql(u8, before.constSlice(), after.constSlice())) return;
    try e.commit(.{ .title = .{ .before = before, .after = after } });
    e.map.name = after;
}

pub fn newMap(e: *Editor, name: []const u8, w: f32, d: f32) void {
    var map = World{};
    map.setName(name);
    map.floor_w = terrain_grid.clampFloor(w);
    map.floor_d = terrain_grid.clampFloor(d);
    e.reset(map, name);
    e.new_name = true;
    e.history.saved_revision = null;
}

pub fn open(e: *Editor, name: []const u8, area: *arena.Arena) !void {
    return openChecked(e, name, area, null);
}

pub fn openChecked(e: *Editor, name: []const u8, area: *arena.Arena, target: anytype) !void {
    var map = try e.store.load(name);
    errdefer map.deinit();
    if (@TypeOf(target) != @TypeOf(null)) try target.validate(&map);
    try area.validateEditor(&map);
    e.reset(map, name);
}

pub fn rememberDoorNames(e: *Editor) void {
    e.saved_doors.len = 0;
    for (e.map.placements.items) |*p| {
        if (p.kind.has(.door_name) and p.door_name.len != 0) e.saved_doors.appendAssumeCapacity(.{ .id = p.id, .name = p.door_name });
    }
}

pub fn renamedDoors(e: *const Editor) DoorList(world_store.Store.DoorRename) {
    var doors: DoorList(world_store.Store.DoorRename) = .{};
    for (e.saved_doors.constSlice()) |saved| {
        const p = e.map.at(saved.id) orelse continue;
        if (std.mem.eql(u8, saved.name.constSlice(), p.door_name.constSlice())) continue;
        doors.appendAssumeCapacity(.{ .before = saved.name, .after = p.door_name });
    }
    return doors;
}

pub fn canRenameFile(e: *const Editor) bool {
    return !e.new_name and map_names.validName(e.name) and (e.store.containsFile(e.name.constSlice()) catch false);
}

pub fn renameFile(e: *Editor, name: []const u8) !void {
    if (!e.canRenameFile()) return error.NoRenamableMap;
    if (!map_names.validDestination(name)) return error.InvalidMapName;
    const previous = e.name.constSlice();
    if (map_files.sameName(name, previous)) return;
    try e.endGesture();
    var copy = try e.copyForFilename(map_names.boundedName(name));
    defer copy.deinit();
    const doors = e.renamedDoors();
    var slots = try save_slots.MapRename.prepare(&e.store, previous, name);
    defer slots.deinit();
    try e.store.saveLinkedWithSlots(&copy, previous, name, doors.constSlice(), slots.updates.slice());
    e.rebaseName(name, true);
    e.markSaved();
    if (slots.skipped.count() == 0) return e.say("Renamed map file to {s}", .{name});
    const separator = ", ";
    const number_text = text_format.Format("{d}", .{std.math.IntFittingRange(0, save_slots.count)});
    var numbers: std.BoundedArray(u8, save_slots.count * (separator.len + number_text.max)) = .{};
    var skipped = slots.skipped.iterator();
    while (skipped.next()) |slot| {
        if (numbers.len != 0) numbers.appendSliceAssumeCapacity(separator);
        var number: number_text.Buffer = undefined;
        numbers.appendSliceAssumeCapacity(number_text.print(&number, .{@intCast(slot.number())}));
    }
    e.say("Map renamed. Skipped unreadable saves ({s}).", .{numbers.constSlice()});
}

pub fn save(e: *Editor) !void {
    if (e.name.len == 0) return error.UnnamedMap;
    try e.endGesture();
    const doors = e.renamedDoors();
    if (e.new_name) {
        try e.store.saveNew(&e.map, e.name.constSlice());
    } else if (doors.len != 0) {
        try e.store.saveLinked(&e.map, e.name.constSlice(), null, doors.constSlice());
    } else try e.store.save(&e.map, e.name.constSlice());
    e.markSaved();
}

pub fn saveAs(e: *Editor, name: map_names.Name, width: f32, depth: f32) !void {
    if (!e.objectsFitFloor(width, depth)) return error.FloorDoesNotFit;
    if (e.gesture != null) {
        if (!e.fitsFloor(width, depth)) return error.FloorDoesNotFit;
        try e.endGesture();
    }
    const before = e.header();
    const after = e.floorHeader(width, depth);
    const resized = !std.meta.eql(before, after);
    var copy = try e.copyForFilename(name);
    defer copy.deinit();

    var edit = Entry{};
    errdefer edit.deinit();
    if (resized) {
        edit.header_before = before;
        edit.header_after = after;
        copy.floor_w = after.floor_w;
        copy.floor_d = after.floor_d;
        copy.areas.rebuild(copy.floor()) catch |err| switch (err) {
            error.InvalidAreaBorder => return error.FloorDoesNotFit,
            else => return err,
        };
        var ground = terrain.Ground{};
        defer ground.deinit();
        ground.buildEditorSurface(&copy);
        if (ground.stranded_water) {
            const cells = try strandedEdits(&copy, &ground, null);
            edit.terrain = cells;
            for (cells) |cell| copy.terrain.water.put(cell.index, cell.after);
        }
        try e.reserveEdit();
    }
    try e.store.saveNew(&copy, name.constSlice());
    e.rebaseName(name.constSlice(), false);
    if (resized) {
        std.mem.swap(area_map.Set, &e.map.areas, &copy.areas);
        e.applyHeader(after);
        if (edit.terrain) |cells| e.setTerrain(cells, true);
        e.recordEdit(edit);
    }
    e.markSaved();
}

pub fn copyForFilename(e: *const Editor, name: map_names.Name) !World {
    var copy = try e.map.clone();
    const source = e.name.constSlice();
    followFilename(&copy, source, name.constSlice());
    if (source.len != 0) {
        for (copy.placements.items) |*p| _ = rebaseDoor(p, source, name);
    }
    return copy;
}

pub fn markSaved(e: *Editor) void {
    e.new_name = false;
    e.rememberDoorNames();
    e.history.saved_revision = e.history.map_revision;
}
