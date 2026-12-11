#!/usr/bin/env bash
# Run the bar, and start it again when it crashes (startup.conf, RestartBar.sh).
# The bar is the session's polkit agent too (rust-bar's polkit.rs; Polkit.sh
# starts no other), so a bar that died took pkexec and every admin prompt down
# with it until the next login.
#
# Started again only after a crash: a signal such as SIGABRT (a panic - the
# release build aborts), SIGSEGV or SIGKILL (the OOM killer), or a non-zero
# exit status. Not after SIGTERM, SIGINT or SIGHUP (RestartBar.sh, ToggleBar.sh,
# a kill by hand) or exit status 0 (the bar leaves by itself when mango goes
# away), not once mango is gone (a logout), and not while another bar holds the
# session: a second bar exits with status 1 at once (rust-bar/src/ipc.rs). A bar
# that dies within a minute of its start five times in a row is left down, so
# one that crashes as it starts does not loop.
#
# The bar runs as plain `rust-bar`, the command line RestartBar.sh and
# ToggleBar.sh match.

# mango is still there: its Wayland socket, and an answer on its IPC socket (a
# mango that crashed leaves its socket files behind).
mango_up() {
    [ -S "$XDG_RUNTIME_DIR/${WAYLAND_DISPLAY:-wayland-0}" ] &&
        timeout 3 mmsg get version >/dev/null 2>&1
}

# Another bar holds the bar's lock, $XDG_RUNTIME_DIR/rust-bar.lock (ipc.rs).
# Read from /proc/locks, where the file shows as major:minor:inode: taking the
# lock to test it could make a bar starting at that moment give up.
other_bar() {
    local id
    id=$(stat -c '%Hd %Ld %i' "${XDG_RUNTIME_DIR:-/tmp}/rust-bar.lock" 2>/dev/null) || return 1
    # shellcheck disable=SC2086 # three numbers, three arguments
    grep -q " FLOCK .* $(printf '%02x:%02x:%d' $id) " /proc/locks
}

quick=0
while :; do
    started=$SECONDS
    rust-bar
    status=$?
    lived=$((SECONDS - started))
    case $status in
        0 | 129 | 130 | 143) exit 0 ;; # exit 0, SIGHUP, SIGINT, SIGTERM
    esac
    # A second first: no busy loop, and a mango on its way out (a logout) is gone.
    sleep 1
    mango_up || exit 0
    other_bar && exit 0
    if ((lived < 60)); then
        quick=$((quick + 1))
    else
        quick=0
    fi
    if ((status > 128)); then
        how="was killed by SIG$(kill -l "$status")"
    else
        how="exited with status $status"
    fi
    if ((quick >= 5)); then
        echo "StartBar.sh: rust-bar $how - $quick times in a row within a minute of its start, leaving it down" >&2
        exit 1
    fi
    echo "StartBar.sh: rust-bar $how - starting it again" >&2
done
