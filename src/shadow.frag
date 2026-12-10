uniform float opacity;
uniform bool vertexOpacity;
in float actorOpacity;
out vec4 color;
void main() {
    // Every triangle of a caster uses the same coverage at a light-space texel.
    // The existing soft-shadow filter integrates coverage, including overlapping casters.
    float coverage = vertexOpacity ? actorOpacity : opacity;
    ditherCoverage(coverage);
    color = vec4(1.0);
}
