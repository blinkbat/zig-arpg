const prompts = @import("prompt_text.zig");
const loot_model = @import("loot.zig");
const editor_fields = @import("editor_fields.zig");
const Icon = prompts.Icon;
const arena = @import("arena.zig");
const std = @import("std");
const foes = @import("foe_kind.zig");
const rl = @import("raylib");
const render_target = @import("render_target.zig");
const hud = @import("hud.zig");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const wardrobe = @import("wardrobe.zig");
const editor = @import("editor.zig");
const editor_tool = @import("editor_tool.zig");
const editor_input = @import("editor_input.zig");
const editor_look = @import("editor_look.zig");
const controls = @import("controls.zig");
const Placement = world.Placement;
const Kind = world.Kind;
const Model = wardrobe.Model;
const Field = editor_fields.Field;
const terrain = @import("terrain.zig");
const WaterControl = wardrobe.WaterLook.Control;
const water_controls = std.enums.values(WaterControl);

const Dimension = enum {
    w,
    d,

    fn label(d: Dimension) [:0]const u8 {
        return switch (d) {
            .w => "Floor width",
            .d => "Floor depth",
        };
    }

    fn range(_: Dimension) ui.Range {
        return .{ .lo = world.min_floor, .hi = world.max_floor, .step = 1 };
    }

    fn in(d: Dimension, size: anytype) @TypeOf(&size.w) {
        return switch (d) {
            inline else => |tag| &@field(size, @tagName(tag)),
        };
    }

    const Floor = struct {
        w: f32,
        d: f32,

        fn of(e: *const editor.Editor) Floor {
            return .{ .w = e.map.floor_w, .d = e.map.floor_d };
        }
    };
};

const Setting = union(enum) {
    floor: Dimension,
    sky: world.Skybox.Channel,
    level,
    brush,
    water: WaterControl,

    fn label(s: Setting) [:0]const u8 {
        return switch (s) {
            .floor => |d| d.label(),
            .sky => |c| switch (c) {
                .red => "Red",
                .green => "Green",
                .blue => "Blue",
                .height => "Ceiling height",
                .stalactites => "Stalactites",
                .clouds => "Cloud cover",
                .stars => "Star brightness",
            },
            .level => "Ground level",
            .brush => "Brush radius",
            .water => |c| c.label(),
        };
    }

    fn range(s: Setting) ui.Range {
        return switch (s) {
            .floor => |d| d.range(),
            .sky => |c| .{ .lo = c.limits()[0], .hi = c.limits()[1], .step = if (c == .height) 0.25 else 1 },
            .level => .{ .lo = terrain.min_level, .hi = terrain.max_level, .step = 1 },
            .brush => .{ .lo = terrain.cell / 2, .hi = 24, .step = terrain.cell / 2 },
            .water => |c| range: {
                const r = c.range();
                break :range .{ .lo = r.lo, .hi = r.hi, .step = r.step };
            },
        };
    }
};

const Gauge = union(enum) {
    field: Field,
    setting: Setting,

    fn label(g: Gauge, kind: ?world.Kind) [:0]const u8 {
        return switch (g) {
            .field => |f| f.label(kind),
            .setting => |s| s.label(),
        };
    }

    fn range(g: Gauge, kind: ?world.Kind) ui.Range {
        return switch (g) {
            .field => |f| f.range(kind),
            .setting => |s| s.range(),
        };
    }

    fn index(g: Gauge, gauges: []const Gauge) ?usize {
        for (gauges, 0..) |other, i| if (std.meta.eql(g, other)) return i;
        return null;
    }

    fn water(g: Gauge) bool {
        return g == .setting and g.setting == .water;
    }

    fn beginGesture(g: Gauge, e: *editor.Editor) !void {
        if (!g.water()) try e.beginGesture();
    }

    fn endGesture(g: Gauge, e: *editor.Editor) !void {
        if (!g.water()) try e.endGesture();
    }

    fn tip(g: Gauge, kind: ?Kind) ?[]const u8 {
        return switch (g) {
            .setting => |s| switch (s) {
                .floor => "Resize around the map center. Keep all objects, area borders and the hero start inside.",
                .sky => |c| switch (c) {
                    .red, .green, .blue => "Tint this map’s skybox and its reflection. Set each color to 100% for the original colors.",
                    .height => "Height above the highest terrace.",
                    .stalactites => "How often clusters hang from the ceiling. Set to zero for bare rock.",
                    .clouds => "Adjust the clouds without changing the weather.",
                    .stars => "Adjust the stars at night.",
                },
                .level => "Paint this height across the stroke. Cutting a pond rim can drain the pond.",
                .brush => null,
                .water => |control| switch (control) {
                    .reflection => "How strongly scenery appears in the surface. Set to zero to turn reflections off.",
                    .transparency => "How much of the bed shows through one level of clear water. Deeper water hides more.",
                    .refraction => "How much the moving surface distorts the view underwater.",
                    .ripples => "Adjust surface movement in reflections and underwater views.",
                    .fade_height => "Scenery above this height over the waterline fades out of the reflection.",
                },
            },
            .field => |f| switch (f) {
                .yaw => if (kind == .iron_gate) "Turn the gate. The arrow marks the side that can open it." else "Turn around the vertical axis. Zero faces along positive Z.",
                .lean => "Tilt around the base. Lean direction sets which way it tips.",
                .lean_dir => "Choose the direction of the tilt. Set Lean above zero to see it.",
                .scale => if (kind == .fireflies) "Change how far the group roams from its center." else null,
                .lift => "Offset the object from where it rests on the terrain or water.",
                .seed => "Change the generated variation while keeping the position, angle and scale.",
                .w, .d => if (kind != null and kind.?.fullExtent()) null else "Measured from the center to one edge. The full span is twice this value.",
                .top, .missing, .light_tint => null,
                .ricketiness => "Make the planks more uneven and increase the sway underfoot.",
                .brittle => "Count flashes from Mother Lantern that reach this boulder in her second phase. Set to Never to keep it intact.",
                .spawn_time => if (kind == .fireflies) "The group fades in and out at the edges of this time window." else "Timed units appear when the hero is far enough away. They stay after the window closes.",
                .ai => "Idle junkyard dog wanders nearby. Idle stays put. Idle neutral waits for a hit before fighting.",
                .light => "Light the inside of this outline. Overlapping lights mix.",
                .light_fade => "Soften the transition from the lit area to its surroundings.",
                .light_round => "Round the light toward an oval. Triggers still use the whole outline.",
                .light_night => "Choose when the light shines. The weather schedule stays separate.",
                .light_sight => "Extended lets the hero see farther into the light at night. Walls still block sight.",
                .weather, .night_weather => "The last overlapping location with a weather setting wins. Map default lets earlier choices through. Caves ignore local weather.",
            },
        };
    }
};

const ground_settings = [_]Setting{ .level, .brush };
const cover_settings = [_]Setting{.brush};
const Gauges = std.BoundedArray(Gauge, @max(std.enums.values(Field).len, floor_settings.len, ground_settings.len, cover_settings.len, water_controls.len));

fn settings(list: []const Setting) Gauges {
    var out = Gauges{};
    for (list) |s| out.appendAssumeCapacity(.{ .setting = s });
    return out;
}
const jitter = @import("jitter.zig");
const gen = @import("generation.zig");

const v2 = rl.Vector2.init;
const gpa = world.gpa;

const ui = @import("editor_ui.zig");
const Hover = @import("editor_tip.zig").Hover;
const Size = ui.Size;
const text = ui.text;
const button = ui.button;
const rail = ui.rail;
const viewport_text_x = rail + 14;
const inspector = ui.inspector;
const rail_x = ui.rail_x;
const rail_w = ui.rail_w;
const inspectorX = ui.inspectorX;
const forest = ui.forest;
const moss_ink = ui.moss_ink;
const pen = ui.pen;
const row_fill = ui.row_fill;
const warn = ui.warn;

fn armedLabel(armed: editor.Armed) ?[:0]const u8 {
    return switch (armed) {
        .kind => |kind| editor.kindLabel(kind),
        .cover => "Paint terrain",
        .start => "Hero start",
        .floor => "Floor dimensions",
        .skybox => "Skybox",
        .ground => "Sculpt height",
        .eraser => "Eraser",
        .water => |kind| switch (kind) {
            .clear => "Water",
            .murkwater => "Murkwater",
            .lava => "Lava",
        },
        .shallows => |kind| switch (kind) {
            .clear => "Water shallows",
            .murkwater => "Murkwater shallows",
            .lava => "Lava shallows",
        },
        .area_border => "Area borders",
        .none, .favorite => null,
    };
}

pub fn kindGroup(kind: Kind) Group {
    if (kind.prop()) return .props;
    if (kind.decor()) return .decor;
    return Model.of(kind).group();
}

fn armedGroup(armed: editor.Armed, model: Model) Group {
    return switch (armed) {
        .kind => |kind| kindGroup(kind),
        else => model.group(),
    };
}

fn activeGroup(e: *const editor.Editor, look: *const editor_look.Look) Group {
    return armedGroup(e.armed, look.model);
}

pub const Entry = struct {
    armed: editor.Armed,
    model: Model,
    indent: bool = false,
    // A heading whose model's kinds are split between groups names the group it heads.
    heads: ?Group = null,
    title: ?[:0]const u8 = null,

    fn group(entry: Entry) Group {
        return entry.heads orelse armedGroup(entry.armed, entry.model);
    }

    fn heading(model: Model, g: Group, title: ?[:0]const u8) Entry {
        return .{ .armed = .none, .model = model, .heads = g, .title = title };
    }

    fn lit(entry: Entry, armed: editor.Armed) bool {
        if (entry.armed == .cover) return armed == .cover;
        return entry.armed != .none and std.meta.eql(entry.armed, armed);
    }

    fn preview(entry: Entry) bool {
        return entry.model == .crystalline_bud;
    }

    fn text(entry: Entry) [:0]const u8 {
        return entry.title orelse armedLabel(entry.armed) orelse entry.model.name();
    }

    fn place(kind: Kind) Entry {
        return .{ .armed = .{ .kind = kind }, .model = Model.of(kind) };
    }

    fn tip(entry: Entry) ?[]const u8 {
        return switch (entry.armed) {
            .none => switch (entry.model) {
                .crystalline_bud => "Edit the shared appearance of Crystalline Buds that grow when the hero dies.",
                else => null,
            },
            .start => "Move the starting point for this map. The arrow shows which way the hero will face.",
            .floor => "Resize the floor around its center. A smaller floor can drain ponds at the new edge.",
            .skybox => "Choose the sky or cavern ceiling for this map. Preview it as it appears at a crystal.",
            .ground => "Paint a ground level. Cutting through the rim of a pond drains it.",
            .cover => "Paint a material and its edge style. Underwater strokes change the pond bed.",
            .eraser => "Clear paint, borders, shallows and loose scenery. Keep ground height, deep water, structures, units and interactive objects.",
            .water => |water| switch (water) {
                .clear => "Fill an enclosed basin, or change an existing pond to clear water at its current level.",
                .murkwater => "Fill a basin or convert a pond. Wading in murkwater builds up poison.",
                .lava => "Fill an enclosed basin or convert a pond. Deep lava blocks movement.",
            },
            .shallows => |water| switch (water) {
                .clear => "Paint walkable water without a rim. Paint up to a drop to form a waterfall.",
                .murkwater => "Paint walkable water that builds up poison. It stays filled without a rim.",
                .lava => "Paint shallow lava. Wading in it drains health and builds up Burning.",
            },
            .area_border => "Split an area from boundary to boundary. Name either side for titles and triggers.",
            .favorite => null,
            .kind => |kind| switch (kind) {
                .pib => "A sword fighter that charges across open ground.",
                .slime => "Lunges, spreads poison and can split into smaller slimes.",
                .regal_slime => "Heals itself and nearby slimes.",
                .bloat => "Floats above the ground and leaves clouds of poisonous gas.",
                .sporeling => "Hops and lands in a cloud of confusing spores.",
                .skeleton_warrior => "Carries a double axe and a battered shield.",
                .fire_imp => "Slashes with its claws, breathes fire and throws bouncing fireballs.",
                .corruptor => "Stays rooted and releases rings of poisonous gas.",
                .mimic => "Hides in a chest. Hops, slaps, bites and grabs when opened.",
                .golem => "A heavy melee fighter with wide sweeps and a rushing punch.",
                .spine_spitter => "Fires spines at range and leaves a trail of mucus.",
                .twinned_centipede => "Burrows and erupts from the ground. Its bites can cause bleeding.",
                .mother_lantern => "A boss that calls larvae. Link fog doors to her with Set boss.",
                .larva => "A small attacker that leaps forward to bite.",
                .great_twinned_toad => "A field boss that stays calm until struck. Preview poses in the Object tab.",
                .fish => "Place in water. Fish stay on their own water level, even beside a waterfall.",
                .fireflies => "Place a roaming group. Scale sets its range and Lift sets its height.",
                .rope_bridge, .wood_bridge => "Rest both ends on land. A red outline means the span is too steep, blocked or missing a landing.",
                .trunk_bridge, .snag_bridge => "Place the bridge where it will land. Choose Fell from this end to set the starting bank.",
                .boulder => "Use Drop on location for a cave-in, or set how many flashes can break the boulder.",
                .broadcap, .bellcap, .tablecap => "The main stem blocks movement. Shape the cap, stem and gills in Generator.",
                .crate, .barrel => "Blocks movement on land. Find the floating version in Decor.",
                .floating_plank, .floating_crate, .floating_barrel => "Place on water. The hero can pass through floating debris.",
                .stalagmite => "Place a tapering stone spire. Its base blocks movement.",
                .rock_shelf, .basalt_columns => "Place solid rock. Change the seed to vary the formation.",
                .crystal_growth => "Place a decorative crystal cluster. It allows passage.",
                .floor_crystals => "Set a shallow vein of crystals into the floor.",
                .wall_crystals => "Place at a cliff foot, wall or pier. Adjust Lift to move the crystals up or down.",
                .wall_torch => "Mount on a wall or pier. The torch turns to face away from the surface.",
                .ladder => "Use Raise ladder to make it reachable only from the top until dropped.",
                .cave => "Place at a cliff foot. Name the door so other entrances can lead here.",
                .cliff_vines => "Decorate a cliff. Use Add door vines on a cave door to block an entrance.",
                .location => "Mark a region for light, weather or triggers. Drag a rectangle or click the corners of a polygon.",
                .chest => "Set contents after placement. A single chest can hold several kinds of loot.",
                .cracked_fragment => "Place loose loot. Use Set items to replace the Cracked Fragment or add more items.",
                .crystal => "Place a rest and save point. Its name appears in the save slot.",
                .iron_gate => "The arrow marks the opening side. Once open, the gate allows travel both ways.",
                .fog_door => "Leave room on both sides. Use Set boss to seal linked doors during the fight.",
                else => null,
            },
        };
    }

    fn nested(kind: Kind) Entry {
        var entry = place(kind);
        entry.indent = true;
        return entry;
    }
};

fn actionTip(action: editor.Action) ?[]const u8 {
    return switch (action) {
        .duplicate => "Make copies with fresh variations. Copy and paste to keep the original settings.",
        .reroll => "Roll a new seed and vary the angle, lean and size where supported.",
        .new_seed => "Change the generated variation without changing the angle, lean or size.",
        .raise_ladder => "The hero must drop this ladder from above before anyone can climb it.",
        .add_door_vines => "Block this entrance until the vines are cut.",
        .fill => "Fill connected ground up to the next water level. The rim must hold water on every side.",
        .drain => "Drain the connected pond. Floating debris settles on the bed.",
        .start_here => "Move the saved hero start to this spot.",
        .play_here => "Test the draft from this spot with a separate character. The hero start stays put.",
        .fell_here => "The trunk starts upright on this bank and falls toward the other end.",
        .reverse_gate => "Move the latch and opening side to the opposite face.",
        .set_boss => "Crossing seals every door linked to this boss until the boss dies. Unlinked doors never seal.",
        .name_crystal => "Show this name at rest and in the save slot. Leave it blank to use Crystal.",
        .name_door => "Other doors can lead to this name. Clearing it removes incoming links.",
        .link_door => "Choose a map and a named arrival door or the hero start. Apply to keep the link.",
        .name_location => "Give scripts and falling boulders a name to refer to.",
        .drop_on_location => "Link boulders to a named location. They fall on entry unless a trigger controls the fall.",
        .set_item, .set_contents => "Combine different items and set their quantities in one bundle.",
        .add_favorite => "Save a reusable copy now, separate from map undo. Names and destination links stay with the original.",
        .objects_only => "Remove terrain cells from the selection. The ground itself stays unchanged.",
        else => null,
    };
}

const Cover = terrain.Cover;

fn shapeButton(view: hud.View, shape: editor.Brush.Shape, gauges: usize) rl.Rectangle {
    const row = extraButton(view, 0, gauges);
    return ui.cell(row, 3, std.enums.values(editor.Brush.Shape).len, @intFromEnum(shape));
}

const paint_columns = 2;
const paint_row_pitch = 38;
const cover_grid_y = 245;
const section_gap = 33;
const cover_rows = ui.gridRows(std.enums.values(Cover).len, paint_columns);
const border_grid_y = cover_grid_y + (cover_rows + 2) * paint_row_pitch;
const borders = terrain.Border.paintable;

fn paintButton(view: hud.View, top: f32, i: usize) rl.Rectangle {
    return ui.gridCell(ui.inspectorRow(view, top, ui.button_height), paint_row_pitch, 4, paint_columns, i);
}

fn coverButton(view: hud.View, cover: Cover) rl.Rectangle {
    const index: usize = @intCast(@intFromEnum(cover));
    var box = paintButton(view, cover_grid_y, index);
    if (index % paint_columns == 0 and index + 1 == std.enums.values(Cover).len) box.width = ui.inspector_w;
    return box;
}

fn previewTileButton(view: hud.View) rl.Rectangle {
    return ui.inspectorRow(view, cover_grid_y + cover_rows * paint_row_pitch, ui.button_height);
}

fn borderButton(view: hud.View, i: usize) rl.Rectangle {
    return paintButton(view, border_grid_y, i);
}

fn borderSample(x: f32, y: f32, border: terrain.Border) void {
    const heights: [8]u8 = switch (border) {
        .inherit => unreachable,
        .blend, .straight => .{ 3, 4, 5, 6, 7, 8, 9, 10 },
        .natural => .{ 3, 3, 6, 7, 6, 9, 10, 9 },
        .frayed => .{ 4, 8, 3, 9, 5, 12, 6, 11 },
        .jagged => .{ 3, 5, 7, 3, 6, 9, 12, 7 },
        .tiled => .{ 3, 3, 3, 7, 7, 7, 11, 11 },
        .scallop => .{ 6, 3, 3, 6, 9, 6, 6, 9 },
        .speckle => .{ 4, 5, 3, 6, 8, 6, 10, 9 },
    };
    const column = 3;
    const tall = 17;
    hud.rect(x, y, column * heights.len, tall, ui.moss_ink);
    for (heights, 0..) |height, i| {
        const edge = x + column * @as(f32, @floatFromInt(i));
        const h: f32 = @floatFromInt(height);
        hud.rect(edge, y + h, column, tall - h, ui.chosen);
        if (border == .blend) hud.rect(edge, y + h - 2, column, 4, ui.confirm);
        if (border == .speckle and i % 2 == 0) hud.rect(edge, y + h - 3, 2, 2, ui.chosen);
    }
}

const foe_entries = entries: {
    var entries: [foes.placeable.len]Entry = undefined;
    for (foes.placeable, 0..) |kind, i| {
        const entry = Entry.place(@field(Kind, @tagName(kind)));
        if (entry.group() != .units) @compileError("missing Units model for " ++ @tagName(kind));
        entries[i] = entry;
    }
    break :entries entries;
};

const mushrooms_heading = "Mushrooms";

pub const palette = [_]Entry{.{ .armed = .start, .model = .hero }} ++ foe_entries ++ [_]Entry{
    .place(.bird),
    .place(.fish),
    .place(.rat),
    .place(.fireflies),
    .place(.tree),
    .nested(.bush),
    .nested(.trunk_bridge),
    .place(.snag),
    .nested(.snag_bridge),
    .place(.rope_bridge),
    .place(.wood_bridge),
    .place(.stump),
    .place(.shipwreck),
    .{ .armed = .none, .model = .rocks },
    .nested(.boulder),
    .nested(.rock),
    .place(.stalagmite),
    .place(.rock_shelf),
    .place(.basalt_columns),
    .heading(.broadcap, .props, mushrooms_heading),
    .nested(.broadcap),
    .nested(.bellcap),
    .nested(.tablecap),
    .heading(.debris, .props, null),
    .nested(.crate),
    .nested(.barrel),
    .place(.grass),
    .place(.tall_grass),
    .place(.cattails),
    .place(.flowers),
    .heading(.mushroom_cluster, .decor, mushrooms_heading),
    .nested(.mushroom_cluster),
    .nested(.puffballs),
    .nested(.shelf_fungus),
    .place(.small_rocks),
    .place(.crystal_growth),
    .place(.floor_crystals),
    .place(.wall_crystals),
    .heading(.debris, .decor, null),
    .nested(.plank),
    .nested(.floating_plank),
    .nested(.floating_crate),
    .nested(.floating_barrel),
    .{ .armed = .none, .model = .ruins },
    .nested(.arch),
    .nested(.pier),
    .nested(.wall),
    .place(.brazier),
    .nested(.standing_torch),
    .nested(.wall_torch),
    .{ .armed = .floor, .model = .floor },
    .{ .armed = .skybox, .model = .floor },
    .{ .armed = .{ .cover = .base }, .model = .floor },
    .{ .armed = .eraser, .model = .floor, .indent = true },
    .{ .armed = .ground, .model = .floor, .indent = true },
    .{ .armed = .{ .water = .clear }, .model = .floor, .indent = true },
    .{ .armed = .{ .water = .murkwater }, .model = .floor, .indent = true },
    .{ .armed = .{ .water = .lava }, .model = .floor, .indent = true },
    .{ .armed = .{ .shallows = .clear }, .model = .floor, .indent = true },
    .{ .armed = .{ .shallows = .murkwater }, .model = .floor, .indent = true },
    .{ .armed = .{ .shallows = .lava }, .model = .floor, .indent = true },
    .nested(.ramp),
    .nested(.ladder),
    .nested(.cave),
    .nested(.cliff_vines),
    .nested(.location),
    .{ .armed = .area_border, .model = .floor, .indent = true },
    .place(.chest),
    .place(.iron_gate),
    .place(.fog_door),
    .place(.crystal),
    .place(.cracked_fragment),
    .{ .armed = .none, .model = .crystalline_bud },
};

test "each rail menu fits above the group controls and file buttons" {
    const view = ui.view(hud.View.reference);
    for ([_]bool{ false, true }) |multi| {
        for (std.enums.values(Group)) |g| {
            var layout = PaletteLayout.init(view, g, multi);
            var reached = std.StaticBitSet(palette.len).initEmpty();
            for (0..(layout.count -| layout.rows) + 1) |first| {
                layout.first = first;
                var below: f32 = palette_top;
                for (palette, 0..) |entry, i| {
                    const box = layout.row(i) orelse continue;
                    try std.testing.expectEqual(g, entry.group());
                    try std.testing.expectEqual(below, box.y);
                    try std.testing.expect(box.height >= Size.small + 8);
                    below = box.y + box.height + ui.tab_gap;
                    reached.set(i);
                }
                try std.testing.expect(below <= layout.bottom);
            }
            for (palette, 0..) |entry, i| try std.testing.expectEqual(entry.group() == g, reached.isSet(i));
            try std.testing.expectEqual(g, firstOf(g).group());
        }
    }
    const last_row = groupRow(view, group_edits.len - 1);
    try std.testing.expect(last_row.y + last_row.height < fileButton(view, .new).y);
    var edge: f32 = 0;
    for (std.enums.values(FileAction)) |action| {
        const button_rect = fileButton(view, action);
        try std.testing.expect(button_rect.x >= edge and button_rect.width > 0);
        edge = button_rect.x + button_rect.width;
    }
}

test "crowded palettes scroll over the list and dispatch the last visible tool" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var draft = wardrobe.Looks{};
    for ([_]rl.Vector2{ @import("menu.zig").min_window, hud.View.reference, v2(1920, 1080) }) |size| {
        var panel = Panel{};
        defer panel.deinit();
        var look = editor_look.Look{};
        look.selectModel(.tree);
        e.arm(.{ .kind = .tree });
        const view = ui.view(size);
        const top = panel.railLayout(&e, &look, view);
        try std.testing.expect(top.count > top.rows);
        const index = for (palette, 0..) |entry, i| {
            if (std.meta.eql(entry.armed, editor.Armed{ .kind = .wall_torch })) break i;
        } else unreachable;
        try std.testing.expect(top.row(index) == null);
        const over = inside(view, railItem(0));
        try std.testing.expect(panel.overUi(view, over));
        _ = try panel.update(&e, &look, &draft, .{ .pointer = inside(view, fileButton(view, .save)), .wheel = -40 }, size, 0, area);
        try std.testing.expectEqual(0, panel.palette_focus.first);
        _ = try panel.update(&e, &look, &draft, .{ .pointer = over, .wheel = -40 }, size, 0, area);
        const bottom = panel.railLayout(&e, &look, view);
        try std.testing.expectEqual(top.count - top.rows, bottom.first);
        try std.testing.expectEqual(Kind.tree, e.armed.kind);
        const box = bottom.row(index).?;
        try std.testing.expect(box.y + box.height < fileButton(view, .new).y);
        _ = try panel.update(&e, &look, &draft, .{ .pointer = inside(view, box), .menu = .{ .mouse_pressed = true } }, size, 0, area);
        try std.testing.expectEqual(Kind.wall_torch, e.armed.kind);
        _ = try panel.update(&e, &look, &draft, .{ .pointer = over, .wheel = 40 }, size, 0, area);
        try std.testing.expectEqual(0, panel.palette_focus.first);
    }
}

test "the palette lists one cave door and each other placeable kind once" {
    for (std.enums.values(Kind)) |kind| {
        var n: usize = 0;
        for (palette) |entry| n += @intFromBool(std.meta.eql(entry.armed, editor.Armed{ .kind = kind }));
        const count: usize = switch (kind) {
            .gate, .vine_cave, .cave_exit => 0,
            else => 1,
        };
        try std.testing.expectEqual(count, n);
    }
}

const Group = Model.Group;
const map_title_button = ui.railRow(43, 32);
const game_view_button = ui.railRow(map_title_button.y + map_title_button.height + 3, 30);
const group_top = game_view_button.y + game_view_button.height + 4;
const palette_pitch = 32;
const group_columns = 2;
const favorites_tab = std.enums.values(Group).len;
const group_rows = ui.gridRows(favorites_tab + 1, group_columns);
const group_height = 24;
const group_pitch = group_height + ui.tab_gap;
const palette_top = group_top + group_rows * group_pitch + ui.tab_gap;

fn groupTab(g: Group) rl.Rectangle {
    return railTab(@intFromEnum(g));
}

fn railTab(i: usize) rl.Rectangle {
    return ui.gridCell(ui.railRow(group_top, group_height), group_pitch, ui.tab_gap, group_columns, i);
}

const PaletteLayout = struct {
    group: Group,
    bottom: f32,
    rows: usize,
    count: usize,
    first: usize = 0,

    fn init(view: hud.View, group: Group, multi: bool) PaletteLayout {
        const counts = comptime blk: {
            @setEvalBranchQuota(10000);
            var by_group = std.EnumArray(Group, usize).initFill(0);
            for (palette) |entry| by_group.getPtr(entry.group()).* += 1;
            break :blk by_group;
        };
        const bottom = if (multi) groupHeadingY(view) else fileButton(view, .new).y;
        return .{
            .group = group,
            .bottom = bottom,
            .rows = @intFromFloat((bottom - palette_top - 6) / palette_pitch),
            .count = counts.get(group),
        };
    }

    fn scroll(layout: *PaletteLayout, focus: *ListFocus, mouse: rl.Vector2, frame: controls.Frame) bool {
        focus.first = focus.firstShown(layout.count, layout.rows);
        if (layout.scrollableAt(mouse)) _ = focus.navigate(.{ .wheel = frame.wheel }, layout.count, layout.rows);
        const grabbed = focus.updateBar(mouse, frame.menu, railTrack(), railItem(layout.rows - 1), layout.count, layout.rows);
        layout.first = focus.first;
        return grabbed;
    }

    fn scrollableAt(layout: PaletteLayout, mouse: rl.Vector2) bool {
        return layout.count > layout.rows and mouse.x >= 0 and mouse.x < rail and mouse.y >= palette_top and mouse.y < layout.bottom;
    }

    fn drawBar(layout: PaletteLayout) void {
        const focus = ListFocus{ .first = layout.first };
        focus.drawBar(railTrack(), railItem(layout.rows - 1), layout.count, layout.rows);
    }

    fn row(layout: PaletteLayout, i: usize) ?rl.Rectangle {
        if (palette[i].group() != layout.group) return null;
        var index: usize = 0;
        for (palette[0..i]) |entry| index += @intFromBool(entry.group() == layout.group);
        if (index < layout.first or index >= layout.first + layout.rows) return null;
        const indent: f32 = if (palette[i].indent) 15 else 0;
        var box = railItem(index - layout.first);
        if (layout.count <= layout.rows) box.width = rail_w;
        box.x += indent;
        box.width -= indent;
        return box;
    }
};

fn railItem(i: usize) rl.Rectangle {
    var row = ui.stack(railTrack(), palette_pitch, i);
    row.width -= ui.list_bar.width + ui.tab_gap;
    return row;
}

fn railTrack() rl.Rectangle {
    return ui.railRow(palette_top, palette_pitch - ui.tab_gap);
}

fn firstOf(group: Group) Entry {
    for (palette) |entry| if (entry.group() == group) return entry;
    unreachable;
}

const inspector_body_y = 110;
const file_gap = 10;

fn fileButton(view: hud.View, action: FileAction) rl.Rectangle {
    const h = ui.file_button_height;
    const row = ui.railRow(ui.footerY(view) - file_gap - h, h);
    const gap = 3;
    const last = 62;
    if (action == .save_as) return .init(row.x + row.width - last, row.y, last, h);
    const regular = comptime std.enums.values(FileAction).len - 1;
    comptime std.debug.assert(@intFromEnum(FileAction.save_as) == regular);
    return ui.cell(.init(row.x, row.y, row.width - last - gap, h), gap, regular, @intFromEnum(action));
}

const group_edits = std.enums.values(editor.Editor.GroupEdit);
const group_labels = std.EnumArray(editor.Editor.GroupEdit, [:0]const u8).init(.{
    .move_x = "Move X",
    .move_z = "Move Z",
    .rotate = "Rotate",
    .scale = "Scale",
});

const edit_gap = 8;
const edit_pitch = 25;
const edit_height = 24;

fn groupRow(view: hud.View, i: usize) rl.Rectangle {
    const last = @as(f32, @floatFromInt(group_edits.len - 1));
    const top = fileButton(view, .new).y - edit_gap - edit_height - edit_pitch * last;
    return ui.stack(ui.railRow(top, edit_height), edit_pitch, i);
}

fn groupHeadingY(view: hud.View) f32 {
    return groupRow(view, 0).y - 30;
}

fn groupTransforming(e: *const editor.Editor, look: *const editor_look.Look) bool {
    return !look.isolated and e.selection.items.len > 1;
}

const step_w = 33;
const step_gap = 4;

fn groupStep(row: rl.Rectangle, plus: bool) rl.Rectangle {
    const span = 2 * step_w + step_gap;
    return ui.cell(rl.Rectangle.init(row.x + row.width - span, row.y, span, row.height), step_gap, 2, @intFromBool(plus));
}

fn backButton(view: hud.View) rl.Rectangle {
    var row = ui.railRow(ui.footerY(view), ui.back_button_height);
    row.width = 64;
    return row;
}

fn playButton(view: hud.View) rl.Rectangle {
    const back = backButton(view);
    const inset = back.width + file_gap;
    var row = ui.railRow(back.y, back.height);
    row.x += inset;
    row.width -= inset;
    return row;
}

pub const Tab = enum { object, look, script };

fn tabButton(view: hud.View, t: Tab) rl.Rectangle {
    return ui.tabStrip(view, 16, ui.tab_height, std.enums.values(Tab).len, @intFromEnum(t));
}

const Unselected = struct {
    heading: [:0]const u8 = "Nothing selected",
    settings: []const Setting = &.{},
    hint: [2][:0]const u8 = .{ "Pick a tool on the left or", "select an object on the map." },
};

fn unselected(armed: editor.Armed) Unselected {
    return switch (armed) {
        .floor => .{ .heading = "Floor", .settings = &floor_settings },
        .skybox => .{ .heading = "Skybox" },
        .ground => .{ .heading = "Ground", .settings = &ground_settings },
        .water => |kind| .{ .heading = armedLabel(armed).?, .hint = switch (kind) {
            .clear => .{ "Water settings apply", "to every map." },
            .murkwater => .{ "Fill an enclosed basin", "with murkwater." },
            .lava => .{ "Fill an enclosed basin", "with lava." },
        } },
        .shallows => .{ .heading = armedLabel(armed).?, .settings = &cover_settings, .hint = .{ "Shallows follow the", "ground height." } },
        .eraser => .{ .heading = "Eraser", .settings = &cover_settings, .hint = .{ "Erase textures, borders,", "shallows and scenery." } },
        .cover => .{ .heading = "Terrain brush", .settings = &cover_settings },
        .area_border => .{ .heading = armedLabel(armed).?, .hint = .{ "Draw a border between areas.", "Drag its points to reshape it." } },
        .kind => |kind| .{ .heading = armedLabel(armed).?, .hint = if (kind == .location)
            .{ "Click to add corners.", "Click the first to close." }
        else
            .{ "Click to place a copy.", esc ++ " Stop placing" } },
        .favorite => .{ .heading = "Favorite", .hint = .{ "Each copy keeps the", "saved settings." } },
        .start => .{ .heading = armedLabel(armed).?, .hint = .{ "Click to move the", "starting point." } },
        .none => .{},
    };
}

fn tunesWater(armed: editor.Armed) bool {
    return armed == .water and armed.water == .clear;
}

pub fn gaugesFor(e: *const editor.Editor) Gauges {
    const lead = e.lead() orelse {
        if (e.armed == .skybox) {
            const covered = e.map.skybox.covered(e.map.climate == .cave);
            return settings(&.{ .{ .sky = .red }, .{ .sky = .green }, .{ .sky = .blue }, .{ .sky = if (covered) .height else .clouds }, .{ .sky = if (covered) .stalactites else .stars } });
        }
        if (!tunesWater(e.armed)) return settings(unselected(e.armed).settings);
        var out = Gauges{};
        for (water_controls) |control| out.appendAssumeCapacity(.{ .setting = .{ .water = control } });
        return out;
    };
    var out = Gauges{};
    for (e.editable(lead)) |f| out.appendAssumeCapacity(.{ .field = f });
    return out;
}

const gauge_text = ui.RowText{ .label_x = 4, .label_size = Size.body, .value_inset = 6, .value_y = 1 };

fn gaugeRow(view: hud.View, i: usize) rl.Rectangle {
    return ui.stack(ui.inspectorRow(view, 104, 50), 54, i);
}

fn gaugeTrack(view: hud.View, i: usize) rl.Rectangle {
    const row = gaugeRow(view, i);
    return rl.Rectangle.init(row.x + 32, row.y + 30, row.width - 64, 12);
}

fn gaugeStep(view: hud.View, i: usize, plus: bool) rl.Rectangle {
    const row = gaugeRow(view, i);
    return rl.Rectangle.init(if (plus) row.x + row.width - 26 else row.x, row.y + 24, 26, 24);
}

const GaugeAt = struct {
    view: hud.View,
    i: usize,

    fn step(at: GaugeAt, plus: bool) rl.Rectangle {
        return gaugeStep(at.view, at.i, plus);
    }
};

fn extraButton(view: hud.View, i: usize, count: usize) rl.Rectangle {
    return ui.stack(ui.inspectorRow(view, gaugeRow(view, count).y + 6, ui.button_height), 40, i);
}

fn lightPreviewRow(view: hud.View, count: usize) rl.Rectangle {
    return extraButton(view, 0, count);
}

fn dayNightButton(row: rl.Rectangle, night: bool) rl.Rectangle {
    return ui.cell(row, 5, 2, @intFromBool(night));
}

fn pickDayNight(row: rl.Rectangle, mouse: rl.Vector2, night: *bool) bool {
    for ([_]bool{ false, true }) |choice| if (rl.checkCollisionPointRec(mouse, dayNightButton(row, choice))) {
        night.* = choice;
        return true;
    };
    return false;
}

fn drawDayNight(font: rl.Font, row: rl.Rectangle, night: bool) void {
    for ([_]bool{ false, true }) |choice| ui.toggleButton(font, dayNightButton(row, choice), if (choice) "View night" else "View day", night == choice, Size.small);
}

const SkyButton = enum {
    auto,
    open_sky,
    cavern,
    reset,

    fn box(choice: SkyButton, view: hud.View, count: usize) rl.Rectangle {
        return extraButton(view, @intFromEnum(choice), count);
    }

    fn mode(choice: SkyButton) ?world.Skybox.Mode {
        return switch (choice) {
            .reset => null,
            inline else => |tag| @field(world.Skybox.Mode, @tagName(tag)),
        };
    }
};

fn skyPreviewRow(view: hud.View, count: usize) rl.Rectangle {
    const buttons = std.enums.values(SkyButton);
    var row = buttons[buttons.len - 1].box(view, count);
    row.y += row.height + 8;
    return row;
}

fn lightTintTrack(track: rl.Rectangle, t: f32) void {
    const span = track.width / (world.light_tints.len - 1);
    for (world.light_tints, 0..) |tint, i| {
        const x = track.x + span * @as(f32, @floatFromInt(i));
        const x0 = @max(track.x, x - span * 0.5);
        const x1 = @min(track.x + track.width, x + span * 0.5);
        hud.rect(x0, track.y - 2, x1 - x0 - 1, track.height + 4, wardrobe.hexColor(tint.rgb, 255));
    }
    ui.knob(track, t);
}

const DetailRows = editor.DetailRows;

fn showsRows(e: *const editor.Editor, fields: []const Gauge) bool {
    if (fields.len != 0) return true;
    const p = e.firstPlacement() orelse return false;
    return editor.extras(&p).len != 0 or DetailRows.of(p.kind) != .none;
}

fn detailRow(view: hud.View, i: usize, fields: usize, extras: usize) rl.Rectangle {
    return ui.stack(ui.inspectorRow(view, extraButton(view, extras, fields).y + 30, 36), 39, i);
}

fn generatorChoice(view: hud.View, first: rl.Rectangle, count: usize, i: usize) rl.Rectangle {
    const room = view.h - first.y - 60;
    const pitch = @min(first.height + 3, @floor(room / @as(f32, @floatFromInt(count))));
    return ui.stack(ui.inspectorRow(view, first.y, pitch - 3), pitch, i);
}

fn placementLabel(at: *const world.Placement, index: usize) world.Name {
    var name = world.Name{};
    name.writer().print("{s} #{d}", .{ editor.kindLabel(at.kind), index + 1 }) catch unreachable;
    return name;
}

const LinkFields = struct {
    const Mode = enum { name_crystal, name_door, link_door, name_location, drop_on_location, set_boss };

    fn bossLabel(at: *const world.Placement, index: usize) world.Name {
        var name = placementLabel(at, index);
        name.writer().print(" ({d:.1}, {d:.1})", .{ at.x, at.z }) catch unreachable;
        return name;
    }

    id: u32,
    mode: Mode,
    boss_id: ?u32 = null,
    values: [2]world.Name = @splat(.{}),
    picker: ?LinkPicker = null,
    message: ?[:0]const u8 = null,

    fn labels(d: *const LinkFields) []const [:0]const u8 {
        return switch (d.mode) {
            .name_crystal => &.{"Crystal name"},
            .name_door => &.{"Door name"},
            .link_door => &.{ "Destination map", "Target door" },
            .name_location => &.{"Location name"},
            .drop_on_location => &.{"Location"},
            .set_boss => &.{"Boss"},
        };
    }

    fn selecting(d: *const LinkFields) bool {
        return d.mode == .link_door or d.mode == .drop_on_location or d.mode == .set_boss;
    }

    fn mapField(d: *const LinkFields, field: usize) bool {
        return d.mode == .link_door and field == 0;
    }

    fn matches(d: *const LinkFields, field: usize, name: []const u8) bool {
        const current = d.values[field].constSlice();
        return if (d.mapField(field)) map_files.sameName(name, current) else world.sameLabel(name, current);
    }

    fn emptyLabel(d: *const LinkFields, field: usize) [:0]const u8 {
        if (d.mode == .drop_on_location or d.mode == .set_boss) return "None";
        if (field == 0) return "This map";
        return if (d.values[0].len == 0) "No explicit destination" else "Hero start";
    }

    fn optionNames(d: *const LinkFields, e: *const editor.Editor, field: usize) ![][]const u8 {
        if (d.mapField(field)) return e.store.listDestinations(gpa, map_files.isFixture(e.name.constSlice()));
        const map = d.values[0].constSlice();
        const local = d.mode != .link_door or e.localDestination(map);
        var remote: world.World = undefined;
        if (!local) remote = try e.store.load(map);
        defer if (!local) remote.deinit();
        const w = if (local) &e.map else &remote;
        var names = std.ArrayList([]const u8).init(gpa);
        errdefer {
            for (names.items) |name| gpa.free(name);
            names.deinit();
        }
        for (w.placements.items) |*at| {
            const name = if (d.mode == .drop_on_location) location: {
                if (at.kind != .location) continue;
                break :location at.location_name.constSlice();
            } else door: {
                if (local and at.id == d.id) continue;
                break :door at.door_name.constSlice();
            };
            if (name.len == 0) continue;
            try names.ensureUnusedCapacity(1);
            names.appendAssumeCapacity(try gpa.dupe(u8, name));
        }
        map_files.sortNames(names.items);
        return names.toOwnedSlice();
    }

    fn dropPicker(d: *LinkFields) void {
        const pick = d.picker orelse return;
        if (pick.bosses) |bosses| {
            gpa.free(bosses);
            gpa.free(pick.names);
        } else map_files.freeNames(gpa, pick.names);
        d.picker = null;
    }

    fn title(d: *const LinkFields) [:0]const u8 {
        return switch (d.mode) {
            inline else => |mode| @field(editor.Action, @tagName(mode)).label(),
        };
    }

    fn update(d: *LinkFields, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (d.picker) |*pick| {
            pick.focus.update(c.in, pick.names, 1, pick.visible());
            if (pick.focus.updateBar(c.mouse, c.pointerButtons(), pick.row(c.box, c.view, 0), pick.row(c.box, c.view, pick.visible() - 1), pick.names.len + 1, pick.visible())) return .none;
            if (!ui.ListFocus.confirmed(c.in)) return .none;
            defer d.dropPicker();
            const rows = struct {
                pick: @TypeOf(pick),
                c: *const PromptInput,
                pub fn row(r: @This(), i: usize) rl.Rectangle {
                    return r.pick.row(r.c.box, r.c.view, i);
                }
            }{ .pick = pick, .c = c };
            if (pick.focus.chosen(c.in, c.mouse, pick.visible(), rows)) |i| {
                const name = pick.name(i);
                if (d.mapField(pick.field) and name.len != 0) {
                    if (!world.validDestination(name)) {
                        d.message = "This filename cannot be used as a destination.";
                        return .none;
                    }
                    if (!e.localDestination(name)) {
                        var remote = e.store.load(name) catch |err| {
                            e.say(open_failed, .{ name, @errorName(err) });
                            return .none;
                        };
                        remote.deinit();
                    }
                }
                if (d.mapField(pick.field) and !d.matches(pick.field, name)) d.values[1] = .{};
                if (d.mode == .set_boss) d.boss_id = pick.bossId(pick.focus.first + i);
                d.values[pick.field] = world.boundedName(name);
                d.message = null;
            }
            return .none;
        }
        if (d.selecting()) {
            if (c.in.pressed) for (0..d.labels().len) |i| {
                if (!rl.checkCollisionPointRec(c.mouse, linkInput(c.box, i))) continue;
                d.picker = LinkPicker.open(d, e, i) catch |err| {
                    e.say("Could not list targets: {s}", .{@errorName(err)});
                    return .none;
                };
                const pick = &d.picker.?;
                for (1..pick.names.len + 1) |index| {
                    if (pick.selected(d, index)) {
                        pick.focus.reveal(index, pick.visible());
                        break;
                    }
                }
                return .none;
            };
        } else if (c.in.typed.len != 0 or c.in.backspace) {
            editName(&d.values[0], c.in, if (d.mode == .name_crystal) .title else .identifier);
            d.message = null;
        }
        if (c.answer == .create) {
            const value = d.values[0].constSlice();
            const edited = switch (d.mode) {
                .name_crystal => e.editCrystalName(d.id, value),
                .name_door => e.editDoor(d.id, .{ .name = value }),
                .link_door => e.editDoor(d.id, .{ .link = .{ .map = value, .door = d.values[1].constSlice() } }),
                .name_location, .drop_on_location => e.editLocationName(d.id, value),
                .set_boss => e.setBoss(d.id, d.boss_id),
            };
            edited catch |err| {
                d.message = switch (err) {
                    error.DuplicateDoorName => "That door name is already used on this map.",
                    error.DuplicateLocationName => "That location name is already used on this map.",
                    error.UnknownLocation => "There is no location with that name on this map.",
                    else => return err,
                };
                return .none;
            };
            p.closePrompt();
        } else if (c.answer == .cancel) p.closePrompt();
        return .none;
    }

    fn draw(d: *const LinkFields, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, d.title());
        for (d.labels(), 0..) |label, i| {
            const row = linkInput(c.box, i);
            text(c.font, label, row.x, row.y - ui.label_rise, Size.body, pen);
            if (d.selecting()) {
                const name = d.values[i].constSlice();
                const shown = fitName(c.font, &buf, if (name.len == 0) d.emptyLabel(i) else name, row.width - ui.field_reserve, Size.value);
                const expanded = d.picker != null and d.picker.?.field == i;
                ui.fieldTile(c.font, row, shown, if (expanded) .expanded else .pick, Size.value);
            } else {
                drawName(c.font, row, d.values[i].constSlice(), &buf, d.message != null);
                if (d.mode != .name_crystal) text(c.font, identifier_hint, row.x, row.y + row.height + 10, Size.small, ui.muted);
            }
        }
        if (d.message) |message| text(c.font, message, c.box.x + prompt_inset, c.box.y + 228, Size.body, warn);
        c.buttons("Apply", true);
        if (d.picker == null) promptCommands(c.view, "Apply");
        if (d.picker) |pick| {
            const first = pick.row(c.box, c.view, 0);
            const last = pick.row(c.box, c.view, pick.visible() - 1);
            const bounds = rl.Rectangle.init(first.x, first.y, first.width, last.y + last.height - first.y);
            rl.drawRectangleRec(hud.outset(bounds, 2), moss_ink);
            for (0..pick.visible()) |i| {
                const row = pick.row(c.box, c.view, i);
                const name = pick.name(i);
                const shown = hud.copyText(&buf, if (name.len == 0) d.emptyLabel(pick.field) else name);
                const focused = pick.focus.index == pick.focus.first + i;
                ui.labeledTile(c.font, row, hud.fitText(c.font, shown, row.width - 28, Size.body), 12, ui.rowColors(focused), Size.body);
                if (pick.selected(d, pick.focus.first + i)) ui.currentMark(row, 3, 4, focused);
            }
            const footer = ui.stack(first, LinkPicker.pitch, pick.visible());
            rl.drawRectangleRec(hud.outset(footer, 2), moss_ink);
            rl.drawRectangleRec(footer, forest);
            c.listHint(pick.focus, "Choose", hud.outset(footer, -6));
            pick.focus.drawBar(first, last, pick.names.len + 1, pick.visible());
        }
    }
};

const ListFocus = ui.ListFocus;

const LinkPicker = struct {
    field: usize,
    names: [][]const u8,
    bosses: ?[]Boss = null,
    focus: ListFocus = .{},

    const Boss = struct {
        id: u32,
        label: world.Name,

        fn less(_: void, a: Boss, b: Boss) bool {
            return std.mem.lessThan(u8, a.label.constSlice(), b.label.constSlice());
        }
    };

    fn open(d: *const LinkFields, e: *const editor.Editor, field: usize) !LinkPicker {
        if (d.mode != .set_boss) return .{ .field = field, .names = try d.optionNames(e, field) };
        var options = std.ArrayList(Boss).init(gpa);
        defer options.deinit();
        for (e.map.placements.items, 0..) |*at, i| {
            if (editor.bossCandidate(at.kind)) try options.append(.{ .id = at.id, .label = LinkFields.bossLabel(at, i) });
        }
        std.mem.sort(Boss, options.items, {}, Boss.less);
        const names = try gpa.alloc([]const u8, options.items.len);
        errdefer gpa.free(names);
        const bosses = try options.toOwnedSlice();
        for (names, bosses) |*name_, *boss| name_.* = boss.label.constSlice();
        return .{ .field = field, .names = names, .bosses = bosses };
    }

    fn bossId(p: LinkPicker, index: usize) ?u32 {
        return if (index == 0) null else p.bosses.?[index - 1].id;
    }

    fn selected(p: LinkPicker, d: *const LinkFields, index: usize) bool {
        if (p.bosses != null) return d.boss_id == p.bossId(index);
        return d.matches(p.field, if (index == 0) "" else p.names[index - 1]);
    }

    const rows = 7;
    const pitch = 34;

    fn visible(p: LinkPicker) usize {
        return @min(rows, p.names.len + 1);
    }

    fn row(p: LinkPicker, box: rl.Rectangle, view: hud.View, i: usize) rl.Rectangle {
        const anchor = linkInput(box, p.field);
        const height: f32 = @floatFromInt((p.visible() + 1) * pitch);
        const top = ui.popupTop(anchor, height, 2, 2, view.h);
        return ui.stack(rl.Rectangle.init(anchor.x, top, anchor.width, pitch), pitch, i);
    }

    fn name(p: LinkPicker, i: usize) []const u8 {
        const index = p.focus.first + i;
        return if (index == 0) "" else p.names[index - 1];
    }
};

const FavoriteAction = enum {
    rename,
    remove,

    const all = std.enums.values(FavoriteAction);

    fn label(a: FavoriteAction) [:0]const u8 {
        return ui.tagTitle(a);
    }
};

const FavoriteMenu = struct { screen: rl.Vector2, index: usize };

const RemoveFavorite = struct {
    index: usize,

    fn update(f: *const RemoveFavorite, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (!c.in.pressed) return .none;
        if (rl.checkCollisionPointRec(c.mouse, newButton(c.box, .create))) {
            e.removeFavorite(f.index) catch |err| {
                var buf: [editor.message_capacity]u8 = undefined;
                e.say("{s}", .{favoriteFailure(&buf, err)});
            };
        } else if (!rl.checkCollisionPointRec(c.mouse, newButton(c.box, .cancel))) return .none;
        p.closePrompt();
        return .none;
    }

    fn draw(f: *const RemoveFavorite, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, "Remove from Favorites?");
        const row = linkInput(c.box, 0);
        const name = fitName(c.font, &buf, c.e.favorites.items()[f.index].name.constSlice(), row.width, Size.section);
        text(c.font, name, row.x, row.y, Size.section, ui.chosen);
        ui.lines(c.font, .{ "Placed copies stay on the map.", "Removal is permanent." }, row.x, row.y + 50, Size.body, pen);
        button(c.font, newButton(c.box, .create), "Remove", ui.danger, Size.button);
        button(c.font, newButton(c.box, .cancel), "Cancel", ui.secondary, Size.button);
    }
};

const FavoriteName = struct {
    target: union(enum) { add: u32, rename: usize },
    name: world.Name = .{},
    failure: ?anyerror = null,

    fn apply(f: *const FavoriteName, e: *editor.Editor) !void {
        switch (f.target) {
            .add => |id| try e.addFavorite(id, f.name.constSlice()),
            .rename => |index| try e.favorites.rename(index, f.name.constSlice()),
        }
    }

    fn ready(edit: *const FavoriteName) bool {
        return edit.name.len > 0;
    }

    fn update(edit: *FavoriteName, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (c.in.typed.len != 0 or c.in.backspace) {
            editName(&edit.name, c.in, .title);
            edit.failure = null;
        }
        if (c.answer == .create) {
            edit.apply(e) catch |err| {
                edit.failure = err;
                return .none;
            };
            if (edit.target == .add) p.favorites_focus.first = e.favorites.items().len;
            p.closePrompt();
        } else if (c.answer == .cancel) p.closePrompt();
        return .none;
    }

    fn draw(edit: *const FavoriteName, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, if (edit.target == .rename) "Rename favorite" else "Name favorite");
        drawName(c.font, linkInput(c.box, 0), edit.name.constSlice(), &buf, edit.failure != null);
        if (edit.failure) |err| text(c.font, favoriteFailure(&buf, err), c.box.x + prompt_inset, c.box.y + 148, Size.body, warn);
        c.drawAnswers("Apply", edit.ready() and edit.failure != @as(?anyerror, error.FavoriteNameInUse));
    }
};

fn favoriteFailure(buf: []u8, err: anyerror) [:0]const u8 {
    return switch (err) {
        error.UnnamedFavorite => "Enter a name.",
        error.FavoriteNameInUse => "A favorite already uses that name.",
        error.UnreadableFavoritesOnDisk => "The favorites file could not be read.",
        else => std.fmt.bufPrintZ(buf, "Could not save favorites ({s})", .{@errorName(err)}) catch "Could not save favorites",
    };
}

const prompt_text = world.name_capacity + 32;
const open_failed = "Could not open {s}: {s}";

const PromptInput = struct {
    in: editor_input.Input,
    view: hud.View,
    box: rl.Rectangle,
    mouse: rl.Vector2,
    answer: ?NewChoice,
    area: *arena.Arena,

    fn pointerButtons(c: *const PromptInput) controls.MenuInput {
        return .{ .mouse_pressed = c.in.pressed, .mouse_down = c.in.down, .mouse_released = c.in.released };
    }
};

const PromptPaint = struct {
    e: *const editor.Editor,
    font: rl.Font,
    view: hud.View,
    box: rl.Rectangle,
    pad: bool,

    fn buttons(c: PromptPaint, label: [:0]const u8, ready: bool) void {
        button(c.font, newButton(c.box, .create), label, if (ready) ui.approve else ui.quiet, Size.button);
        button(c.font, newButton(c.box, .cancel), "Cancel", ui.quiet, Size.button);
    }

    fn drawAnswers(c: PromptPaint, label: [:0]const u8, ready: bool) void {
        c.buttons(label, ready);
        promptCommands(c.view, if (ready) label else null);
    }

    fn listHint(c: PromptPaint, focus: ListFocus, action: [:0]const u8, row: rl.Rectangle) void {
        var commands = ui.listCommands(c.pad, action);
        var buf: [prompt_text]u8 = undefined;
        if (!c.pad) commands.add(if (focus.prefix.len == 0) "Type to jump" else hud.copyText(&buf, focus.prefix.constSlice()));
        commands.draw(row, ui.muted);
    }
};

const AreaName = struct {
    edit: editor.AreaEdit,
    title: world.Name = .{},
    message: ?[:0]const u8 = null,

    fn ready(edit: *const AreaName) bool {
        return edit.title.len > 0;
    }

    fn update(edit: *AreaName, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (c.in.typed.len != 0 or c.in.backspace) {
            editName(&edit.title, c.in, .title);
            edit.message = null;
        }
        if (c.answer == .create) {
            e.editArea(edit.edit, world.titleName(edit.title.constSlice())) catch |err| {
                edit.message = switch (err) {
                    error.InvalidAreaTitle => "Enter an area name.",
                    error.DuplicateLocationName => "That location name is already used.",
                    error.InvalidAreaBorder => "The border must divide one area.",
                    error.TooManyAreas => "This map has reached its area limit.",
                    else => return err,
                };
                return .none;
            };
            p.closePrompt();
        } else if (c.answer == .cancel) p.closePrompt();
        return .none;
    }

    fn draw(edit: *const AreaName, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, if (edit.edit == .rename) "Rename area" else "Name area");
        drawName(c.font, linkInput(c.box, 0), edit.title.constSlice(), &buf, edit.message != null);
        if (edit.message) |message| text(c.font, message, c.box.x + prompt_inset, c.box.y + 188, Size.body, warn);
        c.drawAnswers("Apply", edit.ready());
    }
};

const OpenMap = struct {
    names: [][]const u8,
    tests: bool,
    focus: ListFocus = .{},

    fn update(o: *OpenMap, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        o.focus.update(c.in, o.names, 1, open_rows);
        if (o.focus.updateBar(c.mouse, c.pointerButtons(), listRow(c.box, 0), listRow(c.box, open_rows - 1), o.names.len + 1, open_rows)) return .none;
        if (c.in.pressed and rl.checkCollisionPointRec(c.mouse, openCancel(c.box))) {
            p.closePrompt();
            return .none;
        }
        if (!ui.ListFocus.confirmed(c.in)) return .none;
        const first = o.focus.first;
        const rows = struct {
            box: rl.Rectangle,
            pub fn row(r: @This(), i: usize) rl.Rectangle {
                return listRow(r.box, i);
            }
        }{ .box = c.box };
        if (o.focus.chosen(c.in, c.mouse, @min(o.names.len + 1, first + open_rows) - first, rows)) |i| {
            if (first + i == 0) {
                p.openMapPicker(e, !o.tests);
                return .none;
            }
            const name = o.names[first + i - 1];
            e.open(name, c.area) catch |err| {
                e.say(open_failed, .{ name, @errorName(err) });
                p.closePrompt();
                return .none;
            };
            p.closePrompt();
            return .opened;
        }
        return .none;
    }

    fn draw(o: *const OpenMap, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, if (o.tests) "Test maps" else "Open map");
        const total = o.names.len + 1;
        const count = ui.listCount(&buf, o.focus, total);
        ui.textRight(c.font, count, c.box, prompt_inset, c.box.y + 23, Size.body, moss_ink);
        const first = o.focus.first;
        for (first..@min(total, first + open_rows)) |index| {
            const row = listRow(c.box, index - first);
            const folder = if (o.tests) "Back to maps" else "test/";
            const name = if (index == 0) folder else o.names[index - 1];
            const shown = fitName(c.font, &buf, name, row.width - 24, Size.body);
            ui.labeledTile(c.font, row, shown, 8, ui.rowColors(index == o.focus.index), Size.body);
        }
        o.focus.drawBar(listRow(c.box, 0), listRow(c.box, open_rows - 1), total, open_rows);
        const cancel = openCancel(c.box);
        c.listHint(o.focus, "Open", rl.Rectangle.init(c.box.x + prompt_inset, cancel.y, cancel.x - c.box.x - prompt_inset, cancel.height));
        button(c.font, openCancel(c.box), "Cancel", ui.secondary, Size.button);
    }
};

const ItemPick = struct {
    id: ?u32,
    action: editor.Action,
    loot: world.Loot,

    fn ready(pick: *const ItemPick) bool {
        return pick.loot.total() != 0;
    }

    fn update(pick: *ItemPick, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        if (c.answer == .create) {
            if (pick.ready()) {
                try e.setLoot(pick.id, pick.loot);
                p.closePrompt();
            }
            return .none;
        }
        if (!c.in.pressed) return .none;
        if (c.answer == .cancel) {
            p.closePrompt();
            return .none;
        }
        for (std.enums.values(world.Item), 0..) |item, i| {
            const plus = ui.stepAt(c.mouse, itemButton(c.box, i), lootStep) orelse continue;
            const count = pick.loot.count(item);
            pick.loot.set(item, if (plus) count +| 1 else count -| 1);
            break;
        }
        return .none;
    }

    fn draw(pick: *const ItemPick, c: PromptPaint) void {
        promptTitle(c.font, c.box, pick.action.label());
        for (std.enums.values(world.Item), 0..) |item, i| {
            const row = itemButton(c.box, i);
            const count = pick.loot.count(item);
            const colors = ui.rowColors(count != 0);
            const minus = lootStep(row, false);
            const size = @import("dialog_view.zig").fit(c.font, item.name(), Size.body, minus.x - row.x - 12);
            ui.labeledTile(c.font, row, item.name(), 8, colors, size);
            ui.stepButtons(c.font, row, lootStep, colors);
            var count_buf: [4]u8 = undefined;
            const label = std.fmt.bufPrintZ(&count_buf, "{d}", .{count}) catch unreachable;
            const bounds = rl.Rectangle.init(minus.x + minus.width, row.y, lootStep(row, true).x - (minus.x + minus.width), row.height);
            const count_size = @import("dialog_view.zig").fit(c.font, label, Size.small, bounds.width - 2);
            text(c.font, label, ui.centeredX(c.font, bounds, label, count_size), ui.middleY(bounds, count_size), count_size, colors.ink);
        }
        c.drawAnswers("Apply", pick.ready());
    }
};

const UnsavedPrompt = struct {
    fn update(destination: Destination, p: *Panel, c: *const PromptInput) Request {
        if (!c.in.pressed) return .none;
        for (std.enums.values(LeaveChoice), 0..) |choice, i| if (rl.checkCollisionPointRec(c.mouse, promptButton(c.box, i, leave_choices))) {
            p.closePrompt();
            return switch (choice) {
                .save => .{ .save = .{ .then = destination } },
                .discard => .{ .discard = destination },
                .cancel => .none,
            };
        };
        return .none;
    }

    fn draw(destination: Destination, c: PromptPaint) void {
        promptTitle(c.font, c.box, if (destination == .leave) "Leave the editor?" else "Unsaved changes");
        text(c.font, switch (destination) {
            .leave => "Save the map and models before leaving?",
            .quit => "Save the map and models before quitting?",
            .open => "Save the current map before opening another?",
            .new => "Save the current map before creating another?",
        }, c.box.x + prompt_inset, c.box.y + 70, Size.body, moss_ink);
        for (std.enums.values(LeaveChoice), 0..) |choice, i| button(c.font, promptButton(c.box, i, leave_choices), ui.tagTitle(choice), switch (choice) {
            .save => ui.approve,
            .discard => ui.danger,
            .cancel => ui.quiet,
        }, Size.button);
    }
};

const LeavePrompt = struct {
    fn update(p: *Panel, c: *const PromptInput) Request {
        if (c.answer == .create) {
            p.closePrompt();
            return .leave;
        }
        if (c.answer == .cancel) p.closePrompt();
        return .none;
    }

    fn draw(c: PromptPaint) void {
        promptTitle(c.font, c.box, "Leave the editor?");
        c.drawAnswers("Return to menu", true);
    }
};

pub const Prompt = union(enum) {
    unsaved: Destination,
    leave,
    new: NewMap,
    title: Title,
    area: AreaName,
    rename_file: FileRename,
    open: OpenMap,
    link: LinkFields,
    item: ItemPick,
    menu: editor.Menu,
    favorite_name: FavoriteName,
    favorite_menu: FavoriteMenu,
    remove_favorite: RemoveFavorite,

    fn dismissible(p: Prompt) bool {
        return p == .menu or p == .item or p == .favorite_menu;
    }

    const Title = struct {
        text: world.Name = .{},
        can_rename: bool = false,

        fn update(value: *Title, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
            editName(&value.text, c.in, .title);
            if (c.answer == .create) {
                try e.setMapTitle(value.text.constSlice());
                p.closePrompt();
            } else if (c.answer == .cancel) {
                p.closePrompt();
            } else if (c.in.pressed and value.can_rename and rl.checkCollisionPointRec(c.mouse, renameFileButton(c.box))) {
                p.openPrompt(.{ .rename_file = .{ .name = e.name, .title_draft = value.* } });
            }
            return .none;
        }

        fn draw(value: *const Title, c: PromptPaint) void {
            var buf: [prompt_text]u8 = undefined;
            promptTitle(c.font, c.box, "Map title");
            drawName(c.font, linkInput(c.box, 0), value.text.constSlice(), &buf, false);
            if (value.can_rename) button(c.font, renameFileButton(c.box), "Rename map file", ui.quiet, Size.button);
            c.drawAnswers("Apply", true);
        }
    };

    pub const NewMap = struct {
        name: world.Name = world.no_name,
        w: f32 = world.default_floor,
        d: f32 = world.default_floor,
        save_as: ?Save = null,
        name_error: ?anyerror = null,
        dragging: ?Dimension = null,
        floor_fit: ?struct { floor: world.Floor, fits: bool } = null,

        fn floor(n: *NewMap, dimension: Dimension) *f32 {
            return dimension.in(n);
        }

        pub fn refreshFit(n: *NewMap, e: *const editor.Editor) void {
            if (n.save_as == null) return;
            const proposed = world.Floor.of(n.w, n.d);
            if (n.floor_fit) |cached| if (std.meta.eql(cached.floor, proposed)) return;
            n.floor_fit = .{ .floor = proposed, .fits = e.fitsFloor(n.w, n.d) };
        }

        fn floorFits(n: *const NewMap) bool {
            return if (n.floor_fit) |cached| cached.fits else true;
        }

        fn ready(n: *const NewMap) bool {
            return n.name.len > 0 and n.floorFits();
        }

        fn update(n: *NewMap, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
            if (c.in.typed.len != 0 or c.in.backspace) {
                const previous = n.name;
                editName(&n.name, c.in, .filename);
                if (!std.mem.eql(u8, previous.constSlice(), n.name.constSlice())) n.name_error = null;
            }
            if (c.in.pressed) {
                n.dragging = null;
                for (std.enums.values(Dimension), 0..) |setting, i| {
                    if (rl.checkCollisionPointRec(c.mouse, hud.outset(promptTrack(c.box, i), 10))) n.dragging = setting;
                }
            }
            if (n.dragging) |setting| {
                if (c.in.pressed or c.in.down or c.in.released) {
                    const track = promptTrack(c.box, @intFromEnum(setting));
                    n.floor(setting).* = ui.valueAt(setting.range(), track, c.mouse.x);
                }
                if (!c.in.down or c.in.released) n.dragging = null;
            }
            n.refreshFit(e);
            if (c.answer == .create and n.ready()) {
                const exists = e.store.contains(n.name.constSlice()) catch |err| {
                    n.name_error = err;
                    return .none;
                };
                if (exists) {
                    n.name_error = error.MapNameInUse;
                    return .none;
                }
                if (n.save_as) |save| {
                    const request = Save{ .then = save.then, .copy = .{ .name = n.name, .w = n.w, .d = n.d } };
                    p.closePrompt();
                    return .{ .save = request };
                }
                e.newMap(n.name.constSlice(), n.w, n.d);
                p.closePrompt();
                return .none;
            }
            if (c.answer == .cancel) p.closePrompt();
            return .none;
        }

        fn draw(n: *const NewMap, c: PromptPaint) void {
            var buf: [prompt_text]u8 = undefined;
            promptTitle(c.font, c.box, if (n.save_as == null) "New map" else "Save map as");
            text(c.font, "Filename", c.box.x + prompt_inset, c.box.y + 62, Size.small, moss_ink);
            drawName(c.font, promptRow(c.box, c.box.y + 84, ui.button_height), n.name.constSlice(), &buf, n.name_error != null);
            const hint: [:0]const u8 = if (n.name_error) |err| switch (err) {
                error.MapNameInUse => "Filename in use. Choose another name.",
                else => "Could not check the filename. Try again.",
            } else identifier_hint;
            text(c.font, hint, c.box.x + prompt_inset, c.box.y + 124, Size.caption, if (n.name_error != null) warn else ui.muted);
            var floors = n.*;
            for (std.enums.values(Dimension), 0..) |setting, i| {
                const track = promptTrack(c.box, i);
                const value = floors.floor(setting).*;
                const r = setting.range();
                var number: [32]u8 = undefined;
                const label = std.fmt.bufPrintZ(&buf, "{s}: {s} m", .{ setting.label(), ui.valueText(&number, r.step, value) }) catch unreachable;
                text(c.font, label, track.x, track.y - ui.label_rise, Size.body, pen);
                ui.gauge(track, r.fraction(value), moss_ink);
            }
            if (!n.floorFits()) text(c.font, "Objects, area borders and the hero start must fit.", c.box.x + prompt_inset, c.box.y + 251, Size.caption, warn);
            c.drawAnswers(if (n.save_as == null) "Create" else "Save", n.ready() and n.name_error != @as(?anyerror, error.MapNameInUse));
        }
    };
};

const FileRename = struct {
    name: world.Name,
    title_draft: Prompt.Title,
    failure: ?anyerror = null,

    fn changed(rename: FileRename, e: *const editor.Editor) bool {
        return rename.name.len != 0 and !map_files.sameName(rename.name.constSlice(), e.name.constSlice());
    }

    fn update(rename: *FileRename, p: *Panel, e: *editor.Editor, c: *const PromptInput) !Request {
        const previous = rename.name;
        editName(&rename.name, c.in, .filename);
        if (!std.mem.eql(u8, previous.constSlice(), rename.name.constSlice())) rename.failure = null;
        if (c.answer == .create) {
            if (!rename.changed(e)) return .none;
            const before = e.name;
            const draft = rename.title_draft;
            const retitled = !std.mem.eql(u8, draft.text.constSlice(), e.map.name.constSlice());
            e.renameFile(rename.name.constSlice()) catch |err| {
                rename.failure = err;
                return .none;
            };
            if (retitled) p.openPrompt(.{ .title = draft }) else p.closePrompt();
            return .{ .renamed = .{ .before = before, .after = e.name } };
        }
        if (c.answer == .cancel) p.openPrompt(.{ .title = rename.title_draft });
        return .none;
    }

    fn draw(rename: *const FileRename, c: PromptPaint) void {
        var buf: [prompt_text]u8 = undefined;
        promptTitle(c.font, c.box, "Rename map file");
        drawName(c.font, linkInput(c.box, 0), rename.name.constSlice(), &buf, rename.failure != null);
        text(c.font, "Filename", c.box.x + prompt_inset, c.box.y + 65, Size.body, pen);
        text(c.font, identifier_hint, c.box.x + prompt_inset, c.box.y + 136, Size.small, ui.muted);
        text(c.font, "Saves this map and updates linked doors.", c.box.x + prompt_inset, c.box.y + 178, Size.body, pen);
        if (rename.failure) |err| {
            const message = switch (err) {
                error.MapNameInUse => "That filename is already used.",
                error.MapFileMissing => "Save a map file before renaming it.",
                error.SaveReadFailed => "Could not read a save. Try again.",
                error.LinkedFileChanged => "A linked file changed. Try again.",
                error.LinkRollbackFailed => "Some files could not be restored.",
                else => std.fmt.bufPrintZ(&buf, "Rename failed ({s})", .{@errorName(err)}) catch "Rename failed",
            };
            text(c.font, message, c.box.x + prompt_inset, c.box.y + 205, Size.body, warn);
        }
        c.drawAnswers("Rename and save", rename.changed(c.e) and rename.failure != @as(?anyerror, error.MapNameInUse));
    }
};

const floor_settings = blk: {
    var out: [std.enums.values(Dimension).len]Setting = undefined;
    for (std.enums.values(Dimension), &out) |d, *s| s.* = .{ .floor = d };
    break :blk out;
};

const NewChoice = enum { create, cancel };

fn newButton(box: rl.Rectangle, choice: NewChoice) rl.Rectangle {
    return promptButton(box, @intFromEnum(choice), std.enums.values(NewChoice).len);
}

fn promptAnswer(in: editor_input.Input, mouse: rl.Vector2, box: rl.Rectangle) ?NewChoice {
    if (in.enter) return .create;
    if (in.pressed) for (std.enums.values(NewChoice)) |choice| {
        if (rl.checkCollisionPointRec(mouse, newButton(box, choice))) return choice;
    };
    return null;
}

pub const Destination = enum {
    leave,
    quit,
    new,
    open,

    pub fn includesLooks(destination: Destination) bool {
        return destination == .leave or destination == .quit;
    }
};
pub const Save = struct {
    then: ?Destination = null,
    copy: ?Copy = null,

    pub const Copy = struct { name: world.Name, w: f32, d: f32 };
};
pub const MapRename = struct { before: world.Name, after: world.Name };
pub const Request = union(enum) { none, opened, renamed: MapRename, save: Save, save_as, leave, transition: Destination, discard: Destination, playtest, play_here: rl.Vector3, fight: foes.Kind, isolate, script };

fn objectOpponent(e: *const editor.Editor) ?foes.Kind {
    if (e.selection.items.len > 1) return null;
    if (e.lead() != null) return (e.leadKind() orelse return null).spawnKind();
    return if (e.armed == .kind) e.armed.kind.spawnKind() else null;
}

pub const Panel = struct {
    paint_cover: Cover = .dirt,
    tab: Tab = .object,
    favorites: bool = false,
    favorites_focus: ListFocus = .{},
    palette_focus: ListFocus = .{},
    palette_group: ?Group = null,
    gauge: ?struct { gauge: Gauge, press_x: f32, started: bool } = null,
    prompt: ?Prompt = null,

    pub fn deinit(p: *Panel) void {
        p.closePrompt();
    }

    pub fn openPrompt(p: *Panel, prompt: Prompt) void {
        p.closePrompt();
        p.prompt = prompt;
    }

    pub fn dropGauge(p: *Panel) void {
        p.gauge = null;
    }

    pub fn adjustingWater(p: *const Panel) bool {
        return if (p.gauge) |g| g.gauge.water() else false;
    }

    pub fn askingToQuit(p: *const Panel) bool {
        const prompt = if (p.prompt) |*pr| pr else return false;
        return switch (prompt.*) {
            .unsaved => |destination| destination == .quit,
            .new => |*n| if (n.save_as) |save| save.then == .quit else false,
            else => false,
        };
    }

    fn closePrompt(p: *Panel) void {
        if (p.prompt) |*pr| switch (pr.*) {
            .open => |o| map_files.freeNames(gpa, o.names),
            .link => |*d| d.dropPicker(),
            .unsaved, .leave, .new, .title, .area, .rename_file, .item, .menu, .favorite_name, .favorite_menu, .remove_favorite => {},
        };
        p.prompt = null;
    }

    pub fn overUi(p: *const Panel, view: hud.View, mouse: rl.Vector2) bool {
        return p.prompt != null or p.gauge != null or p.palette_focus.drag.grab != null or p.favorites_focus.drag.grab != null or !ui.inViewport(view, view.toView(mouse));
    }

    pub fn chooseMap(p: *Panel, e: *editor.Editor, destination: Destination) void {
        switch (destination) {
            .new => p.openPrompt(.{ .new = .{} }),
            .open => p.openMapPicker(e, false),
            .leave, .quit => unreachable,
        }
    }

    fn openMapPicker(p: *Panel, e: *editor.Editor, tests: bool) void {
        const names = e.store.listFolder(gpa, tests) catch |err| return e.say("Could not list maps: {s}", .{@errorName(err)});
        p.openPrompt(.{ .open = .{ .names = names, .tests = tests, .focus = .{ .index = @intFromBool(names.len != 0) } } });
    }

    fn openLink(p: *Panel, e: *const editor.Editor, id: u32, mode: LinkFields.Mode) void {
        const at = e.map.at(id) orelse return;
        const boss = if (mode == .set_boss) e.map.bossPlacement(at.boss) else null;
        p.openPrompt(.{ .link = .{ .id = id, .mode = mode, .boss_id = if (boss) |b| b.id else null, .values = switch (mode) {
            .name_crystal => .{ at.crystal_name, .{} },
            .name_door => .{ at.door_name, .{} },
            .link_door => .{ at.destination, at.target_door },
            .name_location, .drop_on_location => .{ at.location_name, .{} },
            .set_boss => .{ if (boss) |b| LinkFields.bossLabel(b, e.map.indexOf(b.id).?) else .{}, .{} },
        } } });
    }

    pub fn update(p: *Panel, e: *editor.Editor, look: *editor_look.Look, draft: *wardrobe.Looks, frame: controls.Frame, size: rl.Vector2, dt: f32, area: *arena.Arena) !Request {
        const view = ui.view(size);
        const mouse = view.toView(frame.pointer);
        const menu = frame.menu;
        const click = menu.mouse_pressed;
        if (click) try look.settle(e);
        if (p.prompt != null) {
            var in = editor_input.Input.sample(e.orbit.camera(), .{}, frame, size, true, dt);
            in.menu = in.menu.editorList();
            return p.updatePrompt(e, view, in, area);
        }
        if (p.gauge) |*g| {
            if (menu.mouse_down or menu.mouse_released) {
                const gauges = gaugesFor(e);
                const i = g.gauge.index(gauges.constSlice()) orelse {
                    try g.gauge.endGesture(e);
                    p.dropGauge();
                    return .none;
                };
                const track = gaugeTrack(view, i);
                if (!g.started and controls.dragged(mouse.x - g.press_x, 0)) g.started = true;
                if (g.started) setGauge(e, draft, g.gauge, ui.valueAt(g.gauge.range(e.leadKind()), track, mouse.x));
            }
            if (!menu.mouse_down) {
                try g.gauge.endGesture(e);
                p.dropGauge();
            }
            return .none;
        }
        if (click and e.gesture == null and groupTransforming(e, look)) {
            for (group_edits, 0..) |action, i| if (ui.stepAt(mouse, groupRow(view, i), groupStep)) |plus| {
                try e.transformGroup(action, plus);
                return .none;
            };
        }
        var layout = p.railLayout(e, look, view);
        if (p.palette_group != layout.group) {
            p.palette_group = layout.group;
            p.palette_focus = .{};
        }
        if (layout.scroll(if (p.favorites) &p.favorites_focus else &p.palette_focus, mouse, frame)) return .none;
        if (p.favorites and p.updateFavorites(e, look, view, frame, rl.isMouseButtonPressed(.right))) return .none;
        if (p.tab == .look and (!click or look.dragging())) return updateLook(e, look, draft, menu, mouse, view, dt);
        if (!click) return .none;
        if (rl.checkCollisionPointRec(mouse, game_view_button)) {
            look.setIsolated(false);
            e.resetGameView(size.x / size.y);
            return .none;
        }
        if (rl.checkCollisionPointRec(mouse, map_title_button)) {
            p.openPrompt(.{ .title = .{ .text = e.map.name, .can_rename = e.canRenameFile() } });
            return .none;
        }
        for (std.enums.values(Group)) |g| if (rl.checkCollisionPointRec(mouse, groupTab(g))) {
            if (g == activeGroup(e, look) and !p.favorites) return .none;
            p.favorites = false;
            look.selectModel(firstOf(g).model);
            if (g == .ground) {
                p.selectPaint(e, look);
                return .none;
            }
            e.arm(.none);
            return .none;
        };
        if (rl.checkCollisionPointRec(mouse, railTab(favorites_tab))) {
            if (!p.favorites) e.arm(.none);
            p.favorites = true;
            return .none;
        }
        if (!p.favorites) for (palette, 0..) |entry, i| {
            if (!rl.checkCollisionPointRec(mouse, layout.row(i) orelse continue)) continue;
            if (entry.armed == .cover) {
                p.selectPaint(e, look);
                return .none;
            }
            if (entry.armed.drivesPanel()) {
                look.setIsolated(false);
                p.tab = .object;
            }
            e.arm(entry.armed);
            look.selectModel(entry.model);
            if (entry.preview()) {
                p.tab = .look;
                return .isolate;
            }
            return .none;
        };
        for (std.enums.values(FileAction)) |action| if (rl.checkCollisionPointRec(mouse, fileButton(view, action))) switch (action) {
            .new => return .{ .transition = .new },
            .open => return .{ .transition = .open },
            .save => return .{ .save = .{} },
            .save_as => return .save_as,
        };
        if (rl.checkCollisionPointRec(mouse, backButton(view))) return .{ .transition = .leave };
        if (rl.checkCollisionPointRec(mouse, playButton(view))) return .playtest;
        for (std.enums.values(Tab)) |t| if (rl.checkCollisionPointRec(mouse, tabButton(view, t))) {
            if (t == .script) return .script;
            if (t == .object) look.setIsolated(false);
            p.tab = t;
            return .none;
        };
        if (p.tab == .look) return updateLook(e, look, draft, menu, mouse, view, dt);
        if (objectOpponent(e)) |kind| {
            if (rl.checkCollisionPointRec(mouse, editor_look.fightButton(view, true))) return .{ .fight = kind };
        }
        const gauges = gaugesFor(e);
        const fields = gauges.constSlice();
        if (!showsRows(e, fields)) return .none;
        if (e.lead() == null and e.armed == .skybox) {
            for (std.enums.values(SkyButton)) |choice| {
                if (!rl.checkCollisionPointRec(mouse, choice.box(view, fields.len))) continue;
                var sky = e.map.skybox;
                if (choice.mode()) |mode| sky.mode = mode else sky = .{};
                try e.beginGesture();
                e.setSkybox(sky);
                try e.endGesture();
                return .none;
            }
            if (!e.map.skybox.covered(e.map.climate == .cave)) {
                if (pickDayNight(skyPreviewRow(view, fields.len), mouse, &e.sky_preview_night)) return .none;
            }
        }
        if (e.lead() == null and e.armed.brushes()) {
            for (std.enums.values(editor.Brush.Shape)) |shape| if (rl.checkCollisionPointRec(mouse, shapeButton(view, shape, fields.len))) {
                e.brush.shape = shape;
                return .none;
            };
            if (e.armed == .cover) for (std.enums.values(Cover)) |cover| {
                if (rl.checkCollisionPointRec(mouse, coverButton(view, cover))) {
                    p.paint_cover = cover;
                    p.selectPaint(e, look);
                    return .none;
                }
            };
            if (e.armed == .cover and rl.checkCollisionPointRec(mouse, previewTileButton(view))) {
                look.selectModel(.floor);
                look.selectSlot(wardrobe.Part.ofCover(e.armed.cover));
                return .isolate;
            }
            if (e.armed == .cover) for (borders, 0..) |border, i| {
                if (rl.checkCollisionPointRec(mouse, borderButton(view, i))) {
                    e.brush.border = border;
                    return .none;
                }
            };
        }
        for (fields, 0..) |gauge, i| {
            if (ui.stepAt(mouse, GaugeAt{ .view = view, .i = i }, GaugeAt.step)) |plus| {
                try gauge.beginGesture(e);
                const r = gauge.range(e.leadKind());
                setGauge(e, draft, gauge, gaugeValue(e, &draft.water, gauge) + (if (plus) r.step else -r.step));
                try gauge.endGesture(e);
                return .none;
            }
            if (rl.checkCollisionPointRec(mouse, gaugeRow(view, i))) {
                try gauge.beginGesture(e);
                const track = gaugeTrack(view, i);
                const direct = switch (gauge) {
                    .setting => |s| s == .brush or s == .sky or gauge.water(),
                    .field => |f| f.direct(),
                };
                const jump = direct and rl.checkCollisionPointRec(mouse, track);
                if (jump) setGauge(e, draft, gauge, ui.valueAt(gauge.range(e.leadKind()), track, mouse.x));
                p.gauge = .{ .gauge = gauge, .press_x = mouse.x, .started = jump };
                return .none;
            }
        }
        const extras = extrasFor(e);
        for (extras, 0..) |extra, i| if (rl.checkCollisionPointRec(mouse, extraButton(view, i, fields.len))) {
            try e.perform(extra, null);
            return .none;
        };
        const kind = e.leadKind() orelse return .none;
        if (kind == .location) {
            if (pickDayNight(lightPreviewRow(view, fields.len), mouse, &e.preview_night)) return .none;
        }
        const first = detailRow(view, 0, fields.len, extras.len);
        switch (DetailRows.of(kind)) {
            .none => {},
            .item => |action| if (rl.checkCollisionPointRec(mouse, first)) {
                const at = e.firstPlacement().?;
                p.openPrompt(.{ .item = .{ .id = null, .action = action, .loot = at.loot } });
            },
            .crystal_name => if (rl.checkCollisionPointRec(mouse, first)) p.openLink(e, e.lead().?, .name_crystal),
            .destination => {
                if (rl.checkCollisionPointRec(mouse, first)) p.openLink(e, e.lead().?, .name_door);
                const link = detailRow(view, 1, fields.len, extras.len);
                if (rl.checkCollisionPointRec(mouse, link)) p.openLink(e, e.lead().?, .link_door);
            },
            .generator => |model| for (0..gen.Style.rows(model).len) |i| {
                const box = generatorChoice(view, first, gen.Style.rows(model).len, i);
                if (!rl.checkCollisionPointRec(mouse, box)) continue;
                try e.stepStyle(i, ui.choiceForward(box, mouse));
                break;
            },
        }
        return .none;
    }

    fn railLayout(p: *const Panel, e: *const editor.Editor, look: *const editor_look.Look, view: hud.View) PaletteLayout {
        var layout = PaletteLayout.init(view, activeGroup(e, look), groupTransforming(e, look));
        if (p.favorites) {
            layout.count = e.favorites.items().len;
            layout.first = p.favorites_focus.firstShown(layout.count, layout.rows);
        } else if (p.palette_group == layout.group) layout.first = p.palette_focus.firstShown(layout.count, layout.rows);
        return layout;
    }

    fn updateFavorites(p: *Panel, e: *editor.Editor, look: *editor_look.Look, view: hud.View, frame: controls.Frame, right_pressed: bool) bool {
        if (!frame.menu.mouse_pressed and !right_pressed) return false;
        const layout = p.railLayout(e, look, view);
        const mouse = view.toView(frame.pointer);
        for (layout.first..@min(layout.count, layout.first + layout.rows), 0..) |index, i| {
            if (!rl.checkCollisionPointRec(mouse, railItem(i))) continue;
            if (right_pressed) {
                p.openPrompt(.{ .favorite_menu = .{ .screen = frame.pointer, .index = index } });
            } else {
                look.setIsolated(false);
                e.arm(.{ .favorite = index });
                look.selectModel(Model.of(e.favorites.items()[index].placement.kind));
            }
            return true;
        }
        return false;
    }

    fn drawFavorites(e: *const editor.Editor, font: rl.Font, layout: PaletteLayout, hover: *Hover) void {
        const all = e.favorites.items();
        if (all.len == 0) {
            const hint: [2][:0]const u8 = if (e.favorites.home == .unreadable)
                .{ "The favorites file", "could not be read." }
            else
                .{ "No favorites yet.", "Use Add to Favorites." };
            return ui.lines(font, hint, rail_x, palette_top + 6, Size.small, pen);
        }
        for (all[layout.first..@min(layout.count, layout.first + layout.rows)], layout.first.., 0..) |*favorite, index, i| {
            const box = railItem(i);
            var buf: [prompt_text]u8 = undefined;
            const name = fitName(font, &buf, favorite.name.constSlice(), box.width - 20, Size.small);
            if (hover.over(box)) {
                var info: [world.name_capacity + 96]u8 = undefined;
                hover.offer(box, std.fmt.bufPrint(&info, "{s} ({s}). Each copy keeps the saved settings.", .{ favorite.name.constSlice(), editor.kindLabel(favorite.placement.kind) }) catch favorite.name.constSlice());
            }
            ui.labeledTile(font, box, name, 10, ui.railColors(std.meta.eql(e.armed, editor.Armed{ .favorite = index })), Size.small);
        }
    }

    fn updateLook(e: *editor.Editor, look: *editor_look.Look, draft: *wardrobe.Looks, menu: controls.MenuInput, mouse: rl.Vector2, view: hud.View, dt: f32) !Request {
        if (!look.dragging()) if (look.opponent()) |kind| {
            if ((look.isolated and menu.confirm) or (menu.mouse_pressed and rl.checkCollisionPointRec(mouse, editor_look.fightButton(view, false)))) return .{ .fight = kind };
        };
        if (menu.mouse_pressed and !look.dragging() and rl.checkCollisionPointRec(mouse, look.footerButton(view))) {
            if (!look.isolated) return if (look.model.parts().len > 0) .isolate else .none;
            look.setIsolated(false);
            return .none;
        }
        if (look.isolated) look.update(draft, menu, mouse, view, dt) else try look.updateObject(e, draft.*, menu, mouse, view, dt);
        return .none;
    }

    fn updatePrompt(p: *Panel, e: *editor.Editor, view: hud.View, in: editor_input.Input, area: *arena.Arena) !Request {
        const browsing = p.prompt.? == .open or (p.prompt.? == .link and p.prompt.?.link.picker != null);
        if (in.escape or (browsing and in.menu.backRequested() and !in.backspace) or (p.prompt.?.dismissible() and in.look_pressed)) {
            if (p.prompt.? == .open and p.prompt.?.open.tests) {
                p.openMapPicker(e, false);
                return .none;
            }
            if (p.prompt.? == .rename_file) {
                p.openPrompt(.{ .title = p.prompt.?.rename_file.title_draft });
                return .none;
            }
            if (p.prompt.? == .link and p.prompt.?.link.picker != null) {
                p.prompt.?.link.dropPicker();
                return .none;
            }
            p.closePrompt();
            return .none;
        }
        const box = promptBox(view);
        const mouse = view.toView(in.mouse);
        const c = PromptInput{ .in = in, .view = view, .box = box, .mouse = mouse, .answer = promptAnswer(in, mouse, box), .area = area };
        return switch (p.prompt.?) {
            .unsaved => |destination| UnsavedPrompt.update(destination, p, &c),
            .leave => LeavePrompt.update(p, &c),
            .menu => |*menu| p.chooseMenuAction(e, menu, &c),
            .favorite_menu => |*menu| p.chooseFavoriteAction(e, menu, &c),
            inline else => |*prompt| prompt.update(p, e, &c),
        };
    }

    fn chooseMenuAction(p: *Panel, e: *editor.Editor, menu: *const editor.Menu, c: *const PromptInput) !Request {
        if (!c.in.pressed) return .none;
        const m = menu.*;
        p.closePrompt();
        for (m.actions.constSlice(), 0..) |action, i| if (rl.checkCollisionPointRec(c.mouse, menuRow(c.view, m, i))) {
            switch (action.route()) {
                .panel => switch (action) {
                    .play_here => return .{ .play_here = m.at.? },
                    inline .name_crystal, .name_door, .link_door, .name_location, .drop_on_location, .set_boss => |link| p.openLink(e, m.placement_id.?, @field(LinkFields.Mode, @tagName(link))),
                    .set_item, .set_contents => {
                        const id = m.placement_id.?;
                        const at = e.map.at(id) orelse return .none;
                        p.openPrompt(.{ .item = .{ .id = id, .action = action, .loot = at.loot } });
                    },
                    .add_favorite => p.openPrompt(.{ .favorite_name = .{ .target = .{ .add = m.placement_id.? } } }),
                    inline else => |other| editor.Action.routedElsewhere(other, .panel),
                },
                .menu, .editor => try m.choose(e, action),
            }
            return .none;
        };
        return .none;
    }

    fn chooseFavoriteAction(p: *Panel, e: *editor.Editor, menu: *const FavoriteMenu, c: *const PromptInput) Request {
        if (!c.in.pressed) return .none;
        const m = menu.*;
        p.closePrompt();
        for (FavoriteAction.all, 0..) |action, i| if (rl.checkCollisionPointRec(c.mouse, menuCell(c.view, m.screen, FavoriteAction.all.len, i))) switch (action) {
            .rename => p.openPrompt(.{ .favorite_name = .{ .target = .{ .rename = m.index }, .name = e.favorites.items()[m.index].name } }),
            .remove => p.openPrompt(.{ .remove_favorite = .{ .index = m.index } }),
        };
        return .none;
    }

    pub fn drawModal(p: *const Panel, e: *const editor.Editor, font: rl.Font) void {
        const prompt = p.prompt orelse return;
        const view = ui.begin();
        defer rl.endMode2D();
        drawPrompt(prompt, e, font, view, false);
        drawMessage(e, font, view);
    }

    pub fn menuTip(p: *const Panel, view: hud.View, hover: *Hover) void {
        switch (p.prompt.?) {
            .menu => |m| for (m.actions.constSlice(), 0..) |action, i| {
                hover.offer(menuRow(view, m, i), actionTip(action));
            },
            .favorite_menu => |m| for (FavoriteAction.all, 0..) |action, i| {
                if (action == .remove) hover.offer(menuCell(view, m.screen, FavoriteAction.all.len, i), "Remove this favorite permanently. Placed copies stay on the map.");
            },
            else => {},
        }
    }

    fn placementTip(view: hud.View, map: *const world.World, id: ?u32, hover: *Hover) void {
        if (!ui.inViewport(view, hover.pointer orelse return)) return;
        const p = map.at(id orelse return) orelse return;
        var buf: [256]u8 = undefined;
        if (p.kind == .chest or p.kind == .cracked_fragment) {
            var text_stream = std.io.fixedBufferStream(&buf);
            const out = text_stream.writer();
            out.writeAll(if (p.kind == .chest) "Chest" else "Pickup") catch unreachable;
            for (world.Loot.items) |item| {
                const count = p.loot.count(item);
                if (count > 0) out.print("\n{s}   {d}", .{ item.name(), count }) catch unreachable;
            }
            return hover.atPointer(p.id, text_stream.getWritten());
        }
        const kind = p.kind.spawnKind() orelse return;
        const info = std.fmt.bufPrint(&buf, "{s}   {d} HP\nAI   {s}\nSpawn time   {s}", .{
            Model.of(p.kind).fullName(), @import("foe.zig").tuning(kind).hp, if (kind == .mimic) "Waits for opening" else p.foeAI().label(), p.spawnTime().label(),
        }) catch unreachable;
        hover.atPointer(p.id, info);
    }

    pub fn draw(p: *const Panel, e: *const editor.Editor, tool: *const editor_tool.Tool, look: *const editor_look.Look, draft: wardrobe.Looks, font: rl.Font, pad: bool, script_open: bool, hover: *Hover, sky_preview: ?rl.Texture2D) void {
        const view = ui.begin();
        defer rl.endMode2D();
        if (!look.isolated) placementTip(view, &e.map, tool.hover, hover);
        hud.borderedPanel(rl.Rectangle.init(0, 0, rail, view.h), forest);
        text(font, "Map Editor", rail_x, 14, Size.title, pen);
        var buf: MapTitleText = undefined;
        const name = if (e.map.name.len > 0) e.map.name.constSlice() else if (e.name.len > 0) e.name.constSlice() else "Name map";
        const title = shownMapTitle(font, &buf, name, e.dirty);
        ui.fieldTile(font, map_title_button, title, .edit, Size.body);
        hover.offer(map_title_button, "Edit the display title. For a map saved on disk, you can also rename the file and update incoming links.");
        button(font, game_view_button, "Reset to Game View", ui.accent, Size.button);
        hover.offer(game_view_button, "Restore the play camera angle and zoom at the current spot.");
        for (std.enums.values(Group)) |g| {
            const on = g == activeGroup(e, look) and !p.favorites;
            button(font, groupTab(g), ui.tagTitle(g), ui.railColors(on), Size.small);
            hover.offer(groupTab(g), switch (g) {
                .units => "Place the hero start, enemies, wildlife and fireflies.",
                .props => "Place solid scenery, bridges, ruins and lights.",
                .decor => "Add ground cover and small details the hero can walk through.",
                .ground => "Paint terrain, shape ponds and cliffs, or mark locations and areas.",
                .interactables => "Place loot, gates, fog doors and crystals.",
            });
        }
        button(font, railTab(favorites_tab), "Favorites", ui.railColors(p.favorites), Size.small);
        hover.offer(railTab(favorites_tab), "Reuse objects across maps. Each copy keeps the saved seed and appearance.");
        const layout = p.railLayout(e, look, view);
        layout.drawBar();
        if (p.favorites) drawFavorites(e, font, layout, hover) else for (palette, 0..) |entry, i| {
            const box = layout.row(i) orelse continue;
            const armed = if (entry.preview()) look.model == entry.model else entry.lit(e.armed);
            const category = entry.armed == .none and !entry.preview();
            const colors = if (category) ui.category_row else ui.railColors(armed);
            ui.labeledTile(font, box, entry.text(), if (category) 4 else 10, colors, Size.small);
            if (hover.over(box)) hover.offer(box, entry.tip());
        }
        if (groupTransforming(e, look)) {
            text(font, "Group transform", rail_x, groupHeadingY(view), Size.section, pen);
            for (group_edits, 0..) |action, i| {
                const row = groupRow(view, i);
                hover.offer(row, switch (action) {
                    .rotate => "Turn the selection around its center.",
                    .scale => "Resize objects and change their spacing around the group center.",
                    .move_x, .move_z => null,
                });
                text(font, group_labels.get(action), row.x, ui.middleY(row, Size.body), Size.body, pen);
                ui.stepButtons(font, row, groupStep, ui.railColors(false));
            }
        }
        for (std.enums.values(FileAction)) |action| button(font, fileButton(view, action), if (action == .save_as) "Save As" else ui.tagTitle(action), if (action == .save) ui.approve else ui.railColors(false), Size.tab);
        button(font, backButton(view), "Back", ui.railColors(false), Size.body);
        button(font, playButton(view), editor.Action.play_here.label(), ui.accent, Size.body);
        hover.offer(playButton(view), "Test the draft at the camera target with a separate character. The hero start stays put.");
        hover.offer(fileButton(view, .save), "Save changes to this map and shared Looks. Shared changes affect every map.");
        hover.offer(fileButton(view, .save_as), "Save a separate map and keep editing the copy. Local doors link within the copy.");
        hover.offer(tabButton(view, .look), if (look.isolated) "Changes here affect every map that uses these defaults." else "Edit selected objects of the same type or open the shared defaults.");
        hover.offer(tabButton(view, .script), "Write dialogue, set flags and choose what happens when a trigger fires.");
        drawStatus(e, tool, look.isolated, font, view);
        if (!script_open or p.prompt != null) drawMessage(e, font, view);
        if (p.prompt == null and !script_open) drawHints(e, tool, look, view, pad, p.tab == .look, layout);
        if (tool.box) |b| {
            const r = editor_tool.BoxSelect.span(view.toView(b.from), view.toView(b.to));
            rl.drawRectangleRec(r, hud.withAlpha(ui.chosen, 40));
            rl.drawRectangleLinesEx(r, 1, hud.withAlpha(ui.chosen, 200));
        }

        drawInspector(font, view, p.tab);
        if (p.tab == .object) drawObject(e, draft, font, view, hover, sky_preview) else if (look.isolated) look.draw(draft, font, view, hover) else look.drawObject(e, draft, font, view, hover);
        if (p.prompt) |pr| drawPrompt(pr, e, font, view, pad);
    }

    fn selectPaint(p: *Panel, e: *editor.Editor, look: *editor_look.Look) void {
        e.arm(.{ .cover = p.paint_cover });
        look.setIsolated(false);
        look.selectModel(.floor);
        look.selectSlot(wardrobe.Part.ofCover(p.paint_cover));
        p.tab = .object;
    }

    fn drawObject(e: *const editor.Editor, draft: wardrobe.Looks, font: rl.Font, view: hud.View, hover: *Hover, sky_preview: ?rl.Texture2D) void {
        const x = inspectorX(view);
        var buf: [world.name_capacity + 1]u8 = undefined;
        const empty = unselected(e.armed);
        const heading: [:0]const u8 = if (e.lead() == null)
            empty.heading
        else if (e.selection.items.len > 1)
            std.fmt.bufPrintZ(&buf, "{d} selected", .{e.selection.items.len}) catch unreachable
        else if (e.lead() == editor.start_id)
            armedLabel(.start).?
        else if (e.firstPlacement()) |first|
            editor.kindLabel(first.kind)
        else
            "";
        const can_fight = objectOpponent(e) != null;
        if (can_fight) editor_look.drawFight(font, view, true, hover);
        const heading_width = if (can_fight) editor_look.widthBeforeFight(view, true, x) else ui.inspector_w;
        const heading_size = @import("dialog_view.zig").fit(font, heading, Size.heading, heading_width);
        text(font, heading, x, editor_look.object_heading_top + 2, heading_size, pen);
        const gauges = gaugesFor(e);
        const fields = gauges.constSlice();
        if (!showsRows(e, fields)) {
            const hint = if (e.lead() == null) empty.hint else (Unselected{}).hint;
            ui.lines(font, hint, x, inspector_body_y, Size.small, moss_ink);
            return;
        }
        for (fields, 0..) |gauge, i| {
            const row = gaugeRow(view, i);
            if (hover.over(row)) hover.offer(row, gauge.tip(e.leadKind()));
            const value = gaugeValue(e, &draft.water, gauge);
            const r = gauge.range(e.leadKind());
            const shown = if (gauge == .field)
                gauge.field.valueText(&buf, r.step, value)
            else if (gauge.setting == .sky and gauge.setting.sky != .height)
                std.fmt.bufPrintZ(&buf, "{d:.0}%", .{value}) catch unreachable
            else if (gauge.water())
                switch (gauge.setting.water) {
                    inline else => |control| std.fmt.bufPrintZ(&buf, comptime control.valueFormat(), .{value}) catch unreachable,
                }
            else
                ui.valueText(&buf, r.step, value);
            ui.rowText(font, row, gauge.label(e.leadKind()), shown, gauge_text);
            ui.stepButtons(font, GaugeAt{ .view = view, .i = i }, GaugeAt.step, ui.rowColors(false));
            if (gauge == .field and gauge.field == .light_tint)
                lightTintTrack(gaugeTrack(view, i), r.fraction(value))
            else
                ui.gauge(gaugeTrack(view, i), r.fraction(value), moss_ink);
        }
        if (e.lead() == null and tunesWater(e.armed)) ui.lines(font, empty.hint, x, gaugeRow(view, fields.len).y + 6, Size.small, moss_ink);
        if (e.lead() == null and e.armed == .skybox) {
            const sky = e.map.skybox;
            for (std.enums.values(SkyButton)) |choice| {
                const label: [:0]const u8 = switch (choice) {
                    .auto => if (e.map.climate == .cave) "Auto (cavern)" else "Auto (open sky)",
                    .open_sky => "Open sky",
                    .cavern => "Cavern",
                    .reset => "Reset skybox",
                };
                const box = choice.box(view, fields.len);
                ui.toggleButton(font, box, label, choice.mode() == sky.mode, Size.body);
                if (choice == .auto) hover.offer(box, "Follow the map climate. Caves have a stone ceiling.");
                if (choice == .reset) hover.offer(box, "Restore Auto and all default colors and settings for this skybox.");
            }
            if (!sky.covered(e.map.climate == .cave)) {
                drawDayNight(font, skyPreviewRow(view, fields.len), e.sky_preview_night);
            }
            if (sky_preview) |tex| {
                const toggle = skyPreviewRow(view, fields.len);
                const src = render_target.flippedSource(tex);
                const dest = ui.inspectorRow(view, toggle.y + toggle.height + 14, ui.inspector_w * -src.height / src.width);
                rl.drawTexturePro(tex, src, dest, .zero(), 0, .white);
                rl.drawRectangleLinesEx(dest, 1, moss_ink);
            }
            return;
        }
        const extras = extrasFor(e);
        if (e.lead() == null and e.armed.brushes()) {
            for (std.enums.values(editor.Brush.Shape)) |shape| {
                ui.toggleButton(font, shapeButton(view, shape, fields.len), ui.tagTitle(shape), e.brush.shape == shape, Size.small);
            }
            if (e.armed == .shallows or e.armed == .eraser) ui.lines(font, empty.hint, x, shapeButton(view, .round, fields.len).y + 39, Size.small, moss_ink);
            if (e.armed == .cover) {
                text(font, "Terrain material", x, cover_grid_y - section_gap, Size.section, pen);
                for (std.enums.values(Cover)) |cover| {
                    const box = coverButton(view, cover);
                    const part = wardrobe.Part.ofCover(cover);
                    ui.labeledTile(font, box, part.name(), 25, ui.tileColors(cover == e.armed.cover), Size.tab);
                    hud.rect(box.x + 5, box.y + 7, 16, 20, wardrobe.materialOf(draft, part).colorChip());
                }
                button(font, previewTileButton(view), "Preview & edit tile", ui.accent, Size.button);
                hover.offer(previewTileButton(view), "Edit this material everywhere it appears, including on other maps.");
                text(font, "Stroke border", x, border_grid_y - section_gap, Size.section, pen);
                for (borders, 0..) |border, i| {
                    const box = borderButton(view, i);
                    ui.labeledTile(font, box, ui.tagTitle(border), 36, ui.tileColors(border == e.brush.border), Size.small);
                    borderSample(box.x + 6, box.y + 8, border);
                }
            }
            return;
        }
        for (extras, 0..) |extra, i| {
            const box = extraButton(view, i, fields.len);
            button(font, box, extra.label(), ui.rowColors(false), Size.body);
            hover.offer(box, actionTip(extra));
        }
        const at = e.firstPlacement() orelse return;
        if (at.kind == .location) {
            const preview_row = lightPreviewRow(view, fields.len);
            for ([_]bool{ false, true }) |night| hover.offer(dayNightButton(preview_row, night), "Preview lighting only. Weather and the playtest clock stay unchanged.");
            drawDayNight(font, preview_row, e.preview_night);
        }
        const first = detailRow(view, 0, fields.len, extras.len);
        const heading_y = first.y - ui.label_rise;
        switch (DetailRows.of(at.kind)) {
            .none => {},
            .item => |action| {
                const title = if (at.loot.total() == 1) at.loot.first().?.name() else std.fmt.bufPrintZ(&buf, "{d} items", .{at.loot.total()}) catch unreachable;
                text(font, title, x, heading_y, Size.body, pen);
                button(font, first, action.label(), ui.rowColors(false), Size.body);
                hover.offer(first, actionTip(action));
                if (at.kind == .cracked_fragment and at.loot.eql(.default)) {
                    const reward = std.fmt.comptimePrint("Grants {d} Fragments", .{loot_model.cracked_fragment_value});
                    text(font, reward, x, first.y + first.height + 8, Size.body, pen);
                }
            },
            .crystal_name, .destination => {
                text(font, editor.kindLabel(at.kind), x, heading_y, Size.body, pen);
                const width = first.width - ui.field_reserve;
                const title = if (at.kind == .crystal) &at.crystal_name else &at.door_name;
                const action: editor.Action = if (at.kind == .crystal) .name_crystal else .name_door;
                const name = if (title.len == 0) action.label() else fitName(font, &buf, title.constSlice(), width, Size.body);
                ui.fieldTile(font, first, name, .edit, Size.body);
                hover.offer(first, actionTip(action));
                if (at.kind == .crystal) return;
                hover.offer(detailRow(view, 1, fields.len, extras.len), actionTip(.link_door));
                const destination = if (at.target_door.len != 0) at.target_door.constSlice() else at.destination.constSlice();
                const target = if (destination.len == 0) editor.Action.link_door.label() else fitName(font, &buf, destination, width, Size.body);
                ui.fieldTile(font, detailRow(view, 1, fields.len, extras.len), target, .pick, Size.body);
            },
            .generator => |model| {
                const rows = gen.Style.rows(model);
                text(font, "Generator", x, heading_y, Size.body, pen);
                for (rows, 0..) |row, i| {
                    var label: gen.Label = undefined;
                    var option: gen.Label = undefined;
                    const shown = gen.Style.shown(at.style, draft.generators, model, i, &option);
                    const box = generatorChoice(view, first, rows.len, i);
                    if (hover.over(box)) {
                        const description = gen.Style.description(at.style, draft.generators, model, i);
                        var help: [192]u8 = undefined;
                        hover.offer(box, if (shown.set) std.fmt.bufPrint(&help, "{s} Step past the last option to restore the default.", .{description}) catch description else description);
                    }
                    ui.choiceRow(font, box, gen.display(row, &label), shown.label, ui.rowColors(shown.set), .compact);
                }
                const below = generatorChoice(view, first, rows.len, rows.len).y;
                ui.lines(font, .{ "Highlighted rows override", "the shared defaults." }, x, below, Size.small, moss_ink);
            },
        }
    }
};

fn drawMessage(e: *const editor.Editor, font: rl.Font, view: hud.View) void {
    const opacity = e.messageOpacity();
    if (opacity <= 0) return;
    var buf: [editor.message_capacity + 1]u8 = undefined;
    const width = ui.viewport(view, 1).width - 44;
    const message = hud.fitText(font, hud.copyText(&buf, e.message.constSlice()), width, Size.body);
    const top = ui.commandBar(view).y - 40;
    hud.rect(viewport_text_x - 7, top, hud.width(font, message, Size.body, 0) + 16, 34, forest.fade(opacity));
    text(font, message, viewport_text_x + 1, top + 7, Size.body, pen.fade(opacity));
}

const Status = struct {
    font: rl.Font,
    x: f32,
    y: f32,
    right: f32,
    buf: [96]u8 = undefined,

    const gap = 22;

    fn add(s: *Status, comptime format: []const u8, args: anytype) void {
        const label = std.fmt.bufPrintZ(&s.buf, format, args) catch return;
        const w = hud.width(s.font, label, Size.caption, 0);
        if (s.x + w > s.right) {
            s.right = s.x;
            return;
        }
        text(s.font, label, s.x, s.y, Size.caption, ui.muted);
        s.x += w + gap;
    }
};

fn drawStatus(e: *const editor.Editor, tool: *const editor_tool.Tool, isolated: bool, font: rl.Font, view: hud.View) void {
    const bar = ui.statusBar(view);
    rl.drawRectangleRec(bar, forest);
    rl.drawRectangleRec(rl.Rectangle.init(bar.x, bar.y, bar.width, 1), ui.rule);
    var fps_buf: [24]u8 = undefined;
    const fps = std.fmt.bufPrintZ(&fps_buf, "{d} FPS", .{rl.getFPS()}) catch unreachable;
    const fps_x = bar.x + bar.width - hud.width(font, fps, Size.caption, 0) - 12;
    const y = ui.middleY(bar, Size.caption);
    text(font, fps, fps_x, y, Size.caption, ui.muted);
    var s = Status{ .font = font, .x = bar.x + 12, .y = y, .right = fps_x - Status.gap };
    const mouse = rl.getMousePosition();
    s.add("Pointer {d:.0}, {d:.0}", .{ mouse.x, mouse.y });
    if (isolated) return;
    if (tool.cursor) |c| {
        if (e.armed == .area_border) if (e.map.areas.titleAt(.{ c.x, c.z })) |title| s.add("{s}", .{title.constSlice()});
        s.add("Ground {d:.2}, {d:.2}, {d:.2}", .{ c.x, c.y, c.z });
        if (terrain.lattice.coord(c.x)) |i| if (terrain.lattice.coord(c.z)) |j| s.add("Cell {d}, {d}", .{ i, j });
    }
    if (tool.hover) |id| if (e.map.indexOf(id)) |i| {
        const p = &e.map.placements.items[i];
        const label = placementLabel(p, i);
        s.add("{s}  Seed {d}", .{ label.constSlice(), p.seed });
    };
    if (e.selection.items.len > 0) s.add("{d} selected", .{e.selection.items.len});
    const o = e.orbit;
    s.add("Focus {d:.2}, {d:.2}, {d:.2}", .{ o.target.x, o.target.y, o.target.z });
    s.add("Yaw {d:.0}  Pitch {d:.0}  Distance {d:.1}", .{ @mod(std.math.radiansToDegrees(o.yaw), 360), std.math.radiansToDegrees(o.pitch), o.dist });
}

const FileAction = enum { new, open, save, save_as };

const LeaveChoice = enum { save, discard, cancel };
const leave_choices = std.enums.values(LeaveChoice).len;

const open_rows = rows: {
    const box = rl.Rectangle.init(0, 0, prompt_w, prompt_h);
    var n: usize = 0;
    while (listRow(box, n).y + listRow(box, n).height <= openCancel(box).y) n += 1;
    break :rows n;
};

test "a kind uses the Object tab's detail rows for at most one purpose" {
    for (std.enums.values(world.Kind)) |kind| {
        const count = @as(usize, @intFromBool(kind.holdsItem())) + @intFromBool(kind.styled() != null) + @intFromBool(kind.has(.destination)) + @intFromBool(kind == .crystal);
        try std.testing.expect(count <= 1);
    }
}

test "the open list's rows end above its Cancel button" {
    const view = ui.view(hud.View.reference);
    const box = promptBox(view);
    const last = listRow(box, open_rows - 1);
    try std.testing.expect(last.y + last.height <= openCancel(box).y);
    const next = listRow(box, open_rows);
    try std.testing.expect(next.y + next.height > openCancel(box).y);
    for ([_]usize{ 1, 2, 3 }) |count| {
        const row = promptRow(box, box.y, ui.large_button_height);
        const end = promptButton(box, count - 1, count);
        try std.testing.expectApproxEqAbs(row.x + row.width, end.x + end.width, 0.001);
        try std.testing.expectEqual(row.x, promptButton(box, 0, count).x);
    }
}

fn pixels(view: hud.View, x: f32, y: f32) rl.Vector2 {
    return v2(x * view.scale, y * view.scale);
}

fn inside(view: hud.View, box: rl.Rectangle) rl.Vector2 {
    return pixels(view, box.x + 1, box.y + 1);
}

fn clickAt(view: hud.View, box: rl.Rectangle) editor_input.Input {
    const camera = (editor.Orbit{}).camera();
    return .{ .camera = camera, .ray = .{ .position = camera.position, .direction = .{ .x = 0, .y = -1, .z = 0 } }, .mouse = inside(view, box), .pressed = true };
}

test "right-click loot edits a bundle on either kind and applies it as one undo" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const pickup = try e.place(.{ .kind = .cracked_fragment, .x = -3, .z = 2 });
    const chest = try e.place(.{ .kind = .chest, .x = 3, .z = 2 });
    e.select(pickup, false);
    e.select(chest, true);
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const box = promptBox(view);
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]u32{ pickup, chest }, [_]editor.Action{ .set_item, .set_contents }) |id, action| {
        const m = e.menu(v2(40, 40), id, null).?;
        const row = std.mem.indexOfScalar(editor.Action, m.actions.constSlice(), action).?;
        panel.openPrompt(.{ .menu = m });
        _ = try panel.updatePrompt(&e, view, clickAt(view, menuRow(view, m, row)), area);
        try std.testing.expectEqual(@as(?u32, id), panel.prompt.?.item.id);
        const apply = newButton(box, .create);
        _ = try panel.updatePrompt(&e, view, clickAt(view, lootStep(itemButton(box, @intFromEnum(world.Item.cracked_fragment)), false)), area);
        _ = try panel.updatePrompt(&e, view, clickAt(view, apply), area);
        try std.testing.expect(panel.prompt != null);
        for (std.enums.values(world.Item), 0..) |_, i| {
            const option = itemButton(box, i);
            try std.testing.expect(option.y + option.height <= apply.y);
            _ = try panel.updatePrompt(&e, view, clickAt(view, lootStep(option, true)), area);
        }
        _ = try panel.updatePrompt(&e, view, clickAt(view, lootStep(itemButton(box, @intFromEnum(world.Item.arrows)), true)), area);
        try std.testing.expect(e.map.at(id).?.loot.eql(.default));
        _ = try panel.updatePrompt(&e, view, clickAt(view, apply), area);
        try std.testing.expect(panel.prompt == null);
        const loot = e.map.at(id).?.loot;
        try std.testing.expectEqual(@as(u8, 2), loot.count(.arrows));
        try std.testing.expectEqual(@as(u16, world.Loot.items.len + 1), loot.total());
    }
    _ = try e.undo();
    try std.testing.expectEqual(@as(u8, 2), e.map.at(pickup).?.loot.count(.arrows));
    try std.testing.expect(e.map.at(chest).?.loot.eql(.default));
    const written = try e.map.text();
    defer world.gpa.free(written);
    var loaded = try world.parse(written);
    defer loaded.deinit();
    try std.testing.expect(loaded.placements.items[0].loot.eql(e.map.at(pickup).?.loot));
    try std.testing.expect(loaded.placements.items[1].loot.eql(.default));
}

test "a right-clicked object joins the Favorites tab by name and places identical copies" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var tree = Placement{ .kind = .tree, .x = -6, .z = 2, .yaw = 37, .scale = 1.2, .seed = 71, .style = .{ .tree = .{ .crown = .weeping } } };
    tree.tailoring.at(.leaves).set.insert(.red);
    tree.tailoring.at(.leaves).values.red = 120;
    const id = try e.place(tree);
    var panel = Panel{};
    defer panel.deinit();
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const apply = clickAt(view, newButton(promptBox(view), .create));

    const m = e.menu(v2(400, 300), id, null).?;
    const row = std.mem.indexOfScalar(editor.Action, m.actions.constSlice(), .add_favorite).?;
    panel.openPrompt(.{ .menu = m });
    _ = try panel.updatePrompt(&e, view, clickAt(view, menuRow(view, m, row)), area);
    _ = try panel.updatePrompt(&e, view, apply, area);
    try std.testing.expectEqual(@as(?anyerror, error.UnnamedFavorite), panel.prompt.?.favorite_name.failure);
    var typed = editor_input.Input{ .camera = apply.camera, .ray = apply.ray };
    try typed.typed.appendSlice("Big willow");
    _ = try panel.updatePrompt(&e, view, typed, area);
    _ = try panel.updatePrompt(&e, view, apply, area);
    try std.testing.expect(panel.prompt == null);
    try std.testing.expectEqualStrings("Big willow", e.favorites.items()[0].name.constSlice());

    const Press = struct {
        fn at(v: hud.View, box: rl.Rectangle) controls.Frame {
            return .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(v, box) };
        }
    };
    _ = try panel.update(&e, &look, &draft, Press.at(view, railTab(favorites_tab)), size, 0, area);
    try std.testing.expect(panel.favorites);
    _ = try panel.update(&e, &look, &draft, Press.at(view, railItem(0)), size, 0, area);
    try std.testing.expectEqual(editor.Armed{ .favorite = 0 }, e.armed);
    try std.testing.expectEqual(Model.tree, look.model);
    for ([_]f32{ 0, 8 }) |x| {
        e.rollGhost(x, 3);
        var want = tree;
        want.x = x;
        want.z = 3;
        try std.testing.expect(e.map.at((try e.placeGhost()).?).?.same(want));
    }

    try std.testing.expect(panel.updateFavorites(&e, &look, view, .{ .pointer = inside(view, railItem(0)) }, true));
    const screen = panel.prompt.?.favorite_menu.screen;
    const remove = clickAt(view, menuCell(view, screen, FavoriteAction.all.len, @intFromEnum(FavoriteAction.remove)));
    _ = try panel.updatePrompt(&e, view, remove, area);
    var key = editor_input.Input{ .camera = apply.camera, .ray = apply.ray, .enter = true };
    _ = try panel.updatePrompt(&e, view, key, area);
    try std.testing.expect(panel.prompt.? == .remove_favorite);
    key.enter = false;
    key.escape = true;
    _ = try panel.updatePrompt(&e, view, key, area);
    try std.testing.expect(panel.prompt == null and e.armed == .favorite and e.favorites.items().len == 1);
    try std.testing.expect(panel.updateFavorites(&e, &look, view, .{ .pointer = screen }, true));
    _ = try panel.updatePrompt(&e, view, remove, area);
    _ = try panel.updatePrompt(&e, view, apply, area);
    try std.testing.expect(panel.prompt == null and e.armed == .none and e.favorites.items().len == 0);
    _ = try panel.update(&e, &look, &draft, Press.at(view, groupTab(.props)), size, 0, area);
    try std.testing.expect(!panel.favorites);
}

test "the Favorites list scrolls to its last row and stops above the group controls" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const size = hud.View.reference;
    const view = ui.view(size);
    var draft = wardrobe.Looks{};
    e.select(try e.map.add(.{ .kind = .rock, .x = 0, .z = 0 }), false);
    e.select(try e.map.add(.{ .kind = .rock, .x = 2, .z = 0 }), true);
    const rows = PaletteLayout.init(view, .props, true).rows;
    try std.testing.expect(railItem(rows - 1).y + railItem(rows - 1).height <= groupHeadingY(view));
    for (0..rows + 3) |i| {
        var buf: [16]u8 = undefined;
        try e.favorites.add(try std.fmt.bufPrint(&buf, "Rock {d}", .{i}), .{ .kind = .rock, .x = 0, .z = 0 });
    }
    var panel = Panel{ .favorites = true };
    defer panel.deinit();
    var look = editor_look.Look{};
    const over = inside(view, railItem(0));
    for (0..rows) |_| _ = try panel.update(&e, &look, &draft, .{ .pointer = over, .wheel = -1 }, size, 0, area);
    try std.testing.expectEqual(3, panel.railLayout(&e, &look, view).first);
    _ = try panel.update(&e, &look, &draft, .{ .pointer = over, .menu = .{ .mouse_pressed = true } }, size, 0, area);
    try std.testing.expectEqual(@as(usize, 3), e.armed.favorite);
    try e.removeFavorite(0);
    try std.testing.expectEqual(@as(usize, 2), e.armed.favorite);
    try std.testing.expectEqualStrings("Rock 3", e.favorites.items()[e.armed.favorite].name.constSlice());
    try std.testing.expectEqual(2, panel.railLayout(&e, &look, view).first);
    const track = railTrack();
    const top = pixels(view, track.x + track.width - 1, track.y + 1);
    _ = try panel.update(&e, &look, &draft, .{ .pointer = top, .menu = .{ .mouse_pressed = true } }, size, 0, area);
    try std.testing.expectEqual(0, panel.railLayout(&e, &look, view).first);
    try std.testing.expectEqual(@as(usize, 2), e.armed.favorite);
}

test "the link picker matches door and location labels independently of filename casing" {
    const link = LinkFields{ .id = 1, .mode = .link_door, .values = .{ world.boundedName("Cave"), world.boundedName("Entrance") } };
    try std.testing.expectEqual(map_files.sameName("cave", "Cave"), link.matches(0, "cave"));
    try std.testing.expect(link.matches(1, "entrance"));
    const location = LinkFields{ .id = 1, .mode = .drop_on_location, .values = .{ world.boundedName("Collapse"), .{} } };
    try std.testing.expect(location.matches(0, "collapse"));
}

test "targeted loot history keeps the ground of an unchanged selected ramp" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    const chest = try e.place(.{ .kind = .chest, .x = 0, .z = 2 });
    const ramp = try e.place(.{ .kind = .ramp, .x = -6, .z = -6, .shape = .{ .w = 1.5, .d = 1 } });
    e.select(ramp, false);
    e.select(chest, true);
    const serial = e.groundNow().serial;
    var contents = world.Loot.default;
    contents.set(.cracked_fragment, 3);
    try e.setLoot(chest, contents);
    _ = try e.undo();
    try std.testing.expect(e.map.at(chest).?.loot.eql(world.Loot.default));
    try std.testing.expectEqual(serial, e.groundNow().serial);
    _ = try e.redo();
    try std.testing.expect(e.map.at(chest).?.loot.eql(contents));
    try std.testing.expectEqual(serial, e.groundNow().serial);
}

test "a crystal name belongs to one selected crystal and survives undo and map storage" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    const id = try e.place(.{ .kind = .crystal, .x = 0, .z = 2 });
    const other = try e.place(.{ .kind = .crystal, .x = 5, .z = 2 });
    const ramp = try e.place(.{ .kind = .ramp, .x = -6, .z = -6, .shape = .{ .w = 1.5, .d = 1 } });
    e.select(ramp, false);
    e.select(other, true);
    e.select(id, true);
    const serial = e.groundNow().serial;
    try std.testing.expect(e.selected(ramp) and e.selected(other));
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const area = try arena.testArena();
    defer area.destroy();
    const m = e.menu(v2(40, 40), id, null).?;
    panel.openPrompt(.{ .menu = m });
    const row = menuRow(view, m, std.mem.indexOfScalar(editor.Action, m.actions.constSlice(), .name_crystal).?);
    _ = try panel.updatePrompt(&e, view, clickAt(view, row), area);
    const title = "René's 50% Rock";
    var in = clickAt(view, linkInput(promptBox(view), 0));
    try in.typed.appendSlice(" " ++ title ++ " ");
    in.enter = true;
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings(title, e.map.at(id).?.crystal_name.constSlice());
    try std.testing.expectEqualStrings("", e.map.at(other).?.crystal_name.constSlice());
    try e.editCrystalName(id, " ");
    try std.testing.expectEqualStrings("", e.map.at(id).?.crystal_name.constSlice());
    _ = try e.undo();
    const written = try e.map.text();
    defer world.gpa.free(written);
    var loaded = try world.parse(written);
    defer loaded.deinit();
    try std.testing.expectEqualStrings(title, loaded.placements.items[0].crystal_name.constSlice());
    try std.testing.expectEqualStrings("", loaded.placements.items[1].crystal_name.constSlice());
    _ = try e.redo();
    try std.testing.expectEqualStrings("", e.map.at(id).?.crystal_name.constSlice());
    try std.testing.expectEqual(serial, e.groundNow().serial);
}

test "the cave context menu names a door and picks its remote destination" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    const id = try e.place(.{ .kind = .cave, .x = 0, .z = 2 });
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const area = try arena.testArena();
    defer area.destroy();
    const m = e.menu(v2(40, 40), id, null).?;
    const actions = m.actions.constSlice();
    panel.openPrompt(.{ .menu = m });
    const name_row = menuRow(view, m, std.mem.indexOfScalar(editor.Action, actions, .name_door).?);
    _ = try panel.updatePrompt(&e, view, clickAt(view, name_row), area);
    try std.testing.expectEqual(.name_door, panel.prompt.?.link.mode);
    var in = clickAt(view, linkInput(promptBox(view), 0));
    try in.typed.appendSlice("oéuter");
    in.enter = true;
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("outer", e.map.at(id).?.door_name.constSlice());

    panel.openPrompt(.{ .menu = m });
    const link_row = menuRow(view, m, std.mem.indexOfScalar(editor.Action, actions, .link_door).?);
    _ = try panel.updatePrompt(&e, view, clickAt(view, link_row), area);
    try std.testing.expectEqual(.link_door, panel.prompt.?.link.mode);
    try chooseLinkOption(&panel, &e, view, area, 0, world.first_cave);
    try chooseLinkOption(&panel, &e, view, area, 1, "entrance");
    _ = try panel.updatePrompt(&e, view, clickAt(view, newButton(promptBox(view), .create)), area);
    try std.testing.expect(panel.prompt == null);
    const door = e.map.at(id).?;
    try std.testing.expectEqualStrings(world.first_cave, door.destination.constSlice());
    try std.testing.expectEqualStrings("entrance", door.target_door.constSlice());
    panel.openLink(&e, id, .link_door);
    try chooseLinkOption(&panel, &e, view, area, 0, "");
    try std.testing.expectEqual(@as(usize, 0), panel.prompt.?.link.values[1].len);
    const target = try e.map.add(.{ .kind = .vine_cave, .x = 0, .z = 10, .door_name = world.boundedName("local") });
    try chooseLinkOption(&panel, &e, view, area, 1, "local");
    _ = try panel.updatePrompt(&e, view, clickAt(view, newButton(promptBox(view), .create)), area);
    try std.testing.expectEqual(target, e.map.namedDoor(e.map.at(id).?.target_door.constSlice()).?);
    try std.testing.expectEqual(@as(usize, 0), e.map.at(id).?.destination.len);
    _ = try e.undo();
    try std.testing.expectEqualStrings(world.first_cave, e.map.at(id).?.destination.constSlice());

    for ([_]editor.Action{ .add_door_vines, .remove_door_vines }, [_]Kind{ .vine_cave, .cave }) |action, kind| {
        const menu = e.menu(v2(40, 40), id, null).?;
        panel.openPrompt(.{ .menu = menu });
        const row = menuRow(view, menu, std.mem.indexOfScalar(editor.Action, menu.actions.constSlice(), action).?);
        _ = try panel.updatePrompt(&e, view, clickAt(view, row), area);
        const edited = e.map.at(id).?;
        try std.testing.expectEqual(kind, edited.kind);
        try std.testing.expectEqualStrings("outer", edited.door_name.constSlice());
        try std.testing.expectEqualStrings(world.first_cave, edited.destination.constSlice());
        try std.testing.expectEqualStrings("entrance", edited.target_door.constSlice());
    }
    _ = try e.undo();
    try std.testing.expectEqual(.vine_cave, e.map.at(id).?.kind);
}

fn chooseLinkOption(panel: *Panel, e: *editor.Editor, view: hud.View, area: *arena.Arena, field: usize, name: []const u8) !void {
    const box = promptBox(view);
    _ = try panel.updatePrompt(e, view, clickAt(view, linkInput(box, field)), area);
    const pick = &panel.prompt.?.link.picker.?;
    const index = if (name.len == 0) 0 else for (pick.names, 1..) |choice, i| {
        if (std.mem.eql(u8, choice, name)) break i;
    } else return error.MissingOption;
    const scroll = @min(index, pick.names.len + 1 - pick.visible());
    while (pick.focus.first < scroll) {
        var input = clickAt(view, pick.row(box, view, 0));
        input.pressed = false;
        input.wheel = -1;
        _ = try panel.updatePrompt(e, view, input, area);
    }
    _ = try panel.updatePrompt(e, view, clickAt(view, pick.row(box, view, index - pick.focus.first)), area);
    try std.testing.expect(panel.prompt.?.link.picker == null);
}

test "fog door context picker applies a particular boss, saves, unlinks and undoes" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    e.newMap("test_fog_door", 40, 40);
    const tree = try e.map.add(.{ .kind = .tree, .x = 10, .z = 10 });
    const id = try e.map.add(.{ .kind = .fog_door, .x = 0, .z = 0, .shape = jitter.defaultShape(.fog_door) });
    _ = try e.map.add(.{ .kind = .mother_lantern, .x = -8, .z = 5 });
    const boss = try e.map.add(.{ .kind = .mother_lantern, .x = 8, .z = 5 });
    e.select(tree, false);
    try e.deleteSelection();
    try std.testing.expect(boss != 3);
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const m = e.menu(.init(350, 200), id, null).?;
    panel.openPrompt(.{ .menu = m });
    const row = menuRow(view, m, std.mem.indexOfScalar(editor.Action, m.actions.constSlice(), .set_boss).?);
    _ = try panel.updatePrompt(&e, view, clickAt(view, row), area);
    const name = "Mother Lantern #3 (8.0, 5.0)";
    try chooseLinkOption(&panel, &e, view, area, 0, name);
    try std.testing.expectEqual(@as(u32, 0), e.map.at(id).?.boss);
    try std.testing.expectEqual(boss, panel.prompt.?.link.boss_id.?);
    panel.prompt.?.link.values[0] = world.boundedName("Updated caption");
    const apply = clickAt(view, newButton(promptBox(view), .create));
    _ = try panel.updatePrompt(&e, view, apply, area);
    const key = e.map.at(id).?.boss;
    try std.testing.expectEqual(boss, e.map.bossPlacement(key).?.id);
    const saved = try e.map.text();
    defer gpa.free(saved);
    var loaded = try world.parse(saved);
    defer loaded.deinit();
    try std.testing.expectEqual(@as(f32, 8), loaded.bossPlacement(loaded.placements.items[0].boss).?.x);
    panel.openLink(&e, id, .set_boss);
    try std.testing.expectEqualStrings(name, panel.prompt.?.link.values[0].constSlice());
    try std.testing.expectEqual(boss, panel.prompt.?.link.boss_id.?);
    try chooseLinkOption(&panel, &e, view, area, 0, "");
    _ = try panel.updatePrompt(&e, view, apply, area);
    try std.testing.expectEqual(@as(u32, 0), e.map.at(id).?.boss);
    _ = try e.undo();
    try std.testing.expectEqual(key, e.map.at(id).?.boss);
    e.select(boss, false);
    try e.deleteSelection();
    try std.testing.expectEqual(@as(u32, 0), e.map.at(id).?.boss);
    _ = try e.undo();
    try std.testing.expectEqual(boss, e.map.bossPlacement(e.map.at(id).?.boss).?.id);
    e.select(id, false);
    e.select(boss, true);
    try e.duplicateSelection();
    const copied = e.map.at(e.selection.items[0]).?;
    try std.testing.expect(copied.boss != key);
    try std.testing.expectEqual(e.selection.items[1], e.map.bossPlacement(copied.boss).?.id);
}

test "location dropdowns link and unlink boulders and map titles have their own undo step" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    e.newMap("test_title", 30, 30);
    _ = try e.map.add(.{ .kind = .location, .x = 1, .z = 0, .location_name = world.boundedName("bridge") });
    const boulder = try e.map.add(.{ .kind = .boulder, .x = 3, .z = 4 });
    e.select(boulder, false);
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const apply = clickAt(view, newButton(promptBox(view), .create));
    for ([_][]const u8{ "bridge", "" }) |name| {
        panel.openLink(&e, boulder, .drop_on_location);
        try chooseLinkOption(&panel, &e, view, area, 0, name);
        _ = try panel.updatePrompt(&e, view, apply, area);
        try std.testing.expectEqualStrings(name, e.map.at(boulder).?.location_name.constSlice());
    }
    panel.openPrompt(.{ .title = .{} });
    var typing = apply;
    try typing.typed.appendSlice("Côte");
    _ = try panel.updatePrompt(&e, view, typing, area);
    try std.testing.expectEqualStrings("Côte", e.map.name.constSlice());
    try std.testing.expectEqualStrings("test_title", e.name.constSlice());
    _ = try e.undo();
    try std.testing.expectEqualStrings("test_title", e.map.name.constSlice());
    _ = try e.undo();
    try std.testing.expectEqualStrings("bridge", e.map.at(boulder).?.location_name.constSlice());
}

test "a list scrolls only from clicks on its drawn bar" {
    const first = rl.Rectangle.init(0, 0, 100, 10);
    const last = rl.Rectangle.init(0, 90, 100, 10);
    const bar = ui.list_bar.rail(first.x + first.width, first.y, last.y + last.height - first.y);
    var focus = ListFocus{};
    const press = controls.MenuInput{ .mouse_pressed = true, .mouse_down = true };
    try std.testing.expect(!focus.updateBar(.{ .x = bar.x - 1, .y = 50 }, press, first, last, 40, 10));
    try std.testing.expect(focus.updateBar(.{ .x = bar.x + 1, .y = 50 }, press, first, last, 40, 10));
    try std.testing.expect(focus.first > 0);
    try std.testing.expect(focus.updateBar(v2(-20, 150), .{ .mouse_down = true }, first, last, 40, 10));
    try std.testing.expectEqual(30, focus.first);
    try std.testing.expect(focus.index >= focus.first);
    try std.testing.expect(focus.updateBar(v2(120, -1), .{ .mouse_released = true }, first, last, 40, 10));
    try std.testing.expectEqual(0, focus.first);
    try std.testing.expect(!focus.updateBar(v2(99, 90), .{ .mouse_down = true }, first, last, 40, 10));
}

test "list focus follows arrows, endpoints, typing and wheel without hiding the active row" {
    const names = [_][]const u8{ "arch", "beach", "bridge", "brook", "cliff", "gate", "grove", "pond", "vale" };
    var focus = ListFocus{};
    var in = clickAt(ui.view(hud.View.reference), map_title_button);
    in.end = true;
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 8), focus.index);
    try std.testing.expectEqual(@as(usize, 5), focus.first);
    in.end = false;
    in.menu.up = true;
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 7), focus.index);
    in.menu = .{};
    try in.typed.appendSlice("BR");
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 2), focus.index);
    in.typed = .{};
    try in.typed.append('o');
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 3), focus.index);
    in.typed = .{};
    in.backspace = true;
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqualStrings("BR", focus.prefix.constSlice());
    try std.testing.expectEqual(@as(usize, 2), focus.index);
    in.backspace = false;
    in.wheel = -1;
    for (0..12) |_| focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 5), focus.index);
    in.wheel = 0;
    in.home = true;
    focus.update(in, &names, 0, 4);
    try std.testing.expectEqual(@as(usize, 0), focus.first);
    try std.testing.expectEqual(@as(usize, 0), focus.index);
    focus.update(in, &.{}, 0, 4);
}

test "a link picker reveals the current location and keeps navigation separate from Apply" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    for (0..10) |i| {
        var buf: [8]u8 = undefined;
        const name = try std.fmt.bufPrint(&buf, "site{d}", .{i});
        _ = try e.map.add(.{ .kind = .location, .x = 1, .z = 0, .location_name = world.boundedName(name) });
    }
    const id = try e.map.add(.{ .kind = .boulder, .x = 3, .z = 4, .location_name = world.boundedName("site9") });
    var p = Panel{};
    defer p.deinit();
    const view = ui.view(hud.View.reference);
    const click = clickAt(view, linkInput(promptBox(view), 0));
    e.select(id, false);
    p.openLink(&e, id, .drop_on_location);
    _ = try p.updatePrompt(&e, view, click, area);
    const focus = p.prompt.?.link.picker.?.focus;
    try std.testing.expectEqual(@as(usize, 10), focus.index);
    try std.testing.expectEqual(@as(usize, 11 - LinkPicker.rows), focus.first);
    const bar = p.prompt.?.link.picker.?.row(promptBox(view), view, 0);
    var jump = click;
    jump.mouse = pixels(view, bar.x + bar.width - 2, bar.y + 1);
    _ = try p.updatePrompt(&e, view, jump, area);
    try std.testing.expectEqual(@as(usize, 0), p.prompt.?.link.picker.?.focus.index);
    try std.testing.expectEqualStrings("site9", p.prompt.?.link.values[0].constSlice());
    var in = editor_input.Input{ .camera = click.camera, .ray = click.ray, .menu = .{ .up = true } };
    _ = try p.updatePrompt(&e, view, in, area);
    in.menu = .{ .back = true };
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expect(p.prompt.?.link.picker == null);
    try std.testing.expectEqualStrings("site9", p.prompt.?.link.values[0].constSlice());
    _ = try p.updatePrompt(&e, view, click, area);
    in.menu = .{ .up = true };
    _ = try p.updatePrompt(&e, view, in, area);
    in.menu = .{ .confirm = true };
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("site8", p.prompt.?.link.values[0].constSlice());
    try std.testing.expectEqualStrings("site9", e.map.at(id).?.location_name.constSlice());
    in.menu = .{};
    in.enter = true;
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("site8", e.map.at(id).?.location_name.constSlice());
}

test "floor sliders capture a single dimension and ignore a release from another control" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var p = Panel{};
    defer p.deinit();
    p.openPrompt(.{ .new = .{} });
    const view = ui.view(hud.View.reference);
    const box = promptBox(view);
    var in = clickAt(view, promptTrack(box, 1));
    in.pressed = false;
    in.released = true;
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expectEqual(world.default_floor, p.prompt.?.new.d);
    in = clickAt(view, promptTrack(box, 0));
    in.down = true;
    _ = try p.updatePrompt(&e, view, in, area);
    in.pressed = false;
    in.down = false;
    in.released = true;
    in.mouse = pixels(view, box.x + box.width, promptTrack(box, 1).y);
    _ = try p.updatePrompt(&e, view, in, area);
    try std.testing.expectEqual(world.max_floor, p.prompt.?.new.w);
    try std.testing.expectEqual(world.default_floor, p.prompt.?.new.d);
    try std.testing.expect(p.prompt.?.new.dragging == null);
}

test "map title entry keeps complete UTF-8 characters at the byte limit" {
    const view = ui.view(hud.View.reference);
    var input = clickAt(view, map_title_button);
    const prefix = "a" ** (world.name_capacity - 2);
    var title = world.boundedName(prefix);
    try input.typed.appendSlice("éx");
    editName(&title, input, .title);
    try std.testing.expectEqualStrings(prefix ++ "é", title.constSlice());

    input.backspace = true;
    input.typed.len = 0;
    try input.typed.appendSlice("€");
    editName(&title, input, .title);
    try std.testing.expectEqualStrings(prefix, title.constSlice());
}

test "dark editor text and button states keep small text contrast" {
    const colors = struct {
        fn linear(byte: u8) f32 {
            const c = @as(f32, @floatFromInt(byte)) / 255;
            return if (c <= 0.04045) c / 12.92 else std.math.pow(f32, (c + 0.055) / 1.055, 2.4);
        }

        fn luminance(c: rl.Color) f32 {
            const w = render_target.rec709_weights;
            return w[0] * linear(c.r) + w[1] * linear(c.g) + w[2] * linear(c.b);
        }

        fn ratio(x: rl.Color, y: rl.Color) f32 {
            const a = luminance(x);
            const b = luminance(y);
            return (@max(a, b) + 0.05) / (@min(a, b) + 0.05);
        }
    };
    for ([_]ui.RowColors{
        ui.accent,
        ui.quiet,
        ui.secondary,
        ui.approve,
        ui.danger,
        ui.menu_row,
        ui.category_row,
        ui.rowColors(true),
        ui.rowColors(false),
        ui.railColors(false),
        .{ .ink = pen, .fill = ui.active_row },
        .{ .ink = ui.muted, .fill = row_fill },
        .{ .ink = moss_ink, .fill = ui.surface },
        .{ .ink = warn, .fill = ui.surface },
        .{ .ink = ui.muted, .fill = forest },
        .{ .ink = ui.muted, .fill = ui.tile },
        .{ .ink = ui.chosen, .fill = forest },
    }) |pair| try std.testing.expect(colors.ratio(pair.ink, pair.fill) >= 4.5);
    for ([_]rl.Color{ ui.field_edge, ui.chosen, warn }) |edge| {
        for ([_]rl.Color{ forest, ui.surface, ui.tile }) |fill| try std.testing.expect(colors.ratio(edge, fill) >= 3);
    }
}

test "a fitted map title keeps its unsaved marker" {
    var glyph = std.mem.zeroes(rl.GlyphInfo);
    glyph.value = '?';
    glyph.advanceX = 20;
    var glyphs = [_]rl.GlyphInfo{glyph};
    var rects = [_]rl.Rectangle{rl.Rectangle.init(0, 0, 20, 20)};
    const font = rl.Font{
        .baseSize = @intFromFloat(Size.body),
        .glyphCount = 1,
        .glyphPadding = 0,
        .texture = .{ .id = 1, .width = 20, .height = 20, .mipmaps = 1, .format = .uncompressed_r8g8b8a8 },
        .recs = &rects,
        .glyphs = &glyphs,
    };
    var buf: MapTitleText = undefined;
    const name = "é" ** (world.name_capacity / 2);
    const shown = shownMapTitle(font, &buf, name, true);
    try std.testing.expect(std.mem.endsWith(u8, shown, "..." ++ modified_title_mark));
    try std.testing.expect(std.unicode.utf8ValidateSlice(shown));
    try std.testing.expect(hud.width(font, shown, Size.body, 0) <= map_title_button.width - ui.field_reserve);
    try std.testing.expectEqualStrings("Côte", shownMapTitle(font, &buf, "Côte", false));
}

test "leaving Look during a held adjustment banks one undoable object edit" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(tree, false);
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.tree);
    look.tuning = true;
    var draft = wardrobe.Looks{};
    const size = v2(1280, 720);
    const view = ui.view(size);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .right = true, .right_held = true }, .pointer = v2(0, 0) }, size, 0, area);
    try std.testing.expect(e.gesture != null);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .right_held = true }, .pointer = clickAt(view, tabButton(view, .object)).mouse }, size, 0, area);
    try std.testing.expect(panel.tab == .object and e.gesture == null);
    try std.testing.expect(!e.map.get(tree).?.tailoring.empty());
    _ = try e.undo();
    try std.testing.expect(e.map.get(tree).?.tailoring.empty());
}

test "cancel and a failed replacement leave the current map intact" {
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(map_files.fixture_dir);
    try tmp.dir.writeFile(.{ .sub_path = std.fmt.comptimePrint(map_files.path_format, .{ map_files.fixture_dir, comptime world.fixtureName("bad_open") }), .data = "invalid" });
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(world.fixtureName("keep_me"), 42, 44);
    var p = Panel{};
    defer p.deinit();
    const view = ui.view(v2(1280, 720));
    const box = promptBox(view);
    p.prompt = .{ .unsaved = .open };
    const cancel = promptButton(box, @intFromEnum(LeaveChoice.cancel), leave_choices);
    try std.testing.expect((try p.updatePrompt(&e, view, clickAt(view, cancel), area)) == .none);
    try std.testing.expect(p.prompt == null and e.dirty);

    p.chooseMap(&e, .open);
    const folder = clickAt(view, listRow(box, 0));
    for (p.prompt.?.open.names) |name| try std.testing.expect(!map_files.isFixture(name));
    try std.testing.expectEqual(.none, try p.updatePrompt(&e, view, folder, area));
    try std.testing.expect(p.prompt.?.open.tests);
    for (p.prompt.?.open.names) |name| try std.testing.expect(map_files.isFixture(name));
    try std.testing.expectEqual(.none, try p.updatePrompt(&e, view, .{ .camera = folder.camera, .ray = folder.ray, .escape = true }, area));
    try std.testing.expect(!p.prompt.?.open.tests);
    try std.testing.expectEqual(.none, try p.updatePrompt(&e, view, folder, area));
    var open = &p.prompt.?.open;
    const index = for (open.names, 1..) |name, i| {
        if (std.mem.eql(u8, name, world.fixtureName("bad_open"))) break i;
    } else return error.MissingTestMap;
    open.focus.reveal(index, open_rows);
    try std.testing.expect((try p.updatePrompt(&e, view, clickAt(view, listRow(box, index - open.focus.first)), area)) == .none);
    try std.testing.expect(e.dirty and e.map.floor_w == 42);
    try std.testing.expectEqualStrings(world.fixtureName("keep_me"), e.name.constSlice());
    var over_cap = world.World{};
    defer over_cap.deinit();
    for (0..arena.max_braziers + 1) |_| _ = try over_cap.add(.{ .kind = .brazier, .x = 0, .z = 0 });
    try e.store.save(&over_cap, world.fixtureName("over_cap"));
    try std.testing.expectError(error.TooManyBraziers, e.open(world.fixtureName("over_cap"), area));
    try std.testing.expect(e.dirty and e.map.floor_w == 42);
    try std.testing.expectEqualStrings(world.fixtureName("keep_me"), e.name.constSlice());
}

test "new map and save as refuse an existing map name even if the file is malformed" {
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(map_files.fixture_dir);
    const taken = comptime world.fixtureName("name_in_use");
    const filename = comptime if (@import("builtin").os.tag == .windows) world.fixtureName("Name_In_Use") else taken;
    const path = std.fmt.comptimePrint(map_files.path_format, .{ map_files.fixture_dir, filename });
    try tmp.dir.writeFile(.{ .sub_path = path, .data = "malformed" });
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap("", 42, 44);
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(v2(1280, 720));
    const create = clickAt(view, newButton(promptBox(view), .create));
    for ([_]?Save{ null, .{} }) |save_as| {
        for ([_][]const u8{ taken, world.fixture_map }) |name| {
            panel.openPrompt(.{ .new = .{ .name = world.boundedName(name), .w = 40, .d = 40, .save_as = save_as } });
            try std.testing.expectEqual(.none, try panel.updatePrompt(&e, view, create, area));
            try std.testing.expectEqual(@as(?anyerror, error.MapNameInUse), panel.prompt.?.new.name_error);
            try std.testing.expect(e.dirty and e.name.len == 0 and e.map.floor_w == 42 and e.map.floor_d == 44);
        }
    }
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("malformed", try tmp.dir.readFile(path, &buffer));
}

test "renaming a map file reopens the title prompt only for an unapplied title" {
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = editor.Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(comptime world.fixtureName("rename_before"), 40, 40);
    try e.setMapTitle("Coast");
    try e.save();
    var panel = Panel{};
    defer panel.deinit();
    const view = ui.view(hud.View.reference);
    const apply = clickAt(view, newButton(promptBox(view), .create));
    panel.openPrompt(.{ .rename_file = .{ .name = e.name, .title_draft = .{ .text = world.boundedName("Draft") } } });
    _ = try panel.updatePrompt(&e, view, .{ .camera = apply.camera, .ray = apply.ray, .escape = true }, area);
    try std.testing.expectEqualStrings("Draft", panel.prompt.?.title.text.constSlice());
    for ([_][]const u8{ "Coast", "Quarry" }, [_][]const u8{ comptime world.fixtureName("rename_first"), comptime world.fixtureName("rename_second") }) |title, name| {
        panel.openPrompt(.{ .rename_file = .{ .name = world.boundedName(name), .title_draft = .{ .text = world.boundedName(title), .can_rename = true } } });
        const request = try panel.updatePrompt(&e, view, apply, area);
        try std.testing.expectEqualStrings(name, request.renamed.after.constSlice());
        try std.testing.expectEqualStrings("Coast", e.map.name.constSlice());
        if (std.mem.eql(u8, title, "Coast")) {
            try std.testing.expect(panel.prompt == null);
        } else try std.testing.expectEqualStrings(title, panel.prompt.?.title.text.constSlice());
    }
}

test "save as edits a prefilled UTF-8 name and only clears errors when the name changes" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var panel = Panel{};
    defer panel.deinit();
    panel.openPrompt(.{ .new = .{
        .name = world.boundedName("map_é"),
        .save_as = .{},
        .name_error = error.MapNameInUse,
    } });
    const view = ui.view(hud.View.reference);
    var in = clickAt(view, promptBox(view));
    in.pressed = false;
    try in.typed.appendSlice("é!");
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("map_é", panel.prompt.?.new.name.constSlice());
    try std.testing.expectEqual(@as(?anyerror, error.MapNameInUse), panel.prompt.?.new.name_error);

    in.typed = .{};
    try in.typed.append('A');
    in.backspace = true;
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("map_é", panel.prompt.?.new.name.constSlice());
    try std.testing.expectEqual(@as(?anyerror, error.MapNameInUse), panel.prompt.?.new.name_error);

    in.typed = .{};
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("map_", panel.prompt.?.new.name.constSlice());
    try std.testing.expectEqual(@as(?anyerror, null), panel.prompt.?.new.name_error);

    in.backspace = false;
    try in.typed.appendSlice("B-2");
    _ = try panel.updatePrompt(&e, view, in, area);
    try std.testing.expectEqualStrings("map_b-2", panel.prompt.?.new.name.constSlice());
}

fn drawCommands(row: *const hud.CommandRow, view: hud.View) void {
    const bar = ui.commandBar(view);
    rl.drawRectangleRec(bar, forest);
    hud.rule(bar.x, bar.y, bar.x + bar.width, ui.rule);
    row.draw(hud.outset(bar, -6), pen);
}

const esc = controls.keyGlyph(controls.bindings.pause.key);
const left = Icon.left.text();
const shifted = controls.Mouse.shift_left_click.glyph();

const right_click = Icon.right.text();
const Hint = struct { [:0]const u8, [:0]const u8 };

fn mapAction(armed: editor.Armed, border: std.meta.Tag(@FieldType(editor_tool.Tool, "border")), grip: ?world.area_map.Grip.Part, named: bool) []const Hint {
    return switch (armed) {
        .none, .floor, .skybox => &.{ .{ left, "Select or drag" }, .{ shifted, "Toggle selection" } },
        .kind => |kind| if (kind == .location) &.{.{ left, "Start a location or drag a rectangle" }} else &.{.{ left, "Place" }},
        .favorite => &.{.{ left, "Place favorite" }},
        .start => &.{.{ left, "Move hero start" }},
        .cover => comptime &.{ .{ left, "Paint" }, .{ shifted, "Restore " ++ wardrobe.Part.ofCover(Cover.base).name() } },
        .eraser => &.{.{ left, "Erase ground paint, shallows and scenery" }},
        .ground => &.{ .{ left, "Sculpt height" }, .{ shifted, "Flatten" } },
        .water => comptime &.{ .{ left, editor.Action.fill.label() }, .{ shifted, editor.Action.drain.label() } },
        .shallows => &.{ .{ left, "Paint shallows" }, .{ shifted, "Erase" } },
        .area_border => switch (border) {
            .choose => &.{ .{ left, "Choose the new area" }, .{ right_click, "Remove last point" } },
            .draw => &.{ .{ left, "Add points and end on a border" }, .{ right_click, "Remove last point" } },
            .shape => &.{.{ left, "Release to place the point" }},
            .begin => if (grip) |part| switch (part) {
                .point => &.{ .{ left, "Drag point" }, .{ right_click, "Delete point" }, .{ shifted, "Start a border" } },
                .end => &.{ .{ left, "Drag end along the edge" }, .{ shifted, "Start a border" } },
                .line => &.{ .{ left, "Add point" }, .{ shifted, "Start a border" }, .{ right_click, "Rename area" } },
            } else if (named)
                &.{ .{ left, "Start on a map edge" }, .{ shifted, "Start on a border" }, .{ right_click, "Rename area" } }
            else
                &.{ .{ left, "Start on a map edge" }, .{ right_click, "Name floor" } },
        },
    };
}

const pan_keys = controls.direction_glyphs ++ "/" ++ Icon.arrows.text();

fn drawHints(e: *const editor.Editor, tool: *const editor_tool.Tool, look: *const editor_look.Look, view: hud.View, pad: bool, look_tab: bool, layout: PaletteLayout) void {
    var h = hud.CommandRow{ .pad = pad };
    defer drawCommands(&h, view);
    const b = controls.bindings;
    if (!pad and layout.scrollableAt(view.toView(rl.getMousePosition()))) {
        h.action(Icon.wheel.text(), "Scroll");
        return;
    }
    if (look.isolated) {
        if (pad) h.bind(b.back, "Back") else h.add(comptime editor_input.Key.isolate.hint() ++ " / " ++ esc ++ " Back");
        if (look.previewActionOf()) |action| h.bind(b.confirm, if (action == .clip) "Next animation" else if (look.shoot_detail) "View tree" else "Inspect spray");
        if (look.opponent() != null) h.bind(b.confirm, "Fight");
        h.bind(b.model, "Next model");
    }
    if (look.isolated or (look_tab and look.wearer(e) != null)) {
        if (look.model.parts().len > 0) {
            h.bind(b.part, "Next part");
            if (!look.generating and !look.slot.colorOnly()) {
                h.bind(b.panel, "Switch panel");
                h.bind(b.pattern, "Next pattern");
            }
            if (pad) {
                h.bind(b.tune, if (look.tuning) "Stop adjusting" else "Adjust");
                if (look.tuning) {
                    h.vertical("Move");
                    h.horizontal("Adjust value");
                }
            }
        }
        if (pad) {
            if (look.isolated and !look.tuning) h.action(Icon.ls.text(), "Orbit");
            return;
        }
        if (look.isolated) {
            h.add(comptime "Drag " ++ left ++ " Orbit");
            return;
        }
    }
    const hints: []const Hint = if (tool.location_path.len != 0)
        &.{ .{ left, "Add a point or close at the first" }, .{ right_click, "Remove last point" } }
    else if (tool.location_drag != null)
        &.{.{ left, "Release to place the point" }}
    else if (tool.location_grip) |grip|
        (if (grip.part == .line) &.{.{ left, "Add point" }} else &.{ .{ left, "Drag point" }, .{ right_click, "Delete point" } })
    else
        mapAction(e.armed, std.meta.activeTag(tool.border), if (tool.border_grip) |grip| grip.part else null, e.map.areas.faces.items.len != 0);
    for (hints) |hint| h.action(hint[0], hint[1]);
    if (tool.drag != null or tool.box != null or tool.location_from != null or tool.location_path.len != 0 or tool.location_drag != null or tool.border != .begin) {
        h.action(esc, "Cancel");
        return;
    }
    if (tool.painting) return;
    const drawing_location = e.armed.drawsLocation();
    if (!drawing_location and e.hasSelection()) h.action(esc, "Deselect") else if (e.armed != .none) h.action(esc, "Stop");
    if (e.armed == .area_border) return;
    if (!drawing_location and tool.hover != null and e.selected(tool.hover.?)) {
        const fields = e.editable(tool.hover.?);
        for (editor_tool.wheel_hints) |hint| if (editor_fields.listed(fields, hint.field)) h.add(hint.text);
    } else h.action(Icon.wheel.text(), "Zoom");
    if (!drawing_location and (tool.location_grip == null or tool.location_grip.?.part != .point)) h.action(Icon.right.text(), "Menu");
    h.add(comptime "Drag " ++ Icon.right.text() ++ " Orbit");
    if (!drawing_location) {
        if (e.selection.items.len > 1 or e.leadKind() != null) {
            h.add(comptime ui.keyHint(.copy));
            h.add(comptime ui.keyHint(.duplicate));
            h.add(comptime ui.keyHint(.reroll));
            h.add(comptime ui.keyHint(.delete));
        } else if (e.selected_cells.items.len != 0) h.add(comptime ui.keyHint(.copy));
        if (e.canPaste() and tool.cursor != null) h.add(comptime ui.keyHint(.paste));
    }
    if (e.canUndo()) h.add(comptime ui.keyHint(.undo));
    if (e.canRedo()) h.add(comptime ui.keyHint(.redo));
    h.action(pan_keys, "Pan");
    if (!drawing_location) {
        h.add(comptime ui.keyHint(.focus));
        h.add(comptime ui.keyHint(.isolate));
    }
    inline for (.{ .save, .playtest, .preview }) |key| h.add(comptime ui.keyHint(key));
}

fn drawInspector(font: rl.Font, view: hud.View, active: Tab) void {
    ui.surfacePanel(.init(view.w - inspector, 0, inspector, view.h));
    for (std.enums.values(Tab)) |t| ui.toggleButton(font, tabButton(view, t), ui.tagTitle(t), active == t, Size.button);
}

pub fn drawLook(look: *const editor_look.Look, draft: wardrobe.Looks, font: rl.Font) void {
    const view = ui.begin();
    defer rl.endMode2D();
    drawInspector(font, view, .look);
    var ignored = Hover{};
    look.draw(draft, font, view, &ignored);
}

test "editor fight targets the selected foe or the isolated model" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .sporeling, .x = 3, .z = 0 });
    e.select(id, false);
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    var panel = Panel{ .tab = .object };
    defer panel.deinit();
    const size = v2(1280, 720);
    const view = ui.view(size);
    const click = controls.MenuInput{ .mouse_pressed = true };
    const object = inside(view, editor_look.fightButton(view, true));
    const selected = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = object }, size, 0, area);
    try std.testing.expect(selected == .fight and selected.fight == .sporeling);
    panel.tab = .look;
    look.selectModel(.fire_imp);
    look.setIsolated(true);
    const fight = editor_look.fightButton(view, false);
    const gap = pixels(view, fight.x - 4, fight.y + 5);
    try std.testing.expectEqual(Request.none, try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = gap }, size, 0, area));
    try std.testing.expect(look.isolated);
    const at = inside(view, fight);
    const preview = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = at }, size, 0, area);
    try std.testing.expect(preview == .fight and preview.fight == .fire_imp);
    const confirm = try panel.update(&e, &look, &draft, .{ .menu = .{ .confirm = true } }, size, 0, area);
    try std.testing.expect(confirm == .fight and confirm.fight == .fire_imp);
    try std.testing.expect(e.selected(id) and look.isolated);
    look.selectModel(.hero);
    try std.testing.expect(look.opponent() == null);
}

test "Reset to Game View restores gameplay framing at the edited spot from either tab" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    e.paint(3, 4, false);
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    for ([_]Tab{ .object, .look }, [_]rl.Vector2{ v2(1280, 720), v2(768, 900) }) |tab, size| {
        var panel = Panel{ .tab = tab };
        look.isolated = tab == .look;
        e.orbit = .{ .target = .init(3, -7, 4), .yaw = 1, .pitch = -0.3, .dist = 65 };
        const at = inside(ui.view(size), game_view_button);
        try std.testing.expect(panel.overUi(ui.view(size), at));
        _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = at }, size, 0, area);
        const play_camera = @import("play_camera.zig");
        try std.testing.expect(!look.isolated);
        try std.testing.expectEqual((editor.Orbit{}).yaw, e.orbit.yaw);
        try std.testing.expectEqual((editor.Orbit{}).pitch, e.orbit.pitch);
        try std.testing.expectEqual(rl.Vector3.init(3, terrain.step + play_camera.focus_y, 4), e.orbit.target);
        try std.testing.expectApproxEqAbs(play_camera.viewHeight(size.x / size.y), e.orbit.camera().fovy, 0.0001);
    }
}

test "the status bar along the viewport bottom is panel space" {
    const size = @import("menu.zig").min_window;
    const view = ui.view(size);
    const panel = Panel{};
    const bar = ui.statusBar(view);
    try std.testing.expect(panel.overUi(view, inside(view, bar)));
    const commands = ui.commandBar(view);
    try std.testing.expect(panel.overUi(view, inside(view, commands)));
    const above = rl.Rectangle.init(bar.x, commands.y - bar.height, bar.width, bar.height);
    try std.testing.expect(!panel.overUi(view, inside(view, above)));
}

test "Play from here requests the F5 playtest from either map editor tab" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = @import("menu.zig").min_window;
    const view = ui.view(size);
    for ([_]Tab{ .object, .look }) |tab| {
        var panel = Panel{ .tab = tab };
        const at = inside(view, playButton(view));
        try std.testing.expect(panel.overUi(view, at));
        const request = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = at }, size, 0, area);
        try std.testing.expectEqual(.playtest, std.meta.activeTag(request));
    }
}

test "the paint row stays lit for whichever cover it arms" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    for (std.enums.values(Cover)) |cover| {
        panel.paint_cover = cover;
        panel.selectPaint(&e, &look);
        var rows: usize = 0;
        for (palette) |entry| if (entry.lit(e.armed)) {
            try std.testing.expect(entry.armed == .cover);
            rows += 1;
        };
        try std.testing.expectEqual(@as(usize, 1), rows);
    }
    e.arm(.none);
    for (palette) |entry| try std.testing.expect(!entry.lit(e.armed));
}

test "terrain palette selects materials and paints each brush footprint" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const click = controls.MenuInput{ .mouse_pressed = true };
    for ([_]rl.Rectangle{ groupTab(.ground), coverButton(view, .red_clay) }) |box| {
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, box) }, size, 0, area);
    }
    try std.testing.expectEqual(Tab.object, panel.tab);
    try std.testing.expectEqual(Cover.red_clay, e.armed.cover);
    try std.testing.expectEqual(Request.isolate, try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, previewTileButton(view)) }, size, 0, area));
    try std.testing.expectEqual(wardrobe.Part.red_clay, look.slot);
    for ([_]Cover{ .fungal_dirt, .dark_fungal_dirt }) |cover| {
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, coverButton(view, cover)) }, size, 0, area);
        try std.testing.expectEqual(cover, e.armed.cover);
        try std.testing.expectEqual(Request.isolate, try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, previewTileButton(view)) }, size, 0, area));
        try std.testing.expectEqual(wardrobe.Part.ofCover(cover), look.slot);
    }
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, coverButton(view, .red_clay)) }, size, 0, area);
    const border = borderButton(view, std.mem.indexOfScalar(terrain.Border, borders, .jagged).?);
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, border) }, size, 0, area);
    e.brush.radius = 1.5;
    for (std.enums.values(editor.Brush.Shape), [_]usize{ 29, 49, 25 }) |shape, expected| {
        const box = shapeButton(view, shape, 1);
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, box) }, size, 0, area);
        e.paint(0.25, 0.25, false);
        try std.testing.expectEqual(terrain.Border.jagged, (&e.groundNow().cells)[terrain.cellAt(0.25, 0.25).?].border);
        try std.testing.expectEqual(expected, std.mem.count(Cover, &e.map.terrain.cover, &.{.red_clay}));
        e.paint(0.25, 0.25, true);
    }
    for (palette, 0..) |entry, i| {
        if (!entry.armed.drivesPanel()) continue;
        panel.tab = .look;
        look.setIsolated(true);
        const row = PaletteLayout.init(view, .ground, false).row(i).?;
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = clickAt(view, row).mouse }, size, 0, area);
        try std.testing.expect(panel.tab == .object and !look.isolated);
    }
}

test "location tint swatches respond to a click and night preview stays out of undo" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var panel = Panel{ .tab = .object };
    defer panel.deinit();
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const id = try e.place(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 9, .d = 8 }, .light = 70 });
    e.select(id, false);
    const size = hud.View.reference;
    const view = ui.view(size);
    const gauges = gaugesFor(&e);
    const i = (Gauge{ .field = .light_tint }).index(gauges.constSlice()).?;
    const track = gaugeTrack(view, i);
    const moon = pixels(view, track.x + track.width * 5 / 7, track.y + 6);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = moon }, size, 0, area);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = moon }, size, 0, area);
    try std.testing.expect(e.map.get(id).?.light_tint == 5);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, dayNightButton(lightPreviewRow(view, gauges.len), true)) }, size, 0, area);
    try std.testing.expect(e.preview_night and !e.sky_preview_night and e.map.get(id).?.light_night == 0);
    _ = try e.undo();
    try std.testing.expect(e.map.get(id).?.light_tint == 0 and e.map.get(id).?.light == 70);
    const sight_row = (Gauge{ .field = .light_sight }).index(gauges.constSlice()).?;
    const sight_track = gaugeTrack(view, sight_row);
    const extend = pixels(view, sight_track.x + sight_track.width - 1, sight_track.y + 6);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = extend }, size, 0, area);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = extend }, size, 0, area);
    try std.testing.expect(e.map.get(id).?.light_sight == 1);
    _ = try e.undo();
    try std.testing.expect(e.map.get(id).?.light_sight == 0);
    const night_row = (Gauge{ .field = .night_weather }).index(gauges.constSlice()).?;
    const night_track = gaugeTrack(view, night_row);
    const last = pixels(view, night_track.x + night_track.width - 1, night_track.y + 6);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = last }, size, 0, area);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = last }, size, 0, area);
    try std.testing.expect(e.map.get(id).?.night_weather == .moonbeams and e.map.get(id).?.weather == .map);
    _ = try e.undo();
    try std.testing.expectEqual(world.LocalWeather.map, e.map.get(id).?.night_weather);
    const preview_button = dayNightButton(lightPreviewRow(view, gauges.len), true);
    try std.testing.expect(preview_button.y + preview_button.height <= view.h);
}

test "the skybox tool isolates map settings and groups a color drag for undo" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.floor);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const click = controls.MenuInput{ .mouse_pressed = true };
    for (palette, 0..) |entry, i| {
        if (entry.armed != .skybox) continue;
        _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, PaletteLayout.init(view, .ground, false).row(i).?) }, size, 0, area);
        break;
    }
    try std.testing.expect(panel.tab == .object and e.armed == .skybox and !e.dirty);
    const open = gaugesFor(&e);
    try std.testing.expectEqual(world.Skybox.Channel.stars, open.constSlice()[4].setting.sky);
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, dayNightButton(skyPreviewRow(view, open.len), true)) }, size, 0, area);
    try std.testing.expect(e.sky_preview_night and !e.preview_night and !e.dirty);
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, SkyButton.cavern.box(view, open.len)) }, size, 0, area);
    try std.testing.expect(e.map.skybox.mode == .cavern and e.dirty and e.map.climate == .clear);
    const cave = gaugesFor(&e);
    try std.testing.expectEqual(world.Skybox.Channel.stalactites, cave.constSlice()[4].setting.sky);
    const track = gaugeTrack(view, 0);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = inside(view, track) }, size, 0, area);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = pixels(view, track.x + track.width, track.y + 6) }, size, 0, area);
    const edited = e.map.skybox;
    try std.testing.expectEqual(@as(f32, 200), edited.red);
    _ = try panel.update(&e, &look, &draft, .{ .menu = click, .pointer = inside(view, SkyButton.reset.box(view, cave.len)) }, size, 0, area);
    try std.testing.expectEqual(world.Skybox{}, e.map.skybox);
    _ = try e.undo();
    try std.testing.expectEqual(edited, e.map.skybox);
    _ = try e.undo();
    try std.testing.expectEqual(world.Skybox{ .mode = .cavern }, e.map.skybox);
    _ = try e.undo();
    try std.testing.expectEqual(world.Skybox{}, e.map.skybox);
    _ = try e.redo();
    try std.testing.expectEqual(world.Skybox.Mode.cavern, e.map.skybox.mode);
    try std.testing.expectEqual(wardrobe.Looks{}, draft);
}

test "the water tool opens shared appearance sliders without editing terrain" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.floor);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    for (palette, 0..) |entry, i| {
        if (!tunesWater(entry.armed)) continue;
        _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, PaletteLayout.init(view, .ground, false).row(i).?) }, size, 0, area);
        break;
    }
    try std.testing.expect(panel.tab == .object and tunesWater(e.armed));
    const gauges = gaugesFor(&e);
    const i = (Gauge{ .setting = .{ .water = .transparency } }).index(gauges.constSlice()).?;
    const track = gaugeTrack(view, i);
    const mid = inside(view, track);
    const right = pixels(view, track.x + track.width, track.y + track.height * 0.5);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = mid }, size, 0, area);
    try std.testing.expect(panel.adjustingWater());
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_released = true }, .pointer = right }, size, 0, area);
    try std.testing.expectEqual(@as(f32, 100), draft.water.transparency);
    try std.testing.expectEqual((wardrobe.WaterLook{}).reflection, draft.water.reflection);
    try std.testing.expect(!panel.adjustingWater() and !e.dirty and e.gesture == null);
}

test "the group rotation button orbits both props in one undo step" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    const a = try e.place(.{ .kind = .bush, .x = -1, .z = 0 });
    const imported_yaw: f32 = 360 * (1 << 25);
    const b = try e.place(.{ .kind = .tree, .x = 1, .z = 0, .yaw = imported_yaw });
    e.select(a, false);
    e.select(b, true);
    var panel = Panel{};
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const box = groupStep(groupRow(view, @intFromEnum(editor.Editor.GroupEdit.rotate)), true);
    const mouse = inside(view, box);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = mouse }, size, 0, area);
    try std.testing.expect(e.map.at(a).?.z > 0 and e.map.at(b).?.z < 0);
    try std.testing.expectEqual(editor.Editor.group_turn, e.map.at(b).?.yaw);
    _ = try e.undo();
    try std.testing.expectEqual(@as(f32, 0), e.map.at(a).?.z);
    try std.testing.expectEqual(imported_yaw, e.map.at(b).?.yaw);
}

test "New seed on a tree-led selection leaves a ramp in it unseeded" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0, .seed = 1 });
    const ramp = try e.place(.{ .kind = .ramp, .x = 6, .z = 0, .shape = jitter.defaultShape(.ramp) });
    e.select(tree, true);
    e.select(ramp, true);
    var panel = Panel{};
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const b = extraButton(view, std.mem.indexOfScalar(editor.Action, extrasFor(&e), .new_seed).?, gaugesFor(&e).len);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, b) }, size, 0, area);
    try std.testing.expect(e.map.at(tree).?.seed != 1);
    try std.testing.expectEqual(@as(u64, 0), e.map.at(ramp).?.seed);
}

test "Object actions, generator help, terrain and loot fit the minimum window" {
    const view = ui.view(@import("menu.zig").min_window);
    const limit = view.h - 16;
    for (std.enums.values(Kind)) |kind| {
        const fields = editor_fields.kindFields(kind).len;
        const extras = editor.extras(&.{ .kind = kind, .x = 0, .z = 0 }).len;
        if (fields > 0) {
            const row = gaugeRow(view, fields - 1);
            try std.testing.expect(row.y + row.height < limit);
        }
        if (extras > 0 or kind == .location) {
            const row = extraButton(view, extras -| 1, fields);
            try std.testing.expect(row.y + row.height < limit);
        }
        const first = detailRow(view, 0, fields, extras);
        switch (DetailRows.of(kind)) {
            .generator => |model| {
                const count = gen.Style.rows(model).len;
                const end = generatorChoice(view, first, count, count);
                try std.testing.expect(end.height >= Size.value + 6);
                try std.testing.expect(end.y + 40 <= limit);
            },
            .destination, .crystal_name, .item => try std.testing.expect(first.y + 2 * first.height + 3 <= limit),
            .none => {},
        }
    }
    const border = borderButton(view, borders.len - 1);
    try std.testing.expect(border.y + border.height < limit);
    const box = promptBox(view);
    const loot = itemButton(box, world.Loot.items.len - 1);
    try std.testing.expect(loot.y + loot.height <= newButton(box, .create).y);
}

test "clicking a tree's generator row steps it forward from the right half and back from the left" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0, .seed = 1 });
    e.select(tree, false);
    var panel = Panel{};
    var look = editor_look.Look{};
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const rows = gen.Style.rows(.tree);
    const first = detailRow(view, 0, gaugesFor(&e).len, extrasFor(&e).len);
    const last = generatorChoice(view, first, rows.len, rows.len);
    try std.testing.expect(last.y + 40 <= view.h);
    const crown = std.meta.fieldIndex(gen.Override(gen.Tree), "crown").?;
    const box = generatorChoice(view, first, rows.len, crown);
    for ([_]f32{ box.x + box.width - 4, box.x + 4, box.x + 4 }, [_]?gen.Style{ .{ .tree = .{ .crown = .natural } }, null, .{ .tree = .{ .crown = .weeping } } }) |x, want| {
        _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = pixels(view, x, box.y + 10) }, size, 0, area);
        try std.testing.expectEqual(want, e.map.at(tree).?.style);
    }
}

test "every palette group tab fits the rail above the first palette row" {
    for (std.enums.values(Group)) |g| {
        const tab = groupTab(g);
        try std.testing.expect(tab.x >= rail_x and tab.x + tab.width <= rail_x + rail_w + 0.001);
        try std.testing.expect(tab.y + tab.height <= palette_top);
    }
}

fn extrasFor(e: *const editor.Editor) []const editor.Action {
    return editor.extras(&(e.firstPlacement() orelse return &.{}));
}

fn gaugeValue(e: *const editor.Editor, water: *const wardrobe.WaterLook, gauge: Gauge) f32 {
    return switch (gauge) {
        .setting => |s| switch (s) {
            .floor => |d| d.in(&Dimension.Floor.of(e)).*,
            .sky => |c| c.value(&e.map.skybox).*,
            .level => @floatFromInt(e.brush.level),
            .brush => e.brush.radius,
            .water => |c| c.channel(water).*,
        },
        .field => |f| f.get(e.placementOf(e.lead() orelse return 0) orelse return 0),
    };
}

fn setGauge(e: *editor.Editor, draft: *wardrobe.Looks, gauge: Gauge, value: f32) void {
    switch (gauge) {
        .setting => |s| {
            const clamped = s.range().clamp(value);
            switch (s) {
                .floor => |d| {
                    var size = Dimension.Floor.of(e);
                    d.in(&size).* = value;
                    e.setFloor(size.w, size.d);
                },
                .level => e.brush.level = @intFromFloat(clamped),
                .sky => |c| {
                    var sky = e.map.skybox;
                    c.value(&sky).* = clamped;
                    e.setSkybox(sky);
                },
                .brush => e.brush.radius = clamped,
                .water => |c| c.channel(&draft.water).* = clamped,
            }
        },
        .field => |f| e.setField(f, value),
    }
}

const NameEntry = enum { filename, identifier, title };

const backspaceName = ui.backspaceName;

fn editName(value: *world.Name, in: editor_input.Input, entry: NameEntry) void {
    if (in.backspace and entry != .filename) backspaceName(value);
    const typed = in.typed.constSlice();
    if (entry != .title) {
        for (typed) |c| {
            if (!world.validMapNameByte(c)) continue;
            value.append(if (entry == .filename) std.ascii.toLower(c) else c) catch break;
        }
        if (in.backspace and entry == .filename) backspaceName(value);
        return;
    }
    var chars = (std.unicode.Utf8View.init(typed) catch return).iterator();
    while (chars.nextCodepointSlice()) |bytes| {
        const point = std.unicode.utf8Decode(bytes) catch unreachable;
        if (!world.printable(point)) continue;
        value.appendSlice(bytes) catch break;
    }
}

const modified_title_mark = "  *";
const MapTitleText = [world.name_capacity + modified_title_mark.len + hud.fit_room]u8;

const fitName = ui.fitName;

fn shownMapTitle(font: rl.Font, buffer: *MapTitleText, name: []const u8, dirty: bool) [:0]const u8 {
    const suffix = if (dirty) modified_title_mark else "";
    const width = map_title_button.width - ui.field_reserve - hud.width(font, suffix, Size.body, 0);
    const title = fitName(font, buffer, name, width, Size.body);
    @memcpy(buffer[title.len..][0..suffix.len], suffix);
    const end = title.len + suffix.len;
    buffer[end] = 0;
    return buffer[0..end :0];
}

const prompt_w: f32 = 500;
const prompt_h: f32 = 340;

const prompt_inset: f32 = 20;

fn promptRow(box: rl.Rectangle, y: f32, h: f32) rl.Rectangle {
    return rl.Rectangle.init(box.x + prompt_inset, y, box.width - 2 * prompt_inset, h);
}

fn promptTitle(font: rl.Font, box: rl.Rectangle, title: [:0]const u8) void {
    text(font, title, box.x + prompt_inset, box.y + 18, Size.title, pen);
}

fn promptBox(view: hud.View) rl.Rectangle {
    return rl.Rectangle.init(view.w / 2 - prompt_w / 2, view.h / 2 - prompt_h / 2, prompt_w, prompt_h);
}

fn promptButton(box: rl.Rectangle, i: usize, count: usize) rl.Rectangle {
    return ui.cell(promptRow(box, box.y + box.height - 56, ui.large_button_height), 10, count, i);
}

fn promptTrack(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.stack(rl.Rectangle.init(box.x + 30, box.y + 177, box.width - 60, 10), 54, i);
}

fn listRow(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.stack(promptRow(box, box.y + 56, 25), 28, i);
}

fn itemButton(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.cell(listRow(box, i / 2), 8, 2, i % 2);
}

fn lootStep(row: rl.Rectangle, plus: bool) rl.Rectangle {
    return .init(row.x + row.width - (if (plus) @as(f32, 24) else 70), row.y, 24, row.height);
}

fn renameFileButton(box: rl.Rectangle) rl.Rectangle {
    return promptRow(box, box.y + 158, ui.large_button_height);
}

const menu_row_w: f32 = 246;
const menu_row_h: f32 = 36;

fn menuRow(view: hud.View, m: editor.Menu, i: usize) rl.Rectangle {
    return menuCell(view, m.screen, m.actions.len, i);
}

fn menuCell(view: hud.View, screen: rl.Vector2, count: usize, i: usize) rl.Rectangle {
    const at = view.toView(screen);
    const rows: f32 = @floatFromInt(count);
    const x = std.math.clamp(at.x, 0, view.w - menu_row_w);
    const y = std.math.clamp(at.y, 0, ui.commandBar(view).y - rows * menu_row_h);
    return ui.stack(rl.Rectangle.init(x, y, menu_row_w, menu_row_h), menu_row_h, i);
}

test "editor tooltip uses the clamped context row and skips self-explanatory actions" {
    const size = @import("menu.zig").min_window;
    const view = ui.view(size);
    var menu = editor.Menu{ .screen = size, .at = null };
    menu.actions.appendSliceAssumeCapacity(&.{ .focus, .objects_only });
    const panel = Panel{ .prompt = .{ .menu = menu } };
    const last = menuRow(view, menu, menu.actions.len - 1);
    try std.testing.expect(last.y + last.height <= ui.commandBar(view).y);
    var hover = Hover{ .pointer = view.toView(inside(view, menuRow(view, menu, 0))) };
    panel.menuTip(view, &hover);
    try std.testing.expect(hover.message.len == 0);
    hover.pointer = view.toView(inside(view, menuRow(view, menu, 1)));
    panel.menuTip(view, &hover);
    try std.testing.expectEqualStrings(actionTip(.objects_only).?, hover.message.constSlice());
}

test "hover lists the current contents of a pickup or chest without selecting it" {
    var map = world.World{};
    defer map.deinit();
    const view = ui.view(hud.View.reference);
    var hover = Hover{ .pointer = .init(view.w / 2, view.h / 2) };
    const pickup = try map.add(.{ .kind = .cracked_fragment, .x = 0, .z = 0 });
    Panel.placementTip(view, &map, pickup, &hover);
    try std.testing.expectEqualStrings("Pickup\nCracked Fragment   1", hover.message.constSlice());
    const chest = try map.add(.{ .kind = .chest, .x = 2, .z = 0, .loot = .{ .counts = .{ .arrows = 12, .cracked_fragment = 3 } } });
    Panel.placementTip(view, &map, chest, &hover);
    try std.testing.expectEqualStrings("Chest\nCracked Fragment   3\nArrows   12", hover.message.constSlice());
    for (world.Loot.items) |item| map.get(chest).?.loot.set(item, 255);
    Panel.placementTip(view, &map, chest, &hover);
    try std.testing.expectEqual(world.Loot.items.len, std.mem.count(u8, hover.message.constSlice(), "   255"));
}

test "foe tooltip shows placement overrides and species defaults without selecting" {
    const tuning = @import("foe.zig").tuning;
    var map = world.World{};
    defer map.deinit();
    const view = ui.view(hud.View.reference);
    var hover = Hover{ .pointer = .init(view.w / 2, view.h / 2) };
    const pib = try map.add(.{ .kind = .pib, .x = 0, .z = 0, .ai = .idle, .spawn_time = .night });
    Panel.placementTip(view, &map, pib, &hover);
    try std.testing.expectEqualStrings(comptime std.fmt.comptimePrint("Pib   {d} HP\nAI   Idle\nSpawn time   Night", .{tuning(.pib).hp}), hover.message.constSlice());
    const toad = try map.add(.{ .kind = .great_twinned_toad, .x = 5, .z = 0 });
    Panel.placementTip(view, &map, toad, &hover);
    try std.testing.expectEqualStrings(comptime std.fmt.comptimePrint("Amphis, Great Twinned Toad   {d} HP\nAI   Idle neutral\nSpawn time   Any time", .{tuning(.great_twinned_toad).hp}), hover.message.constSlice());
}

test "editor tooltip distinguishes placement rules and spawn schedules" {
    for (foe_entries) |entry| try std.testing.expect(entry.tip() != null);
    for (water_controls) |water| {
        const gauge = Gauge{ .setting = .{ .water = water } };
        try std.testing.expect(gauge.tip(null) != null);
    }
    const spawn = Gauge{ .field = .spawn_time };
    try std.testing.expect(!std.mem.eql(u8, spawn.tip(.fireflies).?, spawn.tip(.pib).?));
    try std.testing.expect(Entry.place(.grass).tip() == null);
}

fn drawMenu(actions: anytype, screen: rl.Vector2, font: rl.Font, view: hud.View) void {
    for (actions, 0..) |action, i| {
        const row = menuCell(view, screen, actions.len, i);
        ui.labeledTile(font, row, action.label(), 10, ui.menu_row, Size.body);
    }
    const first = menuCell(view, screen, actions.len, 0);
    rl.drawRectangleLinesEx(rl.Rectangle.init(first.x, first.y, menu_row_w, menu_row_h * @as(f32, @floatFromInt(actions.len))), 1, pen);
}

fn drawPrompt(pr: Prompt, e: *const editor.Editor, font: rl.Font, view: hud.View, pad: bool) void {
    if (pr == .menu or pr == .favorite_menu) {
        var row = hud.CommandRow{ .pad = false };
        row.action(left, "Select");
        row.add(esc ++ " Close");
        drawCommands(&row, view);
        if (pr == .menu) return drawMenu(pr.menu.actions.constSlice(), pr.menu.screen, font, view);
        return drawMenu(FavoriteAction.all, pr.favorite_menu.screen, font, view);
    }
    ui.dim(view);
    const box = promptBox(view);
    ui.surfacePanel(box);
    const c = PromptPaint{ .e = e, .font = font, .view = view, .box = box, .pad = pad };
    if (pr == .unsaved or pr == .remove_favorite) promptCommands(view, null);
    switch (pr) {
        .unsaved => |destination| UnsavedPrompt.draw(destination, c),
        .leave => LeavePrompt.draw(c),
        .menu, .favorite_menu => unreachable,
        inline else => |*prompt| prompt.draw(c),
    }
}

fn promptCommands(view: hud.View, action: ?[:0]const u8) void {
    var row = hud.CommandRow{ .pad = false };
    row.action(left, "Choose");
    if (action) |label| row.bind(controls.bindings.confirm, label);
    row.action(esc, "Cancel");
    drawCommands(&row, view);
}

const identifier_hint = "Use letters, numbers, hyphens or underscores.";

fn drawName(font: rl.Font, row: rl.Rectangle, name: []const u8, buf: []u8, invalid: bool) void {
    ui.fieldFrame(row, if (invalid) .invalid else .typing, false);
    var shown = hud.copyText(buf, name);
    while (hud.width(font, shown, Size.value, 0) > row.width - 2 * ui.field_inset - 4 and shown.len > 0) {
        shown = shown[@import("calc.zig").charLen(shown[0])..];
    }
    const x = row.x + ui.field_inset;
    const y = ui.middleY(row, Size.value);
    text(font, shown, x, y, Size.value, pen);
    ui.caret(x + hud.width(font, shown, Size.value, 0), y, Size.value);
}

const open_footer_cells = 4;

fn openCancel(box: rl.Rectangle) rl.Rectangle {
    return promptButton(box, open_footer_cells - 1, open_footer_cells);
}

fn linkInput(box: rl.Rectangle, i: usize) rl.Rectangle {
    return ui.stack(promptRow(box, box.y + 91, ui.button_height), 76, i);
}

test "a Look key during another control's gesture leaves that gesture open to cancel" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(tree, false);
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.tree);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    try e.beginGesture();
    const serial = e.openGesture().?;
    e.map.get(tree).?.x = 3;
    e.touchGeometry(tree, .tree);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .pattern = true, .mouse_down = true }, .pointer = v2(0, 0) }, size, 0, area);
    try std.testing.expect(e.continuesGesture(serial));
    try std.testing.expect(e.map.at(tree).?.tailoring.of(look.slot).empty());
    try e.cancelGesture();
    try std.testing.expectEqual(@as(f32, 0), e.map.at(tree).?.x);
}

test "the map's Look tab edits the selection's own look, and its defaults button opens and leaves the viewer" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(tree, false);
    var panel = Panel{ .tab = .look };
    var look = editor_look.Look{};
    look.selectModel(.tree);
    look.selectSlot(.leaves);
    var draft = wardrobe.Looks{};
    const size = hud.View.reference;
    const view = ui.view(size);
    const release = controls.MenuInput{ .mouse_pressed = true, .mouse_released = true };
    const red = editor_look.sliderTrack(view, .red);
    _ = try panel.update(&e, &look, &draft, .{ .menu = release, .pointer = pixels(view, red.x + red.width, red.y) }, size, 0, area);
    try std.testing.expectEqual(wardrobe.Looks{}, draft);
    const own = e.map.at(tree).?.tailoring.of(.leaves);
    try std.testing.expect(own.set.count() == 1 and own.set.contains(.red) and own.values.red == 255);
    try std.testing.expect(e.gesture == null);

    const red_end = pixels(view, red.x + red.width, red.y);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = red_end }, size, 0, area);
    try std.testing.expect(look.dragging());
    e.deselect();
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_down = true }, .pointer = red_end }, size, 0, area);
    try std.testing.expect(!look.dragging() and e.gesture == null);
    e.select(tree, false);

    const b = editor_look.defaultsButton(view);
    try std.testing.expectEqual(Request.isolate, try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, b) }, size, 0, area));
    look.isolated = true;
    const green = editor_look.sliderTrack(view, .green);
    const green_end = pixels(view, green.x + green.width, green.y);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true, .mouse_down = true }, .pointer = green_end }, size, 0, area);
    try std.testing.expectEqual(@as(u8, 255), draft.leaves.green);
    try std.testing.expect(look.dragging());
    look.setIsolated(false);
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_down = true }, .pointer = green_end }, size, 0, area);
    try std.testing.expectEqual(own, e.map.at(tree).?.tailoring.of(.leaves));
    look.setIsolated(true);
    const object = clickAt(view, tabButton(view, .object)).mouse;
    _ = try panel.update(&e, &look, &draft, .{ .menu = release, .pointer = object }, size, 0, area);
    try std.testing.expect(panel.tab == .object and !look.isolated);
    try std.testing.expectEqual(tree, e.lead().?);
    panel.tab = .look;
    look.isolated = true;
    _ = try panel.update(&e, &look, &draft, .{ .menu = .{ .mouse_pressed = true }, .pointer = inside(view, b) }, size, 0, area);
    try std.testing.expect(!look.isolated);
    for ([_]wardrobe.Model{ .cracked_fragment, .chest, .crystal, .iron_gate, .fog_door, .cave, .ladder, .crystalline_bud }) |model| {
        look.selectModel(model);
        const pointer = inside(view, b);
        try std.testing.expectEqual(Request.isolate, try panel.update(&e, &look, &draft, .{ .menu = release, .pointer = pointer }, size, 0, area));
        look.isolated = true;
        try std.testing.expectEqual(Request.none, try panel.update(&e, &look, &draft, .{ .menu = release, .pointer = pointer }, size, 0, area));
        try std.testing.expect(!look.isolated);
    }
}
