#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 a; float swing; };
layout(binding = 1) uniform sampler2D shape;
// The corona as an eclipse shows it: near white, a thousand times weaker one radius out, drawn into a few long streamers. The
// picture holds only its folds (scenes/corona.py), squared here; the fall of the light is reckoned, so it has no steps in it.
mat2 turn(float a) { float s = sin(a), c = cos(a); return mat2(c, -s, s, c); }
void main() {
  vec2 p = (qt_TexCoord0 * 2. - 1.) / hole; float r = max(length(p), 1.);
  vec2 q = turn(swing) * p / (1. + beat * 0.10 * (1. - 1. / r)) / 6.;
  float far = texture(shape, turn(0.030 * sin(time * 0.11)) * q + 0.5).r, near = texture(shape, turn(0.026 * sin(time * 0.083 + 2.)) * q + 0.5).g, both = texture(shape, turn(0.4 * sin(time * 0.031)) * q + 0.5).b;
  float folds = (far * far + near * near) * 2. * (0.72 + 0.56 * both), l = log2(r);
  float fall = 2.565 * exp2(-17. * l) + 1.425 * exp2(-7. * l) + 0.0532 * exp2(-2.5 * l);
  float v = 0.78 * (1. - exp(-fall * folds * (0.173 + 0.205 * beat)));       // it never reaches white: there is tone in the brightest place
  vec3 c = v * vec3(1., 0.965, 0.93) * mix(vec3(1.), a.rgb * a.rgb * 3.4, smoothstep(0.05, 1.0, l) * 0.80);
  // A streamer thins out over most of its way and has no end that could be pointed at.
  float way = clamp((r * hole - 0.36) / 0.64, 0., 1.); way = 1. - way * way; c = pow(c, vec3(1. / 2.2)) * way * way;
  c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.;
  float cut = smoothstep(0.985, 0.995, length(p)); fragColor = vec4(c, max(c.r, max(c.g, c.b)) * 0.85) * cut * qt_Opacity;
}
