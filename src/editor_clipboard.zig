const std = @import("std");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const rl = @import("raylib");
const map_files = @import("map_files.zig");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const editor_history = @import("editor_history.zig");
const editor_fields = @import("editor_fields.zig");
const editor_placement = @import("editor_placement.zig");
const editor = @import("editor.zig");
const editor_roster = @import("editor_roster.zig");

const Field = editor_fields.Field;
const listed = editor_fields.listed;
const kindFields = editor_fields.kindFields;
const Record = editor_history.Record;
const CellEdit = editor_history.CellEdit;
const terrain = arena.terrain;
const Placement = map_placement.Placement;
const V = rl.Vector3;
const v = V.init;
const gpa = std.heap.page_allocator;
const retargetDoor = Editor.retargetDoor;
const placementOrder = Editor.placementOrder;
const CellCopy = editor.CellCopy;
const Appending = Editor.Appending;
const start_id = editor.start_id;
const sameCliffCorners = Editor.sameCliffCorners;
const Editor = editor.Editor;

pub fn deleteSelection(e: *Editor) !void {
    var ids = std.ArrayListUnmanaged(u32){};
    defer ids.deinit(gpa);
    var locations = std.ArrayListUnmanaged(map_names.Name){};
    defer locations.deinit(gpa);
    var doors = std.ArrayListUnmanaged(map_names.Name){};
    defer doors.deinit(gpa);
    for (e.selection.items) |id| {
        const p = e.map.at(id) orelse continue;
        try ids.append(gpa, id);
        if (p.kind == .location and p.location_name.len != 0) try locations.append(gpa, p.location_name);
        if (p.door_name.len != 0) try doors.append(gpa, p.door_name);
    }
    const deleting = ids.items.len;
    if (deleting == 0) return;
    try e.roster.sync(e);
    var links = editor_roster.each(e, .linked);
    while (links.next()) |p| {
        const linked = if (p.kind == .fog_door) link: {
            const boss = e.map.bossPlacement(p.boss) orelse continue;
            break :link e.selected(boss.id);
        } else if (p.isDropBoulder()) link: {
            for (locations.items) |*name| {
                if (map_names.sameLabel(p.location_name.constSlice(), name.constSlice())) break :link true;
            }
            break :link false;
        } else link: {
            if (!p.kind.has(.target_door)) continue;
            for (doors.items) |*name| if (e.targetsLocalDoor(p, name.constSlice())) break :link true;
            break :link false;
        };
        if (linked and !e.selected(p.id)) try ids.append(gpa, p.id);
    }
    var removal = if (deleting == ids.items.len)
        editor_history.Entry{ .before = try e.snapshotRecords(ids.items) }
    else
        try e.editedRecords(ids.items);
    errdefer removal.deinit();
    for (removal.after, 0..) |*change, i| {
        if (i < deleting) {
            change.placement = null;
            continue;
        }
        const p = &change.placement.?;
        if (p.kind == .fog_door) p.boss = 0 else if (p.isDropBoulder()) p.location_name = map_names.no_name else retargetDoor(p, map_names.no_name);
    }
    for (locations.items) |name| {
        removal.script = try e.scriptBeforeLocationEdit(name.constSlice());
        if (removal.script != null) break;
    }
    try e.reserveEdit();
    try e.applyRecords(removal.after, removal.before, false);
    errdefer e.restoreDeleted(removal.before, deleting);
    try e.commitReserved(&removal);
    e.pruneSelection();
    if (removal.script != null) {
        for (locations.items) |name| e.renameScriptLocation(name.constSlice(), .{});
    }
}

pub fn restoreDeleted(e: *Editor, before: []const Record, deleting: usize) void {
    e.replacePresent(before[deleting..]);
    const placements = &e.map.placements;
    for (before[0..deleting]) |saved| {
        const p = saved.placement.?;
        placements.appendAssumeCapacity(p);
        e.touch(p.id, p.kind);
    }
    std.mem.sort(Placement, placements.items, {}, placementOrder);
}

pub fn copySelection(e: *Editor) !void {
    const floor = terrain.Window.floor(e.map.halfX(), e.map.halfZ());
    var cells = std.ArrayListUnmanaged(terrain.CellId){};
    defer cells.deinit(gpa);
    for (e.selected_cells.items) |c| {
        if (floor.containsCell(c)) try cells.append(gpa, c);
    }
    for (e.selection.items) |id| {
        if (e.map.at(id) != null) break;
    } else if (cells.items.len == 0) return;
    try e.clipboard.ensureTotalCapacity(gpa, e.selection.items.len);
    try e.clipboard_cells.ensureTotalCapacity(gpa, cells.items.len);
    e.clipboard.clearRetainingCapacity();
    e.clipboard_cells.clearRetainingCapacity();
    var center = v(0, 0, 0);
    for (e.selection.items) |id| {
        const p = e.map.at(id) orelse continue;
        e.clipboard.appendAssumeCapacity(p);
        center.x += p.x;
        center.z += p.z;
    }
    if (e.clipboard.items.len != 0) center = center.scale(1 / @as(f32, @floatFromInt(e.clipboard.items.len)));
    if (cells.items.len != 0) {
        const anchor = CellCopy.anchorOf(cells.items);
        center = v(terrain.lattice.center(anchor[0]), 0, terrain.lattice.center(anchor[1]));
        for (cells.items) |c| e.clipboard_cells.appendAssumeCapacity(.of(&e.map.terrain, c, anchor));
    }
    for (e.clipboard.items) |*p| {
        p.id = map_placement.unplaced_id;
        p.x -= center.x;
        p.z -= center.z;
        if (p.roll_to) |*to| to.* = .{ to[0] - center.x, to[1] - center.z };
    }
    e.clipboard_map = e.name;
    if (e.clipboard.items.len == 0) {
        e.say("Copied terrain", .{});
    } else if (cells.items.len == 0) {
        e.say("Copied {d}", .{e.clipboard.items.len});
    } else e.say("Copied {d} with terrain", .{e.clipboard.items.len});
}

pub fn clearCopiedNames(e: *const Editor, p: *Placement) void {
    if (e.map.namedDoor(p.door_name.constSlice()) != null) p.door_name = map_names.no_name;
    if (p.kind == .location and e.map.hasLocation(p.location_name.constSlice())) p.location_name = map_names.no_name;
}

pub fn unusedBossKey(e: *const Editor) u32 {
    var key = e.map.next_id;
    while (e.map.bossPlacement(key) != null) key += 1;
    return key;
}

pub fn relinkCopies(e: *Editor, first: usize, local: bool) void {
    const copies = e.map.placements.items[first..];
    for (copies) |*door| {
        if (door.kind != .fog_door or door.boss == 0) continue;
        for (copies) |*target| {
            if (target.kind.foe() and target.boss == door.boss) break;
        } else if (!local or e.map.bossPlacement(door.boss) == null) {
            door.boss = 0;
        }
    }
    for (copies) |*target| {
        if (!target.kind.foe() or target.boss == 0) continue;
        const old = target.boss;
        target.boss = 0;
        for (copies) |*door| {
            if (door.kind != .fog_door or door.boss != old) continue;
            if (target.boss == 0) target.boss = e.unusedBossKey();
            door.boss = target.boss;
        }
    }
}

pub fn canPaste(e: *const Editor) bool {
    return e.clipboard.items.len != 0 or e.clipboard_cells.items.len != 0;
}

pub fn pasteAt(e: *Editor, cursor: V) !void {
    if (!e.canPaste()) return;
    try e.selection.ensureTotalCapacity(gpa, e.clipboard.items.len);
    var at = cursor;
    var cell_edits = std.ArrayListUnmanaged(CellEdit){};
    defer cell_edits.deinit(gpa);
    var pasted_cells = std.ArrayListUnmanaged(terrain.CellId){};
    defer pasted_cells.deinit(gpa);
    var appending = Appending.begin(e);
    defer appending.end(e);
    defer if (!appending.committed) e.setTerrain(cell_edits.items, false);
    if (e.clipboard_cells.items.len != 0) {
        const anchor = terrain.floorCell(cursor.x, cursor.z, e.map.halfX(), e.map.halfZ()) orelse
            terrain.cellAt(cursor.x, cursor.z) orelse return;
        const target = terrain.coords(anchor);
        at = v(terrain.lattice.center(target[0]), cursor.y, terrain.lattice.center(target[1]));
        const floor = terrain.Window.floor(e.map.halfX(), e.map.halfZ());
        for (e.clipboard_cells.items) |copy| {
            const c = terrain.neighbor(anchor, copy.offset[0], copy.offset[1]) orelse continue;
            if (!floor.containsCell(c)) continue;
            try pasted_cells.append(gpa, @intCast(c));
            inline for (comptime std.enums.values(terrain.Grid.Layer)) |layer| {
                const value = copy.values.get(layer);
                const before = e.map.terrain.get(layer, c);
                if (before != value) {
                    try cell_edits.append(gpa, .{ .index = @intCast(c), .layer = layer, .before = before, .after = value });
                    e.setCell(layer, c, value);
                }
            }
        }
    }
    var crowd = try editor_placement.Crowd.init(e, &.{}, e.clipboard.items.len);
    defer crowd.deinit();
    for (e.clipboard.items) |source| {
        var p = source;
        e.clearCopiedNames(&p);
        p.x += at.x;
        p.z += at.z;
        if (p.roll_to) |*to| {
            to.* = .{ to[0] + at.x, to[1] + at.z };
            e.map.floor().clamp(&to[0], &to[1]);
        }
        if (!e.map.floor().contains(p.x, p.z)) return e.say("Paste would cross the map edge", .{});
        const refusal = crowd.check(p);
        if (refusal != .ok) return e.refuse(refusal, p.kind);
        _ = try e.appendPlacement(p);
        crowd.add(p.kind);
    }
    for (e.map.placements.items[appending.first..]) |*pasted| {
        if (e.danglingLocalLink(pasted)) retargetDoor(pasted, map_names.no_name);
        const p = pasted.*;
        if (p.isDropBoulder() and e.map.namedLocation(p.location_name.constSlice()) == null) {
            return e.say("Paste the boulder with its named location", .{});
        }
        const refusal = e.wetOr(p, .ok);
        if (refusal != .ok) return e.refuse(refusal, p.kind);
    }
    e.relinkCopies(appending.first, map_files.sameName(e.clipboard_map.constSlice(), e.name.constSlice()));
    if (e.clipboard.items.len != 0 and !e.looksFit(&.{})) return e.refuse(.looks, e.clipboard.items[0].kind);
    try appending.commitWith(e, cell_edits.items);
    e.selectAppended(appending.first);
    try e.selectCells(pasted_cells.items);
    e.arm(.none);
}

pub const GroupEdit = enum { move_x, move_z, rotate, scale };

pub const group_turn: f32 = 15;

pub const group_scale: f32 = 1.1;

pub const group_shift: f32 = 0.5;

pub fn transformGroup(e: *Editor, action: GroupEdit, positive: bool) !void {
    if (e.selection.items.len < 2) return;
    const center = e.selectionCenter() orelse return;
    const sign: f32 = if (positive) 1 else -1;
    const angle = if (action == .rotate) sign * group_turn else 0;
    const turn = arena.masonry.Turn.of(angle);
    const scale: f32 = if (action != .scale) 1 else if (positive) group_scale else 1.0 / group_scale;
    try e.beginGesture();
    for (e.selection.items) |id| {
        const old = e.placementOf(id).?;
        const offset = turn.apply(old.x - center.x, old.z - center.z);
        const x = center.x + offset.x * scale + (if (action == .move_x) sign * group_shift else 0);
        const z = center.z + offset.y * scale + (if (action == .move_z) sign * group_shift else 0);
        if (!e.map.floor().contains(x, z)) {
            try e.cancelGesture();
            return e.say("Group would cross the map edge", .{});
        }
        if (id == start_id) {
            var marker = Placement{ .kind = old.kind, .x = x, .z = z, .yaw = old.yaw };
            Field.yaw.shift(&marker, angle);
            e.applyStandIn(marker);
            continue;
        }
        const p = e.map.get(id).?;
        p.x = x;
        p.z = z;
        const fields = kindFields(p.kind);
        if (!p.kind.cliff() and listed(fields, .yaw)) Field.yaw.shift(p, angle);
        if (listed(fields, .lean_dir)) Field.lean_dir.shift(p, angle);
        if (listed(fields, .scale)) p.scale *= scale;
        for (map_placement.fieldsOf(p.kind)) |f| switch (f) {
            .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight, .weather, .night_weather, .weather_strength, .night_strength, .weather_cycle, .path => {},
            .w, .d, .top => map_placement.floatOf(p, f).?.* *= scale,
            .lean, .lean_dir, .lift, .seed, .missing, .mirror, .item, .note, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .fell_from_far, .ricketiness, .brittle, .round, .raised, .unlit, .spawn_time, .ai, .boss => {},
        };
        if (!map_placement.accepted(p.*)) {
            try e.cancelGesture();
            return e.say("Group scale exceeds an object's size limits", .{});
        }
        map_placement.clampFields(p);
        e.touchGeometry(id, p.kind);
    }
    for (e.selection.items) |id| {
        const p = e.map.get(id) orelse continue;
        if (p.kind.cliff()) e.orient(p);
    }
    try e.finishPlacementGesture();
}

pub fn duplicateSelection(e: *Editor) !void {
    if (e.selection.items.len == 0) return;
    var appending = Appending.begin(e);
    defer appending.end(e);
    try e.roster.sync(e);
    var census = e.roster.census;
    for (e.selection.items) |id| {
        const original = (e.map.get(id) orelse continue).*;
        if (census.full(original.kind)) {
            e.refuse(.full, original.kind);
            continue;
        }
        var placement = jitter.reroll(original, e.prng.random());
        e.clearCopiedNames(&placement);
        const refusal = e.wetOr(placement, .ok);
        if (refusal != .ok) {
            e.refuse(refusal, placement.kind);
            continue;
        }
        const ground = e.ground_state;
        _ = try e.appendPlacement(placement);
        if (sameCliffCorners(&original, &placement)) e.ground_state = ground;
        census.add(original.kind);
    }
    if (appending.first == e.map.placements.items.len) return;
    e.relinkCopies(appending.first, true);
    try appending.commit(e);
    e.selectAppended(appending.first);
}

pub fn rerollSelection(e: *Editor) !void {
    if (e.selection.items.len == 0) return;
    const Reroll = struct {
        fn change(random: std.Random, p: *Placement) bool {
            p.* = jitter.reroll(p.*, random);
            return true;
        }
    };
    try e.changeSelected(.required, e.prng.random(), Reroll.change);
}
