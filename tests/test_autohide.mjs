// Bar auto-hide pure logic (bar/autohide.js): node tests/test_autohide.mjs
import fs from "fs"; import assert from "assert";
const src = fs.readFileSync(new URL("../config/quickshell/galaga/bar/autohide.js", import.meta.url), "utf8").replace(".pragma library", "");
const A = new Function(src + "; return { EDGE, wanted, shown, maskSize, pillOffset, islandPad };")();

// always is the default and is wanted unconditionally: menubar unchanged
assert.strictEqual(A.wanted("always", 0), true);
assert.strictEqual(A.wanted("always", 5), true);
assert.strictEqual(A.wanted("", 5), true); // unknown mode behaves as always
// hidden: empty desk shows, any window (floating included) hides
assert.strictEqual(A.wanted("hidden", 0), true);
assert.strictEqual(A.wanted("hidden", 1), false);

assert.strictEqual(A.shown(true, false, false), true);
assert.strictEqual(A.shown(false, true, false), true);  // peek
assert.strictEqual(A.shown(false, false, true), true);  // panel held
assert.strictEqual(A.shown(false, false, false), false);

// mask: full window shown, 4px edge strip hidden, on the bar's own edge
assert.deepStrictEqual(A.maskSize(true, true, 78, 1080), { width: 78, height: 1080 });
assert.deepStrictEqual(A.maskSize(true, false, 78, 1080), { width: 4, height: 1080 });
assert.deepStrictEqual(A.maskSize(false, true, 1920, 78), { width: 1920, height: 78 });
assert.deepStrictEqual(A.maskSize(false, false, 1920, 78), { width: 1920, height: 4 });

// pill slides fully past its edge and back to the resting 14
assert.strictEqual(A.pillOffset(1, 64), 14);
assert.strictEqual(A.pillOffset(0, 64), -64);
assert.strictEqual(A.pillOffset(0.5, 64), -25);

// island pad only while a top bar takes space
assert.strictEqual(A.islandPad(true, true, true, 78), 78);
assert.strictEqual(A.islandPad(true, true, false, 78), 0); // hidden: no empty strip
assert.strictEqual(A.islandPad(false, true, true, 78), 0); // left bar
assert.strictEqual(A.islandPad(true, false, true, 78), 0); // no bar on this screen

console.log("autohide ok");
