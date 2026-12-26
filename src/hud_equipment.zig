const hud = @import("hud.zig");
const hud_play = @import("hud_play.zig");
const text_format = @import("text_format.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const hero_action = @import("hero_action.zig");
const progression = @import("progression.zig");
const map_items = @import("map_items.zig");
const art = @import("hud_art.zig");
const calc = @import("calc.zig");
const v2 = rl.Vector2.init;

const equipment_size = v2(66, 90);
pub const equipment_gap = 12;
const equipment_pitch = v2(equipment_size.x + equipment_gap, 72);
const equipment_icon_size = 48;
const tally_size = 20;
const tally_inset = v2(9, 5);
const tally_pad = v2(5, 1);

pub const EquipmentSlot = enum { spell, left, right, flask };

pub fn equipmentSlot(h: f32, which: EquipmentSlot) rl.Rectangle {
    const cell: rl.Vector2 = switch (which) {
        .spell => v2(1, 0),
        .left => v2(0, 1),
        .right => v2(2, 1),
        .flask => v2(1, 2),
    };
    const top = h - hud.hud_margin.y - equipment_size.y - 2 * equipment_pitch.y;
    return .init(hud.hud_margin.x + cell.x * equipment_pitch.x, top + cell.y * equipment_pitch.y, equipment_size.x, equipment_size.y);
}

pub fn equipmentArea(h: f32) rl.Rectangle {
    const spell = equipmentSlot(h, .spell);
    const flask = equipmentSlot(h, .flask);
    const left = equipmentSlot(h, .left).x;
    const east = equipmentSlot(h, .right);
    return .init(left, spell.y, east.x + east.width - left, flask.y + flask.height - spell.y);
}

pub fn equipment(g: *const sim.Game, h: f32) void {
    const gear = [_]hero_action.HeldItem{ g.held_off, g.held_main };
    for ([_]progression.Hand{ .left, .right }) |hand| {
        const r = equipmentSlot(h, if (hand == .left) .left else .right);
        art.slot(r, if (g.heldForHand(hand)) |visible| visible.opacity else 0);
        for (gear) |held| {
            if (held.hand != hand or held.opacity == 0) continue;
            const item = held.item orelse continue;
            const mark = equipmentIcon(item) orelse continue;
            art.icon(mark, r.x + r.width / 2, r.y + r.height / 2, equipment_icon_size, held.opacity);
            if (item == .bow) {
                const accent = rl.colorLerp(if (g.traveler.arrows == 0) hud.dim else hud.ivory, hud.worse, calc.ramp(g.feel.dry_bow, 0, sim.stamina_flash_time));
                slotCount(r, g.traveler.arrows, accent, held.opacity);
            }
        }
    }
    spellSlot(g, equipmentSlot(h, .spell));
    const slot = equipmentSlot(h, .flask);
    art.slot(slot, 1);
    const mana_selection = hud_play.transitions.mana_selection_reveal.update(g, g.traveler.selected_flask == .mana);
    const life_charges = g.traveler.flaskCharges(.life);
    const mana_charges = g.traveler.flaskCharges(.mana);
    const life_fill = hud_play.transitions.life_flask_reveal.update(g, life_charges > 0);
    const mana_fill = hud_play.transitions.mana_flask_reveal.update(g, mana_charges > 0);
    flaskInSlot(slot, life_charges, hud.blood_edge, life_fill, 1 - mana_selection);
    flaskInSlot(slot, mana_charges, hud.mana_tint, mana_fill, mana_selection);
}

fn spellSlot(g: *const sim.Game, r: rl.Rectangle) void {
    const memorized = g.traveler.memorized;
    if (memorized) |spell| hud_play.transitions.shown_spell = spell;
    const held = hud_play.transitions.spell_reveal.update(g, memorized != null);
    art.slot(r, held);
    const spell = hud_play.transitions.shown_spell orelse return;
    if (held == 0) return;
    const ready = hud_play.transitions.spell_ready_reveal.update(g, g.traveler.mana >= g.traveler.castManaCost(false));
    const tint = rl.colorLerp(art.faded(hud.dim, unready_spell_opacity), art.gild, ready);
    art.iconIn(spellIcon(spell), r.x + r.width / 2, r.y + r.height / 2, equipment_icon_size, art.faded(tint, held));
}

const unready_spell_opacity = 0.45;

fn flaskInSlot(bounds: rl.Rectangle, charges: u8, tint: rl.Color, filled: f32, opacity: f32) void {
    if (opacity == 0) return;
    art.flaskIcon(tint, bounds.x + bounds.width / 2, bounds.y + bounds.height / 2, equipment_icon_size, filled, opacity);
    slotCount(bounds, charges, rl.colorLerp(hud.dim, hud.ivory, filled), opacity);
}

pub fn slotCount(bounds: rl.Rectangle, value: u16, tint: rl.Color, opacity: f32) void {
    const count_text = text_format.Format("{d}", .{u16});
    var buf: count_text.Buffer = undefined;
    const count = count_text.print(&buf, .{value});
    const text_width = hud.width(art.data, count, tally_size, 0);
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

fn spellIcon(spell: progression.Spell) art.Icon {
    return switch (spell) {
        inline else => |s| @field(art.Icon, @tagName(s)),
    };
}

pub fn itemIcon(item: map_items.Item) ?art.Icon {
    return switch (item) {
        .cracked_fragment => .fragment,
        .arrows => .arrows,
        inline else => |tag| switch (comptime tag.gear().?) {
            .weapon => |weapon| equipmentIcon(weapon),
            .armor => |piece| @field(art.Icon, @tagName(piece)),
        },
    };
}
