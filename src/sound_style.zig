const std = @import("std");
const mix = @import("sound_mix.zig");

pub const Style = struct {
    pub const low_pass_off = 20000;
    pub const gate_off = -80;
    pub const bits_off = @bitSizeOf(mix.Pcm);
    pub const crush_rate_off = mix.frames_per_ms;

    gain: f32 = 0,
    fade_in: f32 = 3,
    fade_out: f32 = 7,
    high_pass: f32 = 0,
    low_pass: f32 = low_pass_off,
    gate: f32 = gate_off,
    compress: f32 = 0,
    drive: f32 = 0,
    tape: f32 = 0,
    echo: f32 = 0,
    delay: f32 = 160,
    room: f32 = 0,
    tremolo: f32 = 0,
    pulse: f32 = 6,
    speed: f32 = 100,
    pitch: f32 = 0,
    cents: f32 = 0,
    stretch: f32 = 100,
    grain: f32 = 40,
    bend_from: f32 = 0,
    bend_to: f32 = 0,
    stutter: f32 = 1,
    stutter_ms: f32 = 80,
    punch: f32 = 0,
    sustain: f32 = 0,
    bass: f32 = 0,
    mid: f32 = 0,
    mid_hz: f32 = 1000,
    treble: f32 = 0,
    sweep: f32 = 0,
    sweep_from: f32 = 400,
    sweep_to: f32 = 6000,
    resonance: f32 = 40,
    vowel: f32 = 0,
    mouth: f32 = 0,
    fold: f32 = 0,
    bits: f32 = bits_off,
    crush_rate: f32 = crush_rate_off,
    ring: f32 = 0,
    ring_hz: f32 = 220,
    noise: f32 = 0,
    noise_hz: f32 = 6000,
    crackle: f32 = 0,
    crackle_rate: f32 = 20,
    vibrato: f32 = 0,
    vibrato_hz: f32 = 6,
    chorus: f32 = 0,
    chorus_hz: f32 = 0.8,
    chorus_ms: f32 = 6,
    flanger: f32 = 0,
    flanger_hz: f32 = 0.5,
    flanger_ring: f32 = 50,
    phaser: f32 = 0,
    phaser_hz: f32 = 0.6,
    metal: f32 = 0,
    metal_hz: f32 = 220,
    echo_dark: f32 = 0,
    reverb: f32 = 0,
    reverb_time: f32 = 1.6,
    reverb_dark: f32 = 40,
    reverb_wait: f32 = 0,
    limiter: f32 = 0,
    bypass: bool = false,

    pub const Field = std.meta.FieldEnum(Style);
    pub const gain_knob = knobOf(.gain);

    pub fn get(s: *const Style, field: Field) f32 {
        switch (field) {
            .bypass => unreachable,
            inline else => |tag| return @field(s, @tagName(tag)),
        }
    }
    pub fn set(s: *Style, field: Field, value: f32) void {
        switch (field) {
            .bypass => unreachable,
            inline else => |tag| @field(s, @tagName(tag)) = value,
        }
    }
    pub fn take(s: *Style, effect: Effect, from: *const Style) void {
        for (effect.fields()) |field| s.set(field, from.get(field));
    }
    pub fn uses(s: *const Style, effect: Effect) bool {
        for (effect.fields()) |field| if (s.get(field) != dry.get(field)) return true;
        return false;
    }
    pub fn heard(s: Style) Style {
        return if (s.bypass) plain else s;
    }
    pub fn valid(s: *const Style) bool {
        for (knobs) |knob| {
            const value = s.get(knob.key);
            if (!(value >= knob.low and value <= knob.high)) return false;
        }
        return true;
    }
    pub fn jsonStringify(s: *const Style, w: anytype) !void {
        try w.beginObject();
        inline for (std.meta.fields(Style)) |field| {
            if (@field(s, field.name) != @field(dry, field.name)) {
                try w.objectField(field.name);
                try w.write(@field(s, field.name));
            }
        }
        try w.endObject();
    }
};
pub const dry = Style{};
pub const plain = Style{ .fade_in = 0, .fade_out = 0 };

pub const Knob = struct {
    key: Style.Field,
    label: []const u8,
    low: f32,
    high: f32,
    step: f32,
    unit: []const u8,
    taper: f32 = 1,

    fn knob(key: Style.Field, label: []const u8, low: f32, high: f32, step: f32, unit: []const u8) Knob {
        return .{ .key = key, .label = label, .low = low, .high = high, .step = step, .unit = unit };
    }
    fn tapered(key: Style.Field, label: []const u8, low: f32, high: f32, step: f32, unit: []const u8) Knob {
        var result = knob(key, label, low, high, step, unit);
        result.taper = 3;
        return result;
    }
    pub fn place(self: Knob, value: f32) f32 {
        return std.math.pow(f32, std.math.clamp((value - self.low) / (self.high - self.low), 0, 1), 1 / self.taper);
    }
    pub fn at(self: Knob, turn: f32) f32 {
        const value = self.low + (self.high - self.low) * std.math.pow(f32, std.math.clamp(turn, 0, 1), self.taper);
        return std.math.clamp(@round(value / self.step) * self.step, self.low, self.high);
    }
};
const k = Knob.knob;
const t = Knob.tapered;
pub const knobs = [_]Knob{
    k(.gain, "Volume", -36, 36, 0.5, "dB"),
    t(.fade_in, "Fade in", 0, 1000, 1, "ms"),
    t(.fade_out, "Fade out", 0, 2000, 1, "ms"),
    k(.speed, "Speed", 25, 400, 1, "%"),
    k(.pitch, "Pitch", -24, 24, 1, "st"),
    k(.cents, "Fine tune", -100, 100, 1, "ct"),
    k(.stretch, "Stretch", 25, 400, 1, "%"),
    k(.grain, "Grain", 10, 150, 1, "ms"),
    k(.bend_from, "Start", -24, 24, 0.5, "st"),
    k(.bend_to, "End", -24, 24, 0.5, "st"),
    k(.stutter, "Stutter", 1, 8, 1, "x"),
    t(.stutter_ms, "Slice", 10, 500, 1, "ms"),
    t(.high_pass, "Low cut", 0, 2000, 10, "Hz"),
    t(.low_pass, "High cut", 200, Style.low_pass_off, 50, "Hz"),
    k(.bass, "Bass", -18, 18, 0.5, "dB"),
    k(.mid, "Middle", -18, 18, 0.5, "dB"),
    t(.mid_hz, "Middle at", 200, 6000, 10, "Hz"),
    k(.treble, "Treble", -18, 18, 0.5, "dB"),
    k(.sweep, "Sweep", 0, 100, 1, "%"),
    t(.sweep_from, "Start", 60, 16000, 10, "Hz"),
    t(.sweep_to, "End", 60, 16000, 10, "Hz"),
    k(.resonance, "Resonance", 0, 100, 1, "%"),
    k(.vowel, "Vowel", 0, 100, 1, "%"),
    k(.mouth, "Mouth", 0, 100, 1, "%"),
    k(.gate, "Noise gate", Style.gate_off, -15, 1, "dB"),
    k(.compress, "Compressor", 0, 100, 1, "%"),
    k(.punch, "Attack", -100, 100, 1, "%"),
    k(.sustain, "Sustain", -100, 100, 1, "%"),
    k(.limiter, "Limiter", 0, 24, 0.5, "dB"),
    k(.tape, "Tape", 0, 100, 1, "%"),
    k(.drive, "Drive", 0, 100, 1, "%"),
    k(.fold, "Fold", 0, 100, 1, "%"),
    k(.bits, "Depth", 2, Style.bits_off, 1, "bits"),
    t(.crush_rate, "Rate", 1, Style.crush_rate_off, 0.5, "kHz"),
    k(.ring, "Ring", 0, 100, 1, "%"),
    t(.ring_hz, "Tone", 10, 4000, 1, "Hz"),
    k(.noise, "Noise", 0, 100, 1, "%"),
    t(.noise_hz, "Brightness", 200, 16000, 50, "Hz"),
    k(.crackle, "Crackle", 0, 100, 1, "%"),
    k(.crackle_rate, "Pops", 1, 200, 1, "/s"),
    k(.tremolo, "Tremolo", 0, 100, 1, "%"),
    k(.pulse, "Rate", 1, 25, 0.5, "Hz"),
    k(.vibrato, "Vibrato", 0, 400, 1, "ct"),
    k(.vibrato_hz, "Rate", 0.5, 20, 0.5, "Hz"),
    k(.chorus, "Chorus", 0, 100, 1, "%"),
    k(.chorus_hz, "Rate", 0.1, 8, 0.1, "Hz"),
    k(.chorus_ms, "Width", 1, 20, 0.5, "ms"),
    k(.flanger, "Flanger", 0, 100, 1, "%"),
    k(.flanger_hz, "Rate", 0.1, 8, 0.1, "Hz"),
    k(.flanger_ring, "Resonance", 0, 90, 1, "%"),
    k(.phaser, "Phaser", 0, 100, 1, "%"),
    k(.phaser_hz, "Rate", 0.1, 8, 0.1, "Hz"),
    k(.metal, "Metal", 0, 100, 1, "%"),
    t(.metal_hz, "Tone", 40, 2000, 5, "Hz"),
    k(.echo, "Echo", 0, 85, 1, "%"),
    k(.delay, "Delay", 20, 800, 1, "ms"),
    k(.echo_dark, "Darken", 0, 100, 1, "%"),
    k(.room, "Room", 0, 100, 1, "%"),
    k(.reverb, "Reverb", 0, 100, 1, "%"),
    k(.reverb_time, "Length", 0.2, 8, 0.1, "s"),
    k(.reverb_dark, "Darken", 0, 100, 1, "%"),
    k(.reverb_wait, "Wait", 0, 250, 1, "ms"),
};

pub fn knobOf(field: Style.Field) Knob {
    const index = comptime blk: {
        @setEvalBranchQuota(20_000);
        var result = std.EnumArray(Style.Field, usize).initFill(knobs.len);
        for (knobs, 0..) |knob, i| {
            if (result.get(knob.key) != knobs.len) @compileError("Duplicate sound control " ++ @tagName(knob.key));
            result.set(knob.key, i);
        }
        for (std.enums.values(Style.Field)) |key| {
            if (key != .bypass and result.get(key) == knobs.len) @compileError("Sound control without a knob " ++ @tagName(key));
        }
        break :blk result;
    };
    return knobs[index.get(field)];
}

pub const Group = enum { time, tone, level, grit, movement, space };

// Listed in the order they process the sound, except that volume and fades come just before the space effects.
pub const Effect = enum {
    volume,
    fades,
    speed,
    pitch,
    stretch,
    bend,
    vibrato,
    stutter,
    low_cut,
    high_cut,
    noise_gate,
    compressor,
    punch,
    equalizer,
    sweep,
    vowel,
    tape,
    drive,
    fold,
    crush,
    ring,
    noise,
    crackle,
    tremolo,
    chorus,
    flanger,
    phaser,
    metal,
    echo,
    room,
    reverb,
    limiter,

    pub fn fields(e: Effect) []const Style.Field {
        return switch (e) {
            .volume => &.{.gain},
            .fades => &.{ .fade_in, .fade_out },
            .speed => &.{.speed},
            .pitch => &.{ .pitch, .cents },
            .stretch => &.{ .stretch, .grain },
            .bend => &.{ .bend_from, .bend_to },
            .vibrato => &.{ .vibrato, .vibrato_hz },
            .stutter => &.{ .stutter, .stutter_ms },
            .low_cut => &.{.high_pass},
            .high_cut => &.{.low_pass},
            .noise_gate => &.{.gate},
            .compressor => &.{.compress},
            .punch => &.{ .punch, .sustain },
            .equalizer => &.{ .bass, .mid, .mid_hz, .treble },
            .sweep => &.{ .sweep, .sweep_from, .sweep_to, .resonance },
            .vowel => &.{ .vowel, .mouth },
            .tape => &.{.tape},
            .drive => &.{.drive},
            .fold => &.{.fold},
            .crush => &.{ .bits, .crush_rate },
            .ring => &.{ .ring, .ring_hz },
            .noise => &.{ .noise, .noise_hz },
            .crackle => &.{ .crackle, .crackle_rate },
            .tremolo => &.{ .tremolo, .pulse },
            .chorus => &.{ .chorus, .chorus_hz, .chorus_ms },
            .flanger => &.{ .flanger, .flanger_hz, .flanger_ring },
            .phaser => &.{ .phaser, .phaser_hz },
            .metal => &.{ .metal, .metal_hz },
            .echo => &.{ .echo, .delay, .echo_dark },
            .room => &.{.room},
            .reverb => &.{ .reverb, .reverb_time, .reverb_dark, .reverb_wait },
            .limiter => &.{.limiter},
        };
    }
    pub fn group(e: Effect) ?Group {
        return switch (e) {
            .volume, .fades => null,
            .speed, .pitch, .stretch, .bend, .stutter => .time,
            .low_cut, .high_cut, .equalizer, .sweep, .vowel => .tone,
            .noise_gate, .compressor, .punch, .limiter => .level,
            .tape, .drive, .fold, .crush, .ring, .noise, .crackle => .grit,
            .vibrato, .tremolo, .chorus, .flanger, .phaser => .movement,
            .metal, .echo, .room, .reverb => .space,
        };
    }
    pub fn start(e: Effect) Style {
        return switch (e) {
            .volume, .fades => .{},
            .speed => .{ .speed = 80 },
            .pitch => .{ .pitch = -5 },
            .stretch => .{ .stretch = 150 },
            .bend => .{ .bend_to = -7 },
            .vibrato => .{ .vibrato = 60 },
            .stutter => .{ .stutter = 3 },
            .low_cut => .{ .high_pass = 200 },
            .high_cut => .{ .low_pass = 4000 },
            .noise_gate => .{ .gate = -45 },
            .compressor => .{ .compress = 40 },
            .punch => .{ .punch = 50 },
            .equalizer => .{ .bass = 4, .treble = 3 },
            .sweep => .{ .sweep = 100 },
            .vowel => .{ .vowel = 70 },
            .tape => .{ .tape = 35 },
            .drive => .{ .drive = 25 },
            .fold => .{ .fold = 30 },
            .crush => .{ .bits = 6, .crush_rate = 12 },
            .ring => .{ .ring = 50 },
            .noise => .{ .noise = 30 },
            .crackle => .{ .crackle = 40 },
            .tremolo => .{ .tremolo = 50 },
            .chorus => .{ .chorus = 50 },
            .flanger => .{ .flanger = 60 },
            .phaser => .{ .phaser = 70 },
            .metal => .{ .metal = 70 },
            .echo => .{ .echo = 35 },
            .room => .{ .room = 50 },
            .reverb => .{ .reverb = 35 },
            .limiter => .{ .limiter = 6 },
        };
    }
    pub fn purpose(e: Effect) []const u8 {
        return switch (e) {
            .volume => "Make this block louder or quieter.",
            .fades => "Ease the block in and out of silence.",
            .speed => "Play faster or slower. Pitch and length change together, like a tape.",
            .pitch => "Shift the pitch and keep the length.",
            .stretch => "Change the length and keep the pitch.",
            .bend => "Slide the pitch up or down as the block plays.",
            .vibrato => "Waver the pitch.",
            .stutter => "Repeat small slices of the sound.",
            .low_cut => "Cut low rumble.",
            .high_cut => "Cut highs to soften hiss or muffle the sound.",
            .noise_gate => "Silence the quiet parts between louder ones.",
            .compressor => "Bring loud peaks and quiet details closer together.",
            .punch => "Sharpen or soften the hit, and lengthen or shorten what follows it.",
            .equalizer => "Raise or lower bass, middle and treble.",
            .sweep => "Slide a filter from one tone to another as the block plays.",
            .vowel => "Shape the sound like an open mouth.",
            .tape => "Play the block through worn tape.",
            .drive => "Push the sound into distortion.",
            .fold => "Fold loud waves back on themselves for harsh, buzzing overtones.",
            .crush => "Lower the sound quality for an old console crunch.",
            .ring => "Multiply the sound by a tone for robots and bells.",
            .noise => "Add breath or grit that follows the sound’s loudness.",
            .crackle => "Add dusty pops.",
            .tremolo => "Make the volume rise and fall.",
            .chorus => "Thicken the sound with drifting copies.",
            .flanger => "Add a sweeping, jet-like whoosh.",
            .phaser => "Add a soft, swirling movement.",
            .metal => "Ring the sound through a tuned metal pipe.",
            .echo => "Repeat the sound as it dies away.",
            .room => "Add short reflections, as if indoors.",
            .reverb => "Let the sound linger, from a small hall to a cathedral.",
            .limiter => "Push the block louder and hold its peaks down.",
        };
    }
    pub fn stays(e: Effect) bool {
        return e.group() == null;
    }

    comptime {
        @setEvalBranchQuota(20_000);
        var owned = std.EnumSet(Style.Field).initOne(.bypass);
        for (std.enums.values(Effect)) |e| for (e.fields()) |field| {
            if (owned.contains(field)) @compileError("Two sound effects share " ++ @tagName(field));
            owned.insert(field);
        };
        if (owned.count() != std.enums.values(Style.Field).len) @compileError("Every sound control needs an effect");
    }
};

test "adding an effect changes the sound and removing it restores every control it set" {
    for (std.enums.values(Effect)) |effect| {
        var style = Style{ .gain = 3, .fade_in = 20 };
        const before = style;
        const start = effect.start();
        try std.testing.expect(start.valid());
        if (effect.stays()) continue;
        try std.testing.expect(!style.uses(effect));
        style.take(effect, &start);
        try std.testing.expect(style.uses(effect));
        for (std.enums.values(Effect)) |other| {
            if (other != effect) try std.testing.expectEqual(before.uses(other), style.uses(other));
        }
        style.take(effect, &dry);
        try std.testing.expectEqual(before, style);
    }
}

test "every slider position stays in range and lands back on the value it set" {
    for (knobs) |knob| {
        try std.testing.expectEqual(knob.low, knob.at(0));
        try std.testing.expectEqual(knob.high, knob.at(1));
        for (0..101) |i| {
            const value = knob.at(@as(f32, @floatFromInt(i)) / 100);
            try std.testing.expect(value >= knob.low and value <= knob.high);
            try std.testing.expectApproxEqAbs(value, knob.at(knob.place(value)), knob.step * 0.01);
        }
        try std.testing.expectEqual(dry.get(knob.key), knob.at(knob.place(dry.get(knob.key))));
    }
}

test "a saved style keeps only what differs from dry and reads back whole" {
    const style = Style{ .pitch = -7, .reverb_time = 3.5, .bypass = true };
    const json = try std.json.stringifyAlloc(std.testing.allocator, style, .{});
    defer std.testing.allocator.free(json);
    try std.testing.expect(std.mem.indexOf(u8, json, "echo") == null);
    const parsed = try std.json.parseFromSlice(Style, std.testing.allocator, json, .{});
    defer parsed.deinit();
    try std.testing.expectEqual(style, parsed.value);
}
