pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs

// note reminders, resident while the feature is on: deadlines persist in
// Theme.state.noteReminders (filename -> epoch ms) and a 1 s timer runs
// only while one is pending. The panel unloads on close; this does not.
// Delivery is a normal-urgency notification from "Galaga" with the
// summary "Note reminder" and the note's first line as the body: it
// respects do-not-disturb and essential mode like everything else, and
// the lock peek only ever carries app + summary, never the note text.
// Off -- deadlines are kept but dormant; turning the feature back on
// fires overdue ones once, labelled as reminders, never silently dropped
Singleton {
    id: root

    readonly property bool on: Theme.state.featNotes
    readonly property var deadlines: Theme.state.noteReminders
    // resolved once (panel or first pending reminder) and cached in state,
    // so login never spawns python for a feature nobody opened
    property string directory: Theme.state.noteDir
    onDirectoryChanged: if (directory && Theme.state.noteDir !== directory) Theme.state.noteDir = directory
    property double now: Date.now()

    function pending(name) { return !!name && deadlines[name] > 0; }

    function remaining(name) {
        const seconds = Math.max(0, Math.ceil((deadlines[name] - now) / 1000));
        return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
    }

    function schedule(name, minutes) {
        if (!name || !Number.isInteger(minutes) || minutes < 1 || minutes > 1440) return;
        Theme.state.noteReminders = Object.assign({}, deadlines, { [name]: Date.now() + minutes * 60000 });
    }

    function cancel(name) {
        if (!pending(name)) return;
        const next = Object.assign({}, deadlines);
        delete next[name];
        Theme.state.noteReminders = next;
    }

    onDeadlinesChanged: { now = Date.now(); ensureDir(); }
    onOnChanged: ensureDir()
    Component.onCompleted: ensureDir()

    function ensureDir() {
        if (!on || directory || !Object.keys(deadlines).length || dirP.running) return;
        dirP.exec(["python3", Quickshell.shellPath("note/notes.py"), "directory"]);
    }
    Process {
        id: dirP
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.directory = JSON.parse(text); } catch (e) {}
            }
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.on && root.directory !== "" && Object.keys(root.deadlines).length > 0
        onTriggered: {
            root.now = Date.now();
            const due = Object.keys(root.deadlines).filter(name => root.deadlines[name] <= root.now);
            if (!due.length) return;
            const next = Object.assign({}, root.deadlines);
            for (const name of due) delete next[name];
            Theme.state.noteReminders = next;
            // a note trashed or renamed outside the panel simply does not
            // answer; notes.py drops it and the deadline is already gone
            Quickshell.execDetached(["python3", Quickshell.shellPath("note/notes.py"), "remind", root.directory, ...due]);
        }
    }
}
