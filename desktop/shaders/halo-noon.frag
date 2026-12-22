#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float time; float beat; float hole; vec4 accent; vec4 b; };
layout(binding = 1) uniform sampler2D shape;
// Sheets of coloured paper cut round and laid one on another in the noon light (scenes/land.py).
void main() {
  vec2 p = qt_TexCoord0 * 2. - 1.; float r = length(p); vec4 o = texture(shape, p / (1. + beat * 0.045 * smoothstep(hole * 0.9, 0.7, r)) * 0.5 + 0.5);
  fragColor = o * smoothstep(hole - 0.03, hole - 0.01, r) * smoothstep(1., 0.96, r) * qt_Opacity;
}
