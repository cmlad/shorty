import Yams

public struct MouseSettings: Equatable, Sendable {
    public static let `default` = MouseSettings()

    var invertsVerticalScroll = false
    var invertsHorizontalScroll = false

    var invertsScroll: Bool {
        invertsVerticalScroll || invertsHorizontalScroll
    }

    func overridden(by menuChoice: Bool?) -> MouseSettings {
        guard let menuChoice, menuChoice != invertsScroll else { return self }
        return MouseSettings(invertsVerticalScroll: menuChoice, invertsHorizontalScroll: menuChoice)
    }
}

struct MouseSettingsError: Error, CustomStringConvertible {
    let description: String
}

enum MouseSettingsParser {
    static func parse(yaml contents: String) throws -> MouseSettings? {
        guard let node = try Yams.compose(yaml: contents)?["mouse"] else { return nil }
        guard let mapping = node.mapping else {
            throw MouseSettingsError(description: "Invalid mouse config: `mouse` must be a mapping of settings.")
        }

        var settings = MouseSettings.default
        for (key, value) in mapping {
            guard key.string == "invert-scrolling" else {
                throw MouseSettingsError(description: "Unknown mouse setting `\(key.string ?? "")`.")
            }

            switch value.string?.lowercased() {
            case "true", "yes", "on", "1":
                settings = MouseSettings(invertsVerticalScroll: true, invertsHorizontalScroll: true)
            case "false", "no", "off", "0":
                settings = .default
            case "vertical":
                settings = MouseSettings(invertsVerticalScroll: true)
            case "horizontal":
                settings = MouseSettings(invertsHorizontalScroll: true)
            default:
                throw MouseSettingsError(description: "`invert-scrolling` must be on, off, vertical, or horizontal.")
            }
        }
        return settings
    }
}
