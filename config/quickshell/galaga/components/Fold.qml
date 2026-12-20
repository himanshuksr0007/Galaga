import QtQuick
import qs
import qs.settings

// a list that slides open under its row instead of popping in. value is
// what is showing ("" -- folded); held keeps the last value while it
// folds away, so the content does not blank mid-fold, and switching
// value (Wi-Fi to Bluetooth) swaps content without collapsing. pad is
// the gap above, folded along with it. The fold is the only height
// animator: the list inside keeps its full height and is clipped.
Item {
    id: f

    property string value: ""
    property string held: ""
    property real pad: 0
    default property alias content: box.data

    onValueChanged: if (value) held = value
    width: parent ? parent.width : 0
    height: value ? box.height + pad : 0
    clip: true
    visible: height > 0
    onHeightChanged: if (!value && height <= 0) held = ""
    Behavior on height {
        enabled: Rules.moving && !Theme.perfLite
        NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide }
    }

    Item {
        id: box
        y: f.pad
        width: f.width
        height: childrenRect.height
    }
}
