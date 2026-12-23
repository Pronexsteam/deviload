#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
// A cold moon low over the lake: a thin lit edge and frost in the air round it, nothing more.
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), out_ = max(r - hole, 0.), side = 0.5 + 0.5 * dot(p / max(r, 0.001), normalize(vec2(-0.6, -0.8)));
  float lit = 0.30 + 0.70 * side * side, rim = exp(-out_ * 95.) * lit * 0.42, air = (exp(-out_ * 9.) * 0.20 + exp(-out_ * 3.2) * 0.07) * (0.6 + 0.4 * side) * (1. + beat * 0.9);
  vec3 c = vec3(0.90, 1., 0.98) * rim + mix(accent.rgb, vec3(0.8, 1., 0.97), 0.55) * air;
  c *= smoothstep(hole - 0.008, hole + 0.002, r) * smoothstep(1., 0.8, r); fragColor = vec4(c, max(c.g, c.r) * 0.45) * qt_Opacity;
}
