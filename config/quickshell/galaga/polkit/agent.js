.pragma library
// Pure halves of polkit/PolkitGate.qml, kept testable (tests/test_polkit.mjs).

// Registration verdict when the grace timer expires: registered is
// fine; unregistered gets one reload (the GNOME agent may have been
// slow to let go); still unregistered after that falls back -- the
// toggle reverts and polkit-gnome starts, so the session is never
// left without an agent.
function graceVerdict(registered, retried) {
    if (registered) return "ok";
    return retried ? "fallback" : "retry";
}

// The execs.lua gate, mirrored: the GNOME agent is suppressed only on
// an explicit persisted true. Missing file, unreadable, malformed, or
// any other value all start polkit-gnome.
function gnomeSuppressed(stateText) {
    return /"featPolkit"\s*:\s*true/.test(String(stateText || ""));
}

// Who the password is for, when the flow exposes it in a shape we can
// show. Anything unrecognised shows nothing rather than an object dump.
function identityName(identity) {
    if (!identity) return "";
    var candidates = [identity.name, identity.userName, identity.user, identity.id, identity];
    for (var i = 0; i < candidates.length; i++) {
        var c = candidates[i];
        if (typeof c === "string" && /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/.test(c)) return c;
    }
    return "";
}
