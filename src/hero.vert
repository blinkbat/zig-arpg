in vec3 vertexPosition;
in float vertexTangent;
in vec3 vertexNormal;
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
    cornea = vec3(0.0);
    if (vertexTangent < 0.0) surface += toadOffset(vertexTangent, vertexNormal);
    paperUV = vertexTexCoord;
    pigment = vertexColor.rgb;
    opacity = vertexColor.a;
    restPattern = vec3(vertexTexCoord2.xy, float(hasMaterialAnchor(vertexTexCoord2.z)));
    gl_Position = mvp * vec4(surface, 1.0);
}
