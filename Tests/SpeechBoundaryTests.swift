@main
struct SpeechBoundaryTests {
    static func main() {
        for s in ["Open calculator AND.", "Can you?", "Go to the", "Let me…",
                  "Open calculator, um.", "What is twenty times", "I want to..."] {
            precondition(SpeechBoundary.requiredQuiet(after: s) >= 1.8, s)
        }
        for s in ["Open Calculator.", "What time is it?", "Stop!", "Show Downloads."] {
            let delay = SpeechBoundary.requiredQuiet(after: s)
            precondition(delay >= 0.5 && delay <= 0.8, s)
        }
        precondition(SpeechBoundary.requiredQuiet(after: "Open Calendar,") > 1)
        precondition(SpeechBoundary.requiredQuiet(after: "") >= 1.5)
        for s in ["", "   ", "…", "Hmm. Um.", "Uh..."] {
            precondition(!SpeechBoundary.containsRequest(s))
        }
        for s in ["No", "42", "继续", "Open Notes."] {
            precondition(SpeechBoundary.containsRequest(s))
        }
        print("Speech boundary checks passed")
    }
}
