# DockClamshell

An event-driven macOS Swift CLI and LaunchAgent (`dock-clamshell`) that automatically hides the Dock when your MacBook lid is open and keeps it visible in clamshell mode—with **zero polling**, **instant reaction**, and **no `killall Dock`** on lid transitions.

It also includes options to remove the Dock autohide hover delay and slide animation (`autohide-delay` and `autohide-time-modifier`), replacing separate `defaults write` + `killall Dock` scripts.

## Why this instead of a polling shell script?

- **Event-driven (`0%` idle CPU):** Listens directly to `IOPMrootDomain` IOKit interest notifications, `CGDisplayRegisterReconfigurationCallback`, and `NSWorkspace` wake notifications instead of spawning `bash`/`ioreg`/`grep` every 10 seconds.
- **No Dock restarts on lid transitions:** Uses `CoreDockSetAutoHideEnabled` (`ApplicationServices`/`HIServices`) so the Dock animates/toggles live without interrupting Spaces, Mission Control, Stage Manager, or Cmd-Tab.
- **Safe lid-close sleep handling:** When you close the lid *without* an external display (`AppleClamshellCausesSleep = Yes` and `externalDisplayCount == 0`), it skips toggling mid-sleep so the Dock doesn't flash on wake.
- **Idempotent timing configuration:** `--no-delay` / `--no-animation` only write `com.apple.dock` preferences and restart the Dock once at startup if the values actually differ from your current preferences.

## Quick Install

Install the LaunchAgent with instant Dock show/hide (no delay, no animation):

```zsh
./install.sh --no-delay --no-animation
```

Or install with default Dock timing:

```zsh
./install.sh
```

Or trigger on **any external display** (even if the MacBook lid stays open):

```zsh
./install.sh --mode external-display --no-delay --no-animation
```

`install.sh` builds a release binary, copies it to `~/.local/bin/dock-clamshell`, writes `~/Library/LaunchAgents/com.sjl.dock-clamshell.plist` with `KeepAlive` + `Background` process type, and bootstraps it in your user GUI session.

## CLI Options

```text
--mode <clamshell|external-display>
    clamshell (default): Hide Dock when lid is open; show when lid is closed in clamshell mode.
    external-display:    Hide Dock on built-in display only; show whenever an external display is connected.
--invert
    Invert the autohide decision (show when open, hide when closed).
--no-delay
    Set com.apple.dock autohide-delay to 0.
--no-animation
    Set com.apple.dock autohide-time-modifier to 0.
--autohide-delay <sec>
    Set custom com.apple.dock autohide-delay (>= 0).
--animation-duration <sec>
    Set custom com.apple.dock autohide-time-modifier (>= 0).
--reset-timing
    Remove custom autohide-delay and autohide-time-modifier keys.
--debounce-ms <ms>
    Debounce delay for hardware/display events in ms (default: 250).
--once
    Apply settings once for the current state and exit.
--status
    Print current clamshell/display state, Dock preferences, and evaluated policy without making changes.
-v, --verbose
    Log state evaluations and Dock updates.
-h, --help
    Show help.
```

## Check Status

```zsh
~/.local/bin/dock-clamshell --status
```

Logs (if running via LaunchAgent) are written to:
- `~/Library/Logs/dock-clamshell.log`
- `~/Library/Logs/dock-clamshell.err.log`

## Uninstall

```zsh
./uninstall.sh
```

To also restore macOS default Dock autohide delay and animation timing:

```zsh
./uninstall.sh --reset-timing
```
