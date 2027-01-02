const terrain_features = @import("terrain_features.zig");
const terrain_movement = @import("terrain_movement.zig");
const terrain_ponds = @import("terrain_ponds.zig");
const terrain_corners = @import("terrain_corners.zig");
const std = @import("std");
const placement = @import("placement.zig");
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");
const masonry = @import("masonry.zig");
const terrain_paths = @import("terrain_paths.zig");
const terrain_contact = @import("terrain_contact.zig");
const terrain_refresh = @import("terrain_refresh.zig");
pub const relief = @import("relief.zig");

const Vector3 = @import("raylib").Vector3;
pub const Paths = terrain_paths.Paths;
pub const Dirty = terrain_refresh.Dirty;
pub const Landforms = terrain_refresh.Landforms;
pub const tileAt = terrain_refresh.tileAt;
pub const tileOf = terrain_refresh.tileOf;
pub const Rect = terrain_contact.Rect;
pub const pushFrom = terrain_contact.pushFrom;
pub const pushOut = terrain_contact.pushOut;
pub const polygonContact = terrain_contact.polygonContact;

const grid_data = @import("terrain_grid.zig");
pub const side = grid_data.side;
pub const CoverRows = grid_data.CoverRows;
pub const legacy_side = grid_data.legacy_side;
pub const wide_side = grid_data.wide_side;
pub const padFor = grid_data.padFor;
pub const count = grid_data.count;
pub const CellId = grid_data.CellId;
pub const CellSet = grid_data.CellSet;
pub const cell = grid_data.cell;
pub const half = grid_data.half;
pub const halfCellSteps = grid_data.halfCellSteps;
pub const lattice = grid_data.lattice;
pub const cellsAcrossFloor = grid_data.cellsAcrossFloor;
pub const CenteredGrid = grid_data.CenteredGrid;
pub const step = grid_data.step;
pub const climb = grid_data.climb;
pub const stride_reach = grid_data.stride_reach;
pub const eye_lift = grid_data.eye_lift;
pub const march_step = grid_data.march_step;
pub const min_level = grid_data.min_level;
pub const max_level = grid_data.max_level;
pub const level_count = grid_data.level_count;
pub const dry = grid_data.dry;
pub const levelIndex = grid_data.levelIndex;
pub const levelOfIndex = grid_data.levelOfIndex;
pub const WaterKind = grid_data.WaterKind;
pub const water_drop = grid_data.water_drop;
pub const shallow_depth = grid_data.shallow_depth;
pub const max_ramps = grid_data.max_ramps;
pub const LadderId = grid_data.LadderId;
pub const max_ladders = grid_data.max_ladders;
pub const climb_speed = grid_data.climb_speed;
pub const gravity = grid_data.gravity;
pub const Cover = grid_data.Cover;
pub const Border = grid_data.Border;
pub const Relief = grid_data.Relief;
pub const Grid = grid_data.Grid;
pub const levelRise = grid_data.levelRise;
pub const waterRise = grid_data.waterRise;
pub const index = grid_data.index;
pub const coords = grid_data.coords;
pub const cellEdge = grid_data.cellEdge;
pub const cellSpan = grid_data.cellSpan;
pub const coord = grid_data.coord;
pub const cellAt = grid_data.cellAt;
pub const floorCoord = grid_data.floorCoord;
pub const floorCell = grid_data.floorCell;
pub const center = grid_data.center;
pub const cornerOf = grid_data.cornerOf;
pub const turnOf = grid_data.turnOf;
pub const Axis = grid_data.Axis;
pub const Window = grid_data.Window;
pub const Extent = grid_data.Extent;
pub const Cells = grid_data.Cells;
pub const neighbor = grid_data.neighbor;
pub const grid_steps = grid_data.grid_steps;
pub const turns = grid_data.turns;
pub const Point = grid_data.Point;

pub const actor_radius: f32 = 0.36;
pub const touch_eps: f32 = 0.00001;
// Body clearance allows touching a wall.
pub const body_clearance = actor_radius - touch_eps;

pub fn walkableOf(floor: grid_data.Floor) grid_data.Floor {
    return floor.inset(actor_radius);
}

pub const rise_tile = grid_data.rise_tile;

pub const RiseBounds = struct {
    i0: usize = 0,
    j0: usize = 0,
    columns: usize = 0,
    rows: usize = 0,
    items: []f32 = &.{},

    fn reshape(b: *RiseBounds, extent: Extent) void {
        const tiles = extent.len() / (rise_tile * rise_tile);
        if (b.items.len != tiles) {
            storage.free(b.items);
            b.items = &.{};
            b.items = storage.alloc(f32, tiles) catch @panic("Out of memory for terrain bounds");
        }
        b.* = .{ .i0 = extent.i0 / rise_tile, .j0 = extent.j0 / rise_tile, .columns = extent.columns / rise_tile, .rows = extent.rows / rise_tile, .items = b.items };
    }

    pub fn at(b: *const RiseBounds, ti: usize, tj: usize) f32 {
        const i = ti -% b.i0;
        const j = tj -% b.j0;
        return if (i < b.columns and j < b.rows) b.items[j * b.columns + i] else 0;
    }
};
const storage = std.heap.page_allocator;
const TileRise = struct { inner: f32 = -std.math.inf(f32), west: f32 = -std.math.inf(f32), east: f32 = -std.math.inf(f32), north: f32 = -std.math.inf(f32), south: f32 = -std.math.inf(f32) };
pub const Ramp = terrain_features.Ramp;
pub const cliffCells = terrain_features.cliffCells;
pub const facingUp = terrain_features.facingUp;
pub const rampYaw = terrain_features.rampYaw;

pub const Cell = struct {
    y: f32 = 0,
    gx: f32 = 0,
    gz: f32 = 0,
    water: f32 = -std.math.inf(f32),
    wet: bool = false,
    shallow: bool = false,
    water_kind: WaterKind = .clear,
    cover: Cover = .base,
    border: Border = .inherit,

    pub fn at(k: Cell, c: usize, x: f32, z: f32) f32 {
        if (!k.sloped()) return k.y;
        const m = center(c);
        return k.y + k.gx * (x - m[0]) + k.gz * (z - m[1]);
    }

    pub fn sloped(k: Cell) bool {
        return k.gx != 0 or k.gz != 0;
    }

    pub fn flooded(k: Cell) bool {
        return k.wet and !k.shallow;
    }

    // Lower water catches whatever spills over a level rim, which holds deep water at that edge.
    pub fn catches(lower: Cell, upper: Cell) bool {
        return lower.wet and lower.water <= upper.y and !lower.sloped() and !upper.sloped();
    }

    pub fn pours(upper: Cell, lower: Cell) bool {
        return upper.flooded() and lower.catches(upper);
    }

    pub fn low(k: Cell) f32 {
        return k.y - k.slopeRise(cell / 2);
    }

    fn slopeRise(k: Cell, reach: f32) f32 {
        return (@abs(k.gx) + @abs(k.gz)) * reach;
    }

    pub fn upperBound(k: Cell) f32 {
        return k.y + k.slopeRise(cell / 2);
    }

    fn edge(k: Cell, along_x: bool, offset: f32) [2]f32 {
        const across = if (along_x) k.gx else k.gz;
        const along = if (along_x) k.gz else k.gx;
        const mid = k.y + across * offset;
        const span = along * (cell / 2);
        return .{ mid - span, mid + span };
    }

    pub fn submergedEdge(a: Cell, b: Cell, d: [2]isize, surface_a: f32, surface_b: f32) bool {
        const along_x = d[0] != 0;
        const offset = @as(f32, @floatFromInt(if (along_x) d[0] else d[1])) * (cell / 2);
        const first = a.edge(along_x, offset);
        const second = b.edge(along_x, -offset);
        if ((first[0] < surface_a and second[0] < surface_b) or (first[1] < surface_a and second[1] < surface_b)) return true;
        if (@min(first[0], first[1]) >= surface_a or @min(second[0], second[1]) >= surface_b) return false;
        const a_crossing = (surface_a - first[0]) / (first[1] - first[0]);
        const b_crossing = (surface_b - second[0]) / (second[1] - second[0]);
        return if (first[0] < surface_a) a_crossing > b_crossing else b_crossing > a_crossing;
    }
};

pub fn onFloor(c: usize, hx: f32, hz: f32) bool {
    const m = center(c);
    return @abs(m[0]) < hx and @abs(m[1]) < hz;
}

pub const Spread = terrain_ponds.Spread;

pub const Ladder = terrain_features.Ladder;
pub const advanceProgress = terrain_features.advanceProgress;

pub const max_rim_points = terrain_corners.max_rim_points;
pub const z_profile_start = terrain_corners.z_profile_start;
pub const profiles = terrain_corners.profiles;
pub const corner_bits = terrain_corners.corner_bits;
pub const corner_mask = terrain_corners.corner_mask;

pub fn underSurface(pos: Vector3, surface: f32) bool {
    return pos.y < surface - 0.01;
}

var builds = std.atomic.Value(u64).init(0);

pub fn authoredCell(level: i8, water: WaterKind.Stored, cover: Cover, border: Border) Cell {
    const y = levelRise(level);
    const shallow = water == .shallow;
    const bed = terrain_features.bedHeight(y, shallow);
    const surface, const kind = switch (water) {
        .dry => .{ -std.math.inf(f32), WaterKind.clear },
        .pond => |pond| .{ waterRise(pond.level), pond.kind },
        .shallow => |kind| .{ y, kind },
    };
    return .{ .y = bed, .water = surface, .wet = surface > bed, .shallow = shallow, .water_kind = kind, .cover = cover, .border = border };
}

pub fn extentOf(w: *const world.World, landforms: Landforms) Extent {
    const terrain_floor = w.floor();
    var all = w.terrain.extent().including(.floor(terrain_floor.hx, terrain_floor.hz));
    var it = landforms;
    while (it.next()) |p| {
        if (p.kind != .ramp) continue;
        const r = Ramp.of(&w.terrain, p.*) orelse continue;
        var covered = r.cells();
        while (covered.next()) |c| {
            const i, const j = coords(c);
            all = all.including(.{ .i0 = i, .i1 = i, .j0 = j, .j1 = j });
        }
    }
    return all;
}

pub fn measureCell(into: anytype, k: *const Cell) void {
    if (k.y != 0 or k.sloped() or k.wet) into.flat = false;
    into.lowest = @min(into.lowest, k.low());
    into.highest = @max(into.highest, k.upperBound());
}

pub const Ground = struct {
    cells: grid_data.Cells(Cell, .{}) = .{},
    corners: grid_data.Cells(u32, 0) = .{},
    route_blocked: CellSet = .empty,
    route_adjusted: CellSet = .empty,
    ladders: std.BoundedArray(Ladder, max_ladders) = .{},
    ladder_cells: CellSet = .empty,
    water_window: ?Window = null,
    shape_window: ?Window = null,
    flat: bool = true,
    stranded_water: bool = false,
    falls: Window = .empty,
    lowest: f32 = 0,
    highest: f32 = 0,
    hx: f32 = 0,
    hz: f32 = 0,
    serial: u64 = 0,
    shape_serial: u64 = 0,
    ladder_version: u64 = 0,
    cover_version: u64 = 0,
    cover_rows: [side]u64 = @splat(0),
    painted_cover_rows: CoverRows = .initEmpty(),
    rise_bounds: RiseBounds = .{},
    relief_heights: relief.Heights = .{},
    tiles: terrain_refresh.Tiles = .{},

    pub fn create() !*Ground {
        const g = try std.heap.page_allocator.create(Ground);
        g.* = .{};
        return g;
    }

    pub fn deinit(g: *Ground) void {
        g.cells.deinit();
        g.corners.deinit();
        g.route_blocked.deinit();
        g.route_adjusted.deinit();
        g.ladder_cells.deinit();
        storage.free(g.rise_bounds.items);
        g.relief_heights.deinit();
        g.tiles.deinit();
        g.* = undefined;
    }

    pub fn destroy(g: *Ground) void {
        g.deinit();
        storage.destroy(g);
    }

    pub fn extent(g: *const Ground) Extent {
        return g.cells.extent;
    }

    pub fn pouring(g: *const Ground) bool {
        return !g.falls.isEmpty();
    }

    pub fn setCover(g: *Ground, c: usize, cover: Cover, border: Border) void {
        const k = g.cells.ptr(c);
        if (k.cover == cover and k.border == border) return;
        k.cover = cover;
        k.border = border;
        g.cover_version += 1;
        const i, const j = coords(c);
        g.repaintRow(j, cover, border);
        g.tiles.tick();
        g.tiles.stamp(.{ .i0 = i, .i1 = i, .j0 = j, .j1 = j });
    }

    pub fn repaintRow(g: *Ground, j: usize, cover: Cover, border: Border) void {
        g.cover_rows[j] = g.cover_version;
        if (cover != Cover.base or border != .inherit) g.painted_cover_rows.set(j);
    }

    pub fn coverRowsSince(g: *const Ground, version: u64) ?struct { first: usize, end: usize } {
        if (version >= g.cover_version) return null;
        var first: usize = 0;
        while (g.cover_rows[first] <= version) first += 1;
        var end: usize = side;
        while (g.cover_rows[end - 1] <= version) end -= 1;
        return .{ .first = first, .end = end };
    }

    pub fn build(g: *Ground, w: *const world.World) void {
        g.buildSurface(w);
        g.prepareRoutes();
    }

    pub fn copySurface(g: *Ground, source: *const Ground) void {
        var copy = source.*;
        const caught_up = terrain_refresh.copyChanged(g, source);
        inline for (.{ "cells", "corners", "route_blocked", "route_adjusted", "ladder_cells", "relief_heights" }) |name| {
            const held = &@field(g, name);
            if (!caught_up) held.copyFrom(&@field(source, name));
            @field(copy, name) = held.*;
        }
        if (!caught_up) {
            g.rise_bounds.reshape(source.extent());
            @memcpy(g.rise_bounds.items, source.rise_bounds.items);
            g.tiles.copyFrom(&source.tiles);
        }
        copy.rise_bounds = g.rise_bounds;
        copy.tiles = g.tiles;
        g.* = copy;
        g.renew();
    }

    pub fn renew(g: *Ground) void {
        g.serial = builds.fetchAdd(1, .monotonic) + 1;
    }

    pub fn cellExcerpt(g: *const Ground, window: ?Window) !*Ground {
        const copy = try create();
        errdefer copy.destroy();
        copy.hx = g.hx;
        copy.hz = g.hz;
        const part = window orelse return copy;
        const held = Extent{ .i0 = part.i0, .j0 = part.j0, .columns = part.columns(), .rows = part.rows() };
        inline for (.{ "cells", "corners" }) |name| {
            const dest = &@field(copy, name);
            dest.items = try storage.alloc(std.meta.Elem(@TypeOf(dest.items)), held.len());
            dest.extent = held;
            for (part.j0..part.j1 + 1) |j| @field(g, name).read(j, part.i0, dest.row(j));
        }
        return copy;
    }

    pub fn excerpt(g: *const Ground, part: Window) !*Ground {
        const copy = try g.cellExcerpt(part);
        inline for (.{ "water_window", "shape_window", "flat", "lowest", "highest" }) |name| @field(copy, name) = @field(g, name);
        const node = relief.cells_per_node;
        copy.relief_heights.copyPart(&g.relief_heights, part.i0 / node, part.j0 / node, part.i1 / node + 2 - part.i0 / node, part.j1 / node + 2 - part.j0 / node);
        return copy;
    }

    pub fn buildSurface(g: *Ground, w: *const world.World) void {
        g.buildSurfaceWith(w, true);
    }

    pub fn recolorLadder(g: *Ground, p: *const placement.Placement) void {
        for (g.ladders.slice()) |*ladder| {
            if (ladder.id != p.id) continue;
            ladder.look = p.tailoring.of(ladder.part());
            g.ladder_version +%= 1;
            break;
        }
    }

    pub fn buildEditorSurface(g: *Ground, w: *const world.World) void {
        g.buildSurfaceWith(w, false);
    }

    pub const track = terrain_refresh.track;
    pub const refresh = terrain_refresh.refresh;
    pub const Moment = terrain_refresh.Moment;
    pub const TileSet = terrain_refresh.TileSet;
    pub const strandedWindows = terrain_refresh.strandedWindows;

    pub const ShapeRow = struct {
        first: usize = side,
        end: usize = 0,

        fn include(span: *ShapeRow, i: usize) void {
            span.first = @min(span.first, i);
            span.end = @max(span.end, i + 1);
        }
    };

    pub fn overviewCells(scratch: *Ground, w: *const world.World) *const grid_data.Cells(Cell, .{}) {
        var shaped: [side]ShapeRow = @splat(.{});
        scratch.resolveCells(w, &shaped);
        return &scratch.cells;
    }

    fn resolveCells(g: *Ground, w: *const world.World, shaped: *[side]ShapeRow) void {
        const grid = &w.terrain;
        g.ladder_version = 0;
        g.cover_version = 0;
        g.cover_rows = @splat(0);
        g.painted_cover_rows = .initEmpty();
        g.ladders = .{};
        g.hx = w.halfX();
        g.hz = w.halfZ();
        var water_window = Window.empty;
        var shape_window = water_window;
        var ponds = terrain_ponds.Seeds{};
        defer ponds.deinit();
        const all = extentOf(w, .{ .placements = w.placements.items });
        g.cells.reset(all);
        ponds.cells.reset(all);
        var level_line: [side]i8 = undefined;
        var water_line: [side]i8 = undefined;
        var cover_line: [side]Cover = undefined;
        var border_line: [side]Border = undefined;
        const levels = level_line[0..all.columns];
        const waters = water_line[0..all.columns];
        const covers = cover_line[0..all.columns];
        const borders = border_line[0..all.columns];
        for (all.j0..all.j0 + all.rows) |j| {
            const samples = g.cells.row(j);
            grid.levels.read(j, all.i0, levels);
            grid.water.read(j, all.i0, waters);
            grid.cover.read(j, all.i0, covers);
            grid.border.read(j, all.i0, borders);
            const painted = !std.mem.allEqual(Cover, covers, .base) or !std.mem.allEqual(Border, borders, .inherit);
            if (painted) g.painted_cover_rows.set(j);
            if (!painted and std.mem.allEqual(i8, levels, 0) and std.mem.allEqual(i8, waters, dry)) continue;
            for (samples, levels, waters, covers, borders, all.i0..) |*k, level, stored, cover, border, i| {
                const water = WaterKind.decode(stored);
                if (water == .pond) ponds.add(index(i, j), water.pond.level);
                k.* = authoredCell(level, water, cover, border);
                if (water != .dry) water_window.include(i, j);
                if (k.y != 0) shape_window.include(i, j);
                if (k.y != 0 or water != .dry) shaped[j].include(i);
            }
        }
        for (w.placements.items) |p| {
            if (p.kind != .ramp) continue;
            const r = Ramp.of(grid, p) orelse continue;
            var it = r.cells();
            while (it.next()) |c| {
                r.shapeCell(g.cells.ptr(c), c);
                const i, const j = coords(c);
                shape_window.include(i, j);
                shaped[j].include(i);
            }
        }
        g.water_window = if (water_window.isEmpty()) null else water_window;
        g.shape_window = if (shape_window.isEmpty()) null else shape_window;
        terrain_ponds.settle(g, &ponds);
    }

    fn buildSurfaceWith(g: *Ground, w: *const world.World, comptime sight_bounds: bool) void {
        var shaped: [side]ShapeRow = @splat(.{});
        g.resolveCells(w, &shaped);
        const grid = &w.terrain;
        relief.build(&g.relief_heights, &grid.relief, g.floor(), g.water_window, @as(*const Ground, g), wetCell);
        g.tiles.lineage = 0;
        g.renew();
        g.shape_serial = g.serial;
        g.flat = true;
        g.lowest = 0;
        g.highest = 0;
        // Shrinking preserves off-floor paint. Only the floor and its bank ring affect extremes.
        const on_floor = g.floorWindow();
        const counted = on_floor.grow(1).clip(g.extent().window());
        if (sight_bounds) {
            g.buildSurfaceBounds(counted);
        } else {
            for (counted.j0..counted.j1 + 1) |j| {
                const first = @max(counted.i0, shaped[j].first);
                const end = @min(counted.i1 + 1, shaped[j].end);
                if (first < end) for (g.cells.span(j, first, end - 1)) |*k| measureCell(g, k);
            }
            g.rise_bounds.reshape(g.extent());
            @memset(g.rise_bounds.items, std.math.inf(f32));
        }
        for (w.placements.items) |p| {
            if (p.kind != .ladder) continue;
            g.ladders.append(Ladder.of(p, g) orelse continue) catch break;
        }
        g.buildCorners(w.placements.items, &shaped);
        for ([_]*CellSet{ &g.route_blocked, &g.route_adjusted, &g.ladder_cells }) |set| set.reset(g.extent());
        for (g.ladders.slice()) |*ladder| {
            g.settleLadder(ladder);
            if (ladder.terrain_usable) for (ladder.cells()) |c| g.ladder_cells.set(c);
        }
    }

    pub fn settleLadder(g: *const Ground, ladder: *Ladder) void {
        ladder.usable = ladder.high - ladder.low > climb;
        for ([_]Vector3{ ladder.endpoint(.foot), ladder.endpoint(.top) }) |at| {
            if (!g.supportsLanding(at, climb)) ladder.usable = false;
        }
        ladder.terrain_usable = ladder.usable;
        ladder.usable = ladder.usable and ladder.down();
    }

    pub fn refreshRelief(g: *Ground, grid: *const Grid, changed: Window) void {
        relief.refresh(&g.relief_heights, &grid.relief, g.floor(), g.water_window, changed, @as(*const Ground, g), wetCell);
        g.tiles.tick();
        g.tiles.stamp(changed);
        g.renew();
    }

    pub fn copyRelief(g: *Ground, source: *const Ground) void {
        std.debug.assert(g.shape_serial == source.shape_serial);
        if (!terrain_refresh.copyChangedRelief(g, source)) g.relief_heights.copyFrom(&source.relief_heights);
        g.renew();
    }

    pub fn wetCell(g: *const Ground, c: usize) bool {
        return g.cells.at(c).wet;
    }

    // Drawn height only. Movement, sight and collision use the level ground beneath.
    pub fn reliefAt(g: *const Ground, x: f32, z: f32) f32 {
        return relief.at(&g.relief_heights, x, z);
    }

    fn buildSurfaceBounds(g: *Ground, counted: Window) void {
        g.rise_bounds.reshape(g.extent());
        const bounds = &g.rise_bounds;
        const tiles = storage.alloc(TileRise, bounds.items.len) catch @panic("Out of memory for terrain bounds");
        defer storage.free(tiles);
        @memset(tiles, .{});
        const all = g.extent();
        for (0..all.rows) |n| {
            const j = all.j0 + n;
            const cells = g.cells.row(j);
            const row_counted = j >= counted.j0 and j <= counted.j1;
            for (tiles[n / rise_tile * bounds.columns ..][0..bounds.columns], 0..) |*tile, ti| {
                const first = ti * rise_tile;
                var peak = -std.math.inf(f32);
                for (cells[first..][0..rise_tile], all.i0 + first..) |*k, i| {
                    peak = @max(peak, k.upperBound());
                    if (row_counted and i >= counted.i0 and i <= counted.i1) measureCell(g, k);
                }
                tile.inner = @max(tile.inner, peak);
                tile.west = @max(tile.west, cells[first].upperBound());
                tile.east = @max(tile.east, cells[first + rise_tile - 1].upperBound());
                if (n % rise_tile == 0) tile.north = peak;
                if (n % rise_tile == rise_tile - 1) tile.south = peak;
            }
        }
        g.buildRiseBounds(tiles);
    }

    pub fn floor(g: *const Ground) grid_data.Floor {
        return .{ .hx = g.hx, .hz = g.hz };
    }

    pub fn floorWindow(g: *const Ground) Window {
        return .floor(g.hx, g.hz);
    }

    pub fn geometryWindow(g: *const Ground) ?Window {
        var shape = g.shape_window orelse return g.water_window;
        if (g.water_window) |water| shape.merge(water);
        return shape;
    }

    // Include neighboring faceted corners and the floor level beyond the edge, as in mayRiseAbove.
    fn buildRiseBounds(g: *Ground, tiles: []const TileRise) void {
        const on_floor = g.floorWindow();
        const bounds = &g.rise_bounds;
        for (0..bounds.rows) |tj| for (0..bounds.columns) |ti| {
            const around = riseWindow(bounds.i0 + ti, bounds.j0 + tj);
            const past_edge = around.i0 < on_floor.i0 or around.i1 > on_floor.i1 or around.j0 < on_floor.j0 or around.j1 > on_floor.j1;
            const at = tj * bounds.columns + ti;
            var bound = tiles[at].inner;
            if (past_edge) bound = @max(bound, 0);
            if (ti > 0) bound = @max(bound, tiles[at - 1].east);
            if (ti + 1 < bounds.columns) bound = @max(bound, tiles[at + 1].west);
            if (tj > 0) bound = @max(bound, tiles[at - bounds.columns].south);
            if (tj + 1 < bounds.rows) bound = @max(bound, tiles[at + bounds.columns].north);
            for ([_]usize{ around.j0, around.j1 }) |j| for ([_]usize{ around.i0, around.i1 }) |i| {
                bound = @max(bound, g.cells.ref(index(i, j)).upperBound());
            };
            bounds.items[at] = bound;
        };
    }

    pub fn riseWindow(ti: usize, tj: usize) Window {
        return .{
            .i0 = (ti * rise_tile) -| 1,
            .i1 = @min(side - 1, (ti + 1) * rise_tile),
            .j0 = (tj * rise_tile) -| 1,
            .j1 = @min(side - 1, (tj + 1) * rise_tile),
        };
    }

    pub fn staysBelowUntil(g: *const Ground, origin: [2]f32, dx: f32, dz: f32, along: f32, height: f32) ?f32 {
        const ti = tileCoord(origin[0] + dx * along) orelse return null;
        const tj = tileCoord(origin[1] + dz * along) orelse return null;
        if (g.rise_bounds.at(ti, tj) > height) return null;
        return @min(tileExit(origin[0], dx, ti), tileExit(origin[1], dz, tj));
    }

    fn tileCoord(x: f32) ?usize {
        return (lattice.coord(x) orelse return null) / rise_tile;
    }

    fn tileExit(from: f32, d: f32, tile: usize) f32 {
        if (d == 0) return std.math.inf(f32);
        const edge = lattice.edge(if (d > 0) (tile + 1) * rise_tile else tile * rise_tile);
        return (edge - from) / d;
    }

    pub fn closeLadders(g: *Ground, context: anytype, comptime clearAt: fn (@TypeOf(context), *const Ground, Vector3) bool) bool {
        var changed = false;
        for (g.ladders.slice()) |*ladder| changed = g.closeLadder(ladder, context, clearAt) or changed;
        return changed;
    }

    pub fn closeLadder(g: *const Ground, ladder: *Ladder, context: anytype, comptime clearAt: fn (@TypeOf(context), *const Ground, Vector3) bool) bool {
        const usable = ladder.terrain_usable and ladder.down() and clearAt(context, g, ladder.endpoint(.foot)) and clearAt(context, g, ladder.endpoint(.top));
        defer ladder.usable = usable;
        return usable != ladder.usable;
    }

    pub const prepareRoutes = terrain_movement.prepareRoutes;

    pub const interiorCorners = terrain_corners.interiorCorners;
    pub const protectCliff = terrain_corners.protectCliff;
    pub const buildCorners = terrain_corners.buildCorners;
    pub const bend = terrain_corners.bend;
    pub const surfaceCell = terrain_corners.surfaceCell;

    pub const fill = terrain_ponds.fill;
    pub const fillAt = terrain_ponds.fillAt;
    pub const drain = terrain_ponds.drain;
    pub const basinAt = terrain_ponds.basinAt;
    pub const pondAt = terrain_ponds.pondAt;

    pub const Sample = struct {
        k: Cell,
        y: f32,

        pub fn submerged(s: Sample) bool {
            return s.k.wet and s.y < s.k.water;
        }

        pub fn swimmable(s: Sample) bool {
            return s.k.water_kind != .lava and s.submerged();
        }

        fn submergedAt(s: Sample, water: f32) bool {
            return s.swimmable() and s.k.water == water;
        }

        fn flooded(s: Sample) bool {
            return !s.k.shallow and s.submerged();
        }

        pub fn top(s: Sample) f32 {
            return if (s.submerged()) s.k.water else s.y;
        }
    };

    pub fn sample(g: *const Ground, x: f32, z: f32) ?Sample {
        if (g.flat) return null;
        const base = floorCell(x, z, g.hx, g.hz) orelse return null;
        return g.sampleInCell(base, .{ x, z });
    }

    fn sampleInCell(g: *const Ground, base: usize, point: Point) Sample {
        const c = terrain_corners.bentCell(g, base, point);
        const k = g.cells.at(c);
        return .{ .k = k, .y = k.at(c, point[0], point[1]) };
    }

    pub fn rise(g: *const Ground, x: f32, z: f32) f32 {
        return (g.sample(x, z) orelse return 0).y;
    }

    pub fn startPosition(g: *const Ground, start: map_settings.Start) Vector3 {
        return .init(start.x, g.rise(start.x, start.z), start.z);
    }

    pub fn top(g: *const Ground, x: f32, z: f32) f32 {
        const s = g.sample(x, z) orelse return 0;
        return s.top();
    }

    pub fn surfaceY(g: *const Ground, x: f32, z: f32) f32 {
        return masonry.floor_y + g.top(x, z);
    }

    pub fn wet(g: *const Ground, x: f32, z: f32) bool {
        return g.waterKindAt(x, z) != null;
    }

    pub fn swimmable(g: *const Ground, x: f32, z: f32) bool {
        return (g.sample(x, z) orelse return false).swimmable();
    }

    pub fn deepWaterAt(g: *const Ground, x: f32, z: f32) bool {
        const s = g.sample(x, z) orelse return false;
        return s.flooded();
    }

    pub fn waterKindAt(g: *const Ground, x: f32, z: f32) ?WaterKind {
        const s = g.sample(x, z) orelse return null;
        return if (s.submerged()) s.k.water_kind else null;
    }

    pub const Shallows = struct { kind: WaterKind, surface: f32 };

    pub fn shallowsAt(g: *const Ground, x: f32, z: f32) ?Shallows {
        if (g.water_window == null) return null;
        const s = g.sample(x, z) orelse return null;
        return if (s.k.shallow) .{ .kind = s.k.water_kind, .surface = s.k.water } else null;
    }

    pub fn submergedSegment(g: *const Ground, from: Point, to: Point) bool {
        if (g.flat) return false;
        const first = floorCell(from[0], from[1], g.hx, g.hz) orelse return false;
        if (@reduce(.And, from == to)) return g.swimmable(from[0], from[1]);
        const last = floorCell(to[0], to[1], g.hx, g.hz) orelse return false;
        if (first == last and g.corners.at(first) == 0) return g.submergedInCell(first, from, to, g.cells.at(first).water);
        const start = g.sampleInCell(first, from);
        const water = start.k.water;
        if (!start.submergedAt(water) or !g.sampleInCell(last, to).submergedAt(water)) return false;
        const delta = to - from;
        var i, var j = coords(first);
        var at = from;
        var fraction: f32 = 0;
        while (true) {
            const x = segmentCellExit(from[0], delta[0], i);
            const z = segmentCellExit(from[1], delta[1], j);
            const end = @min(1, x, z);
            const next = if (end == 1) to else from + delta * @as(Point, @splat(end));
            if (end > fraction and !g.submergedInCell(index(i, j), at, next, water)) return false;
            if (end == 1) return true;
            if (!(g.sample(next[0], next[1]) orelse return false).submergedAt(water)) return false;
            if (end == x) i = if (delta[0] > 0) i + 1 else i - 1;
            if (end == z) j = if (delta[1] > 0) j + 1 else j - 1;
            at = next;
            fraction = end;
        }
    }

    fn segmentCellExit(from: f32, delta: f32, i: usize) f32 {
        if (delta == 0) return std.math.inf(f32);
        return (cellEdge(if (delta > 0) i + 1 else i) - from) / delta;
    }

    fn submergedInCell(g: *const Ground, c: usize, from: Point, to: Point, water: f32) bool {
        if (g.corners.at(c) == 0) {
            const k = g.cells.at(c);
            const highest = if (k.sloped()) @max(k.at(c, from[0], from[1]), k.at(c, to[0], to[1])) else k.y;
            return (Sample{ .k = k, .y = highest }).submergedAt(water);
        }
        var splits = std.BoundedArray(f32, 2 * turns.len + 2){};
        splits.appendAssumeCapacity(0);
        for (0..turns.len) |n| {
            const b = g.bend(c, n) orelse continue;
            const first = b.profile.sides((b.corner - from) * b.sign);
            const last = b.profile.sides((b.corner - to) * b.sign);
            for (0..2) |edge| {
                if ((first[edge] < 0 and last[edge] > 0) or (first[edge] > 0 and last[edge] < 0)) {
                    splits.appendAssumeCapacity(first[edge] / (first[edge] - last[edge]));
                }
            }
        }
        splits.appendAssumeCapacity(1);
        const ordered = splits.slice();
        std.sort.insertion(f32, ordered, {}, std.sort.asc(f32));
        const delta = to - from;
        for (ordered[0 .. ordered.len - 1], ordered[1..]) |first, last| {
            const mid = from + delta * @as(Point, @splat((first + last) * 0.5));
            if (!g.sampleInCell(c, mid).submergedAt(water)) return false;
        }
        return true;
    }

    pub const routePoint = terrain_movement.routePoint;

    pub fn seat(g: *const Ground, p: placement.Placement) placement.Placement {
        var out = p;
        out.lift += g.seatRise(&p);
        return out;
    }

    pub fn seatRise(g: *const Ground, p: *const placement.Placement) f32 {
        const s = g.sample(p.x, p.z) orelse return 0;
        return if (p.kind == .fireflies or p.kind == .dragonfly) s.top() else if (p.kind.floating() and s.k.water_kind != .lava) @max(s.y, s.top() - p.kind.draft() * p.scale) else s.y;
    }

    pub const push = terrain_movement.push;
    pub const clear = terrain_movement.clear;
    pub const fitsBody = terrain_movement.fitsBody;
    pub const supportsLanding = terrain_movement.supportsLanding;
    pub const touchesDeepWater = terrain_movement.touchesDeepWater;
    pub const fitsBodyWithRadius = terrain_movement.fitsBodyWithRadius;
    pub const clearsAboveWithRadius = terrain_movement.clearsAboveWithRadius;
    pub const supportsStain = terrain_movement.supportsStain;

    pub fn overlooks(g: *const Ground, from: [2]f32, to: [2]f32, eye_height: f32) bool {
        const height = g.occludableEye(eye_height) orelse return true;
        var line = March.init(from, to);
        while (line.next()) |p| if (g.rise(p[0], p[1]) > height) return false;
        return true;
    }

    pub fn departs(g: *const Ground, c: usize, height: f32) bool {
        const k = g.cells.at(c);
        return k.low() < height - stride_reach or k.upperBound() > height + stride_reach;
    }

    pub fn footingChanges(g: *const Ground, previous: *const Ground, max_cells: usize) ?Window {
        if (g.tiles.continues(previous.tiles.moment())) {
            var changed = Window.empty;
            var edited = g.tiles.changedSince(previous.tiles.clock);
            while (edited.next()) |tile| g.addFootingChanges(previous, tile, &changed);
            return changed;
        }
        if (g.lowest != previous.lowest or g.highest != previous.highest) return null;
        var changed = Window.empty;
        var shape = g.shape_window orelse previous.shape_window orelse return changed;
        if (!std.meta.eql(g.extent(), previous.extent())) return null;
        if (previous.shape_window) |before| shape.merge(before);
        if (shape.cellCount() > max_cells) return null;
        g.addFootingChanges(previous, shape, &changed);
        return changed;
    }

    fn addFootingChanges(g: *const Ground, previous: *const Ground, shape: Window, changed: *Window) void {
        for (shape.j0..shape.j1 + 1) |j| {
            const current = g.cells.span(j, shape.i0, shape.i1);
            const old = previous.cells.span(j, shape.i0, shape.i1);
            for (current, old, shape.i0..) |*cell_now, *cell_before, i| {
                if (cell_now.y != cell_before.y or cell_now.gx != cell_before.gx or cell_now.gz != cell_before.gz) changed.include(i, j);
            }
        }
    }

    pub fn eye(g: *const Ground, x: f32, z: f32) f32 {
        return g.rise(x, z) + eye_lift;
    }

    pub fn occludableEye(g: *const Ground, height: f32) ?f32 {
        return if (height < g.highest) height else null;
    }

    pub fn mayRiseAbove(g: *const Ground, x: f32, z: f32, radius: f32, height: f32) bool {
        if (height < 0 and (@abs(x) + radius >= g.hx or @abs(z) + radius >= g.hz)) return true;
        const win = Window.around(x, z, radius + cell, radius + cell);
        const stored = win.clip(g.extent().window());
        if (height < 0 and !std.meta.eql(win, stored)) return true;
        if (stored.isEmpty()) return false;
        for (stored.j0 / rise_tile..stored.j1 / rise_tile + 1) |tj| for (stored.i0 / rise_tile..stored.i1 / rise_tile + 1) |ti| {
            if (g.rise_bounds.at(ti, tj) <= height) continue;
            const first_col = @max(stored.i0, ti * rise_tile);
            const end_col = @min(stored.i1 + 1, (ti + 1) * rise_tile);
            const first_row = @max(stored.j0, tj * rise_tile);
            const end_row = @min(stored.j1 + 1, (tj + 1) * rise_tile);
            for (first_row..end_row) |j| {
                for (g.cells.span(j, first_col, end_col - 1)) |*k| if (k.upperBound() > height) return true;
            }
        };
        return false;
    }

    pub fn direct(g: *const Ground, a: [3]f32, b: [2]f32) bool {
        if (g.flat) return true;
        var h = a[1];
        var line = March.init(.{ a[0], a[2] }, b);
        while (line.next()) |p| {
            const raw = cellAt(p[0], p[1]);
            if (raw) |c| if (g.route_blocked.isSet(c)) return false;
            const base = if (p[0] == g.hx or p[1] == g.hz)
                floorCell(p[0], p[1], g.hx, g.hz)
            else if (@abs(p[0]) <= g.hx and @abs(p[1]) <= g.hz)
                raw
            else
                null;
            const r: f32 = if (base) |c| height: {
                const s = g.sampleInCell(c, p);
                if (s.flooded()) return false;
                break :height s.y;
            } else 0;
            if (r > h + stride_reach) return false;
            h = r;
        }
        return true;
    }
};

pub const March = struct {
    from: [2]f32,
    d: [2]f32,
    n: usize,
    k: usize = 0,

    pub fn init(from: [2]f32, to: [2]f32) March {
        const d = [2]f32{ to[0] - from[0], to[1] - from[1] };
        return .{ .from = from, .d = d, .n = @intFromFloat(@ceil(@sqrt(d[0] * d[0] + d[1] * d[1]) / march_step)) };
    }

    pub fn nextFraction(m: *March) ?f32 {
        if (m.k == m.n) return null;
        m.k += 1;
        return @as(f32, @floatFromInt(m.k)) / @as(f32, @floatFromInt(m.n));
    }

    pub fn next(m: *March) ?[2]f32 {
        const t = m.nextFraction() orelse return null;
        return .{ m.from[0] + m.d[0] * t, m.from[1] + m.d[1] * t };
    }
};

pub fn paint(w: *world.World, x0: f32, x1: f32, z0: f32, z1: f32, level: i8) void {
    var cells = Window.around((x0 + x1) / 2, (z0 + z1) / 2, (x1 - x0) / 2, (z1 - z0) / 2).cells();
    while (cells.next()) |c| {
        const m = center(c);
        if (m[0] > x0 and m[0] < x1 and m[1] > z0 and m[1] < z1) w.terrain.levels.put(c, level);
    }
}

pub fn waterlineX(g: *const Ground, z: f32, lo: f32, hi: f32, level: i8) f32 {
    var below = lo;
    var above = hi;
    for (0..32) |_| {
        const mid = (below + above) / 2;
        if (g.rise(mid, z) < waterRise(level)) below = mid else above = mid;
    }
    return (below + above) / 2;
}
