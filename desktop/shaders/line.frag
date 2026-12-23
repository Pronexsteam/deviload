#version 440
// The line of the song and of the volume. At rest a calm thin capsule that ends in a soft light; under the pointer it swells and
// its head comes out; held, both grow a little more.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float part; vec2 box; float hot; float held; float knob; float glow; float lead; float seen; float pull; vec4 red; vec4 rest; vec4 head; vec4 cuts; vec4 more; };
float inside(float x, vec2 r, float w, float soft) { return smoothstep(r.x * w - soft, r.x * w + min(soft, 1.), x) * (1. - smoothstep(r.y * w - min(soft, 1.), r.y * w + soft, x)) * step(0.0001, r.y - r.x); }
float gone(float x, float w, float soft) { return max(max(inside(x, cuts.xy, w, soft), inside(x, cuts.zw, w, soft)), max(inside(x, more.xy, w, soft), inside(x, more.zw, w, soft))); }
float capsule(vec2 p, float from, float to, float r) { return length(vec2(p.x - clamp(p.x, min(from + r, to), max(from + r, to - r)), p.y)) - r; }
vec4 over(vec4 a, vec4 b) { return a + b * (1. - a.a); }
// The line itself, without its head: "p" in pixels from its left end and its middle.
vec4 line(vec2 p, float w, float x, float thick) {
  float hair = gone(p.x, w, 1.), r = thick * mix(1., 0.36, hair);
  float whole = 1. - clamp(capsule(p, 0., w, r) + 0.5, 0., 1.);
  vec4 o = rest * whole * mix(1., 0.8, hair);
  // What lies between the head and the pointer is where a press would lead.
  float a = min(x, lead * w), b = max(x, lead * w); o = over(rest * 0.9 * seen * whole * step(a, p.x) * (1. - clamp(p.x - b + 0.5, 0., 1.)), o);
  // The song moves this end about one pixel a second. Cut off within one pixel it stands, then jumps; let out over a few, and evenly,
  // it glides. Under the pointer the head covers the end, there it may be short.
  float tip = mix(4.5, 1., max(hot, step(0.1, knob)));
  float body = 1. - clamp(capsule(p, 0., w, r) + 0.5, 0., 1.), done = body * clamp((x + tip * 0.5 - p.x) / tip, 0., 1.) * smoothstep(0., 2., x) * mix(1., 0.6, hair);
  // A little deeper at its beginning, a little lighter where the song is now.
  vec3 paint = red.rgb * mix(0.86, 1., smoothstep(0., 90., p.x)); paint = mix(paint, vec3(1.), 0.34 * smoothstep(-46., 0., p.x - x) * (1. - hot * 0.6));
  return over(vec4(paint, 1.) * done, o);
}
void main() {
  vec2 p = vec2(qt_TexCoord0.x * box.x - 16., (qt_TexCoord0.y - 0.5) * box.y); float w = box.x - 32., x = part * w, thick = mix(mix(1.75, 3., hot), 4., held);
  vec2 q = p - vec2(x, 0.);
  // The head: a round one; held it grows and the line with it, pulled fast it is drawn out a little. One plain body on purpose: a rim of
  // glass is one dot wide at this size, and on an ordinary display it falls into steps.
  float big = max(knob, 7. * hot) * mix(1., 1.36, held), wide = min(abs(pull), 5.) * 0.9 * held, d = length(vec2(max(abs(q.x) - wide, 0.), q.y)) - big;
  vec4 o = line(p, w, x, thick);
  // The light at the end of what has passed.
  float far = length(q * vec2(q.x > 0. ? 1. : 0.55, 1.));
  o += vec4(red.rgb * 0.9, 0.25) * exp(-far * far / 34.) * glow * (1. - hot) * (1. - o.a * 0.6) * smoothstep(0., 12., x);
  if (big > 0.1) {
    float shade = exp(-max(length(vec2(max(abs(q.x) - wide, 0.), q.y - 1.5)) - big, 0.) * 0.42) * (0.30 + 0.10 * held) * max(hot, step(0.1, knob)) * clamp((box.y * 0.5 - abs(p.y)) / 5., 0., 1.);
    o = over(vec4(0., 0., 0., shade), o);
    o = over(head * clamp(0.5 - d / 1.4, 0., 1.), o);
  }
  fragColor = o * qt_Opacity;
}
