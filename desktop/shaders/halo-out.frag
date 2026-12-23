#version 440
// Light with nothing behind it: it goes out before the window ends, so no corner of the window is ever seen.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float from; float to; };
layout(binding = 1) uniform sampler2D source;
void main() { float r = length(qt_TexCoord0 * 2. - 1.); fragColor = texture(source, qt_TexCoord0) * smoothstep(to, from, r) * qt_Opacity; }
