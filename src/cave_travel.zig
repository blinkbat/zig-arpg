const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const sim = @import("game.zig");
const driver = @import("driver.zig");
const lighting = @import("lighting.zig");
const wardrobe = @import("wardrobe.zig");
const hud = @import("hud.zig");
const calc = @import("calc.zig");
const allocator = std.heap.page_allocator;

const fade_seconds: f32 = 0.32;
const message_seconds: f32 = 3;

const Curtain = struct {
    phase: enum { open, closing, opening } = .open,
    progress: f32 = 0,

    fn step(c: *Curtain, dt: f32) bool {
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
    start: sim.V,
    bridge_falls: arena.BridgeFalls,
};

const Visit = struct {
    name: world.Name,
    map: *world.World,
    parked: ?*Parked = null,
    parent: ?*Visit = null,
};

pub const Travel = struct {
    curtain: Curtain = .{},
    visits: std.ArrayListUnmanaged(*Visit) = .{},
    current: ?*Visit = null,
    root_game: ?*Parked = null,
    message_left: f32 = 0,

    pub fn deinit(t: *Travel) void {
        for (t.visits.items) |visit| {
            if (visit.parked) |state| allocator.destroy(state);
            visit.map.deinit();
            allocator.destroy(visit.map);
            allocator.destroy(visit);
        }
        t.visits.deinit(allocator);
        if (t.root_game) |state| allocator.destroy(state);
        t.* = .{};
    }

    pub fn map(t: *const Travel, root: *const world.World) *const world.World {
        return if (t.current) |here| here.map else root;
    }

    pub fn name(t: *const Travel, root: []const u8) []const u8 {
        return if (t.current) |here| here.name.constSlice() else root;
    }

    fn busy(t: *const Travel) bool {
        return t.curtain.phase != .open;
    }

    pub fn begin(t: *Travel, g: *const sim.Game) void {
        if (g.cave_request == null) return;
        t.message_left = 0;
        t.curtain = .{ .phase = .closing };
    }

    pub fn step(t: *Travel, g: *sim.Game, dt: f32, phase: f32, root: *const world.World, root_name: []const u8, store: world.Store, renderer: *lighting.Renderer, area: *arena.Arena) bool {
        t.message_left = @max(0, t.message_left - dt);
        const blocked = t.busy();
        if (!t.curtain.step(dt)) return blocked;
        const index = g.cave_request.?;
        g.cave_request = null;
        t.cross(g, g.caves.constSlice()[index].at, phase, root, root_name, store, renderer, area) catch |err| {
            t.message_left = message_seconds + fade_seconds;
            std.log.warn("cave travel failed ({s})", .{@errorName(err)});
        };
        return true;
    }

    fn find(t: *const Travel, name_: []const u8) ?*Visit {
        for (t.visits.items) |visit| if (map_files.sameName(visit.name.constSlice(), name_)) return visit;
        return null;
    }

    fn cross(t: *Travel, g: *sim.Game, at: sim.cave_model.Site, phase: f32, root: *const world.World, root_name: []const u8, store: world.Store, renderer: ?*lighting.Renderer, area: *arena.Arena) !void {
        const leaving = at.kind == .cave_exit;
        const here = t.current;
        var created: ?*Visit = null;
        errdefer if (created) |visit| {
            visit.map.deinit();
            allocator.destroy(visit.map);
            allocator.destroy(visit);
        };
        const next = if (leaving) (here orelse return error.NoCaveToLeave).parent else take: {
            const destination = at.destination.constSlice();
            if (map_files.sameName(destination, root_name)) return error.RecursiveCave;
            if (t.find(destination)) |visit| {
                var ancestor = here;
                while (ancestor) |parent| : (ancestor = parent.parent) if (parent == visit) return error.RecursiveCave;
                break :take visit;
            }
            try t.visits.ensureUnusedCapacity(allocator, 1);
            const visit = try allocator.create(Visit);
            errdefer allocator.destroy(visit);
            const target = try allocator.create(world.World);
            errdefer allocator.destroy(target);
            target.* = try store.load(destination);
            visit.* = .{ .name = at.destination, .map = target };
            created = visit;
            break :take visit;
        };
        const source_slot = if (here) |visit| &visit.parked else &t.root_game;
        const state = source_slot.* orelse try allocator.create(Parked);
        errdefer if (source_slot.* == null) allocator.destroy(state);
        const next_state = if (next) |visit| visit.parked else t.root_game;
        const next_map = if (next) |visit| @as(*const world.World, visit.map) else root;
        const cuts = area.cuts().*;
        const start = area.heroStart();
        const next_start = if (next_state) |saved| saved.start else null;
        const bridge_falls = area.bridgeFalls();
        const retained_cuts = if (next_state) |saved| &saved.cuts else null;
        try lighting.Renderer.loadPlayableMap(renderer, next_map, next_start, retained_cuts, area);

        state.game = g.*;
        state.cuts = cuts;
        state.start = start;
        state.bridge_falls = bridge_falls;
        source_slot.* = state;
        if (next_state) |saved| {
            g.* = saved.game;
            area.restoreBridgeFalls(saved.bridge_falls.constSlice());
        } else g.reset(area);
        if (!leaving) {
            g.pos = area.heroStart();
            g.face = sim.facingOf(area.heroStartYaw());
            g.compact_body = false;
            next.?.parent = here;
        }
        g.can_leave_cave = next != null;
        g.takeTraveler(&state.game);
        driver.prime(g, phase, area);
        if (created) |visit| t.visits.appendAssumeCapacity(visit);
        t.current = next;
    }

    pub fn draw(t: *const Travel, font: rl.Font) void {
        if (t.message_left > 0) {
            const view = hud.View.begin();
            defer rl.endMode2D();
            const opacity = calc.ease(t.message_left, 0, 0.25) * calc.ease(message_seconds - t.message_left, 0, 0.25);
            hud.center(font, "The passage is unavailable", view.w / 2, view.h * 0.72, 26, 1, rl.Color.ray_white.fade(opacity));
        }
        if (t.curtain.progress > 0) {
            rl.drawRectangle(0, 0, rl.getScreenWidth(), rl.getScreenHeight(), rl.Color.black.fade(calc.ease(t.curtain.progress, 0, 1)));
        }
    }
};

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

test "returning preserves the source entrance and revisiting preserves the cave" {
    var root = try world.loadBundled(world.cave_fixture);
    defer root.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&root, null);
    var g = driver.freshGame(0, area);
    var travel = Travel{};
    defer travel.deinit();
    const root_name = world.cave_fixture;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world.Store{ .root = tmp.dir };
    const entered_from = g.pos;
    g.caves.slice()[1].hp = 0;
    var character = sim.progression.Character{ .souls = 30, .memorized = .firebolt };
    character.tree.unspent = 1;
    try std.testing.expect(character.tree.allocate(.intelligence));
    character.loadout.put(.right, 0, .wand);
    g.restoreCharacter(character);
    g.stamina = 1;
    g.rest = 0.25;
    g.sprint_exhausted = true;
    g.compact_body = true;
    const entrance = g.caves.constSlice()[1].at;

    try travel.cross(&g, entrance, 0, &root, root_name, store, null, area);
    try std.testing.expect(area.underground() and g.can_leave_cave);
    try std.testing.expectEqual(area.heroStart(), g.pos);
    try std.testing.expectEqual(@as(u16, 30), g.souls);
    try std.testing.expectEqualDeep(character, g.character());
    try std.testing.expect(g.stamina == 1 and g.rest == 0.25 and g.sprint_exhausted and !g.compact_body);
    try std.testing.expectEqual(@as(usize, 1), g.caves.len);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?usize, 0), g.cave_request);
    const leave = g.caves.constSlice()[0].at;
    g.cave_request = null;
    g.time = 7;
    g.souls += 5;
    g.loadout.put(.right, 0, .staff);
    g.rest = 0;
    g.sprint_exhausted = false;

    try travel.cross(&g, leave, 0, &root, root_name, store, null, area);
    try std.testing.expect(!area.underground() and !g.can_leave_cave);
    try std.testing.expectEqual(entered_from, g.pos);
    try std.testing.expect(g.rest == 0 and !g.sprint_exhausted and g.compact_body);
    try std.testing.expectEqual(@as(u16, 35), g.souls);
    try std.testing.expectEqual(sim.Weapon.staff, g.weapon());
    try std.testing.expect(g.passives.has(.intelligence) and g.memorized == .firebolt);
    try std.testing.expectEqual(@as(u8, 0), g.caves.constSlice()[1].hp);

    var missing = entrance;
    missing.destination = world.boundedName("test_missing_cave_destination");
    try std.testing.expectError(error.FileNotFound, travel.cross(&g, missing, 0, &root, root_name, store, null, area));
    try std.testing.expectEqual(entered_from, g.pos);
    try std.testing.expect(travel.current == null and !area.underground());

    try travel.cross(&g, entrance, 0, &root, root_name, store, null, area);
    try std.testing.expectEqual(@as(f32, 7), g.time);
    try std.testing.expectEqual(@as(usize, 1), travel.visits.items.len);
}

test "Windows cave travel treats different spellings of a stored map as one map" {
    if (@import("builtin").os.tag != .windows) return error.SkipZigTest;
    var upper: [world.cave_fixture.len]u8 = undefined;
    var travel = Travel{};
    const area = try arena.testArena();
    defer area.destroy();
    var g = driver.freshGame(0, area);
    const entrance = sim.cave_model.Site{
        .kind = .cave,
        .foot = sim.zero,
        .into = sim.v(0, 0, 1),
        .half = 1,
        .seed = 0,
        .destination = world.boundedName(std.ascii.upperString(&upper, world.cave_fixture)),
    };
    try std.testing.expectError(error.RecursiveCave, travel.cross(&g, entrance, 0, &.{}, world.cave_fixture, .{ .root = null }, null, area));
}
