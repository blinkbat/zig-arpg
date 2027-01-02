const std = @import("std");
const enum_fields = @import("enum_fields.zig");
const text_format = @import("text_format.zig");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_items = @import("map_items.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const world_store = @import("world_store.zig");
const world = @import("world.zig");
const sim = @import("game.zig");
const arena = @import("arena.zig");
const travel = @import("cave_travel.zig");
const fixture = @import("game_fixture.zig");
const driver = @import("driver.zig");
const calc = @import("calc.zig");
const loot_model = @import("loot.zig");
const rest_model = @import("rest.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const map_files = @import("map_files.zig");
const preview = @import("save_preview.zig");
const MapSlots = @import("saved_slots.zig").MapSlots;
const rl = @import("raylib");
const progression = @import("progression.zig");
const sim_time = @import("sim_time.zig");

const V = rl.Vector3;
const v = V.init;

pub const Slot = enum(usize) {
    one = 0,
    two = 1,
    three = 2,

    pub fn number(slot: Slot) usize {
        return @intFromEnum(slot) + 1;
    }

    fn path(slot: Slot) []const u8 {
        return switch (slot) {
            inline else => |which| comptime std.fmt.comptimePrint("save-{d}.json", .{which.number()}),
        };
    }
};
pub const count = std.enums.values(Slot).len;
pub const Summary = struct {
    const play_time = text_format.Format("{d}:{d:0>2}:{d:0>2}", .{ u64, u6, u6 });
    pub const PlayTimeBuffer = play_time.Buffer;

    area: map_names.Name,
    crystal_name: map_names.Name = map_names.no_name,
    play_seconds: ?u64 = null,
    thumbnail: ?rl.Texture2D = null,

    pub fn playTime(summary: Summary, buffer: *PlayTimeBuffer) [:0]const u8 {
        const seconds = summary.play_seconds orelse return "—";
        return play_time.print(buffer, .{ seconds / 3600, @intCast(seconds / 60 % 60), @intCast(seconds % 60) });
    }
};

pub const Status = union(enum) {
    empty,
    ready: Summary,
    unreadable,

    pub fn deinit(status: *Status) void {
        if (status.* == .ready) {
            if (status.ready.thumbnail) |image| rl.unloadTexture(image);
        }
        status.* = .empty;
    }
};

fn validArea(area: map_names.Name) bool {
    return map_names.nameFits(area) and calc.validText(area.constSlice());
}

fn displayArea(map: ?*const world.World, name: []const u8, pos: V) map_names.Name {
    if (map) |w| {
        if (w.areas.titleAt(.{ pos.x, pos.z })) |title| return title;
        const label = w.name.constSlice();
        if (label.len != 0 and validArea(w.name) and !map_files.sameName(label, name)) return w.name;
        for (w.script.triggers.items) |*trigger| {
            if (!trigger.enabled or !trigger.event.oneShot()) continue;
            for (trigger.actions.items()) |*action| {
                if (action.kind != .show_title or action.text.items().len == 0) continue;
                const area = map_names.boundedName(action.text.items());
                if (validArea(area)) return area;
            }
        }
    }
    var area = map_names.boundedName(name);
    var capitalize = true;
    for (area.slice()) |*c| {
        if (c.* == '_' or c.* == '-') c.* = ' ';
        if (capitalize) c.* = std.ascii.toUpper(c.*);
        capitalize = c.* == ' ';
    }
    return area;
}
const version = 10;
const version_before_needlepoint = 9;
const version_before_full_access_mark = 8;
const version_before_variants = 6;
const version_before_world = 5;
const version_before_side_paths = 4;
const version_before_ring_slots = 3;
const version_before_flasks = 2;
const version_before_hookshot = 1;
const byte_limit = 32 * 1024 * 1024 + preview.encoded_size + 32;
const bridge_capacity = arena.PlacementCap.bridges.limit();
const cave_limit = arena.PlacementCap.caves.limit();
const legacy_pickup_item: map_items.Item = .cracked_fragment;

const SavedBud = struct {
    map: map_names.Name,
    pos: V,
    fragments: u16,

    fn capture(bud: crystalline_bud.Bud, root: []const u8) ?SavedBud {
        const name = if (bud.map) |*map| map.constSlice() else root;
        if (!map_names.validDestination(name)) return null;
        return .{ .map = map_names.boundedName(name), .pos = bud.pos, .fragments = bud.fragments };
    }

    fn restore(saved: SavedBud, name: map_names.Name, time: f32) ?crystalline_bud.Bud {
        if (!map_names.validName(saved.map) or saved.fragments == 0 or
            !std.math.isFinite(saved.pos.x) or !std.math.isFinite(saved.pos.y) or !std.math.isFinite(saved.pos.z)) return null;
        return .{
            .map = if (map_files.sameName(saved.map.constSlice(), name.constSlice())) null else saved.map,
            .pos = saved.pos,
            .fragments = saved.fragments,
            .born = time - crystalline_bud.grow_time,
        };
    }
};

const Chest = struct {
    x: f32,
    z: f32,
    item: map_items.Item,
    y: ?f32 = null,
    loot: ?map_items.Loot = null,
    turn: ?arena.masonry.Turn = null,
    collected: bool,

    fn of(at: arena.Chest.Anchor, collected: bool) Chest {
        var saved: Chest = undefined;
        inline for (std.meta.fields(arena.Chest.Anchor)) |field| @field(saved, field.name) = @field(at, field.name);
        saved.collected = collected;
        return saved;
    }

    fn anchor(c: Chest) arena.Chest.Anchor {
        var at: arena.Chest.Anchor = undefined;
        inline for (std.meta.fields(arena.Chest.Anchor)) |field| @field(at, field.name) = @field(c, field.name);
        return at;
    }

    fn matches(saved: Chest, at: arena.Chest) bool {
        return saved.anchor().matches(at);
    }
};

const Pickup = struct {
    pos: [2]f32,
    loot: map_items.Loot,

    fn matches(saved: Pickup, item: *const loot_model.GroundPickup) bool {
        return saved.pos[0] == item.pos.x and saved.pos[1] == item.pos.z and saved.loot.sameKinds(item.loot);
    }
};

fn Claims(comptime Saved: type) type {
    return struct {
        entries: []const ?Saved,
        first: usize = 0,
        taken: @import("list.zig").Flags = .{},

        fn deinit(c: *@This()) void {
            c.taken.deinit();
        }

        fn take(c: *@This(), key: anytype) ?Saved {
            while (c.first < c.entries.len and (c.entries[c.first] == null or c.taken.isSet(c.first))) c.first += 1;
            for (c.entries[c.first..], c.first..) |entry, i| {
                const saved = entry orelse continue;
                if (c.taken.isSet(i) or !saved.matches(key)) continue;
                if (i == c.first) c.first += 1 else c.taken.set(i);
                return saved;
            }
            return null;
        }
    };
}

fn claims(entries: anytype) Claims(@typeInfo(std.meta.Elem(@TypeOf(entries))).optional.child) {
    return .{ .entries = entries };
}

test "checkpoint claims skip gaps while retaining earlier unmatched sites and duplicate placements" {
    const p = map_placement.Placement{ .kind = .ladder, .x = 1, .z = 0 };
    const q = map_placement.Placement{ .kind = .ladder, .x = 2, .z = 0 };
    const entries = [_]?Ladder{ null, .of(&p, 0.25), null, .of(&q, 0.5), .of(&p, 1), null };
    var sites = claims(&entries);
    defer sites.deinit();
    try std.testing.expectEqual(@as(f32, 0.5), sites.take(&q).?.drop);
    try std.testing.expect(sites.take(&q) == null);
    try std.testing.expectEqual(@as(f32, 0.25), sites.take(&p).?.drop);
    try std.testing.expectEqual(@as(f32, 1), sites.take(&p).?.drop);
    try std.testing.expect(sites.take(&p) == null);
    try std.testing.expectEqual(entries.len, sites.first);
}

const Boulder = struct {
    x: f32,
    z: f32,
    seed: u64,
    group: map_names.Name,
    age: f32,
    shape: ?Shape = null,

    const Shape = struct {
        roll_to: ?[2]f32,
        yaw: f32,
        lean: f32,
        lean_dir: f32,
        scale: f32,
        lift: f32,

        fn of(p: *const map_placement.Placement) Shape {
            return .{
                .roll_to = p.roll_to,
                .yaw = p.yaw,
                .lean = p.lean,
                .lean_dir = p.lean_dir,
                .scale = p.scale,
                .lift = p.lift,
            };
        }
    };

    fn of(p: *const map_placement.Placement, age: f32) Boulder {
        return .{ .x = p.x, .z = p.z, .seed = p.seed, .group = p.location_name, .age = age, .shape = .of(p) };
    }

    fn matches(saved: Boulder, p: *const map_placement.Placement) bool {
        return saved.x == p.x and saved.z == p.z and saved.seed == p.seed and
            map_names.sameLabel(saved.group.constSlice(), p.location_name.constSlice()) and
            (saved.shape == null or std.meta.eql(saved.shape.?, Shape.of(p)));
    }
};

const Vine = struct {
    x: f32,
    z: f32,
    kind: map_placement.Kind,
    seed: u64,

    fn of(p: *const map_placement.Placement) Vine {
        return .{ .x = p.x, .z = p.z, .kind = p.kind, .seed = p.seed };
    }

    fn matches(saved: Vine, p: *const map_placement.Placement) bool {
        return std.meta.eql(saved, of(p));
    }
};

const Gate = struct {
    x: f32,
    z: f32,
    yaw: f32,
    seed: u64,
    lift: f32,

    fn of(p: *const map_placement.Placement, lift: f32) Gate {
        return .{ .x = p.x, .z = p.z, .yaw = p.yaw, .seed = p.seed, .lift = lift };
    }

    fn matches(saved: Gate, p: *const map_placement.Placement) bool {
        return std.meta.eql(saved, of(p, saved.lift));
    }
};

const Ladder = struct {
    x: f32,
    z: f32,
    yaw: f32,
    drop: f32,

    fn of(p: *const map_placement.Placement, drop: f32) Ladder {
        return .{ .x = p.x, .z = p.z, .yaw = p.yaw, .drop = drop };
    }

    fn matches(saved: Ladder, p: *const map_placement.Placement) bool {
        return std.meta.eql(saved, of(p, saved.drop));
    }
};

const Bridge = struct {
    x: f32,
    z: f32,
    yaw: f32,
    w: f32,
    d: f32,
    kind: map_placement.Kind,
    seed: u64,
    fell_from_far: bool,
    progress: ?f32,
    broken: [arena.bridge.Hoist.sides.len]bool = @splat(false),

    fn of(p: *const map_placement.Placement, held: arena.bridge.Progress) Bridge {
        return .{
            .x = p.x,
            .z = p.z,
            .yaw = p.yaw,
            .w = p.shape.w,
            .d = p.shape.d,
            .kind = p.kind,
            .seed = p.seed,
            .fell_from_far = p.fell_from_far,
            .progress = held.fall,
            .broken = held.broken,
        };
    }

    fn state(saved: Bridge) arena.bridge.Progress {
        return .{ .fall = saved.progress, .broken = saved.broken };
    }

    fn matches(saved: Bridge, p: *const map_placement.Placement) bool {
        return std.meta.eql(saved, of(p, saved.state()));
    }
};

const Boss = struct {
    kind: arena.FoeKind,
    x: f32,
    z: f32,

    fn matches(saved: Boss, p: *const map_placement.Placement) bool {
        return p.kind.spawnKind() == saved.kind and p.x == saved.x and p.z == saved.z;
    }
};

pub const MapProgress = struct {
    const ScriptState = @import("script.zig").Runtime.Checkpoint;

    comptime {
        checkArrayLengths(Bridge, .{ .broken = 2 });
        checkArrayLengths(ScriptState, .{ .flags = 32, .conversations = 96, .triggers = 48, .ready = 48, .steps = 48, .crossings = 48 });
    }

    fn checkArrayLengths(comptime T: type, comptime lengths: anytype) void {
        inline for (@typeInfo(@TypeOf(lengths)).@"struct".fields) |field| {
            if (@typeInfo(@FieldType(T, field.name)).array.len != @field(lengths, field.name)) {
                @compileError("Preserve the checkpoint array length or migrate " ++ @typeName(T) ++ "." ++ field.name);
            }
        }
    }

    chests: MapSlots(?Chest, arena.max_chests, null) = .{},
    pickups: MapSlots(?[2]f32, arena.max_items, null) = .{},
    pickup_items: ?MapSlots(map_items.Item, arena.max_items, legacy_pickup_item) = null,
    pickup_loot: ?MapSlots(?map_items.Loot, arena.max_items, null) = null,
    cleared_vines: MapSlots(u32, cave_limit, map_placement.unplaced_id) = .{},
    vine_sites: MapSlots(?Vine, cave_limit, null) = .{},
    boulders: MapSlots(?Boulder, arena.max_props, null) = .{},
    bridges: MapSlots(?Bridge, bridge_capacity, null) = .{},
    gates: MapSlots(?Gate, arena.max_gates, null) = .{},
    ladders: MapSlots(?Ladder, arena.terrain.max_ladders, null) = .{},
    script: ScriptState = .{},
    bosses: MapSlots(?Boss, arena.max_spawns, null) = .{},
    exploration: @import("vision.zig").Exploration = .{},

    fn deinit(state: *const MapProgress, gpa: std.mem.Allocator) void {
        inline for (std.meta.fields(MapProgress)) |field| {
            if (field.type == ScriptState) continue;
            const value = &@field(state, field.name);
            if (comptime @typeInfo(field.type) == .optional) {
                if (value.*) |*held| held.deinit(gpa);
            } else value.deinit(gpa);
        }
    }

    fn dupe(state: *const MapProgress, gpa: std.mem.Allocator) !MapProgress {
        var copy = MapProgress{};
        errdefer copy.deinit(gpa);
        inline for (std.meta.fields(MapProgress)) |field| {
            const value = &@field(state, field.name);
            if (field.type == ScriptState) {
                @field(copy, field.name) = value.*;
            } else if (comptime @typeInfo(field.type) == .optional) {
                if (value.*) |*held| @field(copy, field.name) = try held.dupe(gpa);
            } else @field(copy, field.name) = try value.dupe(gpa);
        }
        return copy;
    }

    fn capture(state: *MapProgress, g: *const sim.Game, map: *const world.World, progress: *const arena.LayoutProgress) !void {
        const gpa = travel.allocator;
        state.script = .capture(&g.script, &map.script, g.chests.constSlice());
        for (g.chests.constSlice(), 0..) |*c, i| {
            if (c.opened == null) continue;
            try state.chests.put(gpa, i, .of(c.checkpointAnchor(g.chests.constSlice()), c.collected != null));
        }
        var n: usize = 0;
        for (g.items.constSlice()) |*item| {
            if (item.dropped or item.collected == null) continue;
            if (state.pickup_items == null) state.pickup_items = .{};
            try state.pickups.put(gpa, n, .{ item.pos.x, item.pos.z });
            try state.pickup_items.?.put(gpa, n, item.loot.savedTag());
            if (item.loot.beyondTag()) |loot| {
                if (state.pickup_loot == null) state.pickup_loot = .{};
                try state.pickup_loot.?.put(gpa, n, loot);
            }
            n += 1;
        }
        for (g.caves.constSlice(), 0..) |*c, i| {
            if (c.hp != 0 or !c.at.hasVines()) continue;
            const source = map.at(c.at.id) orelse continue;
            try state.vine_sites.put(gpa, i, .of(&source));
        }
        var bridge: usize = 0;
        var gate: usize = 0;
        var spawn: usize = 0;
        var killed: usize = 0;
        for (map.placements.items) |*p| {
            switch (arena.PlacementCap.of(p.kind) orelse continue) {
                .bridges => {
                    const held = progress.bridges.constSlice()[bridge];
                    if (held.touched()) try state.bridges.put(gpa, bridge, .of(p, held));
                    bridge += 1;
                },
                .gates => {
                    if (progress.gates.constSlice()[gate]) |lift| try state.gates.put(gpa, gate, .of(p, lift));
                    gate += 1;
                },
                .spawns => {
                    if (g.defeated_bosses.isSet(spawn)) {
                        try state.bosses.put(gpa, killed, .{ .kind = p.kind.spawnKind().?, .x = p.x, .z = p.z });
                        killed += 1;
                    }
                    spawn += 1;
                },
                else => {},
            }
        }
        for (progress.boulders.constSlice(), 0..) |b, i| {
            const age = b.age orelse continue;
            const p = map.at(b.id) orelse continue;
            try state.boulders.put(gpa, i, .of(&p, age));
        }
        for (progress.ladders.constSlice(), 0..) |ladder, i| {
            const p = map.at(ladder.id) orelse continue;
            try state.ladders.put(gpa, i, .of(&p, ladder.drop));
        }
        state.exploration = try .capture(&g.vision, gpa);
    }

    fn validate(state: *const MapProgress) !void {
        for (state.boulders.items) |entry| if (entry) |boulder| {
            if (!finiteIn(boulder.age, 0, std.math.floatMax(f32)) or !map_names.nameFits(boulder.group)) return error.InvalidCheckpointBoulder;
        };
        if (!fractionsIn(state.bridges.items, "progress")) return error.InvalidCheckpointBridge;
        if (!fractionsIn(state.gates.items, "lift")) return error.InvalidCheckpointGate;
        if (!fractionsIn(state.ladders.items, "drop")) return error.InvalidCheckpointLadder;
        for (state.bosses.held()) |entry| if (entry) |boss| {
            if (!@import("foe.zig").tuning(boss.kind).boss or !terrain_grid.largest_floor.contains(boss.x, boss.z)) return error.InvalidCheckpointBoss;
        };
    }

    fn defeatedSlots(state: *const MapProgress, map: *const world.World) arena.DefeatedBosses {
        var defeated = arena.DefeatedBosses.initEmpty();
        if (state.bosses.held().len == 0) return defeated;
        var bosses = claims(state.bosses.items);
        defer bosses.deinit();
        var slot: usize = 0;
        for (map.placements.items) |*p| {
            if (!p.kind.foe()) continue;
            if (slot == arena.max_spawns) break;
            if (bosses.take(p) != null) defeated.set(slot);
            slot += 1;
        }
        return defeated;
    }

    pub fn layoutProgress(state: *const MapProgress, map: *const world.World) !arena.LayoutProgress {
        var progress = arena.LayoutProgress{};
        const defeated = state.defeatedSlots(map);
        var bridges = claims(state.bridges.items);
        defer bridges.deinit();
        var gates = claims(state.gates.items);
        defer gates.deinit();
        var boulders = claims(state.boulders.items);
        defer boulders.deinit();
        var ladders = claims(state.ladders.items);
        defer ladders.deinit();
        for (map.placements.items) |*p| {
            switch (arena.PlacementCap.of(p.kind) orelse continue) {
                .bridges => try progress.bridges.append(if (bridges.take(p)) |bridge| bridge.state() else .{}),
                .gates => {
                    const saved = if (p.kind == .iron_gate) gates.take(p) else null;
                    try progress.gates.append(if (saved) |gate| gate.lift else null);
                    if (p.kind == .fog_door) {
                        const target = map.bossTarget(p.boss) orelse continue;
                        if (target.slot < arena.max_spawns and defeated.isSet(target.slot)) {
                            progress.fog_doors[progress.gates.len - 1] = .{ .boss = target.slot, .cleared = true, .opacity = 0 };
                        }
                    }
                },
                .props => if (p.isDropBoulder()) {
                    if (boulders.take(p)) |boulder| try progress.boulders.append(.{ .id = p.id, .age = boulder.age });
                },
                .ladders => if (p.raised) {
                    if (ladders.take(p)) |ladder| try progress.ladders.append(.{ .id = p.id, .drop = ladder.drop });
                },
                else => {},
            }
        }
        return progress;
    }

    fn pickupContents(state: *const MapProgress, i: usize) map_items.Loot {
        if (state.pickup_loot) |*loot| if (loot.get(i)) |contents| return contents;
        return .one(if (state.pickup_items) |*items| items.get(i) else legacy_pickup_item);
    }

    pub fn enter(state: *const MapProgress, g: *sim.Game, map: *const world.World, area: *arena.Arena) void {
        g.enterSavedMap(area, state.defeatedSlots(map));
        state.exploration.restore(&g.vision) catch |err| std.log.warn("Cannot restore exploration ({s})", .{@errorName(err)});
        const past = g.time - @max(@import("chest.zig").open_time, loot_model.collect_fade);
        var chests = claims(state.chests.items);
        defer chests.deinit();
        for (g.chests.slice()) |*c| {
            const saved = chests.take(c.at) orelse continue;
            c.opened = past;
            if (saved.collected) c.collected = past;
        }
        const pickups = @import("list.zig").allocator.alloc(?Pickup, state.pickups.items.len) catch @panic("Out of memory for saved pickups");
        defer @import("list.zig").allocator.free(pickups);
        for (state.pickups.items, pickups, 0..) |entry, *pickup, i| {
            pickup.* = if (entry) |pos| .{ .pos = pos, .loot = state.pickupContents(i) } else null;
        }
        var unclaimed = claims(pickups);
        defer unclaimed.deinit();
        for (g.items.slice()) |*item| {
            if (unclaimed.take(item) != null) item.collected = past;
        }
        var vines = claims(state.vine_sites.items);
        defer vines.deinit();
        for (g.caves.slice()) |*c| {
            if (!c.at.hasVines() or c.at.id == map_placement.unplaced_id) continue;
            if (std.mem.indexOfScalar(u32, state.cleared_vines.items, c.at.id) != null) {
                c.hp = 0;
                continue;
            }
            const placement = map.at(c.at.id) orelse continue;
            if (vines.take(&placement) != null) c.hp = 0;
        }
        state.script.restore(&g.script, &map.script, g.chests.constSlice());
    }
};

pub const OtherMaps = struct {
    const Entry = struct {
        map: map_names.Name,
        progress: MapProgress = .{},

        fn destroy(entry: *Entry) void {
            entry.progress.deinit(travel.allocator);
            travel.allocator.destroy(entry);
        }
    };
    entries: std.BoundedArray(*Entry, 256) = .{},

    pub fn jsonStringify(maps: OtherMaps, jw: anytype) !void {
        try jw.write(maps.entries.constSlice());
    }

    pub fn jsonParse(gpa: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !OtherMaps {
        var maps = OtherMaps{};
        maps.entries.len = @intCast(try @import("saved_slots.zig").readArray(*Entry, &maps.entries.buffer, gpa, source, options));
        return maps;
    }

    pub fn deinit(maps: *const OtherMaps) void {
        for (maps.entries.constSlice()) |entry| entry.destroy();
    }

    pub fn forget(maps: *OtherMaps, restored: *const MapProgress) void {
        for (maps.entries.constSlice(), 0..) |entry, i| {
            if (&entry.progress == restored) {
                maps.entries.swapRemove(i).destroy();
                return;
            }
        }
        unreachable;
    }

    pub fn find(maps: *const OtherMaps, name: []const u8) ?*const MapProgress {
        for (maps.entries.constSlice()) |entry| {
            if (map_files.sameName(entry.map.constSlice(), name)) return &entry.progress;
        }
        return null;
    }

    fn add(maps: *OtherMaps, name: map_names.Name) !*MapProgress {
        const entry = try travel.allocator.create(Entry);
        errdefer travel.allocator.destroy(entry);
        entry.* = .{ .map = name };
        try maps.entries.append(entry);
        return &entry.progress;
    }

    fn copy(maps: *OtherMaps, entry: *const Entry) !void {
        const progress = try maps.add(entry.map);
        progress.* = try entry.progress.dupe(travel.allocator);
    }

    fn cloneValidated(maps: *const OtherMaps, current: []const u8) !OtherMaps {
        var result = OtherMaps{};
        errdefer result.deinit();
        for (maps.entries.constSlice()) |entry| {
            if (!map_names.validName(entry.map)) return error.InvalidCheckpointMap;
            const name = entry.map.constSlice();
            if (map_files.sameName(name, current) or result.find(name) != null) return error.DuplicateCheckpointMap;
            try entry.progress.validate();
            try result.copy(entry);
        }
        return result;
    }

    fn capture(maps: *OtherMaps, routes: *const travel.Travel, root: *const world.World, root_name: []const u8) !void {
        if (routes.root_game) |parked| {
            if (map_names.validDestination(root_name)) {
                const progress = try maps.add(map_names.boundedName(root_name));
                try progress.capture(&parked.game, root, &parked.progress);
            }
        }
        for (routes.visits.items) |visit| {
            const parked = visit.parked orelse continue;
            const progress = try maps.add(visit.name);
            try progress.capture(&parked.game, visit.map, &parked.progress);
        }
        for (routes.pending_maps.entries.constSlice()) |entry| try maps.copy(entry);
    }
};

pub const Checkpoint = struct {
    const SeenItems = enum_fields.Flags(map_items.Item);
    version: u16 = version_before_flasks,
    map: map_names.Name,
    display_area: ?map_names.Name = null,
    snapshot: []const u8 = "",
    play_seconds: ?u64 = null,
    spawn: rest_model.Respawn,
    phase: f32,
    character: progression.Character,
    crystalline_bud: ?SavedBud = null,
    arrows: u8,
    lantern: bool,
    sword_equip_tip_pending: ?bool = null,
    dodge_tip_seen: ?bool = null,
    damage_tip_seen: ?bool = null,
    seen_items: ?SeenItems = null,
    links: travel.Returns = .{},
    return_maps: []travel.ReturnMap = &.{},
    local: MapProgress = .{},
    other_maps: OtherMaps = .{},

    pub fn capture(g: *const sim.Game, root: *const world.World, root_name: []const u8, phase: f32, routes: *const travel.Travel, area: *const arena.Arena) !Checkpoint {
        const name = routes.name(root_name);
        const map = routes.map(root);
        if (!map_names.validDestination(name)) return error.UnnamedCheckpointMap;
        const spawn = g.respawn orelse return error.NoCheckpoint;
        var state = Checkpoint{
            .version = version,
            .map = map_names.boundedName(name),
            .display_area = displayArea(map, name, spawn.pos),
            .spawn = spawn,
            .phase = phase,
            .character = g.character(),
            .crystalline_bud = if (g.traveler.bud) |bud| SavedBud.capture(bud, root_name) else null,
            .arrows = g.traveler.arrows,
            .lantern = g.traveler.lantern,
            .sword_equip_tip_pending = if (g.traveler.tips.sword.waiting_for_equip) true else null,
            .dodge_tip_seen = if (g.traveler.tips.dodge.seen) true else null,
            .damage_tip_seen = if (g.traveler.tips.damage.seen) true else null,
            .links = try routes.checkpointLinks(g.caves.constSlice()),
        };
        var seen_items: SeenItems = .{};
        for (std.enums.values(map_items.Item)) |item| enum_fields.at(&seen_items, item).* = g.traveler.loot_notices.seen.contains(item);
        state.seen_items = seen_items;
        errdefer state.deinit();
        state.return_maps = try routes.checkpointReturnMaps(root_name, &state.links);
        const progress = area.layoutProgress();
        try state.local.capture(g, map, &progress);
        try state.other_maps.capture(routes, root, root_name);
        return state;
    }

    pub fn deinit(state: *const Checkpoint) void {
        std.heap.page_allocator.free(state.snapshot);
        travel.allocator.free(state.return_maps);
        state.local.deinit(travel.allocator);
        state.other_maps.deinit();
    }

    fn renameMap(state: *Checkpoint, before: []const u8, after: []const u8) !bool {
        var rename = map_names.Rename{ .before = before, .after = after };
        const untitled = displayArea(null, state.map.constSlice(), state.spawn.pos);
        if (rename.follow(&state.map)) {
            if (state.display_area) |*area| if (std.mem.eql(u8, area.constSlice(), untitled.constSlice())) {
                area.* = displayArea(null, after, state.spawn.pos);
            };
        }
        for (state.other_maps.entries.constSlice()) |entry| _ = rename.follow(&entry.map);
        state.links.renameMap(&rename);
        for (state.return_maps) |*entry| {
            _ = rename.follow(&entry.map);
            entry.links.renameMap(&rename);
        }
        if (state.crystalline_bud) |*bud| {
            if (map_names.validName(bud.map)) _ = rename.follow(&bud.map);
        }
        if (rename.changed and rename.occupied) return error.MapNameInUse;
        return rename.changed;
    }

    pub fn summary(state: *const Checkpoint, maps: ?*const world_store.Store) Summary {
        const name = state.map.constSlice();
        const area = state.display_area orelse area: {
            const store = maps orelse break :area displayArea(null, name, state.spawn.pos);
            var map = store.load(name) catch break :area displayArea(null, name, state.spawn.pos);
            defer map.deinit();
            break :area displayArea(&map, name, state.spawn.pos);
        };
        return .{ .area = area, .crystal_name = state.spawn.crystal_name, .play_seconds = state.play_seconds };
    }

    pub fn menuSummary(state: *const Checkpoint, maps: ?*const world_store.Store) Summary {
        var result = state.summary(maps);
        result.thumbnail = preview.texture(state.snapshot);
        return result;
    }

    pub fn layoutProgress(state: *const Checkpoint, map: *const world.World) !arena.LayoutProgress {
        return state.local.layoutProgress(map);
    }

    pub fn restore(state: *Checkpoint, g: *sim.Game, map: *const world.World, routes: *travel.Travel, area: *arena.Arena) void {
        state.local.enter(g, map, area);
        g.restoreCharacter(state.character);
        g.traveler.bud = if (state.crystalline_bud) |saved| saved.restore(state.map, g.time) else null;
        g.seatBud(area);
        g.face = state.spawn.face;
        g.respawn = .{ .pos = g.pos, .face = g.face, .crystal_name = state.spawn.crystal_name };
        routes.rememberCrystal();
        g.traveler.rested = true;
        g.traveler.arrows = state.arrows;
        g.traveler.lantern = state.lantern or state.character.gear_access != .all;
        g.traveler.tips.sword = .{ .waiting_for_equip = state.sword_equip_tip_pending orelse false };
        g.traveler.tips.dodge = .{ .seen = state.dodge_tip_seen orelse false };
        g.traveler.tips.damage = .{ .seen = state.damage_tip_seen orelse false };
        if (state.seen_items) |items| {
            for (std.enums.values(map_items.Item)) |item| {
                if (enum_fields.at(&items, item).*) g.traveler.loot_notices.seen.insert(item);
            }
        } else {
            if (state.character.gear_access != .all and state.character.gear_access.allows(.sword)) g.traveler.loot_notices.seen.insert(.sword);
            for (state.local.chests.items) |entry| {
                const chest = entry orelse continue;
                if (chest.collected) g.traveler.loot_notices.see(chest.anchor().contents());
            }
            for (state.local.pickups.items, 0..) |entry, i| {
                if (entry != null) g.traveler.loot_notices.see(state.local.pickupContents(i));
            }
        }
        routes.restoreReturns(g, &state.links, map);
        routes.restoreReturnMaps(&state.return_maps);
        routes.pending_maps.deinit();
        routes.pending_maps = state.other_maps;
        state.other_maps = .{};
        driver.prime(g, state.phase, area);
    }
};

fn finiteIn(x: f32, lo: f32, hi: f32) bool {
    return std.math.isFinite(x) and x >= lo and x <= hi;
}

fn fractionsIn(entries: anytype, comptime field: []const u8) bool {
    for (entries) |entry| if (entry) |saved| if (@as(?f32, @field(saved, field))) |share| if (!finiteIn(share, 0, 1)) return false;
    return true;
}

fn fieldName(comptime T: type, comptime field: std.meta.FieldEnum(T)) []const u8 {
    return @tagName(field);
}

fn parseCheckpoint(bytes: []const u8) !std.json.Parsed(Checkpoint) {
    const gpa = std.heap.page_allocator;
    return std.json.parseFromSlice(Checkpoint, gpa, bytes, .{}) catch |err| switch (err) {
        error.UnknownField, error.InvalidEnumTag => {
            var older = try std.json.parseFromSlice(std.json.Value, gpa, bytes, .{});
            defer older.deinit();
            try updateNames(&older.value, false);
            if (older.value == .object and !older.value.object.contains("local")) {
                var local = std.json.ObjectMap.init(older.arena.allocator());
                inline for (std.meta.fieldNames(MapProgress)) |key| {
                    if (older.value.object.fetchOrderedRemove(key)) |entry| try local.put(key, entry.value);
                }
                try older.value.object.put("local", .{ .object = local });
            }
            const updated = try std.json.stringifyAlloc(gpa, older.value, .{});
            defer gpa.free(updated);
            return std.json.parseFromSlice(Checkpoint, gpa, updated, .{ .allocate = .alloc_always });
        },
        else => return err,
    };
}

const retired_spell = "arc";
const retired_scroll = retired_spell ++ "_scroll";
const retired_names = [_][]const u8{ retired_spell, retired_scroll };

fn updateNames(value: *std.json.Value, loot: bool) !void {
    switch (value.*) {
        .object => |*fields| {
            for (retired_names) |name| _ = fields.orderedRemove(name);
            if (fields.getPtr(fieldName(progression.Character, .memorized))) |spell| {
                if (spell.* == .string and std.mem.eql(u8, spell.string, retired_spell)) spell.* = .null;
            }
            for (fields.keys(), fields.values()) |*key, *field| {
                key.* = if (std.mem.eql(u8, key.*, "souls"))
                    fieldName(SavedBud, .fragments)
                else if (std.mem.eql(u8, key.*, "soul_bud"))
                    fieldName(Checkpoint, .crystalline_bud)
                else
                    map_items.migratedLootTag(key.*) orelse key.*;
                try updateNames(field, std.mem.eql(u8, key.*, fieldName(Chest, .item)) or std.mem.eql(u8, key.*, fieldName(MapProgress, .pickup_items)));
            }
            try fields.reIndex();
        },
        .array => |*entries| for (entries.items) |*entry| try updateNames(entry, loot),
        .string => |tag| if (loot) {
            value.* = .{ .string = if (std.mem.eql(u8, tag, retired_scroll)) @tagName(legacy_pickup_item) else map_items.migratedLootTag(tag) orelse tag };
        },
        else => {},
    }
}

fn read(dir: std.fs.Dir, slot: Slot) !Checkpoint {
    const bytes = try dir.readFileAlloc(std.heap.page_allocator, slot.path(), byte_limit);
    defer std.heap.page_allocator.free(bytes);
    return decode(bytes);
}

fn migrateGearAccess(access: progression.GearAccess, saved_version: u16) progression.GearAccess {
    const last_full_version: u16 = switch (@intFromEnum(access)) {
        0x00ff => version_before_hookshot,
        0x01ff => version_before_variants,
        0x7dff => version_before_full_access_mark,
        0x7fff => version_before_needlepoint,
        else => return access,
    };
    return if (saved_version <= last_full_version) .all else access;
}

fn decode(bytes: []const u8) !Checkpoint {
    var parsed = try parseCheckpoint(bytes);
    defer parsed.deinit();
    const state = &parsed.value;
    if (state.version < version_before_hookshot or state.version > version) return error.UnsupportedSaveVersion;
    state.character.gear_access = migrateGearAccess(state.character.gear_access, state.version);
    if (state.version <= version_before_flasks) state.character.flask_capacity = 3;
    if (state.version <= version_before_ring_slots) state.character.rings.unlocked = @import("rings.zig").Rings.slots;
    if (state.version <= version_before_side_paths) try state.character.tree.migrateSidePaths();
    state.version = version;
    if (!state.character.tree.valid()) return error.InvalidPassiveTree;
    if (!state.character.belt.valid(state.character.pouch)) return error.InvalidBelt;
    if (state.character.flask_capacity == 0 or state.character.flask_life > state.character.flask_capacity) return error.InvalidFlaskAllotment;
    if (!state.character.loadout.allowedBy(state.character.gear_access)) return error.InvalidLoadout;
    if (!state.character.outfit.valid()) return error.InvalidOutfit;
    if (!state.character.rings.valid()) return error.InvalidRings;
    if (state.character.memorized) |spell| if (!state.character.scrolls.owns(spell)) return error.InvalidMemorizedSpell;
    if (!map_names.validName(state.map)) return error.InvalidCheckpointMap;
    if (state.display_area) |name| if (!validArea(name) or
        (map_files.sameName(state.map.constSlice(), map_bundle.intro_map) and std.mem.eql(u8, name.constSlice(), "Mirevein Coast")))
    {
        state.display_area = null;
    };
    const crystal = &state.spawn.crystal_name;
    if (!map_names.nameFits(crystal.*) or !map_names.validTitle(crystal.constSlice())) crystal.* = map_names.no_name;
    if (!state.links.valid()) return error.InvalidCheckpointLinks;
    for (state.return_maps) |*entry| if (!entry.valid()) return error.InvalidCheckpointLinks;
    if (!finiteIn(state.phase, 0, 1) or state.phase == 1) return error.InvalidCheckpointTime;
    const pos = state.spawn.pos;
    const face = state.spawn.face;
    if (!terrain_grid.largest_floor.contains(pos.x, pos.z) or !std.math.isFinite(pos.y) or
        face.y != 0 or !std.math.approxEqAbs(f32, calc.lengthXZ(face), 1, 0.001)) return error.InvalidCheckpointPosition;
    try state.local.validate();
    var checkpoint = state.*;
    checkpoint.other_maps = try state.other_maps.cloneValidated(state.map.constSlice());
    errdefer checkpoint.other_maps.deinit();
    checkpoint.local = try state.local.dupe(travel.allocator);
    errdefer checkpoint.local.deinit(travel.allocator);
    checkpoint.return_maps = try travel.allocator.dupe(travel.ReturnMap, state.return_maps);
    errdefer travel.allocator.free(checkpoint.return_maps);
    checkpoint.snapshot = if (state.snapshot.len == preview.encoded_size) try std.heap.page_allocator.dupe(u8, state.snapshot) else "";
    return checkpoint;
}

pub fn load(slot: Slot) !Checkpoint {
    var dir = try world_store.storeRoot(null, false);
    defer dir.close();
    return read(dir, slot);
}

fn write(dir: std.fs.Dir, slot: Slot, state: *const Checkpoint, publication: world_store.Publication) !void {
    try world_store.writeJsonAtomic(dir, slot.path(), state, byte_limit, publication);
}

pub const MapRename = struct {
    dir: ?std.fs.Dir = null,
    updates: std.BoundedArray(world_store.FileUpdate, count) = .{},
    skipped: std.EnumSet(Slot) = .{},

    pub fn prepare(store: *const world_store.Store, before: []const u8, after: []const u8) !MapRename {
        const root = if (@import("builtin").is_test) store.root orelse return error.MissingTestDirectory else null;
        var rename = MapRename{};
        errdefer rename.deinit();
        rename.dir = world_store.storeRoot(root, false) catch |err| switch (err) {
            error.FileNotFound => return rename,
            else => return err,
        };
        const dir = rename.dir.?;
        for (std.enums.values(Slot)) |slot| {
            const bytes = dir.readFileAlloc(std.heap.page_allocator, slot.path(), byte_limit) catch |err| switch (err) {
                error.FileNotFound => continue,
                else => {
                    std.log.warn("Cannot read slot {d} for a map rename ({s})", .{ slot.number(), @errorName(err) });
                    return error.SaveReadFailed;
                },
            };
            defer std.heap.page_allocator.free(bytes);
            var state = decode(bytes) catch |err| switch (err) {
                error.OutOfMemory => return err,
                else => {
                    std.log.warn("Slot {d} skipped in a map rename ({s})", .{ slot.number(), @errorName(err) });
                    rename.skipped.insert(slot);
                    continue;
                },
            };
            defer state.deinit();
            if (try state.renameMap(before, after)) {
                rename.updates.appendAssumeCapacity(try world_store.FileUpdate.json(dir, slot.path(), bytes, &state, byte_limit));
            }
        }
        return rename;
    }

    pub fn deinit(rename: *MapRename) void {
        for (rename.updates.slice()) |*update| update.deinit();
        if (rename.dir) |*dir| dir.close();
    }
};

pub const ActiveSlot = struct {
    slot: Slot,
    publication: world_store.Publication,

    pub fn save(active: *ActiveSlot, state: *const Checkpoint) !void {
        var dir = try world_store.storeRoot(null, true);
        defer dir.close();
        try active.saveTo(dir, state);
    }

    fn saveTo(active: *ActiveSlot, dir: std.fs.Dir, state: *const Checkpoint) !void {
        try write(dir, active.slot, state, active.publication);
        active.publication = .replace;
    }
};

fn blankCheckpoint(map: []const u8) Checkpoint {
    return .{ .version = version, .map = map_names.boundedName(map), .spawn = .{ .pos = calc.zero, .face = arena.facingOf(0) }, .phase = 0.4, .character = .{}, .arrows = 0, .lantern = false };
}

test "legacy checkpoints retain Fragments, Crystalline Buds and collected loot" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const state = blankCheckpoint(map_bundle.fixture_map);
    const old = .{
        .map = state.map,
        .spawn = state.spawn,
        .phase = state.phase,
        .character = .{ .souls = 73 },
        .links = .{ .map_start = .{
            .map = state.map,
            .door = 4,
            .anchor = .{ .name = "cracked_soul", .kind = "cave", .x = 1, .z = 2, .seed = 3 },
        } },
        .chests = .{.{ .item = "cracked_soul", .x = 0, .z = 0, .collected = true }},
        .soul_bud = .{ .map = state.map, .pos = calc.zero, .souls = 51 },
        .arrows = 0,
        .lantern = true,
        .seen_items = .{ .cracked_soul = true },
        .pickup_items = .{"cracked_soul"},
        .pickup_loot = .{.{ .counts = .{ .cracked_soul = 2 } }},
    };
    try world_store.writeJsonAtomic(tmp.dir, Slot.one.path(), old, byte_limit, .create);
    const saved = try read(tmp.dir, .one);
    defer saved.deinit();
    try std.testing.expectEqual(@as(u16, 73), saved.character.fragments);
    try std.testing.expectEqualStrings("cracked_soul", saved.links.map_start.?.anchor.?.name.items());
    try std.testing.expectEqual(map_items.Item.cracked_fragment, saved.local.chests.items[0].?.item);
    try std.testing.expectEqual(@as(u16, 51), saved.crystalline_bud.?.fragments);
    try std.testing.expect(saved.seen_items.?.cracked_fragment);
    try std.testing.expectEqual(map_items.Item.cracked_fragment, saved.local.pickup_items.?.get(0));
    try std.testing.expectEqual(@as(u8, 2), saved.local.pickupContents(0).count(.cracked_fragment));
    try write(tmp.dir, .one, &saved, .replace);
    const current = try tmp.dir.readFileAlloc(std.heap.page_allocator, Slot.one.path(), byte_limit);
    defer std.heap.page_allocator.free(current);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, current, "soul"));
}

test "a save from before scrolls keeps every spell, and a new one keeps only the scrolls it found" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var state = blankCheckpoint(map_bundle.fixture_map);
    state.character = .new_game;
    state.character.scrolls.collect(.firebolt);
    state.character.memorized = .firebolt;
    try write(tmp.dir, .one, &state, .create);
    const restored = try read(tmp.dir, .one);
    defer restored.deinit();
    try std.testing.expectEqual(state.character.scrolls, restored.character.scrolls);

    state.character.scrolls = .{};
    try write(tmp.dir, .one, &state, .replace);
    try std.testing.expectError(error.InvalidMemorizedSpell, read(tmp.dir, .one));

    const bytes = try tmp.dir.readFileAlloc(std.testing.allocator, Slot.one.path(), byte_limit);
    defer std.testing.allocator.free(bytes);
    var parsed = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, bytes, .{});
    defer parsed.deinit();
    try std.testing.expect(parsed.value.object.getPtr("character").?.object.orderedRemove("scrolls"));
    const older = try std.json.stringifyAlloc(std.testing.allocator, parsed.value, .{});
    defer std.testing.allocator.free(older);
    const kept = try decode(older);
    defer kept.deinit();
    try std.testing.expectEqual(progression.Scrolls.all, kept.character.scrolls);
    try std.testing.expectEqual(progression.Spell.firebolt, kept.character.memorized.?);
}

test "a save holding the retired Arc spell loses only that spell" {
    const state = blankCheckpoint(map_bundle.fixture_map);
    const old = .{
        .version = version,
        .map = state.map,
        .spawn = state.spawn,
        .phase = state.phase,
        .character = .{
            .fragments = 73,
            .memorized = "arc",
            .scrolls = .{ .owned = .{ .firebolt = true, .arc = true } },
        },
        .arrows = 6,
        .lantern = true,
        .seen_items = .{ .sword = true, .arc_scroll = true },
        .chests = .{.{ .x = 1, .z = 2, .item = "arc_scroll", .collected = true }},
        .pickups = .{.{ 1, 2 }},
        .pickup_items = .{"arc_scroll"},
        .pickup_loot = .{.{ .counts = .{ .arc_scroll = 1, .murkberry = 2 } }},
    };
    const bytes = try std.json.stringifyAlloc(std.testing.allocator, old, .{});
    defer std.testing.allocator.free(bytes);
    const saved = try decode(bytes);
    defer saved.deinit();
    try std.testing.expectEqual(null, saved.character.memorized);
    try std.testing.expect(saved.character.scrolls.owns(.firebolt));
    try std.testing.expectEqual(@as(u16, 73), saved.character.fragments);
    try std.testing.expectEqual(@as(u8, 6), saved.arrows);
    try std.testing.expectEqual(Checkpoint.SeenItems{ .sword = true }, saved.seen_items.?);
    try std.testing.expectEqual(legacy_pickup_item, saved.local.chests.items[0].?.item);
    try std.testing.expectEqual(@as(u8, 2), saved.local.pickupContents(0).count(.murkberry));
    try std.testing.expectEqual(@as(u16, 2), saved.local.pickupContents(0).total());
}

test "checkpoint equipment respects unique weapons and full access" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var state = blankCheckpoint(map_bundle.fixture_map);
    state.character = .new_game;
    state.character.gear_access = .sword;
    state.character.loadout.put(.left, 0, .sword);
    state.character.loadout.put(.right, 1, .sword);
    try write(tmp.dir, .one, &state, .create);
    try std.testing.expectError(error.InvalidLoadout, read(tmp.dir, .one));
    for (map_items.Loot.items) |item| {
        const gear = item.gear() orelse continue;
        switch (gear) {
            .weapon => |weapon| state.character.gear_access = state.character.gear_access.unlock(weapon),
            .armor => |piece| {
                const before = state.character.outfit.at(piece.slot());
                state.character.outfit.wear(piece.slot(), piece);
                try std.testing.expectEqual(before, state.character.outfit.at(piece.slot()));
                state.character.outfit.collect(piece);
                state.character.outfit.wear(piece.slot(), piece);
            },
            .ring => |ring| {
                state.character.rings.wear(0, ring);
                try std.testing.expectEqual(null, state.character.rings.slotOf(ring));
                state.character.rings.collect(ring);
                state.character.rings.wear(0, ring);
            },
            .scroll => |spell| state.character.scrolls.collect(spell),
        }
    }
    for (std.enums.values(progression.Item)) |item| try std.testing.expect(state.character.gear_access.allows(item));
    try write(tmp.dir, .one, &state, .replace);
    try std.testing.expectError(error.InvalidLoadout, read(tmp.dir, .one));
    state.character.gear_access = .all;
    try std.testing.expectEqual(progression.Scrolls.all, state.character.scrolls);
    try write(tmp.dir, .one, &state, .replace);
    const restored = try read(tmp.dir, .one);
    defer restored.deinit();
    try std.testing.expectEqual(state.character.loadout, restored.character.loadout);
    try std.testing.expectEqual(state.character.outfit, restored.character.outfit);
    try std.testing.expectEqual(state.character.rings, restored.character.rings);
    var doubled = state;
    doubled.character.rings.worn = @splat(state.character.rings.worn[0]);
    try write(tmp.dir, .one, &doubled, .replace);
    try std.testing.expectError(error.InvalidRings, read(tmp.dir, .one));
    state.character.outfit.owned = .{};
    try write(tmp.dir, .one, &state, .replace);
    try std.testing.expectError(error.InvalidOutfit, read(tmp.dir, .one));
}

test "new characters keep one ring slot and older saves keep rings worn in all four" {
    var state = blankCheckpoint(map_bundle.fixture_map);
    state.character = .new_game;
    const fresh = try std.json.stringifyAlloc(std.testing.allocator, state, .{});
    defer std.testing.allocator.free(fresh);
    const saved = try decode(fresh);
    defer saved.deinit();
    try std.testing.expectEqual(@as(u8, 1), saved.character.rings.unlocked);

    const old = .{
        .version = version_before_ring_slots,
        .map = state.map,
        .spawn = state.spawn,
        .phase = state.phase,
        .character = .{ .rings = .{
            .owned = .{ .copper_band = true },
            .worn = .{ null, null, null, "copper_band" },
        } },
        .arrows = 0,
        .lantern = true,
    };
    const bytes = try std.json.stringifyAlloc(std.testing.allocator, old, .{});
    defer std.testing.allocator.free(bytes);
    const restored = try decode(bytes);
    defer restored.deinit();
    try std.testing.expectEqual(@as(u8, 4), restored.character.rings.unlocked);
    try std.testing.expectEqual(@as(usize, 3), restored.character.rings.slotOf(.copper_band).?);
}

test "old side paths return only detached points and leave the next price alone" {
    var state = blankCheckpoint(map_bundle.fixture_map);
    state.version = version_before_side_paths;
    const tree = &state.character.tree;
    tree.unspent = 1;
    for ([_]progression.NodeId{ .strength, .hardy, .mending, .dexterity, .endurance, .fletching }) |id| tree.owned |= @as(u128, 1) << @intCast(@intFromEnum(id));
    const bytes = try std.json.stringifyAlloc(std.testing.allocator, state, .{});
    defer std.testing.allocator.free(bytes);
    const restored = try decode(bytes);
    defer restored.deinit();
    const after = restored.character.tree;
    try std.testing.expect(after.valid() and after.has(.strength) and after.has(.fletching));
    try std.testing.expect(!after.has(.hardy) and !after.has(.mending));
    try std.testing.expectEqual(@as(u8, 3), after.unspent);
    try std.testing.expectEqual(tree.level(), after.level());
    try std.testing.expectEqual(tree.price(), after.price());
}

test "old saves keep their three flask charges and new saves validate their allotment" {
    var state = blankCheckpoint(map_bundle.fixture_map);
    for ([_]u16{ version_before_hookshot, version_before_flasks }) |old_version| {
        const old = .{
            .version = old_version,
            .map = state.map,
            .spawn = state.spawn,
            .phase = state.phase,
            .character = .{ .flask_life = 2 },
            .arrows = 0,
            .lantern = true,
        };
        const bytes = try std.json.stringifyAlloc(std.testing.allocator, old, .{});
        defer std.testing.allocator.free(bytes);
        const saved = try decode(bytes);
        defer saved.deinit();
        try std.testing.expectEqual(@as(u8, 3), saved.character.flask_capacity);
        try std.testing.expectEqual(@as(u8, 2), saved.character.flask_life);
        try std.testing.expectEqual(@import("consumables.zig").Belt{}, saved.character.belt);
    }
    state.character.flask_life = 2;
    const invalid = try std.json.stringifyAlloc(std.testing.allocator, state, .{});
    defer std.testing.allocator.free(invalid);
    try std.testing.expectError(error.InvalidFlaskAllotment, decode(invalid));
}

test "a save from before the hookshot keeps its full access and no later save gains one" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var state = blankCheckpoint(map_bundle.fixture_map);
    state.character = .new_game;
    const everything_before: progression.GearAccess = @enumFromInt(0xff);
    const full_before_mark = 0x7dff;
    for ([_]struct { version: u16, access: progression.GearAccess, restored: progression.GearAccess }{
        .{ .version = version_before_hookshot, .access = everything_before, .restored = .all },
        .{ .version = version_before_hookshot, .access = .sword, .restored = .sword },
        .{ .version = version_before_variants, .access = @enumFromInt(0x1ff), .restored = .all },
        .{ .version = version, .access = @enumFromInt(0x1ff), .restored = @enumFromInt(0x1ff) },
        .{ .version = version_before_needlepoint, .access = @enumFromInt(0x7fff), .restored = .all },
        .{ .version = version, .access = @enumFromInt(0x7fff), .restored = @enumFromInt(0x7fff) },
        .{ .version = version_before_full_access_mark, .access = @enumFromInt(full_before_mark), .restored = .all },
        .{ .version = version_before_needlepoint, .access = @enumFromInt(full_before_mark), .restored = @enumFromInt(full_before_mark) },
        .{ .version = version, .access = @enumFromInt(full_before_mark), .restored = @enumFromInt(full_before_mark) },
        .{ .version = version, .access = everything_before, .restored = everything_before },
    }, 0..) |saved, i| {
        state.version = saved.version;
        state.character.gear_access = saved.access;
        try write(tmp.dir, .one, &state, if (i == 0) .create else .replace);
        const restored = try read(tmp.dir, .one);
        defer restored.deinit();
        try std.testing.expectEqual(saved.restored, restored.character.gear_access);
        try std.testing.expectEqual(@as(u16, version), restored.version);
    }
    try std.testing.expect(!everything_before.allows(.hookshot));
}

test "a first checkpoint preserves a slot filled after New Game was selected" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var first = ActiveSlot{ .slot = .one, .publication = .create };
    var second = first;
    var state = blankCheckpoint(map_bundle.fixture_map);
    state.character = .new_game;
    state.lantern = true;

    try first.saveTo(tmp.dir, &state);
    state.character.fragments = 12;
    try std.testing.expectError(error.PathAlreadyExists, second.saveTo(tmp.dir, &state));
    try std.testing.expectEqual(world_store.Publication.create, second.publication);
    const original = try read(tmp.dir, .one);
    defer original.deinit();
    try std.testing.expectEqual(@as(u16, 0), original.character.fragments);

    try first.saveTo(tmp.dir, &state);
    const updated = try read(tmp.dir, .one);
    defer updated.deinit();
    try std.testing.expectEqual(@as(u16, 12), updated.character.fragments);
}

pub fn scan(maps: *const world_store.Store) [count]Status {
    var result: [count]Status = undefined;
    for (std.enums.values(Slot)) |slot| {
        const status = &result[@intFromEnum(slot)];
        const state = load(slot) catch |err| {
            status.* = if (err == error.FileNotFound) .empty else .unreadable;
            continue;
        };
        defer state.deinit();
        status.* = .{ .ready = state.menuSummary(maps) };
    }
    return result;
}

test "a preview travels with its own save and a refused replacement leaves it untouched" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var pixels: [preview.encoded_size]u8 = @splat('A');
    var state = blankCheckpoint(map_bundle.fixture_map);
    state.character = .new_game;
    state.lantern = true;
    state.snapshot = &pixels;
    try write(tmp.dir, .one, &state, .create);
    pixels[0] = 'B';
    try write(tmp.dir, .two, &state, .create);
    try std.testing.expectError(error.PathAlreadyExists, write(tmp.dir, .one, &state, .create));
    const one = try read(tmp.dir, .one);
    defer one.deinit();
    const two = try read(tmp.dir, .two);
    defer two.deinit();
    try std.testing.expectEqual(@as(u8, 'A'), one.snapshot[0]);
    try std.testing.expectEqualSlices(u8, &pixels, two.snapshot);
    state.snapshot = "";
    try write(tmp.dir, .one, &state, .replace);
    const replaced = try read(tmp.dir, .one);
    defer replaced.deinit();
    try std.testing.expectEqual(@as(usize, 0), replaced.snapshot.len);
}

test "the crystal name stays with the area through seated changes, leaving and loading" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    map.areas.base = map_names.boundedName("Coast");
    try map.areas.rebuild(map.floor());
    map.start.z = 1.9;
    _ = try map.add(.{ .kind = .crystal, .x = 6, .z = 0, .crystal_name = map_names.boundedName("Pier") });
    _ = try map.add(.{ .kind = .crystal, .x = 0, .z = 0, .crystal_name = map_names.boundedName("High Tide") });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var routes = travel.Travel{};
    defer routes.deinit();
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.resting != null);
    while (!g.atCrystal()) g.update(.{}, area);
    try std.testing.expect(g.allotFlasks(1));
    const seated = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &routes, area);
    defer seated.deinit();
    try std.testing.expectEqualStrings("High Tide", seated.summary(null).crystal_name.constSlice());
    g.leaveCrystal();
    while (g.resting != null) g.update(.{}, area);
    const state = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &routes, area);
    defer state.deinit();
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);
    defer saved.deinit();
    const summary = saved.summary(null);
    try std.testing.expectEqualStrings("Coast", summary.area.constSlice());
    try std.testing.expectEqualStrings("High Tide", summary.crystal_name.constSlice());
    try area.loadPlayable(&map, saved.spawn.pos);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expectEqualStrings("High Tide", g.respawn.?.crystal_name.constSlice());
}

test "crystal checkpoints round trip independently and restore collected chests and pickups" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .chest, .x = 3, .z = 3, .loot = .one(.sword) });
    _ = try map.add(.{ .kind = .chest, .x = 3, .z = 3, .yaw = 180, .loot = .one(.sword) });
    const separate = try map.add(.{ .kind = .chest, .x = 4, .z = 4 });
    _ = try map.add(.{ .kind = .cracked_fragment, .x = -3, .z = 3 });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = v(-2, 0, -3), .face = arena.facingOf(90) };
    g.chests.slice()[1].opened = g.time;
    g.collectChestLoot(1);
    g.chests.slice()[2].opened = g.time;
    const hud = @import("hud.zig");
    const hud_tips = @import("hud_tips.zig");
    try std.testing.expect(hud_tips.stepSwordTip(&g, .{ .confirm = true }, .zero(), hud.View.reference, 0.2));
    g.pos = g.items.constSlice()[0].pos;
    g.update(.{ .interact = true }, area);
    for (0..sim_time.ticksOf(@import("vision.zig").TerrainFade.seconds) + 1) |_| g.update(.{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.items.constSlice()[0].opacity(g.time));
    g.traveler.fragments = 29;
    g.traveler.flask_capacity = 3;
    g.traveler.flask_life = 3;
    g.traveler.bud = .{ .pos = v(2, 0, -3), .fragments = 40 };
    g.traveler.arrows = 4;
    g.traveler.lantern = false;
    g.traveler.tips.dodge.seen = true;
    var routes = travel.Travel{};
    defer routes.deinit();
    var state = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &routes, area);
    defer state.deinit();
    state.play_seconds = 3925;
    try write(tmp.dir, .one, &state, .replace);
    state.character.fragments = 77;
    try write(tmp.dir, .three, &state, .replace);
    try std.testing.expectError(error.FileNotFound, read(tmp.dir, .two));
    const third = try read(tmp.dir, .three);
    defer third.deinit();
    try std.testing.expectEqual(@as(u16, 77), third.character.fragments);
    var saved = try read(tmp.dir, .one);
    defer saved.deinit();
    try std.testing.expectEqual(Checkpoint.SeenItems{ .sword = true, .cracked_fragment = true }, saved.seen_items.?);
    const summary = saved.summary(&.{ .root = null });
    var duration: Summary.PlayTimeBuffer = undefined;
    try std.testing.expectEqualStrings("Test Fixture", summary.area.constSlice());
    try std.testing.expectEqualStrings("1:05:25", summary.playTime(&duration));
    const longest = Summary{ .area = summary.area, .play_seconds = std.math.maxInt(u64) };
    try std.testing.expectEqualStrings("5124095576030431:00:15", longest.playTime(&duration));
    map.get(separate).?.yaw = 90;
    try area.loadPlayable(&map, saved.spawn.pos);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(saved.spawn.pos, g.pos);
    try std.testing.expectEqual(saved.spawn.face, g.face);
    try std.testing.expectEqual(@as(u16, 29), g.traveler.fragments);
    try std.testing.expectEqual(3, g.traveler.beltCount(.life));
    try std.testing.expectEqual(0, g.traveler.beltCount(.mana));
    try std.testing.expectEqual(@as(u16, 40), g.localBud().?.fragments);
    try std.testing.expectEqual(v(2, 0, -3), g.localBud().?.pos);
    try std.testing.expectEqual(@as(f32, 1), g.localBud().?.growth(g.time));
    try std.testing.expectEqual(@as(u8, 4), g.traveler.arrows);
    try std.testing.expect(!g.traveler.tips.sword.active and g.traveler.tips.sword.waiting_for_equip);
    try std.testing.expect(g.traveler.tips.dodge.seen and !g.traveler.tips.dodge.active);
    try std.testing.expect(g.traveler.loot_notices.seen.contains(.sword) and g.traveler.loot_notices.seen.contains(.cracked_fragment));
    try std.testing.expect(g.traveler.loot_notices.popups.len == 0 and g.traveler.loot_notices.toasts.len == 0);
    try std.testing.expect(g.items.constSlice()[0].collected != null);
    g.pos = g.items.constSlice()[0].pos;
    try std.testing.expect(g.reachable(area) == null);
    try std.testing.expect(!g.traveler.lantern and g.chests.constSlice()[1].collected != null and g.script.started);
    try std.testing.expect(g.chests.constSlice()[0].opened == null);
    try std.testing.expect(g.chests.constSlice()[2].opened != null);
    var tutorial = saved;
    tutorial.character = .new_game;
    tutorial.dodge_tip_seen = null;
    tutorial.seen_items = null;
    tutorial.restore(&g, &map, &routes, area);
    try std.testing.expect(g.traveler.lantern and g.weapon() == .empty);
    try std.testing.expect(!g.traveler.tips.dodge.seen);
    try std.testing.expect(g.traveler.loot_notices.seen.contains(.sword) and g.traveler.loot_notices.seen.contains(.cracked_fragment));
    state.spawn.face = calc.zero;
    try write(tmp.dir, .two, &state, .replace);
    try std.testing.expectError(error.InvalidCheckpointPosition, read(tmp.dir, .two));
    state.spawn.face = saved.spawn.face;
    state.links.doors.items[1] = .{ .arrival = 1, .source = .{ .map = state.map, .door = 2 } };
    try write(tmp.dir, .two, &state, .replace);
    try std.testing.expectError(error.InvalidCheckpointLinks, read(tmp.dir, .two));
}

test "custom ground and chest loot grants equipment and survives checkpoints" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.testArena();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    var ground = map_items.Loot.one(.buckler);
    ground.set(.arrows, 12);
    ground.set(.empty_flask, 1);
    ground.set(.murkberry, 3);
    const pickup = try map.add(.{ .kind = .cracked_fragment, .x = -3, .z = 3, .loot = ground });
    var chest = map_items.Loot.one(.spear);
    chest.set(.arrows, 20);
    chest.set(.empty_flask, 2);
    chest.set(.cracked_fragment, 3);
    chest.set(.murkberry, 2);
    chest.set(.brineberry, 3);
    chest.set(.firebomb, 4);
    chest.set(.poison_vial, 5);
    chest.set(.ice_arrows, 9);
    const field_items = [_]map_items.Item{ .rancid_meat, .glowcap_morsel, .smokebomb, .firefly_wax, .duskroot, .crystal_echo, .chipped_fragment, .balanced_fragment, .prismatic_fragment, .bloodcap, .pitch_jar };
    for (field_items, 6..) |item, held| chest.set(item, @intCast(held));
    _ = try map.add(.{ .kind = .chest, .x = 3, .z = 3, .loot = chest });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.restoreCharacter(.new_game);
    g.traveler.arrows = 0;
    g.respawn = .{ .pos = g.pos, .face = g.face };
    g.pos = g.items.constSlice()[0].pos;
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u8, 12), g.traveler.arrows);
    g.chests.slice()[0].opened = g.time;
    g.collectChestLoot(0);
    g.collectChestLoot(0);
    try std.testing.expectEqual(@as(u8, 4), g.traveler.flask_capacity);
    try std.testing.expectEqual(@as(u8, 1), g.traveler.life_flasks);
    try std.testing.expect(g.traveler.gear_access.allows(.buckler) and g.traveler.gear_access.allows(.spear));
    try std.testing.expect(!g.traveler.gear_access.allows(.sword));
    try std.testing.expectEqual(@as(u8, 32), g.traveler.arrows);
    try std.testing.expectEqual(@as(u16, 3), g.traveler.pouch.count(.cracked_fragment));
    try std.testing.expect(g.traveler.loot_notices.seen.contains(.buckler) and g.traveler.loot_notices.seen.contains(.spear));
    try std.testing.expectEqual(@as(u16, 20), g.traveler.loot_notices.toasts.constSlice()[0].count);
    try std.testing.expectEqual(5, g.traveler.beltCount(.murkberry));
    g.traveler.ammo = .ice;
    g.traveler.belt.put(4, .murkberry);
    g.traveler.belt.put(3, .brineberry);
    g.traveler.belt.put(2, .firebomb);
    g.traveler.belt.put(1, .poison_vial);
    g.traveler.belt.index = 4;

    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &routes, area);
    defer state.deinit();
    try std.testing.expectEqual(@as(u16, 0xc0), @intFromEnum(state.character.gear_access));
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);
    defer saved.deinit();
    saved.restore(&g, &map, &routes, area);
    try std.testing.expect(g.traveler.gear_access.allows(.buckler) and g.traveler.gear_access.allows(.spear));
    try std.testing.expect(g.items.constSlice()[0].collected != null);
    try std.testing.expect(g.chests.constSlice()[0].collected != null);
    try std.testing.expectEqual(@as(u8, 32), g.traveler.arrows);
    try std.testing.expectEqual(@as(u16, 3), g.traveler.pouch.count(.cracked_fragment));
    try std.testing.expectEqual(@as(u8, 4), g.traveler.flask_capacity);
    try std.testing.expectEqual(@as(u8, 4), g.traveler.life_flasks);
    try std.testing.expectEqual(5, g.traveler.beltCount(.murkberry));
    try std.testing.expect(g.traveler.belt.current() == .murkberry and g.traveler.belt.index == 4);
    try std.testing.expectEqual(3, g.traveler.beltCount(.brineberry));
    try std.testing.expectEqual(3, g.traveler.belt.slotOf(.brineberry).?);
    try std.testing.expectEqual(4, g.traveler.beltCount(.firebomb));
    try std.testing.expectEqual(2, g.traveler.belt.slotOf(.firebomb).?);
    try std.testing.expectEqual(5, g.traveler.beltCount(.poison_vial));
    try std.testing.expect(g.usingIce() and g.ammoCount() == 9);
    try std.testing.expectEqual(1, g.traveler.belt.slotOf(.poison_vial).?);
    for (field_items, 6..) |item, held| try std.testing.expectEqual(held, g.traveler.pouch.count(item.consumable().?));
    try std.testing.expect(g.traveler.rested);
    map.get(pickup).?.loot.set(.arrows, 13);
    try area.loadPlayable(&map, saved.spawn.pos);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(@as(u8, 13), g.items.constSlice()[0].loot.count(.arrows));
    try std.testing.expect(g.items.constSlice()[0].collected == null);
}

test "a full notebook refuses new notes without spending pickups or granting the rest twice" {
    const Note = @import("notes.zig").Note;
    const note = try Note.of("New", "");
    const loot = map_items.Loot{ .counts = .{ .arrows = 1 }, .note = note };
    const area = try @import("game_fixture.zig").arenaWith(&.{
        .{ .kind = .cracked_fragment, .x = -3, .z = 3, .loot = loot },
        .{ .kind = .chest, .x = 3, .z = 3, .loot = loot },
    });
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const slots = &g.traveler.notes.slots.items;
    @memset(slots, try Note.of("Known", ""));
    g.traveler.arrows = 0;
    g.chests.slice()[0].opened = g.time;
    g.pos = g.items.constSlice()[0].pos;
    for (0..2) |_| {
        g.collectChestLoot(0);
        g.update(.{ .interact = true }, area);
    }
    try std.testing.expect(g.items.constSlice()[0].collected == null and g.chests.constSlice()[0].collected == null);
    try std.testing.expectEqual(0, g.traveler.arrows);
    slots[0] = note;
    g.collectChestLoot(0);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(2, g.traveler.arrows);
}

test "bestiary kills survive a checkpoint and death" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.testArena();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = g.pos, .face = g.face };
    g.holdFoes(1);
    for (0..5) |_| {
        g.foes[0] = .spawn(.pib, calc.zero);
        @import("game_foes.zig").defeat(&g, &g.foes[0], area);
    }
    try std.testing.expectEqual(1, g.traveler.loot_notices.toasts.len);
    try std.testing.expectEqual(5, g.traveler.bestiary.kills(.pib));
    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &routes, area);
    defer state.deinit();
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);
    defer saved.deinit();
    g.traveler.bestiary = .{};
    saved.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(5, g.traveler.bestiary.kills(.pib));
    g.state = .dead;
    @import("game_rest.zig").rise(&g, area);
    try std.testing.expectEqual(5, g.traveler.bestiary.kills(.pib));
}

test "found notes survive a checkpoint and rewording one leaves its chest emptied" {
    const Note = @import("notes.zig").Note;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.testArena();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    const frayed = try Note.of("Frayed Note", "Do not\nopen it.");
    const diary = try Note.of("Prisoner's Diary", "Day 1");
    _ = try map.add(.{ .kind = .cracked_fragment, .x = -3, .z = 3, .loot = .{ .note = frayed } });
    const chest = try map.add(.{ .kind = .chest, .x = 3, .z = 3, .loot = .{ .counts = .{ .arrows = 1 }, .note = diary } });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = g.pos, .face = g.face };
    g.pos = g.items.constSlice()[0].pos;
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqualStrings("Frayed Note", g.traveler.loot_notices.popups.constSlice()[0].what.name());
    g.chests.slice()[0].opened = g.time;
    g.collectChestLoot(0);
    try std.testing.expectEqualSlices(Note, &.{ frayed, diary }, g.traveler.notes.held());

    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &routes, area);
    defer state.deinit();
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);
    defer saved.deinit();
    g.traveler.notes = .{};
    map.get(chest).?.loot.note = try .of("Prisoner's Diary", "Day 1, reworded");
    try area.loadPlayable(&map, saved.spawn.pos);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expectEqualSlices(Note, &.{ frayed, diary }, g.traveler.notes.held());
    try std.testing.expect(g.items.constSlice()[0].collected != null and g.chests.constSlice()[0].collected != null);
}

test "older checkpoints get the authored area title and an unknown playtime" {
    const start = map_bundle.fixtureName("titled_areas");
    var map = try map_format.parse(
        \\version: 8
        \\floor: 20 20
        \\area_title: Coast
        \\area_border: {"title":"Quarry","path":[[-10,0],[0,-2],[10,0]],"side":"second"}
    );
    defer map.deinit();
    try std.testing.expectEqualStrings("Coast", displayArea(&map, start, calc.zero).constSlice());
    try std.testing.expectEqualStrings("Quarry", displayArea(&map, start, v(4, 0, -4)).constSlice());

    const legacy = struct {
        map: map_names.Name,
        spawn: struct { pos: V, face: V } = .{ .pos = calc.zero, .face = arena.facingOf(0) },
        phase: f32 = 0.4,
        character: progression.Character = .{},
        arrows: u8 = 0,
        lantern: bool = false,
    }{ .map = map_names.boundedName(start) };
    const allocator = std.testing.allocator;
    const json = try std.json.stringifyAlloc(allocator, legacy, .{});
    defer allocator.free(json);
    const parsed = try std.json.parseFromSlice(Checkpoint, allocator, json, .{});
    defer parsed.deinit();
    try std.testing.expectEqual(@as(?u64, null), parsed.value.play_seconds);
    try std.testing.expectEqualStrings("", parsed.value.snapshot);
    try std.testing.expectEqual(@as(?map_names.Name, null), parsed.value.display_area);
    try std.testing.expectEqualStrings("", parsed.value.summary(null).crystal_name.constSlice());
    var buffer: Summary.PlayTimeBuffer = undefined;
    const summary = Summary{ .area = displayArea(&map, parsed.value.map.constSlice(), parsed.value.spawn.pos), .play_seconds = parsed.value.play_seconds };
    try std.testing.expectEqualStrings("Coast", summary.area.constSlice());
    try std.testing.expectEqualStrings("—", summary.playTime(&buffer));
}

test "a checkpoint with the former coast name shows the current starting area" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var map = try map_bundle.loadBundled(map_bundle.intro_map);
    defer map.deinit();
    var state = blankCheckpoint(map_bundle.intro_map);
    state.spawn.pos = v(map.start.x, 0, map.start.z);
    state.display_area = map_names.boundedName("Mirevein Coast");
    try write(tmp.dir, .one, &state, .replace);
    const saved = try read(tmp.dir, .one);
    defer saved.deinit();
    const summary = saved.summary(&.{ .root = tmp.dir });
    try std.testing.expectEqualStrings("Brinewake Coast", summary.area.constSlice());
}

test "a legacy map label with invalid UTF-8 does not make the checkpoint unreadable" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var map = try map_format.parse("version: 5\nname: Caf\xe9\n");
    defer map.deinit();
    var state = blankCheckpoint("test_coast");
    state.display_area = map.name;
    try write(tmp.dir, .one, &state, .replace);
    const saved = try read(tmp.dir, .one);
    defer saved.deinit();
    const summary = saved.summary(&.{ .root = tmp.dir });
    try std.testing.expectEqualStrings("Test Coast", summary.area.constSlice());
    try std.testing.expectEqualStrings("Test Coast", displayArea(&map, state.map.constSlice(), state.spawn.pos).constSlice());
}

test "a checkpoint restores landed boulder collision before seating the hero" {
    const lighting = @import("lighting.zig");
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    const collapse = map_names.boundedName("collapse");
    const location = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = collapse });
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0, .location_name = collapse });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = g.pos, .face = g.face };
    try std.testing.expect(area.startBoulders(location));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    var routes = travel.Travel{};
    defer routes.deinit();
    var state = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &routes, area);
    defer state.deinit();
    area.resetBoulders();

    const progress = try state.layoutProgress(&map);
    _ = try lighting.Renderer.loadPlayableMap(null, &map, .{ .target = state.spawn.pos, .progress = &progress }, area);
    state.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expect(!std.meta.eql(state.spawn.pos, g.pos));
    try std.testing.expect(area.fitsAt(g.pos, arena.actor_radius));
}

test "a checkpoint clears only one matching vine site per record" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer map.deinit();
    const first = try fixture.doorOf(&map, .vine_cave);
    const second = try map.add(map.at(first).?);
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = g.pos, .face = g.face };
    var routes = travel.Travel{};
    defer routes.deinit();
    g.caves.slice()[try fixture.caveIndex(&g, first)].hp = 0;
    var state = try Checkpoint.capture(&g, &map, map_bundle.cave_fixture, 0.4, &routes, area);
    defer state.deinit();
    g.reset(area);
    state.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(0, g.caves.constSlice()[try fixture.caveIndex(&g, first)].hp);
    try std.testing.expect(g.caves.constSlice()[try fixture.caveIndex(&g, second)].hp > 0);
}

test "broken rocks come back whole from a checkpoint" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .boulder, .x = 3, .z = 0, .brittle = 1 });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = g.pos, .face = g.face };
    try std.testing.expectEqual(.broke, area.crackBoulder(0));
    try std.testing.expectEqual(@as(usize, 0), area.landedBoulderBlocks().len);
    const state = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &.{}, area);
    defer state.deinit();
    for (state.local.boulders.items) |saved| try std.testing.expectEqual(null, saved);
    const progress = try state.layoutProgress(&map);
    try std.testing.expectEqual(@as(usize, 0), progress.boulders.len);
    try area.loadPlayable(&map, null);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    g.reset(area);
    try std.testing.expectEqual(.broke, area.crackBoulder(0));
    area.resetBoulders();
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
}

test "checkpoint boulders with a shared origin keep distinct fall ages after reordering" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    const collapse = map_names.boundedName("collapse");
    const trigger = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = collapse });
    for ([_]f32{ 3, -3 }) |x| {
        _ = try map.add(.{ .kind = .boulder, .x = -5, .z = 0, .location_name = collapse, .roll_to = .{ x, 0 } });
    }
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = g.pos, .face = g.face };
    try std.testing.expect(area.startBoulders(trigger));
    const landings = area.advanceBoulders(v(3, 0, 0), 2);
    try std.testing.expect(!landings.isSet(0) and landings.isSet(1));
    const state = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &.{}, area);
    defer state.deinit();
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);
    defer saved.deinit();

    std.mem.swap(map_placement.Placement, &map.placements.items[1], &map.placements.items[2]);
    const revised_name = map_bundle.fixtureName("checkpoint_boulders");
    const store = world_store.Store{ .root = tmp.dir };
    try store.save(&map, revised_name);
    var revised = try store.load(revised_name);
    defer revised.deinit();
    const progress = try saved.layoutProgress(&revised);
    _ = try @import("lighting.zig").Renderer.loadPlayableMap(null, &revised, .{ .target = saved.spawn.pos, .progress = &progress }, area);
    try std.testing.expect(area.dropBoulders()[0].landed());
    try std.testing.expect(!area.dropBoulders()[1].landed());

    saved.local.boulders.items[0].?.shape = null;
    saved.local.boulders.items[1].?.shape = null;
    const legacy = (try saved.layoutProgress(&revised)).boulders;
    try std.testing.expectEqual(saved.local.boulders.items[0].?.age, legacy.constSlice()[0].age);
    try std.testing.expectEqual(saved.local.boulders.items[1].?.age, legacy.constSlice()[1].age);
}

test "a boss defeat follows its site through reordering and opens fog before checkpoint seating" {
    var map = try map_format.parse(
        \\version: 8
        \\start: -4 0 90
        \\at: fog_door 0 0 90 w=1.7 top=2.4 boss=8
        \\at: mother_lantern 8 0 boss=8
        \\at: mother_lantern -12 12 boss=4
    );
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var routes = travel.Travel{};
    defer routes.deinit();
    @import("game_foes.zig").defeat(&g, &g.foes[0], area);
    g.respawn = .{ .pos = calc.zero, .face = g.face };
    const captured = try Checkpoint.capture(&g, &map, map_bundle.fixture_map, 0.4, &routes, area);
    defer captured.deinit();
    const bytes = try std.json.stringifyAlloc(std.testing.allocator, &captured, .{});
    defer std.testing.allocator.free(bytes);
    var saved = try decode(bytes);
    defer saved.deinit();
    std.mem.swap(map_placement.Placement, &map.placements.items[1], &map.placements.items[2]);
    const layout = try saved.layoutProgress(&map);
    _ = try @import("lighting.zig").Renderer.loadPlayableMap(null, &map, .{ .target = saved.spawn.pos, .progress = &layout }, area);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(calc.zero, g.pos);
    try std.testing.expect(g.foes[0].hp > 0 and g.foes[1].hp == 0);
    try std.testing.expect(area.gates()[0].fog.?.mist.cleared);
    try std.testing.expectEqual(0, area.gates()[0].fog.?.mist.opacity);
    map.placements.items[2].x += 1;
    try std.testing.expect(saved.local.defeatedSlots(&map).count() == 0);
    try std.testing.expect((try saved.layoutProgress(&map)).fog_doors[0] == null);
}

test "a nested cave checkpoint preserves routes and progress when saved again before revisiting either map" {
    const root_name = map_bundle.cave_fixture;
    const middle_name = map_bundle.fixtureName("checkpoint_middle_cave");
    const end_name = map_bundle.fixtureName("checkpoint_end_cave");
    var maps = try fixture.CaveChain.init(middle_name, end_name);
    defer maps.deinit();
    const root = &maps.root;
    const end = &maps.end;
    _ = try root.add(.{ .kind = .great_twinned_toad, .x = 7, .z = 6 });
    _ = try root.add(.{ .kind = .pib, .x = -6, .z = 6 });
    _ = try root.add(.{ .kind = .iron_gate, .x = 3, .z = 6 });
    _ = try root.add(.{ .kind = .chest, .x = -3, .z = 6 });
    _ = try maps.middle.add(.{ .kind = .cracked_fragment, .x = 3, .z = 6 });
    _ = try maps.middle.script.addFlag();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    try store.save(root, root_name);
    try store.save(&maps.middle, middle_name);
    try store.save(end, end_name);
    const area = try arena.Arena.playable(root, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const root_entry = try fixture.caveIndex(&g, maps.entry_door);
    const root_landing = g.caves.constSlice()[root_entry].at.landing();
    var routes = travel.Travel{};
    defer routes.deinit();

    const defeat = @import("game_foes.zig").defeat;
    defeat(&g, &g.foes[0], area);
    defeat(&g, &g.foes[1], area);
    const fragments = g.traveler.fragments;
    g.chests.slice()[0].opened = 0;
    g.chests.slice()[0].collected = 0;
    g.caves.slice()[try fixture.caveIndex(&g, maps.other_door)].hp = 0;
    area.openGate(0);
    area.advanceGates(arena.Gate.lift_time);
    const distant = v(12, 0, 9);
    g.vision.reveal(distant, area);
    const seen = g.vision.pixelAt(distant).r;
    try std.testing.expect(seen > 0);
    fixture.crossCave(&routes, &g, root_entry, 0.4, root, root_name, store, area);
    g.items.slice()[0].collected = 0;
    g.script.flags.set(0);
    fixture.crossCave(&routes, &g, try fixture.caveIndex(&g, maps.other_door), 0.4, root, root_name, store, area);
    try std.testing.expectEqualStrings(end_name, routes.name(root_name));
    g.respawn = .{ .pos = g.pos, .face = g.face };
    const captured = try Checkpoint.capture(&g, root, root_name, 0.4, &routes, area);
    defer captured.deinit();
    try write(tmp.dir, .one, &captured, .replace);
    routes.deinit();

    var saved = try read(tmp.dir, .one);
    defer saved.deinit();
    try area.loadPlayable(end, saved.spawn.pos);
    saved.restore(&g, end, &routes, area);
    const resaved = try Checkpoint.capture(&g, end, end_name, 0.4, &routes, area);
    defer resaved.deinit();
    try std.testing.expectEqual(captured.return_maps.len, resaved.return_maps.len);
    try std.testing.expectEqual(2, resaved.other_maps.entries.len);
    try write(tmp.dir, .one, &resaved, .replace);
    routes.deinit();
    var again = try read(tmp.dir, .one);
    defer again.deinit();
    again.restore(&g, end, &routes, area);
    fixture.crossCave(&routes, &g, try fixture.caveIndex(&g, maps.entry_door), 0.4, end, end_name, store, area);
    try std.testing.expectEqualStrings(middle_name, routes.name(end_name));
    try std.testing.expect(g.items.constSlice()[0].collected != null);
    try std.testing.expect(g.script.flags.isSet(0));
    const middle_entry = try fixture.caveIndex(&g, maps.entry_door);
    try std.testing.expect(g.caves.constSlice()[middle_entry].returnable);
    fixture.crossCave(&routes, &g, middle_entry, 0.4, end, end_name, store, area);
    try std.testing.expectEqualStrings(root_name, routes.name(end_name));
    try std.testing.expectEqual(root_landing, g.pos);
    try std.testing.expect(g.foes[0].hp == 0 and g.foes[1].hp > 0);
    try std.testing.expectEqual(fragments, g.traveler.fragments);
    try std.testing.expectEqual(@as(?f32, 1), area.gates()[0].lift);
    try std.testing.expect(g.chests.constSlice()[0].collected != null);
    try std.testing.expectEqual(0, g.caves.constSlice()[try fixture.caveIndex(&g, maps.other_door)].hp);
    try std.testing.expectEqual(seen, g.vision.pixelAt(distant).r);
    try std.testing.expectEqual(0, g.vision.pixelAt(distant).g);
}

test "renaming a map updates every save that names it and leaves the others byte for byte" {
    const before = comptime map_bundle.fixtureName("slot_before");
    const after = comptime map_bundle.fixtureName("slot_after");
    const other = comptime map_bundle.fixtureName("slot_other");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var links = travel.Returns{ .map_start = .{ .map = map_names.boundedName(before), .door = 4 } };
    links.doors.items[0] = .{ .arrival = 2, .source = .{ .map = map_names.boundedName(before), .door = 3 } };
    links.doors.items[1] = .{ .arrival = 5, .source = .{ .map = map_names.boundedName(other), .door = 6 } };
    var returns = [_]travel.ReturnMap{
        .{ .map = map_names.boundedName(before), .links = .{ .map_start = .{ .map = map_names.boundedName(other), .door = 7 } } },
        .{ .map = map_names.boundedName(other), .links = links },
    };
    var on_map = blankCheckpoint(before);
    on_map.display_area = displayArea(null, before, calc.zero);
    on_map.arrows = 3;
    on_map.lantern = true;
    var elsewhere = on_map;
    elsewhere.map = map_names.boundedName(other);
    elsewhere.display_area = map_names.boundedName("Quarry");
    elsewhere.crystalline_bud = .{ .map = map_names.boundedName(before), .pos = calc.zero, .fragments = 9 };
    elsewhere.links = links;
    elsewhere.return_maps = &returns;
    const away = try elsewhere.other_maps.add(map_names.boundedName(before));
    defer elsewhere.other_maps.deinit();
    try away.bosses.put(travel.allocator, 0, .{ .kind = .fungal_warden, .x = 2, .z = 3 });
    try write(tmp.dir, .one, &on_map, .replace);
    try write(tmp.dir, .two, &elsewhere, .replace);
    try tmp.dir.writeFile(.{ .sub_path = Slot.three.path(), .data = "damaged" });
    const store = world_store.Store{ .root = tmp.dir };
    const map = world.World{};
    try store.saveNew(&map, before);
    var rename = try MapRename.prepare(&store, before, after);
    defer rename.deinit();
    try std.testing.expectEqual(@as(usize, 2), rename.updates.len);
    try std.testing.expect(rename.skipped.contains(.three));
    try store.saveLinkedWithSlots(&map, before, after, &.{}, rename.updates.slice());

    const first = try read(tmp.dir, .one);
    defer first.deinit();
    try std.testing.expectEqualStrings(after, first.map.constSlice());
    try std.testing.expectEqualStrings(displayArea(null, after, calc.zero).constSlice(), first.display_area.?.constSlice());
    try std.testing.expectEqual(on_map.arrows, first.arrows);
    const second = try read(tmp.dir, .two);
    defer second.deinit();
    try std.testing.expectEqualStrings(other, second.map.constSlice());
    try std.testing.expectEqualStrings("Quarry", second.display_area.?.constSlice());
    try std.testing.expectEqualStrings(after, second.crystalline_bud.?.map.constSlice());
    try std.testing.expect(second.other_maps.find(before) == null);
    try std.testing.expectEqualDeep(away.bosses, second.other_maps.find(after).?.bosses);
    try std.testing.expectEqualStrings(after, second.return_maps[0].map.constSlice());
    try std.testing.expectEqualStrings(other, second.return_maps[0].links.map_start.?.map.constSlice());
    for ([_]*const travel.Returns{ &second.links, &second.return_maps[1].links }) |saved| {
        try std.testing.expectEqualStrings(after, saved.map_start.?.map.constSlice());
        try std.testing.expectEqualStrings(after, saved.doors.items[0].?.source.map.constSlice());
        try std.testing.expectEqualStrings(other, saved.doors.items[1].?.source.map.constSlice());
    }

    const untouched = try tmp.dir.readFileAlloc(std.testing.allocator, Slot.two.path(), byte_limit);
    defer std.testing.allocator.free(untouched);
    var unchanged = try MapRename.prepare(&store, before, "test_slot_unused");
    defer unchanged.deinit();
    try std.testing.expectEqual(@as(usize, 0), unchanged.updates.len);
    const kept = try tmp.dir.readFileAlloc(std.testing.allocator, Slot.two.path(), byte_limit);
    defer std.testing.allocator.free(kept);
    try std.testing.expectEqualStrings(untouched, kept);
    var damaged: [16]u8 = undefined;
    try std.testing.expectEqualStrings("damaged", try tmp.dir.readFile(Slot.three.path(), &damaged));
}

test "a map rename cannot merge two maps remembered by a checkpoint" {
    const before = comptime map_bundle.fixtureName("slot_before");
    const after = comptime map_bundle.fixtureName("slot_after");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    var old = blankCheckpoint(before);
    old.version = version_before_world;
    var returns = [_]travel.ReturnMap{.{
        .map = map_names.boundedName(after),
        .links = .{ .map_start = .{ .map = old.map, .door = 1 } },
    }};
    old.return_maps = &returns;
    try write(tmp.dir, .one, &old, .replace);
    try std.testing.expectError(error.MapNameInUse, MapRename.prepare(&store, before, after));

    var state = blankCheckpoint(before);
    defer state.deinit();
    _ = try state.other_maps.add(map_names.boundedName(after));
    try write(tmp.dir, .one, &state, .replace);
    try std.testing.expectError(error.MapNameInUse, MapRename.prepare(&store, before, after));
    try std.testing.expectError(error.MapNameInUse, MapRename.prepare(&store, after, before));
    state.map = map_names.boundedName(map_bundle.fixture_map);
    _ = try state.other_maps.add(map_names.boundedName(before));
    try write(tmp.dir, .one, &state, .replace);
    try std.testing.expectError(error.MapNameInUse, MapRename.prepare(&store, before, after));
    const kept = try read(tmp.dir, .one);
    defer kept.deinit();
    try std.testing.expect(kept.other_maps.find(before) != null and kept.other_maps.find(after) != null);
}

test "map renames protect names held only by a return door or Crystalline Bud" {
    const before = comptime map_bundle.fixtureName("slot_before");
    const after = comptime map_bundle.fixtureName("slot_after");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    var old = blankCheckpoint(before);
    old.version = version_before_world;
    old.links.map_start = .{ .map = map_names.boundedName(after), .door = 4 };
    const back = old.links.map_start.?;
    try write(tmp.dir, .one, &old, .replace);
    try std.testing.expectError(error.MapNameInUse, MapRename.prepare(&store, before, after));
    try std.testing.expectError(error.MapNameInUse, MapRename.prepare(&store, after, before));

    var returns = [_]travel.ReturnMap{.{ .map = map_names.boundedName(map_bundle.fixture_map), .links = .{} }};
    returns[0].links.doors.items[0] = .{ .arrival = 2, .source = back };
    old.links = .{};
    old.return_maps = &returns;
    try write(tmp.dir, .one, &old, .replace);
    try std.testing.expectError(error.MapNameInUse, MapRename.prepare(&store, before, after));

    old.return_maps = &.{};
    old.crystalline_bud = .{ .map = back.map, .pos = calc.zero, .fragments = 3 };
    try write(tmp.dir, .one, &old, .replace);
    try std.testing.expectError(error.MapNameInUse, MapRename.prepare(&store, before, after));
    const kept = try read(tmp.dir, .one);
    defer kept.deinit();
    try std.testing.expectEqualStrings(before, kept.map.constSlice());
    try std.testing.expectEqualStrings(after, kept.crystalline_bud.?.map.constSlice());
}

test "a blocked save read stops a map rename and leaves the draft ready to retry" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const before = comptime map_bundle.fixtureName("blocked_before");
    const after = comptime map_bundle.fixtureName("blocked_after");
    var e = @import("editor.zig").Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(before, 40, 40);
    try e.save();
    try e.setMapTitle("Draft");
    try write(tmp.dir, .one, &blankCheckpoint(before), .create);
    try tmp.dir.makeDir(Slot.two.path());
    try std.testing.expectError(error.SaveReadFailed, e.renameFile(after));
    try std.testing.expect(e.dirty());
    try std.testing.expectEqualStrings(before, e.name.constSlice());
    try std.testing.expectEqualStrings("Draft", e.map.name.constSlice());
    try std.testing.expect(!try e.store.containsFile(after));
    var original = try e.store.load(before);
    defer original.deinit();
    try std.testing.expectEqualStrings(before, original.name.constSlice());
    const saved = try read(tmp.dir, .one);
    defer saved.deinit();
    try std.testing.expectEqualStrings(before, saved.map.constSlice());

    try tmp.dir.deleteDir(Slot.two.path());
    try tmp.dir.writeFile(.{ .sub_path = Slot.two.path(), .data = "damaged" });
    try e.renameFile(after);
    try std.testing.expect(!e.dirty());
    try std.testing.expectEqualStrings(after, e.name.constSlice());
    try std.testing.expectEqualStrings("Map renamed. Skipped unreadable saves (2).", e.message.constSlice());
    const moved = try read(tmp.dir, .one);
    defer moved.deinit();
    try std.testing.expectEqualStrings(after, moved.map.constSlice());
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("damaged", try tmp.dir.readFile(Slot.two.path(), &buffer));
}

test "a failed second save replacement rolls back the first save and linked maps during rename" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const before = comptime map_bundle.fixtureName("rollback_before");
    const after = comptime map_bundle.fixtureName("rollback_after");
    const store = world_store.Store{ .root = tmp.dir };
    const map = world.World{};
    try store.saveNew(&map, before);
    var path_buf: world_store.Store.Path = undefined;
    const path = try world_store.Store.relative(&path_buf, map_bundle.fixtureName("rollback_link"));
    const link = "version: 5\r\n# Keep this comment\r\nat: cave 0 2 90 destination=" ++ before ++ "\r\n";
    try tmp.dir.writeFile(.{ .sub_path = path, .data = link });
    for ([_]Slot{ .one, .two }) |slot| try write(tmp.dir, slot, &blankCheckpoint(before), .create);
    const original = try tmp.dir.readFileAlloc(std.testing.allocator, Slot.one.path(), byte_limit);
    defer std.testing.allocator.free(original);
    var rename = try MapRename.prepare(&store, before, after);
    defer rename.deinit();
    try std.testing.expectEqual(@as(usize, 2), rename.updates.len);
    const interrupted = &rename.updates.slice()[1].after;
    interrupted.file.close();
    interrupted.file_open = false;
    try tmp.dir.deleteFile(&interrupted.tmp_path_buf);
    try std.testing.expectError(error.FileNotFound, store.saveLinkedWithSlots(&map, before, after, &.{}, rename.updates.slice()));
    try std.testing.expect(!rename.updates.slice()[0].after.file_exists);
    try std.testing.expect(!rename.updates.slice()[0].before.?.file.file_exists);
    try std.testing.expect(try store.containsFile(before));
    try std.testing.expect(!try store.containsFile(after));
    for ([_]Slot{ .one, .two }) |slot| {
        const restored = try tmp.dir.readFileAlloc(std.testing.allocator, slot.path(), byte_limit);
        defer std.testing.allocator.free(restored);
        try std.testing.expectEqualStrings(original, restored);
    }
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqualStrings(link, try tmp.dir.readFile(path, &buffer));
}

test "a checkpoint replaced while staging a map rename is not overwritten" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const before = comptime map_bundle.fixtureName("stale_before");
    const after = comptime map_bundle.fixtureName("stale_after");
    const store = world_store.Store{ .root = tmp.dir };
    const map = world.World{};
    try store.saveNew(&map, before);
    var state = blankCheckpoint(before);
    try write(tmp.dir, .one, &state, .create);
    var rename = try MapRename.prepare(&store, before, after);
    defer rename.deinit();
    state.arrows += 1;
    try write(tmp.dir, .one, &state, .replace);
    try std.testing.expectError(error.LinkedFileChanged, store.saveLinkedWithSlots(&map, before, after, &.{}, rename.updates.slice()));
    try std.testing.expect(try store.containsFile(before));
    try std.testing.expect(!try store.containsFile(after));
    const kept = try read(tmp.dir, .one);
    defer kept.deinit();
    try std.testing.expectEqual(state.arrows, kept.arrows);
    try std.testing.expectEqualStrings(before, kept.map.constSlice());
}

test "a cave checkpoint requires a named source for its automatic return" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    try travel.saveAutomaticReturnFixture(&store);
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    const entrance = try fixture.doorOf(&root, .cave);
    root.get(entrance).?.destination = map_names.boundedName(travel.automatic_return_fixture);
    const area = try arena.Arena.create();
    defer area.destroy();
    var routes = travel.Travel{};
    defer routes.deinit();
    for ([_][]const u8{ "", map_bundle.cave_fixture }) |root_name| {
        try area.loadPlayable(&root, null);
        var g = sim.Game.fresh(area);
        defer g.deinit();
        fixture.crossCave(&routes, &g, try fixture.caveIndex(&g, entrance), 0.4, &root, root_name, store, area);
        try std.testing.expectEqual(@as(usize, 1), g.caves.len);
        try std.testing.expect(area.underground() and g.caves.constSlice()[0].returnable);
        g.respawn = .{ .pos = g.pos, .face = g.face };
        const saved = Checkpoint.capture(&g, &root, root_name, 0.4, &routes, area);
        if (root_name.len == 0) {
            try std.testing.expectError(error.UnnamedCheckpointReturnMap, saved);
        } else {
            const captured = try saved;
            defer captured.deinit();
            try std.testing.expectEqualStrings(travel.automatic_return_fixture, captured.map.constSlice());
        }
        fixture.crossCave(&routes, &g, 0, 0.4, &root, root_name, store, area);
        try std.testing.expect(!area.underground());
        routes.deinit();
    }
}

test "an open iron gate is restored before checkpoint spawn validation" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var map = try map_format.parse("version: 5\nat: gate -6 0\nat: iron_gate 0 0 90 1 seed=41\n");
    defer map.deinit();
    const area = try arena.Arena.playable(&map, v(-1, 0, 0));
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    area.openGate(1);
    area.advanceGates(arena.Gate.lift_time);
    g.respawn = .{ .pos = v(0, 0, 0), .face = g.face };
    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, "test_iron_gate", 0.4, &routes, area);
    defer state.deinit();
    try write(tmp.dir, .one, &state, .replace);
    const saved = try read(tmp.dir, .one);
    defer saved.deinit();

    var revised = try map_format.parse("version: 5\nat: iron_gate 0 0 90 1 seed=41\nat: gate -6 0\n");
    defer revised.deinit();
    try area.loadPlayable(&revised, v(-1, 0, 0));
    try std.testing.expect(!area.fitsAt(saved.spawn.pos, arena.actor_radius));
    const progress = try saved.layoutProgress(&revised);
    _ = try @import("lighting.zig").Renderer.loadPlayableMap(null, &revised, .{ .target = saved.spawn.pos, .progress = &progress }, area);
    try std.testing.expectEqual(saved.spawn.pos, area.heroStart());
    try std.testing.expectEqual(@as(?f32, 1), area.gates()[0].lift);
    try std.testing.expect(area.gates()[1].lift == null);
}

test "checkpoints reject ladder progress outside the slide" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var state = blankCheckpoint(map_bundle.fixture_map);
    defer state.local.deinit(travel.allocator);
    for ([_]f32{ -0.01, 1.01 }) |drop| {
        try state.local.ladders.put(travel.allocator, 0, .{ .x = 0, .z = 0, .yaw = 0, .drop = drop });
        try write(tmp.dir, .one, &state, .replace);
        try std.testing.expectError(error.InvalidCheckpointLadder, read(tmp.dir, .one));
    }
}

test "a checkpoint keeps a dropped ladder down and leaves a moved one raised" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var map = world.World{};
    defer map.deinit();
    _ = try @import("game_fixture.zig").ladderCliff(&map, true);
    _ = try map.add(.{ .kind = .ladder, .x = -0.25, .z = 2.25, .yaw = 90, .raised = true });
    const area = try arena.Arena.create();
    defer area.destroy();
    const below = v(-3, 0, 0);
    try area.loadPlayable(&map, below);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    area.dropLadder(0);
    area.dropLadder(1);
    _ = area.advanceLadders(area.groundMap().ladders.constSlice()[0].dropTime());
    g.respawn = .{ .pos = below, .face = g.face };
    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, "test_ladder_drop", 0.4, &routes, area);
    defer state.deinit();
    try write(tmp.dir, .one, &state, .replace);
    const saved = try read(tmp.dir, .one);
    defer saved.deinit();

    map.placements.items[1].z = 2.75;
    const progress = try saved.layoutProgress(&map);
    _ = try @import("lighting.zig").Renderer.loadPlayableMap(null, &map, .{ .target = below, .progress = &progress }, area);
    const ladders = area.groundMap().ladders.constSlice();
    try std.testing.expect(ladders[0].usable and ladders[0].hang() == 0);
    try std.testing.expect(!ladders[1].usable and ladders[1].droppable());
}

test "a checkpoint restores the fallen bridge before seating the hero on its deck" {
    const lighting = @import("lighting.zig");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    var reversed = for (map.placements.items) |placement| {
        if (placement.kind == .trunk_bridge) break placement;
    } else unreachable;
    reversed.fell_from_far = !reversed.fell_from_far;
    _ = try map.add(reversed);
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const bridge_index = area.bridges().len - 1;
    area.fellBridge(bridge_index);
    _ = area.advanceBridges(arena.bridge.fall_time);
    const seat = area.bridges()[bridge_index].deck(0, 0.5);
    g.respawn = .{ .pos = seat, .face = g.face };
    try std.testing.expect(area.rise(seat.x, seat.z) < seat.y);
    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, map_bundle.bridge_fixture, 0.4, &routes, area);
    defer state.deinit();
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);
    defer saved.deinit();
    const progress = try saved.layoutProgress(&map);
    _ = try lighting.Renderer.loadPlayableMap(null, &map, .{ .target = saved.spawn.pos, .progress = &progress }, area);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expect(!area.bridges()[0].landed());
    try std.testing.expect(area.bridges()[bridge_index].landed());
    try std.testing.expectEqual(seat, g.pos);
}

test "a checkpoint keeps a drawbridge's one broken chain and reads bridges saved without chains" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var map = try map_bundle.loadBundled(map_bundle.drawbridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = g.pos, .face = g.face };
    try std.testing.expect(area.breakChain(0, 1));
    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, map_bundle.drawbridge_fixture, 0.4, &routes, area);
    defer state.deinit();
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);
    defer saved.deinit();
    const progress = try saved.layoutProgress(&map);
    try std.testing.expectEqual(arena.bridge.Progress{ .broken = .{ false, true } }, progress.bridges.constSlice()[0]);
    try std.testing.expectEqual(arena.bridge.Progress{}, progress.bridges.constSlice()[1]);
    const older = try std.json.parseFromSlice(Bridge, std.testing.allocator,
        \\{"x":0,"z":1,"yaw":90,"w":6,"d":1,"kind":"trunk_bridge","seed":3,"fell_from_far":false,"progress":1}
    , .{});
    defer older.deinit();
    try std.testing.expectEqual(arena.bridge.Progress{ .fall = 1 }, older.value.state());
}

test "a full group of triggered boulders fits in a save slot" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var state = blankCheckpoint("capacity");
    defer state.local.deinit(travel.allocator);
    for (0..arena.max_props) |i| {
        const boulder = map_placement.Placement{ .kind = .boulder, .x = @floatFromInt(i % 16), .z = @floatFromInt(i / 16), .seed = i, .roll_to = .{ -3, 5 } };
        try state.local.boulders.put(travel.allocator, i, .{ .x = boulder.x, .z = boulder.z, .seed = boulder.seed, .group = map_names.boundedName("a"), .age = 1, .shape = .of(&boulder) });
    }
    try write(tmp.dir, .one, &state, .replace);
    const saved = try read(tmp.dir, .one);
    defer saved.deinit();
    try std.testing.expectEqualDeep(state.local.boulders.held(), saved.local.boulders.held());
}
