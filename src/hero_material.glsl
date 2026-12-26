const vec3 fireColor = vec3(1.0, 0.42, 0.115);

// Editable parts and steel use dedicated UV bands. Ordinary scene UVs occupy band zero.
int materialBand(vec2 uv) {
    return int(floor(uv.x / float(bandStride) + 0.5));
}

vec2 bandLocal(vec2 uv, int band) {
    return uv - vec2(float(band * bandStride), 0.0);
}

// Parts lead the material table; each object's own cuts follow them (wardrobe.Cuts).
uniform sampler2D materialData;
vec4 materialTexel(int material, int row) {
    return texelFetch(materialData, ivec2(material, row), 0);
}

vec2 materialFinish(int material) {
    return material < 0 ? vec2(0.0) : materialTexel(material, finishRow).xy;
}

int bandMaterial(int band) {
    if (band >= clothStart && band < clothStart + heroParts) return band - clothStart;
    if (band >= propBandStart && band < propBandStart + partCount - heroParts) return band - propBandStart + heroParts;
    if (band >= cutBandStart && band < cutBandStart + maxCuts) return partCount + band - cutBandStart;
    return -1;
}

int materialPart(int material) {
    if (material < 0) return -1;
    if (material < partCount) return material;
    return int(materialTexel(material, dyeRow).w + 0.5);
}

int bandPart(int band) {
    return materialPart(bandMaterial(band));
}

int stoneMaterial(float alpha) {
    int cut = int(alpha * 255.0 + 0.5);
    int solid = uncutAlpha - cut;
    return solid < solidPartCount ? solidParts[solid] : partCount + cut;
}

const float fireSoftening = 0.4;
const float paperScale = 0.75;
vec2 grainUV(vec2 uv, int band) {
    if (band < propBandStart) return uv * paperScale;
    int part = bandPart(band);
    if (part < 0 || !partPaper(part)) return vec2(0.0);
    return bandLocal(uv, band) * paperScale;
}

void discardSacBack(int part) {
    if (part == sacPart && !gl_FrontFacing) discard;
}

uint patchHash(ivec2 cell) {
    uvec2 q = uvec2(cell) *uvec2(1597334677u, 3812015801u);
    uint h = (q.x ^ q.y) * 2246822519u;
    return h ^ (h >> 16);
}

vec3 sacSheen(vec3 n, vec3 view, vec3 light, vec3 lightColor, float focus) {
    float h = max(dot(n, normalize(view + light)), 0.0);
    float rim = pow(1.0 - clamp(dot(n, view), 0.0, 1.0), 3.0);
    return lightColor * (0.24 * pow(h, 8.0 * focus) + 0.92 * pow(h, 56.0 * focus)) + vec3(0.13, 0.075, 0.12) * rim;
}

float paperGrain(sampler2D paper, vec2 p, vec2 dx, vec2 dy) {
    uint seed = patchHash(ivec2(floor(p)));
    vec2 flip = vec2((seed & 1u) != 0u ? -1.0 : 1.0, (seed & 2u) != 0u ? -1.0 : 1.0);
    vec2 shift = vec2(float((seed >> 4) & 7u), float((seed >> 7) & 7u)) / 8.0;
    return textureGrad(paper, p * flip + shift, dx * flip, dy * flip).r;
}

vec3 tileInk(ivec2 cell, int pattern) {
    uint seed = patchHash(ivec2(floor(vec2(cell) / float(2 * tileSide))));
    if ((seed & 1u) != 0u) cell = cell.yx;
    if ((seed & 2u) != 0u) cell.x = -cell.x;
    uint phaseMask = uint(tileSide - 1);
    cell += ivec2(int((seed >> 3) & phaseMask), int((seed >> (3 + tilePhaseBits)) & phaseMask));
    cell &= ivec2(tileSide - 1);
    int ink = (clothRows[pattern * tileSide + cell.y] >> (inkBits * cell.x)) & inkMask;
    return stains[ink];
}

vec2 materialCoords(int part, int band, vec2 uv, vec3 position, vec3 n) {
    if (partLocalUV(part)) return bandLocal(uv, band);
    vec3 face = abs(n);
    return face.y > 0.9 ? position.xz : (face.x > face.z ? position.zy : position.xy);
}

vec4 patternFootprint(int part, int band, vec2 uv, vec3 position, vec3 n, vec3 restPattern) {
    vec2 coords = position.xz;
    if (part >= 0 && partCover(part) < 0)
        coords = restPattern.z > 0.5 ? restPattern.xy : materialCoords(part, band, uv, position, n);
    return vec4(coords, fwidth(coords));
}

float latticeNoise(vec2 at, uint levels) {
    ivec2 cell = ivec2(floor(at));
    vec2 f = fract(at);
    f = f*f*(3.0-2.0*f);
    vec4 grit = vec4(patchHash(cell)&levels, patchHash(cell+ivec2(1,0))&levels,
                     patchHash(cell+ivec2(0,1))&levels, patchHash(cell+ivec2(1))&levels) / float(levels);
    return mix(mix(grit.x,grit.y,f.x),mix(grit.z,grit.w,f.x),f.y);
}

float smoothNoise(vec2 at) {
    return latticeNoise(at, 255u);
}

vec3 weatheredStone(vec3 dye, vec3 p, vec3 n) {
    vec2 at = vec2(0.89*p.x-0.61*p.z, p.y+0.45*p.z+0.21*p.x);
    float beds = smoothNoise(at*vec2(2.8,5.1));
    float pockets = smoothNoise(at*1.45 + vec2(3.7,1.2));
    float damp = (1.0-smoothstep(0.01,0.88,p.y)) * (0.40+0.60*beds);
    float lichen = smoothstep(0.63,0.79,pockets+0.08*max(0.0,n.y)+0.13*damp);
    vec3 rock = dye*(0.90+0.18*beds)*(1.0-0.28*damp);
    vec3 crust = luma(dye)*vec3(0.68,0.76,0.49);
    return mix(rock,crust,0.64*lichen);
}

float mossTone(ivec2 p) {
    return float(patchHash(p)) / 4294967295.0;
}

uniform vec4 cliffStrata;

vec3 layeredSoil(vec3 dye, vec3 p) {
    vec3 grain = floor(p * 18.0) / 18.0;
    float drift = cliffStrata[strata_waviness] * (sin(dot(grain.xz, vec2(0.81, 0.47))) + 0.55 * sin(dot(grain.xz, vec2(-0.53, 1.17))));
    float bed = grain.y * (2.1 + 0.3 * drift) / cliffStrata[strata_spacing] + 0.45 * drift;
    float clay = smoothstep(-0.75, 0.85, sin(bed) + 0.36 * sin(2.3 * bed + grain.z * 0.4));
    float grit = mossTone(ivec2(floor(grain.xz * (7.0 + drift))) + ivec2(53, 17) * int(floor(grain.y * 13.0)));
    vec3 band = mix(vec3(1.0), mix(vec3(0.77, 0.70, 0.65), vec3(1.12, 1.06, 0.92), clay), cliffStrata[strata_banding]);
    return dye * band * (1.0 + cliffStrata[strata_grit] * (0.16 * grit - 0.09));
}

vec3 plantDye(int material, vec2 sampleUV) {
    vec4 range = materialTexel(material, rangeRow);
    vec3 hsv = materialTexel(material, dyeRow).xyz;
    float hue = hsv.x / 360.0 + mix(range[range_hue_low], range[range_hue_high], sampleUV.x);
    float value = hsv.z * (1.0 + mix(range[range_value_low], range[range_value_high], sampleUV.y));
    vec3 wheel = clamp(abs(fract(hue + vec3(0, 2.0/3.0, 1.0/3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
    return value * mix(vec3(1), wheel, hsv.y);
}

vec3 filteredInk(vec4 cell, int pattern, float smoothing) {
    float span = max(cell.z, cell.w);
    if (span >= 2.0) return meanInk[pattern];
    vec2 width = clamp(cell.zw, vec2(0.00001), vec2(1.0));
    vec2 offset = cell.xy - 0.5;
    ivec2 lo = ivec2(floor(offset));
    vec2 edge = fract(offset) - 0.5;
    vec2 blend = clamp(edge / max(width, vec2(smoothing)) + 0.5, 0.0, 1.0);
    blend = mix(smoothstep(0.0, 1.0, blend), blend, smoothstep(0.0, max(smoothing, 0.00001), width));
    vec3 ink = mix(mix(tileInk(lo, pattern), tileInk(lo + ivec2(1,0), pattern), blend.x),
                   mix(tileInk(lo + ivec2(0,1), pattern), tileInk(lo + ivec2(1,1), pattern), blend.x), blend.y);
    return mix(ink, meanInk[pattern], smoothstep(0.75, 2.0, span));
}

vec3 dyedMaterial(vec3 base, vec4 patternUV, int part, int material, vec2 sampleUV) {
    vec4 settings = materialTexel(material, settingsRow);
    vec3 ink = vec3(inkNeutral);
    if (settings[material_variance] > 0.0) {
        int pattern = int(settings[material_pattern] + 0.5);
        float scale = partDye[part].a * exp2(-2.0 * settings[material_size]);
        vec3 stain = filteredInk(patternUV * scale, pattern, settings[material_smoothness]);
        ink = mix(ink, stain, inkVariance * settings[material_variance]);
    }
    if (part >= heroParts) ink /= inkNeutral;
    vec3 dye = partVaried(part) ? plantDye(material, sampleUV) : materialTexel(material, dyeRow).xyz;
    vec4 dyed = vec4(base * (255.0 / partDye[part].rgb) * dye * ink, 1.0);
    return max(vec3(0), vec3(dot(materialTexel(material, gradeRow), dyed), dot(materialTexel(material, gradeRow + 1), dyed),
                             dot(materialTexel(material, gradeRow + 2), dyed)));
}

vec3 partMaterial(vec3 base, int material, int part, vec4 patternUV, vec3 position, vec3 n, vec2 sampleUV) {
    if (material < 0) return base;
    vec3 dyed = dyedMaterial(base, patternUV, part, material, sampleUV);
    if (partMasonry(part)) return weatheredStone(dyed, position, n);
    return part == cliffPart ? layeredSoil(dyed, position) : dyed;
}

const vec3 steelFireGlint = vec3(1.0, 0.55, 0.20);

float mirroredSky(vec3 reflection, vec2 local) {
    float sky = smoothstep(-0.35, 0.48, reflection.y);
    float horizon = exp(-9.0 * abs(reflection.y + 0.08));
    float sweep = reflection.x * 0.65 + reflection.y * 0.3 + local.y + local.x * 0.7;
    float stripe = 1.0 - smoothstep(0.025, 0.115, abs(fract(sweep + 0.5) - 0.5));
    return 0.95 * sky + 0.7 * horizon + 1.75 * stripe;
}

vec3 polishedSteel(vec3 tint, vec2 uv, vec3 n, vec3 viewDir, vec3 lightDir,
                   vec3 keyColor, vec3 skyColor, vec3 toLamp, bool lanternEnabled) {
    vec3 reflection = reflect(-viewDir, n);
    float spec = pow(max(dot(reflection, lightDir), 0.0), 32.0);
    float distanceSquared = dot(toLamp, toLamp);
    float fire = lanternEnabled
        ? pow(max(dot(reflection, toLamp * inversesqrt(max(0.0001, distanceSquared))), 0.0), 10.0) / (fireSoftening + distanceSquared)
        : 0.0;
    float polish = float(patchHash(ivec2(floor(bandLocal(uv, steelBand) * 3.0))) & 255u) / 255.0;
    vec3 steelGlow = (0.98 + 0.04 * polish) * tint * vec3(0.38, 0.42, 0.46);
    return steelGlow + tint * skyColor * (0.40 + mirroredSky(reflection, bandLocal(uv, steelBand)))
         + keyColor * spec * 2.5 + steelFireGlint * fire;
}


float tuftShade(vec2 at, float density) {
    if (density <= 0.0) return 1.0;
    vec2 q = at * density;
    ivec2 home = ivec2(floor(q));
    float nearest = 4.0;
    for (int j = -1; j <= 1; ++j) for (int i = -1; i <= 1; ++i) {
        ivec2 c = home + ivec2(i, j);
        uint h = patchHash(c);
        vec2 crown = vec2(c) + vec2(float(h & 255u), float((h >> 8) & 255u)) / 255.0;
        float reach = 0.45 + 0.3 * float((h >> 16) & 255u) / 255.0;
        nearest = min(nearest, distance(q, crown) / reach);
    }
    return mix(1.065, 0.90, smoothstep(0.3, 1.0, nearest));
}

vec3 fungalSoil(vec3 tone, vec4 uv, float shade) {
    vec2 p = mat2(0.8, 0.6, -0.6, 0.8) * uv.xy;
    float grain = smoothNoise(p * 6.4);
    float bed = smoothNoise(p * 1.35 + 0.38 * grain);
    float bloom = smoothstep(0.36, 0.7, shade + 0.24 * (grain - 0.5));
    float seam = abs(bed - 0.48 + 0.13 * (grain - 0.5));
    float width = max(0.025, max(uv.z, uv.w) * 1.4);
    float threads = (1.0 - smoothstep(0.0, width + 0.035, seam)) * min(1.0, 0.04 / width);
    vec3 rot = mix(vec3(0.64, 0.55, 0.76), vec3(1.1, 0.94, 0.86), smoothstep(0.15, 0.73, bed));
    return tone * (rot + bloom * threads * vec3(0.56, 0.94, 0.73));
}

vec3 groundCover(int cover, vec4 patternUV) {
    vec2 world = patternUV.xy;
    int part = coverParts[cover];
    float shade = 0.72 * smoothNoise(world * 0.56) + 0.28 * smoothNoise(world * 1.7);
    vec3 tone = partDye[part].rgb / 255.0 * mix(0.87, 1.13, shade) * tuftShade(world, coverTufts[cover]);
    if (cover == cover_fungal_dirt || cover == cover_dark_fungal_dirt)
        tone = fungalSoil(tone, patternUV, shade);
    return dyedMaterial(tone, patternUV, part, part, vec2(0));
}

struct PartLight {
    vec3 view;
    vec3 key;
    vec3 keyColor;
    vec3 sky;
    vec3 toLamp;
    vec3 sheen;
    // Zero disables lantern reflections.
    float lampReach;
    bool litEye;
};

in vec3 cornea;
const vec3 lampSheen = vec3(1.0, 0.80, 0.58);

vec3 gloss(vec3 n, PartLight light, float strength, float focus) {
    vec3 reflected = reflect(-light.view, n);
    float facing = clamp(dot(n, light.view), 0.0, 1.0);
    float key = pow(max(dot(reflected, light.key), 0.0), focus) * smoothstep(0.0, 0.12, dot(n, light.key));
    float sky = (0.08 + 0.21 * pow(1.0 - facing, 3.0)) * smoothstep(-0.25, 0.55, reflected.y);
    float distance2 = dot(light.toLamp, light.toLamp);
    vec3 lampDir = light.toLamp * inversesqrt(max(distance2, 0.0001));
    float lamp = light.lampReach > 0.0
        ? pow(max(dot(reflected, lampDir), 0.0), focus * 0.66) * max(0.0, 1.0 - sqrt(distance2) / light.lampReach)
        : 0.0;
    return strength * (light.sheen * key + light.sky * sky + lampSheen * lamp);
}

bool fogDoorPart(int part) {
    return part == fogMistPart || part == fogSealedPart;
}

vec3 litMaterial(vec3 lit, vec3 base, int part, int band, vec3 tint, vec2 uv, vec3 n, vec2 finish, PartLight light) {
    if (band == steelBand) return polishedSteel(tint, uv, n, light.view, light.key, light.keyColor, light.sky, light.toLamp, light.lampReach > 0.0);
    if (band == golemToothBand) return lit + gloss(n, light, 0.92, 20.0);
    if (part == bloatEyePart) lit = light.litEye ? max(lit, base) : base;
    if (fogDoorPart(part)) return max(lit, base);
    float metal = finish.x, shine = finish.y;
    if (metal == 0.0 && shine == 0.0) return lit;
    vec3 reflectionColor = mix(vec3(1.0), clamp(base, 0.0, 1.0), 0.85 * metal);
    lit *= 1.0 - 0.44 * metal;
    float authored = shine / authoredShininess;
    float focusScale = 0.55 + 0.45 * authored;
    if (part == toadIrisPart || part == toadPupilPart) {
        vec3 lens = dot(cornea, cornea) > 0.000001 ? normalize(cornea) : n;
        vec3 wet = gloss(lens, light, 1.72 * shine + 0.64 * metal, 33.0 * focusScale);
        return lit + reflectionColor * wet;
    }
    if (part == snailShellPart || part == snailSpinesPart) {
        vec2 sheen = part == snailShellPart ? vec2(0.62, 16.0) : vec2(1.30, 23.0);
        return lit + reflectionColor * gloss(n, light, sheen.x * authored + 0.64 * metal, sheen.y * focusScale);
    }
    if (part == sacPart) {
        vec3 view = normalize(light.view);
        vec3 sheen = sacSheen(n, view, normalize(light.key), light.sheen, focusScale);
        if (light.lampReach > 0.0)
            sheen += sacSheen(n, view, normalize(light.toLamp), lampSheen, focusScale) * max(0.0, 1.0 - length(light.toLamp) / light.lampReach);
        return lit + reflectionColor * sheen * (authored + 0.44 * metal);
    }
    float focus = mix(7.0, 76.0, shine * shine);
    float mirror = shine * smoothstep(0.5, 0.8, metal);
    if (mirror > 0.0) lit += mirror * clamp(base, 0.0, 1.0) * light.sky * mirroredSky(reflect(-light.view, n), bandLocal(uv, band));
    return lit + reflectionColor * gloss(n, light, 0.82 * shine + 0.64 * metal, focus);
}
