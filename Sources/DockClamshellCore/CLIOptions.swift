import Foundation

public enum TriggerMode: String, Sendable, Equatable {
    case clamshell
    case externalDisplay = "external-display"
}

public enum DockTimingSetting: Sendable, Equatable {
    case unchanged
    case value(Double)
    case reset
}

public enum CLIParseError: Error, LocalizedError, Equatable {
    case unknownFlag(String)
    case missingValue(String)
    case invalidMode(String)
    case invalidNumber(flag: String, value: String)
    case conflictingTimingFlags

    public var errorDescription: String? {
        switch self {
        case .unknownFlag(let flag):
            return "Unknown option: \(flag)"
        case .missingValue(let flag):
            return "Option \(flag) requires a value"
        case .invalidMode(let value):
            return "Invalid --mode value '\(value)' (expected 'clamshell' or 'external-display')"
        case .invalidNumber(let flag, let value):
            return "Invalid numeric value '\(value)' for \(flag)"
        case .conflictingTimingFlags:
            return "--reset-timing cannot be combined with --no-delay, --autohide-delay, --no-animation, or --animation-duration"
        }
    }
}

public struct CLIOptions: Sendable, Equatable {
    public var mode: TriggerMode = .clamshell
    public var invert: Bool = false
    public var autohideDelay: DockTimingSetting = .unchanged
    public var animationDuration: DockTimingSetting = .unchanged
    public var once: Bool = false
    public var status: Bool = false
    public var verbose: Bool = false
    public var showHelp: Bool = false
    public var debounceMs: Int = 250

    public init(
        mode: TriggerMode = .clamshell,
        invert: Bool = false,
        autohideDelay: DockTimingSetting = .unchanged,
        animationDuration: DockTimingSetting = .unchanged,
        once: Bool = false,
        status: Bool = false,
        verbose: Bool = false,
        showHelp: Bool = false,
        debounceMs: Int = 250
    ) {
        self.mode = mode
        self.invert = invert
        self.autohideDelay = autohideDelay
        self.animationDuration = animationDuration
        self.once = once
        self.status = status
        self.verbose = verbose
        self.showHelp = showHelp
        self.debounceMs = debounceMs
    }

    public static func parse(_ args: [String]) throws -> CLIOptions {
        var options = CLIOptions()
        var resetTimingRequested = false
        var customTimingRequested = false
        var index = 0

        func nextValue(for flag: String) throws -> String {
            let nextIndex = index + 1
            guard nextIndex < args.count else {
                throw CLIParseError.missingValue(flag)
            }
            index = nextIndex
            return args[nextIndex]
        }

        while index < args.count {
            let arg = args[index]
            switch arg {
            case "--mode":
                let raw = try nextValue(for: arg)
                guard let parsed = TriggerMode(rawValue: raw) else {
                    throw CLIParseError.invalidMode(raw)
                }
                options.mode = parsed

            case "--invert":
                options.invert = true

            case "--no-delay":
                customTimingRequested = true
                options.autohideDelay = .value(0)

            case "--no-animation":
                customTimingRequested = true
                options.animationDuration = .value(0)

            case "--autohide-delay":
                let raw = try nextValue(for: arg)
                guard let value = Double(raw), value.isFinite, value >= 0 else {
                    throw CLIParseError.invalidNumber(flag: arg, value: raw)
                }
                customTimingRequested = true
                options.autohideDelay = .value(value)

            case "--animation-duration":
                let raw = try nextValue(for: arg)
                guard let value = Double(raw), value.isFinite, value >= 0 else {
                    throw CLIParseError.invalidNumber(flag: arg, value: raw)
                }
                customTimingRequested = true
                options.animationDuration = .value(value)

            case "--reset-timing":
                resetTimingRequested = true
                options.autohideDelay = .reset
                options.animationDuration = .reset

            case "--debounce-ms":
                let raw = try nextValue(for: arg)
                guard let value = Int(raw), value >= 0 else {
                    throw CLIParseError.invalidNumber(flag: arg, value: raw)
                }
                options.debounceMs = value

            case "--once":
                options.once = true

            case "--status":
                options.status = true

            case "-v", "--verbose":
                options.verbose = true

            case "-h", "--help":
                options.showHelp = true

            default:
                throw CLIParseError.unknownFlag(arg)
            }

            index += 1
        }

        if resetTimingRequested && customTimingRequested {
            throw CLIParseError.conflictingTimingFlags
        }

        return options
    }

    public static let helpText = """
    dock-clamshell - Event-driven macOS Dock autohide manager

    USAGE:
      dock-clamshell [OPTIONS]

    TRIGGER OPTIONS:
      --mode <clamshell|external-display>
                              Trigger mode (default: clamshell)
                                clamshell:        Hide Dock when lid is open; show in clamshell mode
                                external-display: Hide Dock on built-in only; show when external display is active
      --invert                Invert the autohide decision (show when open, hide when closed)
      --debounce-ms <ms>      Debounce delay for hardware/display events in ms (default: 250)

    DOCK TIMING OPTIONS (applied once at startup only if changed):
      --no-delay              Set com.apple.dock autohide-delay to 0
      --no-animation          Set com.apple.dock autohide-time-modifier to 0
      --autohide-delay <sec>  Set com.apple.dock autohide-delay to <sec> (>= 0)
      --animation-duration <sec>
                              Set com.apple.dock autohide-time-modifier to <sec> (>= 0)
      --reset-timing          Remove custom autohide-delay and autohide-time-modifier keys

    EXECUTION MODES:
      --once                  Apply timing/autohide once for current state and exit
      --status                Print current display, clamshell, and Dock state without changes
      -v, --verbose           Log state evaluations and Dock updates
      -h, --help              Show this help message
    """
}
