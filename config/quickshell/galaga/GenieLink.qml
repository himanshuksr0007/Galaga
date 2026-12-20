pragma Singleton

import QtQuick
import Quickshell

// the bridge between the deck and the genie. Genie.qml registers its handlers here at
// startup; the deck's minimised rows offer restores to the genie first (it kept the
// park-time snapshot and can expand it back) and fall back to the plain move when the
// handler is absent or answers false. drop: the deck closed a parked window -- its
// kept snapshot can go.
//
// minRects is the deck's half of the genie target X: each screen's deck publishes
// the LIVE geometry of its minimised section (the actual minSec item, resting
// position, global logical px -- Hyprland's own space) under its screen name, and
// republishes whenever layout moves it (section reorder, resize, scale). The genie
// reads only the section's centre x from it -- the warp's Y destination is always
// past the screen's bottom edge, never the section's Y (the deck can sit above the
// screen). It never reconstructs deck layout itself. An entry is { x, y, w, h, owner }:
// owner is the publishing item, so a section destroyed during a reorder cannot
// delete the fresh section's rect on its way out.
Singleton {
    property var handler: null // (address, workspaceId) -> bool: true -- the genie took the restore
    property var drop: null    // (address) -> void: forget a kept snapshot
    property var minRects: ({}) // screen name -> minimised-section rect, global logical px

    function setMinRect(screen, rect, owner) {
        if (!screen || !rect || !(rect.w > 0) || !(rect.h > 0)) return;
        const n = Object.assign({}, minRects);
        n[screen] = { x: rect.x, y: rect.y, w: rect.w, h: rect.h, owner: owner };
        minRects = n;
    }
    function dropMinRect(screen, owner) {
        if (!minRects[screen] || minRects[screen].owner !== owner) return;
        const n = Object.assign({}, minRects);
        delete n[screen];
        minRects = n;
    }
    // the section rect for a screen, or null: no rect, the caller bends the
    // neck to the window's own centre x instead of guessing deck layout
    function minRect(screen) {
        const r = minRects[screen];
        return r && r.w > 0 && r.h > 0 ? r : null;
    }
}
