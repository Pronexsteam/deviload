#version 440
// The window goes dark but for one place with round corners, and a thin line goes round it.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float dim; float round_; float ring; vec2 box; vec4 hole; vec4 line; };
void main() {
  vec2 half_ = hole.zw * 0.5, q = abs(qt_TexCoord0 * box - hole.xy - half_) - half_ + round_;
  float d = hole.z < 1. ? 1e3 : length(max(q, 0.)) + min(max(q.x, q.y), 0.) - round_;
  float dark = dim * smoothstep(-0.7, 0.7, d), edge = ring * line.a * (1. - smoothstep(0.5, 1.4, abs(d - 0.2)));
  fragColor = vec4(line.rgb * edge, edge + dark * (1. - edge)) * qt_Opacity;
}
