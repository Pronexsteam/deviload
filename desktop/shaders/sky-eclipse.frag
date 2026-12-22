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
// Day turned into night: the real stars come out over a cherry dusk that lies along the edges of the sky.
void main() {
  vec2 uv = qt_TexCoord0 + lean * 0.012, p = uv - vec2(0.72, 0.38);
  float far = clamp(length(p * vec2(1.05, 1.3)) * 1.35 - 0.3, 0., 1.); far = far * far * (3. - 2. * far);
  float veil = noise(uv * vec2(2.2, 3.) + vec2(time * 0.012, -time * 0.008)) * noise(uv * vec2(5., 4.) - time * 0.01);
  vec3 o = mix(vec3(0.010, 0.005, 0.010), vec3(0.185, 0.020, 0.064), far) * (0.62 + veil * 1.05), s = texture(shape, cover(qt_TexCoord0, 1.7778) + lean * 0.010).rgb;
  o += s * s * vec3(0.95, 0.72, 0.72) * (1. - far * 0.72) * 0.75;
  o += (hash(gl_FragCoord.xy + fract(time)) - 0.5) / 160.; fragColor = vec4(o, 1.) * qt_Opacity;
}
