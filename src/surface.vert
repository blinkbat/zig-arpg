in vec3 vertexPosition;
in vec4 vertexColor;
in vec2 vertexTexCoord;
in vec3 vertexTexCoord2;
out vec2 paperUV;
out vec3 anchor;
uniform mat4 mvp;
uniform mat4 sunlightVP;
// Identity except while the editor draws a live object from its local mesh.
uniform mat4 model;
uniform vec3 liveDebrisAnchor;
out vec3 position;
out vec4 pigment;
out vec4 shadowClip;
out float clipY;

void main() {
    position = debrisPosition((model * vec4(vertexPosition, 1.0)).xyz, vertexTexCoord2);
    paperUV = vertexTexCoord;
    float kind = vertexTexCoord2.z;
    anchor = vec3(vertexTexCoord2.xy, kind >= materialAnchorOffset ? materialAnchorOffset : (kind >= shadowAnchorOffset ? 0.0 : kind));
    if (liveDebrisAnchor.z < 0.0) anchor = liveDebrisAnchor;
    pigment = vertexColor;
    shadowClip = sunlightVP * vec4(position, 1.0);
    gl_Position = mvp * vec4(position, 1.0);
    clipY = gl_Position.y;
}
