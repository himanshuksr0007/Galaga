import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.components
import qs.services
import "selection.js" as Selection

// screenshot: the screen freezes (grim to a file, the frame under the overlay) and dims; region -- a white 1px frame with dots at the corners
// and Doto size, a magnifier at the cursor -- pixels as dots in a circle and the color. Modes -- chips in the pill at the bottom.
// Shot: the frame flashes white (recording -- red), the snapshot is already in the clipboard and the folder, a card in the corner; click -- edit (Editor)
Scope {
    id: root

    readonly property var modes: ["region", "window", "screen", "record", "text", "qr"]
    // text/qr ride along only while their switch is on (settings -> features); the first four never move
    readonly property var modeList: Theme.state.featShot ? modes : modes.slice(0, 4)
    readonly property var delays: [0, 3, 13]
    readonly property string run: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"

    property int mode: 0
    property int delay: 0
    property string frozen: ""
    property var scr: null
    // everything below is in layout pixels (Stage); logical = x Theme.s, frame = x k
    property var wins: []       // windows of the current ws: { x, y, w, h }
    property rect drag: Qt.rect(0, 0, 0, 0) // w = 0 -- nothing selected
    property real mx: 0
    property real my: 0
    readonly property var hover: wins.find(w => mx >= w.x && mx < w.x + w.w && my >= w.y && my < w.y + w.h) ?? null
    readonly property rect sel: mode === 2 ? Qt.rect(0, 0, stage.width, stage.height)
        : mode === 1 ? (hover ? Qt.rect(hover.x, hover.y, hover.w, hover.h) : Qt.rect(0, 0, 0, 0))
        : drag
    readonly property real k: frozenImg.sourceSize.width / Math.max(1, stage.width)

    // last shot: for the flash and the card
    property string shot: ""
    property string shotWhat: ""
    property string shotDims: ""
    // text/qr results: no image -- the decoded text, and which reader produced it
    property string shotText: ""
    property string shotKind: ""
    property bool shotCopied: true
    readonly property bool shotLink: shotText.startsWith("http://") || shotText.startsWith("https://")
    property rect shotRect
    property bool shotRec: false

    // the shell loads this surface lazily and unloads it once a whole cycle
    // is over -- aim hidden, the flash/card animation done, the editor shut,
    // and no capture process still in flight. checkDone defers the verdict
    // past the current handler, so a card tap that opens the editor in the
    // same breath is seen with the editor already busy
    signal dismissed
    property bool wasActive: false
    function checkDone() { Qt.callLater(root.doCheck); }
    function doCheck() {
        root.releaseFrame();
        if (wasActive && !aim.visible && !fired.visible && !fx.running && !editor.busy
            && !freeze.running && !take.running && !read.running && !last.running) {
            wasActive = false;
            dismissed();
        }
    }
    // the frozen frame is a picture of the whole desktop: once the aim is
    // gone and no crop is reading it, delete it instead of leaving it in
    // the runtime dir until the next shot
    function releaseFrame(done) {
        if (!frozen || aim.visible || freeze.running) return;
        if (!done && (take.running || read.running)) return;
        picker.unloadImage(frozenImg.source);
        const path = frozen;
        frozen = "";
        Quickshell.execDetached(["rm", "-f", "--", path]);
    }
    function notify(body) {
        Quickshell.execDetached(["notify-send", "-a", "Galaga", "Screenshot", body]);
    }

    // start: the mode the panel opens in (0 region, 1 window, 2 screen, 3 record)
    property int startMode: 0
    function open(start) {
        // a mode shortcut while aiming switches mode; plain shot again captures
        if (aim.shown) {
            if (start !== undefined && start !== null) { mode = Math.max(0, Math.min(start, modeList.length - 1)); drag = Qt.rect(0, 0, 0, 0); return; }
            return root.fire(true); // Print/Super+Shift+S again while aiming captures (the bind eats the key)
        }
        if (freeze.running) { startMode = Math.max(0, Math.min(start ?? 0, modeList.length - 1)); return; } // mode pick during the freeze
        if (take.running || read.running || last.running || editor.busy) return; // a capture is still finishing
        if (aim.visible) return; // fading out after Esc -- not a capture
        wasActive = true;
        startMode = Math.max(0, Math.min(start ?? 0, modeList.length - 1));
        if (mode >= modeList.length) mode = 0; // text/qr switched off since the last run
        const mon = Hyprland.focusedMonitor;
        scr = Quickshell.screens.find(s => s.name === mon?.name) ?? Quickshell.screens[0];
        Hyprland.refreshToplevels();
        root.releaseFrame();
        picker.unloadImage(frozenImg.source); // the canvas holds the frame in memory until we unload it
        // mktemp: unpredictable name, 0600 -- the frame is the whole desktop.
        // ponytail: ppm without compression -- grim 90 ms vs 450 for png
        freeze.exec(["sh", "-c", 'f=$(mktemp --suffix=.ppm "$2/galaga-frozen-XXXXXX") || exit 1; '
            + 'if grim -t ppm -o "$1" "$f"; then printf %s "$f"; else rm -f "$f"; exit 1; fi',
            "sh", scr.name, run]);
    }
    function close() { aim.shown = false; }
    // edit the newest shot on disk, any time -- not only from the card in its two seconds
    function editLast() {
        if (aim.visible || freeze.running || take.running || read.running || editor.busy) return;
        wasActive = true;
        last.exec(["sh", "-c", 'd="$(xdg-user-dir PICTURES)/shots"; ls -t "$d"/shot-*.png 2>/dev/null | head -1']);
    }

    // explicit: Enter or the shot key again -- the only way record with no
    // drag means the full screen. A stray click never captures everything
    function fire(explicit) {
        if (!aim.shown) return; // Esc already cancelled: a late release/press captures nothing
        if (freeze.running || take.running || read.running) return;
        if (frozenImg.status !== Image.Ready) return; // the frame is not decoded yet
        // clamp to the stage: a drag past the edge or a half-off-screen window must not hand
        // negative/zero geometry to the croppers (PIL would pad with invented black pixels)
        const picked = Selection.resolve(mode, !!explicit, sel, stage.width, stage.height);
        if (!picked) return; // stay aiming: no selection is not a full-screen shot
        const r = Qt.rect(picked.x, picked.y, picked.width, picked.height);
        const full = r.width === stage.width && r.height === stage.height;
        const s = Theme.s, w = Math.round(r.width * s), h = Math.round(r.height * s);
        const x = Math.round(scr.x + r.x * s), y = Math.round(scr.y + r.y * s);
        shotRect = r;
        shotRec = mode === 3;
        shotWhat = `${modes[mode]} · ${Qt.formatTime(new Date(), "hh:mm")}`;
        shotDims = `${w}×${h}`;
        // the overlay dims immediately, without animation: recording and timed snapshot run from the live screen
        aim.snap = true;
        aim.shown = false;
        if (shotRec) {
            if (!Sys.startRecording(delays[delay], full ? ["-w", scr.name] : ["-w", "region", "-region", `${w}x${h}+${x}+${y}`])) {
                shotRec = false; // already recording: no red flash for a start that never happened
                Qt.callLater(root.releaseFrame);
                root.checkDone();
                return;
            }
            Qt.callLater(root.releaseFrame);
            return fx.restart();
        }
        // without a timer we cut the frozen frame -- what you saw is what you shot; with a timer we capture the live screen
        // vips, unlike magick, fails on a frame border one pixel past the edge -- fractional scale, so we clamp
        const cx = Math.round(r.x * k), cy = Math.round(r.y * k);
        const cw = Math.min(Math.round(r.width * k), frozenImg.sourceSize.width - cx);
        const ch = Math.min(Math.round(r.height * k), frozenImg.sourceSize.height - cy);
        // crop chain: vips, then magick (already a dependency), then PIL if it happens to be
        // there -- each must leave a non-empty file or the next one tries. Paths and coords
        // travel as argv, never interpolated into the python
        const cropChain = 'crop() { ' // $1 frozen, $2 out, $3..$6 x y w h
            + 'timeout 10 vips crop "$1" "$2[compression=1]" "$3" "$4" "$5" "$6" 2>/dev/null && [ -s "$2" ] && return 0; rm -f "$2"; '
            + 'timeout 10 magick "$1" -crop "${5}x${6}+${3}+${4}" +repage "$2" 2>/dev/null && [ -s "$2" ] && return 0; rm -f "$2"; '
            + 'timeout 10 python3 -c \'import sys; from PIL import Image; x,y,w,h=map(int,sys.argv[3:7]); Image.open(sys.argv[1]).crop((x,y,x+w,y+h)).save(sys.argv[2])\' "$1" "$2" "$3" "$4" "$5" "$6" 2>/dev/null && [ -s "$2" ]; }; ';
        if (mode === 4 || mode === 5) {
            // read the frame instead of saving it: the same frozen crop, to a temp png, then
            // tesseract (text) or zbarimg (codes). The result lands on the clipboard and on the
            // card; the timer does not apply -- the frozen frame is already the moment you picked
            shot = "";
            shotText = "";
            shotKind = modes[mode];
            read.exec(["sh", "-c", cropChain + 'f=$(mktemp --suffix=.png "$2/galaga-shot-read-XXXXXX") || exit 3; '
                + 'if ! crop "$1" "$f" "$3" "$4" "$5" "$6"; then rm -f "$f"; exit 3; fi; '
                + '{ if [ "$7" = text ]; then tesseract "$f" stdout 2>/dev/null; else zbarimg --quiet "$f" 2>/dev/null | sed \'s/^[^:]*://\'; fi; } | head -c 2000; rm -f "$f"',
                "sh", frozen, run, String(cx), String(cy), String(cw), String(ch), modes[mode]]);
            return;
        }
        shotKind = "";
        shotCopied = true;
        // mktemp suffix: two shots in the same second get two files, and the
        // name is not guessable in advance. A wl-copy failure still reports
        // the saved file (saved<TAB>path) instead of failing the whole take
        take.exec(["sh", "-c", cropChain + 'd="$(xdg-user-dir PICTURES)/shots"; mkdir -p "$d" || exit 1; '
            + 'f=$(mktemp --suffix=.png "$d/shot-$(date +%F_%H-%M-%S)-XXXXXX") || exit 1; '
            + 'if [ "$1" = 0 ]; then crop "$2" "$f" "$3" "$4" "$5" "$6" || { rm -f "$f"; sleep 0.15; timeout 10 grim -g "$7" "$f" 2>/dev/null || rm -f "$f"; }; '
            + 'else sleep "$1"; timeout 10 grim -g "$7" "$f" || rm -f "$f"; fi; '
            + 'if [ -s "$f" ]; then if wl-copy -t image/png < "$f"; then printf "copied\t%s" "$f"; else printf "saved\t%s" "$f"; fi; else rm -f "$f"; exit 1; fi',
            "sh", String(delays[delay]), frozen, String(cx), String(cy), String(cw), String(ch), `${x},${y} ${w}x${h}`]);
    }

    Process {
        id: freeze
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim()) { root.notify("Could not capture this screen"); root.checkDone(); return; }
                root.frozen = text.trim(); // only now: the file is fully written
                root.mode = Math.max(0, Math.min(root.startMode, root.modeList.length - 1));
                root.drag = Qt.rect(0, 0, 0, 0);
                const s = Theme.s;
                root.wins = Hyprland.toplevels.values
                    .filter(t => t.workspace?.id === Hyprland.focusedMonitor?.activeWorkspace?.id && t.lastIpcObject?.size)
                    .sort((a, b) => (b.lastIpcObject.floating ?? false) - (a.lastIpcObject.floating ?? false)) // floating on top
                    .map(t => ({ x: (t.lastIpcObject.at[0] - root.scr.x) / s, y: (t.lastIpcObject.at[1] - root.scr.y) / s,
                                 w: t.lastIpcObject.size[0] / s, h: t.lastIpcObject.size[1] / s }));
                aim.snap = false;
                aim.shown = true;
                stage.forceActiveFocus();
            }
        }
    }
    Process {
        id: take
        stdout: StdioCollector {
            onStreamFinished: {
                const tab = text.indexOf("\t");
                if (tab < 0) { root.notify("Could not save the screenshot"); root.releaseFrame(true); root.checkDone(); return; }
                root.shotCopied = text.slice(0, tab) === "copied";
                root.shot = text.slice(tab + 1);
                root.releaseFrame(true);
                Sounds.play("shot");
                fx.restart();
            }
        }
    }
    Process {
        id: read
        property int code: 0
        property bool exited: false
        property bool streamed: false
        property string out: ""
        onStarted: { code = 0; exited = false; streamed = false; out = ""; }
        onExited: c => { code = c; exited = true; finish(); }
        function finish() {
            if (!exited || !streamed) return;
            if (code === 3) { root.notify("Could not capture this screen"); root.releaseFrame(true); root.checkDone(); return; }
            root.shotText = out.replace(/\s+$/, "");
            root.releaseFrame(true);
            if (root.shotText) {
                Quickshell.execDetached(["wl-copy", root.shotText]); // argv, not a shell line: the text is data
                Sounds.play("shot"); // read something -- a capture like any other; nothing read -- silent
            }
            fx.restart();
        }
        stdout: StdioCollector {
            onStreamFinished: { read.out = text; read.streamed = true; read.finish(); }
        }
    }

    // the newest file in the shots folder; empty when there is none -- and nothing opens, silent like a failed take
    Process {
        id: last
        stdout: StdioCollector {
            onStreamFinished: {
                const path = text.trim();
                if (!path) { root.checkDone(); return; }
                const mon = Hyprland.focusedMonitor;
                root.scr = Quickshell.screens.find(s => s.name === mon?.name) ?? Quickshell.screens[0];
                editor.open(path, root.scr);
            }
        }
    }

    Editor { id: editor; onDismissed: root.checkDone() }

    // ============ crosshair ============
    PanelWindow {
        id: aim

        // t: 0 -> 1 over Theme.t. The frame opens immediately (it already matches the screen), dims entirely; snap -- without animation
        property bool shown: false
        property bool snap: false
        property real t: shown ? 1 : 0
        Behavior on t { enabled: !aim.snap; NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }

        screen: root.scr
        visible: t > 0
        onVisibleChanged: root.checkDone()
        anchors { left: true; right: true; top: true; bottom: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "galaga-shot"

        Stage {
            id: stage
            opacity: aim.shown ? 1 : aim.t
            focus: true
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Escape) root.close();
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Print) root.fire(true);
                else if (e.key === Qt.Key_Space) root.mode = 1;
                else if (e.key === Qt.Key_Tab) root.mode = (root.mode + 1) % root.modeList.length;
                else if (e.key === Qt.Key_Backtab) root.mode = (root.mode + root.modeList.length - 1) % root.modeList.length;
                else if (Scan.hit(e, "t")) root.delay = (root.delay + 1) % 3;
                else return;
                e.accepted = true;
            }

            Image {
                id: frozenImg
                anchors.fill: parent
                source: root.frozen ? "file://" + root.frozen : "" // cache shared with the magnifier and eyedropper: the frame is decoded once, not three times
                onStatusChanged: if (status === Image.Error && aim.shown) { root.notify("Could not capture this screen"); root.close(); }
            }

            // everything outside the frame dims; while there is no frame -- dims slightly
            Item {
                anchors.fill: parent
                opacity: aim.t
                readonly property color c: Theme.fade(Theme.bg, root.sel.width ? 0.74 : 0.35)
                readonly property rect r: root.sel.width ? root.sel : Qt.rect(0, 0, 0, 0)
                Rectangle { width: parent.width; height: parent.r.y; color: parent.c }
                Rectangle { y: parent.r.y + parent.r.height; width: parent.width; height: parent.height - y; color: parent.c }
                Rectangle { y: parent.r.y; width: parent.r.x; height: parent.r.height; color: parent.c }
                Rectangle { x: parent.r.x + parent.r.width; y: parent.r.y; width: parent.width - x; height: parent.r.height; color: parent.c }
            }

            // crosshair -- dotted line across the whole screen
            Dots { y: Math.round(root.my) - 4; width: parent.width; height: 8; opacity: 0.5 * aim.t }
            Dots { x: Math.round(root.mx) - 4; width: 8; height: parent.height; opacity: 0.5 * aim.t }

            // frame: 1px White, thirds as dots, dots at the corners; mode and size on top
            Item {
                id: vf
                visible: root.sel.width > 0
                opacity: aim.t
                x: root.sel.x
                y: root.sel.y
                width: root.sel.width
                height: root.sel.height

                Rectangle { anchors.fill: parent; color: "transparent"; border { width: 1; color: Theme.fg } }
                Repeater {
                    model: 2
                    Item {
                        required property int index
                        anchors.fill: parent
                        Dots { x: parent.width * (index + 1) / 3 - 4; width: 8; height: parent.height; opacity: 0.3 }
                        Dots { y: parent.height * (index + 1) / 3 - 4; width: parent.width; height: 8; opacity: 0.3 }
                    }
                }
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        x: (index % 2 ? vf.width : 0) - 6
                        y: (index > 1 ? vf.height : 0) - 6
                        width: 12
                        height: 12
                        radius: 6
                        color: Theme.fg
                    }
                }

                // above the frame; at the top edge -- inside
                Item {
                    y: vf.y > 70 ? -height - 18 : 18
                    width: parent.width
                    height: dims.height
                    Row {
                        x: 2
                        anchors.bottom: parent.bottom
                        spacing: 10
                        // recording -- red dot: the only "live" thing on screen
                        Rectangle { visible: root.mode === 3; anchors.verticalCenter: parent.verticalCenter; width: 10; height: 10; radius: 5; color: Theme.red }
                        Lb { text: root.modes[root.mode]; color: Theme.fg }
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: 2
                        spacing: 14
                        Lb { anchors.bottom: parent.bottom; text: `${Math.round(root.sel.width * root.k)}×${Math.round(root.sel.height * root.k)} px` }
                        Num { id: dims; text: `${Math.round(root.sel.width * Theme.s)}×${Math.round(root.sel.height * Theme.s)}` }
                    }
                }
            }

            // magnifier: pixels under the cursor x12, each -- a dot (Dm with a one-pixel step), coordinates and color below
            Item {
                id: loupe
                readonly property int px: Math.floor(root.mx * root.k)
                readonly property int py: Math.floor(root.my * root.k)
                readonly property int zoom: 12
                opacity: aim.t
                x: root.mx + 24 + width > stage.width ? root.mx - 24 - width : root.mx + 24
                y: root.my + 24 + height > stage.height ? root.my - 24 - height : root.my + 24
                width: 180
                height: 240

                // pixel color: read from a 1x1 canvas hidden under the magnifier
                Canvas {
                    id: picker
                    property string hex: "#000000"
                    x: 90
                    y: 90
                    width: 1
                    height: 1
                    onImageLoaded: requestPaint()
                    onPaint: {
                        const g = getContext("2d"), src = frozenImg.source.toString();
                        if (!isImageLoaded(src)) return loadImage(src);
                        g.drawImage(src, loupe.px, loupe.py, 1, 1, 0, 0, 1, 1);
                        const d = g.getImageData(0, 0, 1, 1).data;
                        hex = "#" + [d[0], d[1], d[2]].map(v => v.toString(16).padStart(2, "0")).join("").toUpperCase();
                    }
                    Connections { target: loupe; function onPxChanged() { picker.requestPaint(); } function onPyChanged() { picker.requestPaint(); } }
                }

                Rectangle { x: 6; y: 6; width: 168; height: 168; radius: 84; color: Theme.bg }
                // 13 x 13 pixels; the dot grid matches the pixels: center -- middle of the 7th cell
                Item {
                    x: 12
                    y: 12
                    width: 13 * loupe.zoom
                    height: 13 * loupe.zoom
                    layer.enabled: true
                    layer.effect: Dm { step: loupe.zoom; circle: true }
                    Image {
                        source: frozenImg.source
                        smooth: false
                        width: frozenImg.sourceSize.width * loupe.zoom
                        height: frozenImg.sourceSize.height * loupe.zoom
                        x: (6 - loupe.px) * loupe.zoom
                        y: (6 - loupe.py) * loupe.zoom
                    }
                }
                Rectangle { x: 80; y: 80; width: 20; height: 20; radius: 10; color: "transparent"; border { width: 1.5; color: Theme.fg } }
                Ring { width: 180; height: 180; n: 48; dot: 3 }

                Pill {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                    height: 44
                    pad: 18
                    spacing: 12
                    Num { anchors.verticalCenter: parent.verticalCenter; text: `${Math.round(root.mx * Theme.s)} · ${Math.round(root.my * Theme.s)}`; font.pixelSize: 26 }
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 12; height: 12; radius: 6; color: picker.hex; border { width: 1; color: Theme.s3 } }
                    Lb { anchors.verticalCenter: parent.verticalCenter; text: picker.hex; px: 11 }
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.CrossCursor
                property point from
                onPositionChanged: e => {
                    root.mx = e.x;
                    root.my = e.y;
                    if (pressed && (root.mode === 0 || root.mode === 3 || root.mode === 4 || root.mode === 5))
                        root.drag = Qt.rect(Math.min(from.x, e.x), Math.min(from.y, e.y), Math.abs(e.x - from.x), Math.abs(e.y - from.y));
                }
                onPressed: e => {
                    if (root.mode === 1 || root.mode === 2) return root.fire(); // window or screen -- capture on click
                    from = Qt.point(e.x, e.y);
                    root.drag = Qt.rect(e.x, e.y, 0, 0);
                }
                // release after a real drag captures region/record at once; the size
                // guard matters -- a plain click would read as full-screen in fire()
                onReleased: if ((root.mode === 0 || root.mode === 3) && root.drag.width > 8 && root.drag.height > 8) root.fire()
            }

            // modes and timer -- chips in the pill, keys below it; they slide in from the bottom
            Column {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 44 - 24 * (1 - aim.t) }
                opacity: aim.t
                spacing: 12
                Pill {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 6
                    Repeater {
                        model: root.modeList
                        Chip {
                            required property string modelData
                            required property int index
                            text: modelData
                            on: index === root.mode
                            onClicked: root.mode = index
                        }
                    }
                    Item { width: 18; height: 36; Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: Theme.mute } }
                    Chip {
                        text: root.delay ? `${root.delays[root.delay]}s` : "timer"
                        on: root.delay > 0
                        onClicked: root.delay = (root.delay + 1) % 3
                    }
                }
                Pill {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 36
                    pad: 22
                    spacing: 28
                    Repeater {
                        model: ["drag select", "space window", "tab mode", "t timer", "↵ capture", "esc cancel"]
                        Lb { required property string modelData; text: modelData; px: 10 }
                    }
                }
            }
        }
    }

    // ============ shot: the frame flashes, the snapshot slides in as a card in the bottom-right corner ============
    PanelWindow {
        id: fired
        screen: root.scr
        visible: false
        onVisibleChanged: root.checkDone()
        anchors { left: true; right: true; top: true; bottom: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: root.shotRec ? null : card } // clicks pass through outside the card
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "galaga-shot"

        Stage {
            id: fstage

            // flash: the captured region glows white and fades. Recording -- a red frame outside, without fill or glow:
            // the recorder starts while it fades and must not end up in the frame. ponytail: for full-screen recording the frame is off-screen -- not visible
            Rectangle {
                id: flash
                readonly property real o: root.shotRec ? 4 : 0
                x: root.shotRect.x - o
                y: root.shotRect.y - o
                width: root.shotRect.width + o * 2
                height: root.shotRect.height + o * 2
                color: root.shotRec ? "transparent" : Theme.fade(Theme.fg, 0.12)
                border { width: 2; color: root.shotRec ? Theme.red : Theme.fg }
                layer.enabled: fired.visible && !root.shotRec
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Theme.glow
                    shadowBlur: 0.7
                    blurMax: 20
                    shadowHorizontalOffset: 0
                    shadowVerticalOffset: 0
                }
            }

            // card: Surface, 40 rounding, snapshot with 24 rounding -- concentric
            Rectangle {
                id: card
                property real t: 0
                visible: !root.shotRec
                x: fstage.width - 28 - width + 48 * (1 - t)
                y: fstage.height - 28 - height
                opacity: t
                width: 360
                height: col.height + 32
                radius: Theme.corner(40)
                color: Theme.s1
                border { width: 1; color: Theme.s2 }

                Column {
                    id: col
                    x: 16
                    y: 16
                    width: parent.width - 32
                    spacing: 16
                    Item {
                        visible: !!root.shot
                        width: parent.width
                        height: 184
                        layer.enabled: true
                        layer.effect: MultiEffect { maskEnabled: true; maskSource: thumbMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                        Rectangle { anchors.fill: parent; color: Theme.s2 }
                        Image {
                            anchors.fill: parent
                            source: root.shot ? "file://" + root.shot : ""
                            sourceSize: Qt.size(328, 184)
                            fillMode: Image.PreserveAspectCrop
                            cache: false // after editing the same path -- reload
                        }
                    }
                    Item {
                        width: parent.width
                        height: cdims.height
                        Num { id: cdims; x: 8; text: root.shotDims; font.pixelSize: 30 }
                        Lb { anchors { right: parent.right; rightMargin: 8; bottom: parent.bottom } text: root.shotWhat; px: 11 }
                    }
                    Text {
                        visible: !root.shot && !!root.shotKind
                        x: 8
                        width: parent.width - 16
                        text: root.shotText || "nothing read -- try a tighter frame"
                        wrapMode: Text.Wrap
                        maximumLineCount: 4
                        elide: Text.ElideRight
                        font { family: Theme.ui; pixelSize: 13 }
                        color: Theme.fg
                    }
                    Lb {
                        x: 8
                        px: 10
                        color: Theme.mute
                        text: root.shot ? (root.shotCopied ? "copied · click to edit" : "saved · click to edit")
                            : root.shotKind === "qr" && root.shotLink ? "copied · click to open"
                            : root.shotText ? "copied to clipboard" : "nothing was copied"
                    }
                }
                Rectangle { id: thumbMask; width: 328; height: 184; radius: Theme.corner(24); visible: false; layer.enabled: true }

                TapHandler {
                    onTapped: {
                        fx.stop();
                        fired.visible = false;
                        if (root.shot) editor.open(root.shot, root.scr);
                        else if (root.shotKind === "qr" && root.shotLink) Quickshell.execDetached(["xdg-open", root.shotText]); // a scanned link opens
                        else if (root.shotText) Quickshell.execDetached(["wl-copy", root.shotText]);
                    }
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
        }

        // the flash fades over 0.9 s, the card slides in from the right, hangs for a couple of seconds and leaves the same way
        SequentialAnimation {
            id: fx
            onStopped: root.checkDone()
            PropertyAction { target: fired; property: "visible"; value: true }
            ParallelAnimation {
                NumberAnimation { target: flash; property: "opacity"; from: 1; to: 0; duration: 900; easing.type: Easing.OutQuad }
                NumberAnimation { target: card; property: "t"; from: 0; to: 1; duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide }
            }
            PauseAnimation { duration: 2200 }
            NumberAnimation { target: card; property: "t"; to: 0; duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide }
            PropertyAction { target: fired; property: "visible"; value: false }
        }
    }

    // dotted line: a row or column of dots with step 8 -- a line of thickness 8 gives exactly one row
    component Dots: Image {
        fillMode: Image.Tile
        horizontalAlignment: Image.AlignLeft
        verticalAlignment: Image.AlignTop
        source: "data:image/svg+xml," + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><circle cx="4" cy="4" r="1.2" fill="#${Theme.hex(Theme.fg)}"/></svg>`)
    }
}
