import QtQuick
import qs
import qs.components
import qs.services

// the player card, shared: home's bento widget and the bar's music piece
// draw the same one (GloomyGuava extracted it from the bento for the bar).
// Title and artist are Media's flattened strings, so a browser's multiline
// metadata cannot break the layout. pac -- the pacman progress row instead
// of the segmented one; active -- the showing surface is open and alive
// (home pauses under apps, the bar card only while open): the cover spin
// and the pacman mouth run only then
Item {
    id: root

    property bool active: true
    property bool pac: false
    property real artSize: 164
    readonly property var player: Media.player
    readonly property real frac: player?.lengthSupported && player.length > 0
        ? Math.max(0, Math.min(1, Media.position / player.length)) : 0 // no length (some browsers) -- empty, never faked

    Item {
        id: art
        x: 28
        anchors.verticalCenter: parent.verticalCenter
        width: root.artSize
        height: root.artSize
        property real turn: 0
        Timer { running: root.active && Media.playing && !Theme.perfLite; interval: 33; repeat: true; onTriggered: art.turn = (art.turn + 360 / 14 / 30) % 360 }
        Art { anchors.fill: parent; rotation: art.turn; url: root.player?.trackArtUrl ?? ""; step: 6 }
    }
    Column {
        anchors { left: art.right; leftMargin: 26; right: parent.right; rightMargin: 28; verticalCenter: parent.verticalCenter }
        Lb { text: `now playing · ${root.player?.identity ?? "silence"}`; width: parent.width; elide: Text.ElideRight }
        Text {
            width: parent.width
            topPadding: 10
            maximumLineCount: 1
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: Media.title || "Nothing on"
            font { family: Theme.ui; pixelSize: 26; weight: Font.DemiBold }
            color: Theme.fg
        }
        Text {
            width: parent.width
            maximumLineCount: 1
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: Media.artist
            font { family: Theme.ui; pixelSize: 15 }
            color: Theme.grey
        }
        Item { width: 1; height: 18 }
        Loader {
            width: parent.width
            sourceComponent: root.pac ? pacRow : segRow
        }
        Item { width: 1; height: 16 }
        Controls { size: 22; play: 52 }
    }
    Component {
        id: segRow
        Seg { height: 6; n: 24; f: root.frac }
    }
    Component {
        id: pacRow
        PacBar { f: root.frac; playing: Media.playing; active: root.active }
    }
}
