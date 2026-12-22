#version 440
// One clip turns into the next, by the same sums as FFmpeg's xfade.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float kind; vec2 box; float part; float radius; };
layout(binding = 1) uniform sampler2D from;
layout(binding = 2) uniform sampler2D to;
void main() {
  vec2 uv = qt_TexCoord0;
  float p = 1. - part;
  vec3 a = texture(from, uv).rgb, b = texture(to, uv).rgb, c = mix(b, a, p);
  if (kind > 1.5 && kind < 3.5) { vec3 bg = vec3(kind > 2.5 ? 1.091 : -0.073); c = mix(mix(bg, b, 1. - smoothstep(0.2, 1., p)), mix(bg, a, smoothstep(0.8, 1., p)), p); c = clamp(c, 0., 1.); }
  else if (kind > 3.5 && kind < 4.5) c = uv.x < p ? texture(from, uv + vec2(part, 0.)).rgb : texture(to, uv - vec2(p, 0.)).rgb;
  else if (kind > 4.5 && kind < 5.5) c = uv.y < p ? texture(from, uv + vec2(0., part)).rgb : texture(to, uv - vec2(0., p)).rgb;
  else if (kind > 5.5 && kind < 6.5) c = uv.x > p ? b : a;
  else if (kind > 6.5) { vec2 q = (uv - 0.5) * box; c = mix(b, a, smoothstep(0., 1., length(q) / length(box * 0.5) + (p - 0.5) * 3.)); }
  float inside = 1.;
  if (radius > 0.) { vec2 q = abs(uv - 0.5) * box - box * 0.5 + radius; inside = 1. - smoothstep(-0.7, 0.7, length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius); }
  fragColor = vec4(c, 1.) * inside * qt_Opacity;
}
