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
const Rings = @import("rings.zig").Rings;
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
    @import("sound_bank.zig").emit(.learn_passive);
    refreshStats(&g.traveler);
    return true;
}

pub fn refundPassive(g: *Game, id: progression.NodeId) bool {
    if (!atCrystal(g) or !g.traveler.passives.refund(id)) return false;
    @import("sound_bank.zig").emit(.refund_passive);
    refreshStats(&g.traveler);
    return true;
}

pub fn memorize(g: *Game, spell: ?progression.Spell) bool {
    if (!atCrystal(g)) return false;
    if (spell) |s| if (!g.traveler.scrolls.owns(s)) return false;
    @import("sound_bank.zig").emit(.memorize_spell);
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
    if (!atCrystal(g) or life < g.traveler.leastLifeFlasks() or life > g.traveler.flask_capacity) return false;
    g.traveler.flask_life = life;
    refillFlasks(&g.traveler);
    return true;
}

pub fn refillFlasks(hero: *Traveler) void {
    hero.life_flasks = hero.flask_life;
    hero.mana_flasks = hero.flask_capacity - hero.flask_life;
}

pub fn refreshStats(hero: *Traveler) void {
    hero.stats = Stats.from(hero.passives, hero.rings);
    game_harm.clampLife(hero);
    hero.stamina = @min(hero.stamina, hero.stats.maxStamina());
    hero.mana = @min(hero.mana, hero.stats.maxMana());
}

pub fn editRings(hero: *Traveler, rings: Rings) void {
    hero.rings = rings;
    refreshStats(hero);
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

const character_fields = std.EnumArray(FieldOf(progression.Character), FieldOf(Traveler)).init(.{
    .fragments = .fragments,
    .loadout = .loadout,
    .tree = .passives,
    .memorized = .memorized,
    .scrolls = .scrolls,
    .gear_access = .gear_access,
    .outfit = .outfit,
    .rings = .rings,
    .pouch = .pouch,
    .ammo = .ammo,
    .ice_arrows = .ice_arrows,
    .notes = .notes,
    .bestiary = .bestiary,
    .belt = .belt,
    .flask_capacity = .flask_capacity,
    .flask_life = .flask_life,
});

pub fn character(g: *const Game) progression.Character {
    var saved: progression.Character = undefined;
    inline for (comptime std.enums.values(FieldOf(progression.Character))) |field| {
        const name = comptime @tagName(character_fields.get(field));
        @field(saved, @tagName(field)) = if (field == .loadout) g.configuredLoadout() else @field(g.traveler, name);
    }
    return saved;
}

pub fn restoreCharacter(g: *Game, saved: progression.Character) void {
    inline for (comptime std.enums.values(FieldOf(progression.Character))) |field| {
        const name = comptime @tagName(character_fields.get(field));
        @field(g.traveler, name) = @field(saved, @tagName(field));
    }
    g.pending_loadout = null;
    g.traveler.flask_life = std.math.clamp(saved.flask_life, g.traveler.leastLifeFlasks(), saved.flask_capacity);
    if (!g.traveler.hasManaFlask()) g.traveler.belt.remove(.mana);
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
    @import("sound_bank.zig").emit(.sit_at_crystal);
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
    g.traveler.rested = true;
}

pub fn resetEncounterObstacles(area: *arena.Arena) void {
    area.resetFogDoors(false);
    area.resetFires();
    _ = area.mendBoulders(null);
    area.resetProps();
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
        if (r.age - began >= rest_model.leave_time) {
            @import("sound_bank.zig").emit(.leave_crystal);
            g.resting = null;
        }
        return;
    }
    const settle = calc.ease(r.age, 0, sit_time * rest_model.settle_share);
    g.pos = rl.math.vector3Lerp(r.from, r.seat, settle);
    g.face = calc.turnShare(r.face_from, r.face_to, settle);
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
    if (g.state == .dead) @import("sound_bank.zig").emit(.revive);
    resetFields(g, persists_death);
    @memset(g.foes, @import("foe.zig").empty_slot);
    @memset(g.foe_trails, .{});
    resetFields(&g.traveler, traveler_persists_death);
    g.standAt(spot.pos, spot.face, !area.fitsAt(spot.pos, arena.actor_radius));
    refillResources(&g.traveler);
    refillFlasks(&g.traveler);
    g.traveler.loadout = loadout;
    g.snapHeldItems();
    for (g.crystals.slice()) |*c| c.glow = 0;
    returnFoes(g, area);
}

pub fn budOnMap(g: *const Game) ?crystalline_bud.Bud {
    const bud = g.traveler.bud orelse return null;
    return if (bud.isOn(g.map_name)) bud else null;
}

pub fn localBud(g: *const Game) ?crystalline_bud.Bud {
    const bud = budOnMap(g) orelse return null;
    return if (bud.waiting) null else bud;
}

pub fn seatBud(g: *Game, area: *const arena.Arena) void {
    const bud = if (g.traveler.bud) |*b| b else return;
    if (!bud.isOn(g.map_name)) return;
    const spot = crystalline_bud.seat(area, g.foes, bud.pos);
    if (bud.waiting or spot == null) bud.born = g.time;
    bud.waiting = spot == null;
    if (spot) |pos| bud.pos = pos;
}

pub const persists_death = Game.map_lists ++ [_]FieldOf(Game){ .traveler, .respawn, .map_name, .defeated_bosses, .foes, .foe_trails, .fading_bud, .drop_luck, .luck, .vision, .time, .weather, .local_weather, .fx, .script };

pub const traveler_persists_death = character_fields.values ++ [_]FieldOf(Traveler){ .bud, .loot_notices, .tips, .arrows, .lantern, .stats, .last_stand_spent, .rested };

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
