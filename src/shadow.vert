in vec3 vertexPosition;
in vec3 vertexTexCoord2;
uniform mat4 mvp;
out float actorOpacity;

void main() {
    float offset = vertexTexCoord2.z >= materialAnchorOffset ? materialAnchorOffset : shadowAnchorOffset;
    actorOpacity = max(0.0, vertexTexCoord2.z - offset);
    gl_Position = mvp * vec4(debrisPosition(vertexPosition, vertexTexCoord2), 1.0);
}
