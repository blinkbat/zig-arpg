const std = @import("std");
const gpa = std.heap.page_allocator;
const terrain = @import("terrain.zig");
const grid_data = @import("terrain_grid.zig");

const Cell = terrain.Cell;
const Ground = terrain.Ground;
const CellId = grid_data.CellId;
const CellSet = grid_data.CellSet;
const WaterKind = grid_data.WaterKind;
const Grid = grid_data.Grid;

pub const Spread = struct {
    seen: CellSet = .empty,
    cells: std.ArrayListUnmanaged(CellId) = .{},
    leaked: bool = false,
    falls: grid_data.Window = .empty,

    const Side = union(enum) { closed, leaks, falls: usize, open: usize };

    fn beyond(g: *const Ground, floor: grid_data.Window, c: usize, from: Cell, d: [2]isize, surface: f32) Side {
        const m = grid_data.neighbor(c, d[0], d[1]);
        if (m == null or !floor.containsCell(m.?)) return if (reachesRim(from, c, g, d, surface)) .leaks else .closed;
        const k = g.cells.at(m.?);
        if (!joins(from, k, d, surface)) return .closed;
        return if (k.catches(from)) .{ .falls = m.? } else .{ .open = m.? };
    }

    fn joins(a: Cell, b: Cell, d: [2]isize, surface: f32) bool {
        if (!a.sloped() and !b.sloped()) return (if (b.shallow) b.water else b.y) < surface;
        var bank = b;
        if (bank.shallow) bank.y = bank.water;
        return a.submergedEdge(bank, d, surface, surface);
    }

    fn reachesRim(k: Cell, c: usize, g: *const Ground, d: [2]isize, surface: f32) bool {
        if (!k.sloped()) return k.y < surface;
        const i, const j = grid_data.coords(c);
        const along_x = d[0] != 0;
        const edge = if (along_x) g.hx * @as(f32, @floatFromInt(d[0])) else g.hz * @as(f32, @floatFromInt(d[1]));
        const lo, const hi = if (along_x) grid_data.cellSpan(j, j + 1, g.hz) else grid_data.cellSpan(i, i + 1, g.hx);
        const a = if (along_x) k.at(c, edge, lo) else k.at(c, lo, edge);
        const b = if (along_x) k.at(c, edge, hi) else k.at(c, hi, edge);
        return @min(a, b) < surface;
    }

    pub fn deinit(s: *Spread) void {
        s.seen.deinit();
        s.cells.deinit(gpa);
    }

    fn take(s: *Spread, c: usize) void {
        s.seen.set(c);
        s.cells.append(gpa, @intCast(c)) catch @panic("Out of memory for ponds");
    }

    pub fn run(s: *Spread, g: *const Ground, from: usize, surface: f32, comptime only_body: bool) void {
        if (!only_body or s.seen.extent.isEmpty()) s.seen.reset(g.extent());
        s.cells.clearRetainingCapacity();
        s.take(from);
        s.leaked = false;
        s.falls = .empty;
        const floor = g.floorWindow();
        var head: usize = 0;
        while (head < s.cells.items.len) : (head += 1) {
            const c = s.cells.items[head];
            const from_cell = g.cells.at(c);
            if (!floor.containsCell(c)) {
                s.leaked = true;
                if (!only_body) return;
                continue;
            }
            for (grid_data.grid_steps) |d| {
                const m = switch (beyond(g, floor, c, from_cell, d, surface)) {
                    .closed => continue,
                    .leaks => {
                        s.leaked = true;
                        if (!only_body) return;
                        continue;
                    },
                    .falls => |m| {
                        const i, const j = grid_data.coords(m);
                        s.falls.include(i, j);
                        continue;
                    },
                    .open => |m| m,
                };
                const k = g.cells.at(m);
                if (!only_body and k.shallow) {
                    s.leaked = true;
                    return;
                }
                if (!only_body or (k.flooded() and k.water == surface)) {
                    if (s.seen.isSet(m)) continue;
                    s.take(m);
                } else s.leaked = true;
            }
        }
    }

    fn body(s: *const Spread) []const CellId {
        return s.cells.items;
    }
};

pub fn holds(g: *const Ground, floor: grid_data.Window, c: usize, falls: *grid_data.Window) bool {
    if (!floor.containsCell(c)) return false;
    const from = g.cells.at(c);
    for (grid_data.grid_steps) |d| switch (Spread.beyond(g, floor, c, from, d, from.water)) {
        .closed => {},
        .leaks => return false,
        .falls => |m| {
            const i, const j = grid_data.coords(m);
            falls.include(i, j);
        },
        .open => |m| {
            const k = g.cells.ref(m);
            if (!k.flooded() or k.water != from.water) return false;
        },
    };
    return true;
}

pub const Seeds = struct {
    cells: CellSet = .empty,
    levels: std.StaticBitSet(grid_data.level_count) = .initEmpty(),

    pub fn deinit(s: *Seeds) void {
        s.cells.deinit();
    }

    pub fn add(s: *Seeds, c: usize, level: i8) void {
        s.cells.set(c);
        s.levels.set(grid_data.levelIndex(level));
    }
};

// Settle upward so each pond meets lower water that has already kept or lost its hold.
pub fn settle(g: *Ground, seeds: *const Seeds) void {
    g.stranded_water = false;
    g.falls = .empty;
    if (seeds.levels.count() == 0) return;
    var s = Spread{};
    defer s.deinit();
    var levels = seeds.levels.iterator(.{});
    while (levels.next()) |slot| {
        const surface = grid_data.waterRise(grid_data.levelOfIndex(slot));
        var cells = seeds.cells.iterator();
        while (cells.next()) |c| {
            const k = g.cells.ref(c);
            if (!k.wet) {
                g.stranded_water = true;
                continue;
            }
            if (k.water != surface or s.seen.isSet(c)) continue;
            s.run(g, c, surface, true);
            if (!s.leaked) {
                if (!s.falls.isEmpty()) g.falls.merge(s.falls);
                continue;
            }
            g.stranded_water = true;
            for (s.body()) |b| {
                g.cells.ptr(b).wet = false;
                g.cells.ptr(b).water = -std.math.inf(f32);
            }
        }
    }
}

pub const Pour = struct {
    spread: Spread = .{},
    value: i8 = grid_data.dry,

    pub fn cells(p: *const Pour) []const CellId {
        return p.spread.body();
    }

    pub fn deinit(p: *Pour) void {
        p.spread.deinit();
    }

    fn put(pour: ?Pour, grid: *Grid) bool {
        var p = pour orelse return false;
        defer p.deinit();
        for (p.cells()) |c| grid.water.put(c, p.value);
        return true;
    }
};

pub fn fill(g: *const Ground, grid: *Grid, at: usize) bool {
    return Pour.put(fillAbove(g, grid, at, g.cells.at(at).y, .clear, .brim), grid);
}

pub fn fillAt(g: *const Ground, grid: *Grid, x: f32, z: f32, kind: WaterKind) bool {
    return Pour.put(basinAt(g, grid, x, z, kind), grid);
}

pub fn basinAt(g: *const Ground, grid: *const Grid, x: f32, z: f32, kind: WaterKind) ?Pour {
    const c = g.surfaceCell(x, z) orelse return null;
    const water = WaterKind.decode(grid.water.at(c));
    if (water == .shallow) return null;
    const k = g.cells.at(c);
    const height = k.at(c, x, z);
    const surface = Ground.Sample{ .k = k, .y = height };
    if (water == .pond and surface.submerged()) {
        if (k.water_kind == kind) return .{};
        var pour = Pour{ .value = kind.store(water.pond.level) };
        pour.spread.run(g, c, k.water, true);
        return pour;
    }
    return fillAbove(g, grid, c, height, kind, .lowest);
}

fn fillAbove(g: *const Ground, grid: *const Grid, at: usize, height: f32, kind: WaterKind, comptime limit: enum { lowest, brim }) ?Pour {
    if (WaterKind.isShallow(grid.water.at(at))) return null;
    var pour = Pour{};
    const s = &pour.spread;
    var best: ?i8 = null;
    var level = grid_data.min_level;
    while (level <= grid_data.max_level) : (level += 1) {
        const surface = grid_data.waterRise(level);
        if (height >= surface) continue;
        s.run(g, at, surface, false);
        if (s.leaked) break;
        best = level;
        if (limit == .lowest) break;
    }
    const chosen = best orelse {
        pour.deinit();
        return null;
    };
    if (limit == .brim) s.run(g, at, grid_data.waterRise(chosen), false);
    pour.value = kind.store(chosen);
    return pour;
}

pub fn drain(g: *const Ground, grid: *Grid, at: usize) bool {
    return Pour.put(pondAt(g, at), grid);
}

pub fn pondAt(g: *const Ground, at: usize) ?Pour {
    const k = g.cells.at(at);
    if (!k.flooded()) return null;
    var pour = Pour{};
    pour.spread.run(g, at, k.water, true);
    return pour;
}
