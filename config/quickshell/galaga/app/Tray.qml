import QtQuick
import qs
import qs.components

// view tray: a circle for each. White -- present, grey -- present but does not fit (dim), dark -- absent. Click or Enter -- add/remove;
// left/right -- cursor (ring around it) while the tray is focused. widths -- width in cells, as dots under the name.
// Does not fit in fit px -- wraps, rows split evenly: 12 views -- 6 + 6, not 11 + 1
Grid {
    id: root

    property real fit: 1100
    columns: Math.ceil(ids.length / Math.ceil(ids.length * 100 / fit))
    rowSpacing: 20

    property var ids: []
    property var icons: ({})
    property var used: []
    property var dim: []
    property var widths: null
    property int cur: 0
    signal toggled(string key)
    // opt-in drag-out (the home editor drags widgets onto the grid);
    // points are in tray coordinates. Other trays never enable it
    property bool draggable: false
    signal dragMoved(string key, real x, real y)
    signal dragEnded(string key, real x, real y)

    activeFocusOnTab: true
    Keys.onPressed: e => {
        const n = ids.length;
        if (e.key === Qt.Key_Left) cur = (cur + n - 1) % n;
        else if (e.key === Qt.Key_Right) cur = (cur + 1) % n;
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) toggled(ids[cur]);
        else return;
        e.accepted = true;
    }

    Repeater {
        model: root.ids

        Column {
            id: it
            required property string modelData
            required property int index
            readonly property bool on: root.used.includes(modelData)
            width: 100
            spacing: 8

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 78
                height: 78
                radius: 39
                color: "transparent"
                border { width: root.activeFocus && root.cur === it.index ? 1 : 0; color: Theme.fg }
                Rectangle {
                    anchors.centerIn: parent
                    width: 64
                    height: 64
                    radius: 32
                    color: !it.on ? Theme.s2 : root.dim.includes(it.modelData) ? Theme.grey : Theme.fg
                    Behavior on color { ColorAnimation { duration: Theme.t } }
                    Icon { anchors.centerIn: parent; text: root.icons[it.modelData] ?? ""; font.pixelSize: 26; color: it.on ? Theme.ink : Theme.grey }
                }
                TapHandler {
                    onTapped: {
                        root.cur = it.index;
                        root.toggled(it.modelData);
                    }
                }
                DragHandler {
                    id: trayDrag
                    enabled: root.draggable
                    target: null
                    onActiveTranslationChanged: {
                        if (!active) return;
                        const p = root.mapFromItem(it, it.width / 2 + activeTranslation.x, 39 + activeTranslation.y);
                        root.dragMoved(it.modelData, p.x, p.y);
                    }
                    onActiveChanged: {
                        if (active) { root.cur = it.index; return; }
                        const p = root.mapFromItem(it, it.width / 2 + activeTranslation.x, 39 + activeTranslation.y);
                        root.dragEnded(it.modelData, p.x, p.y);
                    }
                }
            }
            Lb { anchors.horizontalCenter: parent.horizontalCenter; text: it.modelData; px: 10; color: it.on ? Theme.fg : Theme.grey }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 4
                Repeater {
                    model: root.widths?.[it.modelData] ?? 0
                    Rectangle { width: 5; height: 5; radius: 2.5; color: Theme.mute }
                }
            }
        }
    }
}
