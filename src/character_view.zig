const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const rules = game.progression;
const calc = @import("calc.zig");
const controls = @import("controls.zig");
const hud = @import("hud.zig");
const faded = @import("hud_art.zig").faded;
const V = rl.Vector2;
const v = V.init;

pub const Page = enum {
    stats,
    equipment,
    passives,
    spells,

    fn isTome(page: Page) bool {
        return page == .stats or page == .equipment;
    }

    fn tabs(page: Page) [2]Page {
        return if (page.isTome()) .{ .stats, .equipment } else .{ .passives, .spells };
    }
};
const gear_slots = rules.Loadout.slots;
const node_ids = std.enums.values(rules.NodeId);
const panel_w: f32 = 860;
const panel_h: f32 = 570;
const fade_seconds: f32 = 0.14;

fn pageName(page: Page) [:0]const u8 {
    return switch (page) {
        .stats => "Stats",
        .equipment => "Equipment",
        .passives => "Passives",
        .spells => "Spells",
    };
}

const Panel = struct {
    x: f32,
    y: f32,

    fn init(view: hud.View) Panel {
        return .{ .x = (view.w - panel_w) / 2, .y = (view.h - panel_h) / 2 };
    }

    fn node(p: Panel, id: rules.NodeId) V {
        const point = rules.nodes.get(id).point;
        return v(p.x + 273 + point[0] * 224, p.y + 322 + point[1] * 229);
    }

    fn tab(p: Panel, i: usize) rl.Rectangle {
        return .init(p.x + 537 + 143 * @as(f32, @floatFromInt(i)), p.y + 30, 135, 39);
    }

    fn row(p: Panel, i: usize) rl.Rectangle {
        return .init(p.x + 45, p.y + 112 + 65 * @as(f32, @floatFromInt(i)), 405, 52);
    }

    fn gearArrow(bounds: rl.Rectangle, forward: bool) rl.Rectangle {
        const width: f32 = if (forward) 65 else 47;
        return .init(bounds.x + (if (forward) bounds.width - width else 198), bounds.y, width, bounds.height);
    }

    fn buy(p: Panel) rl.Rectangle {
        return .init(p.x + 536, p.y + 343, 278, 44);
    }

    fn nodeAction(p: Panel) rl.Rectangle {
        return .init(p.x + 536, p.y + 398, 278, 44);
    }

    fn equip(p: Panel) rl.Rectangle {
        return .init(p.x + 536, p.y + 289, 278, 44);
    }

    fn back(p: Panel) rl.Rectangle {
        return .init(p.x + 45, p.y + panel_h - 65, 135, 39);
    }
};

pub const State = struct {
    page: Page = .stats,
    row: usize = 0,
    focus: rules.NodeId = .root,
    message: ?[:0]const u8 = null,
    opacity: f32 = 0,
    closing: bool = false,
    outgoing: ?Page = null,
    page_opacity: f32 = 1,

    fn advancePage(s: *State, amount: f32) void {
        if (s.outgoing) |outgoing| {
            if (outgoing != s.page) {
                s.page_opacity = @max(0, s.page_opacity - amount);
                if (s.page_opacity == 0) s.outgoing = null;
                return;
            }
            s.outgoing = null;
        }
        s.page_opacity = @min(1, s.page_opacity + amount);
    }

    fn selectPage(s: *State, page: Page) void {
        if (page == s.page) return;
        s.outgoing = s.outgoing orelse s.page;
        s.page = page;
        s.message = null;
    }

    pub fn update(s: *State, g: *game.Game, input: controls.MenuInput, pointer: V, size: V, dt: f32) bool {
        const view = hud.View.fromPixels(size);
        const mouse = view.toView(pointer);
        const panel = Panel.init(view);
        const fade_step = dt / fade_seconds;
        s.closing = s.closing or input.back or input.pause or input.tome or pressed(input, mouse, panel.back());
        s.opacity = calc.approach(s.opacity, if (s.closing) 0 else 1, fade_step, fade_step);
        if (s.closing) return s.opacity == 0;
        s.advancePage(fade_step);
        const tabs = s.page.tabs();
        for (tabs, 0..) |page, i| {
            if (!pressed(input, mouse, panel.tab(i))) continue;
            s.selectPage(page);
            return false;
        }
        if (input.part) {
            s.selectPage(if (s.page == tabs[0]) tabs[1] else tabs[0]);
            return false;
        }
        if (s.outgoing != null) return false;
        switch (s.page) {
            .stats => {},
            .equipment => {
                const clicked = s.chooseRow(input, mouse, panel, gear_slots.len);
                const hand, const slot = gear_slots[s.row];
                const activate = input.model or pressed(input, mouse, panel.equip());
                const bounds = panel.row(s.row);
                const previous = clicked and rl.checkCollisionPointRec(mouse, Panel.gearArrow(bounds, false));
                const next = clicked and rl.checkCollisionPointRec(mouse, Panel.gearArrow(bounds, true));
                const rotate = input.left != input.right or input.confirm or previous or next;
                if (activate or rotate) {
                    var loadout = g.configuredLoadout();
                    if (activate and loadout.slot(hand) != slot) loadout.select(hand, slot);
                    if (rotate and g.gear_access != .unarmed) {
                        const forward = if (clicked) next else !input.left;
                        var item = calc.cycle(rules.Item, loadout.item(hand, slot), forward);
                        while (!g.gear_access.allows(item)) item = calc.cycle(rules.Item, item, forward);
                        if (g.gear_access == .sword and item == .sword) {
                            for (gear_slots) |entry| {
                                const old_hand, const old_slot = entry;
                                if (loadout.item(old_hand, old_slot) == .sword) loadout.put(old_hand, old_slot, .empty);
                            }
                        }
                        loadout.put(hand, slot, item);
                    }
                    g.editLoadout(loadout);
                }
            },
            .passives => {
                const x = @as(f32, @floatFromInt(@intFromBool(input.right))) - @as(f32, @floatFromInt(@intFromBool(input.left)));
                const y = @as(f32, @floatFromInt(@intFromBool(input.down))) - @as(f32, @floatFromInt(@intFromBool(input.up)));
                if (x != 0 or y != 0) {
                    s.focus = stepNode(panel, s.focus, v(x, y));
                    s.message = null;
                }
                if (input.mouse_pressed) {
                    for (node_ids) |id| {
                        if (!rl.checkCollisionPointCircle(mouse, panel.node(id), nodeRadius(id) + 4)) continue;
                        s.focus = id;
                        s.message = null;
                        return false;
                    }
                }
                if (input.model or pressed(input, mouse, panel.buy())) {
                    s.message = if (g.buyPassive()) "Point purchased"
                        else if (!g.atCrystal()) "Rest at a crystal to buy points"
                        else if (g.souls < game.Game.passive_price) "You need more souls"
                        else "All points are available or spent";
                }
                if (input.confirm or pressed(input, mouse, panel.nodeAction())) {
                    if (s.focus == .root) return false;
                    if (g.passives.has(s.focus)) {
                        s.message = if (g.refundPassive(s.focus)) "Point refunded"
                            else if (!g.atCrystal()) "Rest at a crystal to refund"
                            else "Other nodes depend on this one";
                    } else {
                        s.message = if (g.allocatePassive(s.focus)) "Node allocated"
                            else if (!g.atCrystal()) "Rest at a crystal to allocate"
                            else if (!g.passives.reachable(s.focus)) "Requires a connection to the root"
                            else "You need an unspent point";
                    }
                }
            },
            .spells => if (input.confirm or pressed(input, mouse, panel.row(1))) {
                s.message = if (g.memorizeFirebolt()) "Firebolt memorized"
                    else if (g.memorized == .firebolt) "Firebolt is already memorized"
                    else "Rest at a crystal to memorize Firebolt";
            },
        }
        return false;
    }

    fn chooseRow(s: *State, input: controls.MenuInput, mouse: V, panel: Panel, rows: usize) bool {
        if (input.mouse_pressed) for (0..rows) |i| {
            if (!rl.checkCollisionPointRec(mouse, panel.row(i))) continue;
            s.row = i;
            return true;
        };
        if (input.up != input.down) s.row = calc.wrapStep(s.row, rows, input.down);
        return false;
    }

    pub fn draw(s: *const State, font: rl.Font, g: *const game.Game, pad: bool) void {
        if (s.opacity == 0) return;
        const view = hud.View.begin();
        defer rl.endMode2D();
        const p = Panel.init(view);
        const alpha = s.opacity;
        hud.rect(0, 0, view.w, view.h, rl.Color.black.fade(0.72 * alpha));
        const bounds = rl.Rectangle.init(p.x, p.y, panel_w, panel_h);
        hud.borderedPanel(bounds, faded(hud.ink, alpha));
        hud.label(font, if (s.page.isTome()) "Tome" else "Progression", p.x + 45, p.y + 23, 42, 0, faded(hud.ivory, alpha));
        const shown = s.outgoing orelse s.page;
        for (s.page.tabs(), 0..) |page, i| button(font, p.tab(i), pageName(page), page == shown, alpha);
        hud.rule(p.x + 45, p.y + 84, p.x + panel_w - 45, faded(hud.bronze, alpha));
        button(font, p.back(), "Back", true, alpha);
        var hint: [36]u8 = undefined;
        const tab_hint = std.fmt.bufPrintZ(&hint, "{s}   Switch page", .{controls.bindings.part.hint(pad)}) catch unreachable;
        hud.right(font, tab_hint, p.x + panel_w - 45, p.back().y + 10, 19, 0, faded(hud.dim, alpha));
        s.drawPage(shown, font, g, p, pad, alpha * s.page_opacity);
    }

    fn drawPage(s: *const State, page: Page, font: rl.Font, g: *const game.Game, p: Panel, pad: bool, alpha: f32) void {
        if (alpha == 0) return;
        const ivory = faded(hud.ivory, alpha);
        const dim = faded(hud.dim, alpha);
        const gild = faded(hud.gild, alpha);
        switch (page) {
            .stats => drawStats(font, g, p, alpha),
            .equipment => {
                const loadout = g.configuredLoadout();
                for (gear_slots, 0..) |entry, i| {
                    const hand, const slot = entry;
                    const b = p.row(i);
                    const selected = loadout.slot(hand) == slot;
                    const equipped = selected and loadout.wielded(hand) != null;
                    const item = loadout.item(hand, slot);
                    const fill = if (i == s.row) hud.bronze.fade(0.40 * alpha) else rl.Color.black.fade(0.22 * alpha);
                    rl.drawRectangleRec(b, fill);
                    var label: [32]u8 = undefined;
                    const key = std.fmt.bufPrintZ(&label, "{s}   {d}", .{ if (hand == .left) "Left" else "Right", @as(u8, slot) + 1 }) catch unreachable;
                    hud.label(font, key, b.x + 14, b.y + 13, 22, 0, if (selected) gild else dim);
                    hud.center(font, item.name(), b.x + 281, b.y + 13, 23, 0, ivory);
                    if (g.gear_access != .unarmed) {
                        hud.label(font, "<", Panel.gearArrow(b, false).x + 10, b.y + 13, 22, 0, gild);
                        hud.label(font, ">", Panel.gearArrow(b, true).x + 10, b.y + 13, 22, 0, gild);
                    }
                    if (selected and item != .empty) hud.right(font, if (equipped) "Active" else "Stowed", b.x + 184, b.y + 15, 19, 0, if (equipped) gild else dim);
                }
                var buf: [64]u8 = undefined;
                const hand, const slot = gear_slots[s.row];
                const item = loadout.item(hand, slot);
                hud.label(font, item.name(), p.x + 536, p.y + 138, 32, 0, ivory);
                if (item != .empty) hud.label(font, if (item.twoHanded()) "Two-handed" else "One-handed", p.x + 536, p.y + 187, 21, 0, dim);
                if (item.scaling()) |attr| {
                    const scaling = std.fmt.bufPrintZ(&buf, "Scales with {s}", .{attributeName(attr)}) catch unreachable;
                    hud.label(font, scaling, p.x + 536, p.y + 225, 21, 0, dim);
                } else if (item == .buckler) hud.label(font, "Guard and parry", p.x + 536, p.y + 225, 21, 0, dim);
                const current = loadout.slot(hand) == slot;
                const hint = std.fmt.bufPrintZ(&buf, "Activate slot ({s})", .{controls.bindings.model.hint(pad)}) catch unreachable;
                button(font, p.equip(), if (current) "Slot selected" else hint, !current, alpha);
                const gear_hint = if (g.gear_access == .unarmed)
                    (if (pad) "D-pad   Select slot" else "Up / Down   Select slot")
                else if (pad) "D-pad   Select slot / Change item" else "Up / Down   Select slot     Left / Right   Change item";
                hud.label(font, gear_hint, p.x + 45, p.y + 400, 18, 0, dim);
            },
            .passives => s.drawTree(font, g, p, pad, alpha),
            .spells => {
                hud.label(font, "Firebolt", p.x + 46, p.y + 119, 27, 0, ivory);
                button(font, p.row(1), if (g.memorized == .firebolt) "Memorized" else "Memorize", g.canMemorizeFirebolt(), alpha);
                hud.label(font, "Cast through a wand or staff.", p.x + 48, p.y + 255, 23, 0, ivory);
                hud.label(font, "Casting uses stamina and mana.", p.x + 48, p.y + 296, 23, 0, ivory);
                if (s.message) |msg| hud.label(font, msg, p.x + 48, p.y + 383, 20, 0, gild);
            },
        }
    }

    fn drawTree(s: *const State, font: rl.Font, g: *const game.Game, p: Panel, pad: bool, alpha: f32) void {
        for (node_ids) |id| for (rules.nodes.get(id).links) |link| {
            const ink = if (g.passives.has(id) and g.passives.has(link)) hud.gild else hud.bronze;
            rl.drawLineEx(p.node(id), p.node(link), 2, faded(ink, alpha));
        };
        for (node_ids) |id| {
            const node = rules.nodes.get(id);
            const at = p.node(id);
            const radius = nodeRadius(id);
            const branch = branchColor(node.branch);
            const owned = g.passives.has(id);
            const reached = g.passives.reachable(id);
            rl.drawCircleV(at, radius, faded(if (owned) branch else rl.Color.init(33, 31, 41, 255), alpha));
            rl.drawCircleLinesV(at, radius, faded(if (owned or reached) branch else hud.dim, alpha));
            if (s.focus == id) rl.drawCircleLinesV(at, radius + 5, faded(hud.ivory, alpha));
            if (id != .root) hud.center(font, attributeInitial(node.attribute), at.x, at.y - 10, 18, 0, faded(if (owned) hud.ink else hud.ivory, alpha));
        }
        var summary: [64]u8 = undefined;
        const text = std.fmt.bufPrintZ(&summary, "{d} souls  /  {d} unspent", .{ g.souls, g.passives.unspent }) catch unreachable;
        hud.label(font, text, p.x + 536, p.y + 120, 24, 0, faded(hud.gild, alpha));
        const node = rules.nodes.get(s.focus);
        hud.label(font, node.label, p.x + 536, p.y + 185, 32, 0, faded(hud.ivory, alpha));
        var bonus: [52]u8 = undefined;
        const detail = if (s.focus == .root) "Starting point" else std.fmt.bufPrintZ(&bonus, "+{d} {s}", .{ node.gain, attributeName(node.attribute) }) catch unreachable;
        hud.label(font, detail, p.x + 536, p.y + 232, 23, 0, faded(hud.ivory, alpha));
        const owned = g.passives.has(s.focus);
        const status: [:0]const u8 = if (owned) "Owned" else if (g.passives.reachable(s.focus)) "Reachable" else "Requires a connected node";
        hud.label(font, status, p.x + 536, p.y + 270, 22, 0, faded(hud.dim, alpha));
        const at_crystal = g.atCrystal();
        var cost: [56]u8 = undefined;
        const label = std.fmt.bufPrintZ(&cost, "Buy point  /  {d} souls  ({s})", .{ game.Game.passive_price, controls.bindings.model.hint(pad) }) catch unreachable;
        button(font, p.buy(), label, g.canBuyPassive(), alpha);
        if (s.focus != .root) button(font, p.nodeAction(), if (owned) "Refund" else "Allocate",
            (if (owned) g.canRefundPassive(s.focus) else g.canAllocatePassive(s.focus)), alpha);
        if (s.message) |msg| {
            hud.label(font, msg, p.x + 536, p.y + 462, 19, 0, faded(hud.gild, alpha));
        } else if (!at_crystal) hud.label(font, "Rest at a crystal to make changes", p.x + 536, p.y + 462, 19, 0, faded(hud.dim, alpha));
    }
};

fn drawStats(font: rl.Font, g: *const game.Game, p: Panel, alpha: f32) void {
    const left = p.x + 45;
    const right = p.x + 536;
    hud.label(font, "Attributes", left, p.y + 111, 24, 0, faded(hud.gild, alpha));
    hud.label(font, "Resources", right, p.y + 111, 24, 0, faded(hud.gild, alpha));
    const attrs = comptime std.enums.values(rules.Attribute);
    inline for (attrs, 0..) |attr, i| {
        statLine(font, left, right - 86, p.y + 151 + 49 * @as(f32, @floatFromInt(i)), attributeName(attr), "{d}", .{@field(g.stats, @tagName(attr))}, alpha);
    }
    const edge = p.x + panel_w - 45;
    statLine(font, right, edge, p.y + 151, "Health", "{d} / {d}", .{ g.hp, g.stats.maxHp() }, alpha);
    statLine(font, right, edge, p.y + 200, "Stamina", "{d:.0} / {d:.0}", .{ g.stamina, g.stats.maxStamina() }, alpha);
    statLine(font, right, edge, p.y + 249, "Mana", "{d:.0} / {d:.0}", .{ g.mana, g.stats.maxMana() }, alpha);
    statLine(font, right, edge, p.y + 298, "Souls", "{d}", .{g.souls}, alpha);
}

fn statLine(font: rl.Font, x: f32, right: f32, y: f32, label: [:0]const u8, comptime format: []const u8, args: anytype, alpha: f32) void {
    var buf: [32]u8 = undefined;
    const value = std.fmt.bufPrintZ(&buf, format, args) catch unreachable;
    hud.label(font, label, x, y + 9, 24, 0, faded(hud.dim, alpha));
    hud.right(font, value, right, y + 9, 24, 0, faded(hud.ivory, alpha));
    hud.rule(x, y + 47, right, faded(hud.bronze, 0.55 * alpha));
}

fn pressed(input: controls.MenuInput, mouse: V, bounds: rl.Rectangle) bool {
    return input.mouse_pressed and rl.checkCollisionPointRec(mouse, bounds);
}

fn button(font: rl.Font, bounds: rl.Rectangle, text: [:0]const u8, active: bool, alpha: f32) void {
    rl.drawRectangleRec(bounds, if (active) hud.bronze.fade(0.40 * alpha) else rl.Color.black.fade(0.22 * alpha));
    hud.center(font, text, bounds.x + bounds.width / 2, bounds.y + (bounds.height - 23) / 2, 21, 0, faded(if (active) hud.ivory else hud.dim, alpha));
}

fn nodeRadius(id: rules.NodeId) f32 {
    return if (id == .root or rules.nodes.get(id).gain >= 4) 18 else 14;
}

fn stepNode(p: Panel, from: rules.NodeId, move: V) rules.NodeId {
    const direction = rl.math.vector2Normalize(move);
    var best = from;
    var score = std.math.inf(f32);
    for (node_ids) |candidate| {
        if (candidate == from) continue;
        const offset = p.node(candidate).subtract(p.node(from));
        const forward = rl.math.vector2DotProduct(direction, offset);
        if (forward < 0.50 * rl.math.vector2Length(offset)) continue;
        const across = @abs(direction.x * offset.y - direction.y * offset.x);
        const rank = across + 0.65 * forward;
        if (rank < score) {
            best = candidate;
            score = rank;
        }
    }
    return best;
}

fn branchColor(branch: rules.Branch) rl.Color {
    return switch (branch) {
        .root => hud.gild,
        .strength => rl.Color.init(202, 122, 101, 255),
        .dexterity => rl.Color.init(149, 184, 125, 255),
        .intelligence => rl.Color.init(116, 177, 210, 255),
    };
}

fn attributeInitial(attribute: rules.Attribute) [:0]const u8 {
    return switch (attribute) {
        .strength => "S",
        .dexterity => "D",
        .intelligence => "I",
        .vitality => "V",
        .endurance => "E",
        .luck => "L",
    };
}

fn attributeName(attribute: rules.Attribute) [:0]const u8 {
    return switch (attribute) {
        .strength => "Strength",
        .dexterity => "Dexterity",
        .intelligence => "Intelligence",
        .vitality => "Vitality",
        .endurance => "Endurance",
        .luck => "Luck",
    };
}

test "directional navigation from the root follows all three drawn branches" {
    const p = Panel.init(.{ .w = 1000, .h = 720, .scale = 1 });
    try std.testing.expectEqual(rules.NodeId.strength, stepNode(p, .root, v(-1, 0)));
    try std.testing.expectEqual(rules.NodeId.dexterity, stepNode(p, .root, v(1, 0)));
    try std.testing.expectEqual(rules.NodeId.intelligence, stepNode(p, .root, v(0, -1)));
}

test "Tome tabs switch by key and pointer while the pages and panel fade" {
    const size = v(760, 480);
    const view = hud.View.fromPixels(size);
    const p = Panel.init(view);
    const stats = p.tab(0);
    const pointer = v(stats.x + stats.width / 2, stats.y + stats.height / 2).scale(view.scale);
    const half = fade_seconds / 2;
    var s = State{};
    var g = game.Game{};

    try std.testing.expect(!s.update(&g, .{ .part = true }, pointer, size, half));
    try std.testing.expectEqual(@as(f32, 0.5), s.opacity);
    try std.testing.expectEqual(Page.equipment, s.page);
    try std.testing.expect(!s.update(&g, .{}, pointer, size, half));
    try std.testing.expectEqual(Page.stats, s.outgoing.?);
    try std.testing.expectEqual(@as(f32, 0.5), s.page_opacity);
    try std.testing.expect(!s.update(&g, .{}, pointer, size, half));
    try std.testing.expect(s.outgoing == null);
    try std.testing.expect(!s.update(&g, .{}, pointer, size, half));
    try std.testing.expectEqual(@as(f32, 0.5), s.page_opacity);
    try std.testing.expect(!s.update(&g, .{ .mouse_pressed = true }, pointer, size, half));
    try std.testing.expectEqual(Page.stats, s.page);
    try std.testing.expectEqual(rules.Loadout{}, g.loadout);
    try std.testing.expect(!s.update(&g, .{ .back = true }, pointer, size, half));
    try std.testing.expectEqual(@as(f32, 0.5), s.opacity);
    try std.testing.expect(s.update(&g, .{}, pointer, size, half));
}

test "equipment navigation and arrow clicks reach the selected hand slot" {
    const size = hud.View.reference;
    const panel = Panel.init(hud.View.fromPixels(size));
    var g = game.Game{};
    var state = State{ .page = .equipment };
    _ = state.update(&g, .{ .up = true }, v(0, 0), size, fade_seconds);
    try std.testing.expectEqual(gear_slots.len - 1, state.row);
    const bounds = panel.row(state.row);
    const next = Panel.gearArrow(bounds, true);
    _ = state.update(&g, .{ .mouse_pressed = true }, v(next.x + 10, next.y + next.height / 2), size, fade_seconds);
    try std.testing.expectEqual(rules.Item.staff, g.loadout.item(.left, 1));
    const previous = Panel.gearArrow(bounds, false);
    _ = state.update(&g, .{ .mouse_pressed = true }, v(previous.x + 10, previous.y + previous.height / 2), size, fade_seconds);
    try std.testing.expectEqual(rules.Loadout{}, g.loadout);
}

test "an equipment edit keeps a drawn bow equipped through release" {
    const area = try @import("arena.zig").testArena();
    defer area.destroy();
    var g = game.Game.with(.{ .loadout = rules.Loadout{ .right_slot = 1 } }, area);
    g.clearFoes();
    g.update(.{ .heavy = true }, area);
    try std.testing.expectEqual(game.Action.charged_shot, g.action);
    const arrows = g.arrows;

    var state = State{ .page = .equipment, .row = 1 };
    _ = state.update(&g, .{ .right = true }, v(0, 0), hud.View.reference, fade_seconds);
    const next = calc.cycle(rules.Item, .bow, true);
    try std.testing.expectEqual(next, g.character().loadout.item(.right, 1));
    for (0..@as(usize, @intFromFloat(1 / game.tick))) |_| {
        if (g.action == .idle) break;
        try std.testing.expectEqual(rules.Item.bow, g.weapon());
        try std.testing.expectEqual(@as(f32, 1), g.heldForHand(.right).?.opacity);
        g.update(.{}, area);
    }
    try std.testing.expectEqual(arrows - 1, g.arrows);
    try std.testing.expectEqual(game.Action.idle, g.action);
    g.update(.{}, area);
    try std.testing.expectEqual(next, g.weapon());
}

test "pointer inspection does not spend a point and controller actions require a crystal" {
    const size = hud.View.reference;
    const p = Panel.init(hud.View.fromPixels(size));
    var g = game.Game{ .souls = 2 * game.Game.passive_price };
    var s = State{ .page = .passives };
    _ = s.update(&g, .{ .right = true }, v(0, 0), size, fade_seconds);
    try std.testing.expectEqual(rules.NodeId.dexterity, s.focus);
    _ = s.update(&g, .{ .model = true }, v(0, 0), size, fade_seconds);
    try std.testing.expectEqual(@as(u8, 0), g.passives.unspent);
    g.resting = .{ .crystal = 0, .from = game.zero, .seat = game.zero, .face_from = game.zero, .face_to = game.zero, .age = 8, .renewed = true };
    _ = s.update(&g, .{ .model = true }, v(0, 0), size, fade_seconds);
    try std.testing.expectEqual(@as(u8, 1), g.passives.unspent);
    _ = s.update(&g, .{ .mouse_pressed = true }, p.node(.strength), size, fade_seconds);
    try std.testing.expectEqual(rules.NodeId.strength, s.focus);
    try std.testing.expectEqual(@as(u8, 1), g.passives.unspent);
    _ = s.update(&g, .{ .confirm = true }, v(0, 0), size, fade_seconds);
    try std.testing.expect(g.passives.has(.strength));
    _ = s.update(&g, .{ .mouse_pressed = true }, v(p.nodeAction().x + 1, p.nodeAction().y + 1), size, fade_seconds);
    try std.testing.expect(!g.passives.has(.strength) and g.passives.unspent == 1);
}
