import AVFoundation
import Accelerate

/// Keep one take in memory. Each Parakeet pass gets an immutable, complete file.
@MainActor
final class VoiceCapture {
    enum Failure: LocalizedError {
        case input, empty
        var errorDescription: String? {
            switch self {
            case .input: "Choose a working microphone in System Settings → Sound → Input."
            case .empty: "No audio captured. Try speaking again."
            }
        }
    }

    private var engine: AVAudioEngine?
    private var samples: [Float] = []
    private var rate: Double = 0
    private(set) var activity = VoiceActivity()
    private(set) var level: Float = 0

    func start(receive: @escaping @MainActor ([Float], Double) -> Void) throws {
        let engine = AVAudioEngine()
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              format.commonFormat == .pcmFormatFloat32, !format.isInterleaved else {
            throw Failure.input
        }
        self.engine = engine
        node.installTap(onBus: 0, bufferSize: 2048, format: nil,
                        block: Self.tap(receive: receive))
        try engine.start()
    }

    // Copy before returning the audio buffer to Core Audio.
    nonisolated private static func tap(receive: @escaping @MainActor ([Float], Double) -> Void)
        -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            let rate = buffer.format.sampleRate
            Task { @MainActor in receive(chunk, rate) }
        }
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    func append(_ chunk: [Float], rate: Double, holding: Bool, pauseAfter: Double = 1.6) throws -> VoiceActivity.End? {
        guard !chunk.isEmpty, rate > 0, samples.isEmpty || self.rate == rate else {
            throw Failure.input
        }
        self.rate = rate
        samples.append(contentsOf: chunk)
        let rms = vDSP.rootMeanSquare(chunk)
        level = min(1, sqrt(rms * 10))
        return activity.observe(rms: rms, seconds: Double(chunk.count) / rate, holding: holding, pauseAfter: pauseAfter)
    }

    func write(to url: URL) throws {
        guard !samples.isEmpty,
              let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(samples.count)),
              let channel = buffer.floatChannelData?[0] else { throw Failure.empty }
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress { channel.update(from: base, count: source.count) }
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }
}
