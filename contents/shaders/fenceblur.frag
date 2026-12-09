// Final pass of a fence's blurred backdrop: crop the padded blur, apply the
// colour matrix and noise the way KWin's blur (and Better Blur DX) do, and cut
// the result to the fence's shape.
//
// Compile with tools/build-shaders.sh after editing.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    mat4 colorMatrix;     // same matrix KWin's blur uses: contrast * saturation * brightness
    vec4 cropRect;        // visible part of the padded blur texture (x, y, w, h in uv)
    float noiseStrength;  // 0..255, like the blur effect's NoiseStrength
};

layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D maskSource;

float hash(vec2 p)
{
    p = fract(p * vec2(443.897, 441.423));
    p += dot(p, p.yx + 19.19);
    return fract((p.x + p.y) * p.x);
}

void main()
{
    vec4 color = texture(source, cropRect.xy + qt_TexCoord0 * cropRect.zw);
    // row vector times matrix, exactly like KWin's onscreen blur shader
    color = color * colorMatrix;
    if (noiseStrength >= 1.0) {
        color.rgb += floor(hash(floor(gl_FragCoord.xy)) * noiseStrength) / 255.0;
    }
    color = clamp(color, 0.0, 1.0);
    // anything the background draws at all gets blur; soft edges stay soft
    float mask = clamp(texture(maskSource, qt_TexCoord0).a * 4.0, 0.0, 1.0);
    fragColor = vec4(color.rgb, 1.0) * mask * qt_Opacity;
}
