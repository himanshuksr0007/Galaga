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
        property string msg: "" // pam notices worth showing verbatim: faillock's "account locked, N minutes left", an expired password; else empty and the face says "invalid password"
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
        // pam also narrates a plain wrong password ("Authentication failure" and kin) -- that
        // is not news, the face's own "invalid password" covers it. Keep only the notices that
        // say something the face cannot: a lockout and how long it lasts, an expired password
        onPamMessage: if (!responseRequired && /lock|unlock|minutes?|seconds?|expired/i.test(message))
            gate.msg = (gate.msg + " " + message).trim()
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
    // virtual keyboards (ydotool and friends) announce their own layout and
    // must not speak for the physical one: a restart used to flip this label
    // to English mid-password. Events are followed by device, and the
    // startup pick is the main keyboard unless it is virtual, else the
    // first physical one
    function virtDev(name) { return /^(gswitch|ydotoold|libvirtualhid|agent-)/i.test(name ?? "") || /virtual/i.test(name ?? ""); }
    Process {
        running: true
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let keys;
                try { keys = JSON.parse(text).keyboards; } catch (e) { return; }
                const main = keys?.find(k => k.main && !shell.virtDev(k.name)) ?? keys?.find(k => !shell.virtDev(k.name));
                if (main?.active_keymap) shell.layout = shell.short(main.active_keymap);
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(e) {
            if (e.name !== "activelayout") return;
            const at = e.data.indexOf(",");
            if (at < 0 || shell.virtDev(e.data.slice(0, at))) return;
            shell.layout = shell.short(e.data.slice(at + 1));
        }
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
