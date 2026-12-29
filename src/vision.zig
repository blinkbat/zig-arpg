const World = @import("world.zig").World;
const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const workers = @import("workers.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");

const v = V.init;
const terrain = arena.terrain;
const V = rl.Vector3;

pub const side = 2 * @as(comptime_int, @intFromFloat(@ceil(terrain_grid.max_floor / 2 / cell_size))) + 4;
pub const cell_size = 0.125;
pub const span: f32 = side * cell_size;
pub const uv_origin: f32 = 0.5;
const lattice = terrain.CenteredGrid(side, cell_size);
pub const day_radius: f32 = 13;
pub const fire_reach: f32 = 4.5;
pub const falloff_fraction: f32 = 0.5;
pub const murk_reach: f32 = 1.22;
pub const lantern_radius: f32 = 5.5;
pub const blind_radius: f32 = 0.8;

const allocator = if (@import("builtin").is_test) std.testing.allocator else std.heap.page_allocator;

const Pixels = [side * side]rl.Color;
pub const RowVersions = [side]u64;

pub const Bounds = struct {
    x0: usize = 0,
    x1: usize = side,
    y0: usize = 0,
    y1: usize = side,

    pub fn forGround(ground: *const terrain.Ground) Bounds {
        const pad = day_radius + cell_size;
        const left = CellRange.cover(-ground.hx - pad, 0).start;
        const top = CellRange.cover(-ground.hz - pad, 0).start;
        return .{ .x0 = left, .x1 = side - left, .y0 = top, .y1 = side - top };
    }

    pub fn width(b: Bounds) usize {
        return b.x1 - b.x0;
    }

    pub fn height(b: Bounds) usize {
        return b.y1 - b.y0;
    }

    fn count(b: Bounds) usize {
        return b.width() * b.height();
    }

    pub fn index(b: Bounds, x: usize, y: usize) usize {
        return (y - b.y0) * b.width() + x - b.x0;
    }

    fn sample(b: Bounds, pixels: []const rl.Color, x: usize, y: usize) rl.Color {
        if (pixels.len == 0 or x < b.x0 or x >= b.x1 or y < b.y0 or y >= b.y1) return .blank;
        return pixels[b.index(x, y)];
    }
};

const RowChange = struct {
    previous: u64 = 0,
    previous_columns: [2]u16 = .{ 0, 0 },
    before: u64 = 0,
    after: u64 = 0,
    columns: [2]u16 = .{ 0, 0 },
};

pub const TerrainFade = struct {
    pub const unrestricted = TerrainFade{ .full_view = true };
    full_view: bool = false,
    pixels: []rl.Color = &.{},
    bounds: Bounds = .{},
    versions: RowVersions = undefined,
    pending: [side]bool = @splat(false),
    unsettled: [side][2]u16 = undefined,
    source: ?*const Vision = null,
    map: u64 = 0,
    time: f32 = 0,
    pub const seconds: f32 = 0.22;
    const chunk = 64;
    const chunks = (side + chunk - 1) / chunk;

    fn scanRange(change: *const RowChange, before: u64, after: u64, unsettled: ?[2]u16) [2]u16 {
        if (before == after) return unsettled.?;
        if (change.after != after) return .{ 0, chunks };
        var columns = change.columns;
        if (change.before != before) {
            if (change.previous != before or change.previous_columns[1] == 0) return .{ 0, chunks };
            columns[0] = @min(columns[0], change.previous_columns[0]);
            columns[1] = @max(columns[1], change.previous_columns[1]);
        }
        const first = columns[0] / chunk;
        const end = (columns[1] - 1) / chunk + 1;
        const pending = unsettled orelse return .{ first, end };
        return .{ @min(first, pending[0]), @max(end, pending[1]) };
    }

    pub fn deinit(f: *TerrainFade) void {
        allocator.free(f.pixels);
        f.* = .{};
    }

    pub fn update(f: *TerrainFade, fog: *const Vision, time: f32, map: u64) ?Bounds {
        const bounds = fog.bounds;
        if (f.source != fog or f.map != map or time < f.time or !std.meta.eql(f.bounds, bounds)) {
            if (f.pixels.len != bounds.count()) {
                f.deinit();
                f.pixels = allocator.alloc(rl.Color, bounds.count()) catch @panic("Out of memory for terrain fog");
            }
            if (fog.pixels.len == 0) @memset(f.pixels, .blank) else @memcpy(f.pixels, fog.pixels);
            f.bounds = bounds;
            f.versions = fog.row_versions;
            @memset(&f.pending, false);
            f.source = fog;
            f.map = map;
            f.time = time;
            return bounds;
        }
        const same_tick = time == f.time;
        if (same_tick and changedRows(&f.versions, &fog.row_versions) == null) return null;
        const advance: u8 = @intFromFloat(@min(255, @floor(time * (255 / seconds)) - @floor(f.time * (255 / seconds))));
        f.time = time;
        var dirty = Bounds{ .x0 = side, .x1 = 0, .y0 = side, .y1 = 0 };
        for (f.versions[bounds.y0..bounds.y1], fog.row_versions[bounds.y0..bounds.y1], f.pending[bounds.y0..bounds.y1], f.unsettled[bounds.y0..bounds.y1], bounds.y0..) |*version, target_version, *pending, *unsettled, row| {
            const changed = version.* != target_version;
            if (!changed and (!pending.* or same_tick)) continue;
            const scan = scanRange(&fog.row_changes[row], version.*, target_version, if (pending.*) unsettled.* else null);
            version.* = target_version;
            pending.* = false;
            unsettled.* = .{ chunks, 0 };
            const delta: @Vector(4, u8) = @splat(advance);
            const first_chunk = @max(scan[0], bounds.x0 / chunk);
            const end_chunk = @min(scan[1], (bounds.x1 + chunk - 1) / chunk);
            for (first_chunk..end_chunk) |c| {
                const column = @max(c * chunk, bounds.x0);
                const limit = @min((c + 1) * chunk, bounds.x1);
                const start = bounds.index(column, row);
                const pixels = f.pixels[start..][0 .. limit - column];
                const targets = if (fog.pixels.len == 0) &.{} else fog.pixels[start..][0..pixels.len];
                if (targets.len == 0) {
                    if (std.mem.allEqual(u8, std.mem.sliceAsBytes(pixels), 0)) continue;
                } else if (std.mem.eql(u8, std.mem.sliceAsBytes(pixels), std.mem.sliceAsBytes(targets))) continue;
                if (!same_tick and advance == 0) {
                    pending.* = true;
                    unsettled.* = scan;
                    break;
                }
                dirty.x0 = @min(dirty.x0, column);
                dirty.x1 = @max(dirty.x1, limit);
                dirty.y0 = @min(dirty.y0, row);
                dirty.y1 = row + 1;
                if (same_tick) {
                    if (targets.len == 0) @memset(pixels, .blank) else @memcpy(pixels, targets);
                    continue;
                }
                var left = false;
                for (pixels, 0..) |*pixel, i| {
                    const target: rl.Color = if (targets.len == 0) .blank else targets[i];
                    const current: @Vector(4, u8) = @bitCast(pixel.*);
                    const goal: @Vector(4, u8) = @bitCast(target);
                    const next = @min(@max(goal, current -| delta), current +| delta);
                    pixel.* = @bitCast(next);
                    left = left or @reduce(.Or, next != goal);
                }
                if (left) {
                    pending.* = true;
                    unsettled[0] = @min(unsettled[0], @as(u16, @intCast(c)));
                    unsettled[1] = @as(u16, @intCast(c)) + 1;
                }
            }
        }
        return if (dirty.y0 < dirty.y1) dirty else null;
    }

    pub fn opacity(f: *const TerrainFade, pos: V) f32 {
        return f.blend(pos, object_channels.live);
    }

    pub fn groundOpacity(f: *const TerrainFade, pos: V) f32 {
        return f.blend(pos, ground_channels.live);
    }

    fn blend(f: *const TerrainFade, pos: V, comptime live: []const u8) f32 {
        if (f.full_view) return 1;
        if (pixelIndex(pos) == null) return 0;
        const u = std.math.clamp(lattice.at(pos.x) - 0.5, 0, side - 1);
        const w = std.math.clamp(lattice.at(pos.z) - 0.5, 0, side - 1);
        const i: usize = @intFromFloat(u);
        const j: usize = @intFromFloat(w);
        const right: usize = @min(i + 1, side - 1);
        const far: usize = @min(j + 1, side - 1);
        const a = std.math.lerp(calc.fromByte(@field(f.bounds.sample(f.pixels, i, j), live)), calc.fromByte(@field(f.bounds.sample(f.pixels, right, j), live)), u - @floor(u));
        const b = std.math.lerp(calc.fromByte(@field(f.bounds.sample(f.pixels, i, far), live)), calc.fromByte(@field(f.bounds.sample(f.pixels, right, far), live)), u - @floor(u));
        return std.math.lerp(a, b, w - @floor(w));
    }
};

test "an unrestricted render leaves exploration and lantern sight alone" {
    var fog = Vision{};
    defer fog.deinit();
    const area = try arena.testArena();
    defer area.destroy();
    fog.setPhase(midnight, null);
    const pos = V.init(0, 0, 0);
    const far = V.init(0, 0, 22);
    try std.testing.expectEqual(@as(f32, 0), fog.renderOpacity(pos, far, null, area));
    try std.testing.expectEqual(@as(f32, 1), fog.renderOpacity(pos, far, &TerrainFade.unrestricted, area));
    try std.testing.expectEqual(@as(f32, 1), fog.groundRenderOpacity(far, &TerrainFade.unrestricted));
    try std.testing.expect(!fog.everything and !fog.canSee(pos, far, area));
}

// Games and capture fixtures can be copied, reset, and rendered out of order.
pub fn changedRows(uploaded: *const RowVersions, current: *const RowVersions) ?struct { first: usize, end: usize } {
    const first = std.mem.indexOfDiff(u64, uploaded, current) orelse return null;
    var end: usize = side;
    while (uploaded[end - 1] == current[end - 1]) end -= 1;
    return .{ .first = first, .end = end };
}

const CellRange = struct {
    start: usize,
    end: usize,

    fn cover(lo: f32, hi: f32) CellRange {
        return .{ .start = @intFromFloat(std.math.clamp(lattice.first(lo), 0, side)), .end = @intFromFloat(std.math.clamp(lattice.first(hi) + 1, 0, side)) };
    }

    fn maxCover(comptime reach: f32) usize {
        return 2 * @as(usize, @intFromFloat(@ceil(reach / cell_size))) + 2;
    }

    fn swept(a: f32, b: f32, radius: f32) CellRange {
        return cover(@min(a, b) - radius, @max(a, b) + radius);
    }

    fn intersection(a: CellRange, b: CellRange) ?CellRange {
        const start = @max(a.start, b.start);
        const end = @min(a.end, b.end);
        return if (start < end) .{ .start = start, .end = end } else null;
    }
};

fn circleSpan(a: V, b: V, z: f32, radius: f32) ?CellRange {
    var lo: f32 = std.math.inf(f32);
    var hi: f32 = -std.math.inf(f32);
    for ([_]V{ a, b }) |c| {
        const dz = z - c.z;
        const half2 = radius * radius - dz * dz;
        if (half2 <= 0) continue;
        const half = @sqrt(half2);
        lo = @min(lo, c.x - half);
        hi = @max(hi, c.x + half);
    }
    if (lo > hi) return null;
    return CellRange.cover(lo, hi);
}

fn pixelIndex(p: V) ?usize {
    return lattice.cellAt(p.x, p.z);
}

pub const cellCenter = lattice.center;

fn pixelCenter(i: usize) V {
    const ij = lattice.coords(i);
    return V.init(cellCenter(ij[0]), 0, cellCenter(ij[1]));
}

const daylight_slope: f32 = 1.65;
const dusk_elevation = -0.5 / daylight_slope;

pub fn daylight(elevation: f32) f32 {
    return std.math.clamp(0.5 + elevation * daylight_slope, 0, 1);
}

pub fn sightReach(phase: f32) f32 {
    const climb = calc.ramp(sunElevation(phase), dusk_elevation, 1);
    return std.math.lerp(lantern_radius, day_radius, calc.ease(climb, 0, 1));
}

const hours_per_day = 24;
pub const noon: f32 = 0.25;
pub const midnight: f32 = noon + 0.5;
pub const morning: f32 = 0.18;
pub const early_afternoon: f32 = 0.3;
pub const afternoon: f32 = 0.43;
pub const dusk: f32 = 0.49;
pub const evening: f32 = 0.69;
pub const late_night: f32 = 0.77;
pub const six_hours: f32 = 6.0 / @as(f32, hours_per_day);

pub fn hourOf(phase: f32) f32 {
    return @mod((phase - noon) * hours_per_day + hours_per_day / 2, hours_per_day);
}

pub fn phaseAtHour(hour: f32) f32 {
    return @mod(noon + (hour - hours_per_day / 2) / hours_per_day, 1);
}

pub fn sunElevation(phase: f32) f32 {
    return @sin(phase * std.math.tau);
}

fn falloff(distance: f32, reach: f32) f32 {
    return calc.ease(reach - distance, 0, reach * falloff_fraction);
}

fn poolSight(reach: f32) f32 {
    return calc.ramp(reach, blind_radius, lantern_radius);
}

pub const Channels = struct { explored: []const u8, live: []const u8 };
pub const ground_channels = Channels{ .explored = "r", .live = "g" };
pub const object_channels = Channels{ .explored = "b", .live = "a" };

const Sight = struct {
    ground: u8 = 0,
    object: u8 = 0,

    fn record(s: Sight, pixel: *rl.Color) void {
        inline for (.{ ground_channels, object_channels }, .{ s.ground, s.object }) |channels, seen| {
            @field(pixel, channels.live) = seen;
            @field(pixel, channels.explored) = @max(@field(pixel, channels.explored), seen);
        }
    }
};

const PoolMask = struct {
    const width = CellRange.maxCover(day_radius);
    const Row = struct {
        keys: [width]u32 = @splat(0),
        values: [width]f32 = undefined,

        fn sample(row: *Row, light: *const arena.LocationLight, at: V, x: usize, z: usize, night: f32) f32 {
            const key: u32 = @intCast(1 + z * side + x);
            const slot = x % width;
            if (row.keys[slot] != key) {
                row.values[slot] = light.sightAt(at, 1);
                row.keys[slot] = key;
            }
            return if (light.night) night * row.values[slot] else row.values[slot];
        }
    };

    light: ?arena.LocationLight = null,
    rows: [width]Row = @splat(.{}),
    active: CellRange = .{ .start = 0, .end = 0 },

    fn rowFor(mask: *PoolMask, z: usize) ?*Row {
        if (z < mask.active.start or z >= mask.active.end) return null;
        return &mask.rows[z % width];
    }

    fn prepare(mask: *PoolMask, pools: []const *const arena.LocationLight, range: CellRange) ?*PoolMask {
        if (pools.len != 1 or pools[0].path.len == 0 or range.end - range.start > width) return null;
        mask.active = range;
        const light = pools[0];
        if (mask.light) |*last| {
            if (last.pos.x == light.pos.x and last.pos.z == light.pos.z and last.half_w == light.half_w and last.half_d == light.half_d and
                last.roundness == light.roundness and last.fade == light.fade and
                std.mem.eql(u8, std.mem.sliceAsBytes(last.path.constSlice()), std.mem.sliceAsBytes(light.path.constSlice()))) return mask;
        }
        mask.light = light.*;
        for (&mask.rows) |*row| @memset(&row.keys, 0);
        return mask;
    }
};

var pool_mask = PoolMask{};

const Grid = struct {
    geometry: *const arena.visibility.EyeSection,
    column_blocks: *const arena.SightBlocks,
    row_blocks: *const arena.SightBlocks,
    terrain_eye: ?f32,
    column: usize,
    fires: *const FireLines,
    fire_row: *const FireRow,
    pools: []const *const arena.LocationLight,
    pool_row: ?*PoolMask.Row,
    row: usize,

    fn coverage(g: Grid, origin: V, at: V) arena.Coverage {
        return g.geometry.gridSightCoverage(origin, at, g.column_blocks.view(), g.row_blocks.view());
    }
};

const FireIndex = std.math.IntFittingRange(0, arena.max_braziers - 1);
const FireSet = std.StaticBitSet(arena.max_braziers);

const fire_cells = CellRange.maxCover(fire_reach);
const FireAxisCache = struct {
    const Valid = std.StaticBitSet(fire_cells);
    const Masks = struct {
        storage: []u64,
        cells: [fire_cells]arena.SightBlocks.View = undefined,
    };
    masks: [arena.max_braziers]?*Masks = @splat(null),
    valid: [arena.max_braziers]Valid = @splat(.initEmpty()),

    fn fill(cache: *FireAxisCache, comptime axis: terrain.Axis, geometry: arena.visibility.EyeSection, i: usize, fire: V, base: usize, range: CellRange, candidates: *?arena.SightBlocks) void {
        const stride = geometry.maskWords();
        const words = fire_cells * stride;
        if (cache.masks[i]) |old| if (old.storage.len != words) cache.release(i);
        const masks = cache.masks[i] orelse held: {
            const created = std.heap.page_allocator.create(Masks) catch @panic("Out of memory for fire sight");
            created.* = .{ .storage = std.heap.page_allocator.alloc(u64, words) catch @panic("Out of memory for fire sight") };
            cache.masks[i] = created;
            cache.valid[i] = .initEmpty();
            break :held created;
        };
        var needed = Valid.initEmpty();
        needed.setRangeValue(.{ .start = range.start - base, .end = range.end - base }, true);
        const missing = needed.differenceWith(cache.valid[i]);
        if (missing.count() == 0) return;
        if (candidates.* == null) {
            const extent = V.init(fire_reach, 0, fire_reach);
            candidates.* = geometry.revealCandidates(fire, fire.subtract(extent), fire.add(extent));
        }
        const origin = if (axis == .x) fire.x else fire.z;
        var cells = missing.iterator(.{});
        while (cells.next()) |cell| {
            const mask = geometry.revealAxis(axis, origin, cellCenter(base + cell), &candidates.*.?);
            masks.cells[cell] = mask.copyTo(masks.storage[cell * stride ..][0..stride]);
        }
        cache.valid[i].setUnion(needed);
    }

    fn release(cache: *FireAxisCache, i: usize) void {
        const masks = cache.masks[i] orelse return;
        std.heap.page_allocator.free(masks.storage);
        std.heap.page_allocator.destroy(masks);
        cache.masks[i] = null;
        cache.valid[i] = .initEmpty();
    }
};

const FireCache = struct {
    held: FireSet = .initEmpty(),
    columns: FireAxisCache = .{},
    rows: FireAxisCache = .{},
    revision: arena.Arena.SightRevision = .{},

    fn retain(cache: *FireCache, active: FireSet) void {
        const retired = cache.held.differenceWith(active);
        var idle = retired.iterator(.{});
        while (idle.next()) |i| {
            cache.columns.release(i);
            cache.rows.release(i);
        }
        cache.held = active;
    }

    fn sync(cache: *FireCache, area: *const arena.Arena) void {
        const revision = area.sightRevision();
        if (cache.revision.eql(revision)) return;
        cache.columns.valid = @splat(.initEmpty());
        cache.rows.valid = @splat(.initEmpty());
        cache.revision = revision;
    }
};

var fire_cache = FireCache{};

fn fireCanReachObserver(observer: V, fire: V) bool {
    const limit = day_radius + fire_reach;
    return calc.distSquaredXZ(observer, fire) <= limit * limit;
}

fn withinFireReach(fire: V, at: V) ?f32 {
    const d2 = calc.distSquaredXZ(fire, at);
    return if (d2 < fire_reach * fire_reach) d2 else null;
}

const FireLines = struct {
    const Line = struct { geometry: arena.visibility.EyeSection, base_column: usize, base_row: usize };
    by_fire: [arena.max_braziers]Line = undefined,
    by_column: [side]FireSet = undefined,
    active: std.BoundedArray(FireIndex, arena.max_braziers) = .{},

    fn prepare(lines: *FireLines, observer: V, columns: CellRange, rows: CellRange, geometry: arena.visibility.Geometry) void {
        fire_cache.sync(geometry.area);
        @memset(lines.by_column[columns.start..columns.end], .initEmpty());
        lines.active.len = 0;
        for (geometry.area.braziers(), 0..) |brazier, i| {
            const fire = brazier.pos;
            if (brazier.heat == 0 or !fireCanReachObserver(observer, fire)) continue;
            const near_columns = CellRange.cover(fire.x - fire_reach, fire.x + fire_reach);
            const near_rows = CellRange.cover(fire.z - fire_reach, fire.z + fire_reach);
            const visible_columns = near_columns.intersection(columns) orelse continue;
            const visible_rows = near_rows.intersection(rows) orelse continue;
            lines.active.appendAssumeCapacity(@intCast(i));
            const section = geometry.forSource(fire, .{ .brazier = i });
            lines.by_fire[i] = .{ .geometry = section, .base_column = near_columns.start, .base_row = near_rows.start };
            for (lines.by_column[visible_columns.start..visible_columns.end]) |*near| near.set(i);
            var candidates: ?arena.SightBlocks = null;
            fire_cache.columns.fill(.x, section, i, fire, near_columns.start, visible_columns, &candidates);
            fire_cache.rows.fill(.z, section, i, fire, near_rows.start, visible_rows, &candidates);
        }
        var held = FireSet.initEmpty();
        for (lines.active.constSlice()) |i| held.set(i);
        fire_cache.retain(held);
    }

    fn coverage(lines: *const FireLines, fire_row: *const FireRow, i: usize, fire: V, at: V, x: usize) arena.Coverage {
        const line = &lines.by_fire[i];
        const row = fire_row.row[i];
        return line.geometry.gridSightCoverage(fire, at, fire_cache.columns.masks[i].?.cells[x - line.base_column], row.*);
    }
};

// Each band owns its rows. Only near fires have row entries.
const FireRow = struct {
    any: bool = false,
    row: [arena.max_braziers]*const arena.SightBlocks.View = undefined,
    near: FireSet = .initEmpty(),

    fn prepare(r: *FireRow, lines: *const FireLines, z: usize, braziers: []const arena.Brazier) void {
        r.near = .initEmpty();
        r.any = false;
        const world_z = cellCenter(z);
        for (lines.active.constSlice()) |i| {
            if (@abs(world_z - braziers[i].pos.z) >= fire_reach) continue;
            r.near.set(i);
            r.any = true;
            r.row[i] = &fire_cache.rows.masks[i].?.cells[z - lines.by_fire[i].base_row];
        }
    }
};

const ray_count = 1024;
const angular_scale = @as(f32, ray_count) / (2.0 * std.math.pi);
const cliff_directions = directions: {
    @setEvalBranchQuota(10_000);
    var directions: [ray_count][2]f32 = undefined;
    for (&directions, 0..) |*dir, slot| {
        const angle = @as(f32, @floatFromInt(slot)) / angular_scale;
        dir.* = .{ @cos(angle), @sin(angle) };
    }
    break :directions directions;
};
const cliff_taps = 8;
var cliff_ranges: [ray_count]f32 = undefined;
var overlooked_from: [2]f32 = .{ std.math.nan(f32), 0 };
var overlooked_height: f32 = 0;
var overlooked_map: u64 = 0;
var overlooked_radius: f32 = 0;
var nearby_cliffs: bool = false;
const CliffWindow = struct { near: f32, far: f32 };
var cliff_windows: [ray_count]CliffWindow = undefined;
var cliff_octants: [8]CliffWindow = undefined;
var windows_ready = false;

fn cliffRange(origin: [2]f32, height: f32, slot: usize, area: *arena.Arena) f32 {
    const range = &cliff_ranges[slot];
    if (range.* >= 0) return range.*;
    const dx, const dz = cliff_directions[slot];
    const ground = area.groundMap();
    range.* = day_radius + terrain.cell;
    var step: usize = 0;
    while (@as(f32, @floatFromInt(step)) * cell_size < overlooked_radius) : (step += 1) {
        var near = @as(f32, @floatFromInt(step)) * cell_size;
        var far = near + cell_size;
        if (ground.staysBelowUntil(origin, dx, dz, far, height)) |clear| {
            step = @max(step, @as(usize, @intFromFloat(@ceil(clear / cell_size))) -| 2);
            continue;
        }
        if (ground.rise(origin[0] + dx * far, origin[1] + dz * far) <= height) continue;
        for (0..4) |_| {
            const mid = (near + far) * 0.5;
            if (ground.rise(origin[0] + dx * mid, origin[1] + dz * mid) > height) far = mid else near = mid;
        }
        range.* = (near + far) * 0.5;
        break;
    }
    return range.*;
}

fn sampleCliffRange(origin: [2]f32, height: f32, index: i32, distance: f32, area: *arena.Arena) f32 {
    return 1 - calc.ease(distance - cliffRange(origin, height, @intCast(@mod(index, ray_count)), area), 0, terrain.cell);
}

fn overlook(origin: V, height: f32, radius: f32, area: *arena.Arena) void {
    const from = [2]f32{ origin.x, origin.z };
    const limit = @min(day_radius, radius);
    if (overlooked_radius >= limit and std.meta.eql(overlooked_from, from) and overlooked_height == height and overlooked_map == area.groundMap().serial) return;
    overlooked_radius = @ceil(limit / cell_size) * cell_size;
    nearby_cliffs = area.groundMap().mayRiseAbove(from[0], from[1], overlooked_radius + cell_size, height);
    if (nearby_cliffs) @memset(&cliff_ranges, -1);
    overlooked_from = from;
    overlooked_height = height;
    overlooked_map = area.groundMap().serial;
    windows_ready = false;
}

// Outside the blended cliff range, all samples agree.
fn overlookAll(origin: V, height: f32, radius: f32, area: *arena.Arena) void {
    overlook(origin, height, radius, area);
    if (!nearby_cliffs or windows_ready) return;
    const March = struct {
        from: [2]f32,
        eye: f32,
        scene: *arena.Arena,

        fn run(m: *const @This(), first: usize, end: usize) void {
            for (first..end) |slot| _ = cliffRange(m.from, m.eye, slot, m.scene);
        }
    };
    workers.split(ray_count, 64, &March{ .from = overlooked_from, .eye = height, .scene = area }, March.run);
    for (&cliff_windows, 0..) |*window, base| {
        window.* = .{ .near = std.math.inf(f32), .far = -std.math.inf(f32) };
        for (0..cliff_taps) |i| {
            const range = cliff_ranges[(base + ray_count + i - (cliff_taps / 2 - 1)) % ray_count];
            window.near = @min(window.near, range);
            window.far = @max(window.far, range);
        }
    }
    for (&cliff_octants, 0..) |*bounds, sector| {
        const eighth = ray_count / cliff_octants.len;
        bounds.* = cliff_windows[(sector * eighth + ray_count - 1) % ray_count];
        for (0..eighth + 1) |i| {
            const window = cliff_windows[(sector * eighth + i) % ray_count];
            bounds.near = @min(bounds.near, window.near);
            bounds.far = @max(bounds.far, window.far);
        }
    }
    windows_ready = true;
}

fn terrainCoverage(origin: V, at: V, height: f32, area: *arena.Arena) f32 {
    overlook(origin, height, day_radius, area);
    return cachedTerrainCoverage(origin, at, height, calc.distSquaredXZ(origin, at), area);
}

fn cachedTerrainCoverage(origin: V, at: V, height: f32, d2: f32, area: *arena.Arena) f32 {
    if (!nearby_cliffs) return 1;
    const from = overlooked_from;
    const distance = @sqrt(d2);
    if (windows_ready) {
        const octants = [2][2][2]usize{ .{ .{ 0, 1 }, .{ 3, 2 } }, .{ .{ 7, 6 }, .{ 4, 5 } } };
        const steep = @abs(at.z - origin.z) > @abs(at.x - origin.x);
        const bounds = cliff_octants[octants[@intFromBool(at.z < origin.z)][@intFromBool(at.x < origin.x)][@intFromBool(steep)]];
        if (distance <= bounds.near) return 1;
        if (distance >= bounds.far + terrain.cell) return 0;
    }
    const ray = std.math.atan2(at.z - origin.z, at.x - origin.x) * angular_scale;
    const base: i32 = @intFromFloat(@floor(ray));
    const fraction = ray - @floor(ray);
    if (windows_ready) {
        const window = cliff_windows[@intCast(@mod(base, ray_count))];
        if (distance <= window.near) return 1;
        if (distance >= window.far + terrain.cell) return 0;
    }
    var coverage: f32 = 0;
    const half = cliff_taps / 2;
    for (0..cliff_taps) |i| {
        const offset = @as(i32, @intCast(i)) - (half - 1);
        const weight = @max(0, half - @abs(@as(f32, @floatFromInt(offset)) - fraction));
        coverage += weight * sampleCliffRange(from, height, base + offset, distance, area);
    }
    return coverage / (half * half);
}

fn sight(origin: V, at: V, reach: f32, grid: ?Grid, area: *arena.Arena) Sight {
    return sightAtEye(origin, at, reach, grid, null, area);
}

fn sightAtEye(origin: V, at: V, reach: f32, grid: ?Grid, observer: ?*const Vision, area: *arena.Arena) Sight {
    const d2 = calc.distSquaredXZ(origin, at);
    if (d2 >= day_radius * day_radius) return .{};
    const inner = reach * (1 - falloff_fraction);
    var local = if (d2 <= inner * inner) 1 else falloff(@sqrt(d2), reach);
    const limit = if (local < 1 and reach < day_radius) falloff(@sqrt(d2), day_radius) * poolSight(reach) else 0;
    if (limit > local) {
        const night = if (observer) |fog| fog.night_weight else 0;
        if (grid) |g| {
            if (g.pool_row) |row| {
                local = @max(local, limit * row.sample(g.pools[0], at, g.column, g.row, night));
            } else for (g.pools) |light| {
                local = @max(local, limit * light.sightAt(at, night));
            }
        } else {
            for (area.locationLights()) |*light| local = @max(local, limit * light.sightAt(at, night));
        }
    }
    const beyond_reach = local == 0;
    const braziers = area.braziers();
    const near_fires = if (limit <= local) no_light: {
        if (beyond_reach) return .{};
        break :no_light FireSet.initEmpty();
    } else if (grid) |g| masked: {
        const row = g.fire_row.near;
        if (!g.fire_row.any) {
            if (beyond_reach) return .{};
            break :masked row;
        }
        break :masked row.intersectWith(g.fires.by_column[g.column]);
    } else all: {
        var fires = FireSet.initEmpty();
        fires.setRangeValue(.{ .start = 0, .end = braziers.len }, true);
        break :all fires;
    };
    if (beyond_reach and near_fires.count() == 0) return .{};
    const observer_eye = if (grid != null) 0 else if (observer) |fog| fog.eyeHeight(origin, area) else area.walkingEye(origin);
    const eye = if (grid) |g| g.terrain_eye else area.groundMap().occludableEye(observer_eye);
    const exposure: f32 = if (eye) |height| exposure: {
        if (beyond_reach) {
            var candidates = near_fires.iterator(.{});
            while (candidates.next()) |i| {
                if (withinFireReach(braziers[i].pos, at) != null) break;
            } else return .{};
        }
        if (grid == null) overlook(origin, height, @sqrt(d2), area);
        const coverage = cachedTerrainCoverage(origin, at, height, d2, area);
        if (grid != null) break :exposure coverage;
        break :exposure @floatFromInt(@intFromBool(coverage >= 0.5 and area.groundMap().rise(at.x, at.z) <= height));
    } else 1;
    if (exposure <= 0) return .{};
    var ground_light = local;
    var object_light = local;
    if (limit > local) {
        var candidates = near_fires.iterator(.{});
        while (candidates.next()) |i| {
            const fire = braziers[i].pos;
            const fire_d2 = withinFireReach(fire, at) orelse continue;
            const power = limit * falloff(@sqrt(fire_d2), fire_reach) * braziers[i].sightShare();
            if (power <= @min(ground_light, object_light)) continue;
            const lamp = if (grid) |g| g.fires.coverage(g.fire_row, i, fire, at, g.column) else area.sight().sightTransmissionFrom(fire, at, .{ .brazier = i });
            ground_light = @max(ground_light, power * lamp.ground);
            object_light = @max(object_light, power * lamp.object);
        }
    }
    if (object_light <= 0 and ground_light <= 0) return .{};
    const cover = if (grid) |g| g.coverage(origin, at) else area.sight().atEye(observer_eye, .observer).transmission(origin, at);
    return .{
        .ground = calc.toByte(ground_light * cover.ground * exposure),
        .object = calc.toByte(object_light * cover.object * exposure),
    };
}

var next_version = std.atomic.Value(u64).init(1);

// Sight is revealed from the main thread only.
var scratch_columns: [side]arena.SightBlocks = undefined;

const RevealRows = struct {
    rows: CellRange,
    vision: *Vision,
    last: V,
    pos: V,
    swept_radius: f32,
    columns: CellRange,
    geometry: *const arena.visibility.EyeSection,
    candidates: *const arena.SightBlocks,
    terrain_eye: ?f32,
    night: bool,
    pools: []const *const arena.LocationLight,
    mask: ?*PoolMask,
    fires: *const FireLines,
    version: u64,
    area: *arena.Arena,

    fn run(r: *const RevealRows, first: usize, end: usize) void {
        var fire_row = FireRow{};
        const pixels = r.vision.pixels;
        const bounds = r.vision.bounds;
        for (r.rows.start + first..r.rows.start + end) |z| {
            const world_z = cellCenter(z);
            const circle = circleSpan(r.last, r.pos, world_z, r.swept_radius) orelse continue;
            const span_x = r.columns.intersection(circle) orelse continue;
            const row_blocks = r.geometry.revealAxis(.z, r.pos.z, world_z, r.candidates);
            if (r.night) fire_row.prepare(r.fires, z, r.area.braziers());
            const row = pixels[bounds.index(span_x.start, z)..][0 .. span_x.end - span_x.start];
            const pool_row = if (r.mask) |mask| mask.rowFor(z) else null;
            var changed = false;
            for (row, span_x.start..) |*pixel, x| {
                const previous: u32 = @bitCast(pixel.*);
                const point = V.init(cellCenter(x), 0, world_z);
                sightAtEye(r.pos, point, r.vision.reach, .{ .geometry = r.geometry, .column_blocks = &scratch_columns[x], .row_blocks = &row_blocks, .terrain_eye = r.terrain_eye, .column = x, .fires = r.fires, .fire_row = &fire_row, .pools = r.pools, .pool_row = pool_row, .row = z }, r.vision, r.area).record(pixel);
                changed = (@as(u32, @bitCast(pixel.*)) != previous) or changed;
            }
            if (changed) r.vision.noteRowChange(z, r.version, span_x.start, span_x.end);
        }
    }
};

pub const Exploration = struct {
    bounds: Bounds = .{},
    data: []const u8 = "",

    const codec = std.base64.standard;
    const memory = [2]u8;
    const untouched: RowVersions = @splat(0);

    pub fn capture(fog: *const Vision, gpa: std.mem.Allocator) !Exploration {
        if (fog.pixels.len == 0) return .{};
        const rows = changedRows(&untouched, &fog.row_versions) orelse return .{};
        var bounds = fog.bounds;
        bounds.y0 = rows.first;
        bounds.y1 = rows.end;
        const start = fog.bounds.index(bounds.x0, bounds.y0);
        var compressed = std.ArrayList(u8).init(gpa);
        defer compressed.deinit();
        var compressor = try std.compress.flate.compressor(compressed.writer(), .{ .level = .fast });
        var row: [side]memory = undefined;
        const pixels = row[0..bounds.width()];
        var lines = std.mem.window(rl.Color, fog.pixels[start..][0..bounds.count()], pixels.len, pixels.len);
        while (lines.next()) |line| {
            for (pixels, line) |*pair, pixel| pair.* = .{ pixel.r, pixel.b };
            try compressor.writer().writeAll(std.mem.sliceAsBytes(pixels));
        }
        try compressor.finish();
        const data = try gpa.alloc(u8, codec.Encoder.calcSize(compressed.items.len));
        return .{ .bounds = bounds, .data = codec.Encoder.encode(data, compressed.items) };
    }

    pub fn restore(saved: Exploration, fog: *Vision) !void {
        if (saved.data.len == 0) return;
        const b = saved.bounds;
        if (b.x1 > side or b.y1 > side or b.x0 >= b.x1 or b.y0 >= b.y1) return error.InvalidFogBounds;
        const compressed = try allocator.alloc(u8, try codec.Decoder.calcSizeForSlice(saved.data));
        defer allocator.free(compressed);
        try codec.Decoder.decode(compressed, saved.data);
        var input = std.io.fixedBufferStream(compressed);
        const pixels = try allocator.alloc(memory, b.count());
        defer allocator.free(pixels);
        var output = std.io.fixedBufferStream(std.mem.sliceAsBytes(pixels));
        try std.compress.flate.decompress(input.reader(), output.writer());
        if (output.pos != @sizeOf(memory) * pixels.len) return error.InvalidFogSize;
        const left = @max(b.x0, fog.bounds.x0);
        const right = @min(b.x1, fog.bounds.x1);
        const top = @max(b.y0, fog.bounds.y0);
        const bottom = @min(b.y1, fog.bounds.y1);
        if (left >= right or top >= bottom) return;
        fog.fillRows(top, bottom, .blank);
        for (top..bottom) |y| {
            const from = pixels[b.index(left, y)..][0 .. right - left];
            const to = fog.pixels[fog.bounds.index(left, y)..][0 .. right - left];
            for (from, to) |pair, *pixel| {
                pixel.r = pair[0];
                pixel.b = pair[1];
            }
        }
    }
};

test "saving widely separated exploration rows needs space only for compressed output and its encoding" {
    var fog = Vision{};
    defer fog.deinit();
    fog.fillRows(0, 1, .white);
    fog.fillRows(side - 1, side, .blue);
    var buffer: [256 * 1024]u8 = undefined;
    var storage = std.heap.FixedBufferAllocator.init(&buffer);
    const saved = try Exploration.capture(&fog, storage.allocator());
    try std.testing.expectEqual(side, saved.bounds.height());
    var restored = Vision{ .bounds = .{ .x0 = side - 1, .y0 = side - 2 } };
    defer restored.deinit();
    try saved.restore(&restored);
    try std.testing.expectEqual(rl.Color.blank, restored.pixels[0]);
    try std.testing.expectEqual(rl.Color.blue.b, restored.pixels[1].b);
    try std.testing.expectEqual(0, restored.pixels[1].g);
}

test "exploration keeps both memories at world coordinates on a resized map without restoring live sight" {
    var fog = Vision{ .bounds = .{ .x0 = 3, .x1 = 10, .y0 = 2, .y1 = 7 } };
    defer fog.deinit();
    fog.fillRows(3, 4, .blank);
    fog.pixels[fog.bounds.index(6, 3)] = .{ .r = 45, .g = 70, .b = 90, .a = 255 };
    fog.fillRows(5, 6, .white);
    var saved = try Exploration.capture(&fog, std.testing.allocator);
    defer std.testing.allocator.free(saved.data);
    try std.testing.expectEqual(Bounds{ .x0 = 3, .x1 = 10, .y0 = 3, .y1 = 6 }, saved.bounds);
    var restored = Vision{ .bounds = .{ .x0 = 5, .x1 = 14, .y0 = 1, .y1 = 6 } };
    defer restored.deinit();
    try saved.restore(&restored);
    try std.testing.expectEqual(rl.Color{ .r = 45, .g = 0, .b = 90, .a = 0 }, restored.pixels[restored.bounds.index(6, 3)]);
    try std.testing.expectEqual(rl.Color.blank, restored.pixels[restored.bounds.index(11, 3)]);
    try std.testing.expectEqual(rl.Color.blank, restored.pixels[restored.bounds.index(6, 4)]);
    try std.testing.expectEqual(rl.Color{ .r = 255, .g = 0, .b = 255, .a = 0 }, restored.pixels[restored.bounds.index(9, 5)]);
    saved.bounds.x1 = side + 1;
    try std.testing.expectError(error.InvalidFogBounds, saved.restore(&restored));
}

pub const Vision = struct {
    pixels: []rl.Color = &.{},
    bounds: Bounds = .{},
    row_versions: RowVersions = @splat(0),
    row_changes: [side]RowChange = @splat(.{}),
    observer: ?V = null,
    observer_eye: f32 = 0,
    climbing: bool = false,
    reach: f32 = day_radius,
    blindness: f32 = 0,
    night_weight: f32 = 0,
    revealed_night: f32 = 0,
    revealed_reach: f32 = day_radius,
    revealed_radius: f32 = 0,
    revealed_revision: arena.Arena.SightRevision = .{},
    revealed_fires: u64 = 0,
    everything: bool = false,

    pub const sight_fields = [_][]const u8{ "pixels", "everything", "reach", "night_weight", "blindness", "climbing" };
    pub const cache_fields = [_][]const u8{ "bounds", "row_versions", "row_changes", "observer", "observer_eye", "revealed_reach", "revealed_night", "revealed_radius", "revealed_revision", "revealed_fires" };

    comptime {
        if (sight_fields.len + cache_fields.len != std.meta.fields(Vision).len) @compileError("Vision fields must each be listed once in sight_fields or cache_fields");
        for (std.meta.fieldNames(Vision)) |name| {
            var groups: usize = 0;
            for (sight_fields ++ cache_fields) |listed| groups += @intFromBool(std.mem.eql(u8, listed, name));
            if (groups != 1) @compileError("Vision." ++ name ++ " must be listed once in sight_fields or cache_fields");
        }
    }

    pub fn deinit(self: *Vision) void {
        allocator.free(self.pixels);
        self.* = .{};
    }

    pub fn clone(self: *const Vision) !Vision {
        var copy = self.*;
        copy.pixels = try allocator.dupe(rl.Color, self.pixels);
        return copy;
    }

    fn makePixels(self: *Vision) void {
        if (self.pixels.len != 0) return;
        self.pixels = allocator.alloc(rl.Color, self.bounds.count()) catch @panic("Out of memory for map fog");
        @memset(self.pixels, .blank);
    }

    pub fn pixelAt(self: *const Vision, p: V) rl.Color {
        const i = pixelIndex(p) orelse return .blank;
        const xy = lattice.coords(i);
        return self.bounds.sample(self.pixels, xy[0], xy[1]);
    }

    fn noteRowChange(self: *Vision, row: usize, version: u64, left: usize, right: usize) void {
        const last = self.row_changes[row];
        self.row_changes[row] = .{
            .previous = last.before,
            .previous_columns = if (last.after == self.row_versions[row]) last.columns else .{ 0, 0 },
            .before = self.row_versions[row],
            .after = version,
            .columns = .{ @intCast(left), @intCast(right) },
        };
        self.row_versions[row] = version;
    }

    pub fn fillRows(self: *Vision, first: usize, end: usize, color: rl.Color) void {
        const start = @max(first, self.bounds.y0);
        const stop = @min(end, self.bounds.y1);
        if (start >= stop) return;
        self.makePixels();
        const width = self.bounds.width();
        @memset(self.pixels[(start - self.bounds.y0) * width .. (stop - self.bounds.y0) * width], color);
        @memset(self.row_versions[start..stop], next_version.fetchAdd(1, .monotonic));
    }

    pub fn setPhase(self: *Vision, phase: f32, dt: ?f32) void {
        self.setLighting(phase, phase, dt);
    }

    pub fn setLighting(self: *Vision, ambient_phase: f32, clock: f32, dt: ?f32) void {
        self.night_weight = placement.SpawnTime.night.weight(hourOf(clock));
        const reach = std.math.lerp(sightReach(ambient_phase), blind_radius, self.blindness);
        const next = if (dt) |elapsed| std.math.lerp(self.reach, reach, 1 - @exp(-5 * elapsed)) else reach;
        self.reach = if (@abs(next - reach) < 0.0001) reach else next;
    }

    // Ignore dawn and dusk drift below this threshold when sampling the footprint.
    const reach_tolerance: f32 = 0.01;

    // Retain intermediate positions across ticks before a draw.
    pub fn track(self: *Vision, pos: V, area: *arena.Arena) void {
        if (self.observer) |last| {
            const distance = calc.distSquaredXZ(last, pos);
            const eye = self.eyeHeight(pos, area);
            const same_eye = if (self.climbing)
                @abs(self.observer_eye - eye) < cell_size * 0.5
            else
                distance > 0 or self.observer_eye == eye;
            if (same_eye and distance < cell_size * cell_size and self.revealedCurrent(area)) return;
        }
        self.reveal(pos, area);
    }

    fn revealedCurrent(self: *const Vision, area: *const arena.Arena) bool {
        return self.revealed_revision.eql(area.sightRevision()) and self.firesCurrent(area) and self.night_weight == self.revealed_night and @abs(self.revealed_reach - self.reach) < reach_tolerance;
    }

    // Fires add nothing to full daylight sight.
    fn firesCurrent(self: *const Vision, area: *const arena.Arena) bool {
        return self.reach >= day_radius or self.revealed_fires == area.fire_version;
    }

    pub fn reveal(self: *Vision, pos: V, area: *arena.Arena) void {
        if (self.everything) return;
        const last = self.observer orelse pos;
        const eye = self.eyeHeight(pos, area);
        const revision = area.sightRevision();
        const stationary = self.observer != null and last.x == pos.x and last.z == pos.z and self.observer_eye == eye;
        if (stationary and self.revealedCurrent(area)) return;
        var pools = std.BoundedArray(*const arena.LocationLight, arena.PlacementCap.locations.drawn()){};
        var radius = self.reach;
        var night = false;
        var night_pool = false;
        if (radius < day_radius and calc.toByte(poolSight(radius)) != 0) {
            for (area.locationLights()) |*light| {
                if (!light.extends_sight) continue;
                if (@abs(light.pos.x - pos.x) > day_radius + light.half_w or @abs(light.pos.z - pos.z) > day_radius + light.half_d) continue;
                if (light.night) {
                    night_pool = true;
                    if (self.night_weight == 0) continue;
                }
                pools.appendAssumeCapacity(light);
                radius = day_radius;
            }
            for (area.braziers()) |b| {
                if (b.heat == 0 or !fireCanReachObserver(pos, b.pos)) continue;
                night = true;
                const outer = calc.distXZ(pos, b.pos) + fire_reach + cell_size;
                radius = @max(radius, @min(day_radius, outer));
                if (radius == day_radius) break;
            }
        }
        self.revealed_night = self.night_weight;
        if (stationary and !night_pool and self.revealed_reach == self.reach and self.revealed_revision.eql(revision) and self.firesCurrent(area)) return;
        self.observer = pos;
        self.observer_eye = eye;
        self.revealed_reach = self.reach;
        self.revealed_revision = revision;
        self.revealed_fires = area.fire_version;
        const swept_radius = @max(radius, self.revealed_radius);
        self.revealed_radius = radius;
        // Only the previous and current sight footprints can change live visibility.
        const columns = CellRange.swept(last.x, pos.x, swept_radius).intersection(.{ .start = self.bounds.x0, .end = self.bounds.x1 }) orelse return;
        const rows = CellRange.swept(last.z, pos.z, swept_radius).intersection(.{ .start = self.bounds.y0, .end = self.bounds.y1 }) orelse return;
        self.makePixels();
        const version = next_version.fetchAdd(1, .monotonic);
        const column_blocks = &scratch_columns;
        const ground = area.groundMap();
        const terrain_eye = if (ground.occludableEye(eye)) |height|
            if (radius < day_radius and !ground.mayRiseAbove(pos.x, pos.z, radius + cell_size, height)) null else height
        else
            null;
        const scene = area.sight();
        const geometry = scene.atEye(eye, .observer);
        if (terrain_eye) |height| overlookAll(pos, height, radius, area);
        const bounds_min = V.init(cellCenter(columns.start), 0, cellCenter(rows.start));
        const bounds_max = V.init(cellCenter(columns.end - 1), 0, cellCenter(rows.end - 1));
        const candidates = geometry.revealCandidates(pos, bounds_min, bounds_max);
        for (columns.start..columns.end) |x| column_blocks[x] = geometry.revealAxis(.x, pos.x, cellCenter(x), &candidates);
        var fires = FireLines{};
        if (night) fires.prepare(pos, columns, rows, scene) else fire_cache.retain(.initEmpty());
        // The sweep may wrap. Only rows inside the current disk can write the mask.
        const mask = pool_mask.prepare(pools.constSlice(), CellRange.cover(pos.z - day_radius, pos.z + day_radius));
        const sweep = RevealRows{ .rows = rows, .vision = self, .last = last, .pos = pos, .swept_radius = swept_radius, .columns = columns, .geometry = &geometry, .candidates = &candidates, .terrain_eye = terrain_eye, .night = night, .pools = pools.constSlice(), .mask = mask, .fires = &fires, .version = version, .area = area };
        workers.split(rows.end - rows.start, 16, &sweep, RevealRows.run);
    }

    pub fn renderOpacity(self: *const Vision, pos: V, target: V, fade: ?*const TerrainFade, area: *arena.Arena) f32 {
        if (self.everything) return 1;
        return if (fade) |mask| mask.opacity(target) else self.visibility(pos, target, area);
    }

    pub fn groundRenderOpacity(self: *const Vision, target: V, fade: ?*const TerrainFade) f32 {
        if (self.everything) return 1;
        return if (fade) |mask| mask.groundOpacity(target) else self.groundVisibility(target);
    }

    pub fn canSee(self: *const Vision, pos: V, target: V, area: *arena.Arena) bool {
        return self.visibility(pos, target, area) > 0;
    }

    pub fn revealAll(self: *Vision) void {
        self.everything = true;
        self.fillRows(0, side, .white);
    }

    pub fn visibility(self: *const Vision, pos: V, target: V, area: *arena.Arena) f32 {
        return self.visibilityWithin(self.reach, pos, target, area);
    }

    pub fn hiddenByDark(self: *const Vision, pos: V, target: V, area: *arena.Arena) bool {
        return !self.canSee(pos, target, area) and self.visibilityWithin(day_radius, pos, target, area) > 0;
    }

    fn visibilityWithin(self: *const Vision, reach: f32, pos: V, target: V, area: *arena.Arena) f32 {
        if (self.everything) return 1;
        if (pixelIndex(target) == null) return 0;
        return calc.fromByte(sightAtEye(pos, target, reach, null, self, area).object);
    }

    pub fn eyeHeight(self: *const Vision, pos: V, area: *const arena.Arena) f32 {
        return if (self.climbing) pos.y + terrain.eye_lift else area.walkingEye(pos);
    }

    pub fn groundVisibility(self: *const Vision, target: V) f32 {
        if (self.everything) return 1;
        return calc.fromByte(@field(self.pixelAt(target), ground_channels.live));
    }
};

test "priming a fully revealed capture leaves every fog channel visible" {
    const area = try arena.testArena();
    defer area.destroy();
    var fog = Vision{ .bounds = .forGround(area.groundMap()) };
    defer fog.deinit();
    fog.revealAll();
    fog.setPhase(midnight, null);
    fog.reveal(area.heroStart(), area);
    for (fog.pixels) |pixel| try std.testing.expectEqual(rl.Color.white, pixel);
}

test "changed fog rows follow copied games, resets and alternating captures" {
    const area = try arena.testArena();
    defer area.destroy();
    var fog = Vision{};
    defer fog.deinit();
    var uploaded = fog.row_versions;
    try std.testing.expect(changedRows(&uploaded, &fog.row_versions) == null);
    fog.reveal(V.init(0, 0, 0), area);
    const initial = changedRows(&uploaded, &fog.row_versions).?;
    try std.testing.expect(initial.first > 0 and initial.end < side);
    const saved = try Exploration.capture(&fog, std.testing.allocator);
    defer std.testing.allocator.free(saved.data);
    try std.testing.expect(saved.bounds.height() <= CellRange.maxCover(day_radius));
    try std.testing.expect(saved.bounds.count() < fog.pixels.len / 8);
    uploaded = fog.row_versions;
    fog.reveal(V.init(0, 0, 0), area);
    try std.testing.expect(changedRows(&uploaded, &fog.row_versions) == null);
    var copy = try fog.clone();
    defer copy.deinit();
    copy.fillRows(2, 4, .white);
    try std.testing.expectEqual(rl.Color.blank, fog.pixels[2 * side]);
    const edited = changedRows(&uploaded, &copy.row_versions).?;
    try std.testing.expectEqual(@as(usize, 2), edited.first);
    try std.testing.expectEqual(@as(usize, 4), edited.end);
    uploaded = copy.row_versions;
    try std.testing.expectEqual(edited, changedRows(&uploaded, &fog.row_versions).?);
    fog.deinit();
    const reset = changedRows(&uploaded, &fog.row_versions).?;
    try std.testing.expectEqual(edited.first, reset.first);
    try std.testing.expectEqual(initial.end, reset.end);
}

test "a cliff shadow fades in and out and finishes while the observer stands still" {
    var fog = Vision{};
    defer fog.deinit();
    const fade = try std.testing.allocator.create(TerrainFade);
    defer std.testing.allocator.destroy(fade);
    defer fade.deinit();
    fade.* = .{};
    const mid = side / 2;
    const p = V.init(cellCenter(mid), 0, cellCenter(mid));
    _ = fade.update(&fog, 0, 1);
    fog.fillRows(mid, mid + 1, .white);
    _ = fade.update(&fog, 0.11, 1);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), fade.opacity(p), 0.01);
    _ = fade.update(&fog, 0.23, 1);
    try std.testing.expectEqual(@as(f32, 1), fade.opacity(p));
    fog.fillRows(mid, mid + 1, .blank);
    _ = fade.update(&fog, 0.34, 1);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), fade.opacity(p), 0.01);
    _ = fade.update(&fog, 0.46, 1);
    try std.testing.expectEqual(@as(f32, 0), fade.opacity(p));
    try std.testing.expect(fade.update(&fog, 0.47, 1) == null);
}

test "terrain fade updates isolated pixels through the last column" {
    var fog = Vision{};
    defer fog.deinit();
    const fade = try std.testing.allocator.create(TerrainFade);
    defer std.testing.allocator.destroy(fade);
    defer fade.deinit();
    fade.* = .{};
    _ = fade.update(&fog, 0, 1);
    fog.makePixels();
    const last = 2 * side - 1;
    fog.pixels[last] = .white;
    fog.row_versions[1] += 1;
    try std.testing.expect(fade.update(&fog, 0.0001, 1) == null);
    const changed = fade.update(&fog, 0.05, 1).?;
    try std.testing.expectEqual(Bounds{ .x0 = (side - 1) / TerrainFade.chunk * TerrainFade.chunk, .x1 = side, .y0 = 1, .y1 = 2 }, changed);
    try std.testing.expect(fade.pixels[last].r > 0 and fade.pixels[last].r < 255);
    try std.testing.expect(fade.update(&fog, 0.05, 1) == null);
    fog.pixels[last - 1] = .white;
    fog.row_versions[1] += 1;
    _ = fade.update(&fog, 0.05, 1);
    try std.testing.expectEqualSlices(rl.Color, fog.pixels[side .. 2 * side], fade.pixels[side .. 2 * side]);
    try std.testing.expect(fade.update(&fog, 0.1, 1) == null);
}

test "walking updates a bounded fog rectangle with the map's source row stride" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer map.deinit();
    try area.load(&map);
    const sim = @import("game.zig");
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const serial = area.groundMap().serial;
    var fade = TerrainFade{};
    defer fade.deinit();
    g.vision.reveal(g.pos, area);
    _ = fade.update(&g.vision, g.time, serial);
    const uploaded = try std.testing.allocator.dupe(rl.Color, fade.pixels);
    defer std.testing.allocator.free(uploaded);
    const bounds = fade.bounds;
    try std.testing.expect(bounds.width() < side and bounds.height() < side);
    try std.testing.expectEqual(bounds.width() * bounds.height(), g.vision.pixels.len);
    try std.testing.expectEqual(g.vision.pixels.len, fade.pixels.len);
    var rows_total: usize = 0;
    var rects_total: usize = 0;
    for (0..24) |_| {
        for (0..2) |_| g.update(.{ .move = v(1, 0, 0) }, area);
        g.vision.reveal(g.pos, area);
        const r = fade.update(&g.vision, g.time, serial) orelse continue;
        const height = r.y1 - r.y0;
        rows_total += height * bounds.width();
        rects_total += height * (r.x1 - r.x0);
        for (r.y0..r.y1) |y| {
            const left = bounds.index(r.x0, y);
            const right = bounds.index(r.x1, y);
            @memcpy(uploaded[left..right], fade.pixels[left..right]);
        }
    }
    try std.testing.expect(rects_total > 0 and rects_total < rows_total);
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(fade.pixels), std.mem.sliceAsBytes(uploaded));
}

test "a local fog reveal scans fewer chunks and matches a full fade rescan" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer map.deinit();
    try area.load(&map);
    const sim = @import("game.zig");
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const serial = area.groundMap().serial;
    const partial = try std.testing.allocator.create(TerrainFade);
    defer std.testing.allocator.destroy(partial);
    defer partial.deinit();
    const full = try std.testing.allocator.create(TerrainFade);
    defer std.testing.allocator.destroy(full);
    defer full.deinit();
    partial.* = .{};
    full.* = .{};
    g.vision.reveal(g.pos, area);
    var time: f32 = 0;
    _ = partial.update(&g.vision, time, serial);
    _ = full.update(&g.vision, time, serial);
    var total_full: usize = 0;
    var total_partial: usize = 0;
    for (0..40) |step| {
        if (step % 3 == 0) {
            for (0..2) |_| g.update(.{ .move = v(1, 0, if (step % 2 == 0) 0.5 else -0.5) }, area);
            g.vision.reveal(g.pos, area);
        }
        time += TerrainFade.seconds / 7;
        for (&partial.versions, &g.vision.row_versions, &g.vision.row_changes, &partial.pending, &partial.unsettled) |before, after, *change, pending, unsettled| {
            if (before == after) continue;
            const scan = TerrainFade.scanRange(change, before, after, if (pending) unsettled else null);
            total_full += TerrainFade.chunks;
            total_partial += scan[1] - scan[0];
        }
        full.unsettled = @splat(.{ 0, TerrainFade.chunks });
        const changes = g.vision.row_changes;
        @memset(&g.vision.row_changes, .{});
        const whole = full.update(&g.vision, time, serial);
        g.vision.row_changes = changes;
        try std.testing.expectEqual(whole, partial.update(&g.vision, time, serial));
        try std.testing.expectEqualSlices(bool, &full.pending, &partial.pending);
        try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(full.pixels), std.mem.sliceAsBytes(partial.pixels));
    }
    std.debug.print("Changed fog rows scanned {d} of {d} chunks\n", .{ total_partial, total_full });
    try std.testing.expect(total_partial > 0 and total_partial < total_full / 2);

    var fog = Vision{};
    fog.noteRowChange(0, 1, 1, 12);
    fog.noteRowChange(0, 2, 210, 224);
    try std.testing.expectEqual([2]u16{ 0, 4 }, TerrainFade.scanRange(&fog.row_changes[0], 0, 2, null));
    try std.testing.expectEqual([2]u16{ 3, 4 }, TerrainFade.scanRange(&fog.row_changes[0], 1, 2, null));
    fog.row_versions[0] = 3;
    fog.noteRowChange(0, 4, 65, 70);
    try std.testing.expectEqual([2]u16{ 0, TerrainFade.chunks }, TerrainFade.scanRange(&fog.row_changes[0], 2, 4, null));

    const change = RowChange{ .before = 2, .after = 3, .columns = .{ 64, 80 } };
    try std.testing.expectEqual([2]u16{ 0, TerrainFade.chunks }, TerrainFade.scanRange(&change, 1, 3, null));
}

test "rectangular maps retain the same fog samples at the floor edge" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = World{ .floor_w = 25, .floor_d = 18 };
    defer map.deinit();
    try area.load(&map);
    var cropped = Vision{ .bounds = .forGround(area.groundMap()) };
    defer cropped.deinit();
    var dense = Vision{};
    defer dense.deinit();
    const bounds = cropped.bounds;
    const pad = day_radius + cell_size;
    try std.testing.expectEqual(@as(usize, @intFromFloat(2 * @ceil((map.floor_w / 2 + pad) / cell_size))), bounds.width());
    try std.testing.expectEqual(@as(usize, @intFromFloat(2 * @ceil((map.floor_d / 2 + pad) / cell_size))), bounds.height());
    for ([_]V{ .init(11, 0, 8), .init(31, 0, -8) }) |spot| {
        cropped.reveal(spot, area);
        dense.reveal(spot, area);
        for (bounds.y0..bounds.y1) |y| {
            const full = lattice.index(bounds.x0, y);
            const window = bounds.index(bounds.x0, y);
            try std.testing.expectEqualSlices(rl.Color, dense.pixels[full..][0..bounds.width()], cropped.pixels[window..][0..bounds.width()]);
        }
    }

    var fade = TerrainFade{};
    defer fade.deinit();
    _ = fade.update(&cropped, 0, 0);
    _ = fade.update(&dense, 0, 0);
    try std.testing.expectEqual(@as(usize, side * side), fade.pixels.len);
    const rect = fade.update(&cropped, 0, 0).?;
    try std.testing.expectEqual(bounds.width() * bounds.height(), fade.pixels.len);
    try std.testing.expectEqual(bounds, rect);
    try std.testing.expectEqualSlices(rl.Color, cropped.pixels, fade.pixels);
}

test "flat-map fog uses a bounded rectangle and copies the target pixels immediately" {
    const area = try arena.testArena();
    defer area.destroy();
    var fog = Vision{};
    defer fog.deinit();
    var mirror = TerrainFade{};
    defer mirror.deinit();
    const start = V.init(0, 0, 0);
    fog.reveal(start, area);
    _ = mirror.update(&fog, 0, 0);
    fog.reveal(start.add(.init(0.5, 0, 0)), area);
    const rect = mirror.update(&fog, 0, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expect(rect.x1 - rect.x0 < side / 2);
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(fog.pixels), std.mem.sliceAsBytes(mirror.pixels));
    try std.testing.expect(mirror.update(&fog, 0, 0) == null);
}

test "sight reveals the first pillar, hides ground behind it, and remembers exploration until reset" {
    const area = try arena.testArena();
    defer area.destroy();
    var fog = Vision{};
    defer fog.deinit();
    const gate = area.gates()[0];
    const near = V.init(gate.x + arena.pillar_x, 0, gate.z + 1.5);
    const behind = V.init(gate.x + arena.pillar_x, 0, gate.z - 0.65);
    const post = V.init(gate.x + arena.pillar_x, 0, gate.z);
    fog.reveal(near, area);
    try std.testing.expect(fog.canSee(near, post, area) and !fog.canSee(near, behind, area));
    const i = pixelIndex(behind).?;
    try std.testing.expectEqual(@as(u8, 0), fog.pixels[i].r);
    const around = V.init(gate.x, 0, gate.z - 0.55);
    fog.reveal(around, area);
    try std.testing.expect(fog.canSee(around, behind, area));
    const remembered = fog.pixels[i].r;
    try std.testing.expect(remembered > 0);
    fog.reveal(near, area);
    try std.testing.expectEqual(remembered, fog.pixels[i].r);
    try std.testing.expect(!fog.canSee(near, behind, area));
    fog.deinit();
    fog.reveal(near, area);
    try std.testing.expectEqual(@as(u8, 0), fog.pixels[i].r);
}

test "a cave-in changes live fog while the hero stands still" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 4, .z = 0.25, .shape = .{ .w = 2, .d = 2 }, .location_name = map_names.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = 2, .z = 0.25, .scale = 2, .location_name = map_names.boundedName("collapse") });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const observer = V.init(0, 0, 0.25);
    const target = V.init(4, 0, 0.25);
    const index = pixelIndex(target).?;
    var fog = Vision{};
    defer fog.deinit();
    fog.reveal(observer, area);
    const lit = fog.pixels[index].g;
    try std.testing.expect(lit > 0);
    _ = area.advanceBoulders(target, arena.DropBoulder.fall_time);
    fog.track(observer, area);
    try std.testing.expect(fog.pixels[index].g < lit);
    try std.testing.expectEqual(lit, fog.pixels[index].r);
    area.resetBoulders();
    fog.reveal(observer, area);
    try std.testing.expectEqual(lit, fog.pixels[index].g);
}

test "growing a trunk past eye height updates live fog for a stationary hero" {
    var map = World{};
    defer map.deinit();
    const z = cellCenter(side / 2);
    _ = try map.add(.{ .kind = .tree, .x = 2, .z = z, .scale = 0.6, .lift = -1.5 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const observer = V.init(0, 0, z);
    const index = pixelIndex(V.init(4, 0, z)).?;
    const eye = area.walkingEye(observer);
    var fog = Vision{};
    defer fog.deinit();

    area.applyTrunks(.{ .tree = .{ .trunk_height = .short } });
    try std.testing.expect(area.sight().trunk_tops[0] <= eye);
    fog.reveal(observer, area);
    const lit = fog.pixels[index].g;
    try std.testing.expect(lit > 0);

    area.applyTrunks(.{ .tree = .{ .trunk_height = .tall } });
    try std.testing.expect(area.sight().trunk_tops[0] > eye);
    fog.track(observer, area);
    try std.testing.expect(fog.pixels[index].g < lit);
    try std.testing.expectEqual(lit, fog.pixels[index].r);
}

test "cliff visibility tapers across the lip while elevated targets stay hidden" {
    const area = try arena.testArena();
    defer area.destroy();
    var w = World{};
    for (0..terrain.side) |j| @memset(terrain.row(&w.terrain.levels, j)[terrain.side / 2 ..], 1);
    try area.loadEditor(&w);
    const origin = V.init(-1, 0, 0.25);
    var fog = Vision{};
    defer fog.deinit();
    fog.reveal(origin, area);
    var previous: u8 = 255;
    for (0..4) |i| {
        const p = V.init((@as(f32, @floatFromInt(i)) + 0.5) * cell_size, terrain.step, 0.25);
        const light = fog.pixels[pixelIndex(p).?].g;
        try std.testing.expect(light > 0 and light < previous);
        try std.testing.expect(!fog.canSee(origin, p, area));
        previous = light;
    }
}

test "climbing reveals each higher terrain tier through the fog fade" {
    const area = try arena.testArena();
    defer area.destroy();
    var map = World{};
    defer map.deinit();
    for (0..terrain.side) |row| {
        const levels = terrain.row(&map.terrain.levels, row);
        @memset(levels[terrain.side / 2 ..], 1);
        @memset(levels[terrain.side / 2 + 6 ..], 2);
    }
    try area.loadEditor(&map);
    var fog = Vision{ .climbing = true };
    defer fog.deinit();
    var fade = TerrainFade{};
    defer fade.deinit();
    var hero = V.init(-0.8, 0, 0.25);
    const first = V.init(2.0625, terrain.step, 0.3125);
    const second = V.init(4.0625, 2 * terrain.step, 0.3125);
    fog.reveal(hero, area);
    _ = fade.update(&fog, 0, 0);
    try std.testing.expectEqual(@as(f32, 0), fade.groundOpacity(first));
    try std.testing.expectEqual(@as(f32, 0), fade.groundOpacity(second));

    const duration = TerrainFade.seconds;
    hero.y = terrain.step - 0.05;
    fog.track(hero, area);
    _ = fade.update(&fog, duration / 2, 0);
    const rising = fade.groundOpacity(first);
    try std.testing.expect(rising > 0 and rising < 1);
    try std.testing.expectEqual(@as(f32, 0), fade.groundOpacity(second));
    _ = fade.update(&fog, duration * 1.5, 0);
    try std.testing.expect(fade.groundOpacity(first) > rising);

    hero.y = 2 * terrain.step - 0.05;
    fog.track(hero, area);
    _ = fade.update(&fog, 2 * duration, 0);
    const next = fade.groundOpacity(second);
    try std.testing.expect(next > 0 and next < 1);
    _ = fade.update(&fog, 3 * duration, 0);
    try std.testing.expect(fade.groundOpacity(second) > next);
    hero.y = terrain.step - 0.05;
    fog.track(hero, area);
    _ = fade.update(&fog, 3.25 * duration, 0);
    const fading = fade.groundOpacity(second);
    _ = fade.update(&fog, 4.25 * duration, 0);
    try std.testing.expect(fading > fade.groundOpacity(second));
    try std.testing.expectEqual(@as(f32, 0), fade.groundOpacity(second));
}

test "an angled cliff shadow keeps its coverage along the ray beyond the bank" {
    const area = try arena.testArena();
    defer area.destroy();
    var w = World{};
    for (0..3) |j| for (0..3) |i| {
        w.terrain.levels[terrain.index(terrain.side / 2 + i, terrain.side / 2 + j)] = 1;
    };
    try area.loadEditor(&w);
    const origin = V.init(-2, 0, -1);
    const height = area.groundMap().eye(origin.x, origin.z);
    var partial: usize = 0;
    for (0..300) |i| {
        const angle = 0.4 + @as(f32, @floatFromInt(i)) * 0.002;
        const direction = V.init(@cos(angle), 0, @sin(angle));
        const near = terrainCoverage(origin, origin.add(direction.scale(5)), height, area);
        const far = terrainCoverage(origin, origin.add(direction.scale(8)), height, area);
        try std.testing.expectApproxEqAbs(near, far, 0.001);
        if (near > 0.05 and near < 0.95) partial += 1;
    }
    try std.testing.expect(partial >= 8);
}

test "terrain screens targets on the inclusive maximum floor edge" {
    const area = try arena.testArena();
    defer area.destroy();
    var w = World{ .floor_w = terrain_grid.max_floor, .floor_d = terrain_grid.max_floor };
    defer w.deinit();
    const h = w.halfX();
    w.terrain.levels[terrain.cellAt(h - terrain.cell / 2, 0.25).?] = 1;
    try area.loadEditor(&w);
    const fog = Vision{};
    const origin = V.init(h - 2, 0, 0.25);
    try std.testing.expect(!fog.canSee(origin, V.init(h, terrain.step, 0.25), area));
    try std.testing.expect(fog.canSee(V.init(h - 2, 0, 2), V.init(h, 0, 2), area));
}

test "the sight pool widens from the lantern at dusk to its peak at noon" {
    try std.testing.expectEqual(lantern_radius, sightReach(midnight));
    try std.testing.expectEqual(day_radius, sightReach(noon));
    var previous = sightReach(0);
    for (1..26) |i| {
        const reach = sightReach(@as(f32, @floatFromInt(i)) / 100);
        try std.testing.expect(reach > previous);
        previous = reach;
    }
}

test "night lantern and brazier pools reveal a smaller area while daylight exploration persists" {
    const area = try arena.testArena();
    defer area.destroy();
    var fog = Vision{};
    defer fog.deinit();
    const origin = V.init(0, 0, -0.8);
    const far = V.init(0, 0, 6);
    fog.setPhase(noon, null);
    fog.reveal(origin, area);
    try std.testing.expect(fog.canSee(origin, far, area));
    const i = pixelIndex(far).?;
    const explored = fog.pixels[i].r;
    fog.setPhase(midnight, @import("driver.zig").frame_dt);
    try std.testing.expect(fog.reach < day_radius and fog.reach > lantern_radius);
    fog.setPhase(midnight, null);
    fog.reveal(origin, area);
    try std.testing.expect(fog.canSee(origin, V.init(5.2, 0, -0.8), area) and !fog.canSee(origin, far, area));
    try std.testing.expect(fog.canSee(origin, area.braziers()[0].pos, area));
    try std.testing.expectEqual(explored, fog.pixels[i].r);
    try std.testing.expectEqual(@as(u8, 0), fog.pixels[i].g);
    try std.testing.expect(fire_cache.columns.masks[0] != null and fire_cache.rows.masks[0] != null);
    fog.setPhase(noon, null);
    fog.reveal(origin, area);
    try std.testing.expect(fire_cache.columns.masks[0] == null and fire_cache.rows.masks[0] == null);
}

test "slow movement changes visibility within a single map cell" {
    const area = try arena.testArena();
    defer area.destroy();
    var fog = Vision{};
    defer fog.deinit();
    const target = V.init(8.4, 0, 0);
    const i = pixelIndex(target).?;
    fog.reveal(V.init(0.01, 0, 0), area);
    const first = fog.pixels[i].g;
    fog.reveal(V.init(0.09, 0, 0), area);
    try std.testing.expect(first > 0 and fog.pixels[i].g > first and fog.pixels[i].g < 255);
}

test "braziers outside the revealed rows, columns or observer reach prepare no sight masks" {
    const area = try arena.testArena();
    defer area.destroy();
    const brazier = area.braziers()[0];
    const fire = brazier.pos;
    const col = CellRange.cover(fire.x, fire.x);
    const row = CellRange.cover(fire.z, fire.z);
    const far = CellRange.cover(fire_reach + @max(fire.x, fire.z) + 1, fire_reach + @max(fire.x, fire.z) + 2);
    var lines = FireLines{};
    const distant = fire.add(V.init(day_radius + fire_reach + 1, 0, 0));
    for ([_]CellRange{ col, far, col, col }, [_]CellRange{ far, row, row, row }, [_]V{ fire, fire, distant, fire }, [_]bool{ false, false, false, true }) |cols, rows, observer, active| {
        lines.prepare(observer, cols, rows, area.sight());
        var fire_row = FireRow{};
        fire_row.prepare(&lines, row.start, area.braziers());
        try std.testing.expectEqual(active, std.mem.indexOfScalar(FireIndex, lines.active.constSlice(), 0) != null);
        try std.testing.expectEqual(active, fire_row.near.isSet(0));
        try std.testing.expectEqual(active, lines.by_column[cols.start].isSet(0));
    }
}

test "a fire sight slot resizes between empty and multi-word scenery" {
    var cache = FireAxisCache{};
    defer cache.release(0);
    const blocks: [129]arena.Block = @splat(.{ .x = 0, .z = 0, .w = 1, .d = 1, .top = 2 });
    const fire = V.init(0, 0, 0);
    for ([_]usize{ 0, blocks.len, 0 }, 0..) |count, i| {
        const section = arena.visibility.EyeSection{ .eye = 1, .blocks = blocks[0..count], .trees = &.{}, .trunk_tops = &.{} };
        var candidates: ?arena.SightBlocks = null;
        const base = side / 2;
        cache.fill(.x, section, 0, fire, base, .{ .start = base + i, .end = base + i + 1 }, &candidates);
        try std.testing.expectEqual(@as(usize, 1), cache.valid[0].count());
        try std.testing.expect(cache.valid[0].isSet(i));
        const masks = cache.masks[0].?;
        try std.testing.expectEqual(fire_cells * section.maskWords(), masks.storage.len);
        try std.testing.expectEqual(section.maskWords(), masks.cells[i].masks.len);
    }
}

test "brazier masks persist across reveals and reset on a map or trunk change" {
    const area = try arena.testArena();
    defer area.destroy();
    const fire = area.braziers()[0].pos;
    const col = CellRange.cover(fire.x, fire.x);
    const next = CellRange{ .start = col.end, .end = col.end + 1 };
    const row = CellRange.cover(fire.z, fire.z);
    var lines = FireLines{};
    const next_row = CellRange{ .start = row.end, .end = row.end + 1 };
    lines.prepare(fire, col, row, area.sight());
    lines.prepare(fire, next, next_row, area.sight());
    const words = lines.by_fire[0].geometry.maskWords();
    try std.testing.expect(words < arena.SightBlocks.max_words);
    try std.testing.expectEqual(fire_cells * words, fire_cache.columns.masks[0].?.storage.len);
    try std.testing.expectEqual(fire_cells * words, fire_cache.rows.masks[0].?.storage.len);
    try std.testing.expectEqual(@as(usize, 2), fire_cache.columns.valid[0].count());
    try std.testing.expectEqual(@as(usize, 2), fire_cache.rows.valid[0].count());
    var recipes = area.trunkRecipes();
    recipes.tree.seed_variation +%= 1;
    area.applyTrunks(recipes);
    lines.prepare(fire, next, row, area.sight());
    try std.testing.expectEqual(@as(usize, 1), fire_cache.columns.valid[0].count());
    try std.testing.expectEqual(@as(usize, 1), fire_cache.rows.valid[0].count());
    var map = try map_bundle.loadBundled(map_bundle.fixture_map);
    defer map.deinit();
    try area.loadEditor(&map);
    lines.prepare(fire, col, row, area.sight());
    try std.testing.expectEqual(@as(usize, 1), fire_cache.columns.valid[0].count());
    try std.testing.expectEqual(@as(usize, 1), fire_cache.rows.valid[0].count());
    try std.testing.expect(fire_cache.columns.valid[0].isSet(col.start - lines.by_fire[0].base_column));
    try std.testing.expect(fire_cache.rows.valid[0].isSet(row.start - lines.by_fire[0].base_row));
}

test "night brazier pools revealed with per-column masks match the unmasked sight lines" {
    const area = try arena.testArena();
    defer area.destroy();
    var fog = Vision{};
    defer fog.deinit();
    fog.setPhase(midnight, null);
    var reference: Pixels = @splat(.blank);
    var lit: usize = 0;
    for (area.braziers()) |brazier| {
        const fire = brazier.pos;
        const pos = V.init(fire.x + 4.5, 0, fire.z + 1);
        fog.reveal(pos, area);
        for (&reference, 0..) |*pixel, i| {
            const at = pixelCenter(i);
            if (withinFireReach(fire, at) != null and calc.distSquaredXZ(pos, at) > fog.reach * fog.reach) lit += @intFromBool(sight(pos, at, fog.reach, null, area).ground > 0);
            sight(pos, at, fog.reach, null, area).record(pixel);
        }
        try std.testing.expectEqualSlices(u8, std.mem.asBytes(&reference), std.mem.sliceAsBytes(fog.pixels));
    }
    try std.testing.expect(lit > 0);
}

test "night sight bounds follow a nearby fire and clear its previous footprint" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = World{ .floor_w = 48, .floor_d = 36 };
    defer map.deinit();
    _ = try map.add(.{ .kind = .brazier, .x = 0, .z = 0 });
    try area.load(&map);
    const bounds = Bounds.forGround(area.groundMap());
    var fog = Vision{ .bounds = bounds };
    defer fog.deinit();
    fog.setPhase(midnight, null);
    const reference = try std.testing.allocator.alloc(rl.Color, bounds.count());
    defer std.testing.allocator.free(reference);
    @memset(reference, .blank);
    for ([_]f32{ 18, 7, 0, -3, -18 }) |x| {
        const pos = V.init(x, 0, 0);
        fog.reveal(pos, area);
        if (x == 0) try std.testing.expectEqual(fog.reach, fog.revealed_radius);
        for (bounds.y0..bounds.y1) |j| for (bounds.x0..bounds.x1) |i| {
            sight(pos, V.init(cellCenter(i), 0, cellCenter(j)), fog.reach, null, area).record(&reference[bounds.index(i, j)]);
        };
        try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(reference), std.mem.sliceAsBytes(fog.pixels));
    }
    fog.blindness = 1;
    fog.setPhase(midnight, null);
    fog.reveal(V.init(5, 0, 0), area);
    try std.testing.expectEqual(fog.reach, fog.revealed_radius);
}

test "cliffs beyond lantern light need no ray sweep until daylight or a nearby fire" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var w = World{};
    defer w.deinit();
    var bank = terrain.Window.around(9, 0, 0.5, 2).cells();
    while (bank.next()) |c| w.terrain.levels[c] = 2;
    try area.loadEditor(&w);
    const origin = V.init(0, 0, 0);
    const behind = V.init(10, 0, 0);
    var fog = Vision{};
    defer fog.deinit();
    const cached_map = overlooked_map;
    fog.setPhase(midnight, null);
    fog.reveal(origin, area);
    try std.testing.expectEqual(cached_map, overlooked_map);
    try std.testing.expect(fog.groundVisibility(V.init(2, 0, 0)) > 0);
    fog.setPhase(noon, null);
    fog.reveal(origin, area);
    try std.testing.expectEqual(area.groundMap().serial, overlooked_map);
    try std.testing.expect(windows_ready);
    try std.testing.expectEqual(@as(f32, 0), fog.groundVisibility(behind));
    try std.testing.expect(fog.groundVisibility(V.init(7, 0, 0)) > 0);
    fog.setPhase(midnight, null);
    fog.reveal(origin, area);
    try std.testing.expectEqual(@as(f32, 0), fog.groundVisibility(V.init(7, 0, 0)));
    _ = try w.add(.{ .kind = .brazier, .x = 11, .z = 0 });
    try area.loadEditor(&w);
    fog.reveal(origin, area);
    try std.testing.expectEqual(area.groundMap().serial, overlooked_map);
    try std.testing.expect(windows_ready);
    try std.testing.expectEqual(@as(f32, 0), fog.groundVisibility(behind));
}

test "polygon sight samples follow the grid, light edits and night weight" {
    var location = placement.Placement{ .kind = .location, .x = 0, .z = 0, .light = 20, .light_sight = 1, .light_night = 1 };
    try std.testing.expect(location.setOutline(&.{ .{ -10, 0 }, .{ 0, -10 }, .{ 10, 0 }, .{ 0, 10 } }));
    var light = arena.LocationLight.of(location).?;
    const pools = [_]*const arena.LocationLight{&light};
    const range = CellRange{ .start = 0, .end = PoolMask.width };
    var mask = PoolMask{};
    try std.testing.expect(mask.prepare(&pools, .{ .start = 0, .end = range.end + 1 }) == null);
    const mid = side / 2;
    for ([_]f32{ 0.2, 0.8 }) |fade| {
        light.fade = fade;
        const cache = mask.prepare(&pools, range).?;
        for ([_]usize{ mid, mid + PoolMask.width, mid }) |z| {
            for ([_]f32{ 1, 0.43, 0 }) |weight| {
                for (mid - 90..mid + 90) |x| {
                    const at = V.init(cellCenter(x), 0, cellCenter(z));
                    try std.testing.expectEqual(light.sightAt(at, weight), cache.rows[z % PoolMask.width].sample(&light, at, x, z, weight));
                }
            }
        }
    }
}

test "polygon sight caches only current rows when a sweep wraps past the mask" {
    var map = World{ .floor_w = 32, .floor_d = 32 };
    defer map.deinit();
    var light = placement.Placement{ .kind = .location, .x = 0, .z = 0, .light = 20, .light_sight = 1, .light_night = 1 };
    try std.testing.expect(light.setOutline(&.{ .{ -10, 0 }, .{ 0, -10 }, .{ 10, 0 }, .{ 0, 10 } }));
    _ = try map.add(light);
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var cached = Vision{ .bounds = .forGround(area.groundMap()) };
    defer cached.deinit();
    cached.setPhase(midnight, null);
    const start = V.init(0, 0, 0);
    const end = V.init(0, 0, 2 * cell_size);
    const rows = CellRange.swept(start.z, end.z, day_radius);
    try std.testing.expect(rows.end - rows.start > PoolMask.width);
    cached.reveal(start, area);
    cached.reveal(end, area);
    try std.testing.expect(pool_mask.rowFor(rows.start) == null);
    try std.testing.expect(pool_mask.rowFor(rows.start + PoolMask.width) != null);

    // Two identical lights give the same maximum through the uncached multi-light path.
    _ = try map.add(light);
    try area.load(&map);
    var direct = Vision{ .bounds = cached.bounds };
    defer direct.deinit();
    direct.setPhase(midnight, null);
    direct.reveal(start, area);
    direct.reveal(end, area);
    try std.testing.expectEqualSlices(rl.Color, direct.pixels, cached.pixels);
}

test "night sight follows the lit outline, hours, obstacles and blindness" {
    var map = World{};
    defer map.deinit();
    var location = placement.Placement{ .kind = .location, .x = 8, .z = 0, .light = 20, .light_round = 0, .light_fade = 30, .light_night = 1 };
    try std.testing.expect(location.setOutline(&.{ .{ 4, 0 }, .{ 8, -4 }, .{ 15, 0 }, .{ 8, 4 } }));
    const id = try map.add(location);
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var fog = Vision{};
    defer fog.deinit();
    const origin = V.init(0, 0, 0);
    const inside = V.init(8, 0, 0);
    const outside = V.init(10, 0, 3.6);
    fog.setPhase(midnight, null);
    fog.reveal(origin, area);
    try std.testing.expect(!fog.canSee(origin, inside, area) and fog.groundVisibility(inside) == 0);
    fog.night_weight = 0;
    fog.track(origin, area);
    try std.testing.expect(fog.revealedCurrent(area));
    map.get(id).?.light_sight = 1;
    try area.load(&map);
    fog.reveal(origin, area);
    try std.testing.expectEqual(@as(f32, 0), fog.groundVisibility(inside));
    fog.setPhase(midnight, null);
    fog.track(origin, area);
    const full = fog.groundVisibility(inside);
    try std.testing.expect(full > 0.8 and fog.visibility(origin, inside, area) > 0.8);
    try std.testing.expect(!fog.canSee(origin, outside, area) and fog.groundVisibility(outside) == 0);
    try std.testing.expect(!fog.canSee(origin, V.init(14, 0, 0), area));
    for ([_]f32{ 19.175, 4.825 }) |hour| {
        fog.setPhase(phaseAtHour(hour), null);
        fog.reveal(origin, area);
        try std.testing.expectApproxEqAbs(0.5 * full, fog.groundVisibility(inside), 0.01);
    }
    fog.blindness = 1;
    fog.setPhase(midnight, null);
    fog.reveal(origin, area);
    try std.testing.expect(!fog.canSee(origin, inside, area) and fog.groundVisibility(inside) == 0);
    fog.blindness = 0;
    fog.setPhase(midnight, null);
    _ = try map.add(.{ .kind = .boulder, .x = 3, .z = 0, .scale = 1.5 });
    try area.load(&map);
    fog.reveal(origin, area);
    try std.testing.expect(!fog.canSee(origin, inside, area) and fog.groundVisibility(inside) == 0);
}

test "a dark point between night lights needs no cliff rays" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var w = World{};
    defer w.deinit();
    w.terrain.levels[terrain.cellAt(0.25, 3.25).?] = 2;
    _ = try w.add(.{ .kind = .brazier, .x = 10, .z = 0 });
    try area.loadEditor(&w);
    const origin = V.init(0, 0, 0);
    try std.testing.expect(area.groundMap().occludableEye(area.walkingEye(V.init(0, 0, 0))) != null);
    const cached_map = overlooked_map;
    try std.testing.expectEqual(Sight{}, sight(origin, V.init(6, 0, 6), lantern_radius, null, area));
    try std.testing.expectEqual(cached_map, overlooked_map);
    try std.testing.expect(sight(origin, V.init(9, 0, 0), lantern_radius, null, area).ground > 0);
    try std.testing.expectEqual(area.groundMap().serial, overlooked_map);
}

test "bounded fog updates match the whole grid across teleports, map edges and light changes" {
    const area = try arena.testArena();
    defer area.destroy();
    var fog = Vision{};
    defer fog.deinit();
    var reference: Pixels = @splat(.blank);
    const steps = [_]struct { pos: V, phase: f32 }{
        .{ .pos = V.init(-26.5, 0, 0), .phase = noon },
        .{ .pos = V.init(-26.475, 0, 0.25), .phase = noon },
        .{ .pos = V.init(26.5, 0, 0), .phase = midnight },
        .{ .pos = area.braziers()[0].pos, .phase = midnight },
        .{ .pos = V.init(26.5, 0, 0), .phase = midnight },
        .{ .pos = V.init(26.5, 0, 0), .phase = noon },
        .{ .pos = V.init(0, 0, 26.5), .phase = noon },
        .{ .pos = V.init(0, 0, -26.5), .phase = midnight },
    };
    for (steps) |step| {
        fog.setPhase(step.phase, null);
        fog.reveal(step.pos, area);
        for (&reference, 0..) |*pixel, i| {
            sight(step.pos, pixelCenter(i), fog.reach, null, area).record(pixel);
        }
        try std.testing.expectEqualSlices(u8, std.mem.asBytes(&reference), std.mem.sliceAsBytes(fog.pixels));
    }
}

test "elevated sight meets upper wall courses and gate lintels at the source eye" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var w = World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 0.45, .top = 5 } });
    _ = try w.add(.{ .kind = .gate, .x = 5, .z = 0 });
    var ledge = terrain.Window.around(2, -2.5, 5, 1).cells();
    while (ledge.next()) |c| w.terrain.levels[c] = 1;
    try area.loadEditor(&w);
    for ([_]f32{ -1.3, 1.8, 5 }, [_]bool{ false, true, false }) |x, clear| {
        const start = V.init(x, 0, -2);
        const target = V.init(x, 0, 2);
        try std.testing.expectEqual(clear, area.sight().sightTransmission(start, target).object > 0.5);
        var fog = Vision{};
        defer fog.deinit();
        fog.reveal(start, area);
        try std.testing.expectEqual(clear, @field(fog.pixels[pixelIndex(target).?], object_channels.live) > 127);
    }
    try std.testing.expectEqual(@as(f32, 1), area.sight().sightTransmission(V.init(5, 0, -1), V.init(5, 0, 2)).object);
}

test "revealed and direct sight clear a low pier when standing on a bridge above it" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    _ = try map.add(.{ .kind = .pier, .x = 0, .z = 5.0625, .shape = .{ .w = 0.5, .d = 0.5, .top = 1 } });
    const target_index = pixelIndex(V.init(1, 0, 5)).?;
    const target = pixelCenter(target_index);
    for ([_]i8{ 0, 1 }) |peak| {
        map.terrain.levels[terrain.cellAt(0.25, 8.25).?] = peak;
        try area.loadEditor(&map);
        try std.testing.expect(area.bridges()[1].usable);
        area.restoreBridgeFalls(&.{ null, 1 });
        const low = area.grounded(V.init(-0.75, 0, target.z));
        const high = V.init(low.x, area.bridges()[1].root.y, low.z);
        var fog = Vision{};
        defer fog.deinit();
        fog.reveal(low, area);
        try std.testing.expectEqual(@as(f32, 0), fog.visibility(low, target, area));
        try std.testing.expectEqual(@as(f32, 0), area.sight().sightCoverage(low, target));
        try std.testing.expectEqual(@as(u8, 0), fog.pixels[target_index].a);
        fog.track(high, area);
        try std.testing.expectEqual(@as(f32, 1), fog.visibility(high, target, area));
        try std.testing.expectEqual(@as(f32, 1), area.sight().sightCoverage(high, target));
        try std.testing.expectEqual(@as(u8, 255), fog.pixels[target_index].a);
        if (peak > 0) try std.testing.expectEqual(area.walkingEye(high), overlooked_height);
    }
}

test "clear local terrain agrees with every horizon ray despite a distant cliff" {
    const area = try arena.Arena.create();
    defer area.destroy();
    const extent = terrain_grid.max_floor;
    var w = World{ .floor_w = extent, .floor_d = extent };
    defer w.deinit();
    w.terrain.levels[terrain.cellAt(0, 0).?] = 1;
    try area.loadEditor(&w);
    const origin = V.init(40, 0, 40);
    const target = origin.add(V.init(day_radius, 0, 0));
    const eye = area.groundMap().occludableEye(area.walkingEye(origin)).?;
    try std.testing.expectEqual(@as(f32, 1), terrainCoverage(origin, target, eye, area));
    try std.testing.expect(!nearby_cliffs);
    @memset(&cliff_ranges, -1);
    for (0..ray_count) |i| try std.testing.expectEqual(@as(f32, 1), sampleCliffRange(.{ origin.x, origin.z }, eye, @intCast(i), day_radius, area));
    w.terrain.levels[terrain.cellAt(target.x - terrain.cell / 2, target.z).?] = 1;
    try area.loadEditor(&w);
    _ = terrainCoverage(origin, target, eye, area);
    try std.testing.expect(nearby_cliffs);
}

test "short cliff rays expand for distant queries and returning daylight at the same eye" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = World{};
    defer map.deinit();
    terrain.paint(&map, -2, -1, -3, 3, 1);
    terrain.paint(&map, 6, 7, -4, 4, 1);
    try area.loadEditor(&map);
    const eye = area.walkingEye(.zero());
    const target = V.init(9, 0, 0);
    overlookAll(.zero(), eye, blind_radius, area);
    try std.testing.expect(windows_ready and overlooked_radius < lantern_radius);
    try std.testing.expectEqual(@as(f32, 0), terrainCoverage(.zero(), target, eye, area));
    overlookAll(.zero(), eye, day_radius, area);
    try std.testing.expectEqual(@as(f32, 0), cachedTerrainCoverage(.zero(), target, eye, 81, area));
}

test "cliff rays that skip low tiles stop where a march over every step does" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var w = World{ .floor_w = 40, .floor_d = 40 };
    defer w.deinit();
    terrain.paint(&w, -20, 20, -20, 20, -1);
    terrain.paint(&w, -3, 3, -3, 3, 0);
    terrain.paint(&w, 6, 7, -9, 9, 1);
    terrain.paint(&w, -12, -8, 2, 4, 2);
    terrain.paint(&w, -1.5, 1.5, -11, -10, 1);
    try area.loadEditor(&w);
    const ground = area.groundMap();
    for ([_][2]f32{ .{ 0, 0 }, .{ 4.2, -1.3 }, .{ -9, -6 }, .{ 15, 15 }, .{ -17.9, 3 } }) |at| {
        const origin = V.init(at[0], 0, at[1]);
        const height = ground.occludableEye(ground.eye(at[0], at[1])) orelse continue;
        overlookAll(origin, height, day_radius, area);
        try std.testing.expect(nearby_cliffs);
        for (0..ray_count) |slot| {
            const angle = @as(f32, @floatFromInt(slot)) / angular_scale;
            const dx = @cos(angle);
            const dz = @sin(angle);
            var range = day_radius + terrain.cell;
            var near: f32 = 0;
            while (near < day_radius) : (near += cell_size) {
                var far = near + cell_size;
                if (ground.rise(at[0] + dx * far, at[1] + dz * far) <= height) continue;
                for (0..4) |_| {
                    const mid = (near + far) * 0.5;
                    if (ground.rise(at[0] + dx * mid, at[1] + dz * mid) > height) far = mid else near = mid;
                }
                range = (near + far) * 0.5;
                break;
            }
            try std.testing.expectEqual(range, cliff_ranges[slot]);
        }
        for ([_][2]f32{ .{ 1, 0 }, .{ 0, 1 }, .{ -1, 0 }, .{ 0, -1 }, .{ 1, 1 }, .{ 1, -1 }, .{ -1, 1 }, .{ -1, -1 } }) |axis| {
            var reach: f32 = cell_size;
            while (reach <= day_radius) : (reach += cell_size) {
                const target = V.init(at[0] + axis[0] * reach, 0, at[1] + axis[1] * reach);
                const cached = terrainCoverage(origin, target, height, area);
                windows_ready = false;
                const reference = terrainCoverage(origin, target, height, area);
                windows_ready = true;
                try std.testing.expectApproxEqAbs(reference, cached, 1e-6);
            }
        }
        var angle: f32 = 0;
        while (angle < std.math.tau) : (angle += 0.0137) {
            var reach: f32 = 0.1;
            while (reach < day_radius) : (reach += 0.29) {
                const target = V.init(at[0] + @cos(angle) * reach, 0, at[1] + @sin(angle) * reach);
                const settled = terrainCoverage(origin, target, height, area);
                windows_ready = false;
                const blended = terrainCoverage(origin, target, height, area);
                windows_ready = true;
                try std.testing.expectApproxEqAbs(blended, settled, 1e-6);
            }
        }
    }
}

test "alternating arenas at one generation invalidate cliff rays and terrain fades" {
    const flat = try arena.Arena.create();
    defer flat.destroy();
    const raised = try arena.Arena.create();
    defer raised.destroy();
    var w = World{};
    try flat.loadEditor(&w);
    for (0..terrain.side) |j| @memset(terrain.row(&w.terrain.levels, j)[terrain.side / 2 ..], 1);
    try raised.loadEditor(&w);
    try std.testing.expectEqual(flat.version(), raised.version());
    const origin = V.init(-1, 0, 0.25);
    const target = V.init(4, 0, 0.25);
    var fog = Vision{};
    defer fog.deinit();
    var fade = TerrainFade{};
    defer fade.deinit();
    for ([_]*arena.Arena{ flat, raised, flat }) |active| {
        const eye = active.groundMap().eye(origin.x, origin.z);
        try std.testing.expectEqual(@as(f32, if (active == flat) 1 else 0), terrainCoverage(origin, target, eye, active));
        try std.testing.expectEqual(Bounds{}, fade.update(&fog, 0, active.groundMap().serial).?);
        try std.testing.expect(fade.update(&fog, 0, active.groundMap().serial) == null);
    }
}
