// Polkit takeover/fallback logic: node tests/test_polkit.mjs
import fs from "fs"; import assert from "assert";
const src = fs.readFileSync(new URL("../config/quickshell/galaga/polkit/agent.js", import.meta.url), "utf8").replace(".pragma library", "");
const A = new Function(src + "; return { graceVerdict, gnomeSuppressed, identityName };")();

// registration grace: ok / one retry / fallback (never no agent)
assert.strictEqual(A.graceVerdict(true, false), "ok");
assert.strictEqual(A.graceVerdict(true, true), "ok");
assert.strictEqual(A.graceVerdict(false, false), "retry");
assert.strictEqual(A.graceVerdict(false, true), "fallback");

// execs.lua gate: only an explicit persisted true suppresses polkit-gnome
assert.strictEqual(A.gnomeSuppressed('{"featPolkit": true}'), true);
assert.strictEqual(A.gnomeSuppressed('{"featPolkit":true}'), true);
assert.strictEqual(A.gnomeSuppressed('{"featPolkit": false}'), false);
assert.strictEqual(A.gnomeSuppressed('{"featPolkit": "true"}'), false);
assert.strictEqual(A.gnomeSuppressed("{}"), false);
assert.strictEqual(A.gnomeSuppressed(""), false);
assert.strictEqual(A.gnomeSuppressed(null), false);
assert.strictEqual(A.gnomeSuppressed("not json at all"), false);

// identity display: only shapes we can show verbatim
assert.strictEqual(A.identityName("himanshur"), "himanshur");
assert.strictEqual(A.identityName({ name: "root" }), "root");
assert.strictEqual(A.identityName({ userName: "admin-1" }), "admin-1");
assert.strictEqual(A.identityName(null), "");
assert.strictEqual(A.identityName({}), "");
assert.strictEqual(A.identityName("PolkitIdentity(0x1234)"), "");

// wiring: default off, loaded only while on, gnome returns on off,
// execs.lua parse failure starts gnome, dialog shows the message
const theme = fs.readFileSync(new URL("../config/quickshell/galaga/Theme.qml", import.meta.url), "utf8");
const shell = fs.readFileSync(new URL("../config/quickshell/galaga/shell.qml", import.meta.url), "utf8");
const gate = fs.readFileSync(new URL("../config/quickshell/galaga/polkit/PolkitGate.qml", import.meta.url), "utf8");
const execs = fs.readFileSync(new URL("../config/hypr/hyprland/execs.lua", import.meta.url), "utf8");
assert.ok(/featPolkit: false/.test(theme));
assert.ok(shell.includes("LazyLoader { active: Theme.state.featPolkit; PolkitGate {} }"));
assert.ok(shell.includes("polkit-gnome-authentication-agent-1"));
assert.ok(execs.includes('text:find(\'"featPolkit"%s*:%s*true\')'));
assert.ok(execs.includes("if not galaga_polkit then"));
assert.ok(gate.includes("root.flow?.message"));
assert.ok(gate.includes("root.flow?.inputPrompt"));
assert.ok(gate.includes("root.flow?.supplementaryMessage"));
assert.ok(!gate.includes("fingerprintConfigured") && !gate.includes("loadPamConfig")); // no dead fingerprint mode
console.log("polkit ok");
