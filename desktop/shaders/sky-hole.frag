#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; vec2 sun; float eye; };
layout(binding = 1) uniform sampler2D shape;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
vec2 cover(vec2 uv, float wide) { float s = box.x / box.y / wide; vec2 k = s > 1. ? vec2(1., 1. / s) : vec2(s, 1.); return (uv - 0.5) * k * 0.96 + 0.5; }
// The Milky Way behind a black hole. Near the hole every ray is turned aside, so the stars run round it in arcs.
void main() {
  vec2 px = qt_TexCoord0 * box, v = px - (sun - lean * vec2(17., 11.)); float r = max(length(v), 1.), ring = eye * 1.75;
  vec2 at = cover((px - v * min(ring * ring / (r * r), 40.) * smoothstep(eye * 9., eye * 1.5, r)) / box, 1.7778) + lean * 0.012 + vec2(time * 0.00012, 0.);
  at = 1. - abs(mod(at, 2.) - 1.); vec3 s = textureGrad(shape, at, dFdx(qt_TexCoord0) * 0.9, dFdy(qt_TexCoord0) * 0.9).rgb;
  vec3 o = vec3(0.006, 0.006, 0.010) + s * s * mix(vec3(1.), a.rgb * 1.15, 0.22) * 1.55 * smoothstep(eye * 0.9, eye * 1.35, r);
  o += a.rgb * 0.035 * exp(-r / (eye * 2.6)) * (1. + beat);
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
