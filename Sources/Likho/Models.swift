import Foundation

/// The three things Likho can do to a piece of text.
enum WritingAction: String, CaseIterable, Identifiable {
    case fixGrammar
    case translate
    case rewrite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fixGrammar: return "Fix grammar"
        case .translate: return "বাংলা ⇄ English"
        case .rewrite: return "Rewrite"
        }
    }

    var shortTitle: String {
        switch self {
        case .fixGrammar: return "Grammar"
        case .translate: return "Translate"
        case .rewrite: return "Rewrite"
        }
    }

    /// Translate card label follows the detected direction of the selection.
    func shortTitle(isBangla: Bool) -> String {
        guard self == .translate else { return shortTitle }
        return isBangla ? "বাংলা → EN" : "EN → বাংলা"
    }

    var systemImage: String {
        switch self {
        case .fixGrammar: return "checkmark.circle"
        case .translate: return "character.bubble"
        case .rewrite: return "wand.and.stars"
        }
    }
}

enum Tone: String, CaseIterable, Identifiable {
    case professional
    case friendly
    case concise
    case formal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .professional: return "Professional"
        case .friendly: return "Friendly"
        case .concise: return "Concise"
        case .formal: return "Formal"
        }
    }

    var instruction: String {
        switch self {
        case .professional:
            return "clear, confident and professional, suitable for work messages and email"
        case .friendly:
            return "warm, natural and friendly, like a helpful colleague chatting"
        case .concise:
            return "as short as possible while keeping every important detail"
        case .formal:
            return "polite and formal, suitable for official letters and senior people"
        }
    }
}

/// Which way a translation runs, decided by the script of the selection.
enum TranslateDirection {
    case banglaToEnglish
    case englishToBangla

    var label: String {
        switch self {
        case .banglaToEnglish: return "বাংলা → English"
        case .englishToBangla: return "English → বাংলা"
        }
    }

    /// Compact chip label, e.g. "বাংলা → EN" (Android parity, v1.6).
    var chipLabel: String {
        switch self {
        case .banglaToEnglish: return "বাংলা → EN"
        case .englishToBangla: return "EN → বাংলা"
        }
    }

    /// Target language shown on the pill's ⇄ zone: "⇄ EN" / "⇄ বাং".
    var targetShort: String {
        switch self {
        case .banglaToEnglish: return "EN"
        case .englishToBangla: return "বাং"
        }
    }

    var opposite: TranslateDirection {
        self == .banglaToEnglish ? .englishToBangla : .banglaToEnglish
    }
}

enum TextLanguage {
    static func direction(of text: String) -> TranslateDirection {
        isMostlyBangla(text) ? .banglaToEnglish : .englishToBangla
    }

    /// True when a good share of the letters are in the Bengali Unicode block.
    static func isMostlyBangla(_ text: String) -> Bool {
        var bangla = 0
        var letters = 0
        for scalar in text.unicodeScalars {
            if (0x0980...0x09FF).contains(scalar.value) {
                bangla += 1
                letters += 1
            } else if CharacterSet.letters.contains(scalar) {
                letters += 1
            }
        }
        guard letters > 0 else { return false }
        return Double(bangla) / Double(letters) > 0.3
    }
}
