#!/usr/bin/env bash
# Restart the bar (SUPER+CTRL+B).
# StartBar.sh runs it as plain `rust-bar` (startup.conf), so the whole command
# line is matched (-x -f): not `rust-bar crt` or `rust-bar msg ...`, and not a
# shell whose command line merely contains "rust-bar". A new bar exits at once
# while the old one still answers on its socket, so wait for it to be gone. The
# old bar's StartBar.sh ends with it (SIGTERM is no crash); the new bar gets one
# of its own, which starts it again if it crashes.
pkill -x -f '(/usr/bin/)?rust-bar'
for _ in $(seq 1 20); do
    pgrep -x -f '(/usr/bin/)?rust-bar' >/dev/null || break
    sleep 0.1
done
mkdir -p "$HOME/.cache/rust-bar"
exec "$HOME/.config/hypr/scripts/StartBar.sh"
