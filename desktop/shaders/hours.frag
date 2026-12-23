#version 440
// The day as a dial, midnight at the top: a slot for every hour, filled as far as one listened in it.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float side; float grow; mat4 early; vec4 late_; vec4 last_; vec4 a; vec4 b; vec4 ink; };
float hour(int n) { return n < 16 ? early[n % 4][n / 4] : n < 20 ? late_[n - 16] : last_[n - 20]; }
const float LOW = 0.60, HIGH = 0.90, PI = 3.14159265;
// How far a point is from a slot that ends at `top`: straight sides, an even gap, round corners.
float slot(float along, float r, float top) { float wide = PI / 24. * r - 0.017, soft = 0.022; vec2 q = vec2(abs(along) - wide, abs(r - (LOW + top) * 0.5) - (top - LOW) * 0.5) + soft; return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - soft; }
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), w = 1.4 / side, t = fract(atan(p.x, -p.y) / (2. * PI) + 1.) * 24.; int n = int(floor(t + 0.5)) % 24; float along = (t - floor(t + 0.5)) * PI / 12. * r;
  float full = smoothstep(w, -w, slot(along, r, HIGH)); vec4 o = vec4(ink.rgb, 1.) * full * 0.13; float glow = 0.;
  for (int k = -1; k <= 1; k++) {
    int m = (n + k + 24) % 24; float much = hour(m); if (much <= 0.) continue;
    float top = LOW + 0.045 + (HIGH - LOW - 0.045) * clamp(much * grow, 0., 1.08), far = slot(along - float(k) * PI / 12. * r, r, top), lit = smoothstep(w, -w, far) * smoothstep(0., 0.05, grow);
    glow += exp(-max(far, 0.) * 16.) * much * much * 0.30 * clamp(grow, 0., 1.);
    vec3 c = mix(b.rgb, a.rgb, clamp((r - LOW) / (HIGH - LOW), 0., 1.)); c = mix(c * 0.72, c, 0.35 + 0.65 * much); o = mix(o, vec4(c, 1.), lit);
  }
  o += vec4(a.rgb, 0.4) * glow * (1. - o.a) * smoothstep(1.0, 0.92, r); fragColor = o * qt_Opacity;
}
