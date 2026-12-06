import XCTest
@testable import mwitch

final class WindowEnumeratorTests: XCTestCase {
    func testAppendsOffscreenStandardAXWindowsAfterVisibleWindows() {
        let visible = rawWindow(id: 10, pid: 100, owner: "Safari", title: "Docs", isOnscreen: true)
        let notionCalendar = rawWindow(
            id: 20,
            pid: 200,
            owner: "Notion Calendar",
            title: "Jul 2026 - Notion Calendar",
            isOnscreen: false
        )

        let entries = buildEntries(
            onScreenWindows: [visible],
            allWindows: [notionCalendar, visible],
            axWindows: [
                200: [
                    20: WindowEnumerator.AXWindowInfo(
                        title: "Jul 2026 - Notion Calendar",
                        role: "AXWindow",
                        subrole: "AXStandardWindow",
                        isMinimized: false
                    )
                ]
            ]
        )

        XCTAssertEqual(entries.map(\.cgWindowID), [10, 20])
        XCTAssertEqual(entries.map(\.appName), ["Safari", "Notion Calendar"])
    }

    func testRejectsOffscreenWindowsThatAXKnowsAreNotStandard() {
        // When AX can resolve the window, trust its classification: an AXDialog
        // is a sheet/popover, not a switchable window, so it must be dropped.
        let dialog = rawWindow(
            id: 31,
            pid: 300,
            owner: "Electron App",
            title: "Detached Dialog",
            isOnscreen: false
        )

        let entries = buildEntries(
            allWindows: [dialog],
            axWindows: [
                300: [
                    31: WindowEnumerator.AXWindowInfo(
                        title: "Detached Dialog",
                        role: "AXWindow",
                        subrole: "AXDialog",
                        isMinimized: false
                    )
                ]
            ]
        )

        XCTAssertTrue(entries.isEmpty)
    }

    func testKeepsTitledOffscreenWindowsAXCannotMap() {
        // kAXWindowsAttribute only returns the current Space's windows, so a real
        // window parked on another desktop (Discord, a terminal, etc.) has no AX
        // entry to match. It must still surface as long as it carries a real
        // CGWindowList title and clears the layer/size guards.
        let offSpaceDiscord = rawWindow(
            id: 30,
            pid: 300,
            owner: "Discord",
            title: "#general | EXLA - Discord",
            isOnscreen: false
        )
        let offSpaceTerminal = rawWindow(
            id: 32,
            pid: 320,
            owner: "Ghostty",
            title: "Moobot Terminal",
            isOnscreen: false
        )

        let entries = buildEntries(allWindows: [offSpaceDiscord, offSpaceTerminal])

        XCTAssertEqual(entries.map(\.cgWindowID), [30, 32])
        XCTAssertEqual(entries.map(\.appName), ["Discord", "Ghostty"])
    }

    func testKeepsEveryRealTabbedWindowEvenWhenTheyShareAFrame() {
        // Captured from a real Ghostty session: two separate windows, both
        // zoomed to the identical frame, each fronting one tab of its own tab
        // group. Both are real windows the switcher must offer; the background
        // tabs behind them are not. Only the two real windows hold a Space.
        let frame = CGRect(x: 0, y: 33, width: 1728, height: 1084)
        let firstWindow = rawWindow(
            id: 78, pid: 652, owner: "Ghostty", title: "rudder", isOnscreen: true, bounds: frame
        )
        let secondWindow = rawWindow(
            id: 76, pid: 652, owner: "Ghostty", title: "🔴 Rudder: aws-v2", isOnscreen: true, bounds: frame
        )
        // Background tabs report a frame nudged by a pixel or sitting exactly on
        // top of their window, which is why frame comparison cannot classify them.
        let backgroundTabs = [
            rawWindow(id: 79, pid: 652, owner: "Ghostty", title: "i2message", isOnscreen: false,
                      bounds: CGRect(x: -1, y: 33, width: 1728, height: 1084)),
            rawWindow(id: 70, pid: 652, owner: "Ghostty", title: "aws-v2", isOnscreen: false, bounds: frame),
            rawWindow(id: 2594, pid: 652, owner: "Ghostty", title: "🟢 Rudder: mwitch", isOnscreen: false,
                      bounds: CGRect(x: 1, y: 33, width: 1728, height: 1084))
        ]

        let entries = buildEntries(
            onScreenWindows: [firstWindow, secondWindow],
            allWindows: backgroundTabs + [firstWindow, secondWindow],
            spacelessWindows: [79, 70, 2594]
        )

        XCTAssertEqual(entries.map(\.cgWindowID), [78, 76])
        XCTAssertEqual(entries.map(\.title), ["rudder", "🔴 Rudder: aws-v2"])
    }

    func testKeepsOffSpaceWindowThatSharesAFrameWithACurrentSpaceWindow() {
        // A window parked on another Space is AX-unresolvable exactly like a
        // background tab, and users routinely size windows identically, so the
        // shared frame must not hide it. It holds a Space, so it stays.
        let frame = CGRect(x: 0, y: 33, width: 1728, height: 1084)
        let onCurrentSpace = rawWindow(
            id: 78, pid: 652, owner: "Ghostty", title: "rudder", isOnscreen: true, bounds: frame
        )
        let onAnotherSpace = rawWindow(
            id: 90, pid: 652, owner: "Ghostty", title: "~/code/sleeve", isOnscreen: false, bounds: frame
        )

        let entries = buildEntries(
            onScreenWindows: [onCurrentSpace],
            allWindows: [onAnotherSpace, onCurrentSpace]
        )

        XCTAssertEqual(entries.map(\.cgWindowID), [78, 90])
    }

    func testKeepsWindowWhenSpaceMembershipIsUnknown() {
        // A failed Space query must not hide a real window.
        let offscreen = rawWindow(
            id: 91, pid: 652, owner: "Ghostty", title: "~/code/sleeve", isOnscreen: false
        )

        let entries = buildEntries(allWindows: [offscreen], unknownSpaceWindows: [91])

        XCTAssertEqual(entries.map(\.cgWindowID), [91])
    }

    func testKeepsSpacelessMinimizedStandardWindow() {
        let minimized = rawWindow(
            id: 92, pid: 920, owner: "Preview", title: "Scan.pdf", isOnscreen: false
        )

        let entries = buildEntries(
            allWindows: [minimized],
            axWindows: [
                920: [
                    92: WindowEnumerator.AXWindowInfo(
                        title: "Scan.pdf",
                        role: "AXWindow",
                        subrole: "AXStandardWindow",
                        isMinimized: true
                    )
                ]
            ],
            spacelessWindows: [92]
        )

        XCTAssertEqual(entries.map(\.cgWindowID), [92])
    }

    func testRejectsSpacelessNonMinimizedAXStandardWindow() {
        // Some native inactive tabs briefly remain AX-resolvable. AX standard
        // classification alone does not make a Space-less surface switchable.
        let inactiveTab = rawWindow(
            id: 93, pid: 930, owner: "Terminal", title: "Old Tab", isOnscreen: false
        )

        let entries = buildEntries(
            allWindows: [inactiveTab],
            axWindows: [
                930: [
                    93: WindowEnumerator.AXWindowInfo(
                        title: "Old Tab",
                        role: "AXWindow",
                        subrole: "AXStandardWindow",
                        isMinimized: false
                    )
                ]
            ],
            spacelessWindows: [93]
        )

        XCTAssertTrue(entries.isEmpty)
    }

    func testKeepsSpacelessWindowFromHiddenApp() {
        let hiddenWindow = rawWindow(
            id: 94, pid: 940, owner: "Notes", title: "Private note", isOnscreen: false
        )

        let entries = buildEntries(
            allWindows: [hiddenWindow],
            axWindows: [
                940: [
                    94: WindowEnumerator.AXWindowInfo(
                        title: "Private note",
                        role: "AXWindow",
                        subrole: "AXStandardWindow",
                        isMinimized: false
                    )
                ]
            ],
            spacelessWindows: [94],
            hiddenPIDs: [940]
        )

        XCTAssertEqual(entries.map(\.cgWindowID), [94])
    }

    func testKeepsSpacelessAXWindowWhenMinimizedStateIsUnknown() {
        let uncertainWindow = rawWindow(
            id: 97, pid: 970, owner: "Legacy App", title: "Document", isOnscreen: false
        )

        let entries = buildEntries(
            allWindows: [uncertainWindow],
            axWindows: [
                970: [
                    97: WindowEnumerator.AXWindowInfo(
                        title: "Document",
                        role: "AXWindow",
                        subrole: "AXStandardWindow",
                        isMinimized: nil
                    )
                ]
            ],
            spacelessWindows: [97]
        )

        XCTAssertEqual(entries.map(\.cgWindowID), [97])
    }

    func testKeepsSameTitleSpaceAssignedOffSpaceWindows() {
        let first = rawWindow(
            id: 95, pid: 950, owner: "Editor", title: "README.md", isOnscreen: false
        )
        let second = rawWindow(
            id: 96, pid: 950, owner: "Editor", title: "README.md", isOnscreen: false
        )

        let entries = buildEntries(allWindows: [first, second])

        XCTAssertEqual(entries.map(\.cgWindowID), [95, 96])
    }

    func testRejectsUntitledOffscreenSurfacesAXCannotMap() {
        // Stale Electron helper surfaces show up in the all-windows pass with no
        // CGWindowList title and no AX entry; without a title they stay hidden.
        let helperSurface = rawWindow(
            id: 33,
            pid: 330,
            owner: "Electron App",
            title: "",
            isOnscreen: false
        )

        let entries = buildEntries(allWindows: [helperSurface])

        XCTAssertTrue(entries.isEmpty)
    }

    func testFallsBackToAXTitleForUntitledCGWindow() {
        let untitled = rawWindow(id: 40, pid: 400, owner: "Contacts", title: "", isOnscreen: true)

        let entries = buildEntries(
            onScreenWindows: [untitled],
            axWindows: [
                400: [
                    40: WindowEnumerator.AXWindowInfo(
                        title: "All Contacts",
                        role: "AXWindow",
                        subrole: "AXStandardWindow",
                        isMinimized: false
                    )
                ]
            ]
        )

        XCTAssertEqual(entries.map(\.title), ["All Contacts"])
    }

    func testUsesAppNameForUntitledSystemSettingsWindowWhenAXTitleIsUnavailable() {
        let settings = rawWindow(
            id: 41, pid: 401, owner: "System Settings", title: "", isOnscreen: true
        )

        let entries = WindowEnumerator.entries(
            onScreenWindows: [settings],
            allWindows: [],
            ownPID: 9999,
            axWindowsForPID: { _ in nil },
            appMetaForPID: { _, _ in
                WindowEnumerator.AppMeta(
                    name: "System Settings",
                    icon: nil,
                    bundleID: "com.apple.systempreferences"
                )
            },
            isAssignedToASpace: { _ in true },
            isAppHidden: { _ in false }
        )

        XCTAssertEqual(entries.map(\.title), ["System Settings"])
    }

    func testKeepsDistinctAXWindowsWithTheSameTitle() {
        let first = rawWindow(id: 50, pid: 500, owner: "Chrome", title: "New Tab", isOnscreen: true)
        let second = rawWindow(id: 51, pid: 500, owner: "Chrome", title: "New Tab", isOnscreen: true)

        let entries = buildEntries(
            onScreenWindows: [first, second],
            axWindows: [
                500: [
                    50: WindowEnumerator.AXWindowInfo(
                        title: "New Tab",
                        role: "AXWindow",
                        subrole: "AXStandardWindow",
                        isMinimized: false
                    ),
                    51: WindowEnumerator.AXWindowInfo(
                        title: "New Tab",
                        role: "AXWindow",
                        subrole: "AXStandardWindow",
                        isMinimized: false
                    )
                ]
            ]
        )

        XCTAssertEqual(entries.map(\.cgWindowID), [50, 51])
    }

    /// A Space-less offscreen window whose app's AX query fails outright must
    /// be kept: its minimized state is unknown, and the fail-open contract says
    /// never to hide a possibly-real window on bad data.
    func testKeepsSpacelessWindowWhenAppAXQueryFails() {
        let window = rawWindow(id: 70, pid: 700, owner: "Hung App", title: "Notes", isOnscreen: false)

        let entries = buildEntries(
            allWindows: [window],
            spacelessWindows: [70],
            axBrokenPIDs: [700]
        )

        XCTAssertEqual(entries.map(\.cgWindowID), [70])
    }

    /// The same Space-less window is still rejected when the app's AX query
    /// succeeds and simply doesn't map it — that is the tab-surface signature.
    func testRejectsSpacelessWindowWhenAppAXQuerySucceedsWithoutIt() {
        let window = rawWindow(id: 71, pid: 700, owner: "Tabbed App", title: "Notes", isOnscreen: false)

        let entries = buildEntries(
            allWindows: [window],
            axWindows: [700: [:]],
            spacelessWindows: [71]
        )

        XCTAssertTrue(entries.isEmpty)
    }

    func testDeduplicatesUntetheredDuplicateTitleSurfaces() {
        let first = rawWindow(id: 60, pid: 600, owner: "Legacy App", title: "Report", isOnscreen: true)
        let duplicate = rawWindow(id: 61, pid: 600, owner: "Legacy App", title: "Report", isOnscreen: true)

        let entries = buildEntries(onScreenWindows: [first, duplicate])

        XCTAssertEqual(entries.map(\.cgWindowID), [60])
    }

    func testDisplayFilterKeepsOnlyWindowsOnTargetDisplay() {
        let displays = [
            WindowEnumerator.DisplayBounds(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
            WindowEnumerator.DisplayBounds(displayID: 2, frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440))
        ]
        let onPrimary = rawWindow(
            id: 101, pid: 100, owner: "Safari", title: "Primary", isOnscreen: true,
            bounds: CGRect(x: 100, y: 100, width: 800, height: 600)
        )
        let onSecondary = rawWindow(
            id: 102, pid: 200, owner: "Terminal", title: "Secondary", isOnscreen: true,
            bounds: CGRect(x: 2100, y: 100, width: 800, height: 600)
        )
        let offAllDisplays = rawWindow(
            id: 103, pid: 300, owner: "Notes", title: "Offscreen", isOnscreen: false,
            bounds: CGRect(x: -5000, y: -5000, width: 800, height: 600)
        )

        let secondaryFilter = WindowEnumerator.DisplayFilter(targetDisplayID: 2, displays: displays)
        let entries = buildEntries(
            onScreenWindows: [onPrimary, onSecondary],
            allWindows: [onPrimary, onSecondary, offAllDisplays],
            displayFilter: secondaryFilter
        )

        XCTAssertEqual(entries.map(\.cgWindowID), [102])
    }

    func testDisplayFilterAssignsStraddlingWindowByLargestOverlap() {
        let displays = [
            WindowEnumerator.DisplayBounds(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
            WindowEnumerator.DisplayBounds(displayID: 2, frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080))
        ]
        // 700px wide on display 1 (1220..1920), 100px wide on display 2 (1920..2020)
        let mostlyPrimary = rawWindow(
            id: 201, pid: 100, owner: "Safari", title: "Mostly Primary", isOnscreen: true,
            bounds: CGRect(x: 1220, y: 100, width: 800, height: 600)
        )
        // 100px wide on display 1 (1820..1920), 700px wide on display 2 (1920..2620)
        let mostlySecondary = rawWindow(
            id: 202, pid: 200, owner: "Terminal", title: "Mostly Secondary", isOnscreen: true,
            bounds: CGRect(x: 1820, y: 100, width: 800, height: 600)
        )

        let primaryEntries = buildEntries(
            onScreenWindows: [mostlyPrimary, mostlySecondary],
            displayFilter: WindowEnumerator.DisplayFilter(targetDisplayID: 1, displays: displays)
        )
        let secondaryEntries = buildEntries(
            onScreenWindows: [mostlyPrimary, mostlySecondary],
            displayFilter: WindowEnumerator.DisplayFilter(targetDisplayID: 2, displays: displays)
        )

        XCTAssertEqual(primaryEntries.map(\.cgWindowID), [201])
        XCTAssertEqual(secondaryEntries.map(\.cgWindowID), [202])
    }

    func testDisplayFilterFailsOpenForSingleDisplay() {
        let singleDisplay = WindowEnumerator.DisplayFilter(
            targetDisplayID: 1,
            displays: [WindowEnumerator.DisplayBounds(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))]
        )
        let offBounds = rawWindow(
            id: 301, pid: 100, owner: "Safari", title: "Off-bounds", isOnscreen: true,
            bounds: CGRect(x: 2500, y: 100, width: 800, height: 600)
        )

        let entries = buildEntries(onScreenWindows: [offBounds], displayFilter: singleDisplay)

        XCTAssertEqual(entries.map(\.cgWindowID), [301])
    }

    /// Windows are assigned to a Space unless listed in `spacelessWindows`
    /// (background tab surfaces) or `unknownSpaceWindows` (query failed).
    /// PIDs in `axBrokenPIDs` simulate an app whose AX window query fails
    /// outright (hung app, no accessibility bridge).
    private func buildEntries(
        onScreenWindows: [WindowEnumerator.RawWindow] = [],
        allWindows: [WindowEnumerator.RawWindow] = [],
        axWindows: [pid_t: [CGWindowID: WindowEnumerator.AXWindowInfo]] = [:],
        spacelessWindows: Set<CGWindowID> = [],
        unknownSpaceWindows: Set<CGWindowID> = [],
        hiddenPIDs: Set<pid_t> = [],
        axBrokenPIDs: Set<pid_t> = [],
        displayFilter: WindowEnumerator.DisplayFilter? = nil
    ) -> [WindowEntry] {
        WindowEnumerator.entries(
            onScreenWindows: onScreenWindows,
            allWindows: allWindows,
            ownPID: 9999,
            axWindowsForPID: { axBrokenPIDs.contains($0) ? nil : (axWindows[$0] ?? [:]) },
            appMetaForPID: { pid, ownerName in
                WindowEnumerator.AppMeta(
                    name: ownerName.isEmpty ? "App \(pid)" : ownerName,
                    icon: nil,
                    bundleID: "test.\(pid)"
                )
            },
            isAssignedToASpace: { windowID in
                if unknownSpaceWindows.contains(windowID) { return nil }
                return !spacelessWindows.contains(windowID)
            },
            isAppHidden: { hiddenPIDs.contains($0) },
            displayFilter: displayFilter
        )
    }

    private func rawWindow(
        id: CGWindowID,
        pid: pid_t,
        owner: String,
        title: String,
        isOnscreen: Bool,
        layer: Int = 0,
        bounds: CGRect = CGRect(x: 0, y: 0, width: 800, height: 600)
    ) -> WindowEnumerator.RawWindow {
        WindowEnumerator.RawWindow(
            cgWindowID: id,
            pid: pid,
            ownerName: owner,
            layer: layer,
            title: title,
            bounds: bounds,
            isOnscreen: isOnscreen
        )
    }
}
