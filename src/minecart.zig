const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const sim_time = @import("sim_time.zig");

const V = rl.Vector3;
const v = V.init;
const tick = sim_time.tick;
const number = calc.number;

pub const location = "minecart";

pub const lanes = 3;
pub const Lane = u8;
pub const lane_gap: f32 = 3.3;
pub const cart_half_length: f32 = 0.95;
pub const cart_half_width: f32 = 0.62;
pub const bed_height: f32 = 0.36;
const middle_lane: Lane = lanes / 2;

pub fn laneZ(lane: Lane) f32 {
    return (number(lane) - number(middle_lane)) * lane_gap;
}

pub const Switch = struct {
    pub const run: f32 = 6.5;
    pub const stand_lead: f32 = 0.7;
    pub const plate_height: f32 = 1.5;
    pub const plate_radius: f32 = 0.5;
    const stand_out: f32 = 0.43 * lane_gap;
    const swing_rate: f32 = 7;

    at: f32,
    from: Lane,
    to: Lane,
    thrown: bool,
    swing: f32,

    fn init(at: f32, from: Lane, to: Lane, thrown: bool) Switch {
        return .{ .at = at, .from = from, .to = to, .thrown = thrown, .swing = if (thrown) 1 else 0 };
    }

    pub fn side(s: Switch) f32 {
        return std.math.sign(laneZ(s.to) - laneZ(s.from));
    }

    pub fn stand(s: Switch) V {
        return v(s.at - stand_lead, 0, laneZ(s.from) + s.side() * stand_out);
    }

    pub fn plate(s: Switch) V {
        return s.stand().add(v(0, plate_height, 0));
    }

    pub fn zAt(s: Switch, x: f32) f32 {
        return std.math.lerp(laneZ(s.from), laneZ(s.to), calc.ease(x, s.at, s.at + run));
    }
};

pub const Hazard = struct {
    pub const Kind = enum { rockfall, barricade, gap };
    pub const half_length = std.EnumArray(Kind, f32).init(.{ .rockfall = 0.75, .barricade = 0.4, .gap = 1.4 });

    at: f32,
    lane: Lane,
    kind: Kind,
    broken: ?f32 = null,

    fn front(h: Hazard) f32 {
        return h.at - half_length.get(h.kind);
    }
};

pub const Chasm = struct { from: f32, to: f32 };
pub const Raid = struct { at: f32, riders: u8 };

pub const Node = enum {
    stretch,
    rockfall,
    trap,
    trestle,
    narrows,
    weave,
    ambush,
    chase,

    pub const Rule = struct {
        weight: f32,
        // Share of the course that must pass first.
        from: f32 = 0,
        riders: u8 = 0,
    };

    pub const rules = std.EnumArray(Node, Rule).init(.{
        .stretch = .{ .weight = 0.5 },
        .rockfall = .{ .weight = 1.6 },
        .trap = .{ .weight = 1.2, .from = 0.15 },
        .trestle = .{ .weight = 1.3, .from = 0.15 },
        .narrows = .{ .weight = 1.1, .from = 0.35 },
        .weave = .{ .weight = 1, .from = 0.45 },
        .ambush = .{ .weight = 1.3, .from = 0.1, .riders = 2 },
        .chase = .{ .weight = 1.5, .from = 0.3, .riders = 2 },
    });
};

pub const Plan = struct {
    seed: u64,
    nodes: usize = 14,
};

const max_nodes = 32;

pub const Course = struct {
    const lead: f32 = 9;
    const reveal: f32 = Switch.run + 4.5;
    const settle: f32 = 7;
    const between_throws: f32 = 15;
    const setting_out: f32 = 26;
    const coming_in: f32 = 34;

    pub const Placed = struct { node: Node, from: f32, to: f32 };

    seed: u64 = 0,
    length: f32 = 0,
    nodes: std.BoundedArray(Placed, max_nodes) = .{},
    switches: std.BoundedArray(Switch, 4 * max_nodes) = .{},
    hazards: std.BoundedArray(Hazard, 4 * max_nodes) = .{},
    chasms: std.BoundedArray(Chasm, max_nodes) = .{},
    raids: std.BoundedArray(Raid, max_nodes) = .{},

    pub fn lay(plan: Plan) Course {
        var prng = std.Random.DefaultPrng.init(plan.seed);
        const random = prng.random();
        const count = @min(plan.nodes, max_nodes);
        var course = Course{ .seed = plan.seed };
        var x: f32 = setting_out;
        var last: ?Node = null;
        for (0..count) |i| {
            const node = draw(random, number(i) / number(count), last);
            const from = x;
            x = course.place(node, from, random);
            course.nodes.appendAssumeCapacity(.{ .node = node, .from = from, .to = x });
            last = node;
        }
        course.length = x + coming_in;
        return course;
    }

    fn draw(random: std.Random, passed: f32, last: ?Node) Node {
        var weights: [std.meta.fields(Node).len]f32 = undefined;
        for (std.enums.values(Node), &weights) |node, *weight| {
            const rule = Node.rules.get(node);
            weight.* = if (node == last or passed < rule.from) 0 else rule.weight;
        }
        return @enumFromInt(random.weightedIndex(f32, &weights));
    }

    pub fn place(course: *Course, node: Node, from: f32, random: std.Random) f32 {
        const riders = Node.rules.get(node).riders;
        if (riders > 0) course.raids.appendAssumeCapacity(.{ .at = from, .riders = riders });
        const start = from + lead;
        const blocked = random.uintLessThan(Lane, lanes);
        const end = switch (node) {
            .stretch => start + 10,
            .ambush => start + 46,
            .rockfall => course.fork(start, blocked, pick(random), false, random),
            .trap => course.fork(start, blocked, .barricade, true, random),
            .chase => course.fork(start + 24, blocked, pick(random), random.boolean(), random),
            .trestle => trestle: {
                const out = course.fork(start, blocked, .gap, random.boolean(), random);
                course.chasms.appendAssumeCapacity(.{ .from = start + Switch.run + 1, .to = out });
                break :trestle out;
            },
            .narrows => course.funnel(start, blocked, random),
            .weave => weave: {
                const middle = course.fork(start, blocked, pick(random), false, random);
                break :weave course.fork(middle, neighbour(blocked, random), pick(random), false, random);
            },
        };
        return end + settle;
    }

    fn pick(random: std.Random) Hazard.Kind {
        return if (random.boolean()) .rockfall else .barricade;
    }

    fn neighbour(lane: Lane, random: std.Random) Lane {
        return if (lane == 0) 1 else if (lane == lanes - 1) lane - 1 else if (random.boolean()) lane - 1 else lane + 1;
    }

    fn block(course: *Course, at: f32, lane: Lane, kind: Hazard.Kind) void {
        course.hazards.appendAssumeCapacity(.{ .at = at, .lane = lane, .kind = kind });
    }

    fn fork(course: *Course, start: f32, blocked: Lane, kind: Hazard.Kind, trap: bool, random: std.Random) f32 {
        const clear = neighbour(blocked, random);
        course.switches.appendAssumeCapacity(.init(start, blocked, clear, false));
        var last = start;
        if (trap) {
            last = start + Switch.run + 2;
            course.switches.appendAssumeCapacity(.init(last, clear, blocked, true));
        }
        const at = last + reveal;
        course.block(at, blocked, kind);
        return at + Hazard.half_length.get(kind);
    }

    fn lanesApart(a: Lane, b: Lane) usize {
        return @max(a, b) - @min(a, b);
    }

    fn funnel(course: *Course, start: f32, clear: Lane, random: std.Random) f32 {
        var throws: usize = 0;
        for (0..lanes) |i| {
            const lane: Lane = @intCast(i);
            throws = @max(throws, lanesApart(lane, clear));
        }
        for (0..lanes) |i| {
            const lane: Lane = @intCast(i);
            if (lane == clear) continue;
            const at = start + between_throws * number(throws - lanesApart(lane, clear));
            course.switches.appendAssumeCapacity(.init(at, lane, if (lane > clear) lane - 1 else lane + 1, false));
        }
        const wall = start + between_throws * number(throws - 1) + reveal;
        for (0..lanes) |i| {
            const lane: Lane = @intCast(i);
            if (lane != clear) course.block(wall, lane, pick(random));
        }
        return wall + Hazard.half_length.get(.rockfall);
    }

    pub const Route = struct { lane: Lane, crossing: ?u8 = null };

    // Thrown switches and broken hazards leave it alone.
    pub fn layout(course: *const Course) u64 {
        var hash = std.hash.Wyhash.init(course.seed);
        std.hash.autoHash(&hash, @as(u32, @bitCast(course.length)));
        for (course.switches.constSlice()) |s| std.hash.autoHash(&hash, .{ @as(u32, @bitCast(s.at)), s.from, s.to });
        for (course.hazards.constSlice()) |h| std.hash.autoHash(&hash, .{ @as(u32, @bitCast(h.at)), h.lane, h.kind });
        for (course.chasms.constSlice()) |c| std.hash.autoHash(&hash, .{ @as(u32, @bitCast(c.from)), @as(u32, @bitCast(c.to)) });
        return hash.final();
    }

    fn junction(course: *const Course, lane: Lane, before: f32, after: f32) ?u8 {
        for (course.switches.constSlice(), 0..) |s, i| {
            if (s.from == lane and before < s.at and s.at <= after) return @intCast(i);
        }
        return null;
    }

    pub fn zAt(course: *const Course, route: Route, x: f32) f32 {
        return if (route.crossing) |i| course.switches.constSlice()[i].zAt(x) else laneZ(route.lane);
    }

    fn follow(course: *const Course, route: *Route, before: f32, after: f32) void {
        if (route.crossing) |i| {
            const s = course.switches.constSlice()[i];
            if (after < s.at + Switch.run) return;
            route.* = .{ .lane = s.to };
        }
        const i = course.junction(route.lane, before, after) orelse return;
        if (course.switches.constSlice()[i].thrown) route.crossing = i;
    }

    fn struckBy(course: *const Course, route: Route, before: f32, after: f32) ?usize {
        const reach = cart_half_length;
        for (course.hazards.constSlice(), 0..) |h, i| {
            if (h.broken != null or h.front() > after + reach or h.front() <= before + reach) continue;
            if (@abs(course.zAt(route, after) - laneZ(h.lane)) < 2 * cart_half_width) return i;
        }
        return null;
    }

    pub fn fate(course: *const Course, from: Route, x: f32, sight: f32) ?f32 {
        const step = 0.25;
        var route = from;
        var at = x;
        while (at < x + sight) : (at += step) {
            course.follow(&route, at, at + step);
            if (course.struckBy(route, at, at + step) != null) return at - x;
        }
        return null;
    }

    pub fn chasmAt(course: *const Course, x: f32) bool {
        for (course.chasms.constSlice()) |c| if (x > c.from and x < c.to) return true;
        return false;
    }
};

pub const Hop = struct {
    const gravity: f32 = 17;

    height: f32 = 0,
    rise: f32 = 0,

    fn kick(h: *Hop, kind: Hazard.Kind) void {
        h.rise = switch (kind) {
            .rockfall => 2.6,
            .barricade => 1.7,
            .gap => 4.4,
        };
    }

    fn advance(h: *Hop) bool {
        if (h.height == 0 and h.rise <= 0) return false;
        h.rise -= gravity * tick;
        h.height += h.rise * tick;
        if (h.height > 0) return false;
        h.* = .{};
        return true;
    }
};

pub const Cart = struct {
    x: f32,
    route: Course.Route,
    hop: Hop = .{},
    derailed: ?Derailed = null,

    const Derailed = struct { aside: f32 = 0, speed: f32, turn: f32 = 0 };

    pub fn yaw(c: Cart, course: *const Course) f32 {
        const nose = 0.3;
        const slope = (course.zAt(c.route, c.x + nose) - course.zAt(c.route, c.x - nose)) / (2 * nose);
        return -std.math.atan(slope) + if (c.derailed) |d| d.turn else 0;
    }

    pub fn at(c: Cart, course: *const Course) V {
        return v(c.x, c.hop.height, course.zAt(c.route, c.x) + if (c.derailed) |d| d.aside else 0);
    }

    fn derail(c: *Cart, aside: f32) void {
        if (c.derailed == null) c.derailed = .{ .speed = aside };
    }

    fn slide(c: *Cart) void {
        const grip = 5;
        const turn_per_metre = 0.9;
        const d = if (c.derailed) |*d| d else return;
        d.aside += d.speed * tick;
        d.turn += turn_per_metre * d.speed * tick;
        d.speed = calc.approach(d.speed, 0, grip * tick, grip * tick);
    }

    fn roll(c: *Cart, course: *const Course, to: f32) ?usize {
        const before = c.x;
        c.x = to;
        if (c.derailed != null) return null;
        course.follow(&c.route, before, to);
        return course.struckBy(c.route, before, to);
    }
};

pub const Rider = struct {
    pub const Fate = enum { riding, leaving, dead, wrecked };

    foe: ?usize = null,
    cart: Cart,
    speed: f32,
    post: f32,
    cart_seed: u8 = 0,
    fate: Fate = .riding,
    minded: ?u8 = null,

    pub fn rolling(r: Rider) bool {
        return r.fate == .riding;
    }
};

pub const Event = union(enum) {
    crashed: usize,
    landed,
    bumped: V,
    joined: usize,
    wrecked: usize,
    arrived,
};

pub const Ride = struct {
    pub const max_riders = 6;
    pub const Phase = enum { boarding, rolling, arrived };
    pub const Events = std.BoundedArray(Event, 4 * max_riders);

    const riders_at_once = 3;
    const slow: f32 = 6.5;
    const fast: f32 = 8.8;
    const pull: f32 = 2.6;
    const brake: f32 = 2.9;
    const crash_speed: f32 = 0.42;
    const wait: f32 = 1.4;
    const following: f32 = 2 * cart_half_length + 0.9;
    const behind: f32 = 13;
    const ahead: f32 = 29;
    const driver_sight: f32 = 26;
    const lever_reach: f32 = 5;
    const posts = [_]f32{ -4.6, 4.8, 8.2, 11.6 };
    const spacing: f32 = 1.3;

    course: Course,
    at: V,
    cart: Cart = .{ .x = 0, .route = .{ .lane = middle_lane } },
    speed: f32 = 0,
    clock: f32 = 0,
    phase: Phase = .boarding,
    riders: std.BoundedArray(Rider, max_riders) = .{},
    next_raid: usize = 0,
    due: u8 = 0,
    join_wait: f32 = 0,
    prng: std.Random.DefaultPrng,

    pub fn init(at: V, plan: Plan) Ride {
        return .{ .course = .lay(plan), .at = at, .prng = .init(plan.seed ^ calc.seed_mix) };
    }

    pub fn world(r: *const Ride, p: V) V {
        return v(r.at.x + p.x - r.cart.x, r.at.y + p.y, r.at.z + p.z);
    }

    pub fn progress(r: *const Ride) f32 {
        return std.math.clamp(r.cart.x / r.course.length, 0, 1);
    }

    fn cruise(r: *const Ride) f32 {
        const stopping = @sqrt(2 * brake * @max(0, r.course.length - r.cart.x));
        return @min(std.math.lerp(slow, fast, r.progress()), stopping);
    }

    pub fn advance(r: *Ride) Events {
        var events = Events{};
        if (r.phase == .arrived) return events;
        r.clock += tick;
        for (r.course.switches.slice()) |*s| s.swing = calc.fadeToward(s.swing, s.thrown, Switch.swing_rate * tick);
        for (r.course.hazards.slice()) |*h| if (h.broken) |*age| {
            age.* += tick;
        };
        if (r.phase == .boarding) {
            if (r.clock >= wait) r.phase = .rolling;
            return events;
        }
        r.speed = calc.approach(r.speed, r.cruise(), 2 * brake * tick, pull * tick);
        const stop = r.course.length;
        if (r.cart.roll(&r.course, @min(stop, r.cart.x + r.speed * tick))) |hazard| {
            r.course.hazards.slice()[hazard].broken = 0;
            r.cart.hop.kick(r.course.hazards.constSlice()[hazard].kind);
            r.speed *= crash_speed;
            events.appendAssumeCapacity(.{ .crashed = hazard });
        }
        if (r.cart.hop.advance()) events.appendAssumeCapacity(.landed);
        r.muster(&events);
        r.advanceRiders(&events);
        r.keepApart(&events);
        const near = 0.01;
        if (stop - r.cart.x < near) {
            r.cart.x = stop;
            r.speed = 0;
            r.phase = .arrived;
            events.appendAssumeCapacity(.arrived);
        }
        return events;
    }

    fn riding(r: *const Ride) usize {
        var count: usize = 0;
        for (r.riders.constSlice()) |rider| count += @intFromBool(rider.rolling());
        return count;
    }

    fn farewell(r: *const Ride) bool {
        return r.cart.x > r.course.length - Course.coming_in;
    }

    fn muster(r: *Ride, events: *Events) void {
        const raids = r.course.raids.constSlice();
        if (r.next_raid < raids.len and r.cart.x >= raids[r.next_raid].at) {
            r.due += raids[r.next_raid].riders;
            r.next_raid += 1;
        }
        sim_time.countDown(&r.join_wait);
        if (r.farewell()) r.due = 0;
        if (r.due == 0 or r.join_wait > 0 or r.riding() >= riders_at_once or r.riders.len == max_riders) return;
        const rider = r.recruit() orelse return;
        r.riders.appendAssumeCapacity(rider);
        r.due -= 1;
        r.join_wait = spacing;
        events.appendAssumeCapacity(.{ .joined = r.riders.len - 1 });
    }

    fn recruit(r: *Ride) ?Rider {
        const random = r.prng.random();
        const mine = r.course.zAt(r.cart.route, r.cart.x);
        const first_post = random.uintLessThan(usize, posts.len);
        for (0..posts.len) |i| {
            const post_index = (first_post + i) % posts.len;
            const post = posts[post_index];
            if (r.posted(post)) continue;
            const x = r.cart.x + if (post < 0) -behind else ahead;
            const first_lane = random.uintLessThan(Lane, lanes);
            for (0..lanes) |j| {
                const route = Course.Route{ .lane = @intCast((first_lane + j) % lanes) };
                if (@abs(laneZ(route.lane) - mine) < cart_half_width) continue;
                if (x < 0 or r.crowded(route, x) or r.course.fate(route, x, Switch.run) != null) continue;
                return .{ .cart = .{ .x = x, .route = route }, .speed = r.speed, .post = post, .cart_seed = @intCast(post_index) };
            }
        }
        return null;
    }

    fn posted(r: *const Ride, post: f32) bool {
        for (r.riders.constSlice()) |rider| if (rider.rolling() and rider.post == post) return true;
        return false;
    }

    fn crowded(r: *const Ride, route: Course.Route, x: f32) bool {
        const z = r.course.zAt(route, x);
        for (r.riders.constSlice()) |rider| {
            const at = rider.cart.at(&r.course);
            if (@abs(at.x - x) < following and @abs(at.z - z) < 2 * cart_half_width) return true;
        }
        return false;
    }

    fn advanceRiders(r: *Ride, events: *Events) void {
        const closing = 1.1;
        const chase = 4.2;
        const drag = 4.5;
        const halt = 11;
        for (r.riders.slice(), 0..) |*rider, i| {
            if (rider.rolling() and r.farewell()) rider.fate = .leaving;
            switch (rider.fate) {
                .riding => {
                    const gap = r.cart.x + rider.post - rider.cart.x;
                    rider.speed = @max(0, r.speed + std.math.clamp(closing * gap, -chase, chase));
                    r.mindSwitches(rider);
                },
                .leaving, .dead => rider.speed = @max(0, rider.speed - drag * tick),
                .wrecked => {
                    rider.speed = @max(0, rider.speed - halt * tick);
                },
            }
            rider.cart.slide();
            r.rollRider(i, rider.speed * tick, events);
            _ = rider.cart.hop.advance();
        }
    }

    fn rollRider(r: *Ride, i: usize, by: f32, events: *Events) void {
        const rider = &r.riders.slice()[i];
        const hazard = rider.cart.roll(&r.course, rider.cart.x + by) orelse return;
        if (rider.fate == .wrecked) return;
        r.course.hazards.slice()[hazard].broken = 0;
        rider.cart.hop.kick(r.course.hazards.constSlice()[hazard].kind);
        r.wreck(i, events);
    }

    fn wreck(r: *Ride, rider: usize, events: *Events) void {
        const thrown_aside = 2.6;
        const wrecked = &r.riders.slice()[rider];
        wrecked.fate = .wrecked;
        wrecked.cart.derail(if (r.prng.random().boolean()) thrown_aside else -thrown_aside);
        events.append(.{ .wrecked = rider }) catch {};
    }

    fn mindSwitches(r: *Ride, rider: *Rider) void {
        if (rider.cart.route.crossing != null) return;
        const x = rider.cart.x;
        const i = r.course.junction(rider.cart.route.lane, x, x + lever_reach) orelse return;
        if (rider.minded == i) return;
        rider.minded = i;
        if (r.course.fate(rider.cart.route, x, driver_sight) == null) return;
        const thrown = &r.course.switches.slice()[i].thrown;
        thrown.* = !thrown.*;
        if (r.course.fate(rider.cart.route, x, driver_sight) != null) thrown.* = !thrown.*;
    }

    fn keepApart(r: *Ride, events: *Events) void {
        for (r.riders.slice(), 0..) |*rider, i| {
            if (rider.cart.derailed != null) continue;
            const at = rider.cart.at(&r.course);
            const mine = r.cart.at(&r.course);
            if (shove(at, mine)) |push| {
                const room = 0.5;
                if (@abs(at.x - mine.x) < following - room) events.append(.{ .bumped = at.lerp(mine, 0.5) }) catch {};
                if (rider.rolling()) r.rollRider(i, push, events) else r.wreck(i, events);
            }
            if (!rider.rolling()) continue;
            for (r.riders.slice(), 0..) |*other, j| {
                if (i == j or other.cart.derailed != null) continue;
                const push = shove(rider.cart.at(&r.course), other.cart.at(&r.course)) orelse continue;
                if (!other.rolling()) r.wreck(j, events) else if (j < i) r.rollRider(i, push, events);
            }
        }
    }

    fn shove(at: V, other: V) ?f32 {
        if (@abs(at.z - other.z) >= 2 * cart_half_width or @abs(at.x - other.x) >= following) return null;
        const aside: f32 = if (at.x >= other.x) 1 else -1;
        const ease = 6;
        return aside * @min(ease * tick, following - @abs(at.x - other.x));
    }

    pub fn passed(r: *const Ride, x: f32) bool {
        return x < r.cart.x - behind;
    }

    pub fn gone(r: *const Ride, rider: Rider) bool {
        const edge = ahead + following;
        return r.passed(rider.cart.x) or rider.cart.x > r.cart.x + edge;
    }

    pub fn shownAt(r: *const Ride, x: f32) f32 {
        const fade = 1.8;
        const gap = x - r.cart.x;
        return calc.ease(gap, -behind, fade - behind) * calc.ease(-gap, -ahead, fade - ahead);
    }

    pub fn strikeSwitch(r: *Ride, from: V, to: V) ?usize {
        for (r.course.switches.slice(), 0..) |*s, i| {
            const plate = r.world(s.plate());
            if (@abs(calc.closestPointXZ(from, to, plate, 0, 1).y - plate.y) > 2 * Switch.plate_radius) continue;
            if (!calc.segmentReachesXZ(from, to, plate, Switch.plate_radius)) continue;
            s.thrown = !s.thrown;
            return i;
        }
        return null;
    }
};

const testing = std.testing;

fn reaches(course: *const Course, route: Course.Route, x: f32, throws: usize) bool {
    const i = course.junction(route.lane, x, course.length) orelse return course.fate(route, x, course.length - x) == null;
    const s = course.switches.constSlice()[i];
    if (course.fate(route, x, s.at - x - 0.5) != null) return false;
    for ([_]bool{ s.thrown, !s.thrown }) |thrown| {
        var changed = course.*;
        changed.switches.slice()[i].thrown = thrown;
        if (!thrown) {
            if (reaches(&changed, route, s.at, throws)) return true;
            continue;
        }
        if (changed.fate(.{ .lane = s.from, .crossing = i }, s.at, Switch.run) != null) continue;
        if (reaches(&changed, .{ .lane = s.to }, s.at + Switch.run, throws)) return true;
    }
    return false;
}

test "every node leaves each lane a clean way through" {
    for (std.enums.values(Node)) |node| for (0..60) |seed| {
        var prng = std.Random.DefaultPrng.init(seed);
        var course = Course{};
        course.length = course.place(node, 20, prng.random());
        for (0..lanes) |lane| try testing.expect(reaches(&course, .{ .lane = @intCast(lane) }, 0, 0));
    };
}

test "a course seed repeats and another shuffles the nodes" {
    const first = Course.lay(.{ .seed = 4 });
    try testing.expectEqualDeep(first.nodes.constSlice(), Course.lay(.{ .seed = 4 }).nodes.constSlice());
    var differs = false;
    for (5..9) |seed| {
        const other = Course.lay(.{ .seed = seed });
        try testing.expectEqual(first.nodes.len, other.nodes.len);
        for (first.nodes.constSlice(), other.nodes.constSlice()) |a, b| differs = differs or a.node != b.node;
        for (other.nodes.constSlice()[1..], other.nodes.constSlice()[0 .. other.nodes.len - 1]) |b, a| {
            try testing.expect(a.node != b.node);
            try testing.expectEqual(a.to, b.from);
        }
    }
    try testing.expect(differs);
}

test "switches on one route leave time to loose again" {
    const full_draw = @import("hero_action.zig").charged_shot.weight.time;
    for (0..200) |seed| {
        const course = Course.lay(.{ .seed = seed });
        for (course.switches.constSlice()) |s| for (course.switches.constSlice()) |next| {
            if (next.at <= s.at or next.from != s.to) continue;
            try testing.expect((next.at - s.at) / Ride.fast > full_draw);
        };
    }
}

fn unguided(seed: u64) struct { ride: Ride, crashes: usize, seconds: f32 } {
    var ride = Ride.init(calc.zero, .{ .seed = seed });
    var crashes: usize = 0;
    while (ride.phase != .arrived and ride.clock < 300) {
        for (ride.advance().constSlice()) |event| crashes += @intFromBool(event == .crashed);
        var i = ride.riders.len;
        while (i > 0) {
            i -= 1;
            if (ride.gone(ride.riders.constSlice()[i])) _ = ride.riders.orderedRemove(i);
        }
    }
    return .{ .ride = ride, .crashes = crashes, .seconds = ride.clock };
}

test "an unsteered ride crashes, keeps rolling and stops at the station" {
    var crashed: usize = 0;
    for (0..40) |seed| {
        const end = unguided(seed);
        try testing.expectEqual(Ride.Phase.arrived, end.ride.phase);
        try testing.expectEqual(end.ride.course.length, end.ride.cart.x);
        try testing.expectEqual(@as(f32, 0), end.ride.speed);
        try testing.expect(end.seconds > 40 and end.seconds < 120);
        crashed += @intFromBool(end.crashes > 0);
    }
    try testing.expect(crashed > 30);
}

test "a thrown switch carries a cart across and an unthrown one does not" {
    for ([_]bool{ false, true }) |thrown| {
        var ride = Ride.init(calc.zero, .{ .seed = 1, .nodes = 0 });
        ride.course.length = 60;
        ride.course.switches.appendAssumeCapacity(.init(20, 1, 2, thrown));
        var widest_step: f32 = 0;
        var z = ride.cart.at(&ride.course).z;
        while (ride.phase != .arrived) {
            _ = ride.advance();
            const now = ride.cart.at(&ride.course).z;
            widest_step = @max(widest_step, @abs(now - z));
            z = now;
        }
        try testing.expectEqual(laneZ(if (thrown) 2 else 1), z);
        try testing.expect(widest_step < 0.1);
    }
}

test "an arrow across the plate toggles the switch and a miss leaves it" {
    var ride = Ride.init(v(3, 0, -2), .{ .seed = 1, .nodes = 0 });
    ride.course.switches.appendAssumeCapacity(.init(12, 1, 0, false));
    const plate = ride.world(ride.course.switches.constSlice()[0].plate());
    const wide = v(0, 0, Switch.plate_radius + 0.1);
    const back = v(1, 0, 0);
    try testing.expect(ride.strikeSwitch(plate.subtract(back).add(wide), plate.add(back).add(wide)) == null);
    try testing.expectEqual(@as(?usize, 0), ride.strikeSwitch(plate.subtract(back), plate.add(back)));
    try testing.expect(ride.course.switches.constSlice()[0].thrown);
    _ = ride.strikeSwitch(plate.subtract(back), plate.add(back));
    try testing.expect(!ride.course.switches.constSlice()[0].thrown);
}

fn doomed() Ride {
    var ride = Ride.init(calc.zero, .{ .seed = 1, .nodes = 0 });
    ride.course.length = 400;
    ride.phase = .rolling;
    ride.speed = 7;
    ride.course.switches.appendAssumeCapacity(.init(30, 0, 1, false));
    ride.course.hazards.appendAssumeCapacity(.{ .at = 42, .lane = 0, .kind = .rockfall });
    ride.riders.appendAssumeCapacity(.{ .cart = .{ .x = 8.2, .route = .{ .lane = 0 } }, .speed = 7, .post = 8.2 });
    return ride;
}

test "a bandit kicks the lever to dodge a wreck, and throwing it back wrecks him" {
    for ([_]bool{ false, true }) |thrown_back| {
        var ride = doomed();
        var kicked = false;
        var wrecked = false;
        while (ride.cart.x < 60) {
            for (ride.advance().constSlice()) |event| wrecked = wrecked or event == .wrecked;
            const s = &ride.course.switches.slice()[0];
            if (s.thrown and !kicked) {
                kicked = true;
                try testing.expect(s.at - ride.riders.constSlice()[0].cart.x > 0);
                if (thrown_back) s.thrown = false;
            }
        }
        try testing.expect(kicked);
        try testing.expectEqual(thrown_back, wrecked);
    }
}

test "bumped carts neither overlap nor slip past a hazard on their lane" {
    for (0..30) |seed| {
        var ride = Ride.init(calc.zero, .{ .seed = seed });
        while (ride.phase != .arrived) {
            _ = ride.advance();
            for (ride.riders.constSlice(), 0..) |a, i| {
                if (!a.rolling()) continue;
                const p = a.cart.at(&ride.course);
                for (ride.course.hazards.constSlice()) |h| {
                    if (h.broken != null or @abs(p.z - laneZ(h.lane)) > 0.1) continue;
                    try testing.expect(@abs(p.x - h.at) > Hazard.half_length.get(h.kind));
                }
                const mine = ride.cart.at(&ride.course);
                if (@abs(p.z - mine.z) < 0.1) try testing.expect(@abs(p.x - mine.x) > 2 * cart_half_length);
                for (ride.riders.constSlice()[0..i]) |b| {
                    if (!b.rolling()) continue;
                    const q = b.cart.at(&ride.course);
                    if (@abs(p.z - q.z) < 0.1) try testing.expect(@abs(p.x - q.x) > 2 * cart_half_length);
                }
            }
            var i = ride.riders.len;
            while (i > 0) {
                i -= 1;
                if (ride.gone(ride.riders.constSlice()[i])) _ = ride.riders.orderedRemove(i);
            }
        }
    }
}

test "throwing switches and breaking hazards keeps the laid track, and another course changes it" {
    var course = Course.lay(.{ .seed = 7 });
    const laid = course.layout();
    course.switches.slice()[0].thrown = !course.switches.constSlice()[0].thrown;
    course.hazards.slice()[0].broken = 1;
    try testing.expectEqual(laid, course.layout());
    course.switches.slice()[0].at += 1;
    try testing.expect(laid != course.layout());
    try testing.expect(laid != Course.lay(.{ .seed = 8 }).layout());
}
