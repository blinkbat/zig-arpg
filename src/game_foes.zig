const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const progression = @import("progression.zig");
const game_attack = @import("game_attack.zig");
const game_bodies = @import("game_bodies.zig");
const game_harm = @import("game_harm.zig");
const game_hero = @import("game_hero.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_rest = @import("game_rest.zig");
const game_surroundings = @import("game_surroundings.zig");
const foe_model = @import("foe.zig");
const ailment_model = @import("ailments.zig");
const arena = @import("arena.zig");
const bloat_model = @import("bloat.zig");
const calc = @import("calc.zig");
const centipede_ai = @import("centipede_ai.zig");
const combat = @import("combat.zig");
const corruptor = @import("corruptor.zig");
const sim_time = @import("sim_time.zig");
const foe_ai = @import("foe_ai.zig");
const foe_kind = @import("foe_kind.zig");
const fx = @import("fx.zig");
const golem_model = @import("golem.zig");
const hazard_model = @import("lantern_hazards.zig");
const hero_motion = @import("hero_motion.zig");
const imp = @import("fire_imp.zig");
const lantern_ai = @import("mother_lantern_ai.zig");
const larva = @import("larva.zig");
const hero_action = @import("hero_action.zig");
const mimic = @import("mimic.zig");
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
const foeSpacing = foe_ai.foeSpacing;
const foe_slots = foe_kind.slots;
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
const zero = game.zero;
const Capstone = progression.Capstone;

pub fn settleFoes(g: *Game, area: *arena.Arena) void {
    for (&g.foes, &g.foe_trails) |*f, *trail| {
        if (f.hp == 0 and f.slain == null and f.flash == 0 and f.heal_motes == 0) {
            if (trail.len != 0) trail.len = 0;
            continue;
        }
        trail.record(f);
        if (f.hp > 0 and f.hatch > 0) {
            const before = 1 - f.sink();
            countDown(&f.hatch);
            shedHatching(g, f, before, 1 - f.sink());
            f.stride += tick * f.tune().cadence;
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
            if (f.hp > 0) f.stride = 0;
        }
        countDown(&f.heal_motes);
        f.ageSwarmCut(tick);
        if (f.hp == 0) {
            const age = if (f.slain) |*seconds| seconds else continue;
            const previous_age = age.*;
            age.* += tick;
            if (f.family() == .slime and previous_age < slime_model.shudder_time) {
                const spit_age = @min(age.*, slime_model.shudder_time);
                if (@floor(spit_age / slime_model.spit_interval) > @floor(previous_age / slime_model.spit_interval)) game_projectiles.spitGoo(g, f);
            }
            if (age.* >= f.corpseLife()) f.slain = null;
        }
        if (f.kind == .twinned_centipede) {
            f.ensureMotion(area);
            if (f.slain) |age| centipede_ai.writhe(f, age, area, &g.fx);
            f.centipede_motion.?.settle(f, area);
            continue;
        }
        if (f.tune().gait == .anchored) {
            f.velocity = zero;
            if (f.hp == 0) if (f.lantern_motion) |*m| m.follow(f);
            continue;
        }
        if (f.diving()) continue;
        drift(&f.pos, &f.velocity, 8, area, null);
        if (f.tune().gait != .float and f.climb == null) area.settle(&f.pos, &f.fall, tick);
    }
}

pub fn advanceFoes(g: *Game, area: *arena.Arena) void {
    var enemy_close = false;
    var peers = foe_ai.Peers{ .slots = &g.foes };
    var blockers = Blockers{ .mode = .solid };
    var i: usize = 0;
    while (i < (peers.live_end orelse g.foes.len)) : (i += 1) {
        const f = &g.foes[i];
        if (f.hp == 0) continue;
        const from = f.pos;
        const stride = f.stride;
        const was_burrowing = f.burrowing();
        stepFoe(g, f, area, &peers);
        if (g.state != .playing) return;
        if (f.hp == 0) continue;
        if (was_burrowing or f.burrowing() or f.diving()) f.splash_distance = 0 else game_surroundings.wadeSplash(g, &f.splash_distance, from, f.pos, area);
        paceFoe(g, f, from, stride, area);
        spaceFoe(g, i, area, &blockers);
        enemy_close = enemy_close or (!g.traveler.tips.dodge.seen and threatens(g, f, area));
    }
    if (enemy_close) g.traveler.tips.dodge = .{ .seen = true, .active = true };
}

pub fn wander(f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
    const next = foe_ai.wanderStep(f, area) orelse return;
    if (!peers.wanderClear(f, next)) return;
    if (f.kind == .skeleton_warrior) {
        const speed = f.tune().speed * foe_ai.Wander.speed_scale;
        f.stride += std.math.tau * distXZ(f.pos, next) / hero_motion.forwardCycle(speed);
    } else f.stride += f.tune().cadence * foe_ai.Wander.speed_scale * tick;
    f.pos = next;
}

pub fn paceFoe(g: *Game, f: *Foe, from: V, stride: f32, area: *arena.Arena) void {
    const striding = if (f.kind == .twinned_centipede)
        f.stride != stride
    else
        (f.state == .idle or f.state == .chase or f.state == .returning or (f.state == .dash and f.kind == .golem)) and distXZ(from, f.pos) > 0;
    const rate = f.tune().pace_rate;
    f.pace = calc.fadeToward(f.pace, striding, rate * tick);
    if (f.kind != .spine_spitter) return;
    if (f.fall != 0) {
        f.mucus_tail = null;
    } else if (striding and f.dripDue(distXZ(from, f.pos))) {
        const trail = offset(f.pos, f.face, -spitter.trail_offset);
        f.mucus_tail = if (sameLevel(f.pos, area.grounded(trail))) g.fx.mucus(f.mucus_tail, trail, f.face, spitter.scale, f.tune().fluid, g.time, area) else null;
        f.drip_distance = spitter.trail_spacing;
    }
}

pub fn jointedBody(f: *const Foe) bool {
    return f.centipede_motion != null or f.tune().gait == .anchored;
}

pub fn spaceFoe(g: *Game, i: usize, area: *arena.Arena, blockers: *Blockers) void {
    const f = &g.foes[i];
    const holding = g.grabber();
    if (holding == f) return;
    if (foe_ai.skipsSpacing(f)) return;
    const rule = f.tune();
    const girth = f.girth();
    const jointed = jointedBody(f);
    for (g.foes[0..i]) |*other| {
        if (other.hp == 0 or holding == other) continue;
        const other_jointed = jointedBody(other);
        if (jointed and other_jointed) continue;
        const spacing = foeSpacing(girth, other.girth());
        if (!jointed and !other_jointed and
            (@abs(f.pos.x - other.pos.x) >= spacing or @abs(f.pos.z - other.pos.z) >= spacing)) continue;
        if (foe_ai.skipsSpacing(other)) continue;
        const their_rule = other.tune();
        if (jointed) {
            if (canDisplace(other)) blockers.keepClear(f, &other.pos, spacing - rule.girth, their_rule.gait == .float, area, null);
        } else if (other_jointed) {
            if (canDisplace(f)) blockers.keepClear(other, &f.pos, spacing - their_rule.girth, rule.gait == .float, area, null);
        } else {
            const share = separationShare(canDisplace(f), canDisplace(other), 0.5) orelse continue;
            separate(&f.pos, &other.pos, spacing, share, rule.gait == .float, their_rule.gait == .float, area, null);
        }
    }
    if (holding != null or g.crossing != null or (game_bodies.slipsThroughFoes(g) and !f.disguised())) return;
    if (jointed) {
        if (g.climb == null) blockers.keepClear(f, &g.pos, g.bodyRadius(), false, area, g);
    } else if (separationShare(canDisplace(f), g.climb == null, 0.78)) |share| {
        const spacing = g.bodyRadius() + girth;
        const gap = if (f.landing()) @min(spacing, distXZ(f.pos, g.pos) + 7 * tick) else spacing;
        separate(&f.pos, &g.pos, gap, share, rule.gait == .float, false, area, g);
    }
}

pub fn threatens(g: *const Game, f: *const Foe, area: *arena.Arena) bool {
    if (f.kind == .mimic and f.state == .windup and f.using(mimic.Move, .reveal)) return false;
    return !f.buried() and (f.state == .chase or f.state == .crouch or f.state == .dash or f.state == .windup) and
        combat.radialReach(f.pos, g.pos, dodge_tip_range, area);
}

pub fn defeat(g: *Game, f: *Foe, area: *arena.Arena) void {
    if (g.state == .playing) g.traveler.fragments +|= if (f.brood) foe_model.Lantern.brood_fragments else f.tune().fragments;
    if (!f.brood) if (f.tune().drop_odds) |odds| if (g.traveler.stats.rollsDrop(odds, g.drop_luck.random())) {
        const pos = area.walkingPoint(f.pos);
        g.items.appendAssumeCapacity(.{ .pos = pos, .born = g.time, .dropped = true });
    };
    killFoe(g, f, area);
}

pub fn killFoe(g: *Game, f: *Foe, area: *arena.Arena) void {
    if (f.kind == .skeleton_warrior) f.velocity = zero;
    f.hp = 0;
    f.climb = null;
    if (f.tune().gait == .float) {
        bloat_model.rupture(f, &g.fx);
        game_surroundings.releaseGas(g, .poison, f.pos, area);
    } else {
        f.slain = 0;
        f.fate = g.fx.random().int(u32);
        g.fx.burst(switch (f.tune().fluid) {
            .blood, .toad_blood => .ember,
            else => fx.fluidKind(f.tune().fluid),
        }, f.pos.add(v(0, f.hop_height, 0)), zero, 12, 0.85);
    }
    if (f.kind == .mother_lantern) forsake(g, f, true, area);
    for (area.gates()) |gate| {
        const door = gate.fog orelse continue;
        const slot = door.mist.boss orelse continue;
        if (&g.foes[slot] == f) {
            area.clearDoors(slot);
            break;
        }
    }
}

pub fn hurtFoeFrom(g: *Game, i: usize, damage: u16, source: V, direct: bool, area: *arena.Arena) ?usize {
    const foe = &g.foes[i];
    const before = foe.hp;
    foe.wound(@floatFromInt(damage));
    if (direct) foe.staggerFromHit(before - foe.hp);
    return resolveWound(g, i, faceToward(source, foe.pos, foe.face), area);
}

pub fn resolveWound(g: *Game, i: usize, direction: V, area: *arena.Arena) ?usize {
    const foe = &g.foes[i];
    if (foe.hp == 0) {
        defeat(g, foe, area);
        return null;
    }
    return split(g, i, direction, area);
}

pub fn shedSpores(g: *Game) void {
    for (&g.foes) |*f| {
        if (f.hp == 0 or !f.tune().spores) continue;
        if (g.fx.random().float(f32) < 1.6 * tick) g.fx.burst(.spore, f.pos, zero, 1, 0.18 * f.tune().size);
    }
}

pub const split_reel: f32 = 0.4;

pub fn openSlot(g: *const Game, splitting: *const Foe, faded: bool, area: *const arena.Arena) ?usize {
    for (&g.foes, 0..) |*other, i| {
        if (other.hp != 0 or other == splitting or g.target == i or g.pending_foes.isSet(i) or area.guardsBoss(i)) continue;
        if (other.slain != null and (faded or other.tune().boss or other.kind == .corruptor)) continue;
        return i;
    }
    return null;
}

pub fn vacantSlot(g: *const Game, splitting: *const Foe, area: *const arena.Arena) ?usize {
    return openSlot(g, splitting, true, area) orelse openSlot(g, splitting, false, area);
}

pub fn fillSlot(g: *Game, index: usize, foe: Foe) void {
    g.foes[index] = foe;
    g.foe_trails[index].len = 0;
}

pub fn split(g: *Game, parent: usize, direction: V, area: *arena.Arena) ?usize {
    const f = &g.foes[parent];
    const next = f.kind.split() orelse return null;
    if (@as(u16, f.hp) * 2 >= f.max_hp) return null;
    const index = vacantSlot(g, f, area) orelse return null;
    f.kind = next;
    const remaining = f.hp;
    f.hp = @max(1, f.hp / 2);
    f.max_hp = f.hp;
    f.poise = .{};
    f.reel(split_reel);
    if (!f.state.disrupted()) f.state = .stagger;
    const across = calc.leftXZ(direction);
    const spread = 0.32 * f.tune().size;
    var half = f.*;
    half.hp = @max(1, remaining - f.hp);
    half.max_hp = half.hp;
    half.wound_damage = .{};
    f.pos = area.moveAlong(f.pos, across, spread);
    half.pos = area.moveAlong(half.pos, across, -spread);
    f.velocity = offset(offset(f.velocity, across, 2.6), direction, 1.2);
    half.velocity = offset(offset(half.velocity, across, -2.6), direction, 1.2);
    half.stride = f.stride + std.math.pi;
    fillSlot(g, index, half);
    g.current.struck.setValue(index, g.current.struck.isSet(parent));
    g.fx.burst(fx.fluidKind(f.tune().fluid), f.pos, zero, 14, 1.0);
    g.fx.burst(.spore, f.pos, zero, 8, 0.5);
    return index;
}

pub fn advanceFoe(g: *Game, f: *Foe, area: *arena.Arena) void {
    var peers = foe_ai.Peers{ .slots = &g.foes };
    stepFoe(g, f, area, &peers);
}

pub fn impAttack(g: *Game, f: *Foe, area: *arena.Arena) void {
    defer f.finishWindupIfDone();
    switch (imp.advance(f, prey(g), g.time, area, &g.fx)) {
        .none => {},
        .hit => |hit| receiveFoeHit(g, f, hit, area),
        .fireball => |at| {
            g.fireballs.append(.{ .flight = .{ .tip = at, .dir = f.face } }) catch return;
            g.fx.cinders(at, f.face.scale(1.65), 9, 1.26);
        },
        .breath => |damage| {
            game_harm.ignite(g, ailment_model.flame_buildup_per_second * tick);
            game_harm.loseHealth(g, damage);
            if (g.traveler.hp == 0) game_harm.die(g, area);
        },
    }
}

pub fn mimicAttack(g: *Game, f: *Foe, area: *arena.Arena) void {
    const before = f.attackProgress();
    if (mimic.strike(f, prey(g), g.time, area)) |hit| receiveFoeHit(g, f, hit, area);
    if (f.using(mimic.Move, .reveal) and before < mimic.burst_at and f.attackProgress() >= mimic.burst_at) {
        mimic.erupt(f, &g.fx);
        game_harm.groundImpact(g, .{ .at = f.pos, .strength = 0.76 });
    }
    f.finishWindupIfDone();
    if (f.state != .recover or !f.using(mimic.Move, .grab) or !game_harm.vulnerable(g) or g.climb != null) return;
    const blow = f.attack();
    if (!torsoStrike(f.pos, f.face, g.pos, blow.reach, blow.zone.arc, area)) return;
    const slot = foeSlot(g, f) orelse return;
    game_hero.halt(g);
    g.hazards.tear();
    game_attack.start(g, .stagger);
    g.current.grabbed_by = slot;
    g.current.timer = blow.recover;
    g.current.duration = blow.recover;
    f.velocity = zero;
    f.landed = true;
    game_harm.jolt(g, .{ .shake = 0.13, .low = 0.42, .high = 0.23 });
}

pub fn squeeze(g: *Game, f: *Foe, area: *arena.Arena) void {
    const before = f.recoverProgress();
    f.timer -= tick;
    g.current.timer = f.timer;
    const t = f.recoverProgress();
    if (before < mimic.crush_at and t >= mimic.crush_at) {
        game_harm.damageHealth(g, f.attack().damage, .squeeze);
        g.feel.flashFor(hurt_flash);
        g.fx.burstAt(.blood, g.pos.add(v(0, 1.17, 0)), f.face, 9, 0.83);
        game_harm.impact(g, .hurt);
        if (g.traveler.hp == 0) game_harm.die(g, area);
        if (g.grabber() == null) f.landed = false;
    }
    if (t >= mimic.let_go) {
        f.landed = false;
        g.endAction();
    }
}

pub fn stepFoe(g: *Game, f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
    const distance = distXZ(f.pos, g.pos);
    const t = f.tune();
    const idle_weight = f.idleBlend();
    defer f.idle_weight = calc.approach(idle_weight, if (f.state == .idle and !f.wander.active()) 1 else 0, 5 * tick, 2.5 * tick);
    foe_ai.tickCooldowns(f);
    f.indicators.advance();
    const regal = f.kind == .regal_slime;
    defer if (regal) slime_model.Regal.updateHealingGlow(f);
    if (f.hatch > 0 or f.disguised()) return;
    if (g.grabber()) |holder| {
        if (holder == f) return squeeze(g, f, area);
        if (distance < mimic.clearance and canDisplace(f) and !jointedBody(f) and !f.diving() and !f.burrowing() and combat.sameLevel(f.pos, g.pos)) {
            const away = calc.faceToward(g.pos, f.pos, f.face);
            f.pos = area.moveAlong(f.pos, away, @min(1.35 * tick, mimic.clearance - distance));
            if (f.state == .idle or f.state == .chase) return;
        }
    }
    if (f.kind == .mother_lantern) return advanceLantern(g, f, area, peers);
    if (f.kind == .corruptor) {
        if (corruptor.advance(f, prey(g), area, &g.fx)) {
            game_harm.hurt(g, corruptor.pulse.damage, area);
            game_harm.addPoison(g, environmental_poison, corruptor.poison_dose);
        }
        return;
    }
    const outside = foe_ai.trackLeash(f, g.pos);
    if (f.kind == .mimic and f.state == .returning) return mimic.close(f);
    const asleep = foe_ai.updateSleep(f, g.vision.night_weight > 0);
    const previous_face = f.face;
    defer if (f.kind == .great_twinned_toad) toad_ai.updateScuttle(f, previous_face);
    if (f.kind == .great_twinned_toad) toad_ai.watchFront(f, g.pos, area);
    if (foe_ai.climb(f, area)) return;
    if (f.centipede_motion) |*c| {
        centipede_ai.considerMending(f);
        if (c.burrow != .surface) return feelOutcome(g, f, centipede_ai.burrow(f, prey(g), area, g.luck.random(), &g.fx), area);
    }
    if (foe_ai.acquireTarget(f, g.pos, distance, outside, asleep, area) or asleep) return;
    if (f.kind == .sporeling) {
        const outcome = sporeling.advance(f, prey(g), peers, area, g.luck.random(), &g.fx);
        if (outcome.spores) game_surroundings.releaseGas(g, .spores, f.pos, area);
        if (outcome.hit) |hit| receiveFoeHit(g, f, hit, area);
        return;
    }
    if (regal and slime_model.Regal.advance(f, g.pos, distance, peers, area, g.luck.random())) return;
    if (t.gait == .float) switch (bloat_model.advance(f, g.pos, g.face, area, g.luck.random(), &g.fx)) {
        .use_shared_ai => {},
        .handled => return,
        .burst => return defeat(g, f, area),
    };
    switch (f.state) {
        .idle => wander(f, area, peers),
        .chase, .returning => {
            const goal = foe_ai.pursuitGoal(f, g.pos) orelse {
                if (f.centipede_motion) |*c| {
                    c.dive(false);
                    c.resting_dive = true;
                }
                return;
            };
            if (f.kind == .great_twinned_toad) return toad_ai.pursue(f, goal, area, g.luck.random(), &g.fx);
            if (f.kind == .mimic) return mimic.pursue(f, goal, area, &g.fx);
            if (f.centipede_motion != null) return centipede_ai.pursue(f, goal, g.pos, area, g.luck.random());
            foe_ai.groundChase(f, goal, g.pos, distance, area, g.luck.random(), &g.fx, g.time);
        },
        .windup => {
            if (f.kind == .twinned_centipede) return centipedeStrike(g, f, area);
            if (f.kind == .fire_imp) return impAttack(g, f, area);
            if (f.kind == .mimic) return mimicAttack(g, f, area);
            if (f.kind == .skeleton_warrior) return feelOutcome(g, f, warrior.advance(f, prey(g), area, &g.fx), area);
            if (f.kind == .great_twinned_toad) {
                feelOutcome(g, f, toad_ai.strike(f, prey(g), area, &g.fx), area);
                f.finishWindupIfDone();
                return;
            }
            const before = f.attackProgress();
            foe_ai.advanceWindup(f, g.pos, before, g.time, area);
            const b = f.attack();
            if (b.zone == .sweep and !f.landed and game_harm.vulnerable(g) and
                inArc(f.pos, f.face, g.pos, b.reach, b.zone.sweep) and
                golem_model.sweepContact(f.*, before, g.time, g.pos) and clearTorso(f.pos, g.pos, area))
            {
                f.landed = true;
                game_harm.receive(g, f, b.damage, area);
            }
            if (f.state == .windup and f.timer <= 0) {
                foe_ai.finishLunge(f, b);
                const hit = switch (b.zone) {
                    .pillar => golemSlam(g, f, b.damage, area, peers),
                    .arc => |cosine| torsoStrike(f.pos, f.face, g.pos, b.reach, cosine, area),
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
        },
        .crouch => foe_ai.advanceCrouch(f, g.pos, t.dash.?),
        .dash => advanceDash(g, f, t.dash.?, area),
        .recover, .stagger, .fallen => {
            f.timer -= tick;
            if (f.state == .recover and f.kind == .mimic and f.timer <= 0 and f.using(mimic.Move, .lash)) {
                return f.windUpMove(mimic.Move, .backhand);
            }
            if (f.state == .recover and f.kind == .skeleton_warrior and f.timer <= 0 and warrior.Move.of(f) == .cut) {
                return f.windUpMove(warrior.Move, .backhand);
            }
            if (f.state == .recover and f.kind == .great_twinned_toad and f.toadMove() == .topple) {
                if (toad_ai.thrash(f, prey(g), area, &g.fx)) |hit| game_harm.receiveHit(g, null, hit.damage, hit.away, hit.crushing, .{}, area);
            }
            if (f.timer > 0) return;
            if (f.kind == .great_twinned_toad and f.state == .recover) {
                if (f.double_slam) return f.windUp(foe_model.toadIndex(.second_slam));
                if (f.toadMove() == .topple) f.face = f.face.negate();
            }
            f.state = .chase;
        },
        .stunned => {},
    }
}

pub fn advanceLantern(g: *Game, f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
    f.ensureMotion(area);
    const outcome = lantern_ai.step(f, prey(g), &g.foes, area, g.luck.random(), &g.fx);
    if (outcome.tremor) |tremor| game_harm.groundImpact(g, tremor);
    if (outcome.quit) forsake(g, f, false, area);
    if (outcome.spit) |from| g.hazards.spit(from, g.pos, calc.between(g.luck.random(), 0, std.math.tau), lanternSource(g, f));
    if (outcome.brood != 0) {
        bear(g, f, outcome.brood, area);
        peers.invalidate();
    }
    if (outcome.threads) hangThreads(g, f, area);
    if (outcome.flash) {
        sufferFlash(g, f, area);
        if (f.lantern_motion.?.fury) crackRocks(g, f, area);
    }
    if (f.state == .windup and f.lanternMove() == .flash) game_harm.jolt(g, .{ .low = 0.3 * f.attackProgress() * g.beacon(f, area) });
    const struck = outcome.hit != null;
    if (outcome.hit) |hit| receiveFoeHit(g, f, hit, area);
    if (if (f.state == .windup) f.timer == 0 else struck) if (!lantern_ai.follows(f, g.pos)) f.finishWindup();
}

pub const thread_volley = 4;

pub fn foeSlot(g: *const Game, f: *const Foe) ?usize {
    for (&g.foes, 0..) |*foe, i| if (foe == f) return i;
    return null;
}

pub fn lanternSource(g: *const Game, f: *const Foe) hazard_model.Source {
    return .{ .slot = foeSlot(g, f) orelse foe_slots, .fitting = f.fitting };
}

pub fn hangThreads(g: *Game, f: *const Foe, area: *arena.Arena) void {
    g.hazards.hang(g.pos, thread_volley, .{ .pos = f.pos, .radius = mother_lantern.hole_radius + arena.actor_radius, .source = lanternSource(g, f) }, area, g.luck.random());
}

pub fn shedHatching(g: *Game, f: *const Foe, before: f32, after: f32) void {
    const rim = offset(f.pos, f.face, -0.45);
    for (larva.scuffs_at) |scuff| if (before < scuff and after >= scuff) g.fx.burst(.dust, rim, zero, 4, 0.5);
    if (before < larva.flop_at and after >= larva.flop_at) {
        g.fx.burst(.landing_dust, f.pos, zero, 6, 0.5);
        g.fx.burst(.hemolymph, f.pos, zero, 6, 0.6);
    }
    if (before < larva.shake_at and after >= larva.shake_at) g.fx.burstAt(.hemolymph, f.pos.add(v(0, 0.35, 0)), zero, 14, 0.9);
}

pub fn bear(g: *Game, mother: *const Foe, count: u8, area: *arena.Arena) void {
    const berths = 12;
    const girth = tuning(.larva).girth;
    const toward = calc.dirXZ(mother.pos, g.pos);
    const middle = calc.yawOf(toward) + calc.between(g.luck.random(), -0.2, 0.2);
    var left = count;
    for (0..berths) |i| {
        if (left == 0) return;
        const aside: f32 = @floatFromInt((i + 1) / 2);
        const angle = middle + std.math.tau / @as(f32, berths) * (if (i % 2 == 0) aside else -aside);
        const out = calc.heading(angle, 0);
        const at = area.walkingPoint(offset(mother.pos, out, mother_lantern.hole_radius + girth + 0.15));
        if (!area.fitsAt(at, girth) or distXZ(at, g.pos) < girth + arena.actor_radius + 0.3) continue;
        const slot = vacantSlot(g, mother, area) orelse return;
        var foe: Foe = .spawn(.larva, at);
        foe.face = out;
        foe.state = .chase;
        foe.hatch = larva.hatch_time + larva.hatch_lag * @as(f32, @floatFromInt(count - left));
        foe.brood = true;
        fillSlot(g, slot, foe);
        g.current.struck.unset(slot);
        left -= 1;
    }
}

pub fn forsake(g: *Game, mother: *const Foe, dead: bool, area: *arena.Arena) void {
    const slot = lanternSource(g, mother).slot;
    g.hazards.quench(slot);
    if (!dead and area.mendBoulders(.{ .slot = slot, .occupied = game_surroundings.boulderOccupants(g, area, true) })) game_rest.seatBud(g, area);
    for (&g.foes) |*other| {
        if (other.kind != .larva or other.hp == 0 or !lantern_ai.attends(mother, other) or !(dead or other.brood)) continue;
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
    const source = lanternSource(g, mother);
    var hit = lit.iterator(.{});
    while (hit.next()) |i| {
        const breakage = area.crackBoulderFrom(i, source);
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
    const seen = g.state == .playing and lantern_ai.seesHero(f, g.pos, area);
    g.feel.dazzle = if (seen) 1 else covered_dazzle;
    game_harm.jolt(g, .{ .shake = 0.3 * g.feel.dazzle, .low = 0.5 * g.feel.dazzle, .high = 0.6 * g.feel.dazzle });
    if (!seen) return;
    g.hazards.tear();
    const before = g.traveler.hp;
    game_harm.hurt(g, f.attack().damage, area);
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
        game_harm.hurt(g, @intCast((dose + max_hp - 1) / max_hp), area);
        g.fx.burst(.blood, g.pos, hit.away, 2, 0.45);
        game_harm.jolt(g, .{ .shake = 0.23, .high = 0.51 });
        return;
    }
    game_harm.receiveHit(g, f, hit.damage, hit.away, hit.crushing, hit.afflictions, area);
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
    peers.invalidate();
    return slamReaches(&slam, source.pos, g.pos, arena.actor_radius, area);
}

pub fn advanceDash(g: *Game, f: *Foe, dash: Dash, area: *arena.Arena) void {
    const damage = foe_ai.advanceDash(f, dash, g.pos, game_harm.vulnerable(g), area, g.luck.random(), &g.fx) orelse return;
    game_harm.receive(g, f, damage, area);
}

pub fn dazeFoe(g: *const Game, f: *Foe, amount: f32) void {
    f.dazeFor(amount, if (g.traveler.passives.hasCapstone(.earthshaker)) earthshaker_stun_scale else 1);
}
