const editor_tool = @import("editor_tool.zig");
const fixture = @import("editor_tool_fixture.zig");
const map_placement = @import("placement.zig");
const editor_history = @import("editor_history.zig");
const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const centipede = @import("twinned_centipede.zig");
const terrain = arena.terrain;
const editor = @import("editor.zig");
const Editor = editor.Editor;
const SceneRevision = editor_history.SceneRevision;
const start_id = editor.start_id;
const Placement = map_placement.Placement;
const V = rl.Vector3;
const gpa = std.heap.page_allocator;
const pick_math = @import("pick.zig");
const Bounds = @import("paper.zig").Bounds;
const testing = std.testing;
const v = V.init;

fn pickBound(e: *const Editor, p: *const Placement) ?Bounds {
    if (p.kind == .location or p.kind == .twinned_centipede or p.kind.bridge()) return null;
    return e.bound(p.*);
}

fn pick(e: *const Editor, ray: rl.Ray, surface: ?V, bounds: []?Bounds, rebuild: bool) ?u32 {
    var near = pick_math.Nearest{};
    var location: ?u32 = null;
    for (e.map.placements.items, 0..) |*p, i| {
        const bound = if (rebuild or bounds.len == 0) pickBound(e, p) else bounds[i];
        if (rebuild and bounds.len != 0) bounds[i] = bound;
        if (bound) |sphere| {
            near.offer(ray, sphere, i);
            continue;
        }
        if (p.kind == .location) {
            if (surface) |at| {
                if (p.region().contains(at.x, at.z)) location = p.id;
            }
            continue;
        }
        if (p.kind == .twinned_centipede) {
            const body = centipede.restingBody(arena.standing(p.*), arena.facingOf(p.yaw));
            for (body) |joint| {
                const at = v(joint.x, e.riseAt(joint.x, joint.z), joint.z);
                near.offer(ray, .{ .center = centipede.marks.lockPoint(at), .radius = centipede.marks.radius() }, i);
            }
        } else if (p.kind.bridge()) {
            const span = e.bridgeLayout(p.*);
            const at = span.deckHit(ray) orelse continue;
            const q = span.local(at.x, at.z);
            const score = 0.05 + 0.75 * @abs(q.x) / span.widthAt(q.y / span.run);
            if (score < near.score) near = .{ .index = i, .score = score };
        }
    }
    if (pick_math.rayHitsSphere(ray, e.startPickCenter(), editor.start_marker.pick_radius)) |s| if (s < near.score) return start_id;
    if (near.index) |i| return e.map.placements.items[i].id;
    return location;
}

test "hovering either head or the middle picks the same centipede" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = editor_tool.Tool{};
    defer tool.deinit();
    const id = try e.place(.{ .kind = .twinned_centipede, .x = 4, .z = 3, .yaw = 125 });
    _ = e.groundNow();
    const body = centipede.restingBody(v(4, 0, 3), arena.facingOf(125));
    for (body) |joint| try std.testing.expectEqual(id, tool.picker.pickAt(&e, fixture.downAt(joint.x, joint.z), joint).?);
    try std.testing.expect(tool.picker.pickAt(&e, fixture.downAt(7, 3), null) == null);
}

test "each Fungal brawler is picked and spaced by its own size" {
    var e = Editor.init(null);
    defer e.deinit();
    var picker = Picker{};
    defer picker.deinit();
    const oaf = try e.place(.{ .kind = .fungal_oaf, .x = 4, .z = 3 });
    const ravager = try e.place(.{ .kind = .fungal_ravager, .x = -4, .z = 3 });
    const grass = Placement{ .kind = .grass, .x = 4.4, .z = 3, .scale = 0.8 };
    try testing.expectEqual(oaf, picker.pickAt(&e, fixture.downAt(5.6, 3), null).?);
    try testing.expect(picker.pickAt(&e, fixture.downAt(-5.6, 3), null) == null);
    try testing.expect(e.bound(e.map.at(ravager).?).radius < e.bound(e.map.at(oaf).?).radius);
    try testing.expectEqual(.overlap, e.checkGhost(grass));
    try testing.expectEqual(.overlap, e.check(grass, &.{}));
    var beside_ravager = grass;
    beside_ravager.x = -grass.x;
    try testing.expectEqual(.ok, e.checkGhost(beside_ravager));
    try testing.expectEqual(.ok, e.check(beside_ravager, &.{}));
}

test "a pick prefers scene objects and falls back to the last overlapping location" {
    var e = Editor.init(null);
    defer e.deinit();
    _ = try e.place(.{ .kind = .location, .x = 4, .z = 3, .shape = .{ .w = 6, .d = 4 } });
    const location = try e.place(.{ .kind = .location, .x = 4, .z = 3, .shape = .{ .w = 4, .d = 2 } });
    var tool = editor_tool.Tool{};
    defer tool.deinit();
    const ray = fixture.downAt(4, 3);
    const ground = v(4, 0, 3);
    try std.testing.expectEqual(@as(?u32, location), tool.picker.pickAt(&e, ray, ground));
    e.moveStart(4, 3);
    try std.testing.expectEqual(@as(?u32, start_id), tool.picker.pickAt(&e, ray, ground));
    e.moveStart(0, 0);
    const tree = try e.place(.{ .kind = .tree, .x = 4, .z = 3 });
    try std.testing.expectEqual(@as(?u32, tree), tool.picker.pickAt(&e, ray, ground));
}

pub const Picker = struct {
    ground: ?struct { ray: rl.Ray, serial: u64, target: pick_math.TerrainTarget, point: ?V } = null,
    hit: ?struct { ray: rl.Ray, revision: SceneRevision, surface: ?V, id: ?u32 } = null,
    bounds: std.ArrayListUnmanaged(?Bounds) = .{},
    bounds_revision: ?editor_history.PlacementRevision = null,

    pub fn deinit(p: *Picker) void {
        p.bounds.deinit(gpa);
    }

    pub fn hitGround(p: *Picker, ray: rl.Ray, ground: *const terrain.Ground, target: pick_math.TerrainTarget) ?V {
        if (p.ground) |hit| {
            if (hit.serial == ground.serial and hit.target == target and std.meta.eql(hit.ray, ray)) return hit.point;
        }
        const point = pick_math.terrainHit(ray, ground, target);
        p.ground = .{ .ray = ray, .serial = ground.serial, .target = target, .point = point };
        return point;
    }

    pub fn pickAt(p: *Picker, e: *const Editor, ray: rl.Ray, surface: ?V) ?u32 {
        const revision = e.sceneRevision();
        if (p.hit) |hit| {
            if (std.meta.eql(revision, hit.revision) and std.meta.eql(ray, hit.ray) and std.meta.eql(surface, hit.surface)) return hit.id;
        }
        const rebuild = !std.meta.eql(p.bounds_revision, @as(?editor_history.PlacementRevision, revision.geometry));
        if (rebuild) {
            const count = e.map.placements.items.len;
            p.bounds.resize(gpa, count) catch p.bounds.clearRetainingCapacity();
            p.bounds_revision = if (p.bounds.items.len == count) revision.geometry else null;
        }
        const id = pick(e, ray, surface, p.bounds.items, rebuild);
        p.hit = .{ .ray = ray, .revision = revision, .surface = surface, .id = id };
        return id;
    }

    pub fn moveDrag(p: *Picker, e: *Editor, dx: f32, dz: f32) void {
        const revision = e.sceneRevision().geometry;
        const refresh_bounds = !e.ground_stale and std.meta.eql(p.bounds_revision, @as(?editor_history.PlacementRevision, revision));
        const bounds = if (refresh_bounds) p.bounds.items else null;
        e.dragSelection(dx, dz, bounds, refreshDragBound);
        if (refresh_bounds and !e.ground_stale) p.bounds_revision = e.sceneRevision().geometry;
    }

    fn refreshDragBound(bounds: ?[]?Bounds, e: *const Editor, index: usize, placement: *const Placement) void {
        const cache = bounds orelse return;
        if (!e.ground_stale) cache[index] = pickBound(e, placement);
    }
};

test "a moving pointer reuses bounds and picks moved geometry after an edit" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = editor_tool.Tool{};
    defer tool.deinit();
    const left = try e.place(.{ .kind = .tree, .x = -8, .z = 3, .lean = 3 });
    const right = try e.place(.{ .kind = .tree, .x = 7, .z = 3 });
    const left_ray = fixture.downAt(-8, 3);
    const right_ray = fixture.downAt(7, 3);
    try testing.expectEqual(@as(?u32, left), tool.picker.pickAt(&e, left_ray, null));
    const revision = tool.picker.bounds_revision.?;
    try testing.expectEqual(@as(?u32, right), tool.picker.pickAt(&e, right_ray, null));
    try testing.expectEqual(revision, tool.picker.bounds_revision.?);

    const start_ray = fixture.downAt(4, 5);
    try testing.expectEqual(@as(?u32, null), tool.picker.pickAt(&e, start_ray, null));
    e.moveStart(4, 5);
    try testing.expectEqual(@as(?u32, start_id), tool.picker.pickAt(&e, start_ray, null));
    try testing.expectEqual(revision, tool.picker.bounds_revision.?);

    e.select(left, false);
    try e.beginGesture();
    const Move = struct {
        fn to(x: f32, p: *Placement) void {
            p.x = x;
        }
    };
    e.editSelection(@as(f32, -3), Move.to);
    try e.endGesture();
    try testing.expectEqual(@as(?u32, null), tool.picker.pickAt(&e, left_ray, null));
    try testing.expectEqual(@as(?u32, left), tool.picker.pickAt(&e, fixture.downAt(-3, 3), null));
    try testing.expectEqual(e.sceneRevision().geometry, tool.picker.bounds_revision.?);
    try testing.expect(!std.meta.eql(revision, tool.picker.bounds_revision.?));
}

test "the cached ground hit follows both the ray and a terrain edit under a stationary cursor" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = editor_tool.Tool{};
    defer t.deinit();
    const ray = fixture.downAt(1.25, 2.25);
    const flat = t.picker.hitGround(ray, e.groundNow(), .surface).?;
    try testing.expectEqual(flat, t.picker.hitGround(ray, e.groundNow(), .surface).?);
    e.paint(1.25, 2.25, false);
    const raised = t.picker.hitGround(ray, e.groundNow(), .surface).?;
    try testing.expectApproxEqAbs(terrain.step, raised.y - flat.y, 0.001);
    const moved = t.picker.hitGround(fixture.downAt(6, 6), e.groundNow(), .surface).?;
    try testing.expectApproxEqAbs(flat.y, moved.y, 0.001);
    try testing.expectEqual(@as(f32, 6), moved.x);
}

test "a stationary pick follows placement edits, undo, the start marker and map replacement" {
    var e = Editor.init(null);
    defer e.deinit();
    var t = editor_tool.Tool{};
    defer t.deinit();
    const ray = fixture.downAt(4, 2);
    _ = e.groundNow();
    try testing.expectEqual(null, t.picker.pickAt(&e, ray, null));
    const id = try e.place(.{ .kind = .pib, .x = 4, .z = 2 });
    try testing.expectEqual(id, t.picker.pickAt(&e, ray, null).?);
    e.select(id, false);
    try e.deleteSelection();
    try testing.expectEqual(null, t.picker.pickAt(&e, ray, null));
    _ = try e.undo();
    try testing.expectEqual(id, t.picker.pickAt(&e, ray, null).?);
    e.reset(.{}, "");
    try testing.expectEqual(null, t.picker.pickAt(&e, ray, null));
    e.moveStart(4, 2);
    try testing.expectEqual(start_id, t.picker.pickAt(&e, ray, null).?);
    try testing.expectEqual(null, t.picker.pickAt(&e, fixture.downAt(8, 2), null));
}

test "dragging an object refreshes only its pick bound and keeps hover current" {
    var e = Editor.init(null);
    defer e.deinit();
    var tool = editor_tool.Tool{};
    defer tool.deinit();
    const moving = try e.place(.{ .kind = .tree, .x = 4, .z = 2 });
    const standing = try e.place(.{ .kind = .tree, .x = -4, .z = 2 });
    _ = e.groundNow();
    try testing.expectEqual(@as(?u32, moving), tool.picker.pickAt(&e, fixture.downAt(4, 2), null));
    const stationary_bound = tool.picker.bounds.items[1];
    e.select(moving, false);
    try tool.beginDrag(&e);
    tool.picker.moveDrag(&e, 3, 0);
    try testing.expectEqual(e.sceneRevision().geometry, tool.picker.bounds_revision.?);
    try testing.expectEqual(stationary_bound, tool.picker.bounds.items[1]);
    try testing.expectEqual(e.bound(e.map.at(moving).?), tool.picker.bounds.items[0]);
    try testing.expectEqual(@as(?u32, null), tool.picker.pickAt(&e, fixture.downAt(4, 2), null));
    try testing.expectEqual(@as(?u32, moving), tool.picker.pickAt(&e, fixture.downAt(7, 2), null));
    try testing.expectEqual(@as(?u32, standing), tool.picker.pickAt(&e, fixture.downAt(-4, 2), null));
}
