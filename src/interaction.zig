const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const cave_model = @import("cave.zig");
const chest_model = @import("chest.zig");
const combat = @import("combat.zig");
const crystal_model = @import("crystal.zig");
const hookshot = @import("hookshot.zig");
const loot = @import("loot.zig");
const crystalline_bud = @import("crystalline_bud.zig");

const Foe = @import("foe.zig").Foe;
const V = rl.Vector3;
const v = V.init;
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const sameLevel = combat.sameLevel;
const clearTorso = combat.clearTorso;

const touch_reach: f32 = arena.actor_radius + 0.65;

pub const Reach = union(enum) { item: usize, chest: usize, chest_item: usize, mimic: usize, crystal: usize, crystalline_bud, cave: usize, inspect_vines, bridge: usize, hook_pole: usize, inspect_hook_pole, unlit_hook_pole, gate: usize, fog_door: struct { gate: usize, to: V }, inspect_gate, inspect_ricochet_stone, inspect_chain, inspect_brazier, inspect_torch, ladder: arena.Climb, drop_ladder: usize };

pub const View = struct {
    pos: V,
    face: V,
    time: f32,
    items: []const loot.GroundPickup,
    chests: []const loot.Chest,
    crystals: []const @import("rest.zig").Crystal,
    caves: []const cave_model.Cave,
    foes: []const Foe,
    pending_foes: *const @import("list.zig").Flags,
    bud: ?crystalline_bud.Bud,
    action: @import("hero_action.zig").Action,
    has_hookshot: bool,
    hook_left: bool,
    fall: f32,
    vision: *const @import("vision.zig").Vision,
};

pub fn nearbyItem(pos: V, items: []const loot.GroundPickup, area: *arena.Arena) ?usize {
    var nearest: ?usize = null;
    var best: f32 = 1.25 * 1.25;
    for (items, 0..) |pickup, i| {
        if (pickup.collected != null) continue;
        const p = pickup.pos;
        const distance = rl.math.vector3DistanceSqr(pos, p);
        if (distance > best or !area.clearStrike(v(pos.x, pos.y + 0.5, pos.z), v(p.x, p.y + 0.4, p.z))) continue;
        nearest = i;
        best = distance;
    }
    return nearest;
}

fn levelWith(pos: V, y: f32) bool {
    return @abs(pos.y - y) <= arena.terrain.climb;
}

fn atLatch(pos: V, chest: arena.Chest, area: *arena.Arena) bool {
    if (!levelWith(pos, chest.y)) return false;
    const box = chest.block();
    const l = box.local(pos.x, pos.z);
    if (@abs(l.x) > box.w + loot.chest_side_reach or l.y < box.d or l.y > box.d + loot.chest_reach) return false;
    const front = box.world(std.math.clamp(l.x, -box.w, box.w), box.d + arena.touch_eps);
    const hand = v(pos.x, pos.y + chest_model.body_height, pos.z);
    return area.clearStrike(hand, v(front.x, box.bottom + chest_model.body_height, front.y));
}

fn nearbyChest(g: *const View, area: *arena.Arena) ?Reach {
    for (g.chests, 0..) |c, i| {
        if (c.collected != null) continue;
        if (c.opened != null and c.lid(g.time) < 1) continue;
        if (atLatch(g.pos, c.at, area)) return if (c.opened == null) .{ .chest = i } else .{ .chest_item = i };
    }
    for (g.foes, 0..) |*f, i| {
        if (!f.disguised()) continue;
        if (atLatch(g.pos, .{ .x = f.pos.x, .y = f.pos.y, .z = f.pos.z, .turn = .{ .c = f.face.z, .s = f.face.x } }, area)) return .{ .mimic = i };
    }
    return null;
}

fn nearbyCrystal(g: *const View, area: *arena.Arena) ?usize {
    var nearest: ?usize = null;
    var best: f32 = crystal_model.reach;
    for (g.crystals, 0..) |c, i| {
        const foot = c.at.site().foot;
        const distance = distXZ(g.pos, foot);
        if (distance > best or !levelWith(g.pos, c.at.y)) continue;
        const box = c.at.block();
        const l = box.local(g.pos.x, g.pos.z);
        const edge = box.clampLocal(l);
        const out = calc.dirXZ(v(edge.x, 0, edge.y), v(l.x, 0, l.y));
        const face = box.world(edge.x + out.x * arena.touch_eps, edge.y + out.z * arena.touch_eps);
        if (!clearTorso(g.pos, v(face.x, g.pos.y, face.y), area)) continue;
        nearest = i;
        best = distance;
    }
    return nearest;
}

fn nearbyCave(g: *const View, area: *arena.Arena) ?Reach {
    var nearest: ?Reach = null;
    var best = cave_model.reach;
    for (g.caves, 0..) |c, i| {
        const action: Reach = if (c.hp > 0)
            (if (c.at.kind == .vine_cave) .inspect_vines else continue)
        else if (c.at.travels(c.returnable))
            .{ .cave = i }
        else
            continue;
        const at = c.at.target();
        const distance = distXZ(g.pos, at);
        if (distance >= best or !caveFront(c.at, g.pos) or !clearTorso(g.pos, at, area)) continue;
        nearest = action;
        best = distance;
    }
    return nearest;
}

pub fn caveFront(at: cave_model.Site, pos: V) bool {
    return sameLevel(pos, at.foot) and dot(at.into, at.foot.subtract(pos)) > 0;
}

pub fn nearbyBridge(pos: V, face: V, area: *arena.Arena, strike_arc: ?f32) ?usize {
    var nearest: ?usize = null;
    var best: f32 = 1.4;
    for (area.bridges(), 0..) |span, i| {
        if (!span.usable or !span.rooted() or span.fall != null or !levelWith(pos, span.root.y)) continue;
        const local = span.local(pos.x, pos.z);
        const distance = distXZ(pos, span.root);
        if (local.y > 0 or distance > best) continue;
        if (strike_arc) |cosine| {
            if (calc.dotXZ(face, calc.dirXZ(pos, span.root)) < cosine) continue;
        }
        if (!area.clearStrikeExceptBridge(combat.torso(pos), combat.torso(span.root), i)) continue;
        nearest = i;
        best = distance;
    }
    return nearest;
}

pub fn landingOpen(foes: []const Foe, at: V) bool {
    return passageOpen(foes, at, at);
}

fn passageOpen(foes: []const Foe, from: V, to: V) bool {
    for (foes) |*foe| {
        if (!foe.occupiesSpace() or !foe.contactsNear(from, to, arena.actor_radius)) continue;
        var contacts = foe.contactsFor(.hard);
        while (contacts.next()) |body| {
            if (!sameLevel(to, body.pos) or !body.withinBodyAt(to.y)) continue;
            if (calc.segmentCrossesXZ(from, to, body.pos, body.radius + arena.actor_radius)) return false;
        }
    }
    return true;
}

pub fn poleAhead(g: *const View, offer: enum { aimed, beyond_gap, beyond_dark_gap }, area: *arena.Arena) ?usize {
    var nearest: ?usize = null;
    var best: f32 = switch (offer) {
        .aimed => 0.97,
        .beyond_gap, .beyond_dark_gap => 0.6,
    };
    for (area.hookPoles(), 0..) |*pole, i| {
        const toward = calc.dirXZ(g.pos, pole.foot);
        const alignment = dot(g.face, toward);
        if (alignment <= best) continue;
        const held = hookshot.grip(g.pos, toward, g.hook_left);
        if (held.distance(pole.ring) > hookshot.reach or !area.clearStrike(held, pole.ring)) continue;
        const eligible = switch (offer) {
            .aimed, .beyond_gap => g.vision.canSee(g.pos, pole.foot, area),
            .beyond_dark_gap => g.vision.hiddenByDark(g.pos, pole.foot, area),
        };
        if (!eligible) continue;
        const pull = hookshot.landing(pole, g.pos, area, g.foes, landingOpen) orelse continue;
        if (offer != .aimed and distXZ(area.move(g.pos, pull.to), pull.to) < arena.actor_radius) continue;
        nearest = i;
        best = alignment;
    }
    return nearest;
}

fn besidePole(pos: V, area: *arena.Arena) bool {
    for (area.hookPoles()) |*pole| {
        if (!levelWith(pos, pole.foot.y) or distXZ(pos, pole.foot) - pole.half > touch_reach) continue;
        if (area.clearStrike(v(pos.x, pole.ring.y, pos.z), pole.ring)) return true;
    }
    return false;
}

fn nearbyGate(g: *const View, area: *arena.Arena) ?Reach {
    var nearest: ?Reach = null;
    var best: f32 = touch_reach;
    for (area.gates(), 0..) |gate, i| {
        if (gate.lift != null or !levelWith(g.pos, gate.y)) continue;
        const panel = gate.panel() orelse continue;
        const local = panel.local(g.pos.x, g.pos.z);
        const depth = @abs(local.y);
        if (@abs(local.x) > panel.w or depth <= panel.d or depth > best) continue;
        const face = panel.d + arena.touch_eps;
        const can_open = local.y * arena.Gate.opening_side > 0;
        const at = panel.world(local.x, std.math.sign(local.y) * face);
        if (!clearTorso(g.pos, v(at.x, gate.y, at.y), area)) continue;
        if (gate.fog) |door| {
            const mist = door.mist;
            if (mist.locked) continue;
            if (mist.boss) |slot| {
                if (g.pending_foes.isSet(slot) or g.foes[slot].hp == 0) continue;
            }
            const to = area.fogLanding(i, g.pos) orelse continue;
            if (!passageOpen(g.foes, g.pos, to)) continue;
            nearest = .{ .fog_door = .{ .gate = i, .to = to } };
        } else nearest = if (can_open) .{ .gate = i } else .inspect_gate;
        best = depth;
    }
    return nearest;
}

fn nearbyPuzzle(pos: V, area: *arena.Arena) ?Reach {
    var nearest: ?Reach = null;
    var best: f32 = touch_reach;
    for (area.ricochetStones()) |box| {
        if (!levelWith(pos, box.bottom)) continue;
        const edge = box.closestXZ(pos.x, pos.z);
        const face = v(edge.x, pos.y, edge.y);
        const gap = distXZ(pos, face);
        if (gap > best or !clearTorso(pos, face.add(calc.dirXZ(face, pos).scale(arena.touch_eps)), area)) continue;
        nearest = .inspect_ricochet_stone;
        best = gap;
    }
    var spans = area.loaded_layout.bridgesNear(pos, pos, touch_reach);
    while (spans.next()) |i| for (0..arena.bridge.Hoist.sides.len) |side| {
        const span = &area.bridges()[i];
        if (!span.chained(side) or !levelWith(pos, span.root.y)) continue;
        const edge = span.ringBox(side).closestXZ(pos.x, pos.z);
        const at = v(edge.x, span.ring(side).y, edge.y);
        const gap = distXZ(pos, at);
        if (gap > best or !area.clearStrike(v(pos.x, at.y, pos.z), at)) continue;
        nearest = .inspect_chain;
        best = gap;
    };
    var nearby = area.loaded_layout.braziersNear(pos, touch_reach);
    while (nearby.next()) |i| {
        const fire = &area.braziers()[i];
        if (!fire.unlit() or !fire.besideBody(pos.y)) continue;
        const gap = distXZ(pos, fire.contact) - fire.radius;
        if (gap > best) continue;
        const heart = fire.catches().?.heart();
        if (!area.clearStrike(v(pos.x, heart.y, pos.z), heart)) continue;
        nearest = if (fire.bowled()) .inspect_brazier else .inspect_torch;
        best = gap;
    }
    return nearest;
}

pub fn reachable(g: *const View, area: *arena.Arena) ?Reach {
    if (g.bud) |bud| {
        if (levelWith(g.pos, bud.pos.y) and distXZ(g.pos, bud.pos) <= crystalline_bud.reach and clearTorso(g.pos, bud.pos, area)) return .crystalline_bud;
    }
    if (g.action == .drink) return null;
    if (nearbyChest(g, area)) |chest| return chest;
    if (g.action == .idle and g.fall == 0 and
        @abs(g.pos.y - area.walkingHeight(g.pos)) <= arena.terrain.stride_reach)
    {
        if (nearbyCrystal(g, area)) |i| return .{ .crystal = i };
        if (nearbyCave(g, area)) |cave| return cave;
        if (nearbyGate(g, area)) |gate| return gate;
        if (nearbyBridge(g.pos, g.face, area, null)) |i| return .{ .bridge = i };
        if (area.ladderReach(g.pos)) |climb| return .{ .ladder = climb };
        if (area.ladderToDrop(g.pos)) |i| return .{ .drop_ladder = i };
    }
    if (nearbyItem(g.pos, g.items, area)) |i| return .{ .item = i };
    if (g.action == .idle and g.fall == 0) if (nearbyPuzzle(g.pos, area)) |puzzle| return puzzle;
    if (g.action == .idle and g.fall == 0) {
        if (g.has_hookshot) {
            if (poleAhead(g, .beyond_gap, area)) |i| return .{ .hook_pole = i };
        }
        if (besidePole(g.pos, area)) {
            if (g.has_hookshot and poleAhead(g, .beyond_dark_gap, area) != null) return .unlit_hook_pole;
            return .inspect_hook_pole;
        }
    }
    return null;
}

test "a reachable bud takes priority over drinking and collecting nearby items" {
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&.{});
    const pos = area.grounded(v(0, 0, 0));
    const foes: [1]Foe = @splat(@import("foe.zig").empty_slot);
    var view = View{
        .pos = pos,
        .face = v(0, 0, 1),
        .time = 0,
        .items = &.{.{ .pos = pos }},
        .chests = &.{},
        .crystals = &.{},
        .caves = &.{},
        .foes = &foes,
        .pending_foes = &.{},
        .bud = .{ .pos = pos, .fragments = 1 },
        .action = .drink,
        .has_hookshot = false,
        .hook_left = false,
        .fall = 0,
        .vision = &.{},
    };
    try std.testing.expect(reachable(&view, area).? == .crystalline_bud);
    view.bud = null;
    try std.testing.expect(reachable(&view, area) == null);
    view.action = .idle;
    try std.testing.expectEqual(Reach{ .item = 0 }, reachable(&view, area).?);
}
