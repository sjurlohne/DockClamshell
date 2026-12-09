import AppKit
import Darwin
import Foundation

public struct DockPreferencesSnapshot: Sendable, Equatable {
    public let autoHide: Bool
    public let autohideDelay: Double?
    public let autohideTimeModifier: Double?

    public init(
        autoHide: Bool,
        autohideDelay: Double?,
        autohideTimeModifier: Double?
    ) {
        self.autoHide = autoHide
        self.autohideDelay = autohideDelay
        self.autohideTimeModifier = autohideTimeModifier
    }
}

public final class DockController: @unchecked Sendable {
    private static let dockDomain = "com.apple.dock"
    private static var dockDomainCF: CFString { dockDomain as CFString }
    private static let dockBundleIdentifier = "com.apple.dock"
    private static let applicationServicesPath =
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"

    private typealias CoreDockGetAutoHideEnabledFn = @convention(c) () -> DarwinBoolean
    private typealias CoreDockSetAutoHideEnabledFn = @convention(c) (DarwinBoolean) -> Void

    private let appServicesHandle: UnsafeMutableRawPointer?
    private let getAutoHideFn: CoreDockGetAutoHideEnabledFn?
    private let setAutoHideFn: CoreDockSetAutoHideEnabledFn?

    public init() {
        let handle = dlopen(Self.applicationServicesPath, RTLD_LAZY)
        self.appServicesHandle = handle

        if let handle {
            if let getSym = dlsym(handle, "CoreDockGetAutoHideEnabled") {
                self.getAutoHideFn = unsafeBitCast(getSym, to: CoreDockGetAutoHideEnabledFn.self)
            } else {
                self.getAutoHideFn = nil
            }

            if let setSym = dlsym(handle, "CoreDockSetAutoHideEnabled") {
                self.setAutoHideFn = unsafeBitCast(setSym, to: CoreDockSetAutoHideEnabledFn.self)
            } else {
                self.setAutoHideFn = nil
            }
        } else {
            self.getAutoHideFn = nil
            self.setAutoHideFn = nil
        }
    }

    deinit {
        if let appServicesHandle {
            dlclose(appServicesHandle)
        }
    }

    public var isCoreDockAvailable: Bool {
        getAutoHideFn != nil && setAutoHideFn != nil
    }

    public func currentSnapshot() -> DockPreferencesSnapshot {
        let autoHide: Bool
        if let getAutoHideFn {
            autoHide = getAutoHideFn().boolValue
        } else {
            autoHide = readBoolPreference(key: "autohide") ?? false
        }

        let delay = readDoublePreference(key: "autohide-delay")
        let timeModifier = readDoublePreference(key: "autohide-time-modifier")

        return DockPreferencesSnapshot(
            autoHide: autoHide,
            autohideDelay: delay,
            autohideTimeModifier: timeModifier
        )
    }

    @discardableResult
    public func setAutoHide(_ enabled: Bool, verbose: Bool) -> Bool {
        let current = currentSnapshot().autoHide
        guard current != enabled else {
            if verbose {
                log("Dock autohide already \(enabled ? "enabled" : "disabled"); skipping")
            }
            return false
        }

        if let setAutoHideFn {
            setAutoHideFn(DarwinBoolean(enabled))
            if verbose {
                log("Set Dock autohide = \(enabled) via CoreDockSetAutoHideEnabled (no restart)")
            }
            return true
        }

        CFPreferencesSetAppValue("autohide" as CFString, enabled as CFBoolean, Self.dockDomainCF)
        CFPreferencesAppSynchronize(Self.dockDomainCF)
        restartDock(verbose: verbose)
        if verbose {
            log("Set Dock autohide = \(enabled) via CFPreferences fallback (restarted Dock)")
        }
        return true
    }

    @discardableResult
    public func applyTimingSettings(
        delay: DockTimingSetting,
        animationDuration: DockTimingSetting,
        verbose: Bool
    ) -> Bool {
        var changed = false

        if applyTimingKey("autohide-delay", setting: delay, verbose: verbose) {
            changed = true
        }
        if applyTimingKey("autohide-time-modifier", setting: animationDuration, verbose: verbose) {
            changed = true
        }

        guard changed else {
            if verbose && (delay != .unchanged || animationDuration != .unchanged) {
                log("Dock timing preferences already match desired values; skipping Dock restart")
            }
            return false
        }

        CFPreferencesAppSynchronize(Self.dockDomainCF)
        restartDock(verbose: verbose)
        return true
    }

    private func applyTimingKey(
        _ key: String,
        setting: DockTimingSetting,
        verbose: Bool
    ) -> Bool {
        let current = readDoublePreference(key: key)
        switch setting {
        case .unchanged:
            return false

        case .value(let target):
            if let current, abs(current - target) < 1e-4 {
                return false
            }
            let number = NSNumber(value: Float(target))
            CFPreferencesSetAppValue(key as CFString, number, Self.dockDomainCF)
            if verbose {
                log("Updated \(key) = \(target)")
            }
            return true

        case .reset:
            guard current != nil else {
                return false
            }
            CFPreferencesSetAppValue(key as CFString, nil, Self.dockDomainCF)
            if verbose {
                log("Reset \(key) to system default")
            }
            return true
        }
    }

    private func readBoolPreference(key: String) -> Bool? {
        guard let value = CFPreferencesCopyAppValue(key as CFString, Self.dockDomainCF) else {
            return nil
        }
        if let boolVal = value as? Bool {
            return boolVal
        }
        if let numVal = value as? NSNumber {
            return numVal.boolValue
        }
        return nil
    }

    private func readDoublePreference(key: String) -> Double? {
        guard let value = CFPreferencesCopyAppValue(key as CFString, Self.dockDomainCF) else {
            return nil
        }
        if let numVal = value as? NSNumber {
            return numVal.doubleValue
        }
        return nil
    }

    private func restartDock(verbose: Bool) {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.dockBundleIdentifier)
        for app in running {
            _ = app.terminate()
        }
        if verbose {
            log("Restarted Dock so updated timing preferences take effect")
        }
    }

    private func log(_ message: String) {
        print("[dock-clamshell] \(message)")
    }
}
