#!/usr/bin/env bash
# Script for Random Wallpaper ( CTRL ALT W)

wallDIR="$HOME/Pictures/wallpapers"
SCRIPTSDIR="$HOME/.config/hypr/scripts"


# -print0 with `mapfile -d ""`, not a bare $(find): unquoted command
# substitution is word-split on whitespace, so a wallpaper named
# "Night monochrome.jpg" became TWO array entries - a truncated ".../Night" and
# a bare "monochrome.jpg" - and picking either made awww bail out with
# "Unrecognized format by `image` crate", leaving the wallpaper unchanged.
# Several of the shipped wallpapers have spaces in their names, so a good
# fraction of random picks silently did nothing. WallpaperSelect.sh already
# collects its list this way.
mapfile -d '' PICS < <(find -L "${wallDIR}" -type f \( \
  -name "*.jpg" -o -name "*.jpeg" -o -name "*.png" -o -name "*.pnm" -o \
  -name "*.tga" -o -name "*.tiff" -o -name "*.webp" -o -name "*.bmp" -o \
  -name "*.farbfeld" -o -name "*.gif" \) -print0)
if (( ${#PICS[@]} == 0 )); then
  notify-send -u low "Случайные обои" "В $wallDIR нет обоев" 2>/dev/null
  exit 1
fi
RANDOMPICS="${PICS[$((RANDOM % ${#PICS[@]}))]}"


# Transition config
FPS=30
TYPE="random"
DURATION=1
BEZIER=".43,1.19,1,.4"
SWWW_PARAMS="--transition-fps $FPS --transition-type $TYPE --transition-duration $DURATION --transition-bezier $BEZIER"


# What WallpaperSelect.sh does for an image: stop mpvpaper, which otherwise
# kept decoding a video wallpaper under the new image, and empty
# .wallpaper_video, or the next login (WallpaperStart.sh) brought the video back.
pkill mpvpaper 2>/dev/null
: > "$HOME/.config/hypr/wallpaper_effects/.wallpaper_video"

# No -o here on purpose: `awww img` without --outputs sets the image on
# every output, which is what changing "the wallpaper" should mean. It used
# to pass -o "$focused_monitor", so on a multi-monitor setup only the screen
# you happened to be on changed and the others kept the old wallpaper.
awww query >/dev/null 2>&1 || { awww-daemon --format argb >/dev/null 2>&1 & sleep 0.5; }
awww img "${RANDOMPICS}" $SWWW_PARAMS

# No `wait $!`: awww img runs in the foreground, so it is done here. When the
# daemon had to be started just above, $! was the DAEMON's pid and `wait`
# blocked for the rest of the session - WallustSwww.sh and Refresh.sh never
# ran, and the colours stayed on the old wallpaper.
"$SCRIPTSDIR/WallustSwww.sh"
sleep 2
"$SCRIPTSDIR/Refresh.sh"

