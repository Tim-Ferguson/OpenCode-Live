import AVFoundation

@main
struct VoiceFlowTests {
    @MainActor static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let mock = dir.appendingPathComponent("cli")
        let script = """
        #!/bin/sh
        echo call >> "$(dirname "$0")/calls"
        echo '{"type":"text","part":{"text":"Received"}}'
        """
        try script.write(to: mock, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: mock.path)
        let sample = dir.appendingPathComponent("sample.wav")
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-v", "Samantha", "-o", sample.path, "--data-format=LEF32@48000",
                         "Open calculator."]
        try say.run()
        say.waitUntilExit()
        let file = try AVAudioFile(forReading: sample)
        let audio = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))!
        try file.read(into: audio)
        let speech = Array(UnsafeBufferPointer(start: audio.floatChannelData![0], count: Int(audio.frameLength)))
        var receive: Live.AudioReceiver?
        let live = Live(cli: mock, requestMic: { true }, startMic: { _, sink in receive = sink })
        live.autoSend = true
        live.warm()
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<4000 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(25))
            }
            fatalError("Timed out: \(live.status) \(live.reply)")
        }
        func dictate() async throws {
            receive = nil
            live.mic()
            try await wait { receive != nil }
            receive?(speech, 48000)
            try await Task.sleep(for: .milliseconds(150))
            precondition(live.listening)
            receive?([Float](repeating: 0, count: 81000), 48000)
            try await wait { !live.busy && !live.listening }
            precondition(live.input.lowercased().contains("calculator"))
        }
        try await dictate()
        precondition(live.countdown > 0)
        try await wait { live.reply.contains("Received") && !live.busy }
        precondition(live.input.isEmpty && live.lastRequest.lowercased().contains("calculator"))

        try await dictate()
        live.mic() // Same trigger during countdown cancels without losing text.
        precondition(live.countdown == 0 && !live.input.isEmpty)
        try await dictate() // Existing draft.
        precondition(live.countdown == 0)
        live.input = ""
        live.autoScreen = true
        try await dictate()
        precondition(live.countdown == 0)
        live.autoScreen = false
        live.input = ""
        try await dictate()
        live.input += " edited"
        try await Task.sleep(for: .milliseconds(2200))
        let calls = try String(contentsOf: dir.appendingPathComponent("calls"), encoding: .utf8)
        precondition(calls == "call\n")
        live.stop()
        print("Voice request sent once. Cancel, draft, image and edit checks passed.")
    }
}
