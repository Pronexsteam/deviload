#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// Flat charcoal; the cover's colour comes down from the top and is gone before the middle.
void main() {
  vec2 p = qt_TexCoord0; float down = p.y + 0.05 * (p.x - 0.5); vec3 tone = a.rgb * (0.62 + beat * 0.05), base = vec3(0.0705);
  float v = exp(-down * down * 7.5); vec3 o = mix(base, tone, v * 0.92); o = mix(o, base, smoothstep(0.25, 0.75, down));
  o += (hash(gl_FragCoord.xy + fract(time)) - 0.5) / 160.; fragColor = vec4(o, 1.) * qt_Opacity;
}
