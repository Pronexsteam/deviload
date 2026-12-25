#version 440
// A bright film (HLG) of a phone. The player shows it far darker than an ordinary screen should; this puts back the brightness
// the saved video has. The points were measured on a grey ramp.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; };
layout(binding = 1) uniform sampler2D source;
const vec2 P[13] = vec2[13](vec2(0., 0.), vec2(1., 18.), vec2(6.3, 38.), vec2(16.3, 57.), vec2(27., 76.), vec2(47.3, 115.), vec2(68.3, 153.), vec2(81.3, 174.), vec2(97., 194.), vec2(116.6, 211.), vec2(141.3, 225.), vec2(206.6, 244.), vec2(255., 253.));
float up(float x) { x *= 255.; float y = 253.; for (int n = 12; n > 0; n--) if (x <= P[n].x) y = mix(P[n - 1].y, P[n].y, clamp((x - P[n - 1].x) / (P[n].x - P[n - 1].x), 0., 1.)); return y / 255.; }
float light(float x) { return x < 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4); }
float sign_(float x) { return x < 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1. / 2.4) - 0.055; }
// The alpha of such a frame is wrong (it goes with the brightness), so it is not looked at.
// The brightness is lifted, the colour stays: all three parts of the light grow by the same measure.
void main() {
  vec4 c = texture(source, qt_TexCoord0); vec3 l = vec3(light(c.r), light(c.g), light(c.b)); float y = dot(l, vec3(0.2126, 0.7152, 0.0722));
  l *= light(up(sign_(y))) / max(y, 0.00002); fragColor = vec4(sign_(min(l.r, 1.)), sign_(min(l.g, 1.)), sign_(min(l.b, 1.)), 1.) * qt_Opacity;
}
