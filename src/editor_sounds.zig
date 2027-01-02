const std = @import("std");
const calc = @import("calc.zig");
const rl = @import("raylib");
const hud = @import("hud.zig");
const board = @import("editor_board.zig");
const ui = @import("editor_ui.zig");
const input = @import("editor_input.zig");
const control = @import("controls.zig");
const Edit = @import("editor_script_text.zig").Edit;
const SearchText = @import("map_script.zig").Label;
const Hover = @import("editor_tip.zig").Hover;
const mix = @import("sound_mix.zig");
const io = @import("sound_io.zig");
const bank_mod = @import("sound_bank.zig");
const files = @import("sound_project.zig");
const themes = @import("sound_theme.zig");
const actions = @import("sound_actions.zig");
const Bank = bank_mod.Bank;
const styles = @import("sound_style.zig");
const presets = @import("sound_presets.zig");
const Warp = @import("sound_effects.zig").Warp;
const Preset = presets.Preset;
const Effect = styles.Effect;
const Style = mix.Style;
const a = mix.alloc;
const f = mix.float;
const R = rl.Rectangle.init;
const Box = rl.Rectangle;
const cell = board.cell;
const Size = ui.Size;
const Scope = enum {
    block,
    layer,
    sound,

    fn ink(scope: Scope) rl.Color {
        return switch (scope) {
            .block => ui.chosen,
            .layer => ui.water_blue,
            .sound => ui.lilac,
        };
    }
    fn volume(scope: Scope) []const u8 {
        return switch (scope) {
            .block => "Block volume",
            .layer => "Layer volume",
            .sound => "Sound volume",
        };
    }
};
const Menu = enum { sound, block, layer, presets, effects };
const Section = union(enum) { trim, effect: Effect };
const Purpose = enum {
    add,
    swap,
    layer,

    fn verb(purpose: Purpose) []const u8 {
        return switch (purpose) {
            .add => "Add",
            .swap => "Swap",
            .layer => "Layer",
        };
    }
};
const Filter = union(enum) {
    all,
    group: bank_mod.Group,
    elsewhere,

    fn admits(filter: Filter, group: ?bank_mod.Group) bool {
        return switch (filter) {
            .all => true,
            .group => |g| group == g,
            .elsewhere => group == null,
        };
    }
};
const Destination = union(enum) { close, quit, actions, fresh, sound: u64 };
const Dialog = union(enum) { name, shelve, remove: u64, forget: u64, leave: Destination };
const Clipboard = struct {
    block: mix.Block,
    detached: ?mix.Samples = null,

    fn detach(clip: *Clipboard, project: *files.Project) void {
        if (clip.detached != null) return;
        const source = &project.sources.items[clip.block.source];
        clip.detached = source.*;
        source.* = &.{};
    }

    fn deinit(clip: Clipboard) void {
        if (clip.detached) |samples| a.free(samples);
    }
};
const Mode = enum { idle, playing, recording, example };
const trim_floor_db = files.trim_floor_db;

const Command = union(enum) {
    dismiss,
    apply_text,
    confirm,
    discard,
    close,
    actions,
    action: usize,
    filter: Filter,
    silent,
    fresh,
    open: u64,
    take_out: u64,
    browse: Purpose,
    browse_close,
    shelf: themes.Place,
    use: u64,
    forget: u64,
    rename,
    save,
    duplicate,
    shelve,
    export_wave,
    undo,
    redo,
    menu: Menu,
    close_menu,
    scope: Scope,
    expand: Section,
    record,
    play,
    stop,
    rewind,
    overdub,
    loop,
    normalize,
    fit,
    zoom_in,
    zoom_out,
    track: u8,
    mute: u8,
    solo: u8,
    previous,
    next,
    align_start,
    split,
    copy,
    paste,
    remove,
    reverse,
    trim,
    trim_start,
    trim_end,
    untrim,
    level,
    bake,
    copy_style,
    paste_style,
    preset: Preset,
    add_effect: Effect,
    drop_effect: Effect,
    dry,
    bypass,
    audition,
    search,
    clear,
    example: usize,
    hear: u64,
    sample: u64,
    library_search,
    clear_library,
    pub fn fieldKind(c: Command) ?ui.FieldKind {
        return switch (c) {
            .rename, .search, .library_search => .edit,
            .menu => .pick,
            else => null,
        };
    }
    pub fn tip(c: Command) ?[]const u8 {
        return switch (c) {
            .rename => "Name this sound so you can tell it from the others here.",
            .library_search => "Find library sounds by name or category. Words can appear in any order.",
            .shelf => "Show or hide what’s in here.",
            .search => "Search by what happens, who does it or the name of a sound it plays.",
            .clear, .clear_library => "Clear the search and show everything in this list.",
            .silent => "Show only what makes no sound yet.",
            .actions => "Pick something else in the game to work on.",
            .fresh => "Start a blank sound here. Record it, drop a WAV or build it from library sounds.",
            .open => "Edit this sound. Changes stay with this action.",
            .take_out => "Stop playing this sound here.",
            .hear => "Play the saved sound as the game plays it.",
            .use => "Use this sound here.",
            .forget => "Delete this sound from the library.",
            .duplicate => "Save a second version to edit. The game shuffles the versions.",
            .shelve => "Put a copy in the library so you can use it for other actions.",
            .browse => |purpose| switch (purpose) {
                .add => "Pick a library sound. The game shuffles this action’s sounds.",
                .swap => "Pick a library sound to play instead of this one.",
                .layer => "Pick a library sound to play on top of this one.",
            },
            .preset => |preset| preset.purpose(),
            .add_effect => |effect| effect.purpose(),
            .drop_effect => "Take this effect off the block.",
            .dry => "Take every effect off and go back to the recording.",
            .menu => |menu| switch (menu) {
                .sound => "Swap, duplicate, share or export this sound.",
                .block => "Copy, paste and bake the selected block.",
                .layer => "Play something else at the same time.",
                .presets => "Pick a ready-made set of effects. It replaces the block’s volume, fades and effects.",
                .effects => "Pick one effect to add to this block.",
            },
            .scope => |scope| switch (scope) {
                .block => "Change only the selected block.",
                .layer => "Change every block on this layer together.",
                .sound => "Change the finished sound, with every layer in it.",
            },
            .overdub => "Record on an empty layer while the rest plays.",
            .trim_start => "Cut everything before the cursor.",
            .trim_end => "Cut everything after the cursor.",
            .untrim => "Bring back everything you trimmed from this block.",
            .bake => "Print the effects into a new recording, then add more on top. Undo brings the controls back.",
            .reverse => "Play this block backwards. The original recording stays intact.",
            .zoom_in => "Zoom in around the gold cursor for finer cuts.",
            .zoom_out => "Zoom out to see more of the timeline.",
            .record => "Record the default microphone on the selected layer. Existing audio plays through your headphones. Stop to keep the take.",
            .normalize => std.fmt.comptimePrint("Match active loudness across sounds at {d} dB RMS. Leave {d} dB for peaks before the master fader.", .{ mix.active_rms_db, mix.peak_room_db }),
            .level => "Set this block’s volume from the original recording. Effects and layer volume still apply.",
            .trim => std.fmt.comptimePrint("Trim quiet ends below {d} dB. Leave a small margin around the sound.", .{trim_floor_db}),
            .loop => "Repeat from the cursor. Turn on before playing.",
            .play => "Play the mix from the gold cursor. Stop returns to that position.",
            .audition => "Hear just the selected block and its effects.",
            .copy_style => "Copy volume, fades and effects without copying audio.",
            .paste_style => "Replace this block’s settings with the copied style.",
            .copy => "Copy this block with its trims and effects, even between sounds.",
            .paste => "Place the copied block at the cursor on the selected layer.",
            .previous, .next => "Select a block in creation order, including blocks hidden under another take.",
            .align_start => "Move the selected block to the start of the sound.",
            .split => "Cut the selected block in two at the cursor.",
            .remove => "Remove the selected block. Undo restores it.",
            .bypass => "Hear the recording without its volume, fades or effects.",
            .example => "Hear this action. Each sound plays once per shuffle.",
            .sample => "Hear this sound without using it.",
            .solo => "Hear only solo layers. Muted layers stay silent.",
            .mute => "Silence this layer here and in the game.",
            .track => "Select the destination for a recording or pasted block.",
            .save => "Save this sound. The game plays the new version straight away.",
            .export_wave => std.fmt.comptimePrint("Write a {d} kHz mono WAV in the local sounds folder.", .{mix.frames_per_ms}),
            .fit => "Show the whole sound.",
            else => null,
        };
    }
};
const Pass = board.Pass(Command);
const Slider = union(enum) {
    track: u8,
    master,
    effect: Style.Field,
    head,
    rest,

    fn tip(slider: Slider) []const u8 {
        return switch (slider) {
            .track => "Adjust every block on this layer.",
            .master => "Adjust the finished sound, after Normalize. Lower it to leave room for other game sounds.",
            .head => "Cut from the beginning of the recording.",
            .rest => "Cut from the end of the recording.",
            .effect => |key| switch (key) {
                .gain => "Adjust only this block. Layer and whole sound volume still apply.",
                .fade_in => "Bring the start of the block up from silence. A short fade can soften clicks.",
                .fade_out => "Bring the end of the block down to silence.",
                .high_pass => "Reduce frequencies below this point to cut low rumble.",
                .low_pass => "Reduce frequencies above this point to soften hiss or muffle the sound.",
                .gate => "Quiet sounds below this level. Raise it to cut background noise between louder sounds.",
                .compress => "Bring loud peaks and quiet details closer together.",
                .drive => "Add distortion by pushing louder sounds into saturation.",
                .tape => "Play the block through worn tape. Raise it for thicker lows, duller highs, more fuzz and a little hiss.",
                .echo => "Mix in delayed repeats. Delay sets the time between them.",
                .delay => "Set the spacing between repeats. Raise Echo to hear them.",
                .room => "Add short reflections to make the sound seem indoors.",
                .tremolo => "Make the volume rise and fall. Rate sets the speed.",
                .pulse => "Set the number of volume pulses per second. Raise Tremolo to hear them.",
                .speed => "100 plays as recorded. 50 is half speed and an octave down. 200 is twice as fast and an octave up.",
                .pitch => "Shift by semitones. 12 is one octave. The length stays the same.",
                .cents => "Shift by hundredths of a semitone.",
                .stretch => "100 is the recorded length. 200 lasts twice as long at the same pitch.",
                .grain => "Size of the pieces Stretch and Pitch rebuild the sound from. Keep it short for hits and longer for voices and drones.",
                .bend_from => "Semitones above or below the recording as the block begins.",
                .bend_to => "Semitones above or below the recording as the block ends.",
                .stutter => "How many times each slice plays.",
                .stutter_ms => "Length of each slice.",
                .punch => "Raise it to sharpen the hit. Lower it to soften the hit.",
                .sustain => "Raise it to bring up what rings after the hit. Lower it to dry the sound out.",
                .bass => "Raise or lower everything below about 200 Hz.",
                .mid => "Raise or lower the tones around Middle at.",
                .mid_hz => "The tone that Middle raises or lowers.",
                .treble => "Raise or lower everything above about 5,000 Hz.",
                .sweep => "How much of the sound passes through the moving filter.",
                .sweep_from => "Where the filter sits as the block begins. Highs above it are cut.",
                .sweep_to => "Where the filter sits as the block ends.",
                .resonance => "Raise it for a sharper whistle where the filter sits.",
                .vowel => "How strongly the mouth shapes the sound.",
                .mouth => "Move from ah (0) through eh, ee and oh to oo (100).",
                .fold => "Raise it for harsher, buzzier overtones.",
                .bits => std.fmt.comptimePrint("Fewer bits sound rougher. {d} is clean.", .{Style.bits_off}),
                .crush_rate => std.fmt.comptimePrint("A lower rate sounds duller and grittier. {d} is clean.", .{Style.crush_rate_off}),
                .ring => "How much of the sound the tone replaces.",
                .ring_hz => "Low tones growl and high tones chime.",
                .noise => "How much noise follows the sound.",
                .noise_hz => "Low is a rumble, high is a hiss.",
                .crackle => "How loud the pops are.",
                .crackle_rate => "How many pops play each second.",
                .vibrato => "How far the pitch wavers, in hundredths of a semitone.",
                .vibrato_hz => "How fast the pitch wavers.",
                .chorus => "How loud the drifting copies are.",
                .chorus_hz => "How fast the copies drift.",
                .chorus_ms => "How far the copies drift.",
                .flanger => "How strong the whoosh is.",
                .flanger_hz => "How fast the whoosh moves.",
                .flanger_ring => "Raise it for a more metallic whoosh.",
                .phaser => "How strong the swirl is.",
                .phaser_hz => "How fast the swirl turns.",
                .metal => "How long the pipe rings.",
                .metal_hz => "The note the pipe rings at.",
                .echo_dark => "Dull each repeat more than the last.",
                .reverb => "How much of the sound lingers.",
                .reverb_time => "How long the sound takes to fade away.",
                .reverb_dark => "Soften the highs as the sound fades.",
                .reverb_wait => "Leave a gap before the reverb starts. A longer gap suggests a bigger space.",
                .limiter => "How hard to push. Peaks stop just below full level.",
                .bypass => unreachable,
            },
        };
    }
};
const Drag = union(enum) { block: struct { index: usize, origin: u32, kind: enum { move, left, right }, lanes: usize }, knob: Slider, seek };
const Scroll = struct {
    offset: f32 = 0,
    drag: ui.Scrollbar.Drag = .{},
    fn begin(s: *Scroll, p: *Pass, box: Box, height: f32) void {
        if (p.hit(box)) s.offset -= p.wheel * board.wheel_scroll;
        s.offset = p.scrollbar(box, height, s.offset, &s.drag);
        p.clip(box);
    }
};
pub const Desk = struct {
    bank: *Bank,
    open: bool = false,
    quit: bool = false,
    project: files.Project = .{},
    waves: [mix.capacity]Waveform = @splat(.{}),
    library: files.Library = .{},
    events: actions.List = .{},
    action: ?actions.Action = null,
    link: ?u64 = null,
    browsing: ?Purpose = null,
    scope: Scope = .block,
    menu: ?Menu = null,
    opened: ?Section = null,
    revealing: bool = false,
    kept: std.EnumSet(Effect) = .initEmpty(),
    track: u8 = 0,
    cursor: u32 = 0,
    origin: u32 = 0,
    span: u32 = initial_span,
    selected: ?usize = null,
    clipboard: ?Clipboard = null,
    style: ?Style = null,
    mode: Mode = .idle,
    loop: bool = false,
    recording: []f32 = &.{},
    output: []f32 = &.{},
    head: u32 = 0,
    start: u32 = 0,
    peak: f32 = 0,
    clipped: bool = false,
    auditioning: bool = false,
    drag: ?Drag = null,
    before: mix.State = .{},
    nudged: ?Nudge = null,
    library_scroll: Scroll = .{},
    shelf: @import("list.zig").List(Shelved) = .{},
    last_shelf: ?struct { query: SearchText, place: ?themes.Place, revision: u64 } = null,
    place: ?themes.Place = null,
    detail: Scroll = .{},
    sounds_scroll: Scroll = .{},
    versions: @import("list.zig").List(Row) = .{},
    last_roster: ?struct { key: bank_mod.Key, revision: u64, assignments: u64 } = null,
    actions_scroll: Scroll = .{},
    filtered: @import("list.zig").List(usize) = .{},
    last_search: ?struct { query: SearchText, filter: Filter, silent: bool, assignments: u64 } = null,
    filter: Filter = .all,
    silent: bool = false,
    query: Edit = Edit.init(.{ .kind = .name }, ""),
    names: Edit = Edit.init(.{ .kind = .name }, ""),
    typing: ?Command = null,
    modal: ?Dialog = null,
    edit: Edit = Edit.init(.{ .kind = .name }, ""),
    notice: [256]u8 = undefined,
    notice_len: usize = 0,
    ttl: f32 = 0,
    warning: bool = false,
    sync_failed: bool = false,
    const initial_span = mix.rate * 5;

    pub fn create(bank: *Bank) !*Desk {
        const s = try a.create(Desk);
        s.* = .{ .bank = bank };
        return s;
    }
    pub fn destroy(s: *Desk) void {
        s.stop();
        s.library.deinit();
        s.events.deinit();
        s.filtered.deinit();
        s.shelf.deinit();
        s.versions.deinit();
        s.project.deinit();
        if (s.clipboard) |clip| clip.deinit();
        a.destroy(s);
    }
    pub fn show(s: *Desk, editor: anytype) void {
        s.open = true;
        if (rl.isFileDropped()) rl.unloadDroppedFiles(rl.loadDroppedFiles());
        s.refreshActions(editor.name.constSlice(), editor.map.script.lines.items);
        s.refresh();
        if (s.bank.blocked) s.problem(error.UnreadableBank);
    }
    fn refreshActions(s: *Desk, map: []const u8, lines: []const @import("map_script.zig").Line) void {
        s.last_search = null;
        actions.gather(&s.events, map, lines, s.bank);
        if (s.action == null) return;
        for (s.events.constSlice()) |*event| {
            if (bank_mod.sameEvent(s.key(), event.key.items())) {
                s.action = event.*;
                return;
            }
        }
        if (!s.dirty()) s.run(.actions);
    }
    fn refresh(s: *Desk) void {
        s.library.scan(s.bank.root) catch |err| s.problem(err);
    }
    fn dirty(s: *const Desk) bool {
        return s.sync_failed or s.project.dirty();
    }
    fn key(s: *const Desk) []const u8 {
        return if (s.action) |*action| action.key.items() else "";
    }
    fn playing(s: *const Desk, id: u64) bool {
        return s.action != null and s.bank.assigned(id, s.key());
    }
    fn canSwap(s: *const Desk) bool {
        return s.link != null and s.playing(s.link.?) and !s.dirty();
    }
    fn isOpen(s: *const Desk, id: u64) bool {
        return s.link == id or s.project.id == id;
    }
    const Row = struct { id: u64, name: mix.Name, playing: bool };
    fn roster(s: *Desk) []const Row {
        const action = &(s.action orelse return &.{});
        if (s.last_roster) |*cached| {
            if (cached.revision == s.library.revision and cached.assignments == s.bank.assignment_serial and
                bank_mod.sameEvent(cached.key.items(), s.key())) return s.versions.constSlice();
        }
        s.last_roster = .{ .key = action.key, .revision = s.library.revision, .assignments = s.bank.assignment_serial };
        s.versions.clear();
        for (s.bank.variations(s.key())) |i| {
            const entry = &s.bank.entries.items[i];
            s.versions.add(.{ .id = entry.id, .name = entry.name, .playing = true });
        }
        for (s.library.list.items) |*item| {
            if (item.belongs(s.key()) and !s.playing(item.id))
                s.versions.add(.{ .id = item.id, .name = item.name, .playing = false });
        }
        return s.versions.constSlice();
    }
    fn fetch(s: *const Desk, id: u64) !files.Project {
        if (s.library.find(id) != null) return files.Project.load(s.bank.root, id);
        const entry = s.bank.find(id) orelse return error.FileNotFound;
        var project = files.Project{};
        errdefer project.deinit();
        try project.addOwned(try a.dupe(f32, entry.data), 0, 0);
        project.state.blocks.slice()[0].style = styles.plain;
        project.state.name = entry.name;
        project.saved = project.state;
        return project;
    }
    fn previewSound(s: *const Desk, id: u64) !struct { name: mix.Name, data: []f32 } {
        const open = id == s.project.id and s.project.belongs(s.key());
        var other = if (open) files.Project{} else try files.Project.load(s.bank.root, id);
        defer other.deinit();
        const shown = if (open) &s.project else &other;
        return .{ .name = shown.state.name, .data = try shown.renderForPublication() };
    }
    fn needsPublication(s: *const Desk, project: *const files.Project) !bool {
        const entry = s.bank.find(project.id) orelse return false;
        if (!entry.has(s.key())) return false;
        const state = &project.state;
        if (!std.mem.eql(u8, state.name.items(), entry.name.items()) or state.duration() != entry.data.len) return true;
        const samples = try mix.render(state, project.sources.items, null);
        defer a.free(samples);
        for (samples, entry.data) |sample, published| {
            if (mix.quantize(sample) != published) return true;
        }
        return false;
    }
    fn say(s: *Desk, comptime pattern: []const u8, args: anytype) void {
        s.notice_len = (std.fmt.bufPrint(&s.notice, pattern, args) catch "Error").len;
        s.ttl = 4;
        s.warning = false;
    }
    fn problem(s: *Desk, err: anyerror) void {
        const message: []const u8 = switch (err) {
            error.NoMicrophone => "Cannot record. Check your default microphone and microphone permission.",
            error.NoPlaybackDevice => "Check your default playback device.",
            error.InvalidWave => "Drop a readable WAV file.",
            error.DuplicateName => "That name is in the library. Choose a different name.",
            error.NameRequired => "Enter a name without leading or trailing spaces.",
            error.PickBlock => "Click a block first.",
            error.PlaceCursorInsideBlock => "Place the cursor inside the selected block.",
            error.TakeTooLong => std.fmt.comptimePrint("Sounds can last {d} seconds. Shorten this or move it earlier.", .{mix.limit / mix.rate}),
            error.UnreadableBank => "Cannot read the game’s sounds. They are protected until you fix or remove sounds.bank.",
            error.SaveAndReopen => "Save and reopen to clear unused recordings.",
            error.LayersFull => std.fmt.comptimePrint("All {d} layers are in use.", .{mix.tracks}),
            error.TooManyBlocks => std.fmt.comptimePrint("All {d} blocks are in use.", .{mix.capacity}),
            error.TooLoud => "These effects are too loud to bake. Lower the volume first.",
            error.EmptyMix => "The mix is silent. Check mute, solo and gain.",
            error.SomeSoundsUnreadable => "Some sessions could not be read. Their files are unchanged.",
            else => @errorName(err),
        };
        s.say("{s}", .{message});
        s.warning = true;
        s.ttl = 8;
    }
    fn block(s: *Desk) ?*mix.Block {
        if (s.scope != .block) return null;
        const i = s.selected orelse return null;
        return &s.project.state.blocks.slice()[i];
    }
    fn choose(s: *Desk, i: usize) void {
        if (s.selected != i) s.tidy();
        s.selected = i;
        s.scope = .block;
        s.track = s.block().?.track;
    }
    fn chooseTrack(s: *Desk, track: u8) void {
        if (s.track != track) s.selected = null;
        s.track = track;
    }
    fn chooseChanged(s: *Desk, before: *const mix.State) void {
        const state = &s.project.state;
        const old = before.blocks.constSlice();
        for (state.blocks.constSlice(), 0..) |b, i| {
            if (i >= old.len or !std.meta.eql(b, old[i])) return s.choose(i);
        }
        if (state.blocks.len != old.len) return s.last();
        for (state.lanes, before.lanes, 0..) |now, was, i| if (!std.meta.eql(now, was)) {
            s.chooseTrack(@intCast(i));
            s.scope = .layer;
            return;
        };
        if (state.gain != before.gain or state.normalize != before.normalize) s.scope = .sound;
    }
    fn changes(s: *const Desk, i: usize) bool {
        return switch (s.scope) {
            .block => s.selected == i,
            .layer => s.project.state.blocks.constSlice()[i].track == s.track,
            .sound => true,
        };
    }
    fn tidy(s: *Desk) void {
        s.kept = .initEmpty();
        s.opened = null;
        s.detail = .{};
    }
    fn last(s: *Desk) void {
        s.selected = null;
        if (s.project.state.blocks.len != 0) s.choose(s.project.state.blocks.len - 1);
    }
    fn fit(s: *Desk) void {
        s.origin = 0;
        const len = s.project.state.duration();
        s.span = if (len == 0) initial_span else std.math.clamp(len + len / 12, mix.rate / 2, mix.limit);
    }
    fn zoom(s: *Desk, factor: f32, t: f32) void {
        const anchor = f(s.origin) + t * f(s.span);
        s.span = std.math.clamp(mix.frames(f(s.span) * factor), mix.rate / 20, mix.limit);
        s.origin = @min(mix.limit - s.span, mix.frames(anchor - t * f(s.span)));
    }
    fn follow(s: *Desk, at: u32) void {
        if (at < s.origin or at > s.origin + s.span) s.origin = @min(mix.limit - s.span, at -| s.span / 4);
    }
    fn stop(s: *Desk) void {
        if (s.mode == .idle) return;
        const rec = s.mode == .recording;
        const reading = io.meter();
        const n = reading.pos;
        s.clipped = s.clipped or reading.clipped;
        io.stop();
        s.mode = .idle;
        a.free(s.output);
        s.output = &.{};
        if (rec) s.finishRecording(n) catch |err| s.problem(err);
    }
    fn finishRecording(s: *Desk, n: u32) !void {
        const data = s.recording;
        s.recording = &.{};
        const take = a.realloc(data, n) catch |err| {
            a.free(data);
            return err;
        };
        if (take.len == 0) return s.say("No audio recorded", .{});
        try s.insert(take);
        if (s.clipped) {
            s.say("Take kept. Input clipped. Lower the microphone level for the next take.", .{});
            s.warning = true;
        } else s.say("Recorded {d:.2} s on layer {d}", .{ f(n) / mix.rate, s.track + 1 });
    }
    fn insert(s: *Desk, data: []f32) !void {
        const before = s.project.state;
        try s.project.addOwned(data, s.cursor, s.track);
        s.project.change(&before);
        s.last();
        s.fit();
    }
    fn transport(s: *Desk, record: bool, only: bool) !void {
        s.stop();
        if (only and s.block() == null) return error.PickBlock;
        if (record and s.cursor >= mix.limit) return error.TakeTooLong;
        if (record and s.project.available() < mix.limit - s.cursor) return error.SaveAndReopen;
        if (record and s.project.state.blocks.len >= mix.capacity) return error.TooManyBlocks;
        const samples = try mix.render(&s.project.state, s.project.sources.items, if (only) s.selected else null);
        errdefer a.free(samples);
        if (!record and samples.len == 0) return error.EmptyMix;
        const start = if (only) s.block().?.at else if (!record and s.cursor >= samples.len) 0 else s.cursor;
        const playback = if (only) samples else samples[@min(start, samples.len)..];
        const capture = try a.alloc(f32, if (record) mix.limit - start else 0);
        errdefer a.free(capture);
        try io.start(playback, s.loop and !record, capture);
        s.recording = capture;
        s.output = samples;
        s.start = start;
        s.head = start;
        s.mode = if (record) .recording else .playing;
        s.clipped = false;
        s.peak = 0;
        s.ttl = 0;
        s.auditioning = only;
        if (record) {
            s.browsing = null;
        }
    }
    fn freshName(s: *const Desk) mix.Name {
        var buf: [mix.Name.max]u8 = undefined;
        var n: usize = 1;
        search: while (true) : (n += 1) {
            const name = if (n == 1) "Recording" else fmt(&buf, "Recording {d}", .{n});
            for (s.library.list.items) |*item| {
                if (item.belongs(s.key()) and std.ascii.eqlIgnoreCase(item.name.items(), name)) continue :search;
            }
            return mix.Name.fromSlice(name) catch unreachable;
        }
    }
    fn save(s: *Desk, copy: bool) !void {
        s.stop();
        const action = &(s.action orelse return);
        const p = &s.project;
        const data = try p.renderForPublication();
        defer a.free(data);
        const before = p.state;
        const home = p.home;
        const separate = copy or !p.belongs(action.key.items());
        if (p.state.name.items().len == 0) p.state.name = s.freshName();
        p.home = action.key;
        p.save(s.bank.root, separate) catch |err| {
            p.state.name = before.name;
            p.home = home;
            return err;
        };
        p.change(&before);
        try s.library.put(p.item());
        if (copy) s.link = null;
        s.sync_failed = true;
        try s.bank.place(p.id, p.state.name, data, action.key, s.link);
        s.link = p.id;
        s.sync_failed = false;
        s.say("Saved {s}", .{p.state.name.items()});
    }
    fn askName(s: *Desk, dialog: Dialog) void {
        s.modal = dialog;
        s.edit = Edit.init(.{ .kind = .name }, s.project.state.name.items());
        s.edit.text.selectAll();
        s.ttl = 0;
    }
    fn go(s: *Desk, dest: Destination, force: bool) !void {
        s.stop();
        if (!force and s.dirty()) {
            s.modal = .{ .leave = dest };
            return;
        }
        if (dest == .close or dest == .quit) {
            if (s.dirty()) try s.loadProject(if (s.link) |id| .{ .sound = id } else .fresh);
            s.open = false;
            s.quit = dest == .quit;
        } else try s.loadProject(dest);
        s.modal = null;
    }
    fn loadProject(s: *Desk, target: Destination) !void {
        var project = if (target == .sound) try s.fetch(target.sound) else files.Project{};
        defer project.deinit();
        const pending = try s.needsPublication(&project);
        s.installProject(target, &project, pending);
    }
    fn installProject(s: *Desk, target: Destination, project: *files.Project, pending: bool) void {
        if (s.clipboard) |*clip| clip.detach(&s.project);
        std.mem.swap(files.Project, &s.project, project);
        s.link = if (target == .sound) target.sound else null;
        if (target == .actions) s.action = null;
        s.browsing = null;
        s.nudged = null;
        for (&s.waves) |*wave| wave.key = null;
        s.sync_failed = pending;
        s.cursor = 0;
        s.track = 0;
        s.scope = .block;
        s.last();
        s.fit();
        s.ttl = 0;
        s.tidy();
    }
    fn openFirst(s: *Desk) !void {
        const rows = s.roster();
        try s.go(if (rows.len > 0) .{ .sound = rows[0].id } else .fresh, true);
    }
    pub fn pick(s: *Desk, action: actions.Action) !void {
        const previous = s.action;
        s.action = action;
        errdefer s.action = previous;
        try s.openFirst();
        s.sounds_scroll = .{};
        s.detail = .{};
    }
    fn takeOut(s: *Desk, id: u64) !void {
        s.stop();
        const item = s.library.find(id);
        if (item != null and item.?.belongs(s.key())) {
            try files.remove(s.bank, id);
            s.library.drop(id);
        } else if (s.playing(id)) {
            const entry = s.bank.find(id).?;
            try s.bank.change(id, entry.name, entry.data, s.action.?.key);
        }
        if (s.isOpen(id)) s.openFirst() catch |err| {
            try s.go(.fresh, true);
            return err;
        };
    }
    fn use(s: *Desk, id: u64) !void {
        s.stop();
        const action = &(s.action orelse return);
        const purpose = s.browsing orelse return;
        if (purpose == .swap and !s.canSwap()) {
            s.browsing = null;
            return;
        }
        var other = try files.Project.load(s.bank.root, id);
        defer other.deinit();
        if (purpose == .layer) return s.layer(&other);
        const data = try other.renderForPublication();
        defer a.free(data);
        try s.bank.place(id, other.state.name, data, action.key, if (purpose == .swap) s.link else null);
        s.browsing = null;
        const target = Destination{ .sound = id };
        if (s.dirty()) return s.go(target, false);
        s.installProject(target, &other, false);
        s.modal = null;
        s.say("{s} now plays {s}", .{ action.name.items(), s.project.state.name.items() });
    }
    fn layer(s: *Desk, other: *files.Project) !void {
        const p = &s.project;
        const before = p.state;
        const sources = p.sources.items.len;
        errdefer {
            while (p.sources.items.len > sources) a.free(p.sources.pop().?);
            p.state = before;
        }
        const first = before.blocks.len == 0;
        const track = if (first and std.meta.eql(before.lanes[s.track], mix.Track{})) s.track else s.emptyTrack() orelse return error.LayersFull;
        if (first) {
            p.state.normalize = other.state.normalize;
            p.state.gain = other.state.gain;
            if (before.name.items().len == 0) p.state.name = other.state.name;
        }
        const level = if (first) 0 else try other.state.level(other.sources.items);
        var copied: [mix.capacity]?u16 = @splat(null);
        for (0..other.state.blocks.len) |i| {
            const source = &other.state.blocks.constSlice()[i];
            if (!other.state.audible(source.track)) continue;
            const gain = other.state.lanes[source.track].gain + level;
            var b = source.*;
            b.style = b.style.heard();
            const combined = b.style.gain + gain;
            const bake = (gain != 0 and b.style.limiter > 0) or combined < Style.gain_knob.low or combined > Style.gain_knob.high;
            if (bake) {
                other.bakeWithGain(i, gain) catch |err| if (err == error.EmptyMix) continue else return err;
                b = source.*;
            } else b.style.gain = combined;
            b.at += s.cursor;
            b.track = track;
            if (!bake) if (copied[source.source]) |index| {
                b.source = index;
                try p.addBlock(null, b);
                continue;
            };
            const data = try a.dupe(f32, other.sources.items[source.source]);
            p.addBlock(data, b) catch |err| {
                a.free(data);
                return err;
            };
            if (!bake) copied[source.source] = p.state.blocks.constSlice()[p.state.blocks.len - 1].source;
        }
        if (p.state.blocks.len == before.blocks.len) return error.EmptyMix;
        p.change(&before);
        s.browsing = null;
        s.last();
        s.fit();
        s.say("Added {s} on layer {d}", .{ other.state.name.items(), s.track + 1 });
    }
    fn emptyTrack(s: *const Desk) ?u8 {
        for (0..mix.tracks) |i| {
            if (!std.meta.eql(s.project.state.lanes[i], mix.Track{})) continue;
            for (s.project.state.blocks.constSlice()) |b| {
                if (b.track == i) break;
            } else return @intCast(i);
        }
        return null;
    }
    pub fn cancel(s: *Desk) void {
        s.stop();
        if (s.drag != null) s.project.change(&s.before);
        s.drag = null;
        s.typing = null;
        s.menu = null;
    }
    pub fn requestClose(s: *Desk) void {
        s.run(.close);
    }
    pub fn asking(s: *const Desk) bool {
        return s.modal != null or s.mode == .recording;
    }
    pub fn requestQuit(s: *Desk) bool {
        s.cancel();
        if (s.modal != null) return false;
        if (s.dirty()) {
            s.modal = .{ .leave = .quit };
            return false;
        }
        s.open = false;
        return true;
    }
    fn run(s: *Desk, c: Command) void {
        s.apply(c) catch |err| s.problem(err);
    }
    fn apply(s: *Desk, c: Command) !void {
        const project = &s.project;
        const state = &project.state;
        const b = s.block();
        if (s.mode == .recording and c != .stop) return;
        if (c != .search and c != .library_search) s.typing = null;
        s.ttl = 0;
        s.menu = null;
        switch (c) {
            .menu => |menu| s.menu = menu,
            .close_menu => {},
            .dismiss => s.modal = null,
            .close => try s.go(.close, false),
            .actions => try s.go(.actions, false),
            .action => |i| try s.pick(s.events.constSlice()[i]),
            .filter => |filter| {
                s.filter = filter;
                s.actions_scroll = .{};
            },
            .silent => {
                s.silent = !s.silent;
                s.actions_scroll = .{};
            },
            .fresh => try s.go(.fresh, false),
            .open => |id| if (s.isOpen(id)) {
                s.browsing = null;
            } else try s.go(.{ .sound = id }, false),
            .take_out => |id| {
                s.stop();
                const item = s.library.find(id);
                const lost = item == null or !item.?.shelved() or (s.isOpen(id) and s.dirty());
                if (lost) s.modal = .{ .remove = id } else try s.takeOut(id);
            },
            .browse => |purpose| {
                s.browsing = purpose;
                s.library_scroll = .{};
            },
            .browse_close => s.browsing = null,
            .shelf => |place| s.turnTo(place),
            .use => |id| try s.use(id),
            .forget => |id| {
                s.stop();
                s.modal = .{ .forget = id };
            },
            .save => try s.save(false),
            .duplicate => try s.save(true),
            .shelve => s.askName(.shelve),
            .rename => s.askName(.name),
            .apply_text => {
                if (!@import("map_names.zig").validTitle(s.edit.value())) return error.NameRequired;
                const name = try mix.Name.fromSlice(s.edit.value());
                if (s.modal.? == .shelve) {
                    if (s.library.named(name.items()) != null) return error.DuplicateName;
                    try s.library.put(try project.shelve(s.bank.root, name));
                    s.say("{s} is in the library", .{name.items()});
                } else {
                    const before = state.*;
                    state.name = name;
                    project.change(&before);
                }
                s.modal = null;
            },
            .discard => try s.go(s.modal.?.leave, true),
            .confirm => switch (s.modal.?) {
                .remove => |id| {
                    try s.takeOut(id);
                    s.modal = null;
                },
                .forget => |id| {
                    try files.forget(s.bank.root, id);
                    s.modal = null;
                    s.library.drop(id);
                },
                .leave => |dest| {
                    try s.save(false);
                    try s.go(dest, true);
                },
                .name, .shelve => unreachable,
            },
            .export_wave => {
                const data = try project.renderForPublication();
                defer a.free(data);
                var buf: [64]u8 = undefined;
                s.say("Exported sounds/{s}", .{try files.exportWave(s.bank.root, data, &buf)});
            },
            .scope => |scope| {
                s.scope = scope;
                s.detail = .{};
            },
            .expand => |section| {
                s.opened = if (std.meta.eql(s.opened, section)) null else section;
                s.revealing = true;
            },
            .overdub => {
                const track = s.emptyTrack() orelse return error.LayersFull;
                try s.transport(true, false);
                s.track = track;
                s.selected = null;
            },
            .stop => s.stop(),
            .play, .record, .audition => try s.transport(c == .record, c == .audition),
            .loop => s.loop = !s.loop,
            .rewind => {
                s.stop();
                s.cursor = 0;
                s.origin = 0;
            },
            .fit => s.fit(),
            .zoom_in, .zoom_out => s.zoom(if (c == .zoom_in) 0.5 else 2, std.math.clamp((f(s.cursor) - f(s.origin)) / f(s.span), 0, 1)),
            .previous, .next => {
                const n: usize = state.blocks.len;
                if (n == 0) return;
                const forward = c == .next;
                const current = s.selected orelse if (forward) n - 1 else 0;
                s.choose(calc.wrapStep(current, n, forward));
                s.cursor = s.block().?.at;
                s.follow(s.cursor);
            },
            .track => |t| {
                s.track = t;
                s.selected = null;
                s.scope = .layer;
            },
            .undo, .redo => {
                s.stop();
                const before = state.*;
                try project.step(c == .undo);
                if (s.browsing == .swap and !s.canSwap()) s.browsing = null;
                s.chooseChanged(&before);
                s.tidy();
                s.fit();
            },
            .copy => {
                const selected = b orelse return error.PickBlock;
                if (s.clipboard) |clip| clip.deinit();
                s.clipboard = .{ .block = selected.* };
                s.say("Block copied", .{});
            },
            .copy_style => {
                const selected = b orelse return error.PickBlock;
                s.style = selected.style;
                s.say("Style copied", .{});
            },
            .search, .library_search => s.typing = c,
            .clear => {
                s.query = Edit.init(.{ .kind = .name }, "");
                s.actions_scroll = .{};
            },
            .clear_library => {
                s.names = Edit.init(.{ .kind = .name }, "");
                s.library_scroll = .{};
            },
            .hear, .example => {
                s.stop();
                const item = (if (c == .hear) s.bank.find(c.hear) else s.bank.next(s.events.constSlice()[c.example].key.items())) orelse return;
                if (c == .example) try io.example(item.data) else try io.start(item.data, false, &.{});
                s.mode = .example;
                s.clipped = false;
                s.say("Playing {s}", .{item.name.items()});
            },
            .sample => |id| {
                s.stop();
                const shown = try s.previewSound(id);
                errdefer a.free(shown.data);
                try io.start(shown.data, false, &.{});
                s.output = shown.data;
                s.mode = .example;
                s.clipped = false;
                s.say("Playing {s}", .{shown.name.items()});
            },
            else => {
                const before = state.*;
                const resume_preview = s.mode == .playing and c != .remove;
                s.stop();
                switch (c) {
                    .mute => |t| state.lanes[t].mute = !state.lanes[t].mute,
                    .solo => |t| state.lanes[t].solo = !state.lanes[t].solo,
                    .normalize => state.normalize = !state.normalize,
                    .paste => {
                        const clip = if (s.clipboard) |*value| value else return;
                        var pasted = clip.block;
                        pasted.at = s.cursor;
                        pasted.track = s.track;
                        try project.addBlock(clip.detached, pasted);
                        s.last();
                        clip.block.source = s.block().?.source;
                        clip.detached = null;
                        s.cursor = s.block().?.end();
                        s.follow(s.cursor);
                    },
                    else => {
                        const selected = b orelse return error.PickBlock;
                        switch (c) {
                            .remove => {
                                _ = state.blocks.orderedRemove(s.selected.?);
                                s.selected = null;
                            },
                            .split => {
                                try state.split(s.selected.?, s.cursor);
                                s.last();
                            },
                            .align_start => {
                                selected.at = 0;
                                s.cursor = 0;
                                s.fit();
                            },
                            .reverse => selected.reverse = !selected.reverse,
                            .bypass => selected.style.bypass = !selected.style.bypass,
                            .preset => |preset| {
                                selected.style = preset.effect();
                                s.tidy();
                            },
                            .dry => {
                                selected.style = .{};
                                s.tidy();
                            },
                            .paste_style => {
                                selected.style = s.style orelse return;
                                s.tidy();
                            },
                            .add_effect => |effect| {
                                if (!selected.style.uses(effect)) selected.style.take(effect, &effect.start());
                                selected.style.bypass = false;
                                s.opened = .{ .effect = effect };
                                s.revealing = true;
                            },
                            .drop_effect => |effect| {
                                selected.style.take(effect, &styles.dry);
                                s.kept.remove(effect);
                                if (std.meta.eql(s.opened, Section{ .effect = effect })) s.opened = null;
                            },
                            .bake => {
                                try project.bake(s.selected.?);
                                s.tidy();
                            },
                            .trim_start, .trim_end => {
                                if (s.cursor <= selected.at or s.cursor >= selected.end()) return error.PlaceCursorInsideBlock;
                                if (c == .trim_start) selected.crop(s.cursor, selected.end()) else selected.crop(selected.at, s.cursor);
                            },
                            .untrim => selected.setTrim(project.sources.items[selected.source].len, 0, 0),
                            .level => {
                                const data = project.sources.items[selected.source][selected.first..][0..selected.len];
                                selected.style.gain = std.math.clamp(mix.measure(data).correction(), Style.gain_knob.low, Style.gain_knob.high);
                                selected.style.bypass = false;
                            },
                            .trim => try project.trim(s.selected.?),
                            else => unreachable,
                        }
                    },
                }
                if (s.block()) |now| if (!now.fitsTimeline()) {
                    state.* = before;
                    return error.TakeTooLong;
                };
                project.change(&before);
                if (resume_preview) try s.transport(false, s.auditioning and s.block() != null);
                if (c == .normalize and state.blocks.len > 0) {
                    const reuse = resume_preview and !s.auditioning;
                    const data = if (reuse) s.output else try mix.render(state, project.sources.items, null);
                    defer if (!reuse) a.free(data);
                    const level = mix.measure(data);
                    if (level.peak == 0) return error.EmptyMix;
                    s.say("{s}   /   Active RMS {d:.1} dB   /   Peak {d:.1} dB", .{ if (state.normalize) @as([]const u8, "Normalized") else "Original level", mix.db(level.rms), mix.db(level.peak) });
                    s.warning = level.peak > 1;
                    s.peak = level.peak;
                    s.clipped = s.warning;
                }
            },
        }
    }

    fn cancelDrag(s: *Desk) void {
        const drag = s.drag orelse return;
        s.project.state = s.before;
        if (drag == .block) {
            s.choose(drag.block.index);
            s.cursor = drag.block.origin;
        }
        s.drag = null;
    }
    fn keys(s: *Desk, frame: control.Frame) void {
        const pressed = rl.isKeyPressed;
        const back = frame.menu.cancelEditing();
        const mods = input.Modifiers.sample();
        if (s.modal) |m| {
            if (back) return s.run(.dismiss);
            if ((m == .name or m == .shelve) and s.edit.update(mods.shortcutCtrl())) s.run(.apply_text);
            return;
        }
        if (s.typing) |field| {
            const edit = if (field == .search) &s.query else &s.names;
            const before = edit.text.now.bytes;
            if (back or edit.update(mods.shortcutCtrl())) s.typing = null;
            if (!std.mem.eql(u8, before.constSlice(), edit.value())) {
                if (field == .search) s.actions_scroll = .{} else s.library_scroll = .{};
            }
            return;
        }
        if (s.drag != null) {
            if (back) s.cancelDrag();
            return;
        }
        if (s.menu != null) {
            if (back) s.run(.close_menu);
            return;
        }
        if (s.mode != .idle and (pressed(.space) or back or pressed(.r))) return s.stop();
        if (s.mode == .recording) return;
        if (back) return s.run(if (s.browsing != null) .browse_close else if (s.action != null) .actions else .close);
        if (mods.shortcutCtrl() and pressed(.f)) {
            if (s.action == null) s.run(.search) else if (s.browsing != null) s.run(.library_search);
            return;
        }
        if (s.action == null or s.browsing != null) return;
        if (pressed(.space)) return s.run(.play);
        if (pressed(.home)) return s.run(.rewind);
        if (!mods.ctrl and pressed(.r)) return s.run(.record);
        if (!mods.ctrl and pressed(.s)) return s.run(.split);
        if (!mods.ctrl and pressed(.left_bracket)) return s.run(.trim_start);
        if (!mods.ctrl and pressed(.right_bracket)) return s.run(.trim_end);
        const k = input.Input.sampleKeys(mods);
        if (k.contains(.save)) return s.run(if (mods.shift) .duplicate else .save);
        if (k.contains(.undo)) return s.run(.undo);
        if (k.contains(.redo)) return s.run(.redo);
        if (k.contains(.copy)) return s.run(if (mods.shift) .copy_style else .copy);
        if (k.contains(.paste)) return s.run(if (mods.shift) .paste_style else .paste);
        if (k.contains(.delete)) return s.run(.remove);
        const left = input.typingKey(.left);
        if (left or input.typingKey(.right)) {
            const step: u32 = if (mods.shift) mix.frames_per_ms else 10 * mix.frames_per_ms;
            if (mods.shortcutCtrl()) return s.nudge(left, step, pressed(if (left) .left else .right));
            s.cursor = if (left) s.cursor -| step else @min(mix.limit, s.cursor + step);
            s.follow(s.cursor);
        }
    }
    const Nudge = struct { block: usize, at: u32, revision: u64 };

    fn nudge(s: *Desk, left: bool, step: u32, fresh: bool) void {
        const selected = s.block() orelse return s.problem(error.PickBlock);
        s.stop();
        const before = s.project.state;
        const held = Nudge{ .block = s.selected.?, .at = selected.at, .revision = s.project.revision };
        selected.at = if (left) selected.at -| step else @min(mix.limit - selected.span(), selected.at + step);
        s.cursor = selected.at;
        s.follow(s.cursor);
        if (fresh or !std.meta.eql(s.nudged, held)) {
            s.nudged = null;
            if (selected.at == held.at) return;
            s.project.change(&before);
        }
        s.nudged = .{ .block = held.block, .at = selected.at, .revision = s.project.revision };
    }
    fn drop(s: *Desk) !void {
        const list = rl.loadDroppedFiles();
        defer rl.unloadDroppedFiles(list);
        if (list.count == 0 or s.mode == .recording or s.modal != null or s.drag != null) return;
        s.stop();
        s.menu = null;
        if (list.count == 1 and s.action != null and s.browsing == null) {
            const path = std.mem.span(list.paths[0]);
            try s.insert(try files.readWave(path));
            if (s.project.state.name.items().len == 0) s.project.state.name = try files.titleOf(path);
            return;
        }
        s.importAll(list.paths[0..list.count]);
    }
    fn importAll(s: *Desk, paths: []const [*c]u8) void {
        s.refresh();
        var added: usize = 0;
        var refused: ?anyerror = null;
        const theme = s.openTheme();
        for (paths) |path| {
            if (s.library.import(s.bank.root, std.mem.span(path), theme)) |_| added += 1 else |err| refused = err;
        }
        s.library.arrange();
        if (refused) |err| {
            s.say("Added {d} of {d} sounds. {s}", .{ added, paths.len, if (err == error.DuplicateName) @as([]const u8, "Names already in the library were skipped.") else "Check that the rest are readable WAV files." });
            s.warning = true;
        } else {
            var buf: [32]u8 = undefined;
            s.say("Added {s} to {s}", .{ soundCount(&buf, added), if (theme) |t| t.title() else "the library" });
        }
    }
    pub fn update(s: *Desk, frame: control.Frame, size: rl.Vector2, dt: f32) void {
        s.ttl -= dt;
        s.peak = @max(0, s.peak - dt * 1.85);
        if (s.mode != .idle) {
            const m = io.meter();
            s.head = s.start + m.pos;
            s.peak = @max(m.peak, s.peak);
            s.clipped = m.clipped;
            if (s.mode != .example) s.follow(s.head);
            if (m.done) s.stop();
        }
        if (rl.isFileDropped()) s.drop() catch |err| s.problem(err);
        s.keys(frame);
        if (!s.open) return;
        const view = hud.View.fromPixels(size);
        var pass = Pass{ .view = view, .pointer = view.toView(frame.pointer), .click = frame.menu.mouse_pressed, .menu = frame.menu, .wheel = frame.wheel };
        s.paint(&pass);
        if (frame.menu.mouse_pressed and !pass.captured) s.typing = null;
        if (pass.command) |c| s.run(c);
        if (s.drag != null and !frame.menu.mouse_down) {
            s.project.change(&s.before);
            const replay = s.drag.? == .knob and s.mode == .playing;
            s.drag = null;
            if (replay) s.run(if (s.auditioning and s.block() != null) .audition else .play);
        }
    }
    pub fn draw(s: *Desk, font: rl.Font, pad: bool, hover: *Hover) void {
        const view = hud.View.begin();
        defer rl.endMode2D();
        var pass = Pass{ .view = view, .pointer = view.toView(rl.getMousePosition()), .font = font, .pad = pad, .tips = hover };
        s.paint(&pass);
    }

    fn paint(s: *Desk, p: *Pass) void {
        const l = board.Layout.init(p.view);
        const covered = s.modal != null or s.menu != null;
        p.seek = if (s.menu) |menu| .{ .menu = menu } else null;
        const click = board.cover(l, p, covered);
        const rec = s.mode == .recording;
        if (s.typing) |field| p.typing = .{ .at = field, .edit = if (field == .search) &s.query else &s.names };
        p.blocked = covered or rec;
        if (s.action == null) s.paintActions(p, l) else s.paintWorkbench(p, l, covered);
        if (s.modal == null) {
            const notice = s.ttl > 0;
            var buf: [256]u8 = undefined;
            p.text(if (notice) s.notice[0..s.notice_len] else s.hint(&buf), board.commandRow(l), Size.body, if (notice and s.warning) ui.warn else ui.muted);
        }
        board.uncover(p, covered, click);
        if (s.modal) |m| s.paintDialog(p, l, m) else if (s.menu) |m| s.paintMenu(p, l, m);
    }
    fn hint(s: *Desk, buf: []u8) []const u8 {
        if (s.action == null) return "Pick what happens in the game, then choose how it sounds.";
        if (s.mode == .recording) return "Recording. Use headphones when other layers are playing. Stop keeps the take.";
        if (s.browsing != null) return fmt(buf, "Click a name to hear it. Drop WAV files here to add them to {s}.", .{if (s.openTheme()) |theme| theme.title() else "the library"});
        if (s.project.state.blocks.len == 0) return "Record, choose a library sound or drop a WAV file here.";
        if (s.project.dirty() and s.project.id != 0 and !s.project.belongs(s.key())) return "Save makes a version for this action only. The original stays as it is.";
        if (s.layered() and s.block() == null) return fmt(buf, "Record and Paste put sound on layer {d}.", .{s.track + 1});
        return "Drag a block to move it or drag either end to trim. Scroll to zoom.";
    }
    fn topRow(l: board.Layout) Box {
        return R(l.left.x, l.bounds.y + 14, l.right.x + l.right.width - l.left.x, 36);
    }
    fn paintActions(s: *Desk, p: *Pass, l: board.Layout) void {
        const top = topRow(l);
        p.text("Sounds", R(top.x, top.y, 142, 36), Size.title, ui.pen);
        p.button(R(top.x + top.width - 89, top.y, 89, 36), "Close", .close, false);
        const bar = R(top.x, top.y + 43, top.width, 34);
        searchBox(p, R(bar.x, bar.y, bar.width - 175, bar.height), s.query.value(), "What happens in the game?", .search, .clear);
        p.toggle(R(bar.x + bar.width - 166, bar.y, 166, bar.height), "Silent only", .silent, s.silent);
        s.paintFilters(p, l.left);
        const events = s.events.constSlice();
        const rows = s.actionRows();
        const count = rows.len;
        if (count == 0) p.paragraph(rowAt(l.right, 8, 60), if (s.silent) "Nothing here is silent." else if (std.meta.eql(s.filter, .{ .group = .voices })) "Lines from the open map’s Script appear here." else "Nothing matches.", Size.body, 2);
        s.actions_scroll.begin(p, l.right, f(count) * ActionRow.pitch);
        defer p.unclip();
        for (rows, 0..) |i, k| {
            const row = ActionRow.at(l.right, s.actions_scroll.offset, k);
            if (p.visible(row)) s.paintAction(p, row, &events[i], i);
        }
    }
    fn actionRows(s: *Desk) []const usize {
        const query = s.query.value();
        if (s.last_search) |*cached| {
            if (cached.assignments == s.bank.assignment_serial and cached.silent == s.silent and
                std.meta.eql(cached.filter, s.filter) and std.mem.eql(u8, cached.query.items(), query)) return s.filtered.constSlice();
        }
        s.filtered.clear();
        for (s.events.constSlice(), 0..) |*event, i| if (s.listed(event)) {
            s.filtered.add(i);
        };
        s.last_search = .{
            .query = SearchText.fromSlice(query) catch unreachable,
            .filter = s.filter,
            .silent = s.silent,
            .assignments = s.bank.assignment_serial,
        };
        return s.filtered.constSlice();
    }
    fn listed(s: *const Desk, event: *const actions.Action) bool {
        if (!s.filter.admits(event.group)) return false;
        if (!s.silent and s.query.value().len == 0) return true;
        const variations = s.bank.variations(event.key.items());
        if (s.silent and variations.len != 0) return false;
        var words = std.mem.tokenizeScalar(u8, s.query.value(), ' ');
        next: while (words.next()) |word| {
            const title = if (event.group) |g| actions.groupTitle(g) else elsewhere_title;
            for ([_][]const u8{ event.name.items(), event.about.items(), title }) |value| {
                if (matches(value, word)) continue :next;
            }
            for (variations) |index| if (matches(s.bank.entries.items[index].name.items(), word)) continue :next;
            return false;
        }
        return true;
    }
    const elsewhere_title = "Other maps";
    fn paintFilters(s: *Desk, p: *Pass, box: Box) void {
        var buf: [std.enums.values(bank_mod.Group).len + 2]struct { Filter, []const u8 } = undefined;
        var n: usize = 0;
        buf[n] = .{ .all, "Everything" };
        n += 1;
        for (std.enums.values(bank_mod.Group)) |group| {
            buf[n] = .{ .{ .group = group }, actions.groupTitle(group) };
            n += 1;
        }
        for (s.events.constSlice()) |*event| if (event.group == null) {
            buf[n] = .{ .elsewhere, elsewhere_title };
            n += 1;
            break;
        };
        for (buf[0..n], 0..) |choice, i| {
            const filter, const title = choice;
            p.button(rowAt(box, f(i) * board.row_step, board.row_height), title, .{ .filter = filter }, std.meta.eql(s.filter, filter));
        }
    }
    const ActionRow = struct {
        const pitch = 59;
        const play_width = 92;
        const count_width = 92;

        fn at(view: Box, scroll: f32, i: usize) Box {
            return R(view.x, view.y + f(i) * pitch - scroll, view.width - 16, pitch - 5);
        }
        fn play(row: Box) Box {
            return R(row.x + row.width - play_width - 8, row.y + 9, play_width, 36);
        }
    };
    fn paintAction(s: *Desk, p: *Pass, row: Box, event: *const actions.Action, i: usize) void {
        const play = ActionRow.play(row);
        const variations = s.bank.variations(event.key.items());
        const hover = p.hit(row) and !p.hit(play);
        if (hover and p.click) p.command = .{ .action = i };
        if (p.font != null) {
            rl.drawRectangleRec(row, if (hover) ui.active_row else ui.tile);
            if (variations.len != 0) rl.drawRectangleRec(R(row.x, row.y, 4, row.height), ui.moss_ink);
        }
        const line = R(row.x + 14, row.y + 2, play.x - row.x - 14 - ActionRow.count_width - board.gutter, 26);
        p.text(event.name.items(), line, Size.subject, ui.pen);
        p.text(event.about.items(), R(line.x, row.y + 28, line.width, 23), Size.small, ui.muted);
        var buf: [32]u8 = undefined;
        const count = R(play.x - ActionRow.count_width, row.y, ActionRow.count_width - board.gutter, row.height);
        p.text(if (variations.len == 0) "Silent" else soundCount(&buf, variations.len), count, Size.body, if (variations.len == 0) ui.muted else ui.moss_ink);
        p.button(play, "Play", if (variations.len != 0) .{ .example = i } else null, false);
    }
    fn paintWorkbench(s: *Desk, p: *Pass, l: board.Layout, covered: bool) void {
        const rec = s.mode == .recording;
        const top = topRow(l);
        const right = top.x + top.width;
        const state = &s.project.state;
        const loaded = state.blocks.len > 0;
        p.button(R(top.x, top.y, 104, 36), "< Actions", .actions, false);
        const buttons = R(right - 380, top.y, 380, 36);
        p.text(s.action.?.name.items(), R(top.x + 118, top.y, buttons.x - top.x - 132, 36), Size.title, ui.chosen);
        p.button(cell(buttons, 4, 0), "Undo", if (s.project.undo.items.len != 0) .undo else null, false);
        p.button(cell(buttons, 4, 1), "Redo", if (s.project.redo.items.len != 0) .redo else null, false);
        p.button(cell(buttons, 4, 2), "Save", if (loaded) .save else null, s.dirty());
        p.button(cell(buttons, 4, 3), "Close", .close, false);
        const busy = s.mode != .idle;
        p.button(transportCell(top, 1), if (rec) "Recording" else "Record", if (!busy) .record else null, rec);
        p.button(transportCell(top, 2), "Rewind", if (loaded and !rec) .rewind else null, false);
        p.button(transportCell(top, 3), "Loop", if (loaded and !busy) .loop else null, s.loop);
        p.blocked = covered;
        p.button(transportCell(top, 0), if (busy) "Stop" else "Play", if (busy) .stop else if (loaded) .play else null, busy);
        p.blocked = covered or rec;
        var buf: [256]u8 = undefined;
        const first = transportCell(top, transport_cells);
        const x = first.x + 7;
        const y = first.y;
        const t = if (busy and s.mode != .example) s.head else s.cursor;
        if (loaded or busy) p.text(fmt(&buf, "{d:.3} s", .{f(t) / mix.rate}), R(x, y, 98, 34), Size.subject, if (rec) ui.warn else ui.chosen);
        if (busy or s.clipped or s.peak > 0) {
            const meter = R(x + 108, y + 10, right - x - 186, 14);
            p.help(meter, "Peak level. If the microphone clips, lower its input level and record again. Normalize cannot repair a clipped take.");
            if (p.font != null) {
                rl.drawRectangleRec(meter, ui.soft_fill);
                const level = std.math.clamp(1 + mix.db(s.peak) / 60, 0, 1);
                rl.drawRectangleRec(R(meter.x, meter.y, meter.width * level, meter.height), if (s.clipped) ui.warn else if (s.peak > 0.71) ui.chosen else ui.moss_ink);
                for (1..10) |i| rl.drawRectangleRec(R(meter.x + meter.width * f(i) / 10, meter.y, 1, meter.height), ui.forest);
            }
            p.text(if (s.clipped) "CLIP" else if (s.peak < 0.001) "– dB" else fmt(&buf, "{d:.0} dB", .{mix.db(s.peak)}), R(right - 68, y, 68, 34), Size.body, if (s.clipped) ui.warn else ui.pen);
        }
        s.paintSounds(p, l.left);
        if (s.browsing) |purpose| return s.paintLibrary(p, l.right, purpose);
        const star = 22;
        const more = R(right - 110, l.right.y, 110, 34);
        const name = R(l.right.x, l.right.y + 1, more.x - l.right.x - star - board.gutter, 34);
        p.fieldInput(name, "Sound name", state.name.items(), "New sound", .rename);
        if (s.dirty()) p.text("*", R(name.x + name.width + 6, name.y, star, 34), Size.title, ui.chosen);
        if (loaded) p.button(more, "More", .{ .menu = .sound }, false);
        const body = offset(l.right, 45);
        if (loaded or rec or s.layered()) s.paintSound(p, body) else s.paintEmpty(p, body);
    }
    const transport_cells = 4;
    fn transportCell(top: Box, i: usize) Box {
        const width = 104;
        return R(top.x + f(i) * (width + board.gutter), top.y + 43, width, 34);
    }
    const SoundsPane = struct {
        const about = 70;
        const rows = about + 36;
        const pitch = board.row_step;
        const buttons = 2 * pitch;

        fn view(box: Box) Box {
            return R(box.x, box.y + rows, box.width, box.height - rows - buttons - 8);
        }
        fn button(box: Box, i: usize) Box {
            return rowAt(box, box.height - buttons + f(i) * pitch, board.row_height);
        }
    };
    fn paintSounds(s: *Desk, p: *Pass, box: Box) void {
        p.paragraph(rowAt(box, 0, SoundsPane.about), s.action.?.about.items(), Size.small, 3);
        const fresh = s.link == null and s.project.id == 0;
        const rows = s.roster();
        const count = rows.len + @intFromBool(fresh);
        p.text(switch (s.bank.variations(s.key()).len) {
            0 => "Silent in the game",
            1 => "Plays",
            else => "Shuffled",
        }, rowAt(box, SoundsPane.about, 30), Size.section, ui.pen);
        const view = SoundsPane.view(box);
        s.sounds_scroll.begin(p, view, f(count) * SoundsPane.pitch);
        var y = view.y - s.sounds_scroll.offset;
        for (rows) |*sound| {
            defer y += SoundsPane.pitch;
            const row = R(view.x, y, view.width - 14, 35);
            if (!p.visible(row)) continue;
            const out = R(row.x + row.width - 30, row.y, 30, row.height);
            const play = R(out.x - 54, row.y, 50, row.height);
            const name = R(row.x, row.y, play.x - row.x - 4, row.height);
            var buf: [mix.Name.max + 8]u8 = undefined;
            p.button(name, if (sound.playing) sound.name.items() else fmt(&buf, "Off: {s}", .{sound.name.items()}), .{ .open = sound.id }, s.isOpen(sound.id));
            p.help(name, if (sound.playing) sound.name.items() else "The game does not play this one. Open it and Save to use it.");
            p.button(play, "Play", if (sound.playing) .{ .hear = sound.id } else .{ .sample = sound.id }, false);
            p.button(out, "×", .{ .take_out = sound.id }, false);
        }
        if (fresh) p.button(R(view.x, y, view.width - 14, 35), "New sound", .browse_close, true);
        p.unclip();
        p.button(SoundsPane.button(box, 0), "Add from library", .{ .browse = .add }, s.browsing == .add);
        p.button(SoundsPane.button(box, 1), "New sound", if (!fresh) .fresh else null, false);
    }
    fn paintDialog(s: *Desk, p: *Pass, l: board.Layout, m: Dialog) void {
        if (p.font != null) ui.dim(p.view);
        const problem_text = if (s.ttl > 0 and s.warning) s.notice[0..s.notice_len] else null;
        if (m == .name or m == .shelve) return board.paintEdit(&s.edit, p, l, if (m == .name) "Sound name" else "Name it in the library", problem_text);
        const name = s.project.state.name.items();
        const title: []const u8, const subject: []const u8, const note: []const u8, const verb: []const u8 = switch (m) {
            .remove => |id| .{ "Remove this sound?", s.nameOf(id), "This deletes your version and its edits. You can’t undo this. Library sounds stay in the library.", "Remove" },
            .forget => |id| .{ "Delete from the library?", s.nameOf(id), "Anything in the game that plays this sound keeps playing it. You can’t undo this.", "Delete" },
            .leave => .{ "Save changes?", if (name.len > 0) name else "New sound", "Discarding loses all changes since the last save.", "Save" },
            .name, .shelve => unreachable,
        };
        const panel = l.modal(625, 222);
        p.panel(panel);
        p.text(title, board.modalRow(panel, 16, 36), Size.dialog, ui.pen);
        p.text(subject, board.modalRow(panel, 57, 28), Size.section, ui.chosen);
        p.paragraph(board.modalRow(panel, 93, 60), problem_text orelse note, Size.body, 2);
        const row = board.modalRow(panel, 164, 36);
        p.button(cell(row, 3, 0), "Cancel", .dismiss, false);
        if (m == .leave) p.button(cell(row, 3, 1), "Discard", .discard, false);
        p.button(cell(row, 3, 2), verb, .confirm, m == .leave);
    }
    fn nameOf(s: *const Desk, id: u64) []const u8 {
        if (s.library.find(id)) |item| return item.name.items();
        return (s.bank.find(id) orelse return "").name.items();
    }
    fn paintLibrary(s: *Desk, p: *Pass, box: Box, purpose: Purpose) void {
        var buf: [256]u8 = undefined;
        const name = s.project.state.name.items();
        const open = if (name.len > 0) name else "the new sound";
        const title = switch (purpose) {
            .add => "Add a library sound",
            .swap => fmt(&buf, "Swap {s} for", .{open}),
            .layer => if (s.project.state.blocks.len == 0) "Start from a library sound" else fmt(&buf, "Layer onto {s}", .{open}),
        };
        p.text(title, R(box.x, box.y, box.width - 100, 34), Size.section, ui.pen);
        p.button(R(box.x + box.width - 89, box.y, 89, 34), "Cancel", .browse_close, false);
        searchBox(p, rowAt(box, 48, 34), s.names.value(), "Find a sound", .library_search, .clear_library);
        const view = offset(box, 88);
        s.fillShelf();
        const rows = s.shelf.constSlice();
        s.library_scroll.begin(p, view, f(rows.len) * board.row_step);
        defer p.unclip();
        if (rows.len == 0) p.paragraph(rowAt(view, 6, 90), if (s.names.value().len > 0) "No matching sounds." else "The library is empty. Drop WAV files here to fill it.", Size.body, 3);
        var y = view.y - s.library_scroll.offset;
        for (rows) |*shelved| {
            defer y += board.row_step;
            const line = R(view.x, y, view.width - 14, 35);
            if (!p.visible(line)) continue;
            const item = switch (shelved.what) {
                .place => |place| {
                    s.paintPlace(p, line, place, shelved.count);
                    continue;
                },
                .sound => |i| &s.library.list.items[i],
            };
            const row = inset(line, 2 * indent);
            const drop_it = R(row.x + row.width - 30, row.y, 30, row.height);
            const take = R(drop_it.x - 84, row.y, 80, row.height);
            const play = R(take.x - 64, row.y, 60, row.height);
            const label = R(row.x, row.y, play.x - row.x - 4, row.height);
            const here = purpose != .layer and s.playing(item.id);
            p.button(label, item.name.items(), .{ .sample = item.id }, false);
            p.button(play, "Play", .{ .sample = item.id }, false);
            p.button(take, if (here) "In use" else if (purpose == .layer and s.project.state.blocks.len == 0) "Use" else purpose.verb(), if (here) null else .{ .use = item.id }, false);
            p.button(drop_it, "×", .{ .forget = item.id }, false);
        }
    }
    const Shelved = struct {
        what: union(enum) { place: themes.Place, sound: usize },
        count: usize = 0,
    };
    fn searching(s: *const Desk) bool {
        return s.names.value().len > 0;
    }
    fn openTheme(s: *const Desk) ?themes.Theme {
        if (s.browsing == null or s.searching()) return null;
        const place = s.place orelse return null;
        return if (place == .theme) place.theme else null;
    }
    fn unfolded(s: *const Desk, place: themes.Place) bool {
        if (s.searching()) return true;
        const open = s.place orelse return false;
        return switch (place) {
            .group => |group| open.shelf() == group,
            .theme => std.meta.eql(open, place),
        };
    }
    fn fillShelf(s: *Desk) void {
        const query = s.names.value();
        if (s.last_shelf) |*cached| {
            if (cached.revision == s.library.revision and std.meta.eql(cached.place, s.place) and
                std.mem.eql(u8, cached.query.items(), query)) return;
        }
        s.last_shelf = .{ .query = SearchText.fromSlice(query) catch unreachable, .place = s.place, .revision = s.library.revision };
        s.shelf.clear();
        var group: usize = 0;
        var theme: usize = 0;
        var previous: ?themes.Place = null;
        for (s.library.list.items, 0..) |*item, i| {
            const place = themes.Place.of(item.theme);
            if (!item.shelved() or !found(item, place, query)) continue;
            const shelf = themes.Place{ .group = place.shelf() };
            if (previous == null or previous.?.shelf() != place.shelf()) {
                group = s.shelf.len;
                s.shelf.add(.{ .what = .{ .place = shelf } });
            }
            s.shelf.slice()[group].count += 1;
            const began = previous == null or !std.meta.eql(previous.?, place);
            previous = place;
            if (!s.unfolded(shelf)) continue;
            if (place == .theme) {
                if (began) {
                    theme = s.shelf.len;
                    s.shelf.add(.{ .what = .{ .place = place } });
                }
                s.shelf.slice()[theme].count += 1;
            }
            if (s.unfolded(place)) s.shelf.add(.{ .what = .{ .sound = i } });
        }
    }
    fn found(item: *const files.Item, place: themes.Place, query: []const u8) bool {
        const shelf = themes.Place{ .group = place.shelf() };
        var words = std.mem.tokenizeScalar(u8, query, ' ');
        while (words.next()) |word| {
            for ([_][]const u8{ item.name.items(), place.title(), shelf.title() }) |value| {
                if (matches(value, word)) break;
            } else return false;
        }
        return true;
    }
    fn placeRow(s: *Desk, place: themes.Place) f32 {
        s.fillShelf();
        for (s.shelf.constSlice(), 0..) |*row, i| {
            if (row.what == .place and std.meta.eql(row.what.place, place)) return f(i);
        }
        return 0;
    }
    fn turnTo(s: *Desk, place: themes.Place) void {
        const before = s.placeRow(place);
        s.place = if (!s.unfolded(place)) place else switch (place) {
            .group => null,
            .theme => |theme| .{ .group = theme.group() },
        };
        s.library_scroll.offset += (s.placeRow(place) - before) * board.row_step;
    }
    fn paintPlace(s: *Desk, p: *Pass, line: Box, place: themes.Place, count: usize) void {
        const row = if (place == .theme) inset(line, indent) else line;
        const folds = !s.searching();
        const hover = folds and p.hit(row);
        if (hover) {
            p.help(row, Command.tip(.{ .shelf = place }));
            if (p.click) p.command = .{ .shelf = place };
        }
        if (p.font != null) {
            if (hover) rl.drawRectangleRec(row, ui.active_row);
            if (folds) chevron(row.x + 12, row.y + row.height / 2, s.unfolded(place), if (hover) ui.pen else ui.muted);
        }
        const title = inset(row, indent + 6);
        var buf: [20]u8 = undefined;
        p.text(place.title(), R(title.x, title.y, title.width - 70, title.height), if (place == .group) Size.section else Size.body, ui.pen);
        p.textEnd(fmt(&buf, "{d}", .{count}), R(title.x + title.width - 64, title.y, 56, title.height), Size.small, ui.muted);
    }
    fn slide(s: *Desk, p: *Pass, row: Box, slider: Slider, label: []const u8, shown: []const u8, range: ui.Range, value: f32) ?f32 {
        const held = s.drag != null and s.drag.? == .knob and std.meta.eql(s.drag.?.knob, slider);
        p.help(row, slider.tip());
        const new = p.slider(row, label, shown, range, value, held, false) orelse return null;
        if (!held) {
            s.before = s.project.state;
            s.drag = .{ .knob = slider };
        }
        return new;
    }
    fn slideKnob(s: *Desk, p: *Pass, row: Box, knob: styles.Knob, style: *const Style) ?f32 {
        var buf: [32]u8 = undefined;
        var caption: [48]u8 = undefined;
        const value = style.get(knob.key);
        const label = if (knob.key == .gain) Scope.block.volume() else knob.label;
        const place = s.slide(p, row, .{ .effect = knob.key }, fmt(&caption, "{s}  {s}", .{ label, knob.unit }), amount(&buf, knob, value), .{ .lo = 0, .hi = 1, .step = 1.0 / 4096.0 }, knob.place(value)) orelse return null;
        return knob.at(place);
    }
    fn slideGain(s: *Desk, p: *Pass, row: Box, slider: Slider, gain: *f32) void {
        var buf: [32]u8 = undefined;
        var caption: [48]u8 = undefined;
        if (s.slide(p, row, slider, fmt(&caption, "{s}  dB", .{s.scope.volume()}), fmt(&buf, "{d:.1}", .{gain.*}), .{ .lo = mix.min_gain, .hi = mix.max_gain, .step = 0.5 }, gain.*)) |v| gain.* = v;
    }
    fn paintEmpty(s: *Desk, p: *Pass, box: Box) void {
        const spot = R(box.x + @max(0, box.width - 420) / 2, box.y + 60, @min(420, box.width), 46);
        p.text("How do you want to start?", R(spot.x, spot.y - 44, spot.width, 34), Size.section, ui.pen);
        const choices = [_]struct { []const u8, ?Command }{
            .{ "Choose a library sound", .{ .browse = .layer } },
            .{ "Record the microphone", if (s.mode == .idle) .record else null },
            .{ "Paste the copied block", .paste },
        };
        const count = choices.len - @intFromBool(s.clipboard == null);
        for (choices[0..count], 0..) |choice, i| p.button(ui.stack(spot, 54, i), choice[0], choice[1], false);
        const note = ui.stack(spot, 54, count);
        p.text("Or drop a WAV file here.", R(note.x, note.y, note.width, 30), Size.body, ui.muted);
    }
    const Lanes = struct {
        const ruler = 26;
        const name = 80;
        const flag = 34;
        const gap = 4;
        const side = name + 2 * (gap + flag) + 6;
        const drop_height = 30;
        box: Box,
        count: usize,
        named: bool,
        pitch: f32,

        fn init(box: Box, count: usize, named: bool) Lanes {
            return .{ .box = box, .count = count, .named = named, .pitch = std.math.clamp(@floor(150 / f(count)), 30, 92) };
        }
        fn wave(l: Lanes) Box {
            const left: f32 = if (l.named) side else 0;
            return R(l.box.x + left, l.box.y, l.box.width - left, ruler + l.pitch * f(l.count));
        }
        fn row(l: Lanes, i: usize) Box {
            const view = l.wave();
            return R(view.x, view.y + ruler + l.pitch * f(i), view.width, (if (i < l.count) l.pitch else drop_height) - gap);
        }
        fn spare(l: Lanes) bool {
            return l.count < mix.tracks;
        }
        fn at(l: Lanes, y: f32) u8 {
            return @intFromFloat(std.math.clamp(@floor((y - l.box.y - ruler) / l.pitch), 0, f(if (l.spare()) l.count else l.count - 1)));
        }
        fn height(l: Lanes) f32 {
            return l.wave().height + if (l.spare()) @as(f32, drop_height) else 0;
        }
    };
    fn laneCount(s: *const Desk) usize {
        if (s.drag) |drag| if (drag == .block) return drag.block.lanes;
        var count: usize = @as(usize, s.track) + 1;
        for (s.project.state.blocks.constSlice()) |b| count = @max(count, @as(usize, b.track) + 1);
        for (s.project.state.lanes, 1..) |lane, n| if (!std.meta.eql(lane, mix.Track{})) {
            count = @max(count, n);
        };
        return count;
    }
    fn layered(s: *const Desk) bool {
        return s.laneCount() > 1 or s.scope == .layer or !std.meta.eql(s.project.state.lanes[0], mix.Track{});
    }
    fn paintSound(s: *Desk, p: *Pass, box: Box) void {
        const lanes = Lanes.init(box, s.laneCount(), s.layered());
        s.timeline(p, lanes);
        s.paintInspector(p, offset(box, lanes.height() + 8));
    }
    fn paintView(s: *Desk, p: *Pass, row: Box) void {
        const scaling = R(row.x + row.width - 142, row.y, 142, row.height);
        p.button(cell(scaling, 3, 0), "-", .zoom_out, false);
        p.button(cell(scaling, 3, 1), "Fit", .fit, false);
        p.button(cell(scaling, 3, 2), "+", .zoom_in, false);
        if (s.project.state.blocks.len < 2) return;
        const step = R(scaling.x - 2 * board.gutter - 76, row.y, 76, row.height);
        p.button(cell(step, 2, 0), "<", .previous, false);
        p.button(cell(step, 2, 1), ">", .next, false);
    }
    fn paintTools(s: *Desk, p: *Pass, row: Box, b: *const mix.Block) void {
        var left = row.x;
        for ([_]Command{ .split, .reverse, .remove }, [_]f32{ 54, 72, 72 }) |op, width| {
            p.button(R(left, row.y, width, row.height), ui.tagTitle(std.meta.activeTag(op)), op, op == .reverse and b.reverse);
            left += width + board.gutter;
        }
        p.button(R(left, row.y, 96, row.height), "More", .{ .menu = .block }, false);
        left += 96 + board.gutter;
        const hear = R(row.x + row.width - 92, row.y, 92, row.height);
        const bypass = R(hear.x - board.gutter - 66, row.y, 66, row.height);
        const width = @min(140, bypass.x - board.gutter - left);
        const choose_preset = R(bypass.x - board.gutter - width, row.y, width, row.height);
        p.button(choose_preset, if (Preset.of(&b.style)) |preset| ui.tagTitle(preset) else "Presets", .{ .menu = .presets }, false);
        p.button(bypass, "Bypass", .bypass, b.style.bypass);
        p.button(hear, "Play block", .audition, s.mode == .playing and s.auditioning);
        left += board.gutter;
        const spare = choose_preset.x - 2 * board.gutter - left;
        var buf: [64]u8 = undefined;
        if (spare > 112) p.text(fmt(&buf, "{d:.2} – {d:.2} s", .{ f(b.at) / mix.rate, f(b.end()) / mix.rate }), R(left, row.y, spare, row.height), Size.body, ui.muted);
    }
    const Inspector = struct {
        const strip = 26;
        const edge = 3;

        fn banner(box: Box) Box {
            return rowAt(box, board.row_height, strip);
        }
        fn body(box: Box) Box {
            const view = offset(box, board.row_height + strip + board.row_gap);
            return R(view.x + edge + board.gutter, view.y, view.width - edge - board.gutter, view.height);
        }
        fn sections(box: Box) Box {
            return offset(body(box), board.row_step);
        }
    };
    fn targetLine(s: *Desk, buf: []u8) []const u8 {
        const blocks = s.project.state.blocks.constSlice();
        const layer_number = s.track + 1;
        switch (s.scope) {
            .block => {
                if (s.block() == null) return "No block selected";
                if (blocks.len == 1) return "Editing this block";
                if (!s.layered()) return fmt(buf, "Editing block {d} of {d} only", .{ s.selected.? + 1, blocks.len });
                return fmt(buf, "Editing block {d} of {d} only, on layer {d}", .{ s.selected.? + 1, blocks.len, layer_number });
            },
            .layer => {
                var count: usize = 0;
                for (0..blocks.len) |i| count += @intFromBool(s.changes(i));
                return switch (count) {
                    0 => fmt(buf, "Editing layer {d}, which is empty", .{layer_number}),
                    1 => fmt(buf, "Editing layer {d} and the block on it", .{layer_number}),
                    else => fmt(buf, "Editing layer {d} and all {d} blocks on it", .{ layer_number, count }),
                };
            },
            .sound => return if (s.layered()) "Editing the whole sound, every layer" else "Editing the whole sound",
        }
    }
    fn elsewhere(s: *Desk, buf: []u8) []const u8 {
        const state = &s.project.state;
        if (s.scope == .sound or (s.scope == .block and s.block() == null)) return "";
        const lane = state.lanes[s.track];
        if (!state.audible(s.track)) return if (lane.mute) "This layer is muted" else "Another layer is on solo";
        var n: usize = 0;
        if (s.scope == .block and lane.gain != 0) n += fmt(buf, "Layer {s}{d:.1} dB", .{ plus(lane.gain), lane.gain }).len;
        const gap = if (n == 0) "" else "   ";
        if (state.gain != 0) {
            n += fmt(buf[n..], "{s}Whole sound {s}{d:.1} dB", .{ gap, plus(state.gain), state.gain }).len;
        } else if (state.normalize) n += fmt(buf[n..], "{s}Whole sound normalized", .{gap}).len;
        return buf[0..n];
    }
    fn paintBanner(s: *Desk, p: *Pass, box: Box) void {
        const strip = Inspector.banner(box);
        if (p.font != null) {
            rl.drawRectangleRec(strip, s.scope.ink());
            rl.drawRectangleRec(R(box.x, strip.y, Inspector.edge, box.height - board.row_height), s.scope.ink());
        }
        var buf: [96]u8 = undefined;
        const other = s.elsewhere(&buf);
        const inner = R(strip.x + 9, strip.y, strip.width - 18, strip.height);
        const split: f32 = if (other.len == 0) 1 else 0.56;
        var name: [96]u8 = undefined;
        p.text(s.targetLine(&name), R(inner.x, inner.y, inner.width * split - board.gutter, inner.height), Size.small, ui.forest);
        if (other.len == 0) return;
        const rest = R(inner.x + inner.width * split, inner.y, inner.width * (1 - split), inner.height);
        p.textEnd(other, rest, Size.small, ui.forest);
        p.help(rest, "This also shapes what you hear. Use the tabs above to change it.");
    }
    fn paintPaste(s: *const Desk, p: *Pass, row: Box) void {
        if (s.clipboard != null) p.button(R(row.x, row.y, 170, row.height), "Paste block", .paste, false);
    }
    fn paintInspector(s: *Desk, p: *Pass, box: Box) void {
        var buf: [32]u8 = undefined;
        var x = box.x;
        for (std.enums.values(Scope)) |choice| {
            if (choice == .layer and !s.layered()) continue;
            const title, const width: f32 = switch (choice) {
                .block => .{ "Block", 72 },
                .layer => .{ fmt(&buf, "Layer {d}", .{s.track + 1}), 86 },
                .sound => .{ "Whole sound", 124 },
            };
            const tab = R(x, box.y, width, board.row_height);
            p.accentButton(tab, title, .{ .scope = choice }, s.scope == choice, choice.ink());
            if (p.font != null and s.scope != choice) rl.drawRectangleRec(R(tab.x, tab.y, tab.width, Inspector.edge), choice.ink());
            x += width + board.gutter;
        }
        s.paintView(p, rowAt(box, 0, board.row_height));
        s.paintBanner(p, box);
        const view = Inspector.body(box);
        switch (s.scope) {
            .block => if (s.block()) |b| {
                s.paintTools(p, rowAt(view, 0, board.row_height), b);
                s.paintBlock(p, Inspector.sections(box), b);
            } else {
                p.paragraph(rowAt(view, 6, 30), "Click a block above to shape it.", Size.body, 1);
                s.paintPaste(p, rowAt(view, board.row_step, board.row_height));
            },
            .layer => {
                const lane = &s.project.state.lanes[s.track];
                s.slideGain(p, rowAt(view, 0, board.row_height), .{ .track = s.track }, &lane.gain);
                const row = rowAt(view, board.row_step, board.row_height);
                p.toggle(cell(row, 2, 0), fmt(&buf, "Mute layer {d}", .{s.track + 1}), .{ .mute = s.track }, lane.mute);
                p.toggle(cell(row, 2, 1), fmt(&buf, "Solo layer {d}", .{s.track + 1}), .{ .solo = s.track }, lane.solo);
                s.paintPaste(p, rowAt(view, 2 * board.row_step, board.row_height));
            },
            .sound => {
                const state = &s.project.state;
                s.slideGain(p, rowAt(view, 0, board.row_height), .master, &state.gain);
                p.toggle(cell(rowAt(view, board.row_step, board.row_height), 2, 0), "Normalize", .normalize, state.normalize);
                p.text(fmt(&buf, "Lasts {d:.2} s", .{f(state.duration()) / mix.rate}), rowAt(view, 2 * board.row_step, board.row_height), Size.body, ui.muted);
            },
        }
    }
    const section_pitch = 36;
    const indent = 26;
    fn inlineKnob(effect: Effect) ?styles.Knob {
        const knob = styles.knobOf(effect.fields()[0]);
        return if (std.mem.eql(u8, knob.label, ui.tagTitle(effect))) knob else null;
    }
    fn hidden(section: Section) usize {
        return switch (section) {
            .trim => 3,
            .effect => |effect| effect.fields().len - @intFromBool(inlineKnob(effect) != null),
        };
    }
    fn sectionHeight(s: *const Desk, section: Section) f32 {
        return section_pitch * f(1 + if (std.meta.eql(s.opened, section)) hidden(section) else 0);
    }
    const Sections = struct {
        desk: *const Desk,
        style: *const Style,
        i: usize = 0,

        fn next(it: *Sections) ?Section {
            const effects = comptime std.enums.values(Effect);
            defer it.i += 1;
            if (it.i == 1) return .trim;
            while (it.i - @intFromBool(it.i > 1) < effects.len) : (it.i += 1) {
                const effect = effects[it.i - @intFromBool(it.i > 1)];
                const section = Section{ .effect = effect };
                if (effect.stays() or it.style.uses(effect) or it.desk.kept.contains(effect) or std.meta.eql(it.desk.opened, section)) return section;
            }
            return null;
        }
    };
    fn paintBlock(s: *Desk, p: *Pass, view: Box, b: *mix.Block) void {
        for (std.enums.values(Effect)) |effect| if (b.style.uses(effect)) s.kept.insert(effect);
        var height: f32 = 0;
        var tally = Sections{ .desk = s, .style = &b.style };
        while (tally.next()) |section| {
            const size = s.sectionHeight(section);
            if (s.revealing and std.meta.eql(s.opened, section)) s.detail.offset = board.reveal(view, R(view.x, view.y + height, view.width, size), s.detail.offset);
            height += size;
        }
        s.revealing = false;
        s.detail.begin(p, view, height + section_pitch);
        defer p.unclip();
        var y = view.y - s.detail.offset;
        const shown = b.style;
        var sections = Sections{ .desk = s, .style = &shown };
        while (sections.next()) |section| {
            const row = R(view.x, y, view.width - 16, section_pitch - 2);
            s.paintSection(p, row, section, b);
            y += s.sectionHeight(section);
        }
        p.button(R(view.x, y, 170, section_pitch - 2), "Add effect", .{ .menu = .effects }, false);
    }
    fn paintSection(s: *Desk, p: *Pass, row: Box, section: Section, b: *mix.Block) void {
        const open = std.meta.eql(s.opened, section);
        const effect: ?Effect = if (section == .effect) section.effect else null;
        const removable = effect != null and !effect.?.stays();
        const main = R(row.x + indent, row.y, row.width - indent - 42, row.height);
        const track = Pass.sliderTrack(main);
        const title = R(row.x, row.y, track.x - row.x - board.gutter, row.height);
        const knob = if (effect) |e| inlineKnob(e) else null;
        const folds = hidden(section) > 0;
        const toggle = if (knob == null) R(row.x, row.y, main.x + main.width - row.x, row.height) else title;
        const hover = folds and p.hit(toggle);
        if (hover and p.click) p.command = .{ .expand = section };
        if (p.font != null and p.visible(row)) {
            if (hover) rl.drawRectangleRec(row, ui.active_row);
            if (folds) chevron(row.x + 12, row.y + row.height / 2, open, if (hover) ui.pen else ui.muted);
        }
        if (knob) |control_knob| s.turn(p, main, control_knob, b) else {
            var buf: [160]u8 = undefined;
            p.text(if (effect) |e| ui.tagTitle(e) else "Trim", R(title.x + indent + 6, title.y, title.width - indent - 6, title.height), Size.body, ui.pen);
            if (!open) p.text(s.summary(&buf, section, b), R(track.x, row.y, main.x + main.width - track.x, row.height), Size.small, ui.muted);
        }
        p.help(toggle, if (effect) |e| e.purpose() else "Cut the beginning or end. The recording stays whole.");
        if (removable) p.button(R(row.x + row.width - 34, row.y, 34, row.height), "×", .{ .drop_effect = effect.? }, false);
        if (!open) return;
        const rows = R(main.x, row.y + section_pitch, main.width, row.height);
        if (p.font != null) rl.drawRectangleRec(R(row.x + 11, rows.y, 2, section_pitch * f(hidden(section)) - 4), ui.rule);
        if (effect) |e| {
            for (e.fields()[@intFromBool(knob != null)..], 0..) |field, i| s.turn(p, ui.stack(rows, section_pitch, i), styles.knobOf(field), b);
        } else s.paintTrim(p, rows, b);
    }
    fn turn(s: *Desk, p: *Pass, row: Box, knob: styles.Knob, b: *mix.Block) void {
        const value = s.slideKnob(p, row, knob, &b.style) orelse return;
        var next = b.*;
        next.style.set(knob.key, value);
        next.style.bypass = false;
        if (next.fitsTimeline()) b.* = next;
    }
    fn summary(s: *const Desk, buf: []u8, section: Section, b: *const mix.Block) []const u8 {
        const effect = switch (section) {
            .trim => return fmt(buf, "{d:.2} of {d:.2} s", .{ f(b.len) / mix.rate, f(s.project.sources.items[b.source].len) / mix.rate }),
            .effect => |e| e,
        };
        var n: usize = 0;
        for (effect.fields()) |field| {
            const knob = styles.knobOf(field);
            var value: [32]u8 = undefined;
            n += fmt(buf[n..], "{s}{s} {s} {s}", .{ if (n == 0) "" else ",  ", knob.label, amount(&value, knob, b.style.get(field)), knob.unit }).len;
        }
        return buf[0..n];
    }
    fn paintTrim(s: *Desk, p: *Pass, rows: Box, b: *mix.Block) void {
        const length = s.project.sources.items[b.source].len;
        const ends = b.trims(length);
        for ([_]Slider{ .head, .rest }, [_][]const u8{ "From start  ms", "From end  ms" }, ends, 0..) |slider, label, lost, i| {
            var buf: [32]u8 = undefined;
            const most: u32 = @intCast(length - ends[1 - i] - 1);
            const value = f(lost) / mix.frames_per_ms;
            const range = ui.Range{ .lo = 0, .hi = f(length) / mix.frames_per_ms, .step = 1 };
            if (s.slide(p, ui.stack(rows, section_pitch, i), slider, label, fmt(&buf, "{d:.0}", .{value}), range, value)) |ms| {
                const moved = @min(most, mix.frames(ms * mix.frames_per_ms));
                const old = &s.before.blocks.constSlice()[s.selected.?];
                var next = old.*;
                next.setTrim(length, if (i == 0) moved else ends[0], if (i == 0) ends[1] else moved);
                if (next.fitsTimeline()) b.* = next;
            }
        }
        const row = ui.stack(rows, section_pitch, 2);
        const inside = s.cursor > b.at and s.cursor < b.end();
        p.button(cell(row, 4, 0), "Trim quiet", .trim, false);
        p.button(cell(row, 4, 1), "Start here", if (inside) .trim_start else null, false);
        p.button(cell(row, 4, 2), "End here", if (inside) .trim_end else null, false);
        p.button(cell(row, 4, 3), "Undo trim", if (b.len < length) .untrim else null, false);
    }
    const MenuItem = struct { []const u8, ?Command };
    fn paintMenu(s: *Desk, p: *Pass, l: board.Layout, menu: Menu) void {
        const loaded = s.project.state.blocks.len > 0;
        const picked = s.block() != null;
        switch (menu) {
            .sound => paintItems(p, l, &.{
                .{ "Swap for a library sound", if (s.canSwap()) .{ .browse = .swap } else null },
                .{ "Duplicate sound", if (loaded) .duplicate else null },
                .{ "Copy to library", if (loaded) .shelve else null },
                .{ "Export WAV", if (loaded) .export_wave else null },
            }),
            .block => paintItems(p, l, &.{
                .{ "Copy block", if (picked) .copy else null },
                .{ "Paste block", if (s.clipboard != null) .paste else null },
                .{ "Copy style", if (picked) .copy_style else null },
                .{ "Paste style", if (picked and s.style != null) .paste_style else null },
                .{ "Match level", if (picked) .level else null },
                .{ "Move to start", if (picked) .align_start else null },
                .{ "Bake effects", if (picked) .bake else null },
            }),
            .layer => paintItems(p, l, &.{
                .{ "From the library", .{ .browse = .layer } },
                .{ "Record over this", .overdub },
            }),
            .presets => s.paintPicker(p, l, Preset, presets.Group, .preset),
            .effects => s.paintPicker(p, l, Effect, styles.Group, .add_effect),
        }
    }
    fn menuPanel(p: *Pass, l: board.Layout, width: f32, height: f32) Box {
        const anchor = p.anchor orelse l.right;
        const left = l.bounds.x + board.gutter;
        const top = l.bounds.y + board.gutter;
        const bottom = l.bounds.y + l.bounds.height - board.gutter;
        const panel = R(
            std.math.clamp(anchor.x, left, l.bounds.x + l.bounds.width - board.gutter - width),
            std.math.clamp(ui.popupTop(anchor, height, 6, 6, bottom), top, bottom - height),
            width,
            height,
        );
        if (p.click and !p.hit(panel)) p.command = .close_menu;
        p.panel(panel);
        return panel;
    }
    const menu_pad = 14;
    fn paintItems(p: *Pass, l: board.Layout, items: []const MenuItem) void {
        const panel = menuPanel(p, l, 262, f(items.len) * board.row_step - board.row_gap + 2 * menu_pad);
        const first = R(panel.x + menu_pad, panel.y + menu_pad, panel.width - 2 * menu_pad, board.row_height);
        for (items, 0..) |item, i| p.button(ui.stack(first, board.row_step, i), item[0], item[1], false);
    }
    fn paintPicker(s: *Desk, p: *Pass, l: board.Layout, comptime Choice: type, comptime Group: type, comptime tag: std.meta.Tag(Command)) void {
        const b = s.block() orelse return;
        const groups = comptime std.enums.values(Group);
        const most = comptime blk: {
            var counts = std.EnumArray(Group, usize).initFill(0);
            for (std.enums.values(Choice)) |choice| if (@as(?Group, choice.group())) |group| {
                counts.getPtr(group).* += 1;
            };
            break :blk std.mem.max(usize, &counts.values);
        };
        const titled = Choice == Preset;
        const head: f32 = if (titled) board.row_step else 0;
        const caption = 28;
        const panel = menuPanel(p, l, @min(l.bounds.width - 2 * board.gutter, groups.len * 150 + 2 * menu_pad), 2 * menu_pad + head + caption + most * board.row_step - board.row_gap);
        const top = R(panel.x + menu_pad, panel.y + menu_pad, panel.width - 2 * menu_pad, board.row_height);
        if (titled) p.button(R(top.x, top.y, 130, top.height), "No effects", .dry, false);
        for (groups, 0..) |group, column| {
            const spot = cell(R(top.x, top.y + head, top.width, caption - 4), groups.len, column);
            p.text(ui.tagTitle(group), spot, Size.small, ui.moss_ink);
            var first = spot;
            first.y += caption;
            first.height = board.row_height;
            var i: usize = 0;
            for (std.enums.values(Choice)) |choice| {
                if (@as(?Group, choice.group()) != group) continue;
                defer i += 1;
                const on = if (titled) std.meta.eql(b.style, choice.effect()) else b.style.uses(choice);
                p.button(ui.stack(first, board.row_step, i), ui.tagTitle(choice), @unionInit(Command, @tagName(tag), choice), on);
            }
        }
    }

    fn timeline(s: *Desk, p: *Pass, lanes: Lanes) void {
        const box = lanes.box;
        const wave = lanes.wave();
        const top = wave.y + Lanes.ruler;
        const mouse = p.pointer;
        const ratio = std.math.clamp((mouse.x - wave.x) / wave.width, 0, 1);
        if (p.hit(wave) and p.wheel != 0 and s.drag == null) {
            if (control.shiftDown()) s.origin = @min(mix.limit - s.span, mix.frames(f(s.origin) - p.wheel * f(s.span) * 0.17)) else s.zoom(if (p.wheel > 0) 0.7 else 1.43, ratio);
        }
        const at = s.origin + mix.frames(ratio * f(s.span));
        const lane = lanes.at(mouse.y);
        const blocks = s.project.state.blocks.slice();
        const moving = s.drag != null and s.drag.? == .block;
        var buf: [48]u8 = undefined;
        if (lanes.named) for (s.project.state.lanes[0..lanes.count], 0..) |track, i| {
            const row = lanes.row(i);
            const id: u8 = @intCast(i);
            const mute = R(box.x + Lanes.name + Lanes.gap, row.y, Lanes.flag, row.height);
            p.accentButton(R(box.x, row.y, Lanes.name, row.height), fmt(&buf, "Layer {d}", .{i + 1}), .{ .track = id }, s.scope == .layer and i == s.track, Scope.layer.ink());
            p.button(mute, "M", .{ .mute = id }, track.mute);
            p.button(R(mute.x + Lanes.flag + Lanes.gap, row.y, Lanes.flag, row.height), "S", .{ .solo = id }, track.solo);
        };
        if (!moving and (lanes.spare() or s.emptyTrack() != null)) {
            const y = if (lanes.spare()) lanes.row(lanes.count).y else box.y;
            p.button(R(box.x, y, 150, Lanes.drop_height - Lanes.gap), "Add layer", .{ .menu = .layer }, false);
        }
        if (p.font != null) for (0..lanes.count + @intFromBool(moving and lanes.spare())) |i| rl.drawRectangleRec(lanes.row(i), if (s.track == i) ui.row_fill else ui.forest);
        p.clip(if (moving) R(wave.x, wave.y, wave.width, lanes.height()) else wave);
        defer p.unclip();
        p.help(R(wave.x, wave.y, wave.width, Lanes.ruler), "Drag along the ruler to set where playback, recording and paste begin.");
        const scale = wave.width / f(s.span);
        if (p.font != null) {
            for (0..6) |i| {
                const x = wave.x + wave.width * f(i) / 6;
                p.text(fmt(&buf, "{d:.2}", .{(f(s.origin) + f(s.span) * f(i) / 6) / mix.rate}), R(x + 3, wave.y, wave.width / 6 - 5, 24), Size.caption, ui.muted);
                rl.drawRectangleRec(R(x, top, 1, wave.height - Lanes.ruler), ui.tile);
            }
        }
        var hit: ?usize = null;
        for (blocks, 0..) |block_value, i| {
            if (block_value.end() < s.origin or block_value.at > s.origin + s.span) continue;
            const row = lanes.row(block_value.track);
            const rect = R(wave.x + (f(block_value.at) - f(s.origin)) * scale, row.y, @max(3, f(block_value.span()) * scale), row.height);
            if (p.hit(rect)) hit = i;
            if (p.font != null) {
                const active = s.changes(i);
                const audible = s.project.state.audible(block_value.track);
                rl.drawRectangleRec(rect, if (!audible) ui.rule else if (active) s.scope.ink() else ui.moss_ink);
                if (active and !audible) rl.drawRectangleLinesEx(rect, 2, s.scope.ink());
                s.waves[i].draw(rect, wave, block_value, s.project.sources.items[block_value.source]);
                drawFades(rect, &block_value.style.heard(), scale);
                if (active and s.scope == .block and rect.width > 17) {
                    for ([_]f32{ rect.x + 3, rect.x + rect.width - 6 }) |x| rl.drawRectangleRec(R(x, rect.y + 4, 3, rect.height - 8), ui.forest);
                }
            }
        }
        const rec = s.mode == .recording;
        if (p.font != null and rec and s.head > s.start) {
            const row = lanes.row(s.track);
            const rect = R(wave.x + (f(s.start) - f(s.origin)) * scale, row.y, @max(1, f(s.head - s.start) * scale), row.height);
            rl.drawRectangleRec(rect, ui.warn);
            var live = Waveform{};
            live.draw(rect, wave, .{ .at = 0, .len = s.head - s.start, .track = 0, .source = 0 }, s.recording);
        }
        if (p.click and p.hit(wave)) {
            s.stop();
            s.before = s.project.state;
            s.cursor = at;
            if (hit) |i| {
                s.choose(i);
                const b = blocks[i];
                const edge = @min(8, f(b.span()) * scale * 0.25);
                s.drag = .{ .block = .{ .index = i, .origin = at, .lanes = lanes.count, .kind = if (f(at -| b.at) * scale < edge) .left else if (f(b.end() -| at) * scale < edge) .right else .move } };
            } else {
                if (mouse.y >= top) s.chooseTrack(lane);
                s.drag = .seek;
            }
        }
        if (p.menu != null and !p.blocked) if (s.drag) |drag| switch (drag) {
            .seek => s.cursor = at,
            .block => |grab| {
                const old = s.before.blocks.constSlice()[grab.index];
                const b = &blocks[grab.index];
                b.* = old;
                const delta = @as(i64, at) - grab.origin;
                const length = s.project.sources.items[old.source].len;
                switch (grab.kind) {
                    .move => {
                        b.at = @intCast(std.math.clamp(old.at + delta, 0, mix.limit - old.span()));
                        b.track = lane;
                        s.track = lane;
                        s.cursor = at;
                    },
                    .left => {
                        const start: i64 = std.math.clamp(old.at + delta, 0, old.end() - 1);
                        b.dragEdge(length, true, @intCast(old.end() - start));
                        s.cursor = b.at;
                    },
                    .right => {
                        const finish: i64 = std.math.clamp(old.end() + delta, old.at + 1, mix.limit);
                        b.dragEdge(length, false, @intCast(finish - old.at));
                        s.cursor = b.end();
                    },
                }
            },
            .knob => {},
        };
        if (p.font != null) {
            const point = if (rec or s.mode == .playing) s.head else s.cursor;
            const x = wave.x + (f(point) - f(s.origin)) * scale;
            rl.drawRectangleRec(R(x - 1, wave.y, 2, wave.height), if (rec) ui.warn else ui.pen);
            rl.drawRectangleRec(R(x - 4, wave.y, 8, 6), ui.chosen);
        }
    }
    fn drawFades(rect: Box, style: *const Style, scale: f32) void {
        const bottom = rect.y + rect.height;
        const in = @min(rect.width, style.fade_in * mix.frames_per_ms * scale);
        const out = @min(rect.width, style.fade_out * mix.frames_per_ms * scale);
        if (in > 6) rl.drawLineEx(.init(rect.x, bottom), .init(rect.x + in, rect.y), 2, ui.forest);
        if (out > 6) rl.drawLineEx(.init(rect.x + rect.width - out, rect.y), .init(rect.x + rect.width, bottom), 2, ui.forest);
    }
};

fn offset(box: Box, dy: f32) Box {
    return R(box.x, box.y + dy, box.width, box.height - dy);
}
fn inset(box: Box, dx: f32) Box {
    return R(box.x + dx, box.y, box.width - dx, box.height);
}
fn rowAt(box: Box, y: f32, h: f32) Box {
    return R(box.x, box.y + y, box.width, h);
}
fn amount(buf: []u8, knob: styles.Knob, value: f32) []const u8 {
    return if (knob.step >= 1) fmt(buf, "{d:.0}", .{value}) else fmt(buf, "{d:.1}", .{value});
}
fn soundCount(buf: []u8, count: usize) []const u8 {
    return if (count == 1) "1 sound" else fmt(buf, "{d} sounds", .{count});
}
fn plus(value: f32) []const u8 {
    return if (value > 0) "+" else "";
}
fn chevron(x: f32, y: f32, open: bool, ink: rl.Color) void {
    const points: [3]rl.Vector2 = if (open) .{ .init(x - 5, y - 3), .init(x, y + 3), .init(x + 5, y - 3) } else .{ .init(x - 3, y - 5), .init(x + 3, y), .init(x - 3, y + 5) };
    for (points[0..2], points[1..]) |a_point, b_point| rl.drawLineEx(a_point, b_point, 3, ink);
}
fn fmt(buf: []u8, comptime pattern: []const u8, args: anytype) []const u8 {
    return std.fmt.bufPrint(buf, pattern, args) catch "";
}
fn searchBox(p: *Pass, box: Box, query: []const u8, prompt: []const u8, op: Command, clear: Command) void {
    p.fieldInput(R(box.x, box.y, box.width - 41, box.height), "Search", query, prompt, op);
    p.button(R(box.x + box.width - 35, box.y, 35, box.height), "×", if (query.len > 0) clear else null, false);
}
fn matches(value: []const u8, query: []const u8) bool {
    var words = std.mem.tokenizeScalar(u8, query, ' ');
    while (words.next()) |word| if (std.ascii.indexOfIgnoreCase(value, word) == null) return false;
    return true;
}
const Waveform = struct {
    const Key = struct { source: u16, first: u32, len: u32, reverse: bool, x: f32, width: f32, left: f32, right: f32, slide: f64 };
    key: ?Key = null,
    peaks: std.BoundedArray(f32, board.max_width) = .{},

    fn update(w: *Waveform, rect: Box, wave: Box, b: mix.Block, data: mix.Samples) void {
        const warp = Warp.init(&b.style.heard());
        const key = Key{
            .source = b.source,
            .first = b.first,
            .len = b.len,
            .reverse = b.reverse,
            .x = rect.x,
            .width = rect.width,
            .left = @max(wave.x, rect.x),
            .right = @min(wave.x + wave.width, rect.x + rect.width),
            .slide = warp.slide,
        };
        if (w.key) |old| if (std.meta.eql(old, key)) return;
        w.key = key;
        w.peaks.len = 0;
        var x = key.left;
        const length = f(b.len);
        while (x < key.right) : (x += 1) {
            const place = (x - rect.x) / rect.width;
            const start = @min(b.len - 1, mix.frames(@floatCast(warp.source(place) * length)));
            const end = @min(b.len, @max(start + 1, mix.frames(@floatCast(warp.source(@min(1, place + 1 / rect.width)) * length))));
            var peak: f32 = 0;
            var i = start;
            while (i < end) : (i += @max(1, (end - start) / 96)) peak = @max(peak, @abs(b.sample(data, i)));
            w.peaks.appendAssumeCapacity(@sqrt(peak));
        }
    }

    fn draw(w: *Waveform, rect: Box, wave: Box, b: mix.Block, data: mix.Samples) void {
        w.update(rect, wave, b, data);
        var x = w.key.?.left;
        for (w.peaks.constSlice()) |peak| {
            const h = @max(1, peak * (rect.height - 6));
            rl.drawRectangleRec(R(x, rect.y + (rect.height - h) / 2, 1, h), ui.forest);
            x += 1;
        }
    }
};

test "waveform samples follow source edits, visible columns and project changes" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const w = &s.waves[0];
    const data = [_]f32{ 0, 0.25, 1, 0.0625, 0 };
    var b = mix.Block{ .at = 0, .len = 4, .track = 0, .source = 0 };
    const rect = R(1, 0, 4, 10);
    w.update(rect, rect, b, &data);
    try std.testing.expectEqualSlices(f32, &.{ 0, 0.5, 1, 0.25 }, w.peaks.constSlice());
    b.reverse = true;
    w.update(rect, rect, b, &data);
    try std.testing.expectEqualSlices(f32, &.{ 0.25, 1, 0.5, 0 }, w.peaks.constSlice());
    b.first = 1;
    w.update(rect, rect, b, &data);
    try std.testing.expectEqualSlices(f32, &.{ 0, 0.25, 1, 0.5 }, w.peaks.constSlice());
    const clipped = R(2, 0, 2, 10);
    w.update(rect, clipped, b, &data);
    try std.testing.expectEqualSlices(f32, &.{ 0.25, 1 }, w.peaks.constSlice());
    b.source = 1;
    w.update(rect, clipped, b, &.{ 0, 1, 0, 1, 0 });
    try std.testing.expectEqualSlices(f32, &.{ 1, 0 }, w.peaks.constSlice());
    try s.go(.fresh, true);
    try std.testing.expect(w.key == null);
}

test "sound desk keeps only the recorded samples and releases empty or refused takes" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    s.recording = try a.alloc(f32, 4096);
    try s.finishRecording(0);
    try std.testing.expect(s.recording.len == 0 and s.project.sources.items.len == 0);
    s.recording = try a.alloc(f32, 4096);
    const samples = [_]f32{ 0.5, -0.25, 0.125 };
    @memcpy(s.recording[0..samples.len], &samples);
    try s.finishRecording(samples.len);
    try std.testing.expectEqualSlices(f32, &samples, s.project.sources.items[0]);
    s.cursor = mix.limit;
    s.recording = try a.alloc(f32, 1);
    try std.testing.expectError(error.TakeTooLong, s.finishRecording(1));
    try std.testing.expect(s.recording.len == 0 and s.project.sources.items.len == 1);
}

test "sound search and effects offer help only on the visible control" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const view = hud.View.fromPixels(hud.View.reference);
    const box = R(10, 20, 380, 34);
    var hover = Hover{ .pointer = .init(30, 30) };
    var p = Pass{ .view = view, .pointer = hover.pointer.?, .tips = &hover };
    searchBox(&p, box, "bell", "Find a sound", .library_search, .clear_library);
    try std.testing.expectEqualStrings(Command.tip(.library_search).?, hover.message.constSlice());
    for (styles.knobs) |knob| {
        const slider = Slider{ .effect = knob.key };
        const style = Style{};
        hover.message.len = 0;
        p.clip(R(10, 40, 380, 100));
        _ = s.slideKnob(&p, box, knob, &style);
        try std.testing.expectEqual(0, hover.message.len);
        p.unclip();
        _ = s.slideKnob(&p, box, knob, &style);
        try std.testing.expect(hover.message.len > 0);
        try std.testing.expectEqualStrings(slider.tip(), hover.message.constSlice());
        try std.testing.expect(s.drag == null and p.command == null);
    }
}

test "sound desk library scrolls to partial rows and clamps after filtering" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    for (1..201) |i| try s.library.list.append(a, .{ .id = i, .name = try mix.Name.fromSlice(if (i % 2 == 0) "Bell" else "Drum") });
    const view = hud.View.fromPixels(.init(1000, 720));
    const box = R(0, 0, 500, 248);
    s.place = .{ .group = null };
    var p = Pass{ .view = view, .pointer = .init(80, 92), .click = true, .menu = .{ .mouse_pressed = true } };
    s.library_scroll.offset = 196 * 40 + 24.5;
    s.paintLibrary(&p, box, .add);
    try std.testing.expectEqual(196, p.command.?.sample);
    p.command = null;
    p.pointer.y = 240;
    s.paintLibrary(&p, box, .add);
    try std.testing.expectEqual(200, p.command.?.sample);
    p.command = null;
    s.names = Edit.init(.{ .kind = .name }, "drum");
    s.paintLibrary(&p, box, .add);
    try std.testing.expectEqual(199, p.command.?.sample);
}

test "sound library search follows replacement, removal and rescan without changing the query" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    s.names = Edit.init(.{ .kind = .name }, "bell");
    try s.library.put(.{ .id = 1, .name = try .fromSlice("Drum") });
    s.fillShelf();
    try expectShelf(s, &.{});
    try s.library.put(.{ .id = 1, .name = try .fromSlice("Bell") });
    s.fillShelf();
    try expectShelf(s, &.{ "Unsorted 1", "Bell" });
    s.library.drop(1);
    s.fillShelf();
    try expectShelf(s, &.{});
    try s.library.put(.{ .id = 2, .name = try .fromSlice("Bell") });
    s.fillShelf();
    try s.library.scan(tmp.dir);
    s.fillShelf();
    try expectShelf(s, &.{});
}

test "the library folds sounds into categories and a search reaches into every one" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const Sample = struct { []const u8, ?themes.Theme };
    for ([_]Sample{ .{ "Katana", .swings }, .{ "Club", .swings }, .{ "Clang", .blades }, .{ "Flame", .fire }, .{ "Mine", null } }, 1..) |sample, id| {
        try s.library.list.append(a, .{ .id = id, .name = try .fromSlice(sample[0]), .theme = sample[1] });
    }
    s.fillShelf();
    try expectShelf(s, &.{ "Weapons 3", "Magic 1", "Unsorted 1" });
    try s.apply(.{ .shelf = .{ .group = .weapons } });
    s.fillShelf();
    try expectShelf(s, &.{ "Weapons 3", "Swings 2", "Blade on blade 1", "Magic 1", "Unsorted 1" });
    try s.apply(.{ .shelf = .{ .theme = .swings } });
    s.fillShelf();
    try expectShelf(s, &.{ "Weapons 3", "Swings 2", "Katana", "Club", "Blade on blade 1", "Magic 1", "Unsorted 1" });
    s.library_scroll.offset = 200;
    try s.apply(.{ .shelf = .{ .group = .magic } });
    s.fillShelf();
    try expectShelf(s, &.{ "Weapons 3", "Magic 1", "Fire 1", "Unsorted 1" });
    try std.testing.expectEqual(200 - 4 * board.row_step, s.library_scroll.offset);
    try s.apply(.{ .shelf = .{ .group = .magic } });
    try std.testing.expect(s.place == null);
    s.names = Edit.init(.{ .kind = .name }, "weapons cl");
    s.fillShelf();
    try expectShelf(s, &.{ "Weapons 2", "Swings 1", "Club", "Blade on blade 1", "Clang" });
    s.names = Edit.init(.{ .kind = .name }, "fire");
    s.fillShelf();
    try expectShelf(s, &.{ "Magic 1", "Fire 1", "Flame" });
}

fn expectShelf(s: *const Desk, expected: []const []const u8) !void {
    try std.testing.expectEqual(expected.len, s.shelf.len);
    for (expected, s.shelf.constSlice()) |line, row| {
        var buf: [80]u8 = undefined;
        try std.testing.expectEqualStrings(line, switch (row.what) {
            .place => |place| fmt(&buf, "{s} {d}", .{ place.title(), row.count }),
            .sound => |i| s.library.list.items[i].name.items(),
        });
    }
}

test "dropped sounds join the open category and keep it through a save and a copy" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    {
        var file = try tmp.dir.createFile("whoosh.wav", .{});
        defer file.close();
        try files.wave(&test_take, file.writer());
    }
    const path = try tmp.dir.realpathAlloc(a, "whoosh.wav");
    defer a.free(path);
    const path_z = try a.dupeZ(u8, path);
    defer a.free(path_z);
    try s.apply(.{ .browse = .add });
    try s.apply(.{ .shelf = .{ .theme = .swings } });
    s.importAll(&.{path_z.ptr});
    try std.testing.expectEqualStrings("Added 1 sound to Swings", s.notice[0..s.notice_len]);
    const id = s.library.list.items[0].id;
    try std.testing.expectEqual(.swings, s.library.find(id).?.theme);
    var p = try files.Project.load(tmp.dir, id);
    defer p.deinit();
    p.state.gain = 2;
    try p.save(tmp.dir, false);
    _ = try p.shelve(tmp.dir, try .fromSlice("second"));
    try s.library.scan(tmp.dir);
    try std.testing.expectEqual(2, s.library.list.items.len);
    for (s.library.list.items) |item| try std.testing.expectEqual(.swings, item.theme);
}

fn testDesk(bank: *Bank, action: usize) !*Desk {
    const s = try Desk.create(bank);
    errdefer s.destroy();
    actions.gather(&s.events, "test_sound", &.{}, bank);
    try s.pick(s.events.get(action));
    return s;
}

fn testLibrarySound(s: *Desk, name: []const u8, data: []const f32, style: Style) !u64 {
    var p = files.Project{};
    defer p.deinit();
    try p.addOwned(try a.dupe(f32, data), 0, 0);
    p.state.blocks.slice()[0].style = style;
    p.state.normalize = true;
    p.state.name = try mix.Name.fromSlice(name);
    try p.save(s.bank.root, false);
    s.refresh();
    return p.id;
}

const test_take = [_]f32{ 0.1, -0.5, 0.25, -0.2 };
const plain = styles.plain;

test "editing a library sound on one action changes that action alone and never the library" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    const punch = try testLibrarySound(s, "punch", &test_take, plain);
    for (0..2) |i| {
        try s.pick(s.events.get(i));
        try std.testing.expect(s.link == null and s.project.state.blocks.len == 0);
        try s.apply(.{ .browse = .add });
        try s.apply(.{ .use = punch });
        try std.testing.expect(s.link == punch and !s.dirty() and s.browsing == null);
    }
    const shared = bank.find(punch).?;
    try std.testing.expectEqual(2, shared.keys.len);
    const original = shared.data[0];
    try s.apply(.reverse);
    try std.testing.expect(s.dirty());
    try s.apply(.{ .browse = .layer });
    const preview = try s.previewSound(punch);
    defer a.free(preview.data);
    for (shared.data, preview.data) |published, sample| try std.testing.expectEqual(published, mix.quantize(sample));
    try s.apply(.browse_close);
    try s.apply(.save);
    const own = s.link.?;
    try std.testing.expect(own != punch and !s.dirty() and !s.library.find(own).?.shelved());
    try std.testing.expectEqualSlices(usize, &.{1}, bank.variations(s.key()));
    try std.testing.expect(bank.assigned(punch, s.events.get(0).key.items()) and !bank.assigned(punch, s.key()));
    try std.testing.expectEqual(original, bank.find(punch).?.data[0]);
    try std.testing.expect(bank.find(own).?.data[0] != original);
    var kept = try files.Project.load(tmp.dir, punch);
    defer kept.deinit();
    try std.testing.expect(!kept.state.blocks.constSlice()[0].reverse);
    try s.apply(.normalize);
    try s.apply(.save);
    try std.testing.expectEqual(own, s.link.?);
    try std.testing.expectEqual(1, bank.variations(s.key()).len);
    try s.apply(.reverse);
    try s.apply(.{ .browse = .add });
    const draft = try s.previewSound(own);
    defer a.free(draft.data);
    const edited = try s.project.renderForPublication();
    defer a.free(edited);
    try std.testing.expectEqualSlices(f32, edited, draft.data);
}

test "reopening Sounds follows edited dialogue and drops a missing action" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    s.refreshActions("test_first", &.{.{ .id = 7, .text = try .fromSlice("Hello") }});
    try s.pick(s.events.get(s.events.len - 1));
    try s.apply(.close);
    s.refreshActions("test_first", &.{.{ .id = 7, .text = try .fromSlice("Goodbye") }});
    try std.testing.expectEqualStrings("Goodbye", s.action.?.about.items());
    s.refreshActions("test_second", &.{.{ .id = 7 }});
    try std.testing.expect(s.action == null and s.link == null);
}

test "a rejected library layer keeps the track, history and recording space" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    const before = s.project.state;
    const space = s.project.available();
    const revision = s.project.revision;
    var other = files.Project{};
    defer other.deinit();
    try other.addOwned(try a.dupe(f32, &test_take), 0, 0);
    try other.addOwned(try a.dupe(f32, &test_take), test_take.len, 0);
    s.cursor = mix.limit - test_take.len;
    try std.testing.expectError(error.TakeTooLong, s.layer(&other));
    other.state.lanes[0].mute = true;
    try std.testing.expectError(error.EmptyMix, s.layer(&other));
    try std.testing.expect(before.same(&s.project.state));
    try std.testing.expectEqual(space, s.project.available());
    try std.testing.expectEqual(revision, s.project.revision);
    try std.testing.expectEqual(0, s.track);
}

test "adding a library layer skips edited lanes and refuses a full stack" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    var other = files.Project{};
    defer other.deinit();
    try other.addOwned(try a.dupe(f32, &test_take), 0, 0);
    s.project.state.lanes[0].mute = true;
    for (1..mix.tracks) |track| {
        try s.layer(&other);
        try std.testing.expectEqual(track, s.track);
    }
    const before = s.project.state;
    const space = s.project.available();
    const revision = s.project.revision;
    try std.testing.expectError(error.LayersFull, s.layer(&other));
    try std.testing.expect(before.same(&s.project.state));
    try std.testing.expectEqual(space, s.project.available());
    try std.testing.expectEqual(revision, s.project.revision);
}

test "a library sound layers in at the loudness it was previewed with and stays editable" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    var loud: [480]f32 = undefined;
    for (&loud, 0..) |*v, i| v.* = 0.02 * @sin(f(i) * 0.3);
    const style = Style{ .fade_in = 0, .fade_out = 0, .drive = 40, .gain = -3 };
    const other = try testLibrarySound(s, "ring", &loud, style);
    var preview = try files.Project.load(tmp.dir, other);
    defer preview.deinit();
    const heard = try preview.renderForPublication();
    defer a.free(heard);
    try s.insert(try a.dupe(f32, &test_take));
    try s.apply(.{ .browse = .layer });
    try s.apply(.{ .use = other });
    const added = s.block().?;
    try std.testing.expect(added.track == 1 and added.style.drive == 40 and s.browsing == null);
    const alone = try mix.render(&s.project.state, s.project.sources.items, s.selected);
    defer a.free(alone);
    for (heard, alone) |expected, v| try std.testing.expectApproxEqAbs(expected, v, 1e-4);
    try s.apply(.undo);
    try std.testing.expectEqual(1, s.project.state.blocks.len);
    try s.go(.fresh, true);
    try s.apply(.{ .browse = .layer });
    try s.apply(.{ .use = other });
    try std.testing.expectEqualStrings("ring", s.project.state.name.items());
    const built = try s.project.renderForPublication();
    defer a.free(built);
    try std.testing.expectEqualSlices(f32, heard, built);
}

test "a full library layer keeps distinct limited takes and gain below the block minimum" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    var other = files.Project{};
    defer other.deinit();
    other.state.lanes[0].gain = -18;
    for (0..mix.capacity) |i| {
        try other.addOwned(try a.dupe(f32, &test_take), @intCast(i * test_take.len), 0);
        other.state.blocks.slice()[i].style = .{ .fade_in = 0, .fade_out = 0, .limiter = if (i == 0) 0 else 12, .gain = if (i == 0) -30 else 0 };
    }
    const heard = try mix.render(&other.state, other.sources.items, null);
    defer a.free(heard);
    try s.layer(&other);
    try std.testing.expectEqual(mix.capacity, s.project.sources.items.len);
    const layered = try mix.render(&s.project.state, s.project.sources.items, null);
    defer a.free(layered);
    for (heard, layered) |x, y| try std.testing.expectApproxEqAbs(x, y, 1e-5);
}

test "layering a limited library sound keeps its limiter's work at any level" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    var loud: [4800]f32 = undefined;
    for (&loud, 0..) |*v, i| v.* = @as(f32, if (i < 2400) 0.5 else 0.05) * @sin(f(i) * 0.3);
    for ([_]f32{ -12, 9 }) |gain| {
        var other = files.Project{};
        defer other.deinit();
        try other.addOwned(try a.dupe(f32, &loud), 0, 0);
        other.state.blocks.slice()[0].style = .{ .fade_in = 0, .fade_out = 0, .limiter = 12 };
        other.state.gain = gain;
        const heard = try mix.render(&other.state, other.sources.items, null);
        defer a.free(heard);
        try s.layer(&other);
        const alone = try mix.render(&s.project.state, s.project.sources.items, s.selected);
        defer a.free(alone);
        const at = s.block().?.at;
        for (heard, alone[at..][0..heard.len]) |expected, v| try std.testing.expectApproxEqAbs(expected, v, 1e-3);
    }
}

test "a recording plays once saved, copies become variations and styles carry between actions" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    try s.apply(.{ .preset = .radio });
    try s.apply(.copy_style);
    try s.apply(.copy);
    try s.apply(.actions);
    try std.testing.expect(s.modal.? == .leave);
    try s.apply(.confirm);
    try std.testing.expect(s.action == null and s.modal == null);
    try std.testing.expectEqual(1, bank.variations("footstep").len);
    try s.pick(s.events.get(0));
    try std.testing.expectEqualStrings("Recording", s.project.state.name.items());
    const first = s.link.?;
    try s.apply(.reverse);
    try s.apply(.duplicate);
    const second = s.link.?;
    try std.testing.expect(first != second and !s.dirty());
    try std.testing.expectEqual(2, bank.variations("footstep").len);
    try s.apply(.{ .open = first });
    try std.testing.expect(!s.block().?.reverse);
    try s.pick(s.events.get(1));
    try s.apply(.{ .track = 2 });
    try s.apply(.paste);
    try std.testing.expectEqual(@as(u8, 2), s.block().?.track);
    try s.apply(.dry);
    try s.apply(.paste_style);
    try std.testing.expectEqual(Preset.radio.effect(), s.block().?.style);
    try s.apply(.normalize);
    try s.apply(.save);
    const expected = try mix.render(&s.project.state, s.project.sources.items, null);
    defer a.free(expected);
    for (expected) |*v| v.* = mix.quantize(v.*);
    try std.testing.expectEqualSlices(f32, expected, bank.find(s.link.?).?.data);
}

test "taking a sound out asks before deleting a version made here and keeps it if that fails" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    const punch = try testLibrarySound(s, "punch", &test_take, plain);
    try s.apply(.{ .browse = .add });
    try s.apply(.{ .use = punch });
    try s.apply(.{ .take_out = punch });
    try std.testing.expect(s.modal == null and bank.find(punch) == null and s.library.find(punch) != null);
    try std.testing.expect(s.link == null and s.project.state.blocks.len == 0);
    try s.insert(try a.dupe(f32, &test_take));
    try s.apply(.save);
    const id = s.link.?;
    try s.apply(.{ .take_out = id });
    try s.apply(.dismiss);
    try std.testing.expect(bank.find(id) != null);
    try s.apply(.{ .take_out = id });
    const bank_path = bank_mod.checkout_path;
    try tmp.dir.rename(bank_path, "saved.bank");
    try tmp.dir.makeDir(bank_path);
    if (s.apply(.confirm)) |_| return error.UnexpectedPublication else |_| {}
    var restored = try files.Project.load(tmp.dir, id);
    defer restored.deinit();
    try std.testing.expect(restored.state.same(&s.project.state) and bank.assigned(id, "footstep"));
    try tmp.dir.deleteDir(bank_path);
    try tmp.dir.rename("saved.bank", bank_path);
    try s.apply(.confirm);
    try std.testing.expect(bank.find(id) == null and s.library.find(id) == null and s.modal == null);
}

test "a missing replacement cannot leave a deleted sound open" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    try s.apply(.save);
    const first = s.link.?;
    try s.apply(.duplicate);
    const second = s.link.?;
    try files.forget(tmp.dir, first);
    try s.apply(.reverse);
    try s.apply(.{ .take_out = second });
    try std.testing.expectError(error.FileNotFound, s.apply(.confirm));
    try std.testing.expect(bank.find(second) == null and s.library.find(second) == null);
    try std.testing.expect(s.modal == null and s.link == null and !s.dirty());
    try std.testing.expect(s.project.state.blocks.len == 0);
}

test "swapping a version made here keeps it off until it is saved again" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    const punch = try testLibrarySound(s, "punch", &test_take, plain);
    try s.insert(try a.dupe(f32, &test_take));
    try s.apply(.save);
    const own = s.link.?;
    try s.apply(.{ .browse = .swap });
    try s.apply(.undo);
    try s.apply(.{ .use = punch });
    try std.testing.expect(s.dirty() and bank.assigned(own, "footstep") and !bank.assigned(punch, "footstep"));
    try s.apply(.redo);
    try s.apply(.{ .browse = .swap });
    try s.apply(.{ .use = punch });
    try std.testing.expect(s.link == punch and bank.assigned(punch, "footstep") and !bank.assigned(own, "footstep"));
    const rows = s.roster();
    try std.testing.expectEqual(2, rows.len);
    try std.testing.expect(rows[0].playing and rows[1].id == own and !rows[1].playing);
    try s.apply(.{ .open = own });
    try std.testing.expect(!s.dirty());
    try s.apply(.actions);
    try std.testing.expect(s.modal == null and s.action == null and !bank.assigned(own, "footstep"));
    try s.pick(s.events.get(0));
    try s.apply(.{ .open = own });
    try s.apply(.save);
    try std.testing.expectEqual(2, bank.variations("footstep").len);
}

test "a sound with no session of its own opens from what the game plays" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    try bank.change(9, try mix.Name.fromSlice("lost"), &test_take, bank_mod.cueKey(.footstep));
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    try std.testing.expect(s.link == 9 and !s.dirty());
    const out = try s.project.renderForPublication();
    defer a.free(out);
    for (out, bank.find(9).?.data) |v, played| try std.testing.expectEqual(played, mix.quantize(v));
    try s.apply(.reverse);
    try s.apply(.save);
    try std.testing.expect(bank.find(9) == null and s.link.? != 9);
    try std.testing.expectEqual(1, bank.variations("footstep").len);
}

test "a copy for the library needs its own name and leaves the open sound alone" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    const punch = try testLibrarySound(s, "punch", &test_take, plain);
    try s.insert(try a.dupe(f32, &test_take));
    try s.apply(.save);
    const id = s.project.id;
    try s.apply(.reverse);
    try s.apply(.shelve);
    s.edit = Edit.init(.{ .kind = .name }, "Punch");
    try std.testing.expectError(error.DuplicateName, s.apply(.apply_text));
    s.edit = Edit.init(.{ .kind = .name }, "step");
    try s.apply(.apply_text);
    try std.testing.expect(s.project.id == id and s.dirty() and s.library.find(s.library.named("step").?).?.shelved());
    try std.testing.expectEqualStrings("Recording", s.project.state.name.items());
    try s.apply(.undo);
    try s.apply(.{ .browse = .add });
    try s.apply(.{ .use = punch });
    try s.apply(.{ .forget = punch });
    try s.apply(.confirm);
    try std.testing.expect(s.library.find(punch) == null and bank.assigned(punch, "footstep"));
}

test "the action list finds an action by what it does, who does it and what it plays" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    try bank.change(1, try mix.Name.fromSlice("Axe ring"), &test_take, bank_mod.cueKey(.parry));
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    for ([_][]const u8{ "powder keg", "pib hurt", "attacks axe", "pause" }, [_][]const u8{ "keg_explosion", "pib/hurt", "parry", "menu_open" }) |query, key| {
        s.query = Edit.init(.{ .kind = .name }, query);
        for (s.events.constSlice()) |*event| {
            if (std.mem.eql(u8, event.key.items(), key)) break try std.testing.expect(s.listed(event));
        } else return error.MissingAction;
    }
    s.query = Edit.init(.{ .kind = .name }, "");
    s.silent = true;
    for (s.events.constSlice()) |*event| try std.testing.expectEqual(!std.mem.eql(u8, event.key.items(), "parry"), s.listed(event));
}

test "sound versions follow library changes, assignment changes and the selected action" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    const action = s.action.?;
    const name = try mix.Name.fromSlice("Bell");
    try std.testing.expectEqual(0, s.roster().len);
    try s.library.put(.{ .id = 1, .name = name, .home = action.key });
    try std.testing.expect(!s.roster()[0].playing);
    try bank.change(1, name, &test_take, action.key);
    try std.testing.expectEqual(1, s.roster().len);
    try std.testing.expect(s.roster()[0].playing);
    try s.pick(s.events.constSlice()[1]);
    try std.testing.expectEqual(0, s.roster().len);
    s.action = action;
    try std.testing.expect(s.roster()[0].playing);
    try bank.change(1, name, &test_take, action.key);
    try std.testing.expect(!s.roster()[0].playing);
    s.library.drop(1);
    try std.testing.expectEqual(0, s.roster().len);
}

test "cached action rows follow searches, assignments, filters and script changes" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    const count = s.actionRows().len;
    try std.testing.expect(count > 0);
    s.query = Edit.init(.{ .kind = .name }, "xylophone");
    try std.testing.expectEqual(0, s.actionRows().len);
    try bank.change(1, try mix.Name.fromSlice("Xylophone"), &test_take, bank_mod.cueKey(.parry));
    try std.testing.expectEqual(1, s.actionRows().len);
    try std.testing.expectEqual(1, s.actionRows().len);
    s.silent = true;
    try std.testing.expectEqual(0, s.actionRows().len);
    s.query = Edit.init(.{ .kind = .name }, "");
    try std.testing.expectEqual(count - 1, s.actionRows().len);
    s.filter = .{ .group = .voices };
    try std.testing.expectEqual(0, s.actionRows().len);
    s.refreshActions("test_sound", &.{.{ .id = 7 }});
    try std.testing.expectEqual(1, s.actionRows().len);
}

test "sound desk shares a copied take across pastes, undo and session changes" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const take = try a.dupe(f32, &.{ 0.1, 0.2, 0.3, 0.4 });
    try s.insert(take);
    s.block().?.crop(1, 3);
    try s.apply(.copy);
    const space = s.project.available();
    try s.apply(.paste);
    try s.apply(.reverse);
    try s.apply(.paste);
    try std.testing.expect(!s.block().?.reverse and s.project.state.blocks.constSlice()[1].reverse);
    try std.testing.expectEqual(space, s.project.available());
    try s.apply(.undo);
    try s.apply(.redo);
    try s.go(.fresh, true);
    s.cursor = mix.limit;
    try std.testing.expectError(error.TakeTooLong, s.apply(.paste));
    try s.go(.fresh, true);
    try s.insert(try a.dupe(f32, &.{0.9}));
    try s.apply(.paste);
    try s.apply(.paste);
    try std.testing.expectEqual(@as(usize, 2), s.project.sources.items.len);
    try std.testing.expect(s.project.sources.items[s.block().?.source].ptr == take.ptr);
    try std.testing.expectEqual(@as(u32, 1), s.block().?.first);
    try std.testing.expectEqual(@as(u32, 2), s.block().?.len);
}

test "sound desk keeps a copied take through undo and saving without that take" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    s.project.state.name = try mix.Name.fromSlice("edited");
    try s.insert(try a.dupe(f32, &test_take));
    const take = try a.dupe(f32, &.{ 0.75, 0.5 });
    try s.insert(take);
    try s.apply(.copy);
    try s.apply(.undo);
    try s.apply(.save);
    try s.go(.{ .sound = s.project.id }, false);
    try std.testing.expectEqual(1, s.project.sources.items.len);
    try s.apply(.paste);
    try std.testing.expectEqual(2, s.project.sources.items.len);
    try std.testing.expect(s.project.sources.items[s.block().?.source].ptr == take.ptr);
}

test "a failed sound reload keeps the draft and the choice to leave open" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    s.open = true;
    try s.insert(try a.dupe(f32, &test_take));
    try s.apply(.save);
    try s.apply(.reverse);
    try tmp.dir.rename("sounds", "backup");
    s.requestClose();
    try std.testing.expectError(error.FileNotFound, s.apply(.discard));
    try std.testing.expect(s.open and s.modal.?.leave == .close);
    try s.apply(.dismiss);
    try std.testing.expect(!s.requestQuit());
    try std.testing.expectError(error.FileNotFound, s.apply(.discard));
    try std.testing.expect(s.open and !s.quit and s.modal.?.leave == .quit);
    try std.testing.expect(s.dirty() and s.block().?.reverse);
    try tmp.dir.deleteDir("sounds");
    try tmp.dir.rename("backup", "sounds");
    try s.apply(.discard);
    try std.testing.expect(!s.open and s.quit and s.modal == null and !s.dirty());
    try std.testing.expect(!s.block().?.reverse);
}

test "a failed first sound load leaves the action picker open" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    try s.apply(.save);
    try s.apply(.actions);
    try tmp.dir.rename("sounds", "backup");
    try std.testing.expectError(error.FileNotFound, s.apply(.{ .action = 0 }));
    try std.testing.expect(s.action == null and s.link == null);
}

test "a failed sound copy keeps the original name and redo history" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &.{ 0.1, -0.5, 0.25 }));
    s.project.state.name = try mix.Name.fromSlice("original");
    try s.apply(.save);
    const id = s.project.id;
    try s.apply(.reverse);
    try s.apply(.undo);
    const undo = s.project.undo.items.len;
    try tmp.dir.rename("sounds", "backup");
    try tmp.dir.writeFile(.{ .sub_path = "sounds", .data = "" });
    if (s.apply(.duplicate)) |_| return error.UnexpectedPublication else |_| {}
    try std.testing.expectEqual(id, s.project.id);
    try std.testing.expectEqualStrings("original", s.project.state.name.items());
    try std.testing.expect(!s.dirty());
    try std.testing.expectEqual(undo, s.project.undo.items.len);
    try s.apply(.redo);
    try std.testing.expect(s.block().?.reverse);
}

test "saving is confirmed even when another session in the library cannot be read" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &.{ 0.1, -0.5, 0.25 }));
    s.project.state.name = try mix.Name.fromSlice("original");
    try s.apply(.save);
    try s.apply(.reverse);
    try tmp.dir.writeFile(.{ .sub_path = "sounds/1.take", .data = "unreadable" });
    try std.testing.expectError(error.SomeSoundsUnreadable, s.library.scan(tmp.dir));
    try s.apply(.save);
    try std.testing.expect(!s.dirty() and !s.warning);
    try std.testing.expectEqualStrings("Saved original", s.notice[0..s.notice_len]);
}

test "a saved sound that misses the game stays marked until saving again reaches it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &.{ 0, -0.5, 0.25, 0 }));
    try s.apply(.save);
    const id = s.link.?;
    try s.apply(.rename);
    s.edit = Edit.init(.{ .kind = .name }, "renamed");
    try s.apply(.apply_text);
    try s.apply(.reverse);
    bank.blocked = true;
    try std.testing.expectError(error.UnreadableBank, s.apply(.save));
    bank.blocked = false;
    try std.testing.expect(s.dirty() and !s.project.dirty());
    try std.testing.expectEqualStrings("Recording", bank.find(id).?.name.items());
    try s.go(.actions, true);
    try s.pick(s.events.get(0));
    try std.testing.expect(s.link == id and s.dirty() and s.block().?.reverse);
    try s.apply(.save);
    try std.testing.expect(!s.dirty());
    try std.testing.expectEqualStrings("renamed", bank.find(id).?.name.items());

    bank.blocked = true;
    try std.testing.expectError(error.UnreadableBank, s.apply(.duplicate));
    bank.blocked = false;
    try s.apply(.save);
    try std.testing.expect(s.link.? != id and bank.assigned(id, "footstep"));
    try std.testing.expectEqual(2, bank.variations("footstep").len);
}

test "silent sounds are refused by the game and by export" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &.{ 0, 0.000001, 0 }));
    try std.testing.expectError(error.EmptyMix, s.apply(.save));
    try std.testing.expectError(error.EmptyMix, s.apply(.export_wave));
    try std.testing.expect(s.project.id == 0 and s.library.list.items.len == 0);
}

test "a volume drag stays on its slider when the pointer wanders over another" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    const box = R(0, 0, 900, 300);
    const view = Desk.Inspector.sections(box);
    const main = R(view.x + Desk.indent, view.y, view.width - 16 - Desk.indent - 42, Desk.section_pitch - 2);
    const volume = Pass.sliderTrack(main);
    var p = Pass{ .view = hud.View.fromPixels(.init(1000, 720)), .pointer = .init(volume.x, volume.y), .click = true, .menu = .{ .mouse_down = true } };
    s.paintInspector(&p, box);
    try std.testing.expectEqual(Style.gain_knob.low, s.block().?.style.gain);
    p.click = false;
    p.pointer = .init(volume.x + volume.width, volume.y + 2 * Desk.section_pitch);
    s.paintInspector(&p, box);
    const after = s.block().?.style;
    try std.testing.expectEqual(Style.gain_knob.high, after.gain);
    try std.testing.expect(after.fade_in == styles.dry.fade_in and after.fade_out == styles.dry.fade_out);
    s.cancelDrag();
    try std.testing.expectEqual(0, s.block().?.style.gain);
}

test "a block lists only the effects it uses, and adding, opening and removing one keeps the rest" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    const Listed = struct {
        fn expect(desk: *Desk, expected: []const Section) !void {
            var it = Desk.Sections{ .desk = desk, .style = &desk.block().?.style };
            for (expected) |section| try std.testing.expectEqual(section, it.next().?);
            try std.testing.expectEqual(null, it.next());
        }
    };
    const basics = [_]Section{ .{ .effect = .volume }, .trim, .{ .effect = .fades } };
    try Listed.expect(s, &basics);
    try s.apply(.{ .menu = .effects });
    try std.testing.expect(s.menu == .effects);
    try s.apply(.{ .add_effect = .reverb });
    try s.apply(.{ .add_effect = .pitch });
    try std.testing.expect(s.menu == null and std.meta.eql(s.opened, Section{ .effect = .pitch }));
    try Listed.expect(s, &(basics ++ [_]Section{ .{ .effect = .pitch }, .{ .effect = .reverb } }));
    s.block().?.style.pitch = 0;
    try Listed.expect(s, &(basics ++ [_]Section{ .{ .effect = .pitch }, .{ .effect = .reverb } }));
    s.block().?.style.reverb_time = 4;
    try s.apply(.{ .add_effect = .reverb });
    try std.testing.expectEqual(4, s.block().?.style.reverb_time);
    try s.apply(.{ .drop_effect = .reverb });
    try Listed.expect(s, &basics);
    try std.testing.expectEqual(styles.dry, s.block().?.style);
    try s.apply(.undo);
    try std.testing.expectEqual(4, s.block().?.style.reverb_time);
}

test "slowing a block past the longest sound is refused and leaves it alone" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const data = try a.alloc(f32, 50 * mix.rate);
    @memset(data, 0.1);
    try s.insert(data);
    const before = s.project.state;
    try std.testing.expectError(error.TakeTooLong, s.apply(.{ .add_effect = .stretch }));
    try std.testing.expect(s.project.state.same(&before) and s.project.undo.items.len == 1);
}

test "trim controls cut at the cursor, keep the sound in place and bring everything back" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const data = try a.alloc(f32, 4800);
    @memset(data, 0.1);
    s.cursor = 1000;
    try s.insert(data);
    for ([_]bool{ false, true }) |reverse| {
        for ([_]f32{ 100, 50 }) |speed| {
            const b = s.block().?;
            b.* = .{ .source = 0, .track = 0, .at = 1000, .len = 4800, .reverse = reverse, .style = .{ .speed = speed } };
            const end = b.end();
            s.cursor = 2200;
            try s.apply(.trim_start);
            try std.testing.expect(s.block().?.at == 2200 and s.block().?.end() == end);
            s.cursor = 3400;
            try s.apply(.trim_end);
            try std.testing.expect(s.block().?.at == 2200 and s.block().?.end() == 3400);
            try std.testing.expectError(error.PlaceCursorInsideBlock, s.apply(.trim_end));
            try s.apply(.untrim);
            try std.testing.expect(s.block().?.at == 1000 and s.block().?.first == 0 and s.block().?.len == 4800);
        }
    }
}

test "recording over a sound picks an empty layer and a full stack refuses" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    try std.testing.expectEqual(1, s.laneCount());
    try std.testing.expectEqual(1, s.emptyTrack());
    s.cursor = mix.limit;
    try std.testing.expectError(error.TakeTooLong, s.apply(.overdub));
    try std.testing.expect(s.track == 0 and s.selected == 0);
    s.cursor = 0;
    s.project.state.lanes[1].mute = true;
    try std.testing.expectEqual(2, s.emptyTrack());
    s.project.state.lanes[1] = .{};
    for (1..mix.tracks) |i| {
        s.track = s.emptyTrack().?;
        try std.testing.expectEqual(i, s.track);
        try s.insert(try a.dupe(f32, &test_take));
    }
    try std.testing.expectEqual(mix.tracks, s.laneCount());
    try std.testing.expectError(error.LayersFull, s.apply(.overdub));
}

test "block tools sit side by side without overlapping at both editor widths" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    for ([_]f32{ 1000, 1600 }) |width| {
        const view = hud.View.fromPixels(.init(width, 720));
        const box = offset(board.Layout.init(view).right, 200);
        const row = Desk.Inspector.body(box);
        const expected = [_]Command{ .split, .reverse, .remove, .{ .menu = .block }, .{ .menu = .presets }, .bypass, .audition };
        var found: usize = 0;
        var last: ?Command = null;
        for (0..@intFromFloat(row.width)) |x| {
            var p = Pass{ .view = view, .pointer = .init(row.x + f(x) + 0.5, row.y + 10), .click = true };
            s.paintInspector(&p, box);
            if (!std.meta.eql(last, p.command)) if (p.command) |op| {
                try std.testing.expectEqual(expected[found], op);
                found += 1;
            };
            last = p.command;
        }
        try std.testing.expectEqual(expected.len, found);
    }
}

test "block tools refuse while a layer or the whole sound is open and leave the last block alone" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    s.track = 1;
    try s.insert(try a.dupe(f32, &test_take));
    const before = s.project.state;
    for ([_]Scope{ .layer, .sound }) |scope| {
        try s.apply(.{ .scope = scope });
        for ([_]Command{ .remove, .split, .reverse, .copy, .copy_style, .bake, .dry, .audition, .{ .preset = .radio } }) |op| try std.testing.expectError(error.PickBlock, s.apply(op));
        s.nudge(false, 480, true);
        try std.testing.expect(s.warning and before.same(&s.project.state));
    }
    try s.apply(.{ .scope = .block });
    try s.apply(.reverse);
    try std.testing.expect(!s.project.state.blocks.get(0).reverse and s.project.state.blocks.get(1).reverse);
}

test "each scope lights exactly the blocks its volume changes" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    for ([_]u8{ 0, 1, 1, 2 }) |track| {
        s.track = track;
        try s.insert(try a.dupe(f32, &test_take));
    }
    s.choose(2);
    for (std.enums.values(Scope)) |scope| {
        try s.apply(.{ .scope = scope });
        const was = s.project.state;
        switch (scope) {
            .block => s.block().?.style.gain = -6,
            .layer => s.project.state.lanes[s.track].gain = -6,
            .sound => s.project.state.gain = -6,
        }
        const Gain = struct {
            fn of(state: *const mix.State, i: usize) f32 {
                const b = &state.blocks.constSlice()[i];
                return b.style.gain + state.lanes[b.track].gain + state.gain;
            }
        };
        for (0..s.project.state.blocks.len) |i| {
            const changed = Gain.of(&was, i) != Gain.of(&s.project.state, i);
            try std.testing.expectEqual(changed, s.changes(i));
        }
    }
    var buf: [96]u8 = undefined;
    try std.testing.expectEqualStrings("Editing the whole sound, every layer", s.targetLine(&buf));
    try s.apply(.{ .scope = .layer });
    try std.testing.expectEqualStrings("Editing layer 2 and all 2 blocks on it", s.targetLine(&buf));
    try std.testing.expectEqualStrings("Whole sound -6.0 dB", s.elsewhere(&buf));
    try s.apply(.{ .scope = .block });
    try std.testing.expectEqualStrings("Editing block 3 of 4 only, on layer 2", s.targetLine(&buf));
    try std.testing.expectEqualStrings("Layer -6.0 dB   Whole sound -6.0 dB", s.elsewhere(&buf));
    try s.apply(.{ .mute = 1 });
    try std.testing.expectEqualStrings("This layer is muted", s.elsewhere(&buf));
}

test "undo and redo open the block, layer or whole sound they change" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    for (0..3) |track| {
        s.track = @intCast(track);
        try s.insert(try a.dupe(f32, &test_take));
    }
    s.choose(0);
    try s.apply(.reverse);
    try s.apply(.{ .mute = 1 });
    try s.apply(.normalize);
    const Spot = struct { Scope, u8 };
    for ([_]Command{ .undo, .undo, .undo, .redo, .redo, .redo }, [_]Spot{ .{ .sound, 0 }, .{ .layer, 1 }, .{ .block, 0 }, .{ .block, 0 }, .{ .layer, 1 }, .{ .sound, 1 } }) |step, spot| {
        try s.apply(step);
        try std.testing.expectEqual(spot[0], s.scope);
        try std.testing.expectEqual(spot[1], s.track);
    }
    s.choose(1);
    try s.apply(.remove);
    s.choose(0);
    try s.apply(.undo);
    try std.testing.expect(s.scope == .block and s.selected == 1 and s.track == 1);
}

test "a layer left muted, on solo or turned down stays in reach after its blocks go" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &test_take));
    try std.testing.expect(!s.layered() and s.laneCount() == 1);
    try s.apply(.{ .solo = 3 });
    try std.testing.expect(s.layered() and s.laneCount() == 4);
    try s.apply(.{ .solo = 3 });
    try s.apply(.{ .mute = 0 });
    try std.testing.expect(s.layered() and s.laneCount() == 1);
    try s.apply(.{ .scope = .layer });
    try s.apply(.{ .mute = 0 });
    try std.testing.expect(s.layered() and s.scope == .layer);
    try s.apply(.{ .scope = .block });
    try std.testing.expect(!s.layered() and s.block() != null);
}

test "sound block navigation starts at either end after selecting a track" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &.{0.1}));
    s.cursor = 40;
    try s.insert(try a.dupe(f32, &.{0.2}));
    try s.apply(.{ .track = 1 });
    try s.apply(.previous);
    try std.testing.expectEqual(40, s.cursor);
    try s.apply(.{ .track = 1 });
    try s.apply(.next);
    try std.testing.expectEqual(0, s.cursor);
    try s.apply(.previous);
    try std.testing.expectEqual(40, s.cursor);
}

test "holding a nudge key banks one undo step" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    try s.insert(try a.dupe(f32, &.{ 0.1, -0.5, 0.25, -0.2 }));
    const undo = s.project.undo.items.len;
    for (0..100) |i| s.nudge(false, 480, i == 0);
    try std.testing.expectEqual(100 * 480, s.block().?.at);
    try std.testing.expectEqual(undo + 1, s.project.undo.items.len);
    try s.apply(.reverse);
    s.nudge(true, 480, false);
    try std.testing.expectEqual(undo + 3, s.project.undo.items.len);
    s.nudge(true, 480, true);
    try std.testing.expectEqual(undo + 4, s.project.undo.items.len);
    for (0..4) |_| try s.apply(.undo);
    try std.testing.expectEqual(0, s.block().?.at);

    for (0..files.Project.history_limit) |_| try s.apply(.reverse);
    s.nudge(false, 480, true);
    try s.apply(.reverse);
    const reversed = s.project.state;
    s.nudge(false, 480, false);
    try s.apply(.undo);
    try std.testing.expect(s.project.state.same(&reversed));
}

test "sound desk timeline drag takes one history step, trims reversed ends and keeps the pointer captured" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const data = try a.alloc(f32, 4800);
    @memset(data, 0);
    try s.insert(data);
    s.span = 4800;
    s.block().?.reverse = true;
    const width = 480;
    const box = R(0, 0, width, 328);
    const lanes = Desk.Lanes.init(box, 1, false);
    const row = lanes.row(0);
    const y = row.y + row.height / 2;
    var p = Pass{ .view = hud.View.fromPixels(.init(1000, 720)), .pointer = .init(0, y), .click = true, .menu = .{ .mouse_pressed = true, .mouse_down = true } };
    s.timeline(&p, lanes);
    p.click = false;
    p.pointer = .init(120, lanes.row(1).y + 5);
    s.timeline(&p, lanes);
    s.cancel();
    try std.testing.expect(s.block().?.at == 1200 and s.block().?.first == 0 and s.block().?.len == 3600);
    try s.apply(.undo);
    try std.testing.expect(s.block().?.len == 4800);
    s.span = 4800;
    p.pointer = .init(width - 1, y);
    p.click = true;
    s.timeline(&p, lanes);
    p.click = false;
    p.pointer = .init(width - 121, y);
    s.timeline(&p, lanes);
    s.cancel();
    try std.testing.expect(s.block().?.first == 1200 and s.block().?.len == 3600);
    p.pointer = .init(120, y);
    p.click = true;
    s.timeline(&p, lanes);
    p.click = false;
    p.pointer = .init(150, lanes.row(1).y + 5);
    s.timeline(&p, lanes);
    try std.testing.expectEqual(1, s.track);
    try std.testing.expectEqual(1, s.laneCount());
    s.cancelDrag();
    try std.testing.expectEqual(0, s.track);
    try std.testing.expectEqual(1200, s.cursor);
    try s.apply(.copy);
    try s.go(.fresh, true);
    s.cursor = mix.limit - 3600;
    try s.apply(.paste);
    const pasted = s.block().?;
    try std.testing.expect(pasted.reverse and pasted.first == 1200 and pasted.len == 3600);
    try std.testing.expectEqual(4800, s.project.sources.items[pasted.source].len);
    try std.testing.expectEqual(mix.limit, s.cursor);
    try std.testing.expectError(error.TakeTooLong, s.apply(.paste));
}

test "rounding a left drag to a whole source frame cannot extend past the timeline" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const data = try a.alloc(f32, mix.limit / 7 + 1);
    @memset(data, 0);
    try s.insert(data);
    const b = s.block().?;
    b.style = .{ .speed = 50, .stretch = 350 };
    b.setTrim(data.len, 1, 0);
    b.at = mix.limit - b.span();
    s.span = 480;
    const lanes = Desk.Lanes.init(R(0, 0, 480, 328), 1, false);
    var p = Pass{ .view = hud.View.fromPixels(.init(1000, 720)), .pointer = .init(f(b.at), lanes.row(0).y + 9), .click = true, .menu = .{ .mouse_pressed = true, .mouse_down = true } };
    s.timeline(&p, lanes);
    try std.testing.expect(s.drag.?.block.kind == .left);
    p.click = false;
    p.pointer.x = 0;
    s.timeline(&p, lanes);
    try std.testing.expect(b.fitsTimeline() and b.end() == mix.limit);
}

test "dragging the edges of a slowed block trims its recording at the block's own speed" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const data = try a.alloc(f32, 2400);
    @memset(data, 0.1);
    try s.insert(data);
    s.block().?.style.speed = 50;
    s.span = 4800;
    const lanes = Desk.Lanes.init(R(0, 0, 480, 328), 1, false);
    const row = lanes.row(0);
    var p = Pass{ .view = hud.View.fromPixels(.init(1000, 720)), .pointer = .init(0, row.y + 9), .click = true, .menu = .{ .mouse_pressed = true, .mouse_down = true } };
    s.timeline(&p, lanes);
    p.click = false;
    p.pointer.x = 120;
    s.timeline(&p, lanes);
    s.cancel();
    const b = s.block().?;
    try std.testing.expect(b.at == 1200 and b.first == 600 and b.len == 1800 and b.end() == 4800);
}

test "sound desk routes picking an action, recording and adding a layer at both editor widths" {
    var bank = Bank{};
    const s = try testDesk(&bank, 0);
    defer s.destroy();
    const action = s.action;
    for ([_]f32{ 1000, 1600 }) |width| {
        const view = hud.View.fromPixels(.init(width, 720));
        const l = board.Layout.init(view);
        const press = struct {
            fn at(desk: *Desk, v: hud.View, spot: Box) ?Command {
                var p = Pass{ .view = v, .pointer = .init(spot.x + spot.width / 2, spot.y + spot.height / 2), .click = true, .menu = .{ .mouse_pressed = true } };
                desk.paint(&p);
                return p.command;
            }
        }.at;
        s.action = null;
        const row = Desk.ActionRow.at(l.right, 0, 1);
        try std.testing.expectEqual(1, press(s, view, R(row.x, row.y, 80, row.height)).?.action);
        s.action = action;
        const top = Desk.topRow(l);
        try std.testing.expect(press(s, view, Desk.transportCell(top, 1)).? == .record);
        s.mode = .recording;
        try std.testing.expect(press(s, view, Desk.transportCell(top, 0)).? == .stop);
        try std.testing.expect(press(s, view, Desk.transportCell(top, 1)) == null);
        s.mode = .idle;
        try std.testing.expectEqual(.add, press(s, view, Desk.SoundsPane.button(l.left, 0)).?.browse);
        if (s.project.state.blocks.len == 0) try s.insert(try a.dupe(f32, &test_take));
        const lanes = Desk.Lanes.init(offset(l.right, 45), 1, false);
        try std.testing.expectEqual(.layer, press(s, view, R(lanes.box.x, lanes.row(1).y, 100, 26)).?.menu);
        s.track = mix.tracks - 1;
        try std.testing.expectEqual(.layer, press(s, view, R(lanes.box.x, lanes.box.y, 100, 26)).?.menu);
        s.track = 0;
        s.menu = .layer;
        try std.testing.expect(press(s, view, R(l.bounds.x + 2, l.bounds.y + 2, 2, 2)).? == .close_menu);
        s.menu = null;
        try s.apply(.{ .mute = 0 });
        try s.apply(.remove);
        try std.testing.expectEqual(0, s.project.state.blocks.len);
        const mute = R(lanes.box.x + Desk.Lanes.name + Desk.Lanes.gap, lanes.row(0).y, Desk.Lanes.flag, lanes.row(0).height);
        const unmute = press(s, view, mute).?;
        try std.testing.expectEqual(0, unmute.mute);
        try s.apply(unmute);
    }
}
