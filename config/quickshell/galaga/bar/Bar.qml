import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs
import qs.components
import qs.services
import qs.settings
import "autohide.js" as AutoHide

// bar: a pill at the left edge or on top -- Theme.state.barAt. First the mark (ring of 16 dots) -- launcher, the center turns red while recording or the microphone is on.
// Workspaces as dots, window title, Doto clock in the center, tray last -- a click opens quick settings.
// At the side everything is a column, on top -- a row. What is in the tray and in what order, whether there is a title -- Theme.state (settings, BAR section)
PanelWindow {
    id: root

    signal markClicked
    signal trayClicked
    signal trayAppsClicked(Item anchor)
    signal soundClicked(var origin)
    signal btClicked(var origin)
    signal wifiClicked(var origin)
    signal powerClicked
    signal clockClicked(var origin)
    signal powerCardClicked(Item anchor)
    signal musicClicked(Item anchor)
    signal storageClicked

    readonly property bool vert: Theme.state.barAt !== "top" // everything but top (and unknown) -- at the left
    anchors { left: true; right: !vert; top: true; bottom: vert }
    implicitWidth: Math.ceil(78 * Theme.s)  // at the side
    implicitHeight: Math.ceil(78 * Theme.s) // on top
    // the strip is reserved, always: tiles, snaps and maximised windows are
    // given a work area that starts past the pill, so nothing slides under
    // the bar. A snapped window's title bar needs more room than the strip
    // alone -- Snap adds that clearance inside its own zones instead
    // (services/Snap.qml), so a maximised window still hugs the strip.
    exclusiveZone: Math.ceil(78 * Theme.s)
    color: "transparent"
    WlrLayershell.namespace: "galaga-bar"

    // ---- auto-hide (Theme.state.barMode = "hidden", off by default): the
    // bar leaves while this screen's desk has windows and returns on an
    // empty desk. Reservation is exclusionMode, not exclusiveZone: the zone
    // stays 78*s so the calendar and tray popovers that read it place
    // correctly even from a peeked bar, while Ignore lets windows stretch
    // into the strip and a peek overlays them with no reflow. In always
    // mode wanted is permanently true, exclusionMode stays Auto (the
    // default), and the menubar is exactly as before. No smart mode, edge
    // zones or desk chips: those need the scrolling layout.
    readonly property bool autohide: Theme.state.barMode === "hidden"
    // this screen's desk, not the focused one: windows on the other
    // monitor must not hide this bar. A shown special workspace decides
    // by its own windows, not the desk under it
    readonly property var monitor: Hyprland.monitorFor(root.screen)
    readonly property int desk: monitor?.lastIpcObject?.specialWorkspace?.id
        ?? monitor?.activeWorkspace?.id ?? root.active
    readonly property int deskWins: Hyprland.toplevels.values
        .filter(t => t.workspace?.id === root.desk).length
    readonly property bool wanted: AutoHide.wanted(Theme.state.barMode, deskWins)
    property bool hovered: false
    property bool peeking: false
    readonly property bool shown: AutoHide.shown(wanted, peeking, Sys.barMenu || powOpen || musOpen)
    property real hideT: shown ? 1 : 0
    Behavior on hideT { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
    // the window stays mapped always, or the edge could not catch the
    // cursor; hidden, its input mask is just the 4px edge strip. Hover
    // alone drives the peek -- no cursor polling
    mask: Region {
        width: AutoHide.maskSize(root.vert, root.shown, root.width, root.height).width
        height: AutoHide.maskSize(root.vert, root.shown, root.width, root.height).height
    }
    exclusionMode: wanted ? ExclusionMode.Auto : ExclusionMode.Ignore
    function syncBarVisible() {
        const name = root.screen?.name;
        if (!name) return;
        const m = Object.assign({}, Sys.barVisible);
        m[name] = root.visible && root.wanted;
        Sys.barVisible = m;
    }
    Component.onCompleted: syncBarVisible()
    Component.onDestruction: {
        const m = Object.assign({}, Sys.barVisible);
        delete m[root.screen?.name ?? ""];
        Sys.barVisible = m;
    }
    onVisibleChanged: syncBarVisible()
    onWantedChanged: {
        syncBarVisible();
        if (wanted) {
            peeking = false;
            holdT.stop();
            hideDelay.stop();
        } else if (hovered) peeking = true;
        else if (peeking) hideDelay.restart();
    }
    Timer { id: holdT; interval: Theme.state.barHoldMs; onTriggered: if (root.hovered && !root.wanted) root.peeking = true }
    Timer { id: hideDelay; interval: 300; onTriggered: if (!root.hovered) root.peeking = false }

    readonly property int active: Hyprland.focusedWorkspace?.id ?? 0
    // six dots, more -- if occupied or a distant one is open
    readonly property int count: Math.min(10, Math.max(6, active, ...Hyprland.workspaces.values.filter(w => w.toplevels.values.length).map(w => w.id)))
    readonly property var top: ToplevelManager.activeToplevel
    readonly property var bat: UPower.displayDevice
    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null

    // hyprland 0.56 with lua: dispatch accepts a lua expression
    function go(ws) { Hyprland.dispatch(`hl.dsp.focus({ workspace = "${ws}" })`); }

    // workspace app icons (settings -> desktop & deck, off by default): an occupied
    // desk shows its two most-recently-focused windows' icons plus a count badge
    // past two; empty desks stay dots. A new window's class lags in lastIpcObject,
    // so open/close/move re-reads the toplevels after a beat -- only while the
    // setting is on; off, this is fully inert and the dots are untouched
    function appIcon(cls) {
        const e = DesktopEntries.heuristicLookup(cls) ?? DesktopEntries.byId(cls);
        return Quickshell.iconPath(e?.icon || cls, "application-x-executable");
    }
    function wsWins(n) {
        const out = [];
        for (const t of Hyprland.toplevels.values) {
            if ((t.workspace?.id ?? -1) !== n) continue;
            const ipc = t.lastIpcObject ?? {};
            out.push({ cls: ipc.class || ipc.initialClass || "application-x-executable", fh: ipc.focusHistoryID ?? 999 });
        }
        out.sort((a, b) => a.fh - b.fh);
        return out.map(o => o.cls);
    }
    Timer { id: wsRefresh; interval: 80; onTriggered: Hyprland.refreshToplevels() }
    Connections {
        target: Hyprland
        enabled: Theme.state.barWsApps
        function onRawEvent(e) {
            if (["openwindow", "closewindow", "movewindow", "movewindowv2"].includes(e.name)) wsRefresh.restart();
        }
    }

    function popoverOrigin(item) {
        if (vert) return null;
        return item.mapToItem(contentItem, 0, 0, item.width, item.height);
    }

    SystemClock { id: clock; precision: SystemClock.Minutes }

    Stage {
        HoverHandler {
            onHoveredChanged: {
                root.hovered = hovered;
                if (hovered) {
                    hideDelay.stop();
                    if (!root.wanted) {
                        if (root.shown) root.peeking = true;
                        else holdT.restart();
                    }
                } else {
                    holdT.stop();
                    if (root.peeking) hideDelay.restart();
                }
            }
        }
        Rectangle {
            id: pill
            x: root.vert ? AutoHide.pillOffset(root.hideT, pill.width) : 14 // slides past the left edge
            y: root.vert ? 14 : AutoHide.pillOffset(root.hideT, pill.height) // ...or the top one
            opacity: root.hideT
            width: root.vert ? 64 : parent.width - 28
            height: root.vert ? parent.height - 28 : 64
            radius: Theme.corner(32)
            color: Theme.s1
            border { width: 1; color: Theme.s2 }

            Notch { onNotch: d => root.go(d > 0 ? "-1" : "+1") }

            // mark: ring of dots, center -- red while something is recording
            Item {
                id: mark
                x: root.vert ? (parent.width - width) / 2 : 18
                y: root.vert ? 18 : (parent.height - height) / 2
                width: 34
                height: 34
                Ring { anchors.fill: parent; n: 16; dot: 3 }
                Rectangle {
                    anchors.centerIn: parent
                    width: 9
                    height: 9
                    radius: 4.5
                    color: Sys.live ? Theme.red : Theme.fg
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.markClicked() }
            }

            // workspaces: the current one stretches into a white pill, occupied ones grey, empty ones -- a line
            Pile {
                id: ws
                x: root.vert ? (parent.width - width) / 2 : mark.x + mark.width + 24
                y: root.vert ? mark.y + mark.height + 24 : (parent.height - height) / 2
                spacing: 8

                Repeater {
                    model: root.count

                    Item {
                        id: wsp
                        required property int index
                        readonly property int n: index + 1
                        readonly property bool busy: (Hyprland.workspaces.values.find(w => w.id === n)?.toplevels.values.length ?? 0) > 0
                        readonly property var wins: Theme.state.barWsApps ? root.wsWins(n) : []
                        readonly property bool occ: wins.length > 0
                        readonly property bool on: root.active === n
                        readonly property int shown: Math.min(2, wins.length)
                        property real len: on ? 28 : 8
                        width: occ ? (root.vert ? 20 : shown * 14 + (shown - 1) * 2 + 8) : (root.vert ? 8 : len)
                        height: occ ? (root.vert ? shown * 14 + (shown - 1) * 2 + 8 : 20) : (root.vert ? len : 8)
                        Behavior on width { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
                        Behavior on height { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
                        // the dot: empty desk, or icons off
                        Rectangle {
                            visible: !wsp.occ
                            anchors.fill: parent
                            radius: 4
                            color: wsp.on ? Theme.fg : wsp.busy ? Theme.grey : Theme.s3
                            Behavior on color { ColorAnimation { duration: Theme.t } }
                        }
                        // occupied desk: hover wash, active ring, icons along the bar
                        Rectangle {
                            visible: wsp.occ
                            anchors.fill: parent
                            radius: Theme.corner(6)
                            color: Theme.s3
                            opacity: wspHov.hovered ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: Theme.t } }
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.corner(6)
                            color: "transparent"
                            border { width: 1.5; color: Theme.fg }
                            opacity: wsp.occ && wsp.on ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: Theme.t } }
                        }
                        Grid {
                            visible: wsp.occ
                            anchors.centerIn: parent
                            columns: root.vert ? 1 : 99
                            spacing: 2
                            Repeater {
                                model: wsp.wins.slice(0, wsp.shown)
                                Image {
                                    required property string modelData
                                    width: 14
                                    height: 14
                                    sourceSize: Qt.size(28, 28)
                                    source: root.appIcon(modelData)
                                    // inactive desks dimmed and desaturated (mono setting);
                                    // the layer is only paid for while it does something
                                    layer.enabled: Theme.state.barWsMono && !wsp.on
                                    layer.effect: MultiEffect { saturation: -1; brightness: -0.12 }
                                }
                            }
                        }
                        Rectangle {
                            visible: wsp.wins.length > 2
                            anchors { right: parent.right; top: parent.top; rightMargin: -4; topMargin: -4 }
                            width: 14
                            height: 14
                            radius: 7
                            color: Theme.fg
                            Lb {
                                anchors.centerIn: parent
                                text: wsp.wins.length > 9 ? "9+" : wsp.wins.length
                                px: 8
                                color: Theme.ink
                            }
                        }
                        HoverHandler { id: wspHov }
                        MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.go(wsp.n) }
                    }
                }
            }

            // window title: from the workspaces to the clock; at the side -- rotated
            Item {
                id: title
                x: root.vert ? (parent.width - width) / 2 : ws.x + ws.width + 24
                y: root.vert ? ws.y + ws.height + 24 : (parent.height - height) / 2
                width: root.vert ? 20 : Math.max(0, clk.x - 24 - x)
                height: root.vert ? Math.max(0, clk.y - 24 - y) : 20
                clip: true
                visible: Theme.state.barTitle
                Lb {
                    x: (parent.width - width) / 2
                    y: (parent.height - height) / 2
                    width: root.vert ? parent.height : parent.width
                    rotation: root.vert ? 90 : 0
                    elide: Text.ElideRight
                    visible: (Hyprland.focusedWorkspace?.toplevels.values.length ?? 0) > 0
                    text: root.top ? `${root.top.appId.split(".").pop()} · ${root.top.title}` : ""
                    px: 11
                }
            }

            // clock: at the side stacked 14 above 32 and the day, on top -- a row. Click -- calendar and focus timer (cal/Cal)
            Pile {
                id: clk
                anchors.centerIn: parent
                TapHandler { onTapped: root.clockClicked(root.popoverOrigin(parent)) }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                Num { text: Theme.hh(clock.date); font.pixelSize: 30 }
                Num { visible: !root.vert; text: ":"; font.pixelSize: 30 }
                Num { text: Qt.formatTime(clock.date, "mm"); font.pixelSize: 30 }
                Lb {
                    topPadding: root.vert ? 8 : 0
                    leftPadding: root.vert ? 0 : 12
                    text: Qt.locale("en_US").toString(clock.date, "ddd d")
                    px: 10
                }
            }

            // Tray in the order set in Desktop & Deck. Notifications open Quick.
            // Sound, Bluetooth, Wi-Fi and battery have their own menus.
            Pile {
                x: root.vert ? (parent.width - width) / 2 : parent.width - width - 22
                y: root.vert ? parent.height - height - 22 : (parent.height - height) / 2
                spacing: 20

                Repeater {
                    model: Theme.state.bar
                    Loader {
                        id: part
                        required property string modelData
                        // Keep the old slot dimensions so saved layouts keep their spacing.
                        readonly property bool reserved: modelData === "mode"
                        readonly property bool barAction: !reserved && modelData !== "power" && modelData !== "focus" && modelData !== "git" && modelData !== "sys" && modelData !== "apps"
                        sourceComponent: reserved ? modeGap : root.parts[modelData] ?? null
                        visible: !!sourceComponent && (modelData !== "battery" || root.bat.isLaptopBattery) && (modelData !== "focus" || Theme.state.featFocus)
                            && (modelData !== "agents" || Sessions.list.length > 0)
                            && (modelData !== "music" || !!Media.player)
                            && (modelData !== "git" || (Theme.state.featDev && Dev.repo !== ""))
                            && (modelData !== "apps" || Theme.state.barApps.length > 0)
                        // the glyphs are small and the tray's spacing leaves 20 px of dead
                        // space between them: the hit area grows 10 px into the gap on
                        // every side, so neighbouring areas meet at the gap's middle and
                        // a press in the space counts for the icon it is closer to. The
                        // layout does not move -- the workspace dots' trick, wider.
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -10
                            enabled: part.barAction
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (part.modelData === "battery") {
                                    root.powerCardClicked(part);
                                    return;
                                }
                                switch (part.modelData) {
                                case "trayApps": root.trayAppsClicked(part); break;
                                case "sound": root.soundClicked(root.popoverOrigin(part)); break;
                                case "bluetooth": root.btClicked(root.popoverOrigin(part)); break;
                                case "wifi": root.wifiClicked(root.popoverOrigin(part)); break;
                                case "agents": Sessions.ack(); break;
                                case "music": root.musicClicked(part); break;
                                default: root.trayClicked();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    readonly property var parts: ({ wifi: wifiC, bluetooth: btC, sound: soundC, notes: notesC, focus: focusC, battery: batC, power: powerC, cat: catC, trayApps: trayAppsC, agents: agentsC, music: musicC, git: gitC, sys: sysC, apps: appsC })
    Component {
        id: trayAppsC
        Icon {
            text: "\u{F0143}"
            width: 16
            font.pixelSize: 16
            horizontalAlignment: Text.AlignHCenter
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: "background apps"
            Accessible.onPressAction: root.trayAppsClicked(parent)
            Keys.onReturnPressed: root.trayAppsClicked(parent)
            Keys.onEnterPressed: root.trayAppsClicked(parent)
            Keys.onSpacePressed: root.trayAppsClicked(parent)
        }
    }
    // Claude Code sessions (services/Sessions): a dot per session, waiting first --
    // grey working, unlit idle, breathing red when one finished unseen or waits on
    // an answer. No sessions, no part at all; a click marks finished ones seen
    Component {
        id: agentsC
        Pile {
            spacing: 6
            Repeater {
                model: Sessions.list.slice(0, 5)
                Rectangle {
                    required property var modelData
                    readonly property bool needs: Sessions.needs(modelData)
                    width: 6
                    height: 6
                    radius: 3
                    color: needs ? Theme.red : modelData.state === "working" ? Theme.grey : Theme.s3
                    // breathing on a timer, not an animation: the bar must not redraw at vsync for a dot
                    property real phase: 0
                    opacity: needs && !Theme.perfLite ? 0.675 + 0.325 * Math.cos(phase * Math.PI / 0.9) : 1
                    Timer { running: parent.needs && !Theme.perfLite; interval: 50; repeat: true; onTriggered: parent.phase = (parent.phase + 0.05) % 1.8; onRunningChanged: parent.phase = 0 }
                }
            }
        }
    }
    // RunCat: the busier the cpu, the faster it runs (250 ms a frame idle, 50 at full load). cpu is polled
    // while it is in a visible bar; the shell aggregates demand across monitors.
    // Grey as-is; in the light theme it would vanish on white, so it inverts to black, like the buds.
    // Shell performance lite: the cat stands still and its cpu polling stops with it.
    Component {
        id: catC
        AnimatedImage {
            width: 44
            height: 26
            // the gif is 379x226 shown at 44x26: decode at twice the shown
            // size instead of full size -- same picture, a fraction of the
            // per-frame decode and texture memory in the always-visible bar
            sourceSize: Qt.size(88, 52)
            playing: !Theme.perfLite
            source: "runcat.gif"
            mipmap: true
            speed: 1 + 4 * SysStats.cpu
            layer.enabled: Theme.light
            layer.effect: MultiEffect { brightness: -1 }
        }
    }
    // wifi: two arcs and a dot with round caps, like the battery; off gets a slash
    Component {
        id: wifiC
        Shape {
            id: wf
            width: 20
            height: 18
            transform: Translate { y: -2 } // the fan's optical centre is its dot, low in the box
            preferredRendererType: Shape.CurveRenderer
            readonly property color ink: root.wifi?.connected ? Theme.fg : Theme.grey
            ShapePath {
                strokeColor: wf.ink; strokeWidth: 2.2; capStyle: ShapePath.RoundCap; fillColor: "transparent"
                PathAngleArc { centerX: 10; centerY: 15; radiusX: 5.5; radiusY: 5.5; startAngle: 220; sweepAngle: 100 }
                PathAngleArc { centerX: 10; centerY: 15; radiusX: 10.5; radiusY: 10.5; startAngle: 220; sweepAngle: 100 }
            }
            ShapePath {
                strokeColor: Networking.wifiEnabled ? "transparent" : wf.ink; strokeWidth: 2.2; capStyle: ShapePath.RoundCap
                startX: 3; startY: 2
                PathLine { x: 17; y: 17 }
            }
            ShapePath {
                strokeWidth: -1; fillColor: wf.ink
                PathAngleArc { centerX: 10; centerY: 15; radiusX: 1.9; radiusY: 1.9; startAngle: 0; sweepAngle: 360 }
            }
        }
    }
    Component {
        id: btC
        Icon {
            text: Bluetooth.defaultAdapter?.enabled ? "\u{F00AF}" : "\u{F00B2}"
            color: Bluetooth.devices.values.some(d => d.connected) ? Theme.fg : Theme.grey
        }
    }
    Component {
        id: soundC
        Icon {
            text: Sys.volIcon
            Notch { onNotch: d => Sys.setVol(Sys.vol + d * 0.05) }
        }
    }
    Component {
        id: notesC
        Icon {
            text: Theme.state.dnd ? "\u{F009B}" : "\u{F009A}"
            color: Notes.list.length ? Theme.fg : Theme.grey
        }
    }
    // at the side the battery stands upright, charge grows from the bottom; on top it lies down, growing from the
    // left. Charging -- a bolt first, the fill breathes while charging
    Component {
        id: batC
        Pile {
            id: batc
            spacing: 8
            readonly property bool ac: !UPower.onBattery
            readonly property bool charging: root.bat.state === UPowerDeviceState.Charging
            // breathing at 20 fps, like the orb in home/Back: an animation would drive the bar on every vsync (120 Hz) all the charging
            // hours. Cosine with period 2.2 s -- the same two InOutSine of 1.1 s
            property real phase: 0
            readonly property real pulse: charging ? 0.675 + 0.325 * Math.cos(phase * Math.PI / 1.1) : 1
            Timer { running: batc.charging; interval: 50; repeat: true; onTriggered: batc.phase = (batc.phase + 0.05) % 2.2; onRunningChanged: batc.phase = 0 }
            Icon { visible: batc.ac; text: "\u{F140B}"; font.pixelSize: 14 }
            Rectangle {
                width: root.vert ? 14 : 26
                height: root.vert ? 26 : 14
                radius: 7
                color: "transparent"
                border { width: 1.5; color: Theme.grey }
                Rectangle {
                    x: 3
                    y: parent.height - 3 - height
                    width: root.vert ? parent.width - 6 : (parent.width - 6) * root.bat.percentage
                    height: root.vert ? (parent.height - 6) * root.bat.percentage : parent.height - 6
                    radius: 4
                    color: root.batLow ? Theme.red : Theme.fg
                    opacity: batc.pulse
                }
            }
            // width sized for "100": on top the tray is right-aligned, 99 -> 100 would push everything left.
            // 12px and bold (was 10): the one number on the bar read at a glance, it has to land at a glance
            Lb { width: full.implicitWidth; horizontalAlignment: Text.AlignHCenter; text: Math.round(root.bat.percentage * 100); px: 12; font.bold: true }
            Lb { id: full; visible: false; text: "100"; px: 12; font.bold: true }
        }
    }
    Component { id: modeGap; Item { width: 40; height: 22 } }
    Component {
        id: powerC
        Icon {
            text: "\u{F0425}"
            color: pwr.hovered ? Theme.fg : Theme.grey
            HoverHandler { id: pwr; cursorShape: Qt.PointingHandCursor }
            MouseArea { anchors.fill: parent; anchors.margins: -10; onClicked: root.powerClicked() }
        }
    }
    // music: the ring (components/MusicRing) -- palette only, not in the
    // default tray; hidden with no player. Click -- the shared player card
    // with the pacman progress row; wheel -- volume, like the sound glyph
    Component {
        id: musicC
        MusicRing {
            Notch { onNotch: d => Sys.setVol(Sys.vol + d * 0.05) }
        }
    }
    property bool musOpen: false
    property point musAt
    // position demand for the shell's aggregation: the ring in a visible
    // bar, or the open card, with a player that reports a length
    readonly property bool musicWanted: (visible && Theme.state.bar.includes("music") || musOpen)
        && (Media.player?.lengthSupported ?? false) && Media.player.length > 0
    function toggleMusic(item) {
        if (musOpen) { musOpen = false; return; }
        musAt = item.mapToItem(pill, item.width, item.height);
        musOpen = true;
        Sounds.play("pop");
    }
    Connections {
        target: Media
        function onPlayerChanged() { if (!Media.player) root.musOpen = false; }
    }

    // git: the focused window's repo (services/Dev) -- palette only, and
    // only while the dev feature is on; hidden with no repo in focus.
    // Grey clean, white dirty, red conflicts; hover -- the card. The top
    // bar also shows the branch; at the side just the glyph and the count
    Component {
        id: gitC
        Item {
            id: gitw
            implicitWidth: gitrow.implicitWidth
            implicitHeight: gitrow.implicitHeight
            HoverHandler { onHoveredChanged: { root.gitHot = hovered; root.peekG(gitw); } Component.onDestruction: root.gitHot = false }
            Pile {
                id: gitrow
                anchors.centerIn: parent
                spacing: 6
                Icon {
                    text: "\u{F02A2}"
                    color: Dev.conflicts > 0 ? Theme.red : Dev.dirty ? Theme.fg : Theme.grey
                }
                Lb {
                    visible: !root.vert && Dev.branch !== ""
                    width: Math.min(96, implicitWidth)
                    elide: Text.ElideRight
                    text: Dev.branch
                    px: 11
                    color: Dev.dirty ? Theme.fg : Theme.grey
                }
                Lb {
                    visible: Dev.changes > 0
                    text: Dev.changes > 999 ? "999+" : Dev.changes
                    px: 11
                    color: Dev.conflicts > 0 ? Theme.red : Theme.fg
                }
            }
        }
    }
    property bool gitHot: false
    property point gitAt
    property bool gitOpen: false
    readonly property bool gitAny: gitHot || gpopHov.hovered
    function peekG(it) { if (!gpop.visible) gitAt = it.mapToItem(pill, it.width, it.height); }
    onGitAnyChanged: gitAny ? gitOpenT.restart() : gitCloseT.restart()
    Timer { id: gitOpenT; interval: 180; onTriggered: if (root.gitAny) root.gitOpen = true }
    Timer { id: gitCloseT; interval: 300; onTriggered: if (!root.gitAny) root.gitOpen = false }
    Connections {
        target: Dev
        function onRepoChanged() { if (!Dev.repo) root.gitOpen = false; }
    }

    // sys: temperature and disk at a glance, red past 85 either way --
    // palette only. Hover -- temps, network, disk, and the way into
    // settings -> storage, where cleaning lives; no clean button here
    readonly property real diskUsed: SysStats.disks[0]?.used ?? 0
    readonly property bool sysHot: SysStats.cpuTemp >= 85 || diskUsed >= 0.85
    Component {
        id: sysC
        Item {
            id: sysw
            implicitWidth: sysrow.implicitWidth
            implicitHeight: sysrow.implicitHeight
            HoverHandler { onHoveredChanged: { root.sysHot2 = hovered; root.peekS(sysw); } Component.onDestruction: root.sysHot2 = false }
            Pile {
                id: sysrow
                anchors.centerIn: parent
                spacing: 6
                Icon { text: "\u{F04C5}"; color: root.sysHot ? Theme.red : Theme.grey }
                Lb {
                    visible: SysStats.cpuTemp > 0
                    text: Math.round(SysStats.cpuTemp) + "°"
                    px: 11
                    color: root.sysHot ? Theme.red : Theme.fg
                }
            }
        }
    }
    property bool sysHot2: false
    property point sysAt
    property bool sysOpen: false
    readonly property bool sysAny: sysHot2 || spopHov.hovered
    function peekS(it) { if (!spop.visible) sysAt = it.mapToItem(pill, it.width, it.height); }
    onSysAnyChanged: sysAny ? sysOpenT.restart() : sysCloseT.restart()
    Timer { id: sysOpenT; interval: 180; onTriggered: if (root.sysAny) root.sysOpen = true }
    Timer { id: sysCloseT; interval: 300; onTriggered: if (!root.sysAny) root.sysOpen = false }

    // apps: the pinned apps (settings -> desktop & deck), empty by
    // default and hidden while empty. Hover -- a row each: open, quit
    // where quitting is safe, right-click unpins
    Component {
        id: appsC
        Item {
            id: appsw
            implicitWidth: 20
            implicitHeight: 20
            HoverHandler { onHoveredChanged: { root.appsHot = hovered; root.peekA(appsw); } Component.onDestruction: root.appsHot = false }
            Icon { anchors.centerIn: parent; text: "\u{F003B}" }
        }
    }
    property bool appsHot: false
    property point appsAt
    property bool appsOpen: false
    readonly property bool appsAny: appsHot || apopHov.hovered
    function peekA(it) { if (!apop.visible) appsAt = it.mapToItem(pill, it.width, it.height); }
    onAppsAnyChanged: appsAny ? appsOpenT.restart() : appsCloseT.restart()
    Timer { id: appsOpenT; interval: 180; onTriggered: if (root.appsAny) root.appsOpen = true }
    Timer { id: appsCloseT; interval: 300; onTriggered: if (!root.appsAny) root.appsOpen = false }
    function unpin(key) { Theme.state.barApps = Theme.state.barApps.filter(k => k !== key); }

    // focus: a ring that drains as the timer runs, the remaining time under it in Doto;
    // hover or tap -- the timer card below. The timer itself is the Focus singleton
    // (session-scoped: a shell restart resets it -- Focus.qml says so too)
    Component {
        id: focusC
        Item {
            id: focw
            implicitWidth: focc.implicitWidth
            implicitHeight: focc.implicitHeight
            HoverHandler { onHoveredChanged: { root.focHot = hovered; root.peekF(focw); } Component.onDestruction: root.focHot = false }
            Pile {
                id: focc
                anchors.centerIn: parent
                spacing: 4
                Item {
                    width: 24
                    height: 24
                    Ring { anchors.fill: parent; n: 16; dot: 3; f: Focus.f; on: Focus.running ? Theme.fg : Theme.grey }
                    Icon { anchors.centerIn: parent; text: "\u{F13AB}"; font.pixelSize: 10; color: Theme.grey }
                }
                Num {
                    visible: Focus.running || Focus.paused
                    text: Focus.mmss(Focus.left)
                    font.pixelSize: 10
                    color: Theme.fg
                }
            }
            MouseArea { anchors.fill: parent; anchors.margins: -10; cursorShape: Qt.PointingHandCursor; onClicked: root.focOpen = !root.focOpen }
        }
    }

    // Battery and performance share one card. Only clicks open it or select a power mode.
    readonly property bool batLow: UPower.onBattery && root.bat.percentage < 0.15
    property Item powerAnchor
    property point popAt
    property bool powOpen: false
    property alias powerAnimationDuration: popMotion.durationOverride
    property int powPeek: -1

    onPowOpenChanged: if (powOpen) Sounds.play("pop")
    onPowerAnchorChanged: if (!powerAnchor) powOpen = false
    function togglePowerCard(item) {
        if (powOpen && powerAnchor === item) {
            powOpen = false;
            return;
        }
        powerAnchor = item;
        popAt = item.mapToItem(pill, item.width, item.height);
        popMotion.origin = popoverOrigin(item);
        powOpen = true;
    }

    // ---- the focus card: the battery card's sibling, same anchoring with its own hover trigger ----
    property bool focHot: false
    property point focAt
    property bool focOpen: false
    readonly property bool focAny: focHot || fpopHov.hovered
    function peekF(it) { if (!fpop.visible) focAt = it.mapToItem(pill, it.width, it.height); }
    onFocAnyChanged: focAny ? focOpenT.restart() : focCloseT.restart()
    Timer { id: focOpenT; interval: 180; onTriggered: if (root.focAny) root.focOpen = true }
    Timer { id: focCloseT; interval: 300; onTriggered: if (!root.focAny) root.focOpen = false }
    function hm(sec) { const m = Math.round(sec / 60); return m >= 60 ? `${Math.floor(m / 60)} h ${m % 60} m` : `${m} m`; }
    readonly property string batState: root.bat.state === UPowerDeviceState.Charging
        ? "charging" + (root.bat.timeToFull ? ` · full in ${hm(root.bat.timeToFull)}` : "")
        : !UPower.onBattery ? "on ac · full"
        : "on battery" + (root.bat.timeToEmpty ? ` · ${hm(root.bat.timeToEmpty)} left` : "")

    PopoverMotion { id: popMotion; opened: root.powOpen }
    PanelWindow {
        id: pop
        screen: root.screen
        visible: root.powOpen || popMotion.progress > 0
        anchors { left: true; right: true; top: true; bottom: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "galaga-bar-pow"
        WlrLayershell.keyboardFocus: root.powOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"
        mask: Region { item: root.powOpen ? card : null }
        HyprlandFocusGrab {
            windows: [pop, root]
            active: root.powOpen && pop.visible
            onCleared: if (root.powOpen) root.powOpen = false
        }

        Stage {
            PopoverCard {
                id: card
                motion: popMotion
                unit: Theme.s
                x: root.vert ? 92 : Math.max(14, Math.min(parent.width - width - 14, pill.x + root.popAt.x - width))
                y: root.vert ? Math.max(14, Math.min(parent.height - height - 14, pill.y + root.popAt.y - height)) : 88
                width: Math.min(root.vert ? 440 : 380, parent.width - (root.vert ? 106 : 28))
                Behavior on x {
                    enabled: root.powOpen && popMotion.progress === 1 && popMotion.moving && !root.vert
                    NumberAnimation { duration: 288; easing.type: Easing.OutCubic }
                }
                height: body.height + 52
                transform: Translate { x: root.vert ? -16 * (1 - popMotion.progress) : 0 }
                focus: true
                Keys.onEscapePressed: root.powOpen = false

                Column {
                    id: body
                    x: 26
                    y: 26
                    width: parent.width - 52
                    spacing: 18

                    Row {
                        id: chargeRow
                        width: body.width
                        spacing: 14
                        Num {
                            id: charge
                            text: Math.round(root.bat.percentage * 100)
                            font.pixelSize: Math.min(72, chargeRow.width / 3)
                        }
                        Column {
                            width: Math.max(0, chargeRow.width - charge.width - chargeRow.spacing)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6
                            Lb { width: parent.width; text: "% battery"; color: Theme.fg }
                            Lb { width: parent.width; text: root.batState; wrapMode: Text.Wrap }
                        }
                    }
                    Seg { width: parent.width; height: 6; n: 24; f: root.bat.percentage; on: root.batLow ? Theme.red : Theme.fg }

                    Lb { topPadding: 6; text: "power mode" }
                    Row {
                        id: modes
                        width: body.width
                        spacing: 8
                        readonly property real cellWidth: (width - (Rules.modeCount - 1) * spacing) / Rules.modeCount
                        Repeater {
                            model: Rules.modeCount
                            Column {
                                id: mo
                                required property int index
                                readonly property bool on: Rules.mode === index
                                width: modes.cellWidth
                                spacing: 10
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.min(parent.width, root.vert ? 80 : 62)
                                    height: width
                                    radius: width / 2
                                    color: mo.on ? Theme.fg : moHov.hovered ? Theme.s3 : Theme.s2
                                    Behavior on color { ColorAnimation { duration: Theme.t } }
                                    // ticks: how many are lit -- that much power
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 4
                                        Repeater {
                                            model: 4
                                            Rectangle {
                                                required property int index
                                                anchors.bottom: parent.bottom
                                                width: 5
                                                height: 8 + index * 6
                                                radius: 2.5
                                                color: index <= mo.index ? (mo.on ? Theme.ink : Theme.fg) : (mo.on ? Theme.mute : Theme.s3)
                                            }
                                        }
                                    }
                                    HoverHandler {
                                        id: moHov
                                        cursorShape: Qt.PointingHandCursor
                                        onHoveredChanged: if (hovered) root.powPeek = mo.index; else if (root.powPeek === mo.index) root.powPeek = -1
                                    }
                                    TapHandler { onTapped: Rules.setMode(mo.index) }
                                }
                                Lb {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    text: mo.index === 3 ? "max" : Rules.modes[mo.index].name
                                    color: mo.on ? Theme.fg : Theme.grey
                                }
                            }
                        }
                    }
                    Lb {
                        readonly property int i: root.powPeek >= 0 ? root.powPeek : Rules.mode
                        width: parent.width
                        elide: Text.ElideRight
                        text: `${Rules.modes[i].what} · ${i === 0 ? Rules.rates[0] : Rules.refreshHz} hz`
                    }
                }
            }
        }
    }

    PopupWindow {
        id: fpop
        property real t: root.focOpen ? 1 : 0
        Behavior on t { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
        visible: t > 0
        anchor.item: pill
        anchor.rect: root.vert ? Qt.rect(pill.width + 14, root.focAt.y, 1, 1) : Qt.rect(root.focAt.x, pill.height + 14, 1, 1)
        anchor.edges: Edges.Top | Edges.Left
        anchor.gravity: root.vert ? Edges.Top | Edges.Right : Edges.Bottom | Edges.Left
        implicitWidth: Math.ceil(360 * Theme.s)
        implicitHeight: Math.ceil(fcard.height * Theme.s)
        color: "transparent"

        Stage {
            Rectangle {
                id: fcard
                width: 360
                height: fbody.height + 52
                radius: Theme.corner(36)
                color: Theme.s1
                border { width: 1; color: Theme.s2 }
                opacity: fpop.t
                transform: Translate { x: root.vert ? -16 * (1 - fpop.t) : 0; y: root.vert ? 0 : -16 * (1 - fpop.t) }
                HoverHandler { id: fpopHov }

                Column {
                    id: fbody
                    x: 26
                    y: 26
                    width: parent.width - 52
                    spacing: 16

                    Row {
                        spacing: 14
                        Num { text: Focus.mmss(Focus.left); font.pixelSize: 44 }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Lb { text: "focus"; color: Theme.fg }
                            Lb { text: Focus.running ? "running" : Focus.paused ? "paused" : "ready" }
                        }
                    }
                    Row {
                        spacing: 10
                        Repeater {
                            model: [15, 25, 45, 60]
                            Rectangle {
                                id: fp
                                required property int modelData
                                width: 56
                                height: 40
                                radius: 20
                                color: Focus.minutes === modelData ? Theme.fg : Theme.s2
                                Behavior on color { ColorAnimation { duration: Theme.t } }
                                Lb { anchors.centerIn: parent; text: fp.modelData + "m"; color: Focus.minutes === fp.modelData ? Theme.ink : Theme.fg }
                                TapHandler { onTapped: Focus.set(fp.modelData) }
                            }
                        }
                        Rectangle {
                            width: 40
                            height: 40
                            radius: 20
                            color: Theme.s2
                            Lb { anchors.centerIn: parent; text: "−5"; color: Theme.fg }
                            TapHandler { onTapped: Focus.set(Math.max(1, Focus.minutes - 5)) }
                        }
                        Rectangle {
                            width: 40
                            height: 40
                            radius: 20
                            color: Theme.s2
                            Lb { anchors.centerIn: parent; text: "+5"; color: Theme.fg }
                            TapHandler { onTapped: Focus.set(Math.min(240, Focus.minutes + 5)) }
                        }
                    }
                    Row {
                        spacing: 10
                        Rectangle {
                            width: 150
                            height: 46
                            radius: 23
                            color: Theme.fg
                            Lb { anchors.centerIn: parent; text: Focus.running ? "pause" : Focus.paused ? "resume" : "start"; color: Theme.ink }
                            TapHandler { onTapped: Focus.toggle() }
                        }
                        Rectangle {
                            width: 110
                            height: 46
                            radius: 23
                            color: Theme.s2
                            Lb { anchors.centerIn: parent; text: "reset"; color: Theme.fg }
                            TapHandler { onTapped: Focus.reset() }
                        }
                    }
                }
            }
        }
    }

    // the music card: the battery card's anchoring, the shared player
    // inside. Outside click closes it (focus grab); the shell closes it
    // when quick settings or a status menu opens, and vice versa
    PopoverMotion { id: musMotion; opened: root.musOpen }
    PanelWindow {
        id: mpop
        screen: root.screen
        visible: root.musOpen || musMotion.progress > 0
        anchors { left: true; right: true; top: true; bottom: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "galaga-bar-music"
        WlrLayershell.keyboardFocus: root.musOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"
        mask: Region { item: root.musOpen ? mcard : null }
        HyprlandFocusGrab {
            windows: [mpop, root]
            active: root.musOpen && mpop.visible
            onCleared: if (root.musOpen) root.musOpen = false
        }
        Stage {
            PopoverCard {
                id: mcard
                motion: musMotion
                unit: Theme.s
                x: root.vert ? 92 : Math.max(14, Math.min(parent.width - width - 14, pill.x + root.musAt.x - width))
                y: root.vert ? Math.max(14, Math.min(parent.height - height - 14, pill.y + root.musAt.y - height)) : 88
                width: Math.min(520, parent.width - (root.vert ? 106 : 28))
                height: 210
                transform: Translate { x: root.vert ? -16 * (1 - musMotion.progress) : 0 }
                focus: true
                Keys.onEscapePressed: root.musOpen = false
                MusicCard { anchors.fill: parent; pac: true; active: root.musOpen; artSize: 150 }
            }
        }
    }

    // the git card: the focus card's anchoring. Fetch, editor and terminal
    // are chips -- clicked, never hovered into running
    PopupWindow {
        id: gpop
        property real t: root.gitOpen ? 1 : 0
        Behavior on t { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
        visible: t > 0
        anchor.item: pill
        anchor.rect: root.vert ? Qt.rect(pill.width + 14, root.gitAt.y, 1, 1) : Qt.rect(root.gitAt.x, pill.height + 14, 1, 1)
        anchor.edges: Edges.Top | Edges.Left
        anchor.gravity: root.vert ? Edges.Top | Edges.Right : Edges.Bottom | Edges.Left
        implicitWidth: Math.ceil(400 * Theme.s)
        implicitHeight: Math.ceil(gcard.height * Theme.s)
        color: "transparent"

        Stage {
            Rectangle {
                id: gcard
                width: 400
                height: gbody.height + 52
                radius: Theme.corner(36)
                color: Theme.s1
                border { width: 1; color: Theme.s2 }
                opacity: gpop.t
                transform: Translate { x: root.vert ? -16 * (1 - gpop.t) : 0; y: root.vert ? 0 : -16 * (1 - gpop.t) }
                HoverHandler { id: gpopHov }

                Column {
                    id: gbody
                    x: 26
                    y: 26
                    width: parent.width - 52
                    spacing: 14

                    Row {
                        spacing: 14
                        Icon { text: "\u{F02A2}"; font.pixelSize: 30; color: Dev.conflicts > 0 ? Theme.red : Theme.fg }
                        Column {
                            spacing: 4
                            Lb { width: 300; elide: Text.ElideRight; text: Dev.name; color: Theme.fg }
                            Lb {
                                width: 300
                                elide: Text.ElideRight
                                text: Dev.branch + (Dev.upstream ? ` · ${Dev.upstream}` : "")
                            }
                        }
                    }
                    Row {
                        spacing: 26
                        Column { spacing: 4; Lb { text: "ahead" } Num { text: String(Dev.ahead); font.pixelSize: 34 } }
                        Column { spacing: 4; Lb { text: "behind" } Num { text: String(Dev.behind); font.pixelSize: 34 } }
                        Column { spacing: 4; Lb { text: "staged" } Num { text: Dev.guarded ? "-" : String(Dev.staged); font.pixelSize: 34 } }
                        Column { spacing: 4; Lb { text: "changed" } Num { text: Dev.guarded ? "-" : String(Dev.modified + Dev.untracked); font.pixelSize: 34 } }
                    }
                    Column {
                        width: parent.width
                        spacing: 6
                        Lb { visible: Dev.guarded; text: "branch only"; px: 10 }
                        Lb { visible: Dev.conflicts > 0; text: `${Dev.conflicts} conflicts`; color: Theme.red; px: 10 }
                        Lb { visible: Dev.stash > 0; text: `${Dev.stash} stashed`; px: 10 }
                        Lb {
                            visible: Dev.subject !== ""
                            width: parent.width
                            elide: Text.ElideRight
                            text: Dev.subject + (Dev.when ? ` · ${Dev.when}` : "")
                            color: Theme.fg
                            px: 10
                        }
                        Lb {
                            visible: Dev.ci !== ""
                            width: parent.width
                            elide: Text.ElideRight
                            text: `ci · ${Dev.ci === "ok" ? "passed" : Dev.ci === "fail" ? "failed" : Dev.ci === "run" ? "running" : "done"}${Dev.ciName ? ` · ${Dev.ciName}` : ""}`
                            color: Dev.ci === "fail" ? Theme.red : Theme.grey
                            px: 10
                        }
                    }
                    Row {
                        spacing: 10
                        Rectangle {
                            visible: Dev.editor !== ""
                            width: openLb.implicitWidth + 36
                            height: 40
                            radius: 20
                            color: Theme.fg
                            Lb { id: openLb; anchors.centerIn: parent; text: `open in ${Dev.editor}`; color: Theme.ink }
                            TapHandler { onTapped: Dev.open(Dev.repo) }
                        }
                        Rectangle {
                            width: termLb.implicitWidth + 36
                            height: 40
                            radius: 20
                            color: Theme.s2
                            Lb { id: termLb; anchors.centerIn: parent; text: "terminal"; color: Theme.fg }
                            TapHandler { onTapped: Dev.terminal(Dev.repo) }
                        }
                        Rectangle {
                            width: fetchLb.implicitWidth + 36
                            height: 40
                            radius: 20
                            color: Theme.s2
                            opacity: Dev.fetching ? 0.5 : 1
                            Lb { id: fetchLb; anchors.centerIn: parent; text: Dev.fetching ? "fetching" : "fetch"; color: Theme.fg }
                            TapHandler { onTapped: Dev.fetch() }
                        }
                    }
                }
            }
        }
    }

    // the sys card
    PopupWindow {
        id: spop
        property real t: root.sysOpen ? 1 : 0
        Behavior on t { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
        visible: t > 0
        anchor.item: pill
        anchor.rect: root.vert ? Qt.rect(pill.width + 14, root.sysAt.y, 1, 1) : Qt.rect(root.sysAt.x, pill.height + 14, 1, 1)
        anchor.edges: Edges.Top | Edges.Left
        anchor.gravity: root.vert ? Edges.Top | Edges.Right : Edges.Bottom | Edges.Left
        implicitWidth: Math.ceil(360 * Theme.s)
        implicitHeight: Math.ceil(scard.height * Theme.s)
        color: "transparent"
        Stage {
            Rectangle {
                id: scard
                width: 360
                height: sbody.height + 52
                radius: Theme.corner(36)
                color: Theme.s1
                border { width: 1; color: Theme.s2 }
                opacity: spop.t
                transform: Translate { x: root.vert ? -16 * (1 - spop.t) : 0; y: root.vert ? 0 : -16 * (1 - spop.t) }
                HoverHandler { id: spopHov }
                Column {
                    id: sbody
                    x: 26
                    y: 26
                    width: parent.width - 52
                    spacing: 14
                    Row {
                        spacing: 26
                        Column {
                            visible: SysStats.cpuTemp > 0
                            spacing: 4
                            Lb { text: "cpu" }
                            Num { text: Math.round(SysStats.cpuTemp) + "°"; font.pixelSize: 34; color: SysStats.cpuTemp >= 85 ? Theme.red : Theme.fg }
                        }
                        Column {
                            visible: SysStats.gpuTemp > 0
                            spacing: 4
                            Lb { text: "gpu" }
                            Num { text: Math.round(SysStats.gpuTemp) + "°"; font.pixelSize: 34; color: SysStats.gpuTemp >= 85 ? Theme.red : Theme.fg }
                        }
                        Column {
                            spacing: 4
                            Lb { text: "disk" }
                            Num { text: Math.round(root.diskUsed * 100) + "%"; font.pixelSize: 34; color: root.diskUsed >= 0.85 ? Theme.red : Theme.fg }
                        }
                    }
                    Seg { width: parent.width; height: 6; n: 24; f: root.diskUsed; on: root.diskUsed >= 0.85 ? Theme.red : Theme.fg }
                    Lb {
                        width: parent.width
                        elide: Text.ElideRight
                        text: SysStats.iface ? `${SysStats.iface} · down ${SysStats.rate(SysStats.rx)} · up ${SysStats.rate(SysStats.tx)}` : "no network"
                        px: 10
                    }
                    Rectangle {
                        width: storageLb.implicitWidth + 36
                        height: 40
                        radius: 20
                        color: Theme.s2
                        Lb { id: storageLb; anchors.centerIn: parent; text: "storage"; color: Theme.fg }
                        TapHandler { onTapped: { root.sysOpen = false; root.storageClicked(); } }
                    }
                }
            }
        }
    }

    // the pinned-apps card
    PopupWindow {
        id: apop
        property real t: root.appsOpen ? 1 : 0
        Behavior on t { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
        visible: t > 0
        anchor.item: pill
        anchor.rect: root.vert ? Qt.rect(pill.width + 14, root.appsAt.y, 1, 1) : Qt.rect(root.appsAt.x, pill.height + 14, 1, 1)
        anchor.edges: Edges.Top | Edges.Left
        anchor.gravity: root.vert ? Edges.Top | Edges.Right : Edges.Bottom | Edges.Left
        implicitWidth: Math.ceil(360 * Theme.s)
        implicitHeight: Math.ceil(acard.height * Theme.s)
        color: "transparent"
        Stage {
            Rectangle {
                id: acard
                width: 360
                height: abody.height + 52
                radius: Theme.corner(36)
                color: Theme.s1
                border { width: 1; color: Theme.s2 }
                opacity: apop.t
                transform: Translate { x: root.vert ? -16 * (1 - apop.t) : 0; y: root.vert ? 0 : -16 * (1 - apop.t) }
                HoverHandler { id: apopHov }
                Column {
                    id: abody
                    x: 26
                    y: 26
                    width: parent.width - 52
                    spacing: 10
                    Lb { text: "pinned apps" }
                    Repeater {
                        model: Theme.state.barApps
                        Item {
                            id: arow
                            required property string modelData
                            width: abody.width
                            height: 48
                            AppState { id: astate; key: arow.modelData; watch: root.appsOpen }
                            Image {
                                id: aicon
                                anchors.verticalCenter: parent.verticalCenter
                                width: 32
                                height: 32
                                sourceSize: Qt.size(64, 64)
                                source: astate.icon ? Quickshell.iconPath(astate.icon, "application-x-executable") : ""
                                opacity: astate.alive ? 1 : 0.45
                            }
                            Column {
                                anchors { left: aicon.right; leftMargin: 14; verticalCenter: parent.verticalCenter }
                                spacing: 2
                                Lb { text: astate.name; color: Theme.fg; px: 11 }
                                Lb { text: astate.status; px: 9.5 }
                            }
                            Rectangle {
                                visible: astate.canQuit
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                width: quitLb.implicitWidth + 28
                                height: 34
                                radius: 17
                                color: Theme.s2
                                Lb { id: quitLb; anchors.centerIn: parent; text: "quit"; color: Theme.fg; px: 10 }
                                TapHandler { onTapped: astate.quit() }
                            }
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                z: -1
                                onClicked: e => {
                                    if (e.button === Qt.RightButton) root.unpin(arow.modelData);
                                    else { astate.open(); root.appsOpen = false; }
                                }
                            }
                        }
                    }
                    Lb { text: "right-click a row to unpin"; px: 9.5; color: Theme.mute }
                }
            }
        }
    }
}
