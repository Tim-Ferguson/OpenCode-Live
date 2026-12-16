import Foundation

/// Use only words from the on-device recognizer. Punctuation is a hint:
/// Parakeet can add a period even when the speaker stops on "and".
enum SpeechBoundary {
    private static let trailing: Set<String> = [
        "a", "an", "the", "and", "or", "but", "then", "so", "because", "if", "while",
        "from", "into", "at", "with", "for", "of", "on", "in", "to", "by", "about",
        "my", "your", "that", "which", "is", "are", "can", "could", "would", "should",
        "plus", "minus", "times", "equals", "called", "named", "uh", "um", "like"
    ]
    private static let fragments: Set<String> = [
        "can you", "could you", "would you", "i want", "i need", "i'd like",
        "open", "find", "search", "show me", "please", "let me", "go ahead and"
    ]

    static func requiredQuiet(after transcript: String) -> Double {
        let text = transcript.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let words = text.split { !$0.isLetter && !$0.isNumber && $0 != "'" }
        guard let last = words.last else { return 1.6 }
        if trailing.contains(String(last)) || fragments.contains(words.joined(separator: " "))
            || text.hasSuffix("...") || text.hasSuffix("…") {
            return 2.0
        }
        if text.hasSuffix(",") || text.hasSuffix(":") || text.hasSuffix("-") { return 1.3 }
        if text.hasSuffix("?") { return 0.58 }
        if text.hasSuffix(".") || text.hasSuffix("!") { return 0.70 }
        return 0.95
    }

    static func containsRequest(_ transcript: String) -> Bool {
        transcript.lowercased().split { !$0.isLetter && !$0.isNumber }
            .contains { !["uh", "um", "erm", "hmm", "ah"].contains($0) }
    }
}
