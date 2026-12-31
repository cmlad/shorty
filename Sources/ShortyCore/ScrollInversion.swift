import CoreGraphics
import Foundation

struct ScrollInverter {
    var settings = MouseSettings.default
    private var lastTouchScroll = -TimeInterval.infinity

    mutating func apply(to event: CGEvent, at uptime: TimeInterval) {
        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        if isContinuous, isTouchScroll(event, at: uptime) { return }

        let shiftScrollsSideways = !isContinuous && event.flags.contains(.maskShift)
        if shiftScrollsSideways ? settings.invertsHorizontalScroll : settings.invertsVerticalScroll {
            negate(event, .scrollWheelEventDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventPointDeltaAxis1)
        }
        if settings.invertsHorizontalScroll {
            negate(event, .scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis2)
        }
    }

    private mutating func isTouchScroll(_ event: CGEvent, at uptime: TimeInterval) -> Bool {
        if event.getIntegerValueField(.scrollWheelEventScrollPhase) != 0 ||
            event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0 {
            lastTouchScroll = uptime
        }
        return uptime - lastTouchScroll < 1
    }

    private func negate(_ event: CGEvent, _ line: CGEventField, _ fixedPoint: CGEventField, _ point: CGEventField) {
        let fixedPointDelta = event.getDoubleValueField(fixedPoint)
        let pointDelta = event.getDoubleValueField(point)
        event.setIntegerValueField(line, value: -event.getIntegerValueField(line))
        event.setDoubleValueField(fixedPoint, value: -fixedPointDelta)
        event.setDoubleValueField(point, value: -pointDelta)
    }
}

final class ScrollInversionEventTap {
    private var inverter = ScrollInverter()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    var isRunning: Bool { eventTap != nil }

    deinit { stop() }

    func apply(_ settings: MouseSettings) -> Bool {
        inverter.settings = settings
        guard settings.invertsScroll else {
            stop()
            return true
        }
        return isRunning || start()
    }

    func stop() {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        eventTap = nil
        runLoopSource = nil
    }

    private func start() -> Bool {
        eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.scrollWheel.rawValue),
            callback: { _, type, event, userInfo in
                if let userInfo {
                    Unmanaged<ScrollInversionEventTap>.fromOpaque(userInfo).takeUnretainedValue().handle(type, event)
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        guard let eventTap else { return false }

        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .scrollWheel {
            inverter.apply(to: event, at: ProcessInfo.processInfo.systemUptime)
        } else if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: true)
        }
    }
}
