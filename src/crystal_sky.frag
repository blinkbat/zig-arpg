uniform vec3 forward, right, up, lightDirection;
uniform vec2 resolution;
uniform vec3 skyTint;
uniform vec2 cloudAndStar;
uniform float daylight, twilight, overcast, time;
out vec4 finalColor;
const float nightShade = 0.85;
const float dayShade = 0.62;

float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float clouds(vec2 p) {
    float value = 0.0;
    float weight = 0.5;
    for (int i = 0; i < 5; ++i) {
        vec2 c = floor(p);
        vec2 f = smoothstep(0.0, 1.0, fract(p));
        value += weight * mix(mix(hash(c), hash(c + vec2(1, 0)), f.x),
                              mix(hash(c + vec2(0, 1)), hash(c + 1.0), f.x), f.y);
        p = p * 2.13 + vec2(19.7, 7.3);
        weight *= 0.5;
    }
    return value;
}

vec3 stars(vec3 ray) {
    vec2 p = ray.xz * (74.0 / (ray.y + 0.65));
    vec2 cell = floor(p);
    float h = hash(cell);
    if (h < 0.92) return vec3(0);
    vec2 jitter = vec2(hash(cell + 7.13), hash(cell + 3.71)) - 0.5;
    float magnitude = (h - 0.92) / 0.08;
    float d = length(fract(p) - 0.5 - jitter * 0.57);
    float size = mix(0.095, 0.20, magnitude);
    float sparkle = 0.86 + 0.14 * sin(time * (1.6 + jitter.x) + h * 516.0);
    float point = (1.0 - smoothstep(0.0, size, d)) * (0.42 + magnitude);
    point += 0.16 * magnitude * (1.0 - smoothstep(0.0, 0.31, d));
    return mix(vec3(0.67, 0.79, 1.0), vec3(1.0, 0.89, 0.73), jitter.y + 0.45) * point * sparkle;
}

void main() {
    vec2 xy = 2.0 * gl_FragCoord.xy / resolution - 1.0;
    vec3 ray = normalize(forward + right * xy.x + up * xy.y);
    float e = max(0.0, ray.y);
    float night = 1.0 - daylight;
    float light = max(0.0, dot(ray, lightDirection));
    float bank = light * light * light;
    vec3 low = mix(vec3(0.19, 0.26, 0.40), vec3(0.78, 0.82, 0.85), daylight);
    low = mix(low, vec3(0.98, 0.54, 0.32), twilight * (0.48 + 0.50 * bank));
    vec3 mid = mix(vec3(0.055, 0.091, 0.21), vec3(0.34, 0.59, 0.83), daylight);
    mid = mix(mid, vec3(0.45, 0.30, 0.49), twilight * 0.65);
    vec3 high = mix(vec3(0.014, 0.023, 0.08), vec3(0.08, 0.28, 0.59), daylight);
    vec3 sky = mix(low, mid, smoothstep(0.0, 0.16, e));
    sky = mix(sky, high, smoothstep(0.12, 0.48, e));
    if (night > 0.0 && e > 0.0)
        sky += stars(ray) * cloudAndStar.y * night * night * smoothstep(0.005, 0.095, e) * (1.0 - 0.82 * bank);
    vec3 disc = mix(vec3(0.68, 0.82, 1.0), vec3(1.0, 0.82, 0.54), daylight);
    sky += disc * (0.16 * bank * exp(-7.0 * e) + 0.36 * pow(light, 28.0));
    sky += disc * smoothstep(0.9993 - night * 0.0007, 0.9998 - night * 0.00045, light);
    if (e > 0.0) {
        float noise = clouds(ray.xz / (e + 0.24) * vec2(1.7, 2.8) + vec2(3.1, -6.7));
        float cover = smoothstep(0.46, 0.66, noise + 0.20 * overcast + 0.42 * (cloudAndStar.x - 1.0)) * smoothstep(0.0, 0.055, e) * min(cloudAndStar.x, 1.0);
        vec3 shade = mix(vec3(0.095, 0.13, 0.22), vec3(0.69, 0.76, 0.86), daylight);
        vec3 rim = mix(vec3(0.17, 0.23, 0.36), vec3(1.0, 0.98, 0.94), daylight);
        vec3 cloud = mix(rim + disc * bank * 0.23, shade, smoothstep(0.50, 0.72, noise));
        sky = mix(sky, cloud, cover);
    }
    sky = mix(sky, mid * 0.8 + low * 0.14, overcast * 0.76);
    sky *= skyTint * mix(nightShade, dayShade, daylight);
    finalColor = vec4(sky + (hash(gl_FragCoord.xy) - 0.5) / 255.0, 1.0);
}
