const std = @import("std");
const rl = @import("raylib");
const render_target = @import("render_target.zig");

pub const Filter = enum {
    original,
    default,
    pixel,
    hard_pixel,
    crt,
    ps1,
    vhs,
    game_boy,

    pub fn displayName(self: Filter) [:0]const u8 {
        return switch (self) {
            .original => "Original",
            .default => "Default",
            .pixel => "Pixel",
            .hard_pixel => "Hard Pixel",
            .crt => "CRT",
            .ps1 => "PS1",
            .vhs => "VHS",
            .game_boy => "Game Boy",
        };
    }
};

pub const Effect = enum {
    pixelate,
    chroma,
    posterize,
    dither,
    gameboy,
    cga,
    palette,
    sepia,
    mono,
    amber,
    edges,
    scanlines,
    curve,
    vhs,
    grain,
    depth_blur,
    bloom,
    vignette,
    deep_shadows,
    bright_highlights,

    pub fn displayName(self: Effect) [:0]const u8 {
        return effect_info.get(self).name;
    }
};

const Info = struct {
    name: [:0]const u8,
    uniform: ?[:0]const u8,
    uniform_value: enum { scalar, tube_curve } = .scalar,
};
const effect_info = std.EnumArray(Effect, Info).init(.{
    .pixelate = .{ .name = "Pixelate", .uniform = null },
    .chroma = .{ .name = "Chroma Fringe", .uniform = "fChroma" },
    .posterize = .{ .name = "Posterize", .uniform = "fPosterize" },
    .dither = .{ .name = "Dither", .uniform = "fDither" },
    .gameboy = .{ .name = "Game Boy", .uniform = "fGameBoy" },
    .cga = .{ .name = "CGA", .uniform = "fCGA" },
    .palette = .{ .name = "Palette 16", .uniform = "fPalette" },
    .sepia = .{ .name = "Sepia", .uniform = "fSepia" },
    .mono = .{ .name = "Mono", .uniform = "fMono" },
    .amber = .{ .name = "Amber CRT", .uniform = "fAmber" },
    .edges = .{ .name = "Ink Edges", .uniform = "fEdges" },
    .scanlines = .{ .name = "Scanlines", .uniform = "fScanlines" },
    .curve = .{ .name = "CRT Curve", .uniform = "fCurve", .uniform_value = .tube_curve },
    .vhs = .{ .name = "VHS", .uniform = "fVHS" },
    .grain = .{ .name = "Film Grain", .uniform = "fGrain" },
    .depth_blur = .{ .name = "Depth Blur", .uniform = "fDepthBlur" },
    .bloom = .{ .name = "Bloom", .uniform = "fBloom" },
    .vignette = .{ .name = "Vignette", .uniform = "fVignette" },
    .deep_shadows = .{ .name = "Deep Shadows", .uniform = "fDeepShadows" },
    .bright_highlights = .{ .name = "Bright Highlights", .uniform = "fBrightHighlights" },
});

const effect_uniform_glsl = blk: {
    var source: []const u8 = "";
    for (std.enums.values(Effect)) |effect| {
        const info = effect_info.get(effect);
        const name = info.uniform orelse continue;
        const glsl_type = switch (info.uniform_value) {
            .scalar => "float",
            .tube_curve => "vec4",
        };
        source = source ++ "uniform " ++ glsl_type ++ " " ++ name ++ ";\n";
    }
    break :blk source;
};

const Values = std.EnumArray(Effect, f32);
const Stop = struct { strength: f32, lines: f32 };
const pixel_stop = Stop{ .strength = 0.35, .lines = 240 };
const game_boy_stop = Stop{ .strength = 0.45, .lines = 144 };
const raster_stops = [_]Stop{ pixel_stop, game_boy_stop, .{ .strength = 1, .lines = 72 } };
const tube = struct {
    fn coefficients(strength: f32) rl.Vector4 {
        const amount = strength * (1.5 - 0.5 * strength);
        return rl.Vector4.init(0.14 * amount, 0.18 * amount, 0.18, 1.24);
    }

    // `Settings.curvePointer` is this mapping on the CPU.
    const glsl =
        \\vec2 tubeUV(vec2 uv, vec4 curve){
        \\  vec2 p = 2.0*uv - 1.0;
        \\  vec2 square = p*p;
        \\  return 0.5 + 0.5*p*(1.0 + curve.xy*(square.yx + curve.z*square))/(1.0 + curve.w*curve.xy);
        \\}
        \\
    ;
};
const title_cycle: f32 = 8;
const title_speed: f32 = 0.8;
const title_burn = [4]f32{ 3.7, 5.5, 5.8, 7.4 };
const title_embers: f32 = 2.7;
const title_dissolved: f32 = 5.7;
comptime {
    std.debug.assert(title_burn[1] <= title_dissolved and title_dissolved <= title_burn[2]);
}
const Lens = extern struct { near: f32 = 0, far: f32 = 1, focus: f32 = 1, perspective: f32 = 0 };
const film_fragment = render_target.luma_glsl ++ render_target.linear_depth_glsl ++ render_target.glslChannels(Lens, "lens") ++ tube.glsl ++ effect_uniform_glsl ++
    std.fmt.comptimePrint("const float titleCycle = {d:.1}, titleEmbers = {d:.1};\nconst vec4 titleBurn = {s};\n", .{ title_cycle, title_embers, render_target.glslVec(title_burn) }) ++ @embedFile("retro.frag");

pub const Settings = struct {
    preset: Filter = .original,
    values: Values = .initFill(0),
    multisample: bool = true,
    force_target: bool = false,

    pub fn fromPreset(preset: Filter) Settings {
        var s = Settings{ .preset = preset };
        switch (preset) {
            .original => {},
            .default => {
                s.set(.pixelate, 0.20);
                s.set(.chroma, 0.20);
                s.set(.dither, 0.15);
                s.set(.depth_blur, 0.20);
                s.set(.bloom, 0.50);
                s.set(.vignette, 0.30);
                s.set(.deep_shadows, 0.25);
                s.set(.bright_highlights, 0.30);
                s.set(.gameboy, 0.02);
                s.set(.cga, 0.05);
                s.set(.palette, 0.05);
                s.set(.sepia, 0.03);
                s.set(.amber, 0.05);
                s.set(.scanlines, 0.30);
                s.set(.curve, 0.05);
                s.set(.edges, 0.15);
            },
            .pixel => s.set(.pixelate, pixel_stop.strength),
            .hard_pixel => {
                s.set(.pixelate, pixel_stop.strength);
                s.set(.posterize, 0.25);
                s.multisample = false;
            },
            .crt => {
                s.set(.scanlines, 0.60);
                s.set(.chroma, 0.45);
                s.set(.curve, 0.55);
                s.set(.grain, 0.25);
            },
            .ps1 => {
                s.set(.pixelate, pixel_stop.strength);
                s.set(.dither, 0.55);
                s.set(.posterize, 0.25);
            },
            .vhs => {
                s.set(.vhs, 0.65);
                s.set(.chroma, 0.55);
                s.set(.grain, 0.35);
                s.set(.sepia, 0.15);
            },
            .game_boy => {
                s.set(.gameboy, 1);
                s.set(.pixelate, game_boy_stop.strength);
                s.set(.dither, 0.4);
            },
        }
        return s;
    }

    pub fn selectPreset(s: *Settings, preset: Filter) void {
        s.* = fromPreset(preset);
    }
    pub fn set(s: *Settings, effect: Effect, strength: f32) void {
        const amount = if (!std.math.isFinite(strength) or strength < 0.000001) 0 else if (strength > 0.999999) 1 else strength;
        s.values.set(effect, amount);
    }
    pub fn value(s: *const Settings, effect: Effect) f32 {
        return s.values.get(effect);
    }
    pub fn active(s: *const Settings) bool {
        if (s.force_target) return true;
        for (s.values.values) |a| if (a > 0) return true;
        return false;
    }
    fn needsShader(s: *const Settings) bool {
        for (std.enums.values(Effect)) |effect| {
            if (effect_info.get(effect).uniform != null and s.value(effect) > 0) return true;
        }
        return false;
    }

    pub fn curvePointer(s: *const Settings, pixel: rl.Vector2, w: f32, h: f32) rl.Vector2 {
        const strength = s.value(.curve);
        if (strength == 0 or w <= 0 or h <= 0) return pixel;
        const c = tube.coefficients(strength);
        const x = 2 * pixel.x / w - 1;
        const y = 2 * pixel.y / h - 1;
        return rl.Vector2.init(
            w * (0.5 + 0.5 * x * (1 + c.x * (y * y + c.z * x * x)) / (1 + c.w * c.x)),
            h * (0.5 + 0.5 * y * (1 + c.y * (x * x + c.z * y * y)) / (1 + c.w * c.y)),
        );
    }

    pub fn rayAt(s: *const Settings, camera: rl.Camera3D, pixel: rl.Vector2, size: rl.Vector2) rl.Ray {
        const w = @round(size.x);
        const h = @round(size.y);
        return rl.getScreenToWorldRayEx(s.curvePointer(pixel, w, h), camera, @intFromFloat(w), @intFromFloat(h));
    }

    pub fn projectWorld(s: *const Settings, world: rl.Vector3, camera: rl.Camera3D, size: rl.Vector2) rl.Vector2 {
        return Projector.init(camera, size, s).project(world);
    }

    pub fn curvePadding(s: *const Settings, size: rl.Vector2) rl.Vector2 {
        const c = tube.coefficients(s.value(.curve));
        const span = @max(c.w, @abs(1 + c.z - c.w));
        return .init(0.5 * size.x * c.x * span / (1 + c.w * c.x), 0.5 * size.y * c.y * span / (1 + c.w * c.y));
    }

    pub fn curveProjection(s: *const Settings, pixel: rl.Vector2, w: f32, h: f32) rl.Vector2 {
        if (s.value(.curve) == 0 or w <= 0 or h <= 0) return pixel;
        var display = pixel;
        for (0..12) |_| {
            const probe = rl.Vector2.init(std.math.clamp(display.x, 0, w), std.math.clamp(display.y, 0, h));
            const tap = s.curvePointer(probe, w, h);
            const next = rl.Vector2.init(pixel.x + (probe.x - tap.x), pixel.y + (probe.y - tap.y));
            if (@max(@abs(next.x - display.x), @abs(next.y - display.y)) < 0.01) return next;
            display = next;
        }
        return display;
    }
};

pub const crystal_scene = blk: {
    @setEvalBranchQuota(10_000);
    var s = Settings{};
    s.set(.pixelate, 0.204);
    s.set(.chroma, 0.355);
    s.set(.posterize, 0.158);
    s.set(.dither, 0.331);
    s.set(.gameboy, 0.02);
    s.set(.cga, 0.10);
    s.set(.palette, 0.05);
    s.set(.sepia, 0.03);
    s.set(.amber, 0.10);
    s.set(.edges, 0.15);
    s.set(.scanlines, 0.30);
    s.set(.curve, 0.60);
    s.set(.depth_blur, 0.20);
    s.set(.bloom, 0.846);
    s.set(.vignette, 0.704);
    s.set(.deep_shadows, 0.527);
    s.set(.bright_highlights, 0.211);
    break :blk s;
};

pub const Projector = struct {
    view: rl.Matrix,
    projection: rl.Matrix,
    size: rl.Vector2,
    settings: *const Settings,

    pub fn init(camera: rl.Camera3D, size: rl.Vector2, settings: *const Settings) Projector {
        const w = @round(size.x);
        const h = @round(size.y);
        const aspect = @as(f64, w) / @as(f64, h);
        const near = rl.gl.rlGetCullDistanceNear();
        const far = rl.gl.rlGetCullDistanceFar();
        const top = @as(f64, camera.fovy) * 0.5;
        const right = top * aspect;
        return .{
            .view = rl.getCameraMatrix(camera),
            .projection = switch (camera.projection) {
                .perspective => rl.math.matrixPerspective(camera.fovy * (std.math.pi / 180.0), aspect, near, far),
                .orthographic => rl.math.matrixOrtho(-right, right, -top, top, near, far),
            },
            .size = .init(w, h),
            .settings = settings,
        };
    }

    pub fn project(p: *const Projector, world: rl.Vector3) rl.Vector2 {
        return p.pixelAt(p.clipPoint(world));
    }

    pub fn projectClipped(p: *const Projector, world: rl.Vector3) ?rl.Vector2 {
        const clip = p.clipPoint(world);
        if (clip.w <= 0 or @abs(clip.z) > clip.w) return null;
        return p.pixelAt(clip);
    }

    fn clipPoint(p: *const Projector, world: rl.Vector3) rl.Vector4 {
        const view = rl.math.quaternionTransform(.init(world.x, world.y, world.z, 1), p.view);
        return rl.math.quaternionTransform(view, p.projection);
    }

    fn pixelAt(p: *const Projector, clip: rl.Vector4) rl.Vector2 {
        const x = (clip.x / clip.w + 1) * 0.5 * p.size.x;
        const y = (1 - clip.y / clip.w) * 0.5 * p.size.y;
        return p.settings.curveProjection(.init(x, y), p.size.x, p.size.y);
    }
};

const Size = struct {
    width: i32,
    height: i32,

    fn window() Size {
        const pixels = render_target.windowPixels();
        return .{ .width = @intFromFloat(pixels.x), .height = @intFromFloat(pixels.y) };
    }
    fn rect(s: Size) rl.Rectangle {
        return .init(0, 0, @floatFromInt(s.width), @floatFromInt(s.height));
    }
    fn aspect(s: Size) f32 {
        return @as(f32, @floatFromInt(s.width)) / @as(f32, @floatFromInt(s.height));
    }
    fn raster(s: Size, strength: f32) Size {
        if (strength == 0) return s;
        var from = Stop{ .strength = 0, .lines = @floatFromInt(s.height) };
        const lines = for (raster_stops) |to| {
            if (strength <= to.strength) break std.math.lerp(from.lines, to.lines, (strength - from.strength) / (to.strength - from.strength));
            from = to;
        } else from.lines;
        return s.limitHeight(@intFromFloat(@round(lines)));
    }
    fn limitHeight(s: Size, lines: i32) Size {
        const height = @min(s.height, lines);
        const width = @divTrunc(@as(i64, s.width) * height + @divTrunc(s.height, 2), s.height);
        return .{ .width = @intCast(@max(1, width)), .height = height };
    }
    fn scene(s: Size, settings: *const Settings) Size {
        return s.raster(settings.value(.pixelate));
    }
};

const FilmUniform = enum { resolution, time, lens, sceneDepth, desaturation, titlePhase, titleSeed, titleOpacity };

const EffectUniform = blk: {
    var fields: []const std.builtin.Type.EnumField = &.{};
    for (std.enums.values(Effect)) |effect| if (effect_info.get(effect).uniform) |name| {
        fields = fields ++ [_]std.builtin.Type.EnumField{.{ .name = name, .value = @intFromEnum(effect) }};
    };
    break :blk @Type(.{ .@"enum" = .{ .tag_type = @typeInfo(Effect).@"enum".tag_type, .fields = fields, .decls = &.{}, .is_exhaustive = true } });
};

const Film = struct {
    shader: rl.Shader,
    effects: render_target.Locations(EffectUniform),
    uniforms: render_target.Locations(FilmUniform),
    applied: ?Values = null,
    desaturation: f32 = 0,
    size: Size = .{ .width = 0, .height = 0 },

    fn init(comptime title: bool) !Film {
        const defines = if (title) "#define MENU_TITLE\n" else "";
        const shader = try render_target.loadShader(null, render_target.glsl(defines ++ film_fragment), error.FilterShaderFailed);
        errdefer rl.unloadShader(shader);
        const effects = render_target.requireLocations(EffectUniform, shader) catch return error.FilterUniformMissing;
        return .{ .shader = shader, .effects = effects, .uniforms = render_target.locations(FilmUniform, shader) };
    }

    fn bind(f: *Film, s: *const Settings, size: Size, seconds: f32, desaturation: f32) void {
        if (!std.meta.eql(f.size, size)) {
            const res = rl.Vector2.init(@floatFromInt(size.width), @floatFromInt(size.height));
            f.uniforms.put(f.shader, .resolution, res);
            f.size = size;
        }
        for (std.enums.values(EffectUniform)) |uniform| {
            const effect: Effect = @enumFromInt(@intFromEnum(uniform));
            const strength = s.value(effect);
            if (f.applied != null and f.applied.?.get(effect) == strength) continue;
            switch (effect_info.get(effect).uniform_value) {
                .scalar => f.effects.put(f.shader, uniform, strength),
                .tube_curve => f.effects.put(f.shader, uniform, tube.coefficients(strength)),
            }
        }
        f.applied = s.values;
        if (f.desaturation != desaturation) {
            f.uniforms.put(f.shader, .desaturation, desaturation);
            f.desaturation = desaturation;
        }
        if (s.value(.vhs) > 0 or s.value(.grain) > 0) f.uniforms.put(f.shader, .time, seconds);
        rl.beginShaderMode(f.shader);
    }
};

pub const SceneTone = struct {
    desaturation: f32,
    tint: rl.Color,

    pub fn init(fall: f32, blindness: f32) SceneTone {
        const light = 1 - 0.30 * blindness;
        return .{
            .desaturation = @max(fall, 0.65 * blindness),
            .tint = @import("calc.zig").opaqueColor(.init(light, light, light)),
        };
    }
};

test "blindness dims the scene and leaves some color until death" {
    const clear = SceneTone.init(0, 0);
    const lifting = SceneTone.init(0, 0.5);
    const blind = SceneTone.init(0, 1);
    try std.testing.expectEqual(rl.Color.white, clear.tint);
    try std.testing.expectEqual(@as(f32, 0), clear.desaturation);
    try std.testing.expect(blind.tint.r < 200 and blind.tint.r > 150 and blind.tint.a == 255);
    try std.testing.expect(blind.desaturation > 0.5 and blind.desaturation < 0.8);
    try std.testing.expect(lifting.tint.r > blind.tint.r and lifting.tint.r < clear.tint.r);
    try std.testing.expectApproxEqAbs(blind.desaturation / 2, lifting.desaturation, 0.001);
    try std.testing.expectEqual(@as(f32, 1), SceneTone.init(1, 1).desaturation);
}

pub const Screen = struct {
    title: bool = false,
    color_only: bool = false,
    target: ?rl.RenderTexture2D = null,
    film: ?Film = null,
    linear: bool = false,
    failed_direct_size: ?Size = null,
    lens: Lens = .{},
    title_font: ?u32 = null,

    pub fn setFocus(s: *Screen, camera: rl.Camera3D, point: rl.Vector3) void {
        const direction = render_target.cameraForward(camera);
        const focus = rl.math.vector3DotProduct(rl.math.vector3Subtract(point, camera.position), direction);
        s.lens = .{
            .near = @floatCast(rl.gl.rlGetCullDistanceNear()),
            .far = @floatCast(rl.gl.rlGetCullDistanceFar()),
            .focus = focus,
            .perspective = @floatFromInt(@intFromBool(camera.projection == .perspective)),
        };
    }

    pub fn prepare(s: *Screen, settings: *const Settings) !void {
        if (!s.title and !settings.active()) return;
        try s.prepareFilm(settings, 0);
        const size = Size.window().scene(settings);
        try s.prepareTarget(size, settings.value(.pixelate) == 0);
    }

    pub fn prepareGraphic(s: *Screen, settings: *const Settings, dest: rl.Rectangle) !void {
        try s.prepareFilm(settings, 0);
        const strength = settings.value(.pixelate);
        const window = Size.window();
        const raster = window.raster(strength);
        const density = @as(f32, @floatFromInt(raster.height)) / @as(f32, @floatFromInt(window.height));
        const height: i32 = @intFromFloat(@max(16, @ceil(dest.height * density * (if (strength == 0) @as(f32, 2) else 1))));
        const width: i32 = @intFromFloat(@round(dest.width / dest.height * @as(f32, @floatFromInt(height))));
        try s.prepareTarget(.{ .width = width, .height = height }, strength == 0);
    }

    const inset_share = 4;

    pub fn prepareSquare(s: *Screen, settings: *const Settings, side: i32) !f32 {
        try s.prepareFilm(settings, 0);
        const strength = settings.value(.pixelate);
        const lines = @divTrunc((Size{ .width = side * inset_share, .height = side * inset_share }).raster(strength).height, inset_share);
        const size = Size{ .width = lines, .height = lines };
        try s.prepareTarget(size, strength == 0);
        return @floatFromInt(size.height);
    }

    fn needsFilm(s: *const Screen, settings: *const Settings, desaturation: f32) bool {
        return s.title or desaturation > 0 or settings.needsShader();
    }

    fn prepareFilm(s: *Screen, settings: *const Settings, desaturation: f32) !void {
        if (s.film == null and s.needsFilm(settings, desaturation)) s.film = if (s.title) try Film.init(true) else try Film.init(false);
    }

    fn prepareTarget(s: *Screen, size: Size, linear: bool) !void {
        const fresh = if (s.color_only)
            try render_target.ensureColor(&s.target, size.width, size.height)
        else
            try render_target.ensure(&s.target, size.width, size.height, true);
        const texture = s.target.?.texture;
        if (fresh) {
            s.title_font = null;
            rl.setTextureWrap(texture, .clamp);
        }
        if (fresh or linear != s.linear) {
            rl.setTextureFilter(texture, if (linear) .bilinear else .point);
            s.linear = linear;
        }
    }

    pub fn retainDirect(s: *Screen) !void {
        const size = Size{ .width = rl.getRenderWidth(), .height = rl.getRenderHeight() };
        if (s.failed_direct_size) |failed| if (std.meta.eql(failed, size)) return error.DirectTargetUnavailable;
        s.prepareTarget(size, false) catch |err| {
            s.failed_direct_size = size;
            return err;
        };
        s.failed_direct_size = null;
        s.title_font = null;
        rl.gl.rlDrawRenderBatchActive();
        // Resolve after the menu so its edges retain the window's multisampling.
        render_target.blit(0, s.target.?.id, size.width, size.height, render_target.color_buffer_bit);
    }

    pub fn presentDirect(s: *Screen) void {
        rl.gl.rlDisableColorBlend();
        s.present(&.{}, 0);
        rl.gl.rlDrawRenderBatchActive();
        rl.gl.rlEnableColorBlend();
    }
    pub fn begin(s: *Screen, background: rl.Color) void {
        s.title_font = null;
        rl.beginTextureMode(s.target.?);
        rl.clearBackground(background);
    }
    pub fn matchWindowAspect(s: *const Screen) void {
        const texture = s.target.?.texture;
        const size = Size{ .width = texture.width, .height = texture.height };
        var projection = rl.gl.rlGetMatrixProjection();
        projection.m0 *= size.aspect() / render_target.windowAspect();
        rl.gl.rlSetMatrixProjection(projection);
    }
    pub fn present(s: *Screen, settings: *const Settings, seconds: f32) void {
        s.presentAt(settings, seconds, Size.window().rect());
    }

    pub fn presentScene(s: *Screen, settings: *const Settings, seconds: f32, tone: SceneTone) !void {
        try s.prepareFilm(settings, tone.desaturation);
        if (!settings.active()) try s.retainDirect();
        rl.gl.rlDisableColorBlend();
        s.presentLayer(settings, seconds, Size.window().rect(), 0, 0, 1, tone.desaturation, tone.tint);
        rl.gl.rlDrawRenderBatchActive();
        rl.gl.rlEnableColorBlend();
    }

    pub fn presentAt(s: *Screen, settings: *const Settings, seconds: f32, dest: rl.Rectangle) void {
        const clock = seconds * title_speed;
        s.presentLayer(settings, seconds, dest, @mod(clock, title_cycle), @mod(@floor(clock / title_cycle), 97), 1, 0, .white);
    }

    pub fn presentGraphic(s: *Screen, settings: *const Settings, seconds: f32, dest: rl.Rectangle, opacity: f32) void {
        s.presentLayer(settings, seconds, dest, 0, 0, 1, 0, rl.Color.white.fade(opacity));
    }

    pub fn presentDissolvingTitle(s: *Screen, dest: rl.Rectangle, progress: f32, opacity: f32) void {
        s.presentLayer(&.{}, 0, dest, title_dissolved * @sqrt(progress), 0, opacity, 0, .white);
    }

    fn presentLayer(s: *Screen, settings: *const Settings, seconds: f32, dest: rl.Rectangle, phase: f32, seed: f32, opacity: f32, desaturation: f32, tint: rl.Color) void {
        const texture = s.target.?.texture;
        const source = render_target.flippedSource(texture);
        const filtered = s.needsFilm(settings, desaturation);
        if (filtered) {
            const film = &s.film.?;
            film.bind(settings, .{ .width = texture.width, .height = texture.height }, seconds, desaturation);
            if (s.title) {
                film.uniforms.put(film.shader, .titlePhase, phase);
                film.uniforms.put(film.shader, .titleSeed, seed);
                film.uniforms.put(film.shader, .titleOpacity, opacity);
            }
            if (settings.value(.depth_blur) > 0) {
                film.uniforms.put(film.shader, .lens, @as(rl.Vector4, @bitCast(s.lens)));
                rl.setShaderValueTexture(film.shader, film.uniforms.get(.sceneDepth), s.target.?.depth);
            }
        }
        rl.drawTexturePro(texture, source, dest, rl.Vector2.init(0, 0), 0, tint);
        if (filtered) rl.endShaderMode();
    }
    pub fn deinit(s: *Screen) void {
        if (s.target) |target| rl.unloadRenderTexture(target);
        if (s.film) |film| rl.unloadShader(film.shader);
    }
};

test "selecting a preset clears old effects; zero sliders restore the direct scene" {
    var s = Settings.fromPreset(.game_boy);
    try std.testing.expect(s.active());
    s.set(.amber, 1.2);
    try std.testing.expect(s.value(.amber) == 1);
    s.selectPreset(.vhs);
    try std.testing.expectEqual(Settings.fromPreset(.vhs), s);
    for (std.enums.values(Effect)) |effect| s.set(effect, 0);
    try std.testing.expect(!s.active());
    s.set(.posterize, 0.25);
    for (0..5) |_| s.set(.posterize, s.value(.posterize) - 0.05);
    try std.testing.expect(s.value(.posterize) == 0 and !s.active());
}

test "a forced scene target keeps window resolution unless the filter pixelates it" {
    const settings = Settings{ .force_target = true, .multisample = false };
    try std.testing.expect(settings.active() and !settings.needsShader());
    var pixels = settings;
    pixels.set(.pixelate, pixel_stop.strength);
    for ([_]Size{ .{ .width = 400, .height = 300 }, .{ .width = 1920, .height = 1080 }, .{ .width = 3840, .height = 2160 } }) |window| {
        try std.testing.expectEqual(window, window.scene(&settings));
        try std.testing.expectEqual(window.raster(pixel_stop.strength), window.scene(&pixels));
    }
}

test "raster sizes fit the window and preserve target framing" {
    for ([_]Size{ .{ .width = 1280, .height = 720 }, .{ .width = 760, .height = 1080 }, .{ .width = 3295, .height = 719 }, .{ .width = 190, .height = 103 } }) |w| {
        for ([_]f32{ 0, 0.15, 0.35, 0.45, 0.7, 1 }) |strength| {
            const t = w.raster(strength);
            try std.testing.expect(t.width > 0 and t.height > 0 and t.height <= w.height);
            try std.testing.expect(@abs(t.aspect() - w.aspect()) <= 0.5 / @as(f32, @floatFromInt(t.height)) + 1e-6);
        }
    }
}

test "curved cursor and world label round trip at center, sides and corners" {
    var s = Settings{};
    for ([_]f32{ 0, 0.15, 0.55, 1 }) |curve| {
        s.set(.curve, curve);
        for ([_]f32{ 0, 640, 1280 }) |x| for ([_]f32{ 0, 360, 720 }) |y| {
            const p = rl.Vector2.init(x, y);
            const displayed = s.curveProjection(s.curvePointer(p, 1280, 720), 1280, 720);
            try std.testing.expectApproxEqAbs(x, displayed.x, 0.03);
            try std.testing.expectApproxEqAbs(y, displayed.y, 0.03);
        };
    }
}

test "a reused projector matches raylib for both camera modes and tube settings" {
    var settings = Settings{};
    const size = rl.Vector2.init(1279, 721);
    for (std.enums.values(rl.CameraProjection)) |mode| {
        const camera = rl.Camera3D{ .position = .init(3, 17, 15), .target = .init(3, 0, 0), .up = .init(0, 1, 0), .fovy = if (mode == .orthographic) 12 else 48, .projection = mode };
        for ([_]f32{ 0, 0.7 }) |curve| {
            settings.set(.curve, curve);
            const projector = Projector.init(camera, size, &settings);
            for ([_]rl.Vector3{ .init(3, 0, 0), .init(-5, 2, 2), .init(11, -2, -7) }) |point| {
                const pixel = rl.getWorldToScreenEx(point, camera, 1279, 721);
                const expected = settings.curveProjection(pixel, size.x, size.y);
                const actual = projector.project(point);
                try std.testing.expectApproxEqAbs(expected.x, actual.x, 0.001);
                try std.testing.expectApproxEqAbs(expected.y, actual.y, 0.001);
                if (actual.x >= 0 and actual.x <= size.x and actual.y >= 0 and actual.y <= size.y) {
                    const ray = settings.rayAt(camera, actual, size);
                    const along = rl.math.vector3DotProduct(point.subtract(ray.position), ray.direction);
                    try std.testing.expect(rl.math.vector3Distance(point, ray.position.add(ray.direction.scale(along))) < 0.005);
                }
            }
        }
    }
}
