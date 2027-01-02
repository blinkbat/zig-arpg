const std = @import("std");
const weather_plan = @import("weather_plan.zig");
const area_map = @import("areas.zig");
const placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const rl = @import("raylib");
const arena_motion = @import("arena_motion.zig");
const masonry = @import("masonry.zig");
const arena_props = @import("arena_props.zig");
const wood = @import("trunks.zig");
const terrain = @import("terrain.zig");
const bridge = @import("bridge.zig");
const buckets = @import("arena_buckets.zig");
const calc = @import("calc.zig");
const List = @import("list.zig").List;
const Flags = @import("list.zig").Flags;
const cave = @import("cave.zig");
const wardrobe = @import("wardrobe.zig");
const haunts_model = @import("haunts.zig");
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
const Pole = @import("hook_pole.zig").Pole;
const Ruin = arena_props.Ruin;
const Spawn = arena_props.Spawn;
const Tree = wood.Tree;
const V = rl.Vector3;
const actor_radius = terrain.actor_radius;
const belowGround = arena_props.belowGround;
const floor_y = arena_props.floor_y;
const min_bucketed = 24;
const segmentNearBox = arena_motion.segmentNearBox;
const touch_eps = terrain.touch_eps;
const v = V.init;

pub const StoneGeometry = struct {
    opaque_blocks: []const Block,
    landed: []const Block,
    gates: []const Gate,

    pub const Lintels = struct {
        gates: []const Gate,

        pub fn next(it: *Lintels) ?Block {
            while (it.gates.len > 0) {
                const gate = &it.gates[0];
                it.gates = it.gates[1..];
                if (gate.lintel()) |box| return box;
            }
            return null;
        }
    };

    pub fn lintels(geometry: *const StoneGeometry) Lintels {
        return .{ .gates = geometry.gates };
    }

    fn eql(a: *const StoneGeometry, b: *const StoneGeometry) bool {
        if (!calc.sameItems(Block, a.opaque_blocks, b.opaque_blocks) or !calc.sameItems(Block, a.landed, b.landed)) return false;
        var left = a.lintels();
        var right = b.lintels();
        while (left.next()) |box| if (!std.meta.eql(@as(?Block, box), right.next())) return false;
        return right.next() == null;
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

pub const Piece = enum {
    caves,
    gates,
    items,
    chests,
    crystals,
    birds,
    rats,
    squirrels,
    crabs,
    jellyfish,
    campers,
    schools,
    fireflies,
    dragonflies,
    haunt_offers,
    location_lights,
    weather_zones,
    braziers,
    ruins,
    trees,
    spawns,
    props,
    mirrors,
    hook_poles,
    drop_boulders,
    kegs,
    fragile,
    plants,
    bridges,
};

pub const Layout = struct {
    made: @import("placement_ledger.zig").Ledger(Piece) = .{},
    climate: map_settings.Climate = .clear,
    options: map_settings.Options = .{},
    skybox: map_settings.Skybox = .{},
    caves: List(cave.Site) = .{},
    minecart: ?V = null,
    floor: terrain_grid.Floor = .of(terrain_grid.default_floor, terrain_grid.default_floor),
    start: V = v(0, 0, 0),
    start_yaw: f32 = 0,
    gates: List(Gate) = .{},
    items: List(Pickup) = .{},
    chests: List(Chest) = .{},
    crystals: List(Crystal) = .{},
    birds: List(placement.Placement) = .{},
    rats: List(placement.Placement) = .{},
    squirrels: List(placement.Placement) = .{},
    crabs: List(placement.Placement) = .{},
    jellyfish: List(placement.Placement) = .{},
    campers: List(placement.Placement) = .{},
    schools: List(placement.Placement) = .{},
    fireflies: List(FireflyGroup) = .{},
    dragonflies: List(@import("dragonfly_perch.zig").Perch) = .{},
    haunts: haunts_model.Haunts = .{},
    haunt_offers: List(haunts_model.Haunts.Offer) = .{},
    location_lights: List(LocationLight) = .{},
    weather_zones: List(struct { region: placement.Region, day: weather_plan.Choice, night: weather_plan.Choice }) = .{},
    braziers: List(Brazier) = .{},
    ruins: List(Ruin) = .{},
    uneven_ruins: Flags = .{},
    blocks: List(Block) = .{},
    uneven_ruin_blocks: Flags = .{},
    trees: List(Tree) = .{},
    buried_trunks: Flags = .{},
    spawns: List(Spawn) = .{},
    props: List(arena_props.Prop) = .{},
    mirrors: List(Block) = .{},
    hook_poles: List(Pole) = .{},
    drop_boulders: List(DropBoulder) = .{},
    kegs: List(Keg) = .{},
    fragile: List(Target) = .{},
    plants: std.ArrayListUnmanaged(Target) = .{},
    plant_time: f32 = 0,
    plant_cells: buckets.Buckets = .{},
    fragile_cells: buckets.Buckets = .{},
    static_props: usize = 0,
    static_blocks: usize = 0,
    boulder_blocks: usize = 0,
    movables: List(Movable) = .{},
    moved: List(Block) = .{},
    bridges: List(bridge.Span) = .{},
    cuts: wardrobe.Cuts = .{},
    solids_front: f32 = -std.math.inf(f32),
    lowest_sight_block: f32 = std.math.inf(f32),
    // Later blocks stop bodies and blades but leave sight clear.
    opaque_blocks: usize = 0,
    first_solid_box: usize = 0,
    block_cells: buckets.Buckets = .{},
    movable_cells: buckets.Buckets = .{},
    tree_cells: buckets.Buckets = .{},
    brazier_cells: buckets.Buckets = .{},
    ruin_cells: buckets.Buckets = .{},
    bridge_cells: buckets.Buckets = .{},
    gate_cells: buckets.Buckets = .{},

    pub const Movable = struct { box: Block, block: ?u32 = null };

    // A struct literal copies megabytes of unused capacity per editor refresh.
    pub fn reset(c: *Layout) void {
        inline for (std.meta.fields(Layout)) |field| {
            const slot = &@field(c, field.name);
            if (comptime std.mem.eql(u8, field.name, "plants")) {
                slot.clearRetainingCapacity();
                continue;
            }
            if (comptime owned(field.type)) slot.clear() else slot.* = field.defaultValue().?;
        }
    }

    pub fn deinit(c: *Layout) void {
        c.plants.deinit(std.heap.page_allocator);
        inline for (std.meta.fields(Layout)) |field| if (comptime owned(field.type)) @field(c, field.name).deinit();
    }

    fn owned(comptime T: type) bool {
        return @typeInfo(T) == .@"struct" and @hasDecl(T, "clear");
    }

    pub const Lengths = std.EnumArray(Piece, usize);

    pub fn lengths(c: *const Layout) Lengths {
        var all: Lengths = undefined;
        inline for (comptime std.enums.values(Piece)) |piece| all.set(piece, c.pieces(piece).len);
        return all;
    }

    fn Pieces(comptime piece: Piece) type {
        const Held = @FieldType(Layout, @tagName(piece));
        return []const std.meta.Elem(if (piece == .plants) Held.Slice else @FieldType(Held, "buffer"));
    }

    fn pieces(c: *const Layout, comptime piece: Piece) Pieces(piece) {
        const list = &@field(c, @tagName(piece));
        return if (piece == .plants) list.items else list.constSlice();
    }

    pub fn noteSince(c: *Layout, id: u32, before: *const Lengths) void {
        inline for (comptime std.enums.values(Piece)) |piece| {
            for (before.get(piece)..c.pieces(piece).len) |_| c.made.note(id, piece);
        }
    }

    pub fn keep(c: *Layout, from: *const Layout, id: u32, comptime piece: Piece, at: usize) void {
        const list = &@field(c, @tagName(piece));
        const item = &from.pieces(piece)[at];
        if (piece == .trees and from.buried_trunks.isSet(at)) c.buried_trunks.set(list.len);
        if (piece == .plants) list.append(std.heap.page_allocator, item.*) catch @panic("Out of memory for a map list") else list.add(item.*);
        c.made.note(id, piece);
    }

    pub fn opaqueBlocks(c: *const Layout) []const Block {
        return c.blocks.constSlice()[0..c.opaque_blocks];
    }

    pub fn landedBoulderBlocks(c: *const Layout) []const Block {
        return c.blocks.constSlice()[c.static_blocks..][0..c.boulder_blocks];
    }

    pub fn stoneGeometry(c: *const Layout) StoneGeometry {
        return .{ .opaque_blocks = c.opaqueBlocks(), .landed = c.landedBoulderBlocks(), .gates = c.gates.constSlice() };
    }

    pub fn sameStoneGeometry(a: *const Layout, b: *const Layout) bool {
        return a.stoneGeometry().eql(&b.stoneGeometry());
    }

    pub fn indexScenery(c: *Layout) void {
        c.block_cells.build(c.blocks.constSlice()[0..c.static_blocks], blockRect);
        if (c.movables.len != 0) c.movable_cells.build(c.movables.constSlice(), movableRect);
        c.tree_cells.build(c.trees.constSlice(), treeRect);
        if (c.fragile.len >= min_bucketed) c.fragile_cells.build(c.fragile.constSlice(), targetRect);
        if (c.plants.items.len >= min_bucketed) c.plant_cells.build(c.plants.items, targetRect);
        if (c.braziers.len >= min_bucketed) c.brazier_cells.build(c.braziers.constSlice(), brazierRect);
        if (c.ruins.len != 0) c.ruin_cells.build(c.ruins.constSlice(), ruinRect);
        if (c.bridges.len != 0) c.bridge_cells.build(c.bridges.constSlice(), bridgeRect);
        if (c.gates.len != 0) c.gate_cells.build(c.gates.constSlice(), gateRect);
    }

    pub fn listMovables(c: *Layout) void {
        c.syncMovables(.build);
    }

    pub fn syncBreakables(c: *Layout) void {
        c.syncMovables(.refresh);
    }

    const Sync = enum { build, refresh };

    fn syncMovables(c: *Layout, comptime mode: Sync) void {
        if (mode == .build) c.movables.clear();
        c.props.len = c.static_props;
        c.blocks.len = c.static_blocks;
        c.moved.clear();
        var slot: usize = 0;
        for (c.drop_boulders.constSlice()) |*b| {
            if (!b.solid) continue;
            const stands = b.stands();
            c.syncMovable(mode, &slot, &b.prop.box, stands);
            if (!stands) continue;
            const prop = b.prop;
            c.props.add(prop);
            c.lowest_sight_block = @min(c.lowest_sight_block, prop.box.bottom);
            c.solids_front = @max(c.solids_front, prop.box.z + prop.box.extentZ());
        }
        c.boulder_blocks = c.blocks.len - c.static_blocks;
        for (c.kegs.constSlice()) |*keg| if (keg.solid) c.syncMovable(mode, &slot, &keg.box, keg.stands());
        for (c.fragile.constSlice()) |*prop| if (prop.solid) c.syncMovable(mode, &slot, &prop.box, !prop.broken);
        for (c.bridges.constSlice()) |*span| if (span.raisedBox()) |box| c.syncMovable(mode, &slot, &box, !span.landed());
        std.debug.assert(slot == c.movables.len);
    }

    fn syncMovable(c: *Layout, comptime mode: Sync, slot: *usize, box: *const Block, stands: bool) void {
        if (mode == .build) c.movables.add(.{ .box = box.* });
        const m = &c.movables.slice()[slot.*];
        slot.* += 1;
        if (stands != (m.block != null)) c.moved.add(m.box);
        m.block = if (stands) @intCast(c.blocks.len) else null;
        if (stands) c.blocks.add(m.box);
    }

    pub fn restoreBridges(c: *Layout, states: []const bridge.Progress) bool {
        var changed = false;
        for (c.bridges.slice(), 0..) |*span, i| {
            const was_landed = span.landed();
            span.restore(if (i < states.len) states[i] else .{});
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
        var near = nearIn(&c.block_cells, c.blocks.len, a, b, pad);
        if (near.all != null or c.movables.len == 0) return near;
        const fixed = near.len;
        if (c.anyMovableNear(a, b, pad, &near, buckets.Near.add)) return .{ .all = c.blocks.len };
        if (near.len != fixed) near.order();
        return near;
    }

    pub fn anyBlockNear(c: *const Layout, a: V, b: V, pad: f32, context: anytype, comptime hit: fn (@TypeOf(context), usize) bool) bool {
        if (!c.block_cells.built) {
            for (0..c.blocks.len) |i| if (hit(context, i)) return true;
            return false;
        }
        return c.block_cells.anyNear(.spanning(a, b), pad, c.static_blocks, context, hit) or c.anyMovableNear(a, b, pad, context, hit);
    }

    fn anyMovableNear(c: *const Layout, a: V, b: V, pad: f32, context: anytype, comptime hit: fn (@TypeOf(context), usize) bool) bool {
        const Standing = struct {
            movables: []const Movable,
            context: @TypeOf(context),

            fn meet(s: *const @This(), slot: usize) bool {
                return hit(s.context, s.movables[slot].block orelse return false);
            }
        };
        const standing = Standing{ .movables = c.movables.constSlice(), .context = context };
        return c.movable_cells.anyNear(.spanning(a, b), pad, c.movables.len, &standing, Standing.meet);
    }

    pub fn touchesBody(c: *const Layout, rect: buckets.Rect) bool {
        if (anyWithin(&c.block_cells, c.blocks.constSlice()[0..c.static_blocks], blockRect, rect)) return true;
        if (anyWithin(&c.movable_cells, c.movables.constSlice(), movableRect, rect)) return true;
        if (anyWithin(&c.tree_cells, c.trees.constSlice(), treeRect, rect)) return true;
        if (anyWithin(&c.brazier_cells, c.braziers.constSlice(), brazierRect, rect)) return true;
        if (anyWithin(&c.bridge_cells, c.bridges.constSlice(), bridgeRect, rect)) return true;
        if (anyWithin(&c.gate_cells, c.gates.constSlice(), gateRect, rect)) return true;
        return c.uneven_ruins.words().len != 0 and anyWithin(&c.ruin_cells, c.ruins.constSlice(), ruinRect, rect);
    }

    fn anyWithin(cells: *const buckets.Buckets, items: anytype, comptime rectOf: anytype, rect: buckets.Rect) bool {
        const Overlap = struct {
            items: @TypeOf(items),
            rect: buckets.Rect,

            fn meet(o: *const @This(), i: usize) bool {
                return rectOf(o.items[i]).overlaps(o.rect);
            }
        };
        return cells.anyNear(rect, 0, items.len, &Overlap{ .items = items, .rect = rect }, Overlap.meet);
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

    pub fn bridgesNear(c: *const Layout, a: V, b: V, pad: f32) buckets.Near {
        return nearIn(&c.bridge_cells, c.bridges.len, a, b, pad);
    }

    pub fn gatesNear(c: *const Layout, a: V, b: V, pad: f32) buckets.Near {
        return nearIn(&c.gate_cells, c.gates.len, a, b, pad);
    }

    pub fn recordTrunkBurial(c: *Layout, i: usize, box: Block, ground: *const terrain.Ground) void {
        c.buried_trunks.setValue(i, belowGround(box, ground));
    }

    fn targetRect(t: Target) buckets.Rect {
        return blockRect(t.box);
    }

    pub fn blockRect(box: Block) buckets.Rect {
        return .around(box.x, box.z, box.extentX(), box.extentZ());
    }

    fn movableRect(m: Movable) buckets.Rect {
        return blockRect(m.box);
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

    pub fn bridgeRect(span: bridge.Span) buckets.Rect {
        const pad = span.sweep();
        return buckets.Rect.spanning(span.root, span.tip).padded(pad, pad);
    }

    pub fn gateRect(gate: Gate) buckets.Rect {
        const reach = gate.collisionReach();
        return .around(gate.x, gate.z, reach, reach);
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
        while (cells.next()) |c| low = @min(low, ground.cells.at(c).low());
    }
    return .{ bodyBand(low, 0)[0], bodyBand(seat, 0)[1] };
}

pub fn groundVariesBeside(ruin: *const Ruin, ground: *const terrain.Ground) bool {
    if (ground.flat) return false;
    const box = ruin.bounds;
    const window = terrain.Window.around(box.x, box.z, box.extentX() + actor_radius, box.extentZ() + actor_radius);
    var cells = window.clip(ground.floorWindow()).cells();
    while (cells.next()) |c| {
        if (ground.cells.at(c).low() < ruin.seat or ground.cells.at(c).upperBound() > ruin.seat) return true;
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
