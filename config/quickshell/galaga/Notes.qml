pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import qs.services

// notifications: new -- island at the top and a Galaga flash, history -- cards in quick settings
Singleton {
    id: root

    readonly property var list: server.trackedNotifications.values
    property var times: ({}) // id -> when it arrived: Notification has no time of its own
    property var sources: ({}) // senders seen this session, incl. ones without a .desktop (settings -> notifications lists them)
    signal arrived(var n)

    // per-app mode (settings -> notifications): all / quiet (tracked, never arrives out loud) /
    // off (not tracked at all). Precedence: off > quiet > essential and do-not-disturb > all.
    // Critical is exempt from every step, off included: the mode filters noise, not alarms --
    // an app set to off can still raise a critical notification and it arrives out loud.
    function desktopApp(entry) { return { key: "desktop:" + entry.id, name: entry.name || entry.id, icon: entry.icon }; }
    function source(n) {
        const id = (n.desktopEntry ?? "").trim().replace(/\.desktop$/i, "");
        const name = (n.appName ?? "").trim();
        if (id) {
            const entry = DesktopEntries.byId(id);
            return entry ? desktopApp(entry) : { key: "desktop:" + id, name: name || id, icon: n.appIcon ?? "" };
        }
        if (name) {
            const entry = DesktopEntries.heuristicLookup(name);
            if (entry && entry.name.toLowerCase() === name.toLowerCase()) return desktopApp(entry);
            const matches = DesktopEntries.applications.values.filter(e => e.name.toLowerCase() === name.toLowerCase());
            if (matches.length === 1) return desktopApp(matches[0]);
        }
        return { key: "name:" + name.toLowerCase(), name: name || "Unknown app", icon: n.appIcon ?? "" };
    }
    function remember(app) { if (app && !sources[app.key]) sources = Object.assign({}, sources, { [app.key]: app }); }
    function rememberMuted() {
        for (const [key, rule] of Object.entries(Theme.state.mutedNoteApps ?? ({})))
            remember({ key, name: typeof rule === "string" ? rule : rule.name, icon: "" });
    }
    function mode(key) {
        const rule = (Theme.state.mutedNoteApps ?? ({}))[key];
        const m = typeof rule === "string" ? "off" : rule?.mode;
        return m === "quiet" || m === "off" ? m : "all";
    }
    function setMode(app, m) {
        remember(app);
        const apps = Object.assign({}, Theme.state.mutedNoteApps);
        if (m === "all") delete apps[app.key];
        else apps[app.key] = { name: app.name, mode: m };
        Theme.state.mutedNoteApps = apps;
    }
    Component.onCompleted: rememberMuted()
    Connections {
        target: Theme.state
        function onMutedNoteAppsChanged() {
            root.rememberMuted();
            // a tracked notification updated by id bypasses onNotification, so an app
            // switched to off has its live ones dismissed here -- critical stays
            for (const n of root.list.slice())
                if (n.urgency !== NotificationUrgency.Critical && root.mode(root.source(n).key) === "off") n.dismiss();
        }
    }

    // progress of long tasks -- hint value (notify-send -h int:value:64 ...): the bottom Galaga strip
    readonly property var task: list.slice().reverse().find(n => n.hints?.value !== undefined
        && (mode(source(n).key) === "all" || n.urgency === NotificationUrgency.Critical)) ?? null

    // essential mode (settings -> notifications, off by default): only the picked apps arrive out loud --
    // the island, the edge flash. Everything is still tracked below, so quick settings keeps
    // the full history; the unpicked ones just arrive muted. Matching: the notification's
    // desktop-entry hint against the picked ids; senders that omit it fall back to the
    // entry whose name or icon the notification carries. Critical notifications always
    // arrive out loud, picked or not: the mode filters noise, not alarms -- without this,
    // turning the mode on with an empty list would mute the world, alarms included.
    readonly property bool essMode: Theme.state.featEssential
    function essential(n) {
        if (!root.essMode) return true;
        if (n.urgency === NotificationUrgency.Critical) return true;
        const ids = Theme.state.essentialApps;
        if (!ids.length) return false;
        if (n.desktopEntry && ids.includes(n.desktopEntry)) return true;
        return DesktopEntries.applications.values.some(a => ids.includes(a.id) && (a.name === n.appName || (!!a.icon && a.icon === n.appIcon)));
    }

    NotificationServer {
        id: server
        actionsSupported: true
        imageSupported: false // nothing reads n.image; appIcon only
        keepOnReload: false
        onNotification: n => {
            const app = root.source(n);
            root.remember(app);
            const m = root.mode(app.key), crit = n.urgency === NotificationUrgency.Critical;
            if (m === "off" && !crit) return; // dropped: no history, no unread count, no lock peek
            n.tracked = true;
            root.times = Object.assign({}, root.times, { [n.id]: Date.now() });
            if ((crit || m === "all") && (!Theme.state.dnd || crit) && root.essential(n)) {
                root.arrived(n);
                Sounds.play("notify"); // here, not at a consumer: arrived is post-gating -- dnd and essential already decided
            }
        }
    }

    function clear() { for (const n of list.slice()) n.dismiss(); }
    function ago(n, now) {
        const m = Math.floor((now - (times[n.id] ?? now)) / 60000);
        return m < 1 ? "now" : m < 60 ? `${m} min` : `${Math.floor(m / 60)} h`;
    }

    // count -- into state: the lock writes "3 notifications". The newest few ride along
    // as plain fields (state.peek): the lock is a separate process and the state file is
    // the channel it already reads the count through -- its face shows them as a summary
    onListChanged: {
        // history is capped: past 50 the oldest non-critical go, and their
        // arrival times with them
        for (const crit of [false, true]) {
            const over = list.filter(n => (n.urgency === NotificationUrgency.Critical) === crit);
            if (over.length > 50) over.slice(0, over.length - 50).forEach(n => n.dismiss());
        }
        const alive = new Set(list.map(n => String(n.id)));
        const kept = Object.fromEntries(Object.entries(times).filter(([id]) => alive.has(id)));
        if (Object.keys(kept).length !== Object.keys(times).length) times = kept;
        if (Theme.state.unread !== list.length) Theme.state.unread = list.length;
        const pk = list.slice(-3).reverse().map(n => ({ app: n.appName || "app", summary: n.summary ?? "" }));
        if (JSON.stringify(pk) !== JSON.stringify(Theme.state.peek)) Theme.state.peek = pk;
    }
}
