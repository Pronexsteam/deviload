#version 440
// One clip in the frame of the project: turned, mirrored, fitted and coloured with the same sums as the saved video.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix; float qt_Opacity; float fit; vec2 box; vec2 film; float turn; float mirror; float brightness; float contrast; float saturation; float warmth; float shade; float zoom; vec2 shift;
};
layout(binding = 1) uniform sampler2D src;
layout(binding = 2) uniform sampler2D tiny;
vec3 colour(vec3 c) {
  float y = dot(c, vec3(0.2126, 0.7152, 0.0722)), cb = (c.b - y) * saturation, cr = (c.r - y) * saturation;
  // The encoder counts brightness from 16 to 235, and turns it round the middle of 0 to 255.
  y = ((16. + 219. * y) / 255. - 0.5) * contrast + 0.5 + brightness;
  y = clamp((y * 255. - 16.) / 219., 0., 1.);
  vec3 o = clamp(vec3(y + cr, y - 0.10092 * cb - 0.29725 * cr, y + cb), 0., 1.);
  return clamp(o * vec3(1. + 0.2 * warmth, 1., 1. - 0.2 * warmth), 0., 1.);
}
// From the frame to the film: the mirror was the last thing done, so it is undone first.
vec2 back(vec2 p, vec2 size) {
  vec2 q = p / size;
  if (mirror > 0.5) q.x = -q.x;
  if (turn > 2.5) q = vec2(-q.y, q.x); else if (turn > 1.5) q = -q; else if (turn > 0.5) q = vec2(q.y, -q.x);
  return q + 0.5;
}
void main() {
  vec2 p = (qt_TexCoord0 - 0.5) * box, shape = mod(turn, 2.) > 0.5 ? film.yx : film;
  vec2 many = box / shape;
  float inside_ = min(many.x, many.y), over = max(many.x, many.y);
  // The camera: nearer and aside. The blurred edges behind the film stay where they are.
  vec2 uv = back(p / max(zoom, 0.01) + shift * box, shape * (fit > 0.5 && fit < 1.5 ? over : inside_));
  vec3 c = vec3(0.);
  if (all(greaterThanEqual(uv, vec2(0.))) && all(lessThanEqual(uv, vec2(1.)))) c = colour(texture(src, uv).rgb);
  else if (fit > 1.5) {
    vec2 near = back(p, shape * over);
    vec3 sum = vec3(0.);
    float all_ = 0.;
    for (int x = -3; x <= 3; x++) for (int y = -3; y <= 3; y++) { float w = exp(-float(x * x + y * y) / 5.); sum += texture(tiny, clamp(near + vec2(x, y) * vec2(0.012, 0.021), 0.01, 0.99)).rgb * w; all_ += w; }
    c = colour(sum / all_);
  }
  fragColor = vec4(c * (1. - shade), 1.) * qt_Opacity;
}
