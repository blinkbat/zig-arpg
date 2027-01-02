const std = @import("std");
const calc = @import("calc.zig");
const mix = @import("sound_mix.zig");
const Crowd = @import("sound_bank.zig").Crowd;
const Samples = mix.Samples;
extern fn reverie_open(record: c_int, rate: c_uint) c_int;
extern fn reverie_close() void;
extern fn reverie_decode(bytes: [*]const u8, length: usize, out: [*]f32, capacity: c_uint, rate: c_uint) c_uint;

pub fn decode(bytes: []const u8) ![]f32 {
    const data = try mix.alloc.alloc(f32, mix.limit + 1);
    errdefer mix.alloc.free(data);
    const n = reverie_decode(bytes.ptr, bytes.len, data.ptr, @intCast(data.len), mix.rate);
    if (n == 0) return error.InvalidWave;
    if (n > mix.limit) return error.TakeTooLong;
    for (data[0..n]) |*x| {
        if (!std.math.isFinite(x.*)) return error.InvalidWave;
        x.* = std.math.clamp(x.*, -1, 1);
    }
    return mix.alloc.realloc(data, n);
}

pub const Channel = enum { effect, speech, menu };

const burst_frames = mix.frames(@import("sound_bank.zig").burst * mix.rate);
const coincident_frames = 20 * mix.frames_per_ms;
const glide_step = 1.0 / (5.0 * mix.frames_per_ms);

const Waver = struct {
    phase: f32,
    advance: f32,
    delay: f32,
    wet: f32,
    gain: f32,

    fn init(random: std.Random) Waver {
        return .{
            .phase = random.float(f32),
            .advance = calc.between(random, 0.65, 1.8) / mix.rate,
            .delay = calc.between(random, 0.18, 0.58) * mix.frames_per_ms,
            .wet = calc.between(random, 0.012, 0.028),
            .gain = calc.between(random, 0.978, 0.994),
        };
    }

    fn apply(w: *Waver, samples: Samples, pos: usize) f32 {
        const wave = calc.ease(@abs(2 * w.phase - 1), 0, 1);
        w.phase += w.advance;
        if (w.phase >= 1) w.phase -= 1;
        const delay = w.delay + 0.42 * mix.frames_per_ms * wave;
        const whole: usize = @intFromFloat(delay);
        const late = std.math.lerp(
            if (pos >= whole) samples[pos - whole] else 0,
            if (pos > whole) samples[pos - whole - 1] else 0,
            delay - mix.float(whole),
        );
        return std.math.lerp(samples[pos], late, w.wet) * (w.gain + 0.006 * (2 * wave - 1));
    }
};

const Voice = struct {
    samples: Samples = &.{},
    pos: usize = 0,
    loop: bool = false,
    volume: f32 = 1,
    channel: Channel = .effect,
    waver: ?Waver = null,
    crowd: ?Crowd = null,
    share: f32 = 1,
    level: f32 = 1,

    fn varied(samples: Samples, volume: f32, channel: Channel, random: std.Random) Voice {
        return .{ .samples = samples, .volume = volume, .level = volume, .channel = channel, .waver = .init(random) };
    }

    fn burstsWith(v: *const Voice, crowd: Crowd) bool {
        return v.pos < @min(v.samples.len, burst_frames) and v.crowd != null and std.meta.eql(v.crowd.?, crowd);
    }

    fn add(v: *Voice, out: []f32) void {
        const target = v.volume * v.share;
        if (v.pos == 0) v.level = target;
        for (out) |*sample| {
            if (v.pos == v.samples.len) break;
            const value = if (v.waver) |*w| w.apply(v.samples, v.pos) else v.samples[v.pos];
            v.level += std.math.clamp(target - v.level, -glide_step, glide_step);
            sample.* += value * v.level;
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
    fn join(bus: *Bus, voice: Voice) void {
        const crowd = voice.crowd orelse {
            bus.free().* = voice;
            return;
        };
        for (&bus.voices) |*v| {
            if (v.samples.ptr != voice.samples.ptr or v.pos >= coincident_frames or !v.burstsWith(crowd)) continue;
            v.volume = @max(v.volume, voice.volume);
            break;
        } else bus.free().* = voice;
        var loudest: f32 = 0;
        var power: f32 = 0;
        for (&bus.voices) |*v| {
            if (!v.burstsWith(crowd)) continue;
            loudest = @max(loudest, v.volume);
            power += v.volume * v.volume;
        }
        if (power == 0) return;
        for (&bus.voices) |*v| {
            if (v.burstsWith(crowd)) v.share = loudest / @sqrt(power);
        }
    }
    fn free(bus: *Bus) *Voice {
        var next = &bus.voices[0];
        for (&bus.voices) |*v| {
            if (v.pos == v.samples.len) return v;
            if (v.pos > next.pos) next = v;
        }
        return next;
    }
    fn hush(bus: *Bus) void {
        bus.speech = .{};
        for (&bus.voices) |*v| {
            if (v.channel != .menu) v.* = .{};
        }
    }
    fn measure(bus: *Bus, values: Samples) void {
        for (values) |x| bus.peak = @max(bus.peak, @abs(x));
        bus.clipped = bus.clipped or bus.peak >= 0.999;
    }
};
// The player's volume stays outside the bus so it survives a new bus and never alters meters or recordings.
const Fader = struct {
    gain: f32 = 1,
    target: f32 = 1,

    fn apply(f: *Fader, out: []f32) void {
        const from = f.gain;
        const step = (f.target - from) / @as(f32, @floatFromInt(@max(1, out.len)));
        for (out, 1..) |*x, i| x.* *= from + step * @as(f32, @floatFromInt(i));
        f.gain = f.target;
    }
};
var shared = Bus{};
var fader = Fader{};
var lock = std.Thread.Mutex{};
// Opening the playback device can take half a second, so one thread owns it from opening to closing.
var speaker: ?std.Thread = null;
var ready = std.Thread.ResetEvent{};
var quit = std.Thread.ResetEvent{};
var sounding = false;
var retry_at: i64 = 0;
const retry_ms = 3000;

export fn reverie_mix(out: [*]f32, in: ?[*]const f32, n: c_uint) callconv(.c) void {
    lock.lock();
    defer lock.unlock();
    shared.process(out[0..n], in);
    fader.apply(out[0..n]);
}
pub fn initialGain(gain: f32) void {
    fader = .{ .gain = gain, .target = gain };
}
pub fn setGain(gain: f32) void {
    lock.lock();
    defer lock.unlock();
    fader.target = gain;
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
    if (speaker) |thread| {
        quit.set();
        thread.join();
        speaker = null;
        ready.reset();
        quit.reset();
    }
    reverie_close();
    shared = .{};
}

fn serve() void {
    sounding = reverie_open(0, mix.rate) != 0;
    ready.set();
    quit.wait();
    reverie_close();
}

pub fn warm() void {
    if (@import("builtin").is_test) return;
    if (speaker != null) {
        if (!ready.isSet() or sounding or std.time.milliTimestamp() < retry_at) return;
        shutdown();
    }
    retry_at = std.time.milliTimestamp() + retry_ms;
    speaker = std.Thread.spawn(.{}, serve, .{}) catch null;
}

fn openOutput() !void {
    warm();
    if (speaker == null) return error.NoPlaybackDevice;
    ready.wait();
    if (sounding) return;
    shutdown();
    return error.NoPlaybackDevice;
}

pub fn start(samples: Samples, loop: bool, capture: []f32) !void {
    try startVoice(.{ .samples = samples, .loop = loop }, capture);
}

pub fn example(samples: Samples) !void {
    try startVoice(.varied(samples, 1, .effect, std.crypto.random), &.{});
}

fn startVoice(voice: Voice, capture: []f32) !void {
    stop();
    if (capture.len != 0) {
        shutdown();
        if (reverie_open(1, mix.rate) == 0) return error.NoMicrophone;
    } else try openOutput();
    lock.lock();
    defer lock.unlock();
    shared = .{ .preview = voice, .capture = capture };
}

pub fn hush() void {
    lock.lock();
    defer lock.unlock();
    shared.hush();
}

pub fn silenceSpeech() void {
    lock.lock();
    defer lock.unlock();
    shared.speech = .{};
}

pub fn play(samples: Samples, volume: f32, channel: Channel, crowd: ?Crowd) void {
    warm();
    if (!ready.isSet() or !sounding) return;
    var voice = Voice.varied(samples, volume, channel, std.crypto.random);
    voice.crowd = crowd;
    lock.lock();
    defer lock.unlock();
    if (channel == .speech) {
        shared.speech = voice;
        return;
    }
    shared.join(voice);
}

test "game sounds waver independently without changing timing or the editing preview" {
    var prng = std.Random.DefaultPrng.init(39);
    var source: [mix.rate]f32 = undefined;
    for (&source, 0..) |*x, i| x.* = @cos(mix.float(i) * 0.09);
    var dry = Voice{ .samples = &source };
    var clean: [source.len]f32 = @splat(0);
    dry.add(&clean);
    for (std.enums.values(Channel)) |channel| {
        var voice = Voice.varied(&source, 1, channel, prng.random());
        var split = voice;
        var other = Voice.varied(&source, 1, channel, prng.random());
        var out: [source.len]f32 = @splat(0);
        var chunks: [source.len]f32 = @splat(0);
        var repeat: [source.len]f32 = @splat(0);
        voice.add(&out);
        other.add(&repeat);
        var start_at: usize = 0;
        while (start_at < chunks.len) : (start_at += 127) split.add(chunks[start_at..@min(chunks.len, start_at + 127)]);
        try std.testing.expectEqual(source.len, voice.pos);
        try std.testing.expectEqualSlices(f32, &out, &chunks);
        try std.testing.expect(!std.mem.eql(f32, &out, &repeat));
        var shifted = false;
        for (clean, out) |x, y| {
            try std.testing.expect(@abs(y) <= 1 and @abs(y - x) < 0.085);
            if (@abs(x) < 0.001 and @abs(y) > 0.005) shifted = true;
        }
        try std.testing.expect(shifted);
    }
    try std.testing.expectEqualSlices(f32, &source, &clean);
}

fn loudness(bus: *Bus, out: []f32) f32 {
    bus.process(out, null);
    var power: f32 = 0;
    for (out) |x| power += x * x;
    return @sqrt(power / mix.float(out.len));
}

test "one blow on a crowd of foes is as loud as on one" {
    var cries: [4][mix.rate / 2]f32 = undefined;
    for (&cries, [_]f32{ 210, 330, 470, 620 }) |*cry, pitch| {
        for (cry, 0..) |*x, i| x.* = 0.2 * @sin(std.math.tau * pitch * mix.float(i) / mix.rate);
    }
    var out: [burst_frames]f32 = undefined;
    var single = Bus{};
    single.join(.{ .samples = &cries[0], .crowd = .foes_struck });
    const alone = loudness(&single, &out);
    for ([_]usize{ 1, 2, 4 }) |kinds| {
        var bus = Bus{};
        for (0..16) |i| bus.join(.{ .samples = &cries[i % kinds], .crowd = .foes_struck });
        try std.testing.expectApproxEqRel(alone, loudness(&bus, &out), 0.02);
        var sounding_voices: usize = 0;
        for (&bus.voices) |*v| sounding_voices += @intFromBool(v.samples.len != 0);
        try std.testing.expectEqual(kinds, sounding_voices);
    }
}

test "the nearest foe sets a crowd's loudness and a later blow sounds in full" {
    const cry: [mix.rate]f32 = @splat(0.25);
    var bus = Bus{};
    for ([_]f32{ 0.5, 1, 0.25 }) |near| bus.join(.{ .samples = &cry, .volume = near, .crowd = .foes_struck });
    try std.testing.expectEqual(@as(f32, 1), bus.voices[0].volume);
    var out: [burst_frames]f32 = undefined;
    bus.process(&out, null);
    bus.join(.{ .samples = &cry, .crowd = .foes_struck });
    for (bus.voices[0..2]) |v| try std.testing.expectEqual(@as(f32, 1), v.share);
}

test "foes cut one after another in a sweep are each heard without a jump in level" {
    const cry: [mix.rate]f32 = @splat(0.25);
    var bus = Bus{};
    var out: [2 * coincident_frames]f32 = undefined;
    var last: f32 = 0.25;
    for (0..3) |i| {
        bus.join(.{ .samples = &cry, .crowd = .foes_struck });
        try std.testing.expectEqual(cry.len, bus.voices[i].samples.len);
        const carried = bus.voices[0];
        bus.process(&out, null);
        if (i != 0) try std.testing.expect(@abs(carried.level - bus.voices[0].level) > 0.1);
        var voice = carried;
        var tail: [out.len]f32 = @splat(0);
        voice.add(&tail);
        for (tail) |x| {
            try std.testing.expect(@abs(x - last) <= 0.25 * glide_step + 1e-6);
            last = x;
        }
    }
}

test "pausing silences the world and lets the menu sound that opened it finish" {
    var bus = Bus{ .speech = .{ .samples = &.{0.5} } };
    bus.voices[0] = .{ .samples = &.{0.25} };
    bus.voices[1] = .{ .samples = &.{0.125}, .channel = .menu };
    bus.hush();
    var out: [1]f32 = undefined;
    bus.process(&out, null);
    try std.testing.expectEqual(@as(f32, 0.125), out[0]);
}

test "a muted launch is silent from the first audio sample" {
    const before = fader;
    defer fader = before;
    initialGain(0);
    var out = [_]f32{ 1, 1, 1, 1 };
    fader.apply(&out);
    try std.testing.expectEqual([_]f32{ 0, 0, 0, 0 }, out);
}

test "the player's volume glides to silence without a click and leaves the meter alone" {
    var bus = Bus{ .preview = .{ .samples = &.{0.5}, .loop = true } };
    var volume = Fader{ .target = 0 };
    var out: [4]f32 = undefined;
    for (0..2) |block| {
        for (&out) |*x| bus.process(x[0..1], null);
        volume.apply(&out);
        const expected: [4]f32 = if (block == 0) .{ 0.375, 0.25, 0.125, 0 } else @splat(0);
        try std.testing.expectEqualSlices(f32, &expected, &out);
        try std.testing.expectEqual(@as(f32, 0.5), bus.peak);
    }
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
