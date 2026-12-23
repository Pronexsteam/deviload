#version 440
// The sign of Deviload: a leaf with a "d" cut through it and a dot. The numbers are those of notes/icons/final/leaf.py: one step is
// the ring, the gap and three quarters of the dot. "cut" tells how far the birth has gone: how wide the bowl is, how high the dot
// still hangs, how far it stands aside in the stem, how much it has grown.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float side; float beat; vec4 cut; vec4 leaf; vec4 seed; };
const vec2 half_ = vec2(0.514, 0.560), eye = vec2(-0.020, -0.066); const float bowl = 0.318, stem = 0.076, pupil = 0.134;
float dot_(vec2 p) { return p.x * 0.545 + p.y * 0.839; }
void main() {
  vec2 p = (qt_TexCoord0 - 0.5) * vec2(1.24, -1.24); float px = 1.24 / side;
  float r = p.x * p.y > 0. ? 0.030 : 0.500; vec2 a = abs(p) - half_ + r; float body = length(max(a, 0.)) + min(max(a.x, a.y), 0.) - r;
  float right = eye.x + bowl * max(1., cut.x), low = cut.z > 0.98 ? eye.y + cut.y : eye.y, across = p.x - right + stem;
  float slot = p.y > low ? abs(across) - stem : length(vec2(across, p.y - low)) - stem;
  body = max(body, -min(length(p - eye) - bowl * cut.x, slot));
  float ball = length(p - vec2(mix(eye.x, right - stem, cut.z), eye.y + cut.y)) - mix(stem, pupil, cut.w) * (1. + 0.13 * beat);
  float light = clamp(0.5 + 0.52 * dot_(p), 0., 1.);
  float m = clamp(0.5 - body / px, 0., 1.), n = clamp(0.5 - ball / px, 0., 1.);
  vec4 o = vec4(leaf.rgb * mix(0.90, 1., light), 1.) * m * leaf.a; o = mix(o, vec4(seed.rgb * mix(0.86, 1., light), 1.) * seed.a, n);
  fragColor = o * qt_Opacity;
}
