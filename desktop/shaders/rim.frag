#version 440
// The light on the edge of a small drop that lies on the glass: the chosen place, a switch. Only light, nothing behind it.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; vec2 box; float radius; float power; };
float shape(vec2 p) { vec2 q = abs(p) - box * 0.5 + radius; return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius; }
// Which way the nearest edge lies.
vec2 toward(vec2 p) { vec2 q = abs(p) - box * 0.5 + radius; return (max(q.x, q.y) > 0. ? normalize(max(q, 0.)) : q.x > q.y ? vec2(1., 0.) : vec2(0., 1.)) * vec2(p.x < 0. ? -1. : 1., p.y < 0. ? -1. : 1.); }
void main() {
  vec2 p = (qt_TexCoord0 - 0.5) * box, n = toward(p); float d = shape(p);
  float facing = dot(n, normalize(vec2(-0.55, -0.83))), along = p.x / box.x + p.y / box.y * 0.4, t = clamp(1. + d / min(12., radius), 0., 1.);
  float lit = pow(max(facing, 0.), 2.) * smoothstep(0.5, -0.5, along), through = pow(max(-facing, 0.), 2.) * smoothstep(-0.5, 0.5, along);
  float line = smoothstep(-1.7, -0.7, d) * (1. - smoothstep(-0.75, 0.25, d));
  float v = (line * (lit * 0.60 + through * 0.34 + 0.05) + t * t * t * (1. - smoothstep(-0.75, 0.25, d)) * (lit * 0.12 + through * 0.08)) * power;
  fragColor = vec4(v) * qt_Opacity;
}
