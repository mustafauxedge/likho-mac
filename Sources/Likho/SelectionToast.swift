import AppKit
import SwiftUI

/// Grammarly-style behaviour: select text anywhere → ONE floating pill
/// appears near the cursor: "লিখো" on the left, a thin divider, "⇄ EN/বাং"
/// on the right (Android v1.6 parity). Clicking লিখো opens the panel;
/// clicking ⇄ instantly translates the selection and replaces it in
/// place, no panel. The pill appears ONLY on selection — never while
/// typing (only mouse drag / double-click / shift-selection gestures
/// trigger a check).
@MainActor
final class SelectionWatcher {

    /// Called when the user clicks the toast: (selectedText, app it came from)
    var onExpand: ((String, NSRunningApplication?) -> Void)?
    /// True while the full panel is open — don't toast over it.
    var isPanelOpen: (() -> Bool)?

    private var monitors: [Any] = []
    private var debounce: DispatchWorkItem?
    private var mouseDownPoint: NSPoint?
    private var lastToastText: String = ""
    private var lastToastAt: Date = .distantPast
    private var dismissedText: String = ""

    private let toast = ToastController()

    static var autoShowEnabled: Bool {
        UserDefaults.standard.object(forKey: "likhoAutoShow") as? Bool ?? true
    }

    func start() {
        toast.onClick = { [weak self] in
            guard let self, let text = self.toast.currentText else { return }
            let app = self.toast.currentApp
            self.toast.hide()
            self.onExpand?(text, app)
        }
        toast.onDismiss = { [weak self] in
            self?.dismissedText = self?.toast.currentText ?? ""
        }
        toast.onInstantTranslate = { [weak self] in
            Task { @MainActor in await self?.instantTranslate() }
        }

        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            Task { @MainActor in self?.mouseDownPoint = NSEvent.mouseLocation }
        }) { monitors.append(monitor) }

        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] event in
            let clickCount = event.clickCount
            Task { @MainActor in
                guard let self else { return }
                let dragged = self.mouseDownPoint.map {
                    hypot(NSEvent.mouseLocation.x - $0.x, NSEvent.mouseLocation.y - $0.y) > 12
                } ?? false
                // Drag-select or double/triple-click = a real selection gesture.
                // Plain clicks only get the clean Accessibility check.
                self.scheduleCheck(allowCopyFallback: dragged || clickCount >= 2)
            }
        }) { monitors.append(monitor) }

        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyUp, handler: { [weak self] event in
            // Shift+arrows / Cmd+A style keyboard selection.
            let isSelectionKey = event.modifierFlags.contains(.shift)
                || (event.modifierFlags.contains(.command) && event.keyCode == 0) // Cmd+A
            guard isSelectionKey else { return }
            Task { @MainActor in self?.scheduleCheck(allowCopyFallback: true) }
        }) { monitors.append(monitor) }
    }

    func hideToast() {
        toast.hide()
    }

    private var isInstantTranslating = false

    /// ⇄ tap: translate the selection (auto direction) and replace it
    /// in place — one click, no panel. Original stays untouched on error.
    private func instantTranslate() async {
        guard !isInstantTranslating, let text = toast.currentText else { return }
        let app = toast.currentApp
        let direction = TextLanguage.direction(of: text)
        isInstantTranslating = true
        toast.setLoading(true)
        defer { isInstantTranslating = false }
        do {
            let result = try await GeminiClient().process(
                text: text, action: .translate, tone: .professional,
                direction: direction)
            toast.hide()
            await TextCapture.replaceSelection(with: result, in: app)
        } catch {
            toast.showFailed()
        }
    }

    private func scheduleCheck(allowCopyFallback: Bool) {
        guard Self.autoShowEnabled, TextCapture.isTrusted, KeychainStore.load() != nil else { return }
        guard isPanelOpen?() != true else { return }
        debounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in await self?.checkSelection(allowCopyFallback: allowCopyFallback) }
        }
        debounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func checkSelection(allowCopyFallback: Bool) async {
        guard Self.autoShowEnabled, isPanelOpen?() != true else { return }
        let frontApp = NSWorkspace.shared.frontmostApplication
        guard frontApp?.bundleIdentifier != Bundle.main.bundleIdentifier else { return }

        var text = TextCapture.selectedTextViaAccessibility()
        if (text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true), allowCopyFallback {
            text = await TextCapture.captureSelectedText()
        }
        guard let text else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Worth suggesting on: a few characters, contains a letter, not huge.
        guard trimmed.count >= 3, trimmed.count <= 3000,
              trimmed.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else {
            return
        }
        // Don't nag: same text just toasted or dismissed.
        if trimmed == dismissedText { return }
        if trimmed == lastToastText, Date().timeIntervalSince(lastToastAt) < 10 { return }

        GeminiClient.warmUp()
        lastToastText = trimmed
        lastToastAt = Date()
        toast.show(text: trimmed, app: frontApp)
    }
}

/// The small floating pill.
@MainActor
final class ToastController {
    var onClick: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onInstantTranslate: (() -> Void)?
    private(set) var currentText: String?
    private(set) var currentApp: NSRunningApplication?

    private var panel: FloatingPanel?
    private var autoHide: DispatchWorkItem?
    private var isLoading = false
    private var didFail = false

    func show(text: String, app: NSRunningApplication?) {
        currentText = text
        currentApp = app
        isLoading = false
        didFail = false

        if panel == nil {
            let panel = FloatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: 196, height: 38),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            self.panel = panel
        }

        render()
        if let size = panel?.frame.size { positionNearMouse(size: size) }

        panel?.alphaValue = 0
        panel?.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel?.animator().alphaValue = 1
        }

        autoHide?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        autoHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 7, execute: work)
    }

    func hide() {
        autoHide?.cancel()
        isLoading = false
        didFail = false
        panel?.orderOut(nil)
    }

    /// ⇄ tapped: show "…" in the right zone and stay visible meanwhile.
    func setLoading(_ loading: Bool) {
        isLoading = loading
        if loading { didFail = false }
        if loading { autoHide?.cancel() }
        render()
    }

    /// Instant translate failed — original text untouched; say so briefly.
    func showFailed() {
        isLoading = false
        didFail = true
        render()
        autoHide?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        autoHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    private func render() {
        guard let text = currentText else { return }
        let direction = TextLanguage.direction(of: text)
        let view = ToastView(
            targetLabel: didFail ? "হলো না" : (isLoading ? "…" : "⇄ \(direction.targetShort)"),
            isLoading: isLoading
        ) { [weak self] in
            self?.onClick?()
        } onInstantTranslate: { [weak self] in
            self?.onInstantTranslate?()
        }
        let hosting = NSHostingView(rootView: view)
        // Measure at the view's true intrinsic size. Without this the
        // hosting view can report a too-narrow fittingSize (measured
        // against the panel's old frame) and SwiftUI truncates the
        // left "লিখো" label to dots — the v1.6 bug.
        hosting.sizingOptions = [.intrinsicContentSize]
        panel?.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        // Floor wide enough for sparkles + লিখো + divider + ⇄ label.
        let size = NSSize(width: max(fitting.width, 196),
                          height: max(fitting.height, 36))
        hosting.frame = NSRect(origin: .zero, size: size)
        panel?.setContentSize(size)
    }

    private func positionNearMouse(size: NSSize) {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        var origin = NSPoint(x: mouse.x + 12, y: mouse.y + 14)
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(origin)
    }
}

/// ONE pill, two tappable zones: "লিখো" left (opens panel), thin divider,
/// "⇄ EN/বাং" right (instant translate + replace, no panel).
struct ToastView: View {
    let targetLabel: String
    var isLoading: Bool = false
    var onTap: () -> Void
    var onInstantTranslate: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onTap) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                    Text("লিখো")
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                        // Never truncate to dots — the pill grows instead.
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(.white)
                .padding(.leading, 12)
                .padding(.trailing, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Panel খুলুন")

            Rectangle()
                .fill(Color.white.opacity(0.45))
                .frame(width: 1, height: 18)

            Button(action: onInstantTranslate) {
                Text(targetLabel)
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .foregroundStyle(.white)
                    .padding(.leading, 10)
                    .padding(.trailing, 12)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .help("এক click-এ translate করে replace")
        }
        .fixedSize(horizontal: true, vertical: false)
        .background(LikhoTheme.gradient, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.35)))
    }
}
