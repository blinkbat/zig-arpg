const std = @import("std");
const text_format = @import("text_format.zig");
const map_items = @import("map_items.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const gen = @import("generation.zig");
const foe_kinds = @import("foe_kind.zig");
const liquids = @import("liquids.zig");

const foe_models = foe_kinds.placementTable(Model);

pub const Pattern = enum {
    ash,
    moss,
    peat,
    brick,
    rough_grass,
    wood_grain,
    pebbles,
    twill,
    speckled,
    mottled,
    pitted,
    flaked,
    veined,
    rippled,
    crosshatch,
    herringbone,

    pub fn name(p: Pattern) [:0]const u8 {
        return switch (p) {
            .ash => "Ash fleck",
            .moss => "Moss patches",
            .peat => "Peat check",
            .brick => "Brick stitch",
            .rough_grass => "Rough grass",
            .wood_grain => "Wood grain",
            .pebbles => "Pebbles",
            .twill => "Twill",
            .speckled => "Speckled",
            .mottled => "Mottled",
            .pitted => "Pitted",
            .flaked => "Flaked",
            .veined => "Veined",
            .rippled => "Rippled",
            .crosshatch => "Crosshatch",
            .herringbone => "Herringbone",
        };
    }

    pub fn pixel(p: Pattern, x: usize, y: usize) u8 {
        return tiles.get(p)[y % tile_side][x % tile_side] - '0';
    }

    pub fn meanInk(p: Pattern) [3]f32 {
        var sum = [3]f32{ 0, 0, 0 };
        for (0..tile_side) |y| for (0..tile_side) |x| {
            for (&sum, stains[p.pixel(x, y)]) |*total, value| total.* += value;
        };
        for (&sum) |*total| total.* /= tile_side * tile_side;
        return sum;
    }
};

// Ink per tile shared by editor swatches and both shaders.
pub const tile_side = 8;
const tiles = std.EnumArray(Pattern, [tile_side]*const [tile_side]u8).init(.{
    .ash = .{ "11222212", "12232221", "22222222", "22112223", "22012222", "22222212", "32222222", "22223112" },
    .moss = .{ "11122211", "10122111", "00111100", "11001101", "22111112", "23222122", "22223322", "11222221" },
    .peat = .{ "01012212", "11112122", "10112221", "11112222", "22121101", "12221011", "22231111", "22221101" },
    .brick = .{ "11222211", "12332211", "22222111", "11111100", "22111122", "22111233", "21112222", "11001111" },
    .rough_grass = .{ "12111311", "13112312", "03112312", "13203123", "11203121", "11120121", "21220111", "21211112" },
    .wood_grain = .{ "12211201", "12211201", "21221120", "20121120", "20321121", "20121120", "21221120", "12211201" },
    .pebbles = .{ "11211001", "23320122", "22210232", "01100221", "10221000", "02332122", "01221032", "10110021" },
    .twill = .{ "33211012", "23321101", "12332110", "01233211", "10123321", "11012332", "21101233", "32110123" },
    .speckled = .{ "22223222", "23222232", "22232122", "23222202", "22223222", "21222223", "22302222", "32222312" },
    .mottled = .{ "32221122", "33211123", "32210122", "22211122", "11222221", "01233321", "11223211", "22222211" },
    .pitted = .{ "22232222", "23013222", "22102232", "22222302", "23222212", "20132222", "21122232", "22222201" },
    .flaked = .{ "22222222", "22333222", "23332222", "23112232", "21122232", "22222312", "23222112", "21122222" },
    .veined = .{ "23222222", "23322222", "22332222", "22233222", "22223322", "22232332", "22322233", "23222223" },
    .rippled = .{ "32101223", "23210122", "22321012", "22321012", "23210122", "32101223", "32101223", "32101223" },
    .crosshatch = .{ "12121212", "20222022", "12121212", "22202220", "12121212", "20222022", "12121212", "22202220" },
    .herringbone = .{ "32100123", "03211032", "10322301", "21033012", "32100123", "03211032", "10322301", "21033012" },
});

pub const Model = enum {
    hero,
    pib,
    slime,
    bloat,
    golem,
    tree,
    bush,
    snag,
    fungal_snag,
    grass,
    arch,
    pier,
    wall,
    gate,
    brazier,
    standing_torch,
    wall_torch,
    frost_bowl,
    floor,
    cliff_vines,
    bird,
    rat,
    cracked_fragment,
    chest,
    boulder,
    rock,
    small_rocks,
    stump,
    tall_grass,
    cattails,
    flowers,
    fish,
    crystal,
    spine_spitter,
    shipwreck,
    crate,
    barrel,
    plank,
    floating_crate,
    floating_barrel,
    floating_plank,
    regal_slime,
    trunk_bridge,
    snag_bridge,
    iron_gate,
    twinned_centipede,
    fireflies,
    cave,
    ladder,
    crystalline_bud,
    mother_lantern,
    larva,
    mushroom_cluster,
    puffballs,
    broadcap,
    bellcap,
    tablecap,
    fog_door,
    great_twinned_toad,
    rope_bridge,
    wood_bridge,
    drawbridge,
    sporeling,
    fire_imp,
    skeleton_warrior,
    mimic,
    quayside_scavenger,
    stalagmite,
    rock_shelf,
    basalt_columns,
    basalt_column,
    basalt_row,
    basalt_trio,
    basalt_stubs,
    crystal_spire,
    crystal_crown,
    crystal_cluster,
    crystal_ridge,
    crystal_growth,
    floor_crystals,
    wall_crystals,
    corruptor,
    split_morel,
    fungal_devourer,
    fungal_warden,
    fungal_oaf,
    fungal_ravager,
    fungal_shambler,
    luido,
    wunda,
    wolf,
    wagon,
    tent,
    campfire,
    lantern_post,
    log_seat,
    sack,
    weapon_rack,
    goods_table,
    bedroll,
    ricochet_stone,
    hook_pole,
    explosive_barrel,
    huddled_corpse,
    lying_corpse,
    pointing_corpse,
    huddled_skeleton,
    lying_skeleton,
    pointing_skeleton,
    dragonfly,
    jellyfish,
    squirrel,
    crab,
    smoldering_campfire,
    small_snag,
    large_tombstone,
    small_tombstone,
    crumbled_tombstone,
    broken_wagon,
    candles,
    melting_candles,
    candelabra,
    ritual_stand,
    bandit_lord,
    bandit_cutthroat,
    bandit_crossbowman,
    minecart,
    track_switch,
    track_barrier,
    rockfall,
    mine_track,
    mine_cavern,

    pub fn fullName(m: Model) [:0]const u8 {
        return switch (m) {
            .mother_lantern => comptime "Ljósa, " ++ Model.mother_lantern.name(),
            .great_twinned_toad => comptime "Amphis, " ++ Model.great_twinned_toad.name(),
            .fungal_warden => comptime "Neruj, " ++ Model.fungal_warden.name(),
            .bandit_lord => comptime "Nikol, " ++ Model.bandit_lord.name(),
            else => m.name(),
        };
    }

    pub fn name(m: Model) [:0]const u8 {
        return switch (m) {
            .bird => "Bird",
            .dragonfly => "Dragonfly",
            .rat => "Rat",
            .fish => "Fish",
            .jellyfish => "Jellyfish",
            .squirrel => "Squirrel",
            .crab => "Crab",
            .fireflies => "Fireflies",
            .cracked_fragment => map_items.Item.cracked_fragment.name(),
            .chest => "Chest",
            .crystal => "Crystal",
            .bloat => "Caustic Bloat",
            .sporeling => "Sporeling",
            .skeleton_warrior => "Skeleton Warrior",
            .fire_imp => "Fire Imp",
            .mimic => "Mimic",
            .quayside_scavenger => "Quayside Scavenger",
            .corruptor => "Murkwater Corruptor",
            .split_morel => "Creeping Puffball",
            .fungal_devourer => "Fungal Devourer",
            .fungal_warden => "Fungal Warden",
            .fungal_oaf => "Fungal Oaf",
            .fungal_ravager => "Fungal Ravager",
            .fungal_shambler => "Fungal Shambler",
            .bandit_lord => "Bandit Lord",
            .bandit_cutthroat => "Bandit Cutthroat",
            .bandit_crossbowman => "Bandit Crossbowman",
            .golem => "Mud Golem",
            .spine_spitter => "Spine Spitter",
            .twinned_centipede => "Twinned Centipede",
            .mother_lantern => "Mother Lantern",
            .great_twinned_toad => "Great Twinned Toad",
            .larva => "Larva",
            .regal_slime => "Regal Slime",
            .hero => "Hero",
            .luido => "Luido",
            .wunda => "Wunda",
            .wolf => "Wolf",
            .wagon => "Wagon",
            .tent => "Tent",
            .campfire => "Campfire",
            .smoldering_campfire => "Smoldering campfire",
            .lantern_post => "Lantern post",
            .log_seat => "Log seat",
            .sack => "Sack",
            .weapon_rack => "Weapon rack",
            .goods_table => "Goods table",
            .huddled_corpse => "Huddled corpse",
            .lying_corpse => "Lying corpse",
            .pointing_corpse => "Pointing corpse",
            .huddled_skeleton => "Huddled skeleton",
            .lying_skeleton => "Lying skeleton",
            .pointing_skeleton => "Pointing skeleton",
            .bedroll => "Bedroll",
            .ricochet_stone => "Ricochet stone",
            .hook_pole => "Hook-pole",
            .small_snag => "Small snag",
            .large_tombstone => "Large tombstone",
            .small_tombstone => "Small tombstone",
            .crumbled_tombstone => "Crumbled tombstone",
            .broken_wagon => "Broken wagon",
            .candles => "Candles",
            .melting_candles => "Melting candles",
            .candelabra => "Candelabra",
            .ritual_stand => "Ritual stand",
            .explosive_barrel => "Explosive barrel",
            .pib => "Pib",
            .slime => "Mold Slime",
            .tree => "Tree",
            .bush => "Bush",
            .snag => "Snag",
            .fungal_snag => "Fungal snag",
            .grass => "Grass",
            .arch => "Arch",
            .pier => "Pier",
            .wall => "Wall",
            .gate => "Stone gateway",
            .brazier => "Brazier",
            .standing_torch => "Standing torch",
            .wall_torch => "Wall torch",
            .frost_bowl => "Frost bowl",
            .floor => "Ground",
            .stalagmite => "Stalagmite",
            .rock_shelf => "Rock shelf",
            .basalt_columns => "Basalt columns",
            .basalt_column => "Basalt column",
            .basalt_row => "Basalt row",
            .basalt_trio => "Basalt trio",
            .basalt_stubs => "Basalt stubs",
            .crystal_spire => "Crystal spire",
            .crystal_crown => "Crystal crown",
            .crystal_cluster => "Crystal cluster",
            .crystal_ridge => "Crystal ridge",
            .crystal_growth => "Crystal growth",
            .floor_crystals => "Floor crystals",
            .wall_crystals => "Wall crystals",
            .boulder => "Boulder",
            .rock => "Rock",
            .small_rocks => "Small rocks",
            .stump => "Stump",
            .tall_grass => "Tall grass",
            .cattails => "Cattails",
            .flowers => "Flowers",
            .shipwreck => "Shipwreck",
            .crate => "Crate",
            .barrel => "Barrel",
            .plank => "Plank",
            .floating_crate => "Floating crate",
            .floating_barrel => "Floating barrel",
            .floating_plank => "Floating plank",
            .mushroom_cluster => "Mushroom cluster",
            .puffballs => "Puffballs",
            .broadcap => "Broadcap",
            .bellcap => "Bellcap",
            .tablecap => "Tablecap",
            .trunk_bridge => "Trunk bridge",
            .snag_bridge => "Snag bridge",
            .rope_bridge => "Rope bridge",
            .wood_bridge => "Wood bridge",
            .drawbridge => "Drawbridge",
            .minecart => "Minecart",
            .track_switch => "Track switch",
            .track_barrier => "Track barricade",
            .rockfall => "Rockfall",
            .mine_track => "Mine track",
            .mine_cavern => "Mine cavern",
            .iron_gate => "Iron gate",
            .fog_door => "Fog door",
            .cave => "Cave door",
            .cliff_vines => "Cliff vines",
            .ladder => "Ladder",
            .crystalline_bud => "Crystalline Bud",
        };
    }

    pub fn of(kind: placement.Kind) Model {
        return switch (kind) {
            .vine_cave, .cave_exit => .cave,
            .ramp, .location => .floor,
            inline else => |k| comptime placement.sameTag(Model, k) orelse @compileError("missing model for " ++ @tagName(k)),
        };
    }

    pub const Group = enum {
        units,
        props,
        decor,
        ground,
        interactables,
    };

    pub fn group(m: Model) Group {
        return switch (m) {
            .hero, .bird, .dragonfly, .fish, .jellyfish, .rat, .squirrel, .crab, .fireflies, .great_twinned_toad, .luido, .wunda, .wolf => .units,
            .tree, .bush, .snag, .fungal_snag, .stump, .arch, .pier, .wall, .gate, .boulder, .rock, .shipwreck, .broadcap, .bellcap, .tablecap, .stalagmite, .rock_shelf, .basalt_columns, .basalt_column, .basalt_row, .basalt_trio, .basalt_stubs, .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge, .wagon, .tent, .campfire, .smoldering_campfire, .lantern_post, .log_seat, .huddled_corpse, .lying_corpse, .pointing_corpse, .small_snag, .large_tombstone, .small_tombstone, .crumbled_tombstone, .broken_wagon, .candelabra, .ritual_stand, .mine_track, .mine_cavern => .props,
            .grass, .small_rocks, .tall_grass, .cattails, .flowers, .mushroom_cluster, .puffballs, .crystal_growth, .floor_crystals, .wall_crystals, .bedroll, .floating_crate, .floating_barrel, .floating_plank, .cliff_vines, .candles, .melting_candles => .decor,
            .floor => .ground,
            .chest, .cracked_fragment, .crystal, .crystalline_bud, .cave, .iron_gate, .fog_door, .ladder, .trunk_bridge, .snag_bridge, .rope_bridge, .wood_bridge, .drawbridge, .hook_pole, .brazier, .standing_torch, .wall_torch, .frost_bowl, .ricochet_stone, .explosive_barrel, .minecart, .track_switch, .track_barrier, .rockfall => .interactables,
            inline else => |model| block: {
                if (comptime model.foeKind() != null) break :block .units;
                if (comptime model.sceneryKind()) |kind| {
                    if (comptime @import("breakables.zig").fragile(kind)) break :block .interactables;
                }
                @compileError("missing model group for " ++ @tagName(model));
            },
        };
    }

    pub fn mainPart(kind: placement.Kind) Part {
        return of(kind).parts()[0];
    }

    pub fn foeKind(m: Model) ?foe_kinds.Kind {
        return foe_models.get(m);
    }

    pub fn sceneryKind(m: Model) ?placement.Kind {
        const kind = placement.sameTag(placement.Kind, m) orelse return null;
        return if (kind.scenery()) kind else null;
    }

    pub fn ruin(m: Model) bool {
        return switch (m) {
            .arch, .pier, .wall, .gate => true,
            else => false,
        };
    }

    pub fn leafy(m: Model) bool {
        return m == .tree or m == .bush;
    }

    pub fn scenery(m: Model) bool {
        return m.sceneryKind() != null;
    }

    pub fn generator(m: Model) ?gen.Kind {
        return placement.sameTag(gen.Kind, m);
    }

    pub fn tailored(m: Model) bool {
        return m.parts().len != 0 and m != .hero and m != .floor and m != .crystalline_bud;
    }

    pub fn parts(m: Model) []const Part {
        return switch (m) {
            .fish, .fireflies => &.{},
            .fog_door => &.{ .fog_mist, .fog_sealed },
            .cracked_fragment => &.{.pickup_glow},
            .chest, .mimic => &.{ .chest_wood, .chest_trim },
            .crystal => &.{ .rest_crystal, .rest_glow },
            .iron_gate => &.{.gate_iron},
            .cave => &.{ .cave_stone, .door_vines },
            .cliff_vines => &.{.cliff_vine_leaves},
            .ladder => &.{ .ladder_wood, .ladder_iron },
            .crystalline_bud => &.{ .bud_crystal, .bud_stem, .bud_motes },
            .bird => &.{.plumage},
            .dragonfly => &.{ .dragonfly_body, .dragonfly_wings },
            .rat => &.{.fur},
            .jellyfish => &.{ .jellyfish_bell, .jellyfish_arms },
            .squirrel => &.{ .squirrel_fur, .squirrel_belly },
            .crab => &.{ .crab_shell, .crab_legs, .crab_claws },
            .corruptor => &.{ .corruptor_skin, .corruptor_bulbs },
            .fungal_devourer => &.{ .devourer_hood, .devourer_brain, .devourer_gills, .devourer_roots, .devourer_eyes },
            .split_morel => &.{ .morel_folds, .morel_skull, .morel_flesh, .morel_eyes, .morel_shrooms },
            .fungal_warden => &.{ .neruj_cap, .neruj_spots, .neruj_gills, .neruj_flesh, .neruj_fringe, .neruj_crystal, .neruj_eyes, .neruj_spores },
            .fungal_oaf => &.{ .oaf_cap, .oaf_gills, .oaf_flesh },
            .fungal_ravager => &.{ .ravager_cap, .ravager_flesh },
            .bandit_lord => &.{ .nikol_cloak, .nikol_clothes, .nikol_leather, .nikol_steel, .nikol_eyes },
            .bandit_cutthroat => &.{ .cutthroat_cloak, .cutthroat_clothes, .cutthroat_leather, .cutthroat_steel, .cutthroat_eyes },
            .bandit_crossbowman => &.{ .crossbowman_cloak, .crossbowman_clothes, .crossbowman_leather, .crossbowman_steel, .crossbowman_wood, .crossbowman_eyes },
            .fungal_shambler => &.{ .shambler_bone, .shambler_cap, .shambler_gills, .shambler_shelf, .shambler_spores },
            .bloat => &.{ .sac, .tendrils, .bloat_eye },
            .sporeling => &.{ .sporeling_cap, .sporeling_spots, .sporeling_gills, .sporeling_stem },
            .skeleton_warrior => &.{ .warrior_bone, .warrior_iron, .warrior_shield },
            .fire_imp => &.{ .imp_skin, .imp_horns, .imp_wings },
            .quayside_scavenger => &.{ .scavenger_down, .scavenger_wings, .scavenger_bill, .scavenger_pouch, .scavenger_fangs, .scavenger_eyes, .scavenger_legs },
            .golem => &.{ .mud, .drips },
            .spine_spitter => &.{ .snail_flesh, .snail_shell, .snail_spines },
            .twinned_centipede => &.{ .centipede_shell, .centipede_legs, .centipede_pincers },
            .mother_lantern => &.{ .lantern_head, .lantern_eyes, .lantern_antennae, .lantern_thorax, .lantern_body, .lantern_legs, .lantern_claws, .lantern_tail, .lantern_bulbs, .lantern_hole },
            .larva => &.{ .larva_shell, .larva_head, .larva_lip, .larva_teeth, .larva_legs, .larva_eyes },
            .great_twinned_toad => &.{ .toad_skin, .toad_heads, .toad_belly, .toad_lips, .toad_eyes, .toad_pupils, .toad_warts, .toad_mouth, .toad_tongue, .toad_web, .toad_pads },
            .hero => &.{ .hat, .coat, .cape },
            .pib => &.{ .hide, .trousers },
            .slime => &.{ .gel, .veins },
            .regal_slime => &.{ .regal_gel, .regal_veins, .crown_gold, .crown_crystal },
            .tree => &.{ .bark, .leaves },
            .bush => &.{ .bush_bark, .bush_leaves },
            .snag => &.{.wood},
            .fungal_snag => &.{ .fungal_snag_wood, .fungal_snag_mold, .fungal_snag_shelves, .fungal_snag_caps, .fungal_snag_gills, .fungal_snag_stems },
            .trunk_bridge => &.{ .trunk_bridge_bark, .trunk_bridge_rings },
            .snag_bridge => &.{ .snag_bridge_wood, .snag_bridge_rings },
            .rope_bridge => &.{ .rope_planks, .bridge_rope },
            .wood_bridge => &.{ .wood_planks, .bridge_frame },
            .minecart => &.{ .minecart_wood, .minecart_iron, .minecart_cloth },
            .track_switch => &.{ .switch_iron, .switch_plate, .switch_mark },
            .track_barrier => &.{ .barrier_wood, .barrier_paint },
            .rockfall => &.{.rockfall_rock},
            .mine_track => &.{ .track_rails, .track_ties, .track_ballast, .track_trestle },
            .mine_cavern => &.{ .mine_wall, .mine_floor, .mine_timber, .mine_iron },
            .drawbridge => &.{ .drawbridge_planks, .drawbridge_frame, .drawbridge_posts, .drawbridge_iron, .drawbridge_chains },
            .grass => &.{.blades},
            .arch => &.{.stone},
            .pier => &.{.pier_stone},
            .wall => &.{.wall_stone},
            .gate => &.{.gate_stone},
            .brazier => &.{.bowl},
            .standing_torch => &.{.standing_torch_iron},
            .wall_torch => &.{.wall_torch_iron},
            .frost_bowl => &.{.frost_bowl_iron},
            .floor => &floor_parts,
            .stalagmite => &.{.calcite},
            .rock_shelf => &.{.ledge_stone},
            .basalt_columns => &.{.basalt},
            .basalt_column => &.{.column_basalt},
            .basalt_row => &.{.row_basalt},
            .basalt_trio => &.{.trio_basalt},
            .basalt_stubs => &.{.stubs_basalt},
            .crystal_spire => &.{.spar},
            .crystal_crown => &.{.crown_spar},
            .crystal_cluster => &.{.cluster_spar},
            .crystal_ridge => &.{.ridge_spar},
            .crystal_growth => &.{.prism},
            .floor_crystals => &.{.floor_shard},
            .wall_crystals => &.{.wall_shard},
            .boulder => &.{.boulder_rock},
            .rock => &.{.rock},
            .small_rocks => &.{.pebble},
            .stump => &.{ .stump_bark, .heartwood },
            .tall_grass => &.{.tall_blades},
            .cattails => &.{ .reeds, .cattail_heads },
            .flowers => &.{ .stems, .petals },
            .mushroom_cluster => &.{ .fungus_cap, .fungus_gills, .fungus_stalk },
            .puffballs => &.{.puffball_cap},
            .broadcap => &.{ .broadcap_cap, .broadcap_gills, .broadcap_stalk },
            .bellcap => &.{ .bellcap_cap, .bellcap_gills, .bellcap_stalk },
            .tablecap => &.{ .tablecap_cap, .tablecap_gills, .tablecap_stalk },
            .shipwreck => &.{.wreck_wood},
            .crate => &.{.debris_wood},
            .barrel => &.{.barrel_wood},
            .plank => &.{.plank_wood},
            .floating_crate => &.{.floating_crate_wood},
            .floating_barrel => &.{.floating_barrel_wood},
            .floating_plank => &.{.floating_plank_wood},
            .luido => &.{ .luido_hide, .luido_coat, .luido_trousers, .luido_linen, .luido_scarf, .luido_hat, .luido_trim, .luido_feather, .luido_leather, .luido_brass, .luido_brows, .luido_mustache, .luido_eyes, .luido_bottle, .luido_stool_bark, .luido_stool_seat },
            .wunda => &.{ .wunda_skin, .wunda_hair, .wunda_eyes, .wunda_robe, .wunda_shawl, .wunda_hat, .wunda_trim, .wunda_leather, .wunda_shoes, .wunda_brass, .wunda_cover, .wunda_pages, .wunda_staff },
            .wolf => &.{ .wolf_fur, .wolf_mantle, .wolf_underfur, .wolf_eyes, .wolf_claws, .wolf_blanket, .wolf_harness, .wolf_brass },
            .wagon => &.{ .wagon_timber, .wagon_paint, .wagon_wheels, .wagon_iron, .wagon_canvas, .wagon_cloth, .wagon_goods, .wagon_brass },
            .tent => &.{ .tent_canvas, .tent_hem, .tent_poles, .tent_rope, .tent_bedding },
            .campfire => &.{ .campfire_stones, .campfire_logs, .campfire_poles, .campfire_iron },
            .smoldering_campfire => &.{ .smoldering_stones, .smoldering_logs, .smoldering_ash, .smoldering_embers },
            .lantern_post => &.{ .lantern_post_wood, .lantern_post_iron, .lantern_post_cord },
            .log_seat => &.{ .log_seat_bark, .log_seat_wood, .log_seat_cloth },
            .sack => &.{ .sack_cloth, .sack_cord },
            .weapon_rack => &.{ .weapon_rack_wood, .weapon_rack_steel, .weapon_rack_brass, .weapon_rack_grips, .weapon_rack_paint },
            .goods_table => &.{ .goods_table_wood, .goods_table_cloth, .goods_table_steel, .goods_table_brass, .goods_table_glass, .goods_table_paint },
            .huddled_corpse => &.{ .huddled_corpse_tunic, .huddled_corpse_leather, .huddled_corpse_skin },
            .lying_corpse => &.{ .lying_corpse_tunic, .lying_corpse_leather, .lying_corpse_skin },
            .pointing_corpse => &.{ .pointing_corpse_tunic, .pointing_corpse_leather, .pointing_corpse_skin },
            .huddled_skeleton => &.{.huddled_skeleton_bone},
            .lying_skeleton => &.{.lying_skeleton_bone},
            .pointing_skeleton => &.{.pointing_skeleton_bone},
            .bedroll => &.{ .bedroll_blanket, .bedroll_lining, .bedroll_strap },
            .ricochet_stone => &.{ .ricochet_frame, .ricochet_plate },
            .hook_pole => &.{ .hook_pole_wood, .hook_pole_iron, .hook_pole_wrap, .hook_pole_stone },
            .explosive_barrel => &.{ .explosive_barrel_wood, .explosive_barrel_trim },
            .small_snag => &.{ .small_snag_wood, .small_snag_heartwood },
            .large_tombstone => &.{ .large_tombstone_stone, .large_tombstone_moss },
            .small_tombstone => &.{ .small_tombstone_stone, .small_tombstone_moss },
            .crumbled_tombstone => &.{ .crumbled_tombstone_stone, .crumbled_tombstone_moss },
            .broken_wagon => &.{ .broken_wagon_timber, .broken_wagon_boards, .broken_wagon_wheels, .broken_wagon_iron, .broken_wagon_canvas },
            .candles => &.{ .candles_wax, .candles_wick },
            .melting_candles => &.{ .melting_candles_wax, .melting_candles_wick },
            .candelabra => &.{ .candelabra_metal, .candelabra_wax, .candelabra_wick },
            .ritual_stand => &.{ .ritual_stand_wood, .ritual_stand_cloth, .ritual_stand_gold, .ritual_stand_bowl, .ritual_stand_paper, .ritual_stand_herbs, .ritual_stand_wax, .ritual_stand_wick },
        };
    }
};

const floor_parts = blk: {
    const covers = std.enums.values(terrain.Cover);
    var parts: [covers.len]Part = undefined;
    for (covers, &parts) |cover, *part| part.* = Part.ofCover(cover);
    break :blk parts ++ [_]Part{.cliff};
};

pub const Part = enum {
    hat,
    coat,
    cape,
    hide,
    trousers,
    bark,
    leaves,
    bush_bark,
    bush_leaves,
    wood,
    blades,
    stone,
    pier_stone,
    wall_stone,
    gate_stone,
    bowl,
    standing_torch_iron,
    wall_torch_iron,
    frost_bowl_iron,
    moss,
    sac,
    tendrils,
    gel,
    veins,
    bloat_eye,
    cliff,
    plumage,
    loam,
    dirt,
    dark_dirt,
    light_grass,
    mud,
    drips,
    sand,
    river_gravel,
    red_clay,
    pine_duff,
    dry_grass,
    lichen,
    rock,
    boulder_rock,
    pebble,
    stump_bark,
    heartwood,
    trunk_bridge_bark,
    trunk_bridge_rings,
    snag_bridge_wood,
    snag_bridge_rings,
    tall_blades,
    reeds,
    cattail_heads,
    stems,
    petals,
    fur,
    snail_flesh,
    snail_shell,
    snail_spines,
    wreck_wood,
    debris_wood,
    barrel_wood,
    plank_wood,
    floating_crate_wood,
    floating_barrel_wood,
    floating_plank_wood,
    regal_gel,
    regal_veins,
    crown_gold,
    crown_crystal,
    centipede_shell,
    centipede_legs,
    centipede_pincers,
    chest_wood,
    chest_trim,
    gate_iron,
    cave_stone,
    door_vines,
    cliff_vine_leaves,
    ladder_wood,
    ladder_iron,
    pickup_glow,
    rest_crystal,
    rest_glow,
    bud_crystal,
    bud_stem,
    bud_motes,
    lantern_head,
    lantern_eyes,
    lantern_antennae,
    lantern_thorax,
    lantern_body,
    lantern_legs,
    lantern_claws,
    lantern_tail,
    lantern_bulbs,
    lantern_hole,
    larva_shell,
    larva_head,
    larva_lip,
    larva_teeth,
    larva_legs,
    larva_eyes,
    fungus_cap,
    fungus_gills,
    fungus_stalk,
    puffball_cap,
    broadcap_cap,
    broadcap_gills,
    broadcap_stalk,
    bellcap_cap,
    bellcap_gills,
    bellcap_stalk,
    tablecap_cap,
    tablecap_gills,
    tablecap_stalk,
    toad_skin,
    toad_heads,
    toad_belly,
    toad_lips,
    toad_eyes,
    toad_pupils,
    toad_warts,
    toad_mouth,
    toad_tongue,
    toad_web,
    toad_pads,
    fog_mist,
    fog_sealed,
    rope_planks,
    bridge_rope,
    wood_planks,
    bridge_frame,
    drawbridge_planks,
    drawbridge_frame,
    drawbridge_posts,
    drawbridge_iron,
    drawbridge_chains,
    sporeling_cap,
    sporeling_spots,
    sporeling_gills,
    sporeling_stem,
    fungal_dirt,
    dark_fungal_dirt,
    imp_skin,
    imp_horns,
    imp_wings,
    scavenger_down,
    scavenger_wings,
    scavenger_bill,
    scavenger_pouch,
    scavenger_fangs,
    scavenger_eyes,
    scavenger_legs,
    warrior_bone,
    warrior_iron,
    warrior_shield,
    calcite,
    ledge_stone,
    basalt,
    column_basalt,
    row_basalt,
    trio_basalt,
    stubs_basalt,
    spar,
    crown_spar,
    cluster_spar,
    ridge_spar,
    prism,
    floor_shard,
    wall_shard,
    corruptor_skin,
    corruptor_bulbs,
    devourer_hood,
    devourer_brain,
    devourer_gills,
    devourer_roots,
    devourer_eyes,
    morel_folds,
    morel_skull,
    morel_flesh,
    morel_eyes,
    morel_shrooms,
    neruj_cap,
    neruj_spots,
    neruj_gills,
    neruj_flesh,
    neruj_fringe,
    neruj_crystal,
    neruj_eyes,
    neruj_spores,
    oaf_cap,
    oaf_gills,
    oaf_flesh,
    ravager_cap,
    ravager_flesh,
    shambler_bone,
    shambler_cap,
    shambler_gills,
    shambler_shelf,
    shambler_spores,
    nikol_cloak,
    nikol_clothes,
    nikol_leather,
    nikol_steel,
    nikol_eyes,
    cutthroat_cloak,
    cutthroat_clothes,
    cutthroat_leather,
    cutthroat_steel,
    cutthroat_eyes,
    crossbowman_cloak,
    crossbowman_clothes,
    crossbowman_leather,
    crossbowman_steel,
    crossbowman_wood,
    crossbowman_eyes,
    luido_hide,
    luido_coat,
    luido_trousers,
    luido_linen,
    luido_scarf,
    luido_hat,
    luido_trim,
    luido_feather,
    luido_leather,
    luido_brass,
    luido_brows,
    luido_mustache,
    luido_eyes,
    luido_bottle,
    luido_stool_bark,
    luido_stool_seat,
    wunda_skin,
    wunda_hair,
    wunda_eyes,
    wunda_robe,
    wunda_shawl,
    wunda_hat,
    wunda_trim,
    wunda_leather,
    wunda_shoes,
    wunda_brass,
    wunda_cover,
    wunda_pages,
    wunda_staff,
    wolf_fur,
    wolf_mantle,
    wolf_underfur,
    wolf_eyes,
    wolf_claws,
    wolf_blanket,
    wolf_harness,
    wolf_brass,
    wagon_timber,
    wagon_paint,
    wagon_wheels,
    wagon_iron,
    wagon_canvas,
    wagon_cloth,
    wagon_goods,
    wagon_brass,
    tent_canvas,
    tent_hem,
    tent_poles,
    tent_rope,
    tent_bedding,
    campfire_stones,
    campfire_logs,
    campfire_poles,
    campfire_iron,
    lantern_post_wood,
    lantern_post_iron,
    lantern_post_cord,
    log_seat_bark,
    log_seat_wood,
    log_seat_cloth,
    sack_cloth,
    sack_cord,
    weapon_rack_wood,
    weapon_rack_steel,
    weapon_rack_brass,
    weapon_rack_grips,
    weapon_rack_paint,
    goods_table_wood,
    goods_table_cloth,
    goods_table_steel,
    goods_table_brass,
    goods_table_glass,
    goods_table_paint,
    bedroll_blanket,
    bedroll_lining,
    bedroll_strap,
    hook_pole_wood,
    hook_pole_iron,
    hook_pole_wrap,
    hook_pole_stone,
    fungal_snag_wood,
    fungal_snag_mold,
    fungal_snag_shelves,
    fungal_snag_caps,
    fungal_snag_gills,
    fungal_snag_stems,
    ricochet_frame,
    ricochet_plate,
    explosive_barrel_wood,
    explosive_barrel_trim,
    huddled_corpse_tunic,
    huddled_corpse_leather,
    huddled_corpse_skin,
    lying_corpse_tunic,
    lying_corpse_leather,
    lying_corpse_skin,
    pointing_corpse_tunic,
    pointing_corpse_leather,
    pointing_corpse_skin,
    huddled_skeleton_bone,
    lying_skeleton_bone,
    pointing_skeleton_bone,
    dragonfly_body,
    dragonfly_wings,
    jellyfish_bell,
    jellyfish_arms,
    squirrel_fur,
    squirrel_belly,
    crab_shell,
    crab_legs,
    crab_claws,
    smoldering_stones,
    smoldering_logs,
    smoldering_ash,
    smoldering_embers,
    small_snag_wood,
    small_snag_heartwood,
    large_tombstone_stone,
    large_tombstone_moss,
    small_tombstone_stone,
    small_tombstone_moss,
    crumbled_tombstone_stone,
    crumbled_tombstone_moss,
    broken_wagon_timber,
    broken_wagon_boards,
    broken_wagon_wheels,
    broken_wagon_iron,
    broken_wagon_canvas,
    candles_wax,
    candles_wick,
    melting_candles_wax,
    melting_candles_wick,
    candelabra_metal,
    candelabra_wax,
    candelabra_wick,
    ritual_stand_wood,
    ritual_stand_cloth,
    ritual_stand_gold,
    ritual_stand_bowl,
    ritual_stand_paper,
    ritual_stand_herbs,
    ritual_stand_wax,
    ritual_stand_wick,
    minecart_wood,
    minecart_iron,
    minecart_cloth,
    switch_iron,
    switch_plate,
    switch_mark,
    barrier_wood,
    barrier_paint,
    rockfall_rock,
    track_rails,
    track_ties,
    track_ballast,
    track_trestle,
    mine_wall,
    mine_floor,
    mine_timber,
    mine_iron,

    pub fn savedPart(p: Part) Part {
        return switch (p) {
            .fungus_cap, .puffball_cap, .broadcap_cap, .bellcap_cap, .tablecap_cap => .fungus_cap,
            .fungus_gills, .broadcap_gills, .bellcap_gills, .tablecap_gills => .fungus_gills,
            .fungus_stalk, .broadcap_stalk, .bellcap_stalk, .tablecap_stalk => .fungus_stalk,
            .spar, .crown_spar, .cluster_spar, .ridge_spar => .spar,
            .basalt, .column_basalt, .row_basalt, .trio_basalt, .stubs_basalt => .basalt,
            .boulder_rock, .rock => .rock,
            .bark, .bush_bark, .trunk_bridge_bark => .bark,
            .leaves, .bush_leaves => .leaves,
            .wood, .snag_bridge_wood => .wood,
            .heartwood, .trunk_bridge_rings, .snag_bridge_rings => .heartwood,
            .stone, .pier_stone, .wall_stone, .gate_stone => .stone,
            .bowl, .standing_torch_iron, .wall_torch_iron, .frost_bowl_iron => .bowl,
            .debris_wood, .barrel_wood, .plank_wood, .floating_crate_wood, .floating_barrel_wood, .floating_plank_wood => .debris_wood,
            else => p,
        };
    }

    pub fn name(p: Part) [:0]const u8 {
        return switch (p) {
            .rope_planks, .wood_planks, .drawbridge_planks => "Planks",
            .bridge_rope => "Rope",
            .bridge_frame, .drawbridge_frame => "Frame",
            .drawbridge_posts => "Posts",
            .minecart_wood => "Boards",
            .minecart_iron => "Iron",
            .minecart_cloth => "Cloth",
            .switch_iron => "Iron",
            .switch_plate => "Plate",
            .switch_mark => "Arrow",
            .barrier_wood => "Boards",
            .barrier_paint => "Stripes",
            .rockfall_rock => "Rock",
            .track_rails => "Rails",
            .track_ties => "Ties",
            .track_ballast => "Ballast",
            .track_trestle => "Trestle",
            .mine_wall => "Walls",
            .mine_floor => "Floor",
            .mine_timber => "Timber",
            .mine_iron => "Iron",
            .drawbridge_iron => "Iron",
            .drawbridge_chains => "Chains",
            .sporeling_cap => "Cap",
            .huddled_corpse_skin, .lying_corpse_skin, .pointing_corpse_skin => "Skin",
            .huddled_corpse_leather, .lying_corpse_leather, .pointing_corpse_leather => "Leather",
            .huddled_corpse_tunic, .lying_corpse_tunic, .pointing_corpse_tunic => "Tunic",
            .warrior_bone, .huddled_skeleton_bone, .lying_skeleton_bone, .pointing_skeleton_bone => "Bone",
            .warrior_iron => "Axe",
            .warrior_shield => "Shield",
            .sporeling_spots => "Spots",
            .sporeling_gills => "Gills",
            .sporeling_stem => "Stem",
            .imp_skin => "Skin",
            .imp_horns => "Horns",
            .imp_wings => "Wings",
            .scavenger_down => "Down",
            .scavenger_wings => "Flight feathers",
            .scavenger_bill => "Bill",
            .scavenger_pouch => "Bare skin",
            .scavenger_fangs => "Fangs",
            .scavenger_eyes => "Eyes",
            .scavenger_legs => "Legs",
            .plumage => "Plumage",
            .dragonfly_body => "Body",
            .dragonfly_wings => "Wings",
            .jellyfish_bell => "Bell",
            .jellyfish_arms => "Arms and tentacles",
            .squirrel_fur => "Fur",
            .squirrel_belly => "Belly",
            .crab_shell => "Shell",
            .crab_legs => "Legs",
            .crab_claws => "Claws",
            .luido_hide => "Hide",
            .luido_coat => "Greatcoat",
            .luido_trousers => "Trousers",
            .luido_linen => "Shirt",
            .luido_scarf => "Scarf",
            .luido_hat => "Hat",
            .luido_trim => "Trim",
            .luido_feather => "Feather",
            .luido_leather => "Leather",
            .luido_brass => "Brass",
            .luido_brows => "Brows",
            .luido_mustache => "Mustache",
            .luido_eyes => "Eyes",
            .luido_bottle => "Bottle",
            .luido_stool_bark => "Stool bark",
            .luido_stool_seat => "Stool seat",
            .wunda_skin => "Skin",
            .wunda_hair => "Hair",
            .wunda_eyes => "Eyes",
            .wunda_robe => "Robe",
            .wunda_shawl => "Shawl",
            .wunda_hat => "Hat",
            .wunda_trim => "Trim",
            .wunda_leather => "Leather",
            .wunda_shoes => "Shoes",
            .wunda_brass => "Brass",
            .wunda_cover => "Tome",
            .wunda_pages => "Pages",
            .wunda_staff => "Staff",
            .wolf_fur => "Fur",
            .wolf_mantle => "Mantle",
            .wolf_underfur => "Underfur",
            .wolf_eyes => "Eyes",
            .wolf_claws => "Nose and claws",
            .wolf_blanket => "Blanket",
            .wolf_harness => "Harness",
            .wolf_brass => "Fittings",
            .wagon_timber => "Timber",
            .wagon_paint => "Side boards",
            .wagon_wheels => "Wheels",
            .wagon_iron => "Iron",
            .wagon_canvas => "Canvas",
            .wagon_cloth => "Rugs and sacks",
            .wagon_goods => "Goods",
            .wagon_brass => "Fittings",
            .tent_canvas => "Canvas",
            .tent_hem => "Hem and patches",
            .tent_poles => "Poles and pegs",
            .tent_rope => "Ropes",
            .tent_bedding => "Bedding",
            .campfire_stones => "Stones",
            .campfire_logs => "Logs",
            .campfire_poles => "Tripod",
            .campfire_iron => "Kettle",
            .smoldering_stones => "Stones",
            .smoldering_logs => "Charred logs",
            .smoldering_ash => "Ash",
            .smoldering_embers => "Embers",
            .small_snag_wood => "Wood",
            .small_snag_heartwood => "Heartwood",
            .large_tombstone_stone => "Stone",
            .large_tombstone_moss => "Moss",
            .small_tombstone_stone => "Stone",
            .small_tombstone_moss => "Moss",
            .crumbled_tombstone_stone => "Stone",
            .crumbled_tombstone_moss => "Moss",
            .broken_wagon_timber => "Timber",
            .broken_wagon_boards => "Side boards",
            .broken_wagon_wheels => "Wheels",
            .broken_wagon_iron => "Iron",
            .broken_wagon_canvas => "Canvas and sack",
            .candles_wax => "Wax",
            .candles_wick => "Wicks",
            .melting_candles_wax => "Wax",
            .melting_candles_wick => "Wicks",
            .candelabra_metal => "Metal",
            .candelabra_wax => "Wax",
            .candelabra_wick => "Wicks",
            .ritual_stand_wood => "Wood",
            .ritual_stand_cloth => "Cloth",
            .ritual_stand_gold => "Gold",
            .ritual_stand_bowl => "Stone bowl",
            .ritual_stand_paper => "Papers",
            .ritual_stand_herbs => "Herbs",
            .ritual_stand_wax => "Wax",
            .ritual_stand_wick => "Wicks",
            .lantern_post_wood => "Post",
            .lantern_post_iron => "Lantern",
            .lantern_post_cord => "Cord and stones",
            .log_seat_bark => "Bark",
            .log_seat_wood => "Seat",
            .log_seat_cloth => "Cushion",
            .sack_cloth => "Cloth",
            .sack_cord => "Cord",
            .weapon_rack_wood => "Frame",
            .weapon_rack_steel => "Steel",
            .weapon_rack_brass => "Brass",
            .weapon_rack_grips => "Grips",
            .weapon_rack_paint => "Shield",
            .goods_table_wood => "Timber",
            .goods_table_cloth => "Cloth",
            .goods_table_steel => "Steel",
            .goods_table_brass => "Brass",
            .goods_table_glass => "Bottles",
            .goods_table_paint => "Paint",
            .bedroll_blanket => "Blanket",
            .bedroll_lining => "Lining",
            .bedroll_strap => "Straps",
            .ricochet_frame => "Frame",
            .ricochet_plate => "Plate",
            .hook_pole_wood => "Post",
            .hook_pole_iron => "Iron",
            .hook_pole_wrap => "Wrap",
            .hook_pole_stone => "Stones",
            .fungal_snag_wood => "Wood",
            .fungal_snag_mold => "Mold",
            .fungal_snag_shelves => "Shelves",
            .fungal_snag_caps => "Caps",
            .fungal_snag_gills => "Gills",
            .fungal_snag_stems => "Stems",
            .toad_skin => "Skin",
            .toad_heads => "Heads",
            .toad_belly => "Belly",
            .toad_lips => "Lips",
            .toad_eyes => "Irises",
            .toad_pupils => "Pupils",
            .toad_warts => "Warts and ridges",
            .toad_mouth => "Mouths",
            .toad_tongue => "Tongues",
            .toad_web => "Webbing",
            .toad_pads => "Toe pads",
            .fur => "Fur",
            .snail_flesh => "Flesh",
            .snail_shell => "Shell",
            .snail_spines => "Spines",
            .centipede_shell => "Shell",
            .centipede_legs => "Legs",
            .centipede_pincers => "Pincers",
            .lantern_head => "Head",
            .lantern_eyes => "Eyes",
            .lantern_antennae => "Antennae",
            .lantern_thorax => "Thorax",
            .lantern_body => "Body",
            .lantern_legs => "Legs",
            .lantern_claws => "Claws",
            .lantern_tail => "Tail",
            .corruptor_skin => "Skin",
            .devourer_hood => "Skull",
            .devourer_brain => "Crystal bases",
            .devourer_gills => "Flesh",
            .devourer_roots => "Horns and claws",
            .devourer_eyes => "Crystals",
            .morel_folds => "Puffball",
            .morel_skull => "Skull",
            .morel_flesh => "Flesh",
            .morel_eyes => "Eyes",
            .morel_shrooms => "Exploding mushrooms",
            .neruj_cap => "Cap",
            .neruj_spots => "Bumps",
            .neruj_gills => "Gills",
            .neruj_flesh => "Flesh",
            .neruj_fringe => "Fringe",
            .neruj_crystal => "Crystal",
            .neruj_eyes => "Eyes",
            .neruj_spores => "Spores",
            .oaf_cap => "Oyster cap",
            .oaf_gills => "Gills",
            .ravager_cap => "Chanterelle cap",
            .oaf_flesh, .ravager_flesh => "Flesh",
            .shambler_bone => "Bone",
            .shambler_cap => "Horn, trumpet and foot",
            .shambler_gills => "Gills",
            .shambler_shelf => "Shelves",
            .shambler_spores => "Spores",
            .nikol_cloak, .cutthroat_cloak, .crossbowman_cloak => "Cloak",
            .nikol_clothes, .cutthroat_clothes, .crossbowman_clothes => "Clothes",
            .nikol_leather, .cutthroat_leather, .crossbowman_leather => "Leather",
            .nikol_steel, .cutthroat_steel, .crossbowman_steel => "Steel",
            .nikol_eyes, .cutthroat_eyes, .crossbowman_eyes => "Eyes",
            .crossbowman_wood => "Stock",
            .corruptor_bulbs, .lantern_bulbs => "Bulbs",
            .lantern_hole => "Hole",
            .larva_shell => "Shell",
            .larva_head => "Head",
            .larva_lip => "Lip",
            .larva_teeth => "Teeth",
            .larva_legs => "Legs",
            .larva_eyes => "Eyes",
            .regal_gel => "Gel",
            .regal_veins => "Veins",
            .crown_gold => "Crown",
            .crown_crystal => "Crown crystal",
            .mud => "Mud",
            .drips => "Drips",
            .bloat_eye => "Eye",
            .sac => "Gas sac",
            .tendrils => "Tendrils",
            .gel => "Gel",
            .veins => "Veins",
            .hat => "Hat",
            .coat => "Coat",
            .cape => "Cape",
            .hide => "Hide",
            .trousers => "Trousers",
            .bark, .bush_bark, .trunk_bridge_bark => "Bark",
            .leaves, .bush_leaves => "Leaves",
            .wood, .snag_bridge_wood => "Wood",
            .blades => "Blades",
            .stone, .pier_stone, .wall_stone, .gate_stone => "Stone",
            .bowl, .frost_bowl_iron => "Bowl",
            .standing_torch_iron, .wall_torch_iron => "Iron",
            .moss => "Moss",
            .cliff => "Cliff",
            .loam => "Loamy tufts",
            .dirt => "Dirt",
            .dark_dirt => "Dark dirt",
            .light_grass => "Light grass",
            .sand => "Sand",
            .river_gravel => "River gravel",
            .red_clay => "Red clay",
            .pine_duff => "Pine duff",
            .dry_grass => "Dry grass",
            .lichen => "Lichen",
            .fungal_dirt => "Fungal dirt",
            .dark_fungal_dirt => "Dark fungal dirt",
            .calcite => "Calcite",
            .ledge_stone => "Layers",
            .basalt, .column_basalt, .row_basalt, .trio_basalt, .stubs_basalt => "Basalt",
            .spar, .crown_spar, .cluster_spar, .ridge_spar, .prism, .floor_shard, .wall_shard => "Crystals",
            .boulder_rock, .rock => "Rock",
            .pebble => "Pebbles",
            .stump_bark => "Bark",
            .heartwood, .trunk_bridge_rings, .snag_bridge_rings => "Rings",
            .tall_blades => "Blades",
            .reeds => "Reeds",
            .cattail_heads => "Heads",
            .stems => "Stems",
            .petals => "Petals",
            .wreck_wood, .debris_wood, .barrel_wood, .plank_wood, .floating_crate_wood, .floating_barrel_wood, .floating_plank_wood, .explosive_barrel_wood => "Timber",
            .chest_wood, .ladder_wood => "Wood",
            .chest_trim, .explosive_barrel_trim => "Trim",
            .gate_iron, .ladder_iron => "Iron",
            .fog_mist => "Unsealed",
            .fog_sealed => "Sealed",
            .cave_stone => "Stone",
            .door_vines, .cliff_vine_leaves => "Vines",
            .pickup_glow, .rest_glow => "Glow",
            .rest_crystal, .bud_crystal => "Crystal",
            .bud_stem => "Plant",
            .bud_motes => "Motes",
            .fungus_cap, .puffball_cap, .broadcap_cap, .bellcap_cap, .tablecap_cap => "Caps",
            .fungus_gills, .broadcap_gills, .bellcap_gills, .tablecap_gills => "Gills",
            .fungus_stalk, .broadcap_stalk, .bellcap_stalk, .tablecap_stalk => "Stem",
        };
    }

    pub fn procedural(p: Part) bool {
        return switch (part_models.get(p)) {
            .tree, .bush, .snag, .fungal_snag, .grass => true,
            else => false,
        };
    }

    pub fn varied(p: Part) bool {
        const model = part_models.get(p);
        return switch (model) {
            .trunk_bridge, .snag_bridge, .great_twinned_toad, .brazier, .standing_torch, .wall_torch, .frost_bowl => true,
            else => p.procedural() or model.ruin() or model.scenery(),
        };
    }

    pub fn layered(p: Part) bool {
        return p == .cliff;
    }

    pub fn fogDoor(p: Part) bool {
        return part_models.get(p) == .fog_door;
    }

    pub fn stool(p: Part) bool {
        return p == .luido_stool_bark or p == .luido_stool_seat;
    }

    pub fn crystal(p: Part) bool {
        return switch (part_models.get(p)) {
            .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge, .crystal_growth, .floor_crystals, .wall_crystals => true,
            else => false,
        };
    }

    pub fn staged(p: Part) bool {
        return p.fogDoor() or p.stool() or p == .neruj_spores or p == .shambler_spores or p == .morel_shrooms or p == .ladder_iron;
    }

    pub fn colorOnly(p: Part) bool {
        return switch (p) {
            .pickup_glow, .rest_crystal, .rest_glow, .bud_crystal, .bud_stem, .bud_motes, .lantern_eyes, .lantern_bulbs, .larva_eyes, .corruptor_bulbs, .morel_eyes, .morel_shrooms, .neruj_crystal, .neruj_eyes, .neruj_spores, .shambler_spores, .nikol_eyes, .cutthroat_eyes, .crossbowman_eyes => true,
            else => false,
        };
    }

    pub fn cover(p: Part) ?terrain.Cover {
        return placement.sameTag(terrain.Cover, p);
    }

    pub fn ofCover(c: terrain.Cover) Part {
        return placement.sameTag(Part, c).?;
    }

    pub fn tufts(p: Part) f32 {
        return if (p.cover()) |c| cover_looks.get(c).tufts else 0;
    }

    pub fn pigment(p: Part) u24 {
        return switch (p) {
            .rope_planks => 0xa87749,
            .fungal_snag_wood => 0x655850,
            .fungal_snag_mold => 0x8f8387,
            .fungal_snag_shelves => 0xa9683f,
            .fungal_snag_caps => 0x7c4a5c,
            .fungal_snag_gills => 0xcbb28c,
            .fungal_snag_stems => 0xb8a58c,
            .bridge_rope => 0xd5ab67,
            .wood_planks => 0xad8054,
            .bridge_frame => 0x674532,
            .minecart_wood => 0x7a5a42,
            .minecart_iron => 0x6f7479,
            .minecart_cloth => 0x8e3b34,
            .switch_iron => 0x767d80,
            .switch_plate => 0xd8c9a0,
            .switch_mark => 0xb8452e,
            .barrier_wood => 0xc2a474,
            .barrier_paint => 0xb8452e,
            .rockfall_rock => 0xa98a68,
            .track_rails => 0x8b8f92,
            .track_ties => 0x6b4f3a,
            .track_ballast => 0x65564a,
            .track_trestle => 0x75573d,
            .mine_wall => 0x795a40,
            .mine_floor => 0x8a6a4a,
            .mine_timber => 0x6d4f38,
            .mine_iron => 0x5a4c42,
            .drawbridge_planks => 0x9b704a,
            .drawbridge_frame => 0x5d3f33,
            .drawbridge_posts => 0x70503c,
            .drawbridge_iron => 0x6b747d,
            .drawbridge_chains => 0x99a3a8,
            .sporeling_cap => 0x6950c9,
            .huddled_skeleton_bone, .lying_skeleton_bone, .pointing_skeleton_bone => 0xb2a789,
            .huddled_corpse_skin, .lying_corpse_skin, .pointing_corpse_skin => 0x958269,
            .huddled_corpse_leather, .lying_corpse_leather, .pointing_corpse_leather => 0x503831,
            .huddled_corpse_tunic => 0x52626b,
            .lying_corpse_tunic => 0x783f35,
            .pointing_corpse_tunic => 0x827047,
            .warrior_bone => 0xb2a789,
            .warrior_iron => 0x3e3e45,
            .warrior_shield => 0x5b3029,
            .sporeling_spots => 0xb6d6ff,
            .sporeling_gills => 0x9975ce,
            .sporeling_stem => 0xd4c8f1,
            .imp_skin => 0x50343d,
            .imp_horns => 0xad7857,
            .imp_wings => 0xa04731,
            .scavenger_down => 0x9c9484,
            .scavenger_wings => 0x4a4650,
            .scavenger_bill => 0x957a4c,
            .scavenger_pouch => 0xa5655c,
            .scavenger_fangs => 0xd8caa0,
            .scavenger_eyes => 0x271535,
            .scavenger_legs => 0x6e6658,
            .plumage => 0xf6f3e9,
            .dragonfly_body => 0x3f8088,
            .dragonfly_wings => 0xb9c4b6,
            .jellyfish_bell => 0xa58ce0,
            .jellyfish_arms => 0xe8709c,
            .squirrel_fur => 0x8d5536,
            .squirrel_belly => 0xdcc9a6,
            .crab_shell => 0xa9503a,
            .crab_legs => 0xb97b58,
            .crab_claws => 0xc96846,
            .luido_hide => 0xa67062,
            .luido_coat => 0x37585c,
            .luido_trousers => 0x56565d,
            .luido_linen => 0x9a8d73,
            .luido_scarf => 0x7c423c,
            .luido_hat => 0x574258,
            .luido_trim => 0x957543,
            .luido_feather => 0x5f7a50,
            .luido_leather => 0x574034,
            .luido_brass => 0xa98343,
            .luido_brows => 0x60463a,
            .luido_mustache => 0x32211f,
            .luido_eyes => 0x91744a,
            .luido_bottle => 0x445244,
            .luido_stool_bark => 0x503d38,
            .luido_stool_seat => 0x836f56,
            .wunda_skin => 0x9d7863,
            .wunda_hair => 0x6e4436,
            .wunda_eyes => 0x768c7c,
            .wunda_robe => 0x513b46,
            .wunda_shawl => 0x423f4b,
            .wunda_hat => 0x484150,
            .wunda_trim => 0x756043,
            .wunda_leather => 0x523c33,
            .wunda_shoes => 0x6b4a34,
            .wunda_brass => 0xa98343,
            .wunda_cover => 0x344242,
            .wunda_pages => 0xb4a687,
            .wunda_staff => 0x614e43,
            .wolf_fur => 0x6e6760,
            .wolf_mantle => 0x4a474a,
            .wolf_underfur => 0x908374,
            .wolf_eyes => 0xc39749,
            .wolf_claws => 0x312b34,
            .wolf_blanket => 0x655648,
            .wolf_harness => 0x563c32,
            .wolf_brass => 0x8e7241,
            .wagon_timber => 0x6b5240,
            .wagon_paint => 0x445250,
            .wagon_wheels => 0x654f3c,
            .wagon_iron => 0x43434e,
            .wagon_canvas => 0x8f836a,
            .wagon_cloth => 0x634f49,
            .wagon_goods => 0x7d573f,
            .wagon_brass => 0x8a6f42,
            .tent_canvas => 0x91856c,
            .tent_hem => 0x5e4f46,
            .tent_poles => 0x564238,
            .tent_rope => 0x8e7d5d,
            .tent_bedding => 0x4b575d,
            .campfire_stones => 0x6a6766,
            .campfire_logs => 0x523f37,
            .campfire_poles => 0x564238,
            .campfire_iron => 0x43434e,
            .smoldering_stones => 0x756963,
            .smoldering_logs => 0x392c31,
            .smoldering_ash => 0x918580,
            .smoldering_embers => 0xd84c20,
            .small_snag_wood => 0x6b5c4f,
            .small_snag_heartwood => 0x94805f,
            .large_tombstone_stone => 0x73747a,
            .large_tombstone_moss => 0x4d5a3e,
            .small_tombstone_stone => 0x7d776d,
            .small_tombstone_moss => 0x515a3d,
            .crumbled_tombstone_stone => 0x6e6f70,
            .crumbled_tombstone_moss => 0x4a573d,
            .broken_wagon_timber => 0x5f4a3b,
            .broken_wagon_boards => 0x6d5a52,
            .broken_wagon_wheels => 0x6a5240,
            .broken_wagon_iron => 0x57504f,
            .broken_wagon_canvas => 0x9b8a6c,
            .candles_wax => 0xb7b0a6,
            .candles_wick => 0x3a2b33,
            .melting_candles_wax => 0xa79c8c,
            .melting_candles_wick => 0x3a2b33,
            .candelabra_metal => 0x8d6f41,
            .candelabra_wax => 0xb3aca2,
            .candelabra_wick => 0x3a2b33,
            .ritual_stand_wood => 0x4f3a35,
            .ritual_stand_cloth => 0x582c3c,
            .ritual_stand_gold => 0xb0873c,
            .ritual_stand_bowl => 0x6f6d70,
            .ritual_stand_paper => 0xaba595,
            .ritual_stand_herbs => 0x5f7040,
            .ritual_stand_wax => 0xb1aa9f,
            .ritual_stand_wick => 0x3a2b33,
            .lantern_post_wood => 0x594439,
            .lantern_post_iron => 0x46434a,
            .lantern_post_cord => 0x776f5c,
            .log_seat_bark => 0x503d38,
            .log_seat_wood => 0x836f56,
            .log_seat_cloth => 0x59494d,
            .sack_cloth => 0x7e6e54,
            .sack_cord => 0x655543,
            .weapon_rack_wood => 0x71563f,
            .weapon_rack_steel => 0x97a3a6,
            .weapon_rack_brass => 0xa98343,
            .weapon_rack_grips => 0x5a3b31,
            .weapon_rack_paint => 0x6d3a3a,
            .goods_table_wood => 0x7a5e44,
            .goods_table_cloth => 0x5d4a63,
            .goods_table_steel => 0x97a3a6,
            .goods_table_brass => 0xa98343,
            .goods_table_glass => 0x4e6f69,
            .goods_table_paint => 0x6d3a3a,
            .bedroll_blanket => 0x4b575d,
            .bedroll_lining => 0x877b64,
            .bedroll_strap => 0x574034,
            .ricochet_frame => 0x7f8480,
            .ricochet_plate => 0xc9d3d4,
            .hook_pole_wood => 0x6d5040,
            .hook_pole_iron => 0x7d868c,
            .hook_pole_wrap => 0xb5532f,
            .hook_pole_stone => 0x7b7469,
            .fur => 0x7b6d62,
            .snail_flesh => 0x777e61,
            .snail_shell => 0x907357,
            .snail_spines => 0xd5c3a1,
            .centipede_shell => 0x824940,
            .centipede_legs => 0xad7352,
            .centipede_pincers => 0x634237,
            .lantern_head => 0x6d7b80,
            .lantern_eyes => 0x8dffe0,
            .lantern_antennae => 0x97a093,
            .lantern_thorax => 0x8d8d80,
            .lantern_body => 0xc4bfa8,
            .lantern_legs => 0x80796a,
            .lantern_claws => 0x6a777c,
            .lantern_tail => 0x5c6a71,
            .lantern_bulbs => 0x9dffd2,
            .corruptor_skin => 0x554862,
            .neruj_cap => 0x5c2529,
            .neruj_spots => 0xb2362c,
            .neruj_gills => 0x6b3d4a,
            .neruj_flesh => 0xb3a184,
            .neruj_fringe => 0x8a4a3c,
            .neruj_crystal => 0x58cfe0,
            .neruj_eyes => 0xffd45a,
            .neruj_spores => 0x4f86ff,
            .oaf_cap => 0x6d6a78,
            .oaf_gills => 0xc2b08f,
            .ravager_cap => 0xa06d34,
            .oaf_flesh, .ravager_flesh => 0xa3927a,
            .shambler_bone => 0xb2a789,
            .nikol_cloak => 0x66303a,
            .nikol_clothes => 0x3b4254,
            .nikol_leather => 0x5a4030,
            .nikol_steel => 0xa9b2b8,
            .nikol_eyes => 0xff5a3c,
            .cutthroat_cloak => 0x695b3c,
            .cutthroat_clothes => 0x4a4038,
            .cutthroat_leather => 0x6b4a34,
            .cutthroat_steel => 0xa3adb0,
            .crossbowman_cloak => 0x41575a,
            .crossbowman_clothes => 0x54483c,
            .crossbowman_leather => 0x63452f,
            .crossbowman_steel => 0x98a2a8,
            .crossbowman_wood => 0x7a5232,
            .cutthroat_eyes, .crossbowman_eyes => 0xffc14d,
            .shambler_cap => 0xa3596b,
            .shambler_gills => 0xd8b08f,
            .shambler_shelf => 0x80593d,
            .shambler_spores => 0xff5f86,
            .corruptor_bulbs => 0xe9f58c,
            .devourer_hood => 0xe3c594,
            .devourer_brain => 0xab688a,
            .devourer_gills => 0x479c96,
            .devourer_roots => 0xb58b61,
            .devourer_eyes => 0xffb339,
            .morel_folds => 0xd45b45,
            .morel_skull => 0xe3bb87,
            .morel_flesh => 0xc1996e,
            .morel_eyes => 0x9cffce,
            .morel_shrooms => Part.neruj_crystal.pigment(),
            .lantern_hole => 0x4b3c30,
            .larva_shell => 0x71838a,
            .larva_head => 0xb8b29a,
            .larva_lip => 0xd2c4ab,
            .larva_teeth => 0xf2ecd6,
            .larva_legs => 0x59625f,
            .larva_eyes => Part.lantern_eyes.pigment(),
            .toad_skin => 0x20716e,
            .toad_heads => 0x227673,
            .toad_belly => 0xeee1b9,
            .toad_lips => 0x64a593,
            .toad_eyes => 0xd8824a,
            .toad_pupils => 0x552542,
            .toad_warts => 0x458f7d,
            .toad_mouth => 0x582242,
            .toad_tongue => 0xd65776,
            .toad_web => 0x81ac8c,
            .toad_pads => 0x93bfa1,
            .mud => 0x7a6450,
            .drips => 0x4f3e2f,
            .bloat_eye => 0xc9ffc2,
            .sac => 0xa97098,
            .tendrils => 0x382037,
            .gel => 0x84d0b6,
            .veins => 0xc28cae,
            .regal_gel => Part.gel.pigment(),
            .regal_veins => Part.veins.pigment(),
            .crown_gold => 0xdca244,
            .crown_crystal => 0x399bde,
            .hat => 0xb09ab8,
            .coat => 0x9a82a3,
            .cape => 0x91a273,
            .hide => 0xe8899a,
            .trousers => 0x8e9bb0,
            .bark, .bush_bark, .trunk_bridge_bark => 0x472e31,
            .leaves, .bush_leaves => 0x6ab86f,
            .wood, .snag_bridge_wood => 0x655b55,
            .blades => 0x98b37f,
            .stone, .pier_stone, .wall_stone, .gate_stone => 0x8b9286,
            .bowl, .standing_torch_iron, .wall_torch_iron, .frost_bowl_iron => 0x505753,
            .moss => 0x474b3a,
            .cliff => 0x795237,
            .loam => 0x4f4a33,
            .dirt => 0x6a5541,
            .dark_dirt => 0x33291f,
            .light_grass => 0x66753f,
            .sand => 0xc1aa7e,
            .river_gravel => 0x89857a,
            .red_clay => 0xa16b50,
            .pine_duff => 0x71583f,
            .dry_grass => 0xa29761,
            .lichen => 0x889176,
            .fungal_dirt => 0x985961,
            .dark_fungal_dirt => 0x512e41,
            .calcite => 0xb59d80,
            .ledge_stone => 0x947966,
            .basalt, .column_basalt, .row_basalt, .trio_basalt, .stubs_basalt => 0x696479,
            .spar, .crown_spar, .cluster_spar, .ridge_spar, .prism, .floor_shard, .wall_shard => 0x69b7b0,
            .boulder_rock, .rock, .pebble => 0x8a867c,
            .stump_bark => 0x5b4434,
            .heartwood, .trunk_bridge_rings, .snag_bridge_rings => 0xb49470,
            .tall_blades => 0x8fac68,
            .reeds => 0x6e9150,
            .cattail_heads => 0x6b472c,
            .stems => 0x5d8c46,
            .petals => 0xf0cf62,
            .wreck_wood => 0x917252,
            .debris_wood, .barrel_wood, .plank_wood, .floating_crate_wood, .floating_barrel_wood, .floating_plank_wood => 0xa17d53,
            .explosive_barrel_wood => 0xb0342c,
            .explosive_barrel_trim => 0xe9e2d2,
            .chest_wood => 0xa87c50,
            .chest_trim => 0xf1e28a,
            .gate_iron => 0x727c81,
            .fog_mist => 0xdaf5ff,
            .fog_sealed => 0xfd8447,
            .cave_stone => 0x77776d,
            .door_vines, .cliff_vine_leaves => 0x66844c,
            .ladder_wood => 0x6e5539,
            .ladder_iron => 0x727c81,
            .pickup_glow => 0xffffff,
            .rest_crystal => 0x618cbc,
            .rest_glow => 0xa5cef5,
            .bud_crystal => 0x6ab7f4,
            .bud_stem => 0x71985b,
            .bud_motes => 0xa1dcff,
            .fungus_cap, .puffball_cap, .broadcap_cap, .bellcap_cap, .tablecap_cap => 0xa97e55,
            .fungus_gills, .broadcap_gills, .bellcap_gills, .tablecap_gills => 0xb9a587,
            .fungus_stalk, .broadcap_stalk, .bellcap_stalk, .tablecap_stalk => 0xbda987,
        };
    }

    pub fn onHero(p: Part) bool {
        return @intFromEnum(p) < hero_parts;
    }

    pub fn band(p: Part) Band {
        const i: Band = @intFromEnum(p);
        return if (p.onHero()) first_cloth_band + i else prop_band_start + i - hero_parts;
    }

    pub fn texCoord(p: Part) f32 {
        return bandOffset(p.band());
    }

    pub fn color(p: Part) rl.Color {
        return hexColor(p.pigment(), 255);
    }

    // Cells per hero paper unit or per metre elsewhere, doubled at slider midpoint.
    pub fn density(p: Part) u8 {
        if (p.onHero()) return 23;
        return if (p.cover() != null) 9 else 11;
    }

    fn polished(p: Part) bool {
        return switch (p) {
            .luido_brass, .wunda_brass, .wolf_brass, .wagon_iron, .wagon_brass, .campfire_iron, .lantern_post_iron, .weapon_rack_steel, .weapon_rack_brass, .goods_table_steel, .goods_table_brass, .ricochet_plate, .hook_pole_iron, .drawbridge_iron, .drawbridge_chains, .minecart_iron, .switch_iron, .candelabra_metal, .ritual_stand_gold, .nikol_steel, .cutthroat_steel, .crossbowman_steel => true,
            else => false,
        };
    }

    fn defaults(p: Part) Material {
        var m = Material.fromPigment(p.pigment());
        m.shininess = switch (p) {
            .sac, .snail_shell, .snail_spines => neutral,
            .sporeling_cap => 86,
            .neruj_cap => 96,
            .oaf_cap, .ravager_cap, .shambler_cap => 72,
            .corruptor_skin => 148,
            .morel_folds => 118,
            .imp_horns => 56,
            .dragonfly_body => 140,
            .dragonfly_wings => 96,
            .jellyfish_bell => 168,
            .crab_shell, .crab_claws => 132,
            .spar, .crown_spar, .cluster_spar, .ridge_spar, .prism, .floor_shard, .wall_shard => 123,
            .warrior_iron => 212,
            .toad_skin => 154,
            .toad_heads => 164,
            .toad_belly => 109,
            .toad_lips => 183,
            .toad_eyes => 220,
            .toad_pupils => 220,
            .toad_warts => 149,
            .toad_mouth => 132,
            .toad_tongue => 194,
            .toad_web => 121,
            .toad_pads => 167,
            .luido_leather => 60,
            .luido_eyes => 150,
            .luido_bottle => 190,
            .wunda_eyes => 140,
            .wunda_leather, .wunda_shoes => 60,
            .wunda_cover => 50,
            .wolf_eyes => 190,
            .wolf_claws => 150,
            .wolf_harness => 70,
            .wagon_goods => 70,
            .track_rails, .mine_iron => 150,
            .goods_table_glass => 190,
            .bedroll_strap => 40,
            .candles_wax, .melting_candles_wax, .candelabra_wax, .ritual_stand_wax => 70,
            else => 0,
        };
        if (p.polished()) {
            m.shininess = 245;
            m.metalness = 210;
        }
        if (p == .warrior_iron) m.metalness = 52;
        if (p == .ricochet_plate) m.metalness = 120;
        if (p.cover()) |c| {
            const look = cover_looks.get(c);
            m.pattern = look.pattern;
            m.variance = look.variance;
            if (look.smoothness) |s| m.smoothness = s;
            if (look.size) |s| m.size = s;
            return m;
        }
        switch (p.savedPart()) {
            .hat => m.pattern = .ash,
            .coat => m.pattern = .peat,
            .cape => m.pattern = .moss,
            .corruptor_skin, .morel_folds, .neruj_cap, .oaf_cap, .ravager_cap, .shambler_cap, .toad_skin, .toad_heads, .toad_warts => {
                m.pattern = .mottled;
                m.variance = 43;
            },
            .stone => {
                m.pattern = .brick;
                m.variance = 34;
            },
            .mud => {
                m.pattern = .pebbles;
                m.variance = 24;
            },
            .snail_flesh, .snail_shell, .snail_spines, .centipede_shell, .centipede_legs, .centipede_pincers, .lantern_head, .lantern_antennae, .lantern_thorax, .lantern_body, .lantern_legs, .lantern_claws, .lantern_tail, .lantern_hole, .larva_shell, .larva_head, .larva_lip, .larva_teeth, .larva_legs, .neruj_gills, .neruj_flesh, .neruj_fringe, .morel_skull, .morel_flesh, .devourer_hood, .devourer_roots, .devourer_gills, .devourer_brain, .devourer_eyes, .oaf_gills, .oaf_flesh, .ravager_flesh, .shambler_gills, .shambler_shelf => {
                m.pattern = .ash;
                m.variance = 32;
            },
            .spar, .prism, .floor_shard, .wall_shard => {
                m.variance = 6;
                m.smoothness = 87;
                if (p.savedPart() == .spar) {
                    m.hue_low = 104;
                    m.hue_high = 176;
                    m.value_low = 112;
                    m.value_high = 142;
                }
            },
            .calcite, .ledge_stone, .basalt, .rock, .pebble => {
                m.pattern = .pebbles;
                m.variance = 30;
            },
            .imp_skin, .imp_horns, .imp_wings => {
                m.pattern = if (p == .imp_skin) .mottled else .flaked;
                m.variance = 78;
                m.size = 63;
            },
            .scavenger_down, .scavenger_wings, .scavenger_pouch, .scavenger_legs => {
                m.pattern = if (p == .scavenger_down or p == .scavenger_wings) .flaked else .mottled;
                m.variance = 52;
                m.size = 40;
            },
            .fungal_snag_wood => {
                m.pattern = .wood_grain;
                m.variance = 40;
            },
            .fungal_snag_mold => {
                m.pattern = .mottled;
                m.variance = 46;
            },
            .fungal_snag_shelves, .fungal_snag_caps, .fungal_snag_gills, .fungal_snag_stems, .fungus_cap, .fungus_gills, .fungus_stalk, .sporeling_cap, .sporeling_spots, .sporeling_gills, .sporeling_stem => {
                m.pattern = .ash;
                m.variance = 15;
            },
            .bridge_rope => {
                m.pattern = .herringbone;
                m.variance = 30;
            },
            .explosive_barrel_trim => {
                m.pattern = .wood_grain;
                m.variance = 14;
            },
            .rope_planks, .wood_planks, .bridge_frame, .drawbridge_planks, .drawbridge_frame, .drawbridge_posts, .stump_bark, .heartwood, .wreck_wood, .debris_wood, .explosive_barrel_wood => {
                m.pattern = .wood_grain;
                m.variance = 36;
            },
            .luido_hide, .wolf_harness => {
                m.pattern = .mottled;
                m.variance = 26;
            },
            .luido_coat, .wunda_robe, .nikol_cloak, .cutthroat_cloak, .crossbowman_cloak => {
                m.pattern = .twill;
                m.variance = 30;
            },
            .luido_trousers => {
                m.pattern = .twill;
                m.variance = 24;
            },
            .luido_linen, .nikol_clothes, .cutthroat_clothes, .crossbowman_clothes => {
                m.pattern = .crosshatch;
                m.variance = 18;
            },
            .luido_scarf, .wagon_cloth, .goods_table_cloth, .ritual_stand_cloth, .minecart_cloth => {
                m.pattern = .herringbone;
                m.variance = 34;
            },
            .luido_hat => {
                m.pattern = .ash;
                m.variance = 30;
            },
            .luido_leather, .wunda_leather, .wunda_shoes, .weapon_rack_grips, .nikol_leather, .cutthroat_leather, .crossbowman_leather => {
                m.pattern = .mottled;
                m.variance = 30;
            },
            .luido_brows, .luido_mustache, .luido_feather, .wolf_claws => m.variance = 10,
            .luido_bottle, .wunda_skin => m.variance = 8,
            .wunda_hair => {
                m.pattern = .wood_grain;
                m.variance = 24;
            },
            .wunda_shawl => {
                m.pattern = .crosshatch;
                m.variance = 36;
            },
            .wunda_hat => {
                m.pattern = .ash;
                m.variance = 32;
            },
            .luido_trim, .wunda_trim, .wunda_pages => m.variance = 14,
            .wunda_cover => {
                m.pattern = .mottled;
                m.variance = 28;
            },
            .wunda_staff, .campfire_logs, .smoldering_logs, .lantern_post_wood, .weapon_rack_wood, .goods_table_wood, .hook_pole_wood, .small_snag_wood, .broken_wagon_timber, .broken_wagon_boards, .broken_wagon_wheels, .ritual_stand_wood, .crossbowman_wood, .minecart_wood, .barrier_wood, .track_ties, .track_trestle, .mine_timber => {
                m.pattern = .wood_grain;
                m.variance = 40;
            },
            .wolf_fur, .wolf_mantle => {
                m.pattern = .rough_grass;
                m.variance = 34;
            },
            .wolf_underfur => {
                m.pattern = .rough_grass;
                m.variance = 26;
            },
            .wolf_blanket => {
                m.pattern = .twill;
                m.variance = 34;
            },
            .wolf_brass, .wagon_brass => m.variance = 12,
            .wagon_timber, .wagon_wheels, .tent_poles, .campfire_poles => {
                m.pattern = .wood_grain;
                m.variance = 38;
            },
            .wagon_paint => {
                m.pattern = .wood_grain;
                m.variance = 30;
            },
            .wagon_canvas, .tent_canvas, .broken_wagon_canvas => {
                m.pattern = .twill;
                m.variance = 26;
            },
            .wagon_goods, .weapon_rack_paint, .goods_table_paint => m.variance = 18,
            .tent_hem => {
                m.pattern = .twill;
                m.variance = 28;
            },
            .tent_rope => {
                m.pattern = .herringbone;
                m.variance = 26;
            },
            .tent_bedding, .log_seat_cloth, .bedroll_blanket, .huddled_corpse_tunic, .lying_corpse_tunic, .pointing_corpse_tunic => {
                m.pattern = .crosshatch;
                m.variance = 28;
            },
            .large_tombstone_stone, .small_tombstone_stone, .crumbled_tombstone_stone, .ritual_stand_bowl, .rockfall_rock, .mine_wall => {
                m.pattern = .pitted;
                m.variance = 34;
            },
            .large_tombstone_moss, .small_tombstone_moss, .crumbled_tombstone_moss => {
                m.pattern = .moss;
                m.variance = 40;
            },
            .candles_wax, .melting_candles_wax, .candelabra_wax, .ritual_stand_wax => {
                m.pattern = .ash;
                m.variance = 14;
            },
            .broken_wagon_iron => {
                m.pattern = .mottled;
                m.variance = 48;
            },
            .ritual_stand_paper, .ritual_stand_herbs => {
                m.pattern = .ash;
                m.variance = 20;
            },
            .campfire_stones, .smoldering_stones, .mine_floor, .track_ballast => {
                m.pattern = .pebbles;
                m.variance = 34;
            },
            .lantern_post_cord, .hook_pole_stone => {
                m.pattern = .pebbles;
                m.variance = 26;
            },
            .luido_stool_bark, .log_seat_bark => {
                m.pattern = .wood_grain;
                m.variance = 44;
            },
            .luido_stool_seat, .log_seat_wood, .small_snag_heartwood => {
                m.pattern = .wood_grain;
                m.variance = 34;
            },
            .sack_cloth => {
                m.pattern = .crosshatch;
                m.variance = 30;
            },
            .sack_cord => {
                m.pattern = .herringbone;
                m.variance = 24;
            },
            .bedroll_lining, .hook_pole_wrap => {
                m.pattern = .twill;
                m.variance = 22;
            },
            .ricochet_frame => {
                m.pattern = .mottled;
                m.variance = 30;
            },
            .bedroll_strap, .huddled_corpse_leather, .lying_corpse_leather, .pointing_corpse_leather => {
                m.pattern = .mottled;
                m.variance = 24;
            },
            else => m.variance = 0,
        }
        return m;
    }
};

// Clumps per metre. Zero leaves the cover flat.
const CoverLook = struct { tufts: f32 = 0, edge_scale: [2]u8, pattern: Pattern, variance: u8, smoothness: ?u8 = null, size: ?u8 = null };

pub const cover_looks = std.EnumArray(terrain.Cover, CoverLook).init(.{
    .moss = .{ .edge_scale = .{ 5, 5 }, .pattern = .moss, .variance = 11 },
    .loam = .{ .tufts = 1.3, .edge_scale = .{ 12, 3 }, .pattern = .moss, .variance = 26 },
    .dirt = .{ .edge_scale = .{ 3, 3 }, .pattern = .pebbles, .variance = 40 },
    .dark_dirt = .{ .edge_scale = .{ 3, 3 }, .pattern = .peat, .variance = 30 },
    .light_grass = .{ .tufts = 2.1, .edge_scale = .{ 12, 3 }, .pattern = .rough_grass, .variance = 30 },
    .sand = .{ .edge_scale = .{ 2, 4 }, .pattern = .ash, .variance = 35, .smoothness = 190, .size = 53 },
    .river_gravel = .{ .edge_scale = .{ 10, 10 }, .pattern = .pebbles, .variance = 87, .smoothness = 96, .size = 77 },
    .red_clay = .{ .edge_scale = .{ 3, 3 }, .pattern = .peat, .variance = 34, .smoothness = 220, .size = 145 },
    .pine_duff = .{ .edge_scale = .{ 4, 13 }, .pattern = .wood_grain, .variance = 62, .smoothness = 145, .size = 65 },
    .dry_grass = .{ .tufts = 1.7, .edge_scale = .{ 12, 3 }, .pattern = .rough_grass, .variance = 55, .smoothness = 160, .size = 83 },
    .lichen = .{ .edge_scale = .{ 5, 5 }, .pattern = .moss, .variance = 49, .smoothness = 202, .size = 145 },
    .fungal_dirt = .{ .edge_scale = .{ 7, 6 }, .pattern = .pitted, .variance = 78, .smoothness = 136, .size = 91 },
    .dark_fungal_dirt = .{ .edge_scale = .{ 6, 8 }, .pattern = .mottled, .variance = 94, .smoothness = 153, .size = 111 },
});

pub const part_models = part_layout.owners;
const part_layout = blk: {
    @setEvalBranchQuota(10_000);
    var owners = std.EnumArray(Part, Model).initUndefined();
    var slots = std.EnumArray(Part, u8).initUndefined();
    var assigned = std.EnumSet(Part).initEmpty();
    for (std.enums.values(Model)) |model| {
        for (model.parts(), 0..) |part, slot| {
            if (assigned.contains(part)) {
                if (model != .mimic) @compileError("editable part belongs to multiple models");
                if (slots.get(part) != slot)
                    @compileError("shared part must use its original fitting slot");
                continue;
            }
            owners.set(part, model);
            slots.set(part, @intCast(slot));
            assigned.insert(part);
        }
    }
    if (assigned.count() != std.meta.fields(Part).len) @compileError("editable part is missing its model");
    break :blk .{ .owners = owners, .slots = slots };
};

pub const first_cloth_band: u8 = 1;
pub const golem_tooth_band: u8 = 4;
pub const steel_band: u8 = 5;
pub const band_stride: u8 = 8;
pub const Band = u16;

pub fn bandAt(u: f32) i32 {
    return @intFromFloat(@floor(u / band_stride + 0.5));
}

pub fn partAt(u: f32) ?Part {
    const b = bandAt(u);
    if (b >= first_cloth_band and b < first_cloth_band + hero_parts) return @enumFromInt(b - first_cloth_band);
    if (b >= prop_band_start and b < prop_band_start + part_count - hero_parts) return @enumFromInt(b - prop_band_start + hero_parts);
    return null;
}

pub fn bandOffset(band: Band) f32 {
    return @floatFromInt(@as(u32, band) * band_stride);
}

pub fn sampledBandUV(band: Band, sample: [2]u8) rl.Vector2 {
    return .init(bandOffset(band) + unit(sample[0]), unit(sample[1]));
}

pub fn withinBand(u: f32) f32 {
    const edge = 0.49 * @as(f32, band_stride);
    if (@abs(u) <= edge) return u;
    return @abs(@mod(u - edge, 4 * edge) - 2 * edge) - edge;
}

test "a pattern coordinate stays in its band however far a part reaches" {
    for (0..400) |i| {
        const u = 0.1 * (@as(f32, @floatFromInt(i)) - 200);
        try std.testing.expectEqual(@as(i32, eye_glow_band), bandAt(bandOffset(eye_glow_band) + withinBand(u)));
        try std.testing.expect(@abs(withinBand(u + 0.1) - withinBand(u)) < 0.1001);
        if (@abs(u) < 3.9) try std.testing.expectEqual(u, withinBand(u));
    }
}

pub fn variationSample(seed: u64) [2]u8 {
    return .{ @truncate(seed >> 8), @truncate(seed >> 16) };
}

pub const neutral_sample = [2]u8{ neutral, neutral };

pub fn hexColor(hex: u24, alpha: u8) rl.Color {
    return .{ .r = @truncate(hex >> 16), .g = @truncate(hex >> 8), .b = @truncate(hex), .a = alpha };
}

pub fn hexRgb(hex: u24) [3]f32 {
    const color = hexColor(hex, 255);
    return .{ unit(color.r), unit(color.g), unit(color.b) };
}

pub fn hexOf(c: rl.Color) u24 {
    return (@as(u24, c.r) << 16) | (@as(u24, c.g) << 8) | c.b;
}

pub fn blendHex(a: u24, b: u24, t: f32) u24 {
    return hexOf(rl.colorLerp(hexColor(a, 255), hexColor(b, 255), std.math.clamp(t, 0, 1)));
}
pub const hero_parts: u8 = Model.hero.parts().len;
pub const prop_band_start: u8 = 6;
pub const part_count = std.meta.fields(Part).len;
pub const eye_glow_band = prop_band_start + part_count - hero_parts;
// Above the eye's 0–1 V range, this tag emits vertex color day and night.
pub const own_glow: f32 = 2;
comptime {
    if (golem_tooth_band < first_cloth_band + hero_parts or golem_tooth_band >= prop_band_start or golem_tooth_band == steel_band) @compileError("golem teeth share a material band");
    if (steel_band >= first_cloth_band and steel_band < first_cloth_band + hero_parts) @compileError("steel shares a cloth band");
    if (steel_band >= prop_band_start) @compileError("steel shares a scene band");
    for (Model.hero.parts(), 0..) |p, i| if (@intFromEnum(p) != i) @compileError("hero parts must lead the part list");
    if (max_cuts + solid_parts.len > @as(usize, uncut_alpha) + 1) @compileError("a solid part's cut must fit below the alphas that name the uncut parts");
}

pub const stains = [_][3]f32{
    .{ 0.41, 0.36, 0.32 }, .{ 0.64, 0.59, 0.52 },
    .{ 0.88, 0.83, 0.74 }, .{ 1.10, 1.05, 0.93 },
};
pub const ink_levels = stains.len;
pub const ink_neutral: f32 = 0.82;
pub const ink_variance: f32 = 1.38;

test "minified ink preserves each tile's color across its repeated cells" {
    for (std.enums.values(Pattern)) |pattern| {
        var counts = [_]usize{0} ** ink_levels;
        for (0..tile_side) |y| for (0..tile_side) |x| {
            counts[pattern.pixel(x + 3, y + 5)] += 1;
        };
        for (pattern.meanInk(), 0..) |mean, component| {
            var expected: f32 = 0;
            for (counts, stains) |count, stain| expected += @as(f32, @floatFromInt(count)) * stain[component];
            try std.testing.expectApproxEqAbs(expected / (tile_side * tile_side), mean, 0.000001);
        }
    }
}

pub const FlameMode = enum(u8) { coal, stream, orb, tongue, brazier };
pub const grade_luma = @import("render_target.zig").rec709_weights;

pub const Slider = enum {
    hue,
    saturation,
    contrast,
    brightness,
    red,
    green,
    blue,
    smoothness,
    variance,
    size,
    hue_low,
    hue_high,
    value_low,
    value_high,
    spacing,
    banding,
    waviness,
    grit,
    metalness,
    shininess,

    pub fn name(s: Slider) [:0]const u8 {
        return switch (s) {
            .smoothness => "Smoothness",
            .variance => "Shade variance",
            .size => "Pixel size",
            .hue => "Hue shift",
            .saturation => "Saturation",
            .contrast => "Contrast",
            .brightness => "Brightness",
            .hue_low => "Minimum hue shift",
            .hue_high => "Maximum hue shift",
            .value_low => "Minimum brightness",
            .value_high => "Maximum brightness",
            .red => "Red",
            .green => "Green",
            .blue => "Blue",
            .spacing => "Band spacing",
            .banding => "Band contrast",
            .waviness => "Band waviness",
            .grit => "Grit",
            .metalness => "Metalness",
            .shininess => "Shininess",
        };
    }

    pub fn isRgb(s: Slider) bool {
        return std.mem.indexOfScalar(Slider, &rgb_sliders, s) != null;
    }

    pub fn isGrade(s: Slider) bool {
        return std.mem.indexOfScalar(Slider, &grade_sliders, s) != null;
    }

    pub fn isStrata(s: Slider) bool {
        return std.mem.indexOfScalar(Slider, &strata_sliders, s) != null;
    }

    const degrees = " deg";
    pub const ValueText = text_format.Format("{d}{s}", .{ i32, degrees.len });

    pub fn valueText(s: Slider, value: u8, buf: *ValueText.Buffer) [:0]const u8 {
        if (s.isRgb()) return ValueText.print(buf, .{ value, "" });
        if (s.isStrata()) return ValueText.print(buf, .{ @intFromFloat(@round(Strata.factor(s, value) * 100)), "%" });
        const amount = signedUnit(value);
        const shown: struct { f32, []const u8 } = switch (s) {
            .hue, .hue_low, .hue_high => .{ amount * 180, degrees },
            .saturation, .contrast => .{ (1 + amount) * 100, "%" },
            .brightness, .value_low, .value_high => .{ amount * 100, "%" },
            .smoothness, .variance, .size, .metalness, .shininess => .{ unit(value) * 100, "%" },
            .red, .green, .blue, .spacing, .banding, .waviness, .grit => unreachable,
        };
        return ValueText.print(buf, .{ @intFromFloat(@round(shown[0])), shown[1] });
    }
};

pub const grade_sliders = [_]Slider{ .hue, .saturation, .contrast, .brightness };
pub const rgb_sliders = [_]Slider{ .red, .green, .blue };
pub const texture_sliders = [_]Slider{ .smoothness, .variance, .size };
pub const finish_sliders = [_]Slider{ .metalness, .shininess };
pub const strata_sliders = [_]Slider{ .spacing, .banding, .waviness, .grit };
const range_pairs = [_][2]Slider{ .{ .hue_low, .hue_high }, .{ .value_low, .value_high } };
pub const variation_sliders = blk: {
    var flat: [2 * range_pairs.len]Slider = undefined;
    for (range_pairs, 0..) |pair, i| flat[2 * i ..][0..2].* = pair;
    break :blk flat;
};

comptime {
    var seen = std.EnumSet(Slider).initEmpty();
    for (grade_sliders ++ rgb_sliders ++ texture_sliders ++ finish_sliders ++ variation_sliders ++ strata_sliders) |slider| {
        if (seen.contains(slider)) @compileError("Repeated slider: " ++ @tagName(slider));
        seen.insert(slider);
    }
    for (std.enums.values(Slider)) |slider| {
        if (!seen.contains(slider)) @compileError("Ungrouped slider: " ++ @tagName(slider));
    }
}

pub const grade_rows = 3;

pub fn colorBasis(angle: f32, saturation: f32) [grade_rows][3]f32 {
    const c = @cos(angle);
    const t = (1 - c) / 3;
    const s = @sin(angle) / @sqrt(@as(f32, 3));
    var rows = [grade_rows][3]f32{ .{ t + c, t - s, t + s }, .{ t + s, t + c, t - s }, .{ t - s, t + s, t + c } };
    for (&rows) |*row| for (row, grade_luma) |*channel_value, luma| {
        channel_value.* = std.math.lerp(luma, channel_value.*, saturation);
    };
    return rows;
}

pub const VariationRange = extern struct { hue_low: f32, hue_high: f32, value_low: f32, value_high: f32 };
pub const Material = struct {
    pub const blank: Material = .{ .red = 0, .green = 0, .blue = 0 };
    pattern: Pattern = .ash,
    smoothness: u8 = 0,
    variance: u8 = 185,
    size: u8 = neutral,
    red: u8,
    green: u8,
    blue: u8,
    hue: u8 = neutral,
    saturation: u8 = neutral,
    contrast: u8 = neutral,
    brightness: u8 = neutral,
    hue_low: u8 = neutral,
    hue_high: u8 = neutral,
    value_low: u8 = neutral,
    value_high: u8 = neutral,
    metalness: u8 = 0,
    shininess: u8 = 0,

    pub fn fromPigment(hex: u24) Material {
        const c = hexColor(hex, 255);
        return .{ .red = c.r, .green = c.g, .blue = c.b };
    }

    pub fn resetGrade(m: *Material) void {
        for (grade_sliders) |slider| m.channel(slider).* = neutral;
    }

    // The shaders apply these same affine rows to every painted texel.
    pub fn grade(m: Material) [grade_rows]rl.Vector4 {
        const gain = 1 + signedUnit(m.contrast);
        const bias = (1 - gain) * 0.5 + signedUnit(m.brightness);
        var rows: [grade_rows]rl.Vector4 = undefined;
        for (colorBasis(signedUnit(m.hue) * std.math.pi, 1 + signedUnit(m.saturation)), &rows) |row, *out| {
            out.* = .init(gain * row[0], gain * row[1], gain * row[2], bias);
        }
        return rows;
    }

    pub fn dye(m: Material) rl.Color {
        return rl.Color.init(m.red, m.green, m.blue, 255);
    }

    pub fn dyeUnit(m: Material) [3]f32 {
        return .{ unit(m.red), unit(m.green), unit(m.blue) };
    }

    pub fn hsv(m: Material) rl.Vector3 {
        var out = rl.colorToHSV(m.dye());
        // raylib gives black a NaN hue.
        if (std.math.isNan(out.x)) out.x = 0;
        return out;
    }

    pub fn variationRange(m: Material) VariationRange {
        return .{
            .hue_low = 0.5 * signedUnit(m.hue_low),
            .hue_high = 0.5 * signedUnit(m.hue_high),
            .value_low = signedUnit(m.value_low),
            .value_high = signedUnit(m.value_high),
        };
    }

    pub fn variantChip(m: Material, hue_sample: f32, value_sample: f32) rl.Color {
        const base = m.hsv();
        const range = m.variationRange();
        const angle = @mod(base.x + 360 * std.math.lerp(range.hue_low, range.hue_high, hue_sample), 360);
        const c = rl.colorFromHSV(angle, base.y, 1);
        const value = base.z * (1 + std.math.lerp(range.value_low, range.value_high, value_sample));
        return m.adjusted(.{ unit(c.r) * value, unit(c.g) * value, unit(c.b) * value });
    }

    pub fn setChannel(m: *Material, slider: Slider, value: u8) void {
        m.channel(slider).* = value;
        const Edited = struct {
            slider: Slider,
            fn owns(e: @This(), s: Slider) bool {
                return s == e.slider;
            }
        };
        m.orderRanges(Edited{ .slider = slider });
    }

    pub fn orderRanges(m: *Material, owner: anytype) void {
        for (range_pairs) |pair| {
            const low = m.channel(pair[0]);
            const high = m.channel(pair[1]);
            if (low.* <= high.*) continue;
            const low_owned = owner.owns(pair[0]);
            const high_owned = owner.owns(pair[1]);
            if (low_owned and !high_owned) low.* = high.* else if (high_owned and !low_owned) high.* = low.* else std.mem.swap(u8, low, high);
        }
    }

    pub fn colorChip(m: Material) rl.Color {
        return m.adjusted(m.dyeUnit());
    }

    fn adjusted(m: Material, rgb: [3]f32) rl.Color {
        const color = gradeBytes(m.grade(), rgb);
        return rl.Color.init(color[0], color[1], color[2], 255);
    }

    pub fn inks(m: Material, part: Part) [ink_levels]rl.Color {
        var result: [ink_levels]rl.Color = undefined;
        for (&result, 0..) |*ink, level| ink.* = m.swatch(part, @intCast(level));
        return result;
    }

    pub fn textureVariance(m: Material, part: Part) f32 {
        const amount = unit(m.variance);
        return if (part_models.get(part) == .mother_lantern) amount * std.math.lerp(@as(f32, 0.25), 1, amount) else amount;
    }

    fn swatch(m: Material, part: Part, level: u8) rl.Color {
        var color: [3]f32 = undefined;
        for (m.dyeUnit(), stains[level], &color) |channel_value, stain, *out| {
            const factor = std.math.lerp(ink_neutral, stain, ink_variance * m.textureVariance(part));
            out.* = channel_value * factor / (if (part.onHero()) @as(f32, 1) else ink_neutral);
        }
        return m.adjusted(color);
    }

    pub fn channel(m: *Material, s: Slider) *u8 {
        return fieldOf(m, s);
    }
};

fn fieldOf(owner: anytype, s: Slider) *u8 {
    inline for (std.meta.fields(Slider)) |field| {
        if (comptime @hasField(@TypeOf(owner.*), field.name)) {
            if (s == @field(Slider, field.name)) return &@field(owner, field.name);
        }
    }
    unreachable;
}

pub const Strata = struct {
    spacing: u8 = neutral,
    banding: u8 = neutral,
    waviness: u8 = neutral,
    grit: u8 = neutral,

    pub fn channel(s: *Strata, slider: Slider) *u8 {
        return fieldOf(s, slider);
    }

    pub fn factor(slider: Slider, value: u8) f32 {
        const amount = signedUnit(value);
        return if (slider == .spacing) std.math.exp2(spacing_octaves * amount) else 1 + amount;
    }

    pub const Factors = extern struct { spacing: f32, banding: f32, waviness: f32, grit: f32 };

    pub fn factors(s: Strata) Factors {
        var out: Factors = undefined;
        inline for (strata_sliders) |slider| @field(out, @tagName(slider)) = factor(slider, @field(s, @tagName(slider)));
        return out;
    }
};
const spacing_octaves: f32 = 1.5;

pub const WaterLook = struct {
    reflection: f32 = 100,
    refraction: f32 = 100,
    ripples: f32 = 100,
    fade_height: f32 = 4,

    comptime {
        for (std.meta.fields(WaterLook)) |field| {
            if (!@hasField(Control, field.name)) @compileError("Missing water control for " ++ field.name);
        }
    }

    pub const Control = enum {
        reflection,
        refraction,
        ripples,
        fade_height,

        pub fn label(c: Control) [:0]const u8 {
            return switch (c) {
                .reflection => "Reflection",
                .refraction => "Refraction",
                .ripples => "Ripple strength",
                .fade_height => "Fade height",
            };
        }

        pub fn range(c: Control) liquids.Range {
            return switch (c) {
                .refraction => .{ .lo = 0, .hi = 100, .step = 1 },
                .reflection, .ripples => .{ .lo = 0, .hi = 150, .step = 1 },
                .fade_height => .{ .lo = 0.5, .hi = 16, .step = 0.1 },
            };
        }

        pub const ValueBuffer = text_format.Shared(blk: {
            var formats: [std.enums.values(Control).len]type = undefined;
            for (std.enums.values(Control), &formats) |c, *T| T.* = ValueText(c);
            break :blk formats;
        });

        fn ValueText(comptime c: Control) type {
            return text_format.Format(c.valueFormat(), .{f32});
        }

        pub fn valueText(control: Control, buf: *ValueBuffer, value: f32) [:0]const u8 {
            return switch (control) {
                inline else => |c| ValueText(c).print(buf, .{value}),
            };
        }

        fn valueFormat(comptime c: Control) []const u8 {
            return switch (c) {
                .reflection, .refraction, .ripples => "{d:.0}%",
                .fade_height => "{d:.1} m",
            };
        }

        pub fn channel(c: Control, look: anytype) @TypeOf(&look.reflection) {
            return switch (c) {
                inline else => |tag| &@field(look, @tagName(tag)),
            };
        }
    };

    pub const Factors = extern struct {
        reflection: f32,
        refraction: f32,
        ripples: f32,
    };

    pub fn factors(w: WaterLook) Factors {
        var out: Factors = undefined;
        inline for (@typeInfo(Factors).@"struct".fields) |field| @field(out, field.name) = @field(w, field.name) / 100;
        return out;
    }
};

pub fn channel(looks: *Looks, part: Part, s: Slider) *u8 {
    return if (s.isStrata()) looks.strata.channel(s) else material(looks, part).channel(s);
}

pub fn valueOf(looks: Looks, part: Part, s: Slider) u8 {
    var copy = looks;
    return channel(&copy, part, s).*;
}

pub const Looks = blk: {
    @setEvalBranchQuota(10_000);
    const shared = [_]std.builtin.Type.StructField{
        lookField("generators", gen.Recipes{}),
        lookField("strata", Strata{}),
        lookField("water", WaterLook{}),
        lookField("liquids", liquids.Liquids{}),
    };
    var fields: [part_count + shared.len]std.builtin.Type.StructField = undefined;
    for (std.enums.values(Part), fields[0..part_count]) |part, *field| field.* = lookField(@tagName(part), part.defaults());
    fields[part_count..].* = shared;
    break :blk @Type(.{ .@"struct" = .{ .layout = .auto, .fields = &fields, .decls = &.{}, .is_tuple = false } });
};

fn lookField(comptime name: [:0]const u8, comptime default: anytype) std.builtin.Type.StructField {
    const T = @TypeOf(default);
    const value: T = default;
    return .{ .name = name, .type = T, .default_value_ptr = &value, .is_comptime = false, .alignment = @alignOf(T) };
}

pub fn material(looks: *Looks, part: Part) *Material {
    return switch (part) {
        inline else => |p| &@field(looks, @tagName(p)),
    };
}

pub fn materialOf(looks: Looks, part: Part) Material {
    return switch (part) {
        inline else => |p| @field(looks, @tagName(p)),
    };
}

pub const ColorLook = struct {
    gain: [3]f32,
    grade: [grade_rows]rl.Vector4,

    pub fn of(part: Part, m: Material) ColorLook {
        const base = part.color();
        return .{
            .gain = .{
                @as(f32, @floatFromInt(m.red)) / @as(f32, @floatFromInt(base.r)),
                @as(f32, @floatFromInt(m.green)) / @as(f32, @floatFromInt(base.g)),
                @as(f32, @floatFromInt(m.blue)) / @as(f32, @floatFromInt(base.b)),
            },
            .grade = m.grade(),
        };
    }

    pub fn apply(look: ColorLook, color: rl.Color) rl.Color {
        const graded = gradeBytes(look.grade, .{ unit(color.r) * look.gain[0], unit(color.g) * look.gain[1], unit(color.b) * look.gain[2] });
        return .init(graded[0], graded[1], graded[2], color.a);
    }
};

fn gradeBytes(rows: [grade_rows]rl.Vector4, rgb: [3]f32) [grade_rows]u8 {
    var bytes: [grade_rows]u8 = undefined;
    for (rows, &bytes) |row, *out| out.* = @import("calc.zig").toByte(row.x * rgb[0] + row.y * rgb[1] + row.z * rgb[2] + row.w);
    return bytes;
}

pub const MaterialEdit = union(enum) {
    pattern: Pattern,
    reset_grade,
    slider: struct { which: Slider, value: u8 },

    pub fn apply(edit: MaterialEdit, m: *Material) void {
        switch (edit) {
            .pattern => |pattern| m.pattern = pattern,
            .reset_grade => m.resetGrade(),
            .slider => |s| m.setChannel(s.which, s.value),
        }
    }

    pub fn applyToLook(edit: MaterialEdit, looks: *Looks, part: Part) void {
        if (edit == .slider and edit.slider.which.isStrata()) {
            looks.strata.channel(edit.slider.which).* = edit.slider.value;
        } else edit.apply(material(looks, part));
    }
};

pub const Trait = std.meta.FieldEnum(Material);

pub const Tailor = struct {
    set: std.EnumSet(Trait) = .initEmpty(),
    values: Material = .blank,

    pub fn empty(t: Tailor) bool {
        return t.set.count() == 0;
    }

    pub fn over(t: Tailor, base: Material) Material {
        var m = base;
        inline for (comptime std.meta.fieldNames(Material)) |name| {
            if (t.set.contains(@field(Trait, name))) @field(m, name) = @field(t.values, name);
        }
        m.orderRanges(t);
        return m;
    }

    pub fn adopt(t: *Tailor, before: Material, after: Material) void {
        inline for (comptime std.meta.fieldNames(Material)) |name| {
            if (@field(before, name) != @field(after, name)) {
                t.set.insert(@field(Trait, name));
                @field(t.values, name) = @field(after, name);
            }
        }
    }

    pub fn owns(t: Tailor, slider: Slider) bool {
        return t.set.contains(traitOf(slider) orelse return false);
    }
};

pub fn traitOf(slider: Slider) ?Trait {
    return placement.sameTag(Trait, slider);
}

test "every generator names a model and every material slider names a trait" {
    for (std.enums.values(gen.Kind)) |k| try std.testing.expect(placement.sameTag(Model, k) != null);
    for (std.enums.values(Slider)) |s| try std.testing.expectEqual(!s.isStrata(), traitOf(s) != null);
}

pub fn tailorable(kind: placement.Kind) bool {
    return Model.of(kind).tailored();
}

pub fn tailoredParts(kind: placement.Kind) []const Part {
    const model = Model.of(kind);
    return if (model.tailored()) model.parts() else &.{};
}

pub const max_tailored_parts = blk: {
    @setEvalBranchQuota(10_000);
    var most = 0;
    for (std.enums.values(placement.Kind)) |kind| most = @max(most, tailoredParts(kind).len);
    break :blk most;
};

fn partIndex(part: Part) usize {
    return part_layout.slots.get(part);
}

// One Tailor per part in Model.parts order.
pub const Tailoring = struct {
    parts: [max_tailored_parts]Tailor = @splat(.{}),

    pub fn of(t: Tailoring, part: Part) Tailor {
        return t.parts[partIndex(part)];
    }

    pub fn at(t: *Tailoring, part: Part) *Tailor {
        return &t.parts[partIndex(part)];
    }

    pub fn empty(t: Tailoring) bool {
        for (t.parts) |p| if (!p.empty()) return false;
        return true;
    }

    pub fn over(t: Tailoring, looks: Looks, model: Model) Looks {
        var worn = looks;
        for (model.parts()) |part| {
            const m = material(&worn, part);
            m.* = t.of(part).over(m.*);
        }
        return worn;
    }
};

pub const Fitting = struct {
    cuts: [max_tailored_parts]?u8 = @splat(null),

    fn cutOf(f: Fitting, part: Part) ?u8 {
        const i = partIndex(part);
        return if (i < f.cuts.len) f.cuts[i] else null;
    }

    pub fn band(f: Fitting, part: Part) Band {
        return if (f.cutOf(part)) |cut| cut_band_start + cut else part.band();
    }

    pub fn sampledUV(f: Fitting, part: Part, sample: [2]u8) rl.Vector2 {
        return sampledBandUV(f.band(part), sample);
    }

    // Fog occupies UVs, so alpha encodes the cut. Top values select model defaults.
    pub fn solidAlpha(f: Fitting, part: Part) u8 {
        return f.cutOf(part) orelse solid_alphas.get(part).?;
    }
};

pub const Cut = struct { part: Part, tailor: Tailor };

pub const uncut_alpha: u8 = std.math.maxInt(u8);
pub const solid_parts = [_]Part{ .stone, .rock, .boulder_rock, .calcite, .ledge_stone, .basalt, .column_basalt, .row_basalt, .trio_basalt, .stubs_basalt, .spar, .crown_spar, .cluster_spar, .ridge_spar, .wagon_timber, .wagon_paint, .wagon_wheels, .wagon_iron, .wagon_canvas, .wagon_cloth, .wagon_goods, .wagon_brass, .tent_canvas, .tent_hem, .tent_poles, .tent_rope, .tent_bedding, .pier_stone, .wall_stone, .gate_stone };

const solid_alphas = blk: {
    var alphas = std.EnumArray(Part, ?u8).initFill(null);
    for (solid_parts, 0..) |part, i| alphas.set(part, uncut_alpha - @as(u8, @intCast(i)));
    break :blk alphas;
};
pub const cut_band_start: Band = eye_glow_band + 1;
pub const max_cuts = 199;

pub const Cuts = struct {
    slots: [max_cuts]?Cut = @splat(null),

    pub fn remaining(c: *const Cuts) usize {
        var free: usize = 0;
        for (&c.slots) |*slot| free += @intFromBool(slot.* == null);
        return free;
    }

    test "a gap before a retained cut counts as one available slot" {
        var cuts = Cuts{};
        cuts.slots[1] = .{ .part = .rock, .tailor = .{} };
        try std.testing.expectEqual(max_cuts - 1, cuts.remaining());
    }

    fn find(c: *const Cuts, cut: Cut) ?u8 {
        for (&c.slots, 0..) |*slot, i| if (slot.*) |s| if (std.meta.eql(s, cut)) return @intCast(i);
        return null;
    }

    pub fn bandFor(c: *const Cuts, part: Part, tailor: Tailor) Band {
        if (tailor.empty()) return part.band();
        const cut = c.find(.{ .part = part, .tailor = tailor }) orelse return part.band();
        return cut_band_start + cut;
    }

    pub fn colorLook(c: *const Cuts, fit: Fitting, part: Part, looks: *const Looks) ColorLook {
        var m = materialOf(looks.*, part);
        if (fit.cutOf(part)) |i| if (c.slots[i]) |cut| {
            m = cut.tailor.over(m);
        };
        return ColorLook.of(part, m);
    }

    pub fn dyed(c: *const Cuts, fit: Fitting, part: Part, looks: *const Looks) u24 {
        return hexOf(c.colorLook(fit, part, looks).apply(part.color()));
    }

    // Preserve occupied slots for meshes baked before edits.
    pub fn sync(c: *Cuts, placements: []const placement.Placement) error{TooManyLooks}!void {
        try c.syncSome(.all(placements));
    }

    // `tailored` must include every placement that wears an override.
    pub fn syncSome(c: *Cuts, tailored: placement.Some) error{TooManyLooks}!void {
        var kept = std.StaticBitSet(max_cuts).initEmpty();
        var pending = std.BoundedArray(Cut, max_cuts){};
        var it = Worn{ .placements = tailored };
        while (it.next()) |cut| {
            if (c.find(cut)) |i| {
                kept.set(i);
                continue;
            }
            for (pending.constSlice()) |other| {
                if (std.meta.eql(other, cut)) break;
            } else pending.append(cut) catch return error.TooManyLooks;
        }
        if (pending.len + kept.count() > max_cuts) return error.TooManyLooks;
        var unused = pending.constSlice();
        for (&c.slots, 0..) |*slot, i| if (!kept.isSet(i)) {
            slot.* = if (unused.len == 0) null else unused[0];
            if (unused.len != 0) unused = unused[1..];
        };
    }

    pub fn wear(c: *Cuts, placements: []const placement.Placement) error{TooManyLooks}!void {
        var it = Worn{ .placements = .all(placements) };
        while (it.next()) |cut| if (c.find(cut) == null) {
            for (&c.slots) |*slot| {
                if (slot.* == null) {
                    slot.* = cut;
                    break;
                }
            } else return error.TooManyLooks;
        };
    }

    pub fn worn(c: *const Cuts, placements: []const placement.Placement) bool {
        var it = Worn{ .placements = .all(placements) };
        while (it.next()) |cut| if (c.find(cut) == null) return false;
        return true;
    }

    pub fn fitting(c: *const Cuts, p: placement.Placement) Fitting {
        var f = Fitting{};
        const parts = tailoredParts(p.kind);
        for (parts, p.tailoring.parts[0..parts.len], 0..) |part, tailor, i| {
            if (!tailor.empty()) f.cuts[i] = c.find(.{ .part = part, .tailor = tailor });
        }
        return f;
    }

    const Worn = struct {
        placements: placement.Some,
        index: usize = 0,
        part: usize = 0,

        fn next(w: *Worn) ?Cut {
            while (w.index < w.placements.count()) {
                const p = w.placements.get(w.index);
                const parts = tailoredParts(p.kind);
                if (w.part >= parts.len) {
                    w.index += 1;
                    w.part = 0;
                    continue;
                }
                const i = w.part;
                w.part += 1;
                if (!p.tailoring.parts[i].empty()) return .{ .part = parts[i], .tailor = p.tailoring.parts[i] };
            }
            return null;
        }
    };
};

pub const unit = @import("calc.zig").fromByte;

pub const neutral: u8 = 128;

fn signedUnit(n: u8) f32 {
    return (@as(f32, @floatFromInt(n)) - neutral) / (if (n >= neutral) @as(f32, 255 - neutral) else neutral);
}

pub fn normalizeRanges(looks: *Looks) void {
    const Unowned = struct {
        fn owns(_: @This(), _: Slider) bool {
            return false;
        }
    };
    for (std.enums.values(Part)) |part| material(looks, part).orderRanges(Unowned{});
    const defaults = WaterLook{};
    for (std.enums.values(WaterLook.Control)) |control| {
        const value = control.channel(&looks.water);
        value.* = control.range().settle(value.*, control.channel(&defaults).*);
    }
    looks.liquids.normalize();
}

const terrain = @import("terrain_grid.zig");

test "each model lists distinct parts and shared materials keep their fitting slot" {
    var seen = std.EnumSet(Part).initEmpty();
    for (std.enums.values(Model)) |m| {
        var model_parts = std.EnumSet(Part).initEmpty();
        for (m.parts(), 0..) |p, slot| {
            try std.testing.expect(!model_parts.contains(p));
            try std.testing.expectEqual(slot, partIndex(p));
            model_parts.insert(p);
            seen.insert(p);
        }
    }
    try std.testing.expectEqual(@as(usize, part_count), seen.count());
    for (std.enums.values(Part)) |p| {
        try std.testing.expect(p.band() != steel_band and p.band() != 0);
        for (std.enums.values(Part)) |q| if (p != q) try std.testing.expect(p.band() != q.band());
    }
}

test "shader band decoding maps tagged UVs back to each part" {
    for (std.enums.values(Part)) |p| {
        try std.testing.expectEqual(@as(?Part, p), partAt(p.texCoord()));
    }
    try std.testing.expect(partAt(0) == null and partAt(steel_band * band_stride) == null);
}

test "color adjustments preserve neutral defaults and have independent ranges" {
    var m = Material.fromPigment(0xff0000);
    try std.testing.expectEqual(rl.Color.init(255, 0, 0, 255), m.colorChip());
    m.hue = 213; // approximately +120 degrees
    const green = m.colorChip();
    try std.testing.expect(green.g >= 254 and green.r <= 3 and green.b <= 3);
    m.hue = 128;
    m.saturation = 0;
    const gray = m.colorChip();
    try std.testing.expect(gray.r == gray.g and gray.g == gray.b);
    m.contrast = 0;
    try std.testing.expectEqual(rl.Color.init(128, 128, 128, 255), m.colorChip());
    m.brightness = 255;
    try std.testing.expectEqual(rl.Color.white, m.colorChip());
    m.brightness = 0;
    try std.testing.expectEqual(rl.Color.black, m.colorChip());
}

test "a fixed dye varies only inside the authored plant ranges" {
    var leaves = Material.fromPigment(0x4a6f46);
    try std.testing.expectEqual(leaves.variantChip(0, 0), leaves.variantChip(1, 1));
    leaves.setChannel(.hue_low, 124);
    leaves.setChannel(.hue_high, 132);
    leaves.setChannel(.value_low, 115);
    leaves.setChannel(.value_high, 141);
    for (0..32) |h| for (0..32) |v| {
        const c = leaves.variantChip(@as(f32, @floatFromInt(h)) / 31, @as(f32, @floatFromInt(v)) / 31);
        try std.testing.expect(c.g > c.r and c.g > c.b);
    };
    try std.testing.expect(leaves.variantChip(0, 0).g < leaves.variantChip(1, 1).g);
    leaves.setChannel(.hue_low, 255);
    leaves.setChannel(.value_high, 0);
    try std.testing.expectEqual(leaves.hue_low, leaves.hue_high);
    try std.testing.expectEqual(leaves.value_low, leaves.value_high);
}

test "tailored variation ranges stay ordered when defaults or other selected objects differ" {
    const base = Part.leaves.defaults();
    var own = Tailor{};
    var edit = base;
    edit.hue_low = 215;
    edit.value_high = 45;
    own.adopt(base, edit);
    var defaults = base;
    defaults.hue_high = 180;
    defaults.value_low = 90;
    const worn = own.over(defaults);
    try std.testing.expectEqual(defaults.hue_high, worn.hue_low);
    try std.testing.expectEqual(defaults.value_low, worn.value_high);
    var second = edit;
    second.hue_high = 120;
    own.adopt(edit, second);
    const both = own.over(defaults);
    try std.testing.expectEqual(second.hue_high, both.hue_low);
    try std.testing.expectEqual(edit.hue_low, both.hue_high);
}

test "strata midpoints are neutral" {
    try std.testing.expectEqual(rl.Vector4.init(1, 1, 1, 1), @as(rl.Vector4, @bitCast((Strata{}).factors())));
    var s = Strata{ .spacing = 255, .banding = 0 };
    try std.testing.expectApproxEqAbs(std.math.exp2(spacing_octaves), s.factors().spacing, 1e-6);
    try std.testing.expectEqual(@as(f32, 0), s.factors().banding);
    s.channel(.grit).* = 7;
    try std.testing.expectEqual(@as(u8, 7), s.grit);
}
