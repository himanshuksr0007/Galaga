.pragma library
// Pure halves of services/Lyrics.qml, kept testable (tests/test_lyrics.mjs).

// The fetch gate: off, deck closed, no track, or already loaded -- no
// request leaves the machine. `active` already folds in the persisted
// toggle and the deck being open with its media section present.
function shouldFetch(active, title, key, loadedKey) {
    return !!active && !!title && key !== loadedKey;
}

// LRC timestamps -> [{ t: seconds, s: text }], sorted. A line may carry
// several timestamps (a repeated chorus); each becomes its own entry.
function parse(synced) {
    var out = [];
    var rows = String(synced || "").split("\n");
    for (var i = 0; i < rows.length; i++) {
        var rest = rows[i], times = [], m;
        while ((m = /^\[(\d+):(\d+(?:\.\d+)?)\]\s*/.exec(rest)) !== null) {
            times.push(+m[1] * 60 + +m[2]);
            rest = rest.slice(m[0].length);
        }
        for (var j = 0; j < times.length; j++)
            out.push({ t: times[j], s: rest || "·" });
    }
    out.sort(function (a, b) { return a.t - b.t; });
    return out;
}

// The line being sung: the last one whose time has come. The small
// look-ahead covers the 250 ms position poll while lyrics are showing.
function indexAt(lines, position) {
    var p = position + 0.15, lo = 0, hi = lines.length - 1, r = -1;
    while (lo <= hi) {
        var m = (lo + hi) >> 1;
        if (lines[m].t <= p) { r = m; lo = m + 1; } else hi = m - 1;
    }
    return r;
}

// Search fallback: the first synced result within 3 s of the track
// length (any synced result when the player sends no length), else the
// first plain one, else nothing.
function pick(list, length) {
    if (!Array.isArray(list)) return null;
    var i;
    for (i = 0; i < list.length; i++)
        if (list[i].syncedLyrics && (!length || Math.abs((list[i].duration || 0) - length) <= 3))
            return list[i];
    for (i = 0; i < list.length; i++)
        if (list[i].plainLyrics) return list[i];
    return null;
}

// Track metadata goes to curl as a config on stdin, never as argv:
// argv is readable by every local user in ps, stdin is not. Values are
// flattened by Media before they get here (no newlines); quotes and
// backslashes are escaped for curl's config grammar.
function esc(s) {
    return String(s || "").replace(/\\/g, "\\\\").replace(/"/g, '\\"');
}
function config(mode, title, artist, album, duration) {
    var lines = ['url = "https://lrclib.net/api/' + mode + '"',
        'data-urlencode = "track_name=' + esc(title) + '"',
        'data-urlencode = "artist_name=' + esc(artist) + '"'];
    if (mode === "get") {
        lines.push('data-urlencode = "album_name=' + esc(album) + '"');
        lines.push('data-urlencode = "duration=' + Math.round(duration || 0) + '"');
    }
    return lines.join("\n") + "\n";
}
