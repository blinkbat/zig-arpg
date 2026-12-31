const std = @import("std");
const terrain_grid = @import("terrain_grid.zig");
const render_target = @import("render_target.zig");

const Style = terrain_grid.Relief;
const Floor = terrain_grid.Floor;
const Window = terrain_grid.Window;

pub const cells_per_node = 2;
pub const spacing: f32 = cells_per_node * terrain_grid.cell;
pub const nodes = terrain_grid.side / cells_per_node + 1;

pub const Heights = struct {
    i0: usize = 0,
    j0: usize = 0,
    columns: usize = 0,
    rows: usize = 0,
    items: []f32 = &.{},

    fn reshape(h: *Heights, left: usize, top: usize, columns: usize, rows: usize) void {
        if (h.items.len != columns * rows) {
            gpa.free(h.items);
            h.items = &.{};
            h.items = gpa.alloc(f32, columns * rows) catch @panic("Out of memory for terrain relief");
        }
        h.* = .{ .i0 = left, .j0 = top, .columns = columns, .rows = rows, .items = h.items };
    }

    pub fn copyFrom(h: *Heights, other: *const Heights) void {
        h.reshape(other.i0, other.j0, other.columns, other.rows);
        @memcpy(h.items, other.items);
    }

    pub fn copyWindow(h: *Heights, other: *const Heights, cells: Window) void {
        const left = @max(cells.i0 / cells_per_node, h.i0) - h.i0;
        const top = @max(cells.j0 / cells_per_node, h.j0) - h.j0;
        const right = @min((cells.i1 / cells_per_node + 2) -| h.i0, h.columns);
        const bottom = @min((cells.j1 / cells_per_node + 2) -| h.j0, h.rows);
        if (left >= right) return;
        for (top..@max(top, bottom)) |j| @memcpy(h.items[j * h.columns + left .. j * h.columns + right], other.items[j * h.columns + left .. j * h.columns + right]);
    }

    pub fn copyPart(h: *Heights, other: *const Heights, left: usize, top: usize, columns: usize, rows: usize) void {
        h.reshape(left, top, columns, rows);
        for (0..rows) |j| for (0..columns) |i| {
            h.items[j * columns + i] = other.node(left + i, top + j);
        };
    }

    pub fn node(h: *const Heights, i: usize, j: usize) f32 {
        const x = i -% h.i0;
        const z = j -% h.j0;
        return if (x < h.columns and z < h.rows) h.items[z * h.columns + x] else 0;
    }

    pub fn deinit(h: *Heights) void {
        gpa.free(h.items);
        h.* = .{};
    }
};
const gpa = std.heap.page_allocator;

const Wave = struct { rise: f32, length: f32 };
const waves = std.EnumArray(Style, []const Wave).init(.{
    .natural = &.{ .{ .rise = 0.12, .length = 5 }, .{ .rise = 0.055, .length = 2.3 } },
    .smooth = &.{},
    .rolling = &.{ .{ .rise = 0.27, .length = 8.5 }, .{ .rise = 0.05, .length = 3.1 } },
    .rumpled = &.{ .{ .rise = 0.09, .length = 5.6 }, .{ .rise = 0.15, .length = 2.4 } },
});

pub fn most(style: Style) f32 {
    var sum: f32 = 0;
    for (waves.get(style)) |wave| sum += wave.rise;
    return sum;
}

pub const highest = blk: {
    var peak: f32 = 0;
    for (std.enums.values(Style)) |style| peak = @max(peak, most(style));
    break :blk peak;
};

pub fn lattice(i: i32, j: i32) f32 {
    var h = (@as(u32, @bitCast(i)) *% 1597334677) ^ (@as(u32, @bitCast(j)) *% 3812015801);
    h = (h ^ (h >> 16)) *% 2246822519;
    h ^= h >> 13;
    return @as(f32, @floatFromInt(h >> 8)) / (1 << 23) - 1;
}

fn eased(t: f32) f32 {
    return t * t * (3 - 2 * t);
}

pub fn noise(x: f32, z: f32) f32 {
    const i = @floor(x);
    const j = @floor(z);
    const u = eased(x - i);
    const w = eased(z - j);
    const a: i32 = @intFromFloat(i);
    const b: i32 = @intFromFloat(j);
    return std.math.lerp(std.math.lerp(lattice(a, b), lattice(a + 1, b), u), std.math.lerp(lattice(a, b + 1), lattice(a + 1, b + 1), u), w);
}

const Turn = struct { c: f32, s: f32 };
const wave_turns = blk: {
    var count: usize = 0;
    for (waves.values) |layers| count = @max(count, layers.len);
    var table: [count]Turn = undefined;
    for (&table, 0..) |*t, k| t.* = .{ .c = @cos(0.6 + @as(f32, k)), .s = @sin(0.6 + @as(f32, k)) };
    break :blk table;
};

fn field(style: Style, x: f32, z: f32) f32 {
    var sum: f32 = 0;
    for (waves.get(style), 0..) |wave, k| {
        const c = wave_turns[k].c / wave.length;
        const s = wave_turns[k].s / wave.length;
        sum += wave.rise * noise(c * x - s * z + 17, s * x + c * z - 31);
    }
    return sum;
}

fn position(i: usize, j: usize) terrain_grid.Point {
    return .{ terrain_grid.cellEdge(i * cells_per_node), terrain_grid.cellEdge(j * cells_per_node) };
}

const Styles = terrain_grid.Cells(Style, .natural);

// Water and smoothed cells level every node they touch, so a painted patch is flat to its edge.
pub fn build(heights: *Heights, styles: *const Styles, floor: Floor, water: ?Window, context: anytype, comptime wetAt: fn (@TypeOf(context), usize) bool) void {
    const all = terrain_grid.Extent.enclosing(.floor(floor.hx, floor.hz));
    heights.reshape(all.i0 / cells_per_node, all.j0 / cells_per_node, all.columns / cells_per_node + 1, all.rows / cells_per_node + 1);
    @memset(heights.items, 0);
    refresh(heights, styles, floor, water, Window.floor(floor.hx, floor.hz), context, wetAt);
}

pub fn refresh(heights: *Heights, styles: *const Styles, floor: Floor, water: ?Window, changed: Window, context: anytype, comptime wetAt: fn (@TypeOf(context), usize) bool) void {
    const inside = Window.floor(floor.hx, floor.hz);
    const first_i = @max(inside.i0, changed.i0) / cells_per_node;
    const first_j = @max(inside.j0, changed.j0) / cells_per_node;
    const last_i = @min(inside.i1 / cells_per_node, changed.i1 / cells_per_node + 1);
    const last_j = @min(inside.j1 / cells_per_node, changed.j1 / cells_per_node + 1);
    if (first_i > last_i or first_j > last_j) return;
    var plain: [terrain_grid.side]bool = undefined;
    for ((first_j -| 1) * cells_per_node..@min(terrain_grid.side, (last_j + 1) * cells_per_node)) |j| plain[j] = std.mem.allEqual(Style, styles.row(j), .natural);
    for (first_j..last_j + 1) |j| for (first_i..last_i + 1) |i| {
        const p = position(i, j);
        if (floor.clearance(p[0], p[1]) < spacing) continue;
        const height = &heights.items[(j - heights.j0) * heights.columns + i - heights.i0];
        const around = Window{
            .i0 = (i - 1) * cells_per_node,
            .i1 = (i + 1) * cells_per_node - 1,
            .j0 = (j - 1) * cells_per_node,
            .j1 = (j + 1) * cells_per_node - 1,
        };
        const near_water = if (water) |w| !around.clip(w).isEmpty() else false;
        const unpainted = for (plain[around.j0 .. around.j1 + 1]) |same| {
            if (!same) break false;
        } else true;
        if (unpainted) {
            height.* = field(.natural, p[0], p[1]);
            if (near_water) {
                var cells = around.cells();
                while (cells.next()) |c| {
                    if (wetAt(context, c)) {
                        height.* = 0;
                        break;
                    }
                }
            }
            continue;
        }
        var shares = std.EnumArray(Style, u8).initFill(0);
        var cells = around.cells();
        height.* = while (cells.next()) |c| {
            if (styles.at(c) == .smooth or (near_water and wetAt(context, c))) break 0;
            shares.getPtr(styles.at(c)).* += 1;
        } else blend(&shares, p) / @as(f32, @floatFromInt(around.cellCount()));
    };
}

fn blend(shares: *const std.EnumArray(Style, u8), p: terrain_grid.Point) f32 {
    var sum: f32 = 0;
    for (std.enums.values(Style)) |style| if (shares.get(style) != 0) {
        sum += @as(f32, @floatFromInt(shares.get(style))) * field(style, p[0], p[1]);
    };
    return sum;
}

pub fn level(heights: *const Heights, i: usize, j: usize) bool {
    return heights.node(i, j) == 0 and heights.node(i + 1, j) == 0 and heights.node(i, j + 1) == 0 and heights.node(i + 1, j + 1) == 0;
}

pub fn at(heights: *const Heights, x: f32, z: f32) f32 {
    const last: f32 = nodes - 1;
    const u = std.math.clamp((x + terrain_grid.half) / spacing, 0, last);
    const w = std.math.clamp((z + terrain_grid.half) / spacing, 0, last);
    const i: usize = @intFromFloat(@min(@floor(u), last - 1));
    const j: usize = @intFromFloat(@min(@floor(w), last - 1));
    const fx = u - @as(f32, @floatFromInt(i));
    const fz = w - @as(f32, @floatFromInt(j));
    const low = heights.node(i, j);
    const high = heights.node(i + 1, j + 1);
    const side = if (fx > fz) heights.node(i + 1, j) else heights.node(i, j + 1);
    return low + (side - low) * @max(fx, fz) + (high - side) * @min(fx, fz);
}

pub const Texel = extern struct { rise: f32, slope_x: f32, slope_z: f32, unused: f32 = 0 };

pub fn texel(heights: *const Heights, i: usize, j: usize) [4]f32 {
    const west = heights.node(i -| 1, j);
    const east = heights.node(@min(i + 1, nodes - 1), j);
    const north = heights.node(i, j -| 1);
    const south = heights.node(i, @min(j + 1, nodes - 1));
    return @bitCast(Texel{ .rise = heights.node(i, j), .slope_x = (east - west) / (2 * spacing), .slope_z = (south - north) / (2 * spacing) });
}

pub fn glsl() []const u8 {
    const ground_texels = @import("ground_texels.zig");
    return std.fmt.comptimePrint("const int reliefSpare = {d}, reliefWraps = {d}, reliefPerNode = {d}, reliefSkipped = {d}, reliefPlanes = {d};\nconst float reliefSpacing = {s};\n", .{
        ground_texels.node_spare, ground_texels.node_wraps, cells_per_node, 4 * terrain_grid.rise_tile * terrain_grid.rise_tile, ground_texels.planes, render_target.glslFloat(spacing),
    }) ++ @embedFile("relief.glsl");
}

const Dry = struct {
    fn wet(_: void, _: usize) bool {
        return false;
    }
};

fn testHeights(styles: *const Styles) !*Heights {
    const heights = try std.testing.allocator.create(Heights);
    heights.* = .{};
    build(heights, styles, .of(40, 30), null, {}, Dry.wet);
    return heights;
}

fn discard(heights: *Heights) void {
    heights.deinit();
    std.testing.allocator.destroy(heights);
}

test "natural relief inside the water window levels only nodes touching wet cells" {
    const Pond = struct {
        fn wet(cell: usize, c: usize) bool {
            return c == cell;
        }
    };
    var styles = Styles{};
    defer styles.deinit();
    const cell = terrain_grid.cellAt(1, -2).?;
    const floor = Floor.of(40, 30);
    const heights = try std.testing.allocator.create(Heights);
    heights.* = .{};
    defer discard(heights);
    build(heights, &styles, floor, Window.floor(floor.hx, floor.hz), cell, Pond.wet);
    styles.put(cell, .smooth);
    const expected = try testHeights(&styles);
    defer discard(expected);
    try std.testing.expectEqualDeep(expected.*, heights.*);
}

test "incremental relief matches a full rebuild at both cell offsets and floor edges" {
    var styles = Styles{};
    defer styles.deinit();
    const heights = try testHeights(&styles);
    defer discard(heights);
    const floor = Floor.of(40, 30);
    const bounds = Window.floor(floor.hx, floor.hz);
    for ([_]usize{ bounds.i0, bounds.i0 + 1, bounds.i1 - 1, bounds.i1 }, 0..) |i, offset| {
        for ([_]usize{ bounds.j0 + offset, bounds.j1 - offset }) |j| {
            var changed = Window.empty;
            changed.include(i, j);
            styles.put(terrain_grid.index(i, j), .rolling);
            refresh(heights, &styles, floor, null, changed, {}, Dry.wet);
            const expected = try testHeights(&styles);
            defer discard(expected);
            try std.testing.expectEqualDeep(expected.*, heights.*);
        }
    }
}

test "every style stays inside its own height and the floor's edge stays level" {
    var styles = Styles{};
    defer styles.deinit();
    for (std.enums.values(Style)) |style| {
        styles.fill(.floor(20, 15), style);
        const heights = try testHeights(&styles);
        defer discard(heights);
        var peak: f32 = 0;
        for (heights.items) |h| peak = @max(peak, @abs(h));
        try std.testing.expect(peak <= most(style));
        try std.testing.expect(style == .smooth or peak > 0.4 * most(style));
        for (0..81) |k| {
            const x = @as(f32, @floatFromInt(k)) / 2 - 20;
            for ([_]f32{ -15, 15 }) |z| try std.testing.expectEqual(0, at(heights, x, z));
        }
    }
    try std.testing.expect(most(.natural) < most(.rumpled) and most(.natural) < most(.rolling));
}

test "smoothed cells are level to their edges and the ground beyond keeps its shape" {
    var styles = Styles{};
    defer styles.deinit();
    const before = try testHeights(&styles);
    defer discard(before);
    var cells = Window.floor(20, 15).cells();
    while (cells.next()) |c| {
        const m = terrain_grid.center(c);
        if (@abs(m[0] - 3) < 2.2 and @abs(m[1] + 2) < 1.6) styles.put(c, .smooth);
    }
    const after = try testHeights(&styles);
    defer discard(after);
    for (0..160) |j| for (0..160) |i| {
        const x = @as(f32, @floatFromInt(i)) / 8 - 10;
        const z = @as(f32, @floatFromInt(j)) / 8 - 10;
        const c = terrain_grid.cellAt(x, z).?;
        if (styles.at(c) == .smooth) try std.testing.expectEqual(0, at(after, x, z));
        if (@abs(x - 3) > 2.2 + 2 * spacing or @abs(z + 2) > 1.6 + 2 * spacing) try std.testing.expectEqual(at(before, x, z), at(after, x, z));
    };
}
