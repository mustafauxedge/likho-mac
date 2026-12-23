import AppKit
import SwiftUI

@MainActor
final class PanelViewModel: ObservableObject {
    @Published var originalText: String = "" { didSet { notifyResize() } }
    @Published var suggestion: String = "" { didSet { notifyResize() } }
    @Published var action: WritingAction = .fixGrammar { didSet { notifyResize() } }
    @Published var tone: Tone = Tone(rawValue: UserDefaults.standard.string(forKey: "likhoTone") ?? "") ?? .professional {
        didSet { UserDefaults.standard.set(tone.rawValue, forKey: "likhoTone") }
    }
    @Published var isLoading: Bool = false { didSet { notifyResize() } }
    @Published var errorMessage: String? { didSet { notifyResize() } }
    @Published var needsAPIKey: Bool = false { didSet { notifyResize() } }
    @Published var needsPermission: Bool = false { didSet { notifyResize() } }
    @Published var noSelection: Bool = false { didSet { notifyResize() } }
    @Published var didCopy: Bool = false
    @Published var isEditing: Bool = false { didSet { notifyResize() } }
    /// Current translate direction — explicit chip tap wins over auto-detect.
    @Published var translateDirection: TranslateDirection = .banglaToEnglish { didSet { notifyResize() } }

    var onAccept: ((String) -> Void)?
    var onClose: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onContentChange: (() -> Void)?

    private let client = GeminiClient()
    private var currentTask: Task<Void, Never>?

    private func notifyResize() {
        DispatchQueue.main.async { [weak self] in self?.onContentChange?() }
    }

    func run(action: WritingAction, direction: TranslateDirection? = nil) {
        withAnimation(.easeOut(duration: 0.15)) { self.action = action }
        // Translate: explicit direction if given, else auto-detect from script.
        let effectiveDirection = direction
            ?? (action == .translate ? TextLanguage.direction(of: originalText) : translateDirection)
        if action == .translate { translateDirection = effectiveDirection }
        didCopy = false
        isEditing = false
        needsAPIKey = KeychainStore.load() == nil
        guard !needsAPIKey else {
            errorMessage = nil
            suggestion = ""
            return
        }
        guard !originalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        currentTask?.cancel()
        isLoading = true
        suggestion = ""
        errorMessage = nil

        let text = originalText
        let tone = self.tone
        currentTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.client.process(text: text, action: action, tone: tone, direction: effectiveDirection) { [weak self] partial in
                    Task { @MainActor in
                        guard let self, !Task.isCancelled else { return }
                        self.suggestion = partial
                    }
                }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    self.suggestion = result
                    self.isLoading = false
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoading = false
                if let geminiError = error as? GeminiError, case .noAPIKey = geminiError {
                    self.needsAPIKey = true
                } else {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func accept() {
        let text = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onAccept?(suggestion)
    }

    func copySuggestion() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(suggestion, forType: .string)
        withAnimation { didCopy = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            withAnimation { self?.didCopy = false }
        }
    }
}

/// Borderless, always-on-top panel that floats over Slack / WhatsApp / browser
/// without stealing the other app's focus.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController {
    let viewModel = PanelViewModel()
    private var panel: FloatingPanel?
    private var hostingView: NSHostingView<PanelView>?

    func show() {
        if panel == nil {
            let panel = FloatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: 412, height: 320),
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
            panel.isMovableByWindowBackground = true
            let hosting = NSHostingView(rootView: PanelView(viewModel: viewModel))
            hosting.frame = panel.contentView?.bounds ?? .zero
            hosting.autoresizingMask = [.width, .height]
            panel.contentView = hosting
            hostingView = hosting
            self.panel = panel
            viewModel.onContentChange = { [weak self] in self?.resizeToFit() }
        }
        resizeToFit()
        positionNearMouse()
        panel?.alphaValue = 0
        panel?.orderFrontRegardless()
        panel?.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel?.animator().alphaValue = 1
        }
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func hide() {
        panel?.orderOut(nil)
    }

    /// Panel height follows the content — no dead empty space.
    private func resizeToFit() {
        guard let panel, let hostingView else { return }
        let fitting = hostingView.fittingSize
        let height = min(max(fitting.height, 170), 560)
        guard abs(panel.frame.height - height) > 1 else { return }
        var frame = panel.frame
        let top = frame.maxY
        frame.size = NSSize(width: 412, height: height)
        frame.origin.y = top - height
        panel.setFrame(frame, display: true, animate: panel.isVisible)
    }

    private func positionNearMouse() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }

        let size = panel.frame.size
        var origin = NSPoint(x: mouse.x + 14, y: mouse.y - size.height - 14)
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(origin)
    }
}

struct PanelView: View {
    @ObservedObject var viewModel: PanelViewModel

    private var isBangla: Bool { TextLanguage.isMostlyBangla(viewModel.originalText) }
    private var wordCount: Int { WordDiff.tokenize(viewModel.suggestion).count }
    private var suggestionHeight: CGFloat {
        let lines = max(2, Int(ceil(Double(viewModel.suggestion.count) / 40.0)))
        return min(max(CGFloat(lines) * 23 + 8, 52), 210)
    }
    private var changeCount: Int {
        guard viewModel.action != .translate, !viewModel.suggestion.isEmpty else { return 0 }
        return WordDiff.changedIndices(original: viewModel.originalText,
                                       suggestion: viewModel.suggestion).count
    }

    var body: some View {
        VStack(spacing: 0) {
            gradientHeader

            VStack(alignment: .leading, spacing: 12) {
                if viewModel.needsPermission {
                    permissionState
                } else if viewModel.needsAPIKey {
                    noKeyState
                } else if viewModel.noSelection {
                    noSelectionState
                } else {
                    mainState
                }
            }
            .padding(16)
        }
        .frame(width: 412, alignment: .top)
        // Solid opaque background — no translucent bleed-through from the
        // app behind (WhatsApp pattern made text unreadable in v1.2).
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }

    // MARK: - Gradient header

    private var gradientHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(0.22), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text("লিখো")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text(statusText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
            }
            Spacer()
            if !viewModel.originalText.isEmpty && !viewModel.noSelection {
                languageChip
            }
            Button {
                viewModel.onClose?()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.22), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(LikhoTheme.gradient)
    }

    private var statusText: String {
        if viewModel.isLoading { return "ভাবছি…" }
        if viewModel.needsPermission { return "Permission দরকার" }
        if viewModel.needsAPIKey { return "Free key বসান" }
        if viewModel.noSelection { return "Text select করুন" }
        if !viewModel.suggestion.isEmpty {
            return changeCount > 0 ? "\(changeCount)টি পরিবর্তন ✓" : "Suggestion ready ✓"
        }
        return "Grammar · বাংলা ⇄ English"
    }

    private var languageChip: some View {
        // On the translate card the chip names the direction, e.g.
        // "English → বাংলা"; otherwise it just names the detected language.
        Text(viewModel.action == .translate
             ? viewModel.translateDirection.label
             : (isBangla ? "বাংলা detected" : "English"))
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.22), in: Capsule())
    }

    // MARK: - Main

    private var mainState: some View {
        VStack(alignment: .leading, spacing: 12) {
            actionCards

            if viewModel.action == .rewrite {
                toneRow
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Original — quiet context with a colourful side bar
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(LikhoTheme.gradient)
                    .frame(width: 3)
                Text(viewModel.originalText)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.primary.opacity(0.75))
                    .lineSpacing(3)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)

            suggestionBox

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            footer
        }
    }

    /// Small minimal chips (Android v1.2 parity): Grammar · বাংলা → EN ·
    /// EN → বাংলা · Rewrite. Both translate directions are explicit buttons,
    /// tappable regardless of auto-detect.
    private var actionCards: some View {
        HStack(spacing: 5) {
            chip("Grammar", icon: "checkmark.circle",
                 selected: viewModel.action == .fixGrammar, shortcut: "1") {
                viewModel.run(action: .fixGrammar)
            }
            chip(TranslateDirection.banglaToEnglish.chipLabel, icon: "character.bubble",
                 selected: viewModel.action == .translate
                     && viewModel.translateDirection == .banglaToEnglish, shortcut: "2") {
                viewModel.run(action: .translate, direction: .banglaToEnglish)
            }
            chip(TranslateDirection.englishToBangla.chipLabel, icon: "character.bubble",
                 selected: viewModel.action == .translate
                     && viewModel.translateDirection == .englishToBangla, shortcut: "3") {
                viewModel.run(action: .translate, direction: .englishToBangla)
            }
            chip("Rewrite", icon: "wand.and.stars",
                 selected: viewModel.action == .rewrite, shortcut: "4") {
                viewModel.run(action: .rewrite)
            }
            Spacer(minLength: 0)
        }
    }

    private func chip(_ title: String, icon: String, selected: Bool,
                      shortcut: Character, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: selected ? .bold : .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                selected
                    ? AnyShapeStyle(LikhoTheme.gradient)
                    : AnyShapeStyle(Color.primary.opacity(0.08)),
                in: Capsule()
            )
            .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(shortcut), modifiers: .command)
    }

    private var toneRow: some View {
        HStack(spacing: 5) {
            ForEach(Tone.allCases) { tone in
                let selected = viewModel.tone == tone
                Button(tone.title) {
                    viewModel.tone = tone
                    viewModel.run(action: .rewrite)
                }
                .font(.system(size: 12.5, weight: selected ? .bold : .medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    selected
                        ? AnyShapeStyle(LikhoTheme.toneColor(tone))
                        : AnyShapeStyle(LikhoTheme.toneColor(tone).opacity(0.16)),
                    in: Capsule()
                )
                .foregroundStyle(selected ? Color.white : Color.primary)
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private var suggestionBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("SUGGESTION")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(LikhoTheme.teal)
                    .tracking(1)
                if changeCount > 0 {
                    Text("সবুজ = পরিবর্তন")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !viewModel.suggestion.isEmpty {
                    Text("\(wordCount) words · \(viewModel.suggestion.count) chars")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            viewModel.isEditing.toggle()
                        }
                    } label: {
                        Image(systemName: viewModel.isEditing ? "eye" : "pencil")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(LikhoTheme.violet)
                            .frame(width: 26, height: 21)
                            .background(LikhoTheme.violet.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.isEditing ? "Highlighted view" : "Edit suggestion")
                }
            }

            ZStack(alignment: .topLeading) {
                if viewModel.isEditing {
                    TextEditor(text: $viewModel.suggestion)
                        .font(.system(size: 15.5))
                        .foregroundStyle(Color.primary)
                        .lineSpacing(4)
                        .scrollContentBackground(.hidden)
                        .frame(height: suggestionHeight)
                } else if viewModel.isLoading && viewModel.suggestion.isEmpty {
                    loadingDots
                        .frame(minHeight: 52, alignment: .topLeading)
                } else {
                    ScrollView {
                        Text(suggestionAttributed)
                            .font(.system(size: 15.5))
                            .foregroundStyle(Color.primary)
                            .lineSpacing(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: suggestionHeight)
                    .opacity(viewModel.isLoading && viewModel.suggestion.isEmpty ? 0.35 : 1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(nsColor: .textBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14))
            )
        }
    }

    private var suggestionAttributed: AttributedString {
        // Translate: every word is new, highlighting all would be noise.
        if viewModel.action == .translate {
            return AttributedString(viewModel.suggestion)
        }
        return WordDiff.highlighted(original: viewModel.originalText,
                                    suggestion: viewModel.suggestion)
    }

    private var loadingDots: some View {
        TimelineView(.periodic(from: .now, by: 0.35)) { context in
            let step = Int(context.date.timeIntervalSince1970 / 0.35) % 4
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill([LikhoTheme.green, LikhoTheme.teal, LikhoTheme.violet][i])
                        .frame(width: 8, height: 8)
                        .opacity(step == i ? 1 : 0.25)
                        .scaleEffect(step == i ? 1.25 : 0.85)
                }
                Text("ভাবছি…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.75))
                    .padding(.leading, 3)
            }
            .padding(.top, 4)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.accept()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                    Text("Replace")
                        .font(.system(size: 14, weight: .semibold))
                    Text("⌘⏎")
                        .font(.system(size: 11))
                        .opacity(0.8)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(LikhoTheme.gradient, in: Capsule())
                .foregroundStyle(.white)
                .shadow(color: LikhoTheme.green.opacity(0.4), radius: 7, y: 3)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(viewModel.isLoading || viewModel.suggestion.isEmpty)
            .opacity(viewModel.isLoading || viewModel.suggestion.isEmpty ? 0.45 : 1)

            Button {
                viewModel.copySuggestion()
            } label: {
                Image(systemName: viewModel.didCopy ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(viewModel.didCopy ? Color.white : Color.primary)
                    .frame(width: 34, height: 32)
                    .background(
                        viewModel.didCopy
                            ? AnyShapeStyle(LikhoTheme.green)
                            : AnyShapeStyle(Color.primary.opacity(0.08)),
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .help("Copy")
            .disabled(viewModel.isLoading || viewModel.suggestion.isEmpty)

            Spacer()

            Text("⌘1–4 · Esc")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Empty / error states

    private func stateIcon(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(color, in: Circle())
    }

    private var permissionState: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                stateIcon("hand.raised.fill", color: LikhoTheme.pink)
                Text("Accessibility permission লাগবে")
                    .font(.system(size: 14.5, weight: .bold))
            }
            Text("System Settings → Privacy & Security → Accessibility → Likho চালু করুন, তারপর আবার hotkey চাপুন।")
                .font(.system(size: 13))
                .foregroundStyle(Color.primary.opacity(0.8))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Accessibility Settings") {
                TextCapture.openAccessibilitySettings()
            }
            .buttonStyle(.borderedProminent)
            .tint(LikhoTheme.pink)
        }
    }

    private var noKeyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                stateIcon("key.fill", color: LikhoTheme.violet)
                Text("Free Gemini key বসান")
                    .font(.system(size: 14.5, weight: .bold))
            }
            Text("aistudio.google.com/apikey থেকে free key বানিয়ে Settings-এ paste করুন — কোনো খরচ নেই।")
                .font(.system(size: 13))
                .foregroundStyle(Color.primary.opacity(0.8))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Open Settings") {
                    viewModel.onOpenSettings?()
                }
                .buttonStyle(.borderedProminent)
                .tint(LikhoTheme.violet)
                    Button("Get free key") {
                    if let url = URL(string: "https://aistudio.google.com/apikey") {
                        NSWorkspace.shared.open(url)
                    }
                }
                }
        }
    }

    private var noSelectionState: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                stateIcon("text.cursor", color: LikhoTheme.teal)
                Text("আগে text select করুন")
                    .font(.system(size: 14.5, weight: .bold))
            }
            Text("Select করলেই toast আসবে, অথবা hotkey:\n⌘⇧G grammar · ⌘⇧T বাংলা ⇄ English · ⌘⇧R rewrite")
                .font(.system(size: 13))
                .foregroundStyle(Color.primary.opacity(0.8))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
