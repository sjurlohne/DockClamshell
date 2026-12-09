import Darwin
import Foundation
import SystemConfiguration

public enum AgentScope: String, Sendable, Equatable {
    case system
    case user
}

public struct InstalledAgentInfo: Sendable, Equatable {
    public let scope: AgentScope
    public let plistPath: String
    public let binaryPath: String
    public let arguments: [String]

    public init(
        scope: AgentScope,
        plistPath: String,
        binaryPath: String,
        arguments: [String]
    ) {
        self.scope = scope
        self.plistPath = plistPath
        self.binaryPath = binaryPath
        self.arguments = arguments
    }
}

public enum AgentConfigError: Error, LocalizedError, Equatable {
    case notInstalled
    case requiresRoot(plistPath: String)
    case invalidPlist(plistPath: String)
    case launchctlFailed(status: Int32, stderr: String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled:
            return "No installed DockClamshell LaunchAgent found at \(AgentConfigurator.systemPlistPath) or ~/Library/LaunchAgents/\(AgentConfigurator.label).plist."
        case .requiresRoot(let plistPath):
            return "Modifying system LaunchAgent (\(plistPath)) requires root privileges. Re-run with sudo."
        case .invalidPlist(let plistPath):
            return "LaunchAgent plist at \(plistPath) is missing a valid ProgramArguments array."
        case .launchctlFailed(let status, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "launchctl failed with exit status \(status)."
            }
            return "launchctl failed (\(status)): \(trimmed)"
        case .writeFailed(let message):
            return "Failed to write LaunchAgent configuration: \(message)"
        }
    }
}

public enum AgentConfigurator {
    public static let label = "dk.envo-it.dock-clamshell"
    public static let systemPlistPath = "/Library/LaunchAgents/dk.envo-it.dock-clamshell.plist"
    public static let systemSupportDir = "/Library/Application Support/DockClamshell"
    public static let systemOptionsDir = "/Library/Application Support/DockClamshell/options"

    private struct ConsoleUser: Sendable {
        let name: String
        let uid: uid_t
        let homeDirectory: String?
    }

    public static func detectInstalledAgent() -> InstalledAgentInfo? {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: systemPlistPath),
           let info = readAgentInfo(at: systemPlistPath, scope: .system) {
            return info
        }

        let userPlist = resolvedUserPlistPath()
        if fileManager.fileExists(atPath: userPlist),
           let info = readAgentInfo(at: userPlist, scope: .user) {
            return info
        }

        return nil
    }

    @discardableResult
    public static func apply(options: CLIOptions) throws -> InstalledAgentInfo {
        guard let existing = detectInstalledAgent() else {
            throw AgentConfigError.notInstalled
        }

        if existing.scope == .system && geteuid() != 0 {
            throw AgentConfigError.requiresRoot(plistPath: existing.plistPath)
        }

        let targetOptions = mergeOptions(existingArguments: existing.arguments, requested: options)
        let newArgs = targetOptions.toAgentArguments()
        let newProgramArgs = [existing.binaryPath] + newArgs

        var plistDict = try readPlistDictionary(at: existing.plistPath)
        plistDict["ProgramArguments"] = newProgramArgs

        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: plistDict,
                format: .xml,
                options: 0
            )
            try data.write(to: URL(fileURLWithPath: existing.plistPath), options: .atomic)
        } catch {
            throw AgentConfigError.writeFailed(error.localizedDescription)
        }

        if existing.scope == .system {
            chmod(existing.plistPath, 0o644)
            chown(existing.plistPath, 0, 0)
            try syncSystemOptionMarkers(for: targetOptions)
        }

        let targetConsoleUser = resolveTargetConsoleUser()

        if options.autohideDelay == .reset || options.animationDuration == .reset {
            runResetTimingOnce(binaryPath: existing.binaryPath, consoleUser: targetConsoleUser)
        }

        if let guiUID = resolveTargetGUIUID(consoleUser: targetConsoleUser) {
            try reloadLaunchAgent(plistPath: existing.plistPath, guiUID: guiUID)
        }

        return InstalledAgentInfo(
            scope: existing.scope,
            plistPath: existing.plistPath,
            binaryPath: existing.binaryPath,
            arguments: newArgs
        )
    }

    private static func mergeOptions(existingArguments: [String], requested: CLIOptions) -> CLIOptions {
        if let targetMode = requested.setMode {
            var merged = (try? CLIOptions.parse(existingArguments)) ?? CLIOptions()
            merged.mode = targetMode
            if requested.autohideDelay != .unchanged {
                merged.autohideDelay = requested.autohideDelay
            }
            if requested.animationDuration != .unchanged {
                merged.animationDuration = requested.animationDuration
            }
            if requested.invert {
                merged.invert = true
            }
            if requested.debounceMs != 250 {
                merged.debounceMs = requested.debounceMs
            }
            if requested.verbose {
                merged.verbose = true
            }
            return merged
        }
        return requested
    }

    private static func syncSystemOptionMarkers(for options: CLIOptions) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: systemSupportDir) else {
            return
        }

        do {
            try fileManager.createDirectory(atPath: systemOptionsDir, withIntermediateDirectories: true)
            chmod(systemOptionsDir, 0o755)
            chown(systemOptionsDir, 0, 0)

            let markers: [(name: String, enabled: Bool)] = [
                ("no-delay", options.autohideDelay == .value(0)),
                ("no-animation", options.animationDuration == .value(0)),
                ("external-display", options.mode == .externalDisplay),
            ]

            for marker in markers {
                let markerPath = (systemOptionsDir as NSString).appendingPathComponent(marker.name)
                if marker.enabled {
                    if !fileManager.fileExists(atPath: markerPath) {
                        fileManager.createFile(atPath: markerPath, contents: Data())
                    }
                    chmod(markerPath, 0o644)
                    chown(markerPath, 0, 0)
                } else if fileManager.fileExists(atPath: markerPath) {
                    try fileManager.removeItem(atPath: markerPath)
                }
            }
        } catch {
            throw AgentConfigError.writeFailed(error.localizedDescription)
        }
    }

    private static func readAgentInfo(at plistPath: String, scope: AgentScope) -> InstalledAgentInfo? {
        guard let dict = try? readPlistDictionary(at: plistPath),
              let programArgs = dict["ProgramArguments"] as? [String],
              let binaryPath = programArgs.first else {
            return nil
        }

        return InstalledAgentInfo(
            scope: scope,
            plistPath: plistPath,
            binaryPath: binaryPath,
            arguments: Array(programArgs.dropFirst())
        )
    }

    private static func readPlistDictionary(at plistPath: String) throws -> [String: Any] {
        let url = URL(fileURLWithPath: plistPath)
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let dict = plist as? [String: Any],
              let programArgs = dict["ProgramArguments"] as? [String],
              !programArgs.isEmpty else {
            throw AgentConfigError.invalidPlist(plistPath: plistPath)
        }
        return dict
    }

    private static func resolvedUserPlistPath() -> String {
        if geteuid() == 0, let home = resolveTargetConsoleUser()?.homeDirectory {
            return (home as NSString).appendingPathComponent("Library/LaunchAgents/\(label).plist")
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist").path
    }

    private static func resolveTargetConsoleUser() -> ConsoleUser? {
        var uid: uid_t = 0
        guard let cfName = SCDynamicStoreCopyConsoleUser(nil, &uid, nil) else {
            return nil
        }
        let name = cfName as String
        guard !name.isEmpty, name != "loginwindow", name != "root", uid >= 501 else {
            return nil
        }
        let home = homeDirectory(forUID: uid)
        return ConsoleUser(name: name, uid: uid, homeDirectory: home)
    }

    private static func resolveTargetGUIUID(consoleUser: ConsoleUser?) -> uid_t? {
        if geteuid() == 0 {
            return consoleUser?.uid
        }
        return getuid()
    }

    private static func homeDirectory(forUID uid: uid_t) -> String? {
        guard let pw = getpwuid(uid), let dir = pw.pointee.pw_dir else {
            return nil
        }
        return String(cString: dir)
    }

    private static func runResetTimingOnce(binaryPath: String, consoleUser: ConsoleUser?) {
        if geteuid() == 0 {
            guard let consoleUser else { return }
            _ = runProcess(
                executable: "/usr/bin/sudo",
                arguments: ["-u", consoleUser.name, binaryPath, "--reset-timing", "--once"]
            )
        } else {
            _ = runProcess(
                executable: binaryPath,
                arguments: ["--reset-timing", "--once"]
            )
        }
    }

    private static func reloadLaunchAgent(plistPath: String, guiUID: uid_t) throws {
        let domain = "gui/\(guiUID)"
        _ = runProcess(executable: "/bin/launchctl", arguments: ["bootout", domain, plistPath])

        let bootstrapResult = runProcess(executable: "/bin/launchctl", arguments: ["bootstrap", domain, plistPath])
        if bootstrapResult.status != 0 {
            throw AgentConfigError.launchctlFailed(status: bootstrapResult.status, stderr: bootstrapResult.stderr)
        }
    }

    private static func runProcess(executable: String, arguments: [String]) -> (status: Int32, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        process.standardOutput = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8) ?? ""
            return (process.terminationStatus, errText)
        } catch {
            return (-1, error.localizedDescription)
        }
    }
}
