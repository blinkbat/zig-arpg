const std = @import("std");
const rl = @import("raylib");
const V = rl.Vector3;
const v = V.init;
const calc = @import("calc.zig");
const ease = calc.ease;
const distSquaredXZ = calc.distSquaredXZ;
const distXZ = calc.distXZ;
const lengthXZ = calc.lengthXZ;
const closestPointXZ = calc.closestPointXZ;

const nav = @import("arena_navigation.zig");
const Routes = nav.Routes;
const clearWalkIn = nav.clearWalkIn;
pub const Pursuit = nav.Pursuit;
pub const visibility = @import("arena_sight.zig");
pub const SightBlocks = visibility.SightBlocks;
pub const Coverage = visibility.Coverage;
pub const masonry = @import("masonry.zig");
pub const terrain = @import("terrain.zig");
const world = @import("world.zig");
const script = @import("script.zig");
const buckets = @import("arena_buckets.zig");
const wood = @import("trunks.zig");
const scenery = @import("scenery.zig");
const foes = @import("foe_kind.zig");
const wardrobe = @import("wardrobe.zig");
const cave = @import("cave.zig");
pub const bridge = @import("bridge.zig");
pub const floor_y = masonry.floor_y;
pub const pillar_x: f32 = 1.4;
pub const pillar_width: f32 = 0.65;
pub const pillar_depth: f32 = 0.71;
pub const pillar_top: f32 = 2.41;
pub const lintel_y: f32 = 2.62;
pub const lintel_size = v(3.55, 0.43, 0.78);
pub const brazier_y: f32 = 0.66;
pub const brazier_radius: f32 = 0.45;
pub const brazier_base_radius: f32 = 0.24;
pub const brazier_sides = 10;
pub const brazier_lip_drop: f32 = 0.04;
pub const brazier_lip_y: f32 = brazier_y - brazier_lip_drop;
const brazier_taper = (brazier_radius - brazier_base_radius) / (brazier_lip_y - floor_y);

// The bowl's corner radius at local height `y`, from the base at the floor to the rim at the lip.
pub fn brazierRadiusAt(y: f32) f32 {
    return brazier_base_radius + (y - floor_y) * brazier_taper;
}
pub const actor_radius = terrain.actor_radius;
pub const touch_eps = terrain.touch_eps;
pub const body_clearance = terrain.body_clearance;

pub const max_gates = 32;
pub const max_braziers = 64;
pub const max_drawn_gates = PlacementCap.gates.drawn();
pub const max_drawn_braziers = PlacementCap.braziers.drawn();
pub const max_ruins = 128;
pub const max_props = 256;
const max_caves = 64;
const max_bridges = 32;
const max_locations = 64;
const wreck = @import("wreck.zig");
pub const max_blocks = max_gates * Gate.pillar_count + max_ruins * masonry.max_stones + max_chests + max_crystals + max_props * (1 + wreck.bow_blocks);
pub const max_sight_blocks = max_blocks + max_gates * (Gate.stone_count - Gate.pillar_count);
pub const max_trees = 1024;
pub const max_birds = 64;
pub const max_rats = 64;
pub const max_schools = 96;
pub const max_firefly_groups = 32;
pub const max_spawns = 96;
pub const max_chests = 32;
pub const max_crystals = 16;
pub const max_items = 64;
pub const BridgeFalls = std.BoundedArray(?f32, PlacementCap.limit(.bridges));
pub const GateLifts = std.BoundedArray(?f32, max_gates);
const BoulderFall = struct { id: u32, age: f32 };
pub const BoulderFalls = std.BoundedArray(BoulderFall, max_props);
pub const LayoutProgress = struct {
    bridges: BridgeFalls = .{},
    gates: GateLifts = .{},
    boulders: BoulderFalls = .{},
};
pub const OccupiedLadders = std.StaticBitSet(terrain.max_ladders);
pub const CutState = enum { sync, current };

pub const PlacementCap = enum {
    gates, braziers, ruins, trees, spawns, ramps, ladders, birds, schools, rats, items, chests, crystals, props, caves, bridges, locations, fireflies,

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

pub const Block = masonry.Block;
pub const Site = masonry.Site;
pub const Tree = wood.Tree;
pub const FoeKind = foes.Kind;
pub const Spawn = struct { kind: FoeKind, pos: V, yaw: f32 = 0, fitting: wardrobe.Fitting = .{}, time: world.SpawnTime = .always };

pub const FireflyGroup = struct {
    pos: V,
    scale: f32 = 1,
    seed: u64 = 0,
    time: world.SpawnTime = .dusk_night,

    pub fn of(p: world.Placement) FireflyGroup {
        return .{ .pos = v(p.x, floor_y + p.lift, p.z), .scale = p.scale, .seed = p.seed, .time = p.spawnTime() };
    }
};

pub fn facingOf(degrees: f32) V {
    const forward = masonry.Turn.of(degrees).forward();
    return v(forward.x, 0, forward.y);
}

pub fn spawnSlotsNeeded(spawns: []const Spawn) usize {
    var total: usize = 0;
    for (spawns) |spawn| total += spawn.kind.slotsNeeded();
    return total;
}
pub const Gate = struct {
    id: u32 = world.unplaced_id,
    x: f32,
    z: f32,
    // The ground it stands on, above the floor.
    y: f32 = 0,
    seed: u64 = 0,
    fitting: wardrobe.Fitting = .{},
    turn: masonry.Turn = .{},
    iron: bool = false,
    lift: ?f32 = null,

    pub const pillar_count = 2;
    pub const stone_count = pillar_count + 1;
    pub const lift_time: f32 = 0.9;
    pub const iron_width: f32 = 1.1;
    pub const iron_post_half: f32 = 0.09;
    pub const iron_half_span = iron_width + 2 * iron_post_half;
    pub const opening_side: f32 = -1;
    pub const iron_height: f32 = 2.12;
    pub const iron_post_height = iron_height * 2 + 0.18;

    pub fn pillars(g: Gate) [pillar_count]Block {
        var result: [pillar_count]Block = undefined;
        const w = if (g.iron) iron_post_half else pillar_width / 2;
        const d = if (g.iron) iron_post_half else pillar_depth / 2;
        const bottom = floor_y + g.y;
        const top = if (g.iron) bottom + iron_post_height else g.y + pillar_top;
        for (&result, [_]f32{ -1, 1 }) |*b, side| {
            const at = g.turn.apply(side * (if (g.iron) iron_width + w else pillar_x), 0);
            b.* = .{ .x = g.x + at.x, .z = g.z + at.y, .w = w, .d = d, .top = top, .bottom = bottom, .turn = g.turn };
        }
        return result;
    }

    pub fn lintelCenter(g: Gate) V {
        return v(g.x, g.y + lintel_y, g.z);
    }

    pub fn lintel(g: Gate) ?Block {
        return if (g.iron) null else g.overhead();
    }

    pub fn panel(g: Gate) ?Block {
        return if (g.iron) g.overhead() else null;
    }

    pub fn overhead(g: Gate) Block {
        if (g.iron) {
            const bottom = floor_y + g.y + iron_height * ease(g.lift orelse 0, 0, 1);
            return .{ .x = g.x, .z = g.z, .w = iron_width, .d = 0.075, .top = bottom + iron_height, .bottom = bottom, .turn = g.turn };
        }
        const c = g.lintelCenter();
        return .{ .x = c.x, .z = c.z, .w = lintel_size.x / 2, .d = lintel_size.z / 2, .top = c.y + lintel_size.y / 2, .bottom = c.y - lintel_size.y / 2, .turn = g.turn };
    }

    pub fn spansBody(box: Block, feet: f32) bool {
        const bottom, const top = bodyBand(feet, 0);
        return box.top > bottom and box.bottom <= top;
    }

    pub fn frame(g: Gate) std.BoundedArray(Block, stone_count) {
        var blocks: std.BoundedArray(Block, stone_count) = .{};
        blocks.appendSliceAssumeCapacity(&g.pillars());
        if (g.lintel()) |box| blocks.appendAssumeCapacity(box);
        return blocks;
    }

    fn solids(g: Gate) [stone_count]Block {
        return g.pillars() ++ [1]Block{g.overhead()};
    }
};

pub const FireKind = enum { brazier, standing_torch, wall_torch };

pub const Brazier = struct {
    kind: FireKind = .brazier,
    pos: V,
    foot: V,
    scale: f32,
    axis_x: V,
    axis_y: V,
    axis_z: V,
    contact: V,
    radius: f32,
    strike_bounds: terrain.Rect,
    strike_top: f32,
    seed: u64,
    fitting: wardrobe.Fitting = .{},

    pub const Fire = struct { light: f32, smoke: f32, flame_width: f32, flame_rise: f32 };
    const bowl_fire = Fire{ .light = 1, .smoke = 1, .flame_width = 0.83, .flame_rise = 0.59 };
    const torch_fire = Fire{ .light = 0.42, .smoke = 0.48, .flame_width = 0.235, .flame_rise = 0.38 };
    const torch_strike_half: f32 = 0.065;
    const torch_radius: f32 = 0.09;

    pub fn fire(b: Brazier) Fire {
        return switch (b.kind) {
            .brazier => bowl_fire,
            .standing_torch, .wall_torch => torch_fire,
        };
    }

    pub fn torchHead(b: Brazier) V {
        return switch (b.kind) {
            .wall_torch => v(0, 1.28, 0.31),
            .brazier, .standing_torch => v(0, 1.19, 0),
        };
    }

    pub const wall_plate_height: f32 = 0.92;

    pub fn torchFoot(b: Brazier) V {
        const head = b.torchHead();
        return if (b.grounded()) v(0, floor_y, 0) else v(0, head.y - 0.48, head.z - 0.10);
    }

    // Local z of the torch shaft's center line at height `y`.
    pub fn torchShaftZ(b: Brazier, y: f32) f32 {
        const head = b.torchHead();
        const foot = b.torchFoot();
        return std.math.lerp(foot.z, head.z, (y - foot.y) / (head.y - foot.y));
    }

    pub fn grounded(b: Brazier) bool {
        return switch (b.kind) {
            .wall_torch => false,
            .brazier, .standing_torch => true,
        };
    }

    pub fn blocksWalkAbove(b: Brazier, deck: ?f32) bool {
        return b.grounded() and blocksAboveDeck(b.strike_top, deck);
    }

    pub fn world(b: Brazier, p: V) V {
        const math = rl.math;
        const up = math.vector3Scale(b.axis_y, (p.y - floor_y) * b.scale);
        const side = math.vector3Scale(b.axis_x, p.x * b.scale);
        const forward = math.vector3Scale(b.axis_z, p.z * b.scale);
        return math.vector3Add(b.foot, math.vector3Add(up, math.vector3Add(side, forward)));
    }

    fn local(b: Brazier, p: V) V {
        const math = rl.math;
        const d = math.vector3Scale(math.vector3Subtract(p, b.foot), 1 / b.scale);
        return v(math.vector3DotProduct(d, b.axis_x), floor_y + math.vector3DotProduct(d, b.axis_y), math.vector3DotProduct(d, b.axis_z));
    }
};

pub fn blocksAboveDeck(top: f32, deck: ?f32) bool {
    return if (deck) |height| top > floor_y + height else true;
}
pub const Ruin = struct {
    site: Site,
    fabric: masonry.Fabric,
    bounds: Block,
    seat: f32 = 0,

    fn init(site: Site, seat: f32) Ruin {
        var ruin = Ruin{ .site = site, .fabric = masonry.Fabric.build(site), .bounds = site.bounds(), .seat = seat };
        ruin.bounds.bottom += site.lift;
        ruin.bounds.top += site.lift;
        if (site.lean.angle != 0) {
            for (ruin.fabric.stones[0..ruin.fabric.count]) |stone| {
                const box = site.prism(stone).bounds();
                const center = ruin.bounds.local(box.x, box.z);
                ruin.bounds.w = @max(ruin.bounds.w, @abs(center.x) + box.w);
                ruin.bounds.d = @max(ruin.bounds.d, @abs(center.y) + box.d);
                ruin.bounds.bottom = @min(ruin.bounds.bottom, box.bottom);
                ruin.bounds.top = @max(ruin.bounds.top, box.top);
            }
        }
        return ruin;
    }

    pub fn bodyBox(ruin: *const Ruin, stone: masonry.Stone, feet: f32) ?Block {
        return ruin.site.bodyBox(stone, feet);
    }
};

pub const Pickup = struct {
    pos: V,
    loot: world.Loot,

    pub fn of(p: world.Placement) Pickup {
        return .{ .pos = standing(p), .loot = p.loot };
    }
};

pub const Chest = struct {
    x: f32,
    z: f32,
    // The ground it stands on, above the floor.
    y: f32 = 0,
    turn: masonry.Turn = .{},
    loot: world.Loot = .default,

    pub const Anchor = struct {
        x: f32,
        z: f32,
        item: world.Item,
        y: ?f32 = null,
        loot: ?world.Loot = null,
        turn: ?masonry.Turn = null,

        pub fn contents(a: Anchor) world.Loot {
            return a.loot orelse .one(a.item);
        }

        pub fn matches(a: Anchor, c: Chest) bool {
            if (c.x != a.x or c.z != a.z or !a.contents().eql(c.loot) or (a.y != null and c.y != a.y.?)) return false;
            const turn = a.turn orelse return true;
            return std.math.approxEqAbs(f32, c.turn.c, turn.c, 0.000001) and std.math.approxEqAbs(f32, c.turn.s, turn.s, 0.000001);
        }
    };

    pub fn anchor(c: Chest) Anchor {
        return .{ .x = c.x, .z = c.z, .item = c.loot.first().?, .y = c.y, .loot = if (c.loot.total() == 1) null else c.loot };
    }

    pub fn block(c: Chest) Block {
        const size = @import("chest.zig");
        return .{ .x = c.x, .z = c.z, .w = size.half_width, .d = size.half_depth, .top = floor_y + c.y + size.height, .bottom = floor_y + c.y, .turn = c.turn };
    }
};

pub const Crystal = struct {
    x: f32,
    z: f32,
    // The ground it stands on, above the floor.
    y: f32 = 0,
    turn: masonry.Turn = .{},
    seed: u64 = 0,

    pub fn site(c: Crystal) @import("crystal.zig").Site {
        return .{ .foot = v(c.x, floor_y + c.y, c.z), .turn = c.turn, .seed = c.seed };
    }

    pub fn block(c: Crystal) Block {
        const size = @import("crystal.zig");
        return .{ .x = c.x, .z = c.z, .w = size.cluster_half, .d = size.cluster_half, .top = floor_y + c.y + size.cluster_height, .bottom = floor_y + c.y, .turn = c.turn };
    }
};

pub fn crystalOf(p: world.Placement) Crystal {
    return .{ .x = p.x, .z = p.z, .y = p.lift, .turn = .of(p.yaw), .seed = p.seed };
}

pub const Prop = struct {
    box: Block,
    hides: bool,
    bow: ?[wreck.bow_blocks]Block = null,
    prism: ?masonry.Prism = null,

    fn atEye(prop: *const Prop, eye: f32) ?Block {
        if (!prop.hides or !visibility.spansEye(prop.box.bottom, prop.box.top, eye)) return null;
        return if (prop.prism) |shape| shape.band(eye, eye) else prop.box;
    }
};

pub const DropBoulder = struct {
    id: u32,
    prop: Prop,
    trigger: ?world.Region,
    trigger_id: u32 = world.unplaced_id,
    roll: ?Roll = null,
    solid: bool,
    age: ?f32 = null,

    const Roll = struct { from: V, lift: f32, delay: f32 };
    pub const Pose = struct { foot: V, transform: rl.Matrix };
    pub const height: f32 = 3.5;
    const gravity: f32 = 19;
    pub const fall_time = @sqrt(2 * height / gravity);
    const roll_time: f32 = 1.10;

    pub fn editorLift(p: *const world.Placement) f32 {
        return if (p.isDropBoulder() and p.roll_to == null) height else 0;
    }

    pub fn rollTarget(p: *const world.Placement, floor: world.Floor) ?[2]f32 {
        var at = p.roll_to orelse return null;
        terrain.walkableOf(floor).clamp(&at[0], &at[1]);
        return at;
    }

    fn of(raw: world.Placement, ground: *const terrain.Ground, trigger: ?*const world.Placement) DropBoulder {
        var target = raw;
        const from = standing(ground.seat(raw)).add(v(0, floor_y, 0));
        var roll: ?Roll = null;
        if (rollTarget(&raw, ground.floor())) |at| {
            target.x = at[0];
            target.z = at[1];
            var random = raw.prng();
            roll = .{ .from = from, .lift = raw.lift, .delay = random.random().float(f32) * 0.24 };
        }
        const prop = propOf(ground.seat(target));
        return .{
            .id = raw.id,
            .prop = prop,
            .trigger = if (trigger) |loc| loc.region() else null,
            .trigger_id = if (trigger) |loc| loc.id else world.unplaced_id,
            .roll = roll,
            .solid = !belowGround(prop.box, ground),
        };
    }

    pub fn lift(b: *const DropBoulder) f32 {
        const age = b.age orelse return height;
        if (age >= fall_time) return 0;
        return @max(0, height - 0.5 * gravity * age * age);
    }

    fn duration(b: *const DropBoulder) f32 {
        return if (b.roll) |roll| roll.delay + roll_time else fall_time;
    }

    pub fn landed(b: *const DropBoulder) bool {
        return (b.age orelse return false) >= b.duration();
    }

    pub fn impactPoint(b: *const DropBoulder) V {
        const box = b.prop.box;
        return v(box.x, box.bottom, box.z);
    }

    const roll_split: f32 = 0.80;
    const roll_share: f32 = 0.96;

    fn landingBlocked(b: *const DropBoulder, hero: ?V, feet: []const V) bool {
        if (!b.solid) return false;
        if (hero) |at| if (b.obstructs(at)) return true;
        for (feet) |at| if (b.blocksLadderFoot(at)) return true;
        return false;
    }

    pub fn pose(b: *const DropBoulder, ground: *const terrain.Ground) Pose {
        const at = b.impactPoint();
        const roll = b.roll orelse {
            const y = b.lift();
            return .{ .foot = at.add(v(0, y, 0)), .transform = rl.math.matrixTranslate(0, y, 0) };
        };
        const time = calc.ramp(b.age orelse 0, roll.delay, b.duration());
        const progress = if (time < roll_split)
            roll_share * calc.ease(time, 0, roll_split)
        else
            roll_share + (1 - roll_share) * calc.ease(time, roll_split, 1);
        if (progress == 0) return .{ .foot = roll.from, .transform = rl.math.matrixIdentity() };
        var foot = rl.math.vector3Lerp(roll.from, at, progress);
        const radius = (b.prop.box.top - at.y) * 0.5;
        const hop = if (time < roll_split)
            0.82 * calc.arch(time / roll_split)
        else
            0.24 * calc.arch((time - roll_split) / (1 - roll_split));
        const support = floor_y + ground.rise(foot.x, foot.z) + roll.lift;
        foot.y = @max(foot.y, support) + hop * radius;
        const from = roll.from.add(v(0, radius, 0));
        const to = foot.add(v(0, radius, 0));
        const run = at.subtract(roll.from);
        const length = distXZ(roll.from, at);
        const turn = if (length > touch_eps)
            rl.math.matrixRotate(v(run.z / length, 0, -run.x / length), progress * length / radius + 0.17 * hop)
        else
            rl.math.matrixIdentity();
        const pivot = rl.math.matrixTranslate(-from.x, -from.y, -from.z);
        const settle = rl.math.matrixTranslate(to.x, to.y, to.z);
        return .{ .foot = foot, .transform = rl.math.matrixMultiply(rl.math.matrixMultiply(pivot, turn), settle) };
    }

    pub fn shedsDust(b: *const DropBoulder, dt: f32) bool {
        const roll = b.roll orelse return false;
        const travel = (b.age orelse return false) - roll.delay;
        const cadence: f32 = 5 / roll_time;
        return travel > 0 and !b.landed() and @floor(travel * cadence) > @floor((travel - dt) * cadence);
    }

    fn obstructs(b: *const DropBoulder, at: V) bool {
        const box = b.prop.box;
        return at.y < box.top - floor_y and box.within(at.x, at.z, actor_radius);
    }

    fn blocksLadderFoot(b: *const DropBoulder, at: V) bool {
        return b.prop.box.within(at.x, at.z, actor_radius);
    }

    fn advance(b: *DropBoulder, hero: ?V, reserved_feet: []const V, dt: f32) bool {
        if (b.landed()) return false;
        if (b.age == null) {
            const at = hero orelse return false;
            const trigger = b.trigger orelse return false;
            if (!trigger.contains(at.x, at.z)) return false;
            b.age = 0;
        }
        const next = b.age.? + dt;
        const end = b.duration();
        if (next >= end) {
            const blocked = b.landingBlocked(hero, reserved_feet);
            if (blocked) {
                b.age = @max(b.age.?, end - 0.02);
                return false;
            }
            b.age = end;
            return true;
        }
        b.age = next;
        return false;
    }
};

pub fn propOf(p: world.Placement) Prop {
    const shape = scenery.collision(p).?;
    return .{ .box = shape.box, .prism = shape.prism, .hides = scenery.hidesSight(p.kind), .bow = if (p.kind == .shipwreck) wreck.bowBlocks(p) else null };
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

pub fn chestOf(p: world.Placement) Chest {
    return .{ .x = p.x, .z = p.z, .y = p.lift, .turn = .of(p.yaw), .loot = p.loot };
}

pub const Layout = struct {
    showers: bool = false,
    underground: bool = false,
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
    braziers: std.BoundedArray(Brazier, PlacementCap.limit(.braziers)) = .{},
    ruins: std.BoundedArray(Ruin, PlacementCap.limit(.ruins)) = .{},
    uneven_ruins: std.StaticBitSet(max_ruins) = .initEmpty(),
    blocks: std.BoundedArray(Block, max_blocks) = .{},
    uneven_ruin_blocks: std.StaticBitSet(max_blocks) = .initEmpty(),
    trees: std.BoundedArray(Tree, PlacementCap.limit(.trees)) = .{},
    buried_trunks: std.StaticBitSet(max_trees) = .initEmpty(),
    spawns: std.BoundedArray(Spawn, PlacementCap.limit(.spawns)) = .{},
    props: std.BoundedArray(Prop, PlacementCap.limit(.props)) = .{},
    drop_boulders: std.BoundedArray(DropBoulder, max_props) = .{},
    static_props: usize = 0,
    static_blocks: usize = 0,
    bridges: std.BoundedArray(bridge.Span, PlacementCap.limit(.bridges)) = .{},
    cuts: wardrobe.Cuts = .{},
    solids_front: f32 = -std.math.inf(f32),
    lowest_sight_block: f32 = std.math.inf(f32),
    // Chests, crystals and props too low to hide anything follow these in `blocks`; they still stop bodies and blades.
    opaque_blocks: usize = 0,
    first_solid_box: usize = 0,
    block_cells: buckets.Buckets(max_blocks) = .{},
    tree_cells: buckets.Buckets(max_trees) = .{},
    ruin_cells: buckets.Buckets(max_ruins) = .{},

    fn opaqueBlocks(c: *const Layout) []const Block {
        return c.blocks.constSlice()[0..c.opaque_blocks];
    }

    fn landedBoulderBlocks(c: *const Layout) []const Block {
        return c.blocks.constSlice()[c.static_blocks..];
    }

    fn sameStoneGeometry(a: *const Layout, b: *const Layout) bool {
        inline for (.{ Layout.opaqueBlocks, Layout.landedBoulderBlocks }) |blocksOf| {
            const left = blocksOf(a);
            const right = blocksOf(b);
            if (left.len != right.len) return false;
            for (left, right) |*one, *other| if (!std.meta.eql(one.*, other.*)) return false;
        }
        if (a.gates.len != b.gates.len) return false;
        for (a.gates.constSlice(), b.gates.constSlice()) |one, other| {
            if (!std.meta.eql(one.lintel(), other.lintel())) return false;
        }
        return true;
    }

    fn index(c: *Layout) void {
        c.block_cells.build(c.blocks.constSlice(), blockRect);
        c.tree_cells.build(c.trees.constSlice(), treeRect);
        if (c.ruins.len != 0) c.ruin_cells.build(c.ruins.constSlice(), ruinRect);
    }

    fn syncBoulders(c: *Layout) void {
        c.props.len = c.static_props;
        c.blocks.len = c.static_blocks;
        for (c.drop_boulders.constSlice()) |*b| {
            if (!b.solid or !b.landed()) continue;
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

    fn nearBounds(a: V, b: V) buckets.Rect {
        return .{ .x0 = @min(a.x, b.x), .z0 = @min(a.z, b.z), .x1 = @max(a.x, b.x), .z1 = @max(a.z, b.z) };
    }

    fn nearIn(cells: anytype, count: usize, a: V, b: V, pad: f32) buckets.Near {
        const bounds = nearBounds(a, b);
        return cells.near(bounds.x0, bounds.z0, bounds.x1, bounds.z1, pad, count);
    }

    pub fn blocksNear(c: *const Layout, a: V, b: V, pad: f32) buckets.Near {
        return nearIn(&c.block_cells, c.blocks.len, a, b, pad);
    }

    pub fn anyBlockNear(c: *const Layout, a: V, b: V, pad: f32, context: anytype, comptime hit: fn (@TypeOf(context), usize) bool) bool {
        return c.block_cells.anyNear(nearBounds(a, b), pad, c.blocks.len, context, hit);
    }

    pub fn treesNear(c: *const Layout, a: V, b: V, pad: f32) buckets.Near {
        return nearIn(&c.tree_cells, c.trees.len, a, b, pad);
    }

    pub fn ruinsNear(c: *const Layout, a: V, b: V, pad: f32) buckets.Near {
        return nearIn(&c.ruin_cells, c.ruins.len, a, b, pad);
    }

    fn recordTrunkBurial(c: *Layout, i: usize, t: Tree, profile: *const wood.Limb, ground: *const terrain.Ground) void {
        var box = Block{ .x = t.x, .z = t.z, .w = 0, .d = 0, .top = floor_y + t.lift };
        for (profile.nodes[0..profile.len]) |node| {
            box.top = @max(box.top, node.p.y + t.lift + node.r);
            box.w = @max(box.w, @abs(node.p.x - t.x) + node.r);
            box.d = @max(box.d, @abs(node.p.z - t.z) + node.r);
        }
        c.buried_trunks.setValue(i, belowGround(box, ground));
    }

    fn blockRect(box: Block) buckets.Rect {
        return .{ .x0 = box.x - box.extentX(), .z0 = box.z - box.extentZ(), .x1 = box.x + box.extentX(), .z1 = box.z + box.extentZ() };
    }

    fn treeRect(t: Tree) buckets.Rect {
        const r = t.footRadius();
        return .{ .x0 = t.x - r, .z0 = t.z - r, .x1 = t.x + r, .z1 = t.z + r };
    }

    fn ruinRect(ruin: Ruin) buckets.Rect {
        return blockRect(ruin.bounds);
    }

    pub fn walkable(c: *const Layout) world.Floor {
        return terrain.walkableOf(c.floor);
    }
};

pub fn siteOf(p: world.Placement) Site {
    return .{
        .x = p.x,
        .z = p.z,
        .w = p.shape.w,
        .d = p.shape.d,
        .top = p.shape.top,
        .kind = world.sameTag(masonry.Kind, p.kind).?,
        .yaw = p.yaw,
        .mirror = p.shape.mirror,
        .missing = p.shape.missing,
        .lift = p.lift,
        .lean = .degrees(p.lean, p.lean_dir),
    };
}

pub fn treeOf(p: world.Placement) Tree {
    return .{
        .x = p.x,
        .z = p.z,
        .scale = if (p.kind == .bush) p.scale * wood.bush_scale else p.scale,
        .bush = p.kind == .bush,
        .seed = p.seed,
        .snag = p.kind == .snag,
        .turn = .of(p.yaw),
        .lean = .degrees(p.lean, p.lean_dir),
        .lift = p.lift,
        .sink = @max(0, -p.lift),
        .style = p.style,
    };
}

pub fn seatedTree(raw: world.Placement, ground: *const terrain.Ground) Tree {
    return treeAtLift(raw, ground.seat(raw).lift);
}

fn treeAtLift(raw: world.Placement, lift: f32) Tree {
    var t = treeOf(raw);
    t.lift = lift;
    return t;
}

pub const foeKind = world.Kind.spawnKind;

// Where a seated placement stands: its lift already includes the ground's rise.
pub fn standing(p: world.Placement) V {
    return v(p.x, p.lift, p.z);
}

pub fn spawnOf(p: world.Placement) Spawn {
    return .{ .kind = foeKind(p.kind).?, .pos = standing(p), .yaw = p.yaw, .time = p.spawnTime() };
}

pub fn fitted(value: anytype, fitting: wardrobe.Fitting) @TypeOf(value) {
    var dressed = value;
    dressed.fitting = fitting;
    return dressed;
}

pub fn gateOf(p: world.Placement) Gate {
    const iron = p.kind == .iron_gate;
    return .{
        .id = p.id,
        .x = p.x,
        .z = p.z,
        .y = p.lift,
        .seed = p.seed,
        .turn = if (iron) .of(p.yaw) else .{},
        .iron = iron,
    };
}

pub fn brazierOf(p: world.Placement) Brazier {
    const turn = masonry.Turn.of(p.yaw);
    const axes = wood.Lean.degrees(p.lean, p.lean_dir).axes(turn, 1);
    var b = Brazier{
        .kind = world.sameTag(FireKind, p.kind).?,
        .pos = undefined,
        .foot = v(p.x, floor_y + p.lift, p.z),
        .scale = p.scale,
        .axis_x = axes[0],
        .axis_y = axes[1],
        .axis_z = axes[2],
        .contact = undefined,
        .radius = undefined,
        .strike_bounds = undefined,
        .strike_top = undefined,
        .seed = p.seed,
    };
    if (p.kind != .brazier) {
        const head = b.torchHead();
        b.pos = b.world(head);
        b.radius = Brazier.torch_radius * p.scale;
        b.contact = b.pos;
        const bottom = b.world(b.torchFoot());
        const half = Brazier.torch_strike_half * b.scale;
        b.strike_top = @max(b.pos.y, bottom.y) + half * (@abs(b.axis_x.y) + @abs(b.axis_z.y));
        const dx = half * (@abs(b.axis_x.x) + @abs(b.axis_z.x)) + touch_eps;
        const dz = half * (@abs(b.axis_x.z) + @abs(b.axis_z.z)) + touch_eps;
        b.strike_bounds = .{
            .x0 = @min(b.pos.x, bottom.x) - dx,
            .x1 = @max(b.pos.x, bottom.x) + dx,
            .z0 = @min(b.pos.z, bottom.z) - dz,
            .z1 = @max(b.pos.z, bottom.z) + dz,
        };
        return b;
    }
    b.pos = b.world(v(0, brazier_y, 0));
    const lip = b.world(v(0, brazier_lip_y, 0));
    const offset = distXZ(lip, b.foot);
    const top = brazier_radius * p.scale;
    const base = brazier_base_radius * p.scale;
    b.strike_top = lip.y + top * @sqrt(b.axis_x.y * b.axis_x.y + b.axis_z.y * b.axis_z.y);
    b.radius = @max(top, (offset + top + base) / 2);
    const fraction = if (offset > 0) (b.radius - top) / offset else 0;
    b.contact = v(std.math.lerp(lip.x, b.foot.x, fraction), lip.y, std.math.lerp(lip.z, b.foot.z, fraction));
    const reach = b.radius + touch_eps;
    b.strike_bounds = .{ .x0 = b.contact.x - reach, .x1 = b.contact.x + reach, .z0 = b.contact.z - reach, .z1 = b.contact.z + reach };
    return b;
}

fn contains(a: Block, b: Block) bool {
    return @abs(a.x - b.x) + b.w <= a.w + touch_eps and @abs(a.z - b.z) + b.d <= a.d + touch_eps;
}

fn belowGround(box: Block, ground: *const terrain.Ground) bool {
    if (box.top > floor_y + ground.rise(box.x, box.z)) return false;
    const floor = ground.floor();
    const ex = box.extentX();
    const ez = box.extentZ();
    if (box.top > floor_y and (@abs(box.x) + ex > floor.hx or @abs(box.z) + ez > floor.hz)) return false;
    const window = terrain.Window.around(box.x, box.z, ex + terrain.cell, ez + terrain.cell);
    var cells = window.cells();
    while (cells.next()) |c| {
        if (box.top > floor_y + ground.cells[c].low()) return false;
    }
    return true;
}

// Stones of one ruin merge, in the ruin's own frame, into the fewest boxes that cover their footprint at body height.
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
        const pad = actor_radius + span.half_width;
        if (segmentNear(span.root, span.tip, box.x, box.z, box.extentX() + pad, box.extentZ() + pad)) return true;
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
        for (ruin.fabric.stones[0..ruin.fabric.count]) |stone| {
            const box = ruin.site.prism(stone).band(band[0], band[1]) orelse continue;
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
    const start = list.len;
    const result = &list.buffer;
    var n: usize = list.len;
    for (fabric.stones[0..fabric.count]) |stone| {
        var foot = stone.localBand(bottom, ceiling) orelse continue;
        var i = start;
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
            i = start;
        } else {
            if (n == result.len) return error.TooManyBlocks;
            result[n] = foot;
            n += 1;
        }
    }
    if (fabric.count > 0) for (result[start..n]) |*box| {
        box.* = fabric.stones[0].place(box.*);
    };
    list.len = n;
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
    // The recipes the trunk profiles follow; they outlive a load, which only invalidates the profiles.
    trunk_recipes: Recipes = .{},
    navigation: nav.Navigation = .{},
    sight_sections: [visibility.SightSource.count]SightSection = @splat(.{}),
    // The hero and the foes watching it look from different heights within one tick.
    observer_spare: SightSection = .{},
    sight_uses: u64 = 0,

    const SightSection = struct {
        generation: ?u64 = null,
        eye: f32 = 0,
        used: u64 = 0,
        blocks: std.BoundedArray(Block, max_sight_blocks) = .{},
    };

    pub fn create() !*Arena {
        const self = try gpa.create(Arena);
        self.init();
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

    pub fn groundMap(self: *const Arena) *const terrain.Ground {
        return &self.grounds[self.current_ground];
    }

    pub fn bridges(self: *const Arena) []const bridge.Span {
        return self.loaded_layout.bridges.constSlice();
    }

    pub fn fellBridge(self: *Arena, i: usize) void {
        const span = &self.loaded_layout.bridges.slice()[i];
        if (span.usable and span.fall == null) span.fall = 0;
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

    pub fn advanceGates(self: *Arena, dt: f32) void {
        var moved = false;
        for (self.loaded_layout.gates.slice()) |*gate| {
            const lift = gate.lift orelse continue;
            if (lift == 1) continue;
            gate.lift = @min(1, lift + dt / Gate.lift_time);
            moved = true;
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

    pub fn dropBoulders(self: *const Arena) []const DropBoulder {
        return self.loaded_layout.drop_boulders.constSlice();
    }

    pub const BoulderState = enum { none, pending, landed };
    pub const BoulderHold = enum { none, hold, escape };

    pub fn boulderState(self: *const Arena, trigger_id: u32) BoulderState {
        var found = false;
        for (self.dropBoulders()) |*boulder| {
            if (boulder.trigger_id != trigger_id) continue;
            if (!boulder.landed()) return .pending;
            found = true;
        }
        return if (found) .landed else .none;
    }

    pub fn boulderHold(self: *const Arena, trigger_id: u32, hero: V, climb: ?Climb) BoulderHold {
        const ladder_foot = if (climb) |c| blk: {
            const ladders = self.groundMap().ladders.constSlice();
            break :blk if (c.ladder < ladders.len) ladders[c.ladder].endpoint(.foot) else null;
        } else null;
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

    fn boulderFalls(self: *const Arena) BoulderFalls {
        var falls: BoulderFalls = .{};
        for (self.dropBoulders()) |*b| {
            if (b.age) |age| falls.appendAssumeCapacity(.{ .id = b.id, .age = age });
        }
        return falls;
    }

    pub fn landedBoulderBlocks(self: *const Arena) []const Block {
        return self.loaded_layout.landedBoulderBlocks();
    }

    pub fn advanceBoulders(self: *Arena, hero: ?V, dt: f32) std.StaticBitSet(max_props) {
        return self.advanceBouldersWithClimbers(hero, .initEmpty(), dt);
    }

    pub fn advanceBouldersWithClimbers(self: *Arena, hero: ?V, occupied: OccupiedLadders, dt: f32) std.StaticBitSet(max_props) {
        var reserved_feet = std.BoundedArray(V, terrain.max_ladders){};
        var climbs = occupied.iterator(.{});
        const ladders = self.groundMap().ladders.constSlice();
        while (climbs.next()) |i| {
            if (i < ladders.len) reserved_feet.appendAssumeCapacity(ladders[i].endpoint(.foot));
        }
        var landings = std.StaticBitSet(max_props).initEmpty();
        var collision_changed = false;
        for (self.loaded_layout.drop_boulders.slice(), 0..) |*b, i| {
            if (!b.advance(hero, reserved_feet.constSlice(), dt)) continue;
            landings.set(i);
            collision_changed = collision_changed or b.solid;
        }
        if (collision_changed) self.updateBoulderCollision();
        return landings;
    }

    pub fn resetBoulders(self: *Arena) void {
        const changed = self.landedBoulderBlocks().len != 0;
        for (self.loaded_layout.drop_boulders.slice()) |*b| b.age = null;
        if (changed) self.updateBoulderCollision();
    }

    fn updateBoulderCollision(self: *Arena) void {
        self.loaded_layout.syncBoulders();
        self.refreshLadders();
        self.navigation.invalidateRoutes();
        self.generation += 1;
    }

    fn refreshLadders(self: *Arena) void {
        const changed = self.grounds[self.current_ground].closeLadders(@as(*const Layout, self.loaded_layout), clearOfProps);
        if (changed) self.navigation.invalidateTerrain();
    }

    pub fn walkingHeight(self: *const Arena, p: V) f32 {
        const ground = self.groundMap().rise(p.x, p.z);
        return @max(ground, bridgeSupport(self.loaded_layout, p, p.y) orelse ground);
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

    pub fn grounded(self: *const Arena, p: V) V {
        return v(p.x, self.rise(p.x, p.z), p.z);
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

    // One table for play and the editor: each load and each edit keeps every worn cut in its slot.
    pub fn cuts(self: *const Arena) *const wardrobe.Cuts {
        return &self.loaded_layout.cuts;
    }

    pub fn syncCuts(self: *Arena, placements: []const world.Placement) !void {
        try self.loaded_layout.cuts.sync(placements);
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
        return .{ .bridges = self.bridgeFalls(), .gates = self.gateLifts(), .boulders = self.boulderFalls() };
    }

    pub fn loadPlayablePrepared(self: *Arena, w: *const world.World, options: PlayableOptions, context: anytype, comptime prepare: anytype) !PlayableArrival {
        const recipes = options.recipes orelse self.trunk_recipes;
        try self.stageUsing(w, null, options.retained orelse &self.loaded_layout.cuts, recipes, .sync);
        const ground = self.stagingGround();
        if (options.progress) |progress| self.restoreLayoutProgress(progress, ground);
        const door = if (options.door) |id| try doorIn(self.staging, id) else null;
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
                for (progress.boulders.constSlice()) |fall| {
                    if (boulder.id != fall.id) continue;
                    boulder.age = fall.age;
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
        if (progress.boulders.len != 0 or progress.bridges.len != 0 or progress.gates.len != 0) {
            _ = ground.closeLadders(@as(*const Layout, staged), clearOfProps);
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
        return doorIn(self.loaded_layout, id);
    }

    fn doorIn(layout: *const Layout, id: u32) !cave.Site {
        for (layout.caves.constSlice()) |*site| {
            if (site.id != id or !site.hasMouth()) continue;
            if (!clearOfProps(layout, site.landing())) return error.BlockedDoor;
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
        const ground = &self.grounds[self.current_ground];
        try self.stageLayout(w, ground, &self.loaded_layout.cuts, self.trunk_recipes, cuts_state);
        _ = ground.closeLadders(@as(*const Layout, self.staging), clearOfProps);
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
        _ = ground.closeLadders(@as(*const Layout, self.staging), clearOfProps);
    }

    fn stageLayout(self: *Arena, w: *const world.World, ground: *const terrain.Ground, retained: *const wardrobe.Cuts, recipes: Recipes, cuts_state: CutState) !void {
        var ladders: usize = 0;
        var ramps: usize = 0;
        var locations: usize = 0;
        for (w.placements.items) |*p| switch (p.kind) {
            .ladder => ladders += 1,
            .ramp => ramps += 1,
            .location => locations += 1,
            else => {},
        };
        if (ladders > PlacementCap.limit(.ladders)) return error.TooManyLadders;
        if (ramps > PlacementCap.limit(.ramps)) return error.TooManyRamps;
        if (locations > PlacementCap.limit(.locations)) return error.TooManyLocations;
        const next = self.staging;
        next.* = .{ .floor = ground.floor(), .start = ground.startPosition(w.start), .start_yaw = w.start.yaw, .cuts = retained.* };
        next.showers = w.climate == .showers;
        next.underground = w.climate == .cave;
        var cave_count: usize = 0;
        const DropTrigger = struct { name: []const u8, placement: ?*const world.Placement, scripted: bool };
        var drop_triggers: std.BoundedArray(DropTrigger, max_props) = .{};
        if (cuts_state == .sync) try next.cuts.sync(w.placements.items);
        for (w.placements.items) |*record| {
            const raw = record.*;
            const cap = PlacementCap.of(raw.kind) orelse continue;
            const p = ground.seat(raw);
            const fitting = next.cuts.fitting(p);
            switch (cap) {
                .gates => next.gates.append(fitted(gateOf(p), fitting)) catch return error.TooManyGates,
                .braziers => next.braziers.append(fitted(brazierOf(p), fitting)) catch return error.TooManyBraziers,
                .ruins => {
                    next.ruins.append(Ruin.init(siteOf(p), ground.rise(p.x, p.z))) catch return error.TooManyRuins;
                },
                .trees => {
                    const t = treeAtLift(raw, p.lift);
                    const i = next.trees.len;
                    next.trees.append(t) catch return error.TooManyTrees;
                    if (t.sink > 0) next.recordTrunkBurial(i, t, &wood.grow(t, recipes).trunk, ground);
                },
                .spawns => next.spawns.append(fitted(spawnOf(p), fitting)) catch return error.TooManySpawns,
                .items => next.items.append(.of(p)) catch return error.TooManyItems,
                .chests => next.chests.append(chestOf(p)) catch return error.TooManyChests,
                .crystals => next.crystals.append(crystalOf(p)) catch return error.TooManyCrystals,
                .birds => next.birds.append(p) catch return error.TooManyBirds,
                .rats => next.rats.append(p) catch return error.TooManyRats,
                .schools => next.schools.append(p) catch return error.TooManySchools,
                .fireflies => next.fireflies.append(.of(p)) catch return error.TooManyFireflyGroups,
                .props => {
                    if (next.props.len + next.drop_boulders.len == max_props) return error.TooManyProps;
                    if (raw.isDropBoulder()) {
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
                    } else next.props.appendAssumeCapacity(propOf(p));
                },
                .bridges => next.bridges.append(bridge.Span.of(raw, ground, fitting)) catch return error.TooManyBridges,
                .caves => {
                    cave_count += 1;
                    if (cave_count > PlacementCap.limit(.caves)) return error.TooManyCaves;
                    if (cave.site(raw, ground)) |at| next.caves.appendAssumeCapacity(at);
                },
                .ramps, .ladders, .locations => {},
            }
        }
        if (spawnSlotsNeeded(next.spawns.constSlice()) > foes.slots) return error.TooManySpawns;
        for (next.gates.constSlice()) |gate| {
            next.blocks.appendSlice(&gate.pillars()) catch return error.TooManyBlocks;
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
        for (next.braziers.constSlice()) |b| next.solids_front = @max(next.solids_front, b.contact.z + b.radius);
        for (next.blocks.constSlice()) |box| next.solids_front = @max(next.solids_front, box.z + box.extentZ());
        next.index();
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
            if (t.sink > 0) self.loaded_layout.recordTrunkBurial(i, t, profile, ground);
            top.* = -std.math.inf(f32);
            reach.* = 0;
            for (profile.nodes[0..profile.len]) |*node| {
                node.p.y += t.lift;
                top.* = @max(top.*, node.p.y);
                // The octagon's faces include both axes, so its half-width bounds it along x and z.
                reach.* = @max(reach.*, @abs(node.p.x - t.x) + node.r, @abs(node.p.z - t.z) + node.r);
            }
            reach.* += touch_eps;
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
            for (gate.solids()) |box| {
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
            for (ruin.fabric.stones[0..ruin.fabric.count]) |stone| {
                const box = if (ruin.site.lean.angle == 0)
                    stone.footprint(std.math.inf(f32)) orelse continue
                else
                    ruin.site.prism(stone).bounds();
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
        for (self.braziers()) |b| {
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
        return fitsIn(self.loaded_layout, self.groundMap(), p, radius);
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
        cache.blocks.len = 0;
        for (self.gates()) |gate| for (gate.frame().constSlice()) |box| {
            if (visibility.spansEye(box.bottom, box.top, eye)) cache.blocks.appendAssumeCapacity(box);
        };
        for (self.ruins()) |*ruin| addRuinBlocks(&cache.blocks, ruin, .{ .eye = eye }) catch unreachable;
        for (self.loaded_layout.props.constSlice()) |*prop| {
            if (prop.atEye(eye)) |box| cache.blocks.appendAssumeCapacity(box);
        }
        cache.generation = self.generation;
        cache.eye = eye;
        return cache.blocks.constSlice();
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
            for (gate.solids()) |box| {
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
        const strike = terrain.Rect{ .x0 = @min(a.x, b.x), .x1 = @max(a.x, b.x), .z0 = @min(a.z, b.z), .z1 = @max(a.z, b.z) };
        for (self.loaded_layout.braziers.constSlice()) |*brazier| {
            const bounds = brazier.strike_bounds;
            if (strike.x0 > bounds.x1 or strike.x1 < bounds.x0 or strike.z0 > bounds.z1 or strike.z1 < bounds.z0) continue;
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
            const ra = brazierRadiusAt(start.y) * calc.apothem(brazier_sides);
            const rb = brazierRadiusAt(end.y) * calc.apothem(brazier_sides);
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
        const ground = self.groundMap();
        for (ground.ladders.constSlice(), 0..) |l, i| {
            if (!l.usable) continue;
            const along = (pos.x - l.x) * l.dx + (pos.z - l.z) * l.dz;
            const across = @abs((pos.x - l.x) * l.dz - (pos.z - l.z) * l.dx);
            const into = if (heading) |direction| direction.x * l.dx + direction.z * l.dz else 0;
            if (across > ladder_reach) continue;
            if (@abs(pos.y - l.low) < terrain.climb and along > -ladder_mount_foot and along <= 0 and (heading == null or into > ladder_mount_facing)) return .{ .ladder = @intCast(i), .t = 0, .up = true };
            if (@abs(pos.y - l.high) < terrain.climb and along >= 0 and along < ladder_mount_top and (heading == null or into < -ladder_mount_facing)) return .{ .ladder = @intCast(i), .t = 1, .up = false };
        }
        return null;
    }

    // True once the body steps off at the far end.
    pub fn climbStep(self: *const Arena, c: *Climb, pos: *V, face: *V, dt: f32) bool {
        const ground = self.groundMap();
        if (c.ladder >= ground.ladders.len) return true;
        const l = ground.ladders.constSlice()[c.ladder];
        const rate = terrain.climb_speed / (l.high - l.low) * dt;
        const next = std.math.clamp(if (c.up) c.t + rate else c.t - rate, 0, 1);
        const done = if (c.up) next == 1 else next == 0;
        const exit = l.endpoint(if (c.up) .top else .foot);
        if (done and !clearOfProps(self.loaded_layout, exit)) {
            if (clearOfProps(self.loaded_layout, l.endpoint(if (c.up) .foot else .top))) c.up = !c.up;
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
    // `polygonContact` takes clockwise points; the rim runs anticlockwise, and its first edge still comes first.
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

fn pushFromOverhead(c: *const Layout, p: *V, feet: f32, radius: f32) bool {
    var pushed = false;
    for (c.gates.constSlice()) |gate| {
        const box = gate.overhead();
        if (Gate.spansBody(box, feet) and pushFromBox(p, box, radius)) pushed = true;
    }
    var uneven = c.uneven_ruins.iterator(.{});
    while (uneven.next()) |i| {
        const ruin = &c.ruins.constSlice()[i];
        if (!ruin.bounds.near(p.x, p.z, radius)) continue;
        for (ruin.fabric.stones[0..ruin.fabric.count]) |stone| {
            const box = ruin.bodyBox(stone, feet) orelse continue;
            if (pushFromBox(p, box, radius)) pushed = true;
        }
    }
    return pushed;
}

const Supported = struct { pos: V, deck: ?f32 };

fn avoidProps(c: *const Layout, point: V, from_height: f32, radius: f32) ?Supported {
    var p = point;
    var corrected = false;
    for (c.bridges.constSlice()) |span| {
        if (span.landed()) continue;
        const center = span.trunkCenter();
        if (terrain.pushFrom(&p.x, &p.z, center.x, center.z, radius + span.half_width)) corrected = true;
    }
    var deck = bridgeSupport(c, p, from_height);
    for (c.braziers.constSlice()) |b| {
        if (!b.blocksWalkAbove(deck)) continue;
        if (terrain.pushFrom(&p.x, &p.z, b.contact.x, b.contact.z, radius + b.radius)) {
            corrected = true;
            deck = bridgeSupport(c, p, from_height);
        }
    }
    // Each push moves the body, so the bodies still ahead are found again around where it now stands.
    var trees = c.treesNear(p, p, radius);
    while (trees.next()) |i| {
        if (c.buried_trunks.isSet(i)) continue;
        const contact = treeContact(p, c.trees.constSlice()[i], radius);
        if (p.x == contact.x and p.z == contact.z) continue;
        corrected = true;
        p = contact;
        deck = bridgeSupport(c, p, from_height);
        trees = c.treesNear(p, p, radius);
        trees.skipBelow(i + 1);
    }
    if (pushFromOverhead(c, &p, deck orelse from_height, radius)) {
        corrected = true;
        deck = bridgeSupport(c, p, from_height);
    }
    var blocks = c.blocksNear(p, p, radius);
    while (blocks.next()) |i| {
        if (c.uneven_ruin_blocks.isSet(i)) continue;
        const box = c.blocks.constSlice()[i];
        if (!blocksAboveDeck(box.top, deck)) continue;
        if (!pushFromBox(&p, box, radius)) continue;
        deck = bridgeSupport(c, p, from_height);
        corrected = true;
        blocks = c.blocksNear(p, p, radius);
        blocks.skipBelow(i + 1);
    }
    if (corrected and !clearOfPropsAbove(c, p, deck, radius)) return null;
    return .{ .pos = p, .deck = deck };
}

fn clearOfProps(c: *const Layout, p: V) bool {
    return clearOfPropsAbove(c, p, null, actor_radius);
}

fn fitsIn(c: *const Layout, ground: *const terrain.Ground, p: V, radius: f32) bool {
    if (!c.floor.inset(radius).contains(p.x, p.z)) return false;
    const deck = bridgeSupport(c, p, p.y);
    if (deck) |y| {
        if (!ground.clearsAboveWithRadius(p.x, p.z, y, radius)) return false;
    } else if (!ground.fitsBodyWithRadius(p.x, p.z, p.y, radius)) return false;
    return clearOfPropsAbove(c, p, deck, radius);
}

fn startNear(c: *const Layout, ground: *const terrain.Ground, target: V) ?V {
    return startIn(c, ground, target) orelse nearestGroundIn(c, ground, target);
}

fn nearestGroundIn(c: *const Layout, ground: *const terrain.Ground, target: V) ?V {
    const floor = ground.floor();
    var cells = terrain.Window.floor(floor.hx, floor.hz).cells();
    var best: ?V = null;
    var distance = std.math.inf(f32);
    while (cells.next()) |index| {
        const x, const z = terrain.center(index);
        const pos = v(x, ground.rise(x, z), z);
        const d = distSquaredXZ(pos, target);
        if (d >= distance or !fitsIn(c, ground, pos, actor_radius)) continue;
        best = pos;
        distance = d;
    }
    return best;
}

fn clearOfPropsAbove(c: *const Layout, p: V, deck: ?f32, radius: f32) bool {
    if (!nav.clearWalkAbove(c, p, p, deck, radius)) return false;
    var at = p;
    const feet = deck orelse p.y;
    if (pushFromOverhead(c, &at, feet, radius - touch_eps)) return false;
    for (c.bridges.constSlice()) |span| {
        if (span.landed()) continue;
        const limit = radius + span.half_width - touch_eps;
        if (distSquaredXZ(p, span.trunkCenter()) < limit * limit) return false;
    }
    var trees = c.treesNear(p, p, radius);
    while (trees.next()) |i| {
        if (!c.buried_trunks.isSet(i) and distSquaredXZ(treeContact(p, c.trees.constSlice()[i], radius), p) > touch_eps * touch_eps) return false;
    }
    return true;
}

fn startIn(c: *const Layout, ground: *const terrain.Ground, target: V) ?V {
    if (c.walkable().contains(target.x, target.z)) {
        if (bridgeSupport(c, target, target.y)) |deck| {
            const p = v(target.x, deck, target.z);
            if (@abs(deck - target.y) <= touch_eps and
                ground.clearsAboveWithRadius(p.x, p.z, p.y, actor_radius) and
                clearOfPropsAbove(c, p, deck, actor_radius)) return p;
        }
    }
    var x = target.x;
    var z = target.z;
    c.walkable().clamp(&x, &z);
    const start = v(x, ground.rise(x, z), z);
    var p = moveStep(c, ground, start, start, actor_radius);
    p.y = ground.rise(p.x, p.z);
    if (!ground.fitsBody(p.x, p.z, p.y) or !clearOfProps(c, p)) return null;
    return p;
}

fn displaced(a: V, b: V) bool {
    return @abs(a.x - b.x) + @abs(a.z - b.z) > touch_eps;
}

fn moveStep(c: *const Layout, ground: *const terrain.Ground, from: V, next: V, radius: f32) V {
    const step = slide(c, ground, from, next, radius) orelse Supported{ .pos = from, .deck = bridgeSupport(c, from, from.y) };
    if (step.deck != null) return step.pos;
    return landing(c, ground, from, step.pos, radius) orelse from;
}

fn bridgeSupport(c: *const Layout, p: V, height: f32) ?f32 {
    var support: ?f32 = null;
    for (c.bridges.constSlice()) |span| if (span.support(p.x, p.z, height)) |y| {
        support = if (support) |other| @max(other, y) else y;
    };
    return support;
}

// A step ends only where the body fits at its new height, nudged clear of the walls there; a gap narrower than it is a wall.
fn landing(c: *const Layout, ground: *const terrain.Ground, from: V, p: V, radius: f32) ?V {
    const land = ground.rise(p.x, p.z);
    if (land >= from.y or ground.fitsBodyWithRadius(p.x, p.z, land, radius)) {
        if (land != from.y and !clearOfPropsAbove(c, v(p.x, land, p.z), null, radius)) return null;
        return p;
    }
    var q = p;
    if (!ground.push(&q.x, &q.z, radius, land + terrain.climb)) return null;
    c.floor.inset(radius).clamp(&q.x, &q.z);
    const settled = ground.rise(q.x, q.z);
    if (@abs(settled - land) > terrain.stride_reach) return null;
    if (!ground.fitsBodyWithRadius(q.x, q.z, settled, radius)) return null;
    if (!clearOfPropsAbove(c, v(q.x, settled, q.z), null, radius)) return null;
    return q;
}

fn slide(c: *const Layout, ground: *const terrain.Ground, from: V, next: V, radius: f32) ?Supported {
    var support = avoidProps(c, next, from.y, radius) orelse return null;
    var p = support.pos;
    const walkable = c.floor.inset(radius);
    if (support.deck) |deck| {
        if (!walkable.contains(p.x, p.z) or !ground.clearsAboveWithRadius(p.x, p.z, deck, radius)) return null;
        return support;
    }
    if (!ground.flat) {
        const props = p;
        const clear = ground.push(&p.x, &p.z, radius, from.y + terrain.climb);
        if (!clear and !ground.fitsBodyWithRadius(p.x, p.z, from.y, radius)) return null;
        if (props.x != next.x or props.z != next.z or props.x != p.x or props.z != p.z) {
            const again = avoidProps(c, p, from.y, radius) orelse return null;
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
        if (!clearOfPropsAbove(c, p, null, radius)) return null;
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

    // Offsets from a trunk's axis through its octagon of half-width ra at `a` and rb at `b`.
    pub fn octagon(t: *Interval, ax: f32, az: f32, bx: f32, bz: f32, ra: f32, rb: f32) bool {
        for (wood.normals) |n| if (!t.band(ax * n.x + az * n.z, bx * n.x + bz * n.z, ra, rb)) return false;
        return true;
    }
};

pub fn segmentNear(a: V, b: V, x: f32, z: f32, rx: f32, rz: f32) bool {
    return @min(a.x, b.x) <= x + rx and @max(a.x, b.x) >= x - rx and
        @min(a.z, b.z) <= z + rz and @max(a.z, b.z) >= z - rz;
}

const clear_sight: f32 = 1;
const blocked_sight: f32 = 0;

fn bridgeContact(a: V, b: V, pose: bridge.Pose, radius: f32) ?Interval {
    var t = Interval{};
    const la = pose.local(a);
    const lb = pose.local(b);
    const axial_pad = radius * lengthXZ(pose.axis);
    if (!t.slab(la.z, lb.z, -axial_pad, pose.length + axial_pad)) return null;
    const wa = pose.span.widthAt(la.z / pose.length);
    const wb = pose.span.widthAt(lb.z / pose.length);
    const padding: ?Interval.ProfilePadding = if (radius == 0) null else .{
        .x_axis = v(pose.span.turn.c, 0, -pose.span.turn.s),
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
// A body mounts from within these distances of the foot or top, facing the ladder past `ladder_mount_facing`.
const ladder_mount_foot = actor_radius + 0.2;
const ladder_mount_top = actor_radius + 0.3;
const ladder_mount_facing: f32 = 0.6;
pub const ladder_approach: f32 = 0.6;
const ground_skin: f32 = 0.01;

test {
    _ = buckets;
}

fn nearSomething(random: std.Random, scene: *const Arena) V {
    const layout = scene.loaded_layout;
    const center = switch (random.uintLessThan(u8, 3)) {
        0 => if (layout.blocks.len > 0) blk: {
            const box = layout.blocks.constSlice()[random.uintLessThan(usize, layout.blocks.len)];
            break :blk v(box.x, 0, box.z);
        } else v(0, 0, 0),
        1 => if (layout.trees.len > 0) blk: {
            const t = layout.trees.constSlice()[random.uintLessThan(usize, layout.trees.len)];
            break :blk v(t.x, 0, t.z);
        } else v(0, 0, 0),
        else => v((random.float(f32) * 2 - 1) * scene.halfX(), 0, (random.float(f32) * 2 - 1) * scene.halfZ()),
    };
    const x = center.x + (random.float(f32) * 2 - 1) * 2.5;
    const z = center.z + (random.float(f32) * 2 - 1) * 2.5;
    return v(x, scene.rise(x, z), z);
}

test "bucketed collision answers match a full scan on flat and rough maps" {
    for ([_][]const u8{ world.fixture_map, world.cliffs_fixture }) |name| {
        var map = try world.loadBundled(name);
        defer map.deinit();
        const scene = try Arena.create();
        defer scene.destroy();
        try scene.load(&map);
        const indexed = scene.loaded_layout;
        try std.testing.expect(indexed.block_cells.built and indexed.tree_cells.built and indexed.ruin_cells.built);
        const full = try std.testing.allocator.create(Layout);
        defer std.testing.allocator.destroy(full);
        full.* = indexed.*;
        full.block_cells.built = false;
        full.tree_cells.built = false;
        const ground = scene.groundMap();
        var prng = std.Random.DefaultPrng.init(11);
        const random = prng.random();
        for (0..3000) |_| {
            const a = nearSomething(random, scene);
            const b = if (random.boolean()) nearSomething(random, scene) else v(a.x + (random.float(f32) * 2 - 1) * 0.5, a.y, a.z + (random.float(f32) * 2 - 1) * 0.5);
            try std.testing.expectEqual(clearWalkIn(full, a, b), clearWalkIn(indexed, a, b));
            try std.testing.expectEqual(avoidProps(full, a, a.y, actor_radius), avoidProps(indexed, a, a.y, actor_radius));
            try std.testing.expectEqual(clearOfProps(full, b), clearOfProps(indexed, b));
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
            defer {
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
            try std.testing.expectEqual(raised, fixture.blocksWalkAbove(middle.y));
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
    terrain.paint(&map, 0, 6, -4, 4, 1);
    _ = try map.add(.{ .kind = .ladder, .x = -0.25, .z = 0.25, .yaw = 90 });
    _ = try map.add(.{ .kind = .location, .x = -3, .z = 0, .shape = .{ .w = 1, .d = 1 }, .location_name = world.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = terrain.Ladder.top_standoff, .z = 0.25, .scale = 0.5, .location_name = world.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = -terrain.Ladder.foot_standoff, .z = 0.25, .scale = 0.5, .location_name = world.boundedName("collapse") });
    const area = try Arena.create();
    defer area.destroy();
    try area.load(&map);
    const heading = v(1, 0, 0);
    const from = v(-terrain.Ladder.foot_standoff, 0, 0.25);
    var climb = area.ladderStart(from, heading).?;
    var pos = from;
    var face = heading;
    try std.testing.expect(!area.climbStep(&climb, &pos, &face, 0.1));
    var occupied = OccupiedLadders.initEmpty();
    occupied.set(climb.ladder);
    const landings = area.advanceBouldersWithClimbers(v(-3, 0, 0), occupied, DropBoulder.fall_time);
    try std.testing.expect(landings.isSet(0) and !landings.isSet(1));
    try std.testing.expect(area.ladderStart(from, heading) == null);
    const full_climb = terrain.step / terrain.climb_speed;
    try std.testing.expect(!area.climbStep(&climb, &pos, &face, full_climb));
    try std.testing.expect(area.climbStep(&climb, &pos, &face, full_climb));
    try std.testing.expectEqual(from, pos);
    try std.testing.expect(area.advanceBoulders(v(-3, 0, 0), DropBoulder.fall_time).isSet(1));
    area.resetBoulders();
    try std.testing.expect(area.ladderStart(from, heading) != null);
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
        try std.testing.expect(!nav.crossesCircle(side, detour, t.x, t.z, t.radius() + actor_radius) and distXZ(detour, far) > 0.1);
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

test "a sunk trunk stays inside its foot through the whole walking band above the ground" {
    for ([_]world.Kind{ .tree, .bush, .snag }) |kind| for (0..24) |seed| {
        const t = treeOf(.{ .kind = kind, .x = 1, .z = 2, .seed = seed, .lean = 6, .lean_dir = 30, .lift = -world.max_lift });
        const trunk = wood.grow(t, .{}).trunk;
        for (trunk.nodes[1..trunk.len], trunk.nodes[0 .. trunk.len - 1]) |node, prior| {
            if (prior.p.y + t.lift >= masonry.body_height) break;
            try std.testing.expect(wood.gauge(node.p.x - t.x, node.p.z - t.z) <= t.footRadius() - node.r + 0.0001);
        }
    };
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

test "a leaning torch's strike bounds include the full posed shaft" {
    for ([_]world.Kind{ .standing_torch, .wall_torch }) |kind| {
        const torch = brazierOf(.{ .kind = kind, .x = 2, .z = -3, .yaw = 60, .lean = world.max_lean, .lean_dir = 20 });
        const bounds = torch.strike_bounds;
        const head = torch.torchHead();
        const half = Brazier.torch_strike_half;
        for ([_]f32{ torch.torchFoot().y, head.y }) |y| {
            const shaft = torch.torchShaftZ(y);
            for ([_]f32{ -half, half }) |x| {
                for ([_]f32{ shaft - half, shaft + half }) |z| {
                    const corner = torch.world(v(x, y, z));
                    try std.testing.expect(corner.x >= bounds.x0 and corner.x <= bounds.x1);
                    try std.testing.expect(corner.z >= bounds.z0 and corner.z <= bounds.z1);
                }
            }
        }
    }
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
