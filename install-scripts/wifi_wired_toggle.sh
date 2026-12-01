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
# is. The bar's network icon shows a cable meanwhile (rust-bar/src/bar.rs).
# Delete /etc/NetworkManager/dispatcher.d/70-wifi-wired-toggle to undo it.
# Re-running rewrites the same file and changes nothing.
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

printf "\n%s - Turning ${SKY_BLUE}Wi-Fi off while a cable is plugged in${RESET} \n" "${NOTE}"

if ! sudo mkdir -p "$(dirname "$HOOK")" || ! sudo tee "$HOOK" >/dev/null <<'HOOK_EOF'
#!/bin/sh
# Turn WiFi off while any wired ethernet connection is active; back on when none is.
# Avoids ARP flux / broken connections with both NICs on the same LAN.
case "$2" in up|down|pre-down) ;; *) exit 0 ;; esac
[ "$DEVICE_IFACE" ] && case "$(nmcli -g GENERAL.TYPE device show "$DEVICE_IFACE" 2>/dev/null)" in ethernet) ;; *) exit 0 ;; esac

if nmcli -t -f TYPE,STATE device | grep -q '^ethernet:connected$'; then
    nmcli radio wifi off
else
    nmcli radio wifi on
fi
HOOK_EOF
then
  echo "${ERROR} Could not write $HOOK" | tee -a "$LOG"
  exit 1
fi
# NetworkManager runs only root-owned, non-writable-by-others executables.
sudo chown root:root "$HOOK" && sudo chmod 755 "$HOOK"
echo "${OK} Wrote $HOOK." | tee -a "$LOG"

# The dispatcher is D-Bus activated, but only when its unit is enabled.
if systemctl cat NetworkManager-dispatcher.service &>/dev/null \
   && ! systemctl is-enabled --quiet NetworkManager-dispatcher.service; then
  sudo systemctl enable NetworkManager-dispatcher.service 2>&1 | tee -a "$LOG"
fi
