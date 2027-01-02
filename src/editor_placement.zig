const std = @import("std");
const map_items = @import("map_items.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const rl = @import("raylib");
const map_settings = @import("map_settings.zig");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const gen = @import("generation.zig");
const editor_history = @import("editor_history.zig");
const editor_fields = @import("editor_fields.zig");
const editor_roster = @import("editor_roster.zig");
const wardrobe = @import("wardrobe.zig");

const Field = editor_fields.Field;
const listed = editor_fields.listed;
const kindFields = editor_fields.kindFields;
const Record = editor_history.Record;
const CellEdit = editor_history.CellEdit;
const terrain = arena.terrain;
const Placement = map_placement.Placement;
const Kind = map_placement.Kind;
const V = rl.Vector3;
const v = V.init;
const gpa = std.heap.page_allocator;

const editor = @import("editor.zig");
const start_id = editor.start_id;
const Editor = editor.Editor;

pub const FootingOf = struct {
    map: u32,
    placements: u64,
    len: usize,
    next_id: u32,
    floor: terrain_grid.Floor,

    fn of(e: *const Editor) FootingOf {
        return .{ .map = e.map_serial, .placements = e.placement_serial, .len = e.map.placements.items.len, .next_id = e.map.next_id, .floor = e.map.floor() };
    }
};

pub const FootingEdit = struct { gesture: u32, map: FootingOf };

pub fn check(e: *Editor, p: Placement, ignore: []const u32) jitter.Refusal {
    e.roster.sync(e) catch return e.wetOr(p, jitter.check(&e.map, p, ignore));
    return e.wetOr(p, neighbors(e, &e.roster.census).check(p, ignore));
}

fn neighbors(e: *const Editor, census: *const jitter.Census) jitter.Neighbors {
    const rows = e.roster.rows.slice();
    return .{ .map = &e.map, .census = census, .ids = rows.items(.id), .reaches = rows.items(.reach) };
}

pub fn checkGhost(e: *Editor, p: Placement) jitter.Refusal {
    return e.check(p, &.{});
}

pub const Crowd = struct {
    e: *const Editor,
    ignore: []const u32,
    census: jitter.Census,
    standing: ?jitter.Standing,

    pub fn init(e: *Editor, ignore: []const u32, checks: usize) !Crowd {
        try e.roster.sync(e);
        const standing = if (checks < jitter.Standing.min_indexed_checks) null else try jitter.Standing.init(gpa, &e.map, ignore, checks);
        return .{ .e = e, .ignore = ignore, .census = e.roster.census, .standing = standing };
    }

    pub fn deinit(c: *Crowd) void {
        if (c.standing) |*s| s.deinit(gpa);
    }

    pub fn check(c: *const Crowd, p: Placement) jitter.Refusal {
        return if (c.standing) |*s| s.check(p) else neighbors(c.e, &c.census).check(p, c.ignore);
    }

    pub fn add(c: *Crowd, kind: Kind) void {
        (if (c.standing) |*s| &s.census else &c.census).add(kind);
    }
};

const Footing = struct {
    e: *Editor,
    ready: bool = false,
    gesture: ?u32 = null,

    fn check(f: *Footing, p: Placement) jitter.Refusal {
        if (f.e.selection.items.len < jitter.Standing.min_indexed_checks) return f.e.check(p, f.e.selection.items);
        if (!f.ready) {
            const e = f.e;
            const key: ?FootingEdit = if (e.openGesture()) |serial|
                if (e.continuesGesture(serial)) .{ .gesture = serial, .map = FootingOf.of(e) } else null
            else
                null;
            if (key == null or !std.meta.eql(e.footing_of, key)) {
                e.footing_of = null;
                e.footing.refill(gpa, &e.map, e.selection.items) catch return e.check(p, e.selection.items);
            }
            if (key) |current| f.gesture = current.gesture;
            f.ready = true;
        }
        return f.e.wetOr(p, f.e.footing.check(p));
    }

    fn finish(f: Footing) void {
        if (f.gesture) |serial| f.e.footing_of = .{ .gesture = serial, .map = FootingOf.of(f.e) };
    }
};

pub fn wetOr(e: *Editor, p: Placement, refusal: jitter.Refusal) jitter.Refusal {
    if (refusal != .ok) return refusal;
    if (p.kind.aquatic() and !e.groundNow().swimmable(p.x, p.z)) return .dry;
    if (p.kind == .jellyfish and !@import("jellyfish.zig").fits(e.groundNow(), p)) return .shallow;
    if (p.kind.cliff() and e.prospectiveCliff(p) == null) return .cliff;
    return refusal;
}

pub fn place(e: *Editor, p: Placement) !u32 {
    var appending = Appending.begin(e);
    defer appending.end(e);
    const id = try e.appendPlacement(p);
    try appending.commit(e);
    return id;
}

pub fn appendPlacement(e: *Editor, p: Placement) !u32 {
    const id = try e.map.add(p);
    e.roster.touch(id);
    if (p.kind.affectsTerrain()) e.disturbGround();
    return id;
}

pub const Appending = struct {
    first: usize,
    next_id: u32,
    committed: bool = false,

    pub fn begin(e: *const Editor) Appending {
        return .{ .first = e.map.placements.items.len, .next_id = e.map.next_id };
    }

    pub fn commit(a: *Appending, e: *Editor) !void {
        return a.commitWith(e, &.{});
    }

    pub fn commitWith(a: *Appending, e: *Editor, cells: []const CellEdit) !void {
        const added = e.map.placements.items[a.first..];
        if (added.len == 0 and cells.len == 0) return;
        try e.reserveEdit();
        const records = try gpa.alloc(Record, added.len);
        for (records, added) |*saved, p| saved.* = .{ .id = p.id, .placement = p };
        var edit = editor_history.Entry{ .after = records };
        errdefer edit.deinit();
        if (cells.len != 0) edit.terrain = try gpa.dupe(CellEdit, cells);
        try e.commitReserved(&edit);
        const ground = e.ground_state;
        for (added) |*p| e.touch(p.id, p.kind);
        e.ground_state = ground;
        a.committed = true;
    }

    pub fn end(a: Appending, e: *Editor) void {
        if (a.committed) return;
        for (e.map.placements.items[a.first..]) |*p| {
            e.roster.touch(p.id);
            if (p.kind.affectsTerrain()) e.disturbGround();
        }
        e.map.placements.shrinkRetainingCapacity(a.first);
        e.map.next_id = a.next_id;
    }
};

pub fn selectAppended(e: *Editor, first: usize) void {
    e.deselect();
    for (e.map.placements.items[first..]) |p| e.selection.appendAssumeCapacity(p.id);
}

const FootingCheck = enum { required, unchanged };

pub fn changeSelected(e: *Editor, comptime footing_check: FootingCheck, context: anytype, comptime change: fn (@TypeOf(context), *Placement) bool) !void {
    try e.beginGesture();
    _ = touchSelected(e, footing_check, context, change);
    try e.endGesture();
}

fn keepsFooting(e: *Editor, footing: *Footing, p: *Placement, old: Placement) bool {
    const floor = e.map.floor();
    const same_depth = p.kind != .jellyfish or p.scale == old.scale;
    if (p.kind == old.kind and p.x == old.x and p.z == old.z and same_depth and jitter.footprint(p.*, floor).eql(&jitter.footprint(old, floor))) return true;
    const refusal = footing.check(p.*);
    if (refusal == .ok or footing.check(old) != .ok) return true;
    p.* = old;
    e.roster.touch(p.id);
    e.refuse(refusal, p.kind);
    return false;
}

fn touchSelected(e: *Editor, comptime footing_check: FootingCheck, context: anytype, comptime change: fn (@TypeOf(context), *Placement) bool) bool {
    var changed = false;
    var footing = Footing{ .e = e };
    defer if (footing_check == .required) footing.finish();
    for (e.selection.items) |id| if (e.map.get(id)) |p| {
        const old = p.*;
        if (change(context, p) and (footing_check == .unchanged or keepsFooting(e, &footing, p, old))) {
            e.touchReplacement(&old, p);
            changed = true;
        }
    };
    return changed;
}

pub fn setLoot(e: *Editor, id: ?u32, loot: map_items.Loot) !void {
    if (loot.total() == 0) return;
    const Stock = struct {
        id: ?u32,
        loot: map_items.Loot,

        fn change(next: @This(), p: *Placement) bool {
            if (!p.kind.holdsItem() or p.loot.eql(next.loot)) return false;
            if (next.id) |target| if (p.id != target) return false;
            p.loot = next.loot;
            return true;
        }
    };
    try e.changeSelected(.unchanged, Stock{ .id = id, .loot = loot }, Stock.change);
}

pub fn stepStyle(e: *Editor, row: usize, forward: bool) !void {
    const first = e.firstPlacement() orelse return;
    const model = first.kind.styled() orelse return;
    const Restyle = struct {
        next: ?gen.Style,
        model: gen.Style.Model,
        row: usize,
        fn change(c: @This(), p: *Placement) bool {
            if (p.kind.styled() != c.model) return false;
            gen.Style.adopt(&p.style, c.next, c.model, c.row);
            return true;
        }
    };
    try e.changeSelected(.required, Restyle{ .next = gen.Style.stepped(first.style, model, row, forward), .model = model, .row = row }, Restyle.change);
}

pub fn tailoredAs(kind: map_placement.Kind, model: wardrobe.Model) bool {
    return wardrobe.tailorable(kind) and wardrobe.Model.of(kind) == model;
}

pub fn leadModel(e: *const Editor) ?wardrobe.Model {
    return wardrobe.Model.of(e.leadKind() orelse return null);
}

pub fn tailor(e: *Editor, part: wardrobe.Part, base: wardrobe.Material, edit: wardrobe.MaterialEdit) !bool {
    if (e.gesture == null) try e.beginGesture();
    const Adopt = struct {
        model: wardrobe.Model,
        part: wardrobe.Part,
        base: wardrobe.Material,
        edit: wardrobe.MaterialEdit,
        fn change(c: @This(), p: *Placement) bool {
            if (!tailoredAs(p.kind, c.model)) return false;
            const own = p.tailoring.at(c.part);
            const before = own.over(c.base);
            var after = before;
            c.edit.apply(&after);
            if (std.meta.eql(before, after)) return false;
            own.adopt(before, after);
            return true;
        }
    };
    const model = e.leadModel() orelse return true;
    const serial = e.cuts_serial;
    if (!touchSelected(e, .unchanged, Adopt{ .model = model, .part = part, .base = base, .edit = edit }, Adopt.change)) return true;
    const same_selection = e.continuesGesture(e.gesture_serial);
    if (e.gesture.?.look_room) |*room| {
        if (same_selection and room.serial == serial and room.part == part) {
            room.serial = e.cuts_serial;
            return true;
        }
    }
    const available = freeCuts(e, &.{}) orelse {
        try e.cancelGesture();
        e.refuse(.looks, e.leadKind().?);
        return false;
    };
    // Repeated edits of one part can add at most one cut per selected object.
    if (same_selection and available >= e.selection.items.len) {
        e.gesture.?.look_room = .{ .part = part, .serial = e.cuts_serial };
    }
    return true;
}

fn freeCuts(e: *const Editor, extra: []const Placement) ?usize {
    var cuts = wardrobe.Cuts{};
    var tailored = editor_roster.each(e, .tailored);
    while (tailored.next()) |p| cuts.wear(p[0..1]) catch return null;
    cuts.wear(extra) catch return null;
    return cuts.remaining();
}

pub fn looksFit(e: *const Editor, extra: []const Placement) bool {
    return freeCuts(e, extra) != null;
}

fn looksFitWith(e: *const Editor, p: Placement) bool {
    return p.tailoring.empty() or e.looksFit(&.{p});
}

pub fn untailor(e: *Editor, part: wardrobe.Part) !void {
    const Strip = struct {
        model: ?wardrobe.Model,
        part: wardrobe.Part,
        fn change(c: @This(), p: *Placement) bool {
            if (!tailoredAs(p.kind, c.model orelse return false)) return false;
            const own = p.tailoring.at(c.part);
            if (own.empty()) return false;
            own.* = .{};
            return true;
        }
    };
    try e.changeSelected(.unchanged, Strip{ .model = e.leadModel(), .part = part }, Strip.change);
}

pub fn startStandIn(e: *const Editor) Placement {
    return standIn(e.map.start);
}

fn standIn(start: map_settings.Start) Placement {
    return .{ .id = start_id, .kind = .pib, .x = start.x, .z = start.z, .yaw = start.yaw };
}

pub fn placementOf(e: *const Editor, id: u32) ?Placement {
    return if (id == start_id) e.startStandIn() else e.map.at(id);
}

fn placementBefore(e: *const Editor, index: usize, id: u32) ?Placement {
    const g = e.gesture orelse return e.placementOf(id);
    if (id == start_id) return standIn(g.header_before.start);
    if (index < g.before.len and g.before[index].id == id) return g.before[index].placement;
    for (g.before) |*r| if (r.id == id) return r.placement;
    return e.placementOf(id);
}

// Measure from gesture start so a clamped or refused lead cannot accumulate group drift.
pub fn setField(e: *Editor, field: Field, value: f32) void {
    const first = placementBefore(e, 0, e.lead() orelse return) orelse return;
    const delta = value - field.get(first);
    if (delta == 0) {
        const gesture = e.gesture orelse return;
        e.replacePresent(gesture.before);
        e.map.start = gesture.header_before.start;
        return;
    }
    const Shift = struct {
        e: *const Editor,
        field: Field,
        delta: f32,

        fn apply(s: @This(), i: usize, p: *Placement, fields: []const Field) void {
            if (!listed(fields, s.field)) return;
            p.* = placementBefore(s.e, i, p.id) orelse p.*;
            s.field.shift(p, s.delta);
        }
    };
    editFieldsIndexed(e, Shift{ .e = e, .field = field, .delta = delta }, Shift.apply);
}

pub fn applyStandIn(e: *Editor, marker: Placement) void {
    if (marker.x != e.map.start.x or marker.z != e.map.start.z) e.moveStart(marker.x, marker.z);
    if (marker.yaw != e.map.start.yaw) e.map.start.yaw = @mod(marker.yaw, 360);
}

pub fn moveStart(e: *Editor, x: f32, z: f32) void {
    e.map.start.x = x;
    e.map.start.z = z;
    e.map.floor().clamp(&e.map.start.x, &e.map.start.z);
}

pub fn editSelection(e: *Editor, context: anytype, comptime edit: fn (@TypeOf(context), *Placement) void) void {
    const Whole = struct {
        fn apply(c: @TypeOf(context), p: *Placement, _: []const Field) void {
            edit(c, p);
        }
    };
    e.editFields(context, Whole.apply);
}

pub fn editFields(e: *Editor, context: anytype, comptime edit: fn (@TypeOf(context), *Placement, []const Field) void) void {
    const Apply = struct {
        fn run(c: @TypeOf(context), _: usize, p: *Placement, fields: []const Field) void {
            edit(c, p, fields);
        }
    };
    editFieldsIndexed(e, context, Apply.run);
}

fn editFieldsIndexed(e: *Editor, context: anytype, comptime edit: fn (@TypeOf(context), usize, *Placement, []const Field) void) void {
    var footing = Footing{ .e = e };
    defer footing.finish();
    for (e.selection.items, 0..) |id, i| {
        if (id == start_id) {
            var marker = e.startStandIn();
            edit(context, i, &marker, &editor_fields.start_fields);
            e.applyStandIn(marker);
            continue;
        }
        const p = e.map.get(id) orelse continue;
        const old = p.*;
        edit(context, i, p, kindFields(p.kind));
        if (std.meta.eql(old, p.*)) continue;
        if (p.x != old.x or p.z != old.z) e.map.floor().clamp(&p.x, &p.z);
        map_placement.clampFields(p);
        if (std.meta.eql(old, p.*) or !keepsFooting(e, &footing, p, old)) continue;
        e.touchReplacement(&old, p);
    }
}

pub fn armedKind(e: *const Editor) ?Kind {
    if (e.armed == .favorite) return e.favorites.items()[e.armed.favorite].placement.kind;
    return e.armed.paletteKind();
}

pub fn rollGhost(e: *Editor, x: f32, z: f32) void {
    const kind = e.armedKind() orelse {
        e.ghost = null;
        return;
    };
    var px = x;
    var pz = z;
    e.map.floor().clamp(&px, &pz);
    const fresh = e.ghost == null or e.ghost.?.kind != kind;
    const cursor = [2]f32{ px, pz };
    const ground_serial = if (kind.sited() or kind.aquatic()) e.groundNow().serial else 0;
    const ground_changed = ground_serial != e.ghost_ground_serial;
    if (!fresh and !e.ghost_needs_check and std.meta.eql(cursor, e.ghost_cursor) and !ground_changed) return;
    e.ghost_cursor = cursor;
    e.ghost_ground_serial = ground_serial;
    if (fresh) {
        e.ghost = if (e.armed == .favorite) e.favorites.items()[e.armed.favorite].placement else jitter.roll(kind, e.prng.random(), px, pz);
        e.ghost_rolled_yaw = e.ghost.?.yaw;
    }
    const g = &e.ghost.?;
    const old_x = g.x;
    const old_z = g.z;
    const old_yaw = g.yaw;
    g.x = px;
    g.z = pz;
    g.yaw = e.ghost_rolled_yaw;
    if (kind.affectsTerrain()) e.orient(g);
    if (kind == .wall_torch or kind == .wall_crystals) {
        g.lift = 0;
        snapWall(e, g);
    }
    if (fresh or ground_changed or old_x != g.x or old_z != g.z or old_yaw != g.yaw or e.ghost_needs_check) {
        e.ghost_state = e.checkGhost(g.*);
        e.ghost_needs_check = false;
    }
}

const wall_snap_reach: f32 = 0.65;
const torch_mount_drop: f32 = 1.15;

fn snapWall(e: *Editor, g: *Placement) void {
    var nearest: f32 = wall_snap_reach * wall_snap_reach;
    const x = g.x;
    const z = g.z;
    const ground = e.groundNow();
    const crystals = g.kind == .wall_crystals;
    const plate_rise = (if (crystals) @import("formations.zig").wall_height else arena.Brazier.wall_plate_height - arena.floor_y) * g.scale;
    const clearance = if (crystals) plate_rise + 0.25 * g.scale else torch_mount_drop;
    if (crystals) if (terrain.facingUp(&e.map, ground, x, z)) |yaw| {
        g.yaw = yaw;
        if (terrain.cliffCells(g.*, ground.hx, ground.hz)) |edge| {
            const ex, const ez = edge.pointAt(x, z);
            g.x = ex - 0.02 * edge.dx;
            g.z = ez - 0.02 * edge.dz;
            g.yaw = arena.masonry.Turn.yawFacing(-edge.dx, -edge.dz);
            nearest = calc.distSquaredXZ(v(g.x, 0, g.z), v(x, 0, z));
        }
    };
    e.roster.sync(e) catch {};
    var walls = editor_roster.each(e, .mount);
    while (walls.next()) |wall| {
        const site = arena.siteOf(ground.seat(wall.*));
        const box = site.bounds();
        const plate_y = arena.floor_y + plate_rise + @min(0, wall.shape.top - clearance);
        const center = site.pose(v(wall.x, plate_y, wall.z));
        const axis_x, _, const axis_z = site.lean.axes(box.turn, 1);
        const determinant = axis_x.x * axis_z.z - axis_x.z * axis_z.x;
        const dx = x - center.x;
        const dz = z - center.z;
        const local = rl.Vector2.init((dx * axis_z.z - dz * axis_z.x) / determinant, (dz * axis_x.x - dx * axis_x.z) / determinant);
        const end = @abs(local.x) - box.w > @abs(local.y) - box.d;
        const sx: f32 = if (local.x >= 0) 1 else -1;
        const sz: f32 = if (local.y >= 0) 1 else -1;
        const foot = box.world(if (end) sx * box.w else std.math.clamp(local.x, -box.w, box.w), if (end) std.math.clamp(local.y, -box.d, box.d) else sz * box.d);
        const mount = site.pose(v(foot.x, plate_y, foot.y));
        if (!e.map.floor().contains(mount.x, mount.z)) continue;
        const distance = calc.distSquaredXZ(mount, v(x, 0, z));
        if (distance > nearest) continue;
        const mount_lift = if (site.lean.angle == 0)
            site.lift - ground.rise(mount.x, mount.z) + @min(0, wall.shape.top - clearance)
        else
            mount.y - arena.floor_y - plate_rise - ground.rise(mount.x, mount.z);
        if (@abs(mount_lift) > map_placement.max_lift) continue;
        nearest = distance;
        g.x = mount.x;
        g.z = mount.z;
        const normal = if (end) axis_x.scale(sx) else axis_z.scale(sz);
        g.yaw = arena.masonry.Turn.yawFacing(normal.x, normal.z);
        g.lift = mount_lift;
    }
}

pub fn orient(e: *Editor, g: *Placement) void {
    const yaw = if (g.kind == .ladder or g.kind.cliff())
        terrain.facingUp(&e.map, if (e.groundStale()) null else &e.ground, g.x, g.z)
    else if (g.kind == .ramp)
        terrain.rampYaw(e.groundNow(), g.x, g.z, g.shape.w + terrain.cell)
    else
        null;
    if (yaw) |y| g.yaw = y;
}

pub fn placeGhost(e: *Editor) !?u32 {
    const g = e.ghost orelse return null;
    e.ghost_state = e.checkGhost(g);
    if (e.ghost_state == .ok and !looksFitWith(e, g)) e.ghost_state = .looks;
    if (e.ghost_state != .ok) return null;
    const id = try e.place(g);
    e.ghost = null;
    e.rollGhost(g.x, g.z);
    return id;
}
