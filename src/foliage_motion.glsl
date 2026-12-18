uniform float sceneryTime;
uniform float breeze;
uniform int treadCount;
uniform vec4 treadArea;
// Each tread is a path and then its height, reach and press at either end.
uniform vec4 treads[2 * maxTreads];

// Turns a plant about its own root, so it lies over without stretching. A tread drags it along and parts it to the sides.
vec4 treadBendAt(vec3 stem, vec3 root) {
    vec2 push = vec2(0.0);
    float press = 0.0;
    for (int i = 0; i < treadCount; i++) {
        vec4 path = treads[2 * i];
        vec4 tread = treads[2 * i + 1];
        vec2 run = path.zw - path.xy;
        float way = length(run);
        vec2 heading = run / way;
        float along = clamp(dot(root.xz - path.xy, heading) / way, 0.0, 1.0);
        vec2 away = root.xz - path.xy - along * run;
        float weight = mix(tread.z, tread.w, along)
            * (1.0 - smoothstep(treadCore * tread.y, tread.y, length(away)))
            * (1.0 - smoothstep(treadHeight, 2.0 * treadHeight, abs(root.y - tread.x)));
        push += weight * (treadPart * (away - heading * dot(away, heading)) / tread.y + treadDrag * heading);
        press = max(press, weight);
    }
    if (press <= 0.0) return vec4(0.0);
    vec2 toward = push / max(length(push), 0.001);
    float bend = treadBend * stem.y / (stem.y + treadRoot);
    float turn = press * min(bend, treadTravel / length(stem));
    float ahead = dot(stem.xz, toward);
    float over = ahead * cos(turn) + stem.y * sin(turn) - ahead;
    float up = max(stem.y * cos(turn) - ahead * sin(turn), treadFloor * stem.y);
    return vec4(toward.x * over, up - stem.y, toward.y * over, press);
}

// `arm` is how far the point stands from whatever holds it still, and `stem` where it stands from the root it lies down around, if any. The same point, arm and stem always move alike, so shared edges stay closed.
vec3 foliageOffset(vec3 at, float arm, vec3 stem) {
    if (arm <= 0.0) return vec3(0.0);
    vec3 root = at - stem;
    bool trodden = stem.y > 0.0 && all(greaterThan(root.xz, treadArea.xy)) && all(lessThan(root.xz, treadArea.zw));
    vec4 bent = trodden ? treadBendAt(stem, root) : vec4(0.0);
    float along = dot(at.xz, windHeading);
    float swell = 1.0 - windGust + windGust * sin(0.55 * sceneryTime - 0.21 * along);
    float sway = 1.0 - windRock + windRock * sin(1.7 * sceneryTime - 0.8 * along + 0.35 * at.y);
    float flutter = sin(4.1 * sceneryTime + dot(at, vec3(2.3, 1.1, 1.7)));
    vec2 wind = windHeading * swell * sway + windHeading.yx * vec2(-1.0, 1.0) * windFlutter * swell * flutter;
    vec2 lean = windLean * breeze * wind * (1.0 - 0.8 * bent.w);
    return bent.xyz + arm * vec3(lean.x, 0.0, lean.y);
}
