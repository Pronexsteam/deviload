#version 440
// What happens to the picture of a clip. Everything goes by the clock of the project, so the saved video repeats what was seen.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; vec2 box; float force; float time; float hit; };
layout(binding = 1) uniform sampler2D src;
float rnd(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float soft(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(rnd(i), rnd(i + vec2(1., 0.)), f.x), mix(rnd(i + vec2(0., 1.)), rnd(i + 1.), f.x), f.y); }
// Past the edge the picture is seen as in a mirror, never black.
vec3 at(vec2 uv) { uv = 1. - abs(1. - abs(uv)); return textureLod(src, uv, 0.).rgb; }
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
void main() {
  vec2 uv = qt_TexCoord0, q = (uv - 0.5) * box / min(box.x, box.y);
  float s = force * hit, unit = min(box.x, box.y) / 1080.;
  vec3 c = at(uv);
#if KIND == 1
  {}                                                                      // the push is made by the camera
#elif KIND == 2
  {                                                                  // a hand that trembles
    float t = time * 9.; vec2 w = vec2(soft(vec2(t, 1.)) - 0.5, soft(vec2(t, 9.)) - 0.5) * 0.09 * s; float a = (soft(vec2(t, 5.)) - 0.5) * 0.09 * s;
    vec2 p = vec2(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a)) / (1. + 0.09 * s);
    c = vec3(0.); vec2 d = vec2(soft(vec2(t + 0.35, 1.)) - 0.5, soft(vec2(t + 0.35, 9.)) - 0.5) * 0.09 * s - w;
    for (int n = 0; n < 6; n++) c += at((p + w + d * float(n) / 14.) * min(box.x, box.y) / box + 0.5);
    c /= 6.;
  }
#elif KIND == 3
  {                                                                  // a broken signal
    float step_ = floor(time * 14.), on = step(1. - (0.35 + 0.5 * s), rnd(vec2(step_, 3.))) * step(0.001, s), row = floor(uv.y * (8. + 22. * rnd(vec2(step_, 1.))));
    float jump = step(0.62, rnd(vec2(row, step_))) * (rnd(vec2(step_, row)) - 0.5) * 0.42 * s * on, far = (0.004 + 0.03 * on * rnd(vec2(step_, 8.))) * s;
    vec2 w = uv + vec2(jump, 0.);
    c = vec3(at(w + vec2(far, 0.)).r, at(w).g, at(w - vec2(far, 0.)).b);
    float block = step(0.955, rnd(floor(uv * vec2(9., 16.)) + step_)) * on * s;
    c = mix(c, c.gbr * 1.2, block);
  }
#elif KIND == 4
  {                                                                  // colours part from the middle outwards
    vec2 d = (uv - 0.5) * (0.012 + 0.075 * s) * length(q) * 1.6;
    c = vec3(0.); vec3 all_ = vec3(0.);
    for (int n = 0; n < 12; n++) { float p = float(n) / 11.; vec3 w = vec3(1. - smoothstep(0., 0.62, p), 1. - abs(p - 0.5) * 2., smoothstep(0.38, 1., p)); c += at(uv + d * (p - 0.5) * 2. * step(0.001, s)) * w; all_ += w; }
    c /= all_;
  }
#elif KIND == 5
  {                                                                  // a tape from the eighties
    float line = floor(uv.y * 270.), t = floor(time * 30.);
    float roll = smoothstep(0.06, 0., abs(uv.y - fract(time * 0.13) * 1.3 + 0.15)), w = (rnd(vec2(line, t)) - 0.5) * 0.004 * s + roll * 0.03 * s * sin(uv.y * 90. + time * 30.) + step(0.965, uv.y) * 0.05 * s * (rnd(vec2(line, t)) - 0.2);
    vec2 p = uv + vec2(w, 0.); float far = 0.0065 * s;
    vec3 smear = (at(p + vec2(far, 0.)) + at(p + vec2(far * 2., 0.)) + at(p - vec2(far, 0.)) + at(p - vec2(far * 2., 0.))) / 4.;
    vec3 sharp = at(p); float y = luma(sharp);
    vec3 tone = smear - luma(smear);
    tone = vec3(tone.r * 1.25, tone.g * 0.95, tone.b * 1.1);
    c = mix(sharp, vec3(y) + tone * 0.95, min(1., s * 1.6));
    c = mix(c, c * vec3(1.05, 0.98, 1.04) + vec3(0.035, 0.015, 0.05), s);
    c *= 1. - 0.16 * s * (0.5 + 0.5 * cos(uv.y * 270. * 6.2832));
    c += (rnd(vec2(floor(uv.x * 480.), line) + t) - 0.5) * 0.16 * s + roll * 0.08 * s;
  }
#elif KIND == 6
  {                                                                  // an old film
    float t = floor(time * 16.);
    vec2 p = uv + (vec2(rnd(vec2(t, 1.)), rnd(vec2(t, 2.))) - 0.5) * vec2(0.002, 0.006) * s;
    c = at(p); float y = luma(c);
    c = mix(c, y * vec3(1.12, 0.96, 0.74) + vec3(0.045, 0.03, 0.01), s * 0.85);
    vec2 g = floor(uv * box / unit / 2.2);
    c += (rnd(g + t * 7.) - 0.5) * 0.24 * s;
    float x = uv.x + 0.004 * sin(uv.y * 7. + t);
    for (int n = 0; n < 3; n++) { float n_ = float(n), place = rnd(vec2(t + n_ * 17., 5.)); c += step(0.5, rnd(vec2(t, n_ + 30.))) * smoothstep(0.0012, 0., abs(x - place)) * (rnd(vec2(uv.y * 0.01 + n_, t)) > 0.5 ? 0.3 : -0.35) * s; }
    for (int n = 0; n < 4; n++) { float n_ = float(n); vec2 m = vec2(rnd(vec2(t, n_)), rnd(vec2(n_, t))) - 0.5; float r = 0.004 + 0.012 * rnd(vec2(t + n_, 4.)); vec2 d = q - m * box / min(box.x, box.y); c -= smoothstep(r, r * 0.4, length(d) * (0.8 + 0.5 * soft(d * 160. + n_))) * 0.55 * s; }
    c *= 1. + (rnd(vec2(t, 9.)) - 0.5) * 0.12 * s;
    c *= 1. - smoothstep(0.35, 1.05, length(q)) * 0.75 * s;
  }
#elif KIND == 7
  {                                                                  // light runs over the edges of what is bright
    vec3 sum = vec3(0.); float all_ = 0.;
    for (int n = 0; n < 40; n++) { float f = sqrt((float(n) + 0.5) / 40.), a = float(n) * 2.39996, w = exp(-f * f * 2.2); vec3 one = at(uv + vec2(cos(a), sin(a)) * f * 0.085 * min(box.x, box.y) / box); sum += one * smoothstep(0.3, 0.95, luma(one)) * w; all_ += w; }
    c = 1. - (1. - c) * (1. - clamp(sum / all_ * 2.4 * s, 0., 1.));
    c = mix(c, c * 1.04 + 0.012, s);
  }
#elif KIND == 8
  {                                                                  // the mist
    vec3 sum = vec3(0.); float turn = rnd(gl_FragCoord.xy) * 6.2832;
    for (int n = 0; n < 36; n++) { float f = sqrt((float(n) + 0.5) / 36.) * 0.055 * s, a = float(n) * 2.39996 + turn; sum += at(uv + vec2(cos(a), sin(a)) * f * min(box.x, box.y) / box); }
    c = sum / 36.;
  }
#elif KIND == 9
  {                                                                  // everything flies past
    vec3 sum = vec3(0.); float all_ = 0., turn = rnd(gl_FragCoord.xy);
    for (int n = 0; n < 24; n++) { float p = (float(n) + turn) / 24., w = 1. - p * 0.75; sum += at(0.5 + (uv - 0.5) * (1. - p * 0.34 * s * smoothstep(0.05, 0.75, length(q)))) * w; all_ += w; }
    c = sum / all_;
  }
#elif KIND == 10
  { float side = mix(1., 64., s * s) * unit; vec2 w = (floor(uv * box / side) + 0.5) * side / box; c = s < 0.02 ? c : at(w); }
#elif KIND == 11
  { vec2 w = vec2(0.5 - abs(uv.x - 0.5), uv.y); w.x = mix(w.x, w.x + 0.25, 0.5 - 0.5 * cos(6.2832 * force) * 1.); c = at(vec2(clamp(w.x, 0., 1.), w.y)); }
#endif
  fragColor = vec4(clamp(c, 0., 1.), 1.) * qt_Opacity;
}
