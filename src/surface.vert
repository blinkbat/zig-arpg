in vec3 vertexPosition;
in vec4 vertexColor;
in vec2 vertexTexCoord;
in vec3 vertexTexCoord2;
in float vertexTangent;
in vec3 vertexNormal;
out vec2 paperUV;
out vec3 anchor;
uniform mat4 mvp;
uniform mat4 sunlightVP;
uniform mat4 lightningVP;
uniform vec4 lightning;
// Live editor objects and falling boulders set their own transform.
uniform mat4 model;
uniform vec3 liveDebrisAnchor;
out vec3 position;
out vec4 pigment;
out vec4 shadowClip;
out vec3 lightningSample;
out float clipY;

void main() {
    position = debrisPosition((model * vec4(vertexPosition, 1.0)).xyz, vertexTexCoord2);
    paperUV = vertexTexCoord;
    float kind = vertexTexCoord2.z;
    anchor = vec3(vertexTexCoord2.xy, hasMaterialAnchor(kind) ? materialAnchorOffset : (kind >= shadowAnchorOffset ? 0.0 : kind));
    if (liveDebrisAnchor.z < 0.0) anchor = liveDebrisAnchor;
    pigment = vertexColor;
    shadowClip = sunlightVP * vec4(position, 1.0);
    lightningSample = lightning.w > 0.0 ? (lightningVP * vec4(position, 1.0)).xyz * 0.5 + 0.5 : vec3(0.0);
    // Shading and shadows read the plant at rest, so light never crawls over a moving leaf.
    gl_Position = mvp * vec4(position + foliageOffset(position, vertexTangent, vertexNormal), 1.0);
    clipY = gl_Position.y;
}
