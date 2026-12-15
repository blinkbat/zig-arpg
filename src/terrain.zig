const std = @import("std");
const world = @import("world.zig");
const masonry = @import("masonry.zig");
const Vector3 = @import("raylib").Vector3;

pub const side = 512;
pub const CoverRows = std.StaticBitSet(side);
pub const legacy_side = 128;
pub const legacy_pad = padFor(legacy_side);

pub fn padFor(width: usize) usize {
    return (side - width) / 2;
}

pub const actor_radius: f32 = 0.36;
pub const touch_eps: f32 = 0.00001;
// How far a body reaches when testing where it fits; touching a wall still fits.
pub const body_clearance = actor_radius - touch_eps;

pub fn walkableOf(floor: world.Floor) world.Floor {
    return floor.inset(actor_radius);
}

pub fn pushFrom(x: *f32, z: *f32, cx: f32, cz: f32, radius: f32) bool {
    const dx = x.* - cx;
    const dz = z.* - cz;
    const square = dx * dx + dz * dz;
    if (square >= radius * radius) return false;
    if (square == 0) {
        z.* = cz + radius;
        return true;
    }
    const k = radius / @sqrt(square);
    x.* = cx + dx * k;
    z.* = cz + dz * k;
    return true;
}
pub const count = side * side;
const rise_tile = 8;
const rise_tiles = side / rise_tile;
fn tileIndex(ti: usize, tj: usize) usize {
    return tj * rise_tiles + ti;
}
const TileRise = struct { inner: f32 = -std.math.inf(f32), west: f32 = -std.math.inf(f32), east: f32 = -std.math.inf(f32), north: f32 = -std.math.inf(f32), south: f32 = -std.math.inf(f32) };
// A cell's index in the grid; its largest value stays free for `Regions.none`.
pub const CellId = u32;
comptime {
    std.debug.assert(count <= std.math.maxInt(CellId));
}

// std's bit sets take `self` by value, so each query on a grid-sized one copied the whole grid.
pub const CellSet = struct {
    bits: Bits,

    const Bits = std.StaticBitSet(count);
    pub const empty: CellSet = .{ .bits = .initEmpty() };

    pub fn isSet(s: *const CellSet, c: usize) bool {
        return @import("arena_bits.zig").isSet(&s.bits.masks, c);
    }

    pub fn set(s: *CellSet, c: usize) void {
        s.bits.set(c);
    }

    pub fn setValue(s: *CellSet, c: usize, value: bool) void {
        s.bits.setValue(c, value);
    }

    pub fn eql(a: *const CellSet, b: *const CellSet) bool {
        return std.mem.eql(Bits.MaskInt, &a.bits.masks, &b.bits.masks);
    }
};
pub const cell: f32 = 0.5;
pub const half = lattice.extent;

// Half-cell steps along a segment, so a stroke or outline samples every cell it crosses.
pub fn halfCellSteps(dx: f32, dz: f32) usize {
    return @intFromFloat(@ceil(@max(@abs(dx), @abs(dz)) / (cell / 2)));
}
const lattice = CenteredGrid(side, cell);

// A square grid of `cells` per side, `size` metres each, centred on the origin.
pub fn CenteredGrid(comptime cells: comptime_int, comptime size: f32) type {
    return struct {
        const Self = @This();
        pub const extent: f32 = size * cells / 2;

        pub fn index(i: usize, j: usize) usize {
            return j * cells + i;
        }

        pub fn coords(c: usize) [2]usize {
            return .{ c % cells, c / cells };
        }

        pub fn coord(x: f32) ?usize {
            const f = Self.first(x);
            if (!(f >= 0 and f < cells)) return null;
            return @intFromFloat(f);
        }

        pub fn clampedCoord(x: f32) usize {
            const f = Self.first(x);
            if (!(f > 0)) return 0;
            return @intFromFloat(@min(f, cells - 1));
        }

        pub fn cellAt(x: f32, z: f32) ?usize {
            return Self.index(Self.coord(x) orelse return null, Self.coord(z) orelse return null);
        }

        pub fn first(x: f32) f32 {
            return @floor(x / size) + cells / 2;
        }

        pub fn last(x: f32) f32 {
            return @ceil(x / size) - 1 + cells / 2;
        }

        pub fn at(x: f32) f32 {
            return x / size + cells / 2;
        }

        pub fn edge(i: usize) f32 {
            return @as(f32, @floatFromInt(i)) * size - extent;
        }

        pub fn center(i: usize) f32 {
            return (@as(f32, @floatFromInt(i)) + 0.5) * size - extent;
        }
    };
}
pub const step: f32 = 2.4;
// The tallest rise a walker takes in its stride; anything higher is a wall to climb.
pub const climb: f32 = 0.3;
pub const stride_reach: f32 = climb + 0.001;
pub const eye_lift = stride_reach;
pub const march_step: f32 = cell * 0.4;
pub const min_level: i8 = -4;
pub const max_level: i8 = 4;
pub const level_count = max_level - min_level + 1;
pub const dry: i8 = std.math.minInt(i8);

pub fn levelIndex(level: i8) usize {
    return @intCast(level - min_level);
}

pub fn levelOfIndex(slot: usize) i8 {
    return @as(i8, @intCast(slot)) + min_level;
}

pub const WaterKind = enum {
    clear,
    murkwater,

    const offset = level_count;
    const clear_shallows = dry + 1;
    const murk_shallows = dry + 2;

    pub fn store(kind: WaterKind, level: i8) i8 {
        return if (kind == .murkwater) level + offset else level;
    }

    pub const Stored = union(enum) {
        dry,
        pond: struct { kind: WaterKind, level: i8 },
        shallow: WaterKind,
    };

    pub fn decode(value: i8) Stored {
        return switch (value) {
            dry => .dry,
            clear_shallows => .{ .shallow = .clear },
            murk_shallows => .{ .shallow = .murkwater },
            else => if (value > max_level)
                .{ .pond = .{ .kind = .murkwater, .level = value - offset } }
            else
                .{ .pond = .{ .kind = .clear, .level = value } },
        };
    }

    pub fn storeShallow(kind: WaterKind) i8 {
        return if (kind == .clear) clear_shallows else murk_shallows;
    }

    pub fn isShallow(value: i8) bool {
        return decode(value) == .shallow;
    }
};
pub const water_drop: f32 = 0.35;
pub const shallow_depth: f32 = 0.15;
pub const max_ramps = 64;
pub const max_ladders = 32;
pub const LadderId = i8;
comptime {
    std.debug.assert(max_ladders <= std.math.maxInt(LadderId));
}
pub const climb_speed: f32 = 1.7;
pub const gravity: f32 = 26;

pub const Cover = enum(i8) {
    moss,
    loam,
    dirt,
    dark_dirt,
    light_grass,
    sand,
    river_gravel,
    red_clay,
    pine_duff,
    dry_grass,
    lichen,

    pub const base: Cover = .moss;
};

pub const Border = enum(i8) {
    inherit,
    blend,
    natural,
    frayed,
    jagged,
    straight,
    tiled,
    scallop,
    speckle,

    pub const paintable: []const Border = list: {
        var styles: []const Border = &.{};
        for (std.enums.values(Border)) |b| if (b != .inherit) {
            styles = styles ++ .{b};
        };
        break :list styles;
    };
};

pub const Grid = struct {
    levels: [count]i8 = @splat(0),
    water: [count]i8 = @splat(dry),
    cover: [count]Cover = @splat(.base),
    border: [count]Border = @splat(.inherit),

    pub const Layer = std.meta.FieldEnum(Grid);

    pub fn get(g: *const Grid, layer: Layer, c: usize) i8 {
        return switch (layer) {
            inline else => |l| {
                const value = (&@field(g, @tagName(l)))[c];
                return if (@typeInfo(@TypeOf(value)) == .@"enum") @intFromEnum(value) else value;
            },
        };
    }

    pub fn set(g: *Grid, layer: Layer, c: usize, value: i8) void {
        switch (layer) {
            inline else => |l| {
                const cell_value = &@field(g, @tagName(l))[c];
                cell_value.* = if (@typeInfo(@TypeOf(cell_value.*)) == .@"enum") @enumFromInt(value) else value;
            },
        }
    }
};

pub fn levelRise(level: i8) f32 {
    return @as(f32, @floatFromInt(level)) * step;
}

pub fn waterRise(level: i8) f32 {
    return levelRise(level) - water_drop;
}

pub const index = lattice.index;
pub const coords = lattice.coords;
pub const lastCell = lattice.last;
pub const cellEdge = lattice.edge;

// The floor-clipped extent of the cells from `first` up to, not including, `end`.
pub fn cellSpan(first: usize, end: usize, extent: f32) [2]f32 {
    return .{ @max(-extent, cellEdge(first)), @min(extent, cellEdge(end)) };
}

pub const coord = lattice.coord;
pub const cellAt = lattice.cellAt;

const clampedCoord = lattice.clampedCoord;

fn clampedLast(x: f32) usize {
    return @intFromFloat(std.math.clamp(lastCell(x), 0, side - 1));
}

fn floorCoord(x: f32, extent: f32) ?usize {
    if (x == extent) return @intFromFloat(lastCell(x));
    if (!(@abs(x) <= extent)) return null;
    return coord(x);
}

pub fn floorCell(x: f32, z: f32, hx: f32, hz: f32) ?usize {
    return index(floorCoord(x, hx) orelse return null, floorCoord(z, hz) orelse return null);
}

pub fn center(c: usize) [2]f32 {
    const ij = coords(c);
    return .{ lattice.center(ij[0]), lattice.center(ij[1]) };
}

pub fn cornerOf(c: usize, n: usize) Point {
    return @as(Point, center(c)) + turnSign(n) * @as(Point, @splat(cell / 2));
}

fn turnSign(n: usize) Point {
    return .{ @floatFromInt(turns[n][0]), @floatFromInt(turns[n][1]) };
}

pub fn turnOf(sx: isize, sz: isize) usize {
    for (turns, 0..) |t, n| if (t[0] == sx and t[1] == sz) return n;
    unreachable;
}

pub fn row(grid: anytype, j: usize) @TypeOf(grid[0..side]) {
    return grid[j * side ..][0..side];
}

pub const Axis = enum {
    x,
    z,

    pub fn nearest(dx: f32, dz: f32) Axis {
        return if (@abs(dx) >= @abs(dz)) .x else .z;
    }

    pub fn yaw(a: Axis) f32 {
        return switch (a) {
            .x => 0,
            .z => 90,
        };
    }
};

// A ramp covers the cells whose centres fall inside its footprint and climbs along the grid axis nearest
// its run, from the ground just past one end to the ground just past the other.
pub const Ramp = struct {
    box: masonry.Block,
    axis: Axis,
    lo: f32,
    hi: f32,
    from: f32,
    to: f32,

    pub fn of(grid: *const Grid, p: world.Placement) ?Ramp {
        return fromFootprint(grid, footprint(&p));
    }

    fn footprint(p: *const world.Placement) masonry.Block {
        return .{ .x = p.x, .z = p.z, .w = p.shape.w, .d = p.shape.d, .top = 0, .turn = .of(p.yaw) };
    }

    fn fromFootprint(grid: *const Grid, box: masonry.Block) ?Ramp {
        const run = box.turn.apply(1, 0);
        var r = Ramp{ .box = box, .axis = .nearest(run.x, run.y), .lo = std.math.inf(f32), .hi = -std.math.inf(f32), .from = 0, .to = 0 };
        var it = r.cells();
        while (it.next()) |c| {
            const s = r.along(center(c));
            r.lo = @min(r.lo, s - cell / 2);
            r.hi = @max(r.hi, s + cell / 2);
        }
        if (r.hi < r.lo) return null;
        const across = if (r.axis == .x) box.z else box.x;
        r.from = gridRise(grid, r.point(r.lo - cell / 2, across));
        r.to = gridRise(grid, r.point(r.hi + cell / 2, across));
        return r;
    }

    fn along(r: Ramp, at: [2]f32) f32 {
        return if (r.axis == .x) at[0] else at[1];
    }

    fn point(r: Ramp, along_axis: f32, across: f32) [2]f32 {
        return if (r.axis == .x) .{ along_axis, across } else .{ across, along_axis };
    }

    pub fn covers(r: Ramp, c: usize) bool {
        const m = center(c);
        return r.box.contains(m[0], m[1]);
    }

    pub fn slope(r: Ramp) f32 {
        return (r.to - r.from) / (r.hi - r.lo);
    }

    pub fn rise(r: Ramp, at: [2]f32) f32 {
        return std.math.lerp(r.from, r.to, @import("calc.zig").ramp(r.along(at), r.lo, r.hi));
    }

    pub fn cells(r: Ramp) Cells {
        const win = Window.around(r.box.x, r.box.z, r.box.extentX(), r.box.extentZ());
        return .{ .ramp = r, .all = win.cells() };
    }

    pub const Cells = struct {
        ramp: Ramp,
        all: Window.Cells,

        pub fn next(it: *Cells) ?usize {
            while (it.all.next()) |c| if (it.ramp.covers(c)) return c;
            return null;
        }
    };
};

// The clamped, inclusive block of cells under a box of half extents (rx, rz).
pub const Window = struct {
    i0: usize,
    i1: usize,
    j0: usize,
    j1: usize,

    fn include(w: *Window, i: usize, j: usize) void {
        w.i0 = @min(w.i0, i);
        w.i1 = @max(w.i1, i);
        w.j0 = @min(w.j0, j);
        w.j1 = @max(w.j1, j);
    }

    pub fn grow(w: Window, pad: usize) Window {
        return .{ .i0 = w.i0 -| pad, .i1 = @min(w.i1 + pad, side - 1), .j0 = w.j0 -| pad, .j1 = @min(w.j1 + pad, side - 1) };
    }

    pub fn around(x: f32, z: f32, rx: f32, rz: f32) Window {
        return .{ .i0 = clampedCoord(x - rx), .i1 = clampedCoord(x + rx), .j0 = clampedCoord(z - rz), .j1 = clampedCoord(z + rz) };
    }

    // The cells a floor of half extents `hx` by `hz` covers, without the row past an edge on a cell boundary.
    pub fn floor(hx: f32, hz: f32) Window {
        return .{ .i0 = clampedCoord(-hx), .i1 = clampedLast(hx), .j0 = clampedCoord(-hz), .j1 = clampedLast(hz) };
    }

    pub fn clip(w: Window, to: Window) Window {
        return .{ .i0 = @max(w.i0, to.i0), .i1 = @min(w.i1, to.i1), .j0 = @max(w.j0, to.j0), .j1 = @min(w.j1, to.j1) };
    }

    pub fn isEmpty(w: Window) bool {
        return w.i0 > w.i1 or w.j0 > w.j1;
    }

    pub fn cellCount(w: Window) usize {
        return if (w.isEmpty()) 0 else (w.i1 - w.i0 + 1) * (w.j1 - w.j0 + 1);
    }

    fn containsCell(w: Window, c: usize) bool {
        const i, const j = coords(c);
        return i >= w.i0 and i <= w.i1 and j >= w.j0 and j <= w.j1;
    }

    pub fn cells(w: Window) Cells {
        return .{ .win = w, .i = w.i0, .j = if (w.isEmpty()) w.j1 + 1 else w.j0 };
    }

    pub const Cells = struct {
        win: Window,
        i: usize,
        j: usize,

        pub fn next(it: *Cells) ?usize {
            if (it.j > it.win.j1) return null;
            const c = index(it.i, it.j);
            if (it.i == it.win.i1) {
                it.i = it.win.i0;
                it.j += 1;
            } else it.i += 1;
            return c;
        }
    };
};

test "clipped terrain windows on either axis can be empty" {
    const one = Window{ .i0 = 4, .i1 = 4, .j0 = 4, .j1 = 4 };
    var touches = one.clip(one).cells();
    try std.testing.expectEqual(@as(?usize, index(4, 4)), touches.next());
    try std.testing.expect(touches.next() == null);
    for ([_]Window{ .{ .i0 = 3, .i1 = 3, .j0 = 4, .j1 = 4 }, .{ .i0 = 4, .i1 = 4, .j0 = 3, .j1 = 3 } }) |other| {
        var cells = one.clip(other).cells();
        try std.testing.expect(cells.next() == null);
    }
}

fn gridRise(grid: *const Grid, at: [2]f32) f32 {
    const c = cellAt(at[0], at[1]) orelse return 0;
    return levelRise(grid.levels[c]);
}

pub fn neighbor(c: usize, di: isize, dj: isize) ?usize {
    const ij = coords(c);
    const i = @as(isize, @intCast(ij[0])) + di;
    const j = @as(isize, @intCast(ij[1])) + dj;
    if (i < 0 or j < 0 or i >= side or j >= side) return null;
    return index(@intCast(i), @intCast(j));
}

pub const grid_steps = [_][2]isize{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };

pub const CliffEdge = struct {
    foot: usize,
    top: usize,
    dx: f32,
    dz: f32,

    fn midpoint(e: CliffEdge) [2]f32 {
        const m = center(e.foot);
        return .{ m[0] + e.dx * cell / 2, m[1] + e.dz * cell / 2 };
    }

    pub fn pointAt(e: CliffEdge, x: f32, z: f32) [2]f32 {
        const m = e.midpoint();
        return .{ if (e.dx == 0) x else m[0], if (e.dz == 0) z else m[1] };
    }
};

pub fn cliffCells(p: world.Placement, hx: f32, hz: f32) ?CliffEdge {
    const foot = floorCell(p.x, p.z, hx, hz) orelse return null;
    const f = masonry.Turn.of(p.yaw).forward();
    const dx: f32, const dz: f32 = switch (Axis.nearest(f.x, f.y)) {
        .x => .{ std.math.sign(f.x), 0 },
        .z => .{ 0, std.math.sign(f.y) },
    };
    const top = neighbor(foot, @intFromFloat(dx), @intFromFloat(dz)) orelse return null;
    return .{ .foot = foot, .top = top, .dx = dx, .dz = dz };
}

const cliff_cells = 1 + grid_steps.len;

fn placementHeights(w: *const world.World, ground: ?*const Ground, cells: [cliff_cells]?usize) [cliff_cells]f32 {
    var heights: [cliff_cells]f32 = @splat(0);
    if (ground) |g| {
        for (cells, &heights) |cell_index, *height| {
            height.* = if (cell_index) |c| g.cells[c].y else 0;
        }
        return heights;
    }
    var points: [cliff_cells]?Point = @splat(null);
    for (cells, &points, &heights) |cell_index, *point, *height| {
        const c = cell_index orelse continue;
        point.* = center(c);
        height.* = bedHeight(levelRise(w.terrain.levels[c]), WaterKind.isShallow(w.terrain.water[c]));
    }
    for (w.placements.items) |*p| {
        if (p.kind != .ramp) continue;
        const box = Ramp.footprint(p);
        var ramp: ?Ramp = null;
        for (points, &heights) |point, *height| {
            const at = point orelse continue;
            if (!box.contains(at[0], at[1])) continue;
            if (ramp == null) ramp = Ramp.fromFootprint(&w.terrain, box) orelse break;
            height.* = ramp.?.rise(at);
        }
    }
    return heights;
}

pub fn facingUp(w: *const world.World, ground: ?*const Ground, x: f32, z: f32) ?f32 {
    const here = floorCell(x, z, w.halfX(), w.halfZ()) orelse return null;
    const m = center(here);
    var cells: [cliff_cells]?usize = undefined;
    cells[0] = here;
    for (grid_steps, cells[1..]) |step_ij, *nearby| nearby.* = neighbor(here, step_ij[0], step_ij[1]);
    const heights = placementHeights(w, ground, cells);
    var best: ?f32 = null;
    var score: f32 = climb;
    for (grid_steps, cells[1..], heights[1..]) |step_ij, nearby, top_height| {
        if (nearby == null) continue;
        const d = [2]f32{ @floatFromInt(step_ij[0]), @floatFromInt(step_ij[1]) };
        const lift = top_height - heights[0];
        // Nearer edges win ties, so the ladder faces the wall under the cursor.
        const near = 0.01 * ((x - m[0]) * d[0] + (z - m[1]) * d[1]);
        if (lift + near > score) {
            score = lift + near;
            best = masonry.Turn.yawFacing(d[0], d[1]);
        }
    }
    return best;
}

fn bedHeight(authored_height: f32, shallow: bool) f32 {
    return if (shallow) authored_height - shallow_depth else authored_height;
}

test "cliff placement before a terrain rebuild accounts for the shallow bed" {
    var map = world.World{};
    defer map.deinit();
    const east = cellAt(0.75, 0.25).?;
    const north = cellAt(0.25, 0.75).?;
    map.terrain.levels[east] = 1;
    map.terrain.levels[north] = 1;
    map.terrain.water[east] = WaterKind.clear.storeShallow();
    const ground = try std.testing.allocator.create(Ground);
    defer std.testing.allocator.destroy(ground);
    ground.buildEditorSurface(&map);
    const rebuilt = facingUp(&map, ground, 0.25, 0.25);
    try std.testing.expectEqual(masonry.Turn.yawFacing(0, 1), rebuilt.?);
    try std.testing.expectEqual(rebuilt, facingUp(&map, null, 0.25, 0.25));
}

pub fn rampYaw(g: *const Ground, x: f32, z: f32, reach: f32) ?f32 {
    const along_x = @abs(g.rise(x + reach, z) - g.rise(x - reach, z));
    const along_z = @abs(g.rise(x, z + reach) - g.rise(x, z - reach));
    if (@max(along_x, along_z) <= climb) return null;
    return Axis.nearest(along_x, along_z).yaw();
}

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
        const m = center(c);
        return k.y + k.gx * (x - m[0]) + k.gz * (z - m[1]);
    }

    pub fn sloped(k: Cell) bool {
        return k.gx != 0 or k.gz != 0;
    }

    fn flooded(k: Cell) bool {
        return k.wet and !k.shallow;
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
};

pub fn onFloor(c: usize, hx: f32, hz: f32) bool {
    const m = center(c);
    return @abs(m[0]) < hx and @abs(m[1]) < hz;
}

// The cells 4-connected to a start cell through those it takes, and whether water at `surface` there runs off:
// over the floor's edge, or into a neighbour it does not take whose ground lies below the surface.
const Spread = struct {
    seen: CellSet = .empty,
    cells: [count]CellId = undefined,
    len: usize = 0,
    leaked: bool = false,

    fn joins(a: Cell, b: Cell, d: [2]isize, surface: f32) bool {
        if (!a.sloped() and !b.sloped()) return (if (b.shallow) b.water else b.y) < surface;
        const along_x = d[0] != 0;
        const offset = @as(f32, @floatFromInt(if (along_x) d[0] else d[1])) * (cell / 2);
        const first = a.edge(along_x, offset);
        const second = if (b.shallow) [2]f32{ b.water, b.water } else b.edge(along_x, -offset);
        if ((first[0] < surface and second[0] < surface) or (first[1] < surface and second[1] < surface)) return true;
        if (@min(first[0], first[1]) >= surface or @min(second[0], second[1]) >= surface) return false;
        const a_crossing = (surface - first[0]) / (first[1] - first[0]);
        const b_crossing = (surface - second[0]) / (second[1] - second[0]);
        return if (first[0] < surface) a_crossing > b_crossing else b_crossing > a_crossing;
    }

    fn reachesRim(k: Cell, c: usize, g: *const Ground, d: [2]isize, surface: f32) bool {
        if (!k.sloped()) return k.y < surface;
        const i, const j = coords(c);
        const along_x = d[0] != 0;
        const edge = if (along_x) g.hx * @as(f32, @floatFromInt(d[0])) else g.hz * @as(f32, @floatFromInt(d[1]));
        const lo, const hi = if (along_x) cellSpan(j, j + 1, g.hz) else cellSpan(i, i + 1, g.hx);
        const a = if (along_x) k.at(c, edge, lo) else k.at(c, lo, edge);
        const b = if (along_x) k.at(c, edge, hi) else k.at(c, hi, edge);
        return @min(a, b) < surface;
    }

    fn run(s: *Spread, g: *const Ground, from: usize, surface: f32, comptime only_body: bool) void {
        if (!only_body) s.seen = .empty;
        s.seen.set(from);
        s.cells[0] = @intCast(from);
        s.len = 1;
        s.leaked = false;
        const floor = Window.floor(g.hx, g.hz);
        var head: usize = 0;
        while (head < s.len) : (head += 1) {
            const c = s.cells[head];
            const from_cell = g.cells[c];
            if (!floor.containsCell(c)) {
                s.leaked = true;
                if (!only_body) return;
                continue;
            }
            var adjacent: [grid_steps.len]?usize = undefined;
            for (grid_steps, &adjacent) |d, *next| {
                next.* = neighbor(c, d[0], d[1]);
                if (next.*) |m| if (floor.containsCell(m)) continue;
                next.* = null;
                if (reachesRim(from_cell, c, g, d, surface)) s.leaked = true;
            }
            if (!only_body and s.leaked) return;
            for (grid_steps, adjacent) |d, next| {
                const m = next orelse continue;
                const k = g.cells[m];
                if (!joins(from_cell, k, d, surface)) continue;
                if (!only_body and k.shallow) {
                    s.leaked = true;
                    return;
                }
                if (!only_body or (k.flooded() and k.water == surface)) {
                    if (s.seen.isSet(m)) continue;
                    s.seen.set(m);
                    s.cells[s.len] = @intCast(m);
                    s.len += 1;
                } else s.leaked = true;
            }
        }
    }

    fn body(s: *const Spread) []const CellId {
        return s.cells[0..s.len];
    }
};

pub const Ladder = struct {
    // The midpoint of the cell edge it leans on, and the unit direction into the wall.
    x: f32,
    z: f32,
    dx: f32,
    dz: f32,
    low: f32,
    high: f32,
    foot: CellId,
    top: CellId,
    usable: bool = false,
    terrain_usable: bool = false,

    pub const rung_spacing: f32 = 0.30;
    pub const first_rung: f32 = 0.28;
    pub const rung_thickness: f32 = 0.05;
    pub const rail_inset: f32 = 0.07;
    pub const rail_half_span: f32 = 0.27;
    pub const foot_standoff = actor_radius + 0.02;
    pub const top_standoff = actor_radius + 0.05;
    // How far ahead of a climber's centre the rungs are.
    pub const grip_reach = foot_standoff - rail_inset;

    pub fn endpoint(l: Ladder, end: enum { foot, top }) Vector3 {
        const at = l.back(if (end == .foot) foot_standoff else -top_standoff);
        return .{ .x = at[0], .y = if (end == .foot) l.low else l.high, .z = at[1] };
    }

    pub fn back(l: Ladder, distance: f32) [2]f32 {
        return .{ l.x - l.dx * distance, l.z - l.dz * distance };
    }
};

pub const Rect = struct { x0: f32, x1: f32, z0: f32, z1: f32 };
pub const bend_points = 3;
pub const max_rim_points = turns.len * bend_points;

// Corners run clockwise in the x/z plane from the low-x, low-z corner.
pub const turns = [4][2]isize{ .{ -1, -1 }, .{ -1, 1 }, .{ 1, 1 }, .{ 1, -1 } };

pub const Point = @Vector(2, f32);
const Arm = enum(u8) { tight, long, diagonal };
const arms = @typeInfo(Arm).@"enum".fields.len;
const rounded_arms = @intFromEnum(Arm.diagonal);
const variations = 3;
const rounded_profile_start = arms * arms * variations;
pub const z_profile_start = rounded_profile_start + rounded_arms * rounded_arms * variations;

fn profileIndex(x: Arm, z: Arm, variation: usize, rounded: bool) usize {
    const count_arms = if (rounded and x != .diagonal and z != .diagonal) rounded_arms else arms;
    const start = if (count_arms == rounded_arms) rounded_profile_start else 0;
    return start + @intFromEnum(x) + count_arms * (@as(usize, @intFromEnum(z)) + count_arms * variation);
}

pub const Profile = struct {
    cut: Point,
    knee: Point,

    fn make(x: Arm, z: Arm, variation: usize, rounded: bool) Profile {
        const bevel = [variations]f32{ 0.34, 0.39, 0.36 };
        const long = [variations]f32{ 0.72, 0.84, 0.78 };
        const diagonal = x == .diagonal or z == .diagonal;
        const short = if (diagonal) cell / 2 else cell * bevel[variation];
        const cut = Point{ if (x == .long) cell * long[variation] else short, if (z == .long) cell * long[variations - 1 - variation] else short };
        var knee = cut * @as(Point, @splat(if (rounded) 1 - @sqrt(0.5) else 0.5));
        const t = [variations]f32{ 0.44, 0.5, 0.56 };
        if (x == .diagonal) {
            knee[1] = cut[0] * t[variation];
            knee[0] = cut[0] - knee[1];
        } else if (z == .diagonal) {
            knee[0] = cut[1] * t[variation];
            knee[1] = cut[1] - knee[0];
        }
        return .{ .cut = cut, .knee = knee };
    }

    fn sides(p: Profile, q: Point) Point {
        return .{
            cross(p.knee - Point{ p.cut[0], 0 }, q - Point{ p.cut[0], 0 }),
            cross(Point{ 0, p.cut[1] } - p.knee, q - p.knee),
        };
    }

    fn clipped(p: Profile, q: Point) bool {
        return @reduce(.Or, p.sides(q) > @as(Point, @splat(0)));
    }
};

fn cross(a: Point, b: Point) f32 {
    return a[0] * b[1] - a[1] * b[0];
}

pub const profiles = blk: {
    var table: [z_profile_start + variations]Profile = undefined;
    for (std.enums.values(Arm)) |x| for (std.enums.values(Arm)) |z| for (0..variations) |variation| {
        table[profileIndex(x, z, variation, false)] = Profile.make(x, z, variation, false);
        if (x != .diagonal and z != .diagonal) {
            table[profileIndex(x, z, variation, true)] = Profile.make(x, z, variation, true);
        }
    };
    for (0..variations) |variation| table[z_profile_start + variation] = Profile.make(.tight, .tight, variation, true);
    break :blk table;
};

pub const corner_bits = @bitSizeOf(std.math.IntFittingRange(0, profiles.len));
pub const corner_mask: u32 = (1 << corner_bits) - 1;

pub const Bend = struct {
    corner: Point,
    sign: Point,
    profile: Profile,
    outside: usize,

    pub fn points(b: Bend, n: usize) [bend_points]Point {
        const x = b.corner - b.sign * Point{ b.profile.cut[0], 0 };
        const z = b.corner - b.sign * Point{ 0, b.profile.cut[1] };
        return .{ if (n % 2 == 0) x else z, b.corner - b.sign * b.profile.knee, if (n % 2 == 0) z else x };
    }
};
var builds = std.atomic.Value(u64).init(0);

pub const Ground = struct {
    cells: [count]Cell,
    corners: [count]u32,
    route_blocked: CellSet,
    route_adjusted: CellSet,
    ladders: std.BoundedArray(Ladder, max_ladders),
    ladder_cells: CellSet,
    water_window: ?Window,
    shape_window: ?Window,
    flat: bool,
    stranded_water: bool,
    lowest: f32,
    highest: f32,
    hx: f32,
    hz: f32,
    // Unique to each build, so a cache of anything drawn from a ground can tell when it is stale.
    serial: u64,
    cover_version: u64,
    cover_rows: [side]u64,
    painted_cover_rows: CoverRows,
    rise_bounds: [rise_tiles * rise_tiles]f32,

    pub fn setCover(g: *Ground, c: usize, cover: Cover, border: Border) void {
        if (g.cells[c].cover == cover and g.cells[c].border == border) return;
        g.cells[c].cover = cover;
        g.cells[c].border = border;
        g.cover_version += 1;
        const j = coords(c)[1];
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
        g.* = source.*;
        g.serial = builds.fetchAdd(1, .monotonic) + 1;
    }

    pub fn buildSurface(g: *Ground, w: *const world.World) void {
        g.buildSurfaceWith(w, true);
    }

    pub fn buildEditorSurface(g: *Ground, w: *const world.World) void {
        g.buildSurfaceWith(w, false);
    }

    fn buildSurfaceWith(g: *Ground, w: *const world.World, comptime sight_bounds: bool) void {
        const grid = &w.terrain;
        g.serial = builds.fetchAdd(1, .monotonic) + 1;
        g.cover_version = 0;
        g.cover_rows = @splat(0);
        g.painted_cover_rows = .initEmpty();
        g.ladders = .{};
        g.hx = w.halfX();
        g.hz = w.halfZ();
        var water_window = Window{ .i0 = side, .i1 = 0, .j0 = side, .j1 = 0 };
        var shape_window = water_window;
        var pond_seeds = CellSet.empty;
        var has_ponds = false;
        const base_levels: [side]i8 = @splat(0);
        const base_water: [side]i8 = @splat(dry);
        const base_cover: [side]Cover = @splat(Cover.base);
        const base_border: [side]Border = @splat(.inherit);
        const base_cells: [side]Cell = @splat(.{});
        for (0..side) |j| {
            const samples = row(&g.cells, j);
            const levels = row(&grid.levels, j);
            const waters = row(&grid.water, j);
            const covers = row(&grid.cover, j);
            const borders = row(&grid.border, j);
            const painted = !std.mem.eql(Cover, covers, &base_cover) or !std.mem.eql(Border, borders, &base_border);
            if (painted) g.painted_cover_rows.set(j);
            if (!painted and std.mem.eql(i8, levels, &base_levels) and std.mem.eql(i8, waters, &base_water)) {
                @memcpy(samples, &base_cells);
                continue;
            }
            for (samples, levels, waters, covers, borders, 0..) |*k, level, stored, cover, border, i| {
                const y = levelRise(level);
                const water = WaterKind.decode(stored);
                const shallow = water == .shallow;
                const bed = bedHeight(y, shallow);
                const surface, const kind = switch (water) {
                    .dry => .{ -std.math.inf(f32), WaterKind.clear },
                    .pond => |pond| surface: {
                        pond_seeds.set(index(i, j));
                        has_ponds = true;
                        break :surface .{ waterRise(pond.level), pond.kind };
                    },
                    .shallow => |kind| .{ y, kind },
                };
                k.* = .{ .y = bed, .water = surface, .wet = surface > bed, .shallow = shallow, .water_kind = kind, .cover = cover, .border = border };
                if (water != .dry) water_window.include(i, j);
                if (bed != 0) shape_window.include(i, j);
            }
        }
        for (w.placements.items) |p| {
            if (p.kind != .ramp) continue;
            const r = Ramp.of(grid, p) orelse continue;
            var it = r.cells();
            while (it.next()) |c| {
                const k = &g.cells[c];
                if (k.shallow) {
                    k.shallow = false;
                    k.water = -std.math.inf(f32);
                }
                k.y = r.rise(center(c));
                k.gx = if (r.axis == .x) r.slope() else 0;
                k.gz = if (r.axis == .z) r.slope() else 0;
                k.wet = k.water > k.low();
                const i, const j = coords(c);
                shape_window.include(i, j);
            }
        }
        g.water_window = if (water_window.isEmpty()) null else water_window;
        g.shape_window = if (shape_window.isEmpty()) null else shape_window;
        g.stranded_water = has_ponds and g.drainLeaks(&pond_seeds);
        g.flat = true;
        g.lowest = 0;
        g.highest = 0;
        // Paint left past a shrunk floor stays in the grid; the floor and the ring its banks read decide the extremes.
        const on_floor = Window.floor(g.hx, g.hz);
        const counted = on_floor.grow(1);
        if (sight_bounds) {
            g.buildSurfaceBounds(counted);
        } else {
            if (g.geometryWindow()) |geometry| {
                const measured = geometry.clip(counted);
                if (!measured.isEmpty()) {
                    for (measured.j0..measured.j1 + 1) |j| {
                        for (row(&g.cells, j)[measured.i0 .. measured.i1 + 1]) |*k| g.measureCell(k);
                    }
                }
            }
            @memset(&g.rise_bounds, std.math.inf(f32));
        }
        for (w.placements.items) |p| {
            if (p.kind != .ladder) continue;
            const site = cliffCells(p, g.hx, g.hz) orelse continue;
            const x, const z = site.midpoint();
            g.ladders.append(.{
                .x = x,
                .z = z,
                .dx = site.dx,
                .dz = site.dz,
                .low = g.cells[site.foot].y,
                .high = g.cells[site.top].y,
                .foot = @intCast(site.foot),
                .top = @intCast(site.top),
            }) catch break;
        }
        g.buildCorners(w.placements.items);
        g.route_blocked = .empty;
        g.route_adjusted = .empty;
        g.ladder_cells = .empty;
        for (g.ladders.slice()) |*ladder| {
            ladder.usable = ladder.high - ladder.low > climb;
            for ([_]Vector3{ ladder.endpoint(.foot), ladder.endpoint(.top) }) |at| {
                if (!g.supportsLanding(at, climb)) ladder.usable = false;
            }
            ladder.terrain_usable = ladder.usable;
            if (ladder.terrain_usable) {
                g.ladder_cells.set(ladder.foot);
                g.ladder_cells.set(ladder.top);
            }
        }
    }

    fn measureCell(g: *Ground, k: *const Cell) void {
        if (k.y != 0 or k.sloped() or k.wet) g.flat = false;
        g.lowest = @min(g.lowest, k.low());
        g.highest = @max(g.highest, k.upperBound());
    }

    fn buildSurfaceBounds(g: *Ground, counted: Window) void {
        var tiles: [rise_tiles * rise_tiles]TileRise = @splat(.{});
        for (0..side) |j| {
            const cells = row(&g.cells, j);
            const row_counted = j >= counted.j0 and j <= counted.j1;
            for (tiles[tileIndex(0, j / rise_tile)..][0..rise_tiles], 0..) |*tile, ti| {
                const first = ti * rise_tile;
                var peak = -std.math.inf(f32);
                for (cells[first..][0..rise_tile], first..) |*k, i| {
                    peak = @max(peak, k.upperBound());
                    if (row_counted and i >= counted.i0 and i <= counted.i1) g.measureCell(k);
                }
                tile.inner = @max(tile.inner, peak);
                tile.west = @max(tile.west, cells[first].upperBound());
                tile.east = @max(tile.east, cells[first + rise_tile - 1].upperBound());
                if (j % rise_tile == 0) tile.north = peak;
                if (j % rise_tile == rise_tile - 1) tile.south = peak;
            }
        }
        g.buildRiseBounds(&tiles);
    }

    pub fn floor(g: *const Ground) world.Floor {
        return .{ .hx = g.hx, .hz = g.hz };
    }

    pub fn geometryWindow(g: *const Ground) ?Window {
        var shape = g.shape_window orelse return g.water_window;
        if (g.water_window) |water| {
            shape.include(water.i0, water.j0);
            shape.include(water.i1, water.j1);
        }
        return shape;
    }

    // Like `mayRiseAbove`, each tile's bound takes the cells around it for faceted corners, and the floor's
    // level past its edge.
    fn buildRiseBounds(g: *Ground, tiles: *const [rise_tiles * rise_tiles]TileRise) void {
        const on_floor = Window.floor(g.hx, g.hz);
        const last = rise_tiles - 1;
        for (0..rise_tiles) |tj| for (0..rise_tiles) |ti| {
            const around = riseWindow(ti, tj);
            const past_edge = around.i0 < on_floor.i0 or around.i1 > on_floor.i1 or around.j0 < on_floor.j0 or around.j1 > on_floor.j1;
            const at = tileIndex(ti, tj);
            var bound = tiles[at].inner;
            if (past_edge) bound = @max(bound, 0);
            if (ti > 0) bound = @max(bound, tiles[at - 1].east);
            if (ti < last) bound = @max(bound, tiles[at + 1].west);
            if (tj > 0) bound = @max(bound, tiles[at - rise_tiles].south);
            if (tj < last) bound = @max(bound, tiles[at + rise_tiles].north);
            for ([_]usize{ around.j0, around.j1 }) |j| for ([_]usize{ around.i0, around.i1 }) |i| {
                const c = index(i, j);
                bound = @max(bound, g.cells[c].upperBound());
            };
            g.rise_bounds[at] = bound;
        };
    }

    fn riseWindow(ti: usize, tj: usize) Window {
        return .{
            .i0 = (ti * rise_tile) -| 1,
            .i1 = @min(side - 1, (ti + 1) * rise_tile),
            .j0 = (tj * rise_tile) -| 1,
            .j1 = @min(side - 1, (tj + 1) * rise_tile),
        };
    }

    // How far along the ray from `origin` the tile holding the point `along` it extends, when nothing in that
    // tile rises above `height`.
    pub fn staysBelowUntil(g: *const Ground, origin: [2]f32, dx: f32, dz: f32, along: f32, height: f32) ?f32 {
        const ti = tileCoord(origin[0] + dx * along) orelse return null;
        const tj = tileCoord(origin[1] + dz * along) orelse return null;
        const at = tileIndex(ti, tj);
        if (g.rise_bounds[at] > height) return null;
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

    pub fn closeLadders(g: *Ground, context: anytype, comptime clearAt: fn (@TypeOf(context), Vector3) bool) bool {
        var changed = false;
        for (g.ladders.slice()) |*ladder| {
            const usable = ladder.terrain_usable and clearAt(context, ladder.endpoint(.foot)) and clearAt(context, ladder.endpoint(.top));
            changed = changed or usable != ladder.usable;
            ladder.usable = usable;
        }
        return changed;
    }

    fn walkableFloor(g: *const Ground) world.Floor {
        return walkableOf(g.floor());
    }

    pub fn prepareRoutes(g: *Ground) void {
        if (g.flat) return;
        const shaped = (g.geometryWindow() orelse return).grow(1);
        const walkable = g.walkableFloor();
        var cells = Window.floor(g.hx, g.hz).cells();
        while (cells.next()) |c| {
            const m = center(c);
            if (g.cells[c].flooded() or !onFloor(c, g.hx, g.hz)) continue;
            if (walkable.contains(m[0], m[1])) {
                const i, const j = coords(c);
                if (i < shaped.i0 or i > shaped.i1 or j < shaped.j0 or j > shaped.j1 or !g.routeObstacles(c)) continue;
            }
            const anchor = g.fitRoutePoint(c, m) orelse {
                g.route_blocked.set(c);
                continue;
            };
            if (!std.meta.eql(anchor, m)) g.route_adjusted.set(c);
        }
    }

    fn sameSurface(a: Cell, b: Cell) bool {
        return !a.sloped() and !b.sloped() and a.y == b.y and a.wet == b.wet and (!a.wet or a.water == b.water);
    }

    fn arm(g: *const Ground, c: usize, dx: isize, dz: isize, across_x: isize, across_z: isize, outer: Cell) Arm {
        const ahead = neighbor(c, dx, dz) orelse return .tight;
        const across = neighbor(ahead, across_x, across_z) orelse return .tight;
        if (!sameSurface(g.cells[c], g.cells[ahead])) return .tight;
        if (sameSurface(g.cells[c], g.cells[across])) return .diagonal;
        return if (sameSurface(outer, g.cells[across])) .long else .tight;
    }

    fn interiorCorners(half_extent: f32) struct { first: usize, end: usize } {
        const cells: usize = @intFromFloat(half_extent / cell);
        return .{ .first = side / 2 - cells + 1, .end = side / 2 + cells };
    }

    const cliff_width = @import("cave.zig").half_width;
    const cliff_reach_squared = cliff_width * cliff_width + cell * cell;
    const cliff_reach = @sqrt(cliff_reach_squared);

    fn protectsCorner(p: world.Placement, i: usize, j: usize) bool {
        const dx = cellEdge(i) - p.x;
        const dz = cellEdge(j) - p.z;
        return dx * dx + dz * dz <= cliff_reach_squared;
    }

    fn cliffAttachmentCorners(placements: []const world.Placement) CellSet {
        var protected = CellSet.empty;
        for (placements) |p| {
            if (!p.kind.cliff()) continue;
            var corners_ = Window.around(p.x, p.z, cliff_reach, cliff_reach).cells();
            while (corners_.next()) |c| {
                const i, const j = coords(c);
                if (protectsCorner(p, i, j)) protected.set(c);
            }
        }
        return protected;
    }

    fn junctionCells(i: usize, j: usize) [turns.len]usize {
        var around: [turns.len]usize = undefined;
        for (turns, &around) |d, *c| c.* = index(i - @intFromBool(d[0] > 0), j - @intFromBool(d[1] > 0));
        return around;
    }

    fn junctionVariation(i: usize, j: usize) usize {
        const x = i -% legacy_pad;
        const z = j -% legacy_pad;
        return ((x *% 73) ^ (z *% 151) ^ (x *% z)) % variations;
    }

    const CliffCorners = struct {
        const span: usize = @as(usize, @intFromFloat(@ceil(2 * cliff_reach / cell))) + 1;
        original: std.BoundedArray(struct { cell_index: usize, corners: u32 }, span * span * turns.len) = .{},

        pub fn restore(edit: *const CliffCorners, g: *Ground) void {
            var i = edit.original.len;
            while (i > 0) {
                i -= 1;
                const old = edit.original.constSlice()[i];
                g.corners[old.cell_index] = old.corners;
            }
        }
    };

    fn cornerWindow(g: *const Ground) Window {
        const columns = interiorCorners(g.hx);
        const rows = interiorCorners(g.hz);
        return .{ .i0 = columns.first, .i1 = columns.end - 1, .j0 = rows.first, .j1 = rows.end - 1 };
    }

    pub fn protectCliff(g: *Ground, p: world.Placement) CliffCorners {
        var edit = CliffCorners{};
        if (g.flat) return edit;
        var corners_ = Window.around(p.x, p.z, cliff_reach, cliff_reach).clip(g.cornerWindow()).cells();
        while (corners_.next()) |c| {
            const i, const j = coords(c);
            if (!protectsCorner(p, i, j)) continue;
            const around = junctionCells(i, j);
            var bent = false;
            for (around, 0..) |a, n| {
                const bits = corner_mask << @as(u5, @intCast(n * corner_bits));
                if (g.corners[a] & bits == 0) continue;
                bent = true;
                break;
            }
            if (!bent) continue;
            for (around, 0..) |a, n| {
                edit.original.appendAssumeCapacity(.{ .cell_index = a, .corners = g.corners[a] });
                g.corners[a] &= ~(corner_mask << @as(u5, @intCast(n * corner_bits)));
            }
            g.bendJunction(around, junctionVariation(i, j), false);
        }
        return edit;
    }

    fn buildCorners(g: *Ground, placements: []const world.Placement) void {
        @memset(&g.corners, 0);
        if (g.flat) return;
        const shaped = g.geometryWindow() orelse return;
        const candidates = (Window{ .i0 = shaped.i0, .i1 = shaped.i1 + 1, .j0 = shaped.j0, .j1 = shaped.j1 + 1 }).clip(g.cornerWindow());
        if (candidates.isEmpty()) return;
        const protected = cliffAttachmentCorners(placements);
        var ladder_corners = CellSet.empty;
        for (g.ladders.constSlice()) |l| for ([_]usize{ l.foot, l.top }) |endpoint| {
            const i, const j = coords(endpoint);
            var corners_ = (Window{ .i0 = i, .i1 = i + 1, .j0 = j, .j1 = j + 1 }).clip(candidates).cells();
            while (corners_.next()) |corner| ladder_corners.set(corner);
        };
        for (candidates.j0..candidates.j1 + 1) |j| for (candidates.i0..candidates.i1 + 1) |i| {
            const corner = index(i, j);
            if (ladder_corners.isSet(corner)) continue;
            const around = junctionCells(i, j);
            const first = g.cells[around[0]];
            if (sameSurface(first, g.cells[around[1]]) and sameSurface(first, g.cells[around[2]]) and sameSurface(first, g.cells[around[3]])) continue;
            g.bendJunction(around, junctionVariation(i, j), !protected.isSet(corner));
        };
    }

    fn setBend(g: *Ground, c: usize, n: usize, profile: usize) void {
        const code: u32 = @intCast(1 + profile);
        g.corners[c] |= code << @intCast(n * corner_bits);
    }

    fn bendJunction(g: *Ground, around: [4]usize, variation: usize, can_round: bool) void {
        const round_dry = can_round and for (around) |c| {
            if (g.cells[c].wet or g.cells[c].sloped()) break false;
        } else true;
        var rounded = false;
        var terrace: ?struct { n: usize, y: f32, outside: Axis } = null;
        for (around, turns, 0..) |c, d, n| {
            const core = g.cells[c];
            const x_cell = around[n ^ 3];
            const z_cell = around[n ^ 1];
            const across_x = g.cells[x_cell];
            const across_z = g.cells[z_cell];
            if (core.sloped() or sameSurface(core, across_x) or sameSurface(core, across_z)) continue;
            if (!sameSurface(across_x, across_z)) {
                const crest = core.y > @max(across_x.y, across_z.y);
                if (round_dry and (crest or core.y < @min(across_x.y, across_z.y)) and
                    (terrace == null or core.y > terrace.?.y))
                {
                    const dx = @abs(core.y - across_x.y);
                    const dz = @abs(core.y - across_z.y);
                    terrace = .{ .n = n, .y = core.y, .outside = if (dx < dz) .x else .z };
                }
                continue;
            }
            const diagonal = g.cells[around[(n + 2) % 4]];
            const round_corner = can_round and !core.wet and !across_x.wet and !diagonal.sloped();
            if (!sameSurface(across_x, diagonal)) {
                if (sameSurface(core, diagonal)) {
                    if (if (core.wet != across_x.wet) !core.wet else core.y < across_x.y) continue;
                } else if (!round_corner) continue;
            }
            const x_arm = g.arm(c, -d[0], 0, 0, d[1], across_x);
            const z_arm = g.arm(c, 0, -d[1], d[0], 0, across_x);
            g.setBend(c, n, profileIndex(x_arm, z_arm, variation, round_corner));
            rounded = true;
        }
        if (!rounded) if (terrace) |t| {
            const profile = if (t.outside == .x) profileIndex(.tight, .tight, variation, true) else z_profile_start + variation;
            g.setBend(around[t.n], t.n, profile);
        };
    }

    pub fn bend(g: *const Ground, c: usize, n: usize) ?Bend {
        const code = (g.corners[c] >> @intCast(n * corner_bits)) & corner_mask;
        if (code == 0) return null;
        const profile = code - 1;
        const dx, const dz = turns[n];
        const outside = if (profile < z_profile_start) neighbor(c, dx, 0).? else neighbor(c, 0, dz).?;
        return .{ .corner = cornerOf(c, n), .sign = turnSign(n), .profile = profiles[profile], .outside = outside };
    }

    pub fn surfaceCell(g: *const Ground, x: f32, z: f32) ?usize {
        const c = floorCell(x, z, g.hx, g.hz) orelse return null;
        return g.bentCell(c, .{ x, z });
    }

    fn bentCell(g: *const Ground, c: usize, at: Point) usize {
        if (g.corners[c] != 0) for (0..turns.len) |n| {
            const b = g.bend(c, n) orelse continue;
            if (b.profile.clipped((b.corner - at) * b.sign)) return b.outside;
        };
        return c;
    }

    // Water stands only where ground holds it on every side; a body that runs off dries whole.
    fn drainLeaks(g: *Ground, seeds: *const CellSet) bool {
        var s = Spread{};
        var cells = seeds.bits.iterator(.{});
        var stranded = false;
        while (cells.next()) |c| {
            if (s.seen.isSet(c)) continue;
            const k = g.cells[c];
            if (!k.wet) {
                stranded = true;
                continue;
            }
            s.run(g, c, k.water, true);
            if (!s.leaked) continue;
            stranded = true;
            for (s.body()) |b| {
                g.cells[b].wet = false;
                g.cells[b].water = -std.math.inf(f32);
            }
        }
        return stranded;
    }

    // Fills the basin under `at` to the highest level its rim holds; false when none holds.
    pub fn fill(g: *const Ground, grid: *Grid, at: usize) bool {
        return g.fillAbove(grid, at, g.cells[at].y, .clear, .brim);
    }

    pub fn fillAt(g: *const Ground, grid: *Grid, x: f32, z: f32, kind: WaterKind) bool {
        const c = g.surfaceCell(x, z) orelse return false;
        const water = WaterKind.decode(grid.water[c]);
        if (water == .shallow) return false;
        const k = g.cells[c];
        const height = k.at(c, x, z);
        const surface = Sample{ .k = k, .y = height };
        if (water == .pond and surface.submerged()) {
            if (k.water_kind == kind) return true;
            var s = Spread{};
            s.run(g, c, k.water, true);
            const value = kind.store(water.pond.level);
            for (s.body()) |b| grid.water[b] = value;
            return true;
        }
        return g.fillAbove(grid, c, height, kind, .lowest);
    }

    fn fillAbove(g: *const Ground, grid: *Grid, at: usize, height: f32, kind: WaterKind, comptime limit: enum { lowest, brim }) bool {
        if (WaterKind.isShallow(grid.water[at])) return false;
        var s = Spread{};
        var best: ?i8 = null;
        var level = min_level;
        while (level <= max_level) : (level += 1) {
            const surface = waterRise(level);
            if (height >= surface) continue;
            s.run(g, at, surface, false);
            if (s.leaked) break;
            best = level;
            if (limit == .lowest) break;
        }
        const chosen = best orelse return false;
        if (limit == .brim) s.run(g, at, waterRise(chosen), false);
        for (s.body()) |c| grid.water[c] = kind.store(chosen);
        return true;
    }

    pub fn drain(g: *const Ground, grid: *Grid, at: usize) bool {
        const k = g.cells[at];
        if (!k.flooded()) return false;
        var s = Spread{};
        s.run(g, at, k.water, true);
        for (s.body()) |c| grid.water[c] = dry;
        return true;
    }

    const Sample = struct {
        k: Cell,
        y: f32,

        fn submerged(s: Sample) bool {
            return s.k.wet and s.y < s.k.water;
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
        const c = g.bentCell(base, point);
        const k = g.cells[c];
        return .{ .k = k, .y = k.at(c, point[0], point[1]) };
    }

    pub fn rise(g: *const Ground, x: f32, z: f32) f32 {
        return (g.sample(x, z) orelse return 0).y;
    }

    pub fn startPosition(g: *const Ground, start: world.Start) Vector3 {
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
        if (@reduce(.And, from == to)) return g.sampleInCell(first, from).submerged();
        const last = floorCell(to[0], to[1], g.hx, g.hz) orelse return false;
        if (first == last and g.corners[first] == 0) return g.submergedInCell(first, from, to);
        if (!g.sampleInCell(first, from).submerged() or !g.sampleInCell(last, to).submerged()) return false;
        const delta = to - from;
        var i, var j = coords(first);
        var at = from;
        var fraction: f32 = 0;
        while (true) {
            const x = segmentCellExit(from[0], delta[0], i);
            const z = segmentCellExit(from[1], delta[1], j);
            const end = @min(1, x, z);
            const next = if (end == 1) to else from + delta * @as(Point, @splat(end));
            if (end > fraction and !g.submergedInCell(index(i, j), at, next)) return false;
            if (end == 1) return true;
            if (!g.wet(next[0], next[1])) return false;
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

    fn submergedInCell(g: *const Ground, c: usize, from: Point, to: Point) bool {
        if (g.corners[c] == 0) {
            const k = g.cells[c];
            return k.wet and (if (k.sloped()) @max(k.at(c, from[0], from[1]), k.at(c, to[0], to[1])) else k.y) < k.water;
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
            const surface = g.bentCell(c, mid);
            if (!g.cells[surface].wet) return false;
        }
        return true;
    }

    fn fitRoutePoint(g: *const Ground, c: usize, m: [2]f32) ?[2]f32 {
        var x = m[0];
        var z = m[1];
        const walkable = g.walkableFloor();
        walkable.clamp(&x, &z);
        const height = g.rise(x, z);
        if (!g.push(&x, &z, body_clearance, height + climb)) return null;
        const settled = g.rise(x, z);
        if (!walkable.contains(x, z) or cellAt(x, z) != c or @abs(settled - height) > stride_reach) return null;
        if (settled < height and !g.fitsBody(x, z, settled)) return null;
        return .{ x, z };
    }

    fn routeObstacles(g: *const Ground, c: usize) bool {
        const i, const j = coords(c);
        const limit = g.cells[c].y + climb;
        for (j -| 1..@min(side, j + 2)) |z| {
            for (row(&g.cells, z)[i -| 1..@min(side, i + 2)]) |k| {
                if (k.flooded() or k.upperBound() > limit) return true;
            }
        }
        return false;
    }

    pub fn routePoint(g: *const Ground, c: usize) [2]f32 {
        const m = center(c);
        return if (g.route_adjusted.isSet(c)) g.fitRoutePoint(c, m).? else m;
    }

    // Its lift carries the ground under it, so geometry, gameplay and the editor all stand it there.
    pub fn seat(g: *const Ground, p: world.Placement) world.Placement {
        var out = p;
        if (g.sample(p.x, p.z)) |s| {
            out.lift += if (p.kind == .fireflies) s.top() else if (p.kind.floating()) @max(s.y, s.top() - @import("wreck.zig").draft(p.kind) * p.scale) else s.y;
        }
        return out;
    }

    fn clippedCell(k: Cell, c: usize, height: f32, comptime below: bool) ?Rect {
        const m = center(c);
        var r = Rect{ .x0 = m[0] - cell / 2, .x1 = m[0] + cell / 2, .z0 = m[1] - cell / 2, .z1 = m[1] + cell / 2 };
        if (!k.sloped()) return if (if (below) k.y < height else k.y > height) r else null;
        if (k.gx != 0) {
            const cut = m[0] + (height - k.y) / k.gx;
            if ((k.gx > 0) != below) r.x0 = @max(r.x0, cut) else r.x1 = @min(r.x1, cut);
        } else {
            const cut = m[1] + (height - k.y) / k.gz;
            if ((k.gz > 0) != below) r.z0 = @max(r.z0, cut) else r.z1 = @min(r.z1, cut);
        }
        return if (r.x0 < r.x1 and r.z0 < r.z1) r else null;
    }

    pub fn push(g: *const Ground, x: *f32, z: *f32, radius: f32, above: f32) bool {
        if (g.flat) return true;
        for (0..3) |_| {
            var touched = false;
            const win = Window.around(x.*, z.*, radius, radius);
            var cells = win.cells();
            while (cells.next()) |c| {
                if (g.contact(c, x, z, radius, above, .walk)) touched = true;
            }
            if (!touched) return true;
        }
        return false;
    }

    pub fn clear(g: *const Ground, x: f32, z: f32, radius: f32, above: f32) bool {
        return g.clearCircle(x, z, radius, above, .walk);
    }

    pub fn fitsBody(g: *const Ground, x: f32, z: f32, y: f32) bool {
        return g.fitsBodyWithRadius(x, z, y, actor_radius);
    }

    pub fn supportsLanding(g: *const Ground, at: Vector3, rise_tolerance: f32) bool {
        return g.walkableFloor().contains(at.x, at.z) and @abs(g.rise(at.x, at.z) - at.y) <= rise_tolerance and
            g.fitsBody(at.x, at.z, at.y);
    }

    pub fn fitsBodyWithRadius(g: *const Ground, x: f32, z: f32, y: f32, radius: f32) bool {
        return g.clear(x, z, radius - touch_eps, y + climb);
    }

    pub fn clearsAboveWithRadius(g: *const Ground, x: f32, z: f32, y: f32, radius: f32) bool {
        return g.clearCircle(x, z, radius - touch_eps, y + climb, .above);
    }

    pub fn supportsStain(g: *const Ground, x: f32, z: f32, radius: f32, height: f32) bool {
        return g.clearCircle(x, z, radius, height - 0.01, .below) and g.clearCircle(x, z, radius, height + 0.01, .above);
    }

    const ContactMode = enum { walk, below, above };

    fn clearCircle(g: *const Ground, x: f32, z: f32, radius: f32, height: f32, comptime mode: ContactMode) bool {
        if (g.flat) return true;
        const win = Window.around(x, z, radius, radius);
        var cells = win.cells();
        while (cells.next()) |c| {
            var px = x;
            var pz = z;
            if (g.contact(c, &px, &pz, radius, height, mode)) return false;
        }
        return true;
    }

    fn contact(g: *const Ground, c: usize, x: *f32, z: *f32, radius: f32, height: f32, comptime mode: ContactMode) bool {
        const k = g.cells[c];
        if (mode == .walk and k.flooded() and k.sloped()) {
            if (clippedCell(k, c, k.water, true)) |flooded| {
                if (pushOut(x, z, radius, flooded)) return true;
            }
        }
        const limit = if (mode == .walk and k.flooded() and !k.sloped()) -std.math.inf(f32) else height;
        const rect = clippedCell(k, c, limit, mode == .below);
        if (g.corners[c] == 0) return pushOut(x, z, radius, rect orelse return false);
        var rim: std.BoundedArray(Point, max_rim_points) = .{};
        for (0..turns.len) |n| {
            if (g.bend(c, n)) |b| {
                const outer = g.cells[b.outside];
                const outer_contact = switch (mode) {
                    .walk => outer.flooded() or outer.y > height,
                    .below => outer.y < height,
                    .above => outer.y > height,
                };
                if ((rect != null) != outer_contact) {
                    var points = b.points(n);
                    if (rect != null) {
                        rim.appendSliceAssumeCapacity(&points);
                    } else {
                        std.mem.reverse(Point, &points);
                        if (polygonContact(x, z, radius, &([1]Point{b.corner} ++ points))) return true;
                    }
                    continue;
                }
            }
            rim.appendAssumeCapacity(cornerOf(c, n));
        }
        return rect != null and polygonContact(x, z, radius, rim.constSlice());
    }

    pub fn overlooks(g: *const Ground, from: [2]f32, to: [2]f32, eye_height: f32) bool {
        const height = g.occludableEye(eye_height) orelse return true;
        var line = March.init(from, to);
        while (line.next()) |p| if (g.rise(p[0], p[1]) > height) return false;
        return true;
    }

    pub fn departs(g: *const Ground, c: usize, height: f32) bool {
        const k = g.cells[c];
        return k.low() < height - stride_reach or k.upperBound() > height + stride_reach;
    }

    pub fn footingChanges(g: *const Ground, previous: *const Ground, max_cells: usize) ?Window {
        if (g.lowest != previous.lowest or g.highest != previous.highest) return null;
        var changed = Window{ .i0 = side, .i1 = 0, .j0 = side, .j1 = 0 };
        var shape = g.shape_window orelse previous.shape_window orelse return changed;
        if (previous.shape_window) |before| {
            shape.include(before.i0, before.j0);
            shape.include(before.i1, before.j1);
        }
        if (shape.cellCount() > max_cells) return null;
        for (shape.j0..shape.j1 + 1) |j| {
            const current = row(&g.cells, j)[shape.i0 .. shape.i1 + 1];
            const old = row(&previous.cells, j)[shape.i0 .. shape.i1 + 1];
            for (current, old, shape.i0..) |*cell_now, *cell_before, i| {
                if (cell_now.y != cell_before.y or cell_now.gx != cell_before.gx or cell_now.gz != cell_before.gz) changed.include(i, j);
            }
        }
        return changed;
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
        const bounds = &g.rise_bounds;
        for (win.j0 / rise_tile..win.j1 / rise_tile + 1) |tj| for (win.i0 / rise_tile..win.i1 / rise_tile + 1) |ti| {
            if (bounds[tileIndex(ti, tj)] <= height) continue;
            const first_col = @max(win.i0, ti * rise_tile);
            const end_col = @min(win.i1 + 1, (ti + 1) * rise_tile);
            const first_row = @max(win.j0, tj * rise_tile);
            const end_row = @min(win.j1 + 1, (tj + 1) * rise_tile);
            for (first_row..end_row) |j| {
                for (row(&g.cells, j)[first_col..end_col]) |*k| if (k.upperBound() > height) return true;
            }
        };
        return false;
    }

    // A walker starting at `a.y` can follow the straight line to `b` without a steep rise or deep water.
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

// Samples a straight line every `march_step`, excluding its start and ending on `to`.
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

// Pushes a circle out of a polygon whose points run clockwise in the x/z plane, like `turns`.
pub fn polygonContact(x: *f32, z: *f32, radius: f32, points: []const Point) bool {
    const p = Point{ x.*, z.* };
    var nearest: f32 = std.math.inf(f32);
    var delta: Point = undefined;
    var outward: Point = undefined;
    var inside = false;
    var a = points[points.len - 1];
    for (points) |b| {
        const edge = b - a;
        const len2 = @reduce(.Add, edge * edge);
        if (len2 == 0) continue;
        const ap = p - a;
        if ((a[1] > z.*) != (b[1] > z.*) and x.* < a[0] + edge[0] * ap[1] / edge[1]) inside = !inside;
        const t = std.math.clamp(@reduce(.Add, ap * edge) / len2, 0, 1);
        const v = ap - edge * @as(Point, @splat(t));
        const d2 = @reduce(.Add, v * v);
        if (d2 < nearest) {
            nearest = d2;
            delta = v;
            outward = .{ -edge[1], edge[0] };
        }
        a = b;
    }
    if (!inside and nearest >= radius * radius) return false;
    const distance = @sqrt(nearest);
    const normal = if (distance > 0) delta / @as(Point, @splat(if (inside) -distance else distance)) else outward / @as(Point, @splat(@sqrt(@reduce(.Add, outward * outward))));
    const push = normal * @as(Point, @splat(if (inside) radius + distance else radius - distance));
    x.* += push[0];
    z.* += push[1];
    return true;
}

pub fn pushOut(x: *f32, z: *f32, radius: f32, r: Rect) bool {
    const qx = std.math.clamp(x.*, r.x0, r.x1);
    const qz = std.math.clamp(z.*, r.z0, r.z1);
    if (qx == x.* and qz == z.*) {
        const faces = [4]f32{ x.* - r.x0, r.x1 - x.*, z.* - r.z0, r.z1 - z.* };
        const i = std.mem.indexOfMin(f32, &faces);
        switch (i) {
            0 => x.* = r.x0 - radius,
            1 => x.* = r.x1 + radius,
            2 => z.* = r.z0 - radius,
            else => z.* = r.z1 + radius,
        }
        return true;
    }
    return pushFrom(x, z, qx, qz, radius);
}

// The fewest grid steps between two cells, in the step costs `Paths` uses.
pub fn gridDistance(a: usize, b: usize) f32 {
    const p = coords(a);
    const q = coords(b);
    const di: f32 = @floatFromInt(@max(p[0], q[0]) - @min(p[0], q[0]));
    const dj: f32 = @floatFromInt(@max(p[1], q[1]) - @min(p[1], q[1]));
    return @max(di, dj) + (std.math.sqrt2 - 1) * @min(di, dj);
}

// Shortest walks to one goal cell over the floor: strides up to `climb`, any drop, and ladders for those
// that take them. `next` steps toward the goal and `via` names the ladder that step climbs.
// A search expands from the goal toward the cell last queried, only as far as the queries so far have needed.
pub const Paths = struct {
    dist: [count]f32 = undefined,
    next: [count]CellId = undefined,
    via: [count]LadderId = undefined,
    frontier: std.PriorityQueue(Item, void, Item.order) = .init(std.heap.page_allocator, {}),
    touched: ?std.ArrayList(CellId) = null,
    ground: *const Ground = undefined,
    ladders: bool = false,
    toward: ?usize = null,
    // Cells whose `dist` no later expansion can lower.
    final: CellSet = .empty,

    pub fn deinit(paths: *Paths) void {
        paths.frontier.deinit();
        if (paths.touched) |*t| t.deinit();
    }

    const Item = struct {
        c: CellId,
        d: f32,
        f: f32,

        // Deeper cells first among equal estimates, so open ground runs straight at the target.
        fn order(_: void, a: Item, b: Item) std.math.Order {
            return switch (std.math.order(a.f, b.f)) {
                .eq => std.math.order(b.d, a.d),
                else => |o| o,
            };
        }

        fn before(a: Item, b: Item) bool {
            return order({}, a, b) == .lt;
        }

        fn heapify(items: []Item) void {
            var i = items.len / 2;
            while (i > 0) {
                i -= 1;
                var at = i;
                while (true) {
                    var least = at;
                    for ([_]usize{ 2 * at + 1, 2 * at + 2 }) |child| {
                        if (child < items.len and before(items[child], items[least])) least = child;
                    }
                    if (least == at) break;
                    std.mem.swap(Item, &items[at], &items[least]);
                    at = least;
                }
            }
        }
    };

    // Octile distance to the target. Ladder ends are grid neighbours and a rung costs more than a step,
    // so it never overestimates and every expanded cell keeps its shortest distance whatever the target.
    fn estimate(paths: *const Paths, c: usize) f32 {
        return gridDistance(c, paths.toward orelse return 0);
    }

    fn aim(paths: *Paths, target: ?usize) void {
        if (paths.toward == target) return;
        paths.toward = target;
        var kept: usize = 0;
        for (paths.frontier.items) |item| {
            if (item.d > paths.dist[item.c]) continue;
            paths.frontier.items[kept] = .{ .c = item.c, .d = item.d, .f = item.d + paths.estimate(item.c) };
            kept += 1;
        }
        paths.frontier.items.len = kept;
        Item.heapify(paths.frontier.items);
    }

    fn open(g: *const Ground, c: usize) bool {
        return onFloor(c, g.hx, g.hz) and !g.cells[c].flooded() and !g.route_blocked.isSet(c);
    }

    // A body can stand over the dry strip of a closed ramp cell: it routes from the open neighbour level with it.
    pub fn cellOf(g: *const Ground, p: [3]f32) ?usize {
        const c = cellAt(p[0], p[2]) orelse return null;
        if (open(g, c)) return c;
        var best = c;
        var nearest = std.math.inf(f32);
        for (0..grid_moves) |k| {
            const di, const dj = gridMove(k) orelse continue;
            const b = neighbor(c, di, dj) orelse continue;
            if (!open(g, b) or @abs(g.cells[b].at(b, p[0], p[2]) - p[1]) > stride_reach) continue;
            const m = center(b);
            const d = (m[0] - p[0]) * (m[0] - p[0]) + (m[1] - p[2]) * (m[1] - p[2]);
            if (d < nearest) {
                nearest = d;
                best = b;
            }
        }
        return best;
    }

    fn stride(g: *const Ground, a: usize, b: usize) bool {
        const ma = center(a);
        const mb = center(b);
        const x = (ma[0] + mb[0]) / 2;
        const z = (ma[1] + mb[1]) / 2;
        return g.cells[b].at(b, x, z) <= g.cells[a].at(a, x, z) + stride_reach;
    }

    const grid_moves = 9;

    fn gridMove(k: usize) ?[2]isize {
        const di = @as(isize, @intCast(k % 3)) - 1;
        const dj = @as(isize, @intCast(k / 3)) - 1;
        return if (di == 0 and dj == 0) null else .{ di, dj };
    }

    fn rung(g: *const Ground, l: Ladder, c: usize) ?usize {
        if (!l.usable) return null;
        const other = if (c == l.top) l.foot else if (c == l.foot) l.top else return null;
        return if (open(g, other)) other else null;
    }

    fn move(g: *const Ground, a: usize, di: isize, dj: isize) ?usize {
        const b = neighbor(a, di, dj) orelse return null;
        return if (open(g, b) and canMoveBetween(g, a, b, di, dj)) b else null;
    }

    fn canMoveBetween(g: *const Ground, a: usize, b: usize, di: isize, dj: isize) bool {
        if (!stride(g, a, b)) return false;
        if (di != 0 and dj != 0) {
            if (move(g, a, di, 0) == null or move(g, a, 0, dj) == null) return false;
            if ((g.corners[a] != 0 and g.bend(a, turnOf(di, dj)) != null) or
                (g.corners[b] != 0 and g.bend(b, turnOf(-di, -dj)) != null))
            {
                const from = g.routePoint(a);
                if (!g.direct(.{ from[0], g.rise(from[0], from[1]), from[1] }, g.routePoint(b))) return false;
            }
        }
        return true;
    }

    pub fn start(paths: *Paths, g: *const Ground, goal: usize, ladders: bool) error{OutOfMemory}!void {
        paths.ground = g;
        paths.ladders = ladders;
        if (paths.touched) |*t| {
            for (t.items) |c| {
                paths.dist[c] = std.math.inf(f32);
                paths.via[c] = -1;
            }
            t.clearRetainingCapacity();
        } else {
            @memset(&paths.dist, std.math.inf(f32));
            @memset(&paths.via, -1);
            paths.touched = .init(std.heap.page_allocator);
        }
        try paths.touched.?.append(@intCast(goal));
        paths.dist[goal] = 0;
        paths.next[goal] = @intCast(goal);
        paths.frontier.clearRetainingCapacity();
        paths.toward = null;
        paths.final = .empty;
        try paths.frontier.add(.{ .c = @intCast(goal), .d = 0, .f = 0 });
    }

    pub fn build(paths: *Paths, g: *const Ground, goal: usize, ladders: bool) error{OutOfMemory}!void {
        try paths.start(g, goal, ladders);
        _ = try paths.settle(null, null);
    }

    // Makes `dist`, `next` and `via` final along `c`'s route, spending one of `spare` per expanded cell.
    // False when it runs out first; the search keeps its progress for the next call.
    pub fn reach(paths: *Paths, c: usize, spare: ?*usize) error{OutOfMemory}!bool {
        if (paths.final.isSet(c)) return true;
        const top = paths.frontier.peek() orelse return true;
        if (spare) |budget| {
            if (budget.* == 0 and std.math.isInf(paths.dist[c]) and top.d <= paths.dist[top.c]) return false;
        }
        paths.aim(c);
        if (!try paths.settle(c, spare)) return false;
        paths.final.set(c);
        return true;
    }

    fn settle(paths: *Paths, until: ?usize, spare: ?*usize) error{OutOfMemory}!bool {
        const g = paths.ground;
        while (paths.frontier.peek()) |top| {
            if (until) |c| if (top.f >= paths.dist[c]) break;
            if (spare) |s| if (s.* == 0) return false;
            const item = paths.frontier.remove();
            const b: usize = item.c;
            if (item.d > paths.dist[b]) continue;
            if (spare) |s| s.* -= 1;
            paths.final.set(b);
            if (open(g, b)) {
                for (0..grid_moves) |k| {
                    const di, const dj = gridMove(k) orelse continue;
                    const a = neighbor(b, di, dj) orelse continue;
                    if (paths.final.isSet(a) or !open(g, a)) continue;
                    if (!canMoveBetween(g, a, b, -di, -dj)) continue;
                    const cost: f32 = if (di != 0 and dj != 0) std.math.sqrt2 else 1;
                    try paths.relax(a, b, item.d + cost, -1);
                }
            }
            if (!paths.ladders or !g.ladder_cells.isSet(b)) continue;
            for (g.ladders.constSlice(), 0..) |l, n| {
                const a = rung(g, l, b) orelse continue;
                if (paths.final.isSet(a)) continue;
                try paths.relax(a, b, item.d + 2 + (l.high - l.low) / climb_speed, @intCast(n));
            }
        }
        return true;
    }

    fn relax(paths: *Paths, a: usize, b: usize, d: f32, via: LadderId) error{OutOfMemory}!void {
        if (d >= paths.dist[a]) return;
        if (std.math.isInf(paths.dist[a])) try paths.touched.?.append(@intCast(a));
        paths.dist[a] = d;
        paths.next[a] = @intCast(b);
        paths.via[a] = via;
        try paths.frontier.add(.{ .c = @intCast(a), .d = d, .f = d + paths.estimate(a) });
    }
};

// Regions of open cells that walk to one another both ways, over the same moves as `Paths`, and the
// one-way moves between regions, so whether a cell has a route to a goal needs no search.
pub const Regions = struct {
    of: [count]CellId = undefined,
    rank: [count]CellId = undefined,
    low: [count]CellId = undefined,
    held: [count]CellId = undefined,
    calls: [count]Call = undefined,
    ladders: bool = false,
    // Region pairs as `into << 32 | from`, sorted; `into_first[r]` is where moves into `r` start.
    links: std.ArrayListUnmanaged(u64) = .{},
    into_first: std.ArrayListUnmanaged(u32) = .{},
    reaching: std.DynamicBitSetUnmanaged = .{},
    target: ?Target = null,
    walk: ?Walk = null,

    const Walk = struct { root: usize = 0, top: usize = 0, held: usize = 0, next_rank: u32 = 1, regions: u32 = 0, paid: usize = 0 };
    const Target = union(enum) { region: CellId, closed: usize };
    const Call = struct { c: CellId, edge: u8 };
    comptime {
        std.debug.assert(Paths.grid_moves + max_ladders <= std.math.maxInt(u8));
    }
    pub const none = std.math.maxInt(CellId);
    const grid_moves = Paths.grid_moves;
    const gpa = std.heap.page_allocator;

    pub fn deinit(r: *Regions) void {
        r.links.deinit(gpa);
        r.into_first.deinit(gpa);
        r.reaching.deinit(gpa);
    }

    pub fn reaches(r: *Regions, g: *const Ground, start: usize, goal: usize) bool {
        if (start == goal) return true;
        const from = r.of[start];
        if (from == none) return false;
        const target: Target = if (r.of[goal] != none) .{ .region = r.of[goal] } else .{ .closed = goal };
        if (r.target == null or !std.meta.eql(r.target.?, target)) r.gather(g, target);
        return r.reaching.isSet(from);
    }

    // Marks every region with a walk into the target, back along the one-way moves from it.
    fn gather(r: *Regions, g: *const Ground, target: Target) void {
        r.target = target;
        r.reaching.unsetAll();
        var stack: usize = 0;
        switch (target) {
            .region => |region| r.mark(region, &stack),
            // Nothing steps onto a closed cell, but a ladder still lands on it.
            .closed => |goal| if (r.ladders) for (g.ladders.constSlice()) |l| {
                const a = Paths.rung(g, l, goal) orelse continue;
                if (r.of[a] != none) r.mark(r.of[a], &stack);
            },
        }
        const links = r.links.items;
        while (stack > 0) {
            stack -= 1;
            const into = r.held[stack];
            for (links[r.into_first.items[into]..r.into_first.items[into + 1]]) |l| r.mark(@truncate(l), &stack);
        }
    }

    fn link(into: CellId, from: usize) u64 {
        return @as(u64, into) << 32 | @as(u64, from);
    }

    fn mark(r: *Regions, region: CellId, stack: *usize) void {
        if (r.reaching.isSet(region)) return;
        r.reaching.set(region);
        r.held[stack.*] = region;
        stack.* += 1;
    }

    fn edge(g: *const Ground, a: usize, k: usize) ?usize {
        if (k < grid_moves) {
            const di, const dj = Paths.gridMove(k) orelse return null;
            return Paths.move(g, a, di, dj);
        }
        return Paths.rung(g, g.ladders.constSlice()[k - grid_moves], a);
    }

    pub fn build(r: *Regions, g: *const Ground, ladders: bool) error{OutOfMemory}!void {
        r.begin(ladders);
        _ = try r.advance(g, null);
    }

    pub fn begin(r: *Regions, ladders: bool) void {
        @memset(&r.rank, 0);
        @memset(&r.of, none);
        r.ladders = ladders;
        r.target = null;
        r.links.clearRetainingCapacity();
        r.walk = .{};
    }

    // Tarjan's strongly connected components, iterative so the walk needs no call stack. It spends one of
    // `spare` per cell's worth of moves it tries, as one `Paths` expansion does, and resumes where it stopped;
    // true once every region is known. A move into a region already closed crosses between regions; it is
    // kept by its cell until that cell has a region.
    pub fn advance(r: *Regions, g: *const Ground, spare: ?*usize) error{OutOfMemory}!bool {
        const w = if (r.walk) |*w| w else return true;
        const span = grid_moves + if (r.ladders) g.ladders.len else 0;
        while (w.root < count) {
            if (w.top == 0) {
                if (r.rank[w.root] != 0 or !Paths.open(g, w.root)) {
                    w.root += 1;
                    continue;
                }
                r.enter(w.root, w);
            }
            while (w.top > 0) {
                const call = &r.calls[w.top - 1];
                const a: usize = call.c;
                if (call.edge < span) {
                    if (w.paid == 0) {
                        if (!spend(spare)) return false;
                        w.paid = span;
                    }
                    if (call.edge >= grid_moves and !g.ladder_cells.isSet(a)) {
                        const skipped = @min(w.paid, span - call.edge);
                        w.paid -= skipped;
                        call.edge += @intCast(skipped);
                        continue;
                    }
                    w.paid -= 1;
                    const k = call.edge;
                    call.edge += 1;
                    const b = edge(g, a, k) orelse continue;
                    if (r.rank[b] == 0) {
                        r.enter(b, w);
                    } else if (r.of[b] == none) {
                        r.low[a] = @min(r.low[a], r.rank[b]);
                    } else try r.links.append(gpa, link(r.of[b], a));
                    continue;
                }
                w.top -= 1;
                if (r.low[a] == r.rank[a]) {
                    while (true) {
                        w.held -= 1;
                        const m = r.held[w.held];
                        r.of[m] = w.regions;
                        if (m == a) break;
                    }
                    w.regions += 1;
                }
                if (w.top > 0) {
                    const parent = r.calls[w.top - 1].c;
                    if (r.of[a] != none) {
                        try r.links.append(gpa, link(r.of[a], parent));
                    } else r.low[parent] = @min(r.low[parent], r.low[a]);
                }
            }
        }
        const regions = w.regions;
        r.walk = null;
        for (r.links.items) |*l| l.* = link(@intCast(l.* >> 32), r.of[@as(CellId, @truncate(l.*))]);
        std.mem.sort(u64, r.links.items, {}, std.sort.asc(u64));
        var kept: usize = 0;
        for (r.links.items, 0..) |l, i| {
            if (i > 0 and l == r.links.items[kept - 1]) continue;
            r.links.items[kept] = l;
            kept += 1;
        }
        r.links.shrinkRetainingCapacity(kept);
        try r.into_first.resize(gpa, regions + 1);
        var next: usize = 0;
        for (r.into_first.items, 0..) |*first, region| {
            while (next < kept and r.links.items[next] >> 32 < region) next += 1;
            first.* = @intCast(next);
        }
        try r.reaching.resize(gpa, regions, false);
        return true;
    }

    fn spend(spare: ?*usize) bool {
        const s = spare orelse return true;
        if (s.* == 0) return false;
        s.* -= 1;
        return true;
    }

    fn enter(r: *Regions, c: usize, w: *Walk) void {
        r.rank[c] = w.next_rank;
        r.low[c] = w.next_rank;
        w.next_rank += 1;
        r.held[w.held] = @intCast(c);
        w.held += 1;
        r.calls[w.top] = .{ .c = @intCast(c), .edge = 0 };
        w.top += 1;
    }
};

const test_radius = actor_radius;

fn testGround(w: *const world.World) *Ground {
    const g = std.testing.allocator.create(Ground) catch unreachable;
    g.build(w);
    return g;
}

test "zero route budget leaves an undiscovered query off the live frontier" {
    const map = world.World{};
    const ground = testGround(&map);
    defer std.testing.allocator.destroy(ground);
    const paths = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(paths);
    paths.* = .{};
    defer paths.deinit();
    const goal = cellAt(0.25, 0.25).?;
    const away = cellAt(1.25, 0.25).?;
    try paths.start(ground, goal, false);
    const first = paths.frontier.peek().?;
    var spare: usize = 0;
    try std.testing.expect(!try paths.reach(away, &spare));
    try std.testing.expectEqual(@as(?usize, null), paths.toward);
    try std.testing.expectEqual(first, paths.frontier.peek().?);
    try std.testing.expect(try paths.reach(goal, &spare));
    try std.testing.expect(paths.final.isSet(goal));
    try std.testing.expect(try paths.reach(goal, &spare));

    paths.frontier.items[0].d += 1;
    try std.testing.expect(try paths.reach(away, &spare));
    try std.testing.expectEqual(@as(usize, 0), paths.frontier.count());
    try std.testing.expect(try paths.reach(cellAt(-1.25, 0.25).?, &spare));
}

pub fn paint(w: *world.World, x0: f32, x1: f32, z0: f32, z1: f32, level: i8) void {
    for (0..side) |j| for (0..side) |i| {
        const m = center(index(i, j));
        if (m[0] > x0 and m[0] < x1 and m[1] > z0 and m[1] < z1) w.terrain.levels[index(i, j)] = level;
    };
}

// Where ground climbing along x between `lo` and `hi` on row `z` meets the waterline of a pond at `level`.
pub fn waterlineX(g: *const Ground, z: f32, lo: f32, hi: f32, level: i8) f32 {
    var below = lo;
    var above = hi;
    for (0..32) |_| {
        const mid = (below + above) / 2;
        if (g.rise(mid, z) < waterRise(level)) below = mid else above = mid;
    }
    return (below + above) / 2;
}

test "editor surface skips sight bounds and keeps ramp, cliff and water data" {
    var map = try world.loadBundled(world.terrain_fixture);
    defer map.deinit();
    const outside = cellAt(95.25, 95.25).?;
    map.terrain.levels[outside] = max_level;
    map.terrain.water[outside] = 0;
    const full = try std.testing.allocator.create(Ground);
    defer std.testing.allocator.destroy(full);
    full.buildSurface(&map);
    const preview = try std.testing.allocator.create(Ground);
    defer std.testing.allocator.destroy(preview);
    preview.buildEditorSurface(&map);
    try std.testing.expectEqual(full.flat, preview.flat);
    try std.testing.expectEqual(full.lowest, preview.lowest);
    try std.testing.expectEqual(full.highest, preview.highest);
    try std.testing.expect(full.stranded_water and preview.stranded_water);
    try std.testing.expectEqual(full.water_window, preview.water_window);
    try std.testing.expectEqualDeep(full.ladders.constSlice(), preview.ladders.constSlice());
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&full.corners), std.mem.asBytes(&preview.corners));
    try std.testing.expect(preview.staysBelowUntil(.{ 0, 0 }, 1, 0, 0, preview.highest) == null);
}

test "each tile's rise bound is the highest cell in it and the ring around it, or the floor past the edge" {
    var prng = std.Random.DefaultPrng.init(3);
    const random = prng.random();
    for ([_]f32{ 60.25, world.max_floor }) |extent| {
        var w = world.World{ .floor_w = extent, .floor_d = extent };
        defer w.deinit();
        for (&w.terrain.levels) |*level| level.* = if (random.uintLessThan(u8, 9) == 0) random.intRangeAtMost(i8, -3, 3) else 0;
        _ = try w.add(.{ .kind = .ramp, .x = 4, .z = 0, .shape = .{ .w = 1.5, .d = 1 } });
        const g = testGround(&w);
        defer std.testing.allocator.destroy(g);
        const on_floor = Window.floor(g.hx, g.hz);
        for (0..rise_tiles) |tj| for (0..rise_tiles) |ti| {
            const around = Ground.riseWindow(ti, tj);
            const past_edge = around.i0 < on_floor.i0 or around.i1 > on_floor.i1 or around.j0 < on_floor.j0 or around.j1 > on_floor.j1;
            var bound: f32 = if (past_edge) 0 else -std.math.inf(f32);
            for (around.j0..around.j1 + 1) |j| for (around.i0..around.i1 + 1) |i| {
                const c = index(i, j);
                bound = @max(bound, g.cells[c].upperBound());
            };
            const at = tileIndex(ti, tj);
            try std.testing.expectEqual(bound, g.rise_bounds[at]);
        };
    }
}

test "paint left past a shrunk floor leaves the floor flat" {
    var w = world.World{ .floor_w = 20, .floor_d = 20 };
    defer w.deinit();
    paint(&w, 14, 18, -2, 2, 3);
    paint(&w, -18, -14, -2, 2, -2);
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.flat);
    try std.testing.expectEqual(@as(f32, 0), g.lowest);
    try std.testing.expectEqual(@as(f32, 0), g.highest);
    paint(&w, 9.6, 10, -2, 2, 1);
    const edge = testGround(&w);
    defer std.testing.allocator.destroy(edge);
    try std.testing.expect(!edge.flat and edge.highest > 0);
    try std.testing.expectEqual(@as(f32, 0), edge.rise(16, 0));
    try std.testing.expectEqual(@as(?usize, null), edge.surfaceCell(16, 0));
    try std.testing.expect(edge.rise(9.8, 0) > 0);
}

test "a body a hair outside a face is pushed straight out of it" {
    const r = Rect{ .x0 = 0, .x1 = 1, .z0 = 0, .z1 = 1 };
    var x: f32 = -5e-6;
    var z: f32 = 0.5;
    try std.testing.expect(pushOut(&x, &z, actor_radius, r));
    try std.testing.expectApproxEqAbs(-actor_radius, x, 1e-5);
    try std.testing.expectEqual(@as(f32, 0.5), z);
}

test "the corner range leaves one whole cell on each side of every intersection" {
    for ([_]f32{ world.min_floor / 2, 15.25, std.math.nextAfter(f32, 15.5, 0), 15.5, world.max_floor / 2 }) |extent| {
        const range = Ground.interiorCorners(extent);
        for (0..side + 1) |i| {
            try std.testing.expectEqual(@abs(cellEdge(i)) + cell <= extent, i >= range.first and i < range.end);
        }
    }
}

test "placements at each floor boundary stand on its visible terrain" {
    try std.testing.expectEqual(side - 1, coord(std.math.nextAfter(f32, half, 0)).?);
    try std.testing.expectEqual(side / 2 + 1, floorCoord(std.math.nextAfter(f32, cell, half), std.math.nextAfter(f32, cell, half)).?);
    for ([_]f32{ 8, 8.25, world.max_floor }) |extent| {
        var w = world.World{ .floor_w = extent, .floor_d = extent };
        const h = extent / 2;
        for ([_]f32{ -h, h }) |x| for ([_]f32{ -h, h }) |z| {
            const inside = cellAt(x - std.math.sign(x) * 0.01, z - std.math.sign(z) * 0.01).?;
            w.terrain.levels[inside] = 1;
        };
        const g = testGround(&w);
        defer std.testing.allocator.destroy(g);
        for ([_]f32{ -h, h }) |x| for ([_]f32{ -h, h }) |z| {
            try std.testing.expectEqual(step, g.seat(.{ .kind = .tree, .x = x, .z = z }).lift);
        };
        try std.testing.expectEqual(@as(f32, 0), g.rise(h + cell, h + cell));
    }
}

test "a beveled pond bank and cliff agree with point queries and body clearance on either side" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, 0, 3, 0, 3, -1);
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.fill(&w.terrain, cellAt(1, 1).?));
    g.build(&w);
    try std.testing.expect(!g.wet(0.08, 0.08));
    try std.testing.expect(g.wet(0.2, 0.2));
    for ([_]f32{ 1, -1 }) |side_sign| {
        const above = if (side_sign > 0) climb else -step + climb;
        if (side_sign < 0) {
            try std.testing.expect(g.drain(&w.terrain, cellAt(1, 1).?));
            g.build(&w);
        }
        const face = g.bend(cellAt(0, 0).?, 0).?.points(0);
        const edge = face[1] - face[0];
        const normal = Point{ -edge[1], edge[0] } / @as(Point, @splat(@sqrt(@reduce(.Add, edge * edge))));
        const mid = (face[0] + face[1]) * @as(Point, @splat(0.5));
        const start = mid + normal * @as(Point, @splat(side_sign * 0.02));
        try std.testing.expect(g.clear(start[0], start[1], 0.01, above));
        try std.testing.expect(!g.clear(start[0], start[1], 0.05, above));
        var x = start[0];
        var z = start[1];
        _ = g.push(&x, &z, 0.05, above);
        const want = mid + normal * @as(Point, @splat(side_sign * 0.05));
        try std.testing.expectApproxEqAbs(want[0], x, 0.0001);
        try std.testing.expectApproxEqAbs(want[1], z, 0.0001);
    }
}

test "dry terrace junctions round toward the nearer level on either axis" {
    var w = world.World{};
    defer w.deinit();
    const high = cellAt(0.25, 0.25).?;
    const across_x = cellAt(-0.25, 0.25).?;
    const across_z = cellAt(0.25, -0.25).?;
    const diagonal = cellAt(-0.25, -0.25).?;
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    w.terrain.levels[high] = 3;
    for ([_]usize{ across_x, across_z }) |middle| {
        w.terrain.levels[across_x] = 0;
        w.terrain.levels[across_z] = 0;
        w.terrain.levels[middle] = 2;
        w.terrain.levels[diagonal] = 1;
        g.build(&w);
        const bend_ = g.bend(high, 0).?;
        try std.testing.expectEqual(middle, bend_.outside);
        try std.testing.expect(bend_.profile.knee[0] < bend_.profile.cut[0] * 0.5);
        try std.testing.expectEqual(2 * step, g.rise(0.01, 0.01));
        try std.testing.expectEqual(3 * step, g.rise(0.15, 0.15));
        try std.testing.expect(g.clear(0.01, 0.01, 0.005, 2 * step + climb));
        try std.testing.expect(!g.clear(0.15, 0.15, 0.005, 2 * step + climb));
    }
    w.terrain.levels[across_z] = 0;
    g.build(&w);
    try std.testing.expectEqual(@as(f32, 0), g.rise(0.01, 0.01));
    try std.testing.expectEqual(@as(f32, 0), g.rise(-0.01, -0.01));

    w.terrain.levels[diagonal] = -1;
    w.terrain.water[diagonal] = 0;
    g.build(&w);
    try std.testing.expectEqual(@as(f32, 0), g.rise(0.01, 0.01));
    try std.testing.expect(!g.wet(0.01, 0.01) and g.wet(-0.01, -0.01));
    try std.testing.expect(!g.stranded_water);
}

test "two ponds that touch diagonally keep separate faceted banks and drain independently" {
    var w = world.World{};
    defer w.deinit();
    const a = cellAt(-0.25, -0.25).?;
    const b = cellAt(0.25, 0.25).?;
    for ([_]usize{ a, b }) |c| {
        w.terrain.levels[c] = -1;
        w.terrain.water[c] = 0;
    }
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.wet(-0.25, -0.25) and g.wet(0.25, 0.25));
    try std.testing.expect(!g.wet(-0.02, -0.02) and !g.wet(0.02, 0.02));
    try std.testing.expect(g.clear(0, 0, 0.02, climb));
    try std.testing.expect(g.drain(&w.terrain, a));
    g.build(&w);
    try std.testing.expect(!g.wet(-0.25, -0.25) and g.wet(0.25, 0.25));
}

test "the terrain sight ceiling bounds ramp samples on both sides of a cell edge" {
    const ramp = Cell{ .y = 2.2, .gx = -0.8 };
    const edge = cellAt(0, 0).?;
    for ([_]f32{ -0.0000009, 0, 0.0000009 }) |x| {
        const c = cellAt(x, 0).?;
        try std.testing.expectEqual(if (x < 0) edge - 1 else edge, c);
        try std.testing.expect(ramp.at(c, x, 0) <= ramp.upperBound());
    }
}

test "a ramp across a one-step cliff climbs from the low ground to the high ground with no seam" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -32, 32, 2, 32, 1);
    _ = try w.add(.{ .kind = .ramp, .x = 0, .z = 2, .yaw = 90, .shape = .{ .w = 1.5, .d = 1 } });
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expectEqual(@as(f32, 0), g.rise(0, 0.4));
    try std.testing.expectApproxEqAbs(@as(f32, 0), g.lowest, 0.0001);
    try std.testing.expectApproxEqAbs(step, g.highest, 0.0001);
    try std.testing.expect(g.occludableEye(g.eye(0, 3.6)) == null);
    try std.testing.expect(g.occludableEye(g.eye(0, 2)) != null);
    try std.testing.expect(!g.overlooks(.{ 0, 0.4 }, .{ 0, 3.6 }, g.eye(0, 0.4)));
    try std.testing.expectApproxEqAbs(step, g.rise(0, 3.6), 0.0001);
    try std.testing.expectApproxEqAbs(step / 2, g.rise(0, 2), 0.0001);
    var last: f32 = 0;
    var z: f32 = 0;
    while (z < 4) : (z += 0.05) {
        const h = g.rise(0, z);
        try std.testing.expect(h >= last - 0.0001 and h - last < 0.05);
        last = h;
    }
    try std.testing.expectApproxEqAbs(step, g.rise(3, 3), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), g.rise(3, 1));
}

test "a ramp emerges from water within a cell for picking, clearance and routing" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -4, 4, -3, 3, -1);
    _ = try w.add(.{ .kind = .ramp, .x = 4, .z = 0, .shape = .{ .w = 1.5, .d = 1 } });
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    const shore = waterlineX(g, 0.25, 4, 6, 0);
    const c = cellAt(shore, 0.25).?;
    const wet_x = shore - (shore - (center(c)[0] - cell / 2)) / 4;
    const dry_x = (shore + center(c)[0] + cell / 2) / 2;
    try std.testing.expect(!g.fillAt(&w.terrain, dry_x, 0.25, .clear));
    try std.testing.expect(g.fillAt(&w.terrain, wet_x, 0.25, .clear));
    g.build(&w);
    try std.testing.expectEqual(c, cellAt(wet_x, 0.25).?);
    try std.testing.expectEqual(c, cellAt(dry_x, 0.25).?);
    try std.testing.expect(g.wet(wet_x, 0.25) and !g.wet(dry_x, 0.25));
    try std.testing.expectEqual(waterRise(0), g.top(wet_x, 0.25));
    try std.testing.expectEqual(g.rise(dry_x, 0.25), g.top(dry_x, 0.25));
    try std.testing.expect(g.clear(dry_x, 0.25, 0.02, climb));
    try std.testing.expect(!g.clear(wet_x, 0.25, 0.02, climb));
    var x: f32 = wet_x;
    var z: f32 = 0.25;
    _ = g.push(&x, &z, 0.02, climb);
    try std.testing.expectApproxEqAbs(shore + 0.02, x, 0.0001);
    const m = center(c);
    try std.testing.expect(!g.clear(m[0], m[1], test_radius, climb));
    try std.testing.expect(!Paths.open(g, c));
    try std.testing.expect(Paths.move(g, c + 1, -1, 0) == null);
}

test "a diagonal route cannot cross the low bevel between raised cells" {
    var map = world.World{};
    defer map.deinit();
    const a = cellAt(-0.25, -0.25).?;
    const b = cellAt(0.25, 0.25).?;
    map.terrain.levels[a] = 1;
    map.terrain.levels[b] = 1;
    const g = testGround(&map);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(Paths.open(g, a) and Paths.open(g, b));
    try std.testing.expect(!g.direct(.{ -0.25, step, -0.25 }, .{ 0.25, 0.25 }));
    try std.testing.expectEqual(@as(?usize, null), Paths.move(g, a, 1, 1));
    try std.testing.expectEqual(@as(?usize, null), Paths.move(g, b, -1, -1));
}

test "direct walkers share grid indices without changing terrain or floor-edge sampling" {
    var map = world.World{ .floor_w = 16, .floor_d = 16 };
    defer map.deinit();
    paint(&map, -3, 3, -3, 3, -1);
    paint(&map, 4, 8, 4, 8, 1);
    _ = try map.add(.{ .kind = .ramp, .x = 4, .z = 6, .shape = .{ .w = 2, .d = 1 } });
    const g = testGround(&map);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.fillAt(&map.terrain, 0, 0, .clear));
    g.build(&map);
    g.route_blocked.set(cellAt(-5, -5).?);

    const Reference = struct {
        fn direct(ground: *const Ground, from: [3]f32, to: [2]f32) bool {
            var height = from[1];
            var line = March.init(.{ from[0], from[2] }, to);
            while (line.next()) |p| {
                if (cellAt(p[0], p[1])) |c| if (ground.route_blocked.isSet(c)) return false;
                const sample = ground.sample(p[0], p[1]);
                const next = if (sample) |s| s.y else 0;
                if (next > height + stride_reach or (sample != null and sample.?.submerged())) return false;
                height = next;
            }
            return true;
        }
    };
    const points = [_][2]f32{ .{ -8, -8 }, .{ -7.2, -7.2 }, .{ -4.8, -5.5 }, .{ 0, 0 }, .{ 4, 4 }, .{ 6.5, 7.5 }, .{ 8, 8 }, .{ 8, 6 }, .{ 6, 8 }, .{ 10, 8 } };
    for (points) |a| {
        const start = [3]f32{ a[0], g.rise(a[0], a[1]), a[1] };
        for (points) |b| try std.testing.expectEqual(Reference.direct(g, start, b), g.direct(start, b));
    }
}

test "a body on the dry strip of a flooded ramp cell routes from the open cell level with it" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -4, 4, -3, 3, -1);
    _ = try w.add(.{ .kind = .ramp, .x = 4, .z = 0, .shape = .{ .w = 1.5, .d = 1 } });
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.fillAt(&w.terrain, 0, 0, .clear));
    g.build(&w);
    const radius = test_radius;
    const shore = waterlineX(g, 0.25, 4, 7, 0);
    const edge = center(cellAt(shore, 0.25).?)[0] + cell / 2;
    const body = [3]f32{ edge - 0.04, 0, 0.25 };
    try std.testing.expect(body[0] - shore > radius);
    const here = [3]f32{ body[0], g.rise(body[0], body[2]), body[2] };
    try std.testing.expect(g.clear(here[0], here[2], radius, climb));
    const raw = cellAt(here[0], here[2]).?;
    try std.testing.expect(!Paths.open(g, raw));
    const anchor = Paths.cellOf(g, here).?;
    try std.testing.expect(Paths.open(g, anchor));
    try std.testing.expectEqual(cellAt(edge + cell / 2, 0.25).?, anchor);
    var route = Paths{};
    defer route.deinit();
    try route.build(g, cellAt(7.75, 2.25).?, false);
    try std.testing.expect(!std.math.isInf(route.dist[anchor]));
}

test "a body is walled off by the cliff, strides up the ramp and the flow field routes over it" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -32, 32, 2, 32, 1);
    _ = try w.add(.{ .kind = .ramp, .x = 6, .z = 2, .yaw = 90, .shape = .{ .w = 1.5, .d = 1 } });
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    var x: f32 = 0;
    var z: f32 = 1.9;
    _ = g.push(&x, &z, test_radius, climb);
    try std.testing.expectApproxEqAbs(2 - test_radius, z, 0.0001);
    try std.testing.expect(!g.direct(.{ 0, 0, 0 }, .{ 0, 5 }));
    try std.testing.expect(g.direct(.{ 6, 0, -2 }, .{ 6, 5 }));
    try std.testing.expect(g.direct(.{ 0, step, 5 }, .{ 0, 0 }));
    const paths = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(paths);
    paths.* = .{};
    defer paths.deinit();
    const goal = cellAt(0, 5).?;
    try paths.build(g, goal, false);
    var c = cellAt(0, 0).?;
    var crossed_at: ?f32 = null;
    for (0..200) |_| {
        if (c == goal) break;
        const n = paths.next[c];
        if (g.cells[n].y > 0.5 and crossed_at == null) crossed_at = center(n)[0];
        c = n;
    }
    try std.testing.expectEqual(goal, c);
    try std.testing.expect(@abs(crossed_at.? - 6) <= 1);
    const partial = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(partial);
    partial.* = .{};
    defer partial.deinit();
    try partial.start(g, goal, false);
    var walked = cellAt(0, 0).?;
    try std.testing.expect(try partial.reach(walked, null));
    try std.testing.expect(partial.frontier.count() > 0);
    try std.testing.expect(partial.touched.?.items.len < paths.touched.?.items.len);
    for ([_]usize{ cellAt(12, 0).?, cellAt(-9, 1).?, cellAt(0, 0).? }) |from| {
        while (true) {
            var spare: usize = 53;
            if (try partial.reach(from, &spare)) break;
            try std.testing.expectEqual(0, spare);
        }
        walked = from;
        while (walked != goal) : (walked = partial.next[walked]) {
            const next = partial.next[walked];
            try std.testing.expectApproxEqAbs(paths.dist[walked], partial.dist[walked], 0.001);
            try std.testing.expect(partial.dist[next] < partial.dist[walked]);
        }
    }
}

test "water blocks at any height and a ladder joins the foot of a cliff to its top for climbers only" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -32, 32, 2, 32, 1);
    paint(&w, -6, 6, -10, -4, -1);
    _ = try w.add(.{ .kind = .ladder, .x = 0.25, .z = 1.75, .yaw = 0 });
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.fill(&w.terrain, cellAt(0, -6).?));
    g.build(&w);
    try std.testing.expect(g.wet(0, -6));
    try std.testing.expectApproxEqAbs(-water_drop, (&g.cells)[cellAt(0, -6).?].water, 0.0001);
    var x: f32 = 0;
    var z: f32 = -3.9;
    _ = g.push(&x, &z, test_radius, 100);
    try std.testing.expectApproxEqAbs(-4 + test_radius, z, 0.0001);
    const l = g.ladders.get(0);
    try std.testing.expect(l.usable and l.dz == 1 and l.z == 2);
    const paths = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(paths);
    paths.* = .{};
    defer paths.deinit();
    const goal = cellAt(0, 5).?;
    try paths.build(g, goal, false);
    try std.testing.expect(std.math.isInf(paths.dist[cellAt(0, 0).?]));
    try paths.build(g, goal, true);
    try std.testing.expectEqual(@as(i8, 0), paths.via[l.foot]);
    try std.testing.expect(!std.math.isInf(paths.dist[cellAt(-5, 0).?]));
}

test "a pit is its own region and region links built in installments tell every reachable start without a search" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -2, 2, -2, 2, -1);
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    const r = try std.testing.allocator.create(Regions);
    defer std.testing.allocator.destroy(r);
    r.* = .{};
    defer r.deinit();
    try r.build(g, false);
    const pit = cellAt(0.25, 0.25).?;
    const rim = cellAt(4.25, 0.25).?;
    try std.testing.expect(r.of[pit] != r.of[rim]);
    try std.testing.expectEqual(r.of[rim], r.of[cellAt(-6.25, 3.75).?]);
    try std.testing.expect(!r.reaches(g, pit, rim) and r.reaches(g, rim, pit));
    const a = try std.testing.allocator.create(Paths);
    defer std.testing.allocator.destroy(a);
    a.* = .{};
    defer a.deinit();

    var prng = std.Random.DefaultPrng.init(0x5ca1ab1e);
    const rand = prng.random();
    for (0..12) |_| {
        var rough = world.World{};
        defer rough.deinit();
        for (0..10) |_| {
            const x = rand.float(f32) * 24 - 12;
            const z = rand.float(f32) * 24 - 12;
            const levels = [_]i8{ -1, 0, 1, 1 };
            paint(&rough, x, x + 1 + rand.float(f32) * 6, z, z + 1 + rand.float(f32) * 6, levels[rand.uintLessThan(usize, levels.len)]);
        }
        for (0..3) |_| {
            const yaw: f32 = 90 * @as(f32, @floatFromInt(rand.uintLessThan(u8, 4)));
            _ = try rough.add(.{ .kind = .ramp, .x = rand.float(f32) * 16 - 8, .z = rand.float(f32) * 16 - 8, .yaw = yaw, .shape = .{ .w = 1.5, .d = 1 } });
        }
        _ = try rough.add(.{ .kind = .ladder, .x = rand.float(f32) * 16 - 8, .z = rand.float(f32) * 16 - 8, .yaw = 90 * @as(f32, @floatFromInt(rand.uintLessThan(u8, 4))) });
        g.build(&rough);
        for ([_]bool{ false, true }) |ladders| {
            r.begin(ladders);
            while (true) {
                var spare: usize = 97;
                if (try r.advance(g, &spare)) break;
                try std.testing.expectEqual(0, spare);
            }
            for (0..6) |_| {
                const goal = cellAt(rand.float(f32) * 30 - 15, rand.float(f32) * 30 - 15).?;
                try a.build(g, goal, ladders);
                for (0..400) |_| {
                    const start = cellAt(rand.float(f32) * 30 - 15, rand.float(f32) * 30 - 15).?;
                    try std.testing.expectEqual(!std.math.isInf(a.dist[start]), r.reaches(g, start, goal));
                }
            }
        }
    }
}

test "a ladder keeps its cliff landing square" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, 0, 3, 0, 3, 1);
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    const top = cellAt(0.25, 0.25).?;
    try std.testing.expect(g.bend(top, 0) != null);
    const ladder = try w.add(.{ .kind = .ladder, .x = 0.25, .z = -0.25 });
    g.build(&w);
    try std.testing.expectEqual(top, g.ladders.get(0).top);
    try std.testing.expect(g.bend(top, 0) == null);
    try std.testing.expectEqual(step, g.rise(0.01, 0.01));

    w.get(ladder).?.x = -0.25;
    g.build(&w);
    try std.testing.expect(!g.ladders.constSlice()[0].terrain_usable);
    try std.testing.expect(g.bend(top, 0) == null);
    try std.testing.expect(g.bend(cellAt(2.75, 0.25).?, turnOf(1, -1)) != null);
}

test "a ladder faces the yaw of its grid step" {
    for (grid_steps) |d| {
        const yaw = masonry.Turn.yawFacing(@floatFromInt(d[0]), @floatFromInt(d[1]));
        const f = masonry.Turn.of(yaw).forward();
        try std.testing.expectEqual(@as(f32, @floatFromInt(d[0])), f.x);
        try std.testing.expectEqual(@as(f32, @floatFromInt(d[1])), f.y);
    }
}

test "a fill rises to the highest level its rim holds and is refused where the basin opens off the floor" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -6, 6, -6, 6, 2);
    paint(&w, -4, 4, -4, 4, -1);
    paint(&w, 10, 32, -2, 2, -1);
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.fill(&w.terrain, cellAt(0, 0).?));
    const water = &w.terrain.water;
    try std.testing.expectEqual(@as(i8, 2), water[cellAt(0, 0).?]);
    try std.testing.expectEqual(dry, water[cellAt(-5, 0).?]);
    try std.testing.expectEqual(dry, water[cellAt(-8, 0).?]);
    try std.testing.expect(!g.fill(&w.terrain, cellAt(15, 0).?));
    try std.testing.expectEqual(dry, water[cellAt(15, 0).?]);
    g.build(&w);
    try std.testing.expect(g.wet(0, 0) and !g.wet(-5, 0));
    try std.testing.expectApproxEqAbs(waterRise(2), g.top(0, 0), 0.0001);
    w.floor_w = 8;
    g.build(&w);
    try std.testing.expect(!g.wet(0, 0));
    try std.testing.expect(!g.fill(&w.terrain, cellAt(0, 0).?));
}

test "freestanding water dries, a drain empties one body, and cutting a rim drains its pond" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -6, -2, -2, 2, -1);
    paint(&w, 2, 6, -2, 2, -1);
    w.terrain.water[cellAt(-15, -15).?] = 1;
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(!g.wet(-15, -15));
    try std.testing.expect(g.fill(&w.terrain, cellAt(-4, 0).?) and g.fill(&w.terrain, cellAt(4, 0).?));
    g.build(&w);
    try std.testing.expect(g.wet(-4, 0) and g.wet(4, 0));
    try std.testing.expect(g.drain(&w.terrain, cellAt(4, 0).?));
    try std.testing.expect(!g.drain(&w.terrain, cellAt(10, 0).?));
    g.build(&w);
    try std.testing.expect(g.wet(-4, 0) and !g.wet(4, 0));
    paint(&w, -10, -6, -0.5, 0.5, -1);
    g.build(&w);
    try std.testing.expect(!g.wet(-4, 0) and !g.wet(-3, 1));
}

test "water does not spread across the dry crest of a partly submerged ramp" {
    var w = world.World{};
    defer w.deinit();
    paint(&w, -4, 4, -4, 4, 2);
    paint(&w, -2, 0.5, -1.5, 1.5, -1);
    _ = try w.add(.{ .kind = .ramp, .x = 1.5, .z = 0, .shape = .{ .w = 1.5, .d = 0.5 } });
    const disconnected = cellAt(3.25, -0.25).?;
    w.terrain.levels[disconnected] = -1;
    const basin = cellAt(-0.75, -0.25).?;
    const upper_ramp = cellAt(2.75, -0.25).?;
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.fill(&w.terrain, basin));
    try std.testing.expectEqual(@as(i8, 2), w.terrain.water[upper_ramp]);
    try std.testing.expectEqual(dry, w.terrain.water[disconnected]);
    g.build(&w);
    try std.testing.expect(g.cells[basin].wet and g.cells[upper_ramp].wet);
    try std.testing.expect(!g.cells[disconnected].wet);
}

test "a ramp holds a pond below its dry crest at the floor rim" {
    var w = world.World{ .floor_w = 6 };
    defer w.deinit();
    paint(&w, -4, 4, -4, 4, 2);
    paint(&w, -2, 0.5, -1.5, 1.5, -1);
    _ = try w.add(.{ .kind = .ramp, .x = 1.5, .z = 0, .shape = .{ .w = 1.5, .d = 0.5 } });
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.fill(&w.terrain, cellAt(-0.75, -0.25).?));
    try std.testing.expectEqual(@as(i8, 2), w.terrain.water[cellAt(2.75, -0.25).?]);
    g.build(&w);
    try std.testing.expect(g.wet(2.75, -0.25) and !g.wet(3, -0.25));

    w.floor_w = 2 * (waterlineX(g, -0.25, 1.5, 3, 2) - cell / 8);
    g.build(&w);
    try std.testing.expect(g.stranded_water and !g.wet(2.75, -0.25));
}

test "a higher pond drains into a lower pond that has already been checked" {
    var w = world.World{};
    paint(&w, -2, 3, -2, 2, 2);
    const low = cellAt(0.25, 0.25).?;
    w.terrain.levels[low] = -1;
    w.terrain.water[low] = 0;
    for (low + 1..low + 3) |c| {
        w.terrain.levels[c] = 0;
        w.terrain.water[c] = 1;
    }
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    try std.testing.expect(g.cells[low].wet);
    try std.testing.expect(!g.cells[low + 1].wet and !g.cells[low + 2].wet);
}

test "a fill starting at the floor edge stops at its first cell" {
    const w = world.World{};
    const g = testGround(&w);
    defer std.testing.allocator.destroy(g);
    var spread = Spread{};
    spread.run(g, floorCell(w.halfX(), 0, g.hx, g.hz).?, waterRise(1), false);
    try std.testing.expect(spread.leaked);
    try std.testing.expectEqual(@as(usize, 1), spread.len);
}
