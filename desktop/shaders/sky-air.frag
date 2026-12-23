#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec2 sun; float eye; float open; vec4 steps; };
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float soft(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6. - 15.) + 10.); return mix(mix(hash(i), hash(i + vec2(1., 0.)), f.x), mix(hash(i + vec2(0., 1.)), hash(i + vec2(1., 1.)), f.x), f.y); }
// Air with the song's light in it. It hangs behind the song like mist over a horizon: wide, level, without an edge anywhere, and
// it is gone before the cards below and the line above. "e" is half the song's side.
vec3 air(vec2 p, float e) {
  vec3 near = pow(a.rgb, vec3(2.2)), far = pow(b.rgb, vec3(2.2)); p = p / e + lean * 0.10; float x = p.x, t = time * 0.07, inside = 1. - smoothstep(0.25, 1.48, abs(p.y));
  if (inside <= 0.) return vec3(0.0012);
  // Two layers of it, long and level, drift one through the other; the beat runs through them from the song outward.
  float one = soft(vec2(x * 0.30 - t, p.y * 1.05 + t * 0.30)), two = soft(vec2(x * 0.52 + t * 0.8 + 9., p.y * 1.90 - t * 0.22 + 4.)), thick = one * 0.62 + two * 0.38;
  float y = p.y + (one - 0.5) * 0.35, wide = 0.50 * (0.80 + 0.45 * two), body = exp(-y * y / (2. * wide * wide)), away = abs(x), k = away * 0.75;
  float pulse = k < 1. ? mix(beat, steps.x, k) : k < 2. ? mix(steps.x, steps.y, k - 1.) : k < 3. ? mix(steps.y, steps.z, k - 2.) : mix(steps.z, steps.w, min(k - 3., 1.));
  vec3 dye = mix(near, far, smoothstep(1.3, 5.6, away + (one - 0.5) * 2.4));
  float light = body * (0.35 + 1.30 * thick * thick * 1.6) * (0.11 + 0.89 * exp(-away * 0.42)) * (0.80 + 0.75 * pulse);
  // Close to the song the air is so full of light that it pales.
  float core = exp(-away * away * 0.16 - y * y * 1.6);
  return inside * (dye * light * 0.95 + mix(dye, vec3(dot(dye, vec3(0.33)) * 1.15), 0.25) * core * 0.60 * (0.7 + 0.6 * thick) * (0.80 + 0.75 * pulse)) + 0.0012;
}
void main() {
  vec2 p = qt_TexCoord0 * box; vec3 o = vec3(0.);
  if (open > 0.001) o = air(p - sun, eye);
  // Behind a page of words its middle is above the window: the light comes in along the top and is gone before the text begins.
  if (open < 0.999) o = mix(air(p - box * vec2(0.80, -0.02), box.y * 0.22) * 0.50, o, open);
  o = pow(o, vec3(1. / 2.2)); o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
