<div align="center">

<img src="assets/title.svg" width="760" alt="Galaga: a Nothing OS rice for Hyprland + Quickshell">

Fork of [glyph-rice](https://github.com/Nebelung-cloud/glyph-rice) (check [Credits](#credits))

<br>

![Galaga desktop](screenshots/desktop.jpg)

**Home.** The dot clock, the greeting, and a bento of live widgets — weather, CPU, RAM,
the player, system stats — all drawn in dots. The bar rides the top edge (left works too):
workspaces, clock, tray, battery.

![Galaga desktop, light](screenshots/home-light.jpg)

**Home, in light.** The same dots, inverted — by hand, or on a schedule (Prefs → LOOK).

</div>

<div align="center"><img src="assets/divider-dots.svg" width="720" alt=""></div>

<h2 align="center">The tour</h2>

![Calendar and focus timer](screenshots/calendar.jpg)

**Cal.** Click the clock: a calendar and the focus timer — 15 / 25 / 45 / 60, a ring that
drains as it runs, in the bar too.

![The deck](screenshots/deck.jpg)

**Deck** (`Super` `Space`, or the bottom edge). Every section live: clock, weather and
forecast, CPU / memory / GPU rings with the process table and a per-core grid, network
rates, the player — and, last, the minimised section your parked windows wait in.

![Genie minimise and restore](screenshots/genie.gif)

**Genie.** Minimise is not real in Hyprland, so the rice fakes it beautifully: the white
title-bar button (or `Super` `Alt` `M`) parks the window on a hidden workspace, and the
shell warps a snapshot of it — the Windows genie deformation, neck bent toward the
minimised section wherever in the deck order that section sits — down and out past
the bottom edge of the screen. Click the parked row and the snapshot rises back
from the bottom and un-deforms into the window, which stays parked and hidden
until the warp completes and only then reappears. Every park path runs one entry point, `hypr/scripts/minimise.sh`; if the shell
is down, the park is a plain park. Off, per piece, in Prefs → FEATURES.

**Circle Shatter.** Closing a visible window — the red title-bar button,
`Super` `Q`, `Alt` `F4` — disperses its snapshot as a grid of circular
particles, each carrying its own piece of the window, flying outward and
fading. Every such close runs one entry point, `hypr/scripts/close.sh`; if
the shell is down or the effect is off, the close is a plain close.
Minimised and background windows close plainly, as they always did.

![Quick settings](screenshots/quick.jpg)

**Quick** (`Super` `A`, or the bar's toggles). Wi-Fi and Bluetooth pills, the mode
toggles, brightness and volume, the power modes — and the player, with the track that
is actually playing.

![Launcher](screenshots/launcher.jpg)

**Launcher** (`Super`). Apps, run, windows, calculator, styles and tray in one search —
and the query is understood first: maths is answered, units converted, `kill <app>`
closes that app's windows, files from home join the results.

| | |
|:---:|:---:|
| ![Desktops overview](screenshots/desktops.jpg) **Desktops** — every occupied desktop as a card, its windows mapped; pick one to go there (`Super` `Tab`, 4-finger swipe up) | ![Clipboard history](screenshots/clip.jpg) **Clip** — clipboard history with dotted previews (`Super` `V`) |

![Lock screen](screenshots/lock.jpg)

*(A photo of the screen, clicked on a phone and edited by Gemini to remove the
glare — the lock cannot screenshot itself.)*

**Lock** (`Super` `L`). The dot clock over your wallpaper, the player on the face —
title, cover, play / skip — your photo in the dot ring if you set one, the password
pill, and power at the corner: sleep, reboot, power off on F10 / F11 / F12 (the
destructive two arm on the first press). The boot greeter wears the same face.

<div align="center"><img src="assets/divider.svg" width="720" alt=""></div>

<h2 align="center">Bar menus</h2>

The tray icons open their own menus — no external applets, everything is the shell.

| | |
|:---:|:---:|
| ![Wi-Fi menu](screenshots/menu-wifi.jpg) **Wi-Fi** — networks, personal hotspot, join hidden | ![Bluetooth menu](screenshots/menu-bluetooth.jpg) **Bluetooth** — paired and new devices, battery where reported |
| ![Sound menu](screenshots/menu-sound.jpg) **Sound** — the dotted volume slider, every output | ![Sound device page](screenshots/sound-device.jpg) **A device's page** — its own volume, codec, battery; the system EQ rides along |

<div align="center"><img src="assets/divider.svg" width="720" alt=""></div>

<h2 align="center">Device settings</h2>

Each menu's settings button opens its full page — the menus are for the quick reach,
these are for everything else.

![Wi-Fi settings](screenshots/devices-wifi.jpg)

**Wi-Fi.** Hotspot name and password, known and other networks, the card's facts
(driver, IP, MAC), restart Wi-Fi or NetworkManager, forget everything saved.

![Bluetooth settings](screenshots/devices-bluetooth.jpg)

**Bluetooth.** Connect / forget per device, discoverable, the adapter's facts, reset
the adapter, restart the service, remove all devices.

![Sound settings](screenshots/devices-sound.jpg)

**Sound.** Master volume and mute, every output with its own page a click away.

<div align="center"><img src="assets/divider.svg" width="720" alt=""></div>

<h2 align="center">Settings</h2>

Prefs (`Super` `I`) is one window with a page per part of the rice — everything
below is live: change it and the shell follows, no restart, no config files.

| | |
|:---:|:---:|
| ![Prefs home](screenshots/prefs-home.jpg) **HOME** — the home screen's bento: which cells, how big | ![Prefs bar](screenshots/prefs-bar.jpg) **BAR** — the tray's parts and their order, the edge it rides |
| ![Prefs style](screenshots/prefs-style.jpg) **STYLE** — colour from Nothing, the wallpaper, or a palette; light / dark / auto | ![Prefs audio](screenshots/prefs-audio.jpg) **AUDIO** — every output and input, sound kinds, the system EQ |
| ![Prefs features](screenshots/prefs-features.jpg) **FEATURES** — one switch per feature; off is fully off | ![Prefs desktops](screenshots/prefs-desktops.jpg) **DESKTOPS** — a name and a wallpaper per workspace |

![A window in the rice](screenshots/window.jpg)

**Windows.** Every window gets the same three discs, top-left — close (red), minimise
(white), maximise (black); glyphs appear on hover, unfocused discs go grey, the title
sits centred in Doto. Apps that draw their own buttons (GTK, Firefox, Zen) keep theirs.

<div align="center"><img src="assets/divider-matrix.svg" width="720" alt=""></div>

<h2 align="center">What's inside</h2>

| | | |
|---|---|:---:|
| **Bar** | launcher, workspaces, clock, tray | |
| **Home** | clock, greeting, widgets (cava as a round Glyph Matrix), dot grid | |
| **Galaga** | screen edges as OSD: volume, brightness, mic mute, notifications, progress | |
| **Launcher** | apps, commands, windows, calculator, conversions, files, tray apps | `Super` |
| **Quick** | quick settings, game mode, media, notifications | `Super` `A` |
| **Deck** | dashboard from the bottom edge | `Super` `Space` |
| **Desktops** | overview of every desktop that has windows | `Super` `Tab` / 4-finger swipe up |
| **Exposé** | every window on this desktop, as cards | `Super` `` ` `` |
| **Prefs** | settings, bar and home layout | `Super` `I` |
| **Shot** | screenshots, editor, recording, grab-text and QR modes (`shell:shotScreen` / `shotWindow` / `shotRecord` open straight in a mode) | `Print` |
| **Clip** | clipboard history | `Super` `V` |
| **Binds** | searchable keybinds list | `Super` `/` |
| **Share** | clipboard to the LAN via LocalSend | `Super` `Ctrl` `S` |
| **Charms** | emoji, kaomoji, symbols | `Super` `.` |
| **Walls** | wallpapers as dots — or vivid, in their own colours | `Super` `Shift` `W` |
| **VPN** | Clash Verge panel | `Super` `P` |
| **Cal** | calendar, focus timer | click the clock |
| **Buds** | Nothing / CMF earbuds: battery, ANC | |
| **Power** | power menu | `Super` `Esc` |
| **Lock** | lock screen — media, notification peek, power (F10 / F11 / F12) | `Super` `L` |
| **Greeter** | boot login: the lock's face on greetd | `install.sh --greeter` |
| **Rice** | shell switcher, if Demon's Shot is installed too | `rice switch <name>` |


<div align="center"><img src="assets/divider.svg" width="720" alt=""></div>

<h2 align="center">Install</h2>

```sh
git clone https://github.com/himanshuksr0007/Galaga ~/.local/share/galaga
~/.local/share/galaga/install.sh
```

Something broken? `install.sh --report` prints system, network and lock details for a
bug report — no passwords or network names, safe to paste.

The title-bar and drag plugins (hyprbars, hyprdrag) are built by hyprpm against
your Hyprland, so an upgrade can stale them. At login a guard checks them; only
if they are actually broken does it open a terminal — "Auto updating plugins to
avoid issues" — that asks for your password and rebuilds them. A healthy login
never sees it, and skipping it just leaves title bars off until you fix them.

<div align="center"><img src="assets/divider.svg" width="720" alt=""></div>

<h2 align="center">Features, briefly</h2>

Every feature has its own switch in **Prefs → FEATURES**. Off means off — the surface
does not render and the behaviour does not run.

- **Reactive galaga edges** — while music plays the right edge strip is a VU meter (the
  home matrix's cava, shared); the bottom strip fills with the battery while charging.
  The meter stands down while any window is fullscreen, so it never dances over a video.
- **Exposé** — `Super` + `` ` `` tiles this desktop's windows as cards; click focuses,
  right-click closes.
- **Lock media + summary** — the session lock carries the player and the newest two
  notification summaries. The greeter shares the face but has no session, so its face
  stays plain.
- **Essential notifications** — only picked apps raise a tile and the edge flash; the
  rest arrive silently into history. Critical always gets through.
- **Launcher smarts** — the query is understood first: `qalc` answers maths, a built-in
  table converts units (no currency — no honest rate source), `kill <app>` closes an
  app's windows, files from home join the results.
- **Focus timer in the bar** — the clock panel's timer as a bar ring with presets.
- **Theme auto** — light / dark on your own schedule (Prefs → LOOK; defaults
  07:00 → 19:00), or by hand from STYLE and quick settings.
- **Named desktops** — a name and a wallpaper per workspace (Prefs → DESKTOPS), shown
  on the overview cards, crossfading on switch.
- **Shot text + QR** — two more shot modes: OCR a region to the clipboard, scan a QR
  or barcode into a link (tesseract, zbar).
- **Synced lyrics** — off by default; while on, the deck's media section shows the
  current line from LRCLIB, and track names go to lrclib.net only while the deck is
  open. Nothing is cached on disk.
- **Galaga polkit agent** — off by default: `polkit-gnome` is the authentication
  prompt, and it stays installed as the fallback. Switching the agent on in
  settings → features replaces that prompt with Galaga's own, which always shows
  what is being authorised. If it cannot register, the switch turns itself back
  off and the GNOME prompt returns; switching it off by hand does the same. While
  it is on, a shell crash leaves no prompt until the shell respawns and
  re-registers — requests in that window are denied, never waved through — so
  turn it off before switching shells.
- **Profile picture** — Prefs → LOOK → photo: a path field with a live preview (the
  toolkit has no file dialog; the field is the honest version). The lock shows it
  round-clipped inside the dot ring; `./install.sh --greeter` syncs it to the boot face.
- **Power modes** — eco / balanced / max are power-profiles-daemon's own profiles
  (`powerprofilesctl get` always agrees); **ultra** adds the shell's layer: lowest
  refresh rate, animations, blur and shadows off. Ultra can also take over by itself
  on battery (Prefs → POWER, off by default). install.sh won't enable the daemon over
  tuned or tlp — it prints what switching takes.
- **Shell performance** — Prefs → POWER sets how often the shell samples system
  stats (2 / 4 / 8 s) and checks for recording (3 / 6 / 12 s). Lite stands the
  visualisers down. Airplane mode follows rfkill events. External brightness
  refreshes when Quick opens and has a one-minute backstop on DDC monitors.
  RunCat alone samples aggregate CPU. The Deck performance section and Task
  Manager performance page request detailed data while open. Media position ticks only
  while the Home progress bar or Deck media section is in use.
- **Power from the lock** — sleep, reboot, power off on the lock face, as chips with
  their keys (F10 / F11 / F12); the destructive two arm on the first press.
- **Sounds** — the shell's own quiet voice, synthesized (no samples): panel pops,
  volume ticks, a notification chime, the screenshot shutter, charger notes, the
  lock pair. Kinds and volume in Prefs → AUDIO.

**The small things.** Per-screen shell (Prefs → DISPLAY): every monitor carries its
own bar, home, widgets and wallpaper, keyed by the monitor's *model*, so a dock or a
different cable changes nothing. Corners: one dial (Prefs → WINDOWS) scales every
panel's radius. A hi-res wheel steps exactly once per notch everywhere. The home cat
tile plays any gif dropped into `~/Pictures/Gifs`. And other people's text — Wi-Fi
names, device names, notification titles, track names — renders as plain text
everywhere: Qt would otherwise treat it as HTML, and a neighbour's network name
could make your shell fetch a URL of their choosing.

<div align="center"><img src="assets/divider.svg" width="720" alt=""></div>

<h2 align="center">Gestures</h2>

Windows-style, on the compositor's own engine — left/right tracks your fingers 1:1:

| Gesture | |
|---|---|
| **4 fingers left / right** | previous / next desktop, finger-following |
| **4 fingers down** | show desktop: every window parks into the deck's minimised section |
| **4 fingers up** | the desktops overview — one card per occupied desktop, its windows mapped in their real layout; pick a card to go there. Also `Super` `Tab` |


<div align="center"><img src="assets/divider.svg" width="720" alt=""></div>

<h2 align="center">Dependencies</h2>

| | |
|---|---|
| **Shell** | `quickshell` (Qt 6.9+) · `hyprland` 0.56+ · `hypridle` · `hyprsunset` · `xdg-desktop-portal-hyprland` · `jq` · `curl` · `python3` · `libqalculate` |
| **System** | `networkmanager` · `bluez` · `pipewire` · `pipewire-pulse` · `pipewire-alsa` · `wireplumber` · `upower` · `power-profiles-daemon` · `brightnessctl` · `libnotify` · `playerctl` · `polkit-gnome` · `gnome-keyring` · `geoclue` |
| **Capture** | `grim` · `slurp` · `imagemagick` · `libvips` · `gpu-screen-recorder` · `cliphist` · `wl-clipboard` |
| **Terminal** | `kitty` · `fish` · `starship` · `fastfetch` · `btop` · `cava` · `eza` · `zoxide` · `direnv` |
| **Look** | `papirus-icon-theme` · `adw-gtk-theme` · JetBrains Mono Nerd Font · `noto-fonts-emoji` (Emoji 17) · `noto-fonts-cjk` · Bibata · `qtengine` · `darkly` |
| **Optional** | `clash-verge-rev` · `nvidia-utils` · `ydotool` · `hyprpicker` · `swappy` · `trash-cli` |


<div align="center"><img src="assets/divider-dots.svg" width="720" alt=""></div>

<h2 align="center">Colours</h2>

<div align="center"><img src="assets/palette.svg" width="720" alt="Palette, dark: #000000 #0E0E0E #1A1A1A #2A2A2A #4A4A4A #8C8C8C #F2F2F2 #D71921; light: #E9E9E9 #FFFFFF #F1F1F1 #D9D9D9 #B8B8B8 #6E6E6E #0B0B0B #D71921"></div>

<br>

Dark and light. Red marks the one live thing on screen.
Fonts: Doto, Space Grotesk, Space Mono, JetBrains Mono Nerd Font.

<div align="center"><img src="assets/divider.svg" width="720" alt=""></div>

<h2 align="center">Inspiration</h2>

- [**Nothing OS**](https://nothing.tech): the look and the Glyph lights.
- [**Doto**](https://github.com/oliverlalan/Doto): the dot matrix font.
- [**Gadgetbridge**](https://codeberg.org/Freeyourgadget/Gadgetbridge): the earbuds protocol in `galaga/ear`.
- [**Caelestia**](https://github.com/caelestia-dots/shell): the shell I used before; the deck and hardware detection follow it.
- [**ReDrag**](https://windhawk.net/mods/windows-animations): the windows-animations mod on Windhawk;
  the Genie and Circle Shatter designs are inspired by it.

<div align="center"><img src="assets/divider-matrix.svg" width="720" alt=""></div>

<h2 align="center">Credits</h2>

**Glyph** is made by [**Nebelung-cloud**](https://github.com/Nebelung-cloud): [glyph-rice](https://github.com/Nebelung-cloud/glyph-rice)
and its sibling [Demon's Shot](https://github.com/Nebelung-cloud/demons-shot-rice). The shell, the launcher, the theme — all of it is his.
This repository is my personal fork, kept under the same GPL-3.0 license; upstream is the place to look for the project itself.

What my fork changes on top of upstream:

- launcher: tap `Super` opens it again on Hyprland 0.57, where binds on the modifier key itself stopped firing —
  the release is detected by polling the key state instead of `bindr` (`hypr/hyprland/keybinds.lua`)
- drag-snap follows compositor events with `hyprdrag`. Its sampling fallback requests
  clients, focus, and cursor position in a single compositor batch per tick.
- gestures: workspace swipe horizontal, 4 fingers; 3 fingers for the special workspace
- keys: `Super` `Q` closes a window, `Super` `T` opens the terminal

From the forks — a batch of this fork's work was first built in other forks of the rice and
ported here change by change; every ported commit names its author in a `Co-authored-by:` trailer:

- [**Nebelung-cloud**](https://github.com/Nebelung-cloud/glyph-rice): the clipboard-typing,
  calculator-copy, lock PAM-message, wallpaper-decode and ydotool uaccess fixes ported
  from upstream in November 2026, and a second batch: the Quick list ceiling, per-model
  Buds support with the product renders, and the captive-portal pattern — reworked here
  for the Cloudflare WARP client. Then the multiline MPRIS metadata overflow fix, the lazy buds card and launcher
  deferrals from the December optimisation pass, and the Quick panel height clamp with
  its sticky header, recording keeping the panel open, and peek auto-close surviving clicks,
  and the per-app notification settings (all/quiet/off, charging and low-battery
  switches, popups over fullscreen, caps/num/layout notices) — reworked here so
  a critical notification is never dropped, even from an app set to off,
  and his co-authored half of the webcam mirror below,
  and the true 2D bento grid — drag preview with smart placement in
  desktop & deck, the same pack home draws, old widget lists untouched,
  and quick notes with per-note reminders — off by default, on
  Super+Shift+N here so the terminal keeps Super+T, and default apps in
  settings -> apps: shortcut picks the keybinds follow at press time (no
  pick, the Hyprland config command runs as before) and the system defaults
  other apps open links and files with, and regional settings split into
  their existing homes: system locale and weather location in
  settings -> general (the 12-hour clock and time zone were already here),
  the configured keyboard layouts shown in settings -> keyboard.
- [**AMM021**](https://github.com/AMM021/rice_nothing): the lock screen's
  power menu, the first-login welcome card and its wallpapers, the guided installer
  (dry run, `--update`, `--report`, `--uninstall`, `--fix-plasma`), drive automount, the kernel-restart
  notice, the shell keeper that brings it back after a crash, the installer spinner and log, and the game-mode
  and quick-outputs ports below, and display resolution — a scale XWayland
  follows, so games render smaller, per screen in settings -> displays., and the
  lock layout label ignoring virtual keyboards.
- [**Isaqdn03**](https://github.com/Isaqdn03/glyph-rice): DDC deferred refresh and the
  `--skip-ddc-checks` calls, the cava NaN guard, auto game mode, the palette following into
  tmux, Firefox (via pywalfox), Vesktop and Neovim, LocalSend, the home weather centring and section
  hides, the Claude Code session dots in the bar, the quick settings outputs list, the press-to-open launcher global, the lock keyboard-focus recovery after
  suspend/wake, the guard that keeps rice and the theme from replacing foreign symlinks, and
  the Quick panel living on the focused screen (hardened here for a screen
  going away while it is open).
- [**manish0467**](https://github.com/manish0467): co-author of the foreign-symlink guard.
- [**rawnullbyte**](https://github.com/rawnullbyte): the DDC backlight section and
  its serialized writes, ported through AMM021's repo.
- [**SenulMapa**](https://github.com/SenulMapa/glyph-rice): the lock length-hiding idea, the
  portrait scale fix, the monitor/input guards.
- [**Dimashyt**](https://github.com/Dimashyt/glyph-rice): GPU load on Intel iGPUs.
- [**juanillo (juanitocaminante1989)**](https://github.com/juanitocaminante1989/glyph-rice):
  idle lock, screen-off and sleep times per power mode, and the wayland-drop respawn,
  and the battery history chart (live watts, 1 h and 24 h) in settings -> battery,
  and the git piece with the launcher dev mode — off by default, and held
  to his rule that a repo's own config never runs a command, clicked
  actions included; the security piece from the same series was not taken.
  Then the selective half of his grouped bar modules: the sys piece
  (temperature and disk, red past 85, storage one click away) and pinned
  apps, empty by default — the conn group, palette slimming, split mode,
  clean-cache and clash vpn parts were not taken, and quitting a pinned
  app never kills by process name.
- [**Eduardo J. (dexslender)**](https://github.com/dexslender/glyph-rice) and
  [**rajan9884**](https://github.com/rajan9884/glyph-rice): the recorder as a managed process,
  with started/saved/failed notices and a cancelled region pick staying silent, and
  the headphone glyph on the bar and home sound icon when sound leaves through headphones,
  and the recording notices on the Hyprland recording keybinds, and the
  floating toggle landing centred at a sane size, and keyboard
  navigation over the Quick notifications with boosted card scrolling, and
  caffeine persisting across restarts with the idle listeners held off, the
  launcher writing recent counts after the app starts, and the Wayland
  environment handed to systemd and D-Bus at login. rajan9884 also
  brought the Quickshell polkit agent — here it is off by default, the
  authorisation message is shown, and polkit-gnome stays as fallback.
- [**FM9447**](https://github.com/FM9447/glyph-rice): the screenshot crop fallback chain and release-to-capture.
- [**yash-3933**](https://github.com/yash-3933): capture shortcuts that open the panel
  in screen, window or record mode.
- [**Patrick Lino**](https://github.com/patricks-js/glyph-rice): the keybinds list
  on Super+/, and the systemd-inhibit leg of caffeine, and the per-workspace
  tiling layout (dwindle or scrolling per desk, in settings -> windows), and
  the monitor toggle — external outputs on and off in settings -> displays,
  with a timed revert. The rest of that commit (a personal vpn wrapper and
  local tweaks) was not taken.
- [**yasakei**](https://github.com/yasakei/glyph-rice): window blur restoration after a reload or a blur toggle,
  and the screenshot refinement — a tiny or empty selection captures
  nothing instead of the full screen, the frozen frame is an unpredictable
  temporary file deleted as soon as the shot is done, same-second shots
  get separate files, failures say so, and a clipboard failure still
  keeps the saved shot.
- **Ezzat**: the webcam
  mirror — a floating self-view from quick settings or Super+Ctrl+M,
  closed by default and unloaded on close so the camera is released;
  framing labels fixed and the stream capped at 720p here.
- [**GloomyGuava**](https://github.com/GloomyGuava/glyph-rice): the bar
  music piece — a progress ring in the tray (palette only, hidden with no
  player) opening the shared player card with its pacman progress row;
  reworked here so home and the bar draw one card, not two copies. And
  synced lyrics from LRCLIB in the deck — off by default in
  settings → features; while on, track names go to lrclib.net only with
  the deck open, and nothing is cached on disk.
- [**malievo**](https://github.com/malievo/glyph-rice): night light through
  hyprsunset's IPC with an off/on/auto mode — the solar half reimplemented
  in-shell from the weather service's sunrise and sunset, since the source
  fork's external schedule service is not in its repo, and the workspace app
  icons in the bar (off by default, dimmed on inactive desks), the quick
  notes panel the reminders were built on, the scan codes
  that keep letter hotkeys working in any layout, and following layout events
  by device so virtual injectors are ignored, and bar auto-hide — off by
  default, hidden-only here: the bar leaves while the desk has windows,
  holding the cursor at the edge peeks it over them, panels opened from the
  bar hold it, and notifications sit at the top when it takes no space. His
  smart mode, edge zones and desk chips need the scrolling layout and were
  not taken. Then his panel tween, shared here as one PanelTween: glide
  in over 350 ms, accelerating 160 ms out (260 for the deck), instead of
  each panel's Behavior freezing on the glide's tail and popping; the
  popover surfaces keep their own motion, and quick's slide is driven by
  the one tween, not a second out-slide.

Neovim follows the palette if you ask it to: the installer links
`config/nvim/colors/galaga.lua` to `~/.config/nvim/colors/galaga.lua` (a file
of your own there is never replaced), and `:colorscheme galaga` in your own
config opts in. It reads the palette the shell writes on every colour change
and reloads live; mono keeps syntax in greys by weight, a palette colours it
from its terminal colours, and there is no background, so the terminal shows
through. Without the opt-in, the palette file and its signal are inert.

The bar's Claude Code dots need hooks in `~/.claude/settings.json` pointing at
`~/.config/quickshell/galaga/services/sessions.py` (merge into any hooks you already
have; without them the dots simply never appear):

```json
{ "hooks": {
  "SessionStart": [{ "hooks": [{ "type": "command", "command": "python3 -I ~/.config/quickshell/galaga/services/sessions.py", "async": true }] }],
  "SessionEnd": [{ "hooks": [{ "type": "command", "command": "python3 -I ~/.config/quickshell/galaga/services/sessions.py", "async": true }] }],
  "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "python3 -I ~/.config/quickshell/galaga/services/sessions.py", "async": true }] }],
  "PostToolUse": [{ "hooks": [{ "type": "command", "command": "python3 -I ~/.config/quickshell/galaga/services/sessions.py", "async": true }] }],
  "Stop": [{ "hooks": [{ "type": "command", "command": "python3 -I ~/.config/quickshell/galaga/services/sessions.py", "async": true }] }],
  "PreToolUse": [{ "matcher": "AskUserQuestion|ExitPlanMode", "hooks": [{ "type": "command", "command": "python3 -I ~/.config/quickshell/galaga/services/sessions.py", "async": true }] }],
  "Notification": [{ "matcher": "permission_prompt|elicitation_dialog", "hooks": [{ "type": "command", "command": "python3 -I ~/.config/quickshell/galaga/services/sessions.py", "async": true }] }]
} }
```

The Vesktop theme stands on [refact0r's midnight](https://github.com/refact0r/midnight-discord)
(MIT), and the LocalSend Nautilus extension follows Omarchy's (MIT). The five welcome
wallpapers are CC0 — generated for the rice with ImageMagick.

<div align="center"><img src="assets/divider-dots.svg" width="720" alt=""></div>

### Optional showcase renders

If your checkout includes the showcase project, install its locked dependencies
with `npm ci`. Keep the source clips in `public/footage/` and run `npm run render`
with FFmpeg installed. The renderer regenerates its cache and manifest and writes
the default video to `exports/HyprlandShowcase.mp4`. These generated files are
ignored. Source clips and alternate exports are ordinary workspace files.

The terminal CAVA directory includes optional shaders and themes for custom
presets. The installer links the whole directory into the user's CAVA config.

<h2 align="center">License</h2>

[GPL-3.0](LICENSE). Fonts are under the [OFL](config/fonts/OFL.txt), cava shaders keep their MIT headers.
Nothing, Nothing OS and Glyph are trademarks of Nothing Technology Ltd; this is a fan project, not affiliated with Nothing.
