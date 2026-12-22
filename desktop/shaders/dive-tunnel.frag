#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; mat4 low; mat4 high; float qt_Opacity; float time; float beat; float far; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
layout(binding = 1) uniform sampler2D cover;
layout(binding = 2) uniform sampler2D one_;    // a plate of the wall
layout(binding = 4) uniform sampler2D three_;  // the ring of the star
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float one(int n) { n = clamp(n, 0, 31); return n < 16 ? low[n / 4][n % 4] : high[(n - 16) / 4][n % 4]; }
// The loudness at x: 0 is the lowest bass, 1 the highest air.
float band(float x) { float n = clamp(x, 0., 1.) * 31.; int i = int(n); return mix(one(i), one(i + 1), fract(n)); }
const float LONG = 1.6568;   // of a plate, when the wall is one away
// A flight through a shaft of eight walls; the cover is the light at its end. A plate is rendered (scenes/tunnel.py) with every light apart:
// red what comes from everywhere, green what grazes it from the end, blue its lamps.
void main() {
  vec2 p = (qt_TexCoord0 * 2. - 1.) * vec2(box.x / box.y, -1.);
  vec2 bend = vec2(sin(far * 0.21), cos(far * 0.17)) * 0.10 + lean * vec2(0.22, -0.18); p -= bend * exp(-dot(p, p) * 0.7); vec2 flat_ = p;
  float turn = time * 0.03 + sin(far * 0.08) * 0.35; p = mat2(cos(turn), -sin(turn), sin(turn), cos(turn)) * p;
  float wall = floor(atan(p.y, p.x) / 0.78539816 + 0.5), ang = wall * 0.78539816; vec2 n = vec2(cos(ang), sin(ang)); float d = max(dot(p, n), 0.02), across = dot(p, vec2(-n.y, n.x)) / d / 0.41421356;
  float deep = 0.80 / d, z = (deep + far * 1.15) / LONG, name = mod(wall + 8., 8.); vec2 uv = vec2(across * 0.5 + 0.5, -z - name * 0.37); if (mod(name, 2.) > 0.5) uv.x = 1. - uv.x;
  // Seen at a slant a plate is squeezed along the flight: several looks along it instead of one blurred one.
  float gu = 1.2071 / d / box.y, gv = 0.80 / (d * d) / LONG * 2. / box.y, part = max(gu, gv / 6.); vec3 t = vec3(0.);
  for (int k = 0; k < 6; k++) { vec2 at = vec2(clamp(uv.x, 0.002, 0.998), fract(uv.y + (float(k) - 2.5) / 6. * gv)); t += textureGrad(one_, at, vec2(gu, 0.), vec2(0., part)).rgb; }
  t /= 6.;
  // The lamps: a band for every wall, and with the kick a wave of light runs along them toward us.
  float cell = floor(uv.y), lamp = clamp(floor((uv.y - cell - 0.05) / 0.225), 0., 3.), row = -cell * 4. - lamp, place = (-(cell + 0.1625 + lamp * 0.225) - name * 0.37) * LONG - far * 1.15, v = band(name < 4.5 ? name / 4.6 : (8. - name) / 4.6);
  float wave = fract(place * 0.105 + time * 0.42), run = exp(-wave * 7.) + exp(-(1. - wave) * 22.), on = 0.16 + v * v * 0.95 + run * (0.35 + beat * 1.6);
  vec3 tone = mix(a.rgb, b.rgb, 0.5 + 0.5 * sin(row * 0.22 + name * 0.8)), end = mix(textureLod(cover, vec2(0.5), 7.).rgb, mix(a.rgb, vec3(1.), 0.35), 0.55), fog = c.rgb * 0.10 + a.rgb * (0.05 + beat * 0.05);
  float graze = t.g * t.g * (1.6 + t.g), near = exp(-deep * 0.16);
  vec3 o = t.r * t.r * (mix(vec3(0.55), tone, 0.45) * 0.42 + tone * run * (0.10 + beat * 0.45)) * near;
  o += graze * end * (0.55 + 1.1 * smoothstep(0.8, 6., deep)) * (0.85 + beat * 0.45);
  o += (tone * t.b * 1.5 + vec3(1.) * smoothstep(0.75, 1., t.b) * 0.55) * on;
  o *= 1. - 0.45 * smoothstep(0.86, 1., abs(across)); o = mix(fog, o, exp(-deep * 0.085));
  // The end: the cover in its ring, and its light in the dust of the shaft.
  float R = 0.150 + beat * 0.010, r = length(flat_), px = 2. / box.y / R; vec2 q = flat_ / R; float shaft = 0.75 + 0.25 * sin(atan(flat_.y, flat_.x) * 8. + turn * 8.);
  o += end * (exp(-max(r - R, 0.) * 7.) * (0.42 + beat * 0.5) + exp(-max(r - R, 0.) * 1.6) * 0.085 * shaft);
  if (length(q) < 1.16) {
    vec4 g = textureLod(three_, vec2(q.x, -q.y) / 2.4 + 0.5, log2(max(1., 1024. / (1.2 * R * box.y)))); vec3 k = g.rgb * g.rgb * (3. - 2. * g.rgb); o = o * (1. - g.a) + vec3(1.) * k.r * 0.8 + b.rgb * k.g + a.rgb * k.b * (0.7 + beat);
    vec3 art = texture(cover, vec2(q.x, -q.y) * 0.5 + 0.5).rgb; o = mix(o, art * 1.25 + a.rgb * smoothstep(0.85, 1., length(q)) * 0.3, smoothstep(1. + px, 1. - px, length(q)));
  }
  // Dust flies past.
  for (int k = 0; k < 2; k++) { float m = float(k), w = fract(far * (0.10 + 0.05 * m) + m * 0.5); vec2 u = flat_ / mix(0.05, 1.9, w * w) * 2.2 + m * 13., id = floor(u); if (hash(id) > 0.86) { vec2 f = fract(u) - 0.5 - (vec2(hash(id + 3.), hash(id + 7.)) - 0.5) * 0.6; o += mix(end, vec3(1.), 0.4) * smoothstep(0.045, 0.02, length(f)) * w * (1. - w) * 0.9 * smoothstep(R, R + 0.2, r); } }
  o = 1. - exp(-o * 1.35); o += (hash(gl_FragCoord.xy + fract(time)) - 0.5) / 170.; fragColor = vec4(o, 1.) * qt_Opacity;
}
