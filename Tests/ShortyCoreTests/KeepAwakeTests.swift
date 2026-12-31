import XCTest
@testable import ShortyCore

final class KeepAwakeTests: XCTestCase {
    func testStartsOffAndTogglesCleanly() {
        let awake = KeepAwake(reason: "Shorty tests")

        XCTAssertFalse(awake.isActive)

        awake.start()
        XCTAssertTrue(awake.isActive)

        // Holding one activity, not a new one per call.
        awake.start()
        XCTAssertTrue(awake.isActive)

        awake.stop()
        XCTAssertFalse(awake.isActive)

        awake.stop()
        XCTAssertFalse(awake.isActive)
    }

    func testTimedSessionEndsOnItsOwn() {
        let awake = KeepAwake(reason: "Shorty tests")
        let expired = expectation(description: "expired")
        awake.onExpire = {
            XCTAssertFalse(awake.isActive)
            XCTAssertNil(awake.duration)
            XCTAssertNil(awake.endsAt)
            expired.fulfill()
        }

        awake.start(.limited(seconds: 1))
        XCTAssertTrue(awake.isActive)

        wait(for: [expired], timeout: 5)
    }

    func testSwitchingToIndefiniteDropsTheOldLimit() {
        let awake = KeepAwake(reason: "Shorty tests")
        let expired = expectation(description: "expired")
        expired.isInverted = true
        awake.onExpire = { expired.fulfill() }

        awake.start(.limited(seconds: 1))
        awake.start(.indefinite)

        wait(for: [expired], timeout: 1.5)
        XCTAssertEqual(awake.duration, .indefinite)
        XCTAssertNil(awake.endsAt)
        awake.stop()
    }

    func testTypedTimes() {
        let expected: [(String, Int)] = [
            ("caffeinate 15m", 900),
            ("caffeinate 2h30m", 9000),
            ("caffeinate 2h 30m", 9000),
            ("Caffeinate for 2 hours", 7200),
            ("caf 90 min", 5400),
            ("caffeinate 1.5h", 5400),
            ("keep awake 1d", 86400),
        ]

        for (query, seconds) in expected {
            let entries = CommandCatalog.rootEntries(query: query, keepAwake: .limited(seconds: seconds))
            XCTAssertEqual(entries.map(\.action), [.setKeepAwake(.limited(seconds: seconds))], query)
        }

        XCTAssertEqual(
            CommandCatalog.rootEntries(query: "caffeinate 2h30m").first?.title,
            "Caffeinate for 2 hours 30 minutes"
        )
    }

    func testNotATypedTime() {
        for query in ["caffeinate", "caffeinate 15", "caffeinate 0m", "caffeinate 2 months", "caffeinate 9999h",
                      "caffeinate 2h30m + 1h", "15m", "2h30m", "keep", ""] {
            XCTAssertNil(KeepAwakeDuration.typed(in: query), query)
        }
    }

    func testPlainCaffeinateLeadsWithNoLimit() {
        let entries = CommandCatalog.rootEntries(query: "caffeinate")

        XCTAssertEqual(entries.first?.action, .setKeepAwake(.indefinite))
        XCTAssertTrue(entries.contains { $0.title == "Caffeinate for 4 hours" })
    }

    func testCommandReflectsTheStateAndOffersTheOpposite() throws {
        let off = try XCTUnwrap(CommandCatalog.rootEntries(query: "", keepAwake: nil).first { $0.id == "keep-awake" })
        let on = try XCTUnwrap(CommandCatalog.rootEntries(query: "", keepAwake: .limited(seconds: 3600)).first { $0.id == "keep-awake" })

        XCTAssertEqual(off.title, "Caffeinate")
        XCTAssertEqual(off.detail, "Keep the Mac awake")
        XCTAssertEqual(off.action, .setKeepAwake(.indefinite))

        XCTAssertEqual(on.title, "Caffeinate")
        XCTAssertEqual(on.detail, "Let the Mac sleep")
        XCTAssertEqual(on.action, .setKeepAwake(nil))
    }

    func testFoundByTheWordsPeopleUse() {
        for query in ["caffeinate", "caffeine", "sleep", "awake"] {
            XCTAssertTrue(
                CommandCatalog.rootEntries(query: query).contains { $0.id == "keep-awake" },
                "expected \(query) to find it"
            )
        }
    }
}
