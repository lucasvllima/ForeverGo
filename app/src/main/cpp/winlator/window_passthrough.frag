#version 450
layout(binding = 0) uniform sampler2D texSampler;

layout(location = 0) in  vec2 fragTexCoord;
layout(location = 0) out vec4 outColor;

// Minimal opaque passthrough fragment shader: 1 texture sample, zero branches, zero pow().
// Used whenever no post-processing effect or colour adjustment is active.
void main() {
    outColor = vec4(texture(texSampler, fragTexCoord).rgb, 1.0);
}
