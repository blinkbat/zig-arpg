const std = @import("std");
const calc = @import("calc.zig");
const rl = @import("raylib");
const hud = @import("hud.zig");
const board = @import("editor_board.zig");
const ui = @import("editor_ui.zig");
const input = @import("editor_input.zig");
const control = @import("controls.zig");
const Edit = @import("editor_script_text.zig").Edit;
const Hover = @import("editor_tip.zig").Hover;
const mix = @import("sound_mix.zig");
const io = @import("sound_io.zig");
const bank_mod = @import("sound_bank.zig");
const files = @import("sound_project.zig");
const Bank = bank_mod.Bank;
const Style = mix.Style;
const a = mix.alloc;
const f = mix.float;
const R = rl.Rectangle.init;
const Box = rl.Rectangle;
const cell = board.cell;
const Size = ui.Size;
const Tab = enum { arrange, effects, assign };
const Destination = union(enum) { close, quit, new, load: u64 };
const Link = struct { id: u64, key: bank_mod.Key };
const Dialog = union(enum) { name, copy, delete, leave: Destination, unlink: Link };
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
const Preset = enum {
    dry,
    voice,
    small,
    deep,
    cavern,
    radio,
    fn effect(t: Preset) Style {
        return switch (t) {
            .dry => .{},
            .voice => .{ .high_pass = 85, .low_pass = 15000, .compress = 42, .gate = -54, .gain = 2 },
            .small => .{ .high_pass = 520, .low_pass = 9500, .compress = 32, .tremolo = 16, .pulse = 14 },
            .deep => .{ .low_pass = 1600, .drive = 13, .room = 46, .gain = -5 },
            .cavern => .{ .high_pass = 120, .low_pass = 6800, .echo = 36, .delay = 225, .room = 72 },
            .radio => .{ .high_pass = 550, .low_pass = 3100, .drive = 36, .compress = 50, .gain = -6 },
        };
    }
};
const trim_floor_db = -45;

const Command = union(enum) {
    dismiss,
    apply_text,
    confirm,
    discard,
    close,
    new,
    load: u64,
    rename,
    save,
    save_copy,
    delete,
    export_wave,
    undo,
    redo,
    tab: Tab,
    record,
    play,
    stop,
    rewind,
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
    level,
    copy_style,
    paste_style,
    preset: Preset,
    bypass,
    audition,
    search,
    clear,
    group: ?bank_mod.Group,
    missing,
    assign: usize,
    example: usize,
    links,
    unlink: Link,
    hear: u64,
    library_search,
    clear_library,
    pub fn fieldKind(c: Command) ?ui.FieldKind {
        return switch (c) {
            .rename, .search, .library_search => .edit,
            else => null,
        };
    }
    pub fn tip(c: Command) ?[]const u8 {
        return switch (c) {
            .rename => "Edit the name of the open sound. Save a copy to keep both versions.",
            .library_search => "Find saved sounds by name. Words can appear in any order.",
            .search => "Search events, groups or dialogue lines. In Links, search by sound name or event key.",
            .clear, .clear_library => "Clear the search and show all matches in this list.",
            .missing => "Show only events and dialogue lines with no assigned sound.",
            .hear => "Play the saved mix for this link, including sounds without a local session.",
            .delete => "Delete the local session and all its assignments. Exported WAV files stay on disk.",
            .preset => "Replace this block’s gain, fades and effects together. Undo restores the previous settings.",
            .reverse => "Play this block backwards. The original recording stays intact.",
            .zoom_in => "Zoom in around the gold cursor for finer cuts.",
            .zoom_out => "Zoom out to see more of the timeline.",
            .record => "Record the default microphone on the selected track. Existing audio plays through your headphones. Stop to keep the take.",
            .normalize => std.fmt.comptimePrint("Match active loudness across sounds at {d} dB RMS. Leave {d} dB for peaks before the master fader.", .{ mix.active_rms_db, mix.peak_room_db }),
            .level => "Set this block’s gain from the original recording. Effects and track gain still apply.",
            .trim => std.fmt.comptimePrint("Trim quiet ends below {d} dB. Leave a small margin around the sound.", .{trim_floor_db}),
            .loop => "Repeat from the cursor. Turn on before playing.",
            .play => "Play the mix from the gold cursor. Stop returns to that position.",
            .audition => "Hear just the selected block and its effects.",
            .copy_style => "Copy gain, fades, filters and effects without copying audio.",
            .paste_style => "Replace this block’s settings with the copied style.",
            .copy => "Copy this block with its trims and effects, even between sounds.",
            .paste => "Place the copied block at the cursor on the selected track.",
            .previous, .next => "Select a block in creation order, including blocks hidden under another take.",
            .align_start => "Move the selected block to the start of the sound.",
            .split => "Cut the selected block in two at the cursor.",
            .remove => "Remove the selected block. Undo restores it.",
            .bypass => "Hear the raw block without its gain, fades or effects.",
            .assign => "Add or remove the saved mix. Multiple variations play in rotation.",
            .example => "Play the next assigned variation.",
            .links => "Review every assignment, including other maps and mixes without a local session.",
            .unlink => "Remove this assignment. The local recording and other assignments stay in place.",
            .solo => "Hear only solo tracks. Muted tracks stay silent.",
            .mute => "Silence this track in playback and saved mixes.",
            .track => "Select the destination for a recording or pasted block.",
            .save => "Save the editable session locally and update all assigned mixes.",
            .save_copy => "Make an independent copy without assignments.",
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

    fn tip(slider: Slider) []const u8 {
        return switch (slider) {
            .track => "Adjust every block on this track before the mix is normalized.",
            .master => "Adjust the whole mix after normalization. Lower it to leave room for other game sounds.",
            .effect => |key| switch (key) {
                .gain => "Adjust only this block. Track and master levels still apply.",
                .fade_in => "Bring the start of the block up from silence. A short fade can soften clicks.",
                .fade_out => "Bring the end of the block down to silence.",
                .high_pass => "Reduce frequencies below this point to cut low rumble.",
                .low_pass => "Reduce frequencies above this point to soften hiss or muffle the sound.",
                .gate => "Quiet sounds below this level. Raise it to cut background noise between louder sounds.",
                .compress => "Bring loud peaks and quiet details closer together.",
                .drive => "Add distortion by pushing louder sounds into saturation.",
                .echo => "Mix in delayed repeats. Delay sets the time between them.",
                .delay => "Set the spacing between repeats. Raise Echo to hear them.",
                .room => "Add short reflections to make the sound seem indoors.",
                .tremolo => "Make the volume rise and fall. Rate sets the speed.",
                .pulse => "Set the number of volume pulses per second. Raise Tremolo to hear them.",
                .bypass => unreachable,
            },
        };
    }
};
const Drag = union(enum) { block: struct { index: usize, origin: u32, kind: enum { move, left, right } }, knob: Slider, seek };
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
    events: bank_mod.Catalog = .{},
    tab: Tab = .arrange,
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
    detail: Scroll = .{},
    filter: ?bank_mod.Group = null,
    missing: bool = false,
    links: bool = false,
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
    after_name: ?Destination = null,
    const initial_span = mix.rate * 5;

    pub fn create(bank: *Bank) !*Desk {
        const s = try a.create(Desk);
        s.* = .{ .bank = bank };
        return s;
    }
    pub fn destroy(s: *Desk) void {
        s.stop();
        s.library.deinit();
        s.project.deinit();
        if (s.clipboard) |clip| clip.deinit();
        a.destroy(s);
    }
    pub fn show(s: *Desk, editor: anytype) void {
        s.open = true;
        if (rl.isFileDropped()) rl.unloadDroppedFiles(rl.loadDroppedFiles());
        s.events = bank_mod.catalog(editor.name.constSlice(), editor.map.script.lines.items);
        s.refresh();
        if (s.bank.blocked) s.problem(error.UnreadableBank);
    }
    fn refresh(s: *Desk) void {
        s.library.scan(s.bank.root) catch |err| s.problem(err);
    }
    fn dirty(s: *const Desk) bool {
        return s.sync_failed or s.project.dirty();
    }
    const Assignment = enum {
        blocked,
        remove_only,
        ready,

        fn allows(status: Assignment, active: bool) bool {
            return status == .ready or (status == .remove_only and active);
        }
    };
    fn assignmentStatus(s: *const Desk) Assignment {
        if (s.project.id == 0 or s.project.dirty()) return .blocked;
        if (s.sync_failed or s.project.state.blocks.len == 0) return .remove_only;
        return .ready;
    }
    fn unlink(s: *Desk, link: Link) !void {
        const entry = s.bank.find(link.id) orelse return;
        if (!entry.has(link.key.items())) return;
        try s.bank.change(link.id, entry.name, entry.data, link.key);
        if (link.id == s.project.id and s.bank.find(link.id) == null) s.sync_failed = false;
    }
    fn needsPublication(s: *const Desk, project: *const files.Project) !bool {
        const entry = s.bank.find(project.id) orelse return false;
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
            error.PlaceCursorInsideBlock => "Place the cursor inside the selected block.",
            error.TakeTooLong => std.fmt.comptimePrint("The take must fit within {d} seconds. Move the cursor earlier.", .{mix.limit / mix.rate}),
            error.UnreadableBank => "Cannot read the sound bank. Assignments are protected.",
            error.SaveAndReopen => "Save and reopen to clear unused recordings.",
            error.TooManyBlocks => std.fmt.comptimePrint("All {d} blocks are in use.", .{mix.capacity}),
            error.EmptyMix => "The mix is silent. Check mute, solo and gain.",
            error.SomeSoundsUnreadable => "Some sessions could not be read. Their files are unchanged.",
            else => @errorName(err),
        };
        s.say("{s}", .{message});
        s.warning = true;
        s.ttl = 8;
    }
    fn block(s: *Desk) ?*mix.Block {
        const i = s.selected orelse return null;
        return &s.project.state.blocks.slice()[i];
    }
    fn choose(s: *Desk, i: usize) void {
        s.selected = i;
        s.track = s.block().?.track;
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
        } else s.say("Recorded {d:.2} s on track {d}", .{ f(n) / mix.rate, s.track + 1 });
    }
    fn insert(s: *Desk, data: []f32) !void {
        errdefer a.free(data);
        const before = s.project.state;
        try s.project.add(data, s.cursor, s.track);
        s.project.change(&before);
        s.last();
        s.fit();
        s.tab = .arrange;
    }
    fn transport(s: *Desk, record: bool, only: bool) !void {
        s.stop();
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
            s.tab = .arrange;
            s.detail = .{};
        }
    }
    fn checkName(s: *const Desk, name: []const u8, copy: bool) !void {
        for (s.library.list.items) |*item| {
            if ((copy or item.id != s.project.id) and std.ascii.eqlIgnoreCase(item.name.items(), name)) return error.DuplicateName;
        }
    }
    fn save(s: *Desk, name: mix.Name, copy: bool) !void {
        s.stop();
        const p = &s.project;
        try s.checkName(name.items(), copy);
        const linked = !copy and s.bank.find(p.id) != null;
        const data = if (linked) try p.renderForPublication() else &.{};
        defer a.free(data);
        const before = p.state;
        p.state.name = name;
        p.save(s.bank.root, copy) catch |err| {
            p.state.name = before.name;
            return err;
        };
        p.change(&before);
        s.refresh();
        if (linked) {
            s.sync_failed = true;
            try s.bank.change(p.id, p.state.name, data, null);
        }
        s.sync_failed = false;
        s.say("Saved {s}", .{p.state.name.items()});
    }
    fn askName(s: *Desk, copy: bool) void {
        s.after_name = null;
        s.modal = if (copy) .copy else .name;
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
        s.modal = null;
        if (dest == .close or dest == .quit) {
            s.open = false;
            s.quit = dest == .quit;
            if (!s.dirty()) return;
        }
        var project = if (dest == .load) try files.Project.load(s.bank.root, dest.load) else files.Project{};
        errdefer project.deinit();
        const pending = try s.needsPublication(&project);
        if (s.clipboard) |*clip| clip.detach(&s.project);
        s.project.deinit();
        s.project = project;
        s.nudged = null;
        for (&s.waves) |*wave| wave.key = null;
        s.sync_failed = pending;
        s.cursor = 0;
        s.track = 0;
        s.last();
        s.fit();
        s.ttl = 0;
        if (dest != .load or s.tab != .assign) s.tab = .arrange;
    }
    pub fn cancel(s: *Desk) void {
        s.stop();
        if (s.drag != null) s.project.change(&s.before);
        s.drag = null;
        s.typing = null;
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
        switch (c) {
            .dismiss => {
                s.modal = if (s.after_name) |dest| .{ .leave = dest } else null;
                s.after_name = null;
            },
            .close => try s.go(.close, false),
            .new => try s.go(.new, false),
            .load => |id| try s.go(.{ .load = id }, false),
            .save => if (state.name.items().len == 0) s.askName(false) else try s.save(state.name, false),
            .save_copy => if (state.blocks.len > 0) s.askName(true),
            .rename => s.askName(false),
            .apply_text => {
                if (!@import("map_names.zig").validTitle(s.edit.value())) return error.NameRequired;
                const copy = s.modal.? == .copy;
                const name = try mix.Name.fromSlice(s.edit.value());
                if (copy or project.id == 0 or s.after_name != null) {
                    try s.save(name, copy);
                } else {
                    try s.checkName(name.items(), false);
                    const before = state.*;
                    state.name = name;
                    project.change(&before);
                }
                s.modal = null;
                if (s.after_name) |dest| {
                    s.after_name = null;
                    try s.go(dest, true);
                }
            },
            .delete => s.modal = .delete,
            .discard => try s.go(s.modal.?.leave, true),
            .confirm => {
                if (s.modal.? == .unlink) {
                    try s.unlink(s.modal.?.unlink);
                    s.modal = null;
                    s.say("Assignment removed", .{});
                } else if (s.modal.? == .delete) {
                    try files.remove(s.bank, project.id);
                    try s.go(.new, true);
                    s.refresh();
                } else {
                    const dest = s.modal.?.leave;
                    if (state.name.items().len == 0) {
                        s.askName(false);
                        s.after_name = dest;
                        return;
                    }
                    try s.save(state.name, false);
                    try s.go(dest, true);
                }
            },
            .export_wave => {
                const data = try project.renderForPublication();
                defer a.free(data);
                var buf: [64]u8 = undefined;
                s.say("Exported sounds/{s}", .{try files.exportWave(s.bank.root, data, &buf)});
            },
            .tab => |tab| {
                s.tab = tab;
                s.detail = .{};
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
            },
            .undo, .redo => {
                s.stop();
                try project.step(c == .undo);
                s.last();
                s.fit();
            },
            .copy => if (b) |block_ptr| {
                if (s.clipboard) |clip| clip.deinit();
                s.clipboard = .{ .block = block_ptr.* };
                s.say("Block copied", .{});
            },
            .copy_style => if (b) |selected| {
                s.style = selected.style;
                s.say("Style copied", .{});
            },
            .search, .library_search => s.typing = c,
            .clear => {
                s.query = Edit.init(.{ .kind = .name }, "");
                s.detail = .{};
            },
            .clear_library => {
                s.names = Edit.init(.{ .kind = .name }, "");
                s.library_scroll = .{};
            },
            .links => {
                s.links = !s.links;
                s.missing = false;
                s.filter = null;
                s.detail = .{};
            },
            .unlink => |link| {
                s.stop();
                s.modal = .{ .unlink = link };
            },
            .missing => {
                s.links = false;
                s.missing = !s.missing;
                s.detail = .{};
            },
            .group => |group| {
                s.links = false;
                s.filter = group;
                s.detail = .{};
            },
            .hear, .example => {
                s.stop();
                const item = (if (c == .hear) s.bank.find(c.hear) else s.bank.next(s.events.constSlice()[c.example].key.items())) orelse return;
                try io.start(item.data, false, &.{});
                s.mode = .example;
                s.clipped = false;
                s.say("Playing {s}", .{item.name.items()});
            },
            .assign => |i| {
                s.stop();
                const key = s.events.constSlice()[i].key;
                const active = s.bank.assigned(project.id, key.items());
                if (!s.assignmentStatus().allows(active)) return s.say("Save this sound before assigning it", .{});
                if (active) {
                    try s.unlink(.{ .id = project.id, .key = key });
                } else {
                    const data = try project.renderForPublication();
                    defer a.free(data);
                    try s.bank.change(project.id, state.name, data, key);
                }
                s.say("{s}  /  {s}", .{ if (s.bank.assigned(project.id, key.items())) @as([]const u8, "Assigned") else "Removed", s.events.constSlice()[i].label.items() });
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
                        const selected = b orelse return;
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
                            .preset => |preset| selected.style = preset.effect(),
                            .paste_style => selected.style = s.style orelse return,
                            .level => {
                                const data = project.sources.items[selected.source][selected.first..][0..selected.len];
                                selected.style.gain = std.math.clamp(mix.measure(data).correction(), Style.gain_knob.low, Style.gain_knob.high);
                                selected.style.bypass = false;
                            },
                            .trim => {
                                const data = project.sources.items[selected.source];
                                const floor = mix.amp(trim_floor_db);
                                var first: u32 = 0;
                                var end = selected.len;
                                while (first < end and @abs(selected.sample(data, first)) < floor) first += 1;
                                if (first == end) return error.EmptyMix;
                                while (end > first and @abs(selected.sample(data, end - 1)) < floor) end -= 1;
                                const margin = 10 * mix.frames_per_ms;
                                selected.crop(selected.at + (first -| margin), selected.at + @min(selected.len, end + margin));
                            },
                            else => unreachable,
                        }
                    },
                }
                project.change(&before);
                if (resume_preview) try s.transport(false, s.auditioning and s.selected != null);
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
            if ((m == .name or m == .copy) and s.edit.update(mods.shortcutCtrl())) s.run(.apply_text);
            return;
        }
        if (s.typing) |field| {
            const edit = if (field == .search) &s.query else &s.names;
            const before = edit.text.now.bytes;
            if (back or edit.update(mods.shortcutCtrl())) s.typing = null;
            if (!std.mem.eql(u8, before.constSlice(), edit.value())) {
                if (field == .search) s.detail = .{} else s.library_scroll = .{};
            }
            return;
        }
        if (s.drag != null) {
            if (back) s.cancelDrag();
            return;
        }
        if (s.mode != .idle and (pressed(.space) or back or pressed(.r))) return s.stop();
        if (s.mode == .recording) return;
        if (back) return s.run(.close);
        if (pressed(.space)) return s.run(.play);
        if (pressed(.home)) return s.run(.rewind);
        if (!mods.ctrl and pressed(.r)) return s.run(.record);
        if (!mods.ctrl and pressed(.s)) return s.run(.split);
        if (mods.shortcutCtrl() and pressed(.f)) return s.run(if (s.tab == .assign) .search else .library_search);
        const k = input.Input.sampleKeys(mods);
        if (k.contains(.save)) return s.run(if (mods.shift) .save_copy else .save);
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
        const selected = s.block() orelse return;
        s.stop();
        const before = s.project.state;
        const held = Nudge{ .block = s.selected.?, .at = selected.at, .revision = s.project.revision };
        selected.at = if (left) selected.at -| step else @min(mix.limit - selected.len, selected.at + step);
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
        if (list.count != 1) return s.say("Drop one WAV at a time", .{});
        if (s.mode == .recording or s.modal != null or s.drag != null) return;
        s.stop();
        const bytes = try std.fs.cwd().readFileAlloc(a, std.mem.span(list.paths[0]), 128 * 1024 * 1024);
        defer a.free(bytes);
        try s.insert(try io.decode(bytes));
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
            if (replay) s.run(if (s.auditioning and s.selected != null) .audition else .play);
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
        const covered = s.modal != null;
        const click = board.cover(l, p, covered);
        const rec = s.mode == .recording;
        if (s.typing) |field| p.typing = .{ .at = field, .edit = if (field == .search) &s.query else &s.names };
        const top = R(l.left.x, l.bounds.y + 14, l.right.x + l.right.width - l.left.x, 36);
        const state = &s.project.state;
        p.blocked = covered or rec;
        p.text("Sounds", R(top.x, top.y, 142, 36), Size.title, ui.pen);
        const right = top.x + top.width;
        const name = R(top.x + 145, top.y + 5, top.width - 553, 34);
        p.fieldInput(name, "Sound name", state.name.items(), "Untitled sound", .rename);
        if (s.dirty()) p.text("*", R(name.x + name.width + 4, name.y, 22, 36), Size.title, ui.chosen);
        const actions = R(right - 380, top.y, 380, 36);
        p.button(cell(actions, 4, 0), "Undo", if (s.project.undo.items.len != 0) .undo else null, false);
        p.button(cell(actions, 4, 1), "Redo", if (s.project.redo.items.len != 0) .redo else null, false);
        p.button(cell(actions, 4, 2), "Save", .save, s.dirty());
        p.button(cell(actions, 4, 3), "Back", .close, false);
        const y = top.y + 43;
        const bar = R(top.x, y, @min(607, top.width - 274), 34);
        const busy = s.mode != .idle;
        const loaded = state.blocks.len > 0;
        const controls = R(bar.x, y, bar.width - 122, bar.height);
        const record = cell(controls, 5, 0);
        p.button(record, if (rec) "Live" else "Record", if (!busy) .record else null, rec);
        if (p.font != null) rl.drawCircleV(.init(record.x + record.width - 12, y + 17), 5, ui.warn);
        p.button(cell(controls, 5, 1), "Play", if (loaded and !busy) .play else null, s.mode == .playing);
        p.blocked = covered;
        p.button(cell(controls, 5, 2), "Stop", if (busy) .stop else null, busy);
        p.blocked = covered or rec;
        p.button(cell(controls, 5, 3), "Rewind", .rewind, false);
        p.button(cell(controls, 5, 4), "Loop", if (!busy) .loop else null, s.loop);
        p.button(R(controls.x + controls.width + 8, y, 114, bar.height), "Normalize", .normalize, state.normalize);
        var buf: [256]u8 = undefined;
        const x = bar.x + bar.width + 15;
        const t = if (busy and s.mode != .example) s.head else s.cursor;
        p.text(fmt(&buf, "{d:.3} s", .{f(t) / mix.rate}), R(x, y, 98, 34), Size.subject, if (rec) ui.warn else ui.chosen);
        const meter = R(x + 108, y + 10, right - x - 186, 14);
        p.help(meter, "Peak level. If the microphone clips, lower its input level and record again. Normalize cannot repair a clipped take.");
        if (p.font != null) {
            rl.drawRectangleRec(meter, ui.soft_fill);
            const level = std.math.clamp(1 + mix.db(s.peak) / 60, 0, 1);
            rl.drawRectangleRec(R(meter.x, meter.y, meter.width * level, meter.height), if (s.clipped) ui.warn else if (s.peak > 0.71) ui.chosen else ui.moss_ink);
            for (1..10) |i| rl.drawRectangleRec(R(meter.x + meter.width * f(i) / 10, meter.y, 1, meter.height), ui.forest);
        }
        p.text(if (s.clipped) "CLIP" else if (s.peak < 0.001) "– dB" else fmt(&buf, "{d:.0} dB", .{mix.db(s.peak)}), R(right - 68, y, 68, 34), Size.body, if (s.clipped) ui.warn else ui.pen);
        s.paintLibrary(p, l.left);
        const tabs = R(l.right.x, l.right.y, l.right.width, 35);
        const pages = std.enums.values(Tab);
        for (pages, 0..) |tab, i| p.button(cell(tabs, pages.len, i), ui.tagTitle(tab), .{ .tab = tab }, s.tab == tab);
        const body = offset(l.right, 45);
        switch (s.tab) {
            .arrange => s.arrange(p, body),
            .effects => s.effects(p, body),
            .assign => s.assignments(p, body),
        }
        if (!covered) {
            const footer = board.commandRow(l);
            const hint: []const u8 = if (rec) "Recording dry input. Use headphones for overdubs. Stop keeps the take." else if (s.tab == .assign) "Select a saved sound, then assign it to one or more events." else if (s.tab == .effects) "Effects apply to the selected block. Copy a style to reuse these settings." else if (!loaded) "Choose a track and record, or drop a WAV file here." else "Drag a block to move it or drag either end to trim. Scroll to zoom.";
            p.text(if (s.ttl > 0) s.notice[0..s.notice_len] else hint, footer, Size.body, if (s.ttl > 0 and s.warning) ui.warn else ui.muted);
        }
        board.uncover(p, covered, click);
        if (s.modal) |m| {
            if (p.font != null) ui.dim(p.view);
            const problem_text = if (s.ttl > 0 and s.warning) s.notice[0..s.notice_len] else null;
            if (m == .name or m == .copy) return board.paintEdit(&s.edit, p, l, if (m == .name) "Sound name" else "Name the copy", problem_text);
            const panel = l.modal(625, 222);
            p.panel(panel);
            if (m == .unlink) {
                const link = m.unlink;
                const entry = s.bank.find(link.id) orelse return;
                p.text("Remove assignment?", board.modalRow(panel, 16, 36), Size.dialog, ui.pen);
                p.text(entry.name.items(), board.modalRow(panel, 57, 28), Size.section, ui.chosen);
                p.text(problem_text orelse link.key.items(), board.modalRow(panel, 93, 28), Size.body, ui.muted);
                p.text("The local session and other assignments stay in place.", board.modalRow(panel, 122, 28), Size.body, ui.muted);
                const row = board.modalRow(panel, 164, 36);
                p.button(cell(row, 3, 0), "Cancel", .dismiss, false);
                p.button(cell(row, 3, 2), "Remove", .confirm, false);
                return;
            }
            const del = m == .delete;
            p.text(if (del) "Delete this sound?" else "Save changes?", board.modalRow(panel, 16, 36), Size.dialog, ui.pen);
            p.text(if (del) s.project.saved.name.items() else if (state.name.items().len > 0) state.name.items() else "Untitled sound", board.modalRow(panel, 57, 28), Size.section, ui.chosen);
            p.paragraph(board.modalRow(panel, 93, 60), problem_text orelse if (del) "This removes the local session, unsaved edits and all its assignments. You can’t undo this." else "Discarding loses all changes since the last save.", Size.body, 2);
            const row = board.modalRow(panel, 164, 36);
            p.button(cell(row, 3, 0), "Cancel", .dismiss, false);
            if (!del) p.button(cell(row, 3, 1), "Discard", .discard, false);
            p.button(cell(row, 3, 2), if (del) "Delete sound" else "Save", .confirm, !del);
        }
    }
    fn paintLibrary(s: *Desk, p: *Pass, box: Box) void {
        p.text("Library", R(box.x, box.y, box.width - 88, 34), Size.section, ui.pen);
        p.button(R(box.x + box.width - 80, box.y, 80, 34), "New", .new, false);
        searchBox(p, rowAt(box, 48, 34), s.names.value(), "Find a sound", .library_search, .clear_library);
        const view = R(box.x, box.y + 88, box.width, box.height - 176);
        const items = s.library.list.items;
        const query = s.names.value();
        const pitch = 40;
        var count = items.len;
        if (query.len != 0) {
            for (items) |*item| if (!matches(item.name.items(), query)) {
                count -= 1;
            };
        }
        s.library_scroll.begin(p, view, f(count) * pitch);
        const scroll = s.library_scroll.offset;
        const first: usize = if (query.len == 0) @intFromFloat(@min(f(count), scroll / pitch)) else 0;
        var y = view.y - scroll + f(first) * pitch;
        if (count == 0) p.paragraph(rowAt(view, 6, 90), if (items.len == 0) "Saved sounds appear here." else "No matching sounds.", Size.body, 3);
        for (items[first..]) |*item| {
            if (y >= view.y + view.height) break;
            if (query.len != 0 and !matches(item.name.items(), query)) continue;
            const row = R(view.x, y, view.width - 14, 35);
            y += pitch;
            if (row.y + row.height <= view.y) continue;
            p.button(row, item.name.items(), .{ .load = item.id }, item.id == s.project.id);
            if (p.font != null and s.bank.find(item.id) != null) rl.drawRectangleRec(R(row.x, row.y, 4, row.height), ui.moss_ink);
        }
        p.unclip();
        p.button(rowAt(box, box.height - 79, 34), "Save a copy", if (s.project.state.blocks.len > 0) .save_copy else null, false);
        const bottom = rowAt(box, box.height - 38, 34);
        p.button(cell(bottom, 2, 0), "Export WAV", if (s.project.state.blocks.len > 0) .export_wave else null, false);
        p.button(cell(bottom, 2, 1), "Delete", if (s.project.id != 0) .delete else null, false);
    }
    fn slide(s: *Desk, p: *Pass, row: Box, slider: Slider, label: []const u8, unit: []const u8, range: ui.Range, value: f32) ?f32 {
        var buf: [32]u8 = undefined;
        const held = s.drag != null and s.drag.? == .knob and std.meta.eql(s.drag.?.knob, slider);
        const shown = if (range.step == 1) fmt(&buf, "{d:.0}", .{value}) else fmt(&buf, "{d:.1}", .{value});
        var caption: [48]u8 = undefined;
        const title = if (unit.len == 0) label else fmt(&caption, "{s}  {s}", .{ label, unit });
        p.help(row, slider.tip());
        if (p.slider(row, title, shown, range, value, held, false)) |new| {
            if (!held) {
                s.before = s.project.state;
                s.drag = .{ .knob = slider };
            }
            return new;
        }
        return null;
    }
    fn arrange(s: *Desk, p: *Pass, box: Box) void {
        const state = &s.project.state;
        const b = s.block();
        const row = rowAt(box, 0, 32);
        const tools = [_]Command{ .split, .copy, .paste, .remove, .reverse, .trim, .level };
        for (tools, 0..) |op, i| {
            const enabled = if (op == .paste) s.clipboard != null else b != null;
            p.button(cell(row, tools.len, i), ui.tagTitle(std.meta.activeTag(op)), if (enabled) op else null, op == .reverse and b != null and b.?.reverse);
        }
        const chart = R(box.x, box.y + 42, box.width, box.height - 133);
        s.timeline(p, chart);
        const gains = rowAt(box, box.height - 82, 34);
        const range = ui.Range{ .lo = mix.min_gain, .hi = mix.max_gain, .step = 0.5 };
        var buf: [96]u8 = undefined;
        const lane = &state.lanes[s.track];
        if (s.slide(p, cell(gains, 2, 0), .{ .track = s.track }, fmt(&buf, "Track {d} dB", .{s.track + 1}), "", range, lane.gain)) |v| lane.gain = v;
        if (s.slide(p, cell(gains, 2, 1), .master, "Master dB", "", range, state.gain)) |v| state.gain = v;
        const bottom = rowAt(box, box.height - 40, 34);
        const buttons = R(bottom.x + bottom.width - 162, bottom.y, 162, 34);
        const has_blocks = state.blocks.len != 0;
        p.button(R(bottom.x, bottom.y, 34, 34), "<", if (has_blocks) .previous else null, false);
        p.button(R(bottom.x + 38, bottom.y, 34, 34), ">", if (has_blocks) .next else null, false);
        p.button(R(buttons.x - 98, bottom.y, 90, 34), "To start", if (b != null) .align_start else null, false);
        p.button(cell(buttons, 3, 0), "-", .zoom_out, false);
        p.button(cell(buttons, 3, 1), "Fit", .fit, false);
        p.button(cell(buttons, 3, 2), "+", .zoom_in, false);
        const text = if (b) |block_ptr| fmt(&buf, "Block {d}    {d:.3} – {d:.3} s", .{ s.selected.? + 1, f(block_ptr.at) / mix.rate, f(block_ptr.end()) / mix.rate }) else fmt(&buf, "Track {d}    /    {d} blocks    /    {d:.2} s", .{ s.track + 1, state.blocks.len, f(state.duration()) / mix.rate });
        p.text(text, R(bottom.x + 82, bottom.y, bottom.width - 348, 34), Size.body, ui.muted);
    }

    fn timeline(s: *Desk, p: *Pass, box: Box) void {
        const wave = R(box.x + 125, box.y, box.width - 125, box.height);
        p.help(rowAt(wave, 0, 28), "Drag along the ruler to set where playback, recording and paste begin.");
        const top = box.y + 28;
        const step = (box.height - 28) / mix.tracks;
        const mouse = p.pointer;
        const ratio = std.math.clamp((mouse.x - wave.x) / wave.width, 0, 1);
        if (p.hit(wave) and p.wheel != 0 and s.drag == null) {
            if (control.shiftDown()) s.origin = @min(mix.limit - s.span, mix.frames(f(s.origin) - p.wheel * f(s.span) * 0.17)) else s.zoom(if (p.wheel > 0) 0.7 else 1.43, ratio);
        }
        const at = s.origin + mix.frames(ratio * f(s.span));
        const lane: u8 = @intFromFloat(std.math.clamp(@floor((mouse.y - top) / step), 0, mix.tracks - 1));
        const blocks = s.project.state.blocks.slice();
        var buf: [48]u8 = undefined;
        p.text("Tracks", R(box.x, box.y, 120, 26), Size.body, ui.muted);
        for (s.project.state.lanes, 0..) |track, i| {
            const y = top + step * f(i);
            const id: u8 = @intCast(i);
            p.button(R(box.x, y, 43, step - 4), fmt(&buf, "{d}", .{i + 1}), .{ .track = id }, i == s.track);
            p.button(R(box.x + 47, y, 34, step - 4), "M", .{ .mute = id }, track.mute);
            p.button(R(box.x + 85, y, 34, step - 4), "S", .{ .solo = id }, track.solo);
            if (p.font != null) rl.drawRectangleRec(R(wave.x, y, wave.width, step - 4), if (s.track == i) ui.row_fill else ui.forest);
        }
        p.clip(wave);
        defer p.unclip();
        const scale = wave.width / f(s.span);
        if (p.font != null) {
            for (0..6) |i| {
                const x = wave.x + wave.width * f(i) / 6;
                p.text(fmt(&buf, "{d:.2}", .{(f(s.origin) + f(s.span) * f(i) / 6) / mix.rate}), R(x + 3, wave.y, wave.width / 6 - 5, 24), Size.caption, ui.muted);
                rl.drawRectangleRec(R(x, top, 1, wave.height - 28), ui.tile);
            }
        }
        var hit: ?usize = null;
        for (blocks, 0..) |block_value, i| {
            if (block_value.end() < s.origin or block_value.at > s.origin + s.span) continue;
            const rect = R(wave.x + (f(block_value.at) - f(s.origin)) * scale, top + step * f(block_value.track), @max(3, f(block_value.len) * scale), step - 4);
            if (p.hit(rect)) hit = i;
            if (p.font != null) {
                const active = s.selected == i;
                rl.drawRectangleRec(rect, if (active) ui.chosen else if (s.project.state.audible(block_value.track)) ui.moss_ink else ui.rule);
                s.waves[i].draw(rect, wave, block_value, s.project.sources.items[block_value.source]);
                if (active and rect.width > 17) {
                    for ([_]f32{ rect.x + 3, rect.x + rect.width - 6 }) |x| rl.drawRectangleRec(R(x, rect.y + 4, 3, rect.height - 8), ui.forest);
                }
            }
        }
        const rec = s.mode == .recording;
        if (p.font != null and rec and s.head > s.start) {
            const rect = R(wave.x + (f(s.start) - f(s.origin)) * scale, top + step * f(s.track), @max(1, f(s.head - s.start) * scale), step - 4);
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
                const edge = @min(8, f(b.len) * scale * 0.25);
                s.drag = .{ .block = .{ .index = i, .origin = at, .kind = if (f(at -| b.at) * scale < edge) .left else if (f(b.end() -| at) * scale < edge) .right else .move } };
            } else {
                if (mouse.y >= top) {
                    if (s.track != lane) s.selected = null;
                    s.track = lane;
                }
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
                switch (grab.kind) {
                    .move => {
                        b.at = @intCast(std.math.clamp(old.at + delta, 0, mix.limit - old.len));
                        b.track = lane;
                        s.track = lane;
                        s.cursor = at;
                    },
                    .left => {
                        const available = if (old.reverse) s.project.sources.items[old.source].len - old.first - old.len else old.first;
                        const start: u32 = @intCast(std.math.clamp(old.at + delta, @as(i64, old.at) - @as(i64, @intCast(@min(available, old.at))), old.end() - 1));
                        if (!old.reverse) b.first = @intCast(@as(i64, old.first) + start - old.at);
                        b.at = start;
                        b.len = old.end() - start;
                        s.cursor = start;
                    },
                    .right => {
                        const len = if (old.reverse) old.first + old.len else s.project.sources.items[old.source].len - old.first;
                        b.len = @intCast(std.math.clamp(old.len + delta, 1, @as(i64, @intCast(@min(len, mix.limit - old.at)))));
                        if (old.reverse) b.first = old.first + old.len - b.len;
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
            if (blocks.len == 0 and !rec) p.centered("Record or drop a WAV", R(wave.x, top + step * f(s.track), wave.width, step - 4), Size.body, ui.pen);
        }
    }
    fn effects(s: *Desk, p: *Pass, box: Box) void {
        const b = s.block() orelse return p.paragraph(rowAt(box, 22, 100), "Select a block in Arrange to shape its sound.", Size.section, 2);
        const header = rowAt(box, 0, 34);
        var buf: [80]u8 = undefined;
        p.text(fmt(&buf, "Block {d}", .{s.selected.? + 1}), cell(header, 5, 0), Size.section, ui.chosen);
        p.button(cell(header, 5, 1), "Audition", .audition, s.mode == .playing and s.auditioning);
        p.button(cell(header, 5, 2), "Bypass", .bypass, b.style.bypass);
        p.button(cell(header, 5, 3), "Copy style", .copy_style, false);
        p.button(cell(header, 5, 4), "Paste style", if (s.style != null) .paste_style else null, false);
        const presets = std.enums.values(Preset);
        for (presets, 0..) |preset, i| p.button(cell(rowAt(box, 43, 34), presets.len, i), ui.tagTitle(preset), .{ .preset = preset }, std.meta.eql(b.style, preset.effect()));
        const view = offset(box, 90);
        const pitch = 36;
        s.detail.begin(p, view, Style.knobs.len * pitch);
        defer p.unclip();
        for (Style.knobs, 0..) |knob, i| {
            const row = R(view.x, view.y + f(i) * pitch - s.detail.offset, view.width - 22, pitch - 2);
            if (s.slide(p, row, .{ .effect = knob.key }, knob.label, knob.unit, .{ .lo = knob.low, .hi = knob.high, .step = knob.step }, knob.get(&b.style))) |v| {
                knob.set(&b.style, v);
                b.style.bypass = false;
            }
        }
    }
    fn linkShown(s: *const Desk, name: []const u8, key: []const u8) bool {
        return matches(name, s.query.value()) or matches(key, s.query.value());
    }
    const DetailRow = struct {
        const pitch = 59;
        box: Box,

        fn at(s: *const Desk, view: Box, i: usize) DetailRow {
            return .{ .box = R(view.x, view.y + f(i) * pitch - s.detail.offset, view.width - 16, pitch - 5) };
        }
        fn paint(row: DetailRow, p: *Pass, title: []const u8, note: []const u8, active: bool) void {
            if (p.font != null) rl.drawRectangleRec(row.box, if (active) ui.row_fill else ui.tile);
            const line = R(row.box.x + 10, row.box.y + 2, row.box.width - 248, 26);
            p.text(title, line, Size.subject, if (active) ui.chosen else ui.pen);
            p.text(note, R(line.x, row.box.y + 28, line.width, 23), Size.small, ui.muted);
        }
        fn action(row: DetailRow, i: usize) Box {
            return cell(R(row.box.x + row.box.width - 230, row.box.y + 9, 222, 36), 2, i);
        }
    };
    fn paintLinks(s: *Desk, p: *Pass, summary: Box, view: Box) void {
        var n: usize = 0;
        for (s.bank.entries.items) |entry| for (entry.keys) |*key| {
            if (s.linkShown(entry.name.items(), key.items())) n += 1;
        };
        var buf: [96]u8 = undefined;
        p.text(fmt(&buf, "{d} assignments across all maps", .{n}), summary, Size.body, ui.muted);
        s.detail.begin(p, view, f(n) * DetailRow.pitch);
        defer p.unclip();
        var i: usize = 0;
        for (s.bank.entries.items) |entry| for (entry.keys) |*key| {
            if (!s.linkShown(entry.name.items(), key.items())) continue;
            const row = DetailRow.at(s, view, i);
            i += 1;
            if (!p.visible(row.box)) continue;
            row.paint(p, entry.name.items(), key.items(), false);
            p.button(row.action(0), "Play", .{ .hear = entry.id }, false);
            p.button(row.action(1), "Remove", .{ .unlink = .{ .id = entry.id, .key = key.* } }, false);
        };
    }
    fn assignments(s: *Desk, p: *Pass, box: Box) void {
        const groups = std.enums.values(bank_mod.Group);
        const bar = rowAt(box, 4, 33);
        searchBox(p, R(bar.x, bar.y, bar.width - 175, 33), s.query.value(), if (s.links) "Find a sound or event key" else "Find an event or line", .search, .clear);
        p.toggle(R(bar.x + bar.width - 166, bar.y, 166, 33), "Unassigned", .missing, s.missing);
        const columns = 5;
        const pitch = 37;
        const top = 41;
        const links_index = groups.len + 1;
        for (0..links_index + 1) |i| {
            const button = ui.gridCell(rowAt(box, top, 32), pitch, board.gutter, columns, i);
            if (i == links_index) {
                p.button(button, "Links", .links, s.links);
                continue;
            }
            const group = if (i == 0) null else groups[i - 1];
            p.button(button, if (group) |g| ui.tagTitle(g) else "All", .{ .group = group }, !s.links and s.filter == group);
        }
        const summary_y = top + f(ui.gridRows(links_index + 1, columns)) * pitch + 1;
        const summary = rowAt(box, summary_y, 28);
        const view = offset(box, summary_y + 33);
        if (s.links) return s.paintLinks(p, summary, view);
        var indices = std.BoundedArray(usize, (bank_mod.Catalog{}).capacity()){};
        var assigned: usize = 0;
        for (s.events.constSlice(), 0..) |*event, i| {
            if (s.filter != null and s.filter != event.group) continue;
            if (!matches(event.label.items(), s.query.value()) and !matches(@tagName(event.group), s.query.value())) continue;
            if (s.bank.variations(event.key.items()).len != 0) {
                if (s.missing) continue;
                assigned += 1;
            }
            indices.appendAssumeCapacity(i);
        }
        var buf: [256]u8 = undefined;
        const status = s.assignmentStatus();
        const ready = status == .ready;
        p.text(if (!ready) "Save a sound to assign it. You can still preview existing variations." else fmt(&buf, "{d} events    /    {d} assigned    /    {s}", .{ indices.len, assigned, s.project.state.name.items() }), summary, Size.body, if (!ready) ui.chosen else ui.muted);
        if (indices.len == 0) p.text(if (s.filter == .voices) "No matching lines. Save the map and add dialogue in Script." else "No matching events.", rowAt(view, 10, 35), Size.body, ui.muted);
        s.detail.begin(p, view, f(indices.len) * DetailRow.pitch);
        defer p.unclip();
        for (indices.constSlice(), 0..) |i, k| {
            const event = &s.events.constSlice()[i];
            const row = DetailRow.at(s, view, k);
            if (!p.visible(row.box)) continue;
            const key = event.key.items();
            const variations = s.bank.variations(key);
            const n = variations.len;
            const active = for (variations) |index| {
                if (s.bank.entries.items[index].id == s.project.id) break true;
            } else false;
            var names = std.BoundedArray(u8, 256){};
            names.appendSliceAssumeCapacity(ui.tagTitle(event.group));
            for (variations) |index| {
                const entry = &s.bank.entries.items[index];
                names.appendSlice("  /  ") catch break;
                names.appendSlice(entry.name.items()) catch break;
            }
            row.paint(p, event.label.items(), names.constSlice(), active);
            p.button(row.action(0), if (n == 0) "Empty" else fmt(&buf, "Play  {d}", .{n}), if (n > 0) .{ .example = i } else null, false);
            p.button(row.action(1), if (active) "Unassign" else "Assign", if (status.allows(active)) .{ .assign = i } else null, active);
        }
    }
};

fn offset(box: Box, dy: f32) Box {
    return R(box.x, box.y + dy, box.width, box.height - dy);
}
fn rowAt(box: Box, y: f32, h: f32) Box {
    return R(box.x, box.y + y, box.width, h);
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
    const Key = struct { source: u16, first: u32, len: u32, reverse: bool, x: f32, width: f32, left: f32, right: f32 };
    key: ?Key = null,
    peaks: std.BoundedArray(f32, board.max_width) = .{},

    fn update(w: *Waveform, rect: Box, wave: Box, b: mix.Block, data: mix.Samples) void {
        const key = Key{
            .source = b.source,
            .first = b.first,
            .len = b.len,
            .reverse = b.reverse,
            .x = rect.x,
            .width = rect.width,
            .left = @max(wave.x, rect.x),
            .right = @min(wave.x + wave.width, rect.x + rect.width),
        };
        if (w.key) |old| if (std.meta.eql(old, key)) return;
        w.key = key;
        w.peaks.len = 0;
        var x = key.left;
        const scale = f(b.len) / rect.width;
        while (x < key.right) : (x += 1) {
            const start = @min(b.len - 1, mix.frames((x - rect.x) * scale));
            const end = @min(b.len, @max(start + 1, mix.frames((x + 1 - rect.x) * scale)));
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
    try s.go(.new, true);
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
    for (Style.knobs) |knob| {
        const slider = Slider{ .effect = knob.key };
        const range = ui.Range{ .lo = knob.low, .hi = knob.high, .step = knob.step };
        hover.message.len = 0;
        p.clip(R(10, 40, 380, 100));
        _ = s.slide(&p, box, slider, knob.label, knob.unit, range, knob.low);
        try std.testing.expectEqual(0, hover.message.len);
        p.unclip();
        _ = s.slide(&p, box, slider, knob.label, knob.unit, range, knob.low);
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
    const box = R(0, 0, 300, 336);
    var p = Pass{ .view = view, .pointer = .init(20, 92), .click = true, .menu = .{ .mouse_pressed = true } };
    s.library_scroll.offset = 195 * 40 + 24.5;
    s.paintLibrary(&p, box);
    try std.testing.expectEqual(196, p.command.?.load);
    p.command = null;
    p.pointer.y = 240;
    s.paintLibrary(&p, box);
    try std.testing.expectEqual(200, p.command.?.load);
    p.command = null;
    s.names = Edit.init(.{ .kind = .name }, "drum");
    s.paintLibrary(&p, box);
    try std.testing.expectEqual(199, p.command.?.load);
}

test "sound desk copies blocks and styles between sessions, saves variations and confirms deletion" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try Desk.create(&bank);
    defer s.destroy();
    s.events = bank_mod.catalog("test_sound", &.{});
    try s.insert(try a.dupe(f32, &.{ 0.1, -0.5, 0.25, -0.2 }));
    try s.apply(.{ .preset = .radio });
    try s.apply(.copy_style);
    try s.apply(.copy);
    try s.apply(.new);
    try std.testing.expect(s.modal.? == .leave);
    try s.apply(.confirm);
    try std.testing.expect(s.modal.? == .name);
    s.edit = Edit.init(.{ .kind = .name }, "test_whisper");
    try s.apply(.apply_text);
    try std.testing.expect(s.project.id == 0 and s.library.list.items.len == 1);
    try s.apply(.{ .track = 2 });
    try s.apply(.paste);
    try std.testing.expectEqual(@as(u8, 2), s.block().?.track);
    try s.apply(.{ .preset = .dry });
    try s.apply(.paste_style);
    try std.testing.expectEqual(Preset.radio.effect(), s.block().?.style);
    try s.apply(.normalize);
    try s.apply(.save);
    s.edit = Edit.init(.{ .kind = .name }, "test_second");
    try s.apply(.apply_text);
    const id = s.project.id;
    try s.apply(.{ .assign = 0 });
    try std.testing.expect(bank.assigned(id, "footstep"));
    try s.apply(.reverse);
    try s.apply(.save);
    try std.testing.expect(!s.dirty());
    const expected = try mix.render(&s.project.state, s.project.sources.items, null);
    defer a.free(expected);
    for (expected) |*v| v.* = mix.readPcm(mix.pcmSample(v.*));
    try std.testing.expectEqualSlices(f32, expected, bank.find(id).?.data);
    try s.apply(.delete);
    try s.apply(.dismiss);
    try std.testing.expect(bank.find(id) != null);
    try s.apply(.delete);
    try tmp.dir.rename("sounds", "backup");
    try std.testing.expectError(error.FileNotFound, s.apply(.confirm));
    try std.testing.expect(bank.assigned(id, "footstep"));
    try tmp.dir.deleteDir("sounds");
    try tmp.dir.rename("backup", "sounds");
    const bank_path = bank_mod.checkout_path;
    try tmp.dir.rename(bank_path, "saved.bank");
    try tmp.dir.makeDir(bank_path);
    if (s.apply(.confirm)) |_| return error.UnexpectedPublication else |_| {}
    var restored = try files.Project.load(tmp.dir, id);
    defer restored.deinit();
    try std.testing.expect(restored.state.same(&s.project.state));
    try std.testing.expect(bank.assigned(id, "footstep"));
    try tmp.dir.deleteDir(bank_path);
    try tmp.dir.rename("saved.bank", bank_path);
    try s.apply(.confirm);
    try std.testing.expect(bank.find(id) == null and s.library.list.items.len == 1);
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
    try s.go(.new, true);
    s.cursor = mix.limit;
    try std.testing.expectError(error.TakeTooLong, s.apply(.paste));
    try s.go(.new, true);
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
    const s = try Desk.create(&bank);
    defer s.destroy();
    s.project.state.name = try mix.Name.fromSlice("edited");
    try s.insert(try a.dupe(f32, &.{0.25}));
    const take = try a.dupe(f32, &.{ 0.75, 0.5 });
    try s.insert(take);
    try s.apply(.copy);
    try s.apply(.undo);
    try s.apply(.save);
    try s.go(.{ .load = s.project.id }, false);
    try std.testing.expectEqual(1, s.project.sources.items.len);
    try s.apply(.paste);
    try std.testing.expectEqual(2, s.project.sources.items.len);
    try std.testing.expect(s.project.sources.items[s.block().?.source].ptr == take.ptr);
}

test "a failed sound copy keeps the original name and redo history" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try Desk.create(&bank);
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
    try s.apply(.save_copy);
    s.edit = Edit.init(.{ .kind = .name }, "copy");
    if (s.apply(.apply_text)) |_| return error.UnexpectedPublication else |_| {}
    try s.apply(.dismiss);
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
    const s = try Desk.create(&bank);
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

test "a sound name stays saved when publishing its assignments needs a retry" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try Desk.create(&bank);
    defer s.destroy();
    s.events = bank_mod.catalog("test_sound", &.{});
    try s.insert(try a.dupe(f32, &.{ 0.1, -0.5, 0.25 }));
    try s.apply(.save);
    s.edit = Edit.init(.{ .kind = .name }, "original");
    try s.apply(.apply_text);
    const id = s.project.id;
    try s.apply(.{ .assign = 0 });
    try s.apply(.undo);
    try s.apply(.new);
    try s.apply(.confirm);
    s.edit = Edit.init(.{ .kind = .name }, "renamed");
    bank.blocked = true;
    try std.testing.expectError(error.UnreadableBank, s.apply(.apply_text));
    try std.testing.expect(s.dirty() and !s.project.dirty());
    try std.testing.expectEqualStrings("renamed", s.project.state.name.items());
    try std.testing.expectEqualStrings("renamed", s.library.list.items[0].name.items());
    try std.testing.expectEqualStrings("original", bank.find(id).?.name.items());
    bank.blocked = false;
    try s.apply(.apply_text);
    try std.testing.expectEqualStrings("renamed", bank.find(id).?.name.items());
    try std.testing.expectEqual(@as(u64, 0), s.project.id);
}

test "reopening an assigned session detects a missed publication until retry or unlink" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try Desk.create(&bank);
    defer s.destroy();
    s.events = bank_mod.catalog("test_sound", &.{});
    try s.insert(try a.dupe(f32, &.{ 0, -0.5, 0.25, 0 }));
    s.project.state.name = try mix.Name.fromSlice("original");
    try s.apply(.save);
    const id = s.project.id;
    try s.apply(.{ .assign = 0 });
    try s.apply(.reverse);
    bank.blocked = true;
    try std.testing.expectError(error.UnreadableBank, s.apply(.save));
    bank.blocked = false;
    try s.apply(.new);
    try s.apply(.discard);
    try s.apply(.{ .load = id });
    try std.testing.expect(s.dirty() and !s.project.dirty() and s.block().?.reverse);
    try s.apply(.{ .assign = 1 });
    try std.testing.expect(!bank.assigned(id, s.events.constSlice()[1].key.items()));
    try s.apply(.save);
    try s.apply(.{ .load = id });
    try std.testing.expect(!s.dirty());

    bank.blocked = true;
    try std.testing.expectError(error.UnreadableBank, s.save(try mix.Name.fromSlice("renamed"), false));
    bank.blocked = false;
    try s.go(.{ .load = id }, true);
    try std.testing.expect(s.dirty() and !s.project.dirty());
    try s.apply(.{ .unlink = .{ .id = id, .key = s.events.constSlice()[0].key } });
    try s.apply(.confirm);
    try std.testing.expect(!s.dirty() and bank.find(id) == null);
}

test "silent output cannot be published but a legacy silent assignment can be removed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const s = try Desk.create(&bank);
    defer s.destroy();
    s.events = bank_mod.catalog("test_sound", &.{});
    try s.insert(try a.dupe(f32, &.{ 0, 0.000001, 0 }));
    s.project.state.name = try mix.Name.fromSlice("test_quiet");
    try s.apply(.save);
    const id = s.project.id;
    try std.testing.expectError(error.EmptyMix, s.apply(.{ .assign = 0 }));
    try std.testing.expectError(error.EmptyMix, s.apply(.export_wave));
    try bank.change(id, s.project.state.name, &.{0}, s.events.constSlice()[0].key);
    try s.go(.{ .load = id }, true);
    try std.testing.expect(s.dirty());
    try std.testing.expectError(error.EmptyMix, s.apply(.save));
    try s.apply(.{ .assign = 0 });
    try std.testing.expect(!s.dirty() and bank.find(id) == null);
}

test "a track gain drag stays on the original slider when crossing the master control" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    const box = R(0, 0, 900, 500);
    const gains = rowAt(box, box.height - 82, 34);
    const track = Pass.sliderTrack(cell(gains, 2, 0));
    const master = Pass.sliderTrack(cell(gains, 2, 1));
    var p = Pass{ .view = hud.View.fromPixels(.init(1000, 720)), .pointer = .init(track.x, track.y), .click = true, .menu = .{ .mouse_down = true } };
    s.arrange(&p, box);
    try std.testing.expectEqual(mix.min_gain, s.project.state.lanes[s.track].gain);
    p.click = false;
    p.pointer = .init(master.x, master.y);
    s.arrange(&p, box);
    try std.testing.expectEqual(mix.max_gain, s.project.state.lanes[s.track].gain);
    try std.testing.expectEqual(0, s.project.state.gain);
    s.cancelDrag();
    try std.testing.expectEqual(0, s.project.state.lanes[s.track].gain);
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
    const box = R(0, 0, 605, 328);
    var p = Pass{ .view = hud.View.fromPixels(.init(1000, 720)), .pointer = .init(125, 43), .click = true, .menu = .{ .mouse_pressed = true, .mouse_down = true } };
    s.timeline(&p, box);
    p.click = false;
    p.pointer = .init(245, 150);
    s.timeline(&p, box);
    s.cancel();
    try std.testing.expect(s.block().?.at == 1200 and s.block().?.first == 0 and s.block().?.len == 3600);
    try s.apply(.undo);
    try std.testing.expect(s.block().?.len == 4800);
    s.span = 4800;
    p.pointer = .init(604, 43);
    p.click = true;
    s.timeline(&p, box);
    p.click = false;
    p.pointer = .init(484, 43);
    s.timeline(&p, box);
    s.cancel();
    try std.testing.expect(s.block().?.first == 1200 and s.block().?.len == 3600);
    p.pointer = .init(245, 43);
    p.click = true;
    s.timeline(&p, box);
    p.click = false;
    p.pointer = .init(275, 150);
    s.timeline(&p, box);
    try std.testing.expectEqual(2, s.track);
    s.cancelDrag();
    try std.testing.expectEqual(0, s.track);
    try std.testing.expectEqual(1200, s.cursor);
    try s.apply(.copy);
    try s.go(.new, true);
    s.cursor = mix.limit - 3600;
    try s.apply(.paste);
    const pasted = s.block().?;
    try std.testing.expect(pasted.reverse and pasted.first == 1200 and pasted.len == 3600);
    try std.testing.expectEqual(4800, s.project.sources.items[pasted.source].len);
    try std.testing.expectEqual(mix.limit, s.cursor);
    try std.testing.expectError(error.TakeTooLong, s.apply(.paste));
}

test "sound desk routes the record, stop and assignment controls at both editor widths" {
    var bank = Bank{};
    const s = try Desk.create(&bank);
    defer s.destroy();
    s.events = bank_mod.catalog("test_sound", &.{});
    for ([_]f32{ 1000, 1600 }) |width| {
        const view = hud.View.fromPixels(.init(width, 720));
        const l = board.Layout.init(view);
        var p = Pass{ .view = view, .pointer = .init(l.left.x + 30, l.bounds.y + 68), .click = true, .menu = .{ .mouse_pressed = true } };
        s.paint(&p);
        try std.testing.expect(p.command.? == .record);
        p.click = true;
        p.command = null;
        s.mode = .recording;
        p.pointer.x += 190;
        s.paint(&p);
        s.mode = .idle;
        try std.testing.expect(p.command.? == .stop);
        p.click = true;
        p.command = null;
        p.pointer = .init(l.right.x + l.right.width - 36, l.right.y + 21);
        s.paint(&p);
        try std.testing.expect(p.command.?.tab == .assign);
        s.tab = .assign;
        p.click = true;
        p.command = null;
        p.pointer.y = l.right.y + 45 + 78 + 16;
        s.paint(&p);
        try std.testing.expect(p.command.? == .links);
        s.tab = .arrange;
    }
}
