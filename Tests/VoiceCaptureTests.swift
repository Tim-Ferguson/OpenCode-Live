import AVFoundation

@main
struct VoiceCaptureTests {
    @MainActor static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let sample = dir.appendingPathComponent("sample.wav")
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-v", "Samantha", "-o", sample.path, "--data-format=LEF32@48000",
                         "Open calculator and list its buttons. Then tell me the time."]
        try say.run()
        say.waitUntilExit()
        let file = try AVAudioFile(forReading: sample)
        let take = VoiceCapture()
        let part = dir.appendingPathComponent("part.wav")
        let full = dir.appendingPathComponent("full.wav")
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048)!
        while file.framePosition < file.length {
            try file.read(into: buffer)
            let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0],
                                                   count: Int(buffer.frameLength)))
            _ = try take.append(samples, rate: file.processingFormat.sampleRate, holding: false)
            if file.framePosition >= file.length / 2 && !FileManager.default.fileExists(atPath: part.path) {
                try take.write(to: part)
            }
        }
        try take.write(to: full)
        precondition(take.activity.heardSpeech)
        let decoder = Process()
        decoder.executableURL = URL(fileURLWithPath: "build/OpenCode Live.app/Contents/MacOS/LiveSpeech")
        let input = Pipe()
        decoder.standardInput = input
        try decoder.run()
        try input.fileHandleForWriting.write(contentsOf: Data("\(part.path)\n\(full.path)\n".utf8))
        try input.fileHandleForWriting.close()
        decoder.waitUntilExit()
        let preview = try String(contentsOf: part.appendingPathExtension("txt"), encoding: .utf8)
        let final = try String(contentsOf: full.appendingPathExtension("txt"), encoding: .utf8)
        print("Preview:", preview, "Final:", final)
        precondition(preview.lowercased().contains("calculator"))
        precondition(!preview.lowercased().contains("time"))
        precondition(final.lowercased().contains("calculator") && final.lowercased().contains("time"))
    }
}
