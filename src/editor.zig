const std = @import("std");
const scripting = @import("script.zig");
const rl = @import("raylib");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const save_slots = @import("save_slots.zig");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const gen = @import("generation.zig");
const editor_history = @import("editor_history.zig");
const editor_fields = @import("editor_fields.zig");
const editor_favorites = @import("editor_favorites.zig");
const wardrobe = @import("wardrobe.zig");
const play_camera = @import("play_camera.zig");
const pick = @import("pick.zig");
const Bounds = @import("paper.zig").Bounds;
const ui = @import("editor_ui.zig");

const Field = editor_fields.Field;
const listed = editor_fields.listed;
const kindFields = editor_fields.kindFields;
const Record = editor_history.Record;
const Header = editor_history.Header;
const LookChange = editor_history.LookChange;
const CellEdit = editor_history.CellEdit;
const Entry = editor_history.Entry;
const terrain = arena.terrain;
const World = world.World;
const Placement = world.Placement;
const Kind = world.Kind;
const V = rl.Vector3;
const v = V.init;
const gpa = world.gpa;

// Reserved for the draggable start marker.
pub const start_id: u32 = std.math.maxInt(u32);
pub const start_marker = struct {
    pub const pick_radius: f32 = 0.7;
    pub const ring_radius: f32 = 0.55;
    pub const facing_length: f32 = 0.9;
};
const message_prose_capacity = 64;
pub const message_capacity = @sizeOf(world.Store.Path) + message_prose_capacity;

pub const CellCopy = struct {
    offset: [2]i32,
    values: std.EnumArray(terrain.Grid.Layer, i8),

    fn anchorOf(cells: []const terrain.CellId) [2]usize {
        var low = [2]usize{ terrain.side, terrain.side };
        var high = [2]usize{ 0, 0 };
        for (cells) |c| {
            const ij = terrain.coords(c);
            for (0..2) |k| {
                low[k] = @min(low[k], ij[k]);
                high[k] = @max(high[k], ij[k]);
            }
        }
        return .{ (low[0] + high[0]) / 2, (low[1] + high[1]) / 2 };
    }

    fn of(grid: *const terrain.Grid, c: usize, anchor: [2]usize) CellCopy {
        const ij = terrain.coords(c);
        var values = std.EnumArray(terrain.Grid.Layer, i8).initUndefined();
        for (std.enums.values(terrain.Grid.Layer)) |layer| values.set(layer, grid.get(layer, c));
        return .{ .offset = .{ @as(i32, @intCast(ij[0])) - @as(i32, @intCast(anchor[0])), @as(i32, @intCast(ij[1])) - @as(i32, @intCast(anchor[1])) }, .values = values };
    }
};

// Owns `present` even on failure.
fn appearing(present: []Record) !Entry {
    const empty = gpa.alloc(Record, present.len) catch |err| {
        gpa.free(present);
        return err;
    };
    for (present, empty) |r, *o| o.* = .{ .id = r.id, .placement = null };
    return .{ .before = empty, .after = present };
}
pub const ActorOwner = enum { view, game };

pub fn actorOwner(cap: arena.PlacementCap) ?ActorOwner {
    return switch (cap) {
        .gates, .braziers, .spawns, .bridges, .fireflies, .locations => .view,
        .items, .chests, .crystals, .birds, .rats, .schools, .caves => .game,
        .ramps, .ladders, .trees, .ruins, .props => null,
    };
}

pub const Armed = union(enum) {
    none,
    kind: Kind,
    favorite: usize,
    start,
    floor,
    skybox,
    ground,
    eraser,
    water: terrain.WaterKind,
    shallows: terrain.WaterKind,
    cover: terrain.Cover,
    area_border,

    pub fn paints(a: Armed) bool {
        return a.brushes() or a == .water;
    }

    pub fn brushes(a: Armed) bool {
        return a == .ground or a == .cover or a == .shallows or a == .eraser;
    }

    pub fn drawsLocation(a: Armed) bool {
        return a == .kind and a.kind == .location;
    }

    pub fn drivesPanel(a: Armed) bool {
        return a == .floor or a == .skybox or a == .area_border or a.paints() or a.drawsLocation();
    }
};

pub const AreaEdit = union(enum) {
    name_floor,
    add: struct { path: world.area_map.Path, side: world.area_map.Side },
    rename: usize,

    pub fn initialTitle(edit: AreaEdit, map: *const World) world.Name {
        return switch (edit) {
            .name_floor => map.name,
            .add => .{},
            .rename => |index| map.areas.faces.items[index].title,
        };
    }
};

pub const Brush = struct {
    pub const Shape = enum {
        round,
        square,
        diamond,

        pub fn polygonDistance(shape: Shape, dx: f32, dz: f32) ?f32 {
            return switch (shape) {
                .round => null,
                .square => @max(@abs(dx), @abs(dz)),
                .diamond => @abs(dx) + @abs(dz),
            };
        }

        pub fn contains(shape: Shape, dx: f32, dz: f32, radius: f32) bool {
            if (shape.polygonDistance(dx, dz)) |distance| return distance <= radius;
            return dx * dx + dz * dz <= radius * radius;
        }
    };

    shape: Shape = .round,
    border: terrain.Border = .natural,
    level: i8 = 1,
    radius: f32 = 0.75,
};

pub const Orbit = struct {
    target: V = v(0, 0, 0),
    yaw: f32 = play_angles.yaw,
    pitch: f32 = play_angles.pitch,
    dist: f32 = play_dist,

    const play_angles = calc.yawPitch(v(-play_camera.offset.x, -play_camera.offset.y, -play_camera.offset.z));
    const play_dist = @sqrt(play_camera.offset.x * play_camera.offset.x + play_camera.offset.y * play_camera.offset.y + play_camera.offset.z * play_camera.offset.z);
    pub const min_pitch: f32 = -1.45;
    pub const zoom_step: f32 = 0.12;
    // Shallower pitches clip the ground at the bottom of the view.
    pub const max_pitch: f32 = -0.3;
    const min_dist: f32 = 2;
    const max_dist: f32 = 120;
    const look_per_pixel: f32 = 0.008;
    pub const pan_speed: f32 = 1.2;

    pub fn eye(o: Orbit) V {
        return o.target.subtract(calc.heading(o.yaw, o.pitch).scale(o.dist));
    }

    pub fn camera(o: Orbit) rl.Camera3D {
        return .{ .position = o.eye(), .target = o.target, .up = v(0, 1, 0), .fovy = play_camera.height * o.dist / play_dist, .projection = .orthographic };
    }

    pub fn zoom(o: *Orbit, wheel: f32) void {
        o.dist = std.math.clamp(o.dist * (1 - zoom_step * wheel), min_dist, max_dist);
    }

    pub fn look(o: *Orbit, dx: f32, dy: f32) void {
        o.yaw -= dx * look_per_pixel;
        o.pitch = std.math.clamp(o.pitch - dy * look_per_pixel, min_pitch, max_pitch);
    }

    pub fn pan(o: *Orbit, right: f32, forward: f32, dt: f32) void {
        const ahead = calc.heading(o.yaw, 0);
        o.target = o.target.add(ahead.scale(forward).add(calc.leftXZ(ahead).scale(right)).scale(o.dist * pan_speed * dt));
    }
};

pub const Gesture = struct {
    before: []Record,
    header_before: Header,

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

test "resizing the floor refreshes the cliff footprints used by the ghost" {
    var e = Editor{ .map = .{ .floor_w = world.min_floor + 1 } };
    defer e.deinit();
    const edge = world.min_floor / 2;
    const cliff = edge - terrain.cell;
    terrain.paint(&e.map, -edge, cliff, -edge, edge, 1);
    _ = try e.place(.{ .kind = .cliff_vines, .x = edge, .z = 0.25, .yaw = 270 });
    const next = Placement{ .kind = .cliff_vines, .x = edge - terrain.cell / 2, .z = 0.25, .yaw = 270 };
    try testing.expectEqual(jitter.Refusal.ok, e.checkGhost(next));
    e.arm(.{ .kind = .standing_torch });
    e.rollGhost(cliff, 0.25);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);

    e.setFloor(world.min_floor, e.map.floor_d);
    e.rollGhost(cliff, 0.25);
    try testing.expectEqual(jitter.Refusal.overlap, e.ghost_state);
    try testing.expectEqual(jitter.Refusal.overlap, e.checkGhost(next));
}

fn DoorList(comptime T: type) type {
    return std.BoundedArray(T, arena.PlacementCap.limit(.caves));
}

pub const Editor = struct {
    map: World = .{},
    name: world.Name = world.no_name,
    new_name: bool = false,
    saved_doors: DoorList(SavedDoor) = .{},
    store: world.Store = .{ .root = null },
    favorites: editor_favorites.Library = .{},
    dirty: bool = false,
    preview_night: bool = false,
    sky_preview_night: bool = false,
    history: editor_history.History = .{},
    pending_looks: ?LookChange = null,
    selection: std.ArrayListUnmanaged(u32) = .{},
    selected_cells: std.ArrayListUnmanaged(terrain.CellId) = .{},
    selected_cells_hash: u64 = 0,
    clipboard: std.ArrayListUnmanaged(Placement) = .{},
    clipboard_cells: std.ArrayListUnmanaged(CellCopy) = .{},
    clipboard_map: world.Name = world.no_name,
    armed: Armed = .none,
    ghost: ?Placement = null,
    ghost_rolled_yaw: f32 = 0,
    ghost_cursor: [2]f32 = .{ 0, 0 },
    ghost_ground_serial: u64 = 0,
    ghost_state: jitter.Refusal = .ok,
    ghost_needs_check: bool = true,
    prng: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0x5eed),
    orbit: Orbit = .{},
    gesture: ?Gesture = null,
    gesture_serial: u32 = 0,
    // Changed geometry or transforms stay live until the next bake.
    changes: std.AutoArrayHashMapUnmanaged(u32, struct { kind: world.Kind, material_only: bool }) = .{},
    placement_serial: u64 = 0,
    actor_serial: u64 = 0,
    cuts_serial: u64 = 0,
    floor_changed: bool = false,
    message: std.BoundedArray(u8, message_capacity) = .{},
    message_time: f32 = 0,
    brush: Brush = .{},
    ground: terrain.Ground = undefined,
    ground_stale: bool = true,
    stroke: ?editor_history.Stroke = null,
    stroke_buffer: ?*terrain.Grid = null,
    erased: std.ArrayListUnmanaged(Record) = .{},
    map_serial: u32 = 0,
    footing: jitter.Standing = .{},
    footing_of: ?FootingEdit = null,
    ghost_footing: jitter.Standing = .{},
    ghost_footing_of: ?FootingOf = null,

    const FootingOf = struct {
        map: u32,
        placements: u64,
        len: usize,
        next_id: u32,
        floor: world.Floor,

        fn of(e: *const Editor) FootingOf {
            return .{ .map = e.map_serial, .placements = e.placement_serial, .len = e.map.placements.items.len, .next_id = e.map.next_id, .floor = e.map.floor() };
        }
    };

    const SavedDoor = struct { id: u32, name: world.Name };

    const FootingEdit = struct { gesture: u32, map: FootingOf };

    pub fn init(store_root: ?std.fs.Dir) Editor {
        return .{ .store = .{ .root = store_root } };
    }

    pub fn deinit(e: *Editor) void {
        e.map.deinit();
        e.history.deinit();
        e.selection.deinit(gpa);
        e.selected_cells.deinit(gpa);
        e.clipboard.deinit(gpa);
        e.clipboard_cells.deinit(gpa);
        e.favorites.deinit();
        e.changes.deinit(gpa);
        e.footing.deinit(gpa);
        e.ghost_footing.deinit(gpa);
        e.dropPending();
    }

    fn dropPending(e: *Editor) void {
        if (e.gesture) |g| gpa.free(g.before);
        e.gesture = null;
        e.stroke = null;
        if (e.stroke_buffer) |buffer| gpa.destroy(buffer);
        e.stroke_buffer = null;
        e.erased.deinit(gpa);
        e.erased = .{};
    }

    pub fn riseAt(e: *const Editor, x: f32, z: f32) f32 {
        return if (e.ground_stale) 0 else e.ground.rise(x, z);
    }

    pub fn topAt(e: *const Editor, x: f32, z: f32) f32 {
        return if (e.ground_stale) 0 else e.ground.top(x, z);
    }

    pub fn seated(e: *const Editor, p: Placement) Placement {
        return if (e.ground_stale) p else e.ground.seat(p);
    }

    pub fn lead(e: *const Editor) ?u32 {
        return if (e.selection.items.len > 0) e.selection.items[0] else null;
    }

    pub fn firstPlacement(e: *const Editor) ?Placement {
        const id = e.lead() orelse return null;
        return if (id == start_id) null else e.map.at(id);
    }

    pub fn leadKind(e: *const Editor) ?world.Kind {
        return (e.firstPlacement() orelse return null).kind;
    }

    pub fn editable(e: *const Editor, id: u32) []const Field {
        if (id == start_id) return &editor_fields.start_fields;
        return kindFields((e.map.at(id) orelse return &.{}).kind);
    }

    fn fishHeight(e: *const Editor, p: Placement) ?f32 {
        if (p.kind != .fish or e.ground_stale) return null;
        return @import("fish.zig").schoolHeight(&e.ground, p.x, p.z);
    }

    pub fn groundPoint(e: *const Editor, p: Placement) V {
        return v(p.x, e.fishHeight(p) orelse arena.floor_y + e.seated(p).lift, p.z);
    }

    pub fn bound(e: *const Editor, p: Placement) Bounds {
        if (p.kind.bridge() or !e.ground_stale) if (pick.sitedBound(p, e.builtGround())) |sited| return sited;
        var result = pick.placementBound(e.seated(p));
        result.center.y = e.fishHeight(p) orelse result.center.y;
        result.center.y += arena.DropBoulder.editorLift(&p);
        return result;
    }

    pub fn groundNow(e: *Editor) *const terrain.Ground {
        if (e.ground_stale) {
            e.ground.buildEditorSurface(&e.map);
            e.ground_stale = false;
        }
        return &e.ground;
    }

    pub fn prospectiveCliff(e: *Editor, p: Placement) ?@import("cave.zig").Site {
        _ = e.groundNow();
        const corners = e.ground.protectCliff(p);
        defer corners.restore(&e.ground);
        return @import("cave.zig").site(p, &e.ground);
    }

    pub fn builtGround(e: *const Editor) *const terrain.Ground {
        std.debug.assert(!e.ground_stale);
        return &e.ground;
    }

    pub fn bridgeLayout(e: *const Editor, p: Placement) arena.bridge.Span {
        return arena.bridge.Span.layout(p, e.builtGround(), .{});
    }

    pub fn say(e: *Editor, comptime fmt: []const u8, args: anytype) void {
        e.message = .{};
        const len = (std.fmt.bufPrint(&e.message.buffer, fmt, args) catch e.message.buffer[0..calc.wholeCharsLen(&e.message.buffer)]).len;
        e.message.len = @intCast(len);
        e.message_time = message_seconds;
    }

    pub fn fadeMessage(e: *Editor, dt: f32) void {
        e.message_time = @max(0, e.message_time - dt);
    }

    pub fn messageOpacity(e: *const Editor) f32 {
        return calc.window(message_seconds - e.message_time, 0, message_fade, message_seconds - message_fade, message_seconds);
    }

    pub fn refuse(e: *Editor, refusal: jitter.Refusal, kind: world.Kind) void {
        switch (refusal) {
            .ok => {},
            .overlap => e.say("Refused: it would sit inside another object", .{}),
            .full => e.say("Refused: the map holds no more {s}", .{kindLabel(kind)}),
            .dry => e.say("Refused: {s} need water", .{kindLabel(kind)}),
            .cliff => e.say("Place {s} at the foot of a clear cliff face", .{kindLabel(kind)}),
            .looks => e.say("Refused: the map holds {d} distinct object looks already", .{wardrobe.max_cuts}),
        }
    }

    pub fn check(e: *Editor, p: Placement, ignore: []const u32) jitter.Refusal {
        return e.wetOr(p, jitter.check(&e.map, p, ignore));
    }

    fn checkAmong(e: *Editor, standing: *const jitter.Standing, p: Placement) jitter.Refusal {
        return e.wetOr(p, standing.check(p));
    }

    pub fn checkGhost(e: *Editor, p: Placement) jitter.Refusal {
        const of = FootingOf.of(e);
        if (e.ghost_footing_of == null or !std.meta.eql(e.ghost_footing_of.?, of)) {
            e.ghost_footing_of = null;
            e.ghost_footing.refill(gpa, &e.map, &.{}) catch return e.check(p, &.{});
            e.ghost_footing_of = of;
        }
        return e.checkAmong(&e.ghost_footing, p);
    }

    const Footing = struct {
        e: *Editor,
        ready: bool = false,
        gesture: ?u32 = null,

        fn check(f: *Footing, p: Placement) jitter.Refusal {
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
            return f.e.checkAmong(&f.e.footing, p);
        }

        fn finish(f: Footing) void {
            if (f.gesture) |serial| f.e.footing_of = .{ .gesture = serial, .map = FootingOf.of(f.e) };
        }
    };

    fn wetOr(e: *Editor, p: Placement, refusal: jitter.Refusal) jitter.Refusal {
        if (refusal != .ok) return refusal;
        if (p.kind.aquatic() and !e.groundNow().swimmable(p.x, p.z)) return .dry;
        if (p.kind.cliff() and e.prospectiveCliff(p) == null) return .cliff;
        return refusal;
    }

    pub fn header(e: *const Editor) Header {
        return .{ .floor_w = e.map.floor_w, .floor_d = e.map.floor_d, .start = e.map.start, .skybox = e.map.skybox };
    }

    fn setHeader(e: *Editor, h: Header) !void {
        if (h.floor_w != e.map.floor_w or h.floor_d != e.map.floor_d) {
            try e.map.areas.rebuild(world.Floor.of(h.floor_w, h.floor_d));
        }
        e.applyHeader(h);
    }

    fn applyHeader(e: *Editor, h: Header) void {
        if (h.floor_w != e.map.floor_w or h.floor_d != e.map.floor_d) {
            e.ground_stale = true;
            e.floor_changed = true;
            e.ghost_needs_check = true;
        }
        e.map.floor_w = h.floor_w;
        e.map.floor_d = h.floor_d;
        e.map.start = h.start;
        e.map.skybox = h.skybox;
    }

    fn touch(e: *Editor, id: u32, kind: world.Kind) void {
        e.cuts_serial +%= 1;
        e.touchGeometry(id, kind);
    }

    fn sameCliffCorners(before: *const Placement, after: *const Placement) bool {
        return before.kind.cliff() and after.kind.cliff() and before.x == after.x and before.z == after.z;
    }

    fn touchReplacement(e: *Editor, before: *const Placement, after: *const Placement) void {
        const stale = e.ground_stale;
        if (before.kind != after.kind or !std.meta.eql(before.tailoring, after.tailoring)) {
            e.cuts_serial +%= 1;
            const material_only = before.sameExceptTailoring(after);
            e.recordChange(after.id, after.kind, material_only);
            if (material_only and after.kind == .ladder and !stale) {
                e.ground.recolorLadder(after);
                e.ground_stale = false;
            }
        } else e.touchGeometry(after.id, after.kind);
        if (sameCliffCorners(before, after)) e.ground_stale = stale;
    }

    pub fn touchGeometry(e: *Editor, id: u32, kind: world.Kind) void {
        e.recordChange(id, kind, false);
    }

    fn recordChange(e: *Editor, id: u32, kind: world.Kind, material_only: bool) void {
        e.placement_serial +%= 1;
        if (arena.PlacementCap.of(kind)) |cap| {
            if (actorOwner(cap) != null) e.actor_serial +%= 1;
        }
        if (e.changes.getOrPut(gpa, id)) |entry| {
            const only_color = material_only and (!entry.found_existing or entry.value_ptr.material_only);
            entry.value_ptr.* = .{ .kind = kind, .material_only = only_color };
        } else |_| e.map_serial +%= 1;
        e.ghost_needs_check = true;
        if (kind.affectsTerrain()) e.ground_stale = true;
    }

    pub fn sceneRevision(e: *const Editor) editor_history.SceneRevision {
        return .{ .geometry = .{ .placements = e.placement_serial, .ground = e.ground.serial }, .actors = e.actor_serial, .start = e.map.start };
    }

    pub fn selected(e: *const Editor, id: u32) bool {
        return std.mem.indexOfScalar(u32, e.selection.items, id) != null;
    }

    pub fn select(e: *Editor, id: u32, add: bool) void {
        if (!add) e.deselect();
        if (std.mem.indexOfScalar(u32, e.selection.items, id)) |i| {
            if (add) _ = e.selection.orderedRemove(i);
            return;
        }
        e.appendToSelection(id) catch {};
    }

    pub fn appendToSelection(e: *Editor, id: u32) !void {
        try e.selection.append(gpa, id);
    }

    pub fn hasSelection(e: *const Editor) bool {
        return e.selection.items.len != 0 or e.selected_cells.items.len != 0;
    }

    pub fn deselect(e: *Editor) void {
        e.selection.clearRetainingCapacity();
        e.clearCells();
    }

    fn clearCells(e: *Editor) void {
        e.selected_cells.clearRetainingCapacity();
        e.selected_cells_hash = 0;
    }

    fn trackCells(e: *Editor) void {
        const cells = e.selected_cells.items;
        e.selected_cells_hash = if (cells.len == 0) 0 else std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(cells));
    }

    pub fn selectOrderedCells(e: *Editor, cells: *std.ArrayListUnmanaged(terrain.CellId)) !void {
        if (cells.items.len == 0) return;
        if (e.selected_cells.items.len != 0) return e.selectCells(cells.items);
        std.mem.swap(std.ArrayListUnmanaged(terrain.CellId), cells, &e.selected_cells);
        e.trackCells();
    }

    pub fn cellSelected(e: *const Editor, c: usize) bool {
        return std.sort.binarySearch(terrain.CellId, e.selected_cells.items, @as(terrain.CellId, @intCast(c)), orderCells) != null;
    }

    fn orderCells(key: terrain.CellId, item: terrain.CellId) std.math.Order {
        return std.math.order(key, item);
    }

    pub fn selectCells(e: *Editor, cells: []const terrain.CellId) !void {
        try e.selected_cells.appendSlice(gpa, cells);
        const all = e.selected_cells.items;
        std.mem.sort(terrain.CellId, all, {}, std.sort.asc(terrain.CellId));
        var kept: usize = 0;
        for (all, 0..) |c, i| {
            if (i != 0 and c == all[kept - 1]) continue;
            all[kept] = c;
            kept += 1;
        }
        e.selected_cells.shrinkRetainingCapacity(kept);
        e.trackCells();
    }

    fn selectsObjects(e: *const Editor) bool {
        for (e.selection.items) |id| if (id == start_id or e.map.at(id) != null) return true;
        return false;
    }

    pub fn arm(e: *Editor, armed: Armed) void {
        e.armed = armed;
        e.ghost = null;
        if (armed.drivesPanel()) e.deselect();
    }

    pub fn addFavorite(e: *Editor, id: u32, name: []const u8) !void {
        try e.favorites.add(name, e.map.at(id) orelse return);
        e.say("Added {s} to Favorites", .{e.favorites.items()[e.favorites.items().len - 1].name.constSlice()});
    }

    pub fn removeFavorite(e: *Editor, index: usize) !void {
        const name = e.favorites.items()[index].name;
        try e.favorites.remove(index);
        if (e.armed == .favorite) {
            if (e.armed.favorite == index) e.arm(.none) else if (e.armed.favorite > index) e.armed.favorite -= 1;
        }
        e.say("Removed {s} from Favorites", .{name.constSlice()});
    }

    fn snapshot(e: *const Editor, of: anytype) ![]Record {
        const records = try gpa.alloc(Record, of.len);
        for (of, records) |item, *r| r.* = e.record(if (@TypeOf(item) == Record) item.id else item);
        return records;
    }

    fn editedRecords(e: *Editor, ids: []const u32) !Entry {
        const before = try e.snapshot(ids);
        errdefer gpa.free(before);
        return .{ .before = before, .after = try gpa.dupe(Record, before) };
    }

    fn record(e: *const Editor, id: u32) Record {
        return .{ .id = id, .placement = e.map.at(id) };
    }

    fn placementOrder(_: void, a: Placement, b: Placement) bool {
        return a.id < b.id;
    }

    fn replacePresent(e: *Editor, records: []const Record) void {
        for (records) |r| {
            const p = r.placement orelse continue;
            const slot = e.map.get(r.id) orelse continue;
            if (std.meta.eql(slot.*, p)) continue;
            e.touchReplacement(slot, &p);
            slot.* = p;
        }
    }

    fn pruneSelection(e: *Editor) void {
        var kept: usize = 0;
        for (e.selection.items) |id| {
            if (id != start_id and e.map.indexOf(id) == null) continue;
            e.selection.items[kept] = id;
            kept += 1;
        }
        e.selection.shrinkRetainingCapacity(kept);
    }

    // Sorted IDs allow single-pass removal and reinsertion.
    fn applyRecords(e: *Editor, records: []const Record, prune_selection: bool) !void {
        var gone = std.AutoHashMapUnmanaged(u32, void){};
        defer gone.deinit(gpa);
        var first_removed = e.map.placements.items.len;
        var returning = std.ArrayListUnmanaged(Placement){};
        defer returning.deinit(gpa);
        for (records) |r| {
            if (r.id == start_id) continue;
            const index = e.map.indexOf(r.id);
            if (r.placement) |p| {
                if (index == null) try returning.append(gpa, p);
            } else if (index) |i| {
                try gone.put(gpa, r.id, {});
                first_removed = @min(first_removed, i);
            }
        }
        const list = &e.map.placements;
        try list.ensureTotalCapacity(gpa, list.items.len - gone.count() + returning.items.len);
        e.replacePresent(records);
        if (gone.count() > 0) {
            const items = e.map.placements.items;
            var kept = first_removed;
            for (items[first_removed..]) |p| {
                if (gone.contains(p.id)) {
                    e.touch(p.id, p.kind);
                    continue;
                }
                items[kept] = p;
                kept += 1;
            }
            e.map.placements.shrinkRetainingCapacity(kept);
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

    fn commit(e: *Editor, entry: Entry) !void {
        var full = entry;
        errdefer full.deinit();
        try e.reserveEdit();
        try e.commitReserved(&full);
    }

    fn commitReserved(e: *Editor, entry: *Entry) !void {
        if (entry.touchesGeometry()) entry.terrain = try e.drainStranded(entry.terrain);
        e.recordEdit(entry.*);
    }

    fn reserveEdit(e: *Editor) !void {
        try e.bankLooks();
        try e.history.reserve();
    }

    fn recordEdit(e: *Editor, entry: Entry) void {
        e.history.pushAssumeCapacity(entry);
        if (entry.touchesMap()) e.dirty = true;
    }

    // Drain broken basins in the same undo step as the edit.
    fn drainStranded(e: *Editor, edits: ?[]CellEdit) !?[]CellEdit {
        const g = e.groundNow();
        if (!g.stranded_water) return edits;
        const out = try strandedEdits(&e.map, g, edits);
        const kept = if (edits) |t| t.len else 0;
        for (out[kept..]) |edit| e.map.terrain.water[edit.index] = edit.after;
        e.ground_stale = true;
        if (edits) |t| gpa.free(t);
        return out;
    }

    fn strandedEdits(map: *const World, g: *const terrain.Ground, edits: ?[]const CellEdit) ![]CellEdit {
        var list = std.ArrayListUnmanaged(CellEdit){};
        defer list.deinit(gpa);
        if (edits) |t| try list.appendSlice(gpa, t);
        var stored = g.water_window.?.cells();
        while (stored.next()) |c| {
            const water = map.terrain.water[c];
            if (water == terrain.dry or terrain.WaterKind.isShallow(water) or g.cells[c].wet) continue;
            try list.append(gpa, .{ .index = @intCast(c), .layer = .water, .before = water, .after = terrain.dry });
        }
        return list.toOwnedSlice(gpa);
    }

    pub fn undo(e: *Editor) !?LookChange {
        return e.step(false);
    }

    pub fn replaceScript(e: *Editor, next: *scripting.Script) !void {
        if (next.sameRecords(&e.map.script)) return;
        try next.validate();
        try e.reserveEdit();
        e.recordEdit(.{ .script = e.map.script });
        next.mergeIdHistory(&e.map.script);
        e.map.script = next.*;
        next.* = .{};
    }

    fn startingAreaName(e: *const Editor, new_title: []const u8) world.Name {
        const name = e.map.name.constSlice();
        if (world.validTitle(name) and !world.sameLabel(name, new_title) and e.map.namedLocation(name) == null) return e.map.name;
        if (!world.sameLabel(new_title, untitled_area) and e.map.namedLocation(untitled_area) == null) return world.boundedName(untitled_area);
        var number: usize = 2;
        while (true) : (number += 1) {
            var buf: [world.name_capacity]u8 = undefined;
            const candidate = std.fmt.bufPrint(&buf, "{s} {d}", .{ untitled_area, number }) catch unreachable;
            if (!world.sameLabel(new_title, candidate) and e.map.namedLocation(candidate) == null) return world.boundedName(candidate);
        }
    }

    pub fn editArea(e: *Editor, edit: AreaEdit, title: world.Name) !void {
        const name = title.constSlice();
        const areas = &e.map.areas;
        if (!world.validTitle(name)) return error.InvalidAreaTitle;
        if (e.map.namedLocation(name) != null) return error.DuplicateLocationName;
        if (areas.named(name)) |other| {
            if (edit != .rename or edit.rename != other) return error.DuplicateLocationName;
        }
        var next = try areas.clone();
        errdefer next.deinit();
        var script_before: ?scripting.Script = null;
        errdefer if (script_before) |*before| before.deinit();
        var old_title: world.Name = .{};
        switch (edit) {
            .name_floor => {
                if (next.base.len != 0) return error.InvalidAreaTitle;
                next.base = title;
                try next.rebuild(e.map.floor());
            },
            .add => |add| {
                if (next.base.len == 0) next.base = e.startingAreaName(name);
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
        e.commitAreas(next, script_before);
        if (script_before != null) e.renameScriptLocation(old_title.constSlice(), scripting.LocationName.fromSlice(name) catch unreachable);
    }

    fn commitAreas(e: *Editor, next: world.area_map.Set, script_before: ?scripting.Script) void {
        e.recordEdit(.{ .areas = e.map.areas, .script = script_before });
        e.map.areas = next;
    }

    pub fn reshapeAreas(e: *Editor, next: world.area_map.Set) !void {
        try e.reserveEdit();
        e.commitAreas(next, null);
    }

    pub fn redo(e: *Editor) !?LookChange {
        return e.step(true);
    }

    pub fn stepHistory(e: *Editor, undo_pressed: bool, redo_pressed: bool) !?wardrobe.Looks {
        if (undo_pressed and !redo_pressed) if (try e.undo()) |l| return l.after;
        if (redo_pressed) if (try e.redo()) |l| return l.after;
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
        try e.applyRecords(if (forward) entry.after else entry.before, true);
        e.history.cursor = if (forward) index + 1 else index;
        if (if (forward) entry.header_after else entry.header_before) |h| try e.setHeader(h);
        if (entry.title) |title| e.map.name = if (forward) title.after else title.before;
        if (entry.terrain) |t| e.setTerrain(t, forward);
        if (entry.script) |*saved| {
            std.mem.swap(scripting.Script, saved, &e.map.script);
            e.map.script.mergeIdHistory(saved);
        }
        if (entry.areas) |*saved| std.mem.swap(world.area_map.Set, saved, &e.map.areas);
        if (entry.touchesMap()) {
            e.history.map_revision = if (forward) entry.after_revision else entry.before_revision;
            e.dirty = e.history.saved_revision != e.history.map_revision;
        }
        const looks = entry.looks orelse return null;
        return if (forward) looks else .{ .before = looks.after, .after = looks.before };
    }

    // Undo in reverse to restore cells edited twice.
    fn setTerrain(e: *Editor, edits: []const CellEdit, after: bool) void {
        for (0..edits.len) |n| {
            const edit = edits[if (after) n else edits.len - 1 - n];
            e.setCell(edit.layer, edit.index, if (after) edit.after else edit.before);
        }
    }

    fn setCell(e: *Editor, layer: terrain.Grid.Layer, c: usize, value: i8) void {
        if (e.stroke) |*s| s.remember(&e.map.terrain, layer, terrain.coords(c)[1]);
        e.map.terrain.set(layer, c, value);
        if (layer != .cover and layer != .border) {
            e.ground_stale = true;
        } else if (!e.ground_stale) e.ground.setCover(c, e.map.terrain.cover[c], e.map.terrain.border[c]);
    }

    pub fn beginStroke(e: *Editor) !void {
        try e.beginStrokeAs(e.armed == .eraser);
    }

    fn beginStrokeAs(e: *Editor, erasing: bool) !void {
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

    fn paintPoint(e: *Editor, x: f32, z: f32, erase: bool) void {
        switch (e.armed) {
            .eraser => return,
            .cover => |cover| e.paintLayer(.cover, @intFromEnum(if (erase) terrain.Cover.base else cover), x, z, erase),
            .shallows => |kind| e.paintLayer(.water, if (erase) terrain.dry else kind.storeShallow(), x, z, erase),
            .none, .kind, .favorite, .start, .floor, .skybox, .ground, .water, .area_border => e.paintHeight(x, z, erase),
        }
    }

    fn erasable(p: *const Placement) bool {
        return switch (p.kind.group()) {
            .trunk, .tuft, .decor => true,
            .prop => p.kind != .shipwreck and !p.isLooseBoulder(),
            .cliff => p.kind == .cliff_vines,
            else => false,
        };
    }

    fn eraseStamps(e: *Editor, points: []const V) void {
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

    fn paintHeight(e: *Editor, x: f32, z: f32, erase: bool) void {
        e.paintLayer(.levels, if (erase) 0 else e.brush.level, x, z, erase);
    }

    fn paintLayer(e: *Editor, layer: terrain.Grid.Layer, value: i8, x: f32, z: f32, erase: bool) void {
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

    fn cancelStroke(e: *Editor) void {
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
            if (e.erased.items.len != 0) {
                entry = try appearing(try gpa.dupe(Record, e.erased.items));
                std.mem.swap([]Record, &entry.before, &entry.after);
            }
            if (edits.items.len != 0) entry.terrain = try edits.toOwnedSlice(gpa);
            if (stroke.erasing) e.recordEdit(entry) else try e.commitReserved(&entry);
            e.erased.clearRetainingCapacity();
        }
        e.stroke = null;
    }

    pub fn changeLooks(e: *Editor, before: wardrobe.Looks, after: wardrobe.Looks) void {
        const first = if (e.pending_looks) |change| change.before else before;
        e.pending_looks = if (std.meta.eql(first, after)) null else .{ .before = first, .after = after };
    }

    pub fn bankLooks(e: *Editor) !void {
        const change = e.pending_looks orelse return;
        try e.history.push(.{ .looks = change });
        e.pending_looks = null;
    }

    pub fn place(e: *Editor, p: Placement) !u32 {
        var appending = Appending.begin(e);
        defer appending.end(e);
        const id = try e.appendPlacement(p);
        try appending.commit(e);
        return id;
    }

    fn appendPlacement(e: *Editor, p: Placement) !u32 {
        const id = try e.map.add(p);
        if (p.kind.affectsTerrain()) e.ground_stale = true;
        return id;
    }

    const Appending = struct {
        first: usize,
        next_id: u32,
        committed: bool = false,

        fn begin(e: *const Editor) Appending {
            return .{ .first = e.map.placements.items.len, .next_id = e.map.next_id };
        }

        fn commit(a: *Appending, e: *Editor) !void {
            return a.commitWith(e, &.{});
        }

        fn commitWith(a: *Appending, e: *Editor, cells: []const CellEdit) !void {
            const added = e.map.placements.items[a.first..];
            if (added.len == 0 and cells.len == 0) return;
            try e.reserveEdit();
            const records = try gpa.alloc(Record, added.len);
            for (records, added) |*saved, p| saved.* = .{ .id = p.id, .placement = p };
            var edit = try appearing(records);
            errdefer edit.deinit();
            if (cells.len != 0) edit.terrain = try gpa.dupe(CellEdit, cells);
            try e.commitReserved(&edit);
            const ground_stale = e.ground_stale;
            for (added) |p| e.touch(p.id, p.kind);
            e.ground_stale = ground_stale;
            a.committed = true;
        }

        fn end(a: Appending, e: *Editor) void {
            if (a.committed) return;
            for (e.map.placements.items[a.first..]) |p| {
                if (p.kind.affectsTerrain()) e.ground_stale = true;
            }
            e.map.placements.shrinkRetainingCapacity(a.first);
            e.map.next_id = a.next_id;
        }
    };

    fn selectAppended(e: *Editor, first: usize) void {
        e.deselect();
        for (e.map.placements.items[first..]) |p| e.selection.appendAssumeCapacity(p.id);
    }

    pub fn deleteSelection(e: *Editor) !void {
        var ids = std.ArrayListUnmanaged(u32){};
        defer ids.deinit(gpa);
        var locations = std.ArrayListUnmanaged(world.Name){};
        defer locations.deinit(gpa);
        var doors = std.ArrayListUnmanaged(world.Name){};
        defer doors.deinit(gpa);
        for (e.selection.items) |id| {
            const p = e.map.at(id) orelse continue;
            try ids.append(gpa, id);
            if (p.kind == .location and p.location_name.len != 0) try locations.append(gpa, p.location_name);
            if (p.door_name.len != 0) try doors.append(gpa, p.door_name);
        }
        const deleting = ids.items.len;
        if (deleting == 0) return;
        for (e.map.placements.items) |*p| {
            const linked = if (p.kind == .fog_door) link: {
                const boss = e.map.bossPlacement(p.boss) orelse continue;
                break :link e.selected(boss.id);
            } else if (p.isDropBoulder()) link: {
                for (locations.items) |*name| {
                    if (world.sameLabel(p.location_name.constSlice(), name.constSlice())) break :link true;
                }
                break :link false;
            } else link: {
                if (!p.kind.has(.target_door)) continue;
                for (doors.items) |*name| if (e.targetsLocalDoor(p, name.constSlice())) break :link true;
                break :link false;
            };
            if (linked and !e.selected(p.id)) try ids.append(gpa, p.id);
        }
        var removal = try e.editedRecords(ids.items);
        errdefer removal.deinit();
        for (removal.after[0..deleting]) |*change| change.placement = null;
        for (removal.after[deleting..]) |*change| {
            const p = &change.placement.?;
            if (p.kind == .fog_door) p.boss = 0 else if (p.isDropBoulder()) p.location_name = world.no_name else retargetDoor(p, world.no_name);
        }
        for (locations.items) |name| {
            removal.script = try e.scriptBeforeLocationEdit(name.constSlice());
            if (removal.script != null) break;
        }
        try e.reserveEdit();
        try e.applyRecords(removal.after, false);
        errdefer e.restoreDeleted(removal.before, deleting);
        try e.commitReserved(&removal);
        e.pruneSelection();
        if (removal.script != null) {
            for (locations.items) |name| e.renameScriptLocation(name.constSlice(), .{});
        }
    }

    fn restoreDeleted(e: *Editor, before: []const Record, deleting: usize) void {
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
            p.id = world.unplaced_id;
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

    fn clearCopiedNames(e: *const Editor, p: *Placement) void {
        if (e.map.namedDoor(p.door_name.constSlice()) != null) p.door_name = world.no_name;
        if (p.kind == .location and e.map.hasLocation(p.location_name.constSlice())) p.location_name = world.no_name;
    }

    fn unusedBossKey(e: *const Editor) u32 {
        var key = e.map.next_id;
        while (e.map.bossPlacement(key) != null) key += 1;
        return key;
    }

    fn relinkCopies(e: *Editor, first: usize, local: bool) void {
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
        var standing = if (e.clipboard.items.len == 0) jitter.Standing{} else try jitter.Standing.init(gpa, &e.map, &.{}, e.clipboard.items.len);
        defer standing.deinit(gpa);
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
            const refusal = standing.check(p);
            if (refusal != .ok) return e.refuse(refusal, p.kind);
            _ = try e.appendPlacement(p);
            standing.census.add(p.kind);
        }
        for (e.map.placements.items[appending.first..]) |*pasted| {
            if (e.danglingLocalLink(pasted)) retargetDoor(pasted, world.no_name);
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
            for (world.fieldsOf(p.kind)) |f| switch (f) {
                .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight, .weather, .night_weather, .path => {},
                .w, .d, .top => world.floatOf(p, f).?.* *= scale,
                .lean, .lean_dir, .lift, .seed, .missing, .mirror, .item, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .fell_from_far, .ricketiness, .brittle, .round, .raised, .spawn_time, .ai, .boss => {},
            };
            if (!world.accepted(p.*)) {
                try e.cancelGesture();
                return e.say("Group scale exceeds an object's size limits", .{});
            }
            world.clampFields(p);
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
        var census = jitter.Census.of(&e.map);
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
            const stale = e.ground_stale;
            _ = try e.appendPlacement(placement);
            if (sameCliffCorners(&original, &placement)) e.ground_stale = stale;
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

    const FootingCheck = enum { required, unchanged };

    fn changeSelected(e: *Editor, comptime footing_check: FootingCheck, context: anytype, comptime change: fn (@TypeOf(context), *Placement) bool) !void {
        try e.beginGesture();
        _ = e.touchSelected(footing_check, context, change);
        try e.endGesture();
    }

    fn keepsFooting(e: *Editor, footing: *Footing, p: *Placement, old: Placement) bool {
        const floor = e.map.floor();
        if (p.kind == old.kind and p.x == old.x and p.z == old.z and jitter.footprint(p.*, floor).eql(&jitter.footprint(old, floor))) return true;
        const refusal = footing.check(p.*);
        if (refusal == .ok or footing.check(old) != .ok) return true;
        p.* = old;
        e.refuse(refusal, p.kind);
        return false;
    }

    fn touchSelected(e: *Editor, comptime footing_check: FootingCheck, context: anytype, comptime change: fn (@TypeOf(context), *Placement) bool) bool {
        var changed = false;
        var footing = Footing{ .e = e };
        defer if (footing_check == .required) footing.finish();
        for (e.selection.items) |id| if (e.map.get(id)) |p| {
            const old = p.*;
            if (change(context, p) and (footing_check == .unchanged or e.keepsFooting(&footing, p, old))) {
                e.touchReplacement(&old, p);
                changed = true;
            }
        };
        return changed;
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
        try e.editRecords(ids.constSlice(), key, Link.change);
    }

    pub fn editCrystalName(e: *Editor, id: u32, text: []const u8) !void {
        const old = e.map.at(id) orelse return;
        if (!e.selected(id) or old.kind != .crystal) return;
        const name = world.titleName(text);
        if (std.mem.eql(u8, old.crystal_name.constSlice(), name.constSlice())) return;
        const Rename = struct {
            fn change(crystal_name: world.Name, entry: *Entry) !void {
                entry.after[0].placement.?.crystal_name = crystal_name;
            }
        };
        try e.editRecords(&.{id}, name, Rename.change);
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
                if (name.len != 0 and !world.validDestination(name)) return error.InvalidDoorName;
                if (e.map.namedDoor(name)) |other| if (other != id) return error.DuplicateDoorName;
                next.door_name = world.boundedName(name);
            },
            .link => |link| {
                if (link.map.len != 0 and !world.validDestination(link.map)) return error.InvalidMapName;
                if (link.door.len != 0 and !world.validDestination(link.door)) return error.InvalidDoorName;
                next.destination = world.boundedName(link.map);
                next.target_door = world.boundedName(link.door);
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
        try e.editRecords(affected.items, next, Relink.change);
    }

    fn targetsLocalDoor(e: *const Editor, p: *const Placement, name: []const u8) bool {
        return p.kind.has(.target_door) and e.localDestination(p.destination.constSlice()) and
            world.sameLabel(p.target_door.constSlice(), name);
    }

    fn danglingLocalLink(e: *const Editor, p: *const Placement) bool {
        return p.kind.has(.target_door) and p.target_door.len != 0 and
            e.localDestination(p.destination.constSlice()) and e.map.namedDoor(p.target_door.constSlice()) == null;
    }

    fn retargetDoor(p: *Placement, target: world.Name) void {
        p.target_door = target;
        if (target.len == 0) p.destination = world.no_name;
    }

    fn linksLocation(e: *const Editor, name: []const u8) bool {
        for (e.map.script.triggers.items) |*rule| if (rule.linkedTo(name)) return true;
        return false;
    }

    fn scriptBeforeLocationEdit(e: *const Editor, old_name: []const u8) !?scripting.Script {
        return if (e.linksLocation(old_name)) try e.map.script.clone() else null;
    }

    fn renameScriptLocation(e: *Editor, old_name: []const u8, name: scripting.LocationName) void {
        for (e.map.script.triggers.items) |*rule| rule.renameLocation(old_name, name);
    }

    pub fn localDestination(e: *const Editor, name: []const u8) bool {
        return name.len == 0 or map_files.sameName(name, e.name.constSlice());
    }

    pub fn editLocationName(e: *Editor, id: u32, name: []const u8) !void {
        const old = e.map.at(id) orelse return;
        if (!e.selected(id) or !old.kind.has(.location_name)) return;
        if (name.len != 0 and !world.validDestination(name)) return error.InvalidLocationName;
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
                    if (p.isDropBoulder() and world.sameLabel(p.location_name.constSlice(), old.location_name.constSlice())) {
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
        const relink = old.kind == .location and e.linksLocation(old.location_name.constSlice());
        const Rename = struct {
            e: *const Editor,
            relink: bool,
            named: world.Name,

            fn change(c: @This(), entry: *Entry) !void {
                if (c.relink) entry.script = try c.e.map.script.clone();
                for (entry.after) |*after| after.placement.?.location_name = c.named;
            }
        };
        try e.editRecords(affected.items, Rename{ .e = e, .relink = relink, .named = world.boundedName(name) }, Rename.change);
        if (relink) {
            const location_name = scripting.LocationName.fromSlice(name) catch unreachable;
            e.renameScriptLocation(old.location_name.constSlice(), location_name);
        }
    }

    pub fn beginGesture(e: *Editor) !void {
        try e.endGesture();
        e.gesture = .{ .before = try e.snapshot(e.selection.items), .header_before = e.header() };
        e.gesture_serial +%= 1;
    }

    pub fn reshapeLocation(e: *Editor, path: *const world.area_map.Path) bool {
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

    pub fn dragSelection(e: *Editor, dx: f32, dz: f32, context: anytype, comptime moved: fn (@TypeOf(context), *const Editor, usize, *const Placement) void) void {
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
            const index = e.map.indexOf(saved.id) orelse continue;
            const p = &e.map.placements.items[index];
            const x = original.x + shift_x;
            const z = original.z + shift_z;
            if (p.x == x and p.z == z) continue;
            p.x = x;
            p.z = z;
            if (original.kind.cliff()) {
                p.yaw = original.yaw;
                cliff_moved = true;
            }
            e.touchGeometry(saved.id, p.kind);
            moved(context, e, index, p);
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
        var group = if (gesture.before.len > 1) try jitter.Standing.init(gpa, &e.map, e.selection.items, gesture.before.len) else null;
        defer if (group) |*standing| standing.deinit(gpa);
        for (gesture.before) |old| {
            const p = e.map.at(old.id) orelse continue;
            const refusal = if (group) |*standing| e.checkAmong(standing, p) else e.check(p, e.selection.items);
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
        const after = try e.snapshot(before);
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
        try e.applyRecords(g.before, true);
        e.gesture = null;
        defer gpa.free(g.before);
        try e.setHeader(g.header_before);
    }

    pub fn menu(e: *Editor, screen: rl.Vector2, picked: ?u32, ground: ?V) ?Menu {
        const live = if (picked) |id| id == start_id or e.map.at(id) != null else false;
        if (live) {
            const id = picked.?;
            if (!e.selected(id)) e.select(id, false);
            var m = Menu{ .screen = screen, .at = ground };
            if (e.selected_cells.items.len != 0) m.actions.appendAssumeCapacity(.objects_only);
            if (id != start_id) {
                m.actions.appendSliceAssumeCapacity(&.{ .delete, .duplicate, .reroll });
                if (e.map.at(id)) |p| {
                    m.placement_id = id;
                    m.actions.appendSliceAssumeCapacity(extras(&p));
                    DetailRows.of(p.kind).appendLinks(&m);
                    if (p.kind.has(.location_name)) m.actions.appendAssumeCapacity(if (p.kind == .location) .name_location else .drop_on_location);
                    if (p.kind.has(.fell_from_far) and ground != null) m.actions.appendAssumeCapacity(.fell_here);
                    if (p.kind == .fog_door) m.actions.appendAssumeCapacity(.set_boss);
                    if (p.kind == .iron_gate) m.actions.appendAssumeCapacity(.reverse_gate);
                    if (p.kind != .location) m.actions.appendAssumeCapacity(.add_favorite);
                }
            }
            m.actions.appendAssumeCapacity(.focus);
            if (ground != null) m.actions.appendAssumeCapacity(.play_here);
            return m;
        }
        const at = ground orelse return null;
        var m = Menu{ .screen = screen, .at = at };
        if (e.selectsObjects()) if (terrain.floorCell(at.x, at.z, e.map.halfX(), e.map.halfZ())) |c| if (e.cellSelected(c)) m.actions.appendAssumeCapacity(.objects_only);
        const surface = e.groundNow();
        if (surface.shallowsAt(at.x, at.z) == null) m.actions.appendAssumeCapacity(if (surface.wet(at.x, at.z)) .drain else .fill);
        m.actions.appendSliceAssumeCapacity(&.{ .paint, .flatten, .start_here, .play_here });
        return m;
    }

    pub fn perform(e: *Editor, action: Action, at: ?V) !void {
        switch (action) {
            .delete => try e.deleteSelection(),
            .duplicate => try e.duplicateSelection(),
            .reroll => try e.rerollSelection(),
            .new_seed, .mirror, .make_round, .make_angular, .raise_ladder, .lower_ladder => {
                const Extra = struct {
                    action: Action,
                    random: std.Random,
                    fn change(c: @This(), p: *Placement) bool {
                        if (std.mem.indexOfScalar(Action, extras(p), c.action) == null) return false;
                        switch (c.action) {
                            .new_seed => p.seed = jitter.newSeed(c.random),
                            .mirror => p.shape.mirror = !p.shape.mirror,
                            .make_round, .make_angular => p.round = c.action == .make_round,
                            .raise_ladder, .lower_ladder => p.raised = c.action == .raise_ladder,
                            else => unreachable,
                        }
                        return true;
                    }
                };
                try e.changeSelected(.required, Extra{ .action = action, .random = e.prng.random() }, Extra.change);
            },
            .add_door_vines, .remove_door_vines => {
                const Vines = struct {
                    fn change(kind: Kind, p: *Placement) bool {
                        if (p.kind == kind or p.kind.withoutVines() != .cave) return false;
                        p.kind = kind;
                        return true;
                    }
                };
                try e.changeSelected(.unchanged, @as(Kind, if (action == .add_door_vines) .vine_cave else .cave), Vines.change);
            },
            .focus => e.focus(),
            .fill, .drain => if (at) |p| try e.pour(p.x, p.z, if (action == .drain) null else .clear),
            .paint, .flatten => if (at) |p| {
                try e.beginStrokeAs(false);
                e.paintHeight(p.x, p.z, action == .flatten);
                try e.endStroke();
            },
            .start_here => if (at) |p| try e.placeStart(p.x, p.z),
            .objects_only => e.clearCells(),
            .reverse_gate => {
                const Reverse = struct {
                    fn change(_: void, p: *Placement) bool {
                        if (p.kind != .iron_gate) return false;
                        Field.yaw.shift(p, 180);
                        return true;
                    }
                };
                try e.changeSelected(.unchanged, {}, Reverse.change);
            },
            inline else => |other| Action.routedElsewhere(other, .editor),
        }
    }

    fn setFellingEnd(e: *Editor, id: u32, at: V) !void {
        const p = e.map.at(id) orelse return;
        if (!p.kind.has(.fell_from_far)) return;
        const turn = arena.masonry.Turn.of(p.yaw);
        const far = turn.undo(at.x - p.x, at.z - p.z).y > 0;
        const End = struct {
            id: u32,
            far: bool,

            fn change(end: @This(), placement: *Placement) bool {
                if (placement.id != end.id or placement.fell_from_far == end.far) return false;
                placement.fell_from_far = end.far;
                return true;
            }
        };
        try e.changeSelected(.required, End{ .id = id, .far = far }, End.change);
    }

    pub fn setLoot(e: *Editor, id: ?u32, loot: world.Loot) !void {
        if (loot.total() == 0) return;
        const Stock = struct {
            id: ?u32,
            loot: world.Loot,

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

    pub fn tailoredAs(kind: world.Kind, model: wardrobe.Model) bool {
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
        if (!e.touchSelected(.unchanged, Adopt{ .model = model, .part = part, .base = base, .edit = edit }, Adopt.change)) return true;
        if (!e.looksFit(&.{})) {
            try e.cancelGesture();
            e.refuse(.looks, e.leadKind().?);
            return false;
        }
        return true;
    }

    fn looksFit(e: *const Editor, extra: []const Placement) bool {
        var cuts = wardrobe.Cuts{};
        cuts.wear(e.map.placements.items) catch return false;
        cuts.wear(extra) catch return false;
        return true;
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

    pub fn placeStart(e: *Editor, x: f32, z: f32) !void {
        e.deselect();
        try e.selection.append(gpa, start_id);
        try e.beginGesture();
        e.moveStart(x, z);
        try e.endGesture();
    }

    fn selectionCenter(e: *const Editor) ?V {
        var sum = v(0, 0, 0);
        var n: f32 = 0;
        for (e.selection.items) |id| {
            const at = e.groundPoint(e.placementOf(id) orelse continue);
            sum = rl.math.vector3Add(sum, at);
            n += 1;
        }
        return if (n > 0) rl.math.vector3Scale(sum, 1 / n) else null;
    }

    pub fn focus(e: *Editor) void {
        e.orbit.target = e.selectionCenter() orelse e.groundPoint(e.startStandIn());
    }

    pub fn resetGameView(e: *Editor, aspect: f32) void {
        const at = e.orbit.target;
        const ground = e.groundNow();
        var target = if (e.map.floor().contains(at.x, at.z)) v(at.x, ground.rise(at.x, at.z), at.z) else e.startPosition();
        target.y += play_camera.focus_y;
        e.orbit = .{ .target = target, .dist = Orbit.play_dist * play_camera.viewHeight(aspect) / play_camera.height };
    }

    pub fn startPosition(e: *const Editor) V {
        const start = e.map.start;
        return if (e.ground_stale) v(start.x, 0, start.z) else e.ground.startPosition(start);
    }

    pub fn startMarker(e: *const Editor) V {
        return e.overlayPoint(e.map.start.x, e.map.start.z);
    }

    pub fn startPickCenter(e: *const Editor) V {
        return rl.math.vector3Add(e.groundPoint(e.startStandIn()), v(0, play_camera.focus_y, 0));
    }

    pub fn overlayPoint(e: *const Editor, x: f32, z: f32) V {
        return v(x, arena.floor_y + 0.02 + e.topAt(x, z), z);
    }

    // Only position and yaw transfer back to the hero start.
    pub fn startStandIn(e: *const Editor) Placement {
        return standIn(e.map.start);
    }

    fn standIn(start: world.Start) Placement {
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
        const first = e.placementBefore(0, e.lead() orelse return) orelse return;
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
                p.* = s.e.placementBefore(i, p.id) orelse p.*;
                s.field.shift(p, s.delta);
            }
        };
        e.editFieldsIndexed(Shift{ .e = e, .field = field, .delta = delta }, Shift.apply);
    }

    fn applyStandIn(e: *Editor, marker: Placement) void {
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
        e.editFieldsIndexed(context, Apply.run);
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
            world.clampFields(p);
            if (std.meta.eql(old, p.*) or !e.keepsFooting(&footing, p, old)) continue;
            e.touchReplacement(&old, p);
        }
    }

    pub fn armedKind(e: *const Editor) ?Kind {
        return switch (e.armed) {
            .kind => |k| k,
            .favorite => |i| e.favorites.items()[i].placement.kind,
            else => null,
        };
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
            e.snapWall(g);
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
        for (e.map.placements.items) |wall| {
            if (wall.kind != .wall and wall.kind != .pier) continue;
            const site = arena.siteOf(ground.seat(wall));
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
            if (@abs(mount_lift) > world.max_lift) continue;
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
            terrain.facingUp(&e.map, if (e.ground_stale) null else &e.ground, g.x, g.z)
        else if (g.kind == .ramp)
            terrain.rampYaw(e.groundNow(), g.x, g.z, g.shape.w + terrain.cell)
        else
            null;
        if (yaw) |y| g.yaw = y;
    }

    pub fn placeGhost(e: *Editor) !?u32 {
        const g = e.ghost orelse return null;
        e.ghost_state = e.checkGhost(g);
        if (e.ghost_state == .ok and !e.looksFitWith(g)) e.ghost_state = .looks;
        if (e.ghost_state != .ok) return null;
        const id = try e.place(g);
        e.ghost = null;
        e.rollGhost(g.x, g.z);
        return id;
    }

    fn floorHeader(e: *const Editor, w: f32, d: f32) Header {
        var h = e.header();
        h.floor_w = world.clampFloor(w);
        h.floor_d = world.clampFloor(d);
        return h;
    }

    pub fn setSkybox(e: *Editor, skybox: world.Skybox) void {
        e.map.skybox = skybox;
    }

    fn objectsFitFloor(e: *const Editor, w: f32, d: f32) bool {
        const next = e.floorHeader(w, d);
        if (next.floor_w >= e.map.floor_w and next.floor_d >= e.map.floor_d) return true;
        const floor = world.Floor.of(next.floor_w, next.floor_d);
        if (!floor.contains(e.map.start.x, e.map.start.z)) return false;
        for (e.map.placements.items) |p| {
            if (!floor.contains(p.x, p.z)) return false;
        }
        return true;
    }

    pub fn fitsFloor(e: *const Editor, w: f32, d: f32) bool {
        const next = e.floorHeader(w, d);
        if (next.floor_w == e.map.floor_w and next.floor_d == e.map.floor_d) return true;
        return e.objectsFitFloor(next.floor_w, next.floor_d) and e.map.areas.fits(world.Floor.of(next.floor_w, next.floor_d));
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
        e.ground_stale = true;
        e.setName(name);
        e.new_name = false;
        e.rememberDoorNames();
        e.history.deinit();
        e.pending_looks = null;
        e.deselect();
        e.changes.clearRetainingCapacity();
        e.floor_changed = true;
        e.dirty = false;
        e.ghost = null;
        _ = e.groundNow();
        e.orbit.target = e.startPosition();
    }

    fn setName(e: *Editor, name: []const u8) void {
        e.name = world.boundedName(name);
    }

    fn followFilename(map: *World, previous: []const u8, next: []const u8) void {
        if (map.name.len == 0 or std.mem.eql(u8, map.name.constSlice(), previous)) map.setName(next);
    }

    fn rebaseName(e: *Editor, name: []const u8, moved_file: bool) void {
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
        if (from.len != 0 and !std.mem.eql(u8, from.constSlice(), e.name.constSlice())) {
            for (e.map.placements.items) |*p| {
                if (rebaseDoor(p, from.constSlice(), e.name)) e.touch(p.id, p.kind);
            }
            for (e.history.entries.items) |entry| {
                rebaseDoors(entry.before, from.constSlice(), e.name);
                rebaseDoors(entry.after, from.constSlice(), e.name);
            }
            const copied_here = map_files.sameName(e.clipboard_map.constSlice(), from.constSlice());
            if (moved_file or copied_here) {
                for (e.clipboard.items) |*p| _ = rebaseDoor(p, from.constSlice(), e.name);
            }
            if (copied_here) e.clipboard_map = e.name;
        }
    }

    fn rebaseDoor(p: *Placement, from: []const u8, to: world.Name) bool {
        return p.kind.has(.destination) and map_files.follow(&p.destination, from, to.constSlice());
    }

    fn rebaseDoors(records: []Record, from: []const u8, to: world.Name) void {
        for (records) |*saved| if (saved.placement) |*p| {
            _ = rebaseDoor(p, from, to);
        };
    }

    pub fn setMapTitle(e: *Editor, title: []const u8) !void {
        try e.endGesture();
        const before = e.map.name;
        const after = world.titleName(title);
        if (std.mem.eql(u8, before.constSlice(), after.constSlice())) return;
        try e.commit(.{ .title = .{ .before = before, .after = after } });
        e.map.name = after;
    }

    pub fn newMap(e: *Editor, name: []const u8, w: f32, d: f32) void {
        var map = World{};
        map.setName(name);
        map.floor_w = world.clampFloor(w);
        map.floor_d = world.clampFloor(d);
        e.reset(map, name);
        e.new_name = true;
        e.history.saved_revision = null;
        e.dirty = true;
    }

    pub fn open(e: *Editor, name: []const u8, area: *arena.Arena) !void {
        var map = try e.store.load(name);
        errdefer map.deinit();
        try area.validateEditor(&map);
        e.reset(map, name);
    }

    fn rememberDoorNames(e: *Editor) void {
        e.saved_doors.len = 0;
        for (e.map.placements.items) |*p| {
            if (p.kind.has(.door_name) and p.door_name.len != 0) e.saved_doors.appendAssumeCapacity(.{ .id = p.id, .name = p.door_name });
        }
    }

    fn renamedDoors(e: *const Editor) DoorList(world.Store.DoorRename) {
        var doors: DoorList(world.Store.DoorRename) = .{};
        for (e.saved_doors.constSlice()) |saved| {
            const p = e.map.at(saved.id) orelse continue;
            if (std.mem.eql(u8, saved.name.constSlice(), p.door_name.constSlice())) continue;
            doors.appendAssumeCapacity(.{ .before = saved.name, .after = p.door_name });
        }
        return doors;
    }

    pub fn canRenameFile(e: *const Editor) bool {
        return !e.new_name and world.validName(e.name) and (e.store.containsFile(e.name.constSlice()) catch false);
    }

    pub fn renameFile(e: *Editor, name: []const u8) !void {
        if (!e.canRenameFile()) return error.NoRenamableMap;
        if (!world.validDestination(name)) return error.InvalidMapName;
        const previous = e.name.constSlice();
        if (map_files.sameName(name, previous)) return;
        try e.endGesture();
        var copy = try e.copyForFilename(world.boundedName(name));
        defer copy.deinit();
        const doors = e.renamedDoors();
        var slots = try save_slots.MapRename.prepare(&e.store, previous, name);
        defer slots.deinit();
        try e.store.saveLinkedWithSlots(&copy, previous, name, doors.constSlice(), slots.updates.slice());
        e.rebaseName(name, true);
        e.markSaved();
        if (slots.skipped.count() == 0) return e.say("Renamed map file to {s}", .{name});
        var numbers: std.BoundedArray(u8, save_slots.count * 3) = .{};
        var skipped = slots.skipped.iterator();
        while (skipped.next()) |slot| {
            if (numbers.len != 0) numbers.appendSliceAssumeCapacity(", ");
            numbers.writer().print("{d}", .{slot.number()}) catch unreachable;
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

    pub fn saveAs(e: *Editor, name: world.Name, width: f32, depth: f32) !void {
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
            var ground: terrain.Ground = undefined;
            ground.buildEditorSurface(&copy);
            if (ground.stranded_water) {
                const cells = try strandedEdits(&copy, &ground, null);
                edit.terrain = cells;
                for (cells) |cell| copy.terrain.water[cell.index] = cell.after;
            }
            try e.reserveEdit();
        }
        try e.store.saveNew(&copy, name.constSlice());
        e.rebaseName(name.constSlice(), false);
        if (resized) {
            std.mem.swap(world.area_map.Set, &e.map.areas, &copy.areas);
            e.applyHeader(after);
            if (edit.terrain) |cells| e.setTerrain(cells, true);
            e.recordEdit(edit);
        }
        e.markSaved();
    }

    fn copyForFilename(e: *const Editor, name: world.Name) !World {
        var copy = try e.map.clone();
        const source = e.name.constSlice();
        followFilename(&copy, source, name.constSlice());
        if (source.len != 0) {
            for (copy.placements.items) |*p| _ = rebaseDoor(p, source, name);
        }
        return copy;
    }

    fn markSaved(e: *Editor) void {
        e.new_name = false;
        e.rememberDoorNames();
        e.history.saved_revision = e.history.map_revision;
        e.dirty = false;
    }
};

pub const DetailRows = union(enum) {
    none,
    item: Action,
    crystal_name,
    destination,
    generator: gen.Style.Model,

    pub fn of(kind: Kind) DetailRows {
        if (kind.styled()) |model| return .{ .generator = model };
        if (kind.has(.destination)) return .destination;
        if (kind == .crystal) return .crystal_name;
        if (kind.holdsItem()) return .{ .item = if (kind == .chest) .set_contents else .set_item };
        return .none;
    }

    fn appendLinks(rows: DetailRows, menu: *Menu) void {
        switch (rows) {
            .item => |action| menu.actions.appendAssumeCapacity(action),
            .destination => menu.actions.appendSliceAssumeCapacity(&.{ .name_door, .link_door }),
            .crystal_name => menu.actions.appendAssumeCapacity(.name_crystal),
            .none, .generator => {},
        }
    }
};

pub const Action = enum {
    delete,
    duplicate,
    reroll,
    new_seed,
    mirror,
    make_round,
    make_angular,
    raise_ladder,
    lower_ladder,
    add_door_vines,
    remove_door_vines,
    focus,
    fill,
    drain,
    paint,
    flatten,
    start_here,
    play_here,
    fell_here,
    reverse_gate,
    set_boss,
    name_crystal,
    name_door,
    link_door,
    name_location,
    drop_on_location,
    set_item,
    set_contents,
    add_favorite,
    objects_only,

    pub const Route = enum { panel, menu, editor };

    pub fn route(a: Action) Route {
        return switch (a) {
            .play_here, .name_crystal, .name_door, .link_door, .name_location, .drop_on_location, .set_boss, .set_item, .set_contents, .add_favorite => .panel,
            .fell_here => .menu,
            .delete, .duplicate, .reroll, .new_seed, .mirror, .make_round, .make_angular, .raise_ladder, .lower_ladder, .add_door_vines, .remove_door_vines, .focus, .fill, .drain, .paint, .flatten, .start_here, .reverse_gate, .objects_only => .editor,
        };
    }

    pub fn routedElsewhere(comptime a: Action, comptime here: Route) noreturn {
        if (comptime a.route() == here) @compileError(@tagName(a) ++ " routes to " ++ @tagName(here) ++ " but has no handler there");
        unreachable;
    }

    pub fn label(a: Action) [:0]const u8 {
        return switch (a) {
            .reroll => "Re-roll",
            .fill => "Fill basin",
            .drain => "Drain pond",
            .paint => "Paint ground",
            .flatten => "Flatten ground",
            .start_here => "Hero start here",
            .play_here => "Play from here",
            .fell_here => "Fell from this end",
            .set_boss => "Set boss",
            .reverse_gate => "Reverse opening side",
            .add_door_vines => "Add door vines",
            .remove_door_vines => "Remove door vines",
            .name_crystal => "Name crystal",
            .name_door => "Name door",
            .link_door => "Set destination",
            .name_location => "Name location",
            .drop_on_location => "Drop on location",
            .set_item => "Set items",
            .set_contents => "Set contents",
            .add_favorite => "Add to Favorites",
            .objects_only => "Objects only",
            .delete, .duplicate, .new_seed, .mirror, .make_round, .make_angular, .raise_ladder, .lower_ladder, .focus => ui.tagTitle(a),
        };
    }
};

pub fn bossCandidate(kind: Kind) bool {
    return kind.foe() and kind.has(.boss);
}

pub fn firstOfKind(placements: []const Placement, kind: Kind) ?usize {
    for (placements, 0..) |p, i| if (p.kind == kind) return i;
    return null;
}

pub fn kindLabel(kind: Kind) [:0]const u8 {
    return switch (kind) {
        .cracked_fragment => "Pickup",
        .cave, .vine_cave, .cave_exit => "Cave door",
        .cliff_vines => "Cliff vines",
        .location => "Location",
        else => if (world.sameTag(wardrobe.Model, kind)) |model| model.name() else ui.tagTitle(kind),
    };
}

pub fn extras(p: *const Placement) []const Action {
    const kind = p.kind;
    return switch (kind) {
        .cave => &.{ .new_seed, .add_door_vines },
        .vine_cave => &.{ .new_seed, .remove_door_vines },
        .boulder, .rock, .small_rocks => if (p.isDropBoulder()) &.{.new_seed} else if (p.round) &.{ .new_seed, .make_angular } else &.{ .new_seed, .make_round },
        .ladder => if (p.raised) &.{.lower_ladder} else &.{.raise_ladder},
        else => if (kind.mirrors()) &.{ .new_seed, .mirror } else if (kind.seeded()) &.{.new_seed} else &.{},
    };
}

pub const Menu = struct {
    screen: rl.Vector2,
    at: ?V,
    placement_id: ?u32 = null,
    actions: std.BoundedArray(Action, std.enums.values(Action).len) = .{},

    pub fn choose(m: Menu, e: *Editor, action: Action) !void {
        switch (action.route()) {
            .menu => switch (action) {
                .fell_here => return e.setFellingEnd(m.placement_id orelse return, m.at orelse return),
                inline else => |other| Action.routedElsewhere(other, .menu),
            },
            .editor => return e.perform(action, m.at),
            .panel => unreachable,
        }
    }
};

pub const settle_seconds: f32 = 0.4;
pub const untitled_area = "Untitled area";
const message_seconds: f32 = 3;
const message_fade = @import("vision.zig").TerrainFade.seconds;

test "editor messages fade in and out before expiring" {
    var e = Editor.init(null);
    defer e.deinit();
    try std.testing.expectEqual(@as(f32, 0), e.messageOpacity());
    e.say("Saved", .{});
    try std.testing.expectEqual(@as(f32, 0), e.messageOpacity());
    e.fadeMessage(message_fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), e.messageOpacity(), 0.001);
    e.fadeMessage(message_fade);
    try std.testing.expectEqual(@as(f32, 1), e.messageOpacity());
    e.fadeMessage(message_seconds - 2 * message_fade);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), e.messageOpacity(), 0.001);
    e.fadeMessage(message_fade);
    try std.testing.expectEqual(@as(f32, 0), e.messageOpacity());
}

const testing = std.testing;

test "eraser respects the footprint and keeps height, deep water, structures and gameplay objects" {
    var e = Editor{};
    defer e.deinit();
    const pond = terrain.cellAt(0.25, 0.25).?;
    e.map.terrain.levels[pond] = -1;
    e.map.terrain.water[pond] = terrain.WaterKind.murkwater.store(0);
    e.map.terrain.cover[pond] = .dirt;
    for ([_]Kind{ .shipwreck, .arch, .ladder, .slime, .gate, .cave, .crystal, .chest, .location, .fish, .trunk_bridge, .standing_torch }) |kind| {
        try testing.expect(!Editor.erasable(&.{ .kind = kind, .x = 0, .z = 0 }));
    }
    const brittle = try e.map.add(.{ .kind = .boulder, .x = 0.25, .z = 0.25, .brittle = 1 });
    const linked = try e.map.add(.{ .kind = .boulder, .x = 0.25, .z = 0.25, .location_name = world.boundedName("drop") });
    const rock = try e.map.add(.{ .kind = .rock, .x = 1, .z = 1 });
    e.arm(.eraser);
    e.brush = .{ .shape = .diamond, .radius = 1 };
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    try testing.expect(e.map.at(rock) != null);
    e.brush.shape = .square;
    e.paint(0.25, 0.25, false);
    try testing.expect(e.map.at(rock) == null);
    e.cancelStroke();
    try testing.expect(e.map.at(rock) != null and !e.canUndo());
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover[pond]);
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    try e.endStroke();
    try testing.expect(e.map.at(rock) == null);
    try testing.expect(e.map.at(brittle) != null and e.map.at(linked) != null);
    try testing.expectEqual(-1, e.map.terrain.levels[pond]);
    try testing.expectEqual(terrain.WaterKind.murkwater.store(0), e.map.terrain.water[pond]);
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover[pond]);
}

test "an eraser stroke drops what it erases from the selection" {
    var e = Editor{};
    defer e.deinit();
    const rock = try e.map.add(.{ .kind = .rock, .x = 0.25, .z = 0.25 });
    const far = try e.map.add(.{ .kind = .rock, .x = 5, .z = 5 });
    e.arm(.eraser);
    e.select(rock, false);
    e.select(far, true);
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    try e.endStroke();
    try testing.expect(e.map.at(rock) == null);
    try testing.expectEqualSlices(u32, &.{far}, e.selection.items);
}

test "canceling an unrecorded stroke restores the map and its live surface" {
    var e = Editor{};
    defer e.deinit();
    const cell = terrain.cellAt(0.25, 0.25).?;
    try e.beginStroke();
    e.setCell(.levels, cell, 1);
    e.setCell(.cover, cell, @intFromEnum(terrain.Cover.dirt));
    try testing.expectEqual(terrain.Cover.dirt, e.groundNow().cells[cell].cover);
    e.cancelStroke();
    try testing.expect(e.stroke == null and !e.dirty and e.history.cursor == 0);
    try testing.expectEqual(0, e.map.terrain.levels[cell]);
    try testing.expectEqual(terrain.Cover.base, e.groundNow().cells[cell].cover);
}

test "renaming a door retargets both local link forms and undoes together" {
    var e = Editor{};
    defer e.deinit();
    e.setName("mine");
    const old = world.boundedName("OldDoor");
    const upper = world.boundedName("OLDDOOR");
    const target = try e.map.add(.{ .kind = .cave, .x = 1, .z = 0, .door_name = old });
    const local = try e.map.add(.{ .kind = .cave, .x = 2, .z = 0, .target_door = upper });
    const same_map = try e.map.add(.{ .kind = .cave, .x = 3, .z = 0, .destination = e.name, .target_door = old });
    const remote = try e.map.add(.{ .kind = .cave, .x = 4, .z = 0, .destination = world.boundedName("other"), .target_door = old });
    e.select(target, false);

    try e.editDoor(target, .{ .name = "new" });
    try testing.expectEqual(@as(usize, 1), e.history.cursor);
    try testing.expectEqual(target, e.map.namedDoor("new").?);
    try testing.expectEqualStrings("new", e.map.at(local).?.target_door.constSlice());
    try testing.expectEqualStrings("new", e.map.at(same_map).?.target_door.constSlice());
    try testing.expectEqual(old, e.map.at(remote).?.target_door);
    try testing.expectEqualSlices(u32, &.{target}, e.selection.items);

    _ = try e.undo();
    try testing.expectEqual(target, e.map.namedDoor("OldDoor").?);
    try testing.expectEqual(upper, e.map.at(local).?.target_door);
    try testing.expectEqual(old, e.map.at(same_map).?.target_door);
    _ = try e.redo();
    try testing.expectEqualStrings("new", e.map.at(local).?.target_door.constSlice());
    try testing.expectEqualStrings("new", e.map.at(same_map).?.target_door.constSlice());

    try e.editDoor(target, .{ .name = "" });
    for ([_]u32{ local, same_map }) |id| {
        try testing.expectEqual(@as(usize, 0), e.map.at(id).?.target_door.len);
        try testing.expectEqual(@as(usize, 0), e.map.at(id).?.destination.len);
    }
    _ = try e.undo();
    try e.deleteSelection();
    try testing.expect(e.map.at(target) == null);
    for ([_]u32{ local, same_map }) |id| {
        try testing.expectEqual(@as(usize, 0), e.map.at(id).?.target_door.len);
        try testing.expectEqual(@as(usize, 0), e.map.at(id).?.destination.len);
    }
    try testing.expectEqual(old, e.map.at(remote).?.target_door);
    _ = try e.undo();
    try testing.expectEqual(target, e.map.namedDoor("new").?);
    try testing.expectEqualStrings("new", e.map.at(same_map).?.target_door.constSlice());
    try testing.expectEqualStrings("mine", e.map.at(same_map).?.destination.constSlice());
}

test "Save As rebases qualified local doors through undo and redo" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    const name = world.fixtureName("rebase_doors");
    e.setName("old");
    const target = world.boundedName("ending");
    _ = try e.place(.{ .kind = .cave, .x = 1, .z = 0, .door_name = target });
    const linked = try e.place(.{ .kind = .cave, .x = 2, .z = 0, .destination = e.name, .target_door = target });
    const remote = try e.place(.{ .kind = .cave, .x = 3, .z = 0, .destination = world.boundedName("other") });
    e.select(linked, false);
    try e.editDoor(linked, .{ .link = .{ .map = "old", .door = "" } });
    try e.copySelection();
    try e.saveAs(world.boundedName(name), e.map.floor_w, e.map.floor_d);
    var written = try e.store.load(name);
    defer written.deinit();
    try testing.expectEqualStrings(name, written.placements.items[1].destination.constSlice());
    try testing.expectEqualStrings(name, e.map.at(linked).?.destination.constSlice());
    try testing.expectEqualStrings(name, e.clipboard.items[0].destination.constSlice());
    try testing.expectEqualStrings("other", e.map.at(remote).?.destination.constSlice());
    try testing.expectEqual(@as(usize, 0), e.map.at(linked).?.target_door.len);
    _ = try e.undo();
    try testing.expectEqualStrings(name, e.map.at(linked).?.destination.constSlice());
    try testing.expectEqual(target, e.map.at(linked).?.target_door);
    _ = try e.redo();
    try testing.expectEqualStrings(name, e.map.at(linked).?.destination.constSlice());
    try testing.expectEqual(@as(usize, 0), e.map.at(linked).?.target_door.len);
}

test "Save As preserves a copied door's destination in another map" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.setName("source");
    const linked = try e.place(.{ .kind = .cave, .x = 2, .z = 0, .destination = world.boundedName("target") });
    e.select(linked, false);
    try e.copySelection();
    e.reset(.{}, "target");
    try e.saveAs(world.boundedName(world.fixtureName("target_copy")), e.map.floor_w, e.map.floor_d);
    try testing.expectEqualStrings("target", e.clipboard.items[0].destination.constSlice());
}

test "a wall torch matches a wall on a ramp and skips an unreachable mount across a step" {
    var e = Editor{};
    defer e.deinit();
    const wall = Placement{ .kind = .wall, .x = 1.25, .z = 2.25, .lift = -0.9, .shape = .{ .w = 1.6, .d = 0.5, .top = 2 } };
    e.map.terrain.levels[terrain.cellAt(wall.x, wall.z).?] = 1;
    _ = try e.place(wall);
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(1.25, 2.85);
    try testing.expectEqual(@as(f32, 2.85), e.ghost.?.z);
    try testing.expectEqual(@as(f32, 0), e.ghost.?.lift);
    try testing.expectEqual(terrain.step, e.riseAt(wall.x, wall.z));
    const under_wall = terrain.cellAt(wall.x, wall.z).?;
    e.setCell(.levels, under_wall, 0);
    e.rollGhost(1.25, 2.85);
    try testing.expectEqual(@as(f32, 2.75), e.ghost.?.z);
    try testing.expectEqual(wall.lift, e.ghost.?.lift);
    e.setCell(.levels, under_wall, 1);
    e.map.terrain.levels[terrain.cellAt(wall.x, 4).?] = 1;
    _ = try e.place(.{ .kind = .ramp, .x = wall.x, .z = wall.z, .yaw = 90, .shape = .{ .w = 1.5, .d = 1 } });
    e.rollGhost(wall.x, 1.65);
    const torch = e.ghost.?;
    try testing.expectEqual(@as(f32, 1.75), torch.z);
    try testing.expect(e.riseAt(wall.x, wall.z) > e.riseAt(torch.x, torch.z));
    try testing.expectApproxEqAbs(e.seated(wall).lift, e.seated(torch).lift, 0.0001);
    try testing.expect(world.accepted(torch));
}

test "cover updates accumulate dirty rows until upload and survive a pending ground rebuild" {
    var e = Editor{};
    defer e.deinit();
    const serial = e.groundNow().serial;
    const first = terrain.cellAt(0, 0).?;
    const last = terrain.cellAt(0, 3).?;
    e.setCell(.cover, last, @intFromEnum(terrain.Cover.loam));
    const version = e.ground.cover_version;
    e.setCell(.cover, first, @intFromEnum(terrain.Cover.dirt));
    const both = e.ground.coverRowsSince(0).?;
    try testing.expectEqual(first / terrain.side, both.first);
    try testing.expectEqual(last / terrain.side + 1, both.end);
    const recent = e.ground.coverRowsSince(version).?;
    try testing.expectEqual(first / terrain.side, recent.first);
    try testing.expectEqual(first / terrain.side + 1, recent.end);
    try testing.expect(e.ground.coverRowsSince(e.ground.cover_version) == null);
    try testing.expectEqual(serial, e.groundNow().serial);
    e.setCell(.levels, first, 1);
    e.setCell(.cover, last, @intFromEnum(terrain.Cover.sand));
    const rebuilt = e.groundNow();
    try testing.expect(rebuilt.serial != serial and rebuilt.cover_version == 0);
    try testing.expectEqual(terrain.levelRise(1), rebuilt.cells[first].y);
    try testing.expectEqual(terrain.Cover.dirt, rebuilt.cells[first].cover);
    try testing.expectEqual(terrain.Cover.sand, rebuilt.cells[last].cover);
}
