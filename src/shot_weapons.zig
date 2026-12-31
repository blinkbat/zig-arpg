const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const scene = @import("shot_scene.zig");
const render = @import("lighting.zig");
const vision = @import("vision.zig");
const calc = @import("calc.zig");
const action = @import("hero_action.zig");
const wardrobe = @import("wardrobe.zig");
const v = rl.Vector3.init;
const V = rl.Vector3;
const clearing = v(-0.65, 0, -1.78);
const Take = struct {
    item: action.Weapon,
    frames: usize,
    pos: V = clearing,
    dir: V = v(0.88, 0, 0.475),
    height: f32 = 3.85,
    angle: f32 = 0.46,
    aim: f32 = 0.85,
    time: f32 = vision.morning,
    hold: usize = 0,
    second: usize = 0,
    third: usize = 0,
    azimuth: f32 = 0,
};
const takes = [_]Take{
    .{ .item = .wand, .frames = 56, .azimuth = -1.44, .pos = v(5.9, 0, 0.55), .dir = v(0, 0, 1), .height = 4.12, .angle = 0.29, .aim = 1.55, .hold = 135, .time = 0.467 },
    .{ .item = .staff, .frames = 55, .azimuth = -1.12, .pos = v(4.85, 0, 0.5), .dir = v(0.243, 0, 0.97), .height = 4.3, .angle = 0.435, .aim = 1.38, .hold = 123, .time = 0.456 },
    .{ .item = .spear, .frames = 58, .azimuth = 0.14, .second = 95, .aim = 1.26, .angle = 0.41, .height = 3.56 },
    .{ .item = .mace, .frames = 64, .azimuth = 0.33, .second = 104, .angle = 0.42, .aim = 0.64, .height = 3.46, .time = 0.36 },
    .{ .item = .poleaxe, .frames = 70, .azimuth = -0.16, .second = 116, .angle = 0.59, .aim = 0.96, .height = 4.13 },
    .{ .item = .sword, .frames = 67, .azimuth = 0.18, .second = 72, .third = 128, .angle = 0.57, .aim = 1.06, .height = 4.0, .time = 0.34 },
    .{ .item = .buckler, .frames = 45, .angle = 0.44, .aim = 0.23, .height = 3.11, .dir = v(0.45, 0, 0.89) },
    .{ .item = .hookshot, .frames = 42, .azimuth = -1.51, .pos = v(5.9, 0, 0.45), .dir = v(0, 0, 1), .height = 4.12, .angle = 0.41, .aim = 1.73 },
    .{ .item = .bow, .frames = 87, .dir = v(0.8, 0, 0.6), .angle = 0.63, .height = 3.89, .aim = 0.36, .hold = 271, .time = 0.36 },
    .{ .item = .wand, .frames = 44, .azimuth = -1.58, .pos = v(5.9, 0, 0.55), .dir = v(0, 0, 1), .height = 4.23, .angle = 0.5, .aim = 1.53, .second = 101, .time = 0.479 },
};

pub const View = enum { play, close, reverse };

pub fn film(renderer: *render.Renderer, looks: wardrobe.Looks, area: *arena.Arena, name: []const u8) !void {
    try @import("capture.zig").prepare();
    if (std.mem.eql(u8, name, "travel")) return travel(renderer, looks, area);
    if (std.mem.eql(u8, name, "shield")) return shield(renderer, looks, area);
    const view = std.meta.stringToEnum(View, name) orelse return error.UnknownClip;
    for (takes, 0..) |take, index| try shoot(renderer, looks, area, take, index, view);
}

fn shield(renderer: *render.Renderer, looks: wardrobe.Looks, area: *arena.Arena) !void {
    var g = scene.freshScene(area, true);
    defer g.deinit();
    g.restoreCharacter(.{ .loadout = .{ .right = .{ .hookshot, .empty } } });
    g.traveler.tips.skipPausing();
    g.pos = v(-3, 0, -1.7);
    g.face = v(1, 0, 0);
    @import("driver.zig").prime(&g, vision.morning, area);
    g.vision.revealAll();
    g.foes[0] = .spawn(.skeleton_warrior, v(3, 0, -1.7));
    g.foes[0].face = g.face.negate();
    g.foes[0].state = .chase;
    const focus = v(0.45, 1.32, -1.7);
    const side = scene.lookFrom(focus.add(v(-4, 3.6, 12)), focus, 4.5);
    const reverse = scene.lookFrom(focus.add(v(-6, 5, -12)), focus, 4.5);
    for (0..54 * scene.ticks_per_frame) |i| {
        g.update(.{ .aim = v(1, 0, 0), .attack = i == 32 }, area);
        const frame = scene.clipFrame(i) orelse continue;
        const play = @import("play_view.zig").cameraFor(&g);
        for ([_]View{ .play, .close, .reverse }, [_]rl.Camera3D{ play, side, reverse }) |view, camera| {
            var buf: [70]u8 = undefined;
            const file = try std.fmt.bufPrint(&buf, "weapons-shield-{s}-{d:0>4}.qoi", .{ @tagName(view), frame });
            try scene.saveSceneAt(renderer, &g, camera, vision.morning, g.time, looks, area, file);
        }
    }
}

fn travel(renderer: *render.Renderer, looks: wardrobe.Looks, area: *arena.Arena) !void {
    var buf: [64]u8 = undefined;
    {
        var g = scene.freshScene(area, true);
        defer g.deinit();
        g.pos = clearing;
        g.face = v(1, 0, 0);
        @import("driver.zig").prime(&g, vision.morning, area);
        g.vision.revealAll();
        const focus = g.pos.add(v(1.25, 0.75, 0));
        const camera = scene.lookFrom(focus.add(v(2, 5, 10)), focus, 3.74);
        for (0..136) |i| {
            g.update(.{ .roll = i == 24, .move = if (i == 24) g.face else calc.zero }, area);
            const frame = scene.clipFrame(i) orelse continue;
            const file = try std.fmt.bufPrint(&buf, "weapons-roll-{d:0>4}.qoi", .{frame});
            try scene.saveSceneAt(renderer, &g, camera, vision.morning, g.time, looks, area, file);
        }
    }
    const maps = @import("map_bundle.zig");
    var terrain = try maps.loadBundled(maps.terrain_fixture);
    defer terrain.deinit();
    try renderer.loadMap(&terrain, area);
    for ([_]View{ .play, .close, .reverse }) |view| {
        var g = try scene.terrainGame(area);
        defer g.deinit();
        const ladder = area.groundMap().ladders.constSlice()[0];
        const forward = v(ladder.dx, 0, ladder.dz);
        g.traveler.tips.skipPausing();
        g.pos = ladder.endpoint(.foot);
        g.face = forward;
        @import("driver.zig").prime(&g, vision.morning, area);
        g.vision.revealAll();
        const focus = g.pos.add(v(0, 1.97, 0));
        const side = calc.rightXZ(forward).scale(if (view == .reverse) -8 else 8);
        const eye = focus.add(side).subtract(forward.scale(if (view == .reverse) 2 else 5)).add(v(0, 2, 0));
        const close = scene.lookFrom(eye, focus, 4.94);
        for (0..506) |i| {
            var input = action.Input{ .interact = i == 24 or i == 284 };
            if ((i >= 36 and i < 114) or (i >= 160 and i < 275)) input.move.z = -1;
            if ((i >= 130 and i < 149) or (i >= 305 and i < 485)) input.move.z = 1;
            g.update(input, area);
            const frame = scene.clipFrame(i) orelse continue;
            const camera = if (view == .play) @import("play_view.zig").cameraFor(&g) else close;
            const file = try std.fmt.bufPrint(&buf, "weapons-ladder-{s}-{d:0>4}.qoi", .{ @tagName(view), frame });
            try scene.saveSceneAt(renderer, &g, camera, vision.morning, g.time, looks, area, file);
        }
    }
}

fn shoot(renderer: *render.Renderer, looks: wardrobe.Looks, area: *arena.Arena, take: Take, index: usize, view: View) !void {
    var g = scene.freshScene(area, true);
    defer g.deinit();
    const off_wand = view == .reverse and take.item == .wand and take.second > 0;
    const right: action.Weapon = if (off_wand) .empty else if (take.item == .buckler) .sword else take.item;
    const left: action.Weapon = if (off_wand) .wand else if (take.item == .buckler or take.item == .sword) .buckler else .empty;
    g.restoreCharacter(.{ .loadout = .{ .right = .{ right, .empty }, .left = .{ left, .empty } }, .memorized = .firebolt });
    g.traveler.arrows = 8;
    g.traveler.tips.skipPausing();
    const ranged = switch (take.item) {
        .wand, .staff, .hookshot => true,
        else => false,
    };
    const duel = view == .play and ranged;
    const practice = view == .reverse and ranged;
    const direction: f32 = if (take.item == .staff or take.second != 0) -1 else 1;
    g.pos = if (duel) v(-3.6 * direction, 0, -2.4) else if (practice) clearing else take.pos;
    g.face = if (duel) v(direction, 0, if (take.second != 0) -0.23 else 0.19).normalize() else if (practice) v(1, 0, 0) else take.dir.normalize();
    const facing = g.face;
    @import("driver.zig").prime(&g, take.time, area);
    g.vision.revealAll();

    const focus = g.pos.add(if (ranged) facing.scale(take.aim).add(v(0, 1, 0)) else v(take.aim, 0.99, 0.05));
    const close = scene.lookFrom(focus.add(calc.heading(take.azimuth, take.angle).scale(15)), focus, take.height);
    const reverse_angle: f32 = switch (take.item) {
        .mace => 1.69,
        .bow => -0.44,
        .wand, .staff, .hookshot => 2.61,
        else => take.azimuth + 1.85,
    };
    const center = if (practice) g.pos.add(v(0.75, 1.12, -0.12)) else focus;
    const elevation: f32 = if (practice) 0.59 else if (take.item == .bow) 0.455 else 0.39;
    const side = scene.lookFrom(center.add(calc.heading(reverse_angle, elevation).scale(15)), center, 4.25);
    for (0..48) |_| g.update(.{ .aim = facing }, area);
    const melee = switch (take.item) {
        .spear, .sword, .mace, .poleaxe => true,
        else => false,
    };
    if (view == .play and (melee or ranged)) {
        const range: f32 = if (melee) 1.95 else if (take.item == .hookshot) 6.6 else 8.3;
        g.foes[0] = .spawn(.pib, g.pos.add(facing.scale(range)));
        g.foes[0].face = facing.negate();
    }
    const moving = view != .close;
    const quick = view == .reverse and take.item == .bow;
    const frames = take.frames + @as(usize, if (quick) 31 else if (moving) 19 else 0);
    for (0..frames * scene.ticks_per_frame) |i| {
        var input = action.Input{ .aim = facing };
        if (take.item == .bow) {
            const yaw = if (moving) std.math.tau * calc.ease(calc.number(i), 114, 264) else 2.355 * calc.ease(calc.number(i), 114, 208);
            input.aim = calc.heading(calc.yawOf(facing) + yaw, 0);
        }
        if (take.hold > 0) {
            input.heavy = i == 24;
            input.heavy_held = i >= 24 and i < take.hold;
        } else if (take.item == .buckler) {
            input.guard = i >= 17 and i < 78;
            input.parry = i == 99;
            if (moving and (i == 55 or i == 114)) @import("game_harm.zig").receiveHit(&g, null, .{ .damage = 10, .away = facing.negate(), .crushing = false }, area);
        } else {
            const repeat = take.item == .sword or take.item == .wand;
            input.attack = i == 24 or (repeat and i == take.second);
            input.heavy = (!repeat and take.second > 0 and i == take.second) or (take.third > 0 and i == take.third);
        }
        if (off_wand) {
            input.guard = input.attack;
            input.guard_pressed = input.attack;
            input.attack = false;
        }
        if (quick and i == 330) input.attack = true;
        if (view == .reverse and melee and take.item != .sword) {
            input.heavy = false;
            input.attack = input.attack or i == take.second - 26;
        }
        if (view == .reverse and take.hold > 0 and i < take.hold - 24) input.move = calc.rightXZ(facing).scale(0.28);
        if (moving and ((i < 19 and !ranged) or i >= (frames - 19) * scene.ticks_per_frame - 10)) input.move = calc.leftXZ(facing).scale(0.66);
        g.update(input, area);
        const frame = scene.clipFrame(i) orelse continue;
        const camera = switch (view) {
            .play => @import("play_view.zig").cameraFor(&g),
            .close => close,
            .reverse => side,
        };
        var buf: [70]u8 = undefined;
        const file = try std.fmt.bufPrint(&buf, "weapons-{s}-{d}-{d:0>4}.qoi", .{ @tagName(view), index, frame });
        try scene.saveSceneAt(renderer, &g, camera, take.time, g.time, looks, area, file);
    }
}
