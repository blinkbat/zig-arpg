const std = @import("std");

pub const slots = 512;
pub const max_slots = 8192;
pub const nobody = std.math.maxInt(usize);

pub fn slotsFor(spawns: usize) usize {
    return if (2 * spawns <= slots) slots else @min(max_slots, 2 * spawns + slots / 2);
}

pub const Brood = struct {
    flash: u8,
    call: u8,

    pub const calm = Brood{ .flash = 2, .call = 4 };
    pub const fury = Brood{ .flash = 3, .call = 5 };
    pub const max_count = @max(calm.cap(), fury.cap());

    pub fn cap(w: Brood) u8 {
        return w.flash + w.call;
    }
};

pub const brawlers = [_]Kind{ .fungal_oaf, .fungal_ravager };

pub const AI = enum {
    idle_junkyard_dog,
    idle,
    idle_neutral,

    pub fn label(ai: AI) [:0]const u8 {
        return switch (ai) {
            .idle_junkyard_dog => "Idle junkyard dog",
            .idle => "Idle",
            .idle_neutral => "Idle neutral",
        };
    }
};

pub const placeable = [_]Kind{ .pib, .slime, .regal_slime, .bloat, .sporeling, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .skeleton_warrior, .fire_imp, .mimic, .quayside_scavenger, .corruptor, .split_morel, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .fungal_devourer, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman };

comptime {
    var listed = std.EnumSet(Kind).initEmpty();
    for (placeable) |kind| {
        if (listed.contains(kind)) @compileError("duplicate foe placement for " ++ @tagName(kind));
        listed.insert(kind);
    }
    for (std.enums.values(Kind)) |kind| {
        if (listed.contains(kind) != kind.canPlace()) @compileError("foe placement list disagrees for " ++ @tagName(kind));
    }
    for (std.enums.values(SwipeFamily)) |family| {
        if (!@hasField(Family, @tagName(family))) @compileError("swipe without a foe family: " ++ @tagName(family));
    }
}

pub fn placementTable(comptime T: type) std.EnumArray(T, ?Kind) {
    var table = std.EnumArray(T, ?Kind).initFill(null);
    for (placeable) |kind| {
        if (!@hasField(T, @tagName(kind))) @compileError(@typeName(T) ++ " lacks " ++ @tagName(kind));
        table.set(@field(T, @tagName(kind)), kind);
    }
    return table;
}

pub const Kind = enum {
    pib,
    slime,
    slime_half,
    slime_quarter,
    bloat,
    golem,
    spine_spitter,
    regal_slime,
    twinned_centipede,
    mother_lantern,
    larva,
    great_twinned_toad,
    sporeling,
    skeleton_warrior,
    fire_imp,
    mimic,
    quayside_scavenger,
    corruptor,
    split_morel,
    fungal_warden,
    fungal_oaf,
    fungal_ravager,
    fungal_shambler,
    fungal_devourer,
    bandit_lord,
    bandit_cutthroat,
    bandit_crossbowman,

    pub const HookWeight = enum { tiny, medium, large };

    pub fn hookWeight(kind: Kind) HookWeight {
        return switch (kind) {
            .pib, .slime_quarter, .larva, .sporeling => .tiny,
            .slime, .slime_half, .bloat, .spine_spitter, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_shambler, .bandit_cutthroat, .bandit_crossbowman => .medium,
            .golem, .regal_slime, .twinned_centipede, .mother_lantern, .great_twinned_toad, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_devourer, .bandit_lord => .large,
        };
    }

    pub fn eatsMeat(kind: Kind) bool {
        return switch (kind) {
            .pib, .spine_spitter, .twinned_centipede, .larva, .quayside_scavenger => true,
            .slime, .slime_half, .slime_quarter, .regal_slime, .bloat, .golem, .mother_lantern, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .corruptor, .split_morel, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .fungal_devourer, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => false,
        };
    }

    pub fn defaultAI(kind: Kind) AI {
        return switch (kind) {
            .twinned_centipede, .mother_lantern, .corruptor, .fungal_warden, .bandit_lord => .idle,
            .great_twinned_toad, .mimic => .idle_neutral,
            else => .idle_junkyard_dog,
        };
    }

    pub fn canPlace(kind: Kind) bool {
        return kind != .slime_half and kind != .slime_quarter;
    }

    pub fn split(kind: Kind) ?Kind {
        return switch (kind) {
            .slime => .slime_half,
            .slime_half => .slime_quarter,
            else => null,
        };
    }

    pub fn slotsNeeded(kind: Kind) usize {
        if (kind == .mother_lantern) return 1 + @as(usize, Brood.max_count);
        if (kind == .fungal_warden) return 1 + brawlers.len;
        return if (kind.split()) |child| 2 * child.slotsNeeded() else 1;
    }
};

pub const Behavior = enum {
    pib,
    slime,
    regal_slime,
    bloat,
    golem,
    spine_spitter,
    twinned_centipede,
    mother_lantern,
    larva,
    great_twinned_toad,
    sporeling,
    skeleton_warrior,
    fire_imp,
    mimic,
    quayside_scavenger,
    corruptor,
    split_morel,
    fungal_warden,
    fungal_oaf,
    fungal_ravager,
    fungal_shambler,
    fungal_devourer,
    bandit_lord,
    bandit_cutthroat,
    bandit_crossbowman,

    pub fn of(kind: Kind) Behavior {
        return switch (kind) {
            .slime_half, .slime_quarter => .slime,
            inline else => |k| @field(Behavior, @tagName(k)),
        };
    }
};

pub const SwipeFamily = enum { pib, skeleton_warrior, golem, twinned_centipede, mother_lantern, larva, great_twinned_toad, fire_imp, mimic, quayside_scavenger, fungal_warden, fungal_oaf, fungal_ravager, fungal_shambler, fungal_devourer, bandit_lord, bandit_cutthroat };

pub const Family = enum {
    pib,
    slime,
    bloat,
    golem,
    spine_spitter,
    twinned_centipede,
    mother_lantern,
    larva,
    great_twinned_toad,
    sporeling,
    skeleton_warrior,
    fire_imp,
    mimic,
    quayside_scavenger,
    corruptor,
    split_morel,
    fungal_warden,
    fungal_oaf,
    fungal_ravager,
    fungal_shambler,
    fungal_devourer,
    bandit_lord,
    bandit_cutthroat,
    bandit_crossbowman,

    pub fn of(kind: Kind) Family {
        return switch (kind) {
            .slime_half, .slime_quarter, .regal_slime => .slime,
            inline else => |k| @field(Family, @tagName(k)),
        };
    }

    pub fn swipe(family: Family) ?SwipeFamily {
        return switch (family) {
            inline else => |f| if (@hasField(SwipeFamily, @tagName(f))) @field(SwipeFamily, @tagName(f)) else null,
        };
    }
};
