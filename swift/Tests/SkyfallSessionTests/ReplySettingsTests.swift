import Foundation
import Testing
import SkyfallSession

@Suite struct ReplySettingsTests {
    @Test func replyVoice() throws {
        let suite = NSTemporaryDirectory() + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("old", forKey: "skyfall.replyVoice")
        defaults.set(1.2, forKey: "skyfall.replySpeed")
        let settings = VoiceSettings(defaults: defaults)
        #expect(settings.replyEngine == .system)
        #expect(settings.kokoroSpeakerId == 3)
        #expect(VoiceSettings.kokoroSpeakers.count == 103)
        #expect(VoiceSettings.kokoroSpeakers[Int(settings.kokoroSpeakerId)] == "zf_001")
        #expect(VoiceSettings.kokoroSpeakers[58] == "zm_009")
        #expect(settings.replyVoice == "old")
        settings.replyEngine = .kokoro
        settings.kokoroSpeakerId = 58

        let read = VoiceSettings(defaults: defaults)
        #expect(read.replyEngine == .kokoro)
        #expect(read.kokoroSpeakerId == 58)
        #expect(read.replyVoice == "old")
        #expect(read.replySpeed == 1.2)
        settings.replyVoice = nil
        #expect(read.replyVoice == nil)
        settings.kokoroSpeakerId = 102
        #expect(read.kokoroSpeakerId == 102)
        settings.kokoroSpeakerId = 0
        #expect(read.kokoroSpeakerId == 0)
        defaults.set(Int.max, forKey: VoiceSettings.kokoroSpeakerIdKey)
        defaults.set("unknown", forKey: VoiceSettings.replyEngineKey)
        #expect(read.kokoroSpeakerId == 3)
        #expect(read.replyEngine == .system)
    }
}
