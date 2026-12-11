#!/usr/bin/env bash
# Toggle the bar on/off (SUPER+CTRL+ALT+B). The whole command line is matched,
# as in RestartBar.sh. Hiding it ends its StartBar.sh too (SIGTERM is no crash).
if pgrep -x -f '(/usr/bin/)?rust-bar' >/dev/null; then
    pkill -x -f '(/usr/bin/)?rust-bar'
else
    mkdir -p "$HOME/.cache/rust-bar"
    # Under StartBar.sh, as at login: a bare bar that crashed stayed down, and
    # the polkit agent with it.
    setsid -f "$HOME/.config/hypr/scripts/StartBar.sh" >/dev/null 2>&1
fi
