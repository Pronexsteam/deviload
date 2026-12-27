#version 440
// Words over a video: the colour (or two), the edge, the shadow and the glow are all drawn from the bare white letters.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float wide; vec2 box; vec4 ink; vec4 low; vec4 edge; vec4 glow; float shade; float unit; float mist; float detail; };
layout(binding = 1) uniform sampler2D src;
float a(vec2 q) { return texture(src, q / box).a; }
float far(vec2 q, float r) { float sum = 0., all_ = 0., lod = max(0., log2(r * detail / 3.5)); for (int n = 0; n < 24; n++) { float f = sqrt((float(n) + 0.5) / 24.), t = float(n) * 2.39996, w = exp(-f * f * 1.8); sum += textureLod(src, (q + vec2(cos(t), sin(t)) * f * r) / box, lod).a * w; all_ += w; } return sum / all_; }
void main() {
  vec2 q = qt_TexCoord0 * box;
  vec4 t = texture(src, qt_TexCoord0);
  if (mist > 0.001) { float r = mist * unit * 0.5, lod = max(0., log2(r * detail / 4.)); t = vec4(0.); for (int n = 0; n < 32; n++) { float f = sqrt((float(n) + 0.5) / 32.) * r, k = float(n) * 2.39996; t += textureLod(src, (q + vec2(cos(k), sin(k)) * f) / box, lod); } t /= 32.; }
  // A picture among the letters keeps its own colours.
  float own = t.a > 0.01 ? 1. - smoothstep(0.86, 0.99, min(min(t.r, t.g), t.b) / t.a) : 0.;
  vec4 tone = mix(ink, low, smoothstep(0.28, 0.72, fract((q.y - unit * 0.1) / (unit * 1.17))));
  vec4 face = mix(tone * t.a, t, own);
  vec4 o = vec4(0.);
  if (shade > 0.) { float d = far(q - vec2(0., unit * 0.05), unit * 0.13) * shade * 1.5; o = vec4(0., 0., 0., clamp(d, 0., 1.)); }
  if (glow.a > 0.) { float near = far(q, unit * 0.16), wide_ = far(q, unit * 0.55); o += vec4(glow.rgb, 0.45) * clamp(near * 1.25 + wide_ * 1.1, 0., 1.4) * glow.a; }
  if (wide > 0.) {
    float r = wide * unit, e = t.a, blur = 0.6 / detail;
    for (int n = 0; n < 32; n++) { float k = float(n) * 0.19635; vec2 d = vec2(cos(k), sin(k)); e = max(e, max(a(q + d * r), a(q + d * r * 0.55))); }
    e *= 1. - mist * 0.8;
    if (ink.a < 0.01) e *= 1. - t.a;      // only the outline
    o = edge * e + o * (1. - edge.a * e);
  }
  o = face + o * (1. - face.a);
  fragColor = o * qt_Opacity;
}
