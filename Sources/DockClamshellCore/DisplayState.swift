import CoreGraphics
import Foundation
import IOKit

public struct DisplayState: Sendable, Equatable {
    public let clamshellClosed: Bool?
    public let clamshellCausesSleep: Bool?
    public let builtInDisplayActive: Bool
    public let externalDisplayCount: Int
    public let totalActiveDisplays: Int

    public init(
        clamshellClosed: Bool?,
        clamshellCausesSleep: Bool?,
        builtInDisplayActive: Bool,
        externalDisplayCount: Int,
        totalActiveDisplays: Int
    ) {
        self.clamshellClosed = clamshellClosed
        self.clamshellCausesSleep = clamshellCausesSleep
        self.builtInDisplayActive = builtInDisplayActive
        self.externalDisplayCount = externalDisplayCount
        self.totalActiveDisplays = totalActiveDisplays
    }
}

public enum DisplayStateReader {
    public static func current() -> DisplayState {
        let (clamshellClosed, clamshellCausesSleep) = readRootDomainClamshellProperties()
        let (builtInActive, externalCount, totalCount) = readActiveDisplaySummary()
        return DisplayState(
            clamshellClosed: clamshellClosed,
            clamshellCausesSleep: clamshellCausesSleep,
            builtInDisplayActive: builtInActive,
            externalDisplayCount: externalCount,
            totalActiveDisplays: totalCount
        )
    }

    public static func desiredAutoHide(
        for state: DisplayState,
        mode: TriggerMode,
        invert: Bool
    ) -> Bool? {
        let baseDesired: Bool?
        switch mode {
        case .clamshell:
            guard let clamshellClosed = state.clamshellClosed else {
                return nil
            }
            if clamshellClosed {
                // Closing the lid without an active external display puts the Mac to sleep;
                // skip toggling mid-sleep so the Dock does not flash on wake.
                if state.clamshellCausesSleep == true && state.externalDisplayCount == 0 {
                    return nil
                }
                baseDesired = false
            } else {
                baseDesired = true
            }

        case .externalDisplay:
            baseDesired = state.externalDisplayCount == 0
        }

        guard let decision = baseDesired else {
            return nil
        }
        return invert ? !decision : decision
    }

    private static func readRootDomainClamshellProperties() -> (clamshellClosed: Bool?, clamshellCausesSleep: Bool?) {
        guard let matching = IOServiceMatching("IOPMrootDomain") else {
            return (nil, nil)
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else {
            return (nil, nil)
        }
        defer {
            IOObjectRelease(service)
        }

        let clamshellClosed = readBoolProperty(service: service, key: "AppleClamshellState")
        let clamshellCausesSleep = readBoolProperty(service: service, key: "AppleClamshellCausesSleep")
        return (clamshellClosed, clamshellCausesSleep)
    }

    private static func readBoolProperty(service: io_registry_entry_t, key: String) -> Bool? {
        guard let cfValue = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return nil
        }

        if let boolValue = cfValue as? Bool {
            return boolValue
        }
        if let numberValue = cfValue as? NSNumber {
            return numberValue.boolValue
        }
        return nil
    }

    private static func readActiveDisplaySummary() -> (builtInActive: Bool, externalCount: Int, totalCount: Int) {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return (false, 0, 0)
        }

        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        var actualCount: UInt32 = 0
        guard CGGetActiveDisplayList(displayCount, &displayIDs, &actualCount) == .success else {
            return (false, 0, 0)
        }

        let activeDisplays = displayIDs.prefix(Int(actualCount))
        var builtInActive = false
        var externalCount = 0

        for displayID in activeDisplays {
            if CGDisplayIsBuiltin(displayID) != 0 {
                builtInActive = true
            } else {
                externalCount += 1
            }
        }

        return (builtInActive, externalCount, Int(actualCount))
    }
}
