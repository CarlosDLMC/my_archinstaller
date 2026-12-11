#!/bin/bash
# The Hypr tools this setup keeps on mango: hyprlock (the lock screen) and
# hypridle (idle and sleep), which are not tied to Hyprland. mango itself is
# not installed here: mango-patched.sh, which runs next, builds it from our
# fork - a stock mangowm from the repos cannot run this config.

hypr_eco=(
  hypridle
  hyprlock
)

## WARNING: DO NOT EDIT BEYOND THIS LINE IF YOU DON'T KNOW WHAT YOU ARE DOING! ##
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

# Change the working directory to the parent directory of the script
PARENT_DIR="$SCRIPT_DIR/.."
cd "$PARENT_DIR" || { echo "[ERROR] Failed to change directory to $PARENT_DIR"; exit 1; }

# Source the global functions script
if ! source "$SCRIPT_DIR/Global_functions.sh"; then
  echo "Failed to source Global_functions.sh"
  exit 1
fi

# Set the name of the log file to include the current date and time
LOG="Install-Logs/install-$(date +%Y%m%d-%H%M%S)_mango.log"

# CachyOS's Mango editions install mangowm as a dependency of their own
# settings package, which 01-desktop-pkgs.sh removes: without this, the next
# orphan clean-up (pacman -Qtdq) would take the compositor with it before
# mango-patched.sh replaces it.
#
# `|| true`: this runs under Global_functions.sh's set -e, and a failed -D (the
# pacman database locked, or `-Qq` finding only a package that provides
# mangowm, such as mangowm-git) would end the script right here - Hyprland
# left in, hypridle and hyprlock never installed. mango-patched.sh marks its
# own build explicit anyway.
if pacman -Qq mangowm >/dev/null 2>&1; then
  sudo pacman -D --asexplicit mangowm >>"$LOG" 2>&1 || true
fi

# Hyprland, on a machine that had it before mango: removed, with its own
# portal and night light (the desktop uses xdg-desktop-portal-wlr and
# wlsunset). -ns also takes the libraries only these used; hyprlock and
# hypridle, kept below, hold on to theirs.
_hyprland_pkgs=()
for _p in hyprland xdg-desktop-portal-hyprland hyprsunset; do
  if pacman -Q "$_p" >/dev/null 2>&1; then
    _hyprland_pkgs+=("$_p")
  fi
done
if [ ${#_hyprland_pkgs[@]} -gt 0 ]; then
  printf "${NOTE} - Removing ${YELLOW}${_hyprland_pkgs[*]}${RESET}: the desktop is mango.\n"
  if sudo pacman -Rns --noconfirm "${_hyprland_pkgs[@]}" >>"$LOG" 2>&1; then
    echo "${OK} Removed ${_hyprland_pkgs[*]}." | tee -a "$LOG"
  else
    echo "${WARN} Could not remove ${_hyprland_pkgs[*]} (see $LOG) - remove them by hand: sudo pacman -Rns ${_hyprland_pkgs[*]}" | tee -a "$LOG"
  fi
fi

printf "${NOTE} - Installing ${SKY_BLUE}hypridle and hyprlock${RESET} .......\n"
for HYPR in "${hypr_eco[@]}"; do
  if ! command -v "$HYPR" >/dev/null 2>&1; then
    printf "$INFO - ${YELLOW}$HYPR${RESET} not found. Installing ${YELLOW}$HYPR...${RESET}\n"
    install_package "$HYPR" "$LOG"
  else
    printf "$NOTE - ${YELLOW} $HYPR is already installed.${RESET} No action required.\n"
  fi
done

printf "\n%.0s" {1..2}
