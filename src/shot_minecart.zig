const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const hero_action = @import("hero_action.zig");
const lighting = @import("lighting.zig");
const map_bundle = @import("map_bundle.zig");
const minecart = @import("minecart.zig");
const shot_scene = @import("shot_scene.zig");
const sim = @import("game.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");
const Looks = @import("wardrobe.zig").Looks;
const Model = @import("wardrobe.zig").Model;
const cameraFor = @import("play_view.zig").cameraFor;

const V = rl.Vector3;
const v = V.init;

const nodes = [_]minecart.Node{ .ambush, .trap, .trestle, .narrows };

fn board(area: *arena.Arena) sim.Game {
    var g = shot_scene.freshScene(area, true);
    g.update(.{}, area);
    const ride = &g.ride.?.ride;
    var prng = std.Random.DefaultPrng.init(5);
    var course = minecart.Course{ .seed = 5 };
    var x: f32 = 22;
    for (nodes) |node| x = course.place(node, x, prng.random());
    course.length = x + 30;
    ride.course = course;
    return g;
}

fn steer(g: *const sim.Game) hero_action.Input {
    const ride = &g.ride.?.ride;
    const ready = if (g.current.charge) |charge| charge.phase == .held else false;
    const clear = ready and g.shots.len == 0;
    var target: ?V = null;
    if (ride.course.fate(ride.cart.route, ride.cart.x, 30) != null) {
        for (ride.course.switches.constSlice()) |s| {
            if (s.from == ride.cart.route.lane and s.at > ride.cart.x and s.at < ride.cart.x + 14) {
                target = ride.world(s.plate());
                break;
            }
        }
    }
    if (target == null) for (ride.riders.constSlice()) |rider| {
        if (rider.rolling() and @abs(rider.cart.x - ride.cart.x) < 13) target = g.foes[rider.foe.?].pos;
    };
    const at = target orelse return .{ .aim = v(1, 0, 0) };
    return .{ .aim = calc.dirXZ(g.pos, at), .attack = clear };
}

// The camera needs the whole course, so staged hits never end the ride.
fn advance(g: *sim.Game, area: *arena.Arena) void {
    g.traveler.hp = g.traveler.stats.maxHp();
    g.update(if (g.ride.?.ride.phase == .arrived) .{} else steer(g), area);
}

const ride_seconds = 90;

fn advanceTo(g: *sim.Game, area: *arena.Arena, distance: ?f32) !void {
    if (distance) |at| if (at > g.ride.?.ride.course.length) return error.BeyondStation;
    var left = sim_time.ticksOf(ride_seconds);
    while (if (distance) |at| g.ride.?.ride.cart.x < at else g.ride.?.stage != .ashore) : (left -= 1) {
        if (left == 0) return error.RideTimedOut;
        advance(g, area);
    }
}

fn open(renderer: *lighting.Renderer, area: *arena.Arena) !sim.Game {
    var map = try map_bundle.loadBundled(map_bundle.minecart_fixture);
    defer map.deinit();
    try renderer.loadMap(&map, area);
    return board(area);
}

fn save(renderer: *lighting.Renderer, g: *const sim.Game, looks: Looks, area: *arena.Arena, name: []const u8) !void {
    try shot_scene.saveSceneAt(renderer, g, cameraFor(g), vision.midnight, g.time, looks, area, name);
}

const stills = [_]struct { at: f32, name: []const u8 }{
    .{ .at = 1, .name = "minecart-start.png" },
    .{ .at = 45, .name = "minecart-ambush.png" },
    .{ .at = 90, .name = "minecart-switch.png" },
    .{ .at = 125, .name = "minecart-trestle.png" },
    .{ .at = 165, .name = "minecart-narrows.png" },
};

pub fn capture(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    defer shot_scene.reloadFixture(renderer, area);
    var g = try open(renderer, area);
    defer g.deinit();
    try checkLooks(renderer, looks, area);
    for (stills) |still| {
        try advanceTo(&g, area, still.at);
        try save(renderer, &g, looks, area, still.name);
    }
    try advanceTo(&g, area, null);
    for (0..sim_time.ticksOf(1.8)) |_| g.update(.{}, area);
    try save(renderer, &g, looks, area, "minecart-station.png");
}

fn checkLooks(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var g = board(area);
    defer g.deinit();
    const ride = &g.ride.?.ride;
    var course = minecart.Course{ .seed = 5, .length = 90 };
    course.switches.appendAssumeCapacity(.{ .at = 5, .from = 1, .to = 0, .thrown = true, .swing = 1 });
    course.switches.appendAssumeCapacity(.{ .at = 7, .from = 1, .to = 2, .thrown = false, .swing = 0 });
    course.hazards.appendAssumeCapacity(.{ .at = 11, .lane = 2, .kind = .rockfall });
    course.hazards.appendAssumeCapacity(.{ .at = 14, .lane = 1, .kind = .barricade });
    course.hazards.appendAssumeCapacity(.{ .at = 21, .lane = 1, .kind = .gap });
    course.chasms.appendAssumeCapacity(.{ .from = 17, .to = 25 });
    ride.course = course;
    for ([_]f32{ -3.5, 8 }, [_]minecart.Lane{ 2, 0 }, 0..) |x, lane, i| ride.riders.appendAssumeCapacity(.{ .cart = .{ .x = x, .route = .{ .lane = lane } }, .speed = 0, .post = x, .cart_seed = @intCast(i) });
    try save(renderer, &g, looks, area, "minecart-pieces.png");
    const probe = @import("shot_check.zig").SceneProbe{ .area = area, .renderer = renderer, .g = &g };
    inline for (comptime std.meta.declarations(@import("minecart_art.zig").preview)) |piece| try probe.checkParts(@field(Model, piece.name));
}

pub const Clip = enum {
    minecart,
    @"minecart-stills",
    @"minecart-ambush",
    @"minecart-trap",
    @"minecart-trestle",
    @"minecart-narrows",
    @"minecart-station",

    const Span = struct { from: f32, seconds: f32 };

    fn span(clip: Clip) ?Span {
        return switch (clip) {
            .minecart => .{ .from = 0, .seconds = ride_seconds },
            .@"minecart-stills" => null,
            .@"minecart-ambush" => .{ .from = 45, .seconds = 6 },
            .@"minecart-trap" => .{ .from = 85, .seconds = 6 },
            .@"minecart-trestle" => .{ .from = 120, .seconds = 6 },
            .@"minecart-narrows" => .{ .from = 155, .seconds = 6 },
            .@"minecart-station" => .{ .from = 210, .seconds = 7 },
        };
    }
};

pub fn film(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena, clip: Clip) !void {
    try @import("capture.zig").prepare();
    const span = clip.span() orelse return capture(renderer, looks, area);
    defer shot_scene.reloadFixture(renderer, area);
    var g = try open(renderer, area);
    defer g.deinit();
    try advanceTo(&g, area, span.from);
    for (0..sim_time.ticksOf(span.seconds)) |i| {
        if (shot_scene.clipFrame(i)) |frame| {
            var file: [48]u8 = undefined;
            try save(renderer, &g, looks, area, try std.fmt.bufPrint(&file, "clip-{s}-{d:0>4}.qoi", .{ @tagName(clip), frame }));
        }
        if (g.ride.?.stage == .ashore and g.ride.?.view == 0) return;
        advance(&g, area);
    }
}

test "the staged ride reaches every still and the station alive" {
    var map = try map_bundle.loadBundled(map_bundle.minecart_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = board(area);
    defer g.deinit();
    const ride = &g.ride.?.ride;
    try std.testing.expectError(error.BeyondStation, advanceTo(&g, area, ride.course.length + 1));
    for (stills) |still| try std.testing.expect(ride.course.length > still.at);
    for (std.enums.values(Clip)) |clip| if (clip.span()) |span| try std.testing.expect(ride.course.length > span.from);
    var fought = false;
    for (0..sim_time.ticksOf(ride_seconds)) |_| {
        if (g.ride.?.stage == .ashore) break;
        advance(&g, area);
        fought = fought or ride.riders.len > 0;
    }
    try std.testing.expect(g.ride.?.stage == .ashore and g.state == .playing and fought);
}
