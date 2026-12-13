const std = @import("std");
const rl = @import("raylib");
const retro = @import("retro.zig");
const v = rl.Vector3.init;
const math = rl.math;
const segments = 28;
const sides = 8;

const mesh = blk: {
    @setEvalBranchQuota(20000);
    var points: [segments][sides]rl.Vector3 = undefined;
    for (0..segments) |i| {
        const angle = std.math.tau * @as(f32, @floatFromInt(i)) / segments;
        for (0..sides) |j| {
            const bevel = std.math.tau * (@as(f32, @floatFromInt(j)) + 0.5) / sides;
            const radius = 0.77 + 0.17 * @cos(bevel);
            points[i][j] = v(radius * @cos(angle), radius * @sin(angle), 0.24 * @sin(bevel));
        }
    }
    break :blk points;
};

const Facet = struct { normal: rl.Vector3, gold: rl.Color };
const Lighting = struct {
    light: rl.Vector3,
    facets: [segments][sides]Facet,

    fn init() Lighting {
        var prepared: Lighting = .{ .light = math.vector3Normalize(v(-0.55, 0.85, 0.72)), .facets = undefined };
        for (&prepared.facets, 0..) |*row, i| {
            const next = (i + 1) % segments;
            for (row, 0..) |*facet, j| {
                const k = (j + 1) % sides;
                const a = mesh[i][j];
                const b = mesh[next][j];
                const c = mesh[next][k];
                const normal = math.vector3Normalize(math.vector3CrossProduct(math.vector3Subtract(b, a), math.vector3Subtract(c, a)));
                const diffuse = (1 + math.vector3DotProduct(normal, prepared.light)) * 0.5;
                facet.* = .{
                    .normal = normal,
                    .gold = rl.colorLerp(rl.Color.init(91, 48, 18, 255), rl.Color.init(239, 184, 81, 255), diffuse * diffuse),
                };
            }
        }
        return prepared;
    }
};
var lighting: ?Lighting = null;

pub fn draw(icon: *retro.Screen, settings: *const retro.Settings, dest: rl.Rectangle, seconds: f32) !void {
    try icon.prepareGraphic(settings, dest);
    const angle = seconds * (std.math.tau / 4.0) + 0.56;
    const eye = v(4 * @sin(angle), 1.25, 4 * @cos(angle));
    const camera = rl.Camera3D{ .position = eye, .target = v(0, 0, 0), .up = v(0.13, 1, 0), .projection = .orthographic, .fovy = 2.12 };
    icon.setFocus(camera, camera.target);
    icon.begin(.blank);
    rl.beginMode3D(camera);
    if (lighting == null) lighting = Lighting.init();
    const prepared = &lighting.?;
    const halfway = math.vector3Normalize(math.vector3Add(prepared.light, math.vector3Normalize(eye)));
    for (0..segments) |i| {
        const next = (i + 1) % segments;
        for (0..sides) |j| {
            const k = (j + 1) % sides;
            const a = mesh[i][j];
            const b = mesh[next][j];
            const c = mesh[next][k];
            const facet = prepared.facets[i][j];
            const spec = @max(0, math.vector3DotProduct(facet.normal, halfway));
            const color = rl.colorLerp(facet.gold, rl.Color.init(255, 248, 208, 255), std.math.pow(f32, spec, 18));
            rl.drawTriangle3D(a, b, c, color);
            rl.drawTriangle3D(a, c, mesh[i][k], color);
        }
    }
    rl.endMode3D();
    rl.endTextureMode();
    icon.presentAt(settings, seconds, dest);
}
