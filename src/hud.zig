const prompts = @import("prompt_text.zig");
const std = @import("std");
const rl = @import("raylib");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const retro = @import("retro.zig");
const hero_action = @import("hero_action.zig");
const ailment_model = @import("ailments.zig");
const loot_model = @import("loot.zig");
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
pub const smallBorder = art.smallBorder;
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
    prompts.draw(font, s, v2(x, y), size, spacing, c, art.faded(shadow, calc.fromByte(c.a)));
}
pub fn width(font: rl.Font, s: [:0]const u8, size: f32, spacing: f32) f32 {
    return prompts.width(font, s, size, spacing);
}

pub fn copyText(buffer: []u8, value: []const u8) [:0]u8 {
    const end = calc.charStart(value, @min(buffer.len - 1, value.len));
    @memcpy(buffer[0..end], value[0..end]);
    buffer[end] = 0;
    return buffer[0..end :0];
}

pub fn fitText(font: rl.Font, text: [:0]u8, max_width: f32, size: f32) [:0]const u8 {
    var end = text.len;
    while (end > 0 and width(font, text[0..end :0], size, 0) > max_width) {
        end = calc.charStart(text, end - 1);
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

const meter_border_pad = 4;

fn meter(r: rl.Rectangle, fraction: f32, color: rl.Color, chip: f32, opacity: f32) void {
    const frame = outset(r, meter_border_pad);
    panel(frame, art.faded(panel_fill, opacity));
    smallBorder(frame, art.faded(.white, opacity));
    const end = r.width * std.math.clamp(fraction, 0, 1);
    if (chip * r.width > end) rect(r.x + end, r.y, chip * r.width - end, r.height, art.faded(col(180, 98, 58, 226), opacity));
    rect(r.x, r.y, end, r.height, art.faded(color, opacity));
    art.paper(.init(r.x, r.y, end, r.height), art.faded(color, 0.7 * opacity));
    rect(r.x, r.y + r.height * 0.70, end, r.height * 0.30, art.faded(col(0, 0, 0, 89), opacity));
    rect(r.x, r.y, end, 1, art.faded(rl.colorLerp(color, .white, 0.30), opacity));
    if (end >= 2 and end < r.width) rect(r.x + end - 2, r.y, 2, r.height, art.faded(withAlpha(parchment, 100), opacity));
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
    return std.fmt.bufPrintZ(buf, "{d:0>2}:{d:0>2}", .{ minutes / 60, minutes % 60 }) catch unreachable;
}

const dial_center = v2(51, 48);
const dial_radius: f32 = 22;
const dial_stroke: f32 = 1.35;
const dial_major = dial_radius - dial_stroke;
const dial_minor = dial_major * 0.40;
const DialVector = @Vector(2, f32);
const dial_chord: DialVector = .{ 0.8, -0.6 };
const dial_outward: DialVector = .{ -0.6, -0.8 };
const dial_edge_outer = (dial_stroke + 1) / 2;
const dial_edge_inner = (dial_stroke - 1) / 2;

fn dialEllipse(progress: f32, major: f32, minor: f32) DialVector {
    const angle = std.math.pi * progress;
    return dial_chord * @as(DialVector, @splat(-major * @cos(angle))) + dial_outward * @as(DialVector, @splat(minor * @sin(angle)));
}

fn dialTrack(progress: f32) rl.Vector2 {
    const offset = dialEllipse(progress, dial_major, dial_minor);
    return v2(dial_center.x + offset[0], dial_center.y + offset[1]);
}

const dial_arc = blk: {
    const segments = 48;
    var vertices: [segments + 1][4]rl.Vector2 = undefined;
    for (&vertices, 0..) |*section, i| {
        const progress = @as(f32, @floatFromInt(i)) / segments;
        const normal = dialEllipse(progress, dial_minor, dial_major);
        const normal_length = @sqrt(@reduce(.Add, normal * normal));
        const at = dialTrack(progress);
        for (section, [_]f32{ dial_edge_outer, dial_edge_inner, -dial_edge_inner, -dial_edge_outer }) |*point, offset| {
            const edge = normal * @as(DialVector, @splat(offset / normal_length));
            point.* = v2(at.x + edge[0], at.y + edge[1]);
        }
    }
    break :blk vertices;
};

fn drawDialArc(tint: rl.Color) void {
    const gl = rl.gl;
    const alpha = [4]u8{ 0, tint.a, tint.a, 0 };
    gl.rlSetTexture(gl.rlGetTextureIdDefault());
    gl.rlBegin(gl.rl_quads);
    for (dial_arc[0 .. dial_arc.len - 1], dial_arc[1..]) |from, to| {
        for (0..3) |band| {
            const lo = band;
            const hi = band + 1;
            for ([_]rl.Vector2{ from[lo], from[hi], to[hi], to[lo] }, [_]u8{ alpha[lo], alpha[hi], alpha[hi], alpha[lo] }) |point, a| {
                gl.rlColor4ub(tint.r, tint.g, tint.b, a);
                gl.rlVertex2f(point.x, point.y);
            }
        }
    }
    gl.rlEnd();
    gl.rlSetTexture(0);
}

fn dialPoint(progress: f32) rl.Vector2 {
    return dialTrack(std.math.lerp(@as(f32, 0.28), 0.72, progress));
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
    const daylight = calc.ease(vision.sunElevation(phase), -0.08, 0.08);
    const progress = dialProgress(phase);
    rl.drawCircleV(dial_center, dial_radius, button_fill);
    const rim = rl.colorLerp(button_fill, gild, 0.86);
    drawDialArc(rim);
    rl.drawRing(dial_center, dial_radius - dial_stroke, dial_radius, 0, 360, 64, rim);

    if (daylight < 1) {
        const at = dialPoint(progress.moon);
        const moon = 1 - daylight;
        rl.drawCircleV(at, 6.6, art.faded(button_fill, moon));
        rl.drawCircleV(at, 5.2, art.faded(gild, moon));
        rl.drawCircleV(at.add(v2(2.5, -1.8)), 4.6, art.faded(button_fill, moon));
    }
    if (daylight > 0) {
        const at = dialPoint(progress.sun);
        const sun = art.faded(gild, daylight);
        rl.drawCircleV(at, 7.3, art.faded(button_fill, daylight));
        rl.drawCircleV(at, 3, sun);
        for (0..8) |i| {
            const angle = std.math.tau * @as(f32, @floatFromInt(i)) / 8;
            const ray = v2(@cos(angle), @sin(angle));
            rl.drawLineEx(at.add(ray.scale(4.5)), at.add(ray.scale(7)), 1, sun);
        }
    }
}

test "the day and night markers follow a tilted equator inside the dial rim" {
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
    try std.testing.expect(dialTrack(0).y > dial_center.y and dialTrack(1).y < dial_center.y);
    try std.testing.expectApproxEqAbs(0, rl.math.vector2Distance(dial_center, dialTrack(0).add(dialTrack(1)).scale(0.5)), 0.001);
    for ([_]f32{ 0, 1 }) |end| {
        try std.testing.expectApproxEqAbs(dial_major, rl.math.vector2Distance(dial_center, dialTrack(end)), 0.001);
        try std.testing.expect(rl.math.vector2Distance(dial_center, dialPoint(end)) + 7.3 < dial_radius);
    }
    for (dial_arc) |section| {
        try std.testing.expectApproxEqAbs(2 * dial_edge_outer, rl.math.vector2Distance(section[0], section[3]), 0.001);
        try std.testing.expectApproxEqAbs(2 * dial_edge_inner, rl.math.vector2Distance(section[1], section[2]), 0.001);
    }
    try std.testing.expectEqual(midday, dialPoint(dialProgress(vision.midnight).moon));
}

const equipment_icon_y = 39;
const equipment_icon_size = 44;
const equipment_footer_inset = 7;

fn equipmentSlot(h: f32, column: u8) rl.Rectangle {
    const slot_width = 66;
    const slot_height = 90;
    const pitch_x = slot_width + 12;
    const pitch_y = 72;
    const left = 30;
    const y = h - 26 - slot_height - @as(f32, if (column == 1) 0 else pitch_y);
    return .init(left + pitch_x * @as(f32, @floatFromInt(column)), y, slot_width, slot_height);
}

fn equipment(font: rl.Font, g: *const sim.Game, pad: bool, h: f32, prompts_opacity: f32) void {
    const gear = [_]hero_action.HeldItem{ g.held_off, g.held_main };
    for ([_]sim.progression.Hand{ .left, .right }) |hand| {
        const visible = g.heldForHand(hand) orelse continue;
        if (visible.opacity == 0) continue;
        const binding = if (hand == .left) bindings.swap_left else bindings.swap_weapon;
        const r = equipmentSlot(h, if (hand == .left) 0 else 2);
        const ix = r.x + r.width / 2;
        borderedPanel(r, art.faded(panel_fill, visible.opacity));
        for (gear) |held| {
            if (held.hand != hand or held.opacity == 0) continue;
            const item = held.item orelse continue;
            const opacity = held.opacity;
            if (equipmentIcon(item)) |mark| {
                art.icon(mark, ix, r.y + equipment_icon_y, equipment_icon_size, opacity);
            } else art.engraved(font, item.name(), ix, r.y + 32, 17, 0, art.faded(ivory, opacity));
            if (item == .bow) {
                const accent = rl.colorLerp(if (g.arrows == 0) dim else ivory, col(240, 119, 91, 255), calc.ramp(g.feel.dry_bow, 0, sim.stamina_flash_time));
                slotCount(r, g.arrows, accent, opacity);
            }
        }
        slotBinding(font, r, binding.hint(pad), visible.opacity * prompts_opacity);
    }
    const slot = equipmentSlot(h, 1);
    borderedPanel(slot, panel_fill);
    const mana_selection = transitions.mana_selection_reveal.update(g, g.selected_flask == .mana);
    const life_charges = g.flaskCharges(.life);
    const mana_charges = g.flaskCharges(.mana);
    const life_fill = transitions.life_flask_reveal.update(g, life_charges > 0);
    const mana_fill = transitions.mana_flask_reveal.update(g, mana_charges > 0);
    flaskInSlot(slot, life_charges, blood_edge, life_fill, 1 - mana_selection);
    flaskInSlot(slot, mana_charges, mana_tint, mana_fill, mana_selection);
    slotBinding(font, slot, bindings.cycle_flask.hint(pad), prompts_opacity);
}

fn flaskInSlot(bounds: rl.Rectangle, charges: u8, tint: rl.Color, filled: f32, opacity: f32) void {
    if (opacity == 0) return;
    const cx = bounds.x + bounds.width / 2;
    art.flaskIcon(tint, cx, bounds.y + equipment_icon_y, equipment_icon_size, filled, opacity);
    slotCount(bounds, charges, rl.colorLerp(dim, ivory, filled), opacity);
}

fn slotBinding(font: rl.Font, bounds: rl.Rectangle, hint: [:0]const u8, opacity: f32) void {
    if (opacity == 0) return;
    art.engravedAt(font, hint, bounds.x + equipment_footer_inset, .left, bounds.y + bounds.height - 23, 15, 0, art.faded(parchment, opacity));
}

fn slotCount(bounds: rl.Rectangle, value: u8, tint: rl.Color, opacity: f32) void {
    var buf: [4]u8 = undefined;
    const count = std.fmt.bufPrintZ(&buf, "{d}", .{value}) catch unreachable;
    art.engravedAt(art.data, count, bounds.x + bounds.width - equipment_footer_inset, .right, bounds.y + bounds.height - 25, 20, 0, art.faded(tint, opacity));
}

fn equipmentIcon(item: hero_action.Weapon) ?art.Icon {
    return switch (item) {
        .sword => .sword,
        .bow => .bow,
        .buckler => .shield,
        else => null,
    };
}

fn itemIcon(item: sim.Item) ?art.Icon {
    return switch (item) {
        .cracked_soul => .soul,
        .arrows => .arrows,
        else => equipmentIcon(item.equipment().?),
    };
}

fn itemGain(entry: loot_model.LootNotices.Entry, buf: []u8) [:0]const u8 {
    return switch (entry.item) {
        .cracked_soul => std.fmt.bufPrintZ(buf, "+{d} souls", .{entry.souls}) catch unreachable,
        .arrows => std.fmt.bufPrintZ(buf, "+{d} {s}", .{ entry.count, if (entry.count == 1) "arrow" else "arrows" }) catch unreachable,
        else => if (entry.count == 1) "Equipment" else std.fmt.bufPrintZ(buf, "Equipment x{d}", .{entry.count}) catch unreachable,
    };
}

pub fn drawScriptOverlay(font: rl.Font, g: *const sim.Game, layer: *retro.Screen) !void {
    if (g.script.wake) |wake| {
        const dark = wake.darkness();
        if (dark > 0) rl.drawRectangle(0, 0, rl.getScreenWidth(), rl.getScreenHeight(), art.faded(.black, dark));
    }
    if (g.script.title) |title| try drawAreaTitle(font, title, layer, 0);
}

pub fn drawAreaTitle(font: rl.Font, title: @import("script.zig").Title, layer: *retro.Screen, left: f32) !void {
    const opacity = title.opacity();
    if (opacity == 0) return;
    var buffer: [@import("script.zig").Label.max + 1]u8 = undefined;
    const text = std.fmt.bufPrintZ(&buffer, "{s}", .{title.text.items()}) catch unreachable;
    const view = View.screen();
    const size: f32 = 58;
    const spacing: f32 = 2.6;
    const padding = title_padding;
    const text_width = width(font, text, size, spacing);
    const available_width = view.w - left;
    const scale = titleFit(available_width, text_width);
    const half_line = @min(available_width * 0.46, text_width * scale * 0.62 + 12);
    const canvas_w = 2 * (half_line + padding);
    const canvas_h = size * scale + 2 * padding;
    const canvas_x = @max(left, (view.w - canvas_w) / 2);
    const dest = rl.Rectangle.init(canvas_x * view.scale, (view.h * 0.69 - padding) * view.scale, canvas_w * view.scale, canvas_h * view.scale);
    try beginTitleGraphic(layer, dest, canvas_w, canvas_h);
    const x = alignX(font, text, canvas_w / 2, size * scale, spacing * scale, .center);
    rl.drawTextEx(font, text, v2(x + 1, padding + 4), size * scale, spacing * scale, col(0, 0, 0, 174));
    art.engraved(font, text, canvas_w / 2, padding, size * scale, spacing * scale, ivory);
    titleRule(canvas_w / 2, padding + size * scale - 4, half_line, title.reveal());
    endTitleGraphic(layer, dest, title.dissolve(), opacity);
}

const title_padding: f32 = 24;

fn titleFit(available: f32, text_width: f32) f32 {
    return @min(1, available * 0.8 / @max(1, text_width));
}

fn endTitleGraphic(layer: *retro.Screen, dest: rl.Rectangle, dissolve: f32, opacity: f32) void {
    rl.endMode2D();
    rl.endTextureMode();
    layer.presentDissolvingTitle(dest, dissolve, opacity);
}

fn beginTitleGraphic(layer: *retro.Screen, dest: rl.Rectangle, w: f32, h: f32) !void {
    try layer.prepareGraphic(&.{}, dest);
    layer.begin(.blank);
    const height: f32 = @floatFromInt(layer.target.?.texture.height);
    _ = (View{ .w = w, .h = h, .scale = height / h }).enter();
}

fn drawDeathTitle(font: rl.Font, w: f32, h: f32, layer: *retro.Screen, opacity: f32, dissolve: f32) !void {
    const text = "YOU DIED";
    const size: f32 = 64;
    const spacing: f32 = 5;
    const padding = title_padding;
    const text_width = width(font, text, size, spacing);
    const scale = titleFit(w, text_width);
    const canvas_w = text_width * scale + 2 * padding;
    const canvas_h = size * scale + 2 * padding;
    const dest = rl.Rectangle.init((w - canvas_w) / 2, (h - canvas_h) / 2, canvas_w, canvas_h);
    try beginTitleGraphic(layer, dest, canvas_w, canvas_h);
    art.engraved(font, text, canvas_w / 2, padding, size * scale, spacing * scale, col(205, 83, 65, 255));
    endTitleGraphic(layer, dest, dissolve, opacity);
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

fn acquiredBanner(font: rl.Font, entry: loot_model.LootNotices.Entry, r: rl.Rectangle, k: f32) void {
    const scale = r.height / loot_banner_height;
    borderedPanel(r, art.faded(panel_fill, k));
    var text_x = r.x + r.width / 2;
    if (itemIcon(entry.item)) |mark| {
        const icon_x = r.x + 44 * scale;
        art.icon(mark, icon_x, r.y + r.height / 2, 62 * scale, k);
        if (scale == 1) art.frame(icon_x, r.y + r.height / 2, true, k);
        text_x += 34 * scale;
    }
    art.engraved(font, entry.item.name(), text_x, r.y + 11 * scale, 28 * scale, 0.6 * scale, art.faded(ivory, k));
    var buffer: [24]u8 = undefined;
    art.engraved(art.data, itemGain(entry, &buffer), text_x, r.y + 44 * scale, 18 * scale, 0, art.faded(parchment, k));
}

const loot_banner_width = 380;
const loot_banner_height = 74;
const loot_banner_gap = 8;
const loot_toast_width = 254;
const loot_toast_height = 46;
const loot_toast_gap = 6;

const purse_margin: f32 = 30;
const purse_rise: f32 = 56;
const purse_height: f32 = 30;
const loot_hint_rise: f32 = 23;

fn purseRect(w: f32, h: f32, souls_width: f32) rl.Rectangle {
    const purse_width = @max(62, souls_width + 41);
    return .init(w - purse_margin - purse_width, h - purse_rise, purse_width, purse_height);
}

fn lootHintY(purse: rl.Rectangle) f32 {
    return purse.y - loot_hint_rise;
}

fn firstToastY(purse: rl.Rectangle) f32 {
    return lootHintY(purse) - loot_toast_gap - loot_toast_height;
}

fn lootStackExtent(count: usize, size: f32, gap: f32) f32 {
    return @max(0, @as(f32, @floatFromInt(count)) * (size + gap) - gap);
}

const LootLayout = struct {
    banner_x: f32,
    banner_bottom: f32,
    banner_scale: f32,
    banner_columns: usize,
    toast_bottom: f32,
    toast_scale: f32,

    fn bannerBounds(layout: LootLayout, index: usize) rl.Rectangle {
        const banner_width = loot_banner_width * layout.banner_scale;
        const height = loot_banner_height * layout.banner_scale;
        const left = layout.banner_x - lootStackExtent(layout.banner_columns, banner_width, loot_banner_gap) / 2;
        const column: f32 = @floatFromInt(index % layout.banner_columns);
        const row: f32 = @floatFromInt(index / layout.banner_columns);
        return .init(left + column * (banner_width + loot_banner_gap), layout.banner_bottom - height - row * (height + loot_banner_gap * layout.banner_scale), banner_width, height);
    }
};

fn lootLayout(view: View, purse: rl.Rectangle, popups: usize, toasts: usize) LootLayout {
    const top = mana_bar.y + mana_bar.height + 8;
    const toast_left = purse.x + purse.width - loot_toast_width;
    const toast_bottom = firstToastY(purse) + loot_toast_height;
    const toast_height = lootStackExtent(toasts, loot_toast_height, loot_toast_gap);
    const toast_scale = @min(1, (toast_bottom - top) / @max(1, toast_height));
    const toast_top = toast_bottom - toast_height * toast_scale;
    const banner_height = lootStackExtent(popups, loot_banner_height, loot_banner_gap);
    var x = view.w / 2;
    const slot = equipmentSlot(view.h, 2);
    var bottom = view.h - 148;
    if (x - loot_banner_width / 2 < slot.x + slot.width) bottom = @min(bottom, slot.y - 23);
    if (toasts > 0 and x + loot_banner_width / 2 > toast_left) {
        const above_toasts = toast_top - 23;
        if (above_toasts - banner_height >= top) {
            bottom = @min(bottom, above_toasts);
        } else {
            x = toast_left - 8 - loot_banner_width / 2;
            bottom = @min(bottom, slot.y - 23);
        }
    }
    const columns: usize = if (banner_height > 2 * (bottom - top)) 2 else 1;
    const rows = (popups + columns - 1) / columns;
    const row_height = lootStackExtent(rows, loot_banner_height, loot_banner_gap);
    const width_scale = (loot_banner_width - lootStackExtent(columns, 0, loot_banner_gap)) / (loot_banner_width * @as(f32, @floatFromInt(columns)));
    return .{
        .banner_x = x,
        .banner_bottom = bottom,
        .banner_scale = @min(width_scale, (bottom - top) / @max(1, row_height)),
        .banner_columns = columns,
        .toast_bottom = toast_bottom,
        .toast_scale = toast_scale,
    };
}

fn interactionLayout(view: View, purse: rl.Rectangle, toast_prompt_width: ?f32) struct { x: f32, scale: f32 } {
    const center_x = view.w / 2;
    const text_width = toast_prompt_width orelse return .{ .x = center_x, .scale = 1 };
    const gap: f32 = 8;
    const toast_left = purse.x + purse.width - loot_toast_width - gap;
    if (center_x + text_width / 2 <= toast_left) return .{ .x = center_x, .scale = 1 };
    const equipment_slot = equipmentSlot(view.h, 2);
    const left = equipment_slot.x + equipment_slot.width + gap;
    const available = toast_left - left;
    if (available <= 0) return .{ .x = center_x, .scale = 1 };
    if (text_width > available) return .{ .x = left + available / 2, .scale = available / text_width };
    return .{ .x = toast_left - text_width / 2, .scale = 1 };
}

fn drawLootNotices(font: rl.Font, g: *const sim.Game, pad: bool, view: View, purse: rl.Rectangle) void {
    const dismiss = controls.byPad(pad, struct {
        fn hint(comptime on_pad: bool) [:0]const u8 {
            return comptime bindings.confirm.hint(on_pad) ++ " Dismiss";
        }
    }.hint);
    const edge = purse.x + purse.width;
    const hint_y = lootHintY(purse);
    const layout = lootLayout(view, purse, g.loot_notices.popups.len, g.loot_notices.toasts.len);
    var banners: usize = 0;
    var banner_alpha: f32 = 0;
    var i = g.loot_notices.popups.len;
    while (i > 0) {
        i -= 1;
        const entry = g.loot_notices.popups.constSlice()[i];
        const alpha = entry.opacity(g.loot_notices.time);
        if (alpha == 0) continue;
        acquiredBanner(font, entry, layout.bannerBounds(banners), alpha);
        banners += 1;
        banner_alpha = @max(banner_alpha, alpha);
    }
    if (banner_alpha > 0) center(font, dismiss, layout.banner_x, layout.banner_bottom + 3, 16, 0, art.faded(parchment, banner_alpha));

    const toast_scale = layout.toast_scale;
    const toast_height = loot_toast_height * toast_scale;
    var toast_y = layout.toast_bottom - toast_height;
    var toast_alpha: f32 = 0;
    for (g.loot_notices.toasts.constSlice()) |entry| {
        const alpha = entry.opacity(g.loot_notices.time);
        if (alpha == 0) continue;
        const slide = 1 - calc.ease(g.loot_notices.time - entry.at, 0, loot_model.LootNotices.fade);
        const x = std.math.lerp(edge - loot_toast_width, view.w, slide);
        borderedPanel(.init(x, toast_y, loot_toast_width, toast_height), art.faded(panel_fill, alpha));
        var text_x = x + 13;
        if (itemIcon(entry.item)) |mark| {
            art.icon(mark, x + 24, toast_y + toast_height / 2, 33 * toast_scale, alpha);
            text_x = x + 47;
        }
        label(font, entry.item.name(), text_x, toast_y + 12 * toast_scale, 22 * toast_scale, 0.3, art.faded(ivory, alpha));
        if (entry.count > 1 or entry.item == .arrows) {
            var buffer: [12]u8 = undefined;
            const count = std.fmt.bufPrintZ(&buffer, "x{d}", .{entry.count}) catch unreachable;
            art.engravedAt(art.data, count, x + loot_toast_width - 13, .right, toast_y + 15 * toast_scale, 17 * toast_scale, 0, art.faded(parchment, alpha));
        }
        toast_y -= (loot_toast_height + loot_toast_gap) * toast_scale;
        toast_alpha = @max(toast_alpha, alpha);
    }
    if (banner_alpha == 0 and toast_alpha > 0) right(font, dismiss, edge, hint_y, 16, 0, art.faded(parchment, toast_alpha));
}

test "loot banners, interaction prompts and status meters fit the lower HUD" {
    const size = @import("menu.zig").min_window;
    for ([_]View{ .{ .w = size.x, .h = size.y, .scale = 1 }, .{ .w = 1280, .h = 720, .scale = 1 } }) |view| {
        const purse = purseRect(view.w, view.h, 0);
        const edge = purse.x + purse.width;
        const poison_area = rl.Rectangle.init(
            view.w / 2 - status_width / 2 - meter_border_pad,
            view.h - poison_rise - status_label_rise,
            status_width + 2 * meter_border_pad,
            status_label_rise + status_height + meter_border_pad,
        );
        const bleed_area = rl.Rectangle.init(poison_area.x + bleed_offset, view.h - bleed_rise - status_label_rise, poison_area.width, poison_area.height);
        for ([_]struct { popups: usize, toasts: usize }{
            .{ .popups = 2, .toasts = 0 },
            .{ .popups = 2, .toasts = 2 },
            .{ .popups = 2, .toasts = loot_model.LootNotices.item_count },
            .{ .popups = loot_model.LootNotices.item_count, .toasts = loot_model.LootNotices.item_count },
        }) |count| {
            const layout = lootLayout(view, purse, count.popups, count.toasts);
            const text_width: f32 = 254;
            const prompt = interactionLayout(view, purse, if (count.toasts > 0) text_width else null);
            const prompt_width = text_width * prompt.scale;
            const interaction = rl.Rectangle.init(prompt.x - prompt_width / 2, view.h - interaction_rise, prompt_width, 25);
            const first = layout.bannerBounds(0);
            const top = layout.bannerBounds(count.popups - 1).y;
            const right_card = layout.bannerBounds(layout.banner_columns - 1);
            const banner = rl.Rectangle.init(first.x, top, right_card.x + right_card.width - first.x, layout.banner_bottom + 19 - top);
            try std.testing.expect(banner.x >= 0 and banner.y > mana_bar.y + mana_bar.height);
            try std.testing.expect(!overlaps(banner, equipmentSlot(view.h, 2)) and !overlaps(banner, interaction));
            try std.testing.expect(layout.banner_scale >= 0.45);
            if (count.toasts > 0) {
                const toast_height = lootStackExtent(count.toasts, loot_toast_height, loot_toast_gap) * layout.toast_scale;
                const toasts = rl.Rectangle.init(edge - loot_toast_width, layout.toast_bottom - toast_height, loot_toast_width, toast_height);
                try std.testing.expect(toasts.y > mana_bar.y + mana_bar.height);
                try std.testing.expect(!overlaps(banner, toasts) and !overlaps(interaction, toasts));
            }
            try std.testing.expect(!overlaps(interaction, poison_area) and !overlaps(interaction, bleed_area));
            try std.testing.expect(!overlaps(interaction, equipmentSlot(view.h, 2)));
        }
        try std.testing.expect(!overlaps(poison_area, bleed_area));
        try std.testing.expect(firstToastY(purse) + loot_toast_height <= bleed_area.y);
        try std.testing.expect(!overlaps(bleed_area, purse) and !overlaps(poison_area, equipmentSlot(view.h, 2)));
    }
}

fn overlaps(a: rl.Rectangle, b: rl.Rectangle) bool {
    return a.x < b.x + b.width and b.x < a.x + a.width and a.y < b.y + b.height and b.y < a.y + a.height;
}

const sword_tip_height = 326;
const dodge_tip_height = 294;
const tip_body_size = 32;
const tip_title_size = 40;
const tip_leading = 38;
const tip_inset = 32;
const tip_paragraph = 90;
const tip_icon = v2(52, 46);

fn tipHeading(font: rl.Font, box: rl.Rectangle, title: [:0]const u8, color: rl.Color) void {
    label(font, title, box.x + 90, box.y + 24, tip_title_size, 0, color);
}

fn tipPanel(w: f32, h: f32, height: f32) rl.Rectangle {
    const panel_width = 620;
    return .init((w - panel_width) / 2, (h - height) / 2, panel_width, height);
}

fn damageTipHeight(flask: hero_action.Flask) f32 {
    return if (flask == .life) 224 else 252;
}

fn tipButton(panel_bounds: rl.Rectangle) rl.Rectangle {
    return .init(panel_bounds.x + panel_bounds.width - 216, panel_bounds.y + panel_bounds.height - 66, 184, 42);
}

pub fn stepSwordTip(g: *sim.Game, input: controls.MenuInput, pointer: rl.Vector2, size: rl.Vector2, dt: f32) bool {
    if (g.state != .playing) return false;
    const tip = &g.tips.sword;
    const was_active = tip.active;
    const pause = stepTip(&tip.active, &tip.opacity, input, pointer, size, sword_tip_height, dt);
    if (was_active and !tip.active and tip.hand == null) tip.waiting_for_equip = true;
    return pause;
}

pub fn stepTutorialTip(g: *sim.Game, input: controls.MenuInput, pointer: rl.Vector2, size: rl.Vector2, dt: f32) bool {
    const tip = g.tutorial(true) orelse return false;
    const paused = switch (tip) {
        .sword => stepSwordTip(g, input, pointer, size, dt),
        .dodge => stepTip(&g.tips.dodge.active, &g.tips.dodge.opacity, input, pointer, size, dodge_tip_height, dt),
        .damage => stepTip(&g.tips.damage.active, &g.tips.damage.opacity, input, pointer, size, damageTipHeight(g.selected_flask), dt),
    };
    return paused or g.tutorialPauses();
}

fn stepTip(active: *bool, opacity: *f32, input: controls.MenuInput, pointer: rl.Vector2, size: rl.Vector2, height: f32, dt: f32) bool {
    const was_active = active.*;
    if (!was_active and opacity.* == 0) return false;
    if (input.confirm or input.backRequested()) active.* = false;
    if (active.* and input.mouse_pressed) {
        if (rl.checkCollisionPointRec(pointer, tipButton(tipPanel(size.x, size.y, height)))) active.* = false;
    }
    const delta = dt / ui_fade;
    opacity.* = calc.approach(opacity.*, if (active.*) 1 else 0, delta, delta);
    return was_active or opacity.* > 0;
}

test "a sword tip only dismisses clicks inside its drawn button" {
    var g = sim.Game{ .tips = .{ .sword = .{ .active = true, .opacity = 1 } } };
    const size = v2(800, 480);
    const button = tipButton(tipPanel(size.x, size.y, sword_tip_height));
    const outside = v2(button.x + 1, button.y - 1);
    const inside = v2(button.x + 1, button.y + 1);
    try std.testing.expect(stepSwordTip(&g, .{ .mouse_pressed = true }, outside, size, ui_fade));
    try std.testing.expect(g.tips.sword.active);
    try std.testing.expect(stepSwordTip(&g, .{ .mouse_pressed = true }, inside, size, ui_fade));
    try std.testing.expect(!g.tips.sword.active and g.tips.sword.opacity == 0);
}

fn swordTip(font: rl.Font, view: View, pad: bool, hand: ?sim.progression.Hand, alpha: f32) void {
    if (alpha == 0) return;
    const box = tipFrame(view, sword_tip_height, alpha);
    art.icon(.sword, box.x + tip_icon.x, box.y + tip_icon.y, 52, alpha);
    tipHeading(font, box, if (hand == null) "Sword found" else "Sword equipped", art.faded(ivory, alpha));
    const prompts_for_input = struct {
        fn tome(comptime gamepad: bool) [:0]const u8 {
            return "Open the Tome with " ++ bindings.tome.hint(gamepad) ++ ".";
        }

        fn equipment(comptime gamepad: bool) [:0]const u8 {
            return "Choose Equipment with " ++ bindings.part.hint(gamepad) ++ ".";
        }
    };
    const text_color = art.faded(ivory, alpha);
    const x = box.x + tip_inset;
    const y = box.y + 86;
    if (hand) |wielding| {
        var buffer: [128]u8 = undefined;
        const grasp = std.fmt.bufPrintZ(&buffer, "You grasp the sword in your {s} hand.", .{@tagName(wielding)}) catch unreachable;
        label(art.data, grasp, x, y, tip_body_size, 0, text_color);
        label(art.data, "It feels light and balanced.", x, y + tip_leading, tip_body_size, 0, text_color);
        const light = if (wielding == .right) bindings.attack else bindings.guard;
        const strong = if (wielding == .right) bindings.heavy else bindings.parry;
        const swing = std.fmt.bufPrintZ(&buffer, "Swing it quickly with {s},", .{light.hint(pad)}) catch unreachable;
        label(art.data, swing, x, y + tip_paragraph, tip_body_size, 0, text_color);
        const strong_swing = std.fmt.bufPrintZ(&buffer, "or press {s} for a stronger attack.", .{strong.hint(pad)}) catch unreachable;
        label(art.data, strong_swing, x, y + tip_paragraph + tip_leading, tip_body_size, 0, text_color);
    } else {
        label(art.data, controls.byPad(pad, prompts_for_input.tome), x, y, tip_body_size, 0, text_color);
        label(art.data, controls.byPad(pad, prompts_for_input.equipment), x, y + tip_leading, tip_body_size, 0, text_color);
        label(art.data, "Use the slot arrows to equip Sword to either hand.", x, y + tip_paragraph, tip_body_size, 0, text_color);
        label(art.data, "Activate the slot if needed.", x, y + tip_paragraph + tip_leading, tip_body_size, 0, text_color);
    }
    tipDismiss(box, pad, alpha);
}

fn tipFrame(view: View, height: f32, alpha: f32) rl.Rectangle {
    const box = tipPanel(view.w, view.h, height);
    rect(0, 0, view.w, view.h, rl.Color.black.fade(0.34 * alpha));
    borderedPanel(box, art.faded(ink, alpha));
    return box;
}

fn tipDismiss(box: rl.Rectangle, pad: bool, alpha: f32) void {
    const button = tipButton(box);
    rl.drawRectangleRec(button, art.faded(button_fill, alpha));
    smallBorder(button, art.faded(.white, alpha));
    const hint = struct {
        fn text(comptime gamepad: bool) [:0]const u8 {
            return bindings.confirm.hint(gamepad) ++ controls.hint_gap ++ "Dismiss";
        }
    };
    const size = 26;
    center(art.data, controls.byPad(pad, hint.text), button.x + button.width / 2, button.y + (button.height - size) / 2, size, 0, art.faded(ivory, alpha));
}

fn dodgeTip(view: View, pad: bool, alpha: f32) void {
    if (alpha == 0) return;
    const box = tipFrame(view, dodge_tip_height, alpha);
    const copy = struct {
        fn roll(comptime gamepad: bool) [:0]const u8 {
            return "Press " ++ bindings.roll.hint(gamepad) ++ " to roll out of the way of an attack.";
        }

        fn run(comptime gamepad: bool) [:0]const u8 {
            return "Hold " ++ bindings.run.hint(gamepad) ++ " to run.";
        }
    };
    const color = art.faded(ivory, alpha);
    const x = box.x + tip_inset;
    const y = box.y + 39;
    label(art.data, controls.byPad(pad, copy.roll), x, y, tip_body_size, 0, color);
    label(art.data, "You have invincibility frames while rolling.", x, y + tip_leading, tip_body_size, 0, color);
    label(art.data, controls.byPad(pad, copy.run), x, y + 92, tip_body_size, 0, color);
    label(art.data, "Rolling and running deplete stamina.", x, y + 92 + tip_leading, tip_body_size, 0, color);
    tipDismiss(box, pad, alpha);
}

fn damageTip(font: rl.Font, view: View, pad: bool, flask: hero_action.Flask, alpha: f32) void {
    if (alpha == 0) return;
    const box = tipFrame(view, damageTipHeight(flask), alpha);
    art.flaskIcon(blood_edge, box.x + tip_icon.x, box.y + tip_icon.y, 42, 1, alpha);
    const text_color = art.faded(ivory, alpha);
    tipHeading(font, box, "You've taken damage.", text_color);
    var buffer: [128]u8 = undefined;
    const swap = bindings.cycle_flask.hint(pad);
    const use = bindings.drink_flask.hint(pad);
    const x = box.x + tip_inset;
    const y = box.y + 90;
    if (flask == .mana) {
        const line = std.fmt.bufPrintZ(&buffer, "Switch to your Life flask by pressing {s},", .{swap}) catch unreachable;
        label(art.data, line, x, y, tip_body_size, 0, text_color);
        const follow = std.fmt.bufPrintZ(&buffer, "then use it with {s}.", .{use}) catch unreachable;
        label(art.data, follow, x, y + tip_leading, tip_body_size, 0, text_color);
    } else {
        const line = std.fmt.bufPrintZ(&buffer, "You can use a flask by pressing {s}.", .{use}) catch unreachable;
        label(art.data, line, x, y, tip_body_size, 0, text_color);
    }
    tipDismiss(box, pad, alpha);
}

pub const ui_fade: f32 = 0.15;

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

const StatusMeter = struct {
    reveal: Reveal = .{},
    fraction: f32 = 0,
    text: [:0]const u8 = "",

    fn update(status: *StatusMeter, g: *const sim.Game, ailment: *const ailment_model.TimedAilment, active_label: [:0]const u8, buildup_label: [:0]const u8) f32 {
        const text: ?[:0]const u8 = if (g.state != .playing) null else if (ailment.active()) active_label else if (ailment.buildup.fraction > 0) buildup_label else null;
        const opacity = status.reveal.update(g, text != null);
        if (text) |value| {
            status.text = value;
            status.fraction = ailment.fraction();
        }
        return opacity;
    }

    fn draw(status: *const StatusMeter, font: rl.Font, x: f32, y: f32, color: rl.Color, opacity: f32) void {
        if (opacity == 0) return;
        meter(rl.Rectangle.init(x - status_width / 2, y, status_width, status_height), status.fraction, color, 0, opacity);
        art.engraved(font, status.text, x, y - status_label_rise, 19, 0.5, art.faded(parchment, opacity));
    }
};

const status_width: f32 = 144;
const status_height: f32 = 7;
const status_label_rise: f32 = 25;
const poison_rise: f32 = 62;
const bleed_rise: f32 = 57;
const bleed_offset = status_width + 16;
const interaction_rise: f32 = 119;

const DeathReveal = struct {
    fade: Reveal = .{},
    dissolve: f32 = 0,

    fn update(r: *DeathReveal, g: *const sim.Game) f32 {
        if (g.state != .dead) return r.fade.update(g, false);
        const fall = g.fallProgress();
        r.dissolve = calc.ramp(fall, 0.2, 1);
        r.fade = .{ .game = g, .time = g.time, .value = calc.ease(fall, 0, 0.15) };
        return r.fade.value;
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

const Transitions = struct {
    health_chip: Chip = .{},
    poison_status: StatusMeter = .{},
    bleed_status: StatusMeter = .{},
    interaction_prompt: Prompt = .{},
    playtest_hint_reveal: Reveal = .{},
    banner_reveal: Reveal = .{},
    banner_text: [:0]const u8 = "",
    death_reveal: DeathReveal = .{},
    mana_selection_reveal: Reveal = .{},
    life_flask_reveal: Reveal = .{},
    mana_flask_reveal: Reveal = .{},
    bar_reveals: [sim.foe_slots]Reveal = @splat(.{}),
    lock_reveals: [sim.foe_slots]Reveal = @splat(.{}),
};

var transitions = Transitions{};

pub fn resetTransitions() void {
    transitions = .{};
}

test "independent captures at the same time start with the selected flask visible" {
    defer resetTransitions();
    var g = sim.Game{};
    resetTransitions();
    try std.testing.expectEqual(@as(f32, 0), transitions.mana_selection_reveal.update(&g, g.selected_flask == .mana));
    g.selected_flask = .mana;
    resetTransitions();
    try std.testing.expectEqual(@as(f32, 1), transitions.mana_selection_reveal.update(&g, g.selected_flask == .mana));
}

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

test "the death title fades in before dissolving and keeps its last shape as it fades on rising" {
    var g: sim.Game = undefined;
    g.state = .dead;
    g.time = 10;
    g.death_age = 0;
    var title = DeathReveal{};
    try std.testing.expectEqual(@as(f32, 0), title.update(&g));
    g.death_age = 0.27;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), title.update(&g), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), title.dissolve);
    g.death_age = 0.6;
    try std.testing.expectEqual(@as(f32, 1), title.update(&g));
    try std.testing.expectEqual(@as(f32, 0), title.dissolve);
    g.death_age = 1.8;
    try std.testing.expectEqual(@as(f32, 1), title.update(&g));
    try std.testing.expect(title.dissolve > 0 and title.dissolve < 1);
    g.death_age = 3.6;
    try std.testing.expectEqual(@as(f32, 1), title.update(&g));
    try std.testing.expectEqual(@as(f32, 1), title.dissolve);
    g.state = .playing;
    g.death_age = 0;
    g.time += ui_fade / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), title.update(&g), 0.0001);
    try std.testing.expectEqual(@as(f32, 1), title.dissolve);
    g.time += ui_fade;
    try std.testing.expectEqual(@as(f32, 0), title.update(&g));
}

test "interaction text fades through zero before the next action appears" {
    var game: sim.Game = .{};
    game.time = 3;
    var prompt = Prompt{};
    try std.testing.expectEqual(@as(f32, 1), prompt.update(&game, "Open chest"));
    game.time += ui_fade / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), prompt.update(&game, "Interact"), 0.001);
    try std.testing.expectEqualStrings("Open chest", prompt.text.constSlice());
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
    const caption = std.fmt.bufPrintZ(&buf, "{s} marks   {d} caught", .{ controls.keyGlyph(frame_watch.mark_key), frame_watch.captures() }) catch unreachable;
    right(art.data, caption, end, top + tall + 4, 14, 0, parchment);
}

pub fn draw(font: rl.Font, g: *const sim.Game, phase: f32, pad: bool, camera: rl.Camera3D, settings: *const Settings, foe_visibility: *const [sim.foe_slots]f32, context: enum { play, playtest }, performance: bool, area: *@import("arena.zig").Arena, title_layer: *retro.Screen) !void {
    const pixels = @import("render_target.zig").windowPixels();
    const view = View{ .w = pixels.x, .h = pixels.y, .scale = 1 };
    _ = view.enter();
    defer rl.endMode2D();
    const w = view.w;
    const h = view.h;
    dayDial(phase);
    const hp = @as(f32, @floatFromInt(g.hp)) / @as(f32, @floatFromInt(g.stats.maxHp()));
    meter(health_bar, hp, if (g.poisoned()) poison else blood, transitions.health_chip.update(g, hp), 1);
    const sb = stamina_bar;
    meter(sb, g.stamina / g.stats.maxStamina(), endurance, 0, 1);
    meter(mana_bar, g.mana / g.stats.maxMana(), mana_tint, 0, 1);
    if (g.feel.mana_flash > 0 or g.feel.stamina_flash > 0) {
        const stamina_fade = calc.ramp(g.feel.stamina_flash, 0, sim.stamina_flash_time);
        rl.beginBlendMode(.additive);
        if (g.feel.mana_flash > 0) smallBorder(outset(mana_bar, meter_border_pad), hudManaFlash(g.feel.mana_flash));
        if (g.feel.stamina_flash > 0) {
            const amber = flashAmber(calc.fromByte(235) * stamina_fade);
            smallBorder(outset(sb, meter_border_pad), amber);
        }
        rl.endBlendMode();
        if (g.feel.stamina_flash > 0) rl.drawRectangleRec(sb, col(234, 146, 74, @intFromFloat(80 * stamina_fade)));
    }
    var buf: [64]u8 = undefined;
    if (performance) {
        const fps = rl.getFPS();
        const perf = std.fmt.bufPrintZ(&buf, "{d} fps   {d:.1} ms", .{ fps, 1000 / @as(f32, @floatFromInt(@max(1, fps))) }) catch unreachable;
        right(art.data, perf, w - 30, 18, 16, 0, parchment);
        if (frame_watch.on) frameGraph(w - 30, 40);
    }
    const dying = transitions.death_reveal.update(g);
    equipment(font, g, pad, h, 1 - dying);
    const souls = std.fmt.bufPrintZ(&buf, "{d}", .{g.souls}) catch unreachable;
    const purse = purseRect(w, h, width(art.data, souls, 21, 0));
    panel(purse, button_fill);
    smallBorder(purse, .white);
    art.icon(.soul, purse.x + 16, purse.y + 15, 26, 1);
    art.engravedAt(art.data, souls, purse.x + purse.width - 10, .right, purse.y + 4, 21, 0, parchment);
    const poison_alpha = transitions.poison_status.update(g, &g.ailments.poison, "Poisoned", "Poison buildup");
    const bleed_alpha = transitions.bleed_status.update(g, &g.ailments.bleed, "Bleeding", "Bleed buildup");
    transitions.poison_status.draw(font, w / 2, h - poison_rise, poison, poison_alpha);
    transitions.bleed_status.draw(font, w / 2 + bleed_offset, h - bleed_rise, blood_edge, bleed_alpha);
    const hint_alpha = transitions.playtest_hint_reveal.update(g, context == .playtest and g.script.wake == null) * (1 - dying);
    if (hint_alpha > 0) {
        art.engraved(font, controls.byPad(pad, playtestHint), w / 2, h - 39, 19, 0.3, art.faded(parchment, hint_alpha));
    }

    const action: ?[]const u8 = if (g.state != .playing) null else if (g.reachable(area)) |reach| switch (reach) {
        .item, .chest_item => "Take loot",
        .chest => "Open chest",
        .crystal => "Rest",
        .soul_bud => "Recover souls",
        .bridge => "Fell trunk",
        .gate => "Open gate",
        .inspect_gate => "Inspect gate",
        .cave => "Traverse",
        .inspect_vines => "Inspect vines",
        .ladder => "Mount ladder",
    } else if (g.resting == null and g.script.prompt_ready and !g.script.active and g.script.fade == 0) "Interact" else null;
    const prompt_text = if (g.climb != null)
        (if (pad) comptime prompts.Icon.ls.text() ++ " Up / Down" ++ controls.hint_gap ++ "Climb" else comptime controls.arrow_glyphs.vertical ++ controls.hint_gap ++ "Climb")
    else if (action) |a|
        std.fmt.bufPrint(&buf, "{s}" ++ controls.hint_gap ++ "{s}", .{ bindings.interact.hint(pad), a }) catch unreachable
    else
        "";
    const prompt = transitions.interaction_prompt.update(g, prompt_text) * (1 - g.script.fade);
    if (prompt > 0) {
        const shown = std.fmt.bufPrintZ(&buf, "{s}", .{transitions.interaction_prompt.text.constSlice()}) catch unreachable;
        const size = 23;
        const spacing = 0.5;
        const layout = interactionLayout(view, purse, if (g.loot_notices.toasts.len != 0) width(font, shown, size, spacing) else null);
        art.engraved(font, shown, layout.x, h - interaction_rise, size * layout.scale, spacing * layout.scale, art.faded(ivory, prompt));
    }
    if (g.state == .playing) drawLootNotices(font, g, pad, view, purse);
    var projector: ?retro.Projector = null;
    for (&g.foes, foe_visibility, &transitions.bar_reveals, &transitions.lock_reveals, 0..) |*f, shown, *bar_reveal, *lock_reveal, i| {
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
            rl.drawCircleGradient(@intFromFloat(@round(center_pt.x)), @intFromFloat(@round(center_pt.y)), 9, rl.Color.white.fade(0.48 * ring), rl.Color.white.fade(0));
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
    const banner_now = if (g.state == .playing and g.feel.feedback_time > 0) g.feel.feedback.banner() else null;
    if (banner_now) |s| transitions.banner_text = s;
    const banner = transitions.banner_reveal.update(g, banner_now != null);
    if (banner > 0) {
        if (projector == null) projector = retro.Projector.init(camera, pixels, settings);
        const p = view.toView(projector.?.project(sim.v(g.pos.x, g.pos.y + 2.5, g.pos.z)));
        art.engraved(font, transitions.banner_text, p.x, p.y - 10, 22, 2, art.faded(gild, banner));
    }
    if (dying > 0) {
        rect(0, h / 2 - 58, w, 116, art.faded(col(16, 17, 19, 224), dying));
        rl.endMode2D();
        defer _ = view.enter();
        try drawDeathTitle(font, w, h, title_layer, dying, transitions.death_reveal.dissolve);
    }
    if (g.resting) |r| if (r.curtain() > 0) rect(0, 0, w, h, col(0, 0, 0, calc.toByte(r.curtain())));
    if (!g.script.active and g.script.fade == 0) if (g.tutorial(false)) |tip| switch (tip) {
        .sword => swordTip(font, view, pad, g.tips.sword.hand, g.tips.sword.opacity),
        .dodge => dodgeTip(view, pad, g.tips.dodge.opacity),
        .damage => damageTip(font, view, pad, g.selected_flask, g.tips.damage.opacity),
    };
}

const panel_inset: f32 = 26;
const rule_gap: f32 = 11;
const row_step: f32 = 30;
fn flashAmber(opacity: f32) rl.Color {
    return col(246, 179, 92, calc.toByte(opacity));
}

fn hudManaFlash(time: f32) rl.Color {
    return flashAmber(calc.ramp(time, 0, sim.stamina_flash_time));
}

const listed = blk: {
    var list: []const controls.Binding = &.{};
    for (controls.action_bindings) |a| {
        if (a.field != .toggle_lock) list = list ++ .{a.binding};
    }
    const all = list ++ .{ bindings.advance, bindings.tome, bindings.pause };
    break :blk all[0..all.len].*;
};
const title_height: f32 = 60;
fn moveHint(pad: bool) [:0]const u8 {
    return bindings.move.hint(pad);
}
fn aimHint(pad: bool) [:0]const u8 {
    return if (pad) prompts.Icon.rs.text() else comptime prompts.Icon.pointer.text() ++ " Point during mouse actions";
}
const unlisted = [_]struct { name: [:0]const u8, hint: *const fn (bool) [:0]const u8 }{
    .{ .name = "Move", .hint = moveHint },
    .{ .name = "Aim", .hint = aimHint },
};
const list_gap: f32 = 8;
const lock_step: f32 = 28;
const hour_step: f32 = 43;
const footer_height: f32 = 41;
const controls_size = v2(526, title_height + rule_gap + (unlisted.len + listed.len) * row_step + list_gap + rule_gap + lock_step + hour_step + footer_height);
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
    bindingRow(font, x, y + row, bindings.toggle_lock.name, bindings.toggle_lock.hint(pad));
    row += lock_step;
    bindingRow(font, x, y + row, bindings.target.name, bindings.target.hint(pad));
    row += hour_step;
    const hour: u32 = @intFromFloat(vision.hourOf(phase));
    var buf: [24]u8 = undefined;
    label(font, std.fmt.bufPrintZ(&buf, "Hour   {d:0>2}", .{hour}) catch unreachable, x + panel_inset, y + row, 17, 0, gild);
    const back = backButton(w, h);
    rl.drawRectangleRec(back, button_fill);
    center(font, bindings.back.prompt(pad), back.x + back.width / 2, back.y + 5, 19, 0, ivory);
}

fn bindingRow(font: rl.Font, x: f32, y: f32, name: [:0]const u8, hint: [:0]const u8) void {
    label(font, name, x + panel_inset, y, 20, 0, ivory);
    right(font, hint, x + panel_right, y, 19, 0, gild);
}
