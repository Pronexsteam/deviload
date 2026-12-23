#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; vec2 sun; float eye; };
layout(binding = 1) uniform sampler2D shape;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
vec2 cover(vec2 uv, float wide) { float s = box.x / box.y / wide; vec2 k = s > 1. ? vec2(1., 1. / s) : vec2(s, 1.); return (uv - 0.5) * k * 0.96 + 0.5; }
// A clearing on Christmas night (scenes/xmas.py): the lamps of the house breathe with the bass, snow falls at four distances.
float snow(vec2 p, float cells, float pace, float blur, float seed) {
  p = p * cells + vec2(lean.x * cells * 0.03 + sin(time * 0.22 + seed + p.y * 1.7) * 0.35, -time * pace); vec2 id = floor(p), f = fract(p) - 0.5; float h = hash(id + seed); if (h > 0.34) return 0.;
  vec2 off = (vec2(hash(id + seed + 1.7), hash(id + seed + 4.3)) - 0.5) * 0.6 + 0.12 * vec2(sin(time * 0.7 + h * 40.), 0.); float big = 0.045 + 0.075 * hash(id + seed + 8.1);
  return smoothstep(big, big * blur, length(f - off)) * (0.45 + 0.55 * hash(id + seed + 2.9));
}
void main() {
  vec2 uv = cover(qt_TexCoord0, 1.7778); vec3 g = texture(shape, uv + lean * 0.010).rgb, o = g * g * 1.05; float warm = clamp((g.r - g.b) * 1.8, 0., 1.);
  o *= 1. + warm * (beat * 0.55 + 0.10 * sin(time * 1.7 + uv.x * 90. + uv.y * 60.)); o = mix(o, g * 0.62, 0.35);
  vec2 p = vec2(qt_TexCoord0.x * box.x / box.y, qt_TexCoord0.y); float dot_ = fwidth(p.y);
  float s = snow(p, 34., 1.1, 0.4, 3.) * 0.30 * smoothstep(0.20, 0.08, dot_ * 34.) + snow(p, 19., 0.95, 0.4, 17.) * 0.42 + snow(p, 9.5, 0.75, 0.25, 31.) * 0.50 + snow(p, 4.2, 0.52, 0.02, 47.) * 0.22;
  // Near the song the flakes take its warm light.
  float near = exp(-max(length(qt_TexCoord0 * box - sun) / eye - 1., 0.) * 1.4); o += mix(vec3(0.80, 0.88, 1.) * 0.62, vec3(1.15, 0.86, 0.55), near) * s; o *= 1. - 0.30 * smoothstep(0.55, 0.10, qt_TexCoord0.x) - 0.20 * smoothstep(0.75, 1., qt_TexCoord0.y);
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
