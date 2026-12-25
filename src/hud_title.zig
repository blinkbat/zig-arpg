const hud = @import("hud.zig");
const text_format = @import("text_format.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const retro = @import("retro.zig");
const art = @import("hud_art.zig");
const calc = @import("calc.zig");
const v2 = rl.Vector2.init;
const col = rl.Color.init;
const copyText = text_format.copy;
const alignX = art.alignX;

pub fn drawScriptOverlay(font: rl.Font, g: *const sim.Game, layer: *retro.Screen) !void {
    if (g.script.wake) |wake| {
        hud.windowCurtain(wake.darkness());
    }
    if (g.script.title) |title| try drawAreaTitle(font, title, layer, 0);
}

pub fn drawAreaTitle(font: rl.Font, title: @import("script.zig").Title, layer: *retro.Screen, left: f32) !void {
    const opacity = title.opacity();
    if (opacity == 0) return;
    var buffer: [@import("map_script.zig").Label.max + 1]u8 = undefined;
    const text = copyText(&buffer, title.text.items());
    const view = hud.View.screen();
    const size: f32 = 58;
    const spacing: f32 = 2.6;
    const padding = title_padding;
    const text_width = hud.width(font, text, size, spacing);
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
    art.engraved(font, text, canvas_w / 2, padding, size * scale, spacing * scale, hud.ivory);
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
    _ = (hud.View{ .w = w, .h = h, .scale = height / h }).enter();
}

pub fn drawDeathTitle(font: rl.Font, w: f32, h: f32, layer: *retro.Screen, opacity: f32, dissolve: f32) !void {
    const text = "YOU DIED";
    const size: f32 = 64;
    const spacing: f32 = 5;
    const padding = title_padding;
    const text_width = hud.width(font, text, size, spacing);
    const scale = titleFit(w, text_width);
    const canvas_w = text_width * scale + 2 * padding;
    const canvas_h = size * scale + 2 * padding;
    const dest = rl.Rectangle.init((w - canvas_w) / 2, (h - canvas_h) / 2, canvas_w, canvas_h);
    try beginTitleGraphic(layer, dest, canvas_w, canvas_h);
    art.engraved(font, text, canvas_w / 2, padding, size * scale, spacing * scale, col(205, 83, 65, 255));
    endTitleGraphic(layer, dest, dissolve, opacity);
}

pub fn ruleReveal(progress: f32, inward: f32) f32 {
    const start = inward * 0.68;
    return calc.ease(inward, 0, 0.58) * calc.ease(progress, start, start + 0.32);
}

fn titleRule(x: f32, y: f32, half_width: f32, progress: f32) void {
    const segments = 16;
    const step = half_width / segments;
    const color = art.faded(hud.ivory, 0.84);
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
