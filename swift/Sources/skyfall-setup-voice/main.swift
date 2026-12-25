import Foundation
import SkyfallCore
import SkyfallOnboarding
import SkyfallSession

do {
    guard CommandLine.arguments.count == 2,
          let kind = VoiceEngineKind(rawValue: CommandLine.arguments[1]), kind.isFluid else {
        throw SetupError.usage
    }
    let lock = try ModelsLock.bundledOrRepo()
    let manager = DownloadManager()
    let root = SkyfallCore.modelRoot()
    for id in ["sherpa-onnx-runtime", "silero-vad-v5"] {
        guard let artifact = lock.voice.first(where: { $0.id == id }) else { throw SetupError.missingArtifact }
        if manager.isInstalled(artifact, modelsRoot: root) { continue }
        try await manager.fetch(artifact, modelsRoot: root)
        try manager.install(artifact, modelsRoot: root)
    }
    try await kind.installFluidModel()
    print("Ready: \(kind.displayName)")
} catch {
    print("Voice setup failed: \(error)\nUsage: swift run skyfall-setup-voice ultra|redux|phonon2")
    exit(1)
}

enum SetupError: Error { case usage, missingArtifact }
