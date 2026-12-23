#version 440
// A list that fades out at its top and bottom.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float fade; };
layout(binding = 1) uniform sampler2D source;
void main() {
  float y = qt_TexCoord0.y;
  fragColor = texture(source, qt_TexCoord0) * smoothstep(0.04, 0.04 + fade, y) * smoothstep(0.90, 0.90 - fade, y) * qt_Opacity;
}
