const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const cave_model = @import("cave.zig");
const chest_model = @import("chest.zig");
const combat = @import("combat.zig");
const crystal_model = @import("crystal.zig");
const loot = @import("loot.zig");
const soul_bud = @import("soul_bud.zig");

const Game = @import("game.zig").Game;
const V = rl.Vector3;
const v = V.init;
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const sameLevel = combat.sameLevel;
const clearTorso = combat.clearTorso;
const torso_y = combat.torso_y;

pub const Reach = union(enum) { item: usize, chest: usize, chest_item: usize, crystal: usize, soul_bud, cave: usize, inspect_vines, bridge: usize, gate: usize, fog_door: struct { gate: usize, to: V }, inspect_gate, ladder: arena.Climb, drop_ladder: usize };

pub fn nearbyItem(g: *const Game, area: *arena.Arena) ?usize {
    var nearest: ?usize = null;
    var best: f32 = 1.25 * 1.25;
    for (g.items.constSlice(), 0..) |pickup, i| {
        if (pickup.collected != null) continue;
        const p = pickup.pos;
        const distance = rl.math.vector3DistanceSqr(g.pos, p);
        if (distance > best or !area.clearStrike(v(g.pos.x, g.pos.y + 0.5, g.pos.z), v(p.x, p.y + 0.4, p.z))) continue;
        nearest = i;
        best = distance;
    }
    return nearest;
}

fn levelWith(g: *const Game, y: f32) bool {
    return @abs(g.pos.y - y) <= arena.terrain.climb;
}

fn nearbyChest(g: *const Game, area: *arena.Arena) ?usize {
    for (g.chests.constSlice(), 0..) |c, i| {
        if (c.collected != null or !levelWith(g, c.at.y)) continue;
        if (c.opened != null and c.lid(g.time) < 1) continue;
        const box = c.at.block();
        const l = box.local(g.pos.x, g.pos.z);
        if (@abs(l.x) > box.w + loot.chest_side_reach or l.y < box.d or l.y > box.d + loot.chest_reach) continue;
        const front = box.world(std.math.clamp(l.x, -box.w, box.w), box.d + arena.touch_eps);
        const hand = v(g.pos.x, g.pos.y + chest_model.body_height, g.pos.z);
        if (area.clearStrike(hand, v(front.x, box.bottom + chest_model.body_height, front.y))) return i;
    }
    return null;
}

fn nearbyCrystal(g: *const Game, area: *arena.Arena) ?usize {
    var nearest: ?usize = null;
    var best: f32 = crystal_model.reach;
    for (g.crystals.constSlice(), 0..) |c, i| {
        const foot = c.at.site().foot;
        const distance = distXZ(g.pos, foot);
        if (distance > best or !levelWith(g, c.at.y)) continue;
        const box = c.at.block();
        const l = box.local(g.pos.x, g.pos.z);
        const edge = v(std.math.clamp(l.x, -box.w, box.w), 0, std.math.clamp(l.y, -box.d, box.d));
        const out = calc.dirXZ(edge, v(l.x, 0, l.y));
        const face = box.world(edge.x + out.x * arena.touch_eps, edge.z + out.z * arena.touch_eps);
        if (!clearTorso(g.pos, v(face.x, g.pos.y, face.y), area)) continue;
        nearest = i;
        best = distance;
    }
    return nearest;
}

fn nearbyCave(g: *const Game, area: *arena.Arena) ?Reach {
    var nearest: ?Reach = null;
    var best = cave_model.reach;
    for (g.caves.constSlice(), 0..) |c, i| {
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

pub fn nearbyBridge(g: *const Game, area: *arena.Arena, strike_arc: ?f32) ?usize {
    var nearest: ?usize = null;
    var best: f32 = 1.4;
    for (area.bridges(), 0..) |span, i| {
        if (!span.usable or span.fall != null or !levelWith(g, span.root.y)) continue;
        const local = span.local(g.pos.x, g.pos.z);
        const distance = distXZ(g.pos, span.root);
        if (local.y > 0 or distance > best) continue;
        if (strike_arc) |cosine| {
            if (calc.dotXZ(g.face, calc.dirXZ(g.pos, span.root)) < cosine) continue;
        }
        const height = v(0, torso_y, 0);
        if (!area.clearStrikeExceptBridge(g.pos.add(height), span.root.add(height), i)) continue;
        nearest = i;
        best = distance;
    }
    return nearest;
}

fn passageOccupied(g: *const Game, to: V) bool {
    for (&g.foes) |*foe| {
        if (foe.hp == 0) continue;
        var contacts = foe.contactsFor(.hard);
        while (contacts.next()) |body| {
            if (!sameLevel(to, body.pos) or !body.withinBodyAt(to.y)) continue;
            if (calc.segmentCrossesXZ(g.pos, to, body.pos, body.radius + arena.actor_radius)) return true;
        }
    }
    return false;
}

fn nearbyGate(g: *const Game, area: *arena.Arena) ?Reach {
    var nearest: ?Reach = null;
    var best: f32 = arena.actor_radius + 0.65;
    for (area.gates(), 0..) |gate, i| {
        if (gate.lift != null or !levelWith(g, gate.y)) continue;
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
            if (passageOccupied(g, to)) continue;
            nearest = .{ .fog_door = .{ .gate = i, .to = to } };
        } else nearest = if (can_open) .{ .gate = i } else .inspect_gate;
        best = depth;
    }
    return nearest;
}

pub fn reachable(g: *const Game, area: *arena.Arena) ?Reach {
    if (g.crossing != null or g.resting != null or g.cave_request != null or g.climb != null or g.state == .dead or g.hazards.rooted()) return null;
    if (g.localBud()) |bud| {
        if (levelWith(g, bud.pos.y) and distXZ(g.pos, bud.pos) <= soul_bud.reach and clearTorso(g.pos, bud.pos, area)) return .soul_bud;
    }
    if (g.current.action == .drink) return null;
    if (nearbyChest(g, area)) |i| {
        return if (g.chests.constSlice()[i].opened == null) .{ .chest = i } else .{ .chest_item = i };
    }
    if (g.current.action == .idle and g.fall == 0 and
        @abs(g.pos.y - area.walkingHeight(g.pos)) <= arena.terrain.stride_reach)
    {
        if (nearbyCrystal(g, area)) |i| return .{ .crystal = i };
        if (nearbyCave(g, area)) |cave| return cave;
        if (nearbyGate(g, area)) |gate| return gate;
        if (nearbyBridge(g, area, null)) |i| return .{ .bridge = i };
        if (area.ladderReach(g.pos)) |climb| return .{ .ladder = climb };
        if (area.ladderToDrop(g.pos)) |i| return .{ .drop_ladder = i };
    }
    if (nearbyItem(g, area)) |i| return .{ .item = i };
    return null;
}
