const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const wood = @import("trunks.zig");
const Bits = @import("arena_bits.zig");
const Near = @import("arena_buckets.zig").Near;
const V = @import("raylib").Vector3;
const v = V.init;
const Block = arena.Block;
const Tree = wood.Tree;
const floor_y = arena.floor_y;
const max_trees = arena.max_trees;
const ease = calc.ease;

pub const ground_feather: f32 = 0.13;
pub const sight_source_radius: f32 = 1.55;
pub const feather_ratio: f32 = 0.65;
pub const feather_cap: f32 = 0.32;

pub fn spansEye(bottom: f32, top: f32, eye: f32) bool {
    return bottom <= eye and eye < top;
}

fn transmission(occlusion: f32) f32 {
    return ease(1 - occlusion, 0, 1);
}

// Candidate sight blockers: blocks first, then trees. Only the words covering the loaded layout are touched.
pub const SightBlocks = struct {
    const capacity = arena.max_sight_blocks + max_trees;
    pub const max_words = Bits.wordsFor(capacity);
    const Word = std.math.IntFittingRange(0, max_words);
    const word_bits = @bitSizeOf(u64);
    const Range = struct { first: Word, end: Word };

    masks: [max_words]u64,
    first: Word,
    end: Word,

    pub fn initEmpty(n: usize) SightBlocks {
        var s: SightBlocks = undefined;
        s.first = @intCast(Bits.wordsFor(n));
        s.end = 0;
        @memset(s.masks[0..s.first], 0);
        return s;
    }

    fn include(s: *SightBlocks, word: Word) void {
        s.first = @min(s.first, word);
        s.end = @max(s.end, word + 1);
    }

    fn set(s: *SightBlocks, index: usize) void {
        Bits.set(&s.masks, index);
        s.include(@intCast(index / word_bits));
    }

    fn overlap(a: *const SightBlocks, b: *const SightBlocks) ?Range {
        const first = @max(a.first, b.first);
        const end = @min(a.end, b.end);
        return if (first < end) .{ .first = first, .end = end } else null;
    }
};

fn overlapsAxis(midpoint: f32, half: f32, center: f32, extent: f32) bool {
    return @abs(midpoint - center) < extent + @abs(half);
}

fn boxOnAxis(box: Block, comptime axis: arena.terrain.Axis, mid: f32, half: f32) bool {
    const center = if (axis == .x) box.x else box.z;
    const extent = if (axis == .x) box.extentX() else box.extentZ();
    return overlapsAxis(mid, half, center, extent + sight_source_radius);
}

fn treeOnAxis(tree: Tree, comptime axis: arena.terrain.Axis, mid: f32, half: f32) bool {
    return overlapsAxis(mid, half, if (axis == .x) tree.x else tree.z, tree.footRadius() + sight_source_radius);
}

const SightLine = struct {
    end: V,
    hx: f32,
    hz: f32,
    mid_x: f32,
    mid_z: f32,
    half_length: f32,
    ground: f32 = 0,
    object: f32 = 0,

    fn init(a: V, b: V) SightLine {
        const hx = (b.x - a.x) * 0.5;
        const hz = (b.z - a.z) * 0.5;
        return .{ .end = b, .hx = hx, .hz = hz, .mid_x = a.x + hx, .mid_z = a.z + hz, .half_length = @sqrt(hx * hx + hz * hz) };
    }

    // Separating axes for a sight segment and a rectangular post, in the post's own frame.
    fn consider(line: *SightLine, box: Block) void {
        const w = box.w;
        const d = box.d;
        const m = box.local(line.mid_x, line.mid_z);
        const h = box.turn.undo(line.hx, line.hz);
        const e = box.local(line.end.x, line.end.z);
        const past_face = @max(@abs(e.x) - w, @abs(e.y) - d);
        const gap_x = @abs(m.x) - @abs(h.x) - w;
        const gap_z = @abs(m.y) - @abs(h.y) - d;
        if (@max(gap_x, gap_z) >= sight_source_radius) return;
        const gap_normal = (@abs(h.y * m.x - h.x * m.y) - w * @abs(h.y) - d * @abs(h.x)) / line.half_length;
        const penetration = -@max(gap_x, gap_z, gap_normal);
        const feather = @min(feather_cap, @min(w, d) * feather_ratio);
        const extent = w * @abs(h.x) + d * @abs(h.y);
        line.record(penetration, feather, past_face, line.mid_x - box.x, line.mid_z - box.z, extent);
    }

    fn considerTree(line: *SightLine, t: Tree) void {
        const mx = line.mid_x - t.x;
        const mz = line.mid_z - t.z;
        const r = t.footRadius();
        var gap: f32 = -std.math.inf(f32);
        for (wood.normals) |n| {
            gap = @max(gap, @abs(mx * n.x + mz * n.z) - @abs(line.hx * n.x + line.hz * n.z) - r);
        }
        if (gap >= sight_source_radius) return;
        const support = r * wood.support(line.hx, line.hz);
        gap = @max(gap, (@abs(line.hz * mx - line.hx * mz) - support) / line.half_length);
        if (gap >= sight_source_radius) return;
        const past_face = wood.gauge(line.end.x - t.x, line.end.z - t.z) - r;
        const feather = @min(feather_cap, r * feather_ratio);
        line.record(-gap, feather, past_face, mx, mz, support);
    }

    fn record(line: *SightLine, penetration: f32, feather: f32, past_face: f32, mx: f32, mz: f32, axial_support: f32) void {
        // The penumbra starts at the back face and widens with the receiver's distance behind it.
        const extent = axial_support / line.half_length;
        const mid_offset = (mx * line.hx + mz * line.hz) / line.half_length;
        const behind = @max(0, line.half_length + mid_offset - extent);
        const in_front = @max(0, line.half_length - mid_offset - extent);
        const spread = @min(sight_source_radius, in_front) * @min(1, behind / (2 * line.half_length));
        const occlusion = (penetration + spread) / (@min(ground_feather, feather) + 2 * spread);
        line.ground = @max(line.ground, occlusion);
        if (past_face > 0) line.object = @max(line.object, penetration / feather);
    }

    fn coverage(line: SightLine) Coverage {
        return .{ .ground = transmission(line.ground), .object = transmission(line.object) };
    }
};

test "tree sight rejects wide gaps without changing coverage at the penumbra" {
    const unfiltered = struct {
        fn consider(line: *SightLine, tree: Tree) void {
            const mx = line.mid_x - tree.x;
            const mz = line.mid_z - tree.z;
            const r = tree.footRadius();
            var gap: f32 = -std.math.inf(f32);
            const past_face = wood.gauge(line.end.x - tree.x, line.end.z - tree.z) - r;
            for (wood.normals) |normal| {
                gap = @max(gap, @abs(mx * normal.x + mz * normal.z) - @abs(line.hx * normal.x + line.hz * normal.z) - r);
            }
            const support = r * wood.support(line.hx, line.hz);
            gap = @max(gap, (@abs(line.hz * mx - line.hx * mz) - support) / line.half_length);
            line.record(-gap, @min(feather_cap, r * feather_ratio), past_face, mx, mz, support);
        }
    }.consider;
    var faded = false;
    var clear = false;
    for ([_]f32{ 0, 0.37, 1 }) |slope| {
        const ray = SightLine.init(v(-5, 0, -5 * slope), v(5, 0, 5 * slope));
        const along = v(ray.hx / ray.half_length, 0, ray.hz / ray.half_length);
        const across = v(along.z, 0, -along.x);
        var tree = Tree{ .x = 0, .z = 0, .scale = 1.25, .seed = 0, .snag = false };
        const support = tree.footRadius() * wood.support(along.x, along.z);
        for ([_]f32{ -3, 0, 3 }) |offset| {
            for ([_]f32{ -support, 0, 0.2, 0.3, sight_source_radius - 0.00001, sight_source_radius, sight_source_radius + 0.00001, sight_source_radius + 1 }) |gap| {
                const at = along.scale(offset).add(across.scale(support + gap));
                tree.x = at.x;
                tree.z = at.z;
                var actual = ray;
                var expected = ray;
                actual.considerTree(tree);
                unfiltered(&expected, tree);
                try std.testing.expectEqual(expected.ground, actual.ground);
                try std.testing.expectEqual(expected.object, actual.object);
                faded = faded or (actual.ground > 0 and actual.ground < 1);
                clear = clear or actual.ground == 0;
            }
        }
    }
    try std.testing.expect(faded and clear);
}

pub const Coverage = struct { ground: f32 = 1, object: f32 = 1 };

pub const SightSource = union(enum) {
    observer,
    brazier: usize,

    pub const count = 1 + arena.max_braziers;

    pub fn index(self: SightSource) usize {
        return switch (self) {
            .observer => 0,
            .brazier => |i| i + 1,
        };
    }
};

pub const Geometry = struct {
    area: *arena.Arena,
    trunk_tops: []const f32,

    pub fn atEye(self: Geometry, relative_eye: f32, source: SightSource) EyeSection {
        const eye = floor_y + relative_eye;
        return .{ .eye = eye, .blocks = self.area.sightBlocksAt(eye, source), .trees = self.area.trees(), .trunk_tops = self.trunk_tops, .layout = &self.area.loaded_layout };
    }

    pub fn sightTransmission(self: Geometry, a: V, b: V) Coverage {
        return self.sightTransmissionFrom(a, b, .observer);
    }

    pub fn sightTransmissionFrom(self: Geometry, a: V, b: V, source: SightSource) Coverage {
        return self.forSource(a, source).transmission(a, b);
    }

    pub fn forSource(self: Geometry, a: V, source: SightSource) EyeSection {
        const eye = switch (source) {
            .observer => self.area.walkingEye(a),
            .brazier => self.area.groundMap().eye(a.x, a.z),
        };
        return self.atEye(eye, source);
    }

    pub fn sightCoverage(self: Geometry, a: V, b: V) f32 {
        const eye = self.area.walkingEye(a);
        if (!self.area.groundMap().overlooks(.{ a.x, a.z }, .{ b.x, b.z }, eye)) return 0;
        return self.atEye(eye, .observer).transmission(a, b).object;
    }
};

pub const EyeSection = struct {
    eye: f32,
    blocks: []const Block,
    trees: []const Tree,
    trunk_tops: []const f32,
    layout: ?*const arena.Layout = null,

    pub fn sightBlocks(self: EyeSection, comptime axis: arena.terrain.Axis, from: f32, to: f32) SightBlocks {
        const half = (to - from) * 0.5;
        const midpoint = from + half;
        const all = self.blocks;
        var candidates = SightBlocks.initEmpty(all.len + self.trees.len);
        for (all, 0..) |box, i| {
            if (axis == .x and !spansEye(box.bottom, box.top, self.eye)) continue;
            if (boxOnAxis(box, axis, midpoint, half)) candidates.set(i);
        }
        const first_tree = self.blocks.len;
        for (self.trees, 0..) |tree, i| {
            if (axis == .x and !spansEye(floor_y + tree.lift, self.trunk_tops[i], self.eye)) continue;
            if (treeOnAxis(tree, axis, midpoint, half)) candidates.set(first_tree + i);
        }
        return candidates;
    }

    pub fn revealCandidates(self: EyeSection, from: V, low: V, high: V) SightBlocks {
        const pad = arena.terrain.cell;
        const x = self.sightBlocks(.x, @min(from.x, low.x) - pad, @max(from.x, high.x) + pad);
        const z = self.sightBlocks(.z, @min(from.z, low.z) - pad, @max(from.z, high.z) + pad);
        var candidates = SightBlocks.initEmpty(self.blocks.len + self.trees.len);
        const shared = x.overlap(&z) orelse return candidates;
        for (shared.first..shared.end) |word| {
            const common = x.masks[word] & z.masks[word];
            if (common == 0) continue;
            candidates.masks[word] = common;
            candidates.include(@intCast(word));
        }
        return candidates;
    }

    pub fn revealAxis(self: EyeSection, comptime axis: arena.terrain.Axis, from: f32, to: f32, candidates: *const SightBlocks) SightBlocks {
        const half = (to - from) * 0.5;
        const midpoint = from + half;
        var result = SightBlocks.initEmpty(self.blocks.len + self.trees.len);
        if (candidates.first >= candidates.end) return result;
        var it = Bits.iterate(candidates.masks[candidates.first..candidates.end]);
        const base = @as(usize, candidates.first) * SightBlocks.word_bits;
        while (it.next()) |bit| {
            const i = base + bit;
            const overlaps = if (i < self.blocks.len)
                boxOnAxis(self.blocks[i], axis, midpoint, half)
            else
                treeOnAxis(self.trees[i - self.blocks.len], axis, midpoint, half);
            if (overlaps) result.set(i);
        }
        return result;
    }

    pub fn gridSightCoverage(self: EyeSection, a: V, b: V, columns: *const SightBlocks, rows: *const SightBlocks) Coverage {
        const shared = columns.overlap(rows) orelse return .{};
        var it = Bits.intersections(columns.masks[shared.first..shared.end], rows.masks[shared.first..shared.end]);
        var bit = it.next() orelse return .{};
        var line = SightLine.init(a, b);
        if (line.half_length < 0.001) return .{};
        const first_tree = self.blocks.len;
        const base = @as(usize, shared.first) * SightBlocks.word_bits;
        while (true) {
            const i = base + bit;
            if (i < first_tree) line.consider(self.blocks[i]) else line.considerTree(self.trees[i - first_tree]);
            if (line.object >= 1 and line.ground >= 1) return .{ .ground = 0, .object = 0 };
            bit = it.next() orelse break;
        }
        return line.coverage();
    }

    pub fn transmission(self: EyeSection, a: V, b: V) Coverage {
        if (self.blocks.len == 0 and self.trees.len == 0) return .{};
        var line = SightLine.init(a, b);
        if (line.half_length < 0.001) return .{};
        for (self.blocks) |box| {
            if (!spansEye(box.bottom, box.top, self.eye) or
                !boxOnAxis(box, .x, line.mid_x, line.hx) or !boxOnAxis(box, .z, line.mid_z, line.hz)) continue;
            line.consider(box);
            if (line.object >= 1 and line.ground >= 1) return .{ .ground = 0, .object = 0 };
        }
        var near = if (self.layout) |layout| layout.treesNear(a, b, sight_source_radius) else Near{ .all = self.trees.len };
        while (near.next()) |i| {
            const tree = self.trees[i];
            const top = self.trunk_tops[i];
            if (!spansEye(floor_y + tree.lift, top, self.eye) or
                !treeOnAxis(tree, .x, line.mid_x, line.hx) or !treeOnAxis(tree, .z, line.mid_z, line.hz)) continue;
            line.considerTree(tree);
            if (line.object >= 1 and line.ground >= 1) return .{ .ground = 0, .object = 0 };
        }
        return line.coverage();
    }

};

test "indexed sight keeps the same tree coverage as a full scan" {
    const scene = try arena.testArena();
    defer scene.destroy();
    var strong: usize = 0;
    var clear: usize = 0;
    for ([_]f32{ 0.6, 1.2, 2.8 }) |eye| {
        const indexed = scene.sight().atEye(eye, .observer);
        var scan = indexed;
        scan.layout = null;
        for (0..12) |i| for (0..12) |j| {
            const a = v(@as(f32, @floatFromInt(i)) - 6, 0, -8);
            const b = v(@as(f32, @floatFromInt(j)) - 6, 0, 8);
            const value = indexed.transmission(a, b);
            try std.testing.expectEqual(scan.transmission(a, b), value);
            if (value.ground < 1) strong += 1 else clear += 1;
        };
    }
    try std.testing.expect(strong != 0 and clear != 0);
}

test "sight masks retain only blockers at the eye's height" {
    const post = Block{ .x = 0, .z = 2, .w = 0.30, .d = 0.30, .bottom = 0, .top = 1 };
    const tree = Tree{ .x = 0, .z = 3, .scale = 1, .seed = 0, .snag = false, .lift = 2 };
    var section = EyeSection{ .eye = 0, .blocks = &.{post}, .trees = &.{tree}, .trunk_tops = &.{3} };
    const a = v(0, 0, 0);
    const b = v(0, 0, 6);
    for ([_]f32{ -1, 0, 1, floor_y + tree.lift, 3 }, [_]u64{ 0, 1, 0, 2, 0 }) |eye, bits| {
        section.eye = eye;
        const columns = section.sightBlocks(.x, a.x, b.x);
        const rows = section.sightBlocks(.z, a.z, b.z);
        try std.testing.expectEqual(bits, columns.masks[0] & rows.masks[0]);
        var line = SightLine.init(a, b);
        if (bits == 1) line.consider(post);
        if (bits == 2) line.considerTree(tree);
        try std.testing.expectEqual(line.coverage(), section.gridSightCoverage(a, b, &columns, &rows));
    }
}

test "shared sight blockers are visited in order across empty mask words" {
    var shared = Bits.intersections(&.{ 0b1011, 0b0010, 0b1001 }, &.{ 0b1110, 0b0100, 0b1001 });
    for ([_]usize{ 1, 3, 128, 131 }) |expected| try std.testing.expectEqual(expected, shared.next().?);
    try std.testing.expectEqual(@as(?usize, null), shared.next());
}

test "narrowed sight masks still index blockers past the first word" {
    const post = Block{ .x = 0, .z = 2, .w = 0.3, .d = 0.3, .top = 2 };
    var blocks: [129]Block = @splat(.{ .x = 40, .z = 40, .w = 0.3, .d = 0.3, .top = 2 });
    blocks[128] = post;
    const section = EyeSection{ .eye = 1, .blocks = &blocks, .trees = &.{}, .trunk_tops = &.{} };
    const a = v(0, 0, 0);
    const b = v(0, 0, 6);
    const candidates = section.revealCandidates(a, a, b);
    const columns = section.revealAxis(.x, a.x, b.x, &candidates);
    const rows = section.revealAxis(.z, a.z, b.z, &candidates);
    const overlap = columns.overlap(&rows).?;
    try std.testing.expectEqual(@as(usize, 2), overlap.first);
    try std.testing.expectEqual(@as(usize, 3), overlap.end);
    const direct = section.transmission(a, b);
    try std.testing.expect(direct.ground < 1);
    try std.testing.expectEqual(direct, section.gridSightCoverage(a, b, &columns, &rows));
}

test "a post casts a dense contact shadow and a wider penumbra behind it" {
    const source = v(0, 0, 0);
    const post = Block{ .x = 0, .z = 2, .w = 0.30, .d = 0.30, .top = 2 };
    var near = SightLine.init(source, v(0, 0, 2.5));
    var far = SightLine.init(source, v(0, 0, 6));
    near.consider(post);
    far.consider(post);
    try std.testing.expectEqual(@as(f32, 0), near.coverage().ground);
    try std.testing.expect(far.coverage().ground > 0.05 and far.coverage().ground < 0.5);
    try std.testing.expectEqual(@as(f32, 0), far.coverage().object);
}
