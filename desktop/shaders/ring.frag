#version 440
// The ring round a story that waits; a seen one is a thin plain line.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float turn; float seen; float side; vec4 a; vec4 b; };
void main() {
  vec2 p = (qt_TexCoord0 - 0.5) * side; float r = length(p), t = fract(atan(p.y, p.x) / 6.2831853 + turn), wide = mix(3.2, 1.6, seen), d = abs(r - side * 0.5 + 2.2) - wide * 0.5;
  vec3 c = mix(mix(a.rgb, b.rgb, 0.5 - 0.5 * cos(t * 6.2831853)), vec3(0.55), seen); float k = smoothstep(0.7, -0.7, d) * mix(1., 0.55, seen);
  fragColor = vec4(c * k, k) * qt_Opacity;
}
