#!/bin/bash
# Wi-Fi off while a cable is plugged in, back on when it is pulled.
#
# With the cable and the Wi-Fi both on the same LAN, Linux's default ARP
# behaviour (arp_ignore=0) lets either card answer for the other's address: the
# router mixes the two up and the traffic of the link that is not the default
# route is dropped. Plugging in the cable then killed every connection that was
# open over Wi-Fi, which looked like "the cable has no internet". With only one
# link up at a time this cannot happen.
#
# A NetworkManager dispatcher script: on every ethernet device going up or down
# it turns the radio off when any ethernet device is connected and on when none
# is - on only if it turned it off itself, which
# /var/lib/wifi-wired-toggle/radio-off records, and not in airplane mode
# (AirplaneMode.sh, the laptop's Wi-Fi key). A radio switched off by hand stays
# off. The bar's network icon shows a cable meanwhile (rust-bar/src/bar.rs).
#
# NetworkManager keeps the radio off across a reboot, and a boot without the
# cable sends no ethernet event, so wifi-wired-toggle.service runs the hook
# again whenever NetworkManager starts. It gives a cable that is slow to come
# back at boot 2 minutes first, so after a shutdown with the cable in, a boot
# without it gets its Wi-Fi back about 2 minutes in.
#
# To undo it: sudo systemctl disable wifi-wired-toggle.service, delete
# /etc/systemd/system/wifi-wired-toggle.service,
# /etc/NetworkManager/dispatcher.d/70-wifi-wired-toggle and
# /var/lib/wifi-wired-toggle, then sudo systemctl daemon-reload. Re-running
# rewrites the same files; over the hook before the marker it also takes over
# that hook's off (below).
## WARNING: DO NOT EDIT BEYOND THIS LINE IF YOU DON'T KNOW WHAT YOU ARE DOING! ##
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PARENT_DIR="$SCRIPT_DIR/.."
cd "$PARENT_DIR" || { echo "[ERROR] Failed to change directory to $PARENT_DIR"; exit 1; }
if ! source "$SCRIPT_DIR/Global_functions.sh"; then
  echo "Failed to source Global_functions.sh"
  exit 1
fi
LOG="Install-Logs/install-$(date +%Y%m%d-%H%M%S)_wifi_wired_toggle.log"

HOOK=/etc/NetworkManager/dispatcher.d/70-wifi-wired-toggle
MARK=/var/lib/wifi-wired-toggle/radio-off
UNIT=/etc/systemd/system/wifi-wired-toggle.service

printf "\n%s - Turning ${SKY_BLUE}Wi-Fi off while a cable is plugged in${RESET} \n" "${NOTE}"

# The hook before MARK turned the radio off without recording it.
# NetworkManager's own Wi-Fi setting off with a cable in now was most likely
# that hook: record it, or the new hook would leave the radio off once the
# cable is pulled.
if [ -f "$HOOK" ] && ! grep -qF "$MARK" "$HOOK" && [ ! -e "$MARK" ] \
   && nmcli -t -f TYPE,STATE device 2>/dev/null | grep -q '^ethernet:connected$' \
   && sudo grep -qx WirelessEnabled=false /var/lib/NetworkManager/NetworkManager.state 2>/dev/null; then
  # The modes the hook itself creates it with.
  if sudo install -d -m 755 "$(dirname "$MARK")" && sudo install -m 644 /dev/null "$MARK"; then
    # That hook also left the soft block on, which the new one leaves to
    # airplane mode: on, it would read as airplane mode.
    sudo rfkill unblock wifi || true
    echo "${NOTE} Wi-Fi is off with a cable in: taken as the old hook's, so it comes back when the cable is pulled." | tee -a "$LOG"
  else
    echo "${WARN} Could not write $MARK - turn Wi-Fi on in the bar once the cable is pulled." | tee -a "$LOG"
  fi
fi

if ! sudo mkdir -p "$(dirname "$HOOK")" || ! sudo tee "$HOOK" >/dev/null <<'HOOK_EOF'
#!/bin/sh
# Turn WiFi off while any wired ethernet connection is active; back on when none is.
# Avoids ARP flux / broken connections with both NICs on the same LAN.
#
# Only a radio this script turned off is turned back on: MARK records that and,
# like NetworkManager's own radio setting, survives a reboot. A radio turned off
# by hand (the bar, airplane mode) stays off. wifi-wired-toggle.service runs
# this again whenever NetworkManager starts ("boot"): a boot without the cable
# sends no ethernet event, and the radio would stay off from a shutdown with the
# cable in.
#
# The off is NetworkManager's own radio setting. The kernel's soft block is left
# to airplane mode (AirplaneMode.sh, the laptop's Wi-Fi key): NetworkManager
# copies its setting into that block, so the block is put back as it was.
#
# At a boot that block says nothing: NetworkManager has just copied its own "off"
# into it. So airplane mode is recorded as the machine goes down ("stop", while
# the block still means it), and the boot leaves the block on if it was. SETTLED:
# the block is the user's again, NetworkManager's copy has been dealt with.
MARK=/var/lib/wifi-wired-toggle/radio-off
AIRPLANE=/var/lib/wifi-wired-toggle/airplane
SETTLED=/run/wifi-wired-toggle.settled
STATE=/var/lib/NetworkManager/NetworkManager.state

blocked() { rfkill list wifi | grep -q 'Soft blocked: yes'; }

case "$2" in
up|down|pre-down)
    # An unplugged USB adapter, dock or tether is gone by its "down": its
    # profile still tells the type, unless it was an automatic one, deleted
    # with the device. Such an unknown "down" is checked anyway.
    type=$(nmcli -g GENERAL.TYPE device show "$DEVICE_IFACE" 2>/dev/null) ||
        type=$(nmcli -g connection.type connection show uuid "$CONNECTION_UUID" 2>/dev/null)
    case "$type" in
    ethernet|802-3-ethernet) ;;
    wifi|802-11-wireless)
        # Connected with the radio on: whoever turned it back on, the off is no
        # longer this script's to undo.
        [ "$2" = up ] && [ "$(nmcli -t radio wifi)" = enabled ] && rm -f "$MARK"
        exit 0 ;;
    "") [ "$2" = up ] && exit 0 ;;
    *) exit 0 ;;
    esac ;;
stop)
    if [ -e "$SETTLED" ]; then
        if [ -e "$MARK" ] && blocked; then : > "$AIRPLANE"; else rm -f "$AIRPLANE"; fi
        rm -f "$SETTLED"
    fi
    exit 0 ;;
boot)
    # Not turned off by this script: any block now is the user's.
    if [ ! -e "$MARK" ]; then
        rm -f "$AIRPLANE"
        : > "$SETTLED"
        exit 0
    fi
    nm-online -s -q -t 60
    # NetworkManager starts with the block copied from its setting, here this
    # script's off - and airplane mode only if that was on at the shutdown.
    if [ -e "$AIRPLANE" ]; then
        rfkill block wifi
    elif [ -e "$MARK" ]; then
        rfkill unblock wifi
    fi
    rm -f "$AIRPLANE"
    : > "$SETTLED"
    [ -e "$MARK" ] || exit 0
    # A cable left in over a shutdown can be slow to come back: on the T480
    # this was written on, its link came up as late as a minute and a half
    # after NetworkManager's startup, and its address 45 s after the link.
    # Wi-Fi turned on before that would be cut off again by the cable, so the
    # radio waits up to 2 minutes for a link, and up to 4 for a cable with a
    # link to connect.
    n=0
    until nmcli -t -f TYPE,STATE device | grep -q '^ethernet:connected$'; do
        if nmcli -t -f TYPE,STATE device | grep -q -e '^ethernet:disconnected$' -e '^ethernet:connecting'; then
            [ $n -lt 240 ] || break
        else
            [ $n -lt 120 ] || break
        fi
        sleep 5
        n=$((n + 5))
    done ;;
*) exit 0 ;;
esac

# Asleep or networking off ("network off"; older nmcli says "asleep"):
# NetworkManager ignores radio changes then.
case "$(nmcli -t -f STATE general)" in asleep|"network off") exit 0 ;; esac

# The mark goes once NetworkManager has taken the on: asleep, it ignores one
# and still answers success.
taken() { grep -qx WirelessEnabled=true "$STATE" 2>/dev/null && rm -f "$MARK"; }

if nmcli -t -f TYPE,STATE device | grep -q '^ethernet:connected$'; then
    # A "down" with another cable still in: nothing new, and a radio turned on
    # by hand since stays on.
    [ "$2" = up ] || [ "$2" = boot ] || exit 0
    # The setting, not the radio: airplane mode's block can hide a setting that
    # is on, and ending airplane mode would then bring the Wi-Fi up next to the
    # cable.
    if ! grep -qx WirelessEnabled=false "$STATE" 2>/dev/null; then
        mkdir -p "${MARK%/*}" && : > "$MARK"
        if blocked; then
            nmcli radio wifi off
        else
            nmcli radio wifi off && rfkill unblock wifi
        fi
    fi
elif [ -e "$MARK" ]; then
    if blocked; then
        # Airplane mode, which NetworkManager's on lifts: put back.
        nmcli radio wifi on && rfkill block wifi && taken
    else
        nmcli radio wifi on && taken
    fi
fi
HOOK_EOF
then
  echo "${ERROR} Could not write $HOOK" | tee -a "$LOG"
  exit 1
fi
# NetworkManager runs only root-owned, non-writable-by-others executables.
sudo chown root:root "$HOOK" && sudo chmod 755 "$HOOK"
echo "${OK} Wrote $HOOK." | tee -a "$LOG"

if sudo tee "$UNIT" >/dev/null <<'UNIT_EOF'
# Installed by my_archinstaller (install-scripts/wifi_wired_toggle.sh).
#
# Runs the cable hook /etc/NetworkManager/dispatcher.d/70-wifi-wired-toggle
# whenever NetworkManager starts (at boot, or a restart); it does nothing unless
# its marker says it turned the radio off. NetworkManager keeps the radio off
# across a reboot, and a boot without the cable sends the hook no ethernet event,
# so the Wi-Fi would stay off. With the cable in, the hook lifts the soft block that
# NetworkManager sets as it starts, which would otherwise read as airplane mode.
# As NetworkManager stops, the hook records whether airplane mode was on, so that
# the next start does not lift it.
[Unit]
Description=Turn Wi-Fi back on at boot if the cable hook turned it off
After=NetworkManager.service
# A NetworkManager restart while the hook still waits restarts it too: the new
# start sets the block again.
PartOf=NetworkManager.service

[Service]
# Not oneshot, so the boot does not wait for it: the hook waits for
# NetworkManager's startup and for a slow cable itself, a few minutes at most.
Type=exec
ExecStart=/etc/NetworkManager/dispatcher.d/70-wifi-wired-toggle none boot
# Stays active once the hook is done, so that the stop runs: before
# NetworkManager's own (After= above), with the block still as the user left it.
RemainAfterExit=yes
ExecStop=/etc/NetworkManager/dispatcher.d/70-wifi-wired-toggle none stop

[Install]
# Started with NetworkManager, also when it is restarted.
WantedBy=NetworkManager.service
UNIT_EOF
then
  sudo chmod 644 "$UNIT"
  sudo systemctl daemon-reload 2>&1 | tee -a "$LOG"
  sudo systemctl enable wifi-wired-toggle.service 2>&1 | tee -a "$LOG"
  if [ "${PIPESTATUS[0]}" -eq 0 ]; then
    echo "${OK} Enabled wifi-wired-toggle.service: Wi-Fi comes back at boot if the hook left it off." | tee -a "$LOG"
  else
    echo "${WARN} Could not enable wifi-wired-toggle.service - after a shutdown with the cable in, a boot without it leaves Wi-Fi off." | tee -a "$LOG"
  fi
else
  echo "${WARN} Could not write $UNIT - after a shutdown with the cable in, a boot without it leaves Wi-Fi off." | tee -a "$LOG"
fi

# The dispatcher is D-Bus activated, but only when its unit is enabled.
if systemctl cat NetworkManager-dispatcher.service &>/dev/null \
   && ! systemctl is-enabled --quiet NetworkManager-dispatcher.service; then
  sudo systemctl enable NetworkManager-dispatcher.service 2>&1 | tee -a "$LOG"
fi
