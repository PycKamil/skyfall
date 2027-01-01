import Foundation
import Testing
@testable import SkyfallLips

private func repoRoot() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
}

private func loadTokenizer() throws -> Tokenizer {
    let root = repoRoot()
    return try Tokenizer(
        model: root.appendingPathComponent("Sources/SkyfallLips/Resources/spm_unigram1000.model"),
        dictionary: root.appendingPathComponent("Sources/SkyfallLips/Resources/dict.wrd.txt")
    )
}

@Test func encodesExpectedSentences() throws {
    let tokenizer = try loadTokenizer()
    #expect(tokenizer.encode("that's what we're going to do") == [13, 11, 4, 46, 16, 11, 29, 137, 6, 55])
    #expect(tokenizer.encode("That's what I'm saying.") == [13, 11, 4, 46, 10, 11, 21, 168, 15])
}

@Test func normalisesText() throws {
    let tokenizer = try loadTokenizer()
    #expect(tokenizer.encode("  HELLO,   world!! ") == tokenizer.encode("hello world"))
    #expect(tokenizer.encode("") == [])
    #expect(tokenizer.encode("...") == [])
}

@Test func twentySentencesRoundTrip() throws {
    let tokenizer = try loadTokenizer()
    let root = repoRoot()
    let dictionaryText = try String(contentsOf: root.appendingPathComponent("Sources/SkyfallLips/Resources/dict.wrd.txt"), encoding: .utf8)
    let table = dictionaryText.components(separatedBy: .newlines).map { line in
        String(line.split(whereSeparator: \.isWhitespace).first ?? "")
    }
    func decode(_ ids: [Int]) -> String {
        var text = ""
        for id in ids where id >= 4 && id - 4 < table.count {
            text += table[id - 4]
        }
        return text.replacingOccurrences(of: "▁", with: " ").trimmingCharacters(in: .whitespaces)
    }
    let sentences = [
        "that's what we're going to do",
        "that's what i'm saying",
        "the quick brown fox jumps over the lazy dog",
        "i don't know what you mean",
        "we should go home now",
        "where are you going tonight",
        "this is not what i expected",
        "can you help me with this",
        "it was a very long day",
        "they are going to love it",
        "let me know when you get there",
        "she said it would be fine",
        "i'm not sure about that",
        "do you want to come with us",
        "he's been waiting for an hour",
        "there's nothing we can do",
        "you're going to be okay",
        "we've never seen anything like it",
        "i think we should try again",
        "what's the matter with you",
    ]
    #expect(sentences.count == 20)
    for sentence in sentences {
        let ids = tokenizer.encode(sentence)
        #expect(!ids.isEmpty)
        #expect(decode(ids) == sentence)
    }
}

@Test func malformedModelThrows() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lipdata-tokenizer-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let model = folder.appendingPathComponent("bad.model")
    let dict = folder.appendingPathComponent("dict.txt")
    try Data([0xFF]).write(to: model)
    try Data("hello 1\n".utf8).write(to: dict)
    #expect(throws: (any Error).self) {
        _ = try Tokenizer(model: model, dictionary: dict)
    }
}
