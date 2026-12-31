const std = @import("std");
const map_items = @import("map_items.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const progression = @import("progression.zig");
const game_attack = @import("game_attack.zig");
const game_bodies = @import("game_bodies.zig");
const game_foes = @import("game_foes.zig");
const fx = @import("fx.zig");
const game_harm = @import("game_harm.zig");
const game_hook = @import("game_hook.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_rest = @import("game_rest.zig");
const game_robbery = @import("game_robbery.zig");
const game_surroundings = @import("game_surroundings.zig");
const hero_action = @import("hero_action.zig");
const world_file = @import("world.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const sim_time = @import("sim_time.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const hero_motion = @import("hero_motion.zig");
const mimic = @import("mimic.zig");
const script = @import("map_script.zig");

const Game = game.Game;
const Queue = game.Queue;
const Feel = game.Feel;
const Traveler = game.Traveler;
const Action = hero_action.Action;
const Charge = hero_action.Charge;
const Input = hero_action.Input;
const Jolt = game_harm.Jolt;
const Loot = map_items.Loot;
const Step = Game.Step;
const Tips = game.Tips;
const V = rl.Vector3;
const countDown = sim_time.countDown;
const BeltItem = @import("consumables.zig").BeltItem;
const Consumable = @import("consumables.zig").Consumable;
const death_hold = game.death_hold;
const distXZ = calc.distXZ;
const faceToward = calc.faceToward;
const fall_time = game.fall_time;
const offset = calc.offsetXZ;
pub const refused_kick = Jolt{ .high = 0.08 };
const sprint_rest: f32 = 0.55;
const stamina_flash_time = game.stamina_flash_time;
const tick = sim_time.tick;
const v = V.init;
pub const windrunner_cost_scale = hero_action.percentFactor(Capstone.windrunner_discount_percent, true);
const zero = calc.zero;
const Capstone = progression.Capstone;

pub fn beltCount(hero: *const Traveler, item: BeltItem) u16 {
    return switch (item) {
        .life => hero.life_flasks,
        .mana => hero.mana_flasks,
        else => hero.pouch.count(item.consumable().?),
    };
}

pub fn hasManaFlask(hero: *const Traveler) bool {
    return hero.flask_capacity >= progression.mana_flask_capacity;
}

pub fn leastLifeFlasks(hero: *const Traveler) u8 {
    return if (hero.hasManaFlask()) 0 else hero.flask_capacity;
}

fn beginUse(g: *Game) bool {
    const hero = &g.traveler;
    const item = hero.belt.current() orelse return false;
    if (switch (item) {
        .life => hero.life_flasks == 0 or hero.hp >= hero.stats.maxHp(),
        .mana => hero.mana_flasks == 0 or hero.mana >= hero.stats.maxMana(),
        else => hero.usableItems(item.consumable().?) == 0,
    }) return false;
    game_attack.beginAction(g, .drink, .empty, false, null);
    g.drinking = item;
    return true;
}

pub fn finishUse(g: *Game, item: BeltItem) void {
    switch (item) {
        .life => {
            g.traveler.life_flasks -= 1;
            g.traveler.hp +|= hero_action.flask_heal;
            game_harm.clampLife(&g.traveler);
        },
        .mana => {
            const max = g.traveler.stats.maxMana();
            g.traveler.mana_flasks -= 1;
            g.traveler.mana = @min(max, g.traveler.mana + max * hero_action.flask_mana_fraction);
        },
        else => {
            if (!g.traveler.useItems(item.consumable().?, 1)) return;
            if (item == .cracked_fragment) return;
        },
    }
    @import("sound_bank.zig").emit(.drink);
    healBurst(&g.fx, g.pos);
    game_harm.jolt(&g.feel, .{ .high = 0.15 });
}

pub fn healBurst(effects: *fx.Effects, at: V) void {
    effects.burst(.heal, at, zero, 14, 0.65);
}

pub fn interruptAction(g: *Game) void {
    g.endAction();
    g.current.chain = 0;
    halt(g);
}

pub fn halt(g: *Game) void {
    g.turn_goal = null;
    g.velocity = zero;
    g.guard = false;
    g.queue.clear();
}

pub fn think(g: *Game, comptime thought: *const script.Line) void {
    @import("sound_bank.zig").emit(.inspect);
    say(g, thought);
}

pub fn say(g: *Game, comptime line: *const script.Line) void {
    g.holdForScript();
    g.script.openStandalone(line);
}

pub fn warnStamina(feel: *Feel) void {
    refuse(feel, &feel.stamina_flash, .{ .low = 0.17, .high = 0.19 });
}

pub fn refuse(feel: *Feel, flash: *f32, kick: Jolt) void {
    flash.* = stamina_flash_time;
    game_harm.jolt(feel, kick);
}

pub fn acquire(hero: *Traveler, loot: Loot) void {
    for (Loot.items) |item| {
        const count = loot.count(item);
        if (count == 0) continue;
        const gained = switch (item) {
            .empty_flask => flask: {
                const before = hero.flask_capacity;
                const had_mana_flask = hero.hasManaFlask();
                hero.flask_capacity +|= count;
                if (!had_mana_flask and hero.hasManaFlask()) hero.belt.add(.mana);
                const added = hero.flask_capacity - before;
                hero.flask_life += added;
                break :flask added;
            },
            .arrows => arrows: {
                const before = hero.arrows;
                hero.arrows +|= count;
                break :arrows hero.arrows - before;
            },
            inline else => |tag| gain: {
                if (comptime tag.consumable()) |kind| break :gain hero.pouch.add(kind, count);
                switch (comptime tag.gear().?) {
                    .weapon => |weapon| hero.gear_access = hero.gear_access.unlock(weapon),
                    .armor => |piece| hero.outfit.collect(piece),
                    .ring => |ring| hero.rings.collect(ring),
                    .scroll => |spell| hero.scrolls.collect(spell),
                }
                break :gain count;
            },
        };
        if (gained == 0) continue;
        if (!hero.loot_notices.seen.contains(item)) switch (item) {
            inline else => |tag| if (@hasField(Tips, @tagName(tag))) {
                @field(hero.tips, @tagName(tag)) = .{ .active = true };
            },
        };
        hero.loot_notices.gain(item, gained);
    }
    if (loot.note) |note| if (hero.notes.collect(note)) hero.loot_notices.gainNote(note);
}

pub fn usableItems(hero: *const Traveler, item: Consumable) u16 {
    if (item == .murkberry and !hero.ailments.poison.active()) return 0;
    return hero.pouch.usable(item, hero.fragments);
}

pub fn useItems(hero: *Traveler, item: Consumable, count: u16) bool {
    if (count == 0 or count > hero.usableItems(item)) return false;
    switch (item) {
        .cracked_fragment => hero.fragments += count * item.fragments(),
        .murkberry => hero.ailments.poison = .{},
    }
    hero.pouch.remove(item, count);
    if (hero.pouch.count(item) == 0) {
        hero.belt.remove(.of(item));
    }
    return true;
}

pub fn collectChestLoot(g: *Game, i: usize) void {
    const c = &g.chests.slice()[i];
    if (c.opened == null or c.collected != null) return;
    @import("sound_bank.zig").emit(.take_chest_loot);
    c.collected = g.time;
    acquire(&g.traveler, c.at.loot);
}

pub fn interact(g: *Game, area: *arena.Arena, map: ?*const world_file.World) void {
    switch (g.reachable(area) orelse return) {
        .crystalline_bud => {
            @import("sound_bank.zig").emit(.reclaim_bud);
            const bud = g.traveler.bud.?;
            g.traveler.fragments +|= bud.fragments;
            g.fading_bud = crystalline_bud.Fade.start(bud, g.time, true);
            g.traveler.bud = null;
        },
        .item => |i| {
            const pickup = &g.items.slice()[i];
            @import("sound_bank.zig").emit(.pickup);
            pickup.collected = g.time;
            acquire(&g.traveler, pickup.loot);
        },
        .chest => |i| {
            @import("sound_bank.zig").emit(.open_chest);
            g.chests.slice()[i].opened = g.time;
            if (map) |w| g.script.chestOpened(w, i, .{ .hero = g, .area = area });
        },
        .chest_item => |i| collectChestLoot(g, i),
        .mimic => |i| g.foes[i].windUpMove(mimic.Move, .reveal),
        .crystal => |i| game_rest.sit(g, i, area),
        .cave => |i| {
            @import("sound_bank.zig").emit(.enter_cave);
            g.cave_request = i;
        },
        .inspect_vines => think(g, &script.vines_thought),
        .gate => |i| {
            @import("sound_bank.zig").emit(.open_gate);
            area.openGate(i);
        },
        .fog_door => |pass| {
            @import("sound_bank.zig").emit(.cross_fog);
            g.crossing = .{ .gate = pass.gate, .from = g.pos, .to = pass.to };
            halt(g);
            g.aimAt(calc.dirXZ(g.pos, pass.to));
        },
        .ladder => |climb| {
            @import("sound_bank.zig").emit(.climb_ladder);
            g.climb = climb;
            g.climb_shift = calc.zero;
            halt(g);
            const ladder = area.groundMap().ladders.constSlice()[climb.ladder];
            g.climb_mount = g.pos.subtract(ladder.endpoint(if (climb.up) .foot else .top));
            g.aimAt(v(ladder.dx, 0, ladder.dz));
        },
        .inspect_gate => think(g, &script.gate_thought),
        .inspect_ricochet_stone => think(g, &script.ricochet_thought),
        .inspect_hook_pole => think(g, &script.hook_thought),
        .unlit_hook_pole => think(g, &script.dark_hook_thought),
        .inspect_brazier, .inspect_torch => think(g, &script.unlit_thought),
        .drop_ladder => |i| {
            const ladder = area.groundMap().ladders.constSlice()[i];
            g.velocity = zero;
            g.aimAt(v(-ladder.dx, 0, -ladder.dz));
            @import("sound_bank.zig").emit(.drop_ladder);
            area.dropLadder(i);
        },
        .bridge => |i| {
            const gear = g.attackGear();
            const kind = (gear.item.attack() orelse return think(g, &script.bridge_thought)).kind;
            g.queue.clear();
            g.velocity = zero;
            g.aimAt(faceToward(g.pos, area.bridges()[i].root, g.face));
            if (kind == .melee) game_attack.beginAction(g, .heavy, gear.item, gear.left, null) else game_attack.beginAction(g, .heavy, .sword, false, null);
            g.current.bridge_chop = i;
            g.current.borrowed = kind != .melee;
        },
        .hook_pole => |i| game_hook.fireAt(g, i, area),
    }
}

// False ends the tick.
pub fn advanceUpright(g: *Game, input: Input, step: *Step, area: *arena.Arena) bool {
    if (g.state == .dead) {
        game_projectiles.advanceProjectiles(g, step.before, area, false);
        game_surroundings.advanceGas(g, area, false);
        if (!game_robbery.advance(g)) g.death_age = @min(fall_time + death_hold, g.death_age + tick);
        return false;
    }
    if (g.resting != null) {
        game_projectiles.advanceProjectiles(g, step.before, area, false);
        game_surroundings.advanceGas(g, area, false);
        game_rest.advanceRest(g, input, area);
        return false;
    }
    if (g.traveler.tips.damage.delay_ticks) |delay| {
        g.traveler.tips.damage.delay_ticks = delay -| 1;
        if (delay <= 1 and g.current.action != .stagger) {
            g.traveler.tips.damage.delay_ticks = null;
            g.traveler.tips.damage.seen = true;
            g.traveler.tips.damage.active = true;
            return false;
        }
    }
    return true;
}

pub fn struggle(g: *Game, input: Input) Input {
    if (!g.hazards.rooted()) return input;
    g.velocity = zero;
    if (input.requestedAction() != .idle or input.guard_pressed or input.interact or input.use_item) {
        g.hazards.struggle();
        game_harm.jolt(&g.feel, .{ .shake = 0.05, .low = 0.2, .high = 0.3 });
    }
    return .{
        .aim = input.facingDirection(),
        .guard = input.guard,
        .heavy_held = input.heavy_held,
        .toggle_lock = input.toggle_lock,
        .switch_part = input.switch_part,
        .cycle_target = input.cycle_target,
        .flick_target = input.flick_target,
        .cycle_item = input.cycle_item,
        .first_item = input.first_item,
    };
}

pub fn advanceInteraction(g: *Game, input: Input, area: *arena.Arena, map: ?*const world_file.World) bool {
    if (input.interact and g.climb == null) {
        interact(g, area, map);
        if (g.climb != null or g.crossing != null) {
            g.advanceTurn();
            return false;
        }
    }
    return g.resting == null and g.cave_request == null and !g.script.engaged();
}

pub const Intent = struct { request: Action, aim: V, locked_aim: ?V };

pub fn readIntent(g: *Game, input: Input, step: *Step, area: *arena.Arena) Intent {
    if (input.first_item) g.traveler.belt.first() else if (input.cycle_item) g.traveler.belt.cycle();
    game_foes.shedSpores(g.foes, &g.fx);
    countDown(&g.traveler.rest);
    const released_queue = ageQueue(&g.queue, input);
    countDown(&g.current.chain);
    g.refreshTarget(area);
    if (g.target) |target| step.lock = .{ .target = target, .hero = g.pos, .at = g.sight().position(target) };
    if (input.toggle_lock) {
        g.setTarget(if (g.target == null) g.sight().nearestTarget(area) else null);
    } else if (g.target) |target| {
        if (input.switch_part) if (g.lockedFoe()) |i| if (g.foes[i].lantern_motion != null) {
            g.target_tail = !g.target_tail;
        };
        if (input.cycle_target != 0) {
            g.setTarget(g.sight().switchTarget(target, input.cycle_target > 0, area));
        } else if (input.flick_target) |direction| {
            g.setTarget(g.sight().flickTarget(target, direction, area));
        }
    }
    const locked_aim = g.lockedFacing(g.aimFacing());
    if ((input.swap_weapon or input.swap_left) and g.canSwapEquipment()) {
        var loadout = g.traveler.loadout;
        if (input.swap_weapon) loadout.cycle(.right);
        if (input.swap_left) loadout.cycle(.left);
        if (!std.meta.eql(loadout, g.traveler.loadout)) g.editLoadout(loadout);
    }
    return .{ .request = queueRequest(g, input, locked_aim, released_queue), .aim = locked_aim orelse input.facingDirection(), .locked_aim = locked_aim };
}

pub fn ageQueue(queue: *Queue, input: Input) ?Charge.Source {
    countDown(&queue.time);
    if (queue.time == 0 and queue.action != .idle) queue.clear();
    if (queue.charge) |*charge| if (charge.phase == .drawing and charge.released(input)) {
        charge.phase = .committed;
        if (charge.releaseAim(input)) |aim| queue.direction = calc.directionOrFacing(aim, queue.direction);
        return charge.source;
    };
    return null;
}

pub fn queueRequest(g: *Game, input: Input, locked_aim: ?V, released_queue: ?Charge.Source) Action {
    var request = input.requestedAction();
    var charge_source: ?Charge.Source = if (request == .heavy) .heavy else null;
    var gear = g.attackGear();
    if (request == .parry) {
        if (g.traveler.loadout.leftHeavy()) |weapon_item| {
            gear = .{ .item = weapon_item, .left = true };
            request = .heavy;
        } else if (!g.canGuard()) {
            request = .idle;
        }
    }
    if (request == .idle) if (g.offHandAttack(input)) |off_hand| {
        gear = off_hand;
        request = .swing;
        charge_source = .off_hand;
    };
    if (request == .swing or request == .heavy) {
        const attack = gear.item.attack() orelse return .idle;
        request = Action.forAttack(attack, request == .heavy);
    }
    if (request == .idle or (request == .parry and g.climb != null)) return request;
    g.queue.action = request;
    g.queue.charge = if (request == .charged_shot or request == .cast)
        (if (charge_source) |source| .{ .source = source } else null)
    else
        null;
    g.queue.weapon = gear.item;
    g.queue.left = gear.left;
    g.queue.warned = false;
    g.queue.time = if (request == .swing and g.current.action == .swing) g.current.timer + hero_action.queue_window else hero_action.queue_window;
    var free_direction = if (input.combat_press) |press| press.direction else input.combatDirection();
    if (g.queue.charge) |*charge| {
        const current_owns_release = if (g.current.charge) |current| current.source == charge.source and current.phase != .committed else false;
        const release_aim = if (current_owns_release or released_queue == charge.source) null else charge.releaseAim(input);
        if (!charge.held(input) or (charge.source == .off_hand and release_aim != null)) {
            charge.phase = .committed;
            if (release_aim) |aim| free_direction = calc.directionOrFacing(aim, free_direction);
        }
    }
    const directional_roll = if (input.combat_press) |press| press.moving_roll else input.movingRoll();
    g.queue.direction = if (directional_roll) free_direction else locked_aim orelse free_direction;
    return request;
}

pub fn braceForSprint(g: *Game, input: Input) void {
    g.guard = g.canGuard() and g.climb == null and g.current.action == .idle and input.guardActive();
    if (g.traveler.stamina <= 0) g.traveler.sprint_exhausted = true;
    if (g.traveler.stamina >= hero_action.sprint_recovery) g.traveler.sprint_exhausted = false;
    const denied_run = g.current.action == .idle and input.run and !g.guard and g.traveler.sprint_exhausted and input.moving();
    if (denied_run and !g.sprint_denied) {
        g.traveler.rest = 0;
        warnStamina(&g.feel);
    }
    g.sprint_denied = denied_run;
}

pub fn actOn(g: *Game, input: Input, intent: Intent, step: *Step, area: *arena.Arena) Input {
    var action_input = input;
    if (g.climb) |*c| {
        if (input.move.z != 0) {
            c.up = input.move.z < 0;
            var heading = g.aimFacing();
            if (area.climbStep(c, &g.pos, &heading, tick)) {
                g.climb = null;
            } else {
                const l = area.groundMap().ladders.constSlice()[c.ladder];
                const remaining = l.high - g.pos.y;
                g.climb_mount = g.climb_mount.moveTowards(calc.zero, tick * 4);
                const cross = calc.ease(remaining, 0.44, 0);
                const lift = remaining * calc.ease(remaining, 0.77, 0.33);
                g.climb_shift = l.endpoint(.top).subtract(g.pos).scale(cross);
                g.climb_shift.y = lift;
                g.climb_shift = g.climb_shift.add(g.climb_mount);
            }
            g.aimAt(heading);
        }
        return action_input;
    }
    if (g.current.action != .idle and g.current.action != .drink) return action_input;
    g.aimAt(intent.aim);
    if (g.current.action == .drink and g.actionProgress() >= hero_action.drink_commit) return action_input;
    refuseUnpaidQueue(g);
    const reeling = g.queue.action == .hook and g.hook != null;
    if (g.queue.action != .idle and !reeling and g.traveler.stamina >= game_attack.cost(&g.traveler, g.queue.action, g.queue.weapon)) {
        const attack_direction = if (g.queue.action == .roll) g.queue.direction else intent.locked_aim orelse g.queue.direction;
        g.aimAt(attack_direction);
        game_attack.startWith(g, g.queue.action, g.queue.weapon, g.queue.left, g.queue.charge);
        action_input.heavy_release_aim = null;
        action_input.guard_release_aim = null;
        g.queue.clear();
    } else if (g.current.action == .idle and !(input.use_item and beginUse(g))) {
        walk(g, input, step, area);
    }
    return action_input;
}

pub fn refuseUnpaidQueue(g: *Game) void {
    if (g.queue.action.shot() != null and g.traveler.arrows == 0) {
        refuse(&g.feel, &g.feel.dry_bow, refused_kick);
        g.queue.clear();
    }
    const bolts_full = g.traveler.memorized == .firebolt and g.firebolts.len == g.firebolts.capacity();
    if (g.queue.action == .cast and (g.traveler.memorized == null or g.traveler.mana < game_attack.castManaCost(&g.traveler) or bolts_full)) {
        refuse(&g.feel, &g.feel.mana_flash, refused_kick);
        g.queue.clear();
    }
    if (g.queue.action != .idle and g.traveler.stamina < game_attack.cost(&g.traveler, g.queue.action, g.queue.weapon) and !g.queue.warned) {
        g.traveler.rest = 0;
        warnStamina(&g.feel);
        g.queue.warned = true;
    }
}

pub fn walk(g: *Game, input: Input, step: *Step, area: *arena.Arena) void {
    const movement = g.traveler.stats.factor(.move_speed);
    const velocity = input.moveVelocity(.{ .guarding = g.guard, .can_run = !g.traveler.sprint_exhausted }).scale(movement);
    const next = game_bodies.moveHero(g, g.pos, offset(g.pos, velocity, tick), area);
    if (input.run and !g.guard and !g.traveler.sprint_exhausted) {
        const distance = distXZ(g.pos, next);
        if (distance > arena.touch_eps) {
            const per_distance = (hero_action.run_cost / hero_motion.sprint_speed) * g.traveler.stats.factor(.sprint_cost) / movement;
            const windrunner = g.traveler.passives.hasCapstone(.windrunner);
            const cost_scale: f32 = if (windrunner) windrunner_cost_scale else 1;
            g.traveler.stamina = @max(0, g.traveler.stamina - distance * per_distance * cost_scale);
            step.sprinted = true;
            g.traveler.rest = if (windrunner) 0 else sprint_rest;
        }
    }
    g.pos = next;
    step.walking = input.moving();
}

pub fn recover(g: *Game, request: Action, sprinted: bool) void {
    if (g.traveler.rest == 0 and !sprinted) {
        const slowed = g.guard and !g.traveler.passives.hasCapstone(.bastion);
        g.traveler.stamina = @min(g.traveler.stats.maxStamina(), g.traveler.stamina + g.traveler.stats.staminaRegen(slowed) * tick);
    }
    if ((g.current.action != .cast and request != .cast) or g.traveler.passives.hasCapstone(.wellspring)) {
        g.traveler.mana = @min(g.traveler.stats.maxMana(), g.traveler.mana + g.traveler.stats.manaRegen() * tick);
    }
    game_harm.regenerateLife(&g.traveler);
}
