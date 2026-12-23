#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
layout(binding = 1) uniform sampler2D shape;    // the glass with its drops (scenes/drops.py)
layout(binding = 2) uniform sampler2D more;     // the street
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
vec2 cover(vec2 uv, float wide) { float s = box.x / box.y / wide; vec2 k = s > 1. ? vec2(1., 1. / s) : vec2(s, 1.); return (uv - 0.5) * k * 0.96 + 0.5; }
// Rain on a window at night. The street behind it is out of focus (scenes/city.py); every drop is a little lens and shows
// the whole street upside down, and where one has run the misted glass is clear.
vec2 view(vec2 uv) { return cover(uv, 1.7778) + lean * 0.022; }
vec4 run(vec2 p, float size, float t) {
  vec2 grid = vec2(1., 3.2) * size; float col = floor(p.x / grid.x), shift = hash(vec2(col, 7.)), y = p.y - t * (0.035 + 0.05 * shift) * (size / 0.07) + shift * 9.;
  vec2 id = vec2(col, floor(y / grid.y)), f = vec2(p.x / grid.x - col, fract(y / grid.y)); float seed = hash(id); if (seed < 0.62) return vec4(0.);
  float s = fract(t * 0.10 + seed), stick = 0.55 + 0.32 * sin(6.283 * s + sin(6.283 * s) * 0.9), x = 0.5 + (seed - 0.76) * 1.2 + 0.05 * sin(f.y * 14. + seed * 20.);
  vec2 d = (f - vec2(x, stick)) * grid; float big = size * (0.12 + 0.10 * hash(id + 3.)); d.y *= d.y < 0. ? 0.70 : 0.95; float l = length(d) / big, m = smoothstep(1., 0.90, l);
  float path = smoothstep(big * 0.75, big * 0.45, abs(d.x)) * step(f.y, stick) * smoothstep(0.02, stick, f.y);
  return vec4(d / big, m, path);
}
void main() {
  vec2 p = vec2(qt_TexCoord0.x * box.x / box.y, qt_TexCoord0.y), uv = view(qt_TexCoord0); vec4 run_ = run(p, 0.105, time); float path = run_.w * step(0.02, run_.w);
  // Where a drop has run the glass is wiped: the ones that lay there are gone.
  vec3 g = texture(shape, p * 0.86 + vec2(0.13, 0.07)).rgb; vec2 n = (g.rg - 0.5) * 2.; float wet = g.b * (1. - smoothstep(0.05, 0.4, path));
  if (run_.z > min(wet, 0.5)) { vec2 q = run_.xy / max(1., length(run_.xy)); n = q * 0.93; wet = run_.z; }
  vec3 sharp = textureLod(more, uv, 0.6).rgb, mist = textureLod(more, uv, 5.4).rgb, glass = mix(sharp, mist, mix(0.42, 0.08, clamp(path, 0., 1.))); glass = glass * glass * 2.1 + vec3(0.004, 0.006, 0.010);
  // A drop shows what lies far to the other side of it, smaller and upside down; its upper edge is dark, its floor gathers the light.
  float steep = dot(n, n), z = sqrt(max(1. - steep, 0.));
  // In a small drop one dot of the screen sees a wide piece of the street, so it is given the middle of it and not one lamp by chance.
  vec2 at = uv - n * vec2(0.17, 0.24) * (0.35 + 0.65 * steep), turn = fwidth(n); float wide = dot(turn, turn), few = 60. / (1. + 30. * wide); vec3 in_ = textureLod(more, at, clamp(log2(length(fwidth(at)) * float(textureSize(more, 0).x)), 3.4, 7.)).rgb; in_ = in_ * in_ * 2.6;
  in_ = in_ * (0.62 + 0.62 * n.y) * mix(1., 0.35, smoothstep(0.80, 1., sqrt(steep))) + mist * mist * 0.55 + vec3(0.005, 0.007, 0.010); in_ += vec3(0.80, 0.90, 1.) * pow(max(dot(vec3(n, z), vec3(-0.44, -0.60, 0.668)), 0.), few) * 0.26 * few / 60.;
  vec3 o = mix(glass, in_, wet * 0.92) * (1. + beat * 0.30); o *= 1. - 0.42 * length((qt_TexCoord0 - 0.5) * vec2(1., 0.9));
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
