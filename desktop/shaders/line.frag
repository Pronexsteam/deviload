#version 440
// The line of the song and of the volume: what has passed flows in a small wave while the music plays.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float part; vec2 box; float hot; float swing; float phase; float knob; vec4 deep; vec4 red; vec4 rest; vec4 head; };
void main() {
  // The item is wider than the line by 12 on each side, for the glow of its head.
  vec2 p = vec2(qt_TexCoord0.x * box.x - 12., (qt_TexCoord0.y - 0.5) * box.y); float w = box.x - 24., x = part * w, thick = mix(1.9, 2.9, hot);
  vec2 q = vec2(p.x - clamp(p.x, 2., w - 2.), p.y);
  vec4 o = rest * (1. - smoothstep(thick - 0.5, thick + 0.5, length(q)));
  if (p.x < x - 5.) o *= smoothstep(-9., -4., -(x - p.x)) * 0.;
  float calm = smoothstep(0., 26., p.x) * smoothstep(0., 22., x - p.x), a = p.x * 0.17 - phase, y = swing * calm * sin(a), slope = swing * calm * 0.17 * cos(a);
  vec2 f = vec2(p.x - clamp(p.x, min(2., x), max(2., x)), (p.y - y) / sqrt(1. + slope * slope));
  float done = (1. - smoothstep(thick - 0.4, thick + 0.6, length(f))) * step(0.5, x);
  vec4 paint = mix(deep, red, clamp(p.x / max(x, 1.), 0., 1.)); o = paint * done + o * (1. - done);
  float d = length(p - vec2(x, 0.)), r = mix(knob, 7.5, hot);
  o += vec4(red.rgb, 0.) * exp(-max(d - r, 0.) * 0.32) * 0.42 * hot * step(0.1, r);
  float ball = 1. - smoothstep(r - 0.7, r + 0.5, d); ball *= step(0.1, r); o = head * ball + o * (1. - ball);
  fragColor = o * qt_Opacity;
}
