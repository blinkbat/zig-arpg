const std = @import("std");
const grid_data = @import("terrain_grid.zig");
const relief = @import("relief.zig");
const terrain = @import("terrain.zig");
const terrain_corners = @import("terrain_corners.zig");
const terrain_ponds = @import("terrain_ponds.zig");
const world = @import("world.zig");
const Placement = @import("placement.zig").Placement;

const Cell = terrain.Cell;
const CellSet = grid_data.CellSet;
const Extent = grid_data.Extent;
const Ground = terrain.Ground;
const Ladder = terrain.Ladder;
const Ramp = terrain.Ramp;
const WaterKind = grid_data.WaterKind;
const Window = grid_data.Window;
const gpa = std.heap.page_allocator;

const tile_cells = grid_data.chunk_cells;
const across = grid_data.side / tile_cells;

fn lost() noreturn {
    @panic("Out of memory for terrain edits");
}

pub fn tileOf(i: usize, j: usize) usize {
    return j / tile_cells * across + i / tile_cells;
}

pub fn tileAt(x: f32, z: f32) usize {
    return tileOf(grid_data.lattice.clampedCoord(x), grid_data.lattice.clampedCoord(z));
}

pub const TileSet = std.StaticBitSet(across * across);

fn tileWindow(tile: usize) Window {
    const left = tile % across * tile_cells;
    const top = tile / across * tile_cells;
    return .{ .i0 = left, .i1 = left + tile_cells - 1, .j0 = top, .j1 = top + tile_cells - 1 };
}

const entire = Extent{ .columns = grid_data.side, .rows = grid_data.side };

const Covering = struct {
    stride: usize,
    i0: usize,
    i1: usize,
    j1: usize,
    i: usize,
    j: usize,

    fn init(extent: Extent, w: Window) Covering {
        const within = w.clip(extent.window());
        if (within.isEmpty()) return .{ .stride = extent.columns / tile_cells, .i0 = 0, .i1 = 0, .j1 = 0, .i = 0, .j = 0 };
        const left = (within.i0 - extent.i0) / tile_cells;
        const top = (within.j0 - extent.j0) / tile_cells;
        return .{ .stride = extent.columns / tile_cells, .i0 = left, .i1 = (within.i1 - extent.i0) / tile_cells + 1, .j1 = (within.j1 - extent.j0) / tile_cells + 1, .i = left, .j = top };
    }

    fn next(it: *Covering) ?usize {
        if (it.j >= it.j1) return null;
        const n = it.j * it.stride + it.i;
        it.i += 1;
        if (it.i == it.i1) {
            it.i = it.i0;
            it.j += 1;
        }
        return n;
    }
};

pub const Dirty = struct {
    tiles: TileSet = .initEmpty(),
    windows: []Window = &.{},

    pub fn deinit(d: *Dirty) void {
        gpa.free(d.windows);
        d.* = .{};
    }

    pub fn clear(d: *Dirty) void {
        d.tiles = .initEmpty();
    }

    pub fn isEmpty(d: *const Dirty) bool {
        return d.tiles.findFirstSet() == null;
    }

    pub fn include(d: *Dirty, i: usize, j: usize) void {
        d.at(tileOf(i, j)).include(i, j);
    }

    pub fn add(d: *Dirty, w: Window) void {
        if (w.isEmpty()) return;
        var it = Covering.init(entire, w);
        while (it.next()) |tile| {
            d.at(tile).merge(w.clip(tileWindow(tile)));
        }
    }

    fn at(d: *Dirty, tile: usize) *Window {
        if (d.windows.len == 0) d.windows = gpa.alloc(Window, across * across) catch lost();
        if (!d.tiles.isSet(tile)) {
            d.tiles.set(tile);
            d.windows[tile] = .empty;
        }
        return &d.windows[tile];
    }

    pub fn iterator(d: *const Dirty) Iterator {
        return .{ .windows = d.windows, .tiles = d.tiles.iterator(.{}) };
    }

    pub const Iterator = struct {
        windows: []const Window,
        tiles: TileSet.Iterator(.{}),

        pub fn next(it: *Iterator) ?Window {
            return it.windows[it.tiles.next() orelse return null];
        }
    };

    fn within(d: *const Dirty, i: usize, j: usize) bool {
        const tile = tileOf(i, j);
        return d.tiles.isSet(tile) and d.windows[tile].containsCell(grid_data.index(i, j));
    }

    fn meets(d: *const Dirty, w: Window) bool {
        if (w.isEmpty() or d.windows.len == 0) return false;
        var it = Covering.init(entire, w);
        while (it.next()) |tile| {
            if (d.tiles.isSet(tile) and !d.windows[tile].clip(w).isEmpty()) return true;
        }
        return false;
    }
};

pub const Landforms = struct {
    placements: []const Placement,
    listed: ?[]const u32 = null,
    at: usize = 0,

    pub fn next(it: *Landforms) ?*const Placement {
        const end = if (it.listed) |l| l.len else it.placements.len;
        while (it.at < end) {
            const p = &it.placements[if (it.listed) |l| l[it.at] else it.at];
            it.at += 1;
            if (p.kind.affectsTerrain()) return p;
        }
        return null;
    }
};

const Tile = struct {
    stamp: u64 = 0,
    water: Window = .empty,
    shape: Window = .empty,
    falls: Window = .empty,
    flat: bool = true,
    stranded: bool = false,
    lowest: f32 = 0,
    highest: f32 = 0,
};

const Shaped = struct {
    id: u32,
    form: union(enum) { ramp: Ramp, cliff: grid_data.Point },

    fn rampWindow(s: Shaped) ?Window {
        return switch (s.form) {
            .ramp => |r| .around(r.box.x, r.box.z, r.box.extentX(), r.box.extentZ()),
            .cliff => null,
        };
    }
};

pub const Moment = struct { lineage: u64 = 0, clock: u64 = 0 };

pub const Tiles = struct {
    // The full build these tiles descend from. Copies of one lineage differ only in stamped tiles.
    lineage: u64 = 0,
    clock: u64 = 0,
    copied: u64 = 0,
    extent: Extent = .{},
    items: []Tile = &.{},
    shaped: std.ArrayListUnmanaged(Shaped) = .{},
    next_shapes: std.ArrayListUnmanaged(Shaped) = .{},
    old_ladders: std.ArrayListUnmanaged(Ladder) = .{},
    junctions: Dirty = .{},

    pub fn deinit(t: *Tiles) void {
        gpa.free(t.items);
        t.shaped.deinit(gpa);
        t.next_shapes.deinit(gpa);
        t.old_ladders.deinit(gpa);
        t.junctions.deinit();
        t.* = .{};
    }

    fn reshape(t: *Tiles, extent: Extent) void {
        const n = extent.len() / (tile_cells * tile_cells);
        if (t.items.len != n) {
            gpa.free(t.items);
            t.items = &.{};
            t.items = gpa.alloc(Tile, n) catch lost();
        }
        t.extent = extent;
    }

    fn columns(t: *const Tiles) usize {
        return t.extent.columns / tile_cells;
    }

    fn windowOf(t: *const Tiles, n: usize) Window {
        const left = t.extent.i0 + n % t.columns() * tile_cells;
        const top = t.extent.j0 + n / t.columns() * tile_cells;
        return .{ .i0 = left, .i1 = left + tile_cells - 1, .j0 = top, .j1 = top + tile_cells - 1 };
    }

    fn covering(t: *const Tiles, w: Window) Covering {
        return Covering.init(t.extent, w);
    }

    pub fn stamp(t: *Tiles, w: Window) void {
        if (t.lineage == 0) return;
        var it = t.covering(w);
        while (it.next()) |n| t.items[n].stamp = t.clock;
    }

    pub fn moment(t: *const Tiles) Moment {
        return .{ .lineage = t.lineage, .clock = t.clock };
    }

    pub fn continues(t: *const Tiles, from: Moment) bool {
        return t.lineage != 0 and t.lineage == from.lineage;
    }

    pub fn tick(t: *Tiles) void {
        t.clock += 1;
    }

    pub fn copyFrom(t: *Tiles, other: *const Tiles) void {
        t.lineage = other.lineage;
        t.clock = other.clock;
        t.copied = other.clock;
        t.shaped.clearRetainingCapacity();
        if (other.lineage == 0) return;
        t.reshape(other.extent);
        @memcpy(t.items, other.items);
    }

    pub const Changed = struct {
        tiles: *const Tiles,
        since: u64,
        n: usize = 0,

        pub fn next(it: *Changed) ?Window {
            while (it.n < it.tiles.items.len) {
                const n = it.n;
                it.n += 1;
                if (it.tiles.items[n].stamp > it.since) return it.tiles.windowOf(n);
            }
            return null;
        }
    };

    pub fn changedSince(t: *const Tiles, clock: u64) Changed {
        return .{ .tiles = t, .since = clock };
    }

    pub fn changedAround(t: *const Tiles, clock: u64) TileSet {
        var near = TileSet.initEmpty();
        var changed = t.changedSince(clock);
        while (changed.next()) |window| {
            const w = window.grow(1);
            var it = Covering.init(entire, w);
            while (it.next()) |tile| near.set(tile);
        }
        return near;
    }
};

pub const Stranded = struct {
    g: *const Ground,
    n: usize = 0,

    pub fn next(it: *Stranded) ?Window {
        const t = &it.g.tiles;
        if (t.lineage == 0) {
            if (it.n != 0) return null;
            it.n = 1;
            return it.g.water_window;
        }
        while (it.n < t.items.len) {
            const n = it.n;
            it.n += 1;
            if (t.items[n].stranded) return t.windowOf(n);
        }
        return null;
    }
};

pub fn strandedWindows(g: *const Ground) Stranded {
    return .{ .g = g };
}

pub fn track(g: *Ground, w: *const world.World) void {
    const t = &g.tiles;
    t.reshape(g.extent());
    t.lineage = g.serial;
    t.clock = 1;
    t.copied = 0;
    t.shaped.clearRetainingCapacity();
    var landforms = Landforms{ .placements = w.placements.items };
    while (landforms.next()) |p| if (shapedBy(w, p)) |s| t.shaped.append(gpa, s) catch lost();
    for (0..t.items.len) |n| {
        measure(g, w, n);
        t.items[n].stamp = t.clock;
    }
    for (t.shaped.items) |s| includeRamp(g, s, null);
}

fn shapedBy(w: *const world.World, p: *const Placement) ?Shaped {
    if (p.kind == .ramp) return .{ .id = p.id, .form = .{ .ramp = Ramp.of(&w.terrain, p.*) orelse return null } };
    if (p.kind.cliff()) return .{ .id = p.id, .form = .{ .cliff = .{ p.x, p.z } } };
    return null;
}

fn measure(g: *Ground, w: *const world.World, n: usize) void {
    const t = &g.tiles;
    const window = t.windowOf(n);
    const floor = g.floorWindow();
    const counted = floor.grow(1);
    var tile = Tile{ .stamp = t.items[n].stamp };
    var waters: [tile_cells]i8 = undefined;
    for (window.j0..window.j1 + 1) |j| {
        w.terrain.water.read(j, window.i0, &waters);
        const row_counted = j >= counted.j0 and j <= counted.j1;
        for (g.cells.span(j, window.i0, window.i1), waters, window.i0..) |*k, water, i| {
            if (water != grid_data.dry) {
                tile.water.include(i, j);
                if (!k.wet and !WaterKind.isShallow(water)) tile.stranded = true;
            }
            if (k.y != 0 or k.sloped()) tile.shape.include(i, j);
            if (row_counted and i >= counted.i0 and i <= counted.i1) terrain.measureCell(&tile, k);
            if (k.flooded()) _ = terrain_ponds.holds(g, floor, grid_data.index(i, j), &tile.falls);
        }
    }
    t.items[n] = tile;
}

fn includeRamp(g: *Ground, s: Shaped, only: ?*const TileSet) void {
    const window = s.rampWindow() orelse return;
    var it = g.tiles.covering(window);
    while (it.next()) |n| {
        if (only) |tiles| if (!tiles.isSet(n)) continue;
        var cells = window.clip(g.tiles.windowOf(n)).cells();
        while (cells.next()) |c| {
            if (!s.form.ramp.covers(c)) continue;
            const i, const j = grid_data.coords(c);
            g.tiles.items[n].shape.include(i, j);
        }
    }
}

fn authoredPond(w: *const world.World, c: usize) ?i8 {
    return switch (WaterKind.decode(w.terrain.water.at(c))) {
        .pond => |pond| pond.level,
        .dry, .shallow => null,
    };
}

// Matches a full build exactly. Returns false when only a full build will do.
pub fn refresh(g: *Ground, w: *const world.World, listed: ?[]const u32, changed: *Dirty) bool {
    const t = &g.tiles;
    if (t.lineage == 0 or g.hx != w.halfX() or g.hz != w.halfZ()) return false;
    const landforms = Landforms{ .placements = w.placements.items, .listed = listed };
    if (!std.meta.eql(terrain.extentOf(w, landforms), g.extent())) return false;
    const stored = g.extent().window();
    const junctions = &t.junctions;
    junctions.clear();
    reshape(g, w, landforms, changed, junctions);
    author(g, w, changed);
    if (!pondsHold(g, w, changed)) resettle(g, w, changed);
    t.tick();

    var remeasured = TileSet.initEmpty();
    var edited = changed.iterator();
    while (edited.next()) |window| {
        var near = t.covering(window.grow(1));
        while (near.next()) |n| remeasured.set(n);
        junctions.add(terrain_corners.junctionsTouching(window));
    }
    var measured = remeasured.iterator(.{});
    while (measured.next()) |n| {
        measure(g, w, n);
        t.items[n].stamp = t.clock;
    }
    for (t.shaped.items) |s| includeRamp(g, s, &remeasured);
    fold(g);

    t.old_ladders.clearRetainingCapacity();
    t.old_ladders.appendSlice(gpa, g.ladders.constSlice()) catch lost();
    siteLadders(g, landforms, t.old_ladders.items, junctions);
    bendCorners(g, junctions);
    settleLadders(g, t.old_ladders.items, junctions);

    edited = changed.iterator();
    while (edited.next()) |window| relief.refresh(&g.relief_heights, &w.terrain.relief, g.floor(), g.water_window, window.clip(stored), @as(*const Ground, g), Ground.wetCell);
    g.renew();
    g.shape_serial = g.serial;
    return true;
}

// Landforms are compared rather than reported, so an edit cannot forget where one used to stand.
fn reshape(g: *Ground, w: *const world.World, landforms: Landforms, changed: *Dirty, junctions: *Dirty) void {
    const t = &g.tiles;
    const now = &t.next_shapes;
    now.clearRetainingCapacity();
    var it = landforms;
    while (it.next()) |p| if (shapedBy(w, p)) |s| now.append(gpa, s) catch lost();
    const stored = g.extent().window();
    const mark = struct {
        fn mark(s: Shaped, within: Window, cells: *Dirty, corners: *Dirty) void {
            switch (s.form) {
                .ramp => cells.add(s.rampWindow().?.clip(within)),
                .cliff => |at| corners.add(terrain_corners.cliffJunctions(at)),
            }
        }
    }.mark;
    var before: usize = 0;
    const old = t.shaped.items;
    for (now.items) |s| {
        while (before < old.len and old[before].id < s.id) : (before += 1) mark(old[before], stored, changed, junctions);
        if (before < old.len and old[before].id == s.id) {
            before += 1;
            if (std.meta.eql(old[before - 1], s)) continue;
            mark(old[before - 1], stored, changed, junctions);
        }
        mark(s, stored, changed, junctions);
    }
    for (old[before..]) |s| mark(s, stored, changed, junctions);
    std.mem.swap(std.ArrayListUnmanaged(Shaped), &t.shaped, now);
}

fn author(g: *Ground, w: *const world.World, changed: *const Dirty) void {
    const grid = &w.terrain;
    const stored = g.extent().window();
    var repainted = false;
    var edited = changed.iterator();
    while (edited.next()) |all| {
        const window = all.clip(stored);
        if (window.isEmpty()) continue;
        for (window.j0..window.j1 + 1) |j| {
            for (g.cells.span(j, window.i0, window.i1), window.i0..) |*k, i| {
                const c = grid_data.index(i, j);
                const next = terrain.authoredCell(grid.levels.at(c), WaterKind.decode(grid.water.at(c)), grid.cover.at(c), grid.border.at(c));
                if (k.cover != next.cover or k.border != next.border) {
                    if (!repainted) g.cover_version += 1;
                    repainted = true;
                    g.repaintRow(j, next.cover, next.border);
                }
                k.* = next;
            }
        }
    }
    for (g.tiles.shaped.items) |s| {
        const reach = (s.rampWindow() orelse continue).clip(stored);
        if (!changed.meets(reach)) continue;
        var cells = reach.cells();
        while (cells.next()) |c| {
            const i, const j = grid_data.coords(c);
            if (changed.within(i, j) and s.form.ramp.covers(c)) s.form.ramp.shapeCell(g.cells.ptr(c), c);
        }
    }
}

// Every pond that kept its hold keeps it still, unless a cell beside the edit now leaks.
fn pondsHold(g: *Ground, w: *const world.World, changed: *const Dirty) bool {
    const floor = g.floorWindow();
    const stored = g.extent().window();
    var falls = Window.empty;
    var edited = changed.iterator();
    while (edited.next()) |window| {
        var cells = window.grow(1).clip(stored).cells();
        while (cells.next()) |c| {
            const level = authoredPond(w, c) orelse continue;
            const k = g.cells.ref(c);
            if (!k.wet) {
                if (grid_data.waterRise(level) > k.low()) return false;
                continue;
            }
            if (!terrain_ponds.holds(g, floor, c, &falls)) return false;
        }
    }
    return true;
}

fn resettle(g: *Ground, w: *const world.World, changed: *Dirty) void {
    const stored = g.extent().window();
    var ponds = terrain_ponds.Seeds{};
    defer ponds.deinit();
    ponds.cells.reset(g.extent());
    const Member = struct { c: grid_data.CellId, wet: bool };
    var members = std.ArrayListUnmanaged(Member){};
    defer members.deinit(gpa);
    const take = struct {
        fn take(from: *const Ground, map: *const world.World, seeds: *terrain_ponds.Seeds, list: *std.ArrayListUnmanaged(Member), c: usize) void {
            if (seeds.cells.isSet(c)) return;
            seeds.add(c, authoredPond(map, c) orelse return);
            list.append(gpa, .{ .c = @intCast(c), .wet = from.cells.ref(c).wet }) catch lost();
        }
    }.take;
    var edited = changed.iterator();
    while (edited.next()) |window| {
        var cells = window.grow(1).clip(stored).cells();
        while (cells.next()) |c| take(g, w, &ponds, &members, c);
    }
    var head: usize = 0;
    while (head < members.items.len) : (head += 1) {
        for (grid_data.grid_steps) |d| {
            const m = grid_data.neighbor(members.items[head].c, d[0], d[1]) orelse continue;
            if (stored.containsCell(m)) take(g, w, &ponds, &members, m);
        }
    }
    for (members.items) |m| {
        const k = g.cells.ptr(m.c);
        k.water = grid_data.waterRise(authoredPond(w, m.c).?);
        k.wet = k.water > k.low();
    }
    terrain_ponds.settle(g, &ponds);
    for (members.items) |m| if (g.cells.ref(m.c).wet != m.wet) {
        const i, const j = grid_data.coords(m.c);
        changed.include(i, j);
    };
}

fn fold(g: *Ground) void {
    var all = Tile{};
    for (g.tiles.items) |*tile| {
        inline for (.{ "water", "shape", "falls" }) |name| {
            if (!@field(tile, name).isEmpty()) @field(all, name).merge(@field(tile, name));
        }
        all.flat = all.flat and tile.flat;
        all.stranded = all.stranded or tile.stranded;
        all.lowest = @min(all.lowest, tile.lowest);
        all.highest = @max(all.highest, tile.highest);
    }
    g.water_window = if (all.water.isEmpty()) null else all.water;
    g.shape_window = if (all.shape.isEmpty()) null else all.shape;
    g.falls = all.falls;
    g.flat = all.flat;
    g.stranded_water = all.stranded;
    g.lowest = all.lowest;
    g.highest = all.highest;
}

fn sameSite(a: *const Ladder, b: *const Ladder) bool {
    return a.foot == b.foot and a.top == b.top and a.low == b.low and a.high == b.high and a.raised == b.raised;
}

fn siteLadders(g: *Ground, landforms: Landforms, old: []const Ladder, junctions: *Dirty) void {
    for (old) |*ladder| if (ladder.terrain_usable) for (ladder.cells()) |c| g.ladder_cells.setValue(c, false);
    g.ladders = .{};
    var it = landforms;
    while (it.next()) |p| {
        if (p.kind != .ladder) continue;
        g.ladders.append(Ladder.of(p.*, g) orelse continue) catch break;
    }
    var before: usize = 0;
    var moved = false;
    for (g.ladders.constSlice()) |*ladder| {
        while (before < old.len and old[before].id < ladder.id) : (before += 1) markLadder(&old[before], junctions, &moved);
        if (before < old.len and old[before].id == ladder.id) {
            before += 1;
            const same = &old[before - 1];
            if (!std.meta.eql(same.look, ladder.look)) moved = true;
            if (sameSite(same, ladder)) continue;
            markLadder(same, junctions, &moved);
        }
        markLadder(ladder, junctions, &moved);
    }
    for (old[before..]) |*ladder| markLadder(ladder, junctions, &moved);
    if (moved) g.ladder_version +%= 1;
}

fn markLadder(ladder: *const Ladder, junctions: *Dirty, moved: *bool) void {
    moved.* = true;
    for (ladder.cells()) |c| junctions.add(terrain_corners.junctionsOf(c));
}

fn bendCorners(g: *Ground, junctions: *const Dirty) void {
    var near = std.ArrayListUnmanaged(terrain_corners.Fixed){};
    defer near.deinit(gpa);
    var it = junctions.iterator();
    while (it.next()) |window| {
        near.clearRetainingCapacity();
        for (g.ladders.constSlice()) |*ladder| for (ladder.cells()) |c| {
            const held = terrain_corners.junctionsOf(c);
            if (!held.clip(window).isEmpty()) near.append(gpa, .{ .ladder = held }) catch lost();
        };
        for (g.tiles.shaped.items) |s| switch (s.form) {
            .ramp => {},
            .cliff => |at| if (!terrain_corners.cliffJunctions(at).clip(window).isEmpty()) near.append(gpa, .{ .cliff = at }) catch lost(),
        };
        terrain_corners.rebuildJunctions(g, window, near.items);
        g.tiles.stamp(window.grow(1));
    }
}

fn settleLadders(g: *Ground, old: []const Ladder, junctions: *const Dirty) void {
    var before: usize = 0;
    for (g.ladders.slice()) |*ladder| {
        while (before < old.len and old[before].id < ladder.id) before += 1;
        const kept = before < old.len and old[before].id == ladder.id and sameSite(&old[before], ladder) and
            for (ladder.cells()) |c| {
                const i, const j = grid_data.coords(c);
                if (junctions.meets((Window{ .i0 = i, .i1 = i, .j0 = j, .j1 = j }).grow(landing_reach))) break false;
            } else true;
        if (kept) {
            ladder.usable = old[before].usable;
            ladder.terrain_usable = old[before].terrain_usable;
        } else g.settleLadder(ladder);
        if (ladder.terrain_usable) for (ladder.cells()) |c| g.ladder_cells.set(c);
    }
}

const landing_reach = 2 + @as(usize, @intFromFloat(@ceil(terrain.actor_radius / grid_data.cell)));

pub fn copyChanged(g: *Ground, source: *const Ground) bool {
    if (!sameLineage(g, source)) return false;
    var changed = source.tiles.changedSince(g.tiles.copied);
    while (changed.next()) |window| {
        for (window.j0..window.j1 + 1) |j| {
            @memcpy(g.cells.span(j, window.i0, window.i1), source.cells.span(j, window.i0, window.i1));
            @memcpy(g.corners.span(j, window.i0, window.i1), source.corners.span(j, window.i0, window.i1));
        }
        g.relief_heights.copyWindow(&source.relief_heights, window);
    }
    for (g.ladders.constSlice()) |*ladder| for (ladder.cells()) |c| g.ladder_cells.setValue(c, false);
    for (source.ladders.constSlice()) |*ladder| if (ladder.terrain_usable) for (ladder.cells()) |c| g.ladder_cells.set(c);
    catchUp(g, source);
    return true;
}

pub fn copyChangedRelief(g: *Ground, source: *const Ground) bool {
    if (!sameLineage(g, source)) return false;
    var changed = source.tiles.changedSince(g.tiles.copied);
    while (changed.next()) |window| g.relief_heights.copyWindow(&source.relief_heights, window);
    catchUp(g, source);
    return true;
}

fn sameLineage(g: *const Ground, source: *const Ground) bool {
    return source.tiles.lineage != 0 and g.tiles.lineage == source.tiles.lineage;
}

fn catchUp(g: *Ground, source: *const Ground) void {
    for (g.tiles.items, source.tiles.items) |*tile, *from| if (from.stamp > g.tiles.copied) {
        tile.* = from.*;
    };
    g.tiles.clock = source.tiles.clock;
    g.tiles.copied = source.tiles.clock;
}
