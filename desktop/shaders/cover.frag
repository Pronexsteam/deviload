#version 440
// A cover with round corners that can swell into a planet: ball 0 is a flat sleeve, 1 a lit sphere.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix; float qt_Opacity; float radius; float ball; float lit; float mirror; float rim; vec2 box; vec2 lean; vec4 accent; vec2 art; float disc; float spin; float alive; vec4 glow; float bars; float shade; float seen; vec4 tone;
};
layout(binding = 1) uniform sampler2D src;
layout(binding = 2) uniform sampler2D film;
void main() {
  // Two pixels around are left free for the soft edge.
  vec2 half_ = box * 0.5 - 2.;
  vec2 px = qt_TexCoord0 * box - box * 0.5;
  vec2 q = abs(px) - half_ + radius;
  float edge = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius;
  float soft = max(fwidth(edge), 0.5);
  float inside = 1. - smoothstep(-soft * 0.5, soft * 0.5, edge);
  if (inside <= 0.) { fragColor = vec4(0.); return; }
  vec2 p = px / half_;
  if (mirror > 0.5) p.y = -p.y;
  vec2 crop = half_ / max(half_.x, half_.y);
  float r = min(length(p), 1.), z = sqrt(1. - r * r);
  // The middle of a ball is nearer than its edge, so it slides farther: that is what makes it round when it leans.
  vec2 round_ = p * (0.80 + 0.06 * r * r + 0.14 * (1. - z)) + lean * (0.05 + 0.17 * z);
  // As a record's label it stays flat and turns.
  if (disc > 0.5) { float s = sin(spin), k = cos(spin); round_ = mat2(k, s, -s, k) * p; }
  // The picture fills its place and loses only what sticks out: a film in a wide frame is seen whole.
  float place = half_.x / half_.y, own = art.x > 0. && art.y > 0. ? art.x / art.y : 1.;
  vec2 fit = mix(own > place ? vec2(place / own, 1.) : vec2(1., own / place), min(vec2(1. / own, own), vec2(1.)), step(0.001, ball));
  vec2 uv = mix(p, round_, ball) * 0.5 + 0.5;
  // The moving picture lies in the middle of a square sheet.
  vec2 moving = clamp(mix(p * crop, round_, ball) * 0.5 + 0.5, 0.004, 0.996);
  uv = (uv - 0.5) * vec2(fit.x, fit.y * bars) + 0.5;
  vec3 c = texture(src, clamp(uv, 0.002, 0.998), mirror > 0.5 ? -0.5 + 5. * qt_TexCoord0.y : -0.6).rgb;
  if (alive > 0.) c = mix(c, texture(film, moving).rgb, alive);
  // Before its picture is there, the cover is a plain tone, a little lighter where the light comes from.
  if (seen < 1.) c = mix(tone.rgb * (1.18 - 0.30 * qt_TexCoord0.y - 0.10 * qt_TexCoord0.x), c, seen);
  // A whole ball is lit as a body is, in the light's own measure and not in the screen's: one wide soft lamp in front at the upper
  // left, almost nothing on the far side, and a thin breath of air at the edge, where the corona behind it shines through.
  vec3 globe = c;
  if (ball > 0.) {
    vec3 n = vec3(p, z), sun = normalize(vec3(-0.50 + lean.x * 0.9, -0.60 + lean.y * 0.9, 0.62)), full = c * c * (0.68 + 0.32 * c);
    float day = smoothstep(-0.42, 0.62, dot(n, sun)), side = dot(n.xy, normalize(sun.xy));
    globe = full * mix(glow.rgb * glow.rgb * shade + 0.012, vec3(0.90), day * day * (3. - 2. * day)) * (1. - 0.45 * pow(1. - z, 1.6));
    float whole = ball * ball * ball * ball;
    globe += mix(vec3(1., 0.96, 0.92), glow.rgb, 0.25) * pow(1. - z, 7.) * (0.06 + 0.70 * smoothstep(-0.6, 1., side)) * whole;
    globe = pow(globe, vec3(1. / 2.2));
    if (disc > 0.5) globe = mix(c * (0.86 + 0.20 * pow(abs(cos(atan(p.y, p.x) - 0.9)), 8.)), vec3(0.03), smoothstep(0.052, 0.040, r) + smoothstep(0.985, 1., r) * 0.5);
  }
  // A sleeve turns its face half away from the light: it is brighter toward the planet, falls into the dark on the far side, and its
  // near edge, which is card and has a thickness, catches a thread of the corona.
  float toward = clamp(0.5 + 0.5 * p.x * lit, 0., 1.), near = abs(lit);
  vec3 flat_ = c * mix(1., mix(0.50, 1.04, smoothstep(0., 1., toward)), near);
  flat_ += rim * vec3(1., 0.97, 0.94) * smoothstep(-1.5, -0.5, edge) * mix(0.10 * (1. - dot(c, vec3(0.3, 0.59, 0.11))), 0.42 * smoothstep(0.80, 1., toward) + 0.02, near);
  c = mix(flat_, globe, ball);
  float a = inside;
  if (mirror > 0.5) a *= 0.30 * pow(1. - min(qt_TexCoord0.y / (mirror > 1.5 ? 0.31 : 0.62), 1.), 1.7);
  fragColor = vec4(c, 1.) * a * qt_Opacity;
}
