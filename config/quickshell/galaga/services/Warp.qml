pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs

// Cloudflare WARP (the installer's warp extra: warp-svc + warp-cli, driven from the tray) and
// captive portals. A portal network's sign-in page often never loads while WARP is up -- WARP
// owns the DNS and the routes before the network has let the machine in. But NetworkManager's
// portal check is plain http, so a fake access point can claim "portal" whenever it likes:
// WARP is therefore never dropped on NM's word alone. A notification asks; the click takes
// WARP down and opens the sign-in page; when the network lets the machine through (Full),
// WARP comes back -- the promise is kept in Theme.state, so a shell restart mid-portal does
// not strand it off. No WARP connected (or no warp-cli at all) -- nothing here ever fires:
// the browser meets the portal by itself.
Singleton {
    id: root

    readonly property bool on: true

    property bool seen: false // asked already for this portal episode; None and Full reset it
    property string warp: ""  // last warp-cli status read: "connected" | "disconnected" | "" (no answer)

    Connections {
        target: Networking
        function onConnectivityChanged() { root.check(); }
    }
    Component.onCompleted: check()

    function check() {
        const c = Networking.connectivity;
        if (c === NetworkConnectivity.None || c === NetworkConnectivity.Full) seen = false;
        if (c === NetworkConnectivity.Portal && !seen && !Theme.state.warpPortal) { seen = true; if (!stat.running) stat.running = true; }
        else if (c === NetworkConnectivity.Full && Theme.state.warpPortal && !stat.running) stat.running = true;
    }

    // warp-cli is asked only when the connectivity changes -- no polling of the daemon
    Process {
        id: stat
        command: ["sh", "-c", "warp-cli status 2>/dev/null | sed -n 's/^Status update: //p' | head -1 | tr 'A-Z' 'a-z'"]
        stdout: StdioCollector { onStreamFinished: root.warp = text.trim() }
        onExited: root.act()
    }

    function act() {
        const c = Networking.connectivity;
        if (c === NetworkConnectivity.Portal) {
            if (warp === "connected") ask.running = true;
        } else if (c === NetworkConnectivity.Full && Theme.state.warpPortal) {
            Theme.state.warpPortal = false;
            // turned back on by hand in the meantime -- the promise is kept either way, silently
            if (warp === "disconnected") {
                Quickshell.execDetached(["warp-cli", "connect"]);
                Quickshell.execDetached(["notify-send", "-a", "warp", "WARP", "reconnected"]);
            }
        }
    }

    // notify-send waits for the click and prints the action's name; dismissed or expired --
    // empty, and WARP stays up
    Process {
        id: ask
        command: ["notify-send", "-a", "warp", "-A", "default=disconnect & sign in", "Captive portal", "this network wants a sign-in page, and WARP can block it · click to disconnect WARP and open it"]
        stdout: StdioCollector { onStreamFinished: if (text.trim() === "default") root.signIn() }
    }

    function signIn() {
        if (Networking.connectivity !== NetworkConnectivity.Portal) return;
        Theme.state.warpPortal = true;
        Quickshell.execDetached(["warp-cli", "disconnect"]);
        gate.restart();
    }
    Timer { id: gate; interval: 1500; onTriggered: Qt.openUrlExternally("http://neverssl.com") }

    // after sign-in NM rechecks with a growing backoff of its own -- prod it, so the
    // reconnect lands in seconds, not minutes
    Timer { running: Theme.state.warpPortal; interval: 5000; repeat: true; onTriggered: Networking.checkConnectivity() }
}
