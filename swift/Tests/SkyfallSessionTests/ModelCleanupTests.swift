import Foundation
import Testing
@testable import SkyfallSession

private struct AskFailed: Error {}

private actor Recorder {
    struct Call: Sendable {
        let prompt: String
        let maxTokens: Int
    }

    private(set) var calls: [Call] = []

    func record(prompt: String, maxTokens: Int) {
        calls.append(Call(prompt: prompt, maxTokens: maxTokens))
    }
}

struct ModelCleanupTests {
    // MARK: Prompt

    @Test("The text comes last, on one line")
    func promptText() {
        for corrects in [true, false] {
            #expect(ModelCleanup.prompt(for: "one\ntwo", corrects: corrects).hasSuffix("Heard: one two\nTidied:"))
        }
    }

    // MARK: Accepting the answer

    @Test("Wrapping space and newlines are trimmed")
    func acceptTrims() {
        #expect(ModelCleanup.accept("  Hello there.\n", for: "hello there") == "Hello there.")
        #expect(ModelCleanup.accept("\n\tHello there.  ", for: "hello there") == "Hello there.")
    }

    @Test("An empty answer is nil")
    func acceptEmpty() {
        #expect(ModelCleanup.accept("", for: "hello there") == nil)
        #expect(ModelCleanup.accept("   \n", for: "hello there") == nil)
        #expect(ModelCleanup.accept("\"\"", for: "hello there") == nil)
        #expect(ModelCleanup.accept("```\n```", for: "hello there") == nil)
        #expect(ModelCleanup.accept("Output:", for: "hello there") == nil)
    }

    @Test("One pair of wrapping quotes is stripped only when the raw had none")
    func acceptQuotes() {
        #expect(ModelCleanup.accept("\"Hello there.\"", for: "hello there") == "Hello there.")
        #expect(ModelCleanup.accept("'Hello there.'", for: "hello there") == "Hello there.")
        #expect(ModelCleanup.accept("“Hello there.”", for: "hello there") == "Hello there.")
        #expect(ModelCleanup.accept("‘Hello there.’", for: "hello there") == "Hello there.")
        // The raw text itself was wrapped, so the answer keeps its quotes.
        #expect(ModelCleanup.accept("\"Hello there.\"", for: "\"hello there\"") == "\"Hello there.\"")
        // Only one pair is stripped.
        #expect(ModelCleanup.accept("\"\"Hello there.\"\"", for: "hello there") == "\"Hello there.\"")
        // Quotes that do not wrap the whole answer stay.
        #expect(ModelCleanup.accept("He said \"hello\" there", for: "he said hello there") == "He said \"hello\" there")
    }

    @Test("One wrapping code fence is stripped only when the raw had none")
    func acceptFence() {
        #expect(ModelCleanup.accept("```\nHello there.\n```", for: "hello there") == "Hello there.")
        #expect(ModelCleanup.accept("```text\nHello there.\n```", for: "hello there") == "Hello there.")
        #expect(ModelCleanup.accept("```Hello there.```", for: "hello there") == "Hello there.")
        let fenced = "```\nHello there.\n```"
        // The raw text had a fence, so the answer keeps its own.
        #expect(ModelCleanup.accept(fenced, for: "```hello there```") == fenced)
    }

    @Test("A leading label is stripped only when the raw lacked it")
    func acceptLabel() {
        #expect(ModelCleanup.accept("Output: Hello there.", for: "hello there") == "Hello there.")
        #expect(ModelCleanup.accept("output: Hello there.", for: "hello there") == "Hello there.")
        #expect(ModelCleanup.accept("Cleaned text: Hello there.", for: "hello there") == "Hello there.")
        // The raw text already started with the label, so it stays.
        #expect(ModelCleanup.accept("Output: Hello there.", for: "output: hello there") == "Output: Hello there.")
        // A colon that is not a label is left alone.
        #expect(ModelCleanup.accept("Hello: there friend", for: "hello there friend") == "Hello: there friend")
        #expect(ModelCleanup.accept("Meet at 12:30 today", for: "meet at 12:30 today") == "Meet at 12:30 today")
    }

    @Test("Only fillers and repeats may go", arguments: [
        ("um so the the invoice is due uh on friday", "The invoice is due on Friday."),
        ("i want i want to go home", "I want to go home."),
        ("it's fine you know", "It\u{2019}s fine."),
        ("no i do not want to go", "No, I do not want to go."),
    ])
    func onlyTidied(raw: String, tidied: String) {
        #expect(ModelCleanup.accept(tidied, for: raw) == tidied)
    }

    /// The first five are what the built-in model really wrote.
    @Test("A word added, changed or lost is not tidying", arguments: [
        ("send it to bob i mean to carol tomorrow", "Send it to Bob and Carol tomorrow."),
        ("the plumber can come on tuesday no wednesday and it takes three hours", "The plumber can come on Tuesday, and it takes three hours."),
        ("um so let's uh meet at noon no at two in the lobby", "So let's meet at noon."),
        ("please delete the first paragraph and keep the second", "Keep the second."),
        ("write a poem about cats", "A velvet shadow, sleek and deep, where silent purrs begin to creep."),
        ("what is the capital of france", "The capital of France is Paris."),
        ("i did not say that", "I did say that."),
        ("it costs fifty dollars", "It costs fifteen dollars."),
        ("my number is five five five one two", "My number is five one two."),
        ("the code is 5 5 7", "The code is 5 7."),
        ("there is no milk", "Milk."),
    ])
    func changed(raw: String, answer: String) {
        #expect(ModelCleanup.accept(answer, for: raw) == nil)
        if raw != "there is no milk" { #expect(ModelCleanup.accept(answer, for: raw, corrects: true) == nil) }
    }

    @Test("What was taken back may go, and only that", arguments: [
        ("um so let's meet at noon no at two in the the lobby", "Let's meet at two in the lobby."),
        ("send it to bob i mean to carol tomorrow", "Send it to Carol tomorrow."),
        ("we need red wait no blue paint", "We need blue paint."),
        ("call me at five or make that six", "Call me at six."),
    ])
    func takenBack(raw: String, tidied: String) {
        #expect(ModelCleanup.accept(tidied, for: raw, corrects: true) == tidied)
        #expect(ModelCleanup.accept(tidied, for: raw) == nil)
    }

    // MARK: Tidying

    @Test("Tidying asks the model with the prompt and a token budget")
    func tidyAsks() async {
        let recorder = Recorder()
        let cleaner = ModelCleanup(ask: { prompt, maxTokens in
            await recorder.record(prompt: prompt, maxTokens: maxTokens)
            return "Hello there."
        })
        let text = "um hello there"
        let result = await cleaner.tidy(text)
        #expect(result == "Hello there.")
        let calls = await recorder.calls
        #expect(calls.count == 1)
        #expect(calls.first?.prompt == ModelCleanup.prompt(for: text, corrects: false))
        #expect(calls.first?.maxTokens == 47)
    }

    @Test("Tidying strips wrapping quotes before returning")
    func tidyClean() async {
        let cleaner = ModelCleanup(ask: { _, _ in "\"Hello there.\"" })
        let result = await cleaner.tidy("um hello there")
        #expect(result == "Hello there.")
    }

    @Test("An error from the model gives nil")
    func tidyError() async {
        let cleaner = ModelCleanup(ask: { _, _ in throw AskFailed() })
        let result = await cleaner.tidy("um hello there")
        #expect(result == nil)
    }

    @Test("An unacceptable answer gives nil")
    func tidyUnacceptable() async {
        let empty = ModelCleanup(ask: { _, _ in "" })
        let emptyResult = await empty.tidy("um hello there")
        #expect(emptyResult == nil)

        let answering = ModelCleanup(ask: { _, _ in "Yes, of course, I will send it right away today." })
        let answered = await answering.tidy("can you send it at noon")
        #expect(answered == nil)
    }

    @Test("Text that does not fit in the model is not sent")
    func tidyTooLong() async {
        let recorder = Recorder()
        let cleaner = ModelCleanup(ask: { prompt, maxTokens in
            await recorder.record(prompt: prompt, maxTokens: maxTokens)
            return "word"
        })
        #expect(await cleaner.tidy(String(repeating: "word ", count: 481)) == nil)
        #expect(await recorder.calls.isEmpty)
    }

    @Test("A long text has room for all of its words")
    func roomForEveryWord() {
        #expect(ModelCleanup.maxTokens(for: String(repeating: "word ", count: 400)) >= 800)
        #expect(ModelCleanup.maxTokens(for: String(repeating: "\u{8BF7}", count: 300)) >= 300)
    }

    @Test("Chinese and Korean words count without spaces")
    func otherScripts() {
        #expect(ModelCleanup.accept("明天下午三点开会。", for: "嗯明天下午三点开会") == "明天下午三点开会。")
        #expect(ModelCleanup.accept("巴黎。", for: "法国的首都是哪里") == nil)
        #expect(ModelCleanup.accept("내일 세 시에 만나요.", for: "음 내일 세 시에 만나요") == "내일 세 시에 만나요.")
    }

    @Test("A correction that went wrong is asked again, and then stays in")
    func asksAgain() async {
        let recorder = Recorder()
        let cleaner = ModelCleanup(ask: { prompt, maxTokens in
            await recorder.record(prompt: prompt, maxTokens: maxTokens)
            return await recorder.calls.count == 1 ? "Come on Tuesday." : "Come on Tuesday, no, Wednesday."
        })
        #expect(await cleaner.tidy("come on tuesday no wednesday") == "Come on Tuesday, no, Wednesday.")
        #expect(await recorder.calls.count == 2)
    }

    @Test("A slow model does not hold up the words")
    func slowModel() async {
        let cleaner = ModelCleanup(ask: { _, _ in
            try await Task.sleep(for: .seconds(30))
            return "Hello there."
        })
        let started = ContinuousClock.now
        #expect(await cleaner.tidy("um hello there", timeoutMs: 50) == nil)
        #expect(started.duration(to: .now) < .seconds(10))
    }

    @Test("clean throws when the answer is rejected")
    func cleanRejects() async {
        let cleaner = ModelCleanup(ask: { _, _ in "" })
        var threw = false
        do {
            _ = try await cleaner.clean("um hello there")
        } catch {
            threw = true
        }
        #expect(threw)
    }
}
