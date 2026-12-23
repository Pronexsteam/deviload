#version 440
// What every button, row and card is made of: a clear or a coloured stone with light under the pointer,
// a rim that lights up near it, and a wave from where it was pressed.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float radius; vec2 box; vec2 spot; vec2 from; float glow; float wave; float fill; float body; float on; float light; vec4 high; vec4 deep; vec4 accent; vec4 ink; };
float shape(vec2 p) { vec2 q = abs(p) - box * 0.5 + radius; return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius; }
vec4 over(vec4 under, vec3 c, float a) { a = clamp(a, 0., 1.); return vec4(c * a, a) + under * (1. - a); }
void main() {
  vec2 p = qt_TexCoord0 * box; float d = shape(p - box * 0.5), inside = 1. - smoothstep(-0.9, 0.1, d);
  if (inside <= 0.) { fragColor = vec4(0.); return; }
  float v = qt_TexCoord0.y, away = length(p - spot);
  vec4 o = over(vec4(0.), mix(ink.rgb, vec3(1.), light), body * mix(mix(0.17, 0.62, light), mix(0.05, 0.36, light), v));
  o = over(o, accent.rgb, on * 0.18);
  // The coloured stone: one matt colour, a little lighter above and a little darker below.
  vec3 stone = mix(mix(accent.rgb, high.rgb, 0.22), mix(accent.rgb, deep.rgb, 0.38), v);
  o = over(o, stone, fill);
  float r = clamp(box.y * 0.95, 26., 130.);
  vec3 shine = mix(mix(ink.rgb, accent.rgb, mix(0.45, 0.9, light)), vec3(1.), fill);
  o = over(o, shine, glow * (exp(-away * away / (r * r)) * 0.26 + 0.05));
  float reach = wave * (length(box) + 12.), run = length(p - from);
  o = over(o, mix(accent.rgb, vec3(1.), max(fill, 0.35)), wave < 1. ? 0.30 * (1. - wave) * (1. - smoothstep(reach - 16., reach, run)) : 0.);
  // The rim: lit from above, and wherever the pointer comes near. In the colour of the theme: a white one looks like a cut edge.
  float rim = smoothstep(-1.7, -0.7, d), top = 0.35 + 0.65 * smoothstep(1., 0., v);
  o = over(o, mix(mix(vec3(1.), ink.rgb, light), accent.rgb, mix(0.30, 0.92, on) * (1. - fill)), rim * (body * mix(0.24, 0.16, light) * mix(1., 0.55, on) * top + fill * 0.12 * top + on * 0.16));
  o = over(o, mix(vec3(1.), accent.rgb, mix(0.72, 1., light) * (1. - fill)), rim * glow * exp(-away * away / 5200.) * mix(0.55, 0.30, fill));
  fragColor = o * inside * qt_Opacity;
}
