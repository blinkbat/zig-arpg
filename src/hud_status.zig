const hud = @import("hud.zig");
const hud_equipment = @import("hud_equipment.zig");
const hud_meters = @import("hud_meters.zig");
const std = @import("std");
const rl = @import("raylib");
const sim = @import("game.zig");
const ailment_model = @import("ailments.zig");
const Buff = @import("consumables.zig").Buff;
const mother_lantern = @import("mother_lantern.zig");
const hazard_model = @import("lantern_hazards.zig");
const wardrobe = @import("wardrobe.zig");
const foe_model = @import("foe.zig");
const combat = @import("combat.zig");
const art = @import("hud_art.zig");
const calc = @import("calc.zig");
const v2 = rl.Vector2.init;
const col = rl.Color.init;
const withAlpha = art.withAlpha;

const root_pale = art.faded(wardrobe.Part.lantern_bulbs.color(), 0.85);
const blind_pale = art.faded(wardrobe.hexColor(mother_lantern.flash_tint, 255), 0.85);
pub const stun_amber = col(214, 162, 64, 255);
pub const stun_glow = col(255, 222, 120, 255);
pub const dizzy = struct {
    const count = 3;
    const orbit = v2(22, 6);
    pub const rise: f32 = 17;
    const radius: f32 = 7;
    const spin: f32 = 5.2;
    const twirl: f32 = 1.6;
    const inner: f32 = 0.45;
};

fn star(c: rl.Vector2, r: f32, turn: f32, color: rl.Color) void {
    const tips = 5;
    var points: [2 * tips + 2]rl.Vector2 = undefined;
    points[0] = c;
    for (points[1..], 0..) |*p, k| {
        const a = turn + std.math.pi * @as(f32, @floatFromInt(k)) / tips;
        const reach = if (k % 2 == 0) r else dizzy.inner * r;
        p.* = v2(c.x + reach * @cos(a), c.y - reach * @sin(a));
    }
    rl.drawTriangleFan(&points, color);
}

pub fn stars(over: rl.Vector2, time: f32, visibility: f32) void {
    for (0..dizzy.count) |i| {
        const angle = time * dizzy.spin + std.math.tau * @as(f32, @floatFromInt(i)) / dizzy.count;
        const near = 0.5 + 0.5 * @sin(angle);
        const at = v2(over.x + dizzy.orbit.x * @cos(angle), over.y - dizzy.rise + dizzy.orbit.y * @sin(angle));
        star(at, dizzy.radius * (0.7 + 0.3 * near), angle * dizzy.twirl, stun_glow.fade(visibility * (0.55 + 0.45 * near)));
    }
}

pub const Indicators = ailment_model.Indicators;

pub fn statusMote(kind: Indicators.Kind, t: f32, i: usize) rl.Vector2 {
    const seed = @as(f32, @floatFromInt(i));
    const angle = calc.goldenTurn(t * 3.9, i);
    return switch (kind) {
        .poison => v2(19 * @sin(seed * 2.13) + 5 * @sin(angle + 2 * t), -4 - (29 + 8 * @cos(seed)) * t),
        .burning => v2(
            14 * @sin(3.81 * seed) + 5 * @sin(angle + 2.2 * t) + 9 * t * @cos(seed),
            -2 - (29 + 12 * @sin(1.74 * seed)) * t - 6 * t * t,
        ),
        .bleed => v2(18 * @sin(seed * 1.81) + 5 * t * @cos(seed), -36 - 5 * @sin(seed) + (27 + 4 * @cos(angle * 0.24)) * t * t),
        .blinded => v2((15 + 12 * t) * @cos(angle), 2 + 8 * @sin(angle) - 22 * t),
        .confused => v2(dizzy.orbit.x * @cos(t), -dizzy.rise - 6 + dizzy.orbit.y * @sin(t) + 3 * @sin(t * 3 + seed)),
    };
}

pub fn moteCount(kind: Indicators.Kind) usize {
    return switch (kind) {
        .confused => dizzy.count,
        .poison => 6,
        .burning => 8,
        .bleed => 4,
        .blinded => 11,
    };
}

pub fn moteFade(t: f32) f32 {
    return calc.window(t, 0, 0.14, 0.76, 1);
}

const Mote = struct {
    t: f32,
    seed: usize,
    size: f32 = 1,
    intensity: f32 = 1,
};

pub fn moteAt(kind: Indicators.Kind, time: f32, i: usize, actor: usize) Mote {
    const n: f32 = @floatFromInt(i);
    const offset = n / @as(f32, @floatFromInt(moteCount(kind)));
    if (kind == .confused) return .{ .t = time * 3.4 + std.math.tau * offset, .seed = i };
    if (kind == .blinded) return .{ .t = @mod(time * 1.25 + offset, 1), .seed = i };
    const clock = time + 0.371 * @as(f32, @floatFromInt(actor));
    const lap = switch (kind) {
        .burning => clock * (if (i < 4) @as(f32, 1.28) else 1.97) + 2 * offset + 0.14 * @sin(clock * 4.9 + n * 3.8),
        .poison => clock * (if (i < 3) @as(f32, 1.06) else 1.41) + 2 * offset + 0.073 * @sin(clock * 3.1 + n * 4.9),
        .bleed => clock * 1.24 + offset + 0.052 * @sin(clock * 5.4 + n * 4.3),
        else => unreachable,
    };
    const cycle: usize = @intFromFloat(@mod(@floor(lap), 4096));
    var random = std.Random.SplitMix64.init(i + 8 * (cycle + 4096 * actor) + @as(usize, @intFromEnum(kind)) * 0x1000000);
    const bits = random.next();
    return .{
        .t = @mod(lap, 1),
        .seed = @intCast(bits & 0xfff),
        .size = 0.68 + 0.63 * @as(f32, @floatFromInt((bits >> 12) & 255)) / 255,
        .intensity = 0.61 + 0.39 * @as(f32, @floatFromInt((bits >> 20) & 255)) / 255,
    };
}

pub fn drawIndicators(font: rl.Font, status: *const Indicators, over: rl.Vector2, time: f32, visibility: f32, actor: usize) void {
    for (std.enums.values(Indicators.Kind)) |kind| {
        const alpha = visibility * status.opacity(kind);
        if (alpha <= 0) continue;
        for (0..moteCount(kind)) |i| {
            const n: f32 = @floatFromInt(i);
            const mote = moteAt(kind, time, i, actor);
            const t = mote.t;
            const seed = mote.seed;
            const at = over.add(statusMote(kind, t, seed));
            const fade = alpha * moteFade(t) * mote.intensity;
            switch (kind) {
                .confused => {
                    const near = 0.5 + 0.5 * @sin(t);
                    const size = 22 + 6 * near;
                    const origin = rl.measureTextEx(font, "?", size, 0).scale(0.5);
                    const tilt = 26 * @sin(t * 1.7 + n);
                    const opacity = alpha * (0.67 + 0.33 * near);
                    for ([_]rl.Vector2{ v2(1, 1), v2(-1, 1), v2(0, -1) }) |d|
                        rl.drawTextPro(font, "?", at.add(d), origin, tilt, size, 0, col(43, 27, 93, 255).fade(opacity));
                    rl.drawTextPro(font, "?", at, origin, tilt, size, 0, col(214, 204, 255, 255).fade(opacity));
                },
                .bleed => {
                    const c = col(184, 39, 48, 255).fade(fade);
                    const r = 3.1 * mote.size;
                    const tip = v2(0, -r * (1.62 + 1.56 * t));
                    rl.drawCircleV(at, r + 1, col(82, 20, 34, 255).fade(fade));
                    rl.drawCircleV(at, r, c);
                    rl.drawTriangle(at.add(tip), at.add(v2(-r, 0)), at.add(v2(r, 0)), c);
                },
                .blinded => {
                    const r = 3.8 + 2 * @sin(t * std.math.pi + n);
                    rl.drawPoly(at, 7, r + 1, 60 * t, col(110, 86, 135, 255).fade(fade * 0.55));
                    rl.drawPoly(at, 7, r, 60 * t, col(27, 15, 49, 255).fade(fade));
                },
                .burning => {
                    const phase = calc.golden_angle * @as(f32, @floatFromInt(seed));
                    const burst = calc.window(t, 0, 0.18, 0.26, 0.53 + 0.15 * @sin(phase));
                    const size = (2.63 + 1.29 * burst) * mote.size * (1 - 0.46 * t);
                    const sway = @sin(phase + 9 * t);
                    const tip = v2(size * sway, -size * (1.32 + 1.36 * burst + 0.45 * @cos(phase * 3 + 12 * t)));
                    const rim = col(224, 132, 74, 255).fade(fade);
                    const core = col(255, 223, 159, 255).fade(fade);
                    rl.drawTriangle(at.add(tip), at.add(v2(-size, 0)), at.add(v2(size, 0)), rim);
                    rl.drawCircleV(at, size, rim);
                    rl.drawCircleV(at, size * 0.66, core);
                },
                .poison => {
                    const phase = calc.golden_angle * @as(f32, @floatFromInt(seed));
                    const pop = calc.ramp(t, 0.73 + 0.06 * @sin(phase), 1);
                    const r = (2.4 + 2.1 * t) * mote.size * (1 - pop);
                    const c = col(139, 167, 103, 255).fade(fade);
                    rl.drawCircleV(at, r + 1, col(54, 76, 49, 255).fade(fade));
                    rl.drawCircleV(at, r, c);
                    if (pop > 0) for (0..2 + seed % 3) |j| {
                        const a = calc.goldenTurn(phase, j);
                        rl.drawCircleV(at.add(v2(@cos(a), @sin(a)).scale(3 + (5 + 2 * @sin(a)) * pop)), 1.5, c);
                    };
                },
            }
        }
    }
}

pub const StatusMeter = struct {
    reveal: hud_meters.Reveal = .{},
    fraction: f32 = 0,
    text: [:0]const u8 = "",

    pub fn update(status: *StatusMeter, g: *const sim.Game, ailment: *const ailment_model.TimedAilment, active_label: [:0]const u8, buildup_label: [:0]const u8) f32 {
        return status.follow(g, if (ailment.active()) active_label else if (ailment.buildup.fraction > 0) buildup_label else null, ailment.fraction());
    }

    pub fn follow(status: *StatusMeter, g: *const sim.Game, wanted: ?[:0]const u8, fraction: f32) f32 {
        const text = if (g.state == .playing) wanted else null;
        const opacity = status.reveal.update(g, text != null);
        if (text) |value| {
            status.text = value;
            status.fraction = fraction;
        }
        return opacity;
    }

    pub fn draw(status: *const StatusMeter, font: rl.Font, bar: rl.Rectangle, color: rl.Color, opacity: f32) void {
        if (opacity == 0) return;
        hud_meters.meter(bar, status.fraction, color, 0, opacity);
        art.engraved(font, status.text, bar.x + bar.width / 2, bar.y - status_label_rise, 19, 0.5, art.faded(hud.parchment, opacity));
    }
};

const status_width: f32 = 144;
const status_height: f32 = 7;
const status_label_rise: f32 = 25;
const poison_rise: f32 = 62;
const bleed_rise: f32 = 57;
const root_rise: f32 = 158;
const status_gap: f32 = 16;
const status_clearance: f32 = 12;

const upper_rise = (root_rise + poison_rise) / 2;
const confusion_violet = wardrobe.hexColor(0x9987f4, 255);
const burn_orange = wardrobe.hexColor(0xff8938, 255);

pub const Status = enum { poison, bleed, blind, confusion, root, burning };

const StatusLook = struct {
    ailment: ?Indicators.Kind,
    active: [:0]const u8 = "",
    buildup: [:0]const u8 = "",
    immunity: ?struct { buff: Buff, label: [:0]const u8 } = null,
    color: rl.Color,
    column: f32 = 0,
    rise: f32,
};

pub const status_looks = std.EnumArray(Status, StatusLook).init(.{
    .poison = .{ .ailment = .poison, .active = "Poisoned", .buildup = "Poison buildup", .immunity = .{ .buff = .poison_immunity, .label = "Poison immunity" }, .color = hud.poison, .rise = poison_rise },
    .bleed = .{ .ailment = .bleed, .active = "Bleeding", .buildup = "Bleed buildup", .immunity = .{ .buff = .bleed_immunity, .label = "Bleed immunity" }, .color = hud.blood_edge, .column = 1, .rise = bleed_rise },
    .blind = .{ .ailment = .blinded, .active = "Blinded", .buildup = "Blind buildup", .color = blind_pale, .column = -1, .rise = bleed_rise },
    .confusion = .{ .ailment = .confused, .active = "Confused", .buildup = "Confusion buildup", .color = confusion_violet, .rise = upper_rise },
    .root = .{ .ailment = null, .active = "Rooted", .color = root_pale, .rise = root_rise },
    .burning = .{ .ailment = .burning, .active = "Burning", .buildup = "Burn buildup", .color = burn_orange, .column = 1, .rise = upper_rise },
});

pub const StatusSign = struct {
    label: f32 = 0,
    effect: Indicators.Timer = .{},

    pub const hold = 1;
    pub const effect_start = hold + Indicators.fade_time;

    fn from(timer: Indicators.Timer) StatusSign {
        return .{
            .label = timer.opacity() * (1 - calc.ease(timer.age, hold, effect_start)),
            .effect = .{ .left = timer.left, .age = @max(0, timer.age - effect_start) },
        };
    }

    pub fn stun(f: *const foe_model.Foe) StatusSign {
        if (f.state != .stunned) return .{};
        const duration = f.stunDuration(1);
        const left = f.stunLevel() * duration;
        return from(.{ .age = duration - left, .left = left });
    }
};

pub const HeroSigns = struct {
    marks: Indicators,
    labels: std.EnumArray(Status, f32) = .initFill(0),

    pub fn of(ailments: *const ailment_model.AilmentState, root: f32) HeroSigns {
        var signs = HeroSigns{ .marks = Indicators.hero(ailments) };
        inline for (comptime std.enums.values(Status)) |status| {
            const look = comptime status_looks.get(status);
            if (look.ailment) |kind| {
                const timer = signs.marks.timers.getPtr(kind);
                const sign = StatusSign.from(timer.*);
                signs.labels.set(status, sign.label);
                timer.* = sign.effect;
            } else signs.labels.set(status, StatusSign.from(.{ .age = hazard_model.root_time - root, .left = root }).label);
        }
        return signs;
    }

    pub fn title(comptime status: Status) [:0]const u8 {
        const name = comptime status_looks.get(status).active ++ "!";
        const upper = comptime blk: {
            var text: [name.len:0]u8 = undefined;
            for (name, 0..) |c, i| text[i] = std.ascii.toUpper(c);
            break :blk text;
        };
        return &upper;
    }
};

pub const CombatLabel = struct {
    text: [:0]const u8,
    color: rl.Color,

    pub const size = 16;
    pub const step = size + 5;
    pub const staggered = CombatLabel{ .text = "STAGGERED!", .color = stun_glow };

    pub fn statusY(over: rl.Vector2) f32 {
        return over.y - dizzy.rise - size / 2;
    }

    pub fn aboveMarks(over: rl.Vector2) f32 {
        return over.y - 70;
    }

    pub fn feedback(kind: combat.Feedback) ?CombatLabel {
        return .{
            .text = kind.banner() orelse return null,
            .color = if (kind == .parry) col(162, 214, 247, 255) else hud.flashAmber(1),
        };
    }

    pub fn ailment(comptime status: Status) CombatLabel {
        const tint = status_looks.get(status).color;
        return .{ .text = HeroSigns.title(status), .color = rl.colorLerp(withAlpha(tint, 255), hud.ivory, 0.45) };
    }

    pub fn draw(self: CombatLabel, font: rl.Font, x: f32, y: f32, opacity: f32) void {
        art.engraved(font, self.text, x, y, size, 2, art.faded(self.color, opacity));
    }
};

const status_columns: f32 = columns: {
    var widest: f32 = 0;
    for (status_looks.values) |look| widest = @max(widest, @abs(look.column));
    break :columns 2 * widest + 1;
};

pub fn statusAt(w: f32, h: f32, status: Status) rl.Rectangle {
    const look = status_looks.get(status);
    if (look.ailment == null) return .init((w - status_width) / 2, h - look.rise, status_width, status_height);
    const flask = hud_equipment.equipmentSlot(h, .flask);
    const inset = flask.x + flask.width + status_clearance + hud_meters.meter_border_pad;
    const span = @min(status_width, @floor((w - 2 * inset - (status_columns - 1) * status_gap) / status_columns));
    return .init((w - span) / 2 + look.column * (span + status_gap), h - look.rise, span, status_height);
}

pub fn statusBounds(w: f32, h: f32, status: Status) rl.Rectangle {
    const at = statusAt(w, h, status);
    return .init(at.x - hud_meters.meter_border_pad, at.y - status_label_rise, at.width + 2 * hud_meters.meter_border_pad, status_label_rise + status_height + hud_meters.meter_border_pad);
}
