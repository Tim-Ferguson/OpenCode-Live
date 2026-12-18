/// Estimate the room level from the quieter frames of recent audio. Use a
/// lower release threshold so soft syllables keep a phrase alive.
struct VoiceActivity {
    enum End { case pause, timeout, limit }
    private(set) var duration = 0.0
    private(set) var heardSpeech = false
    private(set) var lastVoice = 0.0
    var quiet: Double { duration - lastVoice }
    private var voiced = 0.0
    private var levels: [(time: Double, rms: Float)] = []
    private var noise: Float = 0.0007

    mutating func observe(rms: Float, seconds: Double, holding: Bool, pauseAfter: Double = 1.6) -> End? {
        duration += seconds
        levels.append((duration, rms))
        levels.removeAll { $0.time < duration - 2.5 }
        if levels.count >= 5 {
            let sorted = levels.map(\.rms).sorted()
            let floor = min(0.025, max(0.0005, sorted[sorted.count / 8]))
            // Learn falling levels quickly. Avoid learning a word as background.
            noise += (floor - noise) * (floor < noise ? 0.65 : 0.12)
        }

        let threshold = max(0.0015, noise * (heardSpeech && quiet < 0.18 ? 1.65 : 2.3))
        if rms > threshold {
            voiced += seconds
            lastVoice = duration
        }
        // A fan can exceed the initial threshold before we've learned the room
        // level. Wait for a change in energy before treating it as speech.
        if !heardSpeech, voiced >= 0.10 {
            let recent = levels.map(\.rms)
            if let low = recent.min(), let peak = recent.max(), peak > low * 1.45 {
                heardSpeech = true
            }
        }
        if quiet > 0.25 { voiced = 0 }
        if duration >= 60 { return .limit }
        if holding { return nil }
        if !heardSpeech && duration >= 10 { return .timeout }
        if heardSpeech && quiet >= pauseAfter { return .pause }
        return nil
    }
}
