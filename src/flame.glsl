uniform float time;

float fireFlicker(vec3 source) {
    float phase = dot(source.xz, vec2(1.73, 2.41));
    return 0.81 + 0.052 * sin(5.1*time + phase) + 0.032 * sin(8.7*time - phase);
}

uniform bool flamePass;

float flameLobe(vec2 p, float root, float height, float width, float phase, float drift) {
    float h = clamp((p.y - 0.14) / height, 0.0, 1.0);
    float curl = h * (0.12 * sin(phase - 7.0*h) + drift * h);
    float above = max(0.0, p.y - (0.14 + height));
    float below = min(0.0, p.y - 0.14) / 0.115;
    float breadth = width * (1.0 - h) * (0.86 + 0.18 * sin(5.8*h - phase));
    return breadth - length(vec2(p.x - root - curl, above * 2.0 + below * width));
}

vec3 fireRamp(float heat, vec3 cool, vec3 warm, vec3 hot, vec4 edges) {
    return mix(mix(cool, warm, smoothstep(edges.x, edges.y, heat)), hot, smoothstep(edges.z, edges.w, heat));
}

vec3 fireHeat(float heat) {
    return fireRamp(heat, vec3(0.83, 0.54, 0.25), vec3(1.0, 0.82, 0.44), vec3(1.0, 0.96, 0.70), vec4(0.0, 0.53, 0.46, 1.16));
}

vec4 fireOrb(vec2 p, float spent) {
    float r = length(p);
    float depth = sqrt(max(0.0, 1.0 - r*r));
    float a = time * 3.8 - 2.6 * depth;
    vec2 swirl = mat2(cos(a), sin(a), -sin(a), cos(a)) * p;
    float coal = smoothNoise(swirl * 2.1 + vec2(depth, time * 1.3)) - 0.5;
    float edge = smoothNoise(swirl * 4.3 - vec2(0.0, time * 2.4)) - 0.5;
    float rim = r + 0.09 * coal + 0.064 * edge + spent * (0.56 + 1.44 * edge + 0.82 * coal);
    float body = (1.0 - smoothstep(0.91, 1.05, rim)) * (1.0 - smoothstep(0.24, 0.89, spent + edge * spent));
    float corona = 1.0 - smoothstep(0.88, 1.68, r + 0.39 * coal + 0.28 * edge);
    float heat = 0.1 + 0.85 * depth + 0.65 * coal + 0.34 * edge - 0.38 * spent;
    return vec4(fireHeat(heat), mix(0.53 * corona * (1.0 - spent), 1.0, body));
}

vec4 flameStream(vec2 uv, float endWidth, float spent) {
    float u = uv.y;
    float width = mix(jetStartRadius, endWidth, u);
    float phase = 17.0 * u - 11.0 * time;
    float x = uv.x / width - 0.14 * sin(phase) - 0.09 * sin(phase * 1.71 + time);
    vec2 flow = vec2(uv.x * 2.1 + x * 0.4, u * 5.5 - time * 7.4);
    vec2 roll = vec2(smoothNoise(flow), smoothNoise(flow + vec2(8.2, 1.7))) - 0.5;
    flow += 1.15 * roll + vec2(0.18 * sin(phase), 0.32 * x*x);
    float folds = smoothNoise(flow * vec2(1.7, 1.25) + time * 0.84) - 0.5;
    float cinders = smoothNoise(flow * 3.6 - time) - 0.5;
    float surge = 0.64 * roll.y + 0.94 * folds + 0.41 * cinders;
    float heat = 1.05 - abs(x + roll.x * 0.61) + surge - 0.25 * u;
    heat -= smoothstep(0.65, 1.1, u) * (0.83 + x*x);
    heat += spent * (1.25 * folds + 1.1 * cinders - 0.66);
    float core = smoothstep(-0.09, 0.16, heat);
    float halo = smoothstep(-0.78, 0.47, heat);
    float fade = (1.0 - smoothstep(0.82, 1.0, u)) * (1.0 - smoothstep(1.48, jetSpread, abs(uv.x / width)));
    fade *= smoothstep(-0.19, 0.0, u - spent * (1.18 + 0.27 * roll.x + 0.29 * folds));
    vec3 color = fireRamp(heat, vec3(0.83, 0.34, 0.15), vec3(1.0, 0.65, 0.29), vec3(1.0, 0.94, 0.73), vec4(-0.1, 0.47, 0.36, 0.98));
    return vec4(color, (0.57 * core + 0.22 * halo + 0.16 * smoothstep(0.23, 0.8, heat)) * fade);
}

vec4 flameColor(vec2 uv, vec3 seed) {
    int mode = int(seed.g * 255.0 + 0.5);
    if (mode == flame_stream) return flameStream(uv, seed.r, 1.0 - seed.b);
    if (mode == flame_coal) {
        float r = length(uv);
        float glow = 1.0 - smoothstep(0.18, 1.86, r);
        float coal = 1.0 - smoothstep(0.18, 0.64, r);
        return vec4(mix(vec3(1.0, 0.33, 0.035), vec3(1.0, 0.86, 0.35), coal), 0.32 * glow + 0.68 * coal);
    }
    if (mode == flame_orb) return fireOrb(uv, seed.r);
    float phase = seed.r * 37.0;
    vec2 p = vec2(uv.x * 2.0 - 1.0, uv.y);
    vec2 flow = vec2(p.x * 3.0 + phase * 0.12, p.y * 4.0 - time * 3.2);
    float eddy = smoothNoise(flow) - 0.5;
    p.x += (0.05 + 0.30 * p.y) * eddy;
    p.y += 0.065 * (smoothNoise(flow + vec2(7, 3)) - 0.5);
    float t = time * 4.5 + phase;
    float left = flameLobe(p, -0.32, 0.43 + 0.10*sin(t), 0.30, t + 2.1, 0.12);
    float main = flameLobe(p, -0.03, 0.67 + 0.13*sin(t*0.76), 0.44, t, 0.13);
    float right = flameLobe(p, 0.34, 0.36 + 0.12*cos(t*1.17), 0.27, t + 4.7, -0.16);
    float base = 0.50 - length(vec2(p.x, (p.y - 0.20) * 2.65));
    float tongues = max(main, max(left, right));
    float body = max(base, min(tongues, base + 2.65 * max(p.y - 0.20, 0.0)));
    float heat = body + 0.12 * (1.0 - p.y) + 0.06 * eddy;
    vec3 color = fireRamp(heat, vec3(0.93, 0.22, 0.045), vec3(1.0, 0.62, 0.12), vec3(1.0, 0.94, 0.66), vec4(0.04, 0.23, 0.23, 0.42));
    float core = smoothstep(-0.045, 0.20, body);
    float halo = smoothstep(-0.32, 0.0, body);
    float alpha = 0.60 * core + 0.20 * halo;
    if (mode == flame_tongue) return vec4(fireHeat(heat * 2.6), alpha);
    return vec4(mix(vec3(1.0, 0.35, 0.06), color, core), alpha);
}
