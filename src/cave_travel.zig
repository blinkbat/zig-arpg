const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const world_store = @import("world_store.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const sim = @import("game.zig");
const driver = @import("driver.zig");
const game_minecart = @import("game_minecart.zig");
const game_rest = @import("game_rest.zig");
const lighting = @import("lighting.zig");
const wardrobe = @import("wardrobe.zig");
const hud = @import("hud.zig");
const hud_play = @import("hud_play.zig");
const calc = @import("calc.zig");
const hero_action = @import("hero_action.zig");
const Routes = @import("arena_navigation.zig").Routes;
const Slots = @import("saved_slots.zig").Slots;
const cave_model = @import("cave.zig");
const progression = @import("progression.zig");
const interaction = @import("interaction.zig");
const rest_model = @import("rest.zig");

const V = rl.Vector3;
const v = V.init;
pub const allocator = std.heap.page_allocator;

const fade_seconds: f32 = 0.32;
const message_seconds: f32 = 3;

const Curtain = struct {
    phase: enum { open, closing, opening } = .open,
    progress: f32 = 0,

    pub fn step(c: *Curtain, dt: f32) bool {
        switch (c.phase) {
            .open => {},
            .closing => {
                if (c.progress == 1) {
                    c.phase = .opening;
                    return true;
                }
                c.progress = @min(1, c.progress + dt / fade_seconds);
            },
            .opening => {
                c.progress = @max(0, c.progress - dt / fade_seconds);
                if (c.progress == 0) c.phase = .open;
            },
        }
        return false;
    }
};

const Parked = struct {
    game: sim.Game,
    cuts: wardrobe.Cuts,
    start: V,
    progress: arena.LayoutProgress,
    foes_return: bool = false,

    fn renew(state: *Parked) void {
        state.progress.broken.clear();
        state.progress.kegs.clear();
        state.game.holdForScript();
        state.game.releaseFoes();
        state.foes_return = true;
    }

    fn destroy(state: *Parked) void {
        state.game.deinit();
        allocator.destroy(state);
    }
};

const Visit = struct {
    name: map_names.Name,
    map: *world.World,
    parked: ?*Parked = null,
    returns: Returns = .{},

    fn destroy(visit: *Visit) void {
        if (visit.parked) |state| state.destroy();
        visit.map.deinit();
        allocator.destroy(visit.map);
        allocator.destroy(visit);
    }
};

const DoorAnchor = struct {
    name: @import("map_script.zig").LocationName,
    kind: placement.Kind,
    x: f32,
    z: f32,
    seed: u64,

    fn capture(map_: *const world.World, id: u32) ?DoorAnchor {
        const p = map_.at(id) orelse return null;
        return .{
            .name = @import("map_script.zig").LocationName.holding(p.door_name),
            .kind = p.kind,
            .x = p.x,
            .z = p.z,
            .seed = p.seed,
        };
    }

    fn resolve(anchor: DoorAnchor, map_: *const world.World) ?u32 {
        if (map_.namedDoor(anchor.name.items())) |id| return id;
        for (map_.placements.items) |*p| {
            const same_kind = anchor.kind.withoutVines() == p.kind.withoutVines();
            if (same_kind and anchor.x == p.x and anchor.z == p.z and anchor.seed == p.seed) return p.id;
        }
        return null;
    }
};

const BackLink = struct {
    map: map_names.Name,
    door: u32,
    anchor: ?DoorAnchor = null,
};

pub const Returns = struct {
    const Route = struct { arrival: u32, source: BackLink, anchor: ?DoorAnchor = null };
    const Passage = union(enum) { door: Route, map_start: BackLink };
    const max_doors = arena.PlacementCap.limit(.caves);

    doors: Slots(?Route, max_doors, null) = .{},
    map_start: ?BackLink = null,

    fn routeAt(links: *const Returns, id: u32) ?Route {
        for (&links.doors.items) |entry| {
            const route = entry orelse break;
            if (route.arrival == id) return route;
        }
        return null;
    }

    fn passage(links: *const Returns, site: *const cave_model.Site) ?Passage {
        if (site.hasDestination()) return null;
        if (links.routeAt(site.id)) |route| return .{ .door = route };
        if (site.kind == .cave_exit) {
            if (links.map_start) |back| return .{ .map_start = back };
        }
        return null;
    }

    fn source(links: *const Returns, site: *const cave_model.Site) ?BackLink {
        return switch (links.passage(site) orelse return null) {
            .door => |route| route.source,
            .map_start => |back| back,
        };
    }

    fn remember(links: *Returns, arrival: ?u32, anchor: ?DoorAnchor, back: BackLink) void {
        const door = arrival orelse {
            links.map_start = back;
            return;
        };
        for (&links.doors.items) |*entry| {
            if (entry.*) |route| {
                if (route.arrival != door) continue;
            }
            entry.* = .{ .arrival = door, .source = back, .anchor = anchor };
            break;
        }
    }

    pub fn renameMap(links: *Returns, rename: *map_names.Rename) void {
        if (links.map_start) |*back| _ = rename.follow(&back.map);
        for (&links.doors.items) |*entry| {
            const route = if (entry.*) |*route| route else break;
            _ = rename.follow(&route.source.map);
        }
    }

    pub fn valid(links: *const Returns) bool {
        if (links.map_start) |back| if (!validBack(back)) return false;
        var ended = false;
        for (&links.doors.items) |entry| {
            if (entry) |route| {
                if (ended or route.arrival == placement.unplaced_id or !validBack(route.source)) return false;
            } else {
                ended = true;
            }
        }
        return true;
    }

    fn validBack(back: BackLink) bool {
        return back.door != placement.unplaced_id and (back.map.len == 0 or map_names.validName(back.map));
    }

    fn forCheckpoint(links: *const Returns, caves: []const cave_model.Cave) !Returns {
        var saved = Returns{};
        for (caves) |*cave| {
            switch (links.passage(&cave.at) orelse continue) {
                .door => |route| {
                    if (!map_names.validDestination(route.source.map.constSlice())) return error.UnnamedCheckpointReturnMap;
                    saved.remember(route.arrival, route.anchor, route.source);
                },
                .map_start => |back| {
                    if (!map_names.validDestination(back.map.constSlice())) return error.UnnamedCheckpointReturnMap;
                    saved.map_start = back;
                },
            }
        }
        return saved;
    }

    fn rebase(links: *const Returns, map_: *const world.World) Returns {
        var rebased = Returns{ .map_start = links.map_start };
        for (&links.doors.items) |entry| {
            const route = entry orelse break;
            const id = if (route.anchor) |anchor| anchor.resolve(map_) orelse continue else route.arrival;
            rebased.remember(id, route.anchor, route.source);
        }
        return rebased;
    }
};

pub const ReturnMap = struct {
    map: map_names.Name,
    links: Returns,

    pub fn valid(entry: *const ReturnMap) bool {
        return map_names.validName(entry.map) and entry.links.valid();
    }

    pub fn find(entries: []const ReturnMap, name_: []const u8) ?*const Returns {
        for (entries) |*entry| if (map_files.sameName(entry.map.constSlice(), name_)) return &entry.links;
        return null;
    }
};

pub const Travel = struct {
    const Arrival = union(enum) { passage: ?u32, crystal, seat: V };

    curtain: Curtain = .{},
    visits: std.ArrayListUnmanaged(*Visit) = .{},
    current: ?*Visit = null,
    root_game: ?*Parked = null,
    route_cache: ?struct { owner: *Parked, routes: Routes } = null,
    root_returns: Returns = .{},
    pending_returns: []const ReturnMap = &.{},
    pending_maps: @import("save_slots.zig").OtherMaps = .{},
    last_crystal: ?struct { visit: ?*Visit } = null,
    message_left: f32 = 0,

    pub fn deinit(t: *Travel) void {
        if (t.route_cache) |*cache| cache.routes.deinit();
        for (t.visits.items) |visit| visit.destroy();
        t.visits.deinit(allocator);
        if (t.root_game) |state| state.destroy();
        allocator.free(t.pending_returns);
        t.pending_maps.deinit();
        t.* = .{};
    }

    pub fn map(t: *const Travel, root: *const world.World) *const world.World {
        return mapOf(t.current, root);
    }

    fn mapOf(visit: ?*Visit, root: *const world.World) *const world.World {
        return if (visit) |place| place.map else root;
    }

    pub fn name(t: *const Travel, root: []const u8) []const u8 {
        return if (t.current) |here| here.name.constSlice() else root;
    }

    pub fn returnLinks(t: *const Travel) Returns {
        return if (t.current) |here| here.returns else t.root_returns;
    }

    pub fn checkpointLinks(t: *const Travel, caves: []const cave_model.Cave) !Returns {
        return t.returnLinks().forCheckpoint(caves);
    }

    pub fn checkpointReturnMaps(t: *const Travel, root_name: []const u8, current: *const Returns) ![]ReturnMap {
        var maps: std.ArrayList(ReturnMap) = .init(allocator);
        errdefer maps.deinit();
        try t.addReturnSources(root_name, current, &maps);
        var next: usize = 0;
        while (next < maps.items.len) : (next += 1) {
            const links = maps.items[next].links;
            try t.addReturnSources(root_name, &links, &maps);
        }
        return maps.toOwnedSlice();
    }

    fn addReturnSources(t: *const Travel, root_name: []const u8, links: *const Returns, maps: *std.ArrayList(ReturnMap)) !void {
        if (links.map_start) |back| try t.addReturnMap(root_name, back.map, maps);
        for (&links.doors.items) |entry| {
            const route = entry orelse break;
            try t.addReturnMap(root_name, route.source.map, maps);
        }
    }

    fn addReturnMap(t: *const Travel, root_name: []const u8, name_: map_names.Name, maps: *std.ArrayList(ReturnMap)) !void {
        const key = name_.constSlice();
        if (map_files.sameName(key, t.name(root_name)) or ReturnMap.find(maps.items, key) != null) return;
        const links = if (map_files.sameName(key, root_name)) root: {
            const parked = t.root_game orelse return;
            break :root try t.root_returns.forCheckpoint(parked.game.caves.constSlice());
        } else if (t.find(key)) |visit| visited: {
            const parked = visit.parked orelse return;
            break :visited try visit.returns.forCheckpoint(parked.game.caves.constSlice());
        } else (ReturnMap.find(t.pending_returns, key) orelse return).*;
        if (links.map_start == null and links.doors.items[0] == null) return;
        try maps.append(.{ .map = name_, .links = links });
    }

    pub fn restoreReturnMaps(t: *Travel, maps: *[]ReturnMap) void {
        allocator.free(t.pending_returns);
        t.pending_returns = maps.*;
        maps.* = &.{};
    }

    pub fn restoreReturns(t: *Travel, g: *sim.Game, links: *const Returns, map_: *const world.World) void {
        t.root_returns = links.rebase(map_);
        showReturns(g, &t.root_returns);
    }

    fn showReturns(g: *sim.Game, links: *const Returns) void {
        for (g.caves.slice()) |*c| c.returnable = links.source(&c.at) != null;
    }

    pub fn busy(t: *const Travel) bool {
        return t.curtain.phase != .open;
    }

    pub fn begin(t: *Travel, g: *const sim.Game) void {
        if (g.cave_request == null and !g.echoing and !g.readyToRise()) return;
        t.message_left = 0;
        t.curtain = .{ .phase = .closing };
    }

    pub fn rememberCrystal(t: *Travel) void {
        t.last_crystal = .{ .visit = t.current };
    }

    pub fn run(t: *Travel, d: *driver.Driver, g: *sim.Game, phase: *f32, dt: f32, input: hero_action.Input, advance_clock: bool, root: *const world.World, area: *arena.Arena) enum { none, renewed } {
        const accepting_input = g.resting == null;
        const was_renewed = if (g.resting) |rest| rest.renewed else false;
        d.run(g, phase, dt, if (accepting_input) input else .{}, advance_clock and accepting_input, t.map(root), area);
        const renewed = !was_renewed and g.resting != null and g.resting.?.renewed;
        if (renewed) t.renewParked();
        t.afterFrame(g);
        return if (renewed) .renewed else .none;
    }

    fn renewParked(t: *Travel) void {
        if (t.route_cache) |*cache| {
            if (cache.owner.progress.broken.len != 0 or cache.owner.progress.kegs.len != 0) {
                cache.routes.deinit();
                t.route_cache = null;
            }
        }
        if (t.root_game) |saved| saved.renew();
        for (t.visits.items) |visit| if (visit.parked) |saved| saved.renew();
    }

    pub fn runSeated(t: *Travel, d: *driver.Driver, g: *sim.Game, phase: f32, dt: f32, root: *const world.World, area: *arena.Arena) void {
        if (g.tutorialPauses()) d.pause(g) else d.runAtPhase(g, phase, dt, .{}, t.map(root), area);
        t.afterFrame(g);
    }

    fn afterFrame(t: *Travel, g: *const sim.Game) void {
        if (g.resting != null and g.state == .playing) t.rememberCrystal();
        t.begin(g);
    }

    pub fn step(t: *Travel, g: *sim.Game, dt: f32, phase: f32, root: *const world.World, root_name: []const u8, store: world_store.Store, renderer: ?*lighting.Renderer, area: *arena.Arena) bool {
        t.message_left = @max(0, t.message_left - dt);
        const blocked = t.busy();
        if (!t.curtain.step(dt)) return blocked;
        if (g.cave_request) |index| {
            g.cave_request = null;
            t.cross(g, g.caves.constSlice()[index].at, phase, root, root_name, store, renderer, area) catch |err| {
                t.reportFailure("cave travel", err, fade_seconds);
            };
        } else if (g.echoing) {
            g.echoing = false;
            t.echo(g, phase, root, renderer, area) catch |err| {
                t.reportFailure("crystal echo", err, fade_seconds);
            };
        } else t.rise(g, phase, root, renderer, area);
        return true;
    }

    pub fn reportFailure(t: *Travel, what: []const u8, err: anyerror, delay: f32) void {
        t.message_left = message_seconds + delay;
        std.log.warn("{s} failed ({s})", .{ what, @errorName(err) });
    }

    pub fn rise(t: *Travel, g: *sim.Game, phase: f32, root: *const world.World, renderer: ?*lighting.Renderer, area: *arena.Arena) void {
        t.renewParked();
        if (renderer) |r| r.tracks.reset();
        if (t.last_crystal) |crystal| {
            if (crystal.visit != t.current) {
                g.rise(area);
                _ = t.swapMap(g, crystal.visit, root, .crystal, renderer, area) catch |err| {
                    std.log.warn("crystal travel failed ({s})", .{@errorName(err)});
                    driver.prime(g, phase, area);
                    return;
                };
                t.current = crystal.visit;
            }
        }
        driver.rise(g, phase, area);
    }

    fn echo(t: *Travel, g: *sim.Game, phase: f32, root: *const world.World, renderer: ?*lighting.Renderer, area: *arena.Arena) !void {
        const crystal = t.last_crystal orelse return error.NoCrystal;
        if (crystal.visit != t.current) {
            _ = try t.swapMap(g, crystal.visit, root, .crystal, renderer, area);
            t.current = crystal.visit;
            showReturns(g, t.returnsOf(t.current));
        } else game_minecart.abandon(g);
        if (renderer) |r| r.tracks.hero = .{};
        const spot = (if (g.respawn) |saved| saved.clear(area) else null) orelse rest_model.Respawn.start(area);
        @import("game_hero.zig").spend(&g.traveler, .crystal_echo, 1);
        arrive(g, spot.pos, spot.face, area);
        driver.prime(g, phase, area);
        driver.startScript(g, t.map(root), area);
    }

    fn find(t: *const Travel, name_: []const u8) ?*Visit {
        for (t.visits.items) |visit| if (map_files.sameName(visit.name.constSlice(), name_)) return visit;
        return null;
    }

    const Found = struct { next: ?*Visit, created: ?*Visit = null };

    // The visit for `name_`, null for the root map; a newly loaded one is the caller's to append or destroy.
    fn visitFor(t: *Travel, name_: []const u8, root_name: []const u8, store: world_store.Store) !Found {
        if (map_files.sameName(name_, root_name)) return .{ .next = null };
        if (t.find(name_)) |visit| return .{ .next = visit };
        try t.visits.ensureUnusedCapacity(allocator, 1);
        const visit = try allocator.create(Visit);
        errdefer allocator.destroy(visit);
        const target = try allocator.create(world.World);
        errdefer allocator.destroy(target);
        target.* = try store.load(name_);
        visit.* = .{ .name = map_names.boundedName(name_), .map = target };
        if (ReturnMap.find(t.pending_returns, name_)) |links| visit.returns = links.rebase(target);
        return .{ .next = visit, .created = visit };
    }

    pub fn warp(t: *Travel, g: *sim.Game, destination: []const u8, crystal: V, phase: f32, root: *const world.World, root_name: []const u8, store: world_store.Store, renderer: ?*lighting.Renderer, area: *arena.Arena) !void {
        if (g.state != .playing) return error.TravelerUnavailable;
        const found = try t.visitFor(destination, root_name, store);
        errdefer if (found.created) |visit| visit.destroy();
        const seat = crystalSeat(crystal);
        const landing = if (found.next == t.current)
            area.playtestStartNear(seat) orelse return error.BlockedStart
        else arrived: {
            const arrival = try t.swapMap(g, found.next, root, .{ .seat = seat }, renderer, area);
            showReturns(g, t.returnsOf(found.next));
            if (found.created) |visit| t.visits.appendAssumeCapacity(visit);
            t.current = found.next;
            break :arrived arrival.landing.?;
        };
        g.resting = null;
        if (renderer) |r| r.tracks.hero = .{};
        arrive(g, landing, calc.dirXZ(landing, crystal), area);
        driver.prime(g, phase, area);
        driver.startScript(g, t.map(root), area);
    }

    fn cross(t: *Travel, g: *sim.Game, at: cave_model.Site, phase: f32, root: *const world.World, root_name: []const u8, store: world_store.Store, renderer: ?*lighting.Renderer, area: *arena.Arena) !void {
        const here = t.current;
        const from = t.returnsOf(here);
        const back = from.source(&at);
        // `at` can alias `g.caves`, which the map swap overwrites.
        const entrance = BackLink{
            .map = map_names.boundedName(t.name(root_name)),
            .door = at.id,
            .anchor = DoorAnchor.capture(t.map(root), at.id),
        };
        var created: ?*Visit = null;
        errdefer if (created) |visit| visit.destroy();
        const next = take: {
            const destination = if (back) |*link| link.map.constSlice() else direct: {
                if (!at.travels(false)) return error.NoDestination;
                if (at.destination.len == 0 and at.target_door.len != 0) break :take here;
                break :direct if (at.destination.len != 0) at.destination.constSlice() else map_bundle.default_cave;
            };
            const found = try t.visitFor(destination, root_name, store);
            created = found.created;
            break :take found.next;
        };
        const next_map = mapOf(next, root);
        const door_id: ?u32 = if (back) |link|
            (if (link.anchor) |anchor| anchor.resolve(next_map) orelse return error.MissingDoor else link.door)
        else if (at.target_door.len != 0)
            next_map.namedDoor(at.target_door.constSlice()) orelse return error.MissingDoor
        else
            null;
        const local_start = if (next == here and door_id == null)
            area.playtestStart(area.groundMap().startPosition(next_map.start)) orelse return error.BlockedStart
        else
            null;
        const door = if (next == here) local: {
            if (door_id == at.id) return error.SameDoor;
            break :local if (door_id) |id| try area.arrivalDoor(id) else null;
        } else (try t.swapMap(g, next, root, .{ .passage = door_id }, renderer, area)).door;
        if (renderer) |r| r.tracks.hero = .{};
        if (door) |site| {
            arrive(g, site.landing(), site.into.scale(-1), area);
        } else {
            arrive(g, local_start orelse area.heroStart(), arena.facingOf(area.heroStartYaw()), area);
        }
        const links = t.returnsOf(next);
        if (entrance.door != placement.unplaced_id) links.remember(door_id, if (door_id) |id| DoorAnchor.capture(next_map, id) else null, entrance);
        showReturns(g, links);
        driver.prime(g, phase, area);
        driver.startScript(g, next_map, area);
        if (created) |visit| t.visits.appendAssumeCapacity(visit);
        t.current = next;
    }

    fn arrive(g: *sim.Game, pos: V, face: V, area: *arena.Arena) void {
        g.sealed_boss = null;
        area.resetFogDoors(false);
        g.holdForScript();
        g.standAt(pos, face, false);
        g.climb = null;
        g.crossing = null;
        g.hook = null;
        g.fog_grace = 0;
        g.fall = 0;
    }

    fn returnsOf(t: *Travel, visit: ?*Visit) *Returns {
        return if (visit) |place| &place.returns else &t.root_returns;
    }

    fn parkedSlot(t: *Travel, visit: ?*Visit) *?*Parked {
        return if (visit) |place| &place.parked else &t.root_game;
    }

    fn swapMap(t: *Travel, g: *sim.Game, next: ?*Visit, root: *const world.World, arrival: Arrival, renderer: ?*lighting.Renderer, area: *arena.Arena) !arena.Arena.PlayableArrival {
        const source_slot = t.parkedSlot(t.current);
        const next_slot = t.parkedSlot(next);
        std.debug.assert(source_slot.* == null);
        const state = try allocator.create(Parked);
        errdefer allocator.destroy(state);
        const next_state = next_slot.*;
        const foes_return = if (next_state) |saved| saved.foes_return else false;
        const next_map = mapOf(next, root);
        const checkpoint = if (next_state == null and next != null) t.pending_maps.find(next.?.name.constSlice()) else null;
        const restored = if (checkpoint) |saved| try saved.layoutProgress(next_map) else null;
        const cuts = area.cuts().*;
        const start = area.heroStart();
        const progress = area.layoutProgress();
        const crystal = if (arrival == .crystal and next_state != null) next_state.?.game.respawn else null;
        const to_hero_start = arrival == .passage and arrival.passage == null;
        const returning = if (t.route_cache) |*cache| if (cache.owner == next_state) &cache.routes else null else null;
        var departing: ?Routes = null;
        const landing = try lighting.Renderer.loadPlayableMap(renderer, next_map, .{
            .target = if (!to_hero_start and next_state != null) next_state.?.start else null,
            .fallback_target = if (crystal) |saved| saved.pos else null,
            .landing = if (arrival == .seat) arrival.seat else null,
            .retained = if (next_state) |saved| &saved.cuts else null,
            .door = if (arrival == .passage) arrival.passage else null,
            .progress = if (next_state) |saved| &saved.progress else if (restored) |*layout| layout else null,
            .routes = .{ .returning = returning, .departing = &departing },
        }, area);
        state.* = .{ .game = g.*, .cuts = cuts, .start = start, .progress = progress };
        if (arrival == .seat) state.game.resting = null;
        if (t.route_cache) |*cache| cache.routes.deinit();
        t.route_cache = if (departing) |routes| .{ .owner = state, .routes = routes } else null;
        g.disown();
        state.game.script.title = null;
        source_slot.* = state;
        if (next_state) |saved| {
            g.* = saved.game;
            next_slot.* = null;
            allocator.destroy(saved);
        } else if (checkpoint) |saved| {
            saved.enter(g, next_map, area);
            t.pending_maps.forget(saved);
        } else g.reset(area);
        g.takeTraveler(&state.game);
        game_minecart.abandon(&state.game);
        state.game.traveler.bud = null;
        state.game.fading_bud = null;
        g.map_name = if (next) |visit| visit.name else null;
        if (foes_return) game_rest.returnFoes(g, area) else g.seatBud(area);
        hud_play.resetTransitions();
        return landing;
    }

    pub fn draw(t: *const Travel, font: rl.Font) void {
        if (t.message_left > 0) {
            const opacity = calc.ease(t.message_left, 0, 0.25) * calc.ease(message_seconds - t.message_left, 0, 0.25);
            hud.drawNotice(font, "The passage is unavailable", 0.72, 26, 1, rl.Color.ray_white.fade(opacity));
        }
        hud.windowCurtain(calc.ease(t.curtain.progress, 0, 1));
    }
};

fn crystalSeat(crystal: V) V {
    return v(crystal.x, crystal.y, crystal.z + @import("crystal.zig").seat_gap);
}

test "cave travel swaps at full black and opens over subsequent frames" {
    var curtain = Curtain{ .phase = .closing };
    try std.testing.expect(!curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(@as(f32, 0.5), calc.ease(curtain.progress, 0, 1));
    try std.testing.expect(!curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(@as(f32, 1), curtain.progress);
    try std.testing.expect(curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(@as(f32, 1), curtain.progress);
    try std.testing.expect(!curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(@as(f32, 0.5), calc.ease(curtain.progress, 0, 1));
    try std.testing.expect(!curtain.step(fade_seconds / 2));
    try std.testing.expectEqual(.open, curtain.phase);
}

pub const automatic_return_fixture = map_bundle.fixtureName("automatic_return");

pub fn saveAutomaticReturnFixture(store: *const world_store.Store) !void {
    var cave = world.World{ .floor_w = 25, .floor_d = 18, .climate = .cave, .start = .{ .x = 0, .z = -3.75 } };
    defer cave.deinit();
    arena.terrain.paint(&cave, -4, 4, -8, -5, 1);
    _ = try cave.add(.{ .kind = .cave_exit, .x = 0, .z = -4.75, .yaw = 180, .seed = 6817 });
    try store.save(&cave, automatic_return_fixture);
}

const doorOf = @import("game_fixture.zig").doorOf;
const caveIndex = @import("game_fixture.zig").caveIndex;

fn fixtureSite(g: *const sim.Game, map: *const world.World, kind: placement.Kind) !cave_model.Site {
    const id = try doorOf(map, kind);
    return g.caves.constSlice()[try caveIndex(g, id)].at;
}

fn automaticReturnRoot(store: *const world_store.Store, area: *arena.Arena) !world.World {
    try saveAutomaticReturnFixture(store);
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    errdefer root.deinit();
    root.get(try doorOf(&root, .vine_cave)).?.destination = map_names.boundedName(automatic_return_fixture);
    try area.loadPlayable(&root, null);
    return root;
}

test "a resumed cave finds its unnamed return entrance after reordering and a vine edit" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    var root = try automaticReturnRoot(&store, area);
    defer root.deinit();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    var travel = Travel{};
    defer travel.deinit();
    const entrance = try fixtureSite(&g, &root, .vine_cave);
    try travel.cross(&g, entrance, 0, &root, map_bundle.cave_fixture, store, null, area);
    const links = travel.returnLinks();
    travel.deinit();
    const other = root.get(try doorOf(&root, .cave)).?;
    const edited = root.get(entrance.id).?;
    try std.testing.expectEqual(@as(usize, 0), entrance.door_name.len);
    edited.kind = .cave;
    std.mem.swap(placement.Placement, other, edited);
    try store.save(&root, map_bundle.cave_fixture);
    var cave = try store.load(automatic_return_fixture);
    defer cave.deinit();
    try area.loadPlayable(&cave, null);
    g.deinit();
    g = driver.freshGame(0, area);
    travel.restoreReturns(&g, &links, &cave);
    try std.testing.expectEqual(@as(usize, 1), g.caves.len);
    try std.testing.expect(g.caves.constSlice()[0].returnable);
    try travel.cross(&g, g.caves.constSlice()[0].at, 0, &cave, automatic_return_fixture, store, null, area);
    try std.testing.expectEqualStrings(map_bundle.cave_fixture, travel.name(automatic_return_fixture));
    try std.testing.expectEqual(entrance.landing(), g.pos);
}

test "a cave entered through its fade returns to the door the hero used" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    var root = try automaticReturnRoot(&store, area);
    defer root.deinit();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    var travel = Travel{};
    defer travel.deinit();
    const vine = try @import("game_fixture.zig").vineIndex(&g, &root);
    const entrance = g.caves.constSlice()[vine].at;
    for ([_]usize{ vine, 0 }, [_][]const u8{ automatic_return_fixture, map_bundle.cave_fixture }) |door, destination| {
        @import("game_fixture.zig").crossCave(&travel, &g, door, 0, &root, map_bundle.cave_fixture, store, area);
        try std.testing.expectEqualStrings(destination, travel.name(map_bundle.cave_fixture));
    }
    try std.testing.expectEqual(entrance.landing(), g.pos);
}

test "returning preserves the source entrance and revisiting preserves the cave" {
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    _ = try root.add(.{ .kind = .pib, .x = 6, .z = 4 });
    _ = try root.add(.{ .kind = .pier, .x = 5, .z = 4, .shape = .{ .w = 0.6, .d = 0.6, .top = 2 } });
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    var travel = Travel{};
    defer travel.deinit();
    const root_name = map_bundle.cave_fixture;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    try saveAutomaticReturnFixture(&store);
    const vine = try @import("game_fixture.zig").vineIndex(&g, &root);
    g.caves.slice()[vine].hp = 0;
    var character = progression.Character{ .fragments = 30, .memorized = .firebolt, .belt = .starting };
    character.tree.unspent = 1;
    try std.testing.expect(character.tree.allocate(.intelligence));
    character.loadout.put(.right, 0, .wand);
    g.restoreCharacter(character);
    g.traveler.stamina = 1;
    g.traveler.rest = 0.25;
    g.traveler.ailments.bleed.remaining = 2;
    g.traveler.ailments.spurt = 0.25;
    g.traveler.sprint_exhausted = true;
    g.compact_body = true;
    g.script.title = .{ .text = try @import("map_script.zig").Label.fromSlice("Surface"), .age = 2 };
    const entrance = g.caves.constSlice()[vine].at;
    var outbound = entrance;
    outbound.destination = map_names.boundedName(automatic_return_fixture);
    const entered_from = entrance.landing();
    const surface_fog = g.vision.pixels.ptr;
    const surface_routes = area.navigation.routes.points;
    try std.testing.expect(surface_routes.len > 0);

    try travel.cross(&g, outbound, 0, &root, root_name, store, null, area);
    try std.testing.expectEqual(@as(usize, 1), g.caves.len);
    try std.testing.expect(area.underground() and g.caves.constSlice()[0].returnable);
    try std.testing.expect(g.script.title == null);
    try std.testing.expect(travel.current.?.parked == null);
    try std.testing.expect(travel.root_game.?.game.vision.pixels.ptr == surface_fog);
    try std.testing.expect(travel.route_cache.?.routes.points.ptr == surface_routes.ptr);
    const cave_fog = g.vision.pixels.ptr;
    const explored_at = g.pos;
    const explored = g.vision.pixelAt(explored_at).r;
    try std.testing.expect(explored > 0);
    try std.testing.expectEqual(@as(usize, 410 * 354), g.vision.pixels.len);
    try std.testing.expectEqual(area.heroStart(), g.pos);
    try std.testing.expectEqual(@as(u16, 30), g.traveler.fragments);
    try std.testing.expectEqualDeep(character, g.character());
    try std.testing.expect(g.traveler.stamina == 1 and g.traveler.rest == 0.25 and g.traveler.sprint_exhausted and !g.compact_body);
    try std.testing.expect(g.traveler.ailments.bleed.remaining == 2 and g.traveler.ailments.spurt == 0.25);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?usize, 0), g.cave_request);
    const leave = g.caves.constSlice()[0].at;
    g.cave_request = null;
    g.time = 7;
    g.traveler.fragments += 5;
    g.traveler.loadout.put(.right, 0, .staff);
    g.traveler.rest = 0;
    g.traveler.sprint_exhausted = false;

    try travel.cross(&g, leave, 0, &root, root_name, store, null, area);
    try std.testing.expect(!area.underground() and g.caves.constSlice()[vine].returnable);
    try std.testing.expect(g.script.title == null);
    try std.testing.expect(travel.root_game == null);
    try std.testing.expect(g.vision.pixels.ptr == surface_fog);
    try std.testing.expect(area.navigation.routes.points.ptr == surface_routes.ptr);
    try std.testing.expectEqual(entered_from, g.pos);
    try std.testing.expect(g.traveler.rest == 0 and !g.traveler.sprint_exhausted and !g.compact_body);
    try std.testing.expectEqual(@as(u16, 35), g.traveler.fragments);
    try std.testing.expectEqual(hero_action.Weapon.staff, g.weapon());
    try std.testing.expect(g.traveler.passives.has(.intelligence) and g.traveler.memorized == .firebolt);
    try std.testing.expectEqual(@as(u8, 0), g.caves.constSlice()[vine].hp);

    var missing = entrance;
    missing.destination = map_names.boundedName("test_missing_cave_destination");
    try std.testing.expectError(error.FileNotFound, travel.cross(&g, missing, 0, &root, root_name, store, null, area));
    try std.testing.expectEqual(entered_from, g.pos);
    try std.testing.expect(travel.current == null and !area.underground());

    try std.testing.expectEqual(1, hud_play.transitions.foeMeters(1)[0].chip.update(&g, 1, 100));
    try travel.cross(&g, entrance, 0, &root, root_name, store, null, area);
    try std.testing.expectEqual(@as(f32, 7), g.time);
    try std.testing.expectEqual(0.5, hud_play.transitions.foeMeters(1)[0].chip.update(&g, 0.5, 100));
    try std.testing.expect(g.vision.pixels.ptr == cave_fog);
    try std.testing.expectEqual(explored, g.vision.pixelAt(explored_at).r);
    try std.testing.expectEqual(@as(usize, 1), travel.visits.items.len);
    try std.testing.expect(travel.current.?.parked == null);

    const parked_root = travel.root_game.?;
    const route = &travel.current.?.returns.doors.items[0].?;
    try std.testing.expectEqual(leave.id, route.arrival);
    const back = &route.source;
    const source_anchor = back.anchor;
    const source_door = back.door;
    back.anchor = null;
    back.door = std.math.maxInt(u32);
    try std.testing.expectError(error.MissingDoor, travel.cross(&g, leave, 0, &root, root_name, store, null, area));
    try std.testing.expect(travel.root_game == parked_root and travel.current.?.parked == null and area.underground());
    try std.testing.expect(travel.route_cache.?.routes.points.ptr == surface_routes.ptr);
    back.door = source_door;
    back.anchor = source_anchor;
    try travel.cross(&g, leave, 0, &root, root_name, store, null, area);
    try std.testing.expect(travel.root_game == null and g.caves.constSlice()[vine].hp == 0);
}

test "crystal renewal is reported once across catch-up frames" {
    var root = world.World{};
    defer root.deinit();
    try @import("game_fixture.zig").crystalTestWorld(&root);
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var phase: f32 = 0;
    var g = driver.freshGame(phase, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    var travel = Travel{};
    defer travel.deinit();
    var d = driver.Driver{};
    try std.testing.expectEqual(.none, travel.run(&d, &g, &phase, driver.frame_dt, .{ .interact = true }, false, &root, area));
    try std.testing.expect(g.resting != null);
    g.resting.?.age = @import("rest.zig").renew_time - driver.max_frame_dt / 2;
    try std.testing.expectEqual(.renewed, travel.run(&d, &g, &phase, driver.max_frame_dt, .{}, false, &root, area));
    try std.testing.expectEqual(.none, travel.run(&d, &g, &phase, driver.max_frame_dt, .{}, false, &root, area));
}

test "the death fade returns to a clear crystal even when a cave-in blocks the old start" {
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    root.start.x = root.floor().hx - arena.actor_radius - 0.15;
    root.start.z = 6.2;
    _ = try root.add(.{ .kind = .crystal, .x = 0, .z = 4 });
    const trigger = v(5, 0, 5);
    const location = map_names.boundedName("collapse");
    _ = try root.add(.{ .kind = .location, .x = trigger.x, .z = trigger.z, .shape = .{ .w = 2, .d = 2 }, .location_name = location });
    _ = try root.add(.{ .kind = .boulder, .x = root.start.x - 0.35, .z = root.start.z, .location_name = location });
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var phase: f32 = 0;
    var g = driver.freshGame(phase, area);
    defer g.deinit();
    const old_start = g.pos;
    g.pos = v(0, 0, root.start.z);
    var travel = Travel{};
    defer travel.deinit();
    var stepper = driver.Driver{};
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    _ = travel.run(&stepper, &g, &phase, driver.frame_dt, .{ .interact = true }, false, &root, area);
    const seat = g.respawn orelse return error.MissingRespawn;
    try std.testing.expect(!g.resting.?.renewed);
    g.resting = null;
    try std.testing.expect(area.advanceBoulders(trigger, arena.DropBoulder.fall_time).isSet(0));
    try std.testing.expect(area.playtestStart(old_start) == null);

    const entrance = try fixtureSite(&g, &root, .cave);
    try travel.cross(&g, entrance, phase, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expect(area.underground() and g.respawn == null);
    g.traveler.hp = 0;
    g.traveler.fragments = 25;
    g.update(.{}, area);
    const bud = g.localBud() orelse return error.MissingCrystallineBud;
    while (g.fallProgress() < 1) _ = travel.run(&stepper, &g, &phase, driver.frame_dt, .{}, false, &root, area);
    try std.testing.expect(!travel.busy());
    for (0..60) |_| {
        _ = travel.run(&stepper, &g, &phase, driver.frame_dt, .{}, false, &root, area);
        if (travel.busy()) break;
    }
    try std.testing.expect(travel.busy() and g.state == .dead);
    for (0..2) |_| _ = travel.step(&g, fade_seconds, phase, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expect(g.state == .playing and travel.current == null and !area.underground());
    try std.testing.expectEqual(seat.pos, g.pos);
    try std.testing.expectEqual(seat.face, g.face);
    try std.testing.expectEqual(@as(u32, 0), g.traveler.fragments);
    try std.testing.expectEqual(@as(f32, 0), g.fallProgress());
    try std.testing.expect(g.localBud() == null and g.traveler.bud != null);
    try travel.cross(&g, entrance, phase, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqual(bud.pos, g.localBud().?.pos);
    g.pos = bud.pos;
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 25), g.traveler.fragments);
    try std.testing.expect(g.traveler.bud == null);

    g.traveler.hp = 0;
    g.update(.{}, area);
    try std.testing.expectEqual(@as(u16, 25), g.localBud().?.fragments);
    travel.rise(&g, phase, &root, null, area);
    g.traveler.hp = 0;
    g.update(.{}, area);
    try std.testing.expect(g.traveler.bud == null);
    travel.rise(&g, phase, &root, null, area);
    try travel.cross(&g, entrance, phase, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expect(g.traveler.bud == null and g.localBud() == null);
}

test "rocks cracked and broken in a fight stay that way on a parked map" {
    var map = world.World{};
    defer map.deinit();
    for ([_]f32{ -4, 4 }, [_]u8{ 1, 2 }) |x, brittle| _ = try map.add(.{ .kind = .boulder, .x = x, .z = 0, .brittle = brittle });
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    try std.testing.expectEqual(.broke, area.crackBoulder(0));
    try std.testing.expectEqual(.cracked, area.crackBoulder(1));
    _ = area.advanceBoulders(null, 2);
    const progress = area.layoutProgress();
    try area.loadPlayable(&map, null);
    try std.testing.expectEqual(@as(usize, 2), area.landedBoulderBlocks().len);
    _ = try lighting.Renderer.loadPlayableMap(null, &map, .{ .progress = &progress }, area);
    const rocks = area.dropBoulders();
    try std.testing.expect(rocks[0].broken() and rocks[0].presence == 0);
    try std.testing.expect(rocks[1].cracks == 1 and rocks[1].stands() and rocks[1].presence == 1);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
}

test "resting or dying returns foes on a parked map and leaves its boulders alone" {
    const away_map = map_bundle.fixtureName("parked_foes");
    const collapse = map_names.boundedName("collapse");
    const Reset = enum { none, rest, death };
    for (std.enums.values(Reset)) |reset| {
        var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
        defer root.deinit();
        _ = try root.add(.{ .kind = .crystal, .x = 0, .z = 4 });
        root.get(try doorOf(&root, .vine_cave)).?.destination = map_names.boundedName(away_map);
        var away = world.World{ .floor_w = 25, .floor_d = 18, .climate = .cave, .start = .{ .x = 0, .z = -3.75 } };
        defer away.deinit();
        arena.terrain.paint(&away, -4, 4, -8, -5, 1);
        _ = try away.add(.{ .kind = .cave_exit, .x = 0, .z = -4.75, .yaw = 180 });
        _ = try away.add(.{ .kind = .pib, .x = 8, .z = 5 });
        const trigger = try away.add(.{ .kind = .location, .x = -8, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = collapse });
        _ = try away.add(.{ .kind = .boulder, .x = -8, .z = 5, .location_name = collapse });
        _ = try away.add(.{ .kind = .boulder, .x = 3, .z = 6, .brittle = 1 });
        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        const store = world_store.Store{ .root = tmp.dir };
        try store.save(&away, away_map);
        const area = try arena.Arena.playable(&root, null);
        defer area.destroy();
        var phase: f32 = 0;
        var g = driver.freshGame(phase, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        var travel = Travel{};
        defer travel.deinit();
        const entrance = try fixtureSite(&g, &root, .vine_cave);
        try travel.cross(&g, entrance, phase, &root, map_bundle.cave_fixture, store, null, area);

        const post = g.foes[0].pos;
        g.foes[0].hp = 0;
        g.foes[0].pos = v(-3, post.y, 3);
        g.items.add(.{ .pos = post, .born = g.time, .dropped = true });
        try std.testing.expect(area.startBoulders(trigger));
        for (area.dropBoulders(), 0..) |*boulder, i| if (boulder.trigger_id != trigger) {
            try std.testing.expectEqual(.broke, area.crackBoulder(i));
        };
        _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
        const boulders = area.layoutProgress().boulders;
        try std.testing.expectEqual(@as(usize, 2), boulders.len);

        const leave = try fixtureSite(&g, travel.map(&root), .cave_exit);
        try travel.cross(&g, leave, phase, &root, map_bundle.cave_fixture, store, null, area);
        switch (reset) {
            .none => {},
            .rest => {
                g.pos = v(0, 0, 4 + @import("crystal.zig").seat_gap);
                var d = driver.Driver{};
                _ = travel.run(&d, &g, &phase, driver.frame_dt, .{ .interact = true }, false, &root, area);
                g.resting.?.age = rest_model.renew_time;
                try std.testing.expectEqual(.renewed, travel.run(&d, &g, &phase, driver.frame_dt, .{}, false, &root, area));
                g.resting = null;
            },
            .death => travel.rise(&g, phase, &root, null, area),
        }

        const returned = reset != .none;
        const parked = travel.visits.items[0].parked.?;
        try std.testing.expectEqual(returned, parked.game.foes.len == 0);
        try std.testing.expectEqual(returned, parked.game.foe_trails.len == 0);
        if (returned) parked.renew();
        try travel.cross(&g, entrance, phase, &root, map_bundle.cave_fixture, store, null, area);
        try std.testing.expectEqual(g.foes.len, g.foe_trails.len);
        try std.testing.expectEqual(returned, g.foes[0].hp > 0);
        try std.testing.expectEqual(returned, std.meta.eql(post, g.foes[0].pos));
        try std.testing.expectEqual(@as(usize, @intFromBool(!returned)), g.items.len);
        try std.testing.expectEqualDeep(boulders.constSlice(), area.layoutProgress().boulders.constSlice());
    }
}

test "a debug warp cancels an unfinished fog crossing" {
    const fixture = @import("game_fixture.zig");
    var map = try map_format.parse(fixture.fog_door ++ "at: crystal 6 0\n");
    defer map.deinit();
    const area = try fixture.loadedArena(&map);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var travel = Travel{};
    defer travel.deinit();
    g.pos = v(0, 0, -0.85);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.crossing != null);
    g.sealed_boss = 0;
    area.loaded_layout.gates.slice()[0].mist().?.boss = 0;
    area.sealDoors(0);
    try std.testing.expect(area.gates()[0].fog.?.mist.locked);
    const crystal = v(6, 0, 0);
    try travel.warp(&g, map_bundle.fixture_map, crystal, 0, &map, map_bundle.fixture_map, .{ .root = null }, null, area);
    g.update(.{}, area);
    try std.testing.expectEqual(crystalSeat(crystal), g.pos);
    try std.testing.expect(g.crossing == null and g.fog_grace == 0 and g.sealed_boss == null);
    try std.testing.expect(!area.gates()[0].fog.?.mist.locked);
}

test "a debug warp lands facing a crystal on another map and back on the root map" {
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    const home = v(0, 0, 4);
    _ = try root.add(.{ .kind = .crystal, .x = home.x, .z = home.z });
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    const away_name = comptime map_bundle.fixtureName("warp_away");
    var away = world.World{ .floor_w = 20, .floor_d = 20 };
    defer away.deinit();
    const far = v(3, 0, -2);
    _ = try away.add(.{ .kind = .crystal, .x = far.x, .z = far.z });
    try store.save(&away, away_name);
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    var travel = Travel{};
    defer travel.deinit();
    try travel.warp(&g, away_name, far, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqualStrings(away_name, travel.name(map_bundle.cave_fixture));
    try std.testing.expectEqual(area.playtestStart(crystalSeat(far)).?, g.pos);
    try std.testing.expect(calc.dotXZ(g.face, calc.dirXZ(g.pos, far)) > 0.999);
    const away_start = area.groundMap().startPosition(away.start);
    try std.testing.expectEqual(away_start, area.heroStart());
    g.rise(area);
    try std.testing.expectEqual(away_start, g.pos);
    g.current.action = .roll;
    try travel.warp(&g, away_name, far, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expect(g.current.action == .idle);
    g.state = .dead;
    g.traveler.hp = 0;
    try std.testing.expectError(error.TravelerUnavailable, travel.warp(&g, map_bundle.cave_fixture, home, 0, &root, map_bundle.cave_fixture, store, null, area));
    try std.testing.expect(g.state == .dead and g.traveler.hp == 0 and travel.current != null);
    g.rise(area);
    try travel.warp(&g, map_bundle.cave_fixture, home, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expect(travel.current == null);
    try std.testing.expectEqual(area.playtestStart(crystalSeat(home)).?, g.pos);
    try std.testing.expect(calc.dotXZ(g.face, calc.dirXZ(g.pos, home)) > 0.999);
}

test "cross-map respawn finds clear ground when the start and crystal seat are blocked" {
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    const edge = root.floor().hx - arena.actor_radius - 0.15;
    root.start.x = edge;
    root.start.z = 6.2;
    const seat = v(edge, 0, 9);
    const group = map_names.boundedName("collapse");
    const trigger = try root.add(.{ .kind = .location, .x = 5, .z = 5, .location_name = group });
    for ([_]f32{ root.start.z, seat.z }) |z| {
        _ = try root.add(.{ .kind = .boulder, .x = edge - 0.35, .z = z, .location_name = group });
    }
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    g.respawn = .{ .pos = seat, .face = g.face };
    var travel = Travel{};
    defer travel.deinit();
    travel.rememberCrystal();
    try std.testing.expect(area.startBoulders(trigger));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    try std.testing.expect(area.playtestStart(area.heroStart()) == null);
    try std.testing.expect(area.playtestStart(seat) == null);
    const clear = area.nearestGround(seat).?;

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const entrance = try fixtureSite(&g, &root, .cave);
    try travel.cross(&g, entrance, 0, &root, map_bundle.cave_fixture, .{ .root = tmp.dir }, null, area);
    g.traveler.hp = 0;
    g.state = .dead;
    travel.rise(&g, 0, &root, null, area);
    try std.testing.expect(travel.current == null and g.state == .playing);
    try std.testing.expectEqual(clear, g.pos);
    try std.testing.expectEqual(@as(usize, 2), area.landedBoulderBlocks().len);
}

test "the coast entrance reaches the first sword cave and returns without a new intro" {
    const phase = @import("vision.zig").noon;
    var root = try map_bundle.loadBundled(map_bundle.intro_map);
    defer root.deinit();
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var g = driver.freshGame(phase, area);
    defer g.deinit();
    var saved = progression.Character{ .fragments = 41, .memorized = .firebolt, .flask_capacity = 3, .flask_life = 2 };
    saved.loadout.put(.left, 1, .staff);
    driver.restoreStartingCharacter(&g, saved);
    driver.startScript(&g, &root, area);
    try std.testing.expectEqual(saved, g.character());
    var travel = Travel{};
    defer travel.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    const shore = for (area.caves()) |site| {
        if (std.mem.eql(u8, map_bundle.first_cave, site.destination.constSlice())) break site;
    } else return error.MissingCoastEntrance;
    g.traveler.life_flasks -= 1;
    g.traveler.mana_flasks -= 1;
    g.traveler.belt.index = 1;
    saved.belt.index = 1;

    try travel.cross(&g, shore, phase, &root, map_bundle.intro_map, store, null, area);
    try std.testing.expectEqualStrings(map_bundle.first_cave, travel.name(map_bundle.intro_map));
    try std.testing.expectEqual(saved, g.character());
    try std.testing.expectEqual(@as(u8, 1), g.traveler.life_flasks);
    try std.testing.expectEqual(@as(u8, 0), g.traveler.mana_flasks);
    try std.testing.expectEqual(@import("consumables.zig").BeltItem.mana, g.traveler.belt.current().?);
    const cave = try area.arrivalDoor(travel.map(&root).namedDoor("entrance").?);
    try std.testing.expectEqual(cave.landing(), g.pos);
    try std.testing.expect(g.script.wake == null);

    try travel.cross(&g, cave, phase, &root, map_bundle.intro_map, store, null, area);
    try std.testing.expectEqualStrings(map_bundle.intro_map, travel.name(map_bundle.intro_map));
    try std.testing.expectEqual(saved, g.character());
    try std.testing.expectEqual(@as(u8, 1), g.traveler.life_flasks);
    try std.testing.expectEqual(@as(u8, 0), g.traveler.mana_flasks);
    try std.testing.expectEqual(shore.landing(), g.pos);
    try std.testing.expect(g.script.wake == null);
}

test "target doors support local travel and return without resetting map state" {
    var upper: [map_bundle.cave_fixture.len]u8 = undefined;
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    const west_door = root.get(try doorOf(&root, .cave)).?;
    const east_door = root.get(try doorOf(&root, .vine_cave)).?;
    west_door.door_name = map_names.boundedName("west");
    east_door.door_name = map_names.boundedName("east");
    west_door.target_door = map_names.boundedName("EAST");
    if (@import("builtin").os.tag == .windows) {
        west_door.destination = map_names.boundedName(std.ascii.upperString(&upper, map_bundle.cave_fixture));
    }
    var travel = Travel{};
    defer travel.deinit();
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    const west = g.caves.constSlice()[try caveIndex(&g, west_door.id)].at;
    const vine = try caveIndex(&g, east_door.id);
    const east = g.caves.constSlice()[vine].at;
    const store = world_store.Store{ .root = null };
    g.caves.slice()[vine].hp = 0;
    g.time = 9;
    g.current.chain = @import("hero_action.zig").chain_window;
    g.queue.action = .swing;
    try travel.cross(&g, west, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expect(g.current.chain == 0 and g.queue.action == .idle);
    try std.testing.expectEqual(east.landing(), g.pos);
    try travel.cross(&g, east, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqual(west.landing(), g.pos);
    try std.testing.expectEqual(@as(f32, 9), g.time);
    try std.testing.expectEqual(@as(usize, 0), travel.visits.items.len);
}

test "same-map cave travel clears a default landing covered by a cave-in" {
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    const door = try doorOf(&root, .cave);
    root.get(door).?.destination = map_names.boundedName(map_bundle.cave_fixture);
    const trigger = v(5, 0, 5);
    const location = map_names.boundedName("collapse");
    _ = try root.add(.{ .kind = .location, .x = trigger.x, .z = trigger.z, .shape = .{ .w = 2, .d = 2 }, .location_name = location });
    _ = try root.add(.{ .kind = .boulder, .x = root.start.x, .z = root.start.z, .location_name = location });
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    var travel = Travel{};
    defer travel.deinit();
    const entrance = g.caves.constSlice()[try caveIndex(&g, door)].at;
    const start = area.heroStart();
    g.pos = trigger;
    try std.testing.expect(area.advanceBoulders(g.pos, arena.DropBoulder.fall_time).isSet(0));
    try std.testing.expect(!area.fitsAt(start, arena.actor_radius));

    const store = world_store.Store{ .root = null };
    try travel.cross(&g, entrance, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expect(area.fitsAt(g.pos, arena.actor_radius));
    try std.testing.expectEqual(@as(usize, 0), travel.visits.items.len);
}

test "cave travel to Hero start uses the authored position after spawning elsewhere" {
    const target_name = map_bundle.fixtureName("hero_start_travel");
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    var target = try root.clone();
    defer target.deinit();
    const local = try doorOf(&root, .cave);
    const outbound = try doorOf(&root, .vine_cave);
    root.get(local).?.destination = map_names.boundedName(map_bundle.cave_fixture);
    root.get(outbound).?.destination = map_names.boundedName(target_name);
    target.get(local).?.destination = map_names.boundedName(map_bundle.cave_fixture);
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    try store.save(&target, target_name);
    const area = try arena.Arena.playable(&root, v(3, 0, 3));
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    var travel = Travel{};
    defer travel.deinit();
    const authored = v(root.start.x, area.rise(root.start.x, root.start.z), root.start.z);
    try std.testing.expect(!std.meta.eql(authored, g.pos));

    try travel.cross(&g, g.caves.constSlice()[try caveIndex(&g, local)].at, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqual(authored, g.pos);
    try travel.cross(&g, g.caves.constSlice()[try caveIndex(&g, outbound)].at, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqualStrings(target_name, travel.name(map_bundle.cave_fixture));
    const back = try fixtureSite(&g, travel.map(&root), .cave);
    try travel.cross(&g, back, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqual(authored, g.pos);
}

test "nested cave travel preserves the most recent return from each arrival door" {
    const fixture = @import("game_fixture.zig");
    const middle_name = map_bundle.fixtureName("middle_cave");
    const end_name = map_bundle.fixtureName("end_cave");
    var maps = try fixture.CaveChain.init(middle_name, end_name);
    defer maps.deinit();
    const root = &maps.root;
    const entry = root.get(maps.entry_door).?;
    const alternate = root.get(maps.other_door).?;
    alternate.destination = entry.destination;
    alternate.target_door = entry.target_door;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    try store.save(&maps.middle, middle_name);
    try store.save(&maps.end, end_name);
    const area = try arena.Arena.playable(root, null);
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    var travel = Travel{};
    defer travel.deinit();
    const first = g.caves.constSlice()[try fixture.caveIndex(&g, maps.entry_door)].at;
    const other_index = try fixture.caveIndex(&g, maps.other_door);
    const other = g.caves.constSlice()[other_index].at;
    g.caves.slice()[other_index].hp = 0;

    try travel.cross(&g, first, 0, root, map_bundle.cave_fixture, store, null, area);
    const middle_index = try fixture.caveIndex(&g, maps.entry_door);
    const middle_in = g.caves.constSlice()[middle_index].at;
    const middle_out = g.caves.constSlice()[try fixture.caveIndex(&g, maps.other_door)].at;
    try travel.cross(&g, middle_out, 0, root, map_bundle.cave_fixture, store, null, area);
    const end_in = g.caves.constSlice()[try fixture.caveIndex(&g, maps.entry_door)].at;
    try travel.cross(&g, end_in, 0, root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqual(middle_out.landing(), g.pos);
    g.pos = middle_in.landing();
    try std.testing.expectEqual(interaction.Reach{ .cave = middle_index }, g.reachable(area).?);
    try travel.cross(&g, middle_in, 0, root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqual(first.landing(), g.pos);

    try travel.cross(&g, other, 0, root, map_bundle.cave_fixture, store, null, area);
    try travel.cross(&g, middle_in, 0, root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqual(other.landing(), g.pos);
}

test "named cross-map links land at each door and keep the fallen boulders on the visited map" {
    const target_name = map_bundle.fixtureName("named_door_travel");
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    var target = try root.clone();
    defer target.deinit();
    const surface = root.get(try doorOf(&root, .cave)).?;
    const inside = target.get(try doorOf(&target, .cave)).?;
    surface.door_name = map_names.boundedName("surface");
    surface.destination = map_names.boundedName(target_name);
    surface.target_door = map_names.boundedName("interior");
    inside.door_name = map_names.boundedName("interior");
    inside.destination = map_names.boundedName(map_bundle.cave_fixture);
    inside.target_door = map_names.boundedName("surface");
    target.climate = .cave;
    _ = try target.add(.{ .kind = .location, .x = 5, .z = 3, .shape = .{ .w = 2, .d = 2 }, .location_name = map_names.boundedName("collapse") });
    _ = try target.add(.{ .kind = .boulder, .x = 3, .z = 3, .location_name = map_names.boundedName("collapse") });
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    try store.save(&target, target_name);
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    var travel = Travel{};
    defer travel.deinit();
    const index = try caveIndex(&g, surface.id);
    const entrance = g.caves.constSlice()[index].at;
    var broken = entrance;
    broken.target_door = map_names.boundedName("missing");
    try std.testing.expectError(error.MissingDoor, travel.cross(&g, broken, 0, &root, map_bundle.cave_fixture, store, null, area));
    try std.testing.expectEqual(area.heroStart(), g.pos);
    try std.testing.expectEqual(@as(usize, 0), travel.visits.items.len);

    g.pos = entrance.landing();
    g.cave_request = index;
    travel.begin(&g);
    const elapsed = fade_seconds / 2;
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, map_bundle.cave_fixture, store, null, area));
    try std.testing.expectEqual(@as(f32, 0.5), travel.curtain.progress);
    try std.testing.expectEqual(entrance.landing(), g.pos);
    try std.testing.expect(!area.underground());
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, map_bundle.cave_fixture, store, null, area));
    try std.testing.expectEqual(@as(f32, 1), travel.curtain.progress);
    try std.testing.expect(!area.underground());
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, map_bundle.cave_fixture, store, null, area));
    try std.testing.expectEqual(@as(f32, 1), travel.curtain.progress);
    try std.testing.expect(area.underground());
    const interior = try fixtureSite(&g, travel.map(&root), .cave);
    try std.testing.expectEqual(interior.landing(), g.pos);
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, map_bundle.cave_fixture, store, null, area));
    try std.testing.expectEqual(@as(f32, 0.5), travel.curtain.progress);
    try std.testing.expectEqual(interior.landing(), g.pos);
    try std.testing.expect(travel.step(&g, elapsed, 0, &root, map_bundle.cave_fixture, store, null, area));
    try std.testing.expect(!travel.busy());
    try std.testing.expectEqual(interior.into.scale(-1), g.face);
    try std.testing.expect(!std.meta.eql(area.heroStart(), g.pos));
    _ = area.advanceBoulders(v(5, 0, 3), arena.DropBoulder.fall_time);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    g.time = 6;

    try travel.cross(&g, interior, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqual(entrance.landing(), g.pos);
    try std.testing.expectEqual(@as(usize, 0), area.landedBoulderBlocks().len);
    try travel.cross(&g, entrance, 0, &root, map_bundle.cave_fixture, store, null, area);
    try std.testing.expectEqual(interior.landing(), g.pos);
    try std.testing.expectEqual(@as(f32, 6), g.time);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
}
