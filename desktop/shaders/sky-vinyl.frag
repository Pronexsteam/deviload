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
// An evening room: a lamp grazing a wall of walnut slats (scenes/vinyl.py), a little dust in its light.
void main() {
  vec3 w = texture(shape, cover(qt_TexCoord0, 1.7778) + lean * 0.010).rgb, o = w * w * 1.25 * (1. + beat * 0.14 * w.r) + w * 0.10;
  vec2 p = vec2(qt_TexCoord0.x * box.x / box.y, qt_TexCoord0.y), l = p - vec2(0.72 * box.x / box.y, -0.05); float cone = exp(-dot(l, l) * 2.2);
  vec2 q = p * 21. + vec2(time * 0.04, -time * 0.07) + lean, i = floor(q); float s = hash(i);
  if (s > 0.90) o += a.rgb * smoothstep(0.045, 0., length(fract(q) - 0.5 + 0.3 * vec2(sin(time * 0.3 + s * 30.), cos(time * 0.24 + s * 50.)))) * cone * 0.42;
  o *= 1. - 0.30 * smoothstep(0.5, 1., qt_TexCoord0.y);
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
