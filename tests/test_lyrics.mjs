// Synced lyrics pure logic + off-means-no-fetch gate: node tests/test_lyrics.mjs
import fs from "fs"; import assert from "assert";
const src = fs.readFileSync(new URL("../config/quickshell/galaga/services/lyrics.js", import.meta.url), "utf8").replace(".pragma library", "");
const L = new Function(src + "; return { shouldFetch, parse, indexAt, pick, config };")();

// off (or deck closed: active folds both) never fetches, whatever is playing
assert.strictEqual(L.shouldFetch(false, "Song", "k", ""), false);
assert.strictEqual(L.shouldFetch(true, "", "", ""), false);      // no track
assert.strictEqual(L.shouldFetch(true, "Song", "k", "k"), false); // already loaded
assert.strictEqual(L.shouldFetch(true, "Song", "k", ""), true);

// the only place active is set folds in the persisted toggle + deck open,
// and the default is off; no in-card toggle exists as a second home
const shell = fs.readFileSync(new URL("../config/quickshell/galaga/shell.qml", import.meta.url), "utf8");
const deck = fs.readFileSync(new URL("../config/quickshell/galaga/deck/Deck.qml", import.meta.url), "utf8");
const theme = fs.readFileSync(new URL("../config/quickshell/galaga/Theme.qml", import.meta.url), "utf8");
assert.ok(shell.includes('Binding { target: Lyrics; property: "active"; value: deck.lyricsActive }'));
assert.ok(deck.includes("lyricsActive: showing && lyricsWanted"));
assert.ok(deck.includes('lyricsWanted: Theme.state.featLyrics && ids.includes("media")'));
assert.ok(/featLyrics: false/.test(theme));

// LRC parse: multi-timestamp lines, empty line marker, sorted
assert.deepStrictEqual(L.parse("[00:05.5]b\n[00:01][00:09]a\n[00:03]\nnot a line"),
    [{ t: 1, s: "a" }, { t: 3, s: "·" }, { t: 5.5, s: "b" }, { t: 9, s: "a" }]);
assert.deepStrictEqual(L.parse(""), []);

// current line by position
const lines = L.parse("[00:01]a\n[00:05]b\n[00:09]c");
assert.strictEqual(L.indexAt(lines, 0), -1);
assert.strictEqual(L.indexAt(lines, 1), 0);
assert.strictEqual(L.indexAt(lines, 6), 1);
assert.strictEqual(L.indexAt(lines, 99), 2);

// search pick: synced within 3 s, else plain, else nothing
assert.strictEqual(L.pick([{ syncedLyrics: "x", duration: 100 }, { syncedLyrics: "y", duration: 200 }], 198).syncedLyrics, "y");
assert.strictEqual(L.pick([{ syncedLyrics: "x", duration: 100 }], 0).syncedLyrics, "x"); // no length sent
assert.strictEqual(L.pick([{ plainLyrics: "p" }], 100).plainLyrics, "p");
assert.strictEqual(L.pick([], 100), null);
assert.strictEqual(L.pick(null, 100), null);

// metadata rides in the stdin config, escaped, never in argv
const cfg = L.config("get", 'A "quoted" \\ song', "Someone", "Album", 201.6);
assert.ok(cfg.includes('url = "https://lrclib.net/api/get"'));
assert.ok(cfg.includes('track_name=A \\"quoted\\" \\\\ song'));
assert.ok(cfg.includes('duration=202'));
assert.ok(!L.config("search", "t", "a", "al", 1).includes("album_name"));
console.log("lyrics ok");
