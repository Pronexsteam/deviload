#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; vec2 sun; float eye; };
layout(binding = 1) uniform sampler2D shape;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
// A still sea of black oil (scenes/oil.py): lamps glide over its slow swell, and the bass sends rings across it from the song.
void main() {
  vec2 p = vec2(qt_TexCoord0.x * box.x / box.y, qt_TexCoord0.y) + lean * 0.05, s = (qt_TexCoord0 * box - sun) / box.y; float r = length(s);
  vec2 n = (textureLod(shape, p * 0.20 + time * vec2(0.0040, 0.0022), 2.5).rg - 0.5) * 1.1 + (textureLod(shape, p.yx * 0.33 - time * vec2(0.0031, 0.0046) + 0.3, 2.).gr - 0.5) * 0.6;
  n += s / max(r, 0.01) * sin(r * 30. - time * 4.) * exp(-r * 2.2) * (0.015 + beat * 0.16) * smoothstep(0.15, 0.35, r);
  // Two long lamps far above, seen in the swell as slow bands; a red one under the edge.
  vec2 q = (qt_TexCoord0 - 0.5) * vec2(0.9, 0.7) + n * 0.95; float one = exp(-pow((q.y + 0.30 + q.x * 0.35) * 5.2, 2.)), two = exp(-pow((q.y - 0.16 + q.x * 0.55) * 8., 2.)), low = exp(-pow((q.y - 0.52) * 4., 2.));
  vec3 o = a.rgb * vec3(0.60, 0.66, 0.78) * (one * 0.105 + two * 0.050) + b.rgb * low * (0.10 + beat * 0.12);
  // Under the words the sea stays dark.
  o *= mix(0.40, 1., smoothstep(0.25, 0.80, qt_TexCoord0.x)); o += b.rgb * 0.060 * exp(-r * 2.2) * (0.6 + beat * 1.6) + vec3(0.0045, 0.0045, 0.006);
  o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(o, 1.) * qt_Opacity;
}
