// Regional settings' pure half (services/region.js): node tests/test_region.mjs
import fs from "fs"; import assert from "assert";
const src = fs.readFileSync(new URL("../config/quickshell/galaga/services/region.js", import.meta.url), "utf8").replace(".pragma library", "");
const R = new Function(src + "; return { coordinates, parseCoordinates, resolveLoc, placeLabel, retryDelay, forecast, cityResults, localeFromStatus, localeChoices };")();

// coordinates: validated, out-of-range and junk rejected
assert.strictEqual(R.coordinates(52.52, 13.4), "52.52,13.4");
assert.strictEqual(R.coordinates(91, 0), "");
assert.strictEqual(R.coordinates(0, -181), "");
assert.strictEqual(R.coordinates(NaN, 0), "");
assert.strictEqual(R.coordinates("52", 13), ""); // strings are not a stored place
assert.strictEqual(R.parseCoordinates(" 52.52 , 13.40 "), "52.52,13.4");
assert.strictEqual(R.parseCoordinates("52.52"), "");
assert.strictEqual(R.parseCoordinates(""), "");
assert.strictEqual(R.parseCoordinates(null), "");

// precedence: manual > env > IP; a bad stored place falls through
const place = { label: "Berlin, Germany", lat: 52.52, lon: 13.4 };
assert.deepStrictEqual(R.resolveLoc(place, "1,2", "3,4"), { loc: "52.52,13.4", source: "manual" });
assert.deepStrictEqual(R.resolveLoc(null, "1,2", "3,4"), { loc: "1,2", source: "env" });
assert.deepStrictEqual(R.resolveLoc(null, "junk", "3,4"), { loc: "3,4", source: "ip" });
assert.deepStrictEqual(R.resolveLoc({ label: "x", lat: 999, lon: 0 }, "", "3,4"), { loc: "3,4", source: "ip" });
assert.deepStrictEqual(R.resolveLoc(null, "", ""), { loc: "", source: "" });
assert.strictEqual(R.placeLabel(place, "", ""), "Berlin, Germany");
assert.strictEqual(R.placeLabel(null, "1,2", ""), "environment · 1,2");
assert.strictEqual(R.placeLabel(null, "", "3,4"), "automatic · 3,4");
assert.strictEqual(R.placeLabel(null, "", ""), "automatic");

// retry backoff 2/5/15/30, capped
assert.deepStrictEqual([0, 1, 2, 3, 4, 99].map(R.retryDelay),
    [120000, 300000, 900000, 1800000, 1800000, 1800000]);

// forecast: shape, noon dates, sunrise/sunset corrected by utc offset
const j = {
    utc_offset_seconds: 19800, // UTC+5:30
    current: { temperature_2m: 30, apparent_temperature: 32, weather_code: 1, wind_speed_10m: 3,
        wind_direction_10m: 90, wind_gusts_10m: 5, relative_humidity_2m: 40, surface_pressure: 1008,
        precipitation_probability: 10, is_day: 1 },
    daily: { time: ["2026-12-21", "2026-12-22"], weather_code: [1, 61],
        temperature_2m_max: [31, 28], temperature_2m_min: [18, 17],
        sunrise: ["2026-12-21T07:00", "2026-12-22T07:01"],
        sunset: ["2026-12-21T17:40", "2026-12-22T17:41"],
        precipitation_probability_max: [10, 80] }
};
const f = R.forecast(j);
assert.strictEqual(f.now.temp, 30);
assert.strictEqual(f.now.day, true);
assert.strictEqual(f.days.length, 2);
assert.strictEqual(f.days[1].date.getDate(), 22); // calendar date survives any local zone
assert.strictEqual(f.days[1].rain, 80);
// 07:00 at UTC+5:30 is 01:30 UTC
assert.strictEqual(f.sun.rise.toISOString(), "2026-12-21T01:30:00.000Z");
assert.strictEqual(f.sun.set.toISOString(), "2026-12-21T12:10:00.000Z");
assert.strictEqual(R.forecast(null), null);
assert.strictEqual(R.forecast({ current: {}, daily: { time: [] } }), null);
assert.strictEqual(R.forecast({}), null);

// city search: labels deduped, invalid coordinates dropped
assert.deepStrictEqual(R.cityResults({ results: [
    { name: "Berlin", admin1: "Berlin", country: "Germany", latitude: 52.52, longitude: 13.4 },
    { name: "Nowhere", latitude: 999, longitude: 0 },
    { name: "Pune", admin1: "Maharashtra", country: "India", latitude: 18.52, longitude: 73.86 }
] }), [
    { label: "Berlin, Germany", lat: 52.52, lon: 13.4 },
    { label: "Pune, Maharashtra, India", lat: 18.52, lon: 73.86 }
]);
assert.deepStrictEqual(R.cityResults({}), []);
assert.deepStrictEqual(R.cityResults(null), []);

// locale: status parse + generated-only choices
assert.strictEqual(R.localeFromStatus("System Locale: LANG=en_IN.UTF-8\n    VC Keymap: us\n"), "en_IN.UTF-8");
assert.strictEqual(R.localeFromStatus("System Locale: LANG=C.UTF-8"), "C.UTF-8");
assert.strictEqual(R.localeFromStatus("no locale here"), "");
assert.deepStrictEqual(R.localeChoices("C.UTF-8\nen_IN.UTF-8\n\n hi_IN.UTF-8 \n"),
    ["C.UTF-8", "en_IN.UTF-8", "hi_IN.UTF-8"]);

console.log("region ok");
