uniform sampler2D groundData;

vec3 reliefNode(ivec2 n) {
    return texelFetch(groundData, ivec2(n.x, reliefRow + n.y), 0).xyz;
}

// Rise, then its slope along x and z. Matches relief.at and the diagonal that splits each ground square.
vec3 reliefAt(vec2 p) {
    vec2 q = clamp((p + reliefHalf) / reliefSpacing, vec2(0.0), vec2(reliefNodes - 1));
    ivec2 n = min(ivec2(floor(q)), ivec2(reliefNodes - 2));
    vec2 f = q - vec2(n);
    vec3 low = reliefNode(n), high = reliefNode(n + 1);
    vec3 side = reliefNode(n + (f.x > f.y ? ivec2(1, 0) : ivec2(0, 1)));
    return low + (side - low) * max(f.x, f.y) + (high - side) * min(f.x, f.y);
}
