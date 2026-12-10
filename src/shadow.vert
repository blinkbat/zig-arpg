in vec3 vertexPosition;
in vec3 vertexTexCoord2;
uniform mat4 mvp;
out float actorOpacity;

void main() {
    actorOpacity = vertexTexCoord2.z;
    gl_Position = mvp * vec4(debrisPosition(vertexPosition, vertexTexCoord2), 1.0);
}
