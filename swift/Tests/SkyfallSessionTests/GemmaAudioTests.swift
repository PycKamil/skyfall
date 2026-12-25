import Foundation
import Testing
import SkyfallCore
import SkyfallVoice
@testable import SkyfallSession

// ---------------------------------------------------------------------------
// Gemma 4 Audio — prompt construction, transcript cleanup, message JSON shape,
// VoiceSettings persistence, and start validation.
// ---------------------------------------------------------------------------

@Suite struct GemmaAudioTests {
    @Test func audioMessagePlacesTextBeforeAudio() throws {
        let url = URL(fileURLWithPath: "/tmp/sample.wav")
        let json = audioTranscribeMessage(audio: url, prompt: "Transcribe")
        let data = try #require(json.data(using: .utf8))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["role"] as? String == "user")
        let content = try #require(object["content"] as? [[String: String]])
        #expect(content.count == 2)
        #expect(content[0]["type"] == "text")
        #expect(content[0]["text"] == "Transcribe")
        #expect(content[1]["type"] == "audio")
        #expect(content[1]["path"] == "/tmp/sample.wav")
    }

    @Test func promptIncludesAppsAndScreenTermsUpToCap() {
        let apps = (1...170).map { "App\($0)" } + ["", "  "]
        let terms = ["Grok Bot", "Threads", "", "Lark Labs"]
        let prompt = UnifiedVoiceSession.buildGemmaAudioPrompt(apps: apps, screenTerms: terms)
        #expect(prompt.contains("Mandarin Chinese and/or English ONLY"))
        #expect(prompt.contains("Installed apps: App1, App2"))
        #expect(prompt.contains("App160"))
        #expect(!prompt.contains("App161"))
        #expect(prompt.contains("Visible on screen: Grok Bot, Threads, Lark Labs"))
        #expect(prompt.hasSuffix("Output ONLY the exact transcript, nothing else."))
    }

    @Test func promptOmitsEmptyContextSections() {
        let prompt = UnifiedVoiceSession.buildGemmaAudioPrompt(apps: ["", "  "], screenTerms: [])
        #expect(!prompt.contains("Installed apps:"))
        #expect(!prompt.contains("Visible on screen:"))
    }

    @Test func cleansQuotesWhitespaceAndNonSpeechMarkers() {
        #expect(UnifiedVoiceSession.cleanGemmaAudioTranscript("  \"打开 Muse\" \n") == "打开 Muse")
        #expect(UnifiedVoiceSession.cleanGemmaAudioTranscript("“Open Safari”") == "Open Safari")
        #expect(UnifiedVoiceSession.cleanGemmaAudioTranscript("「帮我看一下 Grok Bot」") == "帮我看一下 Grok Bot")
        #expect(UnifiedVoiceSession.cleanGemmaAudioTranscript("[silence]") == "")
        #expect(UnifiedVoiceSession.cleanGemmaAudioTranscript("(background noise)") == "")
        #expect(UnifiedVoiceSession.cleanGemmaAudioTranscript("   ") == "")
    }

    @Test func voiceSettingsPersistsGemmaAudio() {
        let suite = "skyfall.test.gemmaAudio.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VoiceSettings(defaults: defaults)
        settings.engine = .gemmaAudio
        #expect(settings.engine == .gemmaAudio)
        #expect(defaults.string(forKey: VoiceSettings.engineKey) == "gemmaAudio")
    }

    @Test func startRequiresModelsRootAndTranscriber() async {
        let session = await MainActor.run { UnifiedVoiceSession(kind: .gemmaAudio) }
        defer { Task { @MainActor in session.stop() } }
        await #expect(throws: UnifiedVoiceSessionError.self) {
            try await session.start(modelsRoot: nil, audioTranscriber: { _, _ in "ok" })
        }
        await #expect(throws: UnifiedVoiceSessionError.self) {
            try await session.start(modelsRoot: URL(fileURLWithPath: "/tmp"), audioTranscriber: nil)
        }
    }

    @Test(
        "Real Gemma 4 E2B model transcribes a WAV clip through RealSession and UnifiedVoiceSession",
        .enabled(
            if: ProcessInfo.processInfo.environment["SKYFALL_REAL_MODEL"] == "1"
                && ProcessInfo.processInfo.environment["SKYFALL_TEST_AUDIO_WAV"] != nil
        )
    )
    func realModelEndToEndTranscribe() async throws {
        let wavPath = try #require(ProcessInfo.processInfo.environment["SKYFALL_TEST_AUDIO_WAV"])
        let wavURL = URL(fileURLWithPath: wavPath)
        let driver = RealSession(
            micEnabled: false,
            modelsRoot: SkyfallCore.modelRoot(),
            voiceEngine: .gemmaAudio
        )
        let text = try await driver.voiceCheck(wav: wavURL)
        await driver.finishWarming()
        print("Gemma4Audio real-model transcript: \(text)")
        #expect(!text.isEmpty)
    }
}
