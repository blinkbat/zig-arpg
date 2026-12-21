const std = @import("std");
const rl = @import("raylib");
const arena_props = @import("arena_props.zig");
const calc = @import("calc.zig");
const nav = @import("arena_navigation.zig");
pub const visibility = @import("arena_sight.zig");
pub const masonry = @import("masonry.zig");
pub const terrain = @import("terrain.zig");
const world = @import("world.zig");
const script = @import("script.zig");
const buckets = @import("arena_buckets.zig");
const arena_bits = @import("arena_bits.zig");
const wood = @import("trunks.zig");
const foes = @import("foe_kind.zig");
const wardrobe = @import("wardrobe.zig");
const cave = @import("cave.zig");
pub const bridge = @import("bridge.zig");

pub const floor_y = arena_props.floor_y;
pub const pillar_x = arena_props.pillar_x;
pub const pillar_width = arena_props.pillar_width;
pub const pillar_depth = arena_props.pillar_depth;
pub const lintel_y = arena_props.lintel_y;
pub const lintel_size = arena_props.lintel_size;
pub const brazier_y = arena_props.brazier_y;
pub const brazier_radius = arena_props.brazier_radius;
pub const brazier_base_radius = arena_props.brazier_base_radius;
pub const brazier_sides = arena_props.brazier_sides;
pub const brazier_lip_y = arena_props.brazier_lip_y;
pub const Spawn = arena_props.Spawn;
pub const FireflyGroup = arena_props.FireflyGroup;
pub const facingOf = arena_props.facingOf;
pub const spawnSlotsNeeded = arena_props.spawnSlotsNeeded;
pub const Gate = arena_props.Gate;
pub const FireKind = arena_props.FireKind;
pub const Brazier = arena_props.Brazier;
pub const Stance = arena_props.Stance;
const Ruin = arena_props.Ruin;
pub const Pickup = arena_props.Pickup;
pub const Chest = arena_props.Chest;
pub const Crystal = arena_props.Crystal;
pub const crystalOf = arena_props.crystalOf;
pub const DropBoulder = arena_props.DropBoulder;
pub const propOf = arena_props.propOf;
pub const chestOf = arena_props.chestOf;
pub const siteOf = arena_props.siteOf;
pub const treeOf = arena_props.treeOf;
pub const seatedTree = arena_props.seatedTree;
pub const foeKind = arena_props.foeKind;
pub const standing = arena_props.standing;
pub const footOf = arena_props.footOf;
pub const spawnOf = arena_props.spawnOf;
pub const fitted = arena_props.fitted;
pub const gateOf = arena_props.gateOf;
pub const brazierOf = arena_props.brazierOf;
const belowGround = arena_props.belowGround;
const V = rl.Vector3;
const v = V.init;
const ease = calc.ease;
const distSquaredXZ = calc.distSquaredXZ;
const distXZ = calc.distXZ;
const lengthXZ = calc.lengthXZ;
const closestPointXZ = calc.closestPointXZ;
const Routes = nav.Routes;
const clearWalkIn = nav.clearWalkIn;
pub const Pursuit = nav.Pursuit;
pub const SightBlocks = visibility.SightBlocks;
pub const Coverage = visibility.Coverage;
pub const actor_radius = terrain.actor_radius;
pub const touch_eps = terrain.touch_eps;
pub const body_clearance = terrain.body_clearance;

pub const max_gates = 256;
pub const max_braziers = 512;
const min_bucketed_braziers = 24;
pub const max_drawn_gates = PlacementCap.gates.drawn();
pub const max_drawn_braziers = PlacementCap.braziers.drawn();
pub const max_ruins = 512;
pub const max_props = 1024;
const max_caves = 256;
pub const max_bridges = 256;
const max_locations = 256;
const wreck = @import("wreck.zig");
pub const max_blocks = max_gates * Gate.pillar_count + max_ruins * masonry.max_stones + max_chests + max_crystals + max_props * (1 + wreck.bow_blocks);
pub const max_sight_blocks = max_blocks + max_gates * (Gate.stone_count - Gate.pillar_count);
pub const max_trees = 8192;
pub const max_birds = 512;
pub const max_rats = 512;
pub const max_schools = 512;
pub const max_firefly_groups = 512;
pub const max_spawns = foes.slots / 2;
pub const max_chests = 256;
pub const max_crystals = 128;
pub const max_items = 512;
pub const BridgeFalls = std.BoundedArray(?f32, PlacementCap.limit(.bridges));
pub const GateLifts = std.BoundedArray(?f32, max_gates);
pub const BoulderStates = std.BoundedArray(arena_props.BoulderState, max_props);
pub const LadderDrop = struct { id: u32, drop: f32 };
pub const LadderDrops = std.BoundedArray(LadderDrop, terrain.max_ladders);
pub const LayoutProgress = struct {
    bridges: BridgeFalls = .{},
    gates: GateLifts = .{},
    fog_doors: [max_gates]?Gate.Mist = @splat(null),
    boulders: BoulderStates = .{},
    ladders: LadderDrops = .{},
};
pub const OccupiedLadders = std.StaticBitSet(terrain.max_ladders);
pub const CutState = enum { sync, current };

pub const PlacementCap = enum {
    gates,
    braziers,
    ruins,
    trees,
    spawns,
    ramps,
    ladders,
    birds,
    schools,
    rats,
    items,
    chests,
    crystals,
    props,
    caves,
    bridges,
    locations,
    fireflies,

    pub fn of(kind: world.Kind) ?PlacementCap {
        return switch (kind) {
            inline else => |k| comptime switch (k.group()) {
                .ruin => .ruins,
                .trunk => .trees,
                .foe => .spawns,
                .tuft, .decor => null,
                .item => .items,
                .container => .chests,
                .shrine => .crystals,
                .cliff => .caves,
                .bridge => .bridges,
                .location => .locations,
                .prop => .props,
                .fixture, .landform, .wildlife => switch (k.base()) {
                    .gate => .gates,
                    .brazier => .braziers,
                    .ramp => .ramps,
                    .ladder => .ladders,
                    .fish => .schools,
                    .rat => .rats,
                    .bird => .birds,
                    .fireflies => .fireflies,
                    else => @compileError("No placement cap for " ++ @tagName(k)),
                },
            },
        };
    }

    pub fn limit(cap: PlacementCap) usize {
        return switch (cap) {
            .gates => max_gates,
            .braziers => max_braziers,
            .ruins => max_ruins,
            .trees => max_trees,
            .spawns => max_spawns,
            .birds => max_birds,
            .rats => max_rats,
            .schools => max_schools,
            .fireflies => max_firefly_groups,
            .items => max_items,
            .chests => max_chests,
            .crystals => max_crystals,
            .props => max_props,
            .ramps => terrain.max_ramps,
            .ladders => terrain.max_ladders,
            .caves => max_caves,
            .bridges => max_bridges,
            .locations => max_locations,
        };
    }

    // The editor's placement ghost draws beside a full map.
    pub fn drawn(cap: PlacementCap) usize {
        return cap.limit() + 1;
    }
};

pub const PlacementCensus = struct {
    counts: std.EnumArray(PlacementCap, usize) = .initFill(0),
    bodies: usize = 0,

    pub fn of(map: *const world.World) PlacementCensus {
        var c = PlacementCensus{};
        for (map.placements.items) |*p| c.add(p.kind);
        return c;
    }

    pub fn add(c: *PlacementCensus, kind: world.Kind) void {
        const cap = PlacementCap.of(kind) orelse return;
        c.counts.getPtr(cap).* += 1;
        if (foeKind(kind)) |foe| c.bodies += foe.slotsNeeded();
    }

    pub fn full(c: *const PlacementCensus, kind: world.Kind) bool {
        const cap = PlacementCap.of(kind) orelse return false;
        const bodies = if (foeKind(kind)) |foe| c.bodies + foe.slotsNeeded() else 0;
        return c.counts.get(cap) + 1 > cap.limit() or bodies > foes.slots;
    }
};

pub const Block = masonry.Block;
pub const StoneGeometry = struct {
    opaque_blocks: []const Block,
    landed: []const Block,
    lintels: std.BoundedArray(Block, max_gates) = .{},

    pub fn groups(geometry: *const StoneGeometry) [3][]const Block {
        return .{ geometry.opaque_blocks, geometry.landed, geometry.lintels.constSlice() };
    }

    fn eql(a: *const StoneGeometry, b: *const StoneGeometry) bool {
        for (a.groups(), b.groups()) |left, right| if (!calc.sameItems(Block, left, right)) return false;
        return true;
    }
};
pub const Site = masonry.Site;
pub const Tree = wood.Tree;
pub const FoeKind = foes.Kind;

test "a reset layout holds only its defaults" {
    const scene = try testArena();
    defer scene.destroy();
    const layout = scene.loaded_layout;
    try std.testing.expect(layout.blocks.len != 0 and layout.trees.len != 0 and layout.tree_cells.built);
    layout.reset();
    inline for (std.meta.fields(Layout)) |field| {
        const slot = &@field(layout, field.name);
        if (comptime @typeInfo(field.type) == .@"struct" and @hasDecl(field.type, "clear")) {
            if (comptime @hasField(field.type, "len")) try std.testing.expectEqual(0, slot.len) else try std.testing.expect(!slot.built);
        } else try std.testing.expect(std.meta.eql(slot.*, field.defaultValue().?));
    }
}

test "location boulders fall once and close movement and strikes at touchdown" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = world.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = 2, .z = 0, .location_name = world.boundedName("Collapse") });
    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    const version_before = area.version();
    const before = v(0, 0, 0);
    const after = v(4, 0, 0);
    const strike = v(0, floor_y + 0.5, 0);
    try std.testing.expect(area.clearStrike(strike, strike.add(after)));
    _ = area.advanceBoulders(before, DropBoulder.fall_time);
    try std.testing.expectEqual(DropBoulder.height, area.dropBoulders()[0].lift());
    _ = area.advanceBoulders(after, DropBoulder.fall_time / 2);
    try std.testing.expectApproxEqAbs(0.75 * DropBoulder.height, area.dropBoulders()[0].lift(), touch_eps);
    try std.testing.expect(nav.clearWalkIn(area.loaded_layout, before, after));
    try std.testing.expectEqual(version_before, area.version());
    _ = area.advanceBoulders(v(2, 0, 0), DropBoulder.fall_time);
    try std.testing.expectEqual(@as(usize, 0), area.landedBoulderBlocks().len);
    try std.testing.expect((area.advanceBoulders(after, DropBoulder.fall_time / 2)).isSet(0));
    try std.testing.expectEqual(@as(f32, 0), area.dropBoulders()[0].lift());
    try std.testing.expect(!nav.clearWalkIn(area.loaded_layout, before, after));
    try std.testing.expect(!area.clearStrike(strike, strike.add(after)));
    try std.testing.expect(!(area.advanceBoulders(after, DropBoulder.fall_time)).isSet(0));
    area.resetBoulders();
    try std.testing.expect(nav.clearWalkIn(area.loaded_layout, before, after));
}

test "solid boulder landings rebuild waypoints only when pursuit needs a detour" {
    var map = world.World{};
    defer map.deinit();
    const name = world.boundedName("collapse");
    const group = try map.add(.{ .kind = .location, .x = 0, .z = 4, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0, .location_name = name });
    _ = try map.add(.{ .kind = .boulder, .x = 3, .z = 0, .lift = -1, .scale = 0.2, .location_name = name });
    _ = try map.add(.{ .kind = .pib, .x = 8, .z = 8 });
    const area = try Arena.create();
    defer area.destroy();
    try area.load(&map);
    try std.testing.expect(area.startBoulders(group));
    const before = area.version();

    const buried = area.advanceBoulders(v(0, 0, 0), DropBoulder.fall_time);
    try std.testing.expect(buried.isSet(1) and !buried.isSet(0));
    try std.testing.expectEqual(before, area.version());
    try std.testing.expect(!area.navigation.routes_dirty);

    try std.testing.expect(area.advanceBoulders(null, DropBoulder.fall_time).isSet(0));
    try std.testing.expectEqual(before + 1, area.version());
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    const direct = v(4, 0, 4);
    try std.testing.expectEqual(direct, area.pursuitTarget(v(-4, 0, 4), direct, false, null));
    try std.testing.expect(area.navigation.routes_dirty);
    try std.testing.expectEqual(@as(usize, 0), area.navigation.routes.points.len);

    const blocked = v(4, 0, 0);
    try std.testing.expect(!std.meta.eql(blocked, area.pursuitTarget(v(-4, 0, 0), blocked, false, null)));
    try std.testing.expect(!area.navigation.routes_dirty);
    try std.testing.expect(area.navigation.routes.points.len > 0);
}

test "restoring boulder falls seats the start against landed collision" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = world.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0, .location_name = world.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = 2, .z = 0, .lift = -1, .scale = 0.2, .location_name = world.boundedName("collapse") });
    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    const original = area.heroStart();
    _ = area.advanceBoulders(v(4, 0, 0), DropBoulder.fall_time);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expectEqual(@as(f32, 0), area.dropBoulders()[1].lift());
    const progress = area.layoutProgress();
    _ = try area.loadPlayablePrepared(&map, .{ .progress = &progress }, {}, struct {
        fn run(_: void, _: *const wardrobe.Cuts, _: *const terrain.Ground) !void {}
    }.run);
    try std.testing.expect(!std.meta.eql(original, area.heroStart()));
    try std.testing.expect(area.fitsAt(area.heroStart(), actor_radius));
}

test "only an enabled collapse rule overrides a boulder's location trigger" {
    const scripting = @import("script.zig");
    var map = world.World{};
    defer map.deinit();
    const name = world.boundedName("collapse");
    _ = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    _ = try map.add(.{ .kind = .boulder, .x = 2, .z = 0, .location_name = name });
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.location = try scripting.LocationName.fromSlice(name.constSlice());
    rule.actions.values.appendAssumeCapacity(.{ .kind = .collapse_boulders });

    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    try std.testing.expect(!area.advanceBoulders(v(4, 0, 0), DropBoulder.fall_time).isSet(0));
    const flag = try map.script.addFlag();
    rule.conditions.values.appendAssumeCapacity(.{ .kind = .flag_on, .target = flag });
    rule.conditions.values.appendAssumeCapacity(.{ .kind = .flag_off, .target = flag });
    try area.loadPlayable(&map, null);
    try std.testing.expect(area.advanceBoulders(v(4, 0, 0), DropBoulder.fall_time).isSet(0));
    rule.conditions.values.len = 0;
    rule.enabled = false;
    try area.loadPlayable(&map, null);
    try std.testing.expect(area.advanceBoulders(v(4, 0, 0), DropBoulder.fall_time).isSet(0));
}

pub const LocationLight = struct {
    pos: V,
    half_w: f32,
    half_d: f32,
    path: world.area_map.Path,
    tint: u24,
    strength: f32,
    fade: f32,
    roundness: f32,
    night: bool,
    extends_sight: bool,

    pub fn sightAt(light: *const LocationLight, at: V, night_weight: f32) f32 {
        if (!light.extends_sight) return 0;
        const weight = if (light.night) night_weight else 1;
        if (weight == 0) return 0;
        const x = (at.x - light.pos.x) / light.half_w;
        const z = (at.z - light.pos.z) / light.half_d;
        const box = @max(@abs(x), @abs(z));
        if (box >= 1) return 0;
        const edge = if (light.path.len == 0) box else 1 - world.area_map.Polygon.interiorDepth(light.path.constSlice(), .{ x, z });
        const radius = std.math.lerp(edge, @max(edge, @sqrt(x * x + z * z)), light.roundness);
        return weight * (1 - calc.ease(radius, 1 - light.fade, 1));
    }

    pub fn of(p: world.Placement) ?LocationLight {
        if (p.light == 0) return null;
        return .{
            .pos = v(p.x, p.lift, p.z),
            .half_w = p.shape.w / 2,
            .half_d = p.shape.d / 2,
            .path = p.path,
            .tint = world.light_tints[p.light_tint].rgb,
            .strength = @as(f32, @floatFromInt(p.light)) / 100,
            .fade = @as(f32, @floatFromInt(@max(1, p.light_fade))) / 100,
            .roundness = @as(f32, @floatFromInt(p.light_round)) / 100,
            .night = p.light_night != 0,
            .extends_sight = p.light_sight != 0,
        };
    }
};

pub const Layout = struct {
    showers: bool = false,
    underground: bool = false,
    skybox: world.Skybox = .{},
    caves: std.BoundedArray(cave.Site, PlacementCap.limit(.caves)) = .{},
    floor: world.Floor = .of(world.default_floor, world.default_floor),
    start: V = v(0, 0, 0),
    start_yaw: f32 = 0,
    gates: std.BoundedArray(Gate, PlacementCap.limit(.gates)) = .{},
    items: std.BoundedArray(Pickup, PlacementCap.limit(.items)) = .{},
    chests: std.BoundedArray(Chest, PlacementCap.limit(.chests)) = .{},
    crystals: std.BoundedArray(Crystal, PlacementCap.limit(.crystals)) = .{},
    birds: std.BoundedArray(world.Placement, PlacementCap.limit(.birds)) = .{},
    rats: std.BoundedArray(world.Placement, PlacementCap.limit(.rats)) = .{},
    schools: std.BoundedArray(world.Placement, PlacementCap.limit(.schools)) = .{},
    fireflies: std.BoundedArray(FireflyGroup, PlacementCap.limit(.fireflies)) = .{},
    location_lights: std.BoundedArray(LocationLight, PlacementCap.limit(.locations)) = .{},
    weather_zones: std.BoundedArray(struct { region: world.Region, day: world.LocalWeather, night: world.LocalWeather }, PlacementCap.limit(.locations)) = .{},
    braziers: std.BoundedArray(Brazier, PlacementCap.limit(.braziers)) = .{},
    ruins: std.BoundedArray(Ruin, PlacementCap.limit(.ruins)) = .{},
    uneven_ruins: std.StaticBitSet(max_ruins) = .initEmpty(),
    blocks: std.BoundedArray(Block, max_blocks) = .{},
    uneven_ruin_blocks: std.StaticBitSet(max_blocks) = .initEmpty(),
    trees: std.BoundedArray(Tree, PlacementCap.limit(.trees)) = .{},
    buried_trunks: std.StaticBitSet(max_trees) = .initEmpty(),
    spawns: std.BoundedArray(Spawn, PlacementCap.limit(.spawns)) = .{},
    props: std.BoundedArray(arena_props.Prop, PlacementCap.limit(.props)) = .{},
    drop_boulders: std.BoundedArray(DropBoulder, max_props) = .{},
    static_props: usize = 0,
    static_blocks: usize = 0,
    bridges: std.BoundedArray(bridge.Span, PlacementCap.limit(.bridges)) = .{},
    cuts: wardrobe.Cuts = .{},
    solids_front: f32 = -std.math.inf(f32),
    lowest_sight_block: f32 = std.math.inf(f32),
    // Later blocks stop bodies and blades but leave sight clear.
    opaque_blocks: usize = 0,
    first_solid_box: usize = 0,
    block_cells: buckets.Buckets(max_blocks) = .{},
    tree_cells: buckets.Buckets(max_trees) = .{},
    brazier_cells: buckets.Buckets(max_braziers) = .{},
    ruin_cells: buckets.Buckets(max_ruins) = .{},

    // A struct literal copies megabytes of unused capacity per editor refresh.
    fn reset(c: *Layout) void {
        inline for (std.meta.fields(Layout)) |field| {
            const slot = &@field(c, field.name);
            if (comptime @typeInfo(field.type) == .@"struct" and @hasDecl(field.type, "clear")) slot.clear() else slot.* = field.defaultValue().?;
        }
    }

    fn opaqueBlocks(c: *const Layout) []const Block {
        return c.blocks.constSlice()[0..c.opaque_blocks];
    }

    fn landedBoulderBlocks(c: *const Layout) []const Block {
        return c.blocks.constSlice()[c.static_blocks..];
    }

    fn stoneGeometry(c: *const Layout) StoneGeometry {
        var geometry = StoneGeometry{ .opaque_blocks = c.opaqueBlocks(), .landed = c.landedBoulderBlocks() };
        for (c.gates.constSlice()) |gate| if (gate.lintel()) |box| geometry.lintels.appendAssumeCapacity(box);
        return geometry;
    }

    fn sameStoneGeometry(a: *const Layout, b: *const Layout) bool {
        return a.stoneGeometry().eql(&b.stoneGeometry());
    }

    fn indexScenery(c: *Layout) void {
        c.tree_cells.build(c.trees.constSlice(), treeRect);
        if (c.braziers.len >= min_bucketed_braziers) c.brazier_cells.build(c.braziers.constSlice(), brazierRect);
        if (c.ruins.len != 0) c.ruin_cells.build(c.ruins.constSlice(), ruinRect);
    }

    fn syncBoulders(c: *Layout) void {
        c.props.len = c.static_props;
        c.blocks.len = c.static_blocks;
        for (c.drop_boulders.constSlice()) |*b| {
            if (!b.solid or !b.stands()) continue;
            const prop = b.prop;
            c.props.appendAssumeCapacity(prop);
            c.blocks.appendAssumeCapacity(prop.box);
            c.lowest_sight_block = @min(c.lowest_sight_block, prop.box.bottom);
            c.solids_front = @max(c.solids_front, prop.box.z + prop.box.extentZ());
        }
        c.block_cells.build(c.blocks.constSlice(), blockRect);
    }

    fn restoreBridgeFalls(c: *Layout, falls: []const ?f32) bool {
        var changed = false;
        for (c.bridges.slice(), 0..) |*span, i| {
            if (span.planks != null) {
                span.planks.?.flex = 0;
                span.planks.?.velocity = 0;
                continue;
            }
            const was_landed = span.landed();
            span.fall = if (span.usable and i < falls.len) falls[i] else null;
            span.rebound = 0;
            changed = changed or was_landed != span.landed();
        }
        return changed;
    }

    fn restoreGateLifts(c: *Layout, lifts: []const ?f32) void {
        for (c.gates.slice(), 0..) |*gate, i| {
            gate.lift = if (gate.iron and i < lifts.len) lifts[i] else null;
        }
    }

    fn nearIn(cells: anytype, count: usize, a: V, b: V, pad: f32) buckets.Near {
        const bounds = buckets.Rect.spanning(a, b);
        return cells.near(bounds.x0, bounds.z0, bounds.x1, bounds.z1, pad, count);
    }

    pub fn blocksNear(c: *const Layout, a: V, b: V, pad: f32) buckets.Near {
        return nearIn(&c.block_cells, c.blocks.len, a, b, pad);
    }

    pub fn anyBlockNear(c: *const Layout, a: V, b: V, pad: f32, context: anytype, comptime hit: fn (@TypeOf(context), usize) bool) bool {
        return c.block_cells.anyNear(.spanning(a, b), pad, c.blocks.len, context, hit);
    }

    pub fn treesNear(c: *const Layout, a: V, b: V, pad: f32) buckets.Near {
        return nearIn(&c.tree_cells, c.trees.len, a, b, pad);
    }

    fn braziersNear(c: *const Layout, p: V, pad: f32) buckets.Near {
        return nearIn(&c.brazier_cells, c.braziers.len, p, p, pad);
    }

    pub fn ruinsNear(c: *const Layout, a: V, b: V, pad: f32) buckets.Near {
        return nearIn(&c.ruin_cells, c.ruins.len, a, b, pad);
    }

    fn recordTrunkBurial(c: *Layout, i: usize, box: Block, ground: *const terrain.Ground) void {
        c.buried_trunks.setValue(i, belowGround(box, ground));
    }

    fn blockRect(box: Block) buckets.Rect {
        return .around(box.x, box.z, box.extentX(), box.extentZ());
    }

    fn treeRect(t: Tree) buckets.Rect {
        const r = t.footRadius();
        return .around(t.x, t.z, r, r);
    }

    fn brazierRect(b: Brazier) buckets.Rect {
        const body = buckets.Rect.around(b.contact.x, b.contact.z, b.radius, b.radius);
        return .{
            .x0 = @min(body.x0, b.strike_bounds.x0),
            .x1 = @max(body.x1, b.strike_bounds.x1),
            .z0 = @min(body.z0, b.strike_bounds.z0),
            .z1 = @max(body.z1, b.strike_bounds.z1),
        };
    }

    fn ruinRect(ruin: Ruin) buckets.Rect {
        return blockRect(ruin.bounds);
    }

    pub fn walkable(c: *const Layout) world.Floor {
        return terrain.walkableOf(c.floor);
    }
};

fn limbBox(t: Tree, profile: *const wood.Limb) Block {
    var box = Block{ .x = t.x, .z = t.z, .w = 0, .d = 0, .top = floor_y + t.lift };
    for (profile.nodes[0..profile.len]) |node| {
        box.top = @max(box.top, node.p.y + t.lift + node.r);
        box.w = @max(box.w, @abs(node.p.x - t.x) + node.r);
        box.d = @max(box.d, @abs(node.p.z - t.z) + node.r);
    }
    return box;
}

fn contains(a: Block, b: Block) bool {
    return @abs(a.x - b.x) + b.w <= a.w + touch_eps and @abs(a.z - b.z) + b.d <= a.d + touch_eps;
}

pub fn addFabric(list: anytype, fabric: *const masonry.Fabric, lift: f32) !void {
    const bottom, const top = bodyBand(0, lift);
    try addFabricSection(list, fabric, bottom, top);
}

const bodyBand = masonry.bodyBand;

const RuinSection = union(enum) { walking: *const terrain.Ground, eye: f32 };

fn ruinWalkingBand(ruin: *const Ruin, ground: *const terrain.Ground) [2]f32 {
    const box = ruin.bounds;
    const seat = ruin.seat;
    var low = seat;
    if (!ground.flat) {
        const floor = ground.floor();
        const window = terrain.Window.around(box.x, box.z, box.extentX(), box.extentZ());
        var cells = window.clip(terrain.Window.floor(floor.hx, floor.hz)).cells();
        while (cells.next()) |c| low = @min(low, ground.cells[c].low());
    }
    return .{ bodyBand(low, 0)[0], bodyBand(seat, 0)[1] };
}

fn groundVariesBeside(ruin: *const Ruin, ground: *const terrain.Ground) bool {
    if (ground.flat) return false;
    const box = ruin.bounds;
    const window = terrain.Window.around(box.x, box.z, box.extentX() + actor_radius, box.extentZ() + actor_radius);
    var cells = window.clip(terrain.Window.floor(ground.hx, ground.hz)).cells();
    while (cells.next()) |c| {
        if (ground.cells[c].low() < ruin.seat or ground.cells[c].upperBound() > ruin.seat) return true;
    }
    return false;
}

fn bridgePassesBeside(ruin: *const Ruin, spans: []const bridge.Span) bool {
    const box = ruin.bounds;
    for (spans) |span| {
        if (!span.usable) continue;
        if (segmentNearBox(span.root, span.tip, box, actor_radius + span.half_width)) return true;
    }
    return false;
}

fn addRuinBlocks(list: anytype, ruin: *const Ruin, section: RuinSection) !void {
    const first = list.len;
    const band: [2]f32 = switch (section) {
        .walking => |ground| ruinWalkingBand(ruin, ground),
        .eye => |eye| .{ eye, eye },
    };
    if (ruin.site.lean.angle != 0) {
        for (ruin.posed[0..ruin.fabric.count]) |*prism| {
            const box = prism.band(band[0], band[1]) orelse continue;
            list.append(box) catch return error.TooManyBlocks;
        }
        return;
    }
    try addFabricSection(list, &ruin.fabric, band[0] - ruin.site.lift, band[1] - ruin.site.lift);
    for (list.slice()[first..]) |*box| {
        box.top += ruin.site.lift;
        box.bottom += ruin.site.lift;
    }
}

fn addFabricSection(list: anytype, fabric: *const masonry.Fabric, bottom: f32, ceiling: f32) !void {
    const result = list.unusedCapacitySlice();
    var n: usize = 0;
    for (fabric.stones[0..fabric.count]) |stone| {
        var foot = stone.localBand(bottom, ceiling) orelse continue;
        var i: usize = 0;
        while (i < n) {
            const other = result[i];
            if (contains(other, foot)) {
                result[i].top = @max(other.top, foot.top);
                break;
            }
            const join_x = other.z == foot.z and other.d == foot.d and @abs(other.x - foot.x) <= other.w + foot.w + touch_eps;
            const join_z = other.x == foot.x and other.w == foot.w and @abs(other.z - foot.z) <= other.d + foot.d + touch_eps;
            if (join_x or join_z) {
                const x0 = @min(other.x - other.w, foot.x - foot.w);
                const x1 = @max(other.x + other.w, foot.x + foot.w);
                const z0 = @min(other.z - other.d, foot.z - foot.d);
                const z1 = @max(other.z + other.d, foot.z + foot.d);
                foot = .{ .x = (x0 + x1) / 2, .z = (z0 + z1) / 2, .w = (x1 - x0) / 2, .d = (z1 - z0) / 2, .top = @max(other.top, foot.top) };
            } else if (contains(foot, other)) {
                foot.top = @max(foot.top, other.top);
            } else {
                i += 1;
                continue;
            }
            n -= 1;
            result[i] = result[n];
            i = 0;
        } else {
            if (n == result.len) return error.TooManyBlocks;
            result[n] = foot;
            n += 1;
        }
    }
    if (fabric.count > 0) for (result[0..n]) |*box| {
        box.* = fabric.stones[0].place(box.*);
    };
    list.len += n;
}

pub fn testArena() !*Arena {
    var fixture = try world.loadBundled(world.fixture_map);
    defer fixture.deinit();
    const scene = try Arena.create();
    errdefer scene.destroy();
    try scene.load(&fixture);
    return scene;
}

pub const Arena = struct {
    layouts: [2]Layout = undefined,
    loaded_layout: *Layout = undefined,
    staging: *Layout = undefined,
    generation: u64 = 0,
    grounds: [2]terrain.Ground = undefined,
    current_ground: usize = 0,
    trunk_profiles: [max_trees]wood.Limb = undefined,
    trunk_tops: [max_trees]f32 = undefined,
    trunk_reach: [max_trees]f32 = undefined,
    max_trunk_reach: f32 = 0,
    trunks_ready: bool = false,
    // Loads invalidate profiles but retain their trunk recipes.
    trunk_recipes: Recipes = .{},
    navigation: nav.Navigation = .{},
    sight_sections: [visibility.SightSource.count]SightSection = @splat(.{}),
    // Hero and foe eye heights differ within a tick.
    observer_spare: SightSection = .{},
    sight_uses: u64 = 0,

    const SightSection = struct {
        generation: ?u64 = null,
        eye: f32 = 0,
        used: u64 = 0,
        blocks: SightList = .{},
    };

    const SightList = struct {
        buffer: []Block = &.{},
        len: usize = 0,

        fn reserve(list: *SightList, count: usize) void {
            list.len = 0;
            if (list.buffer.len >= count) return;
            list.buffer = gpa.realloc(list.buffer, count) catch @panic("out of memory for sight blocks");
        }

        fn deinit(list: *SightList) void {
            gpa.free(list.buffer);
            list.* = .{};
        }

        fn constSlice(list: *const SightList) []const Block {
            return list.buffer[0..list.len];
        }

        fn slice(list: *SightList) []Block {
            return list.buffer[0..list.len];
        }

        fn unusedCapacitySlice(list: *SightList) []Block {
            return list.buffer[list.len..];
        }

        fn append(list: *SightList, box: Block) error{Overflow}!void {
            if (list.len == list.buffer.len) return error.Overflow;
            list.appendAssumeCapacity(box);
        }

        fn appendAssumeCapacity(list: *SightList, box: Block) void {
            list.buffer[list.len] = box;
            list.len += 1;
        }
    };

    fn sightBlockBound(self: *const Arena) usize {
        return self.gates().len * Gate.stone_count + self.ruins().len * masonry.max_stones + self.loaded_layout.props.len;
    }

    pub fn create() !*Arena {
        const self = try gpa.create(Arena);
        self.init();
        return self;
    }

    pub fn loaded(w: *const world.World) !*Arena {
        const self = try create();
        errdefer self.destroy();
        try self.load(w);
        return self;
    }

    pub fn playable(w: *const world.World, target: ?V) !*Arena {
        const self = try create();
        errdefer self.destroy();
        try self.loadPlayable(w, target);
        return self;
    }

    pub fn init(self: *Arena) void {
        self.* = .{};
        self.loaded_layout = &self.layouts[0];
        self.loaded_layout.* = .{};
        self.staging = &self.layouts[1];
        self.grounds[0].build(&.{});
    }

    pub fn destroy(self: *Arena) void {
        self.navigation.deinit();
        for (&self.sight_sections) |*section| section.blocks.deinit();
        self.observer_spare.blocks.deinit();
        gpa.destroy(self);
    }

    pub fn version(self: *const Arena) u64 {
        return self.generation;
    }

    pub const SightRevision = struct {
        ground_serial: u64 = 0,
        layout_generation: u64 = 0,
        recipes: Recipes = .{},

        pub fn eql(a: SightRevision, b: SightRevision) bool {
            return a.ground_serial == b.ground_serial and a.layout_generation == b.layout_generation and a.recipes.sameTrunks(b.recipes);
        }
    };

    pub fn sightRevision(self: *const Arena) SightRevision {
        return .{ .ground_serial = self.groundMap().serial, .layout_generation = self.generation, .recipes = self.trunk_recipes };
    }

    pub fn hasShowers(self: *const Arena) bool {
        return self.loaded_layout.showers;
    }

    pub fn underground(self: *const Arena) bool {
        return self.loaded_layout.underground;
    }

    pub fn skybox(self: *const Arena) world.Skybox {
        return self.loaded_layout.skybox;
    }

    pub fn caves(self: *const Arena) []const cave.Site {
        return self.loaded_layout.caves.constSlice();
    }

    pub fn halfX(self: *const Arena) f32 {
        return self.loaded_layout.floor.hx;
    }

    pub fn halfZ(self: *const Arena) f32 {
        return self.loaded_layout.floor.hz;
    }

    pub fn heroStart(self: *const Arena) V {
        return self.loaded_layout.start;
    }

    pub fn heroStartYaw(self: *const Arena) f32 {
        return self.loaded_layout.start_yaw;
    }

    pub fn wadingAt(area: *const Arena, pos: V) ?terrain.Ground.Shallows {
        const water = area.groundMap().shallowsAt(pos.x, pos.z) orelse return null;
        return if (terrain.underSurface(pos, water.surface)) water else null;
    }

    pub fn groundMap(self: *const Arena) *const terrain.Ground {
        return &self.grounds[self.current_ground];
    }

    fn currentGround(self: *Arena) *terrain.Ground {
        return &self.grounds[self.current_ground];
    }

    pub fn bridges(self: *const Arena) []const bridge.Span {
        return self.loaded_layout.bridges.constSlice();
    }

    pub fn fellBridge(self: *Arena, i: usize) void {
        const span = &self.loaded_layout.bridges.slice()[i];
        if (span.usable and !span.landed() and span.fall == null) span.fall = 0;
    }

    pub fn bridgeFootfall(self: *Arena, at: V) void {
        for (self.loaded_layout.bridges.slice()) |*span| span.footfall(at);
    }

    pub fn advanceBridges(self: *Arena, dt: f32) std.StaticBitSet(PlacementCap.limit(.bridges)) {
        var landings = std.StaticBitSet(PlacementCap.limit(.bridges)).initEmpty();
        for (self.loaded_layout.bridges.slice(), 0..) |*span, i| {
            if (span.advance(dt)) landings.set(i);
        }
        if (landings.count() != 0) self.refreshLadders();
        return landings;
    }

    pub fn bridgeFalls(self: *const Arena) BridgeFalls {
        var falls: BridgeFalls = .{};
        for (self.bridges()) |span| falls.appendAssumeCapacity(span.fall);
        return falls;
    }

    pub fn restoreBridgeFalls(self: *Arena, falls: []const ?f32) void {
        if (self.loaded_layout.restoreBridgeFalls(falls)) self.refreshLadders();
    }

    pub fn openGate(self: *Arena, i: usize) void {
        const gate = &self.loaded_layout.gates.slice()[i];
        if (gate.iron and gate.lift == null) gate.lift = 0;
    }

    pub fn sealDoors(self: *Arena, boss: usize) void {
        for (self.loaded_layout.gates.slice()) |*gate| {
            const mist = gate.mist() orelse continue;
            if (mist.boss == boss and !mist.cleared) mist.locked = true;
        }
    }

    pub fn clearDoors(self: *Arena, boss: usize) void {
        var changed = false;
        for (self.loaded_layout.gates.slice()) |*gate| {
            const mist = gate.mist() orelse continue;
            if (mist.boss != boss or mist.cleared) continue;
            mist.locked = false;
            mist.cleared = true;
            changed = true;
        }
        if (changed) self.obstaclesChanged();
    }

    pub fn guardsBoss(self: *const Arena, boss: usize) bool {
        for (self.gates()) |gate| {
            const door = gate.fog orelse continue;
            if (door.mist.boss == boss) return true;
        }
        return false;
    }

    pub fn resetFogDoors(self: *Arena) void {
        var changed = false;
        for (self.loaded_layout.gates.slice()) |*gate| {
            if (gate.mist()) |mist| {
                changed = changed or mist.cleared;
                mist.cleared = false;
                mist.locked = false;
            }
        }
        if (changed) self.obstaclesChanged();
    }

    pub fn advanceGates(self: *Arena, dt: f32) void {
        var moved = false;
        for (self.loaded_layout.gates.slice()) |*gate| {
            if (gate.mist()) |mist| mist.advance(dt);
            if (terrain.advanceProgress(&gate.lift, dt, Gate.lift_time) != .idle) moved = true;
        }
        if (moved) self.refreshLadders();
    }

    fn gateLifts(self: *const Arena) GateLifts {
        var lifts: GateLifts = .{};
        for (self.gates()) |gate| lifts.appendAssumeCapacity(gate.lift);
        return lifts;
    }

    pub fn resetGates(self: *Arena) void {
        for (self.gates()) |gate| {
            if (gate.lift == null) continue;
            self.loaded_layout.restoreGateLifts(&.{});
            self.refreshLadders();
            return;
        }
    }

    pub fn dropLadder(self: *Arena, i: usize) void {
        const ladder = &self.currentGround().ladders.slice()[i];
        if (ladder.droppable()) ladder.drop = 0;
    }

    pub fn advanceLadders(self: *Arena, dt: f32) bool {
        var landed = false;
        for (self.currentGround().ladders.slice()) |*ladder| landed = ladder.advance(dt) or landed;
        if (landed) self.refreshLadders();
        return landed;
    }

    fn ladderDrops(self: *const Arena) LadderDrops {
        var drops: LadderDrops = .{};
        for (self.groundMap().ladders.constSlice()) |ladder| {
            if (ladder.drop) |drop| drops.appendAssumeCapacity(.{ .id = ladder.id, .drop = drop });
        }
        return drops;
    }

    pub fn resetLadders(self: *Arena) void {
        var changed = false;
        for (self.currentGround().ladders.slice()) |*ladder| {
            changed = changed or ladder.drop != null;
            ladder.drop = null;
        }
        if (changed) self.refreshLadders();
    }

    pub fn dropBoulders(self: *const Arena) []const DropBoulder {
        return self.loaded_layout.drop_boulders.constSlice();
    }

    pub const BoulderState = enum { none, pending, landed };
    pub const BoulderHold = enum { none, hold, escape };

    pub fn hasPendingBoulders(self: *const Arena) bool {
        for (self.dropBoulders()) |*b| if (b.mending or !b.landed()) return true;
        return false;
    }

    pub fn boulderState(self: *const Arena, trigger_id: u32) BoulderState {
        var found = false;
        for (self.dropBoulders()) |*boulder| {
            if (boulder.trigger_id != trigger_id) continue;
            if (!boulder.landed()) return .pending;
            found = true;
        }
        return if (found) .landed else .none;
    }

    fn climberFoot(self: *const Arena, ladder: usize) ?V {
        const ladders = self.groundMap().ladders.constSlice();
        return if (ladder < ladders.len) ladders[ladder].endpoint(.foot) else null;
    }

    pub fn boulderHold(self: *const Arena, trigger_id: u32, hero: V, climb: ?Climb) BoulderHold {
        const ladder_foot = if (climb) |c| self.climberFoot(c.ladder) else null;
        var hold: BoulderHold = .none;
        for (self.dropBoulders()) |*boulder| {
            if (boulder.trigger_id != trigger_id or boulder.landed()) continue;
            if (boulder.age == null) {
                const trigger = boulder.trigger orelse continue;
                if (!trigger.contains(hero.x, hero.z)) continue;
            }
            const feet: []const V = if (ladder_foot) |*foot| foot[0..1] else &.{};
            if (boulder.landingBlocked(hero, feet)) return .escape;
            hold = .hold;
        }
        return hold;
    }

    pub fn startBoulders(self: *Arena, trigger_id: u32) bool {
        var started = false;
        for (self.loaded_layout.drop_boulders.slice()) |*boulder| {
            if (boulder.trigger_id != trigger_id or boulder.age != null) continue;
            boulder.age = 0;
            started = true;
        }
        return started;
    }

    pub fn boulderCenter(self: *const Arena, trigger_id: u32) ?V {
        var sum = v(0, 0, 0);
        var count: f32 = 0;
        for (self.dropBoulders()) |*boulder| {
            if (boulder.trigger_id != trigger_id) continue;
            sum = sum.add(boulder.impactPoint());
            count += 1;
        }
        return if (count == 0) null else sum.scale(1 / count);
    }

    fn boulderStates(self: *const Arena) BoulderStates {
        var states: BoulderStates = .{};
        for (self.dropBoulders()) |*b| if (b.state()) |state| states.appendAssumeCapacity(state);
        return states;
    }

    pub fn landedBoulderBlocks(self: *const Arena) []const Block {
        return self.loaded_layout.landedBoulderBlocks();
    }

    pub fn advanceBoulders(self: *Arena, hero: ?V, dt: f32) std.StaticBitSet(max_props) {
        return self.advanceBouldersWithClimbers(.{ .hero = hero }, dt);
    }

    pub const Occupants = struct {
        hero: ?V,
        ladders: OccupiedLadders = .initEmpty(),
        defer_mending: bool = false,
    };

    const LadderFeet = std.BoundedArray(V, terrain.max_ladders);

    fn reservedFeet(self: *const Arena, occupied: OccupiedLadders) LadderFeet {
        var reserved_feet = LadderFeet{};
        var climbs = occupied.iterator(.{});
        while (climbs.next()) |i| {
            if (self.climberFoot(i)) |foot| reserved_feet.appendAssumeCapacity(foot);
        }
        return reserved_feet;
    }

    pub fn advanceBouldersWithClimbers(self: *Arena, occupied: Occupants, dt: f32) std.StaticBitSet(max_props) {
        const reserved_feet = self.reservedFeet(occupied.ladders);
        var landings = std.StaticBitSet(max_props).initEmpty();
        var collision_changed = false;
        for (self.loaded_layout.drop_boulders.slice(), 0..) |*b, i| {
            b.weather(dt);
            if (b.mending and !occupied.defer_mending and !b.landingBlocked(occupied.hero, reserved_feet.constSlice())) {
                b.mend();
                collision_changed = true;
            }
            if (!b.advance(occupied.hero, reserved_feet.constSlice(), dt)) continue;
            landings.set(i);
            collision_changed = collision_changed or b.solid;
        }
        if (collision_changed) self.updateBoulderCollision();
        return landings;
    }

    pub fn resetBoulders(self: *Arena) void {
        var changed = false;
        for (self.loaded_layout.drop_boulders.slice()) |*b| {
            const stood = b.stands();
            b.age = null;
            b.mend();
            b.presence = 1;
            changed = changed or (b.solid and stood != b.stands());
        }
        if (changed) self.updateBoulderCollision();
    }

    pub fn crackBoulder(self: *Arena, i: usize) arena_props.Breakage {
        return self.crackBoulderFrom(i, .{});
    }

    pub fn crackBoulderFrom(self: *Arena, i: usize, source: @import("lantern_hazards.zig").Source) arena_props.Breakage {
        const boulder = &self.loaded_layout.drop_boulders.slice()[i];
        const breakage = boulder.crack(source);
        if (breakage == .broke and boulder.solid) self.updateBoulderCollision();
        return breakage;
    }

    pub fn mendBoulders(self: *Arena, encounter: ?struct { slot: usize, occupied: Occupants }) bool {
        const feet = if (encounter) |current| self.reservedFeet(current.occupied.ladders) else LadderFeet{};
        var changed = false;
        for (self.loaded_layout.drop_boulders.slice()) |*b| {
            if (b.cracks == 0) continue;
            if (encounter) |current| {
                if (b.crack_source.slot != current.slot) continue;
                if (b.broken() and (current.occupied.defer_mending or b.landingBlocked(current.occupied.hero, feet.constSlice()))) {
                    b.mending = true;
                    continue;
                }
            }
            changed = changed or (b.solid and b.broken());
            b.mend();
        }
        if (changed) self.updateBoulderCollision();
        return changed;
    }

    fn updateBoulderCollision(self: *Arena) void {
        self.loaded_layout.syncBoulders();
        self.obstaclesChanged();
    }

    fn obstaclesChanged(self: *Arena) void {
        self.refreshLadders();
        self.navigation.invalidateRoutes();
        self.generation += 1;
    }

    fn refreshLadders(self: *Arena) void {
        const changed = closeLadders(self.currentGround(), self.loaded_layout);
        if (changed) self.navigation.invalidateTerrain();
    }

    pub fn walkingHeight(self: *const Arena, p: V) f32 {
        const ground = self.groundMap().rise(p.x, p.z);
        return @max(ground, bridgeSupport(self.loaded_layout, p, p.y) orelse ground);
    }

    pub fn walkingPoint(self: *const Arena, p: V) V {
        return v(p.x, self.walkingHeight(p), p.z);
    }

    pub fn walkingEye(self: *const Arena, p: V) f32 {
        return self.walkingHeight(p) + terrain.eye_lift;
    }

    pub fn rise(self: *const Arena, x: f32, z: f32) f32 {
        return self.groundMap().rise(x, z);
    }

    pub fn floorAt(self: *const Arena, x: f32, z: f32) f32 {
        return floor_y + self.rise(x, z);
    }

    pub fn floorBelow(self: *const Arena, p: V) f32 {
        const ground = self.rise(p.x, p.z);
        const deck = bridgeSupport(self.loaded_layout, p, p.y - floor_y - terrain.climb + touch_eps) orelse ground;
        return floor_y + @max(deck, ground);
    }

    pub fn grounded(self: *const Arena, p: V) V {
        return v(p.x, self.rise(p.x, p.z), p.z);
    }

    pub fn landingSurface(self: *const Arena, p: V) V {
        var at = self.grounded(p);
        if (bridgeSupport(self.loaded_layout, at, std.math.inf(f32))) |deck| at.y = @max(at.y, deck);
        return at;
    }

    pub fn gates(self: *const Arena) []const Gate {
        return self.loaded_layout.gates.constSlice();
    }

    pub fn items(self: *const Arena) []const Pickup {
        return self.loaded_layout.items.constSlice();
    }

    pub fn chests(self: *const Arena) []const Chest {
        return self.loaded_layout.chests.constSlice();
    }

    pub fn crystals(self: *const Arena) []const Crystal {
        return self.loaded_layout.crystals.constSlice();
    }

    pub fn birds(self: *const Arena) []const world.Placement {
        return self.loaded_layout.birds.constSlice();
    }

    pub fn fireflies(self: *const Arena) []const FireflyGroup {
        return self.loaded_layout.fireflies.constSlice();
    }

    pub fn weatherAt(self: *const Arena, pos: V, night: bool) world.LocalWeather {
        if (self.underground()) return .map;
        const zones = self.loaded_layout.weather_zones.constSlice();
        var i = zones.len;
        while (i > 0) {
            i -= 1;
            const zone = &zones[i];
            const choice = if (night) zone.night else zone.day;
            if (choice != .map and zone.region.contains(pos.x, pos.z)) return choice;
        }
        return .map;
    }

    pub fn locationLights(self: *const Arena) []const LocationLight {
        return self.loaded_layout.location_lights.constSlice();
    }

    pub fn rats(self: *const Arena) []const world.Placement {
        return self.loaded_layout.rats.constSlice();
    }

    pub fn schools(self: *const Arena) []const world.Placement {
        return self.loaded_layout.schools.constSlice();
    }

    pub fn braziers(self: *const Arena) []const Brazier {
        return self.loaded_layout.braziers.constSlice();
    }

    pub fn ruins(self: *const Arena) []const Ruin {
        return self.loaded_layout.ruins.constSlice();
    }

    pub fn blocks(self: *const Arena) []const Block {
        return self.loaded_layout.blocks.constSlice();
    }

    pub fn opaqueBlocks(self: *const Arena) []const Block {
        return self.loaded_layout.opaqueBlocks();
    }

    pub fn stoneGeometry(self: *const Arena) StoneGeometry {
        return self.loaded_layout.stoneGeometry();
    }

    pub fn trees(self: *const Arena) []const Tree {
        return self.loaded_layout.trees.constSlice();
    }

    pub fn trunkRecipes(self: *const Arena) Recipes {
        return self.trunk_recipes;
    }

    pub fn spawns(self: *const Arena) []const Spawn {
        return self.loaded_layout.spawns.constSlice();
    }

    pub fn firstSpawn(self: *const Arena, kind: FoeKind) ?usize {
        for (self.spawns(), 0..) |spawn, i| if (spawn.kind == kind) return i;
        return null;
    }

    // Play and editor must preserve slots for cuts still in use.
    pub fn cuts(self: *const Arena) *const wardrobe.Cuts {
        return &self.loaded_layout.cuts;
    }

    pub fn restoreCuts(self: *Arena, saved: *const wardrobe.Cuts) void {
        self.loaded_layout.cuts = saved.*;
    }

    pub fn syncCuts(self: *Arena, placements: []const world.Placement) !void {
        try self.loaded_layout.cuts.sync(placements);
    }

    pub fn fitGhost(self: *Arena, placements: []const world.Placement, ghost: world.Placement) void {
        const current = &self.loaded_layout.cuts;
        if (current.worn(&.{ghost})) return;
        var next = current.*;
        next.sync(placements) catch return;
        next.wear(&.{ghost}) catch return;
        current.* = next;
    }

    pub fn load(self: *Arena, w: *const world.World) !void {
        try self.loadWithRecipes(w, self.trunk_recipes);
    }

    pub fn loadWithRecipes(self: *Arena, w: *const world.World, recipes: Recipes) !void {
        try self.loadPrepared(w, recipes, {}, noMapPrepare);
    }

    fn noMapPrepare(_: void, _: *const wardrobe.Cuts, _: *const terrain.Ground) !void {}

    pub fn loadPrepared(self: *Arena, w: *const world.World, recipes: Recipes, context: anytype, comptime prepare: anytype) !void {
        try self.stageUsing(w, null, &self.loaded_layout.cuts, recipes, .sync);
        try self.activatePrepared(recipes, true, null, context, prepare);
    }

    pub fn loadPlayable(self: *Arena, w: *const world.World, target: ?V) !void {
        try self.loadPlayableWithRecipes(w, target, self.trunk_recipes);
    }

    pub fn loadPlayableWithRecipes(self: *Arena, w: *const world.World, target: ?V, recipes: Recipes) !void {
        _ = try self.loadPlayablePrepared(w, .{ .target = target, .recipes = recipes }, {}, noMapPrepare);
    }

    pub fn loadTitle(self: *Arena, w: *const world.World, recipes: Recipes) !void {
        _ = try self.loadPlayablePrepared(w, .{ .recipes = recipes, .prepare_navigation = false }, {}, noMapPrepare);
    }

    pub const PlayableOptions = struct {
        target: ?V = null,
        fallback_target: ?V = null,
        landing: ?V = null,
        retained: ?*const wardrobe.Cuts = null,
        recipes: ?Recipes = null,
        door: ?u32 = null,
        progress: ?*const LayoutProgress = null,
        routes: ?RouteHandoff = null,
        prepare_navigation: bool = true,
    };

    pub const PlayableArrival = struct {
        door: ?cave.Site,
        landing: ?V,
    };

    pub const RouteHandoff = struct {
        returning: ?*Routes,
        departing: *?Routes,
    };

    pub fn layoutProgress(self: *const Arena) LayoutProgress {
        var progress = LayoutProgress{ .bridges = self.bridgeFalls(), .gates = self.gateLifts(), .boulders = self.boulderStates(), .ladders = self.ladderDrops() };
        for (self.gates(), 0..) |gate, i| progress.fog_doors[i] = if (gate.fog) |door| door.mist else null;
        return progress;
    }

    pub fn loadPlayablePrepared(self: *Arena, w: *const world.World, options: PlayableOptions, context: anytype, comptime prepare: anytype) !PlayableArrival {
        const recipes = options.recipes orelse self.trunk_recipes;
        try self.stageUsing(w, null, options.retained orelse &self.loaded_layout.cuts, recipes, .sync);
        const ground = self.stagingGround();
        if (options.progress) |progress| self.restoreLayoutProgress(progress, ground);
        const door = if (options.door) |id| try doorIn(self.staging, ground, id) else null;
        const resolved_landing = if (options.landing) |target|
            startNear(self.staging, ground, target) orelse return error.BlockedStart
        else
            null;
        const start_target = options.target orelse self.staging.start;
        const start = startIn(self.staging, ground, start_target) orelse
            if (options.fallback_target) |fallback|
                startNear(self.staging, ground, fallback)
            else
                null;
        self.staging.start = start orelse if (resolved_landing) |warp_landing|
            nearestGroundIn(self.staging, ground, start_target) orelse warp_landing
        else if (door) |site|
            site.landing()
        else
            return error.BlockedStart;
        try self.activatePrepared(recipes, options.prepare_navigation, options.routes, context, prepare);
        return .{ .door = door, .landing = resolved_landing };
    }

    fn restoreLayoutProgress(self: *Arena, progress: *const LayoutProgress, ground: *terrain.Ground) void {
        const staged = self.staging;
        if (progress.boulders.len != 0) {
            for (staged.drop_boulders.slice()) |*boulder| {
                for (progress.boulders.constSlice()) |saved| {
                    if (boulder.id != saved.id) continue;
                    boulder.restore(saved);
                    break;
                }
            }
            staged.syncBoulders();
        }
        if (progress.bridges.len != 0) {
            std.debug.assert(staged.bridges.len == progress.bridges.len);
            _ = staged.restoreBridgeFalls(progress.bridges.constSlice());
        }
        staged.restoreGateLifts(progress.gates.constSlice());
        for (staged.gates.slice(), 0..) |*gate, i| {
            if (progress.fog_doors[i]) |saved| if (gate.mist()) |mist| {
                mist.* = saved;
            };
        }
        for (ground.ladders.slice()) |*ladder| {
            for (progress.ladders.constSlice()) |saved| {
                if (ladder.id != saved.id or !ladder.raised) continue;
                ladder.drop = saved.drop;
                break;
            }
        }
        if (progress.boulders.len != 0 or progress.bridges.len != 0 or progress.gates.len != 0 or progress.ladders.len != 0) {
            _ = closeLadders(ground, staged);
        }
    }

    fn activatePrepared(self: *Arena, recipes: Recipes, prepare_navigation: bool, handoff: ?RouteHandoff, context: anytype, comptime prepare: anytype) !void {
        if (prepare_navigation) self.stagingGround().prepareRoutes();
        const prepare_waypoints = prepare_navigation and self.staging.spawns.len != 0;
        const returning = if (prepare_navigation and handoff != null) handoff.?.returning else null;
        var routes: Routes = if (returning) |cached| cached.* else if (prepare_waypoints) try Routes.build(self.staging) else .{};
        errdefer if (returning == null) routes.deinit();
        try prepare(context, &self.staging.cuts, self.stagingGround());
        if (returning) |cached| cached.* = .{};
        if (handoff) |swap| {
            if (!self.navigation.routes_dirty and self.navigation.routes.points.len != 0) {
                swap.departing.* = self.navigation.routes;
                self.navigation.routes = .{};
            }
        }
        self.trunk_recipes = recipes;
        self.activate(routes);
        if (prepare_navigation and !prepare_waypoints and returning == null) self.navigation.invalidateRoutes();
    }

    pub fn arrivalDoor(self: *const Arena, id: u32) !cave.Site {
        return doorIn(self.loaded_layout, self.groundMap(), id);
    }

    fn doorIn(layout: *const Layout, ground: *const terrain.Ground, id: u32) !cave.Site {
        for (layout.caves.constSlice()) |*site| {
            if (site.id != id or !site.hasMouth()) continue;
            if (!clearOfProps(layout, ground, site.landing())) return error.BlockedDoor;
            return site.*;
        }
        return error.MissingDoor;
    }

    pub fn loadEditor(self: *Arena, w: *const world.World) !void {
        try self.loadEditorWithRecipes(w, self.trunk_recipes);
    }

    pub fn loadEditorWithRecipes(self: *Arena, w: *const world.World, recipes: Recipes) !void {
        _ = try self.loadEditorSurface(w, null, recipes, .sync);
    }

    pub fn loadEditorOn(self: *Arena, w: *const world.World, built: *const terrain.Ground, cuts_state: CutState) !bool {
        return self.loadEditorSurface(w, built, self.trunk_recipes, cuts_state);
    }

    fn loadEditorSurface(self: *Arena, w: *const world.World, built: ?*const terrain.Ground, recipes: Recipes, cuts_state: CutState) !bool {
        try self.stageUsing(w, built, &self.loaded_layout.cuts, recipes, cuts_state);
        const same_map_geometry = self.staging.sameStoneGeometry(self.loaded_layout);
        self.trunk_recipes = recipes;
        self.activate(.{});
        return same_map_geometry;
    }

    pub fn refreshEditorLayout(self: *Arena, w: *const world.World, cuts_state: CutState) !bool {
        const ground = self.currentGround();
        try self.stageLayout(w, ground, &self.loaded_layout.cuts, self.trunk_recipes, cuts_state);
        _ = closeLadders(ground, self.staging);
        const same_map_geometry = self.staging.sameStoneGeometry(self.loaded_layout);
        self.activateLayout(.{});
        return same_map_geometry;
    }

    pub fn validateEditor(self: *Arena, w: *const world.World) !void {
        try self.stageUsing(w, null, &self.loaded_layout.cuts, self.trunk_recipes, .sync);
    }

    fn stagingGround(self: *Arena) *terrain.Ground {
        return &self.grounds[1 - self.current_ground];
    }

    fn stageUsing(self: *Arena, w: *const world.World, built: ?*const terrain.Ground, retained: *const wardrobe.Cuts, recipes: Recipes, cuts_state: CutState) !void {
        const ground = self.stagingGround();
        if (built) |surface| ground.copySurface(surface) else ground.buildSurface(w);
        try self.stageLayout(w, ground, retained, recipes, cuts_state);
        _ = closeLadders(ground, self.staging);
    }

    fn stageLayout(self: *Arena, w: *const world.World, ground: *const terrain.Ground, retained: *const wardrobe.Cuts, recipes: Recipes, cuts_state: CutState) !void {
        const census = PlacementCensus.of(w);
        inline for (.{
            .{ PlacementCap.ladders, error.TooManyLadders },
            .{ PlacementCap.ramps, error.TooManyRamps },
            .{ PlacementCap.locations, error.TooManyLocations },
            .{ PlacementCap.caves, error.TooManyCaves },
        }) |cap| if (census.counts.get(cap[0]) > cap[0].limit()) return cap[1];
        const next = self.staging;
        next.reset();
        next.floor = ground.floor();
        next.start = ground.startPosition(w.start);
        next.start_yaw = w.start.yaw;
        next.cuts = retained.*;
        next.showers = w.climate == .showers;
        next.underground = w.climate == .cave;
        next.skybox = w.skybox;
        const DropTrigger = struct { name: []const u8, placement: ?*const world.Placement, scripted: bool };
        var drop_triggers: std.BoundedArray(DropTrigger, max_props) = .{};
        if (cuts_state == .sync) try next.cuts.sync(w.placements.items);
        for (w.placements.items) |*record| {
            const raw = record.*;
            const cap = PlacementCap.of(raw.kind) orelse continue;
            const p = ground.seat(raw);
            const fitting = next.cuts.fitting(p);
            switch (cap) {
                .gates => {
                    var gate = gateOf(p);
                    if (p.kind == .fog_door and p.boss != 0) gate.fog.?.mist.boss = (w.bossTarget(p.boss) orelse return error.UnknownBoss).slot;
                    next.gates.append(fitted(gate, fitting)) catch return error.TooManyGates;
                },
                .braziers => next.braziers.append(fitted(brazierOf(p), fitting)) catch return error.TooManyBraziers,
                .ruins => {
                    next.ruins.append(Ruin.init(siteOf(p), ground.rise(p.x, p.z))) catch return error.TooManyRuins;
                },
                .trees => {
                    const t = arena_props.treeAtLift(raw, p.lift);
                    const i = next.trees.len;
                    next.trees.append(t) catch return error.TooManyTrees;
                    if (t.sink > 0) next.recordTrunkBurial(i, limbBox(t, &wood.grow(t, recipes).trunk), ground);
                },
                .spawns => next.spawns.append(fitted(spawnOf(p), fitting)) catch return error.TooManySpawns,
                .items => next.items.append(fitted(Pickup.of(p), fitting)) catch return error.TooManyItems,
                .chests => next.chests.append(fitted(chestOf(p), fitting)) catch return error.TooManyChests,
                .crystals => next.crystals.append(fitted(crystalOf(p), fitting)) catch return error.TooManyCrystals,
                .birds => next.birds.append(p) catch return error.TooManyBirds,
                .rats => next.rats.append(p) catch return error.TooManyRats,
                .schools => next.schools.append(p) catch return error.TooManySchools,
                .fireflies => next.fireflies.append(.of(p)) catch return error.TooManyFireflyGroups,
                .props => {
                    if (next.props.len + next.drop_boulders.len == max_props) return error.TooManyProps;
                    if (!raw.isLooseBoulder()) {
                        next.props.appendAssumeCapacity(propOf(p));
                    } else if (!raw.isDropBoulder()) {
                        next.drop_boulders.appendAssumeCapacity(.of(raw, ground, null));
                    } else {
                        const name = record.location_name.constSlice();
                        const trigger = for (drop_triggers.constSlice()) |cached| {
                            if (world.sameLabel(name, cached.name)) break cached;
                        } else resolve: {
                            const placement = w.namedLocation(name);
                            const resolved = DropTrigger{ .name = name, .placement = placement, .scripted = placement != null and script.controlsBoulders(w, name) };
                            drop_triggers.appendAssumeCapacity(resolved);
                            break :resolve resolved;
                        };
                        var boulder = DropBoulder.of(raw, ground, trigger.placement);
                        if (trigger.scripted) boulder.trigger = null;
                        next.drop_boulders.appendAssumeCapacity(boulder);
                    }
                },
                .bridges => next.bridges.append(bridge.Span.of(raw, ground, fitting)) catch return error.TooManyBridges,
                .caves => if (cave.site(raw, ground)) |at| next.caves.appendAssumeCapacity(fitted(at, fitting)),
                .locations => {
                    if (LocationLight.of(p)) |light| next.location_lights.appendAssumeCapacity(light);
                    if (p.weather != .map or p.night_weather != .map) next.weather_zones.appendAssumeCapacity(.{ .region = p.region(), .day = p.weather, .night = p.night_weather });
                },
                .ramps, .ladders => {},
            }
        }
        if (census.bodies > foes.slots) return error.TooManySpawns;
        for (next.gates.constSlice()) |gate| {
            next.blocks.appendSlice(gate.pillars().constSlice()) catch return error.TooManyBlocks;
            next.lowest_sight_block = @min(next.lowest_sight_block, floor_y + gate.y);
        }
        for (next.ruins.constSlice(), 0..) |*ruin, i| {
            next.lowest_sight_block = @min(next.lowest_sight_block, ruin.bounds.bottom);
            const first = next.blocks.len;
            try addRuinBlocks(&next.blocks, ruin, .{ .walking = ground });
            if (groundVariesBeside(ruin, ground) or bridgePassesBeside(ruin, next.bridges.constSlice())) {
                next.uneven_ruins.set(i);
                next.uneven_ruin_blocks.setRangeValue(.{ .start = first, .end = next.blocks.len }, true);
            }
        }
        next.first_solid_box = next.blocks.len;
        for (next.props.constSlice()) |prop| if (prop.hides and !belowGround(prop.box, ground)) {
            next.lowest_sight_block = @min(next.lowest_sight_block, prop.box.bottom);
            next.blocks.append(prop.box) catch return error.TooManyBlocks;
        };
        next.opaque_blocks = next.blocks.len;
        for (next.chests.constSlice()) |c| next.blocks.append(c.block()) catch return error.TooManyBlocks;
        for (next.crystals.constSlice()) |c| next.blocks.append(c.block()) catch return error.TooManyBlocks;
        for (next.props.constSlice()) |*prop| {
            if (prop.hides) continue;
            if (!belowGround(prop.box, ground)) next.blocks.appendAssumeCapacity(prop.box);
            if (prop.bow) |bow| for (bow) |box| {
                if (!belowGround(box, ground)) next.blocks.appendAssumeCapacity(box);
            };
        }
        next.static_props = next.props.len;
        next.static_blocks = next.blocks.len;
        next.syncBoulders();
        for (next.braziers.constSlice()) |b| next.solids_front = @max(next.solids_front, b.contact.z + b.radius);
        for (next.blocks.constSlice()) |box| next.solids_front = @max(next.solids_front, box.z + box.extentZ());
        next.indexScenery();
    }

    fn activate(self: *Arena, next_routes: Routes) void {
        self.current_ground = 1 - self.current_ground;
        self.activateLayout(next_routes);
    }

    fn activateLayout(self: *Arena, next_routes: Routes) void {
        self.navigation.replaceRoutes(next_routes);
        self.trunks_ready = false;
        self.max_trunk_reach = 0;
        std.mem.swap(*Layout, &self.loaded_layout, &self.staging);
        self.generation += 1;
    }

    pub fn applyTrunks(self: *Arena, recipes: Recipes) void {
        if (self.trunks_ready and recipes.sameTrunks(self.trunk_recipes)) return;
        const ground = self.groundMap();
        const n = self.loaded_layout.trees.len;
        self.max_trunk_reach = 0;
        for (self.loaded_layout.trees.constSlice(), self.trunk_profiles[0..n], self.trunk_tops[0..n], self.trunk_reach[0..n], 0..) |t, *profile, *top, *reach, i| {
            profile.* = wood.grow(t, recipes).trunk;
            const box = limbBox(t, profile);
            if (t.sink > 0) self.loaded_layout.recordTrunkBurial(i, box, ground);
            top.* = -std.math.inf(f32);
            for (profile.nodes[0..profile.len]) |*node| {
                node.p.y += t.lift;
                top.* = @max(top.*, node.p.y);
            }
            // Axis-aligned faces bound the octagon by its half-width on X and Z.
            reach.* = @max(box.w, box.d) + touch_eps;
            self.max_trunk_reach = @max(self.max_trunk_reach, reach.*);
        }
        self.trunk_recipes = recipes;
        self.trunks_ready = true;
    }

    fn ensureTrunks(self: *Arena) void {
        if (self.loaded_layout.trees.len != 0 and !self.trunks_ready) self.applyTrunks(self.trunk_recipes);
    }

    pub fn floorClearance(self: *const Arena, p: V) f32 {
        return self.loaded_layout.floor.clearance(p.x, p.z);
    }

    pub fn flightFloor(self: *Arena, p: V) f32 {
        var height = self.groundMap().top(p.x, p.z);
        for (self.gates()) |gate| {
            for (gate.solids().constSlice()) |box| {
                if (box.within(p.x, p.z, actor_radius)) height = @max(height, box.top - floor_y);
            }
        }
        const layout = self.loaded_layout;
        var near = layout.blocksNear(p, p, actor_radius);
        near.skipBelow(layout.first_solid_box);
        while (near.next()) |i| {
            const box = layout.blocks.constSlice()[i];
            if (box.within(p.x, p.z, actor_radius)) height = @max(height, box.top - floor_y);
        }
        var nearby_ruins = layout.ruinsNear(p, p, actor_radius);
        while (nearby_ruins.next()) |i| {
            const ruin = &layout.ruins.constSlice()[i];
            const bounds = ruin.bounds;
            if (!bounds.within(p.x, p.z, actor_radius)) continue;
            for (ruin.fabric.stones[0..ruin.fabric.count], 0..) |stone, index| {
                const box = if (ruin.site.lean.angle == 0)
                    stone.footprint(std.math.inf(f32)) orelse continue
                else
                    ruin.posed[index].bounds();
                const lift = if (ruin.site.lean.angle == 0) ruin.site.lift else 0;
                if (box.within(p.x, p.z, actor_radius)) height = @max(height, box.top + lift - floor_y);
            }
        }
        for (self.bridges()) |span| {
            const reach = span.collisionReach() + actor_radius;
            if (!segmentNear(p, p, span.root.x, span.root.z, reach, reach)) continue;
            const pose = span.collisionPose();
            const from = v(p.x, floor_y + height, p.z);
            const to = v(p.x, floor_y + span.root.y + pose.length + reach, p.z);
            if (to.y <= from.y) continue;
            if (bridgeContact(from, to, pose, actor_radius)) |contact| {
                height = std.math.lerp(from.y, to.y, contact.high) - floor_y;
            }
        }
        self.ensureTrunks();
        var trunks = layout.treesNear(p, p, self.max_trunk_reach + actor_radius);
        while (trunks.next()) |i| {
            const tree = layout.trees.constSlice()[i];
            const reach = self.trunk_reach[i] + actor_radius;
            if (@abs(p.x - tree.x) > reach or @abs(p.z - tree.z) > reach) continue;
            const limb = &self.trunk_profiles[i];
            for (limb.nodes[0 .. limb.len - 1], limb.nodes[1..limb.len]) |a, b| {
                var t = Interval{};
                if (!t.octagon(p.x - a.p.x, p.z - a.p.z, p.x - b.p.x, p.z - b.p.z, a.r + actor_radius, b.r + actor_radius)) continue;
                const highest = if (b.p.y >= a.p.y) t.high else t.low;
                height = @max(height, std.math.lerp(a.p.y, b.p.y, highest) - floor_y);
            }
        }
        var braziers_near = layout.braziersNear(p, actor_radius);
        while (braziers_near.next()) |i| {
            const b = &self.braziers()[i];
            if (!b.grounded()) continue;
            const r = b.radius + actor_radius;
            if (distSquaredXZ(p, b.contact) < r * r) height = @max(height, b.pos.y - floor_y);
        }
        return height;
    }

    pub fn move(self: *const Arena, from: V, next: V) V {
        return self.moveWithRadius(from, next, actor_radius);
    }

    pub fn moveAlong(self: *const Arena, from: V, direction: V, distance: f32) V {
        return self.move(from, calc.offsetXZ(from, direction, distance));
    }

    pub fn moveWithRadius(self: *const Arena, from: V, next: V, radius: f32) V {
        const steps: usize = @max(1, @as(usize, @intFromFloat(@ceil(distXZ(from, next) / (radius * 0.5)))));
        if (steps == 1) return moveStep(self.loaded_layout, self.groundMap(), from, next, radius);
        const scale = 1 / @as(f32, @floatFromInt(steps));
        const delta = v((next.x - from.x) * scale, (next.y - from.y) * scale, (next.z - from.z) * scale);
        var pos = from;
        for (0..steps) |_| pos = moveStep(self.loaded_layout, self.groundMap(), pos, v(pos.x + delta.x, pos.y + delta.y, pos.z + delta.z), radius);
        return pos;
    }

    pub fn fitsAt(self: *const Arena, p: V, radius: f32) bool {
        return fitsIn(self.loaded_layout, self.groundMap(), p, radius, null);
    }

    pub fn fogLanding(self: *const Arena, i: usize, from: V) ?V {
        const gate = self.gates()[i];
        const panel = gate.panel() orelse return null;
        const local = panel.local(from.x, from.z);
        const far = panel.world(local.x, -std.math.sign(local.y) * 1.24);
        const to = v(far.x, gate.y, far.y);
        const samples = 16;
        for (1..samples + 1) |n| {
            const p = rl.math.vector3Lerp(from, to, @as(f32, @floatFromInt(n)) / samples);
            if (@abs(self.walkingHeight(p) - gate.y) > terrain.stride_reach) return null;
            if (!fitsIn(self.loaded_layout, self.groundMap(), p, actor_radius, i)) return null;
        }
        return self.walkingPoint(to);
    }

    pub fn playtestStart(self: *const Arena, target: V) ?V {
        return startIn(self.loaded_layout, self.groundMap(), target);
    }

    pub fn playtestStartNear(self: *const Arena, target: V) ?V {
        return startNear(self.loaded_layout, self.groundMap(), target);
    }

    pub fn nearestGround(self: *const Arena, target: V) ?V {
        return nearestGroundIn(self.loaded_layout, self.groundMap(), target);
    }

    pub fn nearestGroundWhere(self: *const Arena, target: V, context: anytype, comptime allow: fn (@TypeOf(context), V) bool) ?V {
        return nearestWhere(self.loaded_layout, self.groundMap(), target, context, allow);
    }

    pub fn sight(self: *Arena) visibility.Geometry {
        self.ensureTrunks();
        return .{ .area = self, .trunk_tops = self.trunk_tops[0..self.trees().len] };
    }

    pub fn sightBlocksAt(self: *Arena, eye: f32, source: visibility.SightSource) []const Block {
        if (eye < self.loaded_layout.lowest_sight_block) return &.{};
        const own = &self.sight_sections[source.index()];
        const slots = if (source == .observer) [2]*SightSection{ own, &self.observer_spare } else [2]*SightSection{ own, own };
        self.sight_uses += 1;
        var cache = slots[0];
        for (slots) |slot| {
            if (slot.generation == self.generation and slot.eye == eye) {
                slot.used = self.sight_uses;
                return slot.blocks.constSlice();
            }
            if (slot.used < cache.used) cache = slot;
        }
        cache.used = self.sight_uses;
        cache.blocks.reserve(self.sightBlockBound());
        for (self.gates()) |gate| {
            for (gate.sightBlocks().constSlice()) |box| {
                if (visibility.spansEye(box.bottom, box.top, eye)) cache.blocks.appendAssumeCapacity(box);
            }
        }
        for (self.ruins()) |*ruin| addRuinBlocks(&cache.blocks, ruin, .{ .eye = eye }) catch unreachable;
        for (self.loaded_layout.props.constSlice()) |*prop| {
            if (prop.atEye(eye)) |box| cache.blocks.appendAssumeCapacity(box);
        }
        cache.generation = self.generation;
        cache.eye = eye;
        return cache.blocks.constSlice();
    }

    pub fn crossesMist(self: *const Arena, a: V, b: V) bool {
        for (self.gates()) |gate| {
            if (gate.fog == null) continue;
            const panel = gate.panel() orelse continue;
            var t = Interval{};
            if (t.solid(a, b, panel)) return true;
        }
        return false;
    }

    pub fn clearStrike(self: *Arena, a: V, b: V) bool {
        return self.clearStrikeExceptBridge(a, b, null);
    }

    pub fn clearStrikeExceptBridge(self: *Arena, a: V, b: V, ignored_bridge: ?usize) bool {
        self.ensureTrunks();
        const layout = self.loaded_layout;
        var trunks = layout.treesNear(a, b, self.max_trunk_reach);
        while (trunks.next()) |i| {
            const tree = layout.trees.constSlice()[i];
            const limb = &self.trunk_profiles[i];
            const reach = self.trunk_reach[i];
            if (!segmentNear(a, b, tree.x, tree.z, reach, reach)) continue;
            for (limb.nodes[0 .. limb.len - 1], limb.nodes[1..limb.len]) |first, second| {
                if (first.p.y == second.p.y) continue;
                const lo, const hi = if (first.p.y < second.p.y) .{ first, second } else .{ second, first };
                var t = Interval{};
                if (!t.slab(a.y, b.y, lo.p.y, hi.p.y)) continue;
                const fa = (a.y - lo.p.y) / (hi.p.y - lo.p.y);
                const fb = (b.y - lo.p.y) / (hi.p.y - lo.p.y);
                const ax = a.x - std.math.lerp(lo.p.x, hi.p.x, fa);
                const az = a.z - std.math.lerp(lo.p.z, hi.p.z, fa);
                const bx = b.x - std.math.lerp(lo.p.x, hi.p.x, fb);
                const bz = b.z - std.math.lerp(lo.p.z, hi.p.z, fb);
                if (t.octagon(ax, az, bx, bz, std.math.lerp(lo.r, hi.r, fa), std.math.lerp(lo.r, hi.r, fb))) return false;
            }
        }
        for (self.bridges(), 0..) |span, i| {
            if (ignored_bridge == i) continue;
            const reach = span.collisionReach() + touch_eps;
            if (!segmentNear(a, b, span.root.x, span.root.z, reach, reach)) continue;
            if (bridgeContact(a, b, span.collisionPose(), 0) != null) return false;
        }
        for (self.loaded_layout.gates.constSlice()) |gate| {
            for (gate.solids().constSlice()) |box| {
                var t = Interval{};
                if (t.solid(a, b, box)) return false;
            }
        }
        var near = layout.blocksNear(a, b, 0);
        near.skipBelow(layout.first_solid_box);
        while (near.next()) |i| {
            var t = Interval{};
            if (t.solid(a, b, layout.blocks.constSlice()[i])) return false;
        }
        var nearby_ruins = layout.ruinsNear(a, b, 0);
        while (nearby_ruins.next()) |i| {
            const ruin = &layout.ruins.constSlice()[i];
            var bounds = Interval{};
            if (!bounds.footprint(a, b, ruin.bounds, 0, 0)) continue;
            const la = ruin.site.unpose(a);
            const lb = ruin.site.unpose(b);
            for (ruin.fabric.stones[0..ruin.fabric.count]) |stone| if (hitsStone(la, lb, stone)) return false;
        }
        const strike = terrain.Rect.spanning(a, b);
        var fires = Layout.nearIn(&layout.brazier_cells, layout.braziers.len, a, b, 0);
        while (fires.next()) |i_fire| {
            const brazier = &layout.braziers.constSlice()[i_fire];
            if (!strike.overlaps(brazier.strike_bounds)) continue;
            const start = brazier.local(a);
            const end = brazier.local(b);
            var t = Interval{};
            if (brazier.kind != .brazier) {
                const head = brazier.torchHead();
                const half = Brazier.torch_strike_half;
                const za = start.z - brazier.torchShaftZ(start.y);
                const zb = end.z - brazier.torchShaftZ(end.y);
                if (t.slab(start.y, end.y, brazier.torchFoot().y, head.y) and t.slab(start.x, end.x, -half, half) and
                    t.slab(za, zb, -half, half)) return false;
                continue;
            }
            if (!t.slab(start.y, end.y, floor_y, brazier_lip_y)) continue;
            const half_angle: f32 = @as(f32, std.math.pi) / brazier_sides;
            const ra = arena_props.brazierRadiusAt(start.y) * calc.apothem(brazier_sides);
            const rb = arena_props.brazierRadiusAt(end.y) * calc.apothem(brazier_sides);
            for (0..brazier_sides) |i| {
                const angle = half_angle * @as(f32, @floatFromInt(2 * i));
                const nx = @cos(angle);
                const nz = @sin(angle);
                const da = start.x * nx + start.z * nz - ra;
                const db = end.x * nx + end.z * nz - rb;
                if (!t.clip(da, db)) break;
            } else return false;
        }
        return self.clearOfGround(a, b);
    }

    fn clearOfGround(self: *const Arena, a: V, b: V) bool {
        const ground = self.groundMap();
        if (ground.flat) return @min(a.y, b.y) >= floor_y - ground_skin;
        if (a.y < self.floorAt(a.x, a.z) - ground_skin) return false;
        var line = terrain.March.init(.{ a.x, a.z }, .{ b.x, b.z });
        line.n += 1; // Strike rays also sample the far end of a vertical segment.
        while (line.nextFraction()) |t| {
            if (std.math.lerp(a.y, b.y, t) < self.floorAt(std.math.lerp(a.x, b.x, t), std.math.lerp(a.z, b.z, t)) - ground_skin) return false;
        }
        return true;
    }

    fn clearWalk(self: *const Arena, a: V, b: V) bool {
        return clearWalkIn(self.loaded_layout, a, b);
    }

    pub fn startPursuits(self: *Arena) void {
        self.navigation.refill();
    }

    pub fn pursuitTarget(self: *Arena, from: V, to: V, ladders: bool, pursuit: ?*Pursuit) V {
        return self.navigation.pursuitTarget(self.loaded_layout, self.groundMap(), from, to, ladders, pursuit);
    }

    pub fn settle(self: *const Arena, pos: *V, fall: *f32, dt: f32) void {
        const floor = self.walkingHeight(pos.*);
        if (fall.* == 0 and pos.y - floor <= terrain.stride_reach) {
            pos.y = floor;
            return;
        }
        fall.* += terrain.gravity * dt;
        pos.y -= fall.* * dt;
        if (pos.y <= floor) {
            pos.y = floor;
            fall.* = 0;
        }
    }

    pub fn ladderStart(self: *const Arena, pos: V, heading: V) ?Climb {
        return self.ladderAt(pos, heading);
    }

    pub fn ladderReach(self: *const Arena, pos: V) ?Climb {
        return self.ladderAt(pos, null);
    }

    fn ladderAt(self: *const Arena, pos: V, heading: ?V) ?Climb {
        for (self.groundMap().ladders.constSlice(), 0..) |l, i| {
            if (!l.usable) continue;
            const end = ladderEnd(l, pos, heading) orelse continue;
            return .{ .ladder = @intCast(i), .t = if (end == .foot) 0 else 1, .up = end == .foot };
        }
        return null;
    }

    pub fn ladderToDrop(self: *const Arena, pos: V) ?usize {
        for (self.groundMap().ladders.constSlice(), 0..) |l, i| {
            if (l.droppable() and ladderEnd(l, pos, null) == .top) return i;
        }
        return null;
    }

    fn ladderEnd(l: terrain.Ladder, pos: V, heading: ?V) ?enum { foot, top } {
        const along = (pos.x - l.x) * l.dx + (pos.z - l.z) * l.dz;
        const across = @abs((pos.x - l.x) * l.dz - (pos.z - l.z) * l.dx);
        const into = if (heading) |direction| direction.x * l.dx + direction.z * l.dz else 0;
        if (across > ladder_reach) return null;
        if (@abs(pos.y - l.low) < terrain.climb and along > -ladder_mount_foot and along <= 0 and (heading == null or into > ladder_mount_facing)) return .foot;
        if (@abs(pos.y - l.high) < terrain.climb and along >= 0 and along < ladder_mount_top and (heading == null or into < -ladder_mount_facing)) return .top;
        return null;
    }

    pub fn climbStep(self: *const Arena, c: *Climb, pos: *V, face: *V, dt: f32) bool {
        const ground = self.groundMap();
        if (c.ladder >= ground.ladders.len) return true;
        const l = ground.ladders.constSlice()[c.ladder];
        const rate = terrain.climb_speed / (l.high - l.low) * dt;
        const next = std.math.clamp(if (c.up) c.t + rate else c.t - rate, 0, 1);
        const done = if (c.up) next == 1 else next == 0;
        const exit = l.endpoint(if (c.up) .top else .foot);
        if (done and !clearOfProps(self.loaded_layout, ground, exit)) {
            if (clearOfProps(self.loaded_layout, ground, l.endpoint(if (c.up) .foot else .top))) c.up = !c.up;
            return false;
        }
        c.t = next;
        pos.* = l.endpoint(.foot);
        pos.y = std.math.lerp(l.low, l.high, c.t);
        face.* = v(l.dx, 0, l.dz);
        if (done) pos.* = exit;
        return done;
    }
};

const gpa = std.heap.page_allocator;

const Recipes = @import("generation.zig").Recipes;

fn treeContact(p: V, tree: Tree, radius: f32) V {
    const r = tree.footRadius();
    if (@abs(p.x - tree.x) >= r + radius or @abs(p.z - tree.z) >= r + radius) return p;
    var foot: [wood.rim.len]terrain.Point = undefined;
    // Reverse the rim for polygonContact's clockwise winding, preserving its first edge.
    for (&foot, 0..) |*q, i| {
        const corner = tree.rimPoint(wood.rim.len - i);
        q.* = .{ corner.x, corner.z };
    }
    var out = p;
    _ = terrain.polygonContact(&out.x, &out.z, radius, &foot);
    return out;
}

fn pushFromBox(p: *V, box: Block, radius: f32) bool {
    if (!box.near(p.x, p.z, radius)) return false;
    const local = box.local(p.x, p.z);
    var x = local.x;
    var z = local.y;
    if (!terrain.pushOut(&x, &z, radius, .{ .x0 = -box.w, .x1 = box.w, .z0 = -box.d, .z1 = box.d })) return false;
    const back = box.world(x, z);
    p.x = back.x;
    p.z = back.y;
    return true;
}

fn pushFromOverhead(c: *const Layout, p: *V, feet: f32, radius: f32, passage: ?usize) bool {
    var pushed = false;
    for (c.gates.constSlice(), 0..) |gate, i| {
        const box = (if (passage == i) gate.lintel() else gate.overhead()) orelse continue;
        if (Gate.spansBody(box, feet) and pushFromBox(p, box, radius)) pushed = true;
    }
    var uneven = c.uneven_ruins.iterator(.{});
    while (uneven.next()) |i| {
        const ruin = &c.ruins.constSlice()[i];
        if (!ruin.bounds.near(p.x, p.z, radius)) continue;
        for (0..ruin.fabric.count) |index| {
            const box = ruin.bodyBox(index, feet) orelse continue;
            if (pushFromBox(p, box, radius)) pushed = true;
        }
    }
    return pushed;
}

const Supported = struct { pos: V, deck: ?f32 };

fn avoidProps(c: *const Layout, ground: *const terrain.Ground, point: V, from: V, radius: f32) ?Supported {
    var p = point;
    var corrected = false;
    for (c.bridges.constSlice()) |span| {
        if (span.blocksHead(v(p.x, from.y, p.z), radius)) return null;
        span.slideAlongRail(from, &p, radius);
        if (span.landed()) continue;
        const center = span.trunkCenter();
        if (terrain.pushFrom(&p.x, &p.z, center.x, center.z, radius + span.half_width)) corrected = true;
    }
    var deck = bridgeSupport(c, p, from.y);
    var braziers = c.braziersNear(p, radius);
    while (braziers.next()) |i| {
        const b = &c.braziers.constSlice()[i];
        var clear = p;
        if (!terrain.pushFrom(&clear.x, &clear.z, b.contact.x, b.contact.z, radius + b.radius)) continue;
        if (!b.blocksWalk(.{ .deck = deck, .on = .{ .ground = ground, .at = from } })) continue;
        p = clear;
        corrected = true;
        deck = bridgeSupport(c, p, from.y);
        if (braziers.all == null) {
            braziers = c.braziersNear(p, radius);
            braziers.skipBelow(i + 1);
        }
    }
    // Requery after each push because the body's neighbors can change.
    var trees = c.treesNear(p, p, radius);
    while (trees.next()) |i| {
        if (arena_bits.isSet(&c.buried_trunks.masks, i)) continue;
        const contact = treeContact(p, c.trees.constSlice()[i], radius);
        if (p.x == contact.x and p.z == contact.z) continue;
        corrected = true;
        p = contact;
        deck = bridgeSupport(c, p, from.y);
        trees = c.treesNear(p, p, radius);
        trees.skipBelow(i + 1);
    }
    if (pushFromOverhead(c, &p, deck orelse from.y, radius, null)) {
        corrected = true;
        deck = bridgeSupport(c, p, from.y);
    }
    var blocks = c.blocksNear(p, p, radius);
    while (blocks.next()) |i| {
        if (arena_bits.isSet(&c.uneven_ruin_blocks.masks, i)) continue;
        const box = c.blocks.constSlice()[i];
        var clear = p;
        if (!pushFromBox(&clear, box, radius)) continue;
        if (!(Stance{ .deck = deck, .on = .{ .ground = ground, .at = from } }).meets(box.top, box.x, box.z)) continue;
        p = clear;
        deck = bridgeSupport(c, p, from.y);
        corrected = true;
        blocks = c.blocksNear(p, p, radius);
        blocks.skipBelow(i + 1);
    }
    if (corrected and !clearOfPropsAbove(c, ground, v(p.x, from.y, p.z), deck, radius)) return null;
    return .{ .pos = p, .deck = deck };
}

fn clearOfProps(c: *const Layout, ground: *const terrain.Ground, p: V) bool {
    return clearOfPropsAbove(c, ground, p, null, actor_radius);
}

fn closeLadders(ground: *terrain.Ground, layout: *const Layout) bool {
    return ground.closeLadders(layout, clearOfProps);
}

fn fitsIn(c: *const Layout, ground: *const terrain.Ground, p: V, radius: f32, passage: ?usize) bool {
    if (!c.floor.inset(radius).contains(p.x, p.z)) return false;
    const deck = bridgeSupport(c, p, p.y);
    if (deck) |y| {
        if (!ground.clearsAboveWithRadius(p.x, p.z, y, radius)) return false;
    } else if (!ground.fitsBodyWithRadius(p.x, p.z, p.y, radius)) return false;
    return clearExceptPassage(c, ground, p, deck, radius, passage);
}

fn startNear(c: *const Layout, ground: *const terrain.Ground, target: V) ?V {
    return startIn(c, ground, target) orelse nearestGroundIn(c, ground, target);
}

fn nearestGroundIn(c: *const Layout, ground: *const terrain.Ground, target: V) ?V {
    return nearestWhere(c, ground, target, {}, null);
}

fn nearestWhere(c: *const Layout, ground: *const terrain.Ground, target: V, context: anytype, comptime allow: ?fn (@TypeOf(context), V) bool) ?V {
    const floor = ground.floor();
    const bounds = terrain.Window.floor(floor.hx, floor.hz);
    var radius: f32 = 4 * terrain.cell;
    while (true) : (radius *= 2) {
        const nearby = if (std.math.isInf(radius)) bounds else terrain.Window.around(target.x, target.z, radius, radius).clip(bounds);
        const full = std.meta.eql(nearby, bounds);
        const limit = if (full) std.math.inf(f32) else radius * radius;
        if (nearestInWindow(c, ground, target, nearby, limit, context, allow)) |p| return p;
        if (full) return null;
    }
}

fn nearestInWindow(c: *const Layout, ground: *const terrain.Ground, target: V, window: terrain.Window, limit: f32, context: anytype, comptime allow: ?fn (@TypeOf(context), V) bool) ?V {
    var cells = window.cells();
    var best: ?V = null;
    var distance = limit;
    while (cells.next()) |index| {
        const x, const z = terrain.center(index);
        const d = distSquaredXZ(v(x, 0, z), target);
        if (d >= distance) continue;
        var pos = v(x, ground.rise(x, z), z);
        if (allow != null) {
            if (bridgeSupport(c, pos, target.y)) |deck| pos.y = @max(pos.y, deck);
        }
        if (!fitsIn(c, ground, pos, actor_radius, null)) continue;
        if (allow) |accept| if (!accept(context, pos)) continue;
        best = pos;
        distance = d;
    }
    return best;
}

fn clearOfPropsAbove(c: *const Layout, ground: *const terrain.Ground, p: V, deck: ?f32, radius: f32) bool {
    return clearExceptPassage(c, ground, p, deck, radius, null);
}

fn clearExceptPassage(c: *const Layout, ground: *const terrain.Ground, p: V, deck: ?f32, radius: f32, passage: ?usize) bool {
    if (!nav.clearWalkAbove(c, p, p, .{ .deck = deck, .on = .{ .ground = ground, .at = p } }, radius)) return false;
    var at = p;
    const feet = deck orelse p.y;
    if (pushFromOverhead(c, &at, feet, radius - touch_eps, passage)) return false;
    for (c.bridges.constSlice()) |span| {
        if (span.blocksHead(p, radius - touch_eps)) return false;
        if (span.landed()) continue;
        const limit = radius + span.half_width - touch_eps;
        if (distSquaredXZ(p, span.trunkCenter()) < limit * limit) return false;
    }
    var trees = c.treesNear(p, p, radius);
    while (trees.next()) |i| {
        if (!arena_bits.isSet(&c.buried_trunks.masks, i) and distSquaredXZ(treeContact(p, c.trees.constSlice()[i], radius), p) > touch_eps * touch_eps) return false;
    }
    return true;
}

fn startIn(c: *const Layout, ground: *const terrain.Ground, target: V) ?V {
    if (c.walkable().contains(target.x, target.z)) {
        if (bridgeSupport(c, target, target.y)) |deck| {
            const p = v(target.x, deck, target.z);
            const tolerance = for (c.bridges.constSlice()) |span| {
                if (span.planks != null and span.support(p.x, p.z, target.y) == deck) break bridge.max_flex + touch_eps;
            } else touch_eps;
            if (@abs(deck - target.y) <= tolerance and
                ground.clearsAboveWithRadius(p.x, p.z, p.y, actor_radius) and
                clearOfPropsAbove(c, ground, p, deck, actor_radius)) return p;
        }
    }
    var x = target.x;
    var z = target.z;
    c.walkable().clamp(&x, &z);
    const start = v(x, ground.rise(x, z), z);
    var p = moveStep(c, ground, start, start, actor_radius);
    p.y = ground.rise(p.x, p.z);
    if (!ground.fitsBody(p.x, p.z, p.y) or !clearOfProps(c, ground, p)) return null;
    return p;
}

fn displaced(a: V, b: V) bool {
    return @abs(a.x - b.x) + @abs(a.z - b.z) > touch_eps;
}

fn moveStep(c: *const Layout, ground: *const terrain.Ground, from: V, next: V, radius: f32) V {
    if (settledStep(c, ground, from, next, radius)) |settled| return settled;
    const reach = distXZ(from, next) + touch_eps;
    for ([_]V{ v(next.x, next.y, from.z), v(from.x, next.y, next.z) }) |along| {
        const settled = settledStep(c, ground, from, along, radius) orelse continue;
        if (distXZ(from, settled) <= reach) return settled;
    }
    return from;
}

fn settledStep(c: *const Layout, ground: *const terrain.Ground, from: V, next: V, radius: f32) ?V {
    const step = slide(c, ground, from, next, radius) orelse Supported{ .pos = from, .deck = bridgeSupport(c, from, from.y) };
    if (step.deck != null) return step.pos;
    return landing(c, ground, from, step.pos, radius);
}

fn bridgeSupport(c: *const Layout, p: V, height: f32) ?f32 {
    var support: ?f32 = null;
    for (c.bridges.constSlice()) |span| if (span.support(p.x, p.z, height)) |y| {
        support = if (support) |other| @max(other, y) else y;
    };
    return support;
}

fn landing(c: *const Layout, ground: *const terrain.Ground, from: V, p: V, radius: f32) ?V {
    const land = ground.rise(p.x, p.z);
    if (land >= from.y or ground.fitsBodyWithRadius(p.x, p.z, land, radius)) {
        if (land != from.y and !clearOfPropsAbove(c, ground, v(p.x, land, p.z), null, radius)) return null;
        return p;
    }
    var q = p;
    if (!ground.push(&q.x, &q.z, radius, land + terrain.climb)) return null;
    c.floor.inset(radius).clamp(&q.x, &q.z);
    const settled = ground.rise(q.x, q.z);
    if (@abs(settled - land) > terrain.stride_reach) return null;
    if (!ground.fitsBodyWithRadius(q.x, q.z, settled, radius)) return null;
    if (!clearOfPropsAbove(c, ground, v(q.x, settled, q.z), null, radius)) return null;
    return q;
}

fn slide(c: *const Layout, ground: *const terrain.Ground, from: V, next: V, radius: f32) ?Supported {
    var support = avoidProps(c, ground, next, from, radius) orelse return null;
    var p = support.pos;
    const walkable = c.floor.inset(radius);
    if (support.deck) |deck| {
        if (!walkable.contains(p.x, p.z) or !ground.clearsAboveWithRadius(p.x, p.z, deck, radius)) return null;
        return support;
    }
    if (!ground.flat) {
        const props = p;
        const clear = ground.push(&p.x, &p.z, radius, from.y + terrain.climb);
        for (c.bridges.constSlice()) |span| {
            if (span.support(from.x, from.z, from.y) == null) continue;
            const local = span.local(p.x, p.z);
            const past_end = local.y < 0 or local.y > span.run;
            if (clear and !displaced(props, p)) {
                const delta = local.subtract(span.local(from.x, from.z));
                if (past_end or @abs(delta.x) >= @abs(delta.y)) break;
                const ahead = calc.offsetXZ(p, calc.dirXZ(from, p), radius);
                if (!ground.touchesDeepWater(from, radius) and !ground.touchesDeepWater(ahead, radius)) break;
            }
            const reach = distXZ(from, next) + touch_eps;
            const edge = span.slideAlongEdge(props);
            const edge_in_reach = distXZ(from, edge) <= reach;
            if (clear and (!edge_in_reach or past_end) and distXZ(from, p) <= reach) break;
            if (!edge_in_reach) return null;
            const deck = span.support(edge.x, edge.z, from.y) orelse return null;
            if (!fitsIn(c, ground, edge, radius, null)) return null;
            return .{ .pos = edge, .deck = deck };
        }
        if (!clear and !ground.fitsBodyWithRadius(p.x, p.z, from.y, radius)) return null;
        if (props.x != next.x or props.z != next.z or props.x != p.x or props.z != p.z) {
            const again = avoidProps(c, ground, p, from, radius) orelse return null;
            if (displaced(again.pos, p)) {
                if (!ground.fitsBodyWithRadius(again.pos.x, again.pos.z, from.y, radius)) return null;
                p = again.pos;
            }
            support = again;
        }
    }
    if (!walkable.contains(p.x, p.z)) {
        walkable.clamp(&p.x, &p.z);
        if (!ground.fitsBodyWithRadius(p.x, p.z, from.y, radius)) return null;
        if (!clearOfPropsAbove(c, ground, v(p.x, from.y, p.z), null, radius)) return null;
    }
    if (support.pos.x == p.x and support.pos.z == p.z) return support;
    return .{ .pos = p, .deck = bridgeSupport(c, p, from.y) };
}

// A negative signed distance lies inside a convex solid's face.
pub const Interval = struct {
    low: f32 = 0,
    high: f32 = 1,

    fn clip(interval: *Interval, a: f32, b: f32) bool {
        if (a > 0 and b > 0) return false;
        if ((a > 0) != (b > 0)) {
            const t = a / (a - b);
            if (a > 0) interval.low = @max(interval.low, t) else interval.high = @min(interval.high, t);
        }
        return interval.low <= interval.high;
    }

    pub fn slab(t: *Interval, a: f32, b: f32, lo: f32, hi: f32) bool {
        return t.clip(lo - a, lo - b) and t.clip(a - hi, b - hi);
    }

    const ProfilePadding = struct { x_axis: V, y_axis: V, scale_gradient: V, radius: f32 };

    fn clipProfile(t: *Interval, profile: []const rl.Vector2, a: rl.Vector2, b: rl.Vector2, scale_a: f32, scale_b: f32, comptime winding: enum { cw, ccw }, padding: ?ProfilePadding) bool {
        const sign: f32 = if (winding == .cw) -1 else 1;
        for (profile, 0..) |u, i| {
            const edge = profile[(i + 1) % profile.len].subtract(u);
            const da = edge.y * (a.x - u.x * scale_a) - edge.x * (a.y - u.y * scale_a);
            const db = edge.y * (b.x - u.x * scale_b) - edge.x * (b.y - u.y * scale_b);
            const margin = if (padding) |pad| horizontal: {
                const scale = edge.y * u.x - edge.x * u.y;
                const normal = pad.x_axis.scale(edge.y).subtract(pad.y_axis.scale(edge.x)).subtract(pad.scale_gradient.scale(scale));
                break :horizontal pad.radius * lengthXZ(normal);
            } else 0;
            if (!t.clip(sign * da - margin, sign * db - margin)) return false;
        }
        return true;
    }

    fn band(t: *Interval, pa: f32, pb: f32, ra: f32, rb: f32) bool {
        return t.clip(pa - ra, pb - rb) and t.clip(-pa - ra, -pb - rb);
    }

    pub fn rectangle(t: *Interval, a: V, b: V, x: f32, z: f32, w: f32, d: f32) bool {
        return t.slab(a.x, b.x, x - w, x + w) and t.slab(a.z, b.z, z - d, z + d);
    }

    pub fn footprint(t: *Interval, a: V, b: V, box: Block, pad_w: f32, pad_d: f32) bool {
        const la = box.local(a.x, a.z);
        const lb = box.local(b.x, b.z);
        return t.slab(la.x, lb.x, -box.w - pad_w, box.w + pad_w) and t.slab(la.y, lb.y, -box.d - pad_d, box.d + pad_d);
    }

    fn solid(t: *Interval, a: V, b: V, box: Block) bool {
        return t.footprint(a, b, box, 0, 0) and t.slab(a.y, b.y, box.bottom, box.top);
    }

    pub fn octagon(t: *Interval, ax: f32, az: f32, bx: f32, bz: f32, ra: f32, rb: f32) bool {
        for (wood.normals) |n| if (!t.band(ax * n.x + az * n.z, bx * n.x + bz * n.z, ra, rb)) return false;
        return true;
    }
};

pub fn segmentNear(a: V, b: V, x: f32, z: f32, rx: f32, rz: f32) bool {
    return @min(a.x, b.x) <= x + rx and @max(a.x, b.x) >= x - rx and
        @min(a.z, b.z) <= z + rz and @max(a.z, b.z) >= z - rz;
}

pub fn segmentNearBox(a: V, b: V, box: Block, pad: f32) bool {
    return segmentNear(a, b, box.x, box.z, box.extentX() + pad, box.extentZ() + pad);
}

const clear_sight: f32 = 1;
const blocked_sight: f32 = 0;

fn bridgeContact(a: V, b: V, pose: bridge.Pose, radius: f32) ?Interval {
    var t = Interval{};
    if (pose.span.planks != null) {
        const s = pose.span;
        if (!s.usable) return null;
        const from = s.local(a.x, a.z);
        const to = s.local(b.x, b.z);
        if (!t.slab(from.x, to.x, -s.half_width - radius, s.half_width + radius)) return null;
        var hit: ?Interval = null;
        for (0..s.pieces()) |i| {
            const lo, const hi = s.section(i) orelse continue;
            var piece = t;
            if (!piece.slab(from.y, to.y, lo * s.run - radius, hi * s.run + radius)) continue;
            const line = s.deckLine(lo, hi);
            const grade = line.grade;
            const y = line.intercept;
            const pad = @abs(grade) * radius;
            if (!piece.slab(a.y - y - grade * from.y, b.y - y - grade * to.y, -bridge.plank_depth - pad, pad)) continue;
            if (hit == null or piece.high > hit.?.high) hit = piece;
        }
        return hit;
    }
    const la = pose.local(a);
    const lb = pose.local(b);
    const axial_pad = radius * lengthXZ(pose.axis);
    if (!t.slab(la.z, lb.z, -axial_pad, pose.length + axial_pad)) return null;
    const wa = pose.span.widthAt(la.z / pose.length);
    const wb = pose.span.widthAt(lb.z / pose.length);
    const padding: ?Interval.ProfilePadding = if (radius == 0) null else .{
        .x_axis = x_axis: {
            const across = pose.span.turn.apply(1, 0);
            break :x_axis v(across.x, 0, across.y);
        },
        .y_axis = pose.up,
        .scale_gradient = pose.axis.scale((pose.span.widthAt(1) - pose.span.widthAt(0)) / pose.length),
        .radius = radius,
    };
    return if (t.clipProfile(&bridge.profile, .init(la.x, la.y), .init(lb.x, lb.y), wa, wb, .cw, padding)) t else null;
}

fn hitsStone(a: V, b: V, s: masonry.Stone) bool {
    var t = Interval{};
    const la = s.local(a.x, a.z);
    const lb = s.local(b.x, b.z);
    if (!t.slab(la.across, lb.across, -s.depth, s.depth)) return false;
    return t.clipProfile(&s.profile, .init(la.along, a.y), .init(lb.along, b.y), 1, 1, .ccw, null);
}

pub const Climb = struct {
    ladder: std.math.IntFittingRange(0, terrain.max_ladders - 1),
    // 0 at the foot, 1 at the top.
    t: f32,
    up: bool,

    pub const Pose = struct {
        weight: f32 = 0,
        travel: f32 = 0,

        pub fn rungOffset(p: Pose, side: f32) f32 {
            const spacing = terrain.Ladder.rung_spacing;
            const lead = spacing / 4;
            const phase = @mod(p.travel + lead + (if (side > 0) spacing else 0), 2 * spacing);
            return floor_y + terrain.Ladder.first_rung + terrain.Ladder.rung_thickness / 2 + lead - phase + 2 * spacing * ease(phase, spacing, 2 * spacing);
        }

        pub fn rung(p: Pose, side: f32, k: f32) f32 {
            return k * terrain.Ladder.rung_spacing + p.rungOffset(side);
        }
    };

    pub fn pose(climb: ?Climb, scene: *Arena) Pose {
        const c = climb orelse return .{};
        const ladders = &scene.groundMap().ladders;
        if (c.ladder >= ladders.len) return .{};
        const ladder = ladders.constSlice()[c.ladder];
        const travel = c.t * (ladder.high - ladder.low);
        const remaining = (1 - c.t) * (ladder.high - ladder.low);
        return .{
            .weight = ease(@min(travel, remaining), 0, 0.25),
            .travel = travel,
        };
    }
};

const ladder_reach: f32 = 0.45;
const ladder_mount_foot = actor_radius + 0.2;
const ladder_mount_top = actor_radius + 0.3;
const ladder_mount_facing: f32 = 0.6;
const ground_skin: f32 = 0.01;

test {
    _ = buckets;
}

fn nearSomething(random: std.Random, scene: *const Arena) V {
    const layout = scene.loaded_layout;
    const center = switch (random.uintLessThan(u8, 4)) {
        0 => if (layout.blocks.len > 0) blk: {
            const box = layout.blocks.constSlice()[random.uintLessThan(usize, layout.blocks.len)];
            break :blk v(box.x, 0, box.z);
        } else v(0, 0, 0),
        1 => if (layout.trees.len > 0) blk: {
            const t = layout.trees.constSlice()[random.uintLessThan(usize, layout.trees.len)];
            break :blk v(t.x, 0, t.z);
        } else v(0, 0, 0),
        2 => if (layout.braziers.len > 0) layout.braziers.constSlice()[random.uintLessThan(usize, layout.braziers.len)].contact else v(0, 0, 0),
        else => v((random.float(f32) * 2 - 1) * scene.halfX(), 0, (random.float(f32) * 2 - 1) * scene.halfZ()),
    };
    const x = center.x + (random.float(f32) * 2 - 1) * 2.5;
    const z = center.z + (random.float(f32) * 2 - 1) * 2.5;
    return v(x, scene.rise(x, z), z);
}

test "a strike across a wall torch shaft finds it outside the flame's bucket" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .wall_torch, .x = 0, .z = buckets.cell - 0.205 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const layout = scene.loaded_layout;
    const torch = layout.braziers.constSlice()[0];
    try std.testing.expect(torch.contact.z - torch.radius > buckets.cell);
    layout.brazier_cells.build(layout.braziers.constSlice(), Layout.brazierRect);
    try std.testing.expect(layout.brazier_cells.built);
    const a = v(-0.3, 0.84, buckets.cell - 0.03);
    const b = v(0.3, a.y, a.z);
    try std.testing.expect(!scene.clearStrike(a, b));
    layout.brazier_cells.built = false;
    try std.testing.expect(!scene.clearStrike(a, b));
}

test "bucketed collision answers match a full scan on flat and rough maps" {
    for ([_][]const u8{ world.fixture_map, world.cliffs_fixture }) |name| {
        var map = try world.loadBundled(name);
        defer map.deinit();
        const edge = buckets.cell;
        const z = -buckets.cell;
        _ = try map.add(.{ .kind = .brazier, .x = edge - 0.7, .z = z });
        _ = try map.add(.{ .kind = .wall_torch, .x = edge + 0.1, .z = z - 0.05 });
        _ = try map.add(.{ .kind = .standing_torch, .x = edge + 0.1, .z = z + 0.25 });
        const scene = try Arena.create();
        defer scene.destroy();
        try scene.load(&map);
        const indexed = scene.loaded_layout;
        try std.testing.expect(indexed.block_cells.built and indexed.tree_cells.built and indexed.ruin_cells.built);
        indexed.brazier_cells.build(indexed.braziers.constSlice(), Layout.brazierRect);
        try std.testing.expect(indexed.brazier_cells.built);
        const full = try std.testing.allocator.create(Layout);
        defer std.testing.allocator.destroy(full);
        full.* = indexed.*;
        full.block_cells.built = false;
        full.tree_cells.built = false;
        full.brazier_cells.built = false;
        const ground = scene.groundMap();
        const probe = v(edge - 0.5, ground.rise(edge - 0.5, z), z);
        const pushed = avoidProps(indexed, ground, probe, probe, actor_radius);
        try std.testing.expectEqual(avoidProps(full, ground, probe, probe, actor_radius), pushed);
        try std.testing.expect(pushed != null and pushed.?.pos.x > edge and pushed.?.pos.z < z - 0.1);
        var prng = std.Random.DefaultPrng.init(11);
        const random = prng.random();
        for (0..3000) |_| {
            const a = nearSomething(random, scene);
            const b = if (random.boolean()) nearSomething(random, scene) else v(a.x + (random.float(f32) * 2 - 1) * 0.5, a.y, a.z + (random.float(f32) * 2 - 1) * 0.5);
            try std.testing.expectEqual(clearWalkIn(full, a, b), clearWalkIn(indexed, a, b));
            try std.testing.expectEqual(avoidProps(full, ground, a, a, actor_radius), avoidProps(indexed, ground, a, a, actor_radius));
            try std.testing.expectEqual(clearOfProps(full, ground, b), clearOfProps(indexed, ground, b));
            try std.testing.expectEqual(moveStep(full, ground, a, b, actor_radius), moveStep(indexed, ground, a, b, actor_radius));
            try std.testing.expectEqual(nav.Navigation.skirtTrunks(full, a, b), nav.Navigation.skirtTrunks(indexed, a, b));
            const high = v(a.x, a.y + random.float(f32) * 2.5, a.z);
            const low = v(b.x, b.y + random.float(f32) * 2.5, b.z);
            const strike = scene.clearStrike(high, low);
            const floor = scene.flightFloor(high);
            const ruins_built = indexed.ruin_cells.built;
            indexed.block_cells.built = false;
            indexed.tree_cells.built = false;
            indexed.ruin_cells.built = false;
            indexed.brazier_cells.built = false;
            defer {
                indexed.brazier_cells.built = true;
                indexed.block_cells.built = true;
                indexed.tree_cells.built = true;
                indexed.ruin_cells.built = ruins_built;
            }
            try std.testing.expectEqual(strike, scene.clearStrike(high, low));
            try std.testing.expectEqual(floor, scene.flightFloor(high));
        }
    }
}

test "descending strikes stop at a flat floor as they do on a level patch of rough ground" {
    var map = world.World{};
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    const far_cell = terrain.cellAt(4, 4).?;
    for ([_]i8{ 0, 1 }) |level| {
        map.terrain.levels[far_cell] = level;
        try scene.loadEditor(&map);
        try std.testing.expectEqual(level == 0, scene.groundMap().flat);
        const start = v(0, floor_y + 0.5, 0);
        const above = v(0, floor_y + 0.1, 3);
        const below = v(0, floor_y - 0.1, 3);
        try std.testing.expect(scene.clearStrike(start, above));
        try std.testing.expect(!scene.clearStrike(start, below));
        try std.testing.expect(!scene.clearStrike(below, start));
    }
}

test "plank bridge rails block side entry while both ends stay open" {
    var map = try world.parse(
        \\version: 9
        \\at: wood_bridge 0 0 0 w=8 d=2
    );
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    for ([_]f32{ -1, 1 }) |side| {
        const edge = scene.move(v(side * 1.5, 0, 0), v(0, 0, 1));
        try std.testing.expectApproxEqAbs(side * (1 + actor_radius), edge.x, 0.001);
        try std.testing.expectApproxEqAbs(@as(f32, 1), edge.z, 0.001);
        const end = scene.move(v(0, 0, side * 5), v(0, 0, side * 3));
        try std.testing.expectApproxEqAbs(side * 3, end.z, 0.001);
        const corner = scene.move(v(1.1, 0, side * 4.01), v(0.99, 0, side * 3.97));
        try std.testing.expect(corner.x > 1);
        const open = scene.move(v(1.01, 0, side * 4.1), v(0.9, 0, side * 3.99));
        try std.testing.expect(open.x < 1 and @abs(open.z) < 4);
        const through_end = v(0.95, 0, side * 4.01);
        const through_side = v(1.05, 0, side * 3.95);
        try std.testing.expect(scene.move(through_end, through_side).x < 1);
        try std.testing.expect(scene.move(through_side, through_end).x > 1);
    }
}

test "plank bridge rails, strikes and returning footsteps respect the upper and lower routes" {
    var map = try world.loadBundled(world.fixtureName("plank_bridges"));
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const s = scene.bridges()[0];
    const at = s.deck(0, 0.5);
    const edge = scene.move(at, s.deck(2, 0.5));
    try std.testing.expectApproxEqAbs(s.half_width - actor_radius, s.local(edge.x, edge.z).x, 0.001);
    const low = scene.grounded(at);
    try std.testing.expect(scene.clearStrike(low.add(v(0, 1, -2)), low.add(v(0, 1, 2))));
    try std.testing.expect(!scene.clearStrike(at.add(v(0, 1, 0)), low.add(v(0, 1, 0))));
    scene.bridgeFootfall(at);
    _ = scene.advanceBridges(0.1);
    const saved = scene.walkingPoint(at);
    try std.testing.expect(saved.y < at.y);
    scene.restoreBridgeFalls(&.{});
    try std.testing.expectEqual(at, scene.playtestStart(saved).?);
    try std.testing.expectEqual(low, scene.playtestStart(low).?);
}

test "standing and landed bridges obstruct strikes and flight through the trunk" {
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const span = scene.bridges()[0];
    const upright_pose = bridge.Pose.of(span, 0);
    try std.testing.expectApproxEqAbs(upright_pose.point(0, 0, 1).y - floor_y, scene.flightFloor(span.trunkCenter()), touch_eps);
    scene.fellBridge(0);
    _ = scene.advanceBridges(bridge.fall_time / 2);
    const falling = scene.bridges()[0];
    const falling_pose = bridge.Pose.of(falling, falling.fall.?);
    const above_bank = falling_pose.point(0, 0, 0.5);
    try std.testing.expect(scene.flightFloor(above_bank) >= above_bank.y - floor_y);
    try scene.load(&map);
    const x = span.trunkCenter().x;
    const y = floor_y + span.root.y + masonry.body_height / 2;
    const a = v(x, y, span.root.z - 1);
    const b = v(x, y, span.root.z + 1);
    try std.testing.expect(!scene.clearStrike(a, b));
    try std.testing.expect(!scene.clearStrike(b, a));
    try std.testing.expect(scene.clearStrikeExceptBridge(a, b, 0));
    try std.testing.expect(scene.clearStrike(v(x + 2, y, a.z), v(x + 2, y, b.z)));

    scene.fellBridge(0);
    _ = scene.advanceBridges(bridge.fall_time);
    const middle = span.deck(0, 0.5);
    const deck_y = floor_y + middle.y;
    try std.testing.expectApproxEqAbs(middle.y, scene.flightFloor(middle), touch_eps);
    try std.testing.expect(scene.clearStrike(v(middle.x, deck_y + 0.1, middle.z), v(middle.x, deck_y + 1, middle.z)));
    try std.testing.expect(!scene.clearStrike(v(middle.x, deck_y + 1, middle.z), v(middle.x, deck_y - 0.1, middle.z)));
}

test "gate openings block raised walkers where the lintel meets the body" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, 0.5, 5, -3, 3, 1);
    _ = try map.add(.{ .kind = .gate, .x = 0, .z = 0 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);

    const low = v(0, 0, 1);
    try std.testing.expect(scene.fitsAt(v(0, 0, 0), actor_radius));
    try std.testing.expectApproxEqAbs(low.z, scene.move(v(0, 0, -1), low).z, touch_eps);

    const high = v(0.65, terrain.step, 1);
    try std.testing.expect(!scene.fitsAt(v(high.x, high.y, 0), actor_radius));
    try std.testing.expect(scene.move(v(high.x, high.y, -1), high).z < 0);
}

test "an uphill step stops before the raised body reaches arch stones" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -0.5, 0.5, 0, 5, 1);
    _ = try map.add(.{ .kind = .ramp, .x = 0, .z = 0, .yaw = 90, .shape = .{ .w = 2, .d = 0.5 } });
    _ = try map.add(.{ .kind = .arch, .x = -0.55, .z = 0, .shape = .{ .w = 3, .d = 0.44, .top = 3.7 } });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);

    const from = v(0, scene.rise(0, -0.77), -0.77);
    const to = v(0, scene.rise(0, -0.72), -0.72);
    try std.testing.expect(to.y > from.y);
    try std.testing.expect(scene.fitsAt(from, actor_radius));
    try std.testing.expect(!scene.fitsAt(to, actor_radius));
    try std.testing.expectEqual(from, scene.move(from, v(to.x, from.y, to.z)));
}

test "an overhead wall leaves the low bank open to movement and sight" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -4, 0, -3, 3, 1);
    _ = try map.add(.{ .kind = .wall, .x = -0.25, .z = 0, .shape = .{ .w = 2, .d = 0.44, .top = 2 } });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);

    const from = v(1, 0, -1);
    const to = v(1, 0, 1);
    try std.testing.expect(scene.fitsAt(v(1, 0, 0), actor_radius));
    try std.testing.expectApproxEqAbs(to.z, scene.move(from, to).z, touch_eps);
    try std.testing.expectEqual(to, scene.pursuitTarget(from, to, false, null));
    try std.testing.expectEqual(@as(usize, 0), scene.sightBlocksAt(masonry.body_height, .observer).len);
}

test "a prop beyond a clear dry bank does not steer a step back onto the bridge" {
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    _ = try map.add(.{ .kind = .chest, .x = 4.2, .z = -1.75 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    scene.fellBridge(0);
    _ = scene.advanceBridges(bridge.fall_time);
    const pond = scene.bridges()[0];
    const from = v(3.12, pond.tip.y, -1.97);
    const to = from.add(v(0.03, 0, 0.02));
    try std.testing.expect(pond.support(from.x, from.z, from.y) != null);
    try std.testing.expect(pond.support(to.x, to.z, to.y) == null);
    try std.testing.expectEqual(to, scene.move(from, to));
}

test "a bridge allows a shore slide off the end and a drop into a dry trench" {
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    for ([_]f32{ 2.75, 3.25, 3.75, 4.25 }) |x| {
        const cell = terrain.cellAt(x, -1.75).?;
        map.terrain.levels[cell] = -1;
        map.terrain.water[cell] = 0;
    }
    const scene = try Arena.create();
    defer scene.destroy();
    map.placements.items[0].z = -2.875;
    try scene.load(&map);
    scene.fellBridge(0);
    scene.fellBridge(1);
    _ = scene.advanceBridges(bridge.fall_time);
    const pond = scene.bridges()[0];
    const trench = scene.bridges()[1];
    try std.testing.expect(pond.landed() and trench.landed());
    const foot = pond.tip.add(v(-0.01, 0, 0.515));
    const toward = foot.add(v(0.03, 0, 0.02));
    const exit = scene.move(foot, toward);
    try std.testing.expect(exit.x > pond.tip.x and scene.fitsAt(exit, actor_radius));
    try std.testing.expect(distXZ(foot, exit) <= distXZ(foot, toward) + touch_eps);
    const rim = trench.deck(trench.widthAt(0.5) - 0.01, 0.5);
    const drop = scene.move(rim, rim.add(v(0, 0, 0.03)));
    try std.testing.expect(scene.walkingHeight(drop) < rim.y - terrain.climb);
}

test "a landed bridge clears a chest below the deck but still meets one on the deck" {
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const trench = scene.bridges()[1];
    const center = trench.deck(0, 0.5);
    const id = try map.add(.{ .kind = .chest, .x = center.x, .z = center.z });
    for ([_]bool{ false, true }) |raised| {
        map.get(id).?.lift = if (raised) terrain.step else 0;
        try scene.load(&map);
        scene.fellBridge(1);
        _ = scene.advanceBridges(bridge.fall_time);
        for ([_]V{ trench.root, trench.tip }) |bank| {
            const toward = v(center.x, bank.y, center.z);
            const reached = scene.move(bank, toward);
            if (raised) {
                try std.testing.expect(distXZ(reached, toward) >= @import("chest.zig").half_width);
            } else try std.testing.expectApproxEqAbs(center.x, reached.x, touch_eps);
        }
    }
}

test "landed bridges ignore fire fixtures below the deck" {
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const span = scene.bridges()[1];
    const middle = span.deck(0, 0.5);
    const id = try map.add(.{ .kind = .brazier, .x = middle.x, .z = middle.z });
    for ([_]world.Kind{ .brazier, .standing_torch }) |kind| {
        map.get(id).?.kind = kind;
        for ([_]bool{ false, true }) |raised| {
            terrain.paint(&map, middle.x - terrain.cell, middle.x + terrain.cell, middle.z - terrain.cell, middle.z + terrain.cell, if (raised) 0 else -1);
            try scene.load(&map);
            scene.fellBridge(1);
            _ = scene.advanceBridges(bridge.fall_time);
            try std.testing.expect(scene.bridges()[1].landed());
            const fixture = scene.loaded_layout.braziers.constSlice()[0];
            try std.testing.expectEqual(raised, fixture.blocksWalk(.{ .deck = middle.y }));
            try std.testing.expectEqual(!raised, scene.fitsAt(middle, actor_radius));
            const reached = scene.move(span.root, middle);
            try std.testing.expectEqual(!raised, distXZ(reached, middle) <= touch_eps);
        }
    }
}

test "the higher path under an arch meets stone while the lower opening stays clear" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, 0.5, 5, -3, 3, 1);
    terrain.paint(&map, -3, -0.5, -5, -2.5, 1);
    _ = try map.add(.{ .kind = .arch, .x = 0, .z = 0, .shape = .{ .w = 3, .d = 0.44, .top = 4.8 } });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const upper_end = v(1, terrain.step, 1.25);
    const upper_start = v(1, terrain.step, -1.25);
    const lower_end = v(-1, 0, 1.25);
    try std.testing.expect(!scene.fitsAt(v(1, terrain.step, 0), actor_radius));
    try std.testing.expect(scene.move(upper_start, upper_end).z < 0);
    try std.testing.expectApproxEqAbs(lower_end.z, scene.move(v(-1, 0, -1.25), lower_end).z, touch_eps);
    const detour = scene.pursuitTarget(upper_start, upper_end, false, null);
    try std.testing.expect(@abs(detour.x - upper_start.x) > touch_eps and detour.z < 0);
    var walker = upper_start;
    for (0..8) |_| {
        const next = scene.pursuitTarget(walker, upper_end, false, null);
        walker = scene.move(walker, v(next.x, walker.y, next.z));
        if (distXZ(walker, upper_end) <= touch_eps) break;
    }
    try std.testing.expect(distXZ(walker, upper_end) <= touch_eps);
    walker = v(-1, terrain.step, -4);
    for (0..8) |_| {
        const next = scene.pursuitTarget(walker, lower_end, false, null);
        walker = scene.move(walker, v(next.x, walker.y, next.z));
        walker.y = scene.walkingHeight(walker);
        if (distXZ(walker, lower_end) <= touch_eps) break;
    }
    try std.testing.expect(distXZ(walker, lower_end) <= touch_eps);
}

test "observers at two eye heights keep both sight sections between calls" {
    var map = try world.loadBundled(world.cliffs_fixture);
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const low = scene.loaded_layout.lowest_sight_block + 0.1;
    const high = low + 1.7;
    const first = scene.sightBlocksAt(low, .observer);
    const second = scene.sightBlocksAt(high, .observer);
    try std.testing.expect(std.math.isFinite(low) and first.ptr != second.ptr);
    for (0..3) |_| {
        try std.testing.expectEqual(first.ptr, scene.sightBlocksAt(low, .observer).ptr);
        try std.testing.expectEqual(second.ptr, scene.sightBlocksAt(high, .observer).ptr);
    }
    try std.testing.expectEqual(low, scene.sight_sections[0].eye);
    try std.testing.expectEqual(high, scene.observer_spare.eye);
    try std.testing.expectEqual(first.ptr, scene.sightBlocksAt(high + 0.5, .observer).ptr);
    try std.testing.expectEqual(high, scene.observer_spare.eye);
}

test "sight follows the arch opening below standing body height" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .arch, .x = 0, .z = 0, .shape = .{ .w = 1.7, .d = 0.46, .top = 2.2 } });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.loadEditor(&map);
    const from = v(0, 0, -3);
    const to = v(0, 0, 3);
    const sight = scene.sight();
    try std.testing.expectEqual(@as(f32, 1), sight.sightTransmission(from, to).object);
    try std.testing.expectEqual(@as(f32, 0), sight.atEye(1.9, .observer).transmission(from, to).object);
}

test "a ladder needs room to step off on the floor before a body can mount or route over it" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{ .floor_w = 8, .floor_d = 8 };
    defer w.deinit();
    _ = try w.add(.{ .kind = .ladder, .x = 3.25, .z = 0.25, .yaw = 90 });
    for (0..terrain.side) |j| for (0..terrain.side) |i| {
        const c = terrain.index(i, j);
        if (terrain.center(c)[0] >= 3.5) w.terrain.levels[c] = 1;
    };
    try scene.load(&w);
    const from = v(3.5 - actor_radius, 0, 0.25);
    const goal = v(4 - actor_radius, terrain.step, 0.25);
    try std.testing.expect(scene.ladderStart(from, v(1, 0, 0)) == null);
    try std.testing.expectEqual(from, scene.pursuitTarget(from, goal, true, null));
    w.floor_w = 9;
    try scene.load(&w);
    try std.testing.expect(scene.ladderStart(from, v(1, 0, 0)) != null);
    try std.testing.expect(!std.meta.eql(from, scene.pursuitTarget(from, goal, true, null)));
    const ladder = scene.groundMap().ladders.constSlice()[0];
    for ([_]V{ ladder.endpoint(.foot), ladder.endpoint(.top) }) |at| {
        _ = try w.add(.{ .kind = .pier, .x = at.x, .z = at.z, .shape = .{ .w = 0.5, .d = 0.4, .top = 2 } });
        try scene.load(&w);
        try std.testing.expect(scene.ladderStart(from, v(1, 0, 0)) == null);
        try std.testing.expectEqual(from, scene.pursuitTarget(from, goal, true, null));
        _ = w.placements.pop();
    }
}

test "a landed boulder closes a ladder and a climber returns to its clear end" {
    var map = world.World{};
    defer map.deinit();
    const fixture = @import("game_fixture.zig");
    const z = fixture.cliff_ladder.z;
    _ = try fixture.ladderCliff(&map, false);
    _ = try map.add(.{ .kind = .location, .x = -3, .z = 0, .shape = .{ .w = 1, .d = 1 }, .location_name = world.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = terrain.Ladder.top_standoff, .z = z, .scale = 0.5, .location_name = world.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = -terrain.Ladder.foot_standoff, .z = z, .scale = 0.5, .location_name = world.boundedName("collapse") });
    const area = try Arena.create();
    defer area.destroy();
    try area.load(&map);
    const heading = v(1, 0, 0);
    const from = v(-terrain.Ladder.foot_standoff, 0, z);
    var climb = area.ladderStart(from, heading).?;
    var pos = from;
    var face = heading;
    try std.testing.expect(!area.climbStep(&climb, &pos, &face, 0.1));
    var occupied = OccupiedLadders.initEmpty();
    occupied.set(climb.ladder);
    const landings = area.advanceBouldersWithClimbers(.{ .hero = v(-3, 0, 0), .ladders = occupied }, DropBoulder.fall_time);
    try std.testing.expect(area.hasPendingBoulders());
    try std.testing.expect(landings.isSet(0) and !landings.isSet(1));
    try std.testing.expect(area.ladderStart(from, heading) == null);
    const full_climb = terrain.step / terrain.climb_speed;
    try std.testing.expect(!area.climbStep(&climb, &pos, &face, full_climb));
    try std.testing.expect(area.climbStep(&climb, &pos, &face, full_climb));
    try std.testing.expectEqual(from, pos);
    try std.testing.expect(area.advanceBoulders(v(-3, 0, 0), DropBoulder.fall_time).isSet(1));
    try std.testing.expect(!area.hasPendingBoulders());
    area.resetBoulders();
    try std.testing.expect(area.hasPendingBoulders());
    try std.testing.expect(area.ladderStart(from, heading) != null);
}

test "a raised ladder drops from its top, then carries climbers and routes and stays down on return" {
    var map = world.World{};
    defer map.deinit();
    const fixture = @import("game_fixture.zig");
    const placed = try fixture.ladderCliff(&map, true);
    const area = try Arena.create();
    defer area.destroy();
    try area.load(&map);
    const ladder = area.groundMap().ladders.constSlice()[0];
    const foot = ladder.endpoint(.foot);
    const top = ladder.endpoint(.top);
    const below = v(-3, 0, fixture.cliff_ladder.z);
    const above = v(3, terrain.step, fixture.cliff_ladder.z);
    try std.testing.expectEqual(placed, ladder.id);
    try std.testing.expectEqual(terrain.Ladder.hang_rise, ladder.hang());
    try std.testing.expect(area.ladderReach(foot) == null and area.ladderReach(top) == null);
    try std.testing.expect(area.ladderToDrop(foot) == null);
    try std.testing.expectEqual(@as(?usize, 0), area.ladderToDrop(top));
    try std.testing.expectEqual(below, area.pursuitTarget(below, above, true, null));

    area.dropLadder(0);
    try std.testing.expect(area.ladderToDrop(top) == null);
    try std.testing.expect(!area.advanceLadders(terrain.Ladder.drop_time / 2));
    try std.testing.expectApproxEqAbs(terrain.Ladder.hang_rise * 0.75, area.groundMap().ladders.constSlice()[0].hang(), 1e-5);
    try std.testing.expect(area.ladderReach(foot) == null);
    try std.testing.expect(area.advanceLadders(terrain.Ladder.drop_time / 2));
    try std.testing.expectEqual(@as(f32, 0), area.groundMap().ladders.constSlice()[0].hang());
    try std.testing.expect(area.ladderReach(foot) != null and area.ladderReach(top) != null);
    try std.testing.expect(!std.meta.eql(below, area.pursuitTarget(below, above, true, null)));

    const progress = area.layoutProgress();
    try area.load(&map);
    try std.testing.expect(area.ladderReach(foot) == null);
    _ = try area.loadPlayablePrepared(&map, .{ .target = below, .progress = &progress }, {}, Arena.noMapPrepare);
    try std.testing.expect(area.ladderReach(foot) != null);
    try std.testing.expect(area.ladderToDrop(top) == null);
    area.resetLadders();
    try std.testing.expect(area.ladderReach(foot) == null);
    try std.testing.expectEqual(@as(?usize, 0), area.ladderToDrop(top));
}

test "a prop at a cliff foot blocks the low side and leaves the rim above it open" {
    const low = terrain.levelRise(-1);
    for ([_]world.Kind{ .crate, .brazier }) |kind| {
        var map = world.World{ .floor_w = 16, .floor_d = 16 };
        defer map.deinit();
        terrain.paint(&map, -8, 8, -8, 0, -1);
        _ = try map.add(.{ .kind = kind, .x = 0, .z = -0.3 });
        const scene = try Arena.create();
        defer scene.destroy();
        try scene.load(&map);
        try std.testing.expect(!scene.fitsAt(v(0, low, -0.7), actor_radius));
        try std.testing.expect(scene.fitsAt(v(0, 0, 0.1), actor_radius));
        const along = v(2, 0, 0.1);
        try std.testing.expect(distXZ(along, scene.move(v(-2, 0, 0.1), along)) < touch_eps);
        const rim = v(-0.05, 0, 0.05);
        try std.testing.expectEqual(rim, scene.move(rim, v(rim.x, 0, -0.05)));
        try std.testing.expectEqual(v(0.05, 0, rim.z), scene.move(rim, v(0.05, 0, -0.05)));
        var pos = v(-2, low, -0.75);
        for (0..120) |_| {
            pos = scene.move(pos, v(pos.x + 0.04, low, pos.z));
            try std.testing.expect(scene.fitsAt(pos, actor_radius));
        }
    }
}

test "walking into a narrow gap keeps the body clear of both walls in either placement order" {
    const scene = try Arena.create();
    defer scene.destroy();
    for ([_]f32{ -1, 1 }) |side| {
        var w = world.World{};
        defer w.deinit();
        for ([_]f32{ side, -side }) |sign| {
            _ = try w.add(.{ .kind = .wall, .x = sign * 0.8, .z = 0, .shape = .{ .w = 0.5, .d = 1, .top = 2 } });
        }
        try scene.loadEditor(&w);
        var p = v(0, 0, -1.25);
        for (0..3) |_| {
            p = scene.move(p, v(p.x, p.y, p.z + 0.15));
            for ([_]f32{ -0.3, 0.3 }) |x| try std.testing.expect(distXZ(p, v(x, 0, -1)) >= body_clearance);
            try std.testing.expect(p.z <= -1);
        }
    }
}

test "the floor edge cannot squeeze a moving body into a cliff" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{ .floor_w = 8, .floor_d = 8 };
    defer w.deinit();
    w.terrain.levels[terrain.cellAt(3.25, 0.25).?] = 1;
    _ = try w.add(.{ .kind = .ladder, .x = 3.25, .z = -0.25 });
    try scene.load(&w);
    const from = v(w.halfX() - actor_radius, 0, -0.34);
    const ground = scene.groundMap();
    try std.testing.expect(ground.clear(from.x, from.z, actor_radius, terrain.climb));
    const to = scene.move(from, v(from.x + 0.11, 0, from.z + 0.11));
    try std.testing.expect(ground.fitsBody(to.x, to.z, 0));
}

test "a body walks off a ledge into a pit it fits but never wedges into a narrower slot" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{ .floor_w = 8, .floor_d = 8 };
    defer w.deinit();
    for (0..terrain.side) |j| for (0..terrain.side) |i| {
        const m = terrain.center(terrain.index(i, j));
        if (@abs(m[0]) > w.halfX() or @abs(m[1]) > w.halfZ()) continue;
        const slot = m[0] > 0 and m[0] < terrain.cell and @abs(m[1]) < 2;
        const pit = m[0] < -1.5;
        w.terrain.levels[terrain.index(i, j)] = if (slot or pit) 0 else 1;
    };
    try std.testing.expect(terrain.cell < 2 * actor_radius);
    try scene.load(&w);
    const ground = scene.groundMap();
    const dt: f32 = @import("driver.zig").frame_dt;
    for ([_]V{ v(1.2, terrain.step, 0), v(-0.8, terrain.step, 3) }, [_]f32{ terrain.step, 0 }) |start, rest| {
        var pos = start;
        var fall: f32 = 0;
        for (0..240) |_| {
            pos = scene.move(pos, v(pos.x - 0.04, pos.y, pos.z));
            scene.settle(&pos, &fall, dt);
        }
        try std.testing.expectEqual(rest, pos.y);
        try std.testing.expect(ground.fitsBody(pos.x, pos.z, pos.y));
    }
}

test "on rough ground a walking body always ends its step standing where it fits" {
    const scene = try testArena();
    defer scene.destroy();
    var prng = std.Random.DefaultPrng.init(7);
    const rand = prng.random();
    const dt: f32 = @import("driver.zig").frame_dt;
    const levels = [_]i8{ -1, 0, 0, 0, 1, 1 };
    for (0..48) |case| {
        var w = world.World{ .floor_w = 8, .floor_d = 8 };
        defer w.deinit();
        for (0..terrain.side) |j| for (0..terrain.side) |i| {
            const m = terrain.center(terrain.index(i, j));
            if (@abs(m[0]) > w.halfX() or @abs(m[1]) > w.halfZ()) continue;
            w.terrain.levels[terrain.index(i, j)] = levels[rand.uintLessThan(usize, levels.len)];
        };
        for (0..3) |_| {
            const yaw: f32 = @floatFromInt(90 * rand.uintLessThan(u32, 4));
            _ = try w.add(.{ .kind = .ramp, .x = rand.float(f32) * 5 - 2.5, .z = rand.float(f32) * 5 - 2.5, .yaw = yaw, .shape = .{ .w = 1.5, .d = 1 } });
        }
        try scene.load(&w);
        const ground = scene.groundMap();
        for (0..6) |_| {
            var pos = v(rand.float(f32) * 7 - 3.5, 0, rand.float(f32) * 7 - 3.5);
            pos.y = ground.rise(pos.x, pos.z);
            if (!ground.fitsBody(pos.x, pos.z, pos.y)) continue;
            var fall: f32 = 0;
            for (0..120) |frame| {
                const angle = rand.float(f32) * std.math.tau;
                pos = scene.move(pos, v(pos.x + 0.07 * @cos(angle), pos.y, pos.z + 0.07 * @sin(angle)));
                scene.settle(&pos, &fall, dt);
                if (fall != 0) continue;
                if (!ground.fitsBody(pos.x, pos.z, pos.y)) {
                    std.debug.print("wedged: case {d} frame {d} at {d:.3} {d:.3} {d:.3}\n", .{ case, frame, pos.x, pos.y, pos.z });
                    return error.Wedged;
                }
            }
        }
    }
}

test "landing searches keep the first tied cell and fall back beyond the local window" {
    const scene = try testArena();
    defer scene.destroy();
    var map = world.World{};
    defer map.deinit();
    try scene.load(&map);
    const half = terrain.cell / 2;
    try std.testing.expectEqual(v(-half, 0, -half), scene.nearestGround(v(0, 0, 0)).?);
    const far = v(map.floor().hx + 10, 0, 0);
    const spot = scene.nearestGround(far).?;
    try std.testing.expectEqual(-half, spot.z);
    try std.testing.expect(scene.fitsAt(spot, actor_radius));
    try std.testing.expect(!scene.fitsAt(v(spot.x + terrain.cell, 0, spot.z), actor_radius));
}

test "a playtest can start on a raised step but cannot start in the pond" {
    const scene = try testArena();
    defer scene.destroy();
    var w = try world.loadBundled(world.terrain_fixture);
    defer w.deinit();
    try scene.load(&w);
    try std.testing.expect(scene.groundMap().wet(0, -7));
    try std.testing.expect(scene.playtestStart(v(0, 0, -7)) == null);
    try std.testing.expectEqual(v(3, terrain.step, 4), scene.playtestStart(v(3, 0, 4)).?);

    const previous = scene.version();
    w.start = .{ .x = 0, .z = -7 };
    try std.testing.expectError(error.BlockedStart, scene.loadPlayable(&w, null));
    try std.testing.expectEqual(previous, scene.version());
    w.start = .{ .x = 3, .z = 4 };
    try scene.loadPlayable(&w, null);
    try std.testing.expectEqual(v(3, terrain.step, 4), scene.heroStart());
}

test "the title validates and seats the hero before gameplay prepares routes" {
    const scene = try Arena.create();
    defer scene.destroy();
    var map = try world.loadBundled(world.terrain_fixture);
    defer map.deinit();
    _ = try map.add(.{ .kind = .pib, .x = 4, .z = 4 });
    map.start = .{ .x = 0, .z = -7 };
    try std.testing.expectError(error.BlockedStart, scene.loadTitle(&map, .{}));
    map.start = .{ .x = 3, .z = 4 };
    try scene.loadTitle(&map, .{});
    const title_start = scene.heroStart();
    try std.testing.expectEqual(v(3, terrain.step, 4), title_start);
    try std.testing.expectEqual(@as(usize, 0), scene.navigation.routes.points.len);

    try scene.loadPlayable(&map, null);
    try std.testing.expectEqual(title_start, scene.heroStart());
    try std.testing.expect(scene.navigation.routes.points.len > 0);
}

test "a foe-free playable map builds waypoints only when needed for a detour" {
    var map = world.World{ .start = .{ .x = -4 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .brazier, .x = 0, .z = 0 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.loadPlayable(&map, null);
    try std.testing.expect(scene.navigation.routes_dirty and scene.navigation.routes.points.len == 0);

    const clear = v(4, 0, 4);
    try std.testing.expectEqual(clear, scene.pursuitTarget(v(-4, 0, 4), clear, false, null));
    try std.testing.expect(scene.navigation.routes_dirty and scene.navigation.routes.points.len == 0);

    const blocked = v(4, 0, 0);
    try std.testing.expect(!std.meta.eql(blocked, scene.pursuitTarget(scene.heroStart(), blocked, false, null)));
    try std.testing.expect(!scene.navigation.routes_dirty and scene.navigation.routes.points.len > 0);
}

test "arches admit a standing body, sight and blade through the doorway and block each at the jamb" {
    const scene = try testArena();
    defer scene.destroy();
    const arch = scene.ruins()[0].site;
    const jamb = arch.x - masonry.archPost(arch.w);
    const near = v(arch.x, 0, arch.z - 1.5);
    const far = v(arch.x, 0, arch.z + 1.5);
    try std.testing.expect(scene.clearWalk(near, far));
    try std.testing.expectApproxEqAbs(far.z, scene.move(near, far).z, 0.0001);
    try std.testing.expectEqual(far, scene.pursuitTarget(near, far, false, null));
    try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(near, far));
    try std.testing.expect(scene.clearStrike(v(near.x, 1.2, near.z), v(far.x, 1.2, far.z)));
    const crown_y = arch.top - 0.1;
    try std.testing.expect(!scene.clearStrike(v(near.x, crown_y, near.z), v(far.x, crown_y, far.z)));
    const a = v(jamb, 0, near.z);
    const b = v(jamb, 0, far.z);
    try std.testing.expect(!scene.clearWalk(a, b));
    try std.testing.expectApproxEqAbs(arch.z - arch.d - actor_radius, scene.move(a, b).z, 0.0001);
    try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(a, b));
    try std.testing.expect(!scene.clearStrike(v(jamb, 0.8, a.z), v(jamb, 0.8, b.z)));
    try std.testing.expect(scene.clearWalk(a, scene.pursuitTarget(a, b, false, null)));
    const broken = scene.ruins()[3].site;
    const stump = broken.x + masonry.archPost(broken.w);
    try std.testing.expect(!scene.clearStrike(v(stump, 0.3, broken.z - 1), v(stump, 0.3, broken.z + 1)));
    try std.testing.expect(scene.clearStrike(v(stump, 1.3, broken.z - 1), v(stump, 1.3, broken.z + 1)));
}

test "walking collision includes a lowered arch crown and excludes a buried wall" {
    const scene = try Arena.create();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .arch, .x = 0, .z = 0, .lift = -world.max_lift, .shape = .{ .w = 1.7, .d = 0.46, .top = 3.1 } });
    _ = try w.add(.{ .kind = .wall, .x = 5, .z = 0, .lift = -world.max_lift, .shape = .{ .w = 1.7, .d = 0.46, .top = 0.8 } });
    try scene.load(&w);
    try std.testing.expect(!scene.clearWalk(v(0, 0, -1.5), v(0, 0, 1.5)));
    try std.testing.expect(!scene.clearStrike(v(0, 1.65, -1.5), v(0, 1.65, 1.5)));
    try std.testing.expect(scene.clearWalk(v(5, 0, -1.5), v(5, 0, 1.5)));
}

test "a sunk wall still blocks the low bank it extends over" {
    const scene = try Arena.create();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    terrain.paint(&w, 0, terrain.cell, 0, terrain.cell, 1);
    _ = try w.add(.{ .kind = .wall, .x = 0.25, .z = 0.25, .lift = -world.max_lift, .shape = .{ .w = 2, .d = 0.45, .top = 0.8 } });
    terrain.paint(&w, -4, -3, -1, 1, 1);
    _ = try w.add(.{ .kind = .arch, .x = -5, .z = 0, .shape = .{ .w = 1.7, .d = 0.46, .top = 3.1 } });
    try scene.loadEditor(&w);
    try std.testing.expect(!scene.fitsAt(v(1.5, 0, 0.25), actor_radius));
    try std.testing.expect(!scene.clearStrike(v(1.5, 1.5, -1), v(1.5, 1.5, 1.5)));
    try std.testing.expect(scene.clearWalk(v(-5, 0, -1.5), v(-5, 0, 1.5)));
}

test "a fully buried trunk leaves the start and pursuit path clear" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .bush, .x = 0, .z = 0, .lift = -world.max_lift, .scale = world.min_scale });
    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayableWithRecipes(&map, null, .{ .tree = .{ .trunk_height = .tall } });
    const center = v(0, 0, 0);
    const from = v(-1, 0, 0);
    const to = v(1, 0, 0);
    try std.testing.expectEqual(center, area.heroStart());
    try std.testing.expect(distSquaredXZ(center, area.move(from, center)) < touch_eps * touch_eps);
    try std.testing.expectEqual(to, nav.Navigation.skirtTrunks(area.loaded_layout, from, to));

    terrain.paint(&map, 0, 3, -2, 2, 1);
    map.placements.items[0].x = 0.005;
    try area.load(&map);
    try std.testing.expectEqual(terrain.step, area.rise(0.005, 0));
    try std.testing.expect(!area.loaded_layout.buried_trunks.isSet(0));

    @memset(&map.terrain.levels, 0);
    map.placements.items[0].x = 0;
    map.placements.items[0].lift = 0;
    try area.load(&map);
    try std.testing.expect(distSquaredXZ(center, area.move(from, center)) > touch_eps * touch_eps);
    try std.testing.expect(!std.meta.eql(to, nav.Navigation.skirtTrunks(area.loaded_layout, from, to)));
}

test "trees block strikes below the crown, block sight and divert pursuit" {
    const scene = try testArena();
    defer scene.destroy();
    scene.applyTrunks(.{});
    try std.testing.expect(scene.trees().len >= 20);
    for (scene.trees(), 0..) |t, i| {
        const side = v(t.x - t.radius() - actor_radius - 0.3, 0, t.z);
        const far = v(t.x + t.radius() + actor_radius + 0.3, 0, t.z);
        const trunk = &scene.trunk_profiles[i];
        const chest = trunk.nodes[2].p;
        try std.testing.expect(!scene.clearStrike(v(side.x, chest.y, chest.z), v(far.x, chest.y, chest.z)));
        try std.testing.expect(scene.clearStrike(v(side.x, scene.trunk_profiles[i].tip().y + 0.1, side.z), v(far.x, scene.trunk_profiles[i].tip().y + 0.1, far.z)));
        try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(side, far));
        try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(side, v(t.x, 0, t.z)));
        const r = t.footRadius();
        const grazing = v(t.x + r * 0.84, 0, t.z + r * 0.84);
        try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(grazing, v(grazing.x + 0.05, 0, grazing.z - 0.05)));
        const stopped = scene.move(side, v(t.x, 0, t.z + 0.001));
        try std.testing.expect(distXZ(stopped, v(t.x, 0, t.z)) >= t.radius() + actor_radius - 0.0001);
        const detour = scene.pursuitTarget(side, far, false, null);
        try std.testing.expect(!calc.segmentCrossesXZ(side, detour, v(t.x, 0, t.z), t.radius() + actor_radius) and distXZ(detour, far) > 0.1);
    }
}

test "solid scenery stops blades and sets flight clearance" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .boulder, .x = 4, .z = 0, .yaw = 30 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const box = scene.loaded_layout.props.constSlice()[0].box;
    const mid = (box.bottom + box.top) / 2;
    try std.testing.expect(!scene.clearStrike(v(2, mid, 0), v(6, mid, 0)));
    try std.testing.expect(scene.clearStrike(v(2, box.top + 0.1, 0), v(6, box.top + 0.1, 0)));
    try std.testing.expectApproxEqAbs(box.top - floor_y, scene.flightFloor(v(4, 0, 0)), 0.0001);
}

test "a solid prop buried in raised ground leaves the path open" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -4, 4, -4, 4, 1);
    const id = try map.add(.{ .kind = .rock, .x = 0, .z = 0, .yaw = 30, .scale = 0.8, .lift = -world.max_lift });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const from = v(-2, terrain.step, 0);
    const to = v(2, terrain.step, 0);
    try std.testing.expectEqual(v(0, terrain.step, 0), scene.playtestStart(v(0, 0, 0)).?);
    const reached = scene.move(from, to);
    try std.testing.expectApproxEqAbs(to.x, reached.x, touch_eps);
    try std.testing.expectEqual(to.y, reached.y);
    try std.testing.expectEqual(to.z, reached.z);
    try std.testing.expectEqual(to, scene.pursuitTarget(from, to, true, null));
    map.get(id).?.lift = 0;
    try scene.load(&map);
    try std.testing.expect(!scene.fitsAt(v(0, terrain.step, 0), actor_radius));
}

test "a leaned shipwreck blocks movement through its lower bow and leaves room beneath the stem" {
    var map = world.World{};
    defer map.deinit();
    const p = world.Placement{ .kind = .shipwreck, .x = 3, .z = 2, .yaw = 300, .scale = 1.42, .lean = 28.5, .lean_dir = 28, .lift = -0.18 };
    _ = try map.add(p);
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const prop = propOf(p);
    const bow = prop.bow.?[wreck.bow_blocks - 1];
    const center = v(bow.x, 0, bow.z);
    const front = bow.world(0, bow.d + actor_radius + 0.5);
    const from = v(front.x, 0, front.y);
    try std.testing.expect(!prop.box.within(center.x, center.z, actor_radius));
    try std.testing.expect(scene.fitsAt(from, actor_radius));
    try std.testing.expect(!scene.fitsAt(center, actor_radius));
    try std.testing.expect(distSquaredXZ(scene.move(from, center), center) > actor_radius * actor_radius);
    const stem = v(-0.18, 0, 5.3);
    const left = v(-1.1, 0, stem.z);
    const right = v(0.8, 0, stem.z);
    try std.testing.expect(scene.fitsAt(stem, actor_radius));
    try std.testing.expectApproxEqAbs(right.x, scene.move(left, right).x, touch_eps);
}

test "grounded crates and barrels are solid props with no chest state" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .crate, .x = 4, .z = 0, .yaw = 30 });
    _ = try map.add(.{ .kind = .barrel, .x = 4, .z = 3, .scale = 1.2 });
    _ = try map.add(.{ .kind = .plank, .x = 4, .z = -3 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    try std.testing.expectEqual(@as(usize, 0), scene.chests().len);
    try std.testing.expectEqual(@as(usize, 2), scene.blocks().len);
    for (scene.blocks()) |box| {
        const mid = (box.bottom + box.top) * 0.5;
        try std.testing.expect(!scene.clearStrike(v(2, mid, box.z), v(6, mid, box.z)));
        try std.testing.expect(!scene.fitsAt(v(box.x, 0, box.z), actor_radius));
    }
}

test "flight clears a leaning trunk above its displaced tip" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .tree, .x = 0, .z = 0, .scale = 2, .seed = 77, .lean = 30, .lean_dir = 90 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    scene.applyTrunks(.{ .tree = .{ .trunk_height = .tall } });
    const tip = scene.trunk_profiles[0].tip();
    try std.testing.expect(lengthXZ(tip) > scene.trees()[0].footRadius() + actor_radius);
    try std.testing.expectApproxEqAbs(tip.y - floor_y, scene.flightFloor(tip), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), scene.flightFloor(v(scene.trunk_reach[0] + actor_radius + 1, 0, 0)));
}

fn rimDistance(p: V, t: Tree) f32 {
    var nearest = std.math.inf(f32);
    for (0..wood.rim.len) |i| nearest = @min(nearest, distXZ(closestPointXZ(t.rimPoint(i), t.rimPoint(i + 1), p, 0, 1), p));
    return if (wood.gauge(p.x - t.x, p.z - t.z) < t.footRadius()) -nearest else nearest;
}

test "a body pushed off a trunk clears its octagonal foot by its radius and a clear body stays put" {
    const t = Tree{ .x = 1, .z = -2, .scale = 1.1, .seed = 0, .snag = false };
    for (0..24) |ring| for (0..64) |step| {
        const angle = @as(f32, @floatFromInt(step)) * (std.math.tau / 64.0) + 0.01;
        const reach = (t.footRadius() + actor_radius) * @as(f32, @floatFromInt(ring)) / 20;
        const p = v(t.x + reach * @cos(angle), 0, t.z + reach * @sin(angle));
        const out = treeContact(p, t, actor_radius);
        if (rimDistance(p, t) >= actor_radius) try std.testing.expectEqual(p, out) else try std.testing.expectApproxEqAbs(actor_radius, rimDistance(out, t), 0.0001);
    };
}

test "edited tree recipes move the blade contact with the visible octagonal rings" {
    const scene = try testArena();
    defer scene.destroy();
    scene.applyTrunks(.{ .tree = .{ .trunk = .windswept, .seed_variation = 471 }, .snag = .{ .trunk = .leaning, .seed_variation = 53 } });
    defer scene.applyTrunks(.{});
    for (scene.trunk_profiles[0..scene.trees().len]) |*trunk| {
        for (trunk.nodes[0 .. trunk.len - 1], trunk.nodes[1..trunk.len]) |low, high| {
            const center = v((low.p.x + high.p.x) / 2, (low.p.y + high.p.y) / 2, (low.p.z + high.p.z) / 2);
            const radius = (low.r + high.r) / 2;
            const face = center.x + radius;
            try std.testing.expect(scene.clearStrike(v(face + 0.003, center.y, center.z - 0.01), v(face + 0.003, center.y, center.z + 0.01)));
            try std.testing.expect(!scene.clearStrike(v(face - 0.003, center.y, center.z - 0.01), v(face - 0.003, center.y, center.z + 0.01)));
        }
    }
}

test "a trunk segment stops the blade whichever way it runs" {
    const scene = try testArena();
    defer scene.destroy();
    scene.applyTrunks(.{});
    for (scene.trunk_profiles[0..scene.trees().len]) |*trunk| std.mem.reverse(@TypeOf(trunk.nodes[0]), trunk.nodes[0..trunk.len]);
    for (scene.trunk_profiles[0..scene.trees().len]) |*trunk| {
        for (trunk.nodes[0 .. trunk.len - 1], trunk.nodes[1..trunk.len]) |high, low| {
            const center = v((low.p.x + high.p.x) / 2, (low.p.y + high.p.y) / 2, (low.p.z + high.p.z) / 2);
            const face = center.x + (low.r + high.r) / 2;
            try std.testing.expect(scene.clearStrike(v(face + 0.003, center.y, center.z - 0.01), v(face + 0.003, center.y, center.z + 0.01)));
            try std.testing.expect(!scene.clearStrike(v(face - 0.003, center.y, center.z - 0.01), v(face - 0.003, center.y, center.z + 0.01)));
        }
    }
}

test "trunk profiles keep the applied recipes across a reload" {
    const scene = try testArena();
    defer scene.destroy();
    const edited = Recipes{ .tree = .{ .trunk = .windswept, .seed_variation = 471 } };
    scene.applyTrunks(edited);
    defer scene.applyTrunks(.{});
    const before = scene.trunk_profiles[0];
    var w = try world.loadBundled(world.fixture_map);
    defer w.deinit();
    try scene.load(&w);
    try std.testing.expect(scene.clearStrike(v(-100, 1, -100), v(-99, 1, -100)));
    try std.testing.expectEqual(before.len, scene.trunk_profiles[0].len);
    for (before.nodes[0..before.len], scene.trunk_profiles[0].nodes[0..before.len]) |a, b| try std.testing.expectEqual(a.p, b.p);
}

test "a failed map preparation keeps the live layout and trunk recipes" {
    const scene = try testArena();
    defer scene.destroy();
    const before = scene.version();
    const recipes = scene.trunk_recipes;
    const changed = Recipes{ .tree = .{ .trunk = .windswept, .seed_variation = 471 } };
    var w = try world.loadBundled(world.fixture_map);
    defer w.deinit();
    const Preparation = struct {
        fn fail(_: void, _: *const wardrobe.Cuts, _: *const terrain.Ground) error{PreparationFailed}!void {
            return error.PreparationFailed;
        }
    };
    try std.testing.expectError(error.PreparationFailed, scene.loadPrepared(&w, changed, {}, Preparation.fail));
    try std.testing.expectEqual(before, scene.version());
    try std.testing.expectEqualDeep(recipes, scene.trunk_recipes);
    try scene.loadPrepared(&w, changed, {}, Arena.noMapPrepare);
    try std.testing.expect(scene.version() != before);
    try std.testing.expectEqualDeep(changed, scene.trunk_recipes);
}

test "a blocker below the eye hides nothing past it, while one rising above the eye still does" {
    const scene = try testArena();
    defer scene.destroy();
    var w = try world.loadBundled(world.cliffs_fixture);
    defer w.deinit();
    try scene.load(&w);
    scene.applyTrunks(.{});
    var wall_top = -std.math.inf(f32);
    for (scene.blocks()) |box| wall_top = @max(wall_top, box.top);
    const above = v(2.5, terrain.step, -1);
    const eye = scene.sight().forSource(above, .observer).eye;
    try std.testing.expect(wall_top < eye);
    try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(above, v(-4, 0, -1)));
    try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(v(-0.5, 0, -1), v(-4, 0, -1)));
    const trunk = scene.trees()[1];
    try std.testing.expect(scene.trunk_tops[1] > eye);
    try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(v(2.5, terrain.step, trunk.z), v(-3.5, 0, trunk.z)));
}

test "a merged ruin box stands as tall as the tallest stone it covers below body height" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 1.6, .d = 0.45, .top = 2.2 } });
    try scene.load(&w);
    const fabric = masonry.Fabric.build(siteOf(w.placements.items[0]));
    var tallest: f32 = masonry.floor_y;
    for (fabric.stones[0..fabric.count]) |stone| if (stone.localFootprint(masonry.body_height)) |foot| {
        tallest = @max(tallest, foot.top);
    };
    var top: f32 = masonry.floor_y;
    for (scene.blocks()) |box| top = @max(top, box.top);
    try std.testing.expectEqual(tallest, top);
}

test "flight clears a gate lintel and the remaining upper courses of a turned wall" {
    const scene = try Arena.create();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .gate, .x = 7, .z = 2 });
    _ = try w.add(.{ .kind = .wall, .x = 0, .z = 0, .yaw = 90, .lift = 0.5, .shape = .{ .w = 2, .d = 0.45, .top = 5 } });
    try scene.loadEditor(&w);
    try std.testing.expectApproxEqAbs(scene.gates()[0].lintel().?.top - floor_y, scene.flightFloor(v(7, 0, 2)), 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 5.5) - floor_y, scene.flightFloor(v(0, 0, 1.5)), 0.0001);
    try std.testing.expect(scene.flightFloor(v(0, 0, -1.5)) < 3);
    try std.testing.expectEqual(@as(f32, 0), scene.flightFloor(v(2, 0, 1.5)));
}

test "strikes can skim the gatepost face and cross over brazier rims" {
    const scene = try testArena();
    defer scene.destroy();
    const gate = scene.gates()[0];
    const front = gate.z + pillar_depth / 2;
    try std.testing.expect(!scene.clearStrike(v(0, lintel_y, gate.z - 1), v(0, lintel_y, gate.z + 1)));
    try std.testing.expect(!scene.clearStrike(v(0.7, 1, front - 0.002), v(2.1, 1, front - 0.002)));
    try std.testing.expect(scene.clearStrike(v(0.7, 1, front + 0.002), v(2.1, 1, front + 0.002)));
    const b = scene.braziers()[0].pos;
    try std.testing.expect(!scene.clearStrike(v(b.x - 1, 0.3, b.z), v(b.x + 1, 0.3, b.z)));
    try std.testing.expect(scene.clearStrike(v(b.x - 1, b.y, b.z), v(b.x + 1, b.y, b.z)));
    try std.testing.expect(scene.clearStrike(v(b.x - 1, 0.05, b.z + 0.36), v(b.x + 1, 0.05, b.z + 0.36)));
}

test "a seated brazier carries its light, strikes and walking footprint through its pose" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .brazier, .x = 3, .z = 2, .yaw = 45, .lean = 30, .lean_dir = 90, .scale = 2, .lift = 1 });
    try scene.load(&w);
    const bowl = scene.braziers()[0];
    try std.testing.expectApproxEqAbs(@as(f32, 3 + (brazier_y - floor_y)), bowl.pos.x, 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 2), bowl.pos.z, 0.0001);
    const p = v(0.12, 0.35, -0.21);
    const back = bowl.local(bowl.world(p));
    try std.testing.expectApproxEqAbs(p.x, back.x, 0.0001);
    try std.testing.expectApproxEqAbs(p.y, back.y, 0.0001);
    try std.testing.expectApproxEqAbs(p.z, back.z, 0.0001);
    try std.testing.expect(!scene.clearStrike(bowl.world(v(-1, 0.3, 0)), bowl.world(v(1, 0.3, 0))));
    try std.testing.expect(scene.clearStrike(bowl.world(v(-1, brazier_y, 0)), bowl.world(v(1, brazier_y, 0))));
    const rim = @import("paper.zig").ring(brazier_sides, v(0, brazier_lip_y, 0), brazier_radius, brazier_radius);
    for (rim, 0..) |a, i| {
        const b = rim[(i + 1) % rim.len];
        const x = (a.x + b.x) / 2;
        const z = (a.z + b.z) / 2;
        for ([_]f32{ 0.99, 1.01 }) |scale| {
            const from = bowl.world(v(x * scale, brazier_lip_y + 0.01, z * scale));
            const to = bowl.world(v(x * scale, brazier_lip_y - 0.001, z * scale));
            try std.testing.expectEqual(scale > 1, scene.clearStrike(from, to));
        }
    }
    const contact = scene.move(v(bowl.contact.x, 0, 5), bowl.contact);
    try std.testing.expectApproxEqAbs(actor_radius + bowl.radius, distXZ(contact, bowl.contact), 0.0001);
}

test "a wall at yaw 30 blocks a segment through its centre and admits one just past its rotated end" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .wall, .x = 2, .z = -1, .yaw = 30, .shape = .{ .w = 1.6, .d = 0.45, .top = 2.2 } });
    try scene.load(&w);
    const turn = masonry.Turn.of(30);
    const run = turn.apply(1, 0);
    const through = turn.apply(0, 1);
    const center = v(2, 0, -1);
    const offsetAlong = struct {
        fn at(c: V, r: @TypeOf(run), t: @TypeOf(through), along: f32, across: f32) V {
            return v(c.x + r.x * along + t.x * across, 0, c.z + r.y * along + t.y * across);
        }
    }.at;
    const a = offsetAlong(center, run, through, 0, -2);
    const b = offsetAlong(center, run, through, 0, 2);
    try std.testing.expect(!scene.clearWalk(a, b));
    try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(a, b));
    try std.testing.expect(!scene.clearStrike(v(a.x, 0.8, a.z), v(b.x, 0.8, b.z)));
    const stopped = scene.move(a, b);
    try std.testing.expectApproxEqAbs(@as(f32, 0.45 + actor_radius), -(through.x * (stopped.x - center.x) + through.y * (stopped.z - center.z)), 0.001);
    const past = 1.6 + actor_radius + 0.05;
    const c = offsetAlong(center, run, through, past, -2);
    const d = offsetAlong(center, run, through, past, 2);
    try std.testing.expect(scene.clearWalk(c, d));
    try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(c, d));
    try std.testing.expect(scene.clearStrike(v(c.x, 0.8, c.z), v(d.x, 0.8, d.z)));
    try std.testing.expectApproxEqAbs(d.x, scene.move(c, d).x, 0.0001);
    const detour = scene.pursuitTarget(a, b, false, null);
    try std.testing.expect(scene.clearWalk(a, detour) and distXZ(detour, b) > 0.1);
}

test "a loaded map's floor rectangle clamps movement at its own edge" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{ .floor_w = 20, .floor_d = 12 };
    defer w.deinit();
    try scene.load(&w);
    const stopped = scene.move(v(0, 0, 0), v(30, 0, 30));
    try std.testing.expectApproxEqAbs(@as(f32, 10 - actor_radius), stopped.x, 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 6 - actor_radius), stopped.z, 0.0001);
    try std.testing.expectEqual(@as(usize, 0), scene.blocks().len);
}

test "independent arenas publish only successful loads" {
    const play = try testArena();
    defer play.destroy();
    const editor = try Arena.create();
    defer editor.destroy();
    var wet = try world.loadBundled(world.terrain_fixture);
    defer wet.deinit();
    try editor.loadEditor(&wet);
    try std.testing.expectEqual(play.version(), editor.version());
    try std.testing.expect(play.groundMap().serial != editor.groundMap().serial);
    const ground = play.groundMap();
    const graph = play.navigation.routes.points.ptr;
    const gate = play.gates()[0];
    const from = v(gate.x + pillar_x, 0, gate.z - 2);
    const target = v(from.x, 0, gate.z + 2);
    const detour = play.pursuitTarget(from, target, false, null);
    const revision = play.groundMap().serial;
    const start = play.heroStart();
    try std.testing.expect(editor.groundMap().wet(0, -7));
    try std.testing.expectError(error.BlockedStart, play.loadPlayable(&wet, v(0, 0, -7)));
    var invalid = world.World{};
    defer invalid.deinit();
    for (0..max_gates + 1) |_| _ = try invalid.add(.{ .kind = .gate, .x = 0, .z = 0 });
    try std.testing.expectError(error.TooManyGates, play.load(&invalid));
    try std.testing.expect(play.groundMap() == ground and play.navigation.routes.points.ptr == graph);
    try std.testing.expectEqual(start, play.heroStart());
    try std.testing.expectEqual(detour, play.pursuitTarget(from, target, false, null));
    try std.testing.expectEqual(revision, play.groundMap().serial);
    try std.testing.expectEqual(editor.version(), play.version());
    try play.loadEditor(&wet);
    try std.testing.expectEqual(editor.version() + 1, play.version());
}
