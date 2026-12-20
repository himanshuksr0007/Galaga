import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.components
import "shatter.js" as ShatterJS

// Circle Shatter: the close effect. A visible window that is about to close
// is snapshot with grim, the real close is dispatched under the ghost, and
// the snapshot disperses as a deterministic grid of circular, image-bearing
// particles -- each circle samples its own region of the captured window,
// flies outward from the window centre on the reference motion profile
// (easeOut quintic, travel = eased * (200 + force * 1000) physical px,
// deterministic hash direction/noise, opacity = 1 - progress), and fades.
//
// One renderer, banded draws: a ShaderEffect per horizontal band, each
// GridMesh (2*cols) x (2*bandRows) -- two subdivisions per particle,
// vertex columns 2c/2c+1 belonging to particle c alone, connector quads
// between particles discarding in the fragment stage on their fractional
// cell coordinate (shaders/shatter.vert explains). Bands exist because
// Qt's GridMesh indexes geometry with quint16 (65536 vertices max;
// shatter.js bandPlan keeps every band under it). Qt Quick ShaderEffect
// has no instanced draw and no custom vertex list, and a custom C++
// scene-graph item would need a compiled QML plugin rebuilt against
// every Qt/Quickshell update on the user's machine -- the banded mesh
// is the efficient path that deploys as config. Static particle data is
// a pure function of the cell index, derived in the vertex shader: no
// CPU particle loop or buffer upload on the close path. Per frame the
// CPU updates two uniforms (progress and its ease-out) from a monotonic
// elapsed clock. Particles permanently outside the effect bounds
// collapse at their own centre in the vertex stage (travel is
// monotonic, first exit is final, nothing jumps or reappears).
//
// Canonical lifecycle, mirroring genie/minimise.sh: scripts/close.sh is THE
// entry point for Galaga-initiated visible closes (title-bar disc, Super+Q,
// Alt+F4). It offers the window here before closing; "go" means the shell
// owns snapshot -> ghost -> close dispatch, with a fallback timer so the
// close lands even if grim hangs. Anything else and the script dispatches
// the plain close, exactly as before. Shell-internal visible closes (the
// bar's pinned-app quit) come through ShatterLink to the same handler.
// Already-minimised closes (deck row), background/tray quits, app self-quit,
// own-headerbar buttons and external kills never reach here: no usable
// pre-disappearance snapshot exists for them, so they close plainly, as
// they always did. An app that vetoes its close (unsaved dialog) stays
// open after the ghost -- inherent to capturing before the close; the
// window is never stranded, only the effect played early.
//
// Sound is not this module's business: services/Sounds watches the
// toplevel disappear and plays the close sound, unchanged, whichever route
// closed the window. Shatter adds no sound trigger of its own.
//
// Units, once: Hyprland/grim rects are global logical px; the grim capture
// is physical px (logical x monitor scale). Diameter policy and grid are
// physical px (shatter.js). Stage layout px are logical px relative to the
// screen origin over Theme.s. physical -> layout divides by
// (monitorScale * Theme.s), exactly once, in the shader uniform pxPerLayout.
Scope {
    id: root

    readonly property string run: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    property var ghosts: []
    property var stages: ({}) // screen name -> that screen's ghost Stage

    Component.onCompleted: {
        ShatterLink.handler = addr => root.closeByAddress(addr);
        Quickshell.execDetached(["sh", "-c", 'rm -f "$1"/galaga-shatter-*.ppm', "sh", run]);
    }

    // eligibility: visibly on screen immediately before closing. The window
    // exists, is not the shell's own, is not parked on special:minimized,
    // and sits on a workspace some monitor is actually showing (its active
    // workspace, or a shown special workspace).
    // "" when eligible, else why not -- every decline is logged with its
    // reason, so a plain close is never a silent mystery in rice.log.
    // Sources, freshest first: close.sh's request carries class/workspace
    // from a hyprctl read at close time; the toplevel's typed workspace is
    // live (updated on every movewindow -- deck/Deck.qml); lastIpcObject is
    // a snapshot from the last clients fetch, its workspace stale and its
    // class lagging for new windows (bar/Bar.qml falls back to
    // initialClass for the same reason), so it is the last resort only.
    // A missing class never declines: class exists here only to exclude
    // the shell's own windows, and an empty one proves nothing.
    function declineReason(t, r) {
        if (!Theme.state.featShatter) return "feature off";
        if (!t) return "no such toplevel";
        const o = t.lastIpcObject ?? {};
        const cls = r?.cls || o.class || r?.initialClass || o.initialClass || "";
        const live = t.workspace;
        const ws = live ? { id: live.id, name: live.name } : (r?.ws ?? o.workspace ?? null);
        const detail = ` [class=${cls || "-"} ws=${ws ? `${ws.id}/${ws.name}` : "-"}]`;
        if (cls === "org.quickshell") return "shell's own window" + detail;
        if (!ws) return "no workspace (live, request and ipc all missing)" + detail;
        if (ws.name === "special:minimized") return "already minimised" + detail;
        const shown = Hyprland.monitors.values.some(m => m.activeWorkspace?.id === ws.id
            || m.lastIpcObject?.specialWorkspace?.id === ws.id);
        return shown ? "" : `workspace ${ws.id} (${ws.name}) not shown on any monitor` + detail;
    }

    // shell-internal route: build the request from the live toplevel.
    // Geometry still comes from lastIpcObject (no live equivalent); if it
    // is missing the quit proceeds plainly, logged -- never a crash and
    // never a ghost at a guessed rect.
    function closeByAddress(addr) {
        const bare = String(addr).replace(/^0x/, "");
        const t = Hyprland.toplevels.values.find(t => t.address === bare);
        const why = root.declineReason(t, null);
        if (why) {
            console.info(`circle shatter: declined 0x${bare}: ${why}`);
            return false;
        }
        const o = t.lastIpcObject ?? {};
        if (!o.at || !o.size || !(o.size[0] > 0) || !(o.size[1] > 0)) {
            console.info(`circle shatter: declined 0x${bare}: no ipc geometry for shell-internal close`);
            return false;
        }
        const mon = Hyprland.monitors.values.find(m => m.id === o.monitor);
        return root.enqueue({
            address: "0x" + bare, at: o.at, size: o.size,
            monitor: mon ? mon.name : ""
        });
    }

    function enqueue(r) {
        if (root.ghosts.some(g => g.addr === r.address)) return true; // already shattering
        if (root.ghosts.length >= 8) { // burst cap: plain close past it
            console.info("circle shatter: declined, burst cap");
            return false;
        }
        const bare = String(r.address).replace(/^0x/, "");
        const t = Hyprland.toplevels.values.find(t => t.address === bare);
        const why = root.declineReason(t, r);
        if (why) {
            console.info(`circle shatter: declined ${r.address}: ${why}`);
            return false;
        }
        const scr = Quickshell.screens.find(s => s.name === r.monitor)
            ?? Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)
            ?? Quickshell.screens[0];
        const stage = scr ? root.stages[scr.name] : null;
        if (!stage) {
            console.info(`circle shatter: declined ${r.address}: no ghost stage for ${r.monitor}`);
            return false;
        }
        const monScale = Hyprland.monitorFor(scr)?.scale ?? 1;
        const capW = Math.max(1, Math.round(r.size[0] * monScale));
        const capH = Math.max(1, Math.round(r.size[1] * monScale));
        const plan = ShatterJS.plan(Math.round(scr.width * monScale),
                                    Math.round(scr.height * monScale), capW, capH);
        const band = ShatterJS.bandPlan(plan.cols, plan.rows);
        const s = Theme.s;
        const now = Date.now();
        console.info(`circle shatter: ${plan.cols}x${plan.rows}=${plan.count} particles, `
            + `pitch ${plan.pitch}px drawn ${plan.drawn}px, capture ${capW}x${capH}, `
            + `${band.bands} banded GridMesh draws (${band.rowsPerBand} rows/band)`);
        const g = ghostC.createObject(stage, {
            addr: r.address,
            scrName: scr.name,
            file: `${root.run}/galaga-shatter-${now}-${bare}.ppm`,
            raw: `${r.at[0]},${r.at[1]} ${r.size[0]}x${r.size[1]}`,
            gx: (r.at[0] - scr.x) / s,
            gy: (r.at[1] - scr.y) / s,
            gw: r.size[0] / s,
            gh: r.size[1] / s,
            stageW: scr.width / s,
            stageH: scr.height / s,
            capW: capW, capH: capH,
            pitch: plan.pitch, drawn: plan.drawn, cols: plan.cols, rows: plan.rows,
            bands: band.bands, rowsPerBand: band.rowsPerBand,
            pxPerLayout: monScale * s
        });
        if (!g) {
            console.info(`circle shatter: declined ${r.address}: ghost creation failed`);
            return false;
        }
        root.ghosts = root.ghosts.concat(g);
        return true;
    }

    IpcHandler {
        target: "shatter"
        // scripts/close.sh. "go" = the shell owns this close now (snapshot,
        // ghost, close dispatch, fallback included); anything else and the
        // script dispatches the plain close, exactly as the rice always did.
        function close(req: string): string {
            if (!Theme.state.featShatter) {
                console.info("circle shatter: declined, feature off");
                return "plain";
            }
            let r;
            try { r = JSON.parse(req); } catch (e) {
                console.info("circle shatter: declined, unparsable request");
                return "plain";
            }
            if (!r || !r.address || !r.at || !r.size || !(r.size[0] > 0) || !(r.size[1] > 0)) {
                console.info("circle shatter: declined, malformed request");
                return "plain";
            }
            return root.enqueue(r) ? "go" : "plain";
        }
    }

    // one ghost overlay per screen, click-through, as the genie's
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            visible: root.ghosts.some(g => g.scrName === modelData.name)
            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            mask: Region { }
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "galaga-shatter"

            Stage {
                id: stage
                Component.onCompleted: {
                    const n = Object.assign({}, root.stages);
                    n[win.modelData.name] = stage;
                    root.stages = n;
                }
                Component.onDestruction: {
                    if (root.stages[win.modelData.name] !== stage) return;
                    const n = Object.assign({}, root.stages);
                    delete n[win.modelData.name];
                    root.stages = n;
                }
            }
        }
    }

    Component {
        id: ghostC

        Item {
            id: ghost
            anchors.fill: parent
            visible: shown
            opacity: 1

            property string addr: ""
            property string scrName: ""
            property string file: ""
            property string raw: ""
            property real gx: 0
            property real gy: 0
            property real gw: 0
            property real gh: 0
            property real stageW: 0
            property real stageH: 0
            property int capW: 0
            property int capH: 0
            property real pitch: 7
            property real drawn: 3.5
            property int cols: 1
            property int rows: 1
            property int bands: 1
            property int rowsPerBand: 1
            property real pxPerLayout: 1
            property bool fxFailed: false // any band's shader failed (logged where set)
            property real progress: 0
            readonly property real eased: ShatterJS.easeOut(progress)
            property bool finishing: false // final frame shown, cleanup next frame
            property int frameCount: 0
            property real frameMsTotal: 0
            property real frameMsMax: 0
            property bool ready: false
            property bool dispatched: false
            property bool gone: false
            property bool started: false

            // effect bounds: the window rect grown by the furthest a particle
            // can travel (base + force, noise included), clipped to the stage.
            // Particles past it collapse in the vertex stage.
            readonly property real reach: 1900 / pxPerLayout // max travel 1200px x max |dir + noise*0.4| ~1.57, rounded up
            readonly property real bx: Math.max(0, gx - reach)
            readonly property real by: Math.max(0, gy - reach)
            readonly property real bw: Math.min(stageW, gx + gw + reach) - bx
            readonly property real bh: Math.min(stageH, gy + gh + reach) - by
            readonly property bool shown: ready && (snap.status === Image.Ready || fxFailed)

            Image {
                id: snap
                opacity: 0
                width: ghost.gw
                height: ghost.gh
                cache: false
                asynchronous: true // decode off the GUI thread; shown waits for Ready
                source: ghost.ready ? "file://" + ghost.file : ""
                onStatusChanged: {
                    if (status !== Image.Error || !ghost.ready) return;
                    console.info(`circle shatter: snapshot image failed to load (${ghost.file}), plain close`);
                    ghost.doClose(); // snapshot unreadable: plain close, no ghost
                    ghost.finish();
                }
            }

            // one batched mesh draw per band (see header: quint16 indices)
            Repeater {
                model: ghost.bands

                ShaderEffect {
                    required property int index
                    // real, not int: this property is also the shader's
                    // float bandRows uniform (ShaderEffect maps by name)
                    readonly property real bandRows: Math.min(ghost.rowsPerBand,
                        ghost.rows - index * ghost.rowsPerBand)
                    x: ghost.bx
                    y: ghost.by
                    width: ghost.bw
                    height: ghost.bh
                    clip: true
                    visible: !ghost.fxFailed
                    mesh: GridMesh { resolution: Qt.size(2 * ghost.cols, 2 * bandRows) }
                    readonly property var src: snap
                    readonly property rect winRect: Qt.rect(ghost.gx, ghost.gy, ghost.gw, ghost.gh)
                    readonly property rect bounds: Qt.rect(ghost.bx, ghost.by, ghost.bw, ghost.bh)
                    readonly property point capturePx: Qt.point(ghost.capW, ghost.capH)
                    readonly property real pitchPx: ghost.pitch
                    readonly property real drawnPx: ghost.drawn
                    readonly property real cols: ghost.cols
                    readonly property real rows: ghost.rows
                    readonly property real progress: ghost.progress
                    readonly property real eased: ghost.eased
                    readonly property real pxPerLayout: ghost.pxPerLayout
                    readonly property real row0: index * ghost.rowsPerBand
                    vertexShader: Qt.resolvedUrl("shaders/shatter.vert.qsb")
                    fragmentShader: Qt.resolvedUrl("shaders/shatter.frag.qsb")
                    onStatusChanged: {
                        if (status !== ShaderEffect.Error || ghost.fxFailed) return;
                        console.info(`circle shatter: shader failed (band ${index}): ${log}`);
                        ghost.fxFailed = true;
                    }
                }
            }
            // shader failed on this stack: the plain snapshot fading where it
            // stands. The close still lands; only the shatter is lost.
            Image {
                visible: ghost.fxFailed
                x: ghost.gx
                y: ghost.gy
                width: ghost.gw
                height: ghost.gh
                cache: false
                source: ghost.ready ? "file://" + ghost.file : ""
                opacity: 1 - ghost.progress
            }

            Process {
                id: cap
                stdout: StdioCollector {
                    onStreamFinished: {
                        if (text.trim() === "ok") ghost.ready = true;
                        else {
                            console.info(`circle shatter: grim capture failed (${ghost.raw}), plain close`);
                            ghost.doClose(); ghost.finish();
                        }
                    }
                }
            }
            Component.onCompleted: cap.exec(["sh", "-c", 'grim -t ppm -g "$1" "$2" && echo ok', "sh", raw, file]);

            // ghost is up at progress 0 over the still-live window: one beat
            // to present, then the real close and the shatter together. The
            // close sound fires off the toplevel disappearing, as always.
            function begin() {
                if (started || !shown) return;
                started = true;
                console.info("circle shatter: ghost shown, closing and dispersing");
                closeDelay.start();
            }
            onShownChanged: begin()

            Timer {
                id: closeDelay
                interval: 30
                onTriggered: { ghost.doClose(); anim.running = true; }
            }
            // hung grim, lost process, snapshot that never loads: the close
            // lands anyway. Closing never depends on the effect.
            Timer {
                running: true
                interval: 950
                onTriggered: {
                    ghost.doClose();
                    if (!ghost.started) {
                        console.info("circle shatter: ghost never shown (capture/image), plain close");
                        ghost.finish();
                    }
                }
            }

            // Progress from FrameAnimation's monotonic elapsed clock,
            // never accumulated velocity: a missed frame lands further
            // along the same trajectories, it cannot change them. The
            // final progress is exactly 1 and cleanup waits one more
            // frame callback, so the final frame is presented before
            // the overlay and buffers go away. Frame times are logged
            // at finish -- the on-machine pacing evidence.
            FrameAnimation {
                id: anim
                running: false
                onTriggered: {
                    if (ghost.finishing) {
                        running = false;
                        ghost.finish();
                        return;
                    }
                    const ms = elapsedTime * 1000;
                    if (frameTime > 0 && ghost.frameCount > 0) {
                        ghost.frameMsTotal += frameTime * 1000;
                        ghost.frameMsMax = Math.max(ghost.frameMsMax, frameTime * 1000);
                    }
                    ghost.frameCount++;
                    ghost.progress = ShatterJS.progressAt(ms);
                    if (ghost.progress >= 1)
                        ghost.finishing = true;
                }
            }

            function doClose() {
                if (dispatched) return;
                dispatched = true;
                Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${addr}" })`);
            }
            function finish() {
                if (gone) return;
                gone = true;
                if (started && frameCount > 1)
                    console.info(`circle shatter: done, ${frameCount} frames, `
                        + `avg ${(frameMsTotal / Math.max(1, frameCount - 1)).toFixed(1)}ms `
                        + `max ${frameMsMax.toFixed(1)}ms frame time`);
                Quickshell.execDetached(["rm", "-f", file]);
                root.ghosts = root.ghosts.filter(g => g !== ghost);
                destroy(50);
            }
        }
    }
}
