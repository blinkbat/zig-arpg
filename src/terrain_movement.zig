const std = @import("std");
const terrain = @import("terrain.zig");
const grid_data = @import("terrain_grid.zig");
const Vector3 = @import("raylib").Vector3;

const Rect = terrain.Rect;
const Cell = terrain.Cell;
const Ground = terrain.Ground;
const Window = grid_data.Window;
const Point = grid_data.Point;

fn walkableFloor(g: *const Ground) grid_data.Floor {
    return terrain.walkableOf(g.floor());
}

pub fn prepareRoutes(g: *Ground) void {
    if (g.flat) return;
    const shaped = (g.geometryWindow() orelse return).grow(1);
    const walkable = walkableFloor(g);
    var cells = g.floorWindow().cells();
    while (cells.next()) |c| {
        const m = grid_data.center(c);
        if (g.cells.at(c).flooded() or !terrain.onFloor(c, g.hx, g.hz)) continue;
        if (walkable.contains(m[0], m[1])) {
            const i, const j = grid_data.coords(c);
            if (i < shaped.i0 or i > shaped.i1 or j < shaped.j0 or j > shaped.j1 or !routeObstacles(g, c)) continue;
        }
        const anchor = fitRoutePoint(g, c, m) orelse {
            g.route_blocked.set(c);
            continue;
        };
        if (!std.meta.eql(anchor, m)) g.route_adjusted.set(c);
    }
}

fn fitRoutePoint(g: *const Ground, c: usize, m: [2]f32) ?[2]f32 {
    var x = m[0];
    var z = m[1];
    const walkable = walkableFloor(g);
    walkable.clamp(&x, &z);
    const height = g.rise(x, z);
    if (!g.push(&x, &z, terrain.body_clearance, height + grid_data.climb)) return null;
    const settled = g.rise(x, z);
    if (!walkable.contains(x, z) or grid_data.cellAt(x, z) != c or @abs(settled - height) > grid_data.stride_reach) return null;
    if (settled < height and !g.fitsBody(x, z, settled)) return null;
    return .{ x, z };
}

fn routeObstacles(g: *const Ground, c: usize) bool {
    const i, const j = grid_data.coords(c);
    const limit = g.cells.at(c).y + grid_data.climb;
    for (j -| 1..@min(grid_data.side, j + 2)) |z| {
        for (i -| 1..@min(grid_data.side, i + 2)) |x| {
            const k = g.cells.ref(grid_data.index(x, z));
            if (k.flooded() or k.upperBound() > limit) return true;
        }
    }
    return false;
}

pub fn routePoint(g: *const Ground, c: usize) [2]f32 {
    const m = grid_data.center(c);
    return if (g.route_adjusted.isSet(c)) fitRoutePoint(g, c, m).? else m;
}

fn clippedCell(k: Cell, c: usize, height: f32, comptime below: bool) ?Rect {
    const m = grid_data.center(c);
    var r = Rect.around(m[0], m[1], grid_data.cell / 2, grid_data.cell / 2);
    if (!k.sloped()) return if (if (below) k.y < height else k.y > height) r else null;
    if (k.gx != 0) {
        const cut = m[0] + (height - k.y) / k.gx;
        if ((k.gx > 0) != below) r.x0 = @max(r.x0, cut) else r.x1 = @min(r.x1, cut);
    } else {
        const cut = m[1] + (height - k.y) / k.gz;
        if ((k.gz > 0) != below) r.z0 = @max(r.z0, cut) else r.z1 = @min(r.z1, cut);
    }
    return if (r.x0 < r.x1 and r.z0 < r.z1) r else null;
}

pub fn push(g: *const Ground, x: *f32, z: *f32, radius: f32, above: f32) bool {
    if (g.flat) return true;
    for (0..3) |_| {
        var touched = false;
        const win = Window.around(x.*, z.*, radius, radius);
        var cells = win.cells();
        while (cells.next()) |c| {
            if (contact(g, c, x, z, radius, above, .walk)) touched = true;
        }
        if (!touched) return true;
    }
    return false;
}

pub fn clear(g: *const Ground, x: f32, z: f32, radius: f32, above: f32) bool {
    return clearCircle(g, x, z, radius, above, .walk);
}

pub fn fitsBody(g: *const Ground, x: f32, z: f32, y: f32) bool {
    return g.fitsBodyWithRadius(x, z, y, terrain.actor_radius);
}

pub fn supportsLanding(g: *const Ground, at: Vector3, rise_tolerance: f32) bool {
    return walkableFloor(g).contains(at.x, at.z) and @abs(g.rise(at.x, at.z) - at.y) <= rise_tolerance and
        g.fitsBody(at.x, at.z, at.y);
}

pub fn touchesDeepWater(g: *const Ground, p: Vector3, radius: f32) bool {
    return !g.clear(p.x, p.z, radius - terrain.touch_eps, std.math.inf(f32));
}

pub fn fitsBodyWithRadius(g: *const Ground, x: f32, z: f32, y: f32, radius: f32) bool {
    return g.clear(x, z, radius - terrain.touch_eps, y + grid_data.climb);
}

pub fn clearsAboveWithRadius(g: *const Ground, x: f32, z: f32, y: f32, radius: f32) bool {
    return clearCircle(g, x, z, radius - terrain.touch_eps, y + grid_data.climb, .above);
}

pub fn supportsStain(g: *const Ground, x: f32, z: f32, radius: f32, height: f32) bool {
    return clearCircle(g, x, z, radius, height - 0.01, .below) and clearCircle(g, x, z, radius, height + 0.01, .above);
}

const ContactMode = enum { walk, below, above };

fn clearCircle(g: *const Ground, x: f32, z: f32, radius: f32, height: f32, comptime mode: ContactMode) bool {
    if (g.flat) return true;
    const win = Window.around(x, z, radius, radius);
    var cells = win.cells();
    while (cells.next()) |c| {
        var px = x;
        var pz = z;
        if (contact(g, c, &px, &pz, radius, height, mode)) return false;
    }
    return true;
}

fn contact(g: *const Ground, c: usize, x: *f32, z: *f32, radius: f32, height: f32, comptime mode: ContactMode) bool {
    const k = g.cells.at(c);
    if (mode == .walk and k.flooded() and k.sloped()) {
        if (clippedCell(k, c, k.water, true)) |flooded| {
            if (terrain.pushOut(x, z, radius, flooded)) return true;
        }
    }
    const limit = if (mode == .walk and k.flooded() and !k.sloped()) -std.math.inf(f32) else height;
    const rect = clippedCell(k, c, limit, mode == .below);
    if (g.corners.at(c) == 0) return terrain.pushOut(x, z, radius, rect orelse return false);
    var rim: std.BoundedArray(Point, terrain.max_rim_points) = .{};
    for (0..grid_data.turns.len) |n| {
        if (g.bend(c, n)) |b| {
            const outer = g.cells.at(b.outside);
            const outer_contact = switch (mode) {
                .walk => outer.flooded() or outer.y > height,
                .below => outer.y < height,
                .above => outer.y > height,
            };
            if ((rect != null) != outer_contact) {
                var points = b.points(n);
                if (rect != null) {
                    rim.appendSliceAssumeCapacity(&points);
                } else {
                    std.mem.reverse(Point, &points);
                    if (terrain.polygonContact(x, z, radius, &([1]Point{b.corner} ++ points))) return true;
                }
                continue;
            }
        }
        rim.appendAssumeCapacity(grid_data.cornerOf(c, n));
    }
    return rect != null and terrain.polygonContact(x, z, radius, rim.constSlice());
}
