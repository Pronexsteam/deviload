#version 440
// The light round a star of the taste map.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; vec4 tint; };
void main() { float r = length(qt_TexCoord0 * 2. - 1.), v = pow(max(0., 1. - r), 2.2) * 0.85; fragColor = vec4(tint.rgb * v, v * 0.3) * qt_Opacity; }
