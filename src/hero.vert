in vec3 vertexPosition;
in vec2 vertexTexCoord;
in vec3 vertexTexCoord2;
in vec4 vertexColor;
uniform mat4 mvp;
out vec3 surface;
out vec2 paperUV;
out vec3 pigment;
out float opacity;
out vec3 restPattern;
void main() {
    surface = vertexPosition;
    paperUV = vertexTexCoord;
    pigment = vertexColor.rgb;
    opacity = vertexColor.a;
    restPattern = vec3(vertexTexCoord2.xy, float(vertexTexCoord2.z >= materialAnchorOffset));
    gl_Position = mvp * vec4(vertexPosition, 1.0);
}
