const std = @import("std");
const terrain_grid = @import("terrain_grid.zig");
const render_target = @import("render_target.zig");

const Style = terrain_grid.Relief;
const Floor = terrain_grid.Floor;
const Window = terrain_grid.Window;

pub const cells_per_node = 2;
pub const spacing: f32 = cells_per_node * terrain_grid.cell;
pub const nodes = terrain_grid.side / cells_per_node + 1;
pub const Heights = [nodes * nodes]f32;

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

fn field(style: Style, x: f32, z: f32) f32 {
    var sum: f32 = 0;
    for (waves.get(style), 0..) |wave, k| {
        const turn: f32 = 0.6 + @as(f32, @floatFromInt(k));
        const c = @cos(turn) / wave.length;
        const s = @sin(turn) / wave.length;
        sum += wave.rise * noise(c * x - s * z + 17, s * x + c * z - 31);
    }
    return sum;
}

const Fields = std.EnumArray(Style, Heights);
var fields: Fields = undefined;
var fields_once = std.once(fillFields);

fn fillFields() void {
    for (std.enums.values(Style)) |style| for (fields.getPtr(style), 0..) |*h, n| {
        const p = position(n);
        h.* = field(style, p[0], p[1]);
    };
}

fn index(i: usize, j: usize) usize {
    return j * nodes + i;
}

fn position(n: usize) terrain_grid.Point {
    return .{ terrain_grid.cellEdge(n % nodes * cells_per_node), terrain_grid.cellEdge(n / nodes * cells_per_node) };
}

// Water and smoothed cells level every node they touch, so a painted patch is flat to its edge.
pub fn build(heights: *Heights, styles: *const [terrain_grid.count]Style, floor: Floor, water: ?Window, context: anytype, comptime wetAt: fn (@TypeOf(context), usize) bool) void {
    @memset(heights, 0);
    refresh(heights, styles, floor, water, Window.floor(floor.hx, floor.hz), context, wetAt);
}

pub fn refresh(heights: *Heights, styles: *const [terrain_grid.count]Style, floor: Floor, water: ?Window, changed: Window, context: anytype, comptime wetAt: fn (@TypeOf(context), usize) bool) void {
    fields_once.call();
    const inside = Window.floor(floor.hx, floor.hz);
    const first_i = @max(inside.i0, changed.i0) / cells_per_node;
    const first_j = @max(inside.j0, changed.j0) / cells_per_node;
    const last_i = @min(inside.i1 / cells_per_node, changed.i1 / cells_per_node + 1);
    const last_j = @min(inside.j1 / cells_per_node, changed.j1 / cells_per_node + 1);
    if (first_i > last_i or first_j > last_j) return;
    const natural: [terrain_grid.side]Style = @splat(.natural);
    var plain: [terrain_grid.side]bool = undefined;
    for ((first_j -| 1) * cells_per_node..@min(terrain_grid.side, (last_j + 1) * cells_per_node)) |j| plain[j] = std.mem.eql(Style, terrain_grid.row(styles, j), &natural);
    for (first_j..last_j + 1) |j| for (first_i..last_i + 1) |i| {
        const n = index(i, j);
        const p = position(n);
        if (floor.clearance(p[0], p[1]) < spacing) continue;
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
        if (unpainted and !near_water) {
            heights[n] = fields.getPtrConst(.natural)[n];
            continue;
        }
        var shares = std.EnumArray(Style, u8).initFill(0);
        var cells = around.cells();
        heights[n] = while (cells.next()) |c| {
            if (styles[c] == .smooth or (near_water and wetAt(context, c))) break 0;
            shares.getPtr(styles[c]).* += 1;
        } else blend(&shares, n) / @as(f32, @floatFromInt(around.cellCount()));
    };
}

fn blend(shares: *const std.EnumArray(Style, u8), n: usize) f32 {
    var sum: f32 = 0;
    for (std.enums.values(Style)) |style| sum += @as(f32, @floatFromInt(shares.get(style))) * fields.getPtrConst(style)[n];
    return sum;
}

pub fn level(heights: *const Heights, i: usize, j: usize) bool {
    return heights[index(i, j)] == 0 and heights[index(i + 1, j)] == 0 and heights[index(i, j + 1)] == 0 and heights[index(i + 1, j + 1)] == 0;
}

pub fn at(heights: *const Heights, x: f32, z: f32) f32 {
    const last: f32 = nodes - 1;
    const u = std.math.clamp((x + terrain_grid.half) / spacing, 0, last);
    const w = std.math.clamp((z + terrain_grid.half) / spacing, 0, last);
    const i: usize = @intFromFloat(@min(@floor(u), last - 1));
    const j: usize = @intFromFloat(@min(@floor(w), last - 1));
    const fx = u - @as(f32, @floatFromInt(i));
    const fz = w - @as(f32, @floatFromInt(j));
    const low = heights[index(i, j)];
    const high = heights[index(i + 1, j + 1)];
    const side = if (fx > fz) heights[index(i + 1, j)] else heights[index(i, j + 1)];
    return low + (side - low) * @max(fx, fz) + (high - side) * @min(fx, fz);
}

pub const Texel = extern struct { rise: f32, slope_x: f32, slope_z: f32, unused: f32 = 0 };

pub fn texel(heights: *const Heights, i: usize, j: usize) [4]f32 {
    const west = heights[index(i -| 1, j)];
    const east = heights[index(@min(i + 1, nodes - 1), j)];
    const north = heights[index(i, j -| 1)];
    const south = heights[index(i, @min(j + 1, nodes - 1))];
    return @bitCast(Texel{ .rise = heights[index(i, j)], .slope_x = (east - west) / (2 * spacing), .slope_z = (south - north) / (2 * spacing) });
}

pub fn glsl(comptime first_row: usize) []const u8 {
    return std.fmt.comptimePrint("const int reliefRow = {d}, reliefNodes = {d};\nconst float reliefSpacing = {s}, reliefHalf = {s};\n", .{
        first_row, nodes, render_target.glslFloat(spacing), render_target.glslFloat(terrain_grid.half),
    }) ++ @embedFile("relief.glsl");
}

const Dry = struct {
    fn wet(_: void, _: usize) bool {
        return false;
    }
};

fn testHeights(styles: *const [terrain_grid.count]Style) !*Heights {
    const heights = try std.testing.allocator.create(Heights);
    build(heights, styles, .of(40, 30), null, {}, Dry.wet);
    return heights;
}

test "incremental relief matches a full rebuild at both cell offsets and floor edges" {
    var styles: [terrain_grid.count]Style = @splat(.natural);
    const heights = try testHeights(&styles);
    defer std.testing.allocator.destroy(heights);
    const floor = Floor.of(40, 30);
    const bounds = Window.floor(floor.hx, floor.hz);
    for ([_]usize{ bounds.i0, bounds.i0 + 1, bounds.i1 - 1, bounds.i1 }, 0..) |i, offset| {
        for ([_]usize{ bounds.j0 + offset, bounds.j1 - offset }) |j| {
            var changed = Window.empty;
            changed.include(i, j);
            styles[terrain_grid.index(i, j)] = .rolling;
            refresh(heights, &styles, floor, null, changed, {}, Dry.wet);
            const expected = try testHeights(&styles);
            defer std.testing.allocator.destroy(expected);
            try std.testing.expectEqualSlices(f32, expected, heights);
        }
    }
}

test "every style stays inside its own height and the floor's edge stays level" {
    var styles: [terrain_grid.count]Style = undefined;
    for (std.enums.values(Style)) |style| {
        @memset(&styles, style);
        const heights = try testHeights(&styles);
        defer std.testing.allocator.destroy(heights);
        var peak: f32 = 0;
        for (heights) |h| peak = @max(peak, @abs(h));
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
    var styles: [terrain_grid.count]Style = @splat(.natural);
    const before = try testHeights(&styles);
    defer std.testing.allocator.destroy(before);
    for (&styles, 0..) |*style, c| {
        const m = terrain_grid.center(c);
        if (@abs(m[0] - 3) < 2.2 and @abs(m[1] + 2) < 1.6) style.* = .smooth;
    }
    const after = try testHeights(&styles);
    defer std.testing.allocator.destroy(after);
    for (0..160) |j| for (0..160) |i| {
        const x = @as(f32, @floatFromInt(i)) / 8 - 10;
        const z = @as(f32, @floatFromInt(j)) / 8 - 10;
        const c = terrain_grid.cellAt(x, z).?;
        if (styles[c] == .smooth) try std.testing.expectEqual(0, at(after, x, z));
        if (@abs(x - 3) > 2.2 + 2 * spacing or @abs(z + 2) > 1.6 + 2 * spacing) try std.testing.expectEqual(at(before, x, z), at(after, x, z));
    };
}
