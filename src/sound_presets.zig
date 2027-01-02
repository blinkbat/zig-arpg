const std = @import("std");
const mix = @import("sound_mix.zig");
const Style = mix.Style;

pub const Group = enum { speech, tape, hits, places, creatures, magic, machines };

pub const Preset = enum {
    voice,
    whisper,
    radio,
    giant,
    sprite,
    demon,
    worn,
    retro,
    scorched,
    gramophone,
    crunch,
    iron,
    deep,
    thunder,
    snap,
    collapse,
    cavern,
    crypt,
    cathedral,
    buried,
    drowned,
    distant,
    small,
    swarm,
    beast,
    gullet,
    hulk,
    arcane,
    phantom,
    charge,
    fizzle,
    shimmer,
    robot,
    console,
    broken,
    engine,

    pub fn group(p: Preset) Group {
        return switch (p) {
            .voice, .whisper, .radio, .giant, .sprite, .demon => .speech,
            .worn, .retro, .scorched, .gramophone => .tape,
            .crunch, .iron, .deep, .thunder, .snap, .collapse => .hits,
            .cavern, .crypt, .cathedral, .buried, .drowned, .distant => .places,
            .small, .swarm, .beast, .gullet, .hulk => .creatures,
            .arcane, .phantom, .charge, .fizzle, .shimmer => .magic,
            .robot, .console, .broken, .engine => .machines,
        };
    }
    pub fn of(style: *const Style) ?Preset {
        for (std.enums.values(Preset)) |p| if (std.meta.eql(style.*, p.effect())) return p;
        return null;
    }
    pub fn effect(p: Preset) Style {
        return switch (p) {
            .voice => .{ .high_pass = 85, .low_pass = 15000, .compress = 42, .gate = -54, .gain = 2 },
            .whisper => .{ .gain = 6, .high_pass = 700, .low_pass = 9000, .gate = -50, .compress = 60, .room = 20 },
            .radio => .{ .high_pass = 550, .low_pass = 3100, .drive = 36, .compress = 50, .gain = -6 },
            .giant => .{ .pitch = -7, .stretch = 115, .bass = 3, .room = 25, .gain = -1 },
            .sprite => .{ .pitch = 8, .stretch = 85, .high_pass = 250, .treble = 3, .vibrato = 25, .vibrato_hz = 7 },
            .demon => .{ .pitch = -10, .drive = 25, .chorus = 60, .chorus_hz = 0.4, .reverb = 25, .reverb_time = 1.8, .gain = -8 },
            .worn => .{ .gain = -3, .tape = 35 },
            .retro => .{ .tape = 70 },
            .scorched => .{ .gain = -17, .drive = 30, .tape = 100, .compress = 30 },
            .gramophone => .{ .high_pass = 400, .low_pass = 3500, .tape = 30, .crackle = 35, .crackle_rate = 14, .vibrato = 20, .vibrato_hz = 1.5 },
            .crunch => .{ .gain = -11, .high_pass = 60, .low_pass = 7000, .compress = 60, .drive = 45 },
            .iron => .{ .gain = -11, .high_pass = 150, .drive = 15, .echo = 68, .delay = 20 },
            .deep => .{ .low_pass = 1600, .drive = 13, .room = 46, .gain = -5 },
            .thunder => .{ .gain = -8, .low_pass = 900, .drive = 20, .echo = 30, .delay = 180, .room = 60 },
            .snap => .{ .punch = 70, .sustain = -60, .treble = 2, .limiter = 3 },
            .collapse => .{ .speed = 75, .bend_to = -12, .bass = 4, .drive = 10, .reverb = 35, .reverb_time = 2.5, .reverb_dark = 70, .gain = -4 },
            .cavern => .{ .high_pass = 120, .low_pass = 6800, .echo = 36, .delay = 225, .room = 72 },
            .crypt => .{ .gain = 1, .high_pass = 90, .low_pass = 5200, .echo = 22, .delay = 85, .room = 90 },
            .cathedral => .{ .high_pass = 100, .reverb = 60, .reverb_time = 5, .reverb_wait = 40, .gain = 3 },
            .buried => .{ .gain = 3, .low_pass = 600 },
            .drowned => .{ .gain = 4, .low_pass = 450, .room = 35, .tremolo = 35, .pulse = 2.5 },
            .distant => .{ .gain = 5, .high_pass = 220, .low_pass = 1800, .echo = 16, .delay = 320, .room = 65 },
            .small => .{ .high_pass = 520, .low_pass = 9500, .compress = 32, .tremolo = 16, .pulse = 14 },
            .swarm => .{ .gain = -3, .high_pass = 900, .drive = 25, .tremolo = 90, .pulse = 25 },
            .beast => .{ .gain = -6, .low_pass = 2400, .compress = 30, .drive = 30, .tremolo = 60, .pulse = 25 },
            .gullet => .{ .pitch = -5, .vowel = 65, .mouth = 80, .tremolo = 45, .pulse = 18, .noise = 20, .gain = 2 },
            .hulk => .{ .speed = 65, .bass = 5, .compress = 35, .sustain = 30, .gain = -4 },
            .arcane => .{ .gain = 4, .high_pass = 400, .echo = 45, .delay = 95, .room = 60, .tremolo = 25, .pulse = 9 },
            .phantom => .{ .gain = 11, .fade_in = 60, .fade_out = 120, .high_pass = 300, .low_pass = 4500, .echo = 55, .delay = 310, .room = 80, .tremolo = 40, .pulse = 4 },
            .charge => .{ .bend_from = -5, .bend_to = 12, .sweep = 100, .sweep_from = 300, .sweep_to = 12000, .resonance = 60, .flanger = 40, .reverb = 20 },
            .fizzle => .{ .bend_to = -14, .sweep = 100, .sweep_from = 9000, .sweep_to = 300, .resonance = 55, .noise = 25, .gain = 1 },
            .shimmer => .{ .high_pass = 300, .pitch = 12, .chorus = 70, .phaser = 50, .reverb = 50, .reverb_time = 3, .reverb_dark = 10, .gain = 1 },
            .robot => .{ .ring = 70, .ring_hz = 60, .bits = 7, .crush_rate = 16, .compress = 25, .metal = 40, .metal_hz = 120 },
            .console => .{ .bits = 4, .crush_rate = 9, .low_pass = 9000, .gain = -1 },
            .broken => .{ .stutter = 3, .stutter_ms = 45, .bits = 6, .crush_rate = 10, .crackle = 25 },
            .engine => .{ .speed = 60, .fold = 45, .tremolo = 70, .pulse = 22, .low_pass = 4000, .gain = -4 },
        };
    }
    pub fn purpose(p: Preset) []const u8 {
        return switch (p) {
            .voice => "Clean, even speech.",
            .whisper => "Breathy and close, with the body cut away.",
            .radio => "Narrow and crushed, like an old speaker.",
            .giant => "A slow, heavy voice from a big chest.",
            .sprite => "A quick, tiny voice with a flutter.",
            .demon => "Low, doubled and distorted.",
            .worn => "Lightly aged tape, a little dull and warm.",
            .retro => "Thick, fuzzy old tape.",
            .scorched => "Burnt-out tape with heavy fuzz.",
            .gramophone => "A thin, dusty record with a slow waver.",
            .crunch => "Squashed, gritty hits.",
            .iron => "A hard metal ring.",
            .deep => "Low and heavy with a short room.",
            .thunder => "A dark boom with a rolling tail.",
            .snap => "A sharp hit that stops short.",
            .collapse => "A hit that sags in pitch and rumbles away.",
            .cavern => "Wide stone space with slow repeats.",
            .crypt => "Close stone walls with a quick slap back.",
            .cathedral => "A vast hall with a long, smooth tail.",
            .buried => "Heard through earth or a thick door.",
            .drowned => "Heard from under water.",
            .distant => "Far off across open ground.",
            .small => "High and fluttering, for little creatures.",
            .swarm => "A thin, fast buzz.",
            .beast => "A dark, throaty growl.",
            .gullet => "A wet, gargling throat.",
            .hulk => "Slowed down, for something huge.",
            .arcane => "Bright, quivering repeats for spells.",
            .phantom => "A hollow, trembling voice that fades in and lingers.",
            .charge => "Rises and opens up, like a spell gathering.",
            .fizzle => "Falls and closes down, like a spell failing.",
            .shimmer => "High, glassy and drifting.",
            .robot => "A buzzing metal voice.",
            .console => "Rough, like an early game console.",
            .broken => "Skips and crackles.",
            .engine => "A grinding, pulsing machine.",
        };
    }
};

test "every preset is distinct, keeps its controls in range and stays near the level of the dry sound" {
    var source: [mix.rate / 2]f32 = undefined;
    var noise = std.Random.DefaultPrng.init(1);
    for (&source, 0..) |*v, i| {
        const turn = mix.float(i) * 2 * std.math.pi / mix.rate;
        const tone = @sin(turn * 110) + @sin(turn * 440) + @sin(turn * 1700) + noise.random().float(f32) * 2 - 1;
        v.* = 0.15 * tone * @exp(-mix.float(i) / 8000);
    }
    var state = mix.State{};
    try state.blocks.append(.{ .source = 0, .track = 0, .at = 0, .len = source.len });
    const plain = try mix.render(&state, &.{&source}, null);
    defer mix.alloc.free(plain);
    const dry = mix.db(mix.measure(plain).rms);
    for (std.enums.values(Preset)) |preset| {
        const style = preset.effect();
        errdefer std.debug.print("{s}\n", .{@tagName(preset)});
        try std.testing.expect(style.valid());
        try std.testing.expectEqual(preset, Preset.of(&style).?);
        state.blocks.slice()[0].style = style;
        const out = try mix.render(&state, &.{&source}, null);
        defer mix.alloc.free(out);
        const level = mix.measure(out);
        errdefer std.debug.print("rms {d:.1} dB from dry, peak {d:.2}\n", .{ mix.db(level.rms) - dry, level.peak });
        try std.testing.expect(level.peak < 1);
        try std.testing.expect(@abs(mix.db(level.rms) - dry) < 8);
    }
}
