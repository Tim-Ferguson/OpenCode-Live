// Keep short pauses inside a sentence. Require speech before ending on silence.
struct VoiceActivity {
    enum End { case pause, timeout, limit }
    private(set) var duration = 0.0
    private(set) var heardSpeech = false
    private var voiced = 0.0
    private var quiet = 0.0

    mutating func observe(rms: Float, seconds: Double, holding: Bool) -> End? {
        duration += seconds
        if rms > 0.009 {
            voiced += seconds
            quiet = 0
            if voiced >= 0.15 { heardSpeech = true }
        } else {
            quiet += seconds
            if quiet > 0.25 { voiced = 0 }
        }
        if duration >= 60 { return .limit }
        if holding { return nil }
        if !heardSpeech && duration >= 10 { return .timeout }
        if heardSpeech && quiet >= 1.6 { return .pause }
        return nil
    }
}
