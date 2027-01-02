const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const progression = @import("progression.zig");
const game_attack = @import("game_attack.zig");
const game_bodies = @import("game_bodies.zig");
const game_harm = @import("game_harm.zig");
const game_hero = @import("game_hero.zig");
const game_projectiles = @import("game_projectiles.zig");
const props = @import("game_props.zig");
const game_rest = @import("game_rest.zig");
const game_surroundings = @import("game_surroundings.zig");
const foe_model = @import("foe.zig");
const ailment_model = @import("ailments.zig");
const arena = @import("arena.zig");
const bloat_model = @import("bloat.zig");
const calc = @import("calc.zig");
const bandit_ai = @import("bandit_ai.zig");
const centipede_ai = @import("centipede_ai.zig");
const combat = @import("combat.zig");
const corruptor = @import("corruptor.zig");
const devourer = @import("fungal_devourer.zig");
const morel = @import("split_morel.zig");
const fungal_ai = @import("fungal_warden_ai.zig");
const brawler = @import("fungal_brawler.zig");
const shambler = @import("fungal_shambler.zig");
const sim_time = @import("sim_time.zig");
const crowd = @import("foe_crowd.zig");
const foe_ai = @import("foe_ai.zig");
const foe_kind = @import("foe_kind.zig");
const foe_rest = @import("foe_rest.zig");
const fx = @import("fx.zig");
const golem_model = @import("golem.zig");
const hazard_model = @import("lantern_hazards.zig");
const imp = @import("fire_imp.zig");
const lantern_ai = @import("mother_lantern_ai.zig");
const larva = @import("larva.zig");
const hero_action = @import("hero_action.zig");
const mimic = @import("mimic.zig");
const scavenger = @import("quayside_scavenger.zig");
const mother_lantern = @import("mother_lantern.zig");
const slime_model = @import("slime.zig");
const spitter = @import("spine_spitter.zig");
const sporeling = @import("sporeling.zig");
const toad_ai = @import("toad_ai.zig");
const warrior = @import("skeleton_warrior.zig");

const Game = game.Game;
const Blockers = game_bodies.Blockers;
const Dash = foe_model.Dash;
const Foe = foe_model.Foe;
const V = rl.Vector3;
const canDisplace = game_bodies.canDisplace;
const clearTorso = combat.clearTorso;
const countDown = sim_time.countDown;
const covered_dazzle: f32 = 0.4;
const distXZ = calc.distXZ;
pub const dodge_tip_range: f32 = 2.5;
const drift = game_bodies.drift;
const earthshaker_stun_scale = hero_action.percentFactor(Capstone.earthshaker_bonus_percent, false);
const environmental_poison = ailment_model.environmental_poison;
const faceToward = calc.faceToward;
const flash_stun_range = game.flash_stun_range;
const hurt_flash = game.hurt_flash;
const hurt_shove = game_harm.hurt_shove;
const inArc = combat.inArc;
const max_hp = hero_action.max_hp;
const offset = calc.offsetXZ;
const sameLevel = combat.sameLevel;
const separate = game_bodies.separate;
const separationShare = game_bodies.separationShare;
const tick = sim_time.tick;
const torsoStrike = combat.torsoStrike;
const tuning = foe_model.tuning;
const v = V.init;
const zero = calc.zero;
const Capstone = progression.Capstone;

pub fn settleFoes(g: *Game, area: *arena.Arena) void {
    g.foe_watch.note(area, g.vision.night_weight > 0);
    var before: Foe = undefined;
    for (g.foes, g.foe_trails) |*f, *trail| {
        if (g.foe_watch.settled(f)) continue;
        if (f.hp == 0 and f.slain == null and f.flash == 0 and f.heal_motes == 0) {
            if (trail.len != 0) trail.len = 0;
            continue;
        }
        const trial = foe_rest.Trial.settling(f, &before, g.pos, area);
        settleFoe(g, f, trail, area);
        trial.settledBy(f, &g.foe_watch);
    }
}

fn settleFoe(g: *Game, f: *Foe, trail: *game.FoeTrail, area: *arena.Arena) void {
    trail.record(f);
    if (f.hp > 0 and f.hatch > 0) {
        const before = 1 - f.sink();
        countDown(&f.hatch);
        shedHatching(&g.fx, f, before, 1 - f.sink(), area);
        f.stride += tick * (if (f.kind == .larva) larva.hatch_cadence else f.tune().cadence);
    }
    countDown(&f.flash);
    f.poise.advance();
    countDown(&f.shield_impact);
    if (f.tune().leaps and (f.hp == 0 or f.state.disrupted())) {
        const drop = if (f.hp > 0 and f.state == .stagger)
            @max(6 * tick, f.hop_height * (tick / @max(tick, f.timer)))
        else
            6 * tick;
        f.hop_height = @max(0, f.hop_height - drop);
        if (f.hp > 0 and f.tune().gait == .bound) f.stride = 0;
    }
    if (f.hp > 0 and f.tune().gait == .hop and f.state.downtime()) f.stride = 0;
    countDown(&f.heal_motes);
    f.ageCuts(tick);
    if (f.hp == 0) {
        const age = if (f.slain) |*seconds| seconds else return;
        const previous_age = age.*;
        age.* += tick;
        if (scavenger.airborne(f)) age.* = @min(age.*, scavenger.corpse_hold);
        decay(g, f, previous_age, age.*, area);
        if (age.* >= f.corpseLife()) f.slain = null;
    }
    if (f.kind == .fungal_shambler) shambler.shedSpores(f, g.time, &g.fx);
    if (f.kind == .split_morel) morel.shedSpores(f, g.time, &g.fx);
    settleBody(&g.fx, f, area);
}

fn shedHatching(effects: *fx.Effects, f: *const Foe, before: f32, after: f32, area: *arena.Arena) void {
    switch (f.behavior()) {
        .larva => larva.shedHatching(f, before, after, effects, area),
        .fungal_oaf, .fungal_ravager => brawler.shedRising(f, before, after, effects, area),
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {},
    }
}

test "summons displace each liquid at both supports without throwing dry debris" {
    var yard = @import("world.zig").World{};
    defer yard.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    for (std.enums.values(arena.terrain.WaterKind)) |liquid| {
        var cells = arena.terrain.Window.around(0, 0, 3, 3).cells();
        while (cells.next()) |cell| yard.terrain.water.put(cell, liquid.storeShallow());
        try area.load(&yard);
        for ([_]foe_kind.Kind{ .larva, .fungal_oaf, .fungal_ravager }) |kind| {
            var f = Foe.spawn(kind, area.walkingPoint(zero));
            f.face = v(0, 0, 1);
            var effects = fx.Effects{};
            var before: f32 = 0;
            for (1..101) |i| {
                const after = calc.number(i) / 100;
                f.hatch = (1 - after) * f.tune().hatch;
                shedHatching(&effects, &f, before, after, area);
                before = after;
            }
            var sides = [_]bool{ false, false };
            for (effects.particles[0..effects.next_particle]) |particle| {
                if (particle.kind == .hemolymph or particle.kind == .spore) continue;
                if (liquid == .clear) {
                    try std.testing.expectEqual(.splash, particle.kind);
                } else try std.testing.expectEqual(liquid, fx.Effects.dyedLiquid(particle.kind) orelse return error.ExpectedSplash);
                if (@abs(particle.source.x) > 0.1) sides[@intFromBool(particle.source.x > 0)] = true;
            }
            try std.testing.expect(sides[0] and sides[1]);
        }
    }
}

fn decay(g: *Game, f: *Foe, before: f32, age: f32, area: *arena.Arena) void {
    switch (f.behavior()) {
        .slime, .regal_slime => {
            slime_model.Warp.settle(f);
            if (slime_model.spitsBetween(before, age)) game_projectiles.spitGoo(&g.fx, f);
        },
        .fungal_warden => if (fungal_ai.decay(f, before, age, &g.fx, area)) |tremor| game_harm.groundImpact(g, tremor),
        .fungal_shambler => if (shambler.bursts(before, age)) game_surroundings.blowShambler(g, f, area),
        .pib, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_oaf, .fungal_ravager, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {},
    }
}

fn settleBody(effects: *fx.Effects, f: *Foe, area: *arena.Arena) void {
    switch (f.behavior()) {
        .twinned_centipede => centipede_ai.settleBody(f, area, effects),
        .mother_lantern => {
            f.velocity = zero;
            if (f.hp == 0) if (f.lantern_motion) |*m| m.follow(f);
        },
        .corruptor => f.velocity = zero,
        .pib, .split_morel, .fungal_devourer, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .quayside_scavenger, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {
            if (scavenger.advanceFlight(f, area, effects) or f.diving()) return;
            const from = f.pos;
            drift(&f.pos, &f.velocity, 8, area, null);
            if (f.tune().gait != .float and f.climb == null) area.settle(&f.pos, &f.fall, tick);
            fungal_ai.follow(f, area);
            if (f.bandit_motion) |*m| m.carried(f, f.pos.subtract(from));
        },
    }
}

pub fn advanceFoes(g: *Game, area: *arena.Arena) void {
    var enemy_close = false;
    const live_end = crowd.begin(g.foes);
    defer crowd.end();
    g.foe_watch.note(area, g.vision.night_weight > 0);
    g.notice_reach = g.vision.noticeReach(g.pos, area);
    var peers = foe_ai.Peers{ .slots = g.foes, .live_end = live_end };
    var smoke = game_surroundings.Smoke{};
    var blockers = Blockers{ .mode = .solid };
    var before: Foe = undefined;
    var i: usize = 0;
    while (i < (peers.live_end orelse g.foes.len)) : (i += 1) {
        const f = &g.foes[i];
        if (f.hp == 0) continue;
        f.pitch_ticks -|= 1;
        if (g.foe_watch.resting(f, g.pos)) {
            if (f.rest.waits) countDown(&f.wander.wait);
            continue;
        }
        const trial = foe_rest.Trial.turning(f, &before, g.pos, &g.foe_watch);
        if (advanceAilments(g, i, area)) {
            peers.invalidate();
            if (f.hp == 0) continue;
        }
        const from = f.pos;
        const stride = f.stride;
        const was_burrowing = f.burrowing();
        stepFoe(g, f, area, &peers, &smoke);
        const body = crowd.Body.of(f);
        body.file(i);
        if (g.state != .playing) return;
        if (f.hp == 0) continue;
        if (was_burrowing or f.burrowing() or f.diving()) f.splash_distance = 0 else game_surroundings.wadeSplash(&g.fx, &f.splash_distance, from, f.pos, area);
        paceFoe(&g.fx, g.time, f, from, stride, area);
        const alone = spaceBody(g, i, area, &blockers, body);
        body.rouse(g.foes, i);
        trial.restedBy(f, alone);
        enemy_close = enemy_close or (!g.traveler.tips.dodge.seen and threatens(f, g.pos, area));
    }
    if (enemy_close) g.traveler.tips.dodge = .{ .seen = true, .active = true };
}

pub fn wander(f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
    const next = foe_ai.wanderStep(f, area) orelse return;
    if (!peers.wanderClear(f, next)) return;
    const speed_scale = foe_ai.Wander.speed_scale;
    const traveled = distXZ(f.pos, next);
    f.stride += switch (f.behavior()) {
        .skeleton_warrior => warrior.strideOver(traveled, f.tune().speed * speed_scale),
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => f.strideOver(traveled, speed_scale),
    };
    f.pos = next;
}

pub fn paceFoe(effects: *fx.Effects, time: f32, f: *Foe, from: V, stride: f32, area: *arena.Arena) void {
    const moved = distXZ(from, f.pos);
    const walking = f.state.walking();
    const striding = switch (f.behavior()) {
        .twinned_centipede => f.stride != stride,
        .pib, .golem => (walking or f.state == .dash) and moved > 0,
        .slime, .regal_slime, .bloat, .spine_spitter, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => walking and moved > 0,
        .fungal_devourer => (walking or (f.state == .windup and f.using(devourer.Move, .charge) and f.stride != stride)) and moved > 0,
    };
    f.pace = calc.fadeToward(f.pace, striding, f.tune().pace_rate * tick);
    switch (f.behavior()) {
        .spine_spitter => spitter.leaveTrail(f, if (striding) moved else null, time, area, effects),
        .pib, .slime, .regal_slime, .bloat, .golem, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {},
    }
}

pub fn spaceFoe(g: *Game, i: usize, area: *arena.Arena, blockers: *Blockers) bool {
    return spaceBody(g, i, area, blockers, crowd.Body.of(&g.foes[i]));
}

fn spaceBody(g: *Game, i: usize, area: *arena.Arena, blockers: *Blockers, body: crowd.Body) bool {
    const f = &g.foes[i];
    const holding = g.grabber();
    if (holding == f) return true;
    if (foe_ai.skipsSpacing(f)) return true;
    var alone = true;
    const rule = f.tune();
    const girth = f.girth();
    const jointed = f.jointed();
    const limit = foe_ai.fixedSpacingLimit(girth, rule.berth);
    var near = body.neighbors(f.pos, limit, i);
    while (near.next()) |j| {
        const other = &g.foes[j];
        if (other.hp == 0 or holding == other) continue;
        const other_jointed = other.jointed();
        if (jointed and other_jointed) continue;
        if (!jointed and !other_jointed and foe_ai.beyondFixedSpacing(f.pos, other, limit)) continue;
        const spacing = foe_ai.spacingFrom(girth, rule.berth, other);
        if (!jointed and !other_jointed and
            (@abs(f.pos.x - other.pos.x) >= spacing or @abs(f.pos.z - other.pos.z) >= spacing)) continue;
        if (foe_ai.skipsSpacing(other)) continue;
        if (crowd.apart(f, other)) continue;
        alone = false;
        const their_rule = other.tune();
        if (jointed) {
            if (canDisplace(other)) blockers.keepClear(f, &other.pos, spacing - girth, their_rule.gait, area, null);
        } else if (other_jointed) {
            if (canDisplace(f)) blockers.keepClear(other, &f.pos, spacing - other.girth(), rule.gait, area, null);
        } else {
            const share = separationShare(.{ .a = canDisplace(f), .b = canDisplace(other) }, 0.5) orelse continue;
            separate(&f.pos, &other.pos, spacing, share, rule.gait, their_rule.gait, area, null);
        }
        refile(g, j);
        near.follow(f.pos, j);
    }
    defer body.file(i);
    if (holding != null or g.carried() or (game_bodies.slipsThroughFoes(g) and !f.disguised())) return alone;
    if (jointed) {
        if (g.climb == null) blockers.keepClear(f, &g.pos, g.bodyRadius(), .walk, area, g);
    } else if (separationShare(.{ .a = canDisplace(f), .b = g.climb == null }, 0.78)) |share| {
        const spacing = g.bodyRadius() + girth;
        const gap = if (f.landing()) @min(spacing, distXZ(f.pos, g.pos) + 7 * tick) else spacing;
        separate(&f.pos, &g.pos, gap, share, rule.gait, .walk, area, g);
    }
    return alone;
}

fn refile(g: *Game, i: usize) void {
    const body = crowd.Body.of(&g.foes[i]);
    body.file(i);
    body.rouse(g.foes, i);
}

pub fn threatens(f: *const Foe, hero: V, area: *arena.Arena) bool {
    const harmless = switch (f.behavior()) {
        .mimic => mimic.revealing(f),
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => false,
    };
    return !harmless and !f.buried() and (f.state == .chase or f.state == .crouch or f.state == .dash or f.state == .windup) and
        combat.radialReach(f.pos, hero, dodge_tip_range, area);
}

pub fn defeat(g: *Game, f: *Foe, area: *arena.Arena) void {
    recordKill(g, f);
    if (g.state == .playing) g.traveler.fragments +|= if (f.summoner != null) foe_model.summoned_fragments else f.tune().fragments;
    if (f.summoner == null) if (f.tune().drop_odds) |odds| if (g.traveler.stats.rollsDrop(odds, g.drop_luck.random())) {
        const pos = area.walkingPoint(f.pos);
        g.items.add(.{ .pos = pos, .born = g.time, .dropped = true });
    };
    killFoe(g, f, area);
}

pub fn recordKill(g: *Game, f: *const Foe) void {
    if (g.state != .playing) return;
    if (f.split_origin) |origin| {
        for (g.foes) |*other| {
            if (other != f and other.hp != 0 and other.split_origin == origin) return;
        }
    }
    if (g.traveler.bestiary.record(f.kind)) |gain| g.traveler.loot_notices.gainFoe(.of(f.kind), gain);
}

pub fn killFoe(g: *Game, f: *Foe, area: *arena.Arena) void {
    @import("sound_bank.zig").foe(f.kind, .death, f.pos);
    f.hp = 0;
    f.climb = null;
    switch (f.behavior()) {
        .bloat => {
            bloat_model.rupture(f, &g.fx);
            game_surroundings.releaseGas(g, .poison, f.pos, area);
        },
        .skeleton_warrior => {
            f.velocity = zero;
            leaveCorpse(&g.fx, f);
        },
        .mother_lantern => {
            leaveCorpse(&g.fx, f);
            forsake(g, f, true, area);
        },
        .fungal_warden => {
            leaveCorpse(&g.fx, f);
            const slot = foeSlot(g.foes, f) orelse foe_kind.nobody;
            g.fungi.quench(slot);
            dismiss(g, slot, area);
        },
        .pib, .slime, .regal_slime, .golem, .spine_spitter, .twinned_centipede, .larva, .great_twinned_toad, .sporeling, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => leaveCorpse(&g.fx, f),
    }
    if (f.tune().boss) {
        const slot = foeSlot(g.foes, f) orelse return;
        if (slot < area.spawns().len and area.spawns()[slot].kind == f.kind) g.defeated_bosses.set(slot);
        area.clearDoors(slot);
    }
}

fn leaveCorpse(effects: *fx.Effects, f: *Foe) void {
    f.slain = 0;
    f.fate = effects.random().int(u32);
    effects.burst(switch (f.tune().fluid) {
        .blood, .toad_blood => .ember,
        else => fx.fluidKind(f.tune().fluid),
    }, f.pos.add(v(0, f.hop_height, 0)), zero, 12, 0.85);
}

pub fn hurtFoeFrom(g: *Game, i: usize, damage: u16, element: ?arena.Element, source: V, direct: bool, area: *arena.Arena) ?usize {
    return hurtFoe(g, i, damage, element, source, .{ .direct = direct }, area);
}

pub fn hurtFoe(g: *Game, i: usize, damage: u16, element: ?arena.Element, source: V, hit: struct { direct: bool, from_hero: bool = false }, area: *arena.Arena) ?usize {
    const foe = &g.foes[i];
    if (element == .fire) @import("pitch.zig").burnCoat(foe);
    const lost = foe.woundFrom(element, @floatFromInt(damage));
    const direction = faceToward(source, foe.pos, foe.face);
    if (hit.from_hero and foe.hp > 0 and foe.lantern_motion == null) foe.provoke();
    if (hit.direct) foe.reactToHit(lost, direction);
    return resolveWound(g, i, direction, area);
}

pub fn advanceAilments(g: *Game, i: usize, area: *arena.Arena) bool {
    const f = &g.foes[i];
    const damage = f.weapon_ailments.advance(f);
    if (damage == 0) return false;
    f.loseHealth(damage);
    _ = resolveWound(g, i, faceToward(g.pos, f.pos, f.face), area);
    return true;
}

pub fn resolveWound(g: *Game, i: usize, direction: V, area: *arena.Arena) ?usize {
    const foe = &g.foes[i];
    if (foe.hp == 0) {
        defeat(g, foe, area);
        return null;
    }
    return split(g, i, direction, area);
}

pub fn shedSpores(foes: []const Foe, effects: *fx.Effects) void {
    for (foes) |*f| {
        if (f.hp == 0 or !f.tune().spores) continue;
        if (effects.random().float(f32) < 1.6 * tick) effects.burst(.spore, f.pos, zero, 1, 0.18 * f.tune().size);
    }
}

pub const split_reel: f32 = 0.4;

pub fn openSlot(g: *const Game, splitting: ?*const Foe, faded: bool, area: *const arena.Arena) ?usize {
    for (g.foes, 0..) |*other, i| {
        if (other.hp != 0 or other == splitting or g.lockedFoe() == i or g.pending_foes.isSet(i) or area.guardsBoss(i)) continue;
        if (other.slain != null and (faded or other.tune().keeps_corpse or scavenger.airborne(other))) continue;
        return i;
    }
    return null;
}

pub fn vacantSlot(g: *const Game, splitting: *const Foe, area: *const arena.Arena) ?usize {
    return openSlot(g, splitting, true, area) orelse openSlot(g, splitting, false, area);
}

pub fn fillSlot(g: *Game, index: usize, foe: Foe) void {
    for (g.fireballs.slice()) |*ball| {
        if (ball.thrower == index) ball.thrower = foe_kind.nobody;
    }
    g.foes[index] = foe;
    refile(g, index);
    g.foe_trails[index].len = 0;
}

pub fn split(g: *Game, parent: usize, direction: V, area: *arena.Arena) ?usize {
    const f = &g.foes[parent];
    const next = f.kind.split() orelse return null;
    if (@as(u16, f.hp) * 2 >= f.max_hp) return null;
    const index = vacantSlot(g, f, area) orelse return null;
    const seam = slime_model.spitPoint(f);
    if (f.split_origin == null) f.split_origin = @intCast(parent);
    f.kind = next;
    const remaining = f.hp;
    f.hp = @max(1, f.hp / 2);
    f.max_hp = f.hp;
    f.poise = .{};
    f.reel(split_reel);
    if (!f.state.disrupted()) f.stagger();
    const across = calc.leftXZ(direction);
    const spread = 0.32 * f.tune().size;
    var half = f.*;
    f.impact_side = calc.dotXZ(calc.rightXZ(f.face), across);
    half.impact_side = -f.impact_side;
    half.hp = @max(1, remaining - f.hp);
    half.max_hp = half.hp;
    half.wound_damage = .{};
    f.pos = area.moveAlong(f.pos, across, spread);
    half.pos = area.moveAlong(half.pos, across, -spread);
    f.velocity = offset(offset(f.velocity, across, 2.6), direction, 1.2);
    half.velocity = offset(offset(half.velocity, across, -2.6), direction, 1.2);
    half.stride = f.stride + std.math.pi;
    refile(g, parent);
    fillSlot(g, index, half);
    g.current.struck.setValue(index, g.current.struck.isSet(parent));
    for ([_]*const Foe{ f, &half }, [_]f32{ 1, -1 }) |child, side| {
        const out = across.scale(side);
        g.fx.burstAt(fx.fluidKind(child.tune().fluid), seam, out, 7, child.tune().size);
        g.fx.burstAt(.spore, seam, out, 4, 0.5);
        _ = fx.splashAt(&g.fx, child.pos, area, 4, child.tune().size);
    }
    return index;
}

pub fn advanceFoe(g: *Game, f: *Foe, area: *arena.Arena) void {
    var peers = foe_ai.Peers{ .slots = g.foes };
    var smoke = game_surroundings.Smoke{};
    stepFoe(g, f, area, &peers, &smoke);
}

pub fn impAttack(g: *Game, f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
    defer f.finishWindupIfDone();
    const before = f.attackElapsed();
    switch (imp.advance(f, prey(g), g.time, area, &g.fx)) {
        .none => {},
        .hit => |hit| receiveFoeHit(g, f, hit, area),
        .fireball => |at| {
            g.fireballs.append(.{ .flight = .{ .tip = at, .dir = f.face }, .thrower = foeSlot(g.foes, f) orelse foe_kind.nobody }) catch return;
            g.fx.cinders(at, f.face.scale(1.65), 9, 1.26);
        },
        .breath => |breath| {
            if (breath.damage) |damage| {
                game_harm.ignite(&g.traveler, ailment_model.flame_buildup_per_second * tick);
                game_harm.hurt(g, damage, .{ .breath = f.attack().damage_type }, area);
            }
            const jet = &breath.jet;
            scorchKegs(jet, area);
            for (g.pitch.slice()) |*patch| {
                if (!patch.lit and jet.reaches(patch.pos, .{ 0, 1 }, @import("pitch.zig").radius, area)) patch.light(g, area);
            }
            if (sim_time.beats(before - imp.inhale, f.attackElapsed() - imp.inhale, imp.scorch_interval)) scorchFoes(g, f, jet, area, peers);
            if (jet.spent == 0) props.sweep(&g.fx, area, f.pos, jet.start, jet.at(jet.length), imp.Jet.radius(jet.length));
        },
    }
}

fn scorchFoes(g: *Game, source: *const Foe, jet: *const imp.Jet, area: *arena.Arena, peers: *foe_ai.Peers) void {
    const damage: u16 = @intFromFloat(@round(@as(f32, @floatFromInt(foe_model.imp_blows.get(.breath).damage)) * imp.scorch_interval));
    game_surroundings.hurtFoesIn(g, .{ .breath = .{ .source = source, .jet = jet } }, damage, area);
    peers.invalidate();
}

fn scorchKegs(jet: *const imp.Jet, area: *arena.Arena) void {
    for (area.kegs(), 0..) |*keg, i| {
        const along = calc.dotXZ(keg.heart().subtract(jet.start), jet.dir);
        if (along < 0) continue;
        const reached = @min(along, jet.length);
        const at = jet.at(reached);
        if (keg.stands() and keg.contact(at, at, imp.Jet.radius(reached) + arena.Keg.brush) != null and area.clearToBox(at, keg.heart(), keg.box)) area.lightKeg(i, 0);
    }
}

pub fn fungalAttack(g: *Game, f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
    defer f.finishWindupIfDone();
    const outcome = fungal_ai.strike(f, prey(g), area, &g.fx);
    feelOutcome(g, f, outcome.strike, area);
    if (f.hp == 0) return;
    const source = hazardSource(g.foes, f);
    if (outcome.spit) |spit| g.fungi.spit(spit.from, spit.aim, calc.between(g.luck.random(), 0, std.math.tau), source);
    if (outcome.summons != 0) {
        raise(g, f, .{ .kinds = &foe_kind.brawlers, .count = outcome.summons, .out = fungal_ai.skirt(f) + brawler_room, .berths = 8, .lag = brawler.rise_lag }, area);
        peers.invalidate();
    }
    if (outcome.sprouts == 0) return;
    g.fungi.sprout(fungal_ai.sproutBed(f), g.pos, outcome.sprouts, source, area, g.luck.random());
}

pub fn mimicAttack(g: *Game, f: *Foe, area: *arena.Arena) void {
    const before = f.attackProgress();
    if (mimic.strike(f, prey(g), g.time, area)) |hit| receiveFoeHit(g, f, hit, area);
    if (f.state == .windup and f.attackProgress() > mimic.commit) {
        const move = f.currentMove(mimic.Move);
        const pose = mimic.Pose.of(f, g.time);
        if (move == .bite) {
            if (pose.biteContact()) |jaw| {
                props.sweep(&g.fx, area, f.pos, jaw[0], jaw[1], mimic.bite_radius);
                if (f.timer <= 0) for (jaw) |corner| {
                    if (clearTorso(f.pos, corner, area)) g.fx.burstAt(.violet_spore, corner, calc.dirXZ(f.pos, corner), 4, 0.63);
                };
            }
        } else if (move.strikingSide() != 0) {
            const edge = pose.edge(move.strikingSide());
            props.sweep(&g.fx, area, f.pos, edge[0], edge[1], mimic.lash_radius);
        }
    }
    if (f.using(mimic.Move, .reveal) and before < mimic.burst_at and f.attackProgress() >= mimic.burst_at) {
        mimic.erupt(f, &g.fx);
        game_harm.groundImpact(g, .{ .at = f.pos, .strength = 0.76 });
    }
    f.finishWindupIfDone();
    clutch(g, f, area);
}

fn clutch(g: *Game, f: *Foe, area: *arena.Arena) void {
    const held = f.holdOf().?;
    if (f.state == .recover and f.blow == held.blow and !seize(g, f, area)) f.recoverIn(held.missed);
}

fn seize(g: *Game, f: *Foe, area: *arena.Arena) bool {
    if (!game_harm.vulnerable(g) or g.climb != null) return false;
    const blow = f.attack();
    if (!torsoStrike(f.pos, f.face, g.pos, blow.reach, blow.zone.arc, area)) return false;
    const slot = foeSlot(g.foes, f) orelse return false;
    game_hero.halt(g);
    g.hazards.tear();
    game_attack.start(g, .stagger);
    g.current.grabbed_by = slot;
    g.current.timer = blow.recover;
    g.current.duration = blow.recover;
    f.velocity = zero;
    f.gripAt(g.pos);
    game_harm.jolt(&g.feel, .{ .shake = 0.13, .low = 0.42, .high = 0.23 });
    return true;
}

pub fn scavengerAttack(g: *Game, f: *Foe, area: *arena.Arena) void {
    if (scavenger.strike(f, prey(g), area, &g.fx)) |hit| receiveFoeHit(g, f, hit, area);
    f.finishWindupIfDone();
    clutch(g, f, area);
}

fn drawHeld(g: *Game, f: *const Foe, distance: f32, area: *arena.Arena) void {
    g.face = calc.turnToward(g.face, f.face.negate(), 14 * tick);
    const at = offset(f.pos, f.face, distance);
    g.pos = area.moveAlong(g.pos, calc.dirXZ(g.pos, at), @min(distXZ(g.pos, at), 8 * tick));
}

pub fn squeeze(g: *Game, f: *Foe, area: *arena.Arena) void {
    const held = f.holdOf().?;
    const before = f.recoverProgress();
    f.timer -= tick;
    g.current.timer = f.timer;
    const t = f.recoverProgress();
    const grip = held.at(t);
    g.current.held_lift = grip.lift;
    if (grip.distance) |distance| drawHeld(g, f, distance, area);
    f.grab_anchor = g.pos;
    if (held.crushedBetween(before, t)) {
        game_harm.damageHealth(g, f.attack().damage, .squeeze);
        g.feel.flashFor(hurt_flash);
        g.fx.burstAt(.blood, g.pos.add(v(0, 1.17 + grip.lift, 0)), f.face, 9, 0.83);
        game_harm.impact(&g.feel, .hurt);
        if (g.traveler.hp == 0) game_harm.die(g, area);
    }
    if (t >= held.let_go) g.endAction();
}

pub fn stepFoe(g: *Game, f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers, smoke: *game_surroundings.Smoke) void {
    const distance = distXZ(f.pos, g.pos);
    const previous_face = f.face;
    const idle, const calm, const patrol = foe_ai.beginTurn(f);
    defer f.easeRest(idle, calm, patrol);
    defer finishStep(f, previous_face);
    if (f.hatch > 0 or f.disguised()) return;
    if (g.grabber()) |holder| {
        if (holder == f) return squeeze(g, f, area);
        const clearance = holder.holdOf().?.clearance;
        if (distance < clearance and canDisplace(f) and !f.jointed() and !f.diving() and !f.bounding() and !f.burrowing() and combat.sameLevel(f.pos, g.pos)) {
            const away = calc.faceToward(g.pos, f.pos, f.face);
            f.pos = foe_ai.displace(f.pos, away, @min(1.35 * tick, clearance - distance), f.tune().gait, area);
            if (f.state == .idle or f.state == .chase) return f.hopInPlace();
        }
    }
    switch (f.behavior()) {
        .mother_lantern => return advanceLantern(g, f, area, peers),
        .corruptor => return advanceCorruptor(g, f, area),
        .pib, .split_morel, .fungal_devourer, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .quayside_scavenger, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {},
    }
    const outside = foe_ai.trackLeash(f, g.pos);
    const asleep = foe_ai.updateSleep(f, g.vision.night_weight > 0);
    if (prepare(g, f, area, peers)) return;
    if (foe_ai.climb(f, area)) return;
    const wary = f.tune().boss;
    const hidden = !wary and smoke.hides(g, f.pos, g.pos);
    if (hidden and f.state == .chase and f.lead == null) f.follow(.{ .at = g.pos });
    const reach = if (wary) std.math.inf(f32) else g.notice_reach;
    if (foe_ai.acquireTarget(f, g.pos, distance, .{ .outside = outside, .asleep = asleep, .hidden = hidden, .reach = reach }, area) or asleep) return;
    foe_ai.takeFright(f, g.pos, distance, area);
    if (takeTurn(g, f, distance, area, peers)) return;
    switch (f.state) {
        .idle => wander(f, area, peers),
        .chase, .fleeing, .returning => {
            const goal = foe_ai.pursuitGoal(f, g.pos, area) orelse return if (f.state == .idle) arrive(g, f, area);
            pursue(g, f, goal, distance, area);
        },
        .windup => attack(g, f, distance, area, peers),
        .crouch => foe_ai.advanceCrouch(f, g.pos, f.tune().dash.?),
        .dash => advanceDash(g, f, f.tune().dash.?, area),
        .recover, .stagger, .fallen => {
            f.timer -= tick;
            if (f.state == .recover and recover(g, f, area)) return;
            if (f.timer > 0) return;
            f.state = .chase;
        },
        .stunned => {},
    }
}

fn finishStep(f: *Foe, previous_face: V) void {
    switch (f.behavior()) {
        .regal_slime => slime_model.Regal.settle(f),
        .great_twinned_toad => toad_ai.updateScuttle(f, previous_face),
        .pib, .slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {},
    }
}

fn prepare(g: *Game, f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) bool {
    switch (f.behavior()) {
        .mimic => {
            if (f.state != .returning) return false;
            mimic.close(f);
            return true;
        },
        .fungal_warden => {
            const slot = foeSlot(g.foes, f) orelse return false;
            fungal_ai.muster(f, company(peers.occupied(), slot));
            return false;
        },
        .great_twinned_toad => {
            toad_ai.watchFront(f, g.pos, area);
            return false;
        },
        .twinned_centipede => {
            const motion = if (f.centipede_motion) |*c| c else return false;
            centipede_ai.considerMending(f);
            if (motion.burrow == .surface) return false;
            const outcome = centipede_ai.burrow(f, prey(g), area, g.luck.random(), &g.fx);
            if (outcome.eruption) |at| {
                game_surroundings.hurtFoesIn(g, .{ .eruption = .{ .source = f, .at = at } }, foe_model.Centipede.eruption.damage, area);
                props.blast(&g.fx, area, at, foe_model.Centipede.eruption.radius);
                peers.invalidate();
            }
            feelOutcome(g, f, outcome, area);
            return true;
        },
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .mother_lantern, .larva, .sporeling, .skeleton_warrior, .fire_imp, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => return false,
    }
}

fn takeTurn(g: *Game, f: *Foe, distance: f32, area: *arena.Arena, peers: *foe_ai.Peers) bool {
    switch (f.behavior()) {
        .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => return bandit_ai.evade(f, g.pos, peril(g, f), area, g.luck.random(), &g.fx),
        .sporeling => {
            const outcome = sporeling.advance(f, prey(g), peers, area, g.luck.random(), &g.fx);
            if (outcome.spores) game_surroundings.releaseGas(g, .spores, f.pos, area);
            if (outcome.hit) |hit| receiveFoeHit(g, f, hit, area);
            return true;
        },
        .split_morel => return morelTurn(g, f, area),
        .regal_slime => return slime_model.Regal.advance(f, g.pos, g.face, distance, peers, area, g.luck.random(), &g.fx),
        .quayside_scavenger => return scavenger.takeTurn(f, g.pos, area, g.luck.random()),
        .bloat => switch (bloat_model.advance(f, g.pos, g.face, area, g.luck.random(), &g.fx)) {
            .use_shared_ai => return false,
            .handled => return true,
            .burst => {
                defeat(g, f, area);
                return true;
            },
        },
        .pib, .slime, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .skeleton_warrior, .fire_imp, .mimic, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .fungal_devourer => return false,
    }
}

fn morelTurn(g: *Game, f: *Foe, area: *arena.Arena) bool {
    if (!morel.acts(f)) return false;
    const outcome = morel.advance(f, prey(g), area, &g.fx, g.luck.random());
    feelOutcome(g, f, outcome.strike, area);
    if (outcome.puffs) g.fungi.scatterPuffs(f.pos, morel.Pose.of(f, g.time).pore(), f.face, hazardSource(g.foes, f), area, g.luck.random());
    for (outcome.plants.constSlice()) |at| g.fungi.plant(f.pos, at, g.pos, hazardSource(g.foes, f), area, g.luck.random());
    if (outcome.sprouts != 0) g.fungi.sprout(morel.sproutBed(f, g.pos), g.pos, outcome.sprouts, hazardSource(g.foes, f), area, g.luck.random());
    return true;
}

fn arrive(g: *Game, f: *Foe, area: *arena.Arena) void {
    switch (f.behavior()) {
        .twinned_centipede => centipede_ai.rest(f),
        .fungal_warden => if (foeSlot(g.foes, f)) |slot| dismiss(g, slot, area),
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_oaf, .fungal_ravager, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {},
    }
}

fn pursue(g: *Game, f: *Foe, goal: V, distance: f32, area: *arena.Arena) void {
    switch (f.behavior()) {
        .great_twinned_toad => toad_ai.pursue(f, goal, area, g.luck.random(), &g.fx),
        .mimic => mimic.pursue(f, goal, area, &g.fx),
        .fungal_warden => feelOutcome(g, f, fungal_ai.pursue(f, goal, area, g.luck.random(), &g.fx, prey(g)), area),
        .twinned_centipede => centipede_ai.pursue(f, goal, g.pos, area, g.luck.random()),
        .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => bandit_ai.pursue(f, goal, g.pos, distance, area, g.luck.random()),
        .pib, .split_morel, .fungal_devourer, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .quayside_scavenger, .larva, .skeleton_warrior, .fire_imp, .fungal_oaf, .fungal_ravager, .fungal_shambler => {
            foe_ai.groundChase(f, goal, g.pos, distance, area, g.luck.random(), &g.fx, g.time);
        },
        .sporeling, .mother_lantern, .corruptor => unreachable,
    }
}

fn attack(g: *Game, f: *Foe, distance: f32, area: *arena.Arena, peers: *foe_ai.Peers) void {
    switch (f.behavior()) {
        .twinned_centipede => centipedeStrike(g, f, area),
        .fire_imp => impAttack(g, f, area, peers),
        .mimic => mimicAttack(g, f, area),
        .fungal_devourer => {
            var target = prey(g);
            target.vulnerable = target.vulnerable and g.climb == null;
            feelOutcome(g, f, devourer.strike(f, target, g.time, area, &g.fx), area);
            f.finishWindupIfDone();
        },
        .quayside_scavenger => scavengerAttack(g, f, area),
        .fungal_warden => fungalAttack(g, f, area, peers),
        .fungal_oaf, .fungal_ravager => {
            feelOutcome(g, f, brawler.advance(f, prey(g), area, &g.fx), area);
            f.finishWindupIfDone();
        },
        .fungal_shambler => shamblerAttack(g, f, area),
        .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => banditAttack(g, f, area),
        .skeleton_warrior => {
            feelOutcome(g, f, warrior.advance(f, prey(g), area, &g.fx), area);
            f.finishWindupIfDone();
        },
        .great_twinned_toad => {
            feelOutcome(g, f, toad_ai.strike(f, prey(g), area, &g.fx), area);
            f.finishWindupIfDone();
        },
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .larva => sharedAttack(g, f, distance, area, peers),
        .sporeling, .split_morel, .mother_lantern, .corruptor => unreachable,
    }
}

fn peril(g: *const Game, f: *const Foe) ?V {
    if (g.current.action.strike()) |swing| {
        const away = calc.faceToward(g.pos, f.pos, g.face);
        const reach = hero_action.strikeReach(g.current.weapon) + f.girth() + bandit_ai.wary;
        if (g.actionProgress() < swing.contact and distXZ(g.pos, f.pos) < reach and calc.dotXZ(g.face, away) > 0.3) return away;
    }
    for (g.shots.constSlice()) |*arrow| if (bandit_ai.incoming(f, &arrow.flight, arrow.speed())) return arrow.flight.headingXZ();
    for (g.firebolts.constSlice()) |*bolt| if (bandit_ai.incoming(f, &bolt.flight, @TypeOf(bolt.*).speed)) return bolt.flight.headingXZ();
    return null;
}

pub fn banditAttack(g: *Game, f: *Foe, area: *arena.Arena) void {
    const outcome = bandit_ai.strike(f, prey(g), g.time, area, &g.fx, g.luck.random());
    f.finishWindupIfDone();
    if (outcome.bolt) |flight| game_projectiles.loose(g, f, flight, area);
    if (outcome.crack) |tip| g.fissures.append(.start(tip, f.face, g.luck.random(), area)) catch {};
    if (outcome.earthpiercer) |tip| @import("fissure.zig").Ring.launch(&g.fissure_rings, tip, g.luck.random(), area);
    feelOutcome(g, f, outcome.strike, area);
}

fn shamblerAttack(g: *Game, f: *Foe, area: *arena.Arena) void {
    const outcome = shambler.advance(f, prey(g), g.time, area, g.luck.random(), &g.fx);
    f.finishWindupIfDone();
    if (outcome.lob) |lob| g.pods.lob(lob.from, lob.to, calc.between(g.luck.random(), 0, std.math.tau), hazardSource(g.foes, f));
    feelOutcome(g, f, outcome.strike, area);
}

fn sharedAttack(g: *Game, f: *Foe, distance: f32, area: *arena.Arena, peers: *foe_ai.Peers) void {
    const before = f.attackProgress();
    foe_ai.advanceWindup(f, g.pos, before, g.time, area);
    const b = f.attack();
    const swept = b.zone == .sweep and !f.landed and game_harm.vulnerable(g) and
        inArc(f.pos, f.face, g.pos, b.reach, b.zone.sweep) and
        golem_model.sweepContact(f.*, before, g.time, g.pos) and clearTorso(f.pos, g.pos, area);
    if (b.zone == .sweep and f.attackProgress() > foe_model.golemCommit(.sweep)) {
        const fist = golem_model.of(f.*, g.time).worldFist();
        props.charge(&g.fx, area, f.pos, area.walkingPoint(fist), arena.actor_radius);
    }
    if (swept) {
        f.landed = true;
        game_harm.receive(g, f, b.damage, area);
    }
    if (f.state == .windup and f.timer <= 0) {
        foe_ai.finishLunge(f, b);
        if (f.family() == .slime) {
            const skid = foe_ai.Dust{ .count = 4, .splash = 0.87, .speed = 0.57, .size = 0.78 };
            for ([_]f32{ -1, 1 }) |side| {
                const out = calc.leftXZ(f.face).scale(side);
                const rim = area.walkingPoint(offset(f.pos, out, f.girth()));
                if (combat.clearLevelTorso(f.pos, rim, area)) skid.kick(rim, out, f.tune().size, &g.fx, area);
            }
        }
        const hit = switch (b.zone) {
            .pillar => golemSlam(g, f, b.damage, area, peers),
            .arc => |cosine| hit: {
                const caught = torsoStrike(f.pos, f.face, g.pos, b.reach, cosine, area);
                props.swing(&g.fx, area, f.pos, f.face, b.reach, cosine);
                break :hit caught;
            },
            .sweep => false,
            .spine => hit: {
                game_projectiles.fireSpine(g, f, area);
                break :hit false;
            },
        };
        if (hit and game_harm.vulnerable(g)) game_harm.receive(g, f, b.damage, area);
        if (f.state == .recover and f.golemBlow() == .sweep and
            !f.return_sweep and distance <= b.reach and g.luck.random().boolean())
        {
            f.windUp(f.blow);
            f.return_sweep = true;
            f.setWindupProgress(0.5);
        }
    }
}

fn recover(g: *Game, f: *Foe, area: *arena.Arena) bool {
    switch (f.behavior()) {
        .mimic => return mimic.followUp(f),
        .skeleton_warrior => {
            warrior.freeAxe(f, &g.fx, area);
            return warrior.followUp(f);
        },
        .fungal_oaf, .fungal_ravager => return brawler.followUp(f),
        .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => return bandit_ai.followUp(f, g.pos),
        .great_twinned_toad => {
            if (f.toadMove() == .topple) {
                if (toad_ai.thrash(f, prey(g), area, &g.fx)) |hit| game_harm.receiveHit(g, null, hit, area);
            }
            return toad_ai.followUp(f);
        },
        .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .sporeling, .fire_imp, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_shambler => return false,
    }
}

fn advanceCorruptor(g: *Game, f: *Foe, area: *arena.Arena) void {
    if (!corruptor.advance(f, prey(g), area, &g.fx)) return;
    game_harm.hurt(g, corruptor.pulse.damage, .{ .exposure = corruptor.pulse.damage_type }, area);
    game_harm.addPoison(&g.traveler, environmental_poison, corruptor.poison_dose);
}

pub fn advanceLantern(g: *Game, f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
    f.ensureMotion(area);
    const outcome = lantern_ai.step(f, prey(g), g.foes, area, g.luck.random(), &g.fx);
    if (outcome.tremor) |tremor| game_harm.groundImpact(g, tremor);
    if (outcome.quit) forsake(g, f, false, area);
    if (outcome.spit) |from| g.hazards.spit(from, g.pos, calc.between(g.luck.random(), 0, std.math.tau), hazardSource(g.foes, f));
    if (outcome.brood != 0) {
        bear(g, f, outcome.brood, area);
        peers.invalidate();
    }
    if (outcome.threads) hangThreads(g, f, area);
    if (outcome.flash) {
        sufferFlash(g, f, area);
        if (f.lantern_motion.?.fury) crackRocks(g, f, area);
    }
    if (f.state == .windup and f.lanternMove() == .flash) game_harm.jolt(&g.feel, .{ .low = 0.3 * f.attackProgress() * g.beacon(f, area) });
    const struck = outcome.hit != null;
    if (outcome.hit) |hit| receiveFoeHit(g, f, hit, area);
    if (if (f.state == .windup) f.timer == 0 else struck) if (!lantern_ai.follows(f, g.pos)) f.finishWindup();
}

pub const thread_volley = 4;

pub fn foeSlot(foes: []const Foe, f: *const Foe) ?usize {
    for (foes, 0..) |*foe, i| if (foe == f) return i;
    return null;
}

pub fn hazardSource(foes: []const Foe, f: *const Foe) hazard_model.Source {
    return .{ .slot = foeSlot(foes, f) orelse foe_kind.nobody, .fitting = f.fitting };
}

pub fn hangThreads(g: *Game, f: *const Foe, area: *arena.Arena) void {
    g.hazards.hang(g.pos, thread_volley, .{ .pos = f.pos, .radius = mother_lantern.hole_radius + arena.actor_radius, .source = hazardSource(g.foes, f) }, area, g.luck.random());
}

pub fn bear(g: *Game, mother: *const Foe, count: u8, area: *arena.Arena) void {
    raise(g, mother, .{ .kinds = &.{.larva}, .count = count, .out = mother_lantern.hole_radius + tuning(.larva).girth + 0.15, .berths = 12, .lag = larva.hatch_lag }, area);
}

const Litter = struct { kinds: []const foe_model.FoeKind, count: u8, out: f32, berths: usize, lag: f32 };

const brawler_room = room: {
    var most: f32 = 0;
    for (std.enums.values(brawler.Breed)) |breed| {
        const frame = brawler.physique(breed);
        most = @max(most, foe_ai.foeSpacing(0, frame.girth()) + frame.berth());
    }
    break :room most;
};

fn raise(g: *Game, parent: *const Foe, litter: Litter, area: *arena.Arena) void {
    const first = g.luck.random().uintLessThan(usize, litter.kinds.len);
    const toward = calc.dirXZ(parent.pos, g.pos);
    const middle = calc.yawOf(toward) + calc.between(g.luck.random(), -0.2, 0.2);
    var left = litter.count;
    for (0..litter.berths) |i| {
        if (left == 0) return;
        const aside: f32 = @floatFromInt((i + 1) / 2);
        const angle = middle + std.math.tau / calc.number(litter.berths) * (if (i % 2 == 0) aside else -aside);
        const out = calc.heading(angle, 0);
        const at = area.walkingPoint(offset(parent.pos, out, litter.out));
        const kind = litter.kinds[(first + left) % litter.kinds.len];
        var foe: Foe = .spawn(kind, at);
        if (brawler.Breed.of(kind) != null) {
            foe.brawler_build.seed = g.luck.random().int(u32);
            foe.initMotion(area);
        }
        const girth = foe.girth();
        if (!area.fitsAt(at, girth) or distXZ(at, g.pos) < girth + arena.actor_radius + 0.3) continue;
        if (!combat.clearLevelTorso(parent.pos, at, area) or combat.acrossMist(parent.pos, at, area)) continue;
        const slot = vacantSlot(g, parent, area) orelse return;
        foe.face = out;
        foe.state = .chase;
        foe.hatch = tuning(kind).hatch + litter.lag * calc.number(litter.count - left);
        foe.summoner = foeSlot(g.foes, parent);
        fillSlot(g, slot, foe);
        g.current.struck.unset(slot);
        left -= 1;
    }
}

fn serves(foe: *const Foe, slot: usize) bool {
    return foe.hp > 0 and foe.summoner == slot;
}

fn company(foes: []const Foe, slot: usize) u8 {
    var living: u8 = 0;
    for (foes) |*other| living += @intFromBool(serves(other, slot));
    return living;
}

fn dismiss(g: *Game, slot: usize, area: *arena.Arena) void {
    for (g.foes) |*other| if (serves(other, slot)) killFoe(g, other, area);
}

pub fn forsake(g: *Game, mother: *const Foe, dead: bool, area: *arena.Arena) void {
    const slot = hazardSource(g.foes, mother).slot;
    g.hazards.quench(slot);
    if (!dead and area.mendBoulders(.{ .slot = slot, .occupied = game_surroundings.boulderOccupants(g, area, true) })) game_rest.seatBud(g, area);
    for (g.foes) |*other| {
        if (!(if (dead) lantern_ai.tends(mother, other) else serves(other, slot))) continue;
        killFoe(g, other, area);
        other.slain = -0.09 * distXZ(mother.pos, other.pos);
    }
}

// A rock still shelters the hero from the flash that breaks it.
pub fn crackRocks(g: *Game, mother: *const Foe, area: *arena.Arena) void {
    var lit = std.StaticBitSet(arena.max_props).initEmpty();
    for (area.dropBoulders(), 0..) |*boulder, i| {
        if (boulder.brittle != 0 and boulder.stands() and lantern_ai.lights(mother, boulder.prop.box, area)) lit.set(i);
    }
    const source = hazardSource(g.foes, mother);
    var hit = lit.iterator(.{});
    var changed = false;
    defer if (changed) area.updateBreakableCollision();
    while (hit.next()) |i| {
        const breakage = area.crackBoulderDeferred(i, source, &changed);
        const box = area.dropBoulders()[i].prop.box;
        const foot = v(box.x, box.bottom, box.z);
        const middle = v(box.x, std.math.lerp(box.bottom, box.top, 0.6), box.z);
        const away = calc.dirXZ(mother.pos, foot);
        if (breakage == .broke) {
            g.fx.burstAt(.stone_chip, middle, away, 26, 1.9);
            g.fx.burstScaled(.landing_dust, foot, zero, 20, 1.3, 1.5);
            g.fx.burst(.cave_smoke, foot, zero, 12, 0.9);
            game_harm.groundImpact(g, .{ .at = foot, .strength = 1.1, .duration = 0.35 });
        } else {
            g.fx.burstAt(.stone_chip, middle, away, 9, 1.1);
            g.fx.burst(.landing_dust, foot, zero, 6, 0.6);
        }
    }
}

pub fn sufferFlash(g: *Game, f: *const Foe, area: *arena.Arena) void {
    if (game_harm.protected(g)) return;
    const seen = g.state == .playing and lantern_ai.inView(f, g.pos, area);
    g.feel.dazzle = if (seen) 1 else covered_dazzle;
    game_harm.jolt(&g.feel, .{ .shake = 0.3 * g.feel.dazzle, .low = 0.5 * g.feel.dazzle, .high = 0.6 * g.feel.dazzle });
    if (!seen) return;
    g.hazards.tear();
    const before = g.traveler.hp;
    game_harm.hurt(g, f.attack().damage, .{ .hit = f.attack().damage_type }, area);
    if (g.traveler.hp == 0) return;
    g.feel.flashFor(hurt_flash);
    g.traveler.ailments.blinded.add(ailment_model.blindness, g.traveler.stats.ailmentBuildup(null, ailment_model.flash_dose));
    if (distXZ(f.pos, g.pos) > flash_stun_range or g.traveler.last_stand_grace > 0) return;
    game_harm.reactToHit(g, before - g.traveler.hp, calc.dirXZ(f.pos, g.pos), hurt_shove);
}

pub fn prey(g: *const Game) foe_ai.Prey {
    return .{ .pos = g.pos, .radius = g.bodyRadius(), .vulnerable = game_harm.vulnerable(g), .silk = if (g.hazards.rooted()) .held else if (g.hazards.holdsFlash()) .falling else .clear };
}

pub fn receiveFoeHit(g: *Game, f: *Foe, hit: foe_ai.Hit, area: *arena.Arena) void {
    if (hit.delivery == .swarm) {
        const dose = @as(u32, g.traveler.stats.maxHp()) * hit.damage;
        game_harm.hurt(g, @intCast((dose + max_hp - 1) / max_hp), .{ .hit = hit.damage_type }, area);
        g.fx.burst(.blood, g.pos, hit.away, 2, 0.45);
        game_harm.jolt(&g.feel, .{ .shake = 0.23, .high = 0.51 });
        return;
    }
    game_harm.receiveHit(g, f, hit, area);
}

pub fn feelOutcome(g: *Game, f: *Foe, outcome: foe_ai.Strike, area: *arena.Arena) void {
    if (outcome.tremor) |tremor| game_harm.groundImpact(g, tremor);
    if (outcome.hit) |hit| receiveFoeHit(g, f, hit, area);
}

pub fn centipedeStrike(g: *Game, f: *Foe, area: *arena.Arena) void {
    if (centipede_ai.strike(f, prey(g), area, &g.fx)) |hit| receiveFoeHit(g, f, hit, area);
    f.finishWindupIfDone();
}

pub fn slamReaches(slam: *const golem_model.SlamImpact, origin: V, target: V, radius: f32, area: *arena.Arena) bool {
    return sameLevel(origin, target) and slam.touches(target, radius) and clearTorso(origin, target, area);
}

pub fn golemSlam(g: *Game, source: *const Foe, damage: u16, area: *arena.Arena, peers: *foe_ai.Peers) bool {
    const slam = golem_model.slamImpact(source.*, g.time, &g.fx, area);
    game_harm.groundImpact(g, .{ .at = slam.pose.worldFist(), .strength = 1 });
    game_surroundings.hurtFoesIn(g, .{ .slam = .{ .source = source, .impact = &slam } }, damage, area);
    const hits_hero = slamReaches(&slam, source.pos, g.pos, arena.actor_radius, area);
    props.charge(&g.fx, area, source.pos, area.walkingPoint(slam.pose.worldFist()), arena.actor_radius);
    peers.invalidate();
    return hits_hero;
}

pub fn advanceDash(g: *Game, f: *Foe, dash: Dash, area: *arena.Arena) void {
    if (dash.finish == .charge) props.charge(&g.fx, area, f.pos, calc.offsetXZ(f.pos, f.face, dash.speed * tick), f.girth());
    const damage = foe_ai.advanceDash(f, dash, g.pos, game_harm.vulnerable(g), area, g.luck.random(), &g.fx) orelse return;
    game_harm.receive(g, f, damage, area);
}

pub fn dazeFoe(passives: *const progression.Tree, f: *Foe, amount: f32) void {
    f.dazeFor(amount, if (passives.hasCapstone(.earthshaker)) earthshaker_stun_scale else 1);
}
