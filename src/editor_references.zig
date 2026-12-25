const std = @import("std");
const text_format = @import("text_format.zig");
const area_map = @import("areas.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const scripting = @import("map_script.zig");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const editor_history = @import("editor_history.zig");

const Entry = editor_history.Entry;
const World = world.World;
const Placement = map_placement.Placement;
const gpa = std.heap.page_allocator;

const editor = @import("editor.zig");
const Editor = editor.Editor;
const bossCandidate = editor.bossCandidate;
const untitled_area = editor.untitled_area;

pub const AreaEdit = union(enum) {
    name_floor,
    add: struct { path: area_map.Path, side: area_map.Side },
    rename: usize,

    pub fn initialTitle(edit: AreaEdit, map: *const World) map_names.Name {
        return switch (edit) {
            .name_floor => map.name,
            .add => .{},
            .rename => |index| map.areas.faces.items[index].title,
        };
    }
};

pub fn replaceScript(e: *Editor, next: *scripting.Script) !void {
    if (next.sameRecords(&e.map.script)) return;
    try next.validate();
    try e.reserveEdit();
    e.recordEdit(.{ .script = e.map.script });
    next.mergeIdHistory(&e.map.script);
    e.map.script = next.*;
    next.* = .{};
}

fn startingAreaName(e: *const Editor, new_title: []const u8) map_names.Name {
    const name = e.map.name.constSlice();
    if (map_names.validTitle(name) and !map_names.sameLabel(name, new_title) and e.map.namedLocation(name) == null) return e.map.name;
    if (!map_names.sameLabel(new_title, untitled_area) and e.map.namedLocation(untitled_area) == null) return map_names.boundedName(untitled_area);
    var number: usize = 2;
    while (true) : (number += 1) {
        const numbered_text = text_format.Format("{s} {d}", .{ untitled_area.len, usize });
        var buf: numbered_text.Buffer = undefined;
        const candidate = numbered_text.print(&buf, .{ untitled_area, number });
        if (!map_names.sameLabel(new_title, candidate) and e.map.namedLocation(candidate) == null) return map_names.boundedName(candidate);
    }
}

pub fn editArea(e: *Editor, edit: AreaEdit, title: map_names.Name) !void {
    const name = title.constSlice();
    const areas = &e.map.areas;
    if (!map_names.validTitle(name)) return error.InvalidAreaTitle;
    if (e.map.namedLocation(name) != null) return error.DuplicateLocationName;
    if (areas.named(name)) |other| {
        if (edit != .rename or edit.rename != other) return error.DuplicateLocationName;
    }
    var next = try areas.clone();
    errdefer next.deinit();
    var script_before: ?scripting.Script = null;
    errdefer if (script_before) |*before| before.deinit();
    var old_title: map_names.Name = .{};
    switch (edit) {
        .name_floor => {
            if (next.base.len != 0) return error.InvalidAreaTitle;
            next.base = title;
            try next.rebuild(e.map.floor());
        },
        .add => |add| {
            if (next.base.len == 0) next.base = startingAreaName(e, name);
            try next.add(e.map.floor(), title, add.path, add.side);
            try next.rebuild(e.map.floor());
        },
        .rename => |index| {
            if (index >= next.faces.items.len) return error.InvalidAreaTitle;
            old_title = next.faces.items[index].title;
            if (std.mem.eql(u8, old_title.constSlice(), name)) {
                next.deinit();
                return;
            }
            script_before = try e.scriptBeforeLocationEdit(old_title.constSlice());
            next.rename(index, title);
        },
    }
    try e.reserveEdit();
    commitAreas(e, next, script_before);
    if (script_before != null) e.renameScriptLocation(old_title.constSlice(), scripting.LocationName.holding(map_names.boundedName(name)));
}

fn commitAreas(e: *Editor, next: area_map.Set, script_before: ?scripting.Script) void {
    e.recordEdit(.{ .areas = e.map.areas, .script = script_before });
    e.map.areas = next;
}

pub fn reshapeAreas(e: *Editor, next: area_map.Set) !void {
    try e.reserveEdit();
    commitAreas(e, next, null);
}

pub fn setBoss(e: *Editor, id: u32, target: ?u32) !void {
    const door = e.map.at(id) orelse return;
    if (door.kind != .fog_door or !e.selected(id)) return;
    var ids: std.BoundedArray(u32, 2) = .{};
    ids.appendAssumeCapacity(id);
    var key: u32 = 0;
    if (target) |boss_id| {
        const boss = e.map.at(boss_id) orelse return error.UnknownBoss;
        if (!bossCandidate(boss.kind)) return error.UnknownBoss;
        key = boss.boss;
        if (key == 0) {
            key = e.unusedBossKey();
            ids.appendAssumeCapacity(boss_id);
        }
    }
    if (key == door.boss) return;
    const Link = struct {
        fn change(value: u32, entry: *Entry) !void {
            for (entry.after) |*record_| record_.placement.?.boss = value;
        }
    };
    try editRecords(e, ids.constSlice(), key, Link.change);
}

pub fn editCrystalName(e: *Editor, id: u32, text: []const u8) !void {
    const old = e.map.at(id) orelse return;
    if (!e.selected(id) or old.kind != .crystal) return;
    const name = map_names.titleName(text);
    if (std.mem.eql(u8, old.crystal_name.constSlice(), name.constSlice())) return;
    const Rename = struct {
        fn change(crystal_name: map_names.Name, entry: *Entry) !void {
            entry.after[0].placement.?.crystal_name = crystal_name;
        }
    };
    try editRecords(e, &.{id}, name, Rename.change);
}

fn editRecords(e: *Editor, ids: []const u32, context: anytype, comptime change: anytype) !void {
    try e.endGesture();
    var entry = try e.editedRecords(ids);
    {
        errdefer entry.deinit();
        try change(context, &entry);
    }
    try e.commit(entry);
    e.replacePresent(entry.after);
}

pub const DoorEdit = union(enum) {
    name: []const u8,
    link: struct { map: []const u8, door: []const u8 },
};

pub fn editDoor(e: *Editor, id: u32, edit: DoorEdit) !void {
    const old = e.map.at(id) orelse return;
    if (!e.selected(id) or !old.kind.has(.destination)) return;
    var next = old;
    switch (edit) {
        .name => |name| {
            if (name.len != 0 and !map_names.validDestination(name)) return error.InvalidDoorName;
            if (e.map.namedDoor(name)) |other| if (other != id) return error.DuplicateDoorName;
            next.door_name = map_names.boundedName(name);
        },
        .link => |link| {
            if (link.map.len != 0 and !map_names.validDestination(link.map)) return error.InvalidMapName;
            if (link.door.len != 0 and !map_names.validDestination(link.door)) return error.InvalidDoorName;
            next.destination = map_names.boundedName(link.map);
            next.target_door = map_names.boundedName(link.door);
        },
    }
    if (next.same(old)) return;
    var affected = std.ArrayListUnmanaged(u32){};
    defer affected.deinit(gpa);
    try affected.append(gpa, id);
    const rename_links = edit == .name and old.door_name.len != 0;
    if (rename_links) for (e.map.placements.items) |*p| {
        if (!e.targetsLocalDoor(p, old.door_name.constSlice())) continue;
        if (p.id == id) {
            retargetDoor(&next, next.door_name);
        } else try affected.append(gpa, p.id);
    };
    const Relink = struct {
        fn change(door: Placement, entry: *Entry) !void {
            entry.after[0].placement = door;
            for (entry.after[1..]) |*linked| retargetDoor(&linked.placement.?, door.door_name);
        }
    };
    try editRecords(e, affected.items, next, Relink.change);
}

pub fn targetsLocalDoor(e: *const Editor, p: *const Placement, name: []const u8) bool {
    return p.kind.has(.target_door) and e.localDestination(p.destination.constSlice()) and
        map_names.sameLabel(p.target_door.constSlice(), name);
}

pub fn danglingLocalLink(e: *const Editor, p: *const Placement) bool {
    return p.kind.has(.target_door) and p.target_door.len != 0 and
        e.localDestination(p.destination.constSlice()) and e.map.namedDoor(p.target_door.constSlice()) == null;
}

pub fn retargetDoor(p: *Placement, target: map_names.Name) void {
    p.target_door = target;
    if (target.len == 0) p.destination = map_names.no_name;
}

fn linksLocation(e: *const Editor, name: []const u8) bool {
    for (e.map.script.triggers.items) |*rule| if (rule.linkedTo(name)) return true;
    return false;
}

pub fn scriptBeforeLocationEdit(e: *const Editor, old_name: []const u8) !?scripting.Script {
    return if (linksLocation(e, old_name)) try e.map.script.clone() else null;
}

pub fn renameScriptLocation(e: *Editor, old_name: []const u8, name: scripting.LocationName) void {
    for (e.map.script.triggers.items) |*rule| rule.renameLocation(old_name, name);
}

pub fn localDestination(e: *const Editor, name: []const u8) bool {
    return name.len == 0 or map_files.sameName(name, e.name.constSlice());
}

pub fn editLocationName(e: *Editor, id: u32, name: []const u8) !void {
    const old = e.map.at(id) orelse return;
    if (!e.selected(id) or !old.kind.has(.location_name)) return;
    if (name.len != 0 and !map_names.validDestination(name)) return error.InvalidLocationName;
    if (old.kind == .location) {
        if (std.mem.eql(u8, old.location_name.constSlice(), name)) return;
        if (e.map.areas.named(name) != null) return error.DuplicateLocationName;
        if (e.map.namedLocation(name)) |other| if (other.id != id) return error.DuplicateLocationName;
    } else if (name.len != 0 and e.map.namedLocation(name) == null) return error.UnknownLocation;
    var affected: std.ArrayListUnmanaged(u32) = .{};
    defer affected.deinit(gpa);
    if (old.kind == .location) {
        try affected.append(gpa, id);
        if (old.location_name.len != 0) {
            for (e.map.placements.items) |*p| {
                if (p.isDropBoulder() and map_names.sameLabel(p.location_name.constSlice(), old.location_name.constSlice())) {
                    try affected.append(gpa, p.id);
                }
            }
        }
    } else {
        for (e.selection.items) |selected_id| {
            const p = e.map.at(selected_id) orelse continue;
            if (p.kind == .boulder and !std.mem.eql(u8, p.location_name.constSlice(), name)) try affected.append(gpa, selected_id);
        }
    }
    if (affected.items.len == 0) return;
    const relink = old.kind == .location and linksLocation(e, old.location_name.constSlice());
    const Rename = struct {
        e: *const Editor,
        relink: bool,
        named: map_names.Name,

        fn change(c: @This(), entry: *Entry) !void {
            if (c.relink) entry.script = try c.e.map.script.clone();
            for (entry.after) |*after| after.placement.?.location_name = c.named;
        }
    };
    try editRecords(e, affected.items, Rename{ .e = e, .relink = relink, .named = map_names.boundedName(name) }, Rename.change);
    if (relink) {
        const location_name = scripting.LocationName.holding(map_names.boundedName(name));
        e.renameScriptLocation(old.location_name.constSlice(), location_name);
    }
}
