const map_items = @import("map_items.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const prompts = @import("prompt_text.zig");
const enum_fields = @import("enum_fields.zig");
const editor_fields = @import("editor_fields.zig");
const Icon = prompts.Icon;
const arena = @import("arena.zig");
const std = @import("std");
const text_format = @import("text_format.zig");
const foes = @import("foe_kind.zig");
const rl = @import("raylib");
const render_target = @import("render_target.zig");
const hud = @import("hud.zig");
const map_settings = @import("map_settings.zig");
const weather_plan = @import("weather_plan.zig");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const wardrobe = @import("wardrobe.zig");
const editor = @import("editor.zig");
const editor_tool = @import("editor_tool.zig");
const editor_box = @import("editor_box.zig");
const editor_wheel = @import("editor_wheel.zig");
const editor_input = @import("editor_input.zig");
const editor_look = @import("editor_look.zig");
const editor_weather = @import("editor_weather.zig");
const controls = @import("controls.zig");
const terrain = @import("terrain.zig");
const gen = @import("generation.zig");
const ui = @import("editor_ui.zig");
const tips = @import("editor_tip.zig");
const facts = @import("editor_facts.zig");
const item_facts = @import("item_facts.zig");
const Hover = tips.Hover;
const editor_links = @import("editor_links.zig");
const editor_prompt = @import("editor_prompt.zig");
const Kind = map_placement.Kind;
const Model = wardrobe.Model;
const Field = editor_fields.Field;
const Tuning = editor_weather.Tuning;
const WaterControl = wardrobe.WaterLook.Control;
const liquids = @import("liquids.zig");
const LiquidControl = liquids.Look.Control;
const v2 = rl.Vector2.init;
const gpa = std.heap.page_allocator;
const FavoriteAction = editor_prompt.FavoriteAction;
const FavoriteMenu = editor_prompt.FavoriteMenu;
const LeavePrompt = editor_prompt.LeavePrompt;
const LinkFields = editor_links.LinkFields;
const ListFocus = editor_links.ListFocus;
pub const Prompt = editor_prompt.Prompt;
const PromptInput = editor_prompt.PromptInput;
const UnsavedPrompt = editor_prompt.UnsavedPrompt;
const drawPrompt = editor_prompt.drawPrompt;
const placementLabel = editor_links.placementLabel;
const promptAnswer = editor_prompt.promptAnswer;
const prompt_text = editor_prompt.prompt_text;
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
pub const water_controls = std.enums.values(WaterControl);
pub const liquid_controls = std.enums.values(LiquidControl);

pub const Dimension = enum {
    w,
    d,

    pub fn label(d: Dimension) [:0]const u8 {
        return switch (d) {
            .w => "Floor width",
            .d => "Floor depth",
        };
    }

    pub fn range(_: Dimension) ui.Range {
        return .{ .lo = terrain_grid.min_floor, .hi = terrain_grid.max_floor, .step = 1 };
    }

    pub fn in(d: Dimension, size: anytype) @TypeOf(&size.w) {
        return enum_fields.at(size, d);
    }

    const Floor = struct {
        w: f32,
        d: f32,

        fn of(e: *const editor.Editor) Floor {
            return .{ .w = e.map.floor_w, .d = e.map.floor_d };
        }
    };
};

const MapOption = enum {
    climate,
    weather,
    night_weather,
    cycle,
    start_hour,
    fixed_hour,
    day_minutes,

    fn label(o: MapOption) [:0]const u8 {
        return switch (o) {
            .climate => "Climate",
            .weather => Field.weather.label(.location),
            .night_weather => Field.night_weather.label(.location),
            .cycle => "Day cycle",
            .start_hour => "Start time",
            .fixed_hour => "Fixed time",
            .day_minutes => "Day length (min)",
        };
    }

    fn range(o: MapOption) ui.Range {
        const minutes = map_settings.Options.minutes_range;
        return switch (o) {
            .climate => .{ .lo = 0, .hi = @floatFromInt(std.enums.values(map_settings.Climate).len - 1), .step = 1 },
            .weather => Field.weather.range(.location),
            .night_weather => Field.night_weather.range(.location),
            .cycle => .{ .lo = 0, .hi = @floatFromInt(std.enums.values(map_settings.Options.Cycle).len - 1), .step = 1 },
            .start_hour, .fixed_hour => .{ .lo = if (o == .start_hour) -1 else 0, .hi = 23, .step = 1 },
            .day_minutes => .{ .lo = minutes[0], .hi = minutes[1], .step = 0.5 },
        };
    }

    fn value(o: MapOption, e: *const editor.Editor) f32 {
        const opts = e.map.options;
        return switch (o) {
            .climate => @floatFromInt(@intFromEnum(e.map.climate)),
            inline .weather, .night_weather, .cycle => |tag| @floatFromInt(@intFromEnum(@field(opts, @tagName(tag)))),
            .start_hour => if (opts.hour) |h| @floatFromInt(h) else -1,
            .fixed_hour => @floatFromInt(opts.hour orelse map_settings.Options.fixed_default_hour),
            .day_minutes => opts.day_minutes,
        };
    }

    fn set(o: MapOption, e: *editor.Editor, v: f32) void {
        var h = e.header();
        switch (o) {
            .climate => h.climate = @enumFromInt(@as(u8, @intFromFloat(v))),
            inline .weather, .night_weather, .cycle => |tag| @field(h.options, @tagName(tag)) = @enumFromInt(@as(u8, @intFromFloat(v))),
            .start_hour, .fixed_hour => h.options.hour = if (v < 0) null else @intFromFloat(v),
            .day_minutes => h.options.day_minutes = v,
        }
        e.applyHeader(h);
    }

    fn valueText(o: MapOption, e: *const editor.Editor, buf: *ui.ValueBuffer) [:0]const u8 {
        const opts = e.map.options;
        return switch (o) {
            .climate => ui.tagTitle(e.map.climate),
            inline .weather, .night_weather => |tag| blk: {
                const weather = @field(opts, @tagName(tag));
                break :blk if (weather == .map) "Use climate" else weather.label();
            },
            .cycle => ui.tagTitle(opts.cycle),
            .start_hour, .fixed_hour => if (o == .start_hour and opts.hour == null)
                "Default"
            else
                @import("hud_dial.zig").ClockText.print(buf, .{ opts.hour orelse map_settings.Options.fixed_default_hour, 0 }),
            .day_minutes => ui.valueText(buf, o.range().step, opts.day_minutes),
        };
    }
};

const Setting = union(enum) {
    floor: Dimension,
    map_option: MapOption,
    sky: map_settings.Skybox.Channel,
    level,
    brush,
    water: WaterControl,
    liquid: struct { place: liquids.Place, control: LiquidControl },

    pub fn label(s: Setting) [:0]const u8 {
        return switch (s) {
            .floor => |d| d.label(),
            .map_option => |o| o.label(),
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
            .liquid => |l| ui.tagTitle(l.control),
        };
    }

    pub fn range(s: Setting) ui.Range {
        return switch (s) {
            .floor => |d| d.range(),
            .map_option => |o| o.range(),
            .sky => |c| .{ .lo = c.limits()[0], .hi = c.limits()[1], .step = if (c == .height) 0.25 else 1 },
            .level => .{ .lo = terrain.min_level, .hi = terrain.max_level, .step = 1 },
            .brush => .{ .lo = terrain.cell / 2, .hi = 24, .step = terrain.cell / 2 },
            .water => |c| shared(c.range()),
            .liquid => |l| shared(l.place.range(l.control)),
        };
    }

    fn shared(r: liquids.Range) ui.Range {
        return .{ .lo = r.lo, .hi = r.hi, .step = r.step };
    }
};

pub const Gauge = union(enum) {
    field: Field,
    setting: Setting,
    tuning: Tuning,

    pub fn label(g: Gauge, kind: ?map_placement.Kind) [:0]const u8 {
        return switch (g) {
            .field => |f| f.label(kind),
            .setting => |s| s.label(),
            .tuning => |t| t.label(),
        };
    }

    pub fn range(g: Gauge, kind: ?map_placement.Kind) ui.Range {
        return switch (g) {
            .field => |f| f.range(kind),
            .setting => |s| s.range(),
            .tuning => |t| t.range(),
        };
    }

    pub fn index(g: Gauge, gauges: []const Gauge) ?usize {
        for (gauges, 0..) |other, i| if (std.meta.eql(g, other)) return i;
        return null;
    }

    fn editsLooks(g: Gauge) bool {
        return g == .setting and (g.setting == .water or g.setting == .liquid);
    }

    fn beginGesture(g: Gauge, e: *editor.Editor) !void {
        if (!g.editsLooks()) try e.beginGesture();
    }

    fn endGesture(g: Gauge, e: *editor.Editor) !void {
        if (!g.editsLooks()) try e.endGesture();
    }

    pub fn tip(g: Gauge, kind: ?Kind) ?[]const u8 {
        return switch (g) {
            .tuning => |t| t.tip(),
            .setting => |s| switch (s) {
                .floor => "Resize around the map center. Keep all objects, area borders and the hero start inside.",
                .map_option => |o| switch (o) {
                    .climate => "Showers and Light fog change over time. Caves stay dark and dry. The Auto skybox follows the climate.",
                    .weather, .night_weather => "Open Weather settings to preview it. A location with its own weather takes priority.",
                    .cycle => "Fix the time on this map or follow the shared clock.",
                    .start_hour => "Start a new game or playtest at this hour. Travel and saved games keep their time.",
                    .fixed_hour => "Hold this hour on the map. Time keeps passing elsewhere.",
                    .day_minutes => "Real minutes for a full day and night on the shared clock.",
                },
                .sky => |c| switch (c) {
                    .red, .green, .blue => "Tint this map’s skybox and its reflection. Set each color to 100% for the original colors.",
                    .height => "Height above the highest terrace.",
                    .stalactites => "How often clusters hang from the ceiling. Set to zero for bare rock.",
                    .clouds => "Adjust the clouds without changing the weather.",
                    .stars => "Adjust the stars at night.",
                },
                .level => "Paint this height across the stroke. Cutting a pond rim can drain the pond.",
                .brush => "Distance from the center of the brush to its edge. The same size carries over to other brush tools.",
                .water => |control| switch (control) {
                    .reflection => "How strongly scenery appears in the surface. Set to zero to turn reflections off.",
                    .refraction => "How much the moving surface distorts the view underwater.",
                    .ripples => "Adjust surface movement in reflections and underwater views.",
                    .fade_height => "Scenery above this height over the waterline fades out of the reflection.",
                },
                .liquid => |l| switch (l.control) {
                    .opacity => "How much of the bed this liquid hides.",
                    .brightness => "Darken or brighten the liquid. 100% keeps the original color.",
                    .saturation => "Set to zero for gray. 100% keeps the original color.",
                    .hue => "Shift every color around the color wheel. Zero keeps the original color.",
                    .red, .green, .blue => "Tint the liquid. Set each color to 100% for the original color.",
                },
            },
            .field => |f| switch (f) {
                .yaw => if (kind == .iron_gate) "Turn the gate. The arrow marks the side that can open it." else "Turn around the vertical axis. Zero faces along positive Z.",
                .lean => "Tilt around the base. Lean direction sets which way it tips.",
                .lean_dir => "Choose the direction of the tilt. Set Lean above zero to see it.",
                .scale => if (kind == .fireflies) "Change how far the group roams from its center." else null,
                .lift => "Offset the object from where it rests on the terrain or water.",
                .seed => "Change the generated variation while keeping the position, angle and scale.",
                .w, .d => if (kind != null and kind.?.fullExtent()) "Measured from one edge to the other." else "Measured from the center to one edge. The full span is twice this value.",
                .top => if (kind == .fog_door) "Set how high the fog rises from the ground." else "Height above the base. Use Lift to move the whole structure up or down.",
                .missing => "Remove stones from one side of the arch. Mirror swaps the broken side.",
                .light_tint => "Choose the light color inside this outline. Raise the light level to see the tint.",
                .ricketiness => "Make the planks more uneven and increase the sway underfoot.",
                .brittle => "Count flashes from Mother Lantern that reach this boulder in her second phase. Set to Never to keep it intact.",
                .spawn_time => if (kind == .fireflies) "The group fades in and out at the edges of this time window." else if (kind == .dragonfly) "The dragonfly fades in and out at the edges of this time window." else "Timed units appear when the hero is far enough away. They stay after the window closes.",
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
const water_settings = blk: {
    var out: [water_controls.len]Setting = undefined;
    for (water_controls, &out) |control, *s| s.* = .{ .water = control };
    break :blk out;
};
const Gauges = std.BoundedArray(Gauge, @max(std.enums.values(Field).len, std.enums.values(map_settings.Skybox.Channel).len, floor_settings.len, ground_settings.len, cover_settings.len + water_controls.len + liquid_controls.len));

fn settings(list: []const Setting) Gauges {
    var out = Gauges{};
    for (list) |s| out.appendAssumeCapacity(.{ .setting = s });
    return out;
}

fn liquidName(kind: terrain.WaterKind) [:0]const u8 {
    return switch (kind) {
        .clear => "Water",
        .murkwater => "Murkwater",
        .fungal_soup => "Fungal soup",
        .lava => "Lava",
    };
}

fn armedLabel(armed: editor.Armed) ?[:0]const u8 {
    return switch (armed) {
        .kind => |kind| editor.kindLabel(kind),
        .cover => "Paint terrain",
        .start => "Hero start",
        .floor => "Floor dimensions",
        .map_options => "Map options",
        .skybox => "Skybox",
        .ground => "Sculpt height",
        .relief => "Smooth or rumple",
        .eraser => "Eraser",
        .water => |kind| liquidName(kind),
        .shallows => |kind| switch (kind) {
            inline else => |k| comptime liquidName(k) ++ " shallows",
        },
        .area_border => "Area borders",
        .none, .favorite => null,
    };
}

fn armedGroup(armed: editor.Armed, model: Model) Group {
    return switch (armed) {
        .kind => |kind| Model.of(kind).group(),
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
    title: ?[:0]const u8 = null,

    pub fn group(entry: Entry) Group {
        return armedGroup(entry.armed, entry.model);
    }

    fn heading(title: [:0]const u8, first: Model) Entry {
        return .{ .armed = .none, .model = first, .title = title };
    }

    fn tool(armed: editor.Armed) Entry {
        return .{ .armed = armed, .model = .floor, .indent = true };
    }

    pub fn headed(entry: Entry) bool {
        return entry.title != null;
    }

    pub fn lit(entry: Entry, armed: editor.Armed) bool {
        if (entry.armed == .cover) return armed == .cover;
        if (entry.armed == .relief) return armed == .relief;
        return entry.armed != .none and std.meta.eql(entry.armed, armed);
    }

    fn preview(entry: Entry) bool {
        return entry.model == .crystalline_bud;
    }

    fn text(entry: Entry) [:0]const u8 {
        return entry.title orelse armedLabel(entry.armed) orelse entry.model.name();
    }

    pub fn tip(entry: Entry) ?[]const u8 {
        return switch (entry.armed) {
            .none => switch (entry.model) {
                .crystalline_bud => "Edit the shared appearance of Crystalline Buds that grow when the hero dies.",
                else => null,
            },
            .start => "Move the starting point for this map. The arrow shows which way the hero will face.",
            .floor => "Resize the floor around its center. A smaller floor can drain ponds at the new edge.",
            .map_options => "Set the climate, day and night weather and clock for this map.",
            .skybox => "Choose the sky or cavern ceiling for this map. Preview it as it appears at a crystal.",
            .ground => "Paint a ground level. Cutting through the rim of a pond drains it.",
            .relief => "Level the surface for buildings, or give open ground swells and bumps. Movement stays the same.",
            .cover => "Paint a material and its edge style. Underwater strokes change the pond bed.",
            .eraser => "Clear paint, borders, shallows and loose scenery. Keep ground height, deep water, structures, units and interactive objects.",
            .water => |water| switch (water) {
                .clear => "Fill an enclosed basin, or change an existing pond to clear water at its current level.",
                .murkwater => "Fill a basin or convert a pond. Wading in murkwater builds up poison.",
                .fungal_soup => "Fill a basin or convert a pond. Fungal soup is thick and harmless.",
                .lava => "Fill an enclosed basin or convert a pond. Deep lava blocks movement.",
            },
            .shallows => |water| switch (water) {
                .clear => "Paint walkable water without a rim. Paint up to a drop to form a waterfall.",
                .murkwater => "Paint walkable water that builds up poison. It stays filled without a rim.",
                .fungal_soup => "Paint walkable soup. It is harmless and stays filled without a rim.",
                .lava => "Paint shallow lava. Wading in it drains health and builds up Burning.",
            },
            .area_border => "Click three corners to name an area. Start on a map edge to split the floor instead.",
            .favorite => null,
            .kind => |kind| switch (kind) {
                .pib => "A sword fighter that charges across open ground.",
                .slime => "Lunges, spreads poison and can split into smaller slimes.",
                .regal_slime => "Heals itself and nearby slimes. Teleports away when pressed.",
                .bloat => "Floats above the ground and leaves clouds of poisonous gas.",
                .sporeling => "Hops and lands in a cloud of confusing spores.",
                .skeleton_warrior => "Carries a double axe and a battered shield.",
                .fire_imp => "Slashes with its claws, breathes fire and throws bouncing fireballs.",
                .fungal_devourer => "Headbutts, charges and slashes with its claws.",
                .split_morel => "Ambles away from the hero, screeches and grows exploding mushrooms.",
                .corruptor => "Stays rooted and releases rings of poisonous gas.",
                .fungal_warden => "A boss with a long stride. Link fog doors to him with Set boss.",
                .fungal_oaf => "Big and slow, with a one-sided oyster cap.",
                .fungal_ravager => "Small and quick, with a trumpet-shaped chanterelle cap.",
                .fungal_shambler => "Lobs exploding spores and flails up close. Its corpse curls up, then blows up.",
                .bandit_lord => "A field boss who swings a two-handed sword overhead. One blow splits the ground ahead of him.",
                .bandit_cutthroat => "Fast and fragile. Chains cuts from two daggers and darts in.",
                .bandit_crossbowman => "Keeps away and shoots a crossbow. Reloads between shots.",
                .quayside_scavenger => "Hops and flies over gaps. Pecks, sweeps its bill and swallows the hero whole.",
                .mimic => "Hides in a chest. Hops, slaps, bites and grabs when opened.",
                .golem => "A heavy melee fighter with wide sweeps and a rushing punch.",
                .spine_spitter => "Fires spines at range and leaves a trail of mucus.",
                .twinned_centipede => "Burrows and erupts from the ground. Its bites can cause bleeding.",
                .mother_lantern => "A boss that calls larvae. Link fog doors to her with Set boss.",
                .larva => "A small attacker that leaps forward to bite.",
                .great_twinned_toad => "A field boss that stays calm until struck. Preview poses in the Object tab.",
                .fish => "Place in water. Fish stay on their own water level, even beside a waterfall.",
                .jellyfish => "Place one in deep water. It drifts near its spot and stays on its own water level.",
                .fireflies => "Place a roaming group. Scale sets its range and Lift sets its height.",
                .dragonfly => "Place on cattails to rest it on a seed head. It darts around its perch and hides from rain.",
                .rope_bridge, .wood_bridge => "Rest both ends on land. A red outline means the span is too steep, blocked or missing a landing.",
                .trunk_bridge, .snag_bridge => "Place the bridge where it will land. Choose Fell from this end to set the starting bank.",
                .drawbridge => "Place the deck where it will land. Choose Fell from this end to set the bank with the chains.",
                .fungal_snag => "The trunk blocks movement. Set how far the fungus has climbed in Generator.",
                .boulder => "Use Drop on location for a cave-in, or set how many flashes can break the boulder.",
                .broadcap, .bellcap, .tablecap => "The main stem blocks movement. Shape the cap, stem and gills in Generator.",
                .luido => "A pib merchant. Shape his coat, hat and face in Generator.",
                .wunda => "A witch. The fire on her staff lights the ground around her.",
                .wolf => "A wolf that pulls the wagon. Place it ahead of the shafts, facing the same way.",
                .wagon => "Blocks movement and sight. Its lantern lights the ground.",
                .tent => "Blocks movement and sight. Change the ropes, door and canvas in Generator.",
                .campfire => "Lights the ground. The ring of stones blocks movement.",
                .smoldering_campfire => "Embers smoke among charred logs. The stones block movement.",
                .lantern_post => "Lights the ground. The post blocks movement.",
                .small_snag => "The broken trunk blocks movement. Shape it in Generator.",
                .large_tombstone => "Blocks movement. Choose a slab or a cross in Generator.",
                .small_tombstone => "Blocks movement. Shape it in Generator.",
                .crumbled_tombstone => "The stump and fallen top block movement.",
                .broken_wagon => "Tipped onto its side with a wheel lost. The bed blocks movement.",
                .candles => "Lights the ground. The hero can pass through. Use Lift to set them on a table or stone.",
                .melting_candles => "Lights the ground. The hero can pass through. Use Lift to set them on a table or stone.",
                .candelabra => "Lights the ground. The stand blocks movement.",
                .ritual_stand => "Lights the ground. The table blocks movement. Set its cups, candles, papers and herbs in Generator.",
                .weapon_rack => "Blocks movement until broken. Choose the weapons and shield in Generator.",
                .goods_table => "Blocks movement until broken. Choose the goods and cloth in Generator.",
                .log_seat => "Blocks movement. Shape it in Generator.",
                .sack => "Blocks movement until torn open. Shape it in Generator.",
                .hook_pole => "A hookshot catches its ring and pulls the hero across. The post blocks movement.",
                .huddled_corpse, .lying_corpse => "Blocks movement. Place pickups separately.",
                .pointing_corpse => "Blocks movement. Turn it to aim the hand. Place pickups separately.",
                .huddled_skeleton, .lying_skeleton => "Blocks movement until the bones scatter. Place pickups separately.",
                .pointing_skeleton => "Blocks movement until the bones scatter. Turn it to aim the hand.",
                .bedroll => "Lay it flat or roll it up in Generator. It allows passage.",
                .brazier, .standing_torch => "Lights the ground. Use Put out fire to start it cold for a burning arrow to light.",
                .frost_bowl => "Arrows that pass over the ice turn cold and put out fires.",
                .explosive_barrel => "Fire sets it off. The blast hurts everyone near it and sets off other explosive barrels.",
                .ricochet_stone => "Turn it to aim the bounce. Arrows glance off both broad faces.",
                .crate, .barrel => "Blocks movement until broken. Find the floating version in Decor.",
                .plank => "Breaks on impact. The hero can walk over it.",
                .floating_plank, .floating_crate, .floating_barrel => "Place on water. The hero can pass through floating debris.",
                .stalagmite => "Place a tapering stone spire. Its base blocks movement.",
                .rock_shelf => "Place solid rock. Change the seed to vary the formation.",
                .basalt_columns, .basalt_column, .basalt_row, .basalt_trio => "Basalt pieces lock together at matching turns and scales. The seed varies the heights.",
                .basalt_stubs => "Low basalt that blocks movement. It locks together with the taller pieces.",
                .crystal_spire, .crystal_crown => "Solid crystals that block movement and sight. The seed varies the layout and color.",
                .crystal_cluster, .crystal_ridge => "Solid crystals that block movement. The seed varies the layout and color.",
                .crystal_growth => "Place a decorative crystal cluster. It allows passage. Find solid crystals in Props.",
                .floor_crystals => "Set a shallow vein of crystals into the floor.",
                .wall_crystals => "Place at a cliff foot, wall or pier. Adjust Lift to move the crystals up or down.",
                .wall_torch => "Mount on a wall or pier. The torch turns to face away from the surface.",
                .ladder => "Joins a cliff foot to its top at any height. Use Raise ladder for an iron ladder that starts folded at the top.",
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

    pub fn nested(kind: Kind) Entry {
        return .{ .armed = .{ .kind = kind }, .model = Model.of(kind), .indent = true };
    }
};

pub fn actionTip(action: editor.Action) ?[]const u8 {
    return switch (action) {
        .duplicate => "Make copies with fresh variations. Copy and paste to keep the original settings.",
        .reroll => "Roll a new seed and vary the angle, lean and size where supported.",
        .new_seed => "Change the generated variation without changing the angle, lean or size.",
        .raise_ladder => "Fold an iron ladder at the cliff top. The hero must drop it from above before anyone can climb it.",
        .lower_ladder => "Start with the ladder in place so the hero can climb from either end.",
        .mirror => "Flip the stonework from side to side while keeping its position and angle.",
        .paint => "Apply the current brush height here.",
        .flatten => "Return the ground under the brush to level zero.",
        .put_out_fire => "Start this fire cold. Flame lights it during play, and resting puts it out again.",
        .light_fire => "Start this fire burning. Cold puts it out during play, and resting lights it again.",
        .add_door_vines => "Block this entrance until the vines are cut.",
        .remove_door_vines => "Allow travel through this entrance without cutting vines.",
        .fill => "Fill connected ground up to the next water level. The rim must hold water on every side.",
        .drain => "Drain the connected pond. Floating debris settles on the bed.",
        .start_here => "Move the saved hero start to this spot.",
        .play_here => "Test the draft from this spot with a separate character. The hero start stays put.",
        .fell_here => "The bridge starts upright on this bank and falls toward the other end.",
        .reverse_gate => "Move the latch and opening side to the opposite face.",
        .set_boss => "Crossing seals every door linked to this boss until the boss dies. Unlinked doors never seal.",
        .name_crystal => "Show this name at rest and in the save slot. Leave it blank to use Crystal.",
        .name_door => "Other doors can lead to this name. Clearing it removes incoming links.",
        .link_door => "Choose a map and a named arrival door or the hero start. Apply to keep the link.",
        .name_location => "Give scripts and falling boulders a name to refer to.",
        .drop_on_location => "Link boulders to a named location. They fall on entry unless a trigger controls the fall.",
        .set_item, .set_contents => "Combine different items, set their quantities and write a note, all in one bundle.",
        .add_favorite => "Save a reusable copy now, separate from map undo. Names and destination links stay with the original.",
        .objects_only => "Remove terrain cells from the selection. The ground itself stays unchanged.",
        else => null,
    };
}

const Cover = terrain.Cover;

pub fn shapeButton(view: hud.View, shape: editor.Brush.Shape, gauges: usize) rl.Rectangle {
    const row = extraButton(view, 0, gauges);
    return ui.cell(row, 3, std.enums.values(editor.Brush.Shape).len, @intFromEnum(shape));
}

const paint_columns = 2;
const paint_row_pitch = 38;
const cover_grid_y = gauges_y + 141;
const section_gap = 33;
const cover_rows = ui.gridRows(std.enums.values(Cover).len, paint_columns);
const border_grid_y = cover_grid_y + (cover_rows + 2) * paint_row_pitch;
const borders = terrain.Border.paintable;

fn paintButton(view: hud.View, top: f32, i: usize) rl.Rectangle {
    return ui.gridCell(ui.inspectorRow(view, top, ui.button_height), paint_row_pitch, 4, paint_columns, i);
}

pub fn coverButton(view: hud.View, cover: Cover) rl.Rectangle {
    const index: usize = @intCast(@intFromEnum(cover));
    var box = paintButton(view, cover_grid_y, index);
    if (index % paint_columns == 0 and index + 1 == std.enums.values(Cover).len) box.width = ui.inspector_w;
    return box;
}

pub fn reliefButton(view: hud.View, relief: terrain.Relief) rl.Rectangle {
    return paintButton(view, cover_grid_y, @intCast(@intFromEnum(relief)));
}

pub fn previewTileButton(view: hud.View) rl.Rectangle {
    return ui.inspectorRow(view, cover_grid_y + cover_rows * paint_row_pitch, ui.button_height);
}

pub fn borderButton(view: hud.View, i: usize) rl.Rectangle {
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

pub const foe_entries = entries: {
    var entries: [foes.placeable.len]Entry = undefined;
    for (foes.placeable, 0..) |kind, i| {
        const entry = Entry.nested(@field(Kind, @tagName(kind)));
        if (entry.group() != .units) @compileError("missing Units model for " ++ @tagName(kind));
        entries[i] = entry;
    }
    break :entries entries;
};

const water_entries = entries: {
    const kinds = [std.enums.values(terrain.WaterKind).len]terrain.WaterKind{ .clear, .murkwater, .fungal_soup, .lava };
    var deep: [kinds.len]Entry = undefined;
    var shallow: [kinds.len]Entry = undefined;
    for (kinds, 0..) |kind, i| {
        deep[i] = .tool(.{ .water = kind });
        shallow[i] = .tool(.{ .shallows = kind });
    }
    break :entries deep ++ shallow;
};

pub const palette = [_]Entry{ .{ .armed = .start, .model = .hero }, .heading("Foes", .pib) } ++ foe_entries ++ [_]Entry{
    .heading("Wildlife", .bird),
    .nested(.bird),
    .nested(.fish),
    .nested(.jellyfish),
    .nested(.rat),
    .nested(.squirrel),
    .nested(.crab),
    .nested(.fireflies),
    .nested(.dragonfly),
    .heading("Travelers", .luido),
    .nested(.luido),
    .nested(.wunda),
    .nested(.wolf),
    .heading("Trees", .tree),
    .nested(.tree),
    .nested(.bush),
    .nested(.snag),
    .nested(.fungal_snag),
    .nested(.small_snag),
    .nested(.stump),
    .heading("Mushrooms", .broadcap),
    .nested(.broadcap),
    .nested(.bellcap),
    .nested(.tablecap),
    .heading("Rocks", .boulder),
    .nested(.boulder),
    .nested(.rock),
    .nested(.stalagmite),
    .nested(.rock_shelf),
    .heading("Basalt", .basalt_columns),
    .nested(.basalt_columns),
    .nested(.basalt_column),
    .nested(.basalt_row),
    .nested(.basalt_trio),
    .nested(.basalt_stubs),
    .heading("Crystals", .crystal_spire),
    .nested(.crystal_spire),
    .nested(.crystal_crown),
    .nested(.crystal_cluster),
    .nested(.crystal_ridge),
    .heading("Ruins", .arch),
    .nested(.arch),
    .nested(.pier),
    .nested(.wall),
    .heading("Camp", .wagon),
    .nested(.wagon),
    .nested(.tent),
    .nested(.campfire),
    .nested(.smoldering_campfire),
    .nested(.lantern_post),
    .nested(.log_seat),
    .heading("Remains", .huddled_corpse),
    .nested(.huddled_corpse),
    .nested(.lying_corpse),
    .nested(.pointing_corpse),
    .heading("Graves", .large_tombstone),
    .nested(.large_tombstone),
    .nested(.small_tombstone),
    .nested(.crumbled_tombstone),
    .heading("Ritual", .ritual_stand),
    .nested(.ritual_stand),
    .nested(.candelabra),
    .heading("Debris", .shipwreck),
    .nested(.shipwreck),
    .nested(.broken_wagon),
    .heading("Plants", .grass),
    .nested(.grass),
    .nested(.tall_grass),
    .nested(.cattails),
    .nested(.flowers),
    .nested(.cliff_vines),
    .heading("Mushrooms", .mushroom_cluster),
    .nested(.mushroom_cluster),
    .nested(.puffballs),
    .heading("Rocks", .small_rocks),
    .nested(.small_rocks),
    .heading("Crystals", .crystal_growth),
    .nested(.crystal_growth),
    .nested(.floor_crystals),
    .nested(.wall_crystals),
    .heading("Camp", .bedroll),
    .nested(.bedroll),
    .heading("Candles", .candles),
    .nested(.candles),
    .nested(.melting_candles),
    .heading("Debris", .floating_plank),
    .nested(.floating_plank),
    .nested(.floating_crate),
    .nested(.floating_barrel),
    .heading("Terrain", .floor),
    .tool(.{ .cover = .base }),
    .tool(.ground),
    .tool(.{ .relief = .smooth }),
    .nested(.ramp),
    .tool(.eraser),
    .heading("Water", .floor),
} ++ water_entries ++ [_]Entry{
    .heading("Map", .floor),
    .tool(.floor),
    .tool(.map_options),
    .tool(.skybox),
    .nested(.location),
    .tool(.area_border),
    .heading("Rest and loot", .crystal),
    .nested(.crystal),
    .{ .armed = .none, .model = .crystalline_bud, .indent = true },
    .nested(.chest),
    .nested(.cracked_fragment),
    .heading("Doors", .cave),
    .nested(.cave),
    .nested(.iron_gate),
    .nested(.fog_door),
    .heading("Crossings", .ladder),
    .nested(.ladder),
    .nested(.trunk_bridge),
    .nested(.snag_bridge),
    .nested(.rope_bridge),
    .nested(.wood_bridge),
    .nested(.drawbridge),
    .nested(.hook_pole),
    .heading("Fire and arrows", .brazier),
    .nested(.brazier),
    .nested(.standing_torch),
    .nested(.wall_torch),
    .nested(.frost_bowl),
    .nested(.ricochet_stone),
    .nested(.explosive_barrel),
    .heading("Breakables", .crate),
    .nested(.crate),
    .nested(.barrel),
    .nested(.plank),
    .nested(.sack),
    .nested(.weapon_rack),
    .nested(.goods_table),
    .nested(.huddled_skeleton),
    .nested(.lying_skeleton),
    .nested(.pointing_skeleton),
};

const Group = Model.Group;
pub const map_title_button = ui.railRow(ui.bar_height + 6 + ui.label_above, 32);
pub const game_view_button = ui.railRow(map_title_button.y + map_title_button.height + 3, 28);
const group_top = game_view_button.y + game_view_button.height + 2;
const palette_pitch = 31;
const group_columns = 2;
pub const favorites_tab = std.enums.values(Group).len;
const group_rows = ui.gridRows(favorites_tab + 1, group_columns);
const group_height = 24;
const group_pitch = group_height + ui.tab_gap;
pub const palette_top = group_top + group_rows * group_pitch + ui.tab_gap;

pub fn groupTab(g: Group) rl.Rectangle {
    return railTab(@intFromEnum(g));
}

pub fn railTab(i: usize) rl.Rectangle {
    return ui.gridCell(ui.railRow(group_top, group_height), group_pitch, ui.tab_gap, group_columns, i);
}

pub const PaletteLayout = struct {
    group: Group,
    bottom: f32,
    rows: usize,
    count: usize,
    first: usize = 0,

    const positions = blk: {
        @setEvalBranchQuota(10000);
        var counts = std.EnumArray(Group, usize).initFill(0);
        var entries: [palette.len]struct { group: Group, index: usize } = undefined;
        for (palette, &entries) |entry, *position| {
            const group = entry.group();
            position.* = .{ .group = group, .index = counts.get(group) };
            counts.getPtr(group).* += 1;
        }
        break :blk .{ .counts = counts, .entries = entries };
    };

    pub fn init(view: hud.View, group: Group, multi: bool) PaletteLayout {
        const bottom = if (multi) groupHeadingY(view) else fileButton(view, .new).y;
        return .{
            .group = group,
            .bottom = bottom,
            .rows = @intFromFloat((bottom - palette_top - 6) / palette_pitch),
            .count = positions.counts.get(group),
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

    pub fn row(layout: PaletteLayout, i: usize) ?rl.Rectangle {
        const position = positions.entries[i];
        if (position.group != layout.group) return null;
        const index = position.index;
        if (index < layout.first or index >= layout.first + layout.rows) return null;
        const indent: f32 = if (palette[i].indent) 15 else 0;
        var box = railItem(index - layout.first);
        if (layout.count <= layout.rows) box.width = rail_w;
        box.x += indent;
        box.width -= indent;
        return box;
    }
};

pub fn railItem(i: usize) rl.Rectangle {
    var row = ui.stack(railTrack(), palette_pitch, i);
    row.width -= ui.list_bar.width + ui.tab_gap;
    return row;
}

pub fn railTrack() rl.Rectangle {
    return ui.railRow(palette_top, palette_pitch - ui.tab_gap);
}

pub fn firstOf(group: Group) Entry {
    for (palette) |entry| if (entry.group() == group) return entry;
    unreachable;
}

const gauges_y = editor_look.object_heading_top + 44;
const file_gap = 10;

pub fn fileButton(view: hud.View, action: FileAction) rl.Rectangle {
    const h = ui.file_button_height;
    const row = ui.railRow(ui.footerY(view) - file_gap - h, h);
    const gap = 3;
    const last = 62;
    if (action == .save_as) return .init(row.x + row.width - last, row.y, last, h);
    const regular = comptime std.enums.values(FileAction).len - 1;
    comptime std.debug.assert(@intFromEnum(FileAction.save_as) == regular);
    return ui.cell(.init(row.x, row.y, row.width - last - gap, h), gap, regular, @intFromEnum(action));
}

pub const group_edits = std.enums.values(editor.Editor.GroupEdit);
const group_labels = std.EnumArray(editor.Editor.GroupEdit, [:0]const u8).init(.{
    .move_x = "Move X",
    .move_z = "Move Z",
    .rotate = "Rotate",
    .scale = "Scale",
});

const edit_gap = 8;
const edit_pitch = 25;
const edit_height = 24;

pub fn groupRow(view: hud.View, i: usize) rl.Rectangle {
    const last = @as(f32, @floatFromInt(group_edits.len - 1));
    const top = fileButton(view, .new).y - edit_gap - edit_height - edit_pitch * last;
    return ui.stack(ui.railRow(top, edit_height), edit_pitch, i);
}

pub fn groupHeadingY(view: hud.View) f32 {
    return groupRow(view, 0).y - 30;
}

fn groupTransforming(e: *const editor.Editor, look: *const editor_look.Look) bool {
    return !look.isolated and e.selection.items.len > 1;
}

const step_w = 33;
const step_gap = 4;

pub fn groupStep(row: rl.Rectangle, plus: bool) rl.Rectangle {
    const span = 2 * step_w + step_gap;
    return ui.cell(rl.Rectangle.init(row.x + row.width - span, row.y, span, row.height), step_gap, 2, @intFromBool(plus));
}

fn backButton(view: hud.View) rl.Rectangle {
    var row = ui.railRow(ui.footerY(view), ui.back_button_height);
    row.width = 64;
    return row;
}

pub fn playButton(view: hud.View) rl.Rectangle {
    const back = backButton(view);
    const inset = back.width + file_gap;
    var row = ui.railRow(back.y, back.height);
    row.x += inset;
    row.width -= inset;
    return row;
}

pub const Workspace = enum { map, script, portraits, sounds };

const bar_tab_inset = 4;
const bar_rule = 1;
const bar_tab = rl.Rectangle.init(rail_x, bar_tab_inset, 104, ui.bar_height - bar_rule - 2 * bar_tab_inset);

pub fn workspaceTab(w: Workspace) rl.Rectangle {
    var box = bar_tab;
    box.x += @as(f32, @floatFromInt(@intFromEnum(w))) * (box.width + ui.tab_gap);
    return box;
}

pub fn workspaceAt(mouse: rl.Vector2) ?Workspace {
    for (std.enums.values(Workspace)) |w| if (rl.checkCollisionPointRec(mouse, workspaceTab(w))) return w;
    return null;
}

fn drawBar(font: rl.Font, view: hud.View, active: Workspace) void {
    rl.drawRectangleRec(.init(0, 0, view.w, ui.bar_height), forest);
    rl.drawRectangleRec(.init(0, ui.bar_height - bar_rule, view.w, bar_rule), ui.rule);
    for (std.enums.values(Workspace)) |w| ui.toggleButton(font, workspaceTab(w), ui.tagTitle(w), w == active, Size.button);
}

pub fn barTips(hover: *Hover, scale: f32) void {
    for (std.enums.values(Workspace)) |w| {
        const box = workspaceTab(w);
        hover.offer(.init(box.x * scale, box.y * scale, box.width * scale, box.height * scale), switch (w) {
            .map => "Place objects, shape the ground and edit Looks.",
            .script => "Write dialogue, set flags and choose what happens when a trigger fires.",
            .portraits => "Set the angle, lighting, filter and expression of every portrait, and save versions for different lines.",
            .sounds => "Pick what happens in the game, then choose, record or edit its sound.",
        });
    }
}

pub const Tab = enum { object, look };

pub fn tabButton(view: hud.View, t: Tab) rl.Rectangle {
    return ui.tabStrip(view, ui.inspector_tabs_y, ui.tab_height, std.enums.values(Tab).len, @intFromEnum(t));
}

const liquid_hint = [2][:0]const u8{ "Liquid settings apply", "to every map." };

const Unselected = struct {
    heading: [:0]const u8 = "Nothing selected",
    settings: []const Setting = &.{},
    hint: [2][:0]const u8 = .{ "Pick a tool on the left or", "select an object on the map." },
};

fn unselected(armed: editor.Armed) Unselected {
    return switch (armed) {
        .floor => .{ .heading = "Floor", .settings = &floor_settings },
        .map_options => .{ .heading = "Map options" },
        .skybox => .{ .heading = "Skybox" },
        .ground => .{ .heading = "Ground", .settings = &ground_settings },
        .water => |kind| .{ .heading = armedLabel(armed).?, .settings = if (kind == .clear) &water_settings else &.{}, .hint = liquid_hint },
        .shallows => .{ .heading = armedLabel(armed).?, .settings = &cover_settings, .hint = liquid_hint },
        .relief => .{ .heading = armedLabel(armed).?, .settings = &cover_settings },
        .eraser => .{ .heading = "Eraser", .settings = &cover_settings, .hint = .{ "Erase textures, borders,", "shallows and scenery." } },
        .cover => .{ .heading = "Terrain brush", .settings = &cover_settings },
        .area_border => .{ .heading = armedLabel(armed).?, .hint = .{ "Click three corners", "to name an area." } },
        .kind => .{ .heading = armedLabel(armed).?, .hint = if (armed.drawsLocation())
            .{ "Click to add corners.", "Click the first to close." }
        else
            .{ "Click to place a copy.", esc ++ " Stop placing" } },
        .favorite => .{ .heading = "Favorite", .hint = .{ "Each copy keeps the", "saved settings." } },
        .start => .{ .heading = armedLabel(armed).?, .hint = .{ "Click to move the", "starting point." } },
        .none => .{},
    };
}

pub fn tunedLiquid(armed: editor.Armed) ?liquids.Place {
    return switch (armed) {
        .water => |kind| .{ .kind = kind, .depth = .deep },
        .shallows => |kind| .{ .kind = kind, .depth = .shallows },
        else => null,
    };
}

fn weatherGauge(comptime time: editor_weather.Time, on_map: bool) Gauge {
    const row = comptime switch (time) {
        .day => .weather,
        .night => .night_weather,
    };
    return if (on_map) .{ .setting = .{ .map_option = row } } else .{ .field = row };
}

fn weatherGauges(e: *const editor.Editor) Gauges {
    var out = Gauges{};
    const on_map = e.lead() == null;
    if (on_map) out.appendAssumeCapacity(.{ .setting = .{ .map_option = .climate } });
    var custom = false;
    inline for (comptime std.enums.values(editor_weather.Time)) |time| {
        out.appendAssumeCapacity(weatherGauge(time, on_map));
        const choice = editor_weather.choiceOf(e, time == .night);
        if (choice.weather.hasStrength()) out.appendAssumeCapacity(.{ .tuning = .{ .strength = time } });
        custom = custom or choice.weather == .custom;
    }
    if (custom) {
        for (std.enums.values(weather_plan.Spell)) |spell| out.appendAssumeCapacity(.{ .tuning = .{ .share = spell } });
        out.appendAssumeCapacity(.{ .tuning = .length });
    }
    return out;
}

pub fn gaugesFor(e: *const editor.Editor) Gauges {
    if (editor_weather.pageOpen(e)) return weatherGauges(e);
    const lead = e.lead() orelse {
        if (e.armed == .map_options) {
            var out = settings(&.{.{ .map_option = .climate }});
            if (e.map.climate != .cave) {
                inline for (comptime std.enums.values(editor_weather.Time)) |time| out.appendAssumeCapacity(weatherGauge(time, true));
            }
            out.appendAssumeCapacity(.{ .setting = .{ .map_option = .cycle } });
            out.appendAssumeCapacity(.{ .setting = .{ .map_option = if (e.map.options.cycle == .fixed) .fixed_hour else .start_hour } });
            out.appendAssumeCapacity(.{ .setting = .{ .map_option = .day_minutes } });
            return out;
        }
        if (e.armed == .skybox) {
            const covered = e.map.skybox.covered(e.map.climate == .cave);
            return settings(&.{ .{ .sky = .red }, .{ .sky = .green }, .{ .sky = .blue }, .{ .sky = if (covered) .height else .clouds }, .{ .sky = if (covered) .stalactites else .stars } });
        }
        var out = settings(unselected(e.armed).settings);
        if (tunedLiquid(e.armed)) |place| {
            for (liquid_controls) |control| out.appendAssumeCapacity(.{ .setting = .{ .liquid = .{ .place = place, .control = control } } });
        }
        return out;
    };
    var out = Gauges{};
    for (e.editable(lead)) |f| out.appendAssumeCapacity(.{ .field = f });
    return out;
}

const gauge_text = ui.RowText{ .label_x = 4, .label_size = Size.body, .value_inset = 6, .value_y = 1 };

pub fn gaugeRow(view: hud.View, i: usize) rl.Rectangle {
    return ui.stack(ui.inspectorRow(view, gauges_y, 50), 54, i);
}

pub fn gaugeTrack(view: hud.View, i: usize) rl.Rectangle {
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

pub fn extraButton(view: hud.View, i: usize, count: usize) rl.Rectangle {
    return ui.stack(ui.inspectorRow(view, gaugeRow(view, count).y + 6, ui.button_height), 40, i);
}

const liquid_chip = 34;

fn liquidRow(view: hud.View, place: liquids.Place, count: usize) rl.Rectangle {
    return extraButton(view, switch (place.depth) {
        .deep => 0,
        .shallows => 1,
    }, count);
}

pub fn liquidReset(view: hud.View, place: liquids.Place, count: usize) rl.Rectangle {
    const row = liquidRow(view, place, count);
    return .init(row.x + liquid_chip + 6, row.y, row.width - liquid_chip - 6, row.height);
}

pub fn liquidHintTop(view: hud.View, place: liquids.Place, count: usize) f32 {
    return liquidRow(view, place, count).y + 41;
}

pub fn lightPreviewRow(view: hud.View, count: usize) rl.Rectangle {
    return extraButton(view, 0, count);
}

pub fn weatherButton(view: hud.View, count: usize) rl.Rectangle {
    return extraButton(view, 1, count);
}

pub fn weatherBack(view: hud.View) rl.Rectangle {
    return editor_look.fightButton(view, true);
}

pub fn previewModeButton(view: hud.View, count: usize, mode: editor_weather.Preview.Mode) rl.Rectangle {
    return ui.cell(extraButton(view, 1, count), 5, std.enums.values(editor_weather.Preview.Mode).len, @intFromEnum(mode));
}

pub fn nextSpellButton(view: hud.View, count: usize) rl.Rectangle {
    return extraButton(view, 2, count);
}

fn updateWeatherPage(e: *editor.Editor, view: hud.View, count: usize, mouse: rl.Vector2) bool {
    if (!editor_weather.pageOpen(e)) {
        if (!editor_weather.offered(e) or !rl.checkCollisionPointRec(mouse, weatherButton(view, count))) return false;
        e.weather_page = true;
        return true;
    }
    if (rl.checkCollisionPointRec(mouse, weatherBack(view))) {
        e.weather_page = false;
        return true;
    }
    if (e.map.climate == .cave) return false;
    for (std.enums.values(editor_weather.Preview.Mode)) |mode| if (rl.checkCollisionPointRec(mouse, previewModeButton(view, count, mode))) {
        e.weather_preview.mode = mode;
        return true;
    };
    if (editor_weather.previewing(e) and e.weather_preview.cycles() and rl.checkCollisionPointRec(mouse, nextSpellButton(view, count))) {
        e.weather_preview.skip(e);
        return true;
    }
    return false;
}

fn drawWeatherPage(e: *const editor.Editor, font: rl.Font, view: hud.View, count: usize, hover: *Hover) void {
    const back = weatherBack(view);
    button(font, back, "Back", ui.secondary, Size.button);
    const x = inspectorX(view);
    if (e.map.climate == .cave) {
        ui.lines(font, .{ "Caves ignore weather.", "" }, x, extraButton(view, 0, count).y, Size.small, moss_ink);
        return;
    }
    const preview = &e.weather_preview;
    const on = editor_weather.previewing(e);
    const heading = extraButton(view, 0, count);
    ui.rowText(font, .init(heading.x, heading.y + 10, heading.width, heading.height), "Preview", if (on) preview.title() else "", gauge_text);
    for (std.enums.values(editor_weather.Preview.Mode)) |mode| {
        const box = previewModeButton(view, count, mode);
        ui.toggleButton(font, box, mode.label(), mode == preview.mode, Size.small);
        hover.offer(box, switch (mode) {
            .off => "Hide the weather while editing.",
            .day, .night => "Show this weather across the whole view. The map and playtest stay unchanged.",
        });
    }
    if (on and preview.cycles()) {
        const next = nextSpellButton(view, count);
        button(font, next, "Next spell", ui.rowColors(false), Size.body);
        hover.offer(next, "Skip ahead in the weather cycle.");
    }
}

pub fn dayNightButton(row: rl.Rectangle, night: bool) rl.Rectangle {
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

pub const SkyButton = enum {
    auto,
    open_sky,
    cavern,
    reset,

    pub fn box(choice: SkyButton, view: hud.View, count: usize) rl.Rectangle {
        return extraButton(view, @intFromEnum(choice), count);
    }

    fn mode(choice: SkyButton) ?map_settings.Skybox.Mode {
        return switch (choice) {
            .reset => null,
            inline else => |tag| @field(map_settings.Skybox.Mode, @tagName(tag)),
        };
    }
};

pub fn skyPreviewRow(view: hud.View, count: usize) rl.Rectangle {
    const buttons = std.enums.values(SkyButton);
    var row = buttons[buttons.len - 1].box(view, count);
    row.y += row.height + 8;
    return row;
}

fn lightTintTrack(track: rl.Rectangle, t: f32) void {
    const span = track.width / (map_placement.light_tints.len - 1);
    for (map_placement.light_tints, 0..) |tint, i| {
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

pub fn detailRow(view: hud.View, i: usize, fields: usize, extras: usize) rl.Rectangle {
    return ui.stack(ui.inspectorRow(view, extraButton(view, extras, fields).y + 30, 36), 39 + ui.label_above, i);
}

pub fn generatorChoice(view: hud.View, first: rl.Rectangle, count: usize, i: usize) rl.Rectangle {
    const room = view.h - first.y - 60;
    const pitch = @min(first.height + 3, @floor(room / @as(f32, @floatFromInt(count))));
    return ui.stack(ui.inspectorRow(view, first.y, pitch - 3), pitch, i);
}

const floor_settings = blk: {
    var out: [std.enums.values(Dimension).len]Setting = undefined;
    for (std.enums.values(Dimension), &out) |d, *s| s.* = .{ .floor = d };
    break :blk out;
};

pub const Destination = union(enum) {
    leave,
    quit,
    new,
    open,
    placement: editor_prompt.LootTarget,

    pub fn includesLooks(destination: Destination) bool {
        return destination == .leave or destination == .quit;
    }
};
pub const Save = struct {
    then: ?Destination = null,
    copy: ?Copy = null,

    pub const Copy = struct { name: map_names.Name, w: f32, d: f32 };
};
pub const MapRename = struct { before: map_names.Name, after: map_names.Name };
pub const Request = union(enum) { none, opened, renamed: MapRename, save: Save, save_as, leave, transition: Destination, discard: Destination, playtest, play_here: rl.Vector3, fight: foes.Kind, isolate, workspace: Workspace };

fn objectOpponent(e: *const editor.Editor) ?foes.Kind {
    if (e.selection.items.len > 1) return null;
    if (e.lead() != null) return (e.leadKind() orelse return null).spawnKind();
    return (e.armed.paletteKind() orelse return null).spawnKind();
}

pub const Panel = struct {
    paint_cover: Cover = .dirt,
    paint_relief: terrain.Relief = .smooth,
    tab: Tab = .object,
    favorites: bool = false,
    favorites_focus: ListFocus = .{},
    palette_focus: ListFocus = .{},
    palette_group: ?Group = null,
    gauge: ?struct { gauge: Gauge, press_x: f32, started: bool } = null,
    prompt: ?Prompt = null,
    typing: ?editor_prompt.NameEdit = null,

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

    pub fn adjustingLiquid(p: *const Panel) bool {
        return if (p.gauge) |g| g.gauge.editsLooks() else false;
    }

    pub fn askingToQuit(p: *const Panel) bool {
        const prompt = if (p.prompt) |*pr| pr else return false;
        return switch (prompt.*) {
            .unsaved => |destination| destination == .quit,
            .new => |*n| if (n.save_as) |save| save.then != null and save.then.? == .quit else false,
            else => false,
        };
    }

    pub fn closePrompt(p: *Panel) void {
        if (p.prompt) |*pr| switch (pr.*) {
            .open => |o| map_files.freeNames(gpa, o.names),
            .link => |*d| d.dropPicker(),
            .item => |*pick| pick.deinit(),
            .unsaved, .leave, .new, .title, .area, .rename_file, .menu, .favorite_name, .favorite_menu, .remove_favorite => {},
        };
        p.prompt = null;
        p.typing = null;
    }

    pub fn overUi(p: *const Panel, view: hud.View, mouse: rl.Vector2) bool {
        return p.prompt != null or p.gauge != null or p.palette_focus.drag.grab != null or p.favorites_focus.drag.grab != null or !ui.inViewport(view, view.toView(mouse));
    }

    pub fn chooseMap(p: *Panel, e: *editor.Editor, destination: Destination) void {
        switch (destination) {
            .new => p.openPrompt(.{ .new = .{} }),
            .open => p.openMapPicker(e, false),
            .leave, .quit, .placement => unreachable,
        }
    }

    pub fn openMapPicker(p: *Panel, e: *editor.Editor, tests: bool) void {
        const names = e.store.listFolder(gpa, tests) catch |err| return e.say("Could not list maps: {s}", .{@errorName(err)});
        p.openPrompt(.{ .open = .{ .names = names, .tests = tests, .focus = .{ .index = @intFromBool(names.len != 0) } } });
    }

    pub fn openLink(p: *Panel, e: *const editor.Editor, id: u32, mode: LinkFields.Mode) void {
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
        if (p.favorites and p.updateFavorites(e, look, view, frame)) return .none;
        if (p.tab == .look and (!click or look.dragging())) return updateLook(e, look, draft, menu, mouse, view, dt);
        if (!click) return .none;
        if (workspaceAt(mouse)) |w| {
            if (w != .map) return .{ .workspace = w };
            look.setIsolated(false);
            return .none;
        }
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
            e.arm(if (entry.armed == .relief) .{ .relief = p.paint_relief } else entry.armed);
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
        if (updateWeatherPage(e, view, fields.len, mouse)) return .none;
        const page = editor_weather.pageOpen(e);
        if (!page and e.lead() == null and e.armed == .map_options and rl.checkCollisionPointRec(mouse, extraButton(view, 0, fields.len))) {
            try e.beginGesture();
            var h = e.header();
            h.options = .{};
            h.climate = .clear;
            e.applyHeader(h);
            try e.endGesture();
            return .none;
        }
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
            if (e.armed == .relief) for (std.enums.values(terrain.Relief)) |relief| {
                if (rl.checkCollisionPointRec(mouse, reliefButton(view, relief))) {
                    p.paint_relief = relief;
                    e.arm(.{ .relief = relief });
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
        if (e.lead() == null) if (tunedLiquid(e.armed)) |place| {
            if (rl.checkCollisionPointRec(mouse, liquidReset(view, place, fields.len))) {
                place.look(&draft.liquids).* = .{};
                return .none;
            }
        };
        for (fields, 0..) |gauge, i| {
            if (ui.stepAt(mouse, GaugeAt{ .view = view, .i = i }, GaugeAt.step)) |plus| {
                try gauge.beginGesture(e);
                const r = gauge.range(e.leadKind());
                setGauge(e, draft, gauge, gaugeValue(e, draft, gauge) + (if (plus) r.step else -r.step));
                try gauge.endGesture(e);
                return .none;
            }
            if (rl.checkCollisionPointRec(mouse, gaugeRow(view, i))) {
                try gauge.beginGesture(e);
                const track = gaugeTrack(view, i);
                const direct = switch (gauge) {
                    .setting => |s| s == .brush or s == .sky or s == .map_option or gauge.editsLooks(),
                    .field => |f| f.direct(),
                    .tuning => true,
                };
                const jump = direct and rl.checkCollisionPointRec(mouse, track);
                if (jump) setGauge(e, draft, gauge, ui.valueAt(gauge.range(e.leadKind()), track, mouse.x));
                p.gauge = .{ .gauge = gauge, .press_x = mouse.x, .started = jump };
                return .none;
            }
        }
        if (page) return .none;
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
                p.openPrompt(.{ .item = try .init(e, null, action, at.loot) });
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

    pub fn railLayout(p: *const Panel, e: *const editor.Editor, look: *const editor_look.Look, view: hud.View) PaletteLayout {
        var layout = PaletteLayout.init(view, activeGroup(e, look), groupTransforming(e, look));
        if (p.favorites) {
            layout.count = e.favorites.items().len;
            layout.first = p.favorites_focus.firstShown(layout.count, layout.rows);
        } else if (p.palette_group == layout.group) layout.first = p.palette_focus.firstShown(layout.count, layout.rows);
        return layout;
    }

    fn updateFavorites(p: *Panel, e: *editor.Editor, look: *editor_look.Look, view: hud.View, frame: controls.Frame) bool {
        if (!frame.menu.mouse_pressed and !frame.right_mouse.pressed) return false;
        const layout = p.railLayout(e, look, view);
        const mouse = view.toView(frame.pointer);
        for (layout.first..@min(layout.count, layout.first + layout.rows), 0..) |index, i| {
            if (!rl.checkCollisionPointRec(mouse, railItem(i))) continue;
            if (frame.right_mouse.pressed) {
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
                var info = tips.Message{};
                info.writer().print("{s} ({s}). Each copy keeps the saved settings.", .{ favorite.name.constSlice(), facts.placementName(&favorite.placement) }) catch unreachable;
                if (facts.placementText(&favorite.placement)) |lines| {
                    info.appendAssumeCapacity('\n');
                    info.appendSlice(lines.constSlice()) catch {};
                }
                _ = hover.offerLines(box, info.constSlice());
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

    pub fn updatePrompt(p: *Panel, e: *editor.Editor, view: hud.View, in: editor_input.Input, area: *arena.Arena) !Request {
        const browsing = p.prompt.? == .open or (p.prompt.? == .link and p.prompt.?.link.picker != null);
        if (in.escape or (browsing and in.menu.cancelEditing()) or (p.prompt.?.dismissible() and in.look_pressed)) {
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
            if (p.prompt.? == .item and p.prompt.?.item.writing != null) {
                p.prompt.?.item.dropWriter();
                return .none;
            }
            p.closePrompt();
            return .none;
        }
        const box = p.prompt.?.frame(view);
        const mouse = view.toView(in.mouse);
        const c = PromptInput{ .in = in, .view = view, .box = box, .mouse = mouse, .answer = promptAnswer(in, mouse, box), .edited = p.typeName(&in, mouse, box), .area = area };
        return switch (p.prompt.?) {
            .unsaved => |destination| UnsavedPrompt.update(destination, p, &c),
            .leave => LeavePrompt.update(p, &c),
            .menu => |*menu| p.chooseMenuAction(e, menu, &c),
            .favorite_menu => |*menu| p.chooseFavoriteAction(e, menu, &c),
            inline else => |*prompt| prompt.update(p, e, &c),
        };
    }

    fn typeName(p: *Panel, in: *const editor_input.Input, mouse: rl.Vector2, box: rl.Rectangle) bool {
        const entry = p.prompt.?.entry(box) orelse return false;
        if (p.typing == null) p.typing = .init(entry.value.constSlice(), entry.rules, map_names.name_capacity);
        const typing = &p.typing.?;
        typing.place(entry.row, Size.value, 1);
        _ = typing.point(mouse, .{ .mouse_pressed = in.pressed, .mouse_down = in.down, .mouse_released = in.released }, in.shift, rl.getTime());
        typing.press(in.textKeys());
        if (std.mem.eql(u8, typing.value(), entry.value.constSlice())) return false;
        entry.value.* = map_names.boundedName(typing.value());
        return true;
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
                        p.openPrompt(.{ .item = try .init(e, id, action, at.loot) });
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

    fn typingNow(p: *const Panel) ?*const editor_prompt.NameEdit {
        return if (p.typing) |*typing| typing else null;
    }

    pub fn drawModal(p: *const Panel, e: *const editor.Editor, font: rl.Font) void {
        const prompt = p.prompt orelse return;
        const view = ui.begin();
        defer rl.endMode2D();
        drawPrompt(prompt, p.typingNow(), e, font, view, false);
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
            .item => |*pick| if (pick.writing == null) {
                const box = editor_prompt.ItemPick.box(view);
                for (map_items.Loot.items, 0..) |item, i| {
                    const row = editor_prompt.ItemPick.itemButton(box, i);
                    if (hover.over(row)) _ = hover.offerLines(row, facts.itemText(item, pick.matches(item).len).constSlice());
                }
                const row = editor_prompt.ItemPick.itemButton(box, editor_prompt.ItemPick.note_cell);
                if (hover.over(row)) _ = hover.offerLines(row, facts.noteText(pick.loot.note).constSlice());
            },
            else => {},
        }
    }

    pub fn placementTip(view: hud.View, map: *const world.World, id: ?u32, hover: *Hover) void {
        if (!ui.inViewport(view, hover.pointer orelse return)) return;
        const p = map.at(id orelse return) orelse return;
        const text_of = facts.placementText(&p) orelse return;
        hover.atPointer(p.id, text_of.constSlice());
    }

    pub fn draw(p: *const Panel, e: *const editor.Editor, tool: *const editor_tool.Tool, look: *const editor_look.Look, draft: wardrobe.Looks, font: rl.Font, mode: struct { pad: bool, workspace: Workspace }, hover: *Hover, sky_preview: ?rl.Texture2D) void {
        const view = ui.begin();
        defer rl.endMode2D();
        if (!look.isolated) placementTip(view, &e.map, tool.hover, hover);
        const covered = mode.workspace != .map;
        drawBar(font, view, mode.workspace);
        barTips(hover, 1);
        hud.borderedPanel(rl.Rectangle.init(0, ui.bar_height, rail, view.h - ui.bar_height), forest);
        var buf: MapTitleText = undefined;
        const name = if (e.map.name.len > 0) e.map.name.constSlice() else if (e.name.len > 0) e.name.constSlice() else "Untitled";
        const title = shownMapTitle(font, &buf, name, e.dirty());
        ui.fieldTile(font, map_title_button, title, .edit, Size.body);
        ui.floatingLabel(font, map_title_button, "Map title");
        hover.offer(map_title_button, "Edit the display title. For a map saved on disk, you can also rename the file and update incoming links.");
        button(font, game_view_button, "Reset to Game View", ui.accent, Size.button);
        hover.offer(game_view_button, "Restore the play camera angle and zoom at the current spot.");
        for (std.enums.values(Group)) |g| {
            const on = g == activeGroup(e, look) and !p.favorites;
            button(font, groupTab(g), ui.tagTitle(g), ui.railColors(on), Size.small);
            hover.offer(groupTab(g), switch (g) {
                .units => "Place the hero start, enemies, wildlife and fireflies.",
                .props => "Place solid scenery, ruins and camp furniture.",
                .decor => "Add ground cover and small details the hero can walk through.",
                .ground => "Paint terrain, shape ponds and slopes, or mark locations and areas.",
                .interactables => "Place crystals, loot, doors, crossings, fires, arrow targets and breakables.",
            });
        }
        button(font, railTab(favorites_tab), "Favorites", ui.railColors(p.favorites), Size.small);
        hover.offer(railTab(favorites_tab), "Reuse objects across maps. Each copy keeps the saved seed and appearance.");
        const layout = p.railLayout(e, look, view);
        layout.drawBar();
        if (p.favorites) drawFavorites(e, font, layout, hover) else for (palette, 0..) |entry, i| {
            const box = layout.row(i) orelse continue;
            const armed = if (entry.preview()) look.model == entry.model else entry.lit(e.armed);
            const category = entry.headed();
            const colors = if (category) ui.category_row else ui.railColors(armed);
            ui.labeledTile(font, box, entry.text(), if (category) 4 else 10, colors, Size.small);
            if (hover.over(box)) if (entry.tip()) |tip| {
                const stats = switch (entry.armed) {
                    .kind => |kind| facts.kindText(kind),
                    else => null,
                };
                if (stats) |lines| {
                    var full = tips.Message.fromSlice(tip) catch unreachable;
                    full.appendAssumeCapacity('\n');
                    full.appendSliceAssumeCapacity(lines.constSlice());
                    _ = hover.offerLines(box, full.constSlice());
                } else hover.offer(box, tip);
            };
        }
        if (groupTransforming(e, look)) {
            text(font, "Group transform", rail_x, groupHeadingY(view), Size.section, pen);
            for (group_edits, 0..) |action, i| {
                const row = groupRow(view, i);
                hover.offer(row, switch (action) {
                    .rotate => "Turn the selection around its center.",
                    .scale => "Resize objects and change their spacing around the group center.",
                    .move_x, .move_z => "Move the whole selection along this map axis, regardless of the camera angle.",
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
        hover.offer(fileButton(view, .open), "Load another map or browse the test maps. Shared Look edits carry over.");
        hover.offer(tabButton(view, .object), "Adjust the selection or the active ground tool. The palette controls what you place next.");
        hover.offer(tabButton(view, .look), if (look.isolated) "Changes here affect every map that uses these defaults." else "Edit selected objects of the same type or open the shared defaults.");
        drawStatus(e, tool, look.isolated, font, view);
        if (!covered or p.prompt != null) drawMessage(e, font, view);
        if (p.prompt == null and !covered) drawHints(e, tool, look, view, mode.pad, p.tab, layout);
        if (tool.box) |b| {
            const r = editor_box.BoxSelect.span(view.toView(b.from), view.toView(b.to));
            rl.drawRectangleRec(r, hud.withAlpha(ui.chosen, 40));
            rl.drawRectangleLinesEx(r, 1, hud.withAlpha(ui.chosen, 200));
        }

        drawInspector(font, view, p.tab);
        if (p.tab == .object) drawObject(e, draft, font, view, hover, sky_preview) else if (look.isolated) look.draw(draft, font, view, hover) else look.drawObject(e, draft, font, view, hover);
        if (p.prompt) |pr| drawPrompt(pr, p.typingNow(), e, font, view, mode.pad);
    }

    pub fn selectPaint(p: *Panel, e: *editor.Editor, look: *editor_look.Look) void {
        e.arm(.{ .cover = p.paint_cover });
        look.setIsolated(false);
        look.selectModel(.floor);
        look.selectSlot(wardrobe.Part.ofCover(p.paint_cover));
        p.tab = .object;
    }

    fn drawObject(e: *const editor.Editor, draft: wardrobe.Looks, font: rl.Font, view: hud.View, hover: *Hover, sky_preview: ?rl.Texture2D) void {
        const x = inspectorX(view);
        var buf: [map_names.name_capacity + 1]u8 = undefined;
        const count_text = text_format.Format("{d} selected", .{usize});
        var count_buf: count_text.Buffer = undefined;
        const empty = unselected(e.armed);
        const page = editor_weather.pageOpen(e);
        const heading: [:0]const u8 = if (page)
            if (e.lead() == null) "Map weather" else "Local weather"
        else if (e.lead() == null)
            empty.heading
        else if (e.selection.items.len > 1)
            count_text.print(&count_buf, .{e.selection.items.len})
        else if (e.lead() == editor.start_id)
            armedLabel(.start).?
        else if (e.firstPlacement()) |first|
            facts.placementName(&first)
        else
            "";
        const can_fight = objectOpponent(e) != null;
        if (can_fight) editor_look.drawFight(font, view, true, hover);
        const heading_width = if (can_fight or page) editor_look.widthBeforeFight(view, true, x) else ui.inspector_w;
        const heading_size = hud.fitSize(font, heading, Size.heading, heading_width);
        text(font, heading, x, editor_look.object_heading_top + 2, heading_size, pen);
        const gauges = gaugesFor(e);
        const fields = gauges.constSlice();
        if (!showsRows(e, fields)) {
            const hint = if (e.lead() == null) empty.hint else (Unselected{}).hint;
            ui.lines(font, hint, x, gauges_y + 6, Size.small, moss_ink);
            return;
        }
        for (fields, 0..) |gauge, i| {
            const row = gaugeRow(view, i);
            if (hover.over(row)) hover.offer(row, gauge.tip(e.leadKind()));
            const value = gaugeValue(e, &draft, gauge);
            const r = gauge.range(e.leadKind());
            var value_buf: ui.ValueBuffer = undefined;
            var water_buf: WaterControl.ValueBuffer = undefined;
            var liquid_buf: liquids.ValueBuffer = undefined;
            const shown = if (gauge == .field)
                gauge.field.valueText(&value_buf, r.step, value)
            else if (gauge == .tuning)
                gauge.tuning.valueText(e, &value_buf)
            else if (gauge.setting == .map_option)
                gauge.setting.map_option.valueText(e, &value_buf)
            else if (gauge.setting == .sky and gauge.setting.sky != .height)
                ui.percentText(&value_buf, value)
            else if (gauge.setting == .water)
                gauge.setting.water.valueText(&water_buf, value)
            else if (gauge.setting == .liquid)
                liquids.valueText(gauge.setting.liquid.control, &liquid_buf, value)
            else
                ui.valueText(&value_buf, r.step, value);
            ui.rowText(font, row, gauge.label(e.leadKind()), shown, gauge_text);
            ui.stepButtons(font, GaugeAt{ .view = view, .i = i }, GaugeAt.step, ui.rowColors(false));
            if (gauge == .field and gauge.field == .light_tint)
                lightTintTrack(gaugeTrack(view, i), r.fraction(value))
            else
                ui.gauge(gaugeTrack(view, i), r.fraction(value), moss_ink);
        }
        if (page) return drawWeatherPage(e, font, view, fields.len, hover);
        if (editor_weather.offered(e)) {
            const box = weatherButton(view, fields.len);
            button(font, box, "Weather settings", ui.rowColors(false), Size.body);
            hover.offer(box, "Set weather strength, build a custom cycle and preview it.");
        }
        if (e.lead() == null) if (tunedLiquid(e.armed)) |place| {
            const reset = liquidReset(view, place, fields.len);
            hud.rect(x, reset.y, liquid_chip, reset.height, place.chip(&draft.liquids));
            button(font, reset, "Reset color & opacity", ui.rowColors(false), Size.body);
            hover.offer(reset, "Restore the original color and opacity of this liquid on every map.");
            ui.lines(font, empty.hint, x, liquidHintTop(view, place, fields.len), Size.small, moss_ink);
        };
        if (e.lead() == null and e.armed == .map_options) {
            const reset = extraButton(view, 0, fields.len);
            button(font, reset, "Reset map options", ui.rowColors(false), Size.body);
            hover.offer(reset, "Restore the clear climate, default weather and running clock. Keep the skybox settings.");
            return;
        }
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
                hover.offer(box, switch (choice) {
                    .auto => "Follow the map climate. Caves have a stone ceiling.",
                    .open_sky => "Show open sky even in a cave. The map climate stays the same.",
                    .cavern => "Show a stone ceiling without changing the map climate.",
                    .reset => "Restore Auto and all default colors and settings for this skybox.",
                });
            }
            if (!sky.covered(e.map.climate == .cave)) {
                const preview = skyPreviewRow(view, fields.len);
                drawDayNight(font, preview, e.sky_preview_night);
                hover.offer(preview, "Preview the sky at this time of day. The playtest clock stays unchanged.");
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
            if (e.armed == .eraser) ui.lines(font, empty.hint, x, shapeButton(view, .round, fields.len).y + 39, Size.small, moss_ink);
            if (e.armed == .relief) {
                text(font, "Ground surface", x, cover_grid_y - section_gap, Size.section, pen);
                for (std.enums.values(terrain.Relief)) |relief| {
                    const box = reliefButton(view, relief);
                    ui.toggleButton(font, box, ui.tagTitle(relief), relief == e.armed.relief, Size.small);
                    hover.offer(box, switch (relief) {
                        .natural => "Restore the ground’s usual uneven surface. Relief leaves movement and collision unchanged.",
                        .smooth => "Level small bumps under paths and buildings. Terrace heights stay the same.",
                        .rolling => "Paint broad swells. The hero still moves on level ground.",
                        .rumpled => "Paint short, uneven bumps. The hero still moves on level ground.",
                    });
                }
            }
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
                const total_text = text_format.Format("{d} items", .{u16});
                var total_buf: total_text.Buffer = undefined;
                const title = if (at.loot.soleName()) |sole| fitName(font, &buf, sole, first.width, Size.body) else total_text.print(&total_buf, .{at.loot.total()});
                text(font, title, x, heading_y, Size.body, pen);
                button(font, first, action.label(), ui.rowColors(false), Size.body);
                if (hover.over(first)) _ = hover.offerLines(first, facts.placementText(&at).?.constSlice());
                if (at.kind == .cracked_fragment and at.loot.eql(.default)) {
                    text(font, item_facts.lines(.cracked_fragment)[0], x, first.y + first.height + 8, Size.body, pen);
                }
            },
            .crystal_name, .destination => {
                const width = first.width - ui.field_reserve;
                const title = if (at.kind == .crystal) &at.crystal_name else &at.door_name;
                const action: editor.Action = if (at.kind == .crystal) .name_crystal else .name_door;
                const name = if (title.len == 0) "Unnamed" else fitName(font, &buf, title.constSlice(), width, Size.body);
                ui.fieldTile(font, first, name, .edit, Size.body);
                ui.floatingLabel(font, first, if (at.kind == .crystal) "Crystal name" else "Door name");
                hover.offer(first, actionTip(action));
                if (at.kind == .crystal) return;
                const link = detailRow(view, 1, fields.len, extras.len);
                hover.offer(link, actionTip(.link_door));
                const destination = if (at.target_door.len != 0) at.target_door.constSlice() else at.destination.constSlice();
                const target = if (destination.len == 0) editor.Action.link_door.label() else fitName(font, &buf, destination, width, Size.body);
                ui.fieldTile(font, link, target, .pick, Size.body);
                ui.floatingLabel(font, link, "Destination");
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
    const fps_text = text_format.Format("{d} FPS", .{i32});
    var fps_buf: fps_text.Buffer = undefined;
    const fps = fps_text.print(&fps_buf, .{rl.getFPS()});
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

pub const FileAction = enum { new, open, save, save_as };

pub fn pixels(view: hud.View, x: f32, y: f32) rl.Vector2 {
    return v2(x * view.scale, y * view.scale);
}

pub fn inside(view: hud.View, box: rl.Rectangle) rl.Vector2 {
    return pixels(view, box.x + 1, box.y + 1);
}

pub fn clickAt(view: hud.View, box: rl.Rectangle) editor_input.Input {
    const camera = (editor.Orbit{}).camera();
    return .{ .camera = camera, .ray = .{ .position = camera.position, .direction = .{ .x = 0, .y = -1, .z = 0 } }, .mouse = inside(view, box), .pressed = true };
}

pub fn drawCommands(row: *const hud.CommandRow, view: hud.View) void {
    const bar = ui.commandBar(view);
    rl.drawRectangleRec(bar, forest);
    hud.rule(bar.x, bar.y, bar.x + bar.width, ui.rule);
    row.draw(hud.outset(bar, -6), pen);
}

pub const esc = controls.keyGlyph(controls.bindings.pause.key);
pub const left = Icon.left.text();
const shifted = controls.Mouse.shift_left_click.glyph();

const right_click = Icon.right.text();
const Hint = struct { [:0]const u8, [:0]const u8 };

fn mapAction(e: *const editor.Editor, tool: *const editor_tool.Tool) []const Hint {
    return switch (e.armed) {
        .none, .floor, .map_options, .skybox => &.{ .{ left, "Select or drag" }, .{ shifted, "Toggle selection" } },
        .kind => if (e.armed.drawsLocation()) &.{.{ left, "Start a location or drag a rectangle" }} else &.{.{ left, "Place" }},
        .favorite => &.{.{ left, "Place favorite" }},
        .start => &.{.{ left, "Move hero start" }},
        .cover => comptime &.{ .{ left, "Paint" }, .{ shifted, "Restore " ++ wardrobe.Part.ofCover(Cover.base).name() } },
        .eraser => &.{.{ left, "Erase ground paint, shallows and scenery" }},
        .ground => &.{ .{ left, "Sculpt height" }, .{ shifted, "Flatten" } },
        .relief => &.{ .{ left, "Paint" }, .{ shifted, "Restore natural" } },
        .water => comptime &.{ .{ left, editor.Action.fill.label() }, .{ shifted, editor.Action.drain.label() } },
        .shallows => &.{ .{ left, "Paint shallows" }, .{ shifted, "Erase" } },
        .area_border => switch (tool.border.draft) {
            .choose => &.{ .{ left, "Choose the new area" }, .{ right_click, "Remove last point" } },
            .triangle => |*path| if (path.len == 1)
                &.{ .{ left, "Place second corner" }, .{ right_click, "Remove last point" } }
            else
                &.{ .{ left, "Place last corner and name area" }, .{ right_click, "Remove last point" } },
            .draw => &.{ .{ left, "Add points and end on a border" }, .{ right_click, "Remove last point" } },
            .shape => &.{.{ left, "Release to place the point" }},
            .begin => if (tool.border.grip) |grip| switch (grip.part) {
                .point => if (e.map.areas.cuts.items[grip.cut].isTriangle())
                    &.{ .{ left, "Drag point" }, .{ shifted, "Start a border" } }
                else
                    &.{ .{ left, "Drag point" }, .{ right_click, "Delete point" }, .{ shifted, "Start a border" } },
                .end => &.{ .{ left, "Drag end along the edge" }, .{ shifted, "Start a border" } },
                .line => &.{ .{ left, "Add point" }, .{ shifted, "Start a border" }, .{ right_click, "Rename area" } },
            } else if (e.map.areas.faces.items.len != 0)
                &.{ .{ left, "Start area" }, .{ shifted, "Start on a border" }, .{ right_click, "Rename area" } }
            else
                &.{ .{ left, "Start area" }, .{ right_click, "Name floor" } },
        },
    };
}

const pan_keys = controls.direction_glyphs ++ "/" ++ Icon.arrows.text();

fn drawHints(e: *const editor.Editor, tool: *const editor_tool.Tool, look: *const editor_look.Look, view: hud.View, pad: bool, tab: Tab, layout: PaletteLayout) void {
    var h = hud.CommandRow{ .pad = pad };
    defer drawCommands(&h, view);
    const b = controls.bindings;
    if (!pad and layout.scrollableAt(view.toView(rl.getMousePosition()))) {
        h.action(Icon.wheel.text(), "Scroll");
        return;
    }
    if (look.isolated) {
        if (pad) h.bind(b.back, "Back") else h.add(comptime editor_input.Key.isolate.hint() ++ " / " ++ esc ++ " Back");
        if (look.previewActionOf()) |action| h.bind(b.confirm, switch (action) {
            .clip => "Next animation",
            .leaf_spray => look.sprayLabel(),
        });
        if (look.opponent() != null) h.bind(b.confirm, "Fight");
        h.bind(b.model, "Next model");
    }
    if (look.isolated or (tab == .look and look.wearer(e) != null)) {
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
    const hints: []const Hint = if (tool.location.path.len != 0)
        &.{ .{ left, "Add a point or close at the first" }, .{ right_click, "Remove last point" } }
    else if (tool.location.held != null)
        &.{.{ left, "Release to place the point" }}
    else if (tool.location.grip) |grip|
        (if (grip.part == .line) &.{.{ left, "Add point" }} else &.{ .{ left, "Drag point" }, .{ right_click, "Delete point" } })
    else
        mapAction(e, tool);
    for (hints) |hint| h.action(hint[0], hint[1]);
    if (tool.drag != null or tool.box != null or tool.location.from != null or tool.location.path.len != 0 or tool.location.held != null or tool.border.draft != .begin) {
        h.action(esc, "Cancel");
        return;
    }
    if (tool.painting) return;
    const drawing_location = e.armed.drawsLocation();
    if (!drawing_location and e.hasSelection()) h.action(esc, "Deselect") else if (e.armed != .none) h.action(esc, "Stop");
    if (e.armed == .area_border) return;
    if (!drawing_location and tool.hover != null and e.selected(tool.hover.?)) {
        const fields = e.editable(tool.hover.?);
        for (editor_wheel.wheel_hints) |hint| if (editor_fields.listed(fields, hint.field)) h.add(hint.text);
    } else h.action(Icon.wheel.text(), "Zoom");
    if (!drawing_location and (tool.location.grip == null or tool.location.grip.?.part != .point)) h.action(Icon.right.text(), "Menu");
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
    ui.surfacePanel(.init(view.w - inspector, ui.bar_height, inspector, view.h - ui.bar_height));
    for (std.enums.values(Tab)) |t| ui.toggleButton(font, tabButton(view, t), ui.tagTitle(t), active == t, Size.button);
}

pub fn drawLook(look: *const editor_look.Look, draft: wardrobe.Looks, font: rl.Font) void {
    const view = ui.begin();
    defer rl.endMode2D();
    drawBar(font, view, .map);
    drawInspector(font, view, .look);
    var ignored = Hover{};
    look.draw(draft, font, view, &ignored);
}

pub fn extrasFor(e: *const editor.Editor) []const editor.Action {
    return editor.extras(&(e.firstPlacement() orelse return &.{}));
}

fn gaugeValue(e: *const editor.Editor, draft: *const wardrobe.Looks, gauge: Gauge) f32 {
    return switch (gauge) {
        .setting => |s| switch (s) {
            .floor => |d| d.in(&Dimension.Floor.of(e)).*,
            .map_option => |o| o.value(e),
            .sky => |c| c.value(&e.map.skybox).*,
            .level => @floatFromInt(e.brush.level),
            .brush => e.brush.radius,
            .water => |c| c.channel(&draft.water).*,
            .liquid => |l| enum_fields.at(l.place.look(&draft.liquids), l.control).*,
        },
        .tuning => |t| t.get(e),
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
                .map_option => |o| o.set(e, clamped),
                .sky => |c| {
                    var sky = e.map.skybox;
                    c.value(&sky).* = clamped;
                    e.setSkybox(sky);
                },
                .brush => e.brush.radius = clamped,
                .water => |c| c.channel(&draft.water).* = clamped,
                .liquid => |l| enum_fields.at(l.place.look(&draft.liquids), l.control).* = clamped,
            }
        },
        .field => |f| e.setField(f, value),
        .tuning => |t| t.set(e, value),
    }
}

pub const modified_title_mark = "  *";
pub const MapTitleText = [map_names.name_capacity + modified_title_mark.len + hud.fit_room]u8;

const fitName = ui.fitName;

pub fn shownMapTitle(font: rl.Font, buffer: *MapTitleText, name: []const u8, dirty: bool) [:0]const u8 {
    const suffix = if (dirty) modified_title_mark else "";
    const width = map_title_button.width - ui.field_reserve - hud.width(font, suffix, Size.body, 0);
    const title = fitName(font, buffer, name, width, Size.body);
    @memcpy(buffer[title.len..][0..suffix.len], suffix);
    const end = title.len + suffix.len;
    buffer[end] = 0;
    return buffer[0..end :0];
}

const menu_row_w: f32 = 246;
const menu_row_h: f32 = 36;

pub fn menuRow(view: hud.View, m: editor.Menu, i: usize) rl.Rectangle {
    return menuCell(view, m.screen, m.actions.len, i);
}

pub fn menuCell(view: hud.View, screen: rl.Vector2, count: usize, i: usize) rl.Rectangle {
    const at = view.toView(screen);
    const rows: f32 = @floatFromInt(count);
    const x = std.math.clamp(at.x, 0, view.w - menu_row_w);
    const y = std.math.clamp(at.y, 0, ui.commandBar(view).y - rows * menu_row_h);
    return ui.stack(rl.Rectangle.init(x, y, menu_row_w, menu_row_h), menu_row_h, i);
}

pub fn drawMenu(actions: anytype, screen: rl.Vector2, font: rl.Font, view: hud.View) void {
    for (actions, 0..) |action, i| {
        const row = menuCell(view, screen, actions.len, i);
        ui.labeledTile(font, row, action.label(), 10, ui.menu_row, Size.body);
    }
    const first = menuCell(view, screen, actions.len, 0);
    rl.drawRectangleLinesEx(rl.Rectangle.init(first.x, first.y, menu_row_w, menu_row_h * @as(f32, @floatFromInt(actions.len))), 1, pen);
}
