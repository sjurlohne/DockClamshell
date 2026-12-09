import AppKit
import CoreGraphics
import Foundation
import IOKit

private func displayReconfigurationCallback(
    _ display: CGDirectDisplayID,
    _ flags: CGDisplayChangeSummaryFlags,
    _ userInfo: UnsafeMutableRawPointer?
) {
    guard !flags.contains(.beginConfigurationFlag), let userInfo else {
        return
    }
    let daemon = Unmanaged<DockMonitorDaemon>.fromOpaque(userInfo).takeUnretainedValue()
    DispatchQueue.main.async {
        daemon.scheduleEvaluation(reason: "display-reconfiguration")
    }
}

private func rootDomainInterestCallback(
    _ refcon: UnsafeMutableRawPointer?,
    _ service: io_service_t,
    _ messageType: UInt32,
    _ messageArgument: UnsafeMutableRawPointer?
) {
    guard let refcon else {
        return
    }
    let daemon = Unmanaged<DockMonitorDaemon>.fromOpaque(refcon).takeUnretainedValue()
    DispatchQueue.main.async {
        daemon.scheduleEvaluation(reason: "iokit-clamshell")
    }
}

public final class DockMonitorDaemon: @unchecked Sendable {
    private let options: CLIOptions
    private let controller: DockController
    private var debounceWorkItem: DispatchWorkItem?
    private var notifyPort: IONotificationPortRef?
    private var interestNotification: io_object_t = 0
    private var rootDomainService: io_object_t = 0
    private var signalSources: [DispatchSourceSignal] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var displayCallbackRegistered = false
    private var warnedUnavailableClamshell = false

    public init(options: CLIOptions, controller: DockController = DockController()) {
        self.options = options
        self.controller = controller
    }

    public func runOnce() {
        _ = controller.applyTimingSettings(
            delay: options.autohideDelay,
            animationDuration: options.animationDuration,
            verbose: options.verbose
        )
        evaluateAndApply(reason: "once")
    }

    public func runDaemon() {
        _ = controller.applyTimingSettings(
            delay: options.autohideDelay,
            animationDuration: options.animationDuration,
            verbose: options.verbose
        )
        evaluateAndApply(reason: "startup")

        // Initialize WindowServer display connection before registering reconfiguration callbacks.
        _ = CGMainDisplayID()
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let cgStatus = CGDisplayRegisterReconfigurationCallback(displayReconfigurationCallback, selfPtr)
        if cgStatus == .success {
            displayCallbackRegistered = true
        } else {
            fputs("[dock-clamshell] Warning: CGDisplayRegisterReconfigurationCallback failed (\(cgStatus.rawValue))\n", stderr)
        }

        registerIOKitInterest(selfPtr: selfPtr)
        registerWorkspaceObservers()
        registerSignalHandlers()

        if options.verbose {
            print("[dock-clamshell] Listening for clamshell, display, and wake events (mode=\(options.mode.rawValue))")
            fflush(stdout)
        } else if isatty(STDOUT_FILENO) != 0 {
            print("[dock-clamshell] Running in foreground (mode=\(options.mode.rawValue)). Press Ctrl-C to stop.")
            print("[dock-clamshell] Tip: use --once to apply once, --status to inspect, or --set-mode <mode> to update the LaunchAgent.")
            fflush(stdout)
        }

        CFRunLoopRun()
    }

    public func scheduleEvaluation(reason: String) {
        debounceWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            self?.evaluateAndApply(reason: reason)
        }
        debounceWorkItem = workItem

        let delay = DispatchTimeInterval.milliseconds(options.debounceMs)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func evaluateAndApply(reason: String) {
        let state = DisplayStateReader.current()
        let desired = DisplayStateReader.desiredAutoHide(
            for: state,
            mode: options.mode,
            invert: options.invert
        )

        if options.mode == .clamshell && state.clamshellClosed == nil && !warnedUnavailableClamshell {
            warnedUnavailableClamshell = true
            fputs("[dock-clamshell] Notice: AppleClamshellState is unavailable on this Mac; leaving Dock autohide unchanged in clamshell mode.\n", stderr)
        }

        if options.verbose {
            let clamshellText = state.clamshellClosed.map { $0 ? "closed" : "open" } ?? "unknown"
            let desiredText = desired.map { $0 ? "hide" : "show" } ?? "unchanged"
            print("[dock-clamshell] [\(reason)] lid=\(clamshellText) builtInActive=\(state.builtInDisplayActive) externalDisplays=\(state.externalDisplayCount) -> desired=\(desiredText)")
        }

        guard let desired else {
            return
        }

        _ = controller.setAutoHide(desired, verbose: options.verbose)
    }

    private func registerIOKitInterest(selfPtr: UnsafeMutableRawPointer) {
        guard let matching = IOServiceMatching("IOPMrootDomain") else {
            fputs("[dock-clamshell] Warning: Failed to create IOPMrootDomain matching dictionary\n", stderr)
            return
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else {
            fputs("[dock-clamshell] Warning: IOPMrootDomain service unavailable\n", stderr)
            return
        }
        rootDomainService = service

        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            fputs("[dock-clamshell] Warning: IONotificationPortCreate failed\n", stderr)
            return
        }
        notifyPort = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)

        var notification: io_object_t = 0
        let kr = IOServiceAddInterestNotification(
            port,
            service,
            kIOGeneralInterest,
            rootDomainInterestCallback,
            selfPtr,
            &notification
        )
        if kr == KERN_SUCCESS {
            interestNotification = notification
        } else {
            fputs("[dock-clamshell] Warning: IOServiceAddInterestNotification failed (\(kr))\n", stderr)
        }
    }

    private func registerWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let wakeObserver = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleEvaluation(reason: "system-wake")
        }

        let screenWakeObserver = center.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleEvaluation(reason: "screens-wake")
        }

        workspaceObservers = [wakeObserver, screenWakeObserver]
    }

    private func registerSignalHandlers() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                self?.stop()
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func stop() {
        if options.verbose {
            print("[dock-clamshell] Shutting down")
        }

        debounceWorkItem?.cancel()
        debounceWorkItem = nil

        if displayCallbackRegistered {
            let selfPtr = Unmanaged.passUnretained(self).toOpaque()
            CGDisplayRemoveReconfigurationCallback(displayReconfigurationCallback, selfPtr)
            displayCallbackRegistered = false
        }

        if interestNotification != 0 {
            IOObjectRelease(interestNotification)
            interestNotification = 0
        }

        if let notifyPort {
            IONotificationPortDestroy(notifyPort)
            self.notifyPort = nil
        }

        if rootDomainService != 0 {
            IOObjectRelease(rootDomainService)
            rootDomainService = 0
        }

        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        for source in signalSources {
            source.cancel()
        }
        signalSources.removeAll()

        CFRunLoopStop(CFRunLoopGetMain())
    }
}
