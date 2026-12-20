pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// house rules: ~/.config/demonshot/rules.json -- the single source of truth for settings.
// Editing from Settings writes the file (writeAdapter) and calls the needed apply itself;
// shell.qml calls monitor/input/motion/night/idle + Theme.apply at startup; windows() only from the Settings resize toggle.
// the lock (lock.qml) also reads Theme -> Rules, but applies nothing
Singleton {
    id: root

    readonly property string dir: Quickshell.env("HOME") + "/.config/demonshot"
    readonly property alias store: adapter

    // wait for the file when the singleton is created: otherwise the first one to read store (galaga at startup) gets the defaults, not rules.json
    Component.onCompleted: file.waitForJob()

    FileView {
        id: file
        path: root.dir + "/rules.json"
        blockLoading: true
        watchChanges: true
        onFileChanged: this.reload()
        // write -- once at the end of the turn: writeAdapter() on every field in a row mixes up neighbors (a preset changes four at once)
        onAdapterUpdated: Qt.callLater(file.writeAdapter)
        onLoadFailed: err => { if (err === FileViewError.FileNotFound) this.writeAdapter(); } // first run: file with defaults

        // defaults -- as in the hypr config now, so the first run does not shift anything
        JsonAdapter {
            id: adapter
            // Display
            property real monScale: 0      // 0 -- auto, hypr decides
            property real monRes: 0        // resolution: a scale XWayland follows too, so games render smaller; 0 -- off, monScale applies. Picking one clears the other
            property int refresh: 0        // 0 -- the screen's highest rate, like mode = "highres" in hyprland.lua
            property string main: ""       // whose monScale and refresh are (Rules.mon); empty -- the first monitor read decides
            // the other screens, if settings touched them, by Rules.key: { "TS2700-S6-1": { scale: 1, res: 0, refresh: 144, pos: [-560, -1440] } };
            // pos is relative to the main screen, which then sits at 0x0
            property var outs: ({})
            property int brightness: 62
            property bool night: false    // legacy bool, mirrored from nightMode ("on") for anything still reading it
            property string nightMode: "" // "off" | "on" | "auto" (sunset to sunrise, Sys.qml); empty -- not migrated yet, the legacy bool decides. Auto is never the default
            property int warmth: 4300
            property int gapsIn: 6
            property int gapsOut: 14
            property int border: 2
            property bool resizeBorders: true // resize_on_border: grab a window's border or corner and drag (windows())
            property int rounding: 0
            property bool blur: true
            property bool shadow: true
            property bool motion: true
            property string defaultLayout: "dwindle" // tiling layout (settings -> windows): "dwindle" as shipped, or "scrolling"
            property var wsLayouts: ({})             // per-desk override: desk id (as string) -> layout; missing -- the default
            property bool ultra: false   // battery saver mode (setMode 0; the key keeps its old name): 60 Hz and no decorations on top of the settings
            property bool game: false    // game mode, like caelestia: no animations, blur, shadows, gaps or rounding, tearing (Theme.apply)
            // what game mode keeps (settings -> windows -> in a game); tearing is always on in it (Isaqdn03's choices)
            property bool gameGaps: false   // gaps, border and rounding as set
            property bool gameMotion: false // animations
            property bool gameBlur: false
            property bool gameShadow: false
            property bool gameDnd: true     // auto game mode (services/Game) turns on do not disturb
            property bool powerAuto: false  // battery saver on battery, by itself (services/PowerAuto): unplug -- saver; plug in -- the mode you had comes back
            // Colors
            property int palette: 0
            property bool paintHypr: true
            property bool paintKitty: true
            // hands off (SenulMapa's guards, as settings): off -- the shell never writes that part of
            // the hypr config; for a rotated screen or a hand-built input setup it would fight you
            property bool manageMonitor: true
            property bool manageInput: true
            // Input -- as in hyprland/input.lua
            property int kbSwitch: 0      // index in switches
            property int repeatDelay: 250
            property int repeatRate: 35
            property bool natural: true
            property bool tap: true
            property bool typingOff: false
            property int scroll: 30       // % — scroll_factor 0.3
            property int sens: 0          // -100…100 → sensitivity -1…1
            property bool flat: false
            // the mouse's own pair (the ones above under touchpad are the pad's):
            // top-level input keywords, so the wheel inverts/speeds without touching the pad
            property bool mouseNatural: false
            property int mouseScroll: 100 // % — the mouse's scroll_factor 1.0
            // Idle: minutes, 0 -- never. The plain triple is balanced; the other
            // power modes inherit it until set (-1), battery saver included
            property int lockAfter: 3
            property int dpmsAfter: 5
            property int sleepAfter: 10
            property int batLock: -1
            property int batDpms: -1
            property int batSleep: -1
            property int saverLock: -1
            property int saverDpms: -1
            property int saverSleep: -1
            property int perfLock: -1
            property int perfDpms: -1
            property int perfSleep: -1
            property bool hibernate: true // suspend-then-hibernate
            property bool caffeine: false // do not lock, dim or sleep; persisted, so it survives a restart until switched off
            // System
            property bool roman: true
            // Notices. Do not disturb (also set by charms): regular notifications are not shown, critical ones -- always
            property bool dnd: false
            property int noteTime: 6      // s, if the app did not set its own; 0 -- wait until dismissed
            property int noteDeck: 5      // how many are visible in the deck
        }
    }

    function hypr(lua) { Quickshell.execDetached(["hyprctl", "eval", lua]); }

    // tiling layout per desk (settings -> windows). Only the two known names
    // ever reach the lua string; anything else in the store reads as dwindle.
    // A rule for a desk that does not exist yet is fine and does not keep it
    // alive -- no persistent flag, desks still come and go. shell.qml calls
    // layout() inside hypr(), so a config reload (which drops eval'd rules)
    // re-applies it
    readonly property var layouts: ["dwindle", "scrolling"]
    function layoutName(v) { return layouts.includes(v) ? v : "dwindle"; }
    function wsLayout(n) { return layoutName((store.wsLayouts ?? ({}))[String(n)] ?? store.defaultLayout); }
    function layout() {
        let lua = `hl.config({ general = { layout = "${layoutName(store.defaultLayout)}" } })`;
        for (let i = 1; i <= 10; i++)
            lua += `; hl.workspace_rule({ workspace = "${i}", layout = "${wsLayout(i)}" })`;
        hypr(lua);
    }
    function setDefaultLayout(v) { store.defaultLayout = layoutName(v); layout(); }
    function setWsLayout(n, v) {
        const o = Object.assign({}, store.wsLayouts);
        if (layoutName(v) === layoutName(store.defaultLayout)) delete o[String(n)];
        else o[String(n)] = layoutName(v);
        store.wsLayouts = o;
        layout();
    }

    // monitors from hyprctl monitors all -- enabled and not mirrors: w x h and rates are the current mode and its rates,
    // x, y, lw x lh -- where it is and how many logical px it spans (rotated -- swapped)
    property var mons: []
    property var allMons: [] // every non-mirror output, disabled ones included (settings -> displays outputs)
    // the main one -- the one monScale and refresh apply to (demonshot reads them too): the built-in, even disabled
    // (lid shut in a dock), else the first. Remembered in store.main by MODEL (no model -- by port): on a desktop the
    // screen order changes as things plug in, and a cable moves to another port or a dock -- the scale must not land
    // on another screen. An old store.main holding a port name is still found
    property string first: ""
    readonly property var mon: mons.find(m => m.name === (store.main || first)) ?? mons.find(m => m.model && m.model === (store.main || first))
        ?? { name: "", w: 0, h: 0, x: 0, y: 0, lw: 0, lh: 0, transform: 0, scale: 1, hz: 0, rates: [] }
    property bool monWanted: false // monitor() was called before the hyprctl reply arrived
    property bool driving: false   // this process drives the monitors (monitor() called by shell.qml); the lock only reads
    Process {
        id: monProc
        running: true
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const all = JSON.parse(text);
                const f = all.find(m => /^(eDP|LVDS|DSI)/.test(m.name)) ?? all.find(m => !m.disabled);
                root.first = f ? f.model.trim() || f.name : "";
                root.allMons = all.filter(m => m.mirrorOf === "none").map(m => ({
                    name: m.name, model: m.model.trim(), desc: m.description,
                    w: m.width, h: m.height, disabled: !!m.disabled
                }));
                root.mons = all.filter(m => !m.disabled && m.mirrorOf === "none").map(m => {
                    const rates = [...new Set(m.availableModes.map(s => /(\d+)x(\d+)@([\d.]+)/.exec(s))
                        .filter(r => r && +r[1] === m.width && +r[2] === m.height).map(r => Math.round(+r[3])))].sort((a, b) => a - b);
                    const t = m.transform % 2, lw = Math.round(m.width / m.scale), lh = Math.round(m.height / m.scale);
                    return { name: m.name, model: m.model.trim(), desc: m.description, w: m.width, h: m.height, x: m.x, y: m.y, lw: t ? lh : lw, lh: t ? lw : lh,
                             transform: m.transform, scale: m.scale, hz: Math.round(m.refreshRate), rates: rates.length ? rates : [Math.round(m.refreshRate)] };
                });
                if (root.pendingEnable && root.mons.some(m => m.name === root.pendingEnable)) {
                    root.pendingEnable = "";
                    root.monitor(); // its saved place, scale and rate, now that it exists again
                } else if (root.monWanted) root.monitor();
                else root.settle();
            }
        }
    }
    // auto -- hypr chooses the scale; which one it got, we learn by re-reading the monitors
    Timer { id: monReread; interval: 500; onTriggered: monProc.running = true }
    // what a screen is recorded under in outs: its model -- it is the monitor, not the port (a projector in the same HDMI
    // does not take the home monitor's place and rates; the home one through another port keeps its own); two identical
    // monitors, or one without a model -- the port name. Like Theme.sid
    function key(m) { return m.model && mons.filter(x => x.model === m.model).length === 1 ? m.model : m.name; }
    // a screen's own entry; by name -- the entry of a twin currently alone (its key became the model)
    function out(m) { return store.outs[key(m)] ?? store.outs[m.name]; }
    // what is chosen for a screen: scale (0 -- auto), resolution (0 -- off)
    // and refresh. Resolution and scale exclude each other: res is a scale
    // XWayland follows, scale is one it ignores (see monitor())
    function want(m) {
        if (m.name === mon.name) return { scale: store.monScale, res: store.monRes, refresh: refreshHz };
        const o = out(m);
        return { scale: o?.scale ?? m.scale, res: o?.res ?? 0, refresh: o?.refresh ?? m.hz };
    }
    // the hypr rule for a screen. It replaces the config's rule entirely -- the mode (current resolution) and the
    // rotation are carried as they are. Externals sit at pos relative to the main, the main then at 0x0: on auto hypr
    // would put it right of the explicit ones. The output is key()'s: desc: of the monitor, not the port -- a shell
    // rule lives in hypr until reload, and a projector in the same port would take this monitor's place and its mode
    // ponytail: vrr, 10-bit and hdr from user.lua are dropped by a shell rule; if needed, carry them from hyprctl like transform
    function rule(m) {
        const own = m.name === mon.name, w = want(m), pos = out(m)?.pos;
        const at = own ? (mons.some(x => x.name !== m.name && out(x)?.pos) ? "0x0" : "auto") : pos ? `${pos[0]}x${pos[1]}` : "auto";
        const output = key(m) !== m.name && m.desc ? `desc:${m.desc}` : m.name;
        return `hl.monitor({ output = ${JSON.stringify(output)}, mode = "${m.w}x${m.h}@${own ? hz : w.refresh}", position = "${at}", `
             + `scale = ${w.res || w.scale || '"auto"'}, transform = ${m.transform} })`;
    }
    // the main and the externals from outs -- in one eval, the main first: the rest stand relative to it. fresh -- re-read
    // first (a screen was plugged in): a burst of screensChanged collapses into one read 500 ms later, and the reply
    // already has the new screen. Only shell.qml calls this
    function monitor(fresh) {
        if (!store.manageMonitor) return; // settings -> displays -> arrange off: monitors are the hypr config's
        driving = true;
        if (fresh || !mons.length) {
            monWanted = true;
            if (fresh) monReread.restart();
            return;
        }
        monWanted = false;
        if (!store.main && first) store.main = first;
        const ms = mons.filter(m => m.name === mon.name || out(m)).sort((a, b) => (b.name === mon.name) - (a.name === mon.name));
        if (ms.length) hypr(ms.map(rule).join("\n"));
        // one XWayland switch for every screen: a hand-picked scale only sizes
        // apps, X apps (most games) ignore it and stay at full resolution.
        // Resolution on any ruled screen, or auto scale, lets them follow the
        // scale instead -- games render smaller, old apps keep their size.
        // A screen with no outs entry follows the config catch-all; its
        // resolution is unknown here and does not count
        const looks = ms.map(want);
        hypr(`hl.config({ xwayland = { force_zero_scaling = ${!looks.some(l => l.res) && looks.some(l => l.scale > 1)} } })`);
        monReread.restart();
    }
    // settings -> displays: scale (0 -- auto), resolution (0 -- off) or refresh
    // of the screen name. The main -- monScale/monRes and refresh, an external --
    // outs (place). Resolution and scale clear each other; turning resolution
    // off resets scale to auto. A size change -- settle fixes the edge to the
    // neighbour after the re-read
    function set(name, k, v) {
        const m = mons.find(x => x.name === name);
        if (!m) return;
        const extra = k === "res" ? { res: v, scale: 0 } : k === "scale" ? { scale: v, res: 0 } : { [k]: v };
        if (m.name !== mon.name) return place(name, m.x, m.y, extra);
        if (k === "res") { store.monRes = v; store.monScale = 0; }
        else if (k === "scale") { store.monScale = v; store.monRes = 0; }
        else store.refresh = v;
        monitor();
    }
    // arrange turned off in settings: hand XWayland back its default, so a
    // resolution picked earlier does not leave X apps following a scale the
    // shell no longer drives
    function xwaylandRestore() { hypr(`hl.config({ xwayland = { force_zero_scaling = true } })`); }
    // screen name -- at x, y (hypr logical px), extra -- its fields in outs. Every external is pinned with an explicit pos
    // relative to the main where it stands: a rule without a position would let hypr auto-place it and the neighbours shift
    function place(name, x, y, extra) {
        const b = name === mon.name ? { x, y } : mon, o = Object.assign({}, store.outs);
        for (const m of mons) {
            if (m.name === mon.name) continue;
            const p = m.name === name ? { x, y } : m;
            // an entry by port name is not deleted: if a twin returns, that screen is looked up by port again
            o[key(m)] = Object.assign({}, out(m), m.name === name ? extra : null, { pos: [p.x - b.x, p.y - b.y] });
        }
        store.outs = o;
        monitor();
    }
    function refreshMonitors() { if (!monProc.running) monProc.running = true; }
    // outputs on/off (settings -> displays, shown only with more than one).
    // Guards, in order: arrange off means hands off; the last enabled screen
    // never goes off; the main screen never goes off from here at all -- it
    // is the one settings is looking at, and turning it back on is always
    // allowed. Turning an external off starts a 15 s revert: unless it is
    // confirmed in settings, it comes back by itself, so a black screen is
    // never the end of the story. Re-enabling goes through monitor() once
    // the screen reads back, so its saved place, scale, resolution and
    // rate return instead of a bare preferred mode
    property string pendingDisable: "" // output awaiting confirmation, "" -- none
    property string pendingEnable: ""
    Timer {
        id: disableRevert
        interval: 15000
        onTriggered: {
            const name = root.pendingDisable;
            root.pendingDisable = "";
            if (name) root.setMonitorEnabled(name, true);
        }
    }
    function confirmDisable() { pendingDisable = ""; disableRevert.stop(); }
    function setMonitorEnabled(name, enabled) {
        if (!store.manageMonitor) return;
        const m = allMons.find(x => x.name === name);
        if (!m || m.disabled === !enabled) return;
        if (!enabled && (mons.length <= 1 || name === mon.name)) return;
        const output = m.model && allMons.filter(x => x.model === m.model).length === 1 && m.desc ? `desc:${m.desc}` : m.name;
        if (!enabled) {
            hypr(`hl.monitor({ output = ${JSON.stringify(output)}, disabled = true })`);
            pendingDisable = name;
            disableRevert.restart();
        } else {
            if (pendingDisable === name) confirmDisable();
            pendingEnable = name;
            hypr(`hl.monitor({ output = ${JSON.stringify(output)}, mode = "preferred", position = "auto", scale = "auto" })`);
        }
        monReread.restart();
    }
    // settings -> displays "forget": forget the externals' places, scales and rates -- back to the hypr config (user.lua). The
    // shell's rules live in hypr until the config is re-read -- ask for that; the rest returns via configreloaded (shell.qml)
    function forget() {
        store.outs = {};
        Quickshell.execDetached(["hyprctl", "reload"]);
    }

    function hits(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h; }
    // where screen r ({ x, y, w, h }, hypr logical px) lands if dropped as-is: flush against a neighbour's side, no
    // overlap, the shared edge at least a quarter of the shorter of the two; along the edge -- where it was dropped, but
    // sticking to the neighbour's edges and centre within near. Of all such places -- the nearest; none -- null
    function dock(r, others, near) {
        const stick = (v, lo, hi, to) => {
            v = Math.max(lo, Math.min(hi, v));
            return to.find(t => Math.abs(t - v) < near) ?? v;
        };
        let best = null, bd = Infinity;
        for (const o of others) {
            const kx = Math.min(r.w, o.w) / 4, ky = Math.min(r.h, o.h) / 4;
            const x = stick(r.x, o.x - r.w + kx, o.x + o.w - kx, [o.x, o.x + o.w - r.w, o.x + (o.w - r.w) / 2]);
            const y = stick(r.y, o.y - r.h + ky, o.y + o.h - ky, [o.y, o.y + o.h - r.h, o.y + (o.h - r.h) / 2]);
            for (const c of [{ x: o.x - r.w, y }, { x: o.x + o.w, y }, { x, y: o.y - r.h }, { x, y: o.y + o.h }]) {
                const p = { x: Math.round(c.x), y: Math.round(c.y), w: r.w, h: r.h }, d = Math.hypot(p.x - r.x, p.y - r.y);
                if (d < bd && !others.some(q => hits(p, q))) {
                    best = p;
                    bd = d;
                }
            }
        }
        return best;
    }
    // an external with an explicit pos overlapped a neighbour or floats in the air (scale changed, a screen returned, a
    // neighbour was dragged) -- to the nearest free edge, one per read. If we already asked for exactly there and hypr
    // did not put it -- do not insist, or it loops every half second. Tolerance 2 px -- logical-size rounding
    function settle() {
        if (!driving || mons.length < 2) return;
        const box = m => ({ x: m.x, y: m.y, w: m.lw, h: m.lh }), near = (a, b) => Math.abs(a - b) <= 2;
        const touch = (a, b) => (near(a.x + a.w, b.x) || near(b.x + b.w, a.x)) && a.y < b.y + b.h && b.y < a.y + a.h
                             || (near(a.y + a.h, b.y) || near(b.y + b.h, a.y)) && a.x < b.x + b.w && b.x < a.x + a.w;
        for (const m of mons) {
            const pos = out(m)?.pos;
            if (m.name === mon.name || !pos) continue;
            const r = box(m), rest = mons.filter(x => x !== m).map(box);
            if (!rest.some(o => hits({ x: r.x + 2, y: r.y + 2, w: r.w - 4, h: r.h - 4 }, o)) && rest.some(o => touch(r, o))) continue;
            const d = dock(r, rest, 0);
            if (d && (d.x - mon.x !== pos[0] || d.y - mon.y !== pos[1])) return place(m.name, d.x, d.y);
        }
    }
    readonly property var rates: mon.rates.length ? mon.rates : [60, 120]
    readonly property int refreshHz: store.refresh ? rates.reduce((a, b) => Math.abs(b - store.refresh) < Math.abs(a - store.refresh) ? b : a) : rates[rates.length - 1]
    readonly property real scale: store.monRes || store.monScale || mon.scale || 1 // what is actually set, including with auto
    readonly property var scales: ["auto", "1", "1.25", "1.5", "2"]
    function windows() {
        const s = store;
        hypr(`hl.config({ general = { gaps_in = ${s.gapsIn}, gaps_out = ${s.gapsOut}, border_size = ${s.border}, resize_on_border = ${s.resizeBorders}, extend_border_grab_area = 12 }, `
           + `decoration = { rounding = ${s.rounding}, blur = { enabled = ${blurOn} }, shadow = { enabled = ${shadowOn} } } })`);
    }
    // ponytail: on/off only; slam/snap -- override the curves from animations.lua
    function motion() { hypr(`hl.config({ animations = { enabled = ${moving} } })`); }
    readonly property var switches: [["alt+shift", "grp:alt_shift_toggle"], ["caps", "grp:caps_toggle"], ["ctrl+shift", "grp:ctrl_shift_toggle"]]
    function input() {
        if (!store.manageInput) return; // settings -> keyboard -> shell sets input off: keyboard/mouse are the hypr config's
        const s = store;
        hypr(`hl.config({ input = { kb_options = "${switches[s.kbSwitch]?.[1] ?? switches[0][1]}", repeat_delay = ${s.repeatDelay}, repeat_rate = ${s.repeatRate}, `
           + `sensitivity = ${s.sens / 100}, accel_profile = "${s.flat ? "flat" : "adaptive"}", natural_scroll = ${s.mouseNatural}, scroll_factor = ${s.mouseScroll / 100}, `
           + `touchpad = { natural_scroll = ${s.natural}, tap_to_click = ${s.tap}, disable_while_typing = ${s.typingOff}, scroll_factor = ${s.scroll / 100} } } })`);
    }
    // hibernation is not available everywhere (needs swap for resume, zram does not count) -- we ask logind. No -- regular sleep, the items
    // of hibernation are hidden. The reply arrived after idle() -- rewrite the config (the lock does not call idle(), so it is unaffected)
    property bool canHibernate: false
    property bool idleDone: false
    readonly property bool hibernateOn: store.hibernate && canHibernate
    onCanHibernateChanged: if (idleDone) idle()
    Process {
        running: true
        command: ["busctl", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "CanSuspendThenHibernate"]
        stdout: StdioCollector { onStreamFinished: root.canHibernate = text.includes('"yes"') }
    }
    // hypridle does not re-read the config on the fly: we write our own and restart it. Same text and hypridle alive -- leave it,
    // so a shell restart does not reset the idle counter. inhibit_sleep = 3 -- sleep waits until the lock is up (hypridle itself
    // only waits like that for hyprlock): otherwise the machine slept with qs half-started, and on wake the monitors blink --
    // one dropping in the first ~0.5 s of the lock's life kills qs
    // idle times per power mode (0 battery saver, 1 saver, 2 balanced, 3 performance;
    // i: 0 lock, 1 screen off, 2 sleep). -1 inherits balanced, 0 is never
    readonly property var idleKeys: [["batLock", "batDpms", "batSleep"], ["saverLock", "saverDpms", "saverSleep"],
                                     ["lockAfter", "dpmsAfter", "sleepAfter"], ["perfLock", "perfDpms", "perfSleep"]]
    function idleMin(p, i) {
        const v = store[idleKeys[Math.max(0, Math.min(3, p))][i]];
        return v < 0 ? store[idleKeys[2][i]] : v;
    }
    function setIdleMin(p, i, v) { store[idleKeys[Math.max(0, Math.min(3, p))][i]] = v; }
    function idleFollows(p) { return p !== 2 && [0, 1, 2].every(i => store[idleKeys[p][i]] < 0); }
    function setIdleFollow(p, on) {
        if (p === 2) return;
        for (let i = 0; i < 3; i++)
            store[idleKeys[p][i]] = on ? -1 : idleMin(p, i); // off: materialise, marks don't jump
    }
    // a mode change rewrites hypridle only if that mode's times actually differ
    // (idle()'s cmp guard); debounced -- setMode flips ultra before the profile,
    // so the mode passes through a neighbour on the way
    onModeChanged: if (idleDone) idleDebounce.restart()
    // 300 ms: the profile lands via D-Bus after ultra flips; cover the transit
    Timer { id: idleDebounce; interval: 300; onTriggered: root.idle() }
    function idle() {
        idleDone = true;
        const s = store, dpms = a => `hyprctl eval 'hl.dispatch(hl.dsp.dpms({action = "${a}"}))'`;
        const at = (min, on, back) => !s.caffeine && min ? `\nlistener {\n    timeout = ${min * 60}\n    on-timeout = ${on}${back ? `\n    on-resume = ${back}` : ""}\n}\n` : "";
        const conf = "# demonshot: written by Rules.idle() from rules.json, do not edit by hand\n"
            + "general {\n    lock_cmd = ~/.config/quickshell/rice/rice lock\n    inhibit_sleep = 3\n"
            + `    before_sleep_cmd = loginctl lock-session\n    after_sleep_cmd = ${dpms("on")}\n}\n`
            + at(idleMin(mode, 0), "loginctl lock-session") + at(idleMin(mode, 1), dpms("off"), dpms("on"))
            + at(idleMin(mode, 2), hibernateOn ? "systemctl suspend-then-hibernate" : "systemctl suspend");
        Quickshell.execDetached(["sh", "-c", 'f="$1/hypridle.conf"; printf %s "$2" | cmp -s - "$f" && pgrep -x hypridle >/dev/null && exit; '
                                       + 'printf %s "$2" > "$f"; pkill -x hypridle; exec hypridle -c "$f"', "sh", dir, conf]);
    }
    // the effective mode: a stored nightMode wins; before migration the legacy
    // bool decides (true -> "on", false -> "off" -- never "auto")
    readonly property string nightModeEff: ["off", "on", "auto"].includes(store.nightMode) ? store.nightMode
        : store.night ? "on" : "off"
    function setNightMode(m) {
        if (!["off", "on", "auto"].includes(m)) return;
        store.nightMode = m;
        store.night = m === "on";
    }
    // apply warmth (true) or identity (false) through the running hyprsunset
    // daemon's IPC -- no restart, no flash. No daemon yet: start one at
    // identity, give it a beat, then talk to it. IPC refused (old hyprsunset,
    // no daemon support): fall back to the old restart/kill so the setting
    // still takes. No hyprsunset installed: quietly nothing, as before.
    // Called with no argument it applies the manual mode; "auto" is Sys's
    // solar call and passes the answer in
    function night(warm) {
        const on = warm === undefined ? nightModeEff === "on" : !!warm;
        Quickshell.execDetached(["sh", "-c",
            'command -v hyprsunset >/dev/null || exit 0; '
            + 'if ! pgrep -x hyprsunset >/dev/null; then [ "$2" = on ] || exit 0; hyprsunset -i >/dev/null 2>&1 & sleep 0.3; fi; '
            + 'if [ "$2" = on ]; then hyprctl hyprsunset temperature "$1" >/dev/null 2>&1 && exit 0; '
            + 'pkill -x hyprsunset; exec hyprsunset -t "$1"; '
            + 'else hyprctl hyprsunset identity >/dev/null 2>&1 && exit 0; pkill -x hyprsunset; fi',
            "sh", String(Math.max(1000, Math.min(10000, Math.round(store.warmth)))), on ? "on" : "off"]);
    }

    // is anything serving the profiles? PowerProfiles (Quickshell.Services.UPower) is only a proxy:
    // with no daemon behind it the profile reads a stale default and setting it goes nowhere, silently.
    // powerprofilesctl is the daemon's own tool and answers only when a daemon does (power-profiles-daemon
    // itself, or tuned's ppd emulation) -- sh -c so a missing tool is a plain nonzero exit, not a spawn
    // failure. Probed at startup and whenever settings -> battery opens (checkPower); the page says when it's out
    property bool powerOk: true
    Process {
        id: powerProbe
        running: true
        command: ["sh", "-c", "powerprofilesctl get 2>/dev/null"]
        stdout: StdioCollector { onStreamFinished: if (/power-saver|balanced|performance/.test(text)) root.powerOk = true; }
        onExited: code => { if (code !== 0) root.powerOk = false; }
    }
    function checkPower() { powerProbe.running = true; }

    // power modes, like caelestia: power-profiles-daemon profile. battery saver on top -- 60 Hz, no animations, blur or shadows,
    // on top of your settings without touching them: exit -- they return. 0 battery saver . 1 saver . 2 balanced . 3 performance.
    // Windows (blur, shadows) are applied by the caller: demonshot -- windows(), galaga -- Theme.apply() (windows() would remove its rounding)
    readonly property var modes: [
        { name: "battery saver", short: "BAT", what: `power saver · ${rates[0]} hz · still` },
        { name: "saver", short: "ECO", what: "power saver" },
        { name: "balanced", short: "BAL", what: "balanced" },
        { name: "performance", short: "MAX", what: "performance" }
    ]
    readonly property int mode: store.ultra ? 0 : PowerProfiles.profile + 1
    readonly property int modeCount: PowerProfiles.hasPerformanceProfile ? 4 : 3
    function setMode(i) {
        i = Math.max(0, Math.min(modeCount - 1, i));
        const hz0 = hz, moving0 = moving;
        store.ultra = i === 0;
        PowerProfiles.profile = i === 0 ? PowerProfile.PowerSaver : i - 1;
        // monitor -- only the main one and only if the refresh rate is really different: reconfiguring the output
        // blinks the screen and resets hover (panels go dark)
        if (hz !== hz0 && mon.name) {
            hypr(rule(mon));
            monReread.restart();
        }
        if (moving !== moving0) motion();
    }
    // what is actually set: battery saver overrides the settings -- the lowest screen refresh rate, otherwise the closest to the selected
    readonly property int hz: store.ultra ? rates[0] : refreshHz
    readonly property bool moving: store.motion && !store.ultra && (!store.game || store.gameMotion)
    readonly property bool blurOn: store.blur && !store.ultra && (!store.game || store.gameBlur)
    readonly property bool shadowOn: store.shadow && !store.ultra && (!store.game || store.gameShadow)

}
