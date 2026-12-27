local vars = require("variables")
local fn   = require("hyprland.functions")

hl.on("hyprland.start", function()
    -- Plugins first (hyprpm): titlebars.lua and drag.lua load their plugins
    -- in-config during evaluation and verify them; when that check fails (the
    -- load refused at evaluation time), titlebars and rules register NOTHING
    -- plugin-shaped, so this pass is what brings the plugins in: hyprpm loads
    -- them, and the config reload right behind it -- same exec, so the order
    -- is guaranteed -- re-runs the config with the plugins in and every key,
    -- button and no_bar rule lands, error-free. It is also the recovery
    -- path after a Hyprland upgrade, once `hyprpm update` has rebuilt the
    -- .so files. It runs ONLY when the compositor says a plugin is not
    -- loaded: on a normal boot the in-config loads already landed them, and
    -- an unconditional pass announced the plugin load on screen and re-ran
    -- the whole config again for nothing. First, so even the fallback lands
    -- before anything visual.
    -- The guard runs that same pass, then goes further: a Hyprland upgrade
    -- stales the .so files and hyprpm can lose a repository registration
    -- (after which update silently skips the plugin), neither of which a
    -- reload fixes. When the plugins are still broken after the reload
    -- pass, it opens a terminal -- "Auto updating plugins to avoid
    -- issues" -- that asks for the password and repairs them, at most once
    -- a session. Healthy boot: it exits silently. Async, so the password
    -- prompt never blocks the login. A nested session shares the outer
    -- plugins, so it keeps the plain reload pass and never prompts
    if vars.nested then
        hl.exec_cmd("sh -c 'l=$(hyprctl plugin list); echo \"$l\" | grep -qi hyprbars && echo \"$l\" | grep -qi hyprdrag || { hyprpm reload -n; hyprctl reload; }'")
    else
        hl.exec_cmd("bash " .. os.getenv("HOME") .. "/.config/hypr/scripts/plugin-guard.sh --startup")
    end

    -- Shell: whichever one is selected in rice
    hl.exec_cmd(vars.rice .. " start")

    -- in a nested session the system daemons are already running outside
    if vars.nested then return end

    -- hand the session environment to systemd --user and D-Bus, so apps
    -- they activate come up Wayland like the ones Hyprland starts itself.
    -- The values are env.lua's, fallbacks and all; after the nested guard,
    -- so a debug session never overwrites the outer session's environment
    hl.exec_cmd(
        "dbus-update-activation-environment --systemd "
        .. "WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XDG_SESSION_DESKTOP "
        .. "QT_QPA_PLATFORMTHEME QT_QPA_PLATFORM QT_WAYLAND_DISABLE_WINDOWDECORATION QT_AUTO_SCREEN_SCALE_FACTOR "
        .. "GDK_BACKEND SDL_VIDEODRIVER CLUTTER_BACKEND ELECTRON_OZONE_PLATFORM_HINT "
        .. "_JAVA_AWT_WM_NONREPARENTING XCURSOR_THEME XCURSOR_SIZE"
    )

    -- Keyring and auth. polkit-gnome is the prompt unless Galaga's own
    -- agent is switched on (settings -> features, featPolkit in the
    -- persisted state): only an explicit true suppresses it, and any
    -- read or parse failure starts it, so the session always has an
    -- agent. The shell agent falls back the same way if it cannot
    -- register (polkit/PolkitGate.qml)
    -- Keyring daemon lifecycle: pam_gnome_keyring (install.sh keyring_pam,
    -- wired into the active login manager's PAM) starts the daemon during
    -- the PAM session and unlocks the login keyring with the login
    -- password; a systemd user service and D-Bus Secret Service activation
    -- can also start it. The daemon is a singleton on its control socket,
    -- so this --start attaches to the running one and completes its
    -- initialisation -- it never creates a second daemon. Kept for logins
    -- without the PAM step, where nothing else starts it and apps would
    -- prompt per secret; there it starts locked, which is the prompt the
    -- PAM wiring exists to remove.
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
    local galaga_polkit = false
    do
        local state_home = os.getenv("XDG_STATE_HOME")
        if not state_home or state_home == "" then
            state_home = (os.getenv("HOME") or "") .. "/.local/state"
        end
        local f = io.open(state_home .. "/rice/galaga.json", "r")
        if f then
            local text = f:read("*a") or ""
            f:close()
            galaga_polkit = text:find('"featPolkit"%s*:%s*true') ~= nil
        end
    end
    if not galaga_polkit then
        hl.exec_cmd("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")
    end

    -- Clipboard history
    hl.exec_cmd("wl-paste --type text --watch cliphist -max-items 100 store")
    hl.exec_cmd("wl-paste --type image --watch cliphist -max-items 100 store")

    -- Drives mount by themselves (udiskie on udisks2). A shell restart can leave the last one
    -- running -- kill our own first (AMM021's dedupe)
    hl.exec_cmd([[sh -c 'command -v udiskie >/dev/null || exit 0; pkill -x -u "$(id -u)" udiskie; exec udiskie -a -n -T']])

    -- Cloudflare WARP's tray applet, when the warp extra installed the client
    -- (install.sh; the warp-svc daemon is enabled there). Same guard and dedupe
    -- as udiskie: no binary -- no-op; a restart must not stack two tray icons.
    -- This start is the only one: install.sh masks the package's own user
    -- service (its Restart kept resurrecting the window after it was closed)
    -- and hides its xdg autostart, so a killed client stays dead for the session.
    -- It waits for the shell's tray first (up to 10 s): started before a
    -- StatusNotifier host exists, the applet opens its main window on the
    -- desktop instead of sitting in the tray (seen at login, 2026-11-11).
    -- xcb is the platform the user verified this Qt app runs on here
    hl.exec_cmd([[sh -c 'command -v warp-taskbar >/dev/null || exit 0; pkill -x -u "$(id -u)" warp-taskbar; for i in $(seq 1 50); do busctl --user status org.kde.StatusNotifierWatcher >/dev/null 2>&1 && break; sleep 0.2; done; exec env QT_QPA_PLATFORM=xcb warp-taskbar']])

    -- Auto delete trash 30 days old
    hl.exec_cmd("trash-empty 30")

    -- Cursors
    hl.exec_cmd("hyprctl setcursor " .. vars.cursorTheme .. " " .. vars.cursorSize)
    hl.exec_cmd("gsettings set org.gnome.desktop.interface cursor-theme " .. vars.cursorTheme)
    hl.exec_cmd("gsettings set org.gnome.desktop.interface cursor-size " .. vars.cursorSize)

    -- Location provider
    hl.exec_cmd("/usr/lib/geoclue-2.0/demos/agent")

    -- Forward bluetooth media commands to MPRIS
    hl.exec_cmd("mpris-proxy")

    -- hypridle starts the shell (Rules.idle): timings from house rules -> ~/.config/demonshot/hypridle.conf
end)

-- Resizer listener: Bitwarden floats centred at a fixed size, picture-in-picture
-- floats at a quarter of the screen. One check for both events, and the title tests
-- run first: window.title fires on every title change of every window, so the
-- dispatcher tables (and the PiP geometry, which queries the monitor) are built
-- only for a title that actually matches. The tests mirror fn.resizer's own --
-- a plain find for Bitwarden, a pattern find for PiP
local function resizerCheck(win)
    if not (win and win.title) then return end
    if string.find(win.title, "Bitwarden", 1, true) then
        fn.resizer(win, "Bitwarden", 20, 54, {
            hl.dsp.window.float({ action = "on", window = win }),
            hl.dsp.window.center({ window = win }),
        }, true)
    end
    if string.find(win.title, "Picture[- ]in[- ][Pp]icture", 1, false) then
        fn.resizer(win, "Picture[- ]in[- ][Pp]icture", 0, 0, fn.move_actions(win) or {}, false)
    end
end

hl.on("window.title", resizerCheck)
hl.on("window.open", resizerCheck)
