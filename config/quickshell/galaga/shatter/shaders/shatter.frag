#version 440
// Circle Shatter fragment stage: circular mask over the particle's own
// source region. Connector quads of the mesh (see shatter.vert) carry a
// fractional cell coordinate and discard before any texture work. Fade
// is the reference's opacity = 1 - progress, applied once here, and the
// result is premultiplied -- Qt Quick blends premultiplied, so emitting
// raw rgb with a fading alpha would brighten the particles as they fade
// instead of dissolving them.
// build: qsb --qt6 -o shatter.frag.qsb shatter.frag

layout(location = 0) in vec2 vLocal;
layout(location = 1) in vec2 vSourceUV;
layout(location = 2) in vec2 vCell;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 winRect;
    vec4 bounds;
    vec2 capturePx;
    float pitchPx;
    float drawnPx;
    float cols;
    float rows;
    float progress;
    float eased;
    float pxPerLayout;
    float row0;
    float bandRows;
};
layout(binding = 1) uniform sampler2D src;

void main()
{
    // connector quad between particles: cell coordinate is fractional.
    // The half-pixel wedge at the shared edge is inside the AA band below.
    vec2 f = abs(fract(vCell + 0.5) - 0.5);
    if (f.x > 0.001 || f.y > 0.001)
        discard;

    vec2 p = vLocal;
    float r2 = dot(p, p);
    if (r2 > 1.0)
        discard;
    float aa = max(fwidth(r2), 0.001);
    float coverage = 1.0 - smoothstep(1.0 - aa, 1.0 + aa, r2);

    vec4 sampled = texture(src, vSourceUV);
    float a = sampled.a * (1.0 - clamp(progress, 0.0, 1.0)) * coverage;
    fragColor = vec4(sampled.rgb * a, a) * qt_Opacity;
}
