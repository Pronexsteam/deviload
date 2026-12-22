#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
layout(binding = 1) uniform sampler2D shape;
// A big drop of air under water: a thin bright edge where light bends, the net of the waves sliding over it.
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), t = atan(p.y, p.x), w = fwidth(r), edge = hole * (1.075 + beat * 0.035) + 0.004 * sin(t * 3. + time * 1.1) + 0.003 * sin(t * 5. - time * 1.5);
  float in_ = smoothstep(edge + w, edge - w, r) * smoothstep(hole - 0.005, hole + 0.006, r), x = clamp((r - hole) / max(edge - hole, 0.001), 0., 1.), up = 0.5 - 0.5 * p.y / max(r, 0.001);
  float net = min(textureLod(shape, p * 0.55 + time * vec2(0.012, 0.007), 0.8).r, textureLod(shape, p * 0.62 - time * vec2(0.009, 0.013) + 0.3, 0.8).g);
  float film = 0.05 + 0.42 * pow(x, 4.) * (0.35 + 0.65 * up) + 0.30 * pow(1. - x, 6.) * (1. - up); vec3 c = mix(accent.rgb, vec3(0.90, 1., 1.), 0.45) * film * in_ + vec3(0.8, 1., 1.) * net * net * 1.5 * in_ * (0.25 + 0.75 * up);
  float gleam = smoothstep(0.42, 0.05, abs(t + 2.15)) * smoothstep(0.30, 0., abs(x - 0.62)) * in_; c += vec3(0.75) * gleam;
  float glow = exp(-max(r - edge, 0.) * 8.) * smoothstep(edge - w, edge, r) * (0.10 + 0.10 * up + beat * 0.12); c += accent.rgb * glow;
  c *= smoothstep(1., 0.85, r); fragColor = vec4(c, clamp(max(c.g, c.b) * 0.55 + in_ * 0.16, 0., 1.)) * qt_Opacity;
}
