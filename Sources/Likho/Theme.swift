import AppKit
import SwiftUI

/// Likho's colourful identity: green → teal → violet.
/// Original palette (Grammarly-adjacent green, but Likho's own).
enum LikhoTheme {
    static let green = Color(red: 0.04, green: 0.72, blue: 0.42)
    static let teal = Color(red: 0.02, green: 0.68, blue: 0.72)
    static let violet = Color(red: 0.48, green: 0.32, blue: 0.92)
    static let pink = Color(red: 0.92, green: 0.32, blue: 0.62)

    static var gradient: LinearGradient {
        LinearGradient(colors: [green, teal, violet],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var softGradient: LinearGradient {
        LinearGradient(colors: [green.opacity(0.16), teal.opacity(0.14), violet.opacity(0.16)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// High-contrast changed-word colours, adaptive for light/dark mode.
    /// Light: dark green text on pale yellow-green highlight.
    /// Dark: bright green text on deep green highlight.
    static var changedText: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(red: 0.45, green: 0.95, blue: 0.60, alpha: 1)
                : NSColor(red: 0.04, green: 0.42, blue: 0.23, alpha: 1) // #0B6B3A
        })
    }

    static var changedBackground: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(red: 0.05, green: 0.35, blue: 0.18, alpha: 0.85)
                : NSColor(red: 0.78, green: 0.96, blue: 0.58, alpha: 0.75)
        })
    }

    static func actionColor(_ action: WritingAction) -> Color {
        switch action {
        case .fixGrammar: return green
        case .translate: return teal
        case .rewrite: return violet
        }
    }

    static func toneColor(_ tone: Tone) -> Color {
        switch tone {
        case .professional: return teal
        case .friendly: return green
        case .concise: return pink
        case .formal: return violet
        }
    }
}

/// Word-level diff: which words in the suggestion are new/changed vs original.
/// Used to highlight corrections Grammarly-style (dark green on highlight).
enum WordDiff {
    /// Returns the set of indices (into suggestion words) that changed,
    /// plus the total change count.
    static func changedIndices(original: String, suggestion: String) -> (indices: Set<Int>, count: Int) {
        let oldWords = tokenize(original)
        let newWords = tokenize(suggestion)
        guard !newWords.isEmpty else { return ([], 0) }
        // Very long text: skip LCS table, fall back to membership check.
        guard oldWords.count * newWords.count <= 40_000 else {
            let oldSet = Set(oldWords.map(normalize))
            var result = Set<Int>()
            for (i, word) in newWords.enumerated() where !oldSet.contains(normalize(word)) {
                result.insert(i)
            }
            return (result, result.count)
        }
        // LCS dynamic programming.
        let n = oldWords.count, m = newWords.count
        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    dp[i][j] = normalize(oldWords[i]) == normalize(newWords[j])
                        ? dp[i + 1][j + 1] + 1
                        : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var unchanged = Set<Int>()
        var i = 0, j = 0
        while i < n && j < m {
            if normalize(oldWords[i]) == normalize(newWords[j]) {
                unchanged.insert(j)
                i += 1; j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        let changed = Set(0..<m).subtracting(unchanged)
        return (changed, changed.count)
    }

    static func tokenize(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    private static func normalize(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }

    /// Suggestion as AttributedString with changed words green + bold + tinted.
    static func highlighted(original: String, suggestion: String) -> AttributedString {
        let words = tokenize(suggestion)
        let changed = changedIndices(original: original, suggestion: suggestion).indices
        var result = AttributedString()
        for (index, word) in words.enumerated() {
            if index > 0 { result += AttributedString(" ") }
            var piece = AttributedString(word)
            // Body text stays dark/crisp (.primary); only changed words get
            // dark-green semibold on a clear highlight — readable at a glance.
            piece.foregroundColor = .primary
            piece.font = .system(size: 15.5)
            if changed.contains(index) {
                piece.foregroundColor = LikhoTheme.changedText
                piece.font = .system(size: 15.5, weight: .semibold)
                piece.backgroundColor = LikhoTheme.changedBackground
            }
            result += piece
        }
        return result
    }
}
