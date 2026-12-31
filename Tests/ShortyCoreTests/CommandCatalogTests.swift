import XCTest
@testable import ShortyCore

final class CommandCatalogTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 0)
    private let madrid = TimeZone(identifier: "Europe/Madrid")!

    private var settings: CommandBoxSettings {
        (try? CommandBoxSettingsParser.parse(yaml: """
        command-box:
          timezones: [San Francisco, Tokyo]
        """)) ?? .default
    }

    private func root(_ query: String) -> [CommandEntry] {
        CommandCatalog.rootEntries(query: query, now: now, localTimeZone: madrid, settings: settings)
    }

    func testEmptyQueryListsTheCommands() {
        let entries = root("")

        XCTAssertEqual(
            entries.map(\.title),
            [
                "Applications",
                "Files",
                "Clipboard History",
                "Scratch Pad",
                "Time",
                "Window",
                "Caffeinate",
            ]
        )
        XCTAssertFalse(entries.contains { $0.title == "Snippets" }, "the picker already lists them")
        XCTAssertFalse(
            entries.contains {
                if case .moveWindow = $0.action { return true }
                return false
            },
            "window moves live in their own group"
        )
    }

    private func windowMoves(screenCount: Int) -> [String] {
        let entries = CommandCatalog.rootEntries(
            query: "",
            now: now,
            localTimeZone: madrid,
            screenCount: screenCount
        )

        guard let window = entries.first(where: { $0.title == "Window" }),
              case let .list(moves) = window.destination else {
            return []
        }

        return moves.map(\.title)
    }

    func testWindowGroupLeadsWithMaximizeAndEndsWithRestore() {
        XCTAssertEqual(
            windowMoves(screenCount: 2),
            [
                "Maximize",
                "Almost Maximize",
                "Make Larger",
                "Make Smaller",
                "Left Half",
                "Right Half",
                "Top Half",
                "Bottom Half",
                "Top Left Quarter",
                "Top Right Quarter",
                "Bottom Left Quarter",
                "Bottom Right Quarter",
                "Center",
                "Left Monitor",
                "Right Monitor",
                "Cascade Windows",
                "Cascade App Windows",
                "Full Screen",
                "Full Screen Left",
                "Full Screen Right",
                "Restore",
            ]
        )
    }

    func testMonitorMovesAreLeftOutWithOneDisplay() {
        XCTAssertEqual(
            windowMoves(screenCount: 1),
            [
                "Maximize",
                "Almost Maximize",
                "Make Larger",
                "Make Smaller",
                "Left Half",
                "Right Half",
                "Top Half",
                "Bottom Half",
                "Top Left Quarter",
                "Top Right Quarter",
                "Bottom Left Quarter",
                "Bottom Right Quarter",
                "Center",
                "Cascade Windows",
                "Cascade App Windows",
                "Full Screen",
                "Full Screen Left",
                "Full Screen Right",
                "Restore",
            ]
        )

        // Nor does searching surface something that could not work.
        let found = CommandCatalog.rootEntries(
            query: "monitor",
            now: now,
            localTimeZone: madrid,
            screenCount: 1
        )
        XCTAssertFalse(found.contains { $0.title.hasSuffix("Left Monitor") })
    }

    func testEmptyQueryShowsNoConversions() {
        XCTAssertTrue(root("").allSatisfy {
            if case .copyText = $0.action { return false }
            return true
        })
    }

    func testTypedInputStillConverts() {
        XCTAssertEqual(root("1700000000").first?.layout, .result)
        XCTAssertEqual(root("1.5 gb").first?.layout, .result)
        XCTAssertEqual(root("12 * 4").first?.trailing, "48")
    }

    /// A guess never hides the commands: `now` reads as the time, and
    /// everything `now` matches is still underneath it.
    func testAnswersLeadAndTheCommandsFollow() {
        let entries = root("now")

        XCTAssertEqual(entries.first?.layout, .result)
        XCTAssertTrue(entries.dropFirst().contains { $0.title == "Window" })
        XCTAssertEqual(
            entries.firstIndex { $0.layout != .result },
            entries.lastIndex { $0.layout == .result }.map { $0 + 1 },
            "answers are one block at the top"
        )
    }

    /// A guess shows, but `return` stays with the command it may be the
    /// start of; a sure answer, or a guess with nothing under it, takes it.
    func testAGuessedAnswerLeavesReturnToTheCommandUnderIt() {
        let guess = root("e")
        XCTAssertEqual(guess.first?.trailing, "2.7182818285")
        XCTAssertEqual(guess[CommandCatalog.typedSelection(in: guess, query: "e")].layout, .compact)

        let sure = root("now")
        XCTAssertEqual(CommandCatalog.typedSelection(in: sure, query: "now"), 0)

        // A command named exactly what was typed takes `return` over a sure
        // answer: `time` shows the clock, but opens the Time command.
        let time = root(" Time ")
        XCTAssertEqual(time.first?.trailing, sure.first?.trailing)
        XCTAssertEqual(time[CommandCatalog.typedSelection(in: time, query: " Time ")].title, "Time")
        XCTAssertEqual(CommandCatalog.typedSelection(in: root("current time"), query: "current time"), 0)

        let alone = root("sqrt 2")
        XCTAssertEqual(alone.count, 1)
        XCTAssertEqual(CommandCatalog.typedSelection(in: alone, query: "sqrt 2"), 0)
    }

    func testFiltersByTitleAndKeyword() {
        XCTAssertTrue(root("paste").contains { $0.title == "Clipboard History" })
        XCTAssertTrue(root("timezone").contains { $0.title == "Time" })
        XCTAssertTrue(root("zzzz").isEmpty)
    }

    func testFuzzyQueriesFindTheRightEntry() {
        XCTAssertEqual(root("clp").first?.title, "Clipboard History")
        XCTAssertTrue(root("maxi").contains { $0.title == "Window › Maximize" })
    }

    func testSearchReachesInsideListsAndSaysWhereFrom() {
        XCTAssertTrue(root("maximize").contains { $0.title == "Window › Maximize" })
        XCTAssertTrue(root("restore").contains { $0.title == "Window › Restore" })
    }

    /// Zones are searched inside Time rather than from here: the list is
    /// every zone on earth, and the top level would be nothing but cities.
    func testZonesAreNotSearchedFromTheTopLevel() {
        // Other commands may match loosely (`sf` finds `Full Screen Left`);
        // what must not show up is a zone from inside Time.
        for query in ["tokyo", "sf"] {
            XCTAssertFalse(root(query).contains { $0.title.hasPrefix("Time ›") }, query)
        }
        XCTAssertTrue(root("time").contains { $0.title == "Time" })
    }

    func testMatchingAListShowsTheListNotItsEntries() {
        let results = root("timezone")

        XCTAssertEqual(results.map(\.title), ["Time"])
    }

    func testSurfacedEntryKeepsItsOwnBehaviour() throws {
        let maximize = try XCTUnwrap(root("maximize").first)

        XCTAssertFalse(maximize.navigates)
        XCTAssertEqual(maximize.action, .moveWindow(.maximize))
    }

    func testTimeLeadsToASearchOfEveryZone() throws {
        let time = try XCTUnwrap(root("").first { $0.title == "Time" })

        XCTAssertEqual(time.destination, .search(.timeZones))
    }

    func testTimeGroupHoldsTheZones() {
        let zones = CommandCatalog.timeZoneEntries(
            query: "",
            now: now,
            localTimeZone: madrid,
            settings: settings
        )

        XCTAssertEqual(zones.map(\.title), ["San Francisco", "Tokyo"])
        // The clock sits at the end of the row and the offset underneath.
        XCTAssertEqual(zones.first { $0.title == "Tokyo" }?.trailing, "09:00:00")
        XCTAssertNil(zones.first { $0.title == "Tokyo" }?.trailingDetail)
        // Still the 31st in San Francisco when Madrid is on the 1st.
        XCTAssertEqual(zones.first { $0.title == "San Francisco" }?.trailingDetail, "Yesterday")
        XCTAssertEqual(zones.first { $0.title == "Tokyo" }?.detail, "Japan · UTC+9")

        let searched = CommandCatalog.timeZoneEntries(
            query: "tokyo",
            now: now,
            localTimeZone: madrid,
            settings: settings
        )

        XCTAssertEqual(searched.filter { $0.timeZoneIdentifier == "Asia/Tokyo" }.count, 1)
    }

    /// The list keeps the order the config gives it, so landing on the local
    /// zone is a matter of which row opens selected, not of sorting.
    func testTimeOpensOnTheLocalZoneWhereverItIsListed() throws {
        let configured = try CommandBoxSettingsParser.parse(yaml: """
        command-box:
          timezones: [San Francisco, Tokyo, Madrid]
        """)
        let zones = CommandCatalog.timeZoneEntries(
            query: "",
            now: now,
            localTimeZone: madrid,
            settings: configured
        )

        XCTAssertEqual(zones.map(\.title), ["San Francisco", "Tokyo", "Madrid"])
        XCTAssertEqual(zones.firstIndex(where: \.opensSelected), 2)
    }

    func testNothingOpensSelectedWhenTheLocalZoneIsNotListed() {
        let zones = CommandCatalog.timeZoneEntries(query: "", now: now, localTimeZone: madrid, settings: settings)

        XCTAssertFalse(zones.contains { $0.opensSelected })
    }

    func testChevronMarksAnythingThatNavigates() throws {
        let entries = root("")

        XCTAssertTrue(try XCTUnwrap(entries.first { $0.title == "Time" }).navigates)
        XCTAssertTrue(try XCTUnwrap(entries.first { $0.title == "Clipboard History" }).navigates)

        let window = try XCTUnwrap(entries.first { $0.title == "Window" })
        guard case let .list(moves) = window.destination else {
            return XCTFail("Expected Window to lead to a list")
        }

        XCTAssertFalse(try XCTUnwrap(moves.first { $0.title == "Maximize" }).navigates)
    }

    func testZonesAreNoLongerTopLevelCommands() {
        XCTAssertFalse(root("utc time").contains { $0.title == "UTC Time" })
    }
}
