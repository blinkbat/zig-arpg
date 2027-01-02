const std = @import("std");
const math = std.math;
const effects = @import("sound_effects.zig");
const onePole = effects.onePole;
pub const Style = @import("sound_style.zig").Style;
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
pub const Pcm = i16;
const pcm_peak = std.math.maxInt(Pcm);

pub fn validGain(gain: f32) bool {
    return gain >= min_gain and gain <= max_gain;
}

pub fn pcmSample(v: f32) Pcm {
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
    var buffer: [2048]Pcm = undefined;
    var chunks = std.mem.window(f32, data, buffer.len, buffer.len);
    while (chunks.next()) |chunk| {
        const dest = buffer[0..chunk.len];
        for (chunk, dest) |v, *dst| dst.* = std.mem.nativeToLittle(Pcm, pcmSample(v));
        try w.writeAll(std.mem.sliceAsBytes(dest));
    }
}

pub fn readPcm(sample: Pcm) f32 {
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

pub const Block = struct {
    source: u16,
    track: u8,
    at: u32,
    first: u32 = 0,
    len: u32,
    reverse: bool = false,
    style: Style = .{},

    // `len` counts frames of the recording.
    pub fn span(b: Block) u32 {
        return timeline(b.len, effects.Warp.init(&b.style.heard()).span);
    }
    pub fn end(b: Block) u32 {
        return b.at +| b.span();
    }
    pub fn fitsTimeline(b: Block) bool {
        return b.len > 0 and b.at <= limit and b.span() <= limit - b.at;
    }
    pub fn validSource(b: Block, length: usize) bool {
        return length <= limit and b.first +| b.len <= length and b.track < tracks and b.style.valid();
    }
    // In frames of the recording.
    fn playedBy(b: Block, at: u32) u32 {
        const heard = @as(f64, @floatFromInt(at - b.at)) / @as(f64, @floatFromInt(b.span()));
        const length: f64 = @floatFromInt(b.len);
        return @intFromFloat(math.clamp(@round(effects.Warp.init(&b.style.heard()).source(heard) * length), 0, length));
    }
    pub fn trims(b: Block, length: usize) [2]u32 {
        const last: u32 = @intCast(length - b.first - b.len);
        return if (b.reverse) .{ last, b.first } else .{ b.first, last };
    }
    fn trimEdge(b: *Block, left: bool, removed: i32) void {
        if (removed == 0) return;
        const before = b.span();
        const end_at = b.at + before;
        const s = &b.style;
        if (s.bend_from != s.bend_to) {
            const fraction = @as(f64, @floatFromInt(removed)) / @as(f64, @floatFromInt(b.len));
            const bend = effects.bendAt(s, if (left) fraction else 1 - fraction);
            const knob = @import("sound_style.zig").knobOf(.bend_from);
            const endpoint = if (left) &s.bend_from else &s.bend_to;
            endpoint.* = math.clamp(bend, knob.low, knob.high);
        }
        if (left != b.reverse) b.first = @intCast(@as(i64, b.first) + removed);
        b.len = @intCast(@as(i64, b.len) - removed);
        const after = b.span();
        if (left) b.at = end_at -| after;
        if (s.sweep > 0 and s.sweep_from != s.sweep_to) {
            const fraction = float(after) / float(before);
            const sweep = effects.sweepAt(s, if (left) 1 - fraction else fraction);
            const knob = @import("sound_style.zig").knobOf(.sweep_from);
            const endpoint = if (left) &s.sweep_from else &s.sweep_to;
            endpoint.* = math.clamp(sweep, knob.low, knob.high);
        }
    }
    pub fn setTrim(b: *Block, length: usize, head: u32, rest: u32) void {
        const old = b.trims(length);
        b.trimEdge(true, @as(i32, @intCast(head)) - @as(i32, @intCast(old[0])));
        b.trimEdge(false, @as(i32, @intCast(rest)) - @as(i32, @intCast(old[1])));
        b.at = @min(b.at, limit -| b.span());
    }
    pub fn crop(b: *Block, start: u32, stop: u32) void {
        const head = @min(b.len - 1, b.playedBy(start));
        const rest = b.len - @max(head + 1, b.playedBy(stop));
        b.trimEdge(true, @intCast(head));
        b.trimEdge(false, @intCast(rest));
        b.at = @min(start, limit -| b.span());
    }
    pub fn dragEdge(b: *Block, length: usize, left: bool, width: u32) void {
        const old = b.*;
        const span_frames = b.span();
        if (width > span_frames) {
            var low: u32 = 0;
            var high = b.trims(length)[@intFromBool(!left)];
            const available = if (left) old.end() else limit - old.at;
            var closest = width - span_frames;
            while (low < high) {
                const extra = (low + high + 1) / 2;
                var candidate = old;
                candidate.trimEdge(left, -@as(i32, @intCast(extra)));
                const size = candidate.span();
                const distance = @abs(@as(i64, size) - width);
                if (size <= available and distance <= closest) {
                    closest = @intCast(distance);
                    b.* = candidate;
                }
                if (size <= width) low = extra else high = extra - 1;
            }
        } else if (width < span_frames) {
            const at = b.at + if (left) span_frames - width else width;
            const frame = b.playedBy(at);
            b.trimEdge(left, @intCast(@min(b.len - 1, if (left) frame else b.len - frame)));
        }
        if (left) b.at = old.end() -| b.span();
        if (!b.fitsTimeline()) b.* = old;
    }
    pub fn sample(b: Block, data: Samples, i: usize) f32 {
        return data[b.first + if (b.reverse) b.len - i - 1 else i];
    }
    pub fn tail(b: Block) u32 {
        const s = b.style.heard();
        const late = effects.reverbTail(&s) +
            ringing(effects.metalPeriod(&s), effects.metalFeedback(&s)) +
            ringing(echoDelay(&s), echoFeedback(&s)) +
            ringing(std.mem.max(u32, &room_taps), room_taps.len * roomFeedback(&s));
        return @min(limit -| b.end(), late);
    }
};

fn timeline(count: u32, k: f64) u32 {
    return if (count == 0) 0 else @intFromFloat(math.clamp(@round(@as(f64, @floatFromInt(count)) * k), 1, math.maxInt(u32) / 2));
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

const room_taps = [_]u32{ 1277, 1789, 2131, 2683 };
const tail_floor = 0.01;

pub fn ringing(period: u32, feedback: f32) u32 {
    if (feedback <= 0) return 0;
    const repeats: u32 = @intFromFloat(@max(1, @ceil(@log(@as(f32, tail_floor)) / @log(feedback))));
    return period * repeats;
}

test "every echo, room, reverb and metal setting rings down before its tail ends" {
    const source = [_]f32{0.5} ** 64;
    for ([_]Style{
        .{ .echo = 85, .delay = 20, .fade_in = 0, .fade_out = 0 },
        .{ .echo = 36, .delay = 225, .fade_in = 0, .fade_out = 0 },
        .{ .echo = 1, .fade_in = 0, .fade_out = 0 },
        .{ .room = 100, .fade_in = 0, .fade_out = 0 },
        .{ .room = 1, .fade_in = 0, .fade_out = 0 },
        .{ .reverb = 100, .reverb_time = 0.2, .reverb_dark = 0, .fade_in = 0, .fade_out = 0 },
        .{ .reverb = 100, .reverb_time = 4, .reverb_wait = 100, .fade_in = 0, .fade_out = 0 },
        .{ .metal = 100, .metal_hz = 40, .fade_in = 0, .fade_out = 0 },
    }) |style| {
        var state = State{};
        const block = Block{ .source = 0, .track = 0, .at = 0, .len = source.len, .style = style };
        try state.blocks.append(block);
        const out = try render(&state, &.{&source}, null);
        defer alloc.free(out);
        try std.testing.expect(block.tail() > 0);
        const last = if (style.echo > 0) echoDelay(&style) else if (style.metal > 0) effects.metalPeriod(&style) else if (style.reverb > 0) effects.reverb_step else std.mem.max(u32, &room_taps);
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
    pub fn level(s: *const State, sources: []const Samples) !f32 {
        if (!s.normalize) return s.gain;
        var plain = s.*;
        plain.normalize = false;
        plain.gain = 0;
        const data = try render(&plain, sources, null);
        defer alloc.free(data);
        return s.gain + measure(data).correction();
    }
    pub fn split(s: *State, index: usize, at: u32) !void {
        const b = &s.blocks.slice()[index];
        if (b.len < 2 or at <= b.at or at >= b.end()) return error.PlaceCursorInsideBlock;
        const head = math.clamp(b.playedBy(at), 1, b.len - 1);
        const seam = Style{};
        var second = b.*;
        second.trimEdge(true, @intCast(head));
        second.style.fade_in = @min(b.style.fade_in, seam.fade_in);
        second.at = @min(at, limit - second.span());
        s.blocks.append(second) catch return error.TooManyBlocks;
        b.trimEdge(false, @intCast(b.len - head));
        b.style.bend_to = second.style.bend_from;
        if (b.style.sweep > 0) b.style.sweep_to = second.style.sweep_from;
        b.style.fade_out = @min(b.style.fade_out, seam.fade_out);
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

const Tape = struct {
    const body_hz = 180;
    const body_boost = 1.6;
    const darkest_hz = 1500;
    const fuzz = 7;
    const bias = 0.3;
    const hiss = 0.035;
    const hiss_release = 0.9997;
    const dc_hz = 20;
    const body_pole = onePole(body_hz);
    const dc_pole = onePole(dc_hz);

    wet: f32,
    level: f32,
    roll_off: f32,
    crush_mix: f32,
    crush: effects.Crush = effects.Crush.init(&.{ .bits = 5, .crush_rate = 12 }, 1).?,
    body: f32 = 0,
    offset: f32 = 0,
    envelope: f32 = 0,
    dark: [3]f32 = @splat(0),
    noise: std.Random.DefaultPrng = .init(0),

    fn init(amount: f32, source: Samples) ?Tape {
        const level = if (amount > 0) effects.peakOf(source) else 0;
        if (level == 0) return null;
        const wet = amount * 0.01;
        return .{
            .wet = wet,
            .level = level,
            .roll_off = onePole(Style.low_pass_off * math.pow(f32, @as(f32, darkest_hz) / Style.low_pass_off, wet)),
            .crush_mix = 0.6 * @max(0, wet - 0.4),
        };
    }
    fn play(t: *Tape, v: f32) f32 {
        var x = v / t.level;
        t.body += body_pole * (x - t.body);
        t.envelope = @max(@abs(x), t.envelope * hiss_release);
        x += t.wet * (t.body * body_boost + t.envelope * hiss * (t.noise.random().float(f32) * 2 - 1));
        x += t.wet * (math.tanh(x * (1 + fuzz * t.wet) + bias) - math.tanh(@as(f32, bias)) - x);
        t.offset += dc_pole * (x - t.offset);
        x -= t.offset;
        for (&t.dark) |*stage| {
            stage.* += t.roll_off * (x - stage.*);
            x = stage.*;
        }
        if (t.crush_mix > 0) x = math.lerp(x, t.crush.play(x), t.crush_mix);
        return x * t.level;
    }
};

test "retro tape adds a faint sample hold image while light tape stays clear" {
    const Preset = @import("sound_presets.zig").Preset;
    const Tone = effects.Tone;
    const source = Tone.make(rate / 5, 925);
    var state = State{};
    try state.blocks.append(.{ .source = 0, .track = 0, .at = 0, .len = source.len });
    for ([_]Preset{ .worn, .retro }) |preset| {
        state.blocks.slice()[0].style = preset.effect();
        const out = try render(&state, &.{&source}, null);
        defer alloc.free(out);
        const image = Tone.strength(out, 12000 - 925) / Tone.strength(out, 925);
        if (preset == .retro) {
            try std.testing.expect(image > 0.01 and image < 0.03);
        } else try std.testing.expect(image < 0.002);
    }
}

test "tape thickens lows, dulls highs and adds the same fuzz to quiet and loud takes" {
    const Tone = effects.Tone;
    var source: [rate / 5]f32 = undefined;
    var quiet: [source.len]f32 = undefined;
    for (&source, &quiet, 0..) |*v, *q, i| {
        const turn = float(i) * 2 * math.pi / rate;
        v.* = 0.25 * (@sin(turn * 100) + @sin(turn * 9000));
        q.* = v.* * 0.25;
    }
    var state = State{};
    try state.blocks.append(.{ .source = 0, .track = 0, .at = 0, .len = source.len, .style = .{ .tape = 100, .fade_in = 0, .fade_out = 0 } });
    const out = try render(&state, &.{&source}, null);
    defer alloc.free(out);
    const low = Tone.strength(out, 100);
    try std.testing.expect(low > 0.25);
    try std.testing.expect(Tone.strength(out, 9000) < 0.1 * low);
    try std.testing.expect(Tone.strength(out, 300) > 0.05 * low);
    const soft = try render(&state, &.{&quiet}, null);
    defer alloc.free(soft);
    for (out, soft) |loud, v| try std.testing.expectApproxEqAbs(loud * 0.25, v, 0.0001);
    @memset(&source, 0);
    const silent = try render(&state, &.{&source}, null);
    defer alloc.free(silent);
    try std.testing.expect(silentPcm(silent));
}

fn process(data: []f32, raw: Block, source: Samples) !void {
    var b = raw;
    b.style = raw.style.heard();
    const s = b.style;
    const span = b.span();
    const moved = try effects.warpInto(b, source, data[0..span]);
    const gain = amp(s.gain);
    const low = onePole(s.high_pass);
    const high = if (s.low_pass >= Style.low_pass_off) 1 else onePole(s.low_pass);
    const gate_enabled = s.gate > Style.gate_off;
    const threshold = amp(s.gate);
    var bass: f32 = 0;
    var filtered: f32 = 0;
    var envelope: f32 = 0;
    var gate: f32 = 0;
    const drive = 1 + s.drive * 0.12;
    var tape = Tape.init(s.tape, source);
    var shape = effects.Shape.init(&s, span);
    var grit = effects.Grit.init(&s, source);
    var movement = effects.Movement.init(&s);
    for (data[0..span], 0..) |*v, i| {
        const x = if (moved) v.* else b.sample(source, i);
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
        if (shape) |*stage| out = stage.play(out, i);
        if (tape) |*t| out = t.play(out);
        if (s.drive > 0) out = math.tanh(out * drive);
        if (grit) |*stage| out = stage.play(out, i);
        if (s.tremolo > 0) out *= 1 - s.tremolo * 0.005 * (1 - @cos(float(i) * (2 * math.pi / @as(f32, rate)) * s.pulse));
        if (movement) |*stage| out = stage.play(out, i);
        const a = if (s.fade_in > 0) float(i) / (frames_per_ms * s.fade_in) else 1;
        const z = if (s.fade_out > 0) float(span - 1 - i) / (frames_per_ms * s.fade_out) else 1;
        v.* = out * gain * @min(1, a, z);
    }
    @memset(data[span..], 0);
    effects.ringMetal(&s, data);
    effects.echo(data, echoDelay(&s), echoFeedback(&s), s.echo_dark);
    if (s.room > 0) {
        for (0..data.len) |i| {
            var wet: f32 = 0;
            for (room_taps) |tap| if (i >= tap) {
                wet += data[i - tap];
            };
            data[i] += wet * roomFeedback(&s);
        }
    }
    try effects.reverb(&s, data);
    effects.hold(&s, data);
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
            const length = b.span() + b.tail();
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

pub fn bake(b: Block, source: Samples) ![]f32 {
    const out = try alloc.alloc(f32, b.span() + b.tail());
    errdefer alloc.free(out);
    try process(out, b, source);
    return out;
}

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
        const dest = out[b.at - origin ..][0 .. b.span() + b.tail()];
        const data = if (mode == .add) temp[0..dest.len] else dest;
        try process(data, b, sources[b.source]);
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
    for (s.blocks.constSlice()) |block| try std.testing.expect(!block.style.uses(.sweep));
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

test "splitting a bent, slowed block keeps its length and carries the bend across the cut" {
    var source: [rate / 4]f32 = undefined;
    for (&source, 0..) |*v, i| v.* = 0.5 * @sin(float(i) * 0.05);
    for ([_]bool{ false, true }) |reverse| {
        var state = State{};
        try state.blocks.append(.{ .source = 0, .track = 0, .at = 100, .len = source.len, .reverse = reverse, .style = .{ .speed = 50, .bend_from = 2, .bend_to = -10, .fade_in = 0, .fade_out = 0 } });
        const whole = state.blocks.get(0);
        const before = try render(&state, &.{&source}, null);
        defer alloc.free(before);
        try state.split(0, whole.at + whole.span() / 3);
        const a, const b = .{ state.blocks.get(0), state.blocks.get(1) };
        try std.testing.expectEqual(whole.len, a.len + b.len);
        try std.testing.expectEqual(a.style.bend_to, b.style.bend_from);
        try std.testing.expectApproxEqAbs(float(b.at), float(a.end()), 2);
        try std.testing.expectApproxEqAbs(float(whole.end()), float(b.end()), 2);
        const after = try render(&state, &.{&source}, null);
        defer alloc.free(after);
        const seam = 64;
        for (before[whole.at..][0 .. before.len - whole.at - seam], after[whole.at..][0 .. before.len - whole.at - seam], whole.at..) |x, y, i| {
            if (@abs(@as(i64, @intCast(i)) - b.at) > seam) try std.testing.expectApproxEqAbs(x, y, 0.02);
        }
    }
}

test "cropping a slowed block counts timeline frames and keeps the far edge" {
    var b = Block{ .source = 0, .track = 0, .at = 50, .len = 1000, .style = .{ .speed = 50 } };
    try std.testing.expectEqual(2050, b.end());
    b.crop(250, 1850);
    try std.testing.expect(b.at == 250 and b.first == 100 and b.len == 800 and b.end() == 1850);
    b.style.bypass = true;
    try std.testing.expectEqual(1050, b.end());
    b.style = .{ .speed = 25, .stretch = 400, .bend_from = -24, .bend_to = -24 };
    b.len = limit;
    try std.testing.expect(!b.fitsTimeline());
}

test "cropping a bent block cuts at the audio under the cursor" {
    var source: [rate / 2]f32 = undefined;
    for (&source, 0..) |*v, i| v.* = float(i);
    const quarter_ms = rate / 4000;
    for ([_]bool{ false, true }) |reverse| {
        const whole = Block{ .source = 0, .track = 0, .at = 100, .len = source.len, .reverse = reverse, .style = .{ .bend_to = 12, .fade_in = 0, .fade_out = 0 } };
        const warped = try alloc.alloc(f32, whole.span());
        defer alloc.free(warped);
        try std.testing.expect(try effects.warpInto(whole, &source, warped));
        const start, const stop = .{ whole.at + whole.span() / 4, whole.at + whole.span() / 2 };
        var b = whole;
        b.crop(start, stop);
        try std.testing.expectEqual(start, b.at);
        try std.testing.expect(@abs(@as(i64, b.end()) - stop) <= 1);
        try std.testing.expectApproxEqAbs(warped[start - whole.at], b.sample(&source, 0), quarter_ms);
        try std.testing.expectApproxEqAbs(warped[stop - whole.at], b.sample(&source, b.len - 1), quarter_ms);
    }
}

test "cursor and drag trims keep the same bend and restore both ends of a sweep" {
    for ([_]bool{ false, true }) |reverse| {
        const original = Block{ .source = 0, .track = 0, .at = 1000, .len = rate, .reverse = reverse, .style = .{ .bend_to = 12, .sweep = 80 } };
        const mid = original.at + original.span() / 2;
        for ([_]bool{ false, true }) |left| {
            var cursor = original;
            cursor.crop(if (left) mid else original.at, if (left) original.end() else mid);
            var drag = original;
            drag.dragEdge(rate, left, if (left) original.end() - mid else mid - original.at);
            try std.testing.expectEqual(cursor.first, drag.first);
            try std.testing.expectEqual(cursor.len, drag.len);
            try std.testing.expectEqual(cursor.style, drag.style);
            try std.testing.expectApproxEqRel(effects.sweepAt(&original.style, 0.5), if (left) cursor.style.sweep_from else cursor.style.sweep_to, 0.001);
            drag.dragEdge(rate, left, original.span());
            cursor.setTrim(rate, 0, 0);
            for ([_]Block{ drag, cursor }) |restored| {
                try std.testing.expectEqual(original.len, restored.len);
                try std.testing.expect(@abs(@as(i64, restored.at) - original.at) <= 1);
                try std.testing.expectApproxEqAbs(original.style.bend_from, restored.style.bend_from, 0.001);
                try std.testing.expectApproxEqAbs(original.style.bend_to, restored.style.bend_to, 0.001);
                try std.testing.expectApproxEqRel(original.style.sweep_from, restored.style.sweep_from, 0.001);
                try std.testing.expectApproxEqRel(original.style.sweep_to, restored.style.sweep_to, 0.001);
            }
        }
    }
}

test "extending a bent recording by one frame never trims off the end at the pitch limit" {
    var b = Block{ .source = 0, .track = 0, .at = 0, .len = rate / 2, .style = .{ .bend_to = 24, .sweep = 100, .sweep_to = 16000 } };
    const width = b.span() + 1;
    b.dragEdge(rate, false, width);
    try std.testing.expectEqual(width, b.span());
    try std.testing.expect(b.len > rate / 2 and b.style.bend_to == 24 and b.style.sweep_to == 16000);
}

test "a dragged edge stops at the closest whole source frame inside the timeline" {
    for ([_]bool{ false, true }) |left| {
        var b = Block{ .source = 0, .track = 0, .at = if (left) 3999 else limit - 7999, .first = if (left) 1000 else 0, .len = 1000, .style = .{ .speed = 25 } };
        b.dragEdge(2000, left, 7999);
        try std.testing.expectEqual(7996, b.span());
        try std.testing.expectEqual(@as(u32, if (left) 3 else limit - 7999), b.at);
    }
}

test "splitting carries a sweep across the cut and keeps long fades at the outer ends" {
    var state = State{};
    try state.blocks.append(.{ .source = 0, .track = 0, .at = 0, .len = 1000, .style = .{ .sweep = 100, .sweep_from = 100, .sweep_to = 1600, .fade_in = 300, .fade_out = 500 } });
    try state.split(0, 500);
    const a, const b = .{ state.blocks.get(0).style, state.blocks.get(1).style };
    try std.testing.expectApproxEqAbs(400, a.sweep_to, 0.1);
    try std.testing.expect(a.sweep_from == 100 and b.sweep_from == a.sweep_to and b.sweep_to == 1600);
    try std.testing.expect(a.fade_in == 300 and a.fade_out == (Style{}).fade_out and b.fade_in == (Style{}).fade_in and b.fade_out == 500);
}

test "a baked block sounds the same as the one it came from" {
    const source = [_]f32{0.25} ** 2000;
    const block = Block{ .source = 0, .track = 0, .at = 300, .len = source.len, .style = .{ .pitch = 5, .echo = 30, .delay = 20, .gain = -3 } };
    var state = State{};
    try state.blocks.append(block);
    const live = try render(&state, &.{&source}, 0);
    defer alloc.free(live);
    const baked = try bake(block, &source);
    defer alloc.free(baked);
    try std.testing.expectEqualSlices(f32, live, baked);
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
