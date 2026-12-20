import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Services.Notifications
import Quickshell.Wayland
import qs
import qs.components
import qs.settings
import qs.services

// quick settings: Super+A or click the tray. Panel 470 at the right edge, pinned to the bottom, slides in from the right: clock, Wi-Fi/Bluetooth pills,
// round tiles, sliders (filled -- white pill, empty -- dots), mini player, notifications. Windows behind it dim by 35%
PanelWindow {
    id: root

    signal powerRequested
    signal settingsRequested
    signal mirrorRequested

    property bool open: false
    // peeked -- opened by hovering the right edge (Hot): does not take the keyboard, and clicking
    // inside does not pin it -- cursor left the panel, it closes by itself. entered: the cursor
    // actually arrived once, so a still cursor at the edge cannot open-and-close it
    property bool peeked: false
    property bool entered: false
    // the Hot strip's hover, wired in shell.qml: the strip is its own
    // surface and the panel no longer covers the screen, so its hover is
    // reported in instead of read from a zone inside this window
    property bool hot: false
    readonly property bool pointerHere: keep.hovered || hot
    readonly property bool dragging: briSl.dragging || volSl.dragging || bodyScroll.dragging
    readonly property bool typing: root.open && root.pick === "wifi" && !!picker.ask // wi-fi password row is up: hold the panel, take the keyboard
    onPointerHereChanged: if (open && pointerHere) entered = true
    function toggle() { peeked = false; open = !open; }
    function close() { open = false; }
    function peek() {
        if (open) return;
        peeked = true;
        open = true;
    }
    // open list: "wifi" | "bt" -- under the pills (Picker), "rec" -- under the tiles (Rec), "" -- nothing
    property string pick: ""
    // notification keyboard selection: -1 until a nav key is pressed, so a
    // hover-peek shows no highlight. The item is tracked alongside the
    // index: a new arrival prepends and shifts every index, and the
    // selection must stay on the card the user picked
    property int noteSel: -1
    property var noteSelItem: null
    readonly property var noteModel: Notes.list.slice().reverse()
    onNoteModelChanged: {
        if (!open) return;
        const i = noteSelItem ? noteModel.indexOf(noteSelItem) : -1;
        if (i >= 0) noteSel = i;
        else if (noteSel >= 0) setNoteSel(Math.min(noteSel, noteModel.length - 1));
    }
    function setNoteSel(i) {
        noteSel = noteModel.length ? Math.max(0, Math.min(i, noteModel.length - 1)) : -1;
        noteSelItem = noteSel >= 0 ? noteModel[noteSel] : null;
    }
    // a nav key pins the panel: it stops the peek auto-close and takes the
    // keyboard. Peek itself never takes the keyboard -- keys only reach
    // here when the panel was opened by Super+A / bar click (or the
    // password row held it, and then the ask guard below blocks nav)
    function pinNotes() { peeked = false; }
    function ensureNoteVisible() {
        if (noteSel < 0 || noteSel >= notes.count) return;
        if (noteSel === 0) notes.positionViewAtBeginning();
        else if (noteSel === notes.count - 1) notes.positionViewAtEnd();
        else notes.positionViewAtIndex(noteSel, ListView.Contain);
        // the list sits inside the body scroll: bring the card inside the
        // panel viewport too, once the list has settled on it
        Qt.callLater(() => {
            const it = notes.itemAtIndex(root.noteSel);
            if (!it) return;
            const top = it.mapToItem(col, 0, 0).y;
            if (top < bodyScroll.contentY) bodyScroll.contentY = Math.max(0, top);
            else if (top + it.height > bodyScroll.contentY + bodyScroll.height)
                bodyScroll.contentY = Math.max(0, Math.min(bodyScroll.contentHeight - bodyScroll.height, top + it.height - bodyScroll.height));
        });
    }
    function moveNote(delta) {
        if (!noteModel.length) { setNoteSel(-1); return; }
        pinNotes();
        setNoteSel(noteSel < 0 ? (delta >= 0 ? 0 : noteModel.length - 1) : noteSel + delta);
        Qt.callLater(ensureNoteVisible);
    }
    function jumpNote(i) {
        if (!noteModel.length) { setNoteSel(-1); return; }
        pinNotes();
        setNoteSel(i);
        Qt.callLater(ensureNoteVisible);
    }
    function activateNote(i, pin) {
        const it = noteModel[i];
        if (!it) return;
        if (pin) pinNotes();
        const def = it.actions.find(a => a.identifier === "default");
        if (def) def.invoke();
        if (it.tracked) it.dismiss();
    }
    function dismissNote(i) {
        const it = noteModel[i];
        if (!it) return;
        pinNotes();
        if (it.tracked) it.dismiss();
    }
    // Brightness then changes this very monitor (Sys.panelMon, from the panel's own
    // screen, not focus -- a bar click on an unfocused monitor aims it there); on an external one a fresh DDC value is
    // asked for only once the open has settled, so the panel never waits on ddcutil (see Backlight)
    onPickChanged: if (pick !== "") bodyScroll.contentY = 0 // opening a list goes to its top; closing keeps the reader where they were
    onOpenChanged: if (open) { entered = pointerHere; noteSel = -1; noteSelItem = null; Sys.panelMon = root.screen?.name ?? Hyprland.focusedMonitor?.name ?? ""; Sys.pollAir(); if (Sys.panelBriExternal) Backlight.ddcRefreshSoon(); Sys.earRun([]); if (!peeked) { Sounds.play("pop"); panel.forceActiveFocus(); } } else { entered = false; pick = ""; noteSel = -1; noteSelItem = null; bodyScroll.contentY = 0; }
    // cursor 500 ms outside the panel and the Hot strip -- close. entered:
    // the cursor actually arrived once, so a still cursor at the edge
    // cannot open-and-close it
    Timer { interval: 500; running: root.open && root.peeked && root.entered && !keep.hovered && !root.hot && !root.dragging && !root.typing; onTriggered: root.close() }
    // clear all: cards leave one after another (the list applies its
    // removals on the next frame, the sweep flag outlives that)
    property bool sweep: false
    Timer { id: sweepT; interval: 100; onTriggered: root.sweep = false }

    // explicit tween (components/PanelTween): glide in, accelerating out
    PanelTween { id: tween; opened: open }
    readonly property real t: tween.t

    // a strip as wide as the panel, mapped ahead of time: opening only
    // animates, with no new fullscreen surface to wait for (that ate the
    // first frames of the slide), and each frame redraws this strip, not
    // the whole screen. The dim is its own surface below. Gone over a
    // true fullscreen window on this screen unless open, like Hot: an
    // idle overlay there blocks direct scanout. The strip never exceeds
    // the screen, so a narrow second monitor keeps the clamped panel
    readonly property bool full: {
        const wsId = Hyprland.monitorFor(root.screen)?.activeWorkspace?.id ?? -1;
        return wsId > 0 && Hyprland.toplevels.values.some(tp => tp.workspace?.id === wsId && (tp.wayland?.fullscreen ?? false));
    }
    visible: !full || open || t > 0
    anchors { right: true; top: true; bottom: true }
    implicitWidth: Math.ceil(Math.min(470 + 14, (root.screen?.width ?? (470 + 14) * Theme.s) / Theme.s) * Theme.s)
    mask: Region { item: root.open ? zone : null }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open && (!peeked || typing) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "galaga-quick"

    // windows behind dim by 35%, a click there closes. Top layer, so it
    // is always under the panel; the fade is just the window's clear
    // colour, no fullscreen quad to blend. Same namespace: the no_anim
    // layer rule covers both surfaces
    PanelWindow {
        screen: root.screen
        visible: root.t > 0
        anchors { left: true; right: true; top: true; bottom: true }
        exclusionMode: ExclusionMode.Ignore
        color: Qt.rgba(0, 0, 0, 0.35 * root.t)
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "galaga-quick"
        MouseArea { anchors.fill: parent; onClicked: root.close() }
    }

    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var net: wifi?.networks.values.find(n => n.connected) ?? null
    readonly property var bt: Bluetooth.defaultAdapter
    readonly property var btDev: Bluetooth.devices.values.find(d => d.connected) ?? null
    SystemClock { id: clock; precision: SystemClock.Minutes }

    Stage {
        id: stage
        // hover zone: the panel and the strip to the screen edge -- the cursor at the very edge is not considered "left", otherwise it would close
        // and immediately open. The panel is inside the zone, not a sibling: the button's HoverHandler (mode cells, Picker rows) cancels
        // hover of the sibling under it, but not of the ancestor
        Item {
            id: zone
            anchors { right: parent.right; bottom: parent.bottom }
            width: panel.width + 14 // fixed: it is the input mask, the slide does not move it
            height: panel.height + 14
            HoverHandler { id: keep }
            Rectangle {
                id: panel
                // slides in fully from past the screen edge, and back out the
                // same way on the tween's exit timing -- one slide, no second
                // out-slide stacked on it
                anchors { right: parent.right; rightMargin: 14 - (panel.width + 14) * (1 - root.t); bottom: parent.bottom; bottomMargin: 14 }
                width: Math.min(470, stage.width - 28) // narrow/portrait second monitor: never overflow the edge
                // clamped to the screen, header sticky: an over-tall body scrolls under it
                // instead of pushing the clock off the top (the panel is bottom-anchored)
                readonly property real maxH: Math.max(200, stage.height - 28)
                readonly property real bodyMax: Math.max(0, maxH - 44 - header.height - 16)
                height: Math.min(maxH, header.height + 16 + col.height + 44)
                opacity: root.t
                radius: Theme.corner(36)
                color: Theme.s1
                border { width: 1; color: Theme.s2 }
                focus: true
                Keys.onPressed: e => {
                    const ctrl = !!(e.modifiers & Qt.ControlModifier);
                    const shift = !!(e.modifiers & Qt.ShiftModifier);
                    const plain = !ctrl && !(e.modifiers & (Qt.AltModifier | Qt.MetaModifier));
                    if (e.key === Qt.Key_Escape) {
                        if (picker.ask) picker.ask = null; // password row first, panel stays
                        else root.close();
                        e.accepted = true;
                        return;
                    }
                    // no nav while a list is open or the password row is up:
                    // j/k/x belong to the picker and the password field then
                    if (picker.ask || root.pick !== "") return;
                    if (plain && (e.key === Qt.Key_Down || Scan.hit(e, "j"))) root.moveNote(1);
                    else if (plain && (e.key === Qt.Key_Up || Scan.hit(e, "k"))) root.moveNote(-1);
                    else if (e.key === Qt.Key_PageDown || (ctrl && Scan.hit(e, "d"))) root.moveNote(4);
                    else if (e.key === Qt.Key_PageUp || (ctrl && Scan.hit(e, "u"))) root.moveNote(-4);
                    else if (plain && (e.key === Qt.Key_Home || (Scan.hit(e, "g") && !shift))) root.jumpNote(0);
                    else if (plain && (e.key === Qt.Key_End || (Scan.hit(e, "g") && shift))) root.jumpNote(root.noteModel.length - 1);
                    else if (plain && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space)) {
                        if (!root.noteModel.length) return;
                        root.activateNote(root.noteSel >= 0 ? root.noteSel : 0, true);
                    } else if (e.key === Qt.Key_Delete && (shift || ctrl)) {
                        if (!root.noteModel.length) return;
                        root.pinNotes(); Notes.clear();
                    } else if (plain && (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace || Scan.hit(e, "x"))) {
                        if (!root.noteModel.length) return;
                        root.dismissNote(root.noteSel >= 0 ? root.noteSel : 0);
                    } else return;
                    e.accepted = true;
                }
                MouseArea { anchors.fill: parent } // clicking the panel does not close it

                Item {
                    id: header
                    x: 22
                    y: 22
                    width: parent.width - 44
                    height: 54
                        Row {
                            x: 6
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 14
                            Num { anchors.verticalCenter: parent.verticalCenter; text: `${Theme.hh(clock.date)}:${Qt.formatTime(clock.date, "mm")}`; font.pixelSize: 44 }
                            Lb { anchors.verticalCenter: parent.verticalCenter; text: Qt.locale("en_US").toString(clock.date, "ddd d MMM") }
                        }
                        Row {
                            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            spacing: 14
                            Round { visible: Theme.state.featMirror; icon: "\u{F0100}"; onClicked: { root.close(); root.mirrorRequested(); } } // webcam mirror
                            Round { icon: "\u{F0493}"; onClicked: { root.close(); root.settingsRequested(); } } // settings; shells -- in their SHELL
                            Round { icon: "\u{F0425}"; onClicked: { root.close(); root.powerRequested(); } }
                        }
                    }

                Flickable {
                    id: bodyScroll
                    x: 22
                    y: header.y + header.height + 16
                    width: parent.width - 44
                    height: Math.min(col.height, panel.bodyMax)
                    contentWidth: width
                    contentHeight: col.height
                    clip: contentHeight > height
                    interactive: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: col
                    width: parent.width
                    spacing: 16

                    Row {
                        width: parent.width
                        spacing: 12
                        Pill {
                            on: Networking.wifiEnabled
                            icon: on ? "\u{F05A9}" : "\u{F05AA}"
                            name: "Wi-Fi"
                            sub: !on ? "off" : (Networking.connectivity === NetworkConnectivity.Portal ? "sign in · " : "") + (root.net?.name ?? "no network")
                            picked: root.pick === "wifi"
                            onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                            onMenu: root.pick = picked ? "" : "wifi"
                        }
                        Pill {
                            on: root.bt?.enabled ?? false
                            icon: on ? "\u{F00AF}" : "\u{F00B2}"
                            name: "Bluetooth"
                            sub: !on ? "off" : root.btDev?.name ?? "on"
                            picked: root.pick === "bt"
                            onClicked: if (root.bt) root.bt.enabled = !root.bt.enabled
                            onMenu: root.pick = picked ? "" : "bt"
                        }
                    }

                    Fold {
                        id: pf
                        value: root.pick === "wifi" || root.pick === "bt" ? root.pick : ""
                        Picker {
                            id: picker
                            width: parent.width
                            // held content while folding; kind "" once folded
                            // stops the wifi/bt scanning bindings
                            kind: pf.value ? pf.held : ""
                            // ceiling: the clamped body minus the rest of the column (the notifications
                            // below squeeze to nothing first) -- a long list of networks scrolls
                            // inside the picker instead of pushing the header off the top
                            // notes excluded: they squeeze first (their height caps at bodyMax - y)
                            max: Math.max(0, panel.bodyMax
                                - col.children.filter(c => c.visible && c !== pf && c !== notes).reduce((s, c) => s + c.height + col.spacing, 0))
                        }
                    }

                    // Nothing / CMF earbuds (Sys.ear): name and charge, below them ANC -- cells like power modes
                    Column {
                        visible: !!Sys.ear
                        width: parent.width
                        spacing: 10
                        Item {
                            width: parent.width
                            height: 20
                            Lb { x: 6; text: Sys.buds?.name ?? "" }
                            Lb {
                                anchors.right: parent.right
                                rightPadding: 6
                                text: Sys.earBat.map(k => `${k} ${Sys.ear[k]}`).join(" · ")
                                color: Theme.fg
                            }
                        }
                        Rectangle {
                            id: anc
                            visible: Sys.ancModes.length > 0 // Ear (open) -- no noise control at all
                            width: parent.width
                            height: 54
                            radius: Theme.corner(27)
                            color: Theme.s2
                            readonly property real cell: (width - 12) / Sys.ancModes.length
                            readonly property int at: Sys.ancModes.findIndex(m => m[0] === Sys.ear?.mode)
                            Rectangle {
                                visible: anc.at >= 0
                                x: 6 + anc.cell * anc.at
                                y: 6
                                width: anc.cell
                                height: parent.height - 12
                                radius: height / 2
                                color: Theme.fg
                                Behavior on x { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
                            }
                            Repeater {
                                model: Sys.ancModes
                                Item {
                                    id: am
                                    required property var modelData
                                    required property int index
                                    x: 6 + anc.cell * index
                                    width: anc.cell
                                    height: anc.height
                                    Lb { anchors.centerIn: parent; text: am.modelData[1]; color: anc.at === am.index ? Theme.ink : Theme.grey }
                                    TapHandler { onTapped: { Sys.setAnc(am.modelData[0]); } }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }
                            }
                        }
                    }

                    Grid {
                        width: parent.width
                        columns: 4
                        rowSpacing: 14
                        Tile { icon: "\u{F009B}"; name: "dnd"; on: Theme.state.dnd; onClicked: Theme.state.dnd = !Theme.state.dnd }
                        Tile { icon: "\u{F0594}"; name: Sys.nightMode === "auto" ? "night · auto" : "night"; on: Sys.night; onClicked: Sys.toggleNight() }
                        Tile { icon: "\u{F001D}"; name: "airplane"; on: Sys.air; onClicked: Sys.toggleAir() }
                        Tile { icon: "\u{F0176}"; name: "caffeine"; on: Sys.caffeine; onClicked: Sys.caffeine = !Sys.caffeine }
                        Tile { icon: on ? "\u{F036C}" : "\u{F036D}"; name: "mic"; on: Sys.micOn; onClicked: Sys.toggleMic() }
                        Tile { icon: "\u{F044A}"; name: "record"; on: Sys.recording; picked: root.pick === "rec"; onClicked: { if (!Sys.recording && Theme.state.recArea) root.close(); Sys.toggleRec(); } onMenu: root.pick = picked ? "" : "rec" }
                        Tile { icon: "\u{F0483}"; name: "vpn"; on: Sys.vpn; onClicked: Sys.toggleVpn() }
                        Tile { icon: "\u{F050E}"; name: "dark"; on: !Theme.light; onClicked: { Theme.state.themeMode = 0; Theme.setLight(!Theme.light); } }
                    }

                    Fold {
                        value: root.pick === "rec" ? "rec" : ""
                        Rec { width: parent.width; onStart: { if (!Sys.recording && Theme.state.recArea) root.close(); Sys.toggleRec(); } }
                    }

                    Slider { id: briSl; icon: "\u{F00E0}"; visible: Sys.panelBriExternal ? Backlight.ddcOk : Sys.hasBri; value: Sys.panelBri; onMoved: v => Sys.setPanelBri(v) }
                    Slider { id: volSl; icon: Sys.muted ? "\u{F075F}" : "\u{F057E}"; value: Sys.muted ? 0 : Sys.vol; onMoved: v => Sys.setVol(v); picked: root.pick === "out"; onMenu: root.pick = picked ? "" : "out" }
                    Fold {
                        value: root.pick === "out" ? "out" : ""
                        Out { width: parent.width; open: true; folded: true } // right-click the volume slider: the outputs
                    }

                    // power mode, like caelestia: four cells, white fill slides to the selected one; ticks -- strength.
                    // battery saver -- also 60 Hz and no animations, blur or shadows (Rules.modes)
                    // on the right -- game mode, like caelestia (Rules.store.game): no animations, blur, shadows or gaps, tearing
                    Row {
                        width: parent.width
                        spacing: 12
                        Rectangle {
                            id: modes
                            width: parent.width - game.width - 12
                            height: 54
                            radius: Theme.corner(27)
                            color: Theme.s2
                            readonly property real cell: (width - 12) / Rules.modeCount
                            Rectangle {
                                x: 6 + modes.cell * Rules.mode
                                y: 6
                                width: modes.cell
                                height: parent.height - 12
                                radius: height / 2
                                color: Theme.fg
                                Behavior on x { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
                            }
                            Repeater {
                                model: Rules.modeCount
                                Item {
                                    id: mc
                                    required property int index
                                    readonly property bool on: Rules.mode === index
                                    x: 6 + modes.cell * index
                                    width: modes.cell
                                    height: modes.height
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 10
                                        Row {
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 3
                                            Repeater {
                                                model: 4
                                                Rectangle {
                                                    required property int index
                                                    anchors.bottom: parent.bottom
                                                    width: 4
                                                    height: 6 + index * 4
                                                    radius: 2
                                                    color: index <= mc.index ? (mc.on ? Theme.ink : Theme.fg) : (mc.on ? Theme.mute : Theme.s3)
                                                }
                                            }
                                        }
                                        Lb { anchors.verticalCenter: parent.verticalCenter; text: Rules.modes[mc.index].short; color: mc.on ? Theme.ink : Theme.grey }
                                    }
                                    TapHandler { onTapped: { Rules.setMode(mc.index); } }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }
                            }
                        }
                        Rectangle {
                            id: game
                            width: 54
                            height: 54
                            radius: 27
                            color: Rules.store.game ? Theme.fg : Theme.s2
                            Behavior on color { ColorAnimation { duration: Theme.t } }
                            Icon { anchors.centerIn: parent; text: "\u{F0297}"; font.pixelSize: 22; color: Rules.store.game ? Theme.ink : Theme.fg }
                            TapHandler { onTapped: { Rules.store.game = !Rules.store.game; } }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }

                    // mini player
                    Rectangle {
                        visible: !!Media.player
                        width: parent.width
                        height: 86
                        radius: Theme.corner(30)
                        color: Theme.s2
                        Art { id: mart; x: 12; anchors.verticalCenter: parent.verticalCenter; width: 62; height: 62; step: 4; url: Media.player?.trackArtUrl ?? "" }
                        Column {
                            anchors { left: mart.right; leftMargin: 16; right: mctl.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
                            Text { textFormat: Text.PlainText; width: parent.width; maximumLineCount: 1; elide: Text.ElideRight; text: Media.title || "Nothing on"; font { family: Theme.ui; pixelSize: 16; weight: Font.DemiBold } color: Theme.fg }
                            Text { textFormat: Text.PlainText; width: parent.width; maximumLineCount: 1; elide: Text.ElideRight; text: Media.artist; font { family: Theme.ui; pixelSize: 13 } color: Theme.grey }
                        }
                        Controls { id: mctl; anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter } size: 20; play: 44 }
                    }

                    Item {
                        width: parent.width
                        height: 20
                        Lb { x: 6; text: root.noteSel >= 0 && Notes.list.length > 0 ? `notifications · ${root.noteSel + 1}/${Notes.list.length}` : `notifications · ${Notes.list.length}` }
                        Lb {
                            anchors.right: parent.right
                            rightPadding: 6
                            visible: Notes.list.length > 0
                            text: "clear all"
                            color: Theme.fg
                            TapHandler { onTapped: { root.sweep = true; sweepT.restart(); Notes.clear(); } }
                        }
                    }

                    // notification cards, newest on top; did not fit -- scroll
                    ListView {
                        id: notes
                        width: parent.width
                        height: Math.max(0, Math.min(shown, panel.bodyMax - y))
                        // smooth -- by content (clear all, dismiss); the ceiling at once:
                        // a Picker or the player appearing above must not push the header off the top for 350 ms
                        property real shown: contentHeight
                        Behavior on shown { enabled: Rules.moving; NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
                        clip: true
                        spacing: 10
                        // ScriptModel diffs the list, so cards are kept across
                        // changes (not rebuilt) and can animate: a new one
                        // slides in, a dismissed one slides out, the rest
                        // close the gap; clear all sweeps top-down. The
                        // height above still follows contentHeight smoothly,
                        // with the ceiling applied at once
                        model: ScriptModel { values: root.noteModel }
                        add: Transition {
                            enabled: Rules.moving && !Theme.perfLite
                            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide }
                            NumberAnimation { property: "x"; from: 48; to: 0; duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide }
                        }
                        remove: Transition {
                            enabled: Rules.moving && !Theme.perfLite
                            SequentialAnimation {
                                PauseAnimation { duration: root.sweep ? Math.max(0, Math.min(ViewTransition.index, 6)) * 30 : 0 }
                                ParallelAnimation {
                                    NumberAnimation { property: "opacity"; to: 0; duration: 260; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide }
                                    NumberAnimation { property: "x"; to: 96; duration: 260; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide }
                                }
                            }
                        }
                        displaced: Transition {
                            enabled: Rules.moving && !Theme.perfLite
                            NumberAnimation { property: "y"; duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide }
                            NumberAnimation { property: "opacity"; to: 1; duration: Theme.t }
                            NumberAnimation { property: "x"; to: 0; duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide }
                        }
                        boundsBehavior: Flickable.StopAtBounds
                        maximumFlickVelocity: 6000
                        flickDeceleration: 1500

                        // wheel over the cards scrolls the cards, boosted: Hyprland
                        // scales the touchpad by scroll_factor (Rules.store.scroll),
                        // so the boost divides it back out. At either end, or when
                        // the cards fit, the wheel falls through to the body scroll
                        MouseArea {
                            anchors.fill: parent
                            z: -1
                            acceptedButtons: Qt.NoButton
                            onWheel: e => {
                                const maxY = Math.max(notes.originY, notes.originY + notes.contentHeight - notes.height);
                                if (maxY <= notes.originY) { e.accepted = false; return; }
                                const touch = e.phase !== Qt.NoScrollPhase;
                                let dy = 0;
                                if (touch && e.pixelDelta.y !== 0)
                                    dy = e.pixelDelta.y * Math.min(6, Math.max(2.0, 1.4 / Math.max(0.1, Rules.store.scroll / 100)));
                                else
                                    dy = (e.angleDelta.y / 120) * (touch ? 180 : 140);
                                if (dy === 0) { e.accepted = false; return; }
                                const target = notes.contentY - dy;
                                if ((target < notes.originY && notes.contentY <= notes.originY)
                                    || (target > maxY && notes.contentY >= maxY)) { e.accepted = false; return; }
                                notes.cancelFlick();
                                notes.contentY = Math.max(notes.originY, Math.min(maxY, target));
                                e.accepted = true;
                            }
                        }

                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            readonly property var n: modelData
                            readonly property bool sel: root.noteSel === index
                            // essential mode: the unpicked arrive muted -- grey card, and even a
                            // critical one keeps no red here (the red is the picked apps' emphasis)
                            readonly property bool muted: !Notes.essential(n)
                            // a dismissed notification is destroyed at once;
                            // held until its card has slid out
                            RetainableLock { object: n; locked: true }
                            width: notes.width
                            height: body.height + 32
                            radius: Theme.corner(26)
                            color: sel ? Theme.s3 : Theme.s2
                            opacity: muted ? 0.45 : 1
                            border {
                                width: sel ? (!muted && n.urgency === NotificationUrgency.Critical ? 2 : 1)
                                           : (!muted && n.urgency === NotificationUrgency.Critical ? 1 : 0)
                                color: !muted && n.urgency === NotificationUrgency.Critical ? Theme.red : Theme.fg
                            }

                            Rectangle {
                                x: 18
                                y: 16
                                width: 42
                                height: 42
                                radius: 21
                                color: Theme.s3
                                Icon { anchors.centerIn: parent; text: "\u{F009A}"; visible: !nicon.visible }
                                Image {
                                    id: nicon
                                    anchors.centerIn: parent
                                    width: 24
                                    height: 24
                                    visible: status === Image.Ready
                                    source: n.appIcon ? Quickshell.iconPath(n.appIcon, true) : ""
                                    sourceSize: Qt.size(24, 24)
                                    layer.enabled: true
                                    layer.effect: Dm { step: 2 }
                                }
                            }
                            Column {
                                id: body
                                x: 74
                                y: 16
                                width: parent.width - x - 18
                                Lb { width: parent.width; elide: Text.ElideRight; text: `${n.appName || "app"} · ${Notes.ago(n, clock.date.getTime())}`; px: 11 }
                                Text { textFormat: Text.PlainText; width: parent.width; elide: Text.ElideRight; text: n.summary; font { family: Theme.ui; pixelSize: 15; weight: Font.DemiBold } color: Theme.fg }
                                Text {
                                    width: parent.width
                                    visible: !!n.body
                                    topPadding: 2
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                    text: n.body
                                    font { family: Theme.ui; pixelSize: 14 }
                                    color: Theme.grey
                                }
                            }
                            // click -- default action (if any) and dismiss. invoke() closes the notification itself, and with it
                            // this card -- then only through its own reference, and dismiss, only if still alive
                            TapHandler { onTapped: root.activateNote(index) }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }
                }
                }
            }
        }
    }
    // round button in the header
    component Round: Rectangle {
        property string icon
        signal clicked
        width: 44
        height: 44
        radius: 22
        color: Theme.s2
        Icon { anchors.centerIn: parent; text: parent.icon }
        TapHandler { onTapped: { parent.clicked(); } }
    }
    // pill: on -- white, black text. Right click -- list of networks/devices, the chevron shows whether it is open
    component Pill: Rectangle {
        id: pill
        property bool on
        property bool picked
        signal menu
        property string icon
        property string name
        property string sub
        signal clicked
        width: (col.width - 12) / 2
        height: 76
        radius: Theme.corner(38)
        color: on ? Theme.fg : Theme.s2
        Behavior on color { ColorAnimation { duration: Theme.t } }
        Rectangle {
            id: pi
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 52
            height: 52
            radius: 26
            color: pill.on ? Theme.ink : Theme.s3
            Behavior on color { ColorAnimation { duration: Theme.t } }
            Icon { anchors.centerIn: parent; text: pill.icon; font.pixelSize: 22 }
        }
        Column {
            anchors { left: pi.right; leftMargin: 12; right: chev.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            Text { text: pill.name; font { family: Theme.ui; pixelSize: 16; weight: Font.DemiBold } color: pill.on ? Theme.ink : Theme.fg
                Behavior on color { ColorAnimation { duration: Theme.t } } }
            Text {
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: pill.sub
                font { family: Theme.mono; pixelSize: 11; letterSpacing: 0.9; capitalization: Font.AllUppercase }
                color: pill.on ? Theme.ink : Theme.fg
                opacity: 0.6
                Behavior on color { ColorAnimation { duration: Theme.t } }
            }
        }
        Icon {
            id: chev
            anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
            text: "\u{F0140}"
            font.pixelSize: 18
            color: pill.on ? Theme.ink : Theme.fg
            opacity: pill.picked ? 1 : 0.4
            rotation: pill.picked ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
        }
        // one area over the whole pill -- disc, label and chevron zone alike:
        // left click toggles the radio, right click opens the list (menu, the
        // same toggle the chevron advertises). Both buttons are routed here, in
        // one handler, so a right click anywhere on the pill can never fall
        // through to the toggle -- a misclick on the chevron used to kill the
        // radio it was meant to expand.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton)
                    pill.menu();
                else
                    pill.clicked();
            }
        }
    }
    // round tile 68: on -- white circle. Right click -- menu (for record -- recording settings), open -- label white
    component Tile: Column {
        id: tile
        property bool on
        property bool picked
        signal menu
        property string icon
        property string name
        signal clicked
        width: col.width / 4
        spacing: 8
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 68
            height: 68
            radius: 34
            color: tile.on ? Theme.fg : Theme.s2
            Behavior on color { ColorAnimation { duration: Theme.t } }
            Icon { anchors.centerIn: parent; text: tile.icon; font.pixelSize: 24; color: tile.on ? Theme.ink : Theme.fg }
            TapHandler { onTapped: { tile.clicked(); } }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { tile.menu(); } }
        }
        Lb { anchors.horizontalCenter: parent.horizontalCenter; text: tile.name; px: 10; color: tile.picked ? Theme.fg : Theme.grey }
    }
    // slider: filled part -- white pill with an icon, empty -- a row of dots
    component Slider: Rectangle {
        id: sl
        property real value
        property string icon
        property bool picked // right-click -> a menu (volume: the outputs), open -- the number is white
        signal menu
        signal moved(real v)
        readonly property real shown: area.pressed ? area.v : value
        readonly property bool dragging: area.pressed
        width: col.width
        height: 54
        radius: Theme.corner(27)
        color: Theme.s2
        // empty part -- dots with step 11. Not an svg tile: it rasterizes at 11px and blurs with canvas scaling
        Row {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 11 - 2.8
            Repeater {
                model: Math.max(0, Math.floor((sl.width - 20) / 11) + 1)
                Rectangle { width: 2.8; height: 2.8; radius: 1.4; color: Theme.mute }
            }
        }
        Rectangle {
            width: Math.max(height, sl.width * sl.shown)
            height: parent.height
            radius: Theme.corner(27)
            color: Theme.fg
            // key-driven changes (volume/brightness keys while the panel is open)
            // glide to the new level; while dragging the behaviour is off, so
            // the fill stays glued to the cursor
            Behavior on width { enabled: !area.pressed; NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
            Icon { x: 18; anchors.verticalCenter: parent.verticalCenter; text: sl.icon; font.pixelSize: 21; color: Theme.ink }
        }
        Rectangle {
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            width: val.width + 16
            height: val.height + 8
            radius: Theme.corner(10)
            color: Theme.s2
            Lb { id: val; anchors.centerIn: parent; text: Math.round(sl.shown * 100); color: sl.picked ? Theme.fg : Theme.grey }
        }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: { sl.menu(); } }
        MouseArea {
            id: area
            property real v
            property real wacc: 0
            anchors.fill: parent
            preventStealing: true
            function set(x) { v = Math.max(0, Math.min(1, x / width)); sl.moved(v); }
            // no pin on release: a peeked panel never takes the keyboard (except for
            // the password row), so Hyprland never drops the mouse buttons mid-drag
            onPressed: e => set(e.x)
            onPositionChanged: e => set(e.x)
            // wheel: a notch is 5%, a touchpad (it has a gesture phase, a wheel
            // doesn't) four times slower, or a swipe is half the scale. Accumulate
            // to 2%: the touchpad's small steps would be eaten by the highlight
            // rounding, and each one would spawn brightnessctl. No pin: a scroll
            // is not a click, an edge-opened panel closes itself once the cursor leaves. Direction is the
            // fingers', like Qt's Slider: natural scroll (inverted) doesn't flip
            // it, right and away mean more
            onWheel: e => {
                wacc += (e.inverted ? -1 : 1) * (e.angleDelta.y || -e.angleDelta.x) / 120 * 0.05 * (e.phase === Qt.NoScrollPhase ? 1 : 0.25);
                if (Math.abs(wacc) < 0.02)
                    return;
                sl.moved(Math.max(0, Math.min(1, sl.shown + wacc)));
                wacc = 0;
            }
        }
    }
}
