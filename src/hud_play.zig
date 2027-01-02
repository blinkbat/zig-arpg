const hud = @import("hud.zig");
const hud_tips = @import("hud_tips.zig");
const hud_title = @import("hud_title.zig");
const hud_loot = @import("hud_loot.zig");
const hud_equipment = @import("hud_equipment.zig");
const hud_status = @import("hud_status.zig");
const hud_meters = @import("hud_meters.zig");
const hud_dial = @import("hud_dial.zig");
const text_format = @import("text_format.zig");
const prompts = @import("prompt_text.zig");
const std = @import("std");
const list = @import("list.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const retro = @import("retro.zig");
const mother_lantern = @import("mother_lantern.zig");
const warrior = @import("skeleton_warrior.zig");
const hazard_model = @import("lantern_hazards.zig");
const wardrobe = @import("wardrobe.zig");
const progression = @import("progression.zig");
const map_items = @import("map_items.zig");
const consumables = @import("consumables.zig");
const interaction = @import("interaction.zig");
const v = rl.Vector3.init;
const Settings = retro.Settings;
const controls = @import("controls.zig");
const bindings = controls.bindings;
const art = @import("hud_art.zig");
const frame_watch = @import("frame_watch.zig");
const calc = @import("calc.zig");
const targeting = @import("targeting.zig");
const CommandRow = @import("command_row.zig");
const panel = art.panel;
const smallBorder = art.smallBorder;
const col = rl.Color.init;
const copyText = text_format.copy;

const fragments_size: f32 = 32;
const play_hint_size: f32 = 28;

pub fn commandBounds(view: hud.View, purse: rl.Rectangle) rl.Rectangle {
    const flask = hud_equipment.equipmentSlot(view.h, .flask);
    const inset = @max(flask.x + flask.width, view.w - purse.x) + 12;
    const height = play_hint_size + 8;
    return .init(inset, view.h - height - 7, view.w - 2 * inset, height);
}

pub const DeathReveal = struct {
    fade: hud_meters.Reveal = .{},
    dissolve: f32 = 0,

    pub fn update(r: *DeathReveal, g: *const sim.Game) f32 {
        if (g.state != .dead) return r.fade.update(g, false);
        const fall = g.fallProgress();
        r.dissolve = calc.ramp(fall, 0.2, 1);
        r.fade = hud_meters.Reveal.settled(g, calc.ease(fall, 0, 0.15));
        return r.fade.value;
    }
};

pub const Prompt = struct {
    reveal: hud_meters.Reveal = .{},
    text: std.BoundedArray(u8, max) = .{},

    const action_text = text_format.Format("{s}" ++ controls.hint_gap ++ "{s}", .{ bindings.interact.hintMax(), @max(script_action.len, text_format.longest(std.meta.Tag(interaction.Reach), reachLabel)) });
    const max = @max(action_text.max, climbHint(true).len, climbHint(false).len);

    fn interactionHint(buf: *action_text.Buffer, pad: bool, label: []const u8) []const u8 {
        return action_text.print(buf, .{ bindings.interact.hint(pad), label });
    }

    pub fn update(p: *Prompt, g: *const sim.Game, wanted: []const u8) f32 {
        if (!g.script.active and g.script.fade > 0) {
            p.reveal.value = 0;
            return 0;
        }
        if (p.reveal.stale(g) or p.reveal.value == 0) {
            p.text.clear();
            p.text.appendSliceAssumeCapacity(wanted);
        }
        return p.reveal.update(g, wanted.len != 0 and std.mem.eql(u8, wanted, p.text.constSlice()));
    }
};

pub const KegLock = struct {
    reveal: hud_meters.Reveal = .{},
    mark: ?targeting.Target.Mark = null,

    pub fn update(k: *KegLock, g: *const sim.Game) f32 {
        const wanted = if (g.state == .playing) g.lockedKeg() else null;
        if (k.reveal.stale(g) or k.reveal.value == 0) k.mark = wanted;
        return k.reveal.update(g, wanted != null and std.meta.eql(wanted, k.mark));
    }
};

fn drawLockMark(center: rl.Vector2, opacity: f32, outlined: bool) void {
    rl.drawCircleGradient(@intFromFloat(@round(center.x)), @intFromFloat(@round(center.y)), 9, rl.Color.white.fade(0.48 * opacity), rl.Color.white.fade(0));
    if (outlined) rl.drawCircleV(center, 5, art.faded(hud.ink, 0.85 * opacity));
    rl.drawCircleV(center, 3.1, rl.Color.white.fade(opacity));
}

const Transitions = struct {
    health_chip: hud_meters.Chip = .{},
    stamina_chip: hud_meters.Chip = .{ .regenerates = true },
    mana_chip: hud_meters.Chip = .{ .regenerates = true },
    foes: []hud_meters.FoeMeter = &.{},
    empty_foe: hud_meters.Reveal = .{},
    keg_lock: KegLock = .{},
    boss: hud_meters.BossMeter = .{},
    statuses: std.EnumArray(hud_status.Status, hud_status.StatusMeter) = .initFill(.{}),
    interaction_prompt: Prompt = .{},
    playtest_hint_reveal: hud_meters.Reveal = .{},
    banner_reveal: hud_meters.Reveal = .{},
    banner_label: hud_status.CombatLabel = .{ .text = "", .color = hud.ivory },
    death_reveal: DeathReveal = .{},
    belt_reveals: std.EnumArray(consumables.BeltItem, hud_meters.Reveal) = .initFill(.{}),
    belt_visible: hud_meters.Reveal = .{},
    ice_ammo: hud_meters.Reveal = .{},
    life_flask_reveal: hud_meters.Reveal = .{},
    mana_flask_reveal: hud_meters.Reveal = .{},
    spell_reveal: hud_meters.Reveal = .{},
    spell_ready_reveal: hud_meters.Reveal = .{},
    shown_spell: ?progression.Spell = null,

    pub fn foeMeters(t: *Transitions, count: usize) []hud_meters.FoeMeter {
        list.hold(hud_meters.FoeMeter, &t.foes, count, .{});
        return t.foes[0..count];
    }
};

pub var transitions = Transitions{};

pub fn resetTransitions() void {
    list.allocator.free(transitions.foes);
    transitions = .{};
}

fn frameGraph(end: f32, top: f32) void {
    const tall: f32 = 40;
    const slow = frame_watch.slowMs();
    const scale = tall / (2 * slow);
    var spans: [frame_watch.graph_frames]f32 = undefined;
    const recent = frame_watch.recent(&spans);
    const left = end - @as(f32, @floatFromInt(frame_watch.graph_frames));
    hud.borderedPanel(rl.Rectangle.init(left, top, end - left, tall), hud.panel_fill);
    const first = end - @as(f32, @floatFromInt(recent.len));
    for (recent, 0..) |ms, i| {
        const bar = @min(tall, ms * scale);
        hud.rect(first + @as(f32, @floatFromInt(i)), top + tall - bar, 1, bar, if (ms > slow) hud.blood else hud.dim);
    }
    hud.rule(left, top + tall - frame_watch.budgetMs() * scale, end, hud_status.stun_amber);
    hud.rule(left, top + tall - slow * scale, end, hud.blood);
    const caption_text = text_format.Format("{d} caught", .{u32});
    var buf: caption_text.Buffer = undefined;
    const caption = caption_text.print(&buf, .{frame_watch.captures()});
    hud.right(art.data, caption, end, top + tall + 4, 14, 0, hud.parchment);
}

const script_action = "Interact";

fn reachLabel(reach: std.meta.Tag(interaction.Reach)) []const u8 {
    return switch (reach) {
        .item, .chest_item => "Take loot",
        .chest, .mimic => "Open chest",
        .crystal => "Rest",
        .crystalline_bud => "Recover Fragments",
        .bridge => "Fell trunk",
        .hook_pole => "Hookshot",
        .inspect_hook_pole, .unlit_hook_pole => "Inspect",
        .gate => "Open gate",
        .fog_door => "Enter fog",
        .inspect_gate => "Inspect gate",
        .cave => "Traverse",
        .inspect_vines => "Inspect vines",
        .inspect_ricochet_stone => "Inspect stone",
        .inspect_chain => "Inspect chain",
        .inspect_brazier => "Inspect brazier",
        .inspect_torch => "Inspect torch",
        .ladder => "Mount ladder",
        .drop_ladder => "Drop ladder",
    };
}

test "hookshot interaction prompt uses the active Interact binding" {
    for ([_]bool{ false, true }) |pad| {
        var buf: Prompt.action_text.Buffer = undefined;
        try std.testing.expectEqualStrings(bindings.interact.with(pad, "Hookshot"), Prompt.interactionHint(&buf, pad, reachLabel(.hook_pole)));
        try std.testing.expectEqualStrings(bindings.interact.with(pad, "Inspect"), Prompt.interactionHint(&buf, pad, reachLabel(.inspect_hook_pole)));
        try std.testing.expectEqualStrings(bindings.interact.with(pad, "Inspect"), Prompt.interactionHint(&buf, pad, reachLabel(.unlit_hook_pole)));
    }
}

fn climbHint(pad: bool) [:0]const u8 {
    return controls.deviceHint(pad, prompts.Icon.ls.text() ++ " Up / Down", controls.arrow_glyphs.vertical, "Climb");
}

pub const Display = struct { pad: bool = false, performance: bool = false };

pub fn draw(font: rl.Font, g: *const sim.Game, phase: f32, display: Display, camera: rl.Camera3D, settings: *const Settings, actors: *const @import("art.zig").Actors, context: enum { play, playtest }, area: *@import("arena.zig").Arena, title_layer: *retro.Screen) !void {
    const pad = display.pad;
    const pixels = @import("render_target.zig").windowPixels();
    const view = hud.View.unscaled(pixels);
    _ = view.enter();
    defer rl.endMode2D();
    const w = view.w;
    const h = view.h;
    if (g.feel.dazzle > 0) hud.rect(0, 0, w, h, wardrobe.hexColor(mother_lantern.flash_tint, calc.toByte(0.92 * calc.ease(g.feel.dazzle, 0, 1))));
    hud_dial.dayDial(phase);
    const max_hp: f32 = @floatFromInt(g.traveler.stats.maxHp());
    const hp = @as(f32, @floatFromInt(g.traveler.hp)) / max_hp;
    hud_meters.meter(hud_meters.health_bar, hp, if (g.poisoned()) hud.poison else hud.blood, transitions.health_chip.update(g, hp, max_hp), 1);
    const sb = hud_meters.stamina_bar;
    const max_stamina = g.traveler.stats.maxStamina();
    const stamina = g.traveler.stamina / max_stamina;
    hud_meters.meter(sb, stamina, hud.endurance, transitions.stamina_chip.update(g, stamina, max_stamina), 1);
    const max_mana = g.traveler.stats.maxMana();
    const mana = g.traveler.mana / max_mana;
    hud_meters.meter(hud_meters.mana_bar, mana, hud.mana_tint, transitions.mana_chip.update(g, mana, max_mana), 1);
    if (g.feel.mana_flash > 0 or g.feel.stamina_flash > 0) {
        const stamina_fade = calc.ramp(g.feel.stamina_flash, 0, sim.stamina_flash_time);
        rl.beginBlendMode(.additive);
        if (g.feel.mana_flash > 0) smallBorder(hud.outset(hud_meters.mana_bar, hud_meters.meter_border_pad), hudManaFlash(g.feel.mana_flash));
        if (g.feel.stamina_flash > 0) {
            const amber = hud.flashAmber(calc.fromByte(235) * stamina_fade);
            smallBorder(hud.outset(sb, hud_meters.meter_border_pad), amber);
        }
        rl.endBlendMode();
        if (g.feel.stamina_flash > 0) rl.drawRectangleRec(sb, col(234, 146, 74, @intFromFloat(80 * stamina_fade)));
    }
    if (display.performance) {
        const fps = rl.getFPS();
        const performance_text = text_format.Format("{d} fps   {d:.1} ms", .{ i32, f32 });
        var buf: performance_text.Buffer = undefined;
        const perf = performance_text.print(&buf, .{ fps, 1000 / @as(f32, @floatFromInt(@max(1, fps))) });
        hud.right(art.data, perf, w - hud.hud_margin.x, 18, 16, 0, hud.parchment);
        if (frame_watch.on) frameGraph(w - hud.hud_margin.x, 40);
    }
    const dying = transitions.death_reveal.update(g);
    hud_equipment.equipment(g, h);
    const fragments_text = text_format.Format("{d}", .{u16});
    var fragments_buf: fragments_text.Buffer = undefined;
    const fragments = fragments_text.print(&fragments_buf, .{g.traveler.fragments});
    const purse = hud_loot.purseRect(w, h, hud.width(art.data, fragments, fragments_size, 0));
    panel(purse, hud.button_fill);
    smallBorder(purse, .white);
    art.icon(.fragment, purse.x + 24, purse.y + purse.height / 2, 40, 1);
    art.engravedAt(art.data, fragments, purse.x + purse.width - 14, .right, purse.y + (purse.height - fragments_size) / 2, fragments_size, 0, hud.ivory);
    transitions.boss.draw(font, g, view);
    inline for (comptime std.enums.values(hud_status.Status)) |status| {
        const look = comptime hud_status.status_looks.get(status);
        const meter_state = transitions.statuses.getPtr(status);
        const protected = if (look.immunity) |immunity| g.traveler.buffs.left(immunity.buff) else 0;
        const alpha = if (protected > 0)
            meter_state.follow(g, look.immunity.?.label, calc.number(protected) / calc.number(consumables.Buffs.full(look.immunity.?.buff)))
        else if (look.ailment) |kind|
            meter_state.update(g, &@field(g.traveler.ailments, @tagName(kind)), look.active, look.buildup)
        else
            meter_state.follow(g, if (g.hazards.rooted()) look.active else null, g.hazards.root / hazard_model.root_time);
        meter_state.draw(font, hud_status.statusAt(w, h, status), look.color, alpha);
    }
    const hint_alpha = transitions.playtest_hint_reveal.update(g, context == .playtest and g.script.wake == null) * (1 - dying);
    const action: ?[]const u8 = if (g.state != .playing) null else if (g.reachable(area)) |reach| reachLabel(reach) else if (g.resting == null and g.script.prompt_ready and !g.script.active and g.script.fade == 0) script_action else null;
    var action_buf: Prompt.action_text.Buffer = undefined;
    const prompt_text = if (g.climb != null)
        climbHint(pad)
    else if (action) |a|
        Prompt.interactionHint(&action_buf, pad, a)
    else
        "";
    const available = hud_loot.lootHintOpacity(g) * (1 - dying);
    const prompt = transitions.interaction_prompt.update(g, prompt_text);
    var commands = CommandRow{ .pad = pad, .size = play_hint_size, .backing = true };
    var prompt_buf: [Prompt.max + 1]u8 = undefined;
    if (prompt > 0) commands.reveal(copyText(&prompt_buf, transitions.interaction_prompt.text.constSlice()), prompt * available);
    hud_loot.drawLootNotices(font, g, pad, view, purse, 1 - dying);
    if (g.state == .dead) commands.reveal(bindings.restart.with(pad, "Rise"), dying);
    if (hint_alpha > 0) {
        commands.reveal(bindings.pause.with(pad, "Return to editor"), hint_alpha * hud_loot.lootHintOpacity(g));
        commands.reveal(bindings.tome.prompt(pad), hint_alpha * hud_loot.lootHintOpacity(g));
    }
    if (!pad and display.performance and frame_watch.on) commands.reveal(comptime controls.actionHint(controls.keyGlyph(frame_watch.mark_key), "Mark frame"), available);
    commands.draw(commandBounds(view, purse), hud.ivory);
    var projector: ?retro.Projector = null;
    for (g.foes, actors.visibility, transitions.foeMeters(g.foes.len), 0..) |*f, shown, *foe_meter, i| {
        if (!foe_meter.occupied(f, transitions.empty_foe)) continue;
        const health = hud_meters.healthFraction(f);
        const lost = foe_meter.chip.update(g, health, @floatFromInt(f.max_hp));
        const locked = g.state == .playing and g.lockedFoe() == i;
        const wanted = g.state == .playing and !f.tune().boss and (locked or f.hp != f.max_hp or f.stun != 0 or f.state.disrupted());
        const bar = foe_meter.bar.update(g, wanted);
        const lock = foe_meter.lock.update(g, locked);
        const marked = shown * f.marksShown();
        const visibility = marked * bar;
        const has_marks = dying < 1 and f.indicators.active();
        const broken = f.kind == .skeleton_warrior and f.shield_hp == 0 and f.shield_impact > 0;
        const stunned = f.state == .stunned;
        if (marked == 0 or (bar == 0 and lock == 0 and !has_marks and !broken and !stunned)) continue;
        const marks = f.marks();
        if (projector == null) projector = retro.Projector.init(camera, pixels, settings);
        const top = view.toView(projector.?.project(v(f.pos.x, f.pos.y + marks.bar, f.pos.z)));
        const sign_alpha = marked * (1 - dying);
        if (has_marks) hud_status.drawIndicators(font, &f.indicators, top, g.time, sign_alpha, i + 1);
        if (stunned and sign_alpha > 0) {
            const stun = hud_status.StatusSign.stun(f);
            const alpha = sign_alpha * stun.effect.opacity();
            if (stun.label > 0) hud_status.CombatLabel.staggered.draw(font, top.x, hud_status.CombatLabel.statusY(top), sign_alpha * stun.label);
            if (alpha > 0) hud_status.stars(top, g.time, alpha);
        }
        if (broken) {
            const age = warrior.break_time - f.shield_impact;
            const alpha = sign_alpha * calc.window(age, 0, 0.06, 0.34, 0.5);
            const y = if (has_marks or stunned) hud_status.CombatLabel.aboveMarks(top) else hud_status.CombatLabel.statusY(top);
            hud_status.CombatLabel.feedback(.break_guard).?.draw(font, top.x, y, alpha);
        }
        const x = top.x - hud_meters.foe_bar.width / 2;
        const y = top.y;
        if (lock > 0) {
            drawLockMark(view.toView(projector.?.project(f.aimPoint(g.target_tail))), marked * lock, f.lantern_motion != null);
        }
        if (bar == 0) continue;
        const b = hud_meters.foe_bar.border;
        hud.rect(x, y, hud_meters.foe_bar.width, hud_meters.foe_bar.height, art.faded(hud.ink, visibility));
        const inner = hud_meters.foe_bar.width - 2 * b;
        const filled = inner * health;
        hud.rect(x + b + filled, y + b, inner * lost - filled, hud_meters.foe_bar.height - 2 * b, art.faded(hud_meters.chip_tint, visibility));
        hud.rect(x + b, y + b, filled, hud_meters.foe_bar.height - 2 * b, hud.blood.fade(visibility));
        hud.rect(x + b, y + b, filled, 1, hud.blood_edge.fade(visibility));
        hud_meters.stunBar(.init(x, y + hud_meters.foe_bar.height + hud_meters.foe_bar.gap, hud_meters.foe_bar.width, hud_meters.foe_bar.stun_height), f.stunLevel(), stunned, visibility);
    }
    transitions.empty_foe = hud_meters.Reveal.settled(g, 0);
    const keg_lock = transitions.keg_lock.update(g);
    if (transitions.keg_lock.mark) |mark| if (keg_lock > 0) {
        if (projector == null) projector = retro.Projector.init(camera, pixels, settings);
        const shown = g.vision.renderOpacity(g.pos, mark.heart, actors.fade, area);
        drawLockMark(view.toView(projector.?.project(mark.heart)), shown * keg_lock, false);
    };
    const banner_now = if (g.state == .playing and g.feel.feedback_time > 0) hud_status.CombatLabel.feedback(g.feel.feedback) else null;
    if (banner_now) |shown| transitions.banner_label = shown;
    const banner = transitions.banner_reveal.update(g, banner_now != null);
    const signs = hud_status.HeroSigns.of(&g.traveler.ailments, g.hazards.root);
    if (banner > 0 or (dying < 1 and (signs.marks.active() or g.hazards.rooted()))) {
        if (projector == null) projector = retro.Projector.init(camera, pixels, settings);
        const p = view.toView(projector.?.project(actors.rig.crown()));
        var y = hud_status.CombatLabel.statusY(p);
        if (dying < 1 and signs.marks.active()) {
            hud_status.drawIndicators(font, &signs.marks, p, g.time, 1 - dying, 0);
            for (std.enums.values(hud_status.Indicators.Kind)) |kind| {
                if (signs.marks.opacity(kind) > 0) {
                    y = hud_status.CombatLabel.aboveMarks(p);
                    break;
                }
            }
        }
        inline for (comptime std.enums.values(hud_status.Status)) |status| {
            const alpha = signs.labels.get(status) * (1 - dying);
            if (alpha > 0) {
                hud_status.CombatLabel.ailment(status).draw(font, p.x, y, alpha);
                y -= hud_status.CombatLabel.step;
            }
        }
        if (banner > 0) transitions.banner_label.draw(font, p.x, y, banner);
    }
    if (dying > 0) {
        hud.rect(0, h / 2 - 58, w, 116, art.faded(col(16, 17, 19, 224), dying));
        rl.endMode2D();
        defer _ = view.enter();
        try hud_title.drawDeathTitle(font, w, h, title_layer, dying, transitions.death_reveal.dissolve);
    }
    drawRestCurtain(g, view);
    if (!g.script.active and g.script.fade == 0) if (g.tutorial(false)) |tip| {
        const tips = &g.traveler.tips;
        const height = hud_tips.tipHeight(tip, g);
        switch (tip) {
            .sword => hud_tips.swordTip(font, view, pad, height, tips.sword.hand, tips.sword.opacity),
            inline .bow, .buckler, .empty_flask => |t| hud_tips.pickupTip(font, view, pad, height, @field(map_items.Item, @tagName(t)), @field(tips, @tagName(t)).opacity),
            .dodge => hud_tips.dodgeTip(view, pad, height, tips.dodge.opacity),
            .damage => hud_tips.damageTip(font, view, pad, height, g.traveler.belt, tips.damage.opacity),
        }
    };
}

pub fn drawRestCurtain(g: *const sim.Game, view: hud.View) void {
    hud.curtain(view, g.restCurtain());
}

fn hudManaFlash(time: f32) rl.Color {
    return hud.flashAmber(calc.ramp(time, 0, sim.stamina_flash_time));
}
