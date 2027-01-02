const std = @import("std");
const bank = @import("sound_bank.zig");
const script = @import("map_script.zig");
const text_format = @import("text_format.zig");
const wardrobe = @import("wardrobe.zig");
const sameTag = @import("placement.zig").sameTag;
const Kind = @import("foe_kind.zig").Kind;

pub const Name = script.List(u8, 96);
pub const About = script.List(u8, 256);
pub const Action = struct {
    key: bank.Key,
    group: ?bank.Group,
    name: Name,
    about: About,

    fn init(key: bank.Key, group: ?bank.Group, name: []const u8, about: []const u8) Action {
        return .{
            .key = key,
            .group = group,
            .name = Name.fromSlice(text_format.clip(name, Name.max)) catch unreachable,
            .about = About.fromSlice(text_format.clip(about, About.max)) catch unreachable,
        };
    }
};
pub const List = @import("list.zig").List(Action);

pub fn groupTitle(group: bank.Group) [:0]const u8 {
    return switch (group) {
        .hero => "You",
        .combat => "Your attacks",
        .crystal => "Crystals",
        .world => "World",
        .loot => "Loot",
        .menus => "Menus",
        .foes => "Foes",
        .bosses => "Bosses",
        .voices => "Dialogue",
    };
}

const Words = struct { []const u8, []const u8 };

const fades = " Quieter from farther away.";

fn cueWords(cue: bank.Cue) Words {
    return switch (cue) {
        .footstep => .{ "Footsteps", "Each step you take on dry ground." },
        .splash => .{ "Wading", "Stepping into shallow water, then each step through it." },
        .roll => .{ "Dodge roll", "Starting a roll." },
        .drink => .{ "Drink a flask", "Drinking a flask, or using a belt item such as a Murkberry." },
        .hurt => .{ "You get hurt", "A hit takes health and you survive. Damage over time stays silent." },
        .death => .{ "You die", "Your health runs out." },
        .revive => .{ "You come back", "Waking up again after you die." },
        .last_stand => .{ "Last Stand saves you", "The Last Stand passive leaves you alive at 1 health." },
        .swing => .{ "Light swing", "A light attack coming through, whether or not it hits." },
        .heavy_swing => .{ "Heavy swing", "A heavy attack coming through, whether or not it hits." },
        .bow_shot => .{ "Shoot an arrow", "An arrow leaving your bow." },
        .firebolt => .{ "Cast Firebolt", "The bolt leaving your hand." },
        .parry_attempt => .{ "Try a parry", "Starting a parry, before anything has hit it." },
        .parry => .{ "Parry lands", "Turning a hit aside and staggering the attacker." },
        .block => .{ "Block a hit", "A hit landing on your raised guard." },
        .guard_break => .{ "Guard breaks", "A hit goes through your raised guard." },
        .hook_fire => .{ "Fire the hookshot", "The hook leaving your hand." },
        .hook_catch => .{ "Hook catches", "The hook taking hold of a pole, a shield or a foe." },
        .hook_glance => .{ "Hook bounces off", "The hook hitting something it can’t hold." },
        .hook_land => .{ "Land from a hook pull", "Touching down after the hook pulls you to a pole." },
        .sit_at_crystal => .{ "Sit at a crystal", "Sitting down to rest." },
        .leave_crystal => .{ "Leave a crystal", "Back on your feet after resting." },
        .learn_passive => .{ "Learn a passive", "Spending fragments in the skill tree." },
        .refund_passive => .{ "Refund a passive", "Giving a passive back at a crystal." },
        .memorize_spell => .{ "Memorize a spell", "Choosing the spell you carry." },
        .set_flasks => .{ "Set your flasks", "Applying the split between life and mana flasks." },
        .enter_cave => .{ "Use a cave entrance", "Going in or out through a cave door." },
        .open_gate => .{ "Open a gate", "A gate starting to open." },
        .cross_fog => .{ "Walk through fog", "Stepping into a fog door." },
        .climb_ladder => .{ "Climb a ladder", "Getting onto a ladder, going up or down." },
        .drop_ladder => .{ "Drop a ladder", "Letting a raised ladder down." },
        .cut_vines => .{ "Cut vines", "Each cut into the vines over a cave." },
        .inspect => .{ "Look at something", "Your thought when you examine something, such as a locked gate, vines or an unlit fire." },
        .boulder_impact => .{ "Boulder lands", "A falling boulder hitting the ground, or a minecart hitting rocks or a gap." ++ fades },
        .keg_explosion => .{ "Powder keg explodes", "A powder keg or a Firebomb going off." ++ fades },
        .spore_explosion => .{ "Shambler bursts", "A Fungal Shambler blowing up in a cloud of spores." ++ fades },
        .break_bones => .{ "Smash bones", "A pile of bones breaking apart." ++ fades },
        .break_wood => .{ "Smash wood", "A crate, barrel, plank, weapon rack or minecart breaking." ++ fades },
        .throw_switch => .{ "Throw a track switch", "An arrow knocking a minecart switch over." },
        .break_chain => .{ "Break a chain", "A drawbridge chain snapping off its post." ++ fades },
        .break_goods => .{ "Smash goods", "A table of goods or a sack breaking." ++ fades },
        .open_chest => .{ "Open a chest", "The lid coming up." },
        .take_chest_loot => .{ "Take from a chest", "Lifting the item out of an open chest." },
        .pickup => .{ "Pick up an item", "Taking something lying in the world." },
        .reclaim_bud => .{ "Reclaim your Crystalline Bud", "Getting back the fragments you left when you died." },
        .menu_open => .{ "Open the pause menu", "Pausing the game." },
        .menu_close => .{ "Close the pause menu", "Going back to the game." },
        .menu_move => .{ "Move through a menu", "The highlight moving to another row, slot or skill." },
        .menu_confirm => .{ "Confirm", "Choosing something in a menu." },
        .menu_cancel => .{ "Cancel", "Backing out of a menu page or choice." },
        .menu_tab => .{ "Switch tabs", "Turning to another Tome page." },
        .menu_adjust => .{ "Adjust a value", "Each step of a slider, the flask split or an item amount." },
        .menu_denied => .{ "Not allowed", "Choosing something you can’t do right now." },
        .start_game => .{ "Start the game", "Starting or continuing from a save slot." },
        .open_tome => .{ "Open the Tome", "Opening your stats, equipment and items." },
        .close_tome => .{ "Close the Tome", "Putting the Tome away." },
        .equip_item => .{ "Equip something", "Putting on a weapon, armor, ring or belt item." },
        .remove_item => .{ "Take something off", "Emptying a slot in Equipment." },
        .use_item => .{ "Use an item in the Tome", "Using one or more of an item from Items." },
        .open_note => .{ "Read a note", "A note opening." },
        .close_note => .{ "Put a note away", "A note closing." },
        .dismiss_tip => .{ "Dismiss a tip", "Closing a first-time tip." },
        .next_line => .{ "Next line of dialogue", "Moving on to the next thing someone says." },
        .choose_reply => .{ "Choose a reply", "Picking an answer in a conversation." },
        .end_conversation => .{ "End a conversation", "Leaving, or finishing the last line." },
        .open_shop => .{ "Open a shop", "A shop opening during a conversation." },
        .close_shop => .{ "Close a shop", "Leaving a shop." },
    };
}

fn foeName(kind: Kind) []const u8 {
    return switch (kind) {
        .slime_half => comptime "Half " ++ wardrobe.Model.slime.name(),
        .slime_quarter => comptime "Quarter " ++ wardrobe.Model.slime.name(),
        else => sameTag(wardrobe.Model, kind).?.name(),
    };
}

fn deedWords(deed: bank.Action) Words {
    return switch (deed) {
        .attack => .{ "attacks", "Winding up to strike." ++ fades },
        .hurt => .{ "is hurt", "A hit takes health and it survives." ++ fades },
        .death => .{ "dies", "The killing blow, instead of the hurt sound." ++ fades },
    };
}

fn fmt(buf: []u8, comptime pattern: []const u8, args: anytype) []const u8 {
    return std.fmt.bufPrint(buf, pattern, args) catch unreachable;
}

pub fn gather(list: *List, map: []const u8, lines: []const script.Line, sounds: *const bank.Bank) void {
    list.clear();
    var buf: [script.Prose.max + script.Label.max]u8 = undefined;
    for (std.enums.values(bank.Cue)) |cue| {
        const name, const about = cueWords(cue);
        list.add(.init(bank.cueKey(cue), cue.group(), name, about));
    }
    for ([_]bank.Group{ .foes, .bosses }) |group| for (std.enums.values(Kind)) |kind| {
        if (bank.foeGroup(kind) != group) continue;
        for (std.enums.values(bank.Action)) |deed| {
            const verb, const about = deedWords(deed);
            list.add(.init(bank.foeKey(kind, deed), group, fmt(&buf, "{s} {s}", .{ foeName(kind), verb }), about));
        }
    };
    if (map.len != 0) for (lines) |*line| {
        const speaker = if (line.speaker.items().len != 0) line.speaker.items() else line.name.items();
        var action = Action.init(bank.lineKey(map, line.id), .voices, fmt(&buf, "{s}{s}line {d}", .{ speaker, if (speaker.len == 0) "" else ", ", line.id }), line.text.items());
        std.mem.replaceScalar(u8, action.about.values.slice(), '\n', ' ');
        action.name.values.slice()[0] = std.ascii.toUpper(action.name.items()[0]);
        list.add(action);
    };
    for (sounds.entries.items) |*entry| for (entry.keys) |key| {
        for (list.constSlice()) |*action| {
            if (bank.sameEvent(action.key.items(), key.items())) break;
        } else list.add(elsewhere(key, &buf));
    };
}

fn elsewhere(key: bank.Key, buf: []u8) Action {
    const home, const id = bank.lineOf(key.items()) orelse return .init(key, null, key.items(), "The game no longer plays this.");
    return .init(key, null, fmt(buf, "Line {s} on {s}", .{ id, home }), "A line that isn’t in the open map.");
}

test "every action has its own key and a distinct name that says what happens" {
    var list = List{};
    defer list.deinit();
    gather(&list, "test_first", &.{ .{ .id = 42, .text = try .fromSlice("Well\nmet") }, .{ .id = 7, .speaker = try .fromSlice("Luido") } }, &.{});
    for (list.constSlice(), 0..) |*action, i| {
        for (list.constSlice()[0..i]) |*earlier| {
            try std.testing.expect(!std.mem.eql(u8, earlier.key.items(), action.key.items()));
            try std.testing.expect(!std.mem.eql(u8, earlier.name.items(), action.name.items()));
        }
        try std.testing.expect(std.mem.indexOfScalar(u8, action.name.items(), '_') == null);
        try std.testing.expect(action.group == .voices or action.about.items().len > 0);
    }
    const lines = list.constSlice()[list.len - 2 ..];
    try std.testing.expectEqualStrings("line/test_first/42", lines[0].key.items());
    try std.testing.expectEqualStrings("Line 42", lines[0].name.items());
    try std.testing.expectEqualStrings("Well met", lines[0].about.items());
    try std.testing.expectEqualStrings("Luido, line 7", lines[1].name.items());
}

test "sounds linked to another map stay reachable once" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var sounds = bank.Bank{ .root = tmp.dir };
    defer sounds.deinit();
    const label = try script.Label.fromSlice("test_voice");
    for ([_]u64{ 1, 2 }) |id| try sounds.change(id, label, &.{0.2}, bank.lineKey("test_cave", 3));
    try sounds.change(1, label, &.{0.2}, bank.foeKey(.pib, .hurt));
    var list = List{};
    defer list.deinit();
    gather(&list, "test_first", &.{}, &sounds);
    var found: usize = 0;
    for (list.constSlice()) |*action| if (action.group == null) {
        found += 1;
        try std.testing.expectEqualStrings("Line 3 on test_cave", action.name.items());
    };
    try std.testing.expectEqual(1, found);
}
