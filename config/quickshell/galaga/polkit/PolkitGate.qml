import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Polkit
import qs
import qs.components
import "agent.js" as Agent

// Galaga's polkit agent, opt-in (settings -> features, off by default).
// This component is loaded only while the toggle is on. Takeover is
// ordered: polkit-gnome is stopped first, then the agent registers;
// if registration still fails after one retry, the toggle reverts and
// shell.qml starts polkit-gnome again -- the session is never left
// without an agent. At login execs.lua reads the persisted toggle and
// does not start polkit-gnome at all while it is on (any read failure
// starts it). The dialog always shows what is being authorised, the
// prompt, and PAM's supplementary message, all as plain text; the
// password is cleared on submit, cancel, failure and timeout, and is
// never logged or stored.
Scope {
    id: root

    property bool retried: false
    property bool wasRegistered: false
    property bool submitted: false
    property var scr: null
    readonly property var flow: agentLoader.item?.agent?.flow ?? null
    readonly property bool active: agentLoader.item?.agent?.isActive ?? false
    readonly property bool registered: agentLoader.item?.agent?.isRegistered ?? false
    readonly property bool responseRequired: flow?.isResponseRequired ?? false
    readonly property bool failed: flow?.failed ?? false

    Component.onCompleted: stopGnome.exec(["pkill", "-u", Quickshell.env("USER") || "",
        "-f", "(^|/)polkit-gnome-authentication-agent-1( |$)"])

    Process {
        id: stopGnome
        // exit 1 just means polkit-gnome was not running (the login path)
        onExited: {
            agentLoader.active = true;
            grace.restart();
        }
    }

    Timer {
        id: grace
        interval: 2500
        onTriggered: {
            const verdict = Agent.graceVerdict(root.registered, root.retried);
            if (verdict === "ok") return;
            if (verdict === "retry") {
                root.retried = true;
                agentLoader.active = false;
                stopGnome.exec(["pkill", "-u", Quickshell.env("USER") || "",
                    "-f", "(^|/)polkit-gnome-authentication-agent-1( |$)"]);
                return;
            }
            root.fallback();
        }
    }

    // registration is impossible here (another agent holds it, or this
    // Quickshell build has no working Polkit service): hand the job
    // back. Reverting the toggle unloads this component, and shell.qml
    // starts polkit-gnome once the unload has settled
    function fallback() {
        grace.stop();
        Quickshell.execDetached(["notify-send", "-a", "Galaga", "Authentication",
            "The Galaga prompt couldn't register. The GNOME prompt is back on."]);
        Theme.state.featPolkit = false;
    }

    onRegisteredChanged: {
        if (registered) {
            wasRegistered = true;
            grace.stop();
        } else if (wasRegistered && agentLoader.active) {
            fallback();
        }
    }
    onActiveChanged: {
        submitted = false;
        input.text = "";
        if (active) {
            const mon = Hyprland.focusedMonitor;
            scr = Quickshell.screens.find(s => s.name === mon?.name) ?? Quickshell.screens[0];
            idle.restart();
            Qt.callLater(input.forceActiveFocus);
        } else {
            idle.stop();
        }
    }
    onResponseRequiredChanged: {
        if (responseRequired) {
            submitted = false;
            input.text = "";
            if (active) Qt.callLater(input.forceActiveFocus);
        }
    }
    onFailedChanged: if (failed && active) shake.restart()

    // a request nobody answers must not hold the screen forever:
    // cancel it (auth fails closed) after two idle minutes
    Timer {
        id: idle
        interval: 120000
        onTriggered: root.cancel()
    }

    function submit() {
        if (!flow || !responseRequired || submitted) return;
        submitted = true;
        idle.restart();
        flow.submit(input.text);
        input.text = "";
    }
    function cancel() {
        input.text = "";
        submitted = false;
        // PAM may ignore a cancel that lands after a submit; keep the
        // idle timer armed so the dialog still cannot stick forever.
        // It stops when the request actually ends (onActiveChanged)
        if (active) idle.restart();
        if (flow) flow.cancelAuthenticationRequest();
    }

    Loader {
        id: agentLoader
        active: false
        sourceComponent: Component {
            Item {
                property alias agent: agent
                PolkitAgent {
                    id: agent
                    path: "/org/galaga/PolkitAgent"
                }
            }
        }
    }

    PanelWindow {
        id: panel
        screen: root.scr
        visible: root.active
        anchors { left: true; right: true; top: true; bottom: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "galaga-polkit"

        Stage {
            Rectangle { anchors.fill: parent; color: Theme.scrim }
            MouseArea { anchors.fill: parent; onClicked: input.forceActiveFocus() }

            Rectangle {
                id: card
                width: 440
                height: col.height + 56
                anchors.centerIn: parent
                radius: Theme.corner(32)
                color: Theme.s1
                border { width: 1; color: root.failed ? Theme.red : Theme.s2 }
                transform: Translate { x: shakeX.value }
                QtObject { id: shakeX; property real value: 0 }
                SequentialAnimation {
                    id: shake
                    NumberAnimation { target: shakeX; property: "value"; to: -8; duration: 35 }
                    NumberAnimation { target: shakeX; property: "value"; to: 8; duration: 50 }
                    NumberAnimation { target: shakeX; property: "value"; to: 0; duration: 55 }
                }

                Column {
                    id: col
                    x: 28
                    y: 28
                    width: parent.width - 56
                    spacing: 14

                    Lb { text: "authentication required"; color: Theme.fg }
                    // what is being authorised -- never ask for a password blind
                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 6
                        elide: Text.ElideRight
                        text: root.flow?.message || "Authentication is required to perform this action."
                        font { family: Theme.ui; pixelSize: 16 }
                        color: Theme.fg
                    }
                    Text {
                        visible: text.length > 0
                        textFormat: Text.PlainText
                        text: Agent.identityName(root.flow?.selectedIdentity)
                            ? "as " + Agent.identityName(root.flow?.selectedIdentity) : ""
                        font { family: Theme.mono; pixelSize: 12 }
                        color: Theme.grey
                    }
                    Text {
                        visible: text.length > 0
                        width: parent.width
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        text: root.flow?.supplementaryMessage || ""
                        font { family: Theme.ui; pixelSize: 13 }
                        color: (root.flow?.supplementaryIsError ?? false) || root.failed ? Theme.red : Theme.grey
                    }
                    Lb {
                        visible: root.failed && !(root.flow?.supplementaryMessage)
                        text: "that didn't work · try again"
                        color: Theme.red
                    }

                    // the prompt, then the field it asks for
                    Text {
                        visible: root.responseRequired
                        textFormat: Text.PlainText
                        text: root.flow?.inputPrompt || "Password"
                        font { family: Theme.ui; pixelSize: 13 }
                        color: Theme.grey
                    }
                    Rectangle {
                        visible: root.responseRequired
                        width: parent.width
                        height: 48
                        radius: Theme.corner(16)
                        color: Theme.s2
                        border { width: 1; color: input.activeFocus ? Theme.fg : Theme.s3 }
                        TextInput {
                            id: input
                            anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true
                            echoMode: (root.flow?.responseVisible ?? false) ? TextInput.Normal : TextInput.Password
                            passwordCharacter: "•"
                            readOnly: root.submitted
                            font { family: Theme.ui; pixelSize: 16 }
                            color: Theme.fg
                            selectionColor: Theme.s3
                            selectedTextColor: Theme.fg
                            onTextChanged: if (root.active) idle.restart()
                            onAccepted: root.submit()
                            Keys.onPressed: e => {
                                if (e.key === Qt.Key_Escape) { root.cancel(); e.accepted = true; }
                            }
                        }
                        Lb {
                            anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                            visible: input.text.length === 0
                            text: root.submitted ? "checking…" : ""
                        }
                    }
                    Lb {
                        visible: !root.responseRequired && !root.submitted
                        text: "waiting… · esc to cancel"
                    }

                    Row {
                        anchors.right: parent.right
                        spacing: 10
                        Rectangle {
                            width: cancelLb.width + 32
                            height: 40
                            radius: Theme.corner(20)
                            color: "transparent"
                            border { width: 1; color: Theme.s3 }
                            Lb { id: cancelLb; anchors.centerIn: parent; text: "cancel"; color: Theme.fg }
                            TapHandler { onTapped: root.cancel() }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                        Rectangle {
                            visible: root.responseRequired
                            width: okLb.width + 32
                            height: 40
                            radius: Theme.corner(20)
                            color: Theme.fg
                            Lb { id: okLb; anchors.centerIn: parent; text: "authenticate"; color: Theme.ink }
                            TapHandler { onTapped: root.submit() }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }
                }
            }

            // Esc cancels even while PAM wants no response (a fingerprint
            // or key touch through PAM still shows its prompt above)
            Item {
                anchors.fill: parent
                focus: root.active && !root.responseRequired
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_Escape) { root.cancel(); e.accepted = true; }
                }
            }
        }
    }
}
