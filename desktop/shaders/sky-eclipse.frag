#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; vec2 box; vec2 lean; vec4 a; vec4 b; vec4 c; vec2 sun; float eye; float open; };
// Totality over a dark sky. The light in it is the song's own, one colour and its neighbour: it stands behind the planet, and
// comes back from below, where the player lies, so the glass has something to bend. Where no planet is seen it has no middle.
void main() {
  vec2 s = (qt_TexCoord0 * box - sun) / box.y; float wide = box.x / box.y; vec2 p = vec2(qt_TexCoord0.x * wide, qt_TexCoord0.y); float t = time * 0.05;
  vec2 two = (p - vec2(0.10 * wide + 0.06 * sin(t), 1.05)) * vec2(0.62, 1.), three = (p - vec2(0.80 * wide + 0.10 * cos(t * 0.8), 1.12)) * vec2(0.55, 1.);
  vec3 near = pow(a.rgb, vec3(2.7)), low = pow(b.rgb, vec3(2.7));
  // Added up in the light's own measure, then turned into the screen's: so two colours meet without a grey seam.
  vec3 o = vec3(0.0006, 0.0006, 0.0009) + near * (mix(0.05, 0.110, open) + 0.07 * beat) * pow(1. + dot(s, s) * mix(4., 26., open), -1.35) + low * 0.24 * exp(-dot(two, two) * 3.6) + near * 0.17 * exp(-dot(three, three) * 4.4);
  o = pow(o, vec3(1. / 2.2)); o += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.;
  fragColor = vec4(o, 1.) * qt_Opacity;
}
