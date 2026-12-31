const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foe_ai = @import("foe_ai.zig");
const foes = @import("foe.zig");
const fx = @import("fx.zig");
const lantern = @import("mother_lantern.zig");
const time = @import("sim_time.zig");

const rl = @import("raylib");
const V = rl.Vector3;
const v = V.init;
const Foe = foes.Foe;
const Lantern = foes.Lantern;
const Move = lantern.Move;
const Prey = foe_ai.Prey;
const tick = time.tick;
const countDown = time.countDown;
const distXZ = calc.distXZ;
const zero = calc.zero;

pub const wake_range: f32 = 11;
pub const first_flash: f32 = 6.5;
const opening_pause: f32 = 1;
const pause_range = [2]f32{ 0.3, 0.8 };
pub const turn_rate: f32 = 1.6;
const idle_turn_rate: f32 = 0.4;
const claw_radius: f32 = 0.22;
pub const stab_radius: f32 = 0.7;

const first_brood: f32 = 10;
const first_threads: f32 = 1.5;
const rouse_flash_delay: f32 = 4;
const rouse_dust_interval: f32 = 0.16;
const flash_spark_interval: f32 = 0.085;
const fury_pause: f32 = 0.7;
const jab_chance: f32 = 0.4;
const close_delay: f32 = 2;
const quick_chance: f32 = 0.75;
const lit_coverage: f32 = 0.5;

pub const Outcome = struct {
    hit: ?foe_ai.Hit = null,
    tremor: ?foe_ai.Tremor = null,
    flash: bool = false,
    spit: ?V = null,
    brood: u8 = 0,
    threads: bool = false,
    quit: bool = false,
};

pub fn inView(f: *const Foe, at: V, area: *arena.Arena) bool {
    return area.sight().sightCoverage(f.pos, at) >= lit_coverage;
}

pub fn lights(f: *const Foe, rock: arena.Block, area: *arena.Arena) bool {
    const at = v(rock.x, 0, rock.z);
    const near = distXZ(f.pos, at) - @max(rock.w, rock.d) * std.math.sqrt2 - 0.15;
    if (near > foe_ai.leash_radius) return false;
    return near <= 0 or inView(f, calc.offsetXZ(f.pos, calc.dirXZ(f.pos, at), near), area);
}

fn attends(mother: *const Foe, other: *const Foe) bool {
    return distXZ(mother.pos, if (other.summoner != null) other.home else other.pos) <= foe_ai.leash_radius;
}

pub fn tends(mother: *const Foe, other: *const Foe) bool {
    return other.kind == .larva and other.hp != 0 and attends(mother, other);
}

fn broodRoom(mother: *const Foe, peers: []const Foe, limit: u8) u8 {
    var room = limit;
    for (peers) |*other| {
        if (room == 0) break;
        if (tends(mother, other)) room -= 1;
    }
    return room;
}

pub fn step(f: *Foe, prey: Prey, peers: []const Foe, area: *arena.Arena, random: std.Random, effects: *fx.Effects) Outcome {
    const m = &f.lantern_motion.?;
    var out = Outcome{};
    if (m.interrupted(f)) |move| {
        if (move == .flash) m.can_chain_flash = false;
        f.cutShort(foes.blowIndex(Move, move), m.blow(move).cooldown);
    }
    if (m.roused) {
        m.roused = false;
        open(f, m);
    }
    if (m.brood_due) |*due| {
        countDown(due);
        if (due.* == 0) {
            m.brood_due = null;
            out.brood = @min(broodRoom(f, peers, m.wave().cap()), m.wave().flash);
        }
    }
    const before = m.rig;
    const awake = f.state != .idle;
    const close = Lantern.blows.get(.snap).trigger;
    m.close_time = if (awake and calc.distSquaredXZ(f.pos, prey.pos) <= close * close) @min(m.close_time + tick, close_delay) else 0;
    switch (f.state) {
        .idle => {
            f.face = calc.turnToward(f.face, m.rooted, idle_turn_rate * tick);
            wake(f, prey.pos, area);
        },
        .chase, .fleeing, .returning, .crouch, .dash => pursue(f, prey, peers, area, random),
        .windup => {
            const move = f.lanternMove();
            const aim = lantern.timings.get(move).aim;
            const aimed = f.attackProgress() >= aim;
            countDown(&f.timer);
            if (f.attackProgress() < aim) {
                turn(f, prey.pos);
                if (move == .stab or move == .snap or move == .jab) m.mark = markAhead(f, move, prey.pos);
            } else if (move == .stab and !aimed) effects.burst(.dust, m.mark, zero, 8, 0.7);
            if (move == .flash and f.timer == 0) m.lay = landing(f, m, prey.pos, area);
            if (move == .rouse and f.attackProgress() > 0.3 and @mod(f.timer, rouse_dust_interval) < tick) {
                const rim = calc.offsetXZ(f.pos, calc.randomHeading(random), lantern.hole_radius);
                effects.burst(.landing_dust, rim, zero, 4, 0.8);
            }
        },
        .stunned => m.pause = pause_range[1],
        .recover, .stagger, .fallen => {
            const was = f.recoverProgress();
            countDown(&f.timer);
            if (f.state == .recover and f.lanternMove() == .flash) {
                const now = f.recoverProgress();
                if (was < lantern.soft_start and now >= lantern.soft_start) {
                    const at = m.world(f, lantern.softBulbs(m.lay)[0].pos);
                    out.tremor = .{ .at = v(at.x, f.pos.y, at.z), .strength = 0.6 };
                    effects.burstScaled(.landing_dust, out.tremor.?.at, zero, 14, 1.1, 1.1);
                    m.brood_due = lantern.brood_delay;
                }
            }
            if (f.timer == 0) {
                f.state = .chase;
                m.pause = calc.between(random, pause_range[0], pause_range[1]) * @as(f32, if (m.fury) fury_pause else 1);
            }
        },
    }
    m.follow(f);
    out.quit = awake and f.state == .idle;
    if (f.state != .windup) return out;
    const move = f.lanternMove();
    switch (move) {
        .snap, .jab, .sweep => if (f.attackProgress() >= lantern.fastFrom(move)) {
            if (!f.landed and prey.vulnerable and clawCrosses(f, &before, prey) and combat.clearTorso(f.pos, prey.pos, area)) {
                f.landed = true;
                out.hit = hitFrom(f, prey);
            }
            const claw = m.rig.armCurve(m.clawIndex());
            const tip = m.world(f, claw.reachAlong(1));
            for ([_]V{ m.world(f, before.armCurve(m.clawIndex()).reachAlong(1)), m.world(f, claw.reachAlong(0)) }) |from| {
                @import("game_props.zig").sweep(effects, area, f.pos, from, tip, claw_radius);
            }
        },
        .stab => if (f.timer == 0) {
            out.tremor = .{ .at = m.mark, .strength = 0.9 };
            effects.burstScaled(.landing_dust, m.mark, zero, 16, 1.2, 1.2);
            effects.burst(.stone_chip, m.mark, zero, 12, 1.4);
            if (prey.vulnerable and distXZ(m.mark, prey.pos) <= stab_radius and combat.sameLevel(m.mark, prey.pos) and
                !combat.acrossMist(f.pos, prey.pos, area)) out.hit = hitFrom(f, prey);
            @import("game_props.zig").blast(effects, area, m.mark, stab_radius);
        },
        .flash => {
            out.flash = f.timer == 0;
            if (out.flash) m.can_chain_flash = true;
            if (out.flash or (f.attackProgress() > 0.6 and @mod(f.timer, flash_spark_interval) < tick)) {
                effects.burstAt(.spark, m.world(f, m.rig.lantern()), zero, if (out.flash) 40 else 3, 1.6);
            }
        },
        .spit => if (f.timer == 0 and !combat.acrossMist(f.pos, prey.pos, area)) {
            var pose = f.lanternPose();
            pose.look.recipe = area.trunkRecipes().mother_lantern;
            out.spit = pose.mouth();
        },
        .brood => if (f.timer == 0) {
            out.brood = broodRoom(f, peers, m.wave().call);
            effects.burstScaled(.landing_dust, f.pos, zero, 12, 1.2, 1.1);
        },
        .threads => out.threads = f.timer == 0 and !combat.acrossMist(f.pos, prey.pos, area),
        .rouse => if (f.timer == 0) {
            out.tremor = .{ .at = f.pos, .strength = 1.3, .duration = 0.5 };
            effects.burstScaled(.landing_dust, f.pos, zero, 20, 1.5, 1.3);
        },
    }
    return out;
}

fn hitFrom(f: *const Foe, prey: Prey) foe_ai.Hit {
    return f.hitOf(f.attack(), calc.dirXZ(f.pos, prey.pos));
}

fn wake(f: *Foe, hero: V, area: *arena.Arena) void {
    const m = &f.lantern_motion.?;
    const distance = distXZ(f.pos, hero);
    if (f.hp == f.max_hp and (distance > wake_range or !inView(f, hero, area))) return;
    f.state = .chase;
    open(f, m);
}

fn open(f: *Foe, m: *Lantern) void {
    f.outside_time = 0;
    m.pause = opening_pause;
    f.wait(Move, .flash).* = first_flash;
    f.wait(Move, .brood).* = first_brood;
}

fn turn(f: *Foe, hero: V) void {
    f.turnTo(hero, turn_rate);
}

fn pursue(f: *Foe, prey: Prey, peers: []const Foe, area: *arena.Arena, random: std.Random) void {
    const m = &f.lantern_motion.?;
    const hero = prey.pos;
    const distance = distXZ(f.pos, hero);
    if (foe_ai.tallyOutside(f, distance > foe_ai.leash_radius)) return m.rest(f);
    if (distance <= wake_range) m.can_chain_flash = false;
    turn(f, hero);
    countDown(&m.pause);
    if (m.pause > 0 or combat.acrossMist(f.pos, hero, area)) return;
    const move: Move = if (!m.fury and f.atHalfHealth()) .rouse else choose(f, prey, distance, peers, area, random) orelse return;
    if (move == .rouse) enrage(f, m);
    m.last = move;
    m.second = false;
    m.claw = if (m.local(f, hero).x < 0) -1 else 1;
    m.mark = markAhead(f, move, hero);
    f.windUpMove(Move, if (move == .snap and random.float(f32) < jab_chance) .jab else move);
}

pub fn follows(f: *Foe, hero: V) bool {
    const m = &f.lantern_motion.?;
    if (f.state != .windup or f.lanternMove() != .jab or m.second) return false;
    m.second = true;
    m.claw = -m.claw;
    m.mark = markAhead(f, .jab, hero);
    f.windUpMove(Move, .jab);
    return true;
}

// Set at heave start so interruption cannot retrigger it.
fn enrage(f: *Foe, m: *Lantern) void {
    m.fury = true;
    m.can_chain_flash = false;
    const flash = f.wait(Move, .flash);
    flash.* = std.math.clamp(flash.*, rouse_flash_delay, m.blow(.flash).cooldown);
    f.wait(Move, .threads).* = first_threads;
}

fn choose(f: *const Foe, prey: Prey, distance: f32, peers: []const Foe, area: *arena.Arena, random: std.Random) ?Move {
    const hero = prey.pos;
    const m = &f.lantern_motion.?;
    const chain = m.can_chain_flash and distance > wake_range and distance <= foe_ai.leash_radius;
    if (prey.silk == .clear and (f.ready(Move, .flash) or chain)) return .flash;
    const facing = calc.dotXZ(f.face, calc.faceToward(f.pos, hero, f.face));
    const spit = Lantern.blows.get(.spit);
    if (prey.silk == .held and f.ready(Move, .spit) and distance <= spit.trigger and
        faces(facing, .spit) and inView(f, hero, area)) return .spit;
    var specials = std.BoundedArray(Move, 2){};
    if (m.fury and f.ready(Move, .threads) and prey.silk == .clear) specials.appendAssumeCapacity(.threads);
    if (f.ready(Move, .brood) and finishesBeforeFlash(f, .brood) and broodRoom(f, peers, m.wave().call) > 0) specials.appendAssumeCapacity(.brood);
    if (pick(&specials, m.last, random)) |move| return move;
    var options = std.BoundedArray(Move, std.enums.values(Move).len){};
    for (std.enums.values(Move)) |move| {
        if (!lantern.timings.get(move).regular) continue;
        const blow = Lantern.blows.get(move);
        if (!f.ready(Move, move) or distance < blow.near or distance > blow.trigger or !faces(facing, move)) continue;
        if (move == .spit and (prey.silk == .held or !inView(f, hero, area))) continue;
        options.appendAssumeCapacity(move);
    }
    if (m.close_time >= close_delay and options.len > 1) {
        if (std.mem.indexOfScalar(Move, options.constSlice(), .snap)) |i| {
            if (random.float(f32) < quick_chance) return .snap;
            _ = options.swapRemove(i);
        }
    }
    return pick(&options, m.last, random);
}

fn faces(facing: f32, move: Move) bool {
    return facing >= @cos(std.math.degreesToRadians(lantern.timings.get(move).facing));
}

fn pick(options: anytype, last: ?Move, random: std.Random) ?Move {
    if (options.len > 1) if (last) |previous| if (std.mem.indexOfScalar(Move, options.constSlice(), previous)) |i| {
        _ = options.swapRemove(i);
    };
    return if (options.len == 0) null else options.get(random.uintLessThan(usize, options.len));
}

fn finishesBeforeFlash(f: *const Foe, move: Move) bool {
    const blow = f.lantern_motion.?.blow(move);
    return f.wait(Move, .flash).* > blow.tell + blow.recover;
}

fn markAhead(f: *const Foe, move: Move, hero: V) V {
    const blow = Lantern.blows.get(move);
    const aim = calc.faceToward(f.pos, hero, f.face);
    const at = calc.offsetXZ(f.pos, aim, std.math.clamp(distXZ(f.pos, hero), blow.near, blow.reach));
    return v(at.x, f.pos.y, at.z);
}

// Sweep between ticks. A fast claw can cross the hero in one tick.
fn clawCrosses(f: *const Foe, before: *const lantern.Rig, prey: Prey) bool {
    const m = &f.lantern_motion.?;
    if (distXZ(f.pos, prey.pos) > f.attack().reach + prey.radius) return false;
    const side = m.clawIndex();
    const previous = before.armCurve(side);
    const current = m.rig.armCurve(side);
    const samples = 12;
    var last: ?V = null;
    for (0..samples) |i| {
        const t = std.math.lerp(-1.0, 1.0, @as(f32, @floatFromInt(i)) / (samples - 1));
        const from = m.world(f, previous.reachAlong(t));
        const to = m.world(f, current.reachAlong(t));
        if (prey.touchedBy(from, to, claw_radius)) return true;
        if (last) |near| if (prey.touchedBy(near, to, claw_radius)) return true;
        last = to;
    }
    return false;
}

pub const lay_spread = [_]f32{ 1.3, 1.0, 1.6, 0.7, 1.9, 0.4, 2.2 };

fn landing(f: *const Foe, m: *const Lantern, hero: V, area: *arena.Arena) f32 {
    const first = if (m.fury) -m.tail else m.tail;
    for ([_]f32{ first, -first }) |side| for (lay_spread) |angle| {
        if (clearLanding(f, m, side * angle, hero, area)) return side * angle;
    };
    return first * lay_spread[0];
}

pub fn clearLanding(f: *const Foe, m: *const Lantern, lay: f32, hero: V, area: *arena.Arena) bool {
    for (lantern.softBulbs(lay)) |bulb| {
        const world = m.world(f, bulb.pos);
        const at = v(world.x, f.pos.y, world.z);
        if (!area.fitsAt(at, bulb.radius)) return false;
        if (distXZ(at, hero) < bulb.radius + arena.actor_radius) return false;
    }
    return true;
}

test "Mother Lantern's feet hold the ground as she turns, step one neighbour at a time and land when she stops" {
    const Gait = lantern.Gait;
    var gait: Gait = .{};
    var facing: f32 = 0;
    var swing_ticks: [gait.feet.len]usize = @splat(0);
    var shortest_swing: usize = std.math.maxInt(usize);
    var swings: usize = 0;
    var widest: f32 = 0;
    var fastest: f32 = 0;
    const turning = time.ticksOf(std.math.tau / turn_rate);
    for (0..turning + time.ticksOf(1)) |n| {
        const before = gait;
        const rate: f32 = if (n < turning / 2) turn_rate else if (n < turning) -turn_rate else 0;
        facing = calc.wrapAngle(facing + rate * tick);
        gait.advance(facing, tick);
        const moved = calc.wrapAngle(facing - before.turn);
        for (before.feet, gait.feet, 0..) |was, foot, i| {
            const ground_step = @abs(foot.offset + moved - was.offset);
            fastest = @max(fastest, ground_step / tick);
            widest = @max(widest, @abs(foot.offset));
            if (was.swing == null and foot.swing == null) try std.testing.expectApproxEqAbs(was.offset - moved, foot.offset, 1e-5);
            if (foot.swing != null) {
                if (was.swing == null) swings += 1;
                swing_ticks[i] += 1;
                if (i > 0 and was.swing == null) if (gait.feet[i - 1].swing) |t| try std.testing.expect(t >= 0.5);
            } else if (was.swing != null) {
                shortest_swing = @min(shortest_swing, swing_ticks[i] + 1);
                swing_ticks[i] = 0;
            }
        }
    }
    for (gait.feet) |foot| {
        try std.testing.expect(foot.swing == null);
        try std.testing.expect(@abs(foot.offset) <= Gait.reach + turn_rate * Gait.swing_time);
    }
    try std.testing.expect(swings >= 2 * gait.feet.len);
    try std.testing.expect(@as(f32, @floatFromInt(shortest_swing)) * tick >= Gait.swing_time - tick);
    std.debug.print("lantern gait: {d} steps, shortest {d:.3} s, widest offset {d:.3} rad, fastest foot {d:.2} rad/s\n", .{ swings, @as(f32, @floatFromInt(shortest_swing)) * tick, widest, fastest });
}
