#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
// A drop of air under water: a thin edge where the light bends, brighter toward the surface, and the light it gives to the water.
void main() {
  vec2 p = (qt_TexCoord0 * 2. - 1.) / hole; float r = max(length(p), 1.), w = fwidth(p.x), t = atan(p.y, p.x), up = 0.5 - 0.5 * p.y / r, l = log2(r);
  float skin = 1.055 + beat * 0.025 + 0.004 * sin(t * 2. + time * 0.7), x = clamp((r - 1.) / (skin - 1.), 0., 1.), in_ = smoothstep(skin + w, skin - w, r);
  vec3 water = accent.rgb * accent.rgb, c = water * (0.26 * exp2(-9. * l) + 0.030 * exp2(-3. * l)) * (0.35 + 0.65 * up) * (1. + beat * 0.9);
  c += mix(water, vec3(0.75, 1., 1.), 0.45) * in_ * x * x * x * x * (0.06 + 0.60 * up * up);
  c = pow(0.85 * (1. - exp(-c * 1.2)), vec3(1. / 2.2)) * smoothstep(1. / hole, 1. / hole * 0.5, r); c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.;
  float cut = smoothstep(0.985, 0.995, length(p)); fragColor = vec4(c, max(c.r, max(c.g, c.b)) * 0.7) * cut * qt_Opacity;
}
