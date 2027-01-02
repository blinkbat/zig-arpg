const hud = @import("hud.zig");
const hud_equipment = @import("hud_equipment.zig");
const hud_status = @import("hud_status.zig");
const hud_meters = @import("hud_meters.zig");
const text_format = @import("text_format.zig");
const std = @import("std");
const rl = @import("raylib");
const sim = @import("game.zig");
const loot_model = @import("loot.zig");
const controls = @import("controls.zig");
const bindings = controls.bindings;
const art = @import("hud_art.zig");
const calc = @import("calc.zig");
const CommandRow = @import("command_row.zig");

const arrow_labels = [_][]const u8{ "arrow", "arrows" };
const gain_text = text_format.Format("+{d} {s}", .{ u16, arrow_labels[1].len });
const flask_text = text_format.Format("Flask capacity +{d}", .{u16});
const item_text = text_format.Format("Item x{d}", .{u16});
const equipment_text = text_format.Format("Equipment x{d}", .{u16});
pub const ItemGain = text_format.Shared(.{ gain_text, item_text, equipment_text, flask_text });

pub fn itemGain(entry: loot_model.LootNotices.Entry, buf: *ItemGain) [:0]const u8 {
    return switch (switch (entry.what) {
        .item => |item| item,
        .note => return "Note",
        .foe => |foe| return foe.gain.label(),
    }) {
        .empty_flask => flask_text.print(buf, .{entry.count}),
        .arrows, .ice_arrows => gain_text.print(buf, .{ entry.count, arrow_labels[@intFromBool(entry.count != 1)] }),
        inline else => |item| blk: {
            if (comptime item.consumable() != null or item.gear().? == .scroll) break :blk if (entry.count == 1) "Item" else item_text.print(buf, .{entry.count});
            break :blk if (entry.count == 1) "Equipment" else equipment_text.print(buf, .{entry.count});
        },
    };
}

fn markOf(what: loot_model.LootNotices.What) ?art.Icon {
    return switch (what) {
        .item => |item| hud_equipment.itemIcon(item),
        .note => .note,
        .foe => .bestiary,
    };
}

pub const fragment_label_max = fragmentLabel(0).len;

pub fn fragmentLabel(count: u32) [:0]const u8 {
    return if (count == 1) "Fragment" else "Fragments";
}

const BannerTitle = struct {
    text: [:0]const u8,
    size: f32,

    fn fit(font: rl.Font, buf: *hud.FittedName, name: [:0]const u8, max_width: f32, scale: f32) BannerTitle {
        const full = loot_banner_title * scale;
        const room = max_width - hud.width(font, name, full, loot_banner_tracking * scale) + hud.width(font, name, full, 0);
        const size = @max(loot_banner_smallest * scale, hud.fitSize(font, name, full, room));
        return .{ .text = hud.fitName(font, buf, name, room, size), .size = size };
    }
};

fn acquiredBanner(font: rl.Font, entry: loot_model.LootNotices.Entry, r: rl.Rectangle, k: f32) void {
    const scale = r.height / loot_banner_height;
    hud.borderedPanel(r, art.faded(hud.panel_fill, k));
    var text_x = r.x + r.width / 2;
    if (markOf(entry.what)) |mark| {
        const icon_x = r.x + 44 * scale;
        art.icon(mark, icon_x, r.y + r.height / 2, 62 * scale, k);
        art.frame(icon_x, r.y + r.height / 2, scale, k);
        text_x += 34 * scale;
    }
    var name_buf: hud.FittedName = undefined;
    const title = BannerTitle.fit(font, &name_buf, entry.what.name(), 2 * (r.x + r.width - 22 * scale - text_x), scale);
    art.engraved(font, title.text, text_x, r.y + 11 * scale + (loot_banner_title * scale - title.size) / 2, title.size, loot_banner_tracking * scale, art.faded(hud.ivory, k));
    var buffer: ItemGain = undefined;
    art.engraved(art.data, itemGain(entry, &buffer), text_x, r.y + 44 * scale, 18 * scale, 0, art.faded(hud.parchment, k));
}

const loot_banner_width = 360;
const loot_banner_height = 74;
const loot_banner_gap = 8;
pub const loot_banner_title = 28;
const loot_banner_smallest = 18;
const loot_banner_tracking = 0.6;
pub const loot_toast_width = 254;
pub const loot_toast_height = 46;
pub const loot_toast_gap = 6;
const toast_margin = 13;
const toast_marked_margin = 47;
const toast_count_size = 17;
const toast_count_gap = 6;

const purse_height: f32 = 46;
const loot_hint_size: f32 = 24;
const loot_hint_width: f32 = 136;
const loot_hint_height = loot_hint_size + 8;
pub const loot_hint_rise = loot_hint_height + loot_toast_gap;

pub fn purseRect(w: f32, h: f32, fragments_width: f32) rl.Rectangle {
    const purse_width = @max(94, fragments_width + 60);
    return .init(w - hud.hud_margin.x - purse_width, h - hud.hud_margin.y - purse_height, purse_width, purse_height);
}

pub fn lootStackExtent(count: usize, size: f32, gap: f32) f32 {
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

    pub fn bannerBounds(layout: LootLayout, index: usize) rl.Rectangle {
        const banner_width = loot_banner_width * layout.banner_scale;
        const height = loot_banner_height * layout.banner_scale;
        const gap = loot_banner_gap * layout.banner_scale;
        const left = layout.banner_x - lootStackExtent(layout.banner_columns, banner_width, gap) / 2;
        const column: f32 = @floatFromInt(index % layout.banner_columns);
        const row: f32 = @floatFromInt(index / layout.banner_columns);
        return .init(left + column * (banner_width + gap), layout.banner_bottom - height - row * (height + gap), banner_width, height);
    }

    pub fn toastWidth(layout: LootLayout) f32 {
        return loot_toast_width * layout.toast_scale;
    }
};

pub fn lootLayout(view: hud.View, purse: rl.Rectangle, popups: usize, toasts: usize) LootLayout {
    const top = hud_meters.mana_bar.y + hud_meters.mana_bar.height + 8;
    const edge = purse.x + purse.width;
    var clear_below = purse.y;
    for (std.enums.values(hud_status.Status)) |status| {
        const bounds = hud_status.statusBounds(view.w, view.h, status);
        if (edge - loot_toast_width < bounds.x + bounds.width) clear_below = @min(clear_below, bounds.y);
    }
    const toast_bottom = clear_below - loot_toast_gap;
    const toast_height = lootStackExtent(toasts, loot_toast_height, loot_toast_gap);
    const toast_scale = @min(1, (toast_bottom - top) / @max(1, toast_height));
    const toast_top = toast_bottom - toast_height * toast_scale;
    const toast_left = edge - loot_toast_width * toast_scale;
    const banner_height = lootStackExtent(popups, loot_banner_height, loot_banner_gap);
    var x = view.w / 2;
    var span: f32 = loot_banner_width;
    var beside_toasts: ?f32 = null;
    var bottom = belowEquipment(view.h, x - span / 2, x + span / 2, view.h - 148);
    const crowded = banner_height > 2 * (bottom - top);
    if (toasts > 0 and (crowded or x + loot_banner_width / 2 > toast_left)) {
        const above_toasts = toast_top - loot_hint_rise;
        if (above_toasts - banner_height >= top) {
            bottom = @min(bottom, above_toasts);
        } else {
            const spell = hud_equipment.equipmentSlot(view.h, .spell);
            const right_edge = toast_left - 8;
            span = @max(loot_banner_width / 2, right_edge - (spell.x + spell.width + 8));
            beside_toasts = right_edge;
            bottom = belowEquipment(view.h, right_edge - span, right_edge, bottom);
        }
    }
    const room = rl.Vector2.init(span, bottom - top);
    var columns: usize = 1;
    var scale = bannerScale(room, popups, columns);
    if (banner_height > 2 * room.y) for (2..popups + 1) |count| {
        const wider = bannerScale(room, popups, count);
        if (wider <= scale) break;
        columns = count;
        scale = wider;
    };
    if (beside_toasts) |right_edge| x = right_edge - lootStackExtent(columns, loot_banner_width, loot_banner_gap) * scale / 2;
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

fn bannerScale(room: rl.Vector2, popups: usize, columns: usize) f32 {
    const rows = lootStackExtent(std.math.divCeil(usize, popups, columns) catch unreachable, loot_banner_height, loot_banner_gap);
    return @min(1, room.x / lootStackExtent(columns, loot_banner_width, loot_banner_gap), room.y / @max(1, rows));
}

fn belowEquipment(h: f32, left: f32, right_edge: f32, bottom: f32) f32 {
    var lowest = bottom;
    for (std.enums.values(hud_equipment.EquipmentSlot)) |which| {
        const slot = hud_equipment.equipmentSlot(h, which);
        if (left < slot.x + slot.width and slot.x < right_edge) lowest = @min(lowest, slot.y - loot_hint_rise);
    }
    return lowest;
}

pub fn lootHintOpacity(g: *const sim.Game) f32 {
    return (1 - g.script.fade) * (1 - g.tipOpacity());
}

fn toastNameScale(font: rl.Font, name: [:0]const u8, room: f32, scale: f32) f32 {
    return @min(scale, room / @max(1, hud.width(font, name, 22, 0.3)));
}

pub fn drawLootNotices(font: rl.Font, g: *const sim.Game, pad: bool, view: hud.View, purse: rl.Rectangle, fade: f32) void {
    if (g.traveler.loot_notices.popups.len == 0 and g.traveler.loot_notices.toasts.len == 0) return;
    const edge = purse.x + purse.width;
    const popups = loot_model.LootNotices.shown(&g.traveler.loot_notices.popups);
    const toasts = loot_model.LootNotices.shown(&g.traveler.loot_notices.toasts);
    const layout = lootLayout(view, purse, popups.len, toasts.len);
    var banners: usize = 0;
    var banner_alpha: f32 = 0;
    var i = popups.len;
    while (i > 0) {
        i -= 1;
        const entry = popups[i];
        const alpha = entry.opacity(g.traveler.loot_notices.time) * fade;
        if (alpha == 0) continue;
        acquiredBanner(font, entry, layout.bannerBounds(banners), alpha);
        banners += 1;
        banner_alpha = @max(banner_alpha, alpha);
    }

    const toast_scale = layout.toast_scale;
    const toast_height = loot_toast_height * toast_scale;
    const toast_width = layout.toastWidth();
    var toast_y = layout.toast_bottom - toast_height;
    for (toasts) |entry| {
        const alpha = entry.opacity(g.traveler.loot_notices.time) * fade;
        if (alpha == 0) continue;
        const slide = 1 - calc.ease(g.traveler.loot_notices.time - entry.at, 0, loot_model.LootNotices.fade);
        const x = std.math.lerp(edge - toast_width, view.w, slide);
        hud.borderedPanel(.init(x, toast_y, toast_width, toast_height), art.faded(hud.panel_fill, alpha));
        var text_x = x + toast_margin * toast_scale;
        if (markOf(entry.what)) |mark| {
            art.icon(mark, x + 24 * toast_scale, toast_y + toast_height / 2, 33 * toast_scale, alpha);
            text_x = x + toast_marked_margin * toast_scale;
        }
        const name = entry.what.name();
        const right = x + toast_width - toast_margin * toast_scale;
        var room = right - text_x;
        if (entry.what == .foe) {
            const size = hud.fitSize(font, name, 20 * toast_scale, room);
            hud.label(font, name, text_x, toast_y + 5 * toast_scale, size, 0, art.faded(hud.ivory, alpha));
            hud.label(art.data, entry.what.foe.gain.label(), text_x, toast_y + 26 * toast_scale, 15 * toast_scale, 0, art.faded(hud.parchment, alpha));
            toast_y -= (loot_toast_height + loot_toast_gap) * toast_scale;
            continue;
        }
        if (entry.count > 1 or (entry.what == .item and entry.what.item.ammo() != null)) {
            const count_text = text_format.Format("x{d}", .{u16});
            var buffer: count_text.Buffer = undefined;
            const count = count_text.print(&buffer, .{entry.count});
            const size = toast_count_size * toast_scale;
            room -= hud.width(art.data, count, size, 0) + toast_count_gap * toast_scale;
            art.engravedAt(art.data, count, right, .right, toast_y + 15 * toast_scale, size, 0, art.faded(hud.parchment, alpha));
        }
        const k = toastNameScale(font, name, room, toast_scale);
        hud.label(font, name, text_x, toast_y + (toast_height - 22 * k) / 2, 22 * k, 0.3 * k, art.faded(hud.ivory, alpha));
        toast_y -= (loot_toast_height + loot_toast_gap) * toast_scale;
    }
    if (g.state != .playing or banner_alpha == 0) return;
    const bounds = rl.Rectangle.init(layout.banner_x - loot_hint_width / 2, layout.banner_bottom + loot_toast_gap, loot_hint_width, loot_hint_height);
    var dismiss = CommandRow{ .pad = pad, .size = loot_hint_size, .backing = true };
    dismiss.reveal(bindings.confirm.with(pad, hud.dismiss_verb), lootHintOpacity(g) * banner_alpha);
    dismiss.draw(bounds, hud.ivory);
}

test "a long item toast leaves space for the largest stacked count" {
    var font_buf: @import("game_fixture.zig").BlockFont = undefined;
    const font = font_buf.init(22, 10);
    const name = "Prismatic Fragment";
    for ([_]f32{ 0.5, 1 }) |scale| {
        const room = (loot_toast_width - toast_marked_margin - toast_margin - toast_count_gap) * scale - hud.width(font, "x65535", toast_count_size * scale, 0);
        const k = toastNameScale(font, name, room, scale);
        try std.testing.expect(k > 0 and k < scale);
        try std.testing.expect(hud.width(font, name, 22 * k, 0.3 * k) <= room + 0.01);
        try std.testing.expectEqual(scale, toastNameScale(font, "Bow", room, scale));
    }
}

test "a popup title keeps its letter spacing inside the room at every length" {
    const map_names = @import("map_names.zig");
    var font_buf: @import("game_fixture.zig").BlockFont = undefined;
    const font = font_buf.init(loot_banner_title, 12);
    var buf: hud.FittedName = undefined;
    const room = 200;
    for ([_]f32{ 0.5, 1 }) |scale| {
        inline for (1..map_names.name_capacity + 1) |len| {
            const name = "x" ** len;
            const title = BannerTitle.fit(font, &buf, name, room * scale, scale);
            try std.testing.expect(hud.width(font, title.text, title.size, loot_banner_tracking * scale) <= room * scale + 0.01);
            try std.testing.expect(title.size >= loot_banner_smallest * scale);
            if (title.text.len != len) try std.testing.expect(std.mem.endsWith(u8, title.text, hud.fit_suffix));
        }
    }
    try std.testing.expectEqualStrings("Sword", BannerTitle.fit(font, &buf, "Sword", room, 1).text);
}
