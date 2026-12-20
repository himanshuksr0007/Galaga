import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.components

// genie: the minimise warp, down past the bottom edge of the window's screen.
// Hyprland's animations cannot vertex-warp a real window, so the shell does it
// with the window's own pixels. scripts/minimise.sh -- the one entry point
// every park path runs (white title-bar button, Super+Alt+M, show-desktop) --
// hands the window here BEFORE parking it. We snapshot its rect with grim
// (the shot module's capture: a frozen file; a live ScreencopyView of a
// toplevel that is about to unmap cannot promise to hold its last frame),
// show the snapshot as a ghost over the still-live window, park the real
// window, and warp the ghost downwards, neck bent toward the deck minimised
// section's centre x, until it disappears beyond the screen's bottom edge.
//
// The deformation is the Windows Genie from the reference the user supplied
// (genie/shaders/genie.vert + genie.frag): a dense vertex strip bends each
// row toward the target on MorphAt(v, tt) --
//   m = clamp(tt * (1 + spread) - (1 - v) * spread), smoothstepped,
// spread = MinimizeSpread = 0.65 -- rows nearest the section morph first,
// the far edge last; each row's width contracts to the neck
// (clamp(window width * 0.03, 12, 60)) and its centre bends to the target;
// the fragment stage inverse-maps across the row so the snapshot stays one
// continuous texture, no slice seams. Fade over the last fifth (tt > 0.8).
// Timing: the reference base is 360 ms; closing runs base + 250 ms (the
// on-machine verdict was that 360 closed too fast) and opening runs the
// exact same 610 ms -- the reverse warp at the same speed, not faster.
// Restore is the same morph run backwards. The old
// slice/Repeater lamp (q()/edgeY(), spread 0.45) is gone.
//
// The target's X is NOT computed here. Each screen's deck publishes its
// actual minimised-section geometry (live item, resting slot, global logical
// px) through GenieLink.minRects; the neck bends toward that section's
// centre x, so reordering sections moves the bend, no restart, deck open or
// closed. The target's Y is deliberately NOT the section: the deck can sit
// above the screen, and aiming at its Y stopped the warp mid-screen. The
// visual destination is always DOWN, beyond the bottom edge of the window's
// own screen (derived from that screen's geometry, never a hardcoded
// coordinate), so the deformation completes off-screen. The window's actual
// destination -- special:minimized -- is separate and unchanged. No
// published rect: the neck bends to the window's own centre x and still
// exits the bottom; nothing is guessed from deck layout.
// Safety: the shell owns the park only after answering "go"; inside, a
// fallback timer parks the window even if grim hangs or fails, so a minimise
// can never be lost to the effect. Off: settings -> features -> genie · minimise
// (the IPC then answers "plain" and minimise.sh parks directly, as before).
// Restore (FEATURES -> genie · restore): the reverse warp over the LIVE
// toplevel surface. ScreencopyView with live: true captures the parked
// window through hyprland-toplevel-export-v1 -- a compositor-provided live
// texture of the actual application surface, continuously refreshed, not a
// screenshot and not periodic re-capture by us. The park-time snapshot
// (galaga-genie-keep-*.ppm, at most 12, swept as before) remains only as a
// logged fallback for when live capture yields no content (protocol missing,
// window closed mid-restore, capture refused): the warp then runs over the
// snapshot and rice.log says so -- never silently. The real window stays
// PARKED -- unmapped, invisible -- for the whole opening warp: the ghost
// rises from the bottom off-screen origin and un-deforms into the window's
// geometry, and only when it finishes is the real window moved back
// (silent move onto the focused workspace + focus, no workspace
// transition -- see reveal()). The user never sees the window
// first and the animation after; and because the reveal is a workspace move,
// no failure can leave a window stuck invisible -- a dead ghost, a shell
// restart, a close mid-restore all leave it parked or closed, never alpha-0.
// The deck offers restores through GenieLink; no snapshot (feature off at park
// time, evicted, swept) -- the plain instant restore, exactly as before.
// Restore bends from the section's CURRENT live centre x (it may have been
// reordered since the park), rising from the same bottom origin it sank to.
//
// Coordinate spaces, once: Hyprland/grim rects and GenieLink rects are global
// logical px. A ghost lives in its screen's Stage, whose layout px are
// logical px relative to that screen's origin, divided by Theme.s. Every
// conversion below is that one step, in either direction.
Scope {
    id: root

    readonly property string run: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    property var ghosts: []
    property var stages: ({}) // screen name -> that screen's ghost Stage
    property double lastAt: 0 // last enqueue (ms): parks close together form a burst
    property int burst: 0
    // the reference base duration; closing adds 250 ms on top of it (see header)
    readonly property int morphMs: 360
    readonly property int closingMs: morphMs + 250

    // the warp target for a screen, in stage layout px. X: the minimised
    // section's centre, from the deck's published live rect (fallbackCx --
    // the window's own centre -- when nothing is published). Y: always past
    // the bottom edge of THIS screen: stage layout px are logical px relative
    // to the screen origin over Theme.s, so the bottom edge is
    // scr.height / Theme.s whatever the screen's global origin or scale, and
    // the reference's 40 px pad puts the neck's end fully off-screen. Deck
    // position never enters Y.
    function target(scr, fallbackCx) {
        const r = scr ? GenieLink.minRect(scr.name) : null;
        const s = Theme.s;
        return {
            x: r ? (r.x + r.w / 2 - scr.x) / s : fallbackCx,
            y: scr.height / s + 40
        };
    }

    function enqueue(r) {
        // a warp for this window is already running: its park is owned, and a
        // second ghost of the same pixels would only double the show
        if (root.ghosts.some(g => g.addr === r.address)) return true;
        const scr = Quickshell.screens.find(s => s.name === r.monitor)
            ?? Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)
            ?? Quickshell.screens[0];
        const stage = scr ? root.stages[scr.name] : null;
        if (!stage) return false; // no ghost stage on that screen: plain park
        const now = Date.now();
        root.burst = now - root.lastAt < 300 ? Math.min(root.burst + 1, 6) : 0;
        root.lastAt = now;
        const s = Theme.s;
        const t = root.target(scr, (r.at[0] + r.size[0] / 2 - scr.x) / s);
        const g = ghostC.createObject(stage, {
            addr: r.address,
            scrName: scr.name,
            file: `${root.run}/galaga-genie-${now}-${r.address.slice(2)}.ppm`,
            raw: `${r.at[0]},${r.at[1]} ${r.size[0]}x${r.size[1]}`, // global logical px -- grim's own space
            gx: (r.at[0] - scr.x) / s,
            gy: (r.at[1] - scr.y) / s,
            gw: r.size[0] / s,
            gh: r.size[1] / s,
            stagger: root.burst * 40,
            tx: t.x,
            ty: t.y
        });
        if (!g) return false; // no ghost, no ownership: the script parks directly
        root.ghosts = root.ghosts.concat(g);
        return true;
    }

    IpcHandler {
        target: "genie"
        // scripts/minimise.sh. "go" = the shell owns this park now (snapshot,
        // ghost, park dispatch, fallback included); anything else and the
        // script parks the window directly, exactly as the rice always did.
        function minimise(req: string): string {
            if (!Theme.state.genie) return "plain";
            let r;
            try { r = JSON.parse(req); } catch (e) { return "plain"; }
            if (!r || !r.address || !r.at || !r.size || !(r.size[0] > 0) || !(r.size[1] > 0)) return "plain";
            return root.enqueue(r) ? "go" : "plain";
        }
    }

    // ---- restore: snapshots kept per parked window, and the reverse warp ----
    property var kept: ({}) // address -> { file, gx, gy, gw, gh, tx, ty, scr } (layout px + screen name)
    property var keepOrder: [] // park order, for eviction past the cap

    Component.onCompleted: {
        GenieLink.handler = (addr, ws) => root.restore(addr, ws);
        GenieLink.drop = addr => root.dropKept(addr);
        // snapshots from a previous shell run are orphans -- their windows have new addresses
        Quickshell.execDetached(["sh", "-c", 'rm -f "$1"/galaga-genie-keep-*.ppm', "sh", run]);
    }

    function keep(addr, file, gx, gy, gw, gh, tx, ty, scrName) {
        dropKept(addr); // an older snapshot of the same window, if any
        const kf = `${run}/galaga-genie-keep-${addr.slice(2)}.ppm`;
        Quickshell.execDetached(["mv", "-f", file, kf]);
        const k = Object.assign({}, kept);
        k[addr] = { file: kf, gx: gx, gy: gy, gw: gw, gh: gh, tx: tx, ty: ty, scr: scrName };
        kept = k;
        keepOrder = keepOrder.concat(addr);
        while (keepOrder.length > 12) dropKept(keepOrder[0]); // the cap: oldest first
    }
    function dropKept(addr) {
        if (!kept[addr] && kept["0x" + addr]) addr = "0x" + addr; // callers hold either address form
        if (kept[addr]) Quickshell.execDetached(["rm", "-f", kept[addr].file]);
        const k = Object.assign({}, kept);
        delete k[addr];
        kept = k;
        keepOrder = keepOrder.filter(a => a !== addr);
    }
    function unkeep(addr) { // registry only -- the file changes owner (a restore ghost)
        const k = Object.assign({}, kept);
        delete k[addr];
        kept = k;
        keepOrder = keepOrder.filter(a => a !== addr);
    }
    // a window that left special:minimized any other way (closed, moved by hand)
    // takes its snapshot with it; checked on a slow beat, and the deck's close
    // calls GenieLink.drop directly
    Timer {
        interval: 15000
        repeat: true
        running: Object.keys(root.kept).length > 0
        onTriggered: {
            for (const addr of Object.keys(root.kept)) {
                const t = Hyprland.toplevels.values.find(t => t.address === addr.replace(/^0x/, ""));
                if (!t || t.workspace?.name !== "special:minimized") root.dropKept(addr);
            }
        }
    }

    function restore(addr, wsId) {
        // the deck hands over Quickshell's bare address; the registry is keyed by
        // the IPC form (0x...) the park arrived in -- resolve the key first, or the
        // lookup misses and every restore silently declines to the plain move
        const key = kept[addr] ? addr : "0x" + addr;
        // a restore warp for this window is already running: claim it, or the
        // deck's plain move would reveal the window mid-animation
        if (root.ghosts.some(g => g.addr === key && g.back)) return true;
        const k = kept[key];
        if (!k) return false;
        unkeep(key);
        // the real window is NOT moved yet. It stays parked and unmapped while
        // the ghost rises from the bottom origin; the ghost's finish() performs
        // the move (silent onto the clicked workspace, then focused). Every exit
        // from the ghost -- finished, snapshot error, fallback timer -- goes
        // through finish(), so the reveal cannot be lost.
        return root.spawnBack(k, key, wsId);
    }
    function spawnBack(k, addr, wsId) {
        // the window lands on the workspace that was focused at the click, on
        // that workspace's monitor; else the screen it parked from
        let scr = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)
            ?? Quickshell.screens.find(s => s.name === k.scr) ?? Quickshell.screens[0];
        const stage = scr ? root.stages[scr.name] : null;
        if (!stage) { // no ghost possible: reveal plainly, right now
            Hyprland.dispatch(`hl.dsp.window.move({ window = "address:${addr}", workspace = "${wsId}", follow = true })`);
            Quickshell.execDetached(["rm", "-f", k.file]);
            return true;
        }
        // kept geometry is layout px on the park screen; go through global
        // logical px so a restore onto another monitor still lands true
        const s = Theme.s;
        const parkScr = Quickshell.screens.find(x => x.name === k.scr);
        let gx = k.gx, gy = k.gy;
        if (parkScr && parkScr !== scr) {
            gx = (parkScr.x + k.gx * s - scr.x) / s;
            gy = (parkScr.y + k.gy * s - scr.y) / s;
        }
        const t = root.target(scr, gx + k.gw / 2);
        // the live surface: HyprlandToplevel.wayland is the Wayland toplevel
        // handle ScreencopyView captures (hyprland-toplevel-export-v1)
        const tp = Hyprland.toplevels.values.find(x => x.address === addr.replace(/^0x/, ""));
        const g = ghostC.createObject(stage, {
            addr: addr, scrName: scr.name, file: k.file, wsId: wsId,
            liveSource: tp?.wayland ?? null,
            gx: gx, gy: gy, gw: k.gw, gh: k.gh,
            tx: t.x, ty: t.y,
            back: true, tt: 1
        });
        if (!g) { // ghost creation failed: reveal plainly, never strand it parked
            Hyprland.dispatch(`hl.dsp.window.move({ window = "address:${addr}", workspace = "${wsId}", follow = true })`);
            Quickshell.execDetached(["rm", "-f", k.file]);
            return true;
        }
        root.ghosts = root.ghosts.concat(g);
        return true;
    }

    // one ghost overlay per screen: a burst across monitors warps each window
    // on its own screen, out of that screen's bottom edge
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
            mask: Region { } // no region anywhere: the warp never eats a click
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "galaga-genie"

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
            // no crossfade: on restore the real window is still parked beneath
            // nothing -- the ghost IS the window until finish() reveals it, at
            // tt = 0 exactly over its geometry (the morph's own fade at
            // tt > 0.8 lives in the shader, and runs in reverse on the way up)
            opacity: 1

            property string addr: ""
            property string scrName: ""
            property string file: ""
            property string raw: "" // "x,y wxh" for grim, global logical px
            property real gx: 0 // window rect, stage layout px
            property real gy: 0
            property real gw: 0
            property real gh: 0
            property real tx: 0 // target anchor, stage layout px: section centre x
            property real ty: 0 // ...and past the screen's bottom edge y
            property var wsId: null // restore: workspace to reveal onto at finish
            property bool revealed: false // restore: the real window has been moved back
            property int stagger: 0
            property real tt: 0 // morph time: 0 = window, 1 = gone past the bottom
            property bool back: false // restore ghost: tt runs 1 -> 0 over the live surface
            property var liveSource: null // restore: Wayland toplevel for ScreencopyView
            property bool liveFailed: false // live capture gave no content: snapshot fallback
            property bool useLive: false // latched at begin(): live texture feeds the shader
            property bool ready: false // snapshot file captured (or kept, for restore)
            property bool parked: false
            property bool gone: false
            property bool started: false

            // the reference's neck: 3% of the window width, clamped 12..60
            readonly property real neck: Math.max(12, Math.min(60, gw * 0.03))
            // effect bounds: union of the window rect and the final neck, with
            // the reference's 40 px pad past the dock toward the screen edge
            readonly property real bx: Math.min(gx, tx - neck / 2) - 2
            readonly property real by: Math.min(gy, ty) - 2
            readonly property real bw: Math.max(gx + gw, tx + neck / 2) + 2 - bx
            readonly property real bh: Math.max(gy + gh, ty + 40) + 2 - by
            readonly property bool fxFailed: fx.status === ShaderEffect.Error
            // restore waits briefly for the live surface; only if it yields
            // nothing does the snapshot take over (logged in liveWait)
            readonly property bool livePending: back && liveSource && !liveFailed && !liveView.hasContent
            readonly property bool liveValid: liveView.hasContent
                && liveView.sourceSize.width > 0 && liveView.sourceSize.height > 0
            readonly property bool shown: ready && !livePending
                && ((back && liveValid) || snap.status === Image.Ready || fxFailed)

            // snapshot texture source: opacity 0, not visible:false -- the scene
            // does not update an invisible Image's texture (components/Wall)
            Image {
                id: snap
                opacity: 0
                width: ghost.gw
                height: ghost.gh
                cache: false
                asynchronous: false
                // no sourceSize: decode the snapshot at its own resolution,
                // the warp samples it down to the neck
                source: ghost.ready ? "file://" + ghost.file : ""
                onStatusChanged: {
                    if (status !== Image.Error || !ghost.ready) return;
                    if (ghost.back && liveView.hasContent) return; // live surface carries it
                    // snapshot unreadable: plain park / plain restore, no ghost
                    // (finish() reveals a restore window -- see there)
                    if (!ghost.back) ghost.doPark();
                    ghost.finish();
                }
            }

            // the live application surface. live: true = the compositor
            // streams new frames of the actual toplevel
            // (hyprland-toplevel-export-v1); content updates -- cursor
            // blink, video, terminal output -- deform with the warp.
            // NOT opacity 0 like snap: an Image's texture provider bypasses
            // its opacity, but a scene-graph item sampled directly by a
            // ShaderEffect does not -- opacity 0 made the warp sample a
            // transparent texture (hasContent true, ghost invisible, the
            // window popping in at reveal). The proven pattern is a
            // ShaderEffectSource with hideSource: Qt renders the source
            // into its texture as a fully opaque root item and hides it
            // in the scene, so the unwarped rectangle never shows while
            // live frames keep updating the texture the shader samples.
            ScreencopyView {
                id: liveView
                width: ghost.gw
                height: ghost.gh
                captureSource: ghost.back ? ghost.liveSource : null
                live: true
                paintCursor: false
            }
            ShaderEffectSource {
                id: liveTex
                width: ghost.gw
                height: ghost.gh
                visible: false // texture only; fx is what the user sees
                sourceItem: liveView
                hideSource: true
                live: true
            }
            Timer {
                id: liveWait
                interval: 300
                running: ghost.livePending
                onTriggered: {
                    ghost.liveFailed = true;
                    console.info("genie restore: live capture gave no content, snapshot fallback");
                }
            }

            ShaderEffect {
                id: fx
                x: ghost.bx
                y: ghost.by
                width: ghost.bw
                height: ghost.bh
                visible: !ghost.fxFailed
                // dense strip along the morph axis, one row per layout px of
                // window height, as the reference's per-row strip
                mesh: GridMesh { resolution: Qt.size(1, Math.max(32, Math.min(1024, Math.round(ghost.gh)))) }
                readonly property var src: ghost.useLive ? liveTex : snap
                readonly property rect srcRect: Qt.rect(ghost.gx, ghost.gy, ghost.gw, ghost.gh)
                readonly property point dock: Qt.point(ghost.tx, ghost.ty)
                readonly property point bbox: Qt.point(ghost.bx, ghost.by)
                readonly property real neck: ghost.neck
                readonly property real tt: ghost.tt
                readonly property real spread: 0.65 // MinimizeSpread, from the reference
                vertexShader: Qt.resolvedUrl("shaders/genie.vert.qsb")
                fragmentShader: Qt.resolvedUrl("shaders/genie.frag.qsb")
            }
            // shader failed to compile on this stack: the plain snapshot,
            // fading where it stands -- the park/restore still lands, only
            // the warp is lost. Never the old slice renderer.
            Image {
                visible: ghost.fxFailed
                x: ghost.gx
                y: ghost.gy
                width: ghost.gw
                height: ghost.gh
                cache: false
                source: ghost.ready ? "file://" + ghost.file : ""
                opacity: 1 - ghost.tt
            }

            Process {
                id: cap
                stdout: StdioCollector {
                    onStreamFinished: {
                        if (text.trim() === "ok") ghost.ready = true;
                        else { ghost.doPark(); ghost.finish(); } // no snapshot: plain park, no ghost
                    }
                }
            }
            Component.onCompleted: {
                if (back) ready = true; // the file already exists -- it is the kept snapshot
                else cap.exec(["sh", "-c", 'grim -t ppm -g "$1" "$2" && echo ok', "sh", raw, file]);
            }

            // the ghost is up at tt = 0, pixel-identical over the live window:
            // one beat for the overlay to present, then park + warp together.
            // Restore starts the moment the kept snapshot is on screen.
            function begin() {
                if (started || !shown) return;
                started = true;
                if (back) {
                    // never an invisible ghost: live only with a real capture
                    // size, else the snapshot carries the warp (logged)
                    const ss = liveView.sourceSize;
                    useLive = liveView.hasContent && ss.width > 0 && ss.height > 0;
                    console.info(useLive
                        ? `genie restore: live surface warp, capture ${ss.width}x${ss.height}, fx status ${fx.status}`
                        : `genie restore: snapshot warp (live unavailable, hasContent ${liveView.hasContent}, capture ${ss.width}x${ss.height}, fx status ${fx.status})`);
                    backAnim.start();
                }
                else parkDelay.start();
            }
            onShownChanged: begin()

            Timer {
                id: parkDelay
                interval: ghost.stagger + 30
                onTriggered: { ghost.doPark(); anim.start(); }
            }

            // restore handoff: the reveal runs as a tracked process, and the
            // ghost leaves root.ghosts when that process exits -- the moment
            // the compositor has processed the move and the real window owns
            // the frame. No timed hold over the revealed window: two rendered
            // instances of the same window (live ghost + real) is exactly the
            // faint duplicate that used to move over the restored window.
            Process {
                id: revealProc
                onExited: (exitCode, exitStatus) => {
                    if (exitCode !== 0)
                        console.info(`genie restore: reveal process exited ${exitCode} for ${ghost.addr}`);
                    root.ghosts = root.ghosts.filter(g => g !== ghost);
                    ghost.destroy();
                }
            }

            // whatever happened above -- a hung grim, a lost process, a snapshot
            // that never loads -- the park lands. Minimising never depends on
            // the effect. The interval stays clear of the warp itself
            Timer {
                running: true
                // restore: clear of the full 610 ms reverse warp plus snapshot
                // load, so the anti-strand fallback never reveals mid-warp
                interval: ghost.back ? root.closingMs + 950 : ghost.stagger + 950
                onTriggered: {
                    if (ghost.back) {
                        // finish() reveals: a stuck ghost never strands the
                        // window parked. Already finished but still here means
                        // the reveal process never exited -- drop the ghost
                        // rather than leave a second instance on screen.
                        if (ghost.gone) {
                            root.ghosts = root.ghosts.filter(g => g !== ghost);
                            ghost.destroy();
                        } else ghost.finish();
                        return;
                    }
                    ghost.doPark();
                    if (!ghost.started) ghost.finish();
                }
            }

            // linear progress -- MorphAt's smoothstep is the easing. Both
            // directions run closingMs (base + 250 ms): opening is the exact
            // reverse of closing, at the same speed.
            NumberAnimation {
                id: anim
                target: ghost
                property: "tt"
                from: 0
                to: 1
                duration: root.closingMs
                easing.type: Easing.Linear
                onFinished: ghost.finish()
            }
            NumberAnimation {
                id: backAnim
                target: ghost
                property: "tt"
                from: 1
                to: 0
                duration: root.closingMs
                easing.type: Easing.Linear
                onFinished: ghost.finish()
            }

            function doPark() {
                if (parked) return;
                parked = true;
                Hyprland.dispatch(`hl.dsp.window.move({ window = "address:${addr}", workspace = "special:minimized", follow = false })`);
            }
            function reveal() {
                if (!back || revealed) return;
                revealed = true;
                // Freeze the live texture at the final frame before the real
                // window appears: a still-streaming ghost over the revealed
                // window is a second rendered instance of it, and any
                // compositor transform on the real window then reads as a
                // faint duplicate moving over the settled one.
                if (useLive) liveTex.live = false;
                // The one reveal, as ONE hyprctl eval request, statements in
                // order -- NOT Hyprland.dispatch, which wraps its string in
                // hl.dispatch(...) (services/DragWatch): a batched
                // "hl.dispatch(...); hl.dispatch(...)" became a Lua syntax
                // error, the move never executed, and the held ghost frame
                // vanishing read as the window minimising itself again.
                //
                // 1. no_anim=1: suppress this window's own compositor
                //    animations for the move (windowsMove, and the
                //    invisible->visible alpha fade Hyprland starts when a
                //    window leaves a hidden workspace). Dynamic window-rule
                //    effect via set_prop (Hyprland wiki, Dispatchers).
                // 2. SILENT move (follow = false), then focus the window.
                //    The destination is the workspace focused at the click,
                //    already on screen, so a silent move onto it plus an
                //    explicit focus preserves destination and focus with no
                //    workspace transition at all. (If the user switched
                //    workspace mid-warp, focus switches back -- the plain
                //    restore's follow semantics, kept.)
                //    The faint slide-up that used to follow this handoff
                //    was neither this move nor the workspace: it was this
                //    ghost overlay itself. Its layer namespace was missing
                //    from the no_anim layer rules, so when the overlay
                //    unmapped at handoff Hyprland played layersOut slide +
                //    fadeLayers on it -- the ghost's final frame sliding up
                //    and fading over the settled window (frame-measured
                //    ~250 ms, starting the frame the ghost was removed).
                //    galaga-genie is no_anim in hyprland/rules.lua now.
                // If the window was closed mid-warp these match nothing and
                // log -- harmless. The tracked process's exit removes the
                // ghost (see revealProc): single rendered instance at
                // handoff, no timed overlap.
                console.info(`genie restore: reveal ${addr} -> workspace ${wsId}, ghost rect ${Math.round(gx)},${Math.round(gy)} ${Math.round(gw)}x${Math.round(gh)}`);
                revealProc.exec(["hyprctl", "eval",
                    `hl.dispatch(hl.dsp.window.set_prop({ window = "address:${addr}", prop = "no_anim", value = "1" })); hl.dispatch(hl.dsp.window.move({ window = "address:${addr}", workspace = "${wsId}", follow = false })); hl.dispatch(hl.dsp.focus({ window = "address:${addr}" }))`]);
                // unset LATER, not in the same breath: unsetting immediately
                // re-enabled animations before Hyprland had presented the
                // moved window, and the move animation still played under
                // the dying ghost. Holding no_anim ~700 ms (past
                // windowsMove's 400 ms) lets the reveal present
                // unanimated; then the window's own rules govern it again.
                // Detached sleep, so the ghost's destruction cannot cancel
                // the unset.
                Quickshell.execDetached(["sh", "-c",
                    'sleep 0.7; hyprctl dispatch "hl.dsp.window.set_prop({ window = \"address:$1\", prop = \"no_anim\", value = \"unset\" })" >/dev/null 2>&1',
                    "sh", addr]);
                Hyprland.refreshToplevels();
            }
            function finish() {
                if (gone) return;
                gone = true;
                reveal(); // restore: real window appears only now, warp complete
                // a forward ghost that actually parked hands its snapshot to the kept
                // registry when genie restore is on -- that file is the reverse warp's
                // pixels. Everything else: the file goes, as before
                if (!back && parked && Theme.state.featGenieBack) root.keep(addr, file, gx, gy, gw, gh, tx, ty, scrName);
                else Quickshell.execDetached(["rm", "-f", file]);
                if (back) {
                    // No hold: the ghost stays in root.ghosts only until the
                    // reveal process exits (revealProc removes it), so the
                    // overlay presents the frozen final frame up to the
                    // compositor processing the move, and the real window
                    // owns every frame after. A timed hold rendered both
                    // instances at once -- the duplicate.
                } else {
                    root.ghosts = root.ghosts.filter(g => g !== ghost);
                    destroy(50);
                }
            }
        }
    }
}
