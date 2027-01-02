const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const play_camera = @import("play_camera.zig");
const lighting = @import("lighting.zig");
const liquids = @import("liquids.zig");
const enum_fields = @import("enum_fields.zig");
const menu = @import("menu.zig");
const retro = @import("retro.zig");
const vision = @import("vision.zig");
const capture_image = @import("capture.zig");
const world = @import("world.zig");
const arena = @import("arena.zig");
const wardrobe = @import("wardrobe.zig");
const grove = @import("grove.zig");
const shot_scene = @import("shot_scene.zig");
const render_target = @import("render_target.zig");
const driver = @import("driver.zig");
const play_view = @import("play_view.zig");
const shot_ground = @import("shot_ground.zig");
const hero_action = @import("hero_action.zig");
const calc = @import("calc.zig");
const bird_model = @import("bird.zig");
const scamper = @import("scamper.zig");

const V = rl.Vector3;
const v = V.init;

const Viewer = @import("hero_view.zig").Viewer;
const screenHash = shot_scene.screenHash;
const rgbaPixels = shot_scene.rgbaPixels;
const imageHash = shot_scene.imageHash;
const fixtureSpawn = shot_scene.fixtureSpawn;
const infront = shot_scene.infront;
const sceneOn = shot_scene.sceneOn;
const lookFrom = shot_scene.lookFrom;
const reloadFixture = shot_scene.reloadFixture;
const drawSceneFrame = shot_scene.drawSceneFrame;
const captureScene = shot_scene.captureScene;
const dyeChanged = shot_scene.dyeChanged;
const Looks = wardrobe.Looks;
const frame_dt = driver.frame_dt;
const cameraFor = play_view.cameraFor;
const draw = play_view.draw;
const SceneDraw = play_view.SceneDraw;

const min_dyed_pixels = 50;

pub fn checkBridgeMemory(renderer: *lighting.Renderer, g: *sim.Game, camera: rl.Camera3D, looks: Looks, area: *arena.Arena) !void {
    g.pos = v(10, 0, -8);
    g.vision.everything = false;
    g.vision.setPhase(vision.midnight, null);
    var dyed = looks;
    for ([_]wardrobe.Model{ .trunk_bridge, .snag_bridge }) |model| for (model.parts()) |part| {
        wardrobe.material(&dyed, part).red ^= 255;
    };
    for ([_]bool{ true, false }) |explored| {
        const known: u8 = if (explored) 255 else 0;
        g.vision.fillRows(0, vision.side, .init(known, 0, known, 0));
        const before = try captureScene(renderer, g, camera, looks, area);
        defer rl.unloadImage(before);
        const after = try captureScene(renderer, g, camera, dyed, area);
        defer rl.unloadImage(after);
        if ((imageHash(before) != imageHash(after)) != explored) return error.IncorrectBridgeMemory;
        if (explored) try capture_image.saveImage(before, "bridge-remembered.png");
    }
}

const capturePoint = shot_scene.capturePoint;
const colorAt = shot_scene.colorAt;

pub fn checkCrystalLight(renderer: *lighting.Renderer, g: *sim.Game, area: *arena.Arena) !void {
    const camera = play_camera.at(calc.zero, 10);
    const ground = v(2.25, arena.floor_y, 0.5);
    const pixel = capturePoint(ground, camera);
    const count = g.crystals.len;
    const crystal = &g.crystals.slice()[0];
    g.pos.z = 18;
    var colors: [3]rl.Color = undefined;
    for (&colors, 0..) |*color, i| {
        g.crystals.len = if (i == 0) 0 else count;
        crystal.glow = if (i == 2) 1 else 0;
        const image = try shot_scene.captureSceneAt(renderer, g, camera, vision.midnight, 0, .{}, area);
        defer rl.unloadImage(image);
        color.* = colorAt(image, pixel);
    }
    const dark, const idle, const kindled = colors;
    const red = @as(i16, idle.r) - dark.r;
    const blue = @as(i16, idle.b) - dark.b;
    if (blue < 6 or blue <= red or kindled.b <= idle.b) {
        std.log.err("Crystal ground lighting gave red {d} and blue {d}, with kindled blue {d}", .{ red, blue, @as(i16, kindled.b) - dark.b });
        return error.CrystalMissingBlueLight;
    }
}

pub fn checkFireSight(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    defer reloadFixture(renderer, area);
    const bare = try fireSightAt(renderer, null);
    const cold = try fireSightAt(renderer, 0);
    const kindling = try fireSightAt(renderer, 0.1);
    const lit = try fireSightAt(renderer, 1);
    if (@abs(cold - bare) > 0.01 or cold >= kindling or kindling >= lit) {
        std.log.err("Ground beside a fire shows {d:.4} without it, {d:.4} cold, {d:.4} kindling and {d:.4} lit", .{ bare, cold, kindling, lit });
        return error.FireSightIgnoresHeat;
    }
}

fn fireSightAt(renderer: *lighting.Renderer, heat: ?f32) !f32 {
    var map = world.World{};
    defer map.deinit();
    if (heat != null) _ = try map.add(.{ .kind = .brazier, .x = 0, .z = 0 });
    const site = try arena.Arena.loaded(&map);
    defer site.destroy();
    var g = try sceneOn(renderer, &map, site, false);
    defer g.deinit();
    for (site.loaded_layout.braziers.slice()) |*fire| {
        fire.heat = heat.?;
        fire.burning = fire.heat > 0;
    }
    g.vision.setPhase(vision.midnight, null);
    g.pos = v(0, 0, 0.7 * g.vision.reach);
    g.vision.reveal(g.pos, site);
    const camera = play_camera.at(calc.zero, 10);
    const frame = try shot_scene.captureSceneAt(renderer, &g, camera, vision.midnight, 0, .{}, site);
    defer rl.unloadImage(frame);
    return render_target.luma(colorAt(frame, capturePoint(v(1.6, arena.floor_y, 0), camera)));
}

pub fn checkFinish(probe: anytype, part: wardrobe.Part) !void {
    const original = try probe.hash(.{});
    const metal = try probe.hash(PartEdit.metallic.apply(part).?);
    const shiny = try probe.hash(PartEdit.shiny.apply(part).?);
    if (metal == original or shiny == original or metal == shiny) return error.InactiveMaterialFinish;
}

pub const PartEdit = enum {
    vary,
    invert_red,
    zero_red,
    metallic,
    shiny,

    pub fn apply(edit: PartEdit, part: wardrobe.Part) ?Looks {
        var looks = Looks{};
        const m = wardrobe.material(&looks, part);
        switch (edit) {
            .vary => {
                if (!part.varied()) return null;
                m.hue_low = 224;
                m.hue_high = 224;
            },
            .invert_red => m.red ^= 255,
            .zero_red => m.red = 0,
            .metallic => m.metalness = 255,
            .shiny => m.shininess = 255,
        }
        return looks;
    }
};

pub fn checkFloorPatterns(probe: anytype) !void {
    const patterns = comptime std.enums.values(wardrobe.Pattern);
    var hashes: [patterns.len]u64 = undefined;
    var looks = Looks{};
    looks.moss.variance = 255;
    for (patterns, 0..) |pattern, i| {
        looks.moss.pattern = pattern;
        hashes[i] = try probe.hash(looks);
        if (std.mem.indexOfScalar(u64, hashes[0..i], hashes[i]) != null) return error.IndistinguishablePattern;
    }
}

pub fn expectPartsRespond(probe: anytype, model: wardrobe.Model, baseline: u64, edit: PartEdit, comptime what: []const u8, failure: anyerror) !void {
    for (model.parts()) |part| {
        const looks = edit.apply(part) orelse continue;
        var selected = probe;
        const normal = if (part.staged()) shown: {
            selected.show(part);
            break :shown try selected.hash(.{});
        } else baseline;
        if (normal == try selected.hash(looks)) {
            std.log.err(what ++ " had no effect on {s}/{s}", .{ @tagName(model), @tagName(part) });
            return failure;
        }
    }
}

pub const PreviewProbe = struct {
    viewer: *Viewer,
    model: wardrobe.Model,
    orbit: @import("hero_view.zig").Orbit,
    part: wardrobe.Part = .moss,

    fn show(p: *PreviewProbe, part: wardrobe.Part) void {
        p.part = part;
    }

    pub fn hash(p: PreviewProbe, looks: Looks) !u64 {
        var draft = looks;
        if (p.model == .great_twinned_toad) draft.generators.great_twinned_toad.pose = .lash;
        var orbit = p.orbit;
        if (p.model == .fungal_devourer) orbit.yaw = std.math.pi / 2.0;
        try p.viewer.drawAt(p.model, p.part, orbit, draft, false, 1.5);
        return screenHash();
    }
};

pub const SceneProbe = struct {
    area: *arena.Arena,
    renderer: *lighting.Renderer,
    g: *const sim.Game,
    camera: ?rl.Camera3D = null,
    part: wardrobe.Part = .moss,

    fn show(p: *SceneProbe, part: wardrobe.Part) void {
        p.part = part;
        for (p.area.loaded_layout.gates.slice()) |*gate| {
            const mist = gate.mist() orelse continue;
            mist.warmth = if (part == .fog_sealed) 1 else 0;
        }
    }

    fn hash(p: SceneProbe, looks: Looks) !u64 {
        const frame = try captureScene(p.renderer, p.g, p.camera orelse cameraFor(p.g), looks, p.area);
        defer rl.unloadImage(frame);
        return imageHash(frame);
    }

    pub fn checkParts(p: SceneProbe, model: wardrobe.Model) !void {
        const baseline = try p.hash(.{});
        try expectPartsRespond(p, model, baseline, .zero_red, "Scene dye", error.InactiveScenePart);
        try expectPartsRespond(p, model, baseline, .vary, "Scene variation", error.InactiveSceneVariation);
    }
};

pub fn checkSceneMaterials(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    for (std.enums.values(wardrobe.Model)) |model| {
        var g = sim.Game.fresh(area);
        defer g.deinit();
        g.pos = switch (model) {
            .trunk_bridge, .snag_bridge, .rope_bridge, .wood_bridge, .drawbridge, .fireflies, .dragonfly, .iron_gate, .fog_door, .chest, .cracked_fragment, .crystal, .cave, .cliff_vines, .wall_torch, .ladder, .crystalline_bud, .jellyfish => continue,
            .tree, .snag => blk: {
                const t = try shot_scene.firstTree(model == .snag, area);
                break :blk infront(t.x, t.z);
            },
            .brazier => blk: {
                const bowl = try shot_scene.firstBrazier(area);
                break :blk infront(bowl.pos.x, bowl.pos.z);
            },
            .hero, .grass, .floor, .bird, .fish, .rat, .squirrel, .crab => area.heroStart(),
            inline else => |kind| if (comptime @hasDecl(@import("minecart_art.zig").preview, @tagName(kind))) continue else if (comptime scenerySource(kind)) |source| {
                try checkSceneryParts(renderer, area, model, source);
                continue;
            } else if (comptime kind.foeKind() != null) area.heroStart() else @compileError("missing material fixture for " ++ @tagName(kind)),
        };
        const solo: ?V = if (model.foeKind()) |kind| switch (kind) {
            .slime, .pib, .bloat => null,
            .corruptor, .golem, .split_morel, .fungal_devourer => v(2, 0, -1),
            .fungal_warden => v(2.4, 0, -1.6),
            .twinned_centipede => v(2.3, 0, -1.2),
            .mother_lantern => v(3.2, 0, -2),
            .larva => v(1.4, 0, -0.8),
            .skeleton_warrior, .regal_slime, .spine_spitter, .sporeling, .fire_imp, .mimic, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => v(1.75, 0, -1),
            .slime_half, .slime_quarter, .great_twinned_toad, .quayside_scavenger => unreachable,
        } else null;
        if (solo) |offset| {
            g.clearFoes();
            g.foes[0] = .spawn(model.foeKind().?, g.pos.add(offset));
            if (model == .spine_spitter) g.foes[0].state = .chase;
        } else {
            g.foes[try fixtureSpawn(.slime, area)].pos = v(g.pos.x + 1.5, 0, g.pos.z - 1);
            g.foes[try fixtureSpawn(.pib, area)].pos = v(g.pos.x - 1.5, 0, g.pos.z - 1);
        }
        if (model == .bird) {
            g.birds.clear();
            try g.birds.append(bird_model.Bird.spawn(.{ .kind = .bird, .x = g.pos.x + 1, .z = g.pos.z + 1 }, .{}));
        }
        inline for (scamper.kinds, scamper.packs) |kind, name| if (model == comptime wardrobe.Model.of(kind)) {
            @field(g, name).clear();
            try @field(g, name).append(.spawn(.{ .kind = kind, .x = g.pos.x + 1, .z = g.pos.z + 1, .scale = 2 }, .{}));
        };
        if (model == .bloat) {
            const b = &g.foes[try fixtureSpawn(.bloat, area)];
            b.pos = v(g.pos.x + 2.2, 0, g.pos.z + 1);
            b.face = v(0, 0, 1);
            b.state = .chase;
        }
        if (model == .split_morel) {
            const hazards = @import("fungal_hazards.zig");
            g.fungi.shrooms.appendAssumeCapacity(.{
                .pos = g.pos.add(v(-1.5, 0, -1)),
                .strain = .split_morel,
                .size = hazards.Strain.split_morel.sizes()[1],
                .seed = 0.6,
                .age = hazards.Shroom.pop,
                .fuse = hazards.Shroom.fuses[0],
            });
        }
        if (model == .fungal_devourer) {
            g.foes[0].face = v(1, 0, 0);
            g.foes[0].windUpMove(@import("fungal_devourer.zig").Move, .headbutt);
            g.foes[0].setWindupProgress(0.6);
        }
        if (model == .fungal_warden) {
            g.fungi.balls.appendAssumeCapacity(.hanging(@import("combat.zig").torso(g.pos.add(v(-1.5, 0, 0)))));
        }
        g.vision.reveal(g.pos, area);
        var scene = SceneProbe{ .area = area, .renderer = renderer, .g = &g };
        if (model == .sporeling) {
            const focus = g.foes[0].pos.add(v(0, 0.54, 0));
            scene.camera = lookFrom(focus.add(v(0, -0.3, 6)), focus, 1.9);
        }
        if (model == .floor) {
            try checkFloorPatterns(scene);
            try checkGroundParts(renderer, area);
            continue;
        }
        try scene.checkParts(model);
    }
}

pub fn checkInteractableLooks(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer map.deinit();
    _ = try map.add(.{ .kind = .ladder, .x = 2.25, .z = 0.25, .yaw = 180 });
    _ = try map.add(.{ .kind = .ladder, .x = 1.75, .z = 0.25, .yaw = 180, .raised = true });
    _ = try map.add(.{ .kind = .chest, .x = -6, .z = 4 });
    _ = try map.add(.{ .kind = .cracked_fragment, .x = -2, .z = 4 });
    _ = try map.add(.{ .kind = .crystal, .x = 2, .z = 4 });
    _ = try map.add(.{ .kind = .iron_gate, .x = 6, .z = 4 });
    _ = try map.add(.{ .kind = .fog_door, .x = -6, .z = 8, .shape = @import("jitter.zig").defaultShape(.fog_door) });
    _ = try map.add(.{ .kind = .wall, .x = -10, .z = 4, .shape = @import("jitter.zig").defaultShape(.wall) });
    _ = try map.add(.{ .kind = .wall_torch, .x = -10, .z = 4.25 });
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.time = 3;
    g.traveler.bud = .{ .pos = v(0, 0, 2.5), .fragments = 40 };
    if (area.groundMap().ladders.len == 0) return error.FixtureMissingLadder;
    const samples = [_]struct { model: wardrobe.Model, target: V, size: f32 }{
        .{ .model = .chest, .target = v(-6, 0.4, 4), .size = 2.3 },
        .{ .model = .cracked_fragment, .target = v(-2, 0.6, 4), .size = 2.3 },
        .{ .model = .crystal, .target = v(2, 1.8, 4), .size = 5 },
        .{ .model = .iron_gate, .target = v(6, 1.2, 4), .size = 4.3 },
        .{ .model = .fog_door, .target = v(-6, 1.2, 8), .size = 4.3 },
        .{ .model = .cave, .target = v(0, 1, 0.25), .size = 3.5 },
        .{ .model = .cliff_vines, .target = v(3.15, 1.1, 0.25), .size = 3 },
        .{ .model = .wall_torch, .target = v(-10, 1.2, 4.3), .size = 2.3 },
        .{ .model = .ladder, .target = v(2, 1.6, 0.25), .size = 3.6 },
        .{ .model = .crystalline_bud, .target = v(0, 0.96, 2.5), .size = 2.65 },
    };
    for (samples) |sample| {
        const camera = lookFrom(sample.target.add(v(-1, 1.25, 5)), sample.target, sample.size);
        const probe = SceneProbe{ .area = area, .renderer = renderer, .g = &g, .camera = camera };
        try probe.checkParts(sample.model);
    }
}

const ScenerySource = union(enum) {
    toad,
    synthetic: placement.Kind,
    fixture: []const u8,
};

fn scenerySource(model: wardrobe.Model) ?ScenerySource {
    return switch (model) {
        .great_twinned_toad => .toad,
        .quayside_scavenger => .{ .synthetic = .quayside_scavenger },
        inline .bush, .arch, .pier, .wall, .gate, .standing_torch, .frost_bowl, .smoldering_campfire, .huddled_corpse, .lying_corpse, .pointing_corpse, .huddled_skeleton, .lying_skeleton, .pointing_skeleton, .small_snag, .large_tombstone, .small_tombstone, .crumbled_tombstone, .broken_wagon, .candles, .melting_candles, .candelabra, .ritual_stand => |m| .{ .synthetic = @field(placement.Kind, @tagName(m)) },
        .stalagmite, .rock_shelf, .crystal_growth, .floor_crystals, .wall_crystals => .{ .fixture = map_bundle.lava_fixture },
        .basalt_columns, .basalt_column, .basalt_row, .basalt_trio, .basalt_stubs, .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge => .{ .fixture = map_bundle.formation_fixture },
        .luido, .wunda, .wolf, .wagon, .tent, .campfire, .lantern_post, .log_seat, .sack, .weapon_rack, .goods_table, .bedroll => .{ .fixture = map_bundle.camp_fixture },
        .hook_pole => .{ .fixture = map_bundle.hookshot_fixture },
        .shipwreck, .crate, .barrel, .plank, .floating_crate, .floating_barrel, .floating_plank => .{ .fixture = map_bundle.wreck_fixture },
        .ricochet_stone => .{ .fixture = map_bundle.arrow_fixture },
        .explosive_barrel => .{ .fixture = map_bundle.barrel_fixture },
        .mushroom_cluster, .puffballs, .broadcap, .bellcap, .tablecap, .fungal_snag => .{ .fixture = map_bundle.mushroom_fixture },
        .boulder, .rock, .small_rocks, .stump, .tall_grass, .cattails, .flowers => .{ .fixture = map_bundle.fixture_map },
        else => null,
    };
}

fn sceneryPlacement(model: wardrobe.Model, source: ScenerySource) !placement.Placement {
    switch (source) {
        .toad => return .{ .kind = .great_twinned_toad, .x = 0, .z = 0, .style = .{ .great_twinned_toad = .{ .pose = .lash } } },
        .synthetic => |kind| return .{ .kind = kind, .x = 0, .z = 0, .seed = 7, .shape = @import("jitter.zig").defaultShape(kind) },
        .fixture => |name| {
            var fixture = try map_bundle.loadBundled(name);
            defer fixture.deinit();
            for (fixture.placements.items) |p| {
                if ((p.kind.scenery() or p.kind.trunked()) and wardrobe.Model.of(p.kind) == model) return p;
            }
            return error.FixtureMissingScenery;
        },
    }
}

test "every scenery material fixture supplies its model" {
    for (std.enums.values(wardrobe.Model)) |model| {
        const source = scenerySource(model) orelse continue;
        const p = try sceneryPlacement(model, source);
        try std.testing.expectEqual(model, wardrobe.Model.of(p.kind));
    }
}

fn checkSceneryParts(renderer: *lighting.Renderer, area: *arena.Arena, model: wardrobe.Model, source: ScenerySource) !void {
    var p = try sceneryPlacement(model, source);
    p.x = 0;
    p.z = 0;
    var map = world.World{ .start = .{ .x = -2, .z = 1 } };
    defer map.deinit();
    _ = try map.add(p);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    if (model.foeKind() != null) g.placeFoes(area.spawns(), area);
    if (model == .great_twinned_toad) {
        g.foes[0].windUp(@import("foe.zig").toadIndex(.lash));
        g.foes[0].setWindupProgress(1);
    }
    if (model == .luido) g.campers.slice()[0].life.luido.fetched = @import("luido.zig").Stool.clears;
    var scene = SceneProbe{ .area = area, .renderer = renderer, .g = &g };
    if (model == .quayside_scavenger) {
        g.time = 0.6;
        scene.camera = shot_scene.scavengerCloseUp(g.foes[0].pos);
    }
    if (model == .wunda) {
        const focus = v(0, 1.2, 0);
        scene.camera = lookFrom(focus.add(v(-0.6, 2.4, 8)), focus, 2.8);
    }
    if (model == .wolf) {
        const focus = v(0, 0.85, 0);
        scene.camera = lookFrom(focus.add(v(6, 2, 4)), focus, 2.9);
    }
    try scene.checkParts(model);
}

// Cliff faces need ground that steps, so the ground's parts answer on the terrain fixture, painted with every cover.
fn checkGroundParts(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer map.deinit();
    shot_ground.paintCoverBlocks(&map);
    try renderer.loadMap(&map, area);
    defer reloadFixture(renderer, area);
    var g = try shot_scene.terrainGame(area);
    defer g.deinit();
    g.vision.reveal(g.pos, area);
    const scene = SceneProbe{ .area = area, .renderer = renderer, .g = &g };
    try expectPartsRespond(scene, .floor, try scene.hash(.{}), .zero_red, "Scene dye", error.InactiveScenePart);
}

pub fn checkTallSight(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    defer reloadFixture(renderer, area);
    for ([_]placement.Kind{ .tree, .snag, .pier, .wall, .hook_pole, .basalt_column, .bellcap }) |kind| {
        var map = world.World{};
        defer map.deinit();
        _ = try map.add(.{ .kind = kind, .x = 0, .z = 0, .seed = 7, .shape = @import("jitter.zig").defaultShape(kind) });
        var mesh = try grove.Mesh.generate(&map, .{}, &.{});
        defer mesh.deinit();
        const reach = for (mesh.batches()) |batch| {
            if (batch.vertices.len != 0) break -batch.vertices[0].negative_reach;
        } else return error.FixtureMissingScenery;
        var g = try sceneOn(renderer, &map, area, false);
        defer g.deinit();
        g.pos = v(0, 0, 2 * vision.day_radius);
        const camera = play_camera.at(calc.zero, play_camera.height);
        const covered = try litBelow(renderer, &g, -0.7 * reach, camera, area);
        const clear = try litBelow(renderer, &g, -reach - 2 * vision.cell_size, camera, area);
        if (covered < min_dyed_pixels or clear != 0) {
            std.log.err("{s} shows {d} pixels over unexplored ground with its top seen and {d} with it unseen", .{ @tagName(kind), covered, clear });
            return error.TallObjectShownInPart;
        }
    }
}

fn litBelow(renderer: *lighting.Renderer, g: *sim.Game, edge_z: f32, camera: rl.Camera3D, area: *arena.Arena) !usize {
    for (0..vision.side) |row| {
        g.vision.fillRows(row, row + 1, if (vision.cellCenter(row) < edge_z) .white else .blank);
    }
    const frame = try captureScene(renderer, g, camera, .{}, area);
    defer rl.unloadImage(frame);
    const edge = capturePoint(v(0, arena.floor_y, edge_z + 2 * vision.cell_size), camera).y;
    var lit: usize = 0;
    for (rgbaPixels(frame)[@as(usize, @intFromFloat(@ceil(edge))) * @as(usize, @intCast(frame.width)) ..]) |pixel| lit += @intFromBool(render_target.luma(pixel) > 0.02);
    return lit;
}

pub const Basin = enum { pond, puddle };

pub fn reflectionPond(kind: arena.terrain.WaterKind, basin: Basin) !world.World {
    var map = world.World{ .floor_w = 24, .floor_d = 24, .start = .{ .z = 4 } };
    errdefer map.deinit();
    const terrain = arena.terrain;
    terrain.paint(&map, -4, 4, -3, 3, -1);
    var painted = map.cells();
    while (painted.next()) |c| {
        if (map.terrain.levels.at(c) != -1) continue;
        switch (basin) {
            .pond => map.terrain.water.put(c, kind.store(0)),
            .puddle => {
                map.terrain.levels.put(c, 0);
                map.terrain.water.put(c, kind.storeShallow());
            },
        }
    }
    _ = try map.add(.{ .kind = .tree, .x = 0, .z = -3.5, .seed = 7 });
    return map;
}

pub fn reflectionCamera() rl.Camera3D {
    return lookFrom(v(0, 5, 8), v(0, 0, -1), 9);
}

pub fn checkGroundUpload(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    const terrain = arena.terrain;
    const center = terrain.index(terrain.side / 2, terrain.side / 2);
    defer reloadFixture(renderer, area);
    for (std.enums.values(Basin)) |basin| {
        var map = try reflectionPond(.murkwater, basin);
        defer map.deinit();
        try renderer.loadMap(&map, area);
        const depth = switch (basin) {
            .pond => terrain.waterRise(0) - terrain.levelRise(-1),
            .puddle => terrain.shallow_depth,
        };
        try renderer.checkUploadedWaterDepth(area, center, depth);
    }
    var dry = world.World{};
    defer dry.deinit();
    try renderer.loadMap(&dry, area);
    try renderer.checkUploadedWaterDepth(area, center, 0);
}

pub fn checkLavaTargets(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    renderer.dropWaterTargets();
    var map = try map_bundle.loadBundled(map_bundle.lava_fixture);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const camera = cameraFor(&g);
    var looks = Looks{};
    for ([_]f32{ 100, 0 }) |reflection| {
        looks.water.reflection = reflection;
        try drawSceneFrame(renderer, &g, camera, looks, area);
        if (renderer.backdrop != null or renderer.water_mirror != null) return error.UnusedLavaTargets;
    }
    looks.liquids.lava.deep.opacity = 60;
    try drawSceneFrame(renderer, &g, camera, looks, area);
    if (renderer.backdrop == null or renderer.water_mirror != null) return error.MissingLavaBackdrop;
    rl.beginMode3D(camera);
    defer rl.endMode3D();
    const visible = renderer.water.inView(.{ .ortho = .init(render_target.activeViewProjection()) });
    if (visible.levels.count() < 2 or visible.reflective.count() != 0) return error.MissingLavaPlanes;
}

pub fn checkLiquidLooks(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    defer reloadFixture(renderer, area);
    for (std.enums.values(arena.terrain.WaterKind)) |kind| for (std.enums.values(liquids.Depth)) |depth| {
        const place = liquids.Place{ .kind = kind, .depth = depth };
        var map = try reflectionPond(kind, switch (depth) {
            .deep => .pond,
            .shallows => .puddle,
        });
        defer map.deinit();
        var g = try sceneOn(renderer, &map, area, true);
        defer g.deinit();
        const natural = try captureScene(renderer, &g, reflectionCamera(), .{}, area);
        defer rl.unloadImage(natural);
        for (std.enums.values(liquids.Look.Control)) |control| {
            var looks = Looks{};
            enum_fields.at(place.look(&looks.liquids), control).* = place.range(control).lo;
            const edited = try captureScene(renderer, &g, reflectionCamera(), looks, area);
            defer rl.unloadImage(edited);
            const changed = shot_scene.countPixels(natural, edited, shot_scene.pixelChanged);
            if (changed < 1000) {
                std.debug.print("{s} {s} {s} changed {d} pixels\n", .{ @tagName(kind), @tagName(depth), @tagName(control), changed });
                return error.LiquidLookNotVisible;
            }
        }
        var others = Looks{};
        for (std.enums.values(arena.terrain.WaterKind)) |other_kind| for (std.enums.values(liquids.Depth)) |other_depth| {
            const other = liquids.Place{ .kind = other_kind, .depth = other_depth };
            if (!std.meta.eql(place, other)) other.look(&others.liquids).* = .{ .opacity = 20, .hue = 90, .red = 0 };
        };
        const untouched = try captureScene(renderer, &g, reflectionCamera(), others, area);
        defer rl.unloadImage(untouched);
        if (imageHash(natural) != imageHash(untouched)) return error.LiquidLookLeaked;
        if (depth != .deep) continue;
        if (kind == .lava) {
            var looks = Looks{};
            looks.liquids.lava.deep.opacity = 60;
            const clear = try captureScene(renderer, &g, reflectionCamera(), looks, area);
            defer rl.unloadImage(clear);
            looks.water.refraction = 0;
            const straight = try captureScene(renderer, &g, reflectionCamera(), looks, area);
            defer rl.unloadImage(straight);
            if (imageHash(clear) != imageHash(straight)) return error.RefractedLava;
        } else {
            g.fx.ripple(v(0, arena.floor_y + arena.terrain.waterRise(0), 0), 1, .footstep);
            g.fx.update(g.fx.ripples[0].span * 0.3, area);
            const moving = try captureScene(renderer, &g, reflectionCamera(), .{}, area);
            defer rl.unloadImage(moving);
            const still = try captureScene(renderer, &g, reflectionCamera(), .{ .water = .{ .ripples = 0 } }, area);
            defer rl.unloadImage(still);
            if (imageHash(moving) == imageHash(still)) return error.MissingLiquidRipples;
        }
    };
}

pub fn checkReflection(renderer: *lighting.Renderer, area: *arena.Arena, kind: arena.terrain.WaterKind, basin: Basin) !void {
    var map = try reflectionPond(kind, basin);
    defer map.deinit();
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const camera = reflectionCamera();
    var looks = Looks{};
    looks.water.fade_height = wardrobe.WaterLook.Control.fade_height.range().hi;
    var frames: [4]rl.Image = undefined;
    var captured: usize = 0;
    defer for (frames[0..captured]) |frame| rl.unloadImage(frame);
    for (&frames, 0..) |*frame, i| {
        looks.water.reflection = if (i < 2) 100 else 0;
        looks.leaves.red = if (i % 2 == 0) 0 else 255;
        frame.* = try captureScene(renderer, &g, camera, looks, area);
        captured += 1;
        if (i < 2 and renderer.water_mirror == null) return error.MissingWaterMirror;
        try shot_scene.expectSameSize(frame.*, frames[0]);
    }
    var changed: usize = 0;
    for (rgbaPixels(frames[0]), rgbaPixels(frames[1]), rgbaPixels(frames[2]), rgbaPixels(frames[3])) |reflected_a, reflected_b, still_a, still_b| {
        if (!shot_scene.pixelChanged(still_a, still_b) and dyeChanged(reflected_a, reflected_b)) changed += 1;
    }
    std.debug.print("Reflected {s} {s} dye changed {d} pixels\n", .{ @tagName(kind), @tagName(basin), changed });
    if (changed < min_dyed_pixels) return error.ReflectionNotVisible;
}

pub fn checkCanopyReflection(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var map = try reflectionPond(.clear, .pond);
    defer map.deinit();
    _ = try map.add(.{ .kind = .pier, .x = 9, .z = -2, .shape = .{ .w = 0.7, .d = 0.7, .top = 3 } });
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    const camera = reflectionCamera();
    var looks = Looks{};
    looks.leaves.red = 0;
    try drawSceneFrame(renderer, &g, camera, looks, area);
    const mirror = renderer.water_mirror orelse return error.MissingWaterMirror;
    const before = try rl.loadImageFromTexture(mirror.texture);
    defer rl.unloadImage(before);
    looks.leaves.red = 255;
    try drawSceneFrame(renderer, &g, camera, looks, area);
    const after = try rl.loadImageFromTexture(mirror.texture);
    defer rl.unloadImage(after);
    const changed = shot_scene.countPixels(before, after, dyeChanged);
    std.debug.print("Reflected canopy dye changed {d} pixels\n", .{changed});
    if (changed < min_dyed_pixels) return error.CanopyMissingFromWaterMirror;
    try checkReflectionWarp(renderer, &g, camera, area);
    try checkMirrorCrop(renderer, &g, looks, area);
    g.weather = shot_scene.storm;
    try shot_scene.saveScene(renderer, &g, shot_scene.rainCloseUp(v(0.5, 0, -2.8)), .{}, area, "weather-rain-splash.png");
    try shot_ground.captureGroundFog(renderer, &g, camera, .{}, area);
}

fn checkReflectionWarp(renderer: *lighting.Renderer, g: *const sim.Game, camera: rl.Camera3D, area: *arena.Arena) !void {
    const water_y = arena.floor_y + arena.terrain.waterRise(0);
    const width = rl.getRenderWidth();
    const height = rl.getRenderHeight();
    const stride: usize = @intCast(width);
    const far = capturePoint(v(-3.5, water_y, -2.5), camera);
    const near = capturePoint(v(3.5, water_y, 2.5), camera);
    const left: usize = @intFromFloat(@max(0, @ceil(far.x)));
    const right: usize = @intFromFloat(@max(0, @min(@as(f32, @floatFromInt(width)), @floor(near.x))));
    const top: usize = @intFromFloat(@max(0, @ceil(far.y)));
    const bottom: usize = @intFromFloat(@max(0, @min(@as(f32, @floatFromInt(height)), @floor(near.y))));
    if (left >= right or top >= bottom) return error.ReflectionWarpProbeOutsideWater;
    var still = try std.DynamicBitSet.initEmpty(std.heap.page_allocator, (right - left) * (bottom - top));
    defer still.deinit();
    var warped: usize = 0;
    var looks = Looks{};
    looks.water.refraction = 0;
    for ([_]f32{ 0, looks.water.ripples }, [_][]const u8{ "water-reflection-flat.png", "water-reflection-ripples.png" }, 0..) |ripples, name, pass| {
        looks.water.ripples = ripples;
        looks.leaves.red = 0;
        const low = try captureScene(renderer, g, camera, looks, area);
        defer rl.unloadImage(low);
        looks.leaves.red = 255;
        const high = try captureScene(renderer, g, camera, looks, area);
        defer rl.unloadImage(high);
        const a = rgbaPixels(low);
        const b = rgbaPixels(high);
        var dyed: usize = 0;
        for (top..bottom) |y| for (left..right) |x| {
            const pixel = y * stride + x;
            const visible = dyeChanged(a[pixel], b[pixel]);
            dyed += @intFromBool(visible);
            const index = (y - top) * (right - left) + x - left;
            if (pass == 0) still.setValue(index, visible) else warped += @intFromBool(still.isSet(index) != visible);
        };
        if (dyed < min_dyed_pixels) return error.ReflectionWarpProbeMissedCanopy;
        try capture_image.saveImage(high, name);
    }
    std.debug.print("Ripples changed the reflected canopy footprint at {d} pond pixels\n", .{warped});
    if (warped < 30) return error.ReflectionWarpNotVisible;
}

fn checkMirrorCrop(renderer: *lighting.Renderer, g: *const sim.Game, looks: Looks, area: *arena.Arena) !void {
    const camera = lookFrom(v(6, 5, 9), v(6, 0, 0), 8);
    const scene = renderer.scene;
    defer renderer.scene = scene;
    renderer.scene = .{ .props = @import("stone_art.zig").Props.loaded(area) };
    var frames: [2]rl.Image = undefined;
    var mirrors: [2]rl.Image = undefined;
    var captured: usize = 0;
    defer for (frames[0..captured], mirrors[0..captured]) |frame, mirror| {
        rl.unloadImage(frame);
        rl.unloadImage(mirror);
    };
    const stale = rl.Color.magenta;
    for (&frames, &mirrors, [_]bool{ true, false }) |*frame, *mirror, cull| {
        renderer.scene.?.props.cull = cull;
        if (cull) {
            rl.beginTextureMode(renderer.water_mirror.?);
            rl.clearBackground(stale);
            rl.endTextureMode();
        }
        frame.* = try captureScene(renderer, g, camera, looks, area);
        errdefer rl.unloadImage(frame.*);
        mirror.* = try rl.loadImageFromTexture(renderer.water_mirror.?.texture);
        captured += 1;
    }
    const cropped = rgbaPixels(mirrors[0]);
    const full = rgbaPixels(mirrors[1]);
    var omitted: usize = 0;
    for (cropped, full) |a, b| omitted += @intFromBool(std.meta.eql(a, stale) and b.a != 0);
    if (omitted == 0) return error.MirrorProbeMissedCrop;
    const actual = rgbaPixels(frames[0]);
    const expected = rgbaPixels(frames[1]);
    if (!std.mem.eql(u8, std.mem.sliceAsBytes(actual), std.mem.sliceAsBytes(expected))) return error.MirrorCropChangedVisiblePixels;
    std.debug.print("Pond-edge mirror omitted {d} shaded pixels with an identical final frame\n", .{omitted});
}

pub fn checkCanopyOverRuin(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const camera = cameraFor(&g);
    const ruin = try shot_scene.firstRuin(.pier, false, area);
    const top = capturePoint(v(ruin.x - ruin.w, ruin.top, ruin.z - ruin.d), camera);
    const bottom = capturePoint(v(ruin.x + ruin.w, arena.floor_y, ruin.z + ruin.d), camera);
    const x0: i32 = @intFromFloat(@ceil(top.x) + 2);
    const y0: i32 = @intFromFloat(@ceil(top.y) + 2);
    const x1: i32 = @intFromFloat(@floor(bottom.x) - 2);
    const y1: i32 = @intFromFloat(@floor(bottom.y) - 2);
    var frames: [4]rl.Image = undefined;
    var count: usize = 0;
    defer for (frames[0..count]) |frame| rl.unloadImage(frame);
    for (&frames, 0..) |*frame, i| {
        const floor: u8 = if (i < 2) 255 else 0;
        g.vision.fillRows(0, vision.side, rl.Color.init(floor, floor, 255, 255));
        var looks = Looks{};
        looks.leaves.red = if (i % 2 == 0) 0 else 255;
        frame.* = try captureScene(renderer, &g, camera, looks, area);
        count += 1;
    }
    var leaves: usize = 0;
    var y = y0;
    while (y < y1) : (y += 1) {
        var x = x0;
        while (x < x1) : (x += 1) {
            const expected = dyeChanged(rl.getImageColor(frames[0], x, y), rl.getImageColor(frames[1], x, y));
            const visible = dyeChanged(rl.getImageColor(frames[2], x, y), rl.getImageColor(frames[3], x, y));
            if (expected != visible) return error.RuinClipsForegroundCanopy;
            leaves += @intFromBool(expected);
        }
    }
    if (leaves < min_dyed_pixels) return error.MissingRuinCanopyOverlap;
}

pub fn checkExploration(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = v(-1, 0, 2) }, area);
    defer g.deinit();
    g.clearFoes();
    const camera = cameraFor(&g);
    const pixel = capturePoint(v(0, arena.floor_y, 0), camera);
    var levels: [3]f32 = undefined;
    const away = g.vision.reach * vision.murk_reach + vision.cell_size;
    for ([_]f32{ away, 2, away }, &levels) |z, *level| {
        g.pos.z = z;
        g.vision.reveal(g.pos, area);
        const frame = try captureScene(renderer, &g, camera, .{}, area);
        defer rl.unloadImage(frame);
        level.* = render_target.luma(colorAt(frame, pixel));
    }
    if (levels[0] != 0 or levels[2] <= levels[0] or levels[1] <= levels[2]) return error.ExploredFloorExposure;
}

pub fn checkCoverVeil(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = v(area.gates()[0].x + arena.pillar_x, 0, area.gates()[0].z - arena.pillar_depth / 2 - 0.5) }, area);
    defer g.deinit();
    g.clearFoes();
    const camera = cameraFor(&g);
    const chest = capturePoint(g.focusPoint(), camera);
    g.vision.reveal(g.pos, area);
    const hidden = try captureScene(renderer, &g, camera, .{}, area);
    defer rl.unloadImage(hidden);
    g.pos.x += 1.5;
    g.vision.reveal(g.pos, area);
    const bare = try captureScene(renderer, &g, camera, .{}, area);
    defer rl.unloadImage(bare);
    const veiled = render_target.luma(colorAt(hidden, chest));
    const open = render_target.luma(colorAt(bare, chest));
    if (veiled > 0.7 * open) return error.CoverMissingFigureVeil;
}

pub fn checkTerrainRim(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    const terrain = arena.terrain;
    const edge = 1.5;
    var map = world.World{ .floor_w = 24, .floor_d = 24, .start = .{ .z = -10 } };
    defer map.deinit();
    terrain.paint(&map, -12, 12, edge, 12, 1);
    map.fill(.relief, .smooth);
    var g = try sceneOn(renderer, &map, area, true);
    defer g.deinit();
    defer reloadFixture(renderer, area);
    g.traveler.lantern = false;
    const camera = play_camera.at(v(0, arena.floor_y, 0), play_camera.height);
    const frame = try captureScene(renderer, &g, camera, .{}, area);
    defer rl.unloadImage(frame);
    const hidden = terrain.step * play_camera.offset.z / play_camera.offset.y;
    const row = struct {
        fn luma(image: rl.Image, eye: rl.Camera3D, y: f32, z: f32) f32 {
            var sum: f32 = 0;
            for (0..81) |i| sum += render_target.luma(colorAt(image, capturePoint(v(0.1 * (@as(f32, @floatFromInt(i)) - 40), arena.floor_y + y, z), eye)));
            return sum / 81;
        }
    }.luma;
    const eclipsed = row(frame, camera, 0, edge - hidden - 0.10);
    const open = row(frame, camera, 0, edge - hidden - 0.8);
    const lip = row(frame, camera, terrain.step, edge + 0.04);
    const top = row(frame, camera, terrain.step, edge + 0.4);
    if (eclipsed > 0.88 * open or lip < 1.02 * top) {
        std.log.err("Ground past a ledge reads {d:.4} beside {d:.4}, and its lip {d:.4} beside {d:.4}", .{ eclipsed, open, lip, top });
        return error.TerrainRimMissing;
    }
}

pub fn checkFrozenFrame(renderer: *lighting.Renderer, font: rl.Font, area: *arena.Arena) !void {
    var paused = sim.Game.fresh(area);
    defer paused.deinit();
    paused.vision.reveal(paused.pos, area);
    const g = &paused;
    var ui = menu.State{ .screen = .paused, .filter = retro.Settings.fromPreset(.pixel) };
    var hashes: [4]u64 = undefined;
    for ([_]bool{ false, true, false, true }, 0..) |reuse, i| {
        if (i == 1) ui.filter.set(.grain, 0.7);
        rl.beginDrawing();
        defer rl.endDrawing();
        if (!try draw(renderer, font, g, vision.noon, false, &ui, if (i == 3) 2 else 1, if (reuse) .reuse else .freeze, area)) return error.FrozenSceneUnavailable;
        hashes[i] = try screenHash();
    }
    if (hashes[1] != hashes[2]) return error.FrozenSceneMismatch;
    if (hashes[0] == hashes[1] or hashes[2] == hashes[3]) return error.FrozenFilmDidNotChange;
    ui.filter = .{};
    var direct_hash: u64 = 0;
    for ([_]f32{ 0, 0, 0.75 }, 0..) |seconds, i| {
        const mode: SceneDraw = if (i == 0) .freeze else .reuse;
        rl.beginDrawing();
        defer rl.endDrawing();
        if (!try draw(renderer, font, g, vision.noon, false, &ui, seconds, mode, area)) return error.FrozenSceneUnavailable;
        const hash = try screenHash();
        if (i == 0) direct_hash = hash;
        if (i == 1 and hash != direct_hash) return error.FrozenDirectMismatch;
        if (i == 2 and hash == direct_hash) return error.MenuRingDidNotTurn;
    }
}

pub fn checkSlashExposure(renderer: *lighting.Renderer, font: rl.Font, area: *arena.Arena) !void {
    for ([_]retro.Filter{ .original, .default }) |preset| {
        var g = sim.Game.fresh(area);
        defer g.deinit();
        var ui = menu.State{ .screen = .playing, .filter = retro.Settings.fromPreset(preset) };
        var first: ?f32 = null;
        var frame_index: usize = 0;
        var swung = false;
        while (frame_index < 2 or g.current.action == .swing) : (frame_index += 1) {
            if (frame_index >= shot_scene.harness_ticks) return error.SwingDidNotFinish;
            g.update(.{ .attack = frame_index == 1, .aim = v(0, 0, -1) }, area);
            swung = swung or g.current.action == .swing;
            rl.beginDrawing();
            defer rl.endDrawing();
            g.vision.reveal(g.pos, area);
            _ = try draw(renderer, font, &g, vision.morning, false, &ui, g.time, .live, area);
            const image = try capture_image.readScreen();
            defer rl.unloadImage(image);
            var sum: f32 = 0;
            var samples: f32 = 0;
            var y: i32 = 8;
            while (y < image.height) : (y += 16) {
                var x: i32 = 8;
                while (x < image.width) : (x += 16) {
                    sum += 255 * render_target.luma(rl.getImageColor(image, x, y));
                    samples += 1;
                }
            }
            const exposure = sum / samples;
            if (@abs(exposure - (first orelse exposure)) > 5) return error.SlashChangedSceneExposure;
            if (first == null) first = exposure;
        }
        if (!swung) return error.SlashNeverSwung;
    }
}

pub fn smokeMovingShadows(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    const filters = retro.Settings.fromPreset(.default);
    var g = sim.Game.with(.{ .pos = try shot_scene.fixtureSpot(shot_scene.grove_view, area) }, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    var d = driver.Driver{};
    for (0..6 * driver.frames_per_second) |frame| {
        const t = @as(f32, @floatFromInt(frame)) * frame_dt;
        const input = hero_action.Input{ .move = v(@cos(t), 0, @sin(t)), .run = true, .roll = frame % (2 * driver.frames_per_second) == 0 };
        const phase = 0.2 + t * 0.1;
        g.vision.setPhase(phase, frame_dt);
        d.advance(&g, frame_dt, input, null, area);
        rl.beginDrawing();
        defer rl.endDrawing();
        try renderer.draw(&g, cameraFor(&g), phase, &filters, .{ .scene = t, .film = t }, looks, area);
    }
}

pub fn checkFogBesideCrystal(renderer: *lighting.Renderer, area: *arena.Arena) !void {
    defer shot_scene.reloadFixture(renderer, area);
    var changed: [2]usize = undefined;
    for (&changed, [_]bool{ false, true }) |*pixels, crystal| {
        var map = world.World{ .start = .{ .x = 0, .z = 4 } };
        defer map.deinit();
        if (crystal) _ = try map.add(.{ .kind = .crystal, .x = 0, .z = 0 });
        var g = try shot_scene.sceneOn(renderer, &map, area, true);
        defer g.deinit();
        g.time = 20;
        g.weather = .{ .phase = .fog, .duration = 45, .seed = 42 };
        const clear = try shot_scene.captureSceneAt(renderer, &g, cameraFor(&g), vision.early_afternoon, 0, .{}, area);
        defer rl.unloadImage(clear);
        g.weather.age = 20;
        const fog = try shot_scene.captureSceneAt(renderer, &g, cameraFor(&g), vision.early_afternoon, 0, .{}, area);
        defer rl.unloadImage(fog);
        pixels.* = shot_scene.countPixels(clear, fog, shot_scene.pixelChanged);
    }
    if (changed[0] < 1000 or changed[1] < changed[0] / 2) return error.CrystalHidFog;
}

pub fn checkLensEffects() !void {
    var screen = retro.Screen{};
    defer screen.deinit();
    var settings = retro.Settings{};
    settings.set(.depth_blur, 1);
    try screen.prepare(&settings);
    const camera = rl.Camera3D{ .position = v(0, 0, 10), .target = calc.zero, .up = v(0, 1, 0), .fovy = 4, .projection = .orthographic };
    screen.setFocus(camera, calc.zero);
    var samples = render_target.SceneSamples{};
    defer samples.deinit();
    const scene = struct {
        const near = v(-1, 0, 0);
        const far = v(2.2, 0, -8);
        fn draw(target: rl.RenderTexture2D, buffer: *render_target.SceneSamples, view: rl.Camera3D, multisample: bool) void {
            buffer.begin(target, lens_background, multisample);
            rl.drawRectangleRec(.init(12.5, 16, 24, 12), .white);
            rl.beginMode3D(view);
            for ([_]V{ near, far, v(0, 0, -8) }) |p| rl.drawCube(p, 0.04, 0.55, 0.02, .white);
            rl.endMode3D();
            buffer.end(target);
        }
    };
    scene.draw(screen.target.?, &samples, camera, true);
    const window = render_target.windowPixels();
    const pixels_size = rl.Vector2.init(@floatFromInt(rl.getRenderWidth()), @floatFromInt(rl.getRenderHeight()));
    const one_to_one = capture_image.scaleRect(.init(0, 0, window.x, window.y), pixels_size, window);
    const left: i32 = @intFromFloat(rl.getWorldToScreen(scene.near, camera).x);
    const right: i32 = @intFromFloat(rl.getWorldToScreen(scene.far, camera).x);
    const y = @divTrunc(rl.getScreenHeight(), 2);
    var reference: [4]u8 = undefined;
    for ([_]?retro.Effect{ null, .depth_blur, .bloom, .vignette }) |effect| {
        settings = .{};
        if (effect) |e| settings.set(e, 1);
        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(.black);
        screen.presentAt(&settings, 0, one_to_one);
        const frame = try capture_image.readScreen();
        defer rl.unloadImage(frame);
        const pixels = [4]u8{ rl.getImageColor(frame, left, y).r, rl.getImageColor(frame, right, y).r, rl.getImageColor(frame, right + 6, y).r, rl.getImageColor(frame, 5, 5).r };
        if (effect) |e| switch (e) {
            .depth_blur => {
                if (pixels[0] != reference[0] or pixels[1] +| 10 >= reference[1] or pixels[2] <= reference[2]) return error.DepthBlurCaptureFailed;
                const center = rl.getImageColor(frame, @divTrunc(rl.getScreenWidth(), 2), y).r;
                if (center <= pixels[1] +| 10) return error.CenterFocusCaptureFailed;
            },
            .bloom => if (pixels[2] <= reference[2] +| 5 or pixels[3] != reference[3]) return error.BloomCaptureFailed,
            .vignette => if (pixels[3] >= reference[3] or pixels[0] != reference[0]) return error.VignetteCaptureFailed,
            else => unreachable,
        } else {
            reference = pixels;
            const edge = rl.getImageColor(frame, 12, 20).r;
            if (edge <= lens_background.r or edge == 255) return error.SceneCoverageNotResolved;
        }
    }
    const sample_id = samples.id;
    scene.draw(screen.target.?, &samples, camera, retro.Settings.fromPreset(.hard_pixel).multisample);
    if (samples.id != sample_id or samples.resolve) return error.SceneSamplesNotReused;
    samples.discardMismatched(samples.width, samples.height + 1);
    if (samples.id != 0 or samples.color != 0) return error.StaleSceneSamples;
    rl.beginDrawing();
    defer rl.endDrawing();
    screen.presentAt(&.{}, 0, one_to_one);
    const frame = try capture_image.readScreen();
    defer rl.unloadImage(frame);
    const edge = rl.getImageColor(frame, 12, 20).r;
    if (edge != lens_background.r and edge != 255) return error.HardPixelEdgeBlended;
}

const lens_background = rl.Color.init(48, 48, 48, 255);
