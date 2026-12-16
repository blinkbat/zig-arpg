const prompts = @import("prompt_text.zig");
const hero_action = @import("hero_action.zig");
const Icon = prompts.Icon;
const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const rules = game.progression;
const calc = @import("calc.zig");
const controls = @import("controls.zig");
const board_art = @import("passive_board.zig");
const retro = @import("retro.zig");
const hud = @import("hud.zig");
const faded = @import("hud_art.zig").faded;
const Viewport = board_art.Viewport;
const V = rl.Vector2;
const v = V.init;

pub const Page = enum {
    stats,
    equipment,
    tome_tree,
    crystal,
    passives,
    spells,
    flasks,
    waits,

    pub fn isTome(page: Page) bool {
        return page == .stats or page == .equipment or page == .tome_tree;
    }

    fn isTree(page: Page) bool {
        return page == .tome_tree or page == .passives;
    }
};
const tome_tabs = [_]Page{ .stats, .equipment, .tome_tree };
const CrystalRow = enum { passives, spells, flasks, waits, leave };
const crystal_rows = [_][:0]const u8{ "Level up", "Memorize spells", "Allot flasks", "Wait", "Leave crystal" };
const wait_rows = [_][:0]const u8{ "Wait until morning", "Wait until evening" };
const Wait = enum { morning, evening };
const gear_slots = rules.Loadout.slots;
const node_ids = rules.node_ids;
const column_inset: f32 = 45;

fn pageName(page: Page) [:0]const u8 {
    return switch (page) {
        .stats => "Stats",
        .equipment => "Equipment",
        .crystal => "Crystal",
        .passives, .tome_tree => "Passives",
        .spells => "Spells",
        .flasks => "Flasks",
        .waits => "Wait",
    };
}

const Panel = struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,

    fn init(view: hud.View, page: Page) Panel {
        const small = page == .crystal or page == .waits or page == .flasks;
        const compact_tome = page.isTome() and !page.isTree();
        const width: f32 = if (small) 500 else if (compact_tome) 860 else 950;
        const height: f32 = switch (page) {
            .waits => 350,
            .flasks, .spells => 420,
            else => if (small or compact_tome) 570 else 644,
        };
        return .{ .x = (view.w - width) / 2, .y = (view.h - height) / 2, .w = width, .h = height };
    }

    fn node(p: Panel, lens: Viewport, id: rules.NodeId) V {
        const dest = p.board();
        return v(dest.x, dest.y).add(lens.pixel(id));
    }

    fn board(p: Panel) rl.Rectangle {
        return .init(p.left(), p.y + 104, board_art.width, board_art.height);
    }

    fn pickNode(p: Panel, lens: Viewport, mouse: V, filter: *const retro.Settings) ?rules.NodeId {
        const dest = p.board();
        if (!rl.checkCollisionPointRec(mouse, dest)) return null;
        const at = p.boardPoint(mouse, filter);
        if (!rl.checkCollisionPointRec(at, board_art.visible_area)) return null;
        var nearest: ?rules.NodeId = null;
        var gap = std.math.inf(f32);
        for (node_ids) |id| {
            const distance = rl.math.vector2Length(lens.pixel(id).subtract(at));
            if (distance >= gap or distance > board_art.pickRadius(id) * lens.zoom) continue;
            gap = distance;
            nearest = id;
        }
        return nearest;
    }

    fn boardPoint(p: Panel, mouse: V, filter: *const retro.Settings) V {
        const dest = p.board();
        return filter.curvePointer(mouse.subtract(v(dest.x, dest.y)), dest.width, dest.height);
    }

    fn left(p: Panel) f32 {
        return p.x + column_inset;
    }

    fn right(p: Panel) f32 {
        return p.x + p.w - 324;
    }

    fn edge(p: Panel) f32 {
        return p.x + p.w - column_inset;
    }

    fn tab(p: Panel, i: usize) rl.Rectangle {
        return .init(p.edge() - 135 - 143 * @as(f32, @floatFromInt(tome_tabs.len - 1 - i)), p.y + 30, 135, 39);
    }

    fn row(p: Panel, i: usize) rl.Rectangle {
        return .init(p.left(), p.y + 112 + 65 * @as(f32, @floatFromInt(i)), 405, 52);
    }

    fn gearArrow(bounds: rl.Rectangle, forward: bool) rl.Rectangle {
        const width: f32 = if (forward) 65 else 47;
        return .init(bounds.x + (if (forward) bounds.width - width else 198), bounds.y, width, bounds.height);
    }

    fn nodeAction(p: Panel) rl.Rectangle {
        return .init(p.right(), p.y + 398, 278, 44);
    }

    fn equip(p: Panel) rl.Rectangle {
        return .init(p.right(), p.y + 289, 278, 44);
    }

    fn back(p: Panel) rl.Rectangle {
        return .init(p.left(), p.y + p.h - 65, 135, 39);
    }

    fn fitTree(p: Panel) rl.Rectangle {
        return .init(p.right(), p.y + 501, 278, 39);
    }

    fn flaskArrow(p: Panel, forward: bool) rl.Rectangle {
        const r = p.row(0);
        return .init(r.x + if (forward) r.width - 52 else 0, r.y, 52, r.height);
    }

    fn applyFlasks(p: Panel) rl.Rectangle {
        return .init(p.edge() - 135, p.back().y, 135, p.back().height);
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
    lens: Viewport = .{},
    drag: ?Drag = null,
    crystal_row: usize = 0,
    wait_row: usize = 0,
    wait_request: ?Wait = null,
    draft_life: u8 = rules.default_life_flasks,
    memory_pick: bool = false,
    memory_row: usize = 0,
    stick_direction: ?V = null,
    stick_wait: f32 = 0,
    rest_vertical: controls.Repeat = .{},
    rest_horizontal: controls.Repeat = .{},

    const Drag = struct { start: V, previous: V, moved: bool = false };

    pub fn cancelInteraction(s: *State) void {
        s.drag = null;
        s.stick_direction = null;
        s.rest_vertical = .{};
        s.rest_horizontal = .{};
    }

    pub fn applyWait(s: *State, g: *game.Game, phase: *f32, area: *@import("arena.zig").Arena) bool {
        const wait = s.wait_request orelse return false;
        s.wait_request = null;
        const vision = @import("vision.zig");
        phase.* = if (wait == .morning) vision.morning else vision.evening;
        @import("driver.zig").prime(g, phase.*, area);
        return true;
    }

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
        s.cancelInteraction();
    }

    pub fn update(s: *State, g: *game.Game, frame: controls.Frame, size: V, filter: *const retro.Settings, dt: f32) bool {
        var input = frame.menu;
        if (!s.page.isTome() and s.page != .passives) {
            const vertical = s.rest_vertical.vertical(input, dt);
            const horizontal = s.rest_horizontal.horizontal(input, dt);
            input.up = vertical < 0;
            input.down = vertical > 0;
            input.left = horizontal < 0;
            input.right = horizontal > 0;
        }
        const view = hud.View.fromPixels(size);
        const mouse = view.toView(frame.pointer);
        const panel = Panel.init(view, s.page);
        const fade_step = dt / hud.ui_fade;
        const back = input.backRequested() or input.tome or pressed(input, mouse, panel.back());
        if (!s.closing and back and !s.page.isTome() and s.page != .crystal) {
            if (s.page == .spells and s.memory_pick) {
                s.memory_pick = false;
            } else s.selectPage(.crystal);
            return false;
        }
        s.closing = s.closing or back;
        s.opacity = calc.approach(s.opacity, if (s.closing) 0 else 1, fade_step, fade_step);
        if (s.closing) {
            if (s.opacity > 0) return false;
            if (s.page.isTome()) g.finishTome() else g.leaveCrystal();
            return true;
        }
        s.advancePage(fade_step);
        if (s.page.isTome()) {
            for (tome_tabs, 0..) |page, i| {
                if (!pressed(input, mouse, panel.tab(i))) continue;
                s.selectPage(page);
                return false;
            }
            if (input.part) {
                const current = std.mem.indexOfScalar(Page, &tome_tabs, s.page).?;
                s.selectPage(tome_tabs[calc.wrapStep(current, tome_tabs.len, true)]);
                return false;
            }
        }
        if (s.outgoing != null) return false;
        switch (s.page) {
            .stats => {},
            .equipment => {
                const clicked = chooseRow(&s.row, input, mouse, panel, gear_slots.len);
                const hand, const slot = gear_slots[s.row];
                const activate = input.model or pressed(input, mouse, panel.equip());
                const bounds = panel.row(s.row);
                const previous = clicked and rl.checkCollisionPointRec(mouse, Panel.gearArrow(bounds, false));
                const next = clicked and rl.checkCollisionPointRec(mouse, Panel.gearArrow(bounds, true));
                const rotate = input.left != input.right or input.confirm or previous or next;
                if (activate or rotate) {
                    var loadout = g.configuredLoadout();
                    if (activate and loadout.slot(hand) != slot) loadout.select(hand, slot);
                    if (rotate) {
                        const forward = if (clicked) next else !input.left;
                        loadout.cycleItem(hand, slot, g.gear_access, forward);
                    }
                    g.editLoadout(loadout);
                }
            },
            .crystal => {
                const clicked = chooseRow(&s.crystal_row, input, mouse, panel, crystal_rows.len);
                if (input.confirm or clicked) switch (@as(CrystalRow, @enumFromInt(s.crystal_row))) {
                    .passives => s.selectPage(.passives),
                    .spells => s.selectPage(.spells),
                    .flasks => {
                        s.draft_life = g.flask_life;
                        s.selectPage(.flasks);
                    },
                    .waits => {
                        s.wait_row = 0;
                        s.selectPage(.waits);
                    },
                    .leave => s.closing = true,
                };
            },
            .passives, .tome_tree => {
                if (s.updateBoard(panel, frame, mouse, filter, dt)) return false;
                if (s.treeDirection(frame, dt)) |move| s.selectNode(stepNode(s.focus, move));
                if (s.page == .passives and (input.confirm or pressed(input, mouse, panel.nodeAction()))) {
                    if (s.focus == .root or rules.nodes.get(s.focus).planned()) return false;
                    if (g.passives.has(s.focus)) {
                        s.message = if (g.refundPassive(s.focus)) "Point refunded"
                            else if (!g.atCrystal()) "Rest at a crystal to refund"
                            else "Other nodes depend on this one";
                    } else {
                        s.message = if (g.allocatePassive(s.focus)) "Node allocated"
                            else if (!g.atCrystal()) "Rest at a crystal to allocate"
                            else if (!g.passives.reachable(s.focus)) "Requires a connection to the root"
                            else "You need more souls";
                    }
                }
            },
            .spells => {
                if (s.memory_pick) {
                    const clicked = chooseRow(&s.memory_row, input, mouse, panel, 2);
                    if (input.confirm or clicked) {
                        if (s.memory_row == 0) g.forgetSpell() else _ = g.memorizeFirebolt();
                        s.memory_pick = false;
                    }
                } else if (input.confirm or pressed(input, mouse, panel.row(0))) {
                    s.memory_pick = true;
                    s.memory_row = @intFromBool(g.memorized != null);
                }
            },
            .flasks => {
                const inc = input.right or pressed(input, mouse, panel.flaskArrow(true));
                const dec = input.left or pressed(input, mouse, panel.flaskArrow(false));
                const delta = controls.axisStep(inc, dec);
                const life = std.math.clamp(@as(i8, @intCast(s.draft_life)) + delta, 0, @as(i8, rules.flask_pool));
                s.draft_life = @intCast(life);
                if ((input.confirm or pressed(input, mouse, panel.applyFlasks())) and g.allotFlasks(s.draft_life)) s.selectPage(.crystal);
            },
            .waits => {
                const clicked = chooseRow(&s.wait_row, input, mouse, panel, wait_rows.len);
                if (g.atCrystal() and (input.confirm or clicked)) {
                    s.wait_request = @enumFromInt(s.wait_row);
                    s.closing = true;
                }
            },
        }
        return false;
    }

    fn treeDirection(s: *State, frame: controls.Frame, dt: f32) ?V {
        if (frame.tree_keys.x != 0 or frame.tree_keys.y != 0) return frame.tree_keys;
        const length = rl.math.vector2Length(frame.left_stick);
        if (length < 0.42) s.stick_direction = null;
        if (length < 0.72) return null;
        const dir = frame.left_stick.scale(1 / length);
        if (s.stick_direction == null or rl.math.vector2DotProduct(s.stick_direction.?, dir) < 0.766) {
            s.stick_direction = dir;
            s.stick_wait = 0.42;
            return dir;
        }
        s.stick_wait -= dt;
        if (s.stick_wait > 0) return null;
        s.stick_wait = 0.20;
        return dir;
    }

    fn updateBoard(s: *State, p: Panel, frame: controls.Frame, mouse: V, filter: *const retro.Settings, dt: f32) bool {
        const input = frame.menu;
        if (input.panel or pressed(input, mouse, p.fitTree())) {
            s.lens = .fit();
            s.drag = null;
            return true;
        }
        const inside = rl.checkCollisionPointRec(mouse, p.board());
        if (input.mouse_pressed and inside) {
            if (input.mouse_down) {
                s.drag = .{ .start = mouse, .previous = mouse };
            } else s.inspectNode(p, mouse, filter);
            return true;
        }
        if (s.drag) |*drag| {
            drag.moved = drag.moved or rl.math.vector2Distance(drag.start, mouse) > 4;
            if (drag.moved) s.lens.pan(p.boardPoint(drag.previous, filter).subtract(p.boardPoint(mouse, filter)));
            drag.previous = mouse;
            if (!input.mouse_down) {
                if (input.mouse_released and !drag.moved and inside) s.inspectNode(p, mouse, filter);
                s.drag = null;
            }
            return true;
        }
        const wheel = if (inside) frame.wheel else 0;
        if (wheel != 0 or frame.tree_zoom != 0) {
            s.lens.centerOn(s.focus);
            const held_zoom = @as(f32, @floatFromInt(frame.tree_zoom)) * 2.2 * dt;
            s.lens.magnify(std.math.pow(f32, 1.22, wheel) * @exp(held_zoom), board_art.middle);
        }
        const stick = v(frame.right_stick_x, frame.right_stick_y);
        if (stick.x != 0 or stick.y != 0) s.lens.pan(stick.scale(310 * dt));
        return false;
    }

    fn inspectNode(s: *State, p: Panel, mouse: V, filter: *const retro.Settings) void {
        if (p.pickNode(s.lens, mouse, filter)) |id| s.selectNode(id);
    }

    fn selectNode(s: *State, id: rules.NodeId) void {
        s.lens.centerOn(id);
        if (s.focus == id) return;
        s.focus = id;
        s.message = null;
    }

    fn chooseRow(row: *usize, input: controls.MenuInput, mouse: V, panel: Panel, rows: usize) bool {
        if (input.mouse_pressed) for (0..rows) |i| {
            if (!rl.checkCollisionPointRec(mouse, panel.row(i))) continue;
            row.* = i;
            return true;
        };
        if (input.up != input.down) row.* = calc.wrapStep(row.*, rows, input.down);
        return false;
    }

    pub fn draw(s: *const State, font: rl.Font, g: *const game.Game, pad: bool, board: *board_art.Board, filter: *const retro.Settings, seconds: f32) !void {
        if (s.opacity == 0) return;
        const view = hud.View.screen();
        const alpha = s.opacity;
        const shown = s.outgoing orelse s.page;
        const p = Panel.init(view, shown);
        const page_alpha = alpha * s.page_opacity;
        const film = board_art.filmSettings(filter);
        if (shown.isTree() and page_alpha > 0) {
            const b = p.board();
            const pixels = rl.Rectangle.init(b.x * view.scale, b.y * view.scale, b.width * view.scale, b.height * view.scale);
            try board.prepare(g.passives, s.focus, s.lens, &film, pixels);
        }
        _ = view.enter();
        defer rl.endMode2D();
        hud.rect(0, 0, view.w, view.h, rl.Color.black.fade((if (shown == .crystal or shown == .waits) @as(f32, 0.42) else 0.72) * alpha));
        const bounds = rl.Rectangle.init(p.x, p.y, p.w, p.h);
        hud.borderedPanel(bounds, faded(hud.ink, alpha));
        hud.label(font, if (shown.isTome()) "Tome" else pageName(shown), p.left(), p.y + 23, 42, 0, faded(hud.ivory, alpha));
        hud.rule(p.left(), p.y + 84, p.edge(), faded(hud.bronze, alpha));
        const back: [:0]const u8 = if (shown == .crystal) "Leave" else if (shown == .spells and s.memory_pick) "Cancel" else "Back";
        hintedButton(font, p.back(), back, controls.bindings.back.hint(pad), true, alpha);
        if (shown.isTome()) {
            for (tome_tabs, 0..) |page, i| button(font, p.tab(i), pageName(page), page == shown, alpha);
            var hint: [36]u8 = undefined;
            const tab_hint = std.fmt.bufPrintZ(&hint, "{s}" ++ controls.hint_gap ++ "Switch page", .{controls.bindings.part.hint(pad)}) catch unreachable;
            hud.right(font, tab_hint, p.edge(), p.back().y + 10, 19, 0, faded(hud.dim, alpha));
        } else if (shown == .crystal or shown == .waits or (shown == .spells and s.memory_pick)) {
            var hint: [36]u8 = undefined;
            const action = if (shown == .spells) (if (s.memory_row == 0) "Clear slot" else "Memorize") else "Select";
            const confirm = std.fmt.bufPrintZ(&hint, "{s}" ++ controls.hint_gap ++ "{s}", .{ controls.bindings.confirm.hint(pad), action }) catch unreachable;
            hud.right(font, confirm, p.edge(), p.back().y + 10, 19, 0, faded(hud.dim, alpha));
        }
        if (shown.isTree() and page_alpha > 0) {
            board.screen.presentGraphic(&film, seconds, p.board(), page_alpha);
            s.drawTree(font, g, p, pad, shown == .tome_tree, page_alpha);
        } else s.drawPage(shown, font, g, p, pad, page_alpha);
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
                    const fill = fillFor(i == s.row, alpha);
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
                hud.label(font, item.name(), p.right(), p.y + 138, 32, 0, ivory);
                if (item != .empty) hud.label(font, if (item.twoHanded()) "Two-handed" else "One-handed", p.right(), p.y + 187, 21, 0, dim);
                if (item.scaling()) |attr| {
                    const scaling = std.fmt.bufPrintZ(&buf, "Scales with {s}", .{attributeName(attr)}) catch unreachable;
                    hud.label(font, scaling, p.right(), p.y + 225, 21, 0, dim);
                } else if (item == .buckler) hud.label(font, "Guard and parry", p.right(), p.y + 225, 21, 0, dim);
                const current = loadout.slot(hand) == slot;
                const hint = std.fmt.bufPrintZ(&buf, "Activate slot ({s})", .{controls.bindings.model.hint(pad)}) catch unreachable;
                button(font, p.equip(), if (current) "Slot selected" else hint, !current, alpha);
                const gear_hint = if (g.gear_access == .unarmed)
                    (if (pad) comptime Icon.dpad.text() ++ controls.hint_gap ++ "Select slot" else controls.arrow_glyphs.vertical ++ controls.hint_gap ++ "Select slot")
                else if (pad) comptime Icon.dpad.text() ++ controls.hint_gap ++ "Select slot / Change item" else controls.arrow_glyphs.vertical ++ controls.hint_gap ++ "Select slot     " ++ controls.arrow_glyphs.horizontal ++ controls.hint_gap ++ "Change item";
                hud.label(font, gear_hint, p.left(), p.y + 400, 18, 0, dim);
            },
            .passives, .tome_tree => {},
            .crystal => drawRestRows(font, p, &crystal_rows, s.crystal_row, alpha),
            .waits => drawRestRows(font, p, &wait_rows, s.wait_row, alpha),
            .spells => {
                const memorized: [:0]const u8 = if (g.memorized == .firebolt) "Firebolt" else "Empty";
                if (s.memory_pick) {
                    drawRestRows(font, p, &.{ "Empty", "Firebolt" }, s.memory_row, alpha);
                } else {
                    hintedButton(font, p.row(0), memorized, controls.bindings.confirm.hint(pad), true, alpha);
                    hud.label(font, "Spell slot", p.left(), p.y + 181, 21, 0, dim);
                }
                if ((s.memory_pick and s.memory_row == 1) or (!s.memory_pick and g.memorized != null)) {
                    hud.label(font, "Firebolt", p.right(), p.y + 138, 28, 0, ivory);
                    hud.label(font, "Cast through a wand or staff.", p.right(), p.y + 185, 21, 0, dim);
                    hud.label(font, "Uses stamina and mana.", p.right(), p.y + 216, 21, 0, dim);
                }
            },
            .flasks => {
                var life_text: [36]u8 = undefined;
                var mana_text: [36]u8 = undefined;
                const life = std.fmt.bufPrintZ(&life_text, "Life flask  {d}", .{s.draft_life}) catch unreachable;
                const mana = std.fmt.bufPrintZ(&mana_text, "Mana flask  {d}", .{rules.flask_pool - s.draft_life}) catch unreachable;
                button(font, p.row(0), life, true, alpha);
                button(font, p.row(1), mana, false, alpha);
                button(font, p.flaskArrow(false), "<", s.draft_life > 0, alpha);
                button(font, p.flaskArrow(true), ">", s.draft_life < rules.flask_pool, alpha);
                const adjust = if (pad) comptime Icon.dl.text() ++ " " ++ Icon.dr.text() else controls.arrow_glyphs.horizontal;
                var hint: [64]u8 = undefined;
                const text = std.fmt.bufPrintZ(&hint, "{s}" ++ controls.hint_gap ++ "Adjust charges", .{adjust}) catch unreachable;
                hud.label(font, text, p.left(), p.y + 252, 19, 0, dim);
                hintedButton(font, p.applyFlasks(), "Apply", controls.bindings.confirm.hint(pad), g.atCrystal(), alpha);
            },
        }
    }

    fn drawTree(s: *const State, font: rl.Font, g: *const game.Game, p: Panel, pad: bool, preview: bool, alpha: f32) void {
        const bounds = p.board();
        for ([_]rules.Attribute{ .strength, .intelligence, .dexterity }, [_]u24{ 0xe3957f, 0x9ec9e7, 0xadca8c }, [_]f32{ 208, 337, 465 }) |attr, pigment, x| {
            hud.center(font, attributeName(attr), bounds.x + x, p.back().y + 10, 17, 0, faded(@import("wardrobe.zig").hexColor(pigment, 255), alpha));
        }
        const inspect = if (pad) comptime Icon.ls.text() ++ controls.hint_gap ++ "Select node" else controls.direction_glyphs ++ controls.hint_gap ++ "Select node";
        hud.label(font, inspect, p.right(), p.y + 365, 18, 0, faded(hud.dim, alpha));
        var summary: [64]u8 = undefined;
        const text = std.fmt.bufPrintZ(&summary, "Level {d}   /   {d} souls", .{ @popCount(g.passives.owned) + 1, g.souls }) catch unreachable;
        hud.label(font, text, p.right(), p.y + 120, 24, 0, faded(hud.gild, alpha));
        if (g.passives.unspent > 0) {
            var points: [36]u8 = undefined;
            const unspent = std.fmt.bufPrintZ(&points, "{d} unspent", .{g.passives.unspent}) catch unreachable;
            hud.label(font, unspent, p.right(), p.y + 150, 20, 0, faded(hud.dim, alpha));
        }
        const node = rules.nodes.get(s.focus);
        hud.label(font, node.label, p.right(), p.y + 185, 31, 0, faded(hud.ivory, alpha));
        var bonus: [64]u8 = undefined;
        if (node.bonus) |b| {
            const detail = switch (b.effect) {
                .attribute => |attr| std.fmt.bufPrintZ(&bonus, "+{d} {s}", .{ b.gain, attributeName(attr) }),
                .modifier => |effect| std.fmt.bufPrintZ(&bonus, "{s}{d}{s} {s}", .{
                    if (effect.reduces()) "-" else "+", b.gain, if (effect == .life_regen) "" else "%", effect.label(),
                }),
                .planned => |effect| std.fmt.bufPrintZ(&bonus, "+{d}{s} {s}", .{ b.gain, if (effect.flat()) "" else "%", effect.label() }),
            } catch unreachable;
            hud.label(font, detail, p.right(), p.y + 232, 21, 0, faded(hud.ivory, alpha));
        } else if (s.focus == .root) {
            hud.label(font, "Starting point", p.right(), p.y + 232, 21, 0, faded(hud.ivory, alpha));
        }
        if (node.capstone) |capstone| {
            const top = p.y + (if (node.bonus == null) @as(f32, 232) else 259);
            for (capstone.description(), 0..) |line, i| {
                hud.label(font, line, p.right(), top + 21 * @as(f32, @floatFromInt(i)), 19, 0, faded(hud.gild, alpha));
            }
        }
        const owned = g.passives.has(s.focus);
        const status: [:0]const u8 = if (node.planned()) "Planned effect" else if (owned) "Owned" else if (g.passives.reachable(s.focus)) "Reachable" else "Requires a connected node";
        const status_y: f32 = if (node.capstone == null) 270 else 328;
        hud.label(font, status, p.right(), p.y + status_y, 22, 0, faded(hud.dim, alpha));
        const at_crystal = g.atCrystal();
        if (!preview and s.focus != .root and !node.planned()) {
            const active = if (owned) g.canRefundPassive(s.focus) else g.canAllocatePassive(s.focus);
            var cost: [36]u8 = undefined;
            const action = if (owned) "Refund point" else if (g.passives.unspent > 0) "Allocate point" else
                std.fmt.bufPrintZ(&cost, "Spend {d} souls", .{game.Game.passive_price}) catch unreachable;
            hintedButton(font, p.nodeAction(), action, controls.bindings.confirm.hint(pad), active, alpha);
        }
        if (s.message) |msg| {
            hud.label(font, msg, p.right(), p.y + 462, 19, 0, faded(hud.gild, alpha));
        } else if (preview or !at_crystal) hud.label(font, "Rest at a crystal to make changes", p.right(), p.y + 462, 19, 0, faded(hud.dim, alpha));
        var fit: [36]u8 = undefined;
        const label_fit = std.fmt.bufPrintZ(&fit, "{s}" ++ controls.hint_gap ++ "Fit view", .{controls.bindings.panel.hint(pad)}) catch unreachable;
        button(font, p.fitTree(), label_fit, true, alpha);
        const view_hint = if (pad)
            comptime Icon.rs.text() ++ controls.hint_gap ++ "Pan     " ++ Icon.du.text() ++ " " ++ Icon.dd.text() ++ controls.hint_gap ++ "Zoom"
        else comptime "Drag " ++ Icon.left.text() ++ controls.hint_gap ++ "Pan     " ++ Icon.wheel.text() ++ controls.hint_gap ++ "Zoom";
        hud.label(font, view_hint, p.right(), p.y + 552, 18, 0, faded(hud.dim, alpha));
    }
};

fn drawStats(font: rl.Font, g: *const game.Game, p: Panel, alpha: f32) void {
    const left = p.left();
    const right = p.right();
    hud.label(font, "Attributes", left, p.y + 111, 24, 0, faded(hud.gild, alpha));
    hud.label(font, "Resources", right, p.y + 111, 24, 0, faded(hud.gild, alpha));
    const attrs = comptime std.enums.values(rules.Attribute);
    inline for (attrs, 0..) |attr, i| {
        statLine(font, left, right - 86, p.y + 151 + 49 * @as(f32, @floatFromInt(i)), attributeName(attr), "{d}", .{@field(g.stats, @tagName(attr))}, alpha);
    }
    const edge = p.edge();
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

fn fillFor(active: bool, alpha: f32) rl.Color {
    return if (active) hud.bronze.fade(0.40 * alpha) else rl.Color.black.fade(0.22 * alpha);
}

fn button(font: rl.Font, bounds: rl.Rectangle, text: [:0]const u8, active: bool, alpha: f32) void {
    rl.drawRectangleRec(bounds, fillFor(active, alpha));
    hud.center(font, text, bounds.x + bounds.width / 2, bounds.y + (bounds.height - 23) / 2, 21, 0, faded(if (active) hud.ivory else hud.dim, alpha));
}

fn hintedButton(font: rl.Font, bounds: rl.Rectangle, label: [:0]const u8, glyph: [:0]const u8, active: bool, alpha: f32) void {
    var buf: [72]u8 = undefined;
    const text = if (active) std.fmt.bufPrintZ(&buf, "{s}" ++ controls.hint_gap ++ "{s}", .{ glyph, label }) catch unreachable else label;
    button(font, bounds, text, active, alpha);
}

fn drawRestRows(font: rl.Font, p: Panel, labels: []const [:0]const u8, selection: usize, alpha: f32) void {
    for (labels, 0..) |label, i| {
        const bounds = p.row(i);
        rl.drawRectangleRec(bounds, fillFor(selection == i, alpha));
        hud.label(font, label, bounds.x + 16, bounds.y + 13, 23, 0, faded(if (selection == i) hud.ivory else hud.dim, alpha));
    }
}

fn stepNode(from: rules.NodeId, move: V) rules.NodeId {
    const direction = rl.math.vector2Normalize(move);
    const overview = Viewport{};
    const origin = overview.pixel(from);
    var best = from;
    var score = std.math.inf(f32);
    for (node_ids) |candidate| {
        if (candidate == from) continue;
        const offset = overview.pixel(candidate).subtract(origin);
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
    try std.testing.expectEqual(rules.NodeId.strength, stepNode(.root, v(-1, 0)));
    try std.testing.expectEqual(rules.NodeId.dexterity, stepNode(.root, v(1, 0)));
    try std.testing.expectEqual(rules.NodeId.intelligence, stepNode(.root, v(0, -1)));
}

test "the three passive branches use the same spacing and shape" {
    const lens = Viewport{};
    const root = lens.pixel(.root);
    const str = node_ids[@intFromEnum(rules.NodeId.iron_frame)..@intFromEnum(rules.NodeId.keen_eye)];
    const dex = node_ids[@intFromEnum(rules.NodeId.keen_eye)..@intFromEnum(rules.NodeId.focus)];
    const int = node_ids[@intFromEnum(rules.NodeId.focus)..];
    const diagonal = @sqrt(@as(f32, 0.75));
    for (str, dex, int) |left, right, up| {
        const p = lens.pixel(up).subtract(root);
        const expected_left = root.add(v(-0.5 * p.x + diagonal * p.y, -diagonal * p.x - 0.5 * p.y));
        const expected_right = root.add(v(-0.5 * p.x - diagonal * p.y, diagonal * p.x - 0.5 * p.y));
        try std.testing.expect(rl.math.vector2Distance(lens.pixel(left), expected_left) < 0.001);
        try std.testing.expect(rl.math.vector2Distance(lens.pixel(right), expected_right) < 0.001);
    }
}

test "every passive can be reached with directional controls and picked through CRT curvature" {
    const p = Panel.init(hud.View.fromPixels(hud.View.reference), .passives);
    var filter = retro.Settings.fromPreset(.crt);
    filter.set(.curve, 1);
    const board = p.board();
    const origin = v(board.x, board.y);
    var reached = std.EnumSet(rules.NodeId).initOne(.root);
    var count: usize = 0;
    while (count != reached.count()) {
        count = reached.count();
        var queue = reached.iterator();
        while (queue.next()) |id| {
            for ([_]V{ v(-1, 0), v(1, 0), v(0, -1), v(0, 1) }) |move| reached.insert(stepNode(id, move));
        }
    }
    try std.testing.expectEqual(node_ids.len, reached.count());
    const fit = Viewport.fit();
    const margin: f32 = 18;
    const inset = rl.Rectangle.init(board.x + margin, board.y + margin, board.width - 2 * margin, board.height - 2 * margin);
    for (node_ids) |id| {
        const point = fit.pixel(id);
        const screen = filter.curveProjection(point, board.width, board.height).add(origin);
        try std.testing.expect(rl.checkCollisionPointRec(screen, inset));
        try std.testing.expectEqual(@as(?rules.NodeId, id), p.pickNode(fit, screen, &filter));
        for (node_ids) |other| {
            if (@intFromEnum(other) <= @intFromEnum(id)) continue;
            try std.testing.expect(rl.math.vector2Distance(p.node(.{}, id), p.node(.{}, other)) >= 36);
        }
    }
    var lens = Viewport{};
    try std.testing.expect(lens.pixel(.wellspring).y < 0);
    lens.centerOn(.wellspring);
    try std.testing.expectApproxEqAbs(board_art.middle.y, lens.pixel(.wellspring).y, 0.001);
    const visible = filter.curveProjection(lens.pixel(.wellspring), board.width, board.height).add(origin);
    try std.testing.expect(rl.checkCollisionPointRec(visible, inset));
    try std.testing.expectEqual(@as(?rules.NodeId, .wellspring), p.pickNode(lens, visible, &filter));
    const tip = lens.pixel(.wellspring).add(v(12.5, 0).scale(lens.zoom));
    const visible_tip = filter.curveProjection(tip, board.width, board.height).add(origin);
    try std.testing.expectEqual(@as(?rules.NodeId, .wellspring), p.pickNode(lens, visible_tip, &filter));
    lens.center.x += board_art.middle.x - board_art.visible_area.x / 2;
    const clipped = filter.curveProjection(lens.pixel(.wellspring), board.width, board.height).add(origin);
    try std.testing.expectEqual(@as(?rules.NodeId, null), p.pickNode(lens, clipped, &filter));
}

test "passive board zoom keeps the selected gem centered and a drag does not select a node" {
    const size = hud.View.reference;
    const p = Panel.init(hud.View.fromPixels(size), .passives);
    const board = p.board();
    const origin = v(board.x, board.y);
    const filter = retro.Settings.fromPreset(.crt);
    var g = game.Game{};
    var state = State{ .page = .passives, .focus = .strength };
    _ = state.update(&g, .{ .pointer = origin.add(v(120, 90)), .wheel = 4 }, size, &filter, hud.ui_fade);
    try std.testing.expect(state.lens.zoom > 2);
    try std.testing.expectEqual(@as(?rules.NodeId, .strength), p.pickNode(state.lens, origin.add(board_art.middle), &filter));

    const start = filter.curveProjection(state.lens.pixel(.root), board.width, board.height).add(origin);
    const end = start.add(v(76, -44));
    _ = state.update(&g, .{ .pointer = start, .menu = .{ .mouse_pressed = true, .mouse_down = true } }, size, &filter, hud.ui_fade);
    _ = state.update(&g, .{ .pointer = end, .menu = .{ .mouse_down = true } }, size, &filter, hud.ui_fade);
    _ = state.update(&g, .{ .pointer = end, .menu = .{ .mouse_released = true } }, size, &filter, hud.ui_fade);
    try std.testing.expectEqual(rules.NodeId.strength, state.focus);
    try std.testing.expectEqual(@as(?rules.NodeId, .root), p.pickNode(state.lens, end, &filter));
    _ = state.update(&g, .{ .pointer = end, .menu = .{ .mouse_pressed = true, .mouse_down = true } }, size, &filter, hud.ui_fade);
    _ = state.update(&g, .{ .pointer = end, .menu = .{ .mouse_released = true } }, size, &filter, hud.ui_fade);
    try std.testing.expectEqual(rules.NodeId.root, state.focus);

    const before = state.lens;
    _ = state.update(&g, .{ .right_stick_x = 1 }, size, &filter, 0.1);
    try std.testing.expect(state.lens.center.x > before.center.x);
    _ = state.update(&g, .{ .tree_zoom = 1, .menu = .{ .up = true } }, size, &filter, 0.1);
    try std.testing.expect(state.lens.zoom > before.zoom);
    try std.testing.expectEqual(rules.NodeId.root, state.focus);
    try std.testing.expectApproxEqAbs(board_art.middle.x, state.lens.pixel(state.focus).x, 0.001);
    _ = state.update(&g, .{ .left_stick = v(1, 0) }, size, &filter, 0.1);
    try std.testing.expectEqual(rules.NodeId.dexterity, state.focus);
    try std.testing.expectApproxEqAbs(board_art.middle.x, state.lens.pixel(state.focus).x, 0.001);
    _ = state.update(&g, .{ .menu = .{ .panel = true } }, size, &filter, 0.1);
    try std.testing.expectEqual(Viewport.fit(), state.lens);
}

test "Tome tabs switch by key and pointer while the pages and panel fade" {
    const size = v(760, 480);
    const view = hud.View.fromPixels(size);
    const p = Panel.init(view, .stats);
    const stats = p.tab(0);
    const pointer = v(stats.x + stats.width / 2, stats.y + stats.height / 2).scale(view.scale);
    const half = hud.ui_fade / 2;
    var s = State{};
    var g = game.Game{};

    try std.testing.expect(!s.update(&g, .{ .menu = .{ .part = true }, .pointer = pointer }, size, &.{}, half));
    try std.testing.expectEqual(@as(f32, 0.5), s.opacity);
    try std.testing.expectEqual(Page.equipment, s.page);
    try std.testing.expect(!s.update(&g, .{ .menu = .{}, .pointer = pointer }, size, &.{}, half));
    try std.testing.expectEqual(Page.stats, s.outgoing.?);
    try std.testing.expectEqual(@as(f32, 0.5), s.page_opacity);
    try std.testing.expect(!s.update(&g, .{ .menu = .{}, .pointer = pointer }, size, &.{}, half));
    try std.testing.expect(s.outgoing == null);
    try std.testing.expect(!s.update(&g, .{ .menu = .{}, .pointer = pointer }, size, &.{}, half));
    try std.testing.expectEqual(@as(f32, 0.5), s.page_opacity);
    try std.testing.expect(!s.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = pointer }, size, &.{}, half));
    try std.testing.expectEqual(Page.stats, s.page);
    try std.testing.expectEqual(rules.Loadout{}, g.loadout);
    try std.testing.expect(!s.update(&g, .{ .menu = .{ .back = true }, .pointer = pointer }, size, &.{}, half));
    try std.testing.expectEqual(@as(f32, 0.5), s.opacity);
    try std.testing.expect(s.update(&g, .{ .menu = .{}, .pointer = pointer }, size, &.{}, half));
}

test "equipment navigation and arrow clicks reach the selected hand slot" {
    const size = hud.View.reference;
    const panel = Panel.init(hud.View.fromPixels(size), .equipment);
    var g = game.Game{};
    var state = State{ .page = .equipment };
    _ = state.update(&g, .{ .menu = .{ .up = true }, .pointer = v(0, 0) }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(gear_slots.len - 1, state.row);
    const bounds = panel.row(state.row);
    const next = Panel.gearArrow(bounds, true);
    _ = state.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = v(next.x + 10, next.y + next.height / 2) }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(rules.Item.staff, g.loadout.item(.left, 1));
    const previous = Panel.gearArrow(bounds, false);
    _ = state.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = v(previous.x + 10, previous.y + previous.height / 2) }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(rules.Loadout{}, g.loadout);
}

test "an equipment edit keeps a drawn bow equipped through release" {
    const area = try @import("arena.zig").testArena();
    defer area.destroy();
    var g = game.Game.with(.{ .loadout = rules.Loadout{ .right_slot = 1 } }, area);
    g.clearFoes();
    g.update(.{ .heavy = true }, area);
    try std.testing.expectEqual(hero_action.Action.charged_shot, g.current.action);
    const arrows = g.arrows;

    var state = State{ .page = .equipment, .row = 1 };
    _ = state.update(&g, .{ .menu = .{ .right = true }, .pointer = v(0, 0) }, hud.View.reference, &.{}, hud.ui_fade);
    const next = calc.cycle(rules.Item, .bow, true);
    try std.testing.expectEqual(next, g.character().loadout.item(.right, 1));
    for (0..@as(usize, @intFromFloat(1 / game.tick))) |_| {
        if (g.current.action == .idle) break;
        try std.testing.expectEqual(rules.Item.bow, g.weapon());
        try std.testing.expectEqual(@as(f32, 1), g.heldForHand(.right).?.opacity);
        g.update(.{}, area);
    }
    try std.testing.expectEqual(arrows - 1, g.arrows);
    try std.testing.expectEqual(hero_action.Action.idle, g.current.action);
    g.update(.{}, area);
    try std.testing.expectEqual(next, g.weapon());
}

test "inspecting a gem is free and confirming spends souls only at a crystal" {
    const size = hud.View.reference;
    const p = Panel.init(hud.View.fromPixels(size), .passives);
    var g = game.Game{ .souls = 2 * game.Game.passive_price };
    var s = State{ .page = .passives };
    _ = s.update(&g, .{ .tree_keys = v(1, 0) }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(rules.NodeId.dexterity, s.focus);
    _ = s.update(&g, .{ .menu = .{ .confirm = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expect(!g.passives.has(.dexterity));
    g.resting = .{ .crystal = 0, .from = game.zero, .seat = game.zero, .face_from = game.zero, .face_to = game.zero, .age = 8, .renewed = true };
    var preview = State{ .page = .tome_tree, .focus = .strength };
    _ = preview.update(&g, .{ .menu = .{ .confirm = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expect(!g.passives.has(.strength));
    _ = s.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = p.node(s.lens, .strength) }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(rules.NodeId.strength, s.focus);
    try std.testing.expectEqual(2 * game.Game.passive_price, g.souls);
    _ = s.update(&g, .{ .menu = .{ .confirm = true }, .pointer = v(0, 0) }, size, &.{}, hud.ui_fade);
    try std.testing.expect(g.passives.has(.strength));
    try std.testing.expectEqual(game.Game.passive_price, g.souls);
    _ = s.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = v(p.nodeAction().x + 1, p.nodeAction().y + 1) }, size, &.{}, hud.ui_fade);
    try std.testing.expect(!g.passives.has(.strength) and g.passives.unspent == 1);
    _ = s.update(&g, .{ .menu = .{ .confirm = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expect(g.passives.has(.strength) and g.passives.unspent == 0);
    try std.testing.expectEqual(game.Game.passive_price, g.souls);
}

test "crystal submenus stage flasks, confirm spell memory, and wait once" {
    const size = hud.View.reference;
    const confirm: controls.Frame = .{ .menu = .{ .confirm = true } };
    const back: controls.Frame = .{ .menu = .{ .back = true } };
    const area = try @import("arena.zig").testArena();
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.resting = .{ .crystal = 0, .from = game.zero, .seat = game.zero, .face_from = game.zero, .face_to = game.zero, .age = 8, .renewed = true };

    var flasks = State{ .page = .flasks };
    _ = flasks.update(&g, .{ .menu = .{ .left = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(@as(u8, 2), g.flask_life);
    _ = flasks.update(&g, confirm, size, &.{}, hud.ui_fade);
    try std.testing.expect(flasks.page == .crystal and g.flask_life == 1 and g.mana_flasks == 2);

    var spells = State{ .page = .spells };
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, .{ .menu = .{ .down = true } }, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, back, size, &.{}, hud.ui_fade);
    try std.testing.expect(spells.page == .spells and !spells.memory_pick and g.memorized == null);
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, .{ .menu = .{ .down = true } }, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(@as(?rules.Spell, .firebolt), g.memorized);
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, .{ .menu = .{ .up = true } }, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    try std.testing.expect(g.memorized == null);

    var waits = State{ .page = .waits, .wait_row = 1 };
    _ = waits.update(&g, confirm, size, &.{}, hud.ui_fade);
    var phase: f32 = 0;
    try std.testing.expect(waits.applyWait(&g, &phase, area));
    try std.testing.expectEqual(@import("vision.zig").evening, phase);
    try std.testing.expect(!waits.applyWait(&g, &phase, area));
    try std.testing.expect(waits.update(&g, .{}, size, &.{}, hud.ui_fade));
    try std.testing.expect(g.resting.?.rising != null);
}
