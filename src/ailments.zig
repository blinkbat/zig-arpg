const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const foe_model = @import("foe.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const calc = @import("calc.zig");

const V = rl.Vector3;
const v = V.init;
const tick = sim_time.tick;
const countDown = sim_time.countDown;
const ticksOf = sim_time.ticksOf;
const Poison = foe_model.Poison;

const zero = calc.zero;

pub const hit_buildup: f32 = 0.6;
pub const environmental_poison = Poison{ .per_second = 6.25, .duration = 12 };
pub const burning = foe_model.Ailment{ .per_second = 20, .duration = 5 };
pub const flame_buildup_per_second: f32 = 1;
pub const lava_damage_per_second: f32 = 10;
pub const lava_buildup_per_second: f32 = 0.5;
pub const murkwater_buildup_per_second: f32 = 0.25;
pub const blindness = foe_model.Ailment{ .per_second = 0, .duration = 9.5 };
pub const confusion = foe_model.Ailment{ .per_second = 0, .duration = 6 };
pub const spore_buildup_per_second: f32 = 0.42;
pub const flash_dose: f32 = 1.5;
pub const blindness_lift: f32 = 1.5;

const Buildup = struct {
    fraction: f32 = 0,
    delay: f32 = 0,

    fn add(b: *Buildup, dose: f32) bool {
        b.fraction += dose;
        if (b.fraction >= 1 - 0.00001) {
            b.* = .{};
            return true;
        }
        b.delay = 2;
        return false;
    }

    fn decay(b: *Buildup) void {
        if (b.delay > 0) {
            countDown(&b.delay);
        } else if (b.fraction > 0) {
            sim_time.countDownBy(&b.fraction, 0.125);
        }
    }
};

pub const TimedAilment = struct {
    remaining: f32 = 0,
    tuning: foe_model.Ailment = .{ .per_second = 0, .duration = 0 },
    buildup: Buildup = .{},
    debt: sim_time.Debt = .{},

    pub fn add(a: *TimedAilment, effect: foe_model.Ailment, dose: f32) void {
        if (!a.active() and a.buildup.add(dose)) a.start(effect);
    }

    pub fn start(a: *TimedAilment, effect: foe_model.Ailment) void {
        a.tuning = effect;
        a.remaining = effect.duration;
    }

    pub fn active(a: *const TimedAilment) bool {
        return a.remaining > 0;
    }

    pub fn fraction(a: *const TimedAilment) f32 {
        return if (a.active()) a.remaining / a.tuning.duration else a.buildup.fraction;
    }

    pub fn advance(a: *TimedAilment) u8 {
        countDown(&a.remaining);
        const paid = a.debt.drain(a.tuning.per_second);
        if (!a.active()) a.debt = .{};
        return paid;
    }
};

pub const WeaponAilments = struct {
    poison: TimedAilment = .{},
    bleed: TimedAilment = .{},
    burning: TimedAilment = .{},

    pub const Kind = enum {
        poison,
        bleed,
        burning,

        pub fn effect(kind: Kind) foe_model.Ailment {
            return switch (kind) {
                .poison => .{ .per_second = 3, .duration = 8 },
                .bleed => .{ .per_second = 8, .duration = 3 },
                .burning => .{ .per_second = 5, .duration = 4 },
            };
        }
    };

    pub fn apply(a: *WeaponAilments, kind: Kind, marks: *Indicators) void {
        a.applyDose(kind, hit_buildup, marks);
    }

    pub fn applyDose(a: *WeaponAilments, kind: Kind, dose: f32, marks: *Indicators) void {
        const effect = kind.effect();
        switch (kind) {
            inline else => |k| {
                const status = &@field(a, @tagName(k));
                if (status.active()) return;
                status.add(effect, dose);
                if (status.active()) marks.show(@field(Indicators.Kind, @tagName(k)), effect.duration);
            },
        }
    }

    pub fn advance(a: *WeaponAilments, f: *const foe_model.Foe) f64 {
        var damage: f64 = 0;
        inline for (comptime std.enums.values(Kind)) |k| {
            const status = &@field(a, @tagName(k));
            if (status.active()) {
                damage += f.resisted(if (k == .burning) .fire else null, @floatFromInt(status.advance()));
            } else status.buildup.decay();
        }
        return damage;
    }
};

pub const Indicators = struct {
    pub const fade_time: f32 = 0.15;
    pub const Kind = enum { poison, bleed, blinded, confused, burning };
    comptime {
        var timed = 0;
        for (std.meta.fields(AilmentState)) |field| timed += @intFromBool(field.type == TimedAilment);
        if (timed != std.meta.fields(Kind).len) @compileError("each TimedAilment in AilmentState needs an Indicators.Kind");
    }
    pub const Timer = struct {
        left: f32 = 0,
        age: f32 = 0,

        pub fn opacity(t: Timer) f32 {
            return calc.ease(@min(t.left, t.age), 0, fade_time);
        }
    };
    timers: std.EnumArray(Kind, Timer) = .initFill(.{}),

    pub fn show(a: *Indicators, kind: Kind, seconds: f32) void {
        const t = a.timers.getPtr(kind);
        if (t.left == 0) t.age = 0;
        t.left = @max(t.left, seconds);
    }

    pub fn advance(a: *Indicators) void {
        for (&a.timers.values) |*t| {
            if (t.left == 0) continue;
            countDown(&t.left);
            t.age += tick;
        }
    }

    pub fn active(a: *const Indicators) bool {
        for (a.timers.values) |t| if (t.left > 0) return true;
        return false;
    }

    pub fn opacity(a: *const Indicators, kind: Kind) f32 {
        return a.timers.get(kind).opacity();
    }

    pub fn hero(a: *const AilmentState) Indicators {
        var out = Indicators{};
        inline for (comptime std.enums.values(Kind)) |k| {
            const status = &@field(a, @tagName(k));
            if (status.active()) out.timers.set(k, .{ .left = status.remaining, .age = status.tuning.duration - status.remaining });
        }
        return out;
    }
};

test "foe status marks fade in, survive a refresh and fade out independently" {
    var marks = Indicators{};
    for (std.enums.values(Indicators.Kind)) |kind| {
        marks.show(kind, 0.5);
        try std.testing.expectEqual(0, marks.opacity(kind));
        for (0..ticksOf(0.08)) |_| marks.advance();
        try std.testing.expect(marks.opacity(kind) > 0 and marks.opacity(kind) < 1);
        for (0..ticksOf(0.1)) |_| marks.advance();
        marks.show(kind, 1);
        try std.testing.expectEqual(1, marks.opacity(kind));
        for (0..ticksOf(0.92)) |_| marks.advance();
        try std.testing.expect(marks.opacity(kind) > 0 and marks.opacity(kind) < 1);
        for (0..ticksOf(0.1)) |_| marks.advance();
        try std.testing.expect(!marks.active());
    }
}

pub const AilmentState = struct {
    poison: TimedAilment = .{},
    bleed: TimedAilment = .{},
    blinded: TimedAilment = .{},
    confused: TimedAilment = .{},
    burning: TimedAilment = .{},
    spurt: f32 = 0,

    pub fn decayBuildup(a: *AilmentState) void {
        inline for (std.meta.fields(AilmentState)) |field| {
            if (field.type == TimedAilment) @field(a, field.name).buildup.decay();
        }
    }

    pub fn sightLoss(a: *const AilmentState) f32 {
        return calc.ease(a.blinded.remaining, 0, blindness_lift);
    }
};

test "each cloud starts at age zero and expires at its own lifetime" {
    for (std.enums.values(GasCloud.Kind)) |kind| {
        var cloud = GasCloud{ .kind = kind, .remaining = kind.duration() };
        try std.testing.expectEqual(@as(f32, 0), cloud.age());
        const lifetime = cloud.timeLeft();
        cloud.remaining = 0;
        try std.testing.expectEqual(lifetime, cloud.age());
    }
}

pub const GasCloud = struct {
    pub const pulse_time: f32 = 0.5;
    pub const Kind = enum {
        poison,
        spores,
        vial,
        smoke,

        pub fn duration(kind: Kind) u16 {
            return switch (kind) {
                .smoke => smoke_lifetime,
                .poison, .vial => lifetime,
                .spores => spore_lifetime,
            };
        }
    };
    pub const poison_seconds = 8;
    pub const lifetime: u16 = ticksOf(poison_seconds);
    pub const spore_lifetime: u16 = ticksOf(6);
    pub const smoke_seconds = 6;
    pub const smoke_radius: f32 = 3;
    const smoke_lifetime: u16 = ticksOf(smoke_seconds);
    const smoke_height: f32 = 2.4;
    const seen_through_smoke: f32 = 1.6;
    pub const interval: u16 = ticksOf(pulse_time);
    pub const damage: u16 = 15;
    pub const foe_damage: u8 = 5;
    pub const poison_dose: f32 = 0.2;
    seed: u32 = 0,
    pos: V = zero,
    remaining: u16 = 0,
    kind: Kind = .poison,

    pub fn age(c: GasCloud) f32 {
        const total = c.kind.duration();
        return @as(f32, @floatFromInt(total - c.remaining)) * tick;
    }

    pub fn timeLeft(c: GasCloud) f32 {
        return @as(f32, @floatFromInt(c.remaining)) * tick;
    }

    pub fn radius(c: GasCloud) f32 {
        if (c.kind == .smoke) return smoke_radius * calc.ease(c.age(), 0, 0.35) * std.math.lerp(0.6, 1, calc.ease(c.timeLeft(), 0, 0.8));
        if (c.kind == .spores) return 2.6 * calc.ease(c.age(), 0, 0.5) * std.math.lerp(0.55, 1, calc.ease(c.timeLeft(), 0, 0.6));
        const t = calc.ramp(c.age(), 0, 2.5);
        const spread = 0.5 + 3.25 * t * (2 - t);
        return if (c.kind == .vial) 0.6 * spread else spread;
    }

    pub fn hides(c: GasCloud, from: V, to: V) bool {
        if (c.kind != .smoke or c.remaining == 0 or calc.distXZ(from, to) <= seen_through_smoke) return false;
        const nearest = calc.closestPointXZ(from, to, c.pos, 0, 1);
        return @abs(nearest.y - c.pos.y) < smoke_height and calc.distXZ(nearest, c.pos) < c.radius();
    }

    pub fn covers(c: GasCloud, pos: V, area: *arena.Arena) bool {
        return c.remaining > 0 and combat.radialReach(c.pos, pos, c.radius(), area);
    }
};

test "bloat gas rolls past three meters and still covers its rim after seven seconds" {
    const area = try arena.testArena();
    defer area.destroy();
    var cloud = GasCloud{ .remaining = GasCloud.lifetime };
    const edge = v(3.7, 0, 0);
    try std.testing.expect(!cloud.covers(edge, area));
    cloud.remaining -= comptime ticksOf(1);
    try std.testing.expect(cloud.radius() > 2 and cloud.radius() < 3);
    cloud.remaining -= comptime ticksOf(6);
    try std.testing.expect(cloud.covers(edge, area));
    try std.testing.expect(!cloud.covers(v(3.8, 0, 0), area));
}
