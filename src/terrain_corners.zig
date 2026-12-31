const std = @import("std");
const terrain = @import("terrain.zig");
const grid_data = @import("terrain_grid.zig");
const placement = @import("placement.zig");

const Cell = terrain.Cell;
const Ground = terrain.Ground;
const CellSet = grid_data.CellSet;
const Axis = grid_data.Axis;
const Window = grid_data.Window;
const Point = grid_data.Point;

pub const bend_points = 3;
pub const max_rim_points = grid_data.turns.len * bend_points;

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
        const short = if (diagonal) grid_data.cell / 2 else grid_data.cell * bevel[variation];
        const cut = Point{ if (x == .long) grid_data.cell * long[variation] else short, if (z == .long) grid_data.cell * long[variations - 1 - variation] else short };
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

    pub fn sides(p: Profile, q: Point) Point {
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

fn cornerShift(n: usize) u5 {
    return @intCast(n * corner_bits);
}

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

fn sameSurface(a: Cell, b: Cell) bool {
    return !a.sloped() and !b.sloped() and a.y == b.y and a.wet == b.wet and (!a.wet or a.water == b.water);
}

fn arm(g: *const Ground, c: usize, dx: isize, dz: isize, across_x: isize, across_z: isize, outer: Cell) Arm {
    const ahead = grid_data.neighbor(c, dx, dz) orelse return .tight;
    const across = grid_data.neighbor(ahead, across_x, across_z) orelse return .tight;
    if (!sameSurface(g.cells.at(c), g.cells.at(ahead))) return .tight;
    if (sameSurface(g.cells.at(c), g.cells.at(across))) return .diagonal;
    return if (sameSurface(outer, g.cells.at(across))) .long else .tight;
}

pub fn interiorCorners(half_extent: f32) struct { first: usize, end: usize } {
    const cells: usize = @intFromFloat(half_extent / grid_data.cell);
    return .{ .first = grid_data.side / 2 - cells + 1, .end = grid_data.side / 2 + cells };
}

const cliff_width = placement.cave_half_width;
const cliff_reach_squared = cliff_width * cliff_width + grid_data.cell * grid_data.cell;
const cliff_reach = @sqrt(cliff_reach_squared);

fn protectsCorner(at: Point, i: usize, j: usize) bool {
    const dx = grid_data.cellEdge(i) - at[0];
    const dz = grid_data.cellEdge(j) - at[1];
    return dx * dx + dz * dz <= cliff_reach_squared;
}

fn cliffAttachmentCorners(placements: []const placement.Placement, within: grid_data.Extent) CellSet {
    var protected = CellSet.empty;
    protected.reset(within);
    for (placements) |p| {
        if (!p.kind.cliff()) continue;
        const at = Point{ p.x, p.z };
        var corners_ = cliffJunctions(at).clip(within.window()).cells();
        while (corners_.next()) |c| {
            const i, const j = grid_data.coords(c);
            if (protectsCorner(at, i, j)) protected.set(c);
        }
    }
    return protected;
}

fn junctionCells(i: usize, j: usize) [grid_data.turns.len]usize {
    var around: [grid_data.turns.len]usize = undefined;
    for (grid_data.turns, &around) |d, *c| c.* = grid_data.index(i - @intFromBool(d[0] > 0), j - @intFromBool(d[1] > 0));
    return around;
}

fn junctionVariation(i: usize, j: usize) usize {
    const x = i -% grid_data.legacy_pad;
    const z = j -% grid_data.legacy_pad;
    return ((x *% 73) ^ (z *% 151) ^ (x *% z)) % variations;
}

const CliffCorners = struct {
    const span: usize = @as(usize, @intFromFloat(@ceil(2 * cliff_reach / grid_data.cell))) + 1;
    original: std.BoundedArray(struct { cell_index: usize, corners: u32 }, span * span * grid_data.turns.len) = .{},

    pub fn restore(edit: *const CliffCorners, g: *Ground) void {
        var i = edit.original.len;
        while (i > 0) {
            i -= 1;
            const old = edit.original.constSlice()[i];
            g.corners.put(old.cell_index, old.corners);
        }
    }
};

fn cornerWindow(g: *const Ground) Window {
    const columns = interiorCorners(g.hx);
    const rows = interiorCorners(g.hz);
    return .{ .i0 = columns.first, .i1 = columns.end - 1, .j0 = rows.first, .j1 = rows.end - 1 };
}

pub fn protectCliff(g: *Ground, p: placement.Placement) CliffCorners {
    var edit = CliffCorners{};
    if (g.flat) return edit;
    const at = Point{ p.x, p.z };
    var corners_ = cliffJunctions(at).clip(cornerWindow(g)).cells();
    while (corners_.next()) |c| {
        const i, const j = grid_data.coords(c);
        if (!protectsCorner(at, i, j)) continue;
        const around = junctionCells(i, j);
        var bent = false;
        for (around, 0..) |a, n| {
            const bits = corner_mask << cornerShift(n);
            if (g.corners.at(a) & bits == 0) continue;
            bent = true;
            break;
        }
        if (!bent) continue;
        for (around, 0..) |a, n| {
            edit.original.appendAssumeCapacity(.{ .cell_index = a, .corners = g.corners.at(a) });
            g.corners.ptr(a).* &= ~(corner_mask << cornerShift(n));
        }
        bendJunction(g, around, junctionVariation(i, j), false);
    }
    return edit;
}

pub fn buildCorners(g: *Ground, placements: []const placement.Placement, shaped_rows: *const [grid_data.side]Ground.ShapeRow) void {
    g.corners.reset(g.extent());
    if (g.flat) return;
    const shaped = g.geometryWindow() orelse return;
    const candidates = (Window{ .i0 = shaped.i0, .i1 = shaped.i1 + 1, .j0 = shaped.j0, .j1 = shaped.j1 + 1 }).clip(cornerWindow(g));
    if (candidates.isEmpty()) return;
    var protected = cliffAttachmentCorners(placements, g.extent());
    defer protected.deinit();
    var ladder_corners = CellSet.empty;
    defer ladder_corners.deinit();
    ladder_corners.reset(g.extent());
    for (g.ladders.constSlice()) |l| for ([_]usize{ l.foot, l.top }) |endpoint| {
        var corners_ = junctionsOf(endpoint).clip(candidates).cells();
        while (corners_.next()) |corner| ladder_corners.set(corner);
    };
    for (candidates.j0..candidates.j1 + 1) |j| {
        const start = @max(candidates.i0, @min(shaped_rows[j - 1].first, shaped_rows[j].first));
        const end = @min(candidates.i1, @max(shaped_rows[j - 1].end, shaped_rows[j].end));
        if (start > end) continue;
        for (start..end + 1) |i| {
            const corner = grid_data.index(i, j);
            if (ladder_corners.isSet(corner)) continue;
            buildJunction(g, i, j, !protected.isSet(corner));
        }
    }
}

fn buildJunction(g: *Ground, i: usize, j: usize, can_round: bool) void {
    const around = junctionCells(i, j);
    const first = g.cells.at(around[0]);
    if (sameSurface(first, g.cells.at(around[1])) and sameSurface(first, g.cells.at(around[2])) and sameSurface(first, g.cells.at(around[3]))) return;
    bendJunction(g, around, junctionVariation(i, j), can_round);
}

pub fn junctionsOf(c: usize) Window {
    const i, const j = grid_data.coords(c);
    return .{ .i0 = i, .i1 = i + 1, .j0 = j, .j1 = j + 1 };
}

pub fn junctionsTouching(cells: Window) Window {
    return .{ .i0 = cells.i0 -| 1, .i1 = cells.i1 + 2, .j0 = cells.j0 -| 1, .j1 = cells.j1 + 2 };
}

pub fn cliffJunctions(at: Point) Window {
    return .around(at[0], at[1], cliff_reach, cliff_reach);
}

pub const Fixed = union(enum) { ladder: Window, cliff: Point };

pub fn rebuildJunctions(g: *Ground, junctions: Window, fixed: []const Fixed) void {
    var corners_ = junctions.clip(cornerWindow(g)).cells();
    next: while (corners_.next()) |c| {
        const i, const j = grid_data.coords(c);
        for (junctionCells(i, j), 0..) |a, n| g.corners.ptr(a).* &= ~(corner_mask << cornerShift(n));
        var can_round = true;
        for (fixed) |f| switch (f) {
            .ladder => |held| if (held.containsCell(c)) continue :next,
            .cliff => |at| if (protectsCorner(at, i, j)) {
                can_round = false;
            },
        };
        buildJunction(g, i, j, can_round);
    }
}

fn setBend(g: *Ground, c: usize, n: usize, profile: usize) void {
    const code: u32 = @intCast(1 + profile);
    g.corners.ptr(c).* |= code << cornerShift(n);
}

fn bendJunction(g: *Ground, around: [4]usize, variation: usize, can_round: bool) void {
    const round_dry = can_round and for (around) |c| {
        if (g.cells.at(c).wet or g.cells.at(c).sloped()) break false;
    } else true;
    var rounded = false;
    var terrace: ?struct { n: usize, y: f32, outside: Axis } = null;
    for (around, grid_data.turns, 0..) |c, d, n| {
        const core = g.cells.at(c);
        const x_cell = around[n ^ 3];
        const z_cell = around[n ^ 1];
        const across_x = g.cells.at(x_cell);
        const across_z = g.cells.at(z_cell);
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
        const diagonal = g.cells.at(around[(n + 2) % 4]);
        const round_corner = can_round and !core.wet and !across_x.wet and !diagonal.sloped();
        if (!sameSurface(across_x, diagonal)) {
            if (sameSurface(core, diagonal)) {
                if (if (core.wet != across_x.wet) !core.wet else core.y < across_x.y) continue;
            } else if (!round_corner) continue;
        }
        const x_arm = arm(g, c, -d[0], 0, 0, d[1], across_x);
        const z_arm = arm(g, c, 0, -d[1], d[0], 0, across_x);
        setBend(g, c, n, profileIndex(x_arm, z_arm, variation, round_corner));
        rounded = true;
    }
    if (!rounded) if (terrace) |t| {
        const profile = if (t.outside == .x) profileIndex(.tight, .tight, variation, true) else z_profile_start + variation;
        setBend(g, around[t.n], t.n, profile);
    };
}

pub fn bend(g: *const Ground, c: usize, n: usize) ?Bend {
    const code = (g.corners.at(c) >> cornerShift(n)) & corner_mask;
    if (code == 0) return null;
    const profile = code - 1;
    const dx, const dz = grid_data.turns[n];
    const outside = if (profile < z_profile_start) grid_data.neighbor(c, dx, 0).? else grid_data.neighbor(c, 0, dz).?;
    return .{ .corner = grid_data.cornerOf(c, n), .sign = grid_data.turnSign(n), .profile = profiles[profile], .outside = outside };
}

pub fn surfaceCell(g: *const Ground, x: f32, z: f32) ?usize {
    const c = grid_data.floorCell(x, z, g.hx, g.hz) orelse return null;
    return bentCell(g, c, .{ x, z });
}

pub fn bentCell(g: *const Ground, c: usize, at: Point) usize {
    if (g.corners.at(c) != 0) for (0..grid_data.turns.len) |n| {
        const b = g.bend(c, n) orelse continue;
        if (b.profile.clipped((b.corner - at) * b.sign)) return b.outside;
    };
    return c;
}
