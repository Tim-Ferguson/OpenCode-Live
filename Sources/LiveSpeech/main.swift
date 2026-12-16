import Foundation
import FluidAudio
do {
    let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3")
    let models = try await AsrModels.load(from:directory,version:.v3)
    let manager = AsrManager(models:models)
    while let path=readLine() {
    do {
    var state = TdtDecoderState.make(decoderLayers:await manager.decoderLayerCount)
    let result = try await manager.transcribe(URL(fileURLWithPath:path),decoderState:&state)
    try result.text.write(toFile:path+".txt",atomically:true,encoding:.utf8)
    } catch {try? "failed".write(toFile:path+".error",atomically:true,encoding:.utf8)}
    }
} catch {
    FileHandle.standardError.write(Data(error.localizedDescription.utf8))
    exit(1)
}
