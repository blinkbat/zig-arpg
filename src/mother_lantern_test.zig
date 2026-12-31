const std = @import("std");
const map_format = @import("map_format.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const ailments = @import("ailments.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const fixture = @import("game_fixture.zig");
const foe_ai = @import("foe_ai.zig");
const foe_model = @import("foe.zig");
const game = @import("game.zig");
const hero_action = @import("hero_action.zig");
const lantern = @import("mother_lantern.zig");
const lantern_ai = @import("mother_lantern_ai.zig");
const progression = @import("progression.zig");
const time = @import("sim_time.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const hazard_model = @import("lantern_hazards.zig");

const V = rl.Vector3;
const v = V.init;
const Foe = foe_model.Foe;
const Game = game.Game;
const Lantern = foe_model.Lantern;
const Move = lantern.Move;
const tick = time.tick;
const ticksOf = time.ticksOf;
const directions = fixture.compass_points;
const angleOf = fixture.compassAngle;

const pit =
    \\version: 5
    \\floor: 36 36
    \\start: 0 8
    \\at: mother_lantern 0 0
;

const Pit = struct {
    map: world.World,
    area: *arena.Arena,
    g: Game,

    fn open(p: *Pit, text: []const u8) !void {
        p.map = try map_format.parse(text);
        p.area = try fixture.loadedArena(&p.map);
        p.g = Game.fresh(p.area);
    }

    fn close(p: *Pit) void {
        p.g.deinit();
        p.area.destroy();
        p.map.deinit();
    }

    fn boss(p: *Pit) *Foe {
        return for (p.g.foes) |*f| {
            if (f.kind == .mother_lantern and f.hp != 0) break f;
        } else unreachable;
    }

    fn at(p: *Pit, angle: f32, distance: f32) V {
        return calc.offsetXZ(p.boss().pos, calc.heading(angle, 0), distance);
    }

    fn face(p: *Pit, hero: V) void {
        p.glance(hero);
        p.boss().lantern_motion.?.rooted = p.boss().face;
    }

    fn glance(p: *Pit, hero: V) void {
        const f = p.boss();
        p.g.pos = hero;
        p.g.face = calc.dirXZ(hero, f.pos);
        f.face = calc.dirXZ(f.pos, hero);
        f.state = .chase;
        f.wait(Move, .flash).* = 100;
    }

    fn begin(p: *Pit, move: Move) void {
        const f = p.boss();
        const m = &f.lantern_motion.?;
        m.second = false;
        m.claw = 1;
        m.mark = p.g.pos;
        f.windUpMove(Move, move);
        m.follow(f);
    }

    fn attack(p: *Pit, move: Move) void {
        p.begin(move);
        const f = p.boss();
        for (0..ticksOf(f.attack().tell) + 1) |_| {
            if (f.state != .windup) break;
            p.g.advanceFoe(f, p.area);
        }
        if (f.state == .recover) p.g.advanceFoe(f, p.area);
    }

    fn open_lantern(p: *Pit, move: Move) void {
        p.attack(move);
        const f = p.boss();
        const middle: f32 = if (move == .flash) 0.5 else 0.3;
        while (f.recoverProgress() < middle) p.g.advanceFoe(f, p.area);
    }
};

test "Lantern spit leaves the fitted mouth at every neck length" {
    const Recipe = @import("generation.zig").MotherLantern;
    for (std.enums.values(@FieldType(Recipe, "neck"))) |neck| {
        var p: Pit = undefined;
        try p.open(pit);
        defer p.close();
        const recipe = Recipe{ .neck = neck, .head = .heavy };
        try p.area.loadWithRecipes(&p.map, .{ .mother_lantern = recipe });
        p.face(v(3, 0, 6));
        p.attack(.spit);
        try std.testing.expectEqual(@as(usize, 1), p.g.hazards.gobs.len);
        var pose = p.boss().lanternPose();
        pose.look.recipe = recipe;
        const glow = pose.glows()[lantern.glow_count - 1];
        try std.testing.expect(glow.at.distance(p.g.hazards.gobs.constSlice()[0].from) < 0.001);
    }
}

test "an awake Lantern cannot attack through a fog door" {
    var p: Pit = undefined;
    try p.open(pit ++ "\nat: fog_door 0 3 w=1.7 top=2.4\n");
    defer p.close();
    p.face(v(0, 0, 4.24));
    const hp = p.g.traveler.hp;
    p.g.advanceFoe(p.boss(), p.area);
    try std.testing.expect(p.boss().state == .chase);
    p.attack(.stab);
    try std.testing.expectEqual(hp, p.g.traveler.hp);
    p.attack(.spit);
    try std.testing.expectEqual(@as(usize, 0), p.g.hazards.gobs.len);
    p.attack(.threads);
    try std.testing.expectEqual(@as(usize, 0), p.g.hazards.threads.len);
    p.face(v(0, 0, 2.5));
    p.attack(.threads);
    try std.testing.expect(p.g.hazards.threads.len > 0);
    for (p.g.hazards.threads.constSlice()) |thread| try std.testing.expect(!combat.acrossMist(p.boss().pos, thread.pos, p.area));
}

test "movement contacts preserve the order and shape of every solid part" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    for ([_]Move{ .snap, .sweep, .stab, .flash }) |move| {
        p.open_lantern(move);
        for ([_]foe_model.Contacts.Mode{ .solid, .hard }) |mode| {
            var all = f.contacts();
            var blockers = f.contactsFor(mode);
            while (all.next()) |body| {
                if (!body.solid or (mode == .hard and body.loose())) continue;
                try std.testing.expectEqualDeep(body, blockers.next().?);
            }
            try std.testing.expect(blockers.next() == null);
        }
    }
}

test "only the hole stays solid when she lifts her tail" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    var hard = f.contactsFor(.hard);
    const hole = hard.next().?;
    try std.testing.expectEqual(f.pos, hole.pos);
    try std.testing.expectEqual(lantern.hole_radius, hole.radius);
    try std.testing.expect(hard.next() == null);
    for ([_]bool{ false, true }) |slipping| for ([_]bool{ false, true }) |rolling| for (0..directions) |i| {
        p.g.traveler.passives = .{};
        if (slipping) p.g.traveler.passives.owned = std.math.maxInt(u128);
        p.g.pos = p.at(angleOf(i), 5);
        f.state = .stagger;
        f.timer = 100;
        const inward = calc.dirXZ(p.g.pos, f.pos);
        for (0..ticksOf(2.5)) |k| {
            const moving = p.g.bodyRadius();
            p.g.update(.{ .move = inward, .roll = rolling and k % 40 == 0 }, p.area);
            p.g.traveler.stamina = hero_action.max_stamina;
            const slack = 0.02;
            const girth = @min(moving, p.g.bodyRadius());
            if (calc.distXZ(p.g.pos, f.pos) <= lantern.hole_radius + girth - slack) {
                std.debug.print("{d:.3} from her center, slipping {} rolling {} direction {d} tick {d}\n", .{ calc.distXZ(p.g.pos, f.pos), slipping, rolling, i, k });
                return error.InsideHole;
            }
        }
        try std.testing.expect(f.pos.x == 0 and f.pos.z == 0);
    };
}

test "each attack hits a hero standing in its reach and misses one just past it" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    for ([_]Move{ .snap, .sweep }) |move| for (0..directions) |i| {
        const reach = Lantern.blows.get(move).reach;
        for ([_]f32{ lantern.hole_radius + arena.actor_radius + 0.1, 0.9 * Lantern.blows.get(move).trigger, reach + arena.actor_radius + 0.3 }, 0..) |distance, k| {
            p.g.traveler.hp = hero_action.max_hp;
            p.g.feel.flash = 0;
            p.face(p.at(angleOf(i), distance));
            p.attack(move);
            const hit = p.g.traveler.hp < hero_action.max_hp;
            if (hit != (k < 2)) {
                std.debug.print("{s} from {d} at {d:.2} hit {}\n", .{ @tagName(move), i, distance, hit });
                return error.WrongReach;
            }
        }
    };
}

test "Mother Lantern's claw misses a hero above its entire path" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const target = p.at(0, 2.6);
    const hp = p.g.traveler.hp;
    p.face(target.add(v(0, 5, 0)));
    p.attack(.snap);
    try std.testing.expectEqual(hp, p.g.traveler.hp);
    p.face(target);
    p.attack(.snap);
    try std.testing.expect(p.g.traveler.hp < hp);
}

test "the extended sweep reaches the hero with either claw beyond the old limit" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const sweep = Lantern.blows.get(.sweep);
    for ([_]f32{ -1, 1 }) |side| {
        p.face(p.at(0, sweep.reach));
        p.g.traveler.hp = hero_action.max_hp;
        p.g.feel.flash = 0;
        p.begin(.sweep);
        const m = &f.lantern_motion.?;
        m.claw = side;
        var farthest: f32 = 0;
        while (f.state == .windup) {
            p.g.advanceFoe(f, p.area);
            const tip = m.rig.claw(m.clawIndex(), 1);
            if (@abs(tip.x) < 0.5) farthest = @max(farthest, tip.z);
        }
        try std.testing.expect(farthest > sweep.reach - 0.1);
        try std.testing.expectEqual(sweep.damage, hero_action.max_hp - p.g.traveler.hp);
    }
}

test "staying in snap range favors quick repeats until the hero backs away" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const m = &f.lantern_motion.?;
    p.face(p.at(0, 2.1));
    f.wait(Move, .brood).* = 100;
    m.pause = 3;
    for (0..ticksOf(2.2)) |_| p.g.advanceFoe(f, p.area);
    m.pause = 0;
    var quick: usize = 0;
    for (0..100) |_| {
        f.state = .chase;
        m.last = .snap;
        p.g.advanceFoe(f, p.area);
        try std.testing.expect(f.state == .windup);
        if (f.lanternMove() == .snap or f.lanternMove() == .jab) quick += 1;
    }
    try std.testing.expect(quick > 60 and quick < 90);
    p.g.pos = p.at(0, 4);
    p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(@as(f32, 0), m.close_time);
    p.face(p.at(0, 2.1));
    m.last = .snap;
    p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(Move.sweep, f.lanternMove());
}

test "a stab lands on its mark and misses a hero who walks off once the aim locks" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    for ([_]bool{ false, true }) |leaving| {
        p.g.traveler.hp = hero_action.max_hp;
        p.g.feel.flash = 0;
        p.face(p.at(0, 3.4));
        p.begin(.stab);
        var locked: ?V = null;
        while (f.state == .windup) {
            p.g.advanceFoe(f, p.area);
            if (f.attackProgress() < lantern.stab_lock) continue;
            if (locked == null) locked = f.lantern_motion.?.mark;
            try std.testing.expectEqual(locked.?, f.lantern_motion.?.mark);
            if (leaving) p.g.pos.x += @import("hero_motion.zig").walk_speed * tick;
        }
        try std.testing.expectEqual(leaving, p.g.traveler.hp == hero_action.max_hp);
        try std.testing.expect(f.state == .recover);
    }
}

test "her snap can be parried, her sweep blocked and her stab neither" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    for ([_]Move{ .snap, .sweep, .stab }) |move| {
        p.face(p.at(0, 2.6));
        p.g.traveler.hp = hero_action.max_hp;
        p.g.traveler.stamina = hero_action.max_stamina;
        p.g.feel.flash = 0;
        p.g.guard = true;
        p.attack(move);
        try std.testing.expectEqual(move != .stab, p.g.traveler.hp == hero_action.max_hp);
        p.g.guard = false;
        p.face(p.g.pos);
        p.begin(move);
        p.g.traveler.hp = hero_action.max_hp;
        p.g.feel.flash = 0;
        while (f.state == .windup) {
            fixture.holdParry(&p.g);
            p.g.advanceFoe(f, p.area);
        }
        try std.testing.expectEqual(move != .stab, f.state.disrupted());
        p.g.current = .{};
    }
}

test "both quick jabs land on a hero who stands still for less than one full snap each, and a parry stops the second" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const damage = Lantern.blows.get(.jab).damage;
    try std.testing.expect(damage < Lantern.blows.get(.snap).damage);
    p.face(p.at(0, 2.4));
    p.begin(.jab);
    const claw = f.lantern_motion.?.claw;
    var hits: usize = 0;
    var hp = p.g.traveler.hp;
    while (f.state == .windup) {
        p.g.update(.{}, p.area);
        hits += @intFromBool(p.g.traveler.hp < hp);
        hp = p.g.traveler.hp;
    }
    try std.testing.expectEqual(@as(usize, 2), hits);
    try std.testing.expectEqual(-claw, f.lantern_motion.?.claw);
    p.face(p.at(0, 2.4));
    p.begin(.jab);
    while (f.state == .windup and !f.lantern_motion.?.second) p.g.advanceFoe(f, p.area);
    try std.testing.expect(f.state == .windup and f.lantern_motion.?.second);
    p.g.feel.flash = 0;
    while (f.state == .windup) {
        fixture.holdParry(&p.g);
        p.g.advanceFoe(f, p.area);
    }
    try std.testing.expect(f.state.disrupted());
}

test "the flash wounds only a hero it lights" {
    var p: Pit = undefined;
    try p.open(pit ++ "\nat: boulder 0 5 0 1.2");
    defer p.close();
    for ([_]V{ v(5, 0, 0), v(0, 0, 7) }, [_]bool{ true, false }) |hero, lit| {
        p.g.traveler.hp = hero_action.max_hp;
        p.face(hero);
        p.attack(.flash);
        try std.testing.expectEqual(@as(u16, if (lit) Lantern.blows.get(.flash).damage else 0), hero_action.max_hp - p.g.traveler.hp);
    }
}

test "a blinded hero at her rim loses sight of her" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    for (0..directions) |i| {
        p.face(p.at(angleOf(i), lantern.hole_radius + arena.actor_radius + 0.1));
        p.attack(.flash);
        try std.testing.expect(p.g.traveler.ailments.blinded.active());
        for (0..ticksOf(0.6)) |_| p.g.update(.{}, p.area);
        @import("driver.zig").prime(&p.g, vision.noon, p.area);
        try std.testing.expect(!p.g.vision.canSee(p.g.pos, f.pos, p.area));
        const near = p.g.nearestPart(f);
        try std.testing.expect(!p.g.vision.canSee(p.g.pos, near, p.area));
        const step = @import("terrain.zig").step;
        f.pos.y += step;
        p.g.pos.y += step;
        try std.testing.expectApproxEqAbs(@as(f32, 0), calc.distXZ(near, p.g.nearestPart(f)), 0.0001);
        f.pos.y -= step;
        p.g.pos.y -= step;
        p.g.traveler.ailments = .{};
        p.g.traveler.hp = hero_action.max_hp;
        p.g.current = .{};
    }
}

test "every tell leaves time to react after its weapon flares" {
    for (std.enums.values(Move)) |move| {
        if (!move.armed()) continue;
        const tell = Lantern.blows.get(move).tell;
        try std.testing.expect(lantern.fastFrom(move) * tell >= fixture.min_tell);
        const flare = flare: {
            for (0..1000) |i| {
                const t = @as(f32, @floatFromInt(i)) / 1000;
                const edges = lantern.posed(.{ .beat = .{ .windup = .{ .move = move, .t = t } } }, lantern.rest(.{})).edges;
                if (@max(edges.x, edges.y, edges.z) > 0.9) break :flare t;
            }
            unreachable;
        };
        try std.testing.expect((1 - flare) * tell >= fixture.min_flare_lead);
        if (move == .jab) {
            var f = Foe.spawn(.mother_lantern, v(0, 0, 0));
            f.lantern_motion = .init(&f);
            f.windUpMove(Move, .jab);
            try std.testing.expect(lantern_ai.follows(&f, v(0, 0, 2)));
            const second = f.attack().tell;
            try std.testing.expect(lantern.fastFrom(move) * second >= fixture.min_tell);
            try std.testing.expect((1 - lantern.timings.get(move).commit.?) * second >= fixture.min_flare_lead);
            try std.testing.expect(flare < lantern.fastFrom(move));
        }
    }
}

test "bulb bonuses stack with stun damage" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const Case = struct { move: ?Move = null, scale: f32, stunned: bool = false };
    const stuck = foe_model.Lantern.stuck_damage;
    const soft = foe_model.Lantern.soft_damage;
    for ([_]Case{ .{ .scale = 1 }, .{ .move = .stab, .scale = stuck }, .{ .move = .flash, .scale = soft }, .{ .stunned = true, .scale = stuck } }) |case| {
        f.hp = f.max_hp;
        p.face(p.at(0, 3.4));
        f.state = .idle;
        f.lantern_motion.?.follow(f);
        if (case.move) |move| p.open_lantern(move);
        if (case.stunned) f.state = .stunned;
        try std.testing.expectEqual(case.scale, f.weakness());
        var bodies = f.contacts();
        const bulb = while (bodies.next()) |body| {
            if (body.part == .weak) break body;
        } else unreachable;
        const before = f.hp;
        p.g.landWeaponHit(0, hero_action.light_strike.hit, 4, bulb, v(0, 0, 1), .hit, p.area);
        const bonus = if (case.stunned) foe_model.stun_damage else 1;
        try std.testing.expectEqual(@as(u16, @intFromFloat(4 * case.scale)) * bonus, before - f.hp);
    }

    for (0..directions) |i| {
        const from = p.at(angleOf(i), 4).add(v(0, combat.torso_y, 0));
        const contact = @import("projectile.zig").foeContact(from, f.pos.add(v(0, combat.torso_y, 0)), f, p.area);
        try std.testing.expect(contact != null);
    }
}

test "Mother Lantern keeps the selected lock point as the tail rises and falls" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    p.face(p.at(0, 5));
    const f = p.boss();
    p.begin(.stab);
    p.g.update(.{ .toggle_lock = true }, p.area);
    try std.testing.expect(p.g.lockedFoe() == 0 and !p.g.target_tail);
    while (f.attackProgress() < lantern.stab_lock) p.g.update(.{}, p.area);
    p.g.update(.{ .switch_part = true }, p.area);
    try std.testing.expect(p.g.target_tail and f.aimPoint(true).y > f.pos.y + 5);
    var bodies = f.contacts();
    while (bodies.next()) |body| {
        if (body.part == .weak) try std.testing.expect(!body.withinBodyAt(p.g.pos.y));
    }
    while (f.state == .windup) p.g.update(.{}, p.area);
    try std.testing.expect(p.g.lockedFoe() == 0 and p.g.target_tail and f.weakness() > 1);
    p.g.hazards.root = 1;
    p.g.update(.{ .switch_part = true }, p.area);
    try std.testing.expect(!p.g.target_tail and f.weakness() > 1);
    while (f.state == .recover) p.g.update(.{}, p.area);
    try std.testing.expect(p.g.lockedFoe() == 0 and !p.g.target_tail);
}

test "ground gas reaches the fallen lantern but passes under the raised tail" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    p.face(p.at(0, 5));
    p.begin(.stab);
    const f = p.boss();
    const hp = f.hp;
    const GasCloud = ailments.GasCloud;
    for ([_]bool{ false, true }) |fallen| {
        for (0..ticksOf(f.attack().tell) + 1) |_| {
            if (f.state != .windup or (!fallen and f.attackProgress() >= lantern.stab_lock)) break;
            p.g.update(.{}, p.area);
        } else return error.StabStalled;
        try std.testing.expectEqual(if (fallen) foe_model.FoeState.recover else .windup, f.state);
        const bulb = f.aimPoint(true);
        p.g.gas[0] = .{ .pos = v(bulb.x - 1, f.pos.y, bulb.z), .remaining = GasCloud.lifetime - GasCloud.interval + 1 };
        try std.testing.expect(!p.g.gas[0].covers(f.pos, p.area));
        p.g.update(.{}, p.area);
        p.g.gas[0] = .{};
        try std.testing.expectEqual(if (fallen) hp - GasCloud.foe_damage else hp, f.hp);
    }
}

test "a sword reaches the soft bulbs, the stuck bulbs and the stunned ones" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    for ([_]?Move{ .flash, .stab, null }) |opening| {
        p.face(p.at(0, 3.4));
        if (opening) |move| {
            p.open_lantern(move);
        } else {
            f.state = .stunned;
            f.stun = f.stunThreshold();
            for (0..ticksOf(0.4)) |_| f.lantern_motion.?.follow(f);
        }
        try std.testing.expect(f.weakness() > 1);
        var reachable = false;
        var bodies = f.contacts();
        while (bodies.next()) |body| {
            if (body.part != .weak) continue;
            if (body.withinBodyAt(p.g.pos.y)) reachable = true;
        }
        try std.testing.expect(reachable);
        try std.testing.expect(calc.distXZ(f.aimPoint(true), f.pos) > lantern.hole_radius);
    }
}

test "a rock always saves the hero from the flash and open ground never does" {
    for (0..directions) |i| for ([_]bool{ false, true }) |covered| {
        var text = std.BoundedArray(u8, 256){};
        try text.appendSlice(pit);
        const angle = angleOf(i) + 0.2;
        if (covered) try text.writer().print("\nat: boulder {d:.2} {d:.2} 30 1.2", .{ 5 * @sin(angle), 5 * @cos(angle) });
        var p: Pit = undefined;
        try p.open(text.constSlice());
        defer p.close();
        p.face(p.at(angle, 7.4));
        p.attack(.flash);
        try std.testing.expectEqual(!covered, p.g.traveler.ailments.blinded.active());
        try std.testing.expect(p.g.feel.dazzle > 0);
        try std.testing.expect(p.boss().state == .recover);
    };
}

test "one flash fills the Blinded bar through every resistance and stuns only up close" {
    const resist = @as(f32, @floatFromInt(progression.maximum_bonuses.modifiers.get(.status_resist)));
    try std.testing.expect(ailments.flash_dose * (1 - resist / 100) >= 1);
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    for ([_]f32{ game.flash_stun_range - 0.5, game.flash_stun_range + 1 }, [_]bool{ true, false }) |distance, stunned| {
        p.g.traveler.ailments = .{};
        p.g.current = .{};
        p.face(p.at(0, distance));
        p.attack(.flash);
        try std.testing.expectEqual(stunned, p.g.current.action == .stagger);
    }
}

test "Blinded cuts sight to arm's length even beside a fire, then lifts" {
    var sight = vision.Vision{};
    defer sight.deinit();
    sight.blindness = 1;
    sight.setPhase(vision.noon, null);
    try std.testing.expectApproxEqAbs(vision.blind_radius, sight.reach, 1e-4);
    sight.blindness = 0;
    sight.setPhase(vision.midnight, null);
    try std.testing.expectEqual(vision.lantern_radius, sight.reach);
    var state = ailments.AilmentState{};
    state.blinded.start(ailments.blindness);
    try std.testing.expectEqual(@as(f32, 1), state.sightLoss());
    for (0..ticksOf(ailments.blindness.duration - ailments.blindness_lift)) |_| _ = state.blinded.advance();
    try std.testing.expectApproxEqAbs(@as(f32, 1), state.sightLoss(), 0.01);
    for (0..ticksOf(ailments.blindness_lift / 2)) |_| _ = state.blinded.advance();
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), state.sightLoss(), 0.02);
    for (0..ticksOf(ailments.blindness_lift / 2) + 2) |_| _ = state.blinded.advance();
    try std.testing.expectEqual(@as(f32, 0), state.sightLoss());

    var map = try map_format.parse("version: 5\nfloor: 36 36\nstart: 0 0\nat: brazier 5 1");
    defer map.deinit();
    const area = try fixture.loadedArena(&map);
    defer area.destroy();
    sight.setPhase(vision.midnight, null);
    try std.testing.expect(sight.visibility(calc.zero, v(5, 0, -0.5), area) > 0);
    sight.blindness = 1;
    sight.setPhase(vision.midnight, null);
    try std.testing.expectEqual(@as(f32, 0), sight.visibility(calc.zero, v(5, 0, -0.5), area));
}

test "the soft lantern avoids arena rocks and the hero" {
    var p: Pit = undefined;
    try p.open(pit ++ "\nat: boulder 3 1 30 1.1");
    defer p.close();
    const f = p.boss();
    var landed: usize = 0;
    for (0..4 * directions) |i| {
        p.glance(p.at(angleOf(i) / 4, 2.6));
        p.attack(.flash);
        const m = &f.lantern_motion.?;
        const clear = lantern_ai.clearLanding(f, m, m.lay, p.g.pos, p.area);
        for (lantern_ai.lay_spread) |angle| for ([_]f32{ angle, -angle }) |lay| {
            try std.testing.expect(clear or !lantern_ai.clearLanding(f, m, lay, p.g.pos, p.area));
        };
        landed += @intFromBool(clear);
    }
    try std.testing.expect(landed > 0);
}

test "Mother Lantern turns to face the far side of her hole without moving it" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const m = &f.lantern_motion.?;
    const rooted = m.rooted;
    const start = f.pos;
    p.glance(calc.offsetXZ(start, rooted, 5));
    m.pause = 10;
    p.g.pos = calc.offsetXZ(start, rooted, -5);
    for (0..ticksOf(3)) |_| p.g.advanceFoe(f, p.area);
    try std.testing.expect(calc.dotXZ(rooted, f.face) < -0.99);
    try std.testing.expectEqual(start, f.pos);
    m.rest(f);
    p.g.pos = p.at(0, lantern_ai.wake_range + 1);
    for (0..ticksOf(10)) |_| p.g.advanceFoe(f, p.area);
    try std.testing.expectApproxEqAbs(@as(f32, 0), lantern.turnOf(f.face, rooted), 1e-3);
}

test "she wakes by sight or pain, gives up past her leash and is whole again" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    p.g.pos = p.at(0, lantern_ai.wake_range + 0.5);
    p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(foe_model.FoeState.idle, f.state);
    f.wound(40);
    p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(foe_model.FoeState.chase, f.state);
    try std.testing.expectEqual(lantern_ai.first_flash, f.wait(Move, .flash).*);
    p.g.pos = p.at(0, foe_ai.leash_radius - 1);
    for (0..ticksOf(4)) |_| p.g.advanceFoe(f, p.area);
    try std.testing.expect(f.state != .idle);
    p.g.pos = p.at(0, foe_ai.leash_radius + 0.5);
    for (0..ticksOf(foe_ai.leash_grace + 8)) |_| p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(foe_model.FoeState.idle, f.state);
    try std.testing.expectEqual(f.max_hp, f.hp);
    p.g.pos = p.at(0, lantern_ai.wake_range - 0.5);
    p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(foe_model.FoeState.chase, f.state);
}

test "a stagger or stun out of rest still holds back her first flash and brood" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    p.g.pos = p.at(0, lantern_ai.wake_range + 0.5);
    f.staggerFromHit(f.max_hp / 2);
    try std.testing.expectEqual(foe_model.FoeState.stagger, f.state);
    for (0..ticksOf(4)) |_| {
        if (f.state == .chase) break;
        p.g.advanceFoe(f, p.area);
    }
    try std.testing.expectEqual(foe_model.FoeState.chase, f.state);
    try std.testing.expect(f.wait(Move, .flash).* > lantern_ai.first_flash - 4);
    try std.testing.expect(f.wait(Move, .brood).* > 0);

    f.lantern_motion.?.rest(f);
    f.daze(f.stunThreshold());
    try std.testing.expectEqual(foe_model.FoeState.stunned, f.state);
    for (0..ticksOf(20)) |_| {
        if (f.state == .chase) break;
        p.g.advanceFoe(f, p.area);
    }
    try std.testing.expectEqual(foe_model.FoeState.chase, f.state);
    try std.testing.expect(f.wait(Move, .flash).* > 0);
}

test "a wound from beyond her leash wakes her and lasts until the grace runs out" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    p.g.pos = p.at(0, foe_ai.leash_radius + 4);
    p.g.advanceFoe(f, p.area);
    f.wound(40);
    const wounded = f.hp;
    p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(foe_model.FoeState.chase, f.state);
    try std.testing.expectEqual(wounded, f.hp);
    for (0..2) |_| f.weapon_ailments.apply(.poison, &f.indicators);
    try std.testing.expect(f.weapon_ailments.poison.active());
    for (0..ticksOf(foe_ai.leash_grace + 0.5)) |_| @import("game_foes.zig").advanceFoes(&p.g, p.area);
    try std.testing.expectEqual(foe_model.FoeState.idle, f.state);
    try std.testing.expectEqual(f.max_hp, f.hp);
    try std.testing.expect(!f.weapon_ailments.poison.active() and !f.indicators.active());
}

test "Mother Lantern takes eight heavy blows to stun and one more after each recovery" {
    var boss = Foe.spawn(.mother_lantern, calc.zero);
    const heavy = hero_action.heavy_strike;
    for (8..11) |hits| {
        for (0..hits) |i| {
            for (0..ticksOf(heavy.time)) |_| boss.settleStun();
            boss.daze(heavy.hit.stun);
            try std.testing.expectEqual(i + 1 == hits, boss.state == .stunned);
        }
        for (0..ticksOf(foe_model.stun_time) + 1) |_| boss.settleStun();
        try std.testing.expect(boss.state != .stunned);
    }
}

test "Mother Lantern keeps most of a half-filled stun bar through a short retreat" {
    var boss = Foe.spawn(.mother_lantern, calc.zero);
    boss.daze(boss.stunThreshold() / 2);
    for (0..ticksOf(foe_model.pressure_time) - 1) |_| boss.settleStun();
    try std.testing.expectEqual(0.5, boss.stunLevel());
    for (0..ticksOf(2)) |_| boss.settleStun();
    try std.testing.expectApproxEqAbs(0.5 - 2 * boss.tune().stun_drain, boss.stunLevel(), 0.003);
}

test "a stun that stops the flash makes her wait before charging it again" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    p.face(p.at(0, 5));
    f.wait(Move, .flash).* = 0;
    p.begin(.flash);
    p.g.advanceFoe(f, p.area);
    f.state = .stunned;
    f.stun = f.stunThreshold();
    p.g.advanceFoe(f, p.area);
    try std.testing.expect(f.wait(Move, .flash).* >= foe_model.interrupted_wait * f.lantern_motion.?.blow(.flash).cooldown - tick);
}

test "her pose stays continuous and inside projectile bounds through every move" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const m = &f.lantern_motion.?;
    const swing = (1 - lantern.sweep_start) * Lantern.blows.get(.sweep).tell;
    const fastest = 1.5 * 2 * lantern.sweep_arc * lantern.sweep_reach * tick / swing;
    for ([_]bool{ false, true }) |fury| for (std.enums.values(Move)) |move| {
        m.fury = fury;
        p.face(p.at(0.3, 3));
        for (0..ticksOf(0.5)) |_| m.follow(f);
        p.begin(move);
        var before = m.rig;
        while (f.state != .chase) {
            p.g.advanceFoe(f, p.area);
            const reach = m.rig.contactReach();
            var contacts = f.contacts();
            while (contacts.next()) |body| {
                try std.testing.expect(calc.distXZ(f.pos, body.pos) + body.radius <= reach);
                const edge = calc.offsetXZ(body.pos, calc.dirXZ(f.pos, body.pos), body.radius + 1);
                try std.testing.expect(f.contactsNear(edge, edge, 1));
            }
            const distant = f.pos.add(v(30, 0, 30));
            try std.testing.expect(!f.contactsNear(distant, distant, 4));
            for (before.claws ++ before.tail ++ [_]V{ before.head, before.thorax }, m.rig.claws ++ m.rig.tail ++ [_]V{ m.rig.head, m.rig.thorax }) |a, b| {
                const step = rl.math.vector3Distance(a, b);
                if (step > fastest) {
                    std.debug.print("{s} jumped {d:.2} in {s}\n", .{ @tagName(move), step, @tagName(f.state) });
                    return error.PoseJumped;
                }
            }
            before = m.rig;
        }
    };
}

test "a hit's jolt fades through the start of her next move instead of doubling" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const m = &f.lantern_motion.?;
    f.state = .chase;
    for (0..ticksOf(1)) |_| m.follow(f);
    m.flinch(true);
    m.follow(f);
    const glow = m.rig.glow;
    const feeler = m.rig.feelers[0];
    p.begin(.jab);
    m.follow(f);
    try std.testing.expect(m.rig.glow <= glow);
    try std.testing.expect(rl.math.vector3Distance(feeler, m.rig.feelers[0]) < 0.2);
}

fn brood(g: *const Game) usize {
    var count: usize = 0;
    for (g.foes) |*f| count += @intFromBool(f.kind == .larva and f.hp != 0);
    return count;
}

fn firstLarva(g: *const Game) usize {
    return for (g.foes, 0..) |*f, i| {
        if (f.kind == .larva and f.hp != 0) break i;
    } else unreachable;
}

test "she spits only at a hero in view, and a rock takes the gob" {
    for ([_]bool{ false, true }) |covered| {
        var p: Pit = undefined;
        try p.open(if (covered) pit ++ "\nat: boulder 0 5 30 1.4" else pit);
        defer p.close();
        const f = p.boss();
        p.face(p.at(0, 7));
        f.wait(Move, .brood).* = 100;
        var spat = false;
        for (0..ticksOf(3)) |_| {
            p.g.advanceFoe(f, p.area);
            spat = spat or p.g.hazards.gobs.len != 0;
        }
        try std.testing.expectEqual(!covered, spat);
        p.g.hazards = .{};
        p.g.hazards.spit(f.lanternPose().mouth(), p.g.pos, 1, .{});
        p.g.traveler.hp = hero_action.max_hp;
        for (0..ticksOf(1.2)) |_| p.g.update(.{}, p.area);
        try std.testing.expectEqual(covered, p.g.traveler.hp == hero_action.max_hp);
        try std.testing.expectEqual(@as(usize, 1), p.g.hazards.puddles.len);
        const landed = calc.distXZ(p.g.hazards.puddles.get(0).pos, f.pos);
        try std.testing.expect(if (covered) landed < 5 else landed > 5.4);
    }
}

test "after her flash lands there is an opening before the brood, which a stun does not cancel" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    p.face(p.at(0, 6));
    p.begin(.flash);
    while (f.state == .windup) p.g.advanceFoe(f, p.area);
    for (0..ticksOf(f.attack().recover * lantern.soft_start) + 1) |_| p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(@as(usize, 0), brood(&p.g));
    f.state = .stunned;
    f.stun = f.stunThreshold();
    for (0..ticksOf(lantern.brood_delay) - 1) |_| p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(@as(usize, 0), brood(&p.g));
    p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(@as(usize, f.lantern_motion.?.wave().flash), brood(&p.g));
}

test "Mother Lantern can chain flashes at range until the hero closes in" {
    for ([_]bool{ false, true }) |fury| {
        var p: Pit = undefined;
        try p.open(pit);
        defer p.close();
        const f = p.boss();
        const m = &f.lantern_motion.?;
        m.fury = fury;
        p.face(p.at(0, lantern_ai.wake_range + 0.1));
        p.attack(.flash);
        for ([_]bool{ false, true }) |close| {
            while (f.state == .recover) p.g.advanceFoe(f, p.area);
            try std.testing.expectApproxEqAbs(m.blow(.flash).cooldown - m.blow(.flash).recover, f.wait(Move, .flash).*, 2 * tick);
            if (close) p.g.pos = p.at(0, lantern_ai.wake_range);
            for (0..ticksOf(m.pause) + 1) |_| {
                p.g.advanceFoe(f, p.area);
                if (f.state == .windup) break;
            }
            try std.testing.expectEqual(foe_model.FoeState.windup, f.state);
            try std.testing.expectEqual(!close, f.lanternMove() == .flash);
            if (close) {
                p.g.pos = p.at(0, lantern_ai.wake_range + 0.1);
                while (f.wait(Move, .flash).* > tick) {
                    p.g.advanceFoe(f, p.area);
                    try std.testing.expect(f.state != .windup or f.lanternMove() != .flash);
                }
                break;
            }
            try std.testing.expectEqual(m.blow(.flash).tell, f.timer);
            while (f.state == .windup) p.g.advanceFoe(f, p.area);
            try std.testing.expectEqual(lantern.flash_recover, f.timer);
        }
    }
}

test "between flashes she has time to call her brood, and threads never crowd it out" {
    for ([_]bool{ false, true }) |fury| {
        var p: Pit = undefined;
        try p.open(pit);
        defer p.close();
        const f = p.boss();
        const m = &f.lantern_motion.?;
        m.fury = fury;
        const flash = m.blow(.flash);
        for ([_]Move{ .brood, .threads }) |move| {
            const blow = m.blow(move);
            try std.testing.expect(flash.cooldown - flash.recover > blow.tell + blow.recover);
        }
        p.face(p.at(0, 7));
        var picked = std.EnumSet(Move){};
        for (0..4) |_| {
            f.state = .chase;
            m.pause = 0;
            f.recharge = @splat(0);
            f.wait(Move, .flash).* = flash.cooldown - flash.recover;
            p.g.advanceFoe(f, p.area);
            try std.testing.expect(f.state == .windup);
            picked.insert(f.lanternMove());
        }
        try std.testing.expect(picked.contains(.brood));
        try std.testing.expectEqual(fury, picked.contains(.threads));
    }
}

test "Mother Lantern favors spit over brood even up close when silk holds, respecting cover and cooldown" {
    for ([_]bool{ false, true }) |covered| for ([_]bool{ false, true }) |cooling| {
        var p: Pit = undefined;
        try p.open(if (covered) pit ++ "\nat: boulder 0 5 30 1.4" else pit);
        defer p.close();
        p.face(p.at(0, if (covered) 7 else 3.5));
        const f = p.boss();
        p.g.hazards.root = 1;
        f.lantern_motion.?.last = .spit;
        if (cooling) f.wait(Move, .spit).* = 1;
        p.g.advanceFoe(f, p.area);
        try std.testing.expectEqual(if (covered or cooling) Move.brood else Move.spit, f.lanternMove());
    };
}

test "she normally spits beyond her claws in either phase" {
    for ([_]bool{ false, true }) |fury| for ([_]f32{ 3.5, 8, 16 }) |distance| {
        var p: Pit = undefined;
        try p.open(pit);
        defer p.close();
        const f = p.boss();
        p.face(p.at(0, distance));
        f.lantern_motion.?.fury = fury;
        for ([_]Move{ .flash, .brood, .threads }) |move| f.wait(Move, move).* = 100;
        var spat = false;
        for (0..ticksOf(6)) |_| {
            p.g.advanceFoe(f, p.area);
            spat = spat or p.g.hazards.gobs.len != 0;
        }
        try std.testing.expectEqual(distance > 5, spat);
    };
}

test "a wave climbs out harmless, never passes its cap, and grows once she is furious" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const m = &f.lantern_motion.?;
    for ([_]bool{ false, true }) |fury| {
        m.fury = fury;
        const wave = m.wave();
        for (p.g.foes) |*other| if (other.kind == .larva) {
            other.* = .spawn(.larva, calc.zero);
            other.hp = 0;
        };
        p.face(p.at(0, 6));
        p.attack(.brood);
        try std.testing.expectEqual(@as(usize, wave.call), brood(&p.g));
        for (p.g.foes) |*larva| {
            if (larva.kind != .larva or larva.hp == 0) continue;
            try std.testing.expect(larva.hatch > 0 and larva.buried());
            try std.testing.expect(larva.attack().damage > larva.tune().blows[0].damage);
            try std.testing.expect(calc.distXZ(larva.pos, f.pos) > lantern.hole_radius);
            const start = larva.pos;
            for (0..ticksOf(0.5)) |_| p.g.advanceFoe(larva, p.area);
            try std.testing.expectEqual(start, larva.pos);
        }
        for (0..4) |_| {
            p.face(p.g.pos);
            p.attack(.brood);
        }
        try std.testing.expectEqual(@as(usize, wave.call), brood(&p.g));
        p.face(p.g.pos);
        p.begin(.flash);
        while (f.state == .windup) p.g.advanceFoe(f, p.area);
        try std.testing.expectEqual(@as(usize, wave.call), brood(&p.g));
        for (0..ticksOf(f.attack().recover * lantern.soft_start) + 1) |_| p.g.advanceFoe(f, p.area);
        try std.testing.expectEqual(@as(usize, wave.call), brood(&p.g));
        for (0..ticksOf(lantern.brood_delay)) |_| p.g.advanceFoe(f, p.area);
        try std.testing.expectEqual(@as(usize, wave.cap()), brood(&p.g));
    }
}

test "Mother Lantern counts larvae arriving during brood windup before releasing the wave" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    p.face(p.at(0, 6));
    const f = p.boss();
    p.g.advanceFoe(f, p.area);
    try std.testing.expect(f.state == .windup and f.lanternMove() == .brood);
    const cap: usize = f.lantern_motion.?.wave().call;
    for (p.g.foes[1..cap]) |*other| other.* = .spawn(.larva, p.at(0, 5));
    for (0..ticksOf(Lantern.blows.get(.brood).tell) + 1) |_| p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(cap, brood(&p.g));
}

test "her brood fades in from inside the hole and pays two fragments when slain in combat" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    p.face(p.at(0, 6));
    p.attack(.brood);
    const index = firstLarva(&p.g);
    const larva = &p.g.foes[index];
    p.boss().state = .stagger;
    p.boss().timer = 100;
    var between = false;
    var shown = larva.bodyShown();
    while (larva.hatch > 0) {
        p.g.update(.{}, p.area);
        try std.testing.expect(larva.bodyShown() >= shown);
        shown = larva.bodyShown();
        between = between or (shown > 0 and shown < 1);
    }
    try std.testing.expect(between and shown == 1);
    const fragments = p.g.traveler.fragments;
    p.g.landWeaponHit(index, hero_action.light_strike.hit, 200, larva.ownBody(), v(0, 0, 1), .hit, p.area);
    try std.testing.expect(larva.hp == 0);
    try std.testing.expectEqual(fragments + foe_model.summoned_fragments, p.g.traveler.fragments);
}

test "a rooted hero cannot move or act, each press shortens the root, and it ends by itself" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    p.boss().state = .stagger;
    p.boss().timer = 100;
    const hazards = hazard_model;
    const move = v(1, 0, 0);
    const snare = struct {
        fn at(g: *Game, area: *arena.Arena) void {
            g.hazards = .{};
            g.hazards.threads.appendAssumeCapacity(.{ .pos = g.pos, .seed = 0, .age = 5 });
            g.update(.{}, area);
        }
    }.at;
    p.g.pos = p.at(0, 7);
    snare(&p.g, p.area);
    try std.testing.expect(p.g.hazards.rooted());
    const held = p.g.pos;
    var ticks: usize = 0;
    while (p.g.hazards.rooted()) : (ticks += 1) p.g.update(.{ .move = move, .run = true }, p.area);
    try std.testing.expect(calc.distXZ(held, p.g.pos) < 0.05);
    try std.testing.expectApproxEqAbs(hazards.root_time, @as(f32, @floatFromInt(ticks)) * tick, 0.05);
    for (0..ticksOf(0.3)) |_| p.g.update(.{ .move = move }, p.area);
    try std.testing.expect(calc.distXZ(held, p.g.pos) > 0.3);

    snare(&p.g, p.area);
    ticks = 0;
    while (p.g.hazards.rooted()) : (ticks += 1) {
        p.g.update(.{ .attack = ticks % 20 == 0 }, p.area);
        try std.testing.expect(p.g.current.action == .idle);
    }
    try std.testing.expect(@as(f32, @floatFromInt(ticks)) * tick < 0.5 * hazards.root_time);

    snare(&p.g, p.area);
    p.g.hazards.spit(p.g.pos.add(v(1, 2, 0)), p.g.pos, 1, .{});
    for (0..ticksOf(0.7)) |_| p.g.update(.{}, p.area);
    try std.testing.expect(!p.g.hazards.rooted());
}

test "the half health heave leads into threads even with a short flash cooldown" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    p.face(p.at(0, 5));
    f.hp = f.max_hp / 2;
    f.recharge = @splat(0);
    p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(Move.rouse, f.lanternMove());
    for (0..ticksOf(5)) |_| {
        p.g.advanceFoe(f, p.area);
        if (p.g.hazards.threads.len != 0) break;
    }
    try std.testing.expect(p.g.hazards.threads.len > 0);
    try std.testing.expect(p.g.hazards.holdsFlash());
    try std.testing.expect(f.wait(Move, .threads).* > 0);
}

test "no flash starts while threads hold the hero or are about to" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    p.face(p.at(0, 6));
    const m = &f.lantern_motion.?;
    m.fury = true;
    f.recharge = @splat(0);
    p.g.hazards.hang(p.g.pos, 3, .{ .pos = f.pos, .radius = 2 }, p.area, p.g.luck.random());
    var flashes: usize = 0;
    for (0..ticksOf(12)) |_| {
        const resting = f.state != .windup;
        p.g.update(.{}, p.area);
        p.g.traveler.hp = hero_action.max_hp;
        if (resting and f.state == .windup and f.lanternMove() == .flash) {
            flashes += 1;
            try std.testing.expect(!p.g.hazards.holdsFlash());
        }
    }
    try std.testing.expect(flashes > 0);
}

test "a roaming larva pays five fragments when slain in combat" {
    var p: Pit = undefined;
    try p.open(pit ++ "\nat: larva 3 0");
    defer p.close();
    const index = firstLarva(&p.g);
    const fragments = p.g.traveler.fragments;
    p.g.landWeaponHit(index, hero_action.light_strike.hit, 200, p.g.foes[index].ownBody(), v(0, 0, 1), .hit, p.area);
    try std.testing.expectEqual(fragments + foe_model.tuning(.larva).fragments, p.g.traveler.fragments);
}

test "a strike aimed at a larva that died with her pays nothing and leaves its collapse alone" {
    var p: Pit = undefined;
    try p.open(pit ++ "\nat: larva 3 0");
    defer p.close();
    const index = firstLarva(&p.g);
    const larva = &p.g.foes[index];
    const before = p.g.traveler.fragments;
    const body = larva.ownBody();
    p.boss().hp = 1;
    p.g.landWeaponHit(0, hero_action.light_strike.hit, 200, p.boss().ownBody(), v(0, 0, 1), .hit, p.area);
    const slain = larva.slain.?;
    const paid = p.g.traveler.fragments;
    try std.testing.expect(slain < 0 and paid == before + foe_model.tuning(.mother_lantern).fragments);
    p.g.landWeaponHit(index, hero_action.light_strike.hit, 200, body, v(0, 0, 1), .hit, p.area);
    try std.testing.expectEqual(slain, larva.slain.?);
    try std.testing.expectEqual(paid, p.g.traveler.fragments);
}

test "a larva killed on its way out of the hole stops climbing, and one still below never shows" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    p.face(p.at(0, 6));
    p.attack(.brood);
    const hatching = brood(&p.g);
    try std.testing.expect(hatching > 0);
    p.boss().hp = 1;
    p.g.landWeaponHit(0, hero_action.light_strike.hit, 200, p.boss().ownBody(), v(0, 0, 1), .hit, p.area);
    var fallen: usize = 0;
    for (0..ticksOf(2)) |_| {
        p.g.update(.{}, p.area);
        var slain: usize = 0;
        for (p.g.foes) |*f| if (f.summoner != null and f.slain != null) {
            slain += 1;
            try std.testing.expect(f.hatch > 0 and f.bodyShown() == 0 and f.marksShown() == 0);
        };
        fallen = @max(fallen, slain);
    }
    try std.testing.expectEqual(hatching, fallen);
}

test "at half health she heaves once, then flashes sooner and swaps her tail's side" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const m = &f.lantern_motion.?;
    p.face(p.at(0, 5));
    const calm = m.blow(.flash);
    f.hp = f.max_hp / 2 + 1;
    p.g.advanceFoe(f, p.area);
    try std.testing.expect(!m.fury);
    f.state = .chase;
    m.pause = 0;
    f.hp = f.max_hp / 2;
    p.g.advanceFoe(f, p.area);
    try std.testing.expect(m.fury and f.state == .windup and f.lanternMove() == .rouse);
    try std.testing.expect(m.blow(.flash).tell < calm.tell and m.blow(.flash).cooldown < calm.cooldown);
    f.state = .stunned;
    f.stun = f.stunThreshold();
    for (0..ticksOf(8)) |_| {
        p.g.advanceFoe(f, p.area);
        try std.testing.expect(f.state != .windup or f.lanternMove() != .rouse);
    }
    for (0..3) |_| {
        p.face(p.at(0, 6));
        const side = m.tail;
        p.attack(.flash);
        try std.testing.expectEqual(-side, m.tail);
    }
}

test "when she gives up only her brood dies, and when she dies every larva does" {
    for ([_]bool{ false, true }) |killed| {
        var p: Pit = undefined;
        try p.open(pit ++ "\nat: larva 6 0\nat: pib -6 0");
        defer p.close();
        const f = p.boss();
        p.face(p.at(0, 6));
        p.attack(.brood);
        const before = brood(&p.g);
        const stray = for (p.g.foes) |*other| {
            if (other.summoner != null and other.hp != 0) break other;
        } else unreachable;
        stray.pos = p.at(0, foe_ai.leash_radius + 1);
        p.g.hazards.pool(calc.zero, 1, .{});
        const fragments = p.g.traveler.fragments;
        if (killed) {
            f.hp = 1;
            p.g.landWeaponHit(0, hero_action.light_strike.hit, 200, f.ownBody(), v(0, 0, 1), .hit, p.area);
            try std.testing.expectEqual(@as(usize, 0), brood(&p.g));
            for (p.g.foes) |*other| if (other.kind == .larva and other.slain != null and other.slain.? < 0) {
                try std.testing.expectEqual(@as(f32, 1), other.corpseShown());
                try std.testing.expectEqual(@as(f32, 0), other.marksShown());
            };
        } else {
            f.state = .chase;
            p.g.pos = p.at(0, foe_ai.leash_radius + 0.5);
            while (f.state != .idle) p.g.advanceFoe(f, p.area);
            try std.testing.expectEqual(@as(usize, 1), brood(&p.g));
            try std.testing.expect(before > 1 and !f.lantern_motion.?.fury);
        }
        const reward: u16 = if (killed) foe_model.tuning(.mother_lantern).fragments else 0;
        try std.testing.expectEqual(fragments + reward, p.g.traveler.fragments);
        try std.testing.expect(!p.g.hazards.puddles.constSlice()[0].burns());
        var pibs: usize = 0;
        for (p.g.foes) |*other| pibs += @intFromBool(other.kind == .pib and other.hp != 0);
        try std.testing.expectEqual(@as(usize, 1), pibs);
    }
}

test "furious flashes crack the rocks they light, a broken rock stops giving cover, and giving up mends them" {
    var p: Pit = undefined;
    try p.open(pit ++ "\nat: boulder 0 5 0 1.2 brittle=2\nat: boulder 5.5 0 0 1.2 brittle=1\nat: boulder 8.5 0 0 1.2 brittle=1\nat: boulder -5.5 0 0 1.2");
    defer p.close();
    const f = p.boss();
    const behind = p.at(0, 7);
    const rocks = p.area.dropBoulders();
    try std.testing.expectEqual(@as(usize, 3), rocks.len);
    const blocks = p.area.landedBoulderBlocks().len;
    try std.testing.expectEqual(@as(usize, 3), blocks);

    p.face(behind);
    p.attack(.flash);
    try std.testing.expectEqual(blocks, p.area.landedBoulderBlocks().len);

    f.lantern_motion.?.fury = true;
    p.face(behind);
    p.attack(.flash);
    try std.testing.expect(!p.g.traveler.ailments.blinded.active());
    try std.testing.expectEqual(@as(u8, 1), rocks[0].cracks);
    try std.testing.expect(rocks[0].stands() and rocks[1].broken() and rocks[2].cracks == 0);

    p.face(behind);
    const generation = p.area.generation;
    p.attack(.flash);
    try std.testing.expectEqual(generation + 1, p.area.generation);
    try std.testing.expect(!p.g.traveler.ailments.blinded.active());
    try std.testing.expect(rocks[0].broken() and rocks[2].broken());
    try std.testing.expectEqual(@as(usize, 0), p.area.landedBoulderBlocks().len);
    try std.testing.expect(p.area.fitsAt(p.at(0, 5), arena.actor_radius));
    p.face(behind);
    p.attack(.flash);
    try std.testing.expect(p.g.traveler.ailments.blinded.active());

    const shown = rocks[0].presence;
    for (0..ticksOf(0.3)) |_| _ = p.area.advanceBoulders(null, tick);
    try std.testing.expect(rocks[0].presence < shown or shown == 0);
    p.g.traveler.bud = .{ .pos = p.at(0, 5), .fragments = 10 };
    f.state = .chase;
    p.g.pos = p.at(0, foe_ai.leash_radius + 0.5);
    while (f.state != .idle) p.g.advanceFoe(f, p.area);
    try std.testing.expectEqual(blocks, p.area.landedBoulderBlocks().len);
    try std.testing.expect(rocks[0].presence < 1);
    try std.testing.expect(p.area.fitsAt(p.g.localBud().?.pos, arena.actor_radius));
    try std.testing.expectEqual(rl.math.matrixTranslate(0, 0, 0), rocks[0].pose(p.area.groundMap()).transform);
    for (0..ticksOf(2)) |_| _ = p.area.advanceBoulders(null, tick);
    try std.testing.expectEqual(@as(f32, 1), rocks[0].presence);
}

test "giving up mends only her rocks and waits for the hero to step clear" {
    var p: Pit = undefined;
    try p.open(
        \\version: 9
        \\floor: 96 96
        \\start: 0 8
        \\at: mother_lantern 0 0
        \\at: mother_lantern -35 0
        \\at: boulder 0 18.5 0 1.2 brittle=1
        \\at: boulder -35 5 0 1.2 brittle=1
    );
    defer p.close();
    const first = &p.g.foes[0];
    p.g.crackRocks(first, p.area);
    p.g.crackRocks(&p.g.foes[1], p.area);
    const rocks = p.area.dropBoulders();
    try std.testing.expect(rocks[0].broken() and rocks[1].broken());
    p.g.pos = v(0, 6, 18.5);
    first.state = .chase;
    first.outside_time = foe_ai.leash_grace - tick / 2;
    p.g.advanceFoe(first, p.area);
    try std.testing.expect(first.state == .idle);
    try std.testing.expect(rocks[0].mending);
    p.g.pos.y = 0;
    _ = p.area.advanceBoulders(p.g.pos, tick);
    try std.testing.expect(p.area.fitsAt(p.g.pos, arena.actor_radius));
    try std.testing.expect(rocks[0].mending and rocks[1].broken());
    p.g.pos.z += 4;
    _ = p.area.advanceBouldersWithClimbers(.{ .hero = p.g.pos, .defer_mending = true }, tick);
    try std.testing.expect(rocks[0].mending);
    try std.testing.expectEqual(@as(usize, 0), p.area.advanceBoulders(p.g.pos, tick).count());
    try std.testing.expect(rocks[0].stands() and rocks[1].broken());
    try std.testing.expect(!p.area.fitsAt(v(0, 0, 18.5), arena.actor_radius));
}

test "rising checks the saved seat and Crystalline Bud against mended rocks" {
    var p: Pit = undefined;
    try p.open(pit ++ "\nat: boulder 0 5 0 1.2 brittle=1");
    defer p.close();
    try std.testing.expectEqual(.broke, p.area.crackBoulder(0));
    const gap = p.at(0, 5);
    try std.testing.expect(p.area.fitsAt(gap, arena.actor_radius));
    p.g.traveler.bud = .{ .pos = gap, .fragments = 10 };
    p.g.respawn = .{ .pos = gap, .face = p.g.face };
    p.g.rise(p.area);
    try std.testing.expect(p.area.fitsAt(p.g.pos, arena.actor_radius));
    try std.testing.expect(p.area.fitsAt(p.g.localBud().?.pos, arena.actor_radius));
}

test "Mother Lantern breathes between attacks and shudders in short bursts with one claw planted" {
    const base = lantern.rest(.{});
    var high = base.thorax.y;
    var low = high;
    var jolts: usize = 0;
    var last = base;
    for (1..ticksOf(6)) |i| {
        const r = lantern.rest(.{ .clock = @as(f32, @floatFromInt(i)) * tick });
        high = @max(high, r.thorax.y);
        low = @min(low, r.thorax.y);
        if (@abs(r.head.x - last.head.x) > 0.012) jolts += 1;
        try std.testing.expectEqual(base.claws[0], r.claws[0]);
        last = r;
    }
    try std.testing.expect(high - low > 0.3);
    try std.testing.expect(jolts > 5 and jolts < ticksOf(1));
}

test "at rest she strains up, then sags and dims, and she stops as soon as she wakes" {
    var p: Pit = undefined;
    try p.open(pit);
    defer p.close();
    const f = p.boss();
    const m = &f.lantern_motion.?;
    p.g.pos = p.at(0, foe_ai.leash_radius - 0.2);
    f.hp = f.max_hp;
    var high: f32 = 0;
    var low: f32 = 10;
    var bright: f32 = 0;
    var dim: f32 = 10;
    var last = m.rig;
    for (0..ticksOf(20)) |i| {
        p.g.advanceFoe(f, p.area);
        try std.testing.expectEqual(.idle, f.state);
        try std.testing.expect(m.rig.head.distance(last.head) < 0.05);
        last = m.rig;
        if (i < ticksOf(2)) continue;
        high = @max(high, m.rig.head.y);
        low = @min(low, m.rig.head.y);
        bright = @max(bright, m.rig.glow);
        dim = @min(dim, m.rig.glow);
    }
    try std.testing.expect(high - low > 1.2 and dim < 0.4 * bright);
    p.face(p.at(0, 6));
    for (0..ticksOf(1)) |_| m.follow(f);
    try std.testing.expectEqual(@as(f32, 0), m.toil);
}
