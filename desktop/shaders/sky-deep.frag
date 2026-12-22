#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; };
layout(binding = 1) uniform sampler2D shape;
layout(binding = 2) uniform sampler2D more;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// Under water: the sunlit surface seen from beneath, its light coming down in shafts (scenes/water.py), jellyfish far off (scenes/land.py).
float net(vec2 p, float lod) { return min(textureLod(shape, p + time * vec2(0.010, 0.006), lod).r, textureLod(shape, p * 1.13 - time * vec2(0.008, 0.011) + 0.3, lod).g); }
float jelly(vec2 p, float big, float lod, float phase) {
  p /= big; float beat_ = sin(time * 0.9 + phase), y = p.y + 0.72, below = smoothstep(0.25, 1.9, y); p.x += sin(y * 3.2 - time * 0.9 + phase) * 0.10 * below; p.x /= 1. + 0.07 * beat_ * (1. - below * 0.7); y *= 1. + 0.035 * beat_ * (1. - below);
  vec2 uv = vec2(p.x * 0.5 + 0.5, y * 0.25 + 0.02); return uv.x < 0.02 || uv.x > 0.98 || uv.y < 0.02 || uv.y > 0.98 ? 0. : textureLod(more, uv, lod).r;
}
void main() {
  float wide = box.x / box.y; vec2 p = vec2(qt_TexCoord0.x * wide, qt_TexCoord0.y), sun = vec2(wide * 0.66 - lean.x * 0.05, -0.42); float down = p.y;
  vec3 o = mix(vec3(0.010, 0.120, 0.170), vec3(0.001, 0.012, 0.026), pow(clamp(down * 1.05, 0., 1.), 0.55)); o += vec3(0.03, 0.17, 0.20) * exp(-length((p - vec2(sun.x, -0.12)) * vec2(0.85, 1.7)) * 2.6);
  // The surface: a ceiling that runs away from us.
  float z = 0.17 / (down + 0.10); vec2 top = vec2((p.x - sun.x) * z * 0.62, z * 1.05) + lean * 0.02; float web = net(top, clamp(log2(z * z * 1.4 + 1.) + 0.4, 0., 6.)); o += a.rgb * web * web * smoothstep(0.42, 0., down) * 1.25 * (1. + beat * 0.5);
  // The shafts: the same net, drawn out along the light.
  vec2 s = p - sun; float ang = s.x / s.y; float shaft = textureLod(shape, vec2(ang * 0.62 + time * 0.0025, time * 0.0055), 4.2).r * textureLod(shape, vec2(ang * 1.25 - time * 0.003, 0.4 - time * 0.007), 3.4).g;
  o += a.rgb * vec3(0.55, 0.95, 1.) * shaft * 3.1 * exp(-down * 2.1) * smoothstep(1.7, 0., abs(ang)) * (1. + beat * 0.5);
  vec2 j1 = vec2(mod(time * 0.0075 + 0.62, 1.4) * wide - 0.2 * wide, 0.40 + 0.03 * sin(time * 0.15)) - lean * 0.05, j2 = vec2(1.15 * wide - mod(time * 0.005 + 0.10, 1.3) * wide, 0.62 + 0.025 * sin(time * 0.13 + 2.)) - lean * 0.03, j3 = vec2(mod(time * 0.004 + 0.30, 1.3) * wide - 0.15 * wide, 0.27) - lean * 0.015;
  vec3 skin = mix(a.rgb, c.rgb, 0.45); o += skin * (jelly(p - j1, 0.105, 1.2, 0.) * 0.34 + jelly(p - j2, 0.062, 2., 2.) * 0.20 + jelly(p - j3, 0.036, 2.6, 4.) * 0.12) * (1. + beat * 0.7);
  vec2 q = p * 26. + vec2(sin(time * 0.1) * 1.5, -time * 0.10) + lean * 1.6, id = floor(q); float seed = hash(id); if (seed > 0.90) o += a.rgb * smoothstep(0.075, 0., length(fract(q) - 0.5 + 0.25 * vec2(sin(time * 0.4 + seed * 30.), cos(time * 0.3 + seed * 20.)))) * 0.16 * (1. - down);
  o += (hash(gl_FragCoord.xy + fract(time)) - 0.5) / 160.; fragColor = vec4(o, 1.) * qt_Opacity;
}
