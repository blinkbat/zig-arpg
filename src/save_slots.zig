const std = @import("std");
const world = @import("world.zig");
const sim = @import("game.zig");
const arena = @import("arena.zig");
const travel = @import("cave_travel.zig");
const driver = @import("driver.zig");
const calc = @import("calc.zig");
const loot_model = @import("loot.zig");
const rest_model = @import("rest.zig");
const soul_bud = @import("soul_bud.zig");
const map_files = @import("map_files.zig");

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
    const time_format = "{d}:{d:0>2}:{d:0>2}";
    pub const PlayTimeBuffer = [std.fmt.count(time_format, .{ std.math.maxInt(u64) / 3600, 59, 59 }) + 1]u8;

    area: world.Name,
    play_seconds: ?u64 = null,

    pub fn playTime(summary: Summary, buffer: *PlayTimeBuffer) [:0]const u8 {
        const seconds = summary.play_seconds orelse return "—";
        return std.fmt.bufPrintZ(buffer, time_format, .{ seconds / 3600, seconds / 60 % 60, seconds % 60 }) catch unreachable;
    }
};

pub const Status = union(enum) { empty, ready: Summary, unreadable };

fn validArea(area: world.Name) bool {
    return area.len <= area.capacity() and std.unicode.utf8ValidateSlice(area.constSlice());
}

fn displayArea(map: ?*const world.World, name: []const u8, pos: sim.V) world.Name {
    if (map) |w| {
        if (w.areas.titleAt(.{ pos.x, pos.z })) |title| return title;
        const label = w.name.constSlice();
        if (label.len != 0 and validArea(w.name) and !@import("map_files.zig").sameName(label, name)) return w.name;
        for (w.script.triggers.items) |*trigger| {
            if (!trigger.enabled or !trigger.event.oneShot()) continue;
            for (trigger.actions.items()) |*action| {
                if (action.kind != .show_title or action.text.items().len == 0) continue;
                const area = world.boundedName(action.text.items());
                if (validArea(area)) return area;
            }
        }
    }
    var area = world.boundedName(name);
    var capitalize = true;
    for (area.slice()) |*c| {
        if (c.* == '_' or c.* == '-') c.* = ' ';
        if (capitalize) c.* = std.ascii.toUpper(c.*);
        capitalize = c.* == ' ';
    }
    return area;
}
const version = 1;
const byte_limit = 512 * 1024;
const bridge_capacity = arena.PlacementCap.bridges.limit();
const legacy_pickup_item: world.Item = .cracked_soul;

const SavedBud = struct {
    map: world.Name,
    pos: sim.V,
    souls: u16,

    fn capture(bud: soul_bud.Bud, root: []const u8) ?SavedBud {
        const name = if (bud.map) |*map| map.constSlice() else root;
        if (!world.validDestination(name)) return null;
        return .{ .map = world.boundedName(name), .pos = bud.pos, .souls = bud.souls };
    }

    fn restore(saved: SavedBud, name: world.Name, time: f32) ?soul_bud.Bud {
        if (!world.validName(saved.map) or saved.souls == 0 or
            !std.math.isFinite(saved.pos.x) or !std.math.isFinite(saved.pos.y) or !std.math.isFinite(saved.pos.z)) return null;
        return .{
            .map = if (map_files.sameName(saved.map.constSlice(), name.constSlice())) null else saved.map,
            .pos = saved.pos,
            .souls = saved.souls,
            .born = time - soul_bud.grow_time,
        };
    }
};

const Chest = struct {
    x: f32,
    z: f32,
    item: world.Item,
    y: ?f32 = null,
    loot: ?world.Loot = null,
    turn: ?arena.masonry.Turn = null,
    collected: bool,

    fn anchor(c: Chest) arena.Chest.Anchor {
        return .{ .x = c.x, .z = c.z, .item = c.item, .y = c.y, .loot = c.loot, .turn = c.turn };
    }

    fn matches(saved: Chest, at: arena.Chest) bool {
        return saved.anchor().matches(at);
    }
};

const Pickup = struct {
    pos: [2]f32,
    loot: world.Loot,

    fn matches(saved: Pickup, item: *const loot_model.GroundPickup) bool {
        return saved.pos[0] == item.pos.x and saved.pos[1] == item.pos.z and saved.loot.eql(item.loot);
    }
};

fn Claims(comptime Entries: type) type {
    const Saved = @typeInfo(@typeInfo(Entries).array.child).optional.child;
    return struct {
        entries: *const Entries,
        taken: std.StaticBitSet(@typeInfo(Entries).array.len) = .initEmpty(),

        fn take(c: *@This(), key: anytype) ?Saved {
            for (c.entries, 0..) |entry, i| {
                const saved = entry orelse continue;
                if (c.taken.isSet(i) or !saved.matches(key)) continue;
                c.taken.set(i);
                return saved;
            }
            return null;
        }
    };
}

fn claims(entries: anytype) Claims(@TypeOf(entries.*)) {
    return .{ .entries = entries };
}

const Boulder = struct {
    x: f32,
    z: f32,
    seed: u64,
    group: world.Name,
    age: f32,
    shape: ?Shape = null,

    const Shape = struct {
        roll_to: ?[2]f32,
        yaw: f32,
        lean: f32,
        lean_dir: f32,
        scale: f32,
        lift: f32,

        fn of(p: *const world.Placement) Shape {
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

    fn matches(saved: Boulder, p: *const world.Placement) bool {
        return saved.x == p.x and saved.z == p.z and saved.seed == p.seed and
            world.sameLabel(saved.group.constSlice(), p.location_name.constSlice()) and
            (saved.shape == null or std.meta.eql(saved.shape.?, Shape.of(p)));
    }
};

const Vine = struct {
    x: f32,
    z: f32,
    kind: world.Kind,
    seed: u64,

    fn of(p: *const world.Placement) Vine {
        return .{ .x = p.x, .z = p.z, .kind = p.kind, .seed = p.seed };
    }

    fn matches(saved: Vine, p: *const world.Placement) bool {
        return std.meta.eql(saved, of(p));
    }
};

const Gate = struct {
    x: f32,
    z: f32,
    yaw: f32,
    seed: u64,
    lift: f32,

    fn of(p: *const world.Placement, lift: f32) Gate {
        return .{ .x = p.x, .z = p.z, .yaw = p.yaw, .seed = p.seed, .lift = lift };
    }

    fn matches(saved: Gate, p: *const world.Placement) bool {
        return std.meta.eql(saved, of(p, saved.lift));
    }
};

const Bridge = struct {
    x: f32,
    z: f32,
    yaw: f32,
    w: f32,
    d: f32,
    kind: world.Kind,
    seed: u64,
    fell_from_far: bool,
    progress: f32,

    fn of(p: *const world.Placement, progress: f32) Bridge {
        return .{
            .x = p.x,
            .z = p.z,
            .yaw = p.yaw,
            .w = p.shape.w,
            .d = p.shape.d,
            .kind = p.kind,
            .seed = p.seed,
            .fell_from_far = p.fell_from_far,
            .progress = progress,
        };
    }

    fn matches(saved: Bridge, p: *const world.Placement) bool {
        return std.meta.eql(saved, of(p, saved.progress));
    }
};

pub const Checkpoint = struct {
    const SeenItems = std.enums.EnumFieldStruct(sim.Item, bool, false);
    const ScriptState = @import("script.zig").Runtime.Checkpoint;

    comptime {
        checkArrayLengths(Checkpoint, .{
            .chests = 33,
            .pickups = 64,
            .cleared_vines = 65,
            .vine_sites = 65,
            .boulders = 256,
            .bridges = 32,
            .gates = 32,
        });
        checkArrayLengths(travel.Returns, .{ .doors = 65 });
        checkArrayLengths(ScriptState, .{ .flags = 32, .conversations = 96, .triggers = 48, .ready = 48, .steps = 48 });
    }

    fn checkArrayLengths(comptime T: type, comptime lengths: anytype) void {
        inline for (@typeInfo(@TypeOf(lengths)).@"struct".fields) |field| {
            if (@typeInfo(@FieldType(T, field.name)).array.len != @field(lengths, field.name)) {
                @compileError("Preserve the version 1 checkpoint array length or migrate " ++ @typeName(T) ++ "." ++ field.name);
            }
        }
    }

    version: u16 = version,
    map: world.Name,
    display_area: ?world.Name = null,
    play_seconds: ?u64 = null,
    spawn: rest_model.Respawn,
    phase: f32,
    character: sim.progression.Character,
    soul_bud: ?SavedBud = null,
    arrows: u8,
    lantern: bool,
    sword_equip_tip_pending: ?bool = null,
    dodge_tip_seen: ?bool = null,
    damage_tip_seen: ?bool = null,
    seen_items: ?SeenItems = null,
    links: travel.Returns = .{},
    return_maps: []const travel.ReturnMap = &.{},
    chests: [sim.chest_capacity]?Chest = @splat(null),
    pickups: [arena.max_items]?[2]f32 = @splat(null),
    pickup_items: ?[arena.max_items]world.Item = null,
    pickup_loot: ?[arena.max_items]?world.Loot = null,
    cleared_vines: [sim.cave_capacity]u32 = @splat(world.unplaced_id),
    vine_sites: [sim.cave_capacity]?Vine = @splat(null),
    boulders: [arena.max_props]?Boulder = @splat(null),
    bridges: [bridge_capacity]?Bridge = @splat(null),
    gates: [arena.max_gates]?Gate = @splat(null),
    script: ScriptState = .{},

    pub fn capture(g: *const sim.Game, map: *const world.World, root_name: []const u8, phase: f32, routes: *const travel.Travel, area: *const arena.Arena) !Checkpoint {
        const name = routes.name(root_name);
        if (!world.validDestination(name)) return error.UnnamedCheckpointMap;
        const spawn = g.respawn orelse return error.NoCheckpoint;
        var state = Checkpoint{
            .map = world.boundedName(name),
            .display_area = displayArea(map, name, spawn.pos),
            .spawn = spawn,
            .phase = phase,
            .character = g.character(),
            .soul_bud = if (g.bud) |bud| SavedBud.capture(bud, root_name) else null,
            .arrows = g.arrows,
            .lantern = g.lantern,
            .sword_equip_tip_pending = if (g.tips.sword.waiting_for_equip) true else null,
            .dodge_tip_seen = if (g.tips.dodge.seen) true else null,
            .damage_tip_seen = if (g.tips.damage.seen) true else null,
            .links = try routes.checkpointLinks(g.caves.constSlice()),
            .script = .capture(&g.script, &map.script, g.chests.constSlice()),
        };
        var seen_items: SeenItems = .{};
        inline for (comptime std.enums.values(sim.Item)) |item| @field(seen_items, @tagName(item)) = g.loot_notices.seen.contains(item);
        state.seen_items = seen_items;
        for (g.chests.constSlice(), 0..) |*c, i| {
            if (c.opened == null) continue;
            const anchor = c.checkpointAnchor(g.chests.constSlice());
            state.chests[i] = .{ .x = anchor.x, .z = anchor.z, .item = anchor.item, .y = anchor.y, .loot = anchor.loot, .turn = anchor.turn, .collected = c.collected != null };
        }
        var n: usize = 0;
        var pickup_items: [arena.max_items]world.Item = @splat(legacy_pickup_item);
        for (g.items.constSlice()) |*item| {
            if (item.dropped or item.collected == null) continue;
            state.pickups[n] = .{ item.pos.x, item.pos.z };
            pickup_items[n] = item.loot.first().?;
            if (item.loot.total() != 1) {
                if (state.pickup_loot == null) state.pickup_loot = @as([arena.max_items]?world.Loot, @splat(null));
                state.pickup_loot.?[n] = item.loot;
            }
            n += 1;
        }
        if (n != 0) state.pickup_items = pickup_items;
        for (g.caves.constSlice(), 0..) |*c, i| {
            if (c.hp != 0 or !c.at.hasVines()) continue;
            const source = map.at(c.at.id) orelse continue;
            state.vine_sites[i] = .of(&source);
        }
        for (area.dropBoulders(), 0..) |*boulder, i| {
            const age = boulder.age orelse continue;
            const source = map.at(boulder.id) orelse continue;
            state.boulders[i] = .{
                .x = source.x,
                .z = source.z,
                .seed = source.seed,
                .group = source.location_name,
                .age = age,
                .shape = .of(&source),
            };
        }
        for (area.bridges(), 0..) |*span, i| {
            const progress = span.fall orelse continue;
            const placement = map.at(span.id) orelse continue;
            state.bridges[i] = .of(&placement, progress);
        }
        for (area.gates(), 0..) |gate, i| {
            const lift = gate.lift orelse continue;
            const p = map.at(gate.id) orelse continue;
            state.gates[i] = .of(&p, lift);
        }
        state.return_maps = try routes.checkpointReturnMaps(root_name, &state.links);
        return state;
    }

    pub fn deinit(state: *const Checkpoint) void {
        travel.allocator.free(state.return_maps);
    }

    pub fn summary(state: *const Checkpoint, maps: ?*const world.Store) Summary {
        const name = state.map.constSlice();
        const area = state.display_area orelse area: {
            const store = maps orelse break :area displayArea(null, name, state.spawn.pos);
            var map = store.load(name) catch break :area displayArea(null, name, state.spawn.pos);
            defer map.deinit();
            break :area displayArea(&map, name, state.spawn.pos);
        };
        return .{ .area = area, .play_seconds = state.play_seconds };
    }

    pub fn layoutProgress(state: *const Checkpoint, map: *const world.World) !arena.LayoutProgress {
        var progress = arena.LayoutProgress{};
        var bridges = claims(&state.bridges);
        var gates = claims(&state.gates);
        var boulders = claims(&state.boulders);
        for (map.placements.items) |*p| {
            switch (arena.PlacementCap.of(p.kind) orelse continue) {
                .bridges => try progress.bridges.append(if (bridges.take(p)) |bridge| bridge.progress else null),
                .gates => {
                    const saved = if (p.kind == .iron_gate) gates.take(p) else null;
                    try progress.gates.append(if (saved) |gate| gate.lift else null);
                },
                .props => if (p.isDropBoulder()) {
                    if (boulders.take(p)) |boulder| try progress.boulders.append(.{ .id = p.id, .age = boulder.age });
                },
                else => {},
            }
        }
        return progress;
    }

    fn pickupContents(state: *const Checkpoint, i: usize) world.Loot {
        if (state.pickup_loot) |*loot| if (loot[i]) |contents| return contents;
        return .one(if (state.pickup_items) |*items| items[i] else legacy_pickup_item);
    }

    pub fn restore(state: *Checkpoint, g: *sim.Game, map: *const world.World, routes: *travel.Travel, area: *arena.Arena) void {
        g.enterLoadedMap(area);
        g.restoreCharacter(state.character);
        g.bud = if (state.soul_bud) |saved| saved.restore(state.map, g.time) else null;
        g.seatBud(area);
        g.face = state.spawn.face;
        g.respawn = .{ .pos = g.pos, .face = g.face };
        routes.rememberCrystal();
        g.arrows = state.arrows;
        g.lantern = state.lantern or state.character.gear_access != .all;
        g.tips.sword = .{ .waiting_for_equip = state.sword_equip_tip_pending orelse false };
        g.tips.dodge = .{ .seen = state.dodge_tip_seen orelse false };
        g.tips.damage = .{ .seen = state.damage_tip_seen orelse false };
        if (state.seen_items) |items| {
            inline for (comptime std.enums.values(sim.Item)) |item| {
                if (@field(items, @tagName(item))) g.loot_notices.seen.insert(item);
            }
        } else {
            if (state.character.gear_access != .all and state.character.gear_access.allows(.sword)) g.loot_notices.seen.insert(.sword);
            for (&state.chests) |entry| {
                const chest = entry orelse continue;
                if (!chest.collected) continue;
                const loot = chest.anchor().contents();
                for (std.enums.values(world.Item)) |item| if (loot.count(item) != 0) g.loot_notices.seen.insert(item);
            }
            for (&state.pickups, 0..) |entry, i| {
                if (entry == null) continue;
                const loot = state.pickupContents(i);
                for (std.enums.values(world.Item)) |item| if (loot.count(item) != 0) g.loot_notices.seen.insert(item);
            }
        }
        const past = g.time - @max(@import("chest.zig").open_time, @import("vision.zig").TerrainFade.seconds);
        var chests = claims(&state.chests);
        for (g.chests.slice()) |*c| {
            const saved = chests.take(c.at) orelse continue;
            c.opened = past;
            if (saved.collected) c.collected = past;
        }
        var pickups: [arena.max_items]?Pickup = undefined;
        for (&state.pickups, &pickups, 0..) |entry, *pickup, i| {
            pickup.* = if (entry) |pos| .{ .pos = pos, .loot = state.pickupContents(i) } else null;
        }
        var unclaimed = claims(&pickups);
        for (g.items.slice()) |*item| {
            if (unclaimed.take(item) != null) item.collected = past;
        }
        for (g.caves.slice()) |*c| {
            if (!c.at.hasVines() or c.at.id == world.unplaced_id) continue;
            if (std.mem.indexOfScalar(u32, &state.cleared_vines, c.at.id) != null) c.hp = 0;
            const placement = map.at(c.at.id) orelse continue;
            for (&state.vine_sites) |entry| {
                const saved = entry orelse continue;
                if (!saved.matches(&placement)) continue;
                c.hp = 0;
                break;
            }
        }
        state.script.restore(&g.script, &map.script, g.chests.constSlice());
        routes.restoreReturns(g, &state.links, map);
        routes.restoreReturnMaps(&state.return_maps);
        driver.prime(g, state.phase, area);
    }
};

fn read(dir: std.fs.Dir, slot: Slot) !Checkpoint {
    const bytes = try dir.readFileAlloc(world.gpa, slot.path(), byte_limit);
    defer world.gpa.free(bytes);
    var parsed = try std.json.parseFromSlice(Checkpoint, world.gpa, bytes, .{});
    defer parsed.deinit();
    const state = &parsed.value;
    if (state.version != version) return error.UnsupportedSaveVersion;
    if (!state.character.tree.valid()) return error.InvalidPassiveTree;
    if (state.character.flask_life > sim.progression.flask_pool) return error.InvalidFlaskAllotment;
    if (!state.character.loadout.allowedBy(state.character.gear_access)) return error.InvalidLoadout;
    if (!world.validName(state.map)) return error.InvalidCheckpointMap;
    if (state.display_area) |name| if (!validArea(name)) {
        state.display_area = null;
    };
    if (!state.links.valid()) return error.InvalidCheckpointLinks;
    for (state.return_maps) |*entry| if (!entry.valid()) return error.InvalidCheckpointLinks;
    if (!std.math.isFinite(state.phase) or state.phase < 0 or state.phase >= 1) return error.InvalidCheckpointTime;
    const pos = state.spawn.pos;
    const face = state.spawn.face;
    if (!world.largest_floor.contains(pos.x, pos.z) or !std.math.isFinite(pos.y) or
        face.y != 0 or !std.math.approxEqAbs(f32, calc.lengthXZ(face), 1, 0.001)) return error.InvalidCheckpointPosition;
    for (&state.boulders) |entry| if (entry) |boulder| {
        if (!std.math.isFinite(boulder.age) or boulder.age < 0 or boulder.group.len > boulder.group.capacity()) return error.InvalidCheckpointBoulder;
    };
    for (&state.bridges) |entry| if (entry) |bridge| {
        if (!std.math.isFinite(bridge.progress) or bridge.progress < 0 or bridge.progress > 1) return error.InvalidCheckpointBridge;
    };
    for (&state.gates) |entry| if (entry) |gate| {
        if (!std.math.isFinite(gate.lift) or gate.lift < 0 or gate.lift > 1) return error.InvalidCheckpointGate;
    };
    var checkpoint = state.*;
    checkpoint.return_maps = try travel.allocator.dupe(travel.ReturnMap, state.return_maps);
    return checkpoint;
}

pub fn load(slot: Slot) !Checkpoint {
    var dir = try world.storeDir(null, "", false);
    defer dir.close();
    return read(dir, slot);
}

fn write(dir: std.fs.Dir, slot: Slot, state: *const Checkpoint, publication: world.Publication) !void {
    try world.writeJsonAtomic(dir, slot.path(), state, byte_limit, publication);
}

pub const ActiveSlot = struct {
    slot: Slot,
    publication: world.Publication,

    pub fn save(active: *ActiveSlot, state: *const Checkpoint) !void {
        var dir = try world.storeDir(null, "", true);
        defer dir.close();
        try active.saveTo(dir, state);
    }

    fn saveTo(active: *ActiveSlot, dir: std.fs.Dir, state: *const Checkpoint) !void {
        try write(dir, active.slot, state, active.publication);
        active.publication = .replace;
    }
};

test "a first checkpoint preserves a slot filled after New Game was selected" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var first = ActiveSlot{ .slot = .one, .publication = .create };
    var second = first;
    var state = Checkpoint{ .map = world.boundedName(world.fixture_map), .spawn = .{ .pos = sim.zero, .face = sim.facingOf(0) }, .phase = 0.4, .character = .new_game, .arrows = 0, .lantern = true };

    try first.saveTo(tmp.dir, &state);
    state.character.souls = 12;
    try std.testing.expectError(error.PathAlreadyExists, second.saveTo(tmp.dir, &state));
    try std.testing.expectEqual(world.Publication.create, second.publication);
    const original = try read(tmp.dir, .one);
    defer original.deinit();
    try std.testing.expectEqual(@as(u16, 0), original.character.souls);

    try first.saveTo(tmp.dir, &state);
    const updated = try read(tmp.dir, .one);
    defer updated.deinit();
    try std.testing.expectEqual(@as(u16, 12), updated.character.souls);
}

pub fn scan(maps: *const world.Store) [count]Status {
    var result: [count]Status = undefined;
    for (std.enums.values(Slot)) |slot| {
        const status = &result[@intFromEnum(slot)];
        const state = load(slot) catch |err| {
            status.* = if (err == error.FileNotFound) .empty else .unreadable;
            continue;
        };
        defer state.deinit();
        status.* = .{ .ready = state.summary(maps) };
    }
    return result;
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
    _ = try map.add(.{ .kind = .cracked_soul, .x = -3, .z = 3 });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = sim.v(-2, 0, -3), .face = sim.facingOf(90) };
    g.chests.slice()[1].opened = g.time;
    g.collectChestLoot(1);
    g.chests.slice()[2].opened = g.time;
    const hud = @import("hud.zig");
    try std.testing.expect(hud.stepSwordTip(&g, .{ .confirm = true }, .zero(), hud.View.reference, 0.2));
    g.pos = g.items.constSlice()[0].pos;
    g.update(.{ .interact = true }, area);
    for (0..sim.ticksOf(@import("vision.zig").TerrainFade.seconds) + 1) |_| g.update(.{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.items.constSlice()[0].opacity(g.time));
    g.souls = 29;
    g.flask_life = 3;
    g.bud = .{ .pos = sim.v(2, 0, -3), .souls = 40 };
    g.arrows = 4;
    g.lantern = false;
    g.tips.dodge.seen = true;
    var routes = travel.Travel{};
    defer routes.deinit();
    var state = try Checkpoint.capture(&g, &map, world.fixture_map, 0.4, &routes, area);
    state.play_seconds = 3925;
    try write(tmp.dir, .one, &state, .replace);
    state.character.souls = 77;
    try write(tmp.dir, .three, &state, .replace);
    try std.testing.expectError(error.FileNotFound, read(tmp.dir, .two));
    try std.testing.expectEqual(@as(u16, 77), (try read(tmp.dir, .three)).character.souls);
    var saved = try read(tmp.dir, .one);
    try std.testing.expectEqual(Checkpoint.SeenItems{ .sword = true, .cracked_soul = true }, saved.seen_items.?);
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
    try std.testing.expectEqual(@as(u16, 29), g.souls);
    try std.testing.expectEqual(@as(u8, 3), g.flaskCharges(.life));
    try std.testing.expectEqual(@as(u8, 0), g.flaskCharges(.mana));
    try std.testing.expectEqual(@as(u16, 40), g.localBud().?.souls);
    try std.testing.expectEqual(sim.v(2, 0, -3), g.localBud().?.pos);
    try std.testing.expectEqual(@as(f32, 1), g.localBud().?.growth(g.time));
    try std.testing.expectEqual(@as(u8, 4), g.arrows);
    try std.testing.expect(!g.tips.sword.active and g.tips.sword.waiting_for_equip);
    try std.testing.expect(g.tips.dodge.seen and !g.tips.dodge.active);
    try std.testing.expect(g.loot_notices.seen.contains(.sword) and g.loot_notices.seen.contains(.cracked_soul));
    try std.testing.expect(g.loot_notices.popups.len == 0 and g.loot_notices.toasts.len == 0);
    try std.testing.expect(g.items.constSlice()[0].collected != null);
    g.pos = g.items.constSlice()[0].pos;
    try std.testing.expect(g.reachable(area) == null);
    try std.testing.expect(!g.lantern and g.chests.constSlice()[1].collected != null and g.script.started);
    try std.testing.expect(g.chests.constSlice()[0].opened == null);
    try std.testing.expect(g.chests.constSlice()[2].opened != null);
    var tutorial = saved;
    tutorial.character = .new_game;
    tutorial.dodge_tip_seen = null;
    tutorial.seen_items = null;
    tutorial.restore(&g, &map, &routes, area);
    try std.testing.expect(g.lantern and g.weapon() == .empty);
    try std.testing.expect(!g.tips.dodge.seen);
    try std.testing.expect(g.loot_notices.seen.contains(.sword) and g.loot_notices.seen.contains(.cracked_soul));
    state.spawn.face = sim.zero;
    try write(tmp.dir, .two, &state, .replace);
    try std.testing.expectError(error.InvalidCheckpointPosition, read(tmp.dir, .two));
    state.spawn.face = saved.spawn.face;
    state.links.doors[1] = .{ .arrival = 1, .source = .{ .map = state.map, .door = 2 } };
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
    var ground = world.Loot.one(.buckler);
    ground.set(.arrows, 12);
    const pickup = try map.add(.{ .kind = .cracked_soul, .x = -3, .z = 3, .loot = ground });
    var chest = world.Loot.one(.spear);
    chest.set(.arrows, 20);
    chest.set(.cracked_soul, 3);
    _ = try map.add(.{ .kind = .chest, .x = 3, .z = 3, .loot = chest });
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.restoreCharacter(.new_game);
    g.arrows = 0;
    g.respawn = .{ .pos = g.pos, .face = g.face };
    g.pos = g.items.constSlice()[0].pos;
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u8, 12), g.arrows);
    g.chests.slice()[0].opened = g.time;
    g.collectChestLoot(0);
    g.collectChestLoot(0);
    try std.testing.expect(g.gear_access.allows(.buckler) and g.gear_access.allows(.spear));
    try std.testing.expect(!g.gear_access.allows(.sword));
    try std.testing.expectEqual(@as(u8, 32), g.arrows);
    try std.testing.expectEqual(@as(u16, 3 * loot_model.cracked_soul_value), g.souls);
    try std.testing.expect(g.loot_notices.seen.contains(.buckler) and g.loot_notices.seen.contains(.spear));
    try std.testing.expectEqual(@as(u16, 20), g.loot_notices.toasts.constSlice()[0].count);

    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, world.fixture_map, 0.4, &routes, area);
    try std.testing.expectEqual(@as(u8, 0xc0), @intFromEnum(state.character.gear_access));
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expect(g.gear_access.allows(.buckler) and g.gear_access.allows(.spear));
    try std.testing.expect(g.items.constSlice()[0].collected != null);
    try std.testing.expect(g.chests.constSlice()[0].collected != null);
    try std.testing.expectEqual(@as(u8, 32), g.arrows);
    map.get(pickup).?.loot.set(.arrows, 13);
    try area.loadPlayable(&map, saved.spawn.pos);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(@as(u8, 13), g.items.constSlice()[0].loot.count(.arrows));
    try std.testing.expect(g.items.constSlice()[0].collected == null);
}

test "older checkpoints get the authored area title and an unknown playtime" {
    const start = world.startingName() orelse return error.MissingStartingMap;
    var map = try world.loadBundled(start);
    defer map.deinit();
    try std.testing.expectEqualStrings("Mirevein Coast", displayArea(&map, start, sim.zero).constSlice());
    try std.testing.expectEqualStrings("Murkwater Basin", displayArea(&map, start, sim.v(2.33, 0, -94.7)).constSlice());

    const legacy = struct {
        map: world.Name,
        spawn: rest_model.Respawn = .{ .pos = sim.zero, .face = sim.facingOf(0) },
        phase: f32 = 0.4,
        character: sim.progression.Character = .{},
        arrows: u8 = 0,
        lantern: bool = false,
    }{ .map = world.boundedName(start) };
    const allocator = std.testing.allocator;
    const json = try std.json.stringifyAlloc(allocator, legacy, .{});
    defer allocator.free(json);
    const parsed = try std.json.parseFromSlice(Checkpoint, allocator, json, .{});
    defer parsed.deinit();
    try std.testing.expectEqual(@as(?u64, null), parsed.value.play_seconds);
    try std.testing.expectEqual(@as(?world.Name, null), parsed.value.display_area);
    var buffer: Summary.PlayTimeBuffer = undefined;
    const summary = Summary{ .area = displayArea(&map, parsed.value.map.constSlice(), parsed.value.spawn.pos), .play_seconds = parsed.value.play_seconds };
    try std.testing.expectEqualStrings("Mirevein Coast", summary.area.constSlice());
    try std.testing.expectEqualStrings("—", summary.playTime(&buffer));
}

test "a legacy map label with invalid UTF-8 does not make the checkpoint unreadable" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var map = try world.parse("version: 5\nname: Caf\xe9\n");
    defer map.deinit();
    const state = Checkpoint{
        .map = world.boundedName("test_coast"),
        .display_area = map.name,
        .spawn = .{ .pos = sim.zero, .face = sim.facingOf(0) },
        .phase = 0.4,
        .character = .{},
        .arrows = 0,
        .lantern = false,
    };
    try write(tmp.dir, .one, &state, .replace);
    const saved = try read(tmp.dir, .one);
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
    const collapse = world.boundedName("collapse");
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
    var state = try Checkpoint.capture(&g, &map, world.fixture_map, 0.4, &routes, area);
    area.resetBoulders();

    const progress = try state.layoutProgress(&map);
    _ = try lighting.Renderer.loadPlayableMap(null, &map, .{ .target = state.spawn.pos, .progress = &progress }, area);
    state.restore(&g, &map, &routes, area);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expect(!std.meta.eql(state.spawn.pos, g.pos));
    try std.testing.expect(area.fitsAt(g.pos, arena.actor_radius));
}

test "checkpoint boulders with a shared origin keep distinct fall ages after reordering" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    const collapse = world.boundedName("collapse");
    const trigger = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = collapse });
    for ([_]f32{ 3, -3 }) |x| {
        _ = try map.add(.{ .kind = .boulder, .x = -5, .z = 0, .location_name = collapse, .roll_to = .{ x, 0 } });
    }
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.respawn = .{ .pos = g.pos, .face = g.face };
    try std.testing.expect(area.startBoulders(trigger));
    const landings = area.advanceBoulders(sim.v(3, 0, 0), 2);
    try std.testing.expect(!landings.isSet(0) and landings.isSet(1));
    const state = try Checkpoint.capture(&g, &map, world.fixture_map, 0.4, &.{}, area);
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);

    std.mem.swap(world.Placement, &map.placements.items[1], &map.placements.items[2]);
    const revised_name = world.fixtureName("checkpoint_boulders");
    const store = world.Store{ .root = tmp.dir };
    try store.save(&map, revised_name);
    var revised = try store.load(revised_name);
    defer revised.deinit();
    const progress = try saved.layoutProgress(&revised);
    _ = try @import("lighting.zig").Renderer.loadPlayableMap(null, &revised, .{ .target = saved.spawn.pos, .progress = &progress }, area);
    try std.testing.expect(area.dropBoulders()[0].landed());
    try std.testing.expect(!area.dropBoulders()[1].landed());

    saved.boulders[0].?.shape = null;
    saved.boulders[1].?.shape = null;
    const legacy = (try saved.layoutProgress(&revised)).boulders;
    try std.testing.expectEqual(saved.boulders[0].?.age, legacy.constSlice()[0].age);
    try std.testing.expectEqual(saved.boulders[1].?.age, legacy.constSlice()[1].age);
}

test "a nested cave checkpoint preserves return routes through maps loaded after Continue" {
    const root_name = world.cave_fixture;
    const middle_name = world.fixtureName("checkpoint_middle_cave");
    const end_name = world.fixtureName("checkpoint_end_cave");
    var root = try world.loadBundled(root_name);
    defer root.deinit();
    var middle = try root.clone();
    defer middle.deinit();
    var end = try root.clone();
    defer end.deinit();
    root.placements.items[0].destination = world.boundedName(middle_name);
    root.placements.items[0].target_door = world.boundedName("middle_in");
    middle.placements.items[0].door_name = world.boundedName("middle_in");
    middle.placements.items[1].kind = .cave;
    middle.placements.items[1].destination = world.boundedName(end_name);
    middle.placements.items[1].target_door = world.boundedName("end_in");
    end.placements.items[0].door_name = world.boundedName("end_in");

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world.Store{ .root = tmp.dir };
    try store.save(&root, root_name);
    try store.save(&middle, middle_name);
    try store.save(&end, end_name);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&root, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const root_landing = g.caves.constSlice()[0].at.landing();
    var routes = travel.Travel{};
    defer routes.deinit();

    const Passage = struct {
        fn cross(t: *travel.Travel, hero: *sim.Game, door: usize, map: *const world.World, name: []const u8, maps: world.Store, a: *arena.Arena) void {
            hero.cave_request = door;
            t.begin(hero);
            for (0..3) |_| _ = t.step(hero, 1, 0.4, map, name, maps, null, a);
        }
    };
    Passage.cross(&routes, &g, 0, &root, root_name, store, area);
    Passage.cross(&routes, &g, 1, &root, root_name, store, area);
    try std.testing.expectEqualStrings(end_name, routes.name(root_name));
    g.respawn = .{ .pos = g.pos, .face = g.face };
    const captured = try Checkpoint.capture(&g, routes.map(&root), root_name, 0.4, &routes, area);
    defer captured.deinit();
    try write(tmp.dir, .one, &captured, .replace);
    routes.deinit();

    var saved = try read(tmp.dir, .one);
    defer saved.deinit();
    try area.loadPlayable(&end, saved.spawn.pos);
    saved.restore(&g, &end, &routes, area);
    const resaved = try Checkpoint.capture(&g, &end, end_name, 0.4, &routes, area);
    defer resaved.deinit();
    try std.testing.expectEqual(captured.return_maps.len, resaved.return_maps.len);
    Passage.cross(&routes, &g, 0, &end, end_name, store, area);
    try std.testing.expectEqualStrings(middle_name, routes.name(end_name));
    try std.testing.expect(g.caves.constSlice()[0].returnable);
    Passage.cross(&routes, &g, 0, &end, end_name, store, area);
    try std.testing.expectEqualStrings(root_name, routes.name(end_name));
    try std.testing.expectEqual(root_landing, g.pos);
}

test "a cave checkpoint requires a named source for its automatic return" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world.Store{ .root = tmp.dir };
    try travel.saveAutomaticReturnFixture(&store);
    var root = try world.loadBundled(world.cave_fixture);
    defer root.deinit();
    root.placements.items[0].destination = world.boundedName(travel.automatic_return_fixture);
    const area = try arena.Arena.create();
    defer area.destroy();
    var routes = travel.Travel{};
    defer routes.deinit();
    for ([_][]const u8{ "", world.cave_fixture }) |root_name| {
        try area.loadPlayable(&root, null);
        var g = sim.Game.fresh(area);
        defer g.deinit();
        g.cave_request = 0;
        routes.begin(&g);
        for (0..3) |_| _ = routes.step(&g, 1, 0.4, &root, root_name, store, null, area);
        try std.testing.expectEqual(@as(usize, 1), g.caves.len);
        try std.testing.expect(area.underground() and g.caves.constSlice()[0].returnable);
        g.respawn = .{ .pos = g.pos, .face = g.face };
        const saved = Checkpoint.capture(&g, routes.map(&root), root_name, 0.4, &routes, area);
        if (root_name.len == 0) {
            try std.testing.expectError(error.UnnamedCheckpointReturnMap, saved);
        } else {
            try std.testing.expectEqualStrings(travel.automatic_return_fixture, (try saved).map.constSlice());
        }
        g.cave_request = 0;
        routes.begin(&g);
        for (0..3) |_| _ = routes.step(&g, 1, 0.4, &root, root_name, store, null, area);
        try std.testing.expect(!area.underground());
        routes.deinit();
    }
}

test "an open iron gate is restored before checkpoint spawn validation" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var map = try world.parse("version: 5\nat: gate -6 0\nat: iron_gate 0 0 90 1 seed=41\n");
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, sim.v(-1, 0, 0));
    var g = sim.Game.fresh(area);
    defer g.deinit();
    area.openGate(1);
    area.advanceGates(arena.Gate.lift_time);
    g.respawn = .{ .pos = sim.v(0, 0, 0), .face = g.face };
    var routes = travel.Travel{};
    defer routes.deinit();
    const state = try Checkpoint.capture(&g, &map, "test_iron_gate", 0.4, &routes, area);
    try write(tmp.dir, .one, &state, .replace);
    const saved = try read(tmp.dir, .one);

    var revised = try world.parse("version: 5\nat: iron_gate 0 0 90 1 seed=41\nat: gate -6 0\n");
    defer revised.deinit();
    try area.loadPlayable(&revised, sim.v(-1, 0, 0));
    try std.testing.expect(!area.fitsAt(saved.spawn.pos, arena.actor_radius));
    const progress = try saved.layoutProgress(&revised);
    _ = try @import("lighting.zig").Renderer.loadPlayableMap(null, &revised, .{ .target = saved.spawn.pos, .progress = &progress }, area);
    try std.testing.expectEqual(saved.spawn.pos, area.heroStart());
    try std.testing.expectEqual(@as(?f32, 1), area.gates()[0].lift);
    try std.testing.expect(area.gates()[1].lift == null);
}

test "a checkpoint restores the fallen bridge before seating the hero on its deck" {
    const lighting = @import("lighting.zig");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = try world.loadBundled(world.bridge_fixture);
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
    const state = try Checkpoint.capture(&g, &map, world.bridge_fixture, 0.4, &routes, area);
    try write(tmp.dir, .one, &state, .replace);
    var saved = try read(tmp.dir, .one);
    const progress = try saved.layoutProgress(&map);
    _ = try lighting.Renderer.loadPlayableMap(null, &map, .{ .target = saved.spawn.pos, .progress = &progress }, area);
    saved.restore(&g, &map, &routes, area);
    try std.testing.expect(!area.bridges()[0].landed());
    try std.testing.expect(area.bridges()[bridge_index].landed());
    try std.testing.expectEqual(seat, g.pos);
}

test "a full group of triggered boulders fits in a save slot" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var state = Checkpoint{
        .map = world.boundedName("capacity"),
        .spawn = .{ .pos = sim.zero, .face = sim.facingOf(0) },
        .phase = 0.4,
        .character = .{},
        .arrows = 0,
        .lantern = false,
    };
    for (&state.boulders, 0..) |*entry, i| {
        const boulder = world.Placement{ .kind = .boulder, .x = @floatFromInt(i % 16), .z = @floatFromInt(i / 16), .seed = i, .roll_to = .{ -3, 5 } };
        entry.* = .{ .x = boulder.x, .z = boulder.z, .seed = boulder.seed, .group = world.boundedName("a"), .age = 1, .shape = .of(&boulder) };
    }
    try write(tmp.dir, .one, &state, .replace);
    const saved = try read(tmp.dir, .one);
    try std.testing.expectEqualDeep(state.boulders, saved.boulders);
}
