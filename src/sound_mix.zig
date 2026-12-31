const std = @import("std");
const math = std.math;
pub const rate = 48000;
pub const frames_per_ms = rate / 1000;
pub const limit = 60 * rate;
pub const tracks = 6;
pub const capacity = 96;
pub const Name = @import("map_script.zig").Label;
pub const alloc = std.heap.page_allocator;
pub const Samples = []const f32;
pub const min_gain = -36;
pub const max_gain = 12;
const pcm_peak = std.math.maxInt(i16);

pub fn validGain(gain: f32) bool {
    return gain >= min_gain and gain <= max_gain;
}

pub fn pcmSample(v: f32) i16 {
    return @intFromFloat(@round(math.clamp(v, -1, 1) * pcm_peak));
}

pub fn silentPcm(data: Samples) bool {
    for (data) |v| if (pcmSample(v) != 0) return false;
    return true;
}

test "a quiet mix needs at least one nonzero sample after encoding" {
    try std.testing.expect(silentPcm(&.{ 0, amp(-108), -amp(-108) }));
    try std.testing.expect(!silentPcm(&.{ 0, -amp(-90) }));
}

pub fn writePcm(data: Samples, w: anytype) !void {
    var buffer: [2048]i16 = undefined;
    var chunks = std.mem.window(f32, data, buffer.len, buffer.len);
    while (chunks.next()) |chunk| {
        const dest = buffer[0..chunk.len];
        for (chunk, dest) |v, *dst| dst.* = std.mem.nativeToLittle(i16, pcmSample(v));
        try w.writeAll(std.mem.sliceAsBytes(dest));
    }
}

pub fn readPcm(sample: i16) f32 {
    return float(sample) / pcm_peak;
}

pub fn quantize(v: f32) f32 {
    return readPcm(pcmSample(v));
}

pub fn float(n: anytype) f32 {
    return @floatFromInt(n);
}

pub fn frames(n: f32) u32 {
    return @intFromFloat(@round(std.math.clamp(n, 0, limit)));
}

pub fn db(x: f32) f32 {
    return 20 * @log10(@max(0.00001, x));
}

pub fn amp(d: f32) f32 {
    return @exp2(d / 6.0206);
}

pub const Style = struct {
    const low_pass_off = 20000;
    const gate_off = -80;

    gain: f32 = 0,
    fade_in: f32 = 3,
    fade_out: f32 = 7,
    high_pass: f32 = 0,
    low_pass: f32 = low_pass_off,
    gate: f32 = gate_off,
    compress: f32 = 0,
    drive: f32 = 0,
    echo: f32 = 0,
    delay: f32 = 160,
    room: f32 = 0,
    tremolo: f32 = 0,
    pulse: f32 = 6,
    bypass: bool = false,

    pub const Field = std.meta.FieldEnum(Style);
    pub const Knob = struct {
        key: Field,
        label: []const u8,
        low: f32,
        high: f32,
        step: f32,
        unit: []const u8,

        fn knob(key: Field, label: []const u8, low: f32, high: f32, step: f32, unit: []const u8) Knob {
            return .{ .key = key, .label = label, .low = low, .high = high, .step = step, .unit = unit };
        }
        pub fn get(self: Knob, s: *const Style) f32 {
            switch (self.key) {
                .bypass => unreachable,
                inline else => |tag| return @field(s, @tagName(tag)),
            }
        }
        pub fn set(self: Knob, s: *Style, value: f32) void {
            switch (self.key) {
                .bypass => unreachable,
                inline else => |tag| @field(s, @tagName(tag)) = value,
            }
        }
    };
    const k = Knob.knob;
    pub const gain_knob = k(.gain, "Gain", -36, 36, 0.5, "dB");
    pub const knobs = [_]Knob{
        gain_knob,                                   k(.fade_in, "Fade in", 0, 1000, 1, "ms"),              k(.fade_out, "Fade out", 0, 2000, 1, "ms"),
        k(.high_pass, "Low cut", 0, 2000, 10, "Hz"), k(.low_pass, "High cut", 200, low_pass_off, 50, "Hz"), k(.gate, "Noise gate", gate_off, -15, 1, "dB"),
        k(.compress, "Compressor", 0, 100, 1, "%"),  k(.drive, "Drive", 0, 100, 1, "%"),                    k(.echo, "Echo", 0, 85, 1, "%"),
        k(.delay, "Delay", 20, 800, 1, "ms"),        k(.room, "Room", 0, 100, 1, "%"),                      k(.tremolo, "Tremolo", 0, 100, 1, "%"),
        k(.pulse, "Rate", 1, 25, 0.5, "Hz"),
    };

    comptime {
        var fields = std.EnumSet(Field).initOne(.bypass);
        for (knobs) |knob| {
            if (fields.contains(knob.key)) @compileError("Duplicate sound control " ++ @tagName(knob.key));
            fields.insert(knob.key);
        }
        if (fields.count() != std.enums.values(Field).len) @compileError("Every sound effect needs a control and a validation range");
    }

    fn echoDelay(s: *const Style) u32 {
        return frames(s.delay * frames_per_ms);
    }
    fn echoFeedback(s: *const Style) f32 {
        return s.echo * 0.01;
    }
    fn roomFeedback(s: *const Style) f32 {
        return s.room * 0.002;
    }

    pub fn valid(s: *const Style) bool {
        for (knobs) |knob| if (!(knob.get(s) >= knob.low and knob.get(s) <= knob.high)) return false;
        return true;
    }
};

pub const Block = struct {
    source: u16,
    track: u8,
    at: u32,
    first: u32 = 0,
    len: u32,
    reverse: bool = false,
    style: Style = .{},

    pub fn end(b: Block) u32 {
        return b.at + b.len;
    }
    pub fn fitsTimeline(b: Block) bool {
        return b.len > 0 and b.at <= limit and b.len <= limit - b.at;
    }
    pub fn validSource(b: Block, length: usize) bool {
        return length <= limit and b.first +| b.len <= length and b.track < tracks and b.style.valid();
    }
    pub fn crop(b: *Block, start: u32, stop: u32) void {
        b.first += if (b.reverse) b.end() - stop else start - b.at;
        b.at = start;
        b.len = stop - start;
    }
    pub fn sample(b: Block, data: Samples, i: usize) f32 {
        return data[b.first + if (b.reverse) b.len - i - 1 else i];
    }
    pub fn tail(b: Block) u32 {
        const s = b.style;
        if (s.bypass) return 0;
        return @min(limit - b.end(), ringing(s.echoDelay(), s.echoFeedback()) + ringing(std.mem.max(u32, &room_taps), room_taps.len * s.roomFeedback()));
    }
};
const room_taps = [_]u32{ 1277, 1789, 2131, 2683 };
const tail_floor = 0.01;

fn ringing(period: u32, feedback: f32) u32 {
    if (feedback <= 0) return 0;
    const repeats: u32 = @intFromFloat(@max(1, @ceil(@log(@as(f32, tail_floor)) / @log(feedback))));
    return period * repeats;
}

test "every echo and room setting rings down before its tail ends" {
    const source = [_]f32{0.5} ** 64;
    for ([_]Style{
        .{ .echo = 85, .delay = 20, .fade_in = 0, .fade_out = 0 },
        .{ .echo = 36, .delay = 225, .fade_in = 0, .fade_out = 0 },
        .{ .echo = 1, .fade_in = 0, .fade_out = 0 },
        .{ .room = 100, .fade_in = 0, .fade_out = 0 },
        .{ .room = 1, .fade_in = 0, .fade_out = 0 },
    }) |style| {
        var state = State{};
        const block = Block{ .source = 0, .track = 0, .at = 0, .len = source.len, .style = style };
        try state.blocks.append(block);
        const out = try render(&state, &.{&source}, null);
        defer alloc.free(out);
        try std.testing.expect(block.tail() > 0);
        const last = if (style.echo > 0) style.echoDelay() else std.mem.max(u32, &room_taps);
        for (out[out.len -| last..]) |v| try std.testing.expect(@abs(v) <= 0.5 * 0.03);
    }
}

pub const Track = struct { mute: bool = false, solo: bool = false, gain: f32 = 0 };
pub const State = struct {
    name: Name = .{},
    lanes: [tracks]Track = @splat(.{}),
    blocks: std.BoundedArray(Block, capacity) = .{},
    normalize: bool = false,
    gain: f32 = 0,

    pub fn audible(s: *const State, track: usize) bool {
        if (s.lanes[track].mute) return false;
        for (s.lanes) |lane| if (lane.solo) return s.lanes[track].solo;
        return true;
    }
    pub fn duration(s: *const State) u32 {
        var result: u32 = 0;
        for (s.blocks.constSlice()) |b| result = @max(result, b.end() + b.tail());
        return result;
    }
    pub fn split(s: *State, index: usize, at: u32) !void {
        const b = &s.blocks.slice()[index];
        if (at <= b.at or at >= b.end()) return error.PlaceCursorInsideBlock;
        var second = b.*;
        second.crop(at, b.end());
        s.blocks.append(second) catch return error.TooManyBlocks;
        b.crop(b.at, at);
    }
    fn equalBlocks(s: *const State, other: *const State) bool {
        if (s.blocks.len != other.blocks.len) return false;
        for (s.blocks.constSlice(), other.blocks.constSlice()) |a, b| if (!std.meta.eql(a, b)) return false;
        return true;
    }
    pub fn same(s: *const State, other: *const State) bool {
        return s.gain == other.gain and s.normalize == other.normalize and std.meta.eql(s.lanes, other.lanes) and
            std.mem.eql(u8, s.name.items(), other.name.items()) and equalBlocks(s, other);
    }
};

pub const active_rms_db = -18;
pub const peak_room_db = 1;

pub const Level = struct {
    rms: f32 = 0,
    peak: f32 = 0,
    pub fn correction(l: Level) f32 {
        if (l.rms < 0.00001) return 0;
        return @min(Style.gain_knob.high, active_rms_db - db(l.rms), -peak_room_db - db(l.peak));
    }
};

pub fn measure(data: Samples) Level {
    return measureAt(data, 0, data.len);
}

fn measureAt(data: Samples, at: usize, duration: usize) Level {
    var peak: f32 = 0;
    var energy: f64 = 0;
    var count: usize = 0;
    const window_size = rate / 20;
    var powers: [std.math.divCeil(usize, limit, window_size) catch unreachable]f32 = undefined;
    var n: usize = 0;
    var start = at - at % window_size;
    while (start < at + data.len) : (start += window_size) {
        const end = @min(start + window_size, duration);
        const window = data[start -| at..@min(data.len, end - at)];
        var sum: f32 = 0;
        for (window) |v| {
            peak = @max(peak, @abs(v));
            sum += v * v;
        }
        const power = sum / float(end - start);
        if (power > 0.0000001) {
            powers[n] = power;
            n += 1;
            energy += power;
        }
    }
    const threshold = energy / @as(f64, @floatFromInt(@max(1, n))) * 0.1;
    energy = 0;
    for (powers[0..n]) |power| if (power >= threshold) {
        energy += power;
        count += 1;
    };
    return .{ .peak = peak, .rms = @floatCast(@sqrt(energy / @as(f64, @floatFromInt(@max(1, count))))) };
}

fn process(data: []f32, b: Block, source: Samples) void {
    const s = if (b.style.bypass) Style{ .fade_in = 0, .fade_out = 0 } else b.style;
    const gain = amp(s.gain);
    const low = 1 - @exp(-2 * math.pi * s.high_pass / rate);
    const high = if (s.low_pass >= Style.low_pass_off) 1 else 1 - @exp(-2 * math.pi * s.low_pass / rate);
    const gate_enabled = s.gate > Style.gate_off;
    const threshold = amp(s.gate);
    var bass: f32 = 0;
    var filtered: f32 = 0;
    var envelope: f32 = 0;
    var gate: f32 = 0;
    const drive = 1 + s.drive * 0.12;
    for (data[0..b.len], 0..) |*v, i| {
        const x = b.sample(source, i);
        bass += low * (x - bass);
        filtered += high * (x - bass - filtered);
        var out = filtered;
        if (gate_enabled or s.compress > 0) {
            envelope = @max(@abs(filtered), envelope * 0.9994);
            if (gate_enabled) {
                gate += if (envelope >= threshold) (1 - gate) * 0.08 else -gate * 0.002;
                out *= gate;
            }
            if (s.compress > 0) out /= 1 + s.compress * 0.035 * @max(0, envelope - 0.12);
        }
        if (s.drive > 0) out = math.tanh(out * drive);
        if (s.tremolo > 0) out *= 1 - s.tremolo * 0.005 * (1 - @cos(float(i) * (2 * math.pi / @as(f32, rate)) * s.pulse));
        const a = if (s.fade_in > 0) float(i) / (frames_per_ms * s.fade_in) else 1;
        const z = if (s.fade_out > 0) float(b.len - 1 - i) / (frames_per_ms * s.fade_out) else 1;
        v.* = out * gain * @min(1, a, z);
    }
    @memset(data[b.len..], 0);
    if (s.echo > 0) {
        const delay = s.echoDelay();
        for (@min(delay, data.len)..data.len) |i| data[i] += data[i - delay] * s.echoFeedback();
    }
    if (s.room > 0) {
        for (0..data.len) |i| {
            var wet: f32 = 0;
            for (room_taps) |tap| if (i >= tap) {
                wet += data[i - tap];
            };
            data[i] += wet * s.roomFeedback();
        }
    }
    const tail_fade = 10 * frames_per_ms;
    if (b.tail() > 0) for (0..@min(b.tail(), tail_fade)) |i| {
        data[data.len - 1 - i] *= float(i) / tail_fade;
    };
}

const MixPlan = struct {
    const Mode = enum { skip, direct, add };

    scratch: u32 = 0,
    through: u32 = 0,
    modes: [capacity]Mode = @splat(.skip),

    fn init(state: *const State, only: ?usize) MixPlan {
        var plan = MixPlan{};
        const blocks = state.blocks.constSlice();
        for (blocks, 0..) |b, i| {
            const included = if (only) |index| index == i else state.audible(b.track);
            if (!included) continue;
            const length = b.len + b.tail();
            const end = b.at + length;
            const overlap = if (b.at >= plan.through) false else for (blocks[0..i], 0..) |earlier, j| {
                if (plan.modes[j] != .skip and earlier.at < end and b.at < earlier.end() + earlier.tail()) break true;
            } else false;
            if (overlap) {
                plan.modes[i] = .add;
                plan.scratch = @max(plan.scratch, length);
            } else plan.modes[i] = .direct;
            plan.through = @max(plan.through, end);
        }
        return plan;
    }
};

pub fn render(state: *const State, sources: []const Samples, only: ?usize) ![]f32 {
    const duration = state.duration();
    const origin = if (only) |i| state.blocks.constSlice()[i].at else 0;
    const plan = MixPlan.init(state, only);
    const out = try alloc.alloc(f32, if (only != null) plan.through - origin else duration);
    errdefer alloc.free(out);
    @memset(out, 0);
    const temp = try alloc.alloc(f32, plan.scratch);
    defer alloc.free(temp);
    for (state.blocks.constSlice(), 0..) |b, i| {
        const mode = plan.modes[i];
        if (mode == .skip) continue;
        const dest = out[b.at - origin ..][0 .. b.len + b.tail()];
        const data = if (mode == .add) temp[0..dest.len] else dest;
        process(data, b, sources[b.source]);
        const gain = amp(state.lanes[b.track].gain);
        if (mode == .add) {
            for (dest, data) |*v, x| v.* += x * gain;
        } else {
            for (dest) |*v| {
                const scaled = v.* * gain;
                v.* = if (scaled == 0) 0 else scaled;
            }
        }
    }
    const correction = if (state.normalize) measureAt(out, origin, duration).correction() else 0;
    const gain = amp(state.gain + correction);
    if (gain != 1) {
        for (out) |*v| v.* *= gain;
    }
    return out;
}

test "PCM export keeps little-endian rounding and a partial final buffer" {
    var data: [4099]f32 = undefined;
    for (&data, 0..) |*v, i| v.* = float(i) / 1800 - 1.1;
    var bytes: [data.len * 2]u8 = undefined;
    var stream = std.io.fixedBufferStream(&bytes);
    try writePcm(&data, stream.writer());
    try std.testing.expectEqual(bytes.len, stream.pos);
    for (data, 0..) |v, i| {
        const expected: i16 = @intFromFloat(@round(math.clamp(v, -1, 1) * pcm_peak));
        try std.testing.expectEqual(expected, std.mem.readInt(i16, bytes[i * 2 ..][0..2], .little));
    }
}

test "mix scratch space is only needed for blocks that can overlap earlier audio" {
    var state = State{};
    try state.blocks.append(.{ .source = 0, .track = 0, .at = limit - rate, .len = rate });
    try state.blocks.append(.{ .source = 1, .track = 1, .at = 0, .len = rate, .style = .{ .room = 50 } });
    try std.testing.expectEqual(limit, state.duration());
    try std.testing.expectEqual(0, MixPlan.init(&state, null).scratch);
    const ringing_length = rate + state.blocks.constSlice()[1].tail();
    state.blocks.slice()[0].at = ringing_length;
    try std.testing.expectEqual(0, MixPlan.init(&state, null).scratch);
    state.blocks.slice()[0].at -= 1;
    try std.testing.expectEqual(ringing_length, MixPlan.init(&state, null).scratch);
    state.lanes[1].mute = true;
    try std.testing.expectEqual(0, MixPlan.init(&state, null).scratch);
    try std.testing.expectEqual(0, MixPlan.init(&state, 1).scratch);
    state.lanes[1].mute = false;
    state.blocks.slice()[0].at = limit - rate;
    std.mem.swap(Block, &state.blocks.slice()[0], &state.blocks.slice()[1]);
    try std.testing.expectEqual(0, MixPlan.init(&state, null).scratch);
    state.blocks.slice()[1].at = rate;
    try std.testing.expectEqual(rate, MixPlan.init(&state, null).scratch);
}

test "direct mixing preserves positive zero at a faded negative sample" {
    var state = State{};
    try state.blocks.append(.{ .source = 0, .track = 0, .at = 0, .len = 2 });
    const out = try render(&state, &.{&.{ -0.5, -0.25 }}, null);
    defer alloc.free(out);
    try std.testing.expectEqual(@as(u32, 0), @as(u32, @bitCast(out[0])));
}

test "audition renders just the block and tail with the same timeline loudness windows" {
    const source = [_]f32{0.02} ** 3127;
    var state = State{ .gain = -3 };
    const block = Block{ .source = 0, .track = 0, .at = 9 * rate + 725, .len = source.len, .style = .{ .echo = 40, .delay = 20 } };
    try state.blocks.append(block);
    try state.blocks.append(.{ .source = 0, .track = 1, .at = limit - 1, .len = 1 });
    state.lanes[0].gain = -2;
    state.lanes[1].mute = true;
    for ([_]bool{ false, true }) |normalized| {
        state.normalize = normalized;
        for ([_]u32{ block.end() + block.tail(), limit }) |end| {
            state.blocks.slice()[1].at = end - 1;
            const full = try render(&state, &.{&source}, null);
            defer alloc.free(full);
            state.lanes[0].mute = true;
            const clip = try render(&state, &.{&source}, 0);
            defer alloc.free(clip);
            state.lanes[0].mute = false;
            try std.testing.expectEqualSlices(f32, full[block.at .. block.end() + block.tail()], clip);
        }
    }
}

test "normalize matches active sound across silence and protects transient peaks" {
    var data = [_]f32{0} ** 4800;
    @memset(data[2400..], 0.0125);
    const level = measure(&data);
    try std.testing.expectApproxEqAbs(@as(f32, active_rms_db), db(level.rms) + level.correction(), 0.01);
    data[3000] = 1;
    try std.testing.expect(measure(&data).correction() <= -peak_room_db);
    try std.testing.expectEqual(@as(f32, 0), measure(&.{}).correction());
}

test "splitting a block in a full session is refused and leaves the block whole" {
    const block = Block{ .source = 0, .track = 0, .at = 0, .len = 8 };
    var state = State{};
    for (0..capacity) |_| state.blocks.appendAssumeCapacity(block);
    try std.testing.expectError(error.TooManyBlocks, state.split(0, 4));
    try std.testing.expectEqual(block, state.blocks.constSlice()[0]);
}

test "reversed splits preserve the source and solo isolates an overdub" {
    var s = State{};
    try s.blocks.append(.{ .source = 0, .track = 0, .at = 1, .len = 4, .reverse = true, .style = .{ .bypass = true } });
    try s.split(0, 3);
    try s.blocks.append(.{ .source = 0, .track = 1, .at = 2, .len = 2, .style = .{ .bypass = true } });
    const sources = [_]Samples{&.{ 0.1, 0.2, 0.3, 0.4 }};
    const out = try render(&s, &sources, null);
    defer alloc.free(out);
    try std.testing.expectEqualSlices(f32, &.{ 0, 0.4, 0.4, 0.4, 0.1 }, out);
    s.lanes[1].solo = true;
    const solo = try render(&s, &sources, null);
    defer alloc.free(solo);
    try std.testing.expectEqualSlices(f32, &.{ 0, 0, 0.1, 0.2, 0 }, solo);
}

test "filters and fades process a copy and echo repeats beyond the original block" {
    var source = [_]f32{0} ** 480;
    source[20] = 0.5;
    var state = State{};
    try state.blocks.append(.{ .source = 0, .track = 0, .at = 0, .len = source.len, .style = .{ .echo = 50, .delay = 20, .fade_in = 0, .fade_out = 0 } });
    const samples = try render(&state, &.{&source}, null);
    defer alloc.free(samples);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), samples[20 + 960], 0.00001);
    const b = &state.blocks.slice()[0];
    b.style = .{ .low_pass = 400, .fade_in = 5 };
    const filtered = try render(&state, &.{&source}, null);
    defer alloc.free(filtered);
    try std.testing.expect(filtered[20] > 0 and filtered[20] < 0.1 and filtered[21] > 0);
    try std.testing.expectEqual(@as(f32, 0.5), source[20]);
}

test "normalized layers share a loudness target and preserve relative gain before master trim" {
    var source = [_]f32{0.02} ** 4800;
    var state = State{ .normalize = true, .gain = -3 };
    for (0..2) |i| try state.blocks.append(.{ .source = 0, .track = @intCast(i), .at = 0, .len = source.len, .style = .{ .bypass = true } });
    const samples = try render(&state, &.{&source}, null);
    defer alloc.free(samples);
    try std.testing.expectApproxEqAbs(@as(f32, -21), db(measure(samples).rms), 0.01);
    @memset(&source, 0.25);
    const louder = try render(&state, &.{&source}, null);
    defer alloc.free(louder);
    try std.testing.expectApproxEqAbs(samples[500], louder[500], 0.0001);
}
