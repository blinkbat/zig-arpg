const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const foes = @import("foe.zig");
const V = rl.Vector3;
const v = V.init;
const zero = calc.zero;

pub const Kind = enum { blood, toad_blood, toad_bleed, spark, dust, ember, heal, goo, spore, ichor, membrane, mud, landing_dust, dust_haze, cave_smoke, stone_chip, clod, bleed, hemolymph, luminous, splash, murk_splash, murk_gas, soup_splash, soup_gas, violet_spore, volatile_spore, volatile_smoke, cinder, splinter, lava_splash, scorch, crystal_mote, crystal_chip, crystal_smoke, frost_mist, rime, fall_mist, board, hoop, cloth, blade, ware, leaf, bone, skull };

pub fn splashAt(effects: *Effects, at: V, area: *const arena.Arena, count: usize, power: f32) bool {
    const ground = area.groundMap();
    const kind = ground.waterKindAt(at.x, at.z) orelse return false;
    const surface = ground.top(at.x, at.z);
    if (!arena.terrain.underSurface(at, surface)) return false;
    effects.splash(v(at.x, arena.floor_y + surface, at.z), kind, count, power);
    return true;
}

pub fn particleColor(base: rl.Color, remaining: f32) rl.Color {
    const life = std.math.clamp(remaining, 0, 1);
    var color = base;
    inline for (.{ "r", "g", "b" }, .{ 0.55, 0.66, 0.80 }, .{ 255, 248, 237 }) |channel, cool, light| {
        const value: f32 = @floatFromInt(@field(base, channel));
        const lit = std.math.lerp(value * cool, value, life);
        @field(color, channel) = @intFromFloat(std.math.lerp(lit, @as(f32, light), 0.36 * life * life));
    }
    color.a = calc.fadeByte(base.a, calc.ease(life, 0, 0.48));
    return color;
}

const Range = [2]f32;
const Style = struct {
    life: Range = .{ 0.35, 0.68 },
    height: Range = .{ 0.48, 0.98 },
    size: Range = .{ 0.05, 0.115 },
    gravity: f32,
    drag: f32 = 0,
    rise_cap: ?f32 = null,
    fluid: ?Stain.Fluid = null,
    // Bounces once off the floor, keeping these fractions of its vertical and ground speed.
    bounce: ?struct { up: f32, keep: f32 } = null,
    settle: bool = false,
    share: f32 = 1,
    drip: Drip = .{ .base = 0.018, .swell = 0.06, .cubed = true },
};

const Drip = struct { base: f32, swell: f32, cubed: bool };
const air_drag: f32 = 3.5;
const belch_style = Style{ .life = .{ 1.35, 1.75 }, .height = .{ 0.05, 0.14 }, .size = .{ 0.14, 0.29 }, .gravity = -0.12, .drag = 1.35, .rise_cap = 0.55 };
const splash_style = Style{ .height = .{ 0.01, 0.025 }, .size = .{ 0.038, 0.069 }, .gravity = 13 };

fn debris(size: Range) Style {
    return .{ .life = .{ 1.25, 1.95 }, .size = size, .gravity = 13, .bounce = .{ .up = 0.32, .keep = 0.49 }, .settle = true };
}

fn bloodStyle(fluid: Stain.Fluid, streak: bool) Style {
    if (streak) return .{ .life = .{ 0.55, 0.85 }, .size = .{ 0.05, 0.08 }, .gravity = 12, .fluid = fluid };
    return .{ .size = .{ 0.03, 0.06 }, .gravity = 14, .fluid = fluid };
}

const styles = std.EnumArray(Kind, Style).init(.{
    .board = debris(.{ 0.21, 0.39 }),
    .bone = debris(.{ 0.135, 0.26 }),
    .skull = debris(.{ 0.14, 0.16 }),
    .hoop = debris(.{ 0.26, 0.31 }),
    .blade = debris(.{ 0.39, 0.51 }),
    .ware = debris(.{ 0.07, 0.13 }),
    .cloth = .{ .life = .{ 0.69, 1.15 }, .size = .{ 0.12, 0.23 }, .gravity = 6.5, .drag = 2 },
    .leaf = .{ .life = .{ 0.65, 1.3 }, .size = .{ 0.055, 0.12 }, .gravity = 3, .drag = 2.3 },
    .blood = bloodStyle(.blood, false),
    .bleed = bloodStyle(.blood, true),
    .toad_blood = bloodStyle(.toad_blood, false),
    .toad_bleed = bloodStyle(.toad_blood, true),
    .spark = .{ .size = .{ 0.035, 0.085 }, .gravity = 14, .bounce = .{ .up = 0.38, .keep = 0.58 } },
    .dust = .{ .life = .{ 0.14, 0.31 }, .height = .{ 0.04, 0.16 }, .gravity = 7 },
    .landing_dust = .{ .life = .{ 0.24, 0.48 }, .height = .{ 0.04, 0.12 }, .size = .{ 0.09, 0.19 }, .gravity = 4, .drag = air_drag },
    .dust_haze = .{ .life = .{ 0.38, 0.72 }, .height = .{ 0.06, 0.16 }, .size = .{ 0.17, 0.32 }, .gravity = -0.3, .drag = air_drag, .rise_cap = 0.45 },
    .cave_smoke = .{ .life = .{ 1.25, 2.35 }, .height = .{ 0.08, 0.28 }, .size = .{ 0.36, 0.68 }, .gravity = -0.40, .drag = air_drag, .rise_cap = 0.9 },
    .stone_chip = .{ .life = .{ 0.48, 0.95 }, .height = .{ 0.06, 0.30 }, .size = .{ 0.06, 0.13 }, .gravity = 15, .bounce = .{ .up = 0.32, .keep = 0.55 } },
    .clod = .{ .life = .{ 0.55, 1.05 }, .height = .{ 0.02, 0.12 }, .size = .{ 0.06, 0.16 }, .gravity = 14, .bounce = .{ .up = 0.2, .keep = 0.4 } },
    .scorch = .{ .life = .{ 1.0, 2.1 }, .height = .{ 0.02, 0.14 }, .size = .{ 0.20, 0.40 }, .gravity = -0.7, .drag = 2.6, .rise_cap = 0.95 },
    .crystal_mote = .{ .life = .{ 0.6, 1.6 }, .height = .{ 0.2, 0.75 }, .size = .{ 0.03, 0.07 }, .gravity = -0.35, .drag = 4.5, .rise_cap = 0.7 },
    .crystal_chip = .{ .life = .{ 0.5, 1.05 }, .height = .{ 0.15, 0.6 }, .size = .{ 0.05, 0.12 }, .gravity = 14, .bounce = .{ .up = 0.36, .keep = 0.55 } },
    .crystal_smoke = .{ .life = .{ 0.7, 1.5 }, .height = .{ 0.2, 0.7 }, .size = .{ 0.30, 0.58 }, .gravity = -0.35, .drag = 4.5, .rise_cap = 0.6 },
    .frost_mist = .{ .life = .{ 0.55, 1.2 }, .height = .{ 0.04, 0.2 }, .size = .{ 0.13, 0.27 }, .gravity = 0.35, .drag = 3.2 },
    .fall_mist = .{ .life = .{ 0.7, 1.3 }, .height = .{ 0.02, 0.2 }, .size = .{ 0.15, 0.3 }, .gravity = -0.5, .drag = 2.6, .rise_cap = 0.5 },
    .rime = .{ .life = .{ 0.4, 0.95 }, .height = .{ 0.1, 0.5 }, .size = .{ 0.022, 0.05 }, .gravity = 2.6, .drag = 1.8 },
    .splinter = .{ .life = .{ 0.35, 0.81 }, .size = .{ 0.026, 0.054 }, .gravity = 13, .bounce = .{ .up = 0.28, .keep = 0.57 } },
    .ember = .{ .gravity = 2 },
    .cinder = .{ .life = .{ 0.42, 0.92 }, .size = .{ 0.017, 0.039 }, .gravity = -0.55, .drag = 2.4, .rise_cap = 2.45 },
    .heal = .{ .gravity = 2 },
    .goo = .{ .life = .{ 0.5, 0.9 }, .size = .{ 0.1, 0.2 }, .gravity = 11, .fluid = .goo, .share = 0.3 },
    .spore = .{ .life = .{ 1.4, 2.6 }, .height = .{ 0.3, 0.75 }, .size = .{ 0.018, 0.034 }, .gravity = -0.35, .drag = air_drag, .rise_cap = 0.45 },
    .violet_spore = .{ .life = .{ 0.45, 1.25 }, .height = .{ 0.28, 0.58 }, .size = .{ 0.03, 0.065 }, .gravity = -0.35, .drag = 6, .rise_cap = 0.65 },
    .volatile_spore = .{ .life = .{ 0.9, 2.1 }, .height = .{ 0.15, 0.6 }, .size = .{ 0.022, 0.056 }, .gravity = -0.35, .drag = air_drag, .rise_cap = 0.6 },
    .volatile_smoke = .{ .life = .{ 0.6, 1.4 }, .height = .{ 0.15, 0.6 }, .size = .{ 0.26, 0.52 }, .gravity = -0.35, .drag = 4.5, .rise_cap = 0.7 },
    .ichor = .{ .gravity = 11, .fluid = .ichor },
    .hemolymph = .{ .size = .{ 0.04, 0.09 }, .gravity = 11, .fluid = .hemolymph, .drip = .{ .base = 0.04, .swell = 0.05, .cubed = false } },
    .luminous = .{ .life = .{ 0.5, 0.85 }, .size = .{ 0.09, 0.18 }, .gravity = 10, .fluid = .luminous, .share = 1.6, .drip = .{ .base = 0.06, .swell = 0.06, .cubed = false } },
    .membrane = .{ .gravity = 10 },
    .mud = .{ .size = .{ 0.045, 0.1 }, .gravity = 15, .fluid = .mud, .drip = .{ .base = 0.055, .swell = 0.035, .cubed = false } },
    .splash = splash_style,
    .murk_splash = splash_style,
    .lava_splash = splash_style,
    .soup_splash = splash_style,
    .murk_gas = belch_style,
    .soup_gas = belch_style,
});

pub fn fluidKind(fluid: Stain.Fluid) Kind {
    return switch (fluid) {
        inline else => |f| @field(Kind, @tagName(f)),
    };
}

comptime {
    for (std.enums.values(Stain.Fluid)) |fluid| {
        if (styles.getPtrConst(fluidKind(fluid)).fluid != fluid) @compileError("fluid particle does not stain its own fluid");
    }
}

pub const Particle = struct {
    pos: V = zero,
    velocity: V = zero,
    size: f32 = 0,
    life: f32 = 0,
    max_life: f32 = 1,
    kind: Kind = .dust,
    bounced: bool = false,
    landed_life: f32 = 0,
    seed: f32 = 0,
    // Liquid keeps the dye of the pool it left.
    source: V = zero,

    pub fn settled(p: Particle) bool {
        return p.bounced and p.velocity.y == 0 and p.velocity.x == 0 and p.velocity.z == 0;
    }

    const spin = 10;

    pub fn tumble(p: Particle) f32 {
        const turned = (p.max_life - @max(p.life, p.landed_life)) * spin + p.seed;
        if (!p.settled()) return turned;
        const left = spin * (p.landed_life - p.life);
        return turned + std.math.clamp(std.math.pi * @round(turned / std.math.pi) - turned, -left, left);
    }

    pub fn visualLife(p: Particle, area: *arena.Arena) f32 {
        const remaining = p.life / p.max_life;
        if (styles.getPtrConst(p.kind).settle) return remaining;
        if (p.velocity.y >= 0 or (styles.getPtrConst(p.kind).bounce != null and !p.bounced) or area.floorClearance(p.pos) <= 0) return remaining;
        const above = p.pos.y - area.floorBelow(p.pos);
        if (above < 0) return remaining;
        return @min(remaining, above / (-p.velocity.y * 0.16));
    }
};

test "the floor catches particles above solid ground and lets off-edge sparks and blood fall" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = Effects{};
    const sample = Particle{ .kind = .spark, .pos = v(area.halfX() - 0.12, 0.014, 0), .velocity = v(0, -5, 0), .life = 1, .size = 0.08 };
    e.particles[0] = sample;
    e.particles[1] = sample;
    e.particles[1].pos.x = area.halfX() + 0.12;
    e.particles[2] = sample;
    e.particles[2].kind = .blood;
    e.particles[3] = e.particles[2];
    e.particles[3].pos.x = area.halfX() + 0.12;
    e.update(0.02, area);
    try std.testing.expect(e.particles[0].bounced and e.particles[0].velocity.y > 0);
    try std.testing.expect(!e.particles[1].bounced and e.particles[1].pos.y < arena.floor_y);
    try std.testing.expectEqual(@as(usize, 1), e.next_stain);
    try std.testing.expect(e.particles[3].life > 0 and e.particles[3].pos.y < arena.floor_y);
    try std.testing.expect(e.stains[0].pos.y > arena.floor_y and e.stains[0].size * e.stains[0].stretch <= 0.121);
}

pub const MucusPoint = struct { pos: V, side: V, time: f32 };

pub const Stain = struct {
    pub const lifetime: f32 = 15;
    pub const Fluid = enum { blood, toad_blood, goo, ichor, mud, hemolymph, luminous };
    pub const Mark = enum { splash, mucus, slam, dent };
    fluid: Fluid = .blood,
    life: f32 = 0,
    pos: V = zero,
    size: f32 = 0,
    angle: f32 = 0,
    stretch: f32 = 1,
    shade: f32 = 0,
    mark: Mark = .splash,
    streak: ?struct { from: MucusPoint, to: MucusPoint } = null,

    pub fn opacity(s: Stain) f32 {
        return s.opacityAt(s.life);
    }

    pub fn opacityAt(s: Stain, life: f32) f32 {
        const appear = calc.ease(lifetime - life, 0, 0.19);
        const fade = calc.ease(life / lifetime, 0, 1);
        const full: f32 = switch (s.mark) {
            .mucus => 0.46,
            .splash, .slam => 0.72,
            .dent => 0.94,
        };
        return full * appear * fade;
    }
};

pub const Ripple = struct {
    pub const lifetime: f32 = 1.1;
    pub const Source = enum { bubble, footstep };
    // Relative depth of the three- and five-lobed wobble in the crest, phased by `seed`.
    pub const lobes = [2]f32{ 0.07, 0.04 };
    pos: V = zero,
    reach: f32 = 0,
    life: f32 = 0,
    span: f32 = lifetime,
    strength: f32 = 1,
    seed: f32 = 0,
    source: Source = .bubble,

    const progress = spanProgress;

    pub fn radius(r: Ripple) f32 {
        const left = 1 - r.progress();
        return r.reach * (0.25 + 0.75 * (1 - left * left));
    }

    pub fn opacity(r: Ripple) f32 {
        const left = 1 - r.progress();
        return r.strength * calc.ease(r.progress(), 0, 0.08) * left * left;
    }
};

pub const Belch = struct {
    pub const sizes = [2]f32{ 0.3, 0.46 };
    pub const swell_time = [2]f32{ 1.6, 2.6 };
    const ring_reach: f32 = 2.4;
    const puffs = 6;

    pub const Liquid = enum {
        murkwater,
        fungal_soup,

        pub fn of(water: arena.terrain.WaterKind) ?Liquid {
            return switch (water) {
                .murkwater => .murkwater,
                .fungal_soup => .fungal_soup,
                .clear, .lava => null,
            };
        }

        pub fn kind(liquid: Liquid) arena.terrain.WaterKind {
            return switch (liquid) {
                .murkwater => .murkwater,
                .fungal_soup => .fungal_soup,
            };
        }

        fn gas(liquid: Liquid) Kind {
            return switch (liquid) {
                .murkwater => .murk_gas,
                .fungal_soup => .soup_gas,
            };
        }
    };

    liquid: Liquid = .murkwater,
    pos: V = zero,
    size: f32 = 0,
    life: f32 = 0,
    span: f32 = 1,

    pub const progress = spanProgress;
};

fn spanProgress(effect: anytype) f32 {
    return 1 - effect.life / effect.span;
}

pub const stain_lift: f32 = 0.004;
const drip_life: f32 = 1.3;

pub const Effects = struct {
    pub const particle_capacity = 384;
    pub const ripple_capacity = 24;
    pub const belch_capacity = 4;
    const splash_stains = 96;
    const full_trails = 4;
    const trail_stains: usize = @intFromFloat(@ceil(Stain.lifetime * foes.tuning(.spine_spitter).speed / @import("spine_spitter.zig").trail_spacing));
    pub const stain_capacity = splash_stains + full_trails * trail_stains;
    particles: [particle_capacity]Particle = @splat(.{}),
    stains: [stain_capacity]Stain = @splat(.{}),
    ripples: [ripple_capacity]Ripple = @splat(.{}),
    belches: [belch_capacity]Belch = @splat(.{}),
    next_particle: usize = 0,
    next_stain: usize = 0,
    next_ripple: usize = 0,
    next_belch: usize = 0,
    prng: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0xC1D3),

    pub fn random(e: *Effects) std.Random {
        return e.prng.random();
    }

    pub fn shift(e: *Effects, by: V) void {
        inline for (.{ "particles", "stains", "ripples", "belches" }) |name| {
            for (&@field(e, name)) |*item| if (item.life > 0) {
                item.pos = item.pos.add(by);
            };
        }
    }

    fn between(e: *Effects, lo: f32, hi: f32) f32 {
        return calc.between(e.random(), lo, hi);
    }

    fn pick(e: *Effects, range: Range) f32 {
        return calc.pick(e.random(), range);
    }

    fn claim(items: anytype, cursor: *usize) usize {
        var weakest = cursor.*;
        var weakest_left = remaining(items[weakest]);
        for (1..items.len) |k| {
            if (weakest_left <= 0) break;
            const i = (cursor.* + k) % items.len;
            const left = remaining(items[i]);
            if (left <= 0 or left < weakest_left) {
                weakest = i;
                weakest_left = left;
            }
        }
        cursor.* = (weakest + 1) % items.len;
        return weakest;
    }

    fn remaining(item: anytype) f32 {
        return if (@hasField(@TypeOf(item), "max_life")) item.life / item.max_life else item.life;
    }

    pub fn ripple(e: *Effects, surface: V, reach: f32, source: Ripple.Source) void {
        const span = Ripple.lifetime * e.between(0.75, 1.3);
        e.ripples[claim(&e.ripples, &e.next_ripple)] = .{
            .pos = v(surface.x + e.between(-0.08, 0.08), surface.y, surface.z + e.between(-0.08, 0.08)),
            .reach = reach * e.between(0.65, 1.35),
            .life = span,
            .span = span,
            .strength = e.between(if (source == .footstep) 0.72 else 0.45, 1),
            .seed = e.between(0, std.math.tau),
            .source = source,
        };
    }

    pub fn belch(e: *Effects, surface: V, liquid: Belch.Liquid) void {
        const span = e.pick(Belch.swell_time);
        e.belches[claim(&e.belches, &e.next_belch)] = .{
            .liquid = liquid,
            .pos = surface,
            .size = e.pick(Belch.sizes),
            .life = span,
            .span = span,
        };
    }

    fn pop(e: *Effects, b: Belch) void {
        e.ripple(b.pos, b.size * Belch.ring_reach, .bubble);
        const gas = b.liquid.gas();
        const style = styles.getPtrConst(gas);
        const phase = e.between(0, std.math.tau);
        const breeze = v(@cos(phase + 0.8), 0, @sin(phase + 0.8)).scale(0.14);
        for (0..Belch.puffs) |i| {
            const angle = calc.goldenTurn(phase, i);
            const out = if (i == 0) 0 else b.size * e.between(0.26, 0.56);
            const spread = if (i == 0) 0 else e.between(0.45, 0.75);
            const life = e.pick(style.life);
            e.push(.{
                .kind = gas,
                .pos = v(b.pos.x + out * @cos(angle), b.pos.y + e.pick(style.height), b.pos.z + out * @sin(angle)),
                .velocity = breeze.add(v(spread * @cos(angle), e.between(0.28, 0.53), spread * @sin(angle))),
                .size = if (i == 0) style.size[1] else e.pick(style.size),
                .life = life,
                .source = b.pos,
            });
        }
    }

    fn push(e: *Effects, particle: Particle) void {
        const slot = claim(&e.particles, &e.next_particle);
        e.particles[slot] = particle;
        e.particles[slot].max_life = particle.life;
        e.particles[slot].seed = e.between(0, std.math.tau);
    }

    pub fn drip(e: *Effects, pos: V, height: f32, fluid: Stain.Fluid) void {
        const swell = e.between(0, 1);
        const shape = styles.getPtrConst(fluidKind(fluid)).drip;
        var grow = shape.swell * swell;
        if (shape.cubed) grow = grow * swell * swell;
        e.push(.{
            .kind = fluidKind(fluid),
            .pos = v(pos.x + e.between(-0.16, 0.16), pos.y + height - e.between(0, 0.08), pos.z + e.between(-0.16, 0.16)),
            .velocity = v(e.between(-0.12, 0.12), -e.between(0.02, 0.45), e.between(-0.12, 0.12)),
            .size = shape.base + grow,
            .life = drip_life,
        });
    }

    pub const spurt_drops = 7;

    pub fn spurt(e: *Effects, wound: V, direction: V, strength: f32) void {
        e.spurtScaled(.bleed, wound, direction, strength, 1);
    }

    pub fn spurtScaled(e: *Effects, kind: Kind, wound: V, direction: V, strength: f32, size_scale: f32) void {
        const style = styles.getPtrConst(kind);
        const side = calc.leftXZ(direction);
        for (0..spurt_drops) |i| {
            const along: f32 = @floatFromInt(i);
            const speed = strength * (1.1 + 0.32 * along) * e.between(0.9, 1.1);
            const sway = e.between(-0.18, 0.18);
            const life = e.pick(style.life);
            e.push(.{
                .kind = kind,
                .pos = wound,
                .velocity = direction.scale(speed).add(side.scale(sway)).add(v(0, strength * (1.0 + 0.18 * along), 0)),
                .size = e.pick(style.size) * (1.25 - 0.1 * along) * size_scale,
                .life = life,
            });
        }
    }

    pub fn rupture(e: *Effects, origin: V, height: f32, radius: f32, fluid: Stain.Fluid) void {
        const phase = e.between(0, std.math.tau);
        const center_y = origin.y + height;
        for (0..30) |i| {
            const skin = i % 3 == 0;
            const a = calc.goldenTurn(phase, i) + e.between(-0.14, 0.14);
            const speed = e.between(1.6, if (skin) 3.6 else 5.2);
            const y = radius * e.between(-0.68, 0.8);
            const rim = @sqrt(radius * radius - y * y);
            const life = e.between(0.65, 1.15);
            e.push(.{
                .kind = if (skin) .membrane else fluidKind(fluid),
                .pos = v(origin.x + rim * @cos(a), center_y + y, origin.z + rim * @sin(a)),
                .velocity = v(speed * @cos(a), 4 * y + e.between(0.2, 2.1), speed * @sin(a)),
                .size = if (skin) e.between(0.11, 0.20) else e.between(0.025, 0.07),
                .life = life,
            });
        }
    }

    pub fn burst(e: *Effects, kind: Kind, origin: V, direction: V, count: usize, power: f32) void {
        e.burstScaled(kind, origin, direction, count, power, 1);
    }

    const wade_drops = 9;

    // Clear spray stays white, so only dyed liquids are listed.
    pub fn dyedLiquid(kind: Kind) ?arena.terrain.WaterKind {
        return switch (kind) {
            .murk_splash, .murk_gas => .murkwater,
            .soup_splash, .soup_gas => .fungal_soup,
            .lava_splash => .lava,
            else => null,
        };
    }

    pub fn wade(e: *Effects, surface: V, water: arena.terrain.WaterKind) void {
        e.splash(surface, water, wade_drops, 1);
    }

    fn splashKind(water: arena.terrain.WaterKind) Kind {
        return switch (water) {
            .clear => .splash,
            .murkwater => .murk_splash,
            .lava => .lava_splash,
            .fungal_soup => .soup_splash,
        };
    }

    pub fn splash(e: *Effects, surface: V, water: arena.terrain.WaterKind, count: usize, power: f32) void {
        const kind = splashKind(water);
        const phase = e.between(0, std.math.tau);
        for (0..count) |i| {
            const angle = calc.goldenTurn(phase, i);
            const direction = v(@cos(angle), 0, @sin(angle));
            const height = e.pick(splash_style.height);
            const rise = e.between(0.9, 1.4) * power;
            const life = (rise + @sqrt(rise * rise + 2 * splash_style.gravity * height)) / splash_style.gravity;
            e.push(.{
                .kind = kind,
                .pos = surface.add(direction.scale(e.between(0.035, 0.115))).add(v(0, height, 0)),
                .velocity = direction.scale(e.between(0.8, 1.6) * power).add(v(0, rise, 0)),
                .size = e.pick(splash_style.size) * power,
                .life = life,
                .source = surface,
            });
        }
        if (water != .lava) e.ripple(surface, 0.86 * power, .footstep);
    }

    const plunge_mist: f32 = 0.2;

    pub fn plunge(e: *Effects, foot: V, out: V, water: arena.terrain.WaterKind, source: V) void {
        const side = calc.leftXZ(out);
        if (water == .lava) return e.cinders(foot, out.scale(e.between(0.2, 0.9)), 1, 0.5);
        const rise = e.between(1.1, 2.9);
        e.push(.{
            .kind = splashKind(water),
            .pos = foot.add(v(0, e.pick(splash_style.height), 0)),
            .velocity = out.scale(e.between(0.25, 1.5)).add(side.scale(e.between(-0.8, 0.8))).add(v(0, rise, 0)),
            .size = e.pick(splash_style.size) * e.between(0.7, 1.25),
            .life = 2 * rise / splash_style.gravity,
            .source = source,
        });
        if (e.random().float(f32) >= plunge_mist) return;
        const drift = out.scale(e.between(0.2, 0.7)).add(side.scale(e.between(-0.25, 0.25)));
        const mist: Kind = switch (water) {
            .clear => .fall_mist,
            .murkwater => .murk_gas,
            .fungal_soup => .soup_gas,
            .lava => unreachable,
        };
        const style = styles.getPtrConst(mist);
        const life = e.pick(style.life);
        e.push(.{
            .kind = mist,
            .pos = foot.add(v(0, e.pick(style.height), 0)),
            .velocity = drift.add(v(0, e.between(0.2, 0.5), 0)),
            .size = e.pick(style.size),
            .life = life,
            .source = source,
        });
    }

    pub fn burstScaled(e: *Effects, kind: Kind, origin: V, direction: V, count: usize, power: f32, size_scale: f32) void {
        e.scatter(kind, origin, direction, count, power, size_scale, styles.getPtrConst(kind).height);
    }

    pub fn burstAt(e: *Effects, kind: Kind, origin: V, direction: V, count: usize, power: f32) void {
        e.scatter(kind, origin, direction, count, power, 0.7, .{ -0.045, 0.045 });
    }

    pub fn chill(e: *Effects, origin: V, drift: V, mist: usize, rime: usize) void {
        e.burstAt(.frost_mist, origin, drift, mist, 0.3);
        e.burstAt(.rime, origin, drift, rime, 0.4);
    }

    pub fn cinders(e: *Effects, origin: V, drift: V, count: usize, spread: f32) void {
        const style = styles.getPtrConst(.cinder);
        const phase = e.between(0, std.math.tau);
        for (0..count) |i| {
            const a = calc.goldenTurn(phase, i);
            const side = v(@cos(a), 0, @sin(a));
            const life = e.pick(style.life);
            e.push(.{
                .kind = .cinder,
                .pos = origin.add(side.scale(e.between(0, 0.12))),
                .velocity = drift.add(side.scale(spread * e.between(0.32, 1.45))).add(v(0, e.between(0.48, 1.96), 0)),
                .size = e.pick(style.size),
                .life = life,
            });
        }
    }

    fn scatter(e: *Effects, kind: Kind, origin: V, direction: V, count: usize, power: f32, size_scale: f32, lift: Range) void {
        const style = styles.getPtrConst(kind);
        const pieces: usize = @intFromFloat(@ceil(@as(f32, @floatFromInt(count)) * style.share));
        for (0..pieces) |_| {
            const angle = e.between(0, std.math.tau);
            const spread = e.between(0.3, 2.3) * power;
            const forward = e.between(0.4, 3.3) * power;
            const duration = e.pick(style.life);
            const height = e.pick(lift);
            e.push(.{
                .pos = v(origin.x + e.between(-0.08, 0.08), origin.y + height, origin.z + e.between(-0.08, 0.08)),
                .velocity = v(@sin(angle) * spread + direction.x * forward, e.between(0.8, 3.5) * power, @cos(angle) * spread + direction.z * forward),
                .size = size_scale * e.pick(style.size),
                .life = duration,
                .kind = kind,
            });
        }
    }

    pub fn stain(e: *Effects, pos: V, direction: V, size: f32, fluid: Stain.Fluid, area: *arena.Arena) void {
        e.leaveStain(pos, direction, size, fluid, .splash, area);
    }

    pub fn mucus(e: *Effects, last: ?MucusPoint, pos: V, direction: V, scale: f32, fluid: Stain.Fluid, time: f32, area: *const arena.Arena) ?MucusPoint {
        const clearance = area.floorClearance(pos);
        const ground = area.groundMap();
        if (clearance <= 0 or ground.wet(pos.x, pos.z)) return null;
        const level = ground.rise(pos.x, pos.z);
        if (area.floorBelow(pos) > arena.floor_y + level) return null;
        const tip = MucusPoint{ .pos = stainRest(pos, level), .side = zero, .time = time };
        const from = last orelse return tip;
        const distance = calc.distXZ(from.pos, tip.pos);
        if (distance <= arena.touch_eps) return from;
        if (distance > 0.62 * scale or time - from.time >= Stain.lifetime) return tip;

        const width = @min(clearance, 0.11 * scale * (1 + 0.18 * @sin(13 * pos.x + 9 * pos.z)));
        const to = MucusPoint{ .pos = tip.pos, .side = calc.leftXZ(direction).scale(width), .time = time };
        const across = calc.leftXZ(calc.dirXZ(from.pos, to.pos));
        if (calc.dotXZ(across, from.side) < 0 or calc.dotXZ(across, to.side) <= 0) return tip;
        const center = from.pos.add(to.pos).scale(0.5);
        const radius = 0.5 * distance + @max(calc.lengthXZ(from.side), width);
        if (area.floorClearance(center) < radius or !ground.supportsStain(center.x, center.z, radius, level) or
            ground.submergedSegment(.{ from.pos.x, from.pos.z }, .{ to.pos.x, to.pos.z })) return tip;
        e.stains[claim(&e.stains, &e.next_stain)] = .{
            .fluid = fluid,
            .mark = .mucus,
            .life = Stain.lifetime,
            .pos = center,
            .size = radius,
            .streak = .{ .from = from, .to = to },
        };
        return to;
    }

    fn stainRest(pos: V, level: f32) V {
        return v(pos.x, arena.floor_y + level + stain_lift, pos.z);
    }

    pub fn slamStain(e: *Effects, pos: V, direction: V, size: f32, fluid: Stain.Fluid, area: *arena.Arena) void {
        e.leaveStain(pos, direction, size, fluid, .slam, area);
    }

    pub fn dent(e: *Effects, pos: V, direction: V, size: f32, area: *arena.Arena) void {
        e.leaveStain(pos, direction, size, .mud, .dent, area);
    }

    fn leaveStain(e: *Effects, pos: V, direction: V, size: f32, fluid: Stain.Fluid, mark: Stain.Mark, area: *arena.Arena) void {
        const clearance = area.floorClearance(pos);
        if (clearance <= 0) return;
        const stretch = if (mark == .dent) e.between(1.0, 1.15) else e.between(1.1, 2.0);
        const fitted = @min(size, clearance / stretch);
        const level = area.rise(pos.x, pos.z);
        if (area.floorBelow(pos) > arena.floor_y + level) return;
        if (!area.groundMap().supportsStain(pos.x, pos.z, fitted * stretch, level)) return;
        e.stains[claim(&e.stains, &e.next_stain)] = .{
            .fluid = fluid,
            .mark = mark,
            .life = Stain.lifetime,
            .pos = stainRest(pos, level),
            .size = fitted,
            .angle = calc.yawOf(direction) + e.between(-0.3, 0.3),
            .stretch = stretch,
            .shade = e.between(0, 1),
        };
    }

    pub fn update(e: *Effects, dt: f32, area: *arena.Arena) void {
        for (&e.stains) |*s| s.life = @max(0, s.life - dt);
        for (&e.ripples) |*r| r.life = @max(0, r.life - dt);
        for (&e.belches) |*b| {
            if (b.life <= 0) continue;
            b.life = @max(0, b.life - dt);
            if (b.life == 0) e.pop(b.*);
        }
        for (&e.particles) |*p| {
            if (p.life <= 0) continue;
            p.life = @max(0, p.life - dt);
            const style = styles.getPtrConst(p.kind);
            if (p.settled()) continue;
            p.velocity.y -= style.gravity * dt;
            if (style.drag > 0) {
                const keep = 1 / (1 + style.drag * dt);
                p.velocity.x *= keep;
                p.velocity.z *= keep;
                if (style.rise_cap) |cap| p.velocity.y = @min(p.velocity.y, cap);
            }
            const old = p.pos;
            p.pos.x += p.velocity.x * dt;
            p.pos.y += p.velocity.y * dt;
            p.pos.z += p.velocity.z * dt;
            const deck_limit = old.y + arena.bridge.max_grade * calc.distXZ(old, p.pos);
            const floor = area.floorBelow(v(p.pos.x, deck_limit, p.pos.z));
            if (p.pos.y > floor) continue;
            const start_floor = area.floorBelow(old);
            if (old.y < start_floor) continue;
            const contact = floorContact(old, p.pos, start_floor, floor, deck_limit, area);
            if (area.floorClearance(contact) < 0) continue;
            const surface = area.floorBelow(v(contact.x, deck_limit, contact.z));
            if (contact.y < surface - 0.002) {
                p.life = 0;
                continue;
            }
            p.pos = contact;
            p.pos.y = surface;
            if (style.fluid) |fluid| {
                e.stain(p.pos, p.velocity, p.size, fluid, area);
                p.life = 0;
            } else if (style.bounce != null and !p.bounced) {
                const b = style.bounce.?;
                p.bounced = true;
                const g = area.groundMap();
                const on_deck = surface > area.floorAt(contact.x, contact.z);
                const slope_speed = if (on_deck) 0 else if (g.surfaceCell(contact.x, contact.z)) |i|
                    g.cells.at(i).gx * p.velocity.x + g.cells.at(i).gz * p.velocity.z
                else
                    0;
                p.velocity.y = b.keep * slope_speed + b.up * (slope_speed - p.velocity.y);
                p.velocity.x *= b.keep;
                p.velocity.z *= b.keep;
            } else if (style.settle) {
                p.velocity = zero;
                p.landed_life = p.life;
            } else p.life = 0;
        }
    }
};

fn floorContact(from: V, to: V, start_floor: f32, end_floor: f32, deck_limit: f32, area: *arena.Arena) V {
    const lerp = rl.math.vector3Lerp;
    if (start_floor == end_floor) {
        const fall = from.y - to.y;
        return lerp(from, to, if (fall > 0) (from.y - start_floor) / fall else 0);
    }
    var lo: f32 = 0;
    var hi: f32 = 1;
    for (0..12) |_| {
        const mid = (lo + hi) * 0.5;
        const p = lerp(from, to, mid);
        if (p.y > area.floorBelow(v(p.x, deck_limit, p.z))) lo = mid else hi = mid;
    }
    return lerp(from, to, hi);
}

test "a bridge deck catches spray instead of staining the ground below" {
    const area = try @import("game_fixture.zig").landedBridge();
    defer area.destroy();
    const deck = area.bridges()[0].deck(0, 0.5);
    const ground = area.floorAt(deck.x, deck.z);
    try std.testing.expect(deck.y > ground + 1);
    var e = Effects{};
    const bank = area.bridges()[0].deck(0, 0.05);
    try std.testing.expect(!area.groundMap().wet(bank.x, bank.z));
    try std.testing.expect(e.mucus(null, bank, v(1, 0, 0), 1, .goo, 0, area) == null);
    e.stain(deck, v(1, 0, 0), 0.06, .blood, area);
    try std.testing.expectEqual(@as(usize, 0), e.next_stain);
    const falling = Particle{ .kind = .blood, .pos = deck.add(v(0, 0.01, 0)), .velocity = v(0, -5, 0), .life = 1, .size = 0.06 };
    e.particles[0] = falling;
    e.particles[1] = falling;
    e.particles[1].kind = .spark;
    e.particles[2] = falling;
    e.particles[2].pos.y = ground + 0.01;
    e.update(0.02, area);
    try std.testing.expectEqual(@as(f32, 0), e.particles[0].life);
    try std.testing.expect(e.particles[1].bounced);
    try std.testing.expectApproxEqAbs(arena.floor_y + deck.y, e.particles[1].pos.y, 0.001);
    try std.testing.expectEqual(@as(usize, 1), e.next_stain);
    try std.testing.expectApproxEqAbs(ground + stain_lift, e.stains[0].pos.y, 0.001);
}

test "a sloped deck catches uphill spray and fades what lands on it" {
    const area = try @import("game_fixture.zig").landedBridge();
    defer area.destroy();
    const span = &area.loaded_layout.bridges.slice()[0];
    span.tip.y = span.root.y + span.run * arena.bridge.max_grade * 0.9;
    const deck = span.deck(0, 0.5);
    const uphill = span.deck(0, 1).subtract(span.deck(0, 0));
    const forward = calc.directionOrFacing(uphill, uphill).scale(3);
    var e = Effects{};
    e.particles[0] = .{ .kind = .spark, .pos = deck.add(v(0, 0.005, 0)), .velocity = v(forward.x, -0.5, forward.z), .life = 1, .size = 0.06 };
    e.update(0.02, area);
    const spark = e.particles[0];
    try std.testing.expect(spark.bounced and spark.pos.y >= arena.floor_y + deck.y);
    try std.testing.expectApproxEqAbs(arena.floor_y + area.walkingHeight(spark.pos), spark.pos.y, 0.001);

    const dust = Particle{ .kind = .dust, .pos = deck.add(v(0, arena.floor_y + 0.01, 0)), .velocity = v(0, -5, 0), .life = 1 };
    try std.testing.expectApproxEqAbs(@as(f32, 0.01 / (5 * 0.16)), dust.visualLife(area), 0.001);
}

test "an uphill spark bounces where its flight meets the ramp" {
    const area = try arena.testArena();
    defer area.destroy();
    var w = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer w.deinit();
    try area.loadEditor(&w);
    var e = Effects{};
    const base = area.floorAt(6, 2);
    const start = v(6, base + 0.01, 2);
    e.particles[0] = .{ .kind = .spark, .pos = start, .velocity = v(0, -0.5, 3), .life = 1 };
    e.particles[1] = .{ .kind = .spark, .pos = start, .velocity = v(0, 0.8, 3), .life = 1 };
    e.update(0.02, area);
    const spark = e.particles[0];
    try std.testing.expect(spark.bounced);
    try std.testing.expect(spark.pos.z > start.z and spark.pos.z < start.z + 0.06);
    try std.testing.expectApproxEqAbs(area.floorAt(spark.pos.x, spark.pos.z), spark.pos.y, 0.0001);
    try std.testing.expectApproxEqAbs(start.y - (spark.pos.z - start.z) * 0.78 / 3, spark.pos.y, 0.0001);
    try std.testing.expect(e.particles[1].bounced);
    e.update(0.02, area);
    try std.testing.expect(e.particles[1].life > 0);
    const rising = e.particles[1].pos;
    try std.testing.expect(rising.y > area.floorAt(rising.x, rising.z));
}

test "thrown debris keeps its spin into a landing and comes to rest flat" {
    const area = try arena.testArena();
    defer area.destroy();
    const dt = @import("sim_time.zig").tick;
    var e = Effects{};
    for (e.particles[0..16], 0..) |*p, i| p.* = .{ .kind = .board, .pos = v(0, arena.floor_y + 0.4, 0), .velocity = v(0, 2, 0), .life = 3, .max_life = 3, .seed = 0.39 * @as(f32, @floatFromInt(i)) };
    while (e.particles[0].life > 1) {
        var before: [16]f32 = undefined;
        for (&before, e.particles[0..16]) |*angle, p| angle.* = p.tumble();
        e.update(dt, area);
        for (before, e.particles[0..16]) |angle, p| try std.testing.expect(@abs(p.tumble() - angle) <= Particle.spin * dt + 0.0001);
    }
    for (e.particles[0..16]) |p| try std.testing.expect(p.settled() and @abs(@sin(p.tumble())) < 0.0001);
}

test "a slam stain needs support inside its footprint at a faceted pit" {
    const area = try arena.testArena();
    defer area.destroy();
    var map = @import("world.zig").World{};
    const pit = @import("terrain.zig").cellAt(0.25, 0.25).?;
    map.terrain.levels.put(pit, -1);
    try area.loadEditor(&map);
    try std.testing.expect(area.groundMap().corners.at(pit) != 0);
    try std.testing.expect(area.rise(0.25, 0.25) < area.rise(-0.03, -0.03));
    var e = Effects{};
    const center = v(-0.03, 0, -0.03);
    e.stain(center, zero, @import("golem.zig").slam_stain, .mud, area);
    try std.testing.expectEqual(@as(usize, 0), e.next_stain);
    e.stain(center, zero, 0.02, .mud, area);
    try std.testing.expectEqual(@as(usize, 1), e.next_stain);
}

test "floor stains fade gradually and reused slots start fresh" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = Effects{};
    e.stain(zero, v(1, 0, 0), 0.06, .blood, area);
    try std.testing.expectEqual(@as(f32, 0), e.stains[0].opacity());
    e.update(Stain.lifetime / 4, area);
    const visible = e.stains[0].opacity();
    try std.testing.expect(visible > 0);
    e.update(Stain.lifetime / 2, area);
    try std.testing.expect(e.stains[0].opacity() > 0 and e.stains[0].opacity() < visible);
    e.update(Stain.lifetime, area);
    try std.testing.expectEqual(@as(f32, 0), e.stains[0].opacity());
    for (0..e.stains.len) |_| e.stain(zero, v(1, 0, 0), 0.06, .blood, area);
    try std.testing.expectEqual(@as(f32, 0), e.stains[0].opacity());
    e.update(Stain.lifetime / 4, area);
    try std.testing.expectEqual(visible, e.stains[0].opacity());
}

test "a wading ripple fades in, widens and fades out" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = Effects{};
    e.ripple(zero, 0.4, .footstep);
    const r = &e.ripples[0];
    try std.testing.expectEqual(@as(f32, 0), r.opacity());
    var widest = r.radius();
    e.update(r.span * 0.2, area);
    const early = r.opacity();
    try std.testing.expect(early > 0 and early <= 1 and r.radius() > widest);
    widest = r.radius();
    e.update(r.span * 0.6, area);
    try std.testing.expect(r.opacity() > 0 and r.opacity() < early and r.radius() > widest);
    e.update(r.span, area);
    try std.testing.expectEqual(@as(f32, 0), r.opacity());
}

test "shallows throw low droplets and only water makes footstep rings" {
    for (std.enums.values(arena.terrain.WaterKind)) |water| {
        var effects = Effects{};
        const pool = v(2, 0, -3);
        effects.wade(pool, water);
        var drops: usize = 0;
        var peak: f32 = 0;
        for (&effects.particles) |*p| {
            if (p.life <= 0) continue;
            drops += 1;
            try std.testing.expectEqual(Effects.splashKind(water), p.kind);
            try std.testing.expectEqual(if (water == .clear) null else water, Effects.dyedLiquid(p.kind));
            try std.testing.expectEqual(pool, p.source);
            peak = @max(peak, p.pos.y + p.velocity.y * p.velocity.y / (2 * splash_style.gravity));
            try std.testing.expect(p.life < 0.25 and calc.dotXZ(p.pos.subtract(pool), p.velocity) > 0);
        }
        try std.testing.expectEqual(@as(usize, Effects.wade_drops), drops);
        try std.testing.expect(peak > 0.06 and peak < 0.11);
        const ring = effects.ripples[0];
        if (water == .lava) {
            try std.testing.expectEqual(0, ring.life);
            continue;
        }
        try std.testing.expect(ring.source == .footstep and ring.strength >= 0.72);
        try std.testing.expect(ring.life > 0 and ring.pos.y == 0);
        try std.testing.expect(@abs(ring.pos.x - pool.x) <= 0.08 and @abs(ring.pos.z - pool.z) <= 0.08);
    }
}

test "a popped bubble releases its liquid's gas, which rises and spreads before it dissipates" {
    for (std.enums.values(Belch.Liquid)) |liquid| try checkBelch(liquid);
}

fn checkBelch(liquid: Belch.Liquid) !void {
    const area = try arena.testArena();
    defer area.destroy();
    const dt = @import("sim_time.zig").tick;
    var e = Effects{};
    e.belch(zero, liquid);
    const swelling = e.belches[0].progress();
    e.update(dt, area);
    try std.testing.expect(e.belches[0].progress() > swelling and e.ripples[0].life == 0);
    while (e.belches[0].life > 0) e.update(dt, area);
    try std.testing.expect(e.ripples[0].life > 0);
    var puffs: usize = 0;
    var initial_height: f32 = 0;
    var initial_reach: f32 = 0;
    for (&e.particles) |*p| if (p.life > 0 and p.kind == liquid.gas()) {
        puffs += 1;
        initial_height = @max(initial_height, p.pos.y);
        initial_reach = @max(initial_reach, calc.lengthXZ(p.pos));
    };
    try std.testing.expectEqual(@as(usize, Belch.puffs), puffs);
    for (0..72) |_| e.update(dt, area);
    var reach: f32 = 0;
    for (&e.particles) |*p| if (p.kind == liquid.gas()) {
        try std.testing.expect(p.life / p.max_life > 0.5 and p.pos.y > initial_height);
        reach = @max(reach, calc.lengthXZ(p.pos));
    };
    try std.testing.expect(reach > initial_reach + 0.12);
    for (0..144) |_| e.update(dt, area);
    for (&e.particles) |*p| if (p.kind == liquid.gas()) try std.testing.expectEqual(@as(f32, 0), p.life);
}

test "every stain starts transparent and grows during its first frames" {
    const dt = @import("sim_time.zig").tick;
    for (std.enums.values(Stain.Mark)) |mark| {
        var stain = Stain{ .mark = mark, .life = Stain.lifetime };
        try std.testing.expectEqual(@as(f32, 0), stain.opacity());
        stain.life -= dt;
        const first = stain.opacity();
        stain.life -= dt;
        try std.testing.expect(first > 0 and first < stain.opacity());
    }
}

test "particles sample the rim at the instant they cross the floor" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = Effects{};
    for ([_]f32{ 1, -1 }, 0..) |sign, i| {
        e.particles[i] = .{
            .kind = .blood,
            .pos = v(area.halfX() - sign * 0.015, arena.floor_y + 0.001, 0),
            .velocity = v(sign * 4, -1, 0),
            .life = 1,
            .size = 0.08,
        };
    }
    e.update(@import("sim_time.zig").tick, area);
    try std.testing.expectEqual(@as(usize, 1), e.next_stain);
    try std.testing.expectEqual(@as(f32, 0), e.particles[0].life);
    try std.testing.expect(e.stains[0].pos.x < area.halfX() and e.particles[1].pos.y < arena.floor_y);
}

test "a full pool replaces the particle and stain nearest to gone" {
    var e = Effects{};
    for (&e.particles) |*p| p.* = .{ .life = 1, .max_life = 1 };
    e.particles[37].life = 0.1;
    e.push(.{ .life = 2, .kind = .spark });
    try std.testing.expectEqual(Kind.spark, e.particles[37].kind);
    for (&e.stains) |*s| s.life = Stain.lifetime;
    e.stains[12].life = 1;
    const slot = Effects.claim(&e.stains, &e.next_stain);
    try std.testing.expectEqual(@as(usize, 12), slot);
}
