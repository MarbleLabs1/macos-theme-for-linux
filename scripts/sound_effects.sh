#!/bin/bash
set -euo pipefail
IFS=$'\n\t'

# sound_effects.sh - Installs and configures macOS-like sound effects

# Base URL for downloading macOS sound effect (.aiff) files.
# Override via SOUNDS_BASE_URL env var or --base-url CLI flag.
DEFAULT_SOUNDS_BASE_URL="https://raw.githubusercontent.com/IvanHanloth/Rhythm2000s/main/assets/reference/mac-os-x/sounds"
SOUNDS_BASE_URL="${SOUNDS_BASE_URL:-$DEFAULT_SOUNDS_BASE_URL}"

detect_desktop_env() {
    if [ -n "${XDG_CURRENT_DESKTOP:-}" ]; then
        echo "$XDG_CURRENT_DESKTOP"
    elif [ -n "${XDG_SESSION_DESKTOP:-}" ]; then
        echo "$XDG_SESSION_DESKTOP"
    elif [ -n "${DESKTOP_SESSION:-}" ]; then
        echo "$DESKTOP_SESSION"
    elif pgrep -x "gnome-shell" &> /dev/null; then
        echo "GNOME"
    elif pgrep -x "plasmashell" &> /dev/null; then
        echo "KDE"
    elif pgrep -x "xfce4-session" &> /dev/null; then
        echo "XFCE"
    elif pgrep -x "cinnamon" &> /dev/null; then
        echo "Cinnamon"
    elif pgrep -x "mate-session" &> /dev/null; then
        echo "MATE"
    else
        echo "Unknown"
    fi
}

_run_gsettings() {
    if [ -n "${SUDO_USER:-}" ]; then
        sudo -u "$SUDO_USER" gsettings "$@" 2>/dev/null || true
    else
        gsettings "$@" 2>/dev/null || true
    fi
}

_set_kde_sound_theme() {
    local kde_config="$1"
    local theme_name="$2"

    mkdir -p "$(dirname "$kde_config")"

    if [ ! -f "$kde_config" ]; then
        cat > "$kde_config" <<END
[Sounds]
Theme=${theme_name}
END
        return 0
    fi

    local tmp_file
    tmp_file="$(mktemp)"

    awk -v theme="$theme_name" '
        BEGIN {
            in_sounds = 0
            seen_sounds = 0
            updated_theme = 0
        }
        /^\[.*\][[:space:]]*$/ {
            if (in_sounds && !updated_theme) {
                print "Theme=" theme
                updated_theme = 1
            }
            if ($0 ~ /^\[Sounds\][[:space:]]*$/) {
                in_sounds = 1
                seen_sounds = 1
            } else {
                in_sounds = 0
            }
            print $0
            next
        }
        in_sounds && /^Theme=/ {
            if (!updated_theme) {
                print "Theme=" theme
                updated_theme = 1
            }
            next
        }
        {
            print $0
        }
        END {
            if (in_sounds && !updated_theme) {
                print "Theme=" theme
            } else if (!seen_sounds) {
                if (NR > 0) {
                    print ""
                }
                print "[Sounds]"
                print "Theme=" theme
            }
        }
    ' "$kde_config" > "$tmp_file"

    cat "$tmp_file" > "$kde_config"
    rm -f "$tmp_file"
}

install_sound_effects() {
    local user_home="$1"
    local installation_type="$2"
    local base_url="${3:-$SOUNDS_BASE_URL}"
    base_url="${base_url%/}"

    if [ "$installation_type" != "complete" ]; then
        return 0
    fi

    if ! command -v curl >/dev/null 2>&1; then
        echo "Error: curl is required to download sound effects." >&2
        return 1
    fi

    echo "Installing macOS sound effects..."
    local sounds_dir="$user_home/.local/share/sounds/macos"
    mkdir -p "$sounds_dir/stereo"

    local sounds=(
        Basso
        Blow
        Bottle
        Frog
        Funk
        Glass
        Hero
        Morse
        Ping
        Pop
        Purr
        Sosumi
        Submarine
        Tink
    )

    local has_ffmpeg=false
    if command -v ffmpeg >/dev/null 2>&1; then
        has_ffmpeg=true
    fi

    local tmp_dir
    tmp_dir="$(mktemp -d)"

    local sound filename output_wav url tmp_file
    for sound in "${sounds[@]}"; do
        filename="${sound}.aiff"
        output_wav="${sound}.wav"
        url="${base_url}/${filename}"
        tmp_file="$tmp_dir/$filename"

        echo "Downloading $filename..."

        if ! curl -fLsS -o "$tmp_file" "$url"; then
            echo "⚠️ Warning: Failed to download sound: $url"
            continue
        fi

        if [ "$has_ffmpeg" = true ]; then
            if ! ffmpeg -nostdin -y -loglevel error -i "$tmp_file" "$sounds_dir/stereo/$output_wav"; then
                echo "⚠️ Warning: Failed to convert $filename to WAV"
                cp "$tmp_file" "$sounds_dir/stereo/"
            fi
        else
            cp "$tmp_file" "$sounds_dir/stereo/"
        fi

        rm -f "$tmp_file"
    done

    rm -rf "$tmp_dir"

    cat > "$sounds_dir/index.theme" <<'END'
[Sound Theme]
Name=macOS
Comment=macOS sound effects theme
Directories=stereo

[stereo]
OutputProfile=stereo
END

    mkdir -p "$user_home/.config/macos-theme-suite"
    cat > "$user_home/.config/macos-theme-suite/sound-mappings.conf" <<'END'
# macOS Sound Mappings
login=Submarine.wav
logout=Blow.wav
startup=Submarine.wav
shutdown=Blow.wav
error=Basso.wav
trash=Glass.wav
alert=Ping.wav
notification=Tink.wav
plugged-in=Bottle.wav
plugged-out=Pop.wav
completion=Purr.wav
dialog-information=Frog.wav
dialog-warning=Sosumi.wav
dialog-error=Basso.wav
END

    configure_system_sounds "$user_home" "${DESKTOP_ENV:-$(detect_desktop_env)}"
}

configure_system_sounds() {
    local user_home="$1"
    local desktop_env="$2"

    case "$desktop_env" in
        *GNOME*|*Ubuntu*)
            _run_gsettings set org.gnome.desktop.sound theme-name "macos"
            _run_gsettings set org.gnome.desktop.sound input-feedback-sounds true
            ;;
        *XFCE*)
            local xfconf_dir="$user_home/.config/xfce4/xfconf/xfce-perchannel-xml"
            local xfconf_file="$xfconf_dir/xfce4-settings-manager.xml"
            mkdir -p "$xfconf_dir"
            if [ -f "$xfconf_file" ]; then
                sed -i 's|<property name="EnableInputFeedbackSounds" type="bool" value="[^"]*"/>|<property name="EnableInputFeedbackSounds" type="bool" value="true"/>|g' "$xfconf_file"
                sed -i 's|<property name="EnableEventSounds" type="bool" value="[^"]*"/>|<property name="EnableEventSounds" type="bool" value="true"/>|g' "$xfconf_file"
                sed -i 's|<property name="SoundThemeName" type="string" value="[^"]*"/>|<property name="SoundThemeName" type="string" value="macos"/>|g' "$xfconf_file"
            else
                cat > "$xfconf_file" <<'END'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-settings-manager" version="1.0">
  <property name="last" type="empty">
    <property name="window-width" type="int" value="700"/>
    <property name="window-height" type="int" value="500"/>
    <property name="EnableInputFeedbackSounds" type="bool" value="true"/>
    <property name="EnableEventSounds" type="bool" value="true"/>
    <property name="SoundThemeName" type="string" value="macos"/>
  </property>
</channel>
END
            fi
            ;;
        *KDE*|*Plasma*)
            _set_kde_sound_theme "$user_home/.config/plasmarc" "macos"
            ;;
        *Cinnamon*)
            _run_gsettings set org.cinnamon.desktop.sound theme-name "macos"
            _run_gsettings set org.cinnamon.desktop.sound input-feedback-sounds true
            ;;
        *MATE*)
            _run_gsettings set org.mate.sound theme-name "macos"
            _run_gsettings set org.mate.sound input-feedback-sounds true
            ;;
    esac
}

toggle_sound_effects() {
    local user_home="$1"
    local desktop_env="$2"
    local enabled="$3"

    local theme_name="freedesktop"
    local feedback_enabled="false"
    if [ "$enabled" = "true" ]; then
        echo "Enabling macOS sound effects..."
        theme_name="macos"
        feedback_enabled="true"
    else
        echo "Disabling macOS sound effects..."
    fi

    case "$desktop_env" in
        *GNOME*|*Ubuntu*)
            _run_gsettings set org.gnome.desktop.sound theme-name "$theme_name"
            _run_gsettings set org.gnome.desktop.sound input-feedback-sounds "$feedback_enabled"
            ;;
        *XFCE*)
            local xfconf_file="$user_home/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-settings-manager.xml"
            if [ -f "$xfconf_file" ]; then
                sed -i "s|<property name=\"EnableInputFeedbackSounds\" type=\"bool\" value=\"[^\"]*\"/>|<property name=\"EnableInputFeedbackSounds\" type=\"bool\" value=\"${feedback_enabled}\"/>|g" "$xfconf_file"
                sed -i "s|<property name=\"EnableEventSounds\" type=\"bool\" value=\"[^\"]*\"/>|<property name=\"EnableEventSounds\" type=\"bool\" value=\"${feedback_enabled}\"/>|g" "$xfconf_file"
                sed -i "s|<property name=\"SoundThemeName\" type=\"string\" value=\"[^\"]*\"/>|<property name=\"SoundThemeName\" type=\"string\" value=\"${theme_name}\"/>|g" "$xfconf_file"
            fi
            ;;
        *KDE*|*Plasma*)
            local kde_config="$user_home/.config/plasmarc"
            if [ "$enabled" = "true" ] || [ -f "$kde_config" ]; then
                _set_kde_sound_theme "$kde_config" "$theme_name"
            fi
            ;;
        *Cinnamon*)
            _run_gsettings set org.cinnamon.desktop.sound theme-name "$theme_name"
            _run_gsettings set org.cinnamon.desktop.sound input-feedback-sounds "$feedback_enabled"
            ;;
        *MATE*)
            _run_gsettings set org.mate.sound theme-name "$theme_name"
            _run_gsettings set org.mate.sound input-feedback-sounds "$feedback_enabled"
            ;;
    esac
}

_sound_effects_usage() {
    cat <<EOF
Usage: $0 [--base-url <url>] {install|enable|disable}

Options:
  --base-url <url>   Base URL for downloading sound files
                     (default: $DEFAULT_SOUNDS_BASE_URL)
  -h, --help         Show this help message

Environment:
  SOUNDS_BASE_URL    Overrides the default base URL when --base-url is not set
EOF
}

_sound_effects_main() {
    local base_url="$SOUNDS_BASE_URL"
    local action=""

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                _sound_effects_usage
                exit 0
                ;;
            --base-url=*)
                base_url="${1#*=}"
                if [ -z "$base_url" ]; then
                    echo "Error: --base-url requires a non-empty value." >&2
                    exit 1
                fi
                shift
                ;;
            --base-url)
                if [ $# -lt 2 ] || [ -z "${2:-}" ]; then
                    echo "Error: --base-url requires a non-empty value." >&2
                    exit 1
                fi
                base_url="$2"
                shift 2
                ;;
            -*)
                echo "Error: Unknown option: $1" >&2
                _sound_effects_usage >&2
                exit 1
                ;;
            *)
                if [ -n "$action" ]; then
                    echo "Error: Unexpected argument: $1" >&2
                    _sound_effects_usage >&2
                    exit 1
                fi
                action="$1"
                shift
                ;;
        esac
    done

    local user_home=""
    if [ -n "${SUDO_USER:-}" ]; then
        user_home="$(getent passwd "$SUDO_USER" | cut -d: -f6 || true)"
    fi
    if [ -z "$user_home" ]; then
        user_home="$HOME"
    fi

    local desktop_env
    desktop_env="$(detect_desktop_env)"

    case "$action" in
        install)
            install_sound_effects "$user_home" "complete" "$base_url"
            ;;
        enable)
            toggle_sound_effects "$user_home" "$desktop_env" true
            ;;
        disable)
            toggle_sound_effects "$user_home" "$desktop_env" false
            ;;
        "")
            _sound_effects_usage >&2
            exit 1
            ;;
        *)
            echo "Error: Unknown command: $action" >&2
            _sound_effects_usage >&2
            exit 1
            ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    _sound_effects_main "$@"
fi
