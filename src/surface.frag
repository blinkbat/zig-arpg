in vec3 position;
in vec4 pigment;
in vec4 shadowClip;
in vec3 lightningSample;
in float clipY;
uniform sampler2D sunlightDepth;
uniform sampler2D lightningDepth;
uniform sampler2D lanternDepth;
uniform vec3 lightDirection;
uniform vec3 directColor;
uniform vec4 lightning;
uniform int itemCount;
uniform vec4 itemBounds;
uniform int crystalCount;
uniform vec4 crystalBounds;
uniform int glowCount;
uniform vec4 glowBounds;
uniform int fireflyCount;
uniform vec4 fireflyBounds;
uniform int wakeCount;
uniform vec4 wakeBounds;
uniform int locationCount;
uniform vec3 ambientColor;
uniform float daylight;
uniform vec3 fogColor;
uniform float overcast;
uniform vec3 lantern;
uniform float lanternScale;
uniform sampler2D visionMask;
uniform vec4 visionWindow;
uniform vec3 sightCircle;
uniform bool solidFoe;
uniform bool wallFog;
uniform float boulderOpacity;
uniform bool actorDither;
uniform bool submergedFish;
uniform bool premultiply;
uniform vec3 eye;
uniform vec4 viewSource;
uniform bool terrainPass;
uniform bool playView;
uniform bool skipShadows;
uniform vec4 portraitCrystal;
uniform bool figureMask;
uniform vec4 figureBounds;
uniform sampler2D figureDepth;
out vec4 finalColor;

float fogOcclusion(float depth, float feather, float radius, float midOffset, float extent) {
    float behind = max(0.0, radius + midOffset - extent);
    float inFront = max(0.0, radius - midOffset - extent);
    float spread = min(sightSourceRadius, inFront) * min(1.0, behind / (2.0 * radius));
    return (depth + spread) / (min(groundFeather, feather) + 2.0 * spread);
}

// Match arena_sight.SightLine's segment/box test at the floor pixel.
float blockOcclusion(int i, vec2 mid, vec2 halfRay, vec2 axis, float radius) {
    vec4 footprint = sightFootprint(i);
    mat2 frame = sightFrame(i);
    vec2 offset = frame * (mid - footprint.xy);
    vec2 ray = frame * halfRay;
    vec2 dir = frame * axis;
    vec2 extent = footprint.zw;
    vec2 gap = abs(offset) - abs(ray) - extent;
    if (max(gap.x, gap.y) >= sightSourceRadius) return 0.0;
    float crossGap = (abs(ray.y * offset.x - ray.x * offset.y)
                    - dot(extent, abs(ray.yx))) / radius;
    float depth = -max(max(gap.x, gap.y), crossGap);
    return fogOcclusion(depth, min(featherCap, featherRatio * min(extent.x, extent.y)),
                        radius, dot(offset, dir), dot(extent, abs(dir)));
}

// Match SightLine.considerTree's octagonal supports.
float trunkOcclusion(int i, vec2 mid, vec2 halfRay, vec2 axis, float radius) {
    vec2 h = abs(halfRay);
    vec3 trunk = trunkAt(i);
    vec2 offset = mid - trunk.xy;
    float r = trunk.z;
    vec2 gap = abs(offset) - h - r;
    if (max(gap.x, gap.y) >= sightSourceRadius) return 0.0;
    vec2 diagonalHalf = abs(vec2(halfRay.x + halfRay.y, halfRay.x - halfRay.y)) * diagonalScale;
    vec2 diagonals = abs(vec2(offset.x + offset.y, offset.x - offset.y)) * diagonalScale - diagonalHalf - r;
    float support = r * (max(h.x, h.y) + trunkCorner * min(h.x, h.y));
    float normalGap = (abs(halfRay.y * offset.x - halfRay.x * offset.y) - support) / radius;
    float depth = -max(max(gap.x, gap.y), max(normalGap, max(diagonals.x, diagonals.y)));
    return fogOcclusion(depth, min(featherCap, featherRatio * r), radius, dot(offset, axis), support / radius);
}

float groundTransmission(vec2 origin, vec2 at) {
    vec2 halfRay = 0.5 * (at - origin);
    float radius = length(halfRay);
    if (radius < 0.0001 || groundBlockCount + trunkCount == 0) return 1.0;
    vec2 mid = origin + halfRay;
    vec2 axis = halfRay / radius;
    vec2 q = origin / binTile - vec2(binLeft, binTop);
    vec2 d = (at - origin) / binTile;
    ivec2 cell = ivec2(floor(q));
    ivec2 last = ivec2(floor(q + d));
    ivec2 stride = ivec2(sign(d));
    vec2 inv = 1.0 / max(abs(d), vec2(1e-6));
    vec2 next = vec2(stride.x == 0 ? 1e30 : (stride.x > 0 ? float(cell.x + 1) - q.x : q.x - float(cell.x)) * inv.x,
                     stride.y == 0 ? 1e30 : (stride.y > 0 ? float(cell.y + 1) - q.y : q.y - float(cell.y)) * inv.y);
    int steps = abs(last.x - cell.x) + abs(last.y - cell.y);
    float blocked = 0.0;
    for (int s = 0; s <= steps; ++s) {
        ivec2 run = tileShadows(clamp(cell, ivec2(0), ivec2(binColumns, binRows) - 1));
        for (int k = run.x; k < run.x + run.y; ++k) {
            int i = binnedEntry(k);
            blocked = max(blocked, i < groundBlockCount ? blockOcclusion(i, mid, halfRay, axis, radius)
                                                        : trunkOcclusion(i - groundBlockCount, mid, halfRay, axis, radius));
            if (blocked >= 1.0) return 0.0;
        }
        if (cell.y == last.y || (cell.x != last.x && next.x < next.y)) {
            cell.x += stride.x;
            next.x += inv.x;
        } else {
            cell.y += stride.y;
            next.y += inv.y;
        }
    }
    return 1.0 - smoothstep(0.0, 1.0, blocked);
}
float sightPower(float d, float reach) {
    return smoothstep(0.0, falloffFraction * reach, reach - d);
}

vec4 locationLight(vec2 point, bool sightOnly);

float sightRange(vec2 at, bool testFireObstacles) {
    float d = distance(at, sightCircle.xy);
    float power = sightPower(d, sightCircle.z);
    if (power < 1.0 && sightCircle.z < dayReach) {
        float limit = sightPower(d, dayReach) * clamp((sightCircle.z - blindReach) / (lanternReach - blindReach), 0.0, 1.0);
        if (locationCount > 0 && limit > power) power = max(power, limit * locationLight(at, true).a);
        ivec2 run = tileFires(at);
        for (int k = run.x; k < run.x + run.y; ++k) {
            vec4 fire = brazierAt(binnedEntry(k));
            float lamp = limit * sightPower(distance(at, fire.xz), fireReach) * min(1.0, abs(fire.w) / fullSightLight);
            if (lamp > power) power = max(power, lamp * (testFireObstacles ? groundTransmission(fire.xz, at) : 1.0));
        }
    }
    return power;
}

ivec2 groundCellOf(vec2 p) {
    vec2 q = p / groundCell;
    return ivec2(mix(floor(q), ceil(q) - 1.0, equal(p, groundExtent)));
}

bool groundCellInside(ivec2 c) {
    ivec2 held = c - groundWindow;
    return all(greaterThanEqual(held, ivec2(0))) && all(lessThan(held, ivec2(groundSide())));
}

const float groundHalfCell = 0.5 * groundCell;

vec2 groundCellCentre(ivec2 c) {
    return (vec2(c) + 0.5) * groundCell;
}

bool wetCell(vec4 k) {
    return cellWater(k) > dryWater;
}

vec4 groundCellData(ivec2 c) {
    if (!groundCellInside(c)) return dryCell();
    return texelFetch(groundData, groundTexel(c, 0), 0);
}

vec4 coverData(ivec2 c) {
    return texelFetch(groundData, groundTexel(c, 1), 0);
}

int groundCoverOf(ivec2 c) {
    if (!groundCellInside(c)) return baseCover;
    return coverMaterial(coverData(c));
}

bool clippedCorner(vec4 bank, vec2 q) {
    vec2 a = vec2(bank.x, 0), b = bank.zw, c = vec2(0, bank.y);
    return dot(q - a, vec2(a.y - b.y, b.x - a.x)) > 0.0 ||
           dot(q - b, vec2(b.y - c.y, c.x - b.x)) > 0.0;
}

float edgeDistance(vec2 p, vec2 a, vec2 b) {
    vec2 d = b - a;
    return length((p - a) - d * clamp(dot(p - a, d) / dot(d,d), 0.0, 1.0));
}

float bankDistance(vec4 bank, vec2 q) {
    return min(edgeDistance(q, vec2(bank.x, 0), bank.zw), edgeDistance(q, bank.zw, vec2(0, bank.y)));
}

vec2 cornerLocal(vec2 local, int n) {
    return groundHalfCell - local * vec2(turns[n]);
}

float cellRise(vec4 k, ivec2 c, vec2 p) {
    return hasCorners(k) ? cellLevel(k) : cellLevel(k) + dot(cellSlope(k), p - groundCellCentre(c));
}

ivec2 groundSurfaceCell(vec2 p) {
    ivec2 c = groundCellOf(p);
    vec4 k = groundCellData(c);
    if (hasCorners(k)) {
        vec2 local = p - groundCellCentre(c);
        for (int n = 0; n < turns.length(); ++n) {
            int profile = cornerProfile(k, n);
            vec2 q = cornerLocal(local, n);
            if (profile >= 0 && clippedCorner(bankProfiles[profile], q)) return c + cornerOutside(profile, turns[n]);
        }
    }
    return c;
}

vec4 groundSurface(vec2 p) {
    ivec2 c = groundSurfaceCell(p);
    vec4 k = groundCellData(c);
    return withLevel(k, cellRise(k, c, p));
}

vec3 sampleGroundCover(int cover, vec4 patternUV, out vec2 finish) {
    finish = materialFinish(coverParts[cover]);
    return groundCover(cover, patternUV);
}

struct CoverEdge { vec2 offset; float sharpness; float grain; };

CoverEdge coverEdge(int style, vec2 p, vec2 bend) {
    CoverEdge e = CoverEdge(edgeBend * bend, 2.0, 0.0);
    if (style == border_blend) { e.offset *= 0.35; e.sharpness = 1.0; }
    if (style == border_natural) { e.sharpness = 5.0; e.grain = 1.0; }
    if (style == border_straight) { e.offset = vec2(0); e.sharpness = 18.0; }
    if (style == border_frayed) {
        e.offset += edgeFray * (smoothNoise(p * vec2(13, 3)) - 0.5) * vec2(0.4, 1);
        e.sharpness = 9.0;
    }
    if (style == border_jagged) {
        e.offset += edgeJag * (abs(fract(p.yx * 2.7 + bend) * 2.0 - 1.0) - 0.5);
        e.sharpness = 14.0;
    }
    if (style == border_scallop) {
        e.offset += edgeScallop * cos(p.yx * 11.0 + bend * 3.0);
        e.sharpness = 10.0;
    }
    if (style == border_speckle) {
        e.offset += (vec2(smoothNoise(p * 18.0), smoothNoise(p * 18.0 + 37.0)) - 0.5) * edgeSpeckle;
        e.sharpness = 16.0;
    }
    return e;
}

float coverPull(vec2 from) {
    vec2 d = abs(from);
    vec2 tail = max(1.5 - d, vec2(0));
    vec2 w = mix(0.75 - d*d, 0.5*tail*tail, step(vec2(0.5), d));
    return w.x * w.y;
}

bool coverMeets(ivec2 c, vec2 p, float height) {
    if (!groundCellInside(c)) return false;
    return groundFlat || abs(cellRise(groundCellData(c), c, p) - height) <= groundStride;
}

// A straight edge pulls this hard one cell past its last painted centre.
const float borderFull = 0.125;

vec3 groundCoverAt(vec3 at, vec4 patternUV, out vec2 finish) {
    vec2 p = at.xz;
    vec2 q = p / groundCell - 0.5;
    ivec2 home = ivec2(floor(q + 0.5));
    if (groundCellInside(home) && all(notEqual(p, groundExtent))) {
        vec4 paint = coverData(home);
        if (coverSettled(paint)) return sampleGroundCover(coverMaterial(paint), patternUV, finish);
    }
    int own = -1;
    int style = border_inherit;
    float nearest = 1e9;
    float pull[borderCount];
    for (int s = 0; s < borderCount; ++s) pull[s] = 0.0;
    float pulled = 0.0;
    float height = at.y - floorY;
    float share[coverCount];
    for (int t = 0; t < coverCount; ++t) share[t] = 0.0;
    float total = 0.0;
    for (int j = -coverRadius; j <= coverRadius; ++j) for (int i = -coverRadius; i <= coverRadius; ++i) {
        ivec2 c = home + ivec2(i, j);
        if (!coverMeets(c, p, height)) continue;
        vec4 paint = coverData(c);
        int border = coverBorder(paint);
        if (c == home) own = coverMaterial(paint);
        vec2 d = q - vec2(c);
        float dist = dot(d, d);
        if (border == border_inherit) continue;
        if (dist < nearest) {
            nearest = dist;
            style = border;
        }
        if (border == border_tiled) continue;
        float nearness = coverPull(d);
        pull[border] += nearness;
        pulled += nearness;
    }
    vec2 bend = vec2(smoothNoise(p * 0.91 + vec2(11, 3)), smoothNoise(p * 0.91 + vec2(-7, 23))) - 0.5;
    if (style == border_tiled && own >= 0) return sampleGroundCover(own, patternUV, finish);
    float styled = smoothstep(0.0, borderFull, pulled);
    CoverEdge blend = coverEdge(border_inherit, p, bend);
    blend.offset *= 1.0 - styled;
    blend.sharpness *= 1.0 - styled;
    blend.grain *= 1.0 - styled;
    for (int s = 0; s < borderCount; ++s) {
        if (pull[s] == 0.0) continue;
        CoverEdge e = coverEdge(s, p, bend);
        float part = styled * pull[s] / pulled;
        blend.offset += part * e.offset;
        blend.sharpness += part * e.sharpness;
        blend.grain += part * e.grain;
    }
    vec2 shifted = q + blend.offset;
    ivec2 middle = ivec2(floor(shifted + 0.5));
    for (int j = -coverRadius; j <= coverRadius; ++j) for (int i = -coverRadius; i <= coverRadius; ++i) {
        ivec2 c = middle + ivec2(i, j);
        if (!coverMeets(c, p, height)) continue;
        float weight = coverPull(shifted - vec2(c));
        share[groundCoverOf(c)] += weight;
        total += weight;
    }
    if (total == 0.0) return sampleGroundCover(groundCoverOf(groundSurfaceCell(at.xz)), patternUV, finish);
    vec3 color = vec3(0);
    finish = vec2(0);
    float sum = 0.0;
    for (int t = 0; t < coverCount; ++t) {
        if (share[t] <= 0.0) continue;
        if (share[t] >= total) return sampleGroundCover(t, patternUV, finish);
        vec2 edge = mat2(0.8, 0.6, -0.6, 0.8) * p * coverEdgeScale[t] + vec2(17, 31) * float(t);
        float grain = blend.grain > 0.0 ? mix(1.0, 0.55 + 0.9 * smoothNoise(edge), blend.grain) : 1.0;
        float weight = pow(share[t] / total * grain, blend.sharpness);
        vec2 coverFinish;
        color += weight * sampleGroundCover(t, patternUV, coverFinish);
        finish += weight * coverFinish;
        sum += weight;
    }
    finish /= sum;
    return color / sum;
}

const float rampEase = 0.5;
const float rampMeet = 0.02;

float easedSlope(vec2 p, int axis) {
    ivec2 c = groundCellOf(p);
    vec4 k = groundCellData(c);
    float own = cellSlope(k)[axis];
    float d = (p - groundCellCentre(c))[axis];
    float inside = groundHalfCell - abs(d);
    float band = rampEase * groundCell;
    if (inside >= band) return own;
    ivec2 across = ivec2(0);
    across[axis] = d >= 0.0 ? 1 : -1;
    ivec2 m = c + across;
    vec4 next = groundCellData(m);
    if (hasCorners(next) || wetCell(next) != wetCell(k)) return own;
    vec2 edge = p;
    edge[axis] = groundCellCentre(c)[axis] + sign(d) * groundHalfCell;
    if (abs(cellRise(k, c, edge) - cellRise(next, m, edge)) > rampMeet) return own;
    return mix(0.5 * (own + cellSlope(next)[axis]), own, smoothstep(0.0, band, inside));
}

vec3 easedGroundNormal(vec2 p) {
    if (groundFlat || hasCorners(groundCellData(groundCellOf(p)))) return vec3(0.0);
    return normalize(vec3(-easedSlope(p, 0), 1.0, -easedSlope(p, 1)));
}

float groundRise(vec2 p) {
    return groundFlat ? 0.0 : cellLevel(groundSurface(p));
}

const float eclipseWidth = 0.45, eclipseShade = 0.46, eclipseNarrowing = 1.8, lipWidth = 0.13, lipLift = 0.13;

void addRim(inout vec2 rim, float rise, float gap, float sideways) {
    float height = smoothstep(groundStride, groundStep, abs(rise));
    if (rise > 0.0) rim.x = max(rim.x, height * (1.0 - smoothstep(0.0, eclipseWidth, max(gap, eclipseNarrowing * sideways))));
    else rim.y = max(rim.y, height * (1.0 - smoothstep(0.0, lipWidth, gap)));
}

float riseOver(vec4 k, ivec2 c, vec2 p, float y) {
    float rise = cellRise(k, c, p) - y;
    return rise < 0.0 ? min(max(rise, cellWater(k) - y), 0.0) : rise;
}

// Highest ground in a cell's tile and the ring around it.
float riseBound(ivec2 c) {
    int side = groundSide(), tiles = side >> riseShift;
    ivec2 t = (c >> riseShift) & (tiles - 1);
    int i = t.y * tiles + t.x;
    return texelFetch(groundData, ivec2(i / 4 % side, reliefPlanes * side + i / 4 / side), 0)[i % 4];
}

void addCellRim(inout vec2 rim, ivec2 c, vec2 p, float y, vec2 lean, vec2 side) {
    vec2 centre = groundCellCentre(c);
    vec2 local = p - centre;
    float sideReach = groundHalfCell * (abs(side.x) + abs(side.y)) + eclipseWidth / eclipseNarrowing;
    if (any(greaterThan(abs(centre), groundExtent)) || abs(dot(local, side)) >= sideReach) return;
    vec4 k = groundCellData(c);
    float rise = riseOver(k, c, centre + clamp(local, -groundHalfCell, groundHalfCell), y);
    vec2 seen = local + lean * max(rise, 0.0);
    vec2 toward = seen - clamp(seen, -groundHalfCell, groundHalfCell);
    float gap = length(toward);
    if (hasCorners(k)) for (int n = 0; n < turns.length(); ++n) {
        int profile = cornerProfile(k, n);
        if (profile < 0) continue;
        vec4 bank = bankProfiles[profile];
        vec2 q = cornerLocal(seen, n);
        if (clippedCorner(bank, clamp(q, 0.0, groundCell))) gap = bankDistance(bank, q);
        ivec2 outside = c + cornerOutside(profile, turns[n]);
        float beyond = riseOver(groundCellData(outside), outside, p, y);
        q = cornerLocal(local + lean * max(beyond, 0.0), n);
        bool within = all(greaterThanEqual(q, vec2(0.0))) && clippedCorner(bank, q);
        addRim(rim, beyond, within ? 0.0 : bankDistance(bank, q), 0.0);
    }
    addRim(rim, rise, gap, abs(dot(toward, side)));
}

// Eclipse shade (x), lip (y). Ground hides its own footprint moved away from the eye by lean per unit of height.
vec2 terrainRim(vec3 at, vec2 lean) {
    vec2 rim = vec2(0.0);
    float y = at.y - floorY;
    int major = abs(lean.x) > abs(lean.y) ? 0 : 1;
    float run = max(abs(lean[major]), 0.0001);
    vec2 side = vec2(-lean.y, lean.x) / max(length(lean), 0.0001);
    int rows = int(ceil((max(groundHighest - y, 0.0) * run + eclipseWidth) / groundCell));
    ivec2 tile = ivec2(1 << 20);
    float bound = 0.0;
    for (int row = -1; row <= rows; ++row) {
        ivec2 c = groundCellOf(at.xz + float(row) * groundCell / run * lean);
        if (!groundCellInside(c)) continue;
        if (row > 1) {
            if (c >> riseShift != tile) {
                tile = c >> riseShift;
                bound = riseBound(c) - y;
            }
            if (bound * run < float(row - 1) * groundCell - eclipseWidth) continue;
        }
        for (int column = -1; column <= 1; ++column) {
            ivec2 beside = c;
            beside[1 - major] += column;
            addCellRim(rim, beside, at.xz, y, lean, side);
        }
    }
    return rim;
}

float floorSight(vec2 at) {
    float range = sightRange(at, true);
    return range > 0.0 ? range * groundTransmission(sightCircle.xy, at) : 0.0;
}

const float sunShadowDepth = 0.70;

float directionalDepthGap(sampler2D depthMap, vec3 p, vec2 gradient, ivec2 tap, ivec2 size, float bias) {
    tap = clamp(tap, ivec2(0), size - 1);
    vec2 delta = (vec2(tap) + 0.5) / vec2(size) - p.xy;
    float reference = clamp(p.z + dot(gradient, delta) - bias, 0.0, 1.0);
    return reference - texelFetch(depthMap, tap, 0).r;
}

// Compare before interpolating so a moving receiver never snaps to a shadow texel.
vec2 shadowSample(vec4 gaps, vec2 fraction) {
    vec2 sampleSum = vec2(0.0);
    for (int y = 0; y <= 1; ++y) for (int x = 0; x <= 1; ++x) {
        float gap = gaps[2 * y + x];
        if (gap > 0.0) {
            float weight = (x == 0 ? 1.0 - fraction.x : fraction.x) * (y == 0 ? 1.0 - fraction.y : fraction.y);
            sampleSum += weight * vec2(1.0, gap);
        }
    }
    return sampleSum;
}

vec4 shadowGaps(sampler2D depthMap, ivec2 lo, vec3 p, vec2 gradient, float bias, ivec2 size) {
    return vec4(directionalDepthGap(depthMap, p, gradient, lo, size, bias),
                directionalDepthGap(depthMap, p, gradient, lo + ivec2(1, 0), size, bias),
                directionalDepthGap(depthMap, p, gradient, lo + ivec2(0, 1), size, bias),
                directionalDepthGap(depthMap, p, gradient, lo + ivec2(1, 1), size, bias));
}

vec2 directionalShadowSample(sampler2D depthMap, vec2 pixel, vec3 p, vec2 gradient, float bias, ivec2 size) {
    return shadowSample(shadowGaps(depthMap, ivec2(floor(pixel)), p, gradient, bias, size), fract(pixel));
}

float spiralTap(int i, int count, out float weight) {
    float t = (float(i) + 0.5) / float(count);
    weight = 2.0 * (1.0 - t) / float(count);
    return sqrt(t);
}

float spiralShadow(sampler2D depthMap, vec2 pixel, vec3 p, vec2 gradient, float bias, ivec2 size, float radius, int samples, vec2 spoke) {
    float coverage = 0.0;
    for (int i = 0; i < samples; ++i) {
        float weight;
        float reach = spiralTap(i, samples, weight);
        coverage += weight * directionalShadowSample(depthMap, pixel + radius * reach * spoke, p, gradient, bias, size).x;
        spoke = goldenTurn * spoke;
    }
    return coverage;
}

vec2 shadowGradient(vec3 dx, vec3 dy) {
    float det = dx.x*dy.y - dx.y*dy.x;
    return abs(det) > 1e-12
        ? vec2(dx.z*dy.y - dy.z*dx.y, dx.x*dy.z - dy.x*dx.z) / det
        : vec2(0);
}

float sunlightVisibility(float cosine, vec3 p, vec3 dx, vec3 dy, bool relief) {
    if (any(lessThan(p, vec3(0.0))) || any(greaterThan(p, vec3(1.0)))) return 1.0;
    vec2 gradient = shadowGradient(dx, dy);
    ivec2 size = textureSize(sunlightDepth, 0);
    vec2 pixel = p.xy * vec2(size) - 0.5;
    float bias = mix(0.00010, 0.000035, cosine);
    ivec2 lo = ivec2(floor(pixel));
    vec4 gaps = shadowGaps(sunlightDepth, lo, p, gradient, bias, size);
    vec4 left = vec4(directionalDepthGap(sunlightDepth, p, gradient, lo + ivec2(-1, 0), size, bias), gaps.x,
                     directionalDepthGap(sunlightDepth, p, gradient, lo + ivec2(-1, 1), size, bias), gaps.z);
    vec4 right = vec4(gaps.y, directionalDepthGap(sunlightDepth, p, gradient, lo + ivec2(2, 0), size, bias),
                      gaps.w, directionalDepthGap(sunlightDepth, p, gradient, lo + ivec2(2, 1), size, bias));
    vec4 above = vec4(directionalDepthGap(sunlightDepth, p, gradient, lo + ivec2(0, -1), size, bias),
                      directionalDepthGap(sunlightDepth, p, gradient, lo + ivec2(1, -1), size, bias), gaps.xy);
    vec4 below = vec4(gaps.zw, directionalDepthGap(sunlightDepth, p, gradient, lo + ivec2(0, 2), size, bias),
                      directionalDepthGap(sunlightDepth, p, gradient, lo + ivec2(1, 2), size, bias));
    vec2 f = fract(pixel);
    vec2 prev = (pixel - 1.0) - vec2(lo - 1);
    vec2 next = (pixel + 1.0) - vec2(lo + 1);
    vec2 center = shadowSample(gaps, f);
    vec2 horizontal = shadowSample(left, vec2(prev.x, f.y)) + shadowSample(right, vec2(next.x, f.y));
    vec2 vertical = shadowSample(above, vec2(f.x, prev.y)) + shadowSample(below, vec2(f.x, next.y));
    vec2 blockers = 0.5 * center + 0.125 * (horizontal + vertical);
    float spread = smoothstep(0.5, 1.5, min(horizontal.x, vertical.x));
    if (spread == 0.0) return 1.0 - sunShadowDepth * blockers.x;
    float gapTexels = blockers.y / blockers.x * sunDepthSpan * float(size.x) / sunExtent;
    float radius = relief ? clamp(1.8 + 0.23 * gapTexels, 1.8, 22.0)
                          : clamp(1.2 + 0.15 * gapTexels, 1.2, 14.0);
    float soft = spiralShadow(sunlightDepth, pixel, p, gradient, bias, size, radius, 24, vec2(1.0, 0.0));
    float coverage = mix(blockers.x, soft, spread);
    return 1.0 - sunShadowDepth * coverage;
}

float lightningVisibility(vec3 p, vec3 dx, vec3 dy, float cosine) {
    if (any(lessThan(p, vec3(0.0))) || any(greaterThan(p, vec3(1.0)))) return 1.0;
    vec2 gradient = shadowGradient(dx, dy);
    ivec2 size = textureSize(lightningDepth, 0);
    vec2 pixel = p.xy * vec2(size) - 0.5;
    float bias = mix(0.00021, 0.00006, cosine);
    float coverage = spiralShadow(lightningDepth, pixel, p, gradient, bias, size, 3.6, 8, vec2(1.0, 0.0));
    return 1.0 - 0.97 * coverage;
}

// Resolve each tap's cube face across atlas seams.
float lanternSample(vec3 direction, vec3 normal, float bias, out float separationRatio) {
    separationRatio = 0.0;
    vec3 a = abs(direction);
    float z = max(max(a.x, a.y), a.z);
    if (z <= lanternClip.x || z >= lanternClip.y) return 1.0;
    int face;
    if (z == a.x) face = direction.x > 0.0 ? positiveFace.x : negativeFace.x;
    else if (z == a.y) face = direction.y > 0.0 ? positiveFace.y : negativeFace.y;
    else face = direction.z > 0.0 ? positiveFace.z : negativeFace.z;
    vec2 p = vec2(dot(direction, faceRight[face]), dot(direction, faceUp[face]));
    vec2 uv = 0.5 * (p / z + 1.0);
    ivec2 tile = ivec2(face % ATLAS_COLUMNS, face / ATLAS_COLUMNS);
    int faceWidth = textureSize(lanternDepth, 0).x / ATLAS_COLUMNS;
    float n = lanternClip.x;
    float f = lanternClip.y;
    // Interpolate light coverage after the depth test. Keep all four taps on this face.
    vec2 projected = uv * float(faceWidth) - 0.5;
    vec2 pixel = clamp(projected, vec2(0), vec2(faceWidth - 1));
    ivec2 lo = ivec2(floor(pixel));
    ivec2 hi = min(lo + 1, ivec2(faceWidth - 1));
    ivec2 origin = tile * faceWidth;
    vec4 depths = vec4(texelFetch(lanternDepth, origin + lo, 0).r,
                       texelFetch(lanternDepth, origin + ivec2(hi.x, lo.y), 0).r,
                       texelFetch(lanternDepth, origin + ivec2(lo.x, hi.y), 0).r,
                       texelFetch(lanternDepth, origin + hi, 0).r);
    // Reciprocal depth is linear across the projection of the receiver's plane.
    float plane = dot(normal, direction);
    vec2 gradient = abs(plane) > 0.0001
        ? 2.0 * vec2(dot(normal, faceRight[face]), dot(normal, faceUp[face])) / (float(faceWidth) * plane)
        : vec2(0.0);
    vec4 offsetsX = vec4(lo.x, hi.x, lo.x, hi.x) - projected.x;
    vec4 offsetsY = vec4(lo.y, lo.y, hi.y, hi.y) - projected.y;
    vec4 receiver = clamp(1.0 / max(z - bias, n) + offsetsX * gradient.x + offsetsY * gradient.y, 1.0 / f, 1.0 / n);
    float projection = f / (f - n);
    vec4 reference = projection * (1.0 - n * receiver);
    vec4 gap = (reference - depths) / (projection * n * receiver);
    separationRatio = max(0.0, max(max(gap.x, gap.y), max(gap.z, gap.w)));
    vec4 lit = step(reference, depths);
    vec2 fxy = fract(pixel);
    return mix(mix(lit.x, lit.y, fxy.x), mix(lit.z, lit.w, fxy.x), fxy.y);
}

float lanternVisibility(vec3 direction, vec3 normal, float cosine) {
    vec3 axis = abs(normal.y) < 0.9 ? vec3(0,1,0) : vec3(1,0,0);
    vec3 tangent = normalize(cross(normal, axis));
    vec3 bitangent = cross(normal, tangent);
    float bias = mix(0.011, 0.0035, cosine);
    const float emitterRadius = 0.23;
    float separation = 0.0;
    float blockers = 0.0;
    vec2 spoke = vec2(1, 0);
    for (int i = 0; i < 5; ++i) {
        float ratio;
        lanternSample(direction + (tangent * spoke.x + bitangent * spoke.y) * (0.14 * sqrt(float(i))), normal, bias, ratio);
        if (ratio > 0.0) {
            separation += ratio;
            blockers += 1.0;
        }
        spoke = goldenTurn * spoke;
    }
    if (blockers == 0.0) return 1.0;
    float radius = clamp(0.025 + emitterRadius * separation / blockers, 0.025, 0.55);
    const int count = 28;
    float sum = 0.0;
    for (int i = 0; i < count; i++) {
        float weight;
        vec3 offset = (tangent * spoke.x + bitangent * spoke.y) * (spiralTap(i, count, weight) * radius);
        float ratio;
        sum += weight * lanternSample(direction + offset, normal, bias, ratio);
        spoke = goldenTurn * spoke;
    }
    return clamp(sum, 0.0, 1.0);
}

const float lanternPower = 6.4, brazierPower = 10.0;

float lightWindow(float d2, float reach) {
    float w = max(1.0 - d2 / (reach * reach), 0.0);
    return w * w;
}

float lightAttenuation(float power, float d2) {
    return power / (fireSoftening + d2);
}

float fireStrength(vec3 delta, float power) {
    float d2 = dot(delta, delta);
    return lightAttenuation(power * lightWindow(d2, fireRange), d2);
}

vec3 firelight(vec3 hue, vec3 source, vec3 n, float power, bool shadowed, vec3 receiverNormal) {
    vec3 delta = source - position;
    vec3 scaled = shadowed ? delta / lanternScale : delta;
    if (dot(scaled, scaled) >= fireRange*fireRange) return vec3(0);
    float incidence = max(dot(n, delta * inversesqrt(max(dot(delta, delta), 0.001))), 0.0);
    if (incidence == 0.0) return vec3(0);
    float visibility = shadowed && !skipShadows ? lanternVisibility(-delta, receiverNormal, incidence) : 1.0;
    return hue * incidence * fireStrength(scaled, power) * visibility;
}

bool fireReaches(vec3 source) {
    vec3 delta = source - position;
    return dot(delta, delta) < fireRange*fireRange;
}

// Frost bowls store their power below zero and burn without flicker.
const vec3 frostColor = vec3(0.34, 0.66, 1.0);

float brazierIntensity(vec3 source) {
    return brazierPower * fireFlicker(source);
}

const float rippleTimeScale = 0.125;
const int waveTrains = 5;
// Direction (xy), wavenumber (z), steepness (w). Trains alternate chop fields.
const vec4 waveTrain[waveTrains] = vec4[](
    vec4(0.94, 0.34, 1.1, 0.12), vec4(0.72, -0.69, 1.7, 0.11), vec4(0.98, 0.17, 2.6, 0.10), vec4(0.50, 0.87, 4.0, 0.08),
    vec4(-0.31, 0.95, 5.8, 0.05));
const float chopScale = 0.21, chopDrift = 0.011, chopCalm = 0.65, chopRough = 1.3;
const float waterIndex = 1.33;
const float waterF0 = (waterIndex - 1.0) * (waterIndex - 1.0) / ((waterIndex + 1.0) * (waterIndex + 1.0));
const vec3 skyHorizon = vec3(0.74, 0.83, 0.92), skyZenith = vec3(0.22, 0.44, 0.76);
const int shoreRidges = 3;
const float ridgeSpacing = 0.3, ridgeSpeed = 0.05, ridgeWidth = 0.045, ridgeFoam = 0.3;
const float murkOpacity = 0.985, murkPatchOpacity = 0.995;
const vec3 murkScum = vec3(0.70, 0.75, 0.43);
const vec3 soupSkin = vec3(0.79, 0.67, 0.49);
const vec3 soupFat = vec3(0.74, 0.49, 0.20);

const vec3 spillFroth = mix(foamColor, vec3(0.73, 0.84, 0.83), 0.68);

vec3 scumOf(int liquid) {
    return liquid == soupLiquid ? soupSkin : liquid == murkLiquid ? murkScum : foamColor;
}

vec3 frothOf(int liquid, int look) {
    return liquid == clearLiquid ? spillFroth : liquidDye(scumOf(liquid), look);
}

float tunedOpacity(float natural, float gain) {
    return gain <= 1.0 ? natural * gain : mix(natural, 1.0, gain - 1.0);
}

float fatBeads(vec2 p, float footprint, float tile, vec2 sizes, ivec2 salt) {
    vec2 at = p / tile;
    ivec2 cell = ivec2(floor(at));
    uint seed = patchHash(cell + salt);
    if ((seed >> 24) < 96u) return 0.0;
    float size = mix(sizes.x, sizes.y, pow(float((seed >> 16) & 0xffu) / 255.0, 2.2));
    vec2 center = mix(vec2(0.25), vec2(0.75), vec2(seed & 0xffu, (seed >> 8) & 0xffu) / 255.0) * tile;
    float reach = length(fract(at) * tile - center);
    float blur = clamp(footprint * 0.55, 0.008, 0.08);
    float bead = 1.0 - smoothstep(size - blur, size + blur, reach);
    return bead * (1.0 - 0.42 * smoothstep(0.35 * size, size, reach));
}

vec3 soupColor(vec2 p, float bank, float footprint) {
    vec2 drift = vec2(0.011, -0.008) * time;
    vec2 warp = vec2(smoothNoise(p * 0.55 + drift), smoothNoise(p.yx * 0.63 - drift + 23.0)) - 0.5;
    vec2 q = p + 1.7 * warp;
    float fold = 0.66 * smoothNoise(q * 1.2 - drift) + 0.34 * smoothNoise(q * 3.3 + drift + 11.0);
    vec3 body = mix(soupDeep, soupThin, smoothstep(0.24, 0.76, fold));
    vec2 flow = p + 0.5 * warp + drift * 1.6;
    float fat = max(fatBeads(flow, footprint, 0.62, vec2(0.05, 0.13), ivec2(31, 877)),
                    fatBeads(flow + 0.29, footprint, 0.34, vec2(0.02, 0.055), ivec2(6043, 149)));
    fat *= smoothstep(0.40, 0.66, smoothNoise(flow * 0.9 - 37.0));
    float skin = smoothstep(0.30, 0.95, bank * (0.72 + 0.56 * smoothNoise(p * 4.1 + 3.0)));
    return mix(mix(body, soupFat, 0.85 * fat), soupSkin, 0.6 * skin);
}

vec3 lavaCrust(float heat) {
    return mix(vec3(0.16, 0.12, 0.15), vec3(0.43, 0.165, 0.105), heat);
}

vec3 lavaMelt(float heat) {
    return mix(lavaDeep, lavaThin, heat);
}

vec3 lavaColor(vec2 p, float bank, float thickness, float footprint) {
    vec2 drift = vec2(0.017, -0.012) * time;
    vec2 flow = p + drift;
    float heat = smoothNoise(flow * 1.37 - drift * 1.6);
    vec2 warp = vec2(heat, smoothNoise(flow * 1.85 + 19.0)) - 0.5;
    vec2 folds = vec2(smoothNoise(flow * 4.2 + 7.0), smoothNoise(flow * 3.8 - 31.0)) - 0.5;
    vec2 cells = (flow + warp * 0.36 + folds * 0.09) * 1.68;
    ivec2 tile = ivec2(floor(cells));
    vec2 near = vec2(8.0);
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        ivec2 offset = ivec2(x,y);
        uint seed = patchHash(tile + offset);
        vec2 center = vec2(seed & 255u, (seed >> 8) & 255u) / 255.0;
        vec2 delta = vec2(offset) + 0.16 + center * 0.68 - fract(cells);
        float d = dot(delta, delta);
        near = vec2(min(near.x, d), min(near.y, max(near.x, d)));
    }
    float edge = near.y - near.x;
    float grain = smoothNoise(flow * 6.0);
    float split = smoothstep(0.24, 0.78, heat * 0.69 + grain * 0.31);
    float spread = 0.026 + 0.19 * split + min(0.12, footprint);
    float vein = 1.0 - smoothstep(0.0, spread, edge);
    float ember = 1.0 - smoothstep(0.0, 0.52, edge);
    float cooling = mix(0.52, 1.0, bank);
    vec3 crust = lavaCrust(0.55 * heat + 0.45 * grain);
    vec3 melt = lavaMelt(heat);
    float cracks = 0.27 * ember + (0.27 + 0.58 * split) * vein + 0.22 * (1.0 - thickness);
    return mix(crust, melt, cooling * min(1.0, cracks) * (0.67 + 0.33 * heat));
}

vec3 spillColor(vec3 bank, vec2 outside, int liquid, int look) {
    vec4 lower = groundSurface(outside);
    float foot = floorY + max(cellLevel(lower), cellWater(lower));
    float lip = floorY + cellWater(groundSurface(2.0 * position.xz - outside));
    float fall = max(0.0, lip - position.y);
    float travel = sqrt(0.035 + 2.0 * fall / standardGravity) - time * spillSpeed[liquid];
    float lane = smoothNoise(position.xz * 4.5);
    float phase = smoothNoise(position.xz * 8.0 + 5.0);
    float run = smoothNoise(vec2(lane * 3.0, travel * 5.0 + phase * 1.6));
    float churn = 1.0 - smoothstep(0.01, 0.05 + 0.19 * run, position.y - foot);
    float crest = 1.0 - smoothstep(0.0, 0.06 + 0.10 * phase, fall);
    float bubbles = smoothstep(0.57, 0.86, run);
    vec3 body = liquid == soupLiquid ? mix(soupDeep, soupThin, 0.5 * lane + 0.5 * run)
              : liquid == murkLiquid ? mix(murkDeep, murkThin, lane)
                                     : mix(clearDeep, clearThin, 0.14 + 0.45 * lane + 0.41 * run);
    vec3 sheet = mix(bank, liquidDye(body, look), tunedOpacity(spillBody[liquid], liquidOpacity(look)));
    return mix(sheet, frothOf(liquid, look), max(max(0.58 * churn, 0.20 * crest), bubbles * 0.32));
}

float streamNoise(vec2 across, float along) {
    float slice = floor(along);
    float t = along - slice;
    vec2 near = vec2(17.0, 31.0) * mod(slice, 64.0), far = vec2(17.0, 31.0) * mod(slice + 1.0, 64.0);
    return mix(smoothNoise(across + near), smoothNoise(across + far), t * t * (3.0 - 2.0 * t));
}

vec2 torrentStrands(vec2 p, float air, float grain) {
    float ropes = streamNoise(p * 4.6 * grain, 6.5 * air * grain);
    float strands = streamNoise(p * 13.0 * grain + 7.0, 15.0 * air * grain);
    return vec2(ropes, strands);
}

vec3 torrentColor(int liquid, int look, float lip, float pool, float footprint, inout vec3 n) {
    float drop = max(0.0, lip - position.y), above = max(0.0, position.y - pool);
    float grain = torrentGrain[liquid];
    float air = sqrt(0.035 + 2.0 * drop / standardGravity) - time * torrentSpeed[liquid];
    vec2 p = position.xz;
    vec2 side = normalize(vec2(-n.z, n.x) + vec2(0.0001, 0.0));
    const float stride = 0.035;
    vec2 flow = torrentStrands(p, air, grain);
    vec2 beside = torrentStrands(p + side * stride, air, grain);
    float resolved = 1.0 - smoothstep(0.02, 0.08, footprint);
    float relief = dot(flow - beside, vec2(0.62, 0.38 * resolved));
    float body = smoothstep(0.02, 0.35, drop);
    n = normalize(n + vec3(side.x, 0.0, side.y) * clamp(2.6 * relief, -0.7, 0.7) * body);
    float broken = 0.58 * flow.x + 0.42 * mix(0.5, flow.y, resolved);
    float boil = streamNoise(p * 5.2, time * 2.3 * grain);
    float churn = 1.0 - smoothstep(0.03, 0.14 + 0.62 * boil * boil + 0.16 * flow.x, above);
    float aeration = smoothstep(0.1, 2.1, drop);
    if (liquid == lavaLiquid) {
        float rafts = smoothstep(0.46, 0.62, broken + 0.07 * aeration) * (1.0 - 0.8 * churn);
        vec3 melt = lavaMelt(clamp(1.35 * flow.y - 0.12 + 0.5 * churn, 0.0, 1.0));
        return liquidDye(mix(melt, lavaCrust(flow.x * 0.8), 0.86 * rafts), look);
    }
    vec3 deep = liquid == soupLiquid ? soupDeep : liquid == murkLiquid ? murkDeep : clearDeep;
    vec3 thin = liquid == soupLiquid ? soupThin : liquid == murkLiquid ? murkThin : clearThin;
    vec3 sheet = liquidDye(mix(deep, thin, smoothstep(0.22, 0.78, 0.7 * flow.x + 0.3 * flow.y) * mix(0.55, 1.0, aeration)), look);
    float white = smoothstep(mix(0.70, 0.40, aeration), mix(0.88, 0.70, aeration), broken);
    return mix(sheet, frothOf(liquid, look), max(0.92 * churn, white * mix(0.38, 0.86, aeration)));
}

const float surgeReach = 2.0 * groundCell, torrentDepth = 0.5 * pondDepth;

// Distance to deep water pouring in from above (x) and to lower water this sheet pours into (y).
vec2 torrentEdges(vec2 p, float level, float depth) {
    vec2 edges = vec2(surgeReach);
    ivec2 home = groundCellOf(p);
    for (int j = -2; j <= 2; ++j) for (int i = -2; i <= 2; ++i) {
        ivec2 m = home + ivec2(i, j);
        vec2 centre = groundCellCentre(m);
        vec2 local = p - centre;
        vec2 nearest = clamp(local, -groundHalfCell, groundHalfCell);
        vec2 toward = local - nearest;
        float d = length(toward);
        if (d >= max(edges.x, edges.y)) continue;
        vec4 k = groundCellData(m);
        float rise = cellWater(k) - level;
        if (!wetCell(k) || abs(rise) < 0.01 || (!hasCorners(k) && any(notEqual(cellSlope(k), vec2(0.0))))) continue;
        bool source = rise > 0.0;
        if ((source ? cellWater(k) - cellLevel(k) : depth) < torrentDepth || d >= (source ? edges.x : edges.y)) continue;
        vec2 rim = d > 0.02 ? centre + nearest + toward * (0.02 / d) : p;
        if (abs(cellWater(groundCellData(groundCellOf(rim))) - level) > 0.01) continue;
        if (source) edges.x = d; else edges.y = d;
    }
    return edges;
}

float plungeSurge(vec2 p, float plunge) {
    float face = max(0.0, plunge - torrentReach);
    float boil = streamNoise(p * 4.4, time * 1.9);
    float swirl = smoothNoise(p * 3.1 - 9.0);
    float lace = smoothNoise(vec2(face * 9.0 - time * 2.4, swirl * 5.0));
    float churn = 1.0 - smoothstep(0.02, 0.10 + 0.42 * boil, face);
    float spent = 1.0 - smoothstep(0.10, surgeReach - torrentReach, face);
    return max(churn * (0.52 + 0.34 * boil), 0.62 * spent * smoothstep(0.50, 0.74, lace));
}

float brinkRace(vec2 p, float brink) {
    float pull = 1.0 - smoothstep(0.0, surgeReach, brink);
    float lane = smoothNoise(p * 5.3 + 3.0);
    float streak = smoothNoise(vec2(lane * 4.0, 4.2 * sqrt(brink + 0.04) + time * 1.35));
    return 0.46 * pull * smoothstep(0.52, 0.80, streak);
}

// A dye shifts each channel's cap by as much as it shifts the liquid's own color.
vec3 keepHue(vec3 color, float opacity, int liquid, int look) {
    vec3 natural = liquid == soupLiquid ? mix(soupDeep, soupThin, 0.5) : mix(murkDeep, murkThin, 0.5);
    vec3 dyed = liquidDye(natural, look);
    float dyedLuma = dot(dyed, gradeLuma);
    if (dyedLuma < 0.001) return color;
    float luma = dot(color, gradeLuma);
    vec3 cap = liquid == soupLiquid ? vec3(1.0 / gradeLuma.r, 0.97, 0.72) : vec3(0.93, 1.0 / gradeLuma.g, 0.74);
    vec3 most = luma * cap * (dyed / natural) * (dot(natural, gradeLuma) / dyedLuma);
    float strongest = max(dyed.r, max(dyed.g, dyed.b));
    vec3 carrier = dyed.g >= strongest ? vec3(0, 1, 0) : dyed.r >= strongest ? vec3(1, 0, 0) : vec3(0, 0, 1);
    vec3 held = mix(min(color, most), color, carrier);
    held = min(held + carrier * (dot(color - held, gradeLuma) / dot(carrier, gradeLuma)), most);
    float tint = smoothstep(0.1, 0.75, opacity) * (1.0 - smoothstep(0.55, 0.92, luma));
    return mix(color, held, tint);
}

// The slider sets how solid the sheet is at its usual depth, and thinner liquid clears from there.
float liquidCover(int liquid, int look, bool shallows, float full, float bank, float thickness) {
    float usual = shallows ? shallowDepth : pondDepth;
    float share = pow(usual / pondDepth, thinning[liquid]);
    float seen = 1.0 - pow(1.0 - full, share);
    float banked = 1.0 - pow(1.0 - full * bank, share);
    float solid = tunedOpacity(seen * (shallows ? shallowBody[liquid] : 1.0), liquidOpacity(look)) * banked / seen;
    return 1.0 - pow(1.0 - min(solid, 0.999), pow(thickness / usual, thinning[liquid]));
}

const float causticFloor = 0.3;

// Slope (xy), Laplacian (z). swell is the longest crest's strength (0 to 1).
vec3 waterWaves(vec2 p, out float swell) {
    vec3 w = vec3(0.0);
    swell = 0.0;
    vec2 drift = vec2(1.0, -0.7) * (time * chopDrift);
    vec2 chop = vec2(smoothNoise(p * chopScale + drift), smoothNoise(p.yx * (chopScale * 1.37) - drift + 17.0));
    chop = mix(vec2(chopCalm), vec2(chopRough), chop);
    for (int i = 0; i < waveTrains; ++i) {
        vec2 d = normalize(waveTrain[i].xy);
        float k = waveTrain[i].z;
        float a = waveTrain[i].w * ((i & 1) == 0 ? chop.x : chop.y);
        float phase = k * dot(d, p) - sqrt(standardGravity * k) * (time * rippleTimeScale) + 2.4 * float(i);
        w.xy += d * (a * cos(phase));
        w.z -= a * k * sin(phase);
        if (i == 0) swell = 0.5 + 0.5 * sin(phase);
    }
    return w;
}

float shoreRipples(vec2 p, float shore, float shoreWidth, float swell) {
    float s = (shore + time * ridgeSpeed) / ridgeSpacing;
    float ridge = floor(s);
    float fromCrest = min(fract(s), 1.0 - fract(s)) * ridgeSpacing;
    float width = max(shoreWidth, ridgeWidth);
    float line = 1.0 - smoothstep(ridgeWidth * 0.5, width + ridgeWidth * 0.5, fromCrest);
    float reach = 1.0 - smoothstep(0.0, ridgeSpacing * float(shoreRidges), shore);
    float strength = mix(0.35, 1.0, smoothNoise(p * 1.7 + vec2(ridge * 3.1, ridge * 1.3)));
    return ridgeFoam * line * reach * strength * (0.5 + 0.5 * swell);
}

const float rippleWave = 0.14, rippleSlope = 0.55;
const float footstepSlope = 1.55, footstepCrest = 0.48, footstepWidth = 0.045;

float ringResolved(float footprint) {
    return smoothstep(0.5, 1.5, rippleWave / footprint);
}

float ringProfile(float x) {
    float k = 6.2831853 / rippleWave;
    float g = exp(-x * x / (rippleRing * rippleRing));
    float rise = cos(k * x) - sin(k * x) * 2.0 * x / (k * rippleRing * rippleRing);
    return rise * g;
}

vec2 ringSlope(vec2 d, float front, float fade) {
    float r = length(d);
    return d / max(r, 0.0001) * (ringProfile(r - front) * fade);
}

bool insideLightBounds(vec4 bounds) {
    return all(greaterThanEqual(position.xz, bounds.xy)) && all(lessThanEqual(position.xz, bounds.zw));
}

vec3 wakeRipples(vec3 p, float footprint) {
    if (wakeCount == 0 || !insideLightBounds(wakeBounds)) return vec3(0.0);
    float resolved = ringResolved(footprint);
    vec2 slope = vec2(0.0);
    float crest = 0.0;
    if (resolved <= 0.0) return vec3(0.0);
    for (int i = 0; i < wakeCount; ++i) {
        int first = i * wakeStride;
        vec4 sheet = mapAt(wakeRow, first);
        if (abs(p.y - sheet[wake_y]) > wakeSheet) continue;
        vec2 d = p.xz - vec2(sheet[wake_x], sheet[wake_z]);
        float distanceSq = dot(d, d);
        if (distanceSq > sheet[wake_bound_sq]) continue;
        vec4 detail = mapAt(wakeRow, first + 1);
        float radius = detail[wake_radius % 4];
        float a = atan(d.y, d.x);
        float seed = detail[wake_seed % 4];
        float front = radius * (1.0 + wakeLobes.x * sin(3.0 * a + seed) + wakeLobes.y * sin(5.0 * a + 2.0 * seed));
        float distance = sqrt(distanceSq);
        float offset = distance - front;
        float strength = detail[wake_strength % 4];
        float footstep = detail[wake_footstep % 4];
        slope += ringSlope(d, front, strength * mix(1.0, footstepSlope, footstep));
        if (footstep > 0.0) {
            float ridge = 1.0 - smoothstep(0.01, footstepWidth + 0.3 * footprint, abs(offset));
            crest = max(crest, strength * ridge);
        }
    }
    return vec3(slope * rippleSlope, crest * footstepCrest) * resolved;
}

float bubbleDome(vec2 at, float size, float t, float blur) {
    float radius = size * mix(0.45, 1.0, t);
    float dome = 1.0 - smoothstep(radius - blur, radius + blur, length(at));
    float gleam = 1.0 - smoothstep(radius * 0.16, radius * 0.42 + blur, length(at - radius * vec2(-0.34, -0.32)));
    return dome * (0.66 * gleam - 0.19) * smoothstep(0.0, 0.24, t) * (1.0 - smoothstep(0.83, 1.0, t));
}

float bubbleBurst(float size) { return 2.2 * size + 0.06; }

float bubbleLayer(vec2 p, float footprint, float tile, vec2 sizes, vec2 periods, ivec2 salt, inout vec2 slope) {
    ivec2 cell = ivec2(floor(p / tile));
    uint seed = patchHash(cell + salt);
    float period = mix(periods.x, periods.y, float(seed & 0xffu) / 255.0);
    float clock = time + period * float((seed >> 8) & 0xffffu) / 65536.0;
    uint spot = patchHash(cell + salt + int(floor(clock / period)) * ivec2(571, 2083));
    float size = mix(sizes.x, sizes.y, pow(float((spot >> 16) & 0xffu) / 255.0, 1.6));
    float domeTime = 0.3 + 1.7 * size, ringTime = 0.45 + 1.9 * size;
    float age = mod(clock, period);
    if (age >= domeTime + ringTime) return 0.0;
    // Only this tile draws the bubble, so its widest ring must stay inside.
    float widest = bubbleBurst(size);
    float inset = min(0.5, (widest + 2.0 * rippleRing) / tile);
    vec2 center = (vec2(cell) + mix(vec2(inset), vec2(1.0 - inset), vec2(spot & 0xffu, (spot >> 8) & 0xffu) / 255.0)) * tile;
    vec2 at = p - center;
    if (age < domeTime) return bubbleDome(at, size, age / domeTime, clamp(footprint * 0.55, 0.01, 0.11));
    float t = (age - domeTime) / ringTime;
    slope += ringSlope(at, mix(size, widest, t), smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.18, 1.0, t)));
    return 0.0;
}

float surfaceBubbles(vec2 p, float footprint, out vec2 slope) {
    vec2 rings = vec2(0.0);
    float dome = bubbleLayer(p, footprint, 2.4, vec2(0.08, 0.26), vec2(5.0, 16.0), ivec2(0), rings)
               + bubbleLayer(p, footprint, 1.3, vec2(0.04, 0.1), vec2(2.5, 9.0), ivec2(7919, 104729), rings);
    slope = rings * (rippleSlope * ringResolved(footprint));
    return dome;
}

float murkPatch(vec2 p) {
    vec2 drift = vec2(0.6, -0.4) * (time * 0.004);
    float n = 0.62 * smoothNoise(p * 0.31 + vec2(41, 7) + drift) + 0.38 * smoothNoise(p * 0.87 + vec2(-13, 29) - drift);
    return smoothstep(0.42, 0.74, n);
}

uniform vec3 rain;
const float dropMargin = 0.15;
const float rippleSize = 0.55, rippleCell = rippleSize * rippleMax, rippleRate = 1.3, rippleReach = 0.9;
const float spatterCell = 0.5, spatterRate = 0.9, spatterSpot = 0.04, spatterShade = 0.35, wetShade = 0.12;
const float dropFeather = 0.08;

float rainDrop(ivec2 cell, float size, float rate, out vec2 at, out float age) {
    float chance = rain[rain_density] * size * size / rate;
    if (chance <= 0.0) return 0.0;
    float clock = time * rate + float(patchHash(cell) & 0xffffu) / 65536.0;
    float cycle = floor(clock);
    age = clock - cycle;
    uint drop = patchHash(cell + int(cycle) * ivec2(7919, 3571));
    at = vec2(cell) + dropMargin + (1.0 - 2.0 * dropMargin) * vec2(drop & 0xffu, (drop >> 8) & 0xffu) / 255.0;
    return clamp((chance - float(drop >> 16) / 65536.0) / (dropFeather * chance), 0.0, 1.0);
}

// The grid keeps one size so a change in the rain never moves a ring. rippleReach bounds each ring in cells.
vec2 rainRipples(vec2 p, float footprint) {
    float resolved = ringResolved(footprint);
    if (rain[rain_strength] <= 0.0 || resolved <= 0.0) return vec2(0.0);
    float reach = rippleReach * rippleSize * rain[rain_ripple];
    vec2 q = p / rippleCell;
    ivec2 home = ivec2(floor(q));
    vec2 slope = vec2(0.0);
    for (int j = -1; j <= 1; ++j) for (int i = -1; i <= 1; ++i) {
        vec2 at;
        float age;
        float present = rainDrop(home + ivec2(i, j), rippleCell, rippleRate, at, age);
        if (present <= 0.0) continue;
        slope += ringSlope((q - at) * rippleCell, age * reach, present * (1.0 - age) * smoothstep(0.0, 0.06, age));
    }
    return slope * (rippleSlope * rain[rain_strength] * resolved);
}

float rainSpatter(vec2 p, float footprint) {
    if (rain[rain_strength] <= 0.0) return 0.0;
    vec2 q = p / spatterCell;
    vec2 at;
    float age;
    float present = rainDrop(ivec2(floor(q)), spatterCell, spatterRate, at, age);
    if (present <= 0.0) return 0.0;
    float r = length(q - at) * spatterCell;
    float spot = mix(spatterSpot, dropMargin * spatterCell, age);
    float edge = max(footprint, 0.004);
    return present * (1.0 - smoothstep(spot - edge, spot + edge, r)) * (1.0 - age) * smoothstep(0.0, 0.08, age);
}

float submergedBy(bool bed, vec2 at) {
    return bed && !groundFlat ? floorY + cellWater(groundSurface(at)) - position.y : 0.0;
}

float rimDistance(vec2 p, float depth, out float impact) {
    impact = groundCell;
    ivec2 c = groundCellOf(p);
    float nearest = min(groundCell, depth);
    for (int j = -1; j <= 1; ++j) for (int i = -1; i <= 1; ++i) {
        ivec2 m = c + ivec2(i, j);
        vec2 local = p - groundCellCentre(m);
        float boxDist = length(max(abs(local) - groundHalfCell, 0.0));
        if (boxDist >= nearest) continue;
        vec4 k = groundCellData(m);
        bool wet = wetCell(k);
        if (wet && floorY + cellWater(k) > position.y + 0.01) impact = min(impact, boxDist);
        float dist = wet ? groundCell : boxDist;
        vec2 slopes = cellSlope(k);
        if (wet && !hasCorners(k) && any(notEqual(slopes, vec2(0.0)))) {
            float slope = slopes.x != 0.0 ? slopes.x : slopes.y;
            float cut = (cellWater(k) - cellLevel(k)) / abs(slope);
            if (cut <= groundHalfCell) {
                vec2 q = slopes.x != 0.0 ? local : local.yx;
                q.x *= sign(slope);
                vec2 dryEdge = clamp(q, vec2(max(-groundHalfCell, cut), -groundHalfCell), vec2(groundHalfCell));
                dist = length(q - dryEdge);
            }
        }
        if (hasCorners(k)) for (int n = 0; n < turns.length(); ++n) {
            int profile = cornerProfile(k, n);
            if (profile < 0) continue;
            vec4 bank = bankProfiles[profile];
            vec2 q = cornerLocal(local, n);
            bool clipped = clippedCorner(bank, clamp(q, 0.0, groundCell));
            if ((!wet && !clipped) || wetCell(groundCellData(m + cornerOutside(profile, turns[n]))) == wet) continue;
            float d = bankDistance(bank, q);
            dist = wet ? min(dist, clipped ? boxDist : d) : max(dist, d);
        }
        nearest = min(nearest, dist);
    }
    return nearest;
}

// The beam's cross-section shrinks by 1 + depth (1 - 1/n) times the surface's Laplacian.
float causticFocus(vec2 p, float depth) {
    float swell;
    float curvature = waterWaves(p, swell).z;
    return 1.0 / max(1.0 + depth * (1.0 - 1.0 / waterIndex) * curvature, causticFloor);
}

uniform mat4 mvp;
uniform mat4 worldFromClip;
uniform vec2 sceneSize;
uniform sampler2D belowColor;
uniform sampler2D belowDepth;
uniform sampler2D mirrorColor;
uniform sampler2D mirrorDepth;
uniform bool mirrorPass;
uniform float waterPlane;
uniform vec4 skyboxLook;
uniform float reflectionFadeHeight;
const float mirrorAlphaSpan = 0.49, floatingMirrorAlpha = 0.51;

bool onScreen(vec2 uv) {
    return all(greaterThanEqual(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)));
}

vec3 backdropPoint(vec2 uv, float clipDepth) {
    vec4 point = worldFromClip * vec4(uv * 2.0 - 1.0, clipDepth, 1.0);
    return point.xyz / point.w;
}

// Use straight sampling if refraction would pull foreground objects underwater.
vec3 seenThrough(vec3 n, vec3 view, float depth, out float thickness) {
    vec4 surface = mvp * vec4(position, 1.0);
    vec2 resolution = vec2(textureSize(belowColor, 0));
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec2 straight = (vec2(pixel) + 0.5) / resolution;
    vec3 base = texelFetch(belowColor, pixel, 0).rgb;
    float seen = texelFetch(belowDepth, pixel, 0).r;
    thickness = seen < 1.0 ? clamp(position.y - backdropPoint(straight, 2.0 * seen - 1.0).y, 0.0, depth) : depth;
    if (waterRefraction() == 0.0) return base;
    vec3 bent = mix(-view, refract(-view, n, 1.0 / waterIndex), waterRefraction());
    if (bent.y >= -0.0001) return base;
    vec4 ray = mvp * vec4(bent / -bent.y, 0.0);
    vec4 under = surface + ray * thickness;
    if (under.w <= 0.0) return base;
    vec2 shifted = straight + 0.5 * (under.xy / under.w - surface.xy / surface.w);
    if (!onScreen(shifted)) return base;
    ivec2 tap = ivec2(shifted * resolution);
    float shiftedDepth = texelFetch(belowDepth, tap, 0).r;
    if (shiftedDepth >= 1.0) return base;
    vec2 tapUV = (vec2(tap) + 0.5) / resolution;
    float actual = position.y - backdropPoint(tapUV, 2.0 * shiftedDepth - 1.0).y;
    if (actual <= 0.0) return base;
    vec4 hit = surface + ray * min(actual, depth);
    if (hit.w <= 0.0) return base;
    float drift = length((hit.xy / hit.w - under.xy / under.w) * resolution * 0.5);
    return mix(base, texelFetch(belowColor, tap, 0).rgb, 1.0 - smoothstep(0.35, 1.5, drift));
}

vec4 overBackdrop(vec3 color, float alpha, bool clear, vec3 backdrop) {
    return clear ? vec4(mix(backdrop, color, alpha), 1.0) : vec4(color, alpha);
}

float waterReflectance(float cosine) {
    return waterF0 + (1.0 - waterF0) * pow(1.0 - cosine, 5.0);
}

vec2 disturbedMirrorUV(vec2 straight, vec3 view, vec2 slope, float shore) {
    if (waterRipples() == 0.0 || shore <= 0.0) return straight;
    const float reflectionTravel = 0.16;
    vec3 reflected = reflect(-view, normalize(vec3(-slope.x, 1.0, -slope.y)));
    vec4 ray = mvp * vec4(reflected.x, -reflected.y, reflected.z, 0.0);
    float sampleW = (mvp * vec4(position, 1.0)).w + ray.w * reflectionTravel;
    if (sampleW <= 0.0) return straight;
    float width = float(textureSize(mirrorColor, 0).x);
    float offset = 0.5 * width * reflectionTravel * (ray.x - (2.0 * straight.x - 1.0) * ray.w) / sampleW;
    float bounded = offset / maxMirrorWarp;
    offset *= inversesqrt(1.0 + bounded * bounded);
    float edge = min(straight.x, 1.0 - straight.x) * width;
    float strength = smoothstep(0.0, 0.28, shore) * smoothstep(0.0, 2.0 * maxMirrorWarp, edge);
    return straight + vec2(strength * offset / width, 0.0);
}

float mirrorHeightFade(vec2 uv) {
    vec2 size = vec2(textureSize(mirrorDepth, 0));
    ivec2 pixel = ivec2(uv * size);
    float depth = texelFetch(mirrorDepth, pixel, 0).r;
    if (depth >= 1.0) return 0.0;
    vec3 mirrored = backdropPoint((vec2(pixel) + 0.5) / size, 2.0 * depth - 1.0);
    return 1.0 - smoothstep(0.0, reflectionFadeHeight, waterPlane - mirrored.y);
}

vec3 waterGlint(vec3 toLight, vec3 n, vec3 reflected, vec3 color) {
    float incidence = dot(n, toLight);
    if (toLight.y <= 0.0 || incidence <= 0.0) return vec3(0.0);
    float alignment = max(dot(reflected, toLight), 0.0);
    return color * incidence * (0.24 * pow(alignment, 28.0) + 2.8 * pow(alignment, 180.0));
}

const float glintCell = 0.085, glintTilt = 0.5;

vec3 glintNormal(vec3 n, vec3 facet) {
    vec3 across = abs(facet.y) < 0.9 ? normalize(cross(facet, vec3(0.0, 1.0, 0.0))) : vec3(1.0, 0.0, 0.0);
    vec2 at = vec2(dot(position, across), dot(position, cross(facet, across))) / glintCell;
    vec2 seed = floor(at) + floor(37.0 * facet.xz);
    vec2 chip = vec2(smoothNoise(seed * 1.7 + 0.5), smoothNoise(seed * 1.7 + 41.5)) - 0.5;
    float detail = 1.0 - smoothstep(0.35, 0.9, max(fwidth(at.x), fwidth(at.y)));
    return normalize(n + glintTilt * detail * (across * chip.x + cross(facet, across) * chip.y));
}

float crystalGlint(vec3 toLight, vec3 n, vec3 view) {
    float alignment = max(dot(reflect(-view, n), toLight), 0.0);
    return 0.22 * pow(alignment, 22.0) + 3.4 * pow(alignment, 160.0);
}

// A facet mirrors the flame itself, so its glint outreaches the light the flame casts.
vec3 glintLight(vec3 lit) {
    return lit * inversesqrt(max(max(lit.r, max(lit.g, lit.b)), 0.02));
}

in vec2 paperUV;
in vec3 anchor;
in float coverReach;
in vec3 tilt;
// The near-overhead view flattens slopes, so the light sees them steeper.
const float reliefShade = 8.0, hollowShade = 1.3;
uniform sampler2D texture0;

const float displayGamma = 2.2;

bool landTagged(float tag) {
    return abs(paperUV.y - tag) < landTagTolerance;
}

vec3 veil(vec3 c) {
    return mix(c + (1.0 - c) * 0.3, c * 0.45, smoothstep(0.1, 0.25, luma(c)));
}

vec2 visionUV(vec2 world) {
    return (world - visionWindow.xy) * visionWindow.zw;
}

vec4 visionCoverage(vec2 uv) {
    if (any(lessThan(uv, vec2(0))) || any(greaterThan(uv, vec2(1)))) return vec4(0);
    return texture(visionMask, uv);
}

vec2 coveredSight(vec2 foot, vec2 away, float reach) {
    vec2 best = vec2(0.0);
    int taps = int(ceil(reach / groundCell));
    for (int i = 0; i <= taps; ++i)
        best = max(best, objectSight(visionCoverage(visionUV(foot + away * min(float(i) * groundCell, reach)))));
    return best;
}

// Use the highest stone at stone_art.stoneUV's inset. Map order breaks ties.
bool plantFogPoint(vec3 leaf, vec3 towardEye, out vec2 fogAt) {
    float base = floorY + groundRise(leaf.xz);
    vec2 worldSlope = towardEye.xz / max(towardEye.y, 0.0001);
    vec2 worldFloorAt = leaf.xz - worldSlope * (leaf.y - base);
    fogAt = worldFloorAt;
    float nearest = base;
    int chosen = -1;
    ivec2 first = binTileAt(min(worldFloorAt, leaf.xz));
    ivec2 last = binTileAt(max(worldFloorAt, leaf.xz));
    for (int ty = first.y; ty <= last.y; ++ty) for (int tx = first.x; tx <= last.x; ++tx) {
        ivec2 run = tileStones(ivec2(tx, ty));
        for (int k = run.x; k < run.x + run.y; ++k) {
            int i = binnedEntry(k);
            vec2 span = stoneSpan(i);
            float low = max(base, span.y);
            float high = min(leaf.y, span.x);
            if (high <= low || high < nearest || (high == nearest && (chosen < 0 || i >= chosen))) continue;
            vec4 box = stoneFootprint(i);
            vec4 axisInset = stoneAxisInset(i);
            mat2 frame = blockFrame(axisInset.xy);
            vec2 slope = frame * worldSlope;
            vec2 floorAt = frame * (worldFloorAt - box.xy);
            vec2 mid = floorAt + slope * (0.5 * (low + high) - base);
            if (any(greaterThan(abs(mid), box.zw + abs(slope) * (0.5 * (high-low))))) continue;
            vec2 invSlope = 1.0 / vec2(abs(slope.x) < 0.00001 ? 1.0 : slope.x,
                                      abs(slope.y) < 0.00001 ? 1.0 : slope.y);
            vec2 a = (-box.zw - floorAt) * invSlope + base;
            vec2 b = (box.zw - floorAt) * invSlope + base;
            if (abs(slope.x) >= 0.00001) { low = max(low, min(a.x,b.x)); high = min(high, max(a.x,b.x)); }
            if (abs(slope.y) >= 0.00001) { low = max(low, min(a.y,b.y)); high = min(high, max(a.y,b.y)); }
            if (high <= low || high < nearest || (high == nearest && (chosen < 0 || i >= chosen))) continue;
            nearest = high;
            chosen = i;
            vec2 hit = floorAt + slope * (high - base);
            vec2 inset = axisInset.zw;
            fogAt = box.xy + clamp(hit, -inset, inset) * frame;
        }
    }
    return nearest > base;
}

vec4 locationLight(vec2 point, bool sightOnly) {
    float sight = 0.0;
    vec3 sum = vec3(0.0);
    int nextBase = 0;
    for (int i = 0; i < locationCount; ++i) {
        int base = nextBase;
        vec3 shape = mapAt(locationRow, base + locationShape).xyz;
        int count = int(shape.y);
        nextBase = base + locationStride + (count + 1) / 2;
        if (sightOnly && shape.z == 0.0) continue;
        vec4 box = mapAt(locationRow, base + locationBounds);
        vec2 d = abs(point - box.xy) * box.zw;
        float edge = max(d.x, d.y);
        if (edge >= 1.0) continue;
        vec4 tint = mapAt(locationRow, base + locationTint);
        if (count > 0) {
            vec2 p = (point - box.xy) * box.zw;
            vec4 pair = mapAt(locationRow, nextBase - 1);
            vec2 a = (count % 2 == 0) ? pair.zw : pair.xy;
            bool inside = false;
            float nearest = 1.0;
            for (int j = 0; j < count; ++j) {
                if (j % 2 == 0) pair = mapAt(locationRow, base + locationStride + j / 2);
                vec2 b = (j % 2 == 0) ? pair.xy : pair.zw;
                vec2 ab = b - a;
                vec2 ap = p - a;
                vec2 delta = ap - ab * clamp(dot(ap, ab) / dot(ab, ab), 0.0, 1.0);
                nearest = min(nearest, dot(delta, delta));
                if ((a.y > p.y) != (b.y > p.y) && (ab.x * ap.y > ab.y * ap.x) == (ab.y > 0.0)) inside = !inside;
                a = b;
            }
            if (!inside) continue;
            edge = 1.0 - sqrt(nearest);
        }
        float radius = mix(edge, max(edge, length(d)), shape.x);
        float coverage = 1.0 - smoothstep(1.0 - tint.a, 1.0, radius);
        sight = max(sight, shape.z * coverage);
        sum += tint.rgb * coverage;
    }
    return vec4(sum / (1.0 + 0.5 * max(sum.r, max(sum.g, sum.b))), sight);
}

float diffusePower(vec4 light, vec3 n, float reach, out float d2) {
    vec3 delta = light.xyz - position;
    d2 = dot(delta, delta);
    if (d2 >= reach * reach) return 0.0;
    return light.w * max(dot(n, delta), 0.0) * inversesqrt(max(d2, 0.01));
}

float portraitBlocker(vec3 foot, float radius, float height) {
    vec2 axis = foot.xz - eye.xz;
    float depth = dot(position.xz - eye.xz, axis) / dot(axis, axis);
    vec3 center = mix(eye, foot + vec3(0, height * 0.5, 0), depth);
    vec2 extent = vec2(radius, height * 0.5) * max(0.0, depth);
    vec2 gap = vec2(length(position.xz - center.xz), abs(position.y - center.y)) - extent;
    float edge = max(gap.x, gap.y);
    return (1.0 - smoothstep(0.65, 1.65, edge)) * (1.0 - smoothstep(0.95, 1.02, depth));
}

void shade() {
    if (figureMask) {
        if (actorDither) ditherCoverage(pigment.a);
        finalColor = vec4(0.0);
        return;
    }
    vec3 facet = normalize(cross(dFdx(position), dFdy(position)));
    vec3 n = facet;
    // Evaluate quad derivatives before visibility and material branches.
    vec3 shadow = shadowClip.xyz / shadowClip.w * 0.5 + 0.5;
    vec3 shadowDx = dFdx(shadow), shadowDy = dFdy(shadow);
    vec3 lightningDx = dFdx(lightningSample), lightningDy = dFdy(lightningSample);
    float footprint = length(fwidth(position.xz));
    bool stone = terrainPass && stoneTagged(paperUV);
    vec2 uv = paperUV;
    vec2 stoneSample = vec2(0.5);
    if (stone) {
        vec2 variant = stoneVariant(paperUV);
        uv = stoneFog(paperUV, variant);
        stoneSample = stoneSampleOf(variant);
    }
    bool landform = terrainPass && paperUV.x == 0.0 && paperUV.y < groundTag + landTagTolerance;
    bool cliff = landform && landTagged(cliffTag);
    bool lip = landform && landTagged(rimTag);
    bool lava = landform && landTagged(lavaTag);
    bool lavaTorrent = landform && landTagged(lavaTorrentTag);
    bool lavaSpill = lavaTorrent || (landform && landTagged(lavaSpillTag));
    bool torrent = lavaTorrent || (landform && (landTagged(torrentTag) || landTagged(murkTorrentTag) || landTagged(soupTorrentTag)));
    bool spill = lavaSpill || torrent || (landform && (landTagged(spillTag) || landTagged(murkSpillTag) || landTagged(soupSpillTag)));
    int liquid = !landform ? clearLiquid
               : landTagged(murkwaterTag) || landTagged(murkSpillTag) || landTagged(murkTorrentTag) ? murkLiquid
               : landTagged(soupTag) || landTagged(soupSpillTag) || landTagged(soupTorrentTag) ? soupLiquid : clearLiquid;
    bool thick = liquid != clearLiquid;
    bool water = landform && (landTagged(waterTag) || landTagged(murkwaterTag) || landTagged(soupTag));
    bool sheet = water || lava;
    // Shallows fill to the brim of a level. Deep liquid lies waterDrop below one.
    float level = (position.y - floorY) / groundStep;
    bool shallows = sheet ? abs(level - round(level)) * groundStep < 0.5 * waterDrop : !torrent;
    int look = liquidLookOf(lava || lavaSpill ? lavaLiquid : liquid, shallows);
    bool clearLava = lava && liquidOpacity(look) < 1.0;
    if (landform) uv = vec2(0.0);
    int band = materialBand(uv);
    vec2 grain = grainUV(uv, band);
    vec2 grainDx = dFdx(grain), grainDy = dFdy(grain);
    // Opaque stone stores its cut in alpha (wardrobe.Fitting.solidAlpha).
    int material = stone ? stoneMaterial(pigment.a) : (cliff || spill ? cliffPart : (landform ? -1 : bandMaterial(band)));
    int part = materialPart(material);
    bool bakedPattern = hasSurfaceMaterialAnchor(anchor.z);
    vec4 patternUV = patternFootprint(part, band, uv, position, facet, vec3(anchor.xy, float(bakedPattern)));
    if (mirrorPass) {
        if (position.y < waterPlane) discard;
        n = -n;
    } else if (sheet && waterReflection() > 0.0 && abs(position.y - waterPlane) > 0.002) discard;
    float hullOpacity = 1.0;
    if (!mirrorPass && terrainPass && anchor.z < 0.0) {
        vec4 pond = groundSurface(anchor.xy);
        if (wetCell(pond)) {
            float submerged = floorY + cellWater(pond) - position.y;
            hullOpacity = mix(1.0, 0.46, smoothstep(0.025, 0.16, submerged));
        }
    }
    // The underside of a rim takes the light of the wall it hangs on.
    if (lip && n.y < 0.0) n = normalize(vec3(n.x, 0.001, n.z));
    if (landform && !cliff && !lip && !sheet && abs(n.y) > 0.5) {
        vec3 eased = easedGroundNormal(position.xz);
        float side = sign(n.y);
        if (eased.y > 0.0) n = eased * side;
        n = normalize(n - vec3(tilt.x, 0.0, tilt.y) * side * reliefShade);
    }
    if (submergedFish) {
        vec4 bed = groundSurface(position.xz);
        float y = position.y - floorY;
        if (!wetCell(bed) || y >= cellWater(bed) || y <= cellLevel(bed)) discard;
    }
    float depth = 0.0, shore = 0.0, shoreWidth = 0.0, impact = groundCell;
    if (sheet) {
        depth = max(position.y - floorY - groundRise(position.xz), 0.0);
        shore = rimDistance(position.xz, depth, impact);
        shoreWidth = fwidth(shore);
    }
    bool plant = terrainPass && !wallFog && !stone && !landform && part >= 0 && partPlant(part);
    bool portrait = portraitCrystal.w > 0.0;
    if (portrait && !mirrorPass && !sheet) {
        vec3 seat = vec3(sightCircle.x, portraitCrystal.y, sightCircle.y);
        float blocker = max(portraitBlocker(seat, 0.94, 1.8), portraitBlocker(portraitCrystal.xyz, crystalBlocker.x, crystalBlocker.y));
        blocker = max(blocker, 1.0 - smoothstep(3.4, 4.6, distance(position.xz, eye.xz)));
        if (landform) blocker *= smoothstep(0.01, 0.24, position.y - seat.y);
        ditherCoverage(1.0 - blocker);
    } else if (plant && playView && viewSource.w > 0.0) {
        float clearing = distance(viewSource.xz, sightCircle.xy) - 1.4;
        ditherCoverage(smoothstep(clearing - 0.9, clearing, distance(viewSource.xz, position.xz)));
    }
    float footing = plant && playView && !bakedPattern ? clamp(anchor.z, 0.0, 1.0) : 0.0;
    vec2 fogAt = position.xz;
    bool overStone = false;
    vec3 towardEye = viewSource.xyz - position * viewSource.w;
    // A level or upward view may have no floor behind the leaf.
    if (plant && playView && viewSource.w == 0.0) {
        vec3 fogEye = towardEye;
        if (mirrorPass) fogEye.y = -fogEye.y;
        overStone = plantFogPoint(position, fogEye, fogAt);
    }
    if (cliff || spill) {
        vec3 outward = dot(n, towardEye) < 0.0 ? -n : n;
        if (dot(outward.xz, outward.xz) > 0.01) fogAt += normalize(outward.xz) * 0.03;
    }
    if (wallFog || lip) fogAt = anchor.xy;
    bool earth = landform || wallFog;
    vec2 knownAt = stone ? stoneFogAt(uv, position.xz) : fogAt;
    vec4 coverage = playView ? visionCoverage(visionUV(knownAt)) : vec4(1.0);
    vec2 fogEdge = mix(groundExtent + dayReach, vec2(0.5 * stoneFogSpan), lessThanEqual(2.0 * groundExtent, vec2(wholeFloor)));
    if (playView && !solidFoe && any(greaterThan(abs(knownAt), fogEdge))) discard;
    bool ground = lip || (landform && landTagged(groundTag));
    bool floorFog = earth || (plant && !overStone);
    vec2 filtered = solidFoe || boulderOpacity > 0.0 ? vec2(1.0) : (floorFog ? groundSight(coverage) : objectSight(coverage));
    // -1 means floorSight is unevaluated.
    float live = -1.0;
    if (groundFlat && floorFog && filtered.g > 0.0 && filtered.g < 1.0) {
        live = floorSight(fogAt);
        filtered = vec2(filtered.r == filtered.g ? live : max(live, filtered.r), live);
    }
    if (plant && !overStone && filtered.g < 1.0) {
        // Visible branches can project onto floor hidden by a wall.
        float physical = objectSight(visionCoverage(visionUV(position.xz))).y;
        float branchSight = min(physical, sightRange(fogAt, false));
        if (branchSight > filtered.g && (!groundFlat || (live >= 0.0 ? live : floorSight(fogAt)) < branchSight))
            filtered = max(filtered, vec2(branchSight));
    }
    vec2 whole = vec2(0.0);
    if (coverReach > 0.0 && playView && viewSource.w == 0.0 && (filtered.g < 1.0 || footing > 0.0))
        whole = coveredSight(anchor.xy, -normalize(towardEye.xz), coverReach);
    if (footing > 0.0 && !overStone) {
        // Fade footed parts into better-known ground to avoid dark silhouettes.
        vec2 foot = max(whole, objectSight(visionCoverage(visionUV(anchor.xy))));
        float held = mix(filtered.x, foot.x, footing);
        float shown = max(held, filtered.x);
        if (held < shown) ditherCoverage(held / shown);
        filtered = vec2(shown, mix(filtered.y, foot.y, footing));
        fogAt = mix(fogAt, anchor.xy, footing);
    }
    filtered = max(filtered, whole);
    if (!earth && (filtered.r <= 0.001 || (!terrainPass && filtered.g <= 0.001))) discard;
    if (flamePass) {
        finalColor = flameColor(paperUV, pigment.rgb);
        finalColor.a *= filtered.g * pigment.a;
        if (finalColor.a < 0.002) discard;
        return;
    }
    float itemLight = 0.0;
    float d2;
    if (itemCount > 0 && insideLightBounds(itemBounds)) {
        for (int i = 0; i < itemCount; ++i) {
            float power = diffusePower(mapAt(pickupLightRow, i), n, itemReach, d2);
            itemLight += power * lightWindow(d2, itemReach);
        }
    }
    float crystalLight = 0.0;
    float crystalSpill = 0.0;
    if (crystalCount > 0 && insideLightBounds(crystalBounds)) {
        for (int i = 0; i < crystalCount; ++i) {
            vec4 light = mapAt(crystalLightRow, i);
            float spillReach = crystalReach * mix(crystalIdle, 1.0, light.w);
            float power = diffusePower(light, n, max(spillReach, fireRange), d2);
            crystalSpill += power * lightWindow(d2, spillReach);
            crystalLight += lightAttenuation(crystalPower * power * lightWindow(d2, fireRange), d2);
        }
    }
    float fireflyLight = 0.0;
    if (fireflyCount > 0 && insideLightBounds(fireflyBounds)) {
        for (int i = 0; i < fireflyCount; ++i) {
            float power = diffusePower(mapAt(fireflyLightRow, i), n, fireflyReach, d2);
            fireflyLight += fireflyPower * power * lightWindow(d2, fireflyReach);
        }
    }
    vec3 glow = vec3(0.0);
    float glowSpill = 0.0;
    if (glowCount > 0 && insideLightBounds(glowBounds)) {
        for (int i = 0; i < glowCount; ++i) {
            vec4 tint = mapAt(glowLightRow, i * glowStride + glowTint);
            vec4 source = mapAt(glowLightRow, i * glowStride + glowSource);
            float reach = abs(tint.a);
            float power = diffusePower(source, n, reach, d2);
            if (power <= 0.0) continue;
            float lit = lightAttenuation(power * lightWindow(d2, reach), d2);
            // A negative reach marks a light that rocks shade.
            if (earth && tint.a < 0.0) lit *= groundTransmission(source.xz, fogAt);
            glow += tint.rgb * lit;
            glowSpill += lit;
        }
    }
    float glowLight = itemLight + crystalSpill + 1.7 * fireflyLight + glowSpill;
    if (earth && glowLight > filtered.g)
        filtered = max(filtered, vec2(min(1.0, glowLight) * groundTransmission(sightCircle.xy, fogAt)));
    float range = distance(fogAt, sightCircle.xy) / sightCircle.z;
    vec3 murk = ambientColor * vec3(0.35, 0.32, 0.22) * (1.0 - smoothstep(0.75, murkReach, range));
    if (earth && filtered.r <= 0.001) {
        finalColor = vec4(murk, 1.0);
        return;
    }
    float known = smoothstep(0.0, 0.85, filtered.r);
    float sight = filtered.g;
    float submerged = submergedBy(ground || cliff, fogAt);
    vec2 finish;
    vec3 paintAt = position;
    if (lip) paintAt.y = floorY + groundRise(anchor.xy);
    vec3 base = ground ? groundCoverAt(paintAt, patternUV, finish) : pigment.rgb;
    if (ground) {
        if (submerged <= 0.0) {
            float farAmount = smoothstep(-1.0, 1.0, clipY * gl_FragCoord.w);
            base *= mix(1.22, 0.78, farAmount);
        }
        base *= max(0.6, 1.0 + 0.192 * (position.y - floorY) / groundStep) * (1.0 + hollowShade * tilt.z);
    }
    if (!ground) finish = materialFinish(material);
    discardSacBack(part);
    base = partMaterial(base, material, part, patternUV, position, n, stone ? stoneSample : bandLocal(uv, band));
    if (part == fogMistPart && anchor.y > 0.0) {
        int sealedMaterial = bandMaterial(int(anchor.x + 0.5));
        vec3 sealedBase = pigment.rgb * (partDye(fogSealedPart).rgb / partDye(fogMistPart).rgb);
        base = mix(base, dyedMaterial(sealedBase, patternUV, fogSealedPart, sealedMaterial, vec2(0)), anchor.y);
    }
    if (torrent) base = torrentColor(lavaTorrent ? lavaLiquid : liquid, look, anchor.x, anchor.y, footprint, n);
    else if (spill && !lavaSpill) base = spillColor(base, fogAt, liquid, look);
    if (ground && rain[rain_strength] > 0.0 && submerged <= 0.0) base *=1.0 - rain[rain_strength] * (wetShade + spatterShade * rainSpatter(position.xz, footprint));
    if (boulderOpacity > 0.0) ditherCoverage(boulderOpacity);
    if (actorDither) ditherCoverage(pigment.a * (terrainPass ? 1.0 : sight));
    float alpha = (stone || actorDither ? 1.0 : pigment.a) * hullOpacity;
    float foam = 0.0;
    vec3 backdrop = vec3(0.0);
    vec2 waveSlope = vec2(0.0);
    float murkiness = 0.0;
    float thickBody = 0.0;
    float bubble = 0.0;
    float swell = 0.0;
    float margin = smoothstep(0.0, 0.42, shore);
    vec2 edges = sheet && groundPouring ? torrentEdges(position.xz, position.y - floorY, depth) : vec2(surgeReach);
    float surge = 0.0;
    if (edges.x < surgeReach) surge = plungeSurge(position.xz, edges.x);
    if (edges.y < surgeReach) surge = max(surge, brinkRace(position.xz, edges.y));
    if (lava) {
        base = lavaColor(position.xz, margin, smoothstep(0.18, 0.55, depth), footprint);
        base = liquidDye(mix(base, lavaMelt(surge), min(1.0, 1.2 * surge)), look);
        if (clearLava) {
            backdrop = texelFetch(belowColor, ivec2(gl_FragCoord.xy), 0).rgb;
            alpha = liquidOpacity(look);
        }
    } else if (lavaSpill && !lavaTorrent) {
        vec2 flow = vec2(1.55 * (position.x + position.z), position.y * 0.31 + time * 0.13);
        base = mix(base, liquidDye(lavaColor(flow, 0.85, 0.0, footprint), look), liquidOpacity(look));
    } else if (water) {
        vec2 p = position.xz;
        float waves = waveScale[liquid];
        float rippleGain = waterRipples();
        if (waves > 0.0) waveSlope = waterWaves(p, swell).xy * (waves * rippleGain);
        vec3 wake = vec3(0.0);
        vec2 slope = waveSlope;
        if (rippleGain != 0.0) {
            wake = wakeRipples(position, footprint) * rippleGain;
            slope += rainRipples(p, footprint) * rippleGain;
            slope += wake.xy;
        }
        float bubbleShore = smoothstep(0.03, 0.19, shore);
        if (thick) {
            vec2 rings;
            bubble = surfaceBubbles(p, footprint, rings) * bubbleShore;
            slope += rings * bubbleShore * rippleGain;
            murkiness = murkPatch(p);
        }
        n = normalize(vec3(-slope.x, 1.0, -slope.y));
        float thickness;
        backdrop = seenThrough(n, normalize(towardEye), depth, thickness);
        if (liquid == murkLiquid) {
            float sediment = 0.74 * smoothNoise(p * 1.3) + 0.26 * smoothNoise(p * 4.8);
            float bank = 1.0 - smoothstep(0.025, 0.34, shore);
            base = mix(murkDeep, vec3(0.37, 0.45, 0.24), 0.68 * sediment + 0.32 * bank) * mix(1.0, 0.74, murkiness);
        } else if (thick) {
            base = soupColor(p, 1.0 - smoothstep(0.07, 1.0, shore / max(min(depth, 0.34), 0.001)), footprint);
        } else {
            float body = 1.0 - exp(-thickness * waterAbsorption);
            base = mix(clearThin, clearDeep, body * mix(0.62, 1.0, margin));
        }
        base = liquidDye(base, look);
        float lap = 0.035 + 0.09 * swell;
        float width = max(shoreWidth, 0.012);
        foam = 0.38 * smoothstep(0.28, 0.84, swell) * (1.0 - smoothstep(0.008, 0.008 + width, abs(shore - lap)));
        foam = max(max(foam, shoreRipples(p, shore, shoreWidth, swell)), wake.z);
        if (impact < groundCell) {
            float spray = smoothNoise(p * 5.0 + vec2(0.0, impact * 3.0 - time * 1.3));
            float reach = 0.06 + 0.23 * spray;
            float lapping = 1.0 - smoothstep(0.0, reach, impact);
            foam = max(foam, lapping * (0.32 + 0.30 * spray));
        }
        foam = max(foam, surge);
        float full = thick ? mix(murkOpacity, murkPatchOpacity, murkiness) : 1.0 - exp(-pondDepth * waterAbsorption);
        alpha = liquidCover(liquid, look, shallows, full, mix(shoreOpacity[liquid], 1.0, margin), thickness);
        if (thick) thickBody = alpha / (shallows ? shallowBody[liquid] : 1.0);
    }
    vec2 rim = vec2(0.0);
    if (terrainPass && !groundFlat && submerged <= 0.0 && viewSource.w == 0.0 && towardEye.y > 0.0) rim = terrainRim(position, towardEye.xz / towardEye.y);
    if (ground) base *= 1.0 + lipLift * rim.y;
    vec3 memory = murk + base * (vec3(43,47,78) / 255.0) * (0.77 + 0.23 * n.y);
    if (sight == 0.0) {
        finalColor = overBackdrop(mix(murk, memory, known), alpha, water || clearLava, backdrop);
        return;
    }
    if (water && thick) base = mix(base * (1.0 + min(bubble, 0.0)), frothOf(liquid, look), max(bubble, 0.0));
    vec3 view = normalize(towardEye);
    vec3 reflected = water ? reflect(-view, n) : vec3(0.0);
    vec3 lamp = lantern - position;
    bool crystal = part >= 0 && partCrystal(part) && finish.y > 0.0;
    vec3 cut = crystal ? glintNormal(n, facet) : n;
    vec3 sparkle = vec3(0.0);
    float overhead = n.y * 0.5 + 0.5;
    float incidence = max(dot(n, lightDirection), 0.0);
    float visibility = !skipShadows && incidence > 0.0 && any(greaterThan(directColor, vec3(0.0)))
        ? sunlightVisibility(incidence, shadow, shadowDx, shadowDy, landform && !groundFlat) : 1.0;
    float shadowed = 1.0 - smoothstep(0.0, 0.55, incidence) * visibility;
    float fill = 1.0 - 0.40 * shadowed * smoothstep(0.0, 0.34, directColor.r);
    float focus = submerged > 0.0 ?causticFocus(fogAt, submerged) : 1.0;
    vec3 lighting = ambientColor * mix(0.48, 1.0, overhead) * fill + directColor * incidence * visibility * focus;
    lighting *= 1.0 - eclipseShade * rim.x;
    if (locationCount > 0) lighting += locationLight(position.xz, false).rgb * mix(0.48, 1.0, overhead);
    vec3 flash = lightning.w * vec3(1.03, 1.16, 1.42);
    float strike = max(dot(n, lightning.xyz), 0.0);
    float strikeVisibility = 0.0;
    if (lightning.w > 0.0) {
        if (strike > 0.0) strikeVisibility = lightningVisibility(lightningSample, lightningDx, lightningDy, strike);
        lighting += flash * (0.035 + 0.14 * overhead + 0.15 * strike) + flash * (1.95 * strike * strikeVisibility * focus);
    }
    lighting += itemColor * itemLight + crystalColor * crystalLight + fireflyColor * fireflyLight + glow;
    if (lanternScale > 0.0) {
        vec3 lit = firelight(fireColor, lantern, n, lanternPower, true, facet);
        lighting += lit;
        if (crystal) sparkle += glintLight(lit) * crystalGlint(normalize(lamp), cut, view);
    }
    float reflection = water ? reflectionGain[liquid] * waterReflection() * (thick ? 1.0 - 0.8 * murkiness : 1.0) : 0.0;
    vec3 glints = vec3(0.0);
    ivec2 fires = tileFires(position.xz);
    for (int k = fires.x; k < fires.x + fires.y; ++k) {
        vec4 source = brazierAt(binnedEntry(k));
        if (!fireReaches(source.xyz)) continue;
        bool cold = source.w < 0.0;
        vec3 hue = cold ? frostColor : fireColor;
        float power = cold ? -brazierPower * source.w : brazierIntensity(source.xyz) * source.w;
        vec3 lit = firelight(hue, source.xyz, n, power, false, facet);
        lighting += lit;
        if (crystal) sparkle += glintLight(lit) * crystalGlint(normalize(source.xyz - position), cut, view);
        if (reflection <= 0.0) continue;
        vec3 fire = source.xyz - position;
        glints += waterGlint(normalize(fire), n, reflected, hue * fireStrength(fire, power));
    }
    vec3 albedo = pow(base * (sheet || spill ? 1.0 : 0.50 + 0.50 * paperGrain(texture0, grain, grainDx, grainDy)), vec3(displayGamma));
    albedo = mix(albedo, vec3(dot(albedo, gradeLuma)), 0.20 * overcast);
    vec3 linear = albedo * max(lighting, 0.0);
    if (lightning.w > 0.0 && !water && (ground || cliff || stone) && submerged <= 0.0) {
        float sheen = pow(max(dot(reflect(-view, n), lightning.xyz), 0.0), 14.0);
        linear += flash * (0.14 * sheen * strike * strikeVisibility);
    }
    if (water) {
        vec4 scene = vec4(0.0);
        float coverage = 0.0;
        bool floating = false;
        if (reflection > 0.0) {
            vec2 straight = gl_FragCoord.xy / sceneSize;
            vec2 mirrorUV = disturbedMirrorUV(straight, view, waveSlope, shore);
            scene = texture(mirrorColor, mirrorUV);
            floating = scene.a > 0.5;
            coverage = clamp((scene.a - (floating ? floatingMirrorAlpha : 0.0)) / mirrorAlphaSpan, 0.0, 1.0);
            if (coverage > 0.0) coverage *= mirrorHeightFade(mirrorUV);
        }
        vec3 sky;
        float caveRoof = skyboxLook.w;
        if (caveRoof > 0.0) {
            vec2 at = position.xz + reflected.xz * ((caveRoof - position.y) / max(reflected.y, 0.1));
            sky = mix(vec3(0.009, 0.008, 0.022), vec3(0.026, 0.045, 0.078), smoothNoise(at * 0.32));
        } else {
            sky = ambientColor * mix(skyHorizon, skyZenith, clamp(reflected.y, 0.0, 1.0)) * smoothstep(-0.06, 0.06, reflected.y);
            float cloud = pow(max(dot(reflected, lightning.xyz), 0.0), 6.0);
            sky += flash * (0.045 + 0.62 * cloud) * smoothstep(-0.06, 0.15, reflected.y);
        }
        sky *= skyboxLook.rgb;
        float reflectance = waterReflectance(clamp(dot(n, view), 0.0, 1.0));
        float scenery = min(1.0, reflection * max(reflectance, floating ? 0.73 : mirror[liquid])) * coverage;
        float openSky = min(1.0, reflection * reflectance) * (1.0 - coverage);
        float body = alpha * (1.0 - scenery - openSky);
        alpha = body + scenery + openSky;
        linear = (linear * body + pow(scene.rgb, vec3(displayGamma)) * scenery + sky * openSky) / max(alpha, 0.0001);
        if (reflection > 0.0) {
            if (caveRoof <= 0.0) glints += waterGlint(lightDirection, n, reflected, directColor * visibility);
            if (lightning.w > 0.0) glints += waterGlint(lightning.xyz, n, reflected, flash * (0.66 * strikeVisibility));
            if (lanternScale > 0.0) glints += waterGlint(normalize(lamp), n, reflected, fireColor * fireStrength(lamp / lanternScale, lanternPower));
            glints *= reflection * (1.0 - foam);
        }
        alpha = max(alpha, foam);
        vec3 froth = liquid == clearLiquid ? mix(foamColor, spillFroth, min(1.0, 1.6 * surge)) : frothOf(liquid, look);
        linear = mix(linear, pow(froth, vec3(displayGamma)) * max(lighting, 0.0), foam);
    }
    float peak = max(linear.r, max(linear.g,linear.b));
    float excess = max(peak - 0.58, 0.0);
    if (excess > 0.0) linear *= (0.58 + excess/(1.0 + excess/0.42)) / peak;
    if (crystal) {
        sparkle += directColor * incidence * visibility * crystalGlint(lightDirection, cut, view);
        glints += sparkle * (finish.y / authoredShininess);
    }
    linear += glints;
    const float lampSheenReach = 4.6;
    vec3 lit = litMaterial(pow(linear, vec3(1.0 / displayGamma)), base, part, band, pigment.rgb, paperUV, n, finish,
                           PartLight(view, lightDirection, directColor, sqrt(ambientColor), lamp, directColor * visibility, lanternScale * lampSheenReach, true));
    if (lava || lavaSpill) lit = mix(lit, mix(base, min(lit, base * 1.12), 0.20), lavaSpill && !lavaTorrent ? liquidOpacity(look) : 1.0);
    if (lightning.w > 0.0 && band == steelBand) {
        float spec = pow(max(dot(reflect(-view, n), lightning.xyz), 0.0), 32.0);
        lit += flash * (0.16 * pigment.rgb + 1.3 * spec * strikeVisibility);
    }
    if (band != steelBand && !fogDoorPart(part)) {
        float hot = smoothstep(0.84, 0.98, pigment.r) * smoothstep(0.18, 0.45, pigment.g-pigment.b);
        lit = mix(lit, max(lit, pigment.rgb), hot);
    }
    if (!terrainPass && band == eyeGlowBand) {
        vec3 glow = paperUV.y > 0.5 * (1.0 + ownGlow) ? pigment.rgb : vec3(1.0, 0.61, 0.23) * (1.0 - smoothstep(0.15, 0.85, daylight));
        lit = mix(lit, max(lit, glow), clamp(paperUV.y, 0.0, 1.0));
    }
    float below = max(floorY + groundLowest - position.y - 0.7, 0.0);
    float density = below*0.22 + (playView ? max(distance(position,eye)-30.0,0.0)*0.04 : 0.0);
    lit = mix(fogColor + 0.17 * flash, lit, exp(-density));
    if (portrait) {
        float distanceToSeat = distance(position.xz, sightCircle.xy);
        float depth = 1.0 - exp(-max(0.0, distanceToSeat - 4.0) * 0.073);
        lit *= 1.0 - depth * mix(0.78, 0.37, daylight);
        lit = mix(lit, fogColor, depth * depth);
    }
    if (terrainPass) {
        if (!mirrorPass && all(greaterThanEqual(gl_FragCoord.xy, figureBounds.xy)) && all(lessThan(gl_FragCoord.xy, figureBounds.zw))) {
            float figure = texelFetch(figureDepth, ivec2(gl_FragCoord.xy), 0).r;
            if (figure < 1.0 && gl_FragCoord.z < figure - 0.00002) lit = veil(lit);
        }
        lit = mix(murk, mix(memory, lit, sight), known);
    }
    finalColor = overBackdrop(lit, terrainPass || actorDither ? alpha : alpha * sight, water || clearLava, backdrop);
    if (torrent && thick) thickBody = 1.0;
    if (thick && (water || torrent)) finalColor.rgb = keepHue(finalColor.rgb, thickBody * known * sight, liquid, look);
}

void main() {
    shade();
    if (premultiply) finalColor.rgb *= finalColor.a;
    if (mirrorPass) finalColor.a = mirrorAlphaSpan * finalColor.a + (anchor.z < 0.0 ? floatingMirrorAlpha : 0.0);
}
