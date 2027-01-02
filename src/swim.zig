const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const terrain = arena.terrain;

const picks = 12;

pub const Column = struct {
    bed: f32,
    top: f32,

    pub fn depth(c: Column) f32 {
        return c.top - c.bed;
    }
};

pub fn column(ground: *const terrain.Ground, at: [2]f32) ?Column {
    const s = ground.sample(at[0], at[1]) orelse return null;
    return if (s.submerged()) waterColumn(s) else null;
}

fn waterColumn(s: terrain.Ground.Sample) Column {
    return .{ .bed = arena.floor_y + s.y, .top = arena.floor_y + s.top() };
}

pub fn swimmableColumn(ground: *const terrain.Ground, at: [2]f32, depth: f32) ?Column {
    const s = ground.sample(at[0], at[1]) orelse return null;
    if (!s.swimmable()) return null;
    const water = waterColumn(s);
    return if (water.depth() >= depth) water else null;
}

pub fn holds(ground: *const terrain.Ground, at: [2]f32, depth: f32) bool {
    return swimmableColumn(ground, at, depth) != null;
}

pub const Range = struct {
    home: [2]f32,
    reach: f32,
    margin: f32,
    depth: f32 = 0,

    pub fn pick(range: Range, r: std.Random, from: [2]f32, ground: *const terrain.Ground) [2]f32 {
        for (0..picks) |_| {
            const angle = r.float(f32) * std.math.tau;
            const far = range.reach * if (r.float(f32) < 0.4) 1 else @sqrt(r.float(f32));
            const at = [2]f32{ range.home[0] + @sin(angle) * far, range.home[1] + @cos(angle) * far };
            if (!ground.submergedSegment(from, at) or !holds(ground, at, range.depth)) continue;
            const m = range.margin;
            for ([_][2]f32{ .{ m, 0 }, .{ -m, 0 }, .{ 0, m }, .{ 0, -m } }) |o| {
                if (!holds(ground, .{ at[0] + o[0], at[1] + o[1] }, range.depth)) break;
            } else return at;
        }
        return if (ground.submergedSegment(from, range.home)) range.home else from;
    }
};
