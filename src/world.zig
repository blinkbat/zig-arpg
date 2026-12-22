const std = @import("std");
const builtin = @import("builtin");

pub const area_map = @import("areas.zig");
pub const version = 9;
const wide_grid_version = 4;
const ruin_missing_version = 4;
const area_border_version = 8;
const location_style_version = 9;
pub const gpa = std.heap.page_allocator;
const terrain = @import("terrain.zig");
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const scripting = @import("script.zig");
const foe_kinds = @import("foe_kind.zig");
pub const FoeAI = foe_kinds.AI;

const spawn_kinds = foe_kinds.placementTable(Kind);

pub const Kind = enum(u8) {
    tree,
    snag,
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
    shelf_fungus,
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
    stalagmite,
    rock_shelf,
    basalt_columns,
    crystal_growth,
    floor_crystals,
    wall_crystals,
    corruptor,

    pub const Group = enum { trunk, tuft, ruin, fixture, foe, landform, cliff, wildlife, item, container, shrine, prop, decor, bridge, location };

    pub fn group(k: Kind) Group {
        return switch (k) {
            .tree, .bush, .snag => .trunk,
            .grass => .tuft,
            .bird, .fish, .rat, .fireflies => .wildlife,
            .cracked_fragment => .item,
            .chest => .container,
            .crystal => .shrine,
            .arch, .pier, .wall => .ruin,
            .brazier, .standing_torch, .wall_torch, .gate, .iron_gate, .fog_door => .fixture,
            .ramp, .ladder => .landform,
            .cave, .vine_cave, .cliff_vines, .cave_exit => .cliff,
            .location => .location,
            .boulder, .rock, .stump, .shipwreck, .crate, .barrel, .broadcap, .bellcap, .tablecap, .stalagmite, .rock_shelf, .basalt_columns => .prop,
            .small_rocks, .tall_grass, .cattails, .flowers, .plank, .floating_plank, .floating_crate, .floating_barrel, .mushroom_cluster, .puffballs, .shelf_fungus, .crystal_growth, .floor_crystals, .wall_crystals => .decor,
            .trunk_bridge, .snag_bridge, .rope_bridge, .wood_bridge => .bridge,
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
        return k == .fish or k.floating();
    }

    pub fn floating(k: Kind) bool {
        return k.decor() and k.base() != k and k.debris();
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

    pub fn scaled(k: Kind) bool {
        if (k == .great_twinned_toad) return true;
        return !k.foe() and !k.affectsTerrain() and !k.bridge() and k != .location and k.group() != .item and k.group() != .container and k.group() != .shrine;
    }

    pub fn turns(k: Kind) bool {
        return k != .gate and k != .cracked_fragment and k != .location and k != .fireflies;
    }

    // Ruins and gates serialize scale but take their size from shape.
    pub fn resizable(k: Kind) bool {
        return k == .great_twinned_toad or k.plant() or k.scenery() or k.base() == .brazier or k.group() == .wildlife;
    }

    pub fn scenery(k: Kind) bool {
        return k.prop() or k.decor();
    }

    pub fn base(k: Kind) Kind {
        return switch (k) {
            .iron_gate, .fog_door => .gate,
            .bush => .tree,
            .standing_torch, .wall_torch => .brazier,
            .floating_plank => .plank,
            .floating_crate => .crate,
            .floating_barrel => .barrel,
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
        return sameTag(gen.Style.Model, k.base());
    }
};

pub const Debris = enum { plank, crate, barrel };

pub fn sameTag(comptime Target: type, value: anytype) ?Target {
    return switch (value) {
        inline else => |tag| if (@hasField(Target, @tagName(tag))) @field(Target, @tagName(tag)) else null,
    };
}

pub fn migratedLootTag(text: []const u8) ?[]const u8 {
    return if (std.mem.eql(u8, text, "cracked_soul")) @tagName(Item.cracked_fragment) else null;
}

const retired_parts = [_]struct { kind: Kind, part: []const u8 }{
    .{ .kind = .trunk_bridge, .part = "leaves" },
    .{ .kind = .puffballs, .part = "fungusGills" },
    .{ .kind = .puffballs, .part = "fungusStalk" },
    .{ .kind = .mother_lantern, .part = "lanternSlabs" },
};

fn retiredPart(kind: Kind, part: []const u8) bool {
    for (retired_parts) |r| if (r.kind == kind and std.mem.eql(u8, r.part, part)) return true;
    return false;
}

fn lootTag(comptime T: type, text: []const u8) ?T {
    return std.meta.stringToEnum(T, migratedLootTag(text) orelse text);
}

pub const Item = enum {
    cracked_fragment,
    sword,
    bow,
    mace,
    poleaxe,
    wand,
    staff,
    buckler,
    spear,
    arrows,

    pub fn name(i: Item) [:0]const u8 {
        return switch (i) {
            .cracked_fragment => "Cracked Fragment",
            .arrows => "Arrows",
            inline else => |gear| (comptime gear.equipment().?).name(),
        };
    }

    pub fn equipment(i: Item) ?@import("progression.zig").Item {
        return switch (i) {
            .cracked_fragment, .arrows => null,
            inline else => |gear| @field(@import("progression.zig").Item, @tagName(gear)),
        };
    }
};

comptime {
    for (std.enums.values(@import("progression.zig").Item)) |gear| {
        if (gear != .empty and !@hasField(Item, @tagName(gear))) {
            @compileError("equipment has no map loot tag: " ++ @tagName(gear));
        }
    }
}

pub const Loot = struct {
    pub const items = std.enums.values(Item);
    pub const default = one(.cracked_fragment);
    const Counts = std.enums.EnumFieldStruct(Item, u8, 0);
    counts: Counts = .{},

    pub fn one(item: Item) Loot {
        var loot = Loot{};
        loot.set(item, 1);
        return loot;
    }

    pub fn count(loot: Loot, item: Item) u8 {
        return switch (item) {
            inline else => |tag| @field(loot.counts, @tagName(tag)),
        };
    }

    pub fn set(loot: *Loot, item: Item, quantity: u8) void {
        switch (item) {
            inline else => |tag| @field(loot.counts, @tagName(tag)) = quantity,
        }
    }

    pub fn total(loot: Loot) u16 {
        var quantity: u16 = 0;
        inline for (items) |item| quantity += loot.count(item);
        return quantity;
    }

    pub fn first(loot: Loot) ?Item {
        for (items) |item| if (loot.count(item) != 0) return item;
        return null;
    }

    pub fn eql(a: Loot, b: Loot) bool {
        return std.meta.eql(a.counts, b.counts);
    }

    fn read(text: []const u8) ParseError!Loot {
        var loot = Loot{};
        var entries = std.mem.splitScalar(u8, text, ',');
        while (entries.next()) |entry| {
            if (entry.len == 0) return error.MissingValue;
            const star = std.mem.indexOfScalar(u8, entry, '*') orelse entry.len;
            const item = lootTag(Item, entry[0..star]) orelse return error.UnknownOption;
            const quantity = if (star == entry.len) 1 else try std.fmt.parseInt(u8, entry[star + 1 ..], 10);
            if (quantity == 0 or loot.count(item) != 0) return error.ValueOutOfRange;
            loot.set(item, quantity);
        }
        return loot;
    }

    fn write(loot: Loot, out: anytype) !void {
        var comma = false;
        for (items) |item| {
            const quantity = loot.count(item);
            if (quantity == 0) continue;
            if (comma) try out.writeByte(',');
            try out.writeAll(@tagName(item));
            if (quantity != 1) try out.print("*{d}", .{quantity});
            comma = true;
        }
    }
};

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
    light,
    moderate,
    storm,
    fog,
    clearing,
    fair,
    birds,
    moonbeams,

    pub fn label(w: LocalWeather) [:0]const u8 {
        return switch (w) {
            .map => "Map default",
            .clear => "Clear",
            .showers => "Showers",
            .light => "Light rain",
            .moderate => "Rain",
            .storm => "Storm",
            .fog => "Fog",
            .clearing => "Clearing",
            .fair => "Fair",
            .birds => "Birds",
            .moonbeams => "Moonbeams",
        };
    }
};

const empty_path = area_map.Path{ .buffer = @splat(.{ 0, 0 }) };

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
        return p.spawn_time orelse if (p.kind == .fireflies) .dusk_night else .always;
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

pub const Start = struct { x: f32 = 0, z: f32 = 0, yaw: f32 = 0 };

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

pub const Field = enum { lean, lean_dir, lift, seed, w, d, top, missing, mirror, item, destination, door_name, target_door, location_name, crystal_name, roll_to, fell_from_far, ricketiness, brittle, round, raised, spawn_time, ai, boss, light, light_tint, light_fade, light_round, light_night, light_sight, weather, night_weather, path };

const field_names = names: {
    var names = std.EnumArray(Field, []const u8).initUndefined();
    for (std.enums.values(Field)) |f| names.set(f, styleKey(@tagName(f)));
    break :names names;
};

pub fn fieldsOf(kind: Kind) []const Field {
    return switch (kind) {
        .standing_torch, .wall_torch, .wall_crystals, .floor_crystals => &.{ .lift, .seed },
        .tree, .bush, .snag, .grass, .brazier, .stump, .tall_grass, .cattails, .flowers, .mushroom_cluster, .puffballs, .shelf_fungus, .broadcap, .bellcap, .tablecap, .stalagmite, .rock_shelf, .basalt_columns, .crystal_growth => &.{ .lean, .lean_dir, .lift, .seed },
        .great_twinned_toad => &.{ .lean, .lean_dir, .lift, .seed, .spawn_time },
        .boulder => &.{ .lean, .lean_dir, .lift, .seed, .location_name, .roll_to, .brittle, .round },
        .rock, .small_rocks => &.{ .lean, .lean_dir, .lift, .seed, .round },
        .arch => &.{ .w, .d, .top, .missing, .mirror, .lean, .lean_dir, .lift, .seed },
        .pier, .wall => &.{ .w, .d, .top, .mirror, .lean, .lean_dir, .lift, .seed },
        .gate, .iron_gate => &.{.seed},
        .fog_door => &.{ .w, .top, .seed, .boss },
        .mother_lantern => &.{ .spawn_time, .boss },
        .twinned_centipede, .corruptor => &.{.spawn_time},
        .cracked_fragment, .chest => &.{.item},
        .bird, .fireflies => &.{ .lift, .seed, .spawn_time },
        .rat, .fish, .mimic => &.{ .seed, .spawn_time },
        .shipwreck, .plank, .crate, .barrel, .floating_plank, .floating_crate, .floating_barrel => &.{ .lean, .lean_dir, .lift, .seed },
        .crystal => &.{ .seed, .crystal_name },
        .cliff_vines => &.{.seed},
        .cave, .vine_cave, .cave_exit => &.{ .seed, .destination, .door_name, .target_door },
        .ladder => &.{.raised},
        .ramp => &.{ .w, .d },
        .location => &.{ .w, .d, .location_name, .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight, .weather, .night_weather, .path },
        .trunk_bridge, .snag_bridge => &.{ .w, .d, .seed, .fell_from_far },
        .rope_bridge, .wood_bridge => &.{ .w, .d, .seed, .ricketiness },
        inline else => |k| if (comptime k.foe()) &.{ .spawn_time, .ai } else @compileError("missing map fields for " ++ @tagName(k)),
    };
}

const Scalar = union(enum) { float: *f32, count: *u8, flag: *bool };

fn scalarOf(p: *Placement, field: Field) ?Scalar {
    return switch (field) {
        inline .lean, .lean_dir, .lift => |f| .{ .float = &@field(p, @tagName(f)) },
        inline .w, .d, .top => |f| .{ .float = &@field(p.shape, @tagName(f)) },
        .missing => .{ .count = &p.shape.missing },
        inline .ricketiness, .brittle, .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight => |f| .{ .count = &@field(p, @tagName(f)) },
        .mirror => .{ .flag = &p.shape.mirror },
        inline .fell_from_far, .round, .raised => |f| .{ .flag = &@field(p, @tagName(f)) },
        .seed, .item, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .spawn_time, .ai, .boss, .weather, .night_weather, .path => null,
    };
}

pub fn floatOf(p: *Placement, field: Field) ?*f32 {
    const value = scalarOf(p, field) orelse return null;
    return if (value == .float) value.float else null;
}

fn sinceVersion(field: Field) u32 {
    return switch (field) {
        .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight, .weather, .night_weather, .path => location_style_version,
        .lean, .lean_dir, .lift, .seed, .w, .d, .top, .missing, .mirror, .item, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .fell_from_far, .ricketiness, .brittle, .round, .raised, .spawn_time, .ai, .boss => 1,
    };
}

fn countOf(p: *Placement, field: Field) ?*u8 {
    const value = scalarOf(p, field) orelse return null;
    return if (value == .count) value.count else null;
}

fn scalar(field: Field) bool {
    var probe = Placement{ .kind = .tree, .x = 0, .z = 0 };
    return scalarOf(&probe, field) != null;
}

fn handledAsScalar(comptime field: Field) noreturn {
    if (comptime !scalar(field)) @compileError("map field " ++ @tagName(field) ++ " has no reader or writer");
    unreachable;
}

fn floatValue(p: Placement, field: Field) f32 {
    var copy = p;
    return floatOf(&copy, field).?.*;
}

fn writeField(p: Placement, field: Field, out: anytype) !void {
    const default = Placement{ .kind = p.kind, .x = 0, .z = 0 };
    const name = field_names.get(field);
    var copy = p;
    if (scalarOf(&copy, field)) |value| {
        var base = default;
        switch (value) {
            inline .float, .count => |ptr, tag| {
                if (ptr.* != @field(scalarOf(&base, field).?, @tagName(tag)).*) try out.print(" {s}={d}", .{ name, ptr.* });
            },
            .flag => |ptr| if (ptr.*) try out.print(" {s}=1", .{name}),
        }
        return;
    }
    switch (field) {
        inline .weather, .night_weather => |f| {
            const value = @field(p, @tagName(f));
            if (value != .map) try out.print(" {s}={s}", .{ name, @tagName(value) });
        },
        .path => if (p.path.len != 0) {
            try out.print(" {s}=", .{name});
            for (p.path.constSlice(), 0..) |at, i| {
                if (i != 0) try out.writeByte(':');
                try out.print("{d},{d}", .{ at[0], at[1] });
            }
        },
        .boss => if (p.boss != 0) try out.print(" {s}={d}", .{ name, p.boss }),
        .seed => if (p.seed != default.seed) try out.print(" {s}={d}", .{ name, p.seed }),
        .spawn_time => if (p.spawn_time) |time| try out.print(" {s}={s}", .{ name, @tagName(time) }),
        .ai => if (p.ai) |ai| try out.print(" {s}={s}", .{ name, @tagName(ai) }),
        .roll_to => if (p.roll_to) |at| try out.print(" {s}={d},{d}", .{ name, at[0], at[1] }),
        .crystal_name => if (p.crystal_name.len != 0) {
            try out.print(" {s}={%}", .{ name, std.Uri.Component{ .raw = p.crystal_name.constSlice() } });
        },
        .item => if (!p.loot.eql(default.loot)) {
            try out.print(" {s}=", .{name});
            try p.loot.write(out);
        },
        inline .destination, .door_name, .target_door, .location_name => |f| {
            const value = &@field(p, @tagName(f));
            if (value.len != 0) try out.print(" {s}={s}", .{ name, value.constSlice() });
        },
        inline else => |f| handledAsScalar(f),
    }
}

fn validPlacementName(field: Field, text: []const u8) bool {
    return if (field == .crystal_name) validTitle(text) else validDestination(text);
}

fn readField(p: *Placement, field: Field, text: []const u8) !void {
    if (scalarOf(p, field)) |value| {
        switch (value) {
            .float => |ptr| {
                const parsed = try std.fmt.parseFloat(f32, text);
                if (!std.math.isFinite(parsed)) return error.ValueOutOfRange;
                if (limits(p.kind, field)) |range| if (!within(range, parsed)) return error.ValueOutOfRange;
                ptr.* = parsed;
            },
            .count => |ptr| {
                const parsed = try std.fmt.parseInt(u8, text, 10);
                if (!within(limits(p.kind, field).?, @floatFromInt(parsed))) return error.ValueOutOfRange;
                ptr.* = parsed;
            },
            .flag => |ptr| ptr.* = (try std.fmt.parseInt(u1, text, 10)) == 1,
        }
        return;
    }
    switch (field) {
        inline .weather, .night_weather => |f| {
            const value = try parseName(LocalWeather)(text);
            if (f == .weather and value == .moonbeams) return error.UnknownOption;
            @field(p, @tagName(f)) = value;
        },
        .path => {
            if (p.path.len != 0) return error.ValueOutOfRange;
            var pairs = std.mem.splitScalar(u8, text, ':');
            while (pairs.next()) |pair| {
                const comma = std.mem.indexOfScalar(u8, pair, ',') orelse return error.ValueOutOfRange;
                const x = try std.fmt.parseFloat(f32, pair[0..comma]);
                const z = try std.fmt.parseFloat(f32, pair[comma + 1 ..]);
                p.path.append(.{ x, z }) catch return error.ValueOutOfRange;
            }
        },
        .boss => p.boss = try std.fmt.parseInt(u32, text, 10),
        .seed => p.seed = try std.fmt.parseInt(u64, text, 10),
        .spawn_time => p.spawn_time = try parseName(SpawnTime)(text),
        .ai => p.ai = try parseName(FoeAI)(text),
        .roll_to => {
            const comma = std.mem.indexOfScalar(u8, text, ',') orelse return error.ValueOutOfRange;
            const at = [2]f32{ try std.fmt.parseFloat(f32, text[0..comma]), try std.fmt.parseFloat(f32, text[comma + 1 ..]) };
            if (!largest_floor.contains(at[0], at[1])) return error.ValueOutOfRange;
            p.roll_to = at;
        },
        .crystal_name => {
            var buf: [3 * name_capacity]u8 = undefined;
            if (text.len > buf.len) return error.ValueOutOfRange;
            const title = std.Uri.percentDecodeBackwards(&buf, text);
            if (!validPlacementName(field, title)) return error.ValueOutOfRange;
            p.crystal_name = boundedName(title);
        },
        .item => p.loot = try Loot.read(text),
        inline .destination, .door_name, .target_door, .location_name => |f| {
            if (!validPlacementName(field, text)) return error.ValueOutOfRange;
            @field(p, @tagName(f)) = boundedName(text);
        },
        inline else => |f| handledAsScalar(f),
    }
}

fn styleKey(comptime row: []const u8) []const u8 {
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

fn writeStyle(style: ?gen.Style, out: anytype) !void {
    switch (style orelse return) {
        inline else => |own| inline for (std.meta.fields(@TypeOf(own))) |f| {
            if (@field(own, f.name)) |choice| try out.print(" {s}={s}", .{ comptime styleKey(f.name), @tagName(choice) });
        },
    }
}

fn writeTailoring(p: Placement, out: anytype) !void {
    for (wardrobe.tailoredParts(p.kind)) |part| {
        const t = p.tailoring.of(part);
        inline for (comptime std.meta.fieldNames(wardrobe.Material)) |name| {
            if (t.set.contains(@field(wardrobe.Trait, name))) {
                try out.print(" {s}.{s}=", .{ partKey(part), comptime styleKey(name) });
                const value = @field(t.values, name);
                if (@TypeOf(value) == u8) try out.print("{d}", .{value}) else try out.writeAll(@tagName(value));
            }
        }
    }
}

fn partKey(part: wardrobe.Part) []const u8 {
    return switch (part.savedPart()) {
        inline else => |tag| comptime styleKey(@tagName(tag)),
    };
}

fn readTailoring(p: *Placement, key: []const u8, text: []const u8) !void {
    const dot = std.mem.indexOfScalar(u8, key, '.').?;
    var retired: wardrobe.Tailor = .{};
    const t = if (retiredPart(p.kind, key[0..dot]))
        &retired
    else for (wardrobe.tailoredParts(p.kind)) |part| {
        if (std.mem.eql(u8, partKey(part), key[0..dot])) break p.tailoring.at(part);
    } else return error.UnknownField;
    inline for (comptime std.meta.fieldNames(wardrobe.Material)) |name| if (std.mem.eql(u8, key[dot + 1 ..], comptime styleKey(name))) {
        const field = &@field(t.values, name);
        field.* = switch (@TypeOf(field.*)) {
            u8 => try std.fmt.parseInt(u8, text, 10),
            else => |E| std.meta.stringToEnum(E, text) orelse return error.UnknownOption,
        };
        t.set.insert(@field(wardrobe.Trait, name));
        return;
    };
    return error.UnknownField;
}

fn readStyle(p: *Placement, key: []const u8, text: []const u8) !void {
    switch (p.kind.styled() orelse return error.UnknownField) {
        inline else => |m| {
            const O = @FieldType(gen.Style, @tagName(m));
            var own: O = if (p.style) |s| @field(s, @tagName(m)) else .{};
            inline for (std.meta.fields(O)) |f| if (std.mem.eql(u8, key, comptime styleKey(f.name))) {
                @field(own, f.name) = std.meta.stringToEnum(@typeInfo(f.type).optional.child, text) orelse return error.UnknownOption;
                p.style = @unionInit(gen.Style, @tagName(m), own);
                return;
            };
            return error.UnknownField;
        },
    }
}

pub const max_floor: f32 = 2 * terrain.half;
pub const min_floor: f32 = 8;
pub const default_floor: f32 = 54;
pub const max_lean: f32 = 30;
pub const min_scale: f32 = 0.2;
pub const max_scale: f32 = 12;
pub const max_lift: f32 = 1;
pub const max_missing: u8 = masonry.voussoirs - 1;
pub const max_brittle: u8 = 2;
const masonry = @import("masonry.zig");

pub fn clampFloor(extent: f32) f32 {
    return std.math.clamp(extent, min_floor, max_floor);
}

pub const Floor = struct {
    hx: f32,
    hz: f32,

    pub fn of(width: f32, depth: f32) Floor {
        return .{ .hx = width / 2, .hz = depth / 2 };
    }

    pub fn inset(f: Floor, margin: f32) Floor {
        return .{ .hx = f.hx - margin, .hz = f.hz - margin };
    }

    pub fn contains(f: Floor, x: f32, z: f32) bool {
        return @abs(x) <= f.hx and @abs(z) <= f.hz;
    }

    pub fn clearance(f: Floor, x: f32, z: f32) f32 {
        return @min(f.hx - @abs(x), f.hz - @abs(z));
    }

    pub fn edgeFade(f: Floor, x: f32, z: f32) f32 {
        return @import("calc.zig").ease(f.clearance(x, z), 0, 1);
    }

    pub fn clamp(f: Floor, x: *f32, z: *f32) void {
        x.* = std.math.clamp(x.*, -f.hx, f.hx);
        z.* = std.math.clamp(z.*, -f.hz, f.hz);
    }
};

// Older maps can have placements outside their own floor after a resize.
pub const largest_floor = Floor.of(max_floor, max_floor);

pub const name_capacity = map_files.max_name;
pub const Name = std.BoundedArray(u8, name_capacity);
pub const no_name = Name{ .buffer = @splat(0) };
pub const default_cave = "undercroft";
pub const first_cave = "first_cave";

pub fn validMapNameByte(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == '-';
}

pub fn nameFits(name: Name) bool {
    return name.len <= name.capacity();
}

pub fn validName(name: Name) bool {
    return nameFits(name) and validDestination(name.constSlice());
}

pub fn validDestination(name: []const u8) bool {
    if (name.len == 0 or name.len > name_capacity) return false;
    for (name) |c| if (!validMapNameByte(c)) return false;
    return true;
}

pub const sameLabel = std.ascii.eqlIgnoreCase;

pub fn printable(point: u21) bool {
    return point >= ' ' and !(point >= 0x7f and point < 0xa0);
}

pub fn validTitle(text: []const u8) bool {
    if (text.len == 0 or text.len > name_capacity or std.mem.trim(u8, text, " ").len != text.len) return false;
    var chars = (std.unicode.Utf8View.init(text) catch return false).iterator();
    while (chars.nextCodepoint()) |point| if (!printable(point)) return false;
    return true;
}

pub fn titleName(text: []const u8) Name {
    return boundedName(std.mem.trim(u8, boundedName(text).constSlice(), spacing));
}

pub fn boundedName(name: []const u8) Name {
    const end = @import("calc.zig").charStart(name, @min(name.len, name_capacity));
    var bounded = no_name;
    bounded.appendSliceAssumeCapacity(name[0..end]);
    return bounded;
}

test "map titles reject embedded nulls" {
    try std.testing.expectError(error.InvalidCharacter, parse("version: 9\nname: Coast\x00old\n"));
}

test "a long name is cut at a character boundary" {
    const long = "a" ** (name_capacity - 1) ++ "é";
    try std.testing.expectEqualStrings("a" ** (name_capacity - 1), boundedName(long).constSlice());
    try std.testing.expectEqualStrings(long[0 .. name_capacity - 1], boundedName(long[0 .. name_capacity - 1]).constSlice());
}

pub const Skybox = struct {
    pub const Mode = enum { auto, open_sky, cavern };
    pub const Channel = enum {
        red,
        green,
        blue,
        height,
        stalactites,
        clouds,
        stars,

        pub fn limits(c: Channel) [2]f32 {
            return switch (c) {
                .height => .{ 5.75, 16 },
                .stalactites => .{ 0, 100 },
                .red, .green, .blue => .{ 10, 200 },
                .clouds, .stars => .{ 0, 200 },
            };
        }

        pub fn value(c: Channel, sky: anytype) @TypeOf(&sky.red) {
            return switch (c) {
                inline else => |tag| &@field(sky, @tagName(tag)),
            };
        }
    };

    mode: Mode = .auto,
    red: f32 = 100,
    green: f32 = 100,
    blue: f32 = 100,
    height: f32 = 7.5,
    stalactites: f32 = 46,
    clouds: f32 = 100,
    stars: f32 = 100,

    pub fn roof(s: Skybox, highest: f32) f32 {
        return highest + s.height;
    }

    pub fn covered(s: Skybox, underground: bool) bool {
        return switch (s.mode) {
            .auto => underground,
            .open_sky => false,
            .cavern => true,
        };
    }

    fn write(s: Skybox, out: anytype) !void {
        const defaults = Skybox{};
        if (std.meta.eql(s, defaults)) return;
        try out.print(keyed(.skybox, "{s}"), .{@tagName(s.mode)});
        for (std.enums.values(Channel)) |c| {
            const val = c.value(&s).*;
            if (val != c.value(&defaults).*) try out.print(" {s}={d}", .{ @tagName(c), val });
        }
        try out.writeByte('\n');
    }

    fn read(tokens: *std.mem.TokenIterator(u8, .any)) ParseError!Skybox {
        var s = Skybox{ .mode = std.meta.stringToEnum(Mode, try nextNumber(tokens)) orelse return error.UnknownOption };
        while (tokens.next()) |pair| {
            const eq = std.mem.indexOfScalar(u8, pair, '=') orelse return error.MissingValue;
            const c = std.meta.stringToEnum(Channel, pair[0..eq]) orelse return error.UnknownField;
            const val = try std.fmt.parseFloat(f32, pair[eq + 1 ..]);
            if (!within(c.limits(), val)) return error.ValueOutOfRange;
            c.value(&s).* = val;
        }
        return s;
    }
};

pub const World = struct {
    climate: enum { clear, showers, cave } = .clear,
    skybox: Skybox = .{},
    name: Name = no_name,
    floor_w: f32 = default_floor,
    floor_d: f32 = default_floor,
    start: Start = .{},
    placements: std.ArrayListUnmanaged(Placement) = .{},
    script: scripting.Script = .{},
    areas: area_map.Set = .{},
    next_id: u32 = unplaced_id + 1,
    terrain: terrain.Grid = .{},

    pub fn deinit(w: *World) void {
        w.placements.deinit(gpa);
        w.script.deinit();
        w.areas.deinit();
        w.* = .{};
    }

    pub fn clone(w: *const World) !World {
        var copy = try w.cloneGeometry();
        errdefer copy.deinit();
        copy.script = try w.script.clone();
        copy.areas = try w.areas.clone();
        return copy;
    }

    pub fn cloneGeometry(w: *const World) !World {
        var copy = w.*;
        copy.placements = try w.placements.clone(gpa);
        copy.script = .{};
        copy.areas = .{};
        return copy;
    }

    pub fn halfX(w: *const World) f32 {
        return w.floor().hx;
    }

    pub fn halfZ(w: *const World) f32 {
        return w.floor().hz;
    }

    pub fn floor(w: *const World) Floor {
        return .of(w.floor_w, w.floor_d);
    }

    pub fn setName(w: *World, name: []const u8) void {
        w.name = titleName(name);
    }

    pub fn add(w: *World, placement: Placement) !u32 {
        var p = placement;
        p.id = w.next_id;
        w.next_id += 1;
        try w.placements.append(gpa, p);
        return p.id;
    }

    // Editor history and insertion preserve increasing ID order.
    pub fn indexOf(w: *const World, id: u32) ?usize {
        const items = w.placements.items;
        var lo: usize = 0;
        var hi: usize = items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (items[mid].id == id) return mid;
            if (items[mid].id < id) lo = mid + 1 else hi = mid;
        }
        return null;
    }

    pub fn get(w: *World, id: u32) ?*Placement {
        return &w.placements.items[w.indexOf(id) orelse return null];
    }

    pub fn at(w: *const World, id: u32) ?Placement {
        return w.placements.items[w.indexOf(id) orelse return null];
    }

    pub fn count(w: *const World, kind: Kind) usize {
        var n: usize = 0;
        for (w.placements.items) |p| n += @intFromBool(p.kind == kind);
        return n;
    }

    pub fn bossTarget(w: *const World, key: u32) ?struct { placement: *const Placement, slot: usize } {
        if (key == 0) return null;
        var slot: usize = 0;
        for (w.placements.items) |*p| {
            if (!p.kind.foe()) continue;
            if (p.boss == key) return .{ .placement = p, .slot = slot };
            slot += 1;
        }
        return null;
    }

    pub fn bossPlacement(w: *const World, key: u32) ?*const Placement {
        return (w.bossTarget(key) orelse return null).placement;
    }

    pub fn namedDoor(w: *const World, name: []const u8) ?u32 {
        if (name.len == 0) return null;
        for (w.placements.items) |*p| {
            if (sameLabel(p.door_name.constSlice(), name)) return p.id;
        }
        return null;
    }

    pub fn namedLocation(w: *const World, name: []const u8) ?*const Placement {
        if (name.len == 0) return null;
        for (w.placements.items) |*p| {
            if (p.kind == .location and sameLabel(p.location_name.constSlice(), name)) return p;
        }
        return null;
    }

    pub fn hasLocation(w: *const World, name: []const u8) bool {
        return w.areas.named(name) != null or w.namedLocation(name) != null;
    }

    pub fn write(w: *const World, out: anytype) !void {
        try out.print(keyed(.version, "{d}\n"), .{version});
        if (w.name.len > 0) try out.print(keyed(.name, "{s}\n"), .{w.name.constSlice()});
        try out.print(keyed(.floor, "{d} {d}\n"), .{ w.floor_w, w.floor_d });
        if (w.climate != .clear) try out.print(keyed(.climate, "{s}\n"), .{@tagName(w.climate)});
        try w.skybox.write(out);
        try out.print(keyed(.start, "{d} {d} {d}\n"), .{ w.start.x, w.start.z, w.start.yaw });
        inline for (comptime std.enums.values(terrain.Grid.Layer)) |layer| {
            const name = @tagName(layer);
            const blank = comptime @field(terrain.Grid{}, name)[0];
            for (0..terrain.side) |j| try writeRow(out, layer, terrain.row(&@field(w.terrain, name), j), j, blank);
        }
        for (w.placements.items) |p| {
            try out.writeAll(keyed(.at, ""));
            try writePlacement(p, out);
            try out.writeByte('\n');
        }
        try w.areas.write(w.floor(), out);
        try w.script.write(out);
    }

    pub fn text(w: *const World) ![]u8 {
        var list = std.ArrayList(u8).init(gpa);
        errdefer list.deinit();
        try w.write(list.writer());
        return list.toOwnedSlice();
    }
};

fn writePlacement(p: Placement, out: anytype) !void {
    try out.print("{s} {d} {d} {d}", .{ @tagName(p.kind), p.x, p.z, p.yaw });
    if (p.kind.scaled()) try out.print(" {d}", .{p.scale});
    for (fieldsOf(p.kind)) |field| try writeField(p, field, out);
    try writeStyle(p.style, out);
    try writeTailoring(p, out);
}

pub fn placementText(allocator: std.mem.Allocator, p: Placement) ![]u8 {
    var list = std.ArrayList(u8).init(allocator);
    errdefer list.deinit();
    try writePlacement(p, list.writer());
    return list.toOwnedSlice();
}

pub fn checkVersion(file_version: u32) ParseError!void {
    if (file_version == 0 or file_version > version) return error.UnsupportedVersion;
}

pub fn parsePlacementText(record: []const u8, file_version: u32) ParseError!Placement {
    try checkVersion(file_version);
    var tokens = std.mem.tokenizeAny(u8, record, spacing);
    return parsePlacement(&tokens, file_version);
}

pub const ParseError = error{
    DuplicateBoss,
    UnknownBoss,
    DuplicateDoorName,
    DuplicateLocationName,
    MissingVersion,
    UnsupportedVersion,
    UnknownKey,
    UnknownKind,
    UnknownField,
    UnknownOption,
    MissingValue,
    ExtraValue,
    FloorOutOfRange,
    ValueOutOfRange,
    OutOfMemory,
    InvalidCharacter,
    InvalidScript,
    InvalidArea,
    ScriptLimit,
    Overflow,
};

const Header = enum { version, name, floor, climate, skybox, start, at };
const spacing = " \t";
const dry_water_token = "_";
const water_tokens = std.EnumArray(terrain.WaterKind, struct { prefix: []const u8, shallow: []const u8 }).init(.{
    .clear = .{ .prefix = "", .shallow = "shallow" },
    .murkwater = .{ .prefix = "murk/", .shallow = "murk-shallow" },
    .lava = .{ .prefix = "lava/", .shallow = "lava-shallow" },
});

fn recordFields(raw: []const u8) ParseError!?struct { key: []const u8, value: []const u8 } {
    const line = std.mem.trim(u8, raw, spacing ++ "\r");
    if (line.len == 0 or line[0] == '#') return null;
    const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.UnknownKey;
    return .{ .key = line[0..colon], .value = std.mem.trim(u8, line[colon + 1 ..], spacing) };
}

pub fn keyed(comptime key: anytype, comptime format: []const u8) []const u8 {
    return @tagName(key) ++ ": " ++ format;
}

pub const record_options: std.json.StringifyOptions = .{ .emit_null_optional_fields = false };

pub fn writeRecord(comptime key: anytype, value: anytype, out: anytype) !void {
    try out.writeAll(keyed(key, ""));
    try std.json.stringify(value, record_options, out);
    try out.writeByte('\n');
}

fn nextNumber(tokens: *std.mem.TokenIterator(u8, .any)) ![]const u8 {
    return tokens.next() orelse error.MissingValue;
}

pub fn parse(source: []const u8) ParseError!World {
    var w = World{};
    errdefer w.deinit();
    var area_borders: std.BoundedArray([]const u8, area_map.max_areas - 1) = .{};
    var file_version: u32 = 0;
    const bom = "\xEF\xBB\xBF";
    var lines = std.mem.splitScalar(u8, if (std.mem.startsWith(u8, source, bom)) source[bom.len..] else source, '\n');
    while (lines.next()) |raw| {
        const record = (try recordFields(raw)) orelse continue;
        const key = record.key;
        const rest = record.value;
        const header = std.meta.stringToEnum(Header, key);
        if (file_version == 0) {
            if (header != .version) return error.MissingVersion;
            const v = try std.fmt.parseInt(u32, rest, 10);
            try checkVersion(v);
            file_version = v;
            continue;
        }
        var tokens = std.mem.tokenizeAny(u8, rest, spacing);
        if (header) |h| switch (h) {
            .version => return error.UnknownKey,
            .name => {
                if (std.mem.indexOfScalar(u8, rest, 0) != null) return error.InvalidCharacter;
                w.setName(rest);
            },
            .climate => w.climate = std.meta.stringToEnum(@TypeOf(w.climate), rest) orelse return error.UnknownOption,
            .skybox => w.skybox = try Skybox.read(&tokens),
            .floor => {
                w.floor_w = try std.fmt.parseFloat(f32, try nextNumber(&tokens));
                w.floor_d = try std.fmt.parseFloat(f32, try nextNumber(&tokens));
                if (tokens.next() != null) return error.ExtraValue;
                for ([_]f32{ w.floor_w, w.floor_d }) |extent| if (!within(.{ min_floor, max_floor }, extent)) return error.FloorOutOfRange;
            },
            .start => {
                w.start.x = try std.fmt.parseFloat(f32, try nextNumber(&tokens));
                w.start.z = try std.fmt.parseFloat(f32, try nextNumber(&tokens));
                if (tokens.next()) |yaw| w.start.yaw = try std.fmt.parseFloat(f32, yaw);
                if (tokens.next() != null) return error.ExtraValue;
                if (!std.math.isFinite(w.start.yaw) or !largest_floor.contains(w.start.x, w.start.z)) return error.ValueOutOfRange;
            },
            .at => {
                const p = try parsePlacement(&tokens, file_version);
                if (w.placements.items.len == 0) {
                    const records = std.mem.count(u8, source, "\n" ++ @tagName(Header.at) ++ ":");
                    try w.placements.ensureTotalCapacityPrecise(gpa, @min(records, max_bytes / @sizeOf(Placement)));
                }
                if (w.namedDoor(p.door_name.constSlice()) != null) return error.DuplicateDoorName;
                if (p.kind.foe() and w.bossPlacement(p.boss) != null) return error.DuplicateBoss;
                if (p.kind == .location and w.namedLocation(p.location_name.constSlice()) != null) return error.DuplicateLocationName;
                _ = try w.add(p);
            },
        } else if (std.meta.stringToEnum(area_map.Record, key)) |area_record| {
            if (file_version < area_border_version) return error.InvalidArea;
            switch (area_record) {
                .area_title => {
                    if (w.areas.base.len != 0 or !validTitle(rest)) return error.InvalidArea;
                    w.areas.base = boundedName(rest);
                },
                .area_border => area_borders.append(rest) catch return error.InvalidArea,
            }
        } else if (layerOf(key)) |layer| switch (layer) {
            inline else => |l| try parseRow(&@field(w.terrain, @tagName(l)), &tokens, if (file_version < wide_grid_version) terrain.legacy_side else terrain.side, cellParser(l)),
        } else if (std.meta.stringToEnum(scripting.Record, key)) |script_record| {
            try w.script.parse(script_record, rest);
        } else return error.UnknownKey;
    }
    if (file_version == 0) return error.MissingVersion;
    for (area_borders.constSlice()) |border| w.areas.readBorder(border, w.floor()) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.DuplicateLocationName => return error.DuplicateLocationName,
        else => return error.InvalidArea,
    };
    w.areas.rebuild(w.floor()) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.InvalidArea,
    };
    for (w.areas.faces.items) |*face| {
        if (w.namedLocation(face.title.constSlice()) != null) return error.DuplicateLocationName;
    }
    for (w.placements.items) |*p| {
        if (p.kind == .fog_door and p.boss != 0 and w.bossPlacement(p.boss) == null) return error.UnknownBoss;
    }
    try w.script.validate();
    return w;
}

test "fog door links require one eligible boss for each key" {
    try std.testing.expectError(error.UnknownBoss, parse("version: 8\nat: fog_door 0 0 w=1.7 top=2.4 boss=8\n"));
    try std.testing.expectError(error.DuplicateBoss, parse("version: 8\nat: mother_lantern 2 3 boss=8\nat: mother_lantern 5 8 boss=8\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 8\nat: pib 2 3 boss=8\n"));
}

test "location polygons and weather survive saving, translation and scaling" {
    var map = try parse("version: 9\nat: location 0 0 w=8 d=8 weather=fog nightWeather=moonbeams path=-1,-1:-1,1:0,1:0,0:1,0:1,-1\n");
    defer map.deinit();
    const data = try map.text();
    defer gpa.free(data);
    var back = try parse(data);
    defer back.deinit();
    var p = back.placements.items[0];
    try std.testing.expect(p.same(map.placements.items[0]));
    try std.testing.expectEqual(LocalWeather.fog, p.weather);
    try std.testing.expectEqual(LocalWeather.moonbeams, p.night_weather);
    p.x = 6;
    p.shape.w = 4;
    const r = p.region();
    try std.testing.expect(r.contains(5, 1) and r.contains(6, 1) and !r.contains(7, 1));
    try std.testing.expectEqual(area_map.Direction.east, r.crossedEdge(.{ 7, 1 }, .{ 5, 1 }));
    try std.testing.expect(accepted(p));
    p.path.slice()[0][0] = -2;
    try std.testing.expect(!accepted(p));
    for ([_][]const u8{ "0,0:1,1", "-1,-1:1,1:1,-1:-1,1", "-1,0:0,0:1,0", "1,1:1,1:0,-1", "0,0:2,0:1,1" }) |bad| {
        var buf: [100]u8 = undefined;
        const text = try std.fmt.bufPrint(&buf, "location 0 0 w=2 d=2 path={s}", .{bad});
        try std.testing.expectError(error.ValueOutOfRange, parsePlacementText(text, version));
    }
    try std.testing.expectError(error.UnknownOption, parsePlacementText("location 0 0 w=2 d=2 weather=snow", version));
}

test "location lights round trip without changing the script rectangle or old maps" {
    const record = "location 1 2 0 w=8 d=4 locationName=Ring";
    const unlit = try parsePlacementText(record, version);
    const original = try placementText(std.testing.allocator, unlit);
    defer std.testing.allocator.free(original);
    try std.testing.expectEqualStrings(record, original);
    const lit = try parsePlacementText(record ++ " light=73 lightTint=5 lightFade=0 lightRound=100 lightNight=1 lightSight=1", version);
    const encoded = try placementText(std.testing.allocator, lit);
    defer std.testing.allocator.free(encoded);
    try std.testing.expectEqualDeep(lit, try parsePlacementText(encoded, version));
    try std.testing.expectEqual(unlit.region(), lit.region());
    for ([_][]const u8{ record ++ " light=101", record ++ " lightTint=8", record ++ " lightNight=2", record ++ " lightSight=2", record ++ " lightRound=101" }) |bad| {
        try std.testing.expectError(error.ValueOutOfRange, parsePlacementText(bad, version));
    }
    try std.testing.expectError(error.UnknownField, parsePlacementText("tree 0 0 light=50", version));
}

test "area borders round trip and reject duplicate and incomplete locations" {
    const source =
        \\version: 8
        \\floor: 20 20
        \\area_title: Coast
        \\area_border: {"title":"Murkwater Quarry","path":[[-10,0],[0,-2],[10,0]],"side":"second"}
    ;
    var map = try parse(source);
    defer map.deinit();
    const data = try map.text();
    defer gpa.free(data);
    var reopened = try parse(data);
    defer reopened.deinit();
    try std.testing.expect(reopened.hasLocation("murkwater quarry"));
    try std.testing.expectEqualStrings("Coast", reopened.areas.titleAt(.{ 4, 4 }).?.constSlice());
    try std.testing.expectEqualStrings("Murkwater Quarry", reopened.areas.titleAt(.{ 4, -4 }).?.constSlice());
    try std.testing.expectError(error.DuplicateLocationName, parse(source ++ "\nat: location 0 0 w=4 d=4 locationName=Coast\n"));
    try std.testing.expectError(error.InvalidArea, parse("version: 8\narea_title: Coast\narea_border: {\"title\":\"Quarry\",\"path\":[[0,0],[0,1]],\"side\":\"first\"}\n"));
}

fn writeRow(out: anytype, comptime layer: terrain.Grid.Layer, row: anytype, j: usize, blank: std.meta.Elem(@TypeOf(row))) !void {
    const T = @TypeOf(blank);
    if (std.mem.allEqual(T, row, blank)) return;
    try out.print("{s}: {d}", .{ rowKey(layer), j });
    var i: usize = 0;
    while (i < row.len) {
        var n: usize = 1;
        while (i + n < row.len and row[i + n] == row[i]) n += 1;
        if (@typeInfo(T) == .@"enum") {
            try out.print(" {s}", .{@tagName(row[i])});
        } else if (layer == .water) {
            switch (terrain.WaterKind.decode(row[i])) {
                .dry => try out.writeAll(" " ++ dry_water_token),
                .shallow => |kind| try out.print(" {s}", .{water_tokens.get(kind).shallow}),
                .pond => |pond| try out.print(" {s}{d}", .{ water_tokens.get(pond.kind).prefix, pond.level }),
            }
        } else try out.print(" {d}", .{row[i]});
        if (n > 1) try out.print("*{d}", .{n});
        i += n;
    }
    try out.writeByte('\n');
}

fn rowKey(comptime layer: terrain.Grid.Layer) []const u8 {
    return if (layer == .levels) "ground" else @tagName(layer);
}

fn layerOf(key: []const u8) ?terrain.Grid.Layer {
    inline for (comptime std.enums.values(terrain.Grid.Layer)) |layer| if (std.mem.eql(u8, key, rowKey(layer))) return layer;
    return null;
}

fn cellParser(comptime layer: terrain.Grid.Layer) fn ([]const u8) ParseError!std.meta.Elem(@FieldType(terrain.Grid, @tagName(layer))) {
    return switch (layer) {
        .levels => parseLevel,
        .water => parseWater,
        .cover => parseName(terrain.Cover),
        .border => parseName(terrain.Border),
    };
}

fn parseLevel(text: []const u8) ParseError!i8 {
    const level = try std.fmt.parseInt(i8, text, 10);
    if (level < terrain.min_level or level > terrain.max_level) return error.ValueOutOfRange;
    return level;
}

fn parseWater(text: []const u8) ParseError!i8 {
    if (std.mem.eql(u8, text, dry_water_token)) return terrain.dry;
    inline for (comptime std.enums.values(terrain.WaterKind)) |kind| {
        const tokens = comptime water_tokens.get(kind);
        if (std.mem.eql(u8, text, tokens.shallow)) return kind.storeShallow();
        if (tokens.prefix.len != 0 and std.mem.startsWith(u8, text, tokens.prefix)) return kind.store(try parseLevel(text[tokens.prefix.len..]));
    }
    return terrain.WaterKind.clear.store(try parseLevel(text));
}

fn parseName(comptime E: type) fn ([]const u8) ParseError!E {
    return struct {
        fn parse(text: []const u8) ParseError!E {
            return std.meta.stringToEnum(E, text) orelse error.UnknownOption;
        }
    }.parse;
}

fn parseRow(grid: anytype, tokens: *std.mem.TokenIterator(u8, .any), width: usize, comptime cell: anytype) ParseError!void {
    const j = try std.fmt.parseInt(usize, try nextNumber(tokens), 10);
    if (j >= width) return error.ValueOutOfRange;
    const pad = terrain.padFor(width);
    const row = terrain.row(grid, j + pad)[pad..][0..width];
    var i: usize = 0;
    while (tokens.next()) |token| {
        const star = std.mem.indexOfScalar(u8, token, '*');
        const value = try cell(token[0 .. star orelse token.len]);
        const n = if (star) |s| try std.fmt.parseInt(usize, token[s + 1 ..], 10) else 1;
        if (n == 0 or n > row.len - i) return error.ValueOutOfRange;
        @memset(row[i .. i + n], value);
        i += n;
    }
    if (i != row.len) return error.MissingValue;
}

fn parsePlacement(tokens: *std.mem.TokenIterator(u8, .any), file_version: u32) ParseError!Placement {
    const kind = lootTag(Kind, tokens.next() orelse return error.MissingValue) orelse return error.UnknownKind;
    var p = Placement{
        .kind = kind,
        .x = try std.fmt.parseFloat(f32, try nextNumber(tokens)),
        .z = try std.fmt.parseFloat(f32, try nextNumber(tokens)),
    };
    var positional: usize = 0;
    while (tokens.next()) |token| {
        if (std.mem.indexOfScalar(u8, token, '=')) |eq| {
            const key = token[0..eq];
            const field = for (fieldsOf(kind)) |f| {
                if (std.mem.eql(u8, field_names.get(f), key)) break f;
            } else null;
            if (field) |f| {
                if (file_version < sinceVersion(f)) return error.UnknownField;
                try readField(&p, f, token[eq + 1 ..]);
            } else if (file_version < ruin_missing_version and (kind == .wall or kind == .pier) and std.mem.eql(u8, key, field_names.get(.missing))) {
                if (try std.fmt.parseInt(u8, token[eq + 1 ..], 10) > max_missing) return error.ValueOutOfRange;
            } else if (std.mem.indexOfScalar(u8, key, '.') != null)
                try readTailoring(&p, key, token[eq + 1 ..])
            else
                try readStyle(&p, key, token[eq + 1 ..]);
            positional = 2;
            continue;
        }
        switch (positional) {
            0 => p.yaw = try std.fmt.parseFloat(f32, token),
            1 => if (kind.scaled()) {
                p.scale = try std.fmt.parseFloat(f32, token);
            } else return error.ExtraValue,
            else => return error.ExtraValue,
        }
        positional += 1;
    }
    if (!accepted(p)) return error.ValueOutOfRange;
    return p;
}

fn within(r: [2]f32, value: f32) bool {
    return value >= r[0] and value <= r[1];
}

test "crystal names reject control characters, invalid UTF-8 and oversized titles" {
    for ([_][]const u8{ "%0A", "%C2%85", "%FF", "x" ** (name_capacity + 1), "%25" ** (name_capacity + 1) }) |bad| {
        var buf: [256]u8 = undefined;
        const record = try std.fmt.bufPrint(&buf, "crystal 1 1 crystalName={s}", .{bad});
        try std.testing.expectError(error.ValueOutOfRange, parsePlacementText(record, version));
    }
}

test "placement reservation fits saved rows and accepts additional indented rows" {
    const rows = "version: 5\n" ++ "at: tree 0 0\n" ** 8;
    var saved = try parse(rows);
    defer saved.deinit();
    try std.testing.expectEqual(@as(usize, 8), saved.placements.capacity);
    var edited = try parse(rows ++ "# at: comment\n  at: rock 1 2\n");
    defer edited.deinit();
    try std.testing.expectEqual(@as(usize, 9), edited.placements.items.len);
    try std.testing.expectEqual(Kind.rock, edited.placements.items[8].kind);
}

test "a repeated placement field cannot hide an invalid value" {
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: tree 0 0 lean=99 lean=1\n"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: tree 0 0 leanDir=nan leanDir=0\n"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: arch 0 0 missing=255 missing=0\n"));
    var map = try parse("version: 5\nat: tree 0 0 lean=1 lean=2\n");
    defer map.deinit();
    try std.testing.expectEqual(@as(f32, 2), map.placements.items[0].lean);
}

test "linked saves ignore damaged maps without an incoming destination" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .root = tmp.dir };
    const source = comptime fixtureName("linked_source");
    const damaged = fixtureName("linked_damaged");
    const renamed = fixtureName("linked_renamed");
    var map = World{};
    defer map.deinit();
    try store.saveNew(&map, source);

    var path_buffer: Store.Path = undefined;
    const path = try Store.relative(&path_buffer, damaged);
    const door = Store.DoorRename{ .before = boundedName("entry"), .after = boundedName("return") };
    try tmp.dir.writeFile(.{ .sub_path = path, .data = "version: 6\nname: " ++ source ++ "\nat: cave 0 0 destination=" ++ source ++ " destination=" ++ source ++ "_other targetDoor=entry\nat: cave 2 2 destination=" ++ source ++ " targetDoor=other\ninvalid\n" });
    try store.saveLinked(&map, source, null, &.{door});

    try tmp.dir.writeFile(.{ .sub_path = path, .data = "version: 6\n\tat:\tcave 0 0 destination=" ++ source ++ "\r\ninvalid\n" });
    try std.testing.expectError(error.UnknownKey, store.saveLinked(&map, source, renamed, &.{}));
    try std.testing.expect(try store.contains(source));
    try std.testing.expect(!try store.contains(renamed));
}

test "incoming link updates preserve the rest of the map file exactly" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .root = tmp.dir };
    const source = comptime fixtureName("preserved_source");
    const incoming = fixtureName("preserved_incoming");
    const renamed = comptime fixtureName("preserved_renamed");
    var map = World{};
    defer map.deinit();
    try store.saveNew(&map, source);

    var path_buffer: Store.Path = undefined;
    const standard_path = try Store.relative(&path_buffer, incoming);
    if (builtin.os.tag == .windows) _ = std.ascii.upperString(path_buffer[standard_path.len - map_files.extension.len .. standard_path.len], map_files.extension);
    const path = path_buffer[0..standard_path.len];
    const header = "\xEF\xBB\xBFversion: 5\r\n# Keep the old road clear\r\n\r\n";
    const placement = "\tat:\tcave 0.00 2 90  ";
    const tail = "  seed=42\t\r\n# end";
    try tmp.dir.writeFile(.{ .sub_path = path, .data = header ++ placement ++ "destination=" ++ source ++ "\ttargetDoor=entry" ++ tail });
    const door = Store.DoorRename{ .before = boundedName("entry"), .after = boundedName("return") };
    try store.saveLinked(&map, source, renamed, &.{door});

    const changed = try tmp.dir.readFileAlloc(std.testing.allocator, path, max_bytes);
    defer std.testing.allocator.free(changed);
    try std.testing.expectEqualStrings(header ++ placement ++ "destination=" ++ renamed ++ "\ttargetDoor=return" ++ tail, changed);

    try tmp.dir.writeFile(.{ .sub_path = path, .data = header ++ placement ++ "destination=legacy destination=" ++ renamed ++ " targetDoor=old targetDoor=return" ++ tail });
    const removed = Store.DoorRename{ .before = boundedName("return"), .after = no_name };
    try store.saveLinked(&map, renamed, null, &.{removed});
    var reopened = try store.load(incoming);
    defer reopened.deinit();
    try std.testing.expectEqual(@as(usize, 0), reopened.placements.items[0].destination.len);
    try std.testing.expectEqual(@as(usize, 0), reopened.placements.items[0].target_door.len);
}

const scale_limits = [2]f32{ min_scale, max_scale };

pub fn limits(kind: Kind, field: Field) ?[2]f32 {
    if (kind == .location and (field == .w or field == .d)) return .{ 0.25, max_floor };
    if (kind.bridge()) return switch (field) {
        .w => .{ 2, 48 },
        .d => .{ 0.85, 6 },
        .ricketiness => .{ 0, 100 },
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
        .light, .light_fade, .light_round => .{ 0, 100 },
        .light_tint => .{ 0, light_tints.len - 1 },
        .light_night, .light_sight => .{ 0, 1 },
        .ricketiness, .lean_dir, .seed, .mirror, .item, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .fell_from_far, .round, .raised, .spawn_time, .ai, .boss, .weather, .night_weather, .path => null,
    };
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
    if (p.weather == .moonbeams) return false;
    if (p.path.len != 0) {
        if (!p.kind.has(.path)) return false;
        for (p.path.constSlice()) |point| {
            if (!within(.{ -1, 1 }, point[0]) or !within(.{ -1, 1 }, point[1])) return false;
        }
        if (!area_map.simple(p.path.constSlice(), true)) return false;
    }
    if ((p.weather != .map and !p.kind.has(.weather)) or (p.night_weather != .map and !p.kind.has(.night_weather))) return false;
    const default = Placement{ .kind = p.kind, .x = 0, .z = 0 };
    for (std.enums.values(Field)) |f| {
        var probe = default;
        if (f == .brittle or f == .missing or countOf(&probe, f) == null) continue;
        if (!p.kind.has(f) and numberOf(p, f) != numberOf(default, f)) return false;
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

pub const shipping = @import("worlds").maps;
pub const fixtures = @import("worlds").fixtures;
pub fn fixtureName(comptime name: []const u8) []const u8 {
    return map_files.fixture_prefix ++ name;
}

pub const fixture_map = fixtureName("fixture");
pub const lava_fixture = fixtureName("lava_cave");
pub const mushroom_fixture = fixtureName("mushrooms");
pub const terrain_fixture = fixtureName("terrain");
pub const shore_fixture = fixtureName("shore");
pub const cliffs_fixture = fixtureName("cliffs");
pub const bridge_fixture = fixtureName("bridges");
pub const plank_bridges_fixture = fixtureName("plank_bridges");
pub const corruptor_fixture = fixtureName("corruptor");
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
pub const app_name = "Wanderer";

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

const map_files = @import("map_files.zig");
const dir_name = map_files.dir_name;
const max_bytes = 8 * 1024 * 1024;

pub fn isTestMap(path: []const u8) bool {
    return std.mem.startsWith(u8, std.fs.path.basename(path), map_files.fixture_prefix);
}

test "fixture aliases follow map identity while test writes require the literal prefix" {
    try std.testing.expect(map_files.isFixture("test_bridge"));
    try std.testing.expect(!map_files.isFixture("test"));
    try std.testing.expectEqual(builtin.os.tag == .windows, map_files.isFixture("TEST_bridge"));
    try std.testing.expect(map_files.isFixtureFor(.windows, "TEST_bridge"));
    try std.testing.expect(!map_files.isFixtureFor(.linux, "TEST_bridge"));
    try std.testing.expect(!map_files.isFixtureFor(.macos, "TEST_bridge"));
    try std.testing.expect(map_files.storedNameLess(.windows, "a", "B"));
    try std.testing.expect(!map_files.storedNameLess(.linux, "a", "B"));
    try std.testing.expect(isTestMap("worlds/test/test_bridge.world"));
    try std.testing.expect(!isTestMap("worlds/test/TEST_bridge.world"));
}

pub fn readFile(dir: std.fs.Dir, path: []const u8) !World {
    const data = try dir.readFileAlloc(gpa, path, max_bytes);
    defer gpa.free(data);
    return parse(data);
}

pub fn writeFile(w: *const World, dir: std.fs.Dir, path: []const u8) !void {
    try writeMap(w, dir, path, .replace);
}

pub const Publication = enum { create, replace };

fn writeMap(w: *const World, dir: std.fs.Dir, path: []const u8, publication: Publication) !void {
    if (builtin.is_test and !isTestMap(path)) return error.TestsWriteOnlyTestMaps;
    if (std.fs.path.dirname(path)) |parent| try dir.makePath(parent);
    try publishFile(dir, path, w, World.write, max_bytes, publication);
}

// Refuse saves over unreadable files.
pub fn unreadableOnDisk(file_name: []const u8, err: anyerror) bool {
    if (err == error.FileNotFound) return false;
    std.log.warn("unreadable {s} ({s}); it will not be overwritten", .{ file_name, @errorName(err) });
    return true;
}

pub fn writeJsonAtomic(dir: std.fs.Dir, path: []const u8, value: anytype, limit: u64, publication: Publication) !void {
    try publishFile(dir, path, value, writeJson, limit, publication);
}

fn writeJson(value: anytype, out: anytype) !void {
    try std.json.stringify(value, .{ .whitespace = .indent_2 }, out);
    try out.writeByte('\n');
}

fn publishFile(dir: std.fs.Dir, path: []const u8, context: anytype, comptime fill: anytype, limit: u64, publication: Publication) !void {
    var file = try dir.atomicFile(path, .{});
    defer file.deinit();
    try fillAtomic(&file, context, fill, limit);
    try finishFile(&file, publication);
}

fn fillAtomic(file: *std.fs.AtomicFile, context: anytype, comptime fill: anytype, limit: u64) !void {
    var buffered = std.io.bufferedWriter(file.file.writer());
    try fill(context, buffered.writer());
    try buffered.flush();
    if (try file.file.getEndPos() > limit) return error.FileTooBig;
}

fn finishFile(file: *std.fs.AtomicFile, publication: Publication) !void {
    if (publication == .replace) return file.finish();
    file.file.close();
    file.file_open = false;
    if (builtin.os.tag == .windows) {
        const windows = std.os.windows;
        const source = try windows.sliceToPrefixedFileW(file.dir.fd, &file.tmp_path_buf);
        const dest = try windows.sliceToPrefixedFileW(file.dir.fd, file.dest_basename);
        try std.posix.renameatW(file.dir.fd, source.span(), file.dir.fd, dest.span(), windows.FALSE);
        file.file_exists = false;
    } else {
        try std.posix.linkat(file.dir.fd, &file.tmp_path_buf, file.dir.fd, file.dest_basename, 0);
    }
}

test "an oversized save preserves the readable map and an exact fit succeeds" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = std.fmt.comptimePrint(map_files.file_format, .{map_files.fixture_prefix ++ "size"});
    var w = World{};
    w.setName("Original");
    try writeFile(&w, tmp.dir, path);
    const limit = (try tmp.dir.statFile(path)).size;
    w.setName("Original!");
    try std.testing.expectError(error.FileTooBig, publishFile(tmp.dir, path, &w, World.write, limit, .replace));
    try std.testing.expectError(error.PathAlreadyExists, publishFile(tmp.dir, path, &w, World.write, max_bytes, .create));
    var kept = try readFile(tmp.dir, path);
    defer kept.deinit();
    try std.testing.expectEqualStrings("Original", kept.name.constSlice());
    w.setName("Modified");
    try publishFile(tmp.dir, path, &w, World.write, limit, .replace);
    var saved = try readFile(tmp.dir, path);
    defer saved.deinit();
    try std.testing.expectEqualStrings("Modified", saved.name.constSlice());
}

pub fn storeDir(root: ?std.fs.Dir, sub: []const u8, create: bool) !std.fs.Dir {
    const r = root orelse return appDataDir(create);
    if (create) try r.makePath(sub);
    return r.openDir(sub, .{});
}

pub fn storeRoot(root: ?std.fs.Dir, create: bool) !std.fs.Dir {
    return storeDir(root, ".", create);
}

fn appDataDir(create: bool) !std.fs.Dir {
    const path = try std.fs.getAppDataDir(gpa, app_name);
    defer gpa.free(path);
    if (create) try std.fs.cwd().makePath(path);
    return std.fs.openDirAbsolute(path, .{});
}

pub const FileUpdate = struct {
    path: []const u8,
    before: ?std.fs.AtomicFile,
    after: std.fs.AtomicFile,

    pub fn json(dir: std.fs.Dir, path: []const u8, original: []const u8, value: anytype, limit: u64) !FileUpdate {
        return stage(dir, path, original, value, writeJson, limit);
    }

    fn stage(dir: std.fs.Dir, path: []const u8, original: ?[]const u8, value: anytype, comptime fill: anytype, limit: u64) !FileUpdate {
        const owned = try gpa.dupe(u8, path);
        errdefer gpa.free(owned);
        var after = try dir.atomicFile(owned, .{});
        errdefer after.deinit();
        try fillAtomic(&after, value, fill, limit);
        var before: ?std.fs.AtomicFile = null;
        errdefer if (before) |*backup| backup.deinit();
        if (original) |bytes| {
            before = try dir.atomicFile(owned, .{});
            try before.?.file.writeAll(bytes);
        }
        return .{ .path = owned, .before = before, .after = after };
    }

    pub fn deinit(update: *FileUpdate) void {
        if (update.before) |*backup| backup.deinit();
        update.after.deinit();
        gpa.free(update.path);
    }

    fn publish(update: *FileUpdate) !void {
        const backup = if (update.before) |*file| file else return finishFile(&update.after, .create);
        {
            const original = try backup.dir.openFile(&backup.tmp_path_buf, .{});
            defer original.close();
            const current = try backup.dir.openFile(backup.dest_basename, .{});
            defer current.close();
            var a: [16384]u8 = undefined;
            var b: [a.len]u8 = undefined;
            while (true) {
                const n = try original.readAll(&a);
                if (n != try current.readAll(&b) or !std.mem.eql(u8, a[0..n], b[0..n])) return error.LinkedFileChanged;
                if (n < a.len) break;
            }
        }
        try update.after.finish();
    }

    fn restore(update: *FileUpdate) !void {
        if (update.before) |*backup| {
            backup.finish() catch |err| {
                std.log.warn("Cannot restore {s} ({s}). Original kept beside it as {s}", .{ update.path, @errorName(err), &backup.tmp_path_buf });
                backup.file_exists = false;
                return err;
            };
        } else try update.after.dir.deleteFile(update.after.dest_basename);
    }
};

test "a failed rename rollback retains the original beside the blocked destination" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = "test_rollback.json";
    const original = "original";
    try tmp.dir.writeFile(.{ .sub_path = path, .data = original });
    var update = try FileUpdate.json(tmp.dir, path, original, .{ .new = true }, 256);
    const backup = update.before.?.tmp_path_buf;
    {
        defer update.deinit();
        try update.publish();
        try tmp.dir.deleteFile(path);
        try tmp.dir.makeDir(path);
        if (update.restore()) return error.ExpectedRestoreFailure else |_| {}
    }
    var bytes: [32]u8 = undefined;
    try std.testing.expectEqualStrings(original, try tmp.dir.readFile(&backup, &bytes));
}

pub const Store = struct {
    root: ?std.fs.Dir,

    fn base(s: *const Store, create: bool) !std.fs.Dir {
        return storeRoot(s.root, create);
    }

    pub const Path = [std.fmt.count(map_files.path_format, .{ map_files.fixture_dir, "" }) + name_capacity]u8;

    pub fn relative(buffer: *Path, name: []const u8) ![]const u8 {
        if (name.len > name_capacity) return error.NoSpaceLeft;
        if (std.mem.indexOfAny(u8, name, "/\\") != null) return error.InvalidMapName;
        return std.fmt.bufPrint(buffer, map_files.path_format, .{ map_files.directoryFor(builtin.os.tag, name), name });
    }

    pub fn nameOf(s: *const Store, path: []const u8) ?[]const u8 {
        const name = std.fs.path.stem(path);
        var buffer: Path = undefined;
        const own = relative(&buffer, name) catch return null;
        var dir = s.base(false) catch return null;
        defer dir.close();
        var a: [std.fs.max_path_bytes]u8 = undefined;
        var b: [std.fs.max_path_bytes]u8 = undefined;
        const want = dir.realpath(own, &a) catch return null;
        const got = std.fs.cwd().realpath(path, &b) catch return null;
        return if (std.mem.eql(u8, want, got)) name else null;
    }

    pub fn load(s: *const Store, name: []const u8) !World {
        var buffer: Path = undefined;
        const path = try relative(&buffer, name);
        if (s.base(false)) |opened| {
            var dir = opened;
            defer dir.close();
            // Falling back on read errors would let the next save overwrite the disk map.
            if (readFile(dir, path)) |w| return w else |err| if (err != error.FileNotFound) return err;
        } else |err| if (err != error.FileNotFound) return err;
        return loadBundled(name);
    }

    pub fn contains(s: *const Store, name: []const u8) !bool {
        if (bundled(name) != null) return true;
        return s.containsFile(name);
    }

    pub fn containsFile(s: *const Store, name: []const u8) !bool {
        var buffer: Path = undefined;
        const path = try relative(&buffer, name);
        var dir = s.base(false) catch |err| switch (err) {
            error.FileNotFound => return false,
            else => return err,
        };
        defer dir.close();
        dir.access(path, .{}) catch |err| switch (err) {
            error.FileNotFound => return false,
            else => return err,
        };
        return true;
    }

    pub fn list(s: *const Store, allocator: std.mem.Allocator) ![][]const u8 {
        return s.listMatching(allocator, null, null);
    }

    pub fn listFolder(s: *const Store, allocator: std.mem.Allocator, tests: bool) ![][]const u8 {
        return s.listMatching(allocator, tests, null);
    }

    pub fn listDestinations(s: *const Store, allocator: std.mem.Allocator, include_tests: bool) ![][]const u8 {
        return s.listMatching(allocator, if (include_tests) null else false, validDestination);
    }

    fn listMatching(s: *const Store, allocator: std.mem.Allocator, tests: ?bool, comptime accept: ?fn ([]const u8) bool) ![][]const u8 {
        var names = std.ArrayList([]const u8).init(allocator);
        errdefer {
            for (names.items) |n| allocator.free(n);
            names.deinit();
        }
        for (shipping ++ fixtures) |map| {
            try names.ensureUnusedCapacity(1);
            names.appendAssumeCapacity(try allocator.dupe(u8, map.name));
        }
        if (s.base(false)) |opened| {
            var root = opened;
            defer root.close();
            try map_files.appendNames(root, allocator, &names, name_capacity, builtin.os.tag);
        } else |err| if (err != error.FileNotFound) return err;
        std.mem.sort([]const u8, names.items, builtin.os.tag, map_files.storedNameLess);
        var unique: usize = 0;
        for (names.items) |n| {
            if ((tests != null and map_files.isFixture(n) != tests.?) or
                (accept != null and !accept.?(n)) or
                (unique > 0 and map_files.sameName(names.items[unique - 1], n)))
            {
                allocator.free(n);
                continue;
            }
            names.items[unique] = n;
            unique += 1;
        }
        names.shrinkRetainingCapacity(unique);
        return names.toOwnedSlice();
    }

    pub fn save(s: *const Store, w: *const World, name: []const u8) !void {
        try s.write(w, name, .replace);
    }

    pub fn saveNew(s: *const Store, w: *const World, name: []const u8) !void {
        if (try s.contains(name)) return error.MapNameInUse;
        s.write(w, name, .create) catch |err| switch (err) {
            error.PathAlreadyExists => return error.MapNameInUse,
            else => return err,
        };
    }

    pub const DoorRename = struct { before: Name, after: Name };

    pub fn saveLinked(s: *const Store, w: *const World, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) !void {
        return s.saveLinkedWithSlots(w, source, renamed, doors, &.{});
    }

    pub fn saveLinkedWithSlots(s: *const Store, w: *const World, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename, slots: []FileUpdate) !void {
        const dest = renamed orelse source;
        const names = try s.list(gpa);
        defer map_files.freeNames(gpa, names);
        var dir = try s.base(true);
        defer dir.close();
        var source_buf: Path = undefined;
        const source_path = try relative(&source_buf, source);
        var dest_buf: Path = undefined;
        const dest_path = try relative(&dest_buf, dest);
        if (builtin.is_test and (!isTestMap(source_path) or !isTestMap(dest_path))) return error.TestsWriteOnlyTestMaps;
        if (renamed != null) {
            if (try s.contains(dest)) return error.MapNameInUse;
            dir.access(source_path, .{}) catch |err| switch (err) {
                error.FileNotFound => return error.MapFileMissing,
                else => return err,
            };
        }

        var updates: std.ArrayListUnmanaged(FileUpdate) = .{};
        defer {
            for (updates.items) |*update| update.deinit();
            updates.deinit(gpa);
        }
        for (names) |name| {
            if (map_files.sameName(name, source) or map_files.sameName(name, dest)) continue;
            var path_buf: Path = undefined;
            const path = try relative(&path_buf, name);
            try updates.ensureUnusedCapacity(gpa, 1);
            if (try LinkUpdate.stage(dir, path, name, source, renamed, doors)) |update| updates.appendAssumeCapacity(update);
        }

        var saved = try dir.atomicFile(dest_path, .{ .make_path = true });
        defer saved.deinit();
        try fillAtomic(&saved, w, World.write, max_bytes);
        if (renamed != null) finishFile(&saved, .create) catch |err| switch (err) {
            error.PathAlreadyExists => return error.MapNameInUse,
            else => return err,
        };
        const batches = [_][]FileUpdate{ updates.items, slots };
        var published = [_]usize{0} ** batches.len;
        const result = blk: {
            for (batches, &published) |batch, *done| for (batch) |*update| {
                update.publish() catch |err| break :blk err;
                done.* += 1;
            };
            break :blk if (renamed != null) dir.deleteFile(source_path) else saved.finish();
        };
        result catch |err| {
            var rollback_failed = false;
            var i: usize = batches.len;
            while (i > 0) {
                i -= 1;
                var undo = std.mem.reverseIterator(batches[i][0..published[i]]);
                while (undo.nextPtr()) |update| update.restore() catch {
                    rollback_failed = true;
                };
            }
            if (renamed != null and !rollback_failed) dir.deleteFile(dest_path) catch {
                rollback_failed = true;
            };
            return if (rollback_failed) error.LinkRollbackFailed else err;
        };
    }

    const LinkUpdate = struct {
        const destination_field = field_names.get(.destination) ++ "=";
        const target_field = field_names.get(.target_door) ++ "=";

        fn placementTokens(line: []const u8) ?std.mem.TokenIterator(u8, .any) {
            const record = (recordFields(line) catch return null) orelse return null;
            if (!std.mem.eql(u8, record.key, @tagName(Header.at))) return null;
            return std.mem.tokenizeAny(u8, record.value, spacing);
        }

        fn mayEdit(data: []const u8, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) bool {
            var lines = std.mem.splitScalar(u8, data, '\n');
            while (lines.next()) |line| {
                var tokens = placementTokens(line) orelse continue;
                const kind = lootTag(Kind, tokens.next() orelse continue) orelse continue;
                if (!kind.has(.destination)) continue;
                var destination: []const u8 = "";
                var target: []const u8 = "";
                while (tokens.next()) |token| {
                    if (std.mem.startsWith(u8, token, destination_field)) destination = token[destination_field.len..];
                    if (std.mem.startsWith(u8, token, target_field)) target = token[target_field.len..];
                }
                if (LinkEdit.resolve(destination, target, source, renamed, doors).needed()) return true;
            }
            return false;
        }

        const LinkEdit = struct {
            destination: ?[]const u8,
            target: ?[]const u8,

            fn needed(edit: LinkEdit) bool {
                return edit.destination != null or edit.target != null;
            }

            fn of(p: *const Placement, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) LinkEdit {
                if (!p.kind.has(.destination)) return .{ .destination = null, .target = null };
                return resolve(p.destination.constSlice(), p.target_door.constSlice(), source, renamed, doors);
            }

            fn resolve(destination: []const u8, target: []const u8, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) LinkEdit {
                if (!map_files.sameName(destination, source)) return .{ .destination = null, .target = null };
                for (doors) |*door| {
                    if (!sameLabel(target, door.before.constSlice())) continue;
                    return .{ .destination = if (door.after.len == 0) "" else renamed, .target = door.after.constSlice() };
                }
                return .{ .destination = renamed, .target = null };
            }

            fn write(edit: LinkEdit, line: []const u8, tokens: *std.mem.TokenIterator(u8, .any), out: anytype) !void {
                if (!edit.needed()) return out.writeAll(line);
                var written: usize = 0;
                while (tokens.next()) |token| {
                    const field, const edited = if (std.mem.startsWith(u8, token, destination_field))
                        .{ destination_field, edit.destination }
                    else if (std.mem.startsWith(u8, token, target_field))
                        .{ target_field, edit.target }
                    else
                        continue;
                    const value = edited orelse continue;
                    const start = @intFromPtr(token.ptr) - @intFromPtr(line.ptr);
                    try out.writeAll(line[written..start]);
                    if (value.len != 0) try out.print("{s}{s}", .{ field, value });
                    written = start + token.len;
                }
                try out.writeAll(line[written..]);
            }
        };

        const Rewrite = struct {
            data: []const u8,
            placements: []const Placement,
            source: []const u8,
            renamed: ?[]const u8,
            doors: []const DoorRename,

            fn write(r: Rewrite, out: anytype) !void {
                var next: usize = 0;
                var lines = std.mem.splitScalar(u8, r.data, '\n');
                while (lines.next()) |line| {
                    if (placementTokens(line)) |fields| {
                        var tokens = fields;
                        const edit = LinkEdit.of(&r.placements[next], r.source, r.renamed, r.doors);
                        try edit.write(line, &tokens, out);
                        next += 1;
                    } else try out.writeAll(line);
                    if (lines.index != null) try out.writeByte('\n');
                }
            }
        };

        fn stage(dir: std.fs.Dir, path: []const u8, name: []const u8, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) !?FileUpdate {
            const disk = dir.readFileAlloc(gpa, path, max_bytes) catch |err| switch (err) {
                error.FileNotFound => null,
                else => return err,
            };
            defer if (disk) |data| gpa.free(data);
            const data = disk orelse bundled(name) orelse return error.FileNotFound;
            if (!mayEdit(data, source, renamed, doors)) return null;
            var map = try parse(data);
            defer map.deinit();
            const changed = for (map.placements.items) |*p| {
                const edit = LinkEdit.of(p, source, renamed, doors);
                if (edit.needed()) break true;
            } else false;
            if (!changed) return null;
            if (builtin.is_test and !isTestMap(path)) return error.TestsWriteOnlyTestMaps;
            const rewrite = Rewrite{ .data = data, .placements = map.placements.items, .source = source, .renamed = renamed, .doors = doors };
            if (disk == null) try dir.makePath(std.fs.path.dirname(path).?);
            return try FileUpdate.stage(dir, path, disk, rewrite, Rewrite.write, max_bytes);
        }
    };

    fn write(s: *const Store, w: *const World, name: []const u8, publication: Publication) !void {
        var buffer: Path = undefined;
        const path = try relative(&buffer, name);
        var dir = try s.base(true);
        defer dir.close();
        try writeMap(w, dir, path, publication);
    }
};

test "Windows loads bundled cave names regardless of ASCII case" {
    if (builtin.os.tag != .windows) return error.SkipZigTest;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .root = tmp.dir };
    var upper: [default_cave.len]u8 = undefined;
    const name = std.ascii.upperString(&upper, default_cave);
    var loaded = try store.load(name);
    defer loaded.deinit();
    try std.testing.expectEqual(.cave, loaded.climate);
    try std.testing.expect(try store.contains(name));
}

test "listing maps reports an unusable worlds directory" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(.{ .sub_path = dir_name, .data = "" });
    const store = Store{ .root = tmp.dir };
    if (store.list(std.testing.allocator)) |names| {
        map_files.freeNames(std.testing.allocator, names);
        return error.ExpectedDirectoryError;
    } else |err| try std.testing.expect(err != error.FileNotFound);
}

test "a world round-trips every field through its text form" {
    var w = World{};
    defer w.deinit();
    w.setName(" Round Trip\t");
    try std.testing.expectEqualStrings("Round Trip", w.name.constSlice());
    w.floor_w = 40;
    w.floor_d = 32;
    w.start = .{ .x = 1.25, .z = -3.5, .yaw = 90 };
    _ = try w.add(.{ .kind = .tree, .x = -11.2, .z = 6.4, .yaw = 212, .scale = 1.04, .lean = 2.5, .lean_dir = 140, .seed = 88213, .lift = -0.05 });
    _ = try w.add(.{ .kind = .arch, .x = 9.8, .z = -2.8, .yaw = 37.5, .shape = .{ .w = 1.68, .d = 0.46, .top = 3.03, .missing = 4, .mirror = true }, .seed = 7 });
    _ = try w.add(.{ .kind = .pib, .x = -11.5, .z = 2, .yaw = 90 });
    _ = try w.add(.{ .kind = .gate, .x = 0, .z = -7.6, .seed = 3 });
    _ = try w.add(.{ .kind = .grass, .x = 0.1, .z = 0.2, .scale = 0.8 });
    _ = try w.add(.{ .kind = .cracked_fragment, .x = -2, .z = 1 });
    _ = try w.add(.{ .kind = .bush, .x = 2, .z = 3, .seed = 5, .style = .{ .tree = .{ .trunk_height = .short, .bough_height = .low } } });
    _ = try w.add(.{ .kind = .tree, .x = 3, .z = 4, .seed = 9, .style = .{ .tree = .{ .crown = .weeping, .leaf_shape = .lance } } });
    _ = try w.add(.{ .kind = .snag, .x = -3, .z = 4, .seed = 9, .style = .{ .snag = .{ .roots = .buttressed } } });
    _ = try w.add(.{ .kind = .flowers, .x = 2, .z = 1, .style = .{ .flowers = .{ .petal_shape = .notched, .bloom_size = .large } } });
    w.climate = .showers;
    w.skybox = .{ .mode = .cavern, .height = 9.25, .red = 125, .green = 67, .blue = 42, .stalactites = 0, .stars = 190, .clouds = 12 };
    const written = try w.text();
    defer gpa.free(written);
    try std.testing.expect(std.mem.indexOf(u8, written, "seed=9 crown=weeping leafShape=lance\n") != null);
    var back = try parse(written);
    defer back.deinit();
    try std.testing.expectEqualStrings(w.name.constSlice(), back.name.constSlice());
    try std.testing.expectEqual(w.climate, back.climate);
    try std.testing.expectEqual(w.skybox, back.skybox);
    try std.testing.expectEqual(w.floor_w, back.floor_w);
    try std.testing.expectEqual(w.floor_d, back.floor_d);
    try std.testing.expectEqual(w.start, back.start);
    try std.testing.expectEqual(w.placements.items.len, back.placements.items.len);
    for (w.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
}

test "an object's own look round-trips as part.trait keys and foreign parts or traits are load errors" {
    var w = World{};
    defer w.deinit();
    var tree = Placement{ .kind = .tree, .x = 1, .z = 2, .seed = 4 };
    tree.tailoring.at(.leaves).adopt(.{ .red = 0, .green = 0, .blue = 0 }, .{ .red = 120, .green = 0, .blue = 0, .pattern = .moss, .hue_low = 40, .metalness = 38, .shininess = 175 });
    var bloat = Placement{ .kind = .bloat, .x = -1, .z = 0 };
    bloat.tailoring.at(.bloat_eye).adopt(.{ .red = 0, .green = 0, .blue = 0 }, .{ .red = 0, .green = 9, .blue = 0 });
    _ = try w.add(tree);
    _ = try w.add(bloat);
    _ = try w.add(.{ .kind = .gate, .x = 0, .z = -7, .seed = 3 });
    const written = try w.text();
    defer gpa.free(written);
    try std.testing.expect(std.mem.indexOf(u8, written, " seed=4 leaves.pattern=moss leaves.red=120 leaves.hueLow=40 leaves.metalness=38 leaves.shininess=175\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "at: bloat -1 0 0 bloatEye.green=9\n") != null);
    var back = try parse(written);
    defer back.deinit();
    for (w.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
    try std.testing.expectError(error.UnknownField, parse("version: 3\nat: tree 0 0 0 1 stone.red=3\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 3\nat: tree 0 0 0 1 bark.shine=3\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 3\nat: ramp 0 0 0 w=2 d=1 moss.red=3\n"));
    try std.testing.expectError(error.UnknownOption, parse("version: 3\nat: tree 0 0 0 1 bark.pattern=plaid\n"));
    try std.testing.expectError(error.Overflow, parse("version: 3\nat: tree 0 0 0 1 bark.red=256\n"));
}

test "a chest saves its default item silently and an unknown item is a load error" {
    var w = World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .chest, .x = 1, .z = 2, .yaw = 30 });
    const written = try w.text();
    defer gpa.free(written);
    try std.testing.expect(std.mem.indexOf(u8, written, "at: chest 1 2 30\n") != null);
    var back = try parse(written);
    defer back.deinit();
    for (w.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
    var stocked = try parse("version: 4\nat: chest 0 0 0 item=sword\n");
    defer stocked.deinit();
    try std.testing.expect(stocked.placements.items[0].loot.eql(.one(.sword)));
    try std.testing.expectError(error.UnknownOption, parse("version: 4\nat: chest 0 0 0 item=flask\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 4\nat: tree 0 0 0 1 item=cracked_fragment\n"));
    try std.testing.expectError(error.ExtraValue, parse("version: 4\nat: chest 0 0 0 1\n"));
}

test "legacy map and favorite loot records write the new Fragment tags" {
    const p = try parsePlacementText("cracked_soul 0 0 item=cracked_soul*2,bow", 9);
    try std.testing.expectEqual(Kind.cracked_fragment, p.kind);
    try std.testing.expectEqual(@as(u8, 2), p.loot.count(.cracked_fragment));
    const text = try placementText(gpa, p);
    defer gpa.free(text);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, text, "cracked_fragment"));
    try std.testing.expect(p.same(try parsePlacementText(text, version)));
}

test "both loot placements round trip mixed items and arrow quantities" {
    var map = try parse("version: 6\nat: cracked_fragment 0 0 item=arrows*12,bow,cracked_fragment*2\nat: chest 1 0 item=sword,arrows\n");
    defer map.deinit();
    const ground = map.placements.items[0].loot;
    try std.testing.expectEqual(@as(u8, 12), ground.count(.arrows));
    try std.testing.expectEqual(@as(u8, 1), ground.count(.bow));
    try std.testing.expectEqual(@as(u8, 2), ground.count(.cracked_fragment));
    try std.testing.expectEqual(@as(u16, 2), map.placements.items[1].loot.total());
    const written = try map.text();
    defer gpa.free(written);
    var reopened = try parse(written);
    defer reopened.deinit();
    for (reopened.placements.items, map.placements.items) |a, b| try std.testing.expect(a.same(b));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 6\nat: chest 0 0 item=arrows*0\n"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 6\nat: chest 0 0 item=arrows,arrows\n"));
    try std.testing.expectError(error.Overflow, parse("version: 6\nat: chest 0 0 item=arrows*256\n"));
    try std.testing.expectError(error.MissingValue, parse("version: 6\nat: chest 0 0 item=arrows,\n"));
}

test "placed interactables round trip their Look overrides" {
    var map = try parse(
        "version: 8\n" ++
            "at: chest 0 0 chestWood.red=200 chestTrim.blue=180\n" ++
            "at: cracked_fragment 2 0 pickupGlow.red=192\n" ++
            "at: crystal 4 0 restCrystal.green=190 restGlow.blue=196\n" ++
            "at: iron_gate 6 0 gateIron.red=156\n" ++
            "at: vine_cave 8 0 caveStone.red=154 doorVines.green=162\n" ++
            "at: ladder 10 0 ladderWood.red=148\n",
    );
    defer map.deinit();
    const written = try map.text();
    defer gpa.free(written);
    var reopened = try parse(written);
    defer reopened.deinit();
    for (reopened.placements.items, map.placements.items) |after, before| {
        try std.testing.expect(!after.tailoring.empty());
        try std.testing.expect(after.same(before));
    }
}

test "legacy terrain stays at its world coordinates inside the expanded floor" {
    var w = try parse("version: 3\nground: 0 2 0*127\nwater: 64 _*64 1 _*63\ncover: 127 moss*127 dirt\n");
    defer w.deinit();
    const t = &w.terrain;
    try std.testing.expectEqual(@as(i8, 2), (&t.levels)[terrain.cellAt(-31.75, -31.75).?]);
    try std.testing.expectEqual(@as(i8, 1), (&t.water)[terrain.cellAt(0.25, 0.25).?]);
    try std.testing.expectEqual(terrain.Cover.dirt, (&t.cover)[terrain.cellAt(31.75, 31.75).?]);
    for ([_]f32{ -127.75, 127.75 }) |x| for ([_]f32{ -127.75, 127.75 }) |z| {
        const c = terrain.cellAt(x, z).?;
        try std.testing.expectEqual(@as(i8, 0), w.terrain.levels[c]);
        try std.testing.expectEqual(terrain.dry, w.terrain.water[c]);
        try std.testing.expectEqual(terrain.Cover.base, w.terrain.cover[c]);
    };
}

test "ground, water and cover rows round-trip as runs and malformed rows are load errors" {
    var w = World{};
    defer w.deinit();
    for (10..20) |i| w.terrain.levels[terrain.index(i, 5)] = 1;
    w.terrain.levels[terrain.index(0, terrain.side - 1)] = terrain.min_level;
    for (30..40) |i| w.terrain.water[terrain.index(i, 6)] = 0;
    for (40..44) |i| w.terrain.water[terrain.index(i, 6)] = terrain.WaterKind.murkwater.store(-2);
    w.terrain.water[terrain.index(44, 6)] = terrain.WaterKind.lava.store(-4);
    w.terrain.water[terrain.index(6, 7)] = terrain.WaterKind.lava.storeShallow();
    w.terrain.water[terrain.index(4, 7)] = terrain.WaterKind.clear.storeShallow();
    w.terrain.water[terrain.index(5, 7)] = terrain.WaterKind.murkwater.storeShallow();
    for (2..6) |i| w.terrain.cover[terrain.index(i, 7)] = .dark_dirt;
    w.terrain.cover[terrain.index(6, 7)] = .light_grass;
    for (std.enums.values(terrain.Cover), 0..) |cover, i| w.terrain.cover[terrain.index(i, 9)] = cover;
    for (std.enums.values(terrain.Border), 0..) |border, i| w.terrain.border[terrain.index(i, 9)] = border;
    _ = try w.add(.{ .kind = .ramp, .x = 2, .z = -3, .yaw = 90, .shape = .{ .w = 2.5, .d = 1 } });
    _ = try w.add(.{ .kind = .ladder, .x = 4.25, .z = 1.75, .yaw = 180 });
    const written = try w.text();
    defer gpa.free(written);
    try std.testing.expect(std.mem.indexOf(u8, written, "ground: 5 0*10 1*10 0*492\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "water: 6 _*30 0*10 murk/-2*4 lava/-4 _*467\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "water: 7 _*4 shallow murk-shallow lava-shallow _*505\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "cover: 7 moss*2 dark_dirt*4 light_grass moss*505\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "cover: 8") == null);
    var back = try parse(written);
    defer back.deinit();
    try std.testing.expect(std.meta.eql(w.terrain, back.terrain));
    for (w.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 6\nwater: 0 murk/5 _*511\n"));
    for ([_][]const u8{ "ground: 128 0*128", "ground: 0 9*128", "ground: 0 0*129", "water: 0 _*127 5" }) |line| {
        var text: [64]u8 = undefined;
        try std.testing.expectError(error.ValueOutOfRange, parse(try std.fmt.bufPrint(&text, "version: 2\n{s}\n", .{line})));
    }
    try std.testing.expectError(error.MissingValue, parse("version: 2\nground: 0 0*100\n"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 2\nat: ramp 0 0 0 w=0.5 d=1\n"));
    try std.testing.expectError(error.UnknownOption, parse("version: 3\ncover: 0 moss*127 unknown_cover\n"));
    try std.testing.expectError(error.MissingValue, parse("version: 3\ncover: 0 dirt*127\n"));
}

test "plank bridge wear and size round trip without a felling end" {
    var map = try parse(
        \\version: 9
        \\at: rope_bridge -2 0 17 w=48 d=0.85 ricketiness=100 seed=123 bridgeRope.red=154
        \\at: wood_bridge 3 2 90 w=2 d=6 ricketiness=38
    );
    defer map.deinit();
    const saved = try map.text();
    defer gpa.free(saved);
    var back = try parse(saved);
    defer back.deinit();
    try std.testing.expectEqualSlices(Placement, map.placements.items, back.placements.items);
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 9\nat: wood_bridge 0 0 w=5 d=2 ricketiness=101\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 9\nat: rope_bridge 0 0 w=5 d=2 fellFromFar=1\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 9\nat: snag_bridge 0 0 w=5 d=2 ricketiness=5\n"));
}

test "bridge span dimensions and felling end round-trip through a map" {
    var w = try loadBundled(bridge_fixture);
    defer w.deinit();
    var out = std.ArrayList(u8).init(std.testing.allocator);
    defer out.deinit();
    try w.write(out.writer());
    var back = try parse(out.items);
    defer back.deinit();
    try std.testing.expectEqualSlices(Placement, w.placements.items, back.placements.items);
    try std.testing.expect(back.placements.items[1].fell_from_far);
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: trunk_bridge 0 0 w=0 d=1\n"));
}

test "old Mother Lantern placements retain their burrow color without the rubble" {
    var map = try parse("version: 5\nat: mother_lantern 0 0 lanternSlabs.red=152 lanternHole.red=98\n");
    defer map.deinit();
    const saved = try map.text();
    defer gpa.free(saved);
    try std.testing.expect(std.mem.indexOf(u8, saved, "lanternSlabs") == null);
    try std.testing.expect(std.mem.indexOf(u8, saved, "lanternHole.red=98") != null);
}

test "bridge wood and rings round-trip while old trunk leaves stay compatible" {
    var map = try parse(
        \\version: 5
        \\at: trunk_bridge 0 0 w=5 d=1 bark.pattern=wood_grain heartwood.red=172 leaves.blue=81
        \\at: snag_bridge 0 4 w=5 d=1 wood.smoothness=73 heartwood.pattern=peat
    );
    defer map.deinit();
    const props = map.placements.items;
    try std.testing.expectEqual(wardrobe.Pattern.wood_grain, props[0].tailoring.of(.bark).values.pattern);
    try std.testing.expectEqual(@as(u8, 172), props[0].tailoring.of(.heartwood).values.red);
    try std.testing.expectEqual(@as(u8, 73), props[1].tailoring.of(.wood).values.smoothness);
    try std.testing.expectEqual(wardrobe.Pattern.peat, props[1].tailoring.of(.heartwood).values.pattern);
    const saved = try map.text();
    defer gpa.free(saved);
    var back = try parse(saved);
    defer back.deinit();
    try std.testing.expectEqualDeep(props, back.placements.items);
}

test "rocks save a round shape, and one that drops is round without it" {
    var map = try parse("version: 5\nat: boulder 1 0 round=1\nat: rock 3 0\nat: small_rocks 4 0 round=1\nat: boulder 6 0 locationName=Fall\n");
    defer map.deinit();
    const saved = try map.text();
    defer gpa.free(saved);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, saved, "round="));
    var back = try parse(saved);
    defer back.deinit();
    for (back.placements.items, [_]bool{ true, false, true, true }) |*p, round| try std.testing.expectEqual(round, p.isRound());
    try std.testing.expectError(error.UnknownField, parse("version: 5\nat: stump 1 0 round=1\n"));
}

test "a raised ladder saves its flag and only ladders accept it" {
    var map = try parse("version: 8\nat: ladder 1.25 0.25 90 raised=1\nat: ladder 4.25 0.25 90\n");
    defer map.deinit();
    const saved = try map.text();
    defer gpa.free(saved);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, saved, "raised="));
    var back = try parse(saved);
    defer back.deinit();
    for (back.placements.items, [_]bool{ true, false }) |p, raised| try std.testing.expectEqual(raised, p.raised);
    try std.testing.expectError(error.UnknownField, parse("version: 8\nat: ramp 1 0 w=2 d=1 raised=1\n"));
}

test "brittle saves on boulders only, within its limit" {
    var map = try parse("version: 5\nat: boulder 1 0 brittle=2\nat: boulder 3 0\n");
    defer map.deinit();
    const saved = try map.text();
    defer gpa.free(saved);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, saved, "brittle="));
    var back = try parse(saved);
    defer back.deinit();
    try std.testing.expectEqual(@as(u8, 2), back.placements.items[0].brittle);
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: boulder 1 0 brittle=3\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 5\nat: rock 1 0 brittle=1\n"));
}

test "legacy walls and piers load their unused missing count and save without it" {
    var map = try parse("version: 3\nat: wall 0 0 w=1 d=0.4 top=2 missing=2\nat: pier 1 0 w=1 d=0.4 top=2 missing=1\n");
    defer map.deinit();
    const saved = try map.text();
    defer gpa.free(saved);
    try std.testing.expect(std.mem.indexOf(u8, saved, "missing=") == null);
    var back = try parse(saved);
    defer back.deinit();
    try std.testing.expectEqualDeep(map.placements.items, back.placements.items);
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 3\nat: pier 0 0 w=1 d=0.4 top=2 missing=10\n"));
    try std.testing.expectError(error.InvalidCharacter, parse("version: 3\nat: wall 0 0 w=1 d=0.4 top=2 missing=x\n"));
}

test "unknown keys, kinds and fields are load errors and old versions are refused only when newer" {
    try std.testing.expectError(error.MissingVersion, parse("floor: 10 10\n"));
    try std.testing.expectError(error.UnsupportedVersion, parse("version: 99\n"));
    try std.testing.expectError(error.UnknownKey, parse("version: 1\nweather: rain\n"));
    try std.testing.expectError(error.UnknownKind, parse("version: 1\nat: dragon 0 0\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 1\nat: pib 0 0 0 missing=2\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 4\nat: wall 0 0 0 1 w=1 d=0.4 top=2 missing=2\n"));
    try std.testing.expectError(error.ExtraValue, parse("version: 1\nat: pib 0 0 0 1\n"));
    try std.testing.expectError(error.UnknownOption, parse("version: 2\nat: tree 0 0 0 1 crown=bushy\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 2\nat: snag 0 0 0 1 leafShape=oval\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 2\nat: grass 0 0 0 1 blade=broad\n"));
    try std.testing.expectError(error.FloorOutOfRange, parse("version: 1\nfloor: 257 10\n"));
    const oversized_tree = std.fmt.comptimePrint("at: tree 0 0 0 {d}", .{max_scale + 1});
    const oversized_arch = comptime std.fmt.comptimePrint("at: arch 0 0 0 1 w={d} d=0.5 top=3", .{limits(.arch, .w).?[1] + 1});
    for ([_][]const u8{ "start: nan 0", "start: 129 0", "at: pib 300000000 0", "at: tree 0 0 0 1 lean=31", oversized_tree, "at: brazier 0 0 0 1 lift=2", oversized_arch, "at: wall 0 0 inf 1 w=1 d=0.4 top=2", "at: tree 0 0 0 0", "at: arch 1 2", "at: wall 0 0 0 1 w=1.6 d=-0.4 top=2", "at: arch 0 0 0 1 w=1.7 d=0.5 top=3 missing=10" }) |line| {
        var text: [96]u8 = undefined;
        try std.testing.expectError(error.ValueOutOfRange, parse(try std.fmt.bufPrint(&text, "version: 1\n{s}\n", .{line})));
    }
    var w = try parse("version: 1\nat: arch 1 2 w=1.7 d=0.5 top=3\n");
    defer w.deinit();
    try std.testing.expectEqual(@as(f32, 0), w.placements.items[0].yaw);
    try std.testing.expectEqual(@as(f32, 1), w.placements.items[0].scale);
}

test "style keys never shadow a field's key" {
    inline for (std.meta.fields(gen.Style)) |model| inline for (std.meta.fields(model.type)) |row| {
        for (field_names.values) |name| try std.testing.expect(!std.mem.eql(u8, name, comptime styleKey(row.name)));
    };
}

test "a clamped placement is one a load accepts" {
    for (std.enums.values(Kind)) |kind| for ([_]f32{ -1e6, 1e6 }) |extreme| {
        var p = Placement{ .kind = kind, .x = 0, .z = 0, .yaw = extreme, .lean = extreme, .lean_dir = extreme, .scale = extreme, .lift = extreme, .shape = .{ .w = extreme, .d = extreme, .top = extreme, .missing = std.math.maxInt(u8) } };
        try std.testing.expect(!accepted(p));
        clampFields(&p);
        try std.testing.expect(accepted(p));
    };
}

test "automatic sky follows climate and invalid ceiling data is refused" {
    const auto = Skybox{};
    try std.testing.expect(auto.covered(true) and !auto.covered(false));
    try std.testing.expect(!(Skybox{ .mode = .open_sky }).covered(true));
    try std.testing.expect((Skybox{ .mode = .cavern }).covered(false));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 9\nskybox: cavern height=1"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 9\nskybox: auto stars=nan"));
    try std.testing.expectError(error.UnknownField, parse("version: 9\nskybox: auto sun=10"));
}

test "every bundled map parses" {
    for (shipping ++ fixtures) |map| {
        var w = try parse(map.text);
        w.deinit();
    }
    try std.testing.expect(bundled(fixture_map) != null);
}

test "tests refuse to write a shipping map" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var w = World{};
    try std.testing.expectError(error.TestsWriteOnlyTestMaps, writeFile(&w, tmp.dir, std.fmt.comptimePrint(map_files.path_format, .{ dir_name, "meadow" })));
    const empty = std.fmt.comptimePrint(map_files.path_format, .{ map_files.fixture_dir, map_files.fixture_prefix ++ "empty" });
    try writeFile(&w, tmp.dir, empty);
    var back = try readFile(tmp.dir, empty);
    back.deinit();
}
