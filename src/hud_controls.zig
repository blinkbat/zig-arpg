const hud = @import("hud.zig");
const text_format = @import("text_format.zig");
const prompts = @import("prompt_text.zig");
const rl = @import("raylib");
const vision = @import("vision.zig");
const hero_action = @import("hero_action.zig");
const controls = @import("controls.zig");
const bindings = controls.bindings;
const art = @import("hud_art.zig");
const CommandRow = @import("command_row.zig");
const v2 = rl.Vector2.init;
const bronze = art.bronze;
const gild = art.gild;

const panel_inset: f32 = 26;
const rule_gap: f32 = 11;
const row_step: f32 = 28;

const HintRow = struct { field: ?hero_action.Input.Field = null, name: [:0]const u8, hint: *const fn (bool) [:0]const u8 };

fn hintRow(comptime field: hero_action.Input.Field) HintRow {
    const b = @field(bindings, @tagName(field));
    return .{ .field = field, .name = b.name, .hint = struct {
        fn hint(pad: bool) [:0]const u8 {
            return b.hint(pad);
        }
    }.hint };
}

const lock_rows = [_]HintRow{
    hintRow(.toggle_lock),
    .{ .name = bindings.target.name, .hint = bindings.target.hint },
    hintRow(.switch_part),
};

const listed = blk: {
    var list: []const controls.Binding = &.{};
    for (controls.action_bindings) |a| {
        const in_lock = for (lock_rows) |r| {
            if (r.field == a.field) break true;
        } else false;
        if (in_lock) continue;
        list = list ++ .{a.binding};
        if (a.field == .cycle_item) {
            var first = a.binding;
            first.name = "Select first belt item";
            first.keys = a.binding.held(false);
            first.buttons = a.binding.held(true);
            list = list ++ .{first};
        }
    }
    const all = list ++ .{ bindings.advance, bindings.tome, bindings.pause };
    break :blk all[0..all.len].*;
};
const title_height: f32 = 60;
fn aimHint(pad: bool) [:0]const u8 {
    return if (pad) prompts.Icon.rs.text() else comptime prompts.Icon.pointer.text() ++ " Point during mouse actions";
}
const unlisted = [_]HintRow{
    .{ .name = "Move", .hint = bindings.move.hint },
    .{ .name = "Aim", .hint = aimHint },
};
const list_gap: f32 = 8;
const lock_step = row_step;
const hour_step: f32 = 43;
const footer_height: f32 = 41;
const controls_size = v2(526, title_height + rule_gap + (unlisted.len + listed.len) * row_step + list_gap + rule_gap + (lock_rows.len - 1) * lock_step + hour_step + footer_height);
const panel_right = controls_size.x - panel_inset;

fn controlsBounds(w: f32, h: f32) rl.Rectangle {
    return .init((w - controls_size.x) / 2, (h - controls_size.y) / 2, controls_size.x, controls_size.y);
}
pub fn backButton(w: f32, h: f32) rl.Rectangle {
    const size = v2(170, 34);
    const bounds = controlsBounds(w, h);
    return .{ .x = bounds.x + bounds.width - panel_inset - 1 - size.x, .y = bounds.y + bounds.height - 16 - size.y, .width = size.x, .height = size.y };
}
pub fn controlsPanel(font: rl.Font, w: f32, h: f32, pad: bool, phase: f32) void {
    hud.rect(0, 0, w, h, hud.scrim);
    const background = controlsBounds(w, h);
    const x = background.x;
    const y = background.y;
    hud.borderedPanel(background, hud.ink);
    hud.label(font, "Controls", x + panel_inset, y + 15, 34, 0.4, hud.ivory);
    var row: f32 = title_height;
    hud.rule(x + panel_inset, y + row, x + panel_right, bronze);
    row += rule_gap;
    for (unlisted) |u| {
        bindingRow(font, x, y + row, u.name, u.hint(pad));
        row += row_step;
    }
    for (listed) |b| {
        bindingRow(font, x, y + row, b.name, b.hint(pad));
        row += row_step;
    }
    row += list_gap;
    hud.rule(x + panel_inset, y + row, x + panel_right, bronze);
    row += rule_gap;
    for (lock_rows, 0..) |r, i| {
        bindingRow(font, x, y + row, r.name, r.hint(pad));
        row += if (i + 1 == lock_rows.len) hour_step else lock_step;
    }
    const hour: u32 = @intFromFloat(vision.hourOf(phase));
    const hour_text = text_format.Format("Hour   {d:0>2}", .{u32});
    var buf: hour_text.Buffer = undefined;
    hud.label(font, hour_text.print(&buf, .{hour}), x + panel_inset, y + row, 17, 0, gild);
    const back = backButton(w, h);
    rl.drawRectangleRec(back, hud.button_fill);
    CommandRow.single(back, bindings.back.prompt(pad), hud.dim);
}

fn bindingRow(font: rl.Font, x: f32, y: f32, name: [:0]const u8, hint: [:0]const u8) void {
    hud.label(font, name, x + panel_inset, y, 20, 0, hud.ivory);
    hud.right(font, hint, x + panel_right, y, 19, 0, gild);
}
