#!/bin/zsh --no-rcs

set -euo pipefail

LABEL="dk.envo-it.dock-clamshell"
RESET_TIMING=0

# Per-user installation paths (install.sh)
USER_BINARY_PATH="$HOME/.local/bin/dock-clamshell"
USER_PLIST_PATH="$HOME/Library/LaunchAgents/$LABEL.plist"

# System-wide installation paths (.pkg)
SYSTEM_BINARY_PATH="/usr/local/bin/dock-clamshell"
SYSTEM_PLIST_PATH="/Library/LaunchAgents/$LABEL.plist"
SYSTEM_SUPPORT_DIR="/Library/Application Support/DockClamshell"
PKG_IDS=(
    "dk.envo-it.dock-clamshell.core"
    "dk.envo-it.dock-clamshell.option.no-delay"
    "dk.envo-it.dock-clamshell.option.no-animation"
    "dk.envo-it.dock-clamshell.option.external-display"
    "dk.envo-it.dock-clamshell.activate"
)

for arg in "$@"; do
    case "$arg" in
        --reset-timing)
            RESET_TIMING=1
            ;;
        -h|--help)
            echo "Usage: ./uninstall.sh [--reset-timing]"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

get_console_user() {
    /usr/sbin/scutil <<< "show State:/Users/ConsoleUser" | /usr/bin/awk '/Name :/ && !/loginwindow/ { print $3 }'
}

# Check if a system-wide .pkg installation is present
SYSTEM_INSTALLED=0
if [[ -f "$SYSTEM_PLIST_PATH" || -e "$SYSTEM_BINARY_PATH" || -d "$SYSTEM_SUPPORT_DIR" ]]; then
    SYSTEM_INSTALLED=1
fi

CONSOLE_USER=$(get_console_user)
CONSOLE_UID=""
if [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" ]]; then
    CONSOLE_UID=$(/usr/bin/id -u "$CONSOLE_USER" 2>/dev/null || true)
fi

if (( SYSTEM_INSTALLED == 1 )); then
    if (( EUID != 0 )); then
        echo "System-wide installation detected. Run with sudo:" >&2
        echo "  sudo $0 $*" >&2
        exit 1
    fi

    if [[ -n "$CONSOLE_UID" && "$CONSOLE_UID" -ge 501 ]]; then
        if [[ -f "$SYSTEM_PLIST_PATH" ]]; then
            /bin/launchctl bootout "gui/$CONSOLE_UID" "$SYSTEM_PLIST_PATH" 2>/dev/null || true
        else
            /bin/launchctl bootout "gui/$CONSOLE_UID/$LABEL" 2>/dev/null || true
        fi
    fi

    if [[ -f "$SYSTEM_PLIST_PATH" ]]; then
        /bin/rm -f "$SYSTEM_PLIST_PATH"
        echo "Removed $SYSTEM_PLIST_PATH"
    fi

    if [[ -e "$SYSTEM_BINARY_PATH" ]]; then
        /bin/rm -f "$SYSTEM_BINARY_PATH"
        echo "Removed $SYSTEM_BINARY_PATH"
    fi

    if [[ -d "$SYSTEM_SUPPORT_DIR" ]]; then
        /bin/rm -rf "$SYSTEM_SUPPORT_DIR"
        echo "Removed $SYSTEM_SUPPORT_DIR"
    fi

    for pkg_id in "${PKG_IDS[@]}"; do
        if /usr/sbin/pkgutil --pkg-info "$pkg_id" >/dev/null 2>&1; then
            /usr/sbin/pkgutil --forget "$pkg_id" >/dev/null 2>&1 || true
        fi
    done
fi

# Also clean up per-user installation if present
if (( EUID == 0 )) && [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" ]]; then
    CONSOLE_HOME=$(/usr/bin/dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory 2>/dev/null | /usr/bin/awk '{ print $2 }')
    if [[ -n "$CONSOLE_HOME" ]]; then
        TARGET_USER_PLIST="$CONSOLE_HOME/Library/LaunchAgents/$LABEL.plist"
        TARGET_USER_BIN="$CONSOLE_HOME/.local/bin/dock-clamshell"
        if [[ -n "$CONSOLE_UID" && "$CONSOLE_UID" -ge 501 && -f "$TARGET_USER_PLIST" ]]; then
            /bin/launchctl bootout "gui/$CONSOLE_UID" "$TARGET_USER_PLIST" 2>/dev/null || true
        fi
        if [[ -f "$TARGET_USER_PLIST" ]]; then
            /bin/rm -f "$TARGET_USER_PLIST"
            echo "Removed $TARGET_USER_PLIST"
        fi
        if [[ -e "$TARGET_USER_BIN" ]]; then
            /bin/rm -f "$TARGET_USER_BIN"
            echo "Removed $TARGET_USER_BIN"
        fi
    fi
else
    /bin/launchctl bootout "gui/$(/usr/bin/id -u)/$LABEL" 2>/dev/null || true
    if [[ -f "$USER_PLIST_PATH" ]]; then
        /bin/rm -f "$USER_PLIST_PATH"
        echo "Removed $USER_PLIST_PATH"
    fi
    if [[ -e "$USER_BINARY_PATH" ]]; then
        /bin/rm -f "$USER_BINARY_PATH"
        echo "Removed $USER_BINARY_PATH"
    fi
fi

if (( RESET_TIMING == 1 )); then
    run_for_target_user() {
        if (( EUID == 0 )) && [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" ]]; then
            /usr/bin/sudo -u "$CONSOLE_USER" "$@"
        else
            "$@"
        fi
    }

    RESTART_DOCK=0
    if run_for_target_user /usr/bin/defaults read com.apple.dock autohide-delay >/dev/null 2>&1; then
        run_for_target_user /usr/bin/defaults delete com.apple.dock autohide-delay
        RESTART_DOCK=1
    fi
    if run_for_target_user /usr/bin/defaults read com.apple.dock autohide-time-modifier >/dev/null 2>&1; then
        run_for_target_user /usr/bin/defaults delete com.apple.dock autohide-time-modifier
        RESTART_DOCK=1
    fi
    if (( RESTART_DOCK == 1 )); then
        run_for_target_user /usr/bin/killall Dock 2>/dev/null || true
        echo "Reset Dock timing preferences to system defaults."
    fi
fi

echo "Uninstalled $LABEL."
