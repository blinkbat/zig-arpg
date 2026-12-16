const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const fx = @import("fx.zig");
const paper = @import("paper.zig");
const foe_kind = @import("foe_kind.zig");
const time = @import("sim_time.zig");
const bloat_model = @import("bloat.zig");
const golem_model = @import("golem.zig");
const pib_model = @import("pib.zig");
const slime_model = @import("slime.zig");
const spitter = @import("spine_spitter.zig");
const centipede = @import("twinned_centipede.zig");
const rl = @import("raylib");

const V = rl.Vector3;
const v = V.init;
const zero = v(0, 0, 0);
const tick = time.tick;
const ticksOf = time.ticksOf;
const countDown = time.countDown;
const offset = calc.offsetXZ;
const distXZ = calc.distXZ;

const hit_flash: f32 = 0.14;
const foe_flash_visible: f32 = 0.06;
const stun_resistance: f32 = 0.5;
const stun_sway_rate: f32 = 4.5;
pub const stun_time: f32 = 3.2;
pub const stun_damage: u8 = 2;
pub const pressure_time: f32 = 2.5;
pub const stun_decay: f32 = 0.3;
pub const corpse_fade: f32 = 0.35;
pub const cruise_height: f32 = 1.35;

pub const FoeState = enum {
    idle,
    chase,
    returning,
    windup,
    recover,
    stagger,
    stunned,
    crouch,
    dash,
    fallen,

    pub fn disrupted(s: FoeState) bool {
        return switch (s) {
            .stagger, .stunned, .fallen => true,
            .idle, .chase, .returning, .windup, .recover, .crouch, .dash => false,
        };
    }

    pub fn downtime(s: FoeState) bool {
        return s == .recover or s.disrupted();
    }
};
pub const FoeKind = foe_kind.Kind;
pub const FoeFamily = foe_kind.Family;
pub const SwipeFamily = foe_kind.SwipeFamily;
pub const FoeSwipe = struct { family: SwipeFamily, phase: enum { windup, recover } };

pub const Zone = union(enum) {
    // The cosine of the wedge's half-angle.
    arc: f32,
    pillar,
    // The cosine of the wedge's half-angle.
    sweep: f32,
    spine,
};

pub const Blow = struct {
    trigger: f32,
    near: f32 = 0,
    reach: f32,
    zone: Zone = .{ .arc = 0.08 },
    tell: f32,
    recover: f32,
    lunge: f32,
    damage: u8,
    cooldown: f32 = 0,
    crushing: bool = false,
    bleed: ?Bleed = null,
};

pub const GolemBlow = enum {
    whack,
    sweep,
    slam,
    punch,

    pub fn index(blow: GolemBlow) u8 {
        return blowIndex(GolemBlow, blow);
    }

    pub fn move(blow: GolemBlow) GolemMove {
        return golem_attacks.get(blow).move;
    }
};
// `commit` is how long before the tell ends the golem commits, `leap` how far it travels, `hop` how high it jumps.
const GolemMove = struct { commit: f32, leap: f32, hop: f32 };
const golem_attacks = std.EnumArray(GolemBlow, struct { move: GolemMove, blow: Blow }).init(.{
    .whack = .{
        .move = .{ .commit = 0.10, .leap = 0.25, .hop = 0.09 },
        .blow = .{ .trigger = 1.92, .reach = 2.15, .zone = .{ .arc = 0.15 }, .tell = 0.74, .recover = 0.70, .lunge = 0, .damage = 16 },
    },
    .sweep = .{
        .move = .{ .commit = 0.32, .leap = 0.55, .hop = 0.16 },
        .blow = .{ .trigger = 3.4, .reach = 4.0, .zone = .{ .sweep = 0 }, .tell = 1.33, .recover = 0.91, .lunge = 0, .damage = 24 },
    },
    .slam = .{
        .move = .{ .commit = 0.15, .leap = 0.75, .hop = 0.22 },
        .blow = .{ .trigger = 5.5, .near = 3.1, .reach = 6.15, .zone = .pillar, .tell = 1.75, .recover = 1.4, .lunge = 0, .damage = 34, .cooldown = 5, .crushing = true },
    },
    .punch = .{
        .move = .{ .commit = 0.11, .leap = 0, .hop = 0 },
        .blow = .{ .trigger = 1.75, .reach = 2.05, .zone = .{ .arc = 0.95 }, .tell = 0.16, .recover = 0.50, .lunge = 0, .damage = 16 },
    },
});

pub const golem_blows = blows: {
    var table: std.EnumArray(GolemBlow, Blow) = undefined;
    for (golem_attacks.values, &table.values) |attack, *blow| blow.* = attack.blow;
    break :blows table;
};

pub fn golemCommit(blow: GolemBlow) f32 {
    const attack = golem_attacks.get(blow);
    return 1 - attack.move.commit / attack.blow.tell;
}
pub fn golemFlight(blow: GolemBlow, progress: f32) f32 {
    const takeoff = golemCommit(blow) - 0.08;
    return calc.ramp(progress, takeoff, 1);
}

pub const spine_blow = Blow{ .trigger = 5.8, .near = 1.65, .reach = 7.8, .zone = .spine, .tell = 0.79, .recover = 1.05, .lunge = 0, .damage = 15 };
pub const spine_aim_lock: f32 = 0.73;
pub const spitter_turn_rate: f32 = 6.8;

pub const Dash = struct {
    min_range: f32,
    max_range: f32,
    tell: f32,
    speed: f32,
    duration: f32,
    cooldown: f32,
    skid_time: f32,
    finish: union(enum) {
        charge: struct { contact: f32, damage: u8, trip_chance: f32, fallen_time: f32 },
        follow_up: u8,
    },
};

pub const Ailment = struct { per_second: f32, duration: f32 };
pub const Poison = Ailment;
pub const Bleed = Ailment;

pub const Tuning = struct {
    hp: u8,
    speed: f32,
    cadence: f32,
    blows: []const Blow,
    souls: u16,
    girth: f32 = arena.actor_radius,
    dash: ?Dash = null,
    poison: ?Poison = null,
    size: f32 = 1,
    hops: bool = false,
    spores: bool = false,
    fluid: fx.Stain.Fluid = .blood,
    sac: bool = false,
    ladders: bool = false,
    poise: f32 = 1,
    knockback_scale: f32 = 1,
    drop_odds: ?u8 = null,
};

fn blowIndex(comptime E: type, blow: E) u8 {
    return @intCast(std.enums.EnumIndexer(E).indexOf(blow));
}

const tunings = tunings: {
    var table: std.EnumArray(FoeKind, Tuning) = undefined;
    for (std.enums.values(FoeKind)) |kind| table.set(kind, tuningOf(kind));
    break :tunings table;
};

pub fn tuning(kind: FoeKind) *const Tuning {
    return tunings.getPtrConst(kind);
}

fn tuningOf(kind: FoeKind) Tuning {
    return switch (kind) {
        .bloat => .{ .hp = 1, .speed = 1.55, .cadence = 5, .souls = 15, .sac = true, .fluid = .ichor, .blows = &.{
            .{ .trigger = 1.2, .reach = 0, .tell = 0.65, .recover = 0, .lunge = 0, .damage = 0 },
        } },
        .pib => .{ .hp = 4, .speed = 2.45, .cadence = 11, .souls = 15, .ladders = true, .drop_odds = 4, .blows = &.{
            .{ .trigger = 1.1, .reach = 1.45, .tell = 0.5, .recover = 0.62, .lunge = 2.4, .damage = 14 },
        }, .dash = .{
            .min_range = 2.4,
            .max_range = 5.5,
            .tell = 0.42,
            .speed = 8,
            .duration = 0.55,
            .cooldown = 5,
            .skid_time = 0.5,
            .finish = .{ .charge = .{ .contact = 0.8, .damage = 18, .trip_chance = 0.45, .fallen_time = 1.8 } },
        } },
        .slime => slimy(.{ .hp = 20, .speed = 1.45, .cadence = 5.5, .souls = 10, .blows = &.{
            .{ .trigger = 1.65, .reach = 1.95, .tell = 0.52, .recover = 0.62, .lunge = 3.6, .damage = 12 },
        }, .poison = .{ .per_second = 0.4375, .duration = 32 } }),
        .slime_half => slimy(.{ .hp = 8, .speed = 1.8, .cadence = 6.5, .souls = 6, .blows = &.{
            .{ .trigger = 1.32, .reach = 1.58, .tell = 0.42, .recover = 0.46, .lunge = 3.1, .damage = 8 },
        }, .poison = .{ .per_second = 0.375, .duration = 28 }, .size = 0.72 }),
        .slime_quarter => slimy(.{ .hp = 4, .speed = 2.15, .cadence = 7.5, .souls = 4, .blows = &.{
            .{ .trigger = 1.08, .reach = 1.28, .tell = 0.35, .recover = 0.38, .lunge = 2.65, .damage = 5 },
        }, .poison = .{ .per_second = 0.3125, .duration = 24 }, .size = 0.5 }),
        .regal_slime => slimy(.{
            .hp = 26,
            .speed = 1.55,
            .cadence = 5.1,
            .souls = 16,
            .size = 1.35,
            .girth = 0.56,
            .poise = 1.2,
            .blows = &.{.{ .trigger = 1.8, .reach = 2.18, .tell = 0.6, .recover = 0.78, .lunge = 3.8, .damage = 14 }},
        }),
        .golem => .{ .hp = 40, .speed = golem_speed, .cadence = golem_model.cadence(golem_speed), .souls = 60, .girth = 0.90, .fluid = .mud, .poise = 2, .knockback_scale = 0.25, .blows = &golem_blows.values, .dash = .{
            .min_range = 2.45,
            .max_range = 4.1,
            .tell = 0.42,
            .speed = 8,
            .duration = 0.30,
            .cooldown = 6,
            .skid_time = 0.35,
            .finish = .{ .follow_up = GolemBlow.punch.index() },
        } },
        .spine_spitter => .{ .hp = 11, .speed = 0.72, .cadence = 5.4, .souls = 20, .girth = 0.67 * spitter.scale, .fluid = .goo, .blows = &.{spine_blow} },
        .twinned_centipede => .{ .hp = 40, .speed = 5.3, .cadence = 6.7, .souls = 28, .girth = centipede.girth, .fluid = .hemolymph, .knockback_scale = 0, .blows = &Centipede.blows.values },
    };
}

fn slimy(t: Tuning) Tuning {
    var slime = t;
    slime.hops = true;
    slime.spores = true;
    slime.fluid = .goo;
    return slime;
}

const golem_speed: f32 = 1.6;

pub const Centipede = struct {
    const Move = enum { bite, lunge };
    pub const blows = std.EnumArray(Move, Blow).init(.{
        .bite = .{ .trigger = 0.95, .reach = 1.02, .zone = .{ .arc = 0.45 }, .tell = 0.68, .recover = 0.28, .lunge = 0, .damage = 18, .cooldown = 0.5, .bleed = .{ .per_second = 6, .duration = 4.5 } },
        .lunge = .{ .trigger = 2.95, .near = 1.10, .reach = 1.02, .zone = .{ .arc = 0.88 }, .tell = 0.36, .recover = 0.36, .lunge = 2.2, .damage = 26, .cooldown = 1.3 },
    });

    pub const burrow_cooldown: f32 = 10;
    pub const mend_health_percent: u16 = 60;
    pub const burrow_heal: u8 = 8;
    pub const mend_limit: u8 = 2;
    pub const ambush_range: f32 = 3.6;
    pub const breach_range: f32 = 1.1;
    pub const breach_tell: f32 = 0.5;
    pub const tunnel_min: f32 = 3;
    pub const tunnel_limit: f32 = 7;
    pub const escape_delay: f32 = 1.4;
    pub const escape_underground: f32 = 0.35;
    pub const writhe_speed: f32 = 1.8;
    pub const eruption = struct {
        pub const radius: f32 = 1.9;
        pub const damage: u8 = 16;
    };

    pub fn index(blow: Move) u8 {
        return blowIndex(Move, blow);
    }

    body: centipede.Body,
    falls: [centipede.joint_count]f32 = @splat(0),
    lead: centipede.End = .front,
    arc: ?centipede.Arc = null,
    speed: f32 = 1,
    blocked: bool = false,
    obstruction: ?Obstruction = null,
    escaping: bool = false,
    resting_dive: bool = false,
    escape_landing: ?centipede.Body = null,
    burrow: centipede.Burrow = .under,
    burrow_ticks: usize = 0,
    burrow_wait: usize = 0,
    mends_left: u8 = mend_limit,
    erupting: bool = false,

    const Obstruction = struct { origin: V, ticks: usize = 0 };

    pub fn trackCrawl(c: *Centipede, goal: V, blocked: bool) void {
        if (c.burrow != .surface) return;
        const center = c.body[centipede.middle];
        if (c.obstruction) |stalled| {
            if (distXZ(stalled.origin, goal) - distXZ(center, goal) >= 3 * centipede.spacing) c.obstruction = null;
        }
        if (c.obstruction == null and blocked) c.obstruction = .{ .origin = center };
        if (c.obstruction) |*stalled| stalled.ticks += 1;
    }

    pub fn needsEscape(c: *const Centipede) bool {
        const stalled = c.obstruction orelse return false;
        return stalled.ticks >= ticksOf(escape_delay);
    }

    pub fn dive(c: *Centipede, escaping: bool) void {
        c.escaping = escaping;
        c.resting_dive = false;
        c.escape_landing = null;
        c.obstruction = null;
        if (escaping) {
            c.arc = null;
            c.blocked = false;
        }
        c.enter(.diving);
    }

    pub fn emergeAt(c: *Centipede, f: *Foe, body: centipede.Body) void {
        c.body = body;
        c.falls = @splat(0);
        c.lead = .front;
        c.escape_landing = null;
        f.pos = body[centipede.middle];
        f.face = c.lead.frame(&c.body).face;
    }

    pub fn sink(c: *const Centipede) f32 {
        return c.burrow.sink(@as(f32, @floatFromInt(c.burrow_ticks)) * tick);
    }

    pub fn wantsToMend(c: *const Centipede, f: *const Foe) bool {
        const free = switch (f.state) {
            .chase, .recover, .stagger => true,
            .idle, .returning, .windup, .stunned, .crouch, .dash, .fallen => false,
        };
        const wounded = @as(u16, f.hp) * 100 < @as(u16, f.max_hp) * mend_health_percent;
        return free and wounded and c.burrow_wait == 0 and c.mends_left != 0;
    }

    pub fn surface(c: *Centipede) void {
        if (c.burrow == .surface) return;
        if (c.burrow != .rising) {
            const depth = c.sink();
            c.enter(.rising);
            while (c.sink() > depth) c.burrow_ticks += 1;
        }
        c.burrow_ticks += 1;
        if (c.burrow_ticks >= ticksOf(centipede.rise_time)) c.enter(.surface);
    }

    pub fn enter(c: *Centipede, burrow: centipede.Burrow) void {
        c.burrow = burrow;
        if (burrow != .diving and burrow != .under) c.resting_dive = false;
        c.burrow_ticks = 0;
        c.erupting = false;
    }

    pub fn init(f: *const Foe, area: *const arena.Arena) Centipede {
        var body = centipede.restingBody(f.pos, f.face);
        for (&body) |*joint| {
            const seated = area.grounded(joint.*);
            joint.* = area.moveWithRadius(seated, seated, centipede.girth);
        }
        return .{ .body = body };
    }

    pub fn reverse(c: *Centipede, f: *Foe) void {
        c.lead = c.lead.other();
        f.face = c.lead.frame(&c.body).face;
        c.arc = null;
    }

    pub fn move(c: *Centipede, head_next: V, area: *const arena.Arena) bool {
        var body = c.body;
        for (0..body.len) |distance| {
            const i = c.lead.index(distance);
            const from = body[i];
            const next = if (distance == 0) head_next else follow: {
                const ahead = body[c.lead.index(distance - 1)];
                const gap = distXZ(from, ahead) - centipede.spacing;
                if (gap <= 0) continue;
                break :follow offset(from, calc.dirXZ(from, ahead), gap);
            };
            const reached = area.moveWithRadius(from, v(next.x, from.y, next.z), centipede.girth);
            if (distXZ(reached, next) > arena.touch_eps) return false;
            body[i] = v(next.x, reached.y, next.z);
        }
        c.body = body;
        return true;
    }

    pub fn settle(c: *Centipede, f: *Foe, area: *const arena.Arena) void {
        for (&c.body, &c.falls) |*joint, *fall| area.settle(joint, fall, tick);
        f.pos = c.body[centipede.middle];
    }
};

pub const max_blows = count: {
    var largest: usize = 0;
    for (std.enums.values(FoeKind)) |kind| {
        const attacks = tuning(kind);
        if (attacks.dash) |dash| if (dash.finish == .follow_up) {
            const index = dash.finish.follow_up;
            if (index >= attacks.blows.len or attacks.blows[index].zone != .arc) {
                @compileError(@tagName(kind) ++ " dash follow-up must name a blow with an arc");
            }
        };
        largest = @max(largest, attacks.blows.len);
    }
    break :count largest;
};

pub const max_foe_girth = largest: {
    var girth: f32 = 0;
    for (std.enums.values(FoeKind)) |kind| girth = @max(girth, tuning(kind).girth);
    break :largest girth;
};

pub const Foe = struct {
    pos: V,
    home: V,
    outside_time: f32 = 0,
    return_left: f32 = 0,
    kind: FoeKind,
    velocity: V = zero,
    face: V = v(0, 0, 1),
    hp: u8,
    max_hp: u8,
    state: FoeState = .idle,
    timer: f32 = 0,
    flash: f32 = 0,
    stride: f32 = 0,
    splash_distance: f32 = 0,
    // 0 standing, 1 in full stride.
    pace: f32 = 0,
    idle_weight: ?f32 = null,
    // The current or last blow, an index into its tuning's `blows`.
    blow: u8 = 0,
    return_sweep: bool = false,
    dash_recovery: bool = false,
    landed: bool = false,
    recharge: [max_blows]f32 = @splat(0),
    dash_cooldown: f32 = 0,
    heal_charge: f32 = 0,
    heal_wait: f32 = 0,
    heal_glow: f32 = 0,
    heal_motes: f32 = 0,
    drip_distance: f32 = 0,
    mucus_tail: ?fx.MucusPoint = null,
    spine_pitch: f32 = 0,
    centipede_motion: ?Centipede = null,
    flight_anchor: f32 = 0,
    flight_choice: f32 = 0,
    flight_lift: f32 = 0,
    fall: f32 = 0,
    climb: ?arena.Climb = null,
    pursuit: arena.Pursuit = .{},
    stun: f32 = 0,
    stun_duration_scale: f32 = 1,
    pressure: f32 = 0,
    stuns: u8 = 0,
    fitting: @import("wardrobe.zig").Fitting = .{},
    // Seconds since it was slain, while its body still shows.
    slain: ?f32 = null,
    fate: u32 = 0,

    pub fn spawn(kind: FoeKind, pos: V) Foe {
        const hp = tuning(kind).hp;
        return .{ .pos = if (tuning(kind).sac) v(pos.x, pos.y + cruise_height, pos.z) else pos, .home = pos, .flight_anchor = pos.y, .kind = kind, .hp = hp, .max_hp = hp };
    }

    pub fn fromSpawn(s: arena.Spawn) Foe {
        var foe = spawn(s.kind, s.pos);
        foe.face = arena.facingOf(s.yaw);
        foe.fitting = s.fitting;
        return foe;
    }

    pub fn flashing(f: Foe) bool {
        return f.flash > hit_flash - foe_flash_visible;
    }

    pub fn corpseHold(f: Foe) f32 {
        return switch (f.family()) {
            .pib => pib_model.slain_hold,
            .golem => golem_model.crumble_hold,
            .spine_spitter => spitter.crumble_hold,
            .twinned_centipede => centipede.corpse_hold,
            .slime => slime_model.shudder_time,
            .bloat => 0,
        };
    }

    pub fn corpseFade(f: Foe) f32 {
        return switch (f.family()) {
            .slime => slime_model.sink_time,
            .twinned_centipede => centipede.fade_time,
            else => corpse_fade,
        };
    }

    pub fn corpseShown(f: Foe) f32 {
        if (f.hp > 0) return 1;
        const hold = f.corpseHold();
        return 1 - calc.ramp(f.slain orelse return 0, hold, hold + f.corpseFade());
    }

    pub fn bodyShown(f: *const Foe) f32 {
        return f.corpseShown() * (1 - calc.ease(f.sink(), 0.75, 1));
    }

    pub fn marksShown(f: *const Foe) f32 {
        if (f.hp > 0) return 1 - calc.ease(f.sink(), 0, 0.5);
        return 1 - calc.ramp(f.slain orelse return 0, 0, corpse_fade);
    }

    pub fn sink(f: *const Foe) f32 {
        return if (f.centipede_motion) |*c| c.sink() else 0;
    }

    pub fn burrowing(f: *const Foe) bool {
        return if (f.centipede_motion) |*c| c.burrow != .surface else false;
    }

    pub fn buried(f: *const Foe) bool {
        return f.sink() > 0.5;
    }

    pub fn family(f: Foe) FoeFamily {
        return .of(f.kind);
    }

    pub fn idleBlend(f: Foe) f32 {
        return f.idle_weight orelse if (f.state == .idle) 1 else 0;
    }

    pub fn idleClock(f: Foe, clock: f32) f32 {
        return clock + f.home.x * 0.79 + f.home.z * 1.23;
    }

    pub fn marks(f: Foe) @import("paper.zig").Marks {
        return switch (f.family()) {
            .pib => pib_model.marks,
            .slime => blk: {
                var mark = slime_model.marks(f.tune().size, f.kind == .regal_slime);
                const height = std.math.lerp(1.0, slime_model.rest_stretch, f.idleBlend());
                mark.lock *= height;
                mark.bar *= if (f.kind == .regal_slime) std.math.lerp(height, 1, 0.35) else height;
                break :blk mark;
            },
            .bloat => bloat_model.marks,
            .golem => golem_model.marks,
            .spine_spitter => spitter.marks,
            .twinned_centipede => centipede.marks,
        };
    }

    pub fn contacts(f: *const Foe) []const V {
        if (f.buried()) return &.{};
        return if (f.centipede_motion) |*c| &c.body else (&f.pos)[0..1];
    }

    pub fn centipedeHead(f: *const Foe) centipede.Head {
        if (f.centipede_motion) |*c| return c.lead.frame(&c.body);
        const body = centipede.restingBody(f.pos, f.face);
        return centipede.End.front.frame(&body);
    }

    pub fn centipedePose(f: *const Foe) centipede.Pose {
        const motion = if (f.centipede_motion) |*c| c else null;
        const emerge: ?f32 = if (motion) |c| (if (c.erupting) calc.ramp(@as(f32, @floatFromInt(c.burrow_ticks)), 0, @floatFromInt(ticksOf(centipede.rise_time))) else null) else null;
        const corpse_sink = calc.ease(f.slain orelse 0, centipede.corpse_hold, centipede.corpse_hold + f.corpseFade());
        return .{
            .pos = f.pos,
            .face = f.face,
            .body = if (motion) |c| c.body else null,
            .lead = if (motion) |c| c.lead else .front,
            .stride = f.stride,
            .pace = f.pace,
            .snap = f.strike(),
            .charging = f.attack().lunge > 0,
            .slain = f.slain orelse 0,
            .fate = f.fate,
            .fitting = f.fitting,
            .sink = if (emerge != null) corpse_sink else @max(f.sink(), corpse_sink),
            .split = f.slain != null,
            .emerge = emerge,
        };
    }

    pub fn swipe(f: *const Foe) ?FoeSwipe {
        if (f.hp == 0) return null;
        const phase: @FieldType(FoeSwipe, "phase") = switch (f.state) {
            .windup => .windup,
            .recover => if (f.dash_recovery) return null else .recover,
            else => return null,
        };
        return .{ .family = f.family().swipe() orelse return null, .phase = phase };
    }

    pub fn flashLevel(f: Foe) f32 {
        return calc.ramp(f.flash, 0, hit_flash);
    }

    pub fn wince(f: Foe) f32 {
        return if (f.state.disrupted()) 1 else f.flashLevel();
    }

    pub fn hop(f: Foe) f32 {
        return @max(0, @sin(f.stride));
    }

    pub fn hopDrive(f: Foe) f32 {
        return 1.7 * f.hop() + 0.12;
    }

    pub fn tune(f: Foe) *const Tuning {
        return tuning(f.kind);
    }

    pub fn attack(f: Foe) Blow {
        return f.tune().blows[f.blow];
    }

    pub fn golemBlow(f: Foe) ?GolemBlow {
        return if (f.family() == .golem) std.enums.EnumIndexer(GolemBlow).keyForIndex(f.blow) else null;
    }

    pub fn stunThreshold(f: Foe) f32 {
        return f.tune().poise * (1 + stun_resistance * @as(f32, @floatFromInt(f.stuns)));
    }

    pub fn stunLevel(f: Foe) f32 {
        return calc.ramp(f.stun, 0, f.stunThreshold());
    }

    // Keyed to the draining bar, so a stunned foe sways the same however it drifts.
    pub fn stunSway(f: Foe) f32 {
        return @sin(f.stunLevel() * stun_time * f.stun_duration_scale * stun_sway_rate);
    }

    pub fn daze(f: *Foe, amount: f32) void {
        f.dazeFor(amount, 1);
    }

    pub fn dazeFor(f: *Foe, amount: f32, duration_scale: f32) void {
        if (f.state == .stunned) return;
        f.pressure = pressure_time;
        f.stun = @min(f.stunThreshold(), f.stun + amount);
        if (f.stun < f.stunThreshold()) return;
        f.state = .stunned;
        f.stun_duration_scale = duration_scale;
        f.climb = null;
    }

    pub fn wound(f: *Foe, damage: u8) void {
        f.hp -|= if (f.state == .stunned) damage *| stun_damage else damage;
        f.flash = hit_flash;
        f.heal_charge = 0;
    }

    pub fn reel(f: *Foe, duration: f32) void {
        f.timer = if (f.state.downtime()) @max(f.timer, duration) else duration;
    }

    pub fn settleStun(f: *Foe) void {
        countDown(&f.pressure);
        if (f.state == .stunned) {
            f.stun -= f.stunThreshold() / (stun_time * f.stun_duration_scale) * tick;
            if (f.stun > 0) return;
            f.stun = 0;
            f.stuns +|= 1;
            f.state = .chase;
        } else if (f.pressure == 0) {
            f.stun = @max(0, f.stun - stun_decay * f.stunThreshold() * tick);
        }
    }

    pub fn headHome(f: *Foe) void {
        f.state = .returning;
        f.pursuit = .{};
        f.flight_lift = 0;
        f.heal_charge = 0;
    }

    pub fn windUp(f: *Foe, blow: u8) void {
        f.return_sweep = false;
        f.dash_recovery = false;
        f.landed = false;
        f.blow = blow;
        f.state = .windup;
        f.timer = f.attack().tell;
    }

    pub fn finishWindup(f: *Foe, blow: Blow) void {
        f.recharge[f.blow] = blow.cooldown;
        if (f.state != .windup) return;
        f.state = .recover;
        f.timer = blow.recover;
    }

    pub fn attackProgress(f: Foe) f32 {
        return switch (f.state) {
            .windup => 1 - calc.ramp(f.timer, 0, f.attack().tell),
            .crouch => 1 - calc.ramp(f.timer, 0, f.tune().dash.?.tell),
            .recover, .dash => 1,
            .idle, .chase, .returning, .stagger, .stunned, .fallen => 0,
        };
    }

    pub fn setWindupProgress(f: *Foe, progress: f32) void {
        f.timer = (1 - progress) * f.attack().tell;
    }

    pub fn dripDue(f: *Foe, traveled: f32) bool {
        if (traveled == 0) return false;
        f.drip_distance -= traveled;
        return f.drip_distance <= 0;
    }

    pub fn bodyReach(f: *const Foe, radius: f32) f32 {
        return radius + f.tune().girth - arena.touch_eps;
    }

    pub fn recoverProgress(f: Foe) f32 {
        return 1 - calc.ramp(f.timer, 0, f.attack().recover);
    }

    pub fn spitterPose(f: Foe, clock: f32) spitter.Pose {
        return .{
            .pos = f.pos,
            .face = f.face,
            .fitting = f.fitting,
            .stride = f.stride,
            .pace = f.pace,
            .clock = if (f.slain) |age| (if (age < spitter.settle_time) clock else 0) else clock,
            .retract = f.idleBlend(),
            .pitch = f.spine_pitch,
            .shot = f.strike(),
            .slain = if (f.slain) |age| @min(age, spitter.settle_time) else null,
            .fate = f.fate,
        };
    }

    fn strike(f: Foe) paper.Strike {
        return switch (f.state) {
            .windup => .{ .windup = f.attackProgress() },
            .recover => .{ .recover = f.recoverProgress() },
            .idle, .chase, .returning, .stagger, .stunned, .fallen, .crouch, .dash => .idle,
        };
    }

    pub fn setRecoverProgress(f: *Foe, progress: f32) void {
        f.timer = (1 - progress) * f.attack().recover;
    }

    // 0 standing, 1 flat on the ground.
    pub fn fallProgress(f: Foe) f32 {
        if (f.state != .fallen) return 0;
        const total = f.tune().dash.?.finish.charge.fallen_time;
        return @min(calc.ease(total - f.timer, 0, 0.22), calc.ease(f.timer, 0, 0.4));
    }
};
