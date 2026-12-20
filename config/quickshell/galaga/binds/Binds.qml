import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.components

// keybinds list: Super+/. Same visual family as Clip/Launcher -- search
// pill with a red caret, category chips (Tab), scrollable rows with
// keycaps. The list is written for Galaga's binds (hyprland/keybinds.lua
// and variables.lua); user.lua overrides are not reflected here
PanelWindow {
    id: root

    readonly property var filters: ["all", "shell", "window", "workspace", "apps"]
    readonly property var binds: [
        // shell
        { cat: "shell", keys: ["SUPER"], desc: "Launcher (tap)" },
        { cat: "shell", keys: ["SUPER", "SPACE"], desc: "Deck" },
        { cat: "shell", keys: ["SUPER", "A"], desc: "Quick settings" },
        { cat: "shell", keys: ["SUPER", "N"], desc: "Quick settings" },
        { cat: "shell", keys: ["SUPER", "TAB"], desc: "Desktops overview" },
        { cat: "shell", keys: ["SUPER", "`"], desc: "Exposé: windows on this desktop" },
        { cat: "shell", keys: ["SUPER", "I"], desc: "Settings" },
        { cat: "shell", keys: ["CTRL", "SHIFT", "ESC"], desc: "Task manager" },
        { cat: "shell", keys: ["SUPER", "V"], desc: "Clipboard history" },
        { cat: "shell", keys: ["SUPER", "."], desc: "Emoji, kaomoji, symbols" },
        { cat: "shell", keys: ["SUPER", "SHIFT", "W"], desc: "Wallpapers" },
        { cat: "shell", keys: ["SUPER", "P"], desc: "VPN panel" },
        { cat: "shell", keys: ["SUPER", "/"], desc: "Keybinds list" },
        { cat: "shell", keys: ["SUPER", "ESC"], desc: "Power menu" },
        { cat: "shell", keys: ["CTRL", "ALT", "DEL"], desc: "Power menu" },
        { cat: "shell", keys: ["SUPER", "L"], desc: "Lock" },
        { cat: "shell", keys: ["SUPER", "SHIFT", "L"], desc: "Sleep" },
        { cat: "shell", keys: ["PRINT"], desc: "Screenshot" },
        { cat: "shell", keys: ["SUPER", "SHIFT", "S"], desc: "Screenshot" },
        { cat: "shell", keys: ["SUPER", "SHIFT", "E"], desc: "Edit the last screenshot" },
        { cat: "shell", keys: ["SUPER", "ALT", "R"], desc: "Record screen with sound / stop" },
        { cat: "shell", keys: ["CTRL", "ALT", "R"], desc: "Record screen / stop" },
        { cat: "shell", keys: ["SUPER", "SHIFT", "ALT", "R"], desc: "Record a region / stop" },
        { cat: "shell", keys: ["SUPER", "SHIFT", "T"], desc: "Live text (settings, features)" },
        { cat: "shell", keys: ["SUPER", "CTRL", "M"], desc: "Webcam mirror" },
        { cat: "shell", keys: ["SUPER", "SHIFT", "N"], desc: "Quick notes (settings, features)" },
        { cat: "shell", keys: ["SUPER", "SHIFT", "C"], desc: "Colour picker" },
        { cat: "shell", keys: ["SUPER", "CTRL", "S"], desc: "Share clipboard (LocalSend)" },
        { cat: "shell", keys: ["CTRL", "SHIFT", "ALT", "V"], desc: "Type the last copied text" },
        { cat: "shell", keys: ["ALT", "TAB"], desc: "Window switcher" },
        { cat: "shell", keys: ["SHIFT", "ALT", "TAB"], desc: "Window switcher, backwards" },
        { cat: "shell", keys: ["SUPER", "SHIFT", "M"], desc: "Mute output" },
        { cat: "shell", keys: ["CTRL", "SUPER", "SPACE"], desc: "Play / pause" },
        { cat: "shell", keys: ["CTRL", "SUPER", "="], desc: "Next track" },
        { cat: "shell", keys: ["CTRL", "SUPER", "-"], desc: "Previous track" },
        { cat: "shell", keys: ["CTRL", "SUPER", "ALT", "R"], desc: "Restart the shell" },
        { cat: "shell", keys: ["CTRL", "SUPER", "SHIFT", "R"], desc: "Kill the shell" },

        // window
        { cat: "window", keys: ["SUPER", "←/→/↑/↓"], desc: "Snap window (focus, if snapping is off)" },
        { cat: "window", keys: ["SUPER", "SHIFT", "←/→/↑/↓"], desc: "Move window in direction" },
        { cat: "window", keys: ["SUPER", "Z"], desc: "Snap layouts" },
        { cat: "window", keys: ["SUPER", "SHIFT", "LMB"], desc: "Drag window" },
        { cat: "window", keys: ["SUPER", "LMB"], desc: "Resize window (mouse)" },
        { cat: "window", keys: ["SUPER", "X"], desc: "Resize window (mouse)" },
        { cat: "window", keys: ["SUPER", "- / ="], desc: "Decrease / increase width" },
        { cat: "window", keys: ["SUPER", "SHIFT", "- / ="], desc: "Decrease / increase height" },
        { cat: "window", keys: ["SUPER", "ALT", "←/→/↑/↓"], desc: "Resize window" },
        { cat: "window", keys: ["CTRL", "SUPER", "\\"], desc: "Centre floating window" },
        { cat: "window", keys: ["CTRL", "SUPER", "ALT", "\\"], desc: "Resize to 55% × 70% and centre" },
        { cat: "window", keys: ["SUPER", "F"], desc: "Fullscreen" },
        { cat: "window", keys: ["SUPER", "ALT", "F"], desc: "Maximised" },
        { cat: "window", keys: ["SUPER", "ALT", "SPACE"], desc: "Float centred / tile" },
        { cat: "window", keys: ["SUPER", "SHIFT", "P"], desc: "Pin window" },
        { cat: "window", keys: ["SUPER", "ALT", "\\"], desc: "Picture-in-picture (float + pin)" },
        { cat: "window", keys: ["SUPER", "Q"], desc: "Close window" },
        { cat: "window", keys: ["ALT", "F4"], desc: "Close window (power menu on the desktop)" },
        { cat: "window", keys: ["SUPER", "SHIFT", "U"], desc: "Kill window" },
        { cat: "window", keys: ["SUPER", "ALT", "M"], desc: "Minimise window" },
        { cat: "window", keys: ["SUPER", "ALT", "SHIFT", "M"], desc: "Minimised windows" },
        { cat: "window", keys: ["SUPER", ","], desc: "Toggle window group" },
        { cat: "window", keys: ["SUPER", "U"], desc: "Remove window from group" },
        { cat: "window", keys: ["SUPER", "SHIFT", ","], desc: "Lock group" },
        { cat: "window", keys: ["CTRL", "ALT", "TAB"], desc: "Next window in group" },
        { cat: "window", keys: ["CTRL", "SHIFT", "ALT", "TAB"], desc: "Previous window in group" },

        // workspace
        { cat: "workspace", keys: ["SUPER", "1..0"], desc: "Go to desktop 1..10" },
        { cat: "workspace", keys: ["CTRL", "SUPER", "1..0"], desc: "Go to desktop group 1..10" },
        { cat: "workspace", keys: ["SUPER", "ALT", "1..0"], desc: "Move window to desktop 1..10" },
        { cat: "workspace", keys: ["CTRL", "SUPER", "ALT", "1..0"], desc: "Move window to desktop group 1..10" },
        { cat: "workspace", keys: ["CTRL", "SUPER", "←/→"], desc: "Previous / next desktop" },
        { cat: "workspace", keys: ["SUPER", "PGUP/PGDN"], desc: "Previous / next desktop" },
        { cat: "workspace", keys: ["SUPER", "SCROLL"], desc: "Previous / next desktop" },
        { cat: "workspace", keys: ["SUPER", "ALT", "PGUP/PGDN"], desc: "Move window to previous / next desktop" },
        { cat: "workspace", keys: ["SUPER", "ALT", "SCROLL"], desc: "Move window to previous / next desktop" },
        { cat: "workspace", keys: ["CTRL", "SUPER", "SHIFT", "←/→"], desc: "Move window to previous / next desktop" },
        { cat: "workspace", keys: ["SUPER", "ALT", "S"], desc: "Move window to the special desktop" },
        { cat: "workspace", keys: ["CTRL", "SUPER", "SHIFT", "↑"], desc: "Move window to the special desktop" },
        { cat: "workspace", keys: ["CTRL", "SUPER", "SHIFT", "↓"], desc: "Move window out of the special desktop" },
        { cat: "workspace", keys: ["SUPER", "S"], desc: "Special desktop" },
        { cat: "workspace", keys: ["SUPER", "M"], desc: "Music desktop" },
        { cat: "workspace", keys: ["SUPER", "D"], desc: "Communication desktop" },
        { cat: "workspace", keys: ["SUPER", "R"], desc: "Todo desktop" },

        // apps
        { cat: "apps", keys: ["SUPER", "T"], desc: "Terminal" },
        { cat: "apps", keys: ["SUPER", "W"], desc: "Browser" },
        { cat: "apps", keys: ["SUPER", "E"], desc: "Files" },
        { cat: "apps", keys: ["CTRL", "ALT", "V"], desc: "Audio settings" }
    ]

    property int filter: 0
    property int sel: 0
    readonly property string query: input.text.trim().toLowerCase()
    readonly property var view: binds.filter(b => {
        if (filter !== 0 && b.cat !== filters[filter]) return false;
        if (!query) return true;
        return b.desc.toLowerCase().includes(query)
            || b.cat.toLowerCase().includes(query)
            || b.keys.join(" ").toLowerCase().includes(query);
    })

    onFilterChanged: sel = 0
    onQueryChanged: sel = 0

    property bool shown: false
    property real t: shown ? 1 : 0
    Behavior on t { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }

    // the shell unloads this surface once the close animation lands
    signal dismissed
    property bool wasShown: false
    onTChanged: if (t === 0 && wasShown) { wasShown = false; dismissed(); }

    function open() {
        input.text = "";
        filter = 0;
        sel = 0;
        wasShown = true;
        shown = true;
        input.forceActiveFocus();
    }
    function close() { shown = false; }
    function toggle() { shown ? close() : open(); }
    function move(d) {
        if (!view.length) return;
        sel = Math.max(0, Math.min(sel + d, view.length - 1));
        rows.positionViewAtIndex(sel, ListView.Contain);
    }

    visible: t > 0
    anchors { left: true; right: true; top: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "galaga-binds"

    Rectangle {
        anchors.fill: parent
        color: Theme.scrim
        opacity: root.t
        MouseArea { anchors.fill: parent; onClicked: root.close() }
    }

    Stage {
        id: stage

        Rectangle {
            id: panel
            x: (stage.width - width) / 2
            y: Math.max(14, Math.min(120, (stage.height - height) / 2)) + 24 * (1 - root.t)
            width: Math.min(960, Math.max(280, stage.width - 28))
            height: Math.min(820, Math.max(120, stage.height - 28))
            opacity: root.t
            radius: Theme.corner(44)
            color: Theme.s1
            border { width: 1; color: Theme.s2 }
            MouseArea { anchors.fill: parent }

            Rectangle {
                id: search
                x: 34
                y: 30
                width: parent.width - 68
                height: 66
                radius: Theme.corner(33)
                color: Theme.s2

                Icon { id: lens; x: 24; anchors.verticalCenter: parent.verticalCenter; text: "\u{F0349}"; color: Theme.grey; font.pixelSize: 22 }
                TextInput {
                    id: input
                    focus: true
                    anchors { left: lens.right; leftMargin: 16; right: parent.right; rightMargin: 24; verticalCenter: parent.verticalCenter }
                    font { family: Theme.ui; pixelSize: 22 }
                    color: Theme.fg
                    selectionColor: Theme.s3
                    clip: true
                    cursorDelegate: Rectangle {
                        width: 2
                        color: Theme.accent
                        Timer { running: input.activeFocus; interval: 500; repeat: true; onTriggered: parent.opacity = 1 - parent.opacity }
                    }
                    Text {
                        visible: !input.text
                        x: 6
                        text: "Search keybinds"
                        font: input.font
                        color: Theme.mute
                    }
                    Keys.onPressed: e => {
                        const ctrl = e.modifiers & Qt.ControlModifier;
                        if (e.key === Qt.Key_Escape) root.close();
                        else if (e.key === Qt.Key_Tab) root.filter = (root.filter + 1) % root.filters.length;
                        else if (e.key === Qt.Key_Backtab) root.filter = (root.filter + root.filters.length - 1) % root.filters.length;
                        else if (e.key === Qt.Key_Down || (ctrl && e.key === Qt.Key_J)) root.move(1);
                        else if (e.key === Qt.Key_Up || (ctrl && e.key === Qt.Key_K)) root.move(-1);
                        else if (e.key === Qt.Key_PageDown) root.move(8);
                        else if (e.key === Qt.Key_PageUp) root.move(-8);
                        else return;
                        e.accepted = true;
                    }
                }
            }

            Row {
                id: chips
                x: 34
                y: search.y + search.height + 18
                spacing: 6
                Repeater {
                    model: root.filters
                    Rectangle {
                        required property string modelData
                        required property int index
                        width: chip.width + 32
                        height: chip.height + 20
                        radius: height / 2
                        color: root.filter === index ? Theme.fg : "transparent"
                        Lb { id: chip; anchors.centerIn: parent; text: parent.modelData === "workspace" ? "desks" : parent.modelData; px: 11; color: root.filter === parent.index ? Theme.ink : Theme.grey }
                        TapHandler { onTapped: { root.filter = parent.index; input.forceActiveFocus(); } }
                    }
                }
            }

            Row {
                id: head
                visible: panel.width >= 760
                anchors { right: parent.right; rightMargin: 42; verticalCenter: chips.verticalCenter }
                spacing: 10
                Num { anchors.baseline: hlab.baseline; text: root.view.length; font.pixelSize: 30 }
                Lb { id: hlab; text: root.view.length === 1 ? "bind" : "binds" }
            }

            ListView {
                id: rows
                anchors { left: parent.left; leftMargin: 34; right: parent.right; rightMargin: 34; top: chips.bottom; topMargin: 16; bottom: foot.top; bottomMargin: 18 }
                clip: true
                spacing: 4
                model: root.view
                boundsBehavior: Flickable.StopAtBounds
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool on: root.sel === index
                    width: rows.width
                    height: 52

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.corner(18)
                        color: row.on ? Theme.s2 : "transparent"
                    }

                    Row {
                        anchors { left: parent.left; leftMargin: 16; right: keycaps.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
                        spacing: 12

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 8
                            height: 8
                            radius: 4
                            color: row.on ? Theme.accent : Theme.s3
                        }

                        Lb {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 84
                            text: row.modelData.cat
                            px: 10
                            color: row.on ? Theme.grey : Theme.mute
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(40, parent.width - 116)
                            text: row.modelData.desc
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font { family: Theme.ui; pixelSize: 16 }
                            color: row.on ? Theme.fg : Theme.grey
                        }
                    }

                    Row {
                        id: keycaps
                        anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        Repeater {
                            model: row.modelData.keys
                            Rectangle {
                                required property string modelData
                                width: ktext.width + 18
                                height: 28
                                radius: Theme.corner(10)
                                color: row.on ? Theme.fg : Theme.s2
                                border { width: row.on ? 0 : 1; color: Theme.s3 }
                                Text {
                                    id: ktext
                                    anchors.centerIn: parent
                                    text: parent.modelData
                                    textFormat: Text.PlainText
                                    font { family: Theme.mono; pixelSize: 12; weight: Font.Bold }
                                    color: row.on ? Theme.ink : Theme.fg
                                }
                            }
                        }
                    }

                    HoverHandler { onHoveredChanged: if (hovered) root.sel = row.index }
                    TapHandler { onTapped: { root.sel = row.index; input.forceActiveFocus(); } }
                }
            }

            Row {
                id: foot
                anchors { left: parent.left; leftMargin: 42; bottom: parent.bottom; bottomMargin: 24 }
                spacing: 28
                Lb { text: "↑↓ navigate"; px: 11 }
                Lb { text: "tab filter"; px: 11 }
                Lb { text: "esc close"; px: 11 }
            }
        }
    }
}
