#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
layout(binding = 1) uniform sampler2D shape;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// The sun's corona, traced along its magnetic lines (scenes/corona.py): red holds the far half, green the near one,
// blue the loops by the edge. The halves sway a little against each other and light travels outward along the threads.
mat2 turn(float a) { float s = sin(a), c = cos(a); return mat2(c, -s, s, c); }
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), out_ = max(r - hole, 0.); vec2 way = p / max(r, 0.001);
  // The beat pushes the rays out, more the farther they are; the moon's edge keeps its place.
  vec2 q = p / (1. + beat * 0.16 * smoothstep(hole, 1., r)) / hole / 2.6;
  float far = texture(shape, turn(0.035 * sin(time * 0.11)) * q * 0.5 + 0.5).r; vec3 near = texture(shape, turn(0.03 * sin(time * 0.083 + 2.)) * q * 0.5 + 0.5).rgb;
  float wind = noise(way * 5. + vec2(r * 7. - time * 0.30, 3.)) * 0.6 + noise(way * 11. - vec2(4., r * 12. - time * 0.42)) * 0.4;
  float threads = (far * 0.62 + near.g * 0.95) * (0.55 + 0.9 * wind + beat * 0.45), fall = exp(-out_ * 2.3);
  float body = 0.26 * exp(-out_ * 7.) + 0.09 * exp(-out_ * 2.6), rim = exp(-out_ * 58.);
  vec3 pearl = vec3(1., 0.90, 0.88);
  float v = threads * fall * 1.30 + body * (1. + beat); vec3 c = mix(accent.rgb * 0.95, pearl, clamp(exp(-out_ * 5.) * 0.62 + threads * 0.22, 0., 1.)) * v;
  c += mix(accent.rgb, pearl, 0.10) * near.b * (0.85 + beat * 0.8) + pearl * rim * (0.50 + beat * 0.45);
  c = 1. - exp(-c * 1.55); float edge = smoothstep(1., 0.58, r) * smoothstep(hole - 0.012, hole, r);
  c *= edge; fragColor = vec4(c, max(c.r, max(c.g, c.b)) * 0.5) * qt_Opacity;
}
