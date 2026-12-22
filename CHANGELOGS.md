## CHANGELOGS

## December 2026

Fixed (2026-12-22, review of the whole installer):

- VPN killswitch: `wg-quick up` could fail with the network left blocked. Its hooks run under `set -e`, and `iptables -N` fails when the FORWARD chain is still there from an earlier tunnel - after the OUTPUT rule had gone in. Every command that may fail harmlessly now says so, `vpn-recover` always removes a leftover chain, and after a failed start it takes out what that start had added. Configs already in `/etc/wireguard` need `sudo add-wireguard-killswitch-to-configs` once more
- `text-boot.sh`: a re-run after a failed initramfs rebuild found nothing left to change, skipped the rebuild and reported success. `Install-Logs/.initramfs-pending` stays until a rebuild succeeds, and the final check reads it. With the NVIDIA modules in the initramfs it no longer says the GPU driver loads after the disk is unlocked
- `text-boot.sh`, `plymouth.sh`: a rEFInd line with a word after the options (CachyOS's `"label" "options" single`) was skipped
- `nvidia.sh`: a GTX 9xx/10xx with an open or newer NVIDIA driver already installed kept it, and nouveau was blacklisted next to it: no GPU driver. It is replaced with the 580xx branch, and a module counts only when it can drive the card (`nvidia_module_fits`, also in the final check). `99-nvidia.conf` starts with an empty line, `MODULES` is read the way mkinitcpio joins its files, and a second, Arch kernel beside a CachyOS one gets Arch's module package
- `graphics.sh`, `install.sh`: the messages for an NVIDIA card nobody selected a driver for, and for a Kepler card with `nvidia-utils` installed, say what is true
- `copy.sh`: a single file (shell files, `~/.local/bin`, `~/.local/share`, mimeapps, drop-ins, herdr, LibreWolf) was overwritten even when its backup had failed, and a failed copy was not reported. All go through `deploy_file`, and `copy_failed` is no longer emptied half-way. mango's whole `state/` comes back after a re-run, not only the tab tint, and saved monitor profiles, a video wallpaper's frame or a home directory with a space no longer cause a backup on every run
- `herdr.sh`: an outdated Claude Code integration is updated, not only a missing one installed, and `~/.claude` is made first
- `limine.sh`: another theme's `wallpaper:` line (CachyOS's installer writes one) is commented out while ours is in - Limine picks among them at random. `--revert` puts it back
- Wi-Fi/cable hook: airplane mode survives a reboot with the cable in. `wifi-wired-toggle.service` records it as the machine goes down
- Bar, Wi-Fi card: a second password after a wrong one goes into the profile the first try saved, and networks whose profile name has a `:` count as saved
- `ly.sh`, `ly_config.sh`: archinstall's `ly@tty1` is disabled, and `config.ini` goes in after the files it names. The final check looks for both
- `thp.sh` on a kernel without huge pages, `hackbgrt.sh` with Windows on two disks: no longer failures that stop the reboot. The HackBGRT download gives up when it stalls
- `01-desktop-pkgs.sh`: openresolv is swapped for systemd-resolvconf also when something depends on it
- `initial-boot.sh`: the wallpaper path is quoted. `verify-before-transfer.sh` covers mango, rofi, satty, omawrite and omacut; the final check covers the agent-order and git-changes plugins

Fixed (2026-12-11, bug hunt - the installer):

- `pkgbuilds/rofi`, `rofi-ondemand.sh`: fresh installs had stopped getting the patched rofi. The repos moved to rofi 2.1.2 (Arch 2.1.2-1, CachyOS 2.1.2-1.1), newer than the vendored 2.0.0-7, and the script kept any stock rofi at least that new with only a NOTE. The six patches are rebased onto 2.1.2 as 2.1.2-2, above both repos. 2.1 turned click-to-exit on for Wayland, which would have closed the launcher on the click that gives a file opened beside it the keyboard, so `keyboard-on-demand.patch` turns it off in on-demand mode, and `keep-list.patch` frees 2.1's entry lists with `script_mode_free_entry_list`
- `pkgbuilds/satty`, `satty-patched.sh`: the same for satty, where Arch ships 0.23.0-1 against the vendored 0.22.0-7. Rebased onto 0.23.0 as 0.23.0-2. 0.23.0 picks up, moves and resizes anything drawn by itself, keeps it selected and lets Delete and the arrows act on it, so the patches keep only what it lacks (see the PKGBUILD). A text reopened with a click keeps the keys it had - Enter or a click elsewhere keeps the edit, Escape leaves the text as it was - and a new one takes 0.23.0's: Enter is a new line, Escape or Ctrl+Enter finishes it. A deleted numbered marker gives its number back only if it was the last one handed out, so a delete, its undo or its redo never brings back a number that is still on the canvas, and after a turn a clear-all numbers on from the markers baked into the image
- `rofi-ondemand.sh`, `satty-patched.sh`, `mango-patched.sh`: the patched build is told apart by its Description (`COLUMNS= LC_ALL=C pacman -Qi`: with COLUMNS in the environment pacman wraps it even into a pipe), not by its version, which a stock package can share - a stock mangowm of the vendored version was skipped and pinned in IgnorePkg. A stock rofi or satty newer than the vendored one is still kept, never downgraded, but the final check now reports it as `rofi-patched` / `satty-patched`
- `02-Final-Check.sh`, `install.sh`: `mangowm-patched` (the patched mango did not build), `mangowm`, a failed omawrite or omacut, `rofi-patched` and `satty-patched` get a hint naming the script to re-run, and the closing text says they are not for `yay -S`, which installs the repos' stock mangowm (it cannot run this config) or the AUR's stale omawrite (the AUR has no omacut). The herdr keybinding check skips `plugin_action` entries, whose command is an action id (`git-changes.open`) rather than a script - every install reported it as missing
- `diagnose.sh`: a missing mangowm points at `install-scripts/mango-patched.sh`, not at `yay -S`
- `install.sh` (PulseAudio's dependants), `01-desktop-pkgs.sh` (openresolv's) and `nvidia.sh` (a prebuilt NVIDIA module) read pacman's lists with `COLUMNS=` too, so an exported COLUMNS cannot wrap names onto lines they never read
- `copy.sh`: a re-run on a screen with big pixels backed up and reset `dunst`, `qt5ct` and `qt6ct` every time, over what `DisplayDensity.sh` writes at login. The Qt font sizes are carried over, and dunst's `dunstrc.d/` is left out of the comparison. `~/.config/rust-bar` is no longer moved aside: the running bar watches that directory for the palette wallust writes there, and the watch moved with it, so the bar kept the old colours until it restarted. It is copied to its backup and emptied in place, its palette left where it is. A directory whose backup fails now fails the dots step, which the final check reports, instead of only printing an error
- `install.sh`: the fastfetch copy, run after the dots, overwrote with no backup a `~/.config/fastfetch` that `copy.sh` had just deployed or put back (the user's `config.jsonc` too, through a stow symlink). It is skipped when the dots are selected, and otherwise copies only the files that are missing
- `services.sh`: NetworkManager is reloaded, not restarted, once resolved is set up - a restart can drop the Wi-Fi for a moment, and with it an install run over SSH
- `limine.sh`: the write of `limine.conf` is checked. A copy that fails part-way (a full ESP) puts back the copy from before the run, and a restore that fails says to do it by hand before rebooting; under `set -e` the script used to end there without a word. The same goes for the restore after a failed `limine-enroll-config` (the config hash)
- `ly.sh`: the console-ready drop-in's install is judged by `PIPESTATUS`, not by `tee`, so a failed install no longer prints [OK]
- `text-boot.sh`: the `kms` drop-in starts with an empty line, as plymouth.sh's does. mkinitcpio joins its config files with `cat`, so a file before it without a final newline would have broken every mkinitcpio run
- `mango.sh`: a failed `pacman -D --asexplicit mangowm` no longer ends the script under `set -e`
- `battery_charge_limit.sh`: every pack of type Battery and scope System gets the limit, not only the ones named `BAT*` (LG gram: `CMB0`)
- `checksum-skip.conf`: the `wallust 3.5.2-1` entry is gone. The AUR fixed wallust's checksum in 3.5.2-2 (2026-10-13), and an entry covers only the version that was checked
- herdr: `ALT+G` (git changes) gets its ЙЦУКЕН twin, `alt+п`. git-changes' status poll runs with `--no-optional-locks` - every 1.5 s it held `index.lock`, so an agent's own `git add` or commit could fail. A changed symlink opens read-only, showing its target - a revert or an edit wrote through the link into the file it points to - and so does a file that was a symlink in HEAD (a deleted one keeps the deleted-file view)
- `hyprlock-monitors.conf`, the seed `copy.sh` ships: the lock-power label had a committed scratch path; it is `$HOME/.config/hypr/scripts/LockPower.sh`, as `SovietLockGen.py` writes it

Fixed (2026-12-11, bug hunt - the desktop):

- Wi-Fi off while a cable is plugged in (d4e6ee8) could leave the Wi-Fi off. The hook, `70-wifi-wired-toggle`, turns the radio back on only if it turned it off itself, which `/var/lib/wifi-wired-toggle/radio-off` records, so a radio switched off by hand or by airplane mode stays off. `wifi-wired-toggle.service` runs it again whenever NetworkManager starts: NetworkManager keeps the radio off across a reboot, so a boot without the cable after a shutdown with it had no Wi-Fi (now it comes back about 2 minutes in - a cable slow to come back at boot gets that long first). A USB adapter, dock or tether pulled out brings the Wi-Fi back although the device is gone by its "down", and a change NetworkManager ignores while it sleeps (it still reports success) no longer costs the hook its marker. Airplane mode's block is left as it was, so `AirplaneMode.sh` no longer toggles the wrong way with the cable in
- The bar is started again after a crash. `StartBar.sh` runs it at login (`mango/startup.conf`) and for `RestartBar.sh` and `ToggleBar.sh`: the bar is the polkit agent too, so a bar that died took every admin prompt with it. Not after a stop on purpose, once mango is gone, or after five crashes in a row within a minute of starting
- A power-off from the desktop keeps Herdr's session. The bar's power menu (power off, reboot, also into the firmware setup or Windows) stops the Herdr server first, through `CrtOff.sh`, and `F1` twice on the lock screen does again: `LockPower.sh` called a bare `herdr`, which is not on mango's PATH, so 94add31's stop never ran
- `herdr-goto-tab` (`CTRL+ALT+1…9`) goes by the tab's place in the tab bar. It matched Herdr's tab number, which keeps counting after tabs close, and so went to the wrong tab or to none
- agent-awake: an agent that started working just as the watcher was letting go found the lock still held, and nothing kept the screen awake for it. The watcher checks once more after it lets go
- Screenshots and recordings of the active window always cut mango's usual 4 px border off: 4 px of the window itself when it was fullscreen (no border), 3 px in game mode (a 1 px border). The border is 0 for a fullscreen window, and game mode's while that is on
- Thunar's checksum actions could run commands from a crafted file name: the title pasted the name into the command. It takes it from the quoted path now (`basename %f`). The "Add to audacious playlist" action is gone: nothing installs audacious
- `WallpaperRandom.sh` (CTRL+ALT+W) and `WallpaperAutoChange.sh` left a video wallpaper playing under the new picture, and coming back at the next login. They stop mpvpaper and forget the video as `WallpaperSelect.sh` does, and the timed changer starts `awww-daemon` in a session of its own, so Ctrl+C on it no longer takes the daemon with it. A folder with no pictures stops the timed changer instead of keeping a core busy
- `network-status.sh`: AmneziaWG and sing-box tunnels showed as ethernet (`tun_flags` is a file, not a directory), and a ping with no reply gave its 100% loss as the ping time
- Weather: the bar's hourly rows start at the current hour (Open-Meteo's started at midnight whenever its time was not on the hour), and the wttr.in fallback picks its day and row by the location's clock, not this machine's. The lock screen's weather section always has the same seven rows (`—` for a missing visibility or AQI, and in every row with no reading), so the panel no longer slides under its widgets when the bar rewrites the reading mid-lock
- rofi 2.1 closes a menu on a click outside it and on a right click off its rows; `config.rasi` keeps rofi 2.0's mouse. `RofiFiles.sh` asks pacman with `COLUMNS=` so its keep-list test survives a wrapped Description

Fixed (2026-12-11, bug hunt - the bar):

- A picture with a zero side in `~/Pictures/wallpapers` aborted the bar, and the polkit agent with it
- The carousel and the overview close with their screen. They stayed open with no window when it went away, and the next SUPER+W or SUPER+A only closed that
- Wi-Fi card: a click on another network while one connects no longer re-targets the card, and the password is no longer on nmcli's command line: a saved network gets it written into its profile through `nmcli connection edit` on stdin and connects at once, as before, and a new one gets it through `nmcli --ask` on stdin. A saved network that only connects slowly no longer leaves the password view up once it is connected
- The bar's directory watches come back when the directory is moved away or deleted and made again
- Network card: the DNS keys address the connection by UUID, so a profile with `:` in its name works
- Clipboard: after Ctrl+Delete on the bottom entry the selection stays on the list, and after one on another entry with the list scrolled to its end no empty row is left at the bottom
- ПУЛЬТ: `bluetoothctl` reads run under `timeout 3`, so a stopped bluetoothd cannot hang the card
- polkit: a failure says «Не удалось - попробуйте ещё раз» rather than claiming a wrong password, and PAM's own lines for a new attempt replace the old failure. Without `XDG_SESSION_ID` the agent finds its session from its cgroup again (a trailing newline broke that), and says so when it has none
- Text: characters the font lacks that the same fonts hold share one `fc-match`, instead of one blocking run per character, and a lookup that failed is tried again (at most once every 5 s) instead of drawing boxes for the rest of the run. A failed `fc-match` for a font family fell back to DejaVu Sans, which the installer does not ship, and aborted the bar; it falls back to Terminess or a font already loaded
- Every surface draws at the output's scale (`wp_fractional_scale_v1`, `wp_viewport`): on a screen at 1.25-2, as `DisplayDensity.sh` sets, text, icons and pictures were stretched and blurry. The audio card's level meter redraws only itself there too
- A Wayland protocol error made the bar spin at full CPU, or exit as if mango had gone away; it exits with an error now, so `StartBar.sh` starts it again

Added (2026-12-11) - while Claude Code works, its spinner speaks Soviet:
«Выполняю пятилетку», «Сдаю в ОТК», «Стою в очереди», «Считаю на БЭСМ-6» and
18 more replace its own verbs. `install-scripts/herdr.sh` merges them into
`~/.claude/settings.json` as `spinnerVerbs` (creating the file if needed) and
leaves a file that already has a list of its own alone.

Added (2026-12-11) - herdr's sidebar gives the agents' states in Russian:
РАБОТАЕТ, ВЫПОЛНЕНО, БЕЗ ДЕЛА, ЖДЁТ УКАЗАНИЙ, and НЕТ ДАННЫХ when herdr cannot
tell. A new plugin, `config/herdr/agent-labels`, sets each pane's own labels at
server start, when the pane is created and on every status change, and leaves a
blocked or done pane until its next status (new labels make herdr send the
status again, which would repeat agent-notify's notice). The `state_text` colour
rules in `config.toml` match the text shown, so each is there in English and in
Russian. `herdr.sh` registers the plugin and `02-Final-Check.sh` checks it.

## November 2026

Added (2026-11-22) - the bar's VPN card lists AmneziaWG and sing-box tunnels
next to the WireGuard configs. A new `rust-bar/scripts/vpn-ctl.sh`
(`list | active | up | down`) knows the three kinds by where the config is:
`/etc/wireguard/<name>.conf` (wg-quick), `/etc/amnezia/amneziawg/<name>.conf`
(`awg-quick@<name>.service`) and `/etc/sing-box/<name>.json` with a TUN
inbound named like the file (`sing-box@<name>.service`). The card, the
switch without a killswitch gap (`vpn-switch.sh`), the login reminder and the
weather's "is a tunnel up" test all go through it, and a TUN interface now
counts as a tunnel for the shield. Names starting with `ho` (`home-wg`) show a house
instead of a flag. Neither AmneziaWG nor sing-box is installed by this repo.

Changed (2026-11-19) - the screensaver covers every monitor. It ran on the
focused one only and the others kept showing the desktop. `Screensaver.sh`
still draws it once; every other monitor shows a live copy of that screen
(`wl-mirror`, new in `01-desktop-pkgs.sh`; window rule in `mango/rules.conf`).
The launcher now stays behind the windows and ends them all.

Added (2026-11-19) - the interface size follows the screen's pixel density.
`DisplayDensity.sh` runs at login and from Quick Settings > «Размер
интерфейса»: on a main screen below 100 PPI (a 27" 1920x1080 is ~81) it sets
GTK text scaling 0.8, Qt fonts 11/10, rofi 13 and dunst 13; otherwise the
normal 1.0, 14/12, 16 and 16 the repo ships. The monitor scale never goes
below 1 - 0.8 made text uneven. foot is not touched: it is DPI-aware.

- The compact profile is 80% for the notifications and the rofi menus too,
  not only their body font. Notifications: a drop-in generated from `dunstrc`
  (`dunst/dunstrc.d/90-display-density.conf`) with the card's width, paddings
  and every font scaled. rofi: `RofiCompact.sh` keeps a copy of
  `~/.config/rofi` in `~/.cache/rofi-compact` with every pixel and font size
  scaled, and a wrapper, `/usr/local/bin/rofi` (`install-scripts/rofi-compact.sh`),
  sends rofi to it while the profile is on. `dunstrc` and the rofi files
  themselves are no longer edited.
- The compact profile covers the group tabs (SUPER G) too: `mango/state/density.conf`,
  generated from `settings.conf` with the tab height, gap, padding and fonts at
  80% and sourced by `config.conf`. mango has one tab size for all screens.
- Screens with small pixels get a monitor scale from it: the one of 1, 1.25,
  1.5, 1.75, 2 that brings the screen closest to 123 PPI (155 for a laptop
  panel) - a 27" 4K gets 1.25, a 24" 4K 1.5, a 14" 4K laptop 2. It writes them
  to `mango/monitors.conf` between two marker lines, only while that file has
  no rules of its own. `DisplayDensity.sh --plan [FILE]` prints the decisions
  and changes nothing.
- The bar draws at 80% on a screen below 100 PPI (`bar.rs` `density`, from
  the output's physical size): on a 27" 1920x1080 it was almost twice the
  size it has on a 14" one. The strip scales itself; the cards and the
  overlays are laid out in a screen 1/0.8 the size and drawn through a zoom
  (`Win::zoom`), their rectangles snapped to whole pixels (`Scene::snap`) so
  a 1 px line stays one pixel. The bar does not render at the monitor scale
  yet, so above scale 1 it is stretched.

- `SUPER+CTRL+ALT+R` (`DisplaySafeMode.sh`): a monitor showing "out of range"
  gets 1920x1080 at 60 Hz for the session; it works blind and while locked.
- `EdidOverride.sh check` warns at login if the kernel still has a
  `drm.edid_firmware=` override (it forces one monitor's modes on every
  monitor on that port); `EdidOverride.sh remove` takes it out with backups.

Changed (2026-11-06) - mango 0.18.5 (mangowm 0.18.5-2, tag
`0.18.5-patched.2`): the fork's patches are rebased onto upstream's 0.18.5 and
the three commits after it (a touch-cancel crash fix, minimized windows
restored last-in first-out), and fourteen fixes from a review of the whole
code are on top, one commit each:

- Crashes: a window whose title bar is a subsurface above its top edge
  (libdecor or GLFW client-side decorations) made mango abort as soon as it
  opened, ending the session; SUPER+Tab or the end of a window drag with every
  output off crashed too.
- Reloads (every wallpaper change): the cursor a client has set stays (no
  arrow over a fullscreen video), the keymap is rebuilt and sent to every app
  only when the xkb settings changed, a config file written while a reload
  runs is reloaded too, and setoption no longer leaks memory.
- Less CPU: the bar gets one status update per action instead of three to
  six; an app gets one configure per layout change instead of one per frame
  it draws while it has not answered; a mouse drag moves the window once per
  frame (a resize ends exactly under the pointer); a title set again unchanged
  does nothing; long tab titles cost about 40% less during animations.
- Group tabs: a window that auto-joins a group no longer makes the hidden tab
  shrink to half width; the special workspace's border and shadow fade with
  it.
- Measured before/after in the README ("The mango fork's review fixes:
  measured"): a config reload costs mango 44% less and the open apps 95%
  less, a setoption 85-100% less.

## October 2026

Changed (2026-10-29) - the bar is `rust-bar`, a rewrite of the quickshell bar
in Rust (`rust-bar/`, built by `install-scripts/rust-bar.sh` from
`pkgbuilds/rust-bar`): the same strip, cards, overview, menus and polkit agent,
at about a fifth of the memory and less CPU. The numbers are in the README
("Why the bar is written in Rust"). quickshell is no longer installed.

- The old bar is gone: `dotfiles/config/quickshell/` is deleted. The bar's
  scripts are in `~/.config/rust-bar/scripts/`, wallust writes its palette to
  `~/.config/rust-bar/wallust-colors.json`, and its caches are in
  `~/.cache/rust-bar/`.
- The preset option is `bar`; an older preset that says `quickshell` gets the
  unknown-key warning and no bar, so rename it.
- `ToggleQuickshellBar.sh` is `ToggleBar.sh`; the mango layer rules match the
  `rust-bar:*` namespaces.

Changed (2026-10-27) - the mango patches live in our fork,
[CarlosDLMC/mango](https://github.com/CarlosDLMC/mango): branch `patched` is
upstream mango plus one commit per change, and `pkgbuilds/mangowm` builds a
tag of it (`<version>-patched.<pkgrel>`) instead of applying sixteen
`.patch` files.

- mango 0.18.3 (mangowm 0.18.3-1, tag `0.18.3-patched.1`): the patches are
  rebased onto upstream's 0.18.3 and the two commits after it. Dragging no
  longer lags with VRR on, a menu or card opening under a still pointer reacts
  to it at once, activating a window in a scratchpad or the special workspace
  shows it there (and un-minimizes), closing windows are cut at their monitor's
  edge, and fullscreen transparent windows keep their blur.
- No stock mangowm is installed first any more: `mango.sh` only keeps
  hypridle/hyprlock and removes Hyprland, and `mango-patched.sh` is the one
  place mango comes from - makepkg pulls wlroots0.20, scenefx and the rest
  from the repos.

Changed (2026-10-22) - mango only. Hyprland is gone from the installer and the
repo: nothing installs or configures it, and a re-run on a machine that has it
removes `hyprland`, `xdg-desktop-portal-hyprland` and `hyprsunset`
(`mango.sh`; hyprlock, hypridle, hyprpolkitagent and the hyprland-qt-support
Qt style stay - they are what the desktop uses on mango).

- `Hyprland-Dots/` is now `dotfiles/`, `01-hypr-pkgs.sh` is
  `01-desktop-pkgs.sh`, and the preset option `xdph` is `portals`
  (`portals.sh`); an older preset that still says `xdph` is read as `portals`.
- The final check fails on a mango config with errors: `mango -p` exits 0
  even when it reports one, so it now looks for `[ERROR]` (diagnose.sh too).
  mango-patched.sh records a failure on every early exit, and pins mangowm in
  IgnorePkg only once the patched build is installed.
- The Hyprland migration is gone: `copy.sh` no longer carries a wallpaper,
  video wallpaper or palette over from a Hyprland-era `hypr/` backup, and
  ly_config.sh and pacman.sh no longer handle Hyprland's sessions (the uwsm
  `NoExtract` line an earlier run added to `/etc/pacman.conf` is harmless and
  can be deleted). A machine on the Hyprland version gets mango on a re-run,
  with the wallpaper picked again.

Changed (2026-10-22, branch `mango`) - mango is patched to behave like the
Hyprland setup: built from `pkgbuilds/mangowm` (Arch's 0.18.2 plus fifteen
patches, each an option the config turns on) by
`install-scripts/mango-patched.sh`, and kept off `-Syu` by `IgnorePkg`.

- Windows keep their content at native size while they move or resize: a
  window shrinking beside a new one no longer stretches, and swaps and moves
  glide again. Opening windows scale in from 87%.
- Only the volume, brightness and resize binds repeat when held (`binde`);
  `Once.sh` is gone. Reloads and option changes keep the keyboard layout.
- Tab groups as on Hyprland: SUPER+G makes a group of one that new windows join,
  tabs wrap and reorder, 5 px gaps between tabs, a medium title on the active
  tab only; switching tabs crossfades, and the tabs slide with their window on
  a workspace switch.
- Hyprland's timings: border colour 539 ms apart from the 300 ms opacity fade,
  layer fades 303 ms. Focused and unfocused shadow colours from wallust; closing
  windows fade under the bar; the special workspace slides in from the right; a
  new window takes over a fullscreen one; desktop zoom on SUPER+ALT+scroll.
- These replace the earlier known differences (no single-window groups, no tab
  gaps, no zoom); the overview keeps its stills.

Changed (2026-10-21, branch `mango`) - the desktop runs on mango (mangowm), not
Hyprland, and looks and behaves the same: the same bar, cards and dialogs, lock
screen, keybinds, tab groups, animations, wallust theming and scripts.

- `install-scripts/mango.sh` (was `hyprland.sh`) installs mangowm with hypridle
  and hyprlock, which stay. The config is `Hyprland-Dots/config/mango/`
  (`key=value` files that mango reloads by itself); the scripts stay in
  `~/.config/hypr/scripts`. `xdph` installs xdg-desktop-portal-wlr, the night
  light is wlsunset, the screens go off through wlopm, and wdisplays replaces
  nwg-displays.
- The quickshell bar talks to mango's IPC (`bar/Mango.qml`) and the keybinds call
  it through `qs -c bar ipc call`; the cards are layer surfaces of their own. The
  workspace overview became part of the bar (one process less), with a still of
  every window taken when it opens.
- Where stock mango falls short, scripts make up the difference: binds that
  fire once per press (mango repeats every held bind), tabs moved within a
  group, windows that float over their own tile, the layout kept across config
  reloads, the dropdown terminal on mango's named scratchpad.
- Known differences: no gap between group tabs and no single-window groups
  (SUPER+G joins the nearest window); the overview shows stills, not live
  windows; no desktop zoom; mango uses each screen's preferred mode where
  Hyprland took the highest resolution and refresh.
- A machine set up by the Hyprland version moves over on a re-run: copy.sh keeps
  the wallpaper (a video one too) and fills mango's colours from the live
  palette; ly offers mango and points a saved Hyprland choice at it.

Added (2026-10-17) - herdr agents notify the desktop. An agent that finishes or
is blocked while the herdr window is not focused sends a dunst notice stamped
АГЕНТ (red when blocked) naming its workspace, tab and conversation, and it
waits until clicked. Herdr's own `delivery = "system"` skips the tab it has
open whatever Hyprland shows, so an agent finishing there while you were on
another workspace told no one. A herdr plugin (`config/herdr/agent-notify`),
registered by `install-scripts/herdr.sh` and checked by `02-Final-Check.sh`.
See README "Herdr".

Changed (2026-10-08) - the boot is text by default: the kernel and systemd
`[  OK  ]` lines instead of a splash.

New `text_boot` option (`install-scripts/text-boot.sh`), `ON` in the shipped
preset and the interactive menu, with `plymouth` now `OFF` in both. It takes
`quiet` and `splash` off the kernel command line - Limine's entry tool
(`/etc/default/limine`), a plain `limine.conf`, `/etc/kernel/cmdline`,
systemd-boot entries and sdboot-manage, rEFInd and GRUB - checking each edit
against the command line the tool computes and keeping `<file>.pre-text-boot`.
CachyOS's watermark splash no longer shows; plymouth stays installed and runs in
text mode. `plymouth="ON"` works as before, and wins when both are selected. See
README "Text boot".

Changed (2026-10-08) - `text_boot` also takes the `kms` hook out of the
initramfs (a drop-in in `/etc/mkinitcpio.conf.d`), so the GPU driver loads after
the LUKS prompt and its ~2.5 s black screen no longer interrupts the password.

Added (2026-10-08) - `hackbgrt` option (`install-scripts/hackbgrt.sh`, `auto`):
on a Limine dual boot, Windows' boot screen shows the repo logo at its Plymouth
size and place instead of the Windows logo, through HackBGRT on Windows' EFI
partition. See README "Windows boot logo (HackBGRT)".

## September 2026

Changed (2026-09-16) - the sidebar's focused and cursor rows stopped borrowing
PyCharm's values.

`active_row_bg` was PyCharm's caret row, `#26282e`, which sits five shades off
`sidebar_bg` - enough to read across a full-width editor and not enough to read
in a column thirty cells wide. It goes much darker instead, `#121316`, so the
focused row reads as focused rather than as a rendering artifact. `selection_bg`
left PyCharm's blue `#2e436e` for a warm `#3d3222` that picks up the amber
accent, so selection and accent belong to the same palette.

This is the second thing the PyCharm import got wrong in the sidebar, after the
accent, and for the same reason both times: a value tuned for a wide editor
surface does not survive being moved to a narrow one. The rest of the palette is
still PyCharm's.

Changed (2026-09-16) - `ALT+C` closes a tab through a confirmation popup, and
the sidebar's accent went back to vesper orange.

`close_tab` kept `prefix+shift+x` and gave up `alt+c`, which is now a
`[[keys.command]]` popup running the new `herdr-close-tab`. It names the tab and
its pane count, says so when it is the last tab and the workspace will go with
it, and defaults to yes on Enter - closing a tab destroys no files, unlike
`herdr-close-workspace`, which can remove a worktree and therefore defaults the
other way.

The PyCharm blue `#56a8f5` was doing too much work as the accent: it drove the
selected tab and every sidebar highlight at once. Accent is vesper's `#ffc799`
again, the workspace and tab tokens dropped to neutral greys, and `$num` is the
only thing left carrying the accent - so the eye goes to the workspace number
rather than to five things at once. The PyCharm palette stays everywhere else.

Also added to `02-Final-Check.sh`: every `[[keys.command]]` in the installed
config is checked to point at an executable. A binding whose helper never shipped
does nothing and reports nothing - the same silent failure the `__HOME__` check
exists to catch, and now a real risk since there are five helper scripts rather
than four. The check reads the bindings out of the config rather than listing the
helpers, so a binding added later is covered without touching the check.

Fixed (2026-09-16) - `herdr-off` existed only on this machine and would not have
survived a fresh install.

It was written straight into `~/.config/zsh/herdr-layouts.zsh` rather than into
the tracked copy, so the repo's version was 46 lines shorter than the live one.
Every other herdr and Neovim customisation checked out - config.toml, the sounds,
the four helper scripts, the ALT+Tab unbind, foot.ini, the pycharm-dark palette
and the colorscheme selector are all deployed by `copy.sh` or `neovim.sh` and all
verify against the live machine - but this one function was a live-only edit, and
a reinstall would have quietly dropped it.

Captured verbatim, and documented in the file header and the README, neither of
which mentioned it. It is worth knowing it is not a layout: it stops the server,
waits for the process to exit, checks the log says `persist.save` rather than
`persist.clear`, and only then powers off - and it has to run outside herdr,
because everything after the stop runs in a shell herdr would otherwise kill.

The general lesson is the one this repo keeps relearning: an edit made only in
`~/.config` is invisible to the installer. The tracked copy is the one that gets
installed.

Added (2026-09-16) - `02-Final-Check.sh` now verifies herdr, Neovim and Hunk,
and the layouts say something when a command they start is missing.

The final check is what decides whether a preset install reboots, and its promise
is that every selected component produced what it exists to produce. herdr had no
check at all since it was added, and neither did the two new ones - so a machine
where the herdr download failed, or where `__HOME__` never got substituted, or
where treesitter came up without its CLI, would have passed and rebooted looking
fine.

The `__HOME__` one is the reason this matters. An unsubstituted placeholder leaves
every CTRL+ALT+N tab bind and the ALT+Q close-workspace popup pointing at a path
that does not exist, and herdr reports nothing for it - the keys just quietly do
nothing, which is indistinguishable from not having read the docs.

These checks test `~/.local/bin/herdr` and `~/.local/bin/hunk` by path rather than
with `command -v`, because nothing in the installer puts `~/.local/bin` on PATH
during the run - the `.zshrc` guard only applies to shells started afterwards. A
`command -v` there would have reported a failure on a perfectly good install.

Separately, the layout functions now print a one-line note for any command they
are about to start that is not on PATH, then build the layout anyway. This repo
installs no coding agent, so on a fresh machine `hdl` starts `claude` and gets
nothing; a pane that only says "command not found" is a puzzle, and a pane with a
note above it is not. Same for `nvim` and `hunk` when their options were off.

Added (2026-09-16) - the other three quarters of the agent workspace: **dev
layout functions**, **Neovim with LazyVim**, and **Hunk**.

Herdr gave us panes and a sidebar that reports agent state. It has no file
browser - its `goto` action is a session navigator, not a file picker - and
nothing in it shows the code an agent is writing. Those are the two gaps this
closes, and neither turned out to be a herdr problem.

**The file tree is Neovim's**, drawn by snacks.explorer, which LazyVim ships on
`Space E`. It only looks like a herdr feature because it fills a herdr pane. The
config is the upstream LazyVim starter, cloned once and then left alone - not
vendored here, because the starter is meant to be forked and `copy.sh` replaces
config directories wholesale, which would bury your own `lua/plugins/*.lua` on
every re-run.

`neovim.sh` installs `tree-sitter-cli`, `stylua` and `shfmt` from the repos
instead of leaving them to mason.nvim, and that is not a style preference. mason
installs asynchronously inside a running nvim; the headless `+Lazy! sync` exits
as soon as lazy is done and kills those installs mid-flight. The test machine
ended up with mason logging "Neovim is exiting while packages are still
installing" and nvim-treesitter reporting a hard `❌ tree-sitter (CLI)` - no
parsers, no highlighting. pacman installs them synchronously and there is nothing
left to race. Parsers stay lazy: on treesitter's `main` branch they arrive per
language on first open, which a headless run cannot trigger anyway.

**Hunk is the review half.** `hunk diff --watch` renders the working tree as a
file-by-file review stream and re-renders as the agent writes. Like herdr it is
not in the repos or the AUR, and upstream's install is `curl | sh`, which this
repo does nowhere else - so `hunk.sh` resolves the GitHub release, verifies the
tarball against the published `SHA256SUMS`, and installs the binary the same
checked way `herdr.sh` does. A mismatch installs nothing.

**The layouts** are ported from Omarchy Quattro's `default/bash/fns/herdr`
(omacom/omarchy, MIT, DHH): `hdl` (editor, agent, terminal), `hds` (that plus a
permanent hunk pane, minus the terminal), `hdlm` (one tab per subdirectory), `hsl`
(a grid all running one command). They drive herdr's socket API rather than its
keybindings, so they are indifferent to our keymap differing from his.

The port is zsh and his are bash, and that is load-bearing rather than cosmetic.
**zsh arrays are 1-indexed.** His `hsl` walks columns with
`for (( index = 0; index < cols; index++ ))` over `${columns[index]}`, which under
zsh reads an empty slot on the first iteration and never reaches the last column -
it would have silently built one column fewer than asked, with no error. The loop
here runs `1..cols` and the extra-row test moved from `<` to `<=` to match.
Verified against 13 pane counts from 1 to 25. Two smaller changes: the agent
defaults to `claude` where his `hds` hardcodes `opencode`, and the editor is named
`nvim` outright rather than `$EDITOR`, which is `vim` here - these layouts exist
for a file tree vim does not have.

All of it was installed and exercised on the live machine before any of it was
written to the repo: `hds` built in a throwaway workspace came up as
nvim / zsh / hunk / claude across four panes, and the workspace was closed again.

Added (2026-09-15) - **Herdr**, the terminal workspace manager the agents run
in, is installed and configured by the installer (`herdr="ON"` in the preset).

Herdr is not in the repos or the AUR, so `install-scripts/herdr.sh` reads
`herdr.dev/latest.json` for the current release's URL and sha256 and installs the
static binary to `~/.local/bin/herdr`. Reading the manifest rather than pinning a
version means a fresh install is never born stale. The sha256 is verified before
install and a mismatch installs nothing - this is the one thing in the repo that
comes from outside a package manager, so that hash is the whole integrity story.
An unreachable herdr.dev skips the component and records it for
`02-Final-Check.sh` instead of failing the run.

The split of ownership is the part worth remembering: `herdr.sh` owns only the
binary, the systemd user unit (it needs an absolute `ExecStart`) and the
`__HOME__` substitution. The config, the two sounds and the four `herdr-*`
helpers are dotfiles. That is why `install.sh` runs `herdr.sh` *after*
`dotfiles-main.sh` - the other order substitutes paths into a file that is not
there yet, and then `copy.sh` drops the untouched template on top.

`config.toml` is templated with `__HOME__` because Herdr's `[[keys.command]]`
entries take a command string, and a tracked dotfile cannot carry one machine's
`$HOME`. `herdr-workspace-numbers.service` exists because Herdr has no built-in
workspace-number token and the custom `$num` the sidebar reads lives in workspace
metadata, which does not survive a server restart.

`ALT + Tab` is unbound in `UserKeybinds.lua`. Hyprland binds it to
`window.cycle_next` by default, and a compositor bind is swallowed before any
application sees it, so Herdr could never have received the key otherwise. Window
cycling stays on `SUPER + J` / `SUPER + K`.

`CARGO_TARGET_DIR` is now set in `.zshrc`: Herdr's worktrees under
`~/.herdr/worktrees` each get their own cargo `target/`, ~20GB apiece on a large
Rust repo, which fills a 225GB disk in about three branches.

Fixed (2026-09-15) - `~/.local/bin` is now put on `PATH` by `.zshrc`, with a
duplicate guard.

Nothing in the repo had ever done this. It went unnoticed because every script
the dotfiles install there is invoked by absolute path - `config.toml` uses
`__HOME__/.local/bin/...`, the systemd unit uses `%h/...`, and `pokefetch-merge`
is never called bare - and because on the machine this was written on the
directory was on `PATH` by accident, via the `~/.local/bin/env` shim that uv
drops and `.zshrc` sources if it happens to exist. uv is not installed by this
repo. So on a genuinely fresh machine the herdr binary would have been installed
correctly and `herdr` would still have been "command not found", which is exactly
the kind of thing that only shows up on the next real install.

Changed (2026-09-15) - the clipboard picker (`SUPER + ALT + V`) is set in
**JetBrains Mono** and its text is neutral.

Terminess is right for the bar - short fixed labels on one row - and wrong here.
The picker renders arbitrary copied text at paragraph length and small size,
which is the one thing a bitmap-derived terminal face is not built for.
`Theme.fontFamilyContent` is the new role for surfaces like this; the bar keeps
`Theme.fontFamily`. The Nerd Font variant is named deliberately, because the
picker draws nf-md glyphs beside the text and the bare family has none.

The picker also used `colDim` and `colMuted`, and those carry the wallpaper's hue
at **full saturation** - `atLeast()` only floors lightness, it does not
desaturate. That is a whisper on a few short bar labels and the whole point of
it, but across a large centred surface it meant the entire picker read as orange
on a red wallpaper. It now uses the desaturated pair: `colWhite` for the selected
row, `colGrey` for everything else, matching the bar's own white-active/grey-idle
rule. Separators use `colSeparator`, which was already that grey. The rule is
written into the bar's CLAUDE.md so the next large surface does not repeat it.

Fixed (2026-09-15) - the night light toggle did nothing visible. hyprsunset was
starting and stopping correctly the whole time and the state file was right; the
bar's icon was simply stuck. Same `FileView` bug as the battery pills:
`NightLight` read its state file with `blockLoading`, so the `reload()` in
`onFileChanged` returned the contents from *before* the toggle, every time. Once
the file had said "on", `applyState` never saw "off" again and the icon latched
white.

The `onLoadedChanged` handler sitting beside it was assumed to re-apply the fresh
value and does not: that signal fires on the transition *into* `loaded`, and after
the first read `loaded` is already true, so a `reload()` never re-emits it. The
pattern looks belt-and-braces and is stale every time after the first.

`blockAllReads: true` on `NightLight` and on `CenterInfo`'s three watched files
(timezone, weather city, weather cache), which had the same quiet version - the
weather cache was parsed one write behind. Verified with six consecutive toggles:
six correct state changes, where before the icon never moved.

Fixed (2026-09-15) - the audio card's output devices were marked with a hard
drive. The glyph was `nf-md-speaker` (U+F04C3), which is semantically right and
visually wrong: it draws a studio speaker *cabinet* - a rounded box with a small
circle above a large one - and at the card's size that reads as a drive bay. It
also disagreed with the bar, which has always used `nf-md-volume_high` (U+F057E)
for the very same device, so one plain speaker output was drawn two different
ways depending on where you looked. Both now use U+F057E. The headphone,
bluetooth and monitor marks in that set were already legible and are unchanged.

Added (2026-09-15) - **battery card and charge limit**. The battery widget was
one number (`Battery.sh` in a `Process`, per screen) and a dropdown that repeated
it. It is now a `BatteryState` singleton plus two renderers:

- **`BatteryState.qml`** holds every battery reading for the whole shell. One
  `FileView` per pack on `uevent` - which carries STATUS, CAPACITY, ENERGY_*,
  POWER_NOW and CYCLE_COUNT in a single KEY=VALUE blob, so a whole battery costs
  one file rather than nine - and no subprocess at all after startup. The trigger
  stays `udevadm monitor`, because sysfs attributes raise no inotify events and a
  `FileView` with `watchChanges` would bind and then never fire. On this
  two-screen desk that is **one** monitor process where the power-profile,
  bluetooth and network widgets each run two
- Level is **energy-weighted**, not the mean of the pack percentages. The old
  average hid the fact that this T480's internal pack holds 10.7Wh against the
  removable one's 19.7Wh; two packs at 100% and 20% are not "60%" of anything you
  can run on. `charge_*` in uAh is normalised to `energy_*` in uWh, so the card is
  not blank on the many machines that report the other way round
- **The card** (`BatteryPanel.qml`) ports Omarchy Quattro's power panel
  (omacom/omarchy, MIT, DHH): capacity, cycles, draw, time, a fill bar and the
  "holding" state, in this bar's roles and its `GridLayout(columns: 4)`. Their
  power-profile picker is left out - this bar already has one. It adds **health**
  (`energy_full / energy_full_design`), which upstream does not show and which is
  the number that actually predicts a dead pack: BAT0 here is at 239 cycles and
  **44%** health while BAT1 is at 566 cycles and **82%**. Where there is more than
  one pack, each gets its own row
- **The charge limit is new work, not a port.** Omarchy *reads*
  `charge_control_end_threshold` and displays it; nothing in that repo writes it.
  Pills for 60% / 80% / Full, and three pieces behind them installed by
  `install-scripts/battery_charge_limit.sh`: a root-owned helper at
  `/usr/local/bin/battery-charge-limit` (those sysfs files are root-writable only
  and a QML `Process` has no tty to prompt on), `/etc/battery-charge-limit.conf`
  to remember the choice, and a oneshot unit that re-applies it at boot **and
  after resume**, because a sysfs write does not survive a reboot and some
  firmware clears the threshold on wake. Start threshold is written at `end - 5`
  so the pack does not re-top on every fraction of a percent it self-discharges;
  the write order clears start first, because `thinkpad_acpi` rejects a start
  threshold that is not below the end one, so raising and lowering the limit need
  opposite orders
- **No limit is set for you.** The conf is seeded with whatever the hardware is
  already doing and the unit is a no-op until you pick something. A machine that
  travels wants the full pack, and an installer that decides 60% on its own is a
  laptop that dies in a meeting
- Why it is worth having: cycling is not the only thing that wears a cell. Held
  at 100% it sits at ~4.2V and its electrolyte oxidises at that potential whether
  or not current is flowing, faster the warmer it is - which is why a pack that
  lives on mains can lose half its capacity with the cycle counter barely moving,
  exactly as BAT0 here did. A threshold is the fix; it is also only a *charge*
  limit, so a pack already above it stays there until the machine actually runs
  off it, and the card says so rather than reporting "Holding at 60%" next to 97%
- Machines with no `charge_control_end_threshold` (desktops, and laptops whose
  vendor never wired it up) get nothing installed and the card hides the control.
  `colAlert` is spent on one state only - actually discharging and at or below
  15% - so a pack parked at its limit is not coloured like a problem
- `Theme.colBright` turned out to be documented in the bar's CLAUDE.md but never
  defined in `Theme.qml`, and nothing used it. The health ramp uses `colGrey` for
  the middle tier instead; the doc is corrected
- The limit pills felt laggy, and the measurement said why: the threshold sysfs
  files are **ACPI calls**, not cached kernel values - **1.07ms** a read against
  **47us** for the whole of `uevent`. The pill was waiting for sudo (~20ms), the
  helper (~14ms) and a 4.3ms four-file re-read before its 130ms fade could start,
  about 170ms to confirmation. Now `setLimit()` records the click in
  `pendingLimit` and the pills bind to `effectiveLimit`, which prefers it, so they
  move on the click; the pending value is dropped when the re-read lands, so a
  limit the firmware clamped moves the pill back rather than lying
- Dropping the threshold reads from the 60s tick was tried as part of that and
  **reverted**: the limit is what decides whether the bar shows "holding" or
  "full", so a limit set from a terminal or by TLP left the wrong glyph in the bar
  until someone opened the card. 4.3ms a minute is 0.007% of a core and cannot
  drop a frame. What the ACPI cost really rules out is paying it on the click path
- That was only half of it. The pills still needed **two clicks**: the first did
  nothing and the second applied. The cause was `FileView`, and it was a repo-wide
  misunderstanding this file's own guidance had encouraged - **`blockLoading: true`
  makes only the *initial* load synchronous**. After that, `reload()` starts an
  asynchronous read and `text()` keeps returning the previous contents until it
  lands, so `reload(); text()` reads the value from the refresh *before* this one.
  Measured: three `reload()` + `text()` pairs in the same event-loop turn all
  returned the stale value. So the write landed, the read after it returned the
  pre-write value, `pendingLimit` was dropped in favour of it, and the pill
  snapped back - indistinguishable from the click having been ignored. The fix is
  one word, **`blockAllReads: true`**, which makes every read synchronous. Verified
  by driving `setLimit()` in a loop: 60 -> 60 -> 80 -> 100, each read back
  correctly on the first call, where `80` after `60` used to fail
- **`SystemStats` had the same bug**, quietly: `/proc/stat`, `/proc/meminfo` and
  the hwmon sensor were all read with `blockLoading`, so every CPU, memory and
  temperature reading in the bar was one 5s tick old. Fixed the same way.
  `CenterInfo` and `NightLight` were left alone at first on the belief that their
  `onLoadedChanged` handler re-applied the fresh value. It does not - that signal
  fires on the transition *into* `loaded`, which has already happened - so both
  were stale too. Fixed in the follow-up below.
  The bar's CLAUDE.md said `blockLoading: true` "makes `reload()` + `text()`
  synchronous, which is what you want for `/proc`" - that is the opposite of true,
  and is corrected

Added (2026-09-14) - four bar widgets, functionality taken from Omarchy Quattro
(omacom/omarchy, MIT, DHH) and rebuilt in this bar's style. None of his code,
styling or plugin scaffolding was copied; the ports keep the monochrome palette,
`Theme.col*` roles, Terminess, and the existing `DropdownWidget` notch card:

- **Audio card** on right-click of the volume readout, replacing a `pavucontrol`
  launch. Output and input device pickers with levels, and a level per running
  application, read straight from `Quickshell.Services.Pipewire` - no polling and
  no subprocess. Left-click still mutes and the wheel still adjusts;
  `DropdownWidget` grew a `triggerButton` and hands non-trigger clicks back, so a
  widget keeps its own gestures. Two details are load-bearing and carried over
  deliberately: the Repeaters are fed *copies* of the PipeWire lists behind a 75ms
  debounce (rebuilding one from inside a node-removal signal crashes the PipeWire
  service), and `node.properties` is read only once a node reports `ready`
- **Network card** on right-click of the wifi icon, replacing `nm-connection-editor`.
  Link quality, IP/gateway/DNS, live throughput and latency, a DNS provider picker,
  the radio toggle, a speed test and a share-QR. Facts sit two to a row in a
  `GridLayout(columns: 4)`. `scripts/network-status.sh` reports the **radio and the
  default route separately**: with WireGuard up the route interface is the tunnel,
  so keying SSID and signal off it - as upstream does - drops them for as long as
  the VPN is connected. It reads the radio through `nmcli`, not `iw`, which is not
  a dependency of this repo and is not installed. `scripts/network-speedtest.sh`
  **stops on its own** rather than running until killed, so a card closed mid-test
  cannot leave eight curl workers saturating the link
- **Claude Code usage** widget: an icon in the bar, and a card with the plan,
  every allowance the endpoint reports - including the **model-scoped weekly
  budgets that live in the `limits` array** rather than the top-level buckets,
  which is where the limit nearest to being spent usually is - tokens by day for
  the last week and by model since the oldest surviving transcript. The token
  reaches exactly one place, the Authorization header of Anthropic's usage
  endpoint. `AgentUsage` is a singleton, and the transcript scan caches per file
  by (mtime, size): 2.46s cold, 0.58s warm
- **Clipboard picker** on `SUPER + ALT + V`, replacing a rofi list that could only
  print text - a copied screenshot appeared as `[[ binary data 3 MiB png ]]`.
  Entries with inline thumbnails, a large preview, type to filter. **cliphist stays
  the store**: it was already installed and already capturing images, so only the
  picker changed. `clip-paste.sh` is kept from the old script, pasting into the
  window that had focus, which needs `wtype` - a silent dependency that was
  installed here but in no package list
- `components/Spinner.qml`, a ring of dots for indeterminate waits. Drawn rather
  than set in type: a Nerd Font spinner glyph turned with a `RotationAnimator`
  wobbles, because the ink is not centred in its character cell
- `qrencode` and `wtype` join `01-hypr-pkgs.sh` **and** `02-Final-Check.sh`. That
  check keeps its own hand-maintained list rather than reading the install array,
  so a package can be listed, fail to install, and still let the run reboot
  reporting success

Fixed (2026-09-14, the bar and screenshots):

- The bar was spending about **45% of a core on subprocesses**, now about 5%.
  Measured as the CPU its reaped children burn over a 40s window on two monitors:
  ~1790 jiffies before, ~200 after. `/proc` and the hwmon sensor are `FileView`
  reads; the clock stopped running `date` every second for a readout that changes
  once a minute; `WindowInfo` reads the Hyprland event payload instead of running
  `hyprctl | jq` on *every* raw event; CPU/memory and night light became singletons
  rather than running once per screen; and hardware monitors are gated on the
  hardware existing, since `visible: false` hides a widget without stopping it
- Screenshots that **save** - which is what bare `Print` uses - took ~2.6s to
  produce a sound and a notification, now ~400ms. `grim` was at its default
  compression (1647ms against 366ms at `-l 1`, for 0.5MB of disk), and a `sleep`
  sat between the capture and the notification in four places, waiting for a
  pipeline that had already finished. `SUPER + Print` now takes the same shot into
  the editor, and no path plays a shutter sound any more
- The night light glyph was `☀`, U+2600 - a plain Unicode character Terminess has
  no glyph for, so it was drawn by a fallback font and never matched its
  neighbours. It is `nf-md-brightness_4` now

Fresh-install audit (2026-09-14) - install.sh, all install scripts, copy.sh and the dots
were checked against this laptop; nothing blocked a fresh install, these did drift:

- Bluetooth auto-detection tests `rfkill` after `/sys/class/bluetooth/hci*`. A radio the
  bar had switched off (rfkill soft block, restored by systemd-rfkill at boot) has no hci
  directory and is invisible to lsusb, so on this very laptop `bluetooth="auto"` resolved
  to OFF. `usbutils` is now installed next to `pciutils`, so the lsusb fallback is real
- `bluetooth.sh` enables `bluetooth.service`, as this machine has it. It was left disabled
  "to save battery", but the bar toggles the radio itself, so a disabled service only meant
  Bluetooth was off after every boot until the glyph was clicked. `02-Final-Check.sh` now
  verifies bluez, the service and `/etc/sudoers.d/bluetooth-toggle` when bluetooth is selected
- `copy.sh` seeds `quickshell/bar/wallust-colors.json` from `defaults/` like the other five
  wallust outputs. The bar and the first `wallust run` start in parallel at first login, so
  without a seed the bar could load before the file existed and stay on its fallback palette
- `copy.sh` relinks `rofi/.current_wallpaper` on every run, not only on the first. `rofi/` is
  replaced wholesale, so a re-run used to leave six rofi themes without a background
- The passwordless-sudo outcome check greps `NOPASSWD: ALL`; a bare `NOPASSWD:` also matched
  the bluetooth toggle rule, so a failed wheel rule passed whenever bluetooth was selected
- `yay.sh`/`paru.sh` no longer run a second full upgrade straight after `pacman.sh`'s; the
  vendored `yay-bin` PKGBUILD is 13.0.1 (checksum verified against the release tarball), so
  yay is built once, not built and then rebuilt
- `fonts.sh` guards `fc-cache` against the inherited `set -e`; `ly_config.sh` reads
  `PIPESTATUS` directly instead of through an `if` whose body would have reset it
- Dropped packages nothing uses: `ttf-victor-mono`, `inotify-tools`, `umockdev`, `mercurial`

Performance (2026-09-14) - the bar stopped shelling out for things it can read itself:

- The quickshell bar was spending about **45% of a core on subprocesses**, and is now at
  about **5%**. Measured on the two-monitor setup as the CPU its reaped children burn
  (`cutime`+`cstime` on the running `qs -c bar`, `CLK_TCK` 100) over a 40s window:
  ~1790 jiffies before, ~200 after. Almost all of it was three mistakes, repeated
- Shelling out for a file: `CpuWidget`/`MemoryWidget` ran `sh -c "head -1 /proc/stat"` and
  `sh -c "free -m | grep Mem"` - three forks each - to read files this process can open.
  `/proc/stat`, `/proc/meminfo` and the hwmon sensor are `FileView` reads now, and the
  sensor path is resolved once at startup rather than re-probed with a shell loop every
  five seconds
- Polling something that announces itself: `CenterInfo` ran `date +%H:%M` **every second**
  to redraw a clock that changes once a minute, and `stat -c %Y` every second to hand-poll
  a cache file's mtime - four processes a second, per screen. The clock is native QML and
  resamples on the minute (and only shells out at all when the VPN widget has set a
  timezone); `timezone`, `weather_city` and `weather.json` are `FileView`s with
  `watchChanges`, so they update on inotify. `WindowInfo` ran `hyprctl activewindow -j | jq`
  on **every** raw Hyprland event, unfiltered - including the ten `activelayout` events each
  keyboard switch fires - to re-fetch a title the event payload already carried.
  `NightLightWidget` ran the hyprsunset script every 2s; that state lives in a file the
  script rewrites in place, so it is watched
- Doing it once per screen: `shell.qml` instantiates the bar per monitor, so every poll
  above ran twice here. CPU/memory and night light moved into singletons (`SystemStats.qml`,
  `NightLight.qml`) that the widgets render
- `visible: false` hides a widget but does not stop it, so the `nmcli monitor`, `udevadm
  monitor` and `dbus-monitor` behind wifi, battery and bluetooth kept running on machines
  without the hardware. Each is gated on the same `has*` property that hides the widget.
  `PowerProfileWidget`'s belt-and-braces poll went 3s -> 60s; its dbus-monitor is what
  actually reports a change
- Two behaviour fixes fell out: the window title now clears when the last window closes (it
  used to keep the stale one, because the old handler only assigned on non-empty output),
  and the memory readout is `MemTotal - MemAvailable`, which is the number `free` was
  printing anyway
- `config/quickshell/bar/CLAUDE.md` gained the priority order this establishes - event
  payload, then `FileView`, then a D-Bus/netlink monitor, then a timer - plus the rule that
  the bar is built once per screen, since its "Key Patterns" section previously said all
  system data comes from shell commands

Fixed (2026-09-14, continued review):

- `sudoers_nopasswd.sh`, `bluetooth.sh`: `if sudo install ... | tee` tests *tee's* status, which is 0 whatever the command did, so a failed sudoers install took the success branch and the run ended claiming a rule it had never written (`visudo -c` on the tree still passes - an absent file is valid sudoers). Both check `PIPESTATUS[0]` and confirm the file exists; the bluetooth one mattered more, since `02-Final-Check.sh` has no check for that rule
- `flag-preview.sh`: started `ly-dm` as root with `-c /tmp/ly-flag-preview`, a fixed path in world-writable `/tmp`, and ly's `config.ini` names commands ly runs. Moved to `/run`, which only root can write; its wait loop also had no `sleep`, so 60 iterations ran in milliseconds and the preview always reported "failed to start"
- `install.sh`: `docker.sh` was called unconditionally - the only component with no checkbox - so every machine got Docker and membership of the root-equivalent `docker` group. Now the `docker` option (default ON, so behaviour is unchanged), with an outcome check. Retired `sddm`/`sddm_theme` keys removed, and `load_preset()` now reports any preset key the installer does not act on, which a typo or a retired option used to hide
- `ScreenRecord.sh`, `Dropterminal.sh`: pid, pulseaudio-module and window-address state moved from `/tmp` to `$XDG_RUNTIME_DIR`; `VpnWidget.qml` passes the config name to `vpn-sync.sh` as a positional parameter instead of concatenating it into a shell string (a name with a space silently synced the wrong location)
- `WallpaperSelect.sh`: `modify_startup_config` runs before `apply_video_wallpaper`'s `mpvpaper` guard, so picking a video rewrote `Startup_Apps.lua` to launch a binary that was in no package list - the running session survived and the *next* login came up with no wallpaper, permanently. The check moved ahead of the rewrite, and `mpvpaper` joined `01-hypr-pkgs.sh`; both wallpaper scripts also guard the `exec` of the unshipped `scripts/sddm_wallpaper.sh`
- `Global_functions.sh`: colours were set with bare `$(tput setaf N)` under `set -e`. `tput` exits non-zero with no colour capability (`TERM=dumb`, or unset - serial console, cron, CI), so sourcing this file killed the sourcing script at line 7 before it ran a line, silently, while `install.sh` (same block, no `set -e`) carried on. Colours and `show_progress`'s cursor calls go through a `_tput` wrapper now
- `configs/WindowRules.lua`: the "Hyprland Settings" rule assigned `+Hypr_Settings` with an underscore while every rule that styles it matches `Hypr-Settings*` with a hyphen, so the tag was dead (upstream had the same typo under its own names)

Added (2026-09-14):

- `install-scripts/checksum-skip.conf` and an allowlisted retry for AUR source-checksum failures. `makepkg`'s "One or more files did not pass the validity check!" is now told apart from an ordinary build failure; a package named in that file is rebuilt once with `--skipchecksums`, anything else is reported by `02-Final-Check.sh` with the exact command. `wallust` is listed (Codeberg regenerates its release tarballs). An allowlist rather than a blanket retry because a mismatch is also what a tampered tarball looks like, and a PKGBUILD's `build()` runs as your user

Removed (2026-09-14):

- `config/hypr/scripts/Tak0-Autodispatch.sh` - a byte-identical duplicate of the `UserScripts/` copy, referenced from nothing; the `UserScripts/` one is kept, being a working standalone utility
- `config/hypr/scripts/RofiThemeSelector-modified.sh` - an upstream public-domain variant, unreferenced and superseded by `RofiThemeSelector.sh`, which is what `Quick_Settings.sh` calls

Fixed (2026-09-13, review of the whole install path):

- `install.sh`: `nouveau="auto"` followed GPU *detection*, so `nvidia="OFF"` plus the default `nouveau="auto"` on an NVIDIA machine blacklisted nouveau without installing the proprietary driver - no GPU driver at all. It now follows the resolved `nvidia` decision, as the preset comment always claimed
- `install.sh`: `00-base.sh`, `pacman.sh` and `locales.sh` exit non-zero on failure but the run ignored it and carried on - a failed full upgrade was followed by ~150 installs onto a partial upgrade. These three now abort the run (`run_required`)
- `ly.sh`: the post-install PIPESTATUS check could never fire (`install_package` returns 0 on failure); the package itself is checked now, and the other display managers are left alone when ly did not land
- Backup clutter on a clean install: `thunar.sh` pre-copied `gtk-3.0`/`Thunar`/`xfce4` and `zsh.sh` created `fastfetch/` before the dotfiles step, so `copy.sh` backed up four directories of identical content on every fresh run. Both now skip that when `dots` is selected, and `copy.sh` skips the backup whenever the existing directory is byte-for-byte the repo copy (a directory carrying runtime state - the first-boot marker, wallust output, the rofi wallpaper link - still differs and is still backed up)
- `copy.sh`: dropped `mpv` from the directory list; the repo has no `config/mpv`, so it warned on every run
- Removed `assets/hyprland-install/`, unused upstream leftovers nothing referenced

Added:

- Review pass (2026-09-13, four reviewers over the whole repo), fixed:
  - `limine.sh`: the enroll-failure rollback restored the first-ever backup (stale kernel hashes on a re-run) - now restores this run's pre-image; refuses to edit when enrollment is on but `limine-enroll-config` is missing; CRLF configs survive
  - `bios-logo/mod-bios-logo.sh`: the diff-range and header checks are now fatal and bounded to the logo's volume; `usb` resolves symlinks and requires `TYPE=disk`, refuses disks carrying system mount points or LUKS/LVM/RAID; free-space budget bounded to the volume; UEFIReplace exit status checked; unrecognised JPEG reports instead of exiting silently; the stick is unmounted on failure
  - `bluetooth.sh`: the sudoers drop-in is built in a temp file and validated with visudo (an empty `$USER` used to disable all sudo)
  - `02-Final-Check.sh`: quickshell and xdph checked only when selected (false fail); the nopasswd check looks for the rule instead of `sudo -n true`, which the installer's keepalive made always pass; limine check uses the same five paths as the installer
  - `install.sh`: cds to its own directory (relative `--preset` resolved first); sudo is authenticated before the first sudo call (Limine detection); explicit `bluetooth="ON"`/`rog="ON"` are no longer downgraded when detection misses; plymouth detection reads `/etc/mkinitcpio.conf.d/*.conf` too
  - swallowed exit statuses (`cmd | tee` tests tee): `pacman.sh -Syu`, `paru.sh -Syu`, `nvidia.sh` initramfs (now `limine-mkinitcpio` where present), `ly_config.sh` copies (now `install`, fatal), `01-hypr-pkgs.sh`/`ly.sh` PIPESTATUS, `locales.sh` locale-gen; `graphics.sh`/`ucode.sh` no longer die under `set -e` on an empty grep; `zsh.sh` tests for `oh-my-zsh.sh`, not the directory the plugin clones create
  - `services.sh`: `mdns_minimal` inserted before `resolve` (after it, it was never consulted); resolved's own mDNS responder disabled when avahi is installed
  - dotfiles: `WallustSwww.sh` reads the wallpaper path from `awww query` (the cache dir moved and the awk field cut names with spaces - wallust never refreshed after a wallpaper change); `initial-boot.sh` no longer cycles the keyboard layout at first login (with three layouts it landed on Spanish); `DarkLight.sh` no longer blanks the Qt colour scheme; `awww-daemon` is started in the background in the three scripts that could block on it; `copy.sh` backs up shell rc files and keeps the first-boot and wallpaper markers across a re-run; `vpn-sync.sh`/`vpn-reset.sh` use `sudo -n`, stop before writing caches when sudo refuses, and restore the machine's own saved timezone instead of Madrid; the lock scripts fall back to all monitors when the geometry generator fails
  - `make-wallpaper.sh` shebang, message and non-16:9 sizing; `verify-before-transfer.sh` runs from the repo
- `handy.sh` no longer writes its own copy of `UserScripts/handy-start.sh`, a second CTRL+SUPER+F8 bind and a second autostart handler over the dotfiles' versions. The copies had drifted (it checked `settings.json`, Handy writes `settings_store.json`), the copy lacked the missing-binary guard and first-login hint, and the autostart it appended baked an absolute `$HOME` path into a portable config. The script installs the packages and reports whether the dotfiles' launcher and bind are present
- `limine` preset option (`install-scripts/limine.sh`, `auto` = a limine.conf exists): applies the Limine theme and sets `timeout: no`. The one bootloader-config edit in the repo, added knowingly: backup as `limine.conf.pre-theme`, marked block + one line only, OS entries compared before/after with rollback, re-enroll if config enrollment is on
- `assets/limine/`: Limine boot-menu theme - a 4K KGB server-hall render used as delivered, green CRT palette, `theme.conf` global block, optional `make-wallpaper.sh` to paint a Cyrillic title into a copy (Limine's font has no Cyrillic); the two commands to apply it by hand. The live ISO's pretty menu was GRUB, the installed Limine ships bare
- `bios-logo/`: `mod-bios-logo.sh detect|build|usb` puts `LOGO.JPG` into a motherboard firmware image (finds the EDK2 Logo file, builds a same-format bitmap that fits the volume's free space, replaces it with UEFIReplace, verifies the tree is otherwise identical, prepares the FlashBack stick), plus a README with the per-vendor flash procedures and `boards.conf`. Verified on the TUF GAMING B650M-PLUS WIFI (BIOS 3886, USB BIOS FlashBack accepted the modified capsule)
- `plymouth` preset option (`install-scripts/plymouth.sh`, `assets/plymouth/soviet/`): a Plymouth theme with the repo logo on black instead of the CachyOS watermark over the motherboard logo. `auto` acts only where plymouth is already installed and hooked (CachyOS); it never edits `HOOKS` or the kernel command line

Fixed (first audit of a fresh-machine run against this machine):

- `Global_functions.sh`: `ISAUR=$(command -v yay || command -v paru)` under `set -e` killed any script that sourced it before an AUR helper existed. `locales.sh` runs before `yay.sh`, so on a fresh install the Russian locale was never generated and the clock, calendar and lock-screen date fell back to English with no error. Now `|| true`
- `01-hypr-pkgs.sh`: `librewolf-bin` → `librewolf` (the -bin package left the AUR when LibreWolf entered `[extra]`; every fresh run failed the final check and never rebooted, and there was no default browser). Added `vim`, which `01-UserDefaults.lua` names as `$EDITOR` but nothing installed
- `nvidia.sh`: `nvidia-dkms` → `nvidia-open-dkms` (the closed module packages are gone from the repos; the old name installed nothing while nouveau still got blacklisted)
- `services.sh`: enables `systemd-resolved` and points `/etc/resolv.conf` at its stub whenever `systemd-resolvconf` is installed. The shim is useless without the daemon, so a fresh machine connected but resolved nothing, and `wg-quick` failed on every `DNS=` line. This machine only worked because resolved had been enabled by hand
- `install.sh`: sudo is authenticated once up front, a `sudo -v` keepalive runs for the whole install, and with `nopasswd_sudo` selected the rule is installed *before* the first package — so a preset run never prompts again. Previously the 5-minute timestamp expired under the spinner and the run appeared to hang
- `install.sh`: aborts if no AUR helper exists after `yay.sh`, instead of running ~150 silent failures with an empty helper name
- `install.sh`: no `clear` before the final check (and none in `ly.sh` / `ly_config.sh`), so errors printed during the run are still on screen at the reboot countdown
- `02-Final-Check.sh`: outcome checks per selected component gate the reboot too — dotfiles in `~/.config`, `ly@tty2` enabled and config matching, zsh the login shell, `ru_RU.UTF-8` generated, resolved enabled, `sudo -n` working, icon/cursor themes extracted, `pokemon-colorscripts`/`handy` on PATH, `cups.socket` enabled. A dead `copy.sh` used to reboot into vanilla Hyprland with every package "installed"
- `initial-boot.sh`: sets the GTK `font-name` / `monospace-font-name` (JetBrainsMono Nerd Font 16) over gsettings; they lived only in this machine's dconf
- `Hyprland-Dots/wallpapers/`: ships all fourteen wallpapers in use here, not only the `sovietpunk/` four
- `pipewire.sh`: the second loop installed `$PIPEWIRE` (stale) instead of `$PIPEWIRE2`
- `yay.sh`: the post-build `-Syu` checked `tee`'s exit status; now `PIPESTATUS[0]`
- `copy.sh`: `mkdir -p ~/.config` before the user-dirs copies, not after
- `.bashrc` / `.bash_profile`: `~/.cargo/env` and `~/.local/bin/env` are sourced guarded, like `.zshrc` already did
- `verify-before-transfer.sh`: checks for `install.sh` next to itself rather than in `$PWD`
- README: swaync → dunst, backup suffix is `.backup-<timestamp>`, `verify-before-transfer.sh` described as the repo check it is, the LICENSE reference removed (no such file), new DNS section, sudo behaviour, `nvidia-open-dkms`, packages that moved to the AUR

Changed:

- Hyprland config migrated from hyprlang `.conf` to Hyprland's Lua format (`hyprland.lua`, `configs/*.lua`, `UserConfigs/*.lua`, animation presets, monitor profiles). Hyprland 0.55 deprecated `.conf` and 0.57 removes it; there is no switch to silence the startup warning, only the migration
  - Same file layout as before; `configs/Vars.lua` replaces the `$mainMod`/`$scriptsDir` variables, `UserConfigs/01-UserDefaults.lua` is a plain data table so shell scripts can read it with `lua`
  - `hyprctl keyword` and legacy `hyprctl dispatch <string>` do not exist under Lua, so every caller was rewritten to `hyprctl eval 'hl.config({...})'` / `hyprctl dispatch 'hl.dsp.…'`: ChangeBlur, ChangeLayout, GameMode, TouchPad, Dropterminal, Tak0-Autodispatch, IdleDpms, MoveWorkspaceWindows.py, SovietLockGen.py, WallpaperSelect, hypridle.conf, swaync, wlogout's exit button and the quickshell bar/overview QML
  - `KeyBinds.sh` / `KeyHints.sh` list the live binds from `hyprctl binds` instead of parsing config text; every bind carries a description
  - Number-row workspace binds are by keysym (`SUPER + 1`) rather than keycode — identical keys on us/es/ru, and `hyprctl binds` cannot report keycodes for Lua binds
  - `KeybindsLayoutInit.sh` removed: SUPER+J/K are plain binds now
  - wallust renders `wallust-hyprland.lua` (a Lua module) instead of a `.conf`; the seed in `defaults/` follows
  - Two animation presets clamped to Lua's limits (`borderangle` speed 180 → 100, one bezier point 6.9 → 2); `XF86AudioPlayPause` bind dropped (the keysym never existed)
  - `TouchPad.sh` finds the touchpad through udev instead of a hard-coded ASUS device name that never matched
- Clipboard manager (`SUPER ALT V`) pastes the chosen entry into the focused window (Ctrl+Shift+V in terminals, Ctrl+V elsewhere) via `wtype`
- Bar: layout widget and switcher ignore `activelayout` events from virtual keyboards (`hl-virtual-keyboard-*`) — every `wtype`/Handy paste used to open the layout popup and flash "ER"/"NO"
- README: the VPN-configs section moves `/etc/wireguard` between machines as a `gpg --symmetric` (AES-256) archive piped straight from `tar`, so the file can sit in cloud storage; fixes the permissions on the old machine first, and checks `sudo -n` and `systemd-resolved` before testing the tunnel

Added:

- Soviet-brutalist TUI lock screen, replacing the stock blurred-wallpaper hyprlock
  - Deliberately matches the **ly** login screen (`assets/ly/config.ini` with `lang = soviet`), so login and unlock look like the same machine: pure black, one monospace face, block-glyph clock, Russian labels
  - `config/hypr/scripts/SovietLock.py` — draws the bordered status panel, the Russian date line and the key-hint footer, emitted as one block with real newlines (hyprlock ignores literal `\n` in a `text =` field and only renders multi-line output from `cmd[...]`)
  - `config/hypr/scripts/SovietClock.sh` — the ly-style bigclock in block glyphs
  - Panel carries everything the old screen showed plus kernel, load, memory and AC state; wrong password gives ly's own `НЕВЕРНЫЙ КОД ДОСТУПА · ПОПЫТКА N` in red
  - Keyboard layout is shown on its own panel row and is clickable, dispatching `global quickshell:layoutNext` so the bar's MRU ordering and OSD stay in sync
- Per-monitor widget generation — the lock screen sizes itself to any display
  - `config/hypr/scripts/SovietLockGen.py` rewrites `config/hypr/hyprlock-monitors.conf` from `hyprctl monitors` before every lock, emitting one widget set per attached monitor, so a 1080p laptop and a 2K external each get their own font size from one file
  - `hyprlock.conf` holds no geometry at all (183 → 53 lines), only colours, background and cursor, and `source`s the generated file
  - Font size is searched, not solved: the largest that keeps the stack inside 85% of height and the panel inside 40% of width. Verified by rendering at 720p, 1080p, 1440p and 4K, with every overlaid widget landing 0px off its panel row
  - Text metrics come from Pango, the engine hyprlock renders with, with an exact metrics table baked in for fonts 8–44 so no `python-gobject` dependency is added — output is byte-identical either way
  - A machine-agnostic seed of the generated file ships in the repo, because a missing `source =` target makes hyprlock render a blank screen on a fresh machine
- `config/hypr/scripts/IdleDpms.sh` — idle-blanking policy: the screen stays lit while locked *and* on AC, and blanks as before in every other case
- `config/hypr/scripts/LockRun.sh` — hypridle's `lock_cmd`; records hyprlock's output and exit code to `~/.cache/hypr-logs/hyprlock.log`, keeping one previous generation. The exit code is what distinguishes hyprlock crashing from hyprlock choosing to quit
- `config/hypr/scripts/SessionLogKeep.sh` — mirrors ly's session log, which ly truncates at every login, so a failed session leaves evidence
- Whole-workspace move — `$mainMod ALT + <1-0>` sends *every* window of the current workspace to that workspace and follows it there, with the tiling layout rebuilt window for window
  - `config/hypr/UserScripts/MoveWorkspaceWindows.py` — Hyprland exposes no way to read or write the dwindle tree, so the layout is recovered from the window rectangles: they always form a guillotine partition, and a recursive cut search turns them back into the split tree that produced them
  - The tree is replayed in the target workspace as a pre-order sequence of `focuswindow` + `layoutmsg preselect r|d` + `movetoworkspace`, then the split ratios are restored with `resizewindowpixel exact` (`splitratio` no longer exists in 0.56.2). Verified at 0px position and size error on a five-window mixed tree with hand-mangled ratios, down to a 94px-wide sliver
  - Naive moves are cursor-dependent, which is what made the layout look scrambled: with `dwindle:force_split = 0` dwindle takes both the split side and the node to split from the pointer, so the same move gave a different layout depending on where the mouse sat. The script pins `dwindle:force_split` and `animations:enabled` for the duration and restores both in a `finally`, so the rebuild is invisible and mouse-independent
  - Floating windows keep their exact geometry, a fullscreen window keeps its state *and* the tile hidden underneath it, and merging into a populated workspace scales the incoming tree into the slot it receives instead of squeezing it to 61px slivers. Grouped/tabbed windows fall back to a plain batch move, and a cross-monitor move (2560x1440 → 1920x1080) keeps the proportions within 0.8%
  - Takes ~1s for five windows; `--simple` skips the reconstruction, `--follow` is what the binds pass, and a source workspace can be named explicitly (`MoveWorkspaceWindows.py 2 5` moves 5 into 2 without leaving the current workspace)
- Capture dialogs for screen recording and screenshots, in the style of the keyboard-layout OSD rather than a rofi list
  - `config/quickshell/bar/components/RecordOsd.qml` on `$mainMod SHIFT R` and `ShotOsd.qml` on `$mainMod Print` / `$mainMod SHIFT S`, both centred layer-shell boxes over a dimmed desktop: two 283x202 buttons (whole monitor / drag a region), then the monitor picker, which is hidden when only the laptop panel is attached
  - State lives in `RecordState.qml` and `ShotState.qml`; the capture itself is still `scripts/ScreenRecord.sh` and `scripts/ScreenShot.sh`, so the dialogs and the bare keybinds cannot drift apart. Both dialogs take keyboard focus: `F` whole screen, `R` region, `W` active window, `Esc` dismiss, plus `S`/`M` for the recorder's audio switches and `E` for satty
  - `$mainMod SHIFT R` pressed *while* recording stops the recording instead of opening the dialog, so the one-press stop survives. Recording state is polled back out of `ScreenRecord.sh --status` rather than assumed, so a wf-recorder that died on startup does not leave the UI claiming to record
  - `ShotState.settleMs` (300ms) waits for the overlay to leave the screen before grim runs, comfortably above the 160ms fade. Verified by counting pixels of the panel's exact background colour: ~183,300 while the dialog is up, 3,743 in a capture taken from it, against 2,567 in a clean grab
  - `config/quickshell/bar/Monitors.qml` — one shared monitor list behind both dialogs, replacing a `hyprctl monitors` query per dialog. `resolveTarget()` keeps a remembered monitor only while it is still attached and otherwise falls back to the focused one, so neither dialog can aim at a display that has been unplugged
  - `BigButton.qml` and `ToggleRow.qml` are shared by both dialogs
- System-audio and microphone switches on the recording dialog, persisted to `~/.cache/screenrecord_audio` so the bare keybinds record with the same setting
  - wf-recorder accepts a single `-a` device, so "both" cannot be passed through: `ScreenRecord.sh` loads a `module-null-sink` plus one `module-loopback` from the default sink's monitor and one from the default source, records the null sink's monitor, and unloads all three on stop
  - Teardown also matches modules by sink name, not just the ids it recorded, so a crashed run cannot leave loopbacks behind — this machine has hit the pulse client cap before and lost audio to leaked `pactl` children
  - All four states verified end to end (`none`, `system`, `mic`, `both`): the first produces a video-only file, the rest an `aac` stereo track, and `both` measured -17.9 dB mean / -5.6 dB peak with a test sound playing rather than a silent track. `pactl list short modules` was clean after every run
- `ScreenShot.sh --monitor [output]` — a shot of one whole monitor, defaulting to the focused one
- Bare `Print` takes an immediate shot of the monitor the *pointer* is on, via `ScreenShot.sh --mouse`. Deliberately the pointer and not the focused monitor: those can sit on different screens, and "the screen my mouse is in" means the pointer. `output_at_cursor()` resolves `hyprctl cursorpos` against the monitor rectangles, dividing by `.scale` because hyprctl reports positions in layout coordinates but sizes in pixels. Verified with focus and pointer deliberately split — pointer on the 2560x1440 monitor, focus on the 1920x1080 panel — which captured 2560x1440

Changed:

- Notifications now split by kind: anything a person sent you waits until it is clicked (left click dismisses one, middle click dismisses all), while feedback for something you just did - a screenshot, a recording, a toggle - fades on its own. `config/dunst/dunstrc` had been holding *everything* open with a catch-all `[never_expire]` rule, which made a touchpad toggle as sticky as a direct message. The catch-all is gone. There are three lifetimes now. A toast that only confirms an action you just took - a screenshot, a recording starting or stopping, the handy transcription toggle, satty saving - lasts 1s, because you already know what you did: `[flash_*]` rules set `override_dbus_timeout = 1s`, matching on the `x-canonical-private-synchronous` stack tags the scripts already send (`shot-notify`, `record-notify`) and on summary or body for the paths that send none. The handy toggle is matched on its body rather than its "Handy" summary, so `handy-start.sh`'s first-run "pick a model" hint keeps its 8s. Everything else unclassified gets the global `timeout`, now 5s - the remaining toggles (touchpad, gamemode, blur, layout, theme) land here. Staying on screen is now opt-in, through three rules that each set `override_dbus_timeout = 0` - the only thing that beats a client's own requested duration - plus `set_transient = no`, so a client cannot mark a notification transient and have it expire anyway: `[messages]` matches chat clients by `appname`, `[messages_by_category]` catches any client that labels itself with the freedesktop `im`/`email` categories, and `[critical_never_expires]` holds errors from any source. The match is on appname because that is the field that actually separates the two classes here - every script in this repo notifies through `notify-send` and reports that name, while a chat client reports its own; `dunstctl history` prints the appname of anything worth adding to the list. `ignore_dbusclose = true` and `notification_limit = 20` stay: an app still cannot withdraw a message before it has been read, and the queue is still generous because the persistent class only drains as it is clicked away. Note that `override_dbus_timeout = 1000` would have meant 1000 *seconds*: dunst reads a bare number as seconds, and `dunstctl rules` prints the parsed value in microseconds, which is how to check it. Verified live against a running dunst 1.13.2 by replaying the exact `notify-send` command lines the scripts use: the screenshot, recording, satty and handy-toggle toasts were all in history by 2s despite asking for 1.5-10s, "Gamemode: enabled" died at 5s, handy's model hint kept its 8s, and Slack- and Telegram-named notifications requesting 500-1000ms were still on screen at 30s, as was a critical one. Disable temporarily with `dunstctl rule messages disable`
- Going idle no longer locks the session. `hypridle.conf`'s screenlock listener (10 min → `loginctl lock-session`) is commented out, so the lock screen is only raised deliberately with `CTRL+ALT+L`. Idle still blanks the display at 10.5 min via `IdleDpms.sh`, it just leaves the session unlocked; `before_sleep_cmd` still locks before suspend, which is a separate path
- The bigclock moved from `SovietLock.py --clock` to `SovietClock.sh`. It is the one widget hyprlock re-runs every second per monitor, and Python's interpreter startup dominated its cost: ~45 ms a run became ~5 ms. Measured end-to-end as hyprlock's own CPU over a 60s lock, which includes re-reading and re-rendering the label rather than just running the command, that is 7.4% → 2.4% of one core per monitor, so a locked two-monitor session costs ~4.7% instead of ~14.8%. A hyprlock with every widget static uses no measurable CPU, so the clock accounts for the entire cost of a locked screen, and ~18 ms of the remaining 23.5 ms per tick is hyprlock's own work rather than the script's. The shell version forks nothing (the time comes from bash's `printf` builtin, not `date`) and its output is byte-identical for all 86,400 times of day
- `SHIFT_L+ALT_L` in `configs/Keybinds.conf` now dispatches `global quickshell:layoutNext` like its `ALT_L+SHIFT_L` counterpart, so ALT+SHIFT switches layout whichever modifier is pressed first
- Recording and screenshot filenames are now `%Y-%m-%d_%H-%M-%S`, so name order is time order. They were `%d-%b_%H-%M-%S`: day first, no year, and a *localized* month name. `config/environment.d` deliberately sets `LC_TIME=ru_RU.UTF-8` for the graphical session, and it has been other locales before, so `~/Videos/Recordings` held German, English and Russian month abbreviations side by side (`03-Mai`, `15-Mär`, `11-Feb`, `10-сен`) and sorted by name put May before July. Filenames should not depend on a locale setting whose whole purpose is the on-screen calendar. The 24 existing recordings were renamed off their mtimes rather than by parsing three languages of month abbreviation, with the reversal kept as a script; name-sort and mtime-sort of the folder are now byte-identical under `diff`
- `ScreenShot.sh`'s satty path had a *third* format, `Screenshot_%Y%m%d_%H%M%S.png`, passed to `--output-filename` and so applied by satty rather than the script. Now aligned with the rest
- `$mainMod Print` and `$mainMod SHIFT S` open the screenshot dialog; `$mainMod SHIFT R` opens the recording dialog. The direct paths all survive — `$mainMod SHIFT Print` (region), `$mainMod CTRL`/`CTRL SHIFT Print` (5s/10s), `ALT Print` (active window), `ALT R` (record active window), `$mainMod CTRL SHIFT R` (stop) — and satty moved from `$mainMod SHIFT S` to `$mainMod ALT S`, which was free. `$mainMod S` (web search) and `$mainMod CTRL S` (window switcher) are untouched

Fixed:

- The lock screen showed weather that was 45 days old. It read `~/.cache/.weather_cache`, written only by `UserScripts/Weather.py` — run by `scripts/LockScreen.sh` and nothing else, so an idle lock never refreshed it and nothing refreshed it at all between manual locks. The bar meanwhile reads its own `~/.cache/quickshell/weather.json`, which quickshell refreshes hourly, so the two screens disagreed. `SovietLock.py` now reads the bar's file first and falls back to the legacy one only where quickshell is absent, parsing the tooltip markers that `weather-location.py` documents as a contract with `CenterInfo.qml`. As a side effect the location reads `TBILISI` rather than `GEORGE W. BUSH STREET, GEORGIA`
- A weather reading older than two hours (twice the bar's refresh interval) is now labelled with its age in the section header instead of being presented as current. Both fetchers have failed silently before — the bar's previous weather.com scraper broke when weather.com changed its CSS classes — and a stale reading shown as live is worse than no reading
- `scripts/LockScreen.sh` ran the weather fetch synchronously before `loginctl lock-session`, so `CTRL+ALT+L` waited on the network — measured at up to 3s, and able to block far longer on a dead network. It is now detached and capped with `timeout`, and only warms the legacy fallback
- `hyprlock.conf` — stray `}` left behind when an `image {` block was commented out, which made hyprlock log "Stray category close" on every lock
- `general:grace` does not exist in hyprlock 0.9.6 and was silently ignored, so there was never a grace period; it is set via `--grace` in `hypridle.conf` instead
- The battery row was printed twice on a two-battery machine, because `Battery.sh` loops `BAT0`–`BAT3` and prints a line per match. Each pack now gets its own row
- Clock digits sheared apart at some times: hyprlock centres each line of a multi-line label independently and Pango trims trailing whitespace before measuring, so rows are padded with non-breaking spaces. The clock also centres on its own ink rather than its character box, so a `1` in the first or last position no longer drifts the whole clock sideways
- Recording "the whole screen" recorded the laptop panel. `ScreenRecord.sh`'s fullscreen path called `wf-recorder -f <file>` with no `-o`, and wf-recorder does not default to the focused or the cursor monitor: with more than one output it prints `Please select an output from the list to capture` and reads stdin, where `eDP-1` is entry 1. Launched from a Hyprland `exec` bind there is no terminal, so it either exits on the spot or takes the laptop. Every path now passes `-o` explicitly, defaulting to `hyprctl -j monitors | jq -r '.[] | select(.focused) | .name'`. Confirmed against the recordings that prompted it — 1920x1080, the panel's exact resolution — and the fix verified by content, not just by size: frames from a capture of the external monitor match `grim -o HDMI-A-2` at 3.6% RMSE against 14.7% for `eDP-1`
- `$mainMod Print` never captured one screen either: `grim` with no `-o` grabs the entire layout, which on this desk is **4480x1440** — a 1920x1080 panel and a 2560x1440 monitor stitched together with the dead space between them. The dialog and `--monitor` both name an output

Removed:

- `config/hypr/hyprlock-2k.conf` — superseded by the generator, which covers every resolution and cannot drift out of sync with the 1080p file
- `config/hypr/scripts/Tak0-Per-Window-Switch.sh` and its keybind — it read `kb_layout` from `UserConfigs/UserSettings.conf` while this setup defines it in `configs/SystemSettings.conf`, so it exited immediately and had been dead since the quickshell layout switcher superseded it. Its focus listener also required `socat`, which this installer does not ship, and its single-listener guard could never match, so it leaked a listener per keypress
- `README-CUSTOM.md`, `INSTALLATION-ISSUE-SUMMARY.md`, `SETUP-COMPLETE-SUMMARY.md` and `commit-message.txt` — four scratch documents that only ever referenced each other, superseded by `README.md`
  - `README-CUSTOM.md` and `INSTALLATION-ISSUE-SUMMARY.md` told you to `cd ~/Documents/Arch-Hyprland`, a directory that does not exist and never did under that name here — 15 references between them, 17 of the lines being commands you would paste, including the `./diagnose.sh` invocation offered as the fix for a broken install
  - `SETUP-COMPLETE-SUMMARY.md` and `commit-message.txt` carried no wrong paths; they were session scratch ("I've updated your repo…", a staged commit message from 8 months ago) that was never meant to be committed
  - They also documented a workflow the repo abandoned: transferring the directory by USB or `rsync` rather than `git clone`, and SDDM rather than **ly**, as the thing that starts on boot
  - `INSTALLATION-ISSUE-SUMMARY.md` diagnosed a dotfiles-copy failure that has since been fixed, so the top-level docs of a public repo led with an unresolved bug report
  - `README-CUSTOM.md` claimed the volume widget watches `pactl subscribe`; `VolumeWidget.qml` uses `Quickshell.Services.Pipewire` and its comment records the move away from a `pactl subscribe` child process
  - Nothing outside the cluster linked to any of them, and `README.md` already carries the same troubleshooting steps with correct paths

## May 2026

Added:

- `handy.sh` install script for Handy offline speech-to-text
  - Installs `handy-bin` (AUR), `wtype`, `gtk-layer-shell`
  - Appends `CTRL+SUPER+F8` toggle keybind to `UserConfigs/UserKeybinds.conf` (idempotent — uses `notify-send` for feedback, then `handy --toggle-transcription`)
  - Writes `UserScripts/handy-start.sh` launcher that opens Handy visibly until a model is selected, then `--start-hidden` on subsequent logins (so the user sees the model picker on first login without the UI re-opening every boot)
  - Appends `exec-once = ~/.config/hypr/UserScripts/handy-start.sh` to `UserConfigs/Startup_Apps.conf`
  - Must run after `dotfiles-main.sh` (depends on the `UserConfigs/` files existing)
  - Wired into `install.sh` whiptail menu and `custom-preset.conf` (default `ON`)

## Dec 2025

Added:

- `qt5-quickcontrols2` to sddm.sh - User reported w/o this SDDM crashed on login
  Fixed:
- AGS v1
  - It now does the following:
  - Clone upstream AGS 1.9.0.
  - Stub out PAM/GUtils via pam.ts.
  - Build and install AGS.
  - Install the known-good launcher from install-scripts/ags.launcher.com.github.Aylur.ags.
  - Points /usr/local/bin/ags at that launcher.
  - AGS is no longer removed when you add quickshell.
  - AGS overview is a backup if quickshell overview fails.
- meson build errors
- `rofi-wayland` package changed to 'rofi'
- Add missing monitor scripts from Fedora-Hyprland PR #234

## 22 July 2025

- Updated sddm theme and script to work with the updated simple_sddm_2 theme

## 17 July 2025

- added quickshell script to replace ags for desktop overview

## 08 June 2025

- updated SDDM theme.

## 20 March 2025

- adjusted hyprland installation script. This is great for those who are using -git packages
- added findutils as dependencies

## 11 March 2025

- Added uninstall script
- forked AGS v1 into JakooLit repo. This is just incase Aylur decide to take down v1

## 10 March 2025

- Dropped pyprland in favor of hyprland built in tool for a drop down like terminal and Desktop magnifier

## 06 March 2025

- Switched to whiptail version for Y & N questions
- switched eza to lsd

## 23 Feb 2025

- added Victor Mono Font for proper hyprlock font rendering for Dots v2.3.12
- added Fantasque Sans Mono Nerd for Kitty

## 22 Feb 2025

- replaced eog with loupe
- changed url for installing oh-my-zsh to get wider coverage. Some countries are blocking github raw url's

## 20 Feb 2025

- Added nwg-displays for the upcoming Kools dots v2.3.12

## 18 Feb 2025

- Change default zsh theme to adnosterzak
- pokemon coloscript integrated with fastfetch when opted with pokemon to add some bling
- additional external oh-my-zsh theme

## 06 Feb 2025

- added semi-unattended function.
- move all the initial questions at the beginning

## 04 Feb 2025

- Re-coded for better visibility
- Offered a new SDDM theme.
- script will automatically detect if you have nvidia but script still offer if you want to set up for user

## 29 Jan 2025

- enhanced nvidia.sh to add additional systemd-bootloader entries for nvidia

## 16 Jan 2025

- updated nvidia.sh to install non-git libva-nvidia-driver

## 13 Jan 2025

- replaced polkit-gnome with hyprpolkitagent

## 12 Jan 2025

- switch to final version of aylurs-gtk-shell-v1

## 11 Jan 2025

- added cachyos-hyprland-settings to uninstall

## 06 Jan 2025

- added copying of modified fastfetch-compact for Arch
- default theme for oh my zsh theme is now "funky"

## 26 Dec 2024

- Removal of Bibata Ice cursor on assets since its integrated in the GTK Themes and Icons extract from a separate repo
- integrated hyprcursor in Bibata Ice Cursor

## 15 Nov 2024

- revert Aylurs GTK Shell (AGS) to install older version
- added aylurs-gtk-shell to uninstall

## 20 Sep 2024

- User will be ask if they want to set Thunar as default file manager if they decided to install it

## 19 Sep 2024

- Added fastfetch on tty. However, will be disabled if user decided to install pokemon colorscripts

## 18 Sep 2024

- dotfiles will now be downloaded from main or master branch instead of from the releases version.

## 14 Sep 2024

- remove the final error checks instead, introduced a final check of essential packages to ran Hyprland

## 08 Sep 2024

- Added final error checks on install-logs

## 07 Sep 2024

- added pulseaudio check
- added sof-firmware

## 29 Aug 2024

- switched over to non-git wallust package
- improved indentions on some install scripts

## 28 Aug 2024

- Added final check if hyprland is installed and will give an error to user

## 26 Aug 2024

- Set to uninstall rofi as conflicts with rofi-wayland
- added nvidia_drm.fbdev=1 for grub

## 14 Aug 2024

- added archlinux-keyring on base.sh

## 08 Aug 2024

- Increased to 1 sec delay for installing base-devel

## 07 Jul 2024

- added eza (ls replacement for tty). Note only on .zshrc

## 25 Jun 2024

- added fbdev=1 for nvidia.sh on `/etc/modprobe.d/nvidia.conf`. see here `https://wiki.hyprland.org/Nvidia/#drm-kernel-mode-setting`

## 26 May 2024

- Added fzf for zsh (CTRL R to invoke FZF history)

## 23 May 2024

- added qalculate-gtk to work with rofi-calc. Default keybinds (SUPER ALT C)
- added power-profiles-daemon for ROG laptops. Note, I cant add to all since it conflicts with TLP, CPU-Auto-frequency etc.
- added fastfetch

## 22 May 2024

- nwg-look is now in extra repo so replaced with nwg-look from nwg-look-bin
- change the sddm theme destination to /etc/sddm.conf.d/10-theme.conf to theme.conf.user

## 19 May 2024

- Disabled the auto-login in .zprofile as it causes auto-login to Hyprland if any wayland was chosen. Can enabled if only using hyprland

## 10 May 2024

- added wallust-git and remove python-pywal for migration to wallust on Hyprland-Dots v2.2.11

## 08 May 2024

- Adjusted sddm.sh since it does not respect preset.sh
- install.sh have been rearranged so it quits if user choose not to proceed

## 07 May 2024

- Minor typo change on nvidia.sh
- switch back to cava since installing cava-git keep it hanging (see known-issue on readme)

## 05 May 2024

- switched to rofi-wayland Extra Repo

## 04 May 2024

- separated fonts installation script for easy debugging

## 03 May 2024

- added python3-pyquery for new weather-waybar python based on Hyprland-Dots

## 02 May 2024

- Added pyprland (hyprland plugin)

## 26 Apr 2024

- Updated sddm.sh for Qt6 variant

## 23 Apr 2024

- Dropping swayidle and swaylock in favor of hypridle and hyprlock

## 20 Apr 2024

- Change default Oh-my-zsh theme to xiong-chiamiov-plus

## 16 Mar 2024

- added hyprcursor

## 1 Mar 2024

- replaced sddm-git with sddm

## 11 Jan 2024

- dropped wlsunset

## 05 Jan 2024

- Added a preset feature
- Added templates for contributing, and reporting, etc

## 01 Jan 2024

- Re-coded complete and test
- Added to spice up pacman.conf including adding of ILoveCandy on it :)

## 30 Dec 2023

- Install scripts reconstructed

## 29 December 2023

- Remove dunst in favor of swaync. NOTE: Part of the script is to also uninstall mako and dunst (if installed) as on my experience, dunst is sometimes taking over the notification even if it is not set to start

## 16 Dec 2023

- zsh theme switched to `agnoster` theme by default
- pywal tty color change disabled by default

## 13 Dec 2023

- switched hyprland to Extra Repo hyprland (both nvidia and non-nvidia). Seeing they are updating all the time :)

## 11 Dec 2023

- Changing over to zsh automatically if user opted
- If chose to install zsh and have no login manager, zsh auto login will auto start Hyprland
- added as optional, with zsh, pokemon colorscripts
- improved zsh install scripts, so even the existing zsh users of can still opt for zsh and oh-my-zsh installation :)

## 03 Dec 2023

- Added kvantum for qt apps theming
- return of wlogout due to theming issues of rofi-power

## 01 Dec 2023

- Added pipewire to install

## 30 Nov 2023

- switched to swaylock-effects-git as non-git does not seem to work

## 29 Nov 2023

- nvidia.sh edited to remove hyprland-nvidia-git as well

## 26 Nov 2023

- nvidia - Move to hyprland-git. see [`commit`](https://github.com/hyprwm/Hyprland/commit/cd96ceecc551c25631783499bd92c6662c5d3616)

## 25 Nov 2023

- drop wlogout since Hyprland-Dots v2.1.9 uses rofi-power

## 23-Nov-2023

- Added Bibata cursor to install if opted for GTK Themes. However, it is not pre-applied. Use nwg-look utility to apply

## 19-Nov-2023

- Adjust dotfiles script to download from releases instead of from upstream
