#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; mat4 low; mat4 high; float qt_Opacity; float time; float beat; float far; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
layout(binding = 1) uniform sampler2D cover;
layout(binding = 2) uniform sampler2D one_;    // the hall, all the way round
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float one(int n) { n = clamp(n, 0, 31); return n < 16 ? low[n / 4][n % 4] : high[(n - 16) / 4][n % 4]; }
// The loudness at x: 0 is the lowest bass, 1 the highest air.
float band(float x) { float n = clamp(x, 0., 1.) * 31.; int i = int(n); return mix(one(i), one(i + 1), fract(n)); }
// A drop of living metal in a round hall: the bass swells it, the high notes shiver on its skin, small drops leave it and come back. The hall is
// rendered (scenes/hall.py) with every light apart: red the ring above, green the lamps of the columns, blue the pool.
float soft(float a, float b, float k) { float h = clamp(0.5 + 0.5 * (b - a) / k, 0., 1.); return mix(b, a, h) - k * h * (1. - h); }
vec3 small[3];
float shape(vec3 q, float bass, float mid, float air) {
  float t = time * 0.7, d = length(q) - 0.60 - bass * 0.09;
  d -= (sin(q.x * 3.1 + t) * sin(q.y * 2.7 - t * 1.2) * sin(q.z * 3.3 + t * 0.8)) * (0.09 + bass * 0.15);
  d -= sin(q.x * 7.3 - t * 2.) * sin(q.y * 8.1 + t * 1.6) * sin(q.z * 6.7 - t) * (0.006 + mid * 0.036);
  for (int n = 0; n < 3; n++) d = soft(d, length(q - small[n]) - 0.105 + 0.022 * float(n), 0.20);
  return d - sin(q.y * 21. + t * 5.) * sin(q.x * 19. - t * 4.) * air * 0.004;
}
float column(float n) { float k = abs(mod(n - 7.5, 16.) - 8.) / 8.; return 0.24 + 1.25 * pow(band(1. - k), 1.5); }
vec3 hall(vec3 d, float blur) {
  vec2 uv = vec2(atan(d.x, -d.z) / 6.2831853 + 0.5, acos(clamp(d.y, -1., 1.)) / 3.14159265); vec3 t = textureLod(one_, uv, blur).rgb; t *= t;
  float x = uv.x * 16. - 0.5, n = floor(x), k = smoothstep(0.25, 0.75, x - n); float on = mix(column(n), column(n + 1.), k); vec3 tone = mix(a.rgb, b.rgb, smoothstep(0.15, 0.85, abs(uv.x * 2. - 1.) * 0.9 + 0.1 * sin(time * 0.4)));
  return mix(a.rgb, vec3(1., 0.98, 0.96), 0.72) * t.r * (1.05 + beat * 0.5) + tone * t.g * on * 3.1 + vec3(1.) * smoothstep(0.7, 1., t.g) * on * 0.70 + b.rgb * t.b * 2.6 + c.rgb * 0.05;
}
void main() {
  vec2 p = (qt_TexCoord0 * 2. - 1.) * vec2(box.x / box.y, -1.) + vec2(0., -0.10);
  float bass = (one(0) + one(1) + one(2) + one(3)) * 0.25 * 0.6 + beat * 0.4, mid = (one(10) + one(13) + one(16) + one(19)) * 0.25, air = (one(24) + one(27) + one(30)) * 0.333;
  for (int n = 0; n < 3; n++) { float k = float(n), w = time * (0.55 + 0.13 * k) + k * 2.1, away = 0.70 + 0.34 * (0.5 + 0.5 * sin(time * (0.43 + 0.09 * k) + k * 1.7)) + bass * 0.10; small[n] = vec3(cos(w), sin(w * 0.8 + k) * 0.62, sin(w)) * away; }
  float swing = sin(time * 0.11) * 0.35 + lean.x * 0.35; vec3 eye = vec3(sin(swing), 0.02 - lean.y * 0.2, cos(swing)) * 2.75, look = normalize(-eye), right = normalize(cross(look, vec3(0, 1, 0))), d = normalize(look * 1.98 + right * p.x + cross(right, look) * p.y);
  float r = length(p); vec3 o = hall(d, 2.2 + 0.6 * smoothstep(0.3, 1.6, r)) * 0.62 + a.rgb * exp(-r * 2.4) * (0.06 + bass * 0.14);
  float mid2 = dot(-eye, d), near = sqrt(max(0., dot(eye, eye) - mid2 * mid2));
  if (near < 1.30) {
    float z = mid2 - 1.30, hit = 1., least = 1.; for (int n = 0; n < 48; n++) { hit = shape(eye + d * z, bass, mid, air); least = min(least, hit); if (hit < 0.0015 || z > mid2 + 1.3) break; z += hit * 0.76; }
    if (hit < 0.02) {
      vec3 q = eye + d * z; vec2 e = vec2(0.004, 0.); float s0 = shape(q, bass, mid, air);
      vec3 n = normalize(vec3(shape(q + e.xyy, bass, mid, air), shape(q + e.yxy, bass, mid, air), shape(q + e.yyx, bass, mid, air)) - s0), f = reflect(d, n);
      float edge = pow(1. - max(0., dot(n, -d)), 4.); vec3 skin = hall(f, 0.8 + 3.2 * edge) * mix(vec3(0.98, 0.97, 0.99), vec3(1.), edge) * 1.35;
      // Before the drop hangs a big screen with the cover, and the metal shows it.
      vec3 to = vec3(dot(f, right), dot(f, cross(right, look)), -dot(f, look)); vec2 s = to.xy / max(1. + to.z, 0.05) * vec2(0.80, -0.80) + 0.5; vec2 in_ = smoothstep(vec2(-0.01), vec2(0.02), s) * smoothstep(vec2(1.01), vec2(0.98), s);
      skin = mix(skin, texture(cover, clamp(s, 0., 1.)).rgb * 1.08, in_.x * in_.y * step(0., to.z + 0.4) * 0.94); skin += mix(a.rgb, b.rgb, 0.5 + 0.5 * n.y) * edge * (0.22 + bass * 0.35);
      o = mix(o, skin, smoothstep(0.02, 0.002, hit));
    }
  }
  o = 1. - exp(-o * 1.45); o += (hash(gl_FragCoord.xy + fract(time)) - 0.5) / 170.; fragColor = vec4(o, 1.) * qt_Opacity;
}
