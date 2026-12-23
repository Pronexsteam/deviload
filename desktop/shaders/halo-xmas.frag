#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
// The light of a warm window in a snowy night: it falls from the song and is lost in the cold air. The snow in it is lit by sky-xmas.
void main() {
  vec2 p = (qt_TexCoord0 * 2. - 1.) / hole; float r = max(length(p), 1.), l = log2(r), low = 0.5 + 0.5 * p.y / r, calm = 1. + 0.05 * sin(time * 0.9) * sin(time * 0.37);
  vec3 c = mix(accent.rgb * accent.rgb, vec3(1., 0.80, 0.55), 0.55 * exp2(-6. * l)) * (0.55 * exp2(-9. * l) + 0.045 * exp2(-2.8 * l)) * (0.80 + 0.20 * low) * calm * (0.85 + beat * 0.7);
  c = pow(0.85 * (1. - exp(-c * 1.2)), vec3(1. / 2.2)) * smoothstep(1. / hole, 1. / hole * 0.5, r); c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.;
  float cut = smoothstep(0.985, 0.995, length(p)); fragColor = vec4(c, max(c.r, max(c.g, c.b)) * 0.6) * cut * qt_Opacity;
}
