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
// The second part of the effects: the beat, the light and the frame. "inside" is how long the clip goes on already.
vec2 fit;
vec3 mist(vec2 uv, float r) { vec3 sum = vec3(0.); for (int n = 0; n < 46; n++) { float f = sqrt((float(n) + 0.5) / 46.) * r, a = float(n) * 2.39996; sum += at(uv + vec2(cos(a), sin(a)) * f * fit); } return sum / 46.; }
float edge(vec2 uv, float d) { vec2 e = d / box; float a = luma(at(uv + vec2(-e.x, -e.y))), b = luma(at(uv + vec2(0., -e.y))), c = luma(at(uv + vec2(e.x, -e.y))), l = luma(at(uv + vec2(-e.x, 0.))), r = luma(at(uv + vec2(e.x, 0.))), g = luma(at(uv + vec2(-e.x, e.y))), h = luma(at(uv + vec2(0., e.y))), i = luma(at(uv + e)); return length(vec2(c + 2. * r + i - a - 2. * l - g, g + 2. * h + i - a - 2. * b - c)); }
void main() {
  vec2 uv = qt_TexCoord0; float low = min(box.x, box.y); fit = low / box; vec2 q = (uv - 0.5) / fit;
  float s = force * hit, unit = low / 1080., slow = mix(0.45, 2., force), p = clamp(inside / slow, 0., 1.), e = 1. - pow(1. - p, 3.);
  vec3 c = at(uv);
#if KIND == 12
  { vec3 m = mist(uv, 0.07 * hit * (0.4 + force)); c = mix(m, vec3(1.), hit * hit * force * 0.85); }                                   // a flash that melts
#elif KIND == 13
  c = mix(c, 1. - c, smoothstep(0.35, 0.6, hit) * min(1., force * 2.));                                                         // a blow turns the colours over
#elif KIND == 14
  {                                                                                                                            // copies that jump out of the picture
    vec2 w = vec2(soft(vec2(time * 13., 1.)) - 0.5, soft(vec2(7., time * 13.)) - 0.5) * 0.1 * s; c = at(0.5 + (uv - 0.5) / (1. + 0.12 * s) + w);
    for (int n = 1; n < 5; n++) { float k = float(n) / 4.; vec3 one = at(0.5 + (uv - 0.5) / (1. + (0.12 + 0.6 * k) * s) + w * (1. + k * 1.5)); c = mix(c, max(c, one * 1.15), (1. - k * 0.55) * min(1., s * 2.4)); }
  }
#elif KIND == 15
  { float d = 0.085 * s; vec3 a = at(uv - vec2(d, 0.)), b = at(uv + vec2(d, 0.)); c = mix(c, vec3(a.r, (a.g + b.g) * 0.5, b.b), min(1., s * 4.)); }      // red to one side, blue to the other
#elif KIND == 16
  {                                                                                                                            // large soft lights before the lens
    c = mix(c, mist(uv, 0.03), 0.35 * s) * (1. - 0.18 * s);
    for (int n = 0; n < 16; n++) { float n_ = float(n), r = mix(0.05, 0.19, rnd(vec2(n_, 1.))), t = time * mix(0.02, 0.07, rnd(vec2(n_, 2.)));
      vec2 m = vec2(fract(rnd(vec2(n_, 3.)) + t * (rnd(vec2(n_, 7.)) - 0.5)) * 1.4 - 0.7, fract(rnd(vec2(n_, 4.)) - t) * 1.4 - 0.7) / fit; float d = length(q - m);
      float disc = smoothstep(r, r * 0.86, d) * (0.55 + 0.45 * smoothstep(r * 0.55, r * 0.97, d)), live = 0.5 + 0.5 * sin(time * 1.3 + n_ * 2.1);
      c += mix(mix(vec3(1., 0.32, 0.36), vec3(1., 0.72, 0.36), rnd(vec2(n_, 5.))), vec3(0.45, 0.6, 1.), step(0.68, rnd(vec2(n_, 6.)))) * disc * 0.42 * s * mix(0.4, 1., live); }
  }
#elif KIND == 17
  {                                                                                                                            // every small thing is drawn sharper
    vec3 near = mist(uv, 0.012), wide = mist(uv, 0.07); c += (c - near) * 1.7 * s + (c - wide) * 0.85 * s; float y = luma(c); c = mix(vec3(y), c, 1. + 0.55 * s); c = mix(c, c / (0.72 + 0.4 * c), 0.45 * s);
  }
#elif KIND == 18
  { float k = 1. - e; c = mist(uv, 0.05 * k); c = c * (1. + 2.4 * k) + k * k * 0.9; }                                             // out of too much light
#elif KIND == 19
  { float y = luma(c); c = mix(c, c * mix(0.16, 1., smoothstep(0.55, 1., y)) * vec3(0.94, 0.97, 1.1), min(1., s * 1.5)); c *= 1. - 0.8 * s * smoothstep(0.2, 0.95, length(q)); }
#elif KIND == 20
  {                                                                                                                            // everything is outlined in light
    float line = smoothstep(0.16, 0.9, edge(uv, 1.6 * unit)), halo = 0.; for (int n = 0; n < 14; n++) { float f = sqrt((float(n) + 0.5) / 14.) * 0.022, a = float(n) * 2.39996; halo += smoothstep(0.25, 1.2, edge(uv + vec2(cos(a), sin(a)) * f * fit, 2.4 * unit)) * (1. - f * 26.); }
    vec3 tone = 0.35 + 0.65 * hue(q.x * 0.35 + q.y * 0.25 + time * 0.12); c = c * (1. - 0.45 * s) + tone * (line * 1.1 + halo * 0.17) * s * 1.9 + line * 0.35 * s;
  }
#elif KIND == 21
  {                                                                                                                            // light that got into the camera
    float a = cloud(q * 0.9 + vec2(time * 0.11, -time * 0.05)), b = cloud(q * 0.7 + vec2(-time * 0.08, time * 0.06) + 9.); vec3 l = vec3(1., 0.34, 0.1) * smoothstep(0.45, 0.85, a + 0.38 * abs(q.x)) + vec3(1., 0.68, 0.3) * smoothstep(0.55, 0.95, b + 0.34 * abs(q.x)) + vec3(0.9, 0.1, 0.4) * smoothstep(0.62, 1., a * b * 2.6);
    c = 1. - (1. - c) * (1. - clamp(l * 0.85 * s * smoothstep(0.12, 0.8, length(vec2((uv.x - 0.5) * 1.5, uv.y - 0.5)) + 0.25 * (a - 0.5)), 0., 0.92));
  }
#elif KIND == 22
  {                                                                                                                            // rays from above
    vec2 sun = vec2(0.5 + 0.18 * sin(time * 0.25), -0.12); vec3 sum = vec3(0.); float turn = rnd(gl_FragCoord.xy), all_ = 0.; for (int n = 0; n < 30; n++) { float k = (float(n) + turn) / 30., w = 1. - k; vec3 o = at(clamp(mix(uv, sun, k * 0.85), 0., 1.)); sum += o * smoothstep(0.38, 0.9, luma(o)) * w; all_ += w; }
    vec2 d = (uv - sun) / fit; float fan = 0.5 + 0.5 * soft(vec2(atan(d.x, d.y) * 9., time * 0.35)); c = 1. - (1. - c) * (1. - clamp((sum / all_ * 2.2 + vec3(1., 0.86, 0.62) * 0.2 * exp(-length(d) * 1.2)) * fan * 1.35 * s, 0., 1.));
  }
#elif KIND == 23
  { vec3 r = hue(q.x * 0.55 - q.y * 0.35 + 0.22 * cloud(q * 2. + time * 0.15) + time * 0.06); c = mix(c, 1. - (1. - c) * (1. - r * 0.75), s * smoothstep(0.02, 0.75, luma(c))); }                    // oil on water
#elif KIND == 24
  { float half_ = 0.5 * e; vec3 b = mist(uv, 0.05 * (1. - e)); float d = abs(uv.y - 0.5); c = b * smoothstep(half_ + 0.002, half_ - 0.002 - 0.02 * (1. - e), d) + vec3(1., 0.92, 0.8) * exp(-abs(d - half_) * 90.) * (1. - e) * step(0.001, p); }   // the dark opens like eyes
#elif KIND == 25
  { float d = (1. - e) * 0.5; vec2 w = uv; w.x = uv.x < 0.5 ? uv.x + d : uv.x - d; if (p < 1.) { vec3 sum = vec3(0.); for (int n = 0; n < 12; n++) sum += at(w + vec2((float(n) / 11. - 0.5) * 0.16 * (1. - e), 0.)); c = sum / 12.; c += exp(-abs(uv.x - 0.5) * 60.) * (1. - e) * 0.5; } }      // two halves slide apart
#elif KIND == 26
  { float t = time * 1.7, w = sin(t) * 0.09 * s, a = 0.35 * sin(t * 0.37); vec2 d = vec2(cos(a), sin(a)) * fit * (0.05 + 0.34 * abs(cos(t))) * s; vec3 sum = vec3(0.); float turn = rnd(gl_FragCoord.xy); for (int n = 0; n < 28; n++) sum += at(uv + vec2(w, 0.) + d * ((float(n) + turn) / 28. - 0.5)); c = sum / 28.; }
#elif KIND == 27
  { float r = length(q), a = s * 3.6 * sin(time * 0.9) * exp(-r * r * 5.); c = at(0.5 + turned(a) * q * fit); }                    // the picture is wound up
#elif KIND == 28
  { float r = length(q), a = r * 34. - time * 7.; vec2 w = (r > 0.001 ? q / r : vec2(0.)) * sin(a) * 0.011 * s + vec2(sin(q.y * 17. + time * 2.6), cos(q.x * 15. + time * 2.1)) * 0.008 * s; c = at(uv + w * fit) + cos(a) * 0.045 * s; }     // under water
#elif KIND == 29
  { float r = length(q) * 1.25, k = 1. - 0.62 * s * exp(-r * r * 2.2); c = at(0.5 + q * k * fit); c *= 1. - 0.28 * s * smoothstep(0.5, 1.1, r); }          // a bulging lens
#elif KIND == 30
  { float parts = 4. + floor(force * 8.), a = atan(q.y, q.x) + time * 0.22, r = length(q), w = 6.2832 / parts; a = abs(mod(a, w) - w * 0.5); c = at(0.5 + vec2(cos(a), sin(a)) * r * fit * 0.95 + vec2(0.13 * sin(time * 0.4 + 0.8), 0.11 * cos(time * 0.33))); }
#elif KIND == 31
  { float k = 2. + floor(force * 3.99) * step(0.25, force); vec2 g = uv * k, i = floor(g); c = textureLod(src, fract(g), 0.).rgb; float m = mod(i.x + i.y, 3.); c = mix(c, luma(c) * (m < 0.5 ? vec3(1.3, 0.55, 0.6) : m < 1.5 ? vec3(0.6, 0.95, 1.3) : vec3(1.25, 1.1, 0.6)), 0.45 * hit); }
#elif KIND == 32
  { float z = fract(time * 0.35), k = mix(1.35, 2.6, force); vec2 w = q; float m = max(abs(w.x) * fit.x, abs(w.y) * fit.y) * 2.; float n = floor(log(max(m, 0.002)) / log(k) + z); w *= pow(k, -(n - z) - 1.); c = at(0.5 + w * fit) * mix(1., clamp(1.05 + n * 0.16, 0.25, 1.), 1.); }     // a corridor of itself
#endif
  fragColor = vec4(clamp(c, 0., 1.), 1.) * qt_Opacity;
}
