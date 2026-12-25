#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; vec2 box; float force; float time; float hit; float inside; };
layout(binding = 1) uniform sampler2D src;
float rnd(vec2 p) { p = fract(p * vec2(0.1031, 0.1130)); p += dot(p, p.yx + 33.33); return fract((p.x + p.y) * p.x * 43.17 + p.y * 17.31); }
float soft(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(rnd(i), rnd(i + vec2(1., 0.)), f.x), mix(rnd(i + vec2(0., 1.)), rnd(i + 1.), f.x), f.y); }
float cloud(vec2 p) { return soft(p) * 0.5 + soft(p * 2.03 + 7.) * 0.27 + soft(p * 4.1 + 3.) * 0.15 + soft(p * 8.3) * 0.08; }
vec3 at(vec2 uv) { uv = 1. - abs(1. - mod(uv, 2.)); return textureLod(src, uv, 0.).rgb; }     // past the edge as in a mirror
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
vec3 hue(float h) { return clamp(abs(mod(h * 6. + vec3(0., 4., 2.), 6.) - 3.) - 1., 0., 1.); }
mat2 turned(float a) { float s = sin(a), c = cos(a); return mat2(c, s, -s, c); }
// The third part of the effects: old screens, drawings and the holiday.
vec2 fit;
float edge(vec2 uv, float d) { vec2 e = d / box; float a = luma(at(uv + vec2(-e.x, -e.y))), b = luma(at(uv + vec2(0., -e.y))), c = luma(at(uv + vec2(e.x, -e.y))), l = luma(at(uv + vec2(-e.x, 0.))), r = luma(at(uv + vec2(e.x, 0.))), g = luma(at(uv + vec2(-e.x, e.y))), h = luma(at(uv + vec2(0., e.y))), i = luma(at(uv + e)); return length(vec2(c + 2. * r + i - a - 2. * l - g, g + 2. * h + i - a - 2. * b - c)); }
float heart(vec2 p) { p.y = -p.y; p.x = abs(p.x); p.y -= sqrt(p.x) * 0.62; return length(p); }
void main() {
  vec2 uv = qt_TexCoord0; float low = min(box.x, box.y); fit = low / box; vec2 q = (uv - 0.5) / fit; vec2 half_ = 0.5 / fit;
  float s = force * hit, unit = low / 1080., on = min(1., s * 2.);
  vec3 c = at(uv); float y = luma(c);
#if KIND == 33
  {                                                                      // three bars of colour go over the picture
    vec3 o = c; for (int n = 0; n < 3; n++) { float n_ = float(n), pos = fract(time * 0.42 + n_ * 0.11) * 1.5 - 0.25, d = uv.y - pos, b = smoothstep(0.13, 0., abs(d)); vec3 tone = n == 0 ? vec3(1., 0.1, 0.15) : n == 1 ? vec3(0.1, 1., 0.35) : vec3(0.15, 0.35, 1.); vec3 w = at(uv + vec2((n_ - 1.) * 0.075 * s * b + 0.012 * s * b * sin(uv.y * 160.), 0.)); o = mix(o, mix(o, w, tone), b); o += tone * (exp(-abs(d) * 220.) * 0.8 + b * 0.1) * s; } c = o;
  }
#elif KIND == 34
  {                                                                 // a tube of glass
    vec2 w = q * (1. + 0.16 * s * dot(q, q)); vec2 u = 0.5 + w * fit; vec3 near = (at(u + vec2(0.004, 0.)) + at(u - vec2(0.004, 0.)) + at(u + vec2(0., 0.006)) + at(u - vec2(0., 0.006))) / 4.; c = vec3(at(u + vec2(0.002 * s, 0.)).r, at(u).g, at(u - vec2(0.002 * s, 0.)).b); c = c * 1.12 + near * near * 0.55 * on;
    float rows = 240., line = 0.5 + 0.5 * cos(u.y * rows * 6.2832), y_ = luma(c); c *= mix(1., mix(0.5, 1.22, pow(line, mix(1.4, 0.6, clamp(y_, 0., 1.)))), on); float m = mod(floor(u.x * box.x / max(1., 1.6 * unit)), 3.); c *= mix(vec3(1.), m < 0.5 ? vec3(1.22, 0.92, 0.92) : m < 1.5 ? vec3(0.92, 1.22, 0.92) : vec3(0.92, 0.92, 1.22), on * 0.8);
    c += 0.05 * s * smoothstep(0.2, 0., abs(fract(u.y - time * 0.22) - 0.5)); vec2 a = abs(w) - half_ + 0.05; float d = length(max(a, 0.)) + min(max(a.x, a.y), 0.) - 0.05; c *= mix(1., smoothstep(0.004, -0.006, d) * (1.05 - 0.4 * dot(q, q)), on); c += vec3(0.7, 0.8, 1.) * 0.07 * on * smoothstep(0.5, 0., length(q - vec2(-0.35, -0.38))) * step(d, 0.);
  }
#elif KIND == 35
  {                                                                 // printed in dots, drawn with ink
    float size = mix(6., 17., force) * unit; vec3 sum = vec3(0.); for (int n = 0; n < 12; n++) { float f = sqrt((float(n) + 0.5) / 12.) * 0.009, a = float(n) * 2.39996; sum += at(uv + vec2(cos(a), sin(a)) * f * fit); } sum /= 12.;
    float y_ = luma(sum), step_ = floor(y_ * 5. + 0.5) / 5.; vec3 tone = (sum - y_) * 1.9, flat_ = clamp(mix(y_, step_, 0.75) * 1.18 + 0.07 + tone, 0., 1.);
    vec2 g = turned(0.785) * (uv * box) / size; float d = length(fract(g) - 0.5), r = 0.62 * sqrt(clamp(1. - y_ * 1.25, 0., 1.)); vec3 o = mix(flat_, flat_ * vec3(0.5, 0.45, 0.62), smoothstep(r + 0.09, r - 0.09, d) * 0.85); o *= 1. - 0.92 * smoothstep(0.28, 0.62, edge(uv, 2.2 * unit)); c = mix(c, o, hit);
  }
#elif KIND == 36
  {                                                                 // a pencil on paper
    float t = floor(time * 7.); vec2 w = uv + (vec2(soft(uv * 38. + t), soft(uv.yx * 41. - t)) - 0.5) * 0.0045 * fit; float line = smoothstep(0.1, 0.62, edge(w, 1.7 * unit)), paper = 0.93 + 0.07 * soft(uv * box / unit / 3.); vec2 g = uv * box / unit; float dark = 1. - luma(at(w)), h = smoothstep(0.35, 0.05, abs(fract((g.x + g.y) / 9. + soft(g / 170.) * 2.2) - 0.5)) * smoothstep(0.45, 0.8, dark) + smoothstep(0.35, 0.05, abs(fract((g.x - g.y) / 9. + soft(g / 150.) * 2.2) - 0.5)) * smoothstep(0.7, 0.95, dark); c = mix(c, vec3(paper) * vec3(1., 0.985, 0.95) * (1. - line * 0.88) * (1. - 0.42 * min(1., h)), min(1., s * 1.7));
  }
#elif KIND == 37
  { float k = y + (soft(uv * box / unit / 2.) - 0.5) * 0.04; vec3 o = k < 0.17 ? vec3(0.07, 0.06, 0.13) : k < 0.36 ? vec3(0.53, 0.07, 0.17) : k < 0.58 ? vec3(0.93, 0.24, 0.2) : k < 0.79 ? vec3(0.98, 0.66, 0.36) : vec3(1., 0.94, 0.82); c = mix(c, o, min(1., s * 1.8)); }
#elif KIND == 38
  { float g = rnd(floor(uv * box / unit / 2.) + floor(time * 24.) * 3.7) - 0.5, k = pow(y, 0.62) * 1.25 + g * 0.24; vec3 o = vec3(0.12, 1., 0.3) * k * (0.9 + 0.1 * cos(uv.y * box.y / unit * 1.6)); o *= smoothstep(1.02 * length(half_), 0.42 * length(half_), length(q)); c = mix(c, o, on); }
#elif KIND == 39
  { float k = clamp(y * 1.12, 0., 1.); vec3 o = k < 0.25 ? mix(vec3(0.02, 0., 0.16), vec3(0.32, 0., 0.62), k * 4.) : k < 0.5 ? mix(vec3(0.32, 0., 0.62), vec3(0.93, 0.13, 0.32), k * 4. - 1.) : k < 0.75 ? mix(vec3(0.93, 0.13, 0.32), vec3(1., 0.7, 0.05), k * 4. - 2.) : mix(vec3(1., 0.7, 0.05), vec3(1., 1., 0.9), k * 4. - 3.); c = mix(c, o, on); }
#elif KIND == 40
  { float red = smoothstep(0.08, 0.3, c.r - max(c.g, c.b)); c = mix(c, mix(vec3(y) * 0.95, c * vec3(1.15, 0.9, 0.9), red), on); }
#elif KIND == 41
  {                                                                 // falling signs
    float size = mix(13., 26., force) * unit; vec2 g = uv * box / vec2(size * 0.72, size), i = floor(g), f = fract(g); float k = luma(at((i + 0.5) * vec2(size * 0.72, size) / box)), speed = mix(5., 15., rnd(vec2(i.x, 3.))), tail = fract((i.y - time * speed) / 26. + rnd(vec2(i.x, 1.))), head = pow(tail, 3.); vec2 d = floor(f * vec2(5., 7.)); float sign_ = step(0.48, rnd(d + i * 7.1 + floor(time * mix(2., 9., rnd(i))) * 13.)) * step(0.5, d.x) * step(0.5, d.y);
    c = mix(c, vec3(0.1, 1., 0.36) * sign_ * (pow(k, 0.7) * 1.9 + 0.05) * (0.4 + 0.9 * head) + vec3(0.75, 1., 0.8) * sign_ * smoothstep(0.965, 1., tail) + vec3(0.0, 0.05, 0.02), hit);
  }
#elif KIND == 42
  {                                                                 // snow in six depths
    float sum = 0.; for (int n = 0; n < 6; n++) { float n_ = float(n), k = mix(15., 3.2, n_ / 5.); vec2 g = q * k + vec2(sin(time * 0.5 + n_) * 0.5 + time * 0.12 * n_, -time * (0.75 + 0.28 * n_)); g.x += 0.35 * sin(g.y * 0.8 + n_ * 3.); vec2 i = floor(g), m = vec2(rnd(i + n_ * 31.), rnd(i.yx + n_ * 17.)) * 0.6 + 0.2; float r = 0.05 + 0.09 * rnd(i + 5.); sum += smoothstep(r * (1.5 + n_ * 0.16), r * 0.25, length(fract(g) - m)) * step(1. - 0.25 - 0.65 * force, rnd(i + n_ * 3.3)) * mix(0.55, 0.9, rnd(i)); }
    c = mix(c, c * vec3(0.93, 0.97, 1.05) + 0.03, s); c = 1. - (1. - c) * (1. - min(1., sum) * hit * 0.95);
  }
#elif KIND == 43
  {                                                                 // sparks from a fire
    vec3 sum = vec3(0.); for (int n = 0; n < 5; n++) { float n_ = float(n), k = mix(11., 4., n_ / 4.); vec2 g = q * k + vec2(0., time * (1.4 + 0.5 * n_)); g.x += 0.5 * sin(g.y * 0.9 + n_ * 2. + time * 0.6); vec2 i = floor(g), m = vec2(rnd(i + n_ * 13.), rnd(i.yx + n_ * 29.)) * 0.6 + 0.2, d = fract(g) - m; d.y *= 0.55; float r = 0.02 + 0.03 * rnd(i + 2.), live = step(1. - 0.2 - 0.55 * force, rnd(i + n_ * 7.7)) * (0.45 + 0.55 * sin(time * mix(5., 13., rnd(i)) + n_)); sum += (vec3(1., 0.88, 0.6) * smoothstep(r, r * 0.3, length(d)) + vec3(1., 0.42, 0.08) * exp(-length(d) * 15.) * 0.55) * max(0., live); }
    c = c * (1. - 0.16 * s) + sum * hit * (0.6 + 0.5 * smoothstep(-0.6, 0.5, q.y));
  }
#elif KIND == 44
  {                                                                 // paper falls from above
    for (int n = 0; n < 6; n++) { float n_ = float(n), k = mix(13., 5., n_ / 5.); vec2 g = q * k + vec2(0.4 * sin(time * 0.8 + n_), -time * (1.7 + 0.45 * n_)); vec2 i = floor(g), m = vec2(rnd(i + n_ * 11.), rnd(i.yx + n_ * 23.)) * 0.5 + 0.25, d = turned(time * mix(-3., 3., rnd(i + 4.)) + rnd(i) * 6.) * (fract(g) - m); d.y /= 0.12 + 0.88 * abs(cos(time * mix(3., 8., rnd(i + 6.)) + rnd(i + 1.) * 6.)); float in_ = step(abs(d.x), 0.14) * step(abs(d.y), 0.085) * step(1. - 0.2 - 0.55 * force, rnd(i + n_ * 5.1)); c = mix(c, (0.25 + 0.85 * hue(rnd(i + 8.))) * (0.75 + 0.35 * cos(time * 5. + rnd(i) * 6.)), in_ * hit); }
  }
#elif KIND == 45
  {                                                                 // fireworks
    c *= 1. - 0.3 * s; for (int n = 0; n < 5; n++) { float n_ = float(n), t = time * 0.6 + n_ * 0.37 + 0.12, turn = floor(t), l = fract(t); vec2 m = vec2(rnd(vec2(turn, n_)) * 1.5 - 0.75, -0.34 + 0.38 * rnd(vec2(n_, turn + 5.))) * vec2(half_.x * 1.1, 1.); vec3 tone = 0.2 + 0.9 * hue(rnd(vec2(turn + 2., n_))); float open = 1. - pow(1. - min(1., l * 1.3), 4.), big = mix(0.26, 0.55, force) * mix(0.7, 1.15, rnd(vec2(n_, turn)));
      if (length(q - m) < big * 1.5) { for (int k = 0; k < 56; k++) { float k_ = float(k), a = k_ * 2.39996, far = sqrt((k_ + 0.5) / 56.) * mix(0.85, 1.1, rnd(vec2(k_, turn))); vec2 e = vec2(cos(a), sin(a)), head = e * far * open * big + vec2(0., l * l * 0.16), tail = e * far * max(0., open - 0.16 * (1. - l)) * big + vec2(0., l * l * 0.12); vec2 p = q - m - tail, h = head - tail; float z = clamp(dot(p, h) / max(dot(h, h), 0.000001), 0., 1.), x = length(p - h * z); c += (tone * exp(-x * 210.) * 1.1 + exp(-x * 700.) * 0.7) * z * pow(1. - l, 1.3) * (0.6 + 0.4 * sin(time * 24. + k_ * 5.)) * hit; }
        c += tone * exp(-length(q - m) * 5.5) * smoothstep(big * 1.5, big * 0.6, length(q - m)) * 0.4 * (1. - l) * (1. - l) * hit; } }
  }
#elif KIND == 46
  {                                                                 // drops on the glass and rain behind it
    vec2 w = vec2(0.); float in_ = 0., shine = 0.; for (int n = 0; n < 3; n++) { float n_ = float(n), k = 5. + n_ * 5.; vec2 g = q * k + n_ * 3.7; float row = floor(g.x), run = step(0.55, rnd(vec2(row, n_))) * (1. - step(1.5, n_)); g.y -= run * (time * mix(0.25, 0.8, rnd(vec2(row, 3.))) + 0.3 * sin(time * 1.7 + row)); vec2 i = floor(g), d = fract(g) - 0.5 - (vec2(rnd(i), rnd(i + 9.)) - 0.5) * 0.45; float r = mix(0.06, 0.2, rnd(i + 3.)), there = step(0.86 - 0.5 * force, rnd(i + 7.)); d.y *= 0.82; float l = length(d) / r, one = smoothstep(1., 0.8, l) * there; w = mix(w, d / r, one); in_ = max(in_, one); shine = max(shine, smoothstep(0.34, 0.1, length(d / r - vec2(-0.32, -0.4))) * one); }
    vec3 far = vec3(0.); for (int n = 0; n < 14; n++) { float f = sqrt((float(n) + 0.5) / 14.) * 0.012 * s, a = float(n) * 2.39996; far += at(uv + vec2(cos(a), sin(a)) * f * fit); } far = far / 14. * mix(vec3(1.), vec3(0.8, 0.87, 0.95), s);
    float rain = 0.; for (int n = 0; n < 4; n++) { float n_ = float(n), k = 46. - n_ * 9.; vec2 g = vec2(q.x + q.y * 0.07, q.y) * vec2(k, 1.7) + vec2(n_ * 7., -time * (6.5 + n_ * 1.3) + 0.); g.y += rnd(vec2(floor(g.x), n_)) * 5.; vec2 i = floor(g), d = fract(g); rain += smoothstep(0.07, 0., abs(d.x - 0.2 - 0.6 * rnd(i))) * smoothstep(0.1, 0.7, d.y) * smoothstep(1., 0.8, d.y) * step(0.8 - 0.4 * force, rnd(i + n_)) * (0.35 + 0.2 * n_); }
    vec3 drop = at(uv - w * dot(w, w) * 0.16 * fit - w * 0.05 * fit) * (1.12 - 0.35 * dot(w, w) * (0.5 - 0.5 * w.y)) + 0.02; c = mix(c, mix(far, drop, in_), hit) + (vec3(0.75, 0.85, 1.) * rain * 0.34 * (1. - in_) + shine * 0.55) * hit;
  }
#elif KIND == 47
  {                                                                 // hearts float up
    for (int n = 0; n < 5; n++) { float n_ = float(n), k = mix(8., 3., n_ / 4.); vec2 g = q * k + vec2(0.3 * sin(time * 0.9 + n_ * 2.), time * (0.55 + 0.18 * n_)); vec2 i = floor(g), m = vec2(rnd(i + n_ * 19.), rnd(i.yx + n_ * 7.)) * 0.4 + 0.3; float r = 0.1 + 0.12 * rnd(i + 5.); vec2 d = turned(0.4 * sin(time * 2. + rnd(i) * 6.)) * (fract(g) - m) / r * (0.92 + 0.1 * sin(time * 5. + rnd(i) * 6.)); float h = heart(d), in_ = smoothstep(1., 0.92, h) * step(1. - 0.15 - 0.45 * force, rnd(i + n_ * 3.7)); vec3 tone = mix(vec3(1., 0.12, 0.3), vec3(1., 0.45, 0.66), rnd(i + 2.)); c = mix(c, tone * (1.1 - 0.35 * h) + smoothstep(0.42, 0.1, length(d + vec2(0.36, 0.38))) * 0.45, in_ * 0.94 * hit); }
  }
#elif KIND == 48
  {                                                                 // a string of lamps along the top and the bottom
    c *= 1. - 0.2 * s; for (int row = 0; row < 2; row++) { float up = row == 0 ? -1. : 1., k = 0.115, i = floor(q.x / k); for (int n = -2; n <= 2; n++) { float j = i + float(n), x = (j + 0.5) * k, sag = 0.045 * abs(sin(x * 5.2)); vec2 m = vec2(x, up * (half_.y - 0.05) - up * (0.045 - sag)); float live = 0.35 + 0.65 * smoothstep(-0.2, 0.6, sin(time * 3.2 + j * 2.0944)); vec3 tone = 0.12 + 0.95 * hue(fract(j * 0.25 + 0.02)); float d = length((q - m) * vec2(1.15, 0.9)); c += tone * (smoothstep(0.02, 0.012, d) * 0.95 + exp(-d * 17.) * 0.75 * force * 1.4) * live * hit; c += smoothstep(0.009, 0.003, d) * live * 0.7 * hit; } }
  }
#elif KIND == 49
  {                                                                 // ice grows from the corners
    vec2 a = abs(q) / half_; float rim = max(a.x, a.y) * 0.75 + length(a) * 0.3, n_ = cloud(q * 5.) * 0.7 + 0.5 * abs(soft(q * 21. + cloud(q * 9.) * 5.) - 0.5) * 2., ice = smoothstep(1.32 - 0.75 * force, 1.6 - 0.62 * force, rim + n_ * 0.52); vec2 w = (vec2(soft(q * 46.), soft(q.yx * 46. + 5.)) - 0.5) * 0.045 * ice; vec3 o = at(uv + w * fit); float shine = pow(abs(soft(q * 60. + n_ * 7.) - 0.5) * 2., 3.); c = mix(c, o * vec3(0.72, 0.86, 1.) * 0.55 + vec3(0.62, 0.76, 0.9) * 0.55 + shine * 0.4, ice * 0.92 * hit); c = mix(c, c * vec3(0.93, 0.98, 1.08), s);
  }
#elif KIND == 50
  { float a = cloud(q * 1.7 + vec2(time * 0.16, time * 0.05) + cloud(q * 2.3 - time * 0.09) * 1.3), b = smoothstep(0.32, 0.82, a + 0.3 * q.y); c = mix(c, vec3(0.8, 0.82, 0.86) * (0.62 + 0.55 * a), b * min(1., s * 1.35)); }
#endif
  fragColor = vec4(clamp(c, 0., 1.), 1.) * qt_Opacity;
}
