const map_files = @import("map_files.zig");
const World = @import("world.zig").World;
const parse = @import("map_format.zig").parse;

pub const default_cave = "undercroft";
pub const first_cave = "first_cave";

pub const shipping = @import("worlds").maps;
pub const fixtures = @import("worlds").fixtures;
pub fn fixtureName(comptime name: []const u8) []const u8 {
    return map_files.fixture_prefix ++ name;
}

pub const fixture_map = fixtureName("fixture");
pub const lava_fixture = fixtureName("lava_cave");
pub const formation_fixture = fixtureName("formations");
pub const mushroom_fixture = fixtureName("mushrooms");
pub const camp_fixture = fixtureName("camp");
pub const arrow_fixture = fixtureName("arrow_puzzles");
pub const hookshot_fixture = fixtureName("hookshot");
pub const minecart_fixture = fixtureName("minecart");
pub const barrel_fixture = fixtureName("explosive_barrels");
pub const terrain_fixture = fixtureName("terrain");
pub const shore_fixture = fixtureName("shore");
pub const cliffs_fixture = fixtureName("cliffs");
pub const bridge_fixture = fixtureName("bridges");
pub const plank_bridges_fixture = fixtureName("plank_bridges");
pub const drawbridge_fixture = fixtureName("drawbridge");
pub const corruptor_fixture = fixtureName("corruptor");
pub const shambler_fixture = fixtureName("fungal_shambler");
pub const bandit_fixture = fixtureName("bandits");
pub const morel_fixture = fixtureName("split_morel");
pub const devourer_fixture = fixtureName("fungal_devourer");
pub const fungal_fixture = fixtureName("fungal_warden");
pub const lantern_fixture = fixtureName("mother_lantern");
pub const toad_fixture = fixtureName("great_twinned_toad");
pub const centipede_fixture = fixtureName("twinned_centipede");
pub const dialogue_fixture = fixtureName("dialogue");
pub const cave_fixture = fixtureName("caves");
pub const intro_map = "start";

pub fn isTutorialMap(name: []const u8) bool {
    return map_files.sameName(name, intro_map) or map_files.sameName(name, first_cave);
}
pub const wreck_fixture = fixtureName("shipwreck");
pub fn bundled(name: []const u8) ?[]const u8 {
    for (shipping) |map| if (map_files.sameName(map.name, name)) return map.text;
    for (fixtures) |map| if (map_files.sameName(map.name, name)) return map.text;
    return null;
}

pub fn startingName() ?[]const u8 {
    for (shipping) |map| if (map_files.sameName(map.name, intro_map)) return map.name;
    return if (shipping.len > 0) shipping[0].name else null;
}

pub fn loadBundled(name: []const u8) !World {
    return parse(bundled(name) orelse return error.FileNotFound);
}
