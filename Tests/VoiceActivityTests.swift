@main
struct VoiceActivityTests {
    static func main() {
        var tap = VoiceActivity()
        func step(_ level: Float, _ seconds: Double, held: Bool = false) -> VoiceActivity.End? {
            tap.observe(rms: level, seconds: seconds, holding: held)
        }
        precondition(step(0, 3) == nil)
        precondition(step(0.1, 0.05) == nil)
        precondition(step(0, 2) == nil)
        precondition(!tap.heardSpeech)
        precondition(step(0.02, 0.3) == nil)
        precondition(step(0, 1.4) == nil)
        precondition(step(0.03, 0.2) == nil)
        precondition(step(0, 1.2) == nil)
        precondition(step(0, 0.5) == .pause)
        tap = VoiceActivity()
        precondition(step(0, 10) == .timeout)
        tap = VoiceActivity()
        precondition(step(0.02, 1, held: true) == nil)
        precondition(step(0, 5, held: true) == nil)
        precondition(step(0.1, 54, held: true) == .limit)
        tap = VoiceActivity()
        for _ in 0..<20 { precondition(step(0.0006, 0.04) == nil) }
        for _ in 0..<6 { precondition(step(0.004, 0.04) == nil) }
        precondition(tap.heardSpeech, "quiet microphone")
        let prior = tap.lastVoice
        precondition(step(0.0005, 0.4) == nil)
        precondition(tap.lastVoice == prior)
        precondition(step(0.01, 0.1) == nil && tap.lastVoice > prior)
        precondition(tap.observe(rms: 0, seconds: 0.72, holding: false, pauseAfter: 0.7) == .pause)
        tap = VoiceActivity()
        for i in 0..<70 {
            precondition(step(i.isMultiple(of: 2) ? 0.012 : 0.013, 0.04) == nil)
        }
        precondition(!tap.heardSpeech, "fan at startup must not trigger a send")
        for _ in 0..<8 { _ = step(0.055, 0.04) }
        precondition(tap.heardSpeech)
        for _ in 0..<20 { _ = step(0.012, 0.04) }
        precondition(tap.quiet > 0.7, "background fan")
        print("Voice activity checks passed")
    }
}
