#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; mat4 low; mat4 high; float qt_Opacity; float time; float beat; float far; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
layout(binding = 1) uniform sampler2D cover;
layout(binding = 2) uniform sampler2D one_;    // the blades
layout(binding = 3) uniform sampler2D two_;    // the wide ones under them
layout(binding = 4) uniform sampler2D three_;  // the ring
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float one(int n) { n = clamp(n, 0, 31); return n < 16 ? low[n / 4][n % 4] : high[(n - 16) / 4][n % 4]; }
// The loudness at x: 0 is the lowest bass, 1 the highest air.
float band(float x) { float n = clamp(x, 0., 1.) * 31.; int i = int(n); return mix(one(i), one(i + 1), fract(n)); }
const float PI = 3.14159265;
// A machine of polished steel round the cover: blades slide out for the bands, wide ones open with the bass. Its parts are rendered (scenes/star.py)
// with every light apart: red the lamp above, green the lights from the sides, blue the glow of the ring.
vec3 light(vec4 t, float glow) { vec3 k = t.rgb * t.rgb * (3. - 2. * t.rgb); return vec3(0.97, 0.99, 1.03) * k.r * 1.25 + mix(a.rgb, vec3(1.), 0.25) * t.r * 0.14 + mix(b.rgb, vec3(1.), 0.06) * k.g * (0.95 + beat * 0.45) + a.rgb * k.b * glow; }
// One of "count" blades: q in radii of the cover, "out" how far it stands out.
vec4 blade(sampler2D s, vec2 q, float count, float half_, float lod, out float v, out float along) {
  float cell = atan(q.x, q.y) / (2. * PI) * count - half_, id = floor(cell + 0.5) + half_, ang = id / count * 2. * PI; vec2 dir = vec2(sin(ang), cos(ang)), side = vec2(dir.y, -dir.x);
  float x = abs(id) / count * 2.; v = half_ > 0. ? 0.30 * band(0.04) + 0.25 * band(0.12) + 0.45 * beat : band(x > 1. ? 2. - x : x); v = clamp(v, 0., 1.);
  along = dot(q, dir) + (half_ > 0. ? mix(0.46, 0., v) : mix(0.80, 0., pow(v, 0.8)));
  vec2 at = dir * along + side * dot(q, side); return along < 1.97 && along > 1.03 ? textureLod(s, vec2(at.x, -at.y) / 4. + 0.5, lod) : vec4(0.);
}
void main() {
  vec2 p = (qt_TexCoord0 * 2. - 1.) * vec2(box.x / box.y, -1.) + lean * vec2(-0.05, 0.04) + vec2(0., -0.10);
  float S = 0.395 * (1. + beat * 0.022); vec2 q = p / S, tilt = vec2(sin(time * 0.31), cos(time * 0.23)) * 0.045 + lean * vec2(0.10, -0.08); q /= 1. - dot(q, tilt);
  float r = length(q), t = atan(q.x, q.y), side = abs(t) / PI, lod = max(0., log2(1536. / (2. * S * box.y)));
  // A dark room: the light leaks out between the blades and lies in the air.
  float loud = band(side), wide = (band(side - 0.05) + loud + band(side + 0.05)) / 3.;
  vec3 o = mix(c.rgb * 0.34, vec3(0.004), smoothstep(0.4, 4.6, r)) + a.rgb * exp(-max(r - 1., 0.) * 1.15) * (0.10 + wide * 0.34 + beat * 0.16);
  float gap = 0.5 - 0.5 * cos(t * 72.); o += mix(a.rgb, b.rgb, 0.35) * gap * wide * wide * exp(-max(r - 1.1, 0.) * 0.95) * 0.34;
  for (int n = 0; n < 3; n++) {
    float k = float(n), z = fract(far * (0.04 + 0.015 * k) + k / 3.); vec2 u = p / mix(0.08, 1.9, z * z) * 2.6 + k * 17., id = floor(u), f = fract(u) - 0.5; float s = hash(id);
    if (s > 0.84) { vec2 at = (vec2(hash(id + 3.), hash(id + 7.)) - 0.5) * 0.6; float d = length(f - at), big = mix(0.03, 0.12, hash(id + 11.)); o += mix(vec3(1.), a.rgb, 0.6) * smoothstep(big, big * 0.55, d) * (0.5 + 0.5 * smoothstep(big * 0.3, big, d)) * z * (1. - z) * 0.42 * smoothstep(1.2, 2.2, r); }
  }
  if (r > 1.09 && r < 2.1) {
    float v, at; vec4 w = blade(two_, q, 36., 0.5, lod - 0.58, v, at); o = o * (1. - w.a) + light(w, 0.30 + v * 1.5) * 0.85;
    vec4 dark = blade(one_, q + vec2(-0.012, 0.030), 72., 0., lod + 1., v, at); o *= 1. - dark.a * 0.62;
    vec4 s = blade(one_, q, 72., 0., lod, v, at); vec3 steel = light(s, 0.25 + v * 1.7);
    // The tip of a loud blade is hot.
    steel += s.a * mix(a.rgb, vec3(1.), 0.25) * pow(smoothstep(1.20, 1.94, at), 2.) * v * v * 1.25; o = o * (1. - s.a) + steel;
    o *= mix(0.42, 1., smoothstep(1.11, 1.26, r));
  }
  if (r < 1.16) {
    vec4 g = textureLod(three_, vec2(q.x, -q.y) / 2.4 + 0.5, max(0., lod - 0.4)); vec3 ring = light(g, 0.40 + beat * 1.3);
    // The scale and its twelve lamps turn a notch with every kick.
    float turn = t / (2. * PI) + far * 0.021, px = fwidth(r), fine = abs(fract(turn * 144.) - 0.5) / 144. * 2. * PI * r, big = abs(fract(turn * 12.) - 0.5) / 12. * 2. * PI * r;
    float ink = smoothstep(px, 0., fine - 0.0022) * smoothstep(1.078 - px, 1.078, r) * smoothstep(1.094 + px, 1.094, r) + smoothstep(px, 0., big - 0.0042) * smoothstep(1.078 - px, 1.078, r) * smoothstep(1.110 + px, 1.110, r); ring *= 1. - 0.80 * min(ink, 1.) * smoothstep(0.02, 0.006, px);
    float id = floor(turn * 12.), lamp = length(vec2((fract(turn * 12.) - 0.5) / 12. * 2. * PI * r, r - 1.0535)), on = 0.35 + 0.65 * band(abs(fract((id + 0.5) / 12.) * 2. - 1.)) + beat * 0.6;
    ring += mix(a.rgb, vec3(1.), 0.55) * (smoothstep(0.010 + px, 0.010 - px, lamp) * on * 1.3 + exp(-lamp * 52.) * on * 0.30); o = o * (1. - g.a) + ring * g.a;
    // The cover sits deep in the ring under a glass.
    float sway = 0.05 * sin(time * 0.5); vec2 e = mat2(cos(sway), -sin(sway), sin(sway), cos(sway)) * q; vec3 art = texture(cover, vec2(e.x, -e.y) * 0.5 + 0.5).rgb;
    art *= 0.50 + 0.50 * smoothstep(1.0, 0.86, length(q - vec2(0.02, -0.035))); vec2 h = q - vec2(-0.35, 0.62) - lean * 0.2; art += vec3(1.) * smoothstep(0.62, 0.0, abs(h.x * 0.6 + h.y)) * smoothstep(0.2, 1.0, r) * smoothstep(-0.1, 0.7, q.y - q.x * 0.4) * 0.10;
    art += mix(a.rgb, vec3(1.), 0.3) * smoothstep(0.93, 1., r) * (0.12 + beat * 0.45); o = mix(o, art * 1.15, smoothstep(1. + px, 1. - px, r));
  }
  o = 1. - exp(-o * 1.35); o += (hash(gl_FragCoord.xy + fract(time)) - 0.5) / 170.; fragColor = vec4(o, 1.) * qt_Opacity;
}
