const std = @import("std");
const Rect = @import("terrain_contact.zig").Rect;

// Cells keep one index on every map. Storage covers only the chunks a map uses.
pub const side = 4096;
pub const CoverRows = std.StaticBitSet(side);
pub const legacy_side = 128;
pub const wide_side = 512;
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

pub const chunk_cells = 64;
pub const rise_tile = 8;

pub fn windowStart(first: usize, end: usize, at: usize, span: usize, stride: usize) usize {
    if (end - first <= span) return padFor(span);
    const low = first / stride * stride;
    const high = std.mem.alignForward(usize, end, stride) - span;
    return std.math.clamp((at -| span / 2) / stride * stride, low, high);
}

pub const Extent = struct {
    i0: usize = 0,
    j0: usize = 0,
    columns: usize = 0,
    rows: usize = 0,

    pub fn enclosing(w: Window) Extent {
        if (w.isEmpty()) return .{};
        const left = w.i0 / chunk_cells * chunk_cells;
        const top = w.j0 / chunk_cells * chunk_cells;
        return .{ .i0 = left, .j0 = top, .columns = (w.i1 / chunk_cells + 1) * chunk_cells - left, .rows = (w.j1 / chunk_cells + 1) * chunk_cells - top };
    }

    pub fn including(e: Extent, w: Window) Extent {
        if (w.isEmpty()) return e;
        var all = w;
        if (!e.isEmpty()) all.merge(e.window());
        return .enclosing(all);
    }

    pub fn isEmpty(e: Extent) bool {
        return e.columns == 0;
    }

    pub fn window(e: Extent) Window {
        return if (e.isEmpty()) .empty else .{ .i0 = e.i0, .i1 = e.i0 + e.columns - 1, .j0 = e.j0, .j1 = e.j0 + e.rows - 1 };
    }

    pub fn len(e: Extent) usize {
        return e.columns * e.rows;
    }

    pub inline fn slot(e: *const Extent, c: usize) ?usize {
        const i = c % side -% e.i0;
        const j = c / side -% e.j0;
        return if (i < e.columns and j < e.rows) j * e.columns + i else null;
    }
};

fn storageLost() noreturn {
    @panic("Out of memory for terrain cells");
}

const storage = std.heap.page_allocator;

pub fn Cells(comptime T: type, comptime blank: T) type {
    return struct {
        const Self = @This();
        const outside: T = blank;

        extent: Extent = .{},
        items: []T = &.{},

        pub inline fn at(s: *const Self, c: usize) T {
            return if (s.extent.slot(c)) |n| s.items[n] else blank;
        }

        pub inline fn ref(s: *const Self, c: usize) *const T {
            return if (s.extent.slot(c)) |n| &s.items[n] else &outside;
        }

        pub inline fn ptr(s: *Self, c: usize) *T {
            return &s.items[s.extent.slot(c).?];
        }

        pub fn span(s: *const Self, j: usize, left: usize, right: usize) []T {
            const first = s.extent.slot(index(left, j)).?;
            std.debug.assert(right < s.extent.i0 + s.extent.columns);
            return s.items[first..][0 .. right - left + 1];
        }

        pub fn row(s: *const Self, j: usize) []T {
            const n = j -% s.extent.j0;
            return if (n < s.extent.rows) s.items[n * s.extent.columns ..][0..s.extent.columns] else &.{};
        }

        pub fn read(s: *const Self, j: usize, left: usize, out: []T) void {
            @memset(out, blank);
            const stored = s.row(j);
            const first = @max(left, s.extent.i0);
            const end = @min(left + out.len, s.extent.i0 + stored.len);
            if (first < end) @memcpy(out[first - left .. end - left], stored[first - s.extent.i0 .. end - s.extent.i0]);
        }

        pub fn write(s: *Self, j: usize, left: usize, values: []const T) void {
            var first: usize = 0;
            var end = values.len;
            while (first < end and std.meta.eql(values[first], blank)) first += 1;
            while (first < end and std.meta.eql(values[end - 1], blank)) end -= 1;
            if (first < end) s.include(.{ .i0 = left + first, .i1 = left + end - 1, .j0 = j, .j1 = j });
            const stored = s.row(j);
            const low = @max(left, s.extent.i0);
            const high = @min(left + values.len, s.extent.i0 + stored.len);
            if (low < high) @memcpy(stored[low - s.extent.i0 .. high - s.extent.i0], values[low - left .. high - left]);
        }

        pub fn fill(s: *Self, w: Window, value: T) void {
            if (w.isEmpty()) return;
            s.include(w);
            for (w.j0..w.j1 + 1) |j| @memset(s.span(j, w.i0, w.i1), value);
        }

        pub fn clear(s: *Self) void {
            @memset(s.items, blank);
        }

        pub fn reset(s: *Self, extent: Extent) void {
            s.reshape(extent);
            s.clear();
        }

        pub fn reshape(s: *Self, extent: Extent) void {
            if (s.items.len != extent.len()) {
                storage.free(s.items);
                s.items = &.{};
                s.items = storage.alloc(T, extent.len()) catch storageLost();
            }
            s.extent = extent;
        }

        pub fn include(s: *Self, w: Window) void {
            const wider = s.extent.including(w);
            if (std.meta.eql(wider, s.extent)) return;
            if (s.extent.isEmpty()) return s.reset(wider);
            var grown = Self{};
            grown.reshape(wider);
            const width = if (s.extent.columns == wider.columns) s.items.len else s.extent.columns;
            var dest = wider.slot(index(s.extent.i0, s.extent.j0)).?;
            var filled: usize = 0;
            var rows = std.mem.window(T, s.items, width, width);
            while (rows.next()) |values| : (dest += wider.columns) {
                @memset(grown.items[filled..dest], blank);
                filled = dest + values.len;
                @memcpy(grown.items[dest..filled], values);
            }
            @memset(grown.items[filled..], blank);
            s.deinit();
            s.* = grown;
        }

        pub fn put(s: *Self, c: usize, value: T) void {
            const n = s.extent.slot(c) orelse {
                if (std.meta.eql(value, blank)) return;
                const i, const j = coords(c);
                s.include(.{ .i0 = i, .i1 = i, .j0 = j, .j1 = j });
                s.ptr(c).* = value;
                return;
            };
            s.items[n] = value;
        }

        pub fn copyFrom(s: *Self, other: *const Self) void {
            s.reshape(other.extent);
            @memcpy(s.items, other.items);
        }

        pub fn eql(a: *const Self, b: *const Self) bool {
            if (std.meta.eql(a.extent, b.extent)) return std.mem.eql(u8, std.mem.sliceAsBytes(a.items), std.mem.sliceAsBytes(b.items));
            var cells = a.extent.including(b.extent.window()).window().cells();
            while (cells.next()) |c| if (!std.meta.eql(a.at(c), b.at(c))) return false;
            return true;
        }

        pub fn deinit(s: *Self) void {
            storage.free(s.items);
            s.* = .{};
        }
    };
}

test "growing terrain cells preserves old rows and fills only the new space with the layer default" {
    var layer = Cells(i8, -1){};
    defer layer.deinit();
    const mid = 2 * chunk_cells;
    layer.put(index(mid, mid), 4);
    layer.put(index(mid + 1, mid + 1), 7);
    layer.include(.{ .i0 = mid, .i1 = mid, .j0 = mid - 1, .j1 = mid + chunk_cells });
    layer.include(.{ .i0 = mid - 1, .i1 = mid + chunk_cells, .j0 = mid - 2, .j1 = mid + chunk_cells + 1 });
    try std.testing.expectEqual(9 * chunk_cells * chunk_cells, layer.items.len);
    var cells = layer.extent.window().cells();
    while (cells.next()) |c| {
        const expected: i8 = if (c == index(mid, mid)) 4 else if (c == index(mid + 1, mid + 1)) 7 else -1;
        try std.testing.expectEqual(expected, layer.at(c));
    }
}

pub const CellSet = struct {
    extent: Extent = .{},
    masks: []Mask = &.{},

    const Mask = u64;
    const mask_bits = @bitSizeOf(Mask);
    comptime {
        std.debug.assert(chunk_cells % mask_bits == 0);
    }
    pub const empty: CellSet = .{};

    pub fn reset(s: *CellSet, extent: Extent) void {
        const words = extent.len() / mask_bits;
        if (s.masks.len != words) {
            storage.free(s.masks);
            s.masks = &.{};
            s.masks = storage.alloc(Mask, words) catch storageLost();
        }
        s.extent = extent;
        @memset(s.masks, 0);
    }

    fn include(s: *CellSet, w: Window) void {
        var grown = CellSet{};
        grown.reset(s.extent.including(w));
        var held = s.iterator();
        while (held.next()) |c| grown.set(c);
        s.deinit();
        s.* = grown;
    }

    pub fn copyFrom(s: *CellSet, other: *const CellSet) void {
        s.reset(other.extent);
        @memcpy(s.masks, other.masks);
    }

    pub inline fn isSet(s: *const CellSet, c: usize) bool {
        const n = s.extent.slot(c) orelse return false;
        return s.masks[n / mask_bits] >> @intCast(n % mask_bits) & 1 != 0;
    }

    pub fn set(s: *CellSet, c: usize) void {
        const n = s.extent.slot(c) orelse {
            const i, const j = coords(c);
            s.include(.{ .i0 = i, .i1 = i, .j0 = j, .j1 = j });
            return s.set(c);
        };
        s.masks[n / mask_bits] |= @as(Mask, 1) << @intCast(n % mask_bits);
    }

    pub fn setValue(s: *CellSet, c: usize, value: bool) void {
        if (value) return s.set(c);
        const n = s.extent.slot(c) orelse return;
        s.masks[n / mask_bits] &= ~(@as(Mask, 1) << @intCast(n % mask_bits));
    }

    pub fn eql(a: *const CellSet, b: *const CellSet) bool {
        if (std.meta.eql(a.extent, b.extent)) return std.mem.eql(Mask, a.masks, b.masks);
        var cells = a.extent.including(b.extent.window()).window().cells();
        while (cells.next()) |c| if (a.isSet(c) != b.isSet(c)) return false;
        return true;
    }

    pub fn iterator(s: *const CellSet) Iterator {
        return .{ .set = s };
    }

    pub const Iterator = struct {
        set: *const CellSet,
        word: usize = 0,
        left: ?Mask = null,

        pub fn next(it: *Iterator) ?usize {
            while (it.word < it.set.masks.len) {
                const left = it.left orelse it.set.masks[it.word];
                if (left == 0) {
                    it.word += 1;
                    it.left = null;
                    continue;
                }
                it.left = left & (left - 1);
                const n = it.word * mask_bits + @ctz(left);
                const e = it.set.extent;
                return index(e.i0 + n % e.columns, e.j0 + n / e.columns);
            }
            return null;
        }
    };

    pub fn deinit(s: *CellSet) void {
        storage.free(s.masks);
        s.* = .{};
    }
};
pub const cell: f32 = 0.5;
pub const whole_floor: f32 = 256;
pub const half = lattice.extent;

pub fn halfCellSteps(dx: f32, dz: f32) usize {
    return @intFromFloat(@ceil(@max(@abs(dx), @abs(dz)) / (cell / 2)));
}
pub const lattice = CenteredGrid(side, cell);

pub fn TileRuns(comptime size: f32) type {
    return struct {
        const Self = @This();
        pub const tiles = CenteredGrid(2 * @as(comptime_int, @intFromFloat(@ceil(half / size))), size);
        pub const Span = tiles.Span;

        pub const Area = struct {
            x0: usize = 0,
            z0: usize = 0,
            columns: usize = 1,
            rows: usize = 1,

            pub fn count(a: Area) usize {
                return a.columns * a.rows;
            }

            pub fn index(a: Area, x: usize, z: usize) usize {
                return (z - a.z0) * a.columns + x - a.x0;
            }

            pub fn clamp(a: Area, s: Span) Span {
                return .{
                    .x0 = std.math.clamp(s.x0, a.x0, a.x0 + a.columns - 1),
                    .x1 = std.math.clamp(s.x1, a.x0, a.x0 + a.columns - 1),
                    .z0 = std.math.clamp(s.z0, a.z0, a.z0 + a.rows - 1),
                    .z1 = std.math.clamp(s.z1, a.z0, a.z0 + a.rows - 1),
                };
            }

            pub fn at(a: Area, x: f32, z: f32) usize {
                const s = a.clamp(tiles.clampedSpan(.around(x, z, 0, 0)));
                return a.index(s.x0, s.z0);
            }

            pub fn origin(a: Area) [2]i32 {
                const middle: i32 = @intFromFloat(tiles.extent / size);
                return .{ @as(i32, @intCast(a.x0)) - middle, @as(i32, @intCast(a.z0)) - middle };
            }
        };

        area: Area = .{},
        starts: std.ArrayListUnmanaged(u32) = .{},

        pub fn begin(r: *Self, allocator: std.mem.Allocator, over: Span) !void {
            r.area = .{ .x0 = over.x0, .z0 = over.z0, .columns = over.x1 - over.x0 + 1, .rows = over.z1 - over.z0 + 1 };
            r.starts.clearRetainingCapacity();
            try r.starts.appendNTimes(allocator, 0, r.area.count() + 1);
        }

        pub fn count(r: *Self, s: Span) void {
            for (s.z0..s.z1 + 1) |z| for (s.x0..s.x1 + 1) |x| {
                r.starts.items[r.area.index(x, z)] += 1;
            };
        }

        pub fn close(r: *Self) void {
            var running: u32 = 0;
            for (r.starts.items) |*start| {
                running += start.*;
                start.* = running;
            }
        }

        pub fn listed(r: *const Self) u32 {
            return r.starts.items[r.area.count()];
        }

        pub fn list(r: *Self, comptime T: type, entries: []T, s: Span, item: T) void {
            for (s.z0..s.z1 + 1) |z| for (s.x0..s.x1 + 1) |x| {
                const start = &r.starts.items[r.area.index(x, z)];
                start.* -= 1;
                entries[start.*] = item;
            };
        }

        pub fn run(r: *const Self, x: usize, z: usize) [2]u32 {
            const at = r.area.index(x, z);
            return r.starts.items[at..][0..2].*;
        }

        pub fn deinit(r: *Self, allocator: std.mem.Allocator) void {
            r.starts.deinit(allocator);
        }
    };
}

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
        pub const Span = struct {
            x0: usize,
            x1: usize,
            z0: usize,
            z1: usize,

            pub fn covering(a: Span, b: Span) Span {
                return .{ .x0 = @min(a.x0, b.x0), .x1 = @max(a.x1, b.x1), .z0 = @min(a.z0, b.z0), .z1 = @max(a.z1, b.z1) };
            }
        };

        pub fn clampedSpan(r: Rect) Span {
            return .{ .x0 = Self.clampedCoord(r.x0), .x1 = Self.clampedCoord(r.x1), .z0 = Self.clampedCoord(r.z0), .z1 = Self.clampedCoord(r.z1) };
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
pub const max_ramps = 8192;
pub const LadderId = i16;
pub const max_ladders = 1024;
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
    levels: Cells(i8, 0) = .{},
    water: Cells(i8, dry) = .{},
    cover: Cells(Cover, .base) = .{},
    border: Cells(Border, .inherit) = .{},
    relief: Cells(Relief, .natural) = .{},

    pub const Layer = std.meta.FieldEnum(Grid);

    pub fn Value(comptime layer: Layer) type {
        return std.meta.Elem(@FieldType(@FieldType(Grid, @tagName(layer)), "items"));
    }

    pub fn deinit(g: *Grid) void {
        inline for (comptime std.enums.values(Layer)) |layer| @field(g, @tagName(layer)).deinit();
    }

    pub fn clone(g: *const Grid) Grid {
        var copy = Grid{};
        inline for (comptime std.enums.values(Layer)) |layer| @field(copy, @tagName(layer)).copyFrom(&@field(g, @tagName(layer)));
        return copy;
    }

    pub fn eql(a: *const Grid, b: *const Grid) bool {
        inline for (comptime std.enums.values(Layer)) |layer| if (!@field(a, @tagName(layer)).eql(&@field(b, @tagName(layer)))) return false;
        return true;
    }

    pub fn extent(g: *const Grid) Extent {
        var all = Extent{};
        inline for (comptime std.enums.values(Layer)) |layer| all = all.including(@field(g, @tagName(layer)).extent.window());
        return all;
    }

    pub fn get(g: *const Grid, layer: Layer, c: usize) i8 {
        return switch (layer) {
            inline else => |l| {
                const value = @field(g, @tagName(l)).at(c);
                return if (@typeInfo(@TypeOf(value)) == .@"enum") @intFromEnum(value) else value;
            },
        };
    }

    pub fn set(g: *Grid, layer: Layer, c: usize, value: i8) void {
        switch (layer) {
            inline else => |l| @field(g, @tagName(l)).put(c, if (@typeInfo(Value(l)) == .@"enum") @enumFromInt(value) else value),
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

    pub fn cells(w: Window) Each {
        return .{ .win = w, .i = w.i0, .j = if (w.isEmpty()) w.j1 + 1 else w.j0 };
    }

    pub const Each = struct {
        win: Window,
        i: usize,
        j: usize,

        pub fn next(it: *Each) ?usize {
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

pub const max_floor: f32 = 1024;
comptime {
    std.debug.assert(max_floor <= 2 * half);
}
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
