#version 440
// A cover with round corners that can swell into a planet: ball 0 is a flat sleeve, 1 a lit sphere.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix; float qt_Opacity; float radius; float ball; float lit; float mirror; float rim; vec2 box; vec2 lean; vec4 accent; vec2 art; float disc; float spin; float alive;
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
  vec2 round_ = p * (0.80 + 0.13 * r * r) + lean * (0.05 + 0.17 * z);
  // As a record's label it stays flat and turns.
  if (disc > 0.5) { float s = sin(spin), k = cos(spin); round_ = mat2(k, s, -s, k) * p; }
  vec2 uv = mix(p * crop, round_, ball) * 0.5 + 0.5;
  // A wide picture (a video) fills the place and loses its sides.
  vec2 fit = art.x > 0. && art.y > 0. ? min(art.yx / art, vec2(1.)) : vec2(1.);
  vec2 moving = clamp(uv, 0.004, 0.996);
  uv = (uv - 0.5) * fit + 0.5;
  vec3 c = texture(src, clamp(uv, 0.002, 0.998)).rgb;
  if (alive > 0.) c = mix(c, texture(film, moving).rgb, alive);
  vec3 n = vec3(p, z);
  vec3 sun = normalize(vec3(-0.46 + lean.x * 0.9, -0.52 + lean.y * 0.9, 0.78));
  float day = smoothstep(-0.12, 0.92, dot(n, sun));
  vec3 night = c * mix(vec3(0.12), accent.rgb, 0.12);
  vec3 globe = mix(night, c * 1.1, day);
  float shine = pow(max(dot(reflect(-sun, n), vec3(0., 0., 1.)), 0.), 14.);
  globe += vec3(1., 0.93, 0.95) * shine * 0.20;
  // Only a whole ball has air around it: on its way it is still a sleeve with corners.
  float whole = ball * ball * ball * ball;
  float air = pow(1. - z, 2.6) * whole;
  globe += accent.rgb * air * 0.6 + vec3(1., 0.85, 0.88) * smoothstep(0.972, 0.995, r) * 0.75 * whole;
  if (disc > 0.5) globe = mix(c * (0.86 + 0.20 * pow(abs(cos(atan(p.y, p.x) - 0.9)), 8.)), vec3(0.03), smoothstep(0.052, 0.040, r) + smoothstep(0.985, 1., r) * 0.5);
  // A sleeve is lit by the corona from the side that looks at it.
  float toward = clamp(0.5 + 0.5 * p.x * lit, 0., 1.);
  vec3 flat_ = mix(c * 0.9, accent.rgb, toward * toward * abs(lit) * 0.42);
  flat_ += rim * vec3(1.) * smoothstep(-2.2, -0.6, edge) * 0.32;
  c = mix(flat_, globe, ball);
  float a = inside;
  if (mirror > 0.5) a *= 0.36 * pow(1. - min(qt_TexCoord0.y / (mirror > 1.5 ? 0.31 : 0.8), 1.), 1.4);
  fragColor = vec4(c, 1.) * a * qt_Opacity;
}
