.pragma library

// bar auto-hide's pure half (bar/Bar.qml): hidden mode only, off by
// default. No smart mode, no edge zones, no desk chips -- those need the
// scrolling layout Galaga does not ship. tests/test_autohide.mjs

var EDGE = 4; // px of input strip left at the edge while hidden

// wanted: the bar is visible by mode and reserves its strip. Always mode
// (the default) is wanted unconditionally, so the menubar is unchanged.
// Hidden mode is wanted only on an empty desk; floating windows count,
// a lone floating window hides the bar.
function wanted(mode, windowCount) {
    return mode !== "hidden" || windowCount === 0;
}

// shown: on screen right now -- wanted, peeked from the edge, or held by
// a panel opened from the bar (or the bar's own popovers).
function shown(wantedNow, peeking, held) {
    return !!(wantedNow || peeking || held);
}

// the input mask while hidden shrinks to the edge strip so the cursor
// can be caught; shown, the whole bar window takes input as before.
function maskSize(vert, shownNow, width, height) {
    return {
        width: vert ? (shownNow ? width : EDGE) : width,
        height: vert ? height : (shownNow ? height : EDGE)
    };
}

// pill offset along its edge axis: 0 shown, fully past the edge hidden
function pillOffset(t, pillSize) {
    return 14 - (1 - t) * (pillSize + 14);
}

// island/flash top pad: under a top bar only while it takes space
// (wanted), never for a peek or an open panel.
function islandPad(barAtTop, barOnScreen, barVisible, strip) {
    return barAtTop && barOnScreen && barVisible ? strip : 0;
}
