#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
layout(binding = 1) uniform sampler2D shape;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
vec2 cover(vec2 uv, float wide) { float s = box.x / box.y / wide; vec2 k = s > 1. ? vec2(1., 1. / s) : vec2(s, 1.); return (uv - 0.5) * k * 0.96 + 0.5; }
// Midday on a white wall: real shadows of two branches (scenes/land.py), the near one crisp, the far one melted; the wind moves them.
void main() {
  vec2 p = vec2(qt_TexCoord0.x * box.x / box.y, qt_TexCoord0.y), uv = cover(qt_TexCoord0, 1.7778);
  float gust = 0.6 + 0.4 * sin(time * 0.21) * sin(time * 0.13 + 1.); vec2 hang = vec2(1.05, 0.1) - uv; float reach = length(hang);
  // The farther from the trunk, the wider a twig swings; leaves tremble on their own.
  vec2 swing = vec2(-hang.y, hang.x) * 0.020 * sin(time * 0.75 + reach * 1.6) * gust, shake = 0.0022 * vec2(sin(time * 2.3 + uv.y * 31. + uv.x * 17.), cos(time * 1.9 + uv.x * 37.)) * gust;
  float near = texture(shape, uv + swing + shake + lean * 0.014).r, far = textureLod(shape, uv + swing * 1.5 + vec2(0.012 * sin(time * 0.5 + 2.), 0.) + lean * 0.030, 1.).g, side = smoothstep(0.02, 0.62, qt_TexCoord0.x);
  float wall = noise(p * 260.) * 0.4 + noise(p * 90.) * 0.35 + noise(p * 14.) * 0.25; vec3 lit = mix(vec3(1., 0.992, 0.970), c.rgb, 0.10 + 0.55 * qt_TexCoord0.y);
  float shade = 1. - (1. - near * 0.46) * (1. - far * 0.17); shade *= side; vec3 o = lit * mix(vec3(1.), a.rgb * 0.86, shade * 0.86) * (0.982 + 0.034 * wall);
  o += vec3(1., 0.86, 0.60) * 0.030 * beat * (1. - shade);
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
