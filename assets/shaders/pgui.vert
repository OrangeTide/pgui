#version 450
// PGUI draw-list vertex shader. Maps surface pixels (origin top-left, y down) to
// Vulkan clip space (also y down, top-left), so no y flip: NDC = pos*scale + xlate,
// with scale = (2/W, 2/H) and translate = (-1, -1).
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aUV;
layout(location = 2) in vec4 aColor;
layout(push_constant) uniform Push {
    vec2 scale;
    vec2 translate;
} pc;
layout(location = 0) out vec2 vUV;
layout(location = 1) out vec4 vColor;
void main() {
    vUV = aUV;
    vColor = aColor;
    gl_Position = vec4(aPos * pc.scale + pc.translate, 0.0, 1.0);
}
