import AppKit
import Carbon

/// Global hotkeys via Carbon's RegisterEventHotKey — works in every app,
/// no extra permission needed for the hotkeys themselves.
final class HotkeyManager {

    enum Hotkey: UInt32 {
        case fixGrammar = 1   // Cmd+Shift+G
        case translate = 2    // Cmd+Shift+T
        case rewrite = 3      // Cmd+Shift+R
    }

    var onHotkey: ((Hotkey) -> Void)?

    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandler: EventHandlerRef?

    func register() {
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                          eventKind: UInt32(kEventHotKeyPressed))
        ]

        let handler: EventHandlerUPP = { _, event, userData -> OSStatus in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, let hotkey = Hotkey(rawValue: hotKeyID.id) else {
                return OSStatus(eventNotHandledErr)
            }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                manager.onHotkey?(hotkey)
            }
            return noErr
        }

        InstallEventHandler(
            GetEventDispatcherTarget(),
            handler,
            eventTypes.count,
            &eventTypes,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )

        let signature = fourCharCode("LKHO")
        let modifiers = UInt32(cmdKey | shiftKey)
        let bindings: [(Hotkey, UInt32)] = [
            (.fixGrammar, UInt32(kVK_ANSI_G)),
            (.translate, UInt32(kVK_ANSI_T)),
            (.rewrite, UInt32(kVK_ANSI_R))
        ]

        for (hotkey, keyCode) in bindings {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: signature, id: hotkey.rawValue)
            let status = RegisterEventHotKey(
                keyCode,
                modifiers,
                id,
                GetEventDispatcherTarget(),
                0,
                &ref
            )
            if status == noErr {
                hotKeyRefs.append(ref)
            } else {
                NSLog("Likho: could not register hotkey \(hotkey) (status \(status)). Another app may already use it.")
            }
        }
    }

    private func fourCharCode(_ string: String) -> OSType {
        var result: OSType = 0
        for scalar in string.unicodeScalars.prefix(4) {
            result = (result << 8) + OSType(scalar.value)
        }
        return result
    }
}
