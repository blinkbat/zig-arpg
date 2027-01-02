const std = @import("std");
const List = @import("list.zig").List;
const map_bundle = @import("map_bundle.zig");
const map_placement = @import("placement.zig");
const rl = @import("raylib");
const world = @import("world.zig");
const arena = @import("arena.zig");
const art = @import("art.zig");
const grove = @import("grove.zig");
const Chunks = @import("grove_chunks.zig").Chunks;
const Rebuild = @import("grove_chunks.zig").Rebuild;
const At = @import("chunk_stream.zig").At;
const paper = @import("paper.zig");
const sim = @import("game.zig");
const lighting = @import("lighting.zig");
const retro = @import("retro.zig");
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const editor = @import("editor.zig");
const editor_weather = @import("editor_weather.zig");
const ui = @import("editor_ui.zig");
const jitter = @import("jitter.zig");
const scenery = @import("scenery.zig");
const vision = @import("vision.zig");
const editor_overlay = @import("editor_overlay.zig");
const editor_roster = @import("editor_roster.zig");
const editor_history = @import("editor_history.zig");

const Placement = map_placement.Placement;
const V = rl.Vector3;
const v = V.init;
const gl = rl.gl;
const gpa = std.heap.page_allocator;

pub const bake_delay: f32 = 0.25;
pub const day_phase = vision.early_afternoon;
const driver = @import("driver.zig");
const distant_chunks = @import("distant_chunks.zig");
const render_target = @import("render_target.zig");

const Key = struct {
    kind: map_placement.Kind,
    seed: u64,
    shape: map_placement.Shape = .{},
    recipe: u64 = 0,
    style: ?gen.Style = null,
    fitting: wardrobe.Fitting = .{},
    round: bool = false,
    fissures: usize = 0,

    fn of(p: Placement, batch: *Collection, area: *arena.Arena) Key {
        var k = Key{ .kind = p.kind, .seed = p.seed, .style = p.style, .fitting = area.cuts().fitting(p), .round = p.isRound(), .fissures = scenery.fissuresShown(p.brittle, 0) };
        if (p.kind.ruin()) {
            k.shape = p.shape;
        } else if (wardrobe.Model.of(p.kind).generator()) |generator| k.recipe = batch.recipeHash(generator);
        return k;
    }
};

const Collection = struct {
    recipes: gen.Recipes,
    hashes: std.EnumArray(gen.Kind, ?u64) = .initFill(null),
    specimens_used: usize = 0,

    fn recipeHash(c: *Collection, generator: gen.Kind) u64 {
        const cached = c.hashes.getPtr(generator);
        if (cached.*) |hash| return hash;
        var h = std.hash.Wyhash.init(@intFromEnum(generator));
        switch (generator) {
            inline else => |tag| std.hash.autoHash(&h, @field(c.recipes, @tagName(tag))),
        }
        cached.* = h.final();
        return cached.*.?;
    }
};

const KeyContext = struct {
    pub fn hash(_: KeyContext, k: Key) u64 {
        var h = std.hash.Wyhash.init(0);
        inline for (std.meta.fields(Key)) |key| {
            if (key.type != map_placement.Shape) {
                std.hash.autoHash(&h, @field(k, key.name));
            } else inline for (std.meta.fields(map_placement.Shape)) |f| {
                const value = @field(k.shape, f.name);
                // autoHash rejects floats. Adding zero canonicalizes -0.
                if (@typeInfo(f.type) == .float) std.hash.autoHash(&h, @as(std.meta.Int(.unsigned, @bitSizeOf(f.type)), @bitCast(value + 0))) else std.hash.autoHash(&h, value);
            }
        }
        return h.final();
    }
    pub fn eql(_: KeyContext, a: Key, b: Key) bool {
        return std.meta.eql(a, b);
    }
};

fn seatsOf(e: *editor.Editor) !u64 {
    _ = e.groundNow();
    try e.roster.sync(e);
    try e.roster.seat(e);
    return e.roster.seats;
}

const Draw = struct {
    array: ?paper.VertexArray,
    run: paper.Run,
    matrix: rl.Matrix,
    casts_shadow: bool,
    debris_anchor: V = v(0, 0, 0),
    stand_in: ?At = null,
};
const Caster = struct { vao: u32, run: paper.Run, matrix: rl.Matrix };
const Specimen = struct { batch: grove.Batch, used: u64 };
const LayoutRevision = struct {
    map: u32,
    scene: editor_history.SceneRevision,
    placements: usize,
    arena_sight: arena.Arena.SightRevision,
    boulder_script_revision: u64,

    fn of(e: *const editor.Editor, area: *const arena.Arena) LayoutRevision {
        return .{
            .map = e.map_serial,
            .scene = e.sceneRevision(),
            .placements = e.map.placements.items.len,
            .arena_sight = area.sightRevision(),
            .boulder_script_revision = if (area.dropBoulders().len != 0) e.history.map_revision else 0,
        };
    }

    fn matches(revision: LayoutRevision, current: LayoutRevision) bool {
        return revision.map == current.map and revision.placements == current.placements and
            revision.boulder_script_revision == current.boulder_script_revision and
            std.meta.eql(revision.scene, current.scene) and revision.arena_sight.eql(current.arena_sight);
    }
};
const CollectionInputs = struct {
    revision: editor_history.SceneRevision,
    arena_serial: u64,
    ghost: ?Placement,
    recipes: gen.Recipes,
    bakes: usize,

    fn sameCuts(a: CollectionInputs, b: CollectionInputs) bool {
        return a.revision.cuts == b.revision.cuts and a.arena_serial == b.arena_serial;
    }

    fn sameBesidesStartAndGhost(a: CollectionInputs, b: CollectionInputs) bool {
        var same = a;
        same.revision.start = b.revision.start;
        same.ghost = b.ghost;
        return std.meta.eql(same, b);
    }
};

const CutsRevision = struct {
    edits: u64,
    layout: u64,
    ground: u64,

    fn of(e: *const editor.Editor, area: *const arena.Arena) CutsRevision {
        return .{ .edits = e.cuts_serial, .layout = area.version(), .ground = area.groundMap().shape_serial };
    }
};

// Pre-ghost lengths let a moving ghost refresh independently.
const Base = struct {
    draws: usize,
    actors: std.EnumArray(arena.PlacementCap, usize),
};

const actorOwner = editor.actorOwner;

const actor_caps = caps: {
    const caps = std.enums.values(arena.PlacementCap);
    var actors: [caps.len]arena.PlacementCap = undefined;
    var count: usize = 0;
    for (caps) |cap| {
        if (actorOwner(cap) == null) continue;
        actors[count] = cap;
        count += 1;
    }
    break :caps actors[0..count].*;
};

fn ActorList(comptime cap: arena.PlacementCap) type {
    const Owner = switch (actorOwner(cap).?) {
        .view => View,
        .game => sim.Game,
    };
    return @FieldType(Owner, @tagName(cap));
}

fn actorList(view: *View, comptime cap: arena.PlacementCap) *ActorList(cap) {
    return switch (comptime actorOwner(cap).?) {
        .view => &@field(view, @tagName(cap)),
        .game => &@field(view.game, @tagName(cap)),
    };
}
const max_specimens = 512;
const sweep_period = 60;

const Bake = struct {
    next: Rebuild,
    stamp: u64,
    ground_serial: u64,
    result: anyerror!void = error.BakePending,
    done: std.atomic.Value(bool) = .init(false),
    thread: ?std.Thread = null,

    fn run(b: *Bake) void {
        b.result = b.next.run();
        b.done.store(true, .release);
    }

    fn destroy(b: *Bake) void {
        b.next.deinit();
        gpa.destroy(b);
    }

    fn wait(b: *Bake) void {
        if (b.thread) |t| t.join();
        b.thread = null;
    }
};

pub const View = struct {
    live: std.AutoArrayHashMapUnmanaged(u32, u64) = .{},
    stamp: u64 = 0,
    specimens: std.HashMapUnmanaged(Key, Specimen, KeyContext, 80) = .{},
    ghost_specimen: ?struct { key: Key, batch: grove.Batch } = null,
    collected: u64 = 0,
    last_collection: ?CollectionInputs = null,
    draws: std.ArrayListUnmanaged(Draw) = .{},
    casters: std.ArrayListUnmanaged(Caster) = .{},
    sweep_at: usize = max_specimens,
    live_moved: bool = false,
    gates: List(arena.Gate) = .{},
    braziers: List(arena.Brazier) = .{},
    spawns: List(arena.Spawn) = .{},
    bridges: List(arena.bridge.Span) = .{},
    fireflies: List(arena.FireflyGroup) = .{},
    dragonflies: List(arena.Perch) = .{},
    locations: List(arena.LocationLight) = .{},
    placed: Placed = .{},
    placed_seen: ?editor_roster.Roster.Seen = null,
    spawned: std.ArrayListUnmanaged(?usize) = .{},
    staged: ?struct { seen: editor_roster.Roster.Seen, version: u64 } = null,
    changed: std.ArrayListUnmanaged(u32) = .{},
    foes_shown: usize = 0,
    phase: f32 = day_phase,
    base: ?Base = null,
    outlines: editor_overlay.Outlines = .{},
    fixture_ghost: ?Placement = null,
    bake: ?*Bake = null,
    since_edit: f32 = 0,
    stale: bool = false,
    bake_failure: ?anyerror = null,
    preview: bool = false,
    game: sim.Game = .{},
    bakes: usize = 0,
    recipes: gen.Recipes = .{},
    ground_serial: u64 = 0,
    layout_ground_serial: u64 = 0,
    layout_area_serial: u64 = 0,
    layout_revision: ?LayoutRevision = null,
    synced_cuts: ?CutsRevision = null,
    map_serial: u32 = 0,
    seats: u64 = 0,
    rim: editor_overlay.Rim = .{},
    rim_drawn: arena.terrain.Ground.Moment = .{},
    shown: std.ArrayListUnmanaged(u32) = .{},
    distant: distant_chunks.Distant = .{},
    detailed: ?Detailed = null,

    fn markStale(view: *View) void {
        view.stale = true;
        view.bake_failure = null;
        view.since_edit = 0;
    }

    pub fn dropBake(view: *View) void {
        const b = view.bake orelse return;
        b.wait();
        b.destroy();
        view.bake = null;
    }

    pub fn deinit(view: *View) void {
        view.dropBake();
        view.dropSpecimens();
        if (view.ghost_specimen) |*ghost| ghost.batch.deinit();
        view.specimens.deinit(gpa);
        view.live.deinit(gpa);
        view.draws.deinit(gpa);
        view.casters.deinit(gpa);
        view.shown.deinit(gpa);
        view.distant.deinit();
        view.placed.deinit();
        view.spawned.deinit(gpa);
        view.changed.deinit(gpa);
        view.outlines.deinit();
        view.game.deinit();
        inline for (actor_caps) |cap| if (comptime actorOwner(cap).? == .view) actorList(view, cap).deinit();
    }

    fn dropSpecimens(view: *View) void {
        var it = view.specimens.valueIterator();
        while (it.next()) |s| s.batch.deinit();
        view.specimens.clearRetainingCapacity();
    }

    fn dropStaleSpecimens(view: *View) void {
        var stale = std.ArrayListUnmanaged(Key){};
        defer stale.deinit(gpa);
        var it = view.specimens.iterator();
        while (it.next()) |entry| if (entry.value_ptr.used + 1 < view.collected) stale.append(gpa, entry.key_ptr.*) catch return;
        for (stale.items) |key| if (view.specimens.fetchRemove(key)) |gone| gone.value.batch.deinit();
    }

    fn specimen(view: *View, p: Placement, c: *Collection, area: *arena.Arena) !grove.Batch {
        const key = Key.of(p, c, area);
        if (p.id == map_placement.unplaced_id) {
            if (view.ghost_specimen) |ghost| if (KeyContext.eql(.{}, key, ghost.key)) return ghost.batch;
            const batch = try buildSpecimen(p, c.recipes, key.fitting);
            if (view.ghost_specimen) |*ghost| ghost.batch.deinit();
            view.ghost_specimen = .{ .key = key, .batch = batch };
            return batch;
        }
        if (view.specimens.getPtr(key)) |s| {
            if (s.used != view.collected) c.specimens_used += 1;
            s.used = view.collected;
            return s.batch;
        }
        var batch = try buildSpecimen(p, c.recipes, key.fitting);
        errdefer batch.deinit();
        try view.specimens.put(gpa, key, .{ .batch = batch, .used = view.collected });
        c.specimens_used += 1;
        return batch;
    }

    fn buildSpecimen(p: Placement, recipes: gen.Recipes, fitting: wardrobe.Fitting) !grove.Batch {
        var batch = try grove.localBatch(p, recipes, fitting);
        errdefer batch.deinit();
        if (rl.isWindowReady()) try batch.upload();
        return batch;
    }

    // The renderer already holds the baked grove for this map.
    pub fn adopt(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) !void {
        const ground = e.groundNow();
        _ = try view.stageLayout(e, ground, area, true);
        renderer.dropCachedShadows();
        view.last_collection = null;
        view.map_serial = e.map_serial;
        view.recipes = renderer.grove.source.recipes;
        view.live.clearRetainingCapacity();
        view.stale = false;
        view.bake_failure = null;
        e.changes.clearRetainingCapacity();
        e.floor_changed = false;
        view.ground_serial = ground.serial;
        editor_overlay.followRim(&view.rim, &view.rim_drawn, e);
        view.seats = try seatsOf(e);
        renderer.grove.source.clock = e.roster.clock;
    }

    pub fn loadLayout(view: *View, map: *const world.World, ground: *const arena.terrain.Ground, area: *arena.Arena, cuts_state: arena.CutState) !bool {
        const same_geometry = try area.loadEditorOn(map, ground, cuts_state);
        view.layout_ground_serial = ground.serial;
        view.layout_area_serial = area.groundMap().serial;
        view.layout_revision = null;
        return same_geometry;
    }

    fn stageLayout(view: *View, e: *editor.Editor, ground: *const arena.terrain.Ground, area: *arena.Arena, copy_surface: bool) !bool {
        const cuts_state: arena.CutState = if (view.cutsCurrent(CutsRevision.of(e, area))) .current else .sync;
        try e.roster.sync(e);
        const changed = if (view.staged) |staged| try e.roster.changedSince(e, staged.seen, &view.changed) else null;
        const edits = arena.Edits{
            .base = if (changed != null) view.staged.?.version else null,
            .changed = changed orelse &.{},
            .census = &e.roster.census,
            .tailored = try e.roster.some(e, .tailored),
            .reeds = try e.roster.some(e, .reed),
        };
        const same_geometry = try area.applyEdits(&e.map, if (copy_surface) ground else null, cuts_state, edits);
        if (copy_surface) {
            view.layout_ground_serial = ground.serial;
            view.layout_area_serial = area.groundMap().serial;
        }
        view.staged = .{ .seen = e.roster.seen(e), .version = area.version() };
        view.layout_revision = LayoutRevision.of(e, area);
        view.synced_cuts = CutsRevision.of(e, area);
        return same_geometry;
    }

    fn syncCuts(view: *View, e: *editor.Editor, area: *arena.Arena) !void {
        const revision = CutsRevision.of(e, area);
        if (view.cutsCurrent(revision)) return;
        try e.roster.sync(e);
        try area.syncCuts(try e.roster.some(e, .tailored));
        view.synced_cuts = revision;
    }

    fn cutsCurrent(view: *const View, revision: CutsRevision) bool {
        return if (view.synced_cuts) |synced| std.meta.eql(synced, revision) else false;
    }

    fn matchesLayoutGround(view: *const View, ground: *const arena.terrain.Ground, area: *const arena.Arena) bool {
        return view.layout_ground_serial == ground.serial and view.layout_area_serial == area.groundMap().serial;
    }

    pub fn rebuildMap(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) !void {
        view.dropBake();
        try view.syncCuts(e, area);
        try renderer.grove.rebuild(&e.map, area.cuts(), e.groundNow());
        try view.adopt(e, renderer, area);
    }

    fn sync(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) !void {
        if (e.map_serial != view.map_serial) try view.rebuildMap(e, renderer, area);
        area.setMapSettings(&e.map);
        var it = e.changes.iterator();
        var shadows_moved = e.floor_changed;
        var went_live = false;
        var layout_changed = false;
        while (it.next()) |entry| {
            const id = entry.key_ptr.*;
            const change = entry.value_ptr.*;
            const kind = change.kind;
            if (change.material_only and (movingGate(kind) or kind.bridge() or kind == .ladder)) continue;
            switch (kind.group()) {
                .trunk, .ruin, .prop => layout_changed = layout_changed or !change.material_only,
                .fixture, .landform, .cliff, .container, .shrine, .bridge => layout_changed = true,
                .tuft, .foe, .wildlife, .item, .decor, .location => {},
            }
            if (!grove.baked(kind)) switch (kind.group()) {
                .fixture, .landform, .container, .shrine => {},
                .trunk, .tuft, .ruin, .foe, .cliff, .wildlife, .item, .prop, .decor, .bridge, .location => continue,
            };
            view.stamp += 1;
            const slot = try view.live.getOrPut(gpa, id);
            slot.value_ptr.* = view.stamp;
            if (!slot.found_existing) {
                went_live = true;
                if (grove.castsShadow(kind)) shadows_moved = true;
            }
            if (staticFixture(kind)) shadows_moved = true;
            view.markStale();
        }
        if (went_live) try renderer.grove.hide(view.live.keys());
        const ground = e.groundNow();
        const previous = area.groundMap();
        if (ground.serial != view.ground_serial and view.bake_failure == null and !layout_changed and
            view.layout_ground_serial == view.ground_serial and view.layout_area_serial == previous.serial and
            ground.shape_serial == previous.shape_serial and ground.cover_version == previous.cover_version)
        {
            const before = area.sightRevision();
            area.refreshEditorRelief(ground);
            const after = area.sightRevision();
            renderer.map_texture.keep(before, after);
            if (view.layout_revision) |*revision| {
                if (revision.arena_sight.eql(before)) revision.arena_sight = after;
            }
            view.ground_serial = ground.serial;
            view.layout_ground_serial = ground.serial;
            view.layout_area_serial = area.groundMap().serial;
            shadows_moved = true;
        }
        // Rebake for new ground only if baked objects need reseating.
        if (try view.groundChanged(e, &renderer.grove, area)) shadows_moved = true;
        if (view.fixtureGhostMoved(e.ghost)) shadows_moved = true;
        if (shadows_moved) renderer.dropCachedShadows();
        const copy_surface = !view.matchesLayoutGround(ground, area);
        if (copy_surface or layout_changed) {
            const before = area.sightRevision();
            if (try view.stageLayout(e, ground, area, copy_surface)) renderer.map_texture.keep(before, area.sightRevision());
        }
        e.changes.clearRetainingCapacity();
        if (e.floor_changed) {
            e.floor_changed = false;
            view.markStale();
        }
    }

    fn groundChanged(view: *View, e: *editor.Editor, baked: *const Chunks, area: *const arena.Arena) !bool {
        const ground = e.groundNow();
        if (ground.serial == view.ground_serial) return false;
        const previous = area.groundMap();
        const have_previous = view.bake_failure == null and view.layout_ground_serial == view.ground_serial and view.layout_area_serial == previous.serial;
        const seats = try seatsOf(e);
        view.ground_serial = ground.serial;
        editor_overlay.followRim(&view.rim, &view.rim_drawn, e);
        // Check footings again at swap since ground can change mid-bake.
        const needs_bake = seats != view.seats or footing: {
            if (view.stale or view.bake != null) break :footing false;
            break :footing baked.footingMoved(ground, if (have_previous) previous else null);
        };
        if (needs_bake) {
            view.seats = seats;
            view.markStale();
        }
        return true;
    }

    fn fixtureGhostMoved(view: *View, ghost: ?Placement) bool {
        const fixture = if (ghost != null and staticFixture(ghost.?.kind)) ghost else null;
        const moved = !std.meta.eql(view.fixture_ghost, fixture);
        view.fixture_ghost = fixture;
        return moved;
    }

    fn movingGate(kind: map_placement.Kind) bool {
        return kind == .iron_gate or kind == .fog_door;
    }

    fn staticFixture(kind: map_placement.Kind) bool {
        return kind.fixture() and !movingGate(kind);
    }

    fn startBake(view: *View, e: *editor.Editor, previous: *const Chunks, recipes: gen.Recipes, area: *arena.Arena) !void {
        try view.syncCuts(e, area);
        const seats = try seatsOf(e);
        const b = try gpa.create(Bake);
        errdefer gpa.destroy(b);
        const edits = try e.roster.editsSince(e, previous.source.clock);
        b.* = .{ .next = try previous.planEdits(edits, e.map.floor(), recipes, area.cuts(), e.builtGround()), .stamp = view.stamp, .ground_serial = e.builtGround().serial };
        errdefer b.next.deinit();
        if (b.next.idle()) {
            b.result = {};
            b.done.store(true, .release);
        } else {
            try b.next.takeGround(e.builtGround());
            b.thread = try std.Thread.spawn(.{}, Bake.run, .{b});
        }
        view.bake = b;
        view.seats = seats;
        view.stale = false;
        view.bake_failure = null;
    }

    fn finishBake(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) void {
        const b = view.bake orelse return;
        if (!b.done.load(.acquire)) return;
        b.wait();
        view.bake = null;
        defer b.destroy();
        view.installBake(b, e, renderer, area) catch |err| {
            if (view.stale) return;
            if (b.ground_serial != e.groundNow().serial) view.markStale() else view.bakeFailed(e, err);
        };
    }

    fn bakeFailed(view: *View, e: *editor.Editor, err: anyerror) void {
        view.bake_failure = err;
        e.say("Baking map failed: {s}", .{@errorName(err)});
    }

    fn installBake(view: *View, b: *Bake, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) !void {
        try b.result;
        try b.next.upload();
        const ground = e.groundNow();
        const copy_surface = !view.matchesLayoutGround(ground, area) or ground.cover_version != area.groundMap().cover_version;
        const same_layout = if (view.layout_revision) |revision| revision.matches(LayoutRevision.of(e, area)) else false;
        if (copy_surface or !same_layout) {
            _ = try view.stageLayout(e, ground, area, copy_surface);
        }
        const recipes = b.next.source.recipes;
        if (!std.meta.eql(recipes, area.trunkRecipes())) area.applyTrunks(recipes);
        renderer.dropCachedShadows();
        try renderer.grove.install(&b.next);
        var i: usize = 0;
        while (i < view.live.count()) {
            if (view.live.values()[i] <= b.stamp) {
                view.live.swapRemoveAt(i);
            } else i += 1;
        }
        try renderer.grove.hide(view.live.keys());
        view.bakes += 1;
        if (ground.serial != b.ground_serial and !view.stale and renderer.grove.footingMoved(ground, null)) view.markStale();
    }

    pub fn flush(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, recipes: gen.Recipes, area: *arena.Arena) !void {
        try view.sync(e, renderer, area);
        if (view.bake) |b| {
            b.wait();
            view.finishBake(e, renderer, area);
        }
        if (view.bake_failure != null or view.stale or view.live.count() > 0 or !std.meta.eql(renderer.grove.source.recipes, recipes)) {
            try view.startBake(e, &renderer.grove, recipes, area);
            view.bake.?.wait();
            view.finishBake(e, renderer, area);
            if (view.bake_failure) |err| return err;
        }
    }

    pub fn frame(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, looks: wardrobe.Looks, dt: f32, area: *arena.Arena) !void {
        try view.sync(e, renderer, area);
        if (!std.meta.eql(view.recipes, looks.generators)) {
            view.recipes = looks.generators;
            view.markStale();
        }
        view.since_edit += dt;
        view.finishBake(e, renderer, area);
        const behind = !std.meta.eql(renderer.grove.source.recipes, looks.generators);
        if (view.bake_failure == null and (view.stale or behind) and view.bake == null and view.since_edit >= bake_delay and e.gesture == null and e.stroke == null) {
            view.startBake(e, &renderer.grove, looks.generators, area) catch |err| view.bakeFailed(e, err);
        }
        try view.collect(e, looks.generators, area);
        const far = distant_chunks.ringFor(e.orbit.camera(), render_target.windowAspect(), @floatCast(gl.rlGetCullDistanceFar()), e.builtGround());
        view.detailed = .{ .renderer = renderer };
        try view.distant.update(e, &looks, far, view.detailed.?);
        const previewed = editor_weather.previewing(e);
        if (previewed) e.weather_preview.advance(e, dt);
        view.game.weather = if (previewed) e.weather_preview.sky else .{};
        view.game.local_weather = if (previewed) e.weather_preview.local else .{};
        view.phase = if (previewed)
            if (e.weather_preview.mode == .night) vision.midnight else day_phase
        else if (e.leadKind() == .location)
            if (e.preview_night) vision.midnight else day_phase
        else
            driver.mapPhase(driver.startPhase(day_phase, area), area);
        renderer.scene = .{
            .props = .{ .gates = view.gates.constSlice(), .braziers = view.braziers.constSlice(), .ground = e.builtGround() },
            .bridges = view.bridges.constSlice(),
            .fireflies = view.fireflies.constSlice(),
            .dragonflies = view.dragonflies.constSlice(),
            .location_lights = view.locations.constSlice(),
            .live = if (view.draws.items.len == 0 and view.distant.shown.items.len == 0) null else .{ .ctx = view, .draw = drawLive },
            .moved = view.live_moved,
            .weather = previewed,
        };
    }

    // Live casters are added after copying the cached static sun map.
    fn trackCasters(view: *View) !void {
        var n: usize = 0;
        for (view.draws.items) |d| {
            if (!d.casts_shadow) continue;
            const caster = Caster{ .vao = if (d.array) |array| array.vao else 0, .run = d.run, .matrix = d.matrix };
            if (n == view.casters.items.len) {
                try view.casters.append(gpa, caster);
                view.live_moved = true;
            } else if (!std.meta.eql(caster, view.casters.items[n])) {
                view.casters.items[n] = caster;
                view.live_moved = true;
            }
            n += 1;
        }
        if (view.casters.items.len > n) {
            view.casters.shrinkRetainingCapacity(n);
            view.live_moved = true;
        }
    }

    fn collect(view: *View, e: *editor.Editor, recipes: gen.Recipes, area: *arena.Arena) !void {
        const inputs = CollectionInputs{ .revision = e.sceneRevision(), .arena_serial = area.groundMap().shape_serial, .ghost = e.ghost, .recipes = recipes, .bakes = view.bakes };
        var sync_cuts = true;
        var kept_actors: ?Base = null;
        var previous_base: ?Base = null;
        var previous_ghost: ?Placement = null;
        if (view.last_collection) |previous| {
            if (std.meta.eql(inputs, previous)) return;
            if (view.base) |base| if (inputs.sameBesidesStartAndGhost(previous)) {
                if (!std.meta.eql(inputs.revision.start, previous.revision.start)) view.poseHero(e);
                if (!std.meta.eql(inputs.ghost, previous.ghost)) return view.collectGhost(e, base, inputs, previous.ghost, area);
                view.last_collection = inputs;
                return;
            };
            sync_cuts = !inputs.sameCuts(previous);
            if (inputs.arena_serial == previous.arena_serial and inputs.revision.actors == previous.revision.actors and
                inputs.revision.geometry.ground == previous.revision.geometry.ground) kept_actors = view.base;
            previous_ghost = previous.ghost;
            previous_base = view.base;
        }
        view.last_collection = null;
        view.base = null;
        if (sync_cuts) try view.syncCuts(e, area);
        view.draws.clearRetainingCapacity();
        view.collected += 1;
        try e.roster.sync(e);
        if (previous_base) |base| inline for (actor_caps) |cap| {
            actorList(view, cap).len = base.actors.get(cap);
        };
        var c = Collection{ .recipes = recipes };
        const ground = e.builtGround();
        if (kept_actors == null) try view.placeActors(e, area, previous_base != null);
        try view.findLive(e);
        for (view.shown.items) |i| try view.collectOne(e.map.placements.items[i], ground, &c, area, false);
        const base = view.measure();
        try view.collectPreview(e, &c, area);
        e.settlePerches(view.dragonflies.slice());
        view.trimSpecimens(c.specimens_used);
        view.poseHero(e);
        if (kept_actors == null) view.placeFoes(area) else view.updatePreviewFoe(base, previous_ghost, e.ghost, area);
        try view.trackCasters();
        view.base = base;
        view.last_collection = inputs;
    }

    fn placeActors(view: *View, e: *editor.Editor, area: *arena.Arena, held: bool) !void {
        var placer = Placer{ .view = view, .e = e, .area = area };
        const changed = if (held and view.placed_seen != null) try e.roster.changedSince(e, view.placed_seen.?, &view.changed) else null;
        view.placed_seen = null;
        view.spawned.clearRetainingCapacity();
        var last = view.placed;
        view.placed = .{};
        defer last.deinit();
        if (changed) |ids| {
            // Written ahead of what is read, since each changed placement adds at most one item to a list.
            inline for (actor_caps) |cap| {
                const list = actorList(view, cap);
                const count = list.len;
                const ahead = @min(ids.len, e.roster.census.counts.get(cap));
                placer.ahead.set(cap, ahead);
                if (count != 0 and ahead != 0) {
                    list.reserve(ahead);
                    std.mem.copyBackwards(std.meta.Elem(@TypeOf(list.buffer)), list.buffer[ahead..][0..count], list.buffer[0..count]);
                }
                list.len = 0;
            }
            try last.replay(ids, &placer);
        } else {
            view.game.resetEncounter();
            inline for (actor_caps) |cap| actorList(view, cap).len = 0;
            for (try e.roster.list(.actor)) |i| try placer.add(&e.map.placements.items[i]);
        }
        view.placed_seen = e.roster.seen(e);
    }

    const Placed = @import("placement_ledger.zig").Ledger(arena.PlacementCap);

    const Placer = struct {
        view: *View,
        e: *editor.Editor,
        area: *arena.Arena,
        ahead: std.EnumArray(arena.PlacementCap, usize) = .initFill(0),

        pub fn keep(placer: *Placer, id: u32, comptime cap: arena.PlacementCap, at: usize) void {
            if (comptime actorOwner(cap) == null) unreachable;
            const list = actorList(placer.view, cap);
            list.add(list.buffer[placer.ahead.get(cap) + at]);
            placer.view.placed.note(id, cap);
            if (cap == .spawns) placer.view.spawned.append(gpa, at) catch @panic("Out of memory for foes");
        }

        pub fn make(placer: *Placer, id: u32) !void {
            const p = placer.e.map.at(id) orelse return;
            if (editor_roster.Flag.actor.of(&p)) try placer.add(&p);
        }

        fn add(placer: *Placer, p: *const Placement) !void {
            const view = placer.view;
            if (p.kind.bridge()) view.placed.note(p.id, null);
            const before = view.measure().actors;
            view.collectActors(p.*, placer.e.builtGround(), placer.area);
            inline for (actor_caps) |cap| for (before.get(cap)..actorList(view, cap).len) |_| {
                view.placed.note(p.id, cap);
                if (cap == .spawns) try view.spawned.append(gpa, null);
            };
        }
    };

    fn placeFoes(view: *View, area: *const arena.Arena) void {
        const spawns = view.spawns.constSlice();
        for (spawns, 0..) |spawn, i| {
            if (i < view.spawned.items.len and view.spawned.items[i] == i) continue;
            view.game.placePreviewFoe(i, spawn, area);
        }
        for (spawns.len..@max(spawns.len, view.foes_shown)) |i| view.game.placePreviewFoe(i, null, area);
        view.foes_shown = spawns.len;
    }

    fn findLive(view: *View, e: *editor.Editor) !void {
        view.shown.clearRetainingCapacity();
        for (view.live.keys()) |id| if (e.roster.indexOf(id)) |i| try view.shown.append(gpa, @intCast(i));
        std.mem.sort(u32, view.shown.items, {}, std.sort.asc(u32));
    }

    fn measure(view: *View) Base {
        var actors = std.EnumArray(arena.PlacementCap, usize).initFill(0);
        inline for (actor_caps) |cap| actors.set(cap, actorList(view, cap).len);
        return .{ .draws = view.draws.items.len, .actors = actors };
    }

    fn collectGhost(view: *View, e: *editor.Editor, base: Base, inputs: CollectionInputs, previous: ?Placement, area: *arena.Arena) !void {
        view.last_collection = null;
        view.base = null;
        view.draws.shrinkRetainingCapacity(base.draws);
        inline for (actor_caps) |cap| actorList(view, cap).len = base.actors.get(cap);
        var c = Collection{ .recipes = inputs.recipes };
        try view.collectPreview(e, &c, area);
        e.settlePerches(view.dragonflies.slice()[base.actors.get(.dragonflies)..]);
        view.updatePreviewFoe(base, previous, e.ghost, area);
        try view.trackCasters();
        view.base = base;
        view.last_collection = inputs;
    }

    fn updatePreviewFoe(view: *View, base: Base, previous: ?Placement, next: ?Placement, area: *const arena.Arena) void {
        if ((previous == null or !previous.?.kind.foe()) and (next == null or !next.?.kind.foe())) return;
        const i = base.actors.get(.spawns);
        const spawns = view.spawns.constSlice();
        view.foes_shown = spawns.len;
        view.game.placePreviewFoe(i, if (i < spawns.len) spawns[i] else null, area);
    }

    fn collectPreview(view: *View, e: *editor.Editor, c: *Collection, area: *arena.Arena) !void {
        const p = e.ghost orelse return;
        if (!area.cuts().worn(&.{p})) area.fitGhost(try e.roster.some(e, .tailored), p);
        if (p.kind.cliff()) {
            if (e.prospectiveCliff(p)) |at| view.collectCave(at, p, area);
            return;
        }
        try view.collectOne(p, e.builtGround(), c, area, true);
    }

    fn collectCave(view: *View, at: @import("cave.zig").Site, p: Placement, area: *arena.Arena) void {
        actorList(view, .caves).add(.init(arena.fitted(at, area.cuts().fitting(p))));
    }

    fn trimSpecimens(view: *View, active: usize) void {
        const count = view.specimens.count();
        if (count < max_specimens or count == active) return;
        if (count < view.sweep_at and view.collected % sweep_period != 0) return;
        view.dropStaleSpecimens();
        view.sweep_at = @max(max_specimens, view.specimens.count() + max_specimens / 4);
    }

    fn collectActors(view: *View, p: Placement, ground: *const arena.terrain.Ground, area: *arena.Arena) void {
        if (!grove.baked(p.kind)) {
            const cap = arena.PlacementCap.of(p.kind) orelse return;
            if (actorOwner(cap) == null) return;
            if (cap != .braziers and arena.litKind(p.kind)) view.collectActor(.braziers, ground.seat(p), area.cuts().fitting(p), ground);
            switch (cap) {
                .bridges => actorList(view, .bridges).add(arena.bridge.Span.of(p, ground, area.cuts().fitting(p))),
                .caves => if (@import("cave.zig").site(p, ground)) |at| view.collectCave(at, p, area),
                .dragonflies => actorList(view, .dragonflies).add(.of(p, ground, area.cuts().fitting(p))),
                else => view.collectActor(cap, ground.seat(p), area.cuts().fitting(p), ground),
            }
        } else if (arena.litKind(p.kind)) view.collectActor(.braziers, ground.seat(p), area.cuts().fitting(p), ground);
    }

    fn collectOne(view: *View, p: Placement, ground: *const arena.terrain.Ground, c: *Collection, area: *arena.Arena, collect_actors: bool) !void {
        if (collect_actors) view.collectActors(p, ground, area);
        if (!grove.baked(p.kind)) return;
        if (p.id != map_placement.unplaced_id and !view.live.contains(p.id)) return;
        const batch = try view.specimen(p, c, area);
        var posed = p;
        posed.lift += arena.DropBoulder.editorLift(&p);
        const matrices = grove.liveMatrices(posed, ground, c.recipes, batch.items);
        const debris_anchor = if (p.kind.floating()) grove.floatingAnchor(p, ground.seat(p), ground) else v(0, 0, 0);
        for (batch.items, matrices.constSlice()) |item, matrix| {
            if (item.count == 0) continue;
            try view.draws.append(gpa, .{
                .array = batch.array,
                .run = .{ .first = item.first, .count = item.count },
                .matrix = matrix,
                .casts_shadow = grove.castsShadow(p.kind),
                .debris_anchor = debris_anchor,
                .stand_in = if (p.id == map_placement.unplaced_id) null else .of(p.x, p.z),
            });
        }
    }

    fn collectActor(view: *View, cap: arena.PlacementCap, seated: Placement, fitting: wardrobe.Fitting, ground: *const arena.terrain.Ground) void {
        switch (cap) {
            .items => actorList(view, .items).add(.fromPlacement(arena.fitted(arena.Pickup.of(seated), fitting), null)),
            .chests => actorList(view, .chests).add(.{ .at = arena.fitted(arena.chestOf(seated), fitting) }),
            .crystals => actorList(view, .crystals).add(.{ .at = arena.fitted(arena.crystalOf(seated), fitting) }),
            inline .birds, .rats, .squirrels, .crabs, .jellyfish, .schools => |kind| view.game.addWildlife(@field(sim.Game.Wildlife, @tagName(kind)), seated, fitting, ground),
            .campers => actorList(view, .campers).add(.spawn(seated, fitting)),
            .fireflies => actorList(view, .fireflies).add(.of(seated)),
            .gates => actorList(view, .gates).add(arena.fitted(arena.gateOf(seated), fitting)),
            .braziers => actorList(view, .braziers).add(arena.fitted(arena.brazierOf(seated), fitting)),
            .spawns => actorList(view, .spawns).add(arena.fitted(arena.spawnOf(seated), fitting)),
            .locations => if (arena.LocationLight.of(seated)) |light| actorList(view, .locations).add(light),
            .ramps, .ladders, .trees, .ruins, .props, .caves, .bridges, .dragonflies => unreachable,
        }
    }

    fn poseHero(view: *View, e: *const editor.Editor) void {
        const g = &view.game;
        g.vision.everything = true;
        g.pos = e.startPosition();
        g.face = arena.facingOf(e.map.start.yaw);
    }

    const unfiltered = retro.Settings{};

    pub fn filter(view: *const View, settings: *const retro.Settings) *const retro.Settings {
        return if (view.preview) settings else &unfiltered;
    }

    pub fn draw(view: *View, renderer: *lighting.Renderer, camera: rl.Camera3D, looks: wardrobe.Looks, settings: *const retro.Settings, time: f32, area: *arena.Arena) !void {
        view.game.time = time;
        try renderer.draw(&view.game, camera, view.phase, view.filter(settings), .{ .scene = time, .film = time }, looks, area);
        view.live_moved = false;
    }
};

const Detailed = struct {
    renderer: *const lighting.Renderer,

    pub fn holds(d: Detailed, layer: distant_chunks.Layer, at: At) bool {
        return switch (layer) {
            .ground => @import("ground_art.zig").draws(at),
            .water => d.renderer.water.draws(at),
            .scenery => d.renderer.grove.draws(at, d.renderer.stream),
        };
    }
};

fn drawLive(ctx: *const anyopaque, shader: rl.Shader, pass: lighting.Renderer.Live.Pass) void {
    const view: *const View = @ptrCast(@alignCast(ctx));
    if (view.draws.items.len == 0 and (pass == .shadow or view.distant.shown.items.len == 0)) return;
    const view_projection = paper.beginVertexArrays(shader, gl.rlGetTextureIdDefault());
    defer paper.endVertexArrays();
    const transform = paper.ModelUniform.init(shader, view_projection, if (pass == .surface) pass.surface.model else null);
    defer transform.reset();
    if (pass == .surface) {
        transform.put(rl.math.matrixIdentity());
        view.distant.draw(view.detailed.?);
    }
    var debris_anchor = v(0, 0, 0);
    for (view.draws.items) |d| {
        if (pass == .shadow and !d.casts_shadow) continue;
        if (pass == .surface) if (d.stand_in) |at| if (!view.detailed.?.holds(.scenery, at)) continue;
        const array = d.array orelse continue;
        transform.put(d.matrix);
        if (pass == .surface and !std.meta.eql(debris_anchor, d.debris_anchor)) {
            debris_anchor = d.debris_anchor;
            gl.rlSetUniform(pass.surface.debris_anchor, &debris_anchor, @intFromEnum(rl.ShaderUniformDataType.vec3), 1);
        }
        var once = paper.Run.Once{ .run = d.run };
        array.drawRuns(&once);
    }
    if (pass == .surface and debris_anchor.z < 0) {
        const clear = v(0, 0, 0);
        gl.rlSetUniform(pass.surface.debris_anchor, &clear, @intFromEnum(rl.ShaderUniformDataType.vec3), 1);
    }
}

test "a generator rule change marks only that model's specimens dirty" {
    const area = try arena.testArena();
    defer area.destroy();
    const kinds = [_]map_placement.Kind{ .tree, .snag, .grass, .flowers, .arch, .brazier };
    for (std.enums.values(gen.Kind)) |changed| {
        var recipes = gen.Recipes{};
        recipes.step(changed, 0, true);
        var original = Collection{ .recipes = .{} };
        var edited = Collection{ .recipes = recipes };
        for (kinds) |kind| {
            const p = Placement{ .kind = kind, .x = 0, .z = 0, .seed = 7, .shape = jitter.defaultShape(.arch) };
            const same = std.meta.eql(Key.of(p, &original, area), Key.of(p, &edited, area));
            try std.testing.expectEqual(wardrobe.Model.of(kind).generator() != changed, same);
        }
    }
}

test "a tree's own style gives it its own specimen" {
    const area = try arena.testArena();
    defer area.destroy();
    var c = Collection{ .recipes = .{} };
    const plain = Placement{ .kind = .tree, .x = 0, .z = 0, .seed = 7 };
    var styled = plain;
    styled.style = .{ .tree = .{ .crown = .weeping } };
    try std.testing.expect(!KeyContext.eql(.{}, Key.of(plain, &c, area), Key.of(styled, &c, area)));
    try std.testing.expect(KeyContext.hash(.{}, Key.of(plain, &c, area)) != KeyContext.hash(.{}, Key.of(styled, &c, area)));
    const rock = Placement{ .kind = .boulder, .x = 0, .z = 0, .seed = 7 };
    var round = rock;
    round.round = true;
    var brittle = rock;
    brittle.brittle = 1;
    for ([_]Placement{ round, brittle }) |shaped| try std.testing.expect(!KeyContext.eql(.{}, Key.of(rock, &c, area), Key.of(shaped, &c, area)));
}

test "moving and posing a live tree reuses its specimen for every surface and shadow range" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]map_placement.Kind{ .tree, .snag }) |kind| {
        var view = View{ .collected = 1 };
        defer view.deinit();
        var c = Collection{ .recipes = .{} };
        var p = Placement{ .kind = kind, .id = 1, .x = 1, .z = 2, .seed = 29 };
        try view.live.put(gpa, p.id, 1);
        const key = Key.of(p, &c, area);
        const batch = try grove.localBatch(p, c.recipes, area.cuts().fitting(p));
        try view.specimens.put(gpa, key, .{ .batch = batch, .used = 0 });
        const ground = area.groundMap();
        try view.collectOne(p, ground, &c, area, true);
        try view.trackCasters();
        try std.testing.expect(view.draws.items.len > 1);
        view.live_moved = false;
        view.draws.clearRetainingCapacity();
        view.collected += 1;
        p.x += 2;
        p.yaw = 37;
        p.lean = 13;
        p.lean_dir = 94;
        p.scale = 0.8;
        p.lift = 0.5;
        try std.testing.expect(KeyContext.eql(.{}, key, Key.of(p, &c, area)));
        try view.collectOne(p, ground, &c, area, true);
        try view.trackCasters();
        try std.testing.expect(view.live_moved);
        try std.testing.expectEqual(@as(usize, 1), view.specimens.count());
        const matrices = grove.liveMatrices(p, ground, c.recipes, batch.items);
        var i: usize = 0;
        var count: usize = 0;
        for (batch.items, matrices.constSlice()) |item, matrix| {
            if (item.count == 0) continue;
            const draw = view.draws.items[i];
            const caster = view.casters.items[i];
            try std.testing.expectEqual(count, draw.run.first);
            try std.testing.expectEqual(item.count, draw.run.count);
            try std.testing.expectEqual(draw.run, caster.run);
            try std.testing.expectEqual(matrix, draw.matrix);
            try std.testing.expectEqual(draw.matrix, caster.matrix);
            count += draw.run.count;
            i += 1;
        }
        try std.testing.expectEqual(batch.vertices.len, count);
        try std.testing.expectEqual(i, view.casters.items.len);
        try std.testing.expectEqual(i, view.draws.items.len);
    }
}

pub fn testRenderer(chunks: Chunks) lighting.Renderer {
    var renderer: lighting.Renderer = undefined;
    renderer.grove = chunks;
    renderer.scene = null;
    renderer.map_texture = .{};
    renderer.tracks = .{};
    renderer.water = .{};
    renderer.resetMapEffects();
    return renderer;
}

test "a fixture-only bake reuses the current surface and restages the arena" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const gate = try e.place(.{ .kind = .gate, .x = 1, .z = 2 });
    const editor_serial = e.groundNow().serial;
    var renderer = testRenderer(try Chunks.snapshot(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    e.map.get(gate).?.x += 1;
    e.touchGeometry(gate, .gate);

    var view = View{};
    defer view.deinit();
    const previous_serial = area.groundMap().serial;
    try view.startBake(&e, &renderer.grove, .{}, area);
    try std.testing.expect(view.bake.?.thread == null);
    try std.testing.expectEqual(@as(usize, 0), view.bake.?.next.changes.len);
    view.finishBake(&e, &renderer, area);
    try std.testing.expectEqual(@as(usize, 1), view.bakes);
    try std.testing.expectEqual(@as(f32, 2), area.gates()[0].x);
    try std.testing.expectEqual(editor_serial, e.builtGround().serial);
    const arena_serial = area.groundMap().serial;
    try std.testing.expect(arena_serial != editor_serial and arena_serial != previous_serial);

    e.map.get(gate).?.x += 1;
    e.touchGeometry(gate, .gate);
    try view.sync(&e, &renderer, area);
    const staged_version = area.version();
    try view.startBake(&e, &renderer.grove, .{}, area);
    view.finishBake(&e, &renderer, area);
    try std.testing.expectEqual(@as(usize, 2), view.bakes);
    try std.testing.expectEqual(staged_version, area.version());
    try std.testing.expectEqual(@as(f32, 3), area.gates()[0].x);

    e.arm(.{ .cover = .dirt });
    e.paint(0.25, 0.25, false);
    try std.testing.expect(e.builtGround().cover_version != area.groundMap().cover_version);
    try view.startBake(&e, &renderer.grove, .{}, area);
    view.finishBake(&e, &renderer, area);
    try std.testing.expectEqual(@as(usize, 3), view.bakes);
    try std.testing.expectEqual(staged_version + 1, area.version());
    try std.testing.expectEqual(e.builtGround().cover_version, area.groundMap().cover_version);
}

test "bridge colors refresh live spans and only geometry edits restage collision" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const fixture = map_bundle.plank_bridges_fixture;
    e.reset(try map_bundle.loadBundled(fixture), fixture);
    var renderer = testRenderer(try Chunks.snapshot(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    var view = View{};
    defer view.deinit();
    try view.adopt(&e, &renderer, area);
    const looks = wardrobe.Looks{};
    try view.frame(&e, &renderer, looks, 0, area);
    const version = area.version();
    const span = view.bridges.constSlice()[0];
    try std.testing.expect(span.usable);
    e.select(span.id, false);
    try std.testing.expect(try e.tailor(.bridge_rope, looks.bridge_rope, .{ .slider = .{ .which = .red, .value = 9 } }));
    try e.endGesture();
    try view.frame(&e, &renderer, looks, bake_delay, area);
    const fitting = view.bridges.constSlice()[0].fitting;
    try std.testing.expect(fitting.band(.bridge_rope) != wardrobe.Part.bridge_rope.band());
    try std.testing.expectEqual(area.cuts().fitting(e.map.at(span.id).?), fitting);
    try std.testing.expectEqual(version, area.version());
    try std.testing.expect(try e.tailor(.bridge_rope, looks.bridge_rope, .{ .slider = .{ .which = .red, .value = 17 } }));
    e.editSelection(@as(f32, 0.25), struct {
        fn move(dz: f32, p: *Placement) void {
            p.z += dz;
        }
    }.move);
    try e.endGesture();
    try view.frame(&e, &renderer, looks, 0, area);
    try std.testing.expect(area.version() != version);
    try std.testing.expectEqual(view.bridges.constSlice()[0].root, area.bridges()[0].root);
}

test "ladder colors update the preview without restaging terrain or scenery" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .ladder, .x = 5, .z = 0 });
    var renderer = testRenderer(try Chunks.snapshot(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    var view = View{};
    defer view.deinit();
    try view.adopt(&e, &renderer, area);
    try view.frame(&e, &renderer, .{}, 0, area);
    const version = area.version();
    const serial = area.groundMap().serial;
    e.select(id, false);
    const looks = wardrobe.Looks{};
    for ([_]u8{ 9, 17 }) |red| {
        try std.testing.expect(try e.tailor(.ladder_wood, looks.ladder_wood, .{ .slider = .{ .which = .red, .value = red } }));
        try view.frame(&e, &renderer, looks, bake_delay, area);
        const ladder = renderer.scene.?.props.ground.ladders.constSlice()[0];
        try std.testing.expectEqual(red, ladder.look.values.red);
        try std.testing.expect(area.cuts().bandFor(.ladder_wood, ladder.look) != wardrobe.Part.ladder_wood.band());
        try std.testing.expectEqual(version, area.version());
        try std.testing.expectEqual(serial, area.groundMap().serial);
        try std.testing.expect(!view.stale and view.live.count() == 0 and view.bake == null);
    }
    try e.endGesture();
}

test "fog door colors update the live gate without restaging collision or scenery" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .fog_door, .x = 1, .z = 2, .shape = jitter.defaultShape(.fog_door) });
    var renderer = testRenderer(try Chunks.snapshot(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    var view = View{};
    defer view.deinit();
    try view.adopt(&e, &renderer, area);
    try view.frame(&e, &renderer, .{}, 0, area);
    const version = area.version();
    e.select(id, false);
    const looks = wardrobe.Looks{};
    for (wardrobe.Model.fog_door.parts()) |part| {
        try std.testing.expect(try e.tailor(part, wardrobe.materialOf(looks, part), .{ .slider = .{ .which = .red, .value = 9 } }));
        try e.endGesture();
        try view.frame(&e, &renderer, looks, bake_delay, area);
        const fitting = view.gates.constSlice()[0].fitting;
        try std.testing.expect(fitting.band(part) != part.band());
        try std.testing.expectEqual(area.cuts().fitting(e.map.at(id).?), fitting);
        try std.testing.expectEqual(version, area.version());
        try std.testing.expect(!view.stale and view.live.count() == 0 and view.bake == null);
    }
}

test "relief edits and undo keep the staged layout and actors until the ground shape changes" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = 4, .z = 0 });
    _ = try e.place(.{ .kind = .pib, .x = 2, .z = 2 });
    var renderer = testRenderer(try Chunks.snapshot(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    var view = View{};
    defer view.deinit();
    try view.adopt(&e, &renderer, area);
    try view.collect(&e, .{}, area);
    const version = area.version();
    const original = area.groundMap().reliefAt(0.4, 0.3);
    try std.testing.expect(original != 0);
    e.arm(.{ .relief = .smooth });
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    try e.endStroke();
    for ([_]f32{ 0, original }, 0..) |expected, step| {
        const before = area.groundMap().serial;
        if (step == 1) _ = try e.undo();
        try view.sync(&e, &renderer, area);
        try view.collect(&e, .{}, area);
        try std.testing.expectEqual(version, area.version());
        try std.testing.expectEqual(1, view.collected);
        try std.testing.expectEqual(v(2, 0, 2), view.game.foes[0].pos);
        try std.testing.expect(view.layout_revision.?.matches(LayoutRevision.of(&e, area)));
        try std.testing.expect(!view.stale and area.groundMap().serial != before);
        try std.testing.expect(view.matchesLayoutGround(e.builtGround(), area));
        try std.testing.expectEqual(expected, area.groundMap().reliefAt(0.4, 0.3));
        try std.testing.expectEqualDeep(e.ground.relief_heights, area.groundMap().relief_heights);
    }
    const cell = arena.terrain.cellAt(0.25, 0.25).?;
    e.setCell(.levels, cell, 1);
    try view.sync(&e, &renderer, area);
    try std.testing.expect(area.version() != version);
    e.setCell(.relief, cell, @intFromEnum(arena.terrain.Relief.smooth));
    e.setCell(.cover, cell, @intFromEnum(arena.terrain.Cover.sand));
    try view.sync(&e, &renderer, area);
    try std.testing.expectEqual(arena.terrain.Cover.sand, area.groundMap().cells.at(cell).cover);
    e.setCell(.relief, cell, @intFromEnum(arena.terrain.Relief.rolling));
    e.map.get(tree).?.x = 6;
    e.touchGeometry(tree, .tree);
    try view.sync(&e, &renderer, area);
    try std.testing.expectEqual(@as(f32, 6), area.trees()[0].x);
    try std.testing.expectEqualDeep(e.ground.relief_heights, area.groundMap().relief_heights);
}

test "a tree's color refreshes cuts without rebuilding collision or hiding a pending move" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    var renderer = testRenderer(try Chunks.snapshot(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    var view = View{};
    defer view.deinit();
    try view.adopt(&e, &renderer, area);
    const version = area.version();
    e.select(id, false);
    const base = (wardrobe.Looks{}).leaves;
    try std.testing.expect(try e.tailor(.leaves, base, .{ .slider = .{ .which = .red, .value = 9 } }));
    try view.sync(&e, &renderer, area);
    try view.syncCuts(&e, area);
    try std.testing.expect(area.cuts().worn(e.map.placements.items));
    try std.testing.expectEqual(version, area.version());
    try e.endGesture();
    e.map.get(id).?.x = 3;
    e.touchGeometry(id, .tree);
    try std.testing.expect(try e.tailor(.leaves, base, .{ .slider = .{ .which = .red, .value = 11 } }));
    try view.sync(&e, &renderer, area);
    try std.testing.expectEqual(@as(f32, 3), area.trees()[0].x);
    try e.endGesture();
}

test "live yaw and lean refresh sight and shadows while an older bake finishes" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 0.25, .top = 3 } });
    var renderer = testRenderer(try Chunks.generate(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    var view = View{};
    defer view.deinit();
    try view.adopt(&e, &renderer, area);

    const wall = e.map.at(id).?;
    var collection = Collection{ .recipes = .{} };
    try view.specimens.put(gpa, Key.of(wall, &collection, area), .{
        .batch = try grove.localBatch(wall, .{}, area.cuts().fitting(wall)),
        .used = 0,
    });

    const Probe = struct {
        fn blocks(area_: *arena.Arena, x: f32, z: f32) bool {
            for (area_.sightBlocksAt(1.6, .observer)) |box| if (box.contains(x, z)) return true;
            return false;
        }

        fn turn(_: void, p: *Placement) void {
            p.yaw = 90;
        }

        fn tilt(_: void, p: *Placement) void {
            p.lean = 30;
            p.lean_dir = 90;
        }
    };
    const ground = area.groundMap().serial;
    const first = area.sightRevision();
    const across: f32 = 0.7;
    try std.testing.expect(!Probe.blocks(area, 0, across) and Probe.blocks(area, across, 0));

    e.select(id, false);
    try e.beginGesture();
    e.editSelection({}, Probe.turn);
    try view.frame(&e, &renderer, .{}, 0, area);
    try std.testing.expect(!area.sightRevision().eql(first));
    try std.testing.expectEqual(ground, area.groundMap().serial);
    try std.testing.expect(Probe.blocks(area, 0, across) and !Probe.blocks(area, across, 0));
    const stand = v(0.93, 0, across);
    try std.testing.expectEqual(@as(?V, stand), area.playtestStart(stand));
    try std.testing.expect(renderer.scene.?.moved);
    const turned = view.casters.items[0].matrix;
    try e.endGesture();
    const bake = try gpa.create(Bake);
    bake.* = .{
        .next = .{ .source = (try Chunks.snapshot(&e.map, .{}, area.cuts())).source },
        .stamp = view.stamp,
        .ground_serial = e.builtGround().serial,
        .result = {},
        .done = .init(true),
    };
    view.bake = bake;

    try e.beginGesture();
    e.editSelection({}, Probe.tilt);
    try view.frame(&e, &renderer, .{}, 0, area);
    try std.testing.expectEqual(@as(usize, 1), view.bakes);
    try std.testing.expectEqual(ground, area.groundMap().serial);
    try std.testing.expect(view.live.contains(id));
    try std.testing.expect(!Probe.blocks(area, 0, across) and Probe.blocks(area, stand.x, across));
    try std.testing.expect(renderer.scene.?.moved);
    try std.testing.expect(!std.meta.eql(turned, view.casters.items[0].matrix));
    const x = stand.x;
    try std.testing.expect(!area.clearStrike(v(x, 1.6, -3), v(x, 1.6, 3)));
    try std.testing.expect(area.clearStrike(v(0, 1.6, -3), v(0, 1.6, 3)));
    const adjusted = area.playtestStart(stand);
    try std.testing.expect(adjusted == null or !std.meta.eql(adjusted.?, stand));
    try e.endGesture();
    _ = try e.undo();
    try view.frame(&e, &renderer, .{}, 0, area);
    try std.testing.expect(Probe.blocks(area, 0, across) and !Probe.blocks(area, stand.x, across));
}

test "a ghost with its own look wears it before it is placed" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    view.ground_serial = e.groundNow().serial;
    try view.collect(&e, .{}, area);
    for ([_]u8{ 120, 121 }) |red| {
        var pib = Placement{ .kind = .pib, .x = 1, .z = 2 };
        pib.tailoring.at(.hide).set.insert(.red);
        pib.tailoring.at(.hide).values.red = red;
        e.ghost = pib;
        try view.collect(&e, .{}, area);
        const fitting = area.cuts().fitting(pib);
        try std.testing.expect(fitting.band(.hide) != wardrobe.Part.hide.band());
        try std.testing.expectEqual(fitting, view.game.foes[0].fitting);
    }
}

test "a cave ghost wears its own look before it is placed" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    arena.terrain.paint(&e.map, -2, 1, 0, 2, 1);
    arena.terrain.paint(&e.map, 1, 2, 0, 2, -1);
    e.arm(.{ .kind = .cave });
    e.rollGhost(0.125, -0.25);
    var ghost = e.ghost.?;
    ghost.tailoring.at(.cave_stone).set.insert(.red);
    ghost.tailoring.at(.cave_stone).values.red = 120;
    e.ghost = ghost;
    try std.testing.expect(e.prospectiveCliff(ghost) != null);
    var view = View{};
    defer view.deinit();
    view.ground_serial = e.groundNow().serial;
    try view.collect(&e, .{}, area);
    const fitting = area.cuts().fitting(ghost);
    try std.testing.expect(fitting.band(.cave_stone) != wardrobe.Part.cave_stone.band());
    try std.testing.expectEqual(fitting, view.game.caves.constSlice()[0].at.fitting);
}

test "moving the hero start and placing a foe updates the posed actors without a grove bake" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    view.ground_serial = e.groundNow().serial;
    try e.placeStart(3, 4);
    var pib = Placement{ .kind = .pib, .x = 1, .z = 2 };
    pib.tailoring.at(.hide).set.insert(.red);
    pib.tailoring.at(.hide).values.red = 120;
    const id = try e.place(pib);
    var renderer = testRenderer(try .empty(.{}));
    defer renderer.grove.deinit();
    try view.sync(&e, &renderer, area);
    try view.collect(&e, .{}, area);
    try std.testing.expect(!view.stale and view.live.count() == 0);
    try std.testing.expectEqual(v(3, 0, 4), view.game.pos);
    try std.testing.expectEqual(v(1, 0, 2), view.game.foes[0].pos);
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(@as(u64, 1), view.collected);
    const before_ghost = view.last_collection.?;
    e.select(id, false);
    e.editSelection(@as(f32, 4), struct {
        fn move(x: f32, p: *Placement) void {
            p.x = x;
        }
    }.move);
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(v(4, 0, 2), view.game.foes[0].pos);
    try std.testing.expect(view.last_collection.?.sameCuts(before_ghost));
    e.ghost = .{ .kind = .pib, .x = 2, .z = 3 };
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(v(2, 0, 3), view.game.foes[1].pos);
    try std.testing.expect(view.last_collection.?.sameCuts(before_ghost));
    try area.loadEditor(&.{});
    try std.testing.expectEqual(wardrobe.Part.hide.band(), area.cuts().fitting(pib).band(.hide));
    try view.collect(&e, .{}, area);
    try std.testing.expect(!view.last_collection.?.sameCuts(before_ghost));
    try std.testing.expect(area.cuts().fitting(pib).band(.hide) != wardrobe.Part.hide.band());
    e.moveStart(-2, 1);
    const collected = view.collected;
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(collected, view.collected);
    try std.testing.expectEqual(v(-2, 0, 1), view.game.pos);
    try std.testing.expectEqual(v(2, 0, 3), view.game.foes[1].pos);
    e.ghost = null;
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(@as(u8, 0), view.game.foes[1].hp);
    e.paint(-2, 1, false);
    _ = e.groundNow();
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(arena.terrain.step, view.game.pos.y);
    try e.untailor(.hide);
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(wardrobe.Part.hide.band(), area.cuts().fitting(pib).band(.hide));
    _ = try e.undo();
    try view.collect(&e, .{}, area);
    try std.testing.expect(area.cuts().fitting(pib).band(.hide) != wardrobe.Part.hide.band());
    _ = try e.redo();
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(wardrobe.Part.hide.band(), area.cuts().fitting(pib).band(.hide));
}

test "bird and pickup edits reach the editor and playtest without rebaking the grove" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    var renderer = testRenderer(try Chunks.snapshot(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    try view.adopt(&e, &renderer, area);
    const bird = try e.place(.{ .kind = .bird, .x = 1, .z = 2, .lift = 0.5 });
    _ = try e.place(.{ .kind = .cracked_fragment, .x = 3, .z = 4 });
    e.select(bird, false);
    try e.beginGesture();
    e.editSelection(@as(f32, 5), struct {
        fn move(x: f32, p: *Placement) void {
            p.x = x;
        }
    }.move);
    try e.endGesture();
    try view.frame(&e, &renderer, .{}, bake_delay, area);
    try std.testing.expect(view.bake == null and !view.stale and view.live.count() == 0);
    try view.flush(&e, &renderer, .{}, area);
    try std.testing.expectEqual(@as(usize, 0), view.bakes);
    try std.testing.expectEqual(v(5, arena.floor_y + 0.5, 2), view.game.birds.get(0).pos);
    try std.testing.expectEqual(v(3, 0, 4), view.game.items.get(0).pos);
    try area.loadPlayable(&e.map, v(0, 0, 0));
    var play = sim.Game.fresh(area);
    defer play.deinit();
    try std.testing.expectEqual(view.game.birds.get(0).pos, play.birds.get(0).pos);
    try std.testing.expectEqual(view.game.items.get(0).pos, play.items.get(0).pos);
}

test "placing a location updates outlines without reloading the arena or baking" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    var renderer = testRenderer(try Chunks.snapshot(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    try view.adopt(&e, &renderer, area);
    const arena_serial = area.groundMap().serial;

    const id = try e.place(.{ .kind = .location, .x = 3, .z = 4, .shape = .{ .w = 4, .d = 2 } });
    try view.frame(&e, &renderer, .{}, bake_delay, area);
    try view.outlines.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 4), view.outlines.segments.items.len);
    try std.testing.expect(renderer.scene.?.location_lights.len == 0);
    e.select(id, false);
    const shift = @import("editor_fields.zig").FieldShift;
    try e.beginGesture();
    e.editFields(shift{ .field = .light, .delta = 60 }, shift.apply);
    e.editFields(shift{ .field = .light_tint, .delta = 5 }, shift.apply);
    e.editFields(shift{ .field = .light_night, .delta = 1 }, shift.apply);
    e.preview_night = true;
    try view.frame(&e, &renderer, .{}, 0, area);
    const light = renderer.scene.?.location_lights[0];
    try std.testing.expect(light.strength == 0.6 and light.tint == map_placement.light_tints[5].rgb and light.night);
    try std.testing.expect(view.phase == vision.midnight);
    try e.endGesture();
    _ = try e.undo();
    try view.frame(&e, &renderer, .{}, 0, area);
    try std.testing.expect(renderer.scene.?.location_lights.len == 0);
    _ = try e.redo();
    try view.frame(&e, &renderer, .{}, 0, area);
    try std.testing.expectEqual(light, renderer.scene.?.location_lights[0]);
    try std.testing.expect(view.bake == null and !view.stale and view.live.count() == 0);
    try view.flush(&e, &renderer, .{}, area);
    try std.testing.expectEqual(@as(usize, 0), view.bakes);
    try std.testing.expectEqual(arena_serial, area.groundMap().serial);
}

test "a placed bridge keeps its valid outline when a bank is painted shallow" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.reset(try map_bundle.loadBundled(map_bundle.bridge_fixture), map_bundle.bridge_fixture);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&e.map);
    const bridge = area.bridges()[0];
    try std.testing.expect(bridge.usable);
    e.arm(.{ .shallows = .clear });
    e.brush.radius = 0.5;
    try e.beginStroke();
    e.paint(bridge.root.x, bridge.root.z, false);
    try e.endStroke();
    try std.testing.expect(e.groundNow().shallowsAt(bridge.root.x, bridge.root.z) != null);
    try area.loadEditor(&e.map);

    var view = View{};
    defer view.deinit();
    try view.collect(&e, .{}, area);
    const spans = view.bridges.constSlice();
    try std.testing.expect(area.bridges()[0].usable and spans[0].usable);
    try view.outlines.track(&e, null, spans);
    try std.testing.expectEqual(ui.water_blue, view.outlines.segments.items[0].color);
}

test "placed and moving preview centipedes stay above ground while live ambushes start buried" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    _ = try e.place(.{ .kind = .twinned_centipede, .x = 4, .z = 4 });
    _ = e.groundNow();
    const area = try @import("game_fixture.zig").loadedArena(&e.map);
    defer area.destroy();
    var view = View{};
    defer view.deinit();
    try view.collect(&e, .{}, area);
    const placed = &view.game.foes[0];
    try std.testing.expect(placed.bodyShown() == 1 and placed.centipedePose().sink == 0);
    for ([_]f32{ -4, -3 }) |x| {
        e.ghost = .{ .kind = .twinned_centipede, .x = x, .z = -3 };
        try view.collect(&e, .{}, area);
        const ghost = &view.game.foes[1];
        try std.testing.expect(ghost.pos.x == x and ghost.bodyShown() == 1 and ghost.centipedePose().sink == 0);
    }
    view.game.placeFoes(area.spawns(), area);
    try std.testing.expect(placed.ai == .idle and placed.buried() and placed.bodyShown() == 0);
}

test "a moving ghost re-collected alone matches a full collection" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    for ([_]map_placement.Kind{ .pib, .chest, .bird, .gate, .brazier, .crystal, .rat, .squirrel, .crab, .cracked_fragment, .fireflies, .cattails, .dragonfly }, 0..) |kind, i| {
        _ = try e.place(.{ .kind = kind, .x = @as(f32, @floatFromInt(i)) * 3 - 9, .z = 5 });
    }
    _ = e.groundNow();
    var moving = View{};
    defer moving.deinit();
    try moving.collect(&e, .{}, area);
    const full_collects = moving.collected;
    for ([_]map_placement.Kind{ .pib, .pib, .twinned_centipede, .chest, .gate, .brazier, .bird, .rat, .squirrel, .crab, .crystal, .cracked_fragment, .fireflies, .dragonfly }, 0..) |kind, i| {
        e.ghost = .{ .kind = kind, .x = @as(f32, @floatFromInt(i)) - 4, .z = -3 };
        try moving.collect(&e, .{}, area);
        var fresh = View{};
        defer fresh.deinit();
        try fresh.collect(&e, .{}, area);
        try std.testing.expectEqual(full_collects, moving.collected);
        try std.testing.expectEqual(fresh.draws.items.len, moving.draws.items.len);
        inline for (actor_caps) |cap| {
            const expected = actorList(&fresh, cap).constSlice();
            const actual = actorList(&moving, cap).constSlice();
            try std.testing.expectEqual(expected.len, actual.len);
            for (expected, actual) |a, b| try std.testing.expect(std.meta.eql(a, b));
        }
        for (fresh.game.foes, moving.game.foes) |a, b| {
            try std.testing.expectEqual(a.hp, b.hp);
            if (a.hp > 0) try std.testing.expect(std.meta.eql(a, b));
        }
    }
}

test "layout replay follows an unlit minecart location through edits" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = -4, .z = 0 });
    const id = try e.place(.{ .kind = .location, .x = 3, .z = 4, .shape = .{ .w = 2, .d = 2 } });
    e.select(id, false);
    try e.editLocationName(id, "Minecart");
    _ = try view.stageLayout(&e, e.groundNow(), area, true);
    const start = area.minecart().?;
    try std.testing.expectEqual(v(3, e.builtGround().top(3, 4) + arena.floor_y, 4), start);
    e.map.get(tree).?.x -= 1;
    e.touchGeometry(tree, .tree);
    _ = try view.stageLayout(&e, e.groundNow(), area, false);
    try std.testing.expectEqual(start, area.minecart().?);
    try e.editLocationName(id, "Station");
    _ = try view.stageLayout(&e, e.groundNow(), area, false);
    try std.testing.expect(area.minecart() == null);
    try e.editLocationName(id, "minecart");
    _ = try view.stageLayout(&e, e.groundNow(), area, false);
    try std.testing.expectEqual(start, area.minecart().?);
    try e.beginGesture();
    e.dragSelection(5, 4);
    try e.endGesture();
    _ = try view.stageLayout(&e, e.groundNow(), area, true);
    try std.testing.expectEqual(e.map.get(id).?.x, area.minecart().?.x);
    try std.testing.expect(start.x != area.minecart().?.x);
    try e.deleteSelection();
    _ = try view.stageLayout(&e, e.groundNow(), area, false);
    try std.testing.expect(area.minecart() == null);
}

test "actor replay grows only the lists that receive placements" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    _ = e.groundNow();
    try view.collect(&e, .{}, area);
    _ = try e.place(.{ .kind = .bird, .x = 1, .z = 2 });
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(1, view.changed.items.len);
    try std.testing.expectEqual(1, view.game.birds.len);
    try std.testing.expectEqual(0, actorList(&view, .schools).buffer.len);
}

test "a baked placement move keeps unrelated actors until their inputs change" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = -3, .z = 0 });
    const snag = try e.place(.{ .kind = .snag, .x = -6, .z = 0 });
    const bird = try e.place(.{ .kind = .bird, .x = 3, .z = 0 });
    _ = try e.place(.{ .kind = .bird, .x = 6, .z = 0 });
    for (0..29) |_| _ = try e.map.add(.{ .kind = .grass, .x = 2, .z = 3 });
    _ = e.groundNow();
    var view = View{};
    defer view.deinit();
    try view.collect(&e, .{}, area);
    view.game.birds.slice()[0].flight = 0.5;
    var collection = Collection{ .recipes = .{} };
    for ([_]u32{ snag, tree }) |id| {
        const p = e.map.get(id).?;
        p.x -= 1;
        e.touchGeometry(id, p.kind);
        try view.live.put(gpa, id, 1);
        const key = Key.of(p.*, &collection, area);
        const batch = try grove.localBatch(p.*, collection.recipes, area.cuts().fitting(p.*));
        try view.specimens.put(gpa, key, .{ .batch = batch, .used = 0 });
    }
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(@as(?f32, 0.5), view.game.birds.constSlice()[0].flight);
    const sparse = try std.testing.allocator.dupe(Draw, view.draws.items);
    defer std.testing.allocator.free(sparse);
    try std.testing.expect(sparse.len > 1);
    view.last_collection = null;
    try view.collect(&e, .{}, area);
    try std.testing.expectEqualDeep(sparse, view.draws.items);
    view.game.birds.slice()[0].flight = 0.5;
    e.select(tree, false);
    try std.testing.expect(try e.tailor(.leaves, (wardrobe.Looks{}).leaves, .{ .slider = .{ .which = .red, .value = 11 } }));
    try e.endGesture();
    try view.syncCuts(&e, area);
    const painted = e.map.at(tree).?;
    const batch = try grove.localBatch(painted, collection.recipes, area.cuts().fitting(painted));
    try view.specimens.put(gpa, Key.of(painted, &collection, area), .{ .batch = batch, .used = 0 });
    try view.collect(&e, .{}, area);
    try std.testing.expect(area.cuts().fitting(painted).band(.leaves) != wardrobe.Part.leaves.band());
    try std.testing.expectEqual(@as(?f32, 0.5), view.game.birds.constSlice()[0].flight);
    const bird_capacity = view.game.birds.buffer.len;
    view.game.birds.slice()[1].flight = 0.75;
    for (e.map.placements.items) |*p| if (p.kind == .grass) {
        p.x += 1;
        e.touchGeometry(p.id, p.kind);
    };
    e.map.get(bird).?.x += 1;
    e.touchGeometry(bird, .bird);
    try view.collect(&e, .{}, area);
    try std.testing.expect(view.changed.items.len > bird_capacity);
    try std.testing.expectEqual(bird_capacity, view.game.birds.buffer.len);
    try std.testing.expectEqual(@as(?f32, 0.75), view.game.birds.constSlice()[1].flight);
    try std.testing.expectEqual(@as(?f32, null), view.game.birds.constSlice()[0].flight);
    try std.testing.expectEqual(@as(f32, 4), view.game.birds.constSlice()[0].pos.x);
}

test "a placed dragonfly and its ghost show at rest on their cattails and settle when the reed moves away" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const reed = try e.place(.{ .kind = .cattails, .x = 3, .z = 4 });
    _ = try e.place(.{ .kind = .dragonfly, .x = 3, .z = 4 });
    _ = e.groundNow();
    e.ghost = .{ .kind = .dragonfly, .x = 3.1, .z = 4 };
    var view = View{};
    defer view.deinit();
    const Shown = struct {
        fn heights(shown: *const View, scene: *arena.Arena) [2]f32 {
            var actors: @import("art.zig").Actors = .none;
            defer actors.deinit();
            actors.prepare(&shown.game, .{ .phase = vision.midnight, .preview = .{ .bridges = &.{}, .gates = &.{}, .dragonflies = shown.dragonflies.constSlice() } }, scene);
            const placed = actors.dragonflies[0].?;
            const ghost = actors.dragonflies[1].?;
            std.debug.assert(placed.opacity == 1 and placed.airborne == 0 and ghost.opacity == 1);
            return .{ placed.pos.y, ghost.pos.y };
        }
    };
    try view.collect(&e, .{}, area);
    for (Shown.heights(&view, area)) |y| try std.testing.expect(y > arena.floor_y + 0.9);
    e.map.get(reed).?.x = -6;
    e.touchGeometry(reed, .cattails);
    try view.collect(&e, .{}, area);
    for (Shown.heights(&view, area)) |y| try std.testing.expectApproxEqAbs(arena.floor_y, y, 0.001);
}

test "a full map still poses the next chest ghost" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    for (0..arena.PlacementCap.limit(.chests)) |i| {
        _ = try e.map.add(.{ .kind = .chest, .x = @as(f32, @floatFromInt(i % 8)) * 2, .z = @as(f32, @floatFromInt(i / 8)) * 2 });
    }
    _ = e.groundNow();
    e.ghost = .{ .kind = .chest, .x = -3, .z = -4 };
    var view = View{};
    defer view.deinit();
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(e.map.placements.items.len + 1, view.game.chests.len);
    var actors = art.Actors.init(&view.game, area);
    defer actors.deinit();
    try std.testing.expectEqual(v(-3, arena.floor_y, -4), actors.chests[e.map.placements.items.len].?.pos);
}

test "fixture ghosts invalidate cached shadows when placed, moved or removed" {
    var view = View{};
    for ([_]map_placement.Kind{ .gate, .brazier }) |kind| {
        var ghost = Placement{ .kind = kind, .x = 1, .z = 2 };
        try std.testing.expect(view.fixtureGhostMoved(ghost));
        try std.testing.expect(!view.fixtureGhostMoved(ghost));
        ghost.x += 1;
        try std.testing.expect(view.fixtureGhostMoved(ghost));
        try std.testing.expect(view.fixtureGhostMoved(null));
        try std.testing.expect(!view.fixtureGhostMoved(null));
    }
    try std.testing.expect(!view.fixtureGhostMoved(.{ .kind = .tree, .x = 1, .z = 2 }));
    for ([_]map_placement.Kind{ .iron_gate, .fog_door }) |kind| {
        try std.testing.expect(!view.fixtureGhostMoved(.{ .kind = kind, .x = 1, .z = 2 }));
        try std.testing.expect(!view.fixtureGhostMoved(.{ .kind = kind, .x = 2, .z = 2 }));
    }
    try std.testing.expect(!view.fixtureGhostMoved(null));
}

test "deepening a pond can change floating motion without changing the seat" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.brush.level = -1;
    e.brush.radius = 2;
    e.paint(0.25, 0.25, false);
    try e.pour(0.25, 0.25, .clear);
    const id = try e.place(.{ .kind = .floating_barrel, .x = 0.25, .z = 0.25, .scale = 4 });
    const p = e.map.at(id).?;
    const before = e.groundNow().seat(p);
    const anchor = grove.floatingAnchor(p, before, e.builtGround());
    const seats = try seatsOf(&e);
    e.brush.level = -2;
    e.paint(p.x, p.z, false);
    const after = e.groundNow().seat(p);
    try std.testing.expectEqual(before.lift, after.lift);
    try std.testing.expect(grove.floatingAnchor(p, after, e.builtGround()).z < anchor.z);
    try std.testing.expect(try seatsOf(&e) != seats);
}

test "terrain edits compare object heights and plant footings to the latest bake" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    e.brush.radius = 0.25;
    e.paint(2.25, 0.25, false);
    var bare = try Chunks.generate(&e.map, .{}, &.{});
    defer bare.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 0.25, .z = 0.25 });
    try std.testing.expect(try view.groundChanged(&e, &bare, area));
    const flat = view.seats;
    e.map.get(id).?.x = 2.25;
    e.touchGeometry(id, .tree);
    try view.startBake(&e, &bare, .{}, area);
    const worker = view.bake.?;
    worker.wait();
    try worker.result;
    const own = &worker.next.source.picks(.of(2.25, 0.25))[0];
    try std.testing.expect(own != &e.map.placements.items[e.map.indexOf(id).?]);
    try std.testing.expectEqual(e.map.at(id).?, own.*);
    var baked = try Chunks.generate(&e.map, .{}, &.{});
    defer baked.deinit();
    var whole = try grove.Mesh.generate(&e.map, .{}, &.{});
    defer whole.deinit();
    try std.testing.expectEqual(1, worker.next.changes.len);
    const built = try worker.next.changes[0].chunk;
    try std.testing.expectEqualSlices(grove.Vertex, whole.trees.vertices, built.pieces.get(.trees).batch.vertices);
    try std.testing.expect(flat != view.seats and !view.stale);
    e.paint(-15.25, 0.25, false);
    try std.testing.expect(try view.groundChanged(&e, &baked, area) and !view.stale);
    e.paint(4.25, 0.25, false);
    try std.testing.expect(try view.groundChanged(&e, &baked, area) and !view.stale);
    view.dropBake();
    e.paint(4.25, 0.25, true);
    try std.testing.expect(try view.groundChanged(&e, &baked, area) and !view.stale);
    _ = try view.stageLayout(&e, e.builtGround(), area, true);
    e.paint(4.25, 0.25, false);
    try std.testing.expect(try view.groundChanged(&e, &baked, area) and view.stale);
    try std.testing.expectEqual(try seatsOf(&e), view.seats);
    view.stale = false;
    e.paint(2.25, 0.25, true);
    try std.testing.expect(try view.groundChanged(&e, &baked, area) and view.stale);
    try std.testing.expectEqual(flat, view.seats);
}

test "moving grass leaves live shadow maps cached while caster additions and removals invalidate them" {
    var view = View{};
    defer view.deinit();
    const draw = Draw{ .array = null, .run = .{ .first = 0, .count = 3 }, .matrix = rl.math.matrixIdentity(), .casts_shadow = false };
    try view.draws.append(gpa, draw);
    try view.trackCasters();
    try std.testing.expect(!view.live_moved);
    view.draws.items[0].casts_shadow = true;
    try view.trackCasters();
    try std.testing.expect(view.live_moved);
    view.live_moved = false;
    try view.draws.append(gpa, draw);
    view.draws.items[1].matrix.m12 = 5;
    try view.trackCasters();
    try std.testing.expect(!view.live_moved);
    view.draws.items[0].casts_shadow = false;
    try view.trackCasters();
    try std.testing.expect(view.live_moved);
}

test "an idle specimen cache retains active entries and eventually frees entries from the previous frame" {
    const area = try arena.testArena();
    defer area.destroy();
    var view = View{ .collected = 2 };
    defer view.deinit();
    var c = Collection{ .recipes = .{} };
    for (0..max_specimens) |i| {
        const key = Key.of(.{ .kind = .grass, .seed = i, .x = 0, .z = 0 }, &c, area);
        try view.specimens.put(gpa, key, .{ .batch = .{ .items = &.{}, .vertices = &.{} }, .used = view.collected });
    }
    view.trimSpecimens(max_specimens);
    try std.testing.expectEqual(@as(usize, max_specimens), view.sweep_at);
    view.collected += 1;
    view.trimSpecimens(0);
    try std.testing.expectEqual(@as(usize, max_specimens), view.specimens.count());
    try std.testing.expect(view.sweep_at > max_specimens);
    view.collected = sweep_period;
    view.trimSpecimens(0);
    try std.testing.expectEqual(@as(usize, 0), view.specimens.count());
}

test "a failed bake keeps its cause until the input changes or a flush retries it" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    var renderer = testRenderer(try Chunks.generate(&e.map, .{}, &.{}));
    defer renderer.grove.deinit();
    try view.adopt(&e, &renderer, area);
    var looks = wardrobe.Looks{};
    looks.generators.grass.seed_variation = 2;
    view.recipes = looks.generators;
    try view.live.put(gpa, 7, view.stamp);
    const revision = area.version();
    const b = try gpa.create(Bake);
    b.* = .{ .next = try renderer.grove.plan(&e.map, looks.generators, area.cuts(), e.groundNow()), .stamp = view.stamp, .ground_serial = e.groundNow().serial, .result = error.OutOfMemory };
    b.done.store(true, .release);
    view.bake = b;
    for (0..3) |_| try view.frame(&e, &renderer, looks, bake_delay, area);
    try std.testing.expectEqual(error.OutOfMemory, view.bake_failure.?);
    try std.testing.expect(std.mem.indexOf(u8, e.message.constSlice(), "OutOfMemory") != null);
    try std.testing.expect(view.bake == null and view.live.contains(7));
    try std.testing.expectEqual(revision, area.version());

    try view.flush(&e, &renderer, looks.generators, area);
    try std.testing.expect(view.bake_failure == null and view.live.count() == 0);
    try std.testing.expectEqual(@as(usize, 1), view.bakes);
    try std.testing.expectEqual(looks.generators, renderer.grove.source.recipes);

    const old = try gpa.create(Bake);
    old.* = .{ .next = try renderer.grove.plan(&e.map, looks.generators, area.cuts(), e.groundNow()), .stamp = view.stamp, .ground_serial = e.groundNow().serial, .result = error.OutOfMemory };
    old.done.store(true, .release);
    view.bake = old;
    looks.generators.grass.seed_variation += 1;
    try view.frame(&e, &renderer, looks, bake_delay, area);
    try std.testing.expect(view.bake_failure == null and view.bake != null);
    try view.flush(&e, &renderer, looks.generators, area);
    try std.testing.expectEqual(@as(usize, 2), view.bakes);

    const previous = area.version();
    for (0..arena.max_gates + 1) |_| _ = try e.map.add(.{ .kind = .gate, .x = 0, .z = 0 });
    view.markStale();
    try std.testing.expectError(error.TooManyGates, view.flush(&e, &renderer, looks.generators, area));
    try std.testing.expectEqual(previous, area.version());
    try std.testing.expectEqual(@as(usize, 2), view.bakes);
}

test "the preview poses every foe of a crowd past the usual slots" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const crowd = @import("foe_kind.zig").slots + 1;
    for (0..crowd) |i| {
        _ = try e.map.add(.{ .kind = .pib, .x = @as(f32, @floatFromInt(i % 24)) - 12, .z = @as(f32, @floatFromInt(i / 24)) - 12 });
    }
    _ = e.groundNow();
    var view = View{};
    defer view.deinit();
    e.ghost = .{ .kind = .pib, .x = 0, .z = 13 };
    try view.collect(&e, .{}, area);
    for (view.game.foes[0..crowd], e.map.placements.items) |*foe, p| {
        try std.testing.expect(foe.hp > 0 and foe.pos.x == p.x and foe.pos.z == p.z);
    }
    try std.testing.expectEqual(13, view.game.foes[crowd].pos.z);
}

test "edits leave the same layout and actors as building both again" {
    const area = try arena.testArena();
    defer area.destroy();
    const whole = try arena.testArena();
    defer whole.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.reset(.{ .floor_w = 512, .floor_d = 512 }, "");
    var renderer = testRenderer(try Chunks.snapshot(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    var view = View{};
    defer view.deinit();
    try view.adopt(&e, &renderer, area);
    var prng = std.Random.DefaultPrng.init(12);
    const random = prng.random();
    const kinds = std.enums.values(map_placement.Kind);
    for (0..240) |round| {
        const x = @round(random.float(f32) * 160 - 80);
        const z = @round(random.float(f32) * 160 - 80);
        const items = e.map.placements.items;
        const any = if (items.len == 0) null else items[random.uintLessThan(usize, items.len)].id;
        if (any != null and random.boolean()) e.select(any.?, false);
        switch (random.uintLessThan(u8, 8)) {
            0, 1, 2 => {
                const kind = kinds[random.uintLessThan(usize, kinds.len)];
                if (kind != .fog_door) _ = try e.place(jitter.roll(kind, random, x, z));
            },
            3 => {
                e.arm(.ground);
                e.brush.level = random.intRangeAtMost(i8, -1, 2);
                try e.beginStroke();
                e.paint(x, z, false);
                try e.endStroke();
            },
            4 => {
                try e.beginGesture();
                e.dragSelection(random.float(f32) * 50 - 25, random.float(f32) * 6 - 3);
                try e.endGesture();
            },
            5 => try e.deleteSelection(),
            6 => _ = try e.undo(),
            else => _ = try e.redo(),
        }
        view.live.clearRetainingCapacity();
        if (e.ghost != null and round % 2 == 0) e.ghost = null else if (round % 5 == 0) e.ghost = .{ .kind = .pib, .x = x, .z = z };
        try view.frame(&e, &renderer, .{}, 0, area);
        if (round % 4 != 0) continue;
        const ground = e.groundNow();
        _ = try view.stageLayout(&e, ground, area, true);
        whole.loaded_layout.cuts = area.cuts().*;
        _ = try whole.loadEditorOn(&e.map, ground, .current);
        inline for (std.meta.fields(arena.Layout)) |field| {
            const a = &@field(whole.loaded_layout, field.name);
            const b = &@field(area.loaded_layout, field.name);
            if (comptime @typeInfo(field.type) == .@"struct" and @hasField(field.type, "buffer")) {
                try std.testing.expectEqual(a.len, b.len);
                for (a.constSlice(), b.constSlice()) |*one, *other| if (comptime std.mem.eql(u8, field.name, "ruins")) {
                    try std.testing.expectEqual(one.site, other.site);
                    try std.testing.expectEqual(one.seat, other.seat);
                } else try std.testing.expectEqual(one.*, other.*);
            } else if (field.type == @import("list.zig").Flags) try std.testing.expect(a.eql(b));
        }
        var fresh = View{};
        defer fresh.deinit();
        try fresh.collect(&e, .{}, area);
        inline for (actor_caps) |cap| {
            const a = actorList(&fresh, cap);
            const b = actorList(&view, cap);
            try std.testing.expectEqual(a.len, b.len);
            for (a.constSlice(), b.constSlice()) |*one, *other| try std.testing.expect(std.meta.eql(one.*, other.*));
        }
        const foes = @max(fresh.game.foes.len, view.game.foes.len);
        for (0..foes) |i| {
            const a = i < fresh.game.foes.len and fresh.game.foes[i].hp > 0;
            const b = i < view.game.foes.len and view.game.foes[i].hp > 0;
            try std.testing.expectEqual(a, b);
            if (a) try std.testing.expectEqual(fresh.game.foes[i].pos, view.game.foes[i].pos);
        }
    }
    try std.testing.expect(e.map.placements.items.len > 20);
}

test "a bake copies only the chunks an edit touched, however wide the map" {
    var plot = world.World{ .floor_w = 32, .floor_d = 32 };
    defer plot.deinit();
    for ([_][2]f32{ .{ -12, 3 }, .{ 8, -9 }, .{ 2, 5 } }) |at| _ = try plot.add(.{ .kind = .tree, .x = at[0], .z = at[1] });
    var copied: [3]usize = undefined;
    for ([_]f32{ 256, 512, 1024 }, &copied) |side, *bytes| {
        const area = try arena.testArena();
        defer area.destroy();
        var e = editor.Editor.init(null);
        defer e.deinit();
        e.reset(try @import("large_worlds.zig").surround(&plot, side, .filled), "");
        var renderer = testRenderer(try Chunks.generate(&e.map, .{}, area.cuts()));
        defer renderer.grove.deinit();
        var view = View{};
        defer view.deinit();
        try view.adopt(&e, &renderer, area);
        const id = try e.place(.{ .kind = .crate, .x = 5, .z = 5 });
        try view.startBake(&e, &renderer.grove, .{}, area);
        bytes.* = view.bake.?.next.source.copied;
        view.bake.?.wait();
        view.finishBake(&e, &renderer, area);
        try expectSourceOf(&e.map, &renderer);

        e.select(id, false);
        try e.beginGesture();
        e.dragSelection(-9, -40);
        try e.endGesture();
        try view.startBake(&e, &renderer.grove, .{}, area);
        view.dropBake();
        e.select(e.map.placements.items[0].id, false);
        try e.deleteSelection();
        _ = try e.undo();
        _ = try e.redo();
        try view.startBake(&e, &renderer.grove, .{}, area);
        view.bake.?.wait();
        view.finishBake(&e, &renderer, area);
        try std.testing.expect(renderer.grove.source.copied < 6 * bytes.*);
        try expectSourceOf(&e.map, &renderer);
        try view.startBake(&e, &renderer.grove, .{ .tree = .{ .seed_variation = 1 } }, area);
        try std.testing.expectEqual(0, view.bake.?.next.source.copied);
    }
    try std.testing.expect(copied[0] > 0);
    for (copied[1..]) |bytes| try std.testing.expectEqual(copied[0], bytes);
}

fn expectSourceOf(map: *const world.World, renderer: *const lighting.Renderer) !void {
    var whole = try Chunks.snapshot(map, .{}, &.{});
    defer whole.deinit();
    try std.testing.expectEqual(whole.source.count(), renderer.grove.source.count());
    try std.testing.expect(whole.source.occupied.eql(renderer.grove.source.occupied));
    for (map.placements.items) |*p| {
        const at = At.of(p.x, p.z);
        const expected = whole.source.picks(at);
        const held = renderer.grove.source.picks(at);
        try std.testing.expectEqual(expected.len, held.len);
        if (expected.len != 0 and expected[0].id == p.id) for (expected, held) |*a, *b| try std.testing.expectEqual(a.*, b.*);
    }
}

test "every chunk in view is drawn once, in full or as a stand-in, at any zoom and place" {
    const chunk_stream = @import("chunk_stream.zig");
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    const side = @import("terrain_grid.zig").max_floor;
    var map = world.World{ .floor_w = side, .floor_d = side };
    const every = chunk_stream.Area.ofFloor(map.halfX(), map.halfZ());
    for (0..every.count()) |i| {
        const at = every.chunk(i);
        _ = try map.add(.{ .kind = .tree, .x = (@as(f32, @floatFromInt(at.x)) + 0.5) * chunk_stream.chunk_size, .z = (@as(f32, @floatFromInt(at.z)) + 0.5) * chunk_stream.chunk_size });
    }
    e.reset(map, "");
    e.arm(.ground);
    e.brush.level = -1;
    e.brush.radius = 4;
    try e.beginStroke();
    for ([_][2]f32{ .{ 0, 0 }, .{ 140, 20 }, .{ -500, -500 } }) |at| e.paint(at[0], at[1], false);
    try e.endStroke();
    try e.pour(0, 0, .clear);
    try e.pour(140, 20, .murkwater);
    var renderer = testRenderer(try Chunks.generate(&e.map, .{}, area.cuts()));
    defer renderer.grove.deinit();
    defer renderer.water.deinit();
    defer @import("ground_art.zig").releaseGround();
    var view = View{};
    defer view.deinit();
    try view.adopt(&e, &renderer, area);
    const reach = side / 2;
    var drawn_apart = std.EnumArray(distant_chunks.Layer, usize).initFill(0);
    for ([_][2]f32{ .{ 0, 0 }, .{ 30, 5 }, .{ -reach, -reach }, .{ reach, -reach }, .{ -reach, reach }, .{ reach, reach } }) |at| {
        e.orbit.target = v(at[0], arena.floor_y, at[1]);
        e.orbit.dist = 20;
        while (true) {
            try view.frame(&e, &renderer, .{}, 0, area);
            const camera = e.orbit.camera();
            renderer.followView(camera, e.builtGround());
            _ = try @import("ground_art.zig").bakeGround(e.builtGround(), area.caves(), area.cuts(), renderer.stream.?, &renderer.upload_budget);
            try renderer.water.update(e.builtGround(), renderer.stream, &renderer.upload_budget);
            try renderer.grove.update(renderer.stream.?, e.builtGround(), &renderer.upload_budget);
            const aspect = render_target.windowAspect();
            const forward = camera.target.subtract(camera.position).normalize();
            const right = forward.crossProduct(camera.up).normalize();
            const up = right.crossProduct(forward);
            const Frame = struct {
                from: V,
                right: V,
                up: V,
                half: [2]f32,

                fn sees(f: @This(), spot: V) bool {
                    const off = spot.subtract(f.from);
                    return @abs(off.dotProduct(f.right)) < f.half[0] and @abs(off.dotProduct(f.up)) < f.half[1];
                }
            };
            const shot = Frame{ .from = camera.position, .right = right, .up = up, .half = .{ camera.fovy * aspect / 2, camera.fovy / 2 } };
            const floor = chunk_stream.Area.ofFloor(e.map.halfX(), e.map.halfZ());
            for (0..floor.count()) |i| {
                const chunk = floor.chunk(i);
                const stands = for (view.distant.shown.items) |shown| {
                    if (std.meta.eql(shown, chunk)) break true;
                } else false;
                var seen = false;
                for (0..9) |n| for (0..9) |m| {
                    const spot = v((@as(f32, @floatFromInt(chunk.x)) + @as(f32, @floatFromInt(n)) / 8) * chunk_stream.chunk_size, arena.floor_y, (@as(f32, @floatFromInt(chunk.z)) + @as(f32, @floatFromInt(m)) / 8) * chunk_stream.chunk_size);
                    if (shot.sees(spot)) seen = true;
                };
                if (!seen) continue;
                for (std.enums.values(distant_chunks.Layer)) |layer| if (!view.detailed.?.holds(layer, chunk)) {
                    const absent = layer == .scenery and for (e.map.placements.items) |p| {
                        if (std.meta.eql(At.of(p.x, p.z), chunk) and shot.sees(v(p.x, arena.floor_y, p.z))) break false;
                    } else true;
                    try std.testing.expect(stands or absent);
                    drawn_apart.getPtr(layer).* += 1;
                };
            }
            const before = e.orbit.dist;
            for (0..4) |_| e.orbit.zoom(-1, e.map.floor());
            if (e.orbit.dist == before) break;
        }
    }
    for (drawn_apart.values) |count| try std.testing.expect(count > 0);
}
