local vars = require("variables")

local function wsaction(action, range, i)
    return function()
        local activews = hl.get_active_workspace()
        if activews then
            local id = activews.id
            local s  = (i - 1) * 10 + (id % 10)
            local t  = math.floor((id - 1) / 10) * 10 + i
            local z  = (range == "group") and s or t

            if action == "move" then
                return hl.dispatch(hl.dsp.window.move({ workspace = z }))
            else
                return hl.dispatch(hl.dsp.focus({ workspace = z }))
            end
        end
    end
end

local function resize_by_screen(x, y)
    local screen = hl.get_active_monitor()
    if screen and type(screen.width) == "number" and type(screen.height) == "number" then
        if not (x == 0 and y == 0) then
            local w = (x and x > 0) and math.floor(screen.width * x / 100) or screen.width
            local h = (y and y > 0) and math.floor(screen.height * y / 100) or screen.height
            return { x = w, y = h, relative = false }
        end
    end
end

local function resize_active_window(x, y)
    local win = hl.get_active_window()
    if win and win.size then
        local w = (win.size.x * (x / 100)) or 800
        local h = (win.size.y * (y / 100)) or 600

        return { x = w, y = h, relative = true }
    end
end

local function resizer(window, pattern, x_percent, y_percent, actions, exact)
    if (window and window.title) and string.find(window.title, pattern, 1, exact) then
        local disp = (type(actions) == "table") and actions or { actions }
        for _, x in ipairs(disp) do
            hl.dispatch(x)
        end

        hl.dispatch(hl.dsp.window.resize(resize_by_screen(x_percent, y_percent)))
        hl.dispatch(hl.dsp.window.set_prop({ prop = "keep_aspect_ratio", value = "true" }))
    end
end

local function move_actions(win)
    local screen = hl.get_active_monitor()

    if screen and screen.width and screen.height and win and win.size then
        local monitor_height = screen.height / screen.scale
        local monitor_width  = screen.width / screen.scale

        local scale_factor   = (monitor_height / 4) / win.size.y

        local target_width   = win.size.x * scale_factor
        local target_height  = win.size.y * scale_factor

        local x_resize       = math.floor(math.max(200, target_width))
        local y_resize       = math.floor(math.max(150, target_height))

        local offset         = math.min(monitor_width, monitor_height) * 0.03

        local move_x         = math.floor(screen.x + monitor_width - x_resize - offset)
        local move_y         = math.floor(screen.y + monitor_height - y_resize - offset)

        return {
            hl.dsp.window.resize({ x = x_resize, y = y_resize, window = win }),
            hl.dsp.window.move({ x = move_x, y = move_y, relative = false, window = win }),
        }
    end
end

-- Minimise: Hyprland has no minimise, so the window is parked on the hidden
-- special:minimized workspace. Every park path converges on scripts/minimise.sh
-- (vars.minimiseCmd): it offers the window to the galaga shell first, which warps
-- it into the deck's minimised section (the genie effect) and dispatches the park
-- itself -- and when the shell does not take it, the script parks directly with
-- the same dispatch this function used to run. The white title-bar button runs
-- the same script (hyprland/titlebars.lua).
local function minimise_active()
    hl.exec_cmd(vars.minimiseCmd)
end

-- Close: every Galaga-initiated close of a visible window converges on
-- scripts/close.sh (vars.closeCmd): it offers the window to the galaga
-- shell first, which snapshots it and shatters the ghost (Circle Shatter)
-- while dispatching the close itself -- and when the shell does not take
-- it, the script dispatches the plain close. The red title-bar button and
-- Alt+F4's window branch run the same script.
local function close_active()
    hl.exec_cmd(vars.closeCmd)
end

-- peek at the minimised windows; restore one by focusing it there and moving it out
-- (CTRL + SUPER + SHIFT + down moves it to the current workspace, or any move bind)
local function toggle_minimised()
    hl.dispatch(hl.dsp.workspace.toggle_special("minimized"))
end

-- default apps (settings -> apps): the picked desktop id per role lives in
-- $XDG_STATE_HOME/rice/galaga-apps/<role> (empty or missing -- use the Hyprland
-- config command, "/system" -- follow the system default). Read at press time,
-- so a change needs no Hyprland reload. Launch order: the helper by desktop id
-- (it knows Terminal=true apps), gtk-launch if present, then the config command
-- (user.lua over variables.lua, as before). Nothing picked -- exactly the old
-- command runs. sysmon and music are not roles: their commands carry arguments
-- a desktop id cannot express, so they stay user.lua-only.
local function app_state_dir()
    local state = os.getenv("XDG_STATE_HOME")
    local home = os.getenv("HOME") or ""
    return ((state and state ~= "") and state or home .. "/.local/state") .. "/rice/galaga-apps/"
end
local function system_apps_helper()
    local cfg = os.getenv("XDG_CONFIG_HOME")
    local home = os.getenv("HOME") or ""
    return ((cfg and cfg ~= "") and cfg or home .. "/.config") .. "/quickshell/galaga/app/system-apps.py"
end
local function shell_arg(value)
    return "'" .. value:gsub("'", "'\\''") .. "'"
end
local function launch_app(role, fallback)
    local file = io.open(app_state_dir() .. role, "r")
    local id
    if file then
        id = file:read("*l")
        file:close()
    end
    if id then id = id:match("^%s*(.-)%s*$") end
    if id and id ~= "" and not id:find("[\n/]") or id == "/system" then
        local helper = "python3 " .. shell_arg(system_apps_helper())
        local command
        if id == "/system" then
            command = helper .. " launch " .. shell_arg(role)
        else
            local desktop = id:match("%.desktop$") and id or id .. ".desktop"
            command = helper .. " launch-id " .. shell_arg(id)
                .. " || gtk-launch -- " .. shell_arg(desktop)
        end
        hl.exec_cmd(fallback and (command .. " || (" .. fallback .. ")") or command)
    elseif fallback then
        hl.exec_cmd(fallback)
    end
end

-- special ws: open/close, and if it is empty, launch its app (caelestia toggle
-- replacement). communication and todo follow the default-apps pick above;
-- the rest launch vars.apps[name] as before. We read apps on keypress, not at
-- load: user.lua loads after the keybinds and changes them there
local function toggle_special(name)
    return function()
        local empty = true
        for _, ws in ipairs(hl.get_workspaces()) do
            if ws.name == "special:" .. name and ws.windows > 0 then empty = false end
        end
        -- show first, launch after: hypr opens the window where focus was at launch time,
        -- and in the reverse order it would hide the workspace as soon as the window appears
        hl.dispatch(hl.dsp.workspace.toggle_special(name))
        if empty then
            if name == "communication" or name == "todo" then
                launch_app(name, vars.apps[name])
            elseif vars.apps[name] then
                hl.exec_cmd(vars.apps[name])
            end
        end
    end
end

-- gpu-screen-recorder screen capture: the same keybind again -- stop.
-- The start runs under the same wrapper shape as the shell's recorder
-- (Sys.launchRecording): "Recording." only once the recorder survives a
-- moment, then saved/failed from its exit code after it finalises the
-- file -- so stopping with the keybind still reports through the wrapper
-- that started it, and a cancelled region pick notifies nothing
local function record(region, sound)
    return function()
        local mon = hl.get_active_monitor()
        local snd = sound and " -a default_output" or ""
        local function wrap(args)
            return 'd="$(xdg-user-dir VIDEOS)"; mkdir -p "$d"; err="${XDG_RUNTIME_DIR:-/tmp}/galaga-rec.err"; : >"$err"; '
                .. '(trap - INT; exec gpu-screen-recorder ' .. args .. snd
                .. ' -o "$d/rec-$(date +%F_%H-%M-%S).mp4") 2>"$err" & pid=$!; '
                .. 'sleep 0.8; kill -0 $pid 2>/dev/null && notify-send -a Galaga "Recording." "ctrl+alt+r -- stop"; '
                .. 'wait $pid; rc=$?; '
                .. 'if [ $rc -eq 0 ]; then notify-send -a Galaga "Recording saved." ""; '
                .. 'else notify-send -a Galaga "Recording failed." "$(tail -3 "$err" | tail -c 300)"; fi'
        end
        if region then
            -- stop first, pick after: a cancelled slurp starts nothing, and
            -- stopping never opens the picker on the way
            hl.exec_cmd("pkill -INT -f '^gpu-screen-recorder( |$)' || { sel=$(slurp -f %wx%h+%x+%y); [ -n \"$sel\" ] && { "
                .. wrap('-w region -region "$sel"') .. "; }; }")
        else
            hl.exec_cmd("pkill -INT -f '^gpu-screen-recorder( |$)' || { "
                .. wrap("-w " .. (mon and mon.name or "screen")) .. "; }")
        end
    end
end

-- float toggle that lands centred at a sane size: leave fullscreen first,
-- float, shrink to at most 960x620 (75% of the monitor, logical pixels),
-- centre. Toggling off unfloats; Hyprland retiles. A window already
-- smaller than the cap keeps its size -- this never grows one
local function toggle_floating_centered()
    local win = hl.get_active_window()
    if not win then return end
    if win.floating then
        hl.dispatch(hl.dsp.window.float({ action = "off" }))
        return
    end
    if win.fullscreen == true or (type(win.fullscreen) == "number" and win.fullscreen ~= 0) then
        hl.dispatch(hl.dsp.window.fullscreen({ mode = "none" }))
    end
    hl.dispatch(hl.dsp.window.float({ action = "on" }))
    local screen = hl.get_active_monitor()
    local scale = (screen and type(screen.scale) == "number" and screen.scale > 0) and screen.scale or 1
    local mon_w = (screen and type(screen.width) == "number") and (screen.width / scale) or 1920
    local mon_h = (screen and type(screen.height) == "number") and (screen.height / scale) or 1080
    local target_w = math.min(960, mon_w * 0.75)
    local target_h = math.min(620, mon_h * 0.75)
    if win.size and type(win.size.x) == "number" and win.size.x > 0 then target_w = math.min(target_w, win.size.x) end
    if win.size and type(win.size.y) == "number" and win.size.y > 0 then target_h = math.min(target_h, win.size.y) end
    hl.dispatch(hl.dsp.window.resize({ x = math.floor(target_w), y = math.floor(target_h), relative = false }))
    hl.dispatch(hl.dsp.window.center())
end

return {
    launch_app           = launch_app,
    toggle_special       = toggle_special,
    minimise_active      = minimise_active,
    close_active         = close_active,
    toggle_minimised     = toggle_minimised,
    record               = record,
    resizer              = resizer,
    resize_by_screen     = resize_by_screen,
    resize_active_window = resize_active_window,
    wsaction             = wsaction,
    move_actions         = move_actions,
    toggle_floating_centered = toggle_floating_centered,
}
