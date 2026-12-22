#!/bin/bash
# Script to copy customized dotfiles to user's home directory

# Set some colors for output messages
OK="$(tput setaf 2)[OK]$(tput sgr0)"
ERROR="$(tput setaf 1)[ERROR]$(tput sgr0)"
NOTE="$(tput setaf 3)[NOTE]$(tput sgr0)"
WARN="$(tput setaf 1)[WARN]$(tput sgr0)"
INFO="$(tput setaf 4)[INFO]$(tput sgr0)"
RESET="$(tput sgr0)"

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

printf "\n${NOTE} Copying customized dotfiles to your home directory...\n\n"

# One stamp for the whole run, so a single invocation's backups group together.
BACKUP_STAMP="$(date +%Y%m%d-%H%M%S)"

# What could not be copied. The run carries on with the rest, then exits 1 and
# leaves Install-Logs/.dots-failed for 02-Final-Check.sh - it used to `exit 1` on
# the spot, which skipped every later step, and install.sh ignores
# dotfiles-main.sh's status, so the final check then passed anyway. Up here
# because every section below adds to it: set further down, it wiped what the
# shell files and scripts had put in.
copy_failed=()
DOTS_FAILED="$SCRIPT_DIR/../Install-Logs/.dots-failed"

# Put one file from the repo in place of <dst>. With a 4th argument, what is
# there is set aside first as <dst>.backup-<stamp> - and if that fails (a full
# disk), it is left alone and counted as not copied, as the directories below
# are: the copy used to go ahead and take the only version with it. A copy that
# breaks off half-way gets the old content back.
deploy_file() { # src dst name [backup]
    local _bak=""
    if [ -n "${4:-}" ] && [ -f "$2" ]; then
        _bak="$2.backup-$BACKUP_STAMP"
        if ! cp -p "$2" "$_bak"; then
            rm -f "$_bak"
            echo "  ${ERROR} Could not back up existing $3 - skipping it rather than overwriting it"
            copy_failed+=("$3")
            return 1
        fi
        echo "  ${NOTE} Backed up existing $3 to $(basename "$_bak")"
    fi
    if mkdir -p "$(dirname "$2")" && cp "$1" "$2"; then
        return 0
    fi
    echo "  ${ERROR} Failed to copy $3"
    copy_failed+=("$3")
    if [ -n "$_bak" ] && cat "$_bak" > "$2"; then
        rm -f "$_bak"
        echo "  ${WARN} Put your original $3 back"
    fi
    return 1
}

# $HOME as it goes into a file:// URI (GTK/Thunar bookmarks): percent-encoded.
# Put in raw, a home with a space (/home/John Doe) turned every sidebar entry
# into file:///home/John, labelled "Doe/Documents".
HOME_URI=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$HOME" 2>/dev/null) || HOME_URI="$HOME"

# Is <file> one of the animation presets Animations.sh copies in? Only then is
# a mango/animations.conf a CHOICE; an untouched copy of an older repo version
# is not, and must not be kept over the updated one.
is_animation_preset() { # file animations-dir
    local _a
    for _a in "$2"/*.conf; do
        if [ -f "$_a" ] && cmp -s "$_a" "$1"; then
            return 0
        fi
    done
    return 1
}

# Lists the repo seeds and the desktop adds to - GTK/Thunar bookmarks (Ctrl+D),
# RofiBeats stations (Добавить станцию): a replaced directory came back with only the
# seeded entries. This appends the backup's entries that the fresh copy lacks,
# matched by key, so an entry the repo has since changed is not doubled: "uri"
# (a bookmark's first field), "name" (a station's text before |). With a 4th
# argument, $HOME in the fresh copy counts as expanded, the way the bookmarks
# are written further down. Prints how many it added.
keep_added_lines() { # backup-file new-file key [expand-home]
    local _tmp _n
    if [ ! -f "$1" ] || [ ! -f "$2" ] || ! _tmp=$(mktemp); then
        echo 0
        return 0
    fi
    if _n=$(EXPAND="${4:-}" awk -v key="$3" -v home="$HOME_URI" -v out="$_tmp" '
        function k(s,   f) {
            if (key == "uri") { split(s, f, /[ \t]/); return f[1] }
            if (key == "name") return substr(s, 1, index(s "|", "|") - 1)
            return s
        }
        FNR == NR {
            line = $0
            if (ENVIRON["EXPAND"] != "") gsub(/\$HOME/, home, line)
            have[k(line)] = 1
            print > out
            next
        }
        $0 != "" && !(k($0) in have) { have[k($0)] = 1; print > out; n++ }
        END { print n + 0 }' "$2" "$1") && [ "$_n" -gt 0 ]; then
        cat "$_tmp" > "$2"
    fi
    rm -f "$_tmp"
    echo "${_n:-0}"
}

# One setting line of a replaced file back from its backup: the first line
# matching ^<ERE>, in place of the fresh copy's own. Fails when there is nothing
# to change.
keep_line() { # backup-file new-file ERE
    local _line _tmp
    [ -f "$1" ] && [ -f "$2" ] || return 1
    _line=$(grep -m1 -E "^$3" "$1") || return 1
    grep -qxF -- "$_line" "$2" && return 1
    grep -qE "^$3" "$2" || return 1
    _tmp=$(mktemp) || return 1
    # awk ends its last line with a newline. A file without one stays without:
    # one added byte alone made a re-run back a file up that had not changed.
    if _line="$_line" awk -v re="^$3" '!done && $0 ~ re { print ENVIRON["_line"]; done = 1; next } { print }' "$2" > "$_tmp" \
       && { [ -z "$(tail -c1 "$2")" ] || truncate -s -1 "$_tmp"; } \
       && cat "$_tmp" > "$2"; then
        rm -f "$_tmp"
        return 0
    fi
    rm -f "$_tmp"
    return 1
}

# The size in a qt5ct/qt6ct font line - general="Fira Code Medium,14,-1,..." -
# from the backup, in place of the fresh copy's own; the font itself stays the
# fresh copy's. Fails when there is nothing to change.
keep_font_size() { # backup-file new-file key
    local _s
    [ -f "$1" ] && [ -f "$2" ] || return 1
    _s=$(sed -n -E "s/^$3=\"[^,]*,([0-9]+),.*/\1/p" "$1" | head -n 1)
    [ -n "$_s" ] && grep -qE "^$3=\"[^,]*,[0-9]+," "$2" || return 1
    grep -qE "^$3=\"[^,]*,$_s," "$2" && return 1
    sed -i -E "s/^($3=\"[^,]*,)[0-9]+,/\1$_s,/" "$2"
}

# Every path below is a `target` in config/wallust/wallust.toml - the palette,
# regenerated in full on every wallpaper change, so runtime state and
# gitignored. Defined up here because restore_state (in the config loop) and
# the seeding step further down both use it; see "Seed the wallust output
# files" for why each one has to exist.
wallust_targets=(
    "cava/config"
    # The window borders and the rest of mango's colours (sourced, optional, by
    # mango/config.conf - without it mango starts on settings.conf's fallback).
    "mango/wallust/colors.conf"
    "rofi/wallust/colors-rofi.rasi"
    # The bar reads this when it starts (rust-bar/src/app.rs). The bar and
    # initial-boot.sh's first `wallust run` start in parallel at login
    # (mango/startup.conf), so without a seed the bar can load before the file
    # exists and show its fallback palette until wallust writes it.
    "rust-bar/wallust-colors.json"
    # btop's color_theme = "wallust" names this one; missing, btop quietly falls
    # back to its built-in theme. hypr/scripts/BtopTheme.py rebuilds it from the
    # palette below after every wallust run.
    "btop/themes/wallust.theme"
    "btop/themes/wallust-palette.json"
    # The @wal_* colours gtk-3.0/gtk.css imports, and libadwaita's accent names
    # gtk-4.0/gtk.css imports. Missing, GTK warns and every rule that uses them
    # is dropped - the apps fall back to plain Adwaita.
    "gtk-3.0/wallust.css"
    "gtk-4.0/wallust.css"
)

# Put hypr/'s machine state back from its backup: what the repo's copy lacks.
# hypr/ holds the scripts every bind runs, the lock screen and the wallpaper
# state; the compositor's own config is mango/ (restore_mango_state).
restore_hypr_state() { # backup
    local _bak="$1" _state
    # Only from a backup of THIS setup. Another one's ~/.config/hypr - JaKooLit's
    # dotfiles uses the same .initial_startup_done marker - handed its
    # marker over, and initial-boot.sh then never ran for this config: no
    # wallust palette, no GTK/icon themes, no fonts. SovietLockGen.py is this
    # setup's own.
    if [ ! -f "$_bak/scripts/SovietLockGen.py" ]; then
        echo "  ${NOTE} $(basename "$_bak") is not this setup's - nothing in it is carried over"
        return 0
    fi
    # Not in the repo at all: the first-boot marker, the active wallpaper and
    # the video wallpaper picked last.
    for _state in .initial_startup_done wallpaper_effects/.wallpaper_current wallpaper_effects/.wallpaper_modified wallpaper_effects/.wallpaper_video; do
        if [ -f "$_bak/$_state" ] && [ ! -e "$HOME/.config/hypr/$_state" ]; then
            mkdir -p "$(dirname "$HOME/.config/hypr/$_state")"
            cp "$_bak/$_state" "$HOME/.config/hypr/$_state" && echo "  ${OK} Kept your $_state from the previous install"
        fi
    done
}

# Put mango/'s machine state back from its backup: what the repo's copy holds
# only as a template, or not at all.
restore_mango_state() { # backup
    local _bak="$1" _state
    # The output layout belongs to the machine, not the repo: the tracked
    # monitors.conf is a generic catch-all, so the backup wins outright -
    # otherwise a re-run reset every monitor to its preferred mode.
    if [ -f "$_bak/monitors.conf" ] && ! cmp -s "$_bak/monitors.conf" "$HOME/.config/mango/monitors.conf"; then
        cp "$_bak/monitors.conf" "$HOME/.config/mango/monitors.conf" && echo "  ${OK} Kept your monitors.conf from the previous install"
    fi
    # Monitor profiles saved by hand (see Monitor_Profiles/README): the repo
    # ships only default.conf.
    for _state in "$_bak"/Monitor_Profiles/*; do
        if [ -f "$_state" ] && [ ! -e "$HOME/.config/mango/Monitor_Profiles/${_state##*/}" ]; then
            mkdir -p "$HOME/.config/mango/Monitor_Profiles"
            cp "$_state" "$HOME/.config/mango/Monitor_Profiles/" && echo "  ${OK} Kept your monitor profile ${_state##*/}"
        fi
    done
    # animations.conf is state too - Animations.sh (SUPER+SHIFT+A) copies the
    # chosen preset over it - but only when it IS one of the presets.
    if [ -f "$_bak/animations.conf" ] && ! cmp -s "$_bak/animations.conf" "$HOME/.config/mango/animations.conf" \
       && is_animation_preset "$_bak/animations.conf" "$HOME/.config/mango/animations"; then
        cp "$_bak/animations.conf" "$HOME/.config/mango/animations.conf" && echo "  ${OK} Kept your animation preset from the previous install"
    fi
    # What the desktop's scripts write for this machine: the group tabs' tint for
    # the current wallpaper (WallustSwww.sh, at a wallpaper change), the laptop
    # keys, NVIDIA environment and special-workspace size (MachineConf.sh) and
    # the interface size (DisplayDensity.sh), both at login. mango reloads on
    # the copy, so a re-run from the desktop lost them until the next login.
    for _state in "$_bak"/state/*.conf; do
        if [ -f "$_state" ] && [ ! -e "$HOME/.config/mango/state/${_state##*/}" ]; then
            mkdir -p "$HOME/.config/mango/state"
            cp "$_state" "$HOME/.config/mango/state/" && echo "  ${OK} Kept this machine's state/${_state##*/}"
        fi
    done
}

# Settings changed from the desktop that live INSIDE files the repo also ships,
# so a fresh copy resets them: the rofi theme picked in SUPER+SHIFT+E and the
# stations added in RofiBeats, the sidebar bookmarks added with Ctrl+D, the Qt
# font sizes DisplayDensity.sh sets for the screen.
# Applied from <from> onto <to> - by restore_state, from a backup onto the
# fresh copy, and before the comparison in the loop below, from the live
# directory onto the repo copy, so that a directory differing from the repo
# only by these counts as unchanged. Compared raw, it never matched again once
# anything had been picked, and every re-run backed it up (rofi ~220 KB) just to
# put the same things back. With a 4th argument, quietly.
apply_user_state() { # dir from to [quiet]
    local _dir="$1" _from="$2" _to="$3" _quiet="${4:-}" _t _s
    case "$_dir" in
    rofi)
        # Stations added with RofiBeats' Добавить станцию.
        _s=$(keep_added_lines "$_from/online_music.list" "$_to/online_music.list" name)
        [ -z "$_quiet" ] && [ "$_s" -gt 0 ] && echo "  ${OK} Kept the $_s radio station(s) you added (RofiBeats)"
        # The theme picked in SUPER+SHIFT+E > Тема rofi: the one
        # @theme line that is not commented out. Only while that theme exists,
        # and not when it is a former default of the repo's: that line came
        # with an older install, not from a pick, and keeping it kept every
        # menu in the old look after the default moved on: style-4.rasi until
        # 2026-10-16, then soviet-tui.rasi for a day, then soviet-teletype.rasi
        # (2026-10-17).
        _t=$(grep -m1 -E '^[[:space:]]*@theme ' "$_from/config.rasi" 2>/dev/null | sed -E 's/^[[:space:]]*@theme "(.*)".*/\1/')
        case "${_t##*/}" in
        style-4.rasi|soviet-tui.rasi)
            [ -z "$_quiet" ] && echo "  ${NOTE} Your rofi theme was ${_t##*/}, a previous default - the menus take the current one"
            ;;
        *)
            if [ -n "$_t" ] && [ -f "${_t/#\~/$HOME}" ] \
               && keep_line "$_from/config.rasi" "$_to/config.rasi" '[[:space:]]*@theme ' && [ -z "$_quiet" ]; then
                echo "  ${OK} Kept your rofi theme (${_t##*/})"
            fi
            ;;
        esac
        ;;
    gtk-3.0)
        # Sidebar bookmarks added in Thunar or a file chooser (Ctrl+D).
        _s=$(keep_added_lines "$_from/bookmarks" "$_to/bookmarks" uri expand-home)
        [ -z "$_quiet" ] && [ "$_s" -gt 0 ] && echo "  ${OK} Kept the $_s sidebar bookmark(s) you added"
        ;;
    qt5ct|qt6ct)
        # The font sizes DisplayDensity.sh writes at every login, smaller when
        # the main screen has big pixels. Only the size: the font itself is
        # the repo's, so a font changed there still lands.
        _s=""
        for _t in general fixed; do
            keep_font_size "$_from/$_dir.conf" "$_to/$_dir.conf" "$_t" && _s=kept
        done
        [ -z "$_quiet" ] && [ -n "$_s" ] && echo "  ${OK} Kept your Qt font sizes ($_dir.conf)"
        ;;
    esac
    return 0
}

# Put a directory's machine state back from its backup RIGHT AFTER the loop
# below copies it. It used to happen only at the very end, after every other
# directory and the ~140 MB wallpaper copy, from the backup path remembered in
# that same run: anything that stopped the run in between (Ctrl-C, a closed
# terminal, a full disk, a failed cp) left the monitor layout, the animation
# preset, the video wallpaper, the palette and the first-boot marker in a
# hypr.backup-* the next run never looked at - by then hypr/ matched the repo
# again, so nothing was backed up and nothing restored.
restore_state() { # dir backup
    local _dir="$1" _bak="$2" _t _s
    # This directory's palette files.
    for _t in "${wallust_targets[@]}"; do
        [ "${_t%%/*}" = "$_dir" ] || continue
        _s="${_t#*/}"
        if [ -f "$_bak/$_s" ] && [ ! -e "$HOME/.config/$_t" ]; then
            mkdir -p "$(dirname "$HOME/.config/$_t")"
            cp "$_bak/$_s" "$HOME/.config/$_t" && echo "  ${OK} Kept your current palette for $_t"
        fi
    done
    case "$_dir" in
    hypr) restore_hypr_state "$_bak" ;;
    mango) restore_mango_state "$_bak" ;;
    rofi)
        # The rofi background link. -e, not -L: one left dangling by a deleted
        # wallpaper is no use.
        if [ -e "$_bak/.current_wallpaper" ] && [ ! -e "$HOME/.config/rofi/.current_wallpaper" ]; then
            ln -sfn "$(readlink -f "$_bak/.current_wallpaper")" "$HOME/.config/rofi/.current_wallpaper" \
                && echo "  ${NOTE} Keeping your current rofi background"
        fi
        apply_user_state rofi "$_bak" "$HOME/.config/rofi"
        ;;
    Thunar)
        # Keyboard shortcuts edited in Thunar: the repo's accels.scm binds nothing.
        if [ -f "$_bak/accels.scm" ] && ! cmp -s "$_bak/accels.scm" "$HOME/.config/Thunar/accels.scm"; then
            cp "$_bak/accels.scm" "$HOME/.config/Thunar/accels.scm" && echo "  ${OK} Kept your Thunar keyboard shortcuts (accels.scm)"
        fi
        ;;
    gtk-3.0|wallust|Kvantum|qt5ct|qt6ct)
        apply_user_state "$_dir" "$_bak" "$HOME/.config/$_dir"
        ;;
    esac
}

# Copy shell configuration files - backing up the existing ones like every config
# directory below. ZshChangeTheme.sh edits ~/.zshrc in place and people add aliases;
# a re-run used to discard that silently.
printf "${INFO} Copying shell configuration files...\n"
for file in .zshrc .zprofile .bashrc .bash_profile pokefetch_perfect; do
    if [ -f "$SCRIPT_DIR/$file" ]; then
        # Not a copy of the untouched /etc/skel file: useradd put that there, so
        # every fresh install started with .bashrc and .bash_profile backups of
        # distro boilerplate that nobody wrote.
        _bk=""
        if [ -f "$HOME/$file" ] && ! cmp -s "$SCRIPT_DIR/$file" "$HOME/$file" \
           && ! cmp -s "/etc/skel/$file" "$HOME/$file"; then
            _bk=backup
        fi
        if deploy_file "$SCRIPT_DIR/$file" "$HOME/$file" "$file" "$_bk"; then
            # .zshrc runs pokefetch_perfect only when it is executable
            # (`[ -x "$HOME/pokefetch_perfect" ]`), and skips it silently when
            # not - and cp does not make it so: a new copy takes the checkout's
            # mode (644 in a checkout that lost its exec bits, which is why the
            # README says `chmod +x install.sh`), and an existing
            # ~/pokefetch_perfect keeps whatever mode it already had. zsh.sh
            # used to chmod it, but leaves this file to us when dots is selected.
            [ "$file" = pokefetch_perfect ] && chmod +x "$HOME/$file"
            echo "  ${OK} Copied $file"
        fi
    fi
done

# Copy .local/bin scripts
printf "\n${INFO} Copying custom scripts...\n"
if [ -d "$SCRIPT_DIR/.local/bin" ]; then
    mkdir -p "$HOME/.local/bin"
    # chmod only what we copied. A blanket chmod +x on ~/.local/bin/* would also
    # flip the mode of unrelated things already installed there (uv, aws, claude).
    for _src in "$SCRIPT_DIR/.local/bin/"*; do
        # Files only: python leaves a __pycache__ next to them.
        [ -f "$_src" ] || continue
        # Same cmp-then-back-up as the shell files: an edited script used to be
        # replaced with nothing left of the edit.
        _dst="$HOME/.local/bin/$(basename "$_src")"
        _bk=""
        if [ -f "$_dst" ] && ! cmp -s "$_src" "$_dst"; then
            _bk=backup
        fi
        if deploy_file "$_src" "$_dst" "$(basename "$_src")" "$_bk"; then
            chmod +x "$_dst"
            echo "  ${OK} Copied $(basename "$_src")"
        fi
        # ~/.local/bin is on PATH, and an executable backup would show up there
        # as a command.
        if [ -f "$_dst.backup-$BACKUP_STAMP" ]; then
            chmod -x "$_dst.backup-$BACKUP_STAMP"
        fi
    done
fi

# Copy .local/share data files (D-Bus service overrides, etc.)
printf "\n${INFO} Copying .local/share data files...\n"
if [ -d "$SCRIPT_DIR/.local/share" ]; then
    mkdir -p "$HOME/.local/share"
    # Per file, backed up first when it differs (the dunst D-Bus service
    # override, say) - a plain cp -r used to replace an edited one silently.
    _share_ok=yes
    while IFS= read -r -d '' _src; do
        _rel="${_src#"$SCRIPT_DIR/.local/share/"}"
        _dst="$HOME/.local/share/$_rel"
        if [ -f "$_dst" ] && cmp -s "$_src" "$_dst"; then
            continue
        fi
        deploy_file "$_src" "$_dst" "$_rel" backup || _share_ok=no
    done < <(find "$SCRIPT_DIR/.local/share" -type f -print0)
    if [ "$_share_ok" = yes ]; then
        echo "  ${OK} Copied .local/share data files"
    fi
fi

# ~/.config has to exist before anything is copied into it. On a fresh machine
# it usually does by now (yay and pipewire.sh create it), but the user-dirs
# copies below used to run before the mkdir further down and fail silently.
mkdir -p "$HOME/.config"

# Copy a top-level ~/.config file, backing up the one it replaces.
#
# Unlike the shell files above and the config directories below, mimeapps.list
# and the user-dirs files used to be replaced with no backup at all - and
# mimeapps.list is where every "open with" choice made since the install lives:
# on this machine a re-run would have silently taken Slack sign-in links and
# double-clicked .docx files away from the apps they had been set to, with
# nothing left to restore them from.
#
# Backed up when the live file holds a line the repo copy lacks, rather than on
# any `cmp` difference, because tools rewrite both files during every install
# and a byte comparison would back up nothing but their output:
#   - thunar_default.sh runs `xdg-mime default` BEFORE the dots, so on a fresh
#     machine mimeapps.list already exists with its two Thunar lines (and a
#     leading blank line) - both are in the repo copy too.
#   - xdg-user-dirs-update, run just below, adds every default the repo's
#     user-dirs.dirs does not name - current xdg-user-dirs adds
#     XDG_PROJECTS_DIR="$HOME/Projects" - so every re-run found that line
#     "changed". Lines built from /etc/xdg/user-dirs.defaults the way it writes
#     them are ignored for that reason; a Projects entry pointed elsewhere
#     still counts.
# A changed default app or a moved Downloads is a line the repo does not have,
# so that is still backed up.
deploy_config_file() { # file name, in config/ and ~/.config/
    local _src="$SCRIPT_DIR/config/$1" _dst="$HOME/.config/$1" _bk=""
    if [ -f "$_dst" ] && grep -vxF -f "$_src" \
            -f <(sed -n 's/^\([A-Z_]\+\)=\(.*\)$/XDG_\1_DIR="$HOME\/\2"/p' /etc/xdg/user-dirs.defaults 2>/dev/null) \
            "$_dst" | grep -q .; then
        _bk=backup
    fi
    deploy_file "$_src" "$_dst" "$1" "$_bk" && echo "  ${OK} Copied $1"
}

# Copy XDG user directories configuration
printf "\n${INFO} Copying XDG user directories configuration...\n"
for file in user-dirs.dirs user-dirs.locale; do
    if [ -f "$SCRIPT_DIR/config/$file" ]; then
        deploy_config_file "$file"
    fi
done

# Create the XDG user directories (Downloads, Pictures, ...) so Thunar shows
# them with their special icons.
#
# The directories are created here, by hand, BEFORE xdg-user-dirs-update runs.
# That order matters: with a user-dirs.dirs already in place (copied just
# above), xdg-user-dirs-update treats every configured directory that does not
# exist as one the user deleted and rewrites its entry to "$HOME/" instead of
# creating it. On the first CachyOS desktop install that left a home with no
# Downloads/Pictures/... at all, and a `mkdir ~/Downloads` afterwards got a plain
# folder icon because the config no longer pointed at it. Only Documents, which
# existed for the git clone, came out right.
if [ -f "$HOME/.config/user-dirs.dirs" ]; then
    printf "${INFO} Creating XDG user directories...\n"
    (
        # shellcheck disable=SC1091
        source "$HOME/.config/user-dirs.dirs"
        # Projects too: xdg-user-dirs 0.20 has it as a default, and missing from
        # the file, it was added in the installer's language - a Russian or
        # Spanish system got ~/Проекты or ~/Proyectos next to the English rest.
        for d in "$XDG_DESKTOP_DIR" "$XDG_DOWNLOAD_DIR" "$XDG_TEMPLATES_DIR" \
                 "$XDG_PUBLICSHARE_DIR" "$XDG_DOCUMENTS_DIR" "$XDG_MUSIC_DIR" \
                 "$XDG_PICTURES_DIR" "$XDG_VIDEOS_DIR" "${XDG_PROJECTS_DIR:-}"; do
            [ -n "$d" ] && [ "$d" != "$HOME" ] && [ "$d" != "$HOME/" ] && mkdir -p "$d"
        done
    )
    echo "  ${OK} Created user directories (Documents, Downloads, Videos, etc.)"
fi
# Now the update only registers what exists (and adds any newer defaults such
# as Projects) instead of un-configuring the missing ones.
if command -v xdg-user-dirs-update &> /dev/null; then
    xdg-user-dirs-update 2>/dev/null || true
fi

# Copy mimeapps.list, and xdg-terminals.list: the terminal xdg-terminal-exec
# opens Terminal=true apps in (foot, not the foot client or server entries).
printf "\n${INFO} Copying MIME type associations...\n"
for file in mimeapps.list xdg-terminals.list; do
    if [ -f "$SCRIPT_DIR/config/$file" ]; then
        deploy_config_file "$file"
    fi
done

# Copy config directories
printf "\n${INFO} Copying configuration directories...\n"
mkdir -p "$HOME/.config"

# List of config directories to copy
config_dirs=(
    "hypr"
    # The compositor's config. Copied whole, like the others: mango reloads
    # 150 ms after the last change to any file it sources, so a copy into a
    # running session lands as one reload.
    "mango"
    # NOT herdr: ~/.config/herdr is also herdr's runtime directory - the running
    # server's sockets, session.json and its logs live next to config.toml - so
    # moving it aside wholesale took the saved session and the live sockets with
    # it on every re-run. It is deployed file by file further down.
    "rust-bar"
    "wallust"
    "foot"
    "rofi"
    "dunst"
    "fastfetch"
    "btop"
    "cava"
    "Mousepad"
    "qt5ct"
    "qt6ct"
    "Thunar"
    "xfce4"
    # GTK font, cursor theme/size and prefer-dark. initial-boot.sh sets the
    # theme names over gsettings, but GTK3 itself reads this file, and without
    # it the font drops to the default 11pt Cantarell.
    "gtk-3.0"
    # GTK4 apps that do not link libadwaita (pavucontrol) ignore gsettings
    # color-scheme, the xdg-desktop-portal appearance setting AND gtk-3.0's
    # settings.ini. Without this they render in GTK4's built-in light Adwaita.
    "gtk-4.0"
)

# Drop-in directories: deployed file by file INTO ~/.config/<dir> (after the
# loop below), never moved aside whole. They are where the user and other
# programs keep files of their own too - another environment.d/*.conf, a
# fonts.conf, an installed Kvantum theme - and replacing the directory took
# those into a backup, where they silently stopped applying.
dropin_dirs=(
    # LC_TIME for the whole graphical session: 24-hour clock, Monday-first
    # calendar and Cyrillic month names. Needs install-scripts/locales.sh to
    # have generated ru_RU.UTF-8, or glibc falls back to C in silence.
    "environment.d"
    # 99-no-ligatures.conf turns off liga/clig/calt/dlig and swaps JetBrains
    # Mono and Fira Code for their no-ligature cuts. Without it a fresh machine
    # gets ligatures everywhere - ->, =>, != rendered as single glyphs.
    "fontconfig"
    # The Kvantum theme the Qt apps use, and its kvantum.kvconfig.
    "Kvantum"
    # MangoHud.conf is not just an overlay layout: fps_limit and vsync in it
    # actively cap and pace the game, so it is the panel tuning (48-75 Hz
    # FreeSync window, cap 3 under the 75 Hz ceiling) in file form. Inert
    # unless a game is launched with `mangohud %command%` - see GAMES_README.md.
    "MangoHud"
    # filter-chain.conf.d/99-mic-denoise.conf: RNNoise in front of the default
    # mic, run by filter-chain.service (install-scripts/pipewire.sh enables it
    # and installs the plugin). A drop-in dir because ~/.config/pipewire is
    # where every other PipeWire/WirePlumber tweak of the user's lives too.
    "pipewire"
    # wireplumber.conf.d/51-usb-amp-soft-volume.conf: the XY-C50H amplifier's
    # USB sound card (JieLi BR21) has a fake hardware volume (0 dB..0 dB) its
    # firmware ignores, so volume is done in software for it, and it is shown
    # as S30_CCCP. Matches only that card; inert on machines without it.
    "wireplumber"
)

# Where each directory's backup ended up, keyed by directory name. The wallust
# seeding further down reads this to recover the live palette from the copy it
# just displaced - see the comment there.
declare -A BACKUP_OF

# Set ~/.config/<dir> aside as <backup>: moved there - all but rust-bar/, which
# is copied there and then emptied in place by the loop. The bar watches
# ~/.config/rust-bar itself (inotify) for the palette wallust writes into it,
# and a watch stays on the directory it was put on: moved aside, the bar went on
# watching the backup and kept the old colours until it restarted.
back_up_dir() { # dir backup
    if [ "$1" != rust-bar ]; then
        # -T: treat the target as a name, never as a directory to move into,
        # so a lost race fails loudly instead of silently nesting.
        mv -T "$HOME/.config/$1" "$2"
        return
    fi
    # mkdir fails on a taken name, as mv -T does. A partial copy is no backup.
    mkdir "$2" || return 1
    cp -a "$HOME/.config/$1/." "$2/" && return 0
    rm -rf "$2"
    return 1
}

# A directory is "half-replaced" from the moment it is set aside until its copy
# and state restore are done. If the run is stopped in that window (Ctrl-C, the
# terminal closed, a kill), put the original back instead of leaving a partial
# copy with the real one stranded in a backup.
_replacing=""
rollback_replace() {
    [ -n "$_replacing" ] || return 0
    local _d="${_replacing%%|*}" _b="${_replacing#*|}"
    # rust-bar/ goes back in place, the way it was set aside (back_up_dir).
    if [ "$_d" = rust-bar ]; then
        find "$HOME/.config/$_d" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} + \
            && cp -a "$_b/." "$HOME/.config/$_d/" && rm -rf "$_b"
    else
        rm -rf "$HOME/.config/$_d" && mv -T "$_b" "$HOME/.config/$_d"
    fi && echo "  ${WARN} Put your original $_d back (from $(basename "$_b"))"
    unset "BACKUP_OF[$_d]"
    _replacing=""
}
# SIGPIPE is ignored for the whole run, not only inside the handler.
# dotfiles-main.sh runs this script as `copy.sh | tee`, and Ctrl-C or a closed
# terminal kills tee as well, so the next write went to a pipe with no reader
# and SIGPIPE ended the script before the rollback could run - the original
# stayed in its backup behind a half-copied directory. For Ctrl-C that write
# was the handler's own echo; for SIGHUP and SIGTERM it comes even earlier,
# from bash reporting the killed cp ("Hangup") before the handler starts.
# Ignored, those writes just fail. The handler also ignores INT, TERM and HUP,
# so a second Ctrl-C cannot cut the rm/mv short: the commands it starts
# inherit the ignored signals.
trap '' PIPE
trap 'trap "" INT TERM HUP; echo; rollback_replace; exit 130' INT TERM HUP

for dir in "${config_dirs[@]}"; do
    if [ -d "$SCRIPT_DIR/config/$dir" ]; then
        # Back up to a timestamped name. A fixed "$dir.backup" target breaks on
        # re-run: the second run moves the config *inside* the existing backup,
        # and the third fails outright with "Directory not empty" - silently,
        # since the error was discarded - leaving the old config in place to be
        # merged over rather than replaced.
        # An existing directory that is byte-for-byte the repo copy holds
        # nothing worth keeping (diff -rq also reports files that exist on one
        # side only, so a hypr/ carrying the first-boot marker or a rofi/ with
        # its wallpaper link still counts as different and is still backed up).
        # Without this, anything another install script had already put in
        # place - or a re-run right after a clean install - left a *.backup-<stamp>
        # directory of identical content behind.
        # gtk-3.0 is compared with $HOME already filled into its bookmarks (the
        # expansion further down), which is what an up-to-date install holds.
        # Compared raw, it always differed, so every re-run moved it aside and
        # the Thunar bookmarks added since were left only in the backup.
        _cmp_src="$SCRIPT_DIR/config/$dir"
        _cmp_tmp=""
        if [ "$dir" = "gtk-3.0" ] && [ -f "$_cmp_src/bookmarks" ]; then
            _cmp_tmp=$(mktemp -d)
            cp -r "$_cmp_src/." "$_cmp_tmp/"
            sed -i "s|\$HOME|$HOME_URI|g" "$_cmp_tmp/bookmarks"
            _cmp_src="$_cmp_tmp"
        fi
        # hypr and mango likewise: compared against the repo copy with this
        # machine's state already in it - the lock screen's generated
        # hyprlock-monitors.conf (rewritten at every login and lock), the monitor
        # layout and a chosen animation preset. Everything below restores those
        # onto the fresh copy anyway, so without this the directory never
        # matched again and every re-run backed it up (~9 MB). When it does
        # match, the identical branch copies THIS tree, so nothing is reset.
        if [ "$dir" = "hypr" ] && [ -f "$HOME/.config/hypr/hyprlock-monitors.conf" ]; then
            _cmp_tmp=$(mktemp -d)
            cp -r "$_cmp_src/." "$_cmp_tmp/"
            cp "$HOME/.config/hypr/hyprlock-monitors.conf" "$_cmp_tmp/hyprlock-monitors.conf"
            _cmp_src="$_cmp_tmp"
        fi
        if [ "$dir" = "mango" ] && [ -d "$HOME/.config/mango" ]; then
            _live="$HOME/.config/mango"
            _cmp_tmp=$(mktemp -d)
            cp -r "$_cmp_src/." "$_cmp_tmp/"
            if [ -f "$_live/monitors.conf" ]; then
                cp "$_live/monitors.conf" "$_cmp_tmp/monitors.conf"
            fi
            if [ -f "$_live/animations.conf" ] \
               && is_animation_preset "$_live/animations.conf" "$_cmp_tmp/animations"; then
                cp "$_live/animations.conf" "$_cmp_tmp/animations.conf"
            fi
            # Monitor profiles saved by hand, which the repo does not have.
            for _p in "$_live"/Monitor_Profiles/*; do
                if [ -f "$_p" ] && [ ! -e "$_cmp_tmp/Monitor_Profiles/${_p##*/}" ]; then
                    mkdir -p "$_cmp_tmp/Monitor_Profiles"
                    cp "$_p" "$_cmp_tmp/Monitor_Profiles/"
                fi
            done
            _cmp_src="$_cmp_tmp"
        fi
        # xfce4: Thunar rewrites its last-* window and view keys in thunar.xml
        # (window size, column widths, last view) as it is used, so every re-run
        # after opening Thunar backed xfce4 up and reset them. Compared with the
        # live thunar.xml in place when the two differ only in those keys - and
        # then kept, as the tree the identical branch copies.
        _tx="xfconf/xfce-perchannel-xml/thunar.xml"
        if [ "$dir" = "xfce4" ] && [ -f "$HOME/.config/xfce4/$_tx" ] && [ -f "$_cmp_src/$_tx" ] \
           && cmp -s <(grep -v 'name="last-' "$_cmp_src/$_tx") <(grep -v 'name="last-' "$HOME/.config/xfce4/$_tx"); then
            _cmp_tmp=$(mktemp -d)
            cp -r "$_cmp_src/." "$_cmp_tmp/"
            cp "$HOME/.config/xfce4/$_tx" "$_cmp_tmp/$_tx"
            _cmp_src="$_cmp_tmp"
        fi
        # The settings apply_user_state carries over, already in the comparison
        # copy - and, when that is all that differs, in what gets copied.
        case "$dir" in
        rofi|gtk-3.0|wallust|Kvantum|qt5ct|qt6ct)
            if [ -d "$HOME/.config/$dir" ]; then
                if [ -z "$_cmp_tmp" ]; then
                    _cmp_tmp=$(mktemp -d)
                    cp -r "$_cmp_src/." "$_cmp_tmp/"
                    _cmp_src="$_cmp_tmp"
                fi
                apply_user_state "$dir" "$HOME/.config/$dir" "$_cmp_tmp" quiet
            fi
            ;;
        esac
        # Runtime files this script seeds itself (all gitignored), left out of the
        # comparison: with them counted, hypr, rust-bar, wallust, rofi and cava
        # were backed up on every re-run with no edits at all, ~12 MB each time.
        # The "identical" branch copies the repo over the existing directory, so
        # they stay in place - the repo has none of them to overwrite with. Not
        # mango/monitors.conf: that IS tracked, and the identical
        # branch would reset them to the templates with no backup to recover from.
        # mango/wallust/, rofi/wallust/ and wallust/output/ hold only wallust
        # output and have no tracked file at all, so they are left out whole;
        # mango/state/ is what MachineConf.sh and WallustSwww.sh write at login
        # and on a wallpaper change.
        _cmp_x=()
        case "$dir" in
            hypr)       _cmp_x=(.initial_startup_done .wallpaper_current .wallpaper_modified .wallpaper_video .wallpaper_video_frame.png wallust) ;;
            mango)      _cmp_x=(wallust state) ;;
            rust-bar)   _cmp_x=(wallust-colors.json) ;;
            wallust)    _cmp_x=(output) ;;
            rofi)       _cmp_x=(wallust .current_wallpaper) ;;
            cava)       _cmp_x=(config) ;;
            # DisplayDensity.sh's drop-in for the notifications,
            # dunstrc.d/90-display-density.conf: written at login when the main
            # screen has big pixels, removed again for a normal one, which
            # leaves the folder empty. The repo ships no dunstrc.d, so the
            # identical branch leaves the folder as it is.
            dunst)      _cmp_x=(dunstrc.d) ;;
            # The wallust outputs in them (wallust_targets, seeded further
            # down) - wallust's, not the repo's, so counted they backed these
            # three up on every re-run with nothing edited.
            btop)       _cmp_x=(wallust.theme wallust-palette.json) ;;
            gtk-3.0|gtk-4.0) _cmp_x=(wallust.css) ;;
            # Thunar rewrites accels.scm whenever it quits (its own header, its
            # own order), and the tracked one is only comments - so opening
            # Thunar once made every later re-run back up Thunar/ for nothing.
            # A replaced Thunar/ gets the user's accels.scm back (restore_state).
            Thunar)     _cmp_x=(accels.scm) ;;
        esac
        # Never tracked anywhere (gitignored): python's bytecode caches next to
        # the dots' scripts would otherwise force a backup for nothing.
        _cmp_x+=(__pycache__)
        _cmp_args=()
        for _x in "${_cmp_x[@]}"; do
            _cmp_args+=(-x "$_x")
        done
        _same=no
        if [ -d "$HOME/.config/$dir" ] && diff -rq "${_cmp_args[@]}" "$_cmp_src" "$HOME/.config/$dir" >/dev/null 2>&1; then
            _same=yes
        fi
        if [ "$_same" = yes ]; then
            echo "  ${NOTE} Existing $dir is identical to the repo copy - no backup needed"
        elif [ -d "$HOME/.config/$dir" ]; then
            # The stamp only has second resolution, so two runs inside the same
            # second would collide and mv would nest again. Find a free name.
            backup="$HOME/.config/$dir.backup-$BACKUP_STAMP"
            _n=1
            while [ -e "$backup" ]; do
                backup="$HOME/.config/$dir.backup-$BACKUP_STAMP-$_n"
                _n=$((_n + 1))
            done
            if back_up_dir "$dir" "$backup"; then
                printf "  ${NOTE} Backed up existing $dir to $(basename "$backup")\n"
                BACKUP_OF["$dir"]="$backup"
                _replacing="$dir|$backup"
                # rust-bar/ was copied (back_up_dir): emptied now that a
                # rollback can put it back - all but its palette, which stays
                # where the bar reads it.
                if [ "$dir" = rust-bar ]; then
                    find "$HOME/.config/$dir" -mindepth 1 -maxdepth 1 ! -name wallust-colors.json -exec rm -rf -- {} +
                fi
            else
                echo "  ${ERROR} Could not back up existing $dir - skipping it rather than merging over it"
                copy_failed+=("$dir")
                # The comparison copy (a full hypr tree, ~9 MB) was left in
                # $TMPDIR on this path before.
                if [ -n "$_cmp_tmp" ]; then
                    rm -rf "$_cmp_tmp"
                fi
                continue
            fi
        fi

        # Identical: copy the tree it was compared against (for hypr, the one
        # with this machine's state in it), so the templates never reset it.
        # Backed up: the plain repo copy - the state is restored from the backup
        # further down.
        _copy_src="$SCRIPT_DIR/config/$dir"
        if [ "$_same" = yes ] && [ -n "$_cmp_tmp" ]; then
            _copy_src="$_cmp_tmp"
            printf "  ${INFO} Copying $dir (repo copy with this machine's state kept) to $HOME/.config/\n"
        else
            printf "  ${INFO} Copying $dir from $SCRIPT_DIR/config/$dir to $HOME/.config/\n"
        fi
        # Thunar counts as identical with its own accels.scm (see _cmp_x), and
        # the copy below would replace that with the repo's comment-only file -
        # the user's shortcuts gone, with no backup. Kept across the copy.
        _keep_accels=""
        if [ "$dir" = Thunar ] && [ "$_same" = yes ] && [ -f "$HOME/.config/Thunar/accels.scm" ]; then
            _keep_accels=$(cat "$HOME/.config/Thunar/accels.scm")
        fi
        mkdir -p "$HOME/.config/$dir"
        if cp -r "$_copy_src/." "$HOME/.config/$dir/" 2>&1; then
            echo "  ${OK} Copied $dir"
            if [ -n "$_keep_accels" ]; then
                printf '%s\n' "$_keep_accels" > "$HOME/.config/Thunar/accels.scm"
            fi
            if [ -n "${BACKUP_OF[$dir]:-}" ]; then
                restore_state "$dir" "${BACKUP_OF[$dir]}"
            fi
        else
            echo "  ${ERROR} Failed to copy $dir - keeping the version that was there"
            copy_failed+=("$dir")
            rollback_replace
        fi
        _replacing=""
        if [ -n "$_cmp_tmp" ]; then
            rm -rf "$_cmp_tmp"
        fi
    else
        printf "  ${WARN} $dir not found in $SCRIPT_DIR/config/, skipping\n"
    fi
done

# The drop-in directories, file by file. Each repo file is compared with what
# is there after apply_user_state has put the user's settings into a copy of it,
# so a file that differs only by those is not backed up; one that differs
# otherwise is kept beside it as a stamped backup.
# Files the repo does not have are not touched.
for dir in "${dropin_dirs[@]}"; do
    [ -d "$SCRIPT_DIR/config/$dir" ] || continue
    _want=$(mktemp -d) || { copy_failed+=("$dir"); continue; }
    cp -r "$SCRIPT_DIR/config/$dir/." "$_want/"
    if [ -d "$HOME/.config/$dir" ]; then
        apply_user_state "$dir" "$HOME/.config/$dir" "$_want" quiet
    fi
    _dropin_ok=yes
    while IFS= read -r -d '' _f; do
        _rel="${_f#"$_want"/}"
        _dst="$HOME/.config/$dir/$_rel"
        if [ -f "$_dst" ] && cmp -s "$_f" "$_dst"; then
            continue
        fi
        deploy_file "$_f" "$_dst" "$dir/$_rel" backup || _dropin_ok=no
    done < <(find "$_want" -type f -print0)
    rm -rf "$_want"
    if [ "$_dropin_ok" = yes ]; then
        echo "  ${OK} Copied $dir (file by file - files of your own in it stay)"
    else
        echo "  ${ERROR} Failed to copy some of $dir"
    fi
done

# Create MangoHud's log folder
#
# Shift_L+F2 (toggle_logging) writes a CSV into MangoHud.conf's output_folder,
# and MangoHud opens that file with a plain ofstream - it never creates the
# folder, so with the folder missing the toggle writes nothing and says
# nothing. The tracked conf used to say /home/mentefria/mangologs, which was
# missing even on this machine and cannot be created on one with another user
# name; it says ~/mangologs now (MangoHud expands a leading ~ itself). Read from
# the deployed conf so the folder and the setting cannot drift apart.
_mh_logs="$(sed -n 's/^output_folder=//p' "$HOME/.config/MangoHud/MangoHud.conf" 2>/dev/null | tail -1)"
case "$_mh_logs" in "~/"*) _mh_logs="$HOME/${_mh_logs#\~/}" ;; esac
if [ -n "$_mh_logs" ]; then
    mkdir -p "$_mh_logs" && echo "  ${OK} MangoHud logs (Shift_L+F2) go to $_mh_logs"
fi

# Expand $HOME in the Thunar sidebar bookmarks
#
# GTK reads this file as a list of absolute file:// URIs and does no variable
# expansion of its own, so the tracked copy cannot just say $HOME - but it also
# must not hardcode one machine's home, which is what it did before: every
# bookmark pointed at /home/mentefria and every one of them was dead on any
# other machine. Tracked as a template, substituted here.
printf "\n${INFO} Expanding \$HOME in GTK bookmarks...\n"
_bookmarks="$HOME/.config/gtk-3.0/bookmarks"
if [ -f "$_bookmarks" ]; then
    if sed -i "s|\$HOME|$HOME_URI|g" "$_bookmarks"; then
        echo "  ${OK} Thunar sidebar bookmarks point at $HOME"
    else
        echo "  ${ERROR} Could not expand \$HOME in $_bookmarks - the sidebar bookmarks will be dead links"
    fi
fi

# Seed the wallust output files
#
# Every path below is a `target` in config/wallust/wallust.toml, so it is
# regenerated in full on every wallpaper change. That makes them runtime state,
# and they are gitignored for it - see .gitignore. But they are not optional:
#
#   - mango/config.conf sources mango/wallust/colors.conf (optional: without it
#     the borders take settings.conf's fallback palette, but seeding keeps the
#     colours consistent with the rest)
#   - thirteen rofi themes `@theme` colors-rofi.rasi
#
# A missing file at most of those is a config error on first launch, not a
# silent fallback, and first launch happens before initial-boot.sh has had a
# chance to run wallust. So a rendered snapshot of each ships in defaults/ and
# is copied into place here. wallust overwrites all of them on first login.
#
# On a RE-RUN the live palette is recovered from the backup rather than
# reverted to the snapshot. This needs saying because it is not obvious: every
# one of these files sits inside a directory the loop above backs up and
# replaces wholesale, so by the time we get here the live copy has already been
# moved aside (all but rust-bar's, which stays in place - see back_up_dir).
# Without the recovery step a re-install would silently reset the
# desktop to the snapshot palette - and it would STAY there, because
# initial-boot.sh is guarded by ~/.config/hypr/.initial_startup_done and does
# not run a second time. Nothing would repaint until the next wallpaper change.
printf "\n${INFO} Seeding wallust output files...\n"
# (wallust_targets is defined at the top; restore_state already put a backed-up
# palette back as each directory was copied, so this mostly seeds a fresh install.)

for _target in "${wallust_targets[@]}"; do
    _seed="$SCRIPT_DIR/defaults/$_target"
    _dest="$HOME/.config/$_target"
    # "mango/wallust/colors.conf" -> dir "mango", rest "wallust/colors.conf"
    _dir="${_target%%/*}"
    _rest="${_target#*/}"
    _live="${BACKUP_OF[$_dir]:+${BACKUP_OF[$_dir]}/$_rest}"

    if [ -e "$_dest" ]; then
        echo "  ${NOTE} $_target already present - left alone"
        continue
    fi

    mkdir -p "$(dirname "$_dest")"

    if [ -n "$_live" ] && [ -f "$_live" ]; then
        if cp "$_live" "$_dest"; then
            echo "  ${OK} Kept your current palette for $_target"
            continue
        fi
        echo "  ${WARN} Could not recover $_target from the backup - falling back to the shipped default"
    fi

    if [ ! -f "$_seed" ]; then
        echo "  ${ERROR} Missing seed defaults/$_target - $_dest will not exist until wallust runs"
        continue
    fi

    if cp "$_seed" "$_dest"; then
        echo "  ${OK} Seeded $_target"
    else
        echo "  ${ERROR} Failed to seed $_target"
    fi
done

# The icon theme in the palette just seeded or kept. gtk-3.0/settings.ini and
# qt5ct/qt6ct name Flat-Remix-Wallust-Dark, which IconsWallust.py generates from
# Flat-Remix-Blue-Dark; on a fresh install initial-boot.sh builds it at first
# login, but a re-run never reaches initial-boot.sh again, and until the next
# wallpaper change those files would name a theme that does not exist. Quiet
# no-op when Flat-Remix-Blue-Dark is not installed yet (gtk_themes.sh).
printf "\n${INFO} Building the wallust icon theme...\n"
if "$HOME/.config/hypr/scripts/IconsWallust.py"; then
    if [ -f "$HOME/.icons/Flat-Remix-Wallust-Dark/index.theme" ]; then
        echo "  ${OK} Flat-Remix-Wallust-Dark is in the current palette"
    else
        echo "  ${NOTE} Flat-Remix-Blue-Dark not installed yet - initial-boot.sh builds it at first login"
    fi
else
    echo "  ${WARN} IconsWallust.py failed - the icons follow the wallpaper from the next wallpaper change"
fi

# The Kvantum theme, for the same reason: kvantum.kvconfig names Wallust, which
# KvantumWallust.py generates from KvGnomeDark (shipped by kvantum) and the
# palette. Until it exists, Qt apps fall back to Kvantum's default theme.
printf "\n${INFO} Building the wallust Kvantum theme...\n"
if "$HOME/.config/hypr/scripts/KvantumWallust.py"; then
    if [ -f "$HOME/.config/Kvantum/Wallust/Wallust.kvconfig" ]; then
        echo "  ${OK} Kvantum theme Wallust is in the current palette"
    else
        echo "  ${NOTE} kvantum not installed yet - initial-boot.sh builds the theme at first login"
    fi
else
    echo "  ${WARN} KvantumWallust.py failed - the Qt apps follow the wallpaper from the next wallpaper change"
fi

# The GTK3 theme: dark Adwaita in the wallust colours, under two names -
# Wallust-A and Wallust-B - so that a wallpaper change can switch between them
# and every open GTK3 app reloads (hypr/scripts/GtkReload.sh). In ~/.themes
# because the theme reads ~/.config/gtk-3.0/wallust.css by a path relative to
# ~/.themes/Wallust-A/gtk-3.0. Copied over in place (cp -rT), never deleted first.
printf "\n${INFO} Installing the Wallust GTK theme...\n"
for _t in Wallust-A Wallust-B; do
    if mkdir -p "$HOME/.themes/$_t" && cp -rT "$SCRIPT_DIR/themes/$_t" "$HOME/.themes/$_t"; then
        echo "  ${OK} ~/.themes/$_t"
    else
        echo "  ${ERROR} Failed to install ~/.themes/$_t"
    fi
done
# initial-boot.sh selects it at the first login, but a re-run never gets there
# again: a session still on plain Adwaita (or on nothing) is moved over here.
# Quietly does nothing without a session bus.
case "$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null)" in
    "'Adwaita'"|"''")
        gsettings set org.gnome.desktop.interface gtk-theme Wallust-A 2>/dev/null \
            && echo "  ${OK} GTK theme set to Wallust-A"
        ;;
esac

# Deploy secrets.zsh, but only if the user does not already have one
#
# Two things here are load-bearing:
#
#   - "zsh" is deliberately NOT in config_dirs above. That loop backs up and
#     *replaces* whole directories, which would move a filled-in secrets.zsh
#     out from under the user on every re-run.
#
#   - The copy is guarded by a -e test. The tracked copy of this file holds
#     placeholder values, so overwriting a real one would silently replace live
#     credentials with "sk-ant-1234" - and the only symptom would be every
#     authenticated tool failing at once, with nothing pointing at the cause.
#     Create when missing, never overwrite.
printf "\n${INFO} Setting up machine-local secrets...\n"
if [ -f "$SCRIPT_DIR/config/zsh/secrets.zsh" ]; then
    mkdir -p "$HOME/.config/zsh"

    if [ -e "$HOME/.config/zsh/secrets.zsh" ]; then
        echo "  ${NOTE} ~/.config/zsh/secrets.zsh already exists - left untouched"
    else
        cp "$SCRIPT_DIR/config/zsh/secrets.zsh" "$HOME/.config/zsh/secrets.zsh"
        chmod 600 "$HOME/.config/zsh/secrets.zsh"
        echo "  ${OK} Created ~/.config/zsh/secrets.zsh (mode 600)"
        echo "  ${NOTE} Everything in it is commented out - uncomment the keys you use and"
        echo "  ${NOTE} replace the placeholder values with the real ones"
    fi
fi

# Deploy the herdr layout functions.
#
# Separate from the config_dirs loop for the same reason secrets.zsh is: that loop
# replaces whole directories, and ~/.config/zsh holds a filled-in secrets.zsh that
# must survive. This file is the opposite case - it is entirely repo-owned, carries
# no user data, and .zshrc sources it - so unlike secrets.zsh it is copied
# unconditionally and a newer version always wins.
if [ -f "$SCRIPT_DIR/config/zsh/herdr-layouts.zsh" ]; then
    mkdir -p "$HOME/.config/zsh"
    if cp "$SCRIPT_DIR/config/zsh/herdr-layouts.zsh" "$HOME/.config/zsh/herdr-layouts.zsh"; then
        echo "  ${OK} Copied herdr-layouts.zsh (hdl / hds / hdlm / hsl)"
    else
        echo "  ${ERROR} Failed to copy herdr-layouts.zsh"
    fi
fi

# Copy the wallpaper library
#
# The dots hardcode $HOME/Pictures/wallpapers in WallpaperSelect.sh,
# WallpaperRandom.sh and the bar's carousel (rust-bar/src/wallpaper.rs), so an empty directory there means
# the wallpaper picker opens with nothing in it.
printf "\n${INFO} Copying wallpapers...\n"
if [ -d "$SCRIPT_DIR/wallpapers" ]; then
    mkdir -p "$HOME/Pictures/wallpapers"
    # No backup/replace dance here: wallpapers are additive. Overwriting only
    # the ones we ship leaves anything the user added themselves alone.
    if cp -r "$SCRIPT_DIR/wallpapers/." "$HOME/Pictures/wallpapers/"; then
        echo "  ${OK} Copied $(find "$SCRIPT_DIR/wallpapers" -type f | wc -l) wallpapers to ~/Pictures/wallpapers"
    else
        echo "  ${ERROR} Failed to copy wallpapers"
    fi
fi

# Seed the active wallpaper
#
# initial-boot.sh loads $HOME/.config/hypr/wallpaper_effects/.wallpaper_current
# and does nothing at all if that file is missing - no wallpaper, and no wallust
# run to colour the bar from it. The file is a copy of the active wallpaper
# rather than a path, so it is runtime state and is not tracked; this is where
# the default gets chosen.
DEFAULT_WALLPAPER="sovietpunk/sovietpunk_2k_2560x1440.png"

# hypr/'s state from a backup (the first-boot marker, the active wallpaper, the
# monitor layout, the animation preset, the video wallpaper) was already put back
# by restore_state, right after the loop above copied hypr/.

# Deploy herdr's config, sounds and plugins (agent-notify, agent-awake,
# agent-order, agent-labels, git-changes) INTO ~/.config/herdr, never replacing
# it. (install-scripts/herdr.sh registers the plugins.)
#
# That directory is also where herdr keeps its runtime state (herdr.sock,
# herdr-client.sock, session.json, logs), so the backup-and-replace loop above
# would move the saved session and the running server's sockets into a
# .backup-<stamp> directory - clients could no longer find the server, and the
# next start came up with no session. Only the files the repo owns are touched;
# a config.toml that differs is backed up next to itself first.
#
# herdr_resolve fills __HOME__ in as install-scripts/herdr.sh does (see there):
# the binds are shell commands in double-quoted TOML strings, so a home that
# needs quoting (a space: /home/John Doe) goes in single-quoted, TOML-escaped.
# Filled in raw here first, herdr.sh found nothing left to fix and every tab
# bind and ALT+Q ran "/home/John" with arguments. <out> "-" is stdout.
herdr_resolve() { # template out
    python3 - "$1" "$2" <<'PY'
import os, shlex, sys
home = shlex.quote(os.path.expanduser("~")).replace("\\", "\\\\").replace('"', '\\"')
with open(sys.argv[1]) as f:
    text = f.read().replace("__HOME__", home)
if sys.argv[2] == "-":
    sys.stdout.write(text)
else:
    with open(sys.argv[2], "w") as f:
        f.write(text)
PY
}
printf "\n${INFO} Deploying herdr config...\n"
if [ -d "$SCRIPT_DIR/config/herdr" ]; then
    mkdir -p "$HOME/.config/herdr"
    _herdr_cfg="$HOME/.config/herdr/config.toml"
    # Compare against the template with this machine's $HOME filled in, which
    # is what an up-to-date install holds - otherwise every re-run backed up an
    # identical file just because its placeholders had been resolved.
    _bk=""
    if [ -f "$_herdr_cfg" ] && ! herdr_resolve "$SCRIPT_DIR/config/herdr/config.toml" - | cmp -s - "$_herdr_cfg"; then
        _bk=backup
    fi
    # [[keys.command]] entries need absolute paths, and a tracked dotfile cannot
    # carry one machine's $HOME, so the repo copy says __HOME__. Resolved HERE,
    # not only in install-scripts/herdr.sh: running dotfiles-main.sh on its own
    # (which the installer suggests as the retry for a failed dots step) used to
    # lay the template back down and leave every tab and close-workspace bind
    # pointing at __HOME__/.local/bin. Resolved before it is put in place, so
    # herdr never reads the template.
    _herdr_new=$(mktemp)
    chmod 644 "$_herdr_new"
    if ! herdr_resolve "$SCRIPT_DIR/config/herdr/config.toml" "$_herdr_new"; then
        echo "  ${ERROR} Could not resolve __HOME__ in herdr's config.toml - not copied"
        copy_failed+=("herdr/config.toml")
    elif deploy_file "$_herdr_new" "$_herdr_cfg" herdr/config.toml "$_bk"; then
        echo "  ${OK} Copied herdr config (paths resolved to $HOME)"
    fi
    rm -f "$_herdr_new"
    # The rest: the plugins and sounds.
    for _src in "$SCRIPT_DIR/config/herdr/"*; do
        [ "${_src##*/}" != config.toml ] || continue
        if ! cp -r "$_src" "$HOME/.config/herdr/"; then
            echo "  ${ERROR} Failed to copy herdr/${_src##*/}"
            copy_failed+=("herdr/${_src##*/}")
        fi
    done
fi

# Deploy LibreWolf's setup: the new tab (2 rows x 10 pinned sites, wider gaps),
# which is also the start page, the pre-157 look in its own dark colours, and
# a dark drop-down of saved logins.
#
# NOT in config_dirs: ~/.config/librewolf is where a fresh LibreWolf keeps its
# profiles, so moving it aside would take the bookmarks, logins and history with
# it. Three files go in:
#   - librewolf.overrides.cfg into the profile ROOT, read at every start: the
#     prefs, including the one that makes the two stylesheets below load.
#   - chrome/userContent.css (new-tab tile spacing) and chrome/userChrome.css
#     (the dark login drop-down) into the profile itself, whose directory has a
#     random name and does not exist until LibreWolf first starts - so on a
#     fresh install it is started once here, headless, to create it.
# The root is ~/.librewolf when that holds a profiles.ini (an install that
# predates LibreWolf's XDG support keeps using it), else the XDG one - and the
# overrides file is looked for in the same root, so the two always match.
printf "\n${INFO} Setting up LibreWolf...\n"
_lw_src="$SCRIPT_DIR/config/librewolf"
if [ -d "$_lw_src" ] && ! command -v librewolf >/dev/null 2>&1; then
    echo "  ${WARN} librewolf is not installed - its settings were skipped"
elif [ -d "$_lw_src" ]; then
    if [ -f "$HOME/.librewolf/profiles.ini" ]; then
        _lw_root="$HOME/.librewolf"
    else
        _lw_root="${XDG_CONFIG_HOME:-$HOME/.config}/librewolf/librewolf"
    fi
    # The profile this LibreWolf install starts with: Default= in its
    # [Install<hash>] section, relative to the root unless absolute.
    _lw_profile() {
        local _p
        _p=$(sed -n '/^\[Install/,/^\[/s/^Default=//p' "$_lw_root/profiles.ini" 2>/dev/null | head -n 1)
        [ -n "$_p" ] || return 1
        case "$_p" in /*) ;; *) _p="$_lw_root/$_p" ;; esac
        [ -d "$_p" ] && printf '%s\n' "$_p"
    }

    # The overrides file goes in first, so the headless start below already
    # applies it.
    mkdir -p "$_lw_root"
    _lw_cfg="$_lw_root/librewolf.overrides.cfg"
    _bk=""
    if [ -f "$_lw_cfg" ] && ! cmp -s "$_lw_src/librewolf.overrides.cfg" "$_lw_cfg"; then
        _bk=backup
    fi
    if deploy_file "$_lw_src/librewolf.overrides.cfg" "$_lw_cfg" librewolf.overrides.cfg "$_bk"; then
        echo "  ${OK} Copied librewolf.overrides.cfg"
    fi

    _lw_dir=$(_lw_profile)
    if [ -z "$_lw_dir" ]; then
        # --screenshot loads the page and exits by itself; --no-remote keeps it
        # from handing off to a LibreWolf that is already running.
        _lw_tmp=$(mktemp -d)
        timeout 60 librewolf --headless --no-remote --screenshot "$_lw_tmp/first-start.png" about:blank >/dev/null 2>&1
        rm -rf "$_lw_tmp"
        _lw_dir=$(_lw_profile)
    fi
    if [ -z "$_lw_dir" ]; then
        echo "  ${WARN} Could not find or create a LibreWolf profile - copy userContent.css and userChrome.css from $_lw_src/chrome/ into its chrome/ folder by hand"
    else
        for _lw_name in userContent.css userChrome.css; do
            case "$_lw_name" in
                userContent.css) _lw_what="new-tab tile spacing" ;;
                *)               _lw_what="dark login drop-down" ;;
            esac
            _lw_css="$_lw_dir/chrome/$_lw_name"
            _bk=""
            if [ -f "$_lw_css" ] && ! cmp -s "$_lw_src/chrome/$_lw_name" "$_lw_css"; then
                _bk=backup
            fi
            if deploy_file "$_lw_src/chrome/$_lw_name" "$_lw_css" "librewolf/$_lw_name" "$_bk"; then
                echo "  ${OK} Copied $_lw_name into $(basename "$_lw_dir") ($_lw_what; restart LibreWolf if it is open)"
            fi
        done
    fi
fi

printf "\n${INFO} Setting default wallpaper...\n"
_default_src="$SCRIPT_DIR/wallpapers/$DEFAULT_WALLPAPER"
if [ -f "$HOME/.config/hypr/wallpaper_effects/.wallpaper_current" ]; then
    echo "  ${NOTE} Active wallpaper already present - left alone"
elif [ -f "$_default_src" ]; then
    mkdir -p "$HOME/.config/hypr/wallpaper_effects"
    # .wallpaper_modified is the WallpaperEffects.sh output and the background
    # of the rofi effect picker. Seed it with the unmodified image so the picker
    # has something to show before any effect has been applied.
    if cp "$_default_src" "$HOME/.config/hypr/wallpaper_effects/.wallpaper_current" &&
       cp "$_default_src" "$HOME/.config/hypr/wallpaper_effects/.wallpaper_modified"; then
        echo "  ${OK} Default wallpaper set to $DEFAULT_WALLPAPER"
    else
        echo "  ${ERROR} Failed to set default wallpaper"
    fi
else
    echo "  ${ERROR} Default wallpaper $DEFAULT_WALLPAPER not found - first boot will have no wallpaper"
fi

# Point the rofi background symlink at the deployed wallpaper.
#
# Outside the if/elif above on purpose: the link is gitignored, so a fresh
# rofi/ has none, and it used to live in the elif branch, which a re-run never
# reaches (the active wallpaper is recovered from the hypr/ backup, so the first
# branch wins). Six rofi themes then had no background until the next wallpaper
# change relinked it.
if [ -f "$_default_src" ] || [ -n "${BACKUP_OF[rofi]:-}" ]; then
    # WallustSwww.sh re-links this on every wallpaper change, so it is runtime
    # state and is gitignored. It used to be tracked, and as a symlink git
    # stores the target verbatim: it was an absolute path into /home/mentefria
    # naming a wallpaper this repo does not ship, so on any other machine the
    # six rofi themes that use it as a background got a dead link.
    #
    # Linked to ~/Pictures/wallpapers rather than into the repo, because that is
    # where the wallpaper still is after the repo is moved or deleted.
    _rofi_link="$HOME/.config/rofi/.current_wallpaper"
    # Only when missing or dangling (-e follows the link). It used to be pointed
    # at the default wallpaper on every run that did not back rofi/ up - which,
    # since rofi/ is only replaced when it differs, was every normal re-run: the
    # rofi background went back to the default while the desktop kept the
    # wallpaper you picked. A backed-up link was restored by restore_state.
    if [ -e "$_rofi_link" ]; then
        echo "  ${NOTE} rofi background left as it is"
    elif ln -sfn "$HOME/Pictures/wallpapers/$DEFAULT_WALLPAPER" "$_rofi_link"; then
        echo "  ${OK} rofi background linked to $(basename "$DEFAULT_WALLPAPER")"
    else
        echo "  ${ERROR} Could not link $_rofi_link - rofi themes will have no background"
    fi
fi

if [ ${#copy_failed[@]} -gt 0 ]; then
    mkdir -p "$(dirname "$DOTS_FAILED")"
    printf '%s\n' "${copy_failed[@]}" >"$DOTS_FAILED"
    printf "\n${ERROR} Could not copy: ${copy_failed[*]} - the version already there was kept. Fix the error above, then re-run install-scripts/dotfiles-main.sh.\n\n"
    exit 1
fi
rm -f "$DOTS_FAILED"

printf "\n${OK} Dotfiles installation complete!\n\n"
