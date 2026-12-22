const std = @import("std");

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

pub const Kind = std.meta.FieldEnum(Recipes);

pub fn specimen(kind: Kind) bool {
    return switch (kind) {
        .tree, .snag, .grass, .flowers, .mushroom_cluster, .puffballs, .shelf_fungus, .broadcap, .bellcap, .tablecap, .great_twinned_toad => true,
        .mother_lantern => false,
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
    snag: Override(Snag),
    flowers: Override(Flowers),
    mushroom_cluster: Override(Mushroom),
    puffballs: Override(Puffballs),
    shelf_fungus: Override(Mushroom),
    broadcap: Override(Mushroom),
    bellcap: Override(Mushroom),
    tablecap: Override(Mushroom),
    great_twinned_toad: Override(GreatTwinnedToad),

    pub const Model = std.meta.Tag(Style);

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

    pub fn shown(style: ?Style, recipes: Recipes, model: Model, row: usize, buf: []u8) Shown {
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
    snag: Snag = .{},
    grass: Grass = .{},
    flowers: Flowers = .{},
    mushroom_cluster: Mushroom = .{},
    puffballs: Puffballs = .{},
    shelf_fungus: Mushroom = .{},
    broadcap: Mushroom = .{},
    bellcap: Mushroom = .{},
    tablecap: Mushroom = .{},
    mother_lantern: MotherLantern = .{},
    great_twinned_toad: GreatTwinnedToad = .{},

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

    pub fn sameTrunks(a: Recipes, b: Recipes) bool {
        return a.matches(b, .tree) and a.matches(b, .snag);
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
        return switch (kind) {
            .tree => switch (rowField(Tree, row)) {
                .trunk => "Shape the main stem\nfrom root to crown.",
                .branching => switch (recipes.tree.branching) {
                    .spiral => "Successive branches turn\naround the trunk.",
                    .opposite_pairs => "Two branches share a level\nand grow in opposite directions.",
                    .whorled => "Three branches radiate\nfrom each trunk level.",
                },
                .crown => "Change how far branches\nreach, rise or hang.",
                .leaf_shape => "Set the outline and fold\nof each leaf.",
                .arrangement => switch (recipes.tree.arrangement) {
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
                .limbs => "Angle the dead limbs\nalong their length.",
                .crown => "Change the number of\nprongs at the break.",
                .roots => "Shape the exposed roots\nwhere they meet the ground.",
                .seed_variation => seed,
            },
            .flowers => switch (rowField(Flowers, row)) {
                .petal_shape => "Choose the outline of each petal.",
                .bloom_size => "Scale the bloom at the stem tip.",
            },
            .mushroom_cluster, .shelf_fungus, .broadcap, .bellcap, .tablecap => switch (rowField(Mushroom, row)) {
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

    pub fn value(recipes: Recipes, kind: Kind, row: usize, buf: []u8) [:0]const u8 {
        switch (kind) {
            inline else => |k| {
                const recipe = @field(recipes, @tagName(k));
                switch (rowField(@TypeOf(recipe), row)) {
                    inline else => |field| {
                        const v = @field(recipe, @tagName(field));
                        return if (@TypeOf(v) == u16) std.fmt.bufPrintZ(buf, "{d}", .{v}) catch unreachable else display(@tagName(v), buf);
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

pub const Label = [40]u8;

pub fn display(name: []const u8, buf: []u8) [:0]const u8 {
    const label = std.fmt.bufPrintZ(buf, "{s}", .{name}) catch unreachable;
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
