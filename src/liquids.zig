const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const enum_fields = @import("enum_fields.zig");
const render_target = @import("render_target.zig");
const terrain = @import("terrain_grid.zig");
const text_format = @import("text_format.zig");
const wardrobe = @import("wardrobe.zig");

const WaterKind = terrain.WaterKind;
const kinds = std.enums.values(WaterKind);
const Rgb = [3]f32;

pub const Range = struct {
    lo: f32,
    hi: f32,
    step: f32,

    pub fn settle(r: Range, value: f32, default: f32) f32 {
        return if (std.math.isFinite(value)) std.math.clamp(value, r.lo, r.hi) else default;
    }
};

pub const Look = struct {
    opacity: f32 = 100,
    brightness: f32 = 100,
    saturation: f32 = 100,
    hue: f32 = 0,
    red: f32 = 100,
    green: f32 = 100,
    blue: f32 = 100,

    pub const Control = std.meta.FieldEnum(Look);

    fn gains(look: Look) Rgb {
        const brightness = look.brightness / 100;
        return .{ brightness * look.red / 100, brightness * look.green / 100, brightness * look.blue / 100 };
    }

    fn rows(look: Look) [3]rl.Vector4 {
        const basis = wardrobe.colorBasis(std.math.degreesToRadians(look.hue), look.saturation / 100);
        var out: [3]rl.Vector4 = undefined;
        for (basis, look.gains(), &out) |row, gain, *packed_row| packed_row.* = .init(gain * row[0], gain * row[1], gain * row[2], 0);
        out[0].w = look.opacity / 100;
        return out;
    }

    pub fn dye(look: Look, rgb: Rgb) Rgb {
        var out: Rgb = undefined;
        for (look.rows(), &out) |row, *channel| channel.* = @max(0, row.x * rgb[0] + row.y * rgb[1] + row.z * rgb[2]);
        return out;
    }

    pub fn dyeColor(look: Look, color: rl.Color) rl.Color {
        const rgb = look.dye(.{ calc.fromByte(color.r), calc.fromByte(color.g), calc.fromByte(color.b) });
        return .init(calc.toByte(rgb[0]), calc.toByte(rgb[1]), calc.toByte(rgb[2]), color.a);
    }
};

pub const Depth = enum { deep, shallows };
pub const Depths = struct { deep: Look = .{}, shallows: Look = .{} };

pub const Liquids = struct {
    clear: Depths = .{},
    murkwater: Depths = .{},
    lava: Depths = .{},
    fungal_soup: Depths = .{},

    // Old saves had one Transparency setting for both depths of clear water.
    pub fn adoptTransparency(l: *Liquids, percent: f32) void {
        const gain = 2 - 2 * (Range{ .lo = 0, .hi = 100, .step = 1 }).settle(percent, 50) / 100;
        const natural = 1 - @exp(-pond_depth * absorption);
        const share = std.math.pow(f32, terrain.shallow_depth / pond_depth, clear_thinning);
        const natural_shallows = coverAt(natural, share);
        l.clear.deep.opacity = 100 * gain;
        l.clear.shallows.opacity = 100 * gainFor(natural_shallows, coverAt(@min(tuned(natural, gain), 0.999), share));
    }

    pub fn normalize(l: *Liquids) void {
        const defaults = Look{};
        for (kinds) |kind| for (std.enums.values(Depth)) |depth| {
            const place = Place{ .kind = kind, .depth = depth };
            for (std.enums.values(Look.Control)) |control| {
                const value = enum_fields.at(place.look(l), control);
                value.* = place.range(control).settle(value.*, enum_fields.at(&defaults, control).*);
            }
        };
    }

    pub fn lavaTranslucent(l: *const Liquids) bool {
        return l.lava.deep.opacity < 100 or l.lava.shallows.opacity < 100;
    }

    pub fn uniform(l: *const Liquids) [uniform_rows]rl.Vector4 {
        var out: [uniform_rows]rl.Vector4 = undefined;
        for (kinds, 0..) |kind, i| for (std.enums.values(Depth)) |depth| {
            const place = Place{ .kind = kind, .depth = depth };
            out[rows_per_look * (depths * i + @intFromEnum(depth)) ..][0..rows_per_look].* = place.look(l).rows();
        };
        return out;
    }
};

fn coverAt(full: f32, share: f32) f32 {
    return 1 - std.math.pow(f32, 1 - full, share);
}

fn tuned(natural: f32, gain: f32) f32 {
    return if (gain <= 1) natural * gain else std.math.lerp(natural, 1, gain - 1);
}

fn gainFor(natural: f32, cover: f32) f32 {
    return if (cover <= natural) cover / natural else 1 + (cover - natural) / (1 - natural);
}

pub const Place = struct {
    kind: WaterKind,
    depth: Depth,

    pub fn look(p: Place, l: anytype) @TypeOf(&l.clear.deep) {
        return enum_fields.at(enum_fields.at(l, p.kind), p.depth);
    }

    pub fn range(p: Place, control: Look.Control) Range {
        return switch (control) {
            .opacity => .{ .lo = 0, .hi = if (p.kind == .lava) 100 else 200, .step = 1 },
            .brightness, .saturation, .red, .green, .blue => .{ .lo = 0, .hi = 200, .step = 1 },
            .hue => .{ .lo = -180, .hi = 180, .step = 1 },
        };
    }

    pub fn chip(p: Place, l: *const Liquids) rl.Color {
        const pair = tones.get(p.kind);
        const thin: f32 = switch (p.depth) {
            .deep => 0.25,
            .shallows => 0.75,
        };
        var rgb: Rgb = undefined;
        for (pair.deep, pair.thin, &rgb) |a, b, *channel| channel.* = std.math.lerp(a, b, thin);
        const out = p.look(l).dye(rgb);
        return .init(calc.toByte(out[0]), calc.toByte(out[1]), calc.toByte(out[2]), 255);
    }
};

const percent_text = text_format.Format("{d:.0}%", .{f32});
const degrees_text = text_format.Format("{d:.0}°", .{f32});
pub const ValueBuffer = text_format.Shared(.{ percent_text, degrees_text });

pub fn valueText(control: Look.Control, buf: *ValueBuffer, value: f32) [:0]const u8 {
    return if (control == .hue) degrees_text.print(buf, .{value}) else percent_text.print(buf, .{value});
}

pub const deep_water: u24 = 0x36576a;
const Tones = struct { deep: Rgb, thin: Rgb };
const tones = std.EnumArray(WaterKind, Tones).init(.{
    .clear = .{ .deep = wardrobe.hexRgb(deep_water), .thin = .{ 0.34, 0.55, 0.61 } },
    .murkwater = .{ .deep = .{ 0.22, 0.29, 0.17 }, .thin = .{ 0.39, 0.48, 0.25 } },
    .lava = .{ .deep = .{ 0.64, 0.20, 0.09 }, .thin = .{ 0.90, 0.43, 0.16 } },
    .fungal_soup = .{ .deep = .{ 0.54, 0.37, 0.23 }, .thin = .{ 0.67, 0.53, 0.35 } },
});

const pond_depth = terrain.step - terrain.water_drop;
const absorption: f32 = 0.55;
const clear_thinning: f32 = 0.8;

const Coefficients = struct { clear: f32, murkwater: f32, fungal_soup: f32, lava: f32 = 0 };
const coefficients = .{
    .thinning = Coefficients{ .clear = clear_thinning, .murkwater = 0.7, .fungal_soup = 0.7 },
    .shoreOpacity = Coefficients{ .clear = 0.78, .murkwater = 0.995, .fungal_soup = 0.995 },
    .waveScale = Coefficients{ .clear = 1, .murkwater = 0, .fungal_soup = 0 },
    .reflectionGain = Coefficients{ .clear = 0.85, .murkwater = 0.50, .fungal_soup = 0.30 },
    .mirror = Coefficients{ .clear = 0.28, .murkwater = 0.32, .fungal_soup = 0.20 },
    .spillSpeed = Coefficients{ .clear = 0.84, .murkwater = 0.57, .fungal_soup = 0.46 },
    .spillBody = Coefficients{ .clear = 0.58, .murkwater = 0.70, .fungal_soup = 0.60 },
    .shallowBody = Coefficients{ .clear = 1, .murkwater = 0.62, .fungal_soup = 0.62 },
    .torrentSpeed = Coefficients{ .clear = 0.92, .murkwater = 0.68, .fungal_soup = 0.44, .lava = 0.17 },
    .torrentGrain = Coefficients{ .clear = 1, .murkwater = 0.86, .fungal_soup = 0.60, .lava = 0.72 },
};

const depths = std.enums.values(Depth).len;
const rows_per_look = 3;
pub const uniform_rows = kinds.len * depths * rows_per_look;

pub const glsl = blk: {
    var source: []const u8 = std.fmt.comptimePrint(
        \\uniform vec4 liquidLook[{d}];
        \\const float waterAbsorption = {d}, shallowDepth = {d}, waterDrop = {d};
        \\vec3 liquidDye(vec3 color, int look) {{
        \\    int row = {d} * look;
        \\    return max(vec3(dot(liquidLook[row].rgb, color), dot(liquidLook[row + 1].rgb, color), dot(liquidLook[row + 2].rgb, color)), vec3(0.0));
        \\}}
        \\float liquidOpacity(int look) {{ return liquidLook[{d} * look].w; }}
        \\int liquidLookOf(int liquid, bool shallows) {{ return {d} * liquid + (shallows ? {d} : {d}); }}
        \\
    , .{ uniform_rows, absorption, terrain.shallow_depth, terrain.water_drop, rows_per_look, rows_per_look, depths, @intFromEnum(Depth.shallows), @intFromEnum(Depth.deep) });
    for (std.meta.fields(@TypeOf(coefficients))) |field| {
        var values: [4]f32 = undefined;
        for (kinds, &values) |kind, *value| value.* = @field(@field(coefficients, field.name), @tagName(kind));
        source = source ++ "const vec4 " ++ field.name ++ " = " ++ render_target.glslVec(values) ++ ";\n";
    }
    for (kinds, 0..) |kind, i| {
        const pair = tones.get(kind);
        source = source ++ std.fmt.comptimePrint("const int {0s}Liquid = {1d};\nconst vec3 {0s}Deep = {2s}, {0s}Thin = {3s};\n", .{ shaderName(kind), i, render_target.glslVec(pair.deep), render_target.glslVec(pair.thin) });
    }
    break :blk source;
};

fn shaderName(kind: WaterKind) []const u8 {
    return switch (kind) {
        .clear => "clear",
        .murkwater => "murk",
        .lava => "lava",
        .fungal_soup => "soup",
    };
}

fn expectRgb(expected: Rgb, actual: Rgb) !void {
    for (expected, actual) |a, b| try std.testing.expectApproxEqAbs(a, b, 0.0001);
}

test "an untouched liquid keeps its colors, and each control moves only what it names" {
    const murk = tones.get(.murkwater).thin;
    try expectRgb(murk, (Look{}).dye(murk));
    try expectRgb(.{ murk[0] / 2, murk[1] / 2, murk[2] / 2 }, (Look{ .brightness = 50 }).dye(murk));
    try expectRgb(.{ 2 * murk[0], murk[1], 0 }, (Look{ .red = 200, .blue = 0 }).dye(murk));
    const gray = (Look{ .saturation = 0 }).dye(murk);
    try expectRgb(.{ gray[0], gray[0], gray[0] }, gray);
    const turned = (Look{ .hue = 120 }).dye(murk);
    try std.testing.expect(murk[1] > murk[2] and turned[2] > turned[1] and turned[2] > turned[0]);
    try expectRgb((Look{}).dye(murk), (Look{ .opacity = 0 }).dye(murk));
}

test "each liquid and depth edits its own look and its own shader rows" {
    const base = (Liquids{}).uniform();
    var seen = std.StaticBitSet(uniform_rows).initEmpty();
    for (kinds) |kind| for (std.enums.values(Depth)) |depth| {
        var edited = Liquids{};
        (Place{ .kind = kind, .depth = depth }).look(&edited).* = .{ .opacity = 40, .red = 0, .green = 0, .blue = 0 };
        var changed: usize = 0;
        for (base, edited.uniform(), 0..) |before, after, row| {
            if (std.meta.eql(before, after)) continue;
            try std.testing.expect(!seen.isSet(row));
            seen.set(row);
            changed += 1;
        }
        try std.testing.expectEqual(rows_per_look, changed);
    };
    try std.testing.expectEqual(uniform_rows, seen.count());
}

test "an old transparency setting becomes an equal opacity at both depths" {
    const natural = 1 - @exp(-pond_depth * absorption);
    const share = std.math.pow(f32, terrain.shallow_depth / pond_depth, clear_thinning);
    for ([_]f32{ 0, 16, 50, 73, 100 }) |percent| {
        var l = Liquids{};
        l.adoptTransparency(percent);
        const t = percent / 100;
        const old = if (t < 0.5) std.math.lerp(@as(f32, 1), natural, 2 * t) else natural * (2 - 2 * t);
        try std.testing.expectApproxEqAbs(old, tuned(natural, l.clear.deep.opacity / 100), 0.0001);
        try std.testing.expectApproxEqAbs(coverAt(@min(old, 0.999), share), tuned(coverAt(natural, share), l.clear.shallows.opacity / 100), 0.0001);
        try std.testing.expectEqual(Depths{}, l.murkwater);
    }
    var neutral = Liquids{};
    neutral.adoptTransparency(50);
    try std.testing.expectApproxEqAbs(@as(f32, 100), neutral.clear.shallows.opacity, 0.001);
}

test "saved values outside a slider's range are pulled back in" {
    var l = Liquids{};
    l.lava.deep.opacity = 180;
    l.clear.shallows.opacity = 900;
    l.murkwater.deep.hue = std.math.nan(f32);
    l.normalize();
    try std.testing.expectEqual(@as(f32, 100), l.lava.deep.opacity);
    try std.testing.expectEqual(@as(f32, 200), l.clear.shallows.opacity);
    try std.testing.expectEqual(@as(f32, 0), l.murkwater.deep.hue);
    try std.testing.expect(!l.lavaTranslucent());
    l.lava.shallows.opacity = 60;
    try std.testing.expect(l.lavaTranslucent());
}
