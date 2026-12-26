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
    guard lock.voiceRuntime.count == 2 else { throw SetupError.missingArtifact }
    for artifact in lock.voiceRuntime {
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
