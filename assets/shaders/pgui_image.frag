#version 450
// The image program's fragment shader: sample the bound RGBA image and multiply
// by the vertex colour, which carries the tint. Shares the vertex shader and the
// pipeline layout with the coverage program; only the fragment stage differs.
layout(location = 0) in vec2 vUV;
layout(location = 1) in vec4 vColor;
layout(location = 0) out vec4 fragColor;
layout(binding = 0) uniform sampler2D uTex;
void main() {
    fragColor = texture(uTex, vUV) * vColor;
}
