import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs
import qs.components
import qs.services
import qs.settings

// battery: UPower's display device for charge and time, /sys for health, the
// power controls -- the modes (Rules), the auto saver, and the shell's own
// performance pick -- and the idle scale at the bottom.
Item {
    id: pg

    property bool active: false
    readonly property var bat: UPower.displayDevice
    readonly property bool hasBat: bat ? !!bat.isLaptopBattery : false
    property real health: -1
    property int idleEd: 2 // power mode whose idle times are being edited; reset to the current mode on open
    property string cycles: ""
    property int histRange: 2 // history chart: 0 live watts, 1 last hour, 2 last 24 h
    function syncLive() { BatteryHistory.liveOn = pg.active && pg.hasBat && pg.histRange === 0; }
    onHistRangeChanged: syncLive()
    Component.onDestruction: BatteryHistory.liveOn = false

    opacity: active ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: Theme.t; easing { type: Easing.Bezier; bezierCurve: Theme.glide } } }
    transform: Translate { y: (1 - pg.opacity) * 12 }

    function stateText() {
        if (!bat) return "";
        switch (bat.state) {
        case UPowerDeviceState.Charging: return "charging";
        case UPowerDeviceState.Discharging: return "on battery";
        case UPowerDeviceState.FullyCharged: return "fully charged";
        case UPowerDeviceState.PendingCharge: return "waiting to charge";
        case UPowerDeviceState.PendingDischarge: return "waiting to discharge";
        case UPowerDeviceState.Empty: return "empty";
        default: return "";
        }
    }
    function hm(sec) {
        const h = Math.floor(sec / 3600), m = Math.round(sec % 3600 / 60);
        return h ? `${h} h ${m} min` : `${m} min`;
    }
    readonly property bool showTime: hasBat && ((bat.state === UPowerDeviceState.Charging && bat.timeToFull > 0)
        || (bat.state === UPowerDeviceState.Discharging && bat.timeToEmpty > 0))

    onActiveChanged: {
        syncLive();
        if (!active) { lk.flush(); dp.flush(); zz.flush(); return; } // a pending mark edit lands before unload
        pg.idleEd = Math.min(Rules.mode, Rules.modeCount - 1);
        Rules.checkPower();
        if (!healthProc.running) healthProc.running = true;
    }

    Process {
        id: healthProc
        command: ["sh", "-c", "b=/sys/class/power_supply/BAT0; for f in charge_full charge_full_design energy_full energy_full_design cycle_count; do echo \"$f=$(cat $b/$f 2>/dev/null)\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = {};
                for (const ln of text.split("\n")) {
                    const i = ln.indexOf("=");
                    if (i > 0) m[ln.slice(0, i)] = parseFloat(ln.slice(i + 1)) || 0;
                }
                const full = m.charge_full || m.energy_full || 0;
                const design = m.charge_full_design || m.energy_full_design || 0;
                pg.health = full > 0 && design > 0 ? Math.round(full / design * 100) : -1;
                const raw = text.match(/cycle_count=(\d+)/);
                pg.cycles = raw ? raw[1] : "";
            }
        }
    }

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: col
            width: parent.width
            spacing: 22

            Column {
                visible: pg.hasBat
                width: parent.width
                spacing: 10
                SetHead { text: "battery" }
                SetCard {
                    Item {
                        width: parent ? parent.width : 0
                        height: 104
                        Ring {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: 84
                            height: 84
                            n: 48
                            dot: 5
                            f: pg.bat ? pg.bat.percentage : 0
                        }
                        Column {
                            anchors { left: parent.left; leftMargin: 112; verticalCenter: parent.verticalCenter }
                            spacing: 4
                            Num { text: pg.bat ? Math.round(pg.bat.percentage * 100) + "%" : ""; font.pixelSize: 42 }
                            Lb { text: pg.stateText(); px: 11.5 }
                        }
                    }
                    SetRow {
                        visible: pg.showTime
                        label: pg.bat && pg.bat.state === UPowerDeviceState.Charging ? "time to full" : "time to empty"
                        value: pg.bat ? pg.hm(pg.bat.state === UPowerDeviceState.Charging ? pg.bat.timeToFull : pg.bat.timeToEmpty) : ""
                        divider: false
                    }
                }
            }

            Column {
                visible: pg.health >= 0 || pg.cycles !== ""
                width: parent.width
                spacing: 10
                SetHead { text: "health" }
                SetCard {
                    SetRow { label: "maximum capacity"; value: pg.health + " %"; visible: pg.health >= 0; divider: pg.cycles !== "" }
                    SetRow { label: "charge cycles"; value: pg.cycles; visible: pg.cycles !== ""; divider: false }
                }
            }


            Column {
                visible: pg.hasBat
                width: parent.width
                spacing: 10
                SetHead { text: "history" }
                SetCard {
                    Row {
                        spacing: 18
                        Repeater {
                            model: ["live", "1 h", "24 h"]
                            Lb {
                                required property int index
                                required property string modelData
                                text: modelData
                                px: 11
                                color: pg.histRange === index ? Theme.fg : Theme.mute
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: pg.histRange = index }
                            }
                        }
                        Lb {
                            visible: pg.histRange === 0
                            px: 11
                            color: Theme.fg
                            text: BatteryHistory.watts > 0 ? `+${BatteryHistory.watts.toFixed(1)} W charging`
                                : BatteryHistory.watts < 0 ? `${BatteryHistory.watts.toFixed(1)} W` : pg.stateText()
                        }
                    }
                    Item {
                        id: chart
                        width: parent.width
                        height: 120
                        HoverHandler { id: hh; cursorShape: Qt.CrossCursor }
                        readonly property var hit: {
                            const d = hist.pts;
                            if (!hh.hovered || d.length < 1) return null;
                            const t = Date.now() / 1000 - hist.win * (1 - hh.point.position.x / width);
                            let b = null, bd = Infinity;
                            for (const x of d) { const dd = Math.abs(x[0] - t); if (dd < bd) { bd = dd; b = x; } }
                            return bd <= (hist.rng === 0 ? 5 : hist.rng === 1 ? 120 : 300) ? b : null;
                        }
                        readonly property real hx: hit ? width - (Date.now() / 1000 - hit[0]) / hist.win * width : 0
                        readonly property real hv: hit ? (hist.rng === 0 ? Math.abs(hit[1]) / hist.yTop : hit[1]) : 0
                        Canvas {
                            id: hist
                            anchors.fill: parent
                            readonly property int rng: pg.histRange
                            readonly property real win: rng === 0 ? BatteryHistory.liveSpan : rng === 1 ? 3600 : BatteryHistory.span
                            property real yTop: 10 // full scale in W (live)
                            readonly property var pts: rng === 0 ? BatteryHistory.live : BatteryHistory.samples
                            readonly property color lineC: pg.hasBat && pg.bat.percentage <= 0.15 && pg.bat.state === UPowerDeviceState.Discharging ? Theme.red : Theme.fg
                            onPtsChanged: requestPaint()
                            onRngChanged: requestPaint()
                            onLineCChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            Connections { target: pg; function onActiveChanged() { if (pg.active) hist.requestPaint(); } }
                            onPaint: {
                                const g = getContext("2d"), w = width, h = height;
                                g.reset();
                                const live = rng === 0, span = win, gap = live ? 5 : 300;
                                const t1 = Date.now() / 1000, t0 = t1 - span;
                                const d = pts.filter(x => x[0] >= t0 - 120);
                                let top = 1;
                                if (live) { top = 10; for (const x of d) top = Math.max(top, Math.ceil(Math.abs(x[1]) / 5) * 5); }
                                const V = x => live ? Math.abs(x[1]) / top : x[1];
                                const X = t => (t - t0) / span * w, Y = p => h - 2 - p * (h - 4);
                                g.strokeStyle = Theme.s3; g.lineWidth = 1;
                                for (const p of [0, 0.5, 1]) { g.beginPath(); g.moveTo(0, Math.round(Y(p)) + 0.5); g.lineTo(w, Math.round(Y(p)) + 0.5); g.stroke(); }
                                if (d.length < 2) return;
                                const chg = x => live ? x[1] > 0 : x[2];
                                g.fillStyle = Qt.rgba(lineC.r, lineC.g, lineC.b, 0.18);
                                for (let i = 1; i < d.length; i++) {
                                    if (!chg(d[i]) || d[i][0] - d[i - 1][0] > gap) continue;
                                    g.beginPath();
                                    g.moveTo(X(d[i - 1][0]), h); g.lineTo(X(d[i - 1][0]), Y(V(d[i - 1])));
                                    g.lineTo(X(d[i][0]), Y(V(d[i]))); g.lineTo(X(d[i][0]), h);
                                    g.closePath(); g.fill();
                                }
                                g.strokeStyle = lineC; g.lineWidth = 2; g.lineJoin = "round";
                                g.beginPath();
                                for (let i = 0; i < d.length; i++) {
                                    const x = X(d[i][0]), y = Y(V(d[i]));
                                    if (i === 0 || d[i][0] - d[i - 1][0] > gap) g.moveTo(x, y); else g.lineTo(x, y);
                                }
                                g.stroke();
                                if (live) {
                                    yTop = top;
                                    g.fillStyle = Theme.mute; g.font = "10px monospace";
                                    g.fillText(top + " W", 2, 11);
                                }
                            }
                        }
                        Rectangle { visible: chart.hit !== null; x: Math.round(chart.hx); width: 1; height: parent.height; color: Theme.mute }
                        Rectangle {
                            visible: chart.hit !== null
                            width: 8; height: 8; radius: 4
                            x: chart.hx - 4
                            y: parent.height - 2 - chart.hv * (parent.height - 4) - 4
                            color: hist.lineC
                        }
                        Lb {
                            visible: hist.pts.length < 2
                            anchors.centerIn: parent
                            px: 10.5
                            color: Theme.mute
                            text: pg.histRange === 0 ? "reading power…" : "not enough history yet — a sample a minute"
                        }
                    }
                    Row {
                        width: parent.width
                        Lb {
                            width: parent.width / 2
                            px: 10
                            color: Theme.mute
                            text: chart.hit ? Qt.formatDateTime(new Date(chart.hit[0] * 1000), pg.histRange === 0 ? "hh:mm:ss" : "hh:mm")
                                + " · " + (pg.histRange === 0 ? `${chart.hit[1] > 0 ? "+" : ""}${chart.hit[1].toFixed(1)} W`
                                    : `${Math.round(chart.hit[1] * 100)} %${chart.hit[2] ? " · charging" : ""}`)
                                : pg.histRange === 0 ? "5 min" : pg.histRange === 1 ? "1 h" : "24 h"
                        }
                        Lb { width: parent.width / 2; horizontalAlignment: Text.AlignRight; px: 10; color: Theme.mute; text: "now" }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 10
                SetHead { text: "power mode" }
                SetCard {
                    Repeater {
                        model: Rules.modes.slice(0, Rules.modeCount)
                        SetRow {
                            required property var modelData
                            required property int index
                            label: modelData.name
                            value: modelData.what
                            clickable: true
                            divider: index < Rules.modeCount - 1
                            onHit: { Sounds.play("tick"); Rules.setMode(index); }
                            Rectangle {
                                visible: Rules.mode === index
                                width: 9
                                height: 9
                                radius: 4.5
                                color: Theme.accent
                            }
                        }
                    }
                    Lb {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        topPadding: 12
                        text: Rules.store.ultra ? `battery saver · ${Rules.rates[0]} hz, no motion, no blur, no shadows — your settings come back when you leave` : "cpu profile only · hz, motion and looks stay yours"
                    }
                    Lb {
                        visible: Rules.powerOk && !PowerProfiles.hasPerformanceProfile
                        width: parent.width
                        wrapMode: Text.WordWrap
                        topPadding: 8
                        text: "no performance profile on this machine"
                    }
                    Lb {
                        visible: !Rules.powerOk
                        width: parent.width
                        wrapMode: Text.WordWrap
                        topPadding: 8
                        px: 10
                        color: Theme.red
                        text: "power-profiles-daemon isn't answering — the cpu profile can't change (battery saver's screen and looks still apply). fix: sudo systemctl enable --now power-profiles-daemon"
                    }
                }
            }

            Column {
                visible: pg.hasBat
                width: parent.width
                spacing: 10
                SetHead { text: "automatic" }
                SetCard {
                    SetToggle {
                        label: "auto saver on battery"
                        on: Rules.store.powerAuto
                        divider: false
                        onFlip: want => Rules.store.powerAuto = want
                    }
                    Lb {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        topPadding: 10
                        px: 10.5
                        text: "unplug — battery saver takes over by itself · plug in — the mode you had comes back · a mode picked by hand on battery cancels the return"
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 10
                SetHead { text: "shell performance" }
                SetCard {
                    SetPick {
                        label: "shell"
                        opts: ["full", "trim", "lite"]
                        cur: Theme.state.perf
                        divider: false
                        onPicked: i => Theme.state.perf = i
                    }
                    Lb {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        topPadding: 10
                        px: 10.5
                        text: Theme.state.perf === 0 ? "full · stats every 2 s · recording check every 3 s · visualisers and ambient motion as set"
                            : Theme.state.perf === 1 ? "trim · stats every 4 s · recording check every 6 s · the orb breathes at half rate"
                            : "lite · stats every 8 s · recording check every 12 s · visualisers off, the cat and the spinning covers stand still, the orb frozen"
                    }
                }
            }

            // idle: lock, screen off and sleep on one scale, per power mode --
            // the picker chooses whose times the marks edit, and a mode that
            // was never edited follows balanced. One home for all three, here
            // with the power modes. Past 60 — never
            Column {
                width: parent.width
                spacing: 10
                SetHead { text: "idle · " + Rules.modes[pg.idleEd].name }
                SetCard {
                    SetPick {
                        label: "power mode"
                        seg: 92 // "battery saver" fits its segment
                        opts: Rules.modes.slice(0, Rules.modeCount).map(m => m.name)
                        cur: pg.idleEd
                        onPicked: i => pg.idleEd = i
                    }
                    SetToggle {
                        label: "follow balanced"
                        sub: "this mode uses the balanced idle times"
                        visible: pg.idleEd !== 2
                        on: Rules.idleFollows(pg.idleEd)
                        onFlip: want => { Rules.setIdleFollow(pg.idleEd, want); Rules.idle(); }
                    }
                    Item {
                        id: idleLine
                        width: parent.width
                        height: 340
                        readonly property var at: [lk.v, dp.v, zz.v]

                        Repeater {
                            model: 61
                            Rectangle {
                                required property int index
                                readonly property int lvl: idleLine.at.filter(m => m && m <= index).length
                                x: index * 12 - 3
                                y: 296
                                width: 7
                                height: 7
                                radius: 3.5
                                color: lvl ? Theme.s3 : Theme.fg
                            }
                        }
                        // never -- an empty ring beyond the scale
                        Rectangle { x: 62 * 12 - 6; y: 293; width: 13; height: 13; radius: 6.5; color: "transparent"; border { width: 1; color: Theme.mute } }
                        Repeater {
                            model: [0, 15, 30, 45, 60]
                            Lb { required property int modelData; x: modelData * 12 - width / 2; y: 318; text: modelData; px: 10 }
                        }
                        Lb { x: 62 * 12 - width / 2; y: 318; text: "never"; px: 10 }

                        Mark { id: lk; row: 0; label: "lock"; value: Rules.idleMin(pg.idleEd, 0); onMoved: (v, ed) => { Rules.setIdleMin(ed, 0, v); Rules.idle(); } }
                        Mark { id: dp; row: 1; label: "screen off"; value: Rules.idleMin(pg.idleEd, 1); onMoved: (v, ed) => { Rules.setIdleMin(ed, 1, v); Rules.idle(); } }
                        Mark { id: zz; row: 2; label: Rules.hibernateOn ? "sleep · hibernate" : "sleep"; value: Rules.idleMin(pg.idleEd, 2); onMoved: (v, ed) => { Rules.setIdleMin(ed, 2, v); Rules.idle(); } }
                    }
                    Row {
                        spacing: 26
                        Repeater {
                            model: [["awake", Theme.fg], ["asleep", Theme.s3]]
                            Row {
                                required property var modelData
                                spacing: 10
                                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: parent.modelData[1] }
                                Lb { text: parent.modelData[0]; px: 10 }
                            }
                        }
                    }
                    SetPick {
                        label: "sleep into"
                        visible: Rules.canHibernate
                        opts: ["suspend", "hibernate"]
                        cur: Rules.store.hibernate ? 1 : 0
                        onPicked: i => { Rules.store.hibernate = i === 1; Rules.idle(); }
                    }
                    SetToggle {
                        label: "caffeine"
                        on: Sys.caffeine
                        divider: false
                        onFlip: want => Sys.caffeine = want
                    }
                }
            }
        }
    }

    // an idle mark: leg to the scale, Doto number and name. Drag along the
    // scale, left/right -- by a minute; past 60 -- never (0). While dragging
    // -- its own v; rules.json and hypridle update on release or after
    // 400 ms of silence
    component Mark: Item {
        id: mk
        property int row
        property string label
        property int value
        property int v: value
        signal moved(int v, int ed)
        property int ed: 2 // mode captured when the edit started, not when the timer fires
        function put(m) {
            m = m > 60.5 ? 0 : Math.max(1, Math.round(m));
            if (m === v) return;
            v = m;
            ed = pg.idleEd;
            wait.restart();
        }
        onValueChanged: if (!ma.pressed && !wait.running) v = value
        function flush() { if (wait.running && !ma.pressed && v !== value) { wait.stop(); moved(v, ed); } }
        Timer { id: wait; interval: 400; onTriggered: if (!ma.pressed && mk.v !== mk.value) mk.moved(mk.v, mk.ed) }

        x: (v || 62) * 12
        y: row * 76
        width: 140
        height: 296 - y
        activeFocusOnTab: true
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Left) put(v ? v - 1 : 60);
            else if (e.key === Qt.Key_Right) put(v ? v + 1 : 61);
            else return;
            e.accepted = true;
        }
        Behavior on x { NumberAnimation { duration: 120 } }

        Rectangle { width: 1; height: parent.height; color: mk.activeFocus || ma.pressed ? Theme.fg : Theme.mute }
        Column {
            x: 12
            Num { text: mk.v || "—"; font.pixelSize: 40 }
            Lb { topPadding: 6; text: mk.label; px: 10; color: mk.activeFocus ? Theme.fg : Theme.grey }
        }
        MouseArea {
            id: ma
            width: parent.width
            height: 76
            preventStealing: true
            cursorShape: Qt.SizeHorCursor
            onPressed: mk.forceActiveFocus()
            onPositionChanged: e => mk.put(mapToItem(idleLine, e.x, 0).x / 12)
            onReleased: {
                wait.stop();
                if (mk.v !== mk.value) mk.moved(mk.v);
            }
        }
    }
}
