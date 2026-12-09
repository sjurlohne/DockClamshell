import XCTest
@testable import DockClamshellCore

final class DockClamshellTests: XCTestCase {
    // MARK: - desiredAutoHide (Clamshell mode)

    func testClamshellLidOpenBuiltInOnlyHidesDock() {
        let state = DisplayState(
            clamshellClosed: false,
            clamshellCausesSleep: true,
            builtInDisplayActive: true,
            externalDisplayCount: 0,
            totalActiveDisplays: 1
        )
        XCTAssertEqual(
            DisplayStateReader.desiredAutoHide(for: state, mode: .clamshell, invert: false),
            true
        )
    }

    func testClamshellLidClosedWithExternalDisplayShowsDock() {
        let state = DisplayState(
            clamshellClosed: true,
            clamshellCausesSleep: false,
            builtInDisplayActive: false,
            externalDisplayCount: 1,
            totalActiveDisplays: 1
        )
        XCTAssertEqual(
            DisplayStateReader.desiredAutoHide(for: state, mode: .clamshell, invert: false),
            false
        )
    }

    func testClamshellLidClosedUndockedSkipsDuringSleepTransition() {
        let state = DisplayState(
            clamshellClosed: true,
            clamshellCausesSleep: true,
            builtInDisplayActive: false,
            externalDisplayCount: 0,
            totalActiveDisplays: 0
        )
        XCTAssertNil(
            DisplayStateReader.desiredAutoHide(for: state, mode: .clamshell, invert: false)
        )
    }

    func testClamshellLidOpenWithExternalDisplayStillHidesDock() {
        let state = DisplayState(
            clamshellClosed: false,
            clamshellCausesSleep: false,
            builtInDisplayActive: true,
            externalDisplayCount: 1,
            totalActiveDisplays: 2
        )
        XCTAssertEqual(
            DisplayStateReader.desiredAutoHide(for: state, mode: .clamshell, invert: false),
            true
        )
    }

    func testClamshellDesktopMacReturnsNil() {
        let state = DisplayState(
            clamshellClosed: nil,
            clamshellCausesSleep: nil,
            builtInDisplayActive: false,
            externalDisplayCount: 1,
            totalActiveDisplays: 1
        )
        XCTAssertNil(
            DisplayStateReader.desiredAutoHide(for: state, mode: .clamshell, invert: false)
        )
    }

    // MARK: - desiredAutoHide (External Display mode & Invert)

    func testExternalDisplayModeShowsWhenExternalConnected() {
        let state = DisplayState(
            clamshellClosed: false,
            clamshellCausesSleep: false,
            builtInDisplayActive: true,
            externalDisplayCount: 1,
            totalActiveDisplays: 2
        )
        XCTAssertEqual(
            DisplayStateReader.desiredAutoHide(for: state, mode: .externalDisplay, invert: false),
            false
        )
    }

    func testExternalDisplayModeHidesWhenNoExternalConnected() {
        let state = DisplayState(
            clamshellClosed: false,
            clamshellCausesSleep: true,
            builtInDisplayActive: true,
            externalDisplayCount: 0,
            totalActiveDisplays: 1
        )
        XCTAssertEqual(
            DisplayStateReader.desiredAutoHide(for: state, mode: .externalDisplay, invert: false),
            true
        )
    }

    func testInvertFlipsDecision() {
        let openState = DisplayState(
            clamshellClosed: false,
            clamshellCausesSleep: true,
            builtInDisplayActive: true,
            externalDisplayCount: 0,
            totalActiveDisplays: 1
        )
        let closedState = DisplayState(
            clamshellClosed: true,
            clamshellCausesSleep: false,
            builtInDisplayActive: false,
            externalDisplayCount: 1,
            totalActiveDisplays: 1
        )
        XCTAssertEqual(
            DisplayStateReader.desiredAutoHide(for: openState, mode: .clamshell, invert: true),
            false
        )
        XCTAssertEqual(
            DisplayStateReader.desiredAutoHide(for: closedState, mode: .clamshell, invert: true),
            true
        )
    }

    // MARK: - CLIOptions.parse

    func testParseDefaults() throws {
        let opts = try CLIOptions.parse([])
        XCTAssertEqual(opts, CLIOptions())
    }

    func testParseTimingShortcutsAndMode() throws {
        let opts = try CLIOptions.parse([
            "--mode", "external-display",
            "--invert",
            "--no-delay",
            "--no-animation",
            "--once",
            "--verbose",
            "--debounce-ms", "150",
        ])
        XCTAssertEqual(opts.mode, .externalDisplay)
        XCTAssertTrue(opts.invert)
        XCTAssertEqual(opts.autohideDelay, .value(0))
        XCTAssertEqual(opts.animationDuration, .value(0))
        XCTAssertTrue(opts.once)
        XCTAssertTrue(opts.verbose)
        XCTAssertEqual(opts.debounceMs, 150)
    }

    func testParseCustomFloatsAndStatus() throws {
        let opts = try CLIOptions.parse([
            "--autohide-delay", "0.15",
            "--animation-duration", "0.25",
            "--status",
        ])
        XCTAssertEqual(opts.autohideDelay, .value(0.15))
        XCTAssertEqual(opts.animationDuration, .value(0.25))
        XCTAssertTrue(opts.status)
    }

    func testParseResetTiming() throws {
        let opts = try CLIOptions.parse(["--reset-timing"])
        XCTAssertEqual(opts.autohideDelay, .reset)
        XCTAssertEqual(opts.animationDuration, .reset)
    }

    func testParseConflictingTimingFlagsThrows() {
        XCTAssertThrowsError(
            try CLIOptions.parse(["--reset-timing", "--no-delay"])
        ) { error in
            XCTAssertEqual(error as? CLIParseError, .conflictingTimingFlags)
        }
    }

    func testParseNegativeFloatThrows() {
        XCTAssertThrowsError(
            try CLIOptions.parse(["--autohide-delay", "-0.5"])
        ) { error in
            XCTAssertEqual(
                error as? CLIParseError,
                .invalidNumber(flag: "--autohide-delay", value: "-0.5")
            )
        }
    }

    func testParseUnknownFlagThrows() {
        XCTAssertThrowsError(
            try CLIOptions.parse(["--bogus"])
        ) { error in
            XCTAssertEqual(error as? CLIParseError, .unknownFlag("--bogus"))
        }
    }

    func testParseMissingValueThrows() {
        XCTAssertThrowsError(
            try CLIOptions.parse(["--mode"])
        ) { error in
            XCTAssertEqual(error as? CLIParseError, .missingValue("--mode"))
        }
    }

    func testParseVersionFlags() throws {
        let shortOpts = try CLIOptions.parse(["-V"])
        XCTAssertTrue(shortOpts.showVersion)

        let longOpts = try CLIOptions.parse(["--version"])
        XCTAssertTrue(longOpts.showVersion)
    }

    func testParseSetModeAndConfigureFlags() throws {
        let setExt = try CLIOptions.parse(["--set-mode", "external-display"])
        XCTAssertEqual(setExt.setMode, .externalDisplay)

        let setClamshell = try CLIOptions.parse(["--set-mode", "clamshell"])
        XCTAssertEqual(setClamshell.setMode, .clamshell)

        let configureOpts = try CLIOptions.parse(["--configure", "--no-delay", "--mode", "external-display"])
        XCTAssertTrue(configureOpts.configureAgent)
        XCTAssertEqual(configureOpts.autohideDelay, .value(0))
        XCTAssertEqual(configureOpts.mode, .externalDisplay)
    }

    func testParseConflictingAgentFlagsThrows() {
        XCTAssertThrowsError(
            try CLIOptions.parse(["--set-mode", "external-display", "--configure"])
        ) { error in
            XCTAssertEqual(error as? CLIParseError, .conflictingAgentFlags)
        }

        XCTAssertThrowsError(
            try CLIOptions.parse(["--set-mode", "external-display", "--once"])
        ) { error in
            XCTAssertEqual(error as? CLIParseError, .conflictingAgentFlags)
        }

        XCTAssertThrowsError(
            try CLIOptions.parse(["--configure", "--status"])
        ) { error in
            XCTAssertEqual(error as? CLIParseError, .conflictingAgentFlags)
        }
    }

    func testToAgentArgumentsSerialization() throws {
        XCTAssertEqual(CLIOptions().toAgentArguments(), [])

        let standard = try CLIOptions.parse(["--mode", "external-display", "--no-delay", "--no-animation"])
        XCTAssertEqual(
            standard.toAgentArguments(),
            ["--mode", "external-display", "--no-delay", "--no-animation"]
        )

        let custom = try CLIOptions.parse([
            "--invert",
            "--autohide-delay", "0.25",
            "--animation-duration", "0.15",
            "--debounce-ms", "100",
            "--verbose",
        ])
        XCTAssertEqual(
            custom.toAgentArguments(),
            ["--invert", "--autohide-delay", "0.25", "--animation-duration", "0.15", "--debounce-ms", "100", "--verbose"]
        )

        let reset = try CLIOptions.parse(["--reset-timing"])
        XCTAssertEqual(reset.toAgentArguments(), [])
    }
}
