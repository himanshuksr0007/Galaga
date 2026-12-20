#!/usr/bin/env bash
# close: THE entry point for closing a visible window in this rice. Every
# Galaga-initiated close of an on-screen window comes through here -- the
# red title-bar button (hyprland/titlebars.lua), Super+Q (keybinds.lua
# kbCloseWindow), and Alt+F4's window branch (scripts/altf4.sh).
#
# Before closing, the window is offered to the galaga shell
# (shatter/Shatter.qml) for the Circle Shatter effect: it snapshots the
# window's pixels, shows the ghost, and dispatches the close itself (with
# its own fallback timer, so the close lands even if the snapshot fails).
# ANY other outcome -- galaga not the running shell, the effect off in
# settings (settings -> features -> circle shatter), a shell too old to
# have the handler, qs missing, the window already minimised -- and this
# script dispatches the plain close, exactly as the rice always did.
# Closing never depends on the effect. The close sound is not this
# script's business: the shell watches the toplevel disappear and plays
# it, unchanged, whichever way the window closed.
#
# usage: close.sh [address]     (no address: the active window)

addr=$1
if [ -n "$addr" ]; then
    win=$(hyprctl clients -j 2>/dev/null | jq -c --arg a "$addr" 'map(select(.address == $a)) | .[0] // empty')
else
    win=$(hyprctl activewindow -j 2>/dev/null | jq -c 'select(.address) // empty')
fi
[ -n "$win" ] || exit 0
addr=$(printf '%s' "$win" | jq -r '.address')

# already minimised: an already-parked window closes plainly, no effect --
# and no IPC round trip for a window that is not even visible
if [ "$(printf '%s' "$win" | jq -r '.workspace.name // empty')" != "special:minimized" ]; then
    # the request the shell needs: address, geometry at close time (global
    # logical px, the space grim -g works in), the monitor NAME, and the
    # class/workspace from this fresh hyprctl read -- the shell's own
    # lastIpcObject snapshot lags on class and goes stale on workspace,
    # so eligibility trusts these first (shatter/Shatter.qml declineReason)
    monid=$(printf '%s' "$win" | jq -r '.monitor // -1')
    mon=$(hyprctl monitors -j 2>/dev/null | jq -r --argjson id "$monid" 'map(select(.id == $id)) | .[0].name // empty')
    req=$(printf '%s' "$win" | jq -c --arg m "$mon" '{ address: .address, at: .at, size: .size, monitor: $m, cls: (.class // ""), initialClass: (.initialClass // ""), ws: .workspace }')
    ans=$(timeout 2 qs -p "$HOME/.config/quickshell/galaga" ipc call shatter close "$req" 2>/dev/null | tr -d '[:space:]')
    [ "$ans" = "go" ] && exit 0
fi

hyprctl dispatch "hl.dsp.window.close({ window = \"address:$addr\" })" >/dev/null 2>&1
