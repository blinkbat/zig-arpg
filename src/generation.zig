const std = @import("std");
const text_format = @import("text_format.zig");

pub const Tree = struct {
    trunk: enum { bent, straight, windswept } = .bent,
    branching: enum { spiral, opposite_pairs, whorled } = .spiral,
    crown: enum { natural, spreading, upright, weeping } = .natural,
    leaf_shape: enum { pads, oval, lance, lobed, fan } = .pads,
    arrangement: enum { tip_cluster, alternate, opposite, whorled } = .tip_cluster,
    fullness: enum { sparse, natural, dense } = .natural,
    leaf_size: enum { small, medium, large } = .medium,
    trunk_height: enum { short, medium, tall } = .medium,
    bough_height: enum { low, middle, high } = .middle,
    seed_variation: u16 = 0,
};

pub const Snag = struct {
    trunk: enum { twisted, straight, leaning } = .twisted,
    limbs: enum { jagged, reaching, drooping } = .jagged,
    crown: enum { split, splintered, single_spike } = .split,
    roots: enum { natural, buttressed, shallow } = .natural,
    seed_variation: u16 = 0,
};

pub const FungalSnag = struct {
    trunk: @FieldType(Snag, "trunk") = .twisted,
    limbs: @FieldType(Snag, "limbs") = .jagged,
    crown: @FieldType(Snag, "crown") = .split,
    roots: @FieldType(Snag, "roots") = .natural,
    spread: enum { creeping, climbing, engulfed } = .climbing,
    shelves: enum { small, medium, large } = .medium,
    caps: enum { bare, sprouting, crowded } = .sprouting,
    seed_variation: u16 = 0,

    pub fn bones(style: FungalSnag) Snag {
        var out: Snag = undefined;
        inline for (std.meta.fields(Snag)) |f| @field(out, f.name) = @field(style, f.name);
        return out;
    }
};

pub const Grass = struct {
    tuft: enum { mixed, sprigs, clumps } = .mixed,
    arrangement: enum { fan, radial, swept } = .fan,
    blade: enum { tapered, broad, needle } = .tapered,
    bend: enum { natural, upright, arching } = .natural,
    seed_variation: u16 = 0,
};

pub const Flowers = struct {
    petal_shape: enum { pointed, rounded, notched } = .pointed,
    bloom_size: enum { small, medium, large } = .medium,
};

pub const Mushroom = struct {
    cap_shape: enum { flat, natural, domed, pointed } = .natural,
    cap_width: enum { narrow, medium, wide } = .medium,
    stem_shape: enum { slender, natural, stout } = .natural,
    stem_bend: enum { straight, natural, bowed } = .natural,
    gill_depth: enum { shallow, medium, deep } = .medium,
    seed_variation: u16 = 0,
};

pub const Puffballs = struct {
    shape: enum { squat, round, tall } = .round,
    size: enum { small, medium, large } = .medium,
    spacing: enum { tight, natural, loose } = .natural,
    seed_variation: u16 = 0,
};

pub const MotherLantern = struct {
    neck: enum { short, long, craning } = .long,
    head: enum { narrow, broad, heavy } = .broad,
    antennae: enum { sparse, wispy, lush } = .wispy,
    legs: enum { spindly, thick, massive } = .thick,
    claws: enum { slender, leaf, heavy } = .leaf,
    tail: enum { gaunt, jointed, ringed } = .jointed,
    bulbs: enum { smooth, lumpy, swollen } = .lumpy,
    wear: enum { worn, battered, ruined } = .battered,
    seed_variation: u16 = 0,
};

pub const GreatTwinnedToad = struct {
    pose: enum { rest, lash, crouch, jump, land } = .rest,
    build: enum { lean, round, swollen } = .round,
    heads: enum { narrow, broad, heavy } = .broad,
    eyes: enum { small, bulging, huge } = .bulging,
    warts: enum { sparse, clustered, knobbly } = .clustered,
    ridges: enum { low, raised, high } = .raised,
    arms: enum { short, long, lanky } = .long,
    mini_arm: enum { tiny, small, long } = .small,
    feet: enum { narrow, wide, splayed } = .wide,
    tongues: enum { short, long, extended } = .long,
    seed_variation: u16 = 0,
};

pub fn sized(choice: anytype, small: f32, large: f32) f32 {
    return switch (@intFromEnum(choice)) {
        0 => small,
        1 => 1,
        2 => large,
        else => unreachable,
    };
}

pub const FungalWarden = struct {
    pose: enum { rest, stomp, whip, slaps, spores, shrooms, summon } = .rest,
    build: enum { lean, narrow, stout } = .narrow,
    cap: enum { squat, bell, tall } = .bell,
    hem: enum { smooth, wavy, ragged } = .wavy,
    spots: enum { sparse, rows, dense } = .rows,
    crystal: enum { small, large, towering } = .large,
    eyes: enum { small, round, huge } = .round,
    neck: enum { short, natural, long } = .natural,
    torso: enum { short, long, towering } = .long,
    arms: enum { thin, soft, heavy } = .soft,
    legs: enum { slender, flared, heavy } = .flared,
    growths: enum { bare, clustered, crowded } = .clustered,
    seed_variation: u16 = 0,
};

pub const FungalBrawler = struct {
    pose: enum { rest, guard, hook, pound } = .rest,
    build: enum { lean, stout, heavy } = .stout,
    cap: enum { small, broad, huge } = .broad,
    frill: enum { smooth, wavy, ragged } = .wavy,
    arms: enum { thin, thick, massive } = .thick,
    legs: enum { thin, stubby, heavy } = .stubby,
    seed_variation: u16 = 0,
};

pub const Luido = struct {
    build: enum { lean, stout, heavy } = .stout,
    coat: enum { short, long, trailing } = .long,
    hat: enum { bare, narrow, wide } = .wide,
    scarf: enum { bare, wrapped, hanging } = .hanging,
    ears: enum { short, natural, long } = .natural,
    brow: enum { light, heavy, furrowed } = .light,
    mustache: enum { bare, trimmed, curled } = .trimmed,
    feather: enum { bare, short, long } = .short,
    hand: enum { bottle, empty } = .bottle,
    stance: enum { standing, seated } = .standing,
    seed_variation: u16 = 0,
};

pub const Wunda = struct {
    robe: enum { narrow, full, heavy } = .full,
    shoes: enum { plain, pointed, curled } = .curled,
    shawl: enum { short, ragged, long } = .ragged,
    hat_height: enum { short, tall, towering } = .tall,
    hat_sag: enum { upright, sagging, fallen } = .sagging,
    hat_dents: enum { smooth, dimpled, battered } = .dimpled,
    hat_brim: enum { narrow, wide, drooping } = .wide,
    hair: enum { short, long, wild } = .long,
    staff: enum { straight, crooked, gnarled } = .crooked,
    tome: enum { open, closed } = .open,
    seed_variation: u16 = 0,
};

pub const Wolf = struct {
    build: enum { lean, strong, heavy } = .strong,
    coat: enum { short, thick, shaggy } = .thick,
    muzzle: enum { short, natural, long } = .natural,
    ears: enum { flat, turned, pricked } = .pricked,
    head: enum { low, level, high } = .level,
    tail: enum { tucked, hanging, raised } = .hanging,
    stance: enum { standing, walking } = .standing,
    gear: enum { bare, harness, blanket } = .blanket,
    seed_variation: u16 = 0,
};

pub const Wagon = struct {
    canopy: enum { low, medium, tall } = .medium,
    canvas: enum { taut, sagging, patched } = .patched,
    sides: enum { low, medium, high } = .medium,
    spokes: enum { six, eight, ten } = .eight,
    load: enum { empty, light, full } = .full,
    shafts: enum { raised, grounded } = .raised,
    seed_variation: u16 = 0,
};

pub const Tent = struct {
    size: enum { small, medium, large } = .medium,
    pitch: enum { low, medium, steep } = .medium,
    slack: enum { taut, natural, sagging } = .natural,
    door: enum { closed, half_open, open } = .open,
    ropes: enum { two, four, six } = .four,
    wear: enum { sound, mended, torn } = .mended,
    floor: enum { bare, bedroll } = .bedroll,
    seed_variation: u16 = 0,
};

pub const FireRing = enum { sparse, ring, heavy };

pub const Campfire = struct {
    stones: FireRing = .ring,
    logs: enum { crossed, leaning, stacked } = .leaning,
    cooking: enum { bare, tripod, kettle } = .kettle,
    seed_variation: u16 = 0,
};

pub const SmolderingCampfire = struct {
    stones: FireRing = .ring,
    logs: enum { three, four, five } = .four,
    seed_variation: u16 = 0,
};

pub const LanternPost = struct {
    post: enum { straight, crooked, forked } = .crooked,
    brace: enum { bare, plain, bound } = .bound,
    lantern: enum { slim, broad, caged } = .broad,
    footing: enum { bare, stones } = .bare,
    seed_variation: u16 = 0,
};

pub const LogSeat = struct {
    height: enum { low, medium, high } = .medium,
    width: enum { narrow, medium, wide } = .medium,
    seat: enum { worn, split, cushioned } = .cushioned,
    seed_variation: u16 = 0,
};

pub const Sack = struct {
    fill: enum { slack, full, bulging } = .full,
    mouth: enum { tied, folded, open } = .tied,
    count: enum { one, two, three } = .one,
    seed_variation: u16 = 0,
};

pub const WeaponRack = struct {
    weapons: enum { mixed, swords, polearms } = .mixed,
    stock: enum { light, full } = .full,
    shield: enum { bare, round, kite } = .round,
    frame: enum { plain, braced } = .braced,
    seed_variation: u16 = 0,
};

pub const GoodsTable = struct {
    wares: enum { mixed, armor, bottles } = .mixed,
    stock: enum { light, full } = .full,
    cloth: enum { bare, short, long } = .short,
    seed_variation: u16 = 0,
};

pub const Bedroll = struct {
    state: enum { spread, rolled } = .spread,
    blanket: enum { neat, folded, rumpled } = .folded,
    pillow: enum { bare, bundle } = .bundle,
    seed_variation: u16 = 0,
};

pub const HookPole = struct {
    post: enum { slim, stout, tapered } = .stout,
    ring: enum { hoop, double, toothed } = .hoop,
    wrap: enum { bare, cord, cloth } = .cloth,
    footing: enum { bare, stones } = .stones,
    seed_variation: u16 = 0,
};

pub const SmallSnag = struct {
    trunk: @FieldType(Snag, "trunk") = .twisted,
    limbs: @FieldType(Snag, "limbs") = .jagged,
    crown: @FieldType(Snag, "crown") = .splintered,
    roots: @FieldType(Snag, "roots") = .natural,
    seed_variation: u16 = 0,
};

pub const Moss = enum { bare, patchy, overgrown };
pub const StoneWear = enum { sound, chipped, broken };
const Carving = enum { blank, lettered, emblem };

pub const LargeTombstone = struct {
    shape: enum { rounded, pointed, cross } = .rounded,
    face: Carving = .lettered,
    wear: StoneWear = .chipped,
    moss: Moss = .patchy,
    seed_variation: u16 = 0,
};

pub const SmallTombstone = struct {
    shape: enum { rounded, square, notched } = .rounded,
    face: Carving = .lettered,
    wear: StoneWear = .chipped,
    moss: Moss = .patchy,
    seed_variation: u16 = 0,
};

pub const CrumbledTombstone = struct {
    stump: enum { low, slanted, split } = .slanted,
    fallen: enum { flat, leaning, on_edge } = .leaning,
    rubble: enum { sparse, scattered, heaped } = .scattered,
    moss: Moss = .patchy,
    seed_variation: u16 = 0,
};

pub const BrokenWagon = struct {
    boards: enum { few, some, most } = .some,
    wheel: enum { gone, leaning, lying } = .lying,
    canopy: enum { bare, hoops, tattered } = .tattered,
    load: enum { empty, spilled } = .spilled,
    seed_variation: u16 = 0,
};

const CandleCount = enum { three, five, seven };

pub fn candleCount(choice: CandleCount) usize {
    return 3 + 2 * @as(usize, @intFromEnum(choice));
}

pub const Candles = struct {
    count: CandleCount = .five,
    height: enum { short, medium, tall } = .medium,
    girth: enum { slender, medium, thick } = .medium,
    seed_variation: u16 = 0,
};

pub const MeltingCandles = struct {
    count: CandleCount = .five,
    melt: enum { dripping, slumped, pooled } = .slumped,
    seed_variation: u16 = 0,
};

pub const Candelabra = struct {
    count: CandleCount = .five,
    branches: enum { curved, angular, tiered } = .curved,
    foot: enum { tripod, round } = .tripod,
    wax: enum { clean, dripping } = .dripping,
    seed_variation: u16 = 0,
};

pub const RitualStand = struct {
    cloth: enum { bare, short, long } = .short,
    cups: enum { one, two, three } = .two,
    candles: enum { two, four, six } = .four,
    papers: enum { few, scattered, strewn } = .scattered,
    herbs: enum { sprig, bundles, plenty } = .bundles,
    seed_variation: u16 = 0,
};

pub const Kind = std.meta.FieldEnum(Recipes);

pub fn specimen(kind: Kind) bool {
    return switch (kind) {
        .tree, .bush, .snag, .fungal_snag, .grass, .flowers, .mushroom_cluster, .puffballs, .broadcap, .bellcap, .tablecap, .great_twinned_toad, .luido, .wunda, .wolf, .wagon, .tent, .campfire, .smoldering_campfire, .lantern_post, .log_seat, .sack, .weapon_rack, .goods_table, .bedroll, .hook_pole, .small_snag, .large_tombstone, .small_tombstone, .crumbled_tombstone, .broken_wagon, .candles, .melting_candles, .candelabra, .ritual_stand => true,
        .mother_lantern, .fungal_warden, .fungal_oaf, .fungal_ravager => false,
    };
}

const calc = @import("calc.zig");

fn rowField(comptime R: type, row: usize) std.meta.FieldEnum(R) {
    return @enumFromInt(row);
}

// A recipe's choice rows, each null where the placement follows the shared recipe.
pub fn Override(comptime R: type) type {
    const fields = std.meta.fields(R);
    var out: [fields.len]std.builtin.Type.StructField = undefined;
    var n: usize = 0;
    for (fields) |f| {
        if (@typeInfo(f.type) != .@"enum") continue;
        const unset: ?f.type = null;
        out[n] = .{ .name = f.name, .type = ?f.type, .default_value_ptr = &unset, .is_comptime = false, .alignment = @alignOf(?f.type) };
        n += 1;
    }
    const final = out[0..n].*;
    return @Type(.{ .@"struct" = .{ .layout = .auto, .fields = &final, .decls = &.{}, .is_tuple = false } });
}

pub const Style = union(enum) {
    tree: Override(Tree),
    bush: Override(Tree),
    snag: Override(Snag),
    fungal_snag: Override(FungalSnag),
    flowers: Override(Flowers),
    mushroom_cluster: Override(Mushroom),
    puffballs: Override(Puffballs),
    broadcap: Override(Mushroom),
    bellcap: Override(Mushroom),
    tablecap: Override(Mushroom),
    great_twinned_toad: Override(GreatTwinnedToad),
    fungal_warden: Override(FungalWarden),
    fungal_oaf: Override(FungalBrawler),
    fungal_ravager: Override(FungalBrawler),
    luido: Override(Luido),
    wunda: Override(Wunda),
    wolf: Override(Wolf),
    wagon: Override(Wagon),
    tent: Override(Tent),
    campfire: Override(Campfire),
    smoldering_campfire: Override(SmolderingCampfire),
    lantern_post: Override(LanternPost),
    log_seat: Override(LogSeat),
    sack: Override(Sack),
    weapon_rack: Override(WeaponRack),
    goods_table: Override(GoodsTable),
    bedroll: Override(Bedroll),
    hook_pole: Override(HookPole),
    small_snag: Override(SmallSnag),
    large_tombstone: Override(LargeTombstone),
    small_tombstone: Override(SmallTombstone),
    crumbled_tombstone: Override(CrumbledTombstone),
    broken_wagon: Override(BrokenWagon),
    candles: Override(Candles),
    melting_candles: Override(MeltingCandles),
    candelabra: Override(Candelabra),
    ritual_stand: Override(RitualStand),

    pub const Model = std.meta.Tag(Style);

    comptime {
        @setEvalBranchQuota(10_000);
        for (std.enums.values(Kind)) |kind| {
            const name = @tagName(kind);
            switch (kind) {
                .grass, .mother_lantern => if (@hasField(Style, name)) @compileError("Shared-only recipe has a placement style: " ++ name),
                else => if (!@hasField(Style, name) or @FieldType(Style, name) != Override(@FieldType(Recipes, name)))
                    @compileError("Missing or mismatched placement style for " ++ name),
            }
        }
    }

    pub fn rows(model: Model) []const [:0]const u8 {
        return switch (model) {
            inline else => |m| std.meta.fieldNames(Rows(m)),
        };
    }

    fn Rows(comptime m: Model) type {
        return @FieldType(Style, @tagName(m));
    }

    fn rowsOf(style: ?Style, comptime m: Model) Rows(m) {
        return if (style) |s| switch (s) {
            m => |own| own,
            else => .{},
        } else .{};
    }

    fn of(comptime m: Model, own: Rows(m)) ?Style {
        return if (std.meta.eql(own, Rows(m){})) null else @unionInit(Style, @tagName(m), own);
    }

    pub fn stepped(style: ?Style, model: Model, row: usize, forward: bool) ?Style {
        switch (model) {
            inline else => |m| {
                var own = rowsOf(style, m);
                switch (rowField(Rows(m), row)) {
                    inline else => |field| {
                        const slot = &@field(own, @tagName(field));
                        const T = @typeInfo(@TypeOf(slot.*)).optional.child;
                        const options = std.enums.values(T);
                        const last = options.len - 1;
                        slot.* = if (slot.*) |current| next: {
                            const i = std.mem.indexOfScalar(T, options, current).?;
                            break :next if (forward) (if (i == last) null else options[i + 1]) else (if (i == 0) null else options[i - 1]);
                        } else options[if (forward) 0 else last];
                    },
                }
                return of(m, own);
            },
        }
    }

    pub fn adopt(style: *?Style, from: ?Style, model: Model, row: usize) void {
        switch (model) {
            inline else => |m| {
                var own = rowsOf(style.*, m);
                switch (rowField(Rows(m), row)) {
                    inline else => |field| @field(own, @tagName(field)) = @field(rowsOf(from, m), @tagName(field)),
                }
                style.* = of(m, own);
            },
        }
    }

    pub fn shown(style: ?Style, recipes: Recipes, model: Model, row: usize, buf: *Label) Shown {
        switch (model) {
            inline else => |m| {
                const grown = @field(recipes.with(style), @tagName(m));
                switch (rowField(Rows(m), row)) {
                    inline else => |field| return .{
                        .label = display(@tagName(@field(grown, @tagName(field))), buf),
                        .set = @field(rowsOf(style, m), @tagName(field)) != null,
                    },
                }
            },
        }
    }

    pub fn description(style: ?Style, recipes: Recipes, model: Model, row: usize) [:0]const u8 {
        @setEvalBranchQuota(10_000);
        switch (model) {
            inline else => |m| {
                const kind = @field(Kind, @tagName(m));
                const Recipe = @FieldType(Recipes, @tagName(m));
                switch (rowField(Rows(m), row)) {
                    inline else => |field| {
                        const index = comptime std.meta.fieldIndex(Recipe, @tagName(field)).?;
                        return recipes.with(style).description(kind, index);
                    },
                }
            },
        }
    }

    pub const Shown = struct { label: [:0]const u8, set: bool };
};

pub const Recipes = struct {
    tree: Tree = .{},
    bush: Tree = .{},
    snag: Snag = .{},
    fungal_snag: FungalSnag = .{},
    grass: Grass = .{},
    flowers: Flowers = .{},
    mushroom_cluster: Mushroom = .{},
    puffballs: Puffballs = .{},
    broadcap: Mushroom = .{},
    bellcap: Mushroom = .{},
    tablecap: Mushroom = .{},
    mother_lantern: MotherLantern = .{},
    great_twinned_toad: GreatTwinnedToad = .{},
    fungal_warden: FungalWarden = .{},
    fungal_oaf: FungalBrawler = .{},
    fungal_ravager: FungalBrawler = .{},
    luido: Luido = .{},
    wunda: Wunda = .{},
    wolf: Wolf = .{},
    wagon: Wagon = .{},
    tent: Tent = .{},
    campfire: Campfire = .{},
    smoldering_campfire: SmolderingCampfire = .{},
    lantern_post: LanternPost = .{},
    log_seat: LogSeat = .{},
    sack: Sack = .{},
    weapon_rack: WeaponRack = .{},
    goods_table: GoodsTable = .{},
    bedroll: Bedroll = .{},
    hook_pole: HookPole = .{},
    small_snag: SmallSnag = .{},
    large_tombstone: LargeTombstone = .{},
    small_tombstone: SmallTombstone = .{},
    crumbled_tombstone: CrumbledTombstone = .{},
    broken_wagon: BrokenWagon = .{},
    candles: Candles = .{},
    melting_candles: MeltingCandles = .{},
    candelabra: Candelabra = .{},
    ritual_stand: RitualStand = .{},

    pub fn with(recipes: Recipes, style: ?Style) Recipes {
        var out = recipes;
        switch (style orelse return out) {
            inline else => |own, model| {
                const recipe = &@field(out, @tagName(model));
                inline for (std.meta.fields(@TypeOf(own))) |f| {
                    if (@field(own, f.name)) |choice| @field(recipe, f.name) = choice;
                }
            },
        }
        return out;
    }

    pub fn canopyOf(recipes: Recipes, bush: bool) Tree {
        return if (bush) recipes.bush else recipes.tree;
    }

    pub fn snagOf(recipes: Recipes, fungal: bool) Snag {
        return if (fungal) recipes.fungal_snag.bones() else recipes.snag;
    }

    pub fn sameTrunks(a: Recipes, b: Recipes) bool {
        return a.matches(b, .tree) and a.matches(b, .bush) and a.matches(b, .snag) and a.matches(b, .fungal_snag);
    }

    pub fn matches(a: Recipes, b: Recipes, kind: Kind) bool {
        return switch (kind) {
            inline else => |k| std.meta.eql(@field(a, @tagName(k)), @field(b, @tagName(k))),
        };
    }

    pub fn step(recipes: *Recipes, kind: Kind, row: usize, forward: bool) void {
        switch (kind) {
            inline else => |k| {
                const recipe = &@field(recipes, @tagName(k));
                switch (rowField(@TypeOf(recipe.*), row)) {
                    inline else => |field| {
                        const selected = &@field(recipe, @tagName(field));
                        selected.* = if (@TypeOf(selected.*) == u16)
                            (if (forward) selected.* +% 1 else selected.* -% 1)
                        else
                            calc.cycle(@TypeOf(selected.*), selected.*, forward);
                    },
                }
            },
        }
    }

    pub fn description(recipes: Recipes, kind: Kind, row: usize) [:0]const u8 {
        const seed = "Vary each specimen at its\nexisting site.";
        const limbs = "Angle the dead limbs\nalong their length.";
        const crown = "Change the number of\nprongs at the break.";
        const roots = "Shape the exposed roots\nwhere they meet the ground.";
        return switch (kind) {
            .tree, .bush => switch (rowField(Tree, row)) {
                .trunk => "Shape the main stem\nfrom root to crown.",
                .branching => switch (recipes.canopyOf(kind == .bush).branching) {
                    .spiral => "Successive branches turn\naround the trunk.",
                    .opposite_pairs => "Two branches share a level\nand grow in opposite directions.",
                    .whorled => "Three branches radiate\nfrom each trunk level.",
                },
                .crown => "Change how far branches\nreach, rise or hang.",
                .leaf_shape => "Set the outline and fold\nof each leaf.",
                .arrangement => switch (recipes.canopyOf(kind == .bush).arrangement) {
                    .tip_cluster => "Group leaves at the\nend of each branch.",
                    .alternate => "Place one leaf per node,\nalternating sides.",
                    .opposite => "Place a pair of leaves\nacross from one another.",
                    .whorled => "Grow three leaves around\neach node along the shoot.",
                },
                .fullness => "Change the number of leaf\ngroups on each shoot.",
                .trunk_height => "Set the height of the stem.",
                .bough_height => "Move the bough attachments\nup or down the stem.",
                .leaf_size => "Scale leaves around\ntheir attachment points.",
                .seed_variation => seed,
            },
            .snag => switch (rowField(Snag, row)) {
                .trunk => "Change the path of\nthe broken trunk.",
                .limbs => limbs,
                .crown => crown,
                .roots => roots,
                .seed_variation => seed,
            },
            .fungal_snag => switch (rowField(FungalSnag, row)) {
                .trunk => "Change the path of\nthe rotting trunk.",
                .limbs => limbs,
                .crown => crown,
                .roots => roots,
                .spread => "Set how far the fungus\nhas climbed the trunk.",
                .shelves => "Size the shelves growing\nfrom the trunk.",
                .caps => "Change the number of mushrooms\nat the foot and the break.",
                .seed_variation => seed,
            },
            .flowers => switch (rowField(Flowers, row)) {
                .petal_shape => "Choose the outline of each petal.",
                .bloom_size => "Scale the bloom at the stem tip.",
            },
            .mushroom_cluster, .broadcap, .bellcap, .tablecap => switch (rowField(Mushroom, row)) {
                .cap_shape => "Shape the top of each cap.",
                .cap_width => "Spread or narrow the caps.",
                .stem_shape => "Change the thickness of the\nstem above its base.",
                .stem_bend => "Curve the stem between the\nbase and the cap.",
                .gill_depth => "Raise or lower the gills\nunder the cap.",
                .seed_variation => seed,
            },
            .puffballs => switch (rowField(Puffballs, row)) {
                .shape => "Flatten or stretch each puffball.",
                .size => "Scale the puffballs in the clump.",
                .spacing => "Move the puffballs closer\ntogether or farther apart.",
                .seed_variation => seed,
            },
            .great_twinned_toad => switch (rowField(GreatTwinnedToad, row)) {
                .pose => "Choose a still pose for\nthe toad.",
                .build => "Change the girth of the\nshared belly.",
                .heads => "Shape both heads and jaws.",
                .eyes => "Size the eyes and brow folds.",
                .warts => "Change the clusters of warts.",
                .ridges => "Raise or lower the ridges\nacross the back.",
                .arms => "Change how far the hands\nreach to each side.",
                .mini_arm => "Size the little arm above\nthe left elbow.",
                .feet => "Spread the webbed toes.",
                .tongues => "Set tongue length in\nthe lash pose.",
                .seed_variation => "Vary the skin and warts.",
            },
            .fungal_warden => switch (rowField(FungalWarden, row)) {
                .pose => "Hold a pose from one of\nhis attacks.",
                .build => "Change the girth of the trunk.",
                .cap => "Flatten or stretch the cap.",
                .hem => "Change how far the edge of\nthe cap ripples.",
                .spots => "Change the number of bumps\non the cap.",
                .crystal => "Size the crystal in the\nfront of the cap.",
                .eyes => "Size the three eyes.",
                .neck => "Set the distance between the\nshoulders and the cap.",
                .arms => "Set the thickness of the arms.",
                .torso => "Set the height of the torso.",
                .legs => "Set the thickness of the\nlegs and cuffs.",
                .growths => "Change the number of\nshelf mushrooms.",
                .seed_variation => "Vary the skin, the bumps and\nthe edge of the cap.",
            },
            .fungal_oaf, .fungal_ravager => switch (rowField(FungalBrawler, row)) {
                .pose => "Hold a pose from one of\nits attacks.",
                .build => "Change the girth of the body.",
                .cap => "Size the cap.",
                .frill => "Change how far the edge of\nthe cap ripples.",
                .arms => "Set the thickness of the\narms and fists.",
                .legs => "Set the thickness of the\nlegs and feet.",
                .seed_variation => "Vary the skin and the edge\nof the cap.",
            },
            .luido => switch (rowField(Luido, row)) {
                .build => "Change the girth of his\nbody and coat.",
                .coat => "Set how far the greatcoat\nhangs below the belt.",
                .hat => "Change the hat brim or\ntake the hat off.",
                .scarf => "Wrap the scarf, let one end\nhang or take it off.",
                .ears => "Set the length of the ears.",
                .brow => "Change the weight and angle\nof the brow.",
                .mustache => "Trim or curl the mustache,\nor shave it off.",
                .feather => "Set the length of the feather\nin the hat or take it out.",
                .hand => "Choose what he holds out.",
                .stance => "Let him stand until night or\nkeep him on his stool.",
                .seed_variation => "Vary the wear in his coat,\nhat and hide.",
            },
            .wunda => switch (rowField(Wunda, row)) {
                .robe => "Change the width and folds\nof the skirt.",
                .shoes => "Shape the toes of her shoes.",
                .shawl => "Set the length of the shawl\nand its torn edge.",
                .hat_height => "Set the height of the hat.",
                .hat_sag => "Set how far the point of\nthe hat droops.",
                .hat_dents => "Change the depth of the\ndimples in the hat.",
                .hat_brim => "Shape the brim of the hat.",
                .hair => "Change the length of\nher hair.",
                .staff => "Change the bends and knots\nalong the staff.",
                .tome => "Open or close the tome.",
                .seed_variation => "Vary the folds, dents\nand tears.",
            },
            .wolf => switch (rowField(Wolf, row)) {
                .build => "Change the width of the\nchest, back and limbs.",
                .coat => "Set the length of the fur\non the neck and flanks.",
                .muzzle => "Set the length of\nthe muzzle.",
                .ears => "Set the angle of the ears.",
                .head => "Raise or lower the head.",
                .tail => "Set how the tail is carried.",
                .stance => "Stand still or hold a\nwalking step.",
                .gear => "Choose the harness, with or\nwithout the blanket.",
                .seed_variation => "Vary the fur and markings.",
            },
            .wagon => switch (rowField(Wagon, row)) {
                .canopy => "Set the height of the canvas.",
                .canvas => "Change the wear and slack\nof the canvas.",
                .sides => "Set the height of the\nside boards.",
                .spokes => "Change the number of spokes\nin each wheel.",
                .load => "Choose how much cargo\nit carries.",
                .shafts => "Raise the shafts to a wolf\nor rest them on the ground.",
                .seed_variation => "Vary the boards and canvas.",
            },
            .tent => switch (rowField(Tent, row)) {
                .size => "Change the footprint.",
                .pitch => "Set the height of the ridge.",
                .slack => "Set how far the canvas and\nridge sag.",
                .door => "Set how far the front flaps\nare tied back.",
                .ropes => "Change the number of ropes\npegged to the ground.",
                .wear => "Add patches or a tear.",
                .floor => "Lay out a bedroll or leave\nthe groundsheet bare.",
                .seed_variation => "Vary the panels and pegs.",
            },
            .campfire => switch (rowField(Campfire, row)) {
                .stones => "Change the ring of stones.",
                .logs => "Arrange the burning logs.",
                .cooking => "Hang a kettle over the fire\nor clear the tripod.",
                .seed_variation => "Vary the stones and logs.",
            },
            .smoldering_campfire => switch (rowField(SmolderingCampfire, row)) {
                .stones => "Change the ring of stones.",
                .logs => "Set the number of charred logs.",
                .seed_variation => "Vary the stones and logs.",
            },
            .lantern_post => switch (rowField(LanternPost, row)) {
                .post => "Shape the post.",
                .brace => "Add a brace below the arm\nor bind it with cord.",
                .lantern => "Change the frame around\nthe flame.",
                .footing => "Pack stones around the foot\nof the post.",
                .seed_variation => "Vary the grain and bends.",
            },
            .log_seat => switch (rowField(LogSeat, row)) {
                .height => "Set the height of the log.",
                .width => "Set the width of the log.",
                .seat => "Change the surface of\nthe seat.",
                .seed_variation => "Vary the bark.",
            },
            .sack => switch (rowField(Sack, row)) {
                .fill => "Change how full it is.",
                .mouth => "Tie, fold or open the top.",
                .count => "Add sacks to the pile.",
                .seed_variation => "Vary the lumps and lean.",
            },
            .weapon_rack => switch (rowField(WeaponRack, row)) {
                .weapons => "Choose what hangs on the rack.",
                .stock => "Fill the rack or leave gaps.",
                .shield => "Lean a round or kite shield\nagainst the rack.",
                .frame => "Brace the corners of\nthe frame.",
                .seed_variation => "Vary the blades, lean\nand wood.",
            },
            .goods_table => switch (rowField(GoodsTable, row)) {
                .wares => "Choose what is for sale.",
                .stock => "Fill the table or leave gaps.",
                .cloth => "Set how far the cloth hangs\nor take it off.",
                .seed_variation => "Vary the cloth, wood and\nplacing of the goods.",
            },
            .bedroll => switch (rowField(Bedroll, row)) {
                .state => "Spread it out or roll it up.",
                .blanket => "Change how the blanket lies.",
                .pillow => "Add or remove the\nbundled pillow.",
                .seed_variation => "Vary the folds.",
            },
            .hook_pole => switch (rowField(HookPole, row)) {
                .post => "Change the thickness and\ntaper of the post.",
                .ring => "Choose the iron that\nthe hook catches.",
                .wrap => "Bind the post with cord\nor a strip of cloth.",
                .footing => "Set stones around the base.",
                .seed_variation => "Vary the wood and stones.",
            },
            .small_snag => switch (rowField(SmallSnag, row)) {
                .trunk => "Change the path of\nthe broken trunk.",
                .limbs => limbs,
                .crown => crown,
                .roots => roots,
                .seed_variation => seed,
            },
            .large_tombstone => switch (rowField(LargeTombstone, row)) {
                .shape => "Shape the stone or\ncarve it into a cross.",
                .face => "Leave the face plain or\ncarve letters or a sun.",
                .wear => "Chip the edges or break off\na corner.",
                .moss => "Set how much moss grows\non the stone.",
                .seed_variation => "Vary the chips, carving\nand moss.",
            },
            .small_tombstone => switch (rowField(SmallTombstone, row)) {
                .shape => "Shape the top of the stone.",
                .face => "Leave the face plain or\ncarve letters or a sun.",
                .wear => "Chip the edges or break off\na corner.",
                .moss => "Set how much moss grows\non the stone.",
                .seed_variation => "Vary the chips, carving,\nmoss and tilt.",
            },
            .crumbled_tombstone => switch (rowField(CrumbledTombstone, row)) {
                .stump => "Shape the piece still\nstanding.",
                .fallen => "Lay the broken top flat, lean it\nor stand it on edge.",
                .rubble => "Set how many pieces lie\naround the stone.",
                .moss => "Set how much moss grows\non the stone.",
                .seed_variation => "Vary the breaks, rubble\nand moss.",
            },
            .broken_wagon => switch (rowField(BrokenWagon, row)) {
                .boards => "Set how many boards are left.",
                .wheel => "Lean the lost wheel, lay it flat\nor take it away.",
                .canopy => "Leave torn canvas on the hoops,\nstrip it or clear them.",
                .load => "Spill a sack and a keg\nbeside the wagon.",
                .seed_variation => "Vary the breaks and wood.",
            },
            .candles => switch (rowField(Candles, row)) {
                .count => "Set the number of candles.",
                .height => "Set how tall the\ncandles stand.",
                .girth => "Change the thickness of\nthe candles.",
                .seed_variation => "Vary the heights, places\nand drips.",
            },
            .melting_candles => switch (rowField(MeltingCandles, row)) {
                .count => "Set the number of candles.",
                .melt => "Set how far the candles\nhave melted.",
                .seed_variation => "Vary the stubs and\nthe spilled wax.",
            },
            .candelabra => switch (rowField(Candelabra, row)) {
                .count => "Set the number of candles.",
                .branches => "Shape the arms that hold\nthe candles.",
                .foot => "Stand it on three legs or\na round base.",
                .wax => "Run wax down the candles.",
                .seed_variation => "Vary the drips.",
            },
            .ritual_stand => switch (rowField(RitualStand, row)) {
                .cloth => "Set how far the cloth hangs\nor take it off.",
                .cups => "Set the number of gold cups.",
                .candles => "Set the number of candles.",
                .papers => "Set how many papers lie\non the table.",
                .herbs => "Set how many bundles of\nherbs lie and hang.",
                .seed_variation => "Vary the candles, papers\nand herbs.",
            },
            .mother_lantern => switch (rowField(MotherLantern, row)) {
                .neck => "Set how far the head\nstrains from the body.",
                .head => "Change the width and\nweight of the head.",
                .antennae => "Change the number of hairs\non each antenna.",
                .legs => "Set the thickness of the\nlegs around the hole.",
                .claws => "Change the breadth of\neach claw.",
                .tail => "Change the girth and length\nof the tail segments.",
                .bulbs => "Shape the two glowing bulbs.",
                .wear => "Change how bent and\nchipped every part is.",
                .seed_variation => "Vary the chips and dents.",
            },
            .grass => switch (rowField(Grass, row)) {
                .tuft => "Choose a mix of tuft sizes\nor a single growth habit.",
                .arrangement => "Distribute blades around\nthe base of each tuft.",
                .blade => "Change the width of each\nfolded blade.",
                .bend => "Change how far the blades\nlean away from the root.",
                .seed_variation => seed,
            },
        };
    }

    pub fn value(recipes: Recipes, kind: Kind, row: usize, buf: *Label) [:0]const u8 {
        switch (kind) {
            inline else => |k| {
                const recipe = @field(recipes, @tagName(k));
                switch (rowField(@TypeOf(recipe), row)) {
                    inline else => |field| {
                        const v = @field(recipe, @tagName(field));
                        return if (@TypeOf(v) == u16) text_format.Format("{d}", .{u16}).print(buf, .{v}) else display(@tagName(v), buf);
                    },
                }
            },
        }
    }
};

pub fn rows(kind: Kind) []const [:0]const u8 {
    return switch (kind) {
        inline else => |k| std.meta.fieldNames(@FieldType(Recipes, @tagName(k))),
    };
}

pub const Label = [label_max + 1]u8;
const label_max = blk: {
    @setEvalBranchQuota(100_000);
    var most: usize = 0;
    for (std.meta.fields(Recipes)) |recipe| {
        for (std.meta.fields(recipe.type)) |field| {
            most = @max(most, field.name.len, if (field.type == u16) text_format.Format("{d}", .{u16}).max else text_format.longestTag(field.type));
        }
    }
    break :blk most;
};

pub fn display(name: []const u8, buf: []u8) [:0]const u8 {
    const label = text_format.copy(buf, name);
    for (label) |*c| if (c.* == '_') {
        c.* = ' ';
    };
    label[0] = std.ascii.toUpper(label[0]);
    return label;
}

test "placement help follows the named recipe field and its override" {
    const style = Style{ .tree = .{ .branching = .whorled } };
    const row = std.meta.fieldIndex(Override(Tree), "branching").?;
    const shared = Recipes{};
    const expected = shared.with(style).description(.tree, std.meta.fieldIndex(Tree, "branching").?);
    try std.testing.expectEqualStrings(expected, Style.description(style, shared, .tree, row));
    try std.testing.expect(!std.mem.eql(u8, expected, Style.description(null, shared, .tree, row)));
}

test "a style row steps through every option and back to following the shared recipe" {
    const crown = std.meta.fieldIndex(Override(Tree), "crown").?;
    var style: ?Style = null;
    var buf: Label = undefined;
    const shared = Recipes{ .tree = .{ .crown = .upright } };
    try std.testing.expectEqualStrings("Upright", Style.shown(style, shared, .tree, crown, &buf).label);
    for (std.enums.values(@FieldType(Tree, "crown"))) |option| {
        style = Style.stepped(style, .tree, crown, true);
        try std.testing.expectEqual(option, shared.with(style).tree.crown);
        try std.testing.expect(Style.shown(style, shared, .tree, crown, &buf).set);
        try std.testing.expectEqual(shared.tree.branching, shared.with(style).tree.branching);
    }
    style = Style.stepped(style, .tree, crown, true);
    try std.testing.expectEqual(@as(?Style, null), style);
    style = Style.stepped(style, .tree, crown, false);
    try std.testing.expectEqual(@FieldType(Tree, "crown").weeping, shared.with(style).tree.crown);
}

test "adopting one row keeps the others and an emptied style is none" {
    const crown = std.meta.fieldIndex(Override(Snag), "crown").?;
    var style: ?Style = .{ .snag = .{ .roots = .shallow } };
    Style.adopt(&style, .{ .snag = .{ .crown = .splintered, .limbs = .reaching } }, .snag, crown);
    try std.testing.expectEqual(@as(?Style, .{ .snag = .{ .roots = .shallow, .crown = .splintered } }), style);
    style = .{ .snag = .{ .crown = .single_spike } };
    Style.adopt(&style, null, .snag, crown);
    try std.testing.expectEqual(@as(?Style, null), style);
}
