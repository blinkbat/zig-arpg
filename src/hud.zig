const prompts = @import("prompt_text.zig");
const std = @import("std");
const rl = @import("raylib");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const retro = @import("retro.zig");
const hero_action = @import("hero_action.zig");
const ailment_model = @import("ailments.zig");
const mother_lantern = @import("mother_lantern.zig");
const warrior = @import("skeleton_warrior.zig");
const hazard_model = @import("lantern_hazards.zig");
const wardrobe = @import("wardrobe.zig");
const loot_model = @import("loot.zig");
const Settings = retro.Settings;
const controls = @import("controls.zig");
const bindings = controls.bindings;
const art = @import("hud_art.zig");
const frame_watch = @import("frame_watch.zig");
const calc = @import("calc.zig");
pub const CommandRow = @import("command_row.zig");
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

pub const withAlpha = art.withAlpha;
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

pub fn glyphScale(font: rl.Font, text: []const u8, size: f32) ?f32 {
    if (font.texture.id == 0 or !calc.validText(text)) return null;
    return size / @as(f32, @floatFromInt(font.baseSize));
}

pub fn fitText(font: rl.Font, text: [:0]u8, max_width: f32, size: f32) [:0]const u8 {
    if (!prompts.has(text)) if (glyphScale(font, text, size)) |scale| {
        var it = std.unicode.Utf8View.initUnchecked(text).iterator();
        var advance: f32 = 0;
        var widest: f32 = 0;
        var fit: usize = 0;
        while (it.nextCodepoint()) |ch| {
            if (ch == '\n') {
                widest = @max(widest, advance);
                advance = 0;
            } else advance += art.glyphAdvance(font, ch);
            if (@max(widest, advance) * scale <= max_width) fit = it.i;
        }
        text[fit] = 0;
        return text[0..fit :0];
    };
    var end = text.len;
    while (end > 0 and width(font, text[0..end :0], size, 0) > max_width) {
        end = calc.charStart(text, end - 1);
        text[end] = 0;
    }
    return text[0..end :0];
}

const fit_suffix = "...";
pub const fit_room = fit_suffix.len + 1;
pub const FittedName = [@import("world.zig").name_capacity + fit_room]u8;

pub fn fitName(font: rl.Font, buf: []u8, name: []const u8, max_width: f32, size: f32) [:0]const u8 {
    const full = copyText(buf, name);
    if (width(font, full, size, 0) <= max_width) return full;
    const short = fitText(font, full, max_width - width(font, fit_suffix, size, 0), size);
    const end = short.len + fit_suffix.len;
    if (end >= buf.len) return short;
    @memcpy(buf[short.len..end], fit_suffix);
    buf[end] = 0;
    return buf[0..end :0];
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
pub fn pointedRow(pointer: rl.Vector2, count: usize, rows: anytype, comptime rowAt: fn (@TypeOf(rows), usize) rl.Rectangle) ?usize {
    for (0..count) |i| if (rl.checkCollisionPointRec(pointer, rowAt(rows, i))) return i;
    return null;
}
pub const fadeToward = calc.fadeToward;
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
    pub fn unscaled(size: rl.Vector2) View {
        return .{ .w = size.x, .h = size.y, .scale = 1 };
    }
    pub fn toView(view: View, pixels: rl.Vector2) rl.Vector2 {
        return v2(pixels.x / view.scale, pixels.y / view.scale);
    }
    pub fn toPixels(view: View, box: rl.Rectangle) rl.Rectangle {
        return .init(box.x * view.scale, box.y * view.scale, box.width * view.scale, box.height * view.scale);
    }
    pub fn beginScissor(view: View, box: rl.Rectangle) void {
        const r = view.toPixels(box);
        rl.beginScissorMode(@intFromFloat(r.x), @intFromFloat(r.y), @intFromFloat(r.width), @intFromFloat(r.height));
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

pub fn drawNotice(font: rl.Font, text: [:0]const u8, row: f32, size: f32, spacing: f32, color: rl.Color) void {
    const view = View.begin();
    defer rl.endMode2D();
    center(font, text, view.w / 2, view.h * row, size, spacing, color);
}

const hud_margin = v2(30, 26);

pub const SaveNotice = struct {
    pub const duration: f32 = 2.6;
    age: f32 = duration,
    spin: f32 = 0,
    failed_slot: ?usize = null,

    pub fn saved(n: *SaveNotice) void {
        if (n.failed_slot != null or n.age >= duration) {
            n.* = .{ .age = 0 };
        } else {
            n.age = @min(n.age, ui_fade, duration - n.age);
        }
    }

    pub fn advance(n: *SaveNotice, dt: f32) void {
        if (n.age >= duration) return;
        n.age += dt;
        n.spin += dt;
    }

    fn opacity(n: SaveNotice) f32 {
        return calc.window(n.age, 0, ui_fade, duration - ui_fade, duration);
    }

    fn rim(t: f32) [3]rl.Vector2 {
        const quarter: f32 = std.math.pi / 2.0;
        const angle = @mod(t * quarter / 0.9, quarter) - quarter / 2;
        const side = 14 * @cos(angle);
        const front = 14 * @sin(angle);
        return .{ v2(-side, 0), v2(front, (side - @abs(front)) * 0.36), v2(side, 0) };
    }

    fn wire(n: SaveNotice, at: rl.Vector2, scale: f32, stroke: f32, tint: rl.Color) void {
        const top = at.add(v2(0, -26 * scale));
        const bottom = at.add(v2(0, 26 * scale));
        var prev: ?rl.Vector2 = null;
        for (rim(n.spin)) |offset| {
            const point = at.add(offset.scale(scale));
            rl.drawLineEx(top, point, stroke, tint);
            rl.drawLineEx(point, bottom, stroke, tint);
            if (prev) |p| rl.drawLineEx(p, point, stroke, tint);
            prev = point;
        }
    }

    const word = "SAVING";
    const caption = word ++ "...";
    const size: f32 = 13;
    const spacing = 0.5;
    const Layout = struct { crystal: rl.Vector2, text: rl.Vector2, compact: bool };

    fn layout(view: View, panel_rect: ?rl.Rectangle, toasts: usize, full_width: f32, word_width: f32) Layout {
        const x = view.w - hud_margin.x - full_width;
        var base = view.h - hud_margin.y;
        if (panel_rect) |box| {
            const bottom = box.y + box.height;
            if (box.x + box.width + loot_toast_gap > x and bottom > base - 48) {
                const y = (bottom + view.h) / 2;
                return .{ .crystal = v2(x - 12, y), .text = v2(x, y - size * 0.5), .compact = true };
            }
        } else {
            const purse = purseRect(view.w, view.h, 0);
            base = if (toasts == 0) purse.y - loot_toast_gap else lootLayout(view, purse, 0, toasts).toast_top - loot_toast_gap;
        }
        return .{
            .crystal = v2(x + word_width / 2 + (full_width - word_width) * 0.1, base - 32),
            .text = v2(x, base - size),
            .compact = false,
        };
    }

    pub fn draw(n: SaveNotice, font: rl.Font, g: *const sim.Game, ui: *const @import("menu.zig").State) void {
        const alpha = n.opacity();
        if (alpha == 0) return;
        if (n.failed_slot) |slot| {
            var buffer: [32]u8 = undefined;
            const message = std.fmt.bufPrintZ(&buffer, "Could not save to slot {d}", .{slot}) catch unreachable;
            return drawNotice(font, message, 0.73, 24, 0, ivory.fade(alpha));
        }
        const playing = ui.screen == .playing;
        const pixels = @import("render_target.zig").windowPixels();
        const view = (if (playing) View.unscaled(pixels) else View.fromPixels(pixels)).enter();
        defer rl.endMode2D();
        const box = if (playing) null else ui.character.panelBounds(view);
        const pos = layout(view, box, g.traveler.loot_notices.toasts.len, width(art.data, caption, size, spacing), width(art.data, word, size, spacing));
        const tint = col(163, 225, 255, 255).fade(alpha);
        const at = pos.crystal;
        const scale: f32 = if (pos.compact) 18.0 / 52.0 else 26.0 / 52.0;
        n.wire(at, scale, 4 * @sqrt(scale), col(11, 35, 59, 255).fade(alpha));
        n.wire(at, scale, 2 * @sqrt(scale), tint);
        if (!pos.compact) {
            for ([_]f32{ -3, -1, 1, 3 }) |i| {
                rl.drawLineEx(at.add(v2(i * 3, 36).scale(scale)), at.add(v2(i * 4, 32).scale(scale)), 1, tint);
            }
        }
        label(art.data, caption, pos.text.x, pos.text.y, size, spacing, tint);
    }
};

test "saving centers on the lettering and clears the panel, counters and pickups" {
    const Character = @import("character_view.zig").State;
    const crystal = Character.open(.crystal);
    const tree = Character.open(.passives);
    for ([_]rl.Vector2{ View.reference, v2(1280, 720), v2(1920, 1080), v2(2560, 1080) }) |pixels| {
        const view = View.fromPixels(pixels);
        const normal = SaveNotice.layout(view, crystal.panelBounds(view), 0, 42, 33);
        try std.testing.expect(!normal.compact);
        try std.testing.expectApproxEqAbs(normal.text.x + 16.5, normal.crystal.x, 1);
        try std.testing.expectEqual(hud_margin.x, view.w - normal.text.x - 42);
        try std.testing.expectEqual(hud_margin.y, view.h - normal.text.y - SaveNotice.size);
        const bounds = tree.panelBounds(view);
        const under = SaveNotice.layout(view, bounds, 0, 42, 33);
        try std.testing.expectEqual(pixels.x == View.reference_w, under.compact);
        if (under.compact) {
            try std.testing.expect(under.crystal.y - 10 > bounds.y + bounds.height and under.crystal.y + 10 < view.h);
        }
        const hud_view = View.unscaled(pixels);
        for (0..4) |count| {
            const play = SaveNotice.layout(hud_view, null, count, 42, 33);
            const purse = purseRect(hud_view.w, hud_view.h, 0);
            const top = if (count == 0) purse.y else lootLayout(hud_view, purse, 0, count).toast_top;
            try std.testing.expect(play.text.y + SaveNotice.size <= top - loot_toast_gap);
        }
    }
}

test "saving turns the crystal and renews its fade without restarting the spin" {
    var notice: SaveNotice = .{};
    try std.testing.expectEqual(@as(f32, 0), notice.opacity());
    notice.saved();
    notice.advance(ui_fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), notice.opacity(), 0.001);
    const early = SaveNotice.rim(notice.spin);
    notice.advance(0.45 - notice.spin);
    const middle = SaveNotice.rim(notice.spin);
    try std.testing.expect(early[1].x < 0 and middle[2].x > early[2].x);
    try std.testing.expectApproxEqAbs(@as(f32, 0), middle[1].x, 0.001);
    try std.testing.expectEqual(@as(f32, 1), notice.opacity());
    notice.advance(SaveNotice.duration - notice.age - ui_fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), notice.opacity(), 0.001);
    const spin = notice.spin;
    notice.saved();
    try std.testing.expectEqual(spin, notice.spin);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), notice.opacity(), 0.001);
    notice.advance(SaveNotice.duration);
    try std.testing.expectEqual(@as(f32, 0), notice.opacity());
}

const meter_border_pad = 4;
const health_bar = rl.Rectangle.init(hud_margin.x + 2 * dial_radius + 12 + meter_border_pad, 24, 300, 19);
const meter_gap = 6;
const stamina_bar = barBelow(health_bar, 260, 15);
const mana_bar = barBelow(stamina_bar, 220, 12);

fn barBelow(above: rl.Rectangle, w: f32, h: f32) rl.Rectangle {
    return .init(above.x, above.y + above.height + 2 * meter_border_pad + meter_gap, w, h);
}

test "the visible gaps between player meter frames are equal" {
    const hp = outset(health_bar, meter_border_pad);
    const stamina = outset(stamina_bar, meter_border_pad);
    const mana = outset(mana_bar, meter_border_pad);
    try std.testing.expectEqual(@as(f32, meter_gap), stamina.y - (hp.y + hp.height));
    try std.testing.expectEqual(@as(f32, meter_gap), mana.y - (stamina.y + stamina.height));
}

const parchment = col(216, 205, 180, 255);
const blood = col(158, 36, 28, 255);
const blood_edge = col(204, 66, 52, 255);
const mana_tint = col(83, 144, 195, 255);
const poison = col(118, 166, 84, 255);
const root_pale = art.faded(wardrobe.Part.lantern_bulbs.color(), 0.85);
const blind_pale = art.faded(wardrobe.hexColor(mother_lantern.flash_tint, 255), 0.85);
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

const Indicators = ailment_model.Indicators;

fn statusMote(kind: Indicators.Kind, t: f32, i: usize) rl.Vector2 {
    const seed = @as(f32, @floatFromInt(i));
    const angle = seed * 2.4 + t * 3.9;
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

test "status indicators lift poison, drop blood and curl blindness around the head" {
    try std.testing.expect(statusMote(.poison, 0.8, 0).y < statusMote(.poison, 0.2, 0).y);
    try std.testing.expect(statusMote(.bleed, 0.8, 0).y > statusMote(.bleed, 0.2, 0).y);
    try std.testing.expect(statusMote(.blinded, 0, 0).x > 0 and statusMote(.blinded, 0.7, 0).x < 0);
    try std.testing.expect(statusMote(.confused, 0, 0).x > 0 and statusMote(.confused, std.math.pi, 0).x < 0);
}

fn moteCount(kind: Indicators.Kind) usize {
    return switch (kind) {
        .confused => dizzy.count,
        .poison => 6,
        .burning => 8,
        .bleed => 4,
        .blinded => 11,
    };
}

fn moteFade(t: f32) f32 {
    return calc.window(t, 0, 0.14, 0.76, 1);
}

const Mote = struct {
    t: f32,
    seed: usize,
    size: f32 = 1,
    intensity: f32 = 1,
};

fn moteAt(kind: Indicators.Kind, time: f32, i: usize, actor: usize) Mote {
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

test "status indicators vary drops, bubbles and flames between heads and across cycles without jitter" {
    for ([_]Indicators.Kind{ .poison, .burning, .bleed }) |kind| {
        var varied = false;
        for (0..moteCount(kind)) |i| {
            const a = statusMote(kind, 0.35, i);
            const b = statusMote(kind, 0.35, i + 17);
            try std.testing.expect((a.y < statusMote(kind, 0.8, i).y) == (kind == .bleed));
            if (@abs(a.x - b.x) > 12) varied = true;
        }
        const first = moteAt(kind, 0.3, 0, 0);
        try std.testing.expect(varied and first.seed == moteAt(kind, 0.31, 0, 0).seed);
        const next = moteAt(kind, 1.3, 0, 0);
        try std.testing.expect(first.seed != next.seed and first.size != next.size and first.intensity != next.intensity);
        try std.testing.expect(first.seed != moteAt(kind, 0.3, 0, 1).seed);
    }
}

test "status indicators always keep at least two solid motes in view" {
    for (std.enums.values(Indicators.Kind)) |kind| {
        if (kind == .confused) continue;
        for (0..1000) |frame| {
            const time = 12.5 + @as(f32, @floatFromInt(frame)) * 0.01;
            var solid: usize = 0;
            for (0..moteCount(kind)) |i| {
                if (moteFade(moteAt(kind, time, i, 0).t) == 1) solid += 1;
            }
            try std.testing.expect(solid >= 2);
        }
    }
}

fn drawIndicators(font: rl.Font, status: *const Indicators, over: rl.Vector2, time: f32, visibility: f32, actor: usize) void {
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

fn meter(r: rl.Rectangle, fraction: f32, color: rl.Color, chip: f32, opacity: f32) void {
    const frame = outset(r, meter_border_pad);
    panel(frame, art.faded(panel_fill, opacity));
    smallBorder(frame, art.faded(.white, opacity));
    const end = r.width * std.math.clamp(fraction, 0, 1);
    if (chip * r.width > end) rect(r.x + end, r.y, chip * r.width - end, r.height, art.faded(chip_tint, opacity));
    rect(r.x, r.y, end, r.height, art.faded(color, opacity));
    art.paper(.init(r.x, r.y, end, r.height), art.faded(color, 0.7 * opacity));
    rect(r.x, r.y + r.height * 0.70, end, r.height * 0.30, art.faded(col(0, 0, 0, 89), opacity));
    rect(r.x, r.y, end, 1, art.faded(rl.colorLerp(color, .white, 0.30), opacity));
    if (end >= 2 and end < r.width) rect(r.x + end - 2, r.y, 2, r.height, art.faded(withAlpha(parchment, 100), opacity));
}

const Chip = struct {
    // Bars that refill every tick let the fill rise into the shadow instead of clearing it.
    regenerates: bool = false,
    game: ?*const sim.Game = null,
    time: f32 = 0,
    last: f32 = 0,
    value: f32 = 0,
    hold_until: f32 = 0,
    full: f32 = 0,

    fn update(c: *Chip, g: *const sim.Game, fraction: f32, full: f32) f32 {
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

const chip_hold: f32 = 0.42;
const chip_drain: f32 = 0.55;
const chip_tint = col(180, 98, 58, 226);

test "lost health holds, then drains, and resets on healing, restart or a new maximum" {
    var game = sim.Game{ .time = 1 };
    var chip = Chip{};
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 1, 100));
    game.time = 2;
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 0.5, 100));
    game.time = 2 + chip_hold;
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 0.5, 100));
    game.time += 0.2;
    try std.testing.expectApproxEqAbs(1 - chip_drain * 0.2, chip.update(&game, 0.5, 100), 0.0001);
    try std.testing.expectEqual(@as(f32, 0.7), chip.update(&game, 0.7, 100));
    game.time = 0;
    try std.testing.expectEqual(@as(f32, 0.4), chip.update(&game, 0.4, 100));
    try std.testing.expectEqual(@as(f32, 0.3), chip.update(&game, 0.3, 105));
}

test "spent stamina leaves a shadow that regeneration fills into" {
    var game = sim.Game{ .time = 1 };
    var chip = Chip{ .regenerates = true };
    _ = chip.update(&game, 1, 125);
    game.time += sim.tick;
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 0.6, 125));
    game.time += sim.tick;
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 0.62, 125));
    game.time += chip_hold + 0.2;
    try std.testing.expectApproxEqAbs(1 - chip_drain * (0.2 + sim.tick), chip.update(&game, 0.7, 125), 0.0001);
    game.time += 1;
    try std.testing.expectEqual(@as(f32, 0.8), chip.update(&game, 0.8, 125));
}

pub fn clockText(buf: *[8]u8, phase: f32) [:0]const u8 {
    const minutes: u32 = @intFromFloat(vision.hourOf(phase) * 60);
    return std.fmt.bufPrintZ(buf, "{d:0>2}:{d:0>2}", .{ minutes / 60, minutes % 60 }) catch unreachable;
}

const dial_radius: f32 = 28;
const dial_center = v2(hud_margin.x + dial_radius, (health_bar.y + mana_bar.y + mana_bar.height) / 2);
const dial_marker_reach = dial_radius * 0.33;
const dial_stroke = dial_radius * 0.061;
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

const DialSky = struct {
    top: rl.Color,
    bottom: rl.Color,

    fn at(phase: f32) DialSky {
        const skies = [_]DialSky{
            .{ .top = col(70, 61, 66, 255), .bottom = col(38, 36, 42, 255) },
            .{ .top = col(79, 67, 45, 255), .bottom = col(42, 37, 30, 255) },
            .{ .top = col(80, 54, 62, 255), .bottom = col(43, 32, 38, 255) },
            .{ .top = col(44, 57, 76, 255), .bottom = col(26, 31, 43, 255) },
        };
        const time = @mod(phase, 1) * skies.len;
        const i: usize = @intFromFloat(time);
        const a = skies[i];
        const b = skies[(i + 1) % skies.len];
        const t = calc.ease(time - @floor(time), 0, 1);
        return .{ .top = rl.colorLerp(a.top, b.top, t), .bottom = rl.colorLerp(a.bottom, b.bottom, t) };
    }

    fn color(sky: DialSky, y: f32) rl.Color {
        return rl.colorLerp(sky.top, sky.bottom, 0.5 + (y - dial_center.y) / (2 * dial_radius));
    }

    const edge = blk: {
        var points: [65]rl.Vector2 = undefined;
        for (&points, 0..) |*p, i| {
            const angle = std.math.tau * @as(f32, @floatFromInt(i)) / (points.len - 1);
            p.* = v2(dial_center.x + dial_radius * @sin(angle), dial_center.y + dial_radius * @cos(angle));
        }
        break :blk points;
    };

    fn draw(sky: DialSky) void {
        const gl = rl.gl;
        gl.rlBegin(gl.rl_triangles);
        for (edge[0 .. edge.len - 1], edge[1..]) |a, b| {
            for ([_]rl.Vector2{ dial_center, a, b }) |p| {
                const c = sky.color(p.y);
                gl.rlColor4ub(c.r, c.g, c.b, c.a);
                gl.rlVertex2f(p.x, p.y);
            }
        }
        gl.rlEnd();
    }
};

test "the dial shades from light to dark and cycles through muted gold, rose and blue" {
    const noon = DialSky.at(vision.noon).top;
    const dusk = DialSky.at(vision.dusk).top;
    const night = DialSky.at(vision.midnight).top;
    try std.testing.expect(noon.r > noon.g and noon.g > noon.b);
    try std.testing.expect(dusk.r > dusk.b and dusk.b > dusk.g);
    try std.testing.expect(night.b > night.g and night.g > night.r);
    for (0..24) |i| {
        const sky = DialSky.at(vision.phaseAtHour(@floatFromInt(i)));
        const top = sky.top;
        try std.testing.expect(top.r > sky.bottom.r and top.g > sky.bottom.g and top.b > sky.bottom.b);
        try std.testing.expect(@max(top.r, top.g, top.b) < 90);
    }
    try std.testing.expectEqual(DialSky.at(0), DialSky.at(1));
}

fn dayDial(phase: f32) void {
    const daylight = calc.ease(vision.sunElevation(phase), -0.08, 0.08);
    const progress = dialProgress(phase);
    const sky = DialSky.at(phase);
    sky.draw();
    const rim = rl.colorLerp(button_fill, gild, 0.86);
    drawDialArc(rim);
    rl.drawRing(dial_center, dial_radius - dial_stroke, dial_radius, 0, 360, 64, rim);

    if (daylight < 1) {
        const at = dialPoint(progress.moon);
        const moon = 1 - daylight;
        rl.drawCircleV(at, dial_radius * 0.30, art.faded(sky.color(at.y), moon));
        rl.drawCircleV(at, dial_radius * 0.235, art.faded(gild, moon));
        rl.drawCircleV(at.add(v2(dial_radius * 0.115, dial_radius * -0.08)), dial_radius * 0.21, art.faded(sky.color(at.y), moon));
    }
    if (daylight > 0) {
        const at = dialPoint(progress.sun);
        const sun = art.faded(gild, daylight);
        rl.drawCircleV(at, dial_marker_reach, art.faded(sky.color(at.y), daylight));
        rl.drawCircleV(at, dial_radius * 0.135, sun);
        for (0..8) |i| {
            const angle = std.math.tau * @as(f32, @floatFromInt(i)) / 8;
            const ray = v2(@cos(angle), @sin(angle));
            rl.drawLineEx(at.add(ray.scale(dial_radius * 0.205)), at.add(ray.scale(dial_radius * 0.32)), 1, sun);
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
        try std.testing.expect(rl.math.vector2Distance(dial_center, dialPoint(end)) + dial_marker_reach < dial_radius);
    }
    for (dial_arc) |section| {
        try std.testing.expectApproxEqAbs(2 * dial_edge_outer, rl.math.vector2Distance(section[0], section[3]), 0.001);
        try std.testing.expectApproxEqAbs(2 * dial_edge_inner, rl.math.vector2Distance(section[1], section[2]), 0.001);
    }
    try std.testing.expectEqual(midday, dialPoint(dialProgress(vision.midnight).moon));
}

const equipment_size = v2(66, 90);
const equipment_gap = 12;
const equipment_pitch = v2(equipment_size.x + equipment_gap, 72);
const equipment_icon_size = 48;
const tally_size = 20;
const tally_inset = v2(9, 5);
const tally_pad = v2(5, 1);

const EquipmentSlot = enum { spell, left, right, flask };

fn equipmentSlot(h: f32, which: EquipmentSlot) rl.Rectangle {
    const cell: rl.Vector2 = switch (which) {
        .spell => v2(1, 0),
        .left => v2(0, 1),
        .right => v2(2, 1),
        .flask => v2(1, 2),
    };
    const top = h - hud_margin.y - equipment_size.y - 2 * equipment_pitch.y;
    return .init(hud_margin.x + cell.x * equipment_pitch.x, top + cell.y * equipment_pitch.y, equipment_size.x, equipment_size.y);
}

pub fn equipmentArea(h: f32) rl.Rectangle {
    const spell = equipmentSlot(h, .spell);
    const flask = equipmentSlot(h, .flask);
    const left = equipmentSlot(h, .left).x;
    const east = equipmentSlot(h, .right);
    return .init(left, spell.y, east.x + east.width - left, flask.y + flask.height - spell.y);
}

test "the equipment cross staggers four frames that never overlap" {
    const size = @import("menu.zig").min_window;
    const slots = std.enums.values(EquipmentSlot);
    for (slots, 0..) |a, i| for (slots[i + 1 ..]) |b| try std.testing.expect(!rl.checkCollisionRecs(equipmentSlot(size.y, a), equipmentSlot(size.y, b)));
    const spell = equipmentSlot(size.y, .spell);
    const left = equipmentSlot(size.y, .left);
    const east = equipmentSlot(size.y, .right);
    const flask = equipmentSlot(size.y, .flask);
    try std.testing.expectEqual(left.x + left.width + equipment_gap, spell.x);
    try std.testing.expectEqual(spell.x + spell.width + equipment_gap, east.x);
    try std.testing.expectEqual(spell.x, flask.x);
    try std.testing.expectEqual(left.y, east.y);
    try std.testing.expectEqual(left.y - spell.y, flask.y - left.y);
    try std.testing.expectEqual(size.y - hud_margin.y, flask.y + flask.height);
    try std.testing.expectEqual(hud_margin.x, equipmentArea(size.y).x);
}

fn equipment(g: *const sim.Game, h: f32) void {
    const gear = [_]hero_action.HeldItem{ g.held_off, g.held_main };
    for ([_]sim.progression.Hand{ .left, .right }) |hand| {
        const r = equipmentSlot(h, if (hand == .left) .left else .right);
        art.slot(r, if (g.heldForHand(hand)) |visible| visible.opacity else 0);
        for (gear) |held| {
            if (held.hand != hand or held.opacity == 0) continue;
            const item = held.item orelse continue;
            const mark = equipmentIcon(item) orelse continue;
            art.icon(mark, r.x + r.width / 2, r.y + r.height / 2, equipment_icon_size, held.opacity);
            if (item == .bow) {
                const accent = rl.colorLerp(if (g.traveler.arrows == 0) dim else ivory, col(240, 119, 91, 255), calc.ramp(g.feel.dry_bow, 0, sim.stamina_flash_time));
                slotCount(r, g.traveler.arrows, accent, held.opacity);
            }
        }
    }
    spellSlot(g, equipmentSlot(h, .spell));
    const slot = equipmentSlot(h, .flask);
    art.slot(slot, 1);
    const mana_selection = transitions.mana_selection_reveal.update(g, g.traveler.selected_flask == .mana);
    const life_charges = g.flaskCharges(.life);
    const mana_charges = g.flaskCharges(.mana);
    const life_fill = transitions.life_flask_reveal.update(g, life_charges > 0);
    const mana_fill = transitions.mana_flask_reveal.update(g, mana_charges > 0);
    flaskInSlot(slot, life_charges, blood_edge, life_fill, 1 - mana_selection);
    flaskInSlot(slot, mana_charges, mana_tint, mana_fill, mana_selection);
}

fn spellSlot(g: *const sim.Game, r: rl.Rectangle) void {
    const memorized = g.traveler.memorized;
    if (memorized) |spell| transitions.shown_spell = spell;
    const held = transitions.spell_reveal.update(g, memorized != null);
    art.slot(r, held);
    const spell = transitions.shown_spell orelse return;
    if (held == 0) return;
    const ready = transitions.spell_ready_reveal.update(g, g.traveler.mana >= g.castManaCost(false));
    const tint = rl.colorLerp(art.faded(dim, unready_spell_opacity), art.gild, ready);
    art.iconIn(spellIcon(spell), r.x + r.width / 2, r.y + r.height / 2, equipment_icon_size, art.faded(tint, held));
}

const unready_spell_opacity = 0.45;

fn flaskInSlot(bounds: rl.Rectangle, charges: u8, tint: rl.Color, filled: f32, opacity: f32) void {
    if (opacity == 0) return;
    art.flaskIcon(tint, bounds.x + bounds.width / 2, bounds.y + bounds.height / 2, equipment_icon_size, filled, opacity);
    slotCount(bounds, charges, rl.colorLerp(dim, ivory, filled), opacity);
}

fn slotCount(bounds: rl.Rectangle, value: u8, tint: rl.Color, opacity: f32) void {
    var buf: [4]u8 = undefined;
    const count = std.fmt.bufPrintZ(&buf, "{d}", .{value}) catch unreachable;
    const text_width = width(art.data, count, tally_size, 0);
    const right_edge = bounds.x + bounds.width - tally_inset.x;
    const top = bounds.y + bounds.height - tally_inset.y - tally_size;
    art.tallyShelf(.init(right_edge - text_width - tally_pad.x, top - tally_pad.y, text_width + 2 * tally_pad.x, tally_size + 2 * tally_pad.y), opacity);
    art.engravedAt(art.data, count, right_edge, .right, top, tally_size, 0, art.faded(tint, opacity));
}

pub fn equipmentIcon(item: hero_action.Weapon) ?art.Icon {
    return switch (item) {
        .buckler => .shield,
        .empty => null,
        inline else => |gear| @field(art.Icon, @tagName(gear)),
    };
}

fn spellIcon(spell: sim.progression.Spell) art.Icon {
    return switch (spell) {
        inline else => |s| @field(art.Icon, @tagName(s)),
    };
}

fn itemIcon(item: sim.Item) ?art.Icon {
    return switch (item) {
        .cracked_fragment => .fragment,
        .arrows => .arrows,
        inline else => |gear| equipmentIcon(comptime gear.equipment().?),
    };
}

fn itemGain(entry: loot_model.LootNotices.Entry, buf: []u8) [:0]const u8 {
    return switch (entry.item) {
        .cracked_fragment => std.fmt.bufPrintZ(buf, "+{d} {s}", .{ entry.fragments, fragmentLabel(entry.fragments) }) catch unreachable,
        .arrows => std.fmt.bufPrintZ(buf, "+{d} {s}", .{ entry.count, if (entry.count == 1) "arrow" else "arrows" }) catch unreachable,
        inline else => |gear| blk: {
            _ = comptime gear.equipment().?;
            break :blk if (entry.count == 1) "Equipment" else std.fmt.bufPrintZ(buf, "Equipment x{d}", .{entry.count}) catch unreachable;
        },
    };
}

pub fn fragmentLabel(count: u32) [:0]const u8 {
    return if (count == 1) "Fragment" else "Fragments";
}

test "loot shows the actual Fragment credit even with one space left" {
    var buf: [32]u8 = undefined;
    var entry = loot_model.LootNotices.Entry.init(.cracked_fragment, 0);
    entry.fragments = 1;
    try std.testing.expectEqualStrings("+1 Fragment", itemGain(entry, &buf));
    entry.fragments = 20;
    try std.testing.expectEqualStrings("+20 Fragments", itemGain(entry, &buf));
}

pub fn drawScriptOverlay(font: rl.Font, g: *const sim.Game, layer: *retro.Screen) !void {
    if (g.script.wake) |wake| {
        windowCurtain(wake.darkness());
    }
    if (g.script.title) |title| try drawAreaTitle(font, title, layer, 0);
}

pub fn drawAreaTitle(font: rl.Font, title: @import("script.zig").Title, layer: *retro.Screen, left: f32) !void {
    const opacity = title.opacity();
    if (opacity == 0) return;
    var buffer: [@import("script.zig").Label.max + 1]u8 = undefined;
    const text = copyText(&buffer, title.text.items());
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
    const dest = view.toPixels(.init(canvas_x, view.h * 0.69 - padding, canvas_w, canvas_h));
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
        art.frame(icon_x, r.y + r.height / 2, scale, k);
        text_x += 34 * scale;
    }
    art.engraved(font, entry.item.name(), text_x, r.y + 11 * scale, loot_banner_title * scale, 0.6 * scale, art.faded(ivory, k));
    var buffer: [24]u8 = undefined;
    art.engraved(art.data, itemGain(entry, &buffer), text_x, r.y + 44 * scale, 18 * scale, 0, art.faded(parchment, k));
}

const loot_banner_width = 380;
const loot_banner_height = 74;
const loot_banner_gap = 8;
const loot_banner_title = 28;
const legible_title: f32 = 10;
const loot_toast_width = 254;
const loot_toast_height = 46;
const loot_toast_gap = 6;

const purse_height: f32 = 46;
const fragments_size: f32 = 32;
const play_hint_size: f32 = 28;
const loot_hint_size: f32 = 24;
const loot_hint_width: f32 = 136;
const loot_hint_height = loot_hint_size + 8;
const loot_hint_rise = loot_hint_height + loot_toast_gap;

fn purseRect(w: f32, h: f32, fragments_width: f32) rl.Rectangle {
    const purse_width = @max(94, fragments_width + 60);
    return .init(w - hud_margin.x - purse_width, h - hud_margin.y - purse_height, purse_width, purse_height);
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
    toast_top: f32,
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
    var clear_below = purse.y;
    for (std.enums.values(Status)) |status| {
        const bounds = statusBounds(view.w, view.h, status);
        if (toast_left < bounds.x + bounds.width) clear_below = @min(clear_below, bounds.y);
    }
    const toast_bottom = clear_below - loot_toast_gap;
    const toast_height = lootStackExtent(toasts, loot_toast_height, loot_toast_gap);
    const toast_scale = @min(1, (toast_bottom - top) / @max(1, toast_height));
    const toast_top = toast_bottom - toast_height * toast_scale;
    const banner_height = lootStackExtent(popups, loot_banner_height, loot_banner_gap);
    var x = view.w / 2;
    var span: f32 = loot_banner_width;
    var beside_toasts: ?f32 = null;
    var bottom = belowEquipment(view.h, x - span / 2, x + span / 2, view.h - 148);
    if (toasts > 0 and x + loot_banner_width / 2 > toast_left) {
        const above_toasts = toast_top - loot_hint_rise;
        if (above_toasts - banner_height >= top) {
            bottom = @min(bottom, above_toasts);
        } else {
            const spell = equipmentSlot(view.h, .spell);
            const right_edge = toast_left - 8;
            span = @max(loot_banner_width / 2, right_edge - (spell.x + spell.width + 8));
            beside_toasts = right_edge;
            bottom = belowEquipment(view.h, right_edge - span, right_edge, bottom);
        }
    }
    const columns: usize = if (banner_height > 2 * (bottom - top)) 2 else 1;
    const rows = (popups + columns - 1) / columns;
    const row_height = lootStackExtent(rows, loot_banner_height, loot_banner_gap);
    const width_scale = @min(1, (span - lootStackExtent(columns, 0, loot_banner_gap)) / (loot_banner_width * @as(f32, @floatFromInt(columns))));
    const scale = @min(width_scale, (bottom - top) / @max(1, row_height));
    if (beside_toasts) |right_edge| x = right_edge - lootStackExtent(columns, loot_banner_width * scale, loot_banner_gap) / 2;
    return .{
        .banner_x = x,
        .banner_bottom = bottom,
        .banner_scale = scale,
        .banner_columns = columns,
        .toast_bottom = toast_bottom,
        .toast_top = toast_top,
        .toast_scale = toast_scale,
    };
}

fn belowEquipment(h: f32, left: f32, right_edge: f32, bottom: f32) f32 {
    var lowest = bottom;
    for (std.enums.values(EquipmentSlot)) |which| {
        const slot = equipmentSlot(h, which);
        if (left < slot.x + slot.width and slot.x < right_edge) lowest = @min(lowest, slot.y - loot_hint_rise);
    }
    return lowest;
}

fn healthFraction(f: *const sim.Foe) f32 {
    return @as(f32, @floatFromInt(f.hp)) / @as(f32, @floatFromInt(f.max_hp));
}

fn overlapsEquipment(r: rl.Rectangle, h: f32) bool {
    for (std.enums.values(EquipmentSlot)) |which| if (rl.checkCollisionRecs(r, equipmentSlot(h, which))) return true;
    return false;
}

fn commandBounds(view: View, purse: rl.Rectangle) rl.Rectangle {
    const flask = equipmentSlot(view.h, .flask);
    const inset = @max(flask.x + flask.width, view.w - purse.x) + 12;
    const height = play_hint_size + 8;
    return .init(inset, view.h - height - 7, view.w - 2 * inset, height);
}

const dismiss_verb = "Dismiss";

// The modal on top takes the confirm press, so the hint gives way to it.
fn lootHintOpacity(g: *const sim.Game) f32 {
    return (1 - g.script.fade) * (1 - g.tipOpacity());
}

test "the loot hint gives way to dialogue and tutorial tips" {
    var game = sim.Game{};
    try std.testing.expectEqual(@as(f32, 1), lootHintOpacity(&game));
    game.script.fade = 0.25;
    try std.testing.expectEqual(@as(f32, 0.75), lootHintOpacity(&game));
    game.script.fade = 1;
    try std.testing.expectEqual(@as(f32, 0), lootHintOpacity(&game));
    game.script.fade = 0;
    inline for (comptime std.enums.values(sim.Game.Tutorial)) |tip| {
        @field(game.traveler.tips, @tagName(tip)).opacity = 1;
        try std.testing.expectEqual(@as(f32, 0), lootHintOpacity(&game));
        @field(game.traveler.tips, @tagName(tip)).opacity = 0;
    }
}

fn drawLootNotices(font: rl.Font, g: *const sim.Game, pad: bool, view: View, purse: rl.Rectangle, fade: f32) void {
    if (g.traveler.loot_notices.popups.len == 0 and g.traveler.loot_notices.toasts.len == 0) return;
    const edge = purse.x + purse.width;
    const layout = lootLayout(view, purse, g.traveler.loot_notices.popups.len, g.traveler.loot_notices.toasts.len);
    var banners: usize = 0;
    var banner_alpha: f32 = 0;
    var i = g.traveler.loot_notices.popups.len;
    while (i > 0) {
        i -= 1;
        const entry = g.traveler.loot_notices.popups.constSlice()[i];
        const alpha = entry.opacity(g.traveler.loot_notices.time) * fade;
        if (alpha == 0) continue;
        acquiredBanner(font, entry, layout.bannerBounds(banners), alpha);
        banners += 1;
        banner_alpha = @max(banner_alpha, alpha);
    }

    const toast_scale = layout.toast_scale;
    const toast_height = loot_toast_height * toast_scale;
    var toast_y = layout.toast_bottom - toast_height;
    for (g.traveler.loot_notices.toasts.constSlice()) |entry| {
        const alpha = entry.opacity(g.traveler.loot_notices.time) * fade;
        if (alpha == 0) continue;
        const slide = 1 - calc.ease(g.traveler.loot_notices.time - entry.at, 0, loot_model.LootNotices.fade);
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
    }
    if (g.state != .playing or banner_alpha == 0) return;
    const bounds = rl.Rectangle.init(layout.banner_x - loot_hint_width / 2, layout.banner_bottom + loot_toast_gap, loot_hint_width, loot_hint_height);
    var dismiss = CommandRow{ .pad = pad, .size = loot_hint_size, .backing = true };
    dismiss.reveal(bindings.confirm.with(pad, dismiss_verb), lootHintOpacity(g) * banner_alpha);
    dismiss.draw(bounds, ivory);
}

test "loot banners, interaction prompts and status meters fit the lower HUD" {
    const size = @import("menu.zig").min_window;
    for ([_]View{
        View.unscaled(size),
        View.fromPixels(size),
        View.fromPixels(View.reference),
        View.unscaled(v2(1280, 720)),
    }) |view| {
        const purse = purseRect(view.w, view.h, 0);
        const edge = purse.x + purse.width;
        const poison_area = statusBounds(view.w, view.h, .poison);
        const bleed_area = statusBounds(view.w, view.h, .bleed);
        const blind_area = statusBounds(view.w, view.h, .blind);
        const confusion_area = statusBounds(view.w, view.h, .confusion);
        const fire_area = statusBounds(view.w, view.h, .burning);
        try std.testing.expect(!overlapsEquipment(fire_area, view.h) and !rl.checkCollisionRecs(fire_area, purse));
        for (std.enums.values(Status)) |status| {
            if (status != .burning) try std.testing.expect(!rl.checkCollisionRecs(fire_area, statusBounds(view.w, view.h, status)));
        }
        try std.testing.expect(!rl.checkCollisionRecs(confusion_area, poison_area));
        try std.testing.expect(!rl.checkCollisionRecs(confusion_area, statusBounds(view.w, view.h, .root)));
        try std.testing.expect(!rl.checkCollisionRecs(blind_area, poison_area) and !overlapsEquipment(blind_area, view.h));
        const boss = outset(BossMeter.bounds(view), meter_border_pad);
        for ([_]rl.Rectangle{ health_bar, stamina_bar, mana_bar }) |bar| try std.testing.expect(!rl.checkCollisionRecs(outset(bar, meter_border_pad), .init(boss.x, boss.y - boss_name_rise + meter_border_pad, boss.width, boss.height + boss_name_rise)));
        for ([_]struct { popups: usize, toasts: usize }{
            .{ .popups = 2, .toasts = 0 },
            .{ .popups = 2, .toasts = 2 },
            .{ .popups = 2, .toasts = loot_model.LootNotices.item_count },
            .{ .popups = loot_model.LootNotices.item_count, .toasts = loot_model.LootNotices.item_count },
        }) |count| {
            const layout = lootLayout(view, purse, count.popups, count.toasts);
            const interaction = commandBounds(view, purse);
            try std.testing.expect(interaction.width >= 300 and !rl.checkCollisionRecs(interaction, purse));
            const first = layout.bannerBounds(0);
            const top = layout.bannerBounds(count.popups - 1).y;
            const right_card = layout.bannerBounds(layout.banner_columns - 1);
            const banner = rl.Rectangle.init(first.x, top, right_card.x + right_card.width - first.x, layout.banner_bottom + loot_hint_rise - top);
            try std.testing.expect(banner.x >= 0 and banner.y > mana_bar.y + mana_bar.height);
            try std.testing.expect(!overlapsEquipment(banner, view.h) and !rl.checkCollisionRecs(banner, interaction));
            try std.testing.expect(loot_banner_title * layout.banner_scale >= legible_title);
            if (count.toasts > 0) {
                const toast_height = lootStackExtent(count.toasts, loot_toast_height, loot_toast_gap) * layout.toast_scale;
                const toasts = rl.Rectangle.init(edge - loot_toast_width, layout.toast_bottom - toast_height, loot_toast_width, toast_height);
                try std.testing.expect(toasts.y > mana_bar.y + mana_bar.height);
                try std.testing.expect(layout.toast_bottom <= purse.y - loot_toast_gap);
                if (view.w >= 1280) try std.testing.expectEqual(purse.y - loot_toast_gap, layout.toast_bottom);
                for (std.enums.values(Status)) |status| try std.testing.expect(!rl.checkCollisionRecs(statusBounds(view.w, view.h, status), toasts));
                try std.testing.expect(!rl.checkCollisionRecs(banner, toasts) and !rl.checkCollisionRecs(interaction, toasts));
            }
            try std.testing.expect(!rl.checkCollisionRecs(interaction, poison_area) and !rl.checkCollisionRecs(interaction, bleed_area));
            try std.testing.expect(!overlapsEquipment(interaction, view.h));
        }
        try std.testing.expect(!rl.checkCollisionRecs(poison_area, bleed_area));
        try std.testing.expect(!rl.checkCollisionRecs(bleed_area, purseRect(view.w, view.h, 80)));
        try std.testing.expect(!rl.checkCollisionRecs(bleed_area, purse) and !overlapsEquipment(poison_area, view.h));
    }
}

const sword_tip_height = 326;
const dodge_tip_height = 294;
const damage_tip_height = 224;
const switch_flask_tip_height = 252;
const tip_headed_top = 86;
const tip_bare_top = 39;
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

fn tipHeight(tip: sim.Game.Tutorial, g: *const sim.Game) f32 {
    return switch (tip) {
        .sword => sword_tip_height,
        .bow, .buckler => sword_tip_height + tip_paragraph,
        .dodge => dodge_tip_height,
        .damage => if (g.traveler.selected_flask == .life) damage_tip_height else switch_flask_tip_height,
    };
}

fn tipButton(panel_bounds: rl.Rectangle) rl.Rectangle {
    return .init(panel_bounds.x + panel_bounds.width - 216, panel_bounds.y + panel_bounds.height - 66, 184, 42);
}

pub fn stepSwordTip(g: *sim.Game, input: controls.MenuInput, pointer: rl.Vector2, size: rl.Vector2, dt: f32) bool {
    if (g.state != .playing) return false;
    const tip = &g.traveler.tips.sword;
    const was_active = tip.active;
    const pause = stepTip(tip, input, pointer, size, tipHeight(.sword, g), dt);
    if (was_active and !tip.active and tip.hand == null) tip.waiting_for_equip = true;
    return pause;
}

pub fn stepTutorialTip(g: *sim.Game, input: controls.MenuInput, pointer: rl.Vector2, size: rl.Vector2, dt: f32) bool {
    const tip = g.tutorial(true) orelse return false;
    const paused = switch (tip) {
        .sword => stepSwordTip(g, input, pointer, size, dt),
        inline else => |t| stepTip(&@field(g.traveler.tips, @tagName(t)), input, pointer, size, tipHeight(t, g), dt),
    };
    return paused or g.tutorialPauses();
}

fn stepTip(tip: anytype, input: controls.MenuInput, pointer: rl.Vector2, size: rl.Vector2, height: f32, dt: f32) bool {
    const was_active = tip.active;
    if (!was_active and tip.opacity == 0) return false;
    if (input.confirm or input.backRequested()) tip.active = false;
    if (tip.active and input.clicked(pointer, tipButton(tipPanel(size.x, size.y, height)))) tip.active = false;
    tip.opacity = fadeToward(tip.opacity, tip.active, dt / ui_fade);
    return was_active or tip.opacity > 0;
}

test "a sword tip only dismisses clicks inside its drawn button" {
    var g = sim.Game{ .traveler = .{ .tips = .{ .sword = .{ .active = true, .opacity = 1 } } } };
    const size = v2(800, 480);
    const button = tipButton(tipPanel(size.x, size.y, tipHeight(.sword, &g)));
    const outside = v2(button.x + 1, button.y - 1);
    const inside = v2(button.x + 1, button.y + 1);
    try std.testing.expect(stepSwordTip(&g, .{ .mouse_pressed = true }, outside, size, ui_fade));
    try std.testing.expect(g.traveler.tips.sword.active);
    try std.testing.expect(stepSwordTip(&g, .{ .mouse_pressed = true }, inside, size, ui_fade));
    try std.testing.expect(!g.traveler.tips.sword.active and g.traveler.tips.sword.opacity == 0);
}

fn tipPrompt(pad: bool, comptime before: []const u8, comptime binding: controls.Binding, comptime after: []const u8) [:0]const u8 {
    return controls.byPad(pad, struct {
        fn text(comptime gamepad: bool) [:0]const u8 {
            return before ++ binding.hint(gamepad) ++ after;
        }
    }.text);
}

fn swordTip(font: rl.Font, view: View, pad: bool, height: f32, hand: ?sim.progression.Hand, alpha: f32) void {
    if (alpha == 0) return;
    const box = tipFrame(view, height, alpha);
    art.icon(.sword, box.x + tip_icon.x, box.y + tip_icon.y, 52, alpha);
    tipHeading(font, box, if (hand == null) "Sword found" else "Sword equipped", art.faded(ivory, alpha));
    const text_color = art.faded(ivory, alpha);
    if (hand) |wielding| {
        var buffers: [3][128]u8 = undefined;
        const light = if (wielding == .right) bindings.attack else bindings.guard;
        const strong = if (wielding == .right) bindings.heavy else bindings.parry;
        tipLines(box, tip_headed_top, &.{
            std.fmt.bufPrintZ(&buffers[0], "You grasp the sword in your {s} hand.", .{@tagName(wielding)}) catch unreachable,
            "It feels light and balanced.",
            std.fmt.bufPrintZ(&buffers[1], "Swing it quickly with {s},", .{light.hint(pad)}) catch unreachable,
            std.fmt.bufPrintZ(&buffers[2], "or press {s} for a stronger attack.", .{strong.hint(pad)}) catch unreachable,
        }, text_color);
    } else {
        tipLines(box, tip_headed_top, &.{
            tipPrompt(pad, "Open the Tome with ", bindings.tome, "."),
            tipPrompt(pad, "Choose Equipment with ", bindings.part, "."),
            "Choose a slot in either hand.",
            "Select Sword and confirm to equip it.",
        }, text_color);
    }
    tipDismiss(box, pad, alpha);
}

fn tipLines(box: rl.Rectangle, top: f32, lines: []const [:0]const u8, color: rl.Color) void {
    const y = box.y + top;
    for (lines, 0..) |line, i| {
        const offset = y + tip_paragraph * @as(f32, @floatFromInt(i / 2)) + tip_leading * @as(f32, @floatFromInt(i % 2));
        label(art.data, line, box.x + tip_inset, offset, tip_body_size, 0, color);
    }
}

fn equipmentPrompt(comptime pad: bool) [:0]const u8 {
    return "Equipment screen (" ++ bindings.tome.hint(pad) ++ " then " ++ bindings.part.hint(pad) ++ ").";
}

fn pickupSteps(comptime item: sim.Item, pad: bool) [6][:0]const u8 {
    const steps: [4][:0]const u8 = switch (item) {
        .bow => .{
            "Each shot uses one arrow.",
            tipPrompt(pad, "Press ", bindings.attack, " for a quick shot."),
            bindings.heavy.hold(pad, " to charge, then release"),
            "for a stronger shot that flies farther.",
        },
        .buckler => .{
            bindings.guard.hold(pad, " to block attacks from the front."),
            "Each block costs stamina.",
            tipPrompt(pad, "Press ", bindings.parry, " just before impact to parry."),
            "A successful parry restores stamina.",
        },
        else => unreachable,
    };
    return steps ++ [2][:0]const u8{
        "Remember to ready it from the",
        controls.byPad(pad, equipmentPrompt),
    };
}

fn pickupTip(font: rl.Font, view: View, pad: bool, height: f32, comptime item: sim.Item, alpha: f32) void {
    const box = tipFrame(view, height, alpha);
    const color = art.faded(ivory, alpha);
    art.icon(itemIcon(item).?, box.x + tip_icon.x, box.y + tip_icon.y, 52, alpha);
    tipHeading(font, box, comptime item.name() ++ " found", color);
    tipLines(box, tip_headed_top, &pickupSteps(item, pad), color);
    tipDismiss(box, pad, alpha);
}

test "bow and buckler tips fit the panel with keyboard, mouse and controller prompts" {
    const glyphs = try rl.loadFontData(@embedFile("assets/SourceSans3-Regular.ttf"), 64, null, .default);
    defer rl.unloadFontData(glyphs);
    var font = std.mem.zeroes(rl.Font);
    font.baseSize = 64;
    font.glyphs = glyphs.ptr;
    font.glyphCount = @intCast(glyphs.len);
    const available = tipPanel(0, 0, 0).width - 2 * tip_inset;
    inline for (.{ false, true }) |pad| {
        const bow = pickupSteps(.bow, pad);
        const buckler = pickupSteps(.buckler, pad);
        for (bow ++ buckler) |line| {
            const span = width(font, line, tip_body_size, 0);
            try std.testing.expect(span > 0 and span <= available);
        }
        inline for (.{ bow[1], bow[2], buckler[0], buckler[2] }, .{ bindings.attack, bindings.heavy, bindings.guard, bindings.parry }) |line, binding| {
            try std.testing.expect(std.mem.indexOf(u8, line, binding.hint(pad)) != null);
        }
        const sequence = comptime bindings.tome.hint(pad) ++ " then " ++ bindings.part.hint(pad);
        try std.testing.expect(std.mem.indexOf(u8, bow[5], sequence) != null);
        try std.testing.expectEqualStrings(bow[5], buckler[5]);
    }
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
    const size = 26;
    center(art.data, bindings.confirm.with(pad, dismiss_verb), button.x + button.width / 2, button.y + (button.height - size) / 2, size, 0, art.faded(ivory, alpha));
}

fn dodgeTip(view: View, pad: bool, height: f32, alpha: f32) void {
    if (alpha == 0) return;
    const box = tipFrame(view, height, alpha);
    tipLines(box, tip_bare_top, &.{
        tipPrompt(pad, "Press ", bindings.roll, " to roll out of the way of an attack."),
        "A roll makes you briefly invulnerable.",
        bindings.run.hold(pad, " to run."),
        "Rolling and running deplete stamina.",
    }, art.faded(ivory, alpha));
    tipDismiss(box, pad, alpha);
}

fn damageTip(font: rl.Font, view: View, pad: bool, height: f32, flask: hero_action.Flask, alpha: f32) void {
    if (alpha == 0) return;
    const box = tipFrame(view, height, alpha);
    art.flaskIcon(blood_edge, box.x + tip_icon.x, box.y + tip_icon.y, 42, 1, alpha);
    const text_color = art.faded(ivory, alpha);
    tipHeading(font, box, "You've taken damage.", text_color);
    if (flask == .mana) {
        tipLines(box, tip_headed_top, &.{
            tipPrompt(pad, "Switch to your Life flask by pressing ", bindings.cycle_flask, ","),
            tipPrompt(pad, "then use it with ", bindings.drink_flask, "."),
        }, text_color);
    } else tipLines(box, tip_headed_top, &.{tipPrompt(pad, "You can use a flask by pressing ", bindings.drink_flask, ".")}, text_color);
    tipDismiss(box, pad, alpha);
}

pub const ui_fade: f32 = 0.15;

const Reveal = struct {
    game: ?*const sim.Game = null,
    time: f32 = 0,
    value: f32 = 0,

    fn settled(g: *const sim.Game, value: f32) Reveal {
        return .{ .game = g, .time = g.time, .value = value };
    }

    fn stale(r: Reveal, g: *const sim.Game) bool {
        return restarted(r.game, r.time, g);
    }

    fn update(r: *Reveal, g: *const sim.Game, on: bool) f32 {
        const target: f32 = if (on) 1 else 0;
        if (r.stale(g)) {
            r.* = settled(g, target);
            return target;
        }
        r.value = fadeToward(r.value, on, (g.time - r.time) / ui_fade);
        r.time = g.time;
        return r.value;
    }
};

const StatusMeter = struct {
    reveal: Reveal = .{},
    fraction: f32 = 0,
    text: [:0]const u8 = "",

    fn update(status: *StatusMeter, g: *const sim.Game, ailment: *const ailment_model.TimedAilment, active_label: [:0]const u8, buildup_label: [:0]const u8) f32 {
        return status.follow(g, if (ailment.active()) active_label else if (ailment.buildup.fraction > 0) buildup_label else null, ailment.fraction());
    }

    fn follow(status: *StatusMeter, g: *const sim.Game, wanted: ?[:0]const u8, fraction: f32) f32 {
        const text = if (g.state == .playing) wanted else null;
        const opacity = status.reveal.update(g, text != null);
        if (text) |value| {
            status.text = value;
            status.fraction = fraction;
        }
        return opacity;
    }

    fn draw(status: *const StatusMeter, font: rl.Font, bar: rl.Rectangle, color: rl.Color, opacity: f32) void {
        if (opacity == 0) return;
        meter(bar, status.fraction, color, 0, opacity);
        art.engraved(font, status.text, bar.x + bar.width / 2, bar.y - status_label_rise, 19, 0.5, art.faded(parchment, opacity));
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

const Status = enum { poison, bleed, blind, confusion, root, burning };

const StatusLook = struct {
    ailment: ?Indicators.Kind,
    active: [:0]const u8 = "",
    buildup: [:0]const u8 = "",
    color: rl.Color,
    column: f32 = 0,
    rise: f32,
};

const status_looks = std.EnumArray(Status, StatusLook).init(.{
    .poison = .{ .ailment = .poison, .active = "Poisoned", .buildup = "Poison buildup", .color = poison, .rise = poison_rise },
    .bleed = .{ .ailment = .bleed, .active = "Bleeding", .buildup = "Bleed buildup", .color = blood_edge, .column = 1, .rise = bleed_rise },
    .blind = .{ .ailment = .blinded, .active = "Blinded", .buildup = "Blind buildup", .color = blind_pale, .column = -1, .rise = bleed_rise },
    .confusion = .{ .ailment = .confused, .active = "Confused", .buildup = "Confusion buildup", .color = confusion_violet, .rise = upper_rise },
    .root = .{ .ailment = null, .active = "Rooted", .color = root_pale, .rise = root_rise },
    .burning = .{ .ailment = .burning, .active = "Burning", .buildup = "Burn buildup", .color = burn_orange, .column = 1, .rise = upper_rise },
});

test "each timed ailment has one HUD status" {
    var seen = std.EnumSet(Indicators.Kind).initEmpty();
    for (status_looks.values) |look| {
        const kind = look.ailment orelse continue;
        try std.testing.expect(!seen.contains(kind));
        seen.insert(kind);
    }
    inline for (std.meta.fields(ailment_model.AilmentState)) |field| {
        if (field.type == ailment_model.TimedAilment) try std.testing.expect(seen.contains(@field(Indicators.Kind, field.name)));
    }
}

const StatusSign = struct {
    label: f32 = 0,
    effect: Indicators.Timer = .{},

    const hold = 1;
    const effect_start = hold + Indicators.fade_time;

    fn from(timer: Indicators.Timer) StatusSign {
        return .{
            .label = timer.opacity() * (1 - calc.ease(timer.age, hold, effect_start)),
            .effect = .{ .left = timer.left, .age = @max(0, timer.age - effect_start) },
        };
    }

    fn stun(f: *const sim.Foe) StatusSign {
        if (f.state != .stunned) return .{};
        const duration = @import("foe.zig").stun_time * f.stun_duration_scale;
        const left = f.stunLevel() * duration;
        return from(.{ .age = duration - left, .left = left });
    }
};

const HeroSigns = struct {
    marks: Indicators,
    labels: std.EnumArray(Status, f32) = .initFill(0),

    fn of(ailments: *const ailment_model.AilmentState, root: f32) HeroSigns {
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

    fn title(comptime status: Status) [:0]const u8 {
        const name = comptime status_looks.get(status).active ++ "!";
        const upper = comptime blk: {
            var text: [name.len:0]u8 = undefined;
            for (name, 0..) |c, i| text[i] = std.ascii.toUpper(c);
            break :blk text;
        };
        return &upper;
    }
};

const CombatLabel = struct {
    text: [:0]const u8,
    color: rl.Color,

    const size = 22;
    const step = size + 5;
    const staggered = CombatLabel{ .text = "STAGGERED!", .color = stun_glow };

    fn statusY(over: rl.Vector2) f32 {
        return over.y - dizzy.rise - size / 2;
    }

    fn feedback(kind: sim.Feedback) ?CombatLabel {
        return .{
            .text = kind.banner() orelse return null,
            .color = if (kind == .parry) col(162, 214, 247, 255) else flashAmber(1),
        };
    }

    fn ailment(comptime status: Status) CombatLabel {
        const tint = status_looks.get(status).color;
        return .{ .text = HeroSigns.title(status), .color = rl.colorLerp(withAlpha(tint, 255), ivory, 0.45) };
    }

    fn draw(self: CombatLabel, font: rl.Font, x: f32, y: f32, opacity: f32) void {
        art.engraved(font, self.text, x, y, size, 2, art.faded(self.color, opacity));
    }
};

test "overhead combat labels distinguish parries, guard breaks and each status through fades" {
    const parry = CombatLabel.feedback(.parry).?;
    const broken = CombatLabel.feedback(.break_guard).?;
    try std.testing.expect(parry.color.b > parry.color.r and broken.color.r > broken.color.b);
    try std.testing.expect(CombatLabel.feedback(.block) == null);
    const statuses = comptime std.enums.values(Status);
    var colors: [3 + statuses.len]rl.Color = undefined;
    colors[0] = parry.color;
    colors[1] = broken.color;
    colors[2] = CombatLabel.staggered.color;
    inline for (statuses, 3..) |status, i| {
        const sign = CombatLabel.ailment(status);
        try std.testing.expect(std.mem.endsWith(u8, sign.text, "!"));
        colors[i] = sign.color;
    }
    for (colors, 0..) |color, i| {
        try std.testing.expectEqual(@as(u8, 255), color.a);
        const half = art.faded(color, 0.5);
        try std.testing.expect(half.a > 0 and half.a < color.a);
        try std.testing.expectEqual(color, withAlpha(half, 255));
        for (colors[0..i]) |other| try std.testing.expect(!std.meta.eql(color, other));
    }
}

test "STAGGERED! fades out before stars appear at the same height on a full stun" {
    var f = sim.Foe.spawn(.pib, sim.zero);
    f.staggerFromHit(5);
    try std.testing.expectEqual(sim.FoeState.stagger, f.state);
    try std.testing.expectEqual(StatusSign{}, StatusSign.stun(&f));
    f.daze(0.5 * f.stunThreshold());
    try std.testing.expectEqual(StatusSign{}, StatusSign.stun(&f));
    f.dazeFor(f.stunThreshold(), 1.5);
    try std.testing.expectEqualStrings("STAGGERED!", CombatLabel.staggered.text);
    const top = v2(100, 200);
    try std.testing.expectEqual(top.y - dizzy.rise, CombatLabel.statusY(top) + CombatLabel.size / 2);
    var previous = StatusSign.stun(&f);
    const Phase = enum { text_in, text_out, stars_in, stars_out };
    var seen = std.EnumSet(Phase).initEmpty();
    while (f.state == .stunned) {
        f.settleStun();
        const sign = StatusSign.stun(&f);
        const stars_alpha = sign.effect.opacity();
        try std.testing.expect(sign.label == 0 or stars_alpha == 0);
        if (sign.label > 0 and sign.label < 1) {
            try std.testing.expect(!seen.contains(.stars_in));
            seen.insert(if (sign.label < previous.label) .text_out else .text_in);
        }
        if (stars_alpha > 0 and stars_alpha < 1) {
            try std.testing.expect(seen.contains(.text_in) and seen.contains(.text_out));
            seen.insert(if (stars_alpha < previous.effect.opacity()) .stars_out else .stars_in);
        }
        previous = sign;
    }
    try std.testing.expectEqual(std.EnumSet(Phase).initFull(), seen);
    try std.testing.expectEqual(StatusSign{}, previous);
}

test "player status names fade out before their independent symbols appear" {
    var a = ailment_model.AilmentState{};
    a.poison.add(ailment_model.environmental_poison, 0.5);
    try std.testing.expectEqual(0, HeroSigns.of(&a, 0).labels.get(.poison));
    inline for (comptime std.enums.values(Status)) |status| {
        const look = comptime status_looks.get(status);
        if (look.ailment) |kind| {
            const effect = &@field(a, @tagName(kind));
            effect.start(.{ .duration = 5, .per_second = 0 });
            effect.remaining = 4.5;
            var signs = HeroSigns.of(&a, 0);
            try std.testing.expectEqual(1, signs.labels.get(status));
            try std.testing.expectEqual(0, signs.marks.opacity(kind));
            effect.remaining = 5 - StatusSign.hold - Indicators.fade_time / 2;
            signs = HeroSigns.of(&a, 0);
            try std.testing.expectApproxEqAbs(@as(f32, 0.5), signs.labels.get(status), 0.001);
            try std.testing.expectEqual(0, signs.marks.opacity(kind));
            effect.remaining = 5 - StatusSign.effect_start - Indicators.fade_time / 2;
            signs = HeroSigns.of(&a, 0);
            try std.testing.expectEqual(0, signs.labels.get(status));
            try std.testing.expectApproxEqAbs(@as(f32, 0.5), signs.marks.opacity(kind), 0.001);
            effect.remaining = 3;
            signs = HeroSigns.of(&a, 0);
            try std.testing.expectEqual(0, signs.labels.get(status));
            try std.testing.expectEqual(1, signs.marks.opacity(kind));
        }
    }
    try std.testing.expectEqualStrings("POISONED!", HeroSigns.title(.poison));
    try std.testing.expectEqual(1, HeroSigns.of(&a, hazard_model.root_time - 0.5).labels.get(.root));
}

fn statusAt(w: f32, h: f32, status: Status) rl.Rectangle {
    const look = status_looks.get(status);
    if (look.ailment == null) return .init((w - status_width) / 2, h - look.rise, status_width, status_height);
    const flask = equipmentSlot(h, .flask);
    const inset = flask.x + flask.width + status_clearance + meter_border_pad;
    const span = @min(status_width, @floor((w - 2 * inset - 2 * status_gap) / 3));
    return .init((w - span) / 2 + look.column * (span + status_gap), h - look.rise, span, status_height);
}

fn statusBounds(w: f32, h: f32, status: Status) rl.Rectangle {
    const at = statusAt(w, h, status);
    return .init(at.x - meter_border_pad, at.y - status_label_rise, at.width + 2 * meter_border_pad, status_label_rise + status_height + meter_border_pad);
}

const DeathReveal = struct {
    fade: Reveal = .{},
    dissolve: f32 = 0,

    fn update(r: *DeathReveal, g: *const sim.Game) f32 {
        if (g.state != .dead) return r.fade.update(g, false);
        const fall = g.fallProgress();
        r.dissolve = calc.ramp(fall, 0.2, 1);
        r.fade = Reveal.settled(g, calc.ease(fall, 0, 0.15));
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
        if (p.reveal.stale(g) or p.reveal.value == 0) {
            p.text = @TypeOf(p.text).fromSlice(wanted) catch unreachable;
        }
        return p.reveal.update(g, wanted.len != 0 and std.mem.eql(u8, wanted, p.text.constSlice()));
    }
};

const BossMeter = struct {
    reveal: Reveal = .{},
    chip: Chip = .{},
    health: f32 = 1,
    full: f32 = 0,
    stun: f32 = 0,
    stunned: bool = false,
    name: [:0]const u8 = "",
    slot: ?usize = null,

    fn update(m: *BossMeter, g: *const sim.Game) f32 {
        if (g.state == .playing) for (&g.foes, 0..) |*f, i| {
            if (f.hp == 0 or f.state == .idle or f.state == .returning or !f.tune().boss) continue;
            if (!f.tune().anchored and calc.distXZ(g.pos, f.pos) > @import("foe_ai.zig").leash_radius) continue;
            if (m.slot != i) m.chip = .{};
            m.slot = i;
            m.health = healthFraction(f);
            m.full = @floatFromInt(f.max_hp);
            m.stun = f.stunLevel();
            m.stunned = f.state == .stunned;
            m.name = @import("world.zig").sameTag(wardrobe.Model, f.kind).?.fullName();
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

    fn bounds(view: View) rl.Rectangle {
        const x = (view.w - boss_width) / 2;
        const beside = x >= health_bar.x + health_bar.width + meter_border_pad + 18;
        return .init(x, if (beside) boss_name_rise + hud_margin.y else mana_bar.y + mana_bar.height + meter_border_pad + 8 + boss_name_rise, boss_width, 13);
    }

    fn draw(m: *BossMeter, font: rl.Font, g: *const sim.Game, view: View) void {
        const opacity = m.update(g);
        const chip = m.chip.update(g, m.health, m.full);
        if (opacity == 0) return;
        const bar = bounds(view);
        art.engraved(font, m.name, view.w / 2, bar.y - boss_name_rise, 24, 0.5, art.faded(parchment, opacity));
        meter(bar, m.health, blood, chip, opacity);
        stunBar(.init(bar.x, bar.y + bar.height + meter_border_pad + 2, bar.width, foe_bar.height), m.stun, m.stunned, opacity);
    }
};
fn stunBar(bounds: rl.Rectangle, level: f32, stunned: bool, opacity: f32) void {
    const b = foe_bar.border;
    rect(bounds.x, bounds.y, bounds.width, bounds.height, art.faded(ink, opacity));
    rect(bounds.x + b, bounds.y + b, (bounds.width - 2 * b) * level, bounds.height - 2 * b, (if (stunned) stun_glow else stun_amber).fade(opacity));
}

test "Toad meter fades with pursuit and distance without moving the lock" {
    var g = sim.Game{ .state = .playing };
    const f = &g.foes[0];
    f.* = .spawn(.great_twinned_toad, g.pos);
    g.target = 0;
    var bar = BossMeter{};
    try std.testing.expectEqual(@as(f32, 0), bar.update(&g));
    f.state = .chase;
    g.time += ui_fade / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), bar.update(&g), 0.001);
    g.time += ui_fade;
    try std.testing.expectEqual(@as(f32, 1), bar.update(&g));
    try std.testing.expectEqualStrings("Amphis, Great Twinned Toad", bar.name);
    f.pos.z += 25;
    g.time += ui_fade / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), bar.update(&g), 0.001);
    f.pos = g.pos;
    f.headHome();
    g.time += ui_fade;
    try std.testing.expectEqual(@as(f32, 0), bar.update(&g));
    try std.testing.expect(g.target == 0);
}

test "an earlier idle or slain boss does not hide the engaged boss meter" {
    var g = sim.Game{ .state = .playing };
    g.foes[0] = .spawn(.mother_lantern, sim.zero);
    g.foes[1] = .spawn(.mother_lantern, sim.zero);
    g.foes[1].state = .chase;
    g.foes[1].hp -= 1;
    var boss = BossMeter{};
    try std.testing.expectEqual(@as(f32, 1), boss.update(&g));
    try std.testing.expectEqualStrings("Ljósa, Mother Lantern", boss.name);
    try std.testing.expect(boss.health > 0 and boss.health < 1);
    g.foes[1].hp = 0;
    g.foes[1].slain = 0;
    g.time += ui_fade / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), boss.update(&g), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), boss.health);

    g.foes[0].state = .chase;
    g.time += ui_fade;
    _ = boss.update(&g);
    try std.testing.expectEqual(@as(f32, 1), boss.chip.update(&g, boss.health, boss.full));
    g.foes[0].hp = 0;
    g.foes[0].slain = 0;
    g.foes[1] = .spawn(.mother_lantern, sim.zero);
    g.foes[1].state = .chase;
    g.foes[1].hp /= 2;
    g.time += ui_fade;
    try std.testing.expectEqual(@as(f32, 1), boss.update(&g));
    try std.testing.expectEqual(boss.health, boss.chip.update(&g, boss.health, boss.full));
    try std.testing.expect(boss.health > 0 and boss.health < 1);
}

const boss_width: f32 = 400;
const boss_name_rise: f32 = 30;

const FoeMeter = struct {
    chip: Chip = .{},
    bar: Reveal = .{},
    lock: Reveal = .{},

    fn occupied(m: *FoeMeter, f: *const sim.Foe, previous: Reveal) bool {
        if (f.hp == 0 and f.slain == null) {
            if (m.chip.game != null) m.* = .{};
            return false;
        }
        if (m.chip.game == null or (m.chip.last == 0 and f.hp > 0)) m.* = .{ .bar = previous, .lock = previous };
        return true;
    }
};

test "a foe meter fades with the corpse and resets before its slot is reused" {
    var g = sim.Game{};
    var foe_meter = FoeMeter{};
    const f = &g.foes[0];
    try std.testing.expect(!foe_meter.occupied(f, .{}));
    f.* = sim.Foe.spawn(.pib, sim.zero);
    try std.testing.expect(foe_meter.occupied(f, .{}));
    _ = foe_meter.chip.update(&g, 1, @floatFromInt(f.max_hp));
    _ = foe_meter.bar.update(&g, true);
    _ = foe_meter.lock.update(&g, true);
    f.hp = 0;
    f.slain = 0;
    const previous = Reveal{ .game = &g, .time = g.time };
    try std.testing.expect(foe_meter.occupied(f, previous));
    try std.testing.expectEqual(@as(f32, 1), foe_meter.bar.value);
    _ = foe_meter.chip.update(&g, 0, @floatFromInt(f.max_hp));
    var recycled = foe_meter;
    f.slain = null;
    try std.testing.expect(!foe_meter.occupied(f, previous));
    try std.testing.expectEqual(FoeMeter{}, foe_meter);
    f.* = sim.Foe.spawn(.golem, sim.zero);
    g.time += ui_fade / 2;
    for ([_]*FoeMeter{ &foe_meter, &recycled }) |m| {
        try std.testing.expect(m.occupied(f, previous));
        try std.testing.expectEqual(@as(f32, 0.5), m.lock.update(&g, true));
    }
}

const Transitions = struct {
    health_chip: Chip = .{},
    stamina_chip: Chip = .{ .regenerates = true },
    mana_chip: Chip = .{ .regenerates = true },
    foes: [sim.foe_slots]FoeMeter = @splat(.{}),
    empty_foe: Reveal = .{},
    boss: BossMeter = .{},
    statuses: std.EnumArray(Status, StatusMeter) = .initFill(.{}),
    interaction_prompt: Prompt = .{},
    playtest_hint_reveal: Reveal = .{},
    banner_reveal: Reveal = .{},
    banner_label: CombatLabel = .{ .text = "", .color = ivory },
    death_reveal: DeathReveal = .{},
    mana_selection_reveal: Reveal = .{},
    life_flask_reveal: Reveal = .{},
    mana_flask_reveal: Reveal = .{},
    spell_reveal: Reveal = .{},
    spell_ready_reveal: Reveal = .{},
    shown_spell: ?sim.progression.Spell = null,
};

var transitions = Transitions{};

pub fn resetTransitions() void {
    transitions = .{};
}

test "independent captures at the same time start with the selected flask visible" {
    defer resetTransitions();
    var g = sim.Game{};
    resetTransitions();
    try std.testing.expectEqual(@as(f32, 0), transitions.mana_selection_reveal.update(&g, g.traveler.selected_flask == .mana));
    g.traveler.selected_flask = .mana;
    resetTransitions();
    try std.testing.expectEqual(@as(f32, 1), transitions.mana_selection_reveal.update(&g, g.traveler.selected_flask == .mana));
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
    const caption = std.fmt.bufPrintZ(&buf, "{d} caught", .{frame_watch.captures()}) catch unreachable;
    right(art.data, caption, end, top + tall + 4, 14, 0, parchment);
}

pub fn draw(font: rl.Font, g: *const sim.Game, phase: f32, pad: bool, camera: rl.Camera3D, settings: *const Settings, actors: *const @import("art.zig").Actors, context: enum { play, playtest }, performance: bool, area: *@import("arena.zig").Arena, title_layer: *retro.Screen) !void {
    const pixels = @import("render_target.zig").windowPixels();
    const view = View.unscaled(pixels);
    _ = view.enter();
    defer rl.endMode2D();
    const w = view.w;
    const h = view.h;
    if (g.feel.dazzle > 0) rect(0, 0, w, h, wardrobe.hexColor(mother_lantern.flash_tint, calc.toByte(0.92 * calc.ease(g.feel.dazzle, 0, 1))));
    dayDial(phase);
    const max_hp: f32 = @floatFromInt(g.traveler.stats.maxHp());
    const hp = @as(f32, @floatFromInt(g.traveler.hp)) / max_hp;
    meter(health_bar, hp, if (g.poisoned()) poison else blood, transitions.health_chip.update(g, hp, max_hp), 1);
    const sb = stamina_bar;
    const max_stamina = g.traveler.stats.maxStamina();
    const stamina = g.traveler.stamina / max_stamina;
    meter(sb, stamina, endurance, transitions.stamina_chip.update(g, stamina, max_stamina), 1);
    const max_mana = g.traveler.stats.maxMana();
    const mana = g.traveler.mana / max_mana;
    meter(mana_bar, mana, mana_tint, transitions.mana_chip.update(g, mana, max_mana), 1);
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
        right(art.data, perf, w - hud_margin.x, 18, 16, 0, parchment);
        if (frame_watch.on) frameGraph(w - hud_margin.x, 40);
    }
    const dying = transitions.death_reveal.update(g);
    equipment(g, h);
    const fragments = std.fmt.bufPrintZ(&buf, "{d}", .{g.traveler.fragments}) catch unreachable;
    const purse = purseRect(w, h, width(art.data, fragments, fragments_size, 0));
    panel(purse, button_fill);
    smallBorder(purse, .white);
    art.icon(.fragment, purse.x + 24, purse.y + purse.height / 2, 40, 1);
    art.engravedAt(art.data, fragments, purse.x + purse.width - 14, .right, purse.y + (purse.height - fragments_size) / 2, fragments_size, 0, ivory);
    transitions.boss.draw(font, g, view);
    inline for (comptime std.enums.values(Status)) |status| {
        const look = comptime status_looks.get(status);
        const meter_state = transitions.statuses.getPtr(status);
        const alpha = if (look.ailment) |kind|
            meter_state.update(g, &@field(g.traveler.ailments, @tagName(kind)), look.active, look.buildup)
        else
            meter_state.follow(g, if (g.hazards.rooted()) look.active else null, g.hazards.root / hazard_model.root_time);
        meter_state.draw(font, statusAt(w, h, status), look.color, alpha);
    }
    const hint_alpha = transitions.playtest_hint_reveal.update(g, context == .playtest and g.script.wake == null) * (1 - dying);
    const action: ?[]const u8 = if (g.state != .playing) null else if (g.reachable(area)) |reach| switch (reach) {
        .item, .chest_item => "Take loot",
        .chest, .mimic => "Open chest",
        .crystal => "Rest",
        .crystalline_bud => "Recover Fragments",
        .bridge => "Fell trunk",
        .gate => "Open gate",
        .fog_door => "Enter fog",
        .inspect_gate => "Inspect gate",
        .cave => "Traverse",
        .inspect_vines => "Inspect vines",
        .ladder => "Mount ladder",
        .drop_ladder => "Drop ladder",
    } else if (g.resting == null and g.script.prompt_ready and !g.script.active and g.script.fade == 0) "Interact" else null;
    const prompt_text = if (g.climb != null)
        controls.deviceHint(pad, prompts.Icon.ls.text() ++ " Up / Down", controls.arrow_glyphs.vertical, "Climb")
    else if (action) |a|
        controls.printHint(&buf, bindings.interact.hint(pad), a)
    else
        "";
    const available = lootHintOpacity(g) * (1 - dying);
    const prompt = transitions.interaction_prompt.update(g, prompt_text);
    var commands = CommandRow{ .pad = pad, .size = play_hint_size, .backing = true };
    if (prompt > 0) commands.reveal(copyText(&buf, transitions.interaction_prompt.text.constSlice()), prompt * available);
    drawLootNotices(font, g, pad, view, purse, 1 - dying);
    if (g.state == .dead) commands.reveal(bindings.restart.with(pad, "Rise"), dying);
    if (hint_alpha > 0) {
        commands.reveal(bindings.pause.with(pad, "Return to editor"), hint_alpha * lootHintOpacity(g));
        commands.reveal(bindings.tome.prompt(pad), hint_alpha * lootHintOpacity(g));
    }
    if (!pad and performance and frame_watch.on) commands.reveal(comptime controls.actionHint(controls.keyGlyph(frame_watch.mark_key), "Mark frame"), available);
    commands.draw(commandBounds(view, purse), ivory);
    var projector: ?retro.Projector = null;
    for (&g.foes, &actors.visibility, &transitions.foes, 0..) |*f, shown, *foe_meter, i| {
        if (!foe_meter.occupied(f, transitions.empty_foe)) continue;
        const health = healthFraction(f);
        const lost = foe_meter.chip.update(g, health, @floatFromInt(f.max_hp));
        const locked = g.state == .playing and g.target == i;
        const wanted = g.state == .playing and !f.tune().boss and (locked or f.hp != f.max_hp or f.stun != 0 or f.state.disrupted());
        const bar = foe_meter.bar.update(g, wanted);
        const lock = foe_meter.lock.update(g, locked);
        const marked = shown * f.marksShown();
        const visibility = marked * bar;
        const has_marks = dying < 1 and f.indicators.active();
        const broken = f.kind == .skeleton_warrior and f.shield_hp == 0 and f.shield_impact > 0;
        const stunned = f.state == .stunned;
        if (marked == 0 or (bar == 0 and lock == 0 and !has_marks and !broken and !stunned)) continue;
        const marks = f.marks();
        if (projector == null) projector = retro.Projector.init(camera, pixels, settings);
        const top = view.toView(projector.?.project(sim.v(f.pos.x, f.pos.y + marks.bar, f.pos.z)));
        const sign_alpha = marked * (1 - dying);
        if (has_marks) drawIndicators(font, &f.indicators, top, g.time, sign_alpha, i + 1);
        if (stunned and sign_alpha > 0) {
            const stun = StatusSign.stun(f);
            const alpha = sign_alpha * stun.effect.opacity();
            if (stun.label > 0) CombatLabel.staggered.draw(font, top.x, CombatLabel.statusY(top), sign_alpha * stun.label);
            if (alpha > 0) stars(top, g.time, alpha);
        }
        if (broken) {
            const age = warrior.break_time - f.shield_impact;
            const alpha = sign_alpha * calc.window(age, 0, 0.06, 0.34, 0.5);
            const y = if (has_marks or stunned) top.y - 70 else CombatLabel.statusY(top);
            CombatLabel.feedback(.break_guard).?.draw(font, top.x, y, alpha);
        }
        const x = top.x - foe_bar.width / 2;
        const y = top.y;
        if (lock > 0) {
            const ring = marked * lock;
            const center_pt = view.toView(projector.?.project(f.aimPoint(g.target_tail)));
            rl.drawCircleGradient(@intFromFloat(@round(center_pt.x)), @intFromFloat(@round(center_pt.y)), 9, rl.Color.white.fade(0.48 * ring), rl.Color.white.fade(0));
            if (f.lantern_motion != null) rl.drawCircleV(center_pt, 5, art.faded(ink, 0.85 * ring));
            rl.drawCircleV(center_pt, 3.1, rl.Color.white.fade(ring));
        }
        if (bar == 0) continue;
        const b = foe_bar.border;
        rect(x, y, foe_bar.width, foe_bar.height, art.faded(ink, visibility));
        const inner = foe_bar.width - 2 * b;
        const filled = inner * health;
        rect(x + b + filled, y + b, inner * lost - filled, foe_bar.height - 2 * b, art.faded(chip_tint, visibility));
        rect(x + b, y + b, filled, foe_bar.height - 2 * b, blood.fade(visibility));
        rect(x + b, y + b, filled, 1, blood_edge.fade(visibility));
        stunBar(.init(x, y + foe_bar.height + foe_bar.gap, foe_bar.width, foe_bar.stun_height), f.stunLevel(), stunned, visibility);
    }
    transitions.empty_foe = Reveal.settled(g, 0);
    const banner_now = if (g.state == .playing and g.feel.feedback_time > 0) CombatLabel.feedback(g.feel.feedback) else null;
    if (banner_now) |shown| transitions.banner_label = shown;
    const banner = transitions.banner_reveal.update(g, banner_now != null);
    const signs = HeroSigns.of(&g.traveler.ailments, g.hazards.root);
    if (banner > 0 or (dying < 1 and (signs.marks.active() or g.hazards.rooted()))) {
        if (projector == null) projector = retro.Projector.init(camera, pixels, settings);
        const p = view.toView(projector.?.project(actors.rig.crown()));
        var y = CombatLabel.statusY(p);
        if (dying < 1 and signs.marks.active()) {
            drawIndicators(font, &signs.marks, p, g.time, 1 - dying, 0);
            for (std.enums.values(Indicators.Kind)) |kind| {
                if (signs.marks.opacity(kind) > 0) {
                    y = p.y - 70;
                    break;
                }
            }
        }
        inline for (comptime std.enums.values(Status)) |status| {
            const alpha = signs.labels.get(status) * (1 - dying);
            if (alpha > 0) {
                CombatLabel.ailment(status).draw(font, p.x, y, alpha);
                y -= CombatLabel.step;
            }
        }
        if (banner > 0) transitions.banner_label.draw(font, p.x, y, banner);
    }
    if (dying > 0) {
        rect(0, h / 2 - 58, w, 116, art.faded(col(16, 17, 19, 224), dying));
        rl.endMode2D();
        defer _ = view.enter();
        try drawDeathTitle(font, w, h, title_layer, dying, transitions.death_reveal.dissolve);
    }
    drawRestCurtain(g, view);
    if (!g.script.active and g.script.fade == 0) if (g.tutorial(false)) |tip| {
        const tips = &g.traveler.tips;
        const height = tipHeight(tip, g);
        switch (tip) {
            .sword => swordTip(font, view, pad, height, tips.sword.hand, tips.sword.opacity),
            inline .bow, .buckler => |t| pickupTip(font, view, pad, height, @field(sim.Item, @tagName(t)), @field(tips, @tagName(t)).opacity),
            .dodge => dodgeTip(view, pad, height, tips.dodge.opacity),
            .damage => damageTip(font, view, pad, height, g.traveler.selected_flask, tips.damage.opacity),
        }
    };
}

pub fn drawRestCurtain(g: *const sim.Game, view: View) void {
    curtain(view, g.restCurtain());
}

pub fn curtain(view: View, opacity: f32) void {
    const shade = calc.toByte(opacity);
    if (shade > 0) rect(0, 0, view.w, view.h, col(0, 0, 0, shade));
}

pub fn windowCurtain(opacity: f32) void {
    curtain(.unscaled(@import("render_target.zig").windowPixels()), opacity);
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

const HintRow = struct { field: ?hero_action.Input.Field = null, name: [:0]const u8, hint: *const fn (bool) [:0]const u8 };

fn hintRow(comptime field: hero_action.Input.Field) HintRow {
    const b = @field(bindings, @tagName(field));
    return .{ .field = field, .name = b.name, .hint = struct {
        fn hint(pad: bool) [:0]const u8 {
            return b.hint(pad);
        }
    }.hint };
}

const lock_rows = [_]HintRow{
    hintRow(.toggle_lock),
    .{ .name = bindings.target.name, .hint = bindings.target.hint },
    hintRow(.switch_part),
};

const listed = blk: {
    var list: []const controls.Binding = &.{};
    for (controls.action_bindings) |a| {
        const in_lock = for (lock_rows) |r| {
            if (r.field == a.field) break true;
        } else false;
        if (!in_lock) list = list ++ .{a.binding};
    }
    const all = list ++ .{ bindings.advance, bindings.tome, bindings.pause };
    break :blk all[0..all.len].*;
};
const title_height: f32 = 60;
fn aimHint(pad: bool) [:0]const u8 {
    return if (pad) prompts.Icon.rs.text() else comptime prompts.Icon.pointer.text() ++ " Point during mouse actions";
}
const unlisted = [_]HintRow{
    .{ .name = "Move", .hint = bindings.move.hint },
    .{ .name = "Aim", .hint = aimHint },
};
const list_gap: f32 = 8;
const lock_step: f32 = 28;
const hour_step: f32 = 43;
const footer_height: f32 = 41;
const controls_size = v2(526, title_height + rule_gap + (unlisted.len + listed.len) * row_step + list_gap + rule_gap + (lock_rows.len - 1) * lock_step + hour_step + footer_height);
const panel_right = controls_size.x - panel_inset;

fn controlsBounds(w: f32, h: f32) rl.Rectangle {
    return .init((w - controls_size.x) / 2, (h - controls_size.y) / 2, controls_size.x, controls_size.y);
}
pub fn backButton(w: f32, h: f32) rl.Rectangle {
    const size = v2(170, 34);
    const bounds = controlsBounds(w, h);
    return .{ .x = bounds.x + bounds.width - panel_inset - 1 - size.x, .y = bounds.y + bounds.height - 16 - size.y, .width = size.x, .height = size.y };
}
pub fn controlsPanel(font: rl.Font, w: f32, h: f32, pad: bool, phase: f32) void {
    rect(0, 0, w, h, scrim);
    const background = controlsBounds(w, h);
    const x = background.x;
    const y = background.y;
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
    for (lock_rows, 0..) |r, i| {
        bindingRow(font, x, y + row, r.name, r.hint(pad));
        row += if (i + 1 == lock_rows.len) hour_step else lock_step;
    }
    const hour: u32 = @intFromFloat(vision.hourOf(phase));
    var buf: [24]u8 = undefined;
    label(font, std.fmt.bufPrintZ(&buf, "Hour   {d:0>2}", .{hour}) catch unreachable, x + panel_inset, y + row, 17, 0, gild);
    const back = backButton(w, h);
    rl.drawRectangleRec(back, button_fill);
    CommandRow.single(back, bindings.back.prompt(pad), dim);
}

fn bindingRow(font: rl.Font, x: f32, y: f32, name: [:0]const u8, hint: [:0]const u8) void {
    label(font, name, x + panel_inset, y, 20, 0, ivory);
    right(font, hint, x + panel_right, y, 19, 0, gild);
}
