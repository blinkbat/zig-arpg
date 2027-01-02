const World = @import("world.zig").World;
const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const art = @import("art.zig");
const calc = @import("calc.zig");
const canvas = @import("canvas.zig");
const effect_layer = @import("effect_layer.zig");
const effect_visibility = @import("effect_visibility.zig");
const fungal_art = @import("fungal_hazard_art.zig");
const game = @import("game.zig");
const hazards = @import("lantern_hazards.zig");
const lantern = @import("mother_lantern.zig");
const paper = @import("paper.zig");
const Placing = @import("placing.zig").Placing;
const scenery = @import("scenery.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const sim_time = @import("sim_time.zig");

const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;
const Region = effect_layer.Region;
const Gob = hazards.Gob;
const Puddle = hazards.Puddle;
const Thread = hazards.Thread;
const f = calc.number;
const tau = std.math.tau;
const lerp = std.math.lerp;

const strand_top: f32 = 4.6;
const strand_rest: f32 = 0.06;
const clump = 3;
const clump_reach: f32 = 0.54;
const drop_gap: f32 = 0.68;
const creep: f32 = 0.035;
const drop_count: usize = @intFromFloat(@ceil((strand_top + creep * (Thread.fall + Thread.hang)) / drop_gap));
const damp_reach: f32 = Thread.thickness + arena.actor_radius;
const holds = 5;
const brim = struct {
    const high: f32 = 1.55;
    const reach: f32 = 0.56;
};
const silk_tone: u24 = 0xe1dfcf;
const puddle_height: f32 = 0.45;
const acid_tone = lantern.acid_tone;
const scorch_tone: u24 = 0x21150c;
const steam_tone: u24 = 0xa9b196;
const sludge_tone: u24 = 0x10140a;
const boils = 17;
const spatter = 5;
const splash_drops = 16;
const splash_time: f32 = 0.55;
const plumes = 16;
const steam_rise: f32 = 2;

pub const max_glows = hazards.Hazards.gob_capacity + hazards.Hazards.puddle_capacity;
pub const Glows = std.BoundedArray(paper.Glow, max_glows);

fn puddleTone(color: u24) u24 {
    const gray = calc.toByte(@import("render_target.zig").luma(wardrobe.hexColor(color, 255)));
    return wardrobe.blendHex(color, wardrobe.hexOf(Color.init(gray, gray, gray, 255)), 0.28);
}

const shownAt = effect_visibility.selfLitOpacity;

pub const Visibility = struct {
    const Lit = struct { shown: f32, color: u24 };
    pixel: f32 = 0,
    gobs: [hazards.Hazards.gob_capacity]Lit = undefined,
    puddles: [hazards.Hazards.puddle_capacity]Lit = undefined,
    threads: [hazards.Hazards.thread_capacity]u24 = undefined,
    bonds: u24 = 0,
    fungi: fungal_art.Visibility = .{},
    pods: @import("volatile_spore_art.zig").Visibility = .{},
    breaches: std.StaticBitSet(arena.max_props) = .initEmpty(),
    cracks: [arena.max_props]u24 = undefined,

    pub fn prepare(g: *const game.Game, fade: ?*const vision.TerrainFade, area: *arena.Arena, looks: *const wardrobe.Looks, poses: *const fungal_art.ShroomPoses) Visibility {
        const cuts = area.cuts();
        var result = Visibility{ .fungi = .prepare(g, fade, area, looks, poses), .pods = .prepare(g, fade, area, looks) };
        for (g.hazards.gobs.constSlice(), 0..) |gob, i| result.gobs[i] = .{
            .shown = shownAt(g, gob.pos(), gob.shown(), fade, area),
            .color = lantern.Look.glowOf(looks, cuts, gob.source.fitting),
        };
        for (g.hazards.puddles.constSlice(), 0..) |puddle, i| result.puddles[i] = .{
            .shown = shownAt(g, puddle.pos, puddle.shown(), fade, area),
            .color = puddleTone(lantern.Look.glowOf(looks, cuts, puddle.source.fitting)),
        };
        for (g.hazards.threads.constSlice(), 0..) |thread, i| result.threads[i] = lantern.Look.glowOf(looks, cuts, thread.source.fitting);
        if (g.hazards.held > 0) result.bonds = lantern.Look.glowOf(looks, cuts, g.hazards.held_source.fitting);
        for (area.dropBoulders(), 0..) |*rock, i| {
            if (breach(rock) == 0) continue;
            result.breaches.set(i);
            result.cracks[i] = lantern.Look.glowOf(looks, cuts, rock.crack_source.fitting);
        }
        return result;
    }
};

pub fn glows(g: *const game.Game, visibility: *const Visibility) Glows {
    var out = Glows{};
    for (g.hazards.gobs.constSlice(), 0..) |gob, i| {
        const at = gob.pos();
        const lit = visibility.gobs[i];
        const power = 4.5 * lit.shown;
        if (power > 0) out.appendAssumeCapacity(.{ .at = at, .color = lit.color, .power = power, .reach = 4, .halo = 0.3 });
    }
    for (g.hazards.puddles.constSlice(), 0..) |puddle, i| {
        const lit = visibility.puddles[i];
        const power = (1.2 + 0.2 * @sin(g.time * 3.1 + puddle.seed)) * lit.shown;
        if (power > 0) out.appendAssumeCapacity(.{ .at = puddle.pos.add(v(0, puddle_height, 0)), .color = lit.color, .power = power, .reach = 3.6, .halo = 0 });
    }
    return out;
}

const Ink = struct {
    pixel: f32,
    color: u24,
    acid: u24 = acid_tone,
    forward: V,
    across: V,

    fn at(ink: Ink, level: f32, alpha: f32) Color {
        return wardrobe.hexColor(lantern.glowColor(ink.color, level), calc.toByte(alpha));
    }

    fn bile(ink: Ink, level: f32, alpha: f32) Color {
        return wardrobe.hexColor(lantern.glowColor(wardrobe.blendHex(ink.color, ink.acid, 0.5), level), calc.toByte(alpha));
    }

    fn sludge(ink: Ink, heat: f32, alpha: f32) Color {
        return wardrobe.hexColor(wardrobe.blendHex(sludge_tone, wardrobe.blendHex(ink.color, ink.acid, 0.7), heat), calc.toByte(alpha));
    }

    fn silk(ink: Ink, level: f32, alpha: f32) Color {
        return wardrobe.hexColor(paper.tintHex(wardrobe.blendHex(silk_tone, ink.color, 0.22), level), calc.toByte(alpha));
    }
};

pub fn draw(g: *const game.Game, actors: *const art.Actors, visibility: *const Visibility, area: *arena.Arena, forward: V, region: ?*const Region) void {
    const h = &g.hazards;
    if (visibility.breaches.count() == 0 and h.gobs.len + h.puddles.len + h.threads.len == 0 and h.held == 0) return;
    canvas.texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
    defer canvas.texCoord(0, 0);
    var ink = Ink{ .color = 0, .pixel = visibility.pixel, .forward = forward, .across = effect_layer.facing(forward).x };
    var breaches = visibility.breaches.iterator(.{});
    while (breaches.next()) |i| {
        const boulder = &area.dropBoulders()[i];
        const pose = actors.boulderPoses()[i];
        const heat = breach(boulder) * pose.opacity;
        const box = boulder.prop.box;
        if (heat == 0 or !effect_layer.reachesRegion(region, .{ .center = v(box.x, 0.5 * (box.bottom + box.top), box.z), .radius = 1.6 * (box.top - box.bottom) })) continue;
        ink.color = visibility.cracks[i];
        scenery.crackedBoulder(boulder.seed, boulder.round, scenery.fissuresShown(boulder.brittle, boulder.cracks), BreachSink{ .placing = boulder.placing, .model = pose.transform.?, .heat = heat, .ink = ink });
    }
    var pool = ink;
    pool.acid = puddleTone(acid_tone);
    inline for (.{ .surface, .steam }) |pass| {
        for (h.puddles.constSlice(), 0..) |puddle, i| {
            const lit = visibility.puddles[i];
            if (lit.shown == 0 or !effect_layer.reachesRegion(region, .{ .center = puddle.pos.add(v(0, 0.5 * steam_rise, 0)), .radius = Puddle.radius + steam_rise })) continue;
            pool.color = lit.color;
            const surface = Surface.at(area, puddle.pos);
            if (pass == .surface) drawPuddle(puddle, g.time, lit.shown, pool, &surface) else drawSteam(puddle, g.time, lit.shown, pool, &surface);
        }
    }
    for (h.gobs.constSlice(), 0..) |gob, i| {
        const at = gob.pos();
        const lit = visibility.gobs[i];
        if (lit.shown == 0 or !effect_layer.reachesRegion(region, .{ .center = at, .radius = 2 })) continue;
        ink.color = lit.color;
        drawGob(gob, lit.shown, ink);
    }
    for (h.threads.constSlice(), 0..) |thread, i| {
        const tall = 0.5 * strand_top;
        if (!effect_layer.reachesRegion(region, .{ .center = thread.pos.add(v(0, tall, 0)), .radius = tall + 0.6 })) continue;
        const shown = effect_visibility.visibleOpacity(g, thread.pos, thread.shown(), actors.fade, area);
        ink.color = visibility.threads[i];
        if (shown > 0) drawThread(thread, g.time, shown, ink, area);
    }
    ink.color = visibility.bonds;
    if (h.held > 0) drawBonds(h, g.pos, g.time, ink);
}

fn breach(boulder: *const arena.DropBoulder) f32 {
    return if (boulder.cracks == 0) 0 else 1 - calc.ease(boulder.crack_age, 0.15, 1.5);
}

const BreachSink = struct {
    placing: Placing,
    model: rl.Matrix,
    heat: f32,
    ink: Ink,

    pub fn face(_: BreachSink, _: wardrobe.Part, _: V, _: V, _: V, _: Color) void {}

    pub fn seam(s: BreachSink, a: V, b: V, c: V, d: V) void {
        var q = [_]V{ a, b, c, d };
        for (&q) |*p| p.* = rl.math.vector3Transform(s.placing.apply(p.*), s.model);
        canvas.quad(q[0], q[1], q[2], q[3], s.ink.at(1, s.heat));
    }
};

const rim_sides = 24;

const Surface = struct {
    area: *const arena.Arena,
    deck: ?arena.bridge.Pose = null,

    fn at(area: *const arena.Arena, pos: V) Surface {
        for (area.bridges()) |*span| {
            const y = span.support(pos.x, pos.z, pos.y) orelse continue;
            if (span.form == .planks) {
                const planks = span.form.planks;
                const t = span.local(pos.x, pos.z).y / span.run;
                const bow = planks.bow(t);
                const rest = y + planks.flex * bow;
                if (@abs(rest - pos.y) > arena.bridge.max_flex * bow + arena.touch_eps) continue;
            } else if (@abs(y - pos.y) > arena.touch_eps) continue;
            return .{ .area = area, .deck = .of(span.*, 1) };
        }
        return .{ .area = area };
    }

    fn point(s: *const Surface, x: f32, z: f32, lift: f32) V {
        if (s.deck) |*pose| {
            const span = &pose.span;
            const local = span.local(x, z);
            if (local.y >= 0 and local.y <= span.run) {
                const t = local.y / span.run;
                const w = span.widthAt(t);
                const across = std.math.clamp(local.x, -w, w);
                if (span.form == .planks) return span.deck(across, t).add(v(0, arena.floor_y + lift, 0));
                return pose.point(across, 0, t).add(v(0, lift, 0));
            }
        }
        return v(x, s.area.floorAt(x, z) + lift, z);
    }
};

fn rim(puddle: Puddle, share: f32, clock: f32, lift: f32, surface: *const Surface) [rim_sides]V {
    var points: [rim_sides]V = undefined;
    for (&points, 0..) |*at, i| {
        const angle = tau * f(i) / rim_sides;
        const lobes = 0.07 * @sin(3 * angle + puddle.seed) + 0.05 * @sin(5 * angle - 2 * puddle.seed) + 0.03 * @sin(8 * angle + 3 * puddle.seed) + 0.025 * @sin(4 * angle + 5 * clock);
        const reach = puddle.size() * share * (0.96 + lobes);
        const x = puddle.pos.x + @sin(angle) * reach;
        const z = puddle.pos.z + @cos(angle) * reach;
        at.* = surface.point(x, z, lift);
    }
    return points;
}

fn fill(center: V, points: []const V, middle: Color, edge: Color) void {
    rl.gl.rlBegin(rl.gl.rl_triangles);
    defer rl.gl.rlEnd();
    for (points, 0..) |a, i| {
        paper.colorVertex(center, middle);
        paper.colorVertex(a, edge);
        paper.colorVertex(points[(i + 1) % points.len], edge);
    }
}

fn band(inner: []const V, outer: []const V, near: Color, far: Color) void {
    rl.gl.rlBegin(rl.gl.rl_triangles);
    defer rl.gl.rlEnd();
    for (0..inner.len) |i| {
        const k = (i + 1) % inner.len;
        for ([_]struct { V, Color }{ .{ inner[i], near }, .{ outer[i], far }, .{ outer[k], far }, .{ inner[i], near }, .{ outer[k], far }, .{ inner[k], near } }) |corner| paper.colorVertex(corner[0], corner[1]);
    }
}

const PoolColors = struct {
    edge: Color,
    lip: Color,
    base: Color,
    core: Color,

    fn of(ink: Ink, shown: f32, pulse: f32) PoolColors {
        return .{
            .edge = ink.sludge(0.6, 0.91 * shown),
            .lip = ink.sludge(0.16, 0.80 * shown),
            .base = ink.sludge(0.26, 0.76 * shown),
            .core = ink.sludge(0.36 + 0.14 * pulse, 0.45 * shown),
        };
    }
};

fn drawPuddle(puddle: Puddle, clock: f32, shown: f32, ink: Ink, surface: *const Surface) void {
    const pulse = 0.5 + 0.5 * @sin(clock * 3.1 + puddle.seed);
    const skin = rim(puddle, 1, clock, 0.012, surface);
    const scorch = rim(puddle, 1.2, 0, 0.010, surface);
    const lip = rim(puddle, 0.9, clock, 0.016, surface);
    const core = rim(puddle, 0.6, 1.7 * clock + 2, 0.020, surface);
    const center = surface.point(puddle.pos.x, puddle.pos.z, 0.022);
    const char = wardrobe.hexColor(scorch_tone, calc.toByte(0.75 * shown));
    band(&skin, &scorch, char, char.fade(0));
    const colors = PoolColors.of(ink, shown, pulse);
    band(&lip, &skin, colors.lip, colors.edge);
    fill(center, &lip, colors.base, colors.lip);
    fill(center, &core, colors.core, colors.lip.fade(0));
    for (0..boils) |i| drawBoil(Boil.of(puddle, i, clock), surface, shown, ink);
    if (puddle.age < splash_time) drawSplash(puddle, center, shown, ink);
}

const Boil = struct {
    const bursts_at: f32 = 0.66;

    at: V,
    size: f32,
    phase: f32,
    grain: usize,

    fn of(puddle: Puddle, i: usize, clock: f32) Boil {
        const turns = clock * lerp(1.1, 2.1, calc.scatter(i + 11)) + 7 * calc.scatter(i + 29) + puddle.seed;
        const grain = 31 * i + 17 * @as(usize, @intFromFloat(@mod(turns, 997)));
        const bearing = tau * calc.scatter(grain);
        const spot = calc.scatter(grain + 13);
        const size = lerp(0.05, 0.31, spot * spot);
        const reach = @max(0, puddle.size() * 0.9 - size) * @sqrt(calc.scatter(grain + 7));
        return .{
            .at = puddle.pos.add(v(@sin(bearing) * reach, 0, @cos(bearing) * reach)),
            .size = size,
            .phase = turns - @floor(turns),
            .grain = grain,
        };
    }
};

fn drawBoil(boil: Boil, surface: *const Surface, shown: f32, ink: Ink) void {
    const base = surface.point(boil.at.x, boil.at.z, 0.022);
    const burst = calc.ramp(boil.phase, Boil.bursts_at, 1);
    if (burst == 0) {
        const swell = calc.ease(boil.phase, 0, Boil.bursts_at);
        const size = boil.size * swell * (1 + 0.1 * swell * @sin(46 * boil.phase + f(boil.grain)));
        if (size < 0.01) return;
        glob(base.add(v(0, 0.35 * size, 0)), size, v(0, 0, 0), f(boil.grain), ink.sludge(lerp(0.3, 1, swell * swell), shown), ink.forward);
        return;
    }
    var rings: [3][10]V = undefined;
    const reach = boil.size * (0.9 + 1.1 * burst);
    for (&rings, [_]f32{ 0.6, 0.85, 1.05 }) |*ring, share| for (ring, 0..) |*at, i| {
        const angle = tau * f(i) / ring.len;
        at.* = surface.point(boil.at.x + @sin(angle) * reach * share, boil.at.z + @cos(angle) * reach * share, 0.026);
    };
    const fade = shown * (1 - burst);
    band(&rings[0], &rings[1], ink.bile(0.8, 0), ink.bile(0.8, 0.8 * fade));
    band(&rings[1], &rings[2], ink.bile(0.8, 0.8 * fade), ink.bile(0.8, 0));
    const toss = 0.16 + 1.7 * boil.size;
    for (0..spatter) |i| {
        const angle = tau * (f(i) + calc.scatter(boil.grain + i)) / spatter;
        const out = boil.size * (0.5 + 1.5 * burst);
        const up = toss * (0.6 + 0.4 * calc.scatter(boil.grain + i + 40)) * calc.parabola(burst);
        glob(base.add(v(@sin(angle) * out, up, @cos(angle) * out)), (0.02 + 0.13 * boil.size) * (1 - 0.6 * burst), v(@sin(angle), 2 - 4 * burst, @cos(angle)), f(i), ink.bile(0.7, shown), ink.forward);
    }
}

fn drawSplash(puddle: Puddle, center: V, shown: f32, ink: Ink) void {
    const t = puddle.age / splash_time;
    for (0..splash_drops) |i| {
        const grain = i + @as(usize, @intFromFloat(100 * puddle.seed));
        const angle = tau * (f(i) + 0.8 * calc.scatter(grain)) / splash_drops;
        const speed = lerp(0.5, 1.5, calc.scatter(grain + 20));
        const high = lerp(0.5, 1.3, calc.scatter(grain + 50));
        const at = center.add(v(@sin(angle) * speed * t, high * calc.parabola(t), @cos(angle) * speed * t));
        const size = lerp(0.05, 0.12, calc.scatter(grain + 70)) * (1 - 0.5 * t);
        glob(at, size, v(@sin(angle) * speed, 4 * high * (1 - 2 * t), @cos(angle) * speed), f(i), ink.bile(0.66, shown * (1 - calc.ease(t, 0.8, 1))), ink.forward);
    }
}

fn drawSteam(puddle: Puddle, clock: f32, shown: f32, ink: Ink, surface: *const Surface) void {
    const surge = 1 - calc.ease(puddle.age, 0.2, 1.6);
    const center = surface.point(puddle.pos.x, puddle.pos.z, -arena.floor_y);
    for (0..plumes) |i| {
        const turns = clock * lerp(0.42, 0.7, calc.scatter(i + 5)) + f(i) / plumes + puddle.seed;
        const t = turns - @floor(turns);
        const grain = 23 * i + 11 * @as(usize, @intFromFloat(@mod(turns, 997)));
        const bearing = tau * calc.scatter(grain);
        const reach = 0.75 * puddle.size() * @sqrt(calc.scatter(grain + 3));
        const curl = 0.16 * t * @sin(5 * t + f(i));
        const base = surface.point(puddle.pos.x + @sin(bearing) * reach, puddle.pos.z + @cos(bearing) * reach, -arena.floor_y);
        const at = base.lerp(center, 0.35 * t).add(v(curl, 0.12 + steam_rise * t * (1 + 0.5 * surge), 0.6 * curl));
        const size = lerp(0.14, 0.52, @sqrt(t)) * (1 + 0.35 * surge);
        steam(at, size, shown * calc.window(t, 0, 0.14, 0.3, 1) * lerp(0.5, 0.75, surge), t, ink);
    }
}

fn steam(at: V, size: f32, alpha: f32, cooled: f32, ink: Ink) void {
    const hue = wardrobe.blendHex(wardrobe.blendHex(steam_tone, ink.color, 0.3), steam_tone, cooled);
    halo_(at, size, wardrobe.hexColor(hue, calc.toByte(alpha)), ink);
}

fn glob(center: V, radius: f32, velocity: V, seed: f32, color: Color, forward: V) void {
    effect_layer.paintDroplet(center, radius, velocity, seed, color, forward);
}

fn halo_(at: V, size: f32, color: Color, ink: Ink) void {
    const up = rl.math.vector3CrossProduct(ink.across, ink.forward).scale(size);
    effect_layer.paintHalo(at, ink.across.scale(size), up, color, ink.forward, null);
}

const Spit = struct {
    const Ring = [9]V;
    const profile = [_]struct { along: f32, width: f32 }{
        .{ .along = 1, .width = 0 },
        .{ .along = 0.66, .width = 0.76 },
        .{ .along = 0, .width = 1 },
        .{ .along = -0.31, .width = 0.85 },
        .{ .along = -0.62, .width = 0.38 },
        .{ .along = -0.84, .width = 0.14 },
        .{ .along = -1, .width = 0 },
    };

    rings: [profile.len]Ring,
    seconds: f32,
    side: V,

    fn of(gob: Gob) Spit {
        const velocity = gob.velocity();
        const speed = velocity.length();
        const axis = if (speed < 0.001) v(0, -1, 0) else velocity.scale(1 / speed);
        const side = calc.leftXZ(calc.directionOrFacing(velocity, v(0, 0, 1)));
        const up = axis.crossProduct(side);
        const pulse = @sin(17 * gob.age + gob.seed);
        const stretch = 0.8 + 0.08 * pulse;
        const seconds = @min(0.105, stretch / @max(speed, 1));
        var shape = Spit{ .rings = undefined, .seconds = seconds, .side = side };
        for (profile, &shape.rings) |section, *ring| {
            const offset = section.along;
            var past = gob;
            past.age += @min(gob.age, seconds) * @min(0, offset);
            const at = past.pos().add(axis.scale(Gob.radius * @max(0, offset)));
            const width = Gob.radius * section.width;
            ring.* = paper.section(9, at, side, up, width, width * (0.94 - 0.05 * pulse));
        }
        return shape;
    }
};

fn drawGob(gob: Gob, shown: f32, ink: Ink) void {
    const spit = Spit.of(gob);
    for ([_]f32{ 1.52, 1.19 }, [_]f32{ -1, 1 }) |lag, side| {
        var past = gob;
        past.age -= lag * spit.seconds;
        const fade = shown * calc.ease(past.age, 0, 0.06);
        if (fade == 0) continue;
        const at = past.pos().add(spit.side.scale(side * 0.11)).add(v(0, -0.09 * lag, 0));
        steam(at.add(v(0, 0.19, 0)), 0.23 * lag, 0.21 * fade, lag - 1, ink);
        glob(at, 0.09 / lag, past.velocity().scale(0.55), gob.seed + side, ink.bile(0.51, 0.8 * fade), ink.forward);
    }
    const colors = [_]Color{
        ink.bile(0.52, shown),         ink.bile(0.64, shown),
        ink.bile(0.56, 0.97 * shown),  ink.sludge(0.89, 0.94 * shown),
        ink.sludge(0.7, 0.86 * shown), ink.bile(0.48, 0.68 * shown),
        ink.bile(0.42, 0),
    };
    for (1..spit.rings.len) |i| band(&spit.rings[i - 1], &spit.rings[i], colors[i - 1], colors[i]);
}

const Line = struct {
    root: V,
    rest: f32,
    phase: f32,
    slack: f32,

    fn of(thread: Thread, k: usize) Line {
        const turn = thread.seed + f(k) * calc.golden_angle;
        const grain = @as(usize, @intFromFloat(100 * thread.seed)) + 17 * k;
        const reach = if (k == 0) 0 else lerp(0.36, clump_reach, calc.scatter(grain));
        return .{
            .root = thread.pos.add(v(@sin(turn) * reach, 0, @cos(turn) * reach)),
            .rest = if (k == 0) strand_rest else lerp(0.35, 2.7, calc.scatter(grain + 5)),
            .phase = thread.seed + 0.8 * f(k),
            .slack = calc.ease(thread.gone orelse 0, 0, Thread.wither),
        };
    }

    fn branch(l: Line, spine: Line, high: f32, low: f32, clock: f32) V {
        const t = calc.ramp(high, low, strand_top);
        return spine.at(high, clock).lerp(l.at(high, clock), t * (1.65 - 0.65 * t));
    }

    fn at(l: Line, high: f32, clock: f32) V {
        const loose = 1 - high / strand_top;
        const drift = 0.06 * loose * (1 + 2.4 * l.slack);
        const curl = 0.28 * l.slack * loose;
        return l.root.add(v(
            drift * @sin(clock * 0.8 + l.phase + 1.2 * loose) + curl * @sin(l.phase),
            high * (1 - 0.2 * l.slack * loose),
            drift * @cos(clock * 0.6 + 2 * l.phase + 1.5 * loose) + curl * @cos(l.phase),
        ));
    }
};

const Stroke = struct {
    inner: f32,
    outer: f32,
    coverage: f32,

    fn init(width: f32, pixel: f32) Stroke {
        const span = @max(width, pixel);
        return .{ .inner = 0.5 * (span - pixel), .outer = 0.5 * (span + pixel), .coverage = width / span };
    }

    fn peak(s: Stroke, color: Color) Color {
        var result = color;
        result.a = calc.fadeByte(color.a, s.coverage);
        return result;
    }
};

fn ribbon(a: V, b: V, left: V, right: V, a0: Color, b0: Color, a1: Color, b1: Color) void {
    paper.colorVertex(a.add(left), a0);
    paper.colorVertex(b.add(left), b0);
    paper.colorVertex(b.add(right), b1);
    paper.colorVertex(a.add(left), a0);
    paper.colorVertex(b.add(right), b1);
    paper.colorVertex(a.add(right), a1);
}

fn strand(a: V, b: V, width: f32, from: Color, to: Color, ink: Ink) void {
    if (from.a == 0 and to.a == 0) return;
    const stroke = Stroke.init(width, ink.pixel);
    const side = b.subtract(a).crossProduct(ink.forward).normalize();
    const inner = side.scale(stroke.inner);
    const outer = side.scale(stroke.outer);
    const ca = stroke.peak(from);
    const cb = stroke.peak(to);
    rl.gl.rlBegin(rl.gl.rl_triangles);
    defer rl.gl.rlEnd();
    if (stroke.inner > 0) ribbon(a, b, inner.scale(-1), inner, ca, cb, ca, cb);
    if (ink.pixel > 0) {
        ribbon(a, b, outer.scale(-1), inner.scale(-1), from.fade(0), to.fade(0), ca, cb);
        ribbon(a, b, inner, outer, ca, cb, from.fade(0), to.fade(0));
    }
}

fn tear(at: V, along: V, width: f32, length: f32, shown: f32, ink: Ink) void {
    if (shown <= 0) return;
    const radius = 0.7 * width;
    const side = along.crossProduct(ink.forward).normalize().scale(@max(radius, ink.pixel));
    const up = along.normalize().scale(@max(length, 4 * ink.pixel));
    const outline = [_]V{ at.add(up.scale(0.66)), at.add(side), at.subtract(up.scale(0.34)), at.subtract(side) };
    fill(at, &outline, ink.silk(1.1, shown * radius / @max(radius, ink.pixel)), ink.silk(0.62, 0));
}

fn drawThread(thread: Thread, clock: f32, shown: f32, ink: Ink, area: *arena.Arena) void {
    const glint = thread.glinting();
    const down = thread.dropped();
    drawDamp(thread, lerp(1, 0.85, down) * shown, ink, area);
    if (glint > 0) {
        const run = calc.ramp(thread.age, 0, Thread.glint);
        const line = Line.of(thread, 0);
        const head = lerp(strand_top, strand_rest, run);
        const light = glint * shown;
        const steps = 8;
        for (0..steps) |i| {
            const from = @min(strand_top, head + 1.75 * f(i + 1) / steps);
            const to = @min(strand_top, head + 1.75 * f(i) / steps);
            if (to == from) break;
            strand(line.at(from, clock), line.at(to, clock), 0.055, ink.silk(1, light * (1 - f(i + 1) / steps)), ink.silk(1, light * (1 - f(i) / steps)), ink);
        }
        tear(line.at(head, clock), v(0, 1, 0), 0.09, 0.24, light, ink);
    }
    if (down == 0) return;
    const spine = Line.of(thread, 0);
    for (0..clump) |k| {
        const line = Line.of(thread, k);
        const low = lerp(strand_top, line.rest, down);
        const length = strand_top - low;
        const width: f32 = if (k == 0) 0.058 else 0.036;
        const alpha = shown * @as(f32, if (k == 0) 0.86 else 0.44);
        const spans = 10;
        var from = strand_top;
        var a = if (k == 0) spine.at(from, clock) else line.branch(spine, from, low, clock);
        for (0..spans) |i| {
            const to = strand_top - length * f(i + 1) / spans;
            const b = if (k == 0) spine.at(to, clock) else line.branch(spine, to, low, clock);
            strand(a, b, width, ink.silk(0.9, alpha * risen(from)), ink.silk(0.9, alpha * risen(to)), ink);
            a = b;
            from = to;
        }
        if (k != 0) {
            const t = 0.42 + 0.11 * @sin(line.phase);
            const high = low + t * length;
            const color = ink.silk(0.88, alpha * risen(high));
            scallop(line.branch(spine, high, low, clock), spine.at(high + 0.04 * length, clock), 0.19 * down, 0.034, color, ink);
            continue;
        }
        const end = line.at(low, clock);
        const along = line.at(low + 0.05, clock).subtract(end);
        tear(end, along, 0.081, 0.20, alpha * risen(low), ink);
        const grain = @as(usize, @intFromFloat(100 * thread.seed));
        for (0..drop_count) |i| {
            const gap = dropHeight(grain, i, thread.age);
            if (gap >= length) break;
            if (gap <= 0) continue;
            const high = low + gap;
            const size = lerp(0.6, 1.3, calc.scatter(grain + i + 233));
            const here = line.at(high, clock);
            const wet = shown * risen(high) * calc.ease(gap, 0, drop_gap);
            tear(here, line.at(high + 0.05, clock).subtract(here), 0.038 * size, 0.09 * size, wet, ink);
        }
    }
}

fn dropHeight(grain: usize, index: usize, age: f32) f32 {
    return (f(index) + 0.6 + 0.7 * calc.scatter(grain + index)) * drop_gap - creep * (age - Thread.glint);
}

fn risen(high: f32) f32 {
    return calc.ease(strand_top - high, 0, 1.6);
}

fn drawDamp(thread: Thread, shown: f32, ink: Ink, area: *arena.Arena) void {
    if (shown == 0) return;
    const surface = Surface.at(area, thread.pos);
    const center = surface.point(thread.pos.x, thread.pos.z, 0.024);
    const sides = 20;
    var inner: [sides]V = undefined;
    var outer: [sides]V = undefined;
    for (&inner, &outer, 0..) |*near, *far, i| {
        const angle = tau * f(i) / sides;
        const reach = damp_reach * (1 + 0.1 * @sin(2 * angle + thread.seed) + 0.08 * @sin(3 * angle + 3 * thread.seed) + 0.05 * @cos(5 * angle - thread.seed));
        const x = thread.pos.x + @sin(angle) * reach;
        const z = thread.pos.z + @cos(angle) * reach;
        far.* = surface.point(x, z, 0.02);
        near.* = center.lerp(far.*, 0.68);
    }
    const wet = ink.silk(0.8, 0.32 * shown);
    fill(center, &inner, ink.silk(0.52, 0.68 * shown), wet);
    band(&inner, &outer, wet, wet.fade(0));
    for (&inner, 0..) |a, i| {
        const b = inner[(i + 1) % sides];
        const phase = thread.seed + 2 * tau * f(i) / sides;
        const shine = shown * calc.ease(@sin(phase), 0.38, 1);
        const next = shown * calc.ease(@sin(phase + 2 * tau / f(sides)), 0.38, 1);
        strand(a, b, 0.025, ink.silk(1, shine), ink.silk(1, next), ink);
    }
}

const Web = struct {
    hero: V,
    shown: f32,
    jerk: f32,
    clock: f32,
    ink: Ink,

    fn init(hero: V, shown: f32, tug: f32, clock: f32, ink: Ink) Web {
        const jerk = 0.055 * tug * @sin(tau * (1 - tug));
        return .{ .hero = hero, .shown = shown, .jerk = jerk, .clock = clock, .ink = ink };
    }

    fn body(w: Web, angle: f32, high: f32) V {
        const outline = [_][2]f32{ .{ 0.02, 0.24 }, .{ 0.24, 0.35 }, .{ 0.50, 0.49 }, .{ 0.95, 0.46 }, .{ 1.34, 0.38 } };
        var reach: f32 = outline[0][1];
        for (outline[0 .. outline.len - 1], outline[1..]) |a, b| {
            if (high > a[0]) reach = lerp(a[1], b[1], calc.ramp(high, a[0], b[0]));
        }
        reach = reach * lerp(1.4, 1, w.shown) + 0.3 * w.jerk * @sin(9 * high);
        return w.hero.add(v(@sin(angle) * reach, @max(0.03, high), @cos(angle) * reach));
    }

    fn turn(k: usize) f32 {
        return tau * (f(k) + 0.48 * calc.scatter(k + 61)) / holds;
    }

    fn grip(k: usize) f32 {
        return lerp(0.88, 1.24, calc.scatter(k + 73));
    }

    fn spoke(w: Web, k: usize, t: f32) V {
        return w.body(turn(k) + 0.55 * (1 - t), lerp(0.12, grip(k), t));
    }

    fn hold(w: Web, k: usize, t: f32) V {
        const high = lerp(grip(k), strand_top, t);
        const root = w.spoke(k, 1).subtract(w.hero);
        const inner = calc.lengthXZ(root);
        const over = calc.ease(t, 0, 0.09) * (1 - calc.ease(@abs(high - brim.high), 0.1, 1.5));
        const reach = @max(lerp(inner, lerp(0.35, 0.8, calc.scatter(k + 87)), t), lerp(inner, brim.reach, over));
        const phase = 5 * t + f(k);
        const shiver = (0.012 * @sin(7 * w.clock + phase) + w.jerk * @sin(phase)) * calc.arch(t);
        return w.hero.add(v(@sin(turn(k)) * reach + shiver, high, @cos(turn(k)) * reach + 0.7 * shiver));
    }
};

fn scallop(a: V, b: V, sag: f32, width: f32, color: Color, ink: Ink) void {
    const steps = 5;
    var last = a;
    for (1..steps + 1) |i| {
        const t = f(i) / steps;
        const at = a.lerp(b, t).subtract(v(0, sag * calc.arch(t), 0));
        strand(last, at, width, color, color, ink);
        last = at;
    }
}

fn drawBonds(h: *const hazards.Hazards, hero: V, clock: f32, ink: Ink) void {
    const w = Web.init(hero, h.held, h.tug, clock, ink);
    for (0..holds) |k| {
        const next = (k + 1) % holds;
        const bright = ink.silk(0.94, 0.85 * w.shown);
        const steps = 8;
        for (0..steps) |i| {
            strand(w.spoke(k, f(i) / steps), w.spoke(k, f(i + 1) / steps), 0.047, bright, bright, ink);
        }
        for ([_]f32{ 0.39, 0.86 }) |level| {
            var last = w.spoke(k, level);
            const sag = lerp(0.08, 0.18, calc.scatter(k + 900));
            const color = ink.silk(0.91, 0.72 * w.shown);
            for (1..steps + 1) |i| {
                const t = f(i) / steps;
                const angle = lerp(Web.turn(k), Web.turn(next) + @as(f32, if (next == 0) tau else 0), t);
                const high = lerp(0.12, lerp(Web.grip(k), Web.grip(next), t), level);
                const at = w.body(angle + 0.55 * (1 - level), high - sag * calc.arch(t));
                strand(last, at, 0.037, color, color, ink);
                last = at;
            }
        }
        const pieces = 12;
        for (0..pieces) |i| {
            const from = f(i) / pieces;
            const to = f(i + 1) / pieces;
            const a = 0.64 * w.shown * (1 - calc.ease(from, 0.15, 1));
            const b = 0.64 * w.shown * (1 - calc.ease(to, 0.15, 1));
            strand(w.hold(k, from), w.hold(k, to), lerp(0.042, 0.018, from), ink.silk(0.9, a), ink.silk(0.9, b), ink);
        }
        scallop(w.hold(k, 0.29), w.hold(next, 0.29), 0.2, 0.032, ink.silk(0.86, 0.5 * w.shown), ink);
        tear(w.hold(k, 0.29), v(0, 1, 0), 0.045, 0.095, 0.75 * w.shown, ink);
    }
}

test "Lantern hazard marks stay on the tapered deck and off the trench floor" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    area.fellBridge(1);
    _ = area.advanceBridges(arena.bridge.fall_time);
    const span = area.bridges()[1];
    const deck = span.deck(0, 0.5);
    const surface = Surface.at(area, deck);
    const puddle = Puddle{ .pos = deck, .age = 1, .seed = 1 };
    for (rim(puddle, 1, 0, 0.012, &surface)) |p| {
        const local = span.local(p.x, p.z);
        try std.testing.expect(@abs(local.x) <= span.widthAt(local.y / span.run) + arena.touch_eps);
        try std.testing.expectApproxEqAbs(deck.y + arena.floor_y + 0.012, p.y, arena.touch_eps);
    }
    const below = Surface.at(area, area.grounded(deck));
    try std.testing.expectEqual(area.floorAt(deck.x, deck.z), below.point(deck.x, deck.z, 0).y);
    try std.testing.expect(span.rebound > 0);
    _ = area.advanceBridges(span.rebound / 2);
    const raised = Surface.at(area, deck);
    const mesh = arena.bridge.Pose.of(area.bridges()[1], 1);
    try std.testing.expect(mesh.point(0, 0, 0.5).y > deck.y);
    try std.testing.expectApproxEqAbs(mesh.point(0, 0, 0.5).y, raised.point(deck.x, deck.z, 0).y, arena.touch_eps);
}

test "Lantern marks stay on a sagging bridge as the planks flex" {
    var map = try map_bundle.loadBundled(map_bundle.plank_bridges_fixture);
    defer map.deinit();
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    const span = for (area.bridges()) |*s| {
        if (s.form == .planks and s.form.planks.sag > 0) break s;
    } else return error.MissingSaggingBridge;
    const spot = span.deck(0, 0.5);
    area.bridgeFootfall(spot);
    _ = area.advanceBridges(0.04);
    try std.testing.expect(span.form.planks.flex > 0);
    const mark = Surface.at(area, spot);
    try std.testing.expect(mark.deck != null);
    try std.testing.expectApproxEqAbs(arena.floor_y + span.height(0.5), mark.point(spot.x, spot.z, 0).y, arena.touch_eps);
    try std.testing.expect(Surface.at(area, area.grounded(spot)).deck == null);
}

test "silk keeps its total opacity across pixels as the camera moves" {
    for ([_]f32{ 240, 480, 720, 1080 }) |height| {
        const pixel = @import("play_camera.zig").height / height;
        for ([_]f32{ 0.018, 0.034, 0.047, 0.058 }) |width| {
            const stroke = Stroke.init(width, pixel);
            const peak = calc.fromByte(stroke.peak(.white).a);
            for (0..17) |step| {
                const offset = pixel * f(step) / 16;
                var total: f32 = 0;
                for (0..12) |i| {
                    const distance = @abs((f(i) - 5) * pixel - offset);
                    total += peak * (1 - calc.ramp(distance, stroke.inner, stroke.outer));
                }
                try std.testing.expectApproxEqAbs(width / pixel, total, 0.002);
            }
            try std.testing.expectEqual(@as(u8, 0), stroke.peak(.blank).a);
        }
    }
}

test "drops keep their order and slide toward the tip through the fall and hang" {
    const tick = @import("sim_time.zig").tick;
    for (0..clump) |k| {
        const grain = 47 * k;
        for ([_]f32{ Thread.glint, Thread.landed - tick, Thread.landed, Thread.landed + Thread.hang }) |age| {
            for (0..drop_count) |i| {
                const gap = dropHeight(grain, i, age);
                try std.testing.expect(dropHeight(grain, i + 1, age) - gap > 0.29 * drop_gap);
                try std.testing.expectApproxEqAbs(creep * tick, gap - dropHeight(grain, i, age + tick), 0.000001);
            }
            try std.testing.expect(dropHeight(grain, drop_count, age) > strand_top);
        }
    }
}

test "a tug moves the holding lines smoothly even late in the fight" {
    const ink = Ink{ .pixel = 0.017, .color = silk_tone, .forward = v(0, 0, -1), .across = v(1, 0, 0) };
    const hero = v(0, 0, 0);
    for (0..holds) |k| {
        var last = Web.init(hero, 1, 1, 600, ink).hold(k, 0.5);
        for (1..28) |step| {
            const tug = 1 - f(step) / 27;
            const web = Web.init(hero, 1, tug, 600 + f(step) * @import("sim_time.zig").tick, ink);
            const next = web.hold(k, 0.5);
            try std.testing.expect(last.distance(next) < 0.017);
            last = next;
        }
    }
}

fn pairedLanterns(map: *World) !void {
    for ([_]u8{ 24, 180 }, 0..) |red, i| {
        _ = try map.add(.{ .kind = .mother_lantern, .x = if (i == 0) -5 else 5, .z = -7 });
        const bulbs = map.placements.items[i].tailoring.at(.lantern_bulbs);
        bulbs.set.insert(.red);
        bulbs.values.red = red;
    }
}

test "Lantern spit tapers along its actual arc and keeps its widest ring at the hit center" {
    for ([_]f32{ 2, 8, 17 }) |distance| {
        var gob = Gob{ .from = v(0, 2.4, 0), .to = v(distance, 0, 1), .seed = 2 };
        for ([_]f32{ 0.01, 0.25, 0.5, 0.95 }) |progress| {
            gob.age = progress * gob.span();
            const spit = Spit.of(gob);
            var past = gob;
            past.age -= spit.seconds;
            try std.testing.expect(spit.rings[spit.rings.len - 1][0].distance(past.pos()) < 0.001);
            var center = v(0, 0, 0);
            for (spit.rings[2]) |at| {
                center = center.add(at);
                try std.testing.expect(at.distance(gob.pos()) <= Gob.radius + 0.001);
            }
            try std.testing.expect(center.scale(1 / f(spit.rings[2].len)).distance(gob.pos()) < 0.001);
            try std.testing.expect(spit.rings[2][0].distance(spit.rings[2][4]) > 1.9 * Gob.radius);
            try std.testing.expect(spit.rings[5][0].distance(spit.rings[5][4]) < 0.3 * Gob.radius);
        }
    }
}

test "acid pool shows the ground through its pulsing center and keeps a stronger yellow-green rim" {
    const ink = Ink{
        .color = puddleTone(wardrobe.Part.lantern_bulbs.pigment()),
        .acid = puddleTone(acid_tone),
        .pixel = 0,
        .forward = v(0, 0, 1),
        .across = v(1, 0, 0),
    };
    for ([_]f32{ 0, 1 }) |pulse| {
        const pool = PoolColors.of(ink, 1, pulse);
        const through = (1 - calc.fromByte(pool.base.a)) * (1 - calc.fromByte(pool.core.a));
        try std.testing.expect(through > 0.10 and through > 1 - calc.fromByte(pool.edge.a));
        try std.testing.expect(pool.edge.g >= pool.edge.r and pool.edge.r > pool.edge.b);
        try std.testing.expect(pool.edge.r > calc.fadeByte(pool.edge.g, 0.9));
        const fading = PoolColors.of(ink, 0.5, pulse);
        inline for (std.meta.fields(PoolColors)) |field| {
            const alpha = @field(fading, field.name).a;
            try std.testing.expect(alpha > 0 and alpha < @field(pool, field.name).a);
        }
    }
}

test "each lantern's spit and fading puddle keep her own bulb color" {
    var map = World{};
    defer map.deinit();
    try pairedLanterns(&map);
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const looks = wardrobe.Looks{};
    var colors: [2]u24 = undefined;
    for (g.foes[0..2], &colors) |*mother, *color| {
        color.* = lantern.Look.of(&looks, area.cuts(), mother.fitting).glow;
        mother.windUpMove(lantern.Move, .spit);
        mother.timer = 0;
        g.advanceFoe(mother, area);
    }
    try std.testing.expect(colors[0] != colors[1]);
    for (g.hazards.gobs.slice()) |*gob| gob.age = 0.2;
    const flight = glows(&g, &.prepare(&g, null, area, &looks, &@splat(null)));
    try std.testing.expectEqual(colors.len, flight.len);
    for (flight.constSlice(), colors) |light, color| try std.testing.expectEqual(color, light.color);
    for (0..sim_time.ticksOf(1)) |_| _ = g.hazards.step(null, &.{}, area, &g.fx);
    for (0..colors.len) |i| g.hazards.quench(i);
    for (g.hazards.puddles.slice()) |*pool| pool.age += Puddle.fade / 2;
    const fading = glows(&g, &.prepare(&g, null, area, &looks, &@splat(null)));
    try std.testing.expectEqual(colors.len, fading.len);
    for (colors) |color| {
        for (fading.constSlice()) |light| {
            if (light.color == puddleTone(color)) break;
        } else return error.MissingPuddleColor;
    }
}

test "silk, fading bonds and parked rock cracks keep the casting lantern's bulb color" {
    var map = World{};
    defer map.deinit();
    try pairedLanterns(&map);
    _ = try map.add(.{ .kind = .boulder, .x = -5, .z = -2, .brittle = 2 });
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    const looks = wardrobe.Looks{};
    var colors: [2]u24 = undefined;
    for (g.foes[0..2], &colors) |*mother, *color| {
        color.* = lantern.Look.of(&looks, area.cuts(), mother.fitting).glow;
        g.pos = v(mother.pos.x, 0, 2);
        mother.windUpMove(lantern.Move, .threads);
        mother.timer = 0;
        g.advanceFoe(mother, area);
    }
    try std.testing.expect(colors[0] != colors[1]);
    g.crackRocks(&g.foes[0], area);
    g.clearFoes();
    const h = &g.hazards;
    try std.testing.expectEqual(2 * game.Game.thread_volley, h.threads.len);
    const target = hazards.Target{ .pos = h.threads.constSlice()[0].pos, .radius = arena.actor_radius, .dodging = false, .vulnerable = true };
    for (0..sim_time.ticksOf(1.8)) |_| _ = h.step(target, &.{}, area, &g.fx);
    try std.testing.expect(h.rooted());
    h.tear();
    _ = h.step(null, &.{}, area, &g.fx);
    try std.testing.expect(h.held > 0 and h.held < 1);
    const shown = Visibility.prepare(&g, null, area, &looks, &@splat(null));
    for (0..h.threads.len) |i| try std.testing.expectEqual(colors[i / game.Game.thread_volley], shown.threads[i]);
    try std.testing.expectEqual(colors[0], shown.bonds);
    try std.testing.expect(shown.breaches.isSet(0));
    try std.testing.expectEqual(colors[0], shown.cracks[0]);

    const progress = area.layoutProgress();
    _ = try @import("lighting.zig").Renderer.loadPlayableMap(null, &map, .{ .progress = &progress }, area);
    const restored = Visibility.prepare(&g, null, area, &looks, &@splat(null));
    try std.testing.expect(restored.breaches.isSet(0));
    try std.testing.expectEqual(colors[0], restored.cracks[0]);
    area.resetBoulders();
    try std.testing.expectEqualDeep(hazards.Source{}, area.dropBoulders()[0].crack_source);
}

test "puddles and gobs shed light only while they show, and within the light budget" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.vision.revealAll();
    const looks = wardrobe.Looks{};
    const color = lantern.Look.glowOf(&looks, area.cuts(), .{});
    for (0..hazards.Hazards.puddle_capacity) |i| g.hazards.pool(v(f(i), 0, 0), 1, .{});
    for (0..hazards.Hazards.gob_capacity) |i| g.hazards.spit(v(0, 3, 0), v(f(i), 0, 2), 1, .{});
    try std.testing.expectEqual(@as(usize, 0), glows(&g, &.prepare(&g, null, area, &looks, &@splat(null))).len);
    for (g.hazards.puddles.slice()) |*puddle| puddle.age = 1;
    for (g.hazards.gobs.slice()) |*gob| gob.age = 0.2;
    const full = glows(&g, &.prepare(&g, null, area, &looks, &@splat(null)));
    try std.testing.expectEqual(@as(usize, max_glows), full.len);
    try std.testing.expectEqual(color, full.constSlice()[0].color);
    const gob = wardrobe.hexColor(color, 255);
    const pool = wardrobe.hexColor(full.constSlice()[full.len - 1].color, 255);
    try std.testing.expect(rl.colorToHSV(pool).y < rl.colorToHSV(gob).y);
    const luma = @import("render_target.zig").luma;
    try std.testing.expectApproxEqAbs(luma(gob), luma(pool), 0.005);
    g.hazards.puddles.slice()[hazards.Hazards.puddle_capacity - 1].age = 0.04;
    const growing = glows(&g, &.prepare(&g, null, area, &looks, &@splat(null)));
    const power = growing.constSlice()[growing.len - 1].power;
    try std.testing.expect(power > 0 and power < full.constSlice()[full.len - 1].power);
    g.hazards.quench(0);
    const quenched = glows(&g, &.prepare(&g, null, area, &looks, &@splat(null)));
    try std.testing.expectEqual(power, quenched.constSlice()[quenched.len - 1].power);
    for (0..sim_time.ticksOf(0.7 * Puddle.fade)) |_| _ = g.hazards.step(null, &.{}, area, &g.fx);
    const fading = glows(&g, &.prepare(&g, null, area, &looks, &@splat(null)));
    try std.testing.expectEqual(hazards.Hazards.puddle_capacity, fading.len);
    const dim = fading.constSlice()[fading.len - 1].power;
    try std.testing.expect(dim > 0 and dim < 0.5 * power);
}
