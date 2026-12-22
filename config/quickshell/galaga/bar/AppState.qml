import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs

// one pinned app in the bar's apps group (Theme.state.barApps), no drawing
// of its own. key is a .desktop id; steam and discord carry presets (the
// discord preset covers its clients). Open focuses the most recent window
// or launches; quit is the preset's own shutdown or closing the window --
// never a kill by process name, which can take out unrelated processes
// sharing a truncated comm. A tray-only app with no window is left to the
// background-apps piece
Item {
    id: app

    required property string key
    property bool watch: false // the piece is in a visible bar

    readonly property var preset: ({
        steam: { name: "steam", ids: ["steam"], procs: ["steam"], quitCommand: ["steam", "-shutdown"],
                 match: /^steam$/i },
        discord: { name: "discord", ids: ["discord", "vesktop", "equibop", "legcord", "armcord"],
                   procs: ["Discord", "vesktop", "equibop", "legcord", "armcord"],
                   match: /^(discord|vesktop|equibop|legcord|armcord)$/i }
    })[key] ?? null
    readonly property var ids: preset ? preset.ids : [key]
    // DesktopEntries loads in pieces: reading .values re-runs this as they arrive
    readonly property var entry: DesktopEntries.applications.values.find(e => app.ids.includes(e.id)) ?? null
    readonly property string name: preset?.name ?? entry?.name ?? key
    readonly property string icon: entry?.icon ?? ""
    readonly property var quitCommand: preset?.quitCommand ?? []
    // process comm (15 chars): the preset's, or the entry id's tail
    readonly property var procs: preset ? preset.procs : [key.split(".").pop().slice(0, 15)]
    readonly property var match: {
        if (preset) return preset.match;
        const c = (entry?.startupClass || key).replace(/\.desktop$/i, "")
            .replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        return new RegExp("^" + c + "$", "i");
    }

    // most recently focused window first, minimised last: a visible window
    // is the one open() focuses; the parked one is only picked when it is
    // all the app has, and then open() restores it
    readonly property var win: Hyprland.toplevels.values
        .filter(t => app.match.test(t.lastIpcObject?.class ?? ""))
        .sort((a, b) => ((a.workspace?.name === "special:minimized") - (b.workspace?.name === "special:minimized"))
            || ((a.lastIpcObject?.focusHistoryID ?? 999) - (b.lastIpcObject?.focusHistoryID ?? 999)))[0] ?? null
    readonly property bool installed: !!entry || !!win
    readonly property bool shown: {
        const w = app.win?.lastIpcObject?.workspace;
        return !!w && Hyprland.monitors.values.some(m => m.activeWorkspace?.id === w.id
            || m.lastIpcObject?.specialWorkspace?.id === w.id);
    }
    // a live process with no window (steam or a chat client in the tray):
    // pgrep by comm, only while watched and only while there is no window
    property bool running: false
    readonly property bool alive: !!win || running
    readonly property string status: win ? (shown ? "on screen" : "hidden") : running ? "in tray" : "closed"
    readonly property bool canQuit: quitCommand.length > 0 || !!win
    function refresh() { if (watch && !win && procs.length && !probe.running) probe.running = true; }
    Process {
        id: probe
        // procs are our own literals or a desktop id tail; quoted either way
        command: ["sh", "-c", "pgrep -x \"$1\" >/dev/null", "galaga-pgrep",
                  "(" + app.procs.map(p => p.replace(/[^A-Za-z0-9_.-]/g, "")).join("|") + ")"]
        onExited: code => app.running = code === 0
    }
    Timer {
        interval: Theme.perfLite ? 12000 : 4000
        repeat: true
        running: app.watch && !app.win
        triggeredOnStart: true
        onTriggered: app.refresh()
    }
    Timer { id: after; interval: 1500; onTriggered: app.refresh() }

    function open() {
        if (!win) { if (entry) entry.execute(); return; }
        // a minimised window restores, it does not surface: focusing it
        // would show special:minimized itself. Same restore as the deck's
        // minimised section -- genie first refusal, else the plain move
        // onto the workspace being looked at
        if (win.workspace?.name === "special:minimized") {
            const ws = Hyprland.focusedWorkspace;
            if (ws && !(Theme.state.featGenieBack && GenieLink.handler && GenieLink.handler(win.address, ws.id)))
                Hyprland.dispatch(`hl.dsp.window.move({ window = "address:0x${win.address}", workspace = "${ws.id}", follow = true })`);
            return;
        }
        Hyprland.dispatch(`hl.dsp.focus({ window = "address:0x${win.address}" })`);
    }
    function quit() {
        after.restart();
        if (quitCommand.length) { Quickshell.execDetached(quitCommand); return; }
        // a visible window's quit goes through Circle Shatter first (the
        // same canonical close the keybinds use); minimised/background and
        // preset shutdowns never animate -- ShatterLink declines them
        if (win && !(ShatterLink.handler && ShatterLink.handler(win.address)))
            Hyprland.dispatch(`hl.dsp.window.close({ window = "address:0x${win.address}" })`);
    }
}
