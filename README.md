# DockClamshell

`dock-clamshell` is an event-driven macOS Swift CLI and LaunchAgent that automatically toggles Dock autohide based on your MacBook's clamshell or external display state, with optional flags to configure Dock autohide delay and animation timing.

## What It Does

By default (`clamshell` mode):

| MacBook State | Dock Autohide |
|---|---|
| Lid open | Enabled (hidden) |
| Lid closed in clamshell mode (external display active) | Disabled (always visible) |
| Lid closed without external display (`AppleClamshellCausesSleep = Yes`) | Unchanged (avoids toggling during sleep) |

In `external-display` mode, Dock autohide is disabled whenever at least one external display is active (even with the lid open) and enabled when only the built-in display is active. Use `--invert` to reverse either policy.

### Implementation Details

- **Event-driven:** Listens for `IOPMrootDomain` IOKit interest notifications, `CGDisplayRegisterReconfigurationCallback`, and `NSWorkspace` wake notifications (`didWakeNotification` and `screensDidWakeNotification`), debounced on the main queue.
- **Live Dock updates:** Uses `CoreDockSetAutoHideEnabled` (`ApplicationServices`/`HIServices`) to toggle autohide without restarting the Dock process.
- **Startup timing configuration:** `--no-delay`, `--no-animation`, `--autohide-delay`, `--animation-duration`, and `--reset-timing` update `com.apple.dock` (`autohide-delay` / `autohide-time-modifier`) at startup and restart the Dock once only if those values changed.

## Requirements

- macOS 14 or later
- Xcode or Swift Command Line Tools (to build from source)

## Install

Install the LaunchAgent with default Dock timing:

```zsh
./install.sh
```

Install with zero autohide hover delay and zero slide animation:

```zsh
./install.sh --no-delay --no-animation
```

Install in `external-display` mode (shows the Dock whenever an external display is connected):

```zsh
./install.sh --mode external-display --no-delay --no-animation
```

`install.sh` builds a release binary, installs it to `~/.local/bin/dock-clamshell`, writes `~/Library/LaunchAgents/com.sjl.dock-clamshell.plist` (`RunAtLoad`, `KeepAlive`, `ProcessType: Background`), and bootstraps the agent in your current `gui/$(id -u)` session.

## CLI Options

```text
--mode <clamshell|external-display>
    Trigger mode (default: clamshell)
      clamshell:        Hide Dock when lid is open; show in clamshell mode
      external-display: Hide Dock on built-in only; show when external display is active
--invert
    Invert the autohide decision (show when open, hide when closed)
--debounce-ms <ms>
    Debounce delay for hardware/display events in ms (default: 250)
--no-delay
    Set com.apple.dock autohide-delay to 0
--no-animation
    Set com.apple.dock autohide-time-modifier to 0
--autohide-delay <sec>
    Set com.apple.dock autohide-delay to <sec> (>= 0)
--animation-duration <sec>
    Set com.apple.dock autohide-time-modifier to <sec> (>= 0)
--reset-timing
    Remove custom autohide-delay and autohide-time-modifier keys
--once
    Apply timing/autohide once for current state and exit
--status
    Print current display, clamshell, and Dock state without changes
-v, --verbose
    Log state evaluations and Dock updates
-h, --help
    Show help
```

## Status & Logs

Inspect the current clamshell/display state, Dock preferences, and evaluated policy without making changes:

```zsh
~/.local/bin/dock-clamshell --status
```

When running via LaunchAgent, logs are written to:
- `~/Library/Logs/dock-clamshell.log`
- `~/Library/Logs/dock-clamshell.err.log`

## Uninstall

Stop and remove the LaunchAgent and installed binary:

```zsh
./uninstall.sh
```

To also delete custom `autohide-delay` and `autohide-time-modifier` preferences and restore macOS defaults:

```zsh
./uninstall.sh --reset-timing
```
