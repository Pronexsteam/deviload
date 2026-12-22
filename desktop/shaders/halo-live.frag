#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// The cover shines on the air round it: a soft light, stronger where its slow currents gather, with a thin lit edge.
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), out_ = max(r - hole, 0.); vec2 way = p / max(r, 0.001);
  float one = noise(way * 1.3 + vec2(time * 0.10, 3.)), two = noise(way * 1.7 + vec2(7., time * -0.08)), wide = 0.75 + 0.9 * one + beat * 0.45;
  float near = exp(-out_ * 15. / wide) * 0.50, air = exp(-out_ * 4.6 / wide) * 0.26, v = (near + air) * (0.55 + 0.75 * two + beat * 0.5);
  vec3 c = mix(accent.rgb, b.rgb, smoothstep(0.35, 0.75, one) * 0.55) * v + mix(accent.rgb, vec3(1.), 0.6) * exp(-out_ * 120.) * 0.40;
  float cut = smoothstep(hole - 0.008, hole + 0.002, r) * smoothstep(1., 0.72, r); c *= cut; c += (hash(gl_FragCoord.xy) - 0.5) / 200. * cut; fragColor = vec4(c, max(c.r, max(c.g, c.b)) * 0.45) * qt_Opacity;
}
