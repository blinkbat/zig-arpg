const editor_placement = @import("editor_placement.zig");
const editor_roster = @import("editor_roster.zig");
const editor_transactions = @import("editor_transactions.zig");
const editor_references = @import("editor_references.zig");
const editor_commands = @import("editor_commands.zig");
const std = @import("std");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const world_store = @import("world_store.zig");
const editor_stroke = @import("editor_stroke.zig");
const editor_clipboard = @import("editor_clipboard.zig");
const editor_files = @import("editor_files.zig");
const rl = @import("raylib");
const world = @import("world.zig");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const editor_history = @import("editor_history.zig");
const editor_fields = @import("editor_fields.zig");
const editor_favorites = @import("editor_favorites.zig");
const wardrobe = @import("wardrobe.zig");
const play_camera = @import("play_camera.zig");
const pick = @import("pick.zig");
const Bounds = @import("paper.zig").Bounds;

const Field = editor_fields.Field;
const kindFields = editor_fields.kindFields;
const Record = editor_history.Record;
const Header = editor_history.Header;
const LookChange = editor_history.LookChange;
const terrain = arena.terrain;
const World = world.World;
const Placement = map_placement.Placement;
const Kind = map_placement.Kind;
const V = rl.Vector3;
const v = V.init;
const gpa = std.heap.page_allocator;

pub const start_id: u32 = std.math.maxInt(u32);
pub const start_marker = struct {
    pub const pick_radius: f32 = 0.7;
    pub const ring_radius: f32 = 0.55;
    pub const facing_length: f32 = 0.9;
};
const message_prose_capacity = 64;
pub const message_capacity = @sizeOf(world_store.Store.Path) + message_prose_capacity;

pub const CellCopy = struct {
    offset: [2]i32,
    values: std.EnumArray(terrain.Grid.Layer, i8),

    pub fn anchorOf(cells: []const terrain.CellId) [2]usize {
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

    pub fn of(grid: *const terrain.Grid, c: usize, anchor: [2]usize) CellCopy {
        const ij = terrain.coords(c);
        var values = std.EnumArray(terrain.Grid.Layer, i8).initUndefined();
        for (std.enums.values(terrain.Grid.Layer)) |layer| values.set(layer, grid.get(layer, c));
        return .{ .offset = .{ @as(i32, @intCast(ij[0])) - @as(i32, @intCast(anchor[0])), @as(i32, @intCast(ij[1])) - @as(i32, @intCast(anchor[1])) }, .values = values };
    }
};

pub const ActorOwner = enum { view, game };

pub fn actorOwner(cap: arena.PlacementCap) ?ActorOwner {
    return switch (cap) {
        .gates, .braziers, .spawns, .bridges, .fireflies, .dragonflies, .locations => .view,
        .items, .chests, .crystals, .birds, .rats, .squirrels, .crabs, .campers, .schools, .jellyfish, .caves => .game,
        .ramps, .ladders, .trees, .ruins, .props => null,
    };
}

pub const Armed = union(enum) {
    none,
    kind: Kind,
    favorite: usize,
    start,
    floor,
    map_options,
    skybox,
    ground,
    eraser,
    water: terrain.WaterKind,
    shallows: terrain.WaterKind,
    cover: terrain.Cover,
    relief: terrain.Relief,
    area_border,

    pub fn paints(a: Armed) bool {
        return a.brushes() or a == .water;
    }

    pub fn brushes(a: Armed) bool {
        return a == .ground or a == .cover or a == .relief or a == .shallows or a == .eraser;
    }

    pub fn drawsLocation(a: Armed) bool {
        return a == .kind and a.kind == .location;
    }

    pub fn paletteKind(a: Armed) ?Kind {
        return switch (a) {
            .kind => |kind| kind,
            else => null,
        };
    }

    pub fn drivesPanel(a: Armed) bool {
        return a == .floor or a == .map_options or a == .skybox or a == .area_border or a.paints() or a.drawsLocation();
    }
};

pub const AreaEdit = editor_references.AreaEdit;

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

    pub fn zoom(o: *Orbit, wheel: f32, floor: terrain_grid.Floor) void {
        o.dist = std.math.clamp(o.dist * (1 - zoom_step * wheel), min_dist, farthest(floor));
    }

    pub fn farthest(floor: terrain_grid.Floor) f32 {
        return max_dist * @max(1, 2 * @max(floor.hx, floor.hz) / @import("chunk_stream.zig").whole_floor);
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

pub const GroundState = enum { built, edited, lost };

pub const Gesture = editor_transactions.Gesture;
pub const GestureClaim = editor_transactions.GestureClaim;

pub fn DoorList(comptime T: type) type {
    return std.BoundedArray(T, arena.PlacementCap.limit(.caves));
}

pub const Editor = struct {
    map: World = .{},
    name: map_names.Name = map_names.no_name,
    new_name: bool = false,
    saved_doors: DoorList(SavedDoor) = .{},
    store: world_store.Store = .{ .root = null },
    favorites: editor_favorites.Library = .{},
    preview_night: bool = false,
    sky_preview_night: bool = false,
    weather_page: bool = false,
    weather_preview: @import("editor_weather.zig").Preview = .{},
    history: editor_history.History = .{},
    pending_looks: ?LookChange = null,
    selection: std.ArrayListUnmanaged(u32) = .{},
    selected_cells: std.ArrayListUnmanaged(terrain.CellId) = .{},
    selected_cells_hash: u64 = 0,
    clipboard: std.ArrayListUnmanaged(Placement) = .{},
    clipboard_cells: std.ArrayListUnmanaged(CellCopy) = .{},
    clipboard_map: map_names.Name = map_names.no_name,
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
    changes: std.AutoArrayHashMapUnmanaged(u32, struct { kind: map_placement.Kind, material_only: bool }) = .{},
    placement_serial: u64 = 0,
    actor_serial: u64 = 0,
    cuts_serial: u64 = 0,
    floor_changed: bool = false,
    message: std.BoundedArray(u8, message_capacity) = .{},
    message_time: f32 = 0,
    brush: Brush = .{},
    ground: terrain.Ground,
    ground_state: GroundState = .lost,
    ground_edits: terrain.Dirty = .{},
    relief_edits: terrain.Dirty = .{},
    roster: editor_roster.Roster = .{},
    stroke: ?editor_history.Stroke = null,
    stroke_buffer: ?*terrain.Grid = null,
    erased: std.ArrayListUnmanaged(Record) = .{},
    map_serial: u32 = 0,
    footing: jitter.Standing = .{},
    footing_of: ?editor_placement.FootingEdit = null,

    const SavedDoor = struct { id: u32, name: map_names.Name };

    pub fn dirty(e: *const Editor) bool {
        return e.history.saved_revision != e.history.map_revision;
    }

    pub fn init(store_root: ?std.fs.Dir) Editor {
        return .{ .store = .{ .root = store_root }, .ground = .{} };
    }

    pub fn deinit(e: *Editor) void {
        e.map.deinit();
        e.ground.deinit();
        e.history.deinit();
        e.selection.deinit(gpa);
        e.selected_cells.deinit(gpa);
        e.clipboard.deinit(gpa);
        e.clipboard_cells.deinit(gpa);
        e.favorites.deinit();
        e.changes.deinit(gpa);
        e.footing.deinit(gpa);
        e.ground_edits.deinit();
        e.relief_edits.deinit();
        e.roster.deinit();
        e.dropPending();
    }

    pub fn dropPending(e: *Editor) void {
        if (e.gesture) |g| gpa.free(g.before);
        e.gesture = null;
        e.stroke = null;
        if (e.stroke_buffer) |buffer| {
            buffer.deinit();
            gpa.destroy(buffer);
        }
        e.stroke_buffer = null;
        e.erased.deinit(gpa);
        e.erased = .{};
    }

    pub fn groundStale(e: *const Editor) bool {
        return e.ground_state != .built;
    }

    pub fn disturbGround(e: *Editor) void {
        if (e.ground_state == .built) e.ground_state = .edited;
    }

    pub fn riseAt(e: *const Editor, x: f32, z: f32) f32 {
        return if (e.groundStale()) 0 else e.ground.rise(x, z);
    }

    pub fn topAt(e: *const Editor, x: f32, z: f32) f32 {
        return if (e.groundStale()) 0 else e.ground.top(x, z);
    }

    pub fn seated(e: *const Editor, p: Placement) Placement {
        return if (e.groundStale()) p else e.ground.seat(p);
    }

    pub fn lead(e: *const Editor) ?u32 {
        return if (e.selection.items.len > 0) e.selection.items[0] else null;
    }

    pub fn firstPlacement(e: *const Editor) ?Placement {
        const id = e.lead() orelse return null;
        return if (id == start_id) null else e.map.at(id);
    }

    pub fn leadKind(e: *const Editor) ?map_placement.Kind {
        return (e.firstPlacement() orelse return null).kind;
    }

    pub fn editable(e: *const Editor, id: u32) []const Field {
        if (id == start_id) return &editor_fields.start_fields;
        return kindFields((e.map.at(id) orelse return &.{}).kind);
    }

    fn swimHeight(e: *const Editor, p: Placement) ?f32 {
        if (e.groundStale()) return null;
        return switch (p.kind) {
            .fish => @import("fish.zig").schoolHeight(&e.ground, p.x, p.z),
            .jellyfish => @import("jellyfish.zig").restHeight(&e.ground, p),
            else => null,
        };
    }

    pub fn groundPoint(e: *const Editor, p: Placement) V {
        return v(p.x, e.swimHeight(p) orelse arena.floor_y + e.seated(p).lift, p.z);
    }

    pub fn bound(e: *const Editor, p: Placement) Bounds {
        return e.boundWithReeds(p, null);
    }

    pub fn boundWithReeds(e: *const Editor, p: Placement, reeds: ?map_placement.Some) Bounds {
        if (p.kind.bridge() or !e.groundStale()) if (pick.sitedBound(p, e.builtGround())) |sited| return sited;
        var result = pick.placementBound(e.seated(p));
        result.center.y = e.swimHeight(p) orelse result.center.y;
        result.center.y += arena.DropBoulder.editorLift(&p);
        if (p.kind == .dragonfly and !e.groundStale()) {
            var perch = [_]arena.Perch{.of(p, &e.ground, .{})};
            if (reeds) |some| @import("dragonfly_perch.zig").settleOn(&perch, some, &e.ground) else e.settlePerches(&perch);
            result.center = result.center.add(perch[0].pos.subtract(perch[0].ground));
        }
        return result;
    }

    pub fn settlePerches(e: *const Editor, perches: []arena.Perch) void {
        if (perches.len == 0) return;
        for (perches) |*perch| perch.release();
        var reeds = editor_roster.each(e, .reed);
        while (reeds.next()) |reed| for (perches) |*perch| perch.offer(reed, &e.ground);
    }

    pub fn groundNow(e: *Editor) *const terrain.Ground {
        if (e.groundStale()) {
            if (e.ground_state == .lost or !e.refreshGround()) {
                e.ground.buildEditorSurface(&e.map);
                e.ground.track(&e.map);
                e.relief_edits.clear();
            }
            e.ground_state = .built;
            e.ground_edits.clear();
        }
        var smoothed = e.relief_edits.iterator();
        while (smoothed.next()) |window| e.ground.refreshRelief(&e.map.terrain, window);
        e.relief_edits.clear();
        return &e.ground;
    }

    fn refreshGround(e: *Editor) bool {
        e.roster.sync(e) catch return false;
        const landforms = e.roster.list(.landform) catch return false;
        return e.ground.refresh(&e.map, landforms, &e.ground_edits);
    }

    pub fn prospectiveCliff(e: *Editor, p: Placement) ?@import("cave.zig").Site {
        _ = e.groundNow();
        const corners = e.ground.protectCliff(p);
        defer corners.restore(&e.ground);
        return @import("cave.zig").site(p, &e.ground);
    }

    pub fn builtGround(e: *const Editor) *const terrain.Ground {
        std.debug.assert(!e.groundStale());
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

    pub fn refuse(e: *Editor, refusal: jitter.Refusal, kind: map_placement.Kind) void {
        switch (refusal) {
            .ok => {},
            .overlap => e.say("Refused: it would sit inside another object", .{}),
            .full => e.say("Refused: the map holds no more {s}", .{kindLabel(kind)}),
            .dry => e.say("Refused: {s} need water", .{kindLabel(kind)}),
            .shallow => e.say("Refused: {s} need deeper water", .{kindLabel(kind)}),
            .cliff => e.say("Place {s} at the foot of a clear cliff face", .{kindLabel(kind)}),
            .looks => e.say("Refused: the map holds {d} distinct object looks already", .{wardrobe.max_cuts}),
        }
    }

    pub const check = editor_placement.check;
    pub const checkGhost = editor_placement.checkGhost;
    pub const wetOr = editor_placement.wetOr;

    pub fn header(e: *const Editor) Header {
        return .{
            .floor_w = e.map.floor_w,
            .floor_d = e.map.floor_d,
            .start = e.map.start,
            .climate = e.map.climate,
            .options = e.map.options,
            .skybox = e.map.skybox,
        };
    }

    pub fn setHeader(e: *Editor, h: Header) !void {
        if (h.floor_w != e.map.floor_w or h.floor_d != e.map.floor_d) {
            try e.map.areas.rebuild(terrain_grid.Floor.of(h.floor_w, h.floor_d));
        }
        e.applyHeader(h);
    }

    pub fn applyHeader(e: *Editor, h: Header) void {
        if (h.floor_w != e.map.floor_w or h.floor_d != e.map.floor_d) {
            e.ground_state = .lost;
            e.floor_changed = true;
            e.ghost_needs_check = true;
        }
        e.map.floor_w = h.floor_w;
        e.map.floor_d = h.floor_d;
        e.map.start = h.start;
        e.map.climate = h.climate;
        e.map.options = h.options;
        e.map.skybox = h.skybox;
    }

    pub fn touch(e: *Editor, id: u32, kind: map_placement.Kind) void {
        e.cuts_serial +%= 1;
        e.touchGeometry(id, kind);
    }

    pub fn sameCliffCorners(before: *const Placement, after: *const Placement) bool {
        return before.kind.cliff() and after.kind.cliff() and before.x == after.x and before.z == after.z;
    }

    pub fn touchReplacement(e: *Editor, before: *const Placement, after: *const Placement) void {
        const ground = e.ground_state;
        if (before.kind != after.kind or !std.meta.eql(before.tailoring, after.tailoring)) {
            e.cuts_serial +%= 1;
            const material_only = before.sameExceptTailoring(after);
            e.recordChange(after.id, after.kind, material_only);
            if (material_only and after.kind == .ladder and ground == .built) {
                e.ground.recolorLadder(after);
                e.ground_state = .built;
            }
        } else e.touchGeometry(after.id, after.kind);
        if (sameCliffCorners(before, after)) e.ground_state = ground;
    }

    pub fn touchGeometry(e: *Editor, id: u32, kind: map_placement.Kind) void {
        e.recordChange(id, kind, false);
    }

    fn recordChange(e: *Editor, id: u32, kind: map_placement.Kind, material_only: bool) void {
        if (!material_only) e.placement_serial +%= 1;
        if (arena.PlacementCap.of(kind)) |cap| {
            if (actorOwner(cap) != null or arena.litKind(kind)) e.actor_serial +%= 1;
        }
        if (e.changes.getOrPut(gpa, id)) |entry| {
            const only_color = material_only and (!entry.found_existing or entry.value_ptr.material_only);
            entry.value_ptr.* = .{ .kind = kind, .material_only = only_color };
        } else |_| e.map_serial +%= 1;
        e.roster.touch(id);
        e.ghost_needs_check = true;
        if (kind.affectsTerrain()) e.disturbGround();
    }

    pub fn sceneRevision(e: *const Editor) editor_history.SceneRevision {
        return .{ .geometry = .{ .placements = e.placement_serial, .ground = e.ground.shape_serial }, .cuts = e.cuts_serial, .actors = e.actor_serial, .start = e.map.start };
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

    pub fn clearCells(e: *Editor) void {
        e.selected_cells.clearRetainingCapacity();
        e.selected_cells_hash = 0;
    }

    fn trackCells(e: *Editor) void {
        const cells = e.selected_cells.items;
        e.selected_cells_hash = if (cells.len == 0) 0 else std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(cells));
    }

    pub fn selectOrderedCells(e: *Editor, cells: *std.ArrayListUnmanaged(terrain.CellId)) !void {
        if (cells.items.len == 0) return;
        var a = e.selected_cells.items.len;
        var b = cells.items.len;
        if (a == 0) {
            std.mem.swap(std.ArrayListUnmanaged(terrain.CellId), cells, &e.selected_cells);
        } else {
            try e.selected_cells.resize(gpa, a + b);
            const all = e.selected_cells.items;
            var start = all.len;
            while (b > 0) {
                const next = if (a == 0) cells.items[b - 1] else @max(all[a - 1], cells.items[b - 1]);
                if (a > 0 and all[a - 1] == next) a -= 1;
                if (cells.items[b - 1] == next) b -= 1;
                start -= 1;
                all[start] = next;
            }
            if (start > a) {
                std.mem.copyForwards(terrain.CellId, all[a..], all[start..]);
                e.selected_cells.shrinkRetainingCapacity(all.len - (start - a));
            }
        }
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

    pub fn selectsObjects(e: *const Editor) bool {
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

    pub const editedRecords = editor_transactions.editedRecords;
    pub const snapshotRecords = editor_transactions.snapshot;
    pub const placementOrder = editor_transactions.placementOrder;
    pub const replacePresent = editor_transactions.replacePresent;
    pub const pruneSelection = editor_transactions.pruneSelection;
    pub const applyRecords = editor_transactions.applyRecords;
    pub const removePlacements = editor_transactions.removePlacements;
    pub const commit = editor_transactions.commit;
    pub const commitReserved = editor_transactions.commitReserved;
    pub const reserveEdit = editor_transactions.reserveEdit;
    pub const recordEdit = editor_transactions.recordEdit;
    pub const strandedEdits = editor_transactions.strandedEdits;
    pub const undo = editor_transactions.undo;

    pub const replaceScript = editor_references.replaceScript;
    pub const editArea = editor_references.editArea;
    pub const reshapeAreas = editor_references.reshapeAreas;

    pub const redo = editor_transactions.redo;
    pub const stepHistory = editor_transactions.stepHistory;
    pub const canUndo = editor_transactions.canUndo;
    pub const canRedo = editor_transactions.canRedo;

    pub const setTerrain = editor_stroke.setTerrain;
    pub const setCell = editor_stroke.setCell;
    pub const followCell = editor_stroke.followCell;
    pub const beginStroke = editor_stroke.beginStroke;
    pub const beginStrokeAs = editor_stroke.beginStrokeAs;
    pub const pour = editor_stroke.pour;
    pub const paint = editor_stroke.paint;
    pub const paintStamps = editor_stroke.paintStamps;
    pub const paintPoint = editor_stroke.paintPoint;
    pub const erasable = editor_stroke.erasable;
    pub const eraseStamps = editor_stroke.eraseStamps;
    pub const paintHeight = editor_stroke.paintHeight;
    pub const paintLayer = editor_stroke.paintLayer;
    pub const cancelStroke = editor_stroke.cancelStroke;
    pub const endStroke = editor_stroke.endStroke;

    pub const changeLooks = editor_transactions.changeLooks;
    pub const bankLooks = editor_transactions.bankLooks;

    pub const place = editor_placement.place;
    pub const appendPlacement = editor_placement.appendPlacement;
    pub const Appending = editor_placement.Appending;
    pub const selectAppended = editor_placement.selectAppended;

    pub const deleteSelection = editor_clipboard.deleteSelection;
    pub const restoreDeleted = editor_clipboard.restoreDeleted;
    pub const copySelection = editor_clipboard.copySelection;
    pub const clearCopiedNames = editor_clipboard.clearCopiedNames;
    pub const unusedBossKey = editor_clipboard.unusedBossKey;
    pub const relinkCopies = editor_clipboard.relinkCopies;
    pub const canPaste = editor_clipboard.canPaste;
    pub const pasteAt = editor_clipboard.pasteAt;
    pub const GroupEdit = editor_clipboard.GroupEdit;
    pub const group_turn = editor_clipboard.group_turn;
    pub const group_scale = editor_clipboard.group_scale;
    pub const group_shift = editor_clipboard.group_shift;
    pub const transformGroup = editor_clipboard.transformGroup;
    pub const duplicateSelection = editor_clipboard.duplicateSelection;
    pub const rerollSelection = editor_clipboard.rerollSelection;

    pub const changeSelected = editor_placement.changeSelected;

    pub const setBoss = editor_references.setBoss;
    pub const editCrystalName = editor_references.editCrystalName;
    pub const DoorEdit = editor_references.DoorEdit;
    pub const editDoor = editor_references.editDoor;
    pub const targetsLocalDoor = editor_references.targetsLocalDoor;
    pub const danglingLocalLink = editor_references.danglingLocalLink;
    pub const retargetDoor = editor_references.retargetDoor;
    pub const scriptBeforeLocationEdit = editor_references.scriptBeforeLocationEdit;
    pub const renameScriptLocation = editor_references.renameScriptLocation;
    pub const localDestination = editor_references.localDestination;
    pub const editLocationName = editor_references.editLocationName;

    pub const beginGesture = editor_transactions.beginGesture;
    pub const reshapeLocation = editor_transactions.reshapeLocation;
    pub const beginPlacementDrag = editor_transactions.beginPlacementDrag;
    pub const dragSelection = editor_transactions.dragSelection;
    pub const openGesture = editor_transactions.openGesture;
    pub const continuesGesture = editor_transactions.continuesGesture;
    pub const endGestureOf = editor_transactions.endGestureOf;
    pub const finishPlacementGesture = editor_transactions.finishPlacementGesture;
    pub const endGesture = editor_transactions.endGesture;
    pub const cancelGesture = editor_transactions.cancelGesture;

    pub const menu = editor_commands.menu;
    pub const perform = editor_commands.perform;

    pub const setLoot = editor_placement.setLoot;
    pub const stepStyle = editor_placement.stepStyle;
    pub const tailoredAs = editor_placement.tailoredAs;
    pub const leadModel = editor_placement.leadModel;
    pub const tailor = editor_placement.tailor;
    pub const looksFit = editor_placement.looksFit;
    pub const untailor = editor_placement.untailor;

    pub fn placeStart(e: *Editor, x: f32, z: f32) !void {
        e.deselect();
        try e.selection.append(gpa, start_id);
        try e.beginGesture();
        e.moveStart(x, z);
        try e.endGesture();
    }

    pub fn selectionCenter(e: *const Editor) ?V {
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
        return if (e.groundStale()) v(start.x, 0, start.z) else e.ground.startPosition(start);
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

    pub const startStandIn = editor_placement.startStandIn;
    pub const placementOf = editor_placement.placementOf;
    pub const setField = editor_placement.setField;
    pub const applyStandIn = editor_placement.applyStandIn;
    pub const moveStart = editor_placement.moveStart;
    pub const editSelection = editor_placement.editSelection;
    pub const editFields = editor_placement.editFields;
    pub const armedKind = editor_placement.armedKind;
    pub const rollGhost = editor_placement.rollGhost;
    pub const orient = editor_placement.orient;
    pub const placeGhost = editor_placement.placeGhost;

    pub const floorHeader = editor_files.floorHeader;
    pub const setSkybox = editor_files.setSkybox;
    pub const objectsFitFloor = editor_files.objectsFitFloor;
    pub const fitsFloor = editor_files.fitsFloor;
    pub const setFloor = editor_files.setFloor;
    pub const reset = editor_files.reset;
    pub const setName = editor_files.setName;
    pub const rebaseName = editor_files.rebaseName;
    pub const setMapTitle = editor_files.setMapTitle;
    pub const newMap = editor_files.newMap;
    pub const open = editor_files.open;
    pub const openChecked = editor_files.openChecked;
    pub const rememberDoorNames = editor_files.rememberDoorNames;
    pub const renamedDoors = editor_files.renamedDoors;
    pub const canRenameFile = editor_files.canRenameFile;
    pub const renameFile = editor_files.renameFile;
    pub const save = editor_files.save;
    pub const saveAs = editor_files.saveAs;
    pub const copyForFilename = editor_files.copyForFilename;
    pub const markSaved = editor_files.markSaved;
};

pub const DetailRows = editor_commands.DetailRows;
pub const Action = editor_commands.Action;
pub const bossCandidate = editor_commands.bossCandidate;
pub const firstOfKind = editor_commands.firstOfKind;
pub const kind_label_max = editor_commands.kind_label_max;
pub const kindLabel = editor_commands.kindLabel;
pub const extras = editor_commands.extras;
pub const Menu = editor_commands.Menu;

pub const settle_seconds: f32 = 0.4;
pub const untitled_area = "Untitled area";
pub const message_seconds: f32 = 3;
pub const message_fade = @import("vision.zig").TerrainFade.seconds;
