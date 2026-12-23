#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
layout(binding = 1) uniform sampler2D shape;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// Under water: the sunlit surface seen from beneath, its light coming down in shafts (scenes/water.py).
float net(vec2 p, float lod) { return min(textureLod(shape, p + time * vec2(0.010, 0.006), lod).r, textureLod(shape, p * 1.13 - time * vec2(0.008, 0.011) + 0.3, lod).g); }
void main() {
  float wide = box.x / box.y; vec2 p = vec2(qt_TexCoord0.x * wide, qt_TexCoord0.y), sun = vec2(wide * 0.66 - lean.x * 0.05, -0.42); float down = p.y;
  vec3 o = mix(vec3(0.010, 0.120, 0.170), vec3(0.001, 0.012, 0.026), pow(clamp(down * 1.05, 0., 1.), 0.55)); o += vec3(0.03, 0.17, 0.20) * exp(-length((p - vec2(sun.x, -0.12)) * vec2(0.85, 1.7)) * 2.6);
  // The surface: a ceiling that runs away from us.
  float z = 0.17 / (down + 0.10); vec2 top = vec2((p.x - sun.x) * z * 0.62, z * 1.05) + lean * 0.02; float web = net(top, clamp(log2(z * z * 1.4 + 1.) + 0.4, 0., 6.)); o += a.rgb * web * web * smoothstep(0.42, 0., down) * 0.85 * (1. + beat * 0.5);
  // The shafts: the same net, drawn out along the light.
  vec2 s = p - sun; float ang = s.x / s.y; float shaft = textureLod(shape, vec2(ang * 0.62 + time * 0.0025, time * 0.0055), 5.2).r * textureLod(shape, vec2(ang * 1.25 - time * 0.003, 0.4 - time * 0.007), 4.6).g;
  o += a.rgb * vec3(0.55, 0.95, 1.) * shaft * 1.7 * exp(-down * 2.1) * smoothstep(1.7, 0., abs(ang)) * (1. + beat * 0.5);
  vec2 q = p * 26. + vec2(sin(time * 0.1) * 1.5, -time * 0.10) + lean * 1.6, id = floor(q); float seed = hash(id); if (seed > 0.90) o += a.rgb * smoothstep(0.075, 0., length(fract(q) - 0.5 + 0.25 * vec2(sin(time * 0.4 + seed * 30.), cos(time * 0.3 + seed * 20.)))) * 0.16 * (1. - down);
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
