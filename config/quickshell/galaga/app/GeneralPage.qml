import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.components
import qs.services
import "../services/region.js" as Region

// general: the computer's name, date & time, and region (system locale,
// weather location). System changes go through timedatectl / hostnamectl /
// localectl behind pkexec; every value shown is read back from the tool
// afterwards, never assumed. The clock format lives in appearance and the
// time zone above -- one setting, one home, no second region page.
Item {
    id: pg

    property bool active: false
    property string host: ""
    property bool ntp: false
    property bool synced: false
    property string tz: ""
    property var zones: []
    property string zoneQuery: ""
    property bool editing: false

    // ---- region ----
    property string localeName: ""
    property var locales: []
    property string localeQuery: ""
    property bool localeOpen: false
    property string pendingLocale: "" // picked, waiting for the confirm below
    property string prevLocale: ""    // what a change replaced, for revert
    property string localeMsg: ""
    property bool weatherOpen: false
    property string cityQuery: ""
    property var cities: []
    property string cityMsg: ""
    readonly property var shownLocales: {
        const q = localeQuery.trim().toLowerCase().replace(/_/g, " ");
        return q ? locales.filter(l => l.toLowerCase().replace(/_/g, " ").includes(q)) : locales;
    }
    readonly property string placeName: Region.placeLabel(Theme.state.weatherPlace,
        Quickshell.env("DEMONSHOT_LATLON") ?? "", Weather.detectedLoc)
    function applyLocale(name) {
        if (!name || localeSet.running) return;
        localeMsg = "";
        localeSet.target = name;
        localeSet.exec(["pkexec", "localectl", "set-locale", "LANG=" + name]);
    }
    function searchCities() {
        const q = cityQuery.trim();
        if (q.length < 2 || cityProc.running) return;
        cities = [];
        cityMsg = "";
        const language = Qt.locale().name.split("_")[0] || "en";
        cityProc.exec(["curl", "-fsS", "--max-time", "12",
            "https://geocoding-api.open-meteo.com/v1/search?count=10&language="
            + encodeURIComponent(language) + "&name=" + encodeURIComponent(q)]);
    }
    Process {
        id: localeProc
        environment: ({ LC_ALL: "C", SYSTEMD_COLORS: "0" })
        command: ["localectl", "--no-pager", "status"]
        stdout: StdioCollector { onStreamFinished: pg.localeName = Region.localeFromStatus(text) }
    }
    Process {
        id: localesProc
        environment: ({ LC_ALL: "C", SYSTEMD_COLORS: "0" })
        command: ["localectl", "--no-pager", "list-locales"]
        stdout: StdioCollector { onStreamFinished: pg.locales = Region.localeChoices(text) }
    }
    Process {
        id: localeSet
        property string target: ""
        property string err: ""
        stderr: StdioCollector { onStreamFinished: localeSet.err = text }
        onExited: code => {
            if (code === 0) {
                if (pg.localeName && pg.localeName !== localeSet.target)
                    pg.prevLocale = pg.localeName;
                pg.localeMsg = "sign out and back in to use the new locale";
            } else {
                pg.localeMsg = localeSet.err.trim().split("\n")[0]
                    || "couldn't change the locale — nothing was changed";
            }
            pg.pendingLocale = "";
            if (!localeProc.running) localeProc.running = true;
        }
    }
    Process {
        id: cityProc
        stdout: StdioCollector {
            onStreamFinished: {
                try { pg.cities = Region.cityResults(JSON.parse(text)); }
                catch (e) { pg.cityMsg = "couldn't read city results"; }
                if (!pg.cities.length && !pg.cityMsg) pg.cityMsg = "no cities found";
            }
        }
        onExited: code => { if (code !== 0 && !pg.cities.length) pg.cityMsg = "city search unavailable"; }
    }

    opacity: active ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: Theme.t; easing { type: Easing.Bezier; bezierCurve: Theme.glide } } }
    transform: Translate { y: (1 - pg.opacity) * 12 }

    readonly property var shownZones: {
        const q = zoneQuery.trim().toLowerCase();
        if (!q) return zones;
        return zones.filter(z => z.toLowerCase().includes(q));
    }

    function refresh() {
        if (!hostProc.running) hostProc.running = true;
        if (!tdProc.running) tdProc.running = true;
        if (!zones.length && !zoneProc.running) zoneProc.running = true;
        if (!localeProc.running) localeProc.running = true;
        if (!locales.length && !localesProc.running) localesProc.running = true;
    }
    onActiveChanged: if (active) refresh()

    Process {
        id: hostProc
        command: ["hostname"]
        stdout: StdioCollector { onStreamFinished: pg.host = text.trim() }
    }
    Process {
        id: tdProc
        command: ["timedatectl", "show", "-p", "NTP", "-p", "NTPSynchronized", "-p", "Timezone"]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const ln of text.split("\n")) {
                    const i = ln.indexOf("=");
                    if (i < 0) continue;
                    const k = ln.slice(0, i), v = ln.slice(i + 1).trim();
                    if (k === "NTP") pg.ntp = v === "yes";
                    else if (k === "NTPSynchronized") pg.synced = v === "yes";
                    else if (k === "Timezone") pg.tz = v;
                }
            }
        }
    }
    Process {
        id: zoneProc
        command: ["timedatectl", "list-timezones"]
        stdout: StdioCollector { onStreamFinished: pg.zones = text.split("\n").map(s => s.trim()).filter(s => s) }
    }
    Timer { id: reread; interval: 1000; onTriggered: pg.refresh() }

    SystemClock { id: clock; enabled: pg.active; precision: SystemClock.Seconds }

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: col
            width: parent.width
            spacing: 22

            Column {
                width: parent.width
                spacing: 10
                SetHead { text: "computer name" }
                SetCard {
                    SetRow {
                        label: "hostname"
                        value: pg.host
                        divider: pg.editing
                        SetButton {
                            label: pg.editing ? "cancel" : "edit"
                            onHit: { pg.editing = !pg.editing; if (pg.editing) { nameIn.text = pg.host; nameIn.forceActiveFocus(); } }
                        }
                    }
                    Item {
                        visible: pg.editing
                        width: parent ? parent.width : 0
                        height: pg.editing ? 64 : 0
                        Row {
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 12
                            Rectangle {
                                width: parent.width - 108
                                height: 44
                                radius: Theme.corner(22)
                                color: Theme.s2
                                border { width: nameIn.activeFocus ? 1 : 0; color: Theme.fg }
                                TextInput {
                                    id: nameIn
                                    anchors { fill: parent; leftMargin: 18; rightMargin: 18 }
                                    verticalAlignment: TextInput.AlignVCenter
                                    font { family: Theme.ui; pixelSize: 15 }
                                    color: Theme.fg
                                    selectionColor: Theme.s3
                                    clip: true
                                    onAccepted: setBtn.hit()
                                }
                            }
                            SetButton {
                                id: setBtn
                                anchors.verticalCenter: parent.verticalCenter
                                label: "set"
                                onHit: {
                                    const n = nameIn.text.trim();
                                    if (!n) return;
                                    Quickshell.execDetached(["pkexec", "hostnamectl", "set-hostname", n]);
                                    pg.editing = false;
                                    reread.restart();
                                }
                            }
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 10
                SetHead { text: "date & time" }
                SetCard {
                    Item {
                        width: parent ? parent.width : 0
                        height: 76
                        Num {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            text: Theme.state.clock24 ? Qt.formatTime(clock.date, "hh:mm:ss") : Qt.formatTime(clock.date, "h:mm:ss ap")
                            font.pixelSize: 40
                        }
                        Lb {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: Qt.formatDate(clock.date, "dddd · d MMMM yyyy")
                            px: 12
                        }
                    }
                    SetToggle {
                        label: "set time automatically"
                        sub: pg.synced ? "network time · synchronised" : "network time · not synchronised"
                        on: pg.ntp
                        onFlip: want => {
                            Quickshell.execDetached(["pkexec", "timedatectl", "set-ntp", want ? "true" : "false"]);
                            reread.restart();
                        }
                    }
                    SetRow { label: "time zone"; value: pg.tz; divider: false }
                }
            }

            Column {
                width: parent.width
                spacing: 10
                SetHead { text: "region" }
                SetCard {
                    SetRow {
                        label: "system locale"
                        sub: "takes effect after sign out · Galaga's own text stays English"
                        value: pg.localeName
                        chevron: true
                        clickable: true
                        onHit: { pg.localeOpen = !pg.localeOpen; pg.pendingLocale = ""; }
                    }
                    Column {
                        visible: pg.localeOpen
                        width: parent ? parent.width : 0
                        spacing: 6
                        Rectangle {
                            width: parent.width
                            height: 38
                            radius: Theme.corner(19)
                            color: Theme.s2
                            Icon { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "\u{F0349}"; font.pixelSize: 16; color: Theme.mute }
                            TextInput {
                                anchors { left: parent.left; leftMargin: 42; right: parent.right; rightMargin: 14; top: parent.top; bottom: parent.bottom }
                                verticalAlignment: TextInput.AlignVCenter
                                font { family: Theme.ui; pixelSize: 14 }
                                color: Theme.fg
                                selectionColor: Theme.s3
                                clip: true
                                onTextChanged: pg.localeQuery = text
                                Text { visible: !parent.text; text: "search locales"; font: parent.font; color: Theme.mute }
                            }
                        }
                        ListView {
                            width: parent.width
                            height: Math.min(252, pg.shownLocales.length * 38)
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: pg.shownLocales
                            delegate: Item {
                                required property var modelData
                                readonly property bool cur: modelData === pg.localeName
                                width: parent ? parent.width : 0
                                height: 38
                                Rectangle {
                                    anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                                    radius: Theme.corner(10)
                                    color: Theme.s2
                                    opacity: lhov.hovered ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 140 } }
                                }
                                Rectangle {
                                    visible: cur
                                    width: 8; height: 8; radius: 4
                                    color: Theme.accent
                                    anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                                }
                                SetLabel {
                                    x: 24
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData
                                    color: cur ? foreground : Theme.grey
                                }
                                HoverHandler { id: lhov; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: if (modelData !== pg.localeName) pg.pendingLocale = modelData
                                }
                            }
                        }
                        Item {
                            visible: pg.pendingLocale !== ""
                            width: parent.width
                            height: pg.pendingLocale !== "" ? 104 : 0
                            Column {
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                spacing: 8
                                SetLabel { text: "use " + pg.pendingLocale + "?" }
                                Lb {
                                    width: parent.width
                                    wrapMode: Text.WordWrap
                                    text: "the system locale changes for other apps; sign out and back in to use it. you can revert here afterwards."
                                    px: 10.5
                                    color: Theme.mute
                                }
                                Row {
                                    anchors.right: parent.right
                                    spacing: 10
                                    SetButton { label: "cancel"; onHit: pg.pendingLocale = "" }
                                    SetButton {
                                        label: "set locale"
                                        onHit: pg.applyLocale(pg.pendingLocale)
                                    }
                                }
                            }
                        }
                        Item { width: 1; height: 8 }
                        Rectangle { width: parent.width; height: 1; color: Theme.s2 }
                    }
                    SetRow {
                        label: "weather location"
                        sub: Theme.state.weatherPlace ? "picked here" : "automatic — environment, else by IP"
                        value: pg.placeName
                        chevron: true
                        clickable: true
                        divider: pg.weatherOpen || pg.localeMsg !== ""
                        onHit: pg.weatherOpen = !pg.weatherOpen
                    }
                    Column {
                        visible: pg.weatherOpen
                        width: parent ? parent.width : 0
                        spacing: 6
                        Row {
                            width: parent.width
                            spacing: 12
                            Rectangle {
                                width: parent.width - 108
                                height: 40
                                radius: Theme.corner(20)
                                color: Theme.s2
                                Icon { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "\u{F0349}"; font.pixelSize: 16; color: Theme.mute }
                                TextInput {
                                    id: cityIn
                                    anchors { left: parent.left; leftMargin: 42; right: parent.right; rightMargin: 14; top: parent.top; bottom: parent.bottom }
                                    verticalAlignment: TextInput.AlignVCenter
                                    font { family: Theme.ui; pixelSize: 14 }
                                    color: Theme.fg
                                    selectionColor: Theme.s3
                                    clip: true
                                    onTextChanged: pg.cityQuery = text
                                    onAccepted: pg.searchCities()
                                    Text { visible: !parent.text; text: "search cities"; font: parent.font; color: Theme.mute }
                                }
                            }
                            SetButton {
                                anchors.verticalCenter: parent.verticalCenter
                                label: "search"
                                onHit: pg.searchCities()
                            }
                        }
                        Lb {
                            visible: pg.cityMsg !== ""
                            text: pg.cityMsg
                            px: 11
                            color: Theme.mute
                        }
                        Repeater {
                            model: pg.cities
                            Item {
                                required property var modelData
                                width: parent ? parent.width : 0
                                height: 38
                                Rectangle {
                                    anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                                    radius: Theme.corner(10)
                                    color: Theme.s2
                                    opacity: chov.hovered ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 140 } }
                                }
                                SetLabel {
                                    x: 24
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.label
                                    color: Theme.grey
                                }
                                HoverHandler { id: chov; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        Sounds.play("tick");
                                        Theme.state.weatherPlace = modelData;
                                        pg.cities = [];
                                        pg.cityMsg = "";
                                    }
                                }
                            }
                        }
                        Item {
                            visible: Theme.state.weatherPlace !== null
                            width: parent.width
                            height: Theme.state.weatherPlace !== null ? 44 : 0
                            SetButton {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                label: "use automatic"
                                onHit: { Sounds.play("tick"); Theme.state.weatherPlace = null; }
                            }
                        }
                    }
                    Item {
                        visible: pg.localeMsg !== ""
                        width: parent ? parent.width : 0
                        height: pg.localeMsg !== "" ? 52 : 0
                        Lb {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: parent.width - 150
                            wrapMode: Text.WordWrap
                            text: pg.localeMsg
                            px: 11
                            color: Theme.grey
                        }
                        SetButton {
                            visible: pg.prevLocale !== "" && pg.prevLocale !== pg.localeName
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            label: "revert to " + pg.prevLocale
                            onHit: pg.applyLocale(pg.prevLocale)
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 10
                SetHead { text: "time zones" }
                SetCard {
                    pad: 14
                    Rectangle {
                        width: parent ? parent.width : 0
                        height: 40
                        radius: Theme.corner(20)
                        color: Theme.s2
                        Icon { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "\u{F0349}"; font.pixelSize: 17; color: Theme.mute }
                        TextInput {
                            anchors { left: parent.left; leftMargin: 42; right: parent.right; rightMargin: 14; top: parent.top; bottom: parent.bottom }
                            verticalAlignment: TextInput.AlignVCenter
                            font { family: Theme.ui; pixelSize: 14 }
                            color: Theme.fg
                            selectionColor: Theme.s3
                            clip: true
                            onTextChanged: pg.zoneQuery = text
                            Text { visible: !parent.text; text: "search time zones"; font: parent.font; color: Theme.mute }
                        }
                    }
                    ListView {
                        width: parent ? parent.width : 0
                        height: 252
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: pg.shownZones
                        delegate: Item {
                            required property var modelData
                            readonly property bool cur: modelData === pg.tz
                            width: pg.width - 28
                            height: 38
                            Rectangle {
                                anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                                radius: Theme.corner(10)
                                color: Theme.s2
                                opacity: zhov.hovered ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 140 } }
                            }
                            Rectangle {
                                visible: cur
                                width: 8; height: 8; radius: 4
                                color: Theme.accent
                                anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                            }
                            SetLabel {
                                x: 24
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData
                                color: cur ? foreground : Theme.grey
                            }
                            HoverHandler { id: zhov; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                onTapped: {
                                    if (modelData === pg.tz) return;
                                    Sounds.play("tick");
                                    Quickshell.execDetached(["pkexec", "timedatectl", "set-timezone", modelData]);
                                    reread.restart();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
