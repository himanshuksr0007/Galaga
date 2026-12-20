// Screenshot selection + naming fixtures: node tests/test_shot.mjs
import fs from "fs"; import assert from "assert"; import { execFileSync } from "child_process"; import os from "os"; import path from "path";
const src = fs.readFileSync(new URL("../config/quickshell/galaga/shot/selection.js", import.meta.url), "utf8").replace(".pragma library", "");
const S = new Function(src + "; return { resolve };")();
const none = { x: 10, y: 10, width: 0, height: 0 };
// <=2px never falls back to full screen (region 0, window 1, text 4, qr 5)
for (const m of [0, 1, 4, 5]) {
    assert.strictEqual(S.resolve(m, true, none, 1000, 600), null);
    assert.strictEqual(S.resolve(m, false, { x: 0, y: 0, width: 2, height: 100 }, 1000, 600), null);
    assert.strictEqual(S.resolve(m, false, { x: 0, y: 0, width: 100, height: 2 }, 1000, 600), null);
}
// screen is full; record is full only when explicit
assert.deepStrictEqual(S.resolve(2, false, none, 1000, 600), { x: 0, y: 0, width: 1000, height: 600 });
assert.strictEqual(S.resolve(3, false, none, 1000, 600), null);
assert.deepStrictEqual(S.resolve(3, true, none, 1000, 600), { x: 0, y: 0, width: 1000, height: 600 });
// a real pick is clamped to the stage, and clamping to <=2px refuses
assert.deepStrictEqual(S.resolve(0, false, { x: -50, y: 500, width: 200, height: 200 }, 1000, 600),
    { x: 0, y: 500, width: 150, height: 100 });
assert.strictEqual(S.resolve(1, false, { x: 999, y: 0, width: 100, height: 100 }, 1000, 600), null);

// naming: the mktemp templates Shot.qml uses give two files in one second
const shot = fs.readFileSync(new URL("../config/quickshell/galaga/shot/Shot.qml", import.meta.url), "utf8");
assert.ok(shot.includes("galaga-frozen-XXXXXX") && shot.includes("galaga-shot-read-XXXXXX"));
assert.ok(shot.includes('printf "saved\\t%s"')); // wl-copy failure keeps the saved shot
const dir = fs.mkdtempSync(path.join(os.tmpdir(), "galaga-shot-test-"));
const mk = () => execFileSync("mktemp", ["--suffix=.png", path.join(dir, "shot-2026-01-01_00-00-00-XXXXXX")], { encoding: "utf8" }).trim();
const a = mk(), b = mk();
assert.notStrictEqual(a, b);
assert.ok(a.endsWith(".png") && b.endsWith(".png"));
fs.rmSync(dir, { recursive: true, force: true });
console.log("shot ok");
