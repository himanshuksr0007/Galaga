// The 2D bento placement (config/quickshell/galaga/bento.js): node tests/test_bento.mjs
import fs from "fs"; import assert from "assert";
const src = fs.readFileSync(new URL("../config/quickshell/galaga/bento.js", import.meta.url), "utf8").replace(".pragma library", "");
const B = new Function(src + "; return { pack, serialize, place, add, remove, moveToOff, moveStep, swapKind };")();
const kinds = { weather: 1, calendar: 1, cpu: 1, ram: 1, gpu: 1, disk: 1, battery: 1, buds: 1, player: 2, system: 3, cat: 1, cava: 1 };
const at = (cells, id) => { const c = cells.find(x => x.id === id); return c ? [c.row, c.col] : null; };

// old lists (no "") pack exactly like the old left-to-right flow
{
    const { placed, off } = B.pack(["weather", "calendar", "cpu", "player", "buds", "system"], kinds);
    assert.deepStrictEqual(placed.map(c => [c.id, c.row, c.col]),
        [["weather", 0, 0], ["calendar", 0, 1], ["cpu", 0, 2], ["player", 1, 0], ["buds", 1, 2], ["system", 2, 0]]);
    assert.deepStrictEqual(off, []);
    // a span that does not fit the row leaves the hole and wraps
    const p2 = B.pack(["weather", "calendar", "player"], kinds).placed;
    assert.deepStrictEqual(at(p2, "player"), [1, 0]);
    // overflow goes off-grid, duplicates and unknown ids drop
    const p3 = B.pack(["weather", "calendar", "cpu", "ram", "gpu", "disk", "battery", "buds", "cat", "cava", "cpu", "nope"], kinds);
    assert.deepStrictEqual(p3.off.map(c => c.id), ["cava"]);
    assert.strictEqual(p3.placed.length, 9);
}
// "" holes hold a cell; serialize round-trips placement
{
    const ids = ["cpu", "", "ram", "", "player"];
    const { placed, off } = B.pack(ids, kinds);
    assert.deepStrictEqual(at(placed, "ram"), [0, 2]);
    assert.deepStrictEqual(at(placed, "player"), [1, 1]);
    const back = B.serialize(placed, off);
    assert.deepStrictEqual(B.pack(back, kinds).placed, placed);
    // trailing holes trim, but not when off-grid items follow
    assert.deepStrictEqual(B.serialize(B.pack(["cpu"], kinds).placed, []), ["cpu"]);
    assert.deepStrictEqual(B.serialize(B.pack(["cpu"], kinds).placed, [{ id: "cava", span: 1 }]),
        ["cpu", "", "", "", "", "", "", "", "", "cava"]);
}
// place: free cells, exact swap, shift, displacement, span-3 row swap
{
    const base = ["weather", "calendar", "cpu", "player", "buds"];
    // move cpu to the empty cell beside buds
    let r = B.place(base, kinds, "cpu", 2, 0);
    assert.deepStrictEqual(at(r.placed, "cpu"), [2, 0]);
    assert.deepStrictEqual(at(r.placed, "weather"), [0, 0]); // nobody else moved
    // exact 1-for-1 swap
    r = B.place(base, kinds, "weather", 0, 2);
    assert.deepStrictEqual(at(r.placed, "weather"), [0, 2]);
    assert.deepStrictEqual(at(r.placed, "cpu"), [0, 0]);
    assert.match(r.label, /^swap/);
    // from the tray onto a full row displaces to a hole, labelled
    r = B.place(base, kinds, "ram", 0, 1);
    assert.deepStrictEqual(at(r.placed, "ram"), [0, 1]);
    assert.strictEqual(r.off.length, 0);
    assert.ok(r.label.length > 0);
    // onto a full grid: someone goes off-grid and the label says who
    const full = ["weather", "calendar", "cpu", "ram", "gpu", "disk", "battery", "buds", "cat"];
    r = B.place(full, kinds, "cava", 0, 0);
    assert.deepStrictEqual(at(r.placed, "cava"), [0, 0]);
    assert.strictEqual(r.off.length, 1);
    assert.match(r.label, /^off grid/);
    // span-3 swaps whole rows
    r = B.place(["system", "weather", "calendar"], kinds, "system", 1, 0);
    assert.deepStrictEqual(at(r.placed, "system"), [1, 0]);
    assert.deepStrictEqual(at(r.placed, "weather"), [0, 0]);
    assert.strictEqual(r.label, "swap rows");
    // every result re-packs to itself
    for (const res of [r]) assert.deepStrictEqual(B.pack(res.ids, kinds).placed, res.placed);
}
// add finds a hole without reshuffling; remove and park keep everyone put
{
    const base = ["weather", "", "cpu", "player"];
    let r = B.add(base, kinds, "ram");
    assert.deepStrictEqual(at(r.placed, "ram"), [0, 1]);
    assert.deepStrictEqual(at(r.placed, "player"), [1, 0]);
    r = B.remove(base, kinds, "weather");
    assert.deepStrictEqual(at(r.placed, "cpu"), [0, 2]);
    r = B.moveToOff(base, kinds, "cpu");
    assert.deepStrictEqual(r.off.map(c => c.id), ["cpu"]);
    assert.deepStrictEqual(at(r.placed, "player"), [1, 0]);
    // add to a full grid parks off-grid
    const full = ["weather", "calendar", "cpu", "ram", "gpu", "disk", "battery", "buds", "cat"];
    assert.strictEqual(B.add(full, kinds, "cava").fits, false);
}
// keyboard step and kind swap
{
    const base = ["weather", "calendar", "cpu"];
    let r = B.moveStep(base, kinds, "cpu", 1, 0);
    assert.deepStrictEqual(at(r.placed, "cpu"), [1, 2]);
    r = B.moveStep(base, kinds, "weather", 0, -1); // off the edge: no move
    assert.deepStrictEqual(at(r.placed, "weather"), [0, 0]);
    const sw = B.swapKind(base, kinds, "cpu", Object.keys(kinds));
    assert.strictEqual(sw.nextId, "ram");
    assert.deepStrictEqual(at(B.pack(sw.ids, kinds).placed, "ram"), [0, 2]);
}
console.log("bento ok");
