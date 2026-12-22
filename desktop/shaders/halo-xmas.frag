#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
layout(binding = 1) uniform sampler2D shape;
layout(binding = 2) uniform sampler2D more;
// A fir wreath made in Blender (scenes/xmas.py). Its lamps were lit in a picture of their own, so they can really shine: in turn, and with the bass.
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), t = atan(p.y, p.x); vec4 o = texture(shape, qt_TexCoord0); vec3 l = texture(more, qt_TexCoord0).rgb;
  float turn = 0.62 + 0.38 * sin(t * 17. + time * 1.4) * sin(t * 3. - time * 0.5); l = l * l * (1.15 * turn + beat * 1.5) + l * 0.25;
  float far = abs(r - hole * 1.29), air = exp(-far * 9.) * 0.055 * (1. + beat * 1.6); vec3 c = o.rgb * (1. + beat * 0.08) + l + vec3(1., 0.60, 0.26) * air * smoothstep(1., 0.8, r);
  fragColor = vec4(c, clamp(max(o.a, max(l.r, air)), 0., 1.)) * qt_Opacity;
}
