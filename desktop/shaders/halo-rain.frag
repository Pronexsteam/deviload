#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
// The song behind wet glass: its edge catches a street lamp from one side, and the lamp's light hangs in the mist round it.
void main() {
  vec2 p = (qt_TexCoord0 * 2. - 1.) / hole; float r = max(length(p), 1.), w = fwidth(p.x), l = log2(r), side = 0.5 + 0.5 * dot(p / r, normalize(vec2(-0.55, -0.83)));
  vec3 lamp = vec3(1., 0.62, 0.34), wet = accent.rgb * accent.rgb, c = mix(wet, lamp, side * side) * (0.40 * exp2(-9. * l) + 0.035 * exp2(-3. * l)) * (0.25 + 0.75 * side) * (1. + beat * 0.8);
  // The edge itself: one thread of light, as wide as a dot and a half.
  float edge = exp(-pow((r - 1. - 1.2 * w) / (0.9 * w), 2.)); c += mix(wet * 0.35, lamp * 1.1 + 0.15, side * side * side) * edge * (0.10 + 0.55 * side * side);
  c = pow(0.85 * (1. - exp(-c * 1.2)), vec3(1. / 2.2)) * smoothstep(1. / hole, 1. / hole * 0.5, r); c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.;
  float cut = smoothstep(0.985, 0.995, length(p)); fragColor = vec4(c, max(c.r, max(c.g, c.b)) * 0.7) * cut * qt_Opacity;
}
