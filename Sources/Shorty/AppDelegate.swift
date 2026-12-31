import AppKit
import Carbon
import ServiceManagement
import ShortyCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller: ShortyController

    private var statusItem: NSStatusItem?
    private var windowsWindow: NSWindow?
    private weak var windowsTextView: NSTextView?
    private let menu = NSMenu()
    private let issueMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let stateMenuItem = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private let pathMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let shortcutsHeaderItem = NSMenuItem(title: "Shortcuts", action: nil, keyEquivalent: "")
    private let emptyShortcutsItem = NSMenuItem(title: "No shortcuts loaded", action: nil, keyEquivalent: "")
    private let keepAwakeItem = NSMenuItem(title: "Caffeinate", action: nil, keyEquivalent: "")
    private let keepAwakeDurationView = KeepAwakeDurationView()
    private let invertScrollingItem = NSMenuItem(title: "Invert Mouse Scrolling", action: nil, keyEquivalent: "")
    private let launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: nil, keyEquivalent: "")
    private var dynamicShortcutItems: [NSMenuItem] = []
    let box = ShortyBoxController()
    private lazy var clipboardPickerPanel = ClipboardPickerPanelController(box: box)
    private lazy var scratchPadPanel: ScratchPadPanelController = {
        let panel = ScratchPadPanelController(box: box)
        panel.copyHandler = { text in
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }

        return panel
    }()
    private let applicationIndex = ApplicationIndex()
    private let recentFiles = RecentFileStore()
    private let recentApps = RecentAppStore()
    private lazy var commandPalettePanel = CommandPalettePanelController(box: box)
    private let windowSwitcherPanel = WindowSwitcherPanelController()
    private var historyRefreshScheduled = false

    init(controller: ShortyController) {
        self.controller = controller
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupStatusItem()
        controller.statusHandler = { [weak self] message in
            DispatchQueue.main.async {
                self?.updateStatus(message)
                self?.updateConfigIssue()
                self?.reloadShortcutItems()
            }
        }
        controller.clipboardMenuHandler = { [weak self] kind in
            DispatchQueue.main.async {
                MissionControl.performWhenClear { self?.handleClipboardMenuHotKey(kind) }
            }
        }
        controller.textCommandHandler = { [weak self] in
            DispatchQueue.main.async {
                MissionControl.performWhenClear { self?.showCommandPalette() }
            }
        }
        controller.scratchPadHandler = { [weak self] in
            DispatchQueue.main.async {
                MissionControl.performWhenClear { self?.showScratchPad() }
            }
        }
        commandPalettePanel.pickerRequestHandler = { [weak self] kind, palette in
            self?.showCommandInsertionPicker(kind, for: palette)
        }
        controller.commandBoxSettingsHandler = { [weak self] settings in
            DispatchQueue.main.async {
                self?.commandPalettePanel.settings = settings
            }
        }
        commandPalettePanel.viewPresenter = { [weak self] kind in
            guard let self else {
                return false
            }

            switch kind {
            case let .clipboard(menuKind):
                box.push(clipboardPickerPanel) {
                    self.prepareClipboardPicker(menuKind)
                }
                return true

            case .scratchPad:
                box.push(scratchPadPanel)
                return true
            }
        }
        commandPalettePanel.actionHandler = { [weak self] action in
            DispatchQueue.main.async {
                self?.performCommandAction(action)
            }
        }
        controller.windowSwitcherHandler = { [weak self] update in
            DispatchQueue.main.async {
                self?.handleWindowSwitcherUpdate(update)
            }
        }
        controller.permissionRequestHandler = { [weak self] pane in
            DispatchQueue.main.async {
                self?.openPermissionSettings(pane)
            }
        }
        clipboardPickerPanel.onSendToScratchPad = { [weak self] text in
            self?.sendToScratchPad(text)
        }
        NotificationCenter.default.addObserver(
            forName: ClipboardHistoryStore.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleHistoryRefresh()
            }
        }

        controller.start()
        reloadShortcutItems()
        enableLaunchAtLoginOnFirstRun()
    }

    func applicationWillTerminate(_ notification: Notification) {
        box.closeAll()
        controller.stop()
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)
        NSApp.mainMenu = mainMenu
    }

    private static let statusItemAutosaveName: NSStatusItem.AutosaveName = "ShortyStatusItem"

    private func setupStatusItem() {
        let preferredPositionKey = "NSStatusItem Preferred Position \(Self.statusItemAutosaveName)"
        if UserDefaults.standard.object(forKey: preferredPositionKey) == nil {
            // Undocumented AppKit hint: 0 places the item at the rightmost
            // third-party slot (next to Control Center), last to be clipped
            // when the menu bar overflows, while preserving manual ⌘-drags.
            UserDefaults.standard.set(0.0, forKey: preferredPositionKey)
        }

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = Self.statusItemAutosaveName
        statusItem.behavior = []
        statusItem.isVisible = true
        self.statusItem = statusItem
        if let button = statusItem.button {
            button.toolTip = "Shorty"
            button.imagePosition = .imageOnly
        }

        updateStatusIcon()

        issueMenuItem.action = #selector(revealConfig)
        issueMenuItem.target = self
        issueMenuItem.image = NSImage(
            systemSymbolName: "exclamationmark.triangle.fill",
            accessibilityDescription: "Config error"
        )?.withSymbolConfiguration(.init(paletteColors: [.systemYellow]))
        issueMenuItem.isHidden = true

        stateMenuItem.isEnabled = false
        pathMenuItem.isEnabled = false
        pathMenuItem.title = Self.menuLine(controller.options.configURL.path)
        pathMenuItem.toolTip = controller.options.configURL.path
        shortcutsHeaderItem.isEnabled = false
        emptyShortcutsItem.isEnabled = false

        if ShortyChannel.isDev {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let devItem = NSMenuItem(title: "Shorty Dev \(version)", action: nil, keyEquivalent: "")
            devItem.isEnabled = false
            menu.addItem(devItem)
        }
        menu.addItem(issueMenuItem)
        menu.addItem(stateMenuItem)
        menu.addItem(pathMenuItem)
        menu.addItem(.separator())
        menu.addItem(shortcutsHeaderItem)
        menu.addItem(emptyShortcutsItem)
        menu.addItem(.separator())

        keepAwakeItem.action = #selector(toggleKeepAwake)
        keepAwakeItem.target = self
        menu.addItem(keepAwakeItem)

        keepAwakeDurationView.onPick = { [weak self] duration in
            self?.setKeepAwake(duration)
        }
        let durationItem = NSMenuItem()
        durationItem.view = keepAwakeDurationView
        menu.addItem(durationItem)
        menu.addItem(.separator())

        let windowsItem = NSMenuItem(
            title: "Show Windows",
            action: #selector(showWindows),
            keyEquivalent: "w"
        )
        windowsItem.target = self
        menu.addItem(windowsItem)
        menu.addItem(.separator())

        let reloadItem = NSMenuItem(
            title: "Reload Config",
            action: #selector(reloadConfig),
            keyEquivalent: "r"
        )
        reloadItem.target = self
        menu.addItem(reloadItem)

        let revealItem = NSMenuItem(
            title: "Reveal Config",
            action: #selector(revealConfig),
            keyEquivalent: ""
        )
        revealItem.target = self
        menu.addItem(revealItem)

        menu.addItem(.separator())

        invertScrollingItem.action = #selector(toggleMouseScrollInversion)
        invertScrollingItem.target = self
        menu.addItem(invertScrollingItem)

        launchAtLoginItem.action = #selector(toggleLaunchAtLogin)
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)
        updateLaunchAtLoginItem()

        let accessibilityItem = NSMenuItem(
            title: "Open Accessibility Settings",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        accessibilityItem.target = self
        menu.addItem(accessibilityItem)

        if ShortyChannel.isDev, ShortyChannel.releaseAppURL != nil {
            let switchItem = NSMenuItem(
                title: "Switch to Shorty",
                action: #selector(switchToRelease),
                keyEquivalent: ""
            )
            switchItem.target = self
            menu.addItem(switchItem)
        }

        let quitItem = NSMenuItem(
            title: "Quit",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        menu.delegate = self
        statusItem.menu = menu
    }

    private func updateStatus(_ message: String) {
        // The full text goes in the tooltip: a status line long enough to
        // mention a path stretches the whole menu to match.
        stateMenuItem.title = Self.menuLine(message)
        stateMenuItem.toolTip = message
        statusItem?.button?.toolTip = message
    }

    /// Shows why the config failed to load, both as a badge on the menu bar
    /// cup and as a line at the top of the menu that opens the config.
    private func updateConfigIssue() {
        let issue = controller.configIssue
        issueMenuItem.isHidden = issue == nil

        if let issue {
            let line = "Config error: \(issue)"
            issueMenuItem.title = Self.menuLine(line)
            issueMenuItem.toolTip = "\(line)\nClick to reveal the config."
            statusItem?.button?.toolTip = line
        }

        updateStatusIcon()
    }

    /// Keeps a menu line short enough that it does not set the menu's width,
    /// shortening the home folder and dropping the middle of what is left,
    /// where the ends carry the meaning.
    static func menuLine(_ text: String, limit: Int = 44) -> String {
        let shortened = (text as NSString).abbreviatingWithTildeInPath

        guard shortened.count > limit else {
            return shortened
        }

        let ellipsis = "…"
        let keep = limit - ellipsis.count
        let leading = shortened.prefix(keep - keep / 2)
        let trailing = shortened.suffix(keep / 2)

        return "\(leading)\(ellipsis)\(trailing)"
    }

    private func reloadShortcutItems() {
        for item in dynamicShortcutItems {
            menu.removeItem(item)
        }

        dynamicShortcutItems.removeAll()

        let summaries = controller.shortcutSummaries()

        if summaries.isEmpty {
            emptyShortcutsItem.isHidden = false
            return
        }

        emptyShortcutsItem.isHidden = true

        guard let insertionIndex = menu.items.firstIndex(of: emptyShortcutsItem) else {
            return
        }

        for (offset, summary) in summaries.enumerated() {
            let item = NSMenuItem(title: Self.menuLine(summary), action: nil, keyEquivalent: "")
            item.toolTip = summary
            item.isEnabled = false
            dynamicShortcutItems.append(item)
            menu.insertItem(item, at: insertionIndex + offset)
        }
    }

    @objc
    private func reloadConfig() {
        controller.reloadConfig(reason: "manual reload")
    }

    @objc
    private func revealConfig() {
        let configURL = controller.options.configURL
        let fileManager = FileManager.default

        if fileManager.fileExists(atPath: configURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([configURL])
        } else {
            let directoryURL = configURL.deletingLastPathComponent()
            try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            NSWorkspace.shared.open(directoryURL)
        }
    }

    @objc
    private func openAccessibilitySettings() {
        openPermissionSettings(.accessibility)
    }

    private func openPermissionSettings(_ pane: ShortyPermissionPane) {
        let urlString: String
        switch pane {
        case .accessibility:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }

        guard let url = URL(string: urlString) else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    private func performCommandAction(_ action: CommandAction) {
        controller.noteCommandBoxAction(String(describing: action))

        switch action {
        case let .copyText(text):
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)

        case let .moveWindow(command):
            controller.performWindowMove(command)

        case let .openFile(path):
            recentFiles.record(path)
            NSWorkspace.shared.open(URL(fileURLWithPath: path))

        case let .revealFile(path):
            recentFiles.record(path)
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])

        case let .copyFilePath(path):
            recentFiles.record(path)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(path, forType: .string)

        case let .openApplication(path):
            recentApps.record(path)
            // Through `NSWorkspace`, so an app already running is brought
            // forward instead of started a second time.
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: path),
                configuration: NSWorkspace.OpenConfiguration()
            )

        case let .setKeepAwake(duration):
            setKeepAwake(duration)
        }
    }

    @objc
    private func toggleKeepAwake() {
        setKeepAwake(controller.keepAwakeDuration == nil ? .indefinite : nil)
    }

    private func setKeepAwake(_ duration: KeepAwakeDuration?) {
        controller.setKeepAwake(duration)
        updateStatusIcon()
    }

    @objc
    private func toggleMouseScrollInversion() {
        controller.toggleMouseScrollInversion()
    }

    func menuWillOpen(_ menu: NSMenu) {
        invertScrollingItem.state = controller.isMouseScrollInverted ? .on : .off
        updateLaunchAtLoginItem()
    }

    private func updateLaunchAtLoginItem() {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            launchAtLoginItem.isEnabled = false
            launchAtLoginItem.state = .off
            launchAtLoginItem.toolTip = "Available when running as Shorty.app"
            return
        }

        let status = SMAppService.mainApp.status
        launchAtLoginItem.isEnabled = true
        launchAtLoginItem.state = status == .enabled ? .on : .off
        launchAtLoginItem.toolTip = status == .requiresApproval
            ? "Needs approval in System Settings > General > Login Items"
            : nil
    }

    /// Turns Launch at Login on the first time the app runs, so a coworker who
    /// installs Shorty keeps it after a restart. Runs once; turning it off in
    /// the menu sticks. Not for Shorty Dev, so the Mac always starts the
    /// release at login.
    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didEnableLaunchAtLoginOnFirstRun"
        guard Bundle.main.bundleURL.pathExtension == "app",
              !ShortyChannel.isDev,
              !UserDefaults.standard.bool(forKey: key) else {
            return
        }

        UserDefaults.standard.set(true, forKey: key)
        do {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } catch {
            Console().error("Launch at Login on first run failed: \(error.localizedDescription)")
        }
        updateLaunchAtLoginItem()
    }

    @objc
    private func toggleLaunchAtLogin() {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            return
        }

        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
                if service.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
        } catch {
            Console().error("Launch at Login toggle failed: \(error.localizedDescription)")
            updateStatus("Launch at Login failed: \(error.localizedDescription)")
        }

        updateLaunchAtLoginItem()
    }

    /// The menu bar cup fills while sleep is held off and empties when it is
    /// not, which says the same thing as the tick in the menu below it. A
    /// config that failed to load adds a warning badge on top of either.
    private func updateStatusIcon() {
        let duration = controller.keepAwakeDuration
        let active = duration != nil
        keepAwakeItem.state = active ? .on : .off
        keepAwakeItem.title = controller.keepAwakeEndText.map { "Caffeinate until \($0)" } ?? "Caffeinate"
        keepAwakeDurationView.duration = duration

        guard let button = statusItem?.button else {
            return
        }

        button.image = StatusIcon.cup(filled: active, warning: controller.configIssue != nil)
    }

    private func showCommandPalette() {
        // The command-box hotkey always hides the box when visible, whatever
        // session is showing, preserving any unsubmitted draft.
        if box.isVisible {
            box.suspend()
            return
        }

        if box.resume(session: .commandBox, refresh: { self.refreshResumedStack($0) }) {
            return
        }

        refreshCommandPaletteData(commandPalettePanel)
        commandPalettePanel.show()
    }

    /// Puts `text` on the pad and shows it over whatever asked.
    ///
    /// Added rather than substituted: the pad holds work in progress, and an
    /// entry sent to it should not take the place of what is already there.
    /// Pushed, not opened, so escape goes back to the picker.
    private func sendToScratchPad(_ text: String) {
        box.push(scratchPadPanel) {
            self.scratchPadPanel.append(text)
        }
    }

    /// The pad's own key, unbound unless the config sets one. When the pad
    /// is already on top it suspends it; from anywhere else it resumes or
    /// opens the pad in place. Sending an entry is `cmd+e` in the picker.
    private func showScratchPad() {
        if box.isVisible && box.topRoute == .scratchPad {
            box.suspend()
            return
        }

        if box.resume(session: .scratchPad, refresh: { self.refreshResumedStack($0) }) {
            return
        }

        box.open(session: .scratchPad, content: scratchPadPanel)
    }

    private func handleClipboardMenuHotKey(_ kind: ClipboardMenuKind) {
        if let palette = box.topContent as? CommandPalettePanelController {
            palette.requestNestedPicker(kind)
            return
        }

        if case let .clipboard(activeKind, purpose: .insert) = box.topRoute {
            if activeKind == kind {
                box.pop()
            } else {
                clipboardPickerPanel.switchMode(Self.pickerMode(for: kind))
            }
            return
        }

        let session: ShortyBoxSession = kind == .snippets ? .snippets : .clipboard
        if box.isVisible && box.activeSession == session {
            box.suspend()
            return
        }

        if box.resume(session: session, refresh: { self.refreshResumedStack($0) }) {
            return
        }

        showClipboardPicker(kind)
    }

    private func showCommandInsertionPicker(
        _ kind: ClipboardMenuKind,
        for palette: CommandPalettePanelController
    ) {
        box.push(clipboardPickerPanel) {
            self.clipboardPickerPanel.showsLinkPreviews = self.controller.loadedClipboardSettings.linkPreviewsEnabled
            self.clipboardPickerPanel.show(
                mode: Self.pickerMode(for: kind),
                snippetGroups: self.controller.currentSnippetGroups(),
                closesBoxOnSelect: false,
                onSearch: self.controller.makeClipboardSearchHandler(),
                onSelect: { [weak palette] result, _ in
                    palette?.insertTextFromPicker(Self.text(for: result))
                },
                onCancel: { [weak palette] in
                    palette?.cancelNestedPicker()
                },
                onTogglePin: { [weak self] item in
                    self?.controller.setClipboardItemPinned(!item.isPinned, item: item)
                }
            )
        }
    }

    private func refreshResumedStack(_ stack: [ShortyBoxContent]) {
        for content in stack {
            if let palette = content as? CommandPalettePanelController {
                refreshCommandPaletteData(palette)
            } else if let picker = content as? ClipboardPickerPanelController {
                picker.refresh(
                    snippetGroups: controller.currentSnippetGroups(),
                    showsLinkPreviews: controller.loadedClipboardSettings.linkPreviewsEnabled
                )
            }
        }
    }

    /// Catches the open box up with copies and read pictures that landed
    /// after it opened: the picker's list, and the entry count on the top
    /// level, whether it is showing or waiting under the picker. A burst
    /// becomes one reload, so nothing flickers while pictures already stored
    /// are being read. A hidden box catches up when it comes back.
    private func scheduleHistoryRefresh() {
        guard !historyRefreshScheduled, box.isVisible else {
            return
        }

        historyRefreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else {
                return
            }

            historyRefreshScheduled = false
            refreshResumedStack(box.visibleStack)
        }
    }

    /// Settings reach every list, since Time reads its zones from them. The
    /// root data is only gathered for the top level, the one list that reads it.
    private func refreshCommandPaletteData(_ palette: CommandPalettePanelController) {
        palette.settings = controller.loadedCommandBox

        guard palette.isRoot else {
            return
        }

        palette.rootData = CommandRootData(
            historyCount: controller.clipboardItemCount(),
            keepAwake: controller.keepAwakeDuration,
            windowHotKeys: controller.loadedBindings.windowMoves,
            applications: applicationIndex.current(),
            applicationOpens: recentApps.opens()
        )
    }

    private static func pickerMode(for kind: ClipboardMenuKind) -> ClipboardPickerMode {
        switch kind {
        case .combined:
            return .all
        case .snippets:
            return .snippetsOnly
        }
    }

    private static func text(for result: ClipboardPickerResult) -> String {
        switch result {
        case let .history(item):
            return item.plainText
        case let .snippet(_, snippet):
            return snippet.content
        }
    }

    @objc
    private func showWindows() {
        let window = windowsWindow ?? makeWindowsWindow()
        windowsWindow = window

        refreshWindowsWindow()

        if !window.isVisible {
            window.center()
        }

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc
    private func refreshWindowsWindow() {
        windowsTextView?.string = Self.windowListText(controller.currentWindows())
    }

    private func makeWindowsWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Shorty Windows"
        window.isReleasedWhenClosed = false

        let contentView = NSView()
        contentView.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = contentView

        let refreshButton = NSButton(title: "Refresh", target: self, action: #selector(refreshWindowsWindow))
        refreshButton.bezelStyle = .rounded
        refreshButton.translatesAutoresizingMaskIntoConstraints = false

        let copyButton = NSButton(title: "Copy", target: self, action: #selector(copyWindowsText))
        copyButton.bezelStyle = .rounded
        copyButton.translatesAutoresizingMaskIntoConstraints = false

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 860, height: 520))
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.autoresizingMask = [.width, .height]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = false
        windowsTextView = textView

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.documentView = textView
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(refreshButton)
        contentView.addSubview(copyButton)
        contentView.addSubview(scrollView)

        NSLayoutConstraint.activate([
            refreshButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            refreshButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            copyButton.centerYAnchor.constraint(equalTo: refreshButton.centerYAnchor),
            copyButton.trailingAnchor.constraint(equalTo: refreshButton.leadingAnchor, constant: -8),

            scrollView.topAnchor.constraint(equalTo: refreshButton.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
        ])

        return window
    }

    @objc
    private func copyWindowsText() {
        let text = windowsTextView?.string ?? Self.windowListText(controller.currentWindows())
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func showClipboardPicker(_ kind: ClipboardMenuKind) {
        let session: ShortyBoxSession = kind == .snippets ? .snippets : .clipboard
        box.open(session: session, content: clipboardPickerPanel) {
            self.prepareClipboardPicker(kind)
        }
    }

    /// Fills the picker in without showing it, so either the hotkey or the
    /// command box can decide how it appears.
    private func prepareClipboardPicker(_ kind: ClipboardMenuKind) {
        clipboardPickerPanel.showsLinkPreviews = controller.loadedClipboardSettings.linkPreviewsEnabled
        clipboardPickerPanel.show(
            mode: Self.pickerMode(for: kind),
            snippetGroups: controller.currentSnippetGroups(),
            onSearch: controller.makeClipboardSearchHandler(),
            onSelect: { [weak self] result, activationMode in
                self?.pastePickerResult(
                    result,
                    activationMode: activationMode
                )
            },
            onDelete: { [weak self] item in
                self?.controller.deleteClipboardItem(item)
            },
            onTogglePin: { [weak self] item in
                self?.controller.setClipboardItemPinned(!item.isPinned, item: item)
            }
        )
    }

    private func pastePickerResult(
        _ result: ClipboardPickerResult,
        activationMode: ClipboardPickerActivationMode
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else {
                return
            }

            switch result {
            case let .history(item):
                switch activationMode {
                case .joinedLines:
                    controller.pasteClipboardItemByJoiningTrimmedNonEmptyLines(item)
                case .plainText:
                    controller.pasteClipboardItemAsPlainText(item)
                case .copyOnly:
                    controller.copyClipboardItem(item)
                case .standard:
                    controller.pasteClipboardItem(item)
                }
            case let .snippet(_, snippet):
                if activationMode == .copyOnly {
                    controller.copySnippet(snippet)
                } else {
                    controller.pasteSnippet(snippet)
                }
            }
        }
    }

    private func handleWindowSwitcherUpdate(_ update: WindowSwitcherUpdate) {
        switch update {
        case let .show(snapshot):
            box.suspend()
            windowSwitcherPanel.show(snapshot)
        case let .update(snapshot):
            windowSwitcherPanel.update(snapshot)
        case .hide:
            windowSwitcherPanel.hide()
        }
    }

    private static func truncated(_ value: String, maxLength: Int) -> String {
        let symbol = "..."
        guard maxLength > symbol.count, value.count > maxLength else {
            return value
        }

        let endIndex = value.index(value.startIndex, offsetBy: maxLength - symbol.count)
        return String(value[..<endIndex]) + symbol
    }

    private static func windowListText(_ windows: [WindowDescriptor]) -> String {
        guard !windows.isEmpty else {
            return "No windows found."
        }

        return windows.enumerated().map { index, window in
            windowText(window, number: index + 1)
        }.joined(separator: "\n\n")
    }

    private static func windowText(_ window: WindowDescriptor, number: Int) -> String {
        var lines = [
            "Window \(number)",
            "Bundle ID: \(window.bundleID ?? "<no bundle id>")",
            "Window title: \(window.title.isEmpty ? "<untitled>" : window.title)",
            "App name: \(window.appName)",
            "PID: \(window.pid)",
            "App window index: \(window.appWindowIndex)",
        ]

        if let executablePath = window.executablePath {
            lines.append("Executable path: \(executablePath)")
        }

        if let document = window.document {
            lines.append("Document: \(document)")
        }

        if let url = window.url {
            lines.append("URL: \(url)")
        }

        if let identifier = window.identifier {
            lines.append("Identifier: \(identifier)")
        }

        if let role = window.role {
            lines.append("Role: \(role)")
        }

        if let subrole = window.subrole {
            lines.append("Subrole: \(subrole)")
        }

        if let minimized = window.minimized {
            lines.append("Minimized: \(minimized)")
        }

        if let position = window.position {
            lines.append("Position: x=\(Int(position.x)) y=\(Int(position.y))")
        }

        if let size = window.size {
            lines.append("Size: width=\(Int(size.width)) height=\(Int(size.height))")
        }

        return lines.joined(separator: "\n")
    }

    @objc
    private func quit() {
        NSApp.terminate(nil)
    }

    /// Dev and the release share the hotkeys and the clipboard history, so
    /// only one runs. The release opens only once Dev has exited: a hotkey
    /// still held by Dev would fail to register in the release.
    @objc
    private func switchToRelease() {
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/bin/sh")
        opener.arguments = [
            "-c",
            "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.1; done; " +
                "open -b \(ShortyChannel.releaseBundleIdentifier)",
        ]

        do {
            try opener.run()
        } catch {
            Console().error("Could not open Shorty: \(error.localizedDescription)")
            return
        }
        NSApp.terminate(nil)
    }
}
