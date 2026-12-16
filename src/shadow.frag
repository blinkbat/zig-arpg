uniform float opacity;
uniform bool vertexOpacity;
in float actorOpacity;
out vec4 color;
void main() {
    // Triangles share coverage per light-space texel; the soft-shadow filter integrates it across overlapping casters.
    float coverage = vertexOpacity ? actorOpacity : opacity;
    ditherCoverage(coverage);
    color = vec4(1.0);
}
