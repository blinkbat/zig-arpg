const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const world_store = @import("world_store.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const foe_model = @import("foe.zig");
const sim_time = @import("sim_time.zig");
const hero_action = @import("hero_action.zig");
const crystal_model = @import("crystal.zig");
const game = @import("game.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_surroundings = @import("game_surroundings.zig");
const world = @import("world.zig");
const progression = @import("progression.zig");
const cave_travel = @import("cave_travel.zig");
const calc = @import("calc.zig");
const fx = @import("fx.zig");
const paper = @import("paper.zig");

const V = rl.Vector3;
const v = V.init;
const tick = sim_time.tick;
const FoeKind = foe_model.FoeKind;
const Foe = foe_model.Foe;
const zero = calc.zero;
const Game = game.Game;

// Every glyph is one fixed-width block, so text can be measured without a window.
pub const BlockFont = struct {
    glyph: [1]rl.GlyphInfo,
    rect: [1]rl.Rectangle,

    pub fn init(f: *BlockFont, size: i32, glyph_width: i32) rl.Font {
        f.glyph[0] = std.mem.zeroes(rl.GlyphInfo);
        f.glyph[0].value = '?';
        f.glyph[0].advanceX = glyph_width;
        f.rect[0] = .init(0, 0, @floatFromInt(glyph_width), @floatFromInt(size));
        return .{
            .baseSize = size,
            .glyphCount = 1,
            .glyphPadding = 0,
            .texture = .{ .id = 1, .width = 1, .height = 1, .mipmaps = 1, .format = .uncompressed_r8g8b8a8 },
            .recs = &f.rect,
            .glyphs = &f.glyph,
        };
    }
};

pub const fog_door = "version: 8\nat: fog_door 0 0 w=1.7 top=2.4\n";

pub const burrow_yard =
    \\version: 5
    \\floor: 28 28
    \\start: 8 0
    \\at: twinned_centipede 0 0
;

// A pib that survives one heavy, so partial damage stays observable.
pub const sturdy_hp = 25;
pub fn sturdy(f: *Foe) void {
    f.hp = sturdy_hp;
    f.max_hp = sturdy_hp;
}

pub fn posedFoe(kind: FoeKind, state: foe_model.FoeState, move: anytype, t: f32) Foe {
    var f = Foe.spawn(kind, v(1, 0, 2));
    f.blow = foe_model.blowIndex(@TypeOf(move), move);
    f.state = state;
    f.pace = 1;
    f.stride = std.math.tau * t;
    if (state == .recover) f.setRecoverProgress(t) else f.setWindupProgress(t);
    return f;
}

pub fn landedBridge() !*arena.Arena {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    area.fellBridge(0);
    _ = area.advanceBridges(arena.bridge.fall_time);
    return area;
}

pub fn gateZ(area: *arena.Arena) f32 {
    return area.gates()[0].z;
}

pub fn advance(g: *Game, count: usize, input: hero_action.Input, area: *arena.Arena) void {
    for (0..count) |_| g.update(input, area);
}

pub const min_tell: f32 = 0.35;
pub const min_flare_lead: f32 = 0.2;
pub const compass_points = 8;

pub fn compassAngle(i: usize) f32 {
    return std.math.tau * @as(f32, @floatFromInt(i)) / compass_points;
}

pub fn healthLost(g: *const Game) u32 {
    return g.traveler.stats.maxHp() - g.traveler.hp;
}

pub fn holdParry(g: *Game) void {
    g.current = .{ .action = .parry, .duration = 1, .timer = 1 - (hero_action.parry_open + hero_action.parry_close) / 2 };
}

pub fn parryDuelHit(g: *Game, area: *arena.Arena) void {
    for (g.foes) |*f| if (f.state == .windup) {
        f.timer = 10 * tick;
    };
    g.update(.{ .parry = true }, area);
    advance(g, 10, .{}, area);
}

pub fn crystalTestWorld(w: *world.World) !void {
    w.start = .{ .x = 0, .z = crystal_model.seat_gap + 0.3 };
    _ = try w.add(.{ .kind = .crystal, .x = 0, .z = 0 });
    _ = try w.add(.{ .kind = .pib, .x = 9, .z = 0 });
    _ = try w.add(.{ .kind = .chest, .x = -6, .z = 0 });
    _ = try w.add(.{ .kind = .cracked_fragment, .x = -6, .z = 4 });
}

pub fn seatedAtCrystal(g: *Game) void {
    const rest = @import("rest.zig");
    g.resting = .{ .crystal = 0, .from = g.pos, .seat = g.pos, .face_from = g.face, .face_to = g.face, .age = rest.renew_time + rest.curtain_up, .renewed = true };
}

pub fn restUntilRenewed(g: *Game, area: *arena.Arena) !void {
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.resting != null);
    while (!g.resting.?.renewed) g.update(.{}, area);
}

pub const loadedArena = arena.Arena.loaded;

pub fn arenaWith(placements: []const placement.Placement) !*arena.Arena {
    var map = world.World{};
    defer map.deinit();
    for (placements) |p| _ = try map.add(p);
    return loadedArena(&map);
}

pub fn barrel(x: f32, z: f32) placement.Placement {
    return .{ .kind = .explosive_barrel, .x = x, .z = z, .seed = 7 };
}

pub fn settle(g: *Game, area: *arena.Arena, seconds: f32) void {
    for (0..sim_time.ticksOf(seconds)) |_| {
        game_projectiles.advanceArrows(g, area, true);
        game_projectiles.advanceFirebolts(g, area, true);
        game_surroundings.landImpacts(g, game_surroundings.advanceSurroundings(g, area), area);
    }
}

pub fn particles(effects: *const fx.Effects, kind: fx.Kind) usize {
    var n: usize = 0;
    for (&effects.particles) |*p| n += @intFromBool(p.life > 0 and p.kind == kind);
    return n;
}

pub fn archer(area: *arena.Arena, pos: V, face: V) Game {
    var g = Game.with(.{ .pos = pos, .face = face, .arrows = @as(u8, 5) }, area);
    g.clearFoes();
    return g;
}

pub fn expectMeshFits(mesh: *const paper.Mesh, bounds: paper.Bounds, triangle_budget: usize) !f32 {
    try std.testing.expect(!mesh.out_of_memory);
    try std.testing.expect(mesh.vertices.items.len / 3 <= triangle_budget);
    var lowest = std.math.inf(f32);
    for (mesh.vertices.items) |vertex| {
        try std.testing.expect(std.math.isFinite(vertex.p.x + vertex.p.y + vertex.p.z) and bounds.contains(vertex.p));
        lowest = @min(lowest, vertex.p.y);
    }
    return lowest;
}

pub fn resetDuel(g: *Game, pos: V, face: V) void {
    g.resetEncounter();
    g.standAt(pos, face, false);
    g.current = .{};
    g.velocity = zero;
    g.guard = false;
    g.feel.flash = 0;
    g.state = .playing;
    g.traveler.hp = hero_action.max_hp;
    g.traveler.stamina = hero_action.max_stamina;
    g.traveler.ailments = .{};
}

pub fn loneFoe(kind: FoeKind, distance: f32, area: *arena.Arena) Game {
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    g.foes[0] = .spawn(kind, v(0, 0, -distance));
    return g;
}

pub fn loneSlime(kind: FoeKind, area: *arena.Arena) Game {
    return loneFoe(kind, 1.2, area);
}

pub fn duel(area: *arena.Arena) Game {
    var g = loneFoe(.pib, 1.25, area);
    g.foes[0].state = .windup;
    g.foes[0].timer = tick;
    g.foes[0].face = v(0, 0, 1);
    g.traveler.fragments = 2 * foe_model.tuning(.pib).fragments;
    return g;
}

pub fn treeWith(targets: []const progression.NodeId) !progression.Tree {
    var tree = progression.Tree{};
    for (targets) |target| {
        const path = tree.pathTo(target);
        tree.unspent += @intCast(path.len);
        for (path.constSlice()) |id| try std.testing.expect(tree.allocate(id));
        try std.testing.expect(tree.has(target));
    }
    return tree;
}

pub fn withNodes(g: *Game, targets: []const progression.NodeId) !void {
    var traveler = g.character();
    traveler.tree = try treeWith(targets);
    g.restoreCharacter(traveler);
}

pub fn crossCave(t: *cave_travel.Travel, g: *Game, door: usize, phase: f32, map: *const world.World, name: []const u8, store: world_store.Store, area: *arena.Arena) void {
    g.cave_request = door;
    t.begin(g);
    while (t.curtain.phase != .open) _ = t.step(g, 1, phase, map, name, store, null, area);
}

pub fn living(g: *const Game) usize {
    var count: usize = 0;
    for (g.foes) |f| count += @intFromBool(f.hp > 0);
    return count;
}

pub fn loneGolem(distance: f32, area: *arena.Arena) Game {
    var g = loneFoe(.golem, distance, area);
    g.face = v(0, 0, -1);
    g.foes[0].state = .chase;
    return g;
}

pub const cliff_ladder = placement.Placement{ .kind = .ladder, .x = -0.25, .z = 0.25, .yaw = 90 };

pub fn ladderCliff(map: *world.World, raised: bool) !u32 {
    arena.terrain.paint(map, 0, 6, -4, 4, 1);
    var ladder = cliff_ladder;
    ladder.raised = raised;
    return map.add(ladder);
}

pub fn onTerrainMap(area: *arena.Arena) !void {
    var w = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer w.deinit();
    try area.load(&w);
}

pub const CaveChain = struct {
    root: world.World,
    middle: world.World,
    end: world.World,
    entry_door: u32,
    other_door: u32,

    pub fn init(middle_name: []const u8, end_name: []const u8) !CaveChain {
        var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
        errdefer root.deinit();
        const entry = try doorOf(&root, .cave);
        const other = try doorOf(&root, .vine_cave);
        var middle = try root.clone();
        errdefer middle.deinit();
        var end = try root.clone();
        errdefer end.deinit();

        const entrance = root.get(entry).?;
        entrance.destination = map_names.boundedName(middle_name);
        entrance.target_door = map_names.boundedName("middle_in");
        middle.get(entry).?.door_name = entrance.target_door;
        const exit = middle.get(other).?;
        exit.kind = .cave;
        exit.destination = map_names.boundedName(end_name);
        exit.target_door = map_names.boundedName("end_in");
        end.get(entry).?.door_name = exit.target_door;
        return .{ .root = root, .middle = middle, .end = end, .entry_door = entry, .other_door = other };
    }

    pub fn deinit(chain: *CaveChain) void {
        chain.root.deinit();
        chain.middle.deinit();
        chain.end.deinit();
    }
};

pub fn doorOf(map: *const world.World, kind: placement.Kind) !u32 {
    var door: ?u32 = null;
    for (map.placements.items) |*p| {
        if (p.kind != kind) continue;
        if (door != null) return error.AmbiguousFixtureDoor;
        door = p.id;
    }
    return door orelse error.MissingFixtureDoor;
}

pub fn caveIndex(g: *const Game, id: u32) !usize {
    for (g.caves.constSlice(), 0..) |*c, i| if (c.at.id == id) return i;
    return error.MissingFixtureDoor;
}

pub fn vineIndex(g: *const Game, map: *const world.World) !usize {
    return caveIndex(g, try doorOf(map, .vine_cave));
}
