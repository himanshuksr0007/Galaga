pragma Singleton

import QtQuick
import Quickshell

// the bridge between shell-internal close routes and Circle Shatter.
// shatter/Shatter.qml registers its handler here at startup; a visible
// window's close (the bar's pinned-app quit today) is offered to it first
// and falls back to the plain dispatch when the handler is absent or
// answers false. Minimised and background closes never come through here:
// they keep their plain dispatch, by design.
Singleton {
    property var handler: null // (address) -> bool: true -- the shatter took the close
}
