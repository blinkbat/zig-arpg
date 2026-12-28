const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const canvas = @import("canvas.zig");
const effect_layer = @import("effect_layer.zig");
const effect_visibility = @import("effect_visibility.zig");
const fungal_art = @import("fungal_hazard_art.zig");
const game = @import("game.zig");
const paper = @import("paper.zig");
const shambler = @import("fungal_shambler.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const Glow = paper.Glow;
const spores = @import("volatile_spores.zig");

const V = rl.Vector3;
const v = V.init;
const Pods = spores.Pods;
const Region = effect_layer.Region;

const pale: u24 = 0xffe3dc;
const purity: f32 = 1.6;
const flash = fungal_art.Flash{ .size = 1.5, .rays = 9, .pale = 0xffb4c2, .ring = Pods.reach / Pods.flash_size, .ring_width = 0.34 };
const ball = fungal_art.BallStyle{ .size = 0.72, .pale = pale };

pub const max_glows = Pods.pod_capacity + Pods.flare_capacity;
pub const Glows = std.BoundedArray(Glow, max_glows);

pub const Visibility = struct {
    const Lit = fungal_art.Lit;
    pods: [Pods.pod_capacity]Lit = undefined,
    flares: [Pods.flare_capacity]Lit = undefined,

    pub fn prepare(g: *const game.Game, fade: ?*const vision.TerrainFade, area: *arena.Arena, looks: *const wardrobe.Looks) Visibility {
        const cuts = area.cuts();
        var out = Visibility{};
        for (g.pods.pods.constSlice(), 0..) |pod, i| out.pods[i] = .{
            .shown = effect_visibility.selfLitOpacity(g, pod.pos(), pod.shown(), fade, area),
            .color = cuts.dyed(pod.source.fitting, .shambler_spores, looks),
        };
        for (g.pods.flares.constSlice(), 0..) |flare, i| out.flares[i] = .{
            .shown = effect_visibility.selfLitOpacity(g, flare.pos, 1, fade, area),
            .color = cuts.dyed(flare.source.fitting, .shambler_spores, looks),
        };
        return out;
    }
};

pub fn glows(g: *const game.Game, visibility: *const Visibility) Glows {
    var out = Glows{};
    for (g.pods.pods.constSlice(), 0..) |pod, i| {
        out.appendAssumeCapacity(visibility.pods[i].ballGlow(pod, 3.2, 3.2) orelse continue);
    }
    for (g.pods.flares.constSlice(), 0..) |flare, i| {
        out.appendAssumeCapacity(visibility.flares[i].flareGlow(flare, .{ .purity = purity, .power = 30, .reach = 6.5 }) orelse continue);
    }
    return out;
}

pub fn draw(g: *const game.Game, visibility: *const Visibility, forward: V, region: ?*const Region) void {
    if (g.pods.pods.len + g.pods.flares.len == 0) return;
    canvas.texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
    defer canvas.texCoord(0, 0);
    const plane = effect_layer.facing(forward);
    for (g.pods.pods.constSlice(), 0..) |pod, i| {
        const lit = visibility.pods[i];
        if (lit.shown == 0 or !effect_layer.reachesRegion(region, .{ .center = pod.pos(), .radius = 1.6 })) continue;
        fungal_art.drawBall(pod, ball, lit.shown, lit.color, plane, forward);
    }
    for (g.pods.flares.constSlice(), 0..) |flare, i| {
        const lit = visibility.flares[i];
        const burst = flash.scaled(flare.size);
        if (lit.shown == 0 or !effect_layer.reachesRegion(region, .{ .center = flare.pos, .radius = burst.span() })) continue;
        fungal_art.drawFlash(burst, flare.pos, flare.floor, flare.spent(), lit.shown, lit.color, plane, forward);
        const left = 1 - calc.ramp(flare.spent(), 0, 0.45);
        const core = 0.62 * burst.size * (1.15 - 0.4 * left);
        if (left > 0) fungal_art.groundHalo(flare.pos, flare.floor, core, wardrobe.hexColor(pale, 255).fade(0.95 * lit.shown * left), plane, forward);
    }
}

pub fn cast(glow: Glow) Glow {
    var out = glow;
    out.color = fungal_art.cast(glow.color, purity);
    return out;
}

pub fn drawBloom(p: *const shambler.Pose, shown: f32, plane: paper.Basis, forward: V, region: ?*const Region) void {
    for (p.glows()) |glow| {
        const alpha = shown * @min(0.5, 0.045 * glow.power);
        if (alpha < 0.01) continue;
        const radius = 0.34 + 0.055 * glow.power;
        effect_layer.paintHalo(glow.at, plane.x.scale(radius), plane.y.scale(radius), wardrobe.hexColor(p.glow, 255).fade(alpha), forward, region);
    }
}

pub fn previewPod(over: V, color: u24, camera: rl.Camera3D) void {
    const forward = @import("render_target.zig").cameraForward(camera);
    fungal_art.drawBall(.hanging(over), ball, 1, color, effect_layer.facing(forward), forward);
}
