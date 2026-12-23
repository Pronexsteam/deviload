#version 440
// Four covers as one: a playlist is known by what is in it. A thin gap lies between them, the outer corners are round.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float radius; vec2 box; };
layout(binding = 1) uniform sampler2D one;
layout(binding = 2) uniform sampler2D two;
layout(binding = 3) uniform sampler2D three;
layout(binding = 4) uniform sampler2D four;
void main() {
  vec2 uv = qt_TexCoord0, cell = fract(uv * 2.);
  vec4 c = uv.y < 0.5 ? (uv.x < 0.5 ? texture(one, cell) : texture(two, cell)) : (uv.x < 0.5 ? texture(three, cell) : texture(four, cell));
  vec2 p = uv * box, q = abs(p - box * 0.5) - box * 0.5 + radius;
  float d = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius, gap = min(abs(p.x - box.x * 0.5), abs(p.y - box.y * 0.5));
  fragColor = c * smoothstep(0.2, 1.2, gap) * (1. - smoothstep(-0.7, 0.7, d)) * qt_Opacity;
}
