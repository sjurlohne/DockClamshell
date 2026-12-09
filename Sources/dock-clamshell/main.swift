import DockClamshellCore
import Foundation

private func printStatus(options: CLIOptions) {
    let state = DisplayStateReader.current()
    let controller = DockController()
    let snapshot = controller.currentSnapshot()
    let desired = DisplayStateReader.desiredAutoHide(
        for: state,
        mode: options.mode,
        invert: options.invert
    )

    let clamshellString: String = switch state.clamshellClosed {
    case .some(true): "closed"
    case .some(false): "open"
    case .none: "unknown (unavailable or desktop Mac)"
    }

    let sleepString: String = switch state.clamshellCausesSleep {
    case .some(true): "yes"
    case .some(false): "no"
    case .none: "unknown"
    }

    let delayString = snapshot.autohideDelay.map { String(format: "%.3g", $0) } ?? "default"
    let animString = snapshot.autohideTimeModifier.map { String(format: "%.3g", $0) } ?? "default"
    let desiredString = desired.map { $0 ? "enabled (hide)" : "disabled (show)" } ?? "unchanged"
    let installedAgent = AgentConfigurator.detectInstalledAgent()

    let agentSummary: String
    if let installedAgent {
        let argsString = installedAgent.arguments.isEmpty
            ? "<default>"
            : installedAgent.arguments.joined(separator: " ")
        agentSummary = """
          scope:                  \(installedAgent.scope.rawValue)
          plist:                  \(installedAgent.plistPath)
          configured arguments:   \(argsString)
        """
    } else {
        agentSummary = "  status:                 not installed"
    }

    print("""
    Display & Clamshell State:
      Lid / Clamshell:        \(clamshellString)
      Clamshell causes sleep: \(sleepString)
      Built-in display:       \(state.builtInDisplayActive ? "active" : "inactive")
      External displays:      \(state.externalDisplayCount) (total active: \(state.totalActiveDisplays))

    Dock Preferences:
      autohide:               \(snapshot.autoHide ? "enabled (hide)" : "disabled (show)")
      autohide-delay:         \(delayString)
      autohide-time-modifier: \(animString)
      CoreDock SPI available: \(controller.isCoreDockAvailable ? "yes" : "no (defaults fallback)")

    Policy Evaluation:
      mode:                   \(options.mode.rawValue)
      invert:                 \(options.invert ? "yes" : "no")
      desired autohide:       \(desiredString)

    Installed LaunchAgent:
    \(agentSummary)
    """)
}

let args = Array(CommandLine.arguments.dropFirst())
let options: CLIOptions
do {
    options = try CLIOptions.parse(args)
} catch {
    fputs("Error: \(error.localizedDescription)\nRun 'dock-clamshell --help' for usage.\n", stderr)
    exit(2)
}

if options.showHelp {
    print(CLIOptions.helpText)
    exit(0)
}

if options.showVersion {
    print("dock-clamshell \(CLIOptions.appVersion)")
    exit(0)
}

if options.status {
    printStatus(options: options)
    exit(0)
}

if options.setMode != nil || options.configureAgent {
    do {
        let updated = try AgentConfigurator.apply(options: options)
        let argsText = updated.arguments.isEmpty ? "<default>" : updated.arguments.joined(separator: " ")
        print("Updated LaunchAgent (\(updated.scope.rawValue)): \(updated.plistPath)")
        print("Active arguments: \(argsText)")
        print("LaunchAgent reloaded.")
        exit(0)
    } catch {
        fputs("Error: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}

let daemon = DockMonitorDaemon(options: options)
if options.once {
    daemon.runOnce()
    exit(0)
}

daemon.runDaemon()
