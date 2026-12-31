import AppKit
import XCTest
@testable import ShortyCore

final class ScrollInversionTests: XCTestCase {
    private let both = MouseSettings(invertsVerticalScroll: true, invertsHorizontalScroll: true)
    private let vertical = MouseSettings(invertsVerticalScroll: true)
    private let horizontal = MouseSettings(invertsHorizontalScroll: true)

    func testNotchedWheelReversesOnlyTheChosenAxes() throws {
        XCTAssertEqual(try deltas(of: scroll(.line, y: 3, x: 2), with: both), [-2, -3])
        XCTAssertEqual(try deltas(of: scroll(.line, y: 3, x: 2), with: vertical), [2, -3])
        XCTAssertEqual(try deltas(of: scroll(.line, y: 3, x: 2), with: horizontal), [-2, 3])
    }

    func testShiftWheelFollowsTheHorizontalSetting() throws {
        func shifted() throws -> CGEvent {
            let event = try scroll(.line, y: 3)
            event.flags = .maskShift
            return event
        }

        XCTAssertEqual(try deltas(of: shifted(), with: horizontal), [-3, 0])
        XCTAssertEqual(try deltas(of: shifted(), with: vertical), [3, 0])
        XCTAssertEqual(try deltas(of: shifted(), with: both), [-3, 0])
    }

    func testSmoothWheelReversesEveryDeltaWithoutChangingItsSize() throws {
        let event = try scroll(.pixel, y: 3)
        let fixedPoint = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        var inverter = ScrollInverter()
        inverter.settings = both
        inverter.apply(to: event, at: 0)

        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), -1)
        XCTAssertEqual(event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1), -fixedPoint, accuracy: 0.001)
        XCTAssertEqual(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1), -3)
    }

    func testTouchScrollingAndItsUnphasedTailAreLeftAlone() throws {
        var inverter = ScrollInverter()
        inverter.settings = both

        for phase in [CGEventField.scrollWheelEventScrollPhase, .scrollWheelEventMomentumPhase] {
            let event = try scroll(.pixel, y: 3)
            event.setIntegerValueField(phase, value: 2)
            inverter.apply(to: event, at: 10)
            XCTAssertEqual(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1), 3)
        }

        let tail = try scroll(.pixel, y: 3)
        inverter.apply(to: tail, at: 10.5)
        XCTAssertEqual(tail.getDoubleValueField(.scrollWheelEventPointDeltaAxis1), 3)

        let notch = try scroll(.line, y: 3)
        inverter.apply(to: notch, at: 10.5)
        XCTAssertEqual(notch.getIntegerValueField(.scrollWheelEventDeltaAxis1), -3)

        let laterWheel = try scroll(.pixel, y: 3)
        inverter.apply(to: laterWheel, at: 11.5)
        XCTAssertEqual(laterWheel.getDoubleValueField(.scrollWheelEventPointDeltaAxis1), -3)
    }

    func testParsesEveryInvertScrollingValue() throws {
        func parse(_ value: String) throws -> MouseSettings? {
            try MouseSettingsParser.parse(yaml: "mouse:\n  invert-scrolling: \(value)")
        }

        XCTAssertEqual(try parse("on"), both)
        XCTAssertEqual(try parse("true"), both)
        XCTAssertEqual(try parse("off"), .default)
        XCTAssertEqual(try parse("vertical"), vertical)
        XCTAssertEqual(try parse("horizontal"), horizontal)
        XCTAssertThrowsError(try parse("sideways"))
        XCTAssertThrowsError(try MouseSettingsParser.parse(yaml: "mouse:\n  invert-scroll: on"))
        XCTAssertThrowsError(try MouseSettingsParser.parse(yaml: "mouse: on"))
    }

    func testMenuChoiceOverridesConfigButKeepsItsAxes() {
        XCTAssertEqual(vertical.overridden(by: nil), vertical)
        XCTAssertEqual(vertical.overridden(by: true), vertical)
        XCTAssertEqual(vertical.overridden(by: false), .default)
        XCTAssertEqual(MouseSettings.default.overridden(by: true), both)
    }

    func testMouseBlockAloneIsAValidConfigEvenWhenOff() throws {
        for (value, expected) in [("on", both), ("off", .default)] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).yaml")
            try "mouse:\n  invert-scrolling: \(value)\n".write(to: url, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: url) }

            XCTAssertEqual(try ConfigurationLoader.load(from: url).mouse, expected)
        }
    }

    private func scroll(_ units: CGScrollEventUnit, y: Int32, x: Int32 = 0) throws -> CGEvent {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)
        )
        event.flags = []
        return event
    }

    private func deltas(of event: CGEvent, with settings: MouseSettings) throws -> [CGFloat] {
        var inverter = ScrollInverter()
        inverter.settings = settings
        inverter.apply(to: event, at: 0)
        let received = try XCTUnwrap(NSEvent(cgEvent: event))
        return [received.scrollingDeltaX, received.scrollingDeltaY]
    }
}
