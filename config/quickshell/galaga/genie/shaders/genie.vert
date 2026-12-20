#version 440
// genie vertex warp: the Windows Genie deformation, ported from the supplied
// Windows reference (its GPU path: a dense strip along the axis toward the
// target, MorphAt per row). The mesh is a 1 x N grid over the ghost's
// bounding box; qt_MultiTexCoord0.y is the source row axis (0 = top edge of
// the window, 1 = bottom edge nearest the deck), .x is the strip side.
// All geometry is in stage layout px (see genie/Genie.qml): srcRect is the
// window rect, dock is the minimised section's anchor point, bbox is the
// effect item's origin, neck the final neck width.
// build: qsb --qt6 -o genie.vert.qsb genie.vert

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;
layout(location = 1) out vec2 vPos;
layout(location = 2) out float vAxis;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 srcRect; // x, y, w, h
    vec2 dock;    // target anchor: section centre x, section top y
    vec2 bbox;    // effect item origin
    float neck;
    float tt;     // morph time: 0 = window, 1 = sucked into the section
    float spread; // MinimizeSpread from the reference: 0.65
};

// the reference's MorphAt(v, tt): rows nearest the target morph first, the
// far edge last, smoothstepped
float morphAt(float v)
{
    float m = clamp(tt * (1.0 + spread) - (1.0 - v) * spread, 0.0, 1.0);
    return m * m * (3.0 - 2.0 * m);
}

void main()
{
    float axis = qt_MultiTexCoord0.y;
    float side = qt_MultiTexCoord0.x;
    float morph = morphAt(axis);
    float sourceY = srcRect.y + srcRect.w * axis; // srcRect.w is the height: x, y, w, h in .xyzw
    float outY = mix(sourceY, dock.y, morph);
    float width = max(1.0, mix(srcRect.z, neck, morph));
    float centerX = mix(srcRect.x + srcRect.z * 0.5, dock.x, morph);
    float outX = centerX + (side - 0.5) * width;
    vPos = vec2(outX, outY);
    vAxis = axis;
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = qt_Matrix * vec4(vPos - bbox, 0.0, 1.0);
}
