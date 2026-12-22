#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; mat4 low; mat4 high; float qt_Opacity; float time; float beat; float far; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
layout(binding = 1) uniform sampler2D cover;
layout(binding = 2) uniform sampler2D one_;    // eight towers
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float one(int n) { n = clamp(n, 0, 31); return n < 16 ? low[n / 4][n % 4] : high[(n - 16) / 4][n % 4]; }
// The loudness at x: 0 is the lowest bass, 1 the highest air.
float band(float x) { float n = clamp(x, 0., 1.) * 31.; int i = int(n); return mix(one(i), one(i + 1), fract(n)); }
// A night city that grows with the bands, the cover for a moon, all of it once more in the water. The towers are rendered (scenes/towers.py) with
// every light apart: red the sky, green the windows (the brighter, the sooner they wake), blue the moon behind.
vec3 night(vec2 p, float soft) {
  float high_ = smoothstep(-0.1, 1.3, p.y); vec3 o = mix(b.rgb * 0.20 + a.rgb * 0.20 + c.rgb * 0.2, c.rgb * 0.22 + b.rgb * 0.015, high_);
  vec2 m = p - vec2(0., 0.50) + lean * vec2(-0.05, 0.03); float R = 0.40 + beat * 0.012, d = length(m);
  float cloud = noise(vec2(p.x * 1.6 + time * 0.012, p.y * 5.)) * 0.6 + noise(vec2(p.x * 3.7 - time * 0.017, p.y * 11.)) * 0.4;
  vec2 sky = p * 26., id = floor(sky); float star = hash(id); if (star > 0.93) o += vec3(0.75) * smoothstep(0.09, 0., length(fract(sky) - 0.5 - (vec2(hash(id + 2.), hash(id + 5.)) - 0.5) * 0.6)) * smoothstep(0.2, 0.9, p.y) * (0.6 + 0.4 * sin(time * 1.6 + star * 90.));
  o += a.rgb * exp(-max(d - R, 0.) * 2.9) * (0.24 + beat * 0.32) * (0.25 + 1.45 * smoothstep(0.25, 0.85, cloud)); o += mix(a.rgb, vec3(1.), 0.3) * exp(-max(d - R, 0.) * 22.) * 0.16;
  float px = 2. / box.y + soft * 0.01; vec2 u = m / R; float ball = sqrt(max(0., 1. - dot(u, u))); vec3 moon = texture(cover, vec2(u.x, -u.y) * (0.5 - 0.03 * ball) + 0.5).rgb * (0.70 + 0.42 * ball) + mix(a.rgb, vec3(1.), 0.4) * smoothstep(0.90, 1., length(u)) * 0.45;
  o = mix(o, moon * 1.12, smoothstep(R + px, R - px, d) * (1. - 0.55 * smoothstep(0.45, 0.80, cloud) * smoothstep(0.35, -0.8, u.y)));
  for (int n = 0; n < 3; n++) {
    float k = float(n), size = mix(0.165, 0.340, k / 2.), x = p.x + lean.x * (0.05 + 0.08 * k) + k * 0.117 + 0.5 * size * step(1.5, k), i = floor(x / size), s = x / size - i, seed = hash(vec2(i, k * 5. + 3.));
    float at = (i + 0.5) * size, away = clamp(abs(at) / 1.8, 0., 1.), v = band(away * 0.94 + 0.03 * k); bool flip = at > 0.;
    // In the middle they stay low, so the moon is seen over them.
    float tall = (0.15 + 0.17 * seed + mix(0.26, 0.62, k / 2.) * away * away) * (1.05 - 0.10 * k) + pow(v, 1.4) * mix(0.40, 0.26, k / 2.) * (0.45 + 0.6 * seed) * (0.45 + 0.75 * away);
    float name = floor(hash(vec2(i + 9., k + 1.)) * 7.99), down = (tall - p.y) / (size * 4.); if (down < 0. || down > 1.) continue;
    float lod = max(0., log2(2560. / 8. / (size * box.y * 0.5))) + soft; vec4 t = textureLod(one_, vec2((name + clamp(flip ? 1. - s : s, 0.004, 0.996)) / 8., down), lod); if (t.a < 0.004) continue;
    vec3 c3 = t.rgb / t.a, tone = mix(mix(a.rgb, b.rgb, fract(seed * 3.7)), vec3(1., 0.80, 0.56), 0.66), haze = (b.rgb * 0.20 + a.rgb * 0.22 + c.rgb * 0.2) * mix(0.40, 0.03, k / 2.);
    float wake = smoothstep(0.78 - v * 0.62, 0.98 - v * 0.62, c3.g), foot = smoothstep(0.55, 0., p.y);
    vec3 body = c3.r * c3.r * (c.rgb * 0.30 + b.rgb * 0.06 + 0.012) + c3.b * c3.b * a.rgb * (0.40 + beat * 0.55) * mix(1., 0.6, k / 2.) + tone * (wake * (0.75 + v * 1.25) * (0.55 + 0.45 * c3.g) + c3.g * 0.05);
    o = mix(o, body + haze * (0.35 + 0.65 * foot), t.a);
  }
  // Lamps along the bank.
  float lx = p.x + lean.x * 0.21, li = floor(lx / 0.085); vec2 l = vec2((fract(lx / 0.085) - 0.5) * 0.085, p.y - 0.022); float far_ = length(l * vec2(1., soft > 0. ? 0.35 : 1.));
  o += mix(vec3(1., 0.78, 0.50), a.rgb, 0.22) * (smoothstep(0.0055 + soft * 0.0012, 0.002, far_) * 1.5 + exp(-far_ * 62.) * 0.20) * (0.55 + 0.75 * band(clamp(abs(li * 0.085) / 1.8, 0., 1.)));
  return o + a.rgb * exp(-max(p.y, 0.) * 7.) * (0.04 + beat * 0.05);
}
void main() {
  vec2 p = (qt_TexCoord0 * 2. - 1.) * vec2(box.x / box.y, -1.) + vec2(0., lean.y * 0.05); float ground = -0.34; vec3 o;
  if (p.y >= ground) o = night(vec2(p.x, p.y - ground), 0.);
  else {
    // The water: long swells and a ripple, that break the lights into strokes.
    float down = ground - p.y, z = 0.22 / (down + 0.02);
    float swell = noise(vec2(p.x * z * 1.3 + time * 0.10, z * 9. - time * 0.75)) - 0.5, ripple = noise(vec2(p.x * z * 5. - time * 0.2, z * 34. - time * 1.9)) - 0.5, wave = swell * 0.75 + ripple * 0.45;
    vec2 q = vec2(p.x + wave * down * 0.16, down * 1.15 + wave * min(down, 0.30) * 1.10);
    o = night(vec2(q.x, abs(q.y)), 1.2 + down * 2.6) * mix(0.72, 0.30, smoothstep(0., 0.62, down)) * (1. + ripple * 0.5);
    o = mix(o, c.rgb * 0.07, smoothstep(0.05, 0.75, down) * 0.35); o += a.rgb * smoothstep(0.24, 0.50, wave) * exp(-abs(p.x) * 1.5) * (0.10 + beat * 0.25) * smoothstep(0., 0.12, down);
  }
  o *= 1. - 0.6 * exp(-abs(p.y - ground) * 190.);      // the bank
  o = 1. - exp(-o * 1.45); o += (hash(gl_FragCoord.xy + fract(time)) - 0.5) / 170.; fragColor = vec4(o, 1.) * qt_Opacity;
}
