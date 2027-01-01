import Foundation
import Testing
@testable import SkyfallLips

@Test func wordsKeepLettersDigitsAndApostrophe() {
    #expect(words("Hello, WORLD! don't stop.") == ["hello", "world", "don't", "stop"])
    #expect(words("  ABC123   45  ") == ["abc123", "45"])
    #expect(words("'tis the season") == ["'tis", "the", "season"])
    #expect(words("") == [])
    #expect(words("...") == [])
}

@Test func editDistanceCountsWordErrors() {
    #expect(wordErrors(["a", "b", "c"], ["a", "b", "c"]) == 0)
    #expect(wordErrors(["a", "b", "c"], ["a", "x", "c"]) == 1)
    #expect(wordErrors(["a", "b", "c"], ["a", "b"]) == 1)
    #expect(wordErrors(["a", "b", "c"], ["a", "b", "c", "d"]) == 1)
    #expect(wordErrors(["a", "b"], ["b", "a"]) == 2)
    #expect(wordErrors([String](), ["a"]) == 1)
    #expect(wordErrors(["a"], [String]()) == 1)
    #expect(wordErrors([String](), [String]()) == 0)
    #expect(wordErrors("Hello world", "hello there") == 1)
}

@Test func scoreOverPairs() {
    let s = score([
        ("Hello world", "hello there"),
        ("good morning", "good morning!"),
        ("one two three", "one two"),
    ])
    #expect(s.words == 7)
    #expect(s.errors == 2)
    #expect(s.exact == 1)
    #expect(s.sentences == 3)
    #expect(abs(s.right - 100.0 * 5.0 / 7.0) < 1e-9)
    let empty = score([])
    #expect(empty.words == 0)
    #expect(empty.errors == 0)
    #expect(empty.exact == 0)
    #expect(empty.sentences == 0)
    #expect(empty.right == 0)
}
