//@ pragma IconTheme Rice
// the shell's icon theme is its own, not qtengine's: if that isn't loaded, Qt
// looks only in hicolor, and apps with generic icon names (kcalc and friends) get empty circles
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "app"
import "bar"
import "binds"
import "buds"
import "cal"
import "charms"
import "clip"
import "deck"
import "desktops"
import "expose"
import "genie"
import "galaga"
import "home"
import "inspect"
import "launcher"
import "meter"
import "mirror"
import "note"
import "polkit"
import "power"
import "quick"
import "settings"
import "shatter"
import "shot"
import "snap"
import "switcher"
import "vpn"
import "wall"
import "welcome"
import "services"

// galaga: rice in the spirit of nothing os. Home on the wallpaper, bar, launcher, quick settings,
// Galaga strips at the edges instead of OSD, notification island, power menu, settings, deck (bottom dashboard), clipboard, charms (emoji and symbols), screenshots, vpn, wallpapers. Lock -- a separate process (lock.qml).
// Switches from demonshot via `rice switch` / the Rice app -- hypr keybinds are shared (shell:*), each shell takes its own
ShellRoot {
    id: shell

    property bool meterOpen: false
    Launcher { id: launcher }
    IpcHandler {
        target: "colourpicker"
        enabled: Theme.state.featColourMeter
        function toggle(): void { shell.meterOpen = !shell.meterOpen; }
    }
    LazyLoader {
        active: Theme.state.featColourMeter && shell.meterOpen
        ColourMeter { onDismissed: shell.meterOpen = false }
    }
    Connections {
        target: Theme.state
        function onFeatColourMeterChanged() { if (!Theme.state.featColourMeter) shell.meterOpen = false; }
    }
    Quick {
        id: quick
        onPowerRequested: shell.openPower()
        onSettingsRequested: shell.openSettings()
        onMirrorRequested: shell.toggleMirror()
    }
    // the mirror loads only while open and unloads on close: the camera
    // device is released and no camera code stays resident. A missing
    // QtMultimedia backend leaves the frame on its message, never a
    // broken shell -- and nothing ever reopens it by itself
    property bool mirrorOpen: false
    LazyLoader {
        active: Theme.state.featMirror && shell.mirrorOpen
        Mirror {
            Component.onCompleted: open()
            onDismissed: shell.mirrorOpen = false
        }
    }
    function toggleMirror() {
        if (!Theme.state.featMirror) return;
        if (shell.mirrorOpen) shell.mirrorOpen = false;
        else shell.mirrorOpen = true;
    }
    Connections {
        target: Theme.state
        function onFeatMirrorChanged() { if (!Theme.state.featMirror) shell.mirrorOpen = false; }
    }
    property PanelWindow activePowerBar
    readonly property var statusMenus: [wifiMenu, btMenu, soundMenu]
    function statusOpen(except) {
        return statusMenus.some(menu => menu !== except && menu.open)
            || (activePowerBar && activePowerBar !== except && activePowerBar.powOpen);
    }
    function closeStatus(except, duration) {
        for (const menu of statusMenus) {
            if (menu === except || !menu.open) continue;
            menu.animationDuration = duration;
            menu.close();
        }
        if (activePowerBar && activePowerBar !== except && activePowerBar.powOpen) {
            activePowerBar.powerAnimationDuration = duration;
            activePowerBar.powOpen = false;
        }
    }
    function closeMusic(except) {
        for (const s of Array.from(screenSurfaces.instances))
            if (s.barObj !== except) s.barObj.musOpen = false;
    }
    function toggleStatus(menu, bar, origin) {
        shell.closeMusic(null);
        const switching = statusOpen(menu);
        closeStatus(menu, switching ? 180 : 0);
        closeTray();
        quick.close();
        menu.animationDuration = switching ? 312 : 0;
        if (!menu.open) {
            menu.screen = bar.screen;
            menu.triggerBar = bar;
            menu.popoverOrigin = origin;
        }
        menu.toggle();
    }
    function toggleBarPower(bar, anchor) {
        shell.closeMusic(null);
        const switching = statusOpen(bar);
        closeStatus(bar, switching ? 180 : 0);
        closeTray();
        quick.close();
        bar.powerAnimationDuration = switching ? 312 : 0;
        activePowerBar = bar;
        bar.togglePowerCard(anchor);
    }
    function toggleQuick(screen) {
        // a null screen never replaces the panel's: opening on an
        // arbitrary output is worse than opening where it last was
        if (!quick.open && screen) quick.screen = screen;
        quick.toggle();
    }
    function focusedScreen() {
        const name = Hyprland.focusedMonitor?.name;
        return Quickshell.screens.find(screen => screen.name === name) ?? Quickshell.screens[0] ?? null;
    }
    SoundMenu { id: soundMenu; onSettingsRequested: shell.openSettings("sound") }
    BtMenu { id: btMenu; onSettingsRequested: shell.openSettings("bt") }
    WifiMenu { id: wifiMenu; onSettingsRequested: shell.openSettings("wifi") }
    property PanelWindow trayBar
    property Item trayAnchor
    property bool trayOpen: false
    onTrayAnchorChanged: if (!trayAnchor) trayOpen = false
    function closeTray() { trayOpen = false; }
    function clearTray() {
        closeTray();
        trayAnchor = null;
        trayBar = null;
    }
    function toggleTray(bar, anchor) {
        shell.closeMusic(null);
        if (trayOpen && trayAnchor === anchor) return closeTray();
        quick.close();
        closeStatus(null, 0);
        launcher.close();
        trayBar = bar;
        trayAnchor = anchor;
        trayOpen = true;
        Sounds.play("pop");
    }
    LazyLoader {
        active: !!shell.trayAnchor
        TrayMenu {
            barWindow: shell.trayBar
            anchorItem: shell.trayAnchor
            opened: shell.trayOpen
            onDismissed: shell.closeTray()
            onExited: shell.clearTray()
        }
    }
    Connections {
        target: quick
        function onOpenChanged() { if (quick.open) { shell.closeTray(); shell.closeStatus(null, 0); shell.closeMusic(null); } }
    }
    Connections {
        target: Theme.state
        function onBarAtChanged() { shell.clearTray(); }
        function onBarChanged() { if (!Theme.state.bar.includes("trayApps")) shell.clearTray(); }
    }
    // auto-hide: a panel opened by a click from the bar holds the bar on
    // screen until every such panel closes; keyboard opens (Super, the
    // edge strip) don't. The flag is set at the bar's own click handlers
    // below and cleared when nothing is open any more
    property bool barMenuHeld: false
    readonly property bool anyBarPanel: quick.open || launcher.shown || shell.calOpen
        || shell.powerOpen || shell.trayOpen || statusOpen(null)
        || Array.from(screenSurfaces.instances).some(surface => surface.barObj.musOpen)
    onAnyBarPanelChanged: if (!anyBarPanel) barMenuHeld = false
    Binding { target: Sys; property: "barMenu"; value: shell.barMenuHeld && shell.anyBarPanel }

    // the settings app loads on first use, not at shell start: it is the
    // biggest object tree in the shell and most sessions never open it.
    // Closing it unloads it again -- the app asks out, the loader drops it
    // once the call has unwound, and the next open builds it fresh, like
    // any other app. A close from outside (alt+f4, the close bind) reaches
    // the window's own closed signal and unloads it the same way, so no
    // half-open state can wedge the app shut for the rest of the session.
    property bool powerOpen: false
    LazyLoader { id: powerL; active: shell.powerOpen; Power {
        Component.onCompleted: open()
        onDismissed: shell.powerOpen = false
    } }
    function openPower() { if (powerL.item) powerL.item.open(); else shell.powerOpen = true; }
    function togglePower() { if (shell.powerOpen && powerL.item) powerL.item.toggle(); else shell.powerOpen = true; }
    // scripts/altf4.sh talks to this target: shown -- so the script can close
    // the menu instead of the window under it; toggle -- the desktop branch,
    // the same as Super+Esc. The handler lives here, not in Power, so it
    // answers while the menu itself is unloaded (shown is simply false then)
    IpcHandler {
        target: "power"
        function toggle(): string { shell.togglePower(); return shell.powerOpen && powerL.item && powerL.item.shown ? "open" : "shut"; }
        function shown(): bool { return shell.powerOpen && powerL.item ? powerL.item.shown : false; }
    }
    LazyLoader { id: settingsL; Settings {
        onWallRequested: shell.wallsOpen = true
        onVpnRequested: vpn.toggle()
        onCloseRequested: Qt.callLater(() => { if (settingsL.item && !settingsL.item.visible) settingsL.active = false; })
        onClosed: Qt.callLater(() => settingsL.active = false)
    } }
    function openSettings(page) { settingsL.active = true; settingsL.item.open(page); }
    function toggleSettings() { settingsL.active = true; settingsL.item.toggle(); }
    // the task manager, hosted exactly like settings: loaded on first
    // use (ctrl+shift+esc, the app list entry), unloaded on close
    LazyLoader { id: taskmgrL; TaskMgr {
        onCloseRequested: Qt.callLater(() => { if (taskmgrL.item && !taskmgrL.item.visible) taskmgrL.active = false; })
        onClosed: Qt.callLater(() => taskmgrL.active = false)
    } }
    function toggleTaskMgr() { taskmgrL.active = true; taskmgrL.item.toggle(); }
    // charms loads on first open, not at shell start: its data file (charms.js,
    // ~116 KB of emoji, kaomoji and symbols) otherwise parses on every login
    // for a picker most sessions never open. Unlike settings it then stays
    // loaded -- it holds no processes or timers, and re-parsing per open
    // would trade the saving away
    LazyLoader { id: charmsL; Charms {} }
    function toggleCharms() { charmsL.active = true; charmsL.item.toggle(); }
    // the app list's Galaga Settings entry runs `rice settings`, which
    // lands here -- scripts reach the shell over qs ipc (altf4.sh and
    // minimise.sh do the same)
    IpcHandler {
        target: "settings"
        function toggle(): string { shell.toggleSettings(); return "ok"; }
    }
    // the app list's Task Manager entry runs `rice taskmgr`, which lands here
    IpcHandler {
        target: "taskmgr"
        function toggle(): string { shell.toggleTaskMgr(); return "ok"; }
    }
    Galaga {}
    Buds {}
    property bool calOpen: false
    LazyLoader { id: calL; active: shell.calOpen; Cal {
        onDismissed: shell.calOpen = false
    } }
    // clipboard, desktops overview and expose are viewers with no resident
    // job (cliphist is fed by the wl-paste watchers in hyprland's execs, the
    // overviews read Hyprland on open): like the wallpaper picker, they load
    // on first open and unload once fully closed
    property bool bindsOpen: false
    LazyLoader { id: bindsL; active: shell.bindsOpen; Binds {
        Component.onCompleted: open()
        onDismissed: shell.bindsOpen = false
    } }
    // quick notes: the panel lazy-loads and unloads once closed and
    // flushed; reminders are the resident NoteReminders service, started
    // here so a deadline survives the panel (and the shell) -- its timer
    // runs only while one is pending and the feature is on
    readonly property bool noteRemindersOn: NoteReminders.on
    property bool noteOpen: false
    LazyLoader { id: noteL
        active: Theme.state.featNotes && shell.noteOpen
        Note {
            Component.onCompleted: open()
            onDismissed: shell.noteOpen = false
        }
    }
    function toggleNote() {
        if (!Theme.state.featNotes) return;
        if (shell.noteOpen && noteL.item) noteL.item.close();
        else shell.noteOpen = true;
    }
    Connections {
        target: Theme.state
        function onFeatNotesChanged() { if (!Theme.state.featNotes) shell.noteOpen = false; }
    }
    property bool clipOpen: false
    LazyLoader { id: clipL; active: shell.clipOpen; Clip {
        Component.onCompleted: open()
        onDismissed: shell.clipOpen = false
    } }
    Deck { id: deck }
    DropDeck {}
    property bool desktopsOpen: false
    LazyLoader { id: desktopsL; active: shell.desktopsOpen; Desktops {
        Component.onCompleted: open()
        onDismissed: shell.desktopsOpen = false
    } }
    property bool exposeOpen: false
    LazyLoader { id: exposeL; active: shell.exposeOpen; Expose {
        Component.onCompleted: open()
        onDismissed: shell.exposeOpen = false
    } }
    Switcher { id: switcher }
    Genie {}
    Shatter {}
    property bool liveTextOpen: false
    LazyLoader {
        active: Theme.state.featLiveText
        Shortcut { name: "livetext"; onPressed: shell.liveTextOpen = !shell.liveTextOpen }
    }
    LazyLoader {
        active: Theme.state.featLiveText && shell.liveTextOpen
        Inspect {
            onDismissed: shell.liveTextOpen = false
        }
    }
    Connections {
        target: Theme.state
        function onFeatLiveTextChanged() { if (!Theme.state.featLiveText) shell.liveTextOpen = false; }
    }
    // the greeter's clock follows this same 12/24 setting: the greeter runs as
    // the greeter user and cannot read this state, so the value is mirrored to
    // the synced copy install.sh --greeter made user-owned in /etc/greetd/faces
    // (greet.qml reads it per picked user). No copy there -- the greeter was
    // never installed or refreshed -- the write is skipped and nothing happens.
    Process {
        id: clockSyncWrite
        command: ["sh", "-c",
            "f=\"/etc/greetd/faces/$USER.clock24\"; [ -w \"$f\" ] && printf %s \"$1\" > \"$f\"",
            "galaga-clock-sync", Theme.state.clock24 ? "24" : "12"]
    }
    Connections {
        target: Theme.state
        function onClock24Changed() { if (!clockSyncWrite.running) clockSyncWrite.running = true; }
    }
    Timer { interval: 2000; running: true; onTriggered: if (!clockSyncWrite.running) clockSyncWrite.running = true }
    // the screenshot surface (crosshair, card, editor) only exists while a
    // capture cycle is running: it loads on the shortcut and unloads itself
    // once everything it opened has closed and no capture is in flight
    LazyLoader { id: shotL; Shot { onDismissed: shotL.active = false } }
    function openShot(mode) { shotL.active = true; shotL.item.open(mode); }
    function editShot() { shotL.active = true; shotL.item.editLast(); }
    SnapPop {}
    SnapZone {}
    Vpn { id: vpn }
    LazyLoader { active: !Theme.state.welcomed; Welcome {} } // the first-login card; the features page brings it back
    // polkit agent (settings -> features, off by default): loaded only
    // while its toggle is on. Turning it off -- by hand, or the gate
    // reverting it after a failed registration -- unloads the agent
    // first; polkit-gnome starts once that unload has settled, so the
    // two never race for the one registration slot
    LazyLoader { active: Theme.state.featPolkit; PolkitGate {} }
    Timer {
        id: gnomeBack
        interval: 700
        onTriggered: Quickshell.execDetached(["/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"])
    }
    Connections {
        target: Theme.state
        function onFeatPolkitChanged() {
            if (Theme.state.featPolkit) gnomeBack.stop();
            else gnomeBack.restart();
        }
    }
    readonly property bool autoGame: Game.on // starts services/Game: a fullscreen game turns on game mode and dnd
    readonly property bool autoPower: PowerAuto.on // starts services/PowerAuto: battery saver on battery, by itself (settings -> battery)
    readonly property bool autoBtAgent: BtAgent.on // starts services/BtAgent: the pairing agent bluez needs to complete any bond
    readonly property bool autoWarp: Warp.on // starts services/Warp: captive-portal handling for the Cloudflare WARP client
    // starts services/Sounds (its players preload) and keeps it quiet while a game is fullscreen
    Binding { target: Sounds; property: "gameQuiet"; value: Game.playing }
    // the wallpaper picker is heavy (a folder scan, a thumbnail grid) and used
    // rarely: it loads on first open and unloads once fully closed, like the
    // settings app and the colour meter. Sys.wallOpen falls back to false
    // while it is unloaded -- the Binding inside Walls only exists with it
    property bool wallsOpen: false
    LazyLoader { id: wallsL; active: shell.wallsOpen; Walls {
        Component.onCompleted: open()
        onDismissed: shell.wallsOpen = false
    } }

    readonly property bool taskPerformanceOpen: taskmgrL.item?.performanceOpen ?? false
    Binding { target: SysStats; property: "detailed"; value: shell.taskPerformanceOpen || deck.performanceOpen || deck.networkOpen || Array.from(screenSurfaces.instances).some(surface => surface.homeStatsWanted) }
    Binding { target: SysStats; property: "frequencyWanted"; value: shell.taskPerformanceOpen || deck.performanceOpen }
    Binding { target: SysStats; property: "processesWanted"; value: deck.performanceOpen }
    Binding { target: SysStats; property: "uptimeWanted"; value: shell.taskPerformanceOpen }
    Binding { target: Media; property: "positionWanted"; value: deck.positionWanted || Array.from(screenSurfaces.instances).some(surface => surface.homePositionWanted || surface.barMusicWanted) }
    Binding { target: Lyrics; property: "active"; value: deck.lyricsActive }
    Binding { target: Media; property: "lyricsWanted"; value: deck.lyricsActive }
    Binding { target: Dev; property: "watch"; value: Theme.state.featDev && Theme.state.bar.includes("git") && Quickshell.screens.some(screen => Theme.scr(screen.name, "bar")) }
    Binding { target: Dev; property: "active"; value: Array.from(screenSurfaces.instances).some(surface => surface.barObj.gitOpen) }
    Binding { target: SysStats; property: "barWanted"; value: !Theme.perfLite && Theme.state.bar.includes("sys") && Quickshell.screens.some(screen => Theme.scr(screen.name, "bar")) }
    Binding { target: SysStats; property: "diskWanted"; value: Theme.state.bar.includes("sys") && Quickshell.screens.some(screen => Theme.scr(screen.name, "bar")) }
    Binding { target: SysStats; property: "cat"; value: !Theme.perfLite && Theme.state.bar.includes("cat") && Quickshell.screens.some(screen => Theme.scr(screen.name, "bar")) }

    Variants {
        id: screenSurfaces
        model: Quickshell.screens
        Scope {
            id: s
            required property var modelData
            Back { screen: s.modelData }
            // bar and home can be taken off a screen (settings -> displays); the wallpaper stays. Here, not in the
            // window: visible from its own screen is a loop (the window is recreated, screen changes)
            readonly property bool homeStatsWanted: screenHome.statsWanted
            readonly property bool homePositionWanted: screenHome.positionWanted
            readonly property bool barMusicWanted: screenBar.musicWanted
            readonly property var barObj: screenBar
            Home { id: screenHome; screen: s.modelData; visible: Theme.scr(s.modelData.name, "home") }
            Hot {
                screen: s.modelData
                onTriggered: { if (!quick.open) quick.screen = s.modelData; quick.peek(); }
                // the strip on quick's own screen reports its hover; another
                // screen's strip must not clear it
                onHoveredChanged: if (hovered || quick.screen === s.modelData) quick.hot = hovered
            }
            Bar {
                id: screenBar
                screen: s.modelData
                visible: Theme.scr(s.modelData.name, "bar")
                onVisibleChanged: if (!visible) {
                    screenBar.powOpen = false;
                    screenBar.musOpen = false;
                    if (shell.trayBar === screenBar) shell.clearTray();
                }
                onTrayAppsClicked: anchor => { shell.barMenuHeld = true; shell.toggleTray(screenBar, anchor); }
                onMarkClicked: { shell.closeStatus(null, 0); shell.closeTray(); if (!launcher.shown) shell.barMenuHeld = true; launcher.toggle(); }
                onTrayClicked: { if (!quick.open) shell.barMenuHeld = true; shell.toggleQuick(s.modelData); }
                onSoundClicked: origin => { shell.barMenuHeld = true; shell.toggleStatus(soundMenu, screenBar, origin); }
                onBtClicked: origin => { shell.barMenuHeld = true; shell.toggleStatus(btMenu, screenBar, origin); }
                onWifiClicked: origin => { shell.barMenuHeld = true; shell.toggleStatus(wifiMenu, screenBar, origin); }
                onPowerCardClicked: anchor => { shell.barMenuHeld = true; shell.toggleBarPower(screenBar, anchor); }
                onStorageClicked: shell.openSettings("storage")
                onMusicClicked: anchor => { shell.closeStatus(null, 0); shell.closeTray(); quick.close(); shell.closeMusic(screenBar); screenBar.toggleMusic(anchor); }
                onPowerClicked: { shell.closeStatus(null, 0); shell.closeTray(); shell.barMenuHeld = true; shell.togglePower(); }
                onClockClicked: origin => {
                    shell.barMenuHeld = true;
                    shell.closeStatus(null, 0);
                    shell.closeTray();
                    quick.close();
                    if (!shell.calOpen) {
                        shell.calOpen = true;
                        calL.item.screen = screenBar.screen;
                        calL.item.triggerBar = screenBar;
                        calL.item.popoverOrigin = origin;
                    }
                    calL.item.toggle();
                }
            }
        }
    }

    // hypr like demonshot: its Rules (settings/Rules.qml, the same ~/.config/demonshot/rules.json) sets the monitor, input,
    // motion, night light and hypridle; on top Theme.apply -- its own border colors, rounding and kitty. We call it on theme change too
    Component.onCompleted: {
        hypr();
        if (Theme.state.paint) Theme.apps(); // rice start points the links at term/ -- the colour must be brought back
        BatteryHistory.sample(); // instantiate the sampler with the shell, not with the first chart look
        Sys.applyNight(true); // manual mode, or auto settled against the sun times on hand
        Rules.idle();
        autoTheme();
        // the hotspot has a password from the very first boot: rolled once,
        // here, and kept until the user changes it -- never re-rolled on use
        if (!Theme.state.hotspotPass) {
            const abc = "abcdefghjkmnpqrstuvwxyz23456789";
            let p = "";
            for (let i = 0; i < 12; i++) p += abc[Math.floor(Math.random() * abc.length)];
            Theme.state.hotspotPass = p;
        }
    }
    // theme auto (settings -> appearance / features): light between lightAt and darkAt (minutes after
    // midnight; lightAt past darkAt reads as an overnight span, equal -- no switch). It
    // applies through Theme.setLight -- the one door every light/dark change uses -- so
    // the schedule picks light/dark WITHIN the colour source STYLE picked (nothing, the
    // wallpaper's tones, or a palette and its pair). A manual flip (settings -> appearance, quick's
    // dark tile) sets themeMode back to 0, and that choice holds until auto is picked
    // again. The 30 s tick also catches up after suspend or a late login: the first
    // tick that sees the wrong side fixes it.
    function autoTheme() {
        if (Theme.state.themeMode !== 1) return;
        const d = new Date(), m = d.getHours() * 60 + d.getMinutes();
        const L = Theme.state.lightAt, D = Theme.state.darkAt;
        const want = L === D ? Theme.state.light : L < D ? (m >= L && m < D) : (m >= L || m < D);
        // through setLight, like every light/dark change: STYLE picks the colour source, this schedule
        // only picks light or dark within it (a palette without a pair keeps its own theme)
        if (want !== Theme.light) Theme.setLight(want);
    }
    Timer { interval: 30000; repeat: true; running: Theme.state.themeMode === 1; onTriggered: shell.autoTheme() }
    // what lives in the hypr config. It re-reads it itself: save any hypr file (the links are live -- both git pull and branch
    // switch), hyprctl reload -- and it returns the variables.lua defaults: demonshot borders, monitor, input, animations. We apply
    // ours again. hyprctl eval does not send configreloaded -- no loop. Night light and hypridle -- their own processes, reload does not touch them
    function hypr() {
        Rules.monitor();
        Rules.input();
        Rules.motion();
        Rules.layout(); // eval'd workspace rules die with a config reload; re-apply with the rest
        Theme.apply(true); // startup and config reload: force the blur repair too
    }
    // a burst of reloads (autosave, git checkout touching several files) coalesces into one re-apply --
    // each carries a renderer reload now, so uncoalesced they flicker every window per file
    Timer { id: hyprT; interval: 300; onTriggered: shell.hypr() }
    Connections {
        target: Hyprland
        function onRawEvent(e) { if (e.name === "configreloaded") hyprT.restart(); }
    }
    // a screen was plugged in -- its scale and refresh come from settings -> displays (Rules.store.outs)
    Connections {
        target: Quickshell
        function onScreensChanged() {
            Rules.monitor(true);
            // the panel's screen went away while it was open (lid close,
            // dock unplug): close it rather than leave it mapped nowhere.
            // By name -- the screens list is rebuilt, objects are not stable
            if (quick.open && quick.screen && !Quickshell.screens.some(s => s.name === quick.screen.name))
                quick.close();
        }
    }
    Connections {
        target: Theme
        function onLightChanged() { paint.restart(); }
        function onGreysChanged() { paint.restart(); }
    }
    // theme or colour changed (style, new wallpaper) -- windows, kitty, gtk and qt. After 300 ms: a new
    // wallpaper's tones do not arrive at once, and gtk should not be nudged twice
    Timer { id: paint; interval: 300; onTriggered: { Theme.apply(); Theme.apps(); } }
    // wallpaper tones (Theme.pick) -- here, not in Theme: the lock loads Theme too and ready-made tones from
    // galaga.json are enough for it. Empty -- the wallpaper copy did not load (greys yield 16 colours): the old
    // tones stay. New wallpaper -- from the first tone
    ColorQuantizer {
        source: Theme.url(Theme.wallSrc(Theme.wall))
        depth: 4
        rescaleSize: 64
        onColorsChanged: {
            if (!colors.length) return;
            const t = Theme.pick(colors);
            if (t.join() === Theme.state.tones.join()) return;
            Theme.state.tones = t;
            Theme.state.paintAt = 0;
        }
    }
    Connections {
        target: Theme.state
        function onRoundingChanged() { Theme.apply(); }
        function onThemeModeChanged() { shell.autoTheme(); }
        function onLightAtChanged() { shell.autoTheme(); }
        function onDarkAtChanged() { shell.autoTheme(); }
    }
    // ultra mode enables/disables blur and shadows on top of the settings -- repaint windows (refresh rate and motion are set by Rules.setMode itself).
    // Game -- the same plus animations
    Connections {
        target: Rules.store
        function onUltraChanged() { Theme.apply(); }
        function onGameChanged() { Rules.motion(); Theme.apply(); }
    }

    // tap Super -- launcher. Super+<key> swallows and decides when to open, hyprland/keybinds.lua (key polling):
    // the global only gives pressed, without released, so the release is handled on the hypr side
    Shortcut {
        name: "launcher"
        description: "launcher (tap Super)"
        onPressed: { shell.closeTray(); launcher.toggle(); }
    }
    // press-to-open alias for a user.lua bind (Super+Space is the deck, Super+grave the exposé):
    // bind it with hl.dsp.global("shell:launcherOpen") if a direct key is wanted
    Shortcut {
        name: "launcherOpen"
        description: "launcher on press, no tap logic"
        onPressed: { shell.closeTray(); launcher.toggle(); }
    }
    // Super+Space (altar in demonshot) -- deck, bottom dashboard: the launcher is already on tapping Super
    Shortcut { name: "altar"; description: "deck: bottom dashboard"; onPressed: deck.toggle() }
    Shortcut { name: "desktops"; description: "desktops overview"; onPressed: shell.desktopsOpen && desktopsL.item ? desktopsL.item.toggle() : (shell.desktopsOpen = true) }
    Shortcut { name: "expose"; description: "exposé: windows on this desktop"; onPressed: { if (Theme.state.featExpose) { if (shell.exposeOpen && exposeL.item) exposeL.item.toggle(); else shell.exposeOpen = true; } } }
    Shortcut { name: "switcher"; description: "window switcher"; onPressed: switcher.step(1) }
    Shortcut { name: "switcherback"; description: "window switcher, backwards"; onPressed: switcher.step(-1) }
    Shortcut { name: "quick"; description: "quick settings"; onPressed: { shell.toggleQuick(shell.focusedScreen()); } }
    Shortcut { name: "ward"; description: "quick settings"; onPressed: { shell.toggleQuick(shell.focusedScreen()); } } // Super+N in demonshot -- same toggles
    Shortcut { name: "settings"; description: "settings"; onPressed: shell.toggleSettings() }
    Shortcut { name: "binds"; description: "keybinds list"; onPressed: shell.bindsOpen && bindsL.item ? bindsL.item.toggle() : (shell.bindsOpen = true) }
    Shortcut { name: "taskmgr"; description: "task manager"; onPressed: shell.toggleTaskMgr() }
    Shortcut { name: "snapleft"; description: "snap window left"; onPressed: Snap.snapDir("left") }
    Shortcut { name: "snapright"; description: "snap window right"; onPressed: Snap.snapDir("right") }
    Shortcut { name: "snapup"; description: "snap window up"; onPressed: Snap.snapDir("up") }
    Shortcut { name: "snapdown"; description: "snap window down"; onPressed: Snap.snapDir("down") }
    Shortcut { name: "snaplayouts"; description: "snap layouts"; onPressed: Snap.toggleLayouts() }
    Shortcut { name: "power"; description: "power menu"; onPressed: shell.togglePower() }
    Shortcut { name: "shot"; description: "screenshot"; onPressed: shell.openShot() }
    // the same panel, opened straight in another mode; bindable in user.lua
    Shortcut { name: "shotScreen"; description: "screenshot: whole screen"; onPressed: shell.openShot(2) }
    Shortcut { name: "shotWindow"; description: "screenshot: a window"; onPressed: shell.openShot(1) }
    Shortcut { name: "shotRecord"; description: "capture panel: record mode"; onPressed: shell.openShot(3) }
    Shortcut { name: "editshot"; description: "edit the last screenshot"; onPressed: shell.editShot() }
    Shortcut { name: "pact"; description: "vpn: clash verge"; onPressed: vpn.toggle() }
    Shortcut { name: "clip"; description: "clipboard"; onPressed: shell.clipOpen && clipL.item ? clipL.item.toggle() : (shell.clipOpen = true) }
    Shortcut { name: "charms"; description: "emoji, kaomoji, symbols"; onPressed: shell.toggleCharms() }
    Shortcut { name: "wall"; description: "wallpapers"; onPressed: shell.wallsOpen && wallsL.item ? wallsL.item.toggle() : (shell.wallsOpen = true) }
    Shortcut { name: "keyboardLocks"; description: "refresh Caps Lock and Num Lock"; onReleased: Sys.refreshKeyboard() }
    Shortcut { name: "note"; description: "quick notes"; onPressed: shell.toggleNote() }
    Shortcut { name: "mirror"; description: "webcam mirror"; onPressed: shell.toggleMirror() }
    Shortcut { name: "game"; description: "game mode"; onPressed: Rules.store.game = !Rules.store.game }

    component Shortcut: GlobalShortcut { appid: "shell" }
}
