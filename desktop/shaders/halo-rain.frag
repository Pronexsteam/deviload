#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
// A round of wet glass about the cover: a thin rim lit by a street lamp from one side, and drops that hang and run on it.
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), t = atan(p.y, p.x);
  float rim = hole * 1.045, wide = 0.012, side = 0.5 + 0.5 * dot(p / max(r, 0.001), normalize(vec2(-0.55, -0.83)));
  float glass = smoothstep(wide, wide * 0.4, abs(r - rim));
  vec3 lamp = vec3(1., 0.82, 0.62), wet = accent.rgb;
  vec3 c = mix(wet * 0.45, lamp, pow(side, 3.)) * glass * (0.18 + 0.42 * side); float al = glass * (0.20 + 0.35 * side);
  // Lamp light in the mist, warm above and cold below; it breathes with the bass.
  float mist = exp(-max(r - rim, 0.) * 6.5) * (0.07 + beat * 0.09) * smoothstep(rim - 0.01, rim, r);
  c += mix(wet, lamp, side * side) * mist; al += mist * 0.4;
  // The drops walk down the rim, each at a pace of its own.
  for (int n = 0; n < 9; n++) {
    float k = float(n), seed = hash(vec2(k, 3.1)), go = fract(time * (0.010 + 0.014 * seed) + seed * 7.), way = seed > 0.5 ? 1. : -1.;
    float at = -1.5708 + way * (0.15 + go * go * 2.85), big = 0.013 + 0.013 * hash(vec2(k, 8.7));
    vec2 q = p - vec2(cos(at), sin(at)) * (rim + 0.004); float d = length(q * vec2(1., 0.82));
    float drop = smoothstep(big, big * 0.7, d) * smoothstep(0., 0.05, go) * smoothstep(1., 0.93, go);
    float spark = smoothstep(big * 0.42, 0., length(q + big * vec2(0.32, 0.38)));
    c = mix(c, wet * 0.30 + lamp * (spark * 0.95 + 0.16 * smoothstep(0., big, q.y)), drop); al = max(al, drop * 0.9);
  }
  float edge = smoothstep(1., 0.75, r) * smoothstep(hole - 0.02, hole, r);
  fragColor = vec4(c, clamp(al, 0., 1.)) * edge * qt_Opacity;
}
