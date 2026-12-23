#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; vec2 box; float radius; float bins; float rows; vec4 a; vec4 b; };
layout(binding = 1) uniform sampler2D src;
// A record cut from the song itself: from the edge inward every groove lies where its second is, and a loud one scatters more light,
// as on a real one. So its quiet beginning, its choruses and its end are seen.
float loud(float at, float wide) {
  float sum = 0.; for (int n = 0; n < 28; n++) { float k = floor(clamp(at + (float(n) / 28. - 0.5) * wide, 0., bins - 1.)); float v = textureLod(src, vec2((mod(k, 4096.) + 0.5) / 4096., (floor(k / 4096.) + 0.5) / rows), 0.).r; sum += v * v; }
  return sum / 28.;
}
void main() {
  vec2 p = qt_TexCoord0 * box, q = abs(p - box * 0.5) - box * 0.5 + radius; float edge = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius, inside = 1. - smoothstep(-0.7, 0.4, edge);
  vec3 one = pow(a.rgb, vec3(2.4)), two = pow(b.rgb, vec3(2.4)); vec2 u = p / box;
  // The wall: the song's colour from the upper left, its neighbour in the far corner.
  vec3 o = one * 0.62 * exp(-dot(u - vec2(0.05, 0.), (u - vec2(0.05, 0.)) * vec2(0.9, 1.5)) * 1.5) + two * 0.34 * exp(-dot(u - vec2(1.), (u - vec2(1.)) * vec2(1.2, 1.6)) * 2.) + 0.004;
  float R = min(box.y * 0.80, box.x * 0.60), px = 1. / R; vec2 d = (p - vec2(box.x - R * 0.86, box.y - R * 0.66)) / R; float r = length(d), t = atan(d.y, d.x);
  // Its shadow falls away from the light.
  float dark = smoothstep(1.16, 0.90, length(d - vec2(0.05, 0.08))); o *= 1. - 0.75 * dark;
  float part = clamp((0.975 - r) / (0.975 - 0.40), 0., 1.), v = bins > 1. ? loud(part * bins, bins * px / 0.575 * 2.6) : 0.25;
  float cut = smoothstep(0.985, 0.975, r) * smoothstep(0.385, 0.40, r), fan = abs(cos(t - 0.86)), shine = pow(fan, mix(30., 9., v)) + 0.35 * pow(abs(cos(t + 0.55)), mix(60., 12., v));
  vec3 disc = vec3(0.0035) + mix(vec3(1., 0.95, 0.88), one * 3., 0.6) * (shine * (0.012 + 0.22 * v * v) + 0.014 * v) * cut + vec3(0.05) * smoothstep(0.012, 0., abs(r - 0.985)) * (0.4 + 0.6 * fan);
  vec3 paper = mix(one * 1.25 + 0.03, two * 1.2 + 0.03, smoothstep(-0.36, 0.36, d.y + d.x * 0.4)) * (0.9 - 0.2 * r);
  disc = mix(disc, paper, smoothstep(0.36 + px, 0.36 - px, r)); disc = mix(disc, vec3(0.004), smoothstep(0.030 + px, 0.030 - px, r));
  o = mix(o, disc, smoothstep(1. + px, 1. - px, r));
  o = pow(o, vec3(1. / 2.2)); o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * inside * qt_Opacity;
}
