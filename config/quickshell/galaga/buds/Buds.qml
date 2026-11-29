import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs
import qs.components

// Nothing / CMF earbuds connected (Sys.buds) -- a card at the bottom, like AirPods: slides in with a spring, the device glows as a
// Galaga dot silhouette and fades into the photo, charge rings light up in a wave. Click -- dismiss, it leaves by itself after 6 s,
// hover holds it. Photo -- buds/<device-name>.png (official render from nothing.tech), no file -- icon
PanelWindow {
    id: root

    property string name
    readonly property string slug: name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") // a name with no Latin letters slugs to nothing
    readonly property string art: slug ? Quickshell.shellPath("buds/" + slug + ".png") : ""

    // show timeline: t -- card, lit -- dot silhouette, pop -- device settles into place, res -- dots -> photo
    property real t: 0
    property real lit: 0
    property real pop: 0
    property real res: 0
    property bool shown: false

    // at shell startup the earbuds are already connected -- do not show
    property bool armed: false
    Timer { running: true; interval: 3000; onTriggered: root.armed = true }
    Connections {
        target: Sys
        function onBudsChanged() { if (Sys.buds && root.armed) root.show(); }
    }

    function show() {
        name = Sys.buds.name;
        outA.stop();
        t = lit = pop = res = 0;
        shown = true;
        inA.restart();
    }
    function hide() {
        if (!shown) return;
        shown = false;
        inA.stop();
        outA.restart();
    }

    ParallelAnimation {
        id: inA
        NumberAnimation { target: root; property: "t"; to: 1; duration: 600; easing.type: Easing.OutBack; easing.overshoot: 1 }
        SequentialAnimation {
            PauseAnimation { duration: 150 }
            ParallelAnimation {
                NumberAnimation { target: root; property: "lit"; to: 1; duration: 300 }
                NumberAnimation { target: root; property: "pop"; to: 1; duration: 750; easing.type: Easing.OutBack }
            }
        }
        SequentialAnimation {
            PauseAnimation { duration: 800 }
            NumberAnimation { target: root; property: "res"; to: 1; duration: 700; easing.type: Easing.InOutSine }
        }
    }
    NumberAnimation { id: outA; target: root; property: "t"; to: 0; duration: 380; easing.type: Easing.InCubic }
    Timer { interval: 6000; running: root.shown && !hov.hovered; onTriggered: root.hide() }

    // slight sway while visible
    property real bob: 0
    SequentialAnimation on bob {
        running: root.visible
        loops: Animation.Infinite
        NumberAnimation { from: 0; to: 1; duration: 1600; easing.type: Easing.InOutSine }
        NumberAnimation { from: 1; to: 0; duration: 1600; easing.type: Easing.InOutSine }
    }

    visible: t > 0
    anchors.bottom: true
    implicitWidth: Math.ceil(460 * Theme.s)
    implicitHeight: Math.ceil(520 * Theme.s)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region { item: card }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "galaga-buds"

    Stage {
        Rectangle {
            id: card
            x: 20
            // window with headroom at the top (40) for the spring overshoot; t = 0 -- card entirely below the screen edge
            y: 40 + (1 - root.t) * 480
            width: 420
            height: 456
            radius: Theme.corner(44)
            color: Theme.s1
            border { width: 1; color: Theme.s2 }
            opacity: Math.min(1, root.t * 1.5)

            HoverHandler { id: hov }
            TapHandler { onTapped: root.hide() }

            Lb { anchors.horizontalCenter: parent.horizontalCenter; y: 28; text: "connected"; px: 11 }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 46
                text: root.name
                textFormat: Text.PlainText
                font { family: Theme.ui; pixelSize: 22; weight: Font.DemiBold }
                color: Theme.fg
            }

            Item {
                id: hero
                y: 84
                width: parent.width
                height: 230

                Orb { anchors.centerIn: parent; scale: 280 / 1100 }

                Item {
                    id: dev
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -6 * root.bob
                    width: 190
                    height: 220
                    scale: 0.7 + 0.3 * root.pop
                    rotation: -10 * (1 - root.pop)

                    // silhouette: white LED dots (black in the light theme), fade out while the photo appears
                    Item {
                        anchors.fill: parent
                        visible: photo.status === Image.Ready && opacity > 0
                        opacity: root.lit * (1 - root.res)
                        layer.enabled: visible
                        layer.effect: Dm { step: 6 }
                        Image {
                            anchors.fill: parent
                            source: photo.source
                            sourceSize: photo.sourceSize // the same decode as the photo below, not a second full-size one
                            fillMode: Image.PreserveAspectFit
                            mipmap: true
                            layer.enabled: true
                            layer.effect: MultiEffect { brightness: Theme.light ? -1 : 1 }
                        }
                    }
                    Image {
                        id: photo
                        anchors.fill: parent
                        source: root.art
                        // the box is 190x220; covers arrive at full album size -- decode at twice the box, not at 3000x3000
                        sourceSize: Qt.size(380, 440)
                        fillMode: Image.PreserveAspectFit
                        mipmap: true
                        opacity: root.res
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: photo.status === Image.Error
                        text: "\u{F02CB}"
                        font.pixelSize: 120
                        opacity: root.lit
                    }
                }
            }

            // charge: left, right, case (case -- only when the earbuds are in it); headphones and the
            // neckband report one "bat". Until ear replies -- empty
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 330
                spacing: 34
                Repeater {
                    model: Sys.earBat
                    Column {
                        id: bat
                        required property string modelData
                        readonly property real v: Sys.ear?.[modelData] ?? 0
                        // each ring has its own wave: from zero to the charge, the numbers follow
                        property real k: 0
                        NumberAnimation on k { from: 0; to: 1; duration: 900; easing.type: Easing.OutCubic }
                        spacing: 8
                        Item {
                            width: 84
                            height: 84
                            Ring { anchors.fill: parent; n: 32; dot: 5; f: bat.v / 100 * bat.k }
                            Num { anchors.centerIn: parent; text: Math.round(bat.v * bat.k); font.pixelSize: 30 }
                        }
                        Lb { anchors.horizontalCenter: parent.horizontalCenter; text: bat.modelData; px: 11 }
                    }
                }
            }
        }
    }
}
