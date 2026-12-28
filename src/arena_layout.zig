const std = @import("std");
const area_map = @import("areas.zig");
const placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const arena_motion = @import("arena_motion.zig");
const masonry = @import("masonry.zig");
const arena_props = @import("arena_props.zig");
const wood = @import("trunks.zig");
const terrain = @import("terrain.zig");
const bridge = @import("bridge.zig");
const buckets = @import("arena_buckets.zig");
const calc = @import("calc.zig");
const cave = @import("cave.zig");
const wardrobe = @import("wardrobe.zig");
const map_settings = @import("map_settings.zig");

const Block = masonry.Block;
const Brazier = arena_props.Brazier;
const Chest = arena_props.Chest;
const Crystal = arena_props.Crystal;
const DropBoulder = arena_props.DropBoulder;
const FireflyGroup = arena_props.FireflyGroup;
const Gate = arena_props.Gate;
const Keg = @import("keg.zig").Keg;
const Target = @import("breakables.zig").Target;
const Pickup = arena_props.Pickup;
const PlacementCap = arena.PlacementCap;
const Pole = @import("hook_pole.zig").Pole;
const Ruin = arena_props.Ruin;
const Spawn = arena_props.Spawn;
const Tree = wood.Tree;
const V = rl.Vector3;
const actor_radius = terrain.actor_radius;
const belowGround = arena_props.belowGround;
const floor_y = arena_props.floor_y;
const max_blocks = arena.max_blocks;
const max_braziers = arena.max_braziers;
const max_gates = arena.max_gates;
const max_props = arena.max_props;
const max_ruins = arena.max_ruins;
const max_trees = arena.max_trees;
const min_bucketed = 24;
const segmentNearBox = arena_motion.segmentNearBox;
const touch_eps = terrain.touch_eps;
const v = V.init;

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

pub const LocationLight = struct {
    pos: V,
    half_w: f32,
    half_d: f32,
    path: area_map.Path,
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
        const edge = if (light.path.len == 0) box else 1 - area_map.Polygon.interiorDepth(light.path.constSlice(), .{ x, z });
        const radius = std.math.lerp(edge, @max(edge, @sqrt(x * x + z * z)), light.roundness);
        return weight * (1 - calc.ease(radius, 1 - light.fade, 1));
    }

    pub fn of(p: placement.Placement) ?LocationLight {
        if (p.light == 0) return null;
        return .{
            .pos = v(p.x, p.lift, p.z),
            .half_w = p.shape.w / 2,
            .half_d = p.shape.d / 2,
            .path = p.path,
            .tint = placement.light_tints[p.light_tint].rgb,
            .strength = placement.percent(p.light),
            .fade = placement.percent(@max(1, p.light_fade)),
            .roundness = placement.percent(p.light_round),
            .night = p.light_night != 0,
            .extends_sight = p.light_sight != 0,
        };
    }
};

pub const Layout = struct {
    climate: map_settings.Climate = .clear,
    options: map_settings.Options = .{},
    skybox: map_settings.Skybox = .{},
    caves: std.BoundedArray(cave.Site, PlacementCap.limit(.caves)) = .{},
    floor: terrain_grid.Floor = .of(terrain_grid.default_floor, terrain_grid.default_floor),
    start: V = v(0, 0, 0),
    start_yaw: f32 = 0,
    gates: std.BoundedArray(Gate, PlacementCap.limit(.gates)) = .{},
    items: std.BoundedArray(Pickup, PlacementCap.limit(.items)) = .{},
    chests: std.BoundedArray(Chest, PlacementCap.limit(.chests)) = .{},
    crystals: std.BoundedArray(Crystal, PlacementCap.limit(.crystals)) = .{},
    birds: std.BoundedArray(placement.Placement, PlacementCap.limit(.birds)) = .{},
    rats: std.BoundedArray(placement.Placement, PlacementCap.limit(.rats)) = .{},
    campers: std.BoundedArray(placement.Placement, PlacementCap.limit(.campers)) = .{},
    schools: std.BoundedArray(placement.Placement, PlacementCap.limit(.schools)) = .{},
    fireflies: std.BoundedArray(FireflyGroup, PlacementCap.limit(.fireflies)) = .{},
    haunts: @import("haunts.zig").Haunts = .{},
    location_lights: std.BoundedArray(LocationLight, PlacementCap.limit(.locations)) = .{},
    weather_zones: std.BoundedArray(struct { region: placement.Region, day: placement.LocalWeather, night: placement.LocalWeather }, PlacementCap.limit(.locations)) = .{},
    braziers: std.BoundedArray(Brazier, PlacementCap.limit(.braziers)) = .{},
    ruins: std.BoundedArray(Ruin, PlacementCap.limit(.ruins)) = .{},
    uneven_ruins: std.StaticBitSet(max_ruins) = .initEmpty(),
    blocks: std.BoundedArray(Block, max_blocks) = .{},
    uneven_ruin_blocks: std.StaticBitSet(max_blocks) = .initEmpty(),
    trees: std.BoundedArray(Tree, PlacementCap.limit(.trees)) = .{},
    buried_trunks: std.StaticBitSet(max_trees) = .initEmpty(),
    spawns: std.BoundedArray(Spawn, PlacementCap.limit(.spawns)) = .{},
    props: std.BoundedArray(arena_props.Prop, PlacementCap.limit(.props)) = .{},
    mirrors: std.BoundedArray(Block, PlacementCap.limit(.props)) = .{},
    hook_poles: std.BoundedArray(Pole, PlacementCap.limit(.props)) = .{},
    drop_boulders: std.BoundedArray(DropBoulder, max_props) = .{},
    kegs: std.BoundedArray(Keg, max_props) = .{},
    fragile: std.BoundedArray(Target, max_props) = .{},
    plants: std.ArrayListUnmanaged(Target) = .{},
    plant_time: f32 = 0,
    plant_cells: buckets.Buckets(max_trees) = .{},
    fragile_cells: buckets.Buckets(max_props) = .{},
    static_props: usize = 0,
    static_blocks: usize = 0,
    boulder_blocks: usize = 0,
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
    pub fn reset(c: *Layout) void {
        inline for (std.meta.fields(Layout)) |field| {
            const slot = &@field(c, field.name);
            if (comptime std.mem.eql(u8, field.name, "plants")) {
                slot.clearRetainingCapacity();
                continue;
            }
            if (comptime @typeInfo(field.type) == .@"struct" and @hasDecl(field.type, "clear")) slot.clear() else slot.* = field.defaultValue().?;
        }
    }

    pub fn opaqueBlocks(c: *const Layout) []const Block {
        return c.blocks.constSlice()[0..c.opaque_blocks];
    }

    pub fn landedBoulderBlocks(c: *const Layout) []const Block {
        return c.blocks.constSlice()[c.static_blocks..][0..c.boulder_blocks];
    }

    pub fn stoneGeometry(c: *const Layout) StoneGeometry {
        var geometry = StoneGeometry{ .opaque_blocks = c.opaqueBlocks(), .landed = c.landedBoulderBlocks() };
        for (c.gates.constSlice()) |gate| if (gate.lintel()) |box| geometry.lintels.appendAssumeCapacity(box);
        return geometry;
    }

    pub fn sameStoneGeometry(a: *const Layout, b: *const Layout) bool {
        return a.stoneGeometry().eql(&b.stoneGeometry());
    }

    pub fn indexScenery(c: *Layout) void {
        c.tree_cells.build(c.trees.constSlice(), treeRect);
        if (c.fragile.len >= min_bucketed) c.fragile_cells.build(c.fragile.constSlice(), targetRect);
        if (c.plants.items.len >= min_bucketed and c.plants.items.len <= max_trees) c.plant_cells.build(c.plants.items, targetRect);
        if (c.braziers.len >= min_bucketed) c.brazier_cells.build(c.braziers.constSlice(), brazierRect);
        if (c.ruins.len != 0) c.ruin_cells.build(c.ruins.constSlice(), ruinRect);
    }

    pub fn propCount(c: *const Layout) usize {
        return c.props.len + c.drop_boulders.len + c.kegs.len + c.fragile.len;
    }

    pub fn syncBreakables(c: *Layout) void {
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
        c.boulder_blocks = c.blocks.len - c.static_blocks;
        for (c.kegs.constSlice()) |*keg| if (keg.solid and keg.stands()) c.blocks.appendAssumeCapacity(keg.box);
        for (c.fragile.constSlice()) |*prop| if (prop.solid and !prop.broken) c.blocks.appendAssumeCapacity(prop.box);
        c.block_cells.build(c.blocks.constSlice(), blockRect);
    }

    pub fn restoreBridgeFalls(c: *Layout, falls: []const ?f32) bool {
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

    pub fn restoreGateLifts(c: *Layout, lifts: []const ?f32) void {
        for (c.gates.slice(), 0..) |*gate, i| {
            gate.lift = if (gate.iron and i < lifts.len) lifts[i] else null;
        }
    }

    pub fn nearIn(cells: anytype, count: usize, a: V, b: V, pad: f32) buckets.Near {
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

    pub fn braziersNear(c: *const Layout, p: V, pad: f32) buckets.Near {
        return nearIn(&c.brazier_cells, c.braziers.len, p, p, pad);
    }

    pub fn firesNear(c: *const Layout, a: V, b: V) buckets.Near {
        return nearIn(&c.brazier_cells, c.braziers.len, a, b, 0);
    }

    pub fn ruinsNear(c: *const Layout, a: V, b: V, pad: f32) buckets.Near {
        return nearIn(&c.ruin_cells, c.ruins.len, a, b, pad);
    }

    pub fn recordTrunkBurial(c: *Layout, i: usize, box: Block, ground: *const terrain.Ground) void {
        c.buried_trunks.setValue(i, belowGround(box, ground));
    }

    fn targetRect(t: Target) buckets.Rect {
        return blockRect(t.box);
    }

    fn blockRect(box: Block) buckets.Rect {
        return .around(box.x, box.z, box.extentX(), box.extentZ());
    }

    fn treeRect(t: Tree) buckets.Rect {
        const r = t.footRadius();
        return .around(t.x, t.z, r, r);
    }

    pub fn brazierRect(b: Brazier) buckets.Rect {
        const body = buckets.Rect.around(b.contact.x, b.contact.z, b.radius, b.radius).covering(b.strike_bounds);
        const flame = b.catches() orelse return body;
        return body.covering(.around(flame.base.x, flame.base.z, flame.radius, flame.radius));
    }

    fn ruinRect(ruin: Ruin) buckets.Rect {
        return blockRect(ruin.bounds);
    }

    pub fn walkable(c: *const Layout) terrain_grid.Floor {
        return terrain.walkableOf(c.floor);
    }
};

pub fn limbBox(t: Tree, profile: *const wood.Limb) Block {
    var box = Block{ .x = t.x, .z = t.z, .w = 0, .d = 0, .top = floor_y + t.lift };
    for (profile.nodes[0..profile.len]) |node| {
        box.top = @max(box.top, node.p.y + t.lift + node.r);
        box.w = @max(box.w, @abs(node.p.x - t.x) + node.r);
        box.d = @max(box.d, @abs(node.p.z - t.z) + node.r);
    }
    return box;
}

pub fn contains(a: Block, b: Block) bool {
    return @abs(a.x - b.x) + b.w <= a.w + touch_eps and @abs(a.z - b.z) + b.d <= a.d + touch_eps;
}

pub fn addFabric(list: anytype, fabric: *const masonry.Fabric, lift: f32) !void {
    const bottom, const top = bodyBand(0, lift);
    try addFabricSection(list, fabric, bottom, top);
}

pub const bodyBand = masonry.bodyBand;

pub const RuinSection = union(enum) { walking: *const terrain.Ground, eye: f32 };

pub fn ruinWalkingBand(ruin: *const Ruin, ground: *const terrain.Ground) [2]f32 {
    const box = ruin.bounds;
    const seat = ruin.seat;
    var low = seat;
    if (!ground.flat) {
        const window = terrain.Window.around(box.x, box.z, box.extentX(), box.extentZ());
        var cells = window.clip(ground.floorWindow()).cells();
        while (cells.next()) |c| low = @min(low, ground.cells[c].low());
    }
    return .{ bodyBand(low, 0)[0], bodyBand(seat, 0)[1] };
}

pub fn groundVariesBeside(ruin: *const Ruin, ground: *const terrain.Ground) bool {
    if (ground.flat) return false;
    const box = ruin.bounds;
    const window = terrain.Window.around(box.x, box.z, box.extentX() + actor_radius, box.extentZ() + actor_radius);
    var cells = window.clip(ground.floorWindow()).cells();
    while (cells.next()) |c| {
        if (ground.cells[c].low() < ruin.seat or ground.cells[c].upperBound() > ruin.seat) return true;
    }
    return false;
}

pub fn bridgePassesBeside(ruin: *const Ruin, spans: []const bridge.Span) bool {
    const box = ruin.bounds;
    for (spans) |span| {
        if (!span.usable) continue;
        if (segmentNearBox(span.root, span.tip, box, actor_radius + span.half_width)) return true;
    }
    return false;
}

pub fn addRuinBlocks(list: anytype, ruin: *const Ruin, section: RuinSection) !void {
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

pub fn addFabricSection(list: anytype, fabric: *const masonry.Fabric, bottom: f32, ceiling: f32) !void {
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
