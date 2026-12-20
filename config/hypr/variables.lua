local scheme = require("scheme.demonshot")
local home   = os.getenv("HOME")

-- DEMONSHOT_NESTED=1 Hyprland -c .../rice/config/hypr/hyprland.lua -- nested session for debugging:
-- the system daemons are already running outside
local nested = os.getenv("DEMONSHOT_NESTED") ~= nil
-- which shell is alive (demonshot, galaga...), decided by rice: `rice switch <name>` or the Rice app.
-- Full path: hypr does not have ~/.local/bin in PATH
local rice   = home .. "/.config/quickshell/rice/rice"

return {
    ------------------
    ---- HYPRLAND ----
    ------------------

    nested                     = nested,

    -- Shell
    rice                       = rice,
    lockCmd                    = rice .. " lock", -- locks the current shell; a second one does not start

    -- Apps
    terminal                   = "kitty", -- not -1: the shared process, once it lost its GL after a sleep (AMD and Intel), whitened every new window until it was restarted; the cost is ~230 ms to open instead of ~20
    browser                    = "zen-browser",
    fileExplorer               = "thunar",
    audioSettings              = "pavucontrol",
    -- special-workspace apps (launched if the workspace is empty) and the editor. Keybinds read them on press,
    -- so put yours in user.lua: require("variables").apps.editor = "codium". Not installed -- an empty
    -- workspace opens. telegram and spotify are installed by install.sh --with
    apps                       = {
        sysmon        = "kitty --class btop -T btop btop",
        music         = "spotify-launcher",
        communication = "Telegram",
    },

    -- Touchpad
    touchpadDisableTyping      = false,
    touchpadScrollFactor       = 0.3,
    gestureFingers             = 4,
    overviewFingers            = 4, -- the desktops overview: 4 fingers up, as on Windows (gestures.lua)
    workspaceSwipeFingers      = 4, -- the Windows-style set: 4 fingers drive the desktops (gestures.lua)

    -- Blur
    blurEnabled                = true,
    blurSpecialWs              = false,
    blurPopups                 = true,
    blurInputMethods           = true,
    blurSize                   = 8,
    blurPasses                 = 2,
    blurXray                   = false,

    -- Shadow
    -- soft red glow around focus
    shadowEnabled              = true,
    shadowRange                = 10,
    shadowRenderPower          = 4,
    shadowColour               = "rgba(" .. scheme.crimson .. "20)",

    -- Gaps
    workspaceGaps              = 15,
    windowGapsIn               = 6,
    windowGapsOut              = 14,

    -- Window styling
    windowOpacity              = 1,
    windowRounding             = 0,
    windowBorderSize           = 2,
    activeWindowBorderColour   = {
        colors = { "rgb(" .. scheme.crimson .. ")", "rgb(" .. scheme.rose .. ")", "rgb(" .. scheme.crimson .. ")" },
        angle = 135,
    },
    inactiveWindowBorderColour = "rgb(" .. scheme.wine .. ")",

    -- Misc
    cursorTheme                = "Bibata-Modern-Classic",
    cursorSize                 = 23,
    sleepGestureCmd            = "systemctl suspend-then-hibernate || systemctl suspend", -- no hibernation -- regular sleep
    showDesktopCmd             = "bash $HOME/.config/hypr/scripts/show-desktop.sh", -- 4-finger swipe down: park this workspace's windows
    minimiseCmd                = "bash $HOME/.config/hypr/scripts/minimise.sh", -- THE minimise entry point: every park path runs this (scripts/minimise.sh)
    closeCmd                   = "bash $HOME/.config/hypr/scripts/close.sh", -- THE close entry point: every visible-window close runs this (scripts/close.sh, Circle Shatter)

    ------------------
    ---- KEYBINDS ----
    ------------------

    -- Workspaces
    kbMoveWinToWs              = "SUPER + ALT",
    kbMoveWinToWsGroup         = "CTRL + SUPER + ALT",
    kbGoToWs                   = "SUPER",
    kbGoToWsGroup              = "CTRL + SUPER",
    kbNextWs                   = "CTRL + SUPER + Right",
    kbPrevWs                   = "CTRL + SUPER + Left",

    -- Window Group
    kbUngroup                  = "SUPER + U",
    kbToggleGroup              = "SUPER + Comma",

    -- Window Action
    kbResizeWindow             = "SUPER + X",
    kbWindowPip                = "SUPER + ALT + backslash",
    kbPinWindow                = "SUPER + SHIFT + P", -- Super+P -- vpn panel
    kbWindowFullscreen         = "SUPER + F",
    kbWindowBorderedFullscreen = "SUPER + ALT + F",
    kbMinimiseWindow           = "SUPER + ALT + M", -- no minimise in hypr: parks the window on special:minimized
    kbMinimisedWs              = "SUPER + ALT + SHIFT + M", -- peek at the minimised windows
    kbToggleWindowFloating     = "SUPER + ALT + space",
    kbCloseWindow              = "SUPER + Q",

    -- Special workspaces toggles
    kbSpecialWs                = "SUPER + S",
    kbSystemMonitorWs          = "CTRL + SHIFT + Escape",
    kbMusicWs                  = "SUPER + M",
    kbCommunicationWs          = "SUPER + D",
    kbTodoWs                   = "SUPER + R",

    -- Apps
    kbTerminal                 = "SUPER + T",
    kbBrowser                  = "SUPER + W",
    kbEditor                   = "SUPER + SHIFT + K",
    kbFileExplorer             = "SUPER + E",

    -- Misc
    kbSession                  = "CTRL + ALT + Delete",
    kbPower                    = "SUPER + Escape",
    kbAltar                    = "SUPER + Space",
    kbLock                     = "SUPER + L",
    kbRestoreLock              = "SUPER + ALT + L",
    kbBinds                    = "SUPER + Slash", -- keybinds list (shell:binds)
    kbMirror                   = "SUPER + CTRL + M", -- webcam mirror (shell:mirror)
    kbQuickNote                = "SUPER + SHIFT + N", -- quick notes (shell:note); Super+T stays the terminal
}
