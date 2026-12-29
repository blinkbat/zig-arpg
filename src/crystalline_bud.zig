const std = @import("std");
const map_format = @import("map_format.zig");
const map_names = @import("map_names.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const Foe = @import("foe.zig").Foe;
const fixture = @import("game_fixture.zig");
const foliage = @import("foliage.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const map_files = @import("map_files.zig");
const wardrobe = @import("wardrobe.zig");

const V = rl.Vector3;
const v = V.init;
pub const reach: f32 = 1.25;
pub const grow_time: f32 = 0.45;
const fade_time: f32 = 0.32;
pub const recovery_time: f32 = 0.53;
const glow = wardrobe.Part.bud_motes.color();
const mature_scale = 0.72;
const clearance: f32 = 0.78 * mature_scale;
const calyx = v(0.04, 1.06, -0.03);
const tip = v(0.18, 1.92, -0.09);
const zero = calc.zero;

pub const Look = struct {
    crystal: wardrobe.ColorLook,
    stem: wardrobe.ColorLook,
    motes: rl.Color,

    pub fn of(looks: *const wardrobe.Looks) Look {
        return .{
            .crystal = .of(.bud_crystal, looks.bud_crystal),
            .stem = .of(.bud_stem, looks.bud_stem),
            .motes = wardrobe.ColorLook.of(.bud_motes, looks.bud_motes).apply(glow),
        };
    }
};

pub const Bud = struct {
    pos: V,
    fragments: u16,
    map: ?map_names.Name = null,
    born: f32 = 0,
    waiting: bool = false,

    pub fn isOn(b: Bud, map: ?map_names.Name) bool {
        const name = b.map orelse return map == null;
        return if (map) |other| map_files.sameName(name.constSlice(), other.constSlice()) else false;
    }

    pub fn growth(b: Bud, time: f32) f32 {
        return calc.ease(time - b.born, 0, grow_time);
    }
};

pub const Fade = struct {
    pos: V,
    removed: f32,
    growth: f32,
    recovered: bool,

    pub fn start(b: Bud, time: f32, recovered: bool) Fade {
        return .{ .pos = b.pos, .removed = time, .growth = b.growth(time), .recovered = recovered };
    }

    pub fn opacity(f: Fade, time: f32) f32 {
        return f.growth * (1 - calc.ease(time - f.removed, 0, fade_time));
    }
};

const Placement = struct {
    foes: []const Foe,
    lantern: ?*const Foe = null,
    parts: @import("foe.zig").Contacts = undefined,

    fn clear(search: *Placement, pos: V) bool {
        for (search.foes) |*foe| {
            if (!foe.occupiesSpace()) continue;
            const margin = if (foe.tune().gait == .anchored) clearance + reach else clearance;
            var plain: @import("foe.zig").Contacts = undefined;
            const bodies = if (foe.lantern_motion != null) cached: {
                if (search.lantern != foe) {
                    search.lantern = foe;
                    search.parts = foe.placementContacts();
                }
                search.parts.rewind();
                break :cached &search.parts;
            } else ordinary: {
                plain = foe.placementContacts();
                break :ordinary &plain;
            };
            while (bodies.next()) |body| {
                const span = body.span orelse [2]f32{ 0, @import("masonry.zig").body_height };
                if (body.pos.y >= pos.y + tip.y * mature_scale or body.pos.y + span[1] <= pos.y) continue;
                const distance = margin + body.radius;
                if (calc.distSquaredXZ(pos, body.pos) < distance * distance) return false;
            }
        }
        return true;
    }
};

pub fn seat(area: *const arena.Arena, foes: []const Foe, target: V) ?V {
    const surface = area.walkingPoint(target);
    const spot = if (area.fitsAt(surface, arena.actor_radius)) surface else area.playtestStart(surface);
    var search = Placement{ .foes = foes };
    if (spot) |p| if (search.clear(p)) return p;
    return area.nearestGroundWhere(surface, &search, Placement.clear);
}

pub const Figure = struct {
    pose: Pose,
    look: Look,

    pub fn append(figure: Figure, mesh: *paper.Mesh) void {
        figure.pose.append(mesh, figure.look);
    }
};

pub const Pose = struct {
    foot: V,
    growth: f32,
    opacity: f32,

    fn scale(p: Pose) f32 {
        return mature_scale * (0.45 + 0.55 * p.growth);
    }

    pub fn center(p: Pose) V {
        return p.foot.add(calyx.lerp(tip, 0.5).scale(p.scale()));
    }

    pub fn append(p: Pose, mesh: *paper.Mesh, look: Look) void {
        if (p.opacity <= 0) return;
        var model = Model{ .pose = p, .mesh = mesh, .look = look.stem };
        drawPlant(model);
        model.look = look.crystal;
        drawGem(model);
    }

    pub fn drawGlow(p: Pose, camera: rl.Camera3D, time: f32, look: Look) void {
        const effects = @import("effect_layer.zig");
        const forward = @import("render_target.zig").cameraForward(camera);
        const frame = effects.facing(forward);
        const at = p.center();
        const radius = p.scale() * pulse(time);
        const aura = look.crystal.apply(wardrobe.hexColor(0x35baff, 255));
        const haze = p.foot.add(v(0, 0.61 * p.scale(), 0));
        effects.paintHalo(haze, frame.x.scale(0.64 * radius), frame.y.scale(0.83 * radius), aura.fade(0.18 * p.opacity), forward, null);
        effects.paintHalo(at, frame.x.scale(0.75 * radius), frame.y.scale(0.85 * radius), aura.fade(0.32 * p.opacity), forward, null);
        effects.paintHalo(at, frame.x.scale(0.44 * radius), frame.y.scale(0.56 * radius), look.motes.fade(0.36 * p.opacity), forward, null);
        const motes = paper.Motes{
            .count = 10,
            .base_radius = 0.25 * p.scale(),
            .spread = 0.24 * mature_scale,
            .rise = 1.24 * p.scale(),
            .drop = 0.105,
            .curl = 1.9,
            .width = 0.021,
            .shrink = 0.48,
            .tip = 0.002,
            .fade_in = 0.20,
            .color = look.motes,
        };
        motes.draw(at, at.y - 0.57 * p.scale(), time * 0.48, 0, p.opacity);
    }
};

pub fn pulse(time: f32) f32 {
    return 1 + 0.09 * @sin(2.3 * time);
}

const Model = struct {
    pose: Pose,
    mesh: *paper.Mesh,
    look: wardrobe.ColorLook,
    flexible: bool = false,

    pub fn tri(m: Model, a: V, b: V, c: V, color: u24) void {
        const normal = paper.triNormal(a, b, c).normalize();
        const light = 0.84 + 0.16 * @abs(normal.dotProduct(v(-0.48, 0.79, 0.38)));
        const tint = m.look.apply(paper.tint(wardrobe.hexColor(color, 255), light)).fade(m.pose.opacity);
        var vertices: [3]paper.Vertex = undefined;
        for (&vertices, [_]V{ a, b, c }) |*vertex, local| {
            const offset = local.scale(m.pose.scale());
            vertex.* = .{
                .p = m.pose.foot.add(offset),
                .c = tint,
                .uv = .init(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow),
                .arm = if (m.flexible) foliage.standingArm(offset, 0.52) else 0,
                .stem = if (m.flexible) foliage.stemFrom(zero, offset) else @splat(0),
            };
        }
        m.mesh.appendVertices(&vertices);
    }
};

fn blade(m: Model, root: V, bend: V, end: V, width: f32, base: u24, edge: u24) void {
    const side = calc.leftXZ(calc.dirXZ(root, end)).scale(width);
    const middle = bend.lerp(root.lerp(end, 0.5), 0.24);
    const fold = middle.add(v(0, width * 0.57, 0));
    const neck = bend.lerp(end, 0.54);
    const ridge = neck.add(v(0, width * 0.32, 0));
    for ([_]f32{ -1, 1 }) |sign| {
        const rim = middle.add(side.scale(sign));
        const corner = neck.add(side.scale(0.72 * sign));
        const tone: f32 = if (sign < 0) 0.79 else 1;
        const midtone = wardrobe.blendHex(base, edge, 0.46);
        const vein = fold.lerp(rim, 0.12);
        m.tri(root, rim, vein, paper.tintHex(base, tone));
        m.tri(root, vein, fold, midtone);
        m.tri(rim, corner, vein, paper.tintHex(midtone, tone));
        m.tri(vein, corner, ridge, paper.tintHex(wardrobe.blendHex(base, edge, 0.81), tone));
        m.tri(fold, vein, ridge, edge);
        m.tri(ridge, corner, end, paper.tintHex(edge, tone));
    }
}

fn drawPlant(m: Model) void {
    const stem = [_]V{ zero, v(-0.12, 0.27, 0.03), v(-0.16, 0.54, 0.05), v(-0.09, 0.8, 0.04), calyx };
    const widths = [_]f32{ 0.11, 0.075, 0.062, 0.07, 0.115 };
    var last = paper.ring(6, stem[0], widths[0], widths[0]);
    for (stem[1..], widths[1..], 0..) |node, r, i| {
        const ring = paper.ring(6, node, r, r);
        paper.join(m, &last, &ring, if (i < 2) 0x369fff else 0x6de6ff);
        last = ring;
    }

    var leaves = m;
    leaves.flexible = true;
    for (0..7) |i| {
        const t: f32 = @floatFromInt(i);
        const ray = paper.circlePoint(zero, 1, t * std.math.tau / 7 + 0.13);
        const lift = 0.15 + 0.13 * @sin(t * 2.8);
        const bend = ray.scale(0.37).add(v(0, 0.23 + lift, 0));
        const end = ray.scale(0.72 + 0.06 * @cos(t * 2)).add(v(0, 0.1 + lift, 0));
        blade(leaves, stem[0], bend, end, 0.15, 0x176af6, 0x7effff);
    }
    blade(m, stem[1], v(0.37, 0.51, 0.10), v(0.72, 0.96, 0.02), 0.22, 0x1b82ff, 0x8bffff);
    blade(m, stem[2], v(-0.48, 0.68, 0.14), v(-0.74, 1.17, 0.03), 0.21, 0x288bff, 0x96ffff);
    blade(m, stem[2], v(-0.09, 0.63, -0.36), v(-0.26, 0.91, -0.65), 0.15, 0x206ded, 0x65eaff);
    for (0..6) |i| {
        const t: f32 = @floatFromInt(i);
        const ray = paper.circlePoint(zero, 1, t * std.math.tau / 6 + 0.24);
        const bend = calyx.add(ray.scale(0.25)).add(v(0, 0.09, 0));
        const span = (0.42 + 0.06 * @sin(t * 3.6)) * m.pose.growth;
        const end = calyx.add(ray.scale(span)).add(v(0, 0.31 + 0.11 * @cos(t * 3.1), 0));
        blade(m, stem[3], bend, end, 0.14, 0x136ff4, 0x90fcff);
    }
}

fn drawGem(m: Model) void {
    const lower = paper.ringFrom(6, calyx.lerp(tip, 0.31), 0.235, 0.21, 0.05);
    const upper = paper.ringFrom(6, calyx.lerp(tip, 0.65), 0.195, 0.18, 0.28);
    const colors = [_]u24{ 0x60cfff, 0xebffff, 0x359bff, 0x8ceaff, 0xd6ffff, 0x478fff };
    for (colors, 0..) |color, i| {
        const j = (i + 1) % colors.len;
        m.tri(calyx, lower[j], lower[i], wardrobe.blendHex(0x1855df, color, 0.35));
        m.tri(lower[i], lower[j], upper[i], color);
        m.tri(upper[i], lower[j], upper[j], wardrobe.blendHex(color, 0xefffff, 0.48));
        m.tri(upper[i], upper[j], tip, if (i % 2 == 0) 0xc1fbff else 0xffffff);
    }
}

pub fn drawRecovery(fade: Fade, time: f32, hero: V, opacity: f32, color: rl.Color) void {
    const age = (time - fade.removed) / recovery_time;
    if (!fade.recovered or age <= 0 or age >= 1 or opacity <= 0) return;
    const start = (Pose{ .foot = fade.pos, .growth = fade.growth, .opacity = opacity }).center();
    const end = hero.add(v(0, 1.03, 0));
    for (0..9) |i| {
        const index: f32 = @floatFromInt(i);
        const progress = (age - 0.025 * index) / 0.79;
        const life = calc.window(progress, 0, 0.18, 0.75, 1);
        if (life <= 0) continue;
        const t = calc.ease(progress, 0, 1);
        const curl = index * calc.golden_angle + t * 3.1;
        const spread = (0.11 + 0.29 * calc.arch(t)) * (1 - t);
        const thread = v(@cos(curl) * spread, 0.55 * calc.arch(t) + @sin(curl) * spread, @sin(curl) * spread);
        paper.glowShells(start.lerp(end, t).add(thread), &.{ 0.032, 0.075 }, &.{ 0.96, 0.21 }, 1, color, opacity * life);
    }
}

test "a bud clears the far end of a buried centipede and hatching larvae" {
    var map = try map_format.parse(fixture.burrow_yard);
    defer map.deinit();
    const area = try fixture.loadedArena(&map);
    defer area.destroy();
    var worm = Foe.fromSpawn(area.spawns()[0]);
    worm.initMotion(area);
    const end = worm.centipede_motion.?.body[0];
    try std.testing.expect(worm.buried());
    const pos = seat(area, &.{worm}, end).?;
    for (worm.centipede_motion.?.body) |part| try std.testing.expect(calc.distXZ(pos, part) >= clearance + worm.tune().girth);
    var larva = Foe.spawn(.larva, end);
    larva.hatch = 1;
    try std.testing.expect(!std.meta.eql(end, seat(area, &.{larva}, end).?));
    larva.hp = 0;
    try std.testing.expectEqual(end, seat(area, &.{larva}, end).?);
    var root = Foe.spawn(.corruptor, end);
    root.hp = 0;
    root.slain = 1;
    try std.testing.expect(!std.meta.eql(end, seat(area, &.{root}, end).?));
}

test "a Crystalline Bud is rooted, below head height and within its placement clearance" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const pose = Pose{ .foot = v(1, 2, -1), .growth = 1, .opacity = 1 };
    pose.append(&mesh, .of(&.{}));
    var high: f32 = 0;
    var low: f32 = 10;
    var leaves = false;
    for (mesh.vertices.items) |vertex| {
        high = @max(high, vertex.p.y - pose.foot.y);
        low = @min(low, vertex.p.y - pose.foot.y);
        try std.testing.expect(calc.distXZ(pose.foot, vertex.p) <= clearance + 0.001);
        if (vertex.arm > 0) {
            leaves = true;
            try std.testing.expect(vertex.stem[1] > 0);
            try std.testing.expect(foliage.travel(&vertex) <= reach);
        }
    }
    try std.testing.expect(leaves and low == 0);
    try std.testing.expectApproxEqAbs(tip.y * mature_scale, high, 0.01);
}

test "a Crystalline Bud fades in and its last visible size fades out" {
    const bud = Bud{ .pos = v(1, 0, 2), .fragments = 40, .born = 2 };
    const between = bud.born + grow_time / 2;
    const fade = Fade.start(bud, between, true);
    try std.testing.expectEqual(@as(f32, 0), bud.growth(bud.born));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), bud.growth(between), 0.0001);
    try std.testing.expectEqual(@as(f32, 1), bud.growth(bud.born + 1));
    try std.testing.expectEqual(bud.growth(between), fade.opacity(between));
    try std.testing.expectApproxEqAbs(fade.growth / 2, fade.opacity(between + fade_time / 2), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), fade.opacity(between + 1));
}
