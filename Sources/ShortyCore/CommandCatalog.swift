import Foundation

/// What picking a command entry does. An entry either runs one of these and
/// the box closes, or it goes somewhere: see `CommandDestination`.
public enum CommandAction: Equatable, Sendable {
    /// Put text on the pasteboard, such as a converted timestamp.
    case copyText(String)
    case moveWindow(WindowMoveCommand)
    /// Stop the machine sleeping, or let it again.
    case setKeepAwake(KeepAwakeDuration?)
    /// Open an app by bundle path, or bring it forward when it is running.
    case openApplication(path: String)
    /// Open a file in whatever usually opens it.
    case openFile(path: String)
    /// Show a file in Finder rather than opening it.
    case revealFile(path: String)
    /// Put a file's path on the pasteboard. Its own case rather than
    /// `copyText`, so reaching for a file still counts as reaching for it.
    case copyFilePath(path: String)
}

/// Where an entry leads. A plain list of entries covers most of it; a view is
/// for the few places a list cannot express, such as the clipboard picker with
/// its previews and paste modes.
public indirect enum CommandDestination: Equatable, Sendable {
    case list([CommandEntry])
    case view(CommandViewKind)
    /// A list that cannot be written down in advance: its rows come from
    /// whatever is typed once it is open.
    case search(CommandSearchKind)
}

public enum CommandSearchKind: Equatable, Sendable {
    case files
    case timeZones
}

public enum CommandViewKind: Equatable, Sendable {
    case clipboard(ClipboardMenuKind)
    case scratchPad
}

/// How much room a row is given.
public enum CommandEntryLayout: Equatable, Sendable {
    /// One line: a title, and a detail beside it.
    case compact
    /// Two lines and a larger icon, for rows where the detail is what tells
    /// one result from another. A file search needs it: half the matches are
    /// called `README.md` and only the path says which is which.
    case detailed
    /// What was asked on the left, the answer on the right, each with a note
    /// beneath it. For the rows that work something out.
    case result
}

public struct CommandEntry: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    /// Result text or a short hint, shown under the title.
    public let detail: String?
    public let action: CommandAction?
    /// Set when picking this goes somewhere instead of running something.
    public let destination: CommandDestination?
    /// Extra words the query can match, beyond the title.
    public let keywords: [String]
    /// Where this entry is in the world, for lists that show a map behind
    /// themselves: the time zones do.
    public let marker: WorldMapMarker?
    /// A file whose icon stands for this entry, such as an app bundle. The
    /// catalog knows nothing about drawing; it only says where to look.
    public let iconPath: String?
    /// An SF Symbol standing for the entry, for rows with no file to take an
    /// icon from.
    public let symbolName: String?
    /// Shown at the end of the title line of a detailed row, where a value
    /// belongs beside the name it answers for.
    public let trailing: String?
    /// The note under `trailing` in a result row; in a detailed row, a tag
    /// before it, such as `Tomorrow` beside a zone's clock.
    public let trailingDetail: String?
    public let layout: CommandEntryLayout
    /// The row its list opens on. Time marks the local zone: the list is
    /// about elsewhere, but you read it from where you are.
    public let opensSelected: Bool
    /// An answer that is only a guess (`e`, `9:15`, `5m`): shown, but it
    /// does not take `return` from a command listed under it.
    public let isTentative: Bool

    public init(
        id: String,
        title: String,
        detail: String? = nil,
        action: CommandAction? = nil,
        destination: CommandDestination? = nil,
        keywords: [String] = [],
        marker: WorldMapMarker? = nil,
        opensSelected: Bool = false,
        iconPath: String? = nil,
        trailing: String? = nil,
        trailingDetail: String? = nil,
        symbolName: String? = nil,
        layout: CommandEntryLayout = .compact,
        isTentative: Bool = false
    ) {
        self.isTentative = isTentative
        self.id = id
        self.title = title
        self.detail = detail
        self.action = action
        self.destination = destination
        self.keywords = keywords
        self.marker = marker
        self.opensSelected = opensSelected
        self.iconPath = iconPath
        self.symbolName = symbolName
        self.trailing = trailing
        self.trailingDetail = trailingDetail
        self.layout = layout
    }

    /// The zone a time row stands for, which it carries as a keyword.
    public var timeZoneIdentifier: String? {
        keywords.first { TimeZone.knownTimeZoneIdentifiers.contains($0) }
    }

    /// Whether picking this takes you somewhere rather than finishing a job.
    public var navigates: Bool {
        destination != nil
    }

    /// The same entry, labelled with the list it was found in.
    func under(_ breadcrumb: String?) -> CommandEntry {
        guard let breadcrumb else {
            return self
        }

        return CommandEntry(
            id: id,
            title: "\(breadcrumb) › \(title)",
            detail: detail,
            action: action,
            destination: destination,
            keywords: keywords,
            marker: marker,
            opensSelected: opensSelected,
            iconPath: iconPath,
            trailing: trailing,
            trailingDetail: trailingDetail,
            symbolName: symbolName,
            layout: layout
        )
    }
}

/// Everything the command box can offer: what it worked out from the typed
/// text, then the actions Shorty can run that match it. With an empty query it
/// lists the actions, so the box is browsable instead of guesswork.
///
/// An answer never replaces the commands: a guess that reads `e` as Euler's
/// number still leaves `Caffeinate` one arrow press away.
public enum CommandCatalog {
    public static func rootEntries(
        query: String,
        now: Date = Date(),
        localTimeZone: TimeZone = .current,
        locale: Locale = .current,
        settings: CommandBoxSettings = .default,
        historyCount: Int = 0,
        snippetGroups: [SnippetGroup] = [],
        keepAwake: KeepAwakeDuration? = nil,
        screenCount: Int = 1,
        windowHotKeys: [WindowMoveBinding: KeyCombo] = [:],
        applications: [InstalledApplication] = [],
        applicationOpens: [String: Int] = [:]
    ) -> [CommandEntry] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let actions = actionEntries(
            now: now,
            localTimeZone: localTimeZone,
            settings: settings,
            historyCount: historyCount,
            snippetGroups: snippetGroups,
            keepAwake: keepAwake,
            screenCount: screenCount,
            windowHotKeys: windowHotKeys,
            applications: applications,
            applicationOpens: applicationOpens
        ) + (normalizedQuery.isEmpty ? [] : KeepAwakeDuration.presets.compactMap(timedKeepAwakeEntry))

        if let entry = KeepAwakeDuration.typed(in: normalizedQuery).flatMap(timedKeepAwakeEntry) {
            return [entry]
        }

        return answerEntries(
            query: normalizedQuery,
            now: now,
            localTimeZone: localTimeZone,
            locale: locale
        )
            + cappingApplications(matching(actions, query: normalizedQuery))
    }

    /// A machine holds hundreds of apps and a loose query matches dozens of
    /// them. Only the best few are kept, so the commands are never buried
    /// under a list of apps.
    private static let maximumApplicationMatches = 10

    private static func cappingApplications(_ entries: [CommandEntry]) -> [CommandEntry] {
        var seen = 0

        return entries.filter { entry in
            guard entry.id.hasPrefix("app.") else {
                return true
            }

            seen += 1

            return seen <= maximumApplicationMatches
        }
    }

    /// The entries a list destination holds, filtered by what was typed.
    public static func entries(in list: [CommandEntry], query: String) -> [CommandEntry] {
        matching(list, query: query.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// What the typed text works out to, as rows that read like a sum.
    private static func answerEntries(
        query: String,
        now: Date,
        localTimeZone: TimeZone,
        locale: Locale
    ) -> [CommandEntry] {
        AnswerEngine.answers(for: query, now: now, localTimeZone: localTimeZone, locale: locale)
            .enumerated()
            .map { index, answer in
                CommandEntry(
                    id: "answer.\(index).\(answer.kind.rawValue)",
                    title: answer.question,
                    detail: answer.questionDetail,
                    action: .copyText(answer.copyText),
                    trailing: answer.value,
                    trailingDetail: answer.valueDetail,
                    layout: .result,
                    isTentative: answer.confidence <= tentativeConfidence
                )
            }
    }

    /// Answers this unsure are guesses: a constant, a clock or a bare `m`
    /// alone, each as often the start of a search.
    static let tentativeConfidence = 50

    /// The row `return` acts on as you type: the first, unless it is a
    /// guess with a command under it. `e` shows Euler's number, and `return`
    /// still opens what `e` was the start of.
    public static func typedSelection(in entries: [CommandEntry]) -> Int {
        guard entries.first?.isTentative == true,
              let command = entries.firstIndex(where: { $0.layout != .result }) else {
            return 0
        }

        return command
    }

    private static func actionEntries(
        now: Date,
        localTimeZone: TimeZone,
        settings: CommandBoxSettings,
        historyCount: Int,
        snippetGroups: [SnippetGroup],
        keepAwake: KeepAwakeDuration?,
        screenCount: Int,
        windowHotKeys: [WindowMoveBinding: KeyCombo],
        applications: [InstalledApplication] = [],
        applicationOpens: [String: Int] = [:]
    ) -> [CommandEntry] {
        [
            CommandEntry(
                id: "applications",
                title: "Applications",
                detail: applications.isEmpty ? "None found" : "\(applications.count) installed",
                destination: .list(applicationEntries(applications, opens: applicationOpens)),
                keywords: ["app", "apps", "open", "launch", "run"],
                symbolName: "square.grid.2x2"
            ),
            CommandEntry(
                id: "files",
                title: "Files",
                detail: "Search home folder",
                destination: .search(.files),
                keywords: ["file", "find", "spotlight", "document", "folder", "open"],
                symbolName: "folder"
            ),
            CommandEntry(
                id: "clipboard.history",
                title: "Clipboard History",
                detail: historyCount == 0 ? "Nothing copied yet" : "\(historyCount) entries",
                destination: .view(.clipboard(.combined)),
                keywords: ["paste", "copy", "clipboard", "snippet"],
                symbolName: "doc.on.clipboard"
            ),
            CommandEntry(
                id: "scratch-pad",
                title: "Scratch Pad",
                detail: "Plain-text draft",
                destination: .view(.scratchPad),
                keywords: ["scratch", "edit", "draft", "note", "text", "format", "pad"],
                symbolName: "square.and.pencil"
            ),
            CommandEntry(
                id: "time",
                title: "Time",
                detail: "World clocks",
                destination: .search(.timeZones),
                keywords: ["clock", "timezone", "zone"],
                symbolName: "clock"
            ),
            CommandEntry(
                id: "window",
                title: "Window",
                detail: "Arrange focused window",
                destination: .list(windowEntries(screenCount: screenCount, hotKeys: windowHotKeys)),
                keywords: ["layout", "position", "arrange"],
                symbolName: "macwindow"
            ),
            CommandEntry(
                id: "keep-awake",
                title: "Caffeinate",
                detail: keepAwake == nil ? "Keep the Mac awake" : "Let the Mac sleep",
                action: .setKeepAwake(keepAwake == nil ? .indefinite : nil),
                keywords: ["caffeine", "caffeinate", "decaffeinate", "keep", "sleep", "awake", "insomnia", "screensaver"],
                symbolName: keepAwake == nil ? "cup.and.saucer" : "cup.and.saucer.fill"
            ),
        ]
    }

    private static func timedKeepAwakeEntry(_ duration: KeepAwakeDuration) -> CommandEntry? {
        duration.spelled.map { spelled in
            CommandEntry(
                id: "keep-awake.\(spelled)",
                title: "Caffeinate for \(spelled)",
                detail: "Keep the Mac awake",
                action: .setKeepAwake(duration),
                symbolName: "cup.and.saucer"
            )
        }
    }

    /// One row per app, labelled with where it was found so two apps of the
    /// same name can be told apart.
    private static func applicationEntries(
        _ applications: [InstalledApplication],
        opens: [String: Int] = [:]
    ) -> [CommandEntry] {
        // The ones you open, most used first; everything else keeps its
        // alphabetical place underneath.
        let ordered = applications.sorted { left, right in
            let leftOpens = opens[left.path] ?? 0
            let rightOpens = opens[right.path] ?? 0

            return leftOpens == rightOpens
                ? left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
                : leftOpens > rightOpens
        }

        return ordered.map { application in
            CommandEntry(
                id: application.id,
                title: application.name,
                detail: application.directoryName,
                action: .openApplication(path: application.path),
                keywords: [application.directoryName] + application.aliases,
                iconPath: application.path
            )
        }
    }

    /// One row per file, labelled with the folder it sits in.
    public static func fileEntries(_ hits: [FileHit]) -> [CommandEntry] {
        hits.map { hit in
            CommandEntry(
                id: hit.id,
                title: hit.name,
                detail: hit.displayPath,
                action: .openFile(path: hit.path),
                iconPath: hit.path,
                layout: .detailed
            )
        }
    }

    /// Maximize first, as the one most often wanted, then the halves,
    /// corners and centre, then the monitor moves, and the undo last. The
    /// monitor moves are left out with a single display, where they can only
    /// report that there is nowhere to go.
    ///
    /// Each row draws where the window will end up, and shows its hotkey when
    /// one is bound.
    private static func windowEntries(
        screenCount: Int,
        hotKeys: [WindowMoveBinding: KeyCombo]
    ) -> [CommandEntry] {
        func entry(
            _ id: String,
            _ title: String,
            _ command: WindowMoveCommand,
            _ symbolName: String,
            _ extraKeywords: [String]
        ) -> CommandEntry {
            let binding = WindowMoveBinding.allCases.first { $0.command == command }
            return CommandEntry(
                id: "window.\(id)",
                title: title,
                detail: binding.flatMap { hotKeys[$0] }?.displayString,
                action: .moveWindow(command),
                keywords: ["window", "move"] + extraKeywords,
                symbolName: symbolName
            )
        }

        var entries = [
            entry("maximize", "Maximize", .maximize, "rectangle.inset.filled", ["full", "fill"]),
            entry(
                "almost-maximize",
                "Almost Maximize",
                .almostMaximize,
                "rectangle.center.inset.filled",
                ["nearly", "centre", "center", "big"]
            ),
            entry(
                "larger",
                "Make Larger",
                .resize(WindowGeometryPlanner.resizeStep),
                "plus.rectangle",
                ["bigger", "grow", "expand", "wider"]
            ),
            entry(
                "smaller",
                "Make Smaller",
                .resize(-WindowGeometryPlanner.resizeStep),
                "minus.rectangle",
                ["shrink", "reduce", "narrower"]
            ),
            entry("left-half", "Left Half", .cycleHalf(.left), "rectangle.lefthalf.inset.filled", ["half", "split"]),
            entry("right-half", "Right Half", .cycleHalf(.right), "rectangle.righthalf.inset.filled", ["half", "split"]),
            entry("top-half", "Top Half", .cycleHalf(.up), "rectangle.tophalf.inset.filled", ["half", "split", "upper"]),
            entry(
                "bottom-half",
                "Bottom Half",
                .cycleHalf(.down),
                "rectangle.bottomhalf.inset.filled",
                ["half", "split", "lower"]
            ),
            entry("top-left", "Top Left Quarter", .corner(.topLeft), "rectangle.inset.topleft.filled", ["quarter", "corner"]),
            entry("top-right", "Top Right Quarter", .corner(.topRight), "rectangle.inset.topright.filled", ["quarter", "corner"]),
            entry(
                "bottom-left",
                "Bottom Left Quarter",
                .corner(.bottomLeft),
                "rectangle.inset.bottomleft.filled",
                ["quarter", "corner"]
            ),
            entry(
                "bottom-right",
                "Bottom Right Quarter",
                .corner(.bottomRight),
                "rectangle.inset.bottomright.filled",
                ["quarter", "corner"]
            ),
            entry("center", "Center", .center, "viewfinder", ["centre", "middle", "third"]),
        ]

        if screenCount > 1 {
            entries.append(
                entry(
                    "left-monitor",
                    "Left Monitor",
                    .moveToMonitor(.left),
                    "rectangle.lefthalf.inset.filled.arrow.left",
                    ["display", "screen", "monitor"]
                )
            )
            entries.append(
                entry(
                    "right-monitor",
                    "Right Monitor",
                    .moveToMonitor(.right),
                    "rectangle.righthalf.inset.filled.arrow.right",
                    ["display", "screen", "monitor"]
                )
            )
        }

        entries.append(
            entry(
                "cascade",
                "Cascade Windows",
                .cascade(.space),
                "square.stack.3d.down.right",
                ["stack", "arrange", "tile", "all", "desktop", "space", "overlap"]
            )
        )
        entries.append(
            entry(
                "cascade-app",
                "Cascade App Windows",
                .cascade(.application),
                "macwindow.on.rectangle",
                ["stack", "arrange", "app", "same", "application"]
            )
        )
        // Edge to edge, unlike the inset halves: full screen leaves no margin.
        entries.append(
            entry(
                "full-screen",
                "Full Screen",
                .fullScreen(.entire),
                "arrow.up.left.and.arrow.down.right",
                ["fullscreen", "entire", "whole", "exit"]
            )
        )
        entries.append(
            entry(
                "full-screen-left",
                "Full Screen Left",
                .fullScreen(.left),
                "rectangle.lefthalf.filled",
                ["fullscreen", "tile", "split", "side"]
            )
        )
        entries.append(
            entry(
                "full-screen-right",
                "Full Screen Right",
                .fullScreen(.right),
                "rectangle.righthalf.filled",
                ["fullscreen", "tile", "split", "side"]
            )
        )
        entries.append(
            entry("restore", "Restore", .restore, "arrow.uturn.backward", ["undo", "revert", "back", "original"])
        )

        return entries
    }

    /// Local and UTC always; anything else comes from the config.
    /// The zone rows for what was typed inside Time.
    ///
    /// Empty, it is the list you configured. Typing searches every zone on
    /// earth and ranks the two together, so a city you keep on the list wins
    /// over the same city found by search, and anywhere else is a word away.
    public static func timeZoneEntries(
        query: String,
        now: Date = Date(),
        localTimeZone: TimeZone = .current,
        settings: CommandBoxSettings = .default
    ) -> [CommandEntry] {
        let configured = timeEntries(now: now, localTimeZone: localTimeZone, settings: settings)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            return configured
        }

        let known = Set(configured.compactMap(\.timeZoneIdentifier))
        let found = TimeZoneDirectory.search(trimmed)
            .filter { !known.contains($0.timeZone.identifier) }
            .map { foundZoneEntry($0, now: now, localTimeZone: localTimeZone) }

        return rankedByMatch(matching(configured, query: trimmed) + found, query: trimmed)
    }

    /// Found zones say where they are, since a city alone leaves `Cordoba` in
    /// Spain and `Cordoba` in Argentina looking identical.
    private static func foundZoneEntry(_ match: TimeZoneMatch, now: Date, localTimeZone: TimeZone) -> CommandEntry {
        let text = ZoneClock.currentTime(in: match.timeZone, now: now)
        let place = placeLabel(for: match.timeZone, now: now, titled: match.city)

        return CommandEntry(
            id: "time.found.\(match.timeZone.identifier)",
            title: match.city,
            detail: place,
            action: .copyText(text),
            keywords: [match.timeZone.identifier, match.country].compactMap { $0 },
            marker: TimeZoneLocations.marker(for: match.timeZone, at: now),
            trailing: ZoneClock.clockFace(now, in: match.timeZone),
            trailingDetail: ZoneClock.dayLabel(now, in: match.timeZone, localTimeZone: localTimeZone),
            layout: .detailed
        )
    }

    /// Where a zone is and how far from UTC, which is what tells two rows
    /// with similar names apart. A configured row is labelled whatever its
    /// owner called it, so the city is named here when it differs.
    /// Everything a zone can be found by: its identifier, its city and its
    /// country.
    private static func searchTerms(for timeZone: TimeZone) -> [String] {
        [
            timeZone.identifier,
            timeZone.identifier.replacingOccurrences(of: "_", with: " "),
            TimeZoneResolver.cityLabel(for: timeZone),
            TimeZoneDirectory.countryName(for: timeZone.identifier),
        ].compactMap { $0 }
    }

    private static func placeLabel(for timeZone: TimeZone, now: Date, titled title: String) -> String {
        let offset = ZoneClock.utcOffsetLabel(of: timeZone, at: now)
        let city = TimeZoneResolver.cityLabel(for: timeZone)
        let country = TimeZoneDirectory.countryName(for: timeZone.identifier)
        // The city is named only when the row is not already called that:
        // `San Francisco` is a label for the Los Angeles zone, while a found
        // `Rome` would only repeat itself.
        let place = (city == title || city == country) ? nil : city

        return [place, country, offset].compactMap { $0 }.joined(separator: " · ")
    }

    private static func rankedByMatch(_ entries: [CommandEntry], query: String) -> [CommandEntry] {
        entries
            .map { entry in
                (entry, FuzzyMatcher.bestScore(query, in: [entry.title] + entry.keywords) ?? 0)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    private static func timeEntries(
        now: Date,
        localTimeZone: TimeZone,
        settings: CommandBoxSettings
    ) -> [CommandEntry] {
        // A configured list replaces the defaults rather than extending them,
        // so its order is the order shown.
        let zones = settings.timeZones.isEmpty
            ? [
                // Named after the zone's city, falling back for `GMT` and the like.
                CommandTimeZone(
                    label: TimeZoneResolver.cityLabel(for: localTimeZone) ?? "Local",
                    timeZone: localTimeZone
                ),
                CommandTimeZone(label: "UTC", timeZone: TimeZone(secondsFromGMT: 0)!),
            ]
            : settings.timeZones

        // Shown in the order the config lists them, and in the same shape as
        // a zone the search finds: one list, one kind of row.
        return zones.map { zone in
            let text = ZoneClock.currentTime(in: zone.timeZone, now: now)

            return CommandEntry(
                id: "time.\(zone.label)",
                title: zone.label,
                detail: placeLabel(for: zone.timeZone, now: now, titled: zone.label),
                action: .copyText(text),
                // Findable by where it is, not only by what it was called:
                // a row labelled `Turkey` is still Istanbul in Türkiye, and
                // `San Francisco` is still the Los Angeles zone.
                keywords: searchTerms(for: zone.timeZone),
                marker: TimeZoneLocations.marker(for: zone.timeZone, at: now),
                opensSelected: zone.timeZone.identifier == localTimeZone.identifier,
                // The date is the one you are in nearly always, so the row
                // names the day only when it is not.
                trailing: ZoneClock.clockFace(now, in: zone.timeZone),
                trailingDetail: ZoneClock.dayLabel(now, in: zone.timeZone, localTimeZone: localTimeZone),
                layout: .detailed
            )
        }
    }

    /// Searching reaches into lists, so `san francisco` finds the zone without
    /// opening Time first. A match found inside carries where it came from, so
    /// the result reads `Time › San Francisco`.
    private static func matching(
        _ entries: [CommandEntry],
        query: String,
        breadcrumb: String? = nil
    ) -> [CommandEntry] {
        guard !query.isEmpty else {
            return entries
        }

        var results: [(entry: CommandEntry, score: Int)] = []

        for entry in entries {
            if let score = FuzzyMatcher.bestScore(query, in: [entry.title] + entry.keywords) {
                results.append((entry.under(breadcrumb), score))
            }

            // A list is searched whether or not it matches itself: `act`
            // loosely matches `Applications` yet means Activity Monitor inside
            // it. A view cannot be searched from here: its contents are not
            // in the catalog.
            guard case let .list(children)? = entry.destination else {
                continue
            }

            let nested = matching(
                children,
                query: query,
                breadcrumb: breadcrumb.map { "\($0) › \(entry.title)" } ?? entry.title
            )

            // Found one level down, so rank it below an equally good match at
            // this level.
            for child in nested {
                let score = FuzzyMatcher.bestScore(query, in: [child.title] + child.keywords) ?? 0
                results.append((child, score - Self.nestedPenalty))
            }
        }

        // Best match first, and ties keep the order the catalog listed them in.
        return results
            .enumerated()
            .sorted { left, right in
                left.element.score == right.element.score
                    ? left.offset < right.offset
                    : left.element.score > right.element.score
            }
            .map(\.element.entry)
    }

    private static let nestedPenalty = 30
}
