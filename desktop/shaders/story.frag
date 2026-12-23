#version 440
// The living ground of a story. "look" picks the scene, a and b are the colours of its cover.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float look; float part; float radius; float sun; vec2 box; vec2 lean; vec4 a; vec4 b; };
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y); }
float cloud(vec2 p) { return noise(p) * 0.55 + noise(p * 2.03 + 7.) * 0.29 + noise(p * 4.1 + 3.) * 0.16; }
mat2 turn(float t) { float s = sin(t), c = cos(t); return mat2(c, -s, s, c); }
void main() {
  vec2 uv = qt_TexCoord0, p = (uv - 0.5) * vec2(box.x / box.y, 1.) * 2. + lean * 0.10;
  vec3 A = a.rgb, B = b.rgb, deep = B * 0.16 + A * 0.05, o = deep;
  int n = int(look + 0.5);
  if (n == 0) {                       // ink in water
    vec2 q = p * 0.9 + vec2(0., time * 0.05), w = vec2(cloud(q + time * 0.09), cloud(q + 4.7 - time * 0.07));
    float f = cloud(q * 1.2 + w * 2.6), g = cloud(q * 0.8 - w * 1.9 + 9.);
    o = mix(deep, A * 0.85, smoothstep(0.38, 0.78, f)); o = mix(o, B * 0.95, smoothstep(0.46, 0.82, g)); o += mix(A, vec3(1.), 0.5) * pow(smoothstep(0.56, 0.86, f * 0.6 + w.x * 0.5), 3.) * (0.4 + beat * 0.8);
  } else if (n == 1) {                // rings of sound
    vec2 q = p - vec2(0., -0.12); float r = length(q) + (cloud(q * 1.6 + time * 0.12) - 0.5) * 0.24, w = r * 5.2 - time * 0.85, k = floor(w), f = fract(w);
    float band = smoothstep(0., 0.05, f) * smoothstep(1., 0.35, f), far = exp(-r * 0.85);
    o = deep + mix(A, B, 0.5 + 0.5 * sin(k * 1.7)) * band * far * (0.62 + beat * 0.7); o += A * exp(-r * 3.4) * (0.35 + beat * 0.5);
  } else if (n == 2) {                // rays behind the artist
    vec2 q = p - vec2(0., -0.20); float r = length(q), t = atan(q.y, q.x), s = sin(t * 9. + time * 0.35) * 0.5 + 0.5, s2 = sin(t * 14. - time * 0.22) * 0.5 + 0.5;
    float ray = smoothstep(0.46, 0.54, s) * 0.6 + smoothstep(0.3, 0.9, s2) * 0.4; o = mix(deep, mix(A, B, smoothstep(0.1, 1.2, r)) * 0.85, ray * smoothstep(1.7, 0.25, r) * (0.72 + beat * 0.4)); o += mix(A, vec3(1.), 0.2) * exp(-r * 2.6) * 0.5;
  } else if (n == 3) {                // the sky at the hour: sun is -1 at midnight, 1 at noon
    float day = smoothstep(-0.35, 0.55, sun), low = 1. - abs(sun); vec3 top = mix(vec3(0.02, 0.03, 0.10), vec3(0.12, 0.36, 0.72), day), end = mix(B * 0.32, mix(A, vec3(1., 0.55, 0.25), 0.55), max(low * 0.9, day * 0.35));
    o = mix(top, end, smoothstep(-0.9, 1.0, p.y + (cloud(p * 1.4 + time * 0.03) - 0.5) * 0.5));
    vec2 g = floor(p * 26.), f = fract(p * 26.) - 0.5; float st = hash(g); o += step(0.93, st) * smoothstep(0.16, 0., length(f)) * (0.5 + 0.5 * sin(time * 2. + st * 90.)) * (1. - day) * smoothstep(0.9, -0.4, p.y);
    float mist = cloud(vec2(p.x * 1.1 + time * 0.06, p.y * 3. - 1.)); o += mix(A, vec3(1.), 0.3) * smoothstep(0.52, 0.9, mist) * smoothstep(-0.2, 1., p.y) * 0.35;
  } else if (n == 4) {                // light speed
    vec2 q = turn(time * 0.03) * (p - vec2(0., -0.14)); float r = length(q), t = atan(q.y, q.x) / 6.2831853 + 0.5; vec3 sum = vec3(0.);
    for (int l = 0; l < 3; l++) { float c = 46. + float(l) * 31., id = floor(t * c), h = hash(vec2(id, float(l))), z = fract(h * 7. + 0.22 / max(r, 0.05) * (0.35 + h) * 0.6 + time * (0.25 + h * 0.35)); float w = abs(fract(t * c) - 0.5);
      sum += mix(A, B, h) * smoothstep(0.42, 0.1, w) * smoothstep(0.72, 1., z) * smoothstep(0.12, 0.8, r) * step(0.35, h); }
    o = deep + sum * (0.75 + beat * 1.1) + A * exp(-r * 2.2) * (0.42 + beat * 0.35);
  } else if (n == 5) {                // silk
    o = deep; for (int l = 0; l < 5; l++) { float k = float(l), y = p.y * 1.0 + p.x * 0.55 - 0.9 + k * 0.42 + sin(p.x * 1.9 + time * (0.24 + k * 0.05) + k * 1.9) * 0.24 + sin(p.x * 3.7 - time * 0.31 + k) * 0.08; float edge = smoothstep(0., 0.012, y), fold = exp(-max(y, 0.) * 3.2);
      vec3 tone = mix(A, B, k / 4.) * (0.34 + 0.66 * fold); o = mix(o, tone, edge * 0.82); o += mix(tone, vec3(1.), 0.3) * exp(-abs(y) * 60.) * (0.22 + beat * 0.5); }
  } else if (n == 6) {                // rain on glass for what was left out: all but no colour
    vec3 grey = vec3(dot(A, vec3(0.3, 0.5, 0.2))); vec3 C = mix(grey, A, 0.35); o = mix(C * 0.12, C * 0.55, smoothstep(1.1, -0.9, p.y + (cloud(p * 1.2 + time * 0.04) - 0.5) * 0.9));
    for (int l = 0; l < 3; l++) { float k = float(l), c = 16. + k * 13.; vec2 q = vec2(p.x * c + p.y * 1.4, p.y * (1.1 + k * 0.4) - time * (0.9 + k * 0.35)); float h = hash(vec2(floor(q.x), k)); float y = fract(q.y + h * 9.); o += mix(C, vec3(1.), 0.4) * smoothstep(0.32, 0.05, abs(fract(q.x) - 0.5)) * smoothstep(0.62, 1., y) * step(0.45, h) * (0.24 - k * 0.05); }
  } else {                            // a feast with paper
    vec2 q = p + vec2(time * 0.02, 0.); float f = cloud(q * 1.1 + cloud(q * 1.4 - time * 0.06) * 1.6); o = mix(deep, mix(A, B, uv.y) * 0.62, smoothstep(0.25, 0.8, f));
    for (int l = 0; l < 3; l++) { float k = float(l), c = 7. + k * 3.; vec2 q2 = vec2(p.x * c + sin(time * 0.6 + p.y * 2. + k) * 0.5, p.y * c * 0.8 - time * (1.5 - k * 0.3)); vec2 id = floor(q2), g = fract(q2) - 0.5; float h = hash(id + k * 17.);
      g -= (vec2(hash(id + 3.), hash(id + 5.)) - 0.5) * 0.5; g = turn(time * (1. + h * 2.) + h * 6.28) * g; g.y /= max(0.15, abs(cos(time * (1.6 + h * 2.) + h * 9.))); float bit = smoothstep(0.02, -0.02, max(abs(g.x) - 0.13, abs(g.y) - 0.07));
      o = mix(o, h < 0.5 ? mix(A, vec3(1.), h) : mix(B, vec3(1.), h * 0.8), bit * step(0.62, hash(id * 1.7 + k)) * (0.9 - k * 0.22) * smoothstep(0., 0.6, part * 4.)); }
  }
  // Words are read over it: the light is held, the top and the bottom are quieter.
  o = o / (1. + max(o.r, max(o.g, o.b)) * 0.30); o *= 1. - 0.42 * smoothstep(0.80, 1., uv.y) - 0.40 * smoothstep(0.17, 0., uv.y); o += (hash(gl_FragCoord.xy + fract(time)) - 0.5) / 150.;
  vec2 q = abs(uv * box - box * 0.5) - box * 0.5 + radius; float d = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius, w = max(fwidth(d), 0.001);
  fragColor = vec4(max(o, 0.), 1.) * smoothstep(w * 0.5, -w, d) * qt_Opacity;
}
