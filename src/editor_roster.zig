const std = @import("std");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const grove = @import("grove.zig");
const jitter = @import("jitter.zig");
const map_placement = @import("placement.zig");
const Bounds = @import("paper.zig").Bounds;
const Edits = @import("grove_chunks.zig").Edits;

const Editor = editor.Editor;
const Kind = map_placement.Kind;
const Placement = map_placement.Placement;
const terrain = arena.terrain;
const Rect = terrain.Rect;
const Ground = terrain.Ground;
const gpa = std.heap.page_allocator;

const Flags = std.EnumSet(Flag);

pub const Flag = enum {
    reed,
    mount,
    marked,
    tailored,
    landform,
    linked,
    actor,

    pub fn of(flag: Flag, p: *const Placement) bool {
        return switch (flag) {
            .reed => @import("dragonfly_perch.zig").isReed(p.kind),
            .mount => p.kind == .wall or p.kind == .pier,
            .marked => p.kind == .location or p.kind == .iron_gate or p.kind.has(.fell_from_far) or p.roll_to != null,
            .tailored => !p.tailoring.empty(),
            .landform => p.kind.affectsTerrain(),
            .linked => p.kind == .fog_door or p.kind.has(.target_door) or p.isDropBoulder(),
            .actor => !grove.baked(p.kind) or arena.litKind(p.kind),
        };
    }

    fn all(p: *const Placement) Flags {
        var flags = Flags{};
        for (std.enums.values(Flag)) |flag| flags.setPresent(flag, flag.of(p));
        return flags;
    }
};

pub const Row = struct {
    id: u32,
    kind: Kind,
    x: f32,
    z: f32,
    reach: Rect,
    flags: Flags,
    // Unset until the row is first seated.
    rise: f32 = std.math.nan(f32),
    seat: u64 = 0,
    bound: ?Bounds = null,
};

pub const Roster = struct {
    rows: std.MultiArrayList(Row) = .{},
    census: arena.PlacementCensus = .{},
    touched: std.ArrayListUnmanaged(u32) = .{},
    unseated: std.ArrayListUnmanaged(u32) = .{},
    stirring: std.ArrayListUnmanaged(u32) = .{},
    listed: std.EnumArray(Flag, std.ArrayListUnmanaged(u32)) = .initFill(.{}),
    log: std.ArrayListUnmanaged(u32) = .{},
    epoch: u64 = 1,
    stirred: [Tiles.bit_length]u64 = @splat(0),
    clock: u64 = 0,
    seats: u64 = 0,
    seated: bool = false,
    reeds_changed: bool = false,
    ground: Ground.Moment = .{},
    of: ?Of = null,

    const Tiles = Ground.TileSet;

    const Of = struct {
        map: u32,
        floor: @import("terrain_grid.zig").Floor,

        fn of(e: *const Editor) Of {
            return .{ .map = e.map_serial, .floor = e.map.floor() };
        }
    };

    pub fn deinit(r: *Roster) void {
        r.rows.deinit(gpa);
        r.touched.deinit(gpa);
        r.unseated.deinit(gpa);
        r.stirring.deinit(gpa);
        for (&r.listed.values) |*listed| listed.deinit(gpa);
        r.log.deinit(gpa);
        r.* = .{};
    }

    pub fn touch(r: *Roster, id: u32) void {
        if (r.of == null or (r.touched.items.len != 0 and r.touched.getLast() == id)) return;
        if (r.touched.items.len > r.rows.len) {
            r.of = null;
            return;
        }
        r.touched.append(gpa, id) catch {
            r.of = null;
        };
    }

    pub fn sync(r: *Roster, e: *const Editor) !void {
        errdefer r.of = null;
        if (!r.belongs(e) or !try r.follow(e)) try r.rebuild(e);
        r.touched.clearRetainingCapacity();
        r.of = .of(e);
    }

    fn belongs(r: *const Roster, e: *const Editor) bool {
        return std.meta.eql(r.of orelse return false, Of.of(e));
    }

    fn current(r: *const Roster, e: *const Editor) bool {
        return r.belongs(e) and r.touched.items.len == 0 and r.matches(e);
    }

    // The indices of the placements with one flag. Holds until the next call for that flag.
    pub fn list(r: *Roster, flag: Flag) ![]const u32 {
        const listed = r.listed.getPtr(flag);
        listed.clearRetainingCapacity();
        for (r.rows.items(.flags), 0..) |flags, i| if (flags.contains(flag)) try listed.append(gpa, @intCast(i));
        return listed.items;
    }

    pub fn some(r: *Roster, e: *const Editor, flag: Flag) !map_placement.Some {
        return .{ .items = e.map.placements.items, .at = try r.list(flag) };
    }

    pub const Seen = struct { epoch: u64, count: usize, ground: Ground.Moment };

    pub fn seen(r: *const Roster, e: *const Editor) Seen {
        return .{ .epoch = r.epoch, .count = r.log.items.len, .ground = e.builtGround().tiles.moment() };
    }

    // Sorted ids of the placements edited since, and of those near ground that changed. Null when too much did to tell.
    pub fn changedSince(r: *const Roster, e: *const Editor, since: Seen, out: *std.ArrayListUnmanaged(u32)) !?[]const u32 {
        const tiles = &e.builtGround().tiles;
        if (since.epoch != r.epoch or !tiles.continues(since.ground)) return null;
        out.clearRetainingCapacity();
        try out.appendSlice(gpa, r.log.items[since.count..]);
        if (tiles.clock != since.ground.clock) {
            const near = tiles.changedAround(since.ground.clock);
            for (r.rows.items(.x), r.rows.items(.z), r.rows.items(.id)) |x, z, id| if (near.isSet(terrain.tileAt(x, z))) try out.append(gpa, id);
        }
        std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
        var kept: usize = 0;
        for (out.items) |id| {
            if (kept != 0 and out.items[kept - 1] == id) continue;
            out.items[kept] = id;
            kept += 1;
        }
        out.shrinkRetainingCapacity(kept);
        return out.items;
    }

    fn newEpoch(r: *Roster) void {
        r.epoch += 1;
        r.log.clearRetainingCapacity();
    }

    fn rebuild(r: *Roster, e: *const Editor) !void {
        r.of = null;
        r.newEpoch();
        r.clock += 1;
        r.stirred = @splat(r.clock);
        r.census = .{};
        r.unseated.clearRetainingCapacity();
        r.seated = false;
        r.seats = 0;
        const items = e.map.placements.items;
        r.rows.shrinkRetainingCapacity(0);
        try r.rows.ensureTotalCapacity(gpa, items.len);
        for (items) |*p| {
            r.census.add(p.kind);
            r.rows.appendAssumeCapacity(rowOf(e, p));
        }
    }

    fn follow(r: *Roster, e: *const Editor) !bool {
        const ids = r.touched.items;
        if (ids.len == 0) return r.matches(e);
        std.mem.sort(u32, ids, {}, std.sort.asc(u32));
        r.clock += 1;
        if (r.log.items.len > r.rows.len + ids.len) r.newEpoch();
        try r.log.appendSlice(gpa, ids);
        var gone = std.ArrayListUnmanaged(usize){};
        defer gone.deinit(gpa);
        var added = std.ArrayListUnmanaged(usize){};
        defer added.deinit(gpa);
        for (ids, 0..) |id, n| {
            if (n != 0 and ids[n - 1] == id) continue;
            const row = r.indexOf(id);
            if (row) |i| {
                r.reeds_changed = r.reeds_changed or r.rows.items(.flags)[i].contains(.reed);
                r.census.drop(r.rows.items(.kind)[i]);
                r.seats -%= r.rows.items(.seat)[i];
                r.stirred[terrain.tileAt(r.rows.items(.x)[i], r.rows.items(.z)[i])] = r.clock;
            }
            const slot = e.map.indexOf(id) orelse {
                if (row) |i| try gone.append(gpa, i);
                continue;
            };
            const p = &e.map.placements.items[slot];
            r.census.add(p.kind);
            r.stirred[terrain.tileAt(p.x, p.z)] = r.clock;
            if (row) |i| r.rows.set(i, rowOf(e, p)) else try added.append(gpa, slot);
            if (r.seated) try r.unseated.append(gpa, id);
        }
        r.remove(gone.items);
        try r.insert(e, added.items);
        return r.matches(e);
    }

    fn matches(r: *const Roster, e: *const Editor) bool {
        const items = e.map.placements.items;
        return items.len == r.rows.len and (items.len == 0 or items[items.len - 1].id == r.rows.items(.id)[items.len - 1]);
    }

    fn remove(r: *Roster, gone: []const usize) void {
        if (gone.len == 0) return;
        const rows = r.rows.slice();
        inline for (comptime std.enums.values(std.MultiArrayList(Row).Field)) |field| {
            const column = rows.items(field);
            closeGaps(@TypeOf(column[0]), column, gone);
        }
        r.rows.shrinkRetainingCapacity(rows.len - gone.len);
    }

    fn insert(r: *Roster, e: *const Editor, slots: []const usize) !void {
        if (slots.len == 0) return;
        const held = r.rows.len;
        try r.rows.resize(gpa, held + slots.len);
        const rows = r.rows.slice();
        if (slots[slots.len - 1] >= rows.len) return;
        inline for (comptime std.enums.values(std.MultiArrayList(Row).Field)) |field| {
            const column = rows.items(field);
            var end = held;
            var left = slots.len;
            while (left != 0) : (left -= 1) {
                const from = slots[left - 1] + 1 - left;
                if (from > end) break;
                std.mem.copyBackwards(@TypeOf(column[0]), column[from + left ..], column[from..end]);
                end = from;
            }
        }
        for (slots) |slot| r.rows.set(slot, rowOf(e, &e.map.placements.items[slot]));
    }

    pub fn stirredSince(r: *const Roster, clock: u64) Tiles {
        var tiles = Tiles.initEmpty();
        for (r.stirred, 0..) |at, tile| tiles.setValue(tile, at > clock);
        return tiles;
    }

    // Everything in the tiles stirred since `clock`. Holds until the next call.
    pub fn editsSince(r: *Roster, e: *const Editor, clock: u64) !Edits {
        const tiles = r.stirredSince(clock);
        r.stirring.clearRetainingCapacity();
        for (r.rows.items(.x), r.rows.items(.z), 0..) |x, z, i| if (tiles.isSet(terrain.tileAt(x, z))) try r.stirring.append(gpa, @intCast(i));
        return .{ .tiles = tiles, .placements = .{ .items = e.map.placements.items, .at = r.stirring.items }, .clock = r.clock };
    }

    pub fn indexOf(r: *const Roster, id: u32) ?usize {
        return std.sort.binarySearch(u32, r.rows.items(.id), id, struct {
            fn order(key: u32, item: u32) std.math.Order {
                return std.math.order(key, item);
            }
        }.order);
    }

    pub fn seat(r: *Roster, e: *const Editor) !void {
        const ground = e.builtGround();
        var reeds: ?map_placement.Some = null;
        if (!r.seated or !ground.tiles.continues(r.ground)) {
            for (0..r.rows.len) |i| try r.seatRow(e, i, &reeds);
            r.seated = true;
        } else {
            var reeds_moved = r.reeds_changed;
            for (r.unseated.items) |id| {
                const i = r.indexOf(id) orelse continue;
                try r.seatRow(e, i, &reeds);
                reeds_moved = reeds_moved or r.rows.items(.flags)[i].contains(.reed);
            }
            if (r.ground.clock != ground.tiles.clock) {
                // An object can read the ground a little beyond its own tile.
                const near = ground.tiles.changedAround(r.ground.clock);
                for (r.rows.items(.x), r.rows.items(.z), 0..) |x, z, i| {
                    if (!near.isSet(terrain.tileAt(x, z))) continue;
                    try r.seatRow(e, i, &reeds);
                    reeds_moved = reeds_moved or r.rows.items(.flags)[i].contains(.reed);
                }
            }
            if (reeds_moved) for (r.rows.items(.kind), 0..) |kind, i| if (kind == .dragonfly) {
                if (reeds == null) reeds = try r.some(e, .reed);
                r.rows.items(.bound)[i] = e.boundWithReeds(e.map.placements.items[i], reeds);
            };
        }
        r.unseated.clearRetainingCapacity();
        r.reeds_changed = false;
        r.ground = ground.tiles.moment();
    }

    fn seatRow(r: *Roster, e: *const Editor, i: usize, reeds: *?map_placement.Some) !void {
        const p = &e.map.placements.items[i];
        if (p.kind == .dragonfly and reeds.* == null) reeds.* = try r.some(e, .reed);
        const rise = e.builtGround().seatRise(p);
        const sum = seatOf(e.builtGround(), p, rise);
        r.seats = r.seats -% r.rows.items(.seat)[i] +% sum;
        r.rows.items(.seat)[i] = sum;
        const held = &r.rows.items(.rise)[i];
        defer held.* = rise;
        if (held.* != rise or boundReadsGround(p.kind)) r.rows.items(.bound)[i] = if (drawnBound(p.kind)) e.boundWithReeds(p.*, reeds.*) else null;
    }
};

pub fn each(e: *const Editor, comptime flag: Flag) Each(flag) {
    return .{ .e = e, .current = e.roster.current(e) };
}

fn Each(comptime flag: Flag) type {
    return struct {
        e: *const Editor,
        current: bool,
        at: usize = 0,

        pub fn next(it: *@This()) ?*const Placement {
            const items = it.e.map.placements.items;
            const flags = it.e.roster.rows.items(.flags);
            while (it.at < items.len) {
                const i = it.at;
                it.at += 1;
                if (if (it.current) flags[i].contains(flag) else flag.of(&items[i])) return &items[i];
            }
            return null;
        }
    };
}

pub fn closeGaps(comptime T: type, items: []T, gone: []const usize) void {
    if (gone.len == 0) return;
    var kept = gone[0];
    for (gone, 0..) |from, n| {
        const next = if (n + 1 < gone.len) gone[n + 1] else items.len;
        std.mem.copyForwards(T, items[kept..], items[from + 1 .. next]);
        kept += next - from - 1;
    }
}

pub fn drawnBound(kind: Kind) bool {
    return kind != .location and kind != .twinned_centipede and !kind.bridge();
}

fn rowOf(e: *const Editor, p: *const Placement) Row {
    return .{
        .id = p.id,
        .kind = p.kind,
        .x = p.x,
        .z = p.z,
        .reach = jitter.reachOf(p.*, e.map.floor()),
        .flags = Flag.all(p),
    };
}

fn boundReadsGround(kind: Kind) bool {
    return kind.cliff() or kind == .ladder or kind == .fish or kind == .dragonfly;
}

fn seatOf(ground: *const Ground, p: *const Placement, rise: f32) u64 {
    if (!grove.baked(p.kind) and !p.kind.fixture()) return 0;
    var h = std.hash.Wyhash.init(1);
    std.hash.autoHash(&h, p.id);
    if (p.kind.floating()) {
        const seated = ground.seat(p.*);
        const anchor = grove.floatingAnchor(p.*, seated, ground);
        std.hash.autoHash(&h, @as(u32, @bitCast(seated.lift)));
        std.hash.autoHash(&h, @as(u32, @bitCast(anchor.z)));
    } else std.hash.autoHash(&h, @as(u32, @bitCast(rise)));
    return h.final();
}
