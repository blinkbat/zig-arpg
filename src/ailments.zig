const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const foe_model = @import("foe.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const calc = @import("calc.zig");

const V = rl.Vector3;
const v = V.init;
const ticks_per_second = sim_time.ticks_per_second;
const tick = sim_time.tick;
const countDown = sim_time.countDown;
const ticksOf = sim_time.ticksOf;
const distXZ = calc.distXZ;
const sameLevel = combat.sameLevel;
const clearTorso = combat.clearTorso;
const Poison = foe_model.Poison;
const Bleed = foe_model.Bleed;

const zero = V.init(0, 0, 0);

pub const hit_buildup: f32 = 0.6;
pub const environmental_poison = Poison{ .per_second = 1.25, .duration = 12 };
pub const murkwater_buildup_per_second: f32 = 0.25;
pub const blindness = foe_model.Ailment{ .per_second = 0, .duration = 9.5 };
pub const flash_dose: f32 = 1.5;
const blindness_lift: f32 = 1.5;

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
    debt: f32 = 0,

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
        a.debt += a.tuning.per_second;
        const whole = @floor(a.debt / ticks_per_second);
        a.debt = if (a.active()) a.debt - whole * ticks_per_second else 0;
        return @intFromFloat(@min(whole, 255));
    }
};

pub const AilmentState = struct {
    poison: TimedAilment = .{},
    bleed: TimedAilment = .{},
    blinded: TimedAilment = .{},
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

pub const GasCloud = struct {
    pub const lifetime: u16 = ticksOf(8);
    pub const interval: u16 = ticksOf(0.5);
    pub const damage: u8 = 3;
    pub const foe_damage: u8 = 1;
    pub const poison_dose: f32 = 0.2;
    seed: u32 = 0,
    pos: V = zero,
    remaining: u16 = 0,

    pub fn age(c: GasCloud) f32 {
        return @as(f32, @floatFromInt(lifetime - c.remaining)) * tick;
    }

    pub fn timeLeft(c: GasCloud) f32 {
        return @as(f32, @floatFromInt(c.remaining)) * tick;
    }

    pub fn radius(c: GasCloud) f32 {
        const t = calc.ramp(c.age(), 0, 2.5);
        return 0.5 + 3.25 * t * (2 - t);
    }

    pub fn covers(c: GasCloud, pos: V, area: *arena.Arena) bool {
        return sameLevel(c.pos, pos) and distXZ(c.pos, pos) <= c.radius() and clearTorso(c.pos, pos, area);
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
