pragma Singleton

import QtQuick
import Quickshell

// physical keys by scan code, so letter hotkeys work in any layout: on a
// non-Latin layout the same key arrives as another script and e.key no
// longer equals Qt.Key_S. Codes are evdev + 8, which is how Qt reports
// nativeScanCode on Wayland (KEY_Q is evdev 16, reported as 24, and so on
// across the three letter rows; the brackets are evdev 26/27). Only keys
// in this verified table are converted; arrows, Escape, Return and Tab
// stay on e.key. If an event carries no scan code at all, the letter
// itself decides, so the current us layout behaves exactly as before.
Singleton {
    id: root

    readonly property var codes: ({
        q: 24, w: 25, e: 26, r: 27, t: 28, y: 29, u: 30, i: 31, o: 32, p: 33,
        a: 38, s: 39, d: 40, f: 41, g: 42, h: 43, j: 44, k: 45, l: 46,
        z: 52, x: 53, c: 54, v: 55, b: 56, n: 57, m: 58,
        leftBracket: 34, rightBracket: 35
    })
    readonly property var keys: ({
        q: Qt.Key_Q, w: Qt.Key_W, e: Qt.Key_E, r: Qt.Key_R, t: Qt.Key_T,
        y: Qt.Key_Y, u: Qt.Key_U, i: Qt.Key_I, o: Qt.Key_O, p: Qt.Key_P,
        a: Qt.Key_A, s: Qt.Key_S, d: Qt.Key_D, f: Qt.Key_F, g: Qt.Key_G,
        h: Qt.Key_H, j: Qt.Key_J, k: Qt.Key_K, l: Qt.Key_L,
        z: Qt.Key_Z, x: Qt.Key_X, c: Qt.Key_C, v: Qt.Key_V, b: Qt.Key_B,
        n: Qt.Key_N, m: Qt.Key_M,
        leftBracket: Qt.Key_BracketLeft, rightBracket: Qt.Key_BracketRight
    })
    function hit(e, name) {
        if (e.nativeScanCode) return e.nativeScanCode === codes[name];
        return e.key === keys[name];
    }
}
