#!/usr/bin/env bash
# plugin-guard: the startup check for the two hyprpm plugins Galaga needs --
# hyprbars (title bars) and hyprdrag (window drag events). A Hyprland upgrade
# stales both .so files (version mismatch, a linked library's soname moves),
# and hyprpm's own state can lose a repository registration, after which
# `hyprpm update` silently skips that plugin and the stale .so fails at every
# login (seen 2026-12-22). This guard detects that at session start and, only
# then, opens a terminal that asks for the password and repairs it.
#
# Healthy boot: exits silently -- no prompt, no terminal, no reload beyond
# what execs.lua always did. The password is sudo's own prompt in that
# terminal; this script never sees or stores it. Declining (or closing the
# terminal) leaves the degraded modes Galaga already has -- no title bars,
# the shell samples drags -- and does not ask again this session.
#
# usage: plugin-guard.sh [--startup]   check, prompt if broken
#        plugin-guard.sh --repair     the repair itself (runs in the terminal)
# A manual run (no --startup) always checks; --startup asks at most once
# per session, however often the config reloads.

TITLE="Auto updating plugins to avoid issues"
REPOS=("hyprland-plugins https://github.com/hyprwm/hyprland-plugins"
       "hyprdrag https://github.com/himanshuksr0007/hyprdrag")
PLUGINS=(hyprbars hyprdrag)

# The stamp titlebars.lua/drag.lua gate their in-config load on: the
# Hyprland version both plugins were last verified loaded under. Written
# only after `loaded` passes, so a stale .so is never load-attempted at
# login -- a failed attempt is what Hyprland paints red on screen, every
# boot, until the rebuild (2026-12-22 and after).
STAMP="$HOME/.local/share/hyprpm/.galaga-built-for"
hyprland_version() { hyprctl version 2>/dev/null | sed -n 's/^Hyprland \([0-9][0-9.]*\).*/\1/p' | head -1; }
write_stamp() {
    local v
    v=$(hyprland_version)
    [ -n "$v" ] && mkdir -p "$(dirname "$STAMP")" && printf '%s\n' "$v" >"$STAMP"
}
stamp_matches() { # no stamp yet is a probe, not a mismatch
    [ -f "$STAMP" ] || return 0
    [ "$(cat "$STAMP" 2>/dev/null)" = "$(hyprland_version)" ]
}
plugin_sos() { # the .so files hyprpm actually loads: current hyprpm keeps
    # them in /var/cache/hyprpm/<user>/<repo>/<plugin>.so; the old
    # ~/.local/share layout is checked too, but a stale leftover there must
    # not be the only copy examined (2026-12-28)
    local p=$1
    ls /var/cache/hyprpm/"$USER"/*/"$p".so "$HOME"/.local/share/hyprpm/*/"$p"/"$p".so 2>/dev/null
}
libs_resolve() { # every plugin .so links only libraries that exist
    local p so
    for p in "${PLUGINS[@]}"; do
        for so in $(plugin_sos "$p"); do
            [ -f "$so" ] || continue
            ldd "$so" 2>/dev/null | grep -q "not found" && return 1
        done
    done
    return 0
}

loaded() { # both plugins in the compositor, by name
    local list p
    list=$(hyprctl plugin list 2>/dev/null) || return 1
    for p in "${PLUGINS[@]}"; do
        printf '%s\n' "$list" | grep -qi "^Plugin $p" || return 1
    done
}

# What is wrong, one reason per line; empty output and status 0 = healthy.
# No sudo, no writes: plugin list, hyprpm registration, linked libraries.
problems() {
    local p repo url list so
    loaded || echo "a plugin is not loaded"
    if ! command -v hyprpm >/dev/null; then
        echo "hyprpm is not installed"
        return 0
    fi
    list=$(hyprpm list 2>/dev/null)
    for repo in "${REPOS[@]}"; do
        read -r repo url <<<"$repo"
        printf '%s\n' "$list" | grep -q "Repository $repo" \
            || echo "the $repo repository is not registered with hyprpm"
    done
    for p in "${PLUGINS[@]}"; do
        # only a clearly-disabled plugin counts; an unparseable list is not
        # evidence, and a loaded plugin with no registration is caught above
        if printf '%s\n' "$list" | grep -A1 "Plugin $p" | grep -q "enabled: false"; then
            echo "$p is disabled in hyprpm"
        fi
        for so in $(plugin_sos "$p"); do
            [ -f "$so" ] || continue
            ldd "$so" 2>/dev/null | grep -q "not found" \
                && echo "$p.so links a library that no longer exists"
        done
    done
}

repair() {
    echo "$TITLE"
    echo
    echo "The window plugins (title bars, drag events) are broken -- usually"
    echo "a Hyprland upgrade left them built against the old version. This"
    echo "rebuilds and reloads them. It needs your password for sudo."
    echo
    printf 'Press Enter to continue, or type n to skip: '
    local answer
    read -r answer || answer=n
    case "$answer" in
        ""|y|Y|yes) ;;
        *) echo "Skipped. Title bars stay off until the plugins are fixed."; return 0 ;;
    esac
    echo
    local repo url list
    if ! command -v hyprpm >/dev/null; then
        sudo pacman -S --needed hyprpm || { echo; echo "Could not install hyprpm."; return 1; }
    fi
    list=$(hyprpm list 2>/dev/null)
    for repo in "${REPOS[@]}"; do
        read -r repo url <<<"$repo"
        if ! printf '%s\n' "$list" | grep -q "Repository $repo"; then
            hyprpm add "$url" || echo "warning: could not add $repo"
        fi
    done
    hyprpm enable hyprbars || echo "warning: could not enable hyprbars"
    hyprpm enable hyprdrag || echo "warning: could not enable hyprdrag"
    hyprpm update
    hyprpm reload
    hyprctl reload >/dev/null 2>&1
    echo
    if loaded; then
        write_stamp
        echo "Plugins updated and loaded. Title bars are back."
        return 0
    fi
    echo "The plugins still are not loaded. The output above says why;"
    echo "running this again after fixing that is safe."
    return 1
}

if [ "$1" = "--repair" ]; then
    repair
    rc=$?
    echo
    printf 'Press Enter to close: '
    read -r _ || true
    exit "$rc"
fi

# nested debug sessions share the outer session's plugins; execs.lua keeps
# the plain reload pass there and never calls this, but a manual run inside
# one must not prompt either
[ -n "$DEMONSHOT_NESTED" ] && exit 0

stamp="${XDG_RUNTIME_DIR:-/tmp}/galaga-plugin-guard-${HYPRLAND_INSTANCE_SIGNATURE:-manual}"
if [ "$1" = "--startup" ] && [ -e "$stamp" ]; then
    exit 0
fi

# the recovery execs.lua always did, first: the in-config load can refuse at
# evaluation time while a plain hyprpm reload lands the plugins fine. Only
# what survives this pass is actually broken
if ! loaded && libs_resolve && stamp_matches; then
    # only a load that can succeed: a stale .so fails inside the
    # compositor with the red on-screen errors this guard exists to stop
    hyprpm reload -n >/dev/null 2>&1
    sleep 1
    if loaded; then
        write_stamp
        # plugins in; re-run the config so title-bar keys, buttons and
        # no_bar rules land, exactly as the old inline pass did
        hyprctl reload >/dev/null 2>&1
        # registration or libraries can still be wrong underneath a loaded
        # plugin -- that is next upgrade's breakage, caught below
        [ -z "$(problems)" ] && exit 0
    fi
fi

if [ -z "$(problems)" ]; then
    # healthy: keep the stamp current so the in-config load stays gated
    # on a version that was actually verified
    loaded && write_stamp
    exit 0
fi

# broken: ask once this session, in a terminal, without blocking the login
[ "$1" = "--startup" ] && : >"$stamp"
self="$HOME/.config/hypr/scripts/plugin-guard.sh"
[ -f "$self" ] || self=$0
if command -v kitty >/dev/null; then
    kitty --class galaga-plugin-guard -T "$TITLE" bash "$self" --repair &
elif [ -n "$TERMINAL" ]; then
    "$TERMINAL" -e bash "$self" --repair &
else
    notify-send -a Galaga "$TITLE" \
        "Run: hyprpm add https://github.com/hyprwm/hyprland-plugins && hyprpm enable hyprbars && hyprpm update && hyprpm reload"
fi
exit 0
