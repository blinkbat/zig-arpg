const std = @import("std");
const rl = @import("raylib");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const ailment_model = @import("ailments.zig");
const hazard_model = @import("lantern_hazards.zig");
const loot_model = @import("loot.zig");
const controls = @import("controls.zig");
const art = @import("hud_art.zig");
const hud = @import("hud.zig");
const hud_dial = @import("hud_dial.zig");
const hud_equipment = @import("hud_equipment.zig");
const hud_loot = @import("hud_loot.zig");
const hud_meters = @import("hud_meters.zig");
const hud_play = @import("hud_play.zig");
const hud_status = @import("hud_status.zig");
const hud_tips = @import("hud_tips.zig");
const hud_title = @import("hud_title.zig");
const save_notice = @import("save_notice.zig");
const sim_time = @import("sim_time.zig");
const foe_model = @import("foe.zig");
const calc = @import("calc.zig");

const bindings = controls.bindings;
const v2 = rl.Vector2.init;
const meter_border_pad = hud_meters.meter_border_pad;
const health_bar = hud_meters.health_bar;
const meter_gap = hud_meters.meter_gap;
const Indicators = ailment_model.Indicators;
const equipment_gap = hud_equipment.equipment_gap;
const loot_banner_title = hud_loot.loot_banner_title;
const loot_toast_height = hud_loot.loot_toast_height;
const loot_toast_gap = hud_loot.loot_toast_gap;
const tip_body_size = hud_tips.tip_body_size;
const tip_inset = hud_tips.tip_inset;
const hud_margin = hud.hud_margin;
const View = hud.View;
const SaveNotice = save_notice.SaveNotice;
const outset = hud.outset;
const statusMote = hud_status.statusMote;
const moteCount = hud_status.moteCount;
const Chip = hud_meters.Chip;
const DialSky = hud_dial.DialSky;
const dialProgress = hud_dial.dialProgress;
const EquipmentSlot = hud_equipment.EquipmentSlot;
const itemGain = hud_loot.itemGain;
const ruleReveal = hud_title.ruleReveal;
const lootHintOpacity = hud_loot.lootHintOpacity;
const tipButton = hud_tips.tipButton;
const tipPanel = hud_tips.tipPanel;
const status_looks = hud_status.status_looks;
const CombatLabel = hud_status.CombatLabel;
const StatusSign = hud_status.StatusSign;
const HeroSigns = hud_status.HeroSigns;
const BossMeter = hud_meters.BossMeter;
const FoeMeter = hud_meters.FoeMeter;
const resetTransitions = hud_play.resetTransitions;
const Reveal = hud_meters.Reveal;
const DeathReveal = hud_play.DeathReveal;
const Prompt = hud_play.Prompt;
const dial_radius = hud_dial.dial_radius;
const purseRect = hud_loot.purseRect;
const ui_fade = hud.ui_fade;
const stamina_bar = hud_meters.stamina_bar;
const moteAt = hud_status.moteAt;
const moteFade = hud_status.moteFade;
const chip_hold = hud_meters.chip_hold;
const dialPoint = hud_dial.dialPoint;
const equipmentSlot = hud_equipment.equipmentSlot;
const tipHeight = hud_tips.tipHeight;
const pickupSteps = hud_tips.pickupSteps;
const Status = hud_status.Status;
const dizzy = hud_status.dizzy;
const lootLayout = hud_loot.lootLayout;
const mana_bar = hud_meters.mana_bar;
const chip_drain = hud_meters.chip_drain;
const dialTrack = hud_dial.dialTrack;
const equipmentArea = hud_equipment.equipmentArea;
const statusBounds = hud_status.statusBounds;
const stepSwordTip = hud_tips.stepSwordTip;
const width = hud.width;
const withAlpha = hud.withAlpha;
const dial_center = hud_dial.dial_center;
const boss_name_rise = hud_meters.boss_name_rise;
const dial_major = hud_dial.dial_major;
const commandBounds = hud_play.commandBounds;
const dial_marker_reach = hud_dial.dial_marker_reach;
const loot_hint_rise = hud_loot.loot_hint_rise;
const dial_arc = hud_dial.dial_arc;
const lootStackExtent = hud_loot.lootStackExtent;
const dial_edge_outer = hud_dial.dial_edge_outer;
const dial_edge_inner = hud_dial.dial_edge_inner;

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

test "the visible gaps between player meter frames are equal" {
    const hp = outset(health_bar, meter_border_pad);
    const stamina = outset(stamina_bar, meter_border_pad);
    const mana = outset(mana_bar, meter_border_pad);
    try std.testing.expectEqual(@as(f32, meter_gap), stamina.y - (hp.y + hp.height));
    try std.testing.expectEqual(@as(f32, meter_gap), mana.y - (stamina.y + stamina.height));
}

test "status indicators lift poison, drop blood and curl blindness around the head" {
    try std.testing.expect(statusMote(.poison, 0.8, 0).y < statusMote(.poison, 0.2, 0).y);
    try std.testing.expect(statusMote(.bleed, 0.8, 0).y > statusMote(.bleed, 0.2, 0).y);
    try std.testing.expect(statusMote(.blinded, 0, 0).x > 0 and statusMote(.blinded, 0.7, 0).x < 0);
    try std.testing.expect(statusMote(.confused, 0, 0).x > 0 and statusMote(.confused, std.math.pi, 0).x < 0);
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
    game.time += sim_time.tick;
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 0.6, 125));
    game.time += sim_time.tick;
    try std.testing.expectEqual(@as(f32, 1), chip.update(&game, 0.62, 125));
    game.time += chip_hold + 0.2;
    try std.testing.expectApproxEqAbs(1 - chip_drain * (0.2 + sim_time.tick), chip.update(&game, 0.7, 125), 0.0001);
    game.time += 1;
    try std.testing.expectEqual(@as(f32, 0.8), chip.update(&game, 0.8, 125));
}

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

test "loot names a usable item and counts a stack" {
    var buf: hud_loot.ItemGain = undefined;
    var entry = loot_model.LootNotices.Entry.init(.cracked_fragment, 0);
    try std.testing.expectEqualStrings("Item", itemGain(entry, &buf));
    entry.count = 3;
    try std.testing.expectEqualStrings("Item x3", itemGain(entry, &buf));
    entry.what = .{ .item = .empty_flask };
    try std.testing.expectEqualStrings("Flask capacity +3", itemGain(entry, &buf));
}

test "the title rule emerges from the sides and is brightest at the middle when fully visible" {
    try std.testing.expect(ruleReveal(0.4, 0.3) > 0);
    try std.testing.expectEqual(@as(f32, 0), ruleReveal(0.4, 1));
    try std.testing.expectEqual(@as(f32, 0), ruleReveal(1, 0));
    try std.testing.expectApproxEqAbs(@as(f32, 1), ruleReveal(1, 1), 0.0001);
}

const legible_title: f32 = 10;

fn overlapsEquipment(r: rl.Rectangle, h: f32) bool {
    for (std.enums.values(EquipmentSlot)) |which| if (rl.checkCollisionRecs(r, equipmentSlot(h, which))) return true;
    return false;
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
            .{ .popups = 2, .toasts = loot_model.LootNotices.stack_limit },
            .{ .popups = loot_model.LootNotices.stack_limit, .toasts = loot_model.LootNotices.stack_limit },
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
                const toasts = rl.Rectangle.init(edge - layout.toastWidth(), layout.toast_bottom - toast_height, layout.toastWidth(), toast_height);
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

test "pickup tips fit the panel with keyboard, mouse and controller prompts" {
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
        const flask = pickupSteps(.empty_flask, pad);
        for (bow ++ buckler ++ flask) |line| {
            const span = width(font, line, tip_body_size, 0);
            try std.testing.expect(span > 0 and span <= available);
        }
        inline for (.{ bow[1], bow[2], buckler[0], buckler[2], flask[4], flask[5] }, .{ bindings.attack, bindings.heavy, bindings.guard, bindings.parry, bindings.cycle_item, bindings.use_item }) |line, binding| {
            try std.testing.expect(std.mem.indexOf(u8, line, binding.hint(pad)) != null);
        }
        const sequence = comptime bindings.tome.hint(pad) ++ " then " ++ bindings.part.hint(pad);
        try std.testing.expect(std.mem.indexOf(u8, bow[5], sequence) != null);
        try std.testing.expectEqualStrings(bow[5], buckler[5]);
    }
}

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
    var f = foe_model.Foe.spawn(.pib, calc.zero);
    f.staggerFromHit(5);
    try std.testing.expectEqual(foe_model.FoeState.stagger, f.state);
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

test "Toad meter fades with pursuit and distance without moving the lock" {
    var g = sim.Game{ .state = .playing };
    defer g.deinit();
    g.holdFoes(0);
    const f = &g.foes[0];
    f.* = .spawn(.great_twinned_toad, g.pos);
    g.target = .{ .foe = 0 };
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
    try std.testing.expect(g.lockedFoe() == 0);
}

test "an earlier idle or slain boss does not hide the engaged boss meter" {
    var g = sim.Game{ .state = .playing };
    defer g.deinit();
    g.holdFoes(0);
    g.foes[0] = .spawn(.mother_lantern, calc.zero);
    g.foes[1] = .spawn(.mother_lantern, calc.zero);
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
    g.foes[1] = .spawn(.mother_lantern, calc.zero);
    g.foes[1].state = .chase;
    g.foes[1].hp /= 2;
    g.time += ui_fade;
    try std.testing.expectEqual(@as(f32, 1), boss.update(&g));
    try std.testing.expectEqual(boss.health, boss.chip.update(&g, boss.health, boss.full));
    try std.testing.expect(boss.health > 0 and boss.health < 1);
}

test "a boss meter forgets the last game's boss before a smaller game starts" {
    var g = sim.Game{ .state = .playing, .time = 9 };
    defer g.deinit();
    g.holdFoes(@import("foe_kind.zig").slots);
    const slot = g.foes.len - 1;
    g.foes[slot] = .spawn(.mother_lantern, g.pos);
    g.foes[slot].state = .chase;
    var boss = BossMeter{};
    try std.testing.expectEqual(1, boss.update(&g));
    try std.testing.expectEqual(slot, boss.slot);
    g.deinit();
    g = .{ .state = .playing };
    g.holdFoes(0);
    try std.testing.expect(slot >= g.foes.len);
    try std.testing.expectEqual(0, boss.update(&g));
    try std.testing.expectEqual(null, boss.slot);
}

test "a foe meter fades with the corpse and resets before its slot is reused" {
    var g = sim.Game{};
    defer g.deinit();
    g.holdFoes(0);
    var foe_meter = FoeMeter{};
    const f = &g.foes[0];
    try std.testing.expect(!foe_meter.occupied(f, .{}));
    f.* = foe_model.Foe.spawn(.pib, calc.zero);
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
    f.* = foe_model.Foe.spawn(.golem, calc.zero);
    g.time += ui_fade / 2;
    for ([_]*FoeMeter{ &foe_meter, &recycled }) |m| {
        try std.testing.expect(m.occupied(f, previous));
        try std.testing.expectEqual(@as(f32, 0.5), m.lock.update(&g, true));
    }
}

test "independent captures at the same time start with the selected flask visible" {
    defer resetTransitions();
    var g = sim.Game{};
    resetTransitions();
    try std.testing.expectEqual(@as(f32, 0), hud_play.transitions.belt_reveals.getPtr(.mana).update(&g, g.traveler.belt.current() == .mana));
    g.traveler.belt.add(.mana);
    g.traveler.belt.index = 1;
    resetTransitions();
    try std.testing.expectEqual(@as(f32, 1), hud_play.transitions.belt_reveals.getPtr(.mana).update(&g, g.traveler.belt.current() == .mana));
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
    g.death_age = 0.075 * sim.fall_time;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), title.update(&g), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), title.dissolve);
    g.death_age = sim.fall_time / 6;
    try std.testing.expectEqual(@as(f32, 1), title.update(&g));
    try std.testing.expectEqual(@as(f32, 0), title.dissolve);
    g.death_age = sim.fall_time / 2;
    try std.testing.expectEqual(@as(f32, 1), title.update(&g));
    try std.testing.expect(title.dissolve > 0 and title.dissolve < 1);
    g.death_age = sim.fall_time;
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
