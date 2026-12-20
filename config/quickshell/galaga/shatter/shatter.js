.pragma library

// Circle Shatter sizing and motion constants. Pure functions, shared by
// shatter/Shatter.qml and tests/test_shatter.mjs so they can never disagree.
//
// Units, once: capture and display sizes here are PHYSICAL px. The caller
// converts Hyprland's logical px by the monitor scale exactly once before
// calling, and converts pitch/drawn back to stage layout px exactly once
// after (the shader's pxPerLayout). Nothing here knows logical/layout px.
//
// Pitch vs drawn diameter: pitch is the grid spacing (one particle per
// pitch x pitch cell of the capture); drawn is the circle's actual
// diameter. They differ because the targets and the budget conflict at
// large sizes -- a dense 3.5px grid over a full 1080p window is ~174k
// particles, four times the budget -- so the budget sets the pitch and
// the circle is drawn at the target diameter inside its cell, sampling
// the whole cell's content compressed into the smaller circle. The gap
// between circles is what makes the field read delicate instead of
// chunky; coverage at progress 0 is intentionally not a solid window.

var BUDGET = 45000;        // hard particle cap, configurable by caller
var BASE_TRAVEL = 200;     // physical px (reference baseTravelPx)
var FORCE_TRAVEL = 1000;   // physical px (reference forceTravelPx)
var NOISE = 0.40;          // reference noiseAmount
var DURATION_MS = Math.round(650 * 115 / 100); // 748ms: reference 650, 15% slower at the user's verdict (smooth but fast)

function gridCount(extent, pitch) {
    return Math.max(1, Math.ceil(extent / Math.max(0.25, pitch)));
}
function particleCount(w, h, pitch) {
    return gridCount(w, pitch) * gridCount(h, pitch);
}

// nominal pitch and target drawn diameter by display/window case.
// Half-window is <=60% of display area. 4K-class wins over half, as the
// reference package specified.
function nominal(dispW, dispH, capW, capH) {
    if (dispW >= 3000 && dispH >= 1600) return { pitch: 5, drawn: 4.5 };
    if (dispW * dispH > 0 && capW * capH <= 0.60 * dispW * dispH)
        return { pitch: 3, drawn: 3 };
    if (dispW > 1920 || dispH > 1080) return { pitch: 4, drawn: 4 };
    return { pitch: 4, drawn: 3.5 };
}

// pitch grows in quarter-px steps only as far as the budget requires;
// drawn never exceeds pitch (a small window gets its nominal grid and
// full-size circles, no artificial gaps)
function plan(dispW, dispH, capW, capH, budget) {
    var n = nominal(dispW, dispH, capW, capH);
    var cap = Math.max(1, budget || BUDGET);
    var pitch = n.pitch;
    while (particleCount(capW, capH, pitch) > cap) pitch += 0.25;
    var cols = gridCount(capW, pitch);
    var rows = gridCount(capH, pitch);
    return {
        pitch: pitch,
        drawn: Math.min(pitch, n.drawn),
        cols: cols, rows: rows, count: cols * rows
    };
}

// Qt Quick's GridMesh indexes its geometry with quint16, so one mesh may
// hold at most 65536 vertices. The field is drawn as horizontal bands.
// Encoding is TWO mesh subdivisions per particle per dimension: vertex
// columns 2c (left) and 2c+1 (right) belong to particle c alone, the
// quad between 2c+1 and 2c+2 is a connector the fragment stage discards
// on its fractional cell coordinate. (The first implementation used
// three subdivisions -- a redundant duplicate column -- for ~9 vertices
// and 8 connector quads per particle; two subdivisions give ~4 vertices
// and 3 connector quads, and no shared vertex ever has to serve two
// particles, so nothing tears under per-particle displacement.)
// (2*cols+1) * (2*bandRows+1) <= 65536; rowsPerBand is maximal.
var MAX_MESH_VERTICES = 65536;
function bandPlan(cols, rows) {
    var meshCols = 2 * cols + 1;
    var rowsPerBand = Math.max(1, Math.floor((Math.floor(MAX_MESH_VERTICES / meshCols) - 1) / 2));
    return { rowsPerBand: rowsPerBand, bands: Math.ceil(rows / rowsPerBand) };
}

function clamp01(v) { return Math.max(0, Math.min(1, v)); }
function easeOut(progress) {
    var p = clamp01(progress);
    return 1 - Math.pow(1 - p, 5);
}
// displacement magnitude along the particle's vector, physical px:
// travel = easeOut * (200 + force * 1000), verbatim reference motion
function travel(progress, force) {
    return easeOut(progress) * (BASE_TRAVEL + force * FORCE_TRAVEL);
}
function opacity(progress) { return 1 - clamp01(progress); }

// progress from a monotonic elapsed clock, never accumulated velocity:
// a missed frame lands on the same trajectory, only later along it
function progressAt(elapsedMs) {
    return clamp01(elapsedMs / DURATION_MS);
}

// the reference cell hash, mirrored in shatter.vert -- keep the two in step.
// JS numbers are doubles; Math.imul gives the uint32 wraparound the C++ has
function hashCell(col, row) {
    return (Math.imul(col, 73856093) ^ Math.imul(row, 19349663)) >>> 0;
}
// force/noise from hash bytes: shifts and masks only, no modulo -- the
// vertex shader runs this per vertex per frame, and integer modulo was
// the most expensive operation in it. Distributions match the reference
// (force uniform 0..1, noise uniform -1..1 per axis).
function cellForce(col, row) { return ((hashCell(col, row) >>> 8) & 255) / 255; }
function cellNoise(col, row) {
    var h = hashCell(col, row);
    return { x: ((h >>> 16) & 255) / 127.5 - 1, y: ((h >>> 24) & 255) / 127.5 - 1 };
}
