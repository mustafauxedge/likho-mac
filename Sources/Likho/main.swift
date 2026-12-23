import AppKit

// Menu-bar-only app (no Dock icon). LSUIElement in Info.plist does the same
// for the bundled .app; .accessory covers running the bare binary too.
let app = NSApplication.shared
let delegate: AppDelegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
