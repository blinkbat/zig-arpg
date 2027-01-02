const prompts = @import("prompt_text.zig");
const rules = @import("progression.zig");
const sim_time = @import("sim_time.zig");
const unreachable_node = "Requires a connected node";
const hero_action = @import("hero_action.zig");
const Icon = prompts.Icon;
const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const game_attack = @import("game_attack.zig");
const calc = @import("calc.zig");
const sounds = @import("sound_bank.zig");
const text_format = @import("text_format.zig");
const controls = @import("controls.zig");
const board_art = @import("passive_board.zig");
const retro = @import("retro.zig");
const hud = @import("hud.zig");
const hud_loot = @import("hud_loot.zig");
const hud_play = @import("hud_play.zig");
const faded = @import("hud_art.zig").faded;
const Viewport = board_art.Viewport;
const V = rl.Vector2;
const v = V.init;

pub const Page = enum {
    stats,
    equipment,
    items,
    bestiary,
    tome_tree,
    crystal,
    passives,
    spells,
    flasks,

    pub fn isTome(page: Page) bool {
        return std.mem.indexOfScalar(Page, &tome_tabs, page) != null;
    }

    fn isTree(page: Page) bool {
        return page == .tome_tree or page == .passives;
    }
};
const tome_tabs = [_]Page{ .stats, .equipment, .items, .bestiary, .tome_tree };
const CrystalRow = enum {
    passives,
    spells,
    flasks,
    leave,

    fn label(row: CrystalRow) [:0]const u8 {
        return switch (row) {
            .passives => "Level up",
            .spells => "Memorize spells",
            .flasks => "Allot flasks",
            .leave => "Leave crystal",
        };
    }
};
const MemoryRow = struct {
    spell: ?rules.Spell,

    fn label(row: MemoryRow) [:0]const u8 {
        return if (row.spell) |spell| spell.name() else "Empty";
    }

    const List = std.BoundedArray(MemoryRow, std.enums.values(rules.Spell).len + 1);

    fn list(scrolls: rules.Scrolls) List {
        var rows = List{};
        rows.appendAssumeCapacity(.{ .spell = null });
        for (std.enums.values(rules.Spell)) |spell| if (scrolls.owns(spell)) rows.appendAssumeCapacity(.{ .spell = spell });
        return rows;
    }
};
const crystal_rows = std.enums.values(CrystalRow);
const Gear = @import("equipment_view.zig");
const Items = @import("items_view.zig");
const BestiaryPage = @import("bestiary_view.zig");
const item_grid = @import("item_grid.zig");
const bindings = controls.bindings;
const node_ids = rules.node_ids;
const tree_stick = controls.tree_stick;
const BranchTitle = struct { attribute: rules.Attribute, ink: u24, x: f32 };
const branch_titles = std.enums.EnumMap(rules.Branch, BranchTitle).init(.{
    .strength = .{ .attribute = .strength, .ink = 0xe3957f, .x = 208 },
    .intelligence = .{ .attribute = .intelligence, .ink = 0x9ec9e7, .x = 337 },
    .dexterity = .{ .attribute = .dexterity, .ink = 0xadca8c, .x = 465 },
});
const column_inset: f32 = 45;
const crystal_margin: f32 = 48;
const button_width: f32 = 135;
const button_height: f32 = 39;
const tab_gap: f32 = 8;
const compact_width: f32 = 860;
const tome_title_room: f32 = 112;
const tab_pitch = (compact_width - 2 * column_inset - tome_title_room + tab_gap) / calc.number(tome_tabs.len);
const tab_width = tab_pitch - tab_gap;
const side_width = item_grid.details_width;
const action_height: f32 = 44;

fn pageName(page: Page) [:0]const u8 {
    return switch (page) {
        .stats => "Stats",
        .equipment => "Equipment",
        .items => "Items",
        .bestiary => "Bestiary",
        .crystal => "Crystal",
        .passives, .tome_tree => "Passives",
        .spells => "Spells",
        .flasks => "Flasks",
    };
}

const Panel = struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,

    fn init(view: hud.View, page: Page) Panel {
        const small = page == .crystal or page == .flasks;
        const compact_tome = page.isTome() and !page.isTree();
        const width: f32 = if (small) 500 else if (compact_tome) compact_width else 950;
        const height: f32 = switch (page) {
            .crystal => 505,
            .flasks, .spells => 420,
            .stats, .items, .bestiary => 570,
            .equipment => 620,
            .tome_tree, .passives => 668,
        };
        const centered = (view.w - width) / 2;
        return .{ .x = if (page.isTome()) centered else @min(crystal_margin, centered), .y = (view.h - height) / 2, .w = width, .h = height };
    }

    fn bounds(p: Panel) rl.Rectangle {
        return .init(p.x, p.y, p.w, p.h);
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
        return p.edge() - side_width;
    }

    fn edge(p: Panel) f32 {
        return p.x + p.w - column_inset;
    }

    fn tab(p: Panel, i: usize) rl.Rectangle {
        return .init(p.edge() + tab_gap - tab_pitch * calc.number(tome_tabs.len - i), p.y + 30, tab_width, button_height);
    }

    fn row(p: Panel, i: usize) rl.Rectangle {
        return .init(p.left(), p.y + 112 + 65 * @as(f32, @floatFromInt(i)), 405, 52);
    }

    fn nodeAction(p: Panel) rl.Rectangle {
        return .init(p.right(), p.y + 398, side_width, action_height);
    }

    fn gridOrigin(p: Panel) V {
        return v(p.left(), p.y + 106);
    }

    fn back(p: Panel) rl.Rectangle {
        return .init(p.left(), p.y + p.h - 65, button_width, button_height);
    }

    fn footer(p: Panel) rl.Rectangle {
        const b = p.back();
        return .init(p.left(), b.y, p.edge() - p.left(), b.height);
    }

    fn fitTree(p: Panel) rl.Rectangle {
        return .init(p.right(), p.y + 501, side_width, button_height);
    }

    fn flaskArrow(p: Panel, forward: bool) rl.Rectangle {
        const r = p.row(0);
        return .init(r.x + if (forward) r.width - 52 else 0, r.y, 52, r.height);
    }

    fn applyFlasks(p: Panel) rl.Rectangle {
        return .init(p.edge() - button_width, p.y + 264, button_width, p.back().height);
    }
};

const Purchase = struct {
    id: rules.NodeId,
    // Freeze both amounts while the prompt fades. Null uses an unspent point.
    cost: ?struct { price: u16, fragments: u16 },
    choice: Choice = .allocate,
    opacity: f32 = 0,
    closing: bool = false,

    const Choice = enum {
        allocate,
        cancel,

        fn label(choice: Choice) [:0]const u8 {
            return switch (choice) {
                .allocate => "Allocate",
                .cancel => "Cancel",
            };
        }
    };
    const choices = std.enums.values(Choice);

    pub fn open(id: rules.NodeId, g: *const game.Game) Purchase {
        const tree = &g.traveler.passives;
        return .{ .id = id, .cost = if (tree.unspent > 0) null else .{ .price = tree.price(), .fragments = g.traveler.fragments } };
    }

    fn frame(p: Panel) rl.Rectangle {
        return hud.Dialog.frame(p.bounds(), .init(460, 228));
    }

    fn choiceBounds(p: Panel, choice: Choice) rl.Rectangle {
        const b = frame(p);
        return hud.Dialog.choice(b, b.height - 110, action_height, Choice, choice);
    }

    fn step(buying: *Purchase, g: *game.Game, input: controls.MenuInput, mouse: V, p: Panel, fade: f32) bool {
        buying.opacity = hud.fadeToward(buying.opacity, !buying.closing, fade);
        if (buying.closing) return false;
        var chosen = input.confirm;
        if (input.left or input.right or input.up or input.down) {
            buying.choice = calc.cycle(Choice, buying.choice, true);
            if (!chosen) sounds.emit(.menu_move);
        }
        for (choices) |choice| if (input.clicked(mouse, Purchase.choiceBounds(p, choice))) {
            buying.choice = choice;
            chosen = true;
        };
        if (input.backRequested()) {
            buying.choice = .cancel;
            chosen = true;
        }
        buying.closing = chosen;
        if (!chosen) return false;
        if (buying.choice == .allocate and g.allocatePassive(buying.id)) return true;
        sounds.emit(if (buying.choice == .allocate) .menu_denied else .menu_cancel);
        return false;
    }

    fn draw(buying: Purchase, font: rl.Font, p: Panel, pad: bool, alpha: f32) void {
        const shown = alpha * buying.opacity;
        if (shown == 0) return;
        const b = frame(p);
        hud.Dialog.draw(p.bounds(), b, shown);
        const title_text = text_format.Format("Allocate {s}?", .{rules.node_label_max});
        const cost_text = text_format.Format("{d} of {d} Fragments", .{ u16, u16 });
        var title_buf: title_text.Buffer = undefined;
        var cost_buf: cost_text.Buffer = undefined;
        const title = title_text.print(&title_buf, .{rules.nodes.get(buying.id).label});
        hud.center(font, title, b.x + b.width / 2, b.y + 26, 28, 0, faded(hud.ivory, shown));
        const cost = if (buying.cost) |cost|
            cost_text.print(&cost_buf, .{ cost.price, cost.fragments })
        else
            "Uses an unspent point";
        hud.center(font, cost, b.x + b.width / 2, b.y + 72, 22, 0, faded(hud.gild, shown));
        for (choices) |choice| button(font, Purchase.choiceBounds(p, choice), choice.label(), choice == buying.choice, shown);
        var row = hud.CommandRow{ .pad = pad };
        row.horizontal("Move");
        row.bind(bindings.confirm, buying.choice.label());
        row.bind(bindings.back, "Cancel");
        row.draw(.init(b.x, b.y + b.height - 52, b.width, 36), faded(hud.dim, shown));
    }
};

const crystal_haze = hud.ink;
const crystal_haze_depth: f32 = 0.72;
const crystal_haze_reach: f32 = 0.62;

const NodeAction = struct {
    refund: bool,
    blocked: ?[:0]const u8,

    fn forNode(page: Page, id: rules.NodeId, g: *const game.Game) ?NodeAction {
        if (page != .passives or id == .root or rules.nodes.get(id).planned()) return null;
        if (g.traveler.passives.has(id)) return .{
            .refund = true,
            .blocked = if (g.canRefundPassive(id)) null else if (!g.atCrystal()) "Rest at a crystal to refund" else "Other nodes depend on this one",
        };
        return .{
            .refund = false,
            .blocked = if (g.canAllocatePassive(id)) null else if (!g.atCrystal()) "Rest at a crystal to allocate" else if (!g.traveler.passives.reachable(id)) unreachable_node else "You need more Fragments",
        };
    }
};

pub const State = struct {
    purchase: ?Purchase = null,
    page: Page = .stats,
    gear: Gear = .{},
    items: Items = .{},
    bestiary: BestiaryPage = .{},
    focus: rules.NodeId = .root,
    message: ?[:0]const u8 = null,
    opacity: f32 = 0,
    closing: bool = false,
    outgoing: ?Page = null,
    page_opacity: f32 = 1,
    lens: Viewport = .{},
    drag: ?Drag = null,
    crystal_row: usize = 0,
    draft_life: u8 = rules.starting_flasks,
    memory_pick: bool = false,
    memory_row: usize = 0,
    stick_direction: ?V = null,
    stick_wait: f32 = 0,
    rest_vertical: controls.Repeat = .{},
    rest_horizontal: controls.Repeat = .{},

    const Drag = struct { start: V, previous: V, moved: bool = false };

    pub fn picking(s: *const State) bool {
        return s.gear.pick != null or s.memory_pick or s.items.modal();
    }

    pub fn open(page: Page) State {
        if (page.isTome()) sounds.emit(.open_tome);
        return .{ .page = page, .opacity = if (page == .crystal) 1 else 0 };
    }

    pub fn runsSeated(s: *const State, g: *const game.Game) bool {
        return !s.page.isTome() and g.resting != null;
    }

    pub fn openSpellPicker(s: *State, scrolls: rules.Scrolls, spell: ?rules.Spell) void {
        s.memory_pick = true;
        s.memory_row = 0;
        for (MemoryRow.list(scrolls).constSlice(), 0..) |row, i| if (row.spell == spell) {
            s.memory_row = i;
        };
    }

    pub fn cancelInteraction(s: *State) void {
        s.drag = null;
        s.stick_direction = null;
        s.rest_vertical = .{};
        s.rest_horizontal = .{};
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

    fn shownPage(s: *const State) Page {
        return s.outgoing orelse s.page;
    }

    pub fn panelBounds(s: *const State, view: hud.View) rl.Rectangle {
        return Panel.init(view, s.shownPage()).bounds();
    }

    fn selectPage(s: *State, page: Page) void {
        if (page == s.page) return;
        s.outgoing = s.outgoing orelse s.page;
        s.page = page;
        s.gear.cancel();
        s.message = null;
        s.cancelInteraction();
    }

    fn turnTo(s: *State, page: Page) void {
        if (page != s.page) sounds.emit(.menu_tab);
        s.selectPage(page);
    }

    pub fn update(s: *State, g: *game.Game, given: controls.Frame, size: V, filter: *const retro.Settings, dt: f32) bool {
        const frame: controls.Frame = if (!s.page.isTome() and g.restCurtain() > 0.5) .{ .pointer = given.pointer } else given;
        var input = frame.menu;
        if (s.page == .equipment or s.page == .items or s.page == .bestiary or (!s.page.isTome() and s.page != .passives)) {
            const vertical = s.rest_vertical.vertical(input, dt);
            const horizontal = s.rest_horizontal.horizontal(input, dt);
            input.up = vertical < 0;
            input.down = vertical > 0;
            input.left = horizontal < 0;
            input.right = horizontal > 0;
        }
        const view = hud.View.fromPixels(size);
        const mouse = view.toView(frame.pointer);
        var panel = Panel.init(view, s.shownPage());
        const fade_step = dt / hud.ui_fade;
        if (s.purchase) |*buying| {
            s.advancePage(fade_step);
            if (buying.step(g, input, mouse, panel, fade_step)) s.message = "Node allocated";
            if (buying.closing and buying.opacity == 0) s.purchase = null;
            return false;
        }
        s.gear.motion.advance(dt);
        s.items.advance(dt);
        const back = input.backRequested() or input.tome or input.clicked(mouse, panel.back());
        if (s.items.modal()) {
            s.advancePage(fade_step);
            s.opacity = hud.fadeToward(s.opacity, true, fade_step);
            const fresh = (controls.Axis{ .minus = frame.menu.left, .plus = frame.menu.right }).step();
            s.items.wheel(g, frame.wheel, panel.bounds());
            s.items.updateModal(g, input, fresh, back, mouse, panel.gridOrigin(), panel.bounds());
            return false;
        }
        if (back and !s.closing and s.page == .equipment and s.gear.pick != null) {
            s.gear.cancel();
            sounds.emit(.menu_cancel);
            s.cancelInteraction();
            return false;
        }
        if (!s.closing and back and !s.page.isTome() and s.page != .crystal) {
            if (s.page == .spells and s.memory_pick) {
                s.memory_pick = false;
            } else s.selectPage(.crystal);
            sounds.emit(.menu_cancel);
            return false;
        }
        if (back and !s.closing and s.page.isTome()) sounds.emit(.close_tome);
        s.closing = s.closing or back;
        if (s.closing and !s.page.isTome()) {
            s.advancePage(fade_step);
            g.leaveCrystal();
            return !g.crystalCloseUp();
        }
        s.opacity = hud.fadeToward(s.opacity, !s.closing, fade_step);
        if (s.closing) {
            if (s.opacity > 0) return false;
            g.finishTome();
            return true;
        }
        s.advancePage(fade_step);
        if (s.page.isTome()) {
            if (input.mouse_pressed) if (hud.pointedRow(mouse, tome_tabs.len, panel, Panel.tab)) |i| {
                s.turnTo(tome_tabs[i]);
                return false;
            };
            const turn = (controls.Axis{ .minus = input.page_left, .plus = input.page_right or input.part }).step();
            if (turn != 0) {
                s.turnTo(calc.stepIn(Page, &tome_tabs, s.page, turn > 0));
                return false;
            }
        }
        if (s.outgoing != null) return false;
        panel = Panel.init(view, s.page);
        switch (s.page) {
            .stats => {},
            .equipment => s.gear.update(g, input, mouse, panel.gridOrigin()),
            .items => {
                s.items.wheel(g, frame.wheel, panel.bounds());
                s.items.update(g, input, mouse, panel.gridOrigin());
            },
            .bestiary => s.bestiary.update(&g.traveler.bestiary, input, frame.wheel, mouse, panel.gridOrigin(), panel.edge()),
            .crystal => {
                const clicked = chooseRow(&s.crystal_row, input, mouse, panel, crystal_rows.len);
                if (input.confirm or clicked) {
                    const row = crystal_rows[s.crystal_row];
                    if (row != .leave) sounds.emit(.menu_confirm);
                    switch (row) {
                        .passives => s.selectPage(.passives),
                        .spells => s.selectPage(.spells),
                        .flasks => {
                            s.draft_life = g.traveler.flask_life;
                            s.selectPage(.flasks);
                        },
                        .leave => s.closing = true,
                    }
                }
            },
            .passives, .tome_tree => {
                if (s.updateBoard(panel, frame, mouse, filter, dt)) return false;
                if (s.treeDirection(frame, dt)) |move| s.selectNode(stepNode(s.focus, move));
                if (s.page == .passives and (input.confirm or input.clicked(mouse, panel.nodeAction()))) {
                    const action = NodeAction.forNode(s.page, s.focus, g) orelse return false;
                    s.message = action.blocked;
                    if (action.blocked == null) {
                        if (action.refund) {
                            if (g.refundPassive(s.focus)) s.message = "Point refunded";
                        } else {
                            s.purchase = .open(s.focus, g);
                            sounds.emit(.menu_confirm);
                        }
                    } else sounds.emit(.menu_denied);
                }
            },
            .spells => {
                if (s.memory_pick) {
                    const rows = MemoryRow.list(g.traveler.scrolls);
                    const clicked = chooseRow(&s.memory_row, input, mouse, panel, rows.len);
                    if (input.confirm or clicked) {
                        _ = g.memorize(rows.constSlice()[s.memory_row].spell);
                        s.memory_pick = false;
                    }
                } else if (input.confirm or input.clicked(mouse, panel.row(0))) {
                    s.openSpellPicker(g.traveler.scrolls, g.traveler.memorized);
                    sounds.emit(.menu_confirm);
                }
            },
            .flasks => {
                const inc = input.right or input.clicked(mouse, panel.flaskArrow(true));
                const dec = input.left or input.clicked(mouse, panel.flaskArrow(false));
                const delta = (controls.Axis{ .minus = dec, .plus = inc }).step();
                const life = std.math.clamp(@as(i16, s.draft_life) + delta, @as(i16, g.traveler.leastLifeFlasks()), @as(i16, g.traveler.flask_capacity));
                if (life != s.draft_life) sounds.emit(.menu_adjust);
                s.draft_life = @intCast(life);
                if (input.confirm or input.clicked(mouse, panel.applyFlasks())) {
                    const applied = g.allotFlasks(s.draft_life);
                    sounds.emit(if (applied) .set_flasks else .menu_denied);
                    if (applied) s.selectPage(.crystal);
                }
            },
        }
        return false;
    }

    fn treeDirection(s: *State, frame: controls.Frame, dt: f32) ?V {
        if (frame.tree_keys.x != 0 or frame.tree_keys.y != 0) return frame.tree_keys;
        const length = rl.math.vector2Length(frame.left_stick);
        if (length < tree_stick.release) s.stick_direction = null;
        if (length < tree_stick.press) return null;
        const dir = frame.left_stick.scale(1 / length);
        if (s.stick_direction == null or rl.math.vector2DotProduct(s.stick_direction.?, dir) < tree_stick.same_heading) {
            s.stick_direction = dir;
            s.stick_wait = tree_stick.repeat_delay;
            return dir;
        }
        s.stick_wait -= dt;
        if (s.stick_wait > 0) return null;
        s.stick_wait = tree_stick.repeat_interval;
        return dir;
    }

    fn updateBoard(s: *State, p: Panel, frame: controls.Frame, mouse: V, filter: *const retro.Settings, dt: f32) bool {
        const input = frame.menu;
        if (input.panel or input.clicked(mouse, p.fitTree())) {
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
            drag.moved = drag.moved or controls.draggedFrom(drag.start, mouse);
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
            const held_zoom = @as(f32, @floatFromInt(frame.tree_zoom)) * controls.stick_zoom * dt;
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
        sounds.emit(.menu_move);
        s.focus = id;
        s.message = null;
    }

    fn chooseRow(row: *usize, input: controls.MenuInput, mouse: V, panel: Panel, rows: usize) bool {
        if (input.mouse_pressed) if (hud.pointedRow(mouse, rows, panel, Panel.row)) |i| {
            row.* = i;
            return true;
        };
        const before = row.*;
        if (input.up != input.down) row.* = calc.wrapStep(before, rows, input.down);
        if (row.* != before and !input.confirm) sounds.emit(.menu_move);
        return false;
    }

    pub fn draw(s: *const State, font: rl.Font, g: *const game.Game, pad: bool, board: *board_art.Board, filter: *const retro.Settings, seconds: f32) !void {
        if (s.opacity == 0) return;
        const view = hud.View.screen();
        const alpha = s.opacity;
        const shown = s.shownPage();
        const p = Panel.init(view, shown);
        const page_alpha = alpha * s.page_opacity;
        const film = board_art.filmSettings(filter);
        if (shown.isTree() and page_alpha > 0) {
            const b = p.board();
            try board.prepare(g.traveler.passives, s.focus, s.lens, &film, view.toPixels(b));
        }
        _ = view.enter();
        defer rl.endMode2D();
        defer if (!shown.isTome()) hud_play.drawRestCurtain(g, view);
        if (shown.isTome()) hud.rect(0, 0, view.w, view.h, rl.Color.black.fade(0.72 * alpha)) else {
            const haze = crystal_haze.fade(crystal_haze_depth * alpha);
            rl.drawRectangleGradientEx(.init(0, 0, crystal_haze_reach * view.w, view.h), haze, haze, crystal_haze.fade(0), crystal_haze.fade(0));
        }
        hud.borderedPanel(p.bounds(), faded(hud.ink, alpha));
        var title_buf: hud.FittedName = undefined;
        const title_size = 42;
        const title = if (shown == .crystal and g.respawn != null and g.respawn.?.crystal_name.len != 0)
            hud.fitName(font, &title_buf, g.respawn.?.crystal_name.constSlice(), p.edge() - p.left(), title_size)
        else if (shown.isTome()) "Tome" else pageName(shown);
        hud.label(font, title, p.left(), p.y + 23, title_size, 0, faded(hud.ivory, alpha));
        hud.rule(p.left(), p.y + 84, p.edge(), faded(hud.bronze, alpha));
        if (shown.isTome()) {
            for (tome_tabs, 0..) |page, i| button(font, p.tab(i), pageName(page), page == shown, alpha);
        }
        const node_action = NodeAction.forNode(shown, s.focus, g);
        const covered = if (s.purchase) |buying| buying.opacity else s.items.coverOpacity();
        const footer_alpha = page_alpha * (1 - covered);
        if (footer_alpha > 0) s.drawCommands(shown, g, p, pad, footer_alpha, node_action);
        if (shown.isTree() and page_alpha > 0) {
            board.screen.presentGraphic(&film, seconds, p.board(), page_alpha);
            s.drawTree(font, g, p, shown == .tome_tree, page_alpha, node_action);
            if (s.purchase) |buying| buying.draw(font, p, pad, page_alpha);
        } else {
            s.drawPage(shown, font, g, p, page_alpha);
            if (shown == .items) s.items.drawDialog(font, p.bounds(), pad, page_alpha);
        }
    }

    fn drawCommands(s: *const State, page: Page, g: *const game.Game, p: Panel, pad: bool, alpha: f32, node_action: ?NodeAction) void {
        const footer = p.footer();
        hud.rule(footer.x, footer.y - 6, p.edge(), faded(hud.bronze, alpha));
        const cancel = (page == .spells and s.memory_pick) or (page == .equipment and s.gear.pick != null) or (page == .items and s.items.modal());
        const back = if (page == .crystal) bindings.back.with(pad, "Leave") else if (cancel) bindings.back.with(pad, "Cancel") else bindings.back.prompt(pad);
        hud.CommandRow.single(p.back(), back, faded(hud.dim, alpha));
        var row = hud.CommandRow{ .pad = pad };
        switch (page) {
            .equipment => s.gear.commands(&row, g),
            .items => s.items.commands(&row, g),
            .bestiary => s.bestiary.commands(&row, &g.traveler.bestiary, p.gridOrigin(), p.edge()),
            .stats => {},
            .crystal => {
                row.vertical("Move");
                row.bind(bindings.confirm, "Select");
            },
            .flasks => {
                if (g.traveler.hasManaFlask()) row.horizontal("Adjust");
                if (g.atCrystal()) row.bind(bindings.confirm, "Apply");
            },
            .spells => {
                if (s.memory_pick) row.vertical("Move");
                row.bind(bindings.confirm, if (!s.memory_pick) "Change spell" else if (MemoryRow.list(g.traveler.scrolls).constSlice()[s.memory_row].spell == null) "Clear slot" else "Memorize");
            },
            .passives, .tome_tree => {
                row.action(if (pad) Icon.ls.text() else Icon.arrows.text(), "Select node");
                if (node_action) |action| {
                    if (action.blocked == null) row.bind(bindings.confirm, if (action.refund) "Refund" else "Allocate");
                }
                row.action(if (pad) Icon.rs.text() else controls.drag_glyph, "Pan");
                row.action(if (pad) controls.dpad_glyphs.vertical else Icon.wheel.text(), "Zoom");
                row.bind(bindings.panel, "Fit view");
            },
        }
        if (page.isTome() and !s.items.modal()) row.action(bindings.pages.hint(pad), "Switch page");
        row.draw(.init(footer.x + button_width, footer.y, footer.width - button_width, footer.height), faded(hud.dim, alpha));
    }

    fn drawPage(s: *const State, page: Page, font: rl.Font, g: *const game.Game, p: Panel, alpha: f32) void {
        if (alpha == 0) return;
        const ivory = faded(hud.ivory, alpha);
        const dim = faded(hud.dim, alpha);
        switch (page) {
            .stats => drawStats(font, g, p, alpha),
            .equipment => s.gear.draw(font, g, p.gridOrigin(), p.right(), alpha),
            .items => s.items.draw(font, g, p.gridOrigin(), p.right(), alpha),
            .bestiary => s.bestiary.draw(font, &g.traveler.bestiary, p.gridOrigin(), p.edge(), alpha),
            .passives, .tome_tree => {},
            .crystal => drawRestRows(font, p, crystal_rows, s.crystal_row, alpha),
            .spells => {
                const memorized = MemoryRow{ .spell = g.traveler.memorized };
                const rows = MemoryRow.list(g.traveler.scrolls);
                if (s.memory_pick) {
                    drawRestRows(font, p, rows.constSlice(), s.memory_row, alpha);
                } else {
                    button(font, p.row(0), memorized.label(), true, alpha);
                    hud.label(font, "Spell slot", p.left(), p.y + 181, 21, 0, dim);
                }
                if ((if (s.memory_pick) rows.constSlice()[s.memory_row] else memorized).spell) |spell| {
                    hud.label(font, spell.name(), p.right(), p.y + 138, 28, 0, ivory);
                    var notes: SpellNotes = undefined;
                    for (notes.write(&g.traveler, spell), 0..) |line, i| {
                        hud.label(font, line, p.right(), p.y + 185 + 31 * @as(f32, @floatFromInt(i)), hud.fitSize(font, line, 21, side_width), 0, dim);
                    }
                }
            },
            .flasks => {
                const life_text = text_format.Format("Life flask  {d}", .{u8});
                const mana_text = text_format.Format("Mana flask  {d}", .{u8});
                var life_buf: life_text.Buffer = undefined;
                var mana_buf: mana_text.Buffer = undefined;
                const life = life_text.print(&life_buf, .{s.draft_life});
                const mana = mana_text.print(&mana_buf, .{g.traveler.flask_capacity - s.draft_life});
                button(font, p.row(0), life, true, alpha);
                button(font, p.row(1), mana, false, alpha);
                if (g.traveler.hasManaFlask()) {
                    button(font, p.flaskArrow(false), "<", s.draft_life > g.traveler.leastLifeFlasks(), alpha);
                    button(font, p.flaskArrow(true), ">", s.draft_life < g.traveler.flask_capacity, alpha);
                }
                button(font, p.applyFlasks(), "Apply", g.atCrystal(), alpha);
            },
        }
    }

    fn drawTree(s: *const State, font: rl.Font, g: *const game.Game, p: Panel, preview: bool, alpha: f32, node_action: ?NodeAction) void {
        const bounds = p.board();
        for (std.enums.values(rules.Branch)) |branch| {
            const t = branch_titles.get(branch) orelse continue;
            hud.center(font, t.attribute.name(), bounds.x + t.x, bounds.y + bounds.height + 2, 17, 0, faded(@import("wardrobe.zig").hexColor(t.ink, 255), alpha));
        }
        const summary_text = text_format.Format("Level {d}   /   {d} {s}", .{ usize, u16, hud_loot.fragment_label_max });
        var summary: summary_text.Buffer = undefined;
        const text = summary_text.print(&summary, .{ g.traveler.passives.level(), g.traveler.fragments, hud_loot.fragmentLabel(g.traveler.fragments) });
        hud.label(font, text, p.right(), p.y + 120, 24, 0, faded(hud.gild, alpha));
        if (g.traveler.passives.unspent > 0) {
            const unspent_text = text_format.Format("{d} unspent", .{u8});
            var points: unspent_text.Buffer = undefined;
            const unspent = unspent_text.print(&points, .{g.traveler.passives.unspent});
            hud.label(font, unspent, p.right(), p.y + 150, 20, 0, faded(hud.dim, alpha));
        }
        const node = rules.nodes.get(s.focus);
        hud.label(font, node.label, p.right(), p.y + 185, 31, 0, faded(hud.ivory, alpha));
        if (node.bonus) |b| {
            var bonus: rules.Bonus.Text.Buffer = undefined;
            hud.label(font, b.print(&bonus), p.right(), p.y + 232, 21, 0, faded(hud.ivory, alpha));
        } else if (s.focus == .root) {
            hud.label(font, "Starting point", p.right(), p.y + 232, 21, 0, faded(hud.ivory, alpha));
        }
        var status_y: f32 = 270;
        if (node.capstone) |capstone| {
            var y: f32 = if (node.bonus == null) 232 else 259;
            for (capstone.description()) |line| {
                hud.label(font, line, p.right(), p.y + y, 19, 0, faded(hud.gild, alpha));
                y += 21;
            }
            status_y = @max(328, y + 6);
        }
        const owned = g.traveler.passives.has(s.focus);
        const status: [:0]const u8 = if (node.planned()) "Planned effect" else if (owned) "Owned" else if (g.traveler.passives.reachable(s.focus)) "Reachable" else unreachable_node;
        hud.label(font, status, p.right(), p.y + status_y, 22, 0, faded(hud.dim, alpha));
        const at_crystal = g.atCrystal();
        if (node_action) |choice| {
            const active = choice.blocked == null;
            const cost_text = text_format.Format("Spend {d} Fragments", .{u16});
            var cost: cost_text.Buffer = undefined;
            const action = if (owned) "Refund point" else if (g.traveler.passives.unspent > 0) "Allocate point" else cost_text.print(&cost, .{g.traveler.passives.price()});
            button(font, p.nodeAction(), action, active, alpha);
        }
        if (s.message) |msg| {
            hud.label(font, msg, p.right(), p.y + 462, 19, 0, faded(hud.gild, alpha));
        } else if (preview or !at_crystal) hud.label(font, "Rest at a crystal to make changes", p.right(), p.y + 462, 19, 0, faded(hud.dim, alpha));
        button(font, p.fitTree(), "Fit view", true, alpha);
    }
};

fn drawStats(font: rl.Font, g: *const game.Game, p: Panel, alpha: f32) void {
    const left = p.left();
    const right = p.right();
    hud.label(font, "Attributes", left, p.y + 111, 24, 0, faded(hud.gild, alpha));
    hud.label(font, "Resources", right, p.y + 111, 24, 0, faded(hud.gild, alpha));
    const attrs = comptime std.enums.values(rules.Attribute);
    inline for (attrs, 0..) |attr, i| {
        statLine(font, left, right - 86, p.y + 151 + 49 * @as(f32, @floatFromInt(i)), attr.name(), "{d}", .{@field(g.traveler.stats, @tagName(attr))}, alpha);
    }
    const edge = p.edge();
    statLine(font, right, edge, p.y + 151, "Health", "{d} / {d}", .{ g.traveler.hp, g.traveler.stats.maxHp() }, alpha);
    statLine(font, right, edge, p.y + 200, "Stamina", "{d:.0} / {d:.0}", .{ g.traveler.stamina, g.traveler.stats.maxStamina() }, alpha);
    statLine(font, right, edge, p.y + 249, "Mana", "{d:.0} / {d:.0}", .{ g.traveler.mana, g.traveler.stats.maxMana() }, alpha);
    statLine(font, right, edge, p.y + 298, "Fragments", "{d}", .{g.traveler.fragments}, alpha);
}

fn statLine(font: rl.Font, x: f32, right: f32, y: f32, label: [:0]const u8, comptime format: []const u8, args: anytype, alpha: f32) void {
    const value_text = text_format.Format(format, text_format.numberTypes(@TypeOf(args)));
    var buf: value_text.Buffer = undefined;
    const value = value_text.print(&buf, args);
    hud.label(font, label, x, y + 9, 24, 0, faded(hud.dim, alpha));
    hud.right(font, value, right, y + 9, 24, 0, faded(hud.ivory, alpha));
    hud.rule(x, y + 47, right, faded(hud.bronze, 0.55 * alpha));
}

fn fillFor(active: bool, alpha: f32) rl.Color {
    return if (active) hud.bronze.fade(0.40 * alpha) else rl.Color.black.fade(0.22 * alpha);
}

pub fn button(font: rl.Font, bounds: rl.Rectangle, text: [:0]const u8, active: bool, alpha: f32) void {
    rl.drawRectangleRec(bounds, fillFor(active, alpha));
    hud.center(font, text, bounds.x + bounds.width / 2, bounds.y + (bounds.height - 23) / 2, 21, 0, faded(if (active) hud.ivory else hud.dim, alpha));
}

const SpellNotes = struct {
    const cost_text = text_format.Format("Uses {d} stamina and {d} mana.", .{ f32, f64 });
    const damage_text = text_format.Format("Deals {d} wand or {d} staff damage.", .{ f64, f64 });

    cost: cost_text.Buffer,
    damage: damage_text.Buffer,

    fn write(notes: *SpellNotes, hero: *const game.Traveler, spell: rules.Spell) [3][:0]const u8 {
        const base = hero_action.spellTuning(spell).damage;
        const shown = text_format.tenths;
        return .{
            "Cast through a wand or staff.",
            cost_text.print(&notes.cost, .{ hero_action.cast_stamina, shown(game_attack.spellManaCost(hero, spell)) }),
            damage_text.print(&notes.damage, .{ shown(hero.previewDamage(.wand, base.wand, hero.loadout)), shown(hero.previewDamage(.staff, base.staff, hero.loadout)) }),
        };
    }
};

test "the spell page states what the hero's own cast costs and deals" {
    var hero = game.Traveler{};
    var notes: SpellNotes = undefined;
    const plain = notes.write(&hero, .firebolt);
    try std.testing.expectEqualStrings(std.fmt.comptimePrint("Uses {d} stamina and {d} mana.", .{ hero_action.cast_stamina, hero_action.firebolt.mana }), plain[1]);
    try std.testing.expectEqualStrings(std.fmt.comptimePrint("Deals {d} wand or {d} staff damage.", .{ hero_action.firebolt.damage.wand, hero_action.firebolt.damage.staff }), plain[2]);
    hero.loadout.put(.right, 0, .wand);
    hero.loadout.put(.left, 0, .moth_lantern);
    hero.buffs.wax = 1;
    try std.testing.expectEqualStrings(std.fmt.comptimePrint("Deals {d} wand or {d} staff damage.", .{ hero_action.firebolt.damage.wand + hero_action.moth_damage, hero_action.firebolt.damage.staff }), notes.write(&hero, .firebolt)[2]);
    hero.loadout = .{};
    hero.stats.modifiers = rules.maximum_bonuses.modifiers;
    var buf: [96]u8 = undefined;
    const trained = notes.write(&hero, .firebolt);
    try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buf, "Uses {d} stamina and {d} mana.", .{ hero_action.cast_stamina, text_format.tenths(hero_action.firebolt.mana * hero.stats.factor(.mana_cost)) }), trained[1]);
    try std.testing.expect(hero.stats.factor(.mana_cost) < 1);
    try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buf, "Deals {d} wand or {d} staff damage.", .{ text_format.tenths(hero.stats.weaponDamage(.wand, hero_action.firebolt.damage.wand)), text_format.tenths(hero.stats.weaponDamage(.staff, hero_action.firebolt.damage.staff)) }), trained[2]);
}

fn drawRestRows(font: rl.Font, p: Panel, rows: anytype, selection: usize, alpha: f32) void {
    for (rows, 0..) |row, i| {
        const bounds = p.row(i);
        rl.drawRectangleRec(bounds, fillFor(selection == i, alpha));
        hud.label(font, row.label(), bounds.x + 16, bounds.y + 13, 23, 0, faded(if (selection == i) hud.ivory else hud.dim, alpha));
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

test "passive branch labels clear the command row" {
    for ([_]Page{ .passives, .tome_tree }) |page| {
        const p = Panel.init(hud.View.fromPixels(hud.View.reference), page);
        try std.testing.expect(p.board().y + p.board().height + 2 + 17 < p.footer().y - 6);
    }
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
    const size = @import("menu.zig").min_window;
    const view = hud.View.fromPixels(size);
    const p = Panel.init(view, .equipment);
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
    try std.testing.expectEqual(rules.Loadout{}, g.traveler.loadout);
    try std.testing.expect(!s.update(&g, .{ .menu = .{ .back = true }, .pointer = pointer }, size, &.{}, half));
    try std.testing.expectEqual(@as(f32, 0.5), s.opacity);
    try std.testing.expect(s.update(&g, .{ .menu = .{}, .pointer = pointer }, size, &.{}, half));
}

test "Tome buttons answer where the outgoing page still draws them" {
    const size = hud.View.reference;
    const view = hud.View.fromPixels(size);
    const shown = Panel.init(view, .equipment);
    const next = Panel.init(view, .tome_tree);
    const at = v(shown.back().x + shown.back().width / 2, shown.back().y + shown.back().height / 2);
    try std.testing.expect(!rl.checkCollisionPointRec(at, next.back()));
    var s = State{ .page = .equipment };
    var g = game.Game{};
    s.selectPage(.tome_tree);
    _ = s.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = at.scale(view.scale) }, size, &.{}, hud.ui_fade / 4);
    try std.testing.expect(s.closing);
}

test "a pointer opens the slot under it and cancel leaves both hands untouched" {
    const size = v(1920, 1080);
    const view = hud.View.fromPixels(size);
    const p = Panel.init(view, .equipment);
    var g = game.Game{};
    var state = State{ .page = .equipment };
    const at = v(p.left() + 150, p.y + 170).scale(view.scale);
    _ = state.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = at }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(@as(usize, 1), state.gear.slot);
    _ = state.update(&g, .{ .menu = .{ .right = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(@as(?usize, 2), state.gear.pick);
    _ = state.update(&g, .{ .menu = .{ .back = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expect(!state.closing and state.gear.pick == null);
    try std.testing.expectEqual(rules.Loadout{}, g.configuredLoadout());
}

test "a drawn bow locks equipment through release" {
    const area = try @import("arena.zig").testArena();
    defer area.destroy();
    var g = game.Game.with(.{ .loadout = rules.Loadout{ .right_slot = 1 } }, area);
    defer g.deinit();
    g.clearFoes();
    g.update(.{ .heavy = true }, area);
    try std.testing.expectEqual(hero_action.Action.charged_shot, g.current.action);
    const arrows = g.traveler.arrows;

    var state = State{ .page = .equipment, .gear = .{ .slot = 1 } };
    _ = state.update(&g, .{ .menu = .{ .confirm = true } }, hud.View.reference, &.{}, hud.ui_fade);
    _ = state.update(&g, .{ .menu = .{ .right = true }, .pointer = v(0, 0) }, hud.View.reference, &.{}, hud.ui_fade);
    _ = state.update(&g, .{ .menu = .{ .confirm = true } }, hud.View.reference, &.{}, hud.ui_fade);
    try std.testing.expect(state.gear.pick == null and g.pending_loadout == null);
    try std.testing.expectEqual(rules.Item.bow, g.character().loadout.item(.right, 1));
    for (0..@as(usize, @intFromFloat(1 / sim_time.tick))) |_| {
        if (g.current.action == .idle) break;
        try std.testing.expectEqual(rules.Item.bow, g.weapon());
        try std.testing.expectEqual(@as(f32, 1), g.heldForHand(.right).?.opacity);
        g.update(.{}, area);
    }
    try std.testing.expectEqual(arrows - 1, g.traveler.arrows);
    try std.testing.expectEqual(hero_action.Action.idle, g.current.action);
    g.update(.{}, area);
    try std.testing.expectEqual(rules.Item.bow, g.weapon());
}

test "inspecting a gem is free and confirming spends fragments only at a crystal" {
    const size = hud.View.reference;
    const p = Panel.init(hud.View.fromPixels(size), .passives);
    const price = (rules.Tree{}).price();
    var g = game.Game{ .traveler = .{ .fragments = 2 * price } };
    var s = State{ .page = .passives };
    _ = s.update(&g, .{ .tree_keys = v(1, 0) }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(rules.NodeId.dexterity, s.focus);
    _ = s.update(&g, .{ .menu = .{ .confirm = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expect(!g.traveler.passives.has(.dexterity));
    @import("game_fixture.zig").seatedAtCrystal(&g);
    var preview = State{ .page = .tome_tree, .focus = .strength };
    _ = preview.update(&g, .{ .menu = .{ .confirm = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expect(!g.traveler.passives.has(.strength));
    _ = s.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = p.node(s.lens, .strength) }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(rules.NodeId.strength, s.focus);
    const confirm: controls.Frame = .{ .menu = .{ .confirm = true } };
    var purchase = Purchase.open(.strength, &g);
    const cancel = Purchase.choiceBounds(p, .cancel);
    try std.testing.expect(!purchase.step(&g, .{ .mouse_pressed = true, .right = true }, v(cancel.x + 1, cancel.y + 1), p, 1));
    try std.testing.expect(purchase.closing and !g.traveler.passives.has(.strength) and g.traveler.fragments == 2 * price);
    for ([_]controls.MenuInput{ .{ .back = true }, .{ .right = true } }) |refusal| {
        _ = s.update(&g, confirm, size, &.{}, hud.ui_fade);
        _ = s.update(&g, .{ .menu = refusal }, size, &.{}, hud.ui_fade / 2);
        if (!refusal.back) _ = s.update(&g, confirm, size, &.{}, hud.ui_fade);
        try std.testing.expect(s.purchase.?.closing and !s.closing);
        _ = s.update(&g, .{}, size, &.{}, hud.ui_fade);
        try std.testing.expect(s.purchase == null and s.page == .passives);
        try std.testing.expect(!g.traveler.passives.has(.strength) and g.traveler.fragments == 2 * price);
    }
    _ = s.update(&g, confirm, size, &.{}, hud.ui_fade);
    try std.testing.expect(!g.traveler.passives.has(.strength));
    _ = s.update(&g, .{}, size, &.{}, hud.ui_fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), s.purchase.?.opacity, 0.001);
    const quoted = s.purchase.?.cost.?;
    try std.testing.expectEqual(price, quoted.price);
    _ = s.update(&g, confirm, size, &.{}, hud.ui_fade);
    try std.testing.expect(g.traveler.passives.has(.strength));
    try std.testing.expectEqual(quoted, s.purchase.?.cost.?);
    _ = s.update(&g, .{}, size, &.{}, hud.ui_fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), s.purchase.?.opacity, 0.001);
    _ = s.update(&g, .{}, size, &.{}, hud.ui_fade);
    try std.testing.expect(s.purchase == null and g.traveler.passives.has(.strength));
    try std.testing.expectEqual(price, g.traveler.fragments);
    _ = s.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = v(p.nodeAction().x + 1, p.nodeAction().y + 1) }, size, &.{}, hud.ui_fade);
    try std.testing.expect(!g.traveler.passives.has(.strength) and g.traveler.passives.unspent == 1);
    _ = s.update(&g, confirm, size, &.{}, hud.ui_fade);
    const allocate = Purchase.choiceBounds(p, .allocate);
    _ = s.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = v(allocate.x + 1, allocate.y + 1) }, size, &.{}, hud.ui_fade);
    try std.testing.expect(g.traveler.passives.has(.strength) and g.traveler.passives.unspent == 0);
    try std.testing.expectEqual(price, g.traveler.fragments);
}

test "the passive page finishes fading in behind a purchase opened during the fade" {
    const size = hud.View.reference;
    var g = game.Game{ .traveler = .{ .fragments = (rules.Tree{}).price() } };
    @import("game_fixture.zig").seatedAtCrystal(&g);
    var s = State{ .page = .passives, .focus = .strength, .page_opacity = 0 };
    _ = s.update(&g, .{ .menu = .{ .confirm = true } }, size, &.{}, hud.ui_fade / 4);
    try std.testing.expect(s.purchase != null and s.page_opacity < 0.5);
    _ = s.update(&g, .{}, size, &.{}, hud.ui_fade / 4);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), s.page_opacity, 0.001);
    _ = s.update(&g, .{}, size, &.{}, hud.ui_fade);
    try std.testing.expect(s.purchase != null and s.page_opacity == 1);
}

test "leaving the crystal finishes the fade out of the submenu behind it" {
    const size = hud.View.reference;
    var g = game.Game{};
    @import("game_fixture.zig").seatedAtCrystal(&g);
    var s = State{ .page = .flasks };
    const back = controls.Frame{ .menu = .{ .back = true } };
    _ = s.update(&g, back, size, &.{}, hud.ui_fade / 4);
    _ = s.update(&g, back, size, &.{}, hud.ui_fade / 4);
    try std.testing.expect(s.closing and s.shownPage() == .flasks);
    for (0..8) |_| _ = s.update(&g, .{}, size, &.{}, hud.ui_fade / 4);
    try std.testing.expect(s.shownPage() == .crystal and s.page_opacity == 1);
}

test "crystal submenus stage flasks and confirm spell memory" {
    const size = hud.View.reference;
    const confirm: controls.Frame = .{ .menu = .{ .confirm = true } };
    const back: controls.Frame = .{ .menu = .{ .back = true } };
    const area = try @import("arena.zig").testArena();
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    @import("game_fixture.zig").seatedAtCrystal(&g);

    var locked = State{ .page = .flasks };
    _ = locked.update(&g, .{ .menu = .{ .left = true } }, size, &.{}, hud.ui_fade);
    _ = sounds.takeLatest();
    _ = locked.update(&g, confirm, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(.set_flasks, sounds.takeLatest().?);
    try std.testing.expect(g.traveler.flask_life == g.traveler.flask_capacity and g.traveler.mana_flasks == 0);

    try std.testing.expect(@import("game_hero.zig").acquire(&g.traveler, .one(.empty_flask)));
    var flasks = State{ .page = .flasks, .draft_life = g.traveler.flask_life };
    _ = flasks.update(&g, .{ .menu = .{ .left = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(@as(u8, 2), g.traveler.flask_life);
    try std.testing.expectEqual(.menu_adjust, sounds.takeLatest().?);
    _ = flasks.update(&g, confirm, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(.set_flasks, sounds.takeLatest().?);
    try std.testing.expect(flasks.page == .crystal and g.traveler.life_flasks == 1 and g.traveler.mana_flasks == 1);

    var spells = State{ .page = .spells };
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, .{ .menu = .{ .down = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(.menu_move, sounds.takeLatest().?);
    _ = spells.update(&g, back, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(.menu_cancel, sounds.takeLatest().?);
    try std.testing.expect(spells.page == .spells and !spells.memory_pick and g.traveler.memorized == null);
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, .{ .menu = .{ .down = true } }, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(@as(?rules.Spell, .firebolt), g.traveler.memorized);
    try std.testing.expectEqual(.memorize_spell, sounds.takeLatest().?);
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, .{ .menu = .{ .up = true } }, size, &.{}, hud.ui_fade);
    _ = spells.update(&g, confirm, size, &.{}, hud.ui_fade);
    try std.testing.expect(g.traveler.memorized == null);

    try std.testing.expect(g.atCrystal());
}

test "the spell list offers only spells whose scrolls were collected" {
    const area = try @import("arena.zig").testArena();
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    @import("game_fixture.zig").seatedAtCrystal(&g);
    g.traveler.scrolls = .{};
    const confirm: controls.Frame = .{ .menu = .{ .confirm = true } };
    var spells = State{ .page = .spells };
    _ = spells.update(&g, confirm, hud.View.reference, &.{}, hud.ui_fade);
    _ = spells.update(&g, .{ .menu = .{ .down = true } }, hud.View.reference, &.{}, hud.ui_fade);
    _ = spells.update(&g, confirm, hud.View.reference, &.{}, hud.ui_fade);
    try std.testing.expect(g.traveler.memorized == null and !g.memorize(.firebolt));

    try std.testing.expect(@import("game_hero.zig").acquire(&g.traveler, .one(.firebolt_scroll)));
    _ = spells.update(&g, confirm, hud.View.reference, &.{}, hud.ui_fade);
    _ = spells.update(&g, .{ .menu = .{ .down = true } }, hud.View.reference, &.{}, hud.ui_fade);
    _ = spells.update(&g, confirm, hud.View.reference, &.{}, hud.ui_fade);
    try std.testing.expectEqual(@as(?rules.Spell, .firebolt), g.traveler.memorized);
}

test "leaving follows flask allotment on the crystal menu for navigation and clicks" {
    try std.testing.expectEqualSlices(CrystalRow, &.{ .passives, .spells, .flasks, .leave }, crystal_rows);
    const area = try @import("arena.zig").testArena();
    defer area.destroy();
    const size = hud.View.reference;
    const panel = Panel.init(hud.View.fromPixels(size), .crystal);
    const leave = panel.row(@intFromEnum(CrystalRow.leave));
    try std.testing.expect(leave.y + leave.height < panel.footer().y);
    for ([_]bool{ false, true }) |click| {
        var g = game.Game.fresh(area);
        defer g.deinit();
        @import("game_fixture.zig").seatedAtCrystal(&g);
        var menu = State{ .page = .crystal };
        if (click) {
            _ = menu.update(&g, .{ .menu = .{ .mouse_pressed = true }, .pointer = v(leave.x + 4, leave.y + 4) }, size, &.{}, hud.ui_fade);
        } else {
            menu.crystal_row = @intFromEnum(CrystalRow.flasks);
            _ = menu.update(&g, .{ .menu = .{ .down = true } }, size, &.{}, hud.ui_fade);
            _ = menu.update(&g, .{ .menu = .{ .confirm = true } }, size, &.{}, hud.ui_fade);
        }
        try std.testing.expect(menu.closing and crystal_rows[menu.crystal_row] == .leave);
        for (0..sim_time.ticksOf(2)) |_| {
            if (menu.update(&g, .{}, size, &.{}, sim_time.tick)) break;
            g.update(.{}, area);
        } else return error.CrystalDidNotClose;
        try std.testing.expect(g.resting.?.rising != null and g.restCurtain() > 0.99);
    }
}

test "both page buttons turn the Tome either way round and an open item menu holds the page" {
    const size = hud.View.reference;
    var g = game.Game{ .traveler = .{ .pouch = .{ .counts = .{ .cracked_fragment = 4 } } } };
    var s = State{};
    const right = controls.Frame{ .menu = .{ .page_right = true, .part = true } };
    const left = controls.Frame{ .menu = .{ .page_left = true } };
    for ([_]controls.Frame{ right, left }) |turn| {
        for (0..tome_tabs.len) |i| {
            _ = s.update(&g, turn, size, &.{}, hud.ui_fade);
            const at = if (turn.menu.page_right) i + 1 else tome_tabs.len - 1 - i;
            try std.testing.expectEqual(tome_tabs[at % tome_tabs.len], s.page);
        }
    }
    s = .{ .page = .items };
    _ = s.update(&g, .{ .menu = .{ .confirm = true } }, size, &.{}, hud.ui_fade);
    try std.testing.expect(s.picking());
    _ = s.update(&g, right, size, &.{}, hud.ui_fade);
    try std.testing.expectEqual(Page.items, s.page);
    _ = s.update(&g, .{ .menu = .{ .back = true } }, size, &.{}, hud.ui_fade);
    _ = s.update(&g, .{}, size, &.{}, hud.ui_fade);
    try std.testing.expect(!s.picking() and !s.closing);
}
