const V = @import("raylib").Vector3;
const v = V.init;
const arena = @import("arena.zig");
const gen = @import("generation.zig");
const lighting = @import("lighting.zig");
const Looks = @import("wardrobe.zig").Looks;
const placement = @import("placement.zig");
const play_camera = @import("play_camera.zig");
const shot_scene = @import("shot_scene.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");

const Prop = struct { kind: placement.Kind, x: f32, z: f32, yaw: f32 = 0, seed: u64 = 5, lift: f32 = 0, style: ?gen.Style = null };

const graves = [_]Prop{
    .{ .kind = .large_tombstone, .x = -4.6, .z = -1.4, .yaw = 8 },
    .{ .kind = .large_tombstone, .x = -2.7, .z = -1.8, .yaw = -6, .seed = 12, .style = .{ .large_tombstone = .{ .shape = .cross, .moss = .overgrown } } },
    .{ .kind = .large_tombstone, .x = -0.8, .z = -1.6, .seed = 31, .style = .{ .large_tombstone = .{ .shape = .pointed, .face = .emblem, .wear = .broken } } },
    .{ .kind = .small_tombstone, .x = -4.9, .z = 0.9, .yaw = -10 },
    .{ .kind = .small_tombstone, .x = -3.7, .z = 1.0, .yaw = 5, .seed = 8, .style = .{ .small_tombstone = .{ .shape = .square, .wear = .broken } } },
    .{ .kind = .small_tombstone, .x = -2.6, .z = 0.9, .yaw = 12, .seed = 9, .style = .{ .small_tombstone = .{ .shape = .notched, .face = .emblem, .moss = .overgrown } } },
    .{ .kind = .crumbled_tombstone, .x = -1.1, .z = 1.2 },
    .{ .kind = .crumbled_tombstone, .x = 0.9, .z = 1.2, .yaw = 14, .seed = 3, .style = .{ .crumbled_tombstone = .{ .stump = .split, .fallen = .flat, .rubble = .heaped } } },
    .{ .kind = .crumbled_tombstone, .x = 2.8, .z = 1.3, .yaw = -12, .seed = 4, .style = .{ .crumbled_tombstone = .{ .stump = .low, .fallen = .on_edge, .moss = .overgrown } } },
    .{ .kind = .small_snag, .x = 1.1, .z = -1.8 },
    .{ .kind = .small_snag, .x = 2.8, .z = -1.9, .seed = 17, .yaw = 90, .style = .{ .small_snag = .{ .trunk = .leaning, .crown = .split, .limbs = .reaching } } },
    .{ .kind = .small_snag, .x = 4.5, .z = -1.7, .seed = 23, .style = .{ .small_snag = .{ .crown = .single_spike, .limbs = .drooping, .roots = .buttressed } } },
};

const ritual = [_]Prop{
    .{ .kind = .ritual_stand, .x = -3.4, .z = -0.8 },
    .{ .kind = .ritual_stand, .x = -1.2, .z = -1, .yaw = 24, .seed = 11, .style = .{ .ritual_stand = .{ .cloth = .long, .cups = .three, .candles = .six, .papers = .strewn, .herbs = .plenty } } },
    .{ .kind = .candelabra, .x = 0.8, .z = -1 },
    .{ .kind = .candelabra, .x = 2.3, .z = -1.1, .yaw = 20, .seed = 6, .style = .{ .candelabra = .{ .count = .seven, .branches = .tiered, .foot = .round } } },
    .{ .kind = .candelabra, .x = 3.8, .z = -1, .yaw = 40, .seed = 7, .style = .{ .candelabra = .{ .count = .three, .branches = .angular, .wax = .clean } } },
    .{ .kind = .candles, .x = -3.6, .z = 1.3 },
    .{ .kind = .candles, .x = -2.2, .z = 1.3, .seed = 21, .style = .{ .candles = .{ .count = .seven, .height = .tall, .girth = .thick } } },
    .{ .kind = .candles, .x = -0.9, .z = 1.4, .seed = 22, .style = .{ .candles = .{ .count = .three, .height = .short } } },
    .{ .kind = .melting_candles, .x = 0.5, .z = 1.3 },
    .{ .kind = .melting_candles, .x = 1.9, .z = 1.4, .seed = 14, .style = .{ .melting_candles = .{ .count = .seven, .melt = .pooled } } },
    .{ .kind = .melting_candles, .x = 3.3, .z = 1.3, .seed = 15, .style = .{ .melting_candles = .{ .count = .three, .melt = .dripping } } },
};

const wagons = [_]Prop{
    .{ .kind = .broken_wagon, .x = -2.9, .z = -0.6, .yaw = 0 },
    .{ .kind = .broken_wagon, .x = 1.1, .z = -0.8, .yaw = 118, .seed = 9, .style = .{ .broken_wagon = .{ .wheel = .leaning, .canopy = .hoops, .boards = .few } } },
    .{ .kind = .broken_wagon, .x = 4.6, .z = -0.4, .yaw = -50, .seed = 10, .style = .{ .broken_wagon = .{ .wheel = .gone, .canopy = .bare, .boards = .most, .load = .empty } } },
};

const Close = struct { at: V, tall: f32, name: []const u8 };

const Scene = struct { props: []const Prop, name: []const u8, night: []const u8, closes: []const Close };

const scenes = [_]Scene{
    .{ .props = &graves, .name = "graves.png", .night = "graves-night.png", .closes = &.{ .{ .at = v(-2.7, 0.4, -0.3), .tall = 4.4, .name = "graves-close.png" }, .{ .at = v(1.6, 0.3, 0.2), .tall = 4.6, .name = "graves-close-snags.png" } } },
    .{ .props = &ritual, .name = "ritual.png", .night = "ritual-night.png", .closes = &.{ .{ .at = v(-2.2, 0.5, -0.8), .tall = 2.6, .name = "ritual-close-stand.png" }, .{ .at = v(2.3, 0.7, -0.9), .tall = 3, .name = "ritual-close-candelabra.png" }, .{ .at = v(-2.2, 0.15, 1.3), .tall = 2, .name = "ritual-close-candles.png" }, .{ .at = v(1.9, 0.1, 1.3), .tall = 2, .name = "ritual-close-melting.png" } } },
    .{ .props = &wagons, .name = "broken-wagons.png", .night = "broken-wagons-night.png", .closes = &.{ .{ .at = v(-2.9, 0.4, -0.3), .tall = 4, .name = "broken-wagon-close.png" }, .{ .at = v(1.3, 0.4, -0.5), .tall = 4, .name = "broken-wagon-close-hoops.png" } } },
};

pub fn capture(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    defer shot_scene.reloadFixture(renderer, area);
    for (scenes) |scene| {
        var map = world.World{ .floor_w = 40, .floor_d = 40, .start = .{ .x = 0, .z = 3.4 } };
        defer map.deinit();
        for (scene.props) |p| _ = try map.add(.{ .kind = p.kind, .x = p.x, .z = p.z, .yaw = p.yaw, .seed = p.seed, .lift = p.lift, .style = p.style });
        var g = try shot_scene.sceneOn(renderer, &map, area, true);
        defer g.deinit();
        g.traveler.lantern = false;
        const camera = play_camera.at(v(0, play_camera.focus_y, 0.4), play_camera.height);
        try shot_scene.saveScene(renderer, &g, camera, looks, area, scene.name);
        try shot_scene.saveSceneAt(renderer, &g, camera, vision.midnight, 0.4, looks, area, scene.night);
        for (scene.closes) |close| try shot_scene.saveScene(renderer, &g, play_camera.at(close.at, close.tall), looks, area, close.name);
    }
}
