import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.components
import qs.services

// apps: default apps first (shortcuts -- what the keybinds open, system -- the
// XDG/MIME defaults other apps follow), then what pacman and flatpak say is
// installed, with sizes, and a working
// uninstall for both. Removal is pacman -Rns behind pkexec (it refuses when
// something needs the package -- that refusal is the safety net, and its
// output is shown verbatim) or flatpak uninstall, which handles its own
// permission prompt. The flatpak section exists only when flatpak does.
Item {
    id: pg

    property bool active: false
    property var pkgs: []
    property var pendingPkgs: []
    property var flats: []
    property var haveFlat: null
    property bool flatsLoaded: false
    property bool pkgsLoaded: false
    property string query: ""
    property string pendingName: ""
    property string actOut: ""
    property string actErr: ""
    property string resultText: ""
    property var resultOk: null

    // ---- default apps ----
    // shortcuts: a desktop id per role in $XDG_STATE_HOME/rice/galaga-apps/<role>,
    // read by hyprland/functions.lua launch_app at press time. Empty/missing --
    // the Hyprland config command (user.lua over variables.lua), "/system" --
    // follow the system default. Nothing picked changes nothing.
    // system: app/system-apps.py (Gio) reads and sets the MIME defaults; if it
    // cannot run (no python-gobject), the system scope does not render at all.
    property int scope: 0 // 0 shortcuts, 1 system
    property var picks: ({})
    property var sysRoles: ({})
    property var sysOk: null // null -- not probed yet, false -- helper cannot run
    property string sysMsg: ""
    property string pickRole: ""
    property string pickQuery: ""
    property var deskApps: []
    readonly property string helper: Quickshell.shellPath("app/system-apps.py")
    readonly property string picksDir: Theme.riceState + "/galaga-apps"
    readonly property var shortcutRoles: [
        { id: "browser", label: "browser", sub: "Super+W", system: true },
        { id: "files", label: "files", sub: "Super+E", system: true },
        { id: "editor", label: "editor", sub: "Super+Shift+K", system: true },
        { id: "terminal", label: "terminal", sub: "Super+T", system: false },
        { id: "audio", label: "audio mixer", sub: "Ctrl+Alt+V", system: false },
        { id: "communication", label: "communication", sub: "Super+D", system: false },
        { id: "todo", label: "todo", sub: "Super+R", system: false }
    ]
    readonly property var systemRoles: [
        { id: "browser", label: "browser", sub: "web links and pages" },
        { id: "files", label: "files", sub: "folders" },
        { id: "editor", label: "text editor", sub: "plain text" },
        { id: "mail", label: "mail", sub: "mailto links" },
        { id: "pdf", label: "pdf", sub: "pdf documents" },
        { id: "images", label: "images", sub: "jpeg, png, gif, webp" },
        { id: "video", label: "video", sub: "mp4, mkv, webm" },
        { id: "mediaAudio", label: "audio", sub: "mp3, flac, wav" }
    ]
    readonly property var roles: scope === 1 ? systemRoles : shortcutRoles

    function pickName(id) {
        if (!id) return "Hyprland config";
        if (id === "/system") return "system default";
        const a = deskApps.find(e => e.id === id);
        return a ? a.name : id;
    }
    function roleValue(role) {
        if (scope === 0) return pickName(picks[role.id] || "");
        const r = sysRoles[role.id];
        if (!r || !r.primary) return "none";
        return r.primary.name + (r.mixed ? " · mixed" : "");
    }
    function roleChoices(role) {
        const q = pickQuery.trim().toLowerCase();
        let list;
        if (scope === 0) {
            list = [{ id: "", name: "use Hyprland config" }];
            if (role.system) list.push({ id: "/system", name: "follow system default" });
            list = list.concat(deskApps);
        } else {
            list = (sysRoles[role.id]?.choices ?? []).slice()
                .sort((a, b) => a.name.localeCompare(b.name));
        }
        return q ? list.filter(a => a.name.toLowerCase().includes(q) || a.id.toLowerCase().includes(q)) : list;
    }
    function roleIsCurrent(role, choice) {
        if (scope === 0) return (picks[role.id] || "") === choice.id;
        return (sysRoles[role.id]?.primary?.id ?? "") === choice.id;
    }
    function choose(role, choice) {
        if (!choice || /[\n\r]/.test(choice.id)) return;
        Sounds.play("tick");
        if (scope === 0) {
            if (choice.id !== "/system" && choice.id.includes("/")) return;
            Quickshell.execDetached(["sh", "-c",
                'mkdir -p "$1" && printf %s "$3" > "$1/$2"', "sh", picksDir, role.id, choice.id]);
            const next = Object.assign({}, picks);
            next[role.id] = choice.id;
            picks = next;
        } else if (!sysSetProc.running) {
            sysMsg = "";
            sysSetProc.exec(["python3", helper, "set", role.id, choice.id]);
        }
    }
    function refreshDefaults() {
        if (!picksProc.running) picksProc.running = true;
        if (!sysProc.running) sysProc.running = true;
    }
    function sysDone(text) {
        try {
            const o = JSON.parse(text);
            sysRoles = o.roles || {};
            sysMsg = o.error || "";
            sysOk = true;
        } catch (e) {
            sysOk = false;
            if (scope === 1) { scope = 0; pickRole = ""; }
        }
    }
    Process {
        id: picksProc
        command: ["sh", "-c",
            'd=$1; shift; for r in "$@"; do v=$(cat "$d/$r" 2>/dev/null); printf "%s\t%s\n" "$r" "$v"; done',
            "sh", pg.picksDir].concat(pg.shortcutRoles.map(r => r.id))
        stdout: StdioCollector {
            onStreamFinished: {
                const next = {};
                for (const ln of text.split("\n")) {
                    const i = ln.indexOf("\t");
                    if (i > 0) next[ln.slice(0, i)] = ln.slice(i + 1).trim();
                }
                pg.picks = next;
            }
        }
    }
    Process {
        id: sysProc
        command: ["python3", pg.helper, "read"]
        stdout: StdioCollector { onStreamFinished: pg.sysDone(text) }
        onExited: code => { if (code !== 0) { pg.sysOk = false; if (pg.scope === 1) { pg.scope = 0; pg.pickRole = ""; } } }
    }
    Process {
        id: sysSetProc
        stdout: StdioCollector { onStreamFinished: pg.sysDone(text) }
        onExited: code => { if (code !== 0) pg.sysMsg = "couldn't save all system defaults."; }
    }
    // DesktopEntries trickles in at startup: build once it settles, and only
    // while this page is the one showing (settings pages stay instantiated)
    Timer {
        id: deskT
        interval: 300
        onTriggered: pg.deskApps = DesktopEntries.applications.values
            .filter(e => !e.noDisplay && e.id && !/[\n\r]/.test(e.id))
            .map(e => ({ id: e.id, name: e.name }))
            .sort((a, b) => a.name.localeCompare(b.name))
    }
    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { if (pg.active) deskT.restart(); }
    }

    readonly property var shownPkgs: pkgs.filter(p => !query || p.name.toLowerCase().includes(query))
    readonly property var shownFlats: flats.filter(f => !query || f.name.toLowerCase().includes(query) || f.id.toLowerCase().includes(query))

    opacity: active ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: Theme.t; easing { type: Easing.Bezier; bezierCurve: Theme.glide } } }
    transform: Translate { y: (1 - pg.opacity) * 12 }

    function human(b) {
        if (b >= 1073741824) return (b / 1073741824).toFixed(2) + " GB";
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB";
        if (b >= 1024) return Math.round(b / 1024) + " KB";
        return b + " B";
    }
    function sumBytes(list) { let s = 0; for (const p of list) s += p.bytes || 0; return s; }
    function countsText() {
        let t = pkgs.length + (pkgs.length === 1 ? " package" : " packages");
        if (haveFlat === true) t += " · " + flats.length + (flats.length === 1 ? " flatpak" : " flatpaks");
        const total = sumBytes(pkgs) + sumBytes(flats);
        if (total > 0) t += " · " + human(total) + " installed";
        return t;
    }
    function sizeBytes(v) {
        const m = /^([\d.]+)\s*([KMGT]iB|B)$/.exec(String(v).trim());
        if (!m) return 0;
        const mult = { "B": 1, "KiB": 1024, "MiB": 1048576, "GiB": 1073741824, "TiB": 1099511627776 };
        return parseFloat(m[1]) * (mult[m[2]] || 1);
    }
    function flatBytes(v) {
        const m = /^([\d.]+)\s*([KMGT]B|B)$/.exec(String(v).trim());
        if (!m) return 0;
        const mult = { "B": 1, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12 };
        return parseFloat(m[1]) * (mult[m[2]] || 1);
    }

    function removePkg(p) {
        if (act.running) return;
        pg.pendingName = p.name; pg.resultOk = null; pg.actOut = ""; pg.actErr = "";
        act.exec(["pkexec", "pacman", "-Rns", "--noconfirm", p.name]);
    }
    function removeFlat(f) {
        if (act.running) return;
        pg.pendingName = f.name; pg.resultOk = null; pg.actOut = ""; pg.actErr = "";
        act.exec(["flatpak", "uninstall", "-y", f.id]);
    }
    function actDone(code) {
        pg.resultOk = code === 0;
        const all = (pg.actOut + "\n" + pg.actErr).split("\n").filter(s => s.trim());
        pg.resultText = all.slice(-10).join("\n");
        pg.refresh();
    }

    function refresh() {
        if (!qeProc.running && !qiProc.running) qeProc.running = true;
        if (haveFlat === null && !fvProc.running) fvProc.running = true;
        else if (haveFlat === true && !flProc.running) flProc.running = true;
    }
    onActiveChanged: if (active) { refresh(); refreshDefaults(); deskT.restart(); }

    Process {
        id: qeProc
        command: ["pacman", "-Qe"]
        stdout: StdioCollector { onStreamFinished: pg.parseQe(text) }
    }
    function parseQe(text) {
        const rows = [];
        for (const ln of text.split("\n")) {
            if (!ln.trim()) continue;
            const f = ln.trim().split(/\s+/);
            rows.push({ name: f[0], ver: f.slice(1).join(" "), bytes: 0 });
        }
        if (!rows.length) { pg.pkgs = []; pg.pkgsLoaded = true; return; }
        qiProc.exec(["pacman", "-Qi"].concat(rows.map(r => r.name)));
        pg.pendingPkgs = rows;
    }
    Process {
        id: qiProc
        stdout: StdioCollector { onStreamFinished: pg.parseQi(text) }
    }
    function parseQi(text) {
        const map = {};
        for (const block of text.split(/\n\s*\n/)) {
            let name = "", size = 0;
            for (const ln of block.split("\n")) {
                const i = ln.indexOf(" : ");
                if (i < 0) continue;
                const k = ln.slice(0, i).trim(), v = ln.slice(i + 3).trim();
                if (k === "Name") name = v;
                else if (k === "Installed Size") size = pg.sizeBytes(v);
            }
            if (name) map[name] = size;
        }
        const rows = pg.pendingPkgs;
        for (const r of rows) r.bytes = map[r.name] || 0;
        rows.sort((a, b) => a.name.localeCompare(b.name));
        pg.pkgs = rows;
        pg.pkgsLoaded = true;
    }
    Process {
        id: fvProc
        command: ["sh", "-c", "command -v flatpak"]
        stdout: StdioCollector { onStreamFinished: pg.flatDetected(text) }
    }
    function flatDetected(text) {
        pg.haveFlat = text.trim() !== "";
        if (pg.haveFlat && !flProc.running) flProc.running = true;
    }
    Process {
        id: flProc
        command: ["flatpak", "list", "--app", "--columns=application,name,version,size"]
        stdout: StdioCollector { onStreamFinished: pg.parseFlats(text) }
    }
    function parseFlats(text) {
        const rows = [];
        for (const ln of text.split("\n")) {
            if (!ln.trim()) continue;
            let f = ln.split("\t");
            if (f.length < 4) {
                const m = /^(\S+)\s+(.+?)\s+(\S+)\s+([\d.]+\s*[KMGT]B)$/.exec(ln.trim());
                if (!m) continue;
                f = [m[1], m[2], m[3], m[4]];
            }
            rows.push({ id: f[0].trim(), name: f[1].trim(), ver: f[2].trim(),
                        size: f[3].trim(), bytes: pg.flatBytes(f[3]) });
        }
        rows.sort((a, b) => a.name.localeCompare(b.name));
        pg.flats = rows;
        pg.flatsLoaded = true;
    }
    Process {
        id: act
        stdout: StdioCollector { onStreamFinished: pg.actOut = text }
        stderr: StdioCollector { onStreamFinished: pg.actErr = text }
        onExited: code => pg.actDone(code)
    }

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
                SetHead { text: "default apps" }
                SetCard {
                    SetPick {
                        label: "applies to"
                        opts: pg.sysOk === true ? ["shortcuts", "system"] : ["shortcuts"]
                        cur: pg.scope
                        seg: 110
                        onPicked: i => { pg.scope = i; pg.pickRole = ""; pg.pickQuery = ""; }
                    }
                    Lb {
                        width: parent ? parent.width : 0
                        wrapMode: Text.WordWrap
                        px: 10.5
                        color: Theme.mute
                        text: pg.scope === 0
                            ? "what the keybinds open. no pick — the Hyprland config command runs, as before."
                            : "what other apps open links and files with."
                    }
                    Item { width: 1; height: 10 }
                    Repeater {
                        model: pg.roles
                        Column {
                            id: rrow
                            required property var modelData
                            required property int index
                            readonly property bool open: pg.pickRole === modelData.id
                            width: parent.width
                            SetRow {
                                label: modelData.label
                                sub: modelData.sub
                                value: pg.roleValue(modelData)
                                chevron: true
                                clickable: true
                                divider: !rrow.open
                                onHit: { pg.pickRole = rrow.open ? "" : modelData.id; pg.pickQuery = ""; }
                            }
                            Column {
                                visible: rrow.open
                                width: parent.width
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
                                        onTextChanged: if (rrow.open) pg.pickQuery = text
                                        Text { visible: !parent.text; text: "search apps"; font: parent.font; color: Theme.mute }
                                    }
                                }
                                Lb {
                                    visible: pg.roleChoices(modelData).length === 0
                                    text: pg.scope === 1 ? "no app can open every type in this group" : "no apps match"
                                    px: 11
                                    color: Theme.mute
                                }
                                ListView {
                                    width: parent.width
                                    height: Math.min(252, pg.roleChoices(modelData).length * 38)
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: pg.roleChoices(modelData)
                                    delegate: Item {
                                        required property var modelData
                                        readonly property bool cur: pg.roleIsCurrent(rrow.modelData, modelData)
                                        width: parent ? parent.width : 0
                                        height: 38
                                        Rectangle {
                                            anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                                            radius: Theme.corner(10)
                                            color: Theme.s2
                                            opacity: chov.hovered ? 1 : 0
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
                                            text: modelData.name
                                            color: cur ? foreground : Theme.grey
                                        }
                                        Lb {
                                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                            text: modelData.id
                                            px: 10
                                            color: Theme.mute
                                        }
                                        HoverHandler { id: chov; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: pg.choose(rrow.modelData, modelData) }
                                    }
                                }
                                Item { width: 1; height: 8 }
                                Rectangle { width: parent.width; height: 1; color: Theme.s2 }
                            }
                        }
                    }
                    Lb {
                        visible: pg.sysMsg !== ""
                        width: parent ? parent.width : 0
                        wrapMode: Text.WordWrap
                        text: pg.sysMsg
                        px: 11
                        color: Theme.red
                    }
                }
            }

            Item {
                width: parent.width
                height: 30
                SetHead { anchors { left: parent.left; verticalCenter: parent.verticalCenter } text: "installed" }
                Lb {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: pg.countsText()
                    px: 11
                    color: Theme.mute
                }
            }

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
                        onTextChanged: pg.query = text.trim().toLowerCase()
                        Text { visible: !parent.text; text: "search packages and flatpaks"; font: parent.font; color: Theme.mute }
                    }
                }
            }

            Column {
                visible: pg.resultOk !== null
                width: parent.width
                spacing: 10
                SetHead { text: "last removal" }
                SetCard {
                    SetRow {
                        label: pg.resultOk ? pg.pendingName + " removed" : "couldn't remove " + pg.pendingName
                        sub: pg.resultOk ? "the list below is already refreshed" : "the output says why"
                        divider: pg.resultText !== ""
                        SetButton { label: "dismiss"; onHit: pg.resultOk = null }
                    }
                    Text {
                        visible: pg.resultText !== ""
                        width: parent ? parent.width : 0
                        text: pg.resultText
                        font { family: Theme.mono; pixelSize: 11 }
                        color: Theme.grey
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 10
                SetHead { text: "packages" }
                SetCard {
                    Lb { visible: !pg.pkgsLoaded; text: "reading packages…" }
                    Lb { visible: pg.pkgsLoaded && !pg.shownPkgs.length; text: pg.query ? "no packages match" : "no packages found" }
                    Repeater {
                        model: pg.shownPkgs
                        Column {
                            id: prow
                            required property var modelData
                            required property int index
                            property bool arm: false
                            width: parent.width
                            SetRow {
                                label: modelData.name
                                sub: "version " + modelData.ver
                                value: modelData.bytes > 0 ? pg.human(modelData.bytes) : ""
                                divider: true
                                SetButton {
                                    label: "remove"
                                    danger: true
                                    enabled: !act.running
                                    opacity: act.running ? 0.4 : 1
                                    onHit: prow.arm = true
                                }
                            }
                            Item {
                                visible: prow.arm
                                width: parent ? parent.width : 0
                                height: prow.arm ? 104 : 0
                                Column {
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: 8
                                    SetLabel {
                                        text: "remove " + modelData.name + "?"
                                    }
                                    Lb {
                                        width: parent.width
                                        wrapMode: Text.WordWrap
                                        text: "if another package needs it, pacman refuses and says so — nothing breaks silently"
                                        px: 10.5
                                        color: Theme.mute
                                    }
                                    Row {
                                        anchors.right: parent.right
                                        spacing: 10
                                        SetButton { label: "cancel"; onHit: prow.arm = false }
                                        SetButton {
                                            label: "remove"
                                            danger: true
                                            onHit: { prow.arm = false; pg.removePkg(modelData); }
                                        }
                                    }
                                }
                                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.s2 }
                            }
                        }
                    }
                }
            }

            Column {
                visible: pg.haveFlat === true
                width: parent.width
                spacing: 10
                SetHead { text: "flatpak" }
                SetCard {
                    Lb { visible: !pg.flatsLoaded; text: "reading flatpaks…" }
                    Lb { visible: pg.flatsLoaded && !pg.shownFlats.length; text: pg.query ? "no flatpaks match" : "no flatpaks installed" }
                    Repeater {
                        model: pg.shownFlats
                        Column {
                            id: frow
                            required property var modelData
                            required property int index
                            property bool arm: false
                            width: parent.width
                            SetRow {
                                label: modelData.name
                                sub: modelData.id + (modelData.ver ? " · " + modelData.ver : "")
                                value: modelData.size
                                divider: true
                                SetButton {
                                    label: "remove"
                                    danger: true
                                    enabled: !act.running
                                    opacity: act.running ? 0.4 : 1
                                    onHit: frow.arm = true
                                }
                            }
                            Item {
                                visible: frow.arm
                                width: parent ? parent.width : 0
                                height: frow.arm ? 104 : 0
                                Column {
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: 8
                                    SetLabel {
                                        text: "remove " + modelData.name + "?"
                                    }
                                    Lb {
                                        width: parent.width
                                        wrapMode: Text.WordWrap
                                        text: "the app and its data go; system-wide flatpaks ask for your password on their own"
                                        px: 10.5
                                        color: Theme.mute
                                    }
                                    Row {
                                        anchors.right: parent.right
                                        spacing: 10
                                        SetButton { label: "cancel"; onHit: frow.arm = false }
                                        SetButton {
                                            label: "remove"
                                            danger: true
                                            onHit: { frow.arm = false; pg.removeFlat(modelData); }
                                        }
                                    }
                                }
                                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.s2 }
                            }
                        }
                    }
                }
            }
        }
    }
}
