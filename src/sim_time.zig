pub const ticks_per_second: f32 = 120;
pub const tick: f32 = 1 / ticks_per_second;

pub fn countDown(timer: *f32) void {
    countDownBy(timer, 1);
}

pub fn countDownBy(timer: *f32, rate: f32) void {
    timer.* = @max(0, timer.* - rate * tick);
}

pub const Debt = struct {
    owed: f32 = 0,

    pub fn drain(d: *Debt, per_second: f32) u8 {
        d.owed += per_second;
        const whole = @floor(d.owed / ticks_per_second);
        d.owed -= whole * ticks_per_second;
        return @intFromFloat(@min(whole, 255));
    }
};

pub fn beats(before: f32, now: f32, every: f32) bool {
    return @floor(now / every) > @max(0, @floor(before / every));
}

pub fn ticksOf(seconds: f32) usize {
    return @intFromFloat(@ceil(seconds / tick));
}

pub fn overlap(comptime lifetime: f32, comptime spacing: f32) usize {
    return @intFromFloat(@ceil((lifetime + 2 * tick) / spacing));
}
