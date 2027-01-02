const std = @import("std");
const armor = @import("armor.zig");
const Ring = @import("rings.zig").Ring;
const Rings = @import("rings.zig").Rings;
const text_format = @import("text_format.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const rules = @import("progression.zig");
const combat = @import("hero_action.zig");
const controls = @import("controls.zig");
const grid = @import("item_grid.zig");
const hud = @import("hud.zig");
const art = @import("hud_art.zig");
const item_facts = @import("item_facts.zig");
const calc = @import("calc.zig");
const sounds = @import("sound_bank.zig");
const R = rl.Rectangle;
const V = rl.Vector2;
const State = @This();
const hands = rules.Loadout.slots;
const Belt = @import("consumables.zig").Belt;
const BeltItem = @import("consumables.zig").BeltItem;
const columns = grid.columns;
const armor_slots = std.enums.values(armor.Slot);
const outlines = std.EnumArray(armor.Slot, []const [2]f32).init(.{
    .head = &.{ .{ -14, 15 }, .{ -14, -8 }, .{ -7, -15 }, .{ 7, -15 }, .{ 14, -8 }, .{ 14, 15 }, .{ 6, 12 }, .{ 6, 2 }, .{ 0, 5 }, .{ -6, 2 }, .{ -6, 12 }, .{ -14, 15 } },
    .chest = &.{ .{ -8, -16 }, .{ 0, -9 }, .{ 8, -16 }, .{ 18, -10 }, .{ 11, 1 }, .{ 11, 14 }, .{ 0, 17 }, .{ -11, 14 }, .{ -11, 1 }, .{ -18, -10 }, .{ -8, -16 } },
    .boots = &.{ .{ -10, -15 }, .{ 6, -15 }, .{ 3, 5 }, .{ 14, 10 }, .{ 14, 15 }, .{ -10, 15 }, .{ -10, -15 }, .{ -10, -9 }, .{ 5, -9 } },
});
const caption_inset = 8;
pub const first_ring = hands.len + armor_slots.len;
const ring_names = [Rings.slots][:0]const u8{ "Ring I", "Ring II", "Ring III", "Ring IV" };
pub const first_belt = first_ring + Rings.slots;
const slot_count = first_belt + Belt.capacity;
const tile_width = 93;
const tile_height = 72;
const column_pitch = 112;
const hand_pitch = 102;
const row_pitch = 111;
const heading_space = 25;
const move_note = 291;
const utility_top = 322;
const utility_pitch = 23;
const lock_top = blk: {
    var rows = 0;
    for (std.enums.values(rules.Item)) |item| rows = @max(rows, item_facts.utility(item).len);
    break :blk utility_top + rows * utility_pitch;
};
const grid_width = (hands.len - 1) * column_pitch + tile_width;
const weapon_count = std.enums.values(rules.Item).len - 1;

const Place = union(enum) {
    hand: usize,
    armor: armor.Slot,
    ring: usize,
    belt: usize,

    fn enabled(place: Place, rings: *const Rings) bool {
        return place != .ring or place.ring < rings.active().len;
    }

    fn at(index: usize) Place {
        if (index >= first_belt) return .{ .belt = index - first_belt };
        if (index < hands.len) return .{ .hand = index };
        return if (index < first_ring) .{ .armor = armor_slots[index - hands.len] } else .{ .ring = index - first_ring };
    }
};

const Held = union(enum) {
    weapon: rules.Item,
    armor: ?armor.Piece,
    ring: ?Ring,
    belt: ?BeltItem,

    fn name(h: Held) [:0]const u8 {
        return switch (h) {
            .weapon => |item| item.name(),
            inline .armor, .ring, .belt => |worn| if (worn) |piece| piece.name() else rules.Item.name(.empty),
        };
    }

    fn vacant(h: Held) bool {
        return switch (h) {
            .weapon => |item| item == .empty,
            inline .armor, .ring, .belt => |worn| worn == null,
        };
    }
};

const longest_held = @max(text_format.longest(rules.Item, rules.Item.name), text_format.longest(armor.Piece, armor.Piece.name), text_format.longest(Ring, Ring.name), text_format.longest(BeltItem, BeltItem.name));
const Choices = std.BoundedArray(Held, @max(weapon_count, std.enums.values(armor.Piece).len, std.enums.values(Ring).len, std.enums.values(BeltItem).len));

comptime {
    if (@max(hands.len, armor_slots.len, Rings.slots, Belt.capacity) > columns) @compileError("equipment row exceeds the grid width");
    grid.requireRoom(@typeInfo(@FieldType(Choices, "buffer")).array.len);
}

fn choices(place: Place, g: *const game.Game) Choices {
    var list = Choices{};
    if (!place.enabled(&g.traveler.rings)) return list;
    switch (place) {
        .hand => |i| for (std.enums.values(rules.Item)) |item| {
            if (item != .empty and g.traveler.gear_access.allows(item) and item.fits(hands[i][0])) list.appendAssumeCapacity(.{ .weapon = item });
        },
        .armor => |slot| {
            for (std.enums.values(armor.Piece)) |piece| {
                if (piece.slot() == slot and g.traveler.outfit.owns(piece)) list.appendAssumeCapacity(.{ .armor = piece });
            }
        },
        .belt => for (std.enums.values(BeltItem)) |item| {
            const offered = switch (item) {
                .life => true,
                .mana => g.traveler.hasManaFlask(),
                else => g.traveler.beltCount(item) != 0,
            };
            if (offered) list.appendAssumeCapacity(.{ .belt = item });
        },
        .ring => for (std.enums.values(Ring)) |ring| if (g.traveler.rings.owns(ring)) list.appendAssumeCapacity(.{ .ring = ring }),
    }
    return list;
}

fn heldAt(place: Place, g: *const game.Game) Held {
    return switch (place) {
        .hand => |i| .{ .weapon = g.configuredLoadout().item(hands[i][0], hands[i][1]) },
        .armor => |slot| .{ .armor = g.traveler.outfit.at(slot) },
        .ring => |i| .{ .ring = g.traveler.rings.worn[i] },
        .belt => |i| .{ .belt = g.traveler.belt.slots[i] },
    };
}

slot: usize = 0,
pick: ?usize = null,
last_pick: struct { slot: usize = 0, index: usize = 0 } = .{},
motion: grid.Motion = .{},

pub fn itemIndex(s: State, g: *const game.Game, item: rules.Item) ?usize {
    return indexOf(&choices(Place.at(s.slot), g), .{ .weapon = item });
}

const hand_numbers = blk: {
    var result: [hands.len][:0]const u8 = undefined;
    for (hands, &result) |entry, *number| number.* = std.fmt.comptimePrint("{d}", .{@as(u8, entry[1]) + 1});
    break :blk result;
};

const slot_names = names: {
    var result: [slot_count][:0]const u8 = undefined;
    for (hands, hand_numbers, 0..) |entry, number, i| {
        result[i] = std.fmt.comptimePrint("{s} {s}", .{ if (entry[0] == .right) "Right" else "Left", number });
    }
    for (armor_slots, hands.len..) |slot, i| result[i] = slot.name();
    for (ring_names, first_ring..) |name, i| result[i] = name;
    for (0..Belt.capacity) |i| result[first_belt + i] = std.fmt.comptimePrint("Belt {d}", .{i + 1});
    break :names result;
};

fn gridIndex(index: usize) usize {
    return switch (Place.at(index)) {
        .hand => index,
        .armor => columns + index - hands.len,
        .ring => 2 * columns + index - first_ring,
        .belt => 3 * columns + index - first_belt,
    };
}

fn cell(origin: V, index: usize) R {
    const at = gridIndex(index);
    const row: f32 = @floatFromInt(at / columns);
    const top = origin.y + row * row_pitch + heading_space;
    if (index >= first_belt) {
        const tile = grid.cell(origin, at % columns);
        return .init(tile.x, top, tile.width, tile_height);
    }
    const x: f32 = @floatFromInt(at % columns);
    const offset = if (index < hands.len)
        (if (hands[index][0] == .right) x * hand_pitch else grid_width - tile_width - (hands.len - 1 - x) * hand_pitch)
    else
        x * column_pitch;
    return .init(origin.x + offset, top, tile_width, tile_height);
}

fn move(index: usize, input: controls.MenuInput, rings: *const Rings) usize {
    const dx = (controls.Axis{ .minus = input.left, .plus = input.right }).step();
    const dy = (controls.Axis{ .minus = input.up, .plus = input.down }).step();
    const here = gridIndex(index);
    const x: i32 = @intCast(here % columns);
    const y: i32 = @intCast(here / columns);
    const target = if (dy != 0) y + dy else y;
    var best = index;
    var distance: u32 = columns;
    for (0..slot_count) |i| {
        const at = gridIndex(i);
        if (at / columns != target or !Place.at(i).enabled(rings)) continue;
        const delta = @abs(@as(i32, @intCast(at % columns)) - (if (dy != 0) x else x + dx));
        if (delta < distance) {
            best = i;
            distance = delta;
        }
    }
    return best;
}

pub fn cancel(s: *State) void {
    const index = s.pick orelse return;
    s.last_pick = .{ .slot = s.slot, .index = index };
    s.pick = null;
    s.motion.turn();
}

fn wear(s: State, g: *game.Game, chosen: ?Held) void {
    switch (Place.at(s.slot)) {
        .hand => |i| {
            const hand, const id = hands[i];
            var l = g.configuredLoadout();
            l.equip(hand, id, g.traveler.gear_access, if (chosen) |held| held.weapon else .empty);
            g.editLoadout(l);
        },
        .armor => |slot| {
            g.traveler.outfit.wear(slot, if (chosen) |held| held.armor else null);
            if (g.traveler.outfit.poisonProof()) g.traveler.ailments.poison = .{};
        },
        .belt => |i| g.traveler.belt.put(i, if (chosen) |held| held.belt else null),
        .ring => |i| {
            var rings = g.traveler.rings;
            rings.wear(i, if (chosen) |held| held.ring else null);
            g.traveler.editRings(rings);
        },
    }
}

fn indexOf(offered: *const Choices, held: Held) ?usize {
    for (offered.constSlice(), 0..) |choice, i| if (std.meta.eql(choice, held)) return i;
    return null;
}

pub fn update(s: *State, g: *game.Game, input: controls.MenuInput, mouse: V, origin: V) void {
    const place = Place.at(s.slot);
    const offered = choices(place, g);
    const before = s.pick orelse s.slot;
    var index = if (s.pick) |i| grid.step(i, offered.len, input) else move(s.slot, input, &g.traveler.rings);
    var chosen = input.confirm;
    if (input.mouse_pressed or input.mouse_moved) {
        const over = if (s.pick != null) grid.pointed(mouse, offered.len, origin) else hud.pointedRow(mouse, slot_count, origin, cell);
        if (over) |i| {
            if (s.pick == null and !Place.at(i).enabled(&g.traveler.rings)) return;
            index = i;
            chosen = chosen or input.mouse_pressed;
        }
    }
    if (index != before) {
        s.motion.flash();
        if (!chosen) sounds.emit(.menu_move);
    }
    if (g.loadoutLocked()) {
        if (chosen) sounds.emit(.menu_denied);
        if (s.pick != null) s.cancel() else s.slot = index;
        return;
    }
    if (s.pick != null) {
        s.pick = index;
        if (!chosen) return;
        const held = offered.constSlice()[index];
        const worn = std.meta.eql(held, heldAt(place, g));
        s.wear(g, if (worn) null else held);
        sounds.emit(if (worn) .remove_item else .equip_item);
        s.cancel();
        return;
    }
    s.slot = index;
    const target = Place.at(index);
    if (chosen) {
        const available = choices(target, g);
        if (available.len == 0) return sounds.emit(.menu_denied);
        sounds.emit(.menu_confirm);
        s.pick = indexOf(&available, heldAt(target, g)) orelse 0;
        s.motion.turn();
    } else if (input.remove and !heldAt(target, g).vacant()) {
        s.wear(g, null);
        sounds.emit(.remove_item);
        s.motion.flash();
    }
}

pub fn commands(s: State, row: *hud.CommandRow, g: *const game.Game) void {
    row.action(hud.moveGlyph(row.pad), if (s.pick != null) "Choose item" else "Select slot");
    const place = Place.at(s.slot);
    const offered = choices(place, g);
    if (g.loadoutLocked() or offered.len == 0) return;
    const worn = heldAt(place, g);
    if (s.pick) |i| {
        row.bind(controls.bindings.confirm, if (std.meta.eql(offered.constSlice()[i], worn)) "Remove" else "Equip");
        return;
    }
    row.bind(controls.bindings.confirm, "Change");
    if (!worn.vacant()) row.bind(controls.bindings.remove, "Remove");
}

fn withWeapon(s: State, l: rules.Loadout) rules.Loadout {
    var selected = l;
    selected.select(hands[s.slot][0], hands[s.slot][1]);
    return selected;
}

fn damage(s: State, g: *const game.Game, l: rules.Loadout, heavy: bool) ?f64 {
    const hand = hands[s.slot][0];
    const selected = s.withWeapon(l);
    const item = selected.wielded(hand) orelse return null;
    const attack = item.attack() orelse return null;
    if (heavy and attack.kind == .melee and hand == .left) {
        if (selected.rightAttack() != null and selected.leftHeavy() != item) return null;
    }
    const action = combat.Action.forAttack(attack, heavy);
    const base = if (action.weight(item)) |weight|
        weight.damage
    else
        combat.spellTuning(g.traveler.memorized orelse return null).damage.of(item);
    return g.traveler.previewDamage(item, base, selected);
}

fn totalArmor(place: Place, g: *const game.Game, held: Held) [2]u16 {
    var preview = g.traveler.outfit;
    preview.wear(place.armor, held.armor);
    return .{ g.traveler.outfit.rating(), preview.rating() };
}

fn inspectArmor(place: Place, g: *const game.Game, held: Held, x: f32, y: f32, alpha: f32) void {
    const total_text = text_format.Format("{d}", .{u16});
    const change_text = text_format.Format("{d} to {d}", .{ u16, u16 });
    var buf: text_format.Shared(.{ total_text, change_text }) = undefined;
    var line = y;
    if (held.armor) |piece| {
        grid.detail(x, line, "Armor", total_text.print(&buf, .{piece.rating()}), hud.ivory, alpha);
        line += grid.detail_pitch;
    }
    if (held.armor == .sporetenders_hood) {
        inline for (item_facts.hood_facts, 0..) |note, i| hud.label(art.data, note, x, line + grid.detail_pitch * (i + 1), 19, 0, art.faded(hud.gild, alpha));
    }
    const before, const after = totalArmor(place, g, held);
    grid.detail(x, line, "Total armor", if (before != after) change_text.print(&buf, .{ before, after }) else total_text.print(&buf, .{after}), grid.change(before, after), alpha);
}

fn ringStats(place: Place, g: *const game.Game, held: Held) [2]combat.Stats {
    var preview = g.traveler.rings;
    preview.wear(place.ring, held.ring);
    return .{ .from(g.traveler.passives, g.traveler.rings), .from(g.traveler.passives, preview) };
}

fn inspectRing(s: State, place: Place, g: *const game.Game, held: Held, x: f32, y: f32, alpha: f32) void {
    var line = y + 87;
    if (held.ring) |ring| for (ring.lines()) |text| {
        hud.label(art.data, text, x, line, 20, 0, art.faded(hud.ivory, alpha));
        line += 26;
    };
    line += 9;
    const before, const after = ringStats(place, g, held);
    const worn = g.traveler.rings.worn[place.ring];
    for ([_]?Ring{ held.ring, if (worn == held.ring) null else worn }) |shown| {
        const effect = ((shown orelse continue).bonus() orelse continue).effect.modifier;
        const total_text = text_format.Format("{d}{s}", .{ u16, 1 });
        const change_text = text_format.Format("{d}{s} to {d}{s}", .{ u16, 1, u16, 1 });
        var buf: text_format.Shared(.{ total_text, change_text }) = undefined;
        const unit = if (effect.flat()) "" else "%";
        const old: u16 = @intFromFloat(@round(before.total(effect)));
        const new: u16 = @intFromFloat(@round(after.total(effect)));
        const value = if (old != new) change_text.print(&buf, .{ old, unit, new, unit }) else total_text.print(&buf, .{ new, unit });
        grid.detail(x, line, effect.title(), value, if (effect.reduces()) grid.change(new, old) else grid.change(old, new), alpha);
        line += grid.detail_pitch;
    }
    if (held.ring) |ring| if (g.traveler.rings.slotOf(ring)) |from| if (first_ring + from != s.slot) movesFrom(first_ring + from, x, y + move_note, alpha);
}

fn inspect(s: State, font: rl.Font, g: *const game.Game, held: Held, x: f32, y: f32, alpha: f32) void {
    const place = Place.at(s.slot);
    const gold = art.faded(hud.gild, alpha);
    const dim = art.faded(hud.dim, alpha);
    hud.label(font, slot_names[s.slot], x, y, 23, 0, gold);
    if (g.loadoutLocked()) hud.label(art.data, "Equipment locked in combat", x, y + lock_top, 19, 0, gold);
    if (s.pick != null) hud.right(art.data, if (std.meta.eql(held, heldAt(place, g))) "Equipped" else "Preview", x + grid.details_width, y, 19, 0, dim);
    hud.label(font, held.name(), x, y + 38, hud.fitSize(font, held.name(), 36, grid.details_width), 0, art.faded(hud.ivory, alpha));
    if (choices(place, g).len == 0) {
        const none = switch (place) {
            .hand => "No weapons found",
            .armor => "No armor found",
            .ring => "No rings found",
            .belt => unreachable,
        };
        hud.label(art.data, none, x, y + 96, 20, 0, dim);
        return;
    }
    if (s.pick != null) {
        const current_text = text_format.Format("Current   {s}", .{longest_held});
        var buf: current_text.Buffer = undefined;
        const change = current_text.print(&buf, .{heldAt(place, g).name()});
        hud.label(art.data, change, x, y + 264, hud.fitSize(art.data, change, 19, grid.details_width), 0, dim);
    }
    switch (held) {
        .weapon => |item| s.inspectWeapon(g, item, x, y, alpha),
        .armor => inspectArmor(place, g, held, x, y + 87, alpha),
        .ring => s.inspectRing(place, g, held, x, y, alpha),
        .belt => |entry| if (entry) |item| {
            const count_text = text_format.Format("{d}", .{u16});
            var buf: count_text.Buffer = undefined;
            const count = g.traveler.beltCount(item);
            grid.detail(x, y + 87, if (item.consumable() == null) "Charges" else "Held", count_text.print(&buf, .{count}), hud.ivory, alpha);
            hud.label(art.data, item_facts.effect(item), x, y + 130, 19, 0, dim);
            if (g.traveler.belt.slotOf(item)) |from| if (from != place.belt) movesFrom(first_belt + from, x, y + move_note, alpha);
        },
    }
}

fn movesFrom(slot: usize, x: f32, y: f32, alpha: f32) void {
    const move_text = text_format.Format("Moves from {s}", .{text_format.longestOf(slot_names)});
    var buf: move_text.Buffer = undefined;
    hud.label(art.data, move_text.print(&buf, .{slot_names[slot]}), x, y, 19, 0, art.faded(hud.gild, alpha));
}

fn inspectWeapon(s: State, g: *const game.Game, item: rules.Item, x: f32, y: f32, alpha: f32) void {
    const l = g.configuredLoadout();
    const gold = art.faded(hud.gild, alpha);
    const hand, const id = hands[s.slot];
    const current = l.item(hand, id);
    var preview = l;
    preview.equip(hand, id, g.traveler.gear_access, item);
    const wielding = s.withWeapon(preview);
    if (item != .empty) {
        grid.detail(x, y + 87, "Grip", if (item == .moth_lantern) "Left hand" else if (item.twoHanded()) "Two-handed" else "One-handed", hud.ivory, alpha);
        if (item.attack()) |attack| {
            grid.detail(x, y + 122, "Scaling", attack.scaling.name(), hud.ivory, alpha);
            var line = y + 157;
            const arrows_text = text_format.Format("{d} normal, {d} ice", .{ u8, u8 });
            var arrows: arrows_text.Buffer = undefined;
            const extra: ?struct { [:0]const u8, [:0]const u8 } = switch (attack.kind) {
                .spell => .{ "Spell", if (g.traveler.memorized) |spell| spell.name() else "None" },
                .bow => .{ "Arrows", arrows_text.print(&arrows, .{ g.traveler.arrows, g.traveler.ice_arrows }) },
                .melee, .hook => null,
            };
            if (extra) |row| {
                grid.detail(x, line, row[0], row[1], hud.ivory, alpha);
                line += grid.detail_pitch;
            }
            for ([_]bool{ false, true }) |heavy| {
                const hit = text_format.tenths(s.damage(g, preview, heavy) orelse break);
                const old = if (s.damage(g, l, heavy)) |prior| text_format.tenths(prior) else null;
                const change_text = text_format.Format("{d} to {d}", .{ f64, f64 });
                const damage_text = text_format.Format("{d}", .{f64});
                var damage_buf: text_format.Shared(.{ change_text, damage_text }) = undefined;
                const value = if (old != null and old.? != hit)
                    change_text.print(&damage_buf, .{ old.?, hit })
                else
                    damage_text.print(&damage_buf, .{hit});
                const label = switch (attack.kind) {
                    .melee => if (heavy) "Heavy damage" else "Light damage",
                    .bow, .spell => if (heavy) "Charged damage" else "Quick damage",
                    .hook => if (heavy) break else "Damage",
                };
                grid.detail(x, line, label, value, grid.change(old orelse hit, hit), alpha);
                line += grid.detail_pitch;
            }
        } else if (item == .moth_lantern) {
            grid.detail(x, y + 122, "Light radius", item_facts.moth_light, hud.ivory, alpha);
        } else if (rules.Item.isShield(wielding.wielded(hand))) {
            if (wielding.canGuard())
                grid.detail(x, y + 122, "Actions", "Guard / Parry", hud.ivory, alpha)
            else
                hud.label(art.data, "Left blade takes priority", x, y + 122, 20, 0, gold);
        }
        for (item_facts.utility(item), 0..) |note, i| {
            hud.label(art.data, note, x, y + utility_top + utility_pitch * calc.number(i), hud.fitSize(art.data, note, 19, grid.details_width), 0, gold);
        }
    }
    if (item == .empty or item == current) return;
    for (hands, 0..) |entry, i| {
        if (i == s.slot or l.item(entry[0], entry[1]) != item or preview.item(entry[0], entry[1]) == item) continue;
        movesFrom(i, x, y + move_note, alpha);
        break;
    }
}

pub fn draw(s: State, font: rl.Font, g: *const game.Game, origin: V, right: f32, alpha: f32) void {
    const picking = if (s.pick != null) 1 - s.motion.crossing else s.motion.crossing;
    grid.divider(origin, right, alpha);
    if (picking < 1) s.drawSlots(font, g, origin, alpha * (1 - picking));
    if (picking > 0) s.drawChoices(g, origin, alpha * picking);
    const place = Place.at(s.slot);
    const held = if (s.pick) |i| choices(place, g).constSlice()[i] else heldAt(place, g);
    s.inspect(font, g, held, right, origin.y, alpha);
}

fn drawChoices(s: State, g: *const game.Game, origin: V, alpha: f32) void {
    const slot = if (s.pick != null) s.slot else s.last_pick.slot;
    const selected = s.pick orelse s.last_pick.index;
    const place = Place.at(slot);
    const offered = choices(place, g);
    const worn = heldAt(place, g);
    grid.emptyWells(origin, offered.len, alpha);
    for (offered.constSlice(), 0..) |held, i| {
        const b = grid.cell(origin, i);
        const focus = i == selected;
        const here = std.meta.eql(held, worn);
        grid.tile(b, focus, s.motion.flare, alpha);
        Emblem.draw(held, b.x + b.width / 2, b.y + 34, focus, alpha);
        if (here) grid.equippedMark(b, alpha);
        const wearer = if (here) slot else equippedAt(held, g) orelse continue;
        hud.center(art.data, slot_names[wearer], b.x + b.width / 2, b.y + b.height - 21, 15, 0, art.faded(if (here) hud.gild else hud.dim, alpha));
    }
}

fn equippedAt(held: Held, g: *const game.Game) ?usize {
    for (0..slot_count) |i| if (std.meta.eql(heldAt(.at(i), g), held)) return i;
    return null;
}

fn drawSlots(s: State, font: rl.Font, g: *const game.Game, origin: V, alpha: f32) void {
    const gold = art.faded(hud.gild, alpha);
    const dim = art.faded(hud.dim, alpha);
    const line = art.faded(hud.bronze, alpha);
    const disabled = art.faded(hud.dim, alpha * 0.42);
    for (0..slot_count) |i| {
        const b = cell(origin, i);
        const held = heldAt(.at(i), g);
        const title: ?[:0]const u8 = if (i < hands.len)
            (if (hands[i][1] != 0) null else switch (hands[i][0]) {
                .right => "Right hand",
                .left => "Left hand",
            })
        else if (i == hands.len) "Armor" else if (i == first_ring) "Rings" else if (i == first_belt) "Item belt" else null;
        if (title) |name| hud.label(font, name, b.x, b.y - heading_space, 21, 0, gold);
        const enabled = Place.at(i).enabled(&g.traveler.rings);
        const focus = enabled and i == s.slot;
        const center = b.x + b.width / 2;
        grid.tile(b, focus, s.motion.flare, if (enabled) alpha else alpha * 0.55);
        const mark = if (!enabled) disabled else if (focus) gold else line;
        if (held.vacant()) emptyMark(i, center, b.y + 28, mark) else Emblem.draw(held, center, b.y + 28, focus, alpha);
        if (held == .belt and held.belt != null) {
            const quantity = text_format.Format("{d}", .{u16});
            var buf: quantity.Buffer = undefined;
            hud.right(art.data, quantity.print(&buf, .{g.traveler.beltCount(held.belt.?)}), b.x + b.width - 6, b.y + 4, 15, 0, art.faded(hud.ivory, alpha));
            if (g.traveler.belt.index == i - first_belt) grid.equippedMark(b, alpha);
        }
        const label = if (i < hands.len or !held.vacant()) held.name() else slot_names[i];
        const size = hud.fitSize(art.data, label, 18, b.width - 2 * caption_inset);
        hud.center(art.data, label, center, b.y + 48 + (18 - size) / 2, size, 0, if (!enabled) disabled else if (focus) art.faded(hud.ivory, alpha) else dim);
    }
}

test "the belt picker moves a stack between slots and never offers unowned items" {
    const origin = V.init(0, 0);
    const away = V.init(-1, -1);
    var g = game.Game{};
    var s = State{ .slot = first_belt + 2 };
    try std.testing.expectEqual(1, choices(.at(s.slot), &g).len);
    try std.testing.expect(@import("game_hero.zig").acquire(&g.traveler, .one(.empty_flask)));
    try std.testing.expectEqual(2, choices(.at(s.slot), &g).len);
    _ = g.traveler.pouch.add(.murkberry, 2);
    _ = g.traveler.pouch.add(.cracked_fragment, 3);
    const confirm = controls.MenuInput{ .confirm = true };
    for ([_]usize{ 2, 4 }) |slot| {
        const target = cell(origin, first_belt + slot);
        s.update(&g, .{ .mouse_pressed = true }, .init(target.x + 5, target.y + 5), origin);
        const offered = choices(.at(s.slot), &g);
        const berry = indexOf(&offered, .{ .belt = .murkberry }).?;
        try std.testing.expectEqual(4, offered.len);
        s.pick = berry;
        s.update(&g, confirm, away, origin);
        try std.testing.expectEqual(slot, g.traveler.belt.slotOf(.murkberry).?);
        try std.testing.expect(g.traveler.belt.valid(g.traveler.pouch));
        try std.testing.expectEqual(2, g.traveler.beltCount(.murkberry));
    }
    s.update(&g, .{ .remove = true }, away, origin);
    try std.testing.expect(g.traveler.belt.slotOf(.murkberry) == null);
}

test "equipment can be inspected but no slot can change near a foe or under pursuit" {
    const away = V.init(-1, -1);
    var g = game.Game{};
    defer g.deinit();
    g.holdFoes(0);
    g.restoreCharacter(.everything);
    g.foes[0] = .spawn(.pib, .init(0, 0, 2));
    const before = g.character();
    for (0..slot_count) |i| {
        var s = State{ .slot = i };
        s.update(&g, .{ .confirm = true }, away, away);
        try std.testing.expect(s.pick == null);
        s.update(&g, .{ .remove = true }, away, away);
        try std.testing.expectEqualDeep(before, g.character());
    }
    g.foes[0].pos.z = 50;
    var s = State{ .slot = first_belt };
    s.update(&g, .{ .confirm = true }, away, away);
    try std.testing.expect(s.pick != null);
    g.foes[0].state = .chase;
    s.update(&g, .{ .confirm = true }, away, away);
    try std.testing.expect(s.pick == null);
    try std.testing.expectEqualDeep(before, g.character());
    g.foes[0].state = .returning;
    try std.testing.expect(!g.loadoutLocked());
    g.foes[0] = .spawn(.mimic, .init(0, 0, 2));
    try std.testing.expect(g.foes[0].disguised() and !g.loadoutLocked());
    g.foes[0].state = .chase;
    try std.testing.expect(g.loadoutLocked());
    g.foes[0] = .spawn(.corruptor, .init(0, 0, 50));
    g.foes[0].state = .windup;
    try std.testing.expect(!g.loadoutLocked());
}

test "equipment previews use the same damage as each attack" {
    var g = game.Game{};
    var l = rules.Loadout{};
    const s = State{ .slot = 0 };
    for ([_]bool{ false, true }) |heavy| {
        l.put(.right, 0, .mace);
        const strike = combat.strikeWeight(.mace, if (heavy) .heavy else .swing).?;
        try std.testing.expectEqual(g.traveler.stats.weaponDamage(.mace, strike.damage), s.damage(&g, l, heavy).?);
        l.put(.right, 0, .bow);
        const shot = if (heavy) combat.charged_shot else combat.quick_shot;
        try std.testing.expectEqual(g.traveler.stats.weaponDamage(.bow, shot.weight.damage), s.damage(&g, l, heavy).?);
        l.put(.right, 0, .flame_bow);
        const plain = g.traveler.stats.weaponDamage(.flame_bow, shot.weight.damage);
        try std.testing.expectEqual(plain + combat.flame_damage, s.damage(&g, l, heavy).?);
        g.traveler.ammo = .ice;
        try std.testing.expectEqual(plain, s.damage(&g, l, heavy).?);
        g.traveler.ammo = .normal;
        l.put(.right, 0, .staff);
        for (std.enums.values(rules.Spell)) |spell| {
            g.traveler.memorized = spell;
            const base = combat.spellTuning(spell).damage.of(.staff);
            try std.testing.expectEqual(g.traveler.stats.weaponDamage(.staff, base), s.damage(&g, l, heavy).?);
        }
    }
}

test "wax adds to light and heavy melee previews even when both hands are occupied" {
    var g = game.Game{};
    const s = State{ .slot = 0 };
    for ([_]rules.Item{ .mace, .poleaxe, .bow }) |item| {
        var l = rules.Loadout{};
        l.put(.right, 0, item);
        for ([_]rules.Item{ .empty, .moth_lantern }) |offhand| {
            l.put(.left, 0, offhand);
            for ([_]bool{ false, true }) |heavy| {
                g.traveler.buffs.wax = 0;
                const plain = s.damage(&g, l, heavy).?;
                g.traveler.buffs.wax = 1;
                const extra: f64 = if (item == .bow) 0 else @import("consumables.zig").wax_damage;
                try std.testing.expectEqual(plain + extra, s.damage(&g, l, heavy).?);
            }
        }
    }
}

test "off-hand damage comparisons reflect the heavy attack available on each loadout" {
    var g = game.Game{};
    var l = rules.Loadout{};
    const s = State{ .slot = 2 };
    l.put(.left, 0, .mace);
    try std.testing.expect(s.damage(&g, l, false) != null);
    try std.testing.expect(s.damage(&g, l, true) == null);
    l.put(.left, 1, .staff);
    l.select(.left, 1);
    try std.testing.expect(s.damage(&g, l, true) == null);
    l.select(.left, 0);
    l.put(.left, 0, .sword);
    try std.testing.expect(s.damage(&g, l, true) != null);
    l.put(.right, 1, .buckler);
    const buckler = State{ .slot = 1 };
    try std.testing.expect(!buckler.withWeapon(l).canGuard());
    try std.testing.expectEqual(rules.Item.sword, l.wielded(.right).?);
    l.put(.right, 0, .bow);
    try std.testing.expect(s.damage(&g, l, false) == null and s.damage(&g, l, true) == null);
    l.put(.left, 0, .buckler);
    try std.testing.expect(s.withWeapon(l).wielded(.left) == null);
    try std.testing.expect(!s.withWeapon(l).canGuard());
    l.put(.left, 0, .staff);
    try std.testing.expect(buckler.withWeapon(l).wielded(.right) == null);
}

test "hand pairs have a wider gap and headings clear the previous row" {
    const origin = V.init(0, 0);
    const gap = cell(origin, 1).x - cell(origin, 0).x - tile_width;
    try std.testing.expect(cell(origin, 2).x - cell(origin, 1).x - tile_width > 3 * gap);
    try std.testing.expectEqual(gap, cell(origin, 3).x - cell(origin, 2).x - tile_width);
    for ([_]usize{ hands.len, first_ring, first_belt }) |i| {
        const previous = cell(origin, i - 1);
        try std.testing.expect(cell(origin, i).y - heading_space - previous.y - previous.height >= 14);
    }
    try std.testing.expectEqualStrings("Ring I", slot_names[first_ring]);
    try std.testing.expectEqualStrings("Ring IV", slot_names[first_belt - 1]);
}

test "choosing a slot edits that weapon without switching hands" {
    var g = game.Game{};
    var s = State{};
    const origin = V.init(0, 0);
    const target = cell(origin, 1);
    s.update(&g, .{ .mouse_pressed = true }, .init(target.x + 5, target.y + 5), origin);
    try std.testing.expectEqual(s.itemIndex(&g, .bow), s.pick);
    s.pick = s.itemIndex(&g, .mace);
    s.update(&g, .{ .confirm = true }, origin, origin);
    const l = g.configuredLoadout();
    try std.testing.expectEqual(rules.Item.mace, l.right[1]);
    try std.testing.expectEqual(rules.Item.sword, l.wielded(.right).?);
    try std.testing.expectEqual(rules.Item.buckler, l.wielded(.left).?);
    g.traveler.gear_access = rules.GearAccess.unarmed.unlock(.wand);
    try std.testing.expectEqual(@as(?usize, 0), s.itemIndex(&g, .wand));
}

test "equipment capture indices follow the weapons offered for each hand" {
    const g = game.Game{};
    for (hands, 0..) |entry, i| {
        const s = State{ .slot = i };
        const items = choices(.{ .hand = i }, &g);
        try std.testing.expectEqual(entry[0] == .left, s.itemIndex(&g, .moth_lantern) != null);
        try std.testing.expectEqual(rules.Item.needlepoint, items.constSlice()[s.itemIndex(&g, .needlepoint).?].weapon);
    }
}

test "every slot is reachable with directions and has an independent click target" {
    const origin = V.init(0, 0);
    var visited = [_]bool{false} ** slot_count;
    visited[0] = true;
    for (0..slot_count) |i| {
        try std.testing.expect(visited[i]);
        const b = cell(origin, i);
        for (0..i) |j| try std.testing.expect(!rl.checkCollisionRecs(b, cell(origin, j)));
        inline for (controls.directions) |dir| {
            var input = controls.MenuInput{};
            @field(input, dir) = true;
            visited[move(i, input, &Rings.every_ring)] = true;
        }
    }
}

test "the picker opens on worn gear, and confirming that piece or pressing remove takes it off" {
    const origin = V.init(0, 0);
    const away = V.init(-1, -1);
    for ([_]bool{ false, true }) |from_picker| {
        for (0..hands.len) |slot| {
            var g = game.Game{};
            var s = State{ .slot = slot };
            const worn = heldAt(.at(slot), &g);
            if (from_picker) {
                s.update(&g, .{ .confirm = true }, away, origin);
                const offered = choices(.at(slot), &g);
                try std.testing.expectEqual(worn, offered.constSlice()[s.pick.?]);
                for (offered.constSlice()) |held| try std.testing.expect(!held.vacant());
                s.update(&g, .{ .confirm = true }, away, origin);
            } else s.update(&g, .{ .remove = true }, away, origin);
            try std.testing.expect(s.pick == null and heldAt(.at(slot), &g).vacant());
            for (0..hands.len) |other| if (other != slot) try std.testing.expect(!heldAt(.at(other), &g).vacant());
        }
    }
}

test "the picker and the slots cross over and a cancel midway turns back" {
    const away = V.init(-1, -1);
    var g = game.Game{};
    var s = State{};
    s.update(&g, .{ .confirm = true }, away, away);
    s.motion.advance(hud.ui_fade / 4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), s.motion.crossing, 0.001);
    s.cancel();
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), s.motion.crossing, 0.001);
    try std.testing.expectEqual(s.slot, s.last_pick.slot);
}

test "moving a single sword is staged and unarmed or cosmetic positions cannot edit equipment" {
    var g = game.Game{};
    g.traveler.loadout = .unarmed;
    g.traveler.gear_access = .unarmed;
    var s = State{};
    const confirm = controls.MenuInput{ .confirm = true };
    const away = V.init(-1, -1);
    s.update(&g, confirm, away, V.init(0, 0));
    try std.testing.expect(s.pick == null);
    g.traveler.gear_access = .sword;
    g.traveler.loadout.put(.left, 0, .sword);
    const before = g.configuredLoadout();
    s.update(&g, confirm, away, V.init(0, 0));
    try std.testing.expectEqual(before, g.configuredLoadout());
    s.update(&g, confirm, away, V.init(0, 0));
    try std.testing.expectEqual(rules.Item.empty, g.configuredLoadout().left[0]);
    try std.testing.expectEqual(rules.Item.sword, g.configuredLoadout().right[0]);
    for (hands.len..first_belt) |i| {
        s.slot = i;
        s.update(&g, confirm, away, V.init(0, 0));
        try std.testing.expect(s.pick == null);
    }
}

test "found armor goes on and comes off through its own slot, and the preview matches the result" {
    const confirm = controls.MenuInput{ .confirm = true };
    const away = V.init(-1, -1);
    var g = game.Game{};
    g.traveler.outfit = .every_piece;
    for (std.enums.values(armor.Piece)) |piece| {
        const slot = std.mem.indexOfScalar(armor.Slot, armor_slots, piece.slot()).? + hands.len;
        const place = Place.at(slot);
        for ([_]?armor.Piece{ piece, null }) |goal| {
            var s = State{ .slot = slot };
            const before = g.traveler.outfit.rating();
            s.update(&g, confirm, away, V.init(0, 0));
            const offered = choices(place, &g);
            const worn = heldAt(place, &g);
            if (!worn.vacant()) try std.testing.expectEqual(worn, offered.constSlice()[s.pick.?]);
            for (offered.constSlice()) |held| if (held.armor) |other| try std.testing.expectEqual(piece.slot(), other.slot());
            s.pick = for (offered.constSlice(), 0..) |held, i| {
                if (held.armor == goal or goal == null and std.meta.eql(held, worn)) break i;
            } else unreachable;
            const promised = totalArmor(place, &g, .{ .armor = goal });
            s.update(&g, confirm, away, V.init(0, 0));
            try std.testing.expect(s.pick == null);
            try std.testing.expectEqual(goal, g.traveler.outfit.at(piece.slot()));
            try std.testing.expectEqual([2]u16{ before, g.traveler.outfit.rating() }, promised);
        }
        g.traveler.outfit.wear(piece.slot(), piece);
    }
    try std.testing.expectEqual(rules.Loadout{}, g.configuredLoadout());
}

test "equipment skips locked ring slots from armor and belt and ignores their clicks" {
    const origin = V.init(0, 0);
    const away = V.init(-1, -1);
    var g = game.Game{};
    g.traveler.rings.collect(.copper_band);
    var s = State{ .slot = first_ring - 1 };
    s.update(&g, .{ .down = true }, away, origin);
    try std.testing.expectEqual(first_ring, s.slot);
    s.update(&g, .{ .right = true }, away, origin);
    try std.testing.expectEqual(first_ring, s.slot);
    for (first_ring + 1..first_belt) |i| {
        try std.testing.expectEqual(0, choices(.at(i), &g).len);
        const b = cell(origin, i);
        s.update(&g, .{ .mouse_moved = true, .mouse_pressed = true }, .init(b.x + 5, b.y + 5), origin);
        try std.testing.expect(s.slot == first_ring and s.pick == null);
    }
    s.update(&g, .{ .down = true }, away, origin);
    try std.testing.expectEqual(first_belt, s.slot);
    s.slot = slot_count - 1;
    s.update(&g, .{ .up = true }, away, origin);
    try std.testing.expectEqual(first_ring, s.slot);
    s.update(&g, .{ .confirm = true }, away, origin);
    s.update(&g, .{ .confirm = true }, away, origin);
    try std.testing.expectEqual(Ring.copper_band, g.traveler.rings.worn[0].?);
    g.traveler.rings.unlocked = 2;
    s.update(&g, .{ .right = true }, away, origin);
    try std.testing.expectEqual(first_ring + 1, s.slot);
    s.update(&g, .{ .right = true }, away, origin);
    try std.testing.expectEqual(first_ring + 1, s.slot);
}

test "found rings move between open slots without doubling and the preview matches the hero" {
    const confirm = controls.MenuInput{ .confirm = true };
    const away = V.init(-1, -1);
    var g = game.Game{};
    g.traveler.rings = .every_ring;
    for (std.enums.values(Ring)) |ring| for (first_ring..first_belt) |slot| {
        const place = Place.at(slot);
        var s = State{ .slot = slot };
        s.update(&g, confirm, away, V.init(0, 0));
        const offered = choices(place, &g);
        try std.testing.expectEqual(std.enums.values(Ring).len, offered.len);
        s.pick = indexOf(&offered, .{ .ring = ring }).?;
        _, const promised = ringStats(place, &g, .{ .ring = ring });
        s.update(&g, confirm, away, V.init(0, 0));
        try std.testing.expectEqual(promised, g.traveler.stats);
        try std.testing.expectEqual(ring, g.traveler.rings.worn[slot - first_ring].?);
        try std.testing.expect(g.traveler.rings.valid());
        try std.testing.expectEqual(slot, equippedAt(.{ .ring = ring }, &g).?);
    };
    for (first_ring..first_belt) |slot| {
        var s = State{ .slot = slot };
        s.update(&g, .{ .remove = true }, away, V.init(0, 0));
    }
    try std.testing.expectEqual(combat.Stats{}, g.traveler.stats);
}

const Emblem = struct {
    x: f32,
    y: f32,

    fn point(e: Emblem, across: f32, along: f32) V {
        return .init(e.x + (across + along) * 0.7071, e.y + (across - along) * 0.7071);
    }

    fn stroke(e: Emblem, path: []const [2]f32, width: f32, color: rl.Color) void {
        for (path[1..], path[0 .. path.len - 1]) |a, b| rl.drawLineEx(e.point(a[0], a[1]), e.point(b[0], b[1]), width, color);
    }

    fn draw(held: Held, x: f32, y: f32, focused: bool, alpha: f32) void {
        switch (held) {
            .weapon => |item| weapon(item, x, y, focused, alpha),
            .armor => |piece| cloth(piece.?, x, y, focused, alpha),
            .belt => |entry| @import("hud_equipment.zig").beltIcon(entry.?, x, y, 38, 1, alpha),
            .ring => |ring| band(ring.?, x, y, focused, alpha),
        }
    }

    fn band(ring: Ring, x: f32, y: f32, focused: bool, alpha: f32) void {
        const metal = art.faded(if (focused) hud.ivory else hud.gild, alpha);
        const trim = art.faded(if (focused) hud.gild else hud.bronze, alpha);
        const hoop = V.init(x, y + 6);
        const crest = V.init(x, y - 11);
        const color = struct {
            fn of(hex: u24, opacity: f32) rl.Color {
                return art.faded(@import("wardrobe.zig").hexColor(hex, 255), opacity);
            }
        }.of;
        switch (ring) {
            .copper_band => {
                const middle = V.init(x, y);
                rl.drawRing(middle, 12, 19, 0, 360, 32, color(0xc4763f, alpha));
                rl.drawRing(middle, 17, 19, 0, 360, 32, color(0xe8a469, alpha));
                rl.drawRing(middle, 11, 13, 0, 360, 32, color(0x8a4a2b, alpha));
            },
            .mourners_ring => {
                rl.drawRing(hoop, 11, 14, 150, 390, 28, metal);
                rl.drawEllipse(@intFromFloat(crest.x), @intFromFloat(crest.y), 9, 11, trim);
                rl.drawEllipse(@intFromFloat(crest.x), @intFromFloat(crest.y), 6, 8, color(0x6a5a9c, alpha));
                sew(crest.x, crest.y, &.{ .{ 1, -8 }, .{ -2, -2 }, .{ 2, 2 }, .{ -1, 8 } }, 1.5, color(0xc9bdea, alpha));
            },
            else => rl.drawRing(hoop, 11, 14, 0, 360, 28, metal),
        }
        switch (ring) {
            .copper_band, .mourners_ring => {},
            .runners_ring => for ([_]f32{ -9, -1, 7 }) |left| {
                sew(crest.x + left, crest.y, &.{ .{ -3, -7 }, .{ 4, 0 }, .{ -3, 7 } }, 3, if (left == 7) metal else trim);
            },
            .clouded_glass_ring => {
                rl.drawCircleV(crest, 10, trim);
                rl.drawCircleV(crest, 8, color(0x9fc4d4, alpha));
                rl.drawCircleV(.init(crest.x - 2, crest.y + 2), 4, color(0xdbe9ee, alpha));
                rl.drawCircleV(.init(crest.x + 3, crest.y + 3), 3, color(0xdbe9ee, alpha));
            },
            .moss_ring => for ([_]V{ .init(-8, 2), .init(8, 2), .init(0, -3) }, [_]u24{ 0x5f8a45, 0x5f8a45, 0x8fb862 }) |at, green| {
                rl.drawPoly(crest.add(at), 6, 7, 30, color(green, alpha));
            },
            .clotted_ring => {
                rl.drawCircleV(.init(crest.x, crest.y + 2), 8, color(0x9c2f35, alpha));
                rl.drawTriangle(.init(crest.x, crest.y - 13), .init(crest.x - 7, crest.y - 1), .init(crest.x + 7, crest.y - 1), color(0x9c2f35, alpha));
                rl.drawCircleV(.init(crest.x, crest.y + 3), 4, color(0xd0565a, alpha));
            },
            .pewter_knot => for ([_]f32{ -7, 7, 0 }) |side| {
                const loop = V.init(crest.x + side, if (side == 0) crest.y - 5 else crest.y + 2);
                rl.drawRing(loop, 4.5, 7.5, 0, 360, 20, color(if (side == 0) 0xc3cbd0 else 0x8e989f, alpha));
            },
            .magpie_ring => {
                rl.drawPoly(.init(crest.x - 7, crest.y), 4, 9, 0, color(0xdfe6ea, alpha));
                rl.drawPoly(.init(crest.x + 7, crest.y + 1), 5, 7, 18, color(0x4f7fc0, alpha));
            },
            .duelists_ring => for ([_]f32{ -1, 1 }) |side| {
                sew(crest.x, crest.y, &.{ .{ -10 * side, -10 }, .{ 9 * side, 8 } }, 3, metal);
                sew(crest.x, crest.y, &.{ .{ 3 * side, 8 }, .{ 9 * side, 2 } }, 2.5, trim);
            },
        }
    }

    fn sew(x: f32, y: f32, path: []const [2]f32, width: f32, color: rl.Color) void {
        for (path[1..], path[0 .. path.len - 1]) |a, b| rl.drawLineEx(.init(x + a[0], y + a[1]), .init(x + b[0], y + b[1]), width, color);
    }

    fn cloth(piece: armor.Piece, x: f32, y: f32, focused: bool, alpha: f32) void {
        const metal = art.faded(if (focused) hud.ivory else hud.gild, alpha);
        const trim = art.faded(if (focused) hud.gild else hud.bronze, alpha);
        switch (piece) {
            .sporetenders_hood => {
                sew(x, y, &.{ .{ -20, 11 }, .{ -15, -10 }, .{ 0, -21 }, .{ 16, -8 }, .{ 20, 12 }, .{ 0, 19 }, .{ -20, 11 } }, 3, metal);
                sew(x, y, &.{ .{ -13, 8 }, .{ -8, -5 }, .{ 0, -9 }, .{ 8, -5 }, .{ 13, 8 }, .{ 0, 15 }, .{ -13, 8 } }, 3, trim);
                for ([_]f32{ -1, 1 }) |side| rl.drawPoly(.init(x + side * 11, y - 9), 6, 3, 0, trim);
            },
            .patched_cap => {
                sew(x, y, &.{ .{ -18, 9 }, .{ -17, -3 }, .{ -11, -12 }, .{ -1, -17 }, .{ 10, -13 }, .{ 17, -3 }, .{ 18, 9 } }, 3, metal);
                sew(x, y, &.{ .{ -23, 13 }, .{ -18, 9 }, .{ 18, 9 }, .{ 24, 14 }, .{ -23, 13 } }, 3, metal);
                sew(x, y, &.{ .{ 1, -8 }, .{ 10, -6 }, .{ 8, 3 }, .{ -1, 1 }, .{ 1, -8 } }, 2, trim);
                for ([_][4]f32{ .{ 5, -10, 5, -5 }, .{ 11, -2, 6, -2 }, .{ 3, 4, 4, 0 }, .{ -3, -4, 2, -3 } }) |stitch| {
                    sew(x, y, &.{ .{ stitch[0], stitch[1] }, .{ stitch[2], stitch[3] } }, 2, trim);
                }
            },
            .padded_vest => {
                sew(x, y, &.{ .{ -8, -18 }, .{ -15, -16 }, .{ -13, -5 }, .{ -16, 1 }, .{ -15, 17 }, .{ 15, 17 }, .{ 16, 1 }, .{ 13, -5 }, .{ 15, -16 }, .{ 8, -18 }, .{ 0, -7 }, .{ -8, -18 } }, 3, metal);
                sew(x, y, &.{ .{ 0, -7 }, .{ 0, 17 } }, 2, metal);
                for ([_]f32{ -1, 1 }) |side| for ([_]f32{ -3, 4, 11 }) |row| {
                    sew(x, y, &.{ .{ 3 * side, row + 2 }, .{ 12 * side, row } }, 2, trim);
                };
            },
            .worn_boots => for ([_]f32{ -13, 7 }) |left| {
                sew(x + left, y, &.{ .{ -6, -15 }, .{ 5, -16 }, .{ 4, 4 }, .{ 13, 9 }, .{ 13, 14 }, .{ -7, 14 }, .{ -6, -15 } }, 3, metal);
                sew(x + left, y, &.{ .{ -5, -9 }, .{ 4, -10 } }, 2, trim);
                sew(x + left, y, &.{ .{ -1, 0 }, .{ 4, 1 } }, 2, trim);
            },
        }
    }

    fn weapon(item: rules.Item, x: f32, y: f32, focused: bool, alpha: f32) void {
        const e = Emblem{ .x = x, .y = y };
        const metal = art.faded(if (focused) hud.ivory else hud.gild, alpha);
        const trim = art.faded(if (focused) hud.gild else hud.bronze, alpha);
        const stone = art.faded(.init(129, 190, 186, 255), alpha);
        const core = V.init(x, y);
        switch (item) {
            .empty => unreachable,
            .needlepoint => {
                e.stroke(&.{ .{ -9, 3 }, .{ 0, -8 }, .{ 18, -18 }, .{ 8, 0 }, .{ -3, 9 }, .{ -9, 3 } }, 3, metal);
                e.stroke(&.{ .{ -15, -3 }, .{ 3, 15 } }, 4, trim);
                e.stroke(&.{ .{ -18, 18 }, .{ -6, 6 } }, 5, trim);
            },
            .mirror_shield => {
                rl.drawRing(core, 18, 22, 0, 360, 12, metal);
                rl.drawPoly(core, 12, 16, 0, stone);
                rl.drawPoly(core, 4, 8, 0, trim);
            },
            .moth_lantern => {
                rl.drawRing(e.point(0, -16), 5, 8, 0, 360, 12, metal);
                rl.drawPoly(core, 6, 15, 0, stone);
                for ([_]f32{ -1, 1 }) |sign| {
                    e.stroke(&.{ .{ -17, 12 * sign }, .{ 0, 18 * sign }, .{ 17, 12 * sign } }, 4, metal);
                    e.stroke(&.{ .{ 10 * sign, -13 }, .{ 10 * sign, 13 } }, 3, trim);
                }
            },
            .buckler => {
                rl.drawRing(core, 18, 21, 0, 360, 32, metal);
                rl.drawRing(core, 14, 15, 0, 360, 32, trim);
                for ([_]f32{ -1, 1 }) |sign| {
                    rl.drawLineEx(core, e.point(13 * sign, 0), 2, trim);
                    rl.drawLineEx(core, e.point(0, 13 * sign), 2, trim);
                    for ([_]f32{ -1, 1 }) |side| rl.drawPoly(e.point(8 * sign, 8 * side), 4, 2, 0, metal);
                }
                rl.drawPoly(core, 8, 7, 0, metal);
                rl.drawPoly(core, 4, 4, 0, trim);
            },
            .bow, .flame_bow, .black_widow => {
                e.stroke(&.{ .{ -24, -8 }, .{ 0, -15 }, .{ 24, -8 } }, 1.5, trim);
                for ([_]f32{ -1, 1 }) |sign| {
                    e.stroke(&.{ .{ 0, 7 }, .{ 10 * sign, 9 }, .{ 17 * sign, 6 }, .{ 22 * sign, -5 }, .{ 26 * sign, -8 } }, 3, metal);
                }
                rl.drawLineEx(e.point(0, -21), e.point(0, 19), 2, metal);
                e.stroke(&.{ .{ -5, 14 }, .{ 0, 21 }, .{ 5, 14 } }, 3, metal);
                e.stroke(&.{ .{ -4, -21 }, .{ 0, -16 }, .{ 4, -21 } }, 2, trim);
                if (item != .bow) {
                    const color: rl.Color = if (item == .flame_bow) .init(247, 118, 42, 255) else .init(176, 121, 209, 255);
                    rl.drawPoly(core, if (item == .flame_bow) 3 else 6, 8, -90, art.faded(color, alpha));
                }
            },
            .hookshot, .barbed_hookshot => {
                if (item == .barbed_hookshot) {
                    e.stroke(&.{ .{ -10, 0 }, .{ 0, 11 }, .{ 10, 0 } }, 4, art.faded(.init(212, 76, 64, 255), alpha));
                }
                e.stroke(&.{ .{ 0, -25 }, .{ 0, 9 } }, 4, trim);
                e.stroke(&.{ .{ 0, -12 }, .{ 0, 3 } }, 7, metal);
                rl.drawRing(e.point(-6, -8), 4, 7, 0, 360, 20, trim);
                e.stroke(&.{ .{ 0, 9 }, .{ 0, 25 } }, 3, metal);
                for ([_]f32{ -1, 1 }) |side| e.stroke(&.{ .{ 0, 26 }, .{ 7 * side, 19 }, .{ 10 * side, 11 } }, 3, metal);
            },
            inline .sword, .spear, .staff, .wand, .poleaxe, .mace => |shafted| {
                const grip: f32 = if (shafted == .sword) -10 else 11;
                rl.drawLineEx(e.point(0, -25), e.point(0, grip), 4, trim);
                rl.drawLineEx(e.point(0, -23), e.point(0, -14), 3, metal);
                rl.drawPoly(e.point(0, -26), 4, 3, 0, metal);
                switch (shafted) {
                    .sword, .spear => {
                        const sword = item == .sword;
                        const base: f32 = if (sword) -10 else 9;
                        const shoulder: f32 = if (sword) 18 else 14;
                        for ([_]f32{ -1, 1 }) |side| {
                            e.stroke(&.{ .{ 0, base }, .{ 3 * side, base + 3 }, .{ 4 * side, shoulder }, .{ 0, 27 } }, 3, metal);
                        }
                        if (sword) e.stroke(&.{ .{ -11, -7 }, .{ -8, -11 }, .{ 8, -11 }, .{ 11, -7 } }, 3, metal);
                        rl.drawPoly(e.point(0, base), 4, 4, 0, trim);
                    },
                    .staff, .wand => {
                        const staff = item == .staff;
                        const gem = e.point(0, 18);
                        if (staff) rl.drawRing(gem, 8, 10, 0, 360, 24, metal);
                        e.stroke(&.{ .{ -6, 15 }, .{ 0, 9 }, .{ 6, 15 } }, 3, metal);
                        rl.drawPoly(gem, 4, 5, 0, stone);
                        rl.drawPoly(e.point(0, 28), 4, 2.5, 0, metal);
                        rl.drawLineEx(e.point(0, 2), e.point(0, 6), 6, metal);
                    },
                    .poleaxe => {
                        e.stroke(&.{ .{ 0, 4 }, .{ 0, 27 } }, 3, metal);
                        e.stroke(&.{ .{ -8, 14 }, .{ 11, 14 } }, 6, trim);
                        e.stroke(&.{ .{ 9, 24 }, .{ 13, 16 }, .{ 13, 10 }, .{ 9, 4 } }, 5, metal);
                        rl.drawPoly(e.point(-7, 14), 4, 5, 0, metal);
                    },
                    .mace => {
                        rl.drawLineEx(e.point(0, 5), e.point(0, 26), 4, metal);
                        for ([_]f32{ -1, 1 }) |side| {
                            e.stroke(&.{ .{ 0, 6 }, .{ 8 * side, 12 }, .{ 9 * side, 20 }, .{ 0, 24 } }, 4, metal);
                        }
                    },
                    else => @compileError("no emblem head for " ++ @tagName(shafted)),
                }
            },
        }
    }
};

fn emptyMark(index: usize, x: f32, y: f32, color: rl.Color) void {
    switch (Place.at(index)) {
        .belt => hud.center(art.data, "+", x, y - 16, 30, 0, color),
        .hand => |i| hud.center(art.data, hand_numbers[i], x, y - 16, 30, 0, color),
        .armor => |slot| Emblem.sew(x, y, outlines.get(slot), 2, color),
        .ring => {
            rl.drawRing(.init(x, y + 4), 12, 15, 0, 360, 20, color);
            rl.drawPoly(.init(x, y - 12), 4, 6, 0, color);
        },
    }
}

test "choosing, wearing and removing gear each sound once and locked slots refuse" {
    var g = game.Game{};
    defer g.deinit();
    g.restoreCharacter(.everything);
    const Ear = struct {
        const away = V.init(-1, -1);
        fn on(s: *State, world: *game.Game, input: controls.MenuInput) ?sounds.Cue {
            _ = sounds.takeLatest();
            s.update(world, input, away, away);
            return sounds.takeLatest();
        }
    };
    var s = State{};
    const weapon = heldAt(Place.at(0), &g);
    try std.testing.expectEqual(.menu_confirm, Ear.on(&s, &g, .{ .confirm = true }));
    s.pick = for (choices(Place.at(0), &g).constSlice(), 0..) |choice, i| {
        if (!std.meta.eql(choice, weapon)) break i;
    } else unreachable;
    try std.testing.expectEqual(.equip_item, Ear.on(&s, &g, .{ .confirm = true }));
    try std.testing.expectEqual(.remove_item, Ear.on(&s, &g, .{ .remove = true }));
    try std.testing.expectEqual(.menu_move, Ear.on(&s, &g, .{ .down = true }));
    g.holdFoes(0);
    g.foes[0] = .spawn(.pib, g.pos);
    try std.testing.expectEqual(.menu_denied, Ear.on(&s, &g, .{ .confirm = true }));
}
