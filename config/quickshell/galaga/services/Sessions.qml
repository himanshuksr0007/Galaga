pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Claude Code sessions, written by sessions.py from Claude Code hooks
// (~/.claude/settings.json, see README). State: working, ask (permission
// prompt or a question), done (finished, not seen yet), idle. Without the
// hooks the list stays empty and the bar part renders nothing at all.
// ack() on a dot click: done becomes idle. The prune timer runs only while
// a session exists, so an idle desktop spawns nothing.
Singleton {
    id: root

    readonly property string script: decodeURIComponent(Qt.resolvedUrl("sessions.py").toString().replace("file://", ""))
    property var list: [] // [{ id, name, state, born, at }], waiting first, then oldest
    readonly property int waiting: list.filter(s => needs(s)).length

    function needs(s) { return s.state === "ask" || s.state === "done"; }
    function ack() { if (list.some(s => s.state === "done")) run(["ack"]); }
    function run(args) { Quickshell.execDetached(["/usr/bin/python3", "-I", script, ...args]); }

    FileView {
        id: fv
        readonly property string cache: Quickshell.env("XDG_CACHE_HOME")?.startsWith("/") ? Quickshell.env("XDG_CACHE_HOME") : Quickshell.env("HOME") + "/.cache"
        path: cache + "/galaga/claude-sessions.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let j;
            try { j = JSON.parse(text()); } catch (e) { return; }
            root.list = Object.entries(j.sessions ?? {}).map(([id, s]) => Object.assign({ id }, s))
                .sort((a, b) => (root.needs(b) - root.needs(a)) || (a.born - b.born));
        }
        onLoadFailed: root.list = []
    }
    // first run: ~/.cache/galaga may not exist when the shell starts, and the watcher
    // silently ignores a missing path -- retry until the first hook creates the file
    Timer { interval: 30000; repeat: true; running: !fv.loaded; onTriggered: fv.reload() }

    // a session killed without SessionEnd stays in the file until its pid is checked
    Timer { interval: 30000; running: root.list.length > 0; repeat: true; onTriggered: root.run(["prune"]) }
}
