const std = @import("std");
const text_format = @import("text_format.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const rules = @import("progression.zig");
const combat = @import("hero_action.zig");
const controls = @import("controls.zig");
const hud = @import("hud.zig");
const art = @import("hud_art.zig");
const Icon = @import("prompt_text.zig").Icon;
const R = rl.Rectangle;
const V = rl.Vector2;
const State = @This();
const hands = rules.Loadout.slots;
const columns = hands.len;
const Armor = struct { name: [:0]const u8, outline: []const [2]f32 };
const armor = [_]Armor{
    .{ .name = "Head", .outline = &.{ .{ -14, 15 }, .{ -14, -8 }, .{ -7, -15 }, .{ 7, -15 }, .{ 14, -8 }, .{ 14, 15 }, .{ 6, 12 }, .{ 6, 2 }, .{ 0, 5 }, .{ -6, 2 }, .{ -6, 12 }, .{ -14, 15 } } },
    .{ .name = "Chest", .outline = &.{ .{ -8, -16 }, .{ 0, -9 }, .{ 8, -16 }, .{ 18, -10 }, .{ 11, 1 }, .{ 11, 14 }, .{ 0, 17 }, .{ -11, 14 }, .{ -11, 1 }, .{ -18, -10 }, .{ -8, -16 } } },
    .{ .name = "Boots", .outline = &.{ .{ -10, -15 }, .{ 6, -15 }, .{ 3, 5 }, .{ 14, 10 }, .{ 14, 15 }, .{ -10, 15 }, .{ -10, -15 }, .{ -10, -9 }, .{ 5, -9 } } },
};
const first_ring = hands.len + armor.len;
const rings = [_][:0]const u8{ "Ring I", "Ring II", "Ring III", "Ring IV" };
const slot_count = first_ring + rings.len;
const tile_width = 93;
const tile_height = 78;
const column_pitch = 112;
const hand_pitch = 102;
const row_pitch = 130;
const heading_space = 29;
const grid_height = gridIndex(slot_count - 1, false) / columns * row_pitch + heading_space + tile_height;
const grid_width = (columns - 1) * column_pitch + tile_width;
pub const details_width: f32 = 278;
const Items = std.BoundedArray(rules.Item, std.enums.values(rules.Item).len);

slot: usize = 0,
pick: ?usize = null,

fn inventory(access: rules.GearAccess) Items {
    var list = Items{};
    for (std.enums.values(rules.Item)) |item| if (access.allows(item)) {
        list.appendAssumeCapacity(item);
    };
    return list;
}

pub fn itemIndex(access: rules.GearAccess, item: rules.Item) ?usize {
    const items = inventory(access);
    return std.mem.indexOfScalar(rules.Item, items.constSlice(), item);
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
    for (armor, hands.len..) |piece, i| result[i] = piece.name;
    for (rings, first_ring..) |name, i| result[i] = name;
    break :names result;
};

fn gridIndex(index: usize, picking: bool) usize {
    if (picking or index < first_ring) return index;
    return ((first_ring + columns - 1) / columns) * columns + (index - first_ring);
}

fn cell(origin: V, index: usize, picking: bool) R {
    const grid = gridIndex(index, picking);
    const x: f32 = @floatFromInt(grid % columns);
    const y: f32 = @floatFromInt(grid / columns);
    const offset = if (!picking and index < hands.len)
        (if (hands[index][0] == .right) x * hand_pitch else grid_width - tile_width - (columns - 1 - x) * hand_pitch)
    else
        x * column_pitch;
    return .init(origin.x + offset, origin.y + y * row_pitch + heading_space, tile_width, tile_height);
}

const Grid = struct {
    origin: V,
    picking: bool,

    fn at(g: Grid, index: usize) R {
        return cell(g.origin, index, g.picking);
    }
};

fn move(index: usize, count: usize, picking: bool, input: controls.MenuInput) usize {
    const dx = (controls.Axis{ .minus = input.left, .plus = input.right }).step();
    const dy = (controls.Axis{ .minus = input.up, .plus = input.down }).step();
    const here = gridIndex(index, picking);
    const x: i32 = @intCast(here % columns);
    const y: i32 = @intCast(here / columns);
    const target = if (dy != 0) y + dy else y;
    var best = index;
    var distance: u32 = columns;
    for (0..count) |i| {
        const at = gridIndex(i, picking);
        if (at / columns != target) continue;
        const delta = @abs(@as(i32, @intCast(at % columns)) - (if (dy != 0) x else x + dx));
        if (delta < distance) {
            best = i;
            distance = delta;
        }
    }
    return best;
}

pub fn update(s: *State, g: *game.Game, input: controls.MenuInput, mouse: V, origin: V) void {
    var l = g.configuredLoadout();
    const access = g.traveler.gear_access;
    const items = inventory(access);
    const picking = s.pick != null;
    const count = if (picking) items.len else slot_count;
    var index = move(s.pick orelse s.slot, count, picking, input);
    var clicked = false;
    if (input.mouse_pressed or input.mouse_moved) if (hud.pointedRow(mouse, count, Grid{ .origin = origin, .picking = picking }, Grid.at)) |i| {
        index = i;
        clicked = input.mouse_pressed;
    };
    if (picking) s.pick = index else s.slot = index;
    if (!(clicked or input.confirm) or s.slot >= hands.len or access == .unarmed) return;
    const hand, const id = hands[s.slot];
    const current = l.item(hand, id);
    if (s.pick) |i| {
        const item = items.constSlice()[i];
        if (item != current) {
            l.equip(hand, id, access, item);
            g.editLoadout(l);
        }
        s.pick = null;
    } else s.pick = if (current == .empty) 0 else itemIndex(access, current).?;
}

pub fn commands(s: State, row: *hud.CommandRow, g: *const game.Game) void {
    row.action(if (row.pad) Icon.dpad.text() else Icon.arrows.text(), if (s.pick != null) "Choose item" else "Select slot");
    if (s.slot >= hands.len or g.traveler.gear_access == .unarmed) return;
    const l = g.configuredLoadout();
    const hand, const id = hands[s.slot];
    if (s.pick) |i| {
        const items = inventory(g.traveler.gear_access);
        const item = items.constSlice()[i];
        row.bind(controls.bindings.confirm, if (item == l.item(hand, id)) "Keep" else if (item == .empty) "Remove" else "Equip");
    } else row.bind(controls.bindings.confirm, "Change");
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
        combat.spellTuning(g.traveler.memorized orelse return null, heavy).damage.of(item);
    return g.traveler.stats.weaponDamage(item, base);
}

const detail_pitch: f32 = 35;

fn detail(x: f32, y: f32, label: [:0]const u8, value: [:0]const u8, alpha: f32) void {
    hud.label(art.data, label, x, y, 20, 0, art.faded(hud.dim, alpha));
    hud.right(art.data, value, x + details_width, y, 20, 0, art.faded(hud.ivory, alpha));
    hud.rule(x, y + 29, x + details_width, art.faded(hud.bronze, 0.45 * alpha));
}

fn displayDamage(value: f64) f64 {
    return @round(value * 10) / 10;
}

fn inspect(s: State, font: rl.Font, g: *const game.Game, item: rules.Item, x: f32, y: f32, alpha: f32) void {
    const l = g.configuredLoadout();
    const gold = art.faded(hud.gild, alpha);
    const dim = art.faded(hud.dim, alpha);
    hud.label(font, slot_names[s.slot], x, y, 23, 0, gold);
    if (s.pick != null) hud.right(art.data, "Preview", x + details_width, y, 19, 0, dim);
    hud.label(font, item.name(), x, y + 38, 36, 0, art.faded(hud.ivory, alpha));
    if (s.slot >= hands.len or g.traveler.gear_access == .unarmed) {
        hud.label(art.data, if (s.slot >= hands.len) "No items for this slot" else "No weapons found", x, y + 96, 20, 0, dim);
        return;
    }
    const hand, const id = hands[s.slot];
    const current = l.item(hand, id);
    var preview = l;
    preview.equip(hand, id, g.traveler.gear_access, item);
    const wielding = s.withWeapon(preview);
    if (item != .empty) {
        detail(x, y + 87, "Grip", if (item.twoHanded()) "Two-handed" else "One-handed", alpha);
        if (item.attack()) |attack| {
            detail(x, y + 122, "Scaling", attack.scaling.name(), alpha);
            var line = y + 157;
            const arrows_text = text_format.Format("{d}", .{u8});
            var arrows: arrows_text.Buffer = undefined;
            const extra: ?struct { [:0]const u8, [:0]const u8 } = switch (attack.kind) {
                .spell => .{ "Spell", if (g.traveler.memorized) |spell| spell.name() else "None" },
                .bow => .{ "Arrows", arrows_text.print(&arrows, .{g.traveler.arrows}) },
                .melee, .hook => null,
            };
            if (extra) |row| {
                detail(x, line, row[0], row[1], alpha);
                line += detail_pitch;
            }
            for ([_]bool{ false, true }) |heavy| {
                const hit = displayDamage(s.damage(g, preview, heavy) orelse break);
                const old = if (s.damage(g, l, heavy)) |prior| displayDamage(prior) else null;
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
                detail(x, line, label, value, alpha);
                line += detail_pitch;
            }
        } else if (wielding.wielded(hand) == .buckler) {
            if (wielding.canGuard())
                detail(x, y + 122, "Actions", "Guard / Parry", alpha)
            else
                hud.label(art.data, "Left sword takes priority", x, y + 122, 20, 0, gold);
        }
    }
    if (s.pick != null) {
        const current_text = text_format.Format("Current   {s}", .{text_format.longest(rules.Item, rules.Item.name)});
        var buf: current_text.Buffer = undefined;
        const change = current_text.print(&buf, .{current.name()});
        hud.label(art.data, change, x, y + 264, 19, 0, dim);
    }
    if (item == .empty or item == current) return;
    for (hands, 0..) |entry, i| {
        if (i == s.slot or l.item(entry[0], entry[1]) != item or preview.item(entry[0], entry[1]) == item) continue;
        const move_text = text_format.Format("Moves from {s}", .{text_format.longestOf(slot_names)});
        var buf: move_text.Buffer = undefined;
        const note = move_text.print(&buf, .{slot_names[i]});
        hud.label(art.data, note, x, y + 291, 19, 0, gold);
        break;
    }
}

pub fn draw(s: State, font: rl.Font, g: *const game.Game, origin: V, right: f32, alpha: f32) void {
    const l = g.configuredLoadout();
    const items = inventory(g.traveler.gear_access);
    const picking = s.pick != null;
    const count = if (picking) items.len else slot_count;
    const selected = s.pick orelse s.slot;
    const gold = art.faded(hud.gild, alpha);
    const dim = art.faded(hud.dim, alpha);
    const line = art.faded(hud.bronze, alpha);
    hud.rect(@round((origin.x + grid_width + right) / 2), origin.y, 1, grid_height, line);
    for (0..count) |i| {
        const b = cell(origin, i, picking);
        const item = if (picking) items.constSlice()[i] else if (i < hands.len) l.item(hands[i][0], hands[i][1]) else .empty;
        if (selected == i) s.inspect(font, g, item, right, origin.y, alpha);
        if (picking and i == 0) {
            hud.label(font, "Choose item", b.x, b.y - heading_space, 21, 0, gold);
        } else if (!picking) {
            const title: ?[:0]const u8 = if (i < hands.len)
                (if (hands[i][1] != 0) null else switch (hands[i][0]) {
                    .right => "Right hand",
                    .left => "Left hand",
                })
            else if (i == hands.len) "Armor" else if (i == first_ring) "Rings" else null;
            if (title) |name| hud.label(font, name, b.x, b.y - heading_space, 21, 0, gold);
        }
        const focus = i == selected;
        const center = b.x + b.width / 2;
        const fill = if (focus) rl.Color.init(83, 64, 39, 225) else rl.Color.init(13, 17, 22, 175);
        rl.drawRectangleRec(b, art.faded(fill, alpha));
        hud.panelBorder(b, art.faded(.white, if (focus) alpha else alpha * 0.45).a);
        if (item != .empty) {
            Emblem.draw(item, center, b.y + 28, focus, alpha);
        } else if (picking) {
            hud.rect(center - 11, b.y + 28, 22, 2, dim);
        } else emptyMark(i, center, b.y + 28, if (focus) gold else line);
        const label = if (picking) (if (item == .empty and l.item(hands[s.slot][0], hands[s.slot][1]) != .empty) "Remove" else item.name()) else if (i < hands.len) item.name() else slot_names[i];
        hud.center(art.data, label, center, b.y + 53, 18, 0, if (focus) art.faded(hud.ivory, alpha) else dim);
        const equipped = picking and l.item(hands[s.slot][0], hands[s.slot][1]) == item;
        if (equipped) rl.drawPoly(.init(b.x + 12, b.y + 12), 4, 4, 0, gold);
    }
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
        l.put(.right, 0, .staff);
        for (std.enums.values(rules.Spell)) |spell| {
            g.traveler.memorized = spell;
            const base = combat.spellTuning(spell, heavy).damage.of(.staff);
            try std.testing.expectEqual(g.traveler.stats.weaponDamage(.staff, base), s.damage(&g, l, heavy).?);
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
    const grid = Grid{ .origin = V.init(0, 0), .picking = false };
    const gap = grid.at(1).x - grid.at(0).x - tile_width;
    try std.testing.expect(grid.at(2).x - grid.at(1).x - tile_width > 3 * gap);
    try std.testing.expectEqual(gap, grid.at(3).x - grid.at(2).x - tile_width);
    for ([_]usize{ hands.len, first_ring }) |i| {
        const previous = grid.at(i - 1);
        try std.testing.expect(grid.at(i).y - heading_space - previous.y - previous.height >= 20);
    }
    try std.testing.expectEqualStrings("Ring I", slot_names[first_ring]);
    try std.testing.expectEqualStrings("Ring IV", slot_names[slot_count - 1]);
}

test "choosing a slot edits that weapon without switching hands" {
    var g = game.Game{};
    var s = State{};
    const origin = V.init(0, 0);
    const target = cell(origin, 1, false);
    s.update(&g, .{ .mouse_pressed = true }, .init(target.x + 5, target.y + 5), origin);
    try std.testing.expectEqual(itemIndex(.all, .bow), s.pick);
    s.pick = itemIndex(.all, .mace);
    s.update(&g, .{ .confirm = true }, origin, origin);
    const l = g.configuredLoadout();
    try std.testing.expectEqual(rules.Item.mace, l.right[1]);
    try std.testing.expectEqual(rules.Item.sword, l.wielded(.right).?);
    try std.testing.expectEqual(rules.Item.buckler, l.wielded(.left).?);
    try std.testing.expectEqual(@as(?usize, 0), itemIndex(rules.GearAccess.unarmed.unlock(.wand), .wand));
}

test "every visible cell is reachable with directions and has an independent click target" {
    for ([_]bool{ false, true }) |picking| {
        const max = if (picking) std.enums.values(rules.Item).len else slot_count;
        for (1..max + 1) |count| {
            if (!picking and count != max) continue;
            var visited = [_]bool{false} ** slot_count;
            visited[0] = true;
            for (0..count) |i| {
                try std.testing.expect(visited[i]);
                const b = cell(V.init(0, 0), i, picking);
                for (0..i) |j| try std.testing.expect(!rl.checkCollisionRecs(b, cell(V.init(0, 0), j, picking)));
                inline for (controls.directions) |dir| {
                    var input = controls.MenuInput{};
                    @field(input, dir) = true;
                    const next = move(i, count, picking, input);
                    try std.testing.expect(next < count);
                    visited[next] = true;
                }
            }
        }
    }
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
    for (hands.len..slot_count) |i| {
        s.slot = i;
        s.update(&g, confirm, away, V.init(0, 0));
        try std.testing.expect(s.pick == null);
    }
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

    fn draw(item: rules.Item, x: f32, y: f32, focused: bool, alpha: f32) void {
        const e = Emblem{ .x = x, .y = y };
        const metal = art.faded(if (focused) hud.ivory else hud.gild, alpha);
        const trim = art.faded(if (focused) hud.gild else hud.bronze, alpha);
        const stone = art.faded(.init(129, 190, 186, 255), alpha);
        const core = V.init(x, y);
        switch (item) {
            .empty => unreachable,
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
            .bow => {
                e.stroke(&.{ .{ -24, -8 }, .{ 0, -15 }, .{ 24, -8 } }, 1.5, trim);
                for ([_]f32{ -1, 1 }) |sign| {
                    e.stroke(&.{ .{ 0, 7 }, .{ 10 * sign, 9 }, .{ 17 * sign, 6 }, .{ 22 * sign, -5 }, .{ 26 * sign, -8 } }, 3, metal);
                }
                rl.drawLineEx(e.point(0, -21), e.point(0, 19), 2, metal);
                e.stroke(&.{ .{ -5, 14 }, .{ 0, 21 }, .{ 5, 14 } }, 3, metal);
                e.stroke(&.{ .{ -4, -21 }, .{ 0, -16 }, .{ 4, -21 } }, 2, trim);
            },
            .hookshot => {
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
    if (index < hands.len) {
        hud.center(art.data, hand_numbers[index], x, y - 16, 30, 0, color);
        return;
    }
    const mark = index - hands.len;
    if (mark >= armor.len) {
        rl.drawRing(.init(x, y + 4), 12, 15, 0, 360, 20, color);
        rl.drawPoly(.init(x, y - 12), 4, 6, 0, color);
        return;
    }
    const points = armor[mark].outline;
    for (points[1..], 0..) |point, i| rl.drawLineEx(.init(x + points[i][0], y + points[i][1]), .init(x + point[0], y + point[1]), 2, color);
}
