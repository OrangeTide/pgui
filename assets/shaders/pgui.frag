#version 450
// One shader for solids and text: the fragment colour is the vertex colour with
// its alpha scaled by the atlas coverage. A solid samples the white texel (cov 1).
layout(location = 0) in vec2 vUV;
layout(location = 1) in vec4 vColor;
layout(location = 0) out vec4 fragColor;
layout(binding = 0) uniform sampler2D uTex;
void main() {
    float cov = texture(uTex, vUV).r;
    fragColor = vec4(vColor.rgb, vColor.a * cov);
}
