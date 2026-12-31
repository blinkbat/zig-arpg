const std = @import("std");

pub const Stage = enum { surroundings, bodies, hero, projectiles, foes, finish, reveal };
pub const Spent = std.EnumArray(Stage, u64);

pub const Watch = struct {
    timer: std.time.Timer,
    spent: Spent = .initFill(0),
};

// Set by the CPU probe. Play leaves it empty.
pub var watch: ?*Watch = null;

pub fn begin() void {
    if (watch) |w| {
        w.spent = .initFill(0);
        w.timer.reset();
    }
}

pub fn lap(stage: Stage) void {
    if (watch) |w| w.spent.getPtr(stage).* += w.timer.lap();
}
