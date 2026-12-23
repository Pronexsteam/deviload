#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
layout(binding = 1) uniform sampler2D shape;
layout(binding = 2) uniform sampler2D more;
layout(binding = 3) uniform sampler2D stars;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
vec2 cover(vec2 uv, float wide) { float s = box.x / box.y / wide; vec2 k = s > 1. ? vec2(1., 1. / s) : vec2(s, 1.); return (uv - 0.5) * k * 0.96 + 0.5; }
// Northern lights, reckoned in space (scenes/aurora.py) at two moments that flow into each other. Their rays run together high
// above, and a shimmer goes along them; the mountains are cut by water (scenes/ridge.py), and the lake repeats it all.
vec3 lights(vec2 uv) {
  uv.x = (uv.x - 0.5) * 0.98 + 0.5; uv.y *= 1.42; float ray = (uv.x - 0.5) / (uv.y + 1.39);
  uv.x += 0.006 * sin(uv.x * 9. + time * 0.05) + 0.003 * sin(uv.x * 23. - time * 0.083) + lean.x * 0.012;
  vec3 t = texture(shape, uv).rgb; float v = mix(t.r, t.g, 0.5 + 0.5 * sin(time * 0.045));
  v *= v * (0.62 + 0.76 * noise(vec2(ray * 90. + time * 0.05, time * 0.22))) * smoothstep(1., 0.94, uv.y);
  return mix(a.rgb * mix(a.rgb, vec3(1.), 0.10), b.rgb * mix(b.rgb, vec3(1.), 0.25), smoothstep(0.14, 0.62, t.b)) * v * (1.75 + beat * 0.8);
}
void main() {
  float wide = box.x / box.y, shore = 0.86; vec2 p = vec2(qt_TexCoord0.x * wide, qt_TexCoord0.y), q = p; bool wet = p.y > shore; float deep = p.y - shore;
  // Long low waves pull the picture in the lake down into strokes.
  if (wet) { float z = 0.05 / (deep + 0.012); q.y = shore - deep * 1.05 + (noise(vec2(p.x * 7. * z, z * 26. + time * 0.5)) - 0.5) * 0.10 * min(deep * 9., 1.); q.x += (noise(vec2(p.x * 13. * z, z * 40. - time * 0.4)) - 0.5) * 0.018; }
  vec2 uv = vec2(q.x / wide, q.y); vec3 fire = lights(uv);
  vec3 s = texture(stars, cover(vec2(uv.x, uv.y * 0.9), 1.7778) + lean * 0.006).rgb, o = mix(vec3(0.004, 0.010, 0.024), vec3(0.012, 0.040, 0.050), smoothstep(0.1, 0.8, q.y));
  o += s * s * vec3(0.8, 0.95, 1.) * 0.95 * smoothstep(0.82, 0.35, q.y) + fire;
  float span = max(wide, 1.5) * 1.05, tall = span * 0.28125; vec2 m = vec2((q.x - wide * 0.5) / span + 0.5 + lean.x * 0.010, 1. - (shore + 0.022 * tall / 0.5 - q.y) / tall);
  if (m.y > 0. && m.y < 1.) {
    float fine = max(0., log2(fwidth(qt_TexCoord0.x) * 2560.)); vec3 g = textureLod(more, m, fine + 2.0).rgb; g.g = textureLod(more, m, fine + 0.6).g; float in_ = smoothstep(0.25, 0.75, g.g), mist = smoothstep(0.55, 1., m.y);
    vec3 land = g.r * a.rgb * (0.040 + beat * 0.025) + g.b * vec3(0.022, 0.040, 0.062) + vec3(0.003, 0.008, 0.012); land = mix(land, vec3(0.010, 0.036, 0.042), mist * 0.55); o = mix(o, land, in_);
  }
  if (wet) o = o * mix(0.92, 0.50, clamp(deep * 7., 0., 1.)) + vec3(0.001, 0.006, 0.009); o += vec3(0.010, 0.032, 0.034) * exp(-abs(p.y - shore) * 40.);
  o = 1. - exp(-o * 1.25);
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
