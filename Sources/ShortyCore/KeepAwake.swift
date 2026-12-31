import Foundation

/// Keeps the machine awake while it is on, the way `caffeinate` does.
///
/// This asks Foundation to hold an activity rather than spawning
/// `/usr/bin/caffeinate`: no child process to supervise or leave behind if
/// Shorty quits unexpectedly, and the assertion shows up in `pmset -g
/// assertions` under Shorty's own name.
public final class KeepAwake {
    private let processInfo: ProcessInfo
    private let reason: String
    private var token: NSObjectProtocol?
    private var timer: DispatchSourceTimer?

    public private(set) var duration: KeepAwakeDuration?
    public private(set) var endsAt: Date?

    public var endText: String? {
        endsAt.map {
            $0.formatted(date: $0.timeIntervalSinceNow < 86400 ? .omitted : .abbreviated, time: .shortened)
        }
    }

    public var onExpire: (() -> Void)?

    public init(processInfo: ProcessInfo = .processInfo, reason: String = "Shorty keep awake") {
        self.processInfo = processInfo
        self.reason = reason
    }

    deinit {
        timer?.cancel()
        if let token {
            processInfo.endActivity(token)
        }
    }

    public var isActive: Bool {
        token != nil
    }

    /// Holds off idle system sleep while still letting the display turn off.
    public func start(_ duration: KeepAwakeDuration = .indefinite) {
        self.duration = duration
        schedule(after: duration.seconds)

        guard token == nil else {
            return
        }

        token = processInfo.beginActivity(
            options: [.idleSystemSleepDisabled],
            reason: reason
        )
    }

    public func stop() {
        schedule(after: nil)
        duration = nil

        guard let token else {
            return
        }

        processInfo.endActivity(token)
        self.token = nil
    }

    public func set(_ duration: KeepAwakeDuration?) {
        if let duration {
            start(duration)
        } else {
            stop()
        }
    }

    private func schedule(after seconds: TimeInterval?) {
        timer?.cancel()
        timer = nil
        endsAt = seconds.map { Date(timeIntervalSinceNow: $0) }

        guard let seconds else {
            return
        }

        // Wall time, because a monotonic timer stands still while the Mac sleeps.
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + seconds)
        timer.setEventHandler { [weak self] in
            self?.stop()
            self?.onExpire?()
        }
        timer.resume()
        self.timer = timer
    }
}
