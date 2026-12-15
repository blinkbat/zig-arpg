const std = @import("std");
const scripting = @import("script.zig");
const rl = @import("raylib");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const gen = @import("generation.zig");
const terrain = arena.terrain;
const wardrobe = @import("wardrobe.zig");
const sim = @import("game.zig");
const pick = @import("pick.zig");
const ui = @import("editor_ui.zig");
const Key = @import("editor_input.zig").Key;
const World = world.World;
const Placement = world.Placement;
const Kind = world.Kind;
const V = rl.Vector3;
const v = V.init;
const gpa = world.gpa;

// The start marker is selected and dragged like an object; never a placement's id.
pub const start_id: u32 = std.math.maxInt(u32);
pub const start_marker = struct {
    pub const pick_radius: f32 = 0.7;
    pub const ring_radius: f32 = 0.55;
    pub const facing_length: f32 = 0.9;
};
const message_prose_capacity = 64;
pub const message_capacity = map_files.dir_name.len + 1 + map_files.max_name + map_files.extension.len + message_prose_capacity;

pub const Record = struct { id: u32, placement: ?Placement };

// Pairs `present` with the same slots holding nothing, as the add of `present`; owns `present` even on failure.
fn appearing(present: []Record) !Entry {
    const empty = gpa.alloc(Record, present.len) catch |err| {
        gpa.free(present);
        return err;
    };
    for (present, empty) |r, *o| o.* = .{ .id = r.id, .placement = null };
    return .{ .before = empty, .after = present };
}
pub const Header = struct { floor_w: f32, floor_d: f32, start: world.Start };
pub const PlacementRevision = struct { placements: u64, ground: u64 };
pub const SceneRevision = struct { geometry: PlacementRevision, actors: u64, start: world.Start };
pub const ActorOwner = enum { view, game };

pub fn actorOwner(cap: arena.PlacementCap) ?ActorOwner {
    return switch (cap) {
        .gates, .braziers, .spawns, .bridges, .fireflies => .view,
        .items, .chests, .crystals, .birds, .rats, .schools, .caves => .game,
        .ramps, .ladders, .trees, .ruins, .props, .locations => null,
    };
}
pub const LookChange = struct { before: wardrobe.Looks, after: wardrobe.Looks };
pub const CellEdit = struct { index: terrain.CellId, layer: terrain.Grid.Layer, before: i8, after: i8 };

const Stroke = struct {
    before: *terrain.Grid,
    rows: std.EnumArray(terrain.Grid.Layer, std.StaticBitSet(terrain.side)) = .initFill(.initEmpty()),

    fn remember(s: *Stroke, grid: *const terrain.Grid, layer: terrain.Grid.Layer, j: usize) void {
        const rows = s.rows.getPtr(layer);
        if (rows.isSet(j)) return;
        switch (layer) {
            inline else => |l| @memcpy(terrain.row(&@field(s.before, @tagName(l)), j), terrain.row(&@field(grid, @tagName(l)), j)),
        }
        rows.set(j);
    }
};

pub const Entry = struct {
    before: []Record = &.{},
    after: []Record = &.{},
    header_before: ?Header = null,
    header_after: ?Header = null,
    title: ?struct { before: world.Name, after: world.Name } = null,
    looks: ?LookChange = null,
    terrain: ?[]CellEdit = null,
    script: ?scripting.Script = null,
    areas: ?world.area_map.Set = null,
    before_revision: u64 = 0,
    after_revision: u64 = 0,

    fn touchesMap(e: Entry) bool {
        return e.touchesGeometry() or e.title != null or e.script != null or e.areas != null;
    }

    fn touchesGeometry(e: Entry) bool {
        return e.before.len > 0 or e.after.len > 0 or e.header_before != null or e.header_after != null or e.terrain != null;
    }

    fn deinit(e: Entry) void {
        gpa.free(e.before);
        gpa.free(e.after);
        if (e.terrain) |t| gpa.free(t);
        if (e.script) |s| {
            var stored = s;
            stored.deinit();
        }
        if (e.areas) |s| {
            var stored = s;
            stored.deinit();
        }
    }
};

pub const History = struct {
    entries: std.ArrayListUnmanaged(Entry) = .{},
    cursor: usize = 0,
    map_revision: u64 = 0,
    latest_revision: u64 = 0,
    saved_revision: ?u64 = 0,
    const limit = 512;

    pub fn deinit(h: *History) void {
        for (h.entries.items) |e| e.deinit();
        h.entries.deinit(gpa);
        h.* = .{};
    }

    fn push(h: *History, e: Entry) !void {
        try h.reserve();
        h.pushAssumeCapacity(e);
    }

    fn reserve(h: *History) !void {
        try h.entries.ensureTotalCapacity(gpa, @min(h.cursor + 1, limit));
    }

    fn pushAssumeCapacity(h: *History, e: Entry) void {
        for (h.entries.items[h.cursor..]) |old| old.deinit();
        h.entries.shrinkRetainingCapacity(h.cursor);
        if (h.entries.items.len == limit) {
            h.entries.items[0].deinit();
            _ = h.entries.orderedRemove(0);
        }
        var entry = e;
        if (e.touchesMap()) {
            entry.before_revision = h.map_revision;
            entry.after_revision = h.latest_revision + 1;
        }
        h.entries.appendAssumeCapacity(entry);
        if (e.touchesMap()) {
            h.latest_revision = entry.after_revision;
            h.map_revision = entry.after_revision;
        }
        h.cursor = h.entries.items.len;
    }
};

pub const Armed = union(enum) {
    none,
    kind: Kind,
    start,
    floor,
    ground,
    water,
    murkwater,
    shallows,
    murk_shallows,
    cover: terrain.Cover,
    area_border,

    pub fn paints(a: Armed) bool {
        return a.brushes() or a.waterKind() != null;
    }

    pub fn waterKind(a: Armed) ?terrain.WaterKind {
        return switch (a) {
            .water => .clear,
            .murkwater => .murkwater,
            else => null,
        };
    }

    pub fn brushes(a: Armed) bool {
        return a == .ground or a == .cover or a.shallowKind() != null;
    }

    pub fn shallowKind(a: Armed) ?terrain.WaterKind {
        return switch (a) {
            .shallows => .clear,
            .murk_shallows => .murkwater,
            else => null,
        };
    }

    pub fn drivesPanel(a: Armed) bool {
        return a == .floor or a == .area_border or a.paints();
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
        round, square, diamond,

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

    const play_angles = calc.yawPitch(v(-sim.view_offset.x, -sim.view_offset.y, -sim.view_offset.z));
    const play_dist = @sqrt(sim.view_offset.x * sim.view_offset.x + sim.view_offset.y * sim.view_offset.y + sim.view_offset.z * sim.view_offset.z);
    pub const min_pitch: f32 = -1.45;
    pub const zoom_step: f32 = 0.12;
    // Shallower than this, the orthographic near plane cuts the ground off the bottom of the view.
    pub const max_pitch: f32 = -0.3;
    const min_dist: f32 = 2;
    const max_dist: f32 = 120;
    const look_per_pixel: f32 = 0.008;
    const pan_speed: f32 = 1.2;

    pub fn eye(o: Orbit) V {
        return o.target.subtract(calc.heading(o.yaw, o.pitch).scale(o.dist));
    }

    pub fn camera(o: Orbit) rl.Camera3D {
        return .{ .position = o.eye(), .target = o.target, .up = v(0, 1, 0), .fovy = sim.view_height * o.dist / play_dist, .projection = .orthographic };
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
    saved: ?struct { records: []Record, header: Header } = null,

    fn headerMoved(g: Gesture, e: *const Editor) bool {
        return !std.meta.eql(g.header_before, e.header());
    }

    fn differs(g: Gesture, e: *const Editor) bool {
        return g.headerMoved(e) or !recordsMatch(g.before, e);
    }

    fn recordsMatch(records: []const Record, e: *const Editor) bool {
        for (records) |r| if (!std.meta.eql(r.placement, e.map.at(r.id))) return false;
        return true;
    }

    fn freeSaved(g: Gesture) void {
        if (g.saved) |s| gpa.free(s.records);
    }
};

pub const Field = enum {
    yaw,
    lean,
    lean_dir,
    scale,
    lift,
    seed,
    w,
    d,
    top,
    missing,
    spawn_time,

    pub fn label(f: Field, kind: ?Kind) [:0]const u8 {
        if (kind != null and kind.? == .ramp) switch (f) {
            .w => return "Half run",
            .d => return "Half width",
            else => {},
        };
        if (kind != null and kind.?.fullExtent()) switch (f) {
            .w => return "Length",
            .d => return "Width",
            else => {},
        };
        return switch (f) {
            .yaw, .lean, .scale, .lift, .seed => ui.tagTitle(f),
            .lean_dir => "Lean direction",
            .w => "Half length",
            .d => "Half thickness",
            .top => "Height",
            .missing => "Missing stones",
            .spawn_time => "Spawn time",
        };
    }

    pub fn range(f: Field, kind: ?Kind) ui.Range {
        return switch (f) {
            .yaw, .lean_dir => .{ .lo = 0, .hi = 360, .step = 1 },
            .scale => .{ .lo = world.min_scale, .hi = world.max_scale, .step = 0.01 },
            .seed => .{ .lo = 0, .hi = seed_span - 1, .step = 1 },
            .lean => bounded(kind, f, 0.5),
            .missing => bounded(kind, f, 1),
            .spawn_time => .{ .lo = 0, .hi = @floatFromInt(std.enums.values(world.SpawnTime).len - 1), .step = 1 },
            .lift, .w, .d, .top => bounded(kind, f, 0.01),
        };
    }

    fn bounded(kind: ?Kind, f: Field, step: f32) ui.Range {
        const r = world.limits(kind.?, f.saved().?).?;
        return .{ .lo = r[0], .hi = r[1], .step = step };
    }

    // The seed gauge edits only the seed's low bits.
    const seed_span = 1 << 16;

    fn saved(f: Field) ?world.Field {
        return world.sameTag(world.Field, f);
    }

    fn forSaved(f: world.Field) ?Field {
        return switch (f) {
            .mirror, .item, .destination, .door_name, .target_door, .location_name, .roll_to, .fell_from_far => null,
            inline else => |tag| @field(Field, @tagName(tag)),
        };
    }

    fn float(f: Field, p: *Placement) ?*f32 {
        return switch (f) {
            .yaw => &p.yaw,
            .scale => &p.scale,
            else => world.floatOf(p, f.saved() orelse return null),
        };
    }

    pub fn get(f: Field, p: Placement) f32 {
        return switch (f) {
            .yaw => @mod(p.yaw, 360),
            .lean_dir => @mod(p.lean_dir, 360),
            .scale => p.scale,
            .seed => @floatFromInt(p.seed % seed_span),
            .spawn_time => @floatFromInt(@intFromEnum(p.spawnTime())),
            else => world.numberOf(p, f.saved().?),
        };
    }

    // `Editor.editFields` wraps and clamps the float fields afterwards.
    pub fn shift(f: Field, p: *Placement, delta: f32) void {
        switch (f) {
            .yaw, .lean_dir => f.float(p).?.* = @mod(f.get(p.*) + delta, 360),
            .seed => p.seed = (p.seed - p.seed % seed_span) + @as(u64, @intFromFloat(@mod(@as(f32, @floatFromInt(p.seed % seed_span)) + delta, seed_span))),
            .missing => world.setNumber(p, .missing, f.range(p.kind).clamp(f.get(p.*) + delta)),
            .spawn_time => p.spawn_time = @enumFromInt(@as(usize, @intFromFloat(f.range(p.kind).clamp(f.get(p.*) + delta)))),
            else => f.float(p).?.* += delta,
        }
    }
};

pub fn listed(fields: []const Field, f: Field) bool {
    return std.mem.indexOfScalar(Field, fields, f) != null;
}

pub const FieldShift = struct {
    field: Field,
    delta: f32,

    pub fn apply(s: FieldShift, p: *Placement, fields: []const Field) void {
        if (listed(fields, s.field)) s.field.shift(p, s.delta);
    }
};

// Row order is the panel's; the set must match what the kind saves (`world.fieldsOf`) and bakes.
pub fn kindFields(kind: Kind) []const Field {
    return switch (kind) {
        inline else => |k| comptime ordered: {
            @setEvalBranchQuota(10_000);
            var shown = std.EnumSet(Field).initEmpty();
            if (k.turns()) shown.insert(.yaw);
            if (k.resizable()) shown.insert(.scale);
            for (world.fieldsOf(k)) |saved| {
                if (Field.forSaved(saved)) |field| shown.insert(field);
            }
            var rows: []const Field = &.{};
            for (std.enums.values(Field)) |field| {
                if (shown.contains(field)) rows = rows ++ .{field};
            }
            break :ordered rows;
        },
    };
}

pub const start_fields = [_]Field{.yaw};

test "each kind's gauges are exactly the fields it saves, turns and scales" {
    for (std.enums.values(Kind)) |kind| {
        const rows = kindFields(kind);
        try std.testing.expectEqual(kind.turns(), listed(rows, .yaw));
        try std.testing.expectEqual(kind.resizable(), listed(rows, .scale));
        var saved: usize = 0;
        for (world.fieldsOf(kind)) |f| {
            const field = Field.forSaved(f) orelse continue;
            saved += 1;
            try std.testing.expect(listed(rows, field));
        }
        try std.testing.expectEqual(rows.len, saved + @intFromBool(kind.turns()) + @intFromBool(kind.resizable()));
    }
}

test "cliff entrances snap, save a destination and undo destination changes" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -5, 5, -5, 0, 1);
    e.arm(.{ .kind = .vine_cave });
    e.rollGhost(0, 3);
    try testing.expectEqual(jitter.Refusal.cliff, e.ghost_state);
    e.rollGhost(0, 0.25);
    try testing.expectEqual(@as(f32, 180), e.ghost.?.yaw);
    const id = (try e.placeGhost()).?;
    e.select(id, false);
    try e.editDoor(id, .{ .name = "entrance" });
    try e.editDoor(id, .{ .link = .{ .map = world.terrain_fixture, .door = "other_end" } });
    try testing.expectEqualStrings(world.terrain_fixture, e.map.get(id).?.destination.constSlice());
    const data = try e.map.text();
    defer gpa.free(data);
    var reopened = try world.parse(data);
    defer reopened.deinit();
    try testing.expectEqualStrings("entrance", reopened.placements.items[0].door_name.constSlice());
    try testing.expectEqualStrings("other_end", reopened.placements.items[0].target_door.constSlice());
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 0), e.map.get(id).?.destination.len);
    _ = try e.redo();
    try testing.expectEqualStrings(world.terrain_fixture, e.map.get(id).?.destination.constSlice());
}

test "a group rotation keeps cliff entrances facing their cliff" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -5, 5, -5, 0, 1);
    e.arm(.{ .kind = .vine_cave });
    e.rollGhost(-0.75, 0.25);
    const left = (try e.placeGhost()).?;
    e.arm(.{ .kind = .vine_cave });
    e.rollGhost(0.75, 0.25);
    const right = (try e.placeGhost()).?;
    e.select(left, false);
    e.select(right, true);
    const before = e.map.get(left).?.*;
    try e.transformGroup(.rotate, true);
    try testing.expect(e.map.get(left).?.z != before.z);
    try testing.expectEqual(@as(f32, 180), e.map.get(left).?.yaw);
    try testing.expectEqual(@as(f32, 180), e.map.get(right).?.yaw);
}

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

pub const Editor = struct {
    map: World = .{},
    name: world.Name = world.no_name,
    new_name: bool = false,
    saved_doors: std.BoundedArray(SavedDoor, arena.PlacementCap.limit(.caves)) = .{},
    store: world.Store = .{ .root = null },
    dirty: bool = false,
    history: History = .{},
    pending_looks: ?LookChange = null,
    selection: std.ArrayListUnmanaged(u32) = .{},
    clipboard: std.ArrayListUnmanaged(Placement) = .{},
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
    // Ids whose geometry or transform changed since the view last looked; the view keeps them live until its next bake.
    changes: std.AutoArrayHashMapUnmanaged(u32, world.Kind) = .{},
    placement_serial: u64 = 0,
    actor_serial: u64 = 0,
    cuts_serial: u64 = 0,
    floor_changed: bool = false,
    message: std.BoundedArray(u8, message_capacity) = .{},
    message_time: f32 = 0,
    brush: Brush = .{},
    ground: terrain.Ground = undefined,
    ground_stale: bool = true,
    stroke: ?Stroke = null,
    stroke_buffer: ?*terrain.Grid = null,
    // Bumped whenever `reset` swaps in another map, so the view drops everything it built from the last one.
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
        e.clipboard.deinit(gpa);
        e.changes.deinit(gpa);
        e.footing.deinit(gpa);
        e.ghost_footing.deinit(gpa);
        e.dropPending();
    }

    fn dropPending(e: *Editor) void {
        if (e.gesture) |g| {
            gpa.free(g.before);
            g.freeSaved();
        }
        e.gesture = null;
        e.stroke = null;
        if (e.stroke_buffer) |buffer| gpa.destroy(buffer);
        e.stroke_buffer = null;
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
        if (id == start_id) return &start_fields;
        return kindFields((e.map.at(id) orelse return &.{}).kind);
    }

    fn fishHeight(e: *const Editor, p: Placement) ?f32 {
        if (p.kind != .fish or e.ground_stale) return null;
        return @import("fish.zig").schoolHeight(&e.ground, p.x, p.z);
    }

    pub fn groundPoint(e: *const Editor, p: Placement) V {
        return v(p.x, e.fishHeight(p) orelse arena.floor_y + e.seated(p).lift, p.z);
    }

    const cave_pick_out: f32 = 0.16;
    const cave_pick_radius: f32 = 0.78;

    pub fn bound(e: *const Editor, p: Placement) pick.Bound {
        if (p.kind.bridge()) {
            const span = e.bridgeLayout(p);
            const mid = span.deck(0, 0.5);
            return .{ .center = v(mid.x, mid.y + arena.floor_y, mid.z), .radius = span.run / 2 };
        }
        if (p.kind.cliff() and !e.ground_stale) if (@import("cave.zig").site(p, &e.ground)) |at| {
            return .{ .center = at.point(0, arena.floor_y + @import("cave.zig").height / 2, cave_pick_out), .radius = @max(at.half, cave_pick_radius) };
        };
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
        const len = (std.fmt.bufPrint(&e.message.buffer, fmt, args) catch e.message.buffer[0..]).len;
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
        }
    }

    pub fn check(e: *Editor, p: Placement, ignore: []const u32) jitter.Refusal {
        return e.wetOr(p, jitter.check(&e.map, p, ignore));
    }

    fn checkAmong(e: *Editor, standing: *const jitter.Standing, p: Placement) jitter.Refusal {
        return e.wetOr(p, standing.check(p));
    }

    fn checkGhost(e: *Editor, p: Placement) jitter.Refusal {
        const of = FootingOf.of(e);
        if (e.ghost_footing_of == null or !std.meta.eql(e.ghost_footing_of.?, of)) {
            e.ghost_footing_of = null;
            e.ghost_footing.refill(gpa, &e.map, &.{}) catch return e.check(p, &.{});
            e.ghost_footing_of = of;
        }
        return e.checkAmong(&e.ghost_footing, p);
    }

    // The selection's surroundings, built on the first edit that moves a footprint and shared by the rest.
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
        if (p.kind.aquatic() and !e.groundNow().wet(p.x, p.z)) return .dry;
        if (p.kind.cliff() and e.prospectiveCliff(p) == null) return .cliff;
        return refusal;
    }

    pub fn header(e: *const Editor) Header {
        return .{ .floor_w = e.map.floor_w, .floor_d = e.map.floor_d, .start = e.map.start };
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
    }

    fn touch(e: *Editor, id: u32, kind: world.Kind) void {
        e.cuts_serial +%= 1;
        e.touchGeometry(id, kind);
    }

    pub fn touchGeometry(e: *Editor, id: u32, kind: world.Kind) void {
        e.placement_serial +%= 1;
        if (arena.PlacementCap.of(kind)) |cap| {
            if (actorOwner(cap) != null) e.actor_serial +%= 1;
        }
        e.changes.put(gpa, id, kind) catch {
            e.map_serial +%= 1;
        };
        e.ghost_needs_check = true;
        if (kind.affectsTerrain()) e.ground_stale = true;
    }

    pub fn sceneRevision(e: *const Editor) SceneRevision {
        return .{ .geometry = .{ .placements = e.placement_serial, .ground = e.ground.serial }, .actors = e.actor_serial, .start = e.map.start };
    }

    pub fn selected(e: *const Editor, id: u32) bool {
        return std.mem.indexOfScalar(u32, e.selection.items, id) != null;
    }

    pub fn select(e: *Editor, id: u32, add: bool) void {
        if (!add) e.selection.clearRetainingCapacity();
        if (std.mem.indexOfScalar(u32, e.selection.items, id)) |i| {
            if (add) _ = e.selection.orderedRemove(i);
            return;
        }
        e.appendToSelection(id) catch {};
    }

    pub fn appendToSelection(e: *Editor, id: u32) !void {
        try e.selection.append(gpa, id);
    }

    pub fn deselect(e: *Editor) void {
        e.selection.clearRetainingCapacity();
    }

    pub fn arm(e: *Editor, armed: Armed) void {
        e.armed = armed;
        e.ghost = null;
        if (armed.drivesPanel()) e.deselect();
    }

    fn snapshot(e: *Editor, ids: []const u32) ![]Record {
        const records = try gpa.alloc(Record, ids.len);
        for (ids, records) |id, *r| r.* = e.record(id);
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

    fn resnapshot(e: *const Editor, original: []const Record) ![]Record {
        const records = try gpa.alloc(Record, original.len);
        for (original, records) |old, *r| r.* = e.record(old.id);
        return records;
    }

    fn placementOrder(_: void, a: Placement, b: Placement) bool {
        return a.id < b.id;
    }

    fn replacePresent(e: *Editor, records: []const Record) void {
        for (records) |r| {
            const p = r.placement orelse continue;
            const slot = e.map.get(r.id) orelse continue;
            slot.* = p;
            e.touch(r.id, p.kind);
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

    // Placements stay sorted by id, so removals compact in one pass and returns merge in one pass.
    fn applyRecords(e: *Editor, records: []const Record, prune_selection: bool) !void {
        var gone = std.AutoHashMapUnmanaged(u32, void){};
        defer gone.deinit(gpa);
        var returning = std.ArrayListUnmanaged(Placement){};
        defer returning.deinit(gpa);
        for (records) |r| {
            if (r.id == start_id) continue;
            const index = e.map.indexOf(r.id);
            if (r.placement) |p| {
                if (index == null) try returning.append(gpa, p);
            } else if (index != null) try gone.put(gpa, r.id, {});
        }
        const list = &e.map.placements;
        try list.ensureTotalCapacity(gpa, list.items.len - gone.count() + returning.items.len);
        e.replacePresent(records);
        if (gone.count() > 0) {
            const items = e.map.placements.items;
            var kept: usize = 0;
            for (items) |p| {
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

    // Water the ground no longer holds dries in the same undo step as the change that broke its basin.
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
        if (world.area_map.Set.validTitle(name) and !world.sameLabel(name, new_title) and e.map.namedLocation(name) == null) return e.map.name;
        const untitled = "Untitled area";
        if (!world.sameLabel(new_title, untitled) and e.map.namedLocation(untitled) == null) return world.boundedName(untitled);
        var number: usize = 2;
        while (true) : (number += 1) {
            var buf: [world.name_capacity]u8 = undefined;
            const candidate = std.fmt.bufPrint(&buf, "{s} {d}", .{ untitled, number }) catch unreachable;
            if (!world.sameLabel(new_title, candidate) and e.map.namedLocation(candidate) == null) return world.boundedName(candidate);
        }
    }

    pub fn editArea(e: *Editor, edit: AreaEdit, title: world.Name) !void {
        const name = title.constSlice();
        const areas = &e.map.areas;
        if (!world.area_map.Set.validTitle(name)) return error.InvalidAreaTitle;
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
        e.recordEdit(.{ .areas = areas.*, .script = script_before });
        areas.* = next;
        if (script_before != null) e.renameScriptLocation(old_title.constSlice(), scripting.LocationName.fromSlice(name) catch unreachable);
    }

    pub fn redo(e: *Editor) !?LookChange {
        return e.step(true);
    }

    pub fn stepHistory(e: *Editor, undo_pressed: bool, redo_pressed: bool) !?wardrobe.Looks {
        if (undo_pressed) if (try e.undo()) |l| return l.after;
        if (redo_pressed) if (try e.redo()) |l| return l.after;
        return null;
    }

    fn step(e: *Editor, forward: bool) !?LookChange {
        try e.bankLooks();
        if (e.gesture != null or e.stroke != null or e.history.cursor == (if (forward) e.history.entries.items.len else 0)) return null;
        const index = if (forward) e.history.cursor else e.history.cursor - 1;
        const entry = &e.history.entries.items[index];
        try e.applyRecords(if (forward) entry.after else entry.before, true);
        e.history.cursor = if (forward) index + 1 else index;
        if (if (forward) entry.header_after else entry.header_before) |h| e.setHeader(h) catch unreachable;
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

    // Undo walks the edits backwards, so a cell edited twice in one step ends where it began.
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
        try e.endStroke();
        if (e.armed.shallowKind() != null) _ = e.groundNow();
        if (e.stroke_buffer == null) e.stroke_buffer = try gpa.create(terrain.Grid);
        e.stroke = .{ .before = e.stroke_buffer.? };
    }

    pub fn pour(e: *Editor, x: f32, z: f32, kind: ?terrain.WaterKind) !void {
        if (!e.map.floor().contains(x, z)) return;
        const ground = e.groundNow();
        if (ground.shallowsAt(x, z) != null) return;
        if (ground.waterKindAt(x, z) == kind) {
            if (kind != null) try e.endStroke();
            return;
        }
        try e.beginStroke();
        e.stroke.?.before.water = e.map.terrain.water;
        e.stroke.?.rows.set(.water, .initFull());
        const g = e.groundNow();
        if (if (kind) |water| g.fillAt(&e.map.terrain, x, z, water) else g.drain(&e.map.terrain, g.surfaceCell(x, z).?)) {
            e.ground_stale = true;
        } else if (kind != null) e.say("Refused: no basin here holds water", .{});
        try e.endStroke();
    }

    pub fn paint(e: *Editor, x: f32, z: f32, erase: bool) void {
        switch (e.armed) {
            .cover => |cover| e.paintLayer(.cover, @intFromEnum(if (erase) terrain.Cover.base else cover), x, z, erase),
            .shallows, .murk_shallows => e.paintLayer(.water, if (erase) terrain.dry else e.armed.shallowKind().?.storeShallow(), x, z, erase),
            else => e.paintHeight(x, z, erase),
        }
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

    pub fn endStroke(e: *Editor) !void {
        const stroke = e.stroke orelse return;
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
        if (edits.items.len != 0) try e.commit(.{ .terrain = try edits.toOwnedSlice(gpa) });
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
            try e.reserveEdit();
            const added = e.map.placements.items[a.first..];
            const records = try gpa.alloc(Record, added.len);
            for (records, added) |*saved, p| saved.* = .{ .id = p.id, .placement = p };
            var edit = try appearing(records);
            errdefer edit.deinit();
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
        if (locations.items.len != 0 or doors.items.len != 0) for (e.map.placements.items) |*p| {
            if (e.selected(p.id)) continue;
            const linked = if (p.isDropBoulder()) link: {
                for (locations.items) |*name| {
                    if (world.sameLabel(p.location_name.constSlice(), name.constSlice())) break :link true;
                }
                break :link false;
            } else link: {
                for (doors.items) |*name| if (e.targetsLocalDoor(p, name.constSlice())) break :link true;
                break :link false;
            };
            if (linked) try ids.append(gpa, p.id);
        };
        var removal = try e.editedRecords(ids.items);
        errdefer removal.deinit();
        for (removal.after[0..deleting]) |*change| change.placement = null;
        for (removal.after[deleting..]) |*change| {
            const p = &change.placement.?;
            if (p.isDropBoulder()) p.location_name = world.no_name else retargetDoor(p, world.no_name);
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
        for (e.selection.items) |id| {
            if (e.map.at(id) != null) break;
        } else return;
        try e.clipboard.ensureTotalCapacity(gpa, e.selection.items.len);
        e.clipboard.clearRetainingCapacity();
        var center = v(0, 0, 0);
        for (e.selection.items) |id| {
            const p = e.map.at(id) orelse continue;
            e.clipboard.appendAssumeCapacity(p);
            center.x += p.x;
            center.z += p.z;
        }
        if (e.clipboard.items.len == 0) return;
        const count: f32 = @floatFromInt(e.clipboard.items.len);
        for (e.clipboard.items) |*p| {
            p.id = world.unplaced_id;
            p.x -= center.x / count;
            p.z -= center.z / count;
        }
        e.clipboard_map = e.name;
        e.say("Copied {d}", .{e.clipboard.items.len});
    }

    fn clearCopiedNames(e: *const Editor, p: *Placement) void {
        if (e.map.namedDoor(p.door_name.constSlice()) != null) p.door_name = world.no_name;
        if (p.kind == .location and e.map.hasLocation(p.location_name.constSlice())) p.location_name = world.no_name;
    }

    pub fn pasteAt(e: *Editor, at: V) !void {
        if (e.clipboard.items.len == 0) return;
        try e.selection.ensureTotalCapacity(gpa, e.clipboard.items.len);
        var appending = Appending.begin(e);
        defer appending.end(e);
        var standing = try jitter.Standing.init(gpa, &e.map, &.{});
        defer standing.deinit(gpa);
        for (e.clipboard.items) |source| {
            var p = source;
            e.clearCopiedNames(&p);
            p.x += at.x;
            p.z += at.z;
            if (!e.map.floor().contains(p.x, p.z)) return e.say("Paste would cross the map edge", .{});
            const refusal = standing.check(p);
            if (refusal != .ok) return e.refuse(refusal, p.kind);
            _ = try e.appendPlacement(p);
            standing.census.add(p.kind);
        }
        for (e.map.placements.items[appending.first..]) |p| {
            if (p.isDropBoulder() and e.map.namedLocation(p.location_name.constSlice()) == null) {
                return e.say("Paste the boulder with its named location", .{});
            }
            const refusal = e.wetOr(p, .ok);
            if (refusal != .ok) return e.refuse(refusal, p.kind);
        }
        if (!e.looksFit()) return e.say(too_many_looks, .{wardrobe.max_cuts});
        try appending.commit(e);
        e.selectAppended(appending.first);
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
                .w, .d, .top => world.floatOf(p, f).?.* *= scale,
                .lean, .lean_dir, .lift, .seed, .missing, .mirror, .item, .destination, .door_name, .target_door, .location_name, .roll_to, .fell_from_far, .spawn_time => {},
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
            _ = try e.appendPlacement(placement);
            census.add(original.kind);
        }
        if (appending.first == e.map.placements.items.len) return;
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

    // Edits outside a drag face the same placement rules, unless `old` already broke them; a refused one restores `old`.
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
            const old = if (footing_check == .required) p.* else undefined;
            if (change(context, p) and (footing_check == .unchanged or e.keepsFooting(&footing, p, old))) {
                e.touch(id, p.kind);
                changed = true;
            }
        };
        return changed;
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
        if (e.gesture != null) try e.endGesture();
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
        const entry = try e.editedRecords(affected.items);
        entry.after[0].placement = next;
        for (entry.after[1..]) |*change| retargetDoor(&change.placement.?, next.door_name);
        try e.commit(entry);
        e.replacePresent(entry.after);
    }

    fn targetsLocalDoor(e: *const Editor, p: *const Placement, name: []const u8) bool {
        return p.kind.has(.target_door) and e.localDestination(p.destination.constSlice()) and
            world.sameLabel(p.target_door.constSlice(), name);
    }

    fn retargetDoor(p: *Placement, target: world.Name) void {
        p.target_door = target;
        if (target.len == 0) p.destination = world.no_name;
    }

    fn scriptBeforeLocationEdit(e: *const Editor, old_name: []const u8) !?scripting.Script {
        for (e.map.script.triggers.items) |*rule| if (rule.linkedTo(old_name)) return try e.map.script.clone();
        return null;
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
        if (e.gesture != null) try e.endGesture();
        var entry = try e.editedRecords(affected.items);
        {
            errdefer entry.deinit();
            if (old.kind == .location) entry.script = try e.scriptBeforeLocationEdit(old.location_name.constSlice());
        }
        const named = world.boundedName(name);
        for (entry.after) |*after| after.placement.?.location_name = named;
        try e.commit(entry);
        e.replacePresent(entry.after);
        if (entry.script != null) {
            const location_name = scripting.LocationName.fromSlice(name) catch unreachable;
            e.renameScriptLocation(old.location_name.constSlice(), location_name);
        }
    }

    pub fn beginGesture(e: *Editor) !void {
        if (e.gesture != null) try e.endGesture();
        e.gesture = .{ .before = try e.snapshot(e.selection.items), .header_before = e.header() };
        e.gesture_serial +%= 1;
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

    // A gesture banks the selection it began with, so an edit to any other selection needs a gesture of its own.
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
        var standing = try jitter.Standing.init(gpa, &e.map, e.selection.items);
        defer standing.deinit(gpa);
        for (gesture.before) |old| {
            const p = e.map.at(old.id) orelse continue;
            const refusal = e.checkAmong(&standing, p);
            if (refusal != .ok) {
                try e.cancelGesture();
                return e.refuse(refusal, p.kind);
            }
        }
        try e.endGesture();
    }

    pub fn endGesture(e: *Editor) !void {
        const g = e.gesture orelse return;
        if (!g.differs(e)) {
            e.gesture = null;
            gpa.free(g.before);
            e.dirty = e.dirty or g.saved != null;
            g.freeSaved();
            return;
        }
        const after = try e.resnapshot(g.before);
        errdefer gpa.free(after);
        try e.reserveEdit();
        const header_moved = g.headerMoved(e);
        var edit = Entry{
            .before = g.before,
            .after = after,
            .header_before = if (header_moved) g.header_before else null,
            .header_after = if (header_moved) e.header() else null,
        };
        try e.commitReserved(&edit);
        e.gesture = null;
        defer g.freeSaved();
        if (g.saved) |saved| {
            const entry = e.history.entries.items[e.history.cursor - 1];
            if (entry.terrain == null and std.meta.eql(saved.header, e.header()) and Gesture.recordsMatch(saved.records, e)) {
                e.history.saved_revision = e.history.map_revision;
                e.dirty = false;
            }
        }
    }

    pub fn cancelGesture(e: *Editor) !void {
        const g = e.gesture orelse return;
        try e.applyRecords(g.before, true);
        e.gesture = null;
        defer gpa.free(g.before);
        defer g.freeSaved();
        e.setHeader(g.header_before) catch unreachable;
        e.dirty = e.dirty or g.saved != null;
    }

    pub fn menu(e: *Editor, screen: rl.Vector2, picked: ?u32, ground: ?V) ?Menu {
        const live = if (picked) |id| id == start_id or e.map.at(id) != null else false;
        if (live) {
            const id = picked.?;
            if (!e.selected(id)) e.select(id, false);
            var m = Menu{ .screen = screen, .at = ground };
            if (id != start_id) {
                m.actions.appendSliceAssumeCapacity(&.{ .delete, .duplicate, .reroll });
                if (e.map.at(id)) |p| {
                    m.actions.appendSliceAssumeCapacity(extras(p.kind));
                    if (p.kind.has(.destination)) {
                        m.placement_id = id;
                        m.actions.appendSliceAssumeCapacity(&.{ .name_door, .link_door });
                    }
                    if (p.kind.has(.location_name)) {
                        m.placement_id = id;
                        m.actions.appendAssumeCapacity(if (p.kind == .location) .name_location else .drop_on_location);
                    }
                    if (Action.forLoot(p.kind)) |action| {
                        m.placement_id = id;
                        m.actions.appendAssumeCapacity(action);
                    }
                    if (p.kind.bridge() and ground != null) {
                        m.bridge_id = id;
                        m.actions.appendAssumeCapacity(.fell_here);
                    }
                    if (p.kind == .iron_gate) m.actions.appendAssumeCapacity(.reverse_gate);
                }
            }
            m.actions.appendAssumeCapacity(.focus);
            if (ground != null) m.actions.appendAssumeCapacity(.play_here);
            return m;
        }
        const at = ground orelse return null;
        var m = Menu{ .screen = screen, .at = at };
        const wet = e.groundNow().wet(at.x, at.z);
        m.actions.appendSliceAssumeCapacity(&.{ if (wet) .drain else .fill, .paint, .flatten, .start_here, .play_here });
        return m;
    }

    pub fn perform(e: *Editor, action: Action, at: ?V) !void {
        switch (action) {
            .delete => try e.deleteSelection(),
            .duplicate => try e.duplicateSelection(),
            .reroll => try e.rerollSelection(),
            .new_seed, .mirror => {
                const Extra = struct {
                    action: Action,
                    random: std.Random,
                    fn change(c: @This(), p: *Placement) bool {
                        if (std.mem.indexOfScalar(Action, extras(p.kind), c.action) == null) return false;
                        if (c.action == .new_seed) p.seed = jitter.newSeed(c.random) else p.shape.mirror = !p.shape.mirror;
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
                try e.beginStroke();
                e.paintHeight(p.x, p.z, action == .flatten);
                try e.endStroke();
            },
            .start_here => if (at) |p| try e.placeStart(p.x, p.z),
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
            .play_here, .fell_here, .name_door, .link_door, .name_location, .drop_on_location, .set_item, .set_contents => unreachable,
        }
    }

    fn setFellingEnd(e: *Editor, id: u32, at: V) !void {
        const p = e.map.at(id) orelse return;
        if (!p.kind.bridge()) return;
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
        if (!e.looksFit()) {
            try e.cancelGesture();
            e.say(too_many_looks, .{wardrobe.max_cuts});
            return false;
        }
        return true;
    }

    const too_many_looks = "Refused: the map holds {d} distinct object looks already";

    fn looksFit(e: *const Editor) bool {
        var cuts = wardrobe.Cuts{};
        cuts.sync(e.map.placements.items) catch return false;
        return true;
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
        target.y += sim.focus_y;
        e.orbit = .{ .target = target, .dist = Orbit.play_dist * sim.playViewHeight(aspect) / sim.view_height };
    }

    pub fn startPosition(e: *const Editor) V {
        const start = e.map.start;
        return if (e.ground_stale) v(start.x, 0, start.z) else e.ground.startPosition(start);
    }

    pub fn startMarker(e: *const Editor) V {
        return e.overlayPoint(e.map.start.x, e.map.start.z);
    }

    pub fn startPickCenter(e: *const Editor) V {
        return rl.math.vector3Add(e.groundPoint(e.startStandIn()), v(0, sim.focus_y, 0));
    }

    pub fn overlayPoint(e: *const Editor, x: f32, z: f32) V {
        return v(x, arena.floor_y + 0.02 + e.topAt(x, z), z);
    }

    // The hero start edited through the placement paths; only its position and yaw are read back.
    pub fn startStandIn(e: *const Editor) Placement {
        return .{ .kind = .pib, .x = e.map.start.x, .z = e.map.start.z, .yaw = e.map.start.yaw };
    }

    pub fn placementOf(e: *const Editor, id: u32) ?Placement {
        return if (id == start_id) e.startStandIn() else e.map.at(id);
    }

    fn applyStandIn(e: *Editor, marker: Placement) void {
        e.moveStart(marker.x, marker.z);
        e.map.start.yaw = @mod(marker.yaw, 360);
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
        var footing = Footing{ .e = e };
        defer footing.finish();
        for (e.selection.items) |id| {
            if (id == start_id) {
                var marker = e.startStandIn();
                edit(context, &marker, &start_fields);
                e.applyStandIn(marker);
                continue;
            }
            const p = e.map.get(id) orelse continue;
            const old = p.*;
            edit(context, p, kindFields(p.kind));
            e.map.floor().clamp(&p.x, &p.z);
            world.clampFields(p);
            if (std.meta.eql(old, p.*) or !e.keepsFooting(&footing, p, old)) continue;
            if (p.kind != old.kind or !std.meta.eql(old.tailoring, p.tailoring)) {
                e.touch(id, p.kind);
            } else e.touchGeometry(id, p.kind);
        }
    }

    pub fn rollGhost(e: *Editor, x: f32, z: f32) void {
        const kind = switch (e.armed) {
            .kind => |k| k,
            else => {
                e.ghost = null;
                return;
            },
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
            e.ghost = jitter.roll(kind, e.prng.random(), px, pz);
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
        if (kind == .wall_torch) {
            g.lift = 0;
            e.snapWallTorch(g);
        }
        if (fresh or ground_changed or old_x != g.x or old_z != g.z or old_yaw != g.yaw or e.ghost_needs_check) {
            e.ghost_state = e.checkGhost(g.*);
            e.ghost_needs_check = false;
        }
    }

    const torch_snap_reach: f32 = 0.65;
    // How far below a wall's top a wall torch's mount must sit.
    const torch_mount_drop: f32 = 1.15;

    fn snapWallTorch(e: *Editor, g: *Placement) void {
        var nearest: f32 = torch_snap_reach * torch_snap_reach;
        const x = g.x;
        const z = g.z;
        const ground = e.groundNow();
        const plate_rise = (arena.Brazier.wall_plate_height - arena.floor_y) * g.scale;
        for (e.map.placements.items) |wall| {
            if (wall.kind != .wall and wall.kind != .pier) continue;
            const site = arena.siteOf(ground.seat(wall));
            const box = site.bounds();
            const plate_y = arena.floor_y + plate_rise + @min(0, wall.shape.top - torch_mount_drop);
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
                site.lift - ground.rise(mount.x, mount.z) + @min(0, wall.shape.top - torch_mount_drop)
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
        if (e.ghost_state != .ok) return null;
        const id = try e.place(g);
        e.ghost = null;
        e.rollGhost(g.x, g.z);
        return id;
    }

    fn objectsFitFloor(e: *const Editor, w: f32, d: f32) bool {
        const width = world.clampFloor(w);
        const depth = world.clampFloor(d);
        if (width >= e.map.floor_w and depth >= e.map.floor_d) return true;
        const floor = world.Floor.of(width, depth);
        if (!floor.contains(e.map.start.x, e.map.start.z)) return false;
        for (e.map.placements.items) |p| {
            if (!floor.contains(p.x, p.z)) return false;
        }
        return true;
    }

    pub fn fitsFloor(e: *const Editor, w: f32, d: f32) bool {
        const width = world.clampFloor(w);
        const depth = world.clampFloor(d);
        if (width == e.map.floor_w and depth == e.map.floor_d) return true;
        return e.objectsFitFloor(width, depth) and e.map.areas.fits(world.Floor.of(width, depth));
    }

    pub fn setFloor(e: *Editor, w: f32, d: f32) void {
        if (!e.objectsFitFloor(w, d)) return e.say("Move the objects and hero start inside the smaller floor first", .{});
        const width = world.clampFloor(w);
        const depth = world.clampFloor(d);
        e.setHeader(.{ .floor_w = width, .floor_d = depth, .start = e.map.start }) catch e.say("Area borders must fit inside the floor", .{});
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
        if (!p.kind.has(.destination) or !map_files.sameName(p.destination.constSlice(), from)) return false;
        p.destination = to;
        return true;
    }

    fn rebaseDoors(records: []Record, from: []const u8, to: world.Name) void {
        for (records) |*saved| if (saved.placement) |*p| {
            _ = rebaseDoor(p, from, to);
        };
    }

    pub fn setMapTitle(e: *Editor, title: []const u8) !void {
        if (e.gesture != null) try e.endGesture();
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

    fn renamedDoors(e: *const Editor) std.BoundedArray(world.Store.DoorRename, arena.PlacementCap.limit(.caves)) {
        var doors: std.BoundedArray(world.Store.DoorRename, arena.PlacementCap.limit(.caves)) = .{};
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
        if (e.gesture != null) try e.endGesture();
        var copy = try e.copyForFilename(world.boundedName(name));
        defer copy.deinit();
        const doors = e.renamedDoors();
        try e.store.saveLinked(&copy, previous, name, doors.constSlice());
        e.rebaseName(name, true);
        e.markSaved(null);
        e.say("Renamed map file to {s}", .{name});
    }

    pub fn save(e: *Editor) !void {
        if (e.name.len == 0) return error.UnnamedMap;
        const pending = if (e.gesture) |g| if (g.differs(e)) try e.resnapshot(g.before) else null else null;
        errdefer if (pending) |records| gpa.free(records);
        const doors = e.renamedDoors();
        if (e.new_name) {
            try e.store.saveNew(&e.map, e.name.constSlice());
        } else if (doors.len != 0) {
            try e.store.saveLinked(&e.map, e.name.constSlice(), null, doors.constSlice());
        } else try e.store.save(&e.map, e.name.constSlice());
        e.markSaved(pending);
    }

    pub fn saveAs(e: *Editor, name: world.Name, width: f32, depth: f32) !void {
        if (!e.objectsFitFloor(width, depth)) return error.FloorDoesNotFit;
        if (e.gesture != null) {
            if (!e.fitsFloor(width, depth)) return error.FloorDoesNotFit;
            try e.endGesture();
        }
        const before = e.header();
        const after = Header{ .floor_w = world.clampFloor(width), .floor_d = world.clampFloor(depth), .start = before.start };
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
        e.markSaved(null);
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

    fn markSaved(e: *Editor, pending: ?[]Record) void {
        e.new_name = false;
        e.rememberDoorNames();
        if (e.gesture) |*g| {
            g.freeSaved();
            g.saved = if (pending) |records| .{ .records = records, .header = e.header() } else null;
        }
        e.history.saved_revision = if (pending == null) e.history.map_revision else null;
        e.dirty = false;
    }
};

pub const Action = enum {
    delete,
    duplicate,
    reroll,
    new_seed,
    mirror,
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
    name_door,
    link_door,
    name_location,
    drop_on_location,
    set_item,
    set_contents,

    pub fn forLoot(kind: Kind) ?Action {
        if (!kind.holdsItem()) return null;
        return if (kind == .chest) .set_contents else .set_item;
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
            .reverse_gate => "Reverse opening side",
            .add_door_vines => "Add door vines",
            .remove_door_vines => "Remove door vines",
            .name_door => "Name door",
            .link_door => "Set destination",
            .name_location => "Name location",
            .drop_on_location => "Drop on location",
            .set_item => "Set items",
            .set_contents => "Set contents",
            .delete, .duplicate, .new_seed, .mirror, .focus => ui.tagTitle(a),
        };
    }

    pub fn hint(a: Action) ?[:0]const u8 {
        return switch (a) {
            inline else => |tag| if (comptime world.sameTag(Key, tag)) |key| key.hint() else null,
        };
    }
};

pub fn firstOfKind(placements: []const Placement, kind: Kind) ?usize {
    for (placements, 0..) |p, i| if (p.kind == kind) return i;
    return null;
}

pub fn kindLabel(kind: Kind) [:0]const u8 {
    return switch (kind) {
        .cracked_soul => "Pickup",
        .cave, .vine_cave, .cave_exit => "Cave door",
        .cliff_vines => "Cliff vines",
        .location => "Location",
        else => if (world.sameTag(wardrobe.Model, kind)) |model| model.name() else ui.tagTitle(kind),
    };
}

pub fn extras(kind: Kind) []const Action {
    return switch (kind) {
        .cave => &.{ .new_seed, .add_door_vines },
        .vine_cave => &.{ .new_seed, .remove_door_vines },
        else => if (kind.mirrors()) &.{ .new_seed, .mirror } else if (kind.seeded()) &.{.new_seed} else &.{},
    };
}

pub const Menu = struct {
    screen: rl.Vector2,
    at: ?V,
    bridge_id: ?u32 = null,
    placement_id: ?u32 = null,
    actions: std.BoundedArray(Action, std.enums.values(Action).len) = .{},

    pub fn choose(m: Menu, e: *Editor, action: Action) !void {
        if (action == .fell_here) return e.setFellingEnd(m.bridge_id orelse return, m.at orelse return);
        return e.perform(action, m.at);
    }
};

// Idle time after which a run of wheel ticks or look edits becomes one undo entry.
pub const settle_seconds: f32 = 0.4;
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

test "resizing the floor updates the ground bounds through undo and redo" {
    var e = Editor{};
    defer e.deinit();
    const old = e.groundNow().hx;
    try e.beginGesture();
    e.setFloor(16, 20);
    try e.endGesture();
    try testing.expectEqual(@as(f32, 8), e.groundNow().hx);
    _ = try e.undo();
    try testing.expectEqual(old, e.groundNow().hx);
    _ = try e.redo();
    try testing.expectEqual(@as(f32, 10), e.groundNow().hz);
}

test "focus follows a lifted placement on raised ground" {
    var e = Editor{};
    defer e.deinit();
    e.map.terrain.levels[terrain.cellAt(1.25, 2.25).?] = 1;
    const id = try e.place(.{ .kind = .tree, .x = 1.25, .z = 2.25, .lift = 0.4 });
    e.select(id, false);
    e.focus();
    try testing.expectApproxEqAbs(arena.floor_y + terrain.step + 0.4, e.orbit.target.y, 0.0001);
}

test "a smaller floor must include every placement and the hero start" {
    var e = Editor{};
    defer e.deinit();
    const before = e.header();
    const id = try e.place(.{ .kind = .tree, .x = -10, .z = 0 });
    const entries = e.history.entries.items.len;
    try e.beginGesture();
    e.setFloor(18, 18);
    try e.endGesture();
    try testing.expectEqual(entries, e.history.entries.items.len);
    try testing.expectEqual(before, e.header());
    e.map.get(id).?.x = -9;
    e.map.start.z = 10;
    e.setFloor(18, 18);
    try testing.expectEqual(before.floor_d, e.map.floor_d);
    e.setFloor(18, 20);
    try testing.expectEqual(@as(f32, 18), e.map.floor_w);
    try testing.expectEqual(@as(f32, 20), e.map.floor_d);
}

test "placing in a test map writes, reloads and round-trips every field" {
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(world.fixtureName("place"), 30, 24);
    e.armed = .{ .kind = .tree };
    e.rollGhost(3, 4);
    const tree = (try e.placeGhost()).?;
    e.armed = .{ .kind = .arch };
    e.rollGhost(-5, 2);
    _ = (try e.placeGhost()).?;
    e.armed = .{ .kind = .slime };
    e.rollGhost(8, -6);
    _ = (try e.placeGhost()).?;
    e.map.get(tree).?.lift = -0.05;
    e.map.start = .{ .x = 1, .z = 2, .yaw = 45 };
    try e.save();
    try testing.expect(!e.dirty);
    var back = try world.readFile(tmp.dir, std.fmt.comptimePrint(@import("map_files.zig").path_format, .{comptime world.fixtureName("place")}));
    defer back.deinit();
    try testing.expectEqual(e.map.floor_w, back.floor_w);
    try testing.expectEqual(e.map.floor_d, back.floor_d);
    try testing.expectEqual(e.map.start, back.start);
    try testing.expectEqualStrings(world.fixtureName("place"), back.name.constSlice());
    try testing.expectEqual(e.map.placements.items.len, back.placements.items.len);
    for (e.map.placements.items, back.placements.items) |a, b| try testing.expect(a.same(b));
    try e.open(world.fixtureName("place"), area);
    try testing.expectEqual(@as(usize, 3), e.map.placements.items.len);
}

test "each gesture is one undo entry and undo restores deletes at their index" {
    var e = Editor{};
    defer e.deinit();
    const a = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    const b = try e.place(.{ .kind = .tree, .x = 5, .z = 0 });
    const c = try e.place(.{ .kind = .tree, .x = 10, .z = 0 });
    e.select(b, false);
    try e.beginGesture();
    const Shift = struct {
        fn by(dx: f32, p: *Placement) void {
            p.x += dx;
        }
    };
    for (0..30) |_| e.editSelection(@as(f32, 0.1), Shift.by);
    try e.endGesture();
    try testing.expectEqual(@as(usize, 4), e.history.entries.items.len);
    try testing.expectApproxEqAbs(@as(f32, 8), e.map.get(b).?.x, 0.001);
    _ = try e.undo();
    try testing.expectEqual(@as(f32, 5), e.map.get(b).?.x);
    e.select(b, false);
    try e.deleteSelection();
    try testing.expect(e.map.get(b) == null);
    _ = try e.undo();
    try testing.expectEqual(b, e.map.placements.items[1].id);
    _ = try e.redo();
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    _ = try e.undo();
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    try testing.expectEqual(a, e.map.placements.items[0].id);
    try testing.expectEqual(b, e.map.placements.items[1].id);
    try testing.expect(e.map.get(c) == null);
}

test "deleting a scattered selection and undoing it restores every placement in order" {
    var e = Editor{};
    defer e.deinit();
    for (0..60) |i| _ = try e.map.add(.{ .kind = .grass, .x = @floatFromInt(i % 10), .z = @floatFromInt(i / 10) });
    const original = try gpa.dupe(Placement, e.map.placements.items);
    defer gpa.free(original);
    var prng = std.Random.DefaultPrng.init(3);
    for (original) |p| if (prng.random().boolean()) try e.selection.append(gpa, p.id);
    std.mem.reverse(u32, e.selection.items);
    try e.selection.append(gpa, start_id);
    const doomed = e.selection.items.len - 1;
    try e.deleteSelection();
    try testing.expectEqual(original.len - doomed, e.map.placements.items.len);
    try testing.expectEqualSlices(u32, &.{start_id}, e.selection.items);
    for (e.map.placements.items[1..], e.map.placements.items[0 .. e.map.placements.items.len - 1]) |p, before| try testing.expect(p.id > before.id);
    _ = try e.undo();
    try testing.expectEqualSlices(Placement, original, e.map.placements.items);
    _ = try e.redo();
    try testing.expectEqual(original.len - doomed, e.map.placements.items.len);
}

test "deleting named locations clears their surviving boulder and script links in one undo step" {
    var e = Editor{};
    defer e.deinit();
    const crossing = world.boundedName("Crossing");
    const ledge = world.boundedName("Ledge");
    const keep = world.boundedName("Keep");
    const first = try e.map.add(.{ .kind = .location, .x = -4, .z = 0, .shape = jitter.defaultShape(.location), .location_name = crossing });
    const second = try e.map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = jitter.defaultShape(.location), .location_name = ledge });
    _ = try e.map.add(.{ .kind = .location, .x = 0, .z = -4, .shape = jitter.defaultShape(.location), .location_name = keep });
    const linked = try e.map.add(.{ .kind = .boulder, .x = -3, .z = 1, .location_name = world.boundedName("crossing") });
    const also_deleted = try e.map.add(.{ .kind = .boulder, .x = 3, .z = 1, .location_name = ledge });
    const unrelated = try e.map.add(.{ .kind = .boulder, .x = 0, .z = -3, .location_name = keep });
    var authored = scripting.Script{};
    defer authored.deinit();
    _ = try authored.addTrigger();
    const rule = &authored.triggers.items[0];
    rule.location = try scripting.LocationName.fromSlice("Crossing");
    try rule.actions.values.append(.{ .kind = .collapse_boulders, .location = try scripting.LocationName.fromSlice("LEDGE") });
    try rule.actions.values.append(.{ .kind = .face_boulders, .location = try scripting.LocationName.fromSlice("Keep") });
    try e.replaceScript(&authored);

    e.select(first, false);
    e.select(second, true);
    e.select(also_deleted, true);
    e.select(start_id, true);
    try e.deleteSelection();
    try testing.expectEqual(@as(usize, 2), e.history.cursor);
    try testing.expect(e.map.at(first) == null and e.map.at(second) == null and e.map.at(also_deleted) == null);
    try testing.expectEqualSlices(u32, &.{start_id}, e.selection.items);
    try testing.expect(!e.map.at(linked).?.isDropBoulder());
    try testing.expectEqual(keep, e.map.at(unrelated).?.location_name);
    const cleared = &e.map.script.triggers.items[0];
    try testing.expectEqualStrings("", cleared.location.items());
    try testing.expectEqualStrings("", cleared.actions.items()[0].location.items());
    try testing.expectEqualStrings("Keep", cleared.actions.items()[1].location.items());

    _ = try e.undo();
    try testing.expect(e.map.at(first) != null and e.map.at(second) != null and e.map.at(also_deleted) != null);
    try testing.expectEqualStrings("crossing", e.map.at(linked).?.location_name.constSlice());
    try testing.expectEqualStrings("Crossing", e.map.script.triggers.items[0].location.items());
    try testing.expectEqualStrings("LEDGE", e.map.script.triggers.items[0].actions.items()[0].location.items());
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 0), e.map.script.triggers.items.len);
    _ = try e.redo();
    _ = try e.redo();
    try testing.expect(!e.map.at(linked).?.isDropBoulder());
    try testing.expectEqualStrings("", e.map.script.triggers.items[0].actions.items()[0].location.items());
}

test "the right-click menu offers what lies under the cursor and each pick is one undo entry" {
    var e = Editor{};
    defer e.deinit();
    const arch = try e.place(.{ .kind = .arch, .x = 8, .z = 8, .shape = jitter.defaultShape(.arch) });
    const tree = try e.place(.{ .kind = .tree, .x = -8, .z = 8 });
    e.select(tree, false);
    const on_arch = e.menu(.{ .x = 0, .y = 0 }, arch, null).?;
    try testing.expectEqualSlices(Action, &.{ .delete, .duplicate, .reroll, .new_seed, .mirror, .focus }, on_arch.actions.constSlice());
    try testing.expect(e.selected(arch) and !e.selected(tree));
    try testing.expectEqualSlices(Action, &.{.focus}, e.menu(.{ .x = 0, .y = 0 }, start_id, null).?.actions.constSlice());
    terrain.paint(&e.map, -2, 2, -2, 2, -1);
    _ = try e.map.add(.{ .kind = .ramp, .x = 2, .z = 0, .shape = jitter.defaultShape(.ramp) });
    e.ground_stale = true;
    const dry_pit = e.menu(.{ .x = 0, .y = 0 }, null, v(0, 0, 0)).?;
    try testing.expectEqualSlices(Action, &.{ .fill, .paint, .flatten, .start_here, .play_here }, dry_pit.actions.constSlice());
    const entries = e.history.entries.items.len;
    const shore = terrain.waterlineX(e.groundNow(), 0.25, 2, 5, 0);
    try e.pour(shore + 0.1, 0.25, .clear);
    try testing.expect(!e.groundNow().wet(0, 0));
    try e.perform(.fill, dry_pit.at);
    try testing.expect(e.groundNow().wet(0, 0));
    try testing.expect(e.groundNow().wet(shore - 0.1, 0.25) and !e.groundNow().wet(shore + 0.1, 0.25));
    try e.pour(shore + 0.1, 0.25, null);
    try testing.expect(e.groundNow().wet(0, 0));
    try testing.expectEqual(Action.drain, e.menu(.{ .x = 0, .y = 0 }, null, v(0, 0, 0)).?.actions.get(0));
    try e.perform(.drain, v(0, 0, 0));
    try testing.expect(!e.groundNow().wet(0, 0));
    try e.perform(.start_here, v(5, 0, -5));
    try testing.expectEqual(world.Start{ .x = 5, .z = -5 }, e.map.start);
    try testing.expectEqual(entries + 3, e.history.entries.items.len);
    try testing.expect(e.menu(.{ .x = 0, .y = 0 }, null, null) == null);
}

test "a right-click on an object removed in the same frame selects nothing" {
    var e = Editor{};
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = -8, .z = 8 });
    const other = try e.place(.{ .kind = .tree, .x = 8, .z = 8 });
    e.select(tree, false);
    try e.deleteSelection();
    const ground = e.menu(.{ .x = 0, .y = 0 }, tree, v(0, 0, 0)).?;
    try testing.expect(ground.at != null and !e.selected(tree));
    e.select(other, false);
    e.select(start_id, true);
    try e.transformGroup(.move_x, true);
    try testing.expectEqual(8 + Editor.group_shift, e.map.at(other).?.x);
}

test "a refused ghost does not place and a cancelled drag leaves no entry" {
    var e = Editor{};
    defer e.deinit();
    e.armed = .{ .kind = .tree };
    e.rollGhost(0, 0);
    _ = (try e.placeGhost()).?;
    e.ghost.?.x = 0;
    e.ghost.?.z = 0;
    try testing.expect(try e.placeGhost() == null);
    try testing.expectEqual(jitter.Refusal.overlap, e.ghost_state);
    const id = e.map.placements.items[0].id;
    e.select(id, false);
    e.dirty = false;
    const entries = e.history.entries.items.len;
    try e.beginGesture();
    e.map.get(id).?.x = 4;
    try e.cancelGesture();
    try testing.expectEqual(@as(f32, 0), e.map.get(id).?.x);
    try testing.expectEqual(entries, e.history.entries.items.len);
    try testing.expect(!e.dirty);
}

test "cancelling restores a change written by a mid-gesture save" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(world.fixtureName("saved_gesture"), 30, 30);
    try e.beginGesture();
    e.setFloor(40, 30);
    try e.save();
    try e.cancelGesture();
    try testing.expect(e.dirty);
    try testing.expectEqual(@as(f32, 30), e.map.floor_w);
}

test "a gesture that ends where it began after a mid-gesture save leaves the map dirty" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(world.fixtureName("saved_gesture"), 30, 30);
    try e.beginGesture();
    e.setFloor(40, 30);
    try e.save();
    e.setFloor(30, 30);
    try e.endGesture();
    try testing.expect(e.dirty);
}

test "undo and redo track the saved map through look changes and branched history" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(world.fixtureName("checkpoint"), 30, 30);
    _ = try e.place(.{ .kind = .tree, .x = 1, .z = 2 });
    _ = try e.undo();
    try testing.expect(e.dirty);
    _ = try e.redo();
    try e.save();
    var changed = wardrobe.Looks{};
    changed.leaves.red = 17;
    e.changeLooks(.{}, changed);
    try e.bankLooks();
    _ = try e.place(.{ .kind = .bird, .x = 0, .z = 0 });
    _ = try e.undo();
    try testing.expect(!e.dirty);
    try testing.expect(try e.undo() != null);
    try testing.expect(!e.dirty);
    _ = try e.undo();
    try testing.expect(e.dirty);
    _ = try e.redo();
    try testing.expect(!e.dirty);
    _ = try e.undo();
    _ = try e.place(.{ .kind = .chest, .x = 0, .z = 0 });
    _ = try e.undo();
    _ = try e.redo();
    try testing.expect(e.dirty);
    try e.save();
    try e.saveAs(world.boundedName(world.fixtureName("renamed")), e.map.floor_w, e.map.floor_d);
    _ = try e.undo();
    _ = try e.redo();
    try testing.expect(!e.dirty);
}

test "an unchanged script records no edit and keeps redo" {
    var e = Editor{};
    defer e.deinit();
    _ = try e.map.script.addFlag();
    var next = try e.map.script.clone();
    defer next.deinit();
    _ = try next.addFlag();
    try e.replaceScript(&next);
    _ = try e.undo();
    e.dirty = false;
    var same = try e.map.script.clone();
    defer same.deinit();
    const name = &same.flags.items[0].name;
    name.values.buffer[name.items().len] ^= 1;
    try e.replaceScript(&same);
    try testing.expect(!e.dirty);
    try testing.expectEqual(@as(usize, 0), e.history.cursor);
    try testing.expectEqual(@as(usize, 1), e.history.entries.items.len);
}

test "a script record added after undo gets a new ID" {
    var e = Editor{};
    defer e.deinit();
    var next = try e.map.script.clone();
    defer next.deinit();
    const abandoned_line = try next.addLine(0);
    const abandoned_trigger = try next.addTrigger();
    try e.replaceScript(&next);
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 0), e.map.script.lines.items.len);
    try testing.expectEqual(@as(usize, 0), e.map.script.triggers.items.len);
    next = try e.map.script.clone();
    try testing.expect((try next.addLine(0)) > abandoned_line);
    try testing.expect((try next.addTrigger()) > abandoned_trigger);
}

test "a school of fish is refused on dry ground and placed in a pond" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    e.ground_stale = true;
    _ = e.groundNow();
    try testing.expect(e.ground.fill(&e.map.terrain, terrain.cellAt(0.25, 0.25).?));
    e.ground_stale = true;
    try testing.expectEqual(jitter.Refusal.dry, e.check(.{ .kind = .fish, .x = 5, .z = 0 }, &.{}));
    try testing.expectEqual(jitter.Refusal.ok, e.check(.{ .kind = .fish, .x = 1, .z = 1 }, &.{}));
    const school = try e.place(.{ .kind = .fish, .x = 1, .z = 1 });
    e.select(school, false);
    const Move = struct {
        fn to(x: f32, p: *Placement) void {
            p.x = x;
        }
    };
    e.editSelection(@as(f32, 5), Move.to);
    try testing.expectEqual(@as(f32, 1), e.map.get(school).?.x);
    e.editSelection(@as(f32, 1.5), Move.to);
    try testing.expectEqual(@as(f32, 1.5), e.map.get(school).?.x);
}

test "rolling boulder bounds stay at the rock's authored height" {
    var e = Editor{};
    defer e.deinit();
    const rock = Placement{ .kind = .boulder, .x = 1, .z = 1 };
    var linked = rock;
    linked.location_name = world.boundedName("collapse");
    try testing.expectEqual(e.bound(rock).center.y + arena.DropBoulder.height, e.bound(linked).center.y);
    linked.roll_to = .{ 3, 1 };
    try testing.expectEqual(e.bound(rock), e.bound(linked));
}

test "fish are pickable at their swim depth in a deep pond" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -2);
    e.ground_stale = true;
    try e.pour(0.25, 0.25, .clear);
    const p = Placement{ .kind = .fish, .x = 0.25, .z = 0.25 };
    const school = @import("fish.zig").School.spawn(p, e.groundNow()).?;
    const direction = v(0, -@sin(0.3), @cos(0.3));
    const bounds = e.bound(p);
    try testing.expectEqual(bounds.center, e.groundPoint(p));
    for (school.fish.constSlice()) |fish| {
        const target = v(fish.pos[0], fish.y, fish.pos[1]);
        const ray = rl.Ray{ .position = target.subtract(direction.scale(10)), .direction = direction };
        try testing.expect(pick.rayHitsSphere(ray, bounds.center, bounds.radius) != null);
    }
}

test "pouring the existing water kind keeps the ground build and history" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    e.ground_stale = true;
    try e.pour(0.25, 0.25, .clear);
    const serial = e.groundNow().serial;
    const edits = e.history.entries.items.len;
    try e.pour(0.25, 0.25, .clear);
    try testing.expectEqual(serial, e.groundNow().serial);
    try testing.expectEqual(edits, e.history.entries.items.len);

    try e.pour(0.25, 0.25, .murkwater);
    try testing.expectEqual(@as(?terrain.WaterKind, .murkwater), e.groundNow().waterKindAt(0.25, 0.25));
    try testing.expectEqual(edits + 1, e.history.entries.items.len);
}

test "undoing a pond refuses a stationary water placement ghost" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    e.ground_stale = true;
    try e.pour(0.25, 0.25, .clear);
    for ([_]Kind{ .fish, .floating_plank, .floating_crate, .floating_barrel }) |kind| {
        e.armed = .{ .kind = kind };
        e.rollGhost(1, 1);
        try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
        _ = try e.undo();
        e.rollGhost(1, 1);
        try testing.expectEqual(jitter.Refusal.dry, e.ghost_state);
        _ = try e.redo();
        e.rollGhost(1, 1);
        try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    }
}

test "floating debris left by a drained pond can only be duplicated after refilling" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    e.ground_stale = true;
    const x = 0.25;
    const z = 0.25;
    try e.pour(x, z, .clear);
    const original = try e.place(.{ .kind = .floating_crate, .x = x, .z = z });
    e.select(original, false);
    try e.pour(x, z, null);
    try e.duplicateSelection();
    try testing.expectEqual(@as(usize, 1), e.map.count(.floating_crate));
    try testing.expect(e.selected(original));

    try e.pour(x, z, .clear);
    try e.duplicateSelection();
    try testing.expectEqual(@as(usize, 2), e.map.count(.floating_crate));
}

test "a mid-gesture save becomes a clean redo point when the gesture ends at the saved position" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(world.fixtureName("gesture_checkpoint"), 30, 30);
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(tree, false);
    try e.beginGesture();
    e.map.get(tree).?.x = 2;
    try e.save();
    e.map.get(tree).?.x = 3;
    e.map.get(tree).?.x = 2;
    try e.endGesture();
    try testing.expect(!e.dirty);
    _ = try e.undo();
    try testing.expect(e.dirty);
    _ = try e.redo();
    try testing.expect(!e.dirty);
}

test "open centres the orbit at the hero's ground height" {
    var e = Editor{};
    defer e.deinit();
    var map = World{};
    map.terrain.levels[terrain.cellAt(0.25, 0.25).?] = 2;
    map.start.x = 0.25;
    map.start.z = 0.25;
    e.reset(map, world.fixtureName("raised_start"));
    try testing.expectEqual(terrain.levelRise(2), e.orbit.target.y);
}

test "an unsettled look edit precedes the next map action in history" {
    var e = Editor{};
    defer e.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(id, false);
    const before = wardrobe.Looks{};
    var after = before;
    after.coat.green ^= 1;
    e.changeLooks(before, after);
    try e.deleteSelection();
    try testing.expect((try e.undo()) == null);
    try testing.expect(e.map.at(id) != null);
    try testing.expectEqual(before, (try e.undo()).?.after);
}

test "undo updates a stationary ghost and rebuilds the ground only for landforms" {
    var e = Editor{};
    defer e.deinit();
    e.armed = .{ .kind = .tree };
    const serial = e.groundNow().serial;
    e.rollGhost(0, 0);
    _ = (try e.placeGhost()).?;
    try testing.expectEqual(jitter.Refusal.overlap, e.ghost_state);
    _ = try e.undo();
    e.rollGhost(0, 0);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    _ = try e.redo();
    e.rollGhost(0, 0);
    try testing.expectEqual(jitter.Refusal.overlap, e.ghost_state);
    try testing.expectEqual(serial, e.groundNow().serial);
    _ = try e.place(.{ .kind = .ladder, .x = 2, .z = 0 });
    _ = e.groundNow();
    _ = try e.undo();
    try testing.expect(e.ground_stale);
    _ = e.groundNow();
    _ = try e.redo();
    try testing.expect(e.ground_stale);
}

test "group paste preserves recipes and spacing, refuses a partial paste, and rotates about the center" {
    var e = Editor{};
    defer e.deinit();
    const left = try e.place(.{ .kind = .bush, .x = -2, .z = 0, .seed = 37, .style = .{ .tree = .{ .bough_height = .low } } });
    const right = try e.place(.{ .kind = .cracked_soul, .x = 2, .z = 0 });
    e.select(left, false);
    e.select(right, true);
    try e.copySelection();
    try e.pasteAt(v(e.map.halfX(), 0, 6));
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    try e.pasteAt(v(0, 0, 6));
    const copies = [2]u32{ e.selection.items[0], e.selection.items[1] };
    try testing.expect(copies[0] != left and copies[1] != right);
    const bush = e.map.at(copies[0]).?;
    try testing.expectEqual(@as(u64, 37), bush.seed);
    try testing.expectEqual(e.map.at(left).?.style, bush.style);
    try testing.expectEqual(@as(f32, 6), bush.z);
    try e.transformGroup(.rotate, true);
    const a = e.map.at(copies[0]).?;
    const b = e.map.at(copies[1]).?;
    try testing.expectApproxEqAbs(@as(f32, 12), a.z + b.z, 0.0001);
    try testing.expectApproxEqAbs(@as(f32, 4), calc.distXZ(v(a.x, 0, a.z), v(b.x, 0, b.z)), 0.0001);
    try testing.expect(a.z > 6 and a.yaw == Editor.group_turn);
    _ = try e.undo();
    try testing.expectEqual(bush, e.map.at(copies[0]).?);
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    _ = try e.redo();
    try testing.expectEqual(bush, e.map.at(copies[0]).?);
    e.select(copies[0], false);
    e.select(copies[1], true);
    try e.transformGroup(.move_x, true);
    try testing.expectEqual(bush.x + Editor.group_shift, e.map.at(copies[0]).?.x);
    try e.transformGroup(.scale, true);
    try testing.expectApproxEqAbs(4 * Editor.group_scale, e.map.at(copies[1]).?.x - e.map.at(copies[0]).?.x, 0.0001);
    try testing.expectApproxEqAbs(Editor.group_scale, e.map.at(copies[0]).?.scale, 0.0001);
    e.select(copies[0], false);
    try e.copySelection();
    try e.deleteSelection();
    try e.pasteAt(v(-5, 0, -3));
    try testing.expectEqual(@as(usize, 1), e.selection.items.len);
    const single = e.map.at(e.selection.items[0]).?;
    try testing.expectEqual(@as(f32, -5), single.x);
    try testing.expectEqual(@as(f32, -3), single.z);
    try testing.expectEqual(bush.style, single.style);
    e.deselect();
    try e.copySelection();
    try testing.expectEqual(@as(usize, 1), e.clipboard.items.len);
}

test "a group move seats a cliff fixture against the moved ramp in either selection order" {
    for ([_]bool{ false, true }) |ramp_first| {
        var e = Editor{};
        defer e.deinit();
        terrain.paint(&e.map, -5, 5, 0, 5, 1);
        terrain.paint(&e.map, 0, 5, -5, 5, 1);
        const vines = try e.map.add(.{ .kind = .cliff_vines, .x = -1.75, .z = -0.25 });
        const ramp = try e.map.add(.{ .kind = .ramp, .x = 0.25, .z = -0.25, .shape = .{ .w = 1.5, .d = 0.75 } });
        _ = e.groundNow();
        e.select(if (ramp_first) ramp else vines, false);
        e.select(if (ramp_first) vines else ramp, true);
        try e.transformGroup(.move_x, true);
        try testing.expectEqual(@as(f32, -1.25), e.map.at(vines).?.x);
        try testing.expectEqual(@as(f32, 0), e.map.at(vines).?.yaw);
        try testing.expectEqual(@as(f32, 0.75), e.map.at(ramp).?.x);
    }
}

test "pasting a linked boulder requires its location in the paste or on the destination map" {
    var e = Editor{};
    defer e.deinit();
    const name = world.boundedName("collapse");
    const boulder = try e.map.add(.{ .kind = .boulder, .x = 1, .z = 0, .location_name = name });
    const location = try e.map.add(.{ .kind = .location, .x = -1, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    var original = try e.map.clone();
    defer original.deinit();
    e.select(boulder, false);
    try e.copySelection();
    e.reset(.{}, "test_destination");
    try e.pasteAt(v(0, 0, 3));
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
    try testing.expect(!e.dirty);
    _ = try e.map.add(.{ .kind = .location, .x = -1, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    try e.pasteAt(v(0, 0, 3));
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);

    e.reset(original, "test_source");
    original = .{};
    e.select(boulder, false);
    e.select(location, true);
    try e.copySelection();
    e.reset(.{}, "test_destination");
    try e.pasteAt(v(0, 0, 3));
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    try testing.expectEqualStrings(name.constSlice(), e.map.placements.items[0].location_name.constSlice());
    try testing.expect(e.map.namedLocation(name.constSlice()) != null);
}

test "a refused mixed paste leaves the ground at its original height" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, 0, 5, -2, 2, 1);
    try e.clipboard.appendSlice(gpa, &.{
        .{ .kind = .ramp, .x = 0, .z = 0, .shape = .{ .w = 1.5, .d = 1 } },
        .{ .kind = .fish, .x = 0, .z = 3 },
    });

    try e.pasteAt(v(0, 0, 0));
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
    try testing.expectEqual(terrain.step, e.groundNow().rise(0.25, 0.25));
}

test "group moves and pastes check cave footing against the final ramp layout" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -8, 8, 0, 8, 1);
    const cave = Placement{ .kind = .cave, .x = 0.25, .z = -0.25 };
    const ramp = Placement{ .kind = .ramp, .x = 1.75, .z = 0, .yaw = 90, .shape = .{ .w = 1.5, .d = 0.25 } };
    const cave_id = try e.place(cave);
    const ramp_id = try e.place(ramp);
    e.select(cave_id, false);
    e.select(ramp_id, true);
    try e.transformGroup(.move_x, true);
    try testing.expectEqual(cave.x + Editor.group_shift, e.map.at(cave_id).?.x);
    try testing.expectEqual(ramp.x + Editor.group_shift, e.map.at(ramp_id).?.x);
    _ = try e.undo();
    try testing.expectEqual(cave.x, e.map.at(cave_id).?.x);
    try testing.expectEqual(ramp.x, e.map.at(ramp_id).?.x);

    try e.deleteSelection();
    var shifted_cave = cave;
    shifted_cave.x += Editor.group_shift;
    try testing.expectEqual(jitter.Refusal.ok, e.check(shifted_cave, &.{}));
    try e.clipboard.appendSlice(gpa, &.{ shifted_cave, ramp });
    try e.pasteAt(v(0, 0, 0));
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
    try testing.expectEqual(jitter.Refusal.ok, e.check(shifted_cave, &.{}));
}

test "the gesture footprint cache follows selected edits and refreshes for other edits and selections" {
    var e = Editor{};
    defer e.deinit();
    const moving = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    const blocker = try e.place(.{ .kind = .tree, .x = 5, .z = 0 });
    const Move = struct {
        fn to(x: f32, p: *Placement) void {
            p.x = x;
        }
    };
    e.select(moving, false);
    try e.beginGesture();
    e.editSelection(@as(f32, 1), Move.to);
    const gesture = e.footing_of.?.gesture;
    e.editSelection(@as(f32, 2), Move.to);
    try testing.expectEqual(gesture, e.footing_of.?.gesture);
    try testing.expectEqual(e.placement_serial, e.footing_of.?.map.placements);

    e.map.get(blocker).?.x = 3;
    e.touchGeometry(blocker, .tree);
    e.editSelection(@as(f32, 3), Move.to);
    try testing.expectEqual(@as(f32, 2), e.map.at(moving).?.x);

    e.select(blocker, false);
    e.editSelection(@as(f32, 2), Move.to);
    try testing.expectEqual(@as(f32, 3), e.map.at(blocker).?.x);
    try testing.expect(e.footing_of == null);
    try e.endGesture();
}

test "resizing during a gesture refreshes the surrounding cliff footprints" {
    var e = Editor{ .map = .{ .floor_w = world.min_floor + 1 } };
    defer e.deinit();
    const edge = world.min_floor / 2;
    terrain.paint(&e.map, -edge, edge - terrain.cell, -edge, edge, 1);
    _ = try e.place(.{ .kind = .cliff_vines, .x = edge, .z = 0.25, .yaw = 270 });
    const moving = try e.place(.{ .kind = .cliff_vines, .x = edge - terrain.cell / 2, .z = 3, .yaw = 270 });
    const Move = struct {
        fn to(z: f32, p: *Placement) void {
            p.z = z;
        }
    };
    e.select(moving, false);
    try e.beginGesture();
    e.editSelection(@as(f32, 2.75), Move.to);
    try testing.expectEqual(@as(f32, 2.75), e.map.at(moving).?.z);
    e.setFloor(world.min_floor, e.map.floor_d);
    e.editSelection(@as(f32, 0.25), Move.to);
    try testing.expectEqual(@as(f32, 2.75), e.map.at(moving).?.z);
    try e.endGesture();
}

test "an edit that leaves a placement unchanged marks nothing for rebaking" {
    var e = Editor{};
    defer e.deinit();
    const id = try e.place(jitter.roll(.arch, e.prng.random(), 1, 1));
    e.select(id, false);
    e.changes.clearRetainingCapacity();
    const Same = struct {
        fn apply(_: void, _: *Placement) void {}
    };
    e.editSelection({}, Same.apply);
    try testing.expectEqual(@as(usize, 0), e.changes.count());
}

test "re-roll changes jitter as one entry and duplicates land in place with fresh seeds" {
    var e = Editor{};
    defer e.deinit();
    var tree = jitter.roll(.tree, e.prng.random(), 2, 2);
    tree.tailoring.at(.leaves).set.insert(.red);
    const id = try e.place(tree);
    e.select(id, false);
    const before = e.map.get(id).?.*;
    try e.rerollSelection();
    const after = e.map.get(id).?.*;
    try testing.expect(after.seed != before.seed and after.x == before.x and after.z == before.z);
    try testing.expectEqual(before.tailoring, after.tailoring);
    try testing.expectEqual(@as(usize, 2), e.history.entries.items.len);
    try e.duplicateSelection();
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    const copy = e.map.get(e.selection.items[0]).?.*;
    try testing.expect(copy.id != id and copy.x == after.x and copy.seed != after.seed);
    try testing.expectEqual(after.tailoring, copy.tailoring);
}

test "duplicating a named door and location keeps the map reloadable" {
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -8, 8, 0, 8, 1);
    const door = try e.map.add(.{
        .kind = .cave,
        .x = 0.25,
        .z = -0.25,
        .door_name = world.boundedName("entrance"),
        .destination = world.boundedName("other"),
    });
    const location = try e.map.add(.{
        .kind = .location,
        .x = -2,
        .z = -2,
        .shape = .{ .w = 2, .d = 2 },
        .location_name = world.boundedName("crossing"),
    });
    e.select(door, false);
    e.select(location, true);
    try e.duplicateSelection();
    const bytes = try e.map.text();
    defer gpa.free(bytes);
    var reloaded = try world.parse(bytes);
    defer reloaded.deinit();
    try testing.expectEqual(@as(usize, 4), reloaded.placements.items.len);
    try testing.expectEqual(door, reloaded.namedDoor("entrance").?);
    try testing.expectEqual(location, reloaded.namedLocation("crossing").?.id);
    try testing.expectEqualStrings("other", reloaded.placements.items[2].destination.constSlice());
}

test "area edits preserve trigger references through resize, undo, redo and reload" {
    var e = Editor.init(null);
    defer e.deinit();
    const map = try world.parse(
        \\version: 8
        \\name: Coast
        \\floor: 20 20
        \\at: location 0 0 w=2 d=2 locationName=Coast
        \\script_flag: {"id":1,"name":"In quarry"}
        \\trigger: {"id":1,"event":"enter_location","location":"Quarry","actions":[{"kind":"set_flag","target":1}]}
    );
    e.reset(map, "test_areas");
    const path = try world.area_map.Path.fromSlice(&.{ .{ -10, 0 }, .{ 0, -3 }, .{ 10, 0 } });
    try e.editArea(.{ .add = .{ .path = path, .side = .second } }, world.boundedName("Quarry"));
    try std.testing.expectEqualStrings("Untitled area", e.map.areas.titleAt(.{ 0, 4 }).?.constSlice());
    try e.editArea(.{ .rename = 1 }, world.boundedName("Mine"));
    const trigger = struct {
        fn location(editor: *const Editor) []const u8 {
            return editor.map.script.triggers.items[0].location.items();
        }
    }.location;
    try std.testing.expectEqualStrings("Mine", trigger(&e));
    _ = try e.undo();
    try std.testing.expectEqualStrings("Quarry", trigger(&e));
    try std.testing.expectEqualStrings("Quarry", e.map.areas.titleAt(.{ 0, -4 }).?.constSlice());
    _ = try e.redo();
    try std.testing.expectEqualStrings("Mine", trigger(&e));
    e.setFloor(24, 24);
    try std.testing.expectEqualStrings("Mine", e.map.areas.titleAt(.{ 11, -1 }).?.constSlice());
    const encoded = try e.map.text();
    defer world.gpa.free(encoded);
    var decoded = try world.parse(encoded);
    defer decoded.deinit();
    try std.testing.expectEqualStrings("Mine", decoded.areas.titleAt(.{ 11, -1 }).?.constSlice());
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

test "saving door renames and renaming a map file retarget incoming doors" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const source = world.fixtureName("rename_source");
    const incoming = world.fixtureName("rename_incoming");
    const renamed = world.fixtureName("rename_result");
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(source, 40, 40);
    const target = try e.place(.{ .kind = .cave, .x = 1, .z = 0, .door_name = world.boundedName("entry") });
    const local = try e.place(.{ .kind = .cave, .x = 4, .z = 0, .destination = world.boundedName(source), .target_door = world.boundedName("entry") });
    try e.save();
    var external = World{};
    defer external.deinit();
    _ = try external.add(.{ .kind = .cave, .x = 1, .z = 1, .destination = world.boundedName(source), .target_door = world.boundedName("ENTRY") });
    _ = try external.add(.{ .kind = .cave, .x = 4, .z = 1, .destination = world.boundedName(source) });
    _ = try external.add(.{ .kind = .cave, .x = 7, .z = 1, .target_door = world.boundedName("entry") });
    try e.store.saveNew(&external, incoming);

    e.select(target, false);
    try e.editDoor(target, .{ .name = "temporary" });
    _ = try e.undo();
    try e.editDoor(target, .{ .name = "arrival" });
    try e.save();
    var linked = try e.store.load(incoming);
    defer linked.deinit();
    try testing.expectEqualStrings("arrival", linked.placements.items[0].target_door.constSlice());
    try testing.expectEqualStrings("entry", linked.placements.items[2].target_door.constSlice());
    try testing.expectEqualStrings("arrival", e.map.at(local).?.target_door.constSlice());

    _ = try e.undo();
    try testing.expectError(error.MapNameInUse, e.renameFile(incoming));
    try testing.expect(e.dirty);
    try testing.expectEqualStrings(source, e.name.constSlice());
    try e.renameFile(renamed);
    try testing.expect(!e.dirty);
    try testing.expect(!try e.store.contains(source));
    try testing.expectEqualStrings(renamed, e.map.at(local).?.destination.constSlice());
    var reopened = try e.store.load(renamed);
    defer reopened.deinit();
    try testing.expectEqualStrings(renamed, reopened.name.constSlice());
    try testing.expectEqualStrings(renamed, reopened.placements.items[1].destination.constSlice());
    linked.deinit();
    linked = try e.store.load(incoming);
    try testing.expectEqualStrings(renamed, linked.placements.items[0].destination.constSlice());
    try testing.expectEqualStrings("entry", linked.placements.items[0].target_door.constSlice());
    try testing.expectEqualStrings(renamed, linked.placements.items[1].destination.constSlice());
    try testing.expectEqual(@as(usize, 0), linked.placements.items[1].target_door.len);
    try testing.expectEqual(@as(usize, 0), linked.placements.items[2].destination.len);
    _ = try e.redo();
    try testing.expectEqualStrings(renamed, e.map.at(local).?.destination.constSlice());
    try e.save();
    linked.deinit();
    linked = try e.store.load(incoming);
    try testing.expectEqualStrings("arrival", linked.placements.items[0].target_door.constSlice());
}

test "a generator row step sets the lead's choice on each selected tree as one entry, keeps their other rows and survives a re-roll" {
    var e = Editor{};
    defer e.deinit();
    const crown = std.meta.fieldIndex(gen.Override(gen.Tree), "crown").?;
    const lead = try e.place(.{ .kind = .tree, .x = 0, .z = 0, .seed = 1 });
    const other = try e.place(.{ .kind = .tree, .x = 5, .z = 0, .seed = 2, .style = .{ .tree = .{ .fullness = .dense } } });
    const snag = try e.place(.{ .kind = .snag, .x = -5, .z = 0, .seed = 3 });
    for ([_]u32{ lead, other, snag }) |id| e.select(id, true);
    const entries = e.history.entries.items.len;
    try e.stepStyle(crown, true);
    try testing.expectEqual(entries + 1, e.history.entries.items.len);
    try testing.expectEqual(@as(?gen.Style, .{ .tree = .{ .crown = .natural } }), e.map.at(lead).?.style);
    try testing.expectEqual(@as(?gen.Style, .{ .tree = .{ .crown = .natural, .fullness = .dense } }), e.map.at(other).?.style);
    try testing.expectEqual(@as(?gen.Style, null), e.map.at(snag).?.style);
    try testing.expect(e.changes.contains(lead) and e.changes.contains(other));
    try e.rerollSelection();
    try testing.expectEqual(@as(?gen.Style, .{ .tree = .{ .crown = .natural } }), e.map.at(lead).?.style);
    _ = try e.undo();
    _ = try e.undo();
    try testing.expectEqual(@as(?gen.Style, null), e.map.at(lead).?.style);
    try testing.expectEqual(@as(?gen.Style, .{ .tree = .{ .fullness = .dense } }), e.map.at(other).?.style);
}

test "naming an unsaved map keeps its placements and a look-only edit leaves the map clean" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    const name = world.fixtureName("meadow");
    _ = try e.place(jitter.roll(.tree, e.prng.random(), 2, 2));
    try e.saveAs(world.boundedName(name), e.map.floor_w, e.map.floor_d);
    try testing.expectEqual(@as(usize, 1), e.map.placements.items.len);
    try testing.expectEqualStrings(name, e.map.name.constSlice());
    try testing.expectEqualStrings(name, e.name.constSlice());
    var after = wardrobe.Looks{};
    after.leaves.red = 17;
    e.changeLooks(.{}, after);
    try e.bankLooks();
    _ = try e.undo();
    _ = try e.redo();
    try testing.expect(!e.dirty);
}

test "an edit pulls every bounded field back to its load limits" {
    var e = Editor{};
    defer e.deinit();
    const ramp = try e.place(.{ .kind = .ramp, .x = 0, .z = 0, .shape = jitter.defaultShape(.ramp) });
    const tree = try e.place(.{ .kind = .tree, .x = 6, .z = 0 });
    for ([_]u32{ ramp, tree }) |id| e.select(id, true);
    const Push = struct {
        fn far(_: void, p: *Placement) void {
            p.lean += 1000;
            p.lift += 1000;
            p.shape.w += 1000;
        }
    };
    e.editSelection({}, Push.far);
    try testing.expectEqual(world.limits(.tree, .lean).?[1], e.map.get(tree).?.lean);
    try testing.expectEqual(world.limits(.tree, .lift).?[1], e.map.get(tree).?.lift);
    try testing.expectEqual(world.limits(.ramp, .w).?[1], e.map.get(ramp).?.shape.w);
}

test "duplicating at a cap is refused" {
    var e = Editor{};
    defer e.deinit();
    for (0..arena.max_braziers) |i| _ = try e.place(.{ .kind = .brazier, .x = @as(f32, @floatFromInt(i)) * 2, .z = 0 });
    e.select(e.map.placements.items[0].id, false);
    try e.duplicateSelection();
    try testing.expectEqual(@as(usize, arena.max_braziers), e.map.count(.brazier));
}

test "undoing a Color slider gesture restores the looks exactly, on the same stack as map edits" {
    var e = Editor{};
    defer e.deinit();
    const before = wardrobe.Looks{};
    var after = before;
    after.leaves.red = 17;
    after.leaves.hue = 201;
    _ = try e.place(.{ .kind = .tree, .x = 1, .z = 1 });
    e.changeLooks(before, after);
    try e.bankLooks();
    e.changeLooks(after, after);
    try e.bankLooks();
    try testing.expectEqual(@as(usize, 2), e.history.entries.items.len);
    const undone = (try e.undo()).?;
    try testing.expectEqual(before, undone.after);
    try testing.expectEqual(@as(usize, 1), e.map.placements.items.len);
    const redone = (try e.redo()).?;
    try testing.expectEqual(after, redone.after);
    _ = try e.undo();
    try testing.expect(try e.undo() == null);
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
}

test "the orbit camera keeps its pitch inside the clamp and zooms by one step a notch" {
    var o = Orbit{};
    o.look(0, -10000);
    try testing.expectEqual(Orbit.max_pitch, o.pitch);
    o.look(0, 10000);
    try testing.expectEqual(Orbit.min_pitch, o.pitch);
    const d = o.dist;
    o.zoom(1);
    try testing.expectApproxEqAbs(d * (1 - Orbit.zoom_step), o.dist, 0.0001);
    try testing.expect(o.eye().y > o.target.y);
    o.look(0, -10000);
    const c = o.camera();
    try testing.expect(o.dist * @sin(-o.pitch) > @cos(o.pitch) * c.fovy / 2);
}

test "camera pan travels the same distance over one second at different frame rates" {
    for ([_]usize{ 30, 60, 120 }) |fps| {
        var orbit = Orbit{ .yaw = 0, .dist = 10 };
        const dt = 1 / @as(f32, @floatFromInt(fps));
        for (0..fps) |_| orbit.pan(1, 1, dt);
        try testing.expectApproxEqAbs(@as(f32, -12), orbit.target.x, 0.0001);
        try testing.expectApproxEqAbs(@as(f32, 12), orbit.target.z, 0.0001);
    }
}

test "a ground brush paints the visible part of an edge cell and skips cells beyond the floor" {
    var e = Editor{};
    defer e.deinit();
    e.setFloor(8.25, 8);
    try e.beginStroke();
    e.paint(4.2, 0, false);
    try e.endStroke();
    try testing.expect(!e.dirty);
    try e.beginStroke();
    e.paint(4.1, 3.9, false);
    try e.endStroke();
    const levels = &e.map.terrain.levels;
    try testing.expectEqual(e.brush.level, levels[terrain.cellAt(4.1, 3.9).?]);
    try testing.expectEqual(@as(i8, 0), levels[terrain.cellAt(4.6, 3.9).?]);
    try testing.expectEqual(@as(i8, 0), levels[terrain.cellAt(4.1, 4.1).?]);
}

test "a brush remembers only edited rows and retains their first values" {
    var e = Editor{};
    defer e.deinit();
    e.arm(.{ .cover = .dirt });
    e.brush.radius = 0.25;
    const cell = terrain.cellAt(0.25, 0.25).?;
    e.map.terrain.cover[cell] = .loam;
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    e.paint(0.25, 0.25, true);
    e.paint(0.25, 0.25, false);
    const rows = &e.stroke.?.rows;
    try testing.expectEqual(@as(usize, 1), rows.get(.cover).count());
    try testing.expectEqual(@as(usize, 1), rows.get(.border).count());
    try testing.expectEqual(@as(usize, 0), rows.get(.levels).count() + rows.get(.water).count());
    try e.endStroke();
    _ = try e.undo();
    try testing.expectEqual(terrain.Cover.loam, e.map.terrain.cover[cell]);
    try testing.expectEqual(terrain.Border.inherit, e.map.terrain.border[cell]);
    _ = try e.redo();
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover[cell]);
    try testing.expectEqual(e.brush.border, e.map.terrain.border[cell]);
    const buffer = e.stroke_buffer.?;
    try e.beginStroke();
    try testing.expect(e.stroke.?.before == buffer);
    try testing.expectEqual(@as(usize, 0), e.stroke.?.rows.get(.cover).count());
}

test "the ground menu's Paint ground changes levels while a cover is armed" {
    var e = Editor{};
    defer e.deinit();
    e.armed = .{ .cover = .dirt };
    e.brush = .{ .level = 2, .radius = 0.25 };
    try e.perform(.paint, v(1.25, 0, 2.25));
    const c = terrain.cellAt(1.25, 2.25).?;
    try testing.expectEqual(@as(i8, 2), e.map.terrain.levels[c]);
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover[c]);
}

test "a sculpt stroke rounds a terrace junction and undo restores the old ground" {
    var e = Editor{};
    defer e.deinit();
    e.brush.radius = 0.25;
    for ([_]struct { x: f32, z: f32, level: i8 }{
        .{ .x = 0.25, .z = -0.25, .level = 2 },
        .{ .x = 0.25, .z = 0.25, .level = 3 },
    }) |stroke| {
        e.brush.level = stroke.level;
        try e.perform(.paint, v(stroke.x, 0, stroke.z));
    }
    const tip = terrain.cellAt(0.25, 0.25).?;
    try std.testing.expectEqual(@as(i8, 3), e.map.terrain.levels[tip]);
    try std.testing.expectEqual(2 * terrain.step, e.groundNow().rise(0.01, 0.01));
    try std.testing.expectEqual(3 * terrain.step, e.groundNow().rise(0.25, 0.25));
    _ = try e.undo();
    try std.testing.expectEqual(@as(f32, 0), e.groundNow().rise(0.01, 0.01));
    _ = try e.redo();
    try std.testing.expectEqual(2 * terrain.step, e.groundNow().rise(0.01, 0.01));
}

test "a map edit drains leaked and buried water together and undo restores both" {
    var e = Editor{};
    defer e.deinit();
    const buried = terrain.cellAt(0.25, 0.25).?;
    const leaked = terrain.cellAt(2.25, 0.25).?;
    const pond = terrain.cellAt(4.25, 0.25).?;
    e.map.terrain.water[buried] = 0;
    e.map.terrain.water[leaked] = 1;
    e.map.terrain.levels[pond] = -1;
    e.map.terrain.water[pond] = 0;
    try testing.expect(e.groundNow().stranded_water);
    _ = try e.place(.{ .kind = .grass, .x = 0, .z = 0 });
    try testing.expect(!e.groundNow().stranded_water);
    try testing.expectEqual(terrain.dry, e.map.terrain.water[buried]);
    try testing.expectEqual(terrain.dry, e.map.terrain.water[leaked]);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water[pond]);
    _ = try e.undo();
    try testing.expect(e.groundNow().stranded_water);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water[buried]);
    try testing.expectEqual(@as(i8, 1), e.map.terrain.water[leaked]);
}

test "map title and script edits leave authored water alone" {
    var e = Editor{};
    defer e.deinit();
    const leaked = terrain.cellAt(2.25, 0.25).?;
    e.map.terrain.water[leaked] = 1;
    try testing.expect(e.groundNow().stranded_water);

    try e.setMapTitle("New title");
    var script = scripting.Script{};
    defer script.deinit();
    _ = try script.addFlag();
    try e.replaceScript(&script);
    try testing.expectEqual(@as(i8, 1), e.map.terrain.water[leaked]);

    _ = try e.undo();
    _ = try e.undo();
    try testing.expectEqual(@as(i8, 1), e.map.terrain.water[leaked]);
    try testing.expectEqual(@as(usize, 0), e.map.script.flags.items.len);
    try testing.expectEqual(@as(usize, 0), e.map.name.len);
}

test "a wall torch snaps outward on a rotated wall and both torch lights survive a map round trip" {
    var e = Editor{};
    defer e.deinit();
    const wall = Placement{ .kind = .wall, .x = 2, .z = 3, .yaw = 90, .shape = .{ .w = 1.6, .d = 0.4, .top = 2 } };
    _ = try e.place(wall);
    const box = arena.siteOf(wall).bounds();
    const at = box.world(0.5, box.d + 0.15);
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(at.x, at.y);
    const mount = e.ghost.?;
    const next = arena.brazierOf(mount);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    try testing.expectApproxEqAbs(box.d, box.local(mount.x, mount.z).y, 0.0001);
    try testing.expect(box.local(next.pos.x, next.pos.z).y > box.d + 0.25);
    _ = try e.place(mount);
    _ = try e.place(.{ .kind = .standing_torch, .x = -2, .z = -2 });
    const saved = try e.map.text();
    defer gpa.free(saved);
    var loaded = try world.parse(saved);
    defer loaded.deinit();
    const area = try arena.testArena();
    defer area.destroy();
    try area.load(&loaded);
    try testing.expectEqual(@as(usize, 2), area.braziers().len);
    try testing.expectEqual(arena.FireKind.wall_torch, area.braziers()[0].kind);
    try testing.expectEqual(arena.FireKind.standing_torch, area.braziers()[1].kind);
}

test "a cave ghost gets the same cliff corner as the placed mouth" {
    const cave = @import("cave.zig");
    var e = Editor{};
    defer e.deinit();
    terrain.paint(&e.map, -2, 1, 0, 2, 1);
    terrain.paint(&e.map, 1, 2, 0, 2, -1);
    e.arm(.{ .kind = .cave });
    e.rollGhost(0.125, -0.25);
    const ghost = e.ghost.?;
    const before = e.builtGround().rise(0.965, 0.035);
    try testing.expect(cave.site(ghost, e.builtGround()) == null);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    var preview = e.prospectiveCliff(ghost).?;
    try testing.expectEqual(before, e.builtGround().rise(0.965, 0.035));
    const id = (try e.placeGhost()).?;
    const placed = cave.site(e.map.at(id).?, e.groundNow()).?;
    preview.id = id;
    try testing.expectEqual(preview, placed);
}

test "a wall torch plate rests against a leaned wall" {
    var e = Editor{};
    defer e.deinit();
    const wall = Placement{ .kind = .wall, .x = 0, .z = 0, .lean = 30, .shape = .{ .w = 1.6, .d = 0.35, .top = 2.5 } };
    _ = try e.place(wall);
    const site = arena.siteOf(wall);
    const plate = site.pose(v(0, arena.Brazier.wall_plate_height, site.d));
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(plate.x, plate.z + 0.1);
    const torch = arena.brazierOf(e.ghost.?);
    const contact = torch.world(v(0, arena.Brazier.wall_plate_height, 0));
    const unposed = site.unpose(contact);
    try testing.expectApproxEqAbs(site.d, unposed.z, 0.0001);
    try testing.expectApproxEqAbs(arena.Brazier.wall_plate_height, unposed.y, 0.0001);
}

test "re-rolling or duplicating a mounted wall torch keeps it facing out from the wall" {
    var e = Editor{};
    defer e.deinit();
    const wall = Placement{ .kind = .wall, .x = 2, .z = 3, .yaw = 90, .shape = .{ .w = 1.6, .d = 0.4, .top = 2 } };
    _ = try e.place(wall);
    const box = arena.siteOf(wall).bounds();
    const at = box.world(0.5, box.d + 0.15);
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(at.x, at.y);
    const mount = e.ghost.?;
    const torch = try e.place(mount);
    e.select(torch, false);
    try e.rerollSelection();
    try testing.expectEqual(mount.yaw, e.map.get(torch).?.yaw);
    try e.duplicateSelection();
    try testing.expectEqual(mount.yaw, e.map.get(e.selection.items[0]).?.yaw);
}

test "wall torch snapping stays on the floor and releases the wall's pose" {
    var e = Editor{};
    defer e.deinit();
    e.map.floor_d = world.max_floor;
    const edge = e.map.halfZ();
    _ = try e.place(.{ .kind = .wall, .x = 0, .z = edge - 0.1, .lift = 0.75, .shape = .{ .w = 1.6, .d = 0.4, .top = 2 } });
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(0, 0);
    const free_yaw = e.ghost.?.yaw;
    e.rollGhost(0, edge - 0.6);
    try testing.expectEqual(@as(f32, 0.75), e.ghost.?.lift);
    e.rollGhost(0, edge);
    try testing.expectEqual(edge, e.ghost.?.z);
    try testing.expectEqual(@as(f32, 0), e.ghost.?.lift);
    try testing.expectEqual(free_yaw, e.ghost.?.yaw);
    try testing.expect(world.accepted(e.ghost.?));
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

test "restyling a dirt border without changing its cover supports undo and redo" {
    var e = Editor{};
    defer e.deinit();
    e.armed = .{ .cover = .dirt };
    const c = terrain.cellAt(0.25, 0.25).?;
    for ([_]terrain.Border{ .straight, .frayed }) |border| {
        e.brush.border = border;
        try e.beginStroke();
        e.paint(0.25, 0.25, false);
        try e.endStroke();
    }
    _ = try e.undo();
    try testing.expectEqual(terrain.Border.straight, e.groundNow().cells[c].border);
    _ = try e.redo();
    try testing.expectEqual(terrain.Border.frayed, e.groundNow().cells[c].border);
    try testing.expectEqual(terrain.Cover.dirt, e.groundNow().cells[c].cover);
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

test "an own look reaches the selected objects of the lead's model as one undo step" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = Editor{};
    defer e.deinit();
    const a = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    const b = try e.place(.{ .kind = .tree, .x = 6, .z = 0 });
    const snag = try e.place(.{ .kind = .snag, .x = -6, .z = 0 });
    e.select(a, false);
    e.select(b, true);
    e.select(snag, true);
    const before = (wardrobe.Looks{}).leaves;
    for ([_]u8{ 9, 11 }) |red| {
        try std.testing.expect(try e.tailor(.leaves, before, .{ .slider = .{ .which = .red, .value = red } }));
    }
    try e.endGesture();
    for ([_]u32{ a, b }) |id| {
        const own = e.map.at(id).?.tailoring.of(.leaves);
        try std.testing.expectEqual(@as(usize, 1), own.set.count());
        try std.testing.expectEqual(@as(u8, 11), own.over(before).red);
    }
    try std.testing.expect(e.map.at(snag).?.tailoring.empty());
    _ = try e.undo();
    for ([_]u32{ a, b }) |id| try std.testing.expect(e.map.at(id).?.tailoring.empty());
    _ = try e.redo();
    try std.testing.expect(!e.map.at(b).?.tailoring.empty());
    try e.untailor(.leaves);
    for ([_]u32{ a, b }) |id| try std.testing.expect(e.map.at(id).?.tailoring.empty());
}

test "an own look the shader has no room for is refused and leaves the map as it was" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = Editor{};
    defer e.deinit();
    for (0..wardrobe.max_cuts) |i| {
        var p = Placement{ .kind = .grass, .x = 0, .z = 0 };
        const own = p.tailoring.at(.blades);
        own.set = .initMany(&.{ .red, .green });
        own.values.red = @intCast(i % 256);
        own.values.green = @intCast(i / 256);
        _ = try e.map.add(p);
    }
    const plain = try e.map.add(.{ .kind = .grass, .x = 1, .z = 0 });
    e.select(plain, false);
    const before = (wardrobe.Looks{}).blades;
    try std.testing.expect(!try e.tailor(.blades, before, .{ .slider = .{ .which = .blue, .value = before.blue +% 1 } }));
    try std.testing.expect(e.map.at(plain).?.tailoring.empty() and e.gesture == null);
    try std.testing.expect(std.mem.startsWith(u8, e.message.constSlice(), "Refused"));
}
