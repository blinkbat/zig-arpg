const SceneView = @import("scene_view.zig").View;
const std = @import("std");
const list = @import("list.zig");
const area_map = @import("areas.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const lighting_map = @import("lighting_map.zig");
const arena = @import("arena.zig");
const art = @import("art.zig");
const calc = @import("calc.zig");
const chest_model = @import("chest.zig");
const crystal_model = @import("crystal.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const effect_visibility = @import("effect_visibility.zig");
const effects_art = @import("effects_art.zig");
const firefly = @import("firefly.zig");
const fx = @import("fx.zig");
const water_art = @import("water_art.zig");
const hazard_art = @import("lantern_hazard_art.zig");
const fungal_art = @import("fungal_hazard_art.zig");
const pod_art = @import("volatile_spore_art.zig");
const loot_model = @import("loot.zig");
const mother_lantern = @import("mother_lantern.zig");
const Glow = @import("paper.zig").Glow;
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const world = @import("world.zig");
const map_format = @import("map_format.zig");
const sim_time = @import("sim_time.zig");

const Game = game.Game;
const MapRow = lighting_map.MapRow;
const V = rl.Vector3;
const fire_range = lighting_map.fire_range;
pub const hexRgb = wardrobe.hexRgb;
const v = V.init;

// The fading bud and the growing one.
pub const bud_light_capacity = 2;

pub const regal_light_power: f32 = 0.55;

pub const orb_light = 0xffd079;
const frost_light = 0x9fd6ff;

pub fn texelStride(comptime T: type) comptime_int {
    return @divExact(@sizeOf(T), @sizeOf(rl.Vector4));
}

pub fn texelOf(comptime T: type, comptime field: []const u8) comptime_int {
    return @divExact(@offsetOf(T, field), @sizeOf(rl.Vector4));
}

pub fn shaderPairs(records: anytype) []const rl.Vector4 {
    comptime std.debug.assert(texelStride(std.meta.Elem(@TypeOf(records))) == 2);
    return std.mem.bytesAsSlice(rl.Vector4, std.mem.sliceAsBytes(records));
}

pub fn lightBounds(lights: anytype, comptime fixed_radius: ?f32) ?rl.Vector4 {
    if (lights.len == 0) return null;
    var bounds = lighting_map.Bounds{};
    for (lights) |light| {
        if (fixed_radius) |r| {
            bounds.include(light.x, light.z, r);
        } else {
            bounds.include(light.at.x, light.at.z, light.reach());
        }
    }
    return bounds.rect;
}

test "surface light bounds enclose fixed, shadowed and unshadowed radii in world XZ" {
    const pickups = [_]rl.Vector4{.init(2, 4, -1, 0.5)};
    try std.testing.expect(lightBounds(pickups[0..0], pickup_light_reach) == null);
    const box = lightBounds(&pickups, pickup_light_reach).?;
    try std.testing.expect(box.x <= 2 - pickup_light_reach and box.z >= 2 + pickup_light_reach);
    try std.testing.expect(box.z - box.x < 4);
    const glows = [_]GlowLight{
        .of(.{ .at = v(-4, 1, 1), .reach = 5, .casts = true, .color = 0, .power = 1, .halo = 0 }, 1),
        .of(.{ .at = v(3, 2, -2), .reach = 3, .color = 0, .power = 1, .halo = 0 }, 1),
    };
    const union_box = lightBounds(&glows, null).?;
    try std.testing.expect(union_box.x <= -9 and union_box.y <= -5 and union_box.z >= 6 and union_box.w >= 6);
    try std.testing.expect(union_box.z - union_box.x < 16 and union_box.w - union_box.y < 12);
}

pub const LocationLights = struct {
    pub const Header = extern struct { bounds: rl.Vector4, tint: rl.Vector4, shape: rl.Vector4 };
    pub const stride = texelStride(Header);
    data: list.List(rl.Vector4) = .{},
    count: usize = 0,

    pub fn deinit(lights: *LocationLights) void {
        lights.data.deinit();
    }

    fn width(locations: []const arena.LocationLight) usize {
        var size = locations.len * stride;
        for (locations) |*light| size += (light.path.len + 1) / 2;
        return size;
    }

    fn seesColumn(view: water_art.LightView, light: *const arena.LocationLight) bool {
        const projection = switch (view.screen.*) {
            .ortho => |*p| p,
            else => return true,
        };
        const half = v(light.half_w + view.sway, 0, light.half_d + view.sway);
        var bounds = projection.box(.{ .min = light.pos.subtract(half), .max = light.pos.add(half) });
        if (projection.matrix.m4 != 0) bounds.rx = std.math.inf(f32);
        if (projection.matrix.m5 != 0) bounds.ry = std.math.inf(f32);
        return bounds.reaches(projection.low, projection.high);
    }

    pub fn gather(locations: []const arena.LocationLight, hour: f32, view: water_art.LightView) LocationLights {
        var result = LocationLights{};
        result.collect(locations, hour, view);
        return result;
    }

    pub fn collect(result: *LocationLights, locations: []const arena.LocationLight, hour: f32, view: water_art.LightView) void {
        result.count = 0;
        result.data.clear();
        for (locations) |*light| {
            const weight = if (light.night) placement.SpawnTime.night.weight(hour) else 1;
            const strength = light.strength * weight;
            if (strength <= 0 or light.half_w <= 0 or light.half_d <= 0) continue;
            if (!seesColumn(view, light)) continue;
            const color = hexRgb(light.tint);
            const rgb = v(color[0], color[1], color[2]);
            const tint = rgb.multiply(rgb).scale(strength);
            const path = light.path.constSlice();
            const header = Header{
                .bounds = .init(light.pos.x, light.pos.z, 1 / light.half_w, 1 / light.half_d),
                .tint = .init(tint.x, tint.y, tint.z, light.fade),
                .shape = .init(light.roundness, @floatFromInt(path.len), if (light.extends_sight) weight else 0, 0),
            };
            result.data.appendSlice(std.mem.bytesAsSlice(rl.Vector4, std.mem.asBytes(&header)));
            var i: usize = 0;
            while (i < path.len) : (i += 2) {
                const a = path[i];
                const b = path[if (i + 1 < path.len) i + 1 else 0];
                result.data.add(.init(a[0], a[1], b[0], b[1]));
            }
            result.count += 1;
        }
    }
};

test "a night location has light rain by day and blue polygon lighting with moonbeams by night" {
    var map = try @import("map_format.zig").parse(
        \\version: 10
        \\floor: 48 48
        \\start: 0 0 0
        \\at: location 4 -3 0 w=20 d=24 light=17 lightTint=5 lightFade=52 lightRound=0 lightNight=1 lightSight=1 weather=light nightWeather=moonbeams path=-1,0.32:-0.65,-0.53:-0.2,-0.92:0.42,-1:1,0.9
    );
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const pos = v(4, 0, -3);
    try std.testing.expectEqual(placement.LocalWeather.light, area.weatherAt(pos, false).weather);
    try std.testing.expectEqual(placement.LocalWeather.moonbeams, area.weatherAt(pos, true).weather);
    const light = &area.locationLights()[0];
    const pools = [_]arena.LocationLight{light.*};
    var day = LocationLights.gather(&pools, 12, .{});
    defer day.deinit();
    var night = LocationLights.gather(&pools, 0, .{});
    defer night.deinit();
    try std.testing.expect(day.count == 0 and night.count == 1);
    try std.testing.expectEqual(LocationLights.width(&pools), night.data.len);
    const data = night.data.constSlice();
    const tint = data[texelOf(LocationLights.Header, "tint")];
    const shape = data[texelOf(LocationLights.Header, "shape")];
    try std.testing.expect(tint.z > tint.y and tint.y > tint.x);
    try std.testing.expectEqual(@as(f32, @floatFromInt(light.path.len)), shape.y);
    try std.testing.expect(light.extends_sight and shape.z == 1);
    for (light.path.constSlice(), 0..) |point, i| {
        const pair = data[LocationLights.stride + i / 2];
        try std.testing.expectEqual(point, if (i % 2 == 0) area_map.Point{ pair.x, pair.y } else .{ pair.z, pair.w });
    }
}

test "location lights reach tall walls above the viewport floor but skip distant columns" {
    const camera = rl.math.matrixLookAt(v(0, 0, 50), v(0, 0, 0), v(0, 1, 0));
    const clip = rl.math.matrixOrtho(-5, 5, 12, 16, 0.1, 100);
    const screen = SceneView{ .ortho = .init(rl.math.matrixMultiply(camera, clip)) };
    const view = water_art.LightView{ .screen = &screen };
    const light = arena.LocationLight.of(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 2 }, .light = 100 }).?;
    var distant = light;
    distant.pos.x = 10;
    try std.testing.expect(view.seesSphere(v(0, 15, 0), 0));
    try std.testing.expect(LocationLights.seesColumn(view, &light));
    try std.testing.expect(!LocationLights.seesColumn(view, &distant));
}

test "location lighting respects the night fade and keeps always-on pools at noon" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 10, .d = 8 } });
    _ = try map.add(.{ .kind = .location, .x = 1, .z = 2, .shape = .{ .w = 10, .d = 8 }, .light = 70, .light_tint = 1, .light_fade = 0, .light_sight = 1 });
    _ = try map.add(.{ .kind = .location, .x = 3, .z = 4, .shape = .{ .w = 10, .d = 8 }, .light = 100, .light_tint = 5, .light_night = 1 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const pools = area.locationLights();
    try std.testing.expect(pools.len == 2 and area.braziers().len == 0);
    var day = LocationLights.gather(pools, 12, .{});
    defer day.deinit();
    var dusk = LocationLights.gather(pools, 19.175, .{});
    defer dusk.deinit();
    var night = LocationLights.gather(pools, 0, .{});
    defer night.deinit();
    const stride = LocationLights.stride;
    const bounds = texelOf(LocationLights.Header, "bounds");
    const tint = texelOf(LocationLights.Header, "tint");
    try std.testing.expect(day.data.len == stride and night.data.len == 2 * stride);
    try std.testing.expectEqual(rl.Vector4.init(1, 2, 0.2, 0.25), day.data.constSlice()[bounds]);
    try std.testing.expectEqual(@as(f32, 0.01), day.data.constSlice()[tint].w);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), pools[0].sightAt(v(5.975, 0, 2), 1), 0.001);
    try std.testing.expectEqualSlices(rl.Vector4, day.data.constSlice(), night.data.constSlice()[0..stride]);
    const moon = night.data.constSlice()[stride + tint];
    try std.testing.expect(moon.z > moon.x and day.data.constSlice()[tint].x > day.data.constSlice()[tint].z);
    try std.testing.expectApproxEqAbs(moon.z * 0.5, dusk.data.constSlice()[stride + tint].z, 0.001);
}

pub const GlowLight = extern struct {
    at: rl.Vector4,
    tint: rl.Vector4,

    pub const stride = texelStride(GlowLight);

    fn of(glow: Glow, opacity: f32) GlowLight {
        const color = hexRgb(glow.color);
        return .{
            .at = .init(glow.at.x, glow.at.y, glow.at.z, glow.power * opacity),
            .tint = .init(color[0], color[1], color[2], if (glow.casts) -glow.reach else glow.reach),
        };
    }

    fn reach(light: GlowLight) f32 {
        return @abs(light.tint.w);
    }
};

pub const jet_samples = [_]f32{ 0.29, 0.78 };

pub const pickup_light_reach: f32 = 1.85;
pub const crystal_light_reach = @max(fire_range, crystal_model.light_reach);

pub const pickup_light_color = [3]f32{ 0.67, 0.75, 0.84 };

pub const wake_sheet: f32 = 0.01;

pub const ripple_ring: f32 = 0.06;

pub const WakeRing = extern struct {
    x: f32,
    y: f32,
    z: f32,
    bound_sq: f32,
    seed: f32,
    strength: f32,
    footstep: f32,
    radius: f32,

    pub const stride = texelStride(WakeRing);
    comptime {
        for (.{ "x", "y", "z", "bound_sq" }) |field| {
            if (@offsetOf(WakeRing, field) >= @sizeOf(rl.Vector4)) @compileError("wake bounds must fit in the first texel");
        }
        for (.{ "seed", "strength", "footstep", "radius" }) |field| {
            if (@offsetOf(WakeRing, field) / @sizeOf(rl.Vector4) != 1) @compileError("wake details must fit in the second texel");
        }
    }
};

pub const Wakes = struct {
    rings: std.BoundedArray(WakeRing, fx.Effects.ripple_capacity) = .{},
    bounds: lighting_map.Bounds = .{},
};

pub const LightCounts = struct {
    pickups: usize = 0,
    crystals: usize = 0,
    glows: usize = 0,
    locations: []const arena.LocationLight = &.{},
    firefly_groups: usize = 0,

    pub fn width(counts: LightCounts) usize {
        return @max(
            counts.pickups,
            counts.crystals,
            counts.glows * GlowLight.stride,
            counts.firefly_groups * firefly.max_group,
            WakeRing.stride * fx.Effects.ripple_capacity,
            LocationLights.width(counts.locations),
        );
    }
};

test "light rows are as wide as the longest list a frame gathers" {
    const least = (LightCounts{}).width();
    try std.testing.expectEqual(least, (LightCounts{ .firefly_groups = 1, .pickups = 3 }).width());
    try std.testing.expectEqual(4096 * firefly.max_group, (LightCounts{ .firefly_groups = 4096 }).width());
    try std.testing.expectEqual(5000 * GlowLight.stride, (LightCounts{ .glows = 5000, .crystals = 4000 }).width());
}

pub fn wakeRings(effects: *const fx.Effects, sight: *const vision.Vision, fade: ?*const vision.TerrainFade) Wakes {
    var wakes: Wakes = .{};
    for (&effects.ripples) |*r| {
        const opacity = r.opacity();
        if (opacity == 0) continue;
        const strength = opacity * sight.groundRenderOpacity(r.pos, fade);
        if (strength == 0) continue;
        const radius = r.radius();
        const bound = radius * (1 + fx.Ripple.lobes[0] + fx.Ripple.lobes[1]) + 3 * ripple_ring;
        wakes.bounds.include(r.pos.x, r.pos.z, bound);
        wakes.rings.appendAssumeCapacity(.{
            .x = r.pos.x,
            .y = r.pos.y,
            .z = r.pos.z,
            .bound_sq = bound * bound,
            .seed = r.seed,
            .radius = radius,
            .strength = strength,
            .footstep = if (r.source == .footstep) 1 else 0,
        });
    }
    return wakes;
}

test "only wading rings in sight reach the water shader" {
    const area = try arena.testArena();
    defer area.destroy();
    var sight = vision.Vision{};
    defer sight.deinit();
    sight.setPhase(vision.midnight, null);
    sight.reveal(v(0, 0, 0), area);
    var effects = fx.Effects{};
    effects.ripple(v(sight.reach * 0.8, 0, 0), 0.6, .footstep);
    effects.ripple(v(sight.reach + 0.5, 0, 0), 0.6, .bubble);
    try std.testing.expectEqual(@as(usize, 0), wakeRings(&effects, &sight, null).rings.len);
    effects.update(effects.ripples[0].span * 0.3, area);
    const wakes = wakeRings(&effects, &sight, null);
    const rings = wakes.rings.constSlice();
    try std.testing.expectEqual(@as(usize, 1), rings.len);
    const near = effects.ripples[0];
    const seen = sight.groundRenderOpacity(near.pos, null);
    try std.testing.expect(seen > 0 and seen < 1);
    const ring = rings[0];
    try std.testing.expectEqual(near.pos, v(ring.x, ring.y, ring.z));
    try std.testing.expectEqual(near.seed, ring.seed);
    try std.testing.expectEqual(near.radius(), ring.radius);
    try std.testing.expectEqual(near.opacity() * seen, ring.strength);
    try std.testing.expectEqual(@as(f32, 1), ring.footstep);
    try std.testing.expect(wakes.bounds.rect.z < effects.ripples[1].pos.x);
    effects.update(effects.ripples[0].span, area);
    try std.testing.expectEqual(@as(usize, 0), wakeRings(&effects, &sight, null).rings.len);
}

test "wake bounds enclose the full lobe and ring margin on every water sheet" {
    var effects = fx.Effects{};
    effects.ripples[0] = .{ .pos = v(-10, 2, 8), .reach = 0.6, .life = 0.6, .source = .footstep };
    effects.ripples[1] = .{ .pos = v(6, -3, -5), .reach = 2.4, .life = 0.3, .source = .bubble };
    effects.ripples[2] = .{ .pos = v(50, 0, 50), .reach = 1, .life = 0 };
    const wakes = wakeRings(&effects, &.{ .everything = true }, null);
    try std.testing.expectEqual(@as(usize, 2), wakes.rings.len);
    const box = wakes.bounds.rect;
    for (wakes.rings.constSlice()) |ring| {
        const outer = ring.radius + ring.radius * fx.Ripple.lobes[0] + ring.radius * fx.Ripple.lobes[1] + 3 * ripple_ring;
        try std.testing.expectApproxEqAbs(outer, @sqrt(ring.bound_sq), arena.touch_eps);
        try std.testing.expect(box.x <= ring.x - outer and box.z >= ring.x + outer);
        try std.testing.expect(box.y <= ring.z - outer and box.w >= ring.z + outer);
    }
    try std.testing.expect(box.z < 10 and box.w < 10);
}

pub fn pickupLight(g: *const Game, pickup: loot_model.GroundPickup, fade: ?*const vision.TerrainFade, area: *arena.Arena) ?rl.Vector4 {
    const opacity = effect_visibility.visibleOpacity(g, pickup.pos, pickup.opacity(g.time), fade, area);
    if (opacity == 0) return null;
    const center = effects_art.crackedFragmentCenter(pickup.pos);
    return rl.Vector4.init(center.x, center.y, center.z, opacity);
}

pub fn chestPickupLight(g: *const Game, chest: *const loot_model.Chest, fade: ?*const vision.TerrainFade, area: *arena.Arena) ?rl.Vector4 {
    const foot = v(chest.at.x, chest.at.y, chest.at.z);
    const opacity = effect_visibility.visibleOpacity(g, foot, chest.itemOpacity(g.time), fade, area);
    if (opacity == 0) return null;
    const inner = chest.at.turn.apply(0, -chest_model.half_depth / 3);
    const y = arena.floor_y + foot.y + chest_model.body_height - 0.035;
    return .init(foot.x + inner.x, y, foot.z + inner.y, opacity);
}

test "sword chests use the standard pickup glow through reveal and collection" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    var chest = loot_model.Chest{ .at = arena.chestOf(.{ .kind = .chest, .x = g.pos.x, .z = g.pos.z, .yaw = 90, .loot = .one(.sword) }) };
    try std.testing.expect(chestPickupLight(&g, &chest, null, area) == null);
    chest.opened = g.time;
    g.time += chest_model.open_time * 0.75;
    const reveal = chestPickupLight(&g, &chest, null, area).?;
    try std.testing.expect(reveal.w > 0 and reveal.w < 1);
    var fragment_chest = chest;
    fragment_chest.at.loot = .default;
    try std.testing.expectEqual(reveal, chestPickupLight(&g, &fragment_chest, null, area).?);
    g.time += chest_model.open_time;
    chest.collected = g.time;
    g.time += vision.TerrainFade.seconds / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), chestPickupLight(&g, &chest, null, area).?.w, 0.0001);
    g.time += vision.TerrainFade.seconds;
    try std.testing.expect(chestPickupLight(&g, &chest, null, area) == null);
}

test "bud light follows the growing crystal and fades with sight and recovery" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    const at = g.pos.add(v(g.vision.reach * 0.75, 0, 0));
    const sight = g.vision.renderOpacity(g.pos, at, null, area);
    try std.testing.expect(sight > 0 and sight < 1);
    var actors = art.Actors.init(&g, area);
    defer actors.deinit();
    const bud = crystalline_bud.Bud{ .pos = at, .fragments = 10 };
    g.traveler.bud = bud;
    g.time = crystalline_bud.grow_time / 2;
    var lights = PlacedLights{};
    defer lights.deinit();
    lights.gather(&g, &actors, null, &.{}, area, false);
    const pose = lights.buds[0].?.pose;
    const light = lights.glows.constSlice()[0].at;
    try std.testing.expectEqual(pose.center(), v(light.x, light.y, light.z));
    try std.testing.expectApproxEqAbs(sight / 2, pose.opacity, 0.001);
    g.fading_bud = .start(bud, g.time, true);
    g.traveler.bud = null;
    g.time += 0.12;
    lights.gather(&g, &actors, null, &.{}, area, false);
    const dimmed = lights.glows.constSlice()[0].at;
    try std.testing.expectEqual(light.y, dimmed.y);
    try std.testing.expect(dimmed.w > 0 and dimmed.w < light.w);
    g.time += 1;
    lights.gather(&g, &actors, null, &.{}, area, false);
    try std.testing.expect(lights.glows.len == 0);
    for (lights.buds) |slot| try std.testing.expect(slot == null);
}

test "pickup and its ground light share partial sight and collection opacity" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    var pickup = loot_model.GroundPickup{ .pos = g.pos };
    pickup.pos.x += g.vision.reach * 0.75;
    const partial = pickupLight(&g, pickup, null, area).?.w;
    try std.testing.expect(partial > 0 and partial < 1);
    pickup.collected = g.time;
    g.time += vision.TerrainFade.seconds / 2;
    try std.testing.expectApproxEqAbs(partial / 2, pickupLight(&g, pickup, null, area).?.w, 0.0001);
    pickup.pos.x += g.vision.reach;
    try std.testing.expect(pickupLight(&g, pickup, null, area) == null);
}

test "portrait lights retain edge spill and reflected sources but skip lights behind the camera" {
    const screen = SceneView{ .perspective = .init(rl.math.matrixPerspective(std.math.pi / 2.0, 1, 0.1, 100)) };
    var water = water_art.VisibleWater{};
    water.reflective.set(0);
    const view = water_art.LightView{ .screen = &screen, .reflections = &water };
    const reflected = v(0, 2 * water_art.waterHeight(0), -3);
    try std.testing.expect(!screen.seesSphere(reflected, pickup_light_reach));
    try std.testing.expect(view.seesSphere(reflected, pickup_light_reach));
    try std.testing.expect(view.seesSphere(v(4, 0, -3), pickup_light_reach));
    try std.testing.expect(!view.seesSphere(v(0, 0, 5), pickup_light_reach));
}

test "light culling covers displaced receivers and excludes distant lights" {
    const screen = SceneView{ .ortho = .init(rl.math.matrixOrtho(-5, 5, -5, 5, -5, 5)) };
    var view = water_art.LightView{ .screen = &screen };
    const point = v(5.2 + pickup_light_reach, 0, 0);
    try std.testing.expect(!view.seesSphere(point, pickup_light_reach));
    view.sway = 0.3;
    try std.testing.expect(view.seesSphere(point, pickup_light_reach));
    try std.testing.expect(!view.seesSphere(v(55, 0, 0), 1));
}

test "only visible glows enter the light list with their power scaled once" {
    var lights = PlacedLights{};
    defer lights.deinit();
    var glow = Glow{ .at = v(1, 2, 3), .color = orb_light, .power = 4, .reach = 3, .halo = 0, .casts = true };
    lights.addGlow(glow, 0);
    lights.addGlow(glow, 0.25);
    glow.power = 0;
    lights.addGlow(glow, 1);
    try std.testing.expectEqual(1, lights.glows.len);
    const placed = lights.glows.constSlice()[0];
    try std.testing.expectEqual(1, placed.at.w);
    try std.testing.expectEqual(-glow.reach, placed.tint.w);
}

test "glow culling keeps signed reaches, swaying edges and reflected light in order" {
    const screen = SceneView{ .ortho = .init(rl.math.matrixOrtho(-5, 5, -5, 5, -5, 5)) };
    var lights = PlacedLights{};
    defer lights.deinit();
    const far = GlowLight{ .at = .init(12, 0, 0, 1), .tint = .init(1, 0, 0, 1) };
    const edge = GlowLight{ .at = .init(6.5, 0, 0, 1), .tint = .init(0, 1, 0, -1) };
    const mirror = GlowLight{ .at = .init(0, 2 * water_art.waterHeight(0), 0, 1), .tint = .init(0, 0, 1, 1) };
    lights.glows.appendSlice(&.{ far, edge, far, mirror });
    var water = water_art.VisibleWater{};
    water.reflective.set(0);
    lights.cullGlows(.{ .screen = &screen, .reflections = &water, .sway = 0.6 });
    try std.testing.expectEqualSlices(GlowLight, &.{ edge, mirror }, lights.glows.constSlice());
    lights.cullGlows(.{ .screen = &screen });
    try std.testing.expectEqual(@as(usize, 0), lights.glows.len);
}

test "editor pickup culling keeps light spill, mirror coverage and the matching colors" {
    const screen = SceneView{ .ortho = .init(rl.math.matrixOrtho(-5, 5, -5, 5, -5, 5)) };
    var lights = PlacedLights{};
    defer lights.deinit();
    var dye = (wardrobe.Looks{}).pickup_glow;
    const first = wardrobe.ColorLook.of(.pickup_glow, dye);
    dye.red = 7;
    const second = wardrobe.ColorLook.of(.pickup_glow, dye);
    lights.addPickup(.init(12, 0, 0, 1), first);
    lights.addPickup(.init(6, 0, 0, 1), second);
    lights.addPickup(.init(0, 2 * water_art.waterHeight(0), 0, 1), first);
    var water = water_art.VisibleWater{};
    water.reflective.set(0);
    lights.cullPickups(.{ .screen = &screen, .reflections = &water });
    try std.testing.expectEqual(@as(usize, 2), lights.pickups.len);
    try std.testing.expectEqual(second, lights.pickup_colors.get(0));
    try std.testing.expectEqual(first, lights.pickup_colors.get(1));
    lights.cullPickups(.{ .screen = &screen });
    try std.testing.expectEqual(@as(usize, 1), lights.pickups.len);
}

test "editor crystals keep light spill, reflections and nearby crowns independently of their gems" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    var g = Game{};
    defer g.deinit();
    g.holdFoes(0);
    g.vision.everything = true;
    g.crystals.add(.{ .at = .{ .x = 40, .z = 0 } });
    g.crystals.add(.{ .at = .{ .x = 14, .z = 0 }, .glow = 1 });
    g.crystals.add(.{ .at = .{ .x = 0, .z = 0, .y = 12 } });
    g.crystals.add(.{ .at = .{ .x = 3, .z = 0 } });
    g.foes[0] = .spawn(.regal_slime, v(-40, 0, 0));
    g.foes[1] = .spawn(.regal_slime, v(-11, 0, 0));
    for (g.foes[0..2]) |*foe| foe.heal_glow = 1;
    var actors = art.Actors.init(&g, area);
    defer actors.deinit();
    var lights = PlacedLights{};
    defer lights.deinit();
    lights.gather(&g, &actors, null, &.{}, area, false);
    const all = lights.crystal_lights.constSlice();
    try std.testing.expectEqual(@as(usize, 6), all.len);
    for (all) |light| try std.testing.expect(light.w > 0 and light.w <= 1);
    const kept = [_]rl.Vector4{ all[1], all[2], all[3], all[5] };
    const screen = SceneView{ .ortho = .init(rl.math.matrixOrtho(-5, 5, -16, 3, -16, 16)) };
    var water = water_art.VisibleWater{};
    water.reflective.set(water_art.waterPlane(0, true));
    lights.cullCrystals(.{ .screen = &screen, .reflections = &water });
    try std.testing.expectEqualSlices(rl.Vector4, &kept, lights.crystal_lights.constSlice());
    try std.testing.expectEqual(@as(usize, 1), lights.crystals.len);
    try std.testing.expectEqual(@as(f32, 3), lights.crystals.constSlice()[0].pose.center.x);
    lights.cullCrystals(.{ .screen = &screen });
    try std.testing.expectEqualSlices(rl.Vector4, &.{ kept[0], kept[2], kept[3] }, lights.crystal_lights.constSlice());
}

pub const PlacedLights = struct {
    pickups: list.List(rl.Vector4) = .{},
    pickup_colors: list.List(wardrobe.ColorLook) = .{},
    crystals: effects_art.ShownCrystals = .{},
    hazard_visibility: hazard_art.Visibility = .{},
    crystal_lights: list.List(rl.Vector4) = .{},
    glows: list.List(GlowLight) = .{},
    actor_sway: f32 = 0,
    buds: [bud_light_capacity]?crystalline_bud.Figure = @splat(null),

    pub fn deinit(lights: *PlacedLights) void {
        lights.pickups.deinit();
        lights.pickup_colors.deinit();
        lights.crystals.deinit();
        lights.crystal_lights.deinit();
        lights.glows.deinit();
    }

    pub fn counts(lights: *const PlacedLights) LightCounts {
        return .{ .pickups = lights.pickups.len, .crystals = lights.crystal_lights.len, .glows = lights.glows.len };
    }

    fn addBud(lights: *PlacedLights, g: *const Game, pos: V, growth: f32, opacity: f32, fade: ?*const vision.TerrainFade, area: *arena.Arena, looks: *const wardrobe.Looks) void {
        const shown = effect_visibility.visibleOpacity(g, pos, opacity, fade, area);
        if (shown <= 0) return;
        const pose = crystalline_bud.Pose{ .foot = pos, .growth = growth, .opacity = shown };
        lights.actor_sway = @max(lights.actor_sway, crystalline_bud.reach);
        const look = crystalline_bud.Look.of(looks);
        for (&lights.buds) |*slot| {
            if (slot.* != null) continue;
            slot.* = .{ .pose = pose, .look = look };
            break;
        } else unreachable;
        lights.addGlow(.{
            .at = pose.center(),
            .color = wardrobe.hexOf(look.crystal.apply(wardrobe.hexColor(0x248aff, 255))),
            .power = 9 * crystalline_bud.pulse(g.time),
            .reach = 3.4,
            .halo = 0,
        }, shown);
    }

    pub fn addGlow(lights: *PlacedLights, glow: Glow, opacity: f32) void {
        if (glow.power * opacity > 0) lights.glows.add(.of(glow, opacity));
    }

    pub fn gather(lights: *PlacedLights, g: *const Game, actors: *const art.Actors, fade: ?*const vision.TerrainFade, looks: *const wardrobe.Looks, area: *arena.Arena, portrait: bool) void {
        lights.pickups.clear();
        lights.pickup_colors.clear();
        lights.crystal_lights.clear();
        lights.glows.clear();
        lights.actor_sway = 0;
        lights.buds = @splat(null);
        effects_art.gatherCrystals(&lights.crystals, g, fade, area, looks);
        if (g.fading_bud) |gone| lights.addBud(g, gone.pos, gone.growth, gone.opacity(g.time), fade, area, looks);
        if (g.localBud()) |bud| {
            const growth = bud.growth(g.time);
            lights.addBud(g, bud.pos, growth, growth, fade, area, looks);
        }
        for (g.items.constSlice()) |pickup| if (pickupLight(g, pickup, fade, area)) |light| {
            lights.addPickup(light, area.cuts().colorLook(pickup.fitting, .pickup_glow, looks));
        };
        const chest_glow = wardrobe.ColorLook.of(.pickup_glow, looks.pickup_glow);
        for (g.chests.constSlice()) |*chest| if (chestPickupLight(g, chest, fade, area)) |light| lights.addPickup(light, chest_glow);
        for (lights.crystals.slice()) |*c| {
            if (portrait) {
                c.glow *= 0.42;
                for (&c.body.gain) |*gain| gain.* *= 0.84;
                for (&c.light.gain) |*gain| gain.* *= 0.82;
            }
            const at = c.pose.center;
            lights.crystal_lights.add(rl.Vector4.init(at.x, at.y, at.z, crystal_model.lightPower(c.glow, c.opacity)));
        }
        for (actors.foes, actors.visibility, g.foes) |*maybe, opacity, *source| {
            if (source.kind == .mother_lantern) {
                const swell = if (source.lantern_motion) |*m| m.rig.swell else 0;
                const flash = if (swell > 0 and source.hp > 0) calc.ease(swell, 0, 0.25) * (1 - g.traveler.ailments.sightLoss()) else 0;
                const pose = if (maybe.*) |*actor| actor.pose.mother_lantern else hidden: {
                    if (flash == 0) continue;
                    var pose = source.lanternPose();
                    pose.look = .of(looks, area.cuts(), pose.fitting);
                    break :hidden pose;
                };
                for (pose.glows()) |glow| {
                    const shown = if (glow.casts) @max(opacity, flash) else opacity;
                    lights.addGlow(glow, shown);
                }
                continue;
            }
            const foe = if (maybe.*) |*actor| actor.pose else continue;
            if (foe == .corruptor) {
                const p = foe.corruptor;
                lights.addGlow(.{ .at = p.center(), .power = p.power(), .reach = 4.7, .color = p.bulbs, .halo = 0 }, opacity);
                continue;
            }
            if (foe == .split_morel) {
                const p = foe.split_morel;
                lights.addGlow(.{ .at = p.eyeCenter(), .power = p.power(), .reach = 3.2, .color = p.eyes, .halo = 0 }, opacity);
                continue;
            }
            if (foe == .fungal_shambler) {
                for (foe.fungal_shambler.glows()) |glow| lights.addGlow(@import("volatile_spore_art.zig").cast(glow), opacity);
                continue;
            }
            if (foe == .fungal_warden) {
                for (foe.fungal_warden.glows()) |glow| lights.addGlow(glow, opacity);
                continue;
            }
            if (foe == .fire_imp) {
                const p = foe.fire_imp;
                const power = p.fireScale() * (1.44 + 1.15 * p.charge() + 0.08 * @sin(p.clock * 6.7));
                lights.addGlow(.{ .at = p.flameCenter(), .power = power, .reach = 2.28 + 0.74 * p.charge(), .color = orb_light, .halo = 0 }, opacity);
                if (p.jet) |jet| {
                    const strength = 2.5 * calc.ease(jet.length, 0, 1.3) * (1 - jet.spent);
                    for (jet_samples) |t| lights.addGlow(.{ .at = jet.at(std.math.lerp(t, 1, jet.spent) * jet.length), .power = strength, .reach = 2.38, .color = 0xff7421, .halo = 0, .casts = true }, opacity);
                }
            }
            if (foe == .great_twinned_toad) lights.actor_sway = @max(lights.actor_sway, maybe.*.?.bounds.radius);
            if (foe != .slime or !foe.slime.regal or foe.slime.crown_glow * opacity == 0) continue;
            const at = foe.slime.crownGlowCenter();
            lights.crystal_lights.add(rl.Vector4.init(at.x, at.y, at.z, regal_light_power * opacity * foe.slime.crown_glow));
        }
        lights.hazard_visibility = .prepare(g, fade, area, looks, &actors.shrooms);
        if (g.current.action == .cast) {
            const t = g.actionProgress();
            const at = g.current.cast_origin orelse actors.rig.spellFocus();
            const pulse = 1 + 0.17 * @sin(21 * g.time);
            const power = effects_art.channelStrength(t) * pulse * (if (g.current.weapon == .staff) @as(f32, 3.85) else 2.6) + 6.8 * effects_art.castFlash(t);
            lights.addGlow(.{ .at = at, .power = power, .reach = 3.6, .color = orb_light, .halo = 0, .casts = true }, 1);
        }
        const glowcap = g.traveler.buffs.strength(.glowcap);
        if (glowcap > 0) lights.addGlow(.{ .at = g.figurePosition().add(v(0, 1.15, 0)), .power = 4.6 + 0.4 * @sin(2.3 * g.time), .reach = 3.9, .color = 0x6fe3a8, .halo = 0 }, glowcap);
        if (actors.rig.waxGlow()) |wax| lights.addGlow(.{ .at = wax.at, .power = 2.7 + 0.35 * @sin(5.1 * g.time), .reach = 2.5, .color = 0xd6f26a, .halo = 0 }, wax.strength);
        if (actors.rig.flask) |held| if (held.kind == .crystal_echo) {
            const gathered = calc.ease(g.actionProgress(), 0.05, @import("hero_action.zig").echo_release);
            lights.addGlow(.{ .at = actors.rig.echoCenter(), .power = 1.5 + 5.5 * gathered, .reach = 2.6 + 2.2 * gathered, .color = 0x7fc4ee, .halo = 0 }, held.opacity);
        };
        for (g.firebolts.constSlice()) |*bolt| {
            const at = bolt.center();
            const shown = effect_visibility.visibleOpacity(g, at, bolt.opacity(), fade, area);
            if (shown <= 0) continue;
            const power = (if (bolt.staff) @as(f32, 4.85) else 3.6) + 9.6 * bolt.burst();
            lights.addGlow(.{ .at = at, .power = power, .reach = 3.4 + 1.5 * bolt.burst(), .color = orb_light, .halo = 0, .casts = true }, shown);
        }
        for (actors.firebombs) |slot| {
            const bomb = slot orelse continue;
            if (bomb.kind != .firebomb) continue;
            const wick = bomb.center.add(bomb.axis.scale(0.23));
            lights.addGlow(.{ .at = wick, .power = 0.85, .reach = 1.7, .color = orb_light, .halo = 0, .casts = false }, bomb.opacity);
        }
        for (actors.fireballs.constSlice()) |fire| {
            const ball = g.fireballs.constSlice()[fire.index];
            lights.addGlow(.{ .at = ball.flight.tip, .power = 3.85 * ball.flare(), .reach = 3.25, .color = orb_light, .halo = 0, .casts = true }, fire.shown);
        }
        for (actors.blasts.items) |blast| {
            const power = 15 * blast.power();
            lights.addGlow(.{ .at = blast.at.add(v(0, 0.55, 0)), .power = power, .reach = 6.5, .color = orb_light, .halo = 0, .casts = true }, blast.shown);
        }
        for (g.shots.constSlice()) |arrow| {
            const charge = arrow.charge orelse continue;
            const shown = charge.strength() * effect_visibility.visibleOpacity(g, arrow.flight.tip, arrow.opacity(), fade, area);
            if (shown == 0) continue;
            const glow = switch (charge.element) {
                .fire => Glow{ .at = arrow.flight.tip, .power = 2.6, .reach = 3, .color = orb_light, .halo = 0, .casts = true },
                .frost => Glow{ .at = arrow.flight.tip, .power = 1.3, .reach = 2.4, .color = frost_light, .halo = 0, .casts = true },
            };
            lights.addGlow(glow, shown);
        }
        for (&actors.fissures) |*slot| if (slot.*) |*crack| {
            for (crack.glows().constSlice()) |glow| lights.addGlow(glow, 1);
        };
        const goo = hazard_art.glows(g, &lights.hazard_visibility);
        for (goo.constSlice()) |glow| lights.addGlow(glow, 1);
        const spores = fungal_art.glows(g, &lights.hazard_visibility.fungi);
        for (spores.constSlice()) |glow| lights.addGlow(glow, 1);
        const pods = pod_art.glows(g, &lights.hazard_visibility.pods);
        for (pods.constSlice()) |glow| lights.addGlow(glow, 1);
    }

    fn keepSeen(items: anytype, partner: anytype, view: water_art.LightView, comptime sees: anytype) usize {
        var kept: usize = 0;
        for (items, 0..) |*item, i| {
            if (!sees(view, item)) continue;
            if (i != kept) {
                items[kept] = item.*;
                if (@TypeOf(partner) != void) partner[kept] = partner[i];
            }
            kept += 1;
        }
        return kept;
    }

    fn glowSeen(view: water_art.LightView, light: *const GlowLight) bool {
        return view.seesSphere(v(light.at.x, light.at.y, light.at.z), light.reach());
    }

    fn pickupSeen(view: water_art.LightView, light: *const rl.Vector4) bool {
        return view.seesSphere(v(light.x, light.y, light.z), pickup_light_reach);
    }

    fn crystalLightSeen(view: water_art.LightView, light: *const rl.Vector4) bool {
        return view.seesSphere(v(light.x, light.y, light.z), crystal_light_reach);
    }

    fn gemSeen(view: water_art.LightView, gem: *const effects_art.ShownCrystal) bool {
        return view.screen.seesRaised(gem.pose.center, crystal_model.height);
    }

    pub fn cullGlows(lights: *PlacedLights, view: water_art.LightView) void {
        lights.glows.len = keepSeen(lights.glows.slice(), {}, view, glowSeen);
    }

    pub fn cullPickups(lights: *PlacedLights, view: water_art.LightView) void {
        lights.pickups.len = keepSeen(lights.pickups.slice(), lights.pickup_colors.slice(), view, pickupSeen);
        lights.pickup_colors.len = lights.pickups.len;
    }

    pub fn cullCrystals(lights: *PlacedLights, view: water_art.LightView) void {
        lights.crystal_lights.len = keepSeen(lights.crystal_lights.slice(), {}, view, crystalLightSeen);
        lights.crystals.len = keepSeen(lights.crystals.slice(), {}, view, gemSeen);
    }

    fn addPickup(lights: *PlacedLights, light: rl.Vector4, color: wardrobe.ColorLook) void {
        lights.pickup_colors.add(color);
        lights.pickups.add(light);
    }
};

test "Mother Lantern casts flash shadows from behind cover without revealing her body" {
    var map = try map_format.parse(
        \\version: 5
        \\floor: 36 36
        \\start: 0 10
        \\at: mother_lantern 0 0
        \\at: boulder 0 5 0 1.2
    );
    defer map.deinit();
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    const f = &g.foes[0];
    try std.testing.expectEqual(@as(f32, 0), g.beacon(f, area));
    f.windUpMove(mother_lantern.Move, .flash);
    var peak: f32 = 0;
    var previous: f32 = 0;
    var fading = false;
    for (0..sim_time.ticksOf(f.attack().tell + 1)) |_| {
        g.advanceFoe(f, area);
        var actors = art.Actors.init(&g, area);
        defer actors.deinit();
        try std.testing.expect(actors.foes[0] == null);
        var lights = PlacedLights{};
        defer lights.deinit();
        lights.gather(&g, &actors, null, &.{}, area, false);
        var power: f32 = 0;
        for (lights.glows.constSlice()) |glow| {
            try std.testing.expect(glow.tint.w < 0);
            power += glow.at.w;
        }
        if (power > 0 and power < previous) fading = true;
        peak = @max(peak, power);
        previous = power;
    }
    try std.testing.expect(peak > 180 and fading);
    try std.testing.expectEqual(@as(f32, 0), previous);
    try std.testing.expect(!g.traveler.ailments.blinded.active());
}

test "mushroom glow keeps its dye and sight fade while the burst outlasts its cap" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.fungi.shrooms.appendAssumeCapacity(.{ .pos = v(0, 0, -2), .seed = 1, .fuse = 4, .age = 4, .ended = 0.1 });
    const shroom = &g.fungi.shrooms.constSlice()[0];
    const looks = wardrobe.Looks{ .neruj_crystal = .fromPigment(0xd5608a) };
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    var actors: art.Actors = .none;
    defer actors.deinit();
    var lights = PlacedLights{};
    defer lights.deinit();
    for ([_]f32{ 0, 0.5, 1, 0.5, 0 }, 0..) |shown, i| {
        g.vision.fillRows(0, vision.side, if (i == 1 or i == 2) .white else .blank);
        _ = fade.update(&g.vision, @as(f32, @floatFromInt(i)) * vision.TerrainFade.seconds * 0.5, 1);
        actors.prepare(&g, .{ .fade = &fade, .looks = &looks }, area);
        lights.gather(&g, &actors, &fade, &looks, area, false);
        const lit = lights.hazard_visibility.fungi.shrooms[0];
        try std.testing.expectApproxEqAbs(shown * shroom.shown(), lit.shown, 0.005);
        if (shown > 0) {
            try std.testing.expectEqual(@as(f32, 0), actors.shrooms[0].?.left);
            try std.testing.expectEqual(area.cuts().dyed(shroom.source.fitting, .neruj_crystal, &looks), lit.color);
        } else try std.testing.expect(actors.shrooms[0] == null);
    }
}

test "corruptor bulb light follows the body through both directions of sight fade" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const foe = &g.foes[0];
    foe.* = .spawn(.corruptor, v(0, 0, -2));
    foe.windUp(0);
    foe.setWindupProgress(1);
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    var actors: art.Actors = .none;
    defer actors.deinit();
    var lights = PlacedLights{};
    defer lights.deinit();
    const peak = @import("corruptor.zig").Pose.of(foe, 0, false).power();
    for ([_]f32{ 0, 0.5, 1, 0.5, 0 }, 0..) |shown, i| {
        g.vision.fillRows(0, vision.side, if (i == 1 or i == 2) .white else .blank);
        _ = fade.update(&g.vision, @as(f32, @floatFromInt(i)) * vision.TerrainFade.seconds * 0.5, 1);
        actors.prepare(&g, .{ .fade = &fade }, area);
        lights.gather(&g, &actors, &fade, &.{}, area, false);
        try std.testing.expectApproxEqAbs(shown, actors.visibility[0], 0.005);
        if (shown == 0) {
            try std.testing.expect(actors.foes[0] == null and lights.glows.len == 0);
        } else {
            try std.testing.expectEqual(1, lights.glows.len);
            try std.testing.expectApproxEqAbs(shown * peak, lights.glows.constSlice()[0].at.w, 0.025);
        }
    }
}

test "fireballs and their lights share visibility from launch to full capacity" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const at = g.pos.add(v(0, 1, 0));
    const dir = v(0, 0, 1);
    try g.fireballs.append(.{ .flight = .{ .tip = at, .dir = dir } });
    try g.fireballs.append(.{ .flight = .{ .tip = at, .dir = dir, .distance = 0.15 } });
    var actors = art.Actors.init(&g, area);
    defer actors.deinit();
    var lights = PlacedLights{};
    defer lights.deinit();
    lights.gather(&g, &actors, null, &.{}, area, false);
    try std.testing.expectEqual(1, actors.fireballs.len);
    try std.testing.expectEqual(1, lights.glows.len);
    const fire = actors.fireballs.constSlice()[0];
    try std.testing.expectEqual(1, fire.index);
    try std.testing.expect(fire.shown > 0 and fire.shown < 1);
    const dim = lights.glows.constSlice()[0].at.w;

    g.fireballs.len = 0;
    while (g.fireballs.len < game.fireball_slots) try g.fireballs.append(.{ .flight = .{ .tip = at, .dir = dir, .distance = 1 } });
    var full = art.Actors.init(&g, area);
    defer full.deinit();
    try std.testing.expect(actors.sameCasters(&full));
    lights.gather(&g, &full, null, &.{}, area, false);
    try std.testing.expectEqual(game.fireball_slots, full.fireballs.len);
    try std.testing.expectEqual(game.fireball_slots, lights.glows.len);
    try std.testing.expect(dim > 0 and dim < lights.glows.constSlice()[0].at.w);
}

test "crowded scenes keep every crown and lantern light in the map texture" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const count = g.foes.len / 2;
    for (g.foes[0..count]) |*foe| {
        foe.* = .spawn(.regal_slime, g.pos);
        foe.heal_glow = 1;
    }
    for (g.foes[count..][0..count]) |*foe| {
        foe.* = .spawn(.mother_lantern, g.pos);
        foe.lantern_motion = .init(foe);
    }
    var actors = art.Actors.init(&g, area);
    defer actors.deinit();
    var lights = PlacedLights{};
    defer lights.deinit();
    lights.gather(&g, &actors, null, &.{}, area, false);
    try std.testing.expectEqual(count, lights.crystal_lights.len);
    const width = lights.glows.len * GlowLight.stride;
    try std.testing.expect(width > lighting_map.min_map_width);
    for ([_]usize{ width, 3 * lighting_map.map_wrap }) |longest| {
        const data = try lighting_map.mapTexelsForLights(std.testing.allocator, area, &.{}, .play, longest);
        defer std.testing.allocator.free(data.texels);
        try std.testing.expect(data.row(.glow_light).len >= longest and data.width <= lighting_map.map_wrap);
    }
}
