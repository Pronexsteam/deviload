#version 440
// Liquid glass. The pane is flat in the middle and rounded at its rim like a drop: the rim bends what lies behind it, turns it
// over and splits its colours a little; the middle is lightly frosted, so words on it are read. The light comes from the
// upper left: it runs along that side of the rim, comes out of the far one, and is gone in between.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float radius; vec2 box; vec2 stage; vec2 place; float dark; float light; vec4 tint; float lens; float shine; };
layout(binding = 1) uniform sampler2D behind;
// The frost: one of the smaller copies of the picture, smoothed by a curve over sixteen of its points (four looks between them).
vec3 frost(vec2 uv, int level) {
  vec2 size = vec2(textureSize(behind, level)), p = uv * size - 0.5, f = fract(p), i = p - f, g = 1. - f, f2 = f * f, f3 = f2 * f;
  vec2 a = g * g * g, d = f3, b = 4. - 6. * f2 + 3. * f3, c = 6. - a - b - d, s = a + b, t = c + d;
  vec4 at = vec4(i - 0.5 + b / s, i + 1.5 + d / t) / size.xyxy; vec2 m = s / 6.;
  return mix(mix(textureLod(behind, at.zw, float(level)).rgb, textureLod(behind, at.xw, float(level)).rgb, m.x), mix(textureLod(behind, at.zy, float(level)).rgb, textureLod(behind, at.xy, float(level)).rgb, m.x), m.y);
}
float shape(vec2 p) { vec2 q = abs(p) - box * 0.5 + radius; return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius; }
// Which way the nearest edge lies.
vec2 toward(vec2 p) { vec2 q = abs(p) - box * 0.5 + radius; return (max(q.x, q.y) > 0. ? normalize(max(q, 0.)) : q.x > q.y ? vec2(1., 0.) : vec2(0., 1.)) * vec2(p.x < 0. ? -1. : 1., p.y < 0. ? -1. : 1.); }
void main() {
  vec2 p = (qt_TexCoord0 - 0.5) * box; float d = shape(p), inside = 1. - smoothstep(-0.75, 0.25, d);
  if (inside <= 0.) { fragColor = vec4(0.); return; }
  vec2 n = toward(p);
  float t = clamp(1. + d / lens, 0., 1.), slope = 1. - sqrt(max(0., 1. - t * t)), far = lens * 1.9 * slope;
  vec2 at = place + qt_TexCoord0 * box;
  // Red is bent less than blue: a thread of colour where something bright crosses the rim.
  vec3 near = vec3(textureLod(behind, (at - n * far * 0.90) / stage, 0.).r, textureLod(behind, (at - n * far) / stage, 0.).g, textureLod(behind, (at - n * far * 1.10) / stage, 0.).b);
  // At the very edge a whole word would be squeezed into one dot and turn into coloured crumbs: there only its blur is seen.
  vec3 c = mix(frost((at - n * far) / stage, 4), near, 0.85 * smoothstep(0.25, 0.70, t) * smoothstep(0.985, 0.80, t) * (1. - dark * 0.35));
  float grey = dot(c, vec3(0.3, 0.59, 0.11)); vec2 sun = normalize(vec2(-0.55, -0.83)); float facing = dot(n, sun), along = p.x / box.x + p.y / box.y * 0.4;
  float lit = shine * pow(max(facing, 0.), 2.) * smoothstep(0.42, -0.50, along), through = shine * pow(max(-facing, 0.), 2.) * smoothstep(-0.42, 0.50, along);
  float line = smoothstep(-1.7, -0.7, d), swell = t * t * t;
  if (light > 0.5) {
    c = mix(mix(vec3(grey), c, 1.35), vec3(1.), 0.58 + dark * 0.55);
    c += line * (lit * 0.5 + through * 0.3) - swell * 0.05 * (1. - lit) - line * 0.05;
  } else {
    // Over a bright picture the glass is darker, so the words on it stay readable.
    c = mix(vec3(grey), c, 1.45) * mix(1.0, 0.58, dark) / (1. + grey * (0.75 + dark * 1.7));
    c = mix(c, tint.rgb, 0.12 + dark * 0.34) + vec3(0.020) + tint.rgb * 0.14;
    c += (vec3(0.55) + c) * (line * (lit * 0.52 + through * 0.32 + 0.045) + swell * (lit * 0.10 + through * 0.07 + 0.012));
  }
  c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.; fragColor = vec4(c, 1.) * inside * qt_Opacity;
}
