#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
layout(binding = 1) uniform sampler2D shape;
// The cover itself is the lamp: every side of it throws its own colour on the air round it. No ring is drawn, the light only falls.
void main() {
  vec2 p = (qt_TexCoord0 * 2. - 1.) / hole; float r = max(length(p), 1.), l = log2(r), t = time * 0.12; vec2 way = p / r;
  vec4 near = texture(shape, way * 0.40 + 0.5), wide = textureLod(shape, way * 0.24 + 0.5, 1.); vec3 c = mix(mix(accent.rgb, b.rgb, 0.5 + 0.5 * way.x), mix(near.rgb, wide.rgb, smoothstep(0., 0.7, l)), near.a);
  // A dark side shines too, weaker: half of the way to one strength for all.
  c *= c; c *= mix(1., 0.50 / max(max(c.r, max(c.g, c.b)), 0.03), 0.55);
  c *= (0.60 * exp2(-9. * l) + 0.15 * exp2(-2.6 * l)) * (0.75 + 0.25 * sin(atan(way.y, way.x) * 2. + t) * sin(t * 1.7) + 0.7 * beat);
  c = pow(0.8 * (1. - exp(-c * 1.25)), vec3(1. / 2.2)) * smoothstep(1. / hole, 1. / hole * 0.55, r); c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.;
  float cut = smoothstep(0.985, 0.995, length(p)); fragColor = vec4(c, max(c.r, max(c.g, c.b)) * 0.7) * cut * qt_Opacity;
}
