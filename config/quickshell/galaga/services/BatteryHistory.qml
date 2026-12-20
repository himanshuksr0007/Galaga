pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// battery charge history for settings -> battery: one sample a minute from
// UPower's display device, 24 h kept in ~/.cache/galaga/battery-history.json
// (atomic writes, survives shell restarts; a corrupt or short file is
// tolerated). Sample: [epoch s, 0..1, charging 0/1]. The sampler is the one
// always-on cost: a 60 s timer and a small file write a minute, only while
// a laptop battery exists. Referenced from shell.qml at startup so history
// starts with the shell, not with the first look at the chart.
Singleton {
    id: root

    readonly property real span: 24 * 3600 // s kept
    readonly property int step: 60         // s between samples
    property var samples: []
    property bool loaded: false
    readonly property var dev: UPower.displayDevice
    readonly property bool ready: !!dev && dev.isLaptopBattery
    readonly property string dir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/galaga"
    readonly property string path: dir + "/battery-history.json"

    // a stored sample is only trusted shaped like one: finite epoch not in
    // the future, a fraction, a charging flag. Anything else is dropped
    function clean(a, now) {
        if (!Array.isArray(a)) return [];
        return a.filter(x => Array.isArray(x) && x.length >= 2
                && isFinite(x[0]) && isFinite(x[1])
                && x[0] > now - span && x[0] <= now + step
                && x[1] >= 0 && x[1] <= 1)
            .map(x => [Math.floor(x[0]), x[1], x[2] ? 1 : 0])
            .sort((p, q) => p[0] - q[0]);
    }

    function sample() {
        if (!ready || !loaded) return;
        const t = Math.floor(Date.now() / 1000);
        const s = clean(root.samples, t);
        const last = s[s.length - 1];
        if (last && t - last[0] < step / 2) { root.samples = s; return; }
        s.push([t, Math.round(dev.percentage * 1000) / 1000,
                dev.state === UPowerDeviceState.Charging ? 1 : 0]);
        root.samples = s;
        file.setText(JSON.stringify(s));
    }

    // live view: real watts once a second, only while the chart is on screen
    // (liveOn, set by settings -> battery). Sample: [epoch s, signed W:
    // >0 charging, <0 discharging]; 5 min in memory. The reader is one sh
    // loop over sysfs -- power_now, else current_now x voltage_now, sign
    // from status -- resolving the BAT* device by type, never a hardcoded
    // BAT0. It runs only while liveOn; no battery, no process.
    readonly property real liveSpan: 300
    property bool liveOn: false
    property var live: []
    property real watts: 0
    Process {
        running: root.liveOn && root.ready
        command: ["sh", "-c",
            'while :; do '
            + 'for b in /sys/class/power_supply/BAT*; do '
            + '[ "$(cat "$b/type" 2>/dev/null)" = Battery ] || continue; '
            + 'st=$(cat "$b/status" 2>/dev/null); p=$(cat "$b/power_now" 2>/dev/null); '
            + 'if [ -n "$p" ]; then w=$(awk -v p="$p" "BEGIN{printf \\"%.3f\\", (p<0?-p:p)/1000000}"); '
            + 'else c=$(cat "$b/current_now" 2>/dev/null); v=$(cat "$b/voltage_now" 2>/dev/null); '
            + 'w=$(awk -v c="${c:-0}" -v v="${v:-0}" "BEGIN{printf \\"%.3f\\", (c<0?-c:c)*v/1000000000000}"); fi; '
            + 'case $st in Charging) echo "$w";; Discharging) echo "-$w";; *) echo 0;; esac; '
            + 'break; done; sleep 1; done']
        stdout: SplitParser {
            onRead: line => {
                const w = parseFloat(line);
                if (!isFinite(w)) return;
                root.watts = w;
                const t = Date.now() / 1000;
                const s = root.live.filter(x => t - x[0] <= root.liveSpan);
                s.push([t, w]);
                root.live = s;
            }
        }
    }

    Process { running: root.ready; command: ["mkdir", "-p", root.dir] }

    FileView {
        id: file
        path: root.path
        printErrors: false
        atomicWrites: true
        onLoadFailed: { root.loaded = true; root.sample(); }
        onLoaded: {
            try {
                const t = Date.now() / 1000;
                const have = root.samples.length ? root.samples[0][0] : Infinity;
                root.samples = clean(JSON.parse(text()), t).filter(x => x[0] < have).concat(root.samples);
            } catch (e) {}
            root.loaded = true;
            root.sample();
        }
    }

    Timer { running: root.ready && root.loaded; interval: root.step * 1000; repeat: true; onTriggered: root.sample() }
}
