#version 440
// The dark hall round the screen: the light of the film falls on the walls and lies on the floor.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float power; float radius; vec2 box; vec4 screen; vec4 base; };
layout(binding = 1) uniform sampler2D film;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void main() {
  vec2 p = qt_TexCoord0 * box, low = screen.xy, size = screen.zw, high = low + size;
  vec2 q = clamp(p, low, high);
  float d = distance(p, q);
  // The hall itself: a little lighter above, a floor that begins under the screen.
  vec3 c = base.rgb * (0.55 + 0.45 * (1. - qt_TexCoord0.y));
  vec2 uv = (q - low) / size;
  float wide = 0.10 + min(d / 620., 1.) * 0.42;
  vec3 sum = vec3(0.); float all = 0.;
  // The farther the wall, the wider the part of the picture that lights it.
  for (int n = 0; n < 14; n++) {
    float turn = float(n) * 2.39996, far = sqrt((float(n) + 0.5) / 14.);
    vec2 at = clamp(uv + vec2(cos(turn) * 0.62, sin(turn)) * far * wide, 0.03, 0.97);
    float weight = 1. - far * 0.55;
    sum += texture(film, at).rgb * weight; all += weight;
  }
  vec3 light = sum / all;
  float grey = dot(light, vec3(0.3, 0.59, 0.11));
  light = mix(vec3(grey), light, 1.35);
  float under = step(high.y, p.y);
  float fall = exp(-d / 210.) * 0.50 + exp(-d / 60.) * 0.20;
  c += light * fall * power * mix(1., 1.12, under);
  // On the floor lies the picture itself, turned over and soft.
  if (p.y > high.y && p.x > low.x - 60. && p.x < high.x + 60.) {
    float deep = (p.y - high.y) / size.y;
    vec2 lie = vec2((p.x - low.x) / size.x, 1. - deep * 1.25);
    vec3 seen = vec3(0.);
    for (int n = -2; n <= 2; n++) seen += texture(film, clamp(lie + vec2(float(n) * (0.006 + deep * 0.05), float(n * n - 2) * deep * 0.04), 0.02, 0.98)).rgb;
    float side = smoothstep(low.x - 60., low.x + 30., p.x) * (1. - smoothstep(high.x - 30., high.x + 60., p.x));
    c += seen / 5. * 0.20 * power * side * exp(-deep * 7.);
  }
  // A thin shade under the edge lifts the screen from the wall.
  c *= 1. - 0.35 * exp(-d / 7.);
  c += (hash(p) - 0.5) / 255. * 1.6;
  fragColor = vec4(max(c, 0.), 1.) * qt_Opacity;
}
