import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// Galaga: screen edges as LEDs on the back, instead of OSDs and popups in the middle of the screen.
// At the top -- a flash for a notification (red for critical ones) and an "island" with it, on the right -- volume/brightness bottom-up,
// at the bottom -- progress of long tasks (notifications with hint value) or the focus timer (Focus). They fade after 3 s
Scope {
    id: root

    // ---- right: volume and brightness ----
    property string kind: "vol"
    property real value: 0
    property bool flash: false // a vol/bri/mic flash owns the right strip while it is up
    property bool armed: false // do not show the first values at startup
    Timer { running: true; interval: 1500; onTriggered: root.armed = true }
    function level(k, v) {
        if (!armed || !Theme.state.edges) return;
        kind = k;
        value = v;
        flash = true;
        sideT.restart();
    }
    Connections {
        target: Sys.sink?.audio ?? null
        function onVolumeChanged() { root.level("vol", Sys.muted ? 0 : Sys.vol); }
        function onMutedChanged() { root.level("vol", Sys.muted ? 0 : Sys.vol); }
    }
    // mic mute gets the same flash: full strip and the mic glyph for live,
    // empty strip and the mic-off glyph for muted (no number -- it is a state, not a level)
    Connections {
        target: Sys.mic?.audio ?? null
        function onMutedChanged() { root.level("mic", Sys.micOn ? 1 : 0); }
    }
    Connections {
        target: Sys
        function onBriChanged() { root.level("bri", Sys.bri); }
    }
    Timer { id: sideT; interval: 3000; onTriggered: root.flash = false }

    // ---- reactive edges (settings -> features): the strips get standing jobs ----
    // music: while something plays, the right strip is a VU meter fed by cava -- the same
    // process home's Glyph Matrix uses (services/Cava registers consumers by name, one
    // process for all). The vol/bri/mic flash takes the strip while it is up; the meter
    // returns when it fades. The level leans on the low bands, like the matrix does.
    // shell performance lite (Theme.perfLite): the meter stands down -- cava loses this consumer,
    // and with home's matrix gone too the process never starts for eye-candy
    // a fullscreen window (a video playing, a game) stands the meter down too: the
    // strip rides the overlay layer, so without this it dances over the picture
    readonly property bool vuOn: Theme.state.edges && Theme.state.featEdges && Media.playing && !Theme.perfLite && !Game.fullscreen
    onVuOnChanged: Cava.use("edges", vuOn)
    Component.onCompleted: Cava.use("edges", vuOn)
    Component.onDestruction: Cava.use("edges", false)
    readonly property real vuRaw: {
        const b = Cava.bars;
        return Math.max(0, Math.min(1, (b[0] + b[1] * 0.9 + b[2] * 0.75 + b[3] * 0.6 + b[4] * 0.45 + b[5] * 0.3 + b[6] * 0.2 + b[7] * 0.1) / 3.2));
    }
    property real vu: vuOn ? vuRaw : 0
    Behavior on vu { NumberAnimation { duration: 90 } } // cava lands in steps; the strip glides
    // charging: plugged in -- the bottom strip fills with the battery (below task/focus)
    readonly property bool charging: (bat?.isLaptopBattery ?? false) && !UPower.onBattery
    readonly property bool chargeJob: Theme.state.featEdges && charging
    // ...but only on the home screen: an app on the focused monitor's workspace
    // puts the charging fill and its pill away (Home.idle decides the same way).
    // The task and focus jobs above it in the strip are working overlays -- they stay
    readonly property bool homeIdle: (Hyprland.focusedMonitor?.activeWorkspace?.toplevels.values.length ?? 0) === 0
    readonly property bool chargeShown: chargeJob && homeIdle

    // ---- top: new notification -- a strip flash and a tile into the island stack ----
    property var note: null // the last one, for the flash
    // stack: field snapshots (a notification can be closed while the tile leaves -- the object will be gone), the object itself -- in refs for the action
    ListModel { id: stack }
    property var refs: ({})
    property int seq: 0
    readonly property int most: 4
    // tile into the stack: c -- { app, summary, body, icon (icon theme), glyph (nerd font), crit }; ref -- the notification, for the action.
    // flash -- the top strip flashes with the tile, unless the caller says the tile is enough (power's connection tiles do)
    function push(c, ref, flash) {
        if (!popupsAllowed && !c.crit) return;
        if (flash !== false) {
            root.note = { urgency: c.crit ? NotificationUrgency.Critical : NotificationUrgency.Normal };
            noteT.restart();
        }
        const key = String(++root.seq);
        if (ref) root.refs[key] = ref;
        stack.insert(0, Object.assign({ key, app: "", summary: "", body: "", icon: "", glyph: "", crit: false, leaving: false }, c));
        // more than most -- the oldest of the living ones leaves
        let live = 0;
        for (let i = 0; i < stack.count; i++) if (!stack.get(i).leaving && ++live > root.most) stack.setProperty(i, "leaving", true);
    }
    Connections {
        target: Notes
        function onArrived(n) {
            root.push({ app: n.appName || "app", summary: n.summary ?? "", body: n.body ?? "", icon: n.appIcon ?? "",
                        crit: n.urgency === NotificationUrgency.Critical }, n);
        }
    }

    // ---- power: charger plugged/unplugged, charged, discharging (15% -- warn, 5% -- red). A tile into the island,
    // past the notification history. armed -- not at startup ----
    readonly property var bat: UPower.displayDevice
    readonly property int pct: Math.round((bat?.percentage ?? 0) * 100)
    property int warned: 100
    function hm(s) { const m = Math.round(s / 60); return m >= 60 ? `${Math.floor(m / 60)} h ${m % 60} m` : `${m} m`; }
    function power(summary, glyph, crit, time, warning) {
        // the connection tiles (charging, on battery, full) come without the strip
        // flash -- the tile says it. The critical warning still flashes, red.
        // settings -> notifications splits the two: charging notices and low-battery
        // notices (the latter follows the former until it is set on its own)
        const enabled = warning ? (Theme.state.notifyLowBattery ?? Theme.state.notifyPower) : Theme.state.notifyPower;
        if (root.armed && enabled && root.bat?.isLaptopBattery) root.push({ app: "power", summary, body: `${root.pct}%` + (time ? ` · ${time}` : ""), glyph, crit: !!crit }, null, !!crit);
    }
    // keyboard tiles (settings -> notifications, off by default): caps/num/layout
    property string previousLayout: ""
    Connections {
        target: Sys
        function onKbdChanged() {
            const previous = root.previousLayout;
            root.previousLayout = Sys.kbd;
            if (previous && Sys.kbd && previous !== Sys.kbd && Theme.state.notifyLayout)
                root.keyboardNotice("Keyboard layout", Sys.kbd);
        }
        function onKeyboardLockChanged(key, enabled) {
            if (key === "Caps Lock" ? Theme.state.notifyCapsLock : Theme.state.notifyNumLock)
                root.keyboardNotice(key, enabled ? "On" : "Off");
        }
    }
    function keyboardNotice(summary, body) {
        if (armed && !Theme.state.dnd) push({ app: "keyboard", summary, body, glyph: "\u{F030C}" }, null, false);
    }
    Connections {
        target: UPower
        function onOnBatteryChanged() {
            root.warned = 100;
            if (root.armed && (root.bat?.isLaptopBattery ?? false)) Sounds.play("charge"); // the same edge the island tile below reports
            if (UPower.onBattery) root.power("On battery", "\u{F0079}", false, root.bat.timeToEmpty ? `${root.hm(root.bat.timeToEmpty)} left` : "");
            else root.power("Charging", "\u{F0084}", false, root.bat.timeToFull ? `full in ${root.hm(root.bat.timeToFull)}` : "");
        }
    }
    Connections {
        target: root.bat
        function onStateChanged() { if (root.bat.state === UPowerDeviceState.FullyCharged && !UPower.onBattery) root.power("Fully charged", "\u{F0079}"); }
        function onPercentageChanged() {
            if (!UPower.onBattery) return;
            if (root.pct <= 5 && root.warned > 5) { root.warned = 5; root.power("Battery critical", "\u{F0083}", true, "plug in now", true); }
            else if (root.pct <= 15 && root.warned > 15) { root.warned = 15; root.power("Battery low", "\u{F0083}", false, "plug in soon", true); }
        }
    }
    function dismiss(key) { for (let i = 0; i < stack.count; i++) if (stack.get(i).key === key) return stack.setProperty(i, "leaving", true); }
    function forget(key) {
        delete refs[key];
        for (let i = 0; i < stack.count; i++) if (stack.get(i).key === key) return stack.remove(i);
    }
    Timer { id: noteT; interval: 3000; onTriggered: root.note = null }
    readonly property bool crit: note?.urgency === NotificationUrgency.Critical
    // flash and island sit under the bar when it is on top, present on the
    // focused screen, and actually taking space -- an auto-hidden bar
    // leaves no empty strip above them, and a peek or open panel does not
    // move them (Sys.barVisible is the resting state). The pad animates,
    // so notifications glide as the bar leaves and returns
    readonly property bool underBar: Theme.state.barAt === "top" && Theme.scr(Hyprland.focusedMonitor?.name, "bar")
        && (Sys.barVisible[Hyprland.focusedMonitor?.name] ?? true)
    property real pad: underBar ? Math.ceil(78 * Theme.s) : 0
    Behavior on pad { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
    // tiles over a fullscreen window (settings -> notifications): off -- new tiles wait in
    // quick settings and the ones up leave; a critical tile still shows, it is an alarm
    readonly property bool popupsAllowed: Theme.state.notifyFullscreen || !Game.fullscreen
    onPopupsAllowedChanged: {
        if (popupsAllowed) return;
        if (!root.crit) { root.note = null; noteT.stop(); }
        for (let i = stack.count - 1; i >= 0; i--) if (!stack.get(i).crit) root.forget(stack.get(i).key);
    }

    Edge {
        id: top
        shown: (root.popupsAllowed || root.crit) && !!root.note && Theme.state.edges
        anchors.top: true
        margins.top: root.pad
        implicitWidth: Math.ceil(640 * Theme.s)
        implicitHeight: Math.ceil(30 * Theme.s)
        Seg {
            x: 20
            y: 4
            width: 600
            height: 4
            n: 12
            f: 1
            on: root.crit ? Theme.red : Theme.fg
            layer.enabled: true
            layer.effect: Glow {}
            SequentialAnimation on opacity {
                running: top.shown
                loops: Animation.Infinite
                NumberAnimation { from: 0.15; to: 1; duration: 720; easing.type: Easing.InOutSine }
                NumberAnimation { from: 1; to: 0.15; duration: 1680; easing.type: Easing.InOutSine }
            }
        }
    }

    // island: stack of tiles at the top center, new ones on top. White outline (critical -- red), icon in a circle, red dot.
    // Each -- like a dynamic island: falls as a pill, spreads into a tile, text appears last; leaves back, and its place
    // collapses -- the ones below pull up. Each lives 4 s, hovering the stack holds all.
    // Fixed-size window (under most tiles), the mouse is caught only by the stack itself
    PanelWindow {
        // mapped ahead of time: the first notification no longer waits for
        // a new surface (that ate the start of the drop). Empty, it is
        // click-through (the mask is the stack). Gone over a true
        // fullscreen window unless it has something to show: an idle
        // overlay there blocks direct scanout
        readonly property bool full: {
            const wsId = Hyprland.focusedMonitor?.activeWorkspace?.id ?? -1;
            return wsId > 0 && Hyprland.toplevels.values.some(tp => tp.workspace?.id === wsId && (tp.wayland?.fullscreen ?? false));
        }
        visible: (stack.count > 0 && (root.popupsAllowed || root.crit)) || !full
        anchors.top: true
        margins.top: root.pad
        implicitWidth: Math.ceil(600 * Theme.s)
        implicitHeight: Math.ceil((24 + root.most * 132) * Theme.s)
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region { item: col }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "galaga-island"

        Stage {
            Column {
                id: col
                y: 24
                width: 600
                HoverHandler { id: hov }

                Repeater {
                    model: stack

                    IslandTile {
                        id: tile
                        required property int index
                        required property string key
                        newest: index === 0
                        Timer { running: !tile.leaving && !hov.hovered; interval: 4000; onTriggered: root.dismiss(tile.key) }
                        onTapped: {
                            root.refs[key]?.actions?.find(a => a.identifier === "default")?.invoke();
                            root.dismiss(key);
                        }
                        onExited: Qt.callLater(root.forget, key)
                    }
                }
            }
        }
    }

    // ---- right: the vol/bri/mic flash, and under it the music VU ----
    Edge {
        id: side
        shown: root.flash || root.vuOn
        anchors.right: true
        implicitWidth: Math.ceil(160 * Theme.s)
        implicitHeight: Math.ceil(520 * Theme.s)
        Lit {
            x: 160 - 5 - 5
            y: 10
            width: 5
            height: 500
            n: 20
            vertical: true
            f: root.flash ? root.value : root.vu
        }
        Tag {
            visible: root.flash // the VU needs no capsule -- it is a meter, not a value
            vertical: true // the capsule stands upright for a vertical strip too: icon above the number
            anchors { right: parent.right; rightMargin: 26; verticalCenter: parent.verticalCenter }
            Icon { text: root.kind === "bri" ? "\u{F00E0}" : root.kind === "mic" ? (Sys.micOn ? "\u{F036C}" : "\u{F036D}") : Sys.muted ? "\u{F075F}" : "\u{F057E}" }
            Num { visible: root.kind !== "mic"; text: Math.round(root.value * 100); font.pixelSize: 30 }
        }
    }

    // ---- bottom: task progress first, then the focus drain, then the charging fill
    // (one strip, no capsule for the timer: it hangs for tens of minutes) ----
    readonly property var task: popupsAllowed ? Notes.task : null
    readonly property bool focusJob: Focus.running && Theme.state.featEdges
    readonly property real progress: task ? Math.max(0, Math.min(100, task.hints.value ?? 0)) / 100
        : focusJob ? Focus.f : pct / 100
    Connections {
        target: Focus
        function onDone() { root.push({ app: "focus", summary: "Focus done", body: `${Focus.minutes} min`, glyph: "\u{F13AB}" }); }
    }
    Edge {
        shown: (!!root.task || root.focusJob || root.chargeShown) && Theme.state.edges
        anchors.bottom: true
        implicitWidth: Math.ceil(1100 * Theme.s)
        implicitHeight: Math.ceil(110 * Theme.s)
        Lit {
            x: 10
            y: 110 - 5 - 5
            width: 1080
            height: 5
            n: 40
            f: root.progress
        }
        Tag {
            visible: !!root.task
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 26 }
            Icon { text: "\u{F01DA}" }
            Lb { text: root.task?.summary ?? ""; color: Theme.fg }
            Num { text: Math.round(root.progress * 100) + "%"; font.pixelSize: 26 }
        }
        Tag {
            visible: !root.task && !root.focusJob && root.chargeShown
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 26 }
            Icon { text: "\u{F0084}" }
            Num { text: root.pct; font.pixelSize: 26 }
            Lb { text: "% · charging"; color: Theme.fg }
        }
    }

    // strip at the edge: transparent to the mouse, drawn in layout pixels
    component Edge: PanelWindow {
        property bool shown
        default property alias content: st.data
        visible: shown
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {}
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "galaga-edge"
        Stage { id: st }
    }
    // value capsule next to the strip; vertical -- content stacked
    component Tag: Rectangle {
        default property alias content: box.data
        property bool vertical
        width: vertical ? Math.max(52, box.width + 24) : box.width + 32
        height: vertical ? box.height + 36 : 52
        radius: Theme.corner(Math.min(width, height) / 2)
        color: Theme.s1
        border { width: 1; color: Theme.s2 }
        Grid {
            id: box
            anchors.centerIn: parent
            columns: parent.vertical ? 1 : 99
            spacing: parent.vertical ? 10 : 12
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter
        }
    }
    // glow of lit segments -- the only "shadow" in the whole shell
    component Glow: MultiEffect {
        shadowEnabled: true
        shadowColor: Theme.glow
        shadowBlur: 0.7
        blurMax: 20
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 0
    }
}
