const std = @import("std");
const rl = @import("raylib");
const gl = rl.gl;
const relief = @import("relief.zig");

pub const ShadowUniform = enum { opacity, vertexOpacity, sceneryTime };
pub const ShadowUniforms = Locations(ShadowUniform);

pub const depth_buffer_bit: i32 = 0x0100;
pub const color_buffer_bit: i32 = 0x4000;

pub const glsl_version = "#version 330\n";
pub const gl_callconv: std.builtin.CallingConvention = if (@import("builtin").os.tag == .windows) .winapi else .c;
pub const luma_weights = [3]f32{ 0.299, 0.587, 0.114 };
pub const rec709_weights = [3]f32{ 0.2126, 0.7152, 0.0722 };
pub const luma_glsl = std.fmt.comptimePrint("float luma(vec3 c) {{ return dot(c, {s}); }}\n", .{glslVec(luma_weights)});

pub const linear_depth_glsl = "float linearDepth(float d, float n, float f) { return n * f / (f - d * (f - n)); }\n";

pub fn luma(c: rl.Color) f32 {
    return (luma_weights[0] * @as(f32, @floatFromInt(c.r)) + luma_weights[1] * @as(f32, @floatFromInt(c.g)) + luma_weights[2] * @as(f32, @floatFromInt(c.b))) / 255.0;
}

pub fn glslFloat(comptime x: f32) []const u8 {
    const digits = std.fmt.comptimePrint("{d}", .{x});
    return if (std.mem.indexOfAny(u8, digits, ".e") == null) digits ++ ".0" else digits;
}

pub fn glslVec(comptime v: anytype) []const u8 {
    return comptime blk: {
        var list: []const u8 = "";
        for (v, 0..) |x, i| list = list ++ (if (i == 0) "" else ", ") ++ std.fmt.comptimePrint("{d}", .{x});
        break :blk std.fmt.comptimePrint("vec{d}(", .{v.len}) ++ list ++ ")";
    };
}

pub fn glslArray(comptime T: []const u8, comptime name: []const u8, comptime size: []const u8, comptime elements: []const []const u8) []const u8 {
    var list: []const u8 = "";
    for (elements, 0..) |element, i| list = list ++ (if (i == 0) "" else ",") ++ element;
    // NVIDIA copies dynamically indexed const arrays per fragment. Initialized uniforms stay in constant memory.
    return "uniform " ++ T ++ " " ++ name ++ "[" ++ size ++ "] = " ++ T ++ "[" ++ size ++ "](" ++ list ++ ");\n";
}

pub fn uniformRegisters(source: []const u8) usize {
    var total: usize = 0;
    var lines = std.mem.tokenizeAny(u8, source, "\r\n");
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (!std.mem.startsWith(u8, line, "uniform ")) continue;
        var words = std.mem.tokenizeAny(u8, line["uniform ".len..], " \t;=[");
        const kind = words.next() orelse continue;
        const slots = registerSlots(kind);
        if (slots == 0) continue;
        const declaration = line[0 .. std.mem.indexOfAny(u8, line, "=;") orelse line.len];
        const open = std.mem.indexOfScalar(u8, declaration, '[') orelse {
            total += slots * (1 + std.mem.count(u8, declaration, ","));
            continue;
        };
        const close = std.mem.indexOfScalarPos(u8, line, open, ']') orelse continue;
        const size = std.mem.trim(u8, line[open + 1 .. close], " ");
        const count = std.fmt.parseInt(usize, size, 10) catch if (size.len == 0) initializerCount(line) else namedConstant(source, size) orelse initializerCount(line);
        total += slots * count;
    }
    return total;
}

fn registerSlots(kind: []const u8) usize {
    if (std.mem.startsWith(u8, kind, "sampler")) return 0;
    if (std.mem.eql(u8, kind, "mat2")) return 2;
    if (std.mem.eql(u8, kind, "mat3")) return 3;
    if (std.mem.eql(u8, kind, "mat4")) return 4;
    return 1;
}

fn initializerCount(line: []const u8) usize {
    const start = std.mem.indexOfPos(u8, line, std.mem.indexOfScalar(u8, line, '=') orelse return 1, "(") orelse return 1;
    var depth: usize = 0;
    var count: usize = 1;
    for (line[start + 1 ..]) |c| switch (c) {
        '(' => depth += 1,
        ')' => if (depth == 0) break else {
            depth -= 1;
        },
        ',' => if (depth == 0) {
            count += 1;
        },
        else => {},
    };
    return count;
}

fn namedConstant(source: []const u8, name: []const u8) ?usize {
    var at: usize = 0;
    while (std.mem.indexOfPos(u8, source, at, name)) |i| : (at = i + name.len) {
        if (i > 0 and (std.ascii.isAlphanumeric(source[i - 1]) or source[i - 1] == '_')) continue;
        var rest = std.mem.trimLeft(u8, source[i + name.len ..], " ");
        if (rest.len == 0 or rest[0] != '=') continue;
        rest = std.mem.trimLeft(u8, rest[1..], " ");
        var end: usize = 0;
        while (end < rest.len and std.ascii.isDigit(rest[end])) end += 1;
        if (end > 0) return std.fmt.parseInt(usize, rest[0..end], 10) catch null;
    }
    return null;
}

test "uniform registers count arrays by element, matrices by column and skip samplers" {
    const source =
        \\const int partCount = 3, other = 9;
        \\uniform sampler2D map;
        \\uniform vec3 eye = vec3(0,1,2);
        \\uniform int groundBlockCount, trunkCount, brazierCount;
        \\uniform mat4 view;
        \\uniform vec4 dyes[partCount] = vec4[partCount](vec4(1,2,3,4),vec4(1,2,3,4),vec4(1,2,3,4));
        \\uniform ivec2 turns[] = ivec2[](ivec2(0,1),ivec2(2,3));
        \\uniform float rain[4];
    ;
    try std.testing.expectEqual(@as(usize, 1 + 3 + 4 + 3 + 2 + 4), uniformRegisters(source));
}

pub fn glsl(comptime body: []const u8) [:0]const u8 {
    return comptime blk: {
        const joined = glsl_version ++ body;
        var terminated: [joined.len:0]u8 = undefined;
        @memcpy(terminated[0..joined.len], joined);
        const final = terminated;
        break :blk &final;
    };
}

pub fn floatChannel(comptime T: type, comptime field: []const u8) usize {
    comptime std.debug.assert(@FieldType(T, field) == f32);
    return @offsetOf(T, field) / @sizeOf(f32);
}

pub fn glslChannels(comptime T: type, comptime prefix: []const u8) []const u8 {
    return comptime blk: {
        var source: []const u8 = "";
        for (std.meta.fieldNames(T)) |field| {
            source = source ++ std.fmt.comptimePrint("const int {s}_{s} = {d};\n", .{ prefix, field, floatChannel(T, field) });
        }
        break :blk source;
    };
}

pub fn glslEnum(comptime E: type, comptime prefix: []const u8) []const u8 {
    return comptime blk: {
        var source: []const u8 = "";
        for (std.enums.values(E)) |value| {
            source = source ++ std.fmt.comptimePrint("const int {s}_{s} = {d};\n", .{ prefix, @tagName(value), @intFromEnum(value) });
        }
        break :blk source;
    };
}

// raylib falls back to its default shader instead of failing.
pub fn loadShader(vertex: ?[:0]const u8, fragment: ?[:0]const u8, failure: anyerror) !rl.Shader {
    const shader = try rl.loadShaderFromMemory(vertex, fragment);
    if (shader.id == gl.rlGetShaderIdDefault()) return failure;
    return shader;
}

pub fn Locations(comptime E: type) type {
    return struct {
        ids: std.EnumArray(E, i32),

        const Self = @This();

        pub fn get(l: Self, key: E) i32 {
            return l.ids.get(key);
        }

        pub fn put(l: Self, shader: rl.Shader, key: E, value: anytype) void {
            const T = @TypeOf(value);
            if (T == rl.Matrix) return rl.setShaderValueMatrix(shader, l.get(key), value);
            if (T == bool) return l.put(shader, key, @as(i32, @intFromBool(value)));
            if (T == usize) return l.put(shader, key, @as(i32, @intCast(value)));
            const kind: rl.ShaderUniformDataType = switch (T) {
                f32 => .float,
                i32 => .int,
                [2]i32 => .ivec2,
                rl.Vector2 => .vec2,
                rl.Vector3 => .vec3,
                rl.Vector4 => .vec4,
                else => @compileError("no uniform type for " ++ @typeName(T)),
            };
            rl.setShaderValue(shader, l.get(key), &value, kind);
        }

        pub fn putArray(l: Self, shader: rl.Shader, key: E, values: anytype) void {
            if (values.len == 0) return;
            const kind: rl.ShaderUniformDataType = switch (@TypeOf(values[0])) {
                f32 => .float,
                rl.Vector4 => .vec4,
                [4]i32 => .ivec4,
                else => |T| @compileError("no array uniform type for " ++ @typeName(T)),
            };
            rl.setShaderValueV(shader, l.get(key), values.ptr, kind, @intCast(values.len));
        }
    };
}

// raylib ignores -1 locations for absent or optimized-out names.
pub fn locations(comptime E: type, shader: rl.Shader) Locations(E) {
    var found = std.EnumArray(E, i32).initUndefined();
    inline for (comptime std.enums.values(E)) |key| found.set(key, rl.getShaderLocation(shader, @tagName(key)));
    return .{ .ids = found };
}

pub fn requireLocations(comptime E: type, shader: rl.Shader) !Locations(E) {
    var found = std.EnumArray(E, i32).initUndefined();
    inline for (comptime std.enums.values(E)) |key| found.set(key, try requireLocation(shader, @tagName(key)));
    return .{ .ids = found };
}

pub fn requireLocation(shader: rl.Shader, name: [:0]const u8) !i32 {
    const location = rl.getShaderLocation(shader, name);
    if (location < 0) {
        std.log.err("Shader uniform {s} is missing", .{name});
        return error.UniformMissing;
    }
    return location;
}

pub fn bindSamplers(comptime E: type, shader: rl.Shader) !void {
    const found = try requireLocations(E, shader);
    inline for (comptime std.enums.values(E)) |sampler| found.put(shader, sampler, @as(i32, @intFromEnum(sampler)));
}

pub fn bindUnit(unit: i32, texture: ?u32) void {
    gl.rlActiveTextureSlot(unit);
    if (texture) |id| gl.rlEnableTexture(id) else gl.rlDisableTexture();
    gl.rlActiveTextureSlot(0);
}

pub fn activeViewProjection() rl.Matrix {
    return rl.math.matrixMultiply(gl.rlGetMatrixModelview(), gl.rlGetMatrixProjection());
}

pub fn cameraForward(camera: rl.Camera3D) rl.Vector3 {
    return rl.math.vector3Normalize(rl.math.vector3Subtract(camera.target, camera.position));
}

pub fn cameraBasis(camera: rl.Camera3D) struct { forward: rl.Vector3, right: rl.Vector3, up: rl.Vector3 } {
    const forward = cameraForward(camera);
    const right = rl.math.vector3Normalize(rl.math.vector3CrossProduct(forward, camera.up));
    return .{ .forward = forward, .right = right, .up = rl.math.vector3Normalize(rl.math.vector3CrossProduct(right, forward)) };
}

pub const OrthoProjection = struct {
    matrix: rl.Matrix,
    scale: rl.Vector2,
    low: rl.Vector2 = clip_low,
    high: rl.Vector2 = clip_high,

    pub fn init(matrix: rl.Matrix) OrthoProjection {
        const v = rl.Vector3.init;
        return .{ .matrix = matrix, .scale = rl.Vector2.init(
            rl.math.vector3Length(v(matrix.m0, matrix.m4, matrix.m8)),
            rl.math.vector3Length(v(matrix.m1, matrix.m5, matrix.m9)),
        ) };
    }

    pub const Ellipse = struct {
        x: f32,
        y: f32,
        rx: f32,
        ry: f32,

        pub fn reaches(s: Ellipse, low: rl.Vector2, high: rl.Vector2) bool {
            return s.x + s.rx >= low.x and s.x - s.rx <= high.x and s.y + s.ry >= low.y and s.y - s.ry <= high.y;
        }
    };

    pub const clip_low = rl.Vector2.init(-1, -1);
    pub const clip_high = rl.Vector2.init(1, 1);

    pub fn sphere(p: OrthoProjection, at: rl.Vector3, radius: f32) Ellipse {
        const m = p.matrix;
        return .{
            .x = at.x * m.m0 + at.y * m.m4 + at.z * m.m8 + m.m12,
            .y = at.x * m.m1 + at.y * m.m5 + at.z * m.m9 + m.m13,
            .rx = radius * p.scale.x,
            .ry = radius * p.scale.y,
        };
    }

    // The vertex shaders raise and lower drawn geometry by the ground relief.
    pub fn raised(p: OrthoProjection, bounds: Ellipse) Ellipse {
        var result = bounds;
        result.rx += @abs(p.matrix.m4) * relief.highest;
        result.ry += @abs(p.matrix.m5) * relief.highest;
        return result;
    }

    pub fn seesSphere(p: ?*const OrthoProjection, at: rl.Vector3, radius: f32) bool {
        const projection = p orelse return true;
        return projection.sphere(at, radius).reaches(projection.low, projection.high);
    }

    pub fn box(p: OrthoProjection, bounds: rl.BoundingBox) Ellipse {
        const m = p.matrix;
        const half = bounds.max.subtract(bounds.min).scale(0.5);
        var result = p.sphere(bounds.min.add(half), 0);
        result.rx = @abs(m.m0) * half.x + @abs(m.m4) * half.y + @abs(m.m8) * half.z;
        result.ry = @abs(m.m1) * half.x + @abs(m.m5) * half.y + @abs(m.m9) * half.z;
        return result;
    }
};

test "orthographic box bounds enclose each projected corner" {
    const v = rl.Vector3.init;
    const view = rl.math.matrixLookAt(v(6, 7, 8), v(0, 0, 0), v(0, 1, 0));
    const ortho = OrthoProjection.init(rl.math.matrixMultiply(view, rl.math.matrixOrtho(-4, 4, -3, 3, 0.1, 30)));
    const box = rl.BoundingBox{ .min = v(-1, 0, 1), .max = v(2, 3, 4) };
    const extent = ortho.box(box);
    for ([_]f32{ box.min.x, box.max.x }) |x| for ([_]f32{ box.min.y, box.max.y }) |y| for ([_]f32{ box.min.z, box.max.z }) |z| {
        const point = ortho.sphere(v(x, y, z), 0);
        try std.testing.expect(@abs(point.x - extent.x) <= extent.rx + 0.00001);
        try std.testing.expect(@abs(point.y - extent.y) <= extent.ry + 0.00001);
    };
}

pub fn windowPixels() rl.Vector2 {
    return .{ .x = @floatFromInt(@max(1, rl.getScreenWidth())), .y = @floatFromInt(@max(1, rl.getScreenHeight())) };
}

pub fn windowAspect() f32 {
    const p = windowPixels();
    return p.x / p.y;
}

pub fn blit(from: u32, to: u32, w: i32, h: i32, mask: i32) void {
    const active = gl.rlGetActiveFramebuffer();
    gl.rlBindFramebuffer(gl.rl_read_framebuffer, from);
    gl.rlBindFramebuffer(gl.rl_draw_framebuffer, to);
    gl.rlBlitFramebuffer(0, 0, w, h, 0, 0, w, h, mask);
    gl.rlBindFramebuffer(gl.rl_read_framebuffer, active);
    gl.rlBindFramebuffer(gl.rl_draw_framebuffer, active);
}

extern var glad_glGetFramebufferAttachmentParameteriv: *const fn (u32, u32, u32, *i32) callconv(gl_callconv) void;
extern var glad_glGenTextures: *const fn (i32, *u32) callconv(gl_callconv) void;
extern var glad_glBindTexture: *const fn (u32, u32) callconv(gl_callconv) void;
extern var glad_glTexImage2D: *const fn (u32, i32, i32, i32, i32, i32, u32, u32, ?*const anyopaque) callconv(gl_callconv) void;
extern var glad_glPixelStorei: *const fn (u32, i32) callconv(gl_callconv) void;
extern var glad_glGenRenderbuffers: *const fn (i32, *u32) callconv(gl_callconv) void;
extern var glad_glBindRenderbuffer: *const fn (u32, u32) callconv(gl_callconv) void;
extern var glad_glRenderbufferStorageMultisample: *const fn (u32, i32, u32, i32, i32) callconv(gl_callconv) void;
extern var glad_glDeleteRenderbuffers: *const fn (i32, *const u32) callconv(gl_callconv) void;

pub fn unpackRowLength(row_length: i32) void {
    glad_glPixelStorei(GL.unpack_row_length, row_length);
}

const GL = struct {
    const none = 0;
    const renderbuffer = 0x8D41;
    const rgba8 = 0x8058;
    const unpack_row_length = 0x0CF2;
    const float = gl.rl_float;
    const unsigned_int = 0x1405;
    const unsigned_int_24_8 = 0x84FA;
    const float_32_unsigned_int_24_8_rev = 0x8DAD;
    const depth_component = 0x1902;
    const depth_stencil = 0x84F9;
    const depth_component16 = 0x81A5;
    const depth_component24 = 0x81A6;
    const depth_component32 = 0x81A7;
    const depth_component32f = 0x8CAC;
    const depth24_stencil8 = 0x88F0;
    const depth32f_stencil8 = 0x8CAD;
    const default_depth = 0x1801;
    const default_stencil = 0x1802;
    const depth_attachment = 0x8D00;
    const stencil_attachment = 0x8D20;
    const object_type = 0x8CD0;
    const depth_size = 0x8216;
    const stencil_size = 0x8217;
    const component_type = 0x8211;
    const texture_2d = 0x0DE1;
};

pub const DepthFormat = struct {
    internal: i32,
    layout: u32,
    kind: u32,

    // Depth blits require matching sized formats.
    pub fn sized(bits: i32, stencil: i32, float: bool) !DepthFormat {
        if (stencil != 0) {
            if (stencil != 8) return error.DepthFormatUnsupported;
            if (float) return .{ .internal = GL.depth32f_stencil8, .layout = GL.depth_stencil, .kind = GL.float_32_unsigned_int_24_8_rev };
            if (bits == 24) return .{ .internal = GL.depth24_stencil8, .layout = GL.depth_stencil, .kind = GL.unsigned_int_24_8 };
            return error.DepthFormatUnsupported;
        }
        if (float) return .{ .internal = GL.depth_component32f, .layout = GL.depth_component, .kind = GL.float };
        const internal: i32 = switch (bits) {
            16 => GL.depth_component16,
            24 => GL.depth_component24,
            32 => GL.depth_component32,
            else => return error.DepthFormatUnsupported,
        };
        return .{ .internal = internal, .layout = GL.depth_component, .kind = GL.unsigned_int };
    }

    fn active(framebuffer_id: u32) !DepthFormat {
        const window = framebuffer_id == 0;
        const depth: u32 = if (window) GL.default_depth else GL.depth_attachment;
        const stencil: u32 = if (window) GL.default_stencil else GL.stencil_attachment;
        if (attachment(depth, GL.object_type) == GL.none) return error.NoDepthBuffer;
        const stencil_bits = if (attachment(stencil, GL.object_type) == GL.none) 0 else attachment(stencil, GL.stencil_size);
        return sized(attachment(depth, GL.depth_size), stencil_bits, attachment(depth, GL.component_type) == GL.float);
    }

    fn attachment(point: u32, name: u32) i32 {
        var value: i32 = 0;
        glad_glGetFramebufferAttachmentParameteriv(gl.rl_draw_framebuffer, point, name, &value);
        return value;
    }

    fn texture(f: DepthFormat, w: i32, h: i32) u32 {
        var id: u32 = 0;
        glad_glGenTextures(1, &id);
        if (id == 0) return 0;
        glad_glBindTexture(GL.texture_2d, id);
        glad_glTexImage2D(GL.texture_2d, 0, f.internal, w, h, 0, f.layout, f.kind, null);
        glad_glBindTexture(GL.texture_2d, 0);
        inline for (.{ .{ gl.rl_texture_min_filter, gl.rl_texture_filter_nearest }, .{ gl.rl_texture_mag_filter, gl.rl_texture_filter_nearest }, .{ gl.rl_texture_wrap_s, gl.rl_texture_wrap_clamp }, .{ gl.rl_texture_wrap_t, gl.rl_texture_wrap_clamp } }) |p|
            gl.rlTextureParameters(id, p[0], p[1]);
        return id;
    }
};

var framebuffer_generation: u64 = 0;

pub const SceneSamples = struct {
    id: u32 = 0,
    color: u32 = 0,
    width: i32 = 0,
    height: i32 = 0,
    resolve: bool = false,

    pub fn discardMismatched(s: *SceneSamples, w: i32, h: i32) void {
        if (s.id == 0 or (s.width == w and s.height == h)) return;
        s.deinit();
        s.* = .{};
    }

    pub fn begin(s: *SceneSamples, target: rl.RenderTexture2D, background: rl.Color, multisample: bool) void {
        s.discardMismatched(target.texture.width, target.texture.height);
        rl.beginTextureMode(target);
        if (multisample and !matchesExtent(target, s.width, s.height)) {
            s.* = .{ .width = target.texture.width, .height = target.texture.height };
            s.allocate(target.id) catch |err| {
                std.log.warn("Scene multisampling unavailable at {d}x{d} ({s})", .{ s.width, s.height, @errorName(err) });
            };
        }
        s.resolve = multisample and s.id != 0;
        gl.rlEnableFramebuffer(if (s.resolve) s.id else target.id);
        rl.clearBackground(background);
    }

    fn allocate(s: *SceneSamples, destination: u32) !void {
        gl.rlEnableFramebuffer(destination);
        const depth_format = try DepthFormat.active(destination);
        const id = gl.rlLoadFramebuffer();
        if (id == 0) return error.FramebufferFailed;
        errdefer gl.rlUnloadFramebuffer(id);
        _ = try s.attach(id, .rl_attachment_depth, @intCast(depth_format.internal));
        const color = try s.attach(id, .rl_attachment_color_channel0, GL.rgba8);
        errdefer glad_glDeleteRenderbuffers(1, &color);
        if (!gl.rlFramebufferComplete(id)) return error.FramebufferFailed;
        framebuffer_generation +%= 1;
        s.id = id;
        s.color = color;
    }

    fn attach(s: SceneSamples, id: u32, point: gl.rlFramebufferAttachType, format: u32) !u32 {
        var buffer: u32 = 0;
        glad_glGenRenderbuffers(1, &buffer);
        if (buffer == 0) return error.RenderbufferFailed;
        glad_glBindRenderbuffer(GL.renderbuffer, buffer);
        glad_glRenderbufferStorageMultisample(GL.renderbuffer, 4, format, s.width, s.height);
        glad_glBindRenderbuffer(GL.renderbuffer, 0);
        gl.rlFramebufferAttach(id, buffer, @intCast(@intFromEnum(point)), @intFromEnum(gl.rlFramebufferAttachTextureType.rl_attachment_renderbuffer), 0);
        return buffer;
    }

    pub fn end(s: SceneSamples, target: rl.RenderTexture2D) void {
        rl.endTextureMode();
        if (s.resolve) blit(s.id, target.id, s.width, s.height, color_buffer_bit | depth_buffer_bit);
    }

    pub fn deinit(s: SceneSamples) void {
        if (s.id == 0) return;
        // rlgl releases the attached depth buffer with the framebuffer.
        gl.rlUnloadFramebuffer(s.id);
        glad_glDeleteRenderbuffers(1, &s.color);
    }
};

pub const DepthSource = struct {
    id: u32,
    generation: u64,
    format: DepthFormat,

    pub fn read(previous: ?DepthSource) !DepthSource {
        const id = gl.rlGetActiveFramebuffer();
        if (previous) |source| {
            if (source.id == id and source.generation == framebuffer_generation) return source;
        }
        return .{ .id = id, .generation = framebuffer_generation, .format = try DepthFormat.active(id) };
    }
};

pub const DepthCopy = struct {
    target: rl.RenderTexture2D,
    source: DepthSource,

    pub fn ensure(slot: *?DepthCopy, w: i32, h: i32, source: DepthSource, filter: rl.TextureFilter) !void {
        if (slot.*) |*old| {
            if (matchesExtent(old.target, w, h) and std.meta.eql(old.source.format, source.format)) {
                old.source = source;
                return;
            }
        }
        const next = try replaceTarget(if (slot.*) |old| old.target else null, w, h, true, source.format);
        rl.setTextureFilter(next.texture, filter);
        rl.setTextureWrap(next.texture, .clamp);
        slot.* = .{ .target = next, .source = source };
    }

    pub fn capture(b: DepthCopy) void {
        blit(gl.rlGetActiveFramebuffer(), b.target.id, b.target.texture.width, b.target.texture.height, color_buffer_bit | depth_buffer_bit);
    }

    pub fn deinit(b: DepthCopy) void {
        rl.unloadRenderTexture(b.target);
    }
};

test "a backdrop's depth takes the sized format of the buffer it copies" {
    try std.testing.expectEqual(GL.depth24_stencil8, (try DepthFormat.sized(24, 8, false)).internal);
    try std.testing.expectEqual(GL.depth32f_stencil8, (try DepthFormat.sized(32, 8, true)).internal);
    try std.testing.expectEqual(GL.depth_component24, (try DepthFormat.sized(24, 0, false)).internal);
    try std.testing.expectEqual(GL.depth_component32f, (try DepthFormat.sized(32, 0, true)).internal);
    try std.testing.expectEqual(GL.depth_component16, (try DepthFormat.sized(16, 0, false)).internal);
    try std.testing.expectError(error.DepthFormatUnsupported, DepthFormat.sized(16, 8, false));
    try std.testing.expectError(error.DepthFormatUnsupported, DepthFormat.sized(24, 4, false));
}

pub fn floatTexture(texels: *anyopaque, w: i32, h: i32) !rl.Texture2D {
    return rl.loadTextureFromImage(.{ .data = texels, .width = w, .height = h, .mipmaps = 1, .format = .uncompressed_r32g32b32a32 });
}

pub fn uploadFloat(texture: *?rl.Texture2D, texels: *anyopaque, w: i32, h: i32) !void {
    if (texture.*) |t| if (t.width == w and t.height == h) return rl.updateTexture(t, texels);
    const next = try floatTexture(texels, w, h);
    if (texture.*) |old| rl.unloadTexture(old);
    texture.* = next;
}

// Keeps the caller's framebuffer bound.
pub fn ensure(target: *?rl.RenderTexture2D, w: i32, h: i32, color_layer: bool) !bool {
    if (target.*) |t| if (t.depth.id != 0 and matchesExtent(t, w, h)) return false;
    target.* = try replaceTarget(target.*, w, h, color_layer, null);
    return true;
}

pub fn ensureColor(target: *?rl.RenderTexture2D, w: i32, h: i32) !bool {
    if (target.*) |t| if (matchesExtent(t, w, h) and t.texture.id != 0 and t.depth.id == 0) return false;
    const scene = gl.rlGetActiveFramebuffer();
    defer gl.rlEnableFramebuffer(scene);
    const next = try framebuffer(w, h, null, true);
    if (target.*) |old| rl.unloadRenderTexture(old);
    target.* = next;
    return true;
}

fn replaceTarget(target: ?rl.RenderTexture2D, w: i32, h: i32, color_layer: bool, format: ?DepthFormat) !rl.RenderTexture2D {
    const scene = gl.rlGetActiveFramebuffer();
    defer gl.rlEnableFramebuffer(scene);
    const next = if (format) |f| try framebuffer(w, h, f.texture(w, h), color_layer) else try depthTarget(w, h, color_layer);
    if (target) |old| rl.unloadRenderTexture(old);
    return next;
}

pub fn flippedSource(texture: rl.Texture2D) rl.Rectangle {
    return .init(0, 0, @floatFromInt(texture.width), -@as(f32, @floatFromInt(texture.height)));
}

pub fn matchesExtent(target: rl.RenderTexture2D, w: i32, h: i32) bool {
    const layer = if (target.depth.id != 0) target.depth else target.texture;
    return layer.width == w and layer.height == h;
}

pub fn depthTarget(w: i32, h: i32, color_layer: bool) !rl.RenderTexture2D {
    return framebuffer(w, h, gl.rlLoadTextureDepth(w, h, false), color_layer);
}

fn framebuffer(w: i32, h: i32, depth: ?u32, color_layer: bool) !rl.RenderTexture2D {
    if (depth == 0 or (depth == null and !color_layer)) return error.TextureFailed;
    const fbo = gl.rlLoadFramebuffer();
    if (fbo == 0) {
        if (depth) |id| gl.rlUnloadTexture(id);
        return error.FramebufferFailed;
    }
    errdefer gl.rlUnloadFramebuffer(fbo);
    const tex = @intFromEnum(gl.rlFramebufferAttachTextureType.rl_attachment_texture2d);
    if (depth) |id| gl.rlFramebufferAttach(fbo, id, @intFromEnum(gl.rlFramebufferAttachType.rl_attachment_depth), tex, 0);
    const format: rl.PixelFormat = if (color_layer) .uncompressed_r8g8b8a8 else .uncompressed_grayscale;
    var color: u32 = 0;
    errdefer if (color != 0) gl.rlUnloadTexture(color);
    if (color_layer or !gl.rlFramebufferComplete(fbo)) {
        color = gl.rlLoadTexture(null, w, h, @intFromEnum(format), 1);
        if (color == 0) return error.TextureFailed;
        gl.rlFramebufferAttach(fbo, color, @intFromEnum(gl.rlFramebufferAttachType.rl_attachment_color_channel0), tex, 0);
        if (!gl.rlFramebufferComplete(fbo)) return error.FramebufferFailed;
    }
    framebuffer_generation +%= 1;
    return .{
        .id = fbo,
        .texture = .{ .id = color, .width = w, .height = h, .mipmaps = 1, .format = format },
        .depth = if (depth) |id| .{ .id = id, .width = w, .height = h, .mipmaps = 1, .format = format } else std.mem.zeroes(rl.Texture2D),
    };
}
