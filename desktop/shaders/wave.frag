#version 440
// The sound of a file, read from its picture: a dot for each hundredth of a second, row after row.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float from; float to; float bins; float rows; float gain; vec2 box; float rise; float fall; vec4 ink; };
layout(binding = 1) uniform sampler2D src;
float loud(float n) { n = mod(floor(n), bins); return texture(src, vec2((mod(n, 4096.) + 0.5) / 4096., (floor(n / 4096.) + 0.5) / rows)).r; }
void main() {
  float at = mix(from, to, qt_TexCoord0.x), wide = (to - from) / box.x, top = 0.;
  if (wide > 1.) for (int n = 0; n < 10; n++) top = max(top, loud(at + wide * float(n) * 0.1) * (n == 0 ? 1. : 0.96));
  else top = mix(loud(at), loud(at + 1.), fract(at));
  float x = qt_TexCoord0.x * box.x;
  float level = top * top * gain;
  if (rise > 0.) level *= clamp(x / rise, 0., 1.);
  if (fall > 0.) level *= clamp((box.x - x) / fall, 0., 1.);
  float y = abs(qt_TexCoord0.y - 0.5) * box.y, tall = max(0.6, sqrt(clamp(level, 0., 1.)) * box.y * 0.47);
  float a = smoothstep(tall + 0.7, tall - 0.7, y);
  fragColor = ink * a * (0.62 + 0.38 * top) * qt_Opacity;
}
