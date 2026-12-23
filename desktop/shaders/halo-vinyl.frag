#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
layout(binding = 1) uniform sampler2D shape;
// A record lit by a lamp and a window, made in Blender (scenes/vinyl.py). The light stays where it is; the grooves under it turn.
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float ring(vec2 p, float n) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); float y = mod(i.y, n), z = mod(i.y + 1., n);
  return mix(mix(hash(vec2(i.x, y)), hash(vec2(i.x + 1., y)), f.x), mix(hash(vec2(i.x, z)), hash(vec2(i.x + 1., z)), f.x), f.y);
}
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), w = fwidth(r), t = atan(p.y, p.x) / 6.28318, go = time * 0.10;
  // No record is quite flat: its glints rock as it goes round.
  float rock = 0.030 * sin(go * 6.28318 + r * 2.) + 0.012 * sin(go * 12.566 - r * 5.), s = sin(rock), c_ = cos(rock);
  vec3 c = texture(shape, (mat2(c_, -s, s, c_) * p) * 0.5 + 0.5).rgb; float turn = t - go;
  // Grooves finer than a dot of the screen would only be noise: they are left out until the record is drawn large enough.
  float cut = 0.55 + 0.55 * ring(vec2(r * 60., turn * 24.), 24.) + 0.40 * mix(0.5, ring(vec2(r * 190., turn * 60.), 60.), smoothstep(0.42, 0.20, 190. * w));
  c = c * c * 1.9 * mix(1., cut, smoothstep(0.02, 0.12, c.g)) * (1. + beat * 0.7) + c * 0.45;
  float disc = smoothstep(0.90 + w, 0.90 - w, r) * smoothstep(hole - 0.02, hole, r);
  // Its shadow falls on the wall below, away from the lamp.
  float d = length(p - vec2(-0.020, 0.050)), shade = smoothstep(0.99, 0.84, d) * 0.62 * smoothstep(hole, hole + 0.1, r);
  fragColor = vec4(c * disc, max(disc, shade)) * qt_Opacity;
}
