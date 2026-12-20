pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs
import "region.js" as Region

// open-meteo weather every 30 min. Location, in order: the place picked in
// settings -> general (Theme.state.weatherPlace, null = automatic),
// DEMONSHOT_LATLON="52.52,13.40", otherwise by IP (ipinfo.io). Changing the
// place clears the old sky and refetches; a fetch is tagged with its
// location, so a late reply for the old place is dropped, never shown.
Singleton {
    id: root

    readonly property var place: Theme.state.weatherPlace
    readonly property string envLoc: Quickshell.env("DEMONSHOT_LATLON") ?? ""
    property string detectedLoc: ""
    readonly property var resolved: Region.resolveLoc(place, envLoc, detectedLoc)
    readonly property string loc: resolved.loc
    readonly property string manualLoc: resolved.source === "manual" ? loc : ""
    property var now: null     // { temp, feels, code, wind, windDir, gusts, humidity, pressure, rain, day }
    property var days: []      // [{ date, code, max, min, rain }]
    property var sun: null     // { rise, set } -- Date today, at the place
    readonly property bool ok: now !== null
    property int retryStep: 0
    property bool _booting: true

    readonly property var names: ({ 0: "clear", 1: "mostly clear", 2: "cloudy", 3: "overcast", 45: "fog", 48: "fog",
        51: "drizzle", 53: "drizzle", 55: "drizzle", 56: "ice drizzle", 57: "ice drizzle", 61: "rain", 63: "rain", 65: "heavy rain",
        66: "ice rain", 67: "ice rain", 71: "snow", 73: "snow", 75: "heavy snow", 77: "snow grains", 80: "showers", 81: "showers",
        82: "storm showers", 85: "snow showers", 86: "snow showers", 95: "thunder", 96: "thunder", 99: "thunder" })

    function glyph(code, day) {
        if (code <= 1) return day === false ? "\u{F0594}" : "\u{F0599}";
        if (code === 2) return "\u{F0595}";
        if (code === 3) return "\u{F0590}";
        if (code < 50) return "\u{F0591}";
        if (code >= 95) return "\u{F0593}";
        if (code >= 71 && code <= 77 || code === 85 || code === 86) return "\u{F0598}";
        return "\u{F0597}";
    }
    function name(code) { return names[code] ?? "omens"; }
    function coordinates(lat, lon) { return Region.coordinates(lat, lon); }

    function scheduleRetry() {
        retry.interval = Region.retryDelay(retryStep);
        retryStep++;
        retry.restart();
    }

    // location by IP -- from refresh(): there may be no network at startup,
    // then retry with backoff, like the weather itself
    Process {
        id: where
        property bool gotLoc: false
        property bool exited: false
        property bool streamDone: false
        command: ["curl", "-sf", "--max-time", "10", "https://ipinfo.io/loc"]
        function finish() {
            if (exited && streamDone && !gotLoc && !root.loc) root.scheduleRetry();
        }
        onStarted: { gotLoc = false; exited = false; streamDone = false; }
        onExited: { exited = true; finish(); }
        stdout: StdioCollector {
            onStreamFinished: {
                const c = Region.parseCoordinates(text);
                if (c) {
                    where.gotLoc = true;
                    root.detectedLoc = c;
                }
                where.streamDone = true;
                where.finish();
            }
        }
    }

    // open-meteo can be overloaded -- then retry with backoff (2, 5, 15, 30 min)
    function refresh() {
        if (!loc) {
            if (!where.running) where.running = true;
            return;
        }
        if (fetch.running && fetch.location === loc) return;
        const parts = loc.split(",").map(encodeURIComponent);
        fetch.location = loc;
        fetch.exec(["curl", "-sf", "--max-time", "15",
            `https://api.open-meteo.com/v1/forecast?latitude=${parts[0]}&longitude=${parts[1]}`
            + "&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,relative_humidity_2m,surface_pressure,precipitation_probability,is_day"
            + "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max"
            + "&wind_speed_unit=ms&timezone=auto&forecast_days=5"]);
    }

    Timer { id: retry; interval: 120000; onTriggered: root.refresh() }

    Process {
        id: fetch
        property string location: ""
        onExited: code => {
            if (location !== root.loc) Qt.callLater(root.refresh);
            else if (code !== 0) root.scheduleRetry();
        }
        stdout: StdioCollector {
            onStreamFinished: {
                // stale reply for a place that is no longer picked: drop it
                if (fetch.location !== root.loc || !text.trim()) return;
                let j;
                try { j = JSON.parse(text); } catch (e) { root.scheduleRetry(); return; }
                const f = Region.forecast(j);
                if (!f) { root.scheduleRetry(); return; }
                root.retryStep = 0;
                retry.stop();
                root.now = f.now;
                root.days = f.days;
                root.sun = f.sun;
            }
        }
    }

    onLocChanged: {
        if (_booting) return;
        now = null;
        days = [];
        sun = null;
        retryStep = 0;
        retry.stop();
        Qt.callLater(refresh);
    }
    Component.onCompleted: {
        _booting = false;
        refresh();
    }

    Timer {
        interval: 30 * 60 * 1000
        running: root.loc !== ""
        repeat: true
        onTriggered: root.refresh()
    }
}
