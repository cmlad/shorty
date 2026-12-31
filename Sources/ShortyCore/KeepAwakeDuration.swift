import Foundation

public enum KeepAwakeDuration: Equatable, Sendable {
    case indefinite
    case limited(seconds: Int)

    public static let presets: [KeepAwakeDuration] = [
        .limited(seconds: 3600),
        .limited(seconds: 4 * 3600),
        .limited(seconds: 8 * 3600),
        .indefinite,
    ]

    public var seconds: TimeInterval? {
        switch self {
        case .indefinite: nil
        case let .limited(seconds): TimeInterval(seconds)
        }
    }

    public var spelled: String? {
        seconds.map { DurationText.spelled(seconds: $0, useDays: $0 >= 86400) }
    }

    private static let maximumSeconds: Double = 30 * 86400

    static func typed(in query: String) -> KeepAwakeDuration? {
        var words = query.lowercased().split(whereSeparator: \.isWhitespace)[...]

        if let first = words.first, first == "keep" || first == "stay" {
            words = words.dropFirst()
        }

        guard let command = words.popFirst(), command.count >= 3,
              ["caffeinate", "caffeine", "awake"].contains(where: { $0.hasPrefix(command) }) else {
            return nil
        }

        if words.first == "for" {
            words = words.dropFirst()
        }

        let text = words.joined(separator: " ")

        guard let tokens = ExpressionTokenizer.tokens(text) else {
            return nil
        }

        let format = MomentFormat(now: Date(), localZone: .gmt, locale: Locale(identifier: "en_US_POSIX"))
        var parser = ExpressionParser(
            tokens: tokens,
            context: ExpressionContext(text: text, format: format),
            choices: ExpressionChoices(momentClocks: [])
        )

        guard let literal = parser.durationLiteral(), parser.atEnd, literal.months == 0 else {
            return nil
        }

        let total = Double(literal.days) * 86400 + literal.seconds

        guard total >= 1, total <= maximumSeconds else {
            return nil
        }

        return .limited(seconds: Int(total.rounded()))
    }
}
