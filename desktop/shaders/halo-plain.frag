#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; float corner; };
// The soft shadow of a square cover.
float box(vec2 p, float half_, float round_) { vec2 q = abs(p) - half_ + round_; return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - round_; }
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float wide = max(box(p - vec2(0., 0.055), hole * 0.97, 0.10), 0.), tight = max(box(p - vec2(0., 0.012), hole, corner), 0.);
  float al = exp(-wide * wide * 60.) * 0.46 + exp(-tight * 48.) * 0.22; fragColor = vec4(0., 0., 0., al * smoothstep(1., 0.85, max(abs(p.x), abs(p.y)))) * qt_Opacity;
}
