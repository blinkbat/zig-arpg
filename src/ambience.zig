const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const haunts = @import("haunts.zig");
const map_format = @import("map_format.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const weather = @import("weather.zig");
const Haunt = haunts.Haunt;
const V = rl.Vector3;
const v = V.init;
const between = calc.between;

const reach: f32 = 17;
const fade_from: f32 = 13.5;
const spore_count = 26;
const mote_count = 9;
const spore_gold = rl.Color{ .r = 255, .g = 224, .b = 148, .a = 255 };
const spore_alpha: f32 = 0.85;
const spore_night: f32 = 0.38;
const shaft_light: f32 = 0.18;
const shaft_share: f32 = 0.5;
const shaft_slant: f32 = 0.24;
const mote_alpha: f32 = 0.8;
const mote_white: f32 = 0.55;

const Speck = struct { pos: V, size: f32, opacity: f32 };
const max_mote_radius = 1.35;
const max_mote_rise = 1.15;
const mote_wander = 0.13;
const mote_headroom = 0.7;
const mote_margin = 0.35;
const speck_stretch = 1.2;
const max_spore_size = 0.04;

fn speckBounds(h: *const Haunt) paper.Bounds {
    const half = max_mote_rise * (h.height() + mote_headroom) / 2;
    const extent = max_mote_radius * h.reach + mote_margin;
    const padding = @sqrt(3.0) * mote_wander + speck_stretch * max_spore_size;
    return .{ .center = h.foot.add(v(0, half, 0)), .radius = @sqrt(extent * extent + half * half) + padding };
}

// Spores leave the gills, spread and settle on the ground.
fn spore(h: *const Haunt, r: std.Random, time: f32) Speck {
    const top = h.height();
    const fall = between(r, 0.085, 0.16);
    const life = @mod(time * fall / top + r.float(f32), 1);
    const angle = between(r, 0, std.math.tau) + between(r, -0.55, 0.55) * life * std.math.tau;
    const spread = h.reach * (0.25 + 0.75 * @sqrt(r.float(f32))) * std.math.lerp(0.72, 1.15, life);
    const drift = 0.09 * @sin(0.7 * time + between(r, 0, std.math.tau));
    return .{
        .pos = h.foot.add(v(spread * @cos(angle) + drift, top * (0.94 - 0.92 * life), spread * @sin(angle))),
        .size = between(r, 0.017, max_spore_size),
        .opacity = calc.window(life, 0, 0.14, 0.72, 1) * between(r, 0.55, 1),
    };
}

fn mote(h: *const Haunt, r: std.Random, time: f32) Speck {
    const angle = between(r, 0, std.math.tau);
    const out = h.reach * between(r, 0.7, max_mote_radius) + mote_margin;
    const rise = between(r, 0.25, max_mote_rise) * (h.height() + mote_headroom);
    const wander = v(@sin(between(r, 0.09, 0.2) * time + angle), @sin(between(r, 0.11, 0.24) * time + rise), @cos(between(r, 0.09, 0.2) * time + out));
    const pulse = 0.5 + 0.5 * @sin(between(r, 0.35, 0.8) * time + between(r, 0, std.math.tau));
    return .{
        .pos = h.foot.add(v(out * @cos(angle), rise, out * @sin(angle))).add(wander.scale(mote_wander)),
        .size = between(r, 0.014, 0.03),
        .opacity = calc.ease(pulse, 0.08, 0.9),
    };
}

fn shaftOf(h: *const Haunt, sun: V) ?weather.Beam {
    var prng = h.prng();
    const r = prng.random();
    if (r.float(f32) >= shaft_share) return null;
    const axis = rl.math.vector3Normalize(v(sun.x * shaft_slant, sun.y, sun.z * shaft_slant));
    const foot = paper.circlePoint(h.foot, h.reach * between(r, 0.75, 1.25), between(r, 0, std.math.tau));
    return .{ .foot = foot, .axis = axis, .width = between(r, 0.28, 0.62) };
}

fn breath(h: *const Haunt, time: f32) f32 {
    const phase = std.math.tau * @as(f32, @floatFromInt(h.seed % 97)) / 97;
    return 0.74 + 0.26 * @sin(0.23 * time + phase);
}

pub const Air = struct {
    time: f32,
    sun: V,
    elevation: f32,
    // Zero under a roof.
    sky: f32,
    rain: f32,
    clouds: f32,
    // How much the weather already fills the air with beams.
    beams: f32 = 0,

    fn day(a: Air) f32 {
        return calc.ease(a.elevation, 0.12, 0.5);
    }

    fn shaft(a: Air) f32 {
        return a.sky * a.day() * (1 - a.beams) * (1 - a.clouds) * (1 - calc.ease(a.rain, 0, 0.3));
    }

    fn spores(a: Air) f32 {
        return std.math.lerp(spore_night, 1, a.sky * a.day()) * (1 - 0.8 * calc.ease(a.rain, 0, 0.6));
    }
};

pub const View = struct {
    screen: *const @import("scene_view.zig").View,
    hero: V,
    camera: rl.Camera3D,
    vision: *const vision.Vision,
    fade: ?*const vision.TerrainFade,

    fn nearness(s: *const View, at: V) f32 {
        return 1 - calc.ease(calc.distXZ(at, s.hero), fade_from, reach);
    }
};

const Shown = std.BoundedArray(struct { haunt: *const Haunt, near: f32 }, haunts.within(reach));

fn nearby(list: []const Haunt, view: *const View) Shown {
    var shown = Shown{};
    for (list) |*haunt| {
        const near = view.nearness(haunt.foot);
        if (near > 0) shown.appendAssumeCapacity(.{ .haunt = haunt, .near = near });
    }
    return shown;
}

fn drawShafts(caps: *const Shown, view: *const View, air: Air, area: *arena.Arena) void {
    const strength = shaft_light * air.shaft();
    if (strength == 0) return;
    const floor = area.groundMap().floor();
    var shafts = std.BoundedArray(weather.Shaft, haunts.within(reach)){};
    for (caps.constSlice()) |cap| {
        const beam = shaftOf(cap.haunt, air.sun) orelse continue;
        const seen = view.vision.groundRenderOpacity(beam.foot, view.fade) * floor.edgeFade(beam.foot.x, beam.foot.z);
        const light = strength * cap.near * seen * breath(cap.haunt, air.time);
        if (light > 0) shafts.appendAssumeCapacity(.{ .beam = beam, .light = light });
    }
    weather.drawShafts(shafts.constSlice(), render_target.cameraBasis(view.camera).right, .haze);
}

fn drawSpecks(shown: *const Shown, comptime count: usize, comptime place: fn (*const Haunt, std.Random, f32) Speck, view: *const View, air: Air, strength: f32, color: anytype, area: *arena.Arena) void {
    const basis = render_target.cameraBasis(view.camera);
    const floor = area.groundMap().floor();
    rl.gl.rlBegin(rl.gl.rl_quads);
    defer rl.gl.rlEnd();
    for (shown.constSlice()) |entry| {
        const bounds = speckBounds(entry.haunt);
        if (!view.screen.seesRaised(bounds.center, bounds.radius)) continue;
        var prng = entry.haunt.prng();
        const tint = color.of(entry.haunt);
        for (0..count) |_| {
            var own = std.Random.DefaultPrng.init(prng.next());
            const speck = place(entry.haunt, own.random(), air.time);
            const held = strength * entry.near * speck.opacity * floor.edgeFade(speck.pos.x, speck.pos.z);
            if (held < calc.fromByte(1)) continue;
            const alpha = calc.toByte(held * view.vision.renderOpacity(view.hero, speck.pos, view.fade, area));
            if (alpha == 0) continue;
            weather.diamond(speck.pos, basis.right, basis.up, speck.size, speck.size * speck_stretch, .{ .r = tint.r, .g = tint.g, .b = tint.b, .a = alpha });
        }
    }
}

const Gold = struct {
    fn of(_: Gold, _: *const Haunt) rl.Color {
        return spore_gold;
    }
};

const Crystal = struct {
    looks: *const wardrobe.Looks,
    cuts: *const wardrobe.Cuts,

    fn of(c: Crystal, h: *const Haunt) rl.Color {
        return wardrobe.hexColor(wardrobe.blendHex(c.cuts.dyed(h.fitting, h.part, c.looks), 0xffffff, mote_white), 255);
    }
};

pub fn draw(view: *const View, air: Air, looks: *const wardrobe.Looks, area: *arena.Arena) void {
    const caps = nearby(area.haunts(.caps), view);
    if (caps.len > 0) {
        drawShafts(&caps, view, air, area);
        drawSpecks(&caps, spore_count, spore, view, air, spore_alpha * air.spores(), Gold{}, area);
    }
    const crystals = nearby(area.haunts(.crystals), view);
    if (crystals.len > 0) drawSpecks(&crystals, mote_count, mote, view, air, mote_alpha, Crystal{ .looks = looks, .cuts = area.cuts() }, area);
}

const test_cap = Haunt{ .foot = v(2, 0, -1), .perch = v(2, 2.6, -1), .reach = 1.1, .seed = 11, .part = .bellcap_cap, .fitting = .{} };

test "spore and mote bounds include the tips of the drifting diamonds" {
    var prng = test_cap.prng();
    for ([_]f32{ 0.2, 1, 4, 8 }) |size| {
        var h = test_cap;
        h.reach = size;
        h.perch.y = size * 1.8;
        const bounds = speckBounds(&h);
        for (0..512) |i| {
            inline for (.{ spore, mote }) |place| {
                const sample = place(&h, prng.random(), @floatFromInt(i));
                try std.testing.expect(sample.pos.distance(bounds.center) + sample.size * speck_stretch <= bounds.radius);
            }
        }
    }
}

test "spores sift down around their cap and fade out before each fresh start" {
    for (0..64) |seed| {
        const Sample = struct {
            fn at(n: u64, time: f32) Speck {
                var prng = std.Random.DefaultPrng.init(n);
                return spore(&test_cap, prng.random(), time);
            }
        };
        var last = Sample.at(seed, 0);
        var t: f32 = 0;
        while (t < 40) : (t += 0.05) {
            const now = Sample.at(seed, t);
            try std.testing.expect(calc.distXZ(now.pos, test_cap.foot) < 1.4 * test_cap.reach);
            try std.testing.expect(now.pos.y > 0 and now.pos.y < test_cap.height());
            if (now.pos.y > last.pos.y + 0.01) {
                try std.testing.expect(last.opacity < 0.02 and now.opacity < 0.05);
            } else try std.testing.expect(now.pos.distance(last.pos) < 0.05);
            last = now;
        }
    }
}

test "motes hang almost still around their crystal" {
    for (0..64) |seed| {
        var first = std.Random.DefaultPrng.init(seed);
        const start = mote(&test_cap, first.random(), 0).pos;
        var t: f32 = 0;
        while (t < 60) : (t += 0.5) {
            var prng = std.Random.DefaultPrng.init(seed);
            const now = mote(&test_cap, prng.random(), t);
            try std.testing.expect(now.pos.distance(start) < 0.5 and now.pos.y > test_cap.foot.y);
            try std.testing.expect(now.opacity >= 0 and now.opacity <= 1);
        }
    }
}

test "light shafts need open sky, sun and dry weather while spores carry on by night" {
    const clear = Air{ .time = 0, .sun = v(0.3, 0.9, 0.2), .elevation = 0.9, .sky = 1, .rain = 0, .clouds = 0 };
    try std.testing.expectEqual(@as(f32, 1), clear.shaft());
    try std.testing.expectEqual(@as(f32, 1), clear.spores());
    var night = clear;
    night.elevation = -0.6;
    try std.testing.expectEqual(@as(f32, 0), night.shaft());
    try std.testing.expectApproxEqAbs(spore_night, night.spores(), 1e-6);
    var roofed = clear;
    roofed.sky = 0;
    try std.testing.expectEqual(@as(f32, 0), roofed.shaft());
    var wet = clear;
    wet.rain = 1;
    try std.testing.expectEqual(@as(f32, 0), wet.shaft());
    try std.testing.expect(wet.spores() < 0.25);
}

test "only some caps have a light shaft and each keeps its own" {
    var lit: usize = 0;
    for (0..256) |seed| {
        var cap = test_cap;
        cap.seed = @intCast(seed);
        const beam = shaftOf(&cap, v(0.3, 0.9, 0.2));
        try std.testing.expectEqual(beam, shaftOf(&cap, v(0.3, 0.9, 0.2)));
        if (beam != null) lit += 1;
    }
    try std.testing.expectApproxEqAbs(shaft_share, @as(f32, @floatFromInt(lit)) / 256, 0.15);
}

test "maps offer their caps and crystals to the air around them" {
    var map = try map_format.parse("version: 9\nat: bellcap 1 1 seed=4\nat: crystal_spire 12 1 seed=5\nat: tree 5 5 seed=6\n");
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    try std.testing.expectEqual(@as(usize, 1), area.haunts(.caps).len);
    try std.testing.expectEqual(wardrobe.Part.spar, area.haunts(.crystals)[0].part);
    const view = View{ .hero = v(-12, 0, 1), .camera = undefined, .vision = undefined, .fade = null, .screen = &.all };
    try std.testing.expect(nearby(area.haunts(.caps), &view).constSlice()[0].near > 0);
    try std.testing.expectEqual(@as(usize, 0), nearby(area.haunts(.crystals), &view).len);
}
