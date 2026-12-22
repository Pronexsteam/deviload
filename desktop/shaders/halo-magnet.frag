#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; vec3 bands; };
// The dark studio the liquid reflects: a wide soft lamp above, two thin ones at the sides, a red glow from below.
vec3 room(vec3 d, vec3 white, vec3 red) {
  vec2 q = d.xy / (1.15 + d.z); float top = smoothstep(0.20, 0.06, abs(q.y + 0.52 + q.x * 0.10)) * smoothstep(0.75, 0.42, abs(q.x + 0.12));
  float left = smoothstep(0.10, 0.02, abs(q.x + 0.80 - q.y * 0.12)) * smoothstep(0.62, 0.36, abs(q.y - 0.08)), right = smoothstep(0.07, 0.01, abs(q.x - 0.74 - q.y * 0.10)) * smoothstep(0.70, 0.40, abs(q.y + 0.05));
  float low = exp(-dot(q - vec2(0.12, 0.92), (q - vec2(0.12, 0.92)) * vec2(1.6, 5.)) * 1.5);
  float air = smoothstep(0.35, -0.95, q.y) * 0.10 + smoothstep(0.9, 0.2, length(q - vec2(-0.25, -0.38))) * 0.20;
  return white * (top * 1.25 + left * 0.75 + right * 0.95 + air) + red * low * 0.95 + vec3(0.012, 0.013, 0.016);
}
// Black magnetic liquid held round the song. In silence it lies as a smooth ring; the bass is the magnet that pulls it up into spikes.
const float LONG = 26., ROUND = 6., THICK = 0.062;
float swell(float turn, float high) {      // how strongly the field pulls at this place of the ring
  float slow = 0.5 + 0.5 * sin(turn * 3. + time * 0.55) * sin(turn * 2. - time * 0.37 + 1.), quick = 0.5 + 0.5 * sin(turn * 5. - time * 1.3 + 2.);
  return high * (0.42 + 0.38 * slow + 0.20 * quick);
}
float shape(vec3 p, float high, float fine) {
  float rho = length(p.xy), mid = hole + 0.058, x = rho - mid, turn = atan(p.y, p.x), d = length(vec2(x, p.z));
  // The two nearest rows of spikes are both asked, so the skin has no seams between them.
  float round_ = atan(p.z, x) / 6.28318 * ROUND, first = floor(round_), pull = 0.;
  for (int n = 0; n < 2; n++) {
    float row = first + float(n), odd = 0.5 * mod(row, 2.), at = turn / 6.28318 * LONG + odd, one = floor(at + 0.5);
    vec2 f = vec2(at - one, round_ - row) * vec2(6.28318 * rho / LONG, 6.28318 * THICK / ROUND) / 0.064;
    float up = swell((one - odd) / LONG * 6.28318, high) * (0.65 + 0.35 * cos(row / ROUND * 6.28318)), cone = max(1. - length(f) * 1.22, 0.);
    pull = max(pull, cone * cone * (0.55 + 0.45 * cone) * up);
  }
  return d - THICK * (1. - 0.25 * high) - 0.010 * sin(turn * 3. + time * 0.8) - 0.006 * sin(turn * 7. - time * 1.1) - pull * 0.215 - fine * 0.004 * sin(turn * 60. - time * 9.) * (1. - high);
}
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p), w = fwidth(p.x), bass = max(bands.x, beat * 0.85), high = clamp(0.16 + 0.05 * sin(time * 0.6) + bass * 1.05, 0., 1.), fine = bands.z;
  // Light the ring throws on the dark round it, and the shadow it lays on the picture.
  float mid = hole + 0.058, glow = exp(-max(r - mid, 0.) * 5.5) * smoothstep(mid - 0.02, mid + 0.05, r) * smoothstep(1., 0.7, r); vec4 o = vec4(b.rgb * glow * (0.05 + 0.20 * bass), glow * 0.45);
  if (r > hole - 0.09 && r < 0.80 + 0.02) {
    vec3 at = vec3(p, 0.29); float near = 1.; bool hit = false;
    for (int n = 0; n < 64; n++) { float d = shape(at, high, fine); near = min(near, d); if (d < 0.0015) { hit = true; break; } at.z -= max(d * mix(0.80, 0.34, high), 0.0032); if (at.z < -0.08) break; }
    if (hit) for (int n = 0; n < 4; n++) at.z -= shape(at, high, fine) * 0.35;
    float in_ = hit ? 1. : smoothstep(w * 1.3, 0., near) * 0.85;
    if (in_ > 0.) {
      vec2 e = vec2(0.0030, -0.0030); vec3 n = normalize(e.xyy * shape(at + e.xyy, high, fine) + e.yyx * shape(at + e.yyx, high, fine) + e.yxy * shape(at + e.yxy, high, fine) + e.xxx * shape(at + e.xxx, high, fine));
      float edge = pow(1. - clamp(n.z, 0., 1.), 4.); vec3 d = reflect(vec3(0., 0., -1.), n), c = room(d, accent.rgb, b.rgb * (0.7 + bass * 0.9)) * (0.85 + 0.45 * edge) + vec3(0.006); c *= hit ? smoothstep(0.02, 0.30, n.z) * 0.85 + 0.15 : 0.12;
      c += b.rgb * edge * 0.10; c = 1. - exp(-c * 1.35); o = mix(o, vec4(c, 1.), in_);
    }
  }
  fragColor = o * qt_Opacity;
}
