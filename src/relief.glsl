uniform sampler2D groundData;

// The first cell of a square, wrapping window, counted from the middle of the world.
uniform ivec2 groundWindow;
// A ride lays its own ground over the map.
uniform bool groundHidden;

vec3 reliefNode(ivec2 n) {
    int side = textureSize(groundData, 0).x;
    int nodes = side / reliefPerNode + reliefSpare;
    int firstRow = reliefPlanes * side + side / reliefSkipped;
    return texelFetch(groundData, (n + reliefWraps * nodes) % nodes + ivec2(0, firstRow), 0).xyz;
}

// Rise, then its slope along x and z. Matches relief.at and the diagonal that splits each ground square.
vec3 reliefAt(vec2 p) {
    if (groundHidden) return vec3(0.0);
    ivec2 first = groundWindow / reliefPerNode;
    ivec2 last = first + textureSize(groundData, 0).x / reliefPerNode;
    vec2 q = clamp(p / reliefSpacing, vec2(first), vec2(last));
    ivec2 n = min(ivec2(floor(q)), last - 1);
    vec2 f = q - vec2(n);
    vec3 low = reliefNode(n), high = reliefNode(n + 1);
    vec3 side = reliefNode(n + (f.x > f.y ? ivec2(1, 0) : ivec2(0, 1)));
    return low + (side - low) * max(f.x, f.y) + (high - side) * min(f.x, f.y);
}
