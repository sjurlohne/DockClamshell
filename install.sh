#!/bin/zsh --no-rcs

set -euo pipefail

SCRIPT_DIR=${0:A:h}
LABEL="dk.envo-it.dock-clamshell"
INSTALL_DIR="$HOME/.local/bin"
BINARY_PATH="$INSTALL_DIR/dock-clamshell"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$LABEL.plist"
LOG_DIR="$HOME/Library/Logs"
STDOUT_LOG="$LOG_DIR/dock-clamshell.log"
STDERR_LOG="$LOG_DIR/dock-clamshell.err.log"

xml_escape() {
    local value=$1
    value=${value//&/&amp;}
    value=${value//</&lt;}
    value=${value//>/&gt;}
    value=${value//\"/&quot;}
    value=${value//\'/&apos;}
    print -r -- "$value"
}

echo "Building dock-clamshell (release)..."
cd "$SCRIPT_DIR"
swift build -c release

BUILT_BIN="$SCRIPT_DIR/.build/release/dock-clamshell"
if [[ ! -x "$BUILT_BIN" ]]; then
    echo "Error: built binary not found at $BUILT_BIN" >&2
    exit 1
fi

mkdir -p "$INSTALL_DIR" "$LAUNCH_AGENTS_DIR" "$LOG_DIR"
cp "$BUILT_BIN" "$BINARY_PATH"
chmod 755 "$BINARY_PATH"

# Validate arguments before installing the LaunchAgent
"$BINARY_PATH" "$@" --status >/dev/null

PROGRAM_ARGS="        <string>$(xml_escape "$BINARY_PATH")</string>"
for arg in "$@"; do
    PROGRAM_ARGS+=$'\n'"        <string>$(xml_escape "$arg")</string>"
done

cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
"http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>

    <key>ProgramArguments</key>
    <array>
$PROGRAM_ARGS
    </array>

    <key>RunAtLoad</key>
    <true/>

    <key>KeepAlive</key>
    <true/>

    <key>ProcessType</key>
    <string>Background</string>

    <key>StandardOutPath</key>
    <string>$(xml_escape "$STDOUT_LOG")</string>

    <key>StandardErrorPath</key>
    <string>$(xml_escape "$STDERR_LOG")</string>
</dict>
</plist>
EOF

DOMAIN_TARGET="gui/$(id -u)"
launchctl bootout "$DOMAIN_TARGET/$LABEL" 2>/dev/null || true
launchctl bootstrap "$DOMAIN_TARGET" "$PLIST_PATH"

echo "Installed binary:      $BINARY_PATH"
echo "Installed LaunchAgent: $PLIST_PATH"
echo "Arguments:             ${*:-<default>}"
echo "Status check:          $BINARY_PATH --status"
