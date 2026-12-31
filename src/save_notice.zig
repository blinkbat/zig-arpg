const hud = @import("hud.zig");
const hud_loot = @import("hud_loot.zig");
const text_format = @import("text_format.zig");
const std = @import("std");
const rl = @import("raylib");
const sim = @import("game.zig");
const art = @import("hud_art.zig");
const calc = @import("calc.zig");
const loot_model = @import("loot.zig");
const v2 = rl.Vector2.init;
const col = rl.Color.init;

pub const SaveNotice = struct {
    pub const duration: f32 = 2.6;
    age: f32 = duration,
    spin: f32 = 0,
    failed_slot: ?usize = null,

    pub fn saved(n: *SaveNotice) void {
        if (n.failed_slot != null or n.age >= duration) {
            n.* = .{ .age = 0 };
        } else {
            n.age = @min(n.age, hud.ui_fade, duration - n.age);
        }
    }

    pub fn advance(n: *SaveNotice, dt: f32) void {
        if (n.age >= duration) return;
        n.age += dt;
        n.spin += dt;
    }

    pub fn opacity(n: SaveNotice) f32 {
        return calc.window(n.age, 0, hud.ui_fade, duration - hud.ui_fade, duration);
    }

    pub fn rim(t: f32) [3]rl.Vector2 {
        const quarter: f32 = std.math.pi / 2.0;
        const angle = @mod(t * quarter / 0.9, quarter) - quarter / 2;
        const side = 14 * @cos(angle);
        const front = 14 * @sin(angle);
        return .{ v2(-side, 0), v2(front, (side - @abs(front)) * 0.36), v2(side, 0) };
    }

    const half_height = 26.0;

    fn wire(n: SaveNotice, at: rl.Vector2, scale: f32, stroke: f32, tint: rl.Color) void {
        const top = at.add(v2(0, -half_height * scale));
        const bottom = at.add(v2(0, half_height * scale));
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
    pub const size: f32 = 13;
    const spacing = 0.5;
    const Layout = struct { crystal: rl.Vector2, text: rl.Vector2, compact: bool };

    pub fn layout(view: hud.View, panel_rect: ?rl.Rectangle, toasts: usize, full_width: f32, word_width: f32) Layout {
        const x = view.w - hud.hud_margin.x - full_width;
        var base = view.h - hud.hud_margin.y;
        if (panel_rect) |box| {
            const bottom = box.y + box.height;
            if (box.x + box.width + hud_loot.loot_toast_gap > x and bottom > base - 48) {
                const y = (bottom + view.h) / 2;
                return .{ .crystal = v2(x - 12, y), .text = v2(x, y - size * 0.5), .compact = true };
            }
        } else {
            const purse = hud_loot.purseRect(view.w, view.h, 0);
            base = if (toasts == 0) purse.y - hud_loot.loot_toast_gap else hud_loot.lootLayout(view, purse, 0, toasts).toast_top - hud_loot.loot_toast_gap;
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
            const message_text = text_format.Format("Could not save to slot {d}", .{usize});
            var buffer: message_text.Buffer = undefined;
            const message = message_text.print(&buffer, .{slot});
            return hud.drawNotice(font, message, 0.73, 24, 0, hud.ivory.fade(alpha));
        }
        const playing = ui.screen == .playing;
        const pixels = @import("render_target.zig").windowPixels();
        const view = (if (playing) hud.View.unscaled(pixels) else hud.View.fromPixels(pixels)).enter();
        defer rl.endMode2D();
        const box = if (playing) null else ui.character.panelBounds(view);
        const pos = layout(view, box, loot_model.LootNotices.shown(&g.traveler.loot_notices.toasts).len, hud.width(art.data, caption, size, spacing), hud.width(art.data, word, size, spacing));
        const tint = col(163, 225, 255, 255).fade(alpha);
        const at = pos.crystal;
        const shown_height: f32 = if (pos.compact) 18 else 26;
        const scale = shown_height / (2 * half_height);
        n.wire(at, scale, 4 * @sqrt(scale), col(11, 35, 59, 255).fade(alpha));
        n.wire(at, scale, 2 * @sqrt(scale), tint);
        if (!pos.compact) {
            for ([_]f32{ -3, -1, 1, 3 }) |i| {
                rl.drawLineEx(at.add(v2(i * 3, 36).scale(scale)), at.add(v2(i * 4, 32).scale(scale)), 1, tint);
            }
        }
        hud.label(art.data, caption, pos.text.x, pos.text.y, size, spacing, tint);
    }
};
