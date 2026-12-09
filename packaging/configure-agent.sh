#!/bin/zsh --no-rcs

set -euo pipefail

LABEL="dk.envo-it.dock-clamshell"
BINARY_PATH="/usr/local/bin/dock-clamshell"
SUPPORT_DIR="/Library/Application Support/DockClamshell"
OPTIONS_DIR="$SUPPORT_DIR/options"
PLIST_PATH="/Library/LaunchAgents/$LABEL.plist"

xml_escape() {
    local value=$1
    value=${value//&/&amp;}
    value=${value//</&lt;}
    value=${value//>/&gt;}
    value=${value//\"/&quot;}
    value=${value//\'/&apos;}
    print -r -- "$value"
}

if [[ -e "$BINARY_PATH" ]]; then
    /bin/chmod 755 "$BINARY_PATH"
    /usr/sbin/chown root:wheel "$BINARY_PATH"
fi

if [[ -d "$SUPPORT_DIR" ]]; then
    /usr/sbin/chown -R root:wheel "$SUPPORT_DIR"
fi

if [[ -f "$SUPPORT_DIR/configure-agent.sh" ]]; then
    /bin/chmod 755 "$SUPPORT_DIR/configure-agent.sh"
fi

if [[ -f "$SUPPORT_DIR/uninstall.sh" ]]; then
    /bin/chmod 755 "$SUPPORT_DIR/uninstall.sh"
fi

typeset -a AGENT_ARGS
AGENT_ARGS=("$BINARY_PATH")

if [[ -f "$OPTIONS_DIR/no-delay" ]]; then
    AGENT_ARGS+=("--no-delay")
fi

if [[ -f "$OPTIONS_DIR/no-animation" ]]; then
    AGENT_ARGS+=("--no-animation")
fi

if [[ -f "$OPTIONS_DIR/external-display" ]]; then
    AGENT_ARGS+=("--mode" "external-display")
fi

PROGRAM_ARGS=""
for arg in "${AGENT_ARGS[@]}"; do
    if [[ -n "$PROGRAM_ARGS" ]]; then
        PROGRAM_ARGS+=$'\n'
    fi
    PROGRAM_ARGS+="        <string>$(xml_escape "$arg")</string>"
done

/bin/mkdir -p "/Library/LaunchAgents"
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
</dict>
</plist>
EOF

/bin/chmod 644 "$PLIST_PATH"
/usr/sbin/chown root:wheel "$PLIST_PATH"

CONSOLE_USER=$(/usr/sbin/scutil <<< "show State:/Users/ConsoleUser" | /usr/bin/awk '/Name :/ && !/loginwindow/ { print $3 }')
if [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" ]]; then
    CONSOLE_UID=$(/usr/bin/id -u "$CONSOLE_USER" 2>/dev/null || echo 0)
    if [[ "$CONSOLE_UID" -ge 501 ]]; then
        /bin/launchctl bootout "gui/$CONSOLE_UID" "$PLIST_PATH" 2>/dev/null || true
        /bin/launchctl bootstrap "gui/$CONSOLE_UID" "$PLIST_PATH" 2>/dev/null || true
    fi
fi

exit 0
