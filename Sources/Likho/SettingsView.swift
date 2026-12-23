import AppKit
import ServiceManagement
import SwiftUI

// NOTE: @State is avoided on purpose — with Command Line Tools only (no full
// Xcode), the SwiftUIMacros plugin for @State is missing and the build fails.
// An ObservableObject model + @ObservedObject does the same job.
final class SettingsModel: ObservableObject {
    @Published var apiKey: String = KeychainStore.load() ?? ""
    @Published var savedMessage: String?
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
}

struct SettingsView: View {
    @ObservedObject private var state = SettingsModel()
    @AppStorage("geminiModel") private var model: String = GeminiClient.defaultModel
    @AppStorage("likhoAutoShow") private var autoShow: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Color.white.opacity(0.22), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("লিখো — Likho v1.7")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Grammar + বাংলা ⇄ English, যেকোনো app-এর উপরে floating। সম্পূর্ণ free।")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(16)
            .background(LikhoTheme.gradient,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: LikhoTheme.teal.opacity(0.35), radius: 10, y: 4)

            // API key
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(LikhoTheme.violet, in: Circle())
                    Text("GEMINI API KEY (FREE)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(LikhoTheme.violet)
                        .tracking(1)
                }
                HStack(spacing: 8) {
                    SecureField("Paste your Gemini API key", text: $state.apiKey)
                        .font(.system(size: 13))
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        if KeychainStore.save(state.apiKey) {
                            state.savedMessage = "Saved to Keychain ✓"
                        } else {
                            state.savedMessage = "Could not save. Try again."
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(LikhoTheme.violet)
                }
                HStack(spacing: 6) {
                    Text("Key নেই? Free বানান:")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.primary.opacity(0.8))
                    Button("aistudio.google.com/apikey") {
                        if let url = URL(string: "https://aistudio.google.com/apikey") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 13))
                }
                if let savedMessage = state.savedMessage {
                    Text(savedMessage)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(LikhoTheme.green)
                }
                Text("Key শুধু এই Mac-এর Keychain-এ থাকে।")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }

            // Model
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(LikhoTheme.teal, in: Circle())
                    Text("MODEL")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(LikhoTheme.teal)
                        .tracking(1)
                }
                TextField(GeminiClient.defaultModel, text: $model)
                    .font(.system(size: 13))
                    .textFieldStyle(.roundedBorder)
                Text("Default: \(GeminiClient.defaultModel) (free tier)। Google model-এর নাম বদলালে এখানে নতুন নাম বসালেই হবে, app আবার বানাতে হবে না।")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Hotkeys
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(LikhoTheme.green, in: Circle())
                    Text("HOTKEYS")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(LikhoTheme.green)
                        .tracking(1)
                }
                hotkeyRow("⌘⇧G", "Grammar fix (বাংলা হলে auto translate)")
                hotkeyRow("⌘⇧T", "বাংলা ⇄ English translate")
                hotkeyRow("⌘⇧R", "Rewrite (tone বেছে নেওয়া যায়)")
                Text("আগে text select করুন, তারপর hotkey — Slack, WhatsApp, browser, সব জায়গায়।")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }

            // Launch at login + permission
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Text select করলেই auto toast দেখাও (Grammarly-style)", isOn: $autoShow)
                    .font(.system(size: 13))
                    .tint(LikhoTheme.green)

                Toggle("Mac চালু হলেই Likho চালু হোক (launch at login)", isOn: $state.launchAtLogin)
                    .onChange(of: state.launchAtLogin) { newValue in
                        do {
                            if newValue {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                        } catch {
                            state.launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                    .font(.system(size: 13))
                    .tint(LikhoTheme.teal)

                HStack(spacing: 8) {
                    Image(systemName: TextCapture.isTrusted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(TextCapture.isTrusted ? LikhoTheme.green : LikhoTheme.pink)
                    Text(TextCapture.isTrusted
                         ? "Accessibility permission দেওয়া আছে"
                         : "Accessibility permission দেওয়া নেই")
                        .font(.system(size: 13))
                    if !TextCapture.isTrusted {
                        Button("Settings খুলুন") {
                            TextCapture.openAccessibilitySettings()
                        }
                        .font(.system(size: 13))
                    }
                }
            }

            Spacer()
        }
        .padding(24)
        .frame(width: 480, height: 730)
    }

    private func hotkeyRow(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 12) {
            Text(keys)
                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(LikhoTheme.gradient, in: Capsule())
                .frame(width: 62, alignment: .leading)
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Color.primary.opacity(0.85))
        }
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 730),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Likho Settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView())
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
