#version 440
// Cuts a picture to round corners.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float radius; vec2 box; };
layout(binding = 1) uniform sampler2D source;
void main() {
  vec2 q = abs(qt_TexCoord0 * box - box * 0.5) - box * 0.5 + radius;
  float d = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius;
  fragColor = texture(source, qt_TexCoord0) * (1. - smoothstep(-0.7, 0.7, d)) * qt_Opacity;
}
