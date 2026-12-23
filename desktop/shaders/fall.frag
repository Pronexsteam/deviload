#version 440
// Light falling through the dark into the slot below: the faster the downloads go, the faster it falls.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float flow; float light; vec2 box; vec2 lean; vec2 slot; vec4 accent; vec4 high; vec4 deep; };
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
void main() {
  vec2 px = qt_TexCoord0 * box;
  // The slot is a line: threads gather to it from the whole width.
  float up = slot.y - px.y, h = clamp(up / slot.y, 0., 1.), mid = box.x * 0.5;
  float reach = mix(slot.x, box.x * 0.78, pow(h, 0.72));
  vec3 c = vec3(0.); float a = 0.;
  if (up > 0.) {
    for (int n = 0; n < 3; n++) {
      float k = float(n), near = 1. - k * 0.2;
      float x = (px.x - mid - lean.x * 70. * near * h) / reach, cells = 34. + k * 17.;
      vec2 cell = vec2(floor(x * cells), k * 7.);
      float seed = hash(cell), own = hash(cell + 3.7);
      if (abs(x) > 1. || seed < 0.74 - flow * 0.40) continue;
      float across = abs(fract(x * cells) - 0.5) * reach / cells;
      // Things fall faster as they come near.
      float run = pow(1. - h, 1.6), t = fract(run * (0.55 + own * 0.35) - time * (0.045 + own * 0.05) + seed * 9.);
      float tail = pow(t, 9. - flow * 4.), head = smoothstep(0.985, 1., t);
      float thread = exp(-across * (1.25 + k * 0.5)) * (tail * 0.55 + head * 0.7) * near * (0.10 + 0.55 * flow);
      thread *= smoothstep(1., 0.55, abs(x)) * smoothstep(1., 0.72, h) * (0.5 + 0.5 * seed);
      c += mix(deep.rgb, mix(accent.rgb, high.rgb, own), 0.35 + 0.65 * t) * thread; a += thread;
    }
    // A faint beam, and the glow over the slot.
    float side = abs(px.x - mid) / reach, beam = exp(-side * side * 3.2) * (1. - h) * (0.012 + 0.05 * flow) * smoothstep(0., 60., up);
    c += accent.rgb * beam; a += beam;
  }
  // The slot shines both ways, so its light ends nowhere sharply.
  float edge = max(abs(px.x - mid) - slot.x + 26., 0.), glow = exp(-length(vec2(edge, max(up, -up * 1.6))) * 0.028) * (0.045 + 0.13 * flow) * smoothstep(0., 40., box.y - px.y);
  c += mix(accent.rgb, high.rgb, 0.4) * glow; a += glow;
  float power = mix(1., 0.6, light);
  fragColor = vec4(c, min(a, 1.) * mix(0.35, 1., light)) * power * qt_Opacity;
}
