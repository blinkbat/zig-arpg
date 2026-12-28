const std = @import("std");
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
    cells: [grid_data.count]CellId = undefined,
    len: usize = 0,
    leaked: bool = false,
    falls: grid_data.Window = .empty,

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

    pub fn run(s: *Spread, g: *const Ground, from: usize, surface: f32, comptime only_body: bool) void {
        if (!only_body) s.seen = .empty;
        s.seen.set(from);
        s.cells[0] = @intCast(from);
        s.len = 1;
        s.leaked = false;
        s.falls = .empty;
        const floor = g.floorWindow();
        var head: usize = 0;
        while (head < s.len) : (head += 1) {
            const c = s.cells[head];
            const from_cell = g.cells[c];
            if (!floor.containsCell(c)) {
                s.leaked = true;
                if (!only_body) return;
                continue;
            }
            var adjacent: [grid_data.grid_steps.len]?usize = undefined;
            for (grid_data.grid_steps, &adjacent) |d, *next| {
                next.* = grid_data.neighbor(c, d[0], d[1]);
                if (next.*) |m| if (floor.containsCell(m)) continue;
                next.* = null;
                if (reachesRim(from_cell, c, g, d, surface)) s.leaked = true;
            }
            if (!only_body and s.leaked) return;
            for (grid_data.grid_steps, adjacent) |d, next| {
                const m = next orelse continue;
                const k = g.cells[m];
                if (!joins(from_cell, k, d, surface)) continue;
                if (k.catches(from_cell)) {
                    const i, const j = grid_data.coords(m);
                    s.falls.include(i, j);
                    continue;
                }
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

pub const Seeds = struct {
    cells: CellSet = .empty,
    levels: std.StaticBitSet(grid_data.level_count) = .initEmpty(),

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
    var levels = seeds.levels.iterator(.{});
    while (levels.next()) |slot| {
        const surface = grid_data.waterRise(grid_data.levelOfIndex(slot));
        var cells = seeds.cells.bits.iterator(.{});
        while (cells.next()) |c| {
            const k = &g.cells[c];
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
                g.cells[b].wet = false;
                g.cells[b].water = -std.math.inf(f32);
            }
        }
    }
}

pub fn fill(g: *const Ground, grid: *Grid, at: usize) bool {
    return fillAbove(g, grid, at, g.cells[at].y, .clear, .brim);
}

pub fn fillAt(g: *const Ground, grid: *Grid, x: f32, z: f32, kind: WaterKind) bool {
    const c = g.surfaceCell(x, z) orelse return false;
    const water = WaterKind.decode(grid.water[c]);
    if (water == .shallow) return false;
    const k = g.cells[c];
    const height = k.at(c, x, z);
    const surface = Ground.Sample{ .k = k, .y = height };
    if (water == .pond and surface.submerged()) {
        if (k.water_kind == kind) return true;
        var s = Spread{};
        s.run(g, c, k.water, true);
        const value = kind.store(water.pond.level);
        for (s.body()) |b| grid.water[b] = value;
        return true;
    }
    return fillAbove(g, grid, c, height, kind, .lowest);
}

fn fillAbove(g: *const Ground, grid: *Grid, at: usize, height: f32, kind: WaterKind, comptime limit: enum { lowest, brim }) bool {
    if (WaterKind.isShallow(grid.water[at])) return false;
    var s = Spread{};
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
    const chosen = best orelse return false;
    if (limit == .brim) s.run(g, at, grid_data.waterRise(chosen), false);
    for (s.body()) |c| grid.water[c] = kind.store(chosen);
    return true;
}

pub fn drain(g: *const Ground, grid: *Grid, at: usize) bool {
    const k = g.cells[at];
    if (!k.flooded()) return false;
    var s = Spread{};
    s.run(g, at, k.water, true);
    for (s.body()) |c| grid.water[c] = grid_data.dry;
    return true;
}
