import QtQuick
import qs
import qs.components
import qs.services

// The deck's lyrics block: the current line centred and bright, its
// neighbours dimmed; plain lyrics scroll; anything else is one quiet
// status line. All text is PlainText -- it comes from the network.
Item {
    id: root

    ListView {
        id: lv
        visible: Lyrics.status === "ok"
        anchors.fill: parent
        clip: true
        interactive: false
        model: Lyrics.lines
        currentIndex: Math.max(0, Lyrics.index)
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: height / 2 - 13
        preferredHighlightEnd: height / 2 + 13
        highlightMoveDuration: 350
        onCountChanged: positionViewAtIndex(Math.max(0, currentIndex), ListView.Center)

        delegate: Text {
            required property int index
            required property var modelData
            readonly property bool now: index === lv.currentIndex
            width: lv.width
            height: 26
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: modelData.s
            font { family: Theme.ui; pixelSize: 17; weight: Font.DemiBold }
            color: now ? Theme.fg : Theme.grey
            scale: now ? 1 : 0.78
            opacity: now ? 1 : Math.abs(index - lv.currentIndex) === 1 ? 0.6 : 0.3
            Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 250 } }
            Behavior on color { ColorAnimation { duration: 250 } }
        }
    }

    Flickable {
        visible: Lyrics.status === "plain"
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: pt.height
        boundsBehavior: Flickable.StopAtBounds
        Text {
            id: pt
            width: parent.width
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: Lyrics.plain
            font { family: Theme.ui; pixelSize: 13 }
            color: Theme.grey
        }
    }

    Lb {
        visible: Lyrics.status !== "ok" && Lyrics.status !== "plain" && Lyrics.status !== "idle"
        anchors.centerIn: parent
        text: ({ loading: "fetching lyrics…", none: "no lyrics for this track",
                 instrumental: "instrumental", error: "couldn't reach lrclib.net" })[Lyrics.status] ?? ""
    }
}
