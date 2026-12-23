import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?
    private let hotkeys = HotkeyManager()
    private let panelController = PanelController()
    private let settingsController = SettingsWindowController()
    private let selectionWatcher = SelectionWatcher()

    /// The app the user was writing in when they pressed the hotkey.
    private var targetApp: NSRunningApplication?
    /// Last app that was in front, other than Likho itself.
    private var lastExternalApp: NSRunningApplication?
    private var escMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        observeFrontmostApp()
        setupPanelCallbacks()

        hotkeys.onHotkey = { [weak self] hotkey in
            guard let self else { return }
            switch hotkey {
            case .fixGrammar: self.trigger(action: .fixGrammar)
            case .translate: self.trigger(action: .translate)
            case .rewrite: self.trigger(action: .rewrite)
            }
        }
        hotkeys.register()

        // Grammarly-style: select text anywhere → toast → click → suggestion.
        selectionWatcher.isPanelOpen = { [weak self] in self?.panelController.isVisible ?? false }
        selectionWatcher.onExpand = { [weak self] text, app in
            guard let self else { return }
            self.targetApp = app ?? self.lastExternalApp
            let viewModel = self.panelController.viewModel
            viewModel.needsPermission = false
            viewModel.noSelection = false
            viewModel.originalText = text
            viewModel.suggestion = ""
            viewModel.errorMessage = nil
            self.panelController.show()
            // v1.5: selecting text shows its translation either way —
            // Bangla → English or English → বাংলা. Grammar/rewrite stay
            // one click away on the panel cards (or ⌘⇧G / ⌘⇧R).
            viewModel.run(action: .translate)
        }
        selectionWatcher.start()
        GeminiClient.warmUp()

        // Esc closes the floating panel.
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                self?.panelController.hide()
                self?.selectionWatcher.hideToast()
                return nil
            }
            return event
        }

        // First run: no key yet → open Settings so setup is obvious.
        if KeychainStore.load() == nil {
            settingsController.show()
        }
        if !TextCapture.isTrusted {
            TextCapture.requestPermission()
        }
    }

    // MARK: - Menu bar

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "লি"
        item.button?.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        item.button?.toolTip = "Likho — grammar + বাংলা ⇄ English"

        let menu = NSMenu()
        menu.addItem(menuItem("Fix grammar  ⌘⇧G", action: #selector(menuFixGrammar)))
        menu.addItem(menuItem("Translate বাংলা ⇄ English  ⌘⇧T", action: #selector(menuTranslate)))
        menu.addItem(menuItem("Rewrite  ⌘⇧R", action: #selector(menuRewrite)))
        menu.addItem(.separator())
        let autoItem = menuItem("Text select করলে auto toast", action: #selector(menuToggleAutoShow))
        autoItem.state = SelectionWatcher.autoShowEnabled ? .on : .off
        menu.addItem(autoItem)
        menu.addItem(menuItem("Settings…", action: #selector(menuSettings)))
        menu.addItem(menuItem("Accessibility permission…", action: #selector(menuPermission)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Quit Likho", action: #selector(menuQuit)))
        item.menu = menu

        statusItem = item
    }

    private func menuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func menuFixGrammar() { trigger(action: .fixGrammar) }
    @objc private func menuTranslate() { trigger(action: .translate) }
    @objc private func menuRewrite() { trigger(action: .rewrite) }
    @objc private func menuToggleAutoShow(_ sender: NSMenuItem) {
        let newValue = !SelectionWatcher.autoShowEnabled
        UserDefaults.standard.set(newValue, forKey: "likhoAutoShow")
        sender.state = newValue ? .on : .off
        if !newValue { selectionWatcher.hideToast() }
    }
    @objc private func menuSettings() { settingsController.show() }
    @objc private func menuPermission() { TextCapture.openAccessibilitySettings() }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    // MARK: - Core flow

    private func observeFrontmostApp() {
        lastExternalApp = NSWorkspace.shared.frontmostApplication
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else {
                return
            }
            Task { @MainActor in
                self?.lastExternalApp = app
            }
        }
    }

    private func setupPanelCallbacks() {
        panelController.viewModel.onAccept = { [weak self] text in
            guard let self else { return }
            self.panelController.hide()
            let app = self.targetApp
            Task {
                await TextCapture.replaceSelection(with: text, in: app)
            }
        }
        panelController.viewModel.onClose = { [weak self] in
            self?.panelController.hide()
        }
        panelController.viewModel.onOpenSettings = { [weak self] in
            self?.panelController.hide()
            self?.settingsController.show()
        }
    }

    private func trigger(action: WritingAction) {
        targetApp = lastExternalApp ?? NSWorkspace.shared.frontmostApplication
        let viewModel = panelController.viewModel

        guard TextCapture.isTrusted else {
            viewModel.needsPermission = true
            viewModel.needsAPIKey = false
            viewModel.noSelection = false
            panelController.show()
            TextCapture.requestPermission()
            return
        }
        viewModel.needsPermission = false

        Task {
            let captured = await TextCapture.captureSelectedText()
            guard let captured else {
                viewModel.noSelection = true
                viewModel.needsAPIKey = false
                panelController.show()
                return
            }

            viewModel.noSelection = false
            viewModel.originalText = captured
            viewModel.suggestion = ""
            viewModel.errorMessage = nil

            // Bangla text + grammar hotkey → translate and polish in one go.
            var effectiveAction = action
            if action == .fixGrammar, TextLanguage.isMostlyBangla(captured) {
                effectiveAction = .translate
            }

            panelController.show()
            viewModel.run(action: effectiveAction)
        }
    }
}
