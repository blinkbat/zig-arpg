const std = @import("std");
const map_names = @import("map_names.zig");
const map_records = @import("map_records.zig");
const terrain_grid = @import("terrain_grid.zig");
const gpa = std.heap.page_allocator;

pub const Point = [2]f32;
pub const max_path_points = 32;
pub const Path = std.BoundedArray(Point, max_path_points);
pub const max_areas = 32;
pub const Record = enum { area_title, area_border };
const base_id: u32 = 0x8000_0000;
const epsilon: f64 = 0.0001;
const epsilon_sq = epsilon * epsilon;
const max_vertices = 128;

pub const Side = enum { first, second, inside };
pub const Direction = enum { north, east, south, west };

fn cross(a: Point, b: Point, p: Point) f64 {
    const dx = @as(f64, b[0]) - a[0];
    const dz = @as(f64, b[1]) - a[1];
    return dx * (@as(f64, p[1]) - a[1]) - dz * (@as(f64, p[0]) - a[0]);
}

pub fn distanceSq(a: Point, b: Point) f64 {
    const x = @as(f64, a[0]) - b[0];
    const z = @as(f64, a[1]) - b[1];
    return x * x + z * z;
}

fn onSegment(a: Point, b: Point, p: Point) bool {
    const dx = @as(f64, b[0]) - a[0];
    const dz = @as(f64, b[1]) - a[1];
    return @abs(cross(a, b, p)) <= epsilon * (@abs(dx) + @abs(dz)) and
        p[0] >= @min(a[0], b[0]) - epsilon and p[0] <= @max(a[0], b[0]) + epsilon and
        p[1] >= @min(a[1], b[1]) - epsilon and p[1] <= @max(a[1], b[1]) + epsilon;
}

fn intersects(a: Point, b: Point, c: Point, d: Point) bool {
    const c_side = cross(a, b, c);
    const d_side = cross(a, b, d);
    const a_side = cross(c, d, a);
    const b_side = cross(c, d, b);
    return (c_side * d_side < 0 and a_side * b_side < 0) or
        onSegment(a, b, c) or onSegment(a, b, d) or onSegment(c, d, a) or onSegment(c, d, b);
}

const EdgeHit = struct { index: usize, t: f64, point: Point, distance: f64 };

const Shape = enum { open, closed };

fn nearestOn(line: []const Point, shape: Shape, point: Point) EdgeHit {
    var best: EdgeHit = .{ .index = 0, .t = 0, .point = undefined, .distance = std.math.inf(f64) };
    for (line[0 .. line.len - @intFromBool(shape == .open)], 0..) |a, i| {
        const j = (i + 1) % line.len;
        const b = line[j];
        const dx = @as(f64, b[0]) - a[0];
        const dz = @as(f64, b[1]) - a[1];
        const t = std.math.clamp(((@as(f64, point[0]) - a[0]) * dx + (@as(f64, point[1]) - a[1]) * dz) / (dx * dx + dz * dz), 0, 1);
        const hit: Point = .{ @floatCast(a[0] + t * dx), @floatCast(a[1] + t * dz) };
        const distance = distanceSq(hit, point);
        if (distance >= best.distance) continue;
        const at_end = distanceSq(hit, b) == 0;
        best = .{ .index = if (at_end) j else i, .t = if (at_end or distanceSq(hit, a) == 0) 0 else t, .point = hit, .distance = distance };
    }
    return best;
}

pub const Grip = struct {
    pub const Part = enum { point, end, line };

    cut: usize,
    index: usize,
    part: Part,
    at: Point,
};

pub const PathEdit = union(enum) {
    move: struct { index: usize, to: Point },
    insert: struct { index: usize, at: Point },
    remove: usize,

    fn apply(edit: PathEdit, path: *Path) !void {
        switch (edit) {
            .move => |move| path.buffer[move.index] = move.to,
            .insert => |added| path.insert(added.index, added.at) catch return error.TooManyPoints,
            .remove => |index| _ = path.orderedRemove(index),
        }
    }
};

fn samePath(a: *const Path, b: *const Path) bool {
    return std.mem.eql(u8, std.mem.sliceAsBytes(a.constSlice()), std.mem.sliceAsBytes(b.constSlice()));
}

fn carried(hit: EdgeHit, from: *const Path, to: *const Path, shape: Shape) Point {
    if (from.len != to.len) return nearestOn(to.constSlice(), shape, hit.point).point;
    const a = to.buffer[hit.index];
    if (hit.t == 0) return a;
    const b = to.buffer[(hit.index + 1) % to.len];
    return .{
        @floatCast(std.math.lerp(@as(f64, a[0]), b[0], hit.t)),
        @floatCast(std.math.lerp(@as(f64, a[1]), b[1], hit.t)),
    };
}

pub fn simple(points: []const Point, closed: bool) bool {
    if (points.len < (if (closed) @as(usize, 3) else 2)) return false;
    const edges = points.len - @intFromBool(!closed);
    for (points[0..edges], 0..) |a, i| {
        const b = points[(i + 1) % points.len];
        if (distanceSq(a, b) <= epsilon_sq) return false;
        for (i + 1..edges) |j| {
            const c = points[j];
            const d = points[(j + 1) % points.len];
            if (j == i + 1) {
                if (onSegment(a, b, d) or onSegment(c, d, a)) return false;
            } else if (closed and i == 0 and j + 1 == edges) {
                if (onSegment(c, d, b) or onSegment(a, b, c)) return false;
            } else if (intersects(a, b, c, d)) return false;
        }
    }
    return true;
}

pub fn closedGrip(line: []const Point, point: Point, reach: f32) ?Grip {
    var limit = @as(f64, reach) * reach;
    var best: ?Grip = null;
    for (line, 0..) |at, index| {
        const distance = distanceSq(at, point);
        if (distance > limit) continue;
        limit = distance;
        best = .{ .cut = 0, .index = index, .part = .point, .at = at };
    }
    if (best) |hit| return hit;
    const hit = nearestOn(line, .closed, point);
    if (hit.distance > limit) return null;
    return .{ .cut = 0, .index = hit.index, .part = .line, .at = hit.point };
}

pub const Polygon = struct {
    const Vertices = std.BoundedArray(Point, max_vertices);
    vertices: Vertices = .{},

    pub fn floor(f: terrain_grid.Floor) Polygon {
        return rectangle(-f.hx, -f.hz, f.hx, f.hz);
    }

    pub fn rectangle(x0: f32, z0: f32, x1: f32, z1: f32) Polygon {
        return .{ .vertices = Vertices.fromSlice(&.{ .{ x0, z0 }, .{ x1, z0 }, .{ x1, z1 }, .{ x0, z1 } }) catch unreachable };
    }

    pub fn points(p: *const Polygon) []const Point {
        return p.vertices.constSlice();
    }

    pub fn contains(p: *const Polygon, point: Point) bool {
        return containsPoints(p.points(), point);
    }

    pub fn containsPoints(all: []const Point, point: Point) bool {
        var inside = false;
        for (all, 0..) |a, i| {
            const b = all[(i + 1) % all.len];
            if (onSegment(a, b, point)) return true;
            if ((a[1] > point[1]) == (b[1] > point[1])) continue;
            if ((cross(a, b, point) > 0) == (b[1] > a[1])) inside = !inside;
        }
        return inside;
    }

    pub fn interiorDepth(all: []const Point, point: Point) f32 {
        if (!containsPoints(all, point)) return 0;
        return @floatCast(@sqrt(nearestOn(all, .closed, point).distance));
    }

    fn nearest(p: *const Polygon, point: Point) EdgeHit {
        return nearestOn(p.points(), .closed, point);
    }

    pub fn crossedEdge(p: *const Polygon, outside: Point, inside: Point) Direction {
        var crossing_edge: ?usize = null;
        var latest: f64 = -1;
        const all = p.points();
        for (all, 0..) |a, i| {
            const b = all[(i + 1) % all.len];
            const from = cross(a, b, outside);
            const to = cross(a, b, inside);
            if (to < 0 or to <= from) continue;
            const t = if (onSegment(a, b, outside)) 0 else crossing: {
                if (from >= 0 or !intersects(a, b, outside, inside)) continue;
                break :crossing from / (from - to);
            };
            if (t > latest) {
                crossing_edge = i;
                latest = t;
            }
        }
        const index = crossing_edge orelse p.nearest(inside).index;
        const a = all[index];
        const b = all[(index + 1) % all.len];
        const x = b[1] - a[1];
        const z = a[0] - b[0];
        if (@abs(x) > @abs(z)) return if (x > 0) .east else .west;
        return if (z > 0) .south else .north;
    }

    pub fn area(p: *const Polygon) f64 {
        const all = p.points();
        var sum: f64 = 0;
        for (all, 0..) |a, i| {
            const b = all[(i + 1) % all.len];
            sum += @as(f64, a[0]) * b[1] - @as(f64, b[0]) * a[1];
        }
        return sum / 2;
    }
};

pub const Face = struct {
    title: map_names.Name,
    outline: Polygon,
    parent: usize = 0,
    depth: usize = 0,
};

pub fn id(index: usize) u32 {
    return base_id + @as(u32, @intCast(index));
}

const Anchor = enum(u2) {
    interior = 0,
    x = 1,
    z = 2,
    corner = 3,

    fn of(point: Point, floor: terrain_grid.Floor) Anchor {
        const on_x = @abs(@abs(point[0]) - floor.hx) <= epsilon;
        const on_z = @abs(@abs(point[1]) - floor.hz) <= epsilon;
        return @enumFromInt(@as(u2, @intFromBool(on_x)) + 2 * @as(u2, @intFromBool(on_z)));
    }

    fn fits(a: Anchor, inferred: Anchor) bool {
        return @intFromEnum(a) & @intFromEnum(inferred) == @intFromEnum(a);
    }

    fn apply(a: Anchor, point: Point, floor: terrain_grid.Floor) Point {
        return .{
            if (a == .x or a == .corner) std.math.copysign(floor.hx, point[0]) else point[0],
            if (a == .z or a == .corner) std.math.copysign(floor.hz, point[1]) else point[1],
        };
    }
};

const Atmosphere = enum { murkwater };

const Cut = struct {
    atmosphere: ?Atmosphere = null,
    title: map_names.Name,
    path: Path,
    side: Side,
    anchors: [2]Anchor,

    fn shape(c: *const Cut) Shape {
        return if (c.side == .inside) .closed else .open;
    }

    pub fn isTriangle(c: *const Cut) bool {
        return c.side == .inside and c.path.len == 3;
    }

    fn inferAnchors(path: Path, floor: terrain_grid.Floor) [2]Anchor {
        return .{ .of(path.buffer[0], floor), .of(path.buffer[path.len - 1], floor) };
    }

    fn atFloor(c: *const Cut, floor: terrain_grid.Floor) Path {
        if (c.side == .inside) return c.path;
        var path = c.path;
        path.buffer[0] = c.anchors[0].apply(path.buffer[0], floor);
        path.buffer[path.len - 1] = c.anchors[1].apply(path.buffer[path.len - 1], floor);
        return path;
    }
};

pub const Split = struct {
    parent: usize,
    first: Polygon,
    second: Polygon,

    pub fn side(s: *const Split, point: Point) ?Side {
        const first = s.first.contains(point);
        const second = s.second.contains(point);
        if (first == second) return null;
        return if (first) .first else .second;
    }
};

fn faceFrom(path: []const Point, ring: []const Point, to: usize, from: usize, comptime reverse: bool) !Polygon {
    var p = Polygon{};
    for (0..path.len) |i| try p.vertices.append(path[if (reverse) path.len - 1 - i else i]);
    var i = (to + 1) % ring.len;
    while (i != from) : (i = (i + 1) % ring.len) try p.vertices.append(ring[i]);
    if (p.area() <= epsilon) return error.InvalidAreaBorder;
    return p;
}

fn divide(p: *const Polygon, path: []const Point, parent: usize) !Split {
    var snapped = try Path.fromSlice(path);
    if (snapped.len < 2) return error.InvalidAreaBorder;
    const start = p.nearest(path[0]);
    const end = p.nearest(path[path.len - 1]);
    if (start.distance > epsilon_sq or end.distance > epsilon_sq or distanceSq(start.point, end.point) <= epsilon_sq) return error.InvalidAreaBorder;
    snapped.buffer[0] = start.point;
    snapped.buffer[snapped.len - 1] = end.point;
    const line = snapped.constSlice();
    const all = p.points();

    for (line[1 .. line.len - 1]) |point| {
        if (!p.contains(point) or p.nearest(point).distance <= epsilon_sq) return error.InvalidAreaBorder;
    }
    for (line[0 .. line.len - 1], line[1..], 0..) |a, b, j| {
        if (distanceSq(a, b) <= epsilon_sq) return error.InvalidAreaBorder;
        const middle: Point = .{ (a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5 };
        if (!p.contains(middle) or p.nearest(middle).distance <= epsilon_sq) return error.InvalidAreaBorder;
        for (all, 0..) |c, i| {
            const d = all[(i + 1) % all.len];
            if ((j == 0 and onSegment(c, d, a)) or (j == line.len - 2 and onSegment(c, d, b))) continue;
            if (intersects(a, b, c, d)) return error.InvalidAreaBorder;
        }
        if (j > 0 and (onSegment(line[j - 1], a, b) or onSegment(a, b, line[j - 1]))) return error.InvalidAreaBorder;
        for (0..j -| 1) |i| if (intersects(a, b, line[i], line[i + 1])) return error.InvalidAreaBorder;
    }

    var augmented: std.BoundedArray(Point, max_vertices + 2) = .{};
    var indices: [2]usize = undefined;
    const ordered = if (start.index == end.index and start.t > end.t) [2]usize{ 1, 0 } else .{ 0, 1 };
    const hits = [2]EdgeHit{ start, end };
    for (all, 0..) |vertex, i| {
        const index = augmented.len;
        augmented.appendAssumeCapacity(vertex);
        for (ordered) |which| {
            const hit = hits[which];
            if (hit.index != i) continue;
            indices[which] = if (hit.t == 0) index else augmented.len;
            if (hit.t != 0) augmented.appendAssumeCapacity(hit.point);
        }
    }
    return .{
        .parent = parent,
        .first = try faceFrom(line, augmented.constSlice(), indices[1], indices[0], false),
        .second = try faceFrom(line, augmented.constSlice(), indices[0], indices[1], true),
    };
}

pub const Set = struct {
    base: map_names.Name = .{},
    cuts: std.ArrayListUnmanaged(Cut) = .{},
    faces: std.ArrayListUnmanaged(Face) = .{},

    pub fn deinit(s: *Set) void {
        s.cuts.deinit(gpa);
        s.faces.deinit(gpa);
        s.* = .{};
    }

    pub fn clone(s: *const Set) !Set {
        var copy = Set{ .base = s.base };
        errdefer copy.deinit();
        copy.cuts = try s.cuts.clone(gpa);
        copy.faces = try s.faces.clone(gpa);
        return copy;
    }

    pub fn named(s: *const Set, title: []const u8) ?usize {
        for (s.faces.items, 0..) |*face, i| if (map_names.sameLabel(face.title.constSlice(), title)) return i;
        return null;
    }

    pub fn indexOf(s: *const Set, value: u32) ?usize {
        if (value < base_id or value - base_id >= s.faces.items.len) return null;
        return value - base_id;
    }

    pub fn containing(s: *const Set, point: Point) ?usize {
        return faceAt(s.faces.items, point);
    }

    fn faceAt(faces: []const Face, point: Point) ?usize {
        var best: ?usize = null;
        var i = faces.len;
        while (i > 0) {
            i -= 1;
            if (best) |index| if (faces[i].depth <= faces[index].depth) continue;
            if (faces[i].outline.contains(point)) best = i;
        }
        return best;
    }

    pub fn titleAt(s: *const Set, point: Point) ?map_names.Name {
        return s.faces.items[s.containing(point) orelse return null].title;
    }

    pub fn atmosphere(s: *const Set, index: ?usize) ?Atmosphere {
        const face = index orelse return null;
        return if (face == 0) null else s.cuts.items[face - 1].atmosphere;
    }

    pub fn crossedEdge(s: *const Set, index: usize, outside: Point, inside: Point) Direction {
        const face = &s.faces.items[index];
        if (face.outline.contains(outside)) {
            if (s.containing(outside)) |other| {
                const inner = &s.faces.items[other];
                if (inner.depth > face.depth) return switch (inner.outline.crossedEdge(inside, outside)) {
                    .north => .south,
                    .south => .north,
                    .west => .east,
                    .east => .west,
                };
            }
        }
        return face.outline.crossedEdge(outside, inside);
    }

    pub fn grip(s: *const Set, floor: terrain_grid.Floor, point: Point, reach: f32) ?Grip {
        const limit = @as(f64, reach) * reach;
        var nearest_point: ?Grip = null;
        var nearest_line: ?Grip = null;
        var point_distance = limit;
        var line_distance = limit;
        for (s.cuts.items, 0..) |*cut, i| {
            const path = s.borderPath(i, floor);
            const line = path.constSlice();
            for (line, 0..) |at, j| {
                const distance = distanceSq(at, point);
                if (distance > point_distance or (nearest_point != null and distance == point_distance)) continue;
                point_distance = distance;
                const end = cut.side != .inside and (j == 0 or j == line.len - 1);
                nearest_point = .{ .cut = i, .index = j, .part = if (end) .end else .point, .at = at };
            }
            const hit = nearestOn(line, cut.shape(), point);
            if (hit.distance > line_distance) continue;
            line_distance = hit.distance;
            nearest_line = .{ .cut = i, .index = hit.index, .part = .line, .at = hit.point };
        }
        return nearest_point orelse nearest_line;
    }

    pub fn snap(s: *const Set, floor: terrain_grid.Floor, point: Point, reach: f32) ?Point {
        if (s.grip(floor, point, reach)) |held| return held.at;
        const outer = Polygon.floor(floor).nearest(point);
        return if (outer.distance <= @as(f64, reach) * reach) outer.point else null;
    }

    pub fn reshape(s: *const Set, floor: terrain_grid.Floor, index: usize, edit: PathEdit) !Set {
        var next = try s.clone();
        errdefer next.deinit();
        var placed = edit;
        const selected = &s.cuts.items[index];
        const last = selected.path.len - 1;
        if (selected.side != .inside and edit == .remove and (edit.remove == 0 or edit.remove == last)) return error.InvalidAreaBorder;
        if (selected.side != .inside and edit == .move and (edit.move.index == 0 or edit.move.index == last)) {
            const earlier = try s.build(floor, index);
            placed.move.to = earlier.constSlice()[s.faces.items[index + 1].parent].outline.nearest(edit.move.to).point;
        }
        var before: std.BoundedArray(Path, max_areas) = .{};
        for (next.cuts.items, 0..) |*cut, i| {
            before.appendAssumeCapacity(s.borderPath(i, floor));
            const old = &before.buffer[i];
            var path = old.*;
            if (i == index) try placed.apply(&path);
            if (cut.side == .inside) {
                cut.path = path;
                continue;
            }
            if (i > index) for ([_]usize{ 0, path.len - 1 }) |end| {
                for (before.buffer[index..i], index..) |*was, j| {
                    const shape = s.cuts.items[j].shape();
                    const hit = nearestOn(was.constSlice(), shape, old.buffer[end]);
                    const now = next.borderPath(j, floor);
                    if (hit.distance > epsilon_sq or samePath(was, &now)) continue;
                    path.buffer[end] = carried(hit, was, &now, shape);
                    break;
                }
            };
            if (samePath(old, &path)) continue;
            const inferred = Cut.inferAnchors(path, floor);
            for ([_]usize{ 0, old.len - 1 }, [_]usize{ 0, path.len - 1 }, 0..) |from, to, end| {
                if (!std.meta.eql(old.buffer[from], path.buffer[to])) cut.anchors[end] = inferred[end];
            }
            cut.path = path;
        }
        try next.rebuild(floor);
        for (s.faces.items, next.faces.items) |*was, *now| if (was.parent != now.parent) return error.InvalidAreaBorder;
        return next;
    }

    fn touches(ring: []const Point, line: []const Point, shape: Shape) bool {
        for (ring, 0..) |a, i| {
            const b = ring[(i + 1) % ring.len];
            for (line[0 .. line.len - @intFromBool(shape == .open)], 0..) |c, j| {
                if (intersects(a, b, c, line[(j + 1) % line.len])) return true;
            }
        }
        return false;
    }

    fn enclosed(cuts: []const Cut, floor: terrain_grid.Floor, path: []const Point) !Polygon {
        if (!simple(path, true)) return error.InvalidAreaBorder;
        for (path) |point| if (!floor.contains(point[0], point[1])) return error.InvalidAreaBorder;
        var polygon = Polygon{};
        polygon.vertices.appendSliceAssumeCapacity(path);
        const area = polygon.area();
        if (@abs(area) <= epsilon) return error.InvalidAreaBorder;
        if (area < 0) std.mem.reverse(Point, polygon.vertices.slice());
        for (cuts) |*cut| {
            const prior = cut.atFloor(floor);
            if (polygon.contains(prior.buffer[0]) or touches(path, prior.constSlice(), cut.shape())) return error.InvalidAreaBorder;
        }
        return polygon;
    }

    pub fn canEnclose(s: *const Set, floor: terrain_grid.Floor, path: []const Point) bool {
        _ = enclosed(s.cuts.items, floor, path) catch return false;
        return true;
    }

    fn split(faces: []const Face, path: []const Point) !Split {
        for (faces, 0..) |*face, i| {
            const result = divide(&face.outline, path, i) catch continue;
            for (faces) |*other| {
                if (other.depth > face.depth and touches(other.outline.points(), path, .open)) break;
            } else {
                return result;
            }
        }
        return error.InvalidAreaBorder;
    }

    pub fn preview(s: *const Set, floor: terrain_grid.Floor, path: []const Point) !Split {
        if (s.faces.items.len == 0) return divide(&Polygon.floor(floor), path, 0);
        return split(s.faces.items, path);
    }

    pub fn add(s: *Set, floor: terrain_grid.Floor, title: map_names.Name, path: Path, side: Side) !void {
        try s.addCut(floor, title, path, side, null);
    }

    fn addCut(s: *Set, floor: terrain_grid.Floor, title: map_names.Name, path: Path, side: Side, anchors: ?[2]Anchor) !void {
        if (s.base.len == 0 or !map_names.validTitle(title.constSlice()) or path.len < 2) return error.InvalidAreaBorder;
        if (side == .inside and anchors != null) return error.InvalidAreaBorder;
        for (path.constSlice()) |point| if (!terrain_grid.largest_floor.contains(point[0], point[1])) return error.InvalidAreaBorder;
        const inferred = Cut.inferAnchors(path, floor);
        if (anchors) |stored| for (stored, inferred) |anchor, boundary| {
            if (!anchor.fits(boundary)) return error.InvalidAreaBorder;
        };
        if (s.cuts.items.len == max_areas - 1) return error.TooManyAreas;
        if (map_names.sameLabel(s.base.constSlice(), title.constSlice())) return error.DuplicateLocationName;
        for (s.cuts.items) |*c| if (map_names.sameLabel(c.title.constSlice(), title.constSlice())) return error.DuplicateLocationName;
        try s.cuts.append(gpa, .{
            .title = title,
            .path = path,
            .side = side,
            .anchors = anchors orelse inferred,
        });
    }

    const Faces = std.BoundedArray(Face, max_areas);

    fn build(s: *const Set, floor: terrain_grid.Floor, count: usize) !Faces {
        var faces = Faces{};
        if (s.base.len == 0) {
            if (s.cuts.items.len != 0) return error.InvalidAreaBorder;
            return faces;
        }
        faces.appendAssumeCapacity(.{ .title = s.base, .outline = .floor(floor) });
        for (s.cuts.items[0..count], 0..) |*cut, i| {
            const path = cut.atFloor(floor);
            if (cut.side == .inside) {
                const polygon = try enclosed(s.cuts.items[0..i], floor, path.constSlice());
                const parent = faceAt(faces.constSlice(), path.buffer[0]) orelse return error.InvalidAreaBorder;
                faces.appendAssumeCapacity(.{ .title = cut.title, .outline = polygon, .parent = parent, .depth = faces.buffer[parent].depth + 1 });
                continue;
            }
            const result = try split(faces.constSlice(), path.constSlice());
            const parent = &faces.buffer[result.parent];
            parent.outline = if (cut.side == .first) result.second else result.first;
            faces.appendAssumeCapacity(.{ .title = cut.title, .outline = if (cut.side == .first) result.first else result.second, .parent = result.parent, .depth = parent.depth });
        }
        return faces;
    }

    pub fn fits(s: *const Set, floor: terrain_grid.Floor) bool {
        if (s.base.len == 0) return true;
        _ = s.build(floor, s.cuts.items.len) catch return false;
        return true;
    }

    pub fn borderPath(s: *const Set, index: usize, floor: terrain_grid.Floor) Path {
        return s.cuts.items[index].atFloor(floor);
    }

    pub fn rebuild(s: *Set, floor: terrain_grid.Floor) !void {
        const faces = try s.build(floor, s.cuts.items.len);
        try s.faces.resize(gpa, faces.len);
        @memcpy(s.faces.items, faces.constSlice());
    }

    pub fn rename(s: *Set, index: usize, title: map_names.Name) void {
        if (index == 0) s.base = title else s.cuts.items[index - 1].title = title;
        s.faces.items[index].title = title;
    }

    const BorderRecord = struct {
        title: []const u8,
        path: []const Point,
        side: Side,
        anchors: ?[2]Anchor = null,
        atmosphere: ?Atmosphere = null,
    };

    pub fn readBorder(s: *Set, raw: []const u8, floor: terrain_grid.Floor) !void {
        const parsed = try std.json.parseFromSlice(BorderRecord, gpa, raw, .{});
        defer parsed.deinit();
        if (!map_names.validTitle(parsed.value.title)) return error.InvalidAreaBorder;
        try s.addCut(floor, map_names.boundedName(parsed.value.title), try Path.fromSlice(parsed.value.path), parsed.value.side, parsed.value.anchors);
        s.cuts.items[s.cuts.items.len - 1].atmosphere = parsed.value.atmosphere;
    }

    pub fn write(s: *const Set, floor: terrain_grid.Floor, out: anytype) !void {
        if (s.base.len == 0) return;
        try out.print(map_records.keyed(Record.area_title, "{s}\n"), .{s.base.constSlice()});
        for (s.cuts.items) |*cut| {
            const path = cut.atFloor(floor);
            const inferred = Cut.inferAnchors(path, floor);
            try map_records.writeRecord(Record.area_border, BorderRecord{
                .title = cut.title.constSlice(),
                .path = path.constSlice(),
                .side = cut.side,
                .anchors = if (cut.side == .inside or std.meta.eql(inferred, cut.anchors)) null else cut.anchors,
                .atmosphere = cut.atmosphere,
            }, out);
        }
    }
};

test "closed areas keep their corners through edits, resizing and a save" {
    const map_format = @import("map_format.zig");
    var map = try map_format.parse(
        \\version: 9
        \\floor: 20 20
        \\area_title: Coast
        \\area_border: {"title":"Grove","path":[[-4,0],[0,4],[4,0]],"side":"inside"}
    );
    defer map.deinit();
    const floor = map.floor();
    const s = &map.areas;
    try std.testing.expectEqual(Grip.Part.point, s.grip(floor, .{ -4, 0 }, 0.1).?.part);
    const closing = s.grip(floor, .{ 0, 0 }, 0.1).?;
    try std.testing.expectEqual(Grip.Part.line, closing.part);
    try std.testing.expectEqual(@as(usize, 2), closing.index);
    var added = try s.reshape(floor, 0, .{ .insert = .{ .index = closing.index + 1, .at = closing.at } });
    defer added.deinit();
    var moved = try added.reshape(floor, 0, .{ .move = .{ .index = 3, .to = .{ 0, -4 } } });
    defer moved.deinit();
    try std.testing.expectEqualStrings("Grove", moved.titleAt(.{ 0, -2 }).?.constSlice());
    var removed = try moved.reshape(floor, 0, .{ .remove = 0 });
    defer removed.deinit();
    try std.testing.expectEqualStrings("Coast", removed.titleAt(.{ -1, 1 }).?.constSlice());
    try std.testing.expectError(error.InvalidAreaBorder, removed.reshape(floor, 0, .{ .remove = 1 }));
    try std.testing.expect(!s.fits(terrain_grid.Floor.of(6, 20)));
    map.floor_w = 8;
    try s.rebuild(map.floor());
    const text = try map_format.encode(&map);
    defer std.heap.page_allocator.free(text);
    var saved = try map_format.parse(text);
    defer saved.deinit();
    try saved.areas.rebuild(floor);
    try std.testing.expectEqual(Point{ -4, 0 }, saved.areas.borderPath(0, floor).buffer[0]);
    try std.testing.expectEqualStrings("Grove", saved.areas.titleAt(.{ 0, 1 }).?.constSlice());
}

test "a later floor split preserves enclosed titles and refuses a crossing" {
    const floor = terrain_grid.Floor.of(20, 20);
    var s = Set{ .base = map_names.boundedName("Coast") };
    defer s.deinit();
    try s.add(floor, map_names.boundedName("Grove"), try Path.fromSlice(&.{ .{ -3, -2 }, .{ 3, -2 }, .{ 0, -7 } }), .inside);
    try s.rebuild(floor);
    try std.testing.expectError(error.InvalidAreaBorder, s.preview(floor, &.{ .{ -10, -3 }, .{ 10, -3 } }));
    try s.add(floor, map_names.boundedName("Quarry"), try Path.fromSlice(&.{ .{ -10, 0 }, .{ 10, 0 } }), .second);
    try s.rebuild(floor);
    try std.testing.expectEqualStrings("Grove", s.titleAt(.{ 0, -3 }).?.constSlice());
    try std.testing.expectEqualStrings("Quarry", s.titleAt(.{ 0, -1 }).?.constSlice());
    try std.testing.expect(!s.canEnclose(floor, &.{ .{ -3, -1 }, .{ 3, -1 }, .{ 0, 3 } }));
}

test "shared borders divide the entire floor and can end on an earlier border" {
    const floor = terrain_grid.Floor.of(20, 20);
    var s = Set{ .base = map_names.boundedName("Coast") };
    defer s.deinit();
    const first = try Path.fromSlice(&.{ .{ -10, 0 }, .{ 0, -2 }, .{ 10, 0 } });
    try s.add(floor, map_names.boundedName("Quarry"), first, .second);
    try s.rebuild(floor);
    try std.testing.expectEqualStrings("Quarry", s.titleAt(.{ 1, -4 }).?.constSlice());
    try std.testing.expectEqualStrings("Coast", s.titleAt(.{ 1, 4 }).?.constSlice());
    const junction = try Path.fromSlice(&.{ .{ 0, -2 }, .{ 0, -10 } });
    try s.add(floor, map_names.boundedName("Mine"), junction, .first);
    try s.rebuild(floor);
    var total: f64 = 0;
    for (s.faces.items) |*face| total += face.outline.area();
    try std.testing.expectApproxEqAbs(@as(f64, 400), total, epsilon);
    for (0..21) |i| for (0..21) |j| {
        const point: Point = .{ @as(f32, @floatFromInt(i)) - 10, @as(f32, @floatFromInt(j)) - 10 };
        try std.testing.expect(s.containing(point) != null);
    };
}

fn junctionMap() !Set {
    const floor = terrain_grid.Floor.of(20, 20);
    var s = Set{ .base = map_names.boundedName("Coast") };
    errdefer s.deinit();
    try s.add(floor, map_names.boundedName("Quarry"), try Path.fromSlice(&.{ .{ -10, 0 }, .{ 0, 0 }, .{ 10, 0 } }), .second);
    try s.rebuild(floor);
    try s.add(floor, map_names.boundedName("Mine"), try Path.fromSlice(&.{ .{ 5, 0 }, .{ 5, -10 } }), .first);
    try s.rebuild(floor);
    try s.add(floor, map_names.boundedName("Shaft"), try Path.fromSlice(&.{ .{ 5, -5 }, .{ 10, -5 } }), .second);
    try s.rebuild(floor);
    return s;
}

test "moving a border point carries the junctions on its edges and keeps every area whole" {
    const floor = terrain_grid.Floor.of(20, 20);
    var s = try junctionMap();
    defer s.deinit();
    var moved = try s.reshape(floor, 0, .{ .move = .{ .index = 1, .to = .{ 0, 4 } } });
    defer moved.deinit();
    try std.testing.expectEqual(Point{ 5, 2 }, moved.borderPath(1, floor).buffer[0]);
    const branch = moved.borderPath(2, floor).buffer[0];
    try std.testing.expectApproxEqAbs(@as(f32, -4), branch[1], epsilon);
    try std.testing.expectEqualStrings("Quarry", moved.titleAt(.{ 0, 3 }).?.constSlice());
    var total: f64 = 0;
    for (s.faces.items, moved.faces.items) |*was, *now| {
        total += now.outline.area();
        try std.testing.expectEqual(was.parent, now.parent);
    }
    try std.testing.expectApproxEqAbs(@as(f64, 400), total, epsilon);
}

test "adding and removing points keeps junctions on the border" {
    const floor = terrain_grid.Floor.of(20, 20);
    var s = try junctionMap();
    defer s.deinit();
    var added = try s.reshape(floor, 0, .{ .insert = .{ .index = 2, .at = .{ 4, 0 } } });
    defer added.deinit();
    try std.testing.expectEqual(@as(usize, 4), added.borderPath(0, floor).len);
    var bent = try added.reshape(floor, 0, .{ .move = .{ .index = 2, .to = .{ 5, 3 } } });
    defer bent.deinit();
    var straight = try bent.reshape(floor, 0, .{ .remove = 2 });
    defer straight.deinit();
    try std.testing.expectEqual(@as(usize, 3), straight.borderPath(0, floor).len);
    try std.testing.expectEqual(@as(f32, 0), straight.borderPath(1, floor).buffer[0][1]);
    try std.testing.expectError(error.InvalidAreaBorder, s.reshape(floor, 0, .{ .remove = 0 }));
}

test "a border end slides along its boundary and a crossing is refused" {
    const floor = terrain_grid.Floor.of(20, 20);
    var s = try junctionMap();
    defer s.deinit();
    var slid = try s.reshape(floor, 0, .{ .move = .{ .index = 0, .to = .{ -12, 6 } } });
    defer slid.deinit();
    try std.testing.expectEqual(Point{ -10, 6 }, slid.borderPath(0, floor).buffer[0]);
    var branch = try s.reshape(floor, 1, .{ .move = .{ .index = 0, .to = .{ 2, 3 } } });
    defer branch.deinit();
    try std.testing.expectEqual(Point{ 2, 0 }, branch.borderPath(1, floor).buffer[0]);
    try std.testing.expectError(error.InvalidAreaBorder, s.reshape(floor, 0, .{ .move = .{ .index = 1, .to = .{ 8, -9 } } }));
}

test "a grip prefers a point over the line it sits on" {
    const floor = terrain_grid.Floor.of(20, 20);
    var s = try junctionMap();
    defer s.deinit();
    try std.testing.expectEqual(Grip{ .cut = 0, .index = 1, .part = .point, .at = .{ 0, 0 } }, s.grip(floor, .{ 0.4, 0.1 }, 0.5).?);
    try std.testing.expectEqual(Grip{ .cut = 1, .index = 0, .part = .end, .at = .{ 5, 0 } }, s.grip(floor, .{ 5.2, 0 }, 0.5).?);
    try std.testing.expectEqual(Grip{ .cut = 0, .index = 0, .part = .line, .at = .{ -5, 0 } }, s.grip(floor, .{ -5, 0.3 }, 0.5).?);
    try std.testing.expect(s.grip(floor, .{ -5, 3 }, 0.5) == null);
}

test "an interior junction stays fixed when a resized floor is saved and reopened" {
    const map_format = @import("map_format.zig");
    var map = try map_format.parse(
        \\version: 8
        \\floor: 20 20
        \\area_title: Coast
        \\area_border: {"title":"Quarry","path":[[-10,0],[10,0]],"side":"second"}
        \\area_border: {"title":"Mine","path":[[5,0],[0,-10]],"side":"first"}
    );
    defer map.deinit();
    map.floor_w = 10;
    try map.areas.rebuild(map.floor());
    const text = try map_format.encode(&map);
    defer std.heap.page_allocator.free(text);
    var saved = try map_format.parse(text);
    defer saved.deinit();
    saved.floor_w = 20;
    try saved.areas.rebuild(saved.floor());
    try std.testing.expectEqual(Point{ 5, 0 }, saved.areas.borderPath(1, saved.floor()).buffer[0]);
}

test "crossing from an exact shared edge uses that edge as the direction" {
    const polygon = Polygon{ .vertices = try Polygon.Vertices.fromSlice(&.{ .{ -10, 0 }, .{ 0, 0 }, .{ 0, 10 }, .{ -10, 10 } }) };
    for ([_]f32{ 0, @floatCast(-epsilon / 2) }) |x| {
        try std.testing.expectEqual(Direction.east, polygon.crossedEdge(.{ x, 0.1 }, .{ -0.15, 0.01 }));
    }
}

test "a projection that rounds to a vertex uses the vertex index" {
    const polygon = Polygon{ .vertices = try Polygon.Vertices.fromSlice(&.{ .{ 50, 128 }, .{ 70, 117 }, .{ 128, 128 } }) };
    const hit = polygon.nearest(.{ 49.999996, 127.999992 });
    try std.testing.expectEqual(@as(usize, 0), hit.index);
    try std.testing.expectEqual(@as(f64, 0), hit.t);
}
