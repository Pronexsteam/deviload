#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; vec3 bands; };
// Liquid metal lying round the song: thick on one side and thin on the other, it flows round slowly, and the bass makes it swell.
// Half of its thickness at this place of the ring, and how fast that changes along it.
vec2 body(float turn, float high) {
  float a = turn + time * 0.32, c = turn * 2. - time * 0.55 + 1., e = turn * 3. + time * 0.8;
  return vec2(0.020 + 0.022 * (0.5 + 0.5 * sin(a)) + high * (0.021 * (0.5 + 0.5 * sin(c)) + 0.012 * (0.5 + 0.5 * sin(e))), 0.011 * cos(a) + high * (0.021 * cos(c) + 0.018 * cos(e)));
}
// A lamp seen in the metal; `s` is how far the reflection runs within one pixel, so a narrow lamp grows soft there instead of breaking into specks.
float lamp(vec3 d, vec3 to, float k, float s) { float soft = 1. / (1. + k * s * s); return exp(k * soft * (dot(d, to) - 1.)) * soft; }
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), w = fwidth(p.x), high = clamp(beat, 0., 1.);
  float glow = exp(-max(r - hole, 0.) * 7.) * smoothstep(1., 0.6, r) * smoothstep(hole - 0.02, hole + 0.04, r), grain = (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.;
  vec4 o = vec4(max(b.rgb * glow * (0.05 + 0.11 * high) + grain * step(0.002, glow), 0.), glow * 0.30);
  float rim = smoothstep(hole - 0.05, hole + 0.004, r) * smoothstep(hole + 0.05, hole, r); o = vec4(o.rgb * (1. - rim), max(o.a, rim * 0.65));
  vec2 size = body(atan(p.y, p.x), high); float x = r - hole - 0.004 - size.x, edge = abs(x) - size.x;
  if (edge < w) {
    // A round body: across it the skin turns from edge to edge, along it it leans where the liquid grows or thins.
    vec2 out_ = p / r, along = vec2(-out_.y, out_.x); float t = clamp(x / size.x, -0.998, 0.998), up = sqrt(1. - t * t); vec3 n = normalize(vec3(out_ * t - along * size.y / r * (1. + t) * 0.9, up));
    vec3 d = reflect(vec3(0., 0., -1.), n); float s = min(1.4 * w / size.x / max(up, 0.12), 1.6);
    // The room: a wide soft lamp above left with a narrow bright one in it, a thin one at the right, the song's colour from below, a dim ceiling.
    vec3 c = vec3(0.012) + accent.rgb * (0.85 * lamp(d, normalize(vec3(-0.42, -0.82, 0.38)), 7., s) + 2.6 * lamp(d, normalize(vec3(-0.34, -0.70, 0.63)), 70., s) + 0.20 * smoothstep(0.35, -1., d.y));
    c += b.rgb * 1.15 * lamp(d, normalize(vec3(0.55, 0.76, 0.34)), 6., s) + accent.rgb * 0.9 * lamp(d, normalize(vec3(0.88, -0.16, 0.44)), 34., s) + accent.rgb * 0.5 * lamp(d, normalize(vec3(-0.90, 0.30, 0.30)), 26., s);
    c = 1. - exp(-c * 1.5); o = mix(o, vec4(c + grain, 1.), smoothstep(w * 0.7, -w * 0.7, edge));
  }
  fragColor = o * qt_Opacity;
}
