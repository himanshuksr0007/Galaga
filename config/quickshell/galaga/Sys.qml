pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import qs.services
import qs.settings

// what the bar, quick settings, Galaga and the lock touch: sound, brightness, recording, night light, airplane mode, caffeine, vpn
Singleton {
    id: root

    // wallpaper picker open -- home changes the wallpaper immediately, without a wave: the picker already showed it
    property bool wallOpen: false
    // a panel opened by a click from the bar is up: an auto-hidden bar stays
    // on screen until it closes (shell.qml sets this; keyboard opens don't)
    property bool barMenu: false
    // screen name -> the bar there is visible by mode and taking space:
    // the island sits under a top bar only while this is true (bar/Bar.qml)
    property var barVisible: ({})

    // ---- sound ----
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var mic: Pipewire.defaultAudioSource
    PwObjectTracker { objects: root.effOut && root.effOut !== root.sink ? [root.sink, root.mic, root.effOut] : [root.sink, root.mic] }
    readonly property real vol: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? true
    readonly property bool micOn: !(mic?.audio?.muted ?? true)
    function setVol(v) {
        if (!sink?.audio) return;
        sink.audio.muted = false;
        sink.audio.volume = Math.max(0, Math.min(1, v));
        Sounds.play("tick"); // every caller is a hand: the quick slider, the bar/home wheel, the keys below
    }
    // volume keys from the shell, like the brightness ones (services/Backlight): the shell sets
    // the value itself, so the level, the Galaga strip and the tick always agree -- and a change
    // nobody asked for (an app, wireplumber) stays silent, which a wpctl bind could never tell
    // apart. Step and ceiling match hypr/variables.lua (volumeStep 5, volumeMax 100)
    function stepVol(d) { setVol(vol + d * 0.05); }
    GlobalShortcut { appid: "shell"; name: "volUp"; description: "volume +"; onPressed: root.stepVol(1) }
    GlobalShortcut { appid: "shell"; name: "volDown"; description: "volume -"; onPressed: root.stepVol(-1) }
    // someone is listening to the microphone -- the center of the bar mark turns red
    PwNodeLinkTracker { id: micUse; node: root.mic }
    readonly property bool live: recording || micUse.linkGroups.length > 0

    // ---- a bluetooth output takes over when it connects, and hands
    // back when it goes. A bluez sink that appears becomes the output,
    // through Eq.pick so a device with its eq on gets the chain in front
    // of it and one without is the plain default. When one vanishes and
    // the output is not another bluetooth device still here, the output
    // returns home: the last non-bluetooth output in use, else the
    // built-in sink. A manual pick in between stands -- nothing here
    // re-fires until the next connect or disconnect. The first look
    // only seeds the list: what is already connected at shell start is
    // a state, not a connection, and a shell restart must not yank the
    // output away from where the user left it ----
    readonly property var btOuts: Pipewire.nodes.values.filter(n => n.isSink && !n.isStream && /^bluez_output/.test(n.name))
    property var btOutNames: null
    property string homeSink: ""
    // the output sound actually comes out of: the device the chain feeds
    // when the chain is the default, the default itself otherwise
    readonly property var effOut: sink === Eq.node ? Eq.engaged : sink
    // the bar/home sound glyph follows the device sound actually leaves
    // through: headphones when that device says so, speaker otherwise.
    // Detection is best-effort over WirePlumber properties and degrades to
    // the speaker glyph; a bluetooth output only counts when its address
    // matches a connected audio device, so connected buds do not light the
    // icon while sound goes to the speakers
    readonly property bool headphones: {
        const s = effOut;
        if (!s) return false;
        const p = s.properties ?? ({});
        const icon = String(p["device.icon-name"] || p["device.icon_name"] || p["media.icon-name"] || "").toLowerCase();
        const form = String(p["device.form-factor"] || "").toLowerCase();
        if (/headphone|headset|hands-?free|earbud/.test(icon) || /headphone|headset|hands-?free|earbud/.test(form)) return true;
        const meta = [s.name, s.description, s.nickname, p["device.profile.description"], p["device.profile.name"]]
            .filter(Boolean).join(" ").toLowerCase();
        if (/(?:^|[^a-z])(headphones?|headset|earphones?|earbuds?|airpods|buds)(?:$|[^a-z])/.test(meta)) return true;
        if (s.name?.startsWith("bluez_output.")) {
            const bt = Bluetooth.devices.values.find(d => d.connected && s.name.includes(d.address.replace(/:/g, "_")));
            if (bt && (bt === buds || /head|ear|bud|pod/.test(`${bt.icon} ${bt.deviceName} ${bt.name}`.toLowerCase()))) return true;
        }
        return false;
    }
    readonly property string volIcon: headphones ? (muted ? "\u{F07CE}" : "\u{F02CB}") : (muted ? "\u{F075F}" : "\u{F057E}")
    onEffOutChanged: if (effOut && !/^bluez_output/.test(effOut.name)) homeSink = effOut.name
    onBtOutsChanged: btAuto()
    function btAuto() {
        const now = btOuts.map(n => n.name);
        if (btOutNames === null) { btOutNames = now; return; }
        const appeared = now.filter(x => !btOutNames.includes(x));
        const gone = btOutNames.filter(x => !now.includes(x));
        btOutNames = now;
        if (appeared.length) {
            const dev = btOuts.find(n => n.name === appeared[appeared.length - 1]);
            if (dev) Eq.pick(dev);
            return;
        }
        if (!gone.length) return;
        if (effOut && /^bluez_output/.test(effOut.name)) return; // another bluetooth device still has the output
        const rest = Pipewire.nodes.values.filter(n => n.isSink && !n.isStream && n !== Eq.node && !/^bluez_output/.test(n.name));
        const home = rest.find(n => n.name === homeSink)
                  ?? rest.find(n => !/^raop_sink/.test(n.name) && !/\.usb-/.test(n.name) && !/HDMI/.test(n.name))
                  ?? rest[0];
        if (home) Eq.pick(home);
    }

    // ---- brightness: shared with demonshot Backlight (the device is found by brightnessctl) ----
    readonly property real bri: Backlight.value
    readonly property bool hasBri: !!Backlight.dev // no backlight (desktop PC with a monitor) -- no brightness controls
    function setBri(v) { Backlight.set(v); }
    // brightness of the monitor the panel was opened on: built-in -- the backlight, external -- DDC.
    // The panel lives on one screen, but Super+A and a hot-edge peek open it "on" Hyprland's focus
    property string panelMon: ""
    readonly property bool panelBriExternal: panelMon !== "" && !panelMon.startsWith("eDP")
    readonly property real panelBri: panelBriExternal ? Backlight.ddc : Backlight.value
    function setPanelBri(v) { panelBriExternal ? Backlight.setDdc(v) : Backlight.set(v); }
    Binding { target: Backlight; property: "steps"; value: Theme.state.briSteps }

    // ---- recording and airplane mode: hypr keybinds toggle them too, hence watching. Night light -- shared with demonshot, in its rules.json
    // the two halves are watched apart: the recorder check is one pgrep on the shell's check
    // cadence (Theme.sysPollMs) -- no shell, no pipeline, and recordings can start outside
    // the shell, so there is nothing to listen to instead. rfkill can speak for itself:
    // one quiet `rfkill event` listener replaces the old 15 s poll -- an outside toggle
    // (a fn key, another tool) shows at once and nothing spawns while nothing changes.
    // The listener dying falls back to a knock once a minute, and Quick still asks for a
    // fresh read when it opens (pollAir)
    property bool rec: false
    readonly property string nightMode: Rules.nightModeEff
    // warm right now: manual on, or auto between sunset and sunrise
    readonly property bool night: nightMode === "on" || (nightMode === "auto" && afterSunset)
    property bool afterSunset: false
    property bool air: false
    Process {
        id: recPoll
        command: ["pgrep", "-f", "^gpu-screen-recorder( |$)"]
        stdout: StdioCollector { onStreamFinished: root.rec = text.trim().length > 0 }
    }
    Timer { running: true; repeat: true; interval: Theme.sysPollMs; triggeredOnStart: true; onTriggered: recPoll.running = true }
    Process {
        id: airPoll
        command: ["sh", "-c", "rfkill -rno SOFT | grep -qv '^blocked' || echo air"]
        stdout: StdioCollector { onStreamFinished: root.air = text.includes("air") }
    }
    Process {
        id: airWatch
        running: true
        command: ["rfkill", "event"]
        stdout: SplitParser { onRead: () => root.pollAir() }
        onExited: airRetry.start()
    }
    Timer { id: airRetry; interval: 60000; onTriggered: { root.pollAir(); airWatch.running = true; } }
    Component.onCompleted: root.pollAir()
    function pollAir() { if (!airPoll.running) airPoll.running = true; }

    function sh(c) { Quickshell.execDetached(["sh", "-c", c]); }
    // recording settings from Theme.state (quick/Rec) -> gpu-screen-recorder flags; the screenshot tool takes them too
    readonly property var recFps: [30, 60, 120]
    function recArgs() {
        const st = Theme.state;
        const a = ["", "default_output", "default_input", "default_output|default_input"][st.recAudio];
        return `-f ${st.recFps} -q ${["medium", "high", "very_high", "ultra"][st.recQuality]} -cursor ${st.recCursor ? "yes" : "no"}` + (a ? ` -a "${a}"` : "");
    }
    // recording runs detached under a wrapper that watches it: the wrapper survives a
    // shell restart/crash (a Quickshell Process child would be SIGKILLed with the shell,
    // losing the mp4), announces started only once the recorder survived a moment, and
    // announces saved/failed from its exit code and stderr. rec stays the poll truth;
    // recMine covers the gap until the poll first sees our recorder (or gives up)
    property bool recMine: false
    readonly property bool recording: rec || recMine || recDelay.running
    property var recTarget: []
    function startRecording(delaySec, target) {
        if (recording) return false; // never stack a second recorder on a running/pending one
        recTarget = target;
        if (delaySec > 0) { recDelay.interval = delaySec * 1000; recDelay.restart(); }
        else launchRecording();
        return true;
    }
    function launchRecording() {
        recMine = true;
        recMineT.restart();
        Quickshell.execDetached(["sh", "-c",
            'd="$(xdg-user-dir VIDEOS)"; mkdir -p "$d"; err="${XDG_RUNTIME_DIR:-/tmp}/galaga-rec.err"; : >"$err"; '
            + '(trap - INT; exec gpu-screen-recorder "$@" ' + recArgs() + ' -o "$d/rec-$(date +%F_%H-%M-%S).mp4") 2>"$err" & pid=$!; '
            + 'sleep 0.8; kill -0 $pid 2>/dev/null && notify-send -a Galaga "Recording." "ctrl+alt+r -- stop"; '
            + 'wait $pid; rc=$?; '
            + 'if [ $rc -eq 0 ]; then notify-send -a Galaga "Recording saved." ""; '
            + 'else notify-send -a Galaga "Recording failed." "$(tail -3 "$err" | tail -c 300)"; fi',
            "sh", ...recTarget]);
        if (!recPoll.running) recPoll.running = true;
    }
    Timer {
        id: recDelay
        onTriggered: root.launchRecording()
    }
    // our recorder either shows up in the poll (rec takes over) or it failed: either way
    // the optimistic flag ends. Poll cadence is Theme.sysPollMs, so allow two rounds
    Timer {
        id: recMineT
        interval: Theme.sysPollMs * 2 + 2000
        onTriggered: root.recMine = false
    }
    onRecChanged: if (rec) { recMine = false; recMineT.stop(); }
    // region pick as its own process: a cancelled slurp starts nothing, flips
    // nothing and notifies nothing -- the old shell line left a false red dot
    Process {
        id: slurpProc
        command: ["slurp", "-f", "%wx%h+%x+%y"]
        stdout: StdioCollector { onStreamFinished: slurpProc.sel = text.trim() }
        property string sel: ""
        onExited: code => {
            if (code === 0 && /^\d+x\d+\+-?\d+\+-?\d+$/.test(sel))
                root.startRecording(0, ["-w", "region", "-region", sel]);
            else if (!recPoll.running)
                recPoll.running = true;
        }
    }
    // second time -- stop; a pending delay cancels instead of starting
    function toggleRec() {
        if (recDelay.running) { recDelay.stop(); return; }
        if (slurpProc.running) return;
        if (recording) {
            sh("pkill -INT -f '^gpu-screen-recorder( |$)'");
            return;
        }
        if (Theme.state.recArea) slurpProc.running = true;
        else startRecording(0, ["-w", Hyprland.focusedMonitor?.name ?? "screen"]);
    }
    // night light: off / on / auto. Auto is the solar schedule in-shell
    // (the source fork's external service is not in its repo): warmth from
    // Weather.sun's sunset to its sunrise, re-checked on the same 30 s
    // cadence as the theme schedule, so suspend across sunset catches up.
    // No sun times yet (offline first boot): hold identity rather than
    // invent a schedule; the first weather reply applies the right side.
    // Entering auto applies at once, not at the next tick
    property var nightApplied: null // last warmth answer sent to hyprsunset; null -- nothing sent yet
    function applyNight(force) {
        if (nightMode === "auto") {
            const sun = Weather.sun, now = new Date();
            afterSunset = !!sun && (now >= sun.set || now < sun.rise);
        }
        if (force || nightApplied !== night) {
            nightApplied = night;
            Rules.night(night);
        }
    }
    function setNightMode(m) { Rules.setNightMode(m); applyNight(true); }
    function toggleNight() { setNightMode(nightMode === "off" ? "on" : nightMode === "on" ? "auto" : "off"); }
    Timer { interval: 30000; repeat: true; running: root.nightMode === "auto"; onTriggered: root.applyNight() }
    Connections {
        target: Weather
        function onSunChanged() { if (root.nightMode === "auto") root.applyNight(); }
    }

    // ---- keyboard notices (settings -> notifications, all off by default): caps/num state and
    // the active layout, from Hyprland. The lock keys arrive as a non-consuming release bind
    // (keybinds.lua -> shell:keyboardLocks) and the state is re-read after a beat; layout
    // changes come as activelayout events. Virtual injectors (ydotool and friends) are ignored:
    // they announce their own layout and must not speak for the physical keyboard. Nothing
    // runs while all three notices are off -- the first read seeds the state when one turns on
    property string kbd: ""
    property var keyboardLayouts: [] // configured layouts of the main keyboard, display only (settings -> keyboard)
    property var capsLock: null
    property var numLock: null
    signal keyboardLockChanged(string key, bool enabled)
    readonly property bool kbdNotices: Theme.state.notifyCapsLock || Theme.state.notifyNumLock || Theme.state.notifyLayout
    function virtDev(name) { return /^(gswitch|ydotoold|libvirtualhid|agent-)/i.test(name ?? "") || /virtual/i.test(name ?? ""); }
    function refreshKeyboard() { if (kbdNotices) keyboardRead.restart(); }
    // settings -> keyboard shows the configured layouts: one read on open,
    // even with every notice off (the read itself fires no notice)
    function readKeyboard() { keyboardRead.restart(); }
    Timer { id: keyboardRead; interval: 30; onTriggered: if (!keyboard.running) keyboard.running = true; else restart() }
    Process {
        id: keyboard
        running: root.kbdNotices
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let keys;
                try { keys = JSON.parse(text).keyboards; } catch (e) { return; }
                const main = keys?.find(k => k.main && !root.virtDev(k.name)) ?? keys?.find(k => !root.virtDev(k.name));
                const layouts = main?.layout?.split(",") ?? [];
                const variants = main?.variant?.split(",") ?? [];
                root.keyboardLayouts = layouts.map((layout, i) => variants[i] ? `${layout} (${variants[i]})` : layout).filter(Boolean);
                if (!main) return;
                if (!root.kbd) root.kbd = main.active_keymap ?? "";
                const caps = root.capsLock, num = root.numLock;
                root.capsLock = main.capsLock ?? null;
                root.numLock = main.numLock ?? null;
                if (caps !== null && root.capsLock !== null && caps !== root.capsLock)
                    root.keyboardLockChanged("Caps Lock", root.capsLock);
                if (num !== null && root.numLock !== null && num !== root.numLock)
                    root.keyboardLockChanged("Num Lock", root.numLock);
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(e) {
            if (e.name !== "activelayout" || !root.kbdNotices) return;
            const at = e.data.indexOf(",");
            if (at < 0 || root.virtDev(e.data.slice(0, at))) return;
            root.kbd = e.data.slice(at + 1);
        }
    }
    function toggleAir() { Quickshell.execDetached(["rfkill", air ? "unblock" : "block", "all"]); air = !air; }
    function toggleMic() { if (mic?.audio) mic.audio.muted = !mic.audio.muted; }

    // ---- Nothing / CMF earbuds: ANC and charge via ./ear (their RFCOMM protocol). We ask when quick settings opens.
    // ponytail: we recognize by name, like Gadgetbridge; not Nothing -- ear will not reply, ear stays null ----
    readonly property var buds: Bluetooth.devices.values.find(d => d.connected && /^(nothing|cmf|ear)\b|^(buds|neckband) pro$/i.test(d.name)) ?? null
    property var ear: null // {mode?, l, r, case?} or {mode?, bat} for headphones and the neckband
    // the batteries the reply actually carried, in display order
    readonly property var earBat: ["bat", "l", "r", "case"].filter(k => ear?.[k] !== undefined)
    onBudsChanged: { ear = null; earTries = 0; earIgnore = ""; } // reconnect earns a fresh probe
    // right after connecting the channel is not ready yet -- ask again with backoff, but
    // cap it: a non-Nothing with a similar name must not be polled for the whole session.
    // ear exits 2 for "not a Nothing device" -- that address is ignored until it reconnects
    property int earTries: 0
    property string earIgnore: ""
    Timer {
        interval: 2000 << Math.min(root.earTries, 2)
        repeat: true
        running: !!root.buds && !root.ear && root.earTries < 5 && root.buds.address !== root.earIgnore
        onTriggered: root.earRun([])
    }
    // modes per model, as in BudsLink's device configs; a model not listed gets the full set -- the other Ear,
    // CMF and Headphone models all have it. No ANC at all (Ear (open)) -- the empty set, and the row hides
    readonly property var ancModes: {
        const n = buds?.deviceName || buds?.name || "";
        if (/ear \(open\)$/i.test(n)) return [];
        if (/ear \(stick\)$/i.test(n)) return [[1, "off"], [4, "on"]];
        if (/^cmf buds( 2a| neo)?$/i.test(n)) return [[5, "off"], [7, "transp"], [4, "on"]];
        if (/ear \(1\)$/i.test(n)) return [[5, "off"], [7, "transp"], [3, "low"], [1, "high"]];
        if (/buds pro$/i.test(n)) return [[5, "off"], [7, "transp"], [3, "low"], [2, "mid"], [1, "high"]];
        return [[5, "off"], [7, "transp"], [3, "low"], [2, "mid"], [1, "high"], [4, "auto"]];
    }
    property var earNext: null
    function earRun(a) {
        if (!buds) return;
        // the timer caps automatic probing; a manual open may always probe once
        if (!a.length && earP.running) return; // never queue empty probes back-to-back
        const c = [Quickshell.shellPath("ear"), buds.address, ...a];
        if (earP.running) earNext = c;
        else { earP.command = c; earP.running = true; }
    }
    function setAnc(m) { ear = Object.assign({}, ear, { mode: m }); earRun(["mode", m]); }
    Process {
        id: earP
        // a reply for the previous device is not applied to the one now connected
        stdout: StdioCollector { onStreamFinished: { if (earP.command[1] !== root.buds?.address) return; try { root.ear = JSON.parse(text); root.earIgnore = ""; } catch (e) { root.ear = null; } } }
        onExited: code => {
            if (code === 2) root.earIgnore = earP.command[1];
            else if (!root.ear && earP.command[1] === root.buds?.address) root.earTries++;
            if (root.earNext) { const n = root.earNext; root.earNext = null; if (n[1] === root.buds?.address) { command = n; running = true; } }
        }
    }

    // ---- Bluetooth does not reconnect devices itself when the adapter comes back
    // on (pill, airplane mode, rfkill). BlueZ drops the connections first and only
    // then powers the adapter down (Connected:false 40-90 ms before Powered:false),
    // so a snapshot taken at switch-off is always empty. The connected list is
    // therefore written half a second late: switch-off cancels the pending write,
    // and btResume keeps what was there before. Turned a device off by hand, or
    // the buds went back in their case -- half a second later the list takes it ----
    readonly property var btOn: Bluetooth.devices.values.filter(d => d.connected).map(d => d.address)
    property var btResume: []
    onBtOnChanged: btKeep.restart()
    Timer { id: btKeep; interval: 500; running: true; onTriggered: if (Bluetooth.defaultAdapter?.enabled && !btResumeT.running) root.btResume = root.btOn }
    Connections {
        target: Bluetooth.defaultAdapter
        function onEnabledChanged() { if (Bluetooth.defaultAdapter.enabled) btResumeT.restart(); else { btKeep.stop(); btResumeT.stop(); } }
    }
    // the adapter needs a moment after power-on
    Timer { id: btResumeT; interval: 1500; onTriggered: { for (const d of Bluetooth.devices.values) if (root.btResume.includes(d.address) && !d.connected) d.connect(); } }

    // ---- caffeine: do not lock, dim or sleep. Persisted in rules.json
    // (Rules.store.caffeine, default off), so a restart brings it back
    // until it is switched off; the Quick tile and settings -> battery
    // both write this one property. Three legs while it is on: hypridle
    // gets no listeners (Rules.idle gates on the store), the Wayland idle
    // inhibitor below, and systemd-inhibit for logind idle/sleep. The lid
    // switch is deliberately not inhibited: closing the lid still sleeps
    property bool caffeine: Rules.store.caffeine
    onCaffeineChanged: {
        if (Rules.store.caffeine !== caffeine) Rules.store.caffeine = caffeine;
        Rules.idle();
    }
    // an external rules.json edit moves the tile and the inhibitors too
    Connections {
        target: Rules.store
        function onCaffeineChanged() { if (root.caffeine !== Rules.store.caffeine) root.caffeine = Rules.store.caffeine; }
    }
    Process {
        running: root.caffeine
        command: ["systemd-inhibit", "--what=idle:sleep", "--mode=block", "--who=Galaga", "--why=Caffeine", "sleep", "infinity"]
    }
    // the inhibitor window exists only while caffeine is on
    LazyLoader {
        active: root.caffeine
        IdleInhibitor {
            enabled: true
            window: PanelWindow {
                implicitWidth: 1
                implicitHeight: 1
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace: "galaga-caffeine"
                mask: Region {}
            }
        }
    }

    // ---- vpn: clash verge through its tray items, as agreed in demonshot.
    // ponytail: labels are English (language: en in verge); another language -- change the strings ----
    readonly property var verge: SystemTray.items.values.find(i => i.title === "clash-verge" || i.id.includes("clash-verge")) ?? null
    QsMenuOpener { id: vmenu; menu: root.verge?.menu ?? null }
    readonly property var vpnItems: ["System Proxy", "TUN Mode"]
    function vpnItem(l) { return vmenu.children.values.find(e => e.text.startsWith(l)) ?? null; }
    readonly property bool vpn: vpnItems.some(l => vpnItem(l)?.checkState === Qt.Checked)
    property var queue: []
    function toggleVpn() {
        if (!verge) return Quickshell.execDetached(["clash-verge"]); // asleep -- wake it
        queue = vpn ? vpnItems.filter(l => vpnItem(l)?.checkState === Qt.Checked) : vpnItems;
        presser.start();
    }
    // verge rebuilds the menu after every press -- one at a time
    Timer {
        id: presser
        interval: 350
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const [l, ...rest] = root.queue;
            root.queue = rest;
            if (l) root.vpnItem(l)?.triggered();
            if (!rest.length) stop();
        }
    }
}
