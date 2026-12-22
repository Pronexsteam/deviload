#version 440
// Glass over the living scene: the blurred page behind it, bent at the edge like a thick pane, and a lit rim.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float radius; vec2 box; vec2 stage; vec2 place; float dark; float light; vec4 accent; vec4 tint; };
layout(binding = 1) uniform sampler2D behind;
float shape(vec2 p) { vec2 q = abs(p) - box * 0.5 + radius + 1.; return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius; }
void main() {
  vec2 p = qt_TexCoord0 * box - box * 0.5;
  float d = shape(p);
  float inside = 1. - smoothstep(-0.6, 0.6, d);
  if (inside <= 0.) { fragColor = vec4(0.); return; }
  vec2 n = normalize(vec2(shape(p + vec2(1, 0)) - shape(p - vec2(1, 0)), shape(p + vec2(0, 1)) - shape(p - vec2(0, 1))) + 1e-5);
  float bend = smoothstep(-20., 0., d);
  vec2 at = (place + qt_TexCoord0 * box - n * bend * bend * 26.) / stage;
  vec3 c = texture(behind, at).rgb;
  float grey = dot(c, vec3(0.3, 0.59, 0.11));
  float line = smoothstep(-1.8, -0.5, d), facing = 0.5 - 0.5 * dot(n, normalize(vec2(0.45, 1.)));
  if (light > 0.5) {
    c = mix(mix(vec3(grey), c, 1.35), vec3(1.), 0.50 + dark * 0.26);
    c += line * vec3(1.) * (0.1 + 0.5 * facing) - line * (1. - facing) * 0.10;
  } else {
    c = mix(vec3(grey), c, 1.45) * mix(1.05, 0.62, dark);
    // Over a bright picture the glass is darker, so the words on it stay readable.
    c /= 1. + grey * (0.7 + dark * 1.6);
    c = mix(c, tint.rgb, 0.18 + dark * 0.34);
    c += mix(0.075, 0.02, qt_TexCoord0.y) + accent.rgb * 0.025;
    c += line * (mix(vec3(1.), accent.rgb, 0.45) * (0.05 + 0.20 * facing * facing) + accent.rgb * 0.08);
  }
  fragColor = vec4(c, 1.) * inside * qt_Opacity;
}
