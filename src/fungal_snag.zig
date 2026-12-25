const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const gen = @import("generation.zig");
const grove = @import("grove.zig");
const mushroom = @import("mushroom.zig");
const paper = @import("paper.zig");
const trunks = @import("trunks.zig");
const wardrobe = @import("wardrobe.zig");
const Flex = @import("foliage.zig").Flex;
const Part = wardrobe.Part;
const Random = std.Random;
const V = rl.Vector3;
const v = V.init;
const between = calc.between;
const tau = std.math.tau;
const tint = paper.tint;

const columns = trunks.rim.len;
const max_shelves = 18;
const max_boils = 16;
const max_rooted = 5;
const max_climbing = 5;
const max_sprouts = max_rooted + max_climbing;
const shelf_sectors = 6;
const shelf_sweep: f32 = 1.7;
const mold_depth: f32 = 0.06;
const mold_tuck: f32 = 0.012;

pub const sprout_parts = mushroom.Parts{ .cap = .fungal_snag_caps, .gills = .fungal_snag_gills, .stalk = .fungal_snag_stems };

const Shelf = struct { height: f32, yaw: f32, radius: f32, age: f32, seed: u64 };
const Boil = struct { height: f32, yaw: f32, radius: f32 };
const Sprout = struct { height: f32 = 0, yaw: f32, distance: f32, scale: f32, seed: u64 };

pub const Growth = struct {
    trunk: trunks.Limb,
    edge: [columns]f32,
    depth: [columns]f32,
    shelves: std.BoundedArray(Shelf, max_shelves) = .{},
    boils: std.BoundedArray(Boil, max_boils) = .{},
    sprouts: std.BoundedArray(Sprout, max_sprouts) = .{},
    crown: std.BoundedArray(Sprout, max_sprouts) = .{},

    pub fn init(trunk: trunks.Limb, seed: u64, style: gen.FungalSnag) Growth {
        var prng = Random.DefaultPrng.init(seed ^ calc.seed_mix);
        const r = prng.random();
        const top = trunk.tip().y;
        const climb: f32 = switch (style.spread) {
            .creeping => 0.36,
            .climbing => 0.62,
            .engulfed => 0.92,
        };
        var g = Growth{ .trunk = trunk, .edge = undefined, .depth = undefined };
        for (&g.edge, &g.depth, 0..) |*edge, *depth, k| {
            edge.* = top * climb * if (k % 2 == 0) between(r, 0.8, 1.2) else between(r, 0.4, 0.75);
            depth.* = mold_depth * between(r, 0.6, 1.4);
        }

        const girth = gen.sized(style.shelves, 0.72, 1.3);
        var yaw = r.float(f32) * tau;
        const face = yaw;
        var height = between(r, 0.3, 0.45);
        grown: while (height < top * climb) {
            const tiers = 2 + r.uintLessThan(usize, 3);
            const broadest = r.uintLessThan(usize, tiers);
            const widest = between(r, 0.36, 0.5) * std.math.lerp(1, 0.62, height / top);
            for (0..tiers) |tier| {
                const away = @abs(calc.number(tier) - calc.number(broadest));
                g.shelves.append(.{
                    .height = height,
                    .yaw = yaw + between(r, -0.45, 0.45),
                    .radius = widest * girth * (1 - 0.2 * away),
                    .age = r.float(f32),
                    .seed = r.int(u64),
                }) catch break :grown;
                height += between(r, 0.14, 0.2) * girth;
                if (height > top * 0.94) break :grown;
            }
            yaw += between(r, 1.7, 2.9);
            height += between(r, 0.06, 0.3);
        }

        for (0..max_boils) |k| {
            const boil = Boil{ .height = between(r, 0.06, 0.85) * climb * top, .yaw = calc.goldenTurn(face + 1, k), .radius = between(r, 0.06, 0.14) };
            if (calc.number(k) < max_boils * climb) g.boils.appendAssumeCapacity(boil);
        }

        const rooted: usize, const climbing: usize, const broken: usize = switch (style.caps) {
            .bare => .{ 0, 0, 0 },
            .sprouting => .{ 3, 2, 1 },
            .crowded => .{ max_rooted, max_climbing, 3 },
        };
        const front = r.float(f32) * tau;
        for (0..max_rooted) |k| {
            const s = Sprout{ .yaw = calc.goldenTurn(front, k), .distance = between(r, 0.44, 0.64), .scale = between(r, 0.5, 1), .seed = r.int(u64) };
            if (k < rooted) g.sprouts.appendAssumeCapacity(s);
        }
        for (0..max_climbing) |k| {
            const at = top * climb * between(r, 0.45, 1.25);
            const s = Sprout{ .height = @min(at, top * 0.9), .yaw = calc.goldenTurn(front + 2, k), .distance = 0, .scale = between(r, 0.45, 0.75), .seed = r.int(u64) };
            if (k < climbing) g.sprouts.appendAssumeCapacity(s);
        }
        for (0..broken) |k| {
            g.crown.appendAssumeCapacity(.{ .yaw = calc.goldenTurn(front + 1, k), .distance = 0.05, .scale = between(r, 0.6, 0.95) * (1 - 0.15 * calc.number(k)), .seed = r.int(u64) });
        }
        return g;
    }

    fn radiusAt(g: *const Growth, segment: usize, along: f32) f32 {
        return std.math.lerp(g.trunk.nodes[segment].r, g.trunk.nodes[segment + 1].r, along);
    }

    pub fn onSegment(g: *const Growth, b: *grove.Builder, i: usize) void {
        const low = g.trunk.nodes[i].p.y;
        const high = g.trunk.nodes[i + 1].p.y;
        const skin = Skin{ .b = b, .low = low, .rise = high - low };
        g.mold(skin, i);
        for (g.boils.constSlice()) |boil| {
            if (boil.height < low or boil.height >= high) continue;
            const out = around(boil.yaw);
            const reach = g.radiusAt(i, (boil.height - low) / skin.rise) + mold_depth * 0.4;
            swelling(skin, out.scale(reach).add(v(0, boil.height, 0)), out, boil.radius);
        }
        for (g.shelves.constSlice()) |s| {
            if (s.height < low or s.height >= high) continue;
            shelf(skin, s, g.radiusAt(i, (s.height - low) / skin.rise));
        }
        for (g.sprouts.constSlice()) |s| {
            if (s.height >= high or (s.height < low and i != 0)) continue;
            var held = s;
            if (s.height > 0) held.distance = g.radiusAt(i, (s.height - low) / skin.rise) * 0.8;
            sprout(skin, held, if (s.height > 0) bark_cap else foot_cap);
        }
    }

    pub fn onBreak(g: *const Growth, b: *grove.Builder) void {
        for (g.crown.constSlice()) |s| sprout(.{ .b = b }, s, crown_cap);
    }

    fn mold(g: *const Growth, skin: Skin, segment: usize) void {
        var low: [columns]V = undefined;
        var high: [columns]V = undefined;
        for (trunks.rim, g.edge, g.depth, &low, &high) |unit, edge, depth, *a, *z| {
            const from = skin.low;
            const to = @min(from + skin.rise, @max(from, edge));
            a.* = g.coat(segment, unit, from, edge, depth);
            z.* = g.coat(segment, unit, to, edge, depth);
        }
        const color = Part.fungal_snag_mold.color();
        for (0..columns) |k| {
            const j = (k + 1) % columns;
            const shade = tint(color, if (k % 2 == 0) 0.94 else 1.05);
            skin.panel(.fungal_snag_mold, low[k], high[k], high[j], shade);
            skin.panel(.fungal_snag_mold, low[k], high[j], low[j], shade);
        }
    }

    fn coat(g: *const Growth, segment: usize, unit: V, y: f32, edge: f32, depth: f32) V {
        const from = g.trunk.nodes[segment].p.y;
        const along = (y - from) / (g.trunk.nodes[segment + 1].p.y - from);
        const swell = depth * @sqrt(calc.ramp(edge - y, 0, edge));
        const reach = g.radiusAt(segment, along) + swell - mold_tuck;
        return v(unit.x * reach, y, unit.z * reach);
    }
};

const cap_pigment = Part.fungal_snag_caps.pigment();
const foot_cap = mushroom.Cap{ .stalk = 0.48, .radius = 0.2, .dome = 0.17, .stem = 0.05, .sweep = 0.12, .shoulder = 0.6, .color = cap_pigment };
const bark_cap = mushroom.Cap{ .stalk = 0.26, .radius = 0.22, .dome = 0.17, .stem = 0.08, .sweep = 0.3, .shoulder = 0.6, .color = cap_pigment };
const crown_cap = mushroom.Cap{ .stalk = 0.34, .radius = 0.24, .dome = 0.2, .stem = 0.08, .sweep = 0.2, .shoulder = 0.6, .color = cap_pigment };
const old_shelf: u24 = 0x7d5a44;

fn around(yaw: f32) V {
    return paper.circlePoint(v(0, 0, 0), 1, yaw);
}

// Heights become fractions of a trunk segment, so growth follows the posed trunk.
const Skin = struct {
    b: *grove.Builder,
    low: f32 = 0,
    rise: f32 = 1,
    flex: ?Flex = null,

    pub fn face(s: Skin, part: Part, a: V, b: V, c: V, color: rl.Color) void {
        const list = &s.b.list;
        const first = list.items.len;
        s.b.part = part;
        s.b.tri(a, b, c, color);
        if (s.b.failed) return;
        for (list.items[first..]) |*vertex| {
            if (s.flex) |flex| vertex.arm = flex.arm(vertex.p);
            vertex.p.y = (vertex.p.y - s.low) / s.rise;
        }
    }

    fn panel(s: Skin, part: Part, a: V, b: V, c: V, color: rl.Color) void {
        if (rl.math.vector3Length(b.subtract(a).crossProduct(c.subtract(a))) < 1e-6) return;
        s.face(part, a, b, c, color);
    }
};

fn sprout(skin: Skin, s: Sprout, spec: mushroom.Cap) void {
    var prng = Random.DefaultPrng.init(s.seed);
    const root = around(s.yaw).scale(s.distance).add(v(0, s.height, 0));
    var held = skin;
    held.flex = .leaves(root, 0, spec.stalk * s.scale);
    mushroom.stalked(held, prng.random(), sprout_parts, .{}, root, s.yaw, spec, s.scale);
}

fn swelling(skin: Skin, at: V, out: V, radius: f32) void {
    const sides = 6;
    const side = calc.rightXZ(out);
    const color = Part.fungal_snag_mold.color();
    var edge: [sides]V = undefined;
    for (&edge, 0..) |*p, k| {
        const a = tau * calc.number(k) / sides;
        p.* = at.add(side.scale(@cos(a) * radius)).add(v(0, @sin(a) * radius * 1.2, 0)).subtract(out.scale(radius * 0.4));
    }
    const peak = at.add(out.scale(radius * 0.6)).add(v(0, radius * 0.2, 0));
    for (edge, 0..) |p, k| {
        skin.face(.fungal_snag_mold, peak, p, edge[(k + 1) % sides], tint(color, 1.02 + 0.09 * calc.number(k % 2)));
    }
}

fn shelf(skin: Skin, s: Shelf, trunk_radius: f32) void {
    var prng = Random.DefaultPrng.init(s.seed);
    const r = prng.random();
    const out = around(s.yaw);
    const side = calc.rightXZ(out);
    const thick = s.radius * between(r, 0.26, 0.36);
    const droop = s.radius * between(r, 0.02, 0.2);
    const hub = out.scale(trunk_radius * 0.7).add(v(0, s.height, 0));
    const crest = hub.add(v(0, thick * 0.7, 0));
    const root = hub.subtract(v(0, thick * 1.05, 0));
    var mid: [shelf_sectors + 1]V = undefined;
    var rim: [shelf_sectors + 1]V = undefined;
    var lip: [shelf_sectors + 1]V = undefined;
    for (&mid, &rim, &lip, 0..) |*m, *e, *l, k| {
        const a = std.math.lerp(-shelf_sweep, shelf_sweep, calc.number(k) / shelf_sectors);
        const reach = s.radius * between(r, 0.9, 1.1);
        const way = out.scale(@cos(a)).add(side.scale(@sin(a) * 1.12));
        const lift = between(r, -0.05, 0.05) * s.radius - droop;
        m.* = hub.add(way.scale(reach * 0.74)).add(v(0, thick * 0.5 - droop * 0.4, 0));
        e.* = hub.add(way.scale(reach)).add(v(0, lift, 0));
        l.* = hub.add(way.scale(reach * 0.93)).add(v(0, lift - thick * 0.42, 0));
    }
    const cap = Part.fungal_snag_shelves;
    const pale = Part.fungal_snag_gills;
    const skin_color = rl.colorLerp(cap.color(), wardrobe.hexColor(old_shelf, 255), s.age);
    const flesh = tint(skin_color, 0.94);
    for (0..shelf_sectors) |k| {
        const shade = between(r, 0.92, 1.08);
        const heart = tint(skin_color, 0.76 * shade);
        const band = tint(rl.colorLerp(skin_color, pale.color(), 0.45), 1.04 * shade);
        const edge = tint(pale.color(), 1.04 * shade);
        skin.face(cap, crest, mid[k], mid[k + 1], heart);
        skin.face(cap, mid[k], rim[k], rim[k + 1], band);
        skin.face(cap, mid[k], rim[k + 1], mid[k + 1], band);
        skin.face(pale, rim[k], lip[k], lip[k + 1], edge);
        skin.face(pale, rim[k], lip[k + 1], rim[k + 1], edge);
        skin.face(pale, root, lip[k + 1], lip[k], tint(pale.color(), 0.78 * shade));
    }
    for ([_]usize{ 0, shelf_sectors }) |k| {
        const fan = [_]V{ crest, mid[k], rim[k], lip[k] };
        for (fan[0 .. fan.len - 1], fan[1..]) |a, b| {
            if (k == 0) skin.face(cap, root, b, a, flesh) else skin.face(cap, root, a, b, flesh);
        }
    }
}

test "shelves and boils face outward and shelves are closed" {
    const shapes = [_]struct { emit: *const fn (Skin, u64) void, closed: bool }{
        .{ .closed = true, .emit = struct {
            fn emit(skin: Skin, seed: u64) void {
                shelf(skin, .{ .height = 1, .yaw = calc.number(seed), .radius = 0.4, .age = 0.5, .seed = seed }, 0.25);
            }
        }.emit },
        .{ .closed = false, .emit = struct {
            fn emit(skin: Skin, seed: u64) void {
                const out = around(calc.number(seed));
                swelling(skin, out.scale(0.3).add(v(0, 1, 0)), out, 0.1);
            }
        }.emit },
    };
    for (shapes) |shape| for (0..64) |seed| {
        var b = grove.Builder{};
        defer b.list.deinit(std.heap.page_allocator);
        shape.emit(.{ .b = &b }, seed);
        const list = b.list.items;
        var middle = calc.zero;
        for (list) |vertex| middle = middle.add(vertex.p.scale(1 / calc.number(list.len)));
        var volume: f32 = 0;
        for (0..list.len / 3) |i| {
            const a, const c, const d = .{ list[3 * i].p.subtract(middle), list[3 * i + 1].p.subtract(middle), list[3 * i + 2].p.subtract(middle) };
            volume += a.dotProduct(c.crossProduct(d)) / 6;
        }
        try std.testing.expect(volume > 0);
        if (!shape.closed) continue;
        for (list, 0..) |a, i| {
            const next = list[i - i % 3 + (i + 1) % 3].p;
            var reverse: usize = 0;
            for (list, 0..) |c, j| {
                const d = list[j - j % 3 + (j + 1) % 3].p;
                reverse += @intFromBool(std.meta.eql(a.p, d) and std.meta.eql(next, c.p));
            }
            try std.testing.expectEqual(1, reverse);
        }
    };
}

test "each spread climbs higher than the last and bare snags carry no mushrooms" {
    for (0..48) |seed| {
        const trunk = trunks.grow(.{ .x = 0, .z = 0, .scale = 1, .seed = seed, .snag = true, .fungal = true }, .{}).trunk;
        var last: f32 = 0;
        for (std.enums.values(@FieldType(gen.FungalSnag, "spread"))) |spread| {
            const g = Growth.init(trunk, seed, .{ .spread = spread, .caps = .bare });
            const highest = std.mem.max(f32, &g.edge);
            try std.testing.expect(highest > last);
            last = highest;
            try std.testing.expect(g.shelves.len > 0);
            for (g.shelves.constSlice()) |s| try std.testing.expect(s.height > 0 and s.height < trunk.tip().y);
            try std.testing.expectEqual(0, g.sprouts.len + g.crown.len);
        }
    }
}

test "growth stays on the trunk and off the ground however the snag stands" {
    const reach = 1.15;
    for (0..24) |seed| for ([_]f32{ 0.2, 1, 12 }) |scale| {
        const p = @import("placement.zig").Placement{ .kind = .fungal_snag, .x = 3, .z = -2, .seed = seed, .scale = scale, .yaw = 35 * calc.number(seed), .lean = 30, .lean_dir = 47 * calc.number(seed) };
        const t = @import("arena.zig").treeOf(p);
        const trunk = trunks.grow(t, .{}).trunk;
        var b = grove.Builder{};
        defer b.list.deinit(std.heap.page_allocator);
        b.tree(t);
        try std.testing.expect(!b.failed);
        for (b.list.items) |vertex| switch (wardrobe.partAt(vertex.uv.x).?) {
            .fungal_snag_shelves, .fungal_snag_mold => {
                var nearest: f32 = std.math.inf(f32);
                for (trunk.nodes[0 .. trunk.len - 1], trunk.nodes[1..trunk.len]) |low, high| {
                    const along = calc.ramp(vertex.p.y, low.p.y, high.p.y);
                    nearest = @min(nearest, vertex.p.distance(rl.math.vector3Lerp(low.p, high.p, along)));
                }
                try std.testing.expect(nearest < reach * scale);
                try std.testing.expect(vertex.p.y > trunk.nodes[0].p.y - 0.13 * scale);
            },
            else => {},
        };
    };
}

test "a fungal snag costs no more than a leafy tree" {
    var most = [2]usize{ 0, 0 };
    for (0..64) |seed| for ([_]@import("placement.zig").Kind{ .tree, .fungal_snag }, &most) |kind, *count| {
        var b = grove.Builder{ .recipes = .{ .fungal_snag = .{ .spread = .engulfed, .caps = .crowded } } };
        defer b.list.deinit(std.heap.page_allocator);
        b.tree(@import("arena.zig").treeOf(.{ .kind = kind, .x = 0, .z = 0, .seed = seed }));
        count.* = @max(count.*, b.list.items.len / 3);
    };
    std.debug.print("triangles at most: tree {d}, fungal snag {d}\n", .{ most[0], most[1] });
    try std.testing.expect(most[1] <= most[0]);
}
