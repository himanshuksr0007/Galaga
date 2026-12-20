import QtQuick
import Quickshell
import qs
import qs.settings

// one explicit tween for every panel's t, instead of a Behavior on t per
// panel: glide in over Theme.t, accelerating InCubic out over outMs.
// A Behavior kept its creation-time duration and the glide's dying tail,
// so exits froze and then popped; here the exit is its own animation,
// scaled by the distance left so a mid-flight reversal does not restart
// the full clock. Motion off (Rules.moving) or perfLite: t snaps, no
// animation at all -- consistently, which the Behaviors never did.
// PopoverMotion surfaces (calendar, status menus) keep their own system.
Scope {
    id: root

    required property bool opened
    property int outMs: 160
    readonly property bool moving: Rules.moving && !Theme.perfLite
    property real t: 0
    property bool ready: false

    function update() {
        anim.stop();
        const target = opened ? 1 : 0;
        if (!moving || t === target) {
            t = target;
            return;
        }
        anim.to = target;
        anim.duration = Math.round((opened ? Theme.t : outMs) * Math.abs(target - t));
        anim.easing.type = opened ? Easing.BezierSpline : Easing.InCubic;
        anim.easing.bezierCurve = Theme.glide;
        anim.start();
    }

    onOpenedChanged: if (ready) update()
    onMovingChanged: if (ready) update()
    Component.onCompleted: {
        t = opened ? 1 : 0;
        ready = true;
    }

    NumberAnimation {
        id: anim
        target: root
        property: "t"
    }
}
