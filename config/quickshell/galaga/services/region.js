.pragma library

// regional settings' pure half (services/Weather, app/GeneralPage):
// weather-place precedence and validation, the forecast shape, city
// search results, and locale parsing. No I/O here; tests/test_region.mjs

function coordinates(lat, lon) {
    return Number.isFinite(lat) && Number.isFinite(lon)
        && Math.abs(lat) <= 90 && Math.abs(lon) <= 180
        ? lat + "," + lon : "";
}

function parseCoordinates(value) {
    if (!value) return "";
    const parts = String(value).trim().split(",");
    if (parts.length !== 2) return "";
    return coordinates(Number(parts[0].trim()), Number(parts[1].trim()));
}

// manual place (settings) > DEMONSHOT_LATLON > IP lookup. A stored place
// with bad coordinates falls through instead of breaking the weather.
function resolveLoc(place, env, detected) {
    const manual = place ? coordinates(place.lat, place.lon) : "";
    if (manual) return { loc: manual, source: "manual" };
    const fromEnv = parseCoordinates(env);
    if (fromEnv) return { loc: fromEnv, source: "env" };
    const fromIp = parseCoordinates(detected);
    if (fromIp) return { loc: fromIp, source: "ip" };
    return { loc: "", source: "" };
}

function placeLabel(place, env, detected) {
    const r = resolveLoc(place, env, detected);
    if (r.source === "manual") return place.label || r.loc;
    if (r.source === "env") return "environment · " + r.loc;
    if (r.source === "ip") return "automatic · " + r.loc;
    return "automatic";
}

// retry backoff after a failed fetch or location lookup: 2, 5, 15, 30 min
function retryDelay(step) {
    const delays = [120000, 300000, 900000, 1800000];
    return delays[Math.min(Math.max(step, 0), delays.length - 1)];
}

// open-meteo forecast -> { now, days, sun } or null when the reply is not
// a forecast. Daily times are the place's local strings: noon keeps the
// calendar date in every timezone, and sunrise/sunset are corrected by
// utc_offset_seconds so they are real instants, not wall-clock readings
// in the system timezone.
function forecast(j) {
    const c = j && j.current, d = j && j.daily;
    if (!c || !d || !d.time || !d.time.length) return null;
    const offset = (Number(j.utc_offset_seconds) || 0) * 1000;
    const rise = Date.parse(d.sunrise && d.sunrise[0] + "Z") - offset;
    const set = Date.parse(d.sunset && d.sunset[0] + "Z") - offset;
    return {
        now: { temp: c.temperature_2m, feels: c.apparent_temperature, code: c.weather_code,
            wind: c.wind_speed_10m, windDir: c.wind_direction_10m, gusts: c.wind_gusts_10m,
            humidity: c.relative_humidity_2m, pressure: c.surface_pressure,
            rain: c.precipitation_probability, day: c.is_day === 1 },
        days: d.time.map((t, i) => ({ date: new Date(t + "T12:00:00"), code: d.weather_code[i],
            max: d.temperature_2m_max[i], min: d.temperature_2m_min[i],
            rain: d.precipitation_probability_max[i] })),
        sun: rise < set ? { rise: new Date(rise), set: new Date(set) } : null
    };
}

// geocoding search reply -> [{ label, lat, lon }], invalid places dropped
function cityResults(j) {
    const results = (j && j.results) || [];
    const out = [];
    for (const p of results) {
        if (!coordinates(p.latitude, p.longitude)) continue;
        const parts = [];
        for (const part of [p.name, p.admin1, p.country])
            if (part && !parts.includes(part)) parts.push(part);
        out.push({ label: parts.join(", "), lat: p.latitude, lon: p.longitude });
    }
    return out;
}

// localectl status -> the LANG= value, "" when absent
function localeFromStatus(text) {
    const m = /\bLANG=([^\s]+)/.exec(text || "");
    return m ? m[1] : "";
}

// localectl list-locales -> the generated locales, the only safe choices:
// picking one that is not generated must never be offered
function localeChoices(text) {
    return String(text || "").split(/\r?\n/).map(s => s.trim()).filter(Boolean);
}
