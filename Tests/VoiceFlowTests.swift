import AVFoundation
import AppKit

@main
struct VoiceFlowTests {
    @MainActor static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let mock = dir.appendingPathComponent("cli")
        let script = """
        #!/bin/sh
        echo "$*" >> "$(dirname "$0")/calls"
        echo '{"type":"text","sessionID":"first-session","part":{"text":"Received"}}'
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
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let privacy = PrivacyWindow(granted: { _ in false }, open: { _ in })
        let live = Live(cli: mock, privacy: privacy, requestMic: { true }, startMic: { _, sink in receive = sink })
        live.autoSend = true
        live.model = .deepSeek
        live.warm()
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<4000 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(25))
            }
            fatalError("Timed out: \(live.status) \(live.reply)")
        }
        func quiet(_ seconds: Double) {
            receive?([Float](repeating: 0, count: Int(seconds * 48000)), 48000)
        }
        func start() async throws {
            receive = nil
            live.mic()
            try await wait { receive != nil }
            receive?(speech, 48000)
            quiet(0.25)
            try await wait { !live.partial.isEmpty }
            precondition(live.listening)
        }
        func finish() async throws {
            quiet(0.55) // Punctuated command should dispatch within 800 ms of silence.
            precondition(!live.listening)
            try await wait { !live.busy }
        }
        try await start()
        try await finish()
        precondition(live.reply.contains("Received") && live.input.isEmpty)
        precondition(live.lastRequest.lowercased().contains("calculator"))

        live.input = "private typed draft"
        live.autoScreen = true
        live.model = .qwen
        precondition(!live.autoScreen && live.lastRequest.isEmpty && live.reply.isEmpty)
        try await start()
        receive?(speech, 48000) // Speech resumed. Discard the first proposed ending.
        quiet(0.25)
        try await wait { live.partial.lowercased().components(separatedBy: "calculator").count == 3 }
        try await finish()
        precondition(live.input == "private typed draft" && live.reply.contains("Received"))
        precondition(live.lastRequest.lowercased().components(separatedBy: "calculator").count == 3)

        try await start()
        live.stop()
        quiet(3) // A callback queued before cancellation must not send.
        precondition(!live.listening && !live.busy && live.input == "private typed draft")

        live.autoSend = false
        try await start()
        try await finish()
        precondition(live.input.lowercased().hasPrefix("private typed draft open calculator"))
        live.autoSend = true
        live.input = ""
        live.autoScreen = true
        try await start()
        try await finish()
        precondition(privacy.current == .screen && live.input.lowercased().contains("calculator"))
        privacy.close()

        let calls = try String(contentsOf: dir.appendingPathComponent("calls"), encoding: .utf8)
        precondition(calls.split(separator: "\n").count == 2)
        precondition(calls.contains(ReplyModel.deepSeek.rawValue) && calls.contains(ReplyModel.qwen.rawValue))
        precondition(!calls.contains("--session"))
        precondition(!calls.contains("private typed draft") && !calls.contains("--file"))
        live.stop()
        print("Voice auto-send, resumed speech, draft isolation, cancellation and permission checks passed.")
    }
}
