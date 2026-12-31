const std = @import("std");
const map_placement = @import("placement.zig");
const script = @import("map_script.zig");
const ui = @import("editor_ui.zig");
const dialogue = @import("dialog_view.zig");
const Id = script.Id;

pub const Page = enum { dialogue, speakers, triggers, flags };
const TextKind = enum { name, speaker, prose, choice, title, color };
pub const Field = struct { kind: TextKind, index: usize = 0 };
pub const PickKind = enum {
    speaker,
    portrait,
    speaker_portrait,
    branch,
    choice_branch,
    choice_flag,
    choice_condition_kind,
    choice_condition_target,
    event,
    event_line,
    location,
    edge,
    settle_time,
    action_location,
    condition_kind,
    condition_target,
    action_kind,
    action_target,
    action_shop,
    delay,

    pub fn page(kind: PickKind) Page {
        return switch (kind) {
            .speaker, .portrait, .branch, .choice_branch, .choice_flag, .choice_condition_kind, .choice_condition_target => .dialogue,
            .speaker_portrait => .speakers,
            .event, .event_line, .location, .edge, .settle_time, .action_location, .condition_kind, .condition_target, .action_kind, .action_target, .action_shop, .delay => .triggers,
        };
    }

    pub fn onOtherPage(comptime kind: PickKind, comptime here: Page) noreturn {
        if (comptime kind.page() == here) @compileError(@tagName(kind) ++ " picks on " ++ @tagName(here) ++ " but has no handler there");
        unreachable;
    }
};
pub const Pick = struct {
    kind: PickKind,
    index: usize = 0,
    part: usize = 0,

    pub fn searchable(pick: Pick) bool {
        return switch (pick.kind) {
            .speaker, .portrait, .speaker_portrait, .branch, .choice_branch, .choice_flag, .choice_condition_target, .event_line, .location, .action_location, .condition_target, .action_target => true,
            .event, .edge, .settle_time, .choice_condition_kind, .condition_kind, .action_kind, .action_shop, .delay => false,
        };
    }
};

pub const Command = union(enum) {
    close,
    page: Page,
    select: Id,
    select_line: Id,
    add,
    add_line,
    new_branch,
    new_flag,
    add_choice,
    add_condition,
    add_action,
    remove_choice: usize,
    add_choice_condition: usize,
    remove_choice_condition: struct { choice: usize, condition: usize },
    remove_condition: usize,
    remove_action: usize,
    move_action: usize,
    priority: i8,
    enable,
    repeat,
    hold_for_boulders,
    delete,
    delete_line,
    confirm_delete,
    cancel_delete,
    preview,
    link_trigger,
    text: Field,
    pick: Pick,
    value: u32,
    dismiss,
    apply_text,
    edit_portrait,
    save_speaker,
    edit_speaker,

    pub fn fieldKind(command: Command) ?ui.FieldKind {
        return switch (command) {
            .pick => .pick,
            .text => .edit,
            else => null,
        };
    }

    pub fn tip(command: Command) ?[]const u8 {
        return switch (command) {
            .page => |page| switch (page) {
                .dialogue => "Write conversations and link responses to different lines.",
                .speakers => "Give a character one name and portrait, then use them on any line in any map.",
                .triggers => "Choose an event, check conditions and run actions in order.",
                .flags => "Remember choices or events so later triggers can check them.",
            },
            .preview => "Play from the selected line with every flag clear.",
            .enable => "Turn off this trigger to skip it during play. Its conditions and actions stay in place.",
            .text => |field| switch (field.kind) {
                .speaker => "Show this name on this line only. Leave it blank to hide the name.",
                .choice => "Write what the player can choose. The links below decide what happens next.",
                .title => "Show this text briefly on screen without renaming the area.",
                else => null,
            },
            .link_trigger => "Create a trigger that opens this conversation when the hero interacts at a named location.",
            .add_line => "Copy the speaker and portrait. A line with no responses or destination will continue to the new line.",
            .new_branch => "Create a line and make it the destination of this link.",
            .add_choice => "The first response inherits the current destination. Each response can lead to a different line.",
            .remove_choice => "Remove this response. Its destination line stays in the conversation.",
            .add_choice_condition => "Show this response only while every condition is true. If a line has responses but none can show, it continues or ends.",
            .remove_choice_condition => "Remove this requirement from the response.",
            .remove_condition => "Remove this requirement from the trigger.",
            .remove_action => "Remove this step from the sequence.",
            .move_action => "Run this action one step earlier.",
            .repeat => "Allow another run on a fresh event. For an entry trigger, the hero must leave and enter again.",
            .hold_for_boulders => "Pause player control during this sequence. The hero can still move clear of falling boulders.",
            .priority => "Higher numbers run first when several triggers fire together. Ties follow list order.",
            .add_condition => "Every condition must be true for the trigger to start.",
            .add_action => "Actions run from top to bottom. A wait delays the steps that follow.",
            .save_speaker => "Save this name and portrait to use on other lines and maps.",
            .edit_speaker => "Change the name or portrait on every line that uses this speaker.",
            .edit_portrait => "Change the angle, lighting, filter or expression, or save another version. Every line using the portrait changes with it.",
            .pick => |pick| switch (pick.kind) {
                .speaker => "Use a saved speaker, or write a name for this line only.",
                .portrait => "Override the portrait for this line only. Other lines keep their expressions.",
                .speaker_portrait => "Set the portrait for every line using this speaker unless the line has its own portrait.",
                .branch => "Choose the next line after this one, or end the conversation.",
                .choice_branch => "Choose where this response leads, or end the conversation.",
                .choice_flag => "Set a flag when the player chooses this response. Triggers can check it later.",
                .choice_condition_kind => "Every condition must pass for this response to appear. Changing the test clears its target.",
                .condition_kind => "Every condition must pass for the trigger to run. Changing the test clears its target.",
                .condition_target, .choice_condition_target => "Choose the flag or conversation to check. Checking it leaves its state unchanged.",
                .location => "Choose where the event must happen. Name the location on the map first.",
                .action_shop => "Choose the shop to open. The next action waits until the shop closes.",
                .event_line => "Choose the line that fires this trigger. Flags and waits run while the dialogue stays open. Other actions wait for it to close.",
                .edge => "Only count crossings through this side of the boundary.",
                .settle_time => "The hero must stay on the new side for this long. Crossing back cancels the event.",
                .action_location => "Choose the named location linked to the boulders, even if the trigger fires elsewhere.",
                .delay => "Wait this many seconds before the next action.",
                else => null,
            },
            else => null,
        };
    }
};

pub fn conditionTip(kind: script.ConditionKind) []const u8 {
    return switch (kind) {
        .flag_on => "Pass when a response or action has set the flag.",
        .flag_off => "Pass when the flag is clear, including before it has ever been set.",
        .finished_dialog => "Pass once the player has finished the chosen conversation.",
    };
}

pub fn eventTip(event: script.Event) ?[]const u8 {
    return switch (event) {
        .enter_location, .exit_location => "Use a named location or area. Limit crossings by edge or require time on the new side.",
        .interact => "Offer an interaction while the hero is inside and all conditions are met.",
        .conditions_match => "Fire when all conditions become true together. Add at least one condition.",
        .boulders_landed => "Wait for the boulders linked to a placed location to finish falling and rolling.",
        .chest_opened => "Check the position of the chest, regardless of which side the hero stands on.",
        .line_shown => "Fire when the chosen line appears, including when the hero returns to it.",
        .new_game => "Run when a new game begins. Loading a save skips this event.",
        .first_movement => "Wait for the player’s first movement in a new game.",
        .map_start => "Run once when the map starts. This can happen outside a new game.",
    };
}

pub fn actionTip(action: script.ActionKind) ?[]const u8 {
    return switch (action) {
        .open_dialog => "Start at the chosen line. Later actions wait for the dialogue to close.",
        .open_shop => "Open a shop. Later actions wait for it to close.",
        .clear_equipment => "Remove gear, arrows and spell scrolls. The player must collect equipment and scrolls to use them again.",
        .collapse_boulders => "Take over the fall from the usual entry event. Wait for the group to settle before continuing.",
        .face_boulders => "Turn the hero toward the center of the linked group.",
        .collect_chest_item => "Give the hero the contents of the chest that fired this trigger.",
        .show_title => "Show a temporary title. Area boundaries and names stay unchanged.",
        .wait => "Pause this sequence for the chosen number of seconds.",
        .set_flag => "Turn the flag on for conditions in dialogue and triggers.",
        .clear_flag => "Turn the flag off. Conditions that require it to be clear can now pass.",
        .wake_hero => "Stop the hero and play the wake-up sequence before continuing.",
    };
}

pub const no_edge = std.math.maxInt(u32);
pub const speaker_portrait = std.math.maxInt(u32);
// No placement has this ID, so the picker can offer the trigger's own location beside real ones.
pub const trigger_location = map_placement.unplaced_id;
