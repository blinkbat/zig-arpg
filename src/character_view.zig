const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const rules = game.progression;
const calc = @import("calc.zig");
const controls = @import("controls.zig");
const hud = @import("hud.zig");
const V = rl.Vector2;
const v = V.init;

const Page = enum { character, equipment, passives, spells };
const pages = [_]Page{ .equipment, .passives, .spells, .character };
const node_ids = std.enums.values(rules.NodeId);
const panel_w: f32 = 860;
const panel_h: f32 = 570;

fn pageName(page: Page) [:0]const u8 {
    return switch (page) {
        .character => "Character",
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

    fn row(p: Panel, i: usize) rl.Rectangle {
        return .init(p.x + 45, p.y + 112 + 65 * @as(f32, @floatFromInt(i)), 405, 52);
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
    page: Page = .character,
    row: usize = 0,
    focus: rules.NodeId = .root,
    message: ?[:0]const u8 = null,

    pub fn update(s: *State, g: *game.Game, input: controls.MenuInput, pointer: V, size: V) bool {
        const view = hud.View.fromPixels(size);
        const mouse = view.toView(pointer);
        const panel = Panel.init(view);
        if (input.back or input.pause or pressed(input, mouse, panel.back())) {
            if (s.page == .character) return true;
            s.page = .character;
            s.row = 0;
            s.message = null;
            return false;
        }
        switch (s.page) {
            .character => {
                const clicked = s.chooseRow(input, mouse, panel);
                if (clicked or input.confirm) {
                    if (s.row == pages.len - 1) return true;
                    s.page = pages[s.row];
                    s.row = 0;
                    s.message = null;
                }
            },
            .equipment => {
                const clicked = s.chooseRow(input, mouse, panel);
                const hand, const slot = gearSlot(s.row);
                if (input.model or pressed(input, mouse, panel.equip())) {
                    if (g.loadout.slot(hand) != slot) g.loadout.cycle(hand);
                    g.queued = .idle;
                }
                const bounds = panel.row(s.row);
                const previous = clicked and mouse.x >= bounds.x + 198 and mouse.x < bounds.x + 245;
                const next = clicked and mouse.x > bounds.x + bounds.width - 65;
                if (input.left != input.right or input.confirm or previous or next) {
                    const forward = if (clicked) next else !input.left;
                    g.loadout.put(hand, slot, calc.cycle(rules.Item, g.loadout.item(hand, slot), forward));
                    g.queued = .idle;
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

    fn chooseRow(s: *State, input: controls.MenuInput, mouse: V, panel: Panel) bool {
        if (input.mouse_pressed) for (0..pages.len) |i| {
            if (!rl.checkCollisionPointRec(mouse, panel.row(i))) continue;
            s.row = i;
            return true;
        };
        if (input.up != input.down) s.row = calc.wrapStep(s.row, pages.len, input.down);
        return false;
    }

    pub fn draw(s: *const State, font: rl.Font, g: *const game.Game, pad: bool) void {
        const view = hud.View.begin();
        defer rl.endMode2D();
        const p = Panel.init(view);
        hud.rect(0, 0, view.w, view.h, rl.Color.black.fade(0.72));
        hud.rect(p.x, p.y, panel_w, panel_h, hud.ink);
        hud.label(font, pageName(s.page), p.x + 45, p.y + 21, 42, 0, hud.ivory);
        hud.rule(p.x + 45, p.y + 84, p.x + panel_w - 45, hud.bronze);
        button(font, p.back(), "Back", true);
        switch (s.page) {
            .character => {
                for (pages, 0..) |page, i| button(font, p.row(i), if (page == .character) "Close" else pageName(page), i == s.row);
                const attrs = comptime std.enums.values(rules.Attribute);
                inline for (attrs, 0..) |attr, i| {
                    var buf: [40]u8 = undefined;
                    const line = std.fmt.bufPrintZ(&buf, "{s}   {d}", .{ attributeName(attr), @field(g.stats, @tagName(attr)) }) catch unreachable;
                    hud.label(font, line, p.x + 534, p.y + 122 + 37 * @as(f32, @floatFromInt(i)), 25, 0, hud.ivory);
                }
            },
            .equipment => {
                for (0..4) |i| {
                    const hand, const slot = gearSlot(i);
                    const b = p.row(i);
                    const selected = g.loadout.slot(hand) == slot;
                    const equipped = selected and g.loadout.wielded(hand) != null;
                    const item = g.loadout.item(hand, slot);
                    const fill = if (i == s.row) hud.bronze.fade(0.40) else rl.Color.black.fade(0.22);
                    rl.drawRectangleRec(b, fill);
                    var label: [32]u8 = undefined;
                    const key = std.fmt.bufPrintZ(&label, "{s}   {d}", .{ if (hand == .left) "Left" else "Right", @as(u8, slot) + 1 }) catch unreachable;
                    hud.label(font, key, b.x + 14, b.y + 13, 22, 0, if (selected) hud.gild else hud.dim);
                    hud.center(font, item.name(), b.x + 265, b.y + 13, 23, 0, hud.ivory);
                    hud.label(font, "<", b.x + 208, b.y + 13, 22, 0, hud.gild);
                    hud.label(font, ">", b.x + 350, b.y + 13, 22, 0, hud.gild);
                    if (selected) hud.label(font, if (equipped) "Active" else "Stowed", p.x + 473, b.y + 13, 22, 0, if (equipped) hud.gild else hud.dim);
                }
                var buf: [64]u8 = undefined;
                const hand, const slot = gearSlot(s.row);
                const item = g.loadout.item(hand, slot);
                hud.label(font, item.name(), p.x + 536, p.y + 138, 32, 0, hud.ivory);
                hud.label(font, if (item.twoHanded()) "Two-handed" else "One-handed", p.x + 536, p.y + 187, 21, 0, hud.dim);
                if (item.scaling()) |attr| {
                    const scaling = std.fmt.bufPrintZ(&buf, "Scales with {s}", .{attributeName(attr)}) catch unreachable;
                    hud.label(font, scaling, p.x + 536, p.y + 225, 21, 0, hud.dim);
                } else hud.label(font, "Guard and parry", p.x + 536, p.y + 225, 21, 0, hud.dim);
                const current = g.loadout.slot(hand) == slot;
                const hint = std.fmt.bufPrintZ(&buf, "Activate slot ({s})", .{controls.bindings.model.hint(pad)}) catch unreachable;
                button(font, p.equip(), if (current) "Slot selected" else hint, !current);
            },
            .passives => s.drawTree(font, g, p, pad),
            .spells => {
                hud.label(font, "Firebolt", p.x + 46, p.y + 119, 27, 0, hud.ivory);
                button(font, p.row(1), if (g.memorized == .firebolt) "Memorized" else "Memorize", g.atCrystal() and g.memorized == null);
                hud.label(font, "Cast through a wand or staff.", p.x + 48, p.y + 255, 23, 0, hud.ivory);
                hud.label(font, "Casting uses stamina and mana.", p.x + 48, p.y + 296, 23, 0, hud.ivory);
                if (s.message) |msg| hud.label(font, msg, p.x + 48, p.y + 383, 20, 0, hud.gild);
            },
        }
    }

    fn drawTree(s: *const State, font: rl.Font, g: *const game.Game, p: Panel, pad: bool) void {
        for (node_ids) |id| for (rules.nodes.get(id).links) |link| {
            const ink = if (g.passives.has(id) and g.passives.has(link)) hud.gild else hud.bronze;
            rl.drawLineEx(p.node(id), p.node(link), 2, ink);
        };
        for (node_ids) |id| {
            const node = rules.nodes.get(id);
            const at = p.node(id);
            const radius = nodeRadius(id);
            const branch = branchColor(node.branch);
            const owned = g.passives.has(id);
            const reached = g.passives.reachable(id);
            rl.drawCircleV(at, radius, if (owned) branch else rl.Color.init(33, 31, 41, 255));
            rl.drawCircleLinesV(at, radius, if (owned or reached) branch else hud.dim);
            if (s.focus == id) rl.drawCircleLinesV(at, radius + 5, hud.ivory);
            if (id != .root) hud.center(font, attributeInitial(node.attribute), at.x, at.y - 10, 18, 0, if (owned) hud.ink else hud.ivory);
        }
        var summary: [64]u8 = undefined;
        const text = std.fmt.bufPrintZ(&summary, "{d} souls  /  {d} unspent", .{ g.souls, g.passives.unspent }) catch unreachable;
        hud.label(font, text, p.x + 536, p.y + 120, 24, 0, hud.gild);
        const node = rules.nodes.get(s.focus);
        hud.label(font, node.label, p.x + 536, p.y + 185, 32, 0, hud.ivory);
        var bonus: [52]u8 = undefined;
        const detail = if (s.focus == .root) "Starting point" else std.fmt.bufPrintZ(&bonus, "+{d} {s}", .{ node.gain, attributeName(node.attribute) }) catch unreachable;
        hud.label(font, detail, p.x + 536, p.y + 232, 23, 0, hud.ivory);
        const owned = g.passives.has(s.focus);
        const status: [:0]const u8 = if (owned) "Owned" else if (g.passives.reachable(s.focus)) "Reachable" else "Requires a connected node";
        hud.label(font, status, p.x + 536, p.y + 270, 22, 0, hud.dim);
        const at_crystal = g.atCrystal();
        var cost: [56]u8 = undefined;
        const label = std.fmt.bufPrintZ(&cost, "Buy point  /  {d} souls  ({s})", .{ game.Game.passive_price, controls.bindings.model.hint(pad) }) catch unreachable;
        button(font, p.buy(), label, at_crystal and g.souls >= game.Game.passive_price and g.passives.canBuy());
        if (s.focus != .root) button(font, p.nodeAction(), if (owned) "Refund" else "Allocate", at_crystal and
            (if (owned) g.passives.canRefund(s.focus) else g.passives.unspent > 0 and g.passives.reachable(s.focus)));
        if (s.message) |msg| {
            hud.label(font, msg, p.x + 536, p.y + 462, 19, 0, hud.gild);
        } else if (!at_crystal) hud.label(font, "Rest at a crystal to make changes", p.x + 536, p.y + 462, 19, 0, hud.dim);
    }
};

fn pressed(input: controls.MenuInput, mouse: V, bounds: rl.Rectangle) bool {
    return input.mouse_pressed and rl.checkCollisionPointRec(mouse, bounds);
}

fn button(font: rl.Font, bounds: rl.Rectangle, text: [:0]const u8, active: bool) void {
    rl.drawRectangleRec(bounds, if (active) hud.bronze.fade(0.40) else rl.Color.black.fade(0.22));
    hud.center(font, text, bounds.x + bounds.width / 2, bounds.y + (bounds.height - 23) / 2, 21, 0, if (active) hud.ivory else hud.dim);
}

fn gearSlot(row: usize) struct { rules.Hand, u1 } {
    return .{ if (row < 2) .right else .left, @truncate(row) };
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

test "pointer inspection does not spend a point and controller actions require a crystal" {
    const size = hud.View.reference;
    const p = Panel.init(hud.View.fromPixels(size));
    var g = game.Game{ .souls = 2 * game.Game.passive_price };
    var s = State{ .page = .passives };
    _ = s.update(&g, .{ .right = true }, v(0, 0), size);
    try std.testing.expectEqual(rules.NodeId.dexterity, s.focus);
    _ = s.update(&g, .{ .model = true }, v(0, 0), size);
    try std.testing.expectEqual(@as(u8, 0), g.passives.unspent);
    g.resting = .{ .crystal = 0, .from = game.zero, .seat = game.zero, .face_from = game.zero, .face_to = game.zero, .age = 8, .renewed = true };
    _ = s.update(&g, .{ .model = true }, v(0, 0), size);
    try std.testing.expectEqual(@as(u8, 1), g.passives.unspent);
    _ = s.update(&g, .{ .mouse_pressed = true }, p.node(.strength), size);
    try std.testing.expectEqual(rules.NodeId.strength, s.focus);
    try std.testing.expectEqual(@as(u8, 1), g.passives.unspent);
    _ = s.update(&g, .{ .confirm = true }, v(0, 0), size);
    try std.testing.expect(g.passives.has(.strength));
    _ = s.update(&g, .{ .mouse_pressed = true }, v(p.nodeAction().x + 1, p.nodeAction().y + 1), size);
    try std.testing.expect(!g.passives.has(.strength) and g.passives.unspent == 1);
}
