const hud = @import("hud.zig");
const hud_status = @import("hud_status.zig");
const hud_dial = @import("hud_dial.zig");
const placement = @import("placement.zig");
const std = @import("std");
const rl = @import("raylib");
const sim = @import("game.zig");
const wardrobe = @import("wardrobe.zig");
const foe_model = @import("foe.zig");
const art = @import("hud_art.zig");
const calc = @import("calc.zig");
const panel = art.panel;
const smallBorder = art.smallBorder;
const col = rl.Color.init;
const withAlpha = art.withAlpha;
const fadeToward = calc.fadeToward;

pub const meter_border_pad = 4;
pub const health_bar = rl.Rectangle.init(hud.hud_margin.x + 2 * hud_dial.dial_radius + 12 + meter_border_pad, 24, 300, 19);
pub const meter_gap = 6;
pub const stamina_bar = barBelow(health_bar, 260, 15);
pub const mana_bar = barBelow(stamina_bar, 220, 12);

fn barBelow(above: rl.Rectangle, w: f32, h: f32) rl.Rectangle {
    return .init(above.x, above.y + above.height + 2 * meter_border_pad + meter_gap, w, h);
}

pub const foe_bar = struct {
    pub const width: f32 = 54;
    pub const height: f32 = 5;
    pub const border: f32 = 1;
    pub const stun_height: f32 = 4;
    pub const gap: f32 = 1;
};

pub fn meter(r: rl.Rectangle, fraction: f32, color: rl.Color, chip: f32, opacity: f32) void {
    const frame = hud.outset(r, meter_border_pad);
    panel(frame, art.faded(hud.panel_fill, opacity));
    smallBorder(frame, art.faded(.white, opacity));
    const end = r.width * std.math.clamp(fraction, 0, 1);
    if (chip * r.width > end) hud.rect(r.x + end, r.y, chip * r.width - end, r.height, art.faded(chip_tint, opacity));
    hud.rect(r.x, r.y, end, r.height, art.faded(color, opacity));
    art.paper(.init(r.x, r.y, end, r.height), art.faded(color, 0.7 * opacity));
    hud.rect(r.x, r.y + r.height * 0.70, end, r.height * 0.30, art.faded(col(0, 0, 0, 89), opacity));
    hud.rect(r.x, r.y, end, 1, art.faded(rl.colorLerp(color, .white, 0.30), opacity));
    if (end >= 2 and end < r.width) hud.rect(r.x + end - 2, r.y, 2, r.height, art.faded(withAlpha(hud.parchment, 100), opacity));
}

pub const Chip = struct {
    // Bars that refill every tick let the fill rise into the shadow instead of clearing it.
    regenerates: bool = false,
    game: ?*const sim.Game = null,
    time: f32 = 0,
    last: f32 = 0,
    value: f32 = 0,
    hold_until: f32 = 0,
    full: f32 = 0,

    pub fn update(c: *Chip, g: *const sim.Game, fraction: f32, full: f32) f32 {
        if (restarted(c.game, c.time, g) or (fraction > c.last and !c.regenerates) or c.full != full) {
            c.* = .{ .regenerates = c.regenerates, .game = g, .time = g.time, .last = fraction, .value = fraction, .full = full };
        }
        if (fraction < c.last) c.hold_until = g.time + chip_hold;
        c.value = @max(fraction, c.value - chip_drain * @max(0, g.time - @max(c.time, c.hold_until)));
        c.last = fraction;
        c.time = g.time;
        return c.value;
    }
};
fn restarted(seen: ?*const sim.Game, at: f32, g: *const sim.Game) bool {
    return seen != g or g.time < at;
}

pub const chip_hold: f32 = 0.42;
pub const chip_drain: f32 = 0.55;
pub const chip_tint = col(180, 98, 58, 226);

pub fn healthFraction(f: *const foe_model.Foe) f32 {
    return @as(f32, @floatFromInt(f.hp)) / @as(f32, @floatFromInt(f.max_hp));
}

pub const Reveal = struct {
    game: ?*const sim.Game = null,
    time: f32 = 0,
    value: f32 = 0,

    pub fn settled(g: *const sim.Game, value: f32) Reveal {
        return .{ .game = g, .time = g.time, .value = value };
    }

    pub fn stale(r: Reveal, g: *const sim.Game) bool {
        return restarted(r.game, r.time, g);
    }

    pub fn update(r: *Reveal, g: *const sim.Game, on: bool) f32 {
        const target: f32 = if (on) 1 else 0;
        if (r.stale(g)) {
            r.* = settled(g, target);
            return target;
        }
        r.value = fadeToward(r.value, on, (g.time - r.time) / hud.ui_fade);
        r.time = g.time;
        return r.value;
    }
};

pub const BossMeter = struct {
    reveal: Reveal = .{},
    chip: Chip = .{},
    health: f32 = 1,
    full: f32 = 0,
    stun: f32 = 0,
    stunned: bool = false,
    name: [:0]const u8 = "",
    slot: ?usize = null,

    pub fn update(m: *BossMeter, g: *const sim.Game) f32 {
        if (m.reveal.stale(g)) m.slot = null;
        if (g.state == .playing) for (g.foes, 0..) |*f, i| {
            if (f.hp == 0 or f.state == .idle or f.state == .returning or !f.tune().boss) continue;
            if (f.tune().gait != .anchored and calc.distXZ(g.pos, f.pos) > @import("foe_ai.zig").leash_radius) continue;
            if (m.slot != i) m.chip = .{};
            m.slot = i;
            m.health = healthFraction(f);
            m.full = @floatFromInt(f.max_hp);
            m.stun = f.stunLevel();
            m.stunned = f.state == .stunned;
            m.name = placement.sameTag(wardrobe.Model, f.kind).?.fullName();
            return m.reveal.update(g, true);
        };
        if (m.slot) |i| {
            const f = &g.foes[i];
            if (f.hp == 0 and f.slain != null) {
                m.health = 0;
                m.stun = 0;
                m.stunned = false;
            }
        }
        const opacity = m.reveal.update(g, false);
        if (opacity == 0) m.slot = null;
        return opacity;
    }

    pub fn bounds(view: hud.View) rl.Rectangle {
        const x = (view.w - boss_width) / 2;
        const beside = x >= health_bar.x + health_bar.width + meter_border_pad + 18;
        return .init(x, if (beside) boss_name_rise + hud.hud_margin.y else mana_bar.y + mana_bar.height + meter_border_pad + 8 + boss_name_rise, boss_width, 13);
    }

    pub fn draw(m: *BossMeter, font: rl.Font, g: *const sim.Game, view: hud.View) void {
        const opacity = m.update(g);
        const chip = m.chip.update(g, m.health, m.full);
        if (opacity == 0) return;
        const bar = bounds(view);
        art.engraved(font, m.name, view.w / 2, bar.y - boss_name_rise, 24, 0.5, art.faded(hud.parchment, opacity));
        meter(bar, m.health, hud.blood, chip, opacity);
        stunBar(.init(bar.x, bar.y + bar.height + meter_border_pad + 2, bar.width, foe_bar.height), m.stun, m.stunned, opacity);
    }
};
pub fn stunBar(bounds: rl.Rectangle, level: f32, stunned: bool, opacity: f32) void {
    const b = foe_bar.border;
    hud.rect(bounds.x, bounds.y, bounds.width, bounds.height, art.faded(hud.ink, opacity));
    hud.rect(bounds.x + b, bounds.y + b, (bounds.width - 2 * b) * level, bounds.height - 2 * b, (if (stunned) hud_status.stun_glow else hud_status.stun_amber).fade(opacity));
}

const boss_width: f32 = 400;
pub const boss_name_rise: f32 = 30;

pub const FoeMeter = struct {
    chip: Chip = .{},
    bar: Reveal = .{},
    lock: Reveal = .{},

    pub fn occupied(m: *FoeMeter, f: *const foe_model.Foe, previous: Reveal) bool {
        if (f.hp == 0 and f.slain == null) {
            if (m.chip.game != null) m.* = .{};
            return false;
        }
        if (m.chip.game == null or (m.chip.last == 0 and f.hp > 0)) m.* = .{ .bar = previous, .lock = previous };
        return true;
    }
};
