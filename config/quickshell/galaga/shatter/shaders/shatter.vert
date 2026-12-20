#version 440
// Circle Shatter vertex stage: one GridMesh draw per horizontal band of
// the particle field (Qt's GridMesh indexes with quint16, so a band's
// mesh stays under 65536 vertices -- shatter.js bandPlan; row0/bandRows
// say which slice of the grid this band is).
//
// Encoding: TWO mesh subdivisions per particle per dimension. Vertex
// columns 2c (left edge) and 2c+1 (right edge) belong to particle c
// alone; the quad between 2c+1 and 2c+2 is a connector whose cell
// coordinate interpolates between integers, and the fragment stage
// discards every fragment whose cell coordinate is fractional. No
// vertex is shared between particles, so per-particle displacement
// cannot tear a neighbour. That is ~4 vertices and 3 connector quads
// per particle in a handful of batched draws -- not GPU instancing
// (ShaderEffect has none), and not one QML object per particle.
//
// Static per-particle data (origin, direction, force, noise, source
// rect) is a pure function of the cell index, derived here from the
// reference hash. That is the precomputation: identical every frame,
// no CPU loop at close time, no buffer upload, no per-frame allocation.
// The alternative -- a JS-built data texture -- would cost a 45k-entry
// CPU loop and texture upload on the close path (a hitch exactly where
// smoothness matters) plus a vertex-stage sampler binding Qt does not
// guarantee for ShaderEffect; the hash derivation is a few integer ops
// per vertex. What IS hoisted to the CPU is everything frame-global:
// progress and its quintic ease-out arrive as uniforms, computed once
// per frame, not pow() per vertex.
//
// Motion, verbatim reference: easeOut = 1-(1-p)^5 (CPU uniform),
// travel = easeOut * (200 + force*1000) physical px,
// displacement = dir*travel + noise*travel*0.4, position always
// origin + displacement(progress) -- continuous, monotonic in travel,
// never accumulated, never redirected.
//
// Units: capture px are physical px. Layout px are the stage's (logical
// px relative to the screen origin, divided by Theme.s). pxPerLayout
// converts physical -> layout exactly once. winRect/bounds are stage
// layout px. pitchPx is the grid spacing; drawnPx the circle diameter
// (<= pitch; the circle samples its whole cell, compressed).
// build: qsb --qt6 -o shatter.vert.qsb shatter.vert

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 vLocal;     // -1..1 across this particle's quad
layout(location = 1) out vec2 vSourceUV;  // into the captured window texture
layout(location = 2) out vec2 vCell;      // integer on particle quads, fractional on connectors

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 winRect;     // window rect, stage layout px: x, y, w, h
    vec4 bounds;      // effect item rect, stage layout px: x, y, w, h
    vec2 capturePx;   // captured image size, physical px
    float pitchPx;    // grid spacing, physical px
    float drawnPx;    // circle diameter, physical px
    float cols;
    float rows;
    float progress;   // 0..1, monotonic elapsed-time based (fragment fade)
    float eased;      // easeOut(progress), computed once per frame on CPU
    float pxPerLayout;// physical px per stage layout px
    float row0;       // this band's first particle row in the full grid
    float bandRows;   // particle rows in this band
};

// the reference cell hash (circle_shatter_reference.cpp hashCell)
uint hashCell(uint x, uint y)
{
    return (x * 73856093u) ^ (y * 19349663u);
}

void main()
{
    // grid vertex -> particle cell + edge. Vertex 2c is particle c's
    // left edge, 2c+1 its right; the closing vertex 2*cols is the last
    // particle's right edge again. Same for rows within the band, with
    // row0 offsetting into the full grid -- vCell is built from the
    // LOCAL row so connector interpolation stays between the two
    // neighbouring integers in every band (the first implementation
    // mixed local gj with global row here, so in bands past the first
    // the connector cell coordinate swept through many integers and
    // streaks of connector fragments passed the discard).
    float gi = round(qt_MultiTexCoord0.x * 2.0 * cols);
    float gj = round(qt_MultiTexCoord0.y * 2.0 * bandRows);
    float col = min(floor(gi * 0.5), cols - 1.0);
    float localRow = min(floor(gj * 0.5), bandRows - 1.0);
    float row = row0 + localRow;
    // closing vertices (gi == 2*cols) are the last particle's right edge
    // again, with cell coordinate one past it so the final connector
    // interpolates fractionally and discards like every other
    vec2 edge = vec2(step(2.0 * cols, gi), step(2.0 * bandRows, gj));
    vec2 local = mix(vec2(mod(gi, 2.0) * 2.0 - 1.0, mod(gj, 2.0) * 2.0 - 1.0),
                     vec2(1.0), edge);
    vCell = vec2(col, row) + edge;

    // source cell in capture px, clipped at the capture edge; the
    // particle's origin is the cell centre
    vec2 cellMin = vec2(col, row) * pitchPx;
    vec2 cellMax = min(capturePx, cellMin + pitchPx);
    vec2 origin = (cellMin + cellMax) * 0.5;
    float srcRadiusPx = min(cellMax.x - cellMin.x, cellMax.y - cellMin.y) * 0.5;

    // deterministic direction/force/noise from hash bytes (shifts and
    // masks only -- no modulo, no pow; see shatter.js cellForce/cellNoise)
    vec2 d = origin - capturePx * 0.5;
    vec2 dir = d / max(0.0001, length(d));
    uint h = hashCell(uint(col), uint(row));
    float force = float((h >> 8u) & 255u) / 255.0;
    vec2 noise = vec2(float((h >> 16u) & 255u), float((h >> 24u) & 255u)) / 127.5 - 1.0;
    float travelPx = eased * (200.0 + force * 1000.0);
    vec2 centrePx = origin + (dir + noise * 0.40) * travelPx;

    // capture px -> stage layout px, the one conversion
    vec2 centre = winRect.xy + centrePx / pxPerLayout;
    float radius = drawnPx * 0.5 / pxPerLayout;
    vec2 pos = centre + local * radius;

    // permanent culling: travel is monotonic along a fixed vector, so a
    // centre past the effect bounds (plus its radius) never re-enters.
    // Collapse the quad to a degenerate point AT ITS OWN CENTRE -- the
    // particle shrinks out where it stands, never jumps to a shared
    // fixed point, never reappears.
    bool outside = centre.x < bounds.x - radius || centre.y < bounds.y - radius
        || centre.x > bounds.x + bounds.z + radius
        || centre.y > bounds.y + bounds.w + radius;
    if (outside)
        pos = centre;

    vLocal = local;
    vSourceUV = (origin + local * srcRadiusPx) / capturePx;
    gl_Position = qt_Matrix * vec4(pos - bounds.xy, 0.0, 1.0);
}
