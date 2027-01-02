const std = @import("std");
const weather_plan = @import("weather_plan.zig");
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const foe_kinds = @import("foe_kind.zig");
const area_map = @import("areas.zig");
const masonry = @import("masonry.zig");
const map_names = @import("map_names.zig");
const Name = map_names.Name;
const no_name = map_names.no_name;
const nameFits = map_names.nameFits;
const validDestination = map_names.validDestination;
const validTitle = map_names.validTitle;
const map_items = @import("map_items.zig");
const Loot = map_items.Loot;
const terrain_grid = @import("terrain_grid.zig");
const max_floor = terrain_grid.max_floor;
const largest_floor = terrain_grid.largest_floor;

pub const FoeAI = foe_kinds.AI;

const spawn_kinds = foe_kinds.placementTable(Kind);

pub const Kind = enum(u8) {
    tree,
    snag,
    fungal_snag,
    grass,
    arch,
    pier,
    wall,
    brazier,
    gate,
    iron_gate,
    pib,
    slime,
    bloat,
    golem,
    ramp,
    ladder,
    cave,
    vine_cave,
    cliff_vines,
    cave_exit,
    location,
    bird,
    rat,
    bush,
    cracked_fragment,
    chest,
    standing_torch,
    wall_torch,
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
    trunk_bridge,
    snag_bridge,
    shipwreck,
    plank,
    crate,
    barrel,
    floating_plank,
    floating_crate,
    floating_barrel,
    regal_slime,
    twinned_centipede,
    mother_lantern,
    larva,
    fireflies,
    mushroom_cluster,
    puffballs,
    broadcap,
    bellcap,
    tablecap,
    fog_door,
    great_twinned_toad,
    rope_bridge,
    wood_bridge,
    sporeling,
    skeleton_warrior,
    fire_imp,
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
    fungal_warden,
    fungal_oaf,
    fungal_ravager,
    fungal_shambler,
    bandit_lord,
    bandit_cutthroat,
    bandit_crossbowman,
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
    frost_bowl,
    ricochet_stone,
    hook_pole,
    explosive_barrel,
    huddled_corpse,
    lying_corpse,
    pointing_corpse,
    huddled_skeleton,
    lying_skeleton,
    pointing_skeleton,
    fungal_devourer,
    dragonfly,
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
    jellyfish,
    squirrel,
    crab,
    drawbridge,

    pub const Group = enum { trunk, tuft, ruin, fixture, foe, landform, cliff, wildlife, item, container, shrine, prop, decor, bridge, location };

    pub fn group(k: Kind) Group {
        return switch (k) {
            .tree, .bush, .snag, .fungal_snag => .trunk,
            .grass => .tuft,
            .bird, .fish, .jellyfish, .rat, .squirrel, .crab, .fireflies, .dragonfly => .wildlife,
            .cracked_fragment => .item,
            .chest => .container,
            .crystal => .shrine,
            .arch, .pier, .wall => .ruin,
            .brazier, .standing_torch, .wall_torch, .frost_bowl, .gate, .iron_gate, .fog_door => .fixture,
            .ramp, .ladder => .landform,
            .cave, .vine_cave, .cliff_vines, .cave_exit => .cliff,
            .location => .location,
            .boulder, .rock, .stump, .shipwreck, .crate, .barrel, .broadcap, .bellcap, .tablecap, .stalagmite, .rock_shelf, .basalt_columns, .basalt_column, .basalt_row, .basalt_trio, .basalt_stubs, .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge, .luido, .wunda, .wolf, .wagon, .tent, .campfire, .smoldering_campfire, .lantern_post, .log_seat, .sack, .weapon_rack, .goods_table, .ricochet_stone, .hook_pole, .explosive_barrel, .huddled_corpse, .lying_corpse, .pointing_corpse, .huddled_skeleton, .lying_skeleton, .pointing_skeleton, .small_snag, .large_tombstone, .small_tombstone, .crumbled_tombstone, .broken_wagon, .candelabra, .ritual_stand => .prop,
            .small_rocks, .tall_grass, .cattails, .flowers, .plank, .floating_plank, .floating_crate, .floating_barrel, .mushroom_cluster, .puffballs, .crystal_growth, .floor_crystals, .wall_crystals, .bedroll, .candles, .melting_candles => .decor,
            .trunk_bridge, .snag_bridge, .rope_bridge, .wood_bridge, .drawbridge => .bridge,
            inline else => |kind| if (comptime kind.spawnKind() != null) .foe else @compileError("missing placement group for " ++ @tagName(kind)),
        };
    }

    pub fn trunked(k: Kind) bool {
        return k.group() == .trunk;
    }

    pub fn ruin(k: Kind) bool {
        return k.group() == .ruin;
    }

    pub fn tuft(k: Kind) bool {
        return k.group() == .tuft;
    }

    pub fn prop(k: Kind) bool {
        return k.group() == .prop;
    }

    pub fn decor(k: Kind) bool {
        return k.group() == .decor;
    }

    pub fn foe(k: Kind) bool {
        return k.spawnKind() != null;
    }

    pub fn spawnKind(k: Kind) ?foe_kinds.Kind {
        return spawn_kinds.get(k);
    }

    pub fn fixture(k: Kind) bool {
        return k.group() == .fixture;
    }

    pub fn plant(k: Kind) bool {
        return k.group() == .trunk or k.group() == .tuft;
    }

    pub fn landform(k: Kind) bool {
        return k.group() == .landform;
    }

    pub fn cliff(k: Kind) bool {
        return k.group() == .cliff;
    }

    pub fn affectsTerrain(k: Kind) bool {
        return switch (k.group()) {
            .landform, .cliff => true,
            .trunk, .tuft, .ruin, .fixture, .foe, .wildlife, .item, .container, .shrine, .prop, .decor, .bridge, .location => false,
        };
    }

    pub fn sited(k: Kind) bool {
        return k.affectsTerrain() or k == .wall_torch or k == .wall_crystals;
    }

    pub fn aquatic(k: Kind) bool {
        return k.swims() or k.floating();
    }

    pub fn swims(k: Kind) bool {
        return k == .fish or k == .jellyfish;
    }

    pub fn floating(k: Kind) bool {
        return k.decor() and k.base() != k and k.debris();
    }

    pub fn draft(kind: Kind) f32 {
        return switch (sameTag(Debris, kind.base()).?) {
            .plank => 0.077,
            .crate => 0.29,
            .barrel => 0.39,
        };
    }

    pub fn debris(k: Kind) bool {
        return sameTag(Debris, k.base()) != null;
    }

    pub fn bridge(k: Kind) bool {
        return k.group() == .bridge;
    }

    // Bridges and locations use full w and d, others use half-extents.
    pub fn fullExtent(k: Kind) bool {
        return k.bridge() or k == .location;
    }

    fn sizedFoe(k: Kind) bool {
        return k == .great_twinned_toad or k == .fungal_warden;
    }

    pub fn scaled(k: Kind) bool {
        if (k.sizedFoe()) return true;
        return !k.foe() and !k.affectsTerrain() and !k.bridge() and k != .location and k.group() != .item and k.group() != .container and k.group() != .shrine;
    }

    pub fn turns(k: Kind) bool {
        return k != .gate and k != .cracked_fragment and k != .location and k != .fireflies;
    }

    // Ruins and gates serialize scale but take their size from shape.
    pub fn resizable(k: Kind) bool {
        return k.sizedFoe() or k.plant() or k.scenery() or k.base() == .brazier or k.group() == .wildlife;
    }

    pub fn scenery(k: Kind) bool {
        return k.prop() or k.decor();
    }

    pub fn base(k: Kind) Kind {
        return switch (k) {
            .iron_gate, .fog_door => .gate,
            .standing_torch, .wall_torch, .frost_bowl => .brazier,
            .floating_plank => .plank,
            .floating_crate => .crate,
            .floating_barrel, .explosive_barrel => .barrel,
            else => k,
        };
    }

    pub fn withoutVines(k: Kind) Kind {
        return if (k == .vine_cave) .cave else k;
    }

    pub fn has(k: Kind, field: Field) bool {
        return std.mem.indexOfScalar(Field, fieldsOf(k), field) != null;
    }

    pub fn seeded(k: Kind) bool {
        return k.has(.seed);
    }

    pub fn mirrors(k: Kind) bool {
        return k.has(.mirror);
    }

    pub fn holdsItem(k: Kind) bool {
        return k.has(.item);
    }

    pub fn styled(k: Kind) ?gen.Style.Model {
        return sameTag(gen.Style.Model, k);
    }
};

pub const Debris = enum { plank, crate, barrel };

pub fn sameTag(comptime Target: type, value: anytype) ?Target {
    return switch (value) {
        inline else => |tag| if (@hasField(Target, @tagName(tag))) @field(Target, @tagName(tag)) else null,
    };
}

pub const Shape = struct {
    w: f32 = 0,
    d: f32 = 0,
    top: f32 = 0,
    missing: u8 = 0,
    mirror: bool = false,
};

pub const unplaced_id: u32 = 0;

pub const LocalWeather = enum {
    map,
    clear,
    showers,
    custom,
    light,
    moderate,
    acid_rain,
    storm,
    fog,
    clearing,
    fair,
    birds,
    sunbeams,
    swamp,
    moonbeams,

    pub const day_count = @intFromEnum(LocalWeather.moonbeams);

    comptime {
        if (day_count + 1 != std.enums.values(LocalWeather).len) @compileError("Night-only weather must follow the daytime options");
    }

    pub fn allowedByDay(w: LocalWeather) bool {
        return @intFromEnum(w) < day_count;
    }

    pub fn cycles(w: LocalWeather) bool {
        return w == .showers or w == .custom;
    }

    pub fn hasStrength(w: LocalWeather) bool {
        return switch (w) {
            .showers, .light, .moderate, .acid_rain, .storm, .fog, .sunbeams, .swamp, .moonbeams => true,
            .map, .clear, .custom, .clearing, .fair, .birds => false,
        };
    }

    pub fn label(w: LocalWeather) [:0]const u8 {
        return switch (w) {
            .map => "Map default",
            .clear => "Clear",
            .showers => "Showers",
            .custom => "Custom cycle",
            .light => "Light rain",
            .moderate => "Rain",
            .acid_rain => "Acid rain",
            .storm => "Storm",
            .fog => "Fog",
            .clearing => "Clearing",
            .fair => "Fair",
            .birds => "Birds",
            .sunbeams => "Sunbeams",
            .swamp => "Swamp murk",
            .moonbeams => "Moonbeams",
        };
    }
};

const empty_path = area_map.Path{ .buffer = @splat(.{ 0, 0 }) };

pub const Some = struct {
    items: []const Placement,
    at: ?[]const u32 = null,

    pub fn all(items: []const Placement) Some {
        return .{ .items = items };
    }

    pub fn count(s: *const Some) usize {
        return if (s.at) |at| at.len else s.items.len;
    }

    pub fn get(s: *const Some, n: usize) *const Placement {
        return &s.items[if (s.at) |at| at[n] else n];
    }
};

pub const Placement = struct {
    id: u32 = unplaced_id,
    kind: Kind,
    x: f32,
    z: f32,
    yaw: f32 = 0,
    lean: f32 = 0,
    lean_dir: f32 = 0,
    scale: f32 = 1,
    lift: f32 = 0,
    seed: u64 = 0,
    shape: Shape = .{},
    style: ?gen.Style = null,
    tailoring: wardrobe.Tailoring = .{},
    loot: Loot = .default,
    destination: Name = no_name,
    door_name: Name = no_name,
    target_door: Name = no_name,
    location_name: Name = no_name,
    path: area_map.Path = empty_path,
    weather: LocalWeather = .map,
    night_weather: LocalWeather = .map,
    weather_strength: weather_plan.Strength = .normal,
    night_strength: weather_plan.Strength = .normal,
    weather_cycle: weather_plan.Cycle = .{},
    light: u8 = 0,
    light_tint: u8 = 0,
    light_fade: u8 = 45,
    light_round: u8 = 65,
    light_night: u8 = 0,
    light_sight: u8 = 0,
    crystal_name: Name = no_name,
    roll_to: ?[2]f32 = null,
    fell_from_far: bool = false,
    ricketiness: u8 = 0,
    brittle: u8 = 0,
    round: bool = false,
    raised: bool = false,
    unlit: bool = false,
    boss: u32 = 0,
    spawn_time: ?SpawnTime = null,
    ai: ?FoeAI = null,

    pub fn foeAI(p: *const Placement) FoeAI {
        return p.ai orelse p.kind.spawnKind().?.defaultAI();
    }

    pub fn detached(p: Placement) !Placement {
        if (p.kind == .location) return error.InvalidFavorite;
        var kept = p;
        kept.round = p.isRound();
        kept.id = unplaced_id;
        kept.x = 0;
        kept.z = 0;
        kept.roll_to = null;
        kept.boss = 0;
        inline for (std.meta.fields(Placement)) |field| if (field.type == Name) {
            @field(kept, field.name) = no_name;
        };
        return kept;
    }

    pub fn spawnTime(p: Placement) SpawnTime {
        return p.spawn_time orelse switch (p.kind) {
            .fireflies => .dusk_night,
            .dragonfly => .day,
            else => .always,
        };
    }

    pub fn same(a: Placement, b: Placement) bool {
        var x = a;
        x.id = b.id;
        return std.meta.eql(x, b);
    }

    pub fn sameExceptTailoring(a: *const Placement, b: *const Placement) bool {
        var repainted = a.*;
        repainted.tailoring = b.tailoring;
        return std.meta.eql(repainted, b.*);
    }

    pub fn prng(p: Placement) std.Random.DefaultPrng {
        return std.Random.DefaultPrng.init(p.seed ^ @as(u64, @bitCast([2]f32{ p.x, p.z })));
    }

    pub fn isDropBoulder(p: *const Placement) bool {
        return p.kind == .boulder and p.location_name.len != 0;
    }

    pub fn isRound(p: *const Placement) bool {
        return p.round or p.isDropBoulder();
    }

    pub fn isLooseBoulder(p: *const Placement) bool {
        return p.isDropBoulder() or p.brittle != 0;
    }

    pub fn region(p: *const Placement) Region {
        const w = p.shape.w / 2;
        const d = p.shape.d / 2;
        var r = Region{ .x0 = p.x - w, .z0 = p.z - d, .x1 = p.x + w, .z1 = p.z + d, .path = p.path };
        for (r.path.slice()) |*at| at.* = .{ p.x + at[0] * w, p.z + at[1] * d };
        return r;
    }

    pub fn setOutline(p: *Placement, points: []const area_map.Point) bool {
        if (!area_map.simple(points, true)) return false;
        var lo = points[0];
        var hi = lo;
        for (points) |at| for (0..2) |i| {
            lo[i] = @min(lo[i], at[i]);
            hi[i] = @max(hi[i], at[i]);
        };
        const w = hi[0] - lo[0];
        const d = hi[1] - lo[1];
        if (!within(limits(.location, .w).?, w) or !within(limits(.location, .d).?, d)) return false;
        var next = p.*;
        next.x = (hi[0] + lo[0]) / 2;
        next.z = (hi[1] + lo[1]) / 2;
        next.shape = .{ .w = w, .d = d };
        next.path = empty_path;
        for (points) |at| next.path.append(.{ 2 * (at[0] - lo[0]) / w - 1, 2 * (at[1] - lo[1]) / d - 1 }) catch return false;
        if (!accepted(next)) return false;
        p.* = next;
        return true;
    }

    pub fn yawRadians(p: Placement) f32 {
        return std.math.degreesToRadians(@rem(p.yaw, 360));
    }
};

pub const Region = struct {
    x0: f32,
    z0: f32,
    x1: f32,
    z1: f32,
    path: area_map.Path = empty_path,

    pub fn contains(r: *const Region, x: f32, z: f32) bool {
        if (x < r.x0 or x > r.x1 or z < r.z0 or z > r.z1) return false;
        return r.path.len == 0 or area_map.Polygon.containsPoints(r.path.constSlice(), .{ x, z });
    }

    pub fn outline(r: *const Region) area_map.Polygon {
        if (r.path.len == 0) return .rectangle(r.x0, r.z0, r.x1, r.z1);
        var polygon = area_map.Polygon{};
        polygon.vertices.appendSliceAssumeCapacity(r.path.constSlice());
        return polygon;
    }

    pub fn crossedEdge(r: *const Region, outside: area_map.Point, inside: area_map.Point) area_map.Direction {
        var polygon = r.outline();
        if (polygon.area() < 0) std.mem.reverse(area_map.Point, polygon.vertices.slice());
        return polygon.crossedEdge(outside, inside);
    }
};

pub const SpawnTime = enum {
    always,
    dawn,
    day,
    dusk,
    night,
    dusk_night,

    pub fn label(t: SpawnTime) [:0]const u8 {
        return switch (t) {
            .always => "Any time",
            .dawn => "Dawn",
            .day => "Day",
            .dusk => "Dusk",
            .night => "Night",
            .dusk_night => "Dusk and night",
        };
    }

    pub fn weight(t: SpawnTime, hour: f32) f32 {
        const start: f32, const end: f32 = switch (t) {
            .always => return 1,
            .dawn => .{ 5, 7 },
            .day => .{ 7, 17 },
            .dusk => .{ 17, 19 },
            .night => .{ 19, 29 },
            .dusk_night => .{ 17, 29 },
        };
        const elapsed = @mod(hour - start, 24);
        return @import("calc.zig").window(elapsed, 0, 0.35, end - start - 0.35, end - start);
    }
};

pub const light_tints = [_]struct { name: [:0]const u8, rgb: u24 }{
    .{ .name = "Pearl", .rgb = 0xfff6e6 },
    .{ .name = "Honey", .rgb = 0xffce7d },
    .{ .name = "Ember", .rgb = 0xff8051 },
    .{ .name = "Rose", .rgb = 0xff91b6 },
    .{ .name = "Iris", .rgb = 0xc5a1ff },
    .{ .name = "Moonlight", .rgb = 0x97c4ff },
    .{ .name = "Lagoon", .rgb = 0x62e3ee },
    .{ .name = "Mint", .rgb = 0x90ffc4 },
};

pub const Field = enum { lean, lean_dir, lift, seed, w, d, top, missing, mirror, item, note, destination, door_name, target_door, location_name, crystal_name, roll_to, fell_from_far, ricketiness, brittle, round, raised, unlit, spawn_time, ai, boss, light, light_tint, light_fade, light_round, light_night, light_sight, weather, night_weather, weather_strength, night_strength, weather_cycle, path };

pub const weather_fields = [_]Field{ .weather, .night_weather, .weather_strength, .night_strength, .weather_cycle };
const location_fields = [_]Field{ .w, .d, .location_name, .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight } ++ weather_fields ++ [_]Field{.path};

pub fn styleKey(comptime row: []const u8) []const u8 {
    comptime {
        @setEvalBranchQuota(20_000);
        var key: []const u8 = "";
        var upper = false;
        for (row) |c| {
            if (c == '_') {
                upper = true;
                continue;
            }
            key = key ++ .{if (upper) std.ascii.toUpper(c) else c};
            upper = false;
        }
        return key;
    }
}

pub const field_names = names: {
    var names = std.EnumArray(Field, []const u8).initUndefined();
    for (std.enums.values(Field)) |f| names.set(f, styleKey(@tagName(f)));
    break :names names;
};

pub fn fieldsOf(kind: Kind) []const Field {
    return switch (kind) {
        .standing_torch, .wall_torch => &.{ .lift, .seed, .unlit },
        .brazier => &.{ .lean, .lean_dir, .lift, .seed, .unlit },
        .wall_crystals, .floor_crystals, .ricochet_stone, .huddled_corpse, .lying_corpse, .pointing_corpse, .huddled_skeleton, .lying_skeleton, .pointing_skeleton => &.{ .lift, .seed },
        .tree, .bush, .snag, .fungal_snag, .grass, .frost_bowl, .stump, .tall_grass, .cattails, .flowers, .mushroom_cluster, .puffballs, .broadcap, .bellcap, .tablecap, .stalagmite, .rock_shelf, .basalt_columns, .basalt_column, .basalt_row, .basalt_trio, .basalt_stubs, .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge, .crystal_growth, .luido, .wunda, .wolf, .wagon, .tent, .campfire, .smoldering_campfire, .lantern_post, .log_seat, .sack, .weapon_rack, .goods_table, .bedroll, .hook_pole, .small_snag, .large_tombstone, .small_tombstone, .crumbled_tombstone, .broken_wagon, .candles, .melting_candles, .candelabra, .ritual_stand => &.{ .lean, .lean_dir, .lift, .seed },
        .great_twinned_toad => &.{ .lean, .lean_dir, .lift, .seed, .spawn_time },
        .boulder => &.{ .lean, .lean_dir, .lift, .seed, .location_name, .roll_to, .brittle, .round },
        .rock, .small_rocks => &.{ .lean, .lean_dir, .lift, .seed, .round },
        .arch => &.{ .w, .d, .top, .missing, .mirror, .lean, .lean_dir, .lift, .seed },
        .pier, .wall => &.{ .w, .d, .top, .mirror, .lean, .lean_dir, .lift, .seed },
        .gate, .iron_gate => &.{.seed},
        .fog_door => &.{ .w, .top, .seed, .boss },
        .mother_lantern => &.{ .spawn_time, .boss },
        .fungal_warden => &.{ .seed, .spawn_time, .boss },
        .fungal_oaf, .fungal_ravager => &.{ .seed, .spawn_time, .ai },
        .twinned_centipede, .corruptor, .bandit_lord => &.{.spawn_time},
        .fungal_shambler, .bandit_cutthroat, .bandit_crossbowman => &.{ .spawn_time, .ai },
        .cracked_fragment, .chest => &.{ .item, .note },
        .bird, .fireflies, .dragonfly => &.{ .lift, .seed, .spawn_time },
        .rat, .squirrel, .crab, .fish, .jellyfish, .mimic => &.{ .seed, .spawn_time },
        .shipwreck, .plank, .crate, .barrel, .explosive_barrel, .floating_plank, .floating_crate, .floating_barrel => &.{ .lean, .lean_dir, .lift, .seed },
        .crystal => &.{ .seed, .crystal_name },
        .cliff_vines => &.{.seed},
        .cave, .vine_cave, .cave_exit => &.{ .seed, .destination, .door_name, .target_door },
        .ladder => &.{.raised},
        .ramp => &.{ .w, .d },
        .location => &location_fields,
        .trunk_bridge, .snag_bridge, .drawbridge => &.{ .w, .d, .seed, .fell_from_far },
        .rope_bridge, .wood_bridge => &.{ .w, .d, .seed, .ricketiness },
        inline else => |k| if (comptime k.foe()) &.{ .spawn_time, .ai } else @compileError("missing map fields for " ++ @tagName(k)),
    };
}

const Scalar = union(enum) { float: *f32, count: *u8, flag: *bool };

pub fn scalarOf(p: *Placement, field: Field) ?Scalar {
    return switch (field) {
        inline .lean, .lean_dir, .lift => |f| .{ .float = &@field(p, @tagName(f)) },
        inline .w, .d, .top => |f| .{ .float = &@field(p.shape, @tagName(f)) },
        .missing => .{ .count = &p.shape.missing },
        inline .ricketiness, .brittle, .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight => |f| .{ .count = &@field(p, @tagName(f)) },
        .mirror => .{ .flag = &p.shape.mirror },
        inline .fell_from_far, .round, .raised, .unlit => |f| .{ .flag = &@field(p, @tagName(f)) },
        .seed, .item, .note, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .spawn_time, .ai, .boss, .weather, .night_weather, .weather_strength, .night_strength, .weather_cycle, .path => null,
    };
}

pub fn floatOf(p: *Placement, field: Field) ?*f32 {
    const value = scalarOf(p, field) orelse return null;
    return if (value == .float) value.float else null;
}

fn countOf(p: *Placement, field: Field) ?*u8 {
    const value = scalarOf(p, field) orelse return null;
    return if (value == .count) value.count else null;
}

fn floatValue(p: Placement, field: Field) f32 {
    var copy = p;
    return floatOf(&copy, field).?.*;
}

pub fn validPlacementName(field: Field, text: []const u8) bool {
    return if (field == .crystal_name) validTitle(text) else validDestination(text);
}

pub const cave_half_width: f32 = 0.84;
pub const max_lean: f32 = 30;
pub const min_scale: f32 = 0.2;
pub const max_scale: f32 = 12;
pub const max_lift: f32 = 1;
pub const max_missing: u8 = masonry.voussoirs - 1;
pub const max_brittle: u8 = 2;
pub fn within(r: [2]f32, value: f32) bool {
    return value >= r[0] and value <= r[1];
}

const scale_limits = [2]f32{ min_scale, max_scale };

pub fn limits(kind: Kind, field: Field) ?[2]f32 {
    if (kind == .location and (field == .w or field == .d)) return .{ 0.25, max_floor };
    if (kind.bridge()) return switch (field) {
        .w => .{ 2, 48 },
        .d => .{ 0.85, 6 },
        .ricketiness => .{ 0, full_percent },
        else => null,
    };
    // Ramp w is half the climb run, d half the width. Limit the grade for walking.
    if (kind == .ramp) return switch (field) {
        .w => .{ 1.5, 24 },
        .d => .{ 0.25, 18 },
        else => null,
    };
    return switch (field) {
        .lean => .{ 0, max_lean },
        .lift => .{ -max_lift, max_lift },
        .w => .{ 0.3, 12 },
        .d => .{ 0.2, 4.5 },
        .top => .{ 0.8, 16 },
        .missing => .{ 0, max_missing },
        .brittle => .{ 0, max_brittle },
        .light, .light_fade, .light_round => .{ 0, full_percent },
        .light_tint => .{ 0, light_tints.len - 1 },
        .light_night, .light_sight => .{ 0, 1 },
        .ricketiness, .lean_dir, .seed, .mirror, .item, .note, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .fell_from_far, .round, .raised, .unlit, .spawn_time, .ai, .boss, .weather, .night_weather, .weather_strength, .night_strength, .weather_cycle, .path => null,
    };
}

const full_percent = 100;

pub fn percent(stored: anytype) f32 {
    return @as(f32, @floatFromInt(stored)) / full_percent;
}

pub fn numberOf(p: Placement, field: Field) f32 {
    var copy = p;
    return if (countOf(&copy, field)) |count| @floatFromInt(count.*) else floatValue(p, field);
}

pub fn setNumber(p: *Placement, field: Field, value: f32) void {
    if (countOf(p, field)) |count| count.* = @intFromFloat(value) else floatOf(p, field).?.* = value;
}

pub fn accepted(p: Placement) bool {
    if (!std.math.isFinite(p.yaw) or !std.math.isFinite(p.lean_dir)) return false;
    if (!largest_floor.contains(p.x, p.z) or !within(scale_limits, p.scale)) return false;
    if (p.kind.holdsItem() and p.loot.total() == 0) return false;
    if (p.spawn_time != null and !p.kind.has(.spawn_time)) return false;
    if (p.ai != null and !p.kind.has(.ai)) return false;
    if (p.boss != 0 and !p.kind.has(.boss)) return false;
    if (!p.weather.allowedByDay()) return false;
    if (p.path.len != 0) {
        if (!p.kind.has(.path)) return false;
        for (p.path.constSlice()) |point| {
            if (!within(.{ -1, 1 }, point[0]) or !within(.{ -1, 1 }, point[1])) return false;
        }
        if (!area_map.simple(p.path.constSlice(), true)) return false;
    }
    const default = Placement{ .kind = p.kind, .x = 0, .z = 0 };
    inline for (weather_fields) |f| {
        if (!p.kind.has(f) and !std.meta.eql(@field(p, @tagName(f)), @field(default, @tagName(f)))) return false;
    }
    if (!p.weather_cycle.valid()) return false;
    const counts = comptime blk: {
        var fields: std.BoundedArray(Field, std.enums.values(Field).len) = .{};
        var probe = Placement{ .kind = .location, .x = 0, .z = 0 };
        for (std.enums.values(Field)) |f| {
            if (f != .brittle and f != .missing and countOf(&probe, f) != null) fields.appendAssumeCapacity(f);
        }
        break :blk fields;
    };
    inline for (comptime counts.constSlice()) |f| {
        if (numberOf(p, f) != numberOf(default, f) and !p.kind.has(f)) return false;
    }
    if (p.brittle > (if (p.kind.has(.brittle)) max_brittle else 0)) return false;
    if (p.roll_to) |at| if (!p.kind.has(.roll_to) or !largest_floor.contains(at[0], at[1])) return false;
    for (fieldsOf(p.kind)) |f| if (limits(p.kind, f)) |r| if (!within(r, numberOf(p, f))) return false;
    inline for (std.meta.fields(Placement)) |info| if (info.type == Name) {
        const value = &@field(p, info.name);
        if (value.len != 0) {
            const field = @field(Field, info.name);
            if (!p.kind.has(field) or !nameFits(value.*)) return false;
            if (!validPlacementName(field, value.constSlice())) return false;
        }
    };
    return !(p.kind == .arch and p.shape.top < masonry.archMinTop(p.shape.w));
}

pub fn clampFields(p: *Placement) void {
    p.yaw = @mod(p.yaw, 360);
    p.lean_dir = @mod(p.lean_dir, 360);
    p.scale = std.math.clamp(p.scale, scale_limits[0], scale_limits[1]);
    for (fieldsOf(p.kind)) |f| if (limits(p.kind, f)) |r| setNumber(p, f, std.math.clamp(numberOf(p.*, f), r[0], r[1]));
    if (p.kind == .arch) p.shape.top = @max(p.shape.top, masonry.archMinTop(p.shape.w));
}
