uniform vec3 viewDir;
in vec3 surface;
in vec2 paperUV;
in vec3 pigment;
in float opacity;
in vec3 restPattern;
uniform sampler2D texture0;
uniform vec3 keyLight;
uniform vec3 lanternPos;
uniform bool lanternEnabled;
uniform float heldFireScale;
uniform bool portraitMode;
uniform vec3 portraitLighting;
out vec4 finalColor;
void main() {
    if (flamePass) {
        finalColor = flameColor(paperUV, pigment);
        finalColor.a *= opacity;
        return;
    }
    float previewLampReach = heldFireScale > 0.0 ? 1.12 * heldFireScale : 0.48;
    float previewLampPower = heldFireScale > 0.0 ? 1.53 * fireFlicker(lanternPos) : 0.24;
    vec3 normal = normalize(cross(dFdx(surface), dFdy(surface)));
    float diffuse = dot(normal, keyLight);
    float shade = 0.88 + 0.16 * diffuse;
    int band = materialBand(paperUV);
    vec2 grain = grainUV(paperUV, band);
    float tooth = paperGrain(texture0, grain, dFdx(grain), dFdy(grain));
    vec3 light = vec3(shade);
    vec3 rim = vec3(0.0);
    if (portraitMode) {
        vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), viewDir));
        float key = smoothstep(-0.14, 0.86, diffuse) * portraitLighting.x;
        float fill = (0.44 + 0.56 * max(0.0, dot(normal, side))) * portraitLighting.y;
        float edge = pow(1.0 - clamp(dot(normal, viewDir), 0.0, 1.0), 2.2);
        float back = smoothstep(-0.12, 0.9, dot(normal, normalize(side * 0.85 + vec3(0.0, 0.35, 0.0) - viewDir * 0.35)));
        light = vec3(0.25, 0.28, 0.34) + key * vec3(1.15, 0.91, 0.69) + fill * vec3(0.41, 0.56, 0.72);
        rim = edge * back * portraitLighting.z * vec3(0.28, 0.43, 0.54);
    }
    vec3 color = pigment * light * (0.68 + 0.36 * tooth);
    color += vec3(0.17, 0.14, 0.11) * (tooth - 0.84);
    vec3 delta = lanternPos - surface;
    float spill = lanternEnabled ? max(0.0, 1.0 - length(delta) / previewLampReach) : 0.0;
    color += previewLampPower * fireColor * spill * spill * max(0.0, dot(normal, delta * inversesqrt(max(0.0001, dot(delta,delta)))));
    int material = bandMaterial(band);
    int part = materialPart(material);
    vec4 patternUV = patternFootprint(part, band, paperUV, surface, normal, restPattern);
    discardSacBack(part);
    if (part == bloatEyePart) color = pigment;
    int cover = part >= 0 ? partCover(part) : -1;
    if (cover >= 0) color = groundCover(cover, patternUV) * shade;
    else color = partMaterial(color, material, part, patternUV, surface, normal, bandLocal(paperUV, band));
    color = litMaterial(color, color, part, band, pigment, paperUV, normal, materialFinish(material),
                        PartLight(viewDir, keyLight, vec3(1), vec3(0.85, 0.92, 1.0), delta, vec3(0.97, 0.89, 0.98), lanternEnabled ? previewLampReach : 0.0, false));
    finalColor = vec4(color + rim * (0.35 + 0.65 * pigment), opacity);
}
