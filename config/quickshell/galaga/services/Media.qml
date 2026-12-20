pragma Singleton

import Quickshell
import Quickshell.Services.Mpris
import QtQuick

// the player to show: a playing one, else a paused one that has a track,
// else the first. The middle step matters -- mpris-proxy (execs.lua) parks
// an always-empty player for the bluetooth speaker in the list, and plain
// "first" landed on it the moment playback paused: every surface went to
// "Nothing on" and the controls talked to the empty player. A paused
// player keeps its title, art and length, so it stays the shown one.
// No lyrics lookup: nothing showed the text, but every track title was
// being sent to lrclib.net
Singleton {
    id: root

    readonly property var players: Mpris.players.values
    readonly property MprisPlayer player: players.find(p => p.isPlaying) ?? players.find(p => p.trackTitle) ?? players[0] ?? null
    readonly property bool playing: player?.isPlaying ?? false
    // browsers (x.com and the like) send line breaks in mpris metadata -- uncollapsed,
    // an eliding Text wraps onto a second line and the layout comes apart
    readonly property string title: flat(player?.trackTitle)
    readonly property string artist: flat(player?.trackArtist)
    property bool positionWanted: false
    readonly property real position: positionWanted && player?.positionSupported ? player.position : 0

    function flat(s) {
        return String(s ?? "").replace(/\s+/g, " ").trim();
    }

    function time(s) {
        s = Math.max(0, Math.floor(s || 0));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    // Quickshell reports nonlinear position changes itself. While a progress
    // display is visible, also refresh the binding as the track advances.
    Timer {
        running: root.positionWanted && root.playing && (root.player?.positionSupported ?? false)
        interval: 1000
        repeat: true
        onTriggered: root.player?.positionChanged()
    }

    Connections {
        target: root.positionWanted ? root.player : null
        function onPostTrackChanged() { root.player?.positionChanged(); }
    }
}
