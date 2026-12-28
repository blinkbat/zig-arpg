const std = @import("std");
const mix = @import("sound_mix.zig");
const Samples = mix.Samples;
extern fn wander_open(record: c_int, rate: c_uint) c_int;
extern fn wander_close() void;
extern fn wander_decode(bytes: [*]const u8, length: usize, out: [*]f32, capacity: c_uint, rate: c_uint) c_uint;

pub fn decode(bytes: []const u8) ![]f32 {
    const data = try mix.alloc.alloc(f32, mix.limit + 1);
    defer mix.alloc.free(data);
    const n = wander_decode(bytes.ptr, bytes.len, data.ptr, @intCast(data.len), mix.rate);
    if (n == 0) return error.InvalidWave;
    if (n > mix.limit) return error.TakeTooLong;
    for (data[0..n]) |*x| {
        if (!std.math.isFinite(x.*)) return error.InvalidWave;
        x.* = std.math.clamp(x.*, -1, 1);
    }
    return mix.alloc.dupe(f32, data[0..n]);
}

const Voice = struct {
    samples: Samples = &.{},
    pos: usize = 0,
    loop: bool = false,
    volume: f32 = 1,
    fn add(v: *Voice, out: []f32) void {
        for (out) |*sample| {
            if (v.pos == v.samples.len) break;
            sample.* += v.samples[v.pos] * v.volume;
            v.pos += 1;
            if (v.loop and v.pos == v.samples.len) v.pos = 0;
        }
    }
};
pub const Meter = struct { pos: u32 = 0, peak: f32 = 0, done: bool = false, clipped: bool = false };
const Bus = struct {
    preview: Voice = .{},
    voices: [16]Voice = @splat(.{}),
    speech: Voice = .{},
    capture: []f32 = &.{},
    written: usize = 0,
    peak: f32 = 0,
    clipped: bool = false,

    fn process(bus: *Bus, out: []f32, in: ?[*]const f32) void {
        @memset(out, 0);
        bus.preview.add(out);
        bus.speech.add(out);
        for (&bus.voices) |*v| v.add(out);
        for (out) |*x| x.* = std.math.clamp(x.*, -1, 1);
        if (bus.capture.len != 0) {
            const n = @min(out.len, bus.capture.len - bus.written);
            if (in) |ptr| {
                const take = bus.capture[bus.written..][0..n];
                for (take, ptr[0..n]) |*dst, x| {
                    dst.* = if (std.math.isFinite(x)) std.math.clamp(x, -1, 1) else 0;
                }
                bus.written += n;
                bus.measure(take);
            }
        } else bus.measure(out);
    }
    fn measure(bus: *Bus, values: Samples) void {
        for (values) |x| bus.peak = @max(bus.peak, @abs(x));
        bus.clipped = bus.clipped or bus.peak >= 0.999;
    }
};
var shared = Bus{};
var lock = std.Thread.Mutex{};
var output = false;
var failed = false;

export fn wander_mix(out: [*]f32, in: ?[*]const f32, n: c_uint) callconv(.c) void {
    lock.lock();
    defer lock.unlock();
    shared.process(out[0..n], in);
}
pub fn meter() Meter {
    lock.lock();
    defer lock.unlock();
    const rec = shared.capture.len > 0;
    defer shared.peak = 0;
    return .{ .pos = @intCast(if (rec) shared.written else shared.preview.pos), .peak = shared.peak, .clipped = shared.clipped, .done = if (rec) shared.written == shared.capture.len else shared.preview.pos == shared.preview.samples.len };
}

pub fn stop() void {
    lock.lock();
    const recording = shared.capture.len > 0;
    shared = .{};
    lock.unlock();
    if (recording) shutdown();
}

pub fn shutdown() void {
    wander_close();
    output = false;
    failed = false;
    shared = .{};
}

fn openOutput() !void {
    if (output) return;
    output = wander_open(0, mix.rate) != 0;
    failed = !output;
    if (!output) return error.NoPlaybackDevice;
}

pub fn start(samples: Samples, loop: bool, capture: []f32) !void {
    stop();
    if (capture.len != 0) {
        output = false;
        if (wander_open(1, mix.rate) == 0) return error.NoMicrophone;
    } else try openOutput();
    lock.lock();
    defer lock.unlock();
    shared = .{ .preview = .{ .samples = samples, .loop = loop }, .capture = capture };
}

pub fn silenceSpeech() void {
    lock.lock();
    defer lock.unlock();
    shared.speech = .{};
}

pub fn play(samples: Samples, volume: f32, speech: bool) void {
    if (failed or @import("builtin").is_test) return;
    openOutput() catch return;
    lock.lock();
    defer lock.unlock();
    const voice = Voice{ .samples = samples, .volume = volume };
    if (speech) {
        shared.speech = voice;
        return;
    }
    var next = &shared.voices[0];
    for (&shared.voices) |*v| {
        if (v.pos == v.samples.len) {
            next = v;
            break;
        }
        if (v.pos > next.pos) next = v;
    }
    next.* = voice;
}

test "overdub records dry mic in sync with the backing and stops at capacity" {
    var data: [3]f32 = undefined;
    var bus = Bus{ .preview = .{ .samples = &.{ 0.5, -0.25 }, .loop = true }, .capture = &data };
    var out: [4]f32 = undefined;
    bus.process(&out, &.{ 0.25, -1.25, std.math.nan(f32), 0.5 });
    try std.testing.expectEqualSlices(f32, &.{ 0.25, -1, 0 }, &data);
    try std.testing.expectEqualSlices(f32, &.{ 0.5, -0.25, 0.5, -0.25 }, &out);
    try std.testing.expect(bus.clipped);
}
