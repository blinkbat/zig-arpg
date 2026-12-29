const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const rl = @import("raylib");
const arena_props = @import("arena_props.zig");
const calc = @import("calc.zig");
const nav = @import("arena_navigation.zig");
pub const visibility = @import("arena_sight.zig");
pub const masonry = @import("masonry.zig");
const Pole = @import("hook_pole.zig").Pole;
pub const terrain = @import("terrain.zig");
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");
const script = @import("script.zig");
const buckets = @import("arena_buckets.zig");
const wood = @import("trunks.zig");
const foes = @import("foe_kind.zig");
const wardrobe = @import("wardrobe.zig");
const cave = @import("cave.zig");
const camper = @import("camper.zig");
pub const bridge = @import("bridge.zig");
const wreck = @import("wreck.zig");
const arena_layout = @import("arena_layout.zig");
const arena_motion = @import("arena_motion.zig");
const breakables = @import("breakables.zig");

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
const haunts_model = @import("haunts.zig");
pub const facingOf = arena_props.facingOf;
pub const spawnSlotsNeeded = arena_props.spawnSlotsNeeded;
pub const Gate = arena_props.Gate;
pub const FireKind = arena_props.FireKind;
pub const Element = arena_props.Element;
pub const Brazier = arena_props.Brazier;
pub const Stance = arena_props.Stance;
const Ruin = arena_props.Ruin;
pub const Pickup = arena_props.Pickup;
pub const Chest = arena_props.Chest;
pub const Crystal = arena_props.Crystal;
pub const crystalOf = arena_props.crystalOf;
pub const DropBoulder = arena_props.DropBoulder;
pub const propOf = arena_props.propOf;
pub const Keg = @import("keg.zig").Keg;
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
pub const litKind = arena_props.litKind;
const belowGround = arena_props.belowGround;
const V = rl.Vector3;
const v = V.init;
const ease = calc.ease;
const distSquaredXZ = calc.distSquaredXZ;
const distXZ = calc.distXZ;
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
pub const max_drawn_gates = PlacementCap.gates.drawn();
pub const max_drawn_braziers = PlacementCap.braziers.drawn();
pub const max_ruins = 512;
pub const max_props = 1024;
const max_caves = 256;
pub const max_bridges = 256;
const max_locations = 256;
pub const Interval = arena_motion.Interval;
pub const Layout = arena_layout.Layout;
pub const LocationLight = arena_layout.LocationLight;
pub const StoneGeometry = arena_layout.StoneGeometry;
pub const addFabric = arena_layout.addFabric;
const addRuinBlocks = arena_layout.addRuinBlocks;
const bridgeContact = arena_motion.bridgeContact;
const bridgePassesBeside = arena_layout.bridgePassesBeside;
const bridgeSupport = arena_motion.bridgeSupport;
const clearOfProps = arena_motion.clearOfProps;
const closeLadders = arena_motion.closeLadders;
const fitsIn = arena_motion.fitsIn;
const groundVariesBeside = arena_layout.groundVariesBeside;
const hitsStone = arena_motion.hitsStone;
const landing = arena_motion.landing;
const limbBox = arena_layout.limbBox;
const moveStep = arena_motion.moveStep;
const nearestGroundIn = arena_motion.nearestGroundIn;
const nearestWhere = arena_motion.nearestWhere;
pub const segmentNear = arena_motion.segmentNear;
pub const segmentNearBox = arena_motion.segmentNearBox;
const startIn = arena_motion.startIn;
const startNear = arena_motion.startNear;
pub const max_blocks = max_gates * Gate.pillar_count + max_ruins * masonry.max_stones + max_chests + max_crystals + max_props * (1 + wreck.bow_blocks);
pub const max_sight_blocks = max_blocks + max_gates * (Gate.stone_count - Gate.pillar_count);
pub const max_trees = 8192;
pub const max_birds = 512;
pub const max_rats = 512;
pub const max_campers = 32;
pub const max_schools = 512;
pub const max_firefly_groups = 512;
pub const max_spawns = foes.slots / 2;
pub const DefeatedBosses = std.StaticBitSet(max_spawns);
pub const max_chests = 256;
pub const max_crystals = 128;
pub const max_items = 512;
pub const BridgeFalls = std.BoundedArray(?f32, PlacementCap.limit(.bridges));
pub const GateLifts = std.BoundedArray(?f32, max_gates);
pub const BoulderStates = std.BoundedArray(arena_props.BoulderState, max_props);
pub const BlownKegs = std.BoundedArray(u32, max_props);
pub const LadderDrop = struct { id: u32, drop: f32 };
pub const LadderDrops = std.BoundedArray(LadderDrop, terrain.max_ladders);
pub const LayoutProgress = struct {
    bridges: BridgeFalls = .{},
    gates: GateLifts = .{},
    fog_doors: [max_gates]?Gate.Mist = @splat(null),
    boulders: BoulderStates = .{},
    kegs: BlownKegs = .{},
    broken: std.BoundedArray(u32, max_props) = .{},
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
    campers,
    items,
    chests,
    crystals,
    props,
    caves,
    bridges,
    locations,
    fireflies,

    pub fn of(kind: map_placement.Kind) ?PlacementCap {
        return switch (kind) {
            inline else => |k| comptime switch (k.group()) {
                .ruin => .ruins,
                .trunk => .trees,
                .foe => .spawns,
                .tuft, .decor => if (breakables.fragile(k)) .props else null,
                .item => .items,
                .container => .chests,
                .shrine => .crystals,
                .cliff => .caves,
                .bridge => .bridges,
                .location => .locations,
                .prop => if (camper.kindOf(k) != null) .campers else .props,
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

    fn shared(kind: map_placement.Kind) std.EnumSet(PlacementCap) {
        var caps = std.EnumSet(PlacementCap).initEmpty();
        caps.insert(of(kind) orelse return caps);
        if (camper.kindOf(kind) != null) caps.insert(.props);
        if (litKind(kind)) caps.insert(.braziers);
        return caps;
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
            .campers => max_campers,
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

    pub fn add(c: *PlacementCensus, kind: map_placement.Kind) void {
        var caps = PlacementCap.shared(kind).iterator();
        while (caps.next()) |cap| c.counts.getPtr(cap).* += 1;
        if (foeKind(kind)) |foe| c.bodies += foe.slotsNeeded();
    }

    pub fn full(c: *const PlacementCensus, kind: map_placement.Kind) bool {
        var caps = PlacementCap.shared(kind).iterator();
        while (caps.next()) |cap| if (c.counts.get(cap) + 1 > cap.limit()) return true;
        return if (foeKind(kind)) |foe| c.bodies + foe.slotsNeeded() > foes.slots else false;
    }
};

pub const Block = masonry.Block;
pub const Site = masonry.Site;
pub const Tree = wood.Tree;
pub const FoeKind = foes.Kind;

pub fn testArena() !*Arena {
    var fixture = try map_bundle.loadBundled(map_bundle.fixture_map);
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
    fire_version: u64 = 0,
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

        pub fn slice(list: *SightList) []Block {
            return list.buffer[0..list.len];
        }

        pub fn unusedCapacitySlice(list: *SightList) []Block {
            return list.buffer[list.len..];
        }

        pub fn append(list: *SightList, box: Block) error{Overflow}!void {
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
        self.staging.plants = .{};
        self.grounds[0].build(&.{});
    }

    pub fn destroy(self: *Arena) void {
        for (&self.layouts) |*layout| layout.plants.deinit(gpa);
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
        return self.loaded_layout.climate == .showers;
    }

    pub fn underground(self: *const Arena) bool {
        return self.loaded_layout.climate == .cave;
    }

    pub fn mapOptions(self: *const Arena) map_settings.Options {
        return self.loaded_layout.options;
    }

    pub fn setMapSettings(self: *Arena, w: *const world.World) void {
        loadSettings(self.loaded_layout, w);
    }

    fn loadSettings(layout: *Layout, w: *const world.World) void {
        layout.climate = w.climate;
        layout.options = w.options;
        layout.skybox = w.skybox;
    }

    pub fn skybox(self: *const Arena) map_settings.Skybox {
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

    pub fn resetFogDoors(self: *Arena, new_game: bool) void {
        var changed = false;
        for (self.loaded_layout.gates.slice()) |*gate| {
            if (gate.mist()) |mist| {
                if (new_game and mist.cleared) {
                    changed = true;
                    mist.cleared = false;
                }
                mist.locked = false;
            }
        }
        if (changed) self.obstaclesChanged();
    }

    pub fn advanceGates(self: *Arena, dt: f32) void {
        var changed = false;
        for (self.loaded_layout.gates.slice()) |*gate| {
            if (gate.mist()) |mist| mist.advance(dt);
            const lift = gate.lift;
            if (terrain.advanceProgress(&gate.lift, dt, Gate.lift_time) == .idle or changed) continue;
            var previous = gate.*;
            previous.lift = lift;
            const before = previous.overhead().?;
            const after = gate.overhead().?;
            for (self.groundMap().ladders.constSlice()) |*ladder| {
                if (!ladder.terrain_usable or !ladder.down()) continue;
                for ([_]V{ ladder.endpoint(.foot), ladder.endpoint(.top) }) |p| {
                    if (after.near(p.x, p.z, actor_radius) and Gate.spansBody(before, p.y) != Gate.spansBody(after, p.y)) changed = true;
                }
                if (changed) break;
            }
        }
        if (changed) self.refreshLadders();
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

    pub fn setBurning(self: *Arena, i: usize, burning: bool) void {
        self.loaded_layout.braziers.slice()[i].burning = burning;
    }

    pub fn advanceFires(self: *Arena, dt: f32) void {
        var changed = false;
        for (self.loaded_layout.braziers.slice()) |*fire| changed = fire.smoulder(dt) or changed;
        if (changed) self.fire_version +%= 1;
    }

    pub fn resetFires(self: *Arena) void {
        for (self.loaded_layout.braziers.slice()) |*fire| fire.burning = fire.starts_lit;
    }

    pub fn firesNear(self: *const Arena, a: V, b: V) buckets.Near {
        return self.loaded_layout.firesNear(a, b);
    }

    pub const Passage = struct {
        area: *const Arena,
        from: V,
        to: V,
        shot: Seeker,
        changed: bool = false,
        switches: bool = false,
        last: ?Entry = null,

        const Entry = struct {
            at: f32,
            fire: usize,

            fn before(a: Entry, b: Entry) bool {
                return if (a.at == b.at) a.fire < b.fire else a.at < b.at;
            }
        };

        pub fn carries(p: Passage) ?Element {
            return p.shot.carries();
        }

        pub fn nextSwitched(p: *Passage) ?usize {
            while (p.nextDrawn()) |met| {
                const fire = &p.area.braziers()[met.fire];
                const after = fire.exchange(p.carries());
                p.last = met;
                p.shot = p.shot.taking(after.carries);
                p.changed = true;
                if (after.burning == fire.burning) continue;
                p.switches = true;
                return met.fire;
            }
            return null;
        }

        fn nextDrawn(p: *const Passage) ?Entry {
            var nearest: ?Entry = null;
            var near = p.area.firesNear(p.from, p.to);
            while (near.next()) |i| {
                const fire = &p.area.braziers()[i];
                if (!p.shot.drawnTo(fire)) continue;
                const flame = fire.catches() orelse continue;
                const met = Entry{ .at = flame.crossedBy(p.from, p.to) orelse continue, .fire = i };
                if (p.last) |last| if (!last.before(met)) continue;
                if (nearest) |found| if (!met.before(found)) continue;
                nearest = met;
            }
            return nearest;
        }
    };

    pub fn firesCrossed(self: *const Arena, from: V, to: V, shot: Seeker) Passage {
        return .{ .area = self, .from = from, .to = to, .shot = shot };
    }

    pub fn passage(self: *const Arena, from: V, to: V, shot: Seeker) Passage {
        var crossed = self.firesCrossed(from, to, shot);
        while (crossed.nextSwitched()) |_| {}
        return crossed;
    }

    pub fn ricochetStones(self: *const Arena) []const Block {
        return self.loaded_layout.mirrors.constSlice();
    }

    pub const Bounce = struct { fraction: f32, normal: V };

    pub fn bounceOff(self: *const Arena, a: V, b: V) ?Bounce {
        var nearest: ?Bounce = null;
        for (self.loaded_layout.mirrors.constSlice()) |box| {
            var t = Interval{};
            if (!t.solid(a, b, box)) continue;
            if (nearest) |found| if (t.low >= found.fraction) continue;
            const at = a.lerp(b, t.low);
            const side = box.local(at.x, at.z);
            if (box.d - @abs(side.y) > touch_eps) continue;
            const out = box.turn.apply(0, std.math.sign(side.y));
            if ((b.x - a.x) * out.x + (b.z - a.z) * out.y >= 0) continue;
            nearest = .{ .fraction = t.low, .normal = v(out.x, 0, out.y) };
        }
        return nearest;
    }

    const mark_near: f32 = 0.05;
    const mark_edge: f32 = 0.25;

    pub const Seeker = union(enum) {
        arrow: ?Element,
        firebolt,

        pub fn carries(s: Seeker) ?Element {
            return switch (s) {
                .arrow => |element| element,
                .firebolt => .fire,
            };
        }

        fn taking(s: Seeker, element: ?Element) Seeker {
            return switch (s) {
                .arrow => .{ .arrow = element },
                .firebolt => .firebolt,
            };
        }

        fn drawnTo(s: Seeker, fire: *const Brazier) bool {
            return switch (s) {
                .arrow => |element| fire.reacts(element),
                .firebolt => fire.unlit(),
            };
        }
    };

    pub fn markAhead(self: *const Arena, from: V, heading: V, reach: f32, seeker: Seeker) ?V {
        const end = calc.offsetXZ(from, heading, reach);
        var along = reach;
        var mark: ?V = null;
        var near = self.firesNear(from, end);
        while (near.next()) |i| {
            const fire = &self.braziers()[i];
            if (!seeker.drawnTo(fire)) continue;
            const flame = fire.catches() orelse continue;
            const heart = flame.heart();
            const dx = heart.x - from.x;
            const dz = heart.z - from.z;
            const ahead = dx * heading.x + dz * heading.z;
            if (ahead < mark_near or ahead >= along or @abs(dx * heading.z - dz * heading.x) > flame.radius) continue;
            along = ahead;
            mark = v(from.x + heading.x * ahead, heart.y, from.z + heading.z * ahead);
        }
        if (seeker == .arrow) for (self.loaded_layout.mirrors.constSlice()) |box| {
            var t = Interval{};
            if (!t.footprint(from, end, box, 0, 0)) continue;
            const ahead = t.low * reach - mark_near;
            if (ahead < mark_near or ahead >= along) continue;
            along = ahead;
            mark = v(from.x + heading.x * ahead, std.math.clamp(from.y, box.bottom + mark_edge, box.top - mark_edge), from.z + heading.z * ahead);
        };
        if (seeker.carries() == .fire) for (self.kegs()) |*keg| {
            if (!keg.stands()) continue;
            var t = Interval{};
            if (!t.footprint(from, end, keg.box, Keg.brush, Keg.brush)) continue;
            const ahead = t.low * reach;
            if (ahead < mark_near or ahead >= along) continue;
            along = ahead;
            mark = v(from.x + heading.x * ahead, keg.mark(), from.z + heading.z * ahead);
        };
        return mark;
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

    pub fn kegs(self: *const Arena) []const Keg {
        return self.loaded_layout.kegs.constSlice();
    }

    pub fn kegPlaced(self: *const Arena, id: u32) ?*const Keg {
        for (self.kegs()) |*keg| if (keg.id == id) return keg;
        return null;
    }

    pub fn clearToBox(self: *Arena, from: V, target: V, box: Block) bool {
        var contact = Interval{};
        if (!contact.solid(from, target, box)) return self.clearStrike(from, target);
        const distance = from.distance(target);
        const margin = 0.001;
        if (contact.low * distance <= margin) return true;
        return self.clearStrike(from, from.lerp(target, contact.low - margin / distance));
    }

    pub fn kindleKegs(self: *Arena, from: V, to: V, reach: f32) void {
        for (self.loaded_layout.kegs.slice()) |*keg| {
            if (!keg.stands()) continue;
            const t = keg.contact(from, to, reach) orelse continue;
            const near = calc.closestPointXZ(from, to, keg.heart(), t.low, t.high);
            if (self.clearToBox(near, keg.heart(), keg.box)) keg.light(0);
        }
    }

    pub fn lightKeg(self: *Arena, i: usize, delay: f32) void {
        self.loaded_layout.kegs.slice()[i].light(delay);
    }

    pub fn advanceKegs(self: *Arena, dt: f32) std.StaticBitSet(max_props) {
        var blown = std.StaticBitSet(max_props).initEmpty();
        var opened = false;
        for (self.loaded_layout.kegs.slice(), 0..) |*keg, i| {
            if (!keg.advance(dt)) continue;
            blown.set(i);
            opened = opened or keg.solid;
        }
        if (opened) self.updateBreakableCollision();
        return blown;
    }

    pub fn fragile(self: *const Arena) []const breakables.Target {
        return self.loaded_layout.fragile.constSlice();
    }

    pub fn advanceProps(self: *Arena, dt: f32) void {
        for (self.loaded_layout.fragile.slice()) |*prop| prop.advance(dt);
        self.loaded_layout.plant_time += dt;
    }

    pub fn resetProps(self: *Arena) void {
        var changed = false;
        for (self.loaded_layout.fragile.slice()) |*prop| {
            changed = changed or (prop.solid and prop.broken);
            prop.broken = false;
        }
        self.loaded_layout.plant_time = 0;
        for (self.loaded_layout.plants.items) |*plant| plant.ready_at = 0;
        for (self.loaded_layout.kegs.slice()) |*keg| {
            changed = changed or (keg.solid and !keg.stands());
            keg.state = .standing;
        }
        if (changed) self.updateBreakableCollision();
    }

    fn blownKegs(self: *const Arena) BlownKegs {
        var blown: BlownKegs = .{};
        for (self.kegs()) |*keg| if (keg.state != .standing) blown.appendAssumeCapacity(keg.id);
        return blown;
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
        if (collision_changed) self.updateBreakableCollision();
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
        if (changed) self.updateBreakableCollision();
    }

    pub fn crackBoulder(self: *Arena, i: usize) arena_props.Breakage {
        var changed = false;
        defer if (changed) self.updateBreakableCollision();
        return self.crackBoulderDeferred(i, .{}, &changed);
    }

    pub fn crackBoulderDeferred(self: *Arena, i: usize, source: @import("lantern_hazards.zig").Source, changed: *bool) arena_props.Breakage {
        const boulder = &self.loaded_layout.drop_boulders.slice()[i];
        const breakage = boulder.crack(source);
        if (breakage == .broke and boulder.solid) changed.* = true;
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
        if (changed) self.updateBreakableCollision();
        return changed;
    }

    pub fn updateBreakableCollision(self: *Arena) void {
        self.loaded_layout.syncBreakables();
        self.navigation.invalidateRoutes();
        self.obstaclesChanged();
    }

    fn obstaclesChanged(self: *Arena) void {
        self.refreshLadders();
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

    pub fn birds(self: *const Arena) []const map_placement.Placement {
        return self.loaded_layout.birds.constSlice();
    }

    pub fn fireflies(self: *const Arena) []const FireflyGroup {
        return self.loaded_layout.fireflies.constSlice();
    }

    pub fn haunts(self: *const Arena, kind: haunts_model.Kind) []const haunts_model.Haunt {
        return self.loaded_layout.haunts.of(kind);
    }

    pub fn weatherAt(self: *const Arena, pos: V, night: bool) map_placement.LocalWeather {
        if (self.underground()) return .map;
        const zones = self.loaded_layout.weather_zones.constSlice();
        var i = zones.len;
        while (i > 0) {
            i -= 1;
            const zone = &zones[i];
            const choice = if (night) zone.night else zone.day;
            if (choice != .map and zone.region.contains(pos.x, pos.z)) return choice;
        }
        return if (night) self.mapOptions().night_weather else self.mapOptions().weather;
    }

    pub fn locationLights(self: *const Arena) []const LocationLight {
        return self.loaded_layout.location_lights.constSlice();
    }

    pub fn rats(self: *const Arena) []const map_placement.Placement {
        return self.loaded_layout.rats.constSlice();
    }

    pub fn campers(self: *const Arena) []const map_placement.Placement {
        return self.loaded_layout.campers.constSlice();
    }

    pub fn schools(self: *const Arena) []const map_placement.Placement {
        return self.loaded_layout.schools.constSlice();
    }

    pub fn braziers(self: *const Arena) []const Brazier {
        return self.loaded_layout.braziers.constSlice();
    }

    pub fn hookPoles(self: *const Arena) []const Pole {
        return self.loaded_layout.hook_poles.constSlice();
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

    pub fn syncCuts(self: *Arena, placements: []const map_placement.Placement) !void {
        try self.loaded_layout.cuts.sync(placements);
    }

    pub fn fitGhost(self: *Arena, placements: []const map_placement.Placement, ghost: map_placement.Placement) void {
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

    pub fn noMapPrepare(_: void, _: *const wardrobe.Cuts, _: *const terrain.Ground) !void {}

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
        var progress = LayoutProgress{ .bridges = self.bridgeFalls(), .gates = self.gateLifts(), .boulders = self.boulderStates(), .kegs = self.blownKegs(), .ladders = self.ladderDrops() };
        for (self.fragile()) |*prop| if (prop.broken) progress.broken.appendAssumeCapacity(prop.id);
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
        }
        for (staged.kegs.slice()) |*keg| {
            if (std.mem.indexOfScalar(u32, progress.kegs.constSlice(), keg.id) != null) keg.blow();
        }
        for (staged.fragile.slice()) |*prop| {
            if (std.mem.indexOfScalar(u32, progress.broken.constSlice(), prop.id) == null) continue;
            prop.broken = true;
            prop.opacity = 0;
        }
        if (progress.boulders.len != 0 or progress.kegs.len != 0 or progress.broken.len != 0) staged.syncBreakables();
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
        if (progress.boulders.len != 0 or progress.kegs.len != 0 or progress.broken.len != 0 or progress.bridges.len != 0 or progress.gates.len != 0 or progress.ladders.len != 0) {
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

    pub fn refreshEditorRelief(self: *Arena, ground: *const terrain.Ground) void {
        self.currentGround().copyRelief(ground);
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
        loadSettings(next, w);
        const DropTrigger = struct { name: []const u8, placement: ?*const map_placement.Placement, scripted: bool };
        var drop_triggers: std.BoundedArray(DropTrigger, max_props) = .{};
        if (cuts_state == .sync) try next.cuts.sync(w.placements.items);
        for (w.placements.items) |*record| {
            const raw = record.*;
            const cap = PlacementCap.of(raw.kind);
            if (cap == null and !breakables.sheds(raw.kind) and haunts_model.Kind.of(raw.kind) == null) continue;
            const p = ground.seat(raw);
            if (breakables.sheds(p.kind)) try next.plants.append(gpa, .of(p, ground));
            const fitting = next.cuts.fitting(p);
            next.haunts.add(p, fitting);
            switch (cap orelse continue) {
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
                .campers, .props => {
                    if (next.propCount() == max_props) return error.TooManyProps;
                    if (cap == .campers) next.campers.append(p) catch return error.TooManyCampers;
                    if (breakables.fragile(p.kind)) {
                        next.fragile.appendAssumeCapacity(.of(p, ground));
                    } else if (p.kind == .explosive_barrel) {
                        next.kegs.appendAssumeCapacity(.of(p, ground));
                    } else if (!raw.isLooseBoulder()) {
                        const prop = propOf(p);
                        next.props.appendAssumeCapacity(prop);
                        if (p.kind == .ricochet_stone) next.mirrors.appendAssumeCapacity(prop.box);
                        if (p.kind == .hook_pole) next.hook_poles.appendAssumeCapacity(.of(p));
                        if (litKind(p.kind)) next.braziers.append(brazierOf(p)) catch return error.TooManyBraziers;
                    } else if (!raw.isDropBoulder()) {
                        next.drop_boulders.appendAssumeCapacity(.of(raw, ground, null));
                    } else {
                        const name = record.location_name.constSlice();
                        const trigger = for (drop_triggers.constSlice()) |cached| {
                            if (map_names.sameLabel(name, cached.name)) break cached;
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
            if (!prop.hides and !belowGround(prop.box, ground)) next.blocks.appendAssumeCapacity(prop.box);
            if (prop.wings) |wings| for (wings) |box| {
                if (!belowGround(box, ground)) next.blocks.appendAssumeCapacity(box);
            };
        }
        next.static_props = next.props.len;
        next.static_blocks = next.blocks.len;
        next.syncBreakables();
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
        const reuse = self.trunks_ready and recipes.sameTrunks(self.trunk_recipes);
        self.trunk_recipes = recipes;
        if (reuse) return;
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
            const reach = gate.collisionReach() + actor_radius;
            if (!segmentNear(p, p, gate.x, gate.z, reach, reach)) continue;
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

    const fog_exit = Gate.Fog.half_depth + actor_radius + 0.49;

    pub fn fogLanding(self: *const Arena, i: usize, from: V) ?V {
        const gate = self.gates()[i];
        const panel = gate.panel() orelse return null;
        const local = panel.local(from.x, from.z);
        const far = panel.world(local.x, -std.math.sign(local.y) * fog_exit);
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
            const reach = gate.collisionReach() + touch_eps;
            if (!segmentNear(a, b, gate.x, gate.z, reach, reach)) continue;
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
            if (brazier.carried() or !strike.overlaps(brazier.strike_bounds)) continue;
            const start = brazier.local(a);
            const end = brazier.local(b);
            var t = Interval{};
            if (!brazier.bowled()) {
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

    pub fn clearWalk(self: *const Arena, a: V, b: V) bool {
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
