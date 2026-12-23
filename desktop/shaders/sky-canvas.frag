#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float alive; float open; float swap; float bass; float mid; float air; vec2 box; vec2 lean; };
layout(binding = 1) uniform sampler2D src;
layout(binding = 2) uniform sampler2D film;
layout(binding = 3) uniform sampler2D other;
const float SIDE = 12.;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
// A cover of 12 dots read through a round curve: no dots and no grain are left, only its light.
vec3 soft(sampler2D s, vec2 uv) {
  uv = abs(mod(uv + 1., 2.) - 1.) * (SIDE - 4.) / SIDE + 2. / SIDE;
  vec2 q = uv * SIDE - 0.5, i = floor(q), f = q - i, g = 1. - f;
  vec2 w0 = g * g * g / 6., w1 = (4. - 6. * f * f + 3. * f * f * f) / 6., w3 = f * f * f / 6., w2 = 1. - w0 - w1 - w3;
  vec2 g0 = w0 + w1, g1 = w2 + w3, h0 = (i - 0.5 + w1 / g0) / SIDE, h1 = (i + 1.5 + w3 / g1) / SIDE;
  return (texture(s, vec2(h0.x, h0.y)).rgb * g0.x + texture(s, vec2(h1.x, h0.y)).rgb * g1.x) * g0.y + (texture(s, vec2(h0.x, h1.y)).rgb * g0.x + texture(s, vec2(h1.x, h1.y)).rgb * g1.x) * g1.y;
}
vec3 light(vec2 uv) { return swap <= 0. ? soft(src, uv) : swap >= 1. ? soft(other, uv) : mix(soft(src, uv), soft(other, uv), swap); }
// Dark and dull covers shine too: their hue is kept, their greyness is not.
vec3 clean(vec3 c) {
  float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
  c = max(vec3(0.), mix(vec3(l), c, 1.75));
  // What is grey gives no light of its own: next to a colour it would only look like dirt. So most of the white is taken out of it.
  float most = max(c.r, max(c.g, c.b)), least = min(c.r, min(c.g, c.b)), full = (most - least) / max(most, 0.001);
  c -= least * 0.62 * smoothstep(0.08, 0.40, full);
  return c * (0.62 / (0.30 + l)) * mix(0.34, 1., smoothstep(0.05, 0.55, full));
}
mat2 turn(float a) { float s = sin(a), c = cos(a); return mat2(c, -s, s, c); }
void main() {
  float wide = box.x / box.y, t = time * 0.045;
  vec2 v = qt_TexCoord0, p = (v - 0.5) * (wide > 1. ? vec2(1., 1. / wide) : vec2(wide, 1.)) + lean * 0.035;
  // The cover is poured: two currents bend it, and it is turned slowly under them.
  vec2 q = p * (1. - 0.05 * bass);
  q += 0.17 * vec2(sin(q.y * 4.1 + t * 3.1), cos(q.x * 3.7 - t * 2.6));
  q += 0.09 * vec2(sin(q.y * 7.3 - t * 4.3 + 1.7), cos(q.x * 6.9 + t * 3.7 + 0.6));
  vec3 one = clean(light(turn(t * 0.9) * q * 0.62 + 0.5)), two = clean(light(turn(2.1 - t * 0.7) * q * 0.80 + 0.5));
  float veil = smoothstep(-0.55, 0.55, sin(q.x * 5.2 + t * 2.3) * cos(q.y * 6.1 - t * 1.9));
  vec3 o = mix(one, two, veil);
  // Where the light comes from: bass from the floor, the voice from the sides, cymbals from above.
  float x = v.x - 0.5 + lean.x * 0.05, floor_ = exp(-(1. - v.y) * 3.4) * (0.65 + 0.35 * cos(x * 3.)), sides = exp(-(0.5 - abs(x)) * 5.) * exp(-pow((v.y - 0.5) * 1.7, 2.)), top = exp(-v.y * 5.) * (0.5 + 0.5 * cos(x * 7. + t * 5.));
  float shine = 0.30 + 0.20 * exp(-dot(p - vec2(0.16, -0.10), p - vec2(0.16, -0.10)) * 7.) + floor_ * (0.10 + 0.55 * max(bass, beat * 0.9)) + sides * (0.05 + 0.50 * mid) + top * (0.05 + 0.55 * air);
  o *= shine;
  if (alive > 0.) {
    vec2 m = (v - 0.5) * (wide > 1. ? vec2(1., 1. / wide) : vec2(wide, 1.)) * (0.93 - 0.012 * beat) + 0.5 + lean * 0.03;
    vec3 seen = texture(film, clamp(m, 0.002, 0.998)).rgb; float l = dot(seen, vec3(0.2126, 0.7152, 0.0722));
    seen *= mix(0.50, 0.80, open) / (1. + 1.15 * l); seen *= 1. - 0.34 * smoothstep(0.62, 0.12, v.x) - 0.30 * smoothstep(0.55, 1., v.y);
    o = mix(o, seen + o * floor_ * bass * 0.35, alive);
  }
  // Every word over it must be read: what is light is held down, and quieter behind the pages than on the first one.
  float lum = dot(o, vec3(0.2126, 0.7152, 0.0722));
  o *= mix(mix(0.88, 1.15, open), 1., alive) / (1. + 1.7 * lum * (1. - alive));
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
