uniform float time;
out vec3 cornea;

vec3 toadOffset(float tag, vec3 delta) {
    int code = int(-tag);
    int part = code % toadKinds;
    bool eye = part == toad_pair_eye || part == toad_single_eye || part == toad_held_eye;
    if (eye) cornea = delta;
    if (part == toad_held_eye) return vec3(0.0);
    float size = fract(-tag) * toadSizeSteps;
    float t = time + float(code / toadKinds) * 0.371;
    float breath = sin(toadBreathRate*t) * 0.8 + sin(2.0*toadBreathRate*t - 0.8) * 0.2;
    if (part == toad_breathe) return delta * breath;
    if (part == toad_twitch) {
        float twitch = smoothstep(0.54, 0.99, cos(1.59*t));
        return delta * (0.19 * sin(3.15*t) + twitch * (0.46 + 0.26 * sin(13.1*t)));
    }
    bool pair = (part % 2) == 1;
    float phase = pair ? 0.0 : 1.82;
    float gulp = smoothstep(0.75, 1.0, cos(1.18*t + phase));
    float lift = toadBreathLift * breath + toadNodLift * sin(toadBreathRate*t + phase) + toadGulpLift * gulp;
    vec3 head = vec3(0.0, size * lift, 0.0);
    if (part == toad_pair || part == toad_single) return head + delta * (0.25 * breath + 0.75 * gulp);
    if (part == toad_pair_lid || part == toad_single_lid || eye) {
        float cycle = pair ? 4.4 : 3.7;
        float beat = mod(t + phase, cycle);
        float blink = 1.0 - smoothstep(0.055, 0.237, abs(beat - 1.14));
        if (!pair) blink += 0.83 * (1.0 - smoothstep(0.025, 0.16, abs(beat - 1.57)));
        return head + delta * blink * (eye ? -0.83 : 1.0);
    }
    float sway = 0.5 * sin(2.0*toadBreathRate*t + phase - 1.25) + 0.28 * sin(6.92*t + phase) + 0.2 * sin(toadBreathRate*t - 0.8);
    vec3 swing = delta * sway;
    swing.y += length(delta) * (0.145 * sway * sway - toadDropDip * sin(toadBreathRate*t + phase - 0.7));
    return (part == toad_pair_drop || part == toad_single_drop ? head : vec3(0.0)) + swing;
}

