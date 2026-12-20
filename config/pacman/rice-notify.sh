#!/bin/bash
# pacman runs this as your user after a system update (the hook comes from install.sh): says if the rice has new changes. It only tells you,
# updating stays your choice. Never fails an update: no connection, no message. yay runs pacman several times, so it checks once a minute
# a replaced running kernel first, before the stamp and the fetch: its modules are gone, so
# wifi/gpu modules can fail until a reboot. Once per boot -- yay runs pacman several times
kern=$(uname -r)
# no modules installed at all (custom/built-in kernel): nothing to reboot into, stay silent
if [ -n "$kern" ] && [ ! -d "/usr/lib/modules/$kern" ] && [ -n "$(ls /usr/lib/modules 2>/dev/null)" ]; then
    kstamp=${XDG_CACHE_HOME:-$HOME/.cache}/galaga-kernel-note
    boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
    if [ "$(cat "$kstamp" 2>/dev/null)" != "$kern $boot" ]; then
        # only say it when the stamp landed, or an unwritable cache repeats it every pacman run
        if mkdir -p "${kstamp%/*}" 2>/dev/null && printf '%s %s' "$kern" "$boot" >"$kstamp" 2>/dev/null; then
            echo "Galaga: the running kernel ($kern) has no modules on disk -- reboot into the installed kernel"
        fi
    fi
fi
stamp=${XDG_CACHE_HOME:-$HOME/.cache}/galaga-notify
if [ -n "$(find "$stamp" -mmin -1 2>/dev/null)" ]; then exit 0; fi
mkdir -p "${stamp%/*}" 2>/dev/null && : >"$stamp" 2>/dev/null
repo=$(dirname "$(dirname "$(dirname "$(readlink -f "$0")")")")
timeout 8 git -C "$repo" fetch -q 2>/dev/null || exit 0
n=$(git -C "$repo" rev-list --count 'HEAD..@{u}' 2>/dev/null) || exit 0
if [ "${n:-0}" -gt 0 ]; then echo "Galaga: $n new change(s). To get them, run: $repo/install.sh --update"; fi
exit 0
