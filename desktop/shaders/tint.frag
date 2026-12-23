#version 440
// The colours of a picture as soft light behind a heading. The picture comes a few points wide, so there is nothing to blur.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float power; };
layout(binding = 1) uniform sampler2D source;
void main() {
  vec2 uv = qt_TexCoord0; vec3 c = vec3(0.);
  for (int i = 0; i < 4; i++) c += texture(source, vec2(0.2 + 0.2 * float(i), 0.3 + 0.4 * fract(float(i) * 0.5 + uv.x * 0.3))).rgb * 0.25;
  float grey = dot(c, vec3(0.3, 0.6, 0.1)); c = max(mix(vec3(grey), c, 1.35), 0.);
  float far = length((uv - vec2(0.12, 0.30)) * vec2(1.05, 1.35)), seen = pow(max(0., 1. - far), 1.7) * smoothstep(0., 0.16, uv.y);
  float grain = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) / 255.;
  float a = seen * power; fragColor = vec4(c * a + (grain - 0.002) * step(0.004, a), a) * qt_Opacity;
}
