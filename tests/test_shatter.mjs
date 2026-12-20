// Circle Shatter sizing/motion (config/quickshell/galaga/shatter/shatter.js):
// node tests/test_shatter.mjs
import fs from "fs"; import assert from "assert";
const src = fs.readFileSync(new URL("../config/quickshell/galaga/shatter/shatter.js", import.meta.url), "utf8").replace(".pragma library", "");
const S = new Function(src + "; return { BUDGET, DURATION_MS, MAX_MESH_VERTICES, bandPlan, plan, nominal, particleCount, easeOut, travel, opacity, progressAt, hashCell, cellForce, cellNoise };")();

// sizing: nominal pitch/drawn targets, budget 45000 sets pitch where the
// targets conflict with it; drawn diameter stays at target inside the
// larger pitch (dense 3.5px full-1080p would be ~174k particles)
assert.deepStrictEqual(S.nominal(1920, 1080, 960, 1080), { pitch: 3, drawn: 3 });
assert.deepStrictEqual(S.nominal(1920, 1080, 1920, 1080), { pitch: 4, drawn: 3.5 });
assert.deepStrictEqual(S.nominal(3840, 2160, 1920, 2160), { pitch: 5, drawn: 4.5 }); // 4K wins over half
assert.deepStrictEqual(S.plan(1920, 1080, 960, 1080),
    { pitch: 5, drawn: 3, cols: 192, rows: 216, count: 41472 });
assert.deepStrictEqual(S.plan(1920, 1080, 1920, 1080),
    { pitch: 7, drawn: 3.5, cols: 275, rows: 155, count: 42625 });
assert.deepStrictEqual(S.plan(1920, 1080, 1888, 1058),
    { pitch: 6.75, drawn: 3.5, cols: 280, rows: 157, count: 43960 });
assert.deepStrictEqual(S.plan(2560, 1440, 2560, 1440),
    { pitch: 9.25, drawn: 4, cols: 277, rows: 156, count: 43212 });
assert.deepStrictEqual(S.plan(3840, 2160, 3840, 2160),
    { pitch: 13.75, drawn: 4.5, cols: 280, rows: 158, count: 44240 });
// small window: nominal grid fits the budget, circles drawn full pitch
assert.deepStrictEqual(S.plan(1920, 1080, 480, 360),
    { pitch: 3, drawn: 3, cols: 160, rows: 120, count: 19200 });
// budget is hard and pitch growth minimal (quarter-px steps)
for (const [dw, dh, cw, ch] of [[1920,1080,1920,1080],[3840,2160,3840,2160],[7680,4320,7680,4320],[2880,1620,2880,1620]]) {
    const p = S.plan(dw, dh, cw, ch);
    assert.ok(p.count <= S.BUDGET, `${cw}x${ch} count ${p.count} over budget`);
    assert.ok(p.drawn <= p.pitch);
    if (p.pitch > S.nominal(dw, dh, cw, ch).pitch)
        assert.ok(S.particleCount(cw, ch, p.pitch - 0.25) > S.BUDGET,
            `${cw}x${ch}: pitch grew more than the budget required`);
}

// banding: two subdivisions per particle, quint16 index limit per band
for (const [cols, rows] of [[280, 157], [192, 216], [275, 155], [280, 158], [1, 1], [600, 100]]) {
    const b = S.bandPlan(cols, rows);
    const verts = r => (2 * cols + 1) * (2 * r + 1);
    assert.ok(verts(Math.min(b.rowsPerBand, rows)) <= S.MAX_MESH_VERTICES,
        `${cols}x${rows}: band mesh over quint16 limit`);
    assert.ok(b.bands * b.rowsPerBand >= rows && (b.bands - 1) * b.rowsPerBand < rows,
        `${cols}x${rows}: bands do not cover the grid exactly`);
    if (b.rowsPerBand < rows)
        assert.ok(verts(b.rowsPerBand + 1) > S.MAX_MESH_VERTICES,
            `${cols}x${rows}: band height not maximal`);
}
assert.deepStrictEqual(S.bandPlan(280, 157), { rowsPerBand: 57, bands: 3 });

// motion: verbatim reference equations, endpoints, monotonicity
assert.strictEqual(S.easeOut(0), 0);
assert.strictEqual(S.easeOut(1), 1);
assert.strictEqual(S.easeOut(-1), 0);
assert.strictEqual(S.easeOut(2), 1);
for (let i = 1; i <= 20; i++)
    assert.ok(S.easeOut(i / 20) > S.easeOut((i - 1) / 20));
assert.strictEqual(S.travel(0, 0.5), 0);
assert.strictEqual(S.travel(1, 0), 200);
assert.strictEqual(S.travel(1, 1), 1200);
assert.strictEqual(S.opacity(0), 1);
assert.strictEqual(S.opacity(1), 0);

// progress from monotonic elapsed time: exact final 1, clamped, and a
// missed frame only lands further along the same trajectory
assert.strictEqual(S.progressAt(0), 0);
assert.strictEqual(S.DURATION_MS, 748); // reference 650ms, 15% slower (650 * 115 / 100 = 747.5)
assert.strictEqual(S.progressAt(S.DURATION_MS), 1);
assert.strictEqual(S.progressAt(5000), 1);
assert.strictEqual(S.progressAt(-10), 0);
assert.ok(S.progressAt(S.DURATION_MS / 2) === 0.5);

// trajectory continuity / culling permanence, simulated as the shader
// computes it: centre = origin + vector * travel(progress), vector fixed
// per particle. Distance from origin is monotonic in progress, so once
// a centre is past a bound it can never re-enter or move backwards.
for (const [c, r] of [[0, 0], [10, 5], [139, 78], [279, 156], [0, 156], [279, 0]]) {
    const capW = 1888, capH = 1058, pitch = 6.75;
    const ox = Math.min(capW, (c + 0.5) * pitch), oy = Math.min(capH, (r + 0.5) * pitch);
    let dx = ox - capW / 2, dy = oy - capH / 2;
    const len = Math.max(0.0001, Math.hypot(dx, dy)); dx /= len; dy /= len;
    const n = S.cellNoise(c, r), f = S.cellForce(c, r);
    const vx = dx + n.x * 0.4, vy = dy + n.y * 0.4;
    let prev = -1, prevX = ox, prevY = oy;
    for (let i = 0; i <= 40; i++) {
        const t = S.travel(i / 40, f);
        const x = ox + vx * t, y = oy + vy * t;
        const dist = Math.hypot(x - ox, y - oy);
        assert.ok(dist >= prev - 1e-9, `particle ${c},${r} moved backwards`);
        // continuous: step bounded by travel step x |vector|
        assert.ok(Math.hypot(x - prevX, y - prevY) <= Math.hypot(vx, vy) * 5 * 1200 / 40 + 1e-9);
        prev = dist; prevX = x; prevY = y;
    }
}

// deterministic hash: stable, in range, matches the reference formula
assert.strictEqual(S.hashCell(0, 0), 0);
assert.strictEqual(S.hashCell(3, 7), ((Math.imul(3, 73856093) ^ Math.imul(7, 19349663)) >>> 0));
for (let c = 0; c < 50; c++) for (let r = 0; r < 50; r++) {
    const f = S.cellForce(c, r), n = S.cellNoise(c, r);
    assert.ok(f >= 0 && f <= 1 && n.x >= -1 && n.x <= 1 && n.y >= -1 && n.y <= 1);
    assert.strictEqual(S.cellForce(c, r), f);
}
console.log("test_shatter: ok");
