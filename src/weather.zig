const std = @import("std");
const map_format = @import("map_format.zig");
const placement = @import("placement.zig");
const map_settings = @import("map_settings.zig");
const weather_plan = @import("weather_plan.zig");
const enum_fields = @import("enum_fields.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const LocalWeather = placement.LocalWeather;
const Choice = weather_plan.Choice;
const Cycle = weather_plan.Cycle;
const Spell = weather_plan.Spell;
const calc = @import("calc.zig");
const vision = @import("vision.zig");
const bird = @import("bird.zig");
const fx = @import("fx.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const BirdPose = bird.Pose;
pub const flyover_slots = 3;
const V = rl.Vector3;
const v = V.init;
const gl = rl.gl;

pub const Phase = enum {
    clear,
    light,
    moderate,
    storm,
    clearing,
    birds,
    fair,
    fog,

    fn rainy(phase: Phase) bool {
        return showerBounds(phase) != null;
    }
};

const durations = std.EnumArray(Phase, [2]f32).init(.{
    .clear = .{ 65, 130 },
    .light = .{ 60, 180 },
    .moderate = .{ 50, 150 },
    .storm = .{ 45, 95 },
    .clearing = .{ 35, 80 },
    .birds = .{ 8, 11 },
    .fair = .{ 180, 480 },
    .fog = .{ 90, 240 },
});
const passing_fog = [2]f32{ 30, 80 };

const Salt = enum(u32) {
    flock_count = 3,
    spell = 17,
    wind = 29,
    gust = 31,
    flock_scale = 37,
    fair_flock = 41,
    beam_roll = 43,
    beam_start = 47,
    beam_duration = 53,
    initial = 59,
    flock_start = 83,
    fog_roll = 89,
    fog_start = 97,
    fog_duration = 101,
    fog_density = 127,
    rain_ramp = 131,
    cloud = 137,
    flock_direction = 139,
    flock_shade = 0x100,
    beams = 0x200,
};
const StrikeSalt = enum(u32) { time = 103, direction = 107, height = 109, power = 113 };

const DropSalt = enum(u32) { presence = 3, x = 5, z = 9, length = 13, splash = 19 };
const BeamSalt = enum(u32) { x = 0, z = 1, width = 7 };
const MoteSalt = enum(u32) { pace = 61, offset = 67, angle = 71, radius = 73, size = 79 };
const beam_stride: u32 = 23;
const vary_stride: u32 = 0x51ed27;

fn salted(seed: u32, salt: anytype) u32 {
    return seed +% @intFromEnum(salt);
}

fn spellLength(phase: Phase, seed: u32) f32 {
    const bounds = durations.get(phase);
    return std.math.lerp(bounds[0], bounds[1], unit(salted(seed, Salt.spell)));
}

const Cast = struct {
    phase: Phase,
    amount: f32 = 1,

    fn of(spell: Spell) Cast {
        return switch (spell) {
            .fair => .{ .phase = .fair },
            .light_fog => .{ .phase = .fog, .amount = weather_plan.Strength.light.amount() },
            .fog => .{ .phase = .fog },
            .heavy_fog => .{ .phase = .fog, .amount = weather_plan.Strength.heavy.amount() },
            .light_rain => .{ .phase = .light },
            .rain => .{ .phase = .moderate },
            .storm => .{ .phase = .storm },
        };
    }

    // Shares are of time, so a spell that runs long is drawn less often.
    fn drawn(cycle: Cycle, roll: f32) Cast {
        var odds: [std.enums.values(Spell).len]f32 = undefined;
        var total: f32 = 0;
        for (std.enums.values(Spell), &odds) |spell, *odd| {
            const bounds = durations.get(of(spell).phase);
            odd.* = @as(f32, @floatFromInt(enum_fields.at(&cycle.shares, spell).*)) / (bounds[0] + bounds[1]);
            total += odd.*;
        }
        var left = roll * total;
        var last = Spell.fair;
        for (std.enums.values(Spell), odds) |spell, odd| {
            if (odd == 0) continue;
            last = spell;
            if (left < odd) break;
            left -= odd;
        }
        return .of(last);
    }
};

const Shower = struct { strength: f32, density: f32, fall: f32, streak: f32, slant: f32, ripple: f32, gust: f32 };

fn showerBounds(phase: Phase) ?[2]Shower {
    return switch (phase) {
        .light => .{
            .{ .strength = 0.28, .density = 0.3, .fall = 0.5, .streak = 0.3, .slant = 0.05, .ripple = 0.7, .gust = 0 },
            .{ .strength = 0.62, .density = 0.72, .fall = 0.85, .streak = 0.65, .slant = 0.45, .ripple = 1.1, .gust = 0.6 },
        },
        .moderate => .{
            .{ .strength = 0.72, .density = 0.7, .fall = 0.8, .streak = 0.5, .slant = 0.15, .ripple = 0.9, .gust = 0 },
            .{ .strength = 1, .density = 1, .fall = 1.2, .streak = 0.95, .slant = 0.7, .ripple = 1.4, .gust = 0.5 },
        },
        .storm => .{
            .{ .strength = 1.12, .density = 0.82, .fall = 1.30, .streak = 0.76, .slant = 0.32, .ripple = 0.78, .gust = 0.06 },
            .{ .strength = 1.38, .density = 1, .fall = 1.65, .streak = 1.23, .slant = 0.72, .ripple = 1.09, .gust = 0.24 },
        },
        .clear, .clearing, .birds, .fair, .fog => null,
    };
}

pub const ripple_max = blk: {
    var most: f32 = 0;
    for (std.enums.values(Phase)) |phase| if (showerBounds(phase)) |bounds| {
        most = @max(most, bounds[1].ripple);
    };
    break :blk most;
};

const Beams = struct { count: f32, brightness: f32, drift: f32, spread: f32 };
const max_beams = 4;
const beam_bounds = [2]Beams{
    .{ .count = 1, .brightness = 0.09, .drift = 0.02, .spread = 7 },
    .{ .count = max_beams + 0.99, .brightness = 0.17, .drift = 0.08, .spread = 14 },
};

// Beams that stand for as long as the hero stays in a location.
pub const Rays = enum {
    sun,
    murk,
    moon,

    const Style = struct { count: f32, spread: f32, light: f32, slant: f32, width: [2]f32, glow: Glow, motes: [3]u8 };

    fn style(r: Rays) Style {
        return switch (r) {
            .sun => .{ .count = 1, .spread = 6, .light = 0.9, .slant = 0.3, .width = .{ 0.4, 1.2 }, .glow = .haze, .motes = mote_tint },
            .murk => .{ .count = 2, .spread = 7, .light = 0.8, .slant = 0.42, .width = .{ 0.6, 2.1 }, .glow = .murk, .motes = .{ 198, 208, 142 } },
            .moon => .{ .count = 2, .spread = 6, .light = 0.59, .slant = 0.38, .width = beam_width, .glow = .moon, .motes = .{ 158, 204, 255 } },
        };
    }

    fn strength(r: Rays, elevation: f32) f32 {
        const day = calc.ease(elevation, 0.12, 0.5);
        return switch (r) {
            .sun => day,
            .murk => std.math.lerp(murk_night, 1, day),
            .moon => 1,
        };
    }
};
const murk_night: f32 = 0.4;
const swamp_fog: f32 = 0.92;
const beam_width = [2]f32{ 0.62, 1.47 };

const Flock = struct { height: f32, flap: f32, crossing: f32, drift: f32 };
const flock_bounds = [2]Flock{
    .{ .height = 6.5, .flap = 9, .crossing = 30, .drift = 0.8 },
    .{ .height = 10, .flap = 15, .crossing = 50, .drift = 3 },
};
const flyer_scale = [2]f32{ 0.38, 0.68 };

fn vary(comptime T: type, bounds: [2]T, seed: u32) T {
    var out: T = undefined;
    inline for (std.meta.fields(T), 0..) |field, i| {
        @field(out, field.name) = std.math.lerp(@field(bounds[0], field.name), @field(bounds[1], field.name), unit(seed +% vary_stride * @as(u32, i + 1)));
    }
    return out;
}

const gust_rate: f32 = 0.35;
const seed_step: u32 = @truncate(calc.seed_mix >> 32);
const spell_ramp: f32 = 6;
const fog_ramp: f32 = 9;
const cloud_build: f32 = 22;
const skip_tries = 16;
const cloud_clear: f32 = 30;
const strike_interval: f32 = 14;
const strike_attack: f32 = 0.016;
const strike_tail: f32 = 0.34;

pub const Lightning = struct {
    direction: V = v(0, 1, 0),
    power: f32 = 0,
};

fn heading(seed: u32) f32 {
    return std.math.tau * unit(seed);
}

fn strikeStart(seed: u32) f32 {
    return 7 + 5 * unit(salted(seed, StrikeSalt.time));
}

const WeatherWindow = struct { start: f32, duration: f32 };
const PreviousRain = struct { phase: Phase, duration: f32, seed: u32, amount: f32 };

pub const Weather = struct {
    phase: Phase = .clear,
    age: f32 = 0,
    duration: f32 = 0,
    seed: u32 = 0,
    anchor: V = v(0, 0, 0),
    sunbeam_anchor: V = v(0, 0, 0),
    rays: ?Rays = null,
    cloud_from: f32 = 0,
    previous_rain: ?PreviousRain = null,
    amount: f32 = 1,
    cycle: ?Cycle = null,

    pub fn clearSkies(seed: u32) Weather {
        return .{ .seed = seed, .duration = spellLength(.clear, seed) };
    }

    pub fn showers(seed: u32) Weather {
        const roll = unit(salted(seed, Salt.initial));
        const phase: Phase = if (roll < 0.52) .light else if (roll < 0.86) .fair else .moderate;
        return .{ .phase = phase, .seed = seed, .duration = spellLength(phase, seed) };
    }

    pub fn cycling(cycle: Cycle, seed: u32) Weather {
        const first = Cast.drawn(cycle, unit(salted(seed, Salt.initial)));
        var w = Weather{ .phase = first.phase, .amount = first.amount, .seed = seed, .cycle = cycle };
        w.duration = w.length();
        return w;
    }

    pub fn forClimate(climate: map_settings.Climate, seed: u32) Weather {
        return switch (climate) {
            .showers => .showers(seed),
            .light_fog => .cycling(.{}, seed),
            .clear, .cave => .clearSkies(seed),
        };
    }

    pub fn forArea(area: *const arena.Arena, seed: u32) Weather {
        return .forClimate(area.climate(), seed);
    }

    fn length(w: Weather) f32 {
        return spellLength(w.phase, w.seed) * if (w.cycle) |cycle| cycle.pace() else 1;
    }

    pub fn title(w: Weather) [:0]const u8 {
        return switch (w.phase) {
            .fog => if (w.amount < 1) "Light fog" else if (w.amount > 1) "Heavy fog" else LocalWeather.fog.label(),
            inline else => |tag| @field(LocalWeather, @tagName(tag)).label(),
        };
    }

    pub fn settle(w: *Weather, pos: V) void {
        w.anchor = pos;
        w.sunbeam_anchor = pos;
        w.age = @min(cloud_build, w.duration / 2);
    }

    pub fn skip(w: *Weather, pos: V) void {
        if (w.duration == 0 or !std.math.isFinite(w.duration)) return;
        const from = w.*;
        for (0..skip_tries) |_| {
            w.advance(w.duration - w.age, pos);
            if (w.phase != from.phase or w.amount != from.amount) break;
        }
        w.settle(pos);
    }

    fn rainfall(w: Weather) ?Shower {
        var s = vary(Shower, showerBounds(w.phase) orelse return null, w.seed);
        const each = @sqrt(w.amount);
        s.strength *= each;
        s.density = @min(1, s.density * each);
        return s;
    }

    fn fairFlockStart(w: Weather) f32 {
        return w.duration * std.math.lerp(0.19, 0.78, unit(salted(w.seed, Salt.flock_start)));
    }

    fn sunbeamWindow(w: Weather) ?WeatherWindow {
        if (w.duration == 0) return null;
        const roll = unit(salted(w.seed, Salt.beam_roll));
        switch (w.phase) {
            .clearing => if (roll >= 0.70) return null,
            .fair => if (roll >= 0.65) return null,
            .clear => {},
            .light, .moderate, .storm, .birds, .fog => return null,
        }
        const duration = @min(w.duration, std.math.lerp(18, 28, unit(salted(w.seed, Salt.beam_duration))));
        return w.placeWindow(duration, 0.2, 0.7, Salt.beam_start);
    }

    fn sunbeams(w: Weather, elevation: f32) ?SunbeamSpell {
        const daylight = calc.ease(elevation, 0.4, 0.7);
        if (daylight == 0) return null;
        const window = w.sunbeamWindow() orelse return null;
        const age = w.age - window.start;
        const opacity = daylight * windowEnvelope(age, window.duration, spell_ramp);
        if (opacity == 0) return null;
        return .{ .age = age, .opacity = opacity, .anchor = if (window.start == 0) w.anchor else w.sunbeam_anchor };
    }

    fn fogWindow(w: Weather) ?WeatherWindow {
        if (w.duration <= 0) return null;
        switch (w.phase) {
            .fog => return .{ .start = 0, .duration = w.duration },
            .clear, .clearing, .fair => {},
            .light, .moderate, .storm, .birds => return null,
        }
        if (w.cycle != null) return null;
        const duration = @min(w.duration * 0.8, std.math.lerp(passing_fog[0], passing_fog[1], unit(salted(w.seed, Salt.fog_duration))));
        return w.placeWindow(duration, 0.12, 0.81, Salt.fog_start);
    }

    fn placeWindow(w: Weather, duration: f32, lo: f32, hi: f32, salt: Salt) WeatherWindow {
        const start = (w.duration - duration) * std.math.lerp(lo, hi, unit(salted(w.seed, salt)));
        return .{ .start = start, .duration = duration };
    }

    pub fn fogCover(w: Weather, phase: f32) f32 {
        if (w.rays == .murk) return swamp_fog * w.amount;
        const window = w.fogWindow() orelse return 0;
        const age = w.age - window.start;
        const opacity = windowEnvelope(age, window.duration, fog_ramp);
        if (opacity == 0) return 0;
        const hour = vision.hourOf(phase);
        const night = @max(1 - calc.ease(hour, 7, 11), calc.ease(hour, 18, 23));
        const dawn = calc.window(hour, 1, 4.5, 6, 9);
        const chance = 0.075 + 0.43 * night + 0.38 * dawn;
        const roll = unit(salted(w.seed, Salt.fog_roll));
        const chosen = w.phase == .fog;
        const chance_fade = if (chosen) 1 else calc.ease(chance - roll, 0, 0.20);
        const coverage = std.math.lerp(@as(f32, if (chosen) 0.74 else 0.36), 0.92, unit(salted(w.seed, Salt.fog_density)));
        return opacity * chance_fade * coverage * w.amount * std.math.lerp(@as(f32, if (chosen) 0.8 else 0.42), 1, @max(night * 0.82, dawn));
    }

    fn next(w: Weather) Cast {
        const roll = unit(w.seed +% seed_step);
        return if (w.cycle) |cycle| .drawn(cycle, roll) else .{ .phase = w.phaseAfter(roll), .amount = w.amount };
    }

    fn phaseAfter(w: Weather, roll: f32) Phase {
        const previous = if (w.previous_rain) |rain| rain.phase else null;
        return switch (w.phase) {
            .light => if (previous != .moderate and roll < 0.46) .moderate else .clearing,
            .moderate => if (previous != .storm and roll < 0.25) .storm else if (roll < 0.73) .light else .clearing,
            .storm => if (roll < 0.67) .moderate else .clearing,
            .clearing => if (roll < 0.34) .birds else .fair,
            .birds => .fair,
            .fair => if (roll < 0.17) .fair else if (roll < 0.28) .moderate else .light,
            .clear, .fog => .clear,
        };
    }

    pub fn advance(w: *Weather, dt: f32, pos: V) void {
        if (w.duration == 0) return;
        var next_age = w.age + dt;
        while (true) {
            if (w.phase == .fair and w.age < w.fairFlockStart() and next_age >= w.fairFlockStart()) w.anchor = pos;
            if (w.sunbeamWindow()) |window| {
                if (w.age < window.start and next_age >= window.start) w.sunbeam_anchor = pos;
            }
            if (next_age < w.duration) {
                w.age = next_age;
                return;
            }
            next_age -= w.duration;
            const following = w.next();
            w.cloud_from = w.cloudCoverAt(w.duration);
            w.previous_rain = if (w.phase.rainy() and following.phase.rainy()) .{ .phase = w.phase, .duration = w.duration, .seed = w.seed, .amount = w.amount } else null;
            w.age = 0;
            w.seed +%= seed_step;
            w.phase = following.phase;
            w.amount = following.amount;
            w.anchor = pos;
            w.duration = w.length();
        }
    }

    fn envelope(w: Weather) f32 {
        return windowEnvelope(w.age, w.duration, spell_ramp);
    }

    fn cloudCoverAt(w: Weather, age: f32) f32 {
        const roll = unit(salted(w.seed, Salt.cloud));
        const target: f32 = switch (w.phase) {
            .light => std.math.lerp(0.15, 0.33, roll),
            .moderate => std.math.lerp(0.43, 0.67, roll),
            .storm => 1,
            .clear, .clearing, .birds, .fair, .fog => 0,
        } * w.amount;
        const duration = if (target > w.cloud_from) cloud_build else cloud_clear;
        return std.math.lerp(w.cloud_from, @min(1, target), calc.ease(age, 0, duration));
    }

    pub fn cloudCover(w: Weather) f32 {
        return w.cloudCoverAt(w.age);
    }

    fn rainRamp(w: Weather) f32 {
        return std.math.lerp(4.5, 11, unit(salted(w.seed, Salt.rain_ramp)));
    }

    fn rainBlend(w: Weather) f32 {
        return calc.ease(w.age, 0, w.rainRamp());
    }

    fn rainStrength(w: Weather, s: Shower, blend: f32) f32 {
        const easing = if (w.next().phase.rainy()) 1 else calc.ease(w.duration - w.age, 0, w.rainRamp());
        return s.strength * blend * easing;
    }

    const OverlappingRain = struct { weather: Weather, shower: Shower, strength: f32 };
    const RainTransition = struct {
        shower: Shower,
        strength: f32,
        blend: f32,
        previous: ?OverlappingRain,
    };

    fn rainTransition(w: Weather) ?RainTransition {
        const shower_now = w.rainfall() orelse return null;
        const blend = w.rainBlend();
        return .{ .shower = shower_now, .strength = w.rainStrength(shower_now, blend), .blend = blend, .previous = w.overlappingRain(blend) };
    }

    fn overlappingRain(w: Weather, blend: f32) ?OverlappingRain {
        const previous = w.previous_rain orelse return null;
        if (blend >= 1) return null;
        const old = Weather{ .phase = previous.phase, .age = previous.duration + w.age, .duration = previous.duration, .seed = previous.seed, .amount = previous.amount };
        const s = old.rainfall() orelse return null;
        return .{ .weather = old, .shower = s, .strength = s.strength * (1 - blend) };
    }

    fn density(w: Weather, s: Shower) f32 {
        const lull = s.gust * (0.5 + 0.5 * @sin(w.age * gust_rate + std.math.tau * unit(salted(w.seed, Salt.gust))));
        return s.density * (1 - lull);
    }

    fn wind(w: Weather, slant: f32) V {
        const seed = salted(w.seed, Salt.wind);
        const turn_period = std.math.lerp(12, 22, unit(seed));
        const cycle = w.age / turn_period;
        const turn_seed = nthSeed(seed, @intFromFloat(cycle));
        const from = heading(turn_seed);
        const to = heading(turn_seed +% seed_step);
        const arc = calc.wrapAngle(to - from);
        const angle = from + arc * calc.ease(cycle - @floor(cycle), 0.58, 1);
        return v(@cos(angle) * slant, 0, @sin(angle) * slant);
    }

    pub fn lightning(w: Weather) Lightning {
        if (w.phase != .storm) return .{};
        const cycle = @floor(w.age / strike_interval);
        const seed = nthSeed(w.seed, @intFromFloat(cycle));
        const t = w.age - (cycle * strike_interval + strikeStart(seed));
        if (t <= 0 or t >= strike_attack + strike_tail) return .{};
        const angle = heading(salted(seed, StrikeSalt.direction));
        const height = std.math.lerp(0.40, 0.95, unit(salted(seed, StrikeSalt.height)));
        const attack = calc.ease(t, 0, strike_attack);
        const fade = 1 - calc.ramp(t, strike_attack, strike_attack + strike_tail);
        const peak = std.math.lerp(0.88, 1.38, unit(salted(seed, StrikeSalt.power)));
        return .{
            .direction = rl.math.vector3Normalize(v(@cos(angle), height, @sin(angle))),
            .power = peak * attack * fade * fade * fade * w.envelope(),
        };
    }

    fn dropSize(w: Weather) f32 {
        return if (w.phase == .storm) 1.15 else tile_size;
    }

    pub const Landing = extern struct { strength: f32 = 0, density: f32 = 0, ripple: f32 = 0 };

    fn landingDensity(w: Weather, s: Shower) f32 {
        const size = w.dropSize();
        return w.density(s) * s.fall / (size * size);
    }

    pub fn landing(w: Weather) Landing {
        const rain = w.rainTransition() orelse return .{};
        const density_ = w.landingDensity(rain.shower);
        if (rain.previous) |old| {
            return .{
                .strength = rain.strength + old.strength,
                .density = std.math.lerp(old.weather.landingDensity(old.shower), density_, rain.blend),
                .ripple = std.math.lerp(old.shower.ripple, rain.shower.ripple, rain.blend),
            };
        }
        return .{ .strength = rain.strength, .density = density_, .ripple = rain.shower.ripple };
    }
};

const transition_time = 2.0;
const Layer = struct {
    sky: Weather = .{},
    weight: f32 = 0,
    acid: f32 = 0,

    fn runsAnother(layer: *const Layer, choice: Choice) bool {
        return layer.weight > 0 and choice.weather == .custom and !std.meta.eql(layer.sky.cycle, choice.cycle);
    }
};
const layer_count = std.enums.values(LocalWeather).len;

pub const Locations = struct {
    night: bool = false,
    basin: f32 = 0,
    layers: std.EnumArray(LocalWeather, Layer) = .initFill(.{}),

    pub fn advanceBasin(zones: *Locations, dt: f32, inside: bool) void {
        zones.basin = calc.fadeToward(zones.basin, inside, dt / transition_time);
    }

    pub fn advance(zones: *Locations, dt: f32, pos: V, map: Weather, target: Choice) void {
        const step = dt / transition_time;
        const replacing = zones.layers.getPtr(target.weather).runsAnother(target);
        var total: f32 = 0;
        for (std.enums.values(LocalWeather)) |kind| {
            if (kind == .map or (kind == target.weather and !replacing)) continue;
            const layer = zones.layers.getPtr(kind);
            if (layer.weight == 0) continue;
            layer.weight = @max(0, layer.weight - step);
            total += layer.weight;
            if (layer.weight > 0) advanceLayer(&layer.sky, dt, pos, kind);
        }
        if (target.weather == .map or replacing) return;
        const layer = zones.layers.getPtr(target.weather);
        const amount = target.strength.amount();
        if (layer.weight == 0) {
            layer.sky = start(target, map.seed +% seed_step, pos);
            if (target.weather.hasStrength()) layer.sky.amount = amount;
        }
        layer.weight = @min(1 - total, layer.weight + step);
        if (target.weather.hasStrength()) layer.sky.amount = calc.approach(layer.sky.amount, amount, step, step);
        advanceLayer(&layer.sky, dt, pos, target.weather);
    }

    pub fn settled(pos: V, map: Weather, target: Choice) Locations {
        var zones = Locations{};
        zones.advance(transition_time, pos, map, target);
        if (target.weather.cycles()) zones.playing(target.weather).settle(pos);
        return zones;
    }

    pub fn playing(zones: *Locations, kind: LocalWeather) *Weather {
        return &zones.layers.getPtr(kind).sky;
    }

    fn start(choice: Choice, seed: u32, pos: V) Weather {
        const phase: Phase = switch (choice.weather) {
            .map => unreachable,
            .clear => return .{},
            .showers => return .showers(seed),
            .custom => return .cycling(choice.cycle, seed),
            .acid_rain => .moderate,
            .moonbeams => return .{ .rays = .moon, .seed = seed },
            .sunbeams => return .{ .rays = .sun, .seed = seed },
            .swamp => return .{ .rays = .murk, .seed = seed },
            inline else => |tag| @field(Phase, @tagName(tag)),
        };
        var w = Weather{ .phase = phase, .duration = spellLength(phase, seed), .seed = seed, .anchor = pos, .sunbeam_anchor = pos };
        if (phase.rainy() or phase == .fog) {
            w.age = cloud_build;
            w.duration = std.math.inf(f32);
        }
        return w;
    }

    fn advanceLayer(w: *Weather, dt: f32, pos: V, kind: LocalWeather) void {
        if (w.rays != null) {
            w.age += dt;
        } else if (kind.cycles() or w.age + dt < w.duration) {
            w.advance(dt, pos);
        } else if (kind != .clear) {
            const amount = w.amount;
            w.* = start(.{ .weather = kind }, w.seed +% seed_step, pos);
            w.amount = amount;
        }
    }

    pub fn mix(zones: *const Locations, map: Weather) Mix {
        var result = Mix{ .basin = zones.basin };
        var remaining: f32 = 1;
        for (zones.layers.values, std.enums.values(LocalWeather)) |layer, kind| {
            if (layer.weight <= 0) continue;
            remaining -= layer.weight;
            result.layers.appendAssumeCapacity(.{ .sky = layer.sky, .weight = layer.weight, .acid = if (kind == .acid_rain) 1 else zones.basin });
        }
        if (remaining > 0) result.layers.appendAssumeCapacity(.{ .sky = map, .weight = remaining, .acid = zones.basin });
        return result;
    }
};

pub const mixed_flyers = layer_count * flyover_slots;

pub const Mix = struct {
    layers: std.BoundedArray(Layer, layer_count) = .{},
    basin: f32 = 0,

    pub fn risingMist(m: *const Mix) f32 {
        var opacity = 0.16 * m.basin;
        for (m.layers.constSlice()) |layer| {
            if (layer.acid > 0) opacity += 0.105 * layer.acid * layer.weight * layer.sky.landing().strength;
        }
        return opacity;
    }

    pub fn cloudCover(m: *const Mix) f32 {
        var value: f32 = 0;
        for (m.layers.constSlice()) |layer| value += layer.weight * layer.sky.cloudCover();
        return value;
    }

    pub fn fogCover(m: *const Mix, phase: f32) f32 {
        var value: f32 = 0;
        for (m.layers.constSlice()) |layer| value += layer.weight * layer.sky.fogCover(phase);
        return value;
    }

    pub fn standing(m: *const Mix, rays: Rays) f32 {
        var value: f32 = 0;
        for (m.layers.constSlice()) |layer| if (layer.sky.rays == rays) {
            value += layer.weight;
        };
        return value;
    }

    pub fn lightning(m: *const Mix) Lightning {
        var peak = Lightning{};
        for (m.layers.constSlice()) |layer| {
            var flash = layer.sky.lightning();
            flash.power *= layer.weight;
            if (flash.power > peak.power) peak = flash;
        }
        return peak;
    }

    pub fn landing(m: *const Mix) Weather.Landing {
        var result = Weather.Landing{};
        var wet: f32 = 0;
        for (m.layers.constSlice()) |layer| {
            const rain = layer.sky.landing();
            if (rain.strength <= 0) continue;
            wet += layer.weight;
            result.strength += layer.weight * rain.strength;
            result.density = std.math.lerp(result.density, rain.density, layer.weight / wet);
            result.ripple = std.math.lerp(result.ripple, rain.ripple, layer.weight / wet);
        }
        return result;
    }

    pub fn flyers(m: *const Mix) [mixed_flyers]?BirdPose {
        var poses: [mixed_flyers]?BirdPose = @splat(null);
        var i: usize = 0;
        for (m.layers.constSlice()) |layer| {
            for (flyover(layer.sky)) |maybe| {
                var pose = maybe orelse continue;
                pose.opacity *= layer.weight;
                poses[i] = pose;
                i += 1;
            }
        }
        return poses;
    }
};

fn windowEnvelope(age: f32, duration: f32, ramp: f32) f32 {
    return calc.ease(@min(age, duration - age), 0, ramp);
}

pub fn diamond(point: V, right: V, up: V, half_width: f32, half_height: f32, color: rl.Color) void {
    paper.colorVertex(paper.along(point, right, -half_width), color);
    paper.colorVertex(paper.along(point, up, -half_height), color);
    paper.colorVertex(paper.along(point, right, half_width), color);
    paper.colorVertex(paper.along(point, up, half_height), color);
}

fn unit(seed: u32) f32 {
    var h = (seed ^ (seed >> 16)) *% 0x21f0aaad;
    h = (h ^ (h >> 15)) *% 0x735a2d97;
    return @as(f32, @floatFromInt((h ^ (h >> 15)) >> 8)) / 16777216;
}

fn nthSeed(seed: u32, n: u32) u32 {
    return seed +% n *% seed_step;
}

fn tint(rgb: [3]u8, alpha: f32) rl.Color {
    return .{ .r = rgb[0], .g = rgb[1], .b = rgb[2], .a = @intFromFloat(alpha) };
}

const RainColors = struct {
    streak: rl.Color,
    splash: rl.Color,

    fn at(acid: f32) RainColors {
        return .{
            .streak = rl.colorLerp(.init(174, 194, 202, 76), .init(156, 230, 65, 117), acid),
            .splash = rl.colorLerp(.init(183, 204, 212, 48), .init(196, 239, 91, 92), acid),
        };
    }
};
const mote_tint = [3]u8{ 255, 228, 170 };

const fall_end: f32 = 0.6;
const splash_seconds: f32 = 0.14;
const drop_fade_in: f32 = 0.08;
const density_feather: f32 = 0.05;
const tile_size: f32 = 2;
const rain_reach: f32 = 14;

const TileDrop = struct {
    clock: f32,
    event: u32,
    presence: f32,

    fn at(w: Weather, s: Shower, density: f32, cx: i32, cz: i32) TileDrop {
        const tile = w.seed +% (@as(u32, @bitCast(cx)) *% 73856093) +% (@as(u32, @bitCast(cz)) *% 19349663);
        const clock = w.age * s.fall + unit(tile);
        const event = nthSeed(tile, @intFromFloat(clock));
        return .{ .clock = clock, .event = event, .presence = calc.ease(density - unit(salted(event, DropSalt.presence)), 0, density_feather) };
    }
};

fn splashOpacity(progress: f32) f32 {
    return calc.window(progress, 0, 0.16, 0.36, 1);
}

fn splashPoint(landing: V, direction: V, progress: f32, reach: f32, peak: f32) V {
    const height = peak * calc.parabola(progress);
    return paper.along(landing, direction, progress * reach).add(v(0, height, 0));
}

fn drawSplash(landing: V, event: u32, progress: f32, right: V, up: V, color: rl.Color) void {
    const angle = heading(salted(event, DropSalt.splash));
    const direction = v(@cos(angle), 0, @sin(angle));
    const points = [_]V{
        splashPoint(landing, direction, progress, 0.12, 0.08),
        splashPoint(landing, direction.negate(), progress, 0.09, 0.055),
    };
    const width = 0.023 * (1 - 0.40 * progress);
    for (points, [_]f32{ 1, 0.72 }) |point, size| {
        const x = width * size;
        diamond(point, right, up, x, x * 1.35, color);
    }
}

fn shower(w: Weather, s: Shower, strength: f32, colors: RainColors, eye: V, camera: rl.Camera3D, flash: f32, fog: *const vision.Vision, fade: ?*const vision.TerrainFade, area: *arena.Arena) void {
    const ground = area.groundMap();
    const view = render_target.cameraBasis(camera);
    const right = view.right;
    const size = w.dropSize();
    const reach: i32 = @intFromFloat(@ceil(rain_reach / size));
    const span: usize = @intCast(2 * reach + 1);
    const col: i32 = @intFromFloat(@floor(eye.x / size));
    const row: i32 = @intFromFloat(@floor(eye.z / size));
    const density = w.density(s);
    const wind = w.wind(s.slant);
    const rise = v(-wind.x, 1, -wind.z);
    const glimmer = 1 + 0.38 * flash;
    const floor = ground.floor();
    gl.rlBegin(gl.rl_quads);
    defer gl.rlEnd();
    for (0..span) |j| for (0..span) |i| {
        const cx = col + @as(i32, @intCast(i)) - reach;
        const cz = row + @as(i32, @intCast(j)) - reach;
        const drop = TileDrop.at(w, s, density, cx, cz);
        const clock = drop.clock;
        const event = drop.event;
        const presence = drop.presence;
        if (presence == 0) continue;
        const t = clock - @floor(clock);
        const splashing = t >= fall_end;
        const progress = (t - fall_end) / (s.fall * splash_seconds);
        const envelope = if (splashing) splashOpacity(progress) else calc.ease(t, 0, drop_fade_in);
        if (envelope == 0) continue;
        const x = size * (@as(f32, @floatFromInt(cx)) + unit(salted(event, DropSalt.x)));
        const z = size * (@as(f32, @floatFromInt(cz)) + unit(salted(event, DropSalt.z)));
        const contained = floor.edgeFade(x, z);
        if (contained == 0) continue;
        const opacity = strength * presence * envelope * contained * fog.groundRenderOpacity(v(x, 0, z), fade);
        var drop_color = if (splashing) colors.splash else colors.streak;
        const alpha = @as(f32, @floatFromInt(drop_color.a)) * opacity * glimmer;
        if (alpha < 1) continue;
        drop_color.a = @intFromFloat(@min(alpha, 255));
        const landing = v(x, ground.surfaceY(x, z) + 0.018, z);
        if (splashing) {
            drawSplash(landing, event, progress, right, view.up, drop_color);
            continue;
        }
        const color = fx.particleColor(drop_color, 1 - t / fall_end);
        if (color.a == 0) continue;
        const height = (fall_end - t) * 7;
        const length = s.streak + 0.20 * unit(salted(event, DropSalt.length));
        const head = paper.along(landing, rise, height);
        const tail = paper.along(head, rise, length);
        gl.rlColor4ub(color.r, color.g, color.b, color.a);
        gl.rlVertex3f(head.x - 0.025 * right.x, head.y, head.z - 0.025 * right.z);
        gl.rlVertex3f(head.x + 0.025 * right.x, head.y, head.z + 0.025 * right.z);
        gl.rlColor4ub(color.r, color.g, color.b, color.a / 4);
        gl.rlVertex3f(tail.x + 0.015 * right.x, tail.y, tail.z + 0.015 * right.z);
        gl.rlVertex3f(tail.x - 0.015 * right.x, tail.y, tail.z - 0.015 * right.z);
    };
}

fn dodge(light: f32) f32 {
    return light / (1 - light);
}

// Sunbeams brighten what they cross. Moonlight and haze glow over it.
pub const Glow = enum { sun, moon, haze, murk };

fn beamTint(light: f32, glow: Glow) rl.Color {
    return calc.opaqueColor(switch (glow) {
        .sun => v(dodge(light), dodge(light * 0.82), dodge(light * 0.58)),
        .moon => v(light * 0.44, light * 0.72, light),
        .haze => v(light, light * 0.84, light * 0.52),
        .murk => v(light * 0.80, light, light * 0.46),
    });
}

const SunbeamSpell = struct { age: f32, opacity: f32, anchor: V, rays: ?Rays = null };

pub const Beam = struct {
    foot: V,
    axis: V,
    width: f32,

    fn widthAt(b: Beam, height: f32) f32 {
        return b.width * (1 - 0.055 * height);
    }

    fn draw(b: Beam, right: V, light: f32, glow: Glow) void {
        const levels = [_]f32{ 0, 1.6, 8 };
        const core = beamTint(light, glow);
        var points: [levels.len][3]V = undefined;
        for (levels, &points) |height, *row| {
            const center = paper.along(b.foot, b.axis, height);
            const width = b.widthAt(height);
            row.* = .{ paper.along(center, right, -width), center, paper.along(center, right, width) };
        }
        for (0..levels.len - 1) |band| for (0..2) |half| {
            for ([_][2]usize{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 0, 1 } }) |corner| {
                const lane = half + corner[0];
                const level = band + corner[1];
                paper.colorVertex(points[level][lane], if (lane == 1 and level == 1) core else .black);
            }
        };
    }

    fn mote(b: Beam, age: f32, seed: u32) struct { pos: V, size: f32, opacity: f32 } {
        const pace = std.math.lerp(0.11, 0.19, unit(salted(seed, MoteSalt.pace)));
        const life = @mod(age * pace + unit(salted(seed, MoteSalt.offset)), 1);
        const height = 0.18 + 4.6 * life;
        const center = paper.along(b.foot, b.axis, height);
        const angle = heading(salted(seed, MoteSalt.angle)) + age * 0.42;
        const radius = b.widthAt(height) * 0.8 * @sqrt(unit(salted(seed, MoteSalt.radius)));
        const scale = unit(salted(seed, MoteSalt.size));
        return .{
            .pos = v(center.x + @cos(angle) * radius, center.y, center.z + @sin(angle) * radius),
            .size = std.math.lerp(0.005, 0.034, scale * scale),
            .opacity = calc.ease(life, 0, 0.12) * (1 - calc.ease(life, 0.68, 1)),
        };
    }
};

pub const Shaft = struct { beam: Beam, light: f32 };

pub fn drawShafts(shafts: []const Shaft, right: V, glow: Glow) void {
    if (shafts.len == 0) return;
    gl.rlSetBlendFactors(if (glow == .sun) gl.rl_dst_color else gl.rl_one, gl.rl_one, gl.rl_func_add);
    rl.beginBlendMode(.custom);
    gl.rlBegin(gl.rl_quads);
    for (shafts) |shaft| shaft.beam.draw(right, shaft.light, glow);
    gl.rlEnd();
    rl.endBlendMode();
}

fn beams(spell: SunbeamSpell, seed: u32, sun: V, camera: rl.Camera3D, fog: *const vision.Vision, fade: ?*const vision.TerrainFade, area: *arena.Arena) void {
    var b = vary(Beams, beam_bounds, seed);
    const style = if (spell.rays) |rays| rays.style() else Rays.Style{ .count = b.count, .spread = b.spread, .light = 1, .slant = 0.18, .width = beam_width, .glow = .sun, .motes = mote_tint };
    b.brightness *= style.light;
    const view = render_target.cameraBasis(camera);
    const ground = area.groundMap();
    const axis = rl.math.vector3Normalize(v(sun.x * style.slant, sun.y, sun.z * style.slant));
    var shown: std.BoundedArray(struct { beam: Beam, opacity: f32, seed: u32 }, max_beams) = .{};
    for (0..@min(max_beams, @as(usize, @intFromFloat(style.count)))) |i| {
        const n = salted(seed, Salt.beams) +% @as(u32, @intCast(i)) *% beam_stride;
        const x = spell.anchor.x + (unit(salted(n, BeamSalt.x)) - 0.5) * style.spread + b.drift * (if (spell.rays != null) 1.3 * @sin(spell.age * 0.16) else spell.age);
        const z = spell.anchor.z + (unit(salted(n, BeamSalt.z)) - 0.5) * 9;
        const contained = ground.floor().edgeFade(x, z);
        if (contained == 0) continue;
        const foot = v(x, ground.surfaceY(x, z), z);
        const visible = spell.opacity * contained * fog.groundRenderOpacity(foot, fade);
        if (visible == 0) continue;
        const beam = Beam{ .foot = foot, .axis = axis, .width = std.math.lerp(style.width[0], style.width[1], unit(salted(n, BeamSalt.width))) };
        shown.appendAssumeCapacity(.{ .beam = beam, .opacity = visible, .seed = n });
    }
    if (shown.len == 0) return;

    var shafts = std.BoundedArray(Shaft, max_beams){};
    for (shown.constSlice()) |ray| shafts.appendAssumeCapacity(.{ .beam = ray.beam, .light = b.brightness * ray.opacity });
    drawShafts(shafts.constSlice(), view.right, style.glow);

    gl.rlBegin(gl.rl_quads);
    defer gl.rlEnd();
    for (shown.constSlice()) |ray| {
        for (0..10) |j| {
            const mote = ray.beam.mote(spell.age, nthSeed(ray.seed, @intCast(j + 1)));
            const opacity = 78 * mote.opacity * @min(ray.opacity, spell.opacity * fog.groundRenderOpacity(mote.pos, fade));
            if (opacity < 1) continue;
            diamond(mote.pos, view.right, view.up, mote.size, mote.size, tint(style.motes, opacity));
        }
    }
}

pub fn flyover(weather: Weather) [flyover_slots]?BirdPose {
    var poses: [flyover_slots]?BirdPose = @splat(null);
    var w = weather;
    switch (w.phase) {
        .birds => {},
        .fair => {
            w.age -= w.fairFlockStart();
            if (w.age < 0 or unit(salted(w.seed, Salt.fair_flock)) >= 0.25) return poses;
            w.duration = spellLength(.birds, w.seed);
            if (w.age >= w.duration) return poses;
        },
        .clear, .light, .moderate, .storm, .clearing, .fog => return poses,
    }
    const t = w.age / w.duration;
    const opacity = calc.ramp(@min(w.age, w.duration - w.age), 0, bird.fade_time);
    const f = vary(Flock, flock_bounds, w.seed);
    const direction: f32 = if (unit(salted(w.seed, Salt.flock_direction)) < 0.5) -1 else 1;
    const count = 1 + @as(usize, @intFromFloat(flyover_slots * unit(salted(w.seed, Salt.flock_count))));
    for (0..count) |i| {
        const n: f32 = @floatFromInt(i);
        const x = w.anchor.x + direction * (f.crossing * (t - 0.5) - 0.67 * n);
        const height = f.height + 0.2 * n;
        const z = w.anchor.z + height * 0.9 - 3.4 + f.drift * t + 0.48 * n;
        const y = w.anchor.y + height;
        const slot: u32 = @intCast(i);
        poses[i] = .{
            .pos = v(x, y, z),
            .yaw = std.math.atan2(direction * f.crossing, f.drift),
            .scale = std.math.lerp(flyer_scale[0], flyer_scale[1], unit(salted(w.seed, Salt.flock_scale) +% slot)),
            .shade = bird.brightness(unit(salted(w.seed, Salt.flock_shade) +% slot)),
            .spread = 1,
            .flap = @sin(w.age * f.flap + n) * @max(0, @sin(w.age * f.flap * 0.14 + n)),
            .opacity = opacity,
        };
    }
    return poses;
}

fn standingRays(rays: Rays, w: Weather, weight: f32, pos: V, sun: V, camera: rl.Camera3D, fog: *const vision.Vision, fade: ?*const vision.TerrainFade, area: *arena.Arena) void {
    const spacing = 7.0;
    const x0: i32 = @intFromFloat(@round(pos.x / spacing));
    const z0: i32 = @intFromFloat(@round(pos.z / spacing));
    for (0..3) |i| for (0..3) |j| {
        const x = x0 + @as(i32, @intCast(i)) - 1;
        const z = z0 + @as(i32, @intCast(j)) - 1;
        const anchor = v(@as(f32, @floatFromInt(x)) * spacing, 0, @as(f32, @floatFromInt(z)) * spacing);
        const opacity = weight * (1 - calc.ease(calc.distSquaredXZ(anchor, pos), 16, 100));
        if (opacity <= 0) continue;
        const seed = nthSeed(w.seed, @bitCast(x + z * 257));
        beams(.{ .anchor = anchor, .age = w.age, .opacity = opacity, .rays = rays }, seed, sun, camera, fog, fade, area);
    };
}

pub fn draw(sky: *const Mix, pos: V, camera: rl.Camera3D, flash: f32, fog: *const vision.Vision, fade: ?*const vision.TerrainFade, sun: V, elevation: f32, area: *arena.Arena) void {
    for (sky.layers.constSlice()) |layer| {
        const w = layer.sky;
        if (w.rays) |rays| {
            const strength = layer.weight * w.amount * rays.strength(elevation);
            if (strength > 0) paper.translucentColor(standingRays, .{ rays, w, strength, pos, sun, camera, fog, fade, area });
        } else if (w.rainTransition()) |rain| {
            const colors = RainColors.at(layer.acid);
            if (rain.previous) |old| {
                paper.translucentColor(shower, .{ old.weather, old.shower, old.strength * layer.weight, colors, pos, camera, flash, fog, fade, area });
            }
            if (rain.strength > 0) paper.translucentColor(shower, .{ w, rain.shower, rain.strength * layer.weight, colors, pos, camera, flash, fog, fade, area });
        } else if (w.sunbeams(elevation)) |spell| {
            var faded = spell;
            faded.opacity *= layer.weight;
            paper.translucentColor(beams, .{ faded, w.seed, sun, camera, fog, fade, area });
        }
    }
}

test "acid rain changes only the rain colors and adds a hint of rising mist" {
    const pos = v(0, 0, 0);
    const base = Weather.clearSkies(42);
    var local = Locations{};
    local.advance(transition_time, pos, base, .{ .weather = .moderate });
    const plain = local.mix(base);
    try std.testing.expectEqual(@as(f32, 0), plain.risingMist());
    local.advance(transition_time, pos, base, .{ .weather = .acid_rain });
    const acid = local.mix(base);
    try std.testing.expectEqual(plain.landing(), acid.landing());
    try std.testing.expectEqual(plain.cloudCover(), acid.cloudCover());
    try std.testing.expect(acid.risingMist() > 0 and acid.risingMist() < 0.12);
    const colors = RainColors.at(acid.layers.constSlice()[0].acid);
    try std.testing.expect(colors.streak.g > colors.streak.r and colors.splash.g > colors.splash.r);
    try std.testing.expect(colors.streak.b < RainColors.at(0).streak.b);
    local.advance(transition_time / 2, pos, base, .{ .weather = .clear });
    try std.testing.expectApproxEqAbs(acid.risingMist() / 2, local.mix(base).risingMist(), 0.001);
    local.advance(transition_time / 2, pos, base, .{ .weather = .clear });
    try std.testing.expectEqual(@as(f32, 0), local.mix(base).risingMist());
}

test "Murkwater Basin keeps dry spells misty and turns passing rain green without changing the cycle" {
    var local = Locations{};
    const dry = Weather.clearSkies(19);
    const rain = Weather{ .phase = .storm, .age = 20, .duration = 60, .seed = 19 };
    local.advanceBasin(transition_time / 2, true);
    const half = local.mix(dry).risingMist();
    try std.testing.expectEqual(@as(f32, 0.5), local.mix(rain).layers.constSlice()[0].acid);
    local.advanceBasin(transition_time / 2, true);
    try std.testing.expect(half > 0 and local.mix(dry).risingMist() == 2 * half);
    try std.testing.expectEqual(@as(f32, 0), local.mix(dry).landing().strength);
    try std.testing.expectEqual(rain.landing(), local.mix(rain).landing());
    try std.testing.expect(local.mix(rain).risingMist() > 2 * half);
    local.advanceBasin(transition_time / 2, false);
    try std.testing.expectEqual(half, local.mix(dry).risingMist());
    local.advanceBasin(transition_time / 2, false);
    try std.testing.expectEqual(@as(f32, 0), local.mix(rain).risingMist());
}

test "moonbeams replace day rain gradually and keep a cool tint" {
    const base = Weather.clearSkies(45);
    var local = Locations{};
    const pos = v(0, 0, 0);
    local.advance(transition_time, pos, base, .{ .weather = .light });
    const rain = local.mix(base).landing().strength;
    try std.testing.expect(rain > 0 and rain <= showerBounds(.light).?[1].strength);
    local.advance(transition_time / 2, pos, base, .{ .weather = .moonbeams });
    try std.testing.expectApproxEqAbs(rain / 2, local.mix(base).landing().strength, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), local.layers.get(.moonbeams).weight, 0.001);
    local.advance(transition_time / 2, pos, base, .{ .weather = .moonbeams });
    try std.testing.expect(local.layers.get(.moonbeams).sky.rays == .moon);
    try std.testing.expectEqual(@as(f32, 0), local.mix(base).landing().strength);
    const core = beamTint(0.18, .moon);
    try std.testing.expect(core.b > core.g and core.g > core.r);
}

test "sunbeams need daylight while swamp murk keeps its fog and a weaker glow at night" {
    const pos = v(0, 0, 0);
    const base = Weather{};
    const noon = vision.sunElevation(vision.noon);
    const midnight = vision.sunElevation(vision.midnight);
    try std.testing.expectEqual(@as(f32, 0), Rays.sun.strength(midnight));
    try std.testing.expect(Rays.murk.strength(midnight) > 0 and Rays.murk.strength(midnight) < Rays.murk.strength(noon));
    var local = Locations{};
    local.advance(transition_time / 2, pos, base, .{ .weather = .swamp });
    const half = local.mix(base);
    local.advance(transition_time / 2, pos, base, .{ .weather = .swamp });
    const full = local.mix(base);
    try std.testing.expectApproxEqAbs(full.fogCover(vision.noon) / 2, half.fogCover(vision.noon), 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 1), full.standing(.murk), 1e-6);
    try std.testing.expectEqual(full.fogCover(vision.noon), full.fogCover(vision.midnight));
    local.advance(transition_time, pos, base, .{ .weather = .sunbeams });
    const sunny = local.mix(base);
    try std.testing.expectEqual(@as(f32, 0), sunny.standing(.murk));
    try std.testing.expectEqual(@as(f32, 0), sunny.fogCover(vision.noon));
    try std.testing.expectApproxEqAbs(@as(f32, 1), sunny.standing(.sun), 1e-6);
    const core = beamTint(0.18, .murk);
    try std.testing.expect(core.g > core.r and core.r > core.b);
}

test "location weather fades inside the polygon and releases back to the moving map cycle" {
    var map = try map_format.parse(
        \\version: 9
        \\at: location 0 0 w=8 d=8 weather=storm path=-1,-1:1,-1:-1,1
        \\at: location -2 -2 w=1 d=1 weather=clear
        \\at: location -2 -2 w=2 d=2 light=15
    );
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const pos = v(-1, 0, -1);
    try std.testing.expectEqual(LocalWeather.storm, area.weatherAt(pos, false).weather);
    try std.testing.expectEqual(LocalWeather.clear, area.weatherAt(v(-2, 0, -2), false).weather);
    try std.testing.expectEqual(LocalWeather.map, area.weatherAt(v(2, 0, 2), false).weather);
    map.options = .{ .weather = .fog, .night_weather = .moonbeams };
    area.setMapSettings(&map);
    try std.testing.expectEqual(LocalWeather.fog, area.weatherAt(v(2, 0, 2), false).weather);
    try std.testing.expectEqual(LocalWeather.storm, area.weatherAt(pos, false).weather);
    try std.testing.expectEqual(LocalWeather.moonbeams, area.weatherAt(pos, true).weather);
    map.climate = .cave;
    area.setMapSettings(&map);
    try std.testing.expectEqual(LocalWeather.map, area.weatherAt(pos, true).weather);
    map.climate = .clear;
    map.options = .{};
    area.setMapSettings(&map);
    var base = Weather.clearSkies(19);
    var local = Locations{};
    local.advance(transition_time / 2, pos, base, area.weatherAt(pos, false));
    const half = local.mix(base);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), half.cloudCover(), 0.001);
    local.advance(transition_time / 2, pos, base, .{ .weather = .storm });
    const full = local.mix(base);
    try std.testing.expect(full.landing().strength > 0);
    try std.testing.expectApproxEqAbs(full.landing().strength / 2, half.landing().strength, 0.001);
    local.advance(180, pos, base, .{ .weather = .storm });
    try std.testing.expectEqual(@as(f32, 1), local.mix(base).cloudCover());
    base = .{ .phase = .moderate, .age = 25, .duration = 100, .seed = 31 };
    local.advance(transition_time, pos, base, .{ .weather = .clear });
    try std.testing.expectEqual(@as(f32, 0), local.mix(base).landing().strength);
    local.advance(transition_time / 2, pos, base, .{ .weather = .map });
    try std.testing.expectApproxEqAbs(base.landing().strength / 2, local.mix(base).landing().strength, 0.001);
    local.advance(transition_time / 2, pos, base, .{ .weather = .map });
    try std.testing.expectEqual(base.landing(), local.mix(base).landing());
    local.advance(transition_time, pos, base, .{ .weather = .fog });
    try std.testing.expect(local.mix(base).fogCover(vision.midnight) > 0);
    for (std.enums.values(LocalWeather)) |kind| {
        local.advance(transition_time, pos, base, .{ .weather = kind });
        const sky = local.mix(base);
        try std.testing.expect(std.math.isFinite(sky.cloudCover() + sky.fogCover(vision.midnight) + sky.lightning().power + sky.landing().strength));
        _ = sky.flyers();
    }
}

test "skipping into an active sunbeam window anchors it at the current preview position" {
    const base = Weather.clearSkies(0x5eed);
    var zones = Locations.settled(calc.zero, base, .{ .weather = .custom, .cycle = .{ .shares = .{ .fair = 100, .fog = 33 }, .length = 25 } });
    const sky = zones.playing(.custom);
    sky.skip(calc.zero);
    sky.skip(calc.zero);
    const pos = v(80, 0, 70);
    sky.skip(pos);
    try std.testing.expectEqual(pos, (sky.sunbeams(1) orelse return error.MissingBeams).anchor);
}

test "clear skies schedule sunbeams that fade with the spell and the daylight" {
    var w = Weather.clearSkies(97);
    const first = w.sunbeamWindow().?;
    const anchor = v(2, 0, 3);
    const later = v(8, 0, 9);
    try std.testing.expect(w.sunbeams(1) == null);
    w.advance(first.start + spell_ramp / 2, anchor);
    const rising = w.sunbeams(1).?;
    try std.testing.expectEqual(anchor, rising.anchor);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), rising.opacity, 1e-5);
    w.advance(first.duration / 2 - rising.age, later);
    try std.testing.expectEqual(anchor, w.sunbeams(1).?.anchor);
    try std.testing.expectEqual(@as(f32, 1), w.sunbeams(1).?.opacity);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), w.sunbeams(0.55).?.opacity, 1e-5);
    try std.testing.expect(w.sunbeams(vision.sunElevation(vision.midnight)) == null);
    try std.testing.expect(w.sunbeams(vision.sunElevation(vision.dusk)) == null);
    w.advance(first.duration / 2 - spell_ramp / 2, later);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), w.sunbeams(1).?.opacity, 1e-5);
    w.advance(spell_ramp, later);
    try std.testing.expect(w.sunbeams(1) == null);
    w.advance(w.duration - w.age, later);
    try std.testing.expectEqual(Phase.clear, w.phase);
    try std.testing.expect(first.start != w.sunbeamWindow().?.start);
}

test "fair spells can have sunbeams while rain stays free of them" {
    var spells: usize = 0;
    for (0..256) |i| {
        const seed = @as(u32, @intCast(i)) *% seed_step;
        var w = Weather{ .phase = .fair, .duration = spellLength(.fair, seed), .seed = seed };
        const window = w.sunbeamWindow() orelse continue;
        w.advance(window.start + window.duration / 2, w.anchor);
        try std.testing.expect(w.sunbeams(1) != null);
        for ([_]Phase{ .light, .moderate, .storm, .birds }) |phase| {
            w.phase = phase;
            try std.testing.expect(w.sunbeams(1) == null);
        }
        spells += 1;
    }
    try std.testing.expect(spells > 128 and spells < 204);
}

test "sunbeam motes rise and fade before restarting" {
    const beam = Beam{ .foot = v(2, 3, 4), .axis = v(0, 1, 0), .width = 0.6 };
    const seed = 27;
    const pace = std.math.lerp(0.11, 0.19, unit(salted(seed, MoteSalt.pace)));
    const wrap = (1 - unit(salted(seed, MoteSalt.offset))) / pace;
    const before = beam.mote(wrap - 0.02, seed);
    const after = beam.mote(wrap + 0.02, seed);
    const rising = beam.mote(wrap + 0.5 / pace, seed);
    try std.testing.expect(before.pos.y > rising.pos.y and rising.pos.y > after.pos.y);
    try std.testing.expect(before.opacity < 0.01 and after.opacity < 0.01);
    try std.testing.expectEqual(@as(f32, 1), rising.opacity);
    try std.testing.expect(calc.distSquaredXZ(beam.foot, rising.pos) < beam.width * beam.width);
    var smallest: f32 = std.math.inf(f32);
    var largest: f32 = 0;
    for (0..64) |i| {
        const size = beam.mote(1, @intCast(i)).size;
        smallest = @min(size, smallest);
        largest = @max(size, largest);
    }
    try std.testing.expect(largest > 5 * smallest);
}

test "seeded showers build and ease along different routes with scattered flocks" {
    var w = Weather.showers(13);
    var moderate: usize = 0;
    var light: usize = 0;
    var storms: usize = 0;
    var easing: usize = 0;
    var flocks: usize = 0;
    var no_flock: usize = 0;
    var eastbound: usize = 0;
    for (0..500) |_| {
        const previous = w.phase;
        w.advance(w.duration - w.age, v(1, 2, 3));
        try std.testing.expectEqual(v(1, 2, 3), w.anchor);
        if (w.phase == .moderate) moderate += 1;
        if (w.phase == .light) light += 1;
        if ((previous == .storm and w.phase == .moderate) or (previous == .moderate and w.phase == .light)) easing += 1;
        if (w.phase == .storm) {
            storms += 1;
            try std.testing.expectEqual(Phase.moderate, previous);
        }
        if (previous == .clearing) {
            if (w.phase == .birds) flocks += 1 else no_flock += 1;
        }
        if (w.phase == .birds) {
            try std.testing.expectEqual(Phase.clearing, previous);
            if (flyover(w)[0].?.yaw > 0) eastbound += 1;
        }
        if (w.phase == .clearing) try std.testing.expect(previous.rainy());
        w.advance(w.duration / 2, w.anchor);
        const landing = w.landing();
        try std.testing.expectEqual(w.phase.rainy(), landing.strength > 0);
        try std.testing.expect(landing.density >= 0);
    }
    try std.testing.expect(moderate > 0 and moderate < light);
    try std.testing.expect(storms > 0 and storms < moderate);
    try std.testing.expect(easing > 0 and flocks > 0 and no_flock > flocks);
    try std.testing.expect(eastbound > 0 and eastbound < flocks);
}

test "overcast builds through stronger rain and fades after the storm" {
    var w = Weather{ .phase = .moderate, .age = 59, .duration = 60, .seed = 66 };
    const moderate = w.cloudCover();
    const pos = v(0, 0, 0);
    w.advance(1, pos);
    try std.testing.expectEqual(Phase.storm, w.phase);
    try std.testing.expectEqual(moderate, w.cloudCover());
    w.advance(5, pos);
    try std.testing.expect(w.cloudCover() > moderate and w.cloudCover() < moderate + 0.1);
    w.advance(cloud_build - 5, pos);
    try std.testing.expectEqual(@as(f32, 1), w.cloudCover());
    w.advance(w.duration - w.age, pos);
    try std.testing.expectEqual(Phase.clearing, w.phase);
    try std.testing.expectEqual(@as(f32, 1), w.cloudCover());
    w.advance(cloud_clear / 2, pos);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), w.cloudCover(), 1e-5);
    w.advance(cloud_clear / 2, pos);
    try std.testing.expectEqual(@as(f32, 0), w.cloudCover());
}

test "rain strength and landings are continuous while a storm builds and clears" {
    const pos = v(0, 0, 0);
    var w = Weather{ .phase = .moderate, .age = 59.99, .duration = 60, .seed = 66 };
    const before = w.landing();
    w.advance(w.duration - w.age, pos);
    try std.testing.expectEqual(Phase.storm, w.phase);
    const arrival = w.landing();
    try std.testing.expectApproxEqAbs(before.strength, arrival.strength, 1e-6);
    try std.testing.expectApproxEqAbs(before.density, arrival.density, 0.001);
    try std.testing.expectEqual(before.ripple, arrival.ripple);
    w.advance(w.rainRamp() / 2, pos);
    const middle = w.landing();
    w.advance(w.rainRamp() / 2, pos);
    const full = w.landing();
    try std.testing.expectApproxEqAbs((arrival.strength + full.strength) / 2, middle.strength, 1e-6);
    try std.testing.expect(full.strength > arrival.strength and full.density > arrival.density);
    w.advance(w.duration - w.rainRamp() / 2 - w.age, pos);
    try std.testing.expectApproxEqAbs(full.strength / 2, w.landing().strength, 1e-5);
    w.advance(w.duration - w.age, pos);
    try std.testing.expectEqual(Phase.clearing, w.phase);
    try std.testing.expectEqual(@as(f32, 0), w.landing().strength);
}

test "fog windows vary in time and density and favor dawn and night" {
    const dawn = vision.phaseAtHour(5);
    const night = vision.midnight;
    const day = vision.noon;
    var at_dawn: usize = 0;
    var at_night: usize = 0;
    var by_day: usize = 0;
    var shortest: f32 = std.math.inf(f32);
    var longest: f32 = 0;
    var earliest: f32 = std.math.inf(f32);
    var latest: f32 = 0;
    var strongest: f32 = 0;
    var weakest: f32 = 1;
    for (0..256) |i| {
        const seed = @as(u32, @intCast(i)) *% seed_step;
        var w = Weather.clearSkies(seed);
        const window = w.fogWindow().?;
        shortest = @min(shortest, window.duration);
        longest = @max(longest, window.duration);
        earliest = @min(earliest, window.start);
        latest = @max(latest, window.start);
        w.advance(window.start + window.duration / 2, v(0, 0, 0));
        const cover = w.fogCover(dawn);
        if (cover > 0) {
            at_dawn += 1;
            strongest = @max(strongest, cover);
            weakest = @min(weakest, cover);
        }
        if (w.fogCover(night) > 0) at_night += 1;
        if (w.fogCover(day) > 0) by_day += 1;
        try std.testing.expect(cover >= w.fogCover(night) and w.fogCover(night) >= w.fogCover(day));
        try std.testing.expectEqual(@as(f32, 0), w.landing().strength);
    }
    try std.testing.expect(by_day > 0 and at_night > 3 * by_day and at_dawn > at_night);
    try std.testing.expect(longest - shortest > 35 and latest - earliest > 25);
    try std.testing.expect(strongest - weakest > 0.45);
}

test "a custom cycle gives each spell its share of the time at any length" {
    const cycle = Cycle{ .shares = .{ .fair = 30, .heavy_fog = 50, .storm = 20 }, .length = 200 };
    var w = Weather.cycling(cycle, 42);
    var held = std.EnumArray(Phase, f32).initFill(0);
    var total: f32 = 0;
    for (0..4000) |_| {
        const bounds = durations.get(w.phase);
        try std.testing.expect(w.duration >= 2 * bounds[0] and w.duration <= 2 * bounds[1]);
        try std.testing.expect(w.phase != .fog or w.amount > 1);
        held.getPtr(w.phase).* += w.duration;
        total += w.duration;
        w.advance(w.duration - w.age, calc.zero);
    }
    for ([_]Phase{ .fair, .fog, .storm }, [_]Spell{ .fair, .heavy_fog, .storm }) |phase, spell| {
        try std.testing.expectApproxEqAbs(cycle.share(spell), held.get(phase) / total, 0.03);
    }
    w = .cycling(.{ .shares = .{} }, 42);
    for (0..20) |_| {
        try std.testing.expectEqual(Phase.fair, w.phase);
        w.advance(w.duration - w.age, calc.zero);
    }
}

test "a Light fog climate drifts between fair spells and thin fog" {
    var w = Weather.forClimate(.light_fog, 42);
    var seen = std.EnumSet(Phase).initEmpty();
    for (0..40) |_| {
        seen.insert(w.phase);
        if (w.phase == .fog) try std.testing.expectEqualStrings("Light fog", w.title());
        w.advance(w.duration - w.age, calc.zero);
    }
    try std.testing.expect(seen.eql(.initMany(&.{ .fair, .fog })));
}

test "light weather stays under normal and heavy stays over it at every hour" {
    for ([_]f32{ vision.noon, vision.midnight, vision.phaseAtHour(5) }) |hour| {
        var bounds: [3][2]f32 = @splat(.{ std.math.inf(f32), 0 });
        for (&bounds, std.enums.values(weather_plan.Strength)) |*bound, strength| for (0..64) |i| {
            const w = Weather{ .phase = .fog, .age = cloud_build, .duration = 90, .amount = strength.amount(), .seed = nthSeed(0, @intCast(i)) };
            const cover = w.fogCover(hour);
            bound.* = .{ @min(bound[0], cover), @max(bound[1], cover) };
        };
        try std.testing.expect(bounds[0][0] > 0 and bounds[0][1] < bounds[1][0] and bounds[1][1] < bounds[2][0]);
    }
    for ([_]Phase{ .light, .moderate, .storm }) |phase| {
        var w = Weather{ .phase = phase, .age = cloud_build, .duration = 120, .seed = 42 };
        var last: f32 = 0;
        for (std.enums.values(weather_plan.Strength)) |strength| {
            w.amount = strength.amount();
            const strength_now = w.landing().strength;
            try std.testing.expect(strength_now > last);
            last = strength_now;
        }
    }
}

test "strength eases in place and a location with another cycle fades the last one out first" {
    const base = Weather{};
    const fog = Choice{ .weather = .custom, .cycle = .{ .shares = .{ .fog = 100 } } };
    const storm = Choice{ .weather = .custom, .cycle = .{ .shares = .{ .storm = 100 } } };
    var local = Locations.settled(calc.zero, base, fog);
    try std.testing.expectEqual(Phase.fog, local.playing(.custom).phase);
    local.advance(transition_time / 2, calc.zero, base, storm);
    try std.testing.expect(local.playing(.custom).phase == .fog and local.layers.get(.custom).weight == 0.5);
    local.advance(transition_time / 2, calc.zero, base, storm);
    local.advance(transition_time / 2, calc.zero, base, storm);
    try std.testing.expect(local.playing(.custom).phase == .storm and local.layers.get(.custom).weight == 0.5);

    local = .settled(calc.zero, base, .{ .weather = .fog, .strength = .heavy });
    const heavy = local.playing(.fog).amount;
    local.advance(0.25 * transition_time, calc.zero, base, .{ .weather = .fog, .strength = .light });
    const easing = local.playing(.fog).amount;
    try std.testing.expect(easing < heavy and easing > weather_plan.Strength.light.amount());
    local.advance(transition_time, calc.zero, base, .{ .weather = .fog, .strength = .light });
    try std.testing.expectEqual(weather_plan.Strength.light.amount(), local.playing(.fog).amount);
}

test "fog softens at both spell edges and as the clock moves through dawn" {
    const dawn = vision.phaseAtHour(5);
    const fixture = Weather{ .phase = .fog, .duration = 45, .age = 22, .seed = 42 };
    const pos = v(0, 0, 0);
    const full = fixture.fogCover(dawn);
    var w = fixture;
    w.age = 0;
    try std.testing.expectEqual(@as(f32, 0), w.fogCover(dawn));
    w.advance(fog_ramp / 2, pos);
    try std.testing.expectApproxEqAbs(full / 2, w.fogCover(dawn), 1e-6);
    w.advance(w.duration - fog_ramp - w.age, pos);
    try std.testing.expectApproxEqAbs(full, w.fogCover(dawn), 1e-6);
    w.advance(fog_ramp / 2, pos);
    try std.testing.expectApproxEqAbs(full / 2, w.fogCover(dawn), 1e-6);
    w.advance(fog_ramp / 2, pos);
    try std.testing.expectEqual(@as(f32, 0), w.fogCover(dawn));
    try std.testing.expectEqual(@as(f32, 0), (Weather{}).fogCover(dawn));

    w = Weather.clearSkies(42);
    const window = w.fogWindow().?;
    w.age = window.start + window.duration / 2;
    var prior = w.fogCover(vision.phaseAtHour(6));
    try std.testing.expect(prior > 0.3);
    for (1..361) |i| {
        const next = w.fogCover(vision.phaseAtHour(6 + @as(f32, @floatFromInt(i)) / 60));
        try std.testing.expect(next <= prior + 1e-6 and prior - next < 0.02);
        prior = next;
    }
    try std.testing.expectEqual(@as(f32, 0), prior);
    try std.testing.expectApproxEqAbs(w.fogCover(vision.phaseAtHour(23.99)), w.fogCover(vision.phaseAtHour(0.01)), 1e-6);
}

test "storms land more rain than moderate showers" {
    for (0..64) |i| {
        const seed = @as(u32, @intCast(i)) *% seed_step;
        const storm = (Weather{ .phase = .storm, .age = 18, .duration = 60, .seed = seed }).landing();
        const moderate = (Weather{ .phase = .moderate, .age = 18, .duration = 60, .seed = seed }).landing();
        try std.testing.expect(storm.strength > moderate.strength);
        try std.testing.expect(storm.density > 2 * moderate.density);
    }
}

test "rain winds turn smoothly between steady headings" {
    var w = Weather.showers(97);
    const period = std.math.lerp(12, 22, unit(salted(w.seed, Salt.wind)));
    const start = w.wind(0.5);
    w.age = period * 0.5;
    try std.testing.expectEqual(start, w.wind(0.5));
    w.age = period * 0.8;
    try std.testing.expect(rl.math.vector3Distance(start, w.wind(0.5)) > 0.05);
    w.age = period - 0.004;
    const before = w.wind(0.5);
    w.age = period + 0.004;
    const after = w.wind(0.5);
    try std.testing.expect(rl.math.vector3Distance(before, after) < 0.001);
    try std.testing.expect(rl.math.vector3Distance(start, after) > 0.1);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), rl.math.vector3Length(after), 1e-5);
}

test "storm lightning hits in one frame, fades, and varies between strikes" {
    var w = Weather{ .phase = .storm, .duration = 60, .seed = 97 };
    const start = strikeStart(w.seed);
    w.age = start - 0.001;
    try std.testing.expectEqual(@as(f32, 0), w.lightning().power);
    w.age = start + strike_attack / 2;
    const rising = w.lightning();
    w.age = start + strike_attack;
    const peak = w.lightning();
    try std.testing.expect(rising.power > 0.4 * peak.power and rising.power < 0.6 * peak.power);
    try std.testing.expect(peak.power >= 0.88 and peak.direction.y > 0);
    w.age += 0.1;
    const fading = w.lightning();
    try std.testing.expectEqual(peak.direction, fading.direction);
    try std.testing.expect(fading.power > 0 and fading.power < 0.4 * peak.power);
    w.age += strike_tail;
    try std.testing.expectEqual(@as(f32, 0), w.lightning().power);
    w.age = strike_interval + strikeStart(w.seed +% seed_step) + strike_attack;
    try std.testing.expect(w.lightning().power > 0);
    try std.testing.expect(rl.math.vector3Distance(peak.direction, w.lightning().direction) > 0.1);
    w.phase = .moderate;
    try std.testing.expectEqual(@as(f32, 0), w.lightning().power);
}

fn expectLandings(phase: Phase) !void {
    var w = Weather{ .phase = phase, .age = 10, .duration = 60, .seed = 13 };
    const s = w.rainfall().?;
    const size = w.dropSize();
    const side = 40;
    const steps = 2000;
    const dt: f32 = 0.01;
    var landed: f64 = 0;
    var expected: f64 = 0;
    var last: [side * side]u32 = @splat(0);
    for (0..steps) |step| {
        const density = w.density(s);
        for (0..side * side) |k| {
            const drop = TileDrop.at(w, s, density, @intCast(k % side), @intCast(k / side));
            if (step > 0 and drop.event != last[k] and drop.presence > 0.5) landed += 1;
            last[k] = drop.event;
        }
        expected += w.landing().density * side * side * size * size * dt;
        w.age += dt;
    }
    try std.testing.expectApproxEqRel(expected, landed, 0.1);
}

test "spatters and ripples land as often as the falling drops" {
    try expectLandings(.light);
    try expectLandings(.storm);
}

test "rain splash particles leave the landing point and fade before settling" {
    const landing = v(2, -1, 3);
    const direction = v(0, 0, -1);
    const reach: f32 = 0.12;
    const peak = 0.08;
    try std.testing.expectEqual(landing, splashPoint(landing, direction, 0, reach, peak));
    try std.testing.expectEqual(landing.add(v(0, 0, -reach)), splashPoint(landing, direction, 1, reach, peak));
    const middle = splashPoint(landing, direction, 0.5, reach, peak);
    try std.testing.expectApproxEqAbs(landing.y + peak, middle.y, 1e-6);
    try std.testing.expectApproxEqAbs(reach / 2, calc.distXZ(landing, middle), 1e-6);
    for ([_]f32{ -0.1, 0, 1, 1.1 }) |progress| try std.testing.expectEqual(@as(f32, 0), splashOpacity(progress));
    for ([_]f32{ 0.08, 0.68 }) |progress| try std.testing.expectApproxEqAbs(@as(f32, 0.5), splashOpacity(progress), 1e-6);
}

fn expectSpread(comptime T: type, bounds: [2]T) !void {
    inline for (std.meta.fields(T)) |field| {
        const lo = @field(bounds[0], field.name);
        const hi = @field(bounds[1], field.name);
        var least = hi;
        var most = lo;
        for (0..64) |seed| {
            const value = @field(vary(T, bounds, @as(u32, @intCast(seed)) *% seed_step), field.name);
            try std.testing.expect(value >= @min(lo, hi) and value <= @max(lo, hi));
            least = @min(least, value);
            most = @max(most, value);
        }
        try std.testing.expect(most - least >= 0.75 * (hi - lo));
    }
}

test "spells draw every trait of their rain, beams and flock across its whole range" {
    for (std.enums.values(Phase)) |phase| if (showerBounds(phase)) |bounds| try expectSpread(Shower, bounds);
    try expectSpread(Beams, beam_bounds);
    try expectSpread(Flock, flock_bounds);
}

test "occasional fair flocks cross at different times" {
    var flocks: usize = 0;
    var earliest: f32 = 1;
    var latest: f32 = 0;
    for (0..1024) |i| {
        const seed = @as(u32, @intCast(i)) *% seed_step;
        var w = Weather{ .phase = .fair, .duration = spellLength(.fair, seed), .seed = seed };
        try std.testing.expect(flyover(w)[0] == null);
        w.advance(w.fairFlockStart(), v(10, 0, 20));
        if (flyover(w)[0] != null) {
            earliest = @min(earliest, w.age / w.duration);
            latest = @max(latest, w.age / w.duration);
            flocks += 1;
        }
        try std.testing.expectEqual(v(10, 0, 20), w.anchor);
        w.advance(durations.get(.birds)[1] + 1, v(20, 0, 30));
        try std.testing.expect(flyover(w)[0] == null);
    }
    try std.testing.expect(flocks >= 205 and flocks <= 307);
    try std.testing.expect(latest - earliest > 0.5);
}

test "flyover birds vary in size within a flock" {
    var least: f32 = 1;
    var most: f32 = 0;
    var mixed = false;
    for (0..64) |s| {
        const w = Weather{ .phase = .birds, .age = 5, .duration = 10, .seed = @as(u32, @intCast(s)) *% seed_step };
        var first: ?f32 = null;
        for (flyover(w)) |optional| if (optional) |pose| {
            try std.testing.expect(pose.scale >= flyer_scale[0] and pose.scale <= flyer_scale[1]);
            least = @min(least, pose.scale);
            most = @max(most, pose.scale);
            if (first) |scale| mixed = mixed or @abs(scale - pose.scale) > 0.05 else first = pose.scale;
        };
    }
    try std.testing.expect(mixed and most - least >= 0.75 * (flyer_scale[1] - flyer_scale[0]));
}

test "a flyover fades in and out at its endpoints" {
    var w = Weather{ .phase = .birds, .duration = 10 };
    try std.testing.expectEqual(@as(f32, 0), flyover(w)[0].?.opacity);
    w.age = bird.fade_time / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), flyover(w)[0].?.opacity, 1e-5);
    w.age = w.duration - bird.fade_time / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), flyover(w)[0].?.opacity, 1e-5);
}

test "a full cycle of weather takes several minutes" {
    var w = Weather.showers(5);
    var since: f32 = 0;
    var cycles: usize = 0;
    for (0..200) |_| {
        const previous = w.phase;
        since += w.duration - w.age;
        w.advance(w.duration - w.age, v(0, 0, 0));
        if (previous.rainy() or !w.phase.rainy()) continue;
        try std.testing.expect(since >= 4 * 60);
        since = 0;
        cycles += 1;
    }
    try std.testing.expect(cycles > 10);
}
