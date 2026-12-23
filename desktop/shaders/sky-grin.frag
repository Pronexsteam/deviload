#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
// Flat charcoal; the cover's two colours come down from the top like daylight from a high window and are gone before the middle.
void main() {
  float down = qt_TexCoord0.y + 0.10 * (qt_TexCoord0.x - 0.5); vec3 low = pow(b.rgb, vec3(2.5)), near = mix(pow(a.rgb, vec3(2.5)), low, 0.65 * smoothstep(0.95, 0.15, qt_TexCoord0.x));
  vec3 o = vec3(0.0052) + near * (0.27 + beat * 0.07) * exp(-down * down * 11.) + low * 0.10 * exp(-(1. - down) * (1. - down) * 7.);
  o = pow(o, vec3(1. / 2.2)); o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
