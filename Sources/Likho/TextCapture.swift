import AppKit
import ApplicationServices

/// Reads the selected text from whatever app is in front (Slack, WhatsApp,
/// browser, anywhere) and pastes the corrected text back in its place.
///
/// Strategy:
/// 1. Try the Accessibility API (AXSelectedText) — clean, no clipboard touch.
/// 2. Fall back to simulating Cmd+C, then restore the old clipboard.
/// Replacing always goes through Cmd+V because many apps (Electron, web
/// views) ignore AX value-setting but accept paste.
enum TextCapture {

    // MARK: - Permission

    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Asks macOS to show the Accessibility permission prompt.
    static func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Capture

    /// Returns the currently selected text, or nil if nothing is selected
    /// or the app does not expose it.
    static func captureSelectedText() async -> String? {
        if let viaAX = selectedTextViaAccessibility(),
           !viaAX.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return viaAX
        }
        return await selectedTextViaCopy()
    }

    static func selectedTextViaAccessibility() -> String? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide,
                                            "AXFocusedUIElement" as CFString,
                                            &focusedRef) == .success,
              let focusedRef,
              CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else {
            return nil
        }
        let focused = focusedRef as! AXUIElement

        var selectedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused,
                                            "AXSelectedText" as CFString,
                                            &selectedRef) == .success,
              let selected = selectedRef as? String else {
            return nil
        }
        return selected
    }

    private static func selectedTextViaCopy() async -> String? {
        let pasteboard = NSPasteboard.general
        let saved = SavedPasteboard(pasteboard)
        let changeCountBefore = pasteboard.changeCount

        pasteboard.clearContents()
        simulateKey(keyCode: 0x08, flags: .maskCommand) // Cmd+C

        // Give the front app a moment to put the selection on the clipboard.
        try? await Task.sleep(nanoseconds: 180_000_000)

        var captured: String?
        if pasteboard.changeCount != changeCountBefore {
            captured = pasteboard.string(forType: .string)
        }

        saved.restore(to: pasteboard)

        guard let captured,
              !captured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return captured
    }

    // MARK: - Replace

    /// Pastes `text` into the app that was in front, replacing its selection.
    /// Restores the user's previous clipboard afterwards.
    static func replaceSelection(with text: String, in app: NSRunningApplication?) async {
        let pasteboard = NSPasteboard.general
        let saved = SavedPasteboard(pasteboard)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        if let app, !app.isTerminated {
            app.activate(options: [])
            try? await Task.sleep(nanoseconds: 150_000_000)
        }

        simulateKey(keyCode: 0x09, flags: .maskCommand) // Cmd+V

        // Let the target app finish reading the clipboard before restoring.
        try? await Task.sleep(nanoseconds: 300_000_000)
        saved.restore(to: pasteboard)
    }

    // MARK: - Helpers

    private static func simulateKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        if let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
            down.flags = flags
            down.post(tap: .cghidEventTap)
        }
        if let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
            up.flags = flags
            up.post(tap: .cghidEventTap)
        }
    }

    /// Snapshot of every pasteboard item so we can put the user's
    /// clipboard back exactly as it was.
    private struct SavedPasteboard {
        private let items: [[NSPasteboard.PasteboardType: Data]]

        init(_ pasteboard: NSPasteboard) {
            items = (pasteboard.pasteboardItems ?? []).map { item in
                var dict: [NSPasteboard.PasteboardType: Data] = [:]
                for type in item.types {
                    if let data = item.data(forType: type) {
                        dict[type] = data
                    }
                }
                return dict
            }
        }

        func restore(to pasteboard: NSPasteboard) {
            pasteboard.clearContents()
            guard !items.isEmpty else { return }
            let restored: [NSPasteboardItem] = items.map { dict in
                let item = NSPasteboardItem()
                for (type, data) in dict {
                    item.setData(data, forType: type)
                }
                return item
            }
            pasteboard.writeObjects(restored)
        }
    }
}
