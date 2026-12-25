#version 440
// One clip turns into the next. The first eight kinds go by the same sums as FFmpeg's xfade; the others are our own.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float kind; vec2 box; float part; float radius; };
layout(binding = 1) uniform sampler2D from;
layout(binding = 2) uniform sampler2D to;
float rnd(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
vec3 pick(vec2 uv, float second) { uv = abs(uv); uv = 1. - abs(1. - uv); return second > 0.5 ? texture(to, uv).rgb : texture(from, uv).rgb; }
vec2 spun(vec2 q, float a) { return vec2(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a)); }
vec3 ours(vec2 uv) {
  float t = part, e = t * t * (3. - 2. * t), second = step(0.5, t), peak = 1. - abs(2. * t - 1.);
  vec2 q = (uv - 0.5) * box, mid = vec2(0.5);
  vec3 c = vec3(0.);
  float all_ = 0.;
  if (kind < 8.5) {                                            // nearer and nearer, through the middle, into the next
    float k = second > 0.5 ? 1. + 0.6 * pow(2. - 2. * t, 3.) : mix(1., 0.35, pow(2. * t, 3.));
    for (int n = 0; n < 14; n++) { float s = 1. - peak * 0.16 * float(n) / 13.; c += pick(mid + (uv - 0.5) * k * s, second); }
    return c / 14.;
  }
  if (kind < 9.5) {                                            // a jerk of the camera to the side
    float go = e * 2. , wide = peak * peak * 0.22;
    for (int n = 0; n < 18; n++) { float x = uv.x + go + (float(n) / 17. - 0.5) * wide; c += pick(vec2(mod(x, 2.), uv.y), second); }
    return c / 18.;
  }
  if (kind < 10.5) {                                           // both turn round
    float a = second > 0.5 ? -pow(2. - 2. * t, 3.) * 1.7 : pow(2. * t, 3.) * 1.7;
    for (int n = 0; n < 16; n++) { vec2 w = spun(q, a + (float(n) / 15. - 0.5) * peak * 0.35) * (1. - 0.25 * peak); c += pick(w / box + 0.5, second); }
    return c / 16.;
  }
  if (kind < 11.5) {                                           // the mist
    float r = peak * 0.055 * min(box.x, box.y), turn = rnd(gl_FragCoord.xy) * 6.2832;
    for (int n = 0; n < 24; n++) { float f = sqrt((float(n) + 0.5) / 24.) * r, a = float(n) * 2.39996 + turn; vec2 w = uv + vec2(cos(a), sin(a)) * f / box; c += mix(pick(w, 0.), pick(w, 1.), smoothstep(0.3, 0.7, t)); }
    return c / 24.;
  }
  if (kind < 12.5) {                                           // the signal breaks
    float beat_ = floor(t * 12.), row = floor(uv.y * 18. + beat_ * 3.), jump = step(0.45, rnd(vec2(row, beat_))) * (rnd(vec2(beat_, row)) - 0.5) * 0.45 * peak;
    float who = step(rnd(vec2(row, beat_ + 7.)), t);
    vec2 w = uv + vec2(jump, 0.); float far = 0.022 * peak;
    return vec3(pick(w + vec2(far, 0.), who).r, pick(w, who).g, pick(w - vec2(far, 0.), who).b);
  }
  if (kind < 13.5) {                                           // big dots
    float side = max(1., pow(2., floor(peak * 6.5))) * min(box.x, box.y) / 1080. * 1.6;
    vec2 w = peak < 0.05 ? uv : ((floor(uv * box / side) + 0.5) * side) / box;
    return mix(pick(w, 0.), pick(w, 1.), smoothstep(0.42, 0.58, t));
  }
  if (kind < 14.5) {                                           // aslant, with a bright edge
    float d = (uv.x + (1. - uv.y) * box.y / box.x) / (1. + box.y / box.x), at = e * 1.1 - 0.05;
    c = mix(pick(uv, 1.), pick(uv, 0.), smoothstep(at - 0.004, at + 0.004, d));
    return c + vec3(1., 0.82, 0.72) * exp(-abs(d - at) * 90.) * peak;
  }
  // The film burns through.
  vec2 g = q / min(box.x, box.y);
  float cloud = 0., size = 3., weight = 0.5;
  for (int n = 0; n < 4; n++) { vec2 i = floor(g * size), f = fract(g * size); f = f * f * (3. - 2. * f); cloud += weight * mix(mix(rnd(i), rnd(i + vec2(1., 0.)), f.x), mix(rnd(i + vec2(0., 1.)), rnd(i + 1.), f.x), f.y); size *= 2.1; weight *= 0.5; }
  float edge = cloud / 0.94 - (e * 1.3 - 0.15);
  c = mix(pick(uv, 1.), pick(uv, 0.), smoothstep(-0.004, 0.004, edge));
  c = mix(c, c * 0.15, smoothstep(0.09, 0., edge) * step(0., edge));
  return c + vec3(1.6, 0.62, 0.14) * exp(-abs(edge) * 70.) * min(1., peak * 3.);
}
void main() {
  vec2 uv = qt_TexCoord0;
  float p = 1. - part;
  vec3 a = texture(from, uv).rgb, b = texture(to, uv).rgb, c = mix(b, a, p);
  if (kind > 1.5 && kind < 3.5) { vec3 bg = vec3(kind > 2.5 ? 1.091 : -0.073); c = mix(mix(bg, b, 1. - smoothstep(0.2, 1., p)), mix(bg, a, smoothstep(0.8, 1., p)), p); c = clamp(c, 0., 1.); }
  else if (kind > 3.5 && kind < 4.5) c = uv.x < p ? texture(from, uv + vec2(part, 0.)).rgb : texture(to, uv - vec2(p, 0.)).rgb;
  else if (kind > 4.5 && kind < 5.5) c = uv.y < p ? texture(from, uv + vec2(0., part)).rgb : texture(to, uv - vec2(0., p)).rgb;
  else if (kind > 5.5 && kind < 6.5) c = uv.x > p ? b : a;
  else if (kind > 7.5) c = clamp(ours(uv), 0., 1.);
  else if (kind > 6.5) { vec2 q = (uv - 0.5) * box; c = mix(b, a, smoothstep(0., 1., length(q) / length(box * 0.5) + (p - 0.5) * 3.)); }
  float inside = 1.;
  if (radius > 0.) { vec2 q = abs(uv - 0.5) * box - box * 0.5 + radius; inside = 1. - smoothstep(-0.7, 0.7, length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius); }
  fragColor = vec4(c, 1.) * inside * qt_Opacity;
}
