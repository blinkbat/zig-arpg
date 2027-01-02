const std = @import("std");

pub const Group = enum {
    weapons,
    hits,
    breaking,
    magic,
    creatures,
    people,
    footsteps,
    gear,
    water,
    doors,
    items,
    menus,
    background,

    pub fn title(group: Group) []const u8 {
        return switch (group) {
            .weapons => "Weapons",
            .hits => "Hits",
            .breaking => "Breaking and blasts",
            .magic => "Magic",
            .creatures => "Creatures",
            .people => "People",
            .footsteps => "Footsteps",
            .gear => "Clothes and armor",
            .water => "Water and drink",
            .doors => "Doors and locks",
            .items => "Items",
            .menus => "Menus and chimes",
            .background => "Background",
        };
    }
};

// Sound files store these tags, and their order here is the order the library lists them in.
pub const Theme = enum {
    swings,
    blades,
    hafts,
    maces,
    draws,
    bows,
    cuts,
    body_hits,
    metal_hits,
    wood_hits,
    stone_hits,
    glass_hits,
    soft_hits,
    explosions,
    shots,
    wood_breaks,
    stone_breaks,
    glass_breaks,
    bone_breaks,
    debris,
    fire,
    ice,
    lightning,
    earth,
    wind,
    healing,
    dark_magic,
    casts,
    roars,
    grunts,
    creature_pain,
    undead,
    goblins,
    bugs,
    slime,
    animals,
    small_creatures,
    eating,
    shouts,
    hurts,
    efforts,
    dirt,
    grass,
    mud,
    gravel,
    stone_steps,
    wood_steps,
    metal_steps,
    snow,
    wading,
    indoors,
    landings,
    cloth,
    leather,
    armor,
    rustles,
    splashes,
    bubbles,
    pours,
    drinking,
    doors,
    locks,
    creaks,
    chains,
    chests,
    coins,
    gems,
    bottles,
    books,
    wooden_items,
    metal_items,
    trinkets,
    clicks,
    moves,
    confirms,
    cancels,
    open_close,
    chimes,
    water_loops,
    other_loops,

    pub fn group(theme: Theme) Group {
        return switch (theme) {
            .swings, .blades, .hafts, .maces, .draws, .bows, .cuts => .weapons,
            .body_hits, .metal_hits, .wood_hits, .stone_hits, .glass_hits, .soft_hits => .hits,
            .explosions, .shots, .wood_breaks, .stone_breaks, .glass_breaks, .bone_breaks, .debris => .breaking,
            .fire, .ice, .lightning, .earth, .wind, .healing, .dark_magic, .casts => .magic,
            .roars, .grunts, .creature_pain, .undead, .goblins, .bugs, .slime, .animals, .small_creatures, .eating => .creatures,
            .shouts, .hurts, .efforts => .people,
            .dirt, .grass, .mud, .gravel, .stone_steps, .wood_steps, .metal_steps, .snow, .wading, .indoors, .landings => .footsteps,
            .cloth, .leather, .armor, .rustles => .gear,
            .splashes, .bubbles, .pours, .drinking => .water,
            .doors, .locks, .creaks, .chains, .chests => .doors,
            .coins, .gems, .bottles, .books, .wooden_items, .metal_items, .trinkets => .items,
            .clicks, .moves, .confirms, .cancels, .open_close, .chimes => .menus,
            .water_loops, .other_loops => .background,
        };
    }

    pub fn title(theme: Theme) []const u8 {
        return switch (theme) {
            .swings => "Swings",
            .blades => "Blade on blade",
            .hafts => "Blade on wood or hilt",
            .maces => "Maces",
            .draws => "Draw and sheathe",
            .bows => "Bows and arrows",
            .cuts => "Cuts and chops",
            .body_hits => "Body",
            .metal_hits => "Metal",
            .wood_hits => "Wood",
            .stone_hits => "Stone",
            .glass_hits => "Glass",
            .soft_hits => "Soft",
            .explosions => "Explosions",
            .shots => "Shots and fireworks",
            .wood_breaks => "Breaking wood",
            .stone_breaks => "Breaking stone",
            .glass_breaks => "Breaking glass",
            .bone_breaks => "Bones and crunches",
            .debris => "Falling things",
            .fire => "Fire",
            .ice => "Ice",
            .lightning => "Lightning",
            .earth => "Earth and plants",
            .wind => "Wind",
            .healing => "Healing",
            .dark_magic => "Dark",
            .casts => "Casts",
            .roars => "Growls and roars",
            .grunts => "Grunts",
            .creature_pain => "Creature pain and death",
            .undead => "Undead",
            .goblins => "Goblins",
            .bugs => "Bugs",
            .slime => "Slime and squelch",
            .animals => "Animals",
            .small_creatures => "Small and strange",
            .eating => "Eating and spitting",
            .shouts => "Attack shouts",
            .hurts => "Hurt",
            .efforts => "Effort and coughs",
            .dirt => "Dirt and leaves",
            .grass => "Grass",
            .mud => "Mud",
            .gravel => "Gravel and sand",
            .stone_steps => "Stone floors",
            .wood_steps => "Wooden floors",
            .metal_steps => "Metal floors",
            .snow => "Snow",
            .wading => "Wading",
            .indoors => "Indoors",
            .landings => "Landings",
            .cloth => "Cloth",
            .leather => "Leather and buckles",
            .armor => "Armor and chainmail",
            .rustles => "Rustling leaves",
            .splashes => "Splashes",
            .bubbles => "Bubbles",
            .pours => "Drips and pours",
            .drinking => "Drinking",
            .doors => "Doors",
            .locks => "Keys and locks",
            .creaks => "Creaks",
            .chains => "Chains and winches",
            .chests => "Chests and drawers",
            .coins => "Coins",
            .gems => "Gems and stones",
            .bottles => "Bottles and vials",
            .books => "Books and paper",
            .wooden_items => "Wooden things",
            .metal_items => "Metal things",
            .trinkets => "Odds and ends",
            .clicks => "Clicks",
            .moves => "Moving around",
            .confirms => "Confirm",
            .cancels => "Cancel and error",
            .open_close => "Open and close",
            .chimes => "Bells and chimes",
            .water_loops => "Water and rain loops",
            .other_loops => "Other loops",
        };
    }
};

pub const Place = union(enum) {
    group: ?Group,
    theme: Theme,

    pub fn of(theme: ?Theme) Place {
        return if (theme) |t| .{ .theme = t } else .{ .group = null };
    }
    pub fn shelf(place: Place) ?Group {
        return switch (place) {
            .group => |group| group,
            .theme => |theme| theme.group(),
        };
    }
    pub fn title(place: Place) []const u8 {
        return switch (place) {
            .group => |group| if (group) |g| g.title() else "Unsorted",
            .theme => |theme| theme.title(),
        };
    }
};

pub fn rank(theme: ?Theme) usize {
    return if (theme) |t| @intFromEnum(t) else std.enums.values(Theme).len;
}

test "every library theme sits beside the rest of its group under its own title" {
    const themes = std.enums.values(Theme);
    var seen = std.EnumSet(Group).initEmpty();
    for (themes, 0..) |theme, i| {
        const group = theme.group();
        if (i == 0 or themes[i - 1].group() != group) {
            try std.testing.expect(!seen.contains(group));
            try std.testing.expectEqual(seen.count(), @intFromEnum(group));
            seen.insert(group);
        }
        for (themes[i + 1 ..]) |other| try std.testing.expect(!std.mem.eql(u8, theme.title(), other.title()));
        try std.testing.expect(rank(theme) < rank(null));
    }
    try std.testing.expectEqual(std.enums.values(Group).len, seen.count());
}
