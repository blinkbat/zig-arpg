pub const ticks_per_second: f32 = 120;
pub const tick: f32 = 1 / ticks_per_second;

pub fn countDown(timer: *f32) void {
    timer.* = @max(0, timer.* - tick);
}

pub fn ticksOf(seconds: f32) usize {
    return @intFromFloat(@ceil(seconds / tick));
}
