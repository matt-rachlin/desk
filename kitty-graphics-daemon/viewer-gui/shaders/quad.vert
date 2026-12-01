#version 450

layout(push_constant) uniform PushConstants {
    mat4 mvp;
    vec4 tint;
    vec4 uv_rect;
} pc;

layout(location = 0) out vec2 fragUV;
layout(location = 1) out vec4 fragTint;

vec2 positions[6] = vec2[](
    vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(1.0, 1.0),
    vec2(0.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0)
);

void main() {
    vec2 pos = positions[gl_VertexIndex];
    gl_Position = pc.mvp * vec4(pos, 0.0, 1.0);
    fragUV = pc.uv_rect.xy + pos * pc.uv_rect.zw;
    fragTint = pc.tint;
}
