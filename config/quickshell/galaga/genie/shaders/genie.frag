#version 440
// genie fragment: inverse cross-axis mapping, as in the Windows reference's
// pixel shader. The vertex stage bends each row toward the dock anchor; here
// the fragment's stage position is mapped back across its row's current
// width/centre to a texture u, so the snapshot stays one continuous image
// with no slice seams. Final fade: tt past 0.8 fades to nothing at the neck.
// build: qsb --qt6 -o genie.frag.qsb genie.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 1) in vec2 vPos;
layout(location = 2) in float vAxis;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 srcRect; // x, y, w, h -- stage layout px
    vec2 dock;
    vec2 bbox;
    float neck;
    float tt;
    float spread;
};
layout(binding = 1) uniform sampler2D src;

float morphAt(float v)
{
    float m = clamp(tt * (1.0 + spread) - (1.0 - v) * spread, 0.0, 1.0);
    return m * m * (3.0 - 2.0 * m);
}

void main()
{
    float morph = morphAt(vAxis);
    float width = max(1.0, mix(srcRect.z, neck, morph));
    float centerX = mix(srcRect.x + srcRect.z * 0.5, dock.x, morph);
    float u = (vPos.x - (centerX - width * 0.5)) / width;
    if (u < 0.0 || u >= 1.0)
        discard;
    float fade = tt > 0.8 ? (1.0 - tt) / 0.2 : 1.0;
    fragColor = texture(src, vec2(u, vAxis)) * clamp(fade, 0.0, 1.0) * qt_Opacity;
}
