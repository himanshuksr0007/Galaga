pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import "lyrics.js" as L

// Synced lyrics from lrclib.net, opt-in only. `active` is bound in
// shell.qml to the persisted toggle AND the deck being open with its
// media section present, so with the toggle off (the default) or the
// deck closed no request is ever made and no track metadata leaves the
// machine. Turning off or closing kills curl and clears everything;
// nothing is cached on disk. Metadata travels in a curl config on
// stdin rather than argv, where ps would show it to other local users
// (see lyrics.js).
Singleton {
    id: root

    property bool active: false
    readonly property string title: Media.title
    readonly property string artist: Media.artist
    readonly property string album: Media.album
    readonly property real length: Media.player?.length ?? 0
    readonly property string key: title ? title + "\n" + artist + "\n" + album + "\n" + Math.round(length) : ""

    property string status: "idle"   // idle | loading | ok | plain | none | instrumental | error
    property var lines: []           // [{ t: seconds, s: text }]
    property string plain: ""
    property string loadedKey: ""
    property string fetchKey: ""

    readonly property int index: L.indexAt(lines, Media.position)

    onActiveChanged: {
        if (!active) {
            proc.running = false;
            deb.stop();
            lines = [];
            plain = "";
            status = "idle";
            loadedKey = "";
            fetchKey = "";
            proc.payload = "";
        } else {
            deb.restart();
        }
    }
    onKeyChanged: {
        if (!title) { proc.running = false; deb.stop(); lines = []; plain = ""; status = "idle"; return; }
        if (key !== loadedKey) { lines = []; plain = ""; if (status !== "loading") status = "idle"; }
        if (active) deb.restart();
    }
    Timer { id: deb; interval: 400; onTriggered: root.fetch() }

    function fetch() {
        if (!L.shouldFetch(active, title, key, loadedKey)) return;
        fetchKey = key;
        status = "loading";
        ask("get");
    }

    function ask(mode) {
        proc.mode = mode;
        proc.payload = L.config(mode, title, artist, album, length);
        // capped and time-boxed; no -L, so no redirect can downgrade the
        // request or wander off lrclib.net
        proc.exec(["curl", "-sG", "--max-time", "8", "--max-filesize", "1048576",
                   "--proto", "=https", "-A", "galaga-shell", "-K", "-"]);
    }

    function use(o) {
        loadedKey = fetchKey;
        lines = [];
        plain = "";
        if (!o) { status = "none"; return; }
        if (o.instrumental) { status = "instrumental"; return; }
        if (o.syncedLyrics) {
            lines = L.parse(o.syncedLyrics);
            if (lines.length) { status = "ok"; return; }
            lines = [];
        }
        if (o.plainLyrics) { plain = String(o.plainLyrics); status = "plain"; return; }
        status = "none";
    }

    function done(mode, text) {
        if (!active || fetchKey !== key) return; // closed, off, or the track changed meanwhile
        let o = null;
        try { o = JSON.parse(text); } catch (e) { status = "error"; return; }
        if (mode === "get") {
            if (o && o.id) use(o);
            else ask("search");
            return;
        }
        use(L.pick(o, length));
    }

    Process {
        id: proc
        property string mode: "get"
        property string payload: ""
        stdinEnabled: true
        onStarted: { write(payload); payload = ""; stdinEnabled = false; }
        onExited: stdinEnabled = true
        stdout: StdioCollector { onStreamFinished: root.done(proc.mode, text) }
    }
}
