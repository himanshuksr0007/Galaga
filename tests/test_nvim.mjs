// Neovim palette export (nvim.js + colors/galaga.lua): node tests/test_nvim.mjs
import fs from "fs"; import assert from "assert";
const src = fs.readFileSync(new URL("../config/quickshell/galaga/nvim.js", import.meta.url), "utf8").replace(".pragma library", "");
const N = new Function(src + "; return { isMono, palette };")();

// mono is the nothing palette only
assert.strictEqual(N.isMono("", 0), true);
assert.strictEqual(N.isMono("wall", 0), true);  // no tones: same greys
assert.strictEqual(N.isMono("wall", 2), false);
assert.strictEqual(N.isMono("scheme", 0), false);

const ansi = Array.from({ length: 20 }, (_, i) => "#" + i.toString(16).padStart(6, "0"));
const p = N.palette({ mono: true, light: false, bg: "#000000", s1: "#0E0E0E", s2: "#1A1A1A",
    s3: "#2A2A2A", mute: "#4A4A4A", grey: "#8C8C8C", fg: "#F2F2F2", ink: "#000000",
    accent: "#D71921", red: "#D71921", ansi });
assert.deepStrictEqual(Object.keys(p),
    ["mono", "light", "bg", "s1", "s2", "s3", "mute", "grey", "fg", "ink", "accent", "red", "ansi"]);
assert.strictEqual(p.ansi.length, 16);
const round = JSON.parse(JSON.stringify(p));
assert.strictEqual(round.mono, true);
assert.strictEqual(round.fg, "#F2F2F2");

// the colorscheme reads exactly this file and reloads on the signal
const lua = fs.readFileSync(new URL("../config/nvim/colors/galaga.lua", import.meta.url), "utf8");
assert.ok(lua.includes("vim.g.colors_name = 'galaga'"));
assert.ok(lua.includes("~/.config/demonshot/nvim.json"));
assert.ok(lua.includes("pattern = 'SIGUSR1'"));
assert.ok(lua.includes("vim.g.galaga_palette"));
assert.ok(!/glyph/i.test(lua), "no glyph leftovers in the renamed scheme");
// every key the scheme reads from the json is one the writer writes
for (const key of ["mono", "light", "bg", "s1", "s2", "s3", "mute", "grey", "fg", "ink", "accent", "red", "ansi"])
    assert.ok(lua.includes("p." + key) || lua.includes(key + " ="), "scheme uses " + key);

console.log("nvim ok");
