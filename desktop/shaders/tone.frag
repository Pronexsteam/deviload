#version 440
// The equaliser as a hill: what is playing glows behind the line the listener bends.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; mat4 low; mat4 high; float qt_Opacity; float on; vec2 box; vec4 lows; vec2 highs; vec4 deep; vec4 red; vec4 rest; vec4 ink; };
const float first = 30., last = 18000.;
float one(int n) { n = clamp(n, 0, 31); return n < 16 ? low[n / 4][n % 4] : high[(n - 16) / 4][n % 4]; }
// The real curve of the six filters (dsp.h), in decibels.
float bend(float f, float f0, float db) { float u = f / f0, A = pow(10., db / 40.), v = 1. - u * u, up = u * A / 0.7, dn = u / (A * 0.7); return 4.342945 * log((v * v + up * up) / (v * v + dn * dn)); }
float curve(float x) { float f = first * pow(last / first, x); return bend(f, 60., lows.x) + bend(f, 170., lows.y) + bend(f, 350., lows.z) + bend(f, 1000., lows.w) + bend(f, 3500., highs.x) + bend(f, 10000., highs.y); }
void main() {
  vec2 uv = qt_TexCoord0, px = uv * box;
  float middle = box.y * 0.5, size = box.y * 0.5 - 14., y = middle - curve(uv.x) / 15. * size, step_ = 1.5 / box.x;
  float slope = (curve(uv.x + step_) - curve(uv.x - step_)) / 15. * size / 3., far = abs(px.y - y) / sqrt(1. + slope * slope);
  vec4 o = vec4(0.);
  // Lines of nothing, of six and of twelve decibels.
  for (int n = -2; n <= 2; n++) o += rest * (n == 0 ? 0.9 : 0.32) * (1. - smoothstep(0.4, 1.1, abs(px.y - middle + float(n) * 6. / 15. * size))) * (n == 0 ? 1. : step(0.5, fract(px.x / 6.)));
  // The bands stand on the ground and are cut by the line of the hill.
  float f = first * pow(last / first, uv.x), at = log(f / 40.) / log(230.) * 32., cell = fract(at), bar = at > 0. && at < 32. ? one(int(at)) : 0.;
  float tall = bar * box.y * 0.62, up = box.y - px.y, thin = smoothstep(0.08, 0.16, cell) * smoothstep(0.92, 0.84, cell);
  o += mix(deep, red, up / box.y) * thin * (1. - smoothstep(tall - 1., tall + 0.5, up)) * step(1., tall) * 0.42;
  float under = smoothstep(0., 1., (px.y - y) / 1.5);
  o += red * under * on * 0.16 * (1. - clamp((px.y - y) / (box.y - y + 1.), 0., 1.));
  vec4 line = mix(ink * 0.5, mix(deep, red, 0.35 + 0.65 * uv.x), on);
  float body = 1. - smoothstep(1.1, 2.1, far);
  o = line * body + o * (1. - body);
  o += vec4(red.rgb, 0.) * exp(-far * 0.22) * 0.35 * on;
  fragColor = o * smoothstep(0., 10., px.x) * smoothstep(0., 10., box.x - px.x) * qt_Opacity;
}
