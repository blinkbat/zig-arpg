const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const Ground = @import("terrain.zig").Ground;
const V = rl.Vector3;
const v = V.init;
const between = calc.between;
const spacing = 3.2;
const radius = 15;
const relief = 1.05;
const jitter = 0.85;
const cell_span = spacing + 2 * jitter;
const cell_radius = @sqrt(2 * cell_span * cell_span + 4 * relief * relief);
const Skybox = @import("world.zig").Skybox;
const haze = v(0.105, 0.145, 0.21);
const color = calc.opaqueColor;
const draw_reach = 48;
const fog_reach = 42;

pub fn background(tint: V) rl.Color {
    return color(rl.math.vector3Multiply(haze, tint));
}

const Vault = struct {
    eye: V,
    light: V,
    dye: V,
    roof: f32,

    fn face(self: Vault, a: V, b: V, c: V, tint: f32) void {
        const center = a.add(b).add(c).scale(1.0 / 3.0);
        const normal = b.subtract(a).crossProduct(c.subtract(a)).normalize();
        const to_light = self.light.subtract(center);
        const shine = @max(0, normal.dotProduct(to_light.normalize())) / (1 + to_light.lengthSqr() * 0.018);
        const side = @max(0, normal.dotProduct(v(-0.58, -0.52, 0.62)));
        const slate = v(0.051, 0.047, 0.091).add(v(0.084, 0.102, 0.145).scale(side));
        const lit = slate.add(v(0.13, 0.34, 0.38).scale(shine)).scale(tint);
        const fog = calc.ease(center.distance(self.eye), 12, fog_reach);
        const pigment = color(rl.math.vector3Multiply(rl.math.vector3Lerp(lit, haze, fog), self.dye));
        paper.colorVertex(a, pigment);
        paper.colorVertex(b, pigment);
        paper.colorVertex(c, pigment);
    }

    fn tooth(self: Vault, root: V, drop: f32, width: f32, rng: std.Random) void {
        const lean = v(between(rng, -0.12, 0.12), -1, between(rng, -0.12, 0.12)).scale(drop);
        const tip = root.add(lean);
        const angle = between(rng, 0, 1);
        const rim = paper.ringFrom(7, root.add(v(0, 1.25, 0)), width * 2.1, width * 1.8, angle);
        var neck = paper.ringFrom(7, root.add(lean.scale(0.31)), width * 0.5, width * 0.44, angle);
        for (&neck) |*p| p.y += between(rng, -0.08, 0.08) * drop;
        const tint = between(rng, 0.78, 1.24);
        for (0..rim.len) |i| {
            const j = (i + 1) % rim.len;
            self.face(rim[i], rim[j], neck[j], tint);
            self.face(rim[i], neck[j], neck[i], tint * 0.94);
            self.face(neck[i], neck[j], tip, tint * 1.13);
        }
    }

    fn wall(self: Vault, ground: *const Ground, outward: V, seed: u64) void {
        const side = v(-outward.z, 0, outward.x);
        const extent = if (outward.x == 0) ground.hz else ground.hx;
        const span = if (outward.x == 0) ground.hx else ground.hz;
        const distance = extent - self.eye.dotProduct(outward);
        if (distance < 0 or distance > fog_reach) return;
        var prng = std.Random.DefaultPrng.init(seed);
        const rng = prng.random();
        var prev: [5]V = undefined;
        const roof = self.roof;
        var along = -span - 6;
        while (along < span + 9) : (along += between(rng, 1.2, 2.9)) {
            const foot = side.scale(along).add(outward.scale(extent));
            const recess = between(rng, 0.5, 4.2);
            const ledge = foot.add(outward.scale(recess));
            const points = [_]V{
                foot.add(v(0, ground.lowest - 2, 0)),
                ledge.add(v(0, between(rng, 0.2, 2.7), 0)),
                ledge.add(outward.scale(between(rng, -0.3, 1.4))).add(v(0, roof * between(rng, 0.4, 0.62), 0)),
                ledge.add(v(0, roof - between(rng, 0.8, 2.3), 0)),
                foot.add(v(0, roof + 1.5, 0)),
            };
            if (along > -span - 6 and foot.subtract(self.eye).lengthSqr() < draw_reach * draw_reach) {
                for (0..points.len - 1) |i| {
                    const tint = if (i == 1) @as(f32, 0.72) else 0.94;
                    self.face(prev[i], points[i], points[i + 1], tint);
                    self.face(prev[i], points[i + 1], prev[i + 1], tint * 0.9);
                }
            }
            prev = points;
        }
    }
};

const Node = struct {
    at: V,
    drop: f32,
    seed: u64,

    fn sample(x: i32, z: i32, highest: f32, sky: Skybox) Node {
        var prng = std.Random.DefaultPrng.init(@bitCast([2]i32{ x, z }));
        const rng = prng.random();
        const at = v(@floatFromInt(x), 0, @floatFromInt(z)).scale(spacing).add(v(
            between(rng, -jitter, jitter),
            sky.roof(highest) + between(rng, -relief, relief),
            between(rng, -jitter, jitter),
        ));
        const drop = if (rng.float(f32) < sky.stalactites * 0.01) between(rng, 1.2, @min(5, at.y - highest - 3.3)) else 0;
        return .{ .at = at, .drop = drop, .seed = rng.int(u64) };
    }

    fn cluster(n: Node, vault: Vault) void {
        if (n.drop == 0) return;
        var prng = std.Random.DefaultPrng.init(n.seed);
        const rng = prng.random();
        const width = n.drop * between(rng, 0.18, 0.36);
        vault.tooth(n.at, n.drop, width, rng);
        const angle = between(rng, 0, std.math.tau);
        const axis = v(@cos(angle), 0, @sin(angle)).scale(width * 0.77);
        for ([_]f32{ -1, 1 }) |side| {
            if (rng.boolean()) vault.tooth(n.at.add(axis.scale(side)), n.drop * between(rng, 0.4, 0.84), width * 0.56, rng);
        }
    }
};

const Grid = struct {
    x: i32,
    z: i32,
    highest: f32,
    sky: Skybox,

    fn around(eye: V, highest: f32, sky: Skybox) Grid {
        return .{
            .x = @as(i32, @intFromFloat(@floor(eye.x / spacing))) - radius,
            .z = @as(i32, @intFromFloat(@floor(eye.z / spacing))) - radius,
            .highest = highest,
            .sky = sky,
        };
    }

    fn row(grid: Grid, j: usize, nodes: []Node) void {
        const z = grid.z + @as(i32, @intCast(j));
        for (nodes, 0..) |*n, i| n.* = .sample(grid.x + @as(i32, @intCast(i)), z, grid.highest, grid.sky);
    }
};

pub fn draw(camera: rl.Camera3D, region: *const @import("grove.zig").View, ground: *const Ground, crystal: V, sky: Skybox, dye: V) void {
    const eye = camera.position;
    const highest = ground.highest;
    if (eye.y >= sky.roof(highest) - relief) return;
    const vault = Vault{ .eye = eye, .light = crystal.add(v(0, 2, 0)), .dye = dye, .roof = sky.roof(highest) };
    const forward = @import("render_target.zig").cameraForward(camera);
    const grid = Grid.around(eye, highest, sky);
    var rows: [2][2 * radius + 1]Node = undefined;
    grid.row(0, &rows[0]);
    rl.gl.rlBegin(rl.gl.rl_triangles);
    defer rl.gl.rlEnd();
    for ([_]V{ v(1, 0, 0), v(-1, 0, 0), v(0, 0, 1), v(0, 0, -1) }, 0..) |outward, i| vault.wall(ground, outward, i);
    for (1..rows[0].len) |j| {
        const top = &rows[(j - 1) % 2];
        const bottom = &rows[j % 2];
        grid.row(j, bottom);
        for (0..top.len - 1) |i| {
            const a = top[i];
            const b = top[i + 1];
            const delta = a.at.subtract(eye);
            if (delta.dotProduct(forward) < -6 or delta.lengthSqr() > draw_reach * draw_reach) continue;
            if (!region.seesSphere(a.at, cell_radius)) continue;
            vault.face(a.at, b.at, bottom[i].at, 0.96);
            vault.face(bottom[i].at, b.at, bottom[i + 1].at, 1.04);
            a.cluster(vault);
        }
    }
}

test "the cavern roof clears the highest terrace and stays fixed across camera cells" {
    var before: [2 * radius + 1]Node = undefined;
    var after: @TypeOf(before) = undefined;
    Grid.around(v(-0.1, 2, -0.1), 2.4, .{}).row(13, &before);
    Grid.around(v(0.1, 2, 0.1), 2.4, .{}).row(12, &after);
    var teeth: usize = 0;
    for (before[1..], after[0 .. after.len - 1]) |n, moved| {
        try std.testing.expect(n.at.y - n.drop >= 2.4 + 3.3);
        try std.testing.expectEqual(n, moved);
        if (n.drop > 0) teeth += 1;
    }
    try std.testing.expect(teeth > 0 and teeth < before.len - 1);
    Grid.around(.zero(), 0, .{ .stalactites = 0 }).row(1, &before);
    Grid.around(.zero(), 0, .{ .stalactites = 100, .height = 5.75 }).row(1, &after);
    for (before, after) |bare, full| {
        try std.testing.expect(bare.drop == 0 and full.drop > 0);
        try std.testing.expect(full.at.y - full.drop >= 3.3);
    }
}
