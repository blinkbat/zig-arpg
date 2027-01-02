const std = @import("std");
const rl = @import("raylib");
const hud = @import("hud.zig");
const art = @import("hud_art.zig");
const controls = @import("controls.zig");
const dialogue = @import("dialog_view.zig");
const Shop = @import("map_script.zig").Shop;
const Runtime = @import("script.zig").Runtime;
const R = rl.Rectangle.init;

const panel_width = 620;
const panel_height = 400;
const inset = 32;

pub fn title(shop: Shop) [:0]const u8 {
    return switch (shop) {
        .luido => "Luido’s Emporium",
    };
}

pub fn update(rt: *Runtime, input: controls.MenuInput) void {
    if (!input.backRequested()) return;
    rt.active = false;
    @import("sound_bank.zig").emit(.close_shop);
}

pub fn draw(shop: Shop, font: rl.Font, pad: bool, alpha: f32) void {
    const view = hud.View.begin();
    defer rl.endMode2D();
    const width = dialogue.plateWidth(view, panel_width);
    const plate = R((view.w - width) / 2, (view.h - panel_height) / 2 + dialogue.rise(alpha), width, panel_height);
    dialogue.drawScrim(view, alpha);
    hud.borderedPanel(plate, art.faded(dialogue.backing, alpha));
    const name = title(shop);
    const copy = R(plate.x + inset, plate.y + 26, plate.width - 2 * inset, plate.height - 52);
    hud.label(font, name, copy.x, copy.y, hud.fitSize(font, name, 30, copy.width), 0, dialogue.gold.fade(alpha));
    hud.label(art.data, "Nothing for sale yet", copy.x, copy.y + 58, 22, 0, hud.ivory.fade(alpha));
    hud.CommandRow.single(R(copy.x, plate.y + plate.height - 44, copy.width, 30), controls.bindings.back.with(pad, "Leave"), dialogue.gold.fade(alpha));
}

test "leaving a shop closes the overlay and lets the script continue" {
    var rt = Runtime{};
    rt.openShop(.luido);
    update(&rt, .{});
    try std.testing.expect(rt.engaged());
    _ = @import("sound_bank.zig").takeLatest();
    update(&rt, .{ .back = true });
    try std.testing.expect(!rt.engaged());
    try std.testing.expectEqual(.close_shop, @import("sound_bank.zig").takeLatest().?);
}
