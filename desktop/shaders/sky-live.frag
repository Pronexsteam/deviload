#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// The colours of the cover, poured: they flow into one another slowly and swell with the bass.
void main() {
  vec2 p = vec2(qt_TexCoord0.x * box.x / box.y, qt_TexCoord0.y) * 1.35 + lean * 0.07; float t = time * 0.055;
  vec2 q = vec2(noise(p * 1.3 + t), noise(p * 1.3 + vec2(5.2, 1.3) - t)), r = vec2(noise(p * 0.9 + 1.1 * q + vec2(1.7, 9.2) + t * 1.4), noise(p * 0.9 + 1.1 * q + vec2(8.3, 2.8) - t * 1.2));
  float f = noise(p * 0.8 + 1.5 * r);
  vec3 o = mix(a.rgb, b.rgb, smoothstep(0.25, 0.75, f)); o = mix(o, c.rgb, smoothstep(0.35, 0.9, q.y * r.x * 1.8));
  o = o * (0.20 + 0.42 * f * f + 0.10 * beat);
  o *= 1. - 0.42 * smoothstep(0.2, 0.95, length((qt_TexCoord0 - vec2(0.68, 0.38)) * vec2(1., 1.1)));
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
