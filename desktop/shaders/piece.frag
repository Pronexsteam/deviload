#version 440
// A photo or a video that lies over the film: round corners, a mirror, and one colour that can be taken out of it.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float corner; vec2 box; float mirror; float keyed; float reach; float mist; vec4 tone; float dot_; };
layout(binding = 1) uniform sampler2D src;
vec2 hue(vec3 c) { return vec2(dot(c, vec3(-0.1146, -0.3854, 0.5)), dot(c, vec3(0.5, -0.4542, -0.0458))); }
vec4 at(vec2 uv) { if (mirror > 0.5) uv.x = 1. - uv.x; return texture(src, clamp(uv, 0.002, 0.998)); }
void main() {
  vec2 uv = qt_TexCoord0;
  vec4 c = at(uv);
  if (mist > 0.001) { c = vec4(0.); for (int n = 0; n < 32; n++) { float f = sqrt((float(n) + 0.5) / 32.) * mist * 0.09 * max(box.x, box.y), k = float(n) * 2.39996; c += at(uv + vec2(cos(k), sin(k)) * f / box); } c /= 32.; }
  if (keyed > 0.5) {
    vec3 own = c.a > 0. ? c.rgb / c.a : c.rgb;
    vec2 want = hue(tone.rgb), now = hue(own);
    float off = distance(want, now), near = reach * 0.42, stay = smoothstep(near * 0.62, near * 1.12, off);
    // What the green wall has thrown on the edges is taken off too.
    vec2 way = normalize(want + 1e-5); float spill = max(0., dot(now, way) - 0.02) * (1. - smoothstep(near, near * 3., off));
    vec2 left = now - way * spill; float y = dot(own, vec3(0.2126, 0.7152, 0.0722));
    own = clamp(vec3(y + 1.5748 * left.y, y - 0.1873 * left.x - 0.4681 * left.y, y + 1.8556 * left.x), 0., 1.);
    c = vec4(own * c.a, c.a) * stay;
  }
  vec2 q = abs(uv - 0.5) * box - box * 0.5 + corner;
  float d = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - corner, inside = 1. - smoothstep(-dot_, 0., d);
  fragColor = c * inside * qt_Opacity;
}
