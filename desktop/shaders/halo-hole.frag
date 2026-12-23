#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
layout(binding = 1) uniform sampler2D shape;
// Fire on the disc of a black hole. Where each ray meets it was worked out beforehand (scenes/hole.py): the picture holds
// for both meetings the distance, the angle and how much the speed there brightens the light.
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float ring(vec2 p, float n) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); float y = mod(i.y, n), z = mod(i.y + 1., n);
  return mix(mix(hash(vec2(i.x, y)), hash(vec2(i.x + 1., y)), f.x), mix(hash(vec2(i.x, z)), hash(vec2(i.x + 1., z)), f.x), f.y);
}
// Threads thinner than a dot of the screen ("fine" is what one dot covers) melt into their middle tone, else they are beads.
float gas(float r, float turn, float seed, float fine) { return ring(vec2(r * 9. + seed, turn * 9.), 9.) * 0.62 + mix(0.5, ring(vec2(r * 21. + seed, turn * 17.), 17.), smoothstep(0.60, 0.25, fine * 21.)) * 0.38; }
vec4 fire(vec2 uv, float row) {
  uv = clamp(uv, 0.002, 0.998); vec2 at = (uv + vec2(0., row)) * 0.5, dot3 = fwidth(at) * 3.; vec4 one = texture(shape, at), two = texture(shape, (uv + vec2(1., row)) * 0.5);
  // The side that flies toward us is brighter, but the picture stays in balance.
  float x = one.r, r = 2.75 + x * 2.75, turn = atan(one.b - 0.5, one.g - 0.5) / 6.28318, g = mix(1., two.r * 2., 0.42), pace = 0.16 * pow(2.75 / r, 1.5), 
    fine = length(max(abs(vec2(texture(shape, at + vec2(dot3.x, 0.)).r, texture(shape, at + vec2(0., dot3.y)).r) - x), abs(vec2(texture(shape, at - vec2(dot3.x, 0.)).r, texture(shape, at - vec2(0., dot3.y)).r) - x))) * 2.75 / 3.;
  // The inner gas runs ahead of the outer; two copies take turns, so it never winds itself up into a blur.
  float t = time / 16., p1 = fract(t), p2 = fract(t + 0.5), k = abs(p1 * 2. - 1.);
  float v = mix(gas(r, turn - pace * 16. * (p1 - 0.5), floor(t) * 3.7, fine), gas(r, turn - pace * 16. * (p2 - 0.5), floor(t + 0.5) * 5.1 + 40., fine), k);
  v = 0.16 + 2.1 * pow(v, 2.4) * 2.2; float heat = exp(-x * 2.6) * smoothstep(0., 0.05, x) * smoothstep(0.92, 0.18, x);
  // Where the whole disc is bent into less than two dots, it is one even thread, drawn below.
  float light = v * heat * pow(g, 1.7) * smoothstep(0.35, 0.65, two.g) * (1.5 + beat * 1.1) * smoothstep(0.80, 0.30, fine);
  vec3 c = mix(b.rgb * 0.9, accent.rgb, clamp(g * 0.9 - x * 0.9 + 0.25, 0., 1.)); c = mix(c, vec3(1., 0.93, 0.82), smoothstep(0.5, 2.2, light) * 0.85);
  return vec4(c * light, clamp(light * 0.9, 0., 1.));
}
void main() {
  vec2 uv = qt_TexCoord0, p = uv * 2. - 1.; float r = length(p);
  vec4 near = fire(uv, 0.), back = fire(uv, 1.); vec3 c = near.rgb + back.rgb * (1. - near.a * 0.65) * 1.1;
  c += accent.rgb * exp(-abs(r - hole * 1.02) * 7.) * step(hole, r) * 0.05 * (1. + beat * 2.); float thread = (r - hole * 1.02) / fwidth(p.x); c += accent.rgb * exp(-thread * thread * 0.36) * (0.20 + 0.18 * beat); c = (1. - exp(-c * 1.05)) * 0.90; float edge = smoothstep(1.02, 0.86, r);
  fragColor = vec4(c, clamp(max(c.r, max(near.a, back.a)), 0., 1.) * 0.92) * edge * qt_Opacity;
}
