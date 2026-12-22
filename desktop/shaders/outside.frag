#version 440
// Waves of the bass that roll over the whole desktop from the sun, and the light it throws along the screen's floor.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float beat; float flash; float pad; vec4 ages; vec4 powers; vec4 accent; vec4 high; vec2 box; vec2 sun; };
void main() {
  vec2 p = qt_TexCoord0 * box, d = (p - sun) / box.y;
  float r = length(d);
  vec3 c = vec3(0.);
  for (int n = 0; n < 4; n++) {
    float age = ages[n]; if (age < 0.) continue;
    float front = 0.24 + age * 1.15, w = 0.012 + age * 0.05;
    float ring = exp(-pow((r - front) / w, 2.)) + 0.35 * exp(-max(0., front - r) / (0.05 + age * 0.12)) * step(r, front);
    c += mix(high.rgb, accent.rgb, min(1., age * 1.6)) * ring * powers[n] * exp(-age * 2.6) * 0.55;
  }
  c += accent.rgb * pow(qt_TexCoord0.y, 9.) * (0.10 + beat * 0.5) * exp(-abs(d.x) * 1.1);
  // The moon stays black: the light is behind it.
  c += high.rgb * flash * (0.05 + 0.6 * exp(-max(0., r - 0.25) * 4.5)) * smoothstep(0.235, 0.262, r);
  float a = clamp(max(c.r, max(c.g, c.b)), 0., 1.);
  fragColor = vec4(c, a * 0.35) * qt_Opacity;
}
