const std = @import("std");
const rl = @import("raylib");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const retro = @import("retro.zig");
const Settings = retro.Settings;
const controls = @import("controls.zig");
const bindings = controls.bindings;
const art = @import("hud_art.zig");
const frame_watch = @import("frame_watch.zig");
const calc = @import("calc.zig");
pub const init = art.init;
pub const deinit = art.deinit;
pub const panel = art.panel;
pub const panelBorder = art.panelBorder;
const v2 = rl.Vector2.init;
const col = rl.Color.init;
pub const ink = col(19, 21, 24, 247);
pub const bronze = art.bronze;
pub const gild = art.gild;
pub const ivory = col(242, 231, 208, 255);
pub const dim = col(194, 190, 179, 255);
pub const scrim = col(10, 13, 16, 154);

pub fn withAlpha(c: rl.Color, alpha: u8) rl.Color {
    return col(c.r, c.g, c.b, alpha);
}
const shadow = col(9, 12, 16, 197);

pub fn rect(x: f32, y: f32, w: f32, h: f32, c: rl.Color) void {
    rl.drawRectangleRec(.{ .x = x, .y = y, .width = w, .height = h }, c);
}
pub fn rule(x: f32, y: f32, end: f32, c: rl.Color) void {
    rect(x, y, end - x, 1, c);
}
pub fn label(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, spacing: f32, c: rl.Color) void {
    rl.drawTextEx(font, s, v2(x + 1, y + 2), size, spacing, art.faded(shadow, @as(f32, @floatFromInt(c.a)) / 255));
    rl.drawTextEx(font, s, v2(x, y), size, spacing, c);
}
pub fn width(font: rl.Font, s: [:0]const u8, size: f32, spacing: f32) f32 {
    return rl.measureTextEx(font, s, size, spacing).x;
}

pub fn copyText(buffer: []u8, value: []const u8) [:0]u8 {
    var end = @min(buffer.len - 1, value.len);
    if (end < value.len) {
        while (end > 0 and value[end] & 0xc0 == 0x80) end -= 1;
    }
    @memcpy(buffer[0..end], value[0..end]);
    buffer[end] = 0;
    return buffer[0..end :0];
}

pub fn fitText(font: rl.Font, text: [:0]u8, max_width: f32, size: f32) [:0]const u8 {
    var end = text.len;
    while (end > 0 and width(font, text[0..end :0], size, 0) > max_width) {
        end -= 1;
        while (end > 0 and text[end] & 0xc0 == 0x80) end -= 1;
        text[end] = 0;
    }
    return text[0..end :0];
}

pub const alignX = art.alignX;
pub fn right(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, spacing: f32, c: rl.Color) void {
    label(font, s, alignX(font, s, x, size, spacing, .right), y, size, spacing, c);
}
pub fn center(font: rl.Font, s: [:0]const u8, x: f32, y: f32, size: f32, spacing: f32, c: rl.Color) void {
    label(font, s, alignX(font, s, x, size, spacing, .center), y, size, spacing, c);
}
pub fn outset(r: rl.Rectangle, by: f32) rl.Rectangle {
    return .{ .x = r.x - by, .y = r.y - by, .width = r.width + 2 * by, .height = r.height + 2 * by };
}
pub fn framed(r: rl.Rectangle, border: rl.Color, fill: rl.Color, thickness: f32) void {
    rl.drawRectangleRec(r, border);
    rl.drawRectangleRec(outset(r, -thickness), fill);
}
pub fn borderedPanel(r: rl.Rectangle, fill: rl.Color) void {
    panel(r, fill);
    panelBorder(r, fill.a);
}
pub fn trackFraction(track: rl.Rectangle, x: f32) f32 {
    return calc.ramp(x, track.x, track.x + track.width);
}
pub const View = struct {
    w: f32,
    h: f32,
    scale: f32,
    pub const reference_w: f32 = 1000;
    pub const reference_h: f32 = 720;
    pub const reference = v2(reference_w, reference_h);

    pub fn fromPixels(size: rl.Vector2) View {
        const scale = @min(@max(1, size.y) / reference_h, @max(1, size.x) / reference_w);
        return .{ .w = size.x / scale, .h = size.y / scale, .scale = scale };
    }
    pub fn screen() View {
        return fromPixels(@import("render_target.zig").windowPixels());
    }
    pub fn toView(view: View, pixels: rl.Vector2) rl.Vector2 {
        return v2(pixels.x / view.scale, pixels.y / view.scale);
    }
    // The same screen drawn at `k` times the size: fewer view units across, each one more pixels.
    pub fn zoomed(view: View, k: f32) View {
        return .{ .w = view.w / k, .h = view.h / k, .scale = view.scale * k };
    }
    pub fn enter(view: View) View {
        rl.beginMode2D(.{ .target = v2(0, 0), .offset = v2(0, 0), .rotation = 0, .zoom = view.scale });
        return view;
    }
    pub fn begin() View {
        return screen().enter();
    }
};

const health_bar = rl.Rectangle.init(86, 24, 268, 15);
const stamina_bar = rl.Rectangle.init(86, 49, 232, 11);
const mana_bar = rl.Rectangle.init(86, 69, 192, 9);
const parchment = col(216, 205, 180, 255);
const blood = col(158, 36, 28, 255);
const blood_edge = col(204, 66, 52, 255);
const mana_tint = col(83, 144, 195, 255);
const poison = col(118, 166, 84, 255);
const endurance = col(112, 136, 58, 255);
const panel_fill = col(25, 22, 20, 225);
const button_fill = col(46, 44, 41, 255);
const indicator_fill = col(46, 45, 42, 255);
const option_gap = "   /   ";
const foe_bar = struct {
    const width: f32 = 54;
    const height: f32 = 5;
    const border: f32 = 1;
    const stun_height: f32 = 4;
    const gap: f32 = 1;
};
const stun_amber = col(214, 162, 64, 255);
const stun_glow = col(255, 222, 120, 255);
const dizzy = struct {
    const count = 3;
    const orbit = v2(22, 6);
    const rise: f32 = 17;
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

fn stars(over: rl.Vector2, time: f32, visibility: f32) void {
    for (0..dizzy.count) |i| {
        const angle = time * dizzy.spin + std.math.tau * @as(f32, @floatFromInt(i)) / dizzy.count;
        const near = 0.5 + 0.5 * @sin(angle);
        const at = v2(over.x + dizzy.orbit.x * @cos(angle), over.y - dizzy.rise + dizzy.orbit.y * @sin(angle));
        star(at, dizzy.radius * (0.7 + 0.3 * near), angle * dizzy.twirl, stun_glow.fade(visibility * (0.55 + 0.45 * near)));
    }
}

fn meter(r: rl.Rectangle, fraction: f32, color: rl.Color, chip: f32) void {
    panel(outset(r, 4), panel_fill);
    const end = r.width * std.math.clamp(fraction, 0, 1);
    if (chip * r.width > end) rect(r.x + end, r.y, chip * r.width - end, r.height, col(180, 98, 58, 226));
    rect(r.x, r.y, end, r.height, color);
    panel(.init(r.x, r.y, end, r.height), art.faded(color, 0.7));
    rect(r.x, r.y + r.height * 0.70, end, r.height * 0.30, col(0, 0, 0, 89));
    rect(r.x, r.y, end, 1, rl.colorLerp(color, .white, 0.30));
    if (end >= 2 and end < r.width) rect(r.x + end - 2, r.y, 2, r.height, withAlpha(parchment, 100));
    rl.drawRectangleLinesEx(outset(r, 4), 1, bronze);
}

const Chip = struct {
    game: ?*const sim.Game = null,
    time: f32 = 0,
    last: f32 = 0,
    value: f32 = 0,
    hold_until: f32 = 0,

    fn update(c: *Chip, g: *const sim.Game, hp: f32) f32 {
        if (c.game != g or g.time < c.time or hp > c.last) {
            c.* = .{ .game = g, .time = g.time, .last = hp, .value = hp };
        }
        if (hp < c.last) c.hold_until = g.time + chip_hold;
        c.value = @max(hp, c.value - chip_drain * @max(0, g.time - @max(c.time, c.hold_until)));
        c.last = hp;
        c.time = g.time;
        return c.value;
    }
};
var health_chip = Chip{};
const chip_hold: f32 = 0.42;
const chip_drain: f32 = 0.55;

test "lost health holds, then drains, and resets on healing or restart" {
    var game: sim.Game = undefined;
    game.time = 1;
    var chip = Chip{};
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 1));
    game.time = 2;
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 0.5));
    game.time = 2 + chip_hold;
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 0.5));
    game.time += 0.2;
    try std.testing.expectApproxEqAbs(1 - chip_drain * 0.2, chip.update(&game, 0.5), 0.0001);
    try std.testing.expectEqual(@as(f32, 0.7), chip.update(&game, 0.7));
    game.time = 0;
    try std.testing.expectEqual(@as(f32, 0.4), chip.update(&game, 0.4));
}

pub fn clockText(buf: *[8]u8, phase: f32) [:0]const u8 {
    const minutes: u32 = @intFromFloat(vision.hourOf(phase) * 60);
    return std.fmt.bufPrintZ(buf, "{d:0>2}:{d:0>2}", .{minutes / 60, minutes % 60}) catch unreachable;
}

const dial_center = v2(51, 48);

fn dialPoint(progress: f32) rl.Vector2 {
    const angle = std.math.pi * progress;
    return dial_center.add(v2(-13.5 * @cos(angle), 6 - 13.5 * @sin(angle)));
}

fn dialProgress(phase: f32) struct { sun: f32, moon: f32 } {
    const half_day = vision.midnight - vision.noon;
    const wrapped = @mod(phase, 1);
    return if (wrapped < half_day)
        .{ .sun = wrapped / half_day, .moon = if (wrapped < vision.noon) 1 else 0 }
    else
        .{ .sun = if (wrapped < vision.midnight) 1 else 0, .moon = (wrapped - half_day) / half_day };
}

fn dayDial(phase: f32) void {
    const radius = 22;
    const daylight = calc.ease(vision.sunElevation(phase), -0.08, 0.08);
    const progress = dialProgress(phase);
    rl.drawCircleV(dial_center, radius, indicator_fill);
    rl.drawCircleLinesV(dial_center, radius, bronze);
    var arc: [21]rl.Vector2 = undefined;
    for (&arc, 0..) |*point, i| point.* = dialPoint(@as(f32, @floatFromInt(i)) / (arc.len - 1));
    rl.drawLineStrip(&arc, art.faded(gild, 0.42));

    if (daylight < 1) {
        const at = dialPoint(progress.moon);
        const moon = 1 - daylight;
        rl.drawCircleV(at, 6.6, art.faded(indicator_fill, moon));
        rl.drawCircleV(at, 5.2, art.faded(gild, moon));
        rl.drawCircleV(at.add(v2(2.5, -1.8)), 4.6, art.faded(indicator_fill, moon));
    }
    if (daylight > 0) {
        const at = dialPoint(progress.sun);
        const sun = art.faded(gild, daylight);
        rl.drawCircleV(at, 7.3, art.faded(indicator_fill, daylight));
        rl.drawCircleV(at, 3, sun);
        for (0..8) |i| {
            const angle = std.math.tau * @as(f32, @floatFromInt(i)) / 8;
            const ray = v2(@cos(angle), @sin(angle));
            rl.drawLineEx(at.add(ray.scale(4.5)), at.add(ray.scale(7)), 1, sun);
        }
    }
}

test "the sun and moon follow the same arc and meet opposite ends at twilight" {
    const dawn = dialProgress(vision.phaseAtHour(6));
    const dusk = dialProgress(vision.phaseAtHour(18));
    try std.testing.expectEqual(@as(f32, 0), dawn.sun);
    try std.testing.expectEqual(@as(f32, 1), dawn.moon);
    try std.testing.expectEqual(@as(f32, 1), dusk.sun);
    try std.testing.expectEqual(@as(f32, 0), dusk.moon);
    const morning = dialPoint(dialProgress(vision.phaseAtHour(9)).sun);
    const midday = dialPoint(dialProgress(vision.noon).sun);
    const afternoon = dialPoint(dialProgress(vision.phaseAtHour(15)).sun);
    try std.testing.expect(morning.x < midday.x and midday.x < afternoon.x);
    try std.testing.expect(midday.y < morning.y and midday.y < afternoon.y);
    try std.testing.expectEqual(midday, dialPoint(dialProgress(vision.midnight).moon));
}

fn equipment(font: rl.Font, g: *const sim.Game, pad: bool, h: f32) void {
    const size = art.equipmentSize();
    const y = h - 26 - size.y;
    const gear = [_]sim.HeldItem{ g.held_off, g.held_main };
    for ([_]sim.progression.Hand{ .left, .right }) |hand| {
        const visible = g.heldForHand(hand) orelse continue;
        if (visible.opacity == 0) continue;
        const x: f32 = if (hand == .left) 30 else 186;
        const binding = if (hand == .left) bindings.swap_left else bindings.swap_weapon;
        const top = y - size.y;
        const r = rl.Rectangle.init(x, top, size.x, size.y);
        const ix = x + size.x / 2;
        panel(r, art.faded(panel_fill, visible.opacity));
        art.frame(ix, top + size.y / 2, true, visible.opacity);
        var hint_opacity: f32 = 0;
        for (gear) |held| {
            if (held.hand != hand or held.opacity == 0) continue;
            const item = held.item orelse continue;
            const opacity = held.opacity;
            const icon: ?art.Icon = switch (item) {
                .sword => .sword,
                .buckler => .shield,
                .bow => .bow,
                else => null,
            };
            if (icon) |mark| {
                art.icon(mark, ix, top + size.y / 3, 32, opacity);
            } else art.engraved(font, item.name(), ix, top + 12, 18, 0, art.faded(ivory, opacity));
            if (item == .bow) {
                var buf: [4]u8 = undefined;
                const count = std.fmt.bufPrintZ(&buf, "{d}", .{g.arrows}) catch unreachable;
                const accent = rl.colorLerp(if (g.arrows == 0) dim else ivory, col(240, 119, 91, 255), calc.ramp(g.dry_bow, 0, sim.stamina_flash_time));
                art.engraved(art.data, count, ix, top + size.y - 23, 20, 0, art.faded(accent, opacity));
            } else {
                hint_opacity = @max(hint_opacity, opacity);
            }
        }
        if (hint_opacity > 0) {
            const hint = if (pad) (if (hand == .left) "Left" else "Right") else binding.hint(false);
            art.engraved(font, hint, ix, top + size.y - 22, 15, 0, art.faded(parchment, hint_opacity));
        }
    }
    const slot = rl.Rectangle.init(108, y, size.x, size.y);
    panel(slot, panel_fill);
    art.frame(slot.x + slot.width / 2, y + slot.height / 2, true, 1);
    const mana_selection = mana_selection_reveal.update(g, g.selected_flask == .mana);
    const life_charges = g.flaskCharges(.life);
    const mana_charges = g.flaskCharges(.mana);
    const life_fill = life_flask_reveal.update(g, life_charges > 0);
    const mana_fill = mana_flask_reveal.update(g, mana_charges > 0);
    flaskInSlot(slot, life_charges, blood_edge, life_fill, 1 - mana_selection);
    flaskInSlot(slot, mana_charges, mana_tint, mana_fill, mana_selection);
    const hint = if (pad) "Down" else bindings.cycle_flask.hint(false);
    art.engraved(font, hint, slot.x + 20, y + slot.height - 23, 15, 0, parchment);
}

fn flaskInSlot(bounds: rl.Rectangle, charges: u8, tint: rl.Color, filled: f32, opacity: f32) void {
    if (opacity == 0) return;
    const cx = bounds.x + bounds.width / 2;
    const cy = bounds.y + bounds.height / 3;
    art.flaskIcon(tint, cx, cy, 32, filled, opacity);
    var buf: [4]u8 = undefined;
    const count = std.fmt.bufPrintZ(&buf, "{d}", .{charges}) catch unreachable;
    art.engraved(art.data, count, bounds.x + 53, bounds.y + bounds.height - 26, 21, 0, art.faded(rl.colorLerp(dim, ivory, filled), opacity));
}

fn itemIcon(item: sim.Item) art.Icon {
    return switch (item) {
        .cracked_soul => .soul,
        .sword => .sword,
    };
}

fn itemGain(item: sim.Item) [:0]const u8 {
    return switch (item) {
        .cracked_soul => std.fmt.comptimePrint("+{d} souls", .{sim.cracked_soul_value}),
        .sword => "Equipment",
    };
}

pub fn drawScriptOverlay(font: rl.Font, g: *const sim.Game, layer: *retro.Screen) !void {
    if (g.script.wake) |wake| {
        const dark = wake.darkness();
        if (dark > 0) rl.drawRectangle(0, 0, rl.getScreenWidth(), rl.getScreenHeight(), art.faded(.black, dark));
    }
    if (g.script.title) |title| {
        const opacity = title.opacity(g.time);
        if (opacity == 0) return;
        var buffer: [@import("script.zig").Label.max + 1]u8 = undefined;
        const text = std.fmt.bufPrintZ(&buffer, "{s}", .{title.text.items()}) catch unreachable;
        const view = View.screen();
        const size: f32 = 58;
        const spacing: f32 = 2.6;
        const padding: f32 = 24;
        const text_width = rl.measureTextEx(font, text, size, spacing).x;
        const scale = @min(1, view.w * 0.8 / @max(1, text_width));
        const half_line = @min(view.w * 0.46, text_width * scale * 0.62 + 12);
        const canvas_w = 2 * (half_line + padding);
        const canvas_h = size * scale + 2 * padding;
        const dest = rl.Rectangle.init((view.w - canvas_w) / 2 * view.scale, (view.h * 0.69 - padding) * view.scale, canvas_w * view.scale, canvas_h * view.scale);
        try layer.prepareGraphic(&.{}, dest);
        layer.begin(.blank);
        const target = layer.target.?.texture;
        const canvas = View{ .w = canvas_w, .h = canvas_h, .scale = @as(f32, @floatFromInt(target.height)) / canvas_h };
        _ = canvas.enter();
        const x = alignX(font, text, canvas_w / 2, size * scale, spacing * scale, .center);
        rl.drawTextEx(font, text, v2(x + 1, padding + 4), size * scale, spacing * scale, col(0, 0, 0, 174));
        art.engraved(font, text, canvas_w / 2, padding, size * scale, spacing * scale, ivory);
        titleRule(canvas_w / 2, padding + size * scale - 4, half_line, title.reveal(g.time));
        rl.endMode2D();
        rl.endTextureMode();
        layer.presentDissolvingTitle(dest, title.dissolve(g.time), opacity);
    }
}

fn ruleReveal(progress: f32, inward: f32) f32 {
    const start = inward * 0.68;
    return calc.ease(inward, 0, 0.58) * calc.ease(progress, start, start + 0.32);
}

fn titleRule(x: f32, y: f32, half_width: f32, progress: f32) void {
    const segments = 16;
    const step = half_width / segments;
    const color = art.faded(ivory, 0.84);
    var outer = art.faded(color, 0);
    for (1..segments + 1) |i| {
        const inward: f32 = @floatFromInt(i);
        const inner = art.faded(color, ruleReveal(progress, inward / segments));
        const offset = half_width - step * inward;
        rl.drawRectangleGradientEx(.init(x - offset - step, y, step, 2), outer, outer, inner, inner);
        rl.drawRectangleGradientEx(.init(x + offset, y, step, 2), inner, inner, outer, outer);
        outer = inner;
    }
}

test "the title rule emerges from the sides and is brightest at the middle when fully visible" {
    try std.testing.expect(ruleReveal(0.4, 0.3) > 0);
    try std.testing.expectEqual(@as(f32, 0), ruleReveal(0.4, 1));
    try std.testing.expectEqual(@as(f32, 0), ruleReveal(1, 0));
    try std.testing.expectApproxEqAbs(@as(f32, 1), ruleReveal(1, 1), 0.0001);
}

fn acquiredBanner(font: rl.Font, item: sim.Item, age: f32, w: f32, h: f32) void {
    const k = calc.ease(age, 0, ui_fade) * (1 - calc.ease(age, sim.notice_time - ui_fade, sim.notice_time));
    const r = rl.Rectangle.init(w / 2 - 190, h - 222, 380, 74);
    borderedPanel(r, art.faded(panel_fill, k));
    art.icon(itemIcon(item), r.x + 44, r.y + r.height / 2, 62, k);
    const text_x = r.x + 84 + (r.width - 100) / 2;
    art.engraved(font, item.name(), text_x, r.y + 11, 28, 0.6, art.faded(ivory, k));
    art.engraved(art.data, itemGain(item), text_x, r.y + 44, 18, 0, art.faded(parchment, k));
    art.frame(r.x + 44, r.y + r.height / 2, true, k);
}

const ui_fade: f32 = 0.15;

// Eases an element in and out on the game's clock; a new game or a rewound clock starts it settled.
const Reveal = struct {
    game: ?*const sim.Game = null,
    time: f32 = 0,
    value: f32 = 0,

    fn update(r: *Reveal, g: *const sim.Game, on: bool) f32 {
        const target: f32 = if (on) 1 else 0;
        if (r.game != g or g.time < r.time) {
            r.* = .{ .game = g, .time = g.time, .value = target };
            return target;
        }
        const step = (g.time - r.time) / ui_fade;
        r.time = g.time;
        r.value = calc.approach(r.value, target, step, step);
        return r.value;
    }
};
const Prompt = struct {
    reveal: Reveal = .{},
    text: std.BoundedArray(u8, 64) = .{},

    fn update(p: *Prompt, g: *const sim.Game, wanted: []const u8) f32 {
        if (!g.script.active and g.script.fade > 0) {
            p.reveal.value = 0;
            return 0;
        }
        if (p.reveal.game != g or g.time < p.reveal.time or p.reveal.value == 0) {
            p.text = @TypeOf(p.text).fromSlice(wanted) catch unreachable;
        }
        return p.reveal.update(g, wanted.len != 0 and std.mem.eql(u8, wanted, p.text.constSlice()));
    }
};

var interaction_prompt = Prompt{};
var playtest_hint_reveal = Reveal{};
var banner_reveal = Reveal{};
var banner_text: [:0]const u8 = "";
var death_reveal = Reveal{};
var mana_selection_reveal = Reveal{};
var life_flask_reveal = Reveal{};
var mana_flask_reveal = Reveal{};
var bar_reveals: [sim.foe_slots]Reveal = @splat(.{});
var lock_reveals: [sim.foe_slots]Reveal = @splat(.{});

test "a revealed element eases in and out over the fade and starts settled in a new game" {
    var game: sim.Game = undefined;
    game.time = 3;
    var r = Reveal{};
    try std.testing.expectEqual(@as(f32, 0), r.update(&game, false));
    game.time += ui_fade / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), r.update(&game, true), 0.0001);
    game.time += ui_fade;
    try std.testing.expectEqual(@as(f32, 1), r.update(&game, true));
    game.time += ui_fade / 4;
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), r.update(&game, false), 0.0001);
    game.time = 0;
    try std.testing.expectEqual(@as(f32, 1), r.update(&game, true));
}

test "interaction text fades through zero before the next action appears" {
    var game: sim.Game = .{};
    game.time = 3;
    var prompt = Prompt{};
    try std.testing.expectEqual(@as(f32, 1), prompt.update(&game, "Open Chest"));
    game.time += ui_fade / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), prompt.update(&game, "Interact"), 0.001);
    try std.testing.expectEqualStrings("Open Chest", prompt.text.constSlice());
    game.time += ui_fade;
    try std.testing.expectEqual(@as(f32, 0), prompt.update(&game, "Interact"));
    game.time += ui_fade / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), prompt.update(&game, "Interact"), 0.001);
    try std.testing.expectEqualStrings("Interact", prompt.text.constSlice());
    game.script.fade = 0.5;
    try std.testing.expectEqual(@as(f32, 0), prompt.update(&game, ""));
    game.script.fade = 0;
    try std.testing.expectEqual(@as(f32, 0), prompt.update(&game, ""));
}

fn playtestHint(comptime pad: bool) [:0]const u8 {
    return comptime "Playtest   " ++ bindings.pause.hint(pad) ++ " Editor   " ++ bindings.tome.hint(pad) ++ " Tome";
}

// Recent frame times, scaled so the slow line sits halfway up.
fn frameGraph(end: f32, top: f32) void {
    const tall: f32 = 40;
    const slow = frame_watch.slowMs();
    const scale = tall / (2 * slow);
    var spans: [frame_watch.graph_frames]f32 = undefined;
    const recent = frame_watch.recent(&spans);
    const left = end - @as(f32, @floatFromInt(frame_watch.graph_frames));
    borderedPanel(rl.Rectangle.init(left, top, end - left, tall), panel_fill);
    const first = end - @as(f32, @floatFromInt(recent.len));
    for (recent, 0..) |ms, i| {
        const bar = @min(tall, ms * scale);
        rect(first + @as(f32, @floatFromInt(i)), top + tall - bar, 1, bar, if (ms > slow) blood else dim);
    }
    rule(left, top + tall - frame_watch.budgetMs() * scale, end, stun_amber);
    rule(left, top + tall - slow * scale, end, blood);
    var buf: [48]u8 = undefined;
    const caption = std.fmt.bufPrintZ(&buf, "{s} marks   {d} caught", .{ controls.keyLabel(frame_watch.mark_key), frame_watch.captures() }) catch unreachable;
    right(art.data, caption, end, top + tall + 4, 14, 0, parchment);
}

pub fn draw(font: rl.Font, g: *const sim.Game, phase: f32, pad: bool, camera: rl.Camera3D, settings: *const Settings, foe_visibility: *const [sim.foe_slots]f32, context: enum { play, playtest }, performance: bool, area: *@import("arena.zig").Arena) void {
    const pixels = @import("render_target.zig").windowPixels();
    const view = View{ .w = pixels.x, .h = pixels.y, .scale = 1 };
    _ = view.enter();
    defer rl.endMode2D();
    const w = view.w;
    const h = view.h;
    dayDial(phase);
    const hp = @as(f32, @floatFromInt(g.hp)) / @as(f32, @floatFromInt(g.stats.maxHp()));
    meter(health_bar, hp, if (g.poisoned()) poison else blood, health_chip.update(g, hp));
    const sb = stamina_bar;
    meter(sb, g.stamina / g.stats.maxStamina(), endurance, 0);
    meter(mana_bar, g.mana / g.stats.maxMana(), mana_tint, 0);
    if (g.mana_flash > 0) rl.drawRectangleLinesEx(outset(mana_bar, 1), 2, hudManaFlash(g.mana_flash));
    if (g.stamina_flash > 0) {
        const fade = calc.ramp(g.stamina_flash, 0, sim.stamina_flash_time);
        const amber = col(246, 179, 92, @intFromFloat(235 * fade));
        rl.drawRectangleLinesEx(outset(sb, 1), 2, amber);
        rl.drawRectangleRec(sb, col(234, 146, 74, @intFromFloat(80 * fade)));
    }
    var buf: [64]u8 = undefined;
    if (performance) {
        const fps = rl.getFPS();
        const perf = std.fmt.bufPrintZ(&buf, "{d} fps   {d:.1} ms", .{ fps, 1000 / @as(f32, @floatFromInt(@max(1, fps))) }) catch unreachable;
        right(art.data, perf, w - 30, 18, 16, 0, parchment);
        if (frame_watch.on) frameGraph(w - 30, 40);
    }
    equipment(font, g, pad, h);
    const souls = std.fmt.bufPrintZ(&buf, "{d}", .{g.souls}) catch unreachable;
    const purse_width = @max(62, width(art.data, souls, 21, 0) + 41);
    const purse = rl.Rectangle.init(w - 30 - purse_width, h - 56, purse_width, 30);
    panel(purse, indicator_fill);
    rl.drawRectangleLinesEx(purse, 1, bronze);
    art.icon(.soul, purse.x + 16, purse.y + 15, 26, 1);
    art.engravedAt(art.data, souls, purse.x + purse.width - 10, .right, purse.y + 4, 21, 0, parchment);
    if (g.state == .playing and g.poisoned()) {
        const gas = g.gassed > 0;
        const fraction = if (gas) 1 else g.poison / g.venom.duration;
        meter(rl.Rectangle.init(w / 2 - 72, h - 62, 144, 7), fraction, poison, 0);
        art.engraved(font, if (gas) "Poison gas" else "Poison", w / 2, h - 87, 19, 0.5, parchment);
    }
    const hint_alpha = playtest_hint_reveal.update(g, context == .playtest and g.script.wake == null);
    if (hint_alpha > 0) {
        art.engraved(font, controls.byPad(pad, playtestHint), w / 2, h - 39, 19, 0.3, art.faded(parchment, hint_alpha));
    }

    const action: ?[]const u8 = if (g.state != .playing) null else if (g.reachable(area)) |reach| switch (reach) {
        .item => "Pick up " ++ comptime sim.ground_item.name(),
        .chest => "Open Chest",
        .chest_item => |i| switch (g.chests.constSlice()[i].at.item) {
            inline else => |item| "Take " ++ comptime item.name(),
        },
        .crystal => "Rest",
        .bridge => "Fell Trunk",
        .cave => "Use cave door",
    } else if (g.resting) |r| (if (r.listening()) "Rise" else null) else if (g.script.prompt_ready and !g.script.active and g.script.fade == 0) "Interact" else null;
    const prompt_text = if (g.atCrystal())
        std.fmt.bufPrint(&buf, "{s}   Rise     {s}   Progression", .{ bindings.interact.hint(pad), bindings.panel.hint(pad) }) catch unreachable
    else if (action) |a|
        std.fmt.bufPrint(&buf, "{s}   {s}", .{ bindings.interact.hint(pad), a }) catch unreachable
    else
        "";
    const prompt = interaction_prompt.update(g, prompt_text) * (1 - g.script.fade);
    if (prompt > 0) {
        const shown = std.fmt.bufPrintZ(&buf, "{s}", .{interaction_prompt.text.constSlice()}) catch unreachable;
        art.engraved(font, shown, w / 2, h - 119, 23, 0.5, art.faded(ivory, prompt));
    }
    if (g.state == .playing) {
        if (g.notice()) |n| acquiredBanner(font, n.item, n.age, w, h);
        const thought = calc.ease(g.bridge_hint_time, 0, ui_fade) * (1 - calc.ease(g.bridge_hint_time, sim.notice_time - ui_fade, sim.notice_time));
        if (thought > 0) art.engraved(font, "I bet I could fell this tree with a weapon...", w / 2, h - 154, 22, 0.5, art.faded(ivory, thought));
    }
    var projector: ?retro.Projector = null;
    for (&g.foes, foe_visibility, &bar_reveals, &lock_reveals, 0..) |*f, shown, *bar_reveal, *lock_reveal, i| {
        const locked = g.state == .playing and g.target == i;
        const wanted = g.state == .playing and (locked or f.hp != f.max_hp or f.stun != 0 or f.state.disrupted());
        const bar = bar_reveal.update(g, wanted);
        const lock = lock_reveal.update(g, locked);
        const marked = shown * f.marksShown();
        const visibility = marked * bar;
        if (marked == 0 or (bar == 0 and lock == 0)) continue;
        const marks = f.marks();
        if (projector == null) projector = retro.Projector.init(camera, pixels, settings);
        const top = view.toView(projector.?.project(sim.v(f.pos.x, f.pos.y + marks.bar, f.pos.z)));
        const x = top.x - foe_bar.width / 2;
        const y = top.y;
        if (lock > 0) {
            const ring = marked * lock;
            const center_pt = view.toView(projector.?.project(marks.lockPoint(f.pos)));
            rl.drawCircleGradient(@intFromFloat(@round(center_pt.x)), @intFromFloat(@round(center_pt.y)), 9,
                rl.Color.white.fade(0.48 * ring), rl.Color.white.fade(0));
            rl.drawCircleV(center_pt, 3.1, rl.Color.white.fade(ring));
        }
        if (bar == 0) continue;
        const b = foe_bar.border;
        rect(x, y, foe_bar.width, foe_bar.height, ink.fade(visibility));
        const filled = (foe_bar.width - 2 * b) * @as(f32, @floatFromInt(f.hp)) / @as(f32, @floatFromInt(f.max_hp));
        rect(x + b, y + b, filled, foe_bar.height - 2 * b, blood.fade(visibility));
        rect(x + b, y + b, filled, 1, blood_edge.fade(visibility));
        const stunned = f.state == .stunned;
        const stun_y = y + foe_bar.height + foe_bar.gap;
        rect(x, stun_y, foe_bar.width, foe_bar.stun_height, ink.fade(visibility));
        rect(x + b, stun_y + b, (foe_bar.width - 2 * b) * f.stunLevel(), foe_bar.stun_height - 2 * b, (if (stunned) stun_glow else stun_amber).fade(visibility));
        if (stunned) stars(top, g.time, visibility);
    }
    const banner_now = if (g.state == .playing and g.feedback_time > 0) g.feedback.banner() else null;
    if (banner_now) |s| banner_text = s;
    const banner = banner_reveal.update(g, banner_now != null);
    if (banner > 0) {
        if (projector == null) projector = retro.Projector.init(camera, pixels, settings);
        const p = view.toView(projector.?.project(sim.v(g.pos.x, g.pos.y + 2.5, g.pos.z)));
        art.engraved(font, banner_text, p.x, p.y - 10, 22, 2, art.faded(gild, banner));
    }
    const dying = death_reveal.update(g, g.state == .dead);
    if (dying > 0) {
        rect(0, h / 2 - 58, w, 116, art.faded(col(16, 17, 19, 224), dying));
        art.engraved(font, "YOU DIED", w / 2, h / 2 - 50, 64, 5, art.faded(col(205, 83, 65, 255), dying));
        center(font, bindings.restart.prompt(option_gap, pad), w / 2, h / 2 + 18, 20, 0.5, art.faded(ivory, dying));
    }
    if (g.resting) |r| if (r.curtain() > 0) rect(0, 0, w, h, col(0, 0, 0, calc.toByte(r.curtain())));
}

const panel_inset: f32 = 26;
const rule_gap: f32 = 11;
const row_step: f32 = 30;
fn hudManaFlash(time: f32) rl.Color {
    return col(246, 179, 92, calc.toByte(calc.ramp(time, 0, sim.stamina_flash_time)));
}

const listed = [_]@import("controls.zig").Binding{ bindings.attack, bindings.heavy, bindings.swap_weapon, bindings.swap_left, bindings.guard, bindings.parry, bindings.roll, bindings.drink_flask, bindings.cycle_flask, bindings.interact, bindings.advance, bindings.tome, bindings.pause };
const title_height: f32 = 60;
fn moveHint(pad: bool) [:0]const u8 {
    return bindings.move.hint(pad);
}
fn aimHint(pad: bool) [:0]const u8 {
    return if (pad) "Right stick" else "Point during mouse actions";
}
const unlisted = [_]struct { name: [:0]const u8, hint: *const fn (bool) [:0]const u8 }{
    .{ .name = "Move", .hint = moveHint },
    .{ .name = "Aim", .hint = aimHint },
};
const list_gap: f32 = 8;
const lock_step: f32 = 28;
const hour_step: f32 = 43;
const footer_height: f32 = 41;
const controls_size = v2(478, title_height + rule_gap + (unlisted.len + listed.len) * row_step + list_gap + rule_gap + lock_step + hour_step + footer_height);
const panel_right = controls_size.x - panel_inset;

pub fn backButton(w: f32, h: f32) rl.Rectangle {
    const size = v2(170, 34);
    return .{ .x = (w + controls_size.x) / 2 - panel_inset - 1 - size.x, .y = (h + controls_size.y) / 2 - 16 - size.y, .width = size.x, .height = size.y };
}
pub fn controlsPanel(font: rl.Font, w: f32, h: f32, pad: bool, phase: f32) void {
    rect(0, 0, w, h, scrim);
    const x = (w - controls_size.x) / 2;
    const y = (h - controls_size.y) / 2;
    const background = rl.Rectangle.init(x, y, controls_size.x, controls_size.y);
    borderedPanel(background, ink);
    label(font, "Controls", x + panel_inset, y + 15, 34, 0.4, ivory);
    var row: f32 = title_height;
    rule(x + panel_inset, y + row, x + panel_right, bronze);
    row += rule_gap;
    for (unlisted) |u| {
        bindingRow(font, x, y + row, u.name, u.hint(pad));
        row += row_step;
    }
    for (listed) |b| {
        bindingRow(font, x, y + row, b.name, b.hint(pad));
        row += row_step;
    }
    row += list_gap;
    rule(x + panel_inset, y + row, x + panel_right, bronze);
    row += rule_gap;
    bindingRow(font, x, y + row, bindings.lock.name, bindings.lock.hint(pad));
    row += lock_step;
    bindingRow(font, x, y + row, "Switch target", bindings.target.hint(pad));
    row += hour_step;
    const hour: u32 = @intFromFloat(vision.hourOf(phase));
    var buf: [24]u8 = undefined;
    label(font, std.fmt.bufPrintZ(&buf, "Hour   {d:0>2}", .{hour}) catch unreachable, x + panel_inset, y + row, 17, 0, gild);
    const back = backButton(w, h);
    rl.drawRectangleRec(back, button_fill);
    center(font, bindings.back.prompt(option_gap, pad), back.x + back.width / 2, back.y + 5, 19, 0, ivory);
}

fn bindingRow(font: rl.Font, x: f32, y: f32, name: [:0]const u8, hint: [:0]const u8) void {
    label(font, name, x + panel_inset, y, 20, 0, ivory);
    right(font, hint, x + panel_right, y, 19, 0, gild);
}
