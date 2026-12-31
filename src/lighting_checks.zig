const std = @import("std");
const rl = @import("raylib");
const lighting = @import("lighting.zig");
const lighting_upload = @import("lighting_upload.zig");
const foe_layers = @import("foe_layers.zig");
const game = @import("game.zig");
const arena = @import("arena.zig");
const art = @import("art.zig");
const calc = @import("calc.zig");
const render_target = @import("render_target.zig");
const play_camera = @import("play_camera.zig");

const Renderer = lighting.Renderer;
const FadedFoes = foe_layers.FadedFoes;
const Game = game.Game;
const SceneSampler = lighting_upload.SceneSampler;
const Uniform = lighting_upload.Uniform;
const V = rl.Vector3;
const gl = rl.gl;
const loadShader = render_target.loadShader;
const v = V.init;

pub fn checkActorFadeDepth(r: *Renderer) !void {
    const side = 96;
    const target = try rl.loadRenderTexture(side, side);
    defer rl.unloadRenderTexture(target);
    var fog = rl.Color.white;
    const mask = try rl.loadTextureFromImage(.{ .data = &fog, .width = 1, .height = 1, .mipmaps = 1, .format = .uncompressed_r8g8b8a8 });
    defer rl.unloadTexture(mask);
    const pigment_alpha = 128;
    const camera = rl.Camera3D{ .position = v(0, 3, 0), .target = v(0, 0, 0), .up = v(0, 0, -1), .fovy = 1, .projection = .orthographic };
    const Scene = struct {
        renderer: *Renderer,
        mask: u32,

        pub fn draw(s: @This()) void {
            const renderer = s.renderer;
            const size = rl.Vector2.init(2, 2);
            rl.beginShaderMode(renderer.surface);
            renderer.bindSceneSamplers();
            render_target.bindUnit(SceneSampler.visionMask.slot(), s.mask);
            renderer.set(.playView, true);
            renderer.set(.terrainPass, false);
            renderer.set(.solidFoe, false);
            renderer.set(.figureMask, false);
            renderer.set(.actorDither, true);
            gl.rlColorMask(false, false, false, true);
            gl.rlDisableColorBlend();
            rl.drawPlane(v(0, 1, 0), size, .init(255, 255, 255, pigment_alpha));
            gl.rlDrawRenderBatchActive();
            gl.rlEnableColorBlend();
            gl.rlColorMask(true, true, true, true);
            renderer.set(.actorDither, false);
            render_target.bindUnit(SceneSampler.visionMask.slot(), renderer.visibility.id);
            rl.endShaderMode();
            rl.drawPlane(v(0, 0, 0), size, .white);
        }
    };
    var samples: [5]usize = undefined;
    for ([_]u8{ 255, 128, 0, 128, 255 }, &samples) |sight, *sample| {
        fog.a = sight;
        rl.updateTexture(mask, &fog);
        const frame = try @import("capture.zig").renderTarget(target, camera, Scene{ .renderer = r, .mask = mask.id });
        defer rl.unloadImage(frame);
        const pixels = try rl.loadImageColors(frame);
        defer rl.unloadImageColors(pixels);
        sample.* = 0;
        for (pixels) |pixel| {
            if (pixel.a != 255) return error.ActorFadeAlphaMismatch;
            sample.* += @intFromBool(pixel.r == 0);
        }
        const expected = calc.fromByte(pigment_alpha) * calc.fromByte(sight);
        const coverage = @as(f32, @floatFromInt(sample.*)) / (side * side);
        if (@abs(coverage - expected) > 0.02) return error.ActorFadeDepthMismatch;
    }
    std.debug.print("Fading actor depth coverage: {any} of {d} pixels\n", .{ samples, side * side });
}

pub fn checkFoeLayers(r: *Renderer, area: *arena.Arena, at: V) !void {
    const side = 256;
    const probe_foes = 3;
    const target = try rl.loadRenderTexture(side, side);
    defer rl.unloadRenderTexture(target);
    {
        const previous = gl.rlGetActiveFramebuffer();
        gl.rlEnableFramebuffer(target.id);
        defer gl.rlEnableFramebuffer(previous);
        try r.prepareLayers(side, side, probe_foes);
        if (gl.rlGetActiveFramebuffer() != target.id) return error.FoeLayersLostFramebuffer;
        const original = r.layers[0].?.target.id;
        var other_source = r.layer_source.?;
        const depth16 = try render_target.DepthFormat.sized(16, 0, false);
        other_source.format = if (std.meta.eql(other_source.format, depth16)) try render_target.DepthFormat.sized(24, 0, false) else depth16;
        var alternate: ?render_target.DepthCopy = null;
        try render_target.DepthCopy.ensure(&alternate, side, side, other_source, .point);
        defer alternate.?.deinit();
        gl.rlEnableFramebuffer(alternate.?.target.id);
        try r.prepareLayers(side, side, probe_foes);
        if (r.layers[0].?.target.id == original or !std.meta.eql(r.layers[0].?.source.format, other_source.format)) return error.FoeLayerDepthMismatch;
        if (gl.rlGetActiveFramebuffer() != alternate.?.target.id) return error.FoeLayersLostFramebuffer;
        gl.rlEnableFramebuffer(target.id);
        try r.prepareLayers(side, side, probe_foes);
    }
    var probe = r.*;
    probe.figures = .{};
    defer probe.figures.deinit();
    // Isolate compositing from lighting changes as casters fade.
    probe.surface = try loadShader(null, render_target.glsl(
        \\in vec2 fragTexCoord;
        \\in vec4 fragColor;
        \\out vec4 finalColor;
        \\uniform sampler2D texture0;
        \\uniform bool premultiply;
        \\void main() {
        \\    finalColor = texture(texture0, fragTexCoord) * fragColor;
        \\    if (premultiply) finalColor.rgb *= finalColor.a;
        \\}
    ), error.FoeLayerProbeShader);
    defer rl.unloadShader(probe.surface);
    probe.uniforms = render_target.locations(Uniform, probe.surface);
    var g = Game.with(.{ .pos = v(at.x, 0, at.z + 2), .time = 1.4 }, area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = .spawn(.pib, v(at.x - 0.20, 0, at.z + 0.03));
    g.foes[0].flash = 1;
    g.foes[1] = .spawn(.pib, v(at.x + 0.19, 0, at.z));
    g.foes[2] = .spawn(.pib, v(at.x + 0.30, 0, at.z + 0.28));
    g.foes[2].state = .windup;
    g.foes[2].timer = 0.29;
    g.fx.stains[0] = .{ .pos = v(at.x, 0, at.z - 0.4), .size = 0.8, .life = @import("fx.zig").Stain.lifetime / 2 };
    const center = v(at.x, 0.9, at.z);
    const camera = play_camera.at(center, 2.8);
    var actors = art.Actors.init(&g, area);
    defer actors.deinit();
    try probe.figures.build(&actors, &g);
    const subsets = 1 << probe_foes;
    const mixed = subsets;
    const empty_unobstructed = mixed + 1;
    const full_unobstructed = mixed + 2;
    var frames: [full_unobstructed + 1][]rl.Color = undefined;
    var loaded: usize = 0;
    defer for (frames[0..loaded]) |pixels| rl.unloadImageColors(pixels);
    for (0..frames.len) |i| {
        const mask = if (i == full_unobstructed) subsets - 1 else if (i == empty_unobstructed) 0 else i;
        for (actors.visibility[0..probe_foes], 0..) |*opacity, foe| {
            opacity.* = if (i == mixed) 0.5 else @floatFromInt((mask >> @intCast(foe)) & 1);
        }
        const Scene = struct {
            probe: *Renderer,
            area: *arena.Arena,
            g: *const Game,
            actors: *const art.Actors,
            camera: rl.Camera3D,
            occluder: ?V,
            pub fn draw(s: @This()) void {
                if (s.occluder) |p| rl.drawCube(p, 0.20, 0.85, 0.18, .blue);
                rl.beginShaderMode(s.probe.surface);
                const projection = render_target.activeViewProjection();
                const screen = Renderer.screenRegion(s.camera, projection);
                const faded = FadedFoes.project(s.actors, s.camera, &screen, side, side);
                s.probe.drawFoesAndEffects(s.g, s.actors, s.camera, &faded, .prepare(s.g, s.actors.fade, s.area, &.{}, &s.actors.shrooms), &.{}, s.area, &screen);
                gl.rlColorMask(true, true, true, true);
                rl.endShaderMode();
            }
        };
        const occluder = if (i <= mixed) v(at.x + 0.30, 0.66, at.z + 0.50) else null;
        const frame = try @import("capture.zig").renderTarget(target, camera, Scene{ .probe = &probe, .area = area, .g = &g, .actors = &actors, .camera = camera, .occluder = occluder });
        defer rl.unloadImage(frame);
        frames[i] = try rl.loadImageColors(frame);
        loaded += 1;
    }
    // Independent 50% opacities give each opaque subset equal weight.
    var crossing: usize = 0;
    var triple: usize = 0;
    var occluded: usize = 0;
    var max_error: u32 = 0;
    var worst: usize = 0;
    var mismatches: usize = 0;
    for (frames[mixed], 0..) |pixel, i| {
        if (!std.meta.eql(frames[0][i], frames[1][i]) and !std.meta.eql(frames[0][i], frames[2][i])) {
            if (!std.meta.eql(frames[1][i], frames[2][i]) and std.meta.eql(frames[1][i], frames[3][i])) crossing += 1;
            if (!std.meta.eql(frames[0][i], frames[4][i])) triple += 1;
        }
        if (std.meta.eql(frames[0][i], frames[subsets - 1][i]) and
            !std.meta.eql(frames[empty_unobstructed][i], frames[full_unobstructed][i])) occluded += 1;
        inline for (.{ "r", "g", "b" }) |channel| {
            var sum: i32 = 0;
            for (frames[0..subsets]) |reference| sum += @field(reference[i], channel);
            const spread = @abs(subsets * @as(i32, @field(pixel, channel)) - sum);
            if (spread > max_error) {
                max_error = spread;
                worst = i;
            }
            mismatches += @intFromBool(spread > subsets * 2);
        }
    }
    if (mismatches > 0) {
        std.debug.print("Foe blend peak {d}/{d}, pixel ({d}, {d}), {d} channels beyond tolerance\n", .{ max_error, subsets, worst % side, worst / side, mismatches });
        for (frames, 0..) |frame, index| {
            const pixel = frame[worst];
            std.debug.print("frame {d}: RGB ({d}, {d}, {d})\n", .{ index, pixel.r, pixel.g, pixel.b });
        }
        return error.FoeBlendMismatch;
    }
    if (crossing == 0) return error.FoeLayerProbeMissedCrossing;
    if (triple == 0) return error.FoeLayerProbeMissedTripleOverlap;
    if (occluded == 0) return error.FoeLayerProbeMissedOccluder;
    const previous = gl.rlGetActiveFramebuffer();
    gl.rlEnableFramebuffer(target.id);
    defer gl.rlEnableFramebuffer(previous);
    try r.prepareTargets(side, side, 0, .{ .backdrop = true, .mirror = true });
    const layer = r.layers[0].?.target.id;
    const backdrop = r.backdrop.?.target.id;
    const mirror = r.water_mirror.?.id;
    try r.prepareTargets(side, side, 0, .{});
    if (r.layers[0].?.target.id != layer or r.backdrop.?.target.id != backdrop or r.water_mirror.?.id != mirror) return error.UnusedTargetsReallocated;
    try r.prepareTargets(side / 2, side / 2, 0, .{});
    for (r.layers) |slot| if (slot != null) return error.StaleFoeLayer;
    if (r.backdrop != null or r.water_mirror != null) return error.StaleWaterTarget;
    if (gl.rlGetActiveFramebuffer() != target.id) return error.ResizeLostFramebuffer;
}
