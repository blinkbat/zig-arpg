const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const bandit = @import("bandit.zig");
const calc = @import("calc.zig");
const foe_ai = @import("foe_ai.zig");
const foe_kind = @import("foe_kind.zig");
const game = @import("game.zig");
const game_attack = @import("game_attack.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_hero = @import("game_hero.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_surroundings = @import("game_surroundings.zig");
const hero_action = @import("hero_action.zig");
const minecart = @import("minecart.zig");
const play_camera = @import("play_camera.zig");
const progression = @import("progression.zig");
const sim_time = @import("sim_time.zig");

const Foe = @import("foe.zig").Foe;
const Game = game.Game;
const Ride = minecart.Ride;
const V = rl.Vector3;
const v = V.init;
const tick = sim_time.tick;
const zero = calc.zero;
const emit = @import("sound_bank.zig").emit;
const emitAt = @import("sound_bank.zig").emitAt;

pub const full_draw = hero_action.charged_shot;

const crash_damage = std.EnumArray(minecart.Hazard.Kind, u16).init(.{ .rockfall = 95, .barricade = 70, .gap = 120 });
const crash_jolt = game_harm.Jolt{ .shake = 0.95, .low = 1, .high = 0.6 };
const look_ahead: f32 = 8.5;
const zoom: f32 = 1.5;
const sway_followed: f32 = 0.4;
const step_off_time: f32 = 0.62;
const step_off_out: f32 = minecart.lane_gap / 2;
const view_time: f32 = 1.6;
const first_shot = [2]f32{ 1.1, 2.0 };

const Body = struct { foe: usize, at: V, velocity: V };

pub const Session = struct {
    const Stage = union(enum) { riding, stepping: struct { age: f32 = 0, from: V, to: V }, ashore };

    ride: Ride,
    own_loadout: ?progression.Loadout,
    stage: Stage = .riding,
    view: f32 = 1,
    loose: bool = false,
    parting: f32 = 1,
    bodies: std.BoundedArray(Body, 2 * Ride.max_riders) = .{},

    pub fn riding(s: *const Session) bool {
        return s.stage == .riding;
    }

    pub fn riderShown(s: *const Session, rider: minecart.Rider) f32 {
        return s.parting * s.ride.shownAt(rider.cart.x);
    }

    pub fn foeShown(s: *const Session, foe: usize) f32 {
        for (s.ride.riders.constSlice()) |rider| if (rider.foe == foe) return s.riderShown(rider);
        for (s.bodies.constSlice()) |body| if (body.foe == foe) return s.ride.shownAt(body.at.x) * calc.ease(body.at.y, chasm_floor, chasm_floor + 3);
        return 1;
    }

    pub fn cameraFocus(s: *const Session, focus: V) V {
        const sway = sway_followed * s.ride.cart.at(&s.ride.course).z;
        const ahead = s.ride.at.add(v(look_ahead, minecart.bed_height + play_camera.focus_y, sway));
        return focus.lerp(ahead, calc.ease(s.view, 0, 1));
    }

    pub fn cameraScale(s: *const Session) f32 {
        return std.math.lerp(1, zoom, calc.ease(s.view, 0, 1));
    }
};

const chasm_floor: f32 = -9;

const ride_loadout = progression.Loadout{ .right = .{ .bow, .empty }, .left = @splat(.empty) };

fn board(g: *Game, area: *const arena.Arena) ?*Session {
    if (g.ride) |*s| return s;
    const at = area.minecart() orelse return null;
    if (g.state != .playing) return null;
    g.ride = .{ .ride = .init(at, .{ .seed = g.luck.random().int(u64) }), .own_loadout = g.configuredLoadout() };
    g.endAction();
    g.queue.clear();
    g.pending_loadout = null;
    g.traveler.loadout = ride_loadout;
    g.snapHeldItems();
    g.face = v(1, 0, 0);
    g.turn_goal = null;
    return &g.ride.?;
}

pub fn advance(g: *Game, input: hero_action.Input, area: *arena.Arena, held: bool) bool {
    const s = board(g, area) orelse return false;
    if (!g.vision.everything) g.vision.revealAll();
    switch (s.stage) {
        .riding => {
            roll(g, s, input, area, held);
            return true;
        },
        .stepping => |*hop| {
            g.time += tick;
            _ = game_surroundings.advanceSurroundings(g, area);
            g.fadeReactions(held);
            game_foes.settleFoes(g, area);
            game_projectiles.advanceWithoutHits(g, g.pos, area);
            carryBodies(g, s);
            s.view = calc.fadeToward(s.view, false, tick / view_time);
            hop.age += tick;
            const t = calc.ramp(hop.age, 0, step_off_time);
            s.parting = 1 - calc.ease(t, 0, 1);
            const arc = 0.42;
            const heading = g.face;
            g.pos = hop.from.lerp(hop.to, t).add(v(0, arc * calc.arch(t), 0));
            g.aimAt(calc.dirXZ(hop.from, hop.to));
            g.advanceTurn();
            g.motion.step(zero, g.face, heading, .{ .walking = false, .guarding = false, .pivot = true }, 0, g.time, tick);
            g.updateHeldItems();
            if (t == 1) {
                g.pos = hop.to;
                dropRiders(g, s);
                for (g.quarrels.slice()) |*bolt| {
                    if (bolt.flight.stopped == null) bolt.flight.stopped = 0;
                }
                s.stage = .ashore;
                g.fx.burst(.landing_dust, g.pos, zero, 6, 0.4);
                emit(.footstep);
            }
            return true;
        },
        .ashore => {
            s.view = calc.fadeToward(s.view, false, tick / view_time);
            carryBodies(g, s);
            keepAshore(g, &s.ride);
            return false;
        },
    }
}

fn roll(g: *Game, s: *Session, input: hero_action.Input, area: *arena.Arena, held: bool) void {
    const before = g.pos;
    const heading = g.face;
    const ride = &s.ride;
    g.time += tick;
    _ = game_surroundings.advanceSurroundings(g, area);
    const x = ride.cart.x;
    const events = ride.advance();
    scroll(g, ride.cart.x - x);
    g.fadeReactions(held);
    g.feel.expireFeedback();
    game_foes.settleFoes(g, area);
    g.velocity = zero;
    g.fall = 0;
    g.pos = ride.world(ride.cart.at(&ride.course)).add(v(0, minecart.bed_height, 0));
    for (events.constSlice()) |event| answer(g, s, event, area);
    if (g.state == .playing) shoot(g, s, input, before, area) else {
        var step = Game.Step{ .before = before, .heading = heading };
        _ = game_hero.advanceUpright(g, .{}, &step, area);
    }
    strikeSwitches(g, ride);
    carryRiders(g, s, area);
    g.motion.step(zero, g.face, heading, .{ .walking = false, .guarding = false, .pivot = true }, 0, g.time, tick);
    g.updateHeldItems();
    if (ride.phase == .arrived and g.state == .playing) arrive(g, s);
}

// The hero holds still and the world passes, so loose things move back with it.
fn scroll(g: *Game, moved: f32) void {
    const by = v(-moved, 0, 0);
    g.fx.shift(by);
    inline for (.{ "shots", "quarrels" }) |name| for (@field(g, name).slice()) |*shot| {
        if (shot.flight.stopped != null) shot.flight.tip = shot.flight.tip.add(by);
    };
    for (g.pitch.slice()) |*patch| patch.pos = patch.pos.add(by);
    for (g.firebombs.slice()) |*bomb| {
        if (bomb.settled != null or bomb.burst != null) bomb.center = bomb.center.add(by);
    }
    for (&g.gas) |*cloud| {
        if (cloud.remaining > 0) cloud.pos = cloud.pos.add(by);
    }
}

fn shoot(g: *Game, s: *Session, input: hero_action.Input, before: V, area: *arena.Arena) void {
    var step = Game.Step{ .before = before, .heading = g.face };
    const full = g.traveler.stats.maxStamina();
    g.traveler.stamina = full;
    defer g.traveler.stamina = full;
    const attack = input.attack or input.heavy;
    if (attack) s.loose = true;
    const drinking = input.use_item and g.current.action == .charged_shot and g.current.charge != null;
    if (drinking) {
        g.endAction();
        g.queue.clear();
    }
    const releasing = s.loose and g.current.action == .charged_shot and g.current.charge != null;
    if (releasing) s.loose = false;
    const draw = g.current.action == .idle and g.queue.action == .idle and !input.use_item;
    const aimed = hero_action.Input{
        .aim = input.facingDirection(),
        .heavy = draw or (attack and g.current.action == .drink and !g.echoing),
        .heavy_held = !releasing,
        .use_item = input.use_item,
        .cycle_item = input.cycle_item,
        .first_item = input.first_item,
    };
    const intent = game_hero.readIntent(g, aimed, &step, area);
    const action_input = game_hero.actOn(g, aimed, intent, &step, area);
    game_hero.recover(g, intent.request, false);
    game_attack.advanceAction(g, action_input, &step.walking, area);
    if (!game_harm.sufferAilments(g, area)) return;
    game_projectiles.advanceProjectiles(g, before, area, true);
    g.velocity = zero;
}

fn strikeSwitches(g: *Game, ride: *Ride) void {
    for (g.shots.slice()) |*arrow| {
        if (arrow.flight.stopped) |age| if (age > 0) continue;
        const from = arrow.flight.tip.subtract(arrow.flight.dir.scale(arrow.speed() * tick));
        const i = ride.strikeSwitch(from, arrow.flight.tip) orelse continue;
        const plate = ride.world(ride.course.switches.constSlice()[i].plate());
        arrow.flight.tip = calc.closestPointXZ(from, arrow.flight.tip, plate, 0, 1);
        arrow.flight.stopped = tick;
        emit(.throw_switch);
        g.fx.burstAt(.spark, arrow.flight.tip, arrow.flight.dir.negate(), 13, 1.1);
        game_harm.jolt(&g.feel, .{ .shake = 0.16, .low = 0.2, .high = 0.55 });
    }
}

fn answer(g: *Game, s: *Session, event: minecart.Event, area: *arena.Arena) void {
    const ride = &s.ride;
    switch (event) {
        .crashed => |i| {
            const hazard = ride.course.hazards.constSlice()[i];
            shatter(g, ride, hazard, 1);
            game_harm.jolt(&g.feel, crash_jolt);
            game_harm.groundImpact(g, .{ .at = g.pos, .strength = 1.5, .duration = 0.5 });
            if (g.state != .playing) return;
            const hp = g.traveler.hp;
            game_harm.hurt(g, crash_damage.get(hazard.kind), .{ .hit = .physical }, area);
            if (g.traveler.hp < hp) g.feel.flashFor(game.hurt_flash);
            if (g.state == .playing) game_hero.interruptAction(g);
        },
        .landed => {
            g.fx.burst(.spark, g.pos.subtract(v(0, minecart.bed_height, 0)), zero, 16, 1.2);
            g.fx.burst(.landing_dust, g.pos.subtract(v(0, minecart.bed_height, 0)), zero, 9, 0.8);
            game_harm.jolt(&g.feel, .{ .shake = 0.5, .low = 0.7, .high = 0.3 });
        },
        .bumped => game_harm.jolt(&g.feel, .{ .shake = 0.22, .low = 0.4, .high = 0.2 }),
        .joined => |i| enlist(g, ride, i, area),
        .wrecked => |i| {
            const rider = &ride.riders.slice()[i];
            const at = ride.world(rider.cart.at(&ride.course));
            g.fx.burst(.splinter, at, zero, 16, 1.5);
            g.fx.burst(.spark, at, zero, 14, 1.3);
            g.fx.burst(.cave_smoke, at, zero, 6, 0.7);
            emitAt(.break_wood, at);
            game_harm.groundImpact(g, .{ .at = at, .strength = 0.9, .duration = 0.35 });
            for (ride.course.hazards.constSlice()) |hazard| if (hazard.broken == 0) shatter(g, ride, hazard, 0.7);
            const f = &g.foes[rider.foe orelse return];
            if (f.hp == 0) return;
            game_foes.recordKill(g, f);
            game_foes.killFoe(g, f, area);
        },
        .arrived => {},
    }
}

fn shatter(g: *Game, ride: *const Ride, hazard: minecart.Hazard, power: f32) void {
    const at = ride.world(v(hazard.at, 0.3, minecart.laneZ(hazard.lane)));
    const ahead = v(1, 0, 0);
    switch (hazard.kind) {
        .rockfall => {
            emitAt(.boulder_impact, at);
            g.fx.burstScaled(.stone_chip, at, ahead, 26, 2.1 * power, 1.5);
            g.fx.burst(.landing_dust, at, ahead, 14, 1.3 * power);
            g.fx.burst(.cave_smoke, at, ahead, 8, 0.8 * power);
        },
        .barricade => {
            emitAt(.break_wood, at);
            g.fx.burstScaled(.board, at, ahead, 8, 1.9 * power, 1);
            g.fx.burst(.splinter, at, ahead, 22, 2 * power);
        },
        .gap => {
            emitAt(.boulder_impact, at);
            g.fx.burst(.splinter, at, ahead, 18, 1.7 * power);
            g.fx.burst(.spark, at, ahead, 20, 1.6 * power);
        },
    }
}

fn enlist(g: *Game, ride: *Ride, i: usize, area: *arena.Arena) void {
    const rider = &ride.riders.slice()[i];
    const slot = game_foes.openSlot(g, null, true, area) orelse {
        _ = ride.riders.pop();
        return;
    };
    const at = ride.world(rider.cart.at(&ride.course)).add(v(0, minecart.bed_height, 0));
    var f = Foe.spawn(.bandit_crossbowman, at);
    f.initMotion(area);
    f.face = calc.dirXZ(at, g.pos);
    f.state = .chase;
    f.max_hp = @min(f.max_hp, full_draw.weight.damage);
    f.hp = f.max_hp;
    f.summoner = foe_kind.nobody;
    f.wait(bandit.BowMove, .shoot).* = calc.pick(g.luck.random(), first_shot);
    rider.foe = slot;
    game_foes.fillSlot(g, slot, f);
}

fn carryRiders(g: *Game, s: *Session, area: *arena.Arena) void {
    const ride = &s.ride;
    var smoke = game_surroundings.Smoke{};
    var i = ride.riders.len;
    while (i > 0) {
        i -= 1;
        const rider = &ride.riders.slice()[i];
        if (rider.foe) |slot| {
            const f = &g.foes[slot];
            f.pos = ride.world(rider.cart.at(&ride.course)).add(v(0, minecart.bed_height, 0));
            f.velocity = zero;
            f.fall = 0;
            if (f.hp > 0) act(g, ride, rider, slot, area, &smoke) else {
                if (rider.rolling()) rider.fate = .dead;
                throwOff(g, s, rider, slot);
            }
        }
        if (!ride.gone(rider.*)) continue;
        if (rider.foe) |slot| vacate(&g.foes[slot]);
        _ = ride.riders.orderedRemove(i);
    }
    carryBodies(g, s);
}

fn vacate(f: *Foe) void {
    f.hp = 0;
    f.slain = null;
}

fn dropRiders(g: *Game, s: *Session) void {
    for (s.ride.riders.constSlice()) |rider| if (rider.foe) |slot| vacate(&g.foes[slot]);
    s.ride.riders.clear();
}

pub fn abandon(g: *Game) void {
    const s = if (g.ride) |*s| s else return;
    if (s.stage == .ashore) return;
    dropRiders(g, s);
    for (s.bodies.constSlice()) |body| vacate(&g.foes[body.foe]);
    g.quarrels.clear();
    if (s.own_loadout) |own| g.traveler.loadout = own;
    g.ride = null;
}

fn act(g: *Game, ride: *const Ride, rider: *const minecart.Rider, slot: usize, area: *arena.Arena, smoke: *game_surroundings.Smoke) void {
    const f = &g.foes[slot];
    f.pitch_ticks -|= 1;
    if (game_foes.advanceAilments(g, slot, area) and f.hp == 0) return;
    const idle, const calm, const patrol = foe_ai.beginTurn(f);
    defer f.easeRest(idle, calm, patrol);
    const turn_rate = 6;
    switch (f.state) {
        .windup => game_foes.banditAttack(g, f, area),
        .recover, .stagger, .fallen => {
            sim_time.countDown(&f.timer);
            if (f.timer == 0) f.state = .chase;
        },
        .stunned => {},
        else => {
            f.turnTo(g.pos, turn_rate);
            const settled = @abs(rider.cart.x - ride.cart.x - rider.post) < minecart.lane_gap;
            if (g.state != .playing or !rider.rolling() or !settled or !f.ready(bandit.BowMove, .shoot)) return;
            if (smoke.hides(g, f.pos, g.pos)) return;
            f.windUpMove(bandit.BowMove, .shoot);
        },
    }
}

fn throwOff(g: *Game, s: *Session, rider: *minecart.Rider, slot: usize) void {
    rider.foe = null;
    const f = &g.foes[slot];
    const at = rider.cart.at(&s.ride.course).add(v(0, minecart.bed_height, 0));
    const away = calc.dirXZ(g.pos, f.pos);
    const aside: f32 = if (away.z < 0) -1 else 1;
    const body = Body{ .foe = slot, .at = at, .velocity = v(0.8 * rider.speed, 2.4, 1.9 * aside) };
    s.bodies.append(body) catch {
        f.slain = null;
    };
}

fn carryBodies(g: *Game, s: *Session) void {
    const gravity = 15;
    const grip = 9;
    const ride = &s.ride;
    var i = s.bodies.len;
    while (i > 0) {
        i -= 1;
        const body = &s.bodies.slice()[i];
        const f = &g.foes[body.foe];
        if (f.hp > 0 or f.slain == null) {
            _ = s.bodies.swapRemove(i);
            continue;
        }
        body.velocity.y -= gravity * tick;
        body.at = body.at.add(body.velocity.scale(tick));
        if (body.at.y <= 0 and !ride.course.chasmAt(body.at.x)) {
            body.at.y = 0;
            body.velocity = .{ .x = calc.approach(body.velocity.x, 0, grip * tick, grip * tick), .y = 0, .z = calc.approach(body.velocity.z, 0, grip * tick, grip * tick) };
        }
        f.pos = ride.world(body.at);
        f.fall = 0;
        if (body.at.y < chasm_floor or ride.passed(body.at.x)) f.slain = null;
    }
}

fn arrive(g: *Game, s: *Session) void {
    g.endAction();
    g.queue.clear();
    const own = s.own_loadout;
    s.own_loadout = null;
    s.stage = .{ .stepping = .{ .from = g.pos, .to = g.pos.add(v(0, -minecart.bed_height, step_off_out)) } };
    if (own) |loadout| g.editLoadout(loadout);
}

pub const station = struct {
    pub const west: f32 = -9;
    pub const east: f32 = 7.5;
    pub const north: f32 = -5.6;
    pub const south: f32 = 5.4;
};

fn keepAshore(g: *Game, ride: *const Ride) void {
    const room = g.bodyRadius();
    const home = ride.at;
    g.pos.x = std.math.clamp(g.pos.x, home.x + station.west, home.x + station.east);
    g.pos.z = std.math.clamp(g.pos.z, home.z + station.north, home.z + station.south);
    const cart = ride.world(ride.cart.at(&ride.course));
    const reach = rl.Vector2.init(minecart.cart_half_length + room, minecart.cart_half_width + room);
    const off = g.pos.subtract(cart);
    const deep = rl.Vector2.init(reach.x - @abs(off.x), reach.y - @abs(off.z));
    if (deep.x <= 0 or deep.y <= 0) return;
    if (deep.x < deep.y) g.pos.x = cart.x + std.math.copysign(reach.x, off.x) else g.pos.z = cart.z + std.math.copysign(reach.y, off.z);
}

const testing = std.testing;
const map_format = @import("map_format.zig");
const fixture = @import("game_fixture.zig");

const Track = struct {
    area: *arena.Arena,
    g: Game,

    fn open() !Track {
        var map = try map_format.parse(
            \\version: 10
            \\floor: 56 32
            \\climate: cave
            \\start: 0 0 90
            \\at: location 0 0 0 w=4 d=2 locationName=minecart
        );
        defer map.deinit();
        const area = try fixture.loadedArena(&map);
        errdefer area.destroy();
        var t = Track{ .area = area, .g = Game.fresh(area) };
        t.step(.{});
        return t;
    }

    fn close(t: *Track) void {
        t.g.deinit();
        t.area.destroy();
    }

    fn step(t: *Track, input: hero_action.Input) void {
        t.g.update(input, t.area);
    }

    fn ride(t: *Track) *Ride {
        return &t.g.ride.?.ride;
    }

    fn clearLine(t: *Track) void {
        t.ride().course.switches.clear();
        t.ride().course.hazards.clear();
        t.ride().course.raids.clear();
    }

    fn until(t: *Track, seconds: f32, input: hero_action.Input, comptime done: fn (*Track) bool) !void {
        for (0..sim_time.ticksOf(seconds)) |_| {
            if (done(t)) return;
            t.step(input);
        }
        return error.NeverHappened;
    }

    fn drawn(t: *Track) bool {
        return if (t.g.current.charge) |charge| charge.phase == .held else false;
    }
};

test "the bow stays drawn, looses on a press and never spends an arrow" {
    var t = try Track.open();
    defer t.close();
    t.clearLine();
    const full = t.g.traveler.stats.maxStamina();
    try testing.expectEqual(full, t.g.traveler.stamina);
    const aim = hero_action.Input{ .aim = v(0, 0, 1) };
    t.g.traveler.ammo = .ice;
    t.g.traveler.ice_arrows = 3;
    for ([_]u8{ t.g.traveler.arrows, 1, 0 }) |arrows| {
        t.g.traveler.arrows = arrows;
        try testing.expect(t.g.hasArrow() and !t.g.usingIce());
        try t.until(2, aim, Track.drawn);
        var press = aim;
        press.attack = true;
        t.step(press);
        try testing.expectEqual(1, t.g.shots.len);
        for (0..sim_time.ticksOf(1.2)) |_| {
            t.step(aim);
            try testing.expectEqual(full, t.g.traveler.stamina);
        }
        try testing.expectEqual(0, t.g.shots.len);
        try testing.expectEqual(arrows, t.g.traveler.arrows);
        try testing.expectEqual(3, t.g.traveler.ice_arrows);
        try testing.expectEqual(.ice, t.g.traveler.ammo);
    }
    try testing.expectEqual(t.g.ride.?.ride.at.x, t.g.pos.x);
}

test "attacking on the ride cancels a gathering Crystal Echo and fires the bow" {
    var t = try Track.open();
    defer t.close();
    t.clearLine();
    const hero = &t.g.traveler;
    hero.rested = true;
    _ = hero.pouch.add(.crystal_echo, 1);
    hero.belt.put(0, .crystal_echo);
    hero.belt.first();
    t.step(.{ .use_item = true });
    for (0..sim_time.ticksOf(1)) |_| t.step(.{});
    try testing.expect(t.g.drinking == .crystal_echo);
    t.step(.{ .attack = true });
    try testing.expect(t.g.drinking == null);
    var fired = false;
    for (0..sim_time.ticksOf(3)) |_| {
        t.step(.{});
        fired = fired or t.g.shots.len != 0;
    }
    try testing.expect(fired and !t.g.echoing);
    try testing.expectEqual(1, hero.beltCount(.crystal_echo));
}

test "clearing equipment on the ride leaves the borrowed bow until the station" {
    var t = try Track.open();
    defer t.close();
    t.clearLine();
    t.g.clearEquipment();
    try testing.expectEqual(progression.Loadout.unarmed, t.g.configuredLoadout());
    try testing.expectEqual(ride_loadout, t.g.traveler.loadout);
    try t.until(2, .{}, Track.drawn);
    arrive(&t.g, &t.g.ride.?);
    try testing.expectEqual(progression.Loadout.unarmed, t.g.traveler.loadout);
}

test "an arrow throws the switch ahead and the cart takes the crossover" {
    var t = try Track.open();
    defer t.close();
    t.clearLine();
    const ride = t.ride();
    ride.course.switches.appendAssumeCapacity(.{ .at = 24, .from = 1, .to = 0, .thrown = false, .swing = 0 });
    while (ride.cart.x < ride.course.length / 2) {
        const s = ride.course.switches.constSlice()[0];
        const plate = ride.world(s.plate());
        const near = calc.distXZ(plate, t.g.pos) < 16;
        t.step(.{ .aim = calc.dirXZ(t.g.pos, plate), .attack = near and !s.thrown and Track.drawn(&t) and t.g.shots.len == 0 });
    }
    try testing.expect(ride.course.switches.constSlice()[0].thrown);
    try testing.expectEqual(minecart.laneZ(0), t.g.pos.z);
}

test "a full draw kills a bandit, who leaves his cart to fall behind" {
    var t = try Track.open();
    defer t.close();
    t.clearLine();
    t.ride().due = 1;
    const ride = t.ride();
    var kills: usize = 0;
    var hurt = false;
    for (0..sim_time.ticksOf(25)) |_| {
        const rider = if (ride.riders.len > 0) ride.riders.constSlice()[0] else null;
        const aim = if (rider) |r| calc.dirXZ(t.g.pos, t.g.foes[r.foe orelse 0].pos) else v(1, 0, 0);
        const close = if (rider) |r| r.rolling() and calc.distXZ(t.g.foes[r.foe.?].pos, t.g.pos) < 10 else false;
        t.step(.{ .aim = aim, .attack = close and Track.drawn(&t) });
        hurt = hurt or t.g.traveler.hp < t.g.traveler.stats.maxHp();
        if (rider) |r| if (r.fate == .dead and kills == 0) {
            kills = 1;
        };
        if (kills == 1 and ride.riders.len == 0) break;
    }
    try testing.expectEqual(1, kills);
    try testing.expectEqual(0, ride.riders.len);
    for (t.g.foes) |f| try testing.expect(f.hp == 0 and f.slain == null);
    try testing.expectEqual(0, t.g.items.len);
}

fn joined(t: *Track) !usize {
    t.clearLine();
    t.ride().due = 1;
    for (0..sim_time.ticksOf(4)) |_| {
        if (t.ride().riders.len > 0) return t.ride().riders.constSlice()[0].foe.?;
        t.step(.{ .aim = v(1, 0, 0) });
    }
    return error.NeverHappened;
}

test "a cart whose bandit died leaves the next bandit in that slot alone" {
    var t = try Track.open();
    defer t.close();
    const slot = try joined(&t);
    game_foes.killFoe(&t.g, &t.g.foes[slot], t.area);
    t.step(.{});
    try testing.expectEqual(null, t.ride().riders.constSlice()[0].foe);
    t.g.foes[slot].slain = null;
    t.ride().due = 1;
    try t.until(6, .{}, struct {
        fn second(track: *Track) bool {
            return for (track.ride().riders.constSlice()) |rider| {
                if (rider.foe != null) break true;
            } else false;
        }
    }.second);
    for (0..sim_time.ticksOf(6)) |_| {
        t.step(.{});
        t.g.traveler.hp = t.g.traveler.stats.maxHp();
        for (t.ride().riders.constSlice()) |rider| if (rider.foe) |own| {
            try testing.expect(t.g.foes[own].hp > 0);
            try testing.expectEqual(t.ride().world(rider.cart.at(&t.ride().course)).x, t.g.foes[own].pos.x);
        };
    }
}

test "poison wears down a bandit on the rails" {
    var t = try Track.open();
    defer t.close();
    const slot = try joined(&t);
    const f = &t.g.foes[slot];
    const full = f.hp;
    f.weapon_ailments.applyDose(.poison, 1000, &f.indicators);
    for (0..sim_time.ticksOf(3)) |_| t.step(.{});
    try testing.expect(f.hp < full);
}

test "a rider loses the pitch coating after passing a spill" {
    var t = try Track.open();
    defer t.close();
    const slot = try joined(&t);
    const f = &t.g.foes[slot];
    @import("pitch.zig").spill(&t.g, f.pos, t.area);
    t.step(.{});
    try testing.expect(f.pitch_ticks > 0);
    t.g.pitch.slice()[0].left = 1;
    const remaining = f.pitch_ticks;
    for (0..remaining) |_| {
        t.step(.{});
        t.g.traveler.hp = t.g.traveler.stats.maxHp();
    }
    try testing.expect(f.hp > 0);
    try testing.expectEqual(0, f.pitch_ticks);
}

test "smoke keeps a ready rider from starting a shot until the traveler is visible" {
    var t = try Track.open();
    defer t.close();
    const slot = try joined(&t);
    const f = &t.g.foes[slot];
    const rider = &t.ride().riders.slice()[0];
    rider.post = 5;
    rider.cart.x = t.ride().cart.x + rider.post;
    f.wait(bandit.BowMove, .shoot).* = 0;
    t.g.putGas(0, .{ .pos = t.g.pos, .kind = .smoke, .remaining = comptime sim_time.ticksOf(2) });
    carryRiders(&t.g, &t.g.ride.?, t.area);
    try testing.expectEqual(.chase, f.state);
    t.g.gas[0].remaining = 0;
    carryRiders(&t.g, &t.g.ride.?, t.area);
    try testing.expectEqual(.windup, f.state);
}

test "gas and settled throwables stay with the ground the cart leaves" {
    var t = try Track.open();
    defer t.close();
    t.clearLine();
    t.g.putGas(0, .{ .pos = t.g.pos, .kind = .smoke, .remaining = 1000 });
    t.g.firebombs.appendAssumeCapacity(.{ .kind = .rancid_meat, .center = t.g.pos, .heading = v(1, 0, 0), .speed = 0, .lift = 0, .remaining = 0, .settled = 0 });
    const from = t.g.pos.x;
    for (0..sim_time.ticksOf(4)) |_| t.step(.{});
    const rolled = t.ride().cart.x;
    try testing.expect(rolled > 2);
    try testing.expectApproxEqAbs(from - rolled, t.g.gas[0].pos.x, 0.01);
    try testing.expectApproxEqAbs(from - rolled, t.g.firebombs.constSlice()[0].center.x, 0.01);
}

test "a bandit still in sight at the station fades out with his cart while gas keeps thinning" {
    var t = try Track.open();
    defer t.close();
    t.clearLine();
    t.ride().course.length = 30;
    while (t.ride().phase != .arrived) t.step(.{});
    const slot = game_foes.openSlot(&t.g, null, true, t.area).?;
    t.g.foes[slot] = .spawn(.bandit_crossbowman, t.g.pos);
    t.ride().riders.clear();
    t.ride().riders.appendAssumeCapacity(.{ .foe = slot, .cart = .{ .x = 33, .route = .{ .lane = 0 } }, .speed = 0, .post = 3 });
    t.g.putGas(0, .{ .pos = t.g.pos, .kind = .smoke, .remaining = 1000 });
    var shown = t.g.foeShown(slot);
    try testing.expectEqual(1, shown);
    while (t.g.ride.?.stage != .ashore) {
        const gas = t.g.gas[0].remaining;
        t.step(.{});
        const now = t.g.foeShown(slot);
        try testing.expect(now <= shown and shown - now < 0.05 and t.g.gas[0].remaining < gas);
        shown = now;
    }
    try testing.expect(t.g.foes[slot].hp == 0 and t.ride().riders.len == 0);
}

test "a bandit left alone shoots the hero" {
    var t = try Track.open();
    defer t.close();
    t.clearLine();
    t.ride().due = 1;
    const full = t.g.traveler.hp;
    for (0..sim_time.ticksOf(14)) |_| t.step(.{ .aim = v(1, 0, 0) });
    try testing.expect(t.g.traveler.hp < full);
    try testing.expect(t.g.state == .playing);
}

test "a crash costs health once and the cart rolls on" {
    for (std.enums.values(minecart.Hazard.Kind)) |kind| {
        var t = try Track.open();
        defer t.close();
        t.clearLine();
        const ride = t.ride();
        ride.course.hazards.appendAssumeCapacity(.{ .at = 18, .lane = 1, .kind = kind });
        const full = t.g.traveler.hp;
        while (ride.cart.x < 40) t.step(.{ .aim = v(1, 0, 0) });
        const lost = full - t.g.traveler.hp;
        try testing.expect(lost > 0 and lost <= crash_damage.get(kind));
        try testing.expect(ride.speed > 0);
    }
}

test "the hero steps off at the station with their own gear and walks around the cart" {
    var t = try Track.open();
    defer t.close();
    t.clearLine();
    const own = t.g.configuredLoadout();
    try testing.expect(!std.meta.eql(own, t.g.traveler.loadout));
    t.ride().course.length = 30;
    while (t.g.ride.?.stage != .ashore) t.step(.{ .aim = v(1, 0, 0) });
    try testing.expectEqual(own, t.g.traveler.loadout);
    const cart = t.ride().world(t.ride().cart.at(&t.ride().course));
    for ([_]V{ v(0, 0, -1), v(1, 0, 0), v(0, 0, -1), v(-1, 0, 0), v(0, 0, 1) }) |move| for (0..sim_time.ticksOf(1.5)) |_| {
        t.step(.{ .move = move });
        const off = t.g.pos.subtract(cart);
        try testing.expect(@abs(off.x) > minecart.cart_half_length or @abs(off.z) > minecart.cart_half_width);
    };
    try testing.expect(t.g.ride.?.view == 0);
}

test "dying on the ride starts a new one with the hero's own gear kept" {
    var t = try Track.open();
    defer t.close();
    const own = t.g.configuredLoadout();
    for (0..sim_time.ticksOf(4)) |_| t.step(.{ .aim = v(1, 0, 0) });
    game_harm.hurt(&t.g, std.math.maxInt(u16), .ongoing, t.area);
    try testing.expect(t.g.state == .dead);
    for (0..60) |_| t.step(.{});
    @import("game_rest.zig").rise(&t.g, t.area);
    try testing.expectEqual(own, t.g.configuredLoadout());
    t.step(.{});
    try testing.expectEqual(own, t.g.configuredLoadout());
    try testing.expectEqual(minecart.Ride.Phase.boarding, t.ride().phase);
}
