const hud = @import("hud.zig");
const hud_meters = @import("hud_meters.zig");
const text_format = @import("text_format.zig");
const std = @import("std");
const rl = @import("raylib");
const vision = @import("vision.zig");
const art = @import("hud_art.zig");
const calc = @import("calc.zig");
const v2 = rl.Vector2.init;
const col = rl.Color.init;
const gild = art.gild;

pub const ClockText = text_format.Format("{d:0>2}:{d:0>2}", .{ u32, u32 });

pub fn clockText(buf: *ClockText.Buffer, phase: f32) [:0]const u8 {
    const minutes: u32 = @intFromFloat(vision.hourOf(phase) * 60);
    return ClockText.print(buf, .{ minutes / 60, minutes % 60 });
}

pub const dial_radius: f32 = 28;
pub const dial_center = v2(hud.hud_margin.x + dial_radius, (hud_meters.health_bar.y + hud_meters.mana_bar.y + hud_meters.mana_bar.height) / 2);
pub const dial_marker_reach = dial_radius * 0.33;
const dial_stroke = dial_radius * 0.061;
pub const dial_major = dial_radius - dial_stroke;
const dial_minor = dial_major * 0.40;
const DialVector = @Vector(2, f32);
const dial_chord: DialVector = .{ 0.8, -0.6 };
const dial_outward: DialVector = .{ -0.6, -0.8 };
pub const dial_edge_outer = (dial_stroke + 1) / 2;
pub const dial_edge_inner = (dial_stroke - 1) / 2;

fn dialEllipse(progress: f32, major: f32, minor: f32) DialVector {
    const angle = std.math.pi * progress;
    return dial_chord * @as(DialVector, @splat(-major * @cos(angle))) + dial_outward * @as(DialVector, @splat(minor * @sin(angle)));
}

pub fn dialTrack(progress: f32) rl.Vector2 {
    const offset = dialEllipse(progress, dial_major, dial_minor);
    return v2(dial_center.x + offset[0], dial_center.y + offset[1]);
}

pub const dial_arc = blk: {
    const segments = 48;
    var vertices: [segments + 1][4]rl.Vector2 = undefined;
    for (&vertices, 0..) |*section, i| {
        const progress = @as(f32, @floatFromInt(i)) / segments;
        const normal = dialEllipse(progress, dial_minor, dial_major);
        const normal_length = @sqrt(@reduce(.Add, normal * normal));
        const at = dialTrack(progress);
        for (section, [_]f32{ dial_edge_outer, dial_edge_inner, -dial_edge_inner, -dial_edge_outer }) |*point, offset| {
            const edge = normal * @as(DialVector, @splat(offset / normal_length));
            point.* = v2(at.x + edge[0], at.y + edge[1]);
        }
    }
    break :blk vertices;
};

fn drawDialArc(tint: rl.Color) void {
    const gl = rl.gl;
    const alpha = [4]u8{ 0, tint.a, tint.a, 0 };
    gl.rlSetTexture(gl.rlGetTextureIdDefault());
    gl.rlBegin(gl.rl_quads);
    for (dial_arc[0 .. dial_arc.len - 1], dial_arc[1..]) |from, to| {
        for (0..3) |band| {
            const lo = band;
            const hi = band + 1;
            for ([_]rl.Vector2{ from[lo], from[hi], to[hi], to[lo] }, [_]u8{ alpha[lo], alpha[hi], alpha[hi], alpha[lo] }) |point, a| {
                gl.rlColor4ub(tint.r, tint.g, tint.b, a);
                gl.rlVertex2f(point.x, point.y);
            }
        }
    }
    gl.rlEnd();
    gl.rlSetTexture(0);
}

pub fn dialPoint(progress: f32) rl.Vector2 {
    return dialTrack(std.math.lerp(@as(f32, 0.28), 0.72, progress));
}

pub fn dialProgress(phase: f32) struct { sun: f32, moon: f32 } {
    const half_day = vision.midnight - vision.noon;
    const wrapped = @mod(phase, 1);
    return if (wrapped < half_day)
        .{ .sun = wrapped / half_day, .moon = if (wrapped < vision.noon) 1 else 0 }
    else
        .{ .sun = if (wrapped < vision.midnight) 1 else 0, .moon = (wrapped - half_day) / half_day };
}

pub const DialSky = struct {
    top: rl.Color,
    bottom: rl.Color,

    pub fn at(phase: f32) DialSky {
        const skies = [_]DialSky{
            .{ .top = col(70, 61, 66, 255), .bottom = col(38, 36, 42, 255) },
            .{ .top = col(79, 67, 45, 255), .bottom = col(42, 37, 30, 255) },
            .{ .top = col(80, 54, 62, 255), .bottom = col(43, 32, 38, 255) },
            .{ .top = col(44, 57, 76, 255), .bottom = col(26, 31, 43, 255) },
        };
        const time = @mod(phase, 1) * skies.len;
        const i: usize = @intFromFloat(time);
        const a = skies[i];
        const b = skies[(i + 1) % skies.len];
        const t = calc.ease(time - @floor(time), 0, 1);
        return .{ .top = rl.colorLerp(a.top, b.top, t), .bottom = rl.colorLerp(a.bottom, b.bottom, t) };
    }

    fn color(sky: DialSky, y: f32) rl.Color {
        return rl.colorLerp(sky.top, sky.bottom, 0.5 + (y - dial_center.y) / (2 * dial_radius));
    }

    const edge = blk: {
        var points: [65]rl.Vector2 = undefined;
        for (&points, 0..) |*p, i| {
            const angle = std.math.tau * @as(f32, @floatFromInt(i)) / (points.len - 1);
            p.* = v2(dial_center.x + dial_radius * @sin(angle), dial_center.y + dial_radius * @cos(angle));
        }
        break :blk points;
    };

    fn draw(sky: DialSky) void {
        const gl = rl.gl;
        gl.rlBegin(gl.rl_triangles);
        for (edge[0 .. edge.len - 1], edge[1..]) |a, b| {
            for ([_]rl.Vector2{ dial_center, a, b }) |p| {
                const c = sky.color(p.y);
                gl.rlColor4ub(c.r, c.g, c.b, c.a);
                gl.rlVertex2f(p.x, p.y);
            }
        }
        gl.rlEnd();
    }
};

pub fn dayDial(phase: f32) void {
    const daylight = calc.ease(vision.sunElevation(phase), -0.08, 0.08);
    const progress = dialProgress(phase);
    const sky = DialSky.at(phase);
    sky.draw();
    const rim = rl.colorLerp(hud.button_fill, gild, 0.86);
    drawDialArc(rim);
    rl.drawRing(dial_center, dial_radius - dial_stroke, dial_radius, 0, 360, 64, rim);

    if (daylight < 1) {
        const at = dialPoint(progress.moon);
        const moon = 1 - daylight;
        rl.drawCircleV(at, dial_radius * 0.30, art.faded(sky.color(at.y), moon));
        rl.drawCircleV(at, dial_radius * 0.235, art.faded(gild, moon));
        rl.drawCircleV(at.add(v2(dial_radius * 0.115, dial_radius * -0.08)), dial_radius * 0.21, art.faded(sky.color(at.y), moon));
    }
    if (daylight > 0) {
        const at = dialPoint(progress.sun);
        const sun = art.faded(gild, daylight);
        rl.drawCircleV(at, dial_marker_reach, art.faded(sky.color(at.y), daylight));
        rl.drawCircleV(at, dial_radius * 0.135, sun);
        for (0..8) |i| {
            const angle = std.math.tau * @as(f32, @floatFromInt(i)) / 8;
            const ray = v2(@cos(angle), @sin(angle));
            rl.drawLineEx(at.add(ray.scale(dial_radius * 0.205)), at.add(ray.scale(dial_radius * 0.32)), 1, sun);
        }
    }
}
