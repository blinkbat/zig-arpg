const std = @import("std");
const terrain = @import("terrain.zig");
const grid_data = @import("terrain_grid.zig");
const placement = @import("placement.zig");
const world = @import("world.zig");
const masonry = @import("masonry.zig");
const wardrobe = @import("wardrobe.zig");
const Vector3 = @import("raylib").Vector3;

const Ground = terrain.Ground;
const CellId = grid_data.CellId;
const WaterKind = grid_data.WaterKind;
const Grid = grid_data.Grid;
const Axis = grid_data.Axis;
const Window = grid_data.Window;
const Point = grid_data.Point;

// Include cell centers inside the footprint. Climb along the nearest grid axis.
pub const Ramp = struct {
    box: masonry.Block,
    axis: Axis,
    lo: f32,
    hi: f32,
    from: f32,
    to: f32,

    pub fn of(grid: *const Grid, p: placement.Placement) ?Ramp {
        return fromFootprint(grid, footprint(&p));
    }

    fn footprint(p: *const placement.Placement) masonry.Block {
        return .{ .x = p.x, .z = p.z, .w = p.shape.w, .d = p.shape.d, .top = 0, .turn = .of(p.yaw) };
    }

    fn fromFootprint(grid: *const Grid, box: masonry.Block) ?Ramp {
        const run = box.turn.apply(1, 0);
        var r = Ramp{ .box = box, .axis = .nearest(run.x, run.y), .lo = std.math.inf(f32), .hi = -std.math.inf(f32), .from = 0, .to = 0 };
        var it = r.cells();
        while (it.next()) |c| {
            const s = r.along(grid_data.center(c));
            r.lo = @min(r.lo, s - grid_data.cell / 2);
            r.hi = @max(r.hi, s + grid_data.cell / 2);
        }
        if (r.hi < r.lo) return null;
        const across = if (r.axis == .x) box.z else box.x;
        r.from = gridRise(grid, r.point(r.lo - grid_data.cell / 2, across));
        r.to = gridRise(grid, r.point(r.hi + grid_data.cell / 2, across));
        return r;
    }

    fn along(r: Ramp, at: [2]f32) f32 {
        return if (r.axis == .x) at[0] else at[1];
    }

    fn point(r: Ramp, along_axis: f32, across: f32) [2]f32 {
        return if (r.axis == .x) .{ along_axis, across } else .{ across, along_axis };
    }

    pub fn covers(r: Ramp, c: usize) bool {
        const m = grid_data.center(c);
        return r.box.contains(m[0], m[1]);
    }

    pub fn slope(r: Ramp) f32 {
        return (r.to - r.from) / (r.hi - r.lo);
    }

    pub fn rise(r: Ramp, at: [2]f32) f32 {
        return std.math.lerp(r.from, r.to, @import("calc.zig").ramp(r.along(at), r.lo, r.hi));
    }

    pub fn shapeCell(r: Ramp, k: *terrain.Cell, c: usize) void {
        if (k.shallow) {
            k.shallow = false;
            k.water = -std.math.inf(f32);
        }
        k.y = r.rise(grid_data.center(c));
        k.gx = if (r.axis == .x) r.slope() else 0;
        k.gz = if (r.axis == .z) r.slope() else 0;
        k.wet = k.water > k.low();
    }

    pub fn cells(r: Ramp) Cells {
        const win = Window.around(r.box.x, r.box.z, r.box.extentX(), r.box.extentZ());
        return .{ .ramp = r, .all = win.cells() };
    }

    pub const Cells = struct {
        ramp: Ramp,
        all: Window.Each,

        pub fn next(it: *Cells) ?usize {
            while (it.all.next()) |c| if (it.ramp.covers(c)) return c;
            return null;
        }
    };
};

fn gridRise(grid: *const Grid, at: [2]f32) f32 {
    const c = grid_data.cellAt(at[0], at[1]) orelse return 0;
    return grid_data.levelRise(grid.levels.at(c));
}

pub const CliffEdge = struct {
    foot: usize,
    top: usize,
    dx: f32,
    dz: f32,

    pub fn midpoint(e: CliffEdge) [2]f32 {
        const m = grid_data.center(e.foot);
        return .{ m[0] + e.dx * grid_data.cell / 2, m[1] + e.dz * grid_data.cell / 2 };
    }

    pub fn pointAt(e: CliffEdge, x: f32, z: f32) [2]f32 {
        const m = e.midpoint();
        return .{ if (e.dx == 0) x else m[0], if (e.dz == 0) z else m[1] };
    }
};

pub fn cliffCells(p: placement.Placement, hx: f32, hz: f32) ?CliffEdge {
    const foot = grid_data.floorCell(p.x, p.z, hx, hz) orelse return null;
    const f = masonry.Turn.of(p.yaw).forward();
    const dx: f32, const dz: f32 = switch (Axis.nearest(f.x, f.y)) {
        .x => .{ std.math.sign(f.x), 0 },
        .z => .{ 0, std.math.sign(f.y) },
    };
    const top = grid_data.neighbor(foot, @intFromFloat(dx), @intFromFloat(dz)) orelse return null;
    return .{ .foot = foot, .top = top, .dx = dx, .dz = dz };
}

const cliff_cells = 1 + grid_data.grid_steps.len;

fn placementHeights(w: *const world.World, ground: ?*const Ground, cells: [cliff_cells]?usize) [cliff_cells]f32 {
    var heights: [cliff_cells]f32 = @splat(0);
    if (ground) |g| {
        for (cells, &heights) |cell_index, *height| {
            height.* = if (cell_index) |c| g.cells.at(c).y else 0;
        }
        return heights;
    }
    var points: [cliff_cells]?Point = @splat(null);
    for (cells, &points, &heights) |cell_index, *point, *height| {
        const c = cell_index orelse continue;
        point.* = grid_data.center(c);
        height.* = bedHeight(grid_data.levelRise(w.terrain.levels.at(c)), WaterKind.isShallow(w.terrain.water.at(c)));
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
    const here = grid_data.floorCell(x, z, w.halfX(), w.halfZ()) orelse return null;
    const m = grid_data.center(here);
    var cells: [cliff_cells]?usize = undefined;
    cells[0] = here;
    for (grid_data.grid_steps, cells[1..]) |step_ij, *nearby| nearby.* = grid_data.neighbor(here, step_ij[0], step_ij[1]);
    const heights = placementHeights(w, ground, cells);
    var best: ?f32 = null;
    var score: f32 = grid_data.climb;
    for (grid_data.grid_steps, cells[1..], heights[1..]) |step_ij, nearby, top_height| {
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

pub fn bedHeight(authored_height: f32, shallow: bool) f32 {
    return if (shallow) authored_height - grid_data.shallow_depth else authored_height;
}

pub fn rampYaw(g: *const Ground, x: f32, z: f32, reach: f32) ?f32 {
    const along_x = @abs(g.rise(x + reach, z) - g.rise(x - reach, z));
    const along_z = @abs(g.rise(x, z + reach) - g.rise(x, z - reach));
    if (@max(along_x, along_z) <= grid_data.climb) return null;
    return Axis.nearest(along_x, along_z).yaw();
}

pub const Ladder = struct {
    // Wall edge midpoint and inward unit normal.
    x: f32,
    z: f32,
    dx: f32,
    dz: f32,
    low: f32,
    high: f32,
    foot: CellId,
    top: CellId,
    id: u32 = 0,
    usable: bool = false,
    terrain_usable: bool = false,
    raised: bool = false,
    // Progress of a raised ladder's slide to the ground, null until it is dropped.
    drop: ?f32 = null,
    look: wardrobe.Tailor = .{},

    pub const stow_depth: f32 = 0.65;
    pub const section_rungs = 3;
    pub const drop_pull: f32 = 6.5;
    pub const lip_rise: f32 = 0.35;
    pub const rung_spacing: f32 = 0.30;
    pub const first_rung: f32 = 0.28;
    pub const rung_thickness: f32 = 0.05;
    pub const rail_inset: f32 = 0.07;
    pub const rail_half_span: f32 = 0.27;
    pub const foot_standoff = terrain.actor_radius + 0.02;
    pub const top_standoff = terrain.actor_radius + 0.05;
    pub const grip_reach = foot_standoff - rail_inset;

    pub fn of(p: placement.Placement, g: *const Ground) ?Ladder {
        const site = cliffCells(p, g.hx, g.hz) orelse return null;
        const x, const z = site.midpoint();
        return .{
            .x = x,
            .z = z,
            .dx = site.dx,
            .dz = site.dz,
            .low = g.cells.at(site.foot).y,
            .high = g.cells.at(site.top).y,
            .foot = @intCast(site.foot),
            .top = @intCast(site.top),
            .id = p.id,
            .raised = p.raised,
            .look = p.tailoring.of(partOf(p.raised)),
        };
    }

    pub fn cells(l: *const Ladder) [2]CellId {
        return .{ l.foot, l.top };
    }

    pub fn endpoint(l: Ladder, end: enum { foot, top }) Vector3 {
        const at = l.back(if (end == .foot) foot_standoff else -top_standoff);
        return .{ .x = at[0], .y = if (end == .foot) l.low else l.high, .z = at[1] };
    }

    pub fn back(l: Ladder, distance: f32) [2]f32 {
        return .{ l.x - l.dx * distance, l.z - l.dz * distance };
    }

    pub fn partOf(raised: bool) wardrobe.Part {
        return if (raised) .ladder_iron else .ladder_wood;
    }

    pub fn part(l: Ladder) wardrobe.Part {
        return partOf(l.raised);
    }

    pub fn down(l: Ladder) bool {
        return !l.raised or l.drop == 1;
    }

    pub fn droppable(l: Ladder) bool {
        return l.raised and l.drop == null and l.terrain_usable;
    }

    pub const Stack = struct {
        low: f32 = 0,
        rungs: usize = 0,
        fallen: f32 = 0,

        pub fn sections(s: Stack) usize {
            return 1 + (std.math.divCeil(usize, s.rungs, section_rungs) catch unreachable);
        }

        pub fn reach(s: Stack) f32 {
            return rungRise(s.rungs);
        }

        pub fn foot(s: Stack, section: usize) f32 {
            return s.low + rungRise(s.rungs -| section * section_rungs);
        }

        pub fn lift(s: Stack, section: usize) f32 {
            return @max(0, rungRise(@min(s.rungs, section * section_rungs)) - s.fallen);
        }

        fn rungRise(rungs: usize) f32 {
            return @as(f32, @floatFromInt(rungs)) * rung_spacing;
        }
    };

    pub fn stack(l: Ladder) Stack {
        var s = Stack{ .low = l.low, .rungs = @intFromFloat(@max(0, @round((l.high - stow_depth - l.low) / rung_spacing))) };
        const p = if (l.raised) l.drop orelse 0 else 1;
        s.fallen = s.reach() * p * p;
        return s;
    }

    pub fn hang(l: Ladder) f32 {
        const s = l.stack();
        return s.reach() - s.fallen;
    }

    pub fn dropTime(l: Ladder) f32 {
        return @sqrt(2 * l.stack().reach() / drop_pull);
    }

    pub fn advance(l: *Ladder, dt: f32) bool {
        return advanceProgress(&l.drop, dt, l.dropTime()) == .arrived;
    }
};

pub fn advanceProgress(progress: *?f32, dt: f32, duration: f32) enum { idle, moving, arrived } {
    const p = progress.* orelse return .idle;
    if (p == 1) return .idle;
    const next = @min(1, p + dt / duration);
    progress.* = next;
    return if (next == 1) .arrived else .moving;
}
