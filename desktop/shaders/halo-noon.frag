#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
layout(binding = 1) uniform sampler2D shape;
// The low sun behind the song: one warm disc of light on the wall, soft at its edge, and the shadow the song throws.
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), swell = 1. + beat * 0.05, disc = 1. - smoothstep(0.58 * swell, 0.72 * swell, r), air = exp(-max(r - 0.66 * swell, 0.) * 7.) * smoothstep(1., 0.7, r);
  vec3 sun = mix(vec3(1., 0.88, 0.66), vec3(1., 0.74, 0.50), smoothstep(-0.7, 0.8, p.y));
  float shade = exp(-pow(max(length(p - vec2(0.03, 0.07)) - hole, 0.) * 13., 2.)) * 0.24;
  float v = max(disc * mix(0.80, 0.34, smoothstep(hole, 0.68, r)), air * 0.30); vec3 c = mix(sun, vec3(0.42, 0.20, 0.10), shade * disc);
  fragColor = vec4(c * v, v) * smoothstep(hole - 0.02, hole - 0.005, r) * qt_Opacity;
}
