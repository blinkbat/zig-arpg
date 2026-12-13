uniform float debrisTime;

vec3 debrisPosition(vec3 position, vec3 anchor) {
    if (anchor.z >= 0.0 || debrisTime < 0.0) return position;
    float phase = debrisTime * 1.9 + dot(anchor.xy, vec2(1.67, 0.83));
    vec2 pitch = debrisPitch * vec2(cos(phase * 0.91), sin(phase + 0.7));
    vec2 arm = position.xz - anchor.xy;
    float motion = -anchor.z;
    position.y += motion * debrisBob * sin(phase) + min(motion, 1.0) * dot(pitch, arm);
    return position;
}
