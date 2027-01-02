const std = @import("std");
const math = std.math;
const mix = @import("sound_mix.zig");
const Style = @import("sound_style.zig").Style;
const Samples = mix.Samples;
const float = mix.float;
const rate: f32 = mix.rate;
const tau = 2 * math.pi;

pub fn onePole(hz: f32) f32 {
    return 1 - @exp(-tau * hz / rate);
}

fn fall(ms: f32) f32 {
    return @exp(-1 / (ms * mix.frames_per_ms));
}

fn blend(wet: f32, a: f32, b: f32) f32 {
    return a + (b - a) * wet;
}

fn ratioOf(semitones: f64) f64 {
    return @exp2(semitones / 12);
}

// Where each moment of a clip comes from in its recording once speed, stretch and bend have moved it.
pub const Warp = struct {
    span: f64,
    slide: f64,

    pub fn init(s: *const Style) Warp {
        const from: f64 = s.bend_from;
        const slide = (@as(f64, s.bend_to) - from) * (@as(f64, math.ln2) / 12);
        const mean = if (slide == 0) 1 else -math.expm1(-slide) / slide;
        return .{ .span = @as(f64, s.stretch) / s.speed / ratioOf(from) * mean, .slide = slide };
    }
    pub fn source(w: Warp, t: f64) f64 {
        if (w.slide == 0) return t;
        return -math.log1p(t * math.expm1(-w.slide)) / w.slide;
    }
    fn pace(w: Warp, t: f64) f64 {
        if (w.slide == 0) return 1;
        const turn = -math.expm1(-w.slide);
        return turn / (w.slide * (1 - t * turn));
    }
};

pub fn bendAt(s: *const Style, source: f64) f32 {
    return @floatCast(math.lerp(@as(f64, s.bend_from), @as(f64, s.bend_to), source));
}

pub fn sweepAt(s: *const Style, heard: f32) f32 {
    return s.sweep_from * math.pow(f32, s.sweep_to / s.sweep_from, heard);
}

fn shifted(s: *const Style) f64 {
    return ratioOf(@as(f64, s.pitch) + @as(f64, s.cents) / 100);
}

pub fn warpInto(b: mix.Block, source: Samples, out: []f32) !bool {
    const s = b.style;
    const resize = shifted(&s) * s.stretch / 100;
    const moved = resize != 1 or s.pitch != 0 or s.cents != 0 or s.speed != 100 or s.bend_from != 0 or s.bend_to != 0 or s.vibrato > 0;
    if (!moved and s.stutter <= 1) return false;
    const clip = source[b.first..][0..b.len];
    if (moved) {
        const reversed = if (b.reverse) try mix.alloc.dupe(f32, clip) else null;
        defer if (reversed) |data| mix.alloc.free(data);
        if (reversed) |data| std.mem.reverse(f32, data);
        const input = reversed orelse clip;
        const resized = try stretched(input, resize, s.grain);
        defer if (resized) |data| mix.alloc.free(data);
        resample(&s, resized orelse input, out);
    } else {
        @memcpy(out, clip);
        if (b.reverse) std.mem.reverse(f32, out);
    }
    if (s.stutter > 1) stutter(&s, out);
    return true;
}

fn stretched(data: Samples, factor: f64, grain: f32) !?[]f32 {
    const hop = @min(mix.frames(grain * mix.frames_per_ms / 2), data.len / 4);
    if (factor == 1 or hop < 16) return null;
    const out = try mix.alloc.alloc(f32, @intFromFloat(@max(1, @round(@as(f64, @floatFromInt(data.len)) * factor))));
    const last = data.len - hop;
    var tail: usize = 0;
    var at: usize = 0;
    while (at < out.len) : (at += hop) {
        const ideal = @min(last, @as(usize, @intFromFloat(@as(f64, @floatFromInt(at)) / factor)));
        const next = if (at == 0) 0 else bestMatch(data, tail, ideal, hop);
        for (out[at..@min(out.len, at + hop)], 0..) |*v, i| {
            const fade = 0.5 - 0.5 * @cos(math.pi * float(i) / float(hop));
            const old = if (tail + i < data.len) data[tail + i] else 0;
            v.* = blend(fade, old, data[next + i]);
        }
        tail = next + hop;
    }
    return out;
}

fn bestMatch(data: Samples, tail: usize, ideal: usize, hop: usize) usize {
    const coarse = @max(1, hop / 128);
    const reach = hop / 2;
    var best = ideal;
    var score = likeness(data, tail, ideal, hop, coarse);
    for ([_]usize{ coarse, 1 }, [_]usize{ reach, coarse }) |stride, around| {
        const center = best;
        var at = center -| around;
        while (at <= @min(data.len - hop, center + around)) : (at += stride) {
            const value = likeness(data, tail, at, hop, coarse);
            if (value > score) {
                score = value;
                best = at;
            }
        }
    }
    return best;
}

fn likeness(data: Samples, a: usize, b: usize, hop: usize, stride: usize) f32 {
    const length = @min(hop, data.len - @min(a, data.len));
    var both: f32 = 0;
    var power: f32 = 1e-9;
    var i: usize = 0;
    while (i < length) : (i += stride) {
        both += data[a + i] * data[b + i];
        power += data[b + i] * data[b + i];
    }
    return both / @sqrt(power);
}

const Kernel = struct {
    const wings = 8;
    const steps = 256;
    const table = blk: {
        @setEvalBranchQuota(100_000);
        var values: [wings * steps + 2]f32 = @splat(0);
        values[0] = 1;
        for (1..wings * steps) |i| {
            const x = math.pi * @as(f64, @floatFromInt(i)) / steps;
            values[i] = @floatCast(@sin(x) / x * (0.5 + 0.5 * @cos(x / wings)));
        }
        break :blk values;
    };
    fn at(x: f64) f32 {
        const place = @abs(x) * steps;
        if (place >= wings * steps) return 0;
        const i: usize = @intFromFloat(place);
        return blend(@floatCast(place - @floor(place)), table[i], table[i + 1]);
    }
};

fn resample(s: *const Style, data: Samples, out: []f32) void {
    const warp = Warp.init(s);
    const length: f64 = @floatFromInt(data.len);
    const count: f64 = @floatFromInt(out.len);
    const turn = tau * @as(f64, s.vibrato_hz) / mix.rate;
    const sway = (ratioOf(@as(f64, s.vibrato) / 100) - 1) / turn;
    for (out, 0..) |*v, i| {
        const at: f64 = @floatFromInt(i);
        const t = at / count;
        const pace = length / count * warp.pace(t);
        const place = warp.source(t) * length + sway * pace * @sin(turn * at);
        const width = @max(1, pace);
        const reach = Kernel.wings * width;
        const first = @max(0, @ceil(place - reach));
        const end = @min(length, @floor(place + reach) + 1);
        var sum: f32 = 0;
        if (first < end) for (@intFromFloat(first)..@intFromFloat(end)) |j| {
            sum += data[j] * Kernel.at((@as(f64, @floatFromInt(j)) - place) / width);
        };
        v.* = sum / @as(f32, @floatCast(width));
    }
}

fn stutter(s: *const Style, out: []f32) void {
    const slice: usize = @max(1, mix.frames(s.stutter_ms * mix.frames_per_ms));
    const group = slice * @as(usize, @intFromFloat(@round(s.stutter)));
    const edge = @min(slice / 4, 2 * mix.frames_per_ms);
    for (out, 0..) |*v, i| {
        const into = i % slice;
        const turn = i % group;
        if (turn >= slice) v.* = out[i - turn + into];
    }
    if (edge == 0) return;
    var seam = slice;
    while (seam < out.len) : (seam += slice) {
        for (0..edge) |i| {
            const gain = float(i) / float(edge);
            out[seam - 1 - i] *= gain;
            if (seam + i < out.len) out[seam + i] *= gain;
        }
    }
}

const Biquad = struct {
    b: [3]f32,
    a: [2]f32,
    z: [2]f32 = @splat(0),

    fn init(b: [3]f32, a: [3]f32) Biquad {
        return .{ .b = .{ b[0] / a[0], b[1] / a[0], b[2] / a[0] }, .a = .{ a[1] / a[0], a[2] / a[0] } };
    }
    fn shelf(hz: f32, db: f32, high: bool) Biquad {
        const g = mix.amp(db / 2);
        const w = tau * hz / rate;
        const c = if (high) -@cos(w) else @cos(w);
        const flip: f32 = if (high) -1 else 1;
        const slope = @sin(w) * math.sqrt2 * @sqrt(g);
        return init(
            .{ g * ((g + 1) - (g - 1) * c + slope), flip * 2 * g * ((g - 1) - (g + 1) * c), g * ((g + 1) - (g - 1) * c - slope) },
            .{ (g + 1) + (g - 1) * c + slope, flip * -2 * ((g - 1) + (g + 1) * c), (g + 1) + (g - 1) * c - slope },
        );
    }
    fn bell(hz: f32, db: f32) Biquad {
        const g = mix.amp(db / 2);
        const w = tau * hz / rate;
        const width = @sin(w) / 2;
        return init(.{ 1 + width * g, -2 * @cos(w), 1 - width * g }, .{ 1 + width / g, -2 * @cos(w), 1 - width / g });
    }
    fn band(hz: f32, q: f32) Biquad {
        const w = tau * hz / rate;
        const width = @sin(w) / (2 * q);
        return init(.{ width, 0, -width }, .{ 1 + width, -2 * @cos(w), 1 - width });
    }
    fn play(f: *Biquad, x: f32) f32 {
        const y = f.b[0] * x + f.z[0];
        f.z[0] = f.b[1] * x - f.a[0] * y + f.z[1];
        f.z[1] = f.b[2] * x - f.a[1] * y;
        return y;
    }
};

const Equalizer = struct {
    bands: [3]Biquad,

    fn init(s: *const Style) ?Equalizer {
        if (s.bass == 0 and s.mid == 0 and s.treble == 0) return null;
        return .{ .bands = .{ .shelf(200, s.bass, false), .bell(s.mid_hz, s.mid), .shelf(5000, s.treble, true) } };
    }
    fn play(e: *Equalizer, v: f32) f32 {
        var x = v;
        for (&e.bands) |*band| x = band.play(x);
        return x;
    }
};

const Sweep = struct {
    const refresh = 16;
    wet: f32,
    from: f32,
    octaves: f32,
    damp: f32,
    length: f32,
    g: f32 = 0,
    z: [2]f32 = @splat(0),

    fn init(s: *const Style, length: usize) ?Sweep {
        if (s.sweep == 0) return null;
        return .{ .wet = s.sweep * 0.01, .from = s.sweep_from, .octaves = @log2(s.sweep_to / s.sweep_from), .damp = blend(s.resonance * 0.01, 1.4, 0.12), .length = float(length) };
    }
    fn play(f: *Sweep, x: f32, i: usize) f32 {
        if (i % refresh == 0) f.g = @tan(math.pi * f.from * @exp2(f.octaves * float(i) / f.length) / rate);
        const high = (x - (f.damp + f.g) * f.z[0] - f.z[1]) / (1 + f.g * (f.g + f.damp));
        const band = f.g * high + f.z[0];
        const low = f.g * band + f.z[1];
        f.z = .{ f.g * high + band, f.g * band + low };
        return blend(f.wet, x, low);
    }
};

const Vowel = struct {
    const shapes = [_][3]f32{ .{ 730, 1090, 2440 }, .{ 530, 1840, 2480 }, .{ 270, 2290, 3010 }, .{ 570, 840, 2410 }, .{ 300, 870, 2240 } };
    const strengths = [3]f32{ 3, 2, 1.2 };
    wet: f32,
    bands: [3]Biquad,

    fn init(s: *const Style) ?Vowel {
        if (s.vowel == 0) return null;
        const place = s.mouth * 0.01 * (shapes.len - 1);
        const i: usize = @min(shapes.len - 2, @as(usize, @intFromFloat(place)));
        var bands: [3]Biquad = undefined;
        for (&bands, shapes[i], shapes[i + 1]) |*band, a, b| band.* = .band(blend(place - float(i), a, b), 7);
        return .{ .wet = s.vowel * 0.01, .bands = bands };
    }
    fn play(f: *Vowel, x: f32) f32 {
        var sum: f32 = 0;
        for (&f.bands, strengths) |*band, strength| sum += band.play(x) * strength;
        return blend(f.wet, x, sum);
    }
};

const Follower = struct {
    up: f32 = 0,
    down: f32,
    level: f32 = 0,

    fn play(f: *Follower, x: f32) f32 {
        const level = @abs(x);
        f.level = level + (f.level - level) * if (level > f.level) f.up else f.down;
        return f.level;
    }
};

const Punch = struct {
    const floor = 0.0001;
    const strength = 0.008;
    const most = 4;
    attack: f32,
    sustain: f32,
    quick: Follower,
    slow: Follower,
    short: Follower,
    long: Follower,

    fn init(s: *const Style) ?Punch {
        if (s.punch == 0 and s.sustain == 0) return null;
        return .{
            .attack = s.punch * strength,
            .sustain = s.sustain * strength,
            .quick = .{ .up = fall(1), .down = fall(60) },
            .slow = .{ .up = fall(25), .down = fall(60) },
            .short = .{ .down = fall(40) },
            .long = .{ .down = fall(400) },
        };
    }
    fn shape(high: f32, low: f32, amount: f32) f32 {
        return math.clamp(math.pow(f32, (high + floor) / (low + floor), amount), 1.0 / @as(f32, most), most);
    }
    fn play(p: *Punch, x: f32) f32 {
        const quick = p.quick.play(x);
        const slow = p.slow.play(x);
        const short = p.short.play(x);
        const long = p.long.play(x);
        return x * shape(@max(quick, slow), slow, p.attack) * shape(long, short, p.sustain);
    }
};

pub const Crush = struct {
    steps: f32,
    advance: f32,
    phase: f32 = 1,
    held: f32 = 0,

    pub fn init(s: *const Style, peak: f32) ?Crush {
        if (peak == 0 or (s.bits >= Style.bits_off and s.crush_rate >= Style.crush_rate_off)) return null;
        return .{ .steps = @exp2(s.bits - 1) / peak, .advance = s.crush_rate / Style.crush_rate_off };
    }
    pub fn play(c: *Crush, x: f32) f32 {
        if (c.phase >= 1) {
            c.phase -= 1;
            c.held = @round(x * c.steps) / c.steps;
        }
        c.phase += c.advance;
        return c.held;
    }
};

pub const Grit = struct {
    fold: f32,
    peak: f32,
    ring: f32,
    turn: f32,
    noise: f32,
    tone: f32,
    crackle: f32,
    chance: f32,
    crush: ?Crush,
    follower: Follower = .{ .down = fall(30) },
    hiss: f32 = 0,
    pop: f32 = 0,
    random: std.Random.DefaultPrng = .init(1),

    pub fn init(s: *const Style, source: Samples) ?Grit {
        if (s.fold == 0 and s.ring == 0 and s.noise == 0 and s.crackle == 0 and s.bits >= Style.bits_off and s.crush_rate >= Style.crush_rate_off) return null;
        const peak = peakOf(source);
        const tone = onePole(s.noise_hz);
        return .{
            .fold = s.fold * 0.01,
            .peak = peak,
            .ring = s.ring * 0.01,
            .turn = tau * s.ring_hz / rate,
            .noise = s.noise * 0.01 / @sqrt(tone / (2 - tone)),
            .tone = tone,
            .crackle = s.crackle * 0.01 * peak,
            .chance = s.crackle_rate / rate,
            .crush = .init(s, peak),
        };
    }
    fn noiseSample(g: *Grit) f32 {
        return g.random.random().float(f32) * 2 - 1;
    }
    pub fn play(g: *Grit, v: f32, i: usize) f32 {
        var x = v;
        if (g.fold > 0 and g.peak > 0) x = blend(g.fold, x, g.peak * @sin(x / g.peak * (math.pi / 2.0) * (1 + 5 * g.fold)));
        if (g.crush) |*c| x = c.play(x);
        if (g.ring > 0) x = blend(g.ring, x, x * @sin(float(i % mix.rate) * g.turn) * math.sqrt2);
        if (g.noise > 0) {
            g.hiss += g.tone * (g.noiseSample() - g.hiss);
            x += g.follower.play(x) * g.hiss * g.noise;
        }
        if (g.crackle > 0) {
            if (g.random.random().float(f32) < g.chance) g.pop = g.noiseSample();
            x += g.pop * g.crackle;
            g.pop *= -0.86;
        }
        return x;
    }
};

const Line = struct {
    const size = 2048;
    data: [size]f32 = @splat(0),
    at: usize = 0,

    fn push(l: *Line, x: f32) void {
        l.at = (l.at + 1) % size;
        l.data[l.at] = x;
    }
    fn read(l: *const Line, delay: f32) f32 {
        const whole: usize = @intFromFloat(delay);
        const a = l.data[(l.at + size - whole) % size];
        const b = l.data[(l.at + size - whole - 1) % size];
        return blend(delay - float(whole), a, b);
    }
};

fn wave(i: usize, hz: f32, phase: f32) f32 {
    const turns = @as(f64, @floatFromInt(i)) * hz / mix.rate + phase;
    return @floatCast(0.5 - 0.5 * @cos(tau * (turns - @floor(turns))));
}

const Chorus = struct {
    const nearest = 10 * mix.frames_per_ms;
    wet: f32,
    hz: f32,
    width: f32,
    line: Line = .{},

    fn init(s: *const Style) ?Chorus {
        if (s.chorus == 0) return null;
        return .{ .wet = s.chorus * 0.01, .hz = s.chorus_hz, .width = s.chorus_ms * mix.frames_per_ms };
    }
    fn play(c: *Chorus, x: f32, i: usize) f32 {
        c.line.push(x);
        var copies: f32 = 0;
        for ([_]f32{ 0, 0.37 }) |phase| copies += c.line.read(nearest + c.width * wave(i, c.hz, phase));
        return (x + copies * 0.7 * c.wet) / (1 + 0.5 * c.wet);
    }
};

const Flanger = struct {
    const nearest = 0.3 * @as(f32, mix.frames_per_ms);
    const width = 5 * mix.frames_per_ms;
    wet: f32,
    hz: f32,
    feedback: f32,
    line: Line = .{},

    fn init(s: *const Style) ?Flanger {
        if (s.flanger == 0) return null;
        return .{ .wet = s.flanger * 0.01, .hz = s.flanger_hz, .feedback = s.flanger_ring * 0.01 };
    }
    fn play(f: *Flanger, x: f32, i: usize) f32 {
        const late = f.line.read(nearest + width * wave(i, f.hz, 0));
        f.line.push(x * (1 - 0.5 * f.feedback) + late * f.feedback);
        return (x + late * f.wet) / (1 + 0.4 * f.wet);
    }
};

const Phaser = struct {
    wet: f32,
    hz: f32,
    stages: [6]f32 = @splat(0),
    last: f32 = 0,

    fn init(s: *const Style) ?Phaser {
        if (s.phaser == 0) return null;
        return .{ .wet = s.phaser * 0.01, .hz = s.phaser_hz };
    }
    fn play(f: *Phaser, v: f32, i: usize) f32 {
        const g = math.pi * 250 * @exp2(4 * wave(i, f.hz, 0)) / rate;
        const turn = (g - 1) / (g + 1);
        var x = v + f.last * 0.4;
        for (&f.stages) |*stage| {
            const y = turn * x + stage.*;
            stage.* = x - turn * y;
            x = y;
        }
        f.last = x;
        return (v + x * f.wet) / (1 + 0.4 * f.wet);
    }
};

// Everything between the compressor and the tape.
pub const Shape = struct {
    punch: ?Punch,
    equalizer: ?Equalizer,
    sweep: ?Sweep,
    vowel: ?Vowel,

    pub fn init(s: *const Style, length: usize) ?Shape {
        const shape = Shape{ .punch = .init(s), .equalizer = .init(s), .sweep = .init(s, length), .vowel = .init(s) };
        return if (shape.punch == null and shape.equalizer == null and shape.sweep == null and shape.vowel == null) null else shape;
    }
    pub fn play(f: *Shape, v: f32, i: usize) f32 {
        var x = v;
        if (f.punch) |*stage| x = stage.play(x);
        if (f.equalizer) |*stage| x = stage.play(x);
        if (f.sweep) |*stage| x = stage.play(x, i);
        if (f.vowel) |*stage| x = stage.play(x);
        return x;
    }
};

pub const Movement = struct {
    chorus: ?Chorus,
    flanger: ?Flanger,
    phaser: ?Phaser,

    pub fn init(s: *const Style) ?Movement {
        if (s.chorus == 0 and s.flanger == 0 and s.phaser == 0) return null;
        return .{ .chorus = .init(s), .flanger = .init(s), .phaser = .init(s) };
    }
    pub fn play(m: *Movement, v: f32, i: usize) f32 {
        var x = v;
        if (m.chorus) |*stage| x = stage.play(x, i);
        if (m.flanger) |*stage| x = stage.play(x, i);
        if (m.phaser) |*stage| x = stage.play(x, i);
        return x;
    }
};

pub fn peakOf(data: Samples) f32 {
    var peak: f32 = 0;
    for (data) |v| peak = @max(peak, @abs(v));
    return peak;
}

pub fn metalPeriod(s: *const Style) u32 {
    return mix.frames(rate / s.metal_hz);
}
pub fn metalFeedback(s: *const Style) f32 {
    return s.metal * 0.0096;
}
pub fn ringMetal(s: *const Style, data: []f32) void {
    const feedback = metalFeedback(s);
    if (feedback == 0) return;
    const period = metalPeriod(s);
    const level = @sqrt(1 - feedback * feedback);
    for (data, 0..) |*v, i| v.* = v.* * level + if (i >= period) data[i - period] * feedback else 0;
}

pub fn echo(data: []f32, delay: u32, feedback: f32, dark: f32) void {
    if (feedback == 0) return;
    const pole = onePole(Style.low_pass_off * math.pow(f32, 500.0 / @as(f32, Style.low_pass_off), dark * 0.01));
    var soft: f32 = 0;
    for (@min(delay, data.len)..data.len) |i| {
        const repeat = data[i - delay] * feedback;
        soft += pole * (repeat - soft);
        data[i] += if (dark == 0) repeat else soft;
    }
}

const reverb_combs = [_]usize{ 1215, 1293, 1390, 1476, 1548, 1623, 1695, 1760 };
const reverb_spreads = [_]u32{ 605, 480, 371, 245 };
const reverb_spread = 0.5;
pub const reverb_step = std.mem.max(usize, &reverb_combs);

pub fn reverbTail(s: *const Style) u32 {
    if (s.reverb == 0) return 0;
    return mix.frames((s.reverb_time * 1000 + s.reverb_wait) * mix.frames_per_ms) + mix.ringing(std.mem.max(u32, &reverb_spreads), reverb_spread);
}
pub fn reverb(s: *const Style, data: []f32) !void {
    if (s.reverb == 0) return;
    const wait = mix.frames(s.reverb_wait * mix.frames_per_ms);
    const wet = s.reverb * 0.01;
    const pole = onePole(16000 * math.pow(f32, 900.0 / 16000.0, s.reverb_dark * 0.01));
    const sum = try mix.alloc.alloc(f32, data.len);
    defer mix.alloc.free(sum);
    @memset(sum, 0);
    inline for (reverb_combs) |length| {
        const feedback = math.pow(f32, 0.001, float(length) / (s.reverb_time * rate));
        const level = @sqrt(1 - feedback * feedback) / @sqrt(@as(f32, reverb_combs.len));
        var line: [length]f32 = @splat(0);
        var soft: f32 = 0;
        for (sum, 0..) |*v, i| {
            const spot = &line[i % length];
            const out = spot.*;
            soft += pole * (out - soft);
            spot.* = (if (i >= wait) data[i - wait] * level else 0) + soft * feedback;
            v.* += out;
        }
    }
    inline for (reverb_spreads) |length| {
        var line: [length]f32 = @splat(0);
        for (sum, 0..) |*v, i| {
            const spot = &line[i % length];
            const x = v.* + spot.* * reverb_spread;
            v.* = spot.* - x * reverb_spread;
            spot.* = x;
        }
    }
    for (data, sum) |*v, late| v.* = v.* * (1 - 0.5 * wet) + late * 1.6 * wet;
}

pub fn hold(s: *const Style, data: []f32) void {
    if (s.limiter == 0) return;
    const push = mix.amp(s.limiter);
    const ceiling = mix.amp(-mix.peak_room_db);
    var follower = Follower{ .down = fall(50) };
    for (data) |*v| {
        const x = v.* * push;
        v.* = x * @min(1, ceiling / @max(ceiling, follower.play(x)));
    }
}

pub const Tone = struct {
    pub fn make(comptime length: usize, hz: f32) [length]f32 {
        var data: [length]f32 = undefined;
        for (&data, 0..) |*v, i| v.* = 0.4 * @sin(float(i) * tau * hz / rate);
        return data;
    }
    pub fn strength(data: Samples, hz: f32) f32 {
        var re: f64 = 0;
        var im: f64 = 0;
        for (data, 0..) |v, i| {
            const turn = @as(f64, @floatFromInt(i)) * tau * hz / mix.rate;
            re += v * @cos(turn);
            im += v * @sin(turn);
        }
        return @floatCast(2 * math.hypot(re, im) / @as(f64, @floatFromInt(data.len)));
    }
    fn loudest(data: Samples, choices: []const f32) f32 {
        var best = choices[0];
        for (choices) |hz| {
            if (strength(data, hz) > strength(data, best)) best = hz;
        }
        return best;
    }
};

fn play(style: Style, source: Samples) ![]f32 {
    var state = mix.State{};
    try state.blocks.append(.{ .source = 0, .track = 0, .at = 0, .len = @intCast(source.len), .style = style });
    return mix.render(&state, &.{source}, null);
}

test "pitch keeps the length, stretch keeps the pitch and speed moves both" {
    const source = Tone.make(mix.rate / 2, 440);
    const choices = [_]f32{ 110, 220, 293.66, 440, 660, 880, 1760 };
    for ([_]struct { Style, f32, f32 }{
        .{ .{ .pitch = 12 }, 1, 880 },
        .{ .{ .pitch = -12 }, 1, 220 },
        .{ .{ .pitch = -24 }, 1, 110 },
        .{ .{ .pitch = -7 }, 1, 293.66 },
        .{ .{ .stretch = 200 }, 2, 440 },
        .{ .{ .stretch = 50 }, 0.5, 440 },
        .{ .{ .speed = 200 }, 0.5, 880 },
        .{ .{ .speed = 50 }, 2, 220 },
        .{ .{ .pitch = 12, .stretch = 50 }, 0.5, 880 },
        .{ .{ .bend_from = 12, .bend_to = 12 }, 0.5, 880 },
    }) |case| {
        const style, const length, const hz = case;
        const out = try play(style, &source);
        defer mix.alloc.free(out);
        try std.testing.expectApproxEqAbs(length * float(source.len), float(out.len), 1);
        const middle = out[out.len / 4 ..][0 .. out.len / 2];
        try std.testing.expectEqual(hz, Tone.loudest(middle, &choices));
        try std.testing.expect(Tone.strength(middle, hz) > 0.3);
    }
}

test "speeding a high tone past what the sample rate can hold silences it instead of folding it down" {
    const source = Tone.make(mix.rate / 2, 15000);
    const out = try play(.{ .speed = 400 }, &source);
    defer mix.alloc.free(out);
    try std.testing.expect(mix.measure(out).rms < 0.01);
}

test "a bend slides from its first pitch to its last and its source map stays in step" {
    const source = Tone.make(mix.rate, 440);
    const style = Style{ .bend_from = 0, .bend_to = 12 };
    const out = try play(style, &source);
    defer mix.alloc.free(out);
    const edge = out.len / 16;
    try std.testing.expectEqual(440, Tone.loudest(out[0..edge], &.{ 330, 440, 660, 880 }));
    try std.testing.expectEqual(880, Tone.loudest(out[out.len - edge ..], &.{ 440, 660, 880, 1100 }));
    const warp = Warp.init(&style);
    var last: f64 = -1;
    for (0..11) |i| {
        const at = warp.source(@as(f64, @floatFromInt(i)) / 10);
        try std.testing.expect(at > last);
        last = at;
    }
    try std.testing.expectApproxEqAbs(@as(f64, 0), warp.source(0), 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 1), last, 1e-9);
}

test "stutter plays one slice again and keeps the length" {
    var source: [mix.rate / 4]f32 = undefined;
    for (&source, 0..) |*v, i| v.* = float(i) / float(source.len);
    const out = try play(.{ .stutter = 3, .stutter_ms = 20, .fade_in = 0, .fade_out = 0 }, &source);
    defer mix.alloc.free(out);
    const slice = 20 * mix.frames_per_ms;
    try std.testing.expectEqual(source.len, out.len);
    for ([_]usize{ slice / 2, slice * 3 / 2, slice * 5 / 2 }) |i| try std.testing.expectEqual(source[slice / 2], out[i]);
    try std.testing.expectEqual(source[slice * 7 / 2], out[slice * 7 / 2]);
}

test "the equalizer and sweep move the tones they name" {
    const low = Tone.make(mix.rate / 2, 80);
    const high = Tone.make(mix.rate / 2, 10000);
    for ([_]struct { []const f32, Style, f32 }{
        .{ &low, .{ .bass = 6 }, 6 },
        .{ &high, .{ .bass = 6 }, 0 },
        .{ &high, .{ .treble = -12 }, -12 },
        .{ &low, .{ .treble = -12 }, 0 },
    }) |case| {
        const source, const style, const change = case;
        const out = try play(style, source);
        defer mix.alloc.free(out);
        try std.testing.expectApproxEqAbs(change, mix.db(mix.measure(out).rms) - mix.db(mix.measure(source).rms), 1);
    }
    const swept = try play(.{ .sweep = 100, .sweep_from = 100, .sweep_to = 16000, .resonance = 0 }, &high);
    defer mix.alloc.free(swept);
    try std.testing.expect(Tone.strength(swept[0 .. swept.len / 4], 10000) < 0.01);
    try std.testing.expect(Tone.strength(swept[swept.len - 4800 ..], 10000) > 0.1);
}

test "punch lifts the hit over what follows and the limiter holds its ceiling" {
    var source: [mix.rate / 2]f32 = undefined;
    for (&source, 0..) |*v, i| v.* = 0.3 * @sin(float(i) * 0.06) * (0.2 + 0.8 * @exp(-float(i) / 3000));
    var last: f32 = 0;
    for ([_]f32{ -80, 0, 80 }) |amount| {
        const out = try play(.{ .punch = amount, .sustain = -amount }, &source);
        defer mix.alloc.free(out);
        const contrast = peakOf(out[0..2400]) / mix.measure(out[out.len / 2 ..]).rms;
        try std.testing.expect(contrast > last * 1.2);
        last = contrast;
    }
    const loud = try play(.{ .limiter = 24 }, &source);
    defer mix.alloc.free(loud);
    try std.testing.expect(peakOf(loud) <= mix.amp(-mix.peak_room_db) + 1e-5);
    try std.testing.expect(mix.measure(loud).rms > 4 * mix.measure(&source).rms);
}

test "every effect is heard, stays finite at both ends of its controls and leaves silence silent" {
    const styles = @import("sound_style.zig");
    var source = Tone.make(mix.rate / 8, 300);
    for (&source, 0..) |*v, i| v.* *= @exp(-float(i) / 3000);
    const silence = [_]f32{0} ** 4800;
    const dry = try play(.{}, &source);
    defer mix.alloc.free(dry);
    for (std.enums.values(styles.Effect)) |effect| {
        const start = effect.start();
        if (!effect.stays()) {
            const out = try play(start, &source);
            defer mix.alloc.free(out);
            try std.testing.expect(out.len != dry.len or !std.mem.eql(f32, out, dry));
            const quiet = try play(start, &silence);
            defer mix.alloc.free(quiet);
            try std.testing.expect(mix.silentPcm(quiet));
        }
        for (effect.fields()) |field| for ([_]f32{ 0, 1 }) |place| {
            var style = start;
            style.set(field, styles.knobOf(field).at(place));
            const out = try play(style, &source);
            defer mix.alloc.free(out);
            for (out) |v| try std.testing.expect(@abs(v) < 64);
        };
    }
}
