#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// Black glass; two of the cover's colours lie blurred along the top and move so slowly that one hardly sees it.
void main() {
  vec2 p = vec2(qt_TexCoord0.x, qt_TexCoord0.y); float t = time * 0.04; vec3 o = vec3(0.0118);
  vec2 one = (p - vec2(0.74 + 0.08 * sin(t), -0.10)) * vec2(1.25, 1.45), two = (p - vec2(0.24 + 0.10 * cos(t * 0.8), -0.16)) * vec2(1.15, 1.75);
  float fade = smoothstep(0.92, 0.12, p.y); o += (a.rgb * exp(-dot(one, one) * 3.0) * 0.62 + b.rgb * exp(-dot(two, two) * 3.4) * 0.55) * fade * (1. + beat * 0.10);
  o += (hash(gl_FragCoord.xy + fract(time)) - 0.5) / 160.; fragColor = vec4(o, 1.) * qt_Opacity;
}
