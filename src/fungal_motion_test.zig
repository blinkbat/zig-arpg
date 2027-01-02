const std = @import("std");
const calc = @import("calc.zig");
const foes = @import("foe.zig");
const paper = @import("paper.zig");
const sim = @import("sim_time.zig");
const study = @import("mesh_study.zig");
const v = @import("raylib").Vector3.init;

test "fungal motion stays within bounds through strides and attacks" {
    const Study = study.SizedStudy("fungal-motion", 320, 304);
    var frames = try Study.open("REVERIE_FUNGAL_FRAMES", v(0, 1.55, 0));
    defer if (frames) |*out| out.deinit();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    inline for (.{ @import("fungal_shambler.zig"), @import("split_morel.zig"), @import("fungal_devourer.zig") }, [_]foes.FoeKind{ .fungal_shambler, .split_morel, .fungal_devourer }) |model, kind| {
        var f = foes.Foe.spawn(kind, calc.zero);
        const Solo = study.SizedStudy(if (kind == .split_morel) "puffball-moves" else "devourer-moves", 320, 304);
        var solo: ?Solo = switch (kind) {
            .split_morel => try Solo.open("REVERIE_PUFFBALL_FRAMES", v(0, 1.48, 0)),
            .fungal_devourer => try Solo.open("REVERIE_DEVOURER_FRAMES", v(0, 1.28, 0)),
            else => null,
        };
        defer if (solo) |*out| out.deinit();
        const record = frames != null or solo != null;
        const moves = std.enums.values(model.Move);
        for (0..moves.len + 2) |take| {
            f.state = .chase;
            f.pace = if (take == 1) 1 else 0;
            if (take >= 2) f.windUpMove(model.Move, moves[take - 2]);
            const duration = if (take < 2) 2 else f.attack().tell + f.attack().recover;
            const ticks = sim.ticksOf(duration);
            if (record) {
                const label = if (take == 0) "turn" else if (take == 1) "stride" else @tagName(moves[take - 2]);
                const count = if (frames) |*out| out.play.count else solo.?.play.count;
                std.debug.print("{s} {s} frame {d}\n", .{ @tagName(kind), label, count });
            }
            var i: usize = 0;
            while (i <= ticks) : (i += if (record) @as(usize, 4) else 12) {
                const time = calc.number(i) * sim.tick;
                f.face = calc.heading(if (take == 0) time * std.math.pi else -1.27, 0);
                f.stride = f.pace * time * model.cadence;
                if (take >= 2) {
                    if (time <= f.attack().tell) {
                        f.setWindupProgress(time / f.attack().tell);
                    } else {
                        if (f.state == .windup) f.finishWindup();
                        f.setRecoverProgress(@min(1, (time - f.attack().tell) / f.attack().recover));
                    }
                }
                const pose = model.Pose.of(&f, time);
                model.dress(pose, false, &mesh);
                const bounds = pose.bounds();
                errdefer std.debug.print("{s} take {d} tick {d}\n", .{ @tagName(kind), take, i });
                try std.testing.expect(!mesh.out_of_memory);
                var high: f32 = 0;
                for (mesh.vertices.items) |vertex| {
                    try std.testing.expect(bounds.contains(vertex.p));
                    high = @max(high, vertex.p.y);
                }
                if (kind == .split_morel) try std.testing.expect(high < model.marks.bar);
                if (record and take == 0 and i == 0) std.debug.print("{s}: {d} tris, {d:.2} high\n", .{ @tagName(kind), mesh.vertices.items.len / 3, high });
                if (solo) |*out| {
                    try out.add(&.{&mesh}, take == moves.len + 1 and i + 4 > ticks);
                }
                if (frames) |*out| {
                    try out.add(&.{&mesh}, kind == .fungal_devourer and take == moves.len + 1 and i + 4 > ticks);
                }
            }
        }
    }
}

const arena = @import("arena.zig");
const fixture = @import("game_fixture.zig");
const morel = @import("split_morel.zig");
const devourer = @import("fungal_devourer.zig");
const expect = std.testing.expect;

test "fungal miniboss moves are selectable at their own range and respect cooldown" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]foes.FoeKind{ .split_morel, .fungal_devourer }, [_]u16{ 350, 500 }) |kind, hp| {
        const blows = foes.tuning(kind).blows;
        try expect(blows.len == (if (kind == .split_morel) @as(usize, 7) else 4));
        for (blows, 0..) |blow, index| {
            var g = fixture.loneFoe(kind, blow.trigger - 0.1, area);
            defer g.deinit();
            g.traveler.tips.skipPausing();
            const foe = &g.foes[0];
            try expect(foe.hp == hp);
            foe.state = .chase;
            foe.face = v(0, 0, 1);
            foe.recharge = @splat(5);
            g.update(.{}, area);
            try expect(foe.state == .chase);
            foe.recharge[index] = 0;
            g.update(.{}, area);
            try expect(foe.state == .windup and foe.blow == index);
        }
    }
}

test "creeping puffball lofts scattered spores from its pore after the windup" {
    const area = try arena.testArena();
    defer area.destroy();
    const Puff = @import("fungal_hazards.zig").Puff;
    for ([_]bool{ true, false }) |interrupt| {
        var g = fixture.loneFoe(.split_morel, 4.5, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        const foe = &g.foes[0];
        foe.face = v(0, 0, 1);
        foe.windUpMove(morel.Move, .puffs);
        foe.setWindupProgress(1);
        if (interrupt) foe.daze(foe.stunThreshold());
        g.update(.{}, area);
        const puffs = g.fungi.puffs.constSlice();
        if (interrupt) {
            try expect(puffs.len == 0);
            continue;
        }
        try expect(puffs.len == Puff.count);
        const mouth = morel.Pose.of(foe, g.time).pore();
        var span: f32 = 0;
        var stagger: f32 = 0;
        for (puffs, 0..) |p, i| {
            try expect(p.from.subtract(mouth).length() < 0.01);
            try expect(p.flight - Puff.rise > 2 and p.peak > 1);
            for (puffs[0..i]) |other| {
                const gap = calc.distXZ(p.to, other.to);
                try expect(gap >= 2 * foe.attack().reach);
                span = @max(span, gap);
                stagger = @max(stagger, @abs(p.flight - other.flight));
            }
        }
        try expect(span > 8 and stagger > 1);
    }
}

test "creeping puffball spores drift down then briefly deny separate patches without stacking" {
    const projectiles = @import("game_projectiles.zig");
    const Puff = @import("fungal_hazards.zig").Puff;
    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.split_morel, 4, area);
    defer g.deinit();
    const spore = Puff{ .from = v(0, 3, -4), .to = g.pos, .peak = 2, .phase = 1, .flight = 3.5, .source = .{} };
    g.fungi.puffs.appendAssumeCapacity(spore);
    g.fungi.puffs.appendAssumeCapacity(spore);
    const hp = g.traveler.hp;
    const damage = foes.morel_blows.get(.puffs).damage;
    for (0..sim.ticksOf(spore.flight) - 1) |_| projectiles.advanceFungi(&g, area, true);
    try expect(g.traveler.hp == hp and !g.flashing());
    try expect(calc.distXZ(g.fungi.puffs.constSlice()[0].pos(), g.pos) < 0.01);
    for (0..sim.ticksOf(0.5)) |_| projectiles.advanceFungi(&g, area, true);
    try expect(g.traveler.hp == hp - damage and g.flashing());
    g.pos.x += 2;
    for (0..sim.ticksOf(0.8)) |_| projectiles.advanceFungi(&g, area, true);
    try expect(g.traveler.hp == hp - damage);
    g.pos.x -= 2;
    projectiles.advanceFungi(&g, area, true);
    try expect(g.traveler.hp == hp - 2 * damage);
    for (0..sim.ticksOf(Puff.linger)) |_| projectiles.advanceFungi(&g, area, false);
    try expect(g.fungi.puffs.len == 0);
}

test "fungal miniboss raises successive rows, leaves a gap in the ring and stops on stun" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]morel.Move{ .fan, .ring, .line }, [_]usize{ 3, 2, 1 }, [_]usize{ 9, 8, 5 }) |move, first, total| {
        for ([_]bool{ true, false }) |interrupt| {
            var g = fixture.loneFoe(.split_morel, 4.75, area);
            defer g.deinit();
            g.traveler.tips.skipPausing();
            const foe = &g.foes[0];
            foe.face = v(0, 0, 1);
            foe.windUpMove(morel.Move, move);
            foe.setWindupProgress(1);
            g.pos.x += 4;
            g.update(.{}, area);
            try expect(g.fungi.shrooms.len == first);
            if (interrupt) foe.daze(foe.stunThreshold());
            for (0..sim.ticksOf(0.8)) |_| g.update(.{}, area);
            const plants = g.fungi.shrooms.constSlice();
            try expect(plants.len == if (interrupt) first else total);
            for (plants) |plant| {
                try expect(plant.strain == .split_morel and plant.ended == null);
                try expect(calc.distXZ(plant.pos, foe.pos) > morel.girth);
                switch (move) {
                    .ring => try expect(plant.pos.z > -1.4 and @abs(plant.pos.x) > 0.7),
                    .line => try expect(@abs(plant.pos.x) < 0.01),
                    .fan => try expect(plant.pos.z < 0),
                    else => unreachable,
                }
            }
        }
    }
}

test "fungal miniboss second cry hits separately and can be interrupted between rings" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |stop| {
        var g = fixture.loneFoe(.split_morel, 2.8, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        const foe = &g.foes[0];
        foe.face = v(0, 0, 1);
        foe.windUpMove(morel.Move, .echo);
        foe.setWindupProgress(1);
        const hp = g.traveler.hp;
        const damage = foe.attack().damage;
        for (0..sim.ticksOf(0.95)) |_| g.update(.{}, area);
        try expect(morel.wailOf(foe) == null and g.traveler.hp == hp - damage);
        if (stop) foe.daze(foe.stunThreshold());
        for (0..sim.ticksOf(1)) |_| g.update(.{}, area);
        try expect(g.traveler.hp == hp - damage * @as(u16, if (stop) 1 else 2));
    }
}

test "fungal miniboss claws, headbutt and charge land on time and miss a sidestep or retreat" {
    const area = try arena.testArena();
    defer area.destroy();
    const trail = @import("swipe_trail.zig");
    for ([_]devourer.Move{ .sweep, .rake, .headbutt, .charge }, [_]f32{ 1.85, 2.15, 1.4, 5.45 }) |move, distance| {
        for ([_]bool{ false, true }) |miss| {
            var g = fixture.loneFoe(.fungal_devourer, distance, area);
            defer g.deinit();
            g.traveler.tips.skipPausing();
            const foe = &g.foes[0];
            foe.face = v(0, 0, 1);
            foe.windUpMove(devourer.Move, move);
            const hp = g.traveler.hp;
            const blow = foe.attack();
            var trails: usize = 0;
            var visible = false;
            for (0..sim.ticksOf(blow.tell) + 2) |i| {
                if (miss and i == sim.ticksOf(0.45 * blow.tell)) g.pos.x += 4;
                g.update(.{}, area);
                if (i < sim.ticksOf(0.48 * blow.tell)) try expect(g.traveler.hp == hp);
                const shown = trail.foeSwing(foe) != null;
                if (shown and !visible) trails += 1;
                visible = shown;
            }
            errdefer std.debug.print("{s} miss={} damage={d}, trails={d}\n", .{ @tagName(move), miss, hp - g.traveler.hp, trails });
            try expect(trails == devourer.cuts(move).len);
            const hits: u16 = if (miss) 0 else if (move == .rake) 2 else 1;
            try expect(g.traveler.hp == hp - hits * blow.damage);
            try expect(foe.state == .recover and foe.holdOf() == null and g.grabber() == null);
            if (move == .charge) {
                const traveled = foe.pos.z + distance;
                try expect(foe.stride > 0 and @abs(foe.pos.x) < 0.001);
                if (miss) {
                    try std.testing.expectApproxEqAbs(blow.lunge, traveled, 0.001);
                } else {
                    try expect(traveled > distance - blow.reach - 0.01 and traveled < blow.lunge);
                }
            }
        }
    }
}

test "devourer charge plants its feet, commits and stops at a wall or on stun" {
    const Study = study.SizedStudy("devourer-charge", 320, 304);
    var frames = try Study.open("REVERIE_DEVOURER_FRAMES", calc.zero);
    defer if (frames) |*out| out.deinit();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]bool{ false, true }) |interrupt| {
        var map = @import("world.zig").World{};
        defer map.deinit();
        _ = try map.add(.{ .kind = .wall, .x = 0, .z = -1, .shape = .{ .w = 5, .d = 0.2, .top = 2.2 } });
        const area = try arena.Arena.loaded(&map);
        defer area.destroy();
        var g = fixture.loneFoe(.fungal_devourer, 5, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        const foe = &g.foes[0];
        const hp = g.traveler.hp;
        foe.face = v(0, 0, 1);
        foe.windUpMove(devourer.Move, .charge);
        const duration = foe.attack().tell;
        const ticks = sim.ticksOf(duration);
        var stopped: ?f32 = null;
        for (0..ticks) |i| {
            if (i == sim.ticksOf(duration * 0.45)) g.pos.x = 1;
            if (interrupt and i == sim.ticksOf(duration * 0.67)) {
                try expect(foe.pace > 0 and foe.pos.z > -5);
                stopped = foe.pos.z;
                foe.daze(foe.stunThreshold());
            }
            g.update(.{}, area);
            try expect(g.traveler.hp == hp and foe.pos.z <= -1.1 - foe.girth() + 0.001);
            if (i < sim.ticksOf(duration * 0.45)) try expect(foe.stride == 0 and foe.pos.z == -5);
            if (stopped) |z| try expect(foe.pos.z == z);
            if (frames) |*out| {
                const pose = devourer.Pose.of(foe, g.time);
                devourer.dress(pose, false, &mesh);
                out.frame(foe.pos.add(v(0, 1.28, 0)));
                try out.add(&.{&mesh}, interrupt and i + 1 == ticks);
            }
        }
        try expect(foe.pos.x == 0 and foe.stride > 0);
        if (!interrupt) try expect(foe.state == .recover and foe.pos.z > -2);
    }
}
