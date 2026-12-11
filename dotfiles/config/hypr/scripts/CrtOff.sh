#!/usr/bin/env bash
# CRT power-off for the «ПУСК · ПУЛЬТ» power menu: every monitor's picture
# collapses to a line, then to a dot, and the screen stays black while the
# session goes down. Put in front of the command that ends it:
#
#     CrtOff.sh systemctl poweroff
#
# The animation is `rust-bar crt`, a mode of the bar binary - not the running bar.
# The command runs once the picture is gone. If it fails (an inhibitor, a refused
# reboot) the black overlay is taken down and the desktop comes back; if the
# overlay never starts, the command still runs after 3s.

dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/crt-off"
rm -rf "$dir" && mkdir -p "$dir"

# The collapse starts from one frame of each monitor, exactly as it stands.
# PPM, not PNG: grim spent 658ms compressing a 1080p PNG, 37ms writing this.
while read -r name; do
    grim -t ppm -o "$name" "$dir/$name.ppm" &
done < <(mmsg get all-monitors | jq -r '.monitors[] | select(.width > 0) | .name')
wait

# The overlay hides the pointer itself while it is up.
rust-bar crt >/dev/null 2>&1 &
crt=$!

# rust-bar crt touches $dir/done once the dot has faded.
for _ in $(seq 1 30); do
    [ -e "$dir/done" ] && break
    sleep 0.1
done

# A power-off or a reboot stops herdr first so it saves session.json: if the
# shutdown kills the panes instead, herdr sees its last pane die and deletes
# the session. A log out leaves herdr running. If the command fails, herdr
# stays stopped (`herdr` restores the session). Full path: ~/.local/bin is not
# on mango's PATH.
case "$1 $2" in
    "systemctl poweroff"|"systemctl reboot")
        timeout 5 "$HOME/.local/bin/herdr" server stop >/dev/null 2>&1 || true
        ;;
esac

"$@"
rc=$?
if [ "$rc" -ne 0 ]; then
    kill "$crt" 2>/dev/null
fi
exit "$rc"
