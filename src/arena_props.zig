const std = @import("std");
const map_items = @import("map_items.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const rl = @import("raylib");
const calc = @import("calc.zig");
const visibility = @import("arena_sight.zig");
const masonry = @import("masonry.zig");
const terrain = @import("terrain.zig");
const wood = @import("trunks.zig");
const scenery = @import("scenery.zig");
const foes = @import("foe_kind.zig");
const wardrobe = @import("wardrobe.zig");
const wreck = @import("wreck.zig");
const camp = @import("camp.zig");
const candles = @import("candles.zig");
const gen = @import("generation.zig");
const wagon = @import("wagon.zig");
const wunda = @import("wunda.zig");
const Placing = @import("placing.zig").Placing;

const V = rl.Vector3;
const v = V.init;
const ease = calc.ease;
const distXZ = calc.distXZ;
const actor_radius = terrain.actor_radius;
const touch_eps = terrain.touch_eps;
const Block = masonry.Block;
const Site = masonry.Site;
const Tree = wood.Tree;
const FoeKind = foes.Kind;
const bodyBand = masonry.bodyBand;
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

pub fn brazierRadiusAt(y: f32) f32 {
    return brazier_base_radius + (y - floor_y) * brazier_taper;
}
const CrackSource = @import("lantern_hazards.zig").Source;
pub const BoulderState = struct { id: u32, age: ?f32, cracks: u8 = 0, crack_age: f32 = 0, crack_source: CrackSource = .{}, mending: bool = false };
pub const Spawn = struct {
    kind: FoeKind,
    pos: V,
    yaw: f32 = 0,
    fitting: wardrobe.Fitting = .{},
    time: placement.SpawnTime = .always,
    ai: ?foes.AI = null,
    toad: @import("great_twinned_toad.zig").Build = .{},
    fungal: @import("fungal_warden.zig").Build = .{},
    brawler: @import("fungal_brawler.zig").Build = .{},
    mimic_seed: u64 = 0,
};

pub const FireflyGroup = struct {
    pos: V,
    scale: f32 = 1,
    seed: u64 = 0,
    time: placement.SpawnTime = .dusk_night,

    pub fn of(p: placement.Placement) FireflyGroup {
        return .{ .pos = footOf(p), .scale = p.scale, .seed = p.seed, .time = p.spawnTime() };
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
    id: u32 = placement.unplaced_id,
    x: f32,
    z: f32,
    // The ground it stands on, above the floor.
    y: f32 = 0,
    seed: u64 = 0,
    fitting: wardrobe.Fitting = .{},
    turn: masonry.Turn = .{},
    iron: bool = false,
    fog: ?Fog = null,
    lift: ?f32 = null,

    pub const Fog = struct {
        half_width: f32,
        height: f32,
        mist: Mist = .{},

        pub const half_depth: f32 = 0.39;
    };

    pub const Mist = struct {
        boss: ?usize = null,
        locked: bool = false,
        cleared: bool = false,
        opacity: f32 = 1,
        warmth: f32 = 0,

        const clear_time: f32 = 1.25;
        const warm_time: f32 = 0.35;

        pub fn advance(m: *Mist, dt: f32) void {
            m.opacity = calc.fadeToward(m.opacity, !m.cleared, dt / clear_time);
            m.warmth = calc.fadeToward(m.warmth, m.locked, dt / warm_time);
        }
    };

    pub const Pillars = std.BoundedArray(Block, pillar_count);
    pub const Solids = std.BoundedArray(Block, stone_count);
    pub const pillar_count = 2;
    pub const stone_count = pillar_count + 1;
    pub const lift_time: f32 = 0.9;
    pub const iron_width: f32 = 1.1;
    const iron_half_depth: f32 = 0.075;
    pub const iron_post_half: f32 = 0.09;
    pub const iron_half_span = iron_width + 2 * iron_post_half;
    pub const opening_side: f32 = -1;
    pub const iron_height: f32 = 2.12;
    pub const iron_post_top = iron_height * 2;
    pub const iron_post_height = iron_post_top + 0.18;

    pub fn pillars(g: Gate) Pillars {
        var result: Pillars = .{};
        if (g.fog != null) return result;
        const w = if (g.iron) iron_post_half else pillar_width / 2;
        const d = if (g.iron) iron_post_half else pillar_depth / 2;
        const bottom = floor_y + g.y;
        const top = if (g.iron) bottom + iron_post_height else g.y + pillar_top;
        for ([_]f32{ -1, 1 }) |side| {
            const at = g.turn.apply(side * (if (g.iron) iron_width + w else pillar_x), 0);
            result.appendAssumeCapacity(.{ .x = g.x + at.x, .z = g.z + at.y, .w = w, .d = d, .top = top, .bottom = bottom, .turn = g.turn });
        }
        return result;
    }

    pub fn mist(g: *Gate) ?*Mist {
        return if (g.fog) |*door| &door.mist else null;
    }

    pub fn lintelCenter(g: Gate) V {
        return v(g.x, g.y + lintel_y, g.z);
    }

    pub fn lintel(g: Gate) ?Block {
        if (g.iron or g.fog != null) return null;
        const c = g.lintelCenter();
        return .{ .x = c.x, .z = c.z, .w = lintel_size.x / 2, .d = lintel_size.z / 2, .top = c.y + lintel_size.y / 2, .bottom = c.y - lintel_size.y / 2, .turn = g.turn };
    }

    pub fn panel(g: Gate) ?Block {
        if (g.iron) return g.overhead();
        const door = g.fog orelse return null;
        if (door.mist.cleared) return null;
        const bottom = floor_y + g.y;
        return .{ .x = g.x, .z = g.z, .w = door.half_width, .d = Fog.half_depth, .top = bottom + door.height, .bottom = bottom, .turn = g.turn };
    }

    pub fn overhead(g: Gate) ?Block {
        if (g.iron) {
            const bottom = floor_y + g.y + iron_height * ease(g.lift orelse 0, 0, 1);
            return .{ .x = g.x, .z = g.z, .w = iron_width, .d = iron_half_depth, .top = bottom + iron_height, .bottom = bottom, .turn = g.turn };
        }
        return if (g.fog != null) g.panel() else g.lintel();
    }

    pub fn spansBody(box: Block, feet: f32) bool {
        const bottom, const top = bodyBand(feet, 0);
        return box.top > bottom and box.bottom <= top;
    }

    pub fn frame(g: Gate) Solids {
        return g.withPillars(g.lintel());
    }

    pub fn collisionReach(g: Gate) f32 {
        if (g.fog) |door| return door.half_width + Fog.half_depth;
        if (g.iron) return @max(iron_half_span + iron_post_half, iron_width + iron_half_depth);
        return @max(pillar_x + (pillar_width + pillar_depth) / 2, (lintel_size.x + lintel_size.z) / 2);
    }

    pub fn solids(g: Gate) Solids {
        return g.withPillars(g.overhead());
    }

    fn withPillars(g: Gate, top: ?Block) Solids {
        var blocks: Solids = .{};
        blocks.appendSliceAssumeCapacity(g.pillars().constSlice());
        if (top) |box| blocks.appendAssumeCapacity(box);
        return blocks;
    }

    pub fn sightBlocks(g: Gate) Solids {
        return if (g.iron) g.frame() else g.solids();
    }
};

pub const FireKind = enum { brazier, standing_torch, wall_torch, campfire, lantern_post, wagon, wunda, frost_bowl, smoldering_campfire, candles, melting_candles, candelabra, ritual_stand };
pub const Element = enum { fire, frost };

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
    style: ?gen.Style = null,
    fitting: wardrobe.Fitting = .{},
    starts_lit: bool = true,
    burning: bool = true,
    heat: f32 = 1,

    pub const Fire = struct {
        light: f32,
        smoke: f32,
        flame_width: f32,
        flame_rise: f32,

        fn brighter(full: Fire, light: f32) Fire {
            var out = full;
            out.light = light;
            return out;
        }
    };
    const bowl_fire = Fire{ .light = 1, .smoke = 1, .flame_width = 0.83, .flame_rise = 0.59 };
    const camp_fire = Fire{ .light = 3, .smoke = bowl_fire.smoke, .flame_width = bowl_fire.flame_width, .flame_rise = bowl_fire.flame_rise };
    const embers = Fire{ .light = 0.09, .smoke = 0.7, .flame_width = 0, .flame_rise = 0 };
    const torch_fire = Fire{ .light = 0.42, .smoke = 0.48, .flame_width = 0.235, .flame_rise = 0.38 };
    const lantern_fire = Fire{ .light = 0.42, .smoke = 0, .flame_width = 0.105, .flame_rise = 0.15 };
    const candle_flame = Fire{ .light = 0.3, .smoke = 0, .flame_width = 0.085, .flame_rise = 0.14 };
    const cold_glow = Fire{ .light = 0.3, .smoke = 0, .flame_width = 0.83, .flame_rise = 0.45 };
    pub const full_sight_light = @min(bowl_fire.light, camp_fire.light, torch_fire.light, lantern_fire.light, cold_glow.light);
    const kindle_time: f32 = 0.35;
    const snuff_time: f32 = 0.3;
    const lantern_glow = v(0, 0.05, 0);
    pub const torch_strike_half: f32 = 0.065;
    const torch_radius: f32 = 0.09;

    fn fullFire(b: Brazier) Fire {
        return switch (b.kind) {
            .brazier => bowl_fire,
            .campfire => camp_fire,
            .smoldering_campfire => embers,
            .standing_torch, .wall_torch, .wunda => torch_fire,
            .lantern_post, .wagon => lantern_fire,
            .frost_bowl => cold_glow,
            .candles, .melting_candles => candle_flame,
            .ritual_stand => candle_flame.brighter(0.36),
            .candelabra => candle_flame.brighter(lantern_fire.light),
        };
    }

    pub fn fire(b: Brazier) Fire {
        const full = b.fullFire();
        return .{ .light = full.light * b.heat, .smoke = full.smoke * b.heat, .flame_width = full.flame_width * @sqrt(b.heat), .flame_rise = full.flame_rise * b.heat };
    }

    pub fn sightShare(b: Brazier) f32 {
        return @min(1, b.fire().light / full_sight_light);
    }

    pub fn bowled(b: Brazier) bool {
        return bowlKind(b.kind);
    }

    pub fn flames(b: Brazier) bool {
        return b.kind != .frost_bowl and b.fullFire().flame_rise > 0;
    }

    pub fn switchable(b: Brazier) bool {
        return switch (b.kind) {
            inline else => |kind| comptime @field(placement.Kind, @tagName(kind)).has(.unlit),
        };
    }

    pub fn unlit(b: Brazier) bool {
        return b.switchable() and !b.burning;
    }

    pub fn besideBody(b: Brazier, feet: f32) bool {
        const bottom, const top = bodyBand(feet, 0);
        return b.strike_top > bottom and b.world(b.torchFoot()).y <= top;
    }

    pub fn source(b: Brazier) ?Element {
        return switch (b.kind) {
            .brazier, .standing_torch, .wall_torch => if (b.burning) .fire else null,
            .campfire => .fire,
            .frost_bowl => .frost,
            .smoldering_campfire, .lantern_post, .wagon, .wunda, .candles, .melting_candles, .candelabra, .ritual_stand => null,
        };
    }

    pub const Exchange = struct { carries: ?Element, burning: bool };

    pub fn exchange(b: Brazier, carries: ?Element) Exchange {
        if (b.switchable()) if (carries) |element| return .{ .carries = element, .burning = element == .fire };
        return .{ .carries = b.source() orelse carries, .burning = b.burning };
    }

    pub fn reacts(b: Brazier, carries: ?Element) bool {
        const after = b.exchange(carries);
        return after.carries != carries or after.burning != b.burning;
    }

    pub const Catch = struct {
        const margin: f32 = 0.2;
        base: V,
        rise: f32,
        radius: f32,

        pub fn heart(c: Catch) V {
            return c.base.add(v(0, 0.45 * c.rise, 0));
        }

        pub fn crossedBy(c: Catch, from: V, to: V) ?f32 {
            var t = @import("arena_motion.zig").Interval{};
            const a = from.subtract(c.base);
            const b = to.subtract(c.base);
            return if (t.slab(a.y, b.y, -margin, c.rise + margin) and t.octagon(a.x, a.z, b.x, b.z, c.radius, c.radius)) t.low else null;
        }
    };

    pub fn catches(b: Brazier) ?Catch {
        switch (b.kind) {
            .smoldering_campfire, .lantern_post, .wagon, .wunda, .candles, .melting_candles, .candelabra, .ritual_stand => return null,
            .brazier, .standing_torch, .wall_torch, .campfire, .frost_bowl => {},
        }
        const full = b.fullFire();
        return .{ .base = b.flameBase(), .rise = full.flame_rise * b.scale, .radius = 0.5 * full.flame_width * b.scale + Catch.margin };
    }

    pub fn smoulder(b: *Brazier, dt: f32) bool {
        const goal: f32 = if (b.burning) 1 else 0;
        if (b.heat == goal) return false;
        b.heat = calc.approach(b.heat, goal, dt / snuff_time, dt / kindle_time);
        return true;
    }

    pub fn sameFixture(a: *const Brazier, b: *const Brazier) bool {
        var other = b.*;
        other.burning = a.burning;
        other.heat = a.heat;
        return std.meta.eql(a.*, other);
    }

    pub fn carried(b: Brazier) bool {
        return switch (b.kind) {
            .brazier, .standing_torch, .wall_torch, .frost_bowl => false,
            .campfire, .smoldering_campfire, .lantern_post, .wagon, .wunda, .candles, .melting_candles, .candelabra, .ritual_stand => true,
        };
    }

    pub fn flameBase(b: Brazier) V {
        return b.world(switch (b.kind) {
            .brazier, .frost_bowl => v(0, brazier_lip_y - 0.048, 0),
            .standing_torch, .wall_torch, .wunda => b.torchHead(),
            .campfire, .smoldering_campfire => v(0, camp.hearth_y, 0),
            .lantern_post => camp.flameIn(camp.post_hook),
            .wagon => camp.flameIn(wagon.lantern_hook),
            .candles, .melting_candles, .candelabra, .ritual_stand => b.torchHead(),
        });
    }

    pub fn torchHead(b: Brazier) V {
        return switch (b.kind) {
            .wall_torch => v(0, 1.28, 0.31),
            .brazier, .standing_torch, .frost_bowl => v(0, 1.19, 0),
            .campfire, .smoldering_campfire => v(0, camp.hearth_y + 0.3, 0),
            .lantern_post => camp.flameIn(camp.post_hook).add(lantern_glow),
            .wagon => camp.flameIn(wagon.lantern_hook).add(lantern_glow),
            .wunda => wunda.flame(),
            inline .candles, .melting_candles, .candelabra, .ritual_stand => |kind| candles.glow(@field(candles.Holder, @tagName(kind))),
        };
    }

    pub const wall_plate_height: f32 = 0.92;

    pub fn torchFoot(b: Brazier) V {
        const head = b.torchHead();
        return if (b.grounded()) v(0, floor_y, 0) else v(0, head.y - 0.48, head.z - 0.10);
    }

    pub fn torchShaftZ(b: Brazier, y: f32) f32 {
        const head = b.torchHead();
        const foot = b.torchFoot();
        return std.math.lerp(foot.z, head.z, (y - foot.y) / (head.y - foot.y));
    }

    pub fn grounded(b: Brazier) bool {
        return switch (b.kind) {
            .wall_torch, .campfire, .smoldering_campfire, .lantern_post, .wagon, .wunda, .candles, .melting_candles, .candelabra, .ritual_stand => false,
            .brazier, .standing_torch, .frost_bowl => true,
        };
    }

    pub fn blocksWalk(b: Brazier, stance: Stance) bool {
        return b.grounded() and stance.meets(b.strike_top, b.contact.x, b.contact.z);
    }

    pub fn world(b: Brazier, p: V) V {
        const math = rl.math;
        const up = math.vector3Scale(b.axis_y, (p.y - floor_y) * b.scale);
        const side = math.vector3Scale(b.axis_x, p.x * b.scale);
        const forward = math.vector3Scale(b.axis_z, p.z * b.scale);
        return math.vector3Add(b.foot, math.vector3Add(up, math.vector3Add(side, forward)));
    }

    // Mesh points measure their height from the floor.
    pub fn onMesh(b: Brazier, p: V) V {
        return b.world(p.add(v(0, floor_y, 0)));
    }

    pub fn local(b: Brazier, p: V) V {
        const math = rl.math;
        const d = math.vector3Scale(math.vector3Subtract(p, b.foot), 1 / b.scale);
        return v(math.vector3DotProduct(d, b.axis_x), floor_y + math.vector3DotProduct(d, b.axis_y), math.vector3DotProduct(d, b.axis_z));
    }
};

pub const Stance = struct {
    deck: ?f32 = null,
    on: ?struct { ground: *const terrain.Ground, at: V } = null,

    pub fn meets(s: Stance, top: f32, x: f32, z: f32) bool {
        if (s.deck) |height| return top > floor_y + height;
        const on = s.on orelse return true;
        if (top > floor_y + on.at.y) return true;
        return on.ground.direct(.{ x, on.ground.rise(x, z), z }, .{ on.at.x, on.at.z });
    }
};

pub const Ruin = struct {
    site: Site,
    fabric: masonry.Fabric,
    bounds: Block,
    seat: f32 = 0,
    posed: [masonry.max_stones]masonry.Prism = undefined,

    pub fn init(site: Site, seat: f32) Ruin {
        var ruin = Ruin{ .site = site, .fabric = masonry.Fabric.build(site), .bounds = site.bounds(), .seat = seat };
        ruin.bounds.bottom += site.lift;
        ruin.bounds.top += site.lift;
        if (site.lean.angle != 0) {
            for (ruin.fabric.stones[0..ruin.fabric.count], ruin.posed[0..ruin.fabric.count]) |stone, *prism| {
                prism.* = site.prism(stone);
                const box = prism.bounds();
                const center = ruin.bounds.local(box.x, box.z);
                ruin.bounds.w = @max(ruin.bounds.w, @abs(center.x) + box.w);
                ruin.bounds.d = @max(ruin.bounds.d, @abs(center.y) + box.d);
                ruin.bounds.bottom = @min(ruin.bounds.bottom, box.bottom);
                ruin.bounds.top = @max(ruin.bounds.top, box.top);
            }
        }
        return ruin;
    }

    pub fn bodyBox(ruin: *const Ruin, index: usize, feet: f32) ?Block {
        if (ruin.site.lean.angle == 0) return ruin.site.bodyBox(ruin.fabric.stones[index], feet);
        const low, const high = masonry.bodyBand(feet, 0);
        return ruin.posed[index].band(low, high);
    }
};

pub const Pickup = struct {
    pos: V,
    loot: map_items.Loot,
    fitting: wardrobe.Fitting = .{},

    pub fn of(p: placement.Placement) Pickup {
        return .{ .pos = standing(p), .loot = p.loot };
    }
};

pub const Chest = struct {
    x: f32,
    z: f32,
    // The ground it stands on, above the floor.
    y: f32 = 0,
    turn: masonry.Turn = .{},
    loot: map_items.Loot = .default,
    fitting: wardrobe.Fitting = .{},

    pub const Anchor = struct {
        x: f32,
        z: f32,
        item: map_items.Item,
        y: ?f32 = null,
        loot: ?map_items.Loot = null,
        turn: ?masonry.Turn = null,

        pub fn contents(a: Anchor) map_items.Loot {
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
        return standingBlock(c.x, c.z, c.y, size.half_width, size.half_depth, size.height, c.turn);
    }
};

pub const Crystal = struct {
    name: map_names.Name = map_names.no_name,
    x: f32,
    z: f32,
    // The ground it stands on, above the floor.
    y: f32 = 0,
    turn: masonry.Turn = .{},
    seed: u64 = 0,
    fitting: wardrobe.Fitting = .{},

    pub fn site(c: Crystal) @import("crystal.zig").Site {
        return .{ .foot = v(c.x, floor_y + c.y, c.z), .turn = c.turn, .seed = c.seed };
    }

    pub fn block(c: Crystal) Block {
        const size = @import("crystal.zig");
        return standingBlock(c.x, c.z, c.y, size.cluster_half, size.cluster_half, size.cluster_height, c.turn);
    }
};

fn standingBlock(x: f32, z: f32, ground: f32, half_width: f32, half_depth: f32, height: f32, turn: masonry.Turn) Block {
    return .{ .x = x, .z = z, .w = half_width, .d = half_depth, .top = floor_y + ground + height, .bottom = floor_y + ground, .turn = turn };
}

pub fn crystalOf(p: placement.Placement) Crystal {
    return .{ .name = p.crystal_name, .x = p.x, .z = p.z, .y = p.lift, .turn = .of(p.yaw), .seed = p.seed };
}

pub const Prop = struct {
    box: Block,
    hides: bool,
    wings: ?[wreck.bow_blocks]Block = null,
    prism: ?masonry.Prism = null,

    pub fn atEye(prop: *const Prop, eye: f32) ?Block {
        if (!prop.hides or !visibility.spansEye(prop.box.bottom, prop.box.top, eye)) return null;
        return if (prop.prism) |shape| shape.band(eye, eye) else prop.box;
    }
};

pub const Breakage = enum { none, cracked, broke };

pub const DropBoulder = struct {
    id: u32,
    prop: Prop,
    trigger: ?placement.Region,
    trigger_id: u32 = placement.unplaced_id,
    roll: ?Roll = null,
    solid: bool,
    age: ?f32 = null,
    drops: bool = true,
    placing: Placing,
    seed: u64,
    round: bool = true,
    brittle: u8 = 0,
    cracks: u8 = 0,
    crack_age: f32 = 0,
    crack_source: CrackSource = .{},
    mending: bool = false,
    presence: f32 = 1,

    const Roll = struct { from: V, lift: f32, delay: f32 };
    pub const Pose = struct { foot: V, transform: rl.Matrix, radius_scale: f32 = 1 };
    pub const height: f32 = 3.5;
    const gravity: f32 = 19;
    pub const fall_time = @sqrt(2 * height / gravity);
    const roll_time: f32 = 1.10;
    const crumble_time: f32 = 0.7;
    const mend_time: f32 = 1.2;

    pub fn editorLift(p: *const placement.Placement) f32 {
        return if (p.isDropBoulder() and p.roll_to == null) height else 0;
    }

    pub fn rollTarget(p: *const placement.Placement, floor: terrain_grid.Floor) ?[2]f32 {
        if (!p.isDropBoulder()) return null;
        var at = p.roll_to orelse return null;
        terrain.walkableOf(floor).clamp(&at[0], &at[1]);
        return at;
    }

    pub fn of(raw: placement.Placement, ground: *const terrain.Ground, trigger: ?*const placement.Placement) DropBoulder {
        var target = raw;
        const seated = ground.seat(raw);
        const from = footOf(seated);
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
            .trigger_id = if (trigger) |loc| loc.id else placement.unplaced_id,
            .roll = roll,
            .solid = !belowGround(prop.box, ground),
            .drops = raw.isDropBoulder(),
            .placing = .of(seated),
            .seed = raw.seed,
            .round = raw.isRound(),
            .brittle = raw.brittle,
        };
    }

    pub fn lift(b: *const DropBoulder) f32 {
        if (!b.drops) return 0;
        const age = b.age orelse return height;
        if (age >= fall_time) return 0;
        return @max(0, height - 0.5 * gravity * age * age);
    }

    pub fn duration(b: *const DropBoulder) f32 {
        return if (b.roll) |roll| roll.delay + roll_time else fall_time;
    }

    pub fn landed(b: *const DropBoulder) bool {
        return !b.drops or (b.age orelse return false) >= b.duration();
    }

    pub fn broken(b: *const DropBoulder) bool {
        return b.brittle != 0 and b.cracks >= b.brittle;
    }

    pub fn stands(b: *const DropBoulder) bool {
        return b.landed() and !b.broken();
    }

    pub fn crack(b: *DropBoulder, source: CrackSource) Breakage {
        if (b.brittle == 0 or !b.stands()) return .none;
        b.cracks += 1;
        b.crack_age = 0;
        b.crack_source = source;
        return if (b.broken()) .broke else .cracked;
    }

    pub fn mend(b: *DropBoulder) void {
        b.cracks = 0;
        b.crack_age = 0;
        b.crack_source = .{};
        b.mending = false;
    }

    pub fn state(b: *const DropBoulder) ?BoulderState {
        if (b.age == null and b.cracks == 0) return null;
        return .{ .id = b.id, .age = b.age, .cracks = b.cracks, .crack_age = b.crack_age, .crack_source = b.crack_source, .mending = b.mending };
    }

    pub fn restore(b: *DropBoulder, saved: BoulderState) void {
        b.age = saved.age;
        b.cracks = saved.cracks;
        b.crack_age = saved.crack_age;
        b.crack_source = saved.crack_source;
        b.mending = saved.mending;
        b.presence = if (b.broken()) 0 else 1;
    }

    pub fn weather(b: *DropBoulder, dt: f32) void {
        b.crack_age += dt;
        b.presence = calc.approach(b.presence, if (b.broken()) 0 else 1, dt / crumble_time, dt / mend_time);
    }

    pub fn pose(b: *const DropBoulder, ground: *const terrain.Ground) Pose {
        var motion = b.fallen(ground);
        if (b.cracks == 0) return motion;
        const foot = motion.foot;
        const slump = if (b.broken()) ease(1 - b.presence, 0, 1) else 0;
        const hit = ease(b.crack_age, 0, 0.12);
        const rattle = 0.02 * @exp(-6 * b.crack_age) * @sin(70 * b.crack_age);
        const size = b.prop.box.top - b.prop.box.bottom;
        const way = std.math.tau * @as(f32, @floatFromInt(b.seed % 97)) / 97;
        const lean = rl.math.matrixRotate(v(@cos(way), 0, @sin(way)), 0.055 * hit * @as(f32, @floatFromInt(b.cracks)) + rattle);
        motion.radius_scale = 1 + 0.3 * slump;
        const squash = rl.math.matrixScale(motion.radius_scale, 1 - 0.75 * slump, motion.radius_scale);
        const away = rl.math.matrixTranslate(-foot.x, -foot.y, -foot.z);
        const back = rl.math.matrixTranslate(foot.x, foot.y - 0.02 * size * hit, foot.z);
        const strained = rl.math.matrixMultiply(rl.math.matrixMultiply(away, rl.math.matrixMultiply(squash, lean)), back);
        motion.transform = rl.math.matrixMultiply(motion.transform, strained);
        return motion;
    }

    pub fn impactPoint(b: *const DropBoulder) V {
        const box = b.prop.box;
        return v(box.x, box.bottom, box.z);
    }

    const roll_split: f32 = 0.80;
    const roll_share: f32 = 0.96;

    pub fn landingBlocked(b: *const DropBoulder, hero: ?V, feet: []const V) bool {
        if (!b.solid) return false;
        if (hero) |at| if (b.obstructs(at)) return true;
        for (feet) |at| if (b.blocksLadderFoot(at)) return true;
        return false;
    }

    fn fallen(b: *const DropBoulder, ground: *const terrain.Ground) Pose {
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

    pub fn advance(b: *DropBoulder, hero: ?V, reserved_feet: []const V, dt: f32) bool {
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

pub fn propOf(p: placement.Placement) Prop {
    const shape = scenery.collision(p).?;
    return .{ .box = shape.box, .prism = shape.prism, .hides = scenery.hidesSight(p.kind), .wings = scenery.wings(p) };
}

pub fn chestOf(p: placement.Placement) Chest {
    return .{ .x = p.x, .z = p.z, .y = p.lift, .turn = .of(p.yaw), .loot = p.loot };
}

pub fn siteOf(p: placement.Placement) Site {
    return .{
        .x = p.x,
        .z = p.z,
        .w = p.shape.w,
        .d = p.shape.d,
        .top = p.shape.top,
        .kind = placement.sameTag(masonry.Kind, p.kind).?,
        .yaw = p.yaw,
        .mirror = p.shape.mirror,
        .missing = p.shape.missing,
        .lift = p.lift,
        .lean = .degrees(p.lean, p.lean_dir),
    };
}

pub fn treeOf(p: placement.Placement) Tree {
    return .{
        .x = p.x,
        .z = p.z,
        .scale = if (p.kind == .bush) p.scale * wood.bush_scale else p.scale,
        .bush = p.kind == .bush,
        .seed = p.seed,
        .snag = p.kind == .snag or p.kind == .fungal_snag,
        .fungal = p.kind == .fungal_snag,
        .turn = .of(p.yaw),
        .lean = .degrees(p.lean, p.lean_dir),
        .lift = p.lift,
        .sink = @max(0, -p.lift),
        .style = p.style,
    };
}

pub fn seatedTree(raw: placement.Placement, ground: *const terrain.Ground) Tree {
    return treeAtLift(raw, ground.seat(raw).lift);
}

pub fn treeAtLift(raw: placement.Placement, lift: f32) Tree {
    var t = treeOf(raw);
    t.lift = lift;
    return t;
}

pub const foeKind = placement.Kind.spawnKind;

// Seated lift already includes ground rise.
pub fn standing(p: placement.Placement) V {
    return v(p.x, p.lift, p.z);
}

pub fn footOf(p: placement.Placement) V {
    return v(p.x, floor_y + p.lift, p.z);
}

pub fn spawnOf(p: placement.Placement) Spawn {
    var spawn = Spawn{ .kind = foeKind(p.kind).?, .pos = standing(p), .yaw = p.yaw, .time = p.spawnTime(), .ai = p.ai };
    switch (foes.Behavior.of(spawn.kind)) {
        .mimic => spawn.mimic_seed = p.seed,
        .great_twinned_toad => spawn.toad = .{
            .size = p.scale,
            .seed = p.seed,
            .style = p.style,
            .lean = p.lean,
            .direction = p.lean_dir,
        },
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .sporeling, .skeleton_warrior, .fire_imp, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {},
        .fungal_oaf, .fungal_ravager => spawn.brawler = .{ .seed = p.seed, .style = p.style },
        .fungal_warden => spawn.fungal = .{ .size = p.scale, .seed = p.seed, .style = p.style },
    }
    return spawn;
}

pub fn fitted(value: anytype, fitting: wardrobe.Fitting) @TypeOf(value) {
    var dressed = value;
    dressed.fitting = fitting;
    return dressed;
}

pub fn gateOf(p: placement.Placement) Gate {
    const iron = p.kind == .iron_gate;
    return .{
        .id = p.id,
        .x = p.x,
        .z = p.z,
        .y = p.lift,
        .seed = p.seed,
        .turn = if (p.kind.turns()) .of(p.yaw) else .{},
        .fog = if (p.kind == .fog_door) .{ .half_width = p.shape.w, .height = p.shape.top } else null,
        .iron = iron,
    };
}

fn bowlKind(kind: FireKind) bool {
    return kind == .brazier or kind == .frost_bowl;
}

pub fn litKind(kind: placement.Kind) bool {
    return placement.sameTag(FireKind, kind) != null;
}

pub fn brazierOf(p: placement.Placement) Brazier {
    const turn = masonry.Turn.of(p.yaw);
    const axes = wood.Lean.degrees(p.lean, p.lean_dir).axes(turn, 1);
    var b = Brazier{
        .kind = placement.sameTag(FireKind, p.kind).?,
        .pos = undefined,
        .foot = footOf(p),
        .scale = p.scale,
        .axis_x = axes[0],
        .axis_y = axes[1],
        .axis_z = axes[2],
        .contact = undefined,
        .radius = undefined,
        .strike_bounds = undefined,
        .strike_top = undefined,
        .seed = p.seed,
        .style = p.style,
        .starts_lit = !p.unlit,
        .burning = !p.unlit,
        .heat = if (p.unlit) 0 else 1,
    };
    if (!b.bowled()) {
        const head = b.torchHead();
        b.pos = b.world(head);
        if (b.carried()) {
            b.radius = 0;
            b.contact = b.pos;
            b.strike_top = b.pos.y;
            b.strike_bounds = .around(b.pos.x, b.pos.z, 0, 0);
            return b;
        }
        b.radius = Brazier.torch_radius * p.scale;
        b.contact = b.pos;
        const bottom = b.world(b.torchFoot());
        const half = Brazier.torch_strike_half * b.scale;
        b.strike_top = @max(b.pos.y, bottom.y) + half * (@abs(b.axis_x.y) + @abs(b.axis_z.y));
        const dx = half * (@abs(b.axis_x.x) + @abs(b.axis_z.x)) + touch_eps;
        const dz = half * (@abs(b.axis_x.z) + @abs(b.axis_z.z)) + touch_eps;
        b.strike_bounds = terrain.Rect.spanning(b.pos, bottom).padded(dx, dz);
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
    b.strike_bounds = .around(b.contact.x, b.contact.z, reach, reach);
    return b;
}

pub fn belowGround(box: Block, ground: *const terrain.Ground) bool {
    if (box.top > floor_y + ground.rise(box.x, box.z)) return false;
    const floor = ground.floor();
    const ex = box.extentX();
    const ez = box.extentZ();
    if (box.top > floor_y and (@abs(box.x) + ex > floor.hx or @abs(box.z) + ez > floor.hz)) return false;
    const window = terrain.Window.around(box.x, box.z, ex + terrain.cell, ez + terrain.cell);
    var cells = window.cells();
    while (cells.next()) |c| {
        if (box.top > floor_y + ground.cells.at(c).low()) return false;
    }
    return true;
}

test "a sunk trunk stays inside its foot through the whole walking band above the ground" {
    for ([_]placement.Kind{ .tree, .bush, .snag, .fungal_snag }) |kind| for (0..24) |seed| {
        const t = treeOf(.{ .kind = kind, .x = 1, .z = 2, .seed = seed, .lean = 6, .lean_dir = 30, .lift = -placement.max_lift });
        const trunk = wood.grow(t, .{}).trunk;
        for (trunk.nodes[1..trunk.len], trunk.nodes[0 .. trunk.len - 1]) |node, prior| {
            if (prior.p.y + t.lift >= masonry.body_height) break;
            try std.testing.expect(wood.gauge(node.p.x - t.x, node.p.z - t.z) <= t.footRadius() - node.r + 0.0001);
        }
    };
}

test "a leaning torch's strike bounds include the full posed shaft" {
    for ([_]placement.Kind{ .standing_torch, .wall_torch }) |kind| {
        const torch = brazierOf(.{ .kind = kind, .x = 2, .z = -3, .yaw = 60, .lean = placement.max_lean, .lean_dir = 20 });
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
