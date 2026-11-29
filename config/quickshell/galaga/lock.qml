import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Wayland
import qs.services
import "lock"

// lock -- a separate process, as in demonshot: qs -p .../galaga/lock.qml (called by `rice lock`). Unlocked -- we exit.
// Shell crashed -- the lock lives; lock crashed -- Hyprland keeps the screen covered, SUPER+ALT+L starts it again
ShellRoot {
    id: shell
    // hot-reload recreates WlSessionLock: the old one dies, the process hangs without a screen
    settings.watchFiles: false

    QtObject {
        id: gate
        property string buffer: ""
        property bool fail: false
        property string msg: "" // what pam says besides the prompt: faillock's "account locked, N minutes left", else empty
        property bool leaving: false // password accepted: the surface finishes the exit, then unlockT releases the lock
        readonly property bool busy: pam.active
        function submit() {
            if (!buffer || pam.active || leaving) return;
            msg = "";
            pam.start();
        }
    }

    PamContext {
        id: pam
        config: "lock"
        configDirectory: Quickshell.shellPath("pam")
        onResponseRequiredChanged: if (responseRequired) respond(gate.buffer)
        onPamMessage: if (!responseRequired) gate.msg = (gate.msg + " " + message).trim()
        onCompleted: res => {
            gate.buffer = "";
            if (res === PamResult.Success) {
                Sounds.play("unlock"); // the lock process has its own Sounds -- the settings ride the shared state file
                gate.leaving = true;
                unlockT.start();
            } else gate.fail = true;
        }
    }
    Timer { id: unlockT; interval: 470; onTriggered: lock.locked = false }
    // engaged: a breath after the process starts, so the players (services/SoundFx)
    // have had their moment to decode. The greeter never runs this file -- no sounds there
    Timer { id: lockSnd; interval: 200; onTriggered: Sounds.play("lock") }
    Component.onCompleted: {
        lockSnd.start();
        if (Theme.state.featLiveText)
            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("."), "ipc", "call", "inspect", "close"]);
    }

    property string layout: "en"
    function short(name) { return name.slice(0, 2).toLowerCase(); }
    Process {
        running: true
        command: ["sh", "-c", "hyprctl devices -j | jq -r '.keyboards[] | select(.main) | .active_keymap'"]
        stdout: StdioCollector { onStreamFinished: if (text.trim()) shell.layout = shell.short(text.trim()) }
    }
    Connections {
        target: Hyprland
        function onRawEvent(e) { if (e.name === "activelayout") shell.layout = shell.short(e.data.split(",").pop()); }
    }

    WlSessionLock {
        id: lock
        Component.onCompleted: if (Theme.state.featColourMeter) Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("."), "ipc", "call", "colourmeter", "close"])
        locked: true
        // ponytail: lockedChanged does not arrive after locked = false (quickshell 0.3.2), and secure crashes -- we exit on it
        onSecureChanged: if (!secure) Qt.quit()

        LockSurface { auth: gate; layout: shell.layout }
    }
}
