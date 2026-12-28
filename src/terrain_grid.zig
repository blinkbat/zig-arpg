const std = @import("std");
const Rect = @import("terrain_contact.zig").Rect;

pub const side = 512;
pub const CoverRows = std.StaticBitSet(side);
pub const legacy_side = 128;
pub const legacy_pad = padFor(legacy_side);

pub fn padFor(width: usize) usize {
    return (side - width) / 2;
}

pub const count = side * side;
// Reserve the largest index for Regions.none.
pub const CellId = u32;
comptime {
    std.debug.assert(count <= std.math.maxInt(CellId));
}

// std bit sets pass self by value, copying the grid per query.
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

pub fn halfCellSteps(dx: f32, dz: f32) usize {
    return @intFromFloat(@ceil(@max(@abs(dx), @abs(dz)) / (cell / 2)));
}
pub const lattice = CenteredGrid(side, cell);

pub fn cellsAcrossFloor(comptime size: f32) usize {
    return @as(usize, @intFromFloat(@ceil(max_floor / size))) + 2;
}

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

        // Clamped and inclusive.
        pub const Span = struct { x0: usize, x1: usize, z0: usize, z1: usize };

        pub fn clampedSpan(r: Rect) Span {
            return .{ .x0 = Self.clampedCoord(r.x0), .x1 = Self.clampedCoord(r.x1), .z0 = Self.clampedCoord(r.z0), .z1 = Self.clampedCoord(r.z1) };
        }

        // Count spanning items per cell, close runs, then fill in reverse.
        pub const Runs = [cells * cells + 1]u32;

        pub fn countRun(runs: *Runs, s: Span) void {
            for (s.z0..s.z1 + 1) |z| for (s.x0..s.x1 + 1) |x| {
                runs[Self.index(x, z)] += 1;
            };
        }

        pub fn closeRuns(runs: *Runs) u32 {
            var running: u32 = 0;
            for (runs[0 .. cells * cells]) |*r| {
                running += r.*;
                r.* = running;
            }
            runs[cells * cells] = running;
            return running;
        }

        pub fn listRun(runs: *Runs, comptime T: type, entries: []T, s: Span, item: T) void {
            for (s.z0..s.z1 + 1) |z| for (s.x0..s.x1 + 1) |x| {
                const r = &runs[Self.index(x, z)];
                r.* -= 1;
                entries[r.*] = item;
            };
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
    lava,
    fungal_soup,

    pub fn store(kind: WaterKind, level: i8) i8 {
        return level + @as(i8, @intFromEnum(kind)) * level_count;
    }

    pub fn storeShallow(kind: WaterKind) i8 {
        return dry + 1 + @as(i8, @intFromEnum(kind));
    }

    pub const Stored = union(enum) {
        dry,
        pond: struct { kind: WaterKind, level: i8 },
        shallow: WaterKind,
    };

    pub fn decode(value: i8) Stored {
        if (value == dry) return .dry;
        inline for (comptime std.enums.values(WaterKind)) |kind| {
            if (value == kind.storeShallow()) return .{ .shallow = kind };
            if (value >= kind.store(min_level) and value <= kind.store(max_level))
                return .{ .pond = .{ .kind = kind, .level = value - kind.store(0) } };
        }
        unreachable;
    }

    pub fn isShallow(value: i8) bool {
        return decode(value) == .shallow;
    }
};

pub const water_drop: f32 = 0.75;
pub const shallow_depth: f32 = 0.15;
pub const max_ramps = 1024;
pub const LadderId = i8;
pub const max_ladders = std.math.maxInt(LadderId);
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
    fungal_dirt,
    dark_fungal_dirt,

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

pub const Relief = enum(i8) {
    natural,
    smooth,
    rolling,
    rumpled,
};

pub const Grid = struct {
    levels: [count]i8 = @splat(0),
    water: [count]i8 = @splat(dry),
    cover: [count]Cover = @splat(.base),
    border: [count]Border = @splat(.inherit),
    relief: [count]Relief = @splat(.natural),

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

pub fn cellSpan(first: usize, end: usize, extent: f32) [2]f32 {
    return .{ @max(-extent, cellEdge(first)), @min(extent, cellEdge(end)) };
}

pub const coord = lattice.coord;
pub const cellAt = lattice.cellAt;

const clampedCoord = lattice.clampedCoord;

fn clampedLast(x: f32) usize {
    return @intFromFloat(std.math.clamp(lastCell(x), 0, side - 1));
}

pub fn floorCoord(x: f32, extent: f32) ?usize {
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

pub fn turnSign(n: usize) Point {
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

pub const Window = struct {
    i0: usize,
    i1: usize,
    j0: usize,
    j1: usize,

    pub const empty = Window{ .i0 = side, .i1 = 0, .j0 = side, .j1 = 0 };

    pub fn merge(w: *Window, other: Window) void {
        w.include(other.i0, other.j0);
        w.include(other.i1, other.j1);
    }

    pub fn include(w: *Window, i: usize, j: usize) void {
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

    pub fn floor(hx: f32, hz: f32) Window {
        return .{ .i0 = clampedCoord(-hx), .i1 = clampedLast(hx), .j0 = clampedCoord(-hz), .j1 = clampedLast(hz) };
    }

    pub fn clip(w: Window, to: Window) Window {
        return .{ .i0 = @max(w.i0, to.i0), .i1 = @min(w.i1, to.i1), .j0 = @max(w.j0, to.j0), .j1 = @min(w.j1, to.j1) };
    }

    pub fn isEmpty(w: Window) bool {
        return w.i0 > w.i1 or w.j0 > w.j1;
    }

    pub fn columns(w: Window) usize {
        return w.i1 - w.i0 + 1;
    }

    pub fn rows(w: Window) usize {
        return w.j1 - w.j0 + 1;
    }

    pub fn cellCount(w: Window) usize {
        return if (w.isEmpty()) 0 else w.columns() * w.rows();
    }

    pub fn containsCell(w: Window, c: usize) bool {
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

pub fn neighbor(c: usize, di: isize, dj: isize) ?usize {
    const ij = coords(c);
    const i = @as(isize, @intCast(ij[0])) + di;
    const j = @as(isize, @intCast(ij[1])) + dj;
    if (i < 0 or j < 0 or i >= side or j >= side) return null;
    return index(@intCast(i), @intCast(j));
}

pub const grid_steps = [_][2]isize{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };

// Corners run clockwise in the x/z plane from the low-x, low-z corner.
pub const turns = [4][2]isize{ .{ -1, -1 }, .{ -1, 1 }, .{ 1, 1 }, .{ 1, -1 } };

pub const Point = @Vector(2, f32);

pub const max_floor: f32 = 2 * half;
pub const min_floor: f32 = 8;
pub const default_floor: f32 = 54;
pub fn clampFloor(extent: f32) f32 {
    return std.math.clamp(extent, min_floor, max_floor);
}

pub const Floor = struct {
    hx: f32,
    hz: f32,

    pub fn of(width: f32, depth: f32) Floor {
        return .{ .hx = width / 2, .hz = depth / 2 };
    }

    pub fn inset(f: Floor, margin: f32) Floor {
        return .{ .hx = f.hx - margin, .hz = f.hz - margin };
    }

    pub fn contains(f: Floor, x: f32, z: f32) bool {
        return @abs(x) <= f.hx and @abs(z) <= f.hz;
    }

    pub fn clearance(f: Floor, x: f32, z: f32) f32 {
        return @min(f.hx - @abs(x), f.hz - @abs(z));
    }

    pub fn edgeFade(f: Floor, x: f32, z: f32) f32 {
        return @import("calc.zig").ease(f.clearance(x, z), 0, 1);
    }

    pub fn clamp(f: Floor, x: *f32, z: *f32) void {
        x.* = std.math.clamp(x.*, -f.hx, f.hx);
        z.* = std.math.clamp(z.*, -f.hz, f.hz);
    }
};

// Older maps can have placements outside their own floor after a resize.
pub const largest_floor = Floor.of(max_floor, max_floor);
