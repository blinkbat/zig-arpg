const std = @import("std");
const rl = @import("raylib");
const wardrobe = @import("wardrobe.zig");
const render_target = @import("render_target.zig");
const placement = @import("placement.zig");
const terrain = @import("terrain_grid.zig");
const Part = wardrobe.Part;
const Material = wardrobe.Material;
const Pattern = wardrobe.Pattern;
const Strata = wardrobe.Strata;
const Looks = wardrobe.Looks;
const Cuts = wardrobe.Cuts;
const Fitting = wardrobe.Fitting;
const unit = wardrobe.unit;
const materialOf = wardrobe.materialOf;
const part_count = wardrobe.part_count;
const tile_side = wardrobe.tile_side;
const solid_parts = wardrobe.solid_parts;
const uncut_alpha = wardrobe.uncut_alpha;
const max_cuts = wardrobe.max_cuts;
const cut_band_start = wardrobe.cut_band_start;
const stains = wardrobe.stains;

const ink_bits = std.math.log2_int_ceil(usize, wardrobe.ink_levels);
const ink_mask = (1 << ink_bits) - 1;
comptime {
    std.debug.assert(std.math.isPowerOfTwo(tile_side));
    std.debug.assert(tile_side * ink_bits <= @bitSizeOf(u16));
}

const PartFlags = packed struct {
    plant: bool,
    local_uv: bool,
    paper: bool,
    varied: bool,
    masonry: bool,
    crystal: bool,

    fn mask(comptime field: []const u8) u32 {
        return 1 << @bitOffsetOf(PartFlags, field);
    }
};

fn glslInk(comptime c: [3]f32) []const u8 {
    return std.fmt.comptimePrint("vec3({s},{s},{s})", .{ render_target.glslFloat(c[0]), render_target.glslFloat(c[1]), render_target.glslFloat(c[2]) });
}

const part_registers = std.math.divCeil(usize, part_count, 4) catch unreachable;

// NVIDIA gives every array element its own register, so four parts share one.
fn fourPerRegister(comptime T: []const u8, comptime empty: []const u8, comptime values: *const [part_count][]const u8) [part_registers][]const u8 {
    var groups: [part_registers][]const u8 = undefined;
    for (&groups, 0..) |*group, i| {
        var lanes: [4][]const u8 = @splat(empty);
        for (&lanes, 0..) |*lane, k| if (4 * i + k < part_count) {
            lane.* = values[4 * i + k];
        };
        group.* = std.fmt.comptimePrint("{s}({s},{s},{s},{s})", .{ T, lanes[0], lanes[1], lanes[2], lanes[3] });
    }
    return groups;
}

const shader_material_data = blk: {
    @setEvalBranchQuota(100_000);
    const fmt = std.fmt.comptimePrint;
    const source = fmt(
        "const int clothStart = {d}, heroParts = {d}, partCount = {d}, propBandStart = {d}, steelBand = {d}, bandStride = {d}, tileSide = {d}, tilePhaseBits = {d}, eyeGlowBand = {d}, inkBits = {d}, inkMask = {d};\n" ++
            "const int cutBandStart = {d}, maxCuts = {d}, uncutAlpha = {d}, solidPartCount = {d};\n" ++
            "const int settingsRow = {d}, dyeRow = {d}, rangeRow = {d}, finishRow = {d}, gradeRow = {d};\n" ++
            "const float authoredShininess = {s};\n" ++
            "const float inkNeutral = {s}, inkVariance = {s}, ownGlow = {s};\n",
        .{
            wardrobe.first_cloth_band,                      wardrobe.hero_parts,                        part_count,  wardrobe.prop_band_start, wardrobe.steel_band,                wardrobe.band_stride,          tile_side,                       std.math.log2_int(usize, tile_side), wardrobe.eye_glow_band,          ink_bits,                                        ink_mask,
            cut_band_start,                                 max_cuts,                                   uncut_alpha, solid_parts.len,          @intFromEnum(MaterialRow.settings), @intFromEnum(MaterialRow.dye), @intFromEnum(MaterialRow.range), @intFromEnum(MaterialRow.finish),    @intFromEnum(MaterialRow.grade), render_target.glslFloat(unit(wardrobe.neutral)), render_target.glslFloat(wardrobe.ink_neutral),
            render_target.glslFloat(wardrobe.ink_variance), render_target.glslFloat(wardrobe.own_glow),
        },
    );
    var inks: [stains.len][]const u8 = undefined;
    for (stains, &inks) |c, *ink| ink.* = glslInk(c);
    var dyes: [part_count][]const u8 = undefined;
    var traits: [part_count][]const u8 = undefined;
    for (std.enums.values(Part), &dyes, &traits) |part, *dye, *trait| {
        const c = Material.fromPigment(part.pigment());
        dye.* = fmt("{d}u", .{std.mem.readInt(u32, &.{ c.red, c.green, c.blue, @as(u8, part.density()) }, .big)});
        const uv: enum { paper, local, world } = switch (wardrobe.part_models.get(part)) {
            .fish, .fireflies => unreachable,
            .cracked_fragment, .crystal, .crystalline_bud, .chest, .mimic, .iron_gate, .fog_door, .cave, .cliff_vines => .local,
            .rope_bridge, .wood_bridge, .drawbridge, .minecart, .track_switch, .track_barrier, .rockfall, .mine_track, .mine_cavern => .local,
            .ladder => .world,
            .hero, .pib, .golem => .paper,
            .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .skeleton_warrior, .bird, .dragonfly, .rat, .squirrel, .crab, .jellyfish, .bloat, .sporeling, .fire_imp, .slime, .regal_slime, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => .local,
            .tree, .bush, .snag, .fungal_snag, .grass, .arch, .pier, .wall, .gate, .brazier, .standing_torch, .wall_torch, .frost_bowl, .trunk_bridge, .snag_bridge, .floor, .boulder, .rock, .small_rocks, .stump, .tall_grass, .cattails, .flowers, .shipwreck, .crate, .barrel, .explosive_barrel, .plank, .floating_crate, .floating_barrel, .floating_plank, .mushroom_cluster, .puffballs, .broadcap, .bellcap, .tablecap, .great_twinned_toad, .stalagmite, .rock_shelf, .basalt_columns, .basalt_column, .basalt_row, .basalt_trio, .basalt_stubs, .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge, .crystal_growth, .floor_crystals, .wall_crystals, .luido, .wunda, .wolf, .wagon, .tent, .campfire, .smoldering_campfire, .lantern_post, .log_seat, .sack, .weapon_rack, .goods_table, .bedroll, .ricochet_stone, .hook_pole, .huddled_corpse, .lying_corpse, .pointing_corpse, .huddled_skeleton, .lying_skeleton, .pointing_skeleton, .small_snag, .large_tombstone, .small_tombstone, .crumbled_tombstone, .broken_wagon, .candles, .melting_candles, .candelabra, .ritual_stand => .world,
        };
        const cover_slot: u32 = if (part.cover()) |painted| @as(u32, @intFromEnum(painted)) + 1 else 0;
        const flags = PartFlags{ .plant = part.procedural(), .local_uv = uv != .world, .paper = uv == .paper, .varied = part.varied(), .masonry = wardrobe.part_models.get(part).ruin(), .crystal = part.crystal() };
        const bits: std.meta.Int(.unsigned, @bitSizeOf(PartFlags)) = @bitCast(flags);
        trait.* = fmt("{d}", .{bits | cover_slot << @bitSizeOf(PartFlags)});
    }
    const covers = std.enums.values(terrain.Cover);
    var cover_parts: [covers.len][]const u8 = undefined;
    var cover_tufts: [covers.len][]const u8 = undefined;
    var edge_scales: [covers.len][]const u8 = undefined;
    for (covers, &edge_scales) |c, *scale| scale.* = render_target.glslVec(wardrobe.cover_looks.get(c).edge_scale);
    const edge_scale_list = edge_scales;
    for (covers, &cover_parts, &cover_tufts) |c, *part, *tuft| {
        part.* = fmt("{d}", .{@intFromEnum(Part.ofCover(c))});
        tuft.* = render_target.glslFloat(Part.ofCover(c).tufts());
    }
    const cover_part_list = cover_parts;
    const cover_tuft_list = cover_tufts;
    const patterns = std.enums.values(Pattern);
    var means: [patterns.len][]const u8 = undefined;
    var rows: [patterns.len * tile_side][]const u8 = undefined;
    for (patterns, 0..) |pattern, i| {
        means[i] = glslInk(pattern.meanInk());
        for (0..tile_side) |y| {
            var bits: u16 = 0;
            for (0..tile_side) |x| {
                const ink = pattern.pixel(x, y);
                std.debug.assert(ink < wardrobe.ink_levels);
                bits |= @as(u16, ink) << @intCast(ink_bits * x);
            }
            rows[i * tile_side + y] = fmt("{d}", .{bits});
        }
    }
    const ink_list = inks;
    const mean_list = means;
    const dye_list = fourPerRegister("uvec4", "0u", &dyes);
    const trait_list = fourPerRegister("ivec4", "0", &traits);
    var solid_ids: [solid_parts.len][]const u8 = undefined;
    for (solid_parts, &solid_ids) |part, *id| id.* = fmt("{d}", .{@intFromEnum(part)});
    const solid_part_list = solid_ids;
    const row_list = rows;
    const array = render_target.glslArray;
    break :blk source ++ render_target.glslEnum(terrain.Border, "border") ++ fmt("const int borderCount = {d};\n", .{std.enums.values(terrain.Border).len}) ++ render_target.glslEnum(terrain.Cover, "cover") ++
        array("vec3", "stains", fmt("{d}", .{stains.len}), &ink_list) ++
        array("vec3", "meanInk", fmt("{d}", .{patterns.len}), &mean_list) ++
        array("uvec4", "partDyes", fmt("{d}", .{dye_list.len}), &dye_list) ++
        "vec4 partDye(int p) { uint dye = partDyes[p >> 2][p & 3]; return vec4(dye >> 24, dye >> 16 & 255u, dye >> 8 & 255u, dye & 255u); }\n" ++
        fmt("const int cliffPart = {d};\n", .{@intFromEnum(Part.cliff)}) ++
        array("int", "solidParts", "solidPartCount", &solid_part_list) ++
        fmt("const int sacPart = {d}, bloatEyePart = {d};\n", .{ @intFromEnum(Part.sac), @intFromEnum(Part.bloat_eye) }) ++
        fmt("const int snailShellPart = {d}, snailSpinesPart = {d}, golemToothBand = {d};\n", .{ @intFromEnum(Part.snail_shell), @intFromEnum(Part.snail_spines), wardrobe.golem_tooth_band }) ++
        fmt("const int toadIrisPart = {d}, toadPupilPart = {d};\n", .{ @intFromEnum(Part.toad_eyes), @intFromEnum(Part.toad_pupils) }) ++
        fmt("const int fogMistPart = {d}, fogSealedPart = {d};\n", .{ @intFromEnum(Part.fog_mist), @intFromEnum(Part.fog_sealed) }) ++
        fmt("const int coverCount = {d}, baseCover = {d};\n", .{ covers.len, @intFromEnum(terrain.Cover.base) }) ++
        array("int", "coverParts", "coverCount", &cover_part_list) ++
        array("vec2", "coverEdgeScale", "coverCount", &edge_scale_list) ++
        array("float", "coverTufts", "coverCount", &cover_tuft_list) ++
        array("ivec4", "partTraits", fmt("{d}", .{trait_list.len}), &trait_list) ++
        "int partTrait(int p) { return partTraits[p >> 2][p & 3]; }\n" ++
        fmt("bool partPlant(int p) {{ return (partTrait(p) & {d}) != 0; }}\n" ++
            "bool partLocalUV(int p) {{ return (partTrait(p) & {d}) != 0; }}\n" ++
            "bool partPaper(int p) {{ return (partTrait(p) & {d}) != 0; }}\n" ++
            "bool partVaried(int p) {{ return (partTrait(p) & {d}) != 0; }}\n" ++
            "bool partMasonry(int p) {{ return (partTrait(p) & {d}) != 0; }}\n" ++
            "bool partCrystal(int p) {{ return (partTrait(p) & {d}) != 0; }}\n" ++
            "int partCover(int p) {{ return (partTrait(p) >> {d}) - 1; }}\n", .{
            PartFlags.mask("plant"), PartFlags.mask("local_uv"), PartFlags.mask("paper"), PartFlags.mask("varied"), PartFlags.mask("masonry"), PartFlags.mask("crystal"), @bitSizeOf(PartFlags),
        }) ++
        array("int", "clothRows", fmt("{d}", .{rows.len}), &row_list);
};

pub const material_glsl = shader_material_data ++ render_target.luma_glsl ++
    "const vec3 gradeLuma = " ++ render_target.glslVec(wardrobe.grade_luma) ++ ";\n" ++
    render_target.glslChannels(Strata.Factors, "strata") ++ render_target.glslChannels(MaterialSettings, "material") ++
    render_target.glslChannels(wardrobe.VariationRange, "range") ++ @embedFile("hero_material.glsl");

const MaterialRow = enum { settings, dye, range, finish, grade };
const material_rows = @as(usize, @intFromEnum(MaterialRow.grade)) + wardrobe.grade_rows;
const material_columns = part_count + max_cuts;
const MaterialTexels = [material_rows][material_columns][4]f32;
const MaterialSettings = extern struct { pattern: f32, smoothness: f32, variance: f32, size: f32 };

fn writeMaterial(texels: *MaterialTexels, column: usize, part: Part, m: Material) void {
    const hsv = m.hsv();
    const dye = if (part.varied()) [3]f32{ hsv.x, hsv.y, hsv.z } else m.dyeUnit();
    const settings = MaterialSettings{
        .pattern = @floatFromInt(@intFromEnum(m.pattern)),
        .smoothness = unit(m.smoothness),
        .variance = m.textureVariance(part),
        .size = unit(m.size),
    };
    texels[@intFromEnum(MaterialRow.settings)][column] = @bitCast(settings);
    texels[@intFromEnum(MaterialRow.dye)][column] = .{ dye[0], dye[1], dye[2], @floatFromInt(@intFromEnum(part)) };
    texels[@intFromEnum(MaterialRow.range)][column] = @bitCast(m.variationRange());
    texels[@intFromEnum(MaterialRow.finish)][column] = .{ unit(m.metalness), unit(m.shininess), 0, 0 };
    for (m.grade(), 0..) |g, i| texels[@intFromEnum(MaterialRow.grade) + i][column] = .{ g.x, g.y, g.z, g.w };
}

fn materialTexels(looks: Looks, cuts: *const Cuts, texels: *MaterialTexels) void {
    for (texels) |*r| @memset(r, .{ 0, 0, 0, 0 });
    for (std.enums.values(Part), 0..) |part, i| writeMaterial(texels, i, part, materialOf(looks, part));
    for (&cuts.slots, part_count..) |*slot, column| if (slot.*) |cut| {
        writeMaterial(texels, column, cut.part, cut.tailor.over(materialOf(looks, cut.part)));
    };
}

fn sameMaterials(a: *const Looks, b: *const Looks) bool {
    inline for (comptime std.enums.values(Part)) |part| {
        const name = @tagName(part);
        if (!std.meta.eql(@field(a.*, name), @field(b.*, name))) return false;
    }
    return true;
}

pub const Finishes = struct {
    uniforms: render_target.Locations(Uniform),
    texture: ?rl.Texture2D = null,
    uploaded: ?struct { looks: Looks, cuts: Cuts } = null,

    const Uniform = enum { cliffStrata };

    pub fn require(shader: rl.Shader) !Finishes {
        return .{ .uniforms = try render_target.requireLocations(Uniform, shader) };
    }

    pub fn deinit(f: *Finishes) void {
        if (f.texture) |t| rl.unloadTexture(t);
        f.* = .{ .uniforms = f.uniforms };
    }

    pub fn apply(f: *Finishes, shader: rl.Shader, looks: Looks, cuts: *const Cuts) !void {
        var materials_changed = true;
        var strata_changed = true;
        if (f.uploaded) |*previous| {
            materials_changed = !sameMaterials(&previous.looks, &looks) or !std.meta.eql(previous.cuts, cuts.*);
            strata_changed = !std.meta.eql(previous.looks.strata, looks.strata);
        }
        if (materials_changed) {
            var texels: MaterialTexels = undefined;
            materialTexels(looks, cuts, &texels);
            try render_target.uploadFloat(&f.texture, &texels, material_columns, material_rows);
        }
        if (strata_changed) f.uniforms.put(shader, .cliffStrata, @as(rl.Vector4, @bitCast(looks.strata.factors())));
        if (materials_changed or strata_changed) f.uploaded = .{ .looks = looks, .cuts = cuts.* };
    }
};

test "Mother Lantern's texture is soft at low variance and keeps the full editing range" {
    var m = (Looks{}).lantern_head;
    var texels: MaterialTexels = undefined;
    writeMaterial(&texels, 0, .lantern_head, m);
    const settings: MaterialSettings = @bitCast(texels[@intFromEnum(MaterialRow.settings)][0]);
    try std.testing.expect(settings.variance > 0 and settings.variance < unit(m.variance) * 0.4);
    const shell = m.inks(.lantern_head);
    const other = m.inks(.larva_shell);
    try std.testing.expect(shell[3].r - shell[0].r < (other[3].r - other[0].r) / 2);
    try std.testing.expectEqual(unit(m.variance), m.textureVariance(.larva_shell));
    m.variance = 0;
    try std.testing.expectEqual(0, m.textureVariance(.lantern_head));
    m.variance = 255;
    try std.testing.expectEqual(1, m.textureVariance(.lantern_head));
}

test "material texture inputs ignore generator, water, and strata edits" {
    const original = Looks{};
    var changed = original;
    changed.generators.tree.trunk_height = if (original.generators.tree.trunk_height == .tall) .short else .tall;
    changed.water.reflection += 1;
    changed.strata.spacing ^= 1;
    try std.testing.expect(sameMaterials(&original, &changed));

    changed.bark.red ^= 1;
    try std.testing.expect(!sameMaterials(&original, &changed));
}

fn ownRed(p: *placement.Placement, part: Part, red: u8) void {
    const own = p.tailoring.at(part);
    own.set.insert(.red);
    own.values.red = red;
}

test "worn cuts keep their slots, a freed slot is reused, and the texture holds each cut after the parts" {
    var placements = [_]placement.Placement{
        .{ .kind = .tree, .x = 0, .z = 0 },
        .{ .kind = .tree, .x = 1, .z = 0 },
        .{ .kind = .gate, .x = 2, .z = 0 },
    };
    ownRed(&placements[0], .leaves, 10);
    ownRed(&placements[1], .leaves, 20);
    ownRed(&placements[2], .gate_stone, 30);
    var cuts = Cuts{};
    try cuts.sync(&placements);
    try std.testing.expectEqual(cut_band_start + 1, cuts.fitting(placements[1]).band(.leaves));
    try std.testing.expectEqual(Part.bark.band(), cuts.fitting(placements[1]).band(.bark));
    try std.testing.expectEqual(@as(u8, 2), cuts.fitting(placements[2]).solidAlpha(.gate_stone));
    try std.testing.expectEqual(uncut_alpha, (Fitting{}).solidAlpha(.stone));
    try std.testing.expectEqual(uncut_alpha - 1, (Fitting{}).solidAlpha(.rock));

    placements[0].tailoring = .{};
    try cuts.sync(&placements);
    try std.testing.expectEqual(Part.leaves.band(), cuts.fitting(placements[0]).band(.leaves));
    try std.testing.expectEqual(cut_band_start + 1, cuts.fitting(placements[1]).band(.leaves));
    ownRed(&placements[0], .bark, 40);
    try cuts.sync(&placements);
    try std.testing.expectEqual(cut_band_start, cuts.fitting(placements[0]).band(.bark));

    var texels: MaterialTexels = undefined;
    const looks = Looks{};
    materialTexels(looks, &cuts, &texels);
    const dye = @intFromEnum(MaterialRow.dye);
    try std.testing.expectEqual(@as(f32, @floatFromInt(@intFromEnum(Part.leaves))), texels[dye][part_count + 1][3]);
    var expected: MaterialTexels = undefined;
    var leaves = looks.leaves;
    leaves.red = 20;
    writeMaterial(&expected, 0, .leaves, leaves);
    for (0..material_rows) |row| try std.testing.expectEqual(expected[row][0], texels[row][part_count + 1]);
}

test "new cuts reuse holes in first-seen order even when a retained cut appears late" {
    var p = [_]placement.Placement{.{ .kind = .tree, .x = 0, .z = 0 }} ** 4;
    for (&p, 0..) |*tree, i| ownRed(tree, .leaves, @intCast(i + 1));
    var cuts = Cuts{};
    try cuts.sync(p[0..2]);
    try cuts.sync(&.{ p[2], p[2], p[1], p[3] });
    try std.testing.expectEqual(cut_band_start, cuts.fitting(p[2]).band(.leaves));
    try std.testing.expectEqual(cut_band_start + 1, cuts.fitting(p[1]).band(.leaves));
    try std.testing.expectEqual(cut_band_start + 2, cuts.fitting(p[3]).band(.leaves));
}

test "a map wearing more distinct looks than the shader holds is refused" {
    var crowd: [max_cuts + 1]placement.Placement = undefined;
    for (&crowd, 0..) |*p, i| {
        p.* = .{ .kind = .grass, .x = 0, .z = 0 };
        const own = p.tailoring.at(.blades);
        own.set = .initMany(&.{ .red, .green });
        own.values.red = @intCast(i % 256);
        own.values.green = @intCast(i / 256);
    }
    var cuts = Cuts{};
    try std.testing.expectError(error.TooManyLooks, cuts.sync(&crowd));
    try std.testing.expectEqualDeep(Cuts{}, cuts);
    try cuts.sync(crowd[0..max_cuts]);
    try std.testing.expectEqual(cut_band_start + max_cuts - 1, cuts.fitting(crowd[max_cuts - 1]).band(.blades));
    const before = cuts;
    try std.testing.expectError(error.TooManyLooks, cuts.sync(&crowd));
    try std.testing.expectEqualDeep(before, cuts);
}
