#!/bin/zsh --no-rcs

set -euo pipefail

LABEL="com.sjl.dock-clamshell"
BINARY_PATH="$HOME/.local/bin/dock-clamshell"
PLIST_PATH="$HOME/Library/LaunchAgents/$LABEL.plist"
RESET_TIMING=0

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

DOMAIN_TARGET="gui/$(id -u)"
launchctl bootout "$DOMAIN_TARGET/$LABEL" 2>/dev/null || true

if [[ -f "$PLIST_PATH" ]]; then
    rm -f "$PLIST_PATH"
    echo "Removed $PLIST_PATH"
fi

if [[ -f "$BINARY_PATH" ]]; then
    rm -f "$BINARY_PATH"
    echo "Removed $BINARY_PATH"
fi

if (( RESET_TIMING == 1 )); then
    RESTART_DOCK=0
    if defaults read com.apple.dock autohide-delay >/dev/null 2>&1; then
        defaults delete com.apple.dock autohide-delay
        RESTART_DOCK=1
    fi
    if defaults read com.apple.dock autohide-time-modifier >/dev/null 2>&1; then
        defaults delete com.apple.dock autohide-time-modifier
        RESTART_DOCK=1
    fi
    if (( RESTART_DOCK == 1 )); then
        killall Dock 2>/dev/null || true
        echo "Reset Dock timing preferences to system defaults."
    fi
fi

echo "Uninstalled $LABEL."
