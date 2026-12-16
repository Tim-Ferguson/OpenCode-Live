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
        print("Voice activity checks passed")
    }
}
