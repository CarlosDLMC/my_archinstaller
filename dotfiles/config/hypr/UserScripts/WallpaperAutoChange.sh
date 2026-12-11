#!/usr/bin/env bash
# source https://wiki.archlinux.org/title/Hyprland#Using_a_script_to_change_wallpaper_every_X_minutes

# This script will randomly go through the files of a directory, setting it
# up as the wallpaper at regular intervals
#
# NOTE: this script uses bash (not POSIX shell) for the RANDOM variable

wallust_refresh=$HOME/.config/hypr/scripts/RefreshColors.sh


if [[ $# -lt 1 ]] || [[ ! -d $1   ]]; then
	echo "Usage:
	$0 <dir containing images>"
	exit 1
fi

# Edit below to control the images transition. awww's own names: the SWWW_*
# ones this exported are swww's, which awww does not read, so it used its
# defaults instead.
export AWWW_TRANSITION_FPS=60
export AWWW_TRANSITION=simple

# This controls (in seconds) when to switch to the next image
INTERVAL=1800

while true; do
	# Image files only, as WallpaperRandom.sh lists them: a bare `find` also gave
	# the directory itself, its subfolders and any other file, `awww img` failed
	# on those, and the same wallpaper stayed for another half hour.
	mapfile -t PICS < <(find -L "$1" -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o \
		-iname "*.pnm" -o -iname "*.tga" -o -iname "*.tiff" -o -iname "*.webp" -o \
		-iname "*.bmp" -o -iname "*.farbfeld" -o -iname "*.gif" \))
	# Listed first, as WallpaperRandom.sh does: with no image the loop below
	# never reached its sleep, and this one listed the folder again and again
	# at 100% CPU.
	if (( ${#PICS[@]} == 0 )); then
		echo "No images in $1" >&2
		exit 1
	fi
	printf '%s\n' "${PICS[@]}" \
		| while read -r img; do
			echo "$((RANDOM % 1000)):$img"
		done \
		| sort -n | cut -d':' -f2- \
		| while read -r img; do
			# What WallpaperSelect.sh does for an image: stop mpvpaper, which kept
			# decoding a video wallpaper under the image; empty .wallpaper_video,
			# from which the next login brought the video back; and start
			# awww-daemon, which picking the video had stopped, so awww img failed.
			# setsid: this script is run from a terminal, where Ctrl+C also stopped
			# a daemon started in its process group and left no wallpaper at all.
			pkill mpvpaper 2>/dev/null
			: > "$HOME/.config/hypr/wallpaper_effects/.wallpaper_video"
			awww query >/dev/null 2>&1 || { setsid -f awww-daemon --format argb >/dev/null 2>&1; sleep 0.5; }
			awww img "$img"
			# Regenerate colors from the exact image path to avoid cache races
			$HOME/.config/hypr/scripts/WallustSwww.sh "$img"
			# Refresh UI components that depend on wallust output
			$wallust_refresh
			sleep $INTERVAL
			
		done
done
