import QtQuick
import qs
import qs.components
import qs.services

// bar piece: a music glyph inside a dotted progress ring (GloomyGuava's
// ring, redrawn in galaga's dots; the avatar picture variant was not
// taken). Hidden with no player, like the agents dot with no sessions;
// no length from the player -- an empty ring, never faked progress
Item {
    id: root

    property real size: 36
    readonly property var player: Media.player
    readonly property real f: player?.lengthSupported && player.length > 0
        ? Math.max(0, Math.min(1, Media.position / player.length)) : 0

    visible: !!player
    width: size
    height: size

    Ring {
        anchors.fill: parent
        n: 24
        dot: 3
        f: root.f
        on: Media.playing ? Theme.accent : Theme.grey
    }
    Icon {
        anchors.centerIn: parent
        text: "\u{F075A}"
        font.pixelSize: root.size * 0.42
        color: Theme.fg
    }
}
