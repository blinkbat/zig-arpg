const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const game_bodies = @import("game_bodies.zig");
const game_harm = @import("game_harm.zig");
const hero_action = @import("hero_action.zig");
const rest_model = @import("rest.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const crystal_model = @import("crystal.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const play_camera = @import("play_camera.zig");
const progression = @import("progression.zig");
const sim_time = @import("sim_time.zig");

const Game = game.Game;
const Input = hero_action.Input;
const Respawn = rest_model.Respawn;
const Stats = hero_action.Stats;
const Traveler = game.Traveler;
const V = rl.Vector3;
const faceToward = calc.faceToward;
const offset = calc.offsetXZ;
const sit_time = rest_model.sit_time;
const terrain = arena.terrain;
const tick = sim_time.tick;
const v = V.init;

pub fn atCrystal(g: *const Game) bool {
    const rest = g.resting orelse return false;
    return rest.listening();
}

pub fn canAllocatePassive(g: *const Game, id: progression.NodeId) bool {
    return atCrystal(g) and g.traveler.passives.canTake(id, g.traveler.fragments);
}

pub fn canRefundPassive(g: *const Game, id: progression.NodeId) bool {
    return atCrystal(g) and g.traveler.passives.canRefund(id);
}

pub fn allocatePassive(g: *Game, id: progression.NodeId) bool {
    if (!atCrystal(g) or !g.traveler.passives.take(id, &g.traveler.fragments)) return false;
    refreshStats(&g.traveler);
    return true;
}

pub fn refundPassive(g: *Game, id: progression.NodeId) bool {
    if (!atCrystal(g) or !g.traveler.passives.refund(id)) return false;
    refreshStats(&g.traveler);
    return true;
}

pub fn memorize(g: *Game, spell: ?progression.Spell) bool {
    if (!atCrystal(g)) return false;
    g.traveler.memorized = spell;
    return true;
}

pub fn leaveCrystal(g: *Game) void {
    if (!atCrystal(g)) return;
    const r = &g.resting.?;
    r.rising = r.age;
}

pub fn restCurtain(g: *const Game) f32 {
    return if (g.resting) |r| r.curtain() else 0;
}

pub fn crystalCloseUp(g: *const Game) bool {
    return if (g.resting) |r| r.closeUp() else false;
}

pub fn portrait(g: *const Game) ?play_camera.Portrait {
    return if (crystalCloseUp(g)) g.resting.?.view() else null;
}

pub fn veiledInCloseUp(g: *const Game, slot: usize, area: *const arena.Arena) bool {
    return crystalCloseUp(g) and area.guardsBoss(slot);
}

pub fn allotFlasks(g: *Game, life: u8) bool {
    if (!atCrystal(g) or life > progression.flask_pool) return false;
    g.traveler.flask_life = life;
    refillFlasks(&g.traveler);
    return true;
}

pub fn refillFlasks(hero: *Traveler) void {
    hero.life_flasks = hero.flask_life;
    hero.mana_flasks = progression.flask_pool - hero.flask_life;
}

pub fn refreshStats(hero: *Traveler) void {
    hero.stats = Stats.fromTree(hero.passives);
    hero.hp = @min(hero.hp, hero.stats.maxHp());
    hero.stamina = @min(hero.stamina, hero.stats.maxStamina());
    hero.mana = @min(hero.mana, hero.stats.maxMana());
}

pub fn refillResources(hero: *Traveler) void {
    hero.hp = hero.stats.maxHp();
    hero.poise = .{};
    game_harm.clearLifeRecovery(hero);
    hero.last_stand_grace = 0;
    hero.stamina = hero.stats.maxStamina();
    hero.mana = hero.stats.maxMana();
}

pub fn replenish(hero: *Traveler) void {
    refillResources(hero);
    refillFlasks(hero);
    hero.last_stand_spent = false;
}

pub fn character(g: *const Game) progression.Character {
    return .{ .fragments = g.traveler.fragments, .loadout = g.configuredLoadout(), .tree = g.traveler.passives, .memorized = g.traveler.memorized, .gear_access = g.traveler.gear_access, .outfit = g.traveler.outfit, .pouch = g.traveler.pouch, .flask_life = g.traveler.flask_life };
}

pub fn restoreCharacter(g: *Game, saved: progression.Character) void {
    g.traveler.fragments = saved.fragments;
    g.traveler.loadout = saved.loadout;
    g.pending_loadout = null;
    g.traveler.gear_access = saved.gear_access;
    g.traveler.outfit = saved.outfit;
    g.traveler.pouch = saved.pouch;
    g.traveler.passives = saved.tree;
    g.traveler.memorized = saved.memorized;
    g.traveler.flask_life = @min(saved.flask_life, progression.flask_pool);
    g.snapHeldItems();
    refreshStats(&g.traveler);
    replenish(&g.traveler);
}

pub fn sit(g: *Game, i: usize, area: *arena.Arena) void {
    const foot = g.crystals.constSlice()[i].at.site().foot;
    const toward = faceToward(foot, g.pos, g.face);
    var candidate = game_bodies.moveHero(g, g.pos, offset(v(foot.x, g.pos.y, foot.z), toward, crystal_model.seat_gap), area);
    candidate.y = area.walkingHeight(candidate);
    const seat = if (@abs(candidate.y - g.pos.y) <= terrain.stride_reach)
        candidate
    else
        area.walkingPoint(g.pos);
    g.resting = .{ .crystal = i, .from = g.pos, .seat = seat, .face_from = g.face, .face_to = g.face };
    setCrystalSeat(g, seat, area);
    g.holdForScript();
}

pub fn setCrystalSeat(g: *Game, seat: V, area: *arena.Arena) void {
    const r = &g.resting.?;
    const crystal = &g.crystals.constSlice()[r.crystal].at;
    const foot = crystal.site().foot;
    r.seat = seat;
    r.face_to = faceToward(seat, foot, r.face_to);
    r.portrait = rest_model.portraitOf(seat, v(foot.x, seat.y, foot.z), area);
    g.respawn = .{ .pos = seat, .face = r.face_to, .crystal_name = crystal.name };
}

pub fn resetEncounterObstacles(area: *arena.Arena) void {
    area.resetFogDoors();
    area.resetFires();
    _ = area.mendBoulders(null);
    area.resetKegs();
}

pub fn repairCrystalSeat(g: *Game, area: *arena.Arena) void {
    const r = &g.resting.?;
    if (area.fitsAt(r.seat, arena.actor_radius)) return;
    const seat = area.playtestStartNear(r.seat) orelse return;
    setCrystalSeat(g, seat, area);
    g.pos = seat;
    g.face = r.face_to;
}

pub fn renew(g: *Game, area: *arena.Arena) void {
    const r = &g.resting.?;
    r.renewed = true;
    replenish(&g.traveler);
    g.traveler.ailments = .{};
    resetEncounterObstacles(area);
    repairCrystalSeat(g, area);
    returnFoes(g, area);
}

pub fn returnFoes(g: *Game, area: *arena.Arena) void {
    g.gas = @splat(.{});
    g.hazards = .{};
    g.fungi = .{};
    var i = g.items.len;
    while (i > 0) {
        i -= 1;
        if (g.items.constSlice()[i].dropped) _ = g.items.swapRemove(i);
    }
    g.placeLiveFoes(area);
    seatBud(g, area);
}

pub fn advanceRest(g: *Game, input: Input, area: *arena.Arena) void {
    const r = &g.resting.?;
    r.age += tick;
    if (r.rising) |began| {
        if (r.age - began >= rest_model.leave_time) g.resting = null;
        return;
    }
    const settle = calc.ease(r.age, 0, sit_time * rest_model.settle_share);
    g.pos = rl.math.vector3Lerp(r.from, r.seat, settle);
    g.face = calc.directionOrFacing(rl.math.vector3Lerp(r.face_from, r.face_to, settle), r.face_to);
    if (!r.listening()) return;
    if (!r.renewed) renew(g, area);
    if (input.interact or input.moving() or input.requestedAction() != .idle or g.offHandAttack(input) != null) r.rising = r.age;
}

pub fn kindleCrystals(crystals: []rest_model.Crystal, resting: ?rest_model.Rest) void {
    const lit: ?usize = if (resting) |r| (if (r.rising == null) r.crystal else null) else null;
    for (crystals, 0..) |*c, i| {
        c.glow = calc.approach(c.glow, if (lit == i) 1 else 0, tick / rest_model.dim_time, tick / rest_model.kindle_time);
    }
}

pub fn rise(g: *Game, area: *arena.Arena) void {
    resetEncounterObstacles(area);
    const initial = Respawn.start(area);
    const spot = (if (g.respawn) |saved| saved.clear(area) else null) orelse
        initial.clear(area) orelse Respawn{ .pos = area.nearestGround(initial.pos) orelse initial.pos, .face = initial.face };
    const loadout = g.configuredLoadout();
    resetFields(g, persists_death);
    resetFields(&g.traveler, traveler_persists_death);
    g.standAt(spot.pos, spot.face, !area.fitsAt(spot.pos, arena.actor_radius));
    refillResources(&g.traveler);
    refillFlasks(&g.traveler);
    g.traveler.loadout = loadout;
    g.snapHeldItems();
    for (g.crystals.slice()) |*c| c.glow = 0;
    returnFoes(g, area);
}

pub fn localBud(g: *const Game) ?crystalline_bud.Bud {
    const bud = g.traveler.bud orelse return null;
    return if (!bud.waiting and bud.isOn(g.map_name)) bud else null;
}

pub fn seatBud(g: *Game, area: *const arena.Arena) void {
    const bud = if (g.traveler.bud) |*b| b else return;
    if (!bud.isOn(g.map_name)) return;
    const spot = crystalline_bud.seat(area, &g.foes, bud.pos);
    if (bud.waiting or spot == null) bud.born = g.time;
    bud.waiting = spot == null;
    if (spot) |pos| bud.pos = pos;
}

pub const persists_death = [_]FieldOf(Game){ .traveler, .items, .chests, .crystals, .caves, .respawn, .map_name, .fading_bud, .drop_luck, .birds, .rats, .campers, .schools, .pending_birds, .pending_rats, .pending_schools, .luck, .vision, .time, .weather, .local_weather, .fx, .script };

pub const traveler_persists_death = [_]FieldOf(Traveler){ .bud, .loot_notices, .tips, .arrows, .loadout, .gear_access, .outfit, .pouch, .lantern, .selected_flask, .passives, .memorized, .stats, .flask_life, .last_stand_spent };

pub fn FieldOf(comptime T: type) type {
    @setEvalBranchQuota(10_000);
    return std.meta.FieldEnum(T);
}

pub fn resetFields(target: anytype, comptime kept: anytype) void {
    const Field = FieldOf(@TypeOf(target.*));
    inline for (std.meta.fields(@TypeOf(target.*))) |field| {
        if (comptime std.mem.indexOfScalar(Field, &kept, @field(Field, field.name)) != null) continue;
        @field(target, field.name) = field.defaultValue().?;
    }
}
