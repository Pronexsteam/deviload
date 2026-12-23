#version 440
// What scrolls goes softly out of sight before it reaches the search line above, or the edge of its panel below.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float from; float to; float low; float tall; };
layout(binding = 1) uniform sampler2D source;
void main() {
  float y = qt_TexCoord0.y * tall;
  float seen = (to > from ? smoothstep(from, to, y) : 1.0) * (low > 0.0 ? smoothstep(tall, tall - low, y) : 1.0);
  fragColor = texture(source, qt_TexCoord0) * seen * qt_Opacity;
}
