#version 440
// The song's place round a record: a thin ring with a bright head, wider under the hand.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float part; float side; float hot; vec4 a; vec4 b; };
void main() {
  vec2 p = (qt_TexCoord0 - 0.5) * side; float r = length(p), t = fract(atan(p.x, -p.y) / 6.2831853 + 1.), wide = mix(2.2, 5., hot), ring = side * 0.5 - 7.;
  float line = smoothstep(0.8, -0.8, abs(r - ring) - wide * 0.5), done = smoothstep(0.7, -0.7, (t - part) * 6.2831853 * ring);
  vec2 q = vec2(sin(part * 6.2831853), -cos(part * 6.2831853)) * ring; float head = smoothstep(0.8, -0.8, length(p - q) - mix(2.6, 6., hot)), glow = exp(-length(p - q) * 0.22) * 0.5;
  vec4 c = mix(vec4(vec3(1.), 1.) * 0.20, vec4(mix(b.rgb, a.rgb, t / max(part, 0.02)), 1.), done) * line;
  c = c * (1. - head) + vec4(1.) * head; c += vec4(a.rgb, 0.4) * glow * (1. - head) * (0.4 + hot * 0.6);
  fragColor = c * qt_Opacity;
}
