const placement = @import("placement.zig");
const calc = @import("calc.zig");
const std = @import("std");
const text_format = @import("text_format.zig");
const rl = @import("raylib");
const hud = @import("hud.zig");
const controls = @import("controls.zig");
const hero_view = @import("hero_view.zig");
const wardrobe = @import("wardrobe.zig");
const gen = @import("generation.zig");
const editor = @import("editor.zig");
const MenuInput = controls.MenuInput;
const Pattern = wardrobe.Pattern;
const Part = wardrobe.Part;
const Slider = wardrobe.Slider;
const Model = wardrobe.Model;
const Looks = wardrobe.Looks;
const toByte = calc.toByte;
const patterns = std.enums.values(Pattern);
const v2 = rl.Vector2.init;
const ui = @import("editor_ui.zig");
const Hover = @import("editor_tip.zig").Hover;
const Size = ui.Size;
const inspector_w = ui.inspector_w;
const inspectorX = ui.inspectorX;
const forest = ui.forest;
const moss_ink = ui.moss_ink;
const pen = ui.pen;
const rule = ui.rule;
const button = ui.button;
const text = ui.text;
const top = ui.inspector_body_y + 16;

pub const Panel = enum {
    color,
    texture,
    finish,
    variation,
    strata,

    fn available(part: Part) []const Panel {
        if (part.colorOnly()) return &.{.color};
        if (part.fogDoor()) return &.{ .color, .texture };
        if (part.varied()) return &.{ .color, .texture, .finish, .variation };
        return if (part.layered()) &.{ .color, .texture, .finish, .strata } else &.{ .color, .texture, .finish };
    }

    fn groups(p: Panel) []const SliderGroup {
        return switch (p) {
            .color => &.{ grade_group, rgb_group },
            .texture => &.{texture_group},
            .finish => &.{finish_group},
            .variation => &.{variation_group},
            .strata => &.{strata_group},
        };
    }

    pub fn sliders(p: Panel) []const Slider {
        return switch (p) {
            inline else => |panel| comptime blk: {
                var all: []const Slider = &.{};
                for (panel.groups()) |group| all = all ++ group.sliders;
                const flat = all[0..all.len].*;
                break :blk &flat;
            },
        };
    }
};

test "every slider has a row on some panel" {
    for (std.enums.values(Slider)) |slider| {
        const shown = for (std.enums.values(Panel)) |panel| {
            if (std.mem.indexOfScalar(Slider, panel.sliders(), slider) != null) break true;
        } else false;
        try testing.expect(shown);
    }
}

fn variationHeading(model: Model) ?[:0]const u8 {
    @setEvalBranchQuota(comptime 100 * std.enums.values(Model).len);
    return switch (model) {
        inline else => |m| if (comptime !hasVariedPart(m)) null else switch (m) {
            .grass => "Across tufts",
            .mushroom_cluster => "Across clusters",
            .puffballs => "Across puffballs",
            .broadcap => "Across broadcaps",
            .luido => "Across Luido",
            .wunda => "Across Wunda",
            .wolf => "Across wolves",
            .wagon => "Across wagons",
            .tent => "Across tents",
            .campfire => "Across campfires",
            .smoldering_campfire => "Across smoldering campfires",
            .lantern_post => "Across lantern posts",
            .log_seat => "Across log seats",
            .sack => "Across sacks",
            .weapon_rack => "Across weapon racks",
            .goods_table => "Across goods tables",
            .huddled_corpse => "Across huddled corpses",
            .lying_corpse => "Across lying corpses",
            .pointing_corpse => "Across pointing corpses",
            .huddled_skeleton => "Across huddled skeletons",
            .lying_skeleton => "Across lying skeletons",
            .pointing_skeleton => "Across pointing skeletons",
            .bedroll => "Across bedrolls",
            .ricochet_stone => "Across ricochet stones",
            .hook_pole => "Across hook-poles",
            .small_snag => "Across small snags",
            .large_tombstone => "Across large tombstones",
            .small_tombstone => "Across small tombstones",
            .crumbled_tombstone => "Across crumbled tombstones",
            .broken_wagon => "Across broken wagons",
            .candles => "Across candles",
            .melting_candles => "Across melting candles",
            .candelabra => "Across candelabras",
            .ritual_stand => "Across ritual stands",
            .explosive_barrel => "Across explosive barrels",
            .bellcap => "Across bellcaps",
            .tablecap => "Across tablecaps",
            .snag => "Across snags",
            .fungal_snag => "Across fungal snags",
            .arch => "Across arches",
            .pier => "Across piers",
            .wall => "Across walls",
            .gate => "Across gateways",
            .brazier => "Across braziers",
            .standing_torch => "Across standing torches",
            .wall_torch => "Across wall torches",
            .frost_bowl => "Across frost bowls",
            .tree => "Across trees",
            .bush => "Across bushes",
            .trunk_bridge => "Across trunk bridges",
            .snag_bridge => "Across snag bridges",
            .stalagmite => "Across stalagmites",
            .rock_shelf => "Across shelves",
            .basalt_columns => "Across basalt columns",
            .basalt_column => "Across single columns",
            .basalt_row => "Across basalt rows",
            .basalt_trio => "Across basalt trios",
            .basalt_stubs => "Across basalt stubs",
            .crystal_spire => "Across spires",
            .crystal_crown => "Across crowns",
            .crystal_cluster => "Across crystal clusters",
            .crystal_ridge => "Across ridges",
            .crystal_growth => "Across growths",
            .floor_crystals => "Across floor crystals",
            .wall_crystals => "Across wall crystals",
            .boulder => "Across boulders",
            .rock => "Across rocks",
            .small_rocks => "Across small rocks",
            .stump => "Across stumps",
            .great_twinned_toad => "Across toads",
            .tall_grass => "Across tall grass",
            .cattails => "Across cattails",
            .flowers => "Across flowers",
            .shipwreck => "Across wrecks",
            .crate => "Across crates",
            .barrel => "Across barrels",
            .plank => "Across planks",
            .floating_crate => "Across floating crates",
            .floating_barrel => "Across floating barrels",
            .floating_plank => "Across floating planks",
            else => @compileError("no Variation heading for " ++ @tagName(m)),
        },
    };
}

fn hasVariedPart(model: Model) bool {
    for (model.parts()) |part| if (part.varied()) return true;
    return false;
}

pub const leaf_spray_pitch: f32 = 0.72;

fn defaultSlot(model: Model) Part {
    return if (model == .hero) .coat else model.parts()[0];
}

const SliderGroup = struct {
    sliders: []const Slider,
    first: f32,
    pitch: f32,

    fn row(g: SliderGroup, i: usize) f32 {
        return g.first + @as(f32, @floatFromInt(i)) * g.pitch;
    }

    fn end(g: SliderGroup) f32 {
        return g.row(g.sliders.len);
    }
};
const heading_y = top + 132;
const grade_group = SliderGroup{ .sliders = &wardrobe.grade_sliders, .first = heading_y + 29, .pitch = 47 };
const dye_heading_y = grade_group.end() + 8;
const rgb_group = SliderGroup{ .sliders = &wardrobe.rgb_sliders, .first = dye_heading_y + 33, .pitch = 45 };
const swatch_top = heading_y + 30;
const swatch_pitch = 42;
const grade_step = 3;
const swatch_columns = 2;
const surface_heading_y = swatch_top + swatch_pitch * ui.gridRows(patterns.len, swatch_columns) + 10;
const texture_group = SliderGroup{ .sliders = &wardrobe.texture_sliders, .first = surface_heading_y + 31, .pitch = 51 };
const finish_group = SliderGroup{ .sliders = &wardrobe.finish_sliders, .first = heading_y + 30, .pitch = 51 };
const variation_group = SliderGroup{ .sliders = &wardrobe.variation_sliders, .first = heading_y + 34, .pitch = 54 };
const chips_heading_y = variation_group.end() + 16;
const chips_top = chips_heading_y + 36;
const chip_rows = 5;
const chip_columns = 13;
const chip_width = 18;
const chip_height = 10;
const chips_bottom = chips_top + chip_height * chip_rows;
const description_gap = 6;
const description_lines = 2;
const description_line = 22;
const strata_group = SliderGroup{ .sliders = &wardrobe.strata_sliders, .first = variation_group.first, .pitch = variation_group.pitch };

fn tabCount(model: Model, isolated: bool) usize {
    return model.parts().len + @intFromBool(isolated and model.generator() != null);
}

const caption_y = top + 22;

fn heading(font: rl.Font, x: f32, caption: [:0]const u8, title: [:0]const u8) void {
    const fit = hud.fitSize;
    text(font, caption, x, caption_y, fit(font, caption, Size.caption, inspector_w), moss_ink);
    text(font, title, x, caption_y + 19, fit(font, title, Size.heading, inspector_w), pen);
}

pub fn partButton(view: hud.View, model: Model, isolated: bool, index: usize) rl.Rectangle {
    const y = ui.inspector_body_y;
    const height = 28;
    if (!listed(model)) return ui.tabStrip(view, y, height, tabCount(model, isolated), index);
    const row = ui.inspectorRow(view, y, height);
    if (!isolated or model.generator() == null) return row;
    const generator_width = @round(row.width * 0.36);
    var picker = row;
    picker.width -= generator_width + list_gap;
    return if (index < model.parts().len) picker else .init(row.x + row.width - generator_width, y, generator_width, height);
}

const most_tabs = 6;
const list_gap = 4;

fn listed(model: Model) bool {
    return model.parts().len > most_tabs;
}

pub fn generatorTab(view: hud.View, model: Model) rl.Rectangle {
    return partButton(view, model, true, model.parts().len);
}

const footer_gap = 8;
const defaults_height = 44;
const clear_gap = 13;
const clear_height = 31;

fn footerRuleY(view: hud.View) f32 {
    return view.h - 40;
}

pub fn defaultsButton(view: hud.View) rl.Rectangle {
    return ui.inspectorRow(view, footerRuleY(view) - footer_gap - defaults_height, defaults_height);
}

pub const object_heading_top = ui.inspector_body_y + 4;
const fight_width: f32 = 78;
const fight_gap: f32 = 8;

pub fn fightButton(view: hud.View, object: bool) rl.Rectangle {
    const row = if (object) ui.inspectorRow(view, object_heading_top, ui.button_height) else defaultsButton(view);
    return .init(row.x + row.width - fight_width, row.y, fight_width, row.height);
}

pub fn widthBeforeFight(view: hud.View, object: bool, left: f32) f32 {
    return fightButton(view, object).x - left - fight_gap;
}

pub fn drawFight(font: rl.Font, view: hud.View, object: bool, hover: *Hover) void {
    const box = fightButton(view, object);
    button(font, box, "Fight", ui.approve, Size.button);
    hover.offer(box, "Fight this enemy in a separate arena. Your map stays as it is.");
}

fn clearButton(view: hud.View) rl.Rectangle {
    return ui.inspectorRow(view, defaultsButton(view).y - clear_gap - clear_height, clear_height);
}

pub fn panelButton(view: hud.View, p: Panel, part: Part) rl.Rectangle {
    const panels = Panel.available(part);
    return ui.tabStrip(view, 86 + top, ui.tab_height, panels.len, std.mem.indexOfScalar(Panel, panels, p).?);
}

const Rows = struct {
    view: hud.View,
    count: usize,
    layout: ui.ChoiceLayout,

    fn of(view: hud.View, kind: gen.Kind) Rows {
        const count = gen.rows(kind).len;
        const full = Rows{ .view = view, .count = count, .layout = .full };
        return if (full.fits()) full else .{ .view = view, .count = count, .layout = .compact };
    }

    fn fits(r: Rows) bool {
        return r.descriptionY() + description_lines * description_line <= defaultsButton(r.view).y;
    }

    fn descriptionY(r: Rows) f32 {
        return r.box(r.count).y + description_gap;
    }

    fn box(r: Rows, i: usize) rl.Rectangle {
        return ui.choiceRect(r.view, 89 + top, i, r.layout);
    }
};

fn swatchButton(view: hud.View, pattern: Pattern) rl.Rectangle {
    const i = @intFromEnum(pattern);
    return ui.gridCell(ui.inspectorRow(view, swatch_top, 37), swatch_pitch, 3, swatch_columns, i);
}

const slider_text = ui.RowText{ .label_x = 8, .label_size = Size.button, .value_inset = 8, .value_y = 2 };

fn sliderRow(view: hud.View, slider: Slider) rl.Rectangle {
    const y = for (std.enums.values(Panel)) |panel| {
        const row = for (panel.groups()) |group| {
            if (std.mem.indexOfScalar(Slider, group.sliders, slider)) |i| break group.row(i);
        } else continue;
        break row;
    } else unreachable;
    return ui.inspectorRow(view, y, 42);
}

fn sliderTip(slider: Slider) ?[]const u8 {
    return switch (slider) {
        .smoothness => "Blend the edges between neighboring pixels in the pattern.",
        .variance => "Control how strongly the pattern changes the base color. Zero gives a flat dye.",
        .size => "Larger pixels spread the same pattern over more of the surface.",
        .metalness => "Tint reflections toward the base color and darken the surface between highlights.",
        .shininess => "Make highlights stronger and more focused as the light or camera moves.",
        .hue_low, .hue_high => "Each specimen gets a hue shift within this range. Match both ends for a uniform shift.",
        .value_low, .value_high => "Each specimen gets a brightness shift within this range. Match both ends to remove variation.",
        .grit => "Vary the fine grain in the soil bands.",
        .hue => "Shift the material’s colors around the color wheel. Zero keeps the original hues.",
        .saturation => "Reduce to zero for gray. At 100% the original color intensity is preserved.",
        .brightness => "Lighten or darken the material without changing its base dye.",
        .contrast => "Increase the difference between light and dark areas of the pattern.",
        .red, .green, .blue => "Mix the base dye. Reset adjustments leaves these channels unchanged.",
        .spacing => "Change the distance between soil bands on exposed cliffs.",
        .waviness => "Bend the soil bands. Lower this for straighter layers.",
        .banding => "Adjust how strongly the soil layers stand out from one another.",
    };
}

pub fn sliderTrack(view: hud.View, slider: Slider) rl.Rectangle {
    const b = sliderRow(view, slider);
    return rl.Rectangle.init(b.x + track_inset, b.y + 31, b.width - 2 * track_inset, 5);
}

const track_inset = 8;

fn resetButton(view: hud.View) rl.Rectangle {
    return ui.inspectorRow(view, rgb_group.end() + 26, clear_height);
}

pub fn previewAction(view: hud.View) rl.Rectangle {
    return rl.Rectangle.init(inspectorX(view) - 260, ui.commandBar(view).y - ui.footer_button_height - 8, 240, ui.footer_button_height);
}

fn ownMark(x: f32, y: f32, height: f32) void {
    ui.currentMark(.init(x, y, 0, height), -10, 4, false);
}

const Repeat = controls.Repeat;

pub const Clip = hero_view.Clip;

pub const Look = struct {
    model: Model = .hero,
    slot: Part = defaultSlot(.hero),
    generating: bool = false,
    generator_row: usize = 0,
    shoot_detail: bool = false,
    tuning: bool = false,
    panel: Panel = .color,
    active_slider: Slider = .hue,
    slider_drag: ?Slider = null,
    slider_repeat: Repeat = .{},
    vertical: Repeat = .{},
    orbit: hero_view.Orbit = .{},
    orbit_pointer: ?rl.Vector2 = null,
    clip: Clip = .idle,
    isolated: bool = false,
    tailor_gesture: editor.GestureClaim = .{},

    pub fn cancelInteraction(l: *Look) void {
        l.orbit_pointer = null;
        l.slider_drag = null;
        l.slider_repeat = .{};
        l.vertical = .{};
    }

    pub fn setIsolated(l: *Look, isolated: bool) void {
        l.cancelInteraction();
        l.isolated = isolated;
    }

    pub fn selectSlot(l: *Look, slot: Part) void {
        l.cancelInteraction();
        l.slot = slot;
        if (std.mem.indexOfScalar(Panel, Panel.available(slot), l.panel) == null) l.selectPanel(.color);
        if (l.generating) l.tuning = false;
        l.generating = false;
        l.shoot_detail = false;
    }

    pub fn selectModel(l: *Look, model: Model) void {
        if (model == l.model) return;
        l.model = model;
        if (model.parts().len != 0) l.selectSlot(defaultSlot(model)) else {
            l.cancelInteraction();
            l.generating = false;
            l.tuning = false;
        }
        l.orbit = .{ .pitch = hero_view.framing(model).pitch };
    }

    pub fn selectPanel(l: *Look, panel: Panel) void {
        l.panel = panel;
        l.active_slider = panel.sliders()[0];
        l.cancelInteraction();
    }

    pub fn selectGenerator(l: *Look) void {
        l.cancelInteraction();
        l.generating = true;
        l.tuning = true;
        l.generator_row = 0;
    }

    pub fn dragging(l: *const Look) bool {
        return l.slider_drag != null;
    }

    pub fn opponent(l: *const Look) ?@import("foe_kind.zig").Kind {
        return l.model.foeKind();
    }

    const PreviewAction = enum { clip, leaf_spray };

    pub fn previewActionOf(l: *const Look) ?PreviewAction {
        if (!l.isolated) return null;
        if (l.model == .hero) return .clip;
        return if (l.generating and l.model.leafy()) .leaf_spray else null;
    }

    const whole_plant = "View whole plant";
    const leaf_spray = "Inspect leaf spray";

    pub fn sprayLabel(l: *const Look) [:0]const u8 {
        return if (l.shoot_detail) whole_plant else leaf_spray;
    }

    fn toggleTuning(l: *Look, input: MenuInput) void {
        if (!input.tune) return;
        l.tuning = !l.tuning;
        l.cancelInteraction();
    }

    fn clickedPart(l: *const Look, mouse: rl.Vector2, view: hud.View, isolated: bool) ?Part {
        if (listed(l.model)) {
            const box = partButton(view, l.model, isolated, 0);
            if (!rl.checkCollisionPointRec(mouse, box)) return null;
            return calc.stepIn(Part, l.model.parts(), l.slot, ui.choiceForward(box, mouse));
        }
        for (l.model.parts(), 0..) |slot, index| {
            if (rl.checkCollisionPointRec(mouse, partButton(view, l.model, isolated, index))) return slot;
        }
        return null;
    }

    pub fn update(l: *Look, draft: *Looks, input: MenuInput, mouse: rl.Vector2, view: hud.View, dt: f32) void {
        const click = input.mouse_pressed;
        l.toggleTuning(input);
        if (input.model) return l.selectModel(calc.cycle(Model, l.model, true));
        const slots = l.model.parts();
        if (slots.len == 0) return;
        if (l.model.generator() != null and click and rl.checkCollisionPointRec(mouse, generatorTab(view, l.model))) return l.selectGenerator();
        if (input.part) {
            if (l.generating) l.selectSlot(slots[0]) else if (l.model.generator() != null and l.slot == slots[slots.len - 1])
                l.selectGenerator()
            else
                l.selectSlot(calc.stepIn(Part, slots, l.slot, true));
            return;
        }
        if (click) if (l.clickedPart(mouse, view, true)) |slot| return l.selectSlot(slot);
        if (l.previewActionOf()) |action| if (input.confirm or (click and rl.checkCollisionPointRec(mouse, previewAction(view)))) {
            switch (action) {
                .clip => l.clip = calc.cycle(Clip, l.clip, true),
                .leaf_spray => {
                    l.shoot_detail = !l.shoot_detail;
                    if (l.shoot_detail) l.orbit.pitch = leaf_spray_pitch;
                },
            }
            return;
        };
        if (l.generating) return l.editGenerator(draft, input, mouse, view, dt);
        if (l.materialEdit(draft.*, input, mouse, view, dt)) |edit| edit.applyToLook(draft, l.slot);
    }

    const key_turn_speed: f32 = 2;
    const key_tilt_speed: f32 = 1.5;
    const drag_turn_per_pixel: f32 = 0.009;

    pub fn orbitIsolated(l: *Look, input: MenuInput, keys: rl.Vector2, mouse: rl.Vector2, view: hud.View, dt: f32) void {
        var dx = keys.x;
        var dy = keys.y;
        if (!l.tuning) {
            dx += @floatFromInt((controls.Axis{ .minus = input.left_held or input.left, .plus = input.right_held or input.right }).step());
            dy += @floatFromInt((controls.Axis{ .minus = input.down_held or input.down, .plus = input.up_held or input.up }).step());
        }
        l.orbit.turn(std.math.clamp(dx, -1, 1) * dt * key_turn_speed, std.math.clamp(dy, -1, 1) * dt * key_tilt_speed);
        if (input.mouse_pressed and ui.inViewport(view, mouse)) l.orbit_pointer = mouse;
        if (l.orbit_pointer) |prev| {
            if (input.mouse_down or input.mouse_released) l.orbit.turn((prev.x - mouse.x) * drag_turn_per_pixel, (mouse.y - prev.y) * drag_turn_per_pixel);
            l.orbit_pointer = if (input.mouse_down) mouse else null;
        }
    }

    fn editGenerator(l: *Look, draft: *Looks, input: MenuInput, mouse: rl.Vector2, view: hud.View, dt: f32) void {
        const kind = l.model.generator().?;
        const fields = gen.rows(kind);
        const rows = Rows.of(view, kind);
        if (input.mouse_pressed) for (0..fields.len) |i| {
            const box = rows.box(i);
            if (rl.checkCollisionPointRec(mouse, box)) {
                l.generator_row = i;
                draft.generators.step(kind, i, ui.choiceForward(box, mouse));
                l.cancelInteraction();
                return;
            }
        };
        if (!l.tuning) return;
        const row = l.vertical.vertical(input, dt);
        if (row != 0) l.generator_row = calc.wrapStep(l.generator_row, fields.len, row > 0);
        const dir = l.slider_repeat.horizontal(input, dt);
        if (dir != 0) draft.generators.step(kind, l.generator_row, dir > 0);
    }

    fn materialEdit(l: *Look, draft: Looks, input: MenuInput, mouse: rl.Vector2, view: hud.View, dt: f32) ?wardrobe.MaterialEdit {
        const click = input.mouse_pressed;
        if (input.panel) {
            l.selectPanel(calc.stepIn(Panel, Panel.available(l.slot), l.panel, true));
            return null;
        }
        if (click) for (Panel.available(l.slot)) |p| {
            if (rl.checkCollisionPointRec(mouse, panelButton(view, p, l.slot))) {
                l.selectPanel(p);
                return null;
            }
        };
        if (l.panel == .color and click and rl.checkCollisionPointRec(mouse, resetButton(view))) {
            l.cancelInteraction();
            return .reset_grade;
        }
        if (l.panel == .texture and click) for (patterns) |pattern| {
            if (rl.checkCollisionPointRec(mouse, swatchButton(view, pattern))) {
                return .{ .pattern = pattern };
            }
        };
        if (input.pattern and !l.slot.colorOnly()) {
            l.selectPanel(.texture);
            return .{ .pattern = calc.cycle(Pattern, wardrobe.materialOf(draft, l.slot).pattern, true) };
        }

        if (input.mouse_pressed) {
            l.tuning = false;
            for (l.panel.sliders()) |slider| {
                if (!rl.checkCollisionPointRec(mouse, sliderRow(view, slider))) continue;
                l.tuning = true;
                l.active_slider = slider;
                l.slider_drag = slider;
                l.orbit_pointer = null;
                break;
            }
        }
        if (l.slider_drag) |slider| {
            if (!input.mouse_down or input.mouse_released) l.slider_drag = null;
            if (!input.mouse_pressed and !input.mouse_down and !input.mouse_released) return null;
            return .{ .slider = .{ .which = slider, .value = toByte(hud.trackFraction(sliderTrack(view, slider), mouse.x)) } };
        }
        if (!l.tuning) return null;
        const move = l.vertical.vertical(input, dt);
        if (move != 0) l.active_slider = calc.stepIn(Slider, l.panel.sliders(), l.active_slider, move > 0);
        const dir = l.slider_repeat.horizontal(input, dt);
        if (dir != 0) {
            const value = wardrobe.valueOf(draft, l.slot, l.active_slider);
            const step: i16 = if (l.active_slider.isRgb()) 1 else grade_step;
            const next: u8 = @intCast(std.math.clamp(@as(i16, value) + dir * step, 0, 255));
            const neutral = wardrobe.neutral;
            const crosses_zero = (value < neutral and next > neutral) or (value > neutral and next < neutral);
            return .{ .slider = .{ .which = l.active_slider, .value = if (l.panel != .texture and l.panel != .finish and crosses_zero) neutral else next } };
        }
        return null;
    }

    pub fn wearer(l: *const Look, e: *const editor.Editor) ?placement.Placement {
        const p = e.firstPlacement() orelse return null;
        return if (editor.Editor.tailoredAs(p.kind, l.model)) p else null;
    }

    const Selection = struct { wearers: usize = 0, owns_slot: bool = false };

    fn selection(l: *const Look, e: *const editor.Editor) Selection {
        var result = Selection{};
        const model = e.leadModel() orelse return result;
        for (e.selection.items) |id| {
            const p = e.map.at(id) orelse continue;
            if (!editor.Editor.tailoredAs(p.kind, model)) continue;
            result.wearers += 1;
            result.owns_slot = result.owns_slot or !p.tailoring.of(l.slot).empty();
        }
        return result;
    }

    pub fn updateObject(l: *Look, e: *editor.Editor, defaults: Looks, input: MenuInput, mouse: rl.Vector2, view: hud.View, dt: f32) !void {
        try l.editObject(e, defaults, input, mouse, view, dt);
        const stepping = l.tuning and (input.left_held or input.right_held);
        if (!l.dragging() and !stepping) try l.settle(e);
    }

    pub fn settle(l: *Look, e: *editor.Editor) !void {
        try l.tailor_gesture.end(e);
    }

    fn editObject(l: *Look, e: *editor.Editor, defaults: Looks, input: MenuInput, mouse: rl.Vector2, view: hud.View, dt: f32) !void {
        const p = l.wearer(e) orelse return l.cancelInteraction();
        if (l.generating) l.selectSlot(defaultSlot(l.model));
        l.toggleTuning(input);
        const click = input.mouse_pressed;
        if (input.part) return l.selectSlot(calc.stepIn(Part, l.model.parts(), l.slot, true));
        if (click) if (l.clickedPart(mouse, view, false)) |slot| return l.selectSlot(slot);
        if (click and rl.checkCollisionPointRec(mouse, clearButton(view)) and l.selection(e).owns_slot) {
            l.cancelInteraction();
            return e.untailor(l.slot);
        }
        const worn = p.tailoring.over(defaults, l.model);
        const edit = l.materialEdit(worn, input, mouse, view, dt) orelse return;
        if (!l.tailor_gesture.holds(e)) {
            if (l.tailor_gesture.foreign(e)) return;
            try l.tailor_gesture.begin(e);
        }
        if (!try e.tailor(l.slot, wardrobe.materialOf(defaults, l.slot), edit)) {
            l.tailor_gesture = .{};
            l.cancelInteraction();
        }
    }

    fn drawParts(l: *const Look, looks: Looks, font: rl.Font, view: hud.View, defaults: bool, hover: *Hover) void {
        if (listed(l.model)) {
            const box = partButton(view, l.model, defaults, 0);
            const size = hud.fitSize(font, l.slot.name(), Size.button, box.width - 44);
            button(font, box, l.slot.name(), if (l.generating) ui.secondary else ui.accent, size);
            ui.stepArrows(font, box, ui.middleY(box, Size.button), Size.button, if (l.generating) pen else forest);
        } else for (l.model.parts(), 0..) |slot, i| {
            const box = partButton(view, l.model, defaults, i);
            const selected = !l.generating and l.slot == slot;
            const labeled = 24 + hud.width(font, slot.name(), Size.tab, 0) <= box.width;
            if (!labeled) hover.offer(box, slot.name());
            ui.labeledTile(font, box, if (labeled) slot.name() else "", 20, ui.tabColors(selected), Size.tab);
            hud.rect(if (labeled) box.x + 4 else box.x + (box.width - 12) / 2, box.y + 8, 12, 12, wardrobe.materialOf(looks, slot).colorChip());
        }
        if (defaults and l.model.generator() != null) {
            hover.offer(generatorTab(view, l.model), "Change how this model is built across maps. Individual overrides still take precedence.");
            button(font, generatorTab(view, l.model), "Generator", ui.tabColors(l.generating), Size.tab);
        }
    }

    pub fn footerButton(l: *const Look, view: hud.View) rl.Rectangle {
        var box = defaultsButton(view);
        if (l.opponent() != null) box.width = widthBeforeFight(view, false, box.x);
        return box;
    }

    fn drawFooter(l: *const Look, font: rl.Font, view: hud.View, label: [:0]const u8, hover: *Hover) void {
        const box = l.footerButton(view);
        if (l.opponent() != null) drawFight(font, view, false, hover);
        const size = if (hud.width(font, label, Size.button, 0) + 16 <= box.width) Size.button else Size.small;
        button(font, box, label, ui.accent, size);
        const ix = inspectorX(view);
        hud.rule(ix, footerRuleY(view), ix + inspector_w, rule);
    }

    fn drawItem(l: *const Look, font: rl.Font, view: hud.View) bool {
        if (l.model.parts().len > 0) return false;
        heading(font, inspectorX(view), "Item", l.model.name());
        return true;
    }

    const model_max = text_format.longest(Model, Model.fullName);
    const part_max = text_format.longest(wardrobe.Part, wardrobe.Part.name);
    const material_title = text_format.Format("{s} material", .{part_max});

    fn materialTitle(l: *const Look, buf: *material_title.Buffer) [:0]const u8 {
        return material_title.print(buf, .{l.slot.name()});
    }

    pub fn drawObject(l: *const Look, e: *const editor.Editor, defaults: Looks, font: rl.Font, view: hud.View, hover: *Hover) void {
        const ix = inspectorX(view);
        if (l.drawItem(font, view)) return;
        hover.offer(l.footerButton(view), "Preview this model alone and edit its shared appearance across all maps.");
        const edit_text = text_format.Format("Edit {s} defaults", .{model_max});
        var label_buf: edit_text.Buffer = undefined;
        l.drawFooter(font, view, if (l.opponent() != null) "Edit defaults" else edit_text.print(&label_buf, .{l.model.fullName()}), hover);
        const p = l.wearer(e) orelse {
            heading(font, ix, "Own look", l.model.fullName());
            const hint: [2][:0]const u8 = if (l.model.tailored())
                .{ "Select an object to edit", "its own look." }
            else
                .{ "Edit this model in the", "shared defaults below." };
            ui.lines(font, hint, ix, top + 88, Size.small, moss_ink);
            return;
        };
        const worn = p.tailoring.over(defaults, l.model);
        l.drawParts(worn, font, view, false, hover);
        const group_text = text_format.Format("Own look of {d} objects", .{usize});
        const object_text = text_format.Format("Own look of this {s}", .{editor.kind_label_max});
        var caption_buf: text_format.Shared(.{ group_text, object_text }) = undefined;
        const selected = l.selection(e);
        const caption = if (selected.wearers > 1)
            group_text.print(&caption_buf, .{selected.wearers})
        else
            object_text.print(&caption_buf, .{@import("editor_facts.zig").placementName(&p)});
        var title_buf: material_title.Buffer = undefined;
        heading(font, ix, caption, l.materialTitle(&title_buf));
        l.drawMaterial(worn, font, view, p.tailoring.of(l.slot), hover);
        if (selected.owns_slot) {
            hover.offer(clearButton(view), "Clear this part’s overrides on matching selected objects. Other parts keep their changes.");
            const clear_text = text_format.Format("Use the default {s}", .{part_max});
            var clear_buf: clear_text.Buffer = undefined;
            button(font, clearButton(view), clear_text.print(&clear_buf, .{l.slot.name()}), ui.secondary, Size.small);
        }
    }

    pub fn draw(l: *const Look, draft: Looks, font: rl.Font, view: hud.View, hover: *Hover) void {
        if (l.drawItem(font, view)) return l.drawFooter(font, view, "Back to the map", hover);
        l.drawParts(draft, font, view, true, hover);
        const ix = inspectorX(view);
        var title_buf: material_title.Buffer = undefined;
        const title = if (l.generating) "Generator" else l.materialTitle(&title_buf);
        const caption_text = text_format.Format("{s} defaults", .{model_max});
        var caption_buf: caption_text.Buffer = undefined;
        heading(font, ix, caption_text.print(&caption_buf, .{l.model.fullName()}), title);
        if (l.generating) l.drawGenerator(draft, font, view, hover) else l.drawMaterial(draft, font, view, .{}, hover);
        l.drawFooter(font, view, if (l.opponent() != null) "Back to map" else "Back to the map", hover);
        if (l.previewActionOf()) |action| {
            hover.offer(previewAction(view), switch (action) {
                .clip => "Cycle through the hero’s animations in this preview.",
                .leaf_spray => "Switch between the whole plant and a single spray of leaves to inspect the foliage.",
            });
            const action_text = text_format.Format("{s}  >", .{@max(text_format.longest(Clip, Clip.name), whole_plant.len, leaf_spray.len)});
            var buf: action_text.Buffer = undefined;
            const name = switch (action) {
                .clip => l.clip.name(),
                .leaf_spray => l.sprayLabel(),
            };
            const label = action_text.print(&buf, .{name});
            button(font, previewAction(view), label, ui.tileColors(true), Size.button);
        }
    }

    fn drawGenerator(l: *const Look, draft: Looks, font: rl.Font, view: hud.View, hover: *Hover) void {
        const kind = l.model.generator().?;
        const rows = Rows.of(view, kind);
        for (gen.rows(kind), 0..) |field, i| {
            const box = rows.box(i);
            if (i != l.generator_row and hover.over(box)) hover.offer(box, draft.generators.description(kind, i));
            var label: gen.Label = undefined;
            var option: gen.Label = undefined;
            ui.choiceRow(font, box, gen.display(field, &label), draft.generators.value(kind, i, &option), ui.rowColors(l.generator_row == i), rows.layout);
        }
        const description = draft.generators.description(kind, l.generator_row);
        const end = rows.box(rows.count);
        text(font, description, end.x, rows.descriptionY(), hud.fitSize(font, description, Size.small, end.width), moss_ink);
    }

    fn drawMaterial(l: *const Look, draft: Looks, font: rl.Font, view: hud.View, own: wardrobe.Tailor, hover: *Hover) void {
        var material = wardrobe.materialOf(draft, l.slot);
        const x = inspectorX(view);
        const panels = Panel.available(l.slot);
        for (panels) |p| {
            const box = panelButton(view, p, l.slot);
            ui.toggleButton(font, box, ui.tagTitle(p), p == l.panel, if (panels.len > 2) Size.caption else Size.value);
            hover.offer(box, switch (p) {
                .variation => "Set how much color varies from one specimen to the next.",
                .strata => "Shape the layers of soil visible on exposed cliffs.",
                .finish => "Control how the surface reflects light.",
                .color => "Mix the base dye and adjust the colors of the finished material.",
                .texture => "Choose a pattern and adjust its size, smoothness and strength.",
            });
        }
        if (l.panel == .color) {
            text(font, "Adjustments", x, heading_y, Size.section, pen);
            text(font, "Base dye", x, dye_heading_y, Size.section, pen);
            hud.rect(x + 200, dye_heading_y + 2, 33, 20, material.dye());
            button(font, resetButton(view), "Reset adjustments", ui.secondary, Size.small);
            hover.offer(resetButton(view), "Reset hue, saturation, contrast and brightness. Keep the base dye and texture.");
        } else if (l.panel == .strata) {
            text(font, "Soil bands", x, heading_y, Size.section, pen);
        } else if (l.panel == .variation) {
            text(font, variationHeading(l.model).?, x, heading_y, Size.section, pen);
            text(font, "Generated colors", x, chips_heading_y, Size.section, pen);
            for (0..chip_rows) |row| for (0..chip_columns) |col| {
                const h = @as(f32, @floatFromInt(col));
                const v = @as(f32, @floatFromInt(row));
                hud.rect(x + chip_width * h, chips_top + chip_height * v, chip_width, chip_height, material.variantChip(h / (chip_columns - 1), 1 - v / (chip_rows - 1)));
            };
        } else if (l.panel == .texture) {
            text(font, "Pattern", x, heading_y, Size.section, pen);
            if (own.set.contains(.pattern)) ownMark(x, heading_y, 22);
            const inks = material.inks(l.slot);
            for (patterns) |p| {
                const box = swatchButton(view, p);
                ui.labeledTile(font, box, p.name(), 26, ui.rowColors(p == material.pattern), Size.tab);
                for (0..wardrobe.tile_side) |py| for (0..wardrobe.tile_side) |px| {
                    hud.rect(box.x + 5 + 2 * @as(f32, @floatFromInt(px)), box.y + 10 + 2 * @as(f32, @floatFromInt(py)), 2, 2, inks[p.pixel(px, py)]);
                };
            }
            text(font, "Surface", x, surface_heading_y, Size.section, pen);
        }
        for (l.panel.sliders()) |slider| {
            const box = sliderRow(view, slider);
            hover.offer(box, sliderTip(slider));
            const track = sliderTrack(view, slider);
            const active = l.tuning and l.active_slider == slider;
            if (active) rl.drawRectangleRec(box, ui.active_row);
            if (own.owns(slider)) ownMark(box.x, box.y, box.height);
            const value = wardrobe.valueOf(draft, l.slot, slider);
            var buf: wardrobe.Slider.ValueText.Buffer = undefined;
            ui.rowText(font, box, slider.name(), slider.valueText(value, &buf), slider_text);
            const t = wardrobe.unit(value);
            if (!slider.isGrade()) {
                ui.gauge(track, t, switch (slider) {
                    .red => ui.channel_red,
                    .blue => ui.channel_blue,
                    else => moss_ink,
                });
                continue;
            }
            const bands = 36;
            var sample = material;
            for (0..bands) |i| {
                const u = @as(f32, @floatFromInt(i)) / (bands - 1);
                sample.channel(slider).* = toByte(u);
                hud.rect(track.x + @as(f32, @floatFromInt(i)) * track.width / bands, track.y, track.width / bands + 0.5, track.height, sample.colorChip());
            }
            hud.rect(track.x + track.width * wardrobe.unit(wardrobe.neutral), track.y - 2, 1, 9, pen);
            ui.knob(track, t);
        }
    }
};

const testing = std.testing;

test "assigning the lead's existing color or grade still edits the other selected wearers" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    var defaults = Looks{};
    defaults.bark.red = 0;
    const lead = try e.map.add(.{ .kind = .tree, .x = 0, .z = 0 });
    var other = placement.Placement{ .kind = .tree, .x = 3, .z = 0 };
    const own = other.tailoring.at(.bark);
    own.set = .initMany(&.{ .red, .hue, .brightness });
    own.values.red = 227;
    own.values.hue = 81;
    own.values.brightness = 19;
    const second = try e.map.add(other);
    e.select(lead, false);
    e.select(second, true);
    var l = Look{};
    l.selectModel(.tree);
    const view = ui.view(hud.View.reference);
    const click = MenuInput{ .mouse_pressed = true, .mouse_released = true };
    const red = sliderTrack(view, .red);
    try l.updateObject(&e, defaults, click, v2(red.x, red.y), view, 0);
    try testing.expectEqual(@as(u8, 0), e.map.at(second).?.tailoring.of(.bark).values.red);
    const reset = resetButton(view);
    try l.updateObject(&e, defaults, click, v2(reset.x + 1, reset.y + 1), view, 0);
    try testing.expectEqual(defaults.bark, e.map.at(second).?.tailoring.of(.bark).over(defaults.bark));
    try testing.expect(e.map.at(lead).?.tailoring.empty());
    _ = try e.undo();
    try testing.expectEqual(@as(u8, 81), e.map.at(second).?.tailoring.of(.bark).values.hue);
    _ = try e.undo();
    try testing.expectEqual(other.tailoring, e.map.at(second).?.tailoring);

    const finish_tab = panelButton(view, .finish, .bark);
    try l.updateObject(&e, defaults, click, v2(finish_tab.x + 1, finish_tab.y + 1), view, 0);
    const metalness = sliderTrack(view, .metalness);
    try l.updateObject(&e, defaults, click, v2(metalness.x + metalness.width, metalness.y), view, 0);
    try testing.expectEqual(@as(u8, 255), e.map.at(lead).?.tailoring.of(.bark).values.metalness);
    try testing.expectEqual(@as(u8, 255), e.map.at(second).?.tailoring.of(.bark).values.metalness);
    try testing.expect(e.map.at(second).?.tailoring.of(.leaves).empty());
    _ = try e.undo();
    try testing.expectEqual(other.tailoring, e.map.at(second).?.tailoring);
}

test "the Look tab edits the selected part and generator rows of the draft only" {
    const size = hud.View.reference;
    const view = ui.view(size);
    var l = Look{};
    var draft = Looks{};
    l.selectModel(.tree);
    l.selectSlot(.leaves);
    const original = draft.leaves;
    for ([_]Slider{ .hue, .saturation, .contrast, .brightness, .red }) |slider| {
        const track = sliderTrack(view, slider);
        l.update(&draft, .{ .mouse_pressed = true, .mouse_released = true }, v2(track.x + track.width, track.y), view, 0);
        try testing.expectEqual(@as(u8, 255), draft.leaves.channel(slider).*);
    }
    const reset = resetButton(view);
    l.update(&draft, .{ .mouse_pressed = true }, v2(reset.x + 2, reset.y + 2), view, 0);
    var expected = original;
    expected.red = 255;
    try testing.expectEqual(expected, draft.leaves);
    for (0..2) |_| l.update(&draft, .{ .panel = true }, v2(0, 0), view, 0);
    try testing.expectEqual(.finish, l.panel);
    l.tuning = false;
    l.update(&draft, .{ .tune = true }, v2(0, 0), view, 0);
    l.update(&draft, .{ .right = true }, v2(0, 0), view, 0);
    l.update(&draft, .{ .down = true }, v2(0, 0), view, 0);
    l.update(&draft, .{ .right = true }, v2(0, 0), view, 0);
    try testing.expectEqual(@as(u8, grade_step), draft.leaves.metalness);
    try testing.expectEqual(@as(u8, grade_step), draft.leaves.shininess);
    try testing.expectEqual((Looks{}).bark, draft.bark);
    const tab = generatorTab(view, .tree);
    l.update(&draft, .{ .mouse_pressed = true }, v2(tab.x + 2, tab.y + 2), view, 0);
    try testing.expect(l.generating and l.tuning);
    for (gen.rows(.tree), 0..) |_, i| {
        l.update(&draft, .{ .right = true }, v2(0, 0), view, 0);
        try testing.expectEqual(i, l.generator_row);
        l.update(&draft, .{ .down = true }, v2(0, 0), view, 0);
    }
    try testing.expect(!draft.generators.matches((Looks{}).generators, .tree));
}

test "fog door tabs cycle between color and texture in both states" {
    var look = Look{};
    look.selectModel(.fog_door);
    var draft = Looks{};
    const view = ui.view(hud.View.reference);
    for (Model.fog_door.parts()) |part| {
        try testing.expectEqual(part, look.slot);
        for ([_]Panel{ .texture, .color }) |panel| {
            look.update(&draft, .{ .panel = true }, v2(0, 0), view, 0);
            try testing.expectEqual(panel, look.panel);
        }
        look.update(&draft, .{ .part = true }, v2(0, 0), view, 0);
    }
}

test "color-only parts ignore the pattern shortcut" {
    var look = Look{};
    look.selectModel(.crystalline_bud);
    look.selectSlot(.bud_crystal);
    var draft = Looks{};
    look.update(&draft, .{ .pattern = true }, v2(0, 0), ui.view(hud.View.reference), 0);
    try testing.expectEqual(Panel.color, look.panel);
    try testing.expectEqualDeep(Looks{}, draft);
}

test "all Look panels and generators clear the footer at the minimum window size" {
    const view = ui.view(@import("menu.zig").min_window);
    const limit = clearButton(view).y;
    for (std.enums.values(Panel)) |panel| {
        for (panel.sliders()) |slider| {
            const row = sliderRow(view, slider);
            try testing.expect(row.y + row.height <= limit);
        }
    }
    try testing.expect(resetButton(view).y + clear_height < limit);
    try testing.expect(chips_bottom < limit);
    for (std.enums.values(gen.Kind)) |kind| {
        try testing.expect(Rows.of(view, kind).fits());
    }
}

test "every texture swatch is selectable and leaves room for the surface controls" {
    var l = Look{};
    var draft = Looks{};
    const view = ui.view(hud.View.reference);
    l.selectPanel(.texture);

    for (patterns) |pattern| {
        const box = swatchButton(view, pattern);
        try testing.expect(box.y + box.height < surface_heading_y);
        l.update(&draft, .{ .mouse_pressed = true }, v2(box.x + 1, box.y + 1), view, 0);
        try testing.expectEqual(pattern, draft.coat.pattern);
    }
    for (patterns) |pattern| {
        l.update(&draft, .{ .pattern = true }, v2(0, 0), view, 0);
        try testing.expectEqual(pattern, draft.coat.pattern);
    }
    const last_slider = sliderRow(view, .size);
    try testing.expect(last_slider.y + last_slider.height < clearButton(view).y);
}

test "variation edits reach neutral in either direction" {
    var l = Look{};
    var draft = Looks{};
    l.selectModel(.tree);
    l.selectSlot(.leaves);
    l.selectPanel(.variation);
    l.tuning = true;
    const view = ui.view(hud.View.reference);
    for (l.panel.sliders()) |slider| {
        l.active_slider = slider;
        const lower = slider == .hue_low or slider == .value_low;
        draft.leaves.hue_low = 0;
        draft.leaves.hue_high = 255;
        draft.leaves.value_low = 0;
        draft.leaves.value_high = 255;
        for (0..comptime std.math.divCeil(u8, wardrobe.neutral, grade_step) catch unreachable) |_| l.update(&draft, .{ .right = lower, .left = !lower }, v2(0, 0), view, 0);
        try testing.expectEqual(wardrobe.neutral, draft.leaves.channel(slider).*);
    }
}

test "isolate cycles the hero's clip and inspects the tree's leaf spray" {
    var l = Look{ .isolated = true };
    var draft = Looks{};
    const view = ui.view(hud.View.reference);
    l.update(&draft, .{ .confirm = true }, v2(0, 0), view, 0);
    try testing.expectEqual(Clip.walk, l.clip);
    l.selectModel(.tree);
    l.selectGenerator();
    l.update(&draft, .{ .confirm = true }, v2(0, 0), view, 0);
    try testing.expect(l.shoot_detail);
}

test "a cliff's Strata panel edits the soil bands and only a layered part offers it" {
    var l = Look{};
    var draft = Looks{};
    l.selectModel(.floor);
    l.selectSlot(.cliff);
    try testing.expect(std.mem.indexOfScalar(Panel, Panel.available(.cliff), .strata) != null);
    try testing.expect(std.mem.indexOfScalar(Panel, Panel.available(.moss), .strata) == null);
    l.selectPanel(.strata);
    const view = ui.view(hud.View.reference);
    const track = sliderTrack(view, .banding);
    l.update(&draft, .{ .mouse_pressed = true, .mouse_released = true }, v2(track.x, track.y), view, 0);
    try testing.expectEqual(@as(u8, 0), draft.strata.banding);
    try testing.expectEqual((Looks{}).cliff, draft.cliff);
}
