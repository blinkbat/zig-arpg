const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const text_format = @import("text_format.zig");
const game = @import("game.zig");
const consumables = @import("consumables.zig");
const controls = @import("controls.zig");
const grid = @import("item_grid.zig");
const item_facts = @import("item_facts.zig");
const hud = @import("hud.zig");
const art = @import("hud_art.zig");
const button = @import("character_view.zig").button;
const Consumable = consumables.Consumable;
const Stack = consumables.Stack;
const bindings = controls.bindings;
const R = rl.Rectangle;
const V = rl.Vector2;
const State = @This();
const kinds = std.enums.values(Consumable);
const Stacks = std.BoundedArray(Stack, kinds.len);

comptime {
    grid.requireRoom(kinds.len);
}

index: usize = 0,
menu: ?Menu = null,
amount: ?Amount = null,
spent: ?struct { stack: Stack, opacity: f32 = 1 } = null,
motion: grid.Motion = .{},

const Action = enum {
    use,
    use_several,

    fn label(action: Action) [:0]const u8 {
        return switch (action) {
            .use => "Use",
            .use_several => "Use several",
        };
    }
};
const actions = std.enums.values(Action);

const Menu = struct {
    item: Consumable,
    most: u16,
    row: usize = 0,
    opacity: f32 = 0,
    closing: bool = false,

    const row_height: f32 = 38;
    const inset: f32 = 10;
    const size = V.init(170, 0);

    fn count(menu: Menu) usize {
        return if (menu.most > 1) actions.len else 1;
    }

    fn frame(menu: Menu, origin: V, index: usize) R {
        const tile = grid.cell(origin, index);
        const tall = row_height * calc.number(menu.count()) + 2 * inset;
        const right = tile.x + tile.width + inset;
        const x = if (right + size.x > origin.x + grid.width) tile.x - inset - size.x else right;
        return .init(x, @min(tile.y, origin.y + grid.height - tall), size.x, tall);
    }

    fn rowAt(box: R, i: usize) R {
        return .init(box.x + inset, box.y + inset + row_height * calc.number(i), box.width - 2 * inset, row_height);
    }
};

const Amount = struct {
    item: Consumable,
    count: u16 = 1,
    most: u16,
    purse: u16,
    opacity: f32 = 0,
    closing: bool = false,

    const leap = 10;
    const Choice = enum {
        use,
        cancel,

        fn label(choice: Choice) [:0]const u8 {
            return switch (choice) {
                .use => "Use",
                .cancel => "Cancel",
            };
        }
    };
    const choices = std.enums.values(Choice);

    fn frame(panel: R) R {
        return .init(panel.x + (panel.width - 420) / 2, panel.y + (panel.height - 290) / 2, 420, 290);
    }

    fn arrow(box: R, forward: bool) R {
        return .init(if (forward) box.x + box.width - 28 - 52 else box.x + 28, box.y + 66, 52, 44);
    }

    fn choiceBounds(box: R, choice: Choice) R {
        const wide = (box.width - 3 * 28) / 2;
        return .init(box.x + 28 + (wide + 28) * calc.number(@intFromEnum(choice)), box.y + 184, wide, 42);
    }

    // Only a fresh press wraps round. A held repeat stops at either end.
    fn adjust(a: *Amount, input: controls.MenuInput, fresh: i8) void {
        const step = (controls.Axis{ .minus = input.left, .plus = input.right }).step();
        const jump = (controls.Axis{ .minus = input.down, .plus = input.up }).step();
        if (fresh < 0 and a.count == 1) {
            a.count = a.most;
        } else if (fresh > 0 and a.count == a.most) {
            a.count = 1;
        } else {
            const wanted = @as(i32, a.count) + step + @as(i32, jump) * leap;
            a.count = @intCast(std.math.clamp(wanted, 1, a.most));
        }
    }

    fn gain(a: Amount) u16 {
        return a.count * a.item.fragments();
    }
};

pub fn modal(s: *const State) bool {
    return s.menu != null;
}

fn stacks(s: *const State, g: *const game.Game) Stacks {
    var list = Stacks{};
    for (kinds) |item| {
        const count = g.traveler.pouch.count(item);
        if (count > 0) {
            list.appendAssumeCapacity(.{ .item = item, .count = count });
        } else if (s.spent) |spent| if (spent.stack.item == item) list.appendAssumeCapacity(spent.stack);
    }
    return list;
}

fn opacityOf(s: *const State, g: *const game.Game, stack: Stack) f32 {
    return if (g.traveler.pouch.count(stack.item) == 0 and s.spent != null) s.spent.?.opacity else 1;
}

fn focused(s: *const State, g: *const game.Game) ?Stack {
    const list = s.stacks(g);
    return if (list.len == 0) null else list.constSlice()[@min(s.index, list.len - 1)];
}

fn use(s: *State, g: *game.Game, item: Consumable, count: u16) void {
    const held = g.traveler.pouch.count(item);
    if (g.loadoutLocked() or !g.traveler.useItems(item, count)) return;
    if (held == count) s.spent = .{ .stack = .{ .item = item, .count = held } };
    s.motion.flash();
    s.menu.?.closing = true;
    if (s.amount) |*amount| amount.closing = true;
}

pub fn advance(s: *State, dt: f32) void {
    s.motion.advance(dt);
    const fade = dt / hud.ui_fade;
    if (s.spent) |*spent| {
        spent.opacity = hud.fadeToward(spent.opacity, false, fade);
        if (spent.opacity == 0) s.spent = null;
    }
    if (s.amount) |*amount| {
        amount.opacity = hud.fadeToward(amount.opacity, !amount.closing, fade);
        if (amount.closing and amount.opacity == 0) s.amount = null;
    }
    if (s.menu) |*menu| {
        menu.opacity = hud.fadeToward(menu.opacity, !menu.closing, fade);
        if (menu.closing and menu.opacity == 0) s.menu = null;
    }
}

pub fn update(s: *State, g: *const game.Game, input: controls.MenuInput, mouse: V, origin: V) void {
    const list = s.stacks(g);
    const before = s.index;
    s.index = grid.step(s.index, list.len, input);
    var chosen = input.confirm;
    if (input.mouse_pressed or input.mouse_moved) if (grid.pointed(mouse, list.len, origin)) |i| {
        s.index = i;
        chosen = chosen or input.mouse_pressed;
    };
    if (s.index != before) s.motion.flash();
    if (!chosen or g.loadoutLocked()) return;
    const stack = s.focused(g) orelse return;
    const most = g.traveler.usableItems(stack.item);
    if (most > 0) s.menu = .{ .item = stack.item, .most = most };
}

pub fn updateModal(s: *State, g: *game.Game, input: controls.MenuInput, fresh: i8, back: bool, mouse: V, origin: V, panel: R) void {
    if (g.loadoutLocked()) {
        s.menu.?.closing = true;
        if (s.amount) |*amount| amount.closing = true;
        return;
    }
    if (s.amount) |*amount| {
        if (amount.closing) return;
        const box = Amount.frame(panel);
        amount.adjust(input, fresh);
        inline for (.{ false, true }) |forward| if (input.clicked(mouse, Amount.arrow(box, forward))) {
            amount.adjust(.{ .left = !forward, .right = forward }, if (forward) 1 else -1);
        };
        if (back or input.clicked(mouse, Amount.choiceBounds(box, .cancel))) {
            amount.closing = true;
        } else if (input.confirm or input.clicked(mouse, Amount.choiceBounds(box, .use))) s.use(g, amount.item, amount.count);
        return;
    }
    const menu = &s.menu.?;
    if (menu.closing) return;
    const box = menu.frame(origin, s.index);
    if (input.up != input.down) menu.row = calc.wrapStep(menu.row, menu.count(), input.down);
    var chosen = input.confirm;
    if (input.mouse_pressed or input.mouse_moved) {
        if (hud.pointedRow(mouse, menu.count(), box, Menu.rowAt)) |i| {
            menu.row = i;
            chosen = chosen or input.mouse_pressed;
        } else if (input.mouse_pressed and !rl.checkCollisionPointRec(mouse, box)) {
            menu.closing = true;
            return;
        }
    }
    if (back) {
        menu.closing = true;
    } else if (chosen) switch (actions[menu.row]) {
        .use => s.use(g, menu.item, 1),
        .use_several => s.amount = .{ .item = menu.item, .most = menu.most, .purse = g.traveler.fragments },
    };
}

pub fn commands(s: *const State, row: *hud.CommandRow, g: *const game.Game) void {
    if (g.loadoutLocked()) return;
    if (s.menu) |menu| {
        if (menu.count() > 1) row.vertical("Move");
        row.bind(bindings.confirm, actions[menu.row].label());
        return;
    }
    if (s.stacks(g).len > 1) row.action(hud.moveGlyph(row.pad), "Move");
    const stack = s.focused(g) orelse return;
    if (g.traveler.usableItems(stack.item) > 0) row.bind(bindings.confirm, "Select");
}

pub fn coverOpacity(s: *const State) f32 {
    return if (s.amount) |amount| amount.opacity else 0;
}

const Shard = struct {
    at: V,
    size: f32,

    const top = [2]f32{ 0.06, -1 };
    const shoulder = [2]f32{ 0.5, -0.3 };
    const hip = [2]f32{ 0.36, 0.42 };
    const tip = [2]f32{ -0.08, 1 };
    const flank = [2]f32{ -0.46, 0.3 };
    const brow = [2]f32{ -0.38, -0.44 };
    const heart = [2]f32{ 0.04, -0.08 };
    const outline = [_][2]f32{ top, shoulder, hip, tip, flank, brow };
    const shades = [outline.len]u24{ 0xb9dedb, 0x6fa6a6, 0x4b7c84, 0x5d929a, 0x86bcba, 0xa1d0cd };
    const cracks = [_][2]f32{ .{ 0.29, -0.62 }, .{ 0.1, -0.34 }, .{ 0.2, -0.1 }, .{ -0.06, 0.14 }, .{ 0.06, 0.38 }, .{ -0.16, 0.62 } };

    fn point(shard: Shard, p: [2]f32) V {
        return .init(shard.at.x + p[0] * shard.size, shard.at.y + p[1] * shard.size);
    }

    fn draw(shard: Shard, alpha: f32) void {
        for (outline, 0..) |corner, i| {
            const next = outline[(i + 1) % outline.len];
            rl.drawTriangle(shard.point(corner), shard.point(heart), shard.point(next), art.faded(@import("wardrobe.zig").hexColor(shades[i], 255), alpha));
        }
        const deep = art.faded(rl.Color.init(35, 62, 74, 255), alpha);
        for (cracks[1..], cracks[0 .. cracks.len - 1]) |a, b| rl.drawLineEx(shard.point(a), shard.point(b), @max(1.5, shard.size * 0.06), deep);
    }
};

pub fn emblem(item: Consumable, at: V, size: f32, alpha: f32) void {
    switch (item) {
        .cracked_fragment => (Shard{ .at = at, .size = size }).draw(alpha),
        .murkberry => {
            const stem = at.add(V.init(0, -0.35 * size));
            const tip = at.add(V.init(0.83 * size, -size));
            const fold = at.add(V.init(0.25 * size, -0.84 * size));
            const edge = at.add(V.init(0.61 * size, -0.47 * size));
            rl.drawTriangle(stem, tip, fold, art.faded(.init(138, 166, 85, 255), alpha));
            rl.drawTriangle(stem, edge, tip, art.faded(.init(69, 119, 76, 255), alpha));
            rl.drawLineEx(stem, at.add(V.init(-0.33 * size, -0.94 * size)), size * 0.1, art.faded(.init(167, 148, 83, 255), alpha));
            for ([_]V{ .init(-0.42, 0.03), .init(0.42, 0.05), .init(0, 0.5) }, 0..) |pos, i| {
                const center = at.add(pos.scale(size));
                rl.drawPoly(center, 8, size * 0.49, 18, art.faded(.init(62, 37, 77, 255), alpha));
                rl.drawPoly(center, 7, size * 0.42, 7, art.faded(if (i == 2) .init(179, 89, 148, 255) else .init(136, 81, 154, 255), alpha));
                rl.drawPoly(center.add(pos.scale(0.26 * size)), 5, size * 0.14, 0, art.faded(.init(71, 39, 80, 255), alpha));
            }
        },
    }
}

pub fn draw(s: *const State, font: rl.Font, g: *const game.Game, origin: V, right: f32, alpha: f32) void {
    const list = s.stacks(g);
    grid.divider(origin, right, alpha);
    grid.emptyWells(origin, list.len, alpha);
    for (list.constSlice(), 0..) |stack, i| {
        const b = grid.cell(origin, i);
        const shown = alpha * s.opacityOf(g, stack);
        const focus = i == @min(s.index, list.len - 1);
        if (shown < alpha) grid.tile(b, false, 0, (alpha - shown) * 0.55);
        grid.tile(b, focus, s.motion.flare, shown);
        emblem(stack.item, .init(b.x + b.width / 2, b.y + b.height / 2 - 5), 26, shown);
        @import("hud_equipment.zig").slotCount(b, stack.count, hud.ivory, shown);
    }
    s.inspect(font, g, right, origin.y, alpha);
    const purse_text = text_format.Format("{d}", .{u16});
    var purse: purse_text.Buffer = undefined;
    grid.detail(right, origin.y + grid.height - grid.detail_pitch, "Fragments", purse_text.print(&purse, .{g.traveler.fragments}), hud.ivory, alpha);
    if (s.menu) |menu| s.drawMenu(font, menu, origin, alpha * menu.opacity);
}

fn inspect(s: *const State, font: rl.Font, g: *const game.Game, x: f32, y: f32, alpha: f32) void {
    const stack = s.focused(g) orelse {
        hud.label(art.data, "No items found", x, y, 20, 0, art.faded(hud.dim, alpha));
        return;
    };
    const shown = alpha * s.opacityOf(g, stack);
    hud.label(font, stack.item.name(), x, y - 6, 32, 0, art.faded(hud.ivory, shown));
    emblem(stack.item, .init(x + grid.details_width / 2, y + 112), 62, shown);
    const held_text = text_format.Format("{d}", .{u16});
    const worth_text = text_format.Format("{d} Fragments", .{u16});
    var buf: text_format.Shared(.{ held_text, worth_text }) = undefined;
    grid.detail(x, y + 196, "Held", held_text.print(&buf, .{stack.count}), hud.ivory, shown);
    switch (stack.item) {
        .cracked_fragment => grid.detail(x, y + 196 + grid.detail_pitch, "Each gives", worth_text.print(&buf, .{stack.item.fragments()}), hud.ivory, shown),
        .murkberry => grid.detail(x, y + 196 + grid.detail_pitch, "Effect", item_facts.effect(.of(stack.item)), hud.ivory, shown),
    }
    if (g.traveler.pouch.count(stack.item) == 0) return;
    const reason = if (g.loadoutLocked()) "Use your belt in combat" else if (g.traveler.usableItems(stack.item) > 0) return else switch (stack.item) {
        .cracked_fragment => "You can't carry more Fragments",
        .murkberry => "You aren't poisoned",
    };
    hud.label(art.data, reason, x, y + 196 + 2 * grid.detail_pitch, 19, 0, art.faded(hud.gild, shown));
}

fn drawMenu(s: *const State, font: rl.Font, menu: Menu, origin: V, alpha: f32) void {
    const box = menu.frame(origin, s.index);
    hud.borderedPanel(box, art.faded(hud.ink, alpha));
    for (actions[0..menu.count()], 0..) |action, i| button(font, Menu.rowAt(box, i), action.label(), i == menu.row, alpha);
}

pub fn drawAmount(s: *const State, font: rl.Font, panel: R, pad: bool, alpha: f32) void {
    const amount = s.amount orelse return;
    const shown = alpha * amount.opacity;
    if (shown == 0) return;
    hud.rect(panel.x, panel.y, panel.width, panel.height, rl.Color.black.fade(0.55 * shown));
    const box = Amount.frame(panel);
    hud.borderedPanel(box, art.faded(hud.ink, shown));
    const middle = box.x + box.width / 2;
    hud.center(font, amount.item.name(), middle, box.y + 22, 26, 0, art.faded(hud.ivory, shown));
    for ([_]bool{ false, true }) |forward| button(font, Amount.arrow(box, forward), if (forward) ">" else "<", true, shown);
    const count_text = text_format.Format("{d} / {d}", .{ u16, u16 });
    const gain_text = text_format.Format("+{d} Fragments", .{u16});
    const total_text = text_format.Format("{d} to {d}", .{ u16, u16 });
    var buf: text_format.Shared(.{ count_text, gain_text, total_text }) = undefined;
    hud.center(font, count_text.print(&buf, .{ amount.count, amount.most }), middle, box.y + 71, 34, 0, art.faded(hud.ivory, shown));
    hud.center(font, gain_text.print(&buf, .{amount.gain()}), middle, box.y + 122, 22, 0, art.faded(hud.gild, shown));
    hud.center(art.data, total_text.print(&buf, .{ amount.purse, amount.purse + amount.gain() }), middle, box.y + 150, 19, 0, art.faded(hud.dim, shown));
    for (Amount.choices) |choice| button(font, Amount.choiceBounds(box, choice), choice.label(), choice == .use, shown);
    var row = hud.CommandRow{ .pad = pad };
    row.horizontal("Adjust");
    if (amount.most > 2) row.vertical(std.fmt.comptimePrint("By {d}", .{Amount.leap}));
    row.bind(bindings.confirm, "Use");
    row.bind(bindings.back, "Cancel");
    row.draw(.init(box.x, box.y + box.height - 50, box.width, 36), art.faded(hud.dim, shown));
}

fn settle(s: *State) void {
    s.advance(1);
}

const area = R.init(0, 0, 860, 570);
const away = V.init(-1, -1);
const confirm = controls.MenuInput{ .confirm = true };

fn carrying(count: u16) game.Game {
    var g = game.Game{};
    _ = g.traveler.pouch.add(.cracked_fragment, count);
    return g;
}

test "menu use refuses nearby foes and rechecks danger before taking a berry or several fragments" {
    var g = carrying(4);
    _ = g.traveler.pouch.add(.murkberry, 2);
    g.traveler.ailments.poison.start(@import("ailments.zig").environmental_poison);
    var s = State{ .index = 1 };
    g.foes[0] = .spawn(.pib, g.pos);
    s.update(&g, confirm, away, away);
    try std.testing.expect(!s.modal());
    g.foes[0].pos.z = 40;
    s.update(&g, confirm, away, away);
    try std.testing.expectEqual(1, s.menu.?.count());
    s.updateModal(&g, confirm, 0, false, away, away, area);
    s.settle();
    try std.testing.expect(!g.poisoned() and g.traveler.beltCount(.murkberry) == 1);
    s.update(&g, confirm, away, away);
    try std.testing.expect(!s.modal());
    s.index = 0;
    s.update(&g, confirm, away, away);
    s.updateModal(&g, .{ .down = true, .confirm = true }, 0, false, away, away, area);
    try std.testing.expect(s.amount != null);
    g.foes[0].state = .chase;
    s.updateModal(&g, confirm, 0, false, away, away, area);
    s.settle();
    try std.testing.expect(!s.modal() and s.amount == null);
    try std.testing.expectEqual(4, g.traveler.beltCount(.cracked_fragment));
}

test "using one keeps the stack selected and using the rest fades the stack away" {
    const worth = Consumable.cracked_fragment.fragments();
    var g = carrying(5);
    var s = State{};
    s.update(&g, confirm, away, away);
    try std.testing.expect(s.modal() and g.traveler.fragments == 0);
    s.updateModal(&g, confirm, 0, false, away, away, area);
    try std.testing.expectEqual(worth, g.traveler.fragments);
    s.updateModal(&g, confirm, 0, false, away, away, area);
    try std.testing.expectEqual(worth, g.traveler.fragments);
    s.settle();
    try std.testing.expect(!s.modal() and s.spent == null);

    s.update(&g, confirm, away, away);
    s.updateModal(&g, .{ .down = true }, 0, false, away, away, area);
    s.updateModal(&g, confirm, 0, false, away, away, area);
    s.updateModal(&g, .{ .left = true }, -1, false, away, away, area);
    try std.testing.expectEqual(@as(u16, 4), s.amount.?.count);
    s.updateModal(&g, confirm, 0, false, away, away, area);
    try std.testing.expectEqual(5 * worth, g.traveler.fragments);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.pouch.count(.cracked_fragment));
    s.advance(hud.ui_fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), s.opacityOf(&g, s.focused(&g).?), 0.001);
    s.settle();
    try std.testing.expect(!s.modal() and s.focused(&g) == null);
    s.update(&g, confirm, away, away);
    try std.testing.expect(!s.modal());
}

test "clicking outside the item menu cancels a simultaneous confirm on either row" {
    for ([_]bool{ false, true }) |several| {
        var g = carrying(3);
        var s = State{};
        const origin = V.init(45, 106);
        s.update(&g, confirm, away, origin);
        if (several) s.updateModal(&g, .{ .down = true }, 0, false, away, origin, area);
        s.updateModal(&g, .{ .confirm = true, .mouse_pressed = true }, 0, false, away, origin, area);
        s.settle();
        try std.testing.expect(!s.modal() and s.amount == null);
        try std.testing.expectEqual(3, g.traveler.pouch.count(.cracked_fragment));
    }
}

test "backing out of the selector returns to the menu and spends nothing" {
    var g = carrying(3);
    var s = State{};
    s.update(&g, confirm, away, away);
    s.updateModal(&g, .{ .down = true }, 0, false, away, away, area);
    s.updateModal(&g, confirm, 0, false, away, away, area);
    s.updateModal(&g, .{}, 0, true, away, away, area);
    s.settle();
    try std.testing.expect(s.amount == null and s.modal());
    s.updateModal(&g, .{}, 0, true, away, away, area);
    s.settle();
    try std.testing.expect(!s.modal() and g.traveler.fragments == 0);
    try std.testing.expectEqual(@as(u16, 3), g.traveler.pouch.count(.cracked_fragment));
}

test "a press wraps the amount, a held repeat stops at the end and a leap stays inside the stack" {
    var a = Amount{ .item = .cracked_fragment, .most = 25, .purse = 0 };
    a.adjust(.{ .left = true }, 0);
    try std.testing.expectEqual(@as(u16, 1), a.count);
    a.adjust(.{ .left = true }, -1);
    try std.testing.expectEqual(a.most, a.count);
    a.adjust(.{ .right = true }, 0);
    try std.testing.expectEqual(a.most, a.count);
    a.adjust(.{ .down = true }, 0);
    try std.testing.expectEqual(a.most - Amount.leap, a.count);
    a.adjust(.{ .up = true }, 0);
    a.adjust(.{ .up = true }, 0);
    try std.testing.expectEqual(a.most, a.count);
    a.adjust(.{ .right = true }, 1);
    try std.testing.expectEqual(@as(u16, 1), a.count);
}

test "a single item skips the amount choice and a full purse refuses the menu" {
    var g = carrying(1);
    var s = State{};
    s.update(&g, confirm, away, away);
    try std.testing.expectEqual(@as(usize, 1), s.menu.?.count());
    g.traveler.fragments = std.math.maxInt(u16);
    s = .{};
    s.update(&g, confirm, away, away);
    try std.testing.expect(!s.modal());
}

test "the menu opens beside its item inside the grid and answers the pointer" {
    const origin = V.init(45, 106);
    const menu = Menu{ .item = .cracked_fragment, .most = 9 };
    for (0..grid.capacity) |i| {
        const box = menu.frame(origin, i);
        try std.testing.expect(!rl.checkCollisionRecs(box, grid.cell(origin, i)));
        try std.testing.expect(box.x >= origin.x and box.x + box.width <= origin.x + grid.width);
        try std.testing.expect(box.y >= origin.y and box.y + box.height <= origin.y + grid.height);
    }
    var g = carrying(9);
    var s = State{};
    const tile = grid.cell(origin, 0);
    s.update(&g, .{ .mouse_pressed = true }, .init(tile.x + 4, tile.y + 4), origin);
    const several = Menu.rowAt(s.menu.?.frame(origin, 0), 1);
    s.updateModal(&g, .{ .mouse_pressed = true }, 0, false, .init(several.x + 4, several.y + 4), origin, area);
    const box = Amount.frame(area);
    const less = Amount.arrow(box, false);
    s.updateModal(&g, .{ .mouse_pressed = true }, 0, false, .init(less.x + 4, less.y + 4), origin, area);
    try std.testing.expectEqual(@as(u16, 9), s.amount.?.count);
    const accept = Amount.choiceBounds(box, .use);
    s.updateModal(&g, .{ .mouse_pressed = true }, 0, false, .init(accept.x + 4, accept.y + 4), origin, area);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.pouch.count(.cracked_fragment));
}
