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
const notes = @import("notes.zig");
const Note = notes.Note;
const Consumable = consumables.Consumable;
const Stack = consumables.Stack;
const bindings = controls.bindings;
const R = rl.Rectangle;
const V = rl.Vector2;
const State = @This();
const kinds = std.enums.values(Consumable);
const Stacks = std.BoundedArray(Stack, kinds.len);

const Entry = union(enum) { stack: Stack, note: Note };

const Entries = struct {
    stacks: Stacks,
    notes: []const Note,

    fn len(e: *const Entries) usize {
        return e.stacks.len + e.notes.len;
    }

    fn at(e: *const Entries, i: usize) Entry {
        const stacked = e.stacks.constSlice();
        return if (i < stacked.len) .{ .stack = stacked[i] } else .{ .note = e.notes[i - stacked.len] };
    }
};

index: usize = 0,
scroll: grid.Scroll = .{},
reading: ?Reading = null,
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
        return hud.Dialog.frame(panel, .init(420, 290));
    }

    fn arrow(box: R, forward: bool) R {
        return .init(if (forward) box.x + box.width - hud.Dialog.inset - 52 else box.x + hud.Dialog.inset, box.y + 66, 52, 44);
    }

    fn choiceBounds(box: R, choice: Choice) R {
        return hud.Dialog.choice(box, 184, 42, Choice, choice);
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

const Reading = struct {
    note: Note,
    first: usize = 0,
    opacity: f32 = 0,
    closing: bool = false,

    const text_size: f32 = 21;
    const pitch: f32 = 27;
    const visible = 13;
    const footer: f32 = 36;
    const Rows = [notes.max_body + 1][]const u8;

    fn frame(panel: R) R {
        return hud.Dialog.frame(panel, .init(640, 500));
    }

    fn prose(box: R) R {
        const inset = hud.Dialog.inset;
        return .init(box.x + inset, box.y + 80, box.width - 2 * inset, pitch * visible);
    }

    fn close(box: R) R {
        return .init(box.x + hud.Dialog.inset, box.y + box.height - footer - 14, 135, footer);
    }

    fn wrap(r: Reading, width: f32, out: *Rows) [][]const u8 {
        return hud.wrapText(notes.max_body, art.data, r.note.body(), text_size, width, out);
    }

    fn update(r: *Reading, input: controls.MenuInput, back: bool, mouse: V, panel: R) void {
        if (r.closing) return;
        const box = frame(panel);
        const outside = input.mouse_pressed and !rl.checkCollisionPointRec(mouse, box);
        if (back or input.confirm or outside or input.clicked(mouse, close(box))) {
            r.closing = true;
            return;
        }
        const step = (controls.Axis{ .minus = input.down, .plus = input.up }).step();
        r.roll(@floatFromInt(step), panel);
    }

    fn roll(r: *Reading, amount: f32, panel: R) void {
        if (amount == 0) return;
        var rows: Rows = undefined;
        r.first = grid.scrolled(r.first, amount, visible, r.wrap(prose(frame(panel)).width, &rows).len);
    }

    fn draw(r: Reading, font: rl.Font, panel: R, pad: bool, alpha: f32) void {
        const shown = alpha * r.opacity;
        if (shown == 0) return;
        const box = frame(panel);
        hud.Dialog.draw(panel, box, shown);
        const text = prose(box);
        const size = hud.fitSize(font, r.note.title(), 30, text.width);
        hud.center(font, r.note.title(), box.x + box.width / 2, box.y + 40 - size / 2, size, 0, art.faded(hud.ivory, shown));
        hud.rule(text.x, box.y + 66, text.x + text.width, art.faded(hud.bronze, shown));
        var rows: Rows = undefined;
        const lines = r.wrap(text.width, &rows);
        var buf: [notes.max_body + 1]u8 = undefined;
        for (lines[r.first..@min(lines.len, r.first + visible)], 0..) |line, i| {
            hud.label(art.data, hud.copyText(&buf, line), text.x, text.y + pitch * calc.number(i), text_size, 0, art.faded(hud.parchment, shown));
        }
        grid.scrollMark(text.x + text.width + 10, text.y, text.height, r.first, visible, lines.len, shown);
        const tint = art.faded(hud.dim, shown);
        const leave = close(box);
        hud.CommandRow.single(leave, bindings.back.with(pad, "Close"), tint);
        if (lines.len <= visible) return;
        var row = hud.CommandRow{ .pad = pad };
        row.vertical("Scroll");
        row.draw(.init(leave.x + leave.width, leave.y, text.x + text.width - leave.x - leave.width, leave.height), tint);
    }
};

pub fn modal(s: *const State) bool {
    return s.menu != null or s.reading != null;
}

pub fn wheel(s: *State, g: *const game.Game, amount: f32, panel: R) void {
    if (s.reading) |*reading| return reading.roll(amount, panel);
    if (!s.modal() and amount != 0) s.index = s.scroll.turn(amount, s.index, s.entries(g).len());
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

fn entries(s: *const State, g: *const game.Game) Entries {
    return .{ .stacks = s.stacks(g), .notes = g.traveler.notes.held() };
}

fn focused(s: *const State, g: *const game.Game) ?Entry {
    const list = s.entries(g);
    return if (list.len() == 0) null else list.at(@min(s.index, list.len() - 1));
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
    if (s.reading) |*reading| {
        reading.opacity = hud.fadeToward(reading.opacity, !reading.closing, fade);
        if (reading.closing and reading.opacity == 0) s.reading = null;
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
    const count = s.entries(g).len();
    const before = s.index;
    s.index = grid.step(s.index, count, input);
    s.scroll.reveal(s.index, count);
    var chosen = input.confirm;
    if (input.mouse_pressed or input.mouse_moved) if (grid.pointed(mouse, s.scroll.shown(count), origin)) |i| {
        s.index = s.scroll.start() + i;
        chosen = chosen or input.mouse_pressed;
    };
    if (s.index != before) s.motion.flash();
    if (!chosen) return;
    const stack = switch (s.focused(g) orelse return) {
        .note => |note| {
            s.reading = .{ .note = note };
            return;
        },
        .stack => |held| held,
    };
    if (g.loadoutLocked()) return;
    const most = g.traveler.usableItems(stack.item);
    if (most > 0) s.menu = .{ .item = stack.item, .most = most };
}

pub fn updateModal(s: *State, g: *game.Game, input: controls.MenuInput, fresh: i8, back: bool, mouse: V, origin: V, panel: R) void {
    if (s.reading) |*reading| return reading.update(input, back, mouse, panel);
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
    const box = menu.frame(origin, s.index - s.scroll.start());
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
    if (s.reading != null) return;
    const locked = g.loadoutLocked();
    if (s.menu) |menu| {
        if (locked) return;
        if (menu.count() > 1) row.vertical("Move");
        row.bind(bindings.confirm, actions[menu.row].label());
        return;
    }
    if (s.entries(g).len() > 1) row.action(hud.moveGlyph(row.pad), "Move");
    switch (s.focused(g) orelse return) {
        .note => row.bind(bindings.confirm, "Read"),
        .stack => |stack| if (!locked and g.traveler.usableItems(stack.item) > 0) row.bind(bindings.confirm, "Select"),
    }
}

pub fn coverOpacity(s: *const State) f32 {
    return @max(if (s.amount) |amount| amount.opacity else 0, if (s.reading) |reading| reading.opacity else 0);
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

const Sheet = struct {
    const corners = [_][2]f32{ .{ -0.72, -0.94 }, .{ -0.68, 0.9 }, .{ -0.22, 0.98 }, .{ 0.2, 0.84 }, .{ 0.7, 0.96 }, .{ 0.74, -0.5 }, .{ 0.32, -0.96 } };
    const fold = [_][2]f32{ .{ 0.32, -0.96 }, .{ 0.28, -0.44 }, .{ 0.74, -0.5 } };
    const lines = [_][2]f32{ .{ -0.44, 0.16 }, .{ -0.12, 0.42 }, .{ 0.2, 0.44 }, .{ 0.5, 0.1 } };

    fn draw(at: V, size: f32, alpha: f32) void {
        var points: [corners.len]V = undefined;
        for (corners, &points) |corner, *p| p.* = at.add(V.init(corner[0], corner[1]).scale(size));
        rl.drawTriangleFan(&points, art.faded(.init(206, 186, 143, 255), alpha));
        for (fold, points[0..fold.len]) |corner, *p| p.* = at.add(V.init(corner[0], corner[1]).scale(size));
        rl.drawTriangleFan(points[0..fold.len], art.faded(.init(151, 124, 86, 255), alpha));
        for (lines) |line| {
            const from = at.add(V.init(-0.46, line[0]).scale(size));
            const to = at.add(V.init(line[1], line[0] - 0.03).scale(size));
            rl.drawLineEx(from, to, @max(1.5, size * 0.07), art.faded(.init(92, 62, 48, 255), alpha));
        }
    }
};

pub fn draw(s: *const State, font: rl.Font, g: *const game.Game, origin: V, right: f32, alpha: f32) void {
    const list = s.entries(g);
    const count = list.len();
    const visible = s.scroll.shown(count);
    grid.divider(origin, right, alpha);
    grid.emptyWells(origin, visible, alpha);
    s.scroll.draw(origin, count, alpha);
    for (0..visible, s.scroll.start()..) |i, at| {
        const b = grid.cell(origin, i);
        const focus = at == @min(s.index, count - 1);
        const stack = switch (list.at(at)) {
            .note => {
                grid.tile(b, focus, s.motion.flare, alpha);
                Sheet.draw(.init(b.x + b.width / 2, b.y + b.height / 2), 24, alpha);
                continue;
            },
            .stack => |held| held,
        };
        const shown = alpha * s.opacityOf(g, stack);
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
    const entry = s.focused(g) orelse {
        hud.label(art.data, "No items found", x, y, 20, 0, art.faded(hud.dim, alpha));
        return;
    };
    const stack = switch (entry) {
        .note => |note| return inspectNote(font, note, x, y, alpha),
        .stack => |held| held,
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

fn inspectNote(font: rl.Font, note: Note, x: f32, y: f32, alpha: f32) void {
    const pitch = 34;
    var rows: [notes.max_title][]const u8 = undefined;
    const lines = hud.wrapText(notes.max_title, font, note.title(), 32, grid.details_width, &rows);
    var buf: [notes.max_title + 1]u8 = undefined;
    for (lines, 0..) |line, i| hud.label(font, hud.copyText(&buf, line), x, y - 6 + pitch * calc.number(i), 32, 0, art.faded(hud.ivory, alpha));
    const radius = 62;
    const middle = y + 112 + pitch * calc.number(lines.len -| 1);
    if (middle + radius <= y + grid.height - grid.detail_pitch) Sheet.draw(.init(x + grid.details_width / 2, middle), radius, alpha);
}

fn drawMenu(s: *const State, font: rl.Font, menu: Menu, origin: V, alpha: f32) void {
    const box = menu.frame(origin, s.index - s.scroll.start());
    hud.borderedPanel(box, art.faded(hud.ink, alpha));
    for (actions[0..menu.count()], 0..) |action, i| button(font, Menu.rowAt(box, i), action.label(), i == menu.row, alpha);
}

pub fn drawDialog(s: *const State, font: rl.Font, panel: R, pad: bool, alpha: f32) void {
    if (s.reading) |reading| reading.draw(font, panel, pad, alpha);
    s.drawAmount(font, panel, pad, alpha);
}

fn drawAmount(s: *const State, font: rl.Font, panel: R, pad: bool, alpha: f32) void {
    const amount = s.amount orelse return;
    const shown = alpha * amount.opacity;
    if (shown == 0) return;
    const box = Amount.frame(panel);
    hud.Dialog.draw(panel, box, shown);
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
    defer g.deinit();
    _ = g.traveler.pouch.add(.murkberry, 2);
    g.traveler.ailments.poison.start(@import("ailments.zig").environmental_poison);
    var s = State{ .index = 1 };
    g.holdFoes(1);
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

test "a note is read in place, even near foes, and keeps its page inside the text" {
    var g = carrying(2);
    defer g.deinit();
    const note = try Note.of("Prisoner's Diary", "Day\n" ** 60 ++ "Day");
    try std.testing.expect(g.traveler.notes.collect(note));
    g.holdFoes(1);
    g.foes[0] = .spawn(.pib, g.pos);
    var s = State{ .index = 1 };
    s.update(&g, confirm, away, away);
    try std.testing.expectEqual(note, s.reading.?.note);
    s.settle();
    s.updateModal(&g, .{ .up = true }, 0, false, away, away, area);
    try std.testing.expectEqual(0, s.reading.?.first);
    s.updateModal(&g, .{ .down = true }, 0, false, away, away, area);
    try std.testing.expectEqual(1, s.reading.?.first);
    for (0..99) |_| s.wheel(&g, -3, area);
    try std.testing.expectEqual(61 - Reading.visible, s.reading.?.first);
    s.updateModal(&g, .{}, 0, true, away, away, area);
    s.advance(hud.ui_fade / 2);
    try std.testing.expect(s.modal());
    s.settle();
    try std.testing.expect(!s.modal());
    try std.testing.expectEqualSlices(Note, &.{note}, g.traveler.notes.held());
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
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), s.opacityOf(&g, s.focused(&g).?.stack), 0.001);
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
