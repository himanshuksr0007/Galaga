import QtQuick
import QtQuick.Shapes
import qs

// progress as a pacman eating dots (GloomyGuava's bar player). The mouth
// only moves while the card is shown and playing, and never in lite:
// an open card may redraw, a closed one must cost nothing
Item {
    id: root

    property real f: 0
    property int n: 24
    property bool playing: true
    property bool active: true // the surface showing it is open
    readonly property real frac: Math.max(0, Math.min(1, f))
    readonly property real step: n > 1 ? (width - height) / (n - 1) : 0

    height: 14

    Repeater {
        model: root.n
        Rectangle {
            required property int index
            readonly property real cx: root.height / 2 + index * root.step
            visible: cx > pac.x + pac.width / 2
            x: cx - width / 2
            y: (root.height - height) / 2
            width: root.height * 0.3
            height: width
            radius: width / 2
            color: Theme.fg
        }
    }
    Rectangle {
        x: root.height / 2
        y: (root.height - height) / 2
        width: Math.max(0, pac.x)
        height: 2
        radius: 1
        color: Theme.accent
    }
    Shape {
        id: pac
        width: root.height
        height: root.height
        x: root.frac * Math.max(0, root.width - root.height)
        // position arrives once a second; glide between ticks only while
        // the card is open -- a closed card must not keep animating
        Behavior on x {
            enabled: root.active && root.playing && !Theme.perfLite
            NumberAnimation { duration: 500; easing.type: Easing.Linear }
        }
        property real mouth: 30
        SequentialAnimation on mouth {
            running: root.active && root.playing && root.visible && !Theme.perfLite
            loops: Animation.Infinite
            NumberAnimation { to: 4; duration: 180 }
            NumberAnimation { to: 34; duration: 180 }
        }
        ShapePath {
            fillColor: Theme.accent
            strokeColor: "transparent"
            PathAngleArc {
                centerX: pac.width / 2; centerY: pac.height / 2
                radiusX: pac.width / 2; radiusY: pac.height / 2
                startAngle: pac.mouth; sweepAngle: 360 - 2 * pac.mouth
            }
            PathLine { x: pac.width / 2; y: pac.height / 2 }
        }
    }
}
