const hud = @import("hud.zig");
const hud_equipment = @import("hud_equipment.zig");
const text_format = @import("text_format.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const progression = @import("progression.zig");
const map_items = @import("map_items.zig");
const controls = @import("controls.zig");
const bindings = controls.bindings;
const art = @import("hud_art.zig");
const calc = @import("calc.zig");
const smallBorder = art.smallBorder;
const v2 = rl.Vector2.init;
const fadeToward = calc.fadeToward;

const sword_tip_height = 326;
const dodge_tip_height = 294;
const damage_tip_height = 224;
const switch_flask_tip_height = 252;
const tip_headed_top = 86;
const tip_bare_top = 39;
pub const tip_body_size = 32;
const tip_title_size = 40;
const tip_leading = 38;
pub const tip_inset = 32;
const tip_paragraph = 90;
const tip_icon = v2(52, 46);

fn tipHeading(font: rl.Font, box: rl.Rectangle, title: [:0]const u8, color: rl.Color) void {
    hud.label(font, title, box.x + 90, box.y + 24, tip_title_size, 0, color);
}

pub fn tipPanel(w: f32, h: f32, height: f32) rl.Rectangle {
    const panel_width = 620;
    return .init((w - panel_width) / 2, (h - height) / 2, panel_width, height);
}

pub fn tipHeight(tip: sim.Game.Tutorial, g: *const sim.Game) f32 {
    return switch (tip) {
        .sword => sword_tip_height,
        .bow, .buckler, .empty_flask => sword_tip_height + tip_paragraph,
        .dodge => dodge_tip_height,
        .damage => if (g.traveler.belt.current() == .life) damage_tip_height else switch_flask_tip_height,
    };
}

pub fn tipButton(panel_bounds: rl.Rectangle) rl.Rectangle {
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
    if (was_active and !tip.active) @import("sound_bank.zig").emit(.dismiss_tip);
    tip.opacity = fadeToward(tip.opacity, tip.active, dt / hud.ui_fade);
    return was_active or tip.opacity > 0;
}

fn tipPrompt(pad: bool, comptime before: []const u8, comptime binding: controls.Binding, comptime after: []const u8) [:0]const u8 {
    return controls.byPad(pad, struct {
        fn text(comptime gamepad: bool) [:0]const u8 {
            return before ++ binding.hint(gamepad) ++ after;
        }
    }.text);
}

pub fn swordTip(font: rl.Font, view: hud.View, pad: bool, height: f32, hand: ?progression.Hand, alpha: f32) void {
    if (alpha == 0) return;
    const box = tipFrame(view, height, alpha);
    art.icon(.sword, box.x + tip_icon.x, box.y + tip_icon.y, 52, alpha);
    tipHeading(font, box, if (hand == null) "Sword found" else "Sword equipped", art.faded(hud.ivory, alpha));
    const text_color = art.faded(hud.ivory, alpha);
    if (hand) |wielding| {
        const hint_max = comptime @max(bindings.attack.hintMax(), bindings.guard.hintMax(), bindings.heavy.hintMax(), bindings.parry.hintMax());
        const grasp_text = text_format.Format("You grasp the sword in your {s} hand.", .{text_format.longestTag(progression.Hand)});
        const light_text = text_format.Format("Swing it quickly with {s},", .{hint_max});
        const strong_text = text_format.Format("or press {s} for a stronger attack.", .{hint_max});
        var grasp_buf: grasp_text.Buffer = undefined;
        var light_buf: light_text.Buffer = undefined;
        var strong_buf: strong_text.Buffer = undefined;
        const light = if (wielding == .right) bindings.attack else bindings.guard;
        const strong = if (wielding == .right) bindings.heavy else bindings.parry;
        tipLines(box, tip_headed_top, &.{
            grasp_text.print(&grasp_buf, .{@tagName(wielding)}),
            "It feels light and balanced.",
            light_text.print(&light_buf, .{light.hint(pad)}),
            strong_text.print(&strong_buf, .{strong.hint(pad)}),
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
        hud.label(art.data, line, box.x + tip_inset, offset, tip_body_size, 0, color);
    }
}

fn equipmentPrompt(comptime pad: bool) [:0]const u8 {
    return "Equipment screen (" ++ bindings.tome.hint(pad) ++ " then " ++ bindings.part.hint(pad) ++ ").";
}

pub fn pickupSteps(comptime item: map_items.Item, pad: bool) [6][:0]const u8 {
    const ready = [2][:0]const u8{
        "Remember to ready it from the",
        controls.byPad(pad, equipmentPrompt),
    };
    return switch (item) {
        .bow => [4][:0]const u8{
            "Each shot uses one arrow.",
            tipPrompt(pad, "Press ", bindings.attack, " for a quick shot."),
            bindings.heavy.hold(pad, " to charge, then release"),
            "for a stronger shot that flies farther.",
        } ++ ready,
        .buckler => [4][:0]const u8{
            bindings.guard.hold(pad, " to block attacks from the front."),
            "Each block costs stamina.",
            tipPrompt(pad, "Press ", bindings.parry, " just before impact to parry."),
            "A successful parry restores stamina.",
        } ++ ready,
        .empty_flask => .{
            "Each one adds a flask charge, filled",
            "when you rest at a crystal.",
            "Choose Allot flasks there to split",
            "charges between life and mana.",
            tipPrompt(pad, "Switch flasks with ", bindings.cycle_item, ","),
            tipPrompt(pad, "then drink with ", bindings.use_item, "."),
        },
        else => unreachable,
    };
}

pub fn pickupTip(font: rl.Font, view: hud.View, pad: bool, height: f32, comptime item: map_items.Item, alpha: f32) void {
    const box = tipFrame(view, height, alpha);
    const color = art.faded(hud.ivory, alpha);
    art.icon(hud_equipment.itemIcon(item).?, box.x + tip_icon.x, box.y + tip_icon.y, 52, alpha);
    tipHeading(font, box, comptime item.name() ++ " found", color);
    tipLines(box, tip_headed_top, &pickupSteps(item, pad), color);
    tipDismiss(box, pad, alpha);
}

fn tipFrame(view: hud.View, height: f32, alpha: f32) rl.Rectangle {
    const box = tipPanel(view.w, view.h, height);
    hud.rect(0, 0, view.w, view.h, rl.Color.black.fade(0.34 * alpha));
    hud.borderedPanel(box, art.faded(hud.ink, alpha));
    return box;
}

fn tipDismiss(box: rl.Rectangle, pad: bool, alpha: f32) void {
    const button = tipButton(box);
    rl.drawRectangleRec(button, art.faded(hud.button_fill, alpha));
    smallBorder(button, art.faded(.white, alpha));
    const size = 26;
    hud.center(art.data, bindings.confirm.with(pad, hud.dismiss_verb), button.x + button.width / 2, button.y + (button.height - size) / 2, size, 0, art.faded(hud.ivory, alpha));
}

pub fn dodgeTip(view: hud.View, pad: bool, height: f32, alpha: f32) void {
    if (alpha == 0) return;
    const box = tipFrame(view, height, alpha);
    tipLines(box, tip_bare_top, &.{
        tipPrompt(pad, "Press ", bindings.roll, " to roll out of the way of an attack."),
        "A roll makes you briefly invulnerable.",
        bindings.run.hold(pad, " to run."),
        "Rolling and running deplete stamina.",
    }, art.faded(hud.ivory, alpha));
    tipDismiss(box, pad, alpha);
}

pub fn damageTip(font: rl.Font, view: hud.View, pad: bool, height: f32, belt: @import("consumables.zig").Belt, alpha: f32) void {
    if (alpha == 0) return;
    const box = tipFrame(view, height, alpha);
    art.flaskIcon(hud.blood_edge, box.x + tip_icon.x, box.y + tip_icon.y, 42, 1, alpha);
    const text_color = art.faded(hud.ivory, alpha);
    tipHeading(font, box, "You've taken damage.", text_color);
    if (belt.slotOf(.life) == null) {
        tipLines(box, tip_headed_top, &.{ "When safe, open Equipment in the Tome", "and put a Life flask on your belt." }, text_color);
    } else if (belt.current() != .life) {
        tipLines(box, tip_headed_top, &.{
            tipPrompt(pad, "Cycle to your Life flask with ", bindings.cycle_item, ","),
            tipPrompt(pad, "then use it with ", bindings.use_item, "."),
        }, text_color);
    } else tipLines(box, tip_headed_top, &.{tipPrompt(pad, "You can use a flask by pressing ", bindings.use_item, ".")}, text_color);
    tipDismiss(box, pad, alpha);
}
