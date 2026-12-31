import AppKit
import ShortyCore

@MainActor
final class KeepAwakeDurationView: NSView {
    private static let durations = KeepAwakeDuration.presets

    private let segments = NSSegmentedControl()

    var onPick: ((KeepAwakeDuration?) -> Void)?

    var duration: KeepAwakeDuration? {
        didSet {
            segments.selectedSegment = duration.flatMap(Self.durations.firstIndex(of:)) ?? -1
        }
    }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 220, height: 30))
        autoresizingMask = [.width]

        segments.segmentCount = Self.durations.count
        segments.trackingMode = .selectOne
        segments.segmentDistribution = .fillEqually
        segments.target = self
        segments.action = #selector(pick)
        segments.setAccessibilityLabel("Caffeinate for")

        for (index, duration) in Self.durations.enumerated() {
            segments.setLabel(duration.seconds.map { "\(Int($0) / 3600)h" } ?? "∞", forSegment: index)
            segments.setToolTip(duration.spelled ?? "Until turned off", forSegment: index)
        }

        segments.translatesAutoresizingMaskIntoConstraints = false
        addSubview(segments)

        NSLayoutConstraint.activate([
            segments.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 30),
            segments.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            segments.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc
    private func pick() {
        guard Self.durations.indices.contains(segments.selectedSegment) else {
            return
        }

        let picked = Self.durations[segments.selectedSegment]
        onPick?(picked == duration ? nil : picked)
    }
}
